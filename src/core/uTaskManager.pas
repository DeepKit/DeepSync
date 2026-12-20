unit uTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Generics.Defaults, System.IOUtils,
  System.JSON, System.SyncObjs,
  DeepBase.ManagedWorker,
  uTaskContracts, uSyncthingModels, uSyncthingAPI,
  uSyncthingProcess, uSyncEngine, uSyncDatabase, uCloudStorageInterface,
  uLogger, uAsyncLifetime;

type
  TOmniTaskType = (ottLocal, ottRemote, ottCloud);
  TOmniTaskStatus = (otsIdle, otsRunning, otsPaused, otsError, otsComplete);
  TOmniTaskRuntimePhase = (otrpNone, otrpPreparing, otrpWatchingAndScanning);
  
  TOmniTask = class
  private
    FID: string;
    FTaskType: TOmniTaskType;
    FName: string;
    FSourcePath: string;
    FTargetPath: string;
    FStatus: TOmniTaskStatus;
    FProgress: Single;
    FCurrentFile: string;
    FEnabled: Boolean;
    FAutoResume: Boolean;
    FLastSync: TDateTime;
    FRuntimePhase: TOmniTaskRuntimePhase;
    FLocalTaskData: TLocalTaskData;
    FRemoteTaskData: TRemoteTaskData;
    FCloudTaskData: TCloudTaskData;
    FWatcherHealthText: string;
  public
    property ID: string read FID write FID;
    property TaskType: TOmniTaskType read FTaskType write FTaskType;
    property Name: string read FName write FName;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    property Status: TOmniTaskStatus read FStatus write FStatus;
    property Progress: Single read FProgress write FProgress;
    property CurrentFile: string read FCurrentFile write FCurrentFile;
    property Enabled: Boolean read FEnabled write FEnabled;
    property AutoResume: Boolean read FAutoResume write FAutoResume;
    property LastSync: TDateTime read FLastSync write FLastSync;
    property RuntimePhase: TOmniTaskRuntimePhase read FRuntimePhase write FRuntimePhase;
    property LocalTaskData: TLocalTaskData read FLocalTaskData write FLocalTaskData;
    property RemoteTaskData: TRemoteTaskData read FRemoteTaskData write FRemoteTaskData;
    property CloudTaskData: TCloudTaskData read FCloudTaskData write FCloudTaskData;
    property WatcherHealthText: string read FWatcherHealthText write FWatcherHealthText;
  end;
  
  TTaskChangeEvent = procedure(Sender: TObject; Task: TOmniTask) of object;
  TTaskProgressEvent = procedure(Sender: TObject; Task: TOmniTask; Progress: Single; const CurrentFile: string) of object;
  TLogEvent = procedure(Sender: TObject; const Message: string; Level: Integer) of object;

  // WO-002 R4: UI / IPC subscribers decide conflicts asynchronously. The
  // core layer never shows a modal dialog itself.
  TTaskCloudConflictEvent = procedure(Sender: TObject; const ATaskID: string;
    const AConflict: TConflictInfo; var AResolution: TConflictResolution;
    var AApplyToAll: Boolean; var AHandled: Boolean) of object;

  TPendingTaskConflict = record
    ConflictID: string;
    TaskID: string;
    Info: TConflictInfo;
    DetectedAt: TDateTime;
  end;
  
  // 进度回调辅助类 - 用于将匿名过程包装为 TSyncProgressEvent
  TSyncProgressHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskID: string;
    FLastUpdateTime: Cardinal;  // 上次更新时间
    FLastPercent: Single;       // 上次进度百分比
    procedure HandleProgress(const P: uSyncEngine.TSyncProgress);
  public
    constructor Create(ATaskManager: TObject; const ATaskID: string);
  end;
  
  // 完成回调辅助类 - 用于将同步完成事件转发到 UI 日志
  TSyncCompleteHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskID: string;
    FTaskName: string;
    procedure HandleComplete(Success: Boolean; const Msg: string);
  public
    constructor Create(ATaskManager: TObject; const ATaskID, ATaskName: string);
  end;
  
  // 日志回调辅助类 - 用于将同步引擎文件级日志转发到 UI
  TSyncLogHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskName: string;
    FLastUITick: Cardinal;  // 上一条放行到 UI 的日志时刻（按时间节流用）
    procedure HandleLog(const Msg: string; Level: Integer);
  public
    constructor Create(ATaskManager: TObject; const ATaskName: string);
  end;

  { 已停止但防抖线程尚未退出的实时引擎。TSyncTask.StopRealtime 的有界等待超时后
    引擎不能被释放（线程还在跑），但也不能丢引用（否则没人再等它、也没人释放它
    关联的数据库连接）。防抖线程退出前会读取消事件（IsCancelled）并触发
    OnProgress/OnComplete/OnLog 回调，因此取消令牌与三个 helper 也必须随引擎一起
    保留，否则就是 use-after-free；全部对象由 ReclaimDrainedRealtimeEngines
    在线程退出后统一释放。 }
  TDrainingRealtimeEngine = record
    TaskID: string;
    TaskName: string;
    Engine: uSyncEngine.TSyncTask;
    Database: TSyncDatabase;
    CancelEvent: TEvent;
    ProgressHelper: TSyncProgressHelper;
    CompleteHelper: TSyncCompleteHelper;
    LogHelper: TSyncLogHelper;
  end;

  TTaskManager = class
  private
    FLocalTasks: TObjectList<TOmniTask>;
    FRemoteTasks: TObjectList<TOmniTask>;
    FCloudTasks: TObjectList<TOmniTask>;
    FSyncEngine: TSyncEngine;
    FSyncDatabase: TSyncDatabase;
    FSyncthingProcess: TSyncthingProcess;
    FSyncthingAPI: TSyncthingAPI;
    // WO-002 R3 返工：暖机线程用 TManagedWorker 托管，取消 -> 有界等待 -> 释放
    // （超时则 Evacuate）三步内聚，避免裸 TThread 的无界 WaitFor 把关闭流程
    // 交给一次不可中断的 Syncthing HTTP 探测。
    FSyncthingWarmupThread: TManagedWorker;
    // 开机三步编排线程（局域网 → Syncthing 远程 → 网盘）及其取消事件
    FStartAllTasksThread: TThread;
    FStartAllTasksCancel: TEvent;
    FStartAllTasksRunning: Integer;
    // True = 编排线程在关闭时仍未结束 ⇒ Destroy 不得释放共享任务状态（MASTER-006 §2）
    FOrchestrationOutlivedShutdown: Boolean;
    // True = 暖机 worker 在关闭窗口内没能结束，已被 Evacuate 进隔离区。它仍在跑
    // WarmupSyncthing 的工作体，会继续访问 FSyncthingWarmupLock / FSyncthingAPI /
    // FBulkTaskOpLock / FLocalTasks / FRemoteTasks / FSyncDatabase —— 与编排线程
    // 超时是同一类问题，取舍也一样：整块跳过释放，并由 FreeInstance 阻断 FreeMem。
    // 只在 ReleaseSyncthingWarmupThread 的 Evacuate 分支置位。
    FWarmupOutlivedShutdown: Boolean;
    // 暖机 worker「已进入工作体」的握手事件。RTL 的 ThreadProc 在 Terminated 已
    // 置位时会整段跳过 Execute，工作体没跑、Finished 永不发布，隔离区就永远扫不掉
    // 该 worker。所以必须先等它确认已在执行，再发 Cancel（与 uAgentHost 一致）。
    FSyncthingWarmupStarted: TEvent;
    // 暖机对象的读写锁 + "已请求未结束"标记。后者覆盖 Agent 只排队 spawn、
    // 线程对象要等 worker 轮到执行才赋值的窗口——编排线程若在那窗口里读到 nil
    // 就会整段跳过等待，与暖机并发无锁写同一批集合（MASTER-006 §3）。
    FSyncthingWarmupLock: TCriticalSection;
    FSyncthingWarmupBusy: Boolean;
    // 串行化"批量任务操作"（RestorePersistedLocalTasks / RefreshRemoteTasksFromSyncthing）：
    // 暖机线程与开机编排线程都会调用它们，都会写 FRemoteTasks/FLocalTasks/
    // FRunningTaskIDs/FCancelTokens/FRealtimeEngines。等待标志覆盖常见路径，
    // 这把锁兜住"等待被跳过"的残余窗口；叶子锁，不跨等待、不在持锁期间获取其它锁。
    FBulkTaskOpLock: TCriticalSection;
    // 运行登记锁（叶子锁）：FRunningTaskIDs / FRealtimeEngines 被 IPC 线程、
    // worker 线程、主线程队列回调与开机编排线程并发读写，TDictionary 非线程安全。
    // 旧实现 IsTaskRunning 无锁读，与 Start/Stop 的写并发 ⇒ 撕裂读/AV 风险
    // （MASTER-006 §4.4）。
    FRunningStateLock: TCriticalSection;
    FSyncthingConnectLock: TCriticalSection;
    FDataPath: string;
    FRunningTaskIDs: TList<string>;
    FCancelTokens: TDictionary<string, TEvent>;  // 取消令牌
    FLocalWorkerThreads: TDictionary<string, TThread>;  // 本地任务后台线程
    FRealtimeEngines: TDictionary<string, uSyncEngine.TSyncTask>;  // 实时同步引擎
    FRealtimeDatabases: TDictionary<string, TSyncDatabase>;  // 实时同步数据库连接
    FRealtimeEnginesDraining: TList<TDrainingRealtimeEngine>;  // 防抖线程未退出、暂不能释放的引擎
    FRealtimeEnginesDrainingLock: TCriticalSection;  // 回收集合可由 Agent IPC 线程与 worker 完成回调并发写入
    FProgressHelpers: TObjectDictionary<string, TSyncProgressHelper>;  // 进度回调辅助类
    FCompleteHelpers: TObjectDictionary<string, TSyncCompleteHelper>;  // 完成回调辅助类
    FLogHelpers: TObjectDictionary<string, TSyncLogHelper>;  // 日志回调辅助类
    FDispatchLogOnMainThread: Boolean;
    FIsDestroying: Boolean;
    // WO-003 R2: worker/IPC 线程投递到主线程的回调必须绑生命周期——管理器销毁后
    // 回调若仍解引用 Self 就是 UAF。Destroy 开头 Detach，闸门会等在途回调跑完。
    FAsyncLifetime: IAsyncLifetime;
    FRealtimeStartupScanLock: TCriticalSection;
    FRealtimeStartupScanActive: Integer;
    FMaxConcurrentRealtimeStartupScans: Integer;
    FRealtimeStartupScanDelayMs: Cardinal;
    FLastSyncthingDeviceListError: string;
    FLastSyncthingDeviceListErrorTick: UInt64;
    FOnTaskAdded: TTaskChangeEvent;
    FOnTaskRemoved: TTaskChangeEvent;
    FOnTaskUpdated: TTaskChangeEvent;
    FOnTaskProgress: TTaskProgressEvent;
    FOnLog: TLogEvent;
    FOnCloudConflict: TTaskCloudConflictEvent;
    FPendingConflicts: TList<TPendingTaskConflict>;
    FPendingConflictsLock: TCriticalSection;

    function GetAsyncLifetime: IAsyncLifetime;
    procedure LoadLocalTasks;                // 从 DataDB 加载
    procedure SaveLocalTasks;                // 兼容旧调用，现为 no-op（任务持久化由 DataDB 负责）
    procedure LoadRemoteTasks;               // 从 Syncthing 配置/API 还原
    procedure LoadCloudTasks;                // 从 DataDB 加载
    procedure SaveCloudTasks;                // 持久化到 DataDB
    // AMigrated = 本次解析把 legacy(v1) 明文凭据迁成了引用名，调用方据此回写库。
    function TryApplyCloudTaskPayloadJSON(ATask: TOmniTask;
      const APayloadJSON: string; out AMigrated: Boolean): Boolean;
    function BuildCloudTaskRecord(const ATask: TOmniTask): uSyncDatabase.TCloudTaskRecord;
    /// <summary>
    /// 更新任务时以库内已存凭据为基线：入参里为空的凭据字段一律视为"保持原值"。
    /// 编辑路径收到的常常是脱敏后的 payload（凭据键缺失 -> 解析成空串），
    /// 若直接落库就会把 s3SecretKeyRef 之类的引用抹成空串，任务下次加载就丢了密钥。
    /// </summary>
    function PreserveStoredSecrets(const AStored, AIncoming: TCloudTaskData): TCloudTaskData;
    function GenerateTaskID: string;
    procedure DoLog(const AMessage: string; ALevel: Integer = 0);
    procedure DoLogSync(const AMessage: string; ALevel: Integer);
    procedure DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
    function GetDefaultSyncthingConfigPath: string;
    procedure SeedSyncthingConfigIfNeeded(const ATargetConfigPath: string);
    function EnsureSyncthingApiReady: Boolean;
    function EnsureSyncthingConnected: Boolean;
    function LoadSyncthingDevicesFromConfig: TObjectList<TSTDevice>;
    function GetConfigSyncthingLocalDeviceID: string;
    procedure HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);
    procedure HandleSyncthingError(Sender: TObject; const AError: string);
    procedure RecordTaskMRU(Task: TOmniTask);
    procedure ReleaseLocalWorkerThread(const TaskID: string; AThread: TThread);
    procedure ReclaimDrainedRealtimeEngines;
    function RetainDrainingRealtimeEngine(const TaskID, TaskName: string;
      AEngine: uSyncEngine.TSyncTask; ADatabase: TSyncDatabase): Boolean;
    function IsRealtimeEngineDraining(const TaskID: string): Boolean;
    procedure ReleaseSyncthingWarmupThread;
    procedure ReleaseStartAllTasksThread;
    function IsStartAllCancelled: Boolean;
    procedure StartAllTasksInOrderWorker;
    function WaitForLocalTasksReady(ATimeoutMs: Cardinal): Boolean;
    procedure StartRemoteTasksInOrder;
    function WaitForRemoteTasksSettled(const AStartedIDs: TArray<string>;
      ATimeoutMs: Cardinal): Boolean;
    procedure StartCloudTasksInOrder;
    procedure RefreshRemoteTasksFromSyncthing;
    function WaitForRealtimeStartupScanSlot(const ACancelEvent: TEvent): Boolean;
    procedure ReleaseRealtimeStartupScanSlot;
    function WaitForCancelableDelay(const ACancelEvent: TEvent; ADelayMs: Cardinal): Boolean;
    procedure LogSyncthingDeviceListErrorThrottled(const ADetail: string);
    function GetLegacyLocalTaskRuntimeStatePath: string;
    procedure MigrateLegacyLocalTaskRuntimeState;
    function BuildLocalTaskSignature(const Data: TLocalTaskData): string;
    function FindDuplicateLocalTask(const Data: TLocalTaskData; const IgnoreTaskID: string = ''): TOmniTask;
    procedure SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
    function ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
  public
    constructor Create(const ADataPath: string;
      ADeferSyncthingBootstrap: Boolean = False);
    destructor Destroy; override;
    // WO-002 R3 返工：Delphi 的 destructor 即使 Exit 跳过 inherited，编译器仍会在
    // 尾声调用 FreeInstance -> FreeMem(Self)。Destroy 里"编排线程还在跑就不释放"
    // 的分支必须同时阻断 FreeMem，否则后台线程写回的就是已回收内存（UAF）。
    procedure FreeInstance; override;
    /// <summary>
    /// 诊断口径：因后台线程（编排 / 暖机 worker）在关闭时仍未退出、主动放弃释放
    /// 实例（阻断 FreeMem）的次数。与 TManagedWorker.QuarantinedWorkerCount 同性质，
    /// 供门禁断言"确实走了保留路径"，而不是释放后又被后台线程继续写。
    /// </summary>
    class function RetainedInstanceCount: Integer; static;
    /// <summary>
    /// 仅供单测：把"暖机 worker 在关闭时未退出"这一状态置位，从而确定性地覆盖
    /// Destroy / FreeInstance 的保留分支（真实触发需要一次卡住 20s 的 Syncthing
    /// HTTP 探测，不适合放进门禁）。生产代码唯一的置位点是
    /// ReleaseSyncthingWarmupThread 的 Evacuate 分支。
    /// </summary>
    procedure MarkWarmupOutlivedShutdownForTest;
    // 由 Agent 的 QueueTaskManagerWarmup 在 spawn 之前调用：把"暖机已请求"这个
    // 事实立刻置位，编排线程才能覆盖"worker 还没被调度"的窗口（MASTER-006 §3）。
    // NOTE(WO-20261028-CRASH-013): 原本声明在 private 段，但 uAgentHost 需要从
    // 外部调用，导致 DeepSync.Agent.dpr 编译失败（E2361）。此处仅调整可见性，
    // 不改任何行为。
    procedure NoteWarmupRequested;
    function IsWarmupInProgress: Boolean;
    procedure BeginShutdown;                 // 快速关闭：仅发送取消信号
    procedure WarmupSyncthing;
    procedure RestorePersistedLocalTasks;
    // 开机三步编排：先局域网（等监听建立+首扫开始）→ 再 Syncthing 远程（有界等待稳态）
    // → 最后网盘。每步都有超时上界，任一步卡住不阻塞后面；整体可取消。
    procedure StartAllTasksInOrder;
    
    function AddLocalTask(const Data: TLocalTaskData): TOmniTask;
    function UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
    function DeleteLocalTask(const TaskID: string): Boolean;
    procedure StartLocalTask(const TaskID: string);
    function StopLocalTask(const TaskID: string): Boolean;
    
    function AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
    function UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
    function DeleteRemoteTask(const TaskID: string): Boolean;
    procedure StartRemoteTask(const TaskID: string);
    procedure StopRemoteTask(const TaskID: string);
    
    function AddCloudTask(const Data: TCloudTaskData): TOmniTask;
    function UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
    function DeleteCloudTask(const TaskID: string): Boolean;
    procedure StartCloudTask(const TaskID: string);
    procedure StopCloudTask(const TaskID: string);
    
    function GetSyncthingDevices: TArray<TSTDevice>;
    function AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
    function RemoveSyncthingDevice(const ADeviceID: string): Boolean;
    function GetSyncthingDeviceList: TObjectList<TSTDevice>;
    function GetSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
    function GetSyncthingLocalDeviceID: string;
    function IsSyncthingProcessRunning: Boolean;
    procedure ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string = '');
    function EnsureSyncthingProcessReady: Boolean;
    
    function GetLocalTasks: TArray<TOmniTask>;
    function GetRemoteTasks: TArray<TOmniTask>;
    function GetRemoteTasksSnapshot: TArray<TOmniTask>;
    function GetCloudTasks: TArray<TOmniTask>;
    function GetAllTasks: TArray<TOmniTask>;
    function GetTaskByID(const TaskID: string): TOmniTask;
    
    function GetRunningCount: Integer;
    function GetPausedCount: Integer;
    function GetTotalTaskCount: Integer;
    function IsTaskRunning(const TaskID: string): Boolean;
    function IsSyncthingInstalled: Boolean;
    function GetSyncthingPath: string;
    function GetSyncthingStatusDetail: string;

    // Returns True when an asynchronous subscriber supplied the decision.
    // Without one, the conflict is queued for the UI process and the item is
    // skipped so a headless Agent can never block on a modal dialog.
    function BuildCloudTaskPayloadJSON(const ATask: TOmniTask): string;
    function HandleCloudConflict(const ATaskID: string;
      const AConflict: TConflictInfo; out AResolution: TConflictResolution;
      out AApplyToAll: Boolean): Boolean;
    function GetPendingConflicts: TArray<TPendingTaskConflict>;
    /// <summary>
    /// M2.5：复用 TaskManager 已打开的连接读取同步历史。DB 路径由本类统一解析，
    /// 不能在 AgentHost 里另开连接重复推导（会与 DB2.Path 归一逻辑分叉）。
    /// ATaskID &lt;= 0 表示跨任务汇总（由 Agent 侧限量）。
    /// </summary>
    function GetSyncHistory(const ATaskID: Integer;
      const ALimit: Integer): TArray<uSyncDatabase.TSyncHistory>;
    /// <summary>
    /// M2.5：以稳定 ConflictID 出队一条待决冲突，避免列表顺序在弹窗/IPC 期间漂移。
    /// 查找与删除在同一锁内完成；重复或过期 ID 返回 False，不会误删新冲突。
    /// </summary>
    function ResolvePendingConflict(const AConflictID: string;
      out APending: TPendingTaskConflict): Boolean;

    class function BuildCloudSecretName(const ATaskID,
      AField: string): string; static;
    class procedure StoreCloudSecret(const AName, APlainValue: string); static;
    /// <summary>删除任务时连带清掉 DeepSync.CloudTask.&lt;id&gt;.* 的密钥行。</summary>
    procedure DeleteCloudTaskSecrets(const ATaskID: string);
    class function LoadCloudSecret(const AName: string): string; static;
    class function StoreCloudCredential(const ATaskID, AField,
      APlainValue: string): string; static;

    property OnCloudConflict: TTaskCloudConflictEvent read FOnCloudConflict
      write FOnCloudConflict;
    property OnTaskAdded: TTaskChangeEvent read FOnTaskAdded write FOnTaskAdded;
    property OnTaskRemoved: TTaskChangeEvent read FOnTaskRemoved write FOnTaskRemoved;
    property OnTaskUpdated: TTaskChangeEvent read FOnTaskUpdated write FOnTaskUpdated;
    property OnTaskProgress: TTaskProgressEvent read FOnTaskProgress write FOnTaskProgress;
    property OnLog: TLogEvent read FOnLog write FOnLog;
    property DispatchLogOnMainThread: Boolean read FDispatchLogOnMainThread write FDispatchLogOnMainThread;
    { WO-003 R2：把 worker 线程的结果投递到主线程。取代原先散落的线程内联队列调用：
      ForceQueue 保证投递不被丢弃，生命周期闸门保证管理器销毁后回调不再执行。 }
    procedure QueueToMainThread(const AProc: TAsyncProc);
    procedure DetachAsyncLifetime;
    property SyncthingAPI: TSyncthingAPI read FSyncthingAPI;
  end;

implementation

uses
  System.DateUtils,
  System.Math,
  System.Hash,
  System.NetEncoding,
  System.RegularExpressions,
  System.Variants,
  Xml.XMLDoc,
  Xml.XMLIntf,
  DeepBase.Manager,
  DeepBase.Config,
  DeepBase.i18n,
  DeepBase.Security,
  DeepBase.MRU,
  uAppConfig,
  uDeepSyncUnlock,



  uCloudStorageFactory,
  uS3Client,
  uS3SyncProvider,
  uStoragePaths, uI18nText;

// WO-002 R3 返工2：因后台线程未退出而阻断 FreeMem 的累计次数（诊断口径）。
// 用单元级变量而不是类字段：FreeInstance 在实现段，读它没有额外可见性代价，
// 也不必为它改动类布局。
var
  GRetainedInstanceCount: Integer = 0;

const
  DATA_SUBDIR = 'data';

  // 暖机 worker「已进入工作体」握手的等待上界。工作体第一条语句就是上报，正常在
  // 微秒级；500ms 只是容忍极端调度延迟。BeginShutdown 与 ReleaseSyncthingWarmupThread
  // 共用：Terminated 早于首次调度会让 RTL 整段跳过 Execute，worker 便永不发布
  // Finished，隔离区永远扫不掉它。
  SYNCTHING_WARMUP_START_ACK_MS = 500;

  // 开机三步编排的步间超时上界：任一步卡住不得阻塞后面所有任务（用户要"自动"，
  // 不是"互相等到死"）。局域网只等"监听建立+首扫开始"，远程只等 Syncthing
  // 接受配置进入稳态，都不等首轮同步完成。
  START_ALL_LOCAL_READY_TIMEOUT_MS = 15000;
  START_ALL_REMOTE_SETTLE_TIMEOUT_MS = 15000;

function GetTaskManagerTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function GetSyncthingFailureDetails(const AProcess: TSyncthingProcess;
  const AApi: TSyncthingAPI): string;
begin
  Result := '';
  if Assigned(AProcess) and (Trim(AProcess.LastError) <> '') then
    Exit(Trim(AProcess.LastError));
  if Assigned(AApi) and (Trim(AApi.LastError) <> '') then
    Exit(Trim(AApi.LastError));
end;

{ TSyncProgressHelper }

constructor TSyncProgressHelper.Create(ATaskManager: TObject; const ATaskID: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskID := ATaskID;
  FLastUpdateTime := 0;
  FLastPercent := -1;
end;

procedure TSyncProgressHelper.HandleProgress(const P: uSyncEngine.TSyncProgress);
var
  Mgr: TTaskManager;
  ProgressTask: TOmniTask;
  CurrentTime: Cardinal;
  ShouldUpdate: Boolean;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;
  
  // 节流：每 200ms 或进度变化超过 2% 才更新 UI
  CurrentTime := TThread.GetTickCount;
  ShouldUpdate := (CurrentTime - FLastUpdateTime >= 200) or  // 时间间隔
                  (Abs(P.Percent - FLastPercent) >= 2) or    // 进度变化
                  (P.Percent >= 100);                        // 完成时必须更新
  
  if not ShouldUpdate then Exit;
  
  FLastUpdateTime := CurrentTime;
  FLastPercent := P.Percent;

  if not Mgr.FDispatchLogOnMainThread then
  begin
    ProgressTask := Mgr.GetTaskByID(FTaskID);
    if Assigned(ProgressTask) then
    begin
      ProgressTask.FProgress := P.Percent;
      ProgressTask.FCurrentFile := P.CurrentFile;
      if Assigned(Mgr.FOnTaskUpdated) then
        Mgr.FOnTaskUpdated(Mgr, ProgressTask);
    end;
    Exit;
  end;

  // 必须投递到主线程：本回调运行在同步 worker 线程上，排到 worker 自己的队列后它
  // 一直在拷文件、从不 CheckSynchronize，UI 托管路径下进度永不推进。
  Mgr.QueueToMainThread(
    procedure
    begin
      if Mgr.FIsDestroying then Exit;
      ProgressTask := Mgr.GetTaskByID(FTaskID);
      if Assigned(ProgressTask) then
      begin
        ProgressTask.FProgress := P.Percent;
        ProgressTask.FCurrentFile := P.CurrentFile;
        if Assigned(Mgr.FOnTaskUpdated) then
          Mgr.FOnTaskUpdated(Mgr, ProgressTask);
      end;
    end);
end;

{ TSyncCompleteHelper }

constructor TSyncCompleteHelper.Create(ATaskManager: TObject; const ATaskID, ATaskName: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskID := ATaskID;
  FTaskName := ATaskName;
end;

procedure TSyncCompleteHelper.HandleComplete(Success: Boolean; const Msg: string);
var
  Mgr: TTaskManager;
  LogLevel: Integer;
  ProgressTask: TOmniTask;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;

  ProgressTask := Mgr.GetTaskByID(FTaskID);
  if Assigned(ProgressTask) then
  begin
    ProgressTask.FCurrentFile := '';
    if Success then
    begin
      ProgressTask.FProgress := 100;
      ProgressTask.FLastSync := Now;
    end;
    if Assigned(Mgr.FOnTaskUpdated) then
    begin
      if Mgr.FDispatchLogOnMainThread then
        Mgr.QueueToMainThread(
          procedure
          begin
            if not Mgr.FIsDestroying and Assigned(Mgr.FOnTaskUpdated) then
              Mgr.FOnTaskUpdated(Mgr, ProgressTask);
          end)
      else
        Mgr.FOnTaskUpdated(Mgr, ProgressTask);
    end;
  end;

  if Success then
    LogLevel := 0
  else
    LogLevel := 2;

  // 记录同步结果到 UI 日志
  if Msg <> '' then
    Mgr.DoLog(Format('[%s] %s', [FTaskName, Msg]), LogLevel)
  else if Success then
    Mgr.DoLog(TrFmt('TaskManager.Core.SyncCompleted', '同步完成: %s', [FTaskName]), 0)
  else
    Mgr.DoLog(TrFmt('TaskManager.Core.SyncFailed', '同步失败: %s', [FTaskName]), 2);
end;

{ TSyncLogHelper }

constructor TSyncLogHelper.Create(ATaskManager: TObject; const ATaskName: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskName := ATaskName;
  FLastUITick := 0;
end;

procedure TSyncLogHelper.HandleLog(const Msg: string; Level: Integer);
const
  // UI 日志最小间隔：扫描类引擎每 N 个文件上报一次进度，全部转成 UI 日志时
  // 10 万文件 = 5000 次主线程往返 + 日志 Memo 重绘，界面明显卡顿。
  // 持久日志由 uLogger 独立落盘、不受此节流影响，诊断信息一条不丢。
  MIN_UI_LOG_INTERVAL_MS = 1000;
var
  Mgr: TTaskManager;
  NowTick: Cardinal;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;

  // 只节流 INFO 级进度日志；警告/错误是可操作信息，必须立即透传
  if Level <= 0 then
  begin
    NowTick := TThread.GetTickCount;
    if (FLastUITick <> 0) and (NowTick - FLastUITick < MIN_UI_LOG_INTERVAL_MS) then
      Exit;
    FLastUITick := NowTick;
  end;

  // OnLog 从后台线程调用，需要转发到主线程
  Mgr.DoLogSync(Format('[%s] %s', [FTaskName, Msg]), Level);
end;

function IsPathNested(const Path1, Path2: string): Boolean;var
  P1, P2: string;
begin
  P1 := IncludeTrailingPathDelimiter(LowerCase(Path1));
  P2 := IncludeTrailingPathDelimiter(LowerCase(Path2));
  Result := (P1 = P2) or P1.StartsWith(P2) or P2.StartsWith(P1);
end;

function NormalizeTaskPath(const APath: string): string;
begin
  Result := Trim(APath);
  if Result = '' then
    Exit('');

  Result := StringReplace(Result, '/', PathDelim, [rfReplaceAll]);
  Result := ExcludeTrailingPathDelimiter(TPath.GetFullPath(Result));
  Result := AnsiLowerCase(Result);
end;

// WO-002 R2: all cloud credentials go through DeepBase.Security (DPAPI).
// No plaintext fallback and no "encrypted" flag when the store is unavailable.
class function TTaskManager.BuildCloudSecretName(const ATaskID,
  AField: string): string;
var
  I: Integer;
begin
  if Trim(ATaskID) = '' then
    raise Exception.Create('Cannot build a cloud secret name without a task id');
  if Trim(AField) = '' then
    raise Exception.Create('Cannot build a cloud secret name without a field');
  Result := 'DeepSync.CloudTask.' + LowerCase(Trim(ATaskID)) + '.' +
    LowerCase(Trim(AField));
  // DeepBase.Security 只接受 [A-Za-z0-9_.-]；任务 ID 可能来自 GUID（含 { }），
  // 直接透传会让 SaveSecret 抛 EArgumentException('Invalid secret name format')。
  for I := 1 to Length(Result) do
    if not CharInSet(Result[I], ['a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.']) then
      Result[I] := '_';
end;

class procedure TTaskManager.StoreCloudSecret(const AName,
  APlainValue: string);
var
  UB: TDeepBaseManager;
begin
  if Trim(AName) = '' then
    raise Exception.Create('Cloud secret name is empty');

  UB := DeepBase.Manager.DeepBase;
  if (UB = nil) or (not UB.IsInitialized) or (UB.Security = nil) then
    raise Exception.Create('DeepBase.Security is unavailable; refusing to persist credential');

  DeepBase.Security.SaveSecret(AName, APlainValue,
    'DeepSync cloud task credential');
  if DeepBase.Security.LoadSecret(AName) <> APlainValue then
    raise Exception.Create('DeepBase.Security secret verification failed');
end;

class function TTaskManager.StoreCloudCredential(const ATaskID, AField,
  APlainValue: string): string;
begin
  Result := '';
  if APlainValue = '' then
    Exit;
  Result := BuildCloudSecretName(ATaskID, AField);
  StoreCloudSecret(Result, APlainValue);
end;

class function TTaskManager.LoadCloudSecret(const AName: string): string;
var
  UB: TDeepBaseManager;
begin
  if Trim(AName) = '' then
    raise Exception.Create('Cloud secret name is empty');
  UB := DeepBase.Manager.DeepBase;
  if (UB = nil) or (not UB.IsInitialized) or (UB.Security = nil) then
    raise Exception.Create('DeepBase.Security is unavailable; refusing to read credential');
  Result := DeepBase.Security.LoadSecret(AName);
end;

// 检查字符串是否是加密格式（Base64 编码的 DPAPI 数据）
function IsEncryptedCredential(const AValue: string): Boolean;
begin
  // DPAPI 加密后的 Base64 通常以特定模式开头，但最可靠的是尝试解密
  // 简单检查：如果符合 Base64 格式且较长，可能是加密的
  Result := (Length(AValue) > 100) and TRegEx.IsMatch(AValue, '^[A-Za-z0-9+/=]+$');
end;

// One-time migration: read an old in-DB value (DPAPI base64 or legacy
// plaintext), write it into DeepBase.Security and return the plaintext.
// Any failure propagates so the caller cannot silently keep storing plaintext.
function MigrateLegacyCredential(AJSON: TJSONObject; const AField,
  ASecretName: string): string;
var
  LegacyValue: string;
  EncBytes: TBytes;
begin
  Result := '';
  if not Assigned(AJSON) then
    Exit;
  LegacyValue := AJSON.GetValue<string>(AField, '');
  if LegacyValue = '' then
    Exit;

  if IsEncryptedCredential(LegacyValue) then
  begin
    EncBytes := TNetEncoding.Base64.DecodeStringToBytes(LegacyValue);
    Result := UnprotectStringDpapi(EncBytes);
  end
  else
    Result := LegacyValue;

  TTaskManager.StoreCloudSecret(ASecretName, Result);
end;

function LoadCredentialRef(AJSON: TJSONObject; const ARefField: string): string;
var
  RefName: string;
begin
  Result := '';
  if not Assigned(AJSON) then
    Exit;
  RefName := AJSON.GetValue<string>(ARefField, '');
  if RefName = '' then
    Exit;
  Result := TTaskManager.LoadCloudSecret(RefName);
end;

// 计算文件 MD5 哈希（用于与 S3 ETag 比对）
function ComputeFileMD5(const AFilePath: string): string;
var
  FileStream: TFileStream;
  Hash: THashMD5;
  Buffer: TBytes;
  BytesRead: Integer;
begin
  Result := '';
  if not TFile.Exists(AFilePath) then Exit;
  try
    FileStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
    try
      Hash := THashMD5.Create;
      SetLength(Buffer, 65536);  // 64KB 缓冲区
      repeat
        BytesRead := FileStream.Read(Buffer[0], Length(Buffer));
        if BytesRead > 0 then
          Hash.Update(Buffer, BytesRead);
      until BytesRead = 0;
      Result := Hash.HashAsString.ToLower;
    finally
      FileStream.Free;
    end;
  except
    Result := '';
  end;
end;

// 比较本地文件 MD5 与 S3 ETag 是否一致
// S3 ETag 格式为 "d41d8cd9..."（带引号）或 d41d8cd9...（不带引号）
function IsFileMatchingETag(const AFilePath, AETag: string): Boolean;
var
  LocalMD5, CleanETag: string;
begin
  Result := False;
  if not TFile.Exists(AFilePath) then Exit;
  
  // 移除 ETag 中的引号
  CleanETag := AETag;
  if CleanETag.StartsWith('"') then CleanETag := CleanETag.Substring(1);
  if CleanETag.EndsWith('"') then CleanETag := CleanETag.Substring(0, CleanETag.Length - 1);
  
  // 分片上传的文件 ETag 包含 "-N"，无法比对
  if CleanETag.Contains('-') then Exit;
  
  LocalMD5 := ComputeFileMD5(AFilePath);
  Result := SameText(LocalMD5, CleanETag);
end;

// 根据文件类型生成过滤规则（包含模式，以分号分隔）
function GetFileCategoryFilter(FileCategory: Integer): string;
begin
  case FileCategory of
    1: // 图片文件
      Result := '*.jpg;*.jpeg;*.png;*.gif;*.bmp;*.tiff;*.webp;*.svg;*.ico;*.raw;*.psd';
    2: // 音乐文件
      Result := '*.mp3;*.wav;*.flac;*.aac;*.ogg;*.wma;*.m4a;*.aiff';
    3: // 视频文件
      Result := '*.mp4;*.avi;*.mkv;*.mov;*.wmv;*.flv;*.webm;*.m4v;*.mpeg';
    4: // 文档文件
      Result := '*.doc;*.docx;*.xls;*.xlsx;*.ppt;*.pptx;*.pdf;*.txt;*.rtf;*.odt;*.ods;*.odp';
    5: // 代码项目 (IncludeAll, 排除常见编译产物)
      Result := '';
  else
    Result := '';  // 自定义/所有文件
  end;
end;

// 根据文件类型生成忽略规则（排除模式）
function GetFileCategoryIgnore(FileCategory: Integer): string;
begin
  case FileCategory of
    5: // 代码项目 - 排除编译产物和常见缓存
      Result := '*.exe;*.dll;*.obj;*.o;*.pdb;*.dcu;*.res;__pycache__;node_modules;.git;.svn;*.pyc;*.class;bin;obj;Debug;Release';
  else
    Result := '';
  end;
end;

function CompareOmniTaskRefs(const Left, Right: TOmniTask): Integer;
var
  L, R: NativeInt;
begin
  L := NativeInt(Left);
  R := NativeInt(Right);
  if L < R then
    Exit(-1);
  if L > R then
    Exit(1);
  Result := 0;
end;

constructor TTaskManager.Create(const ADataPath: string;
  ADeferSyncthingBootstrap: Boolean);
const
  TASKMANAGER_DB_CONNECT_RETRY_COUNT = 8;
  TASKMANAGER_DB_CONNECT_RETRY_DELAY_MS = 200;
var
  DBPath: string;
  RelDbPath: string;
  NormalizedRelDbPath: string;
  OldDBPath: string;
  DataDir: string;
  NormalizedExplicitDataDir: string;
  NormalizedDeepBaseDataDir: string;
  DefaultSyncthingConfigPath: string;
  ConfiguredSyncthingPath: string;
  ConfiguredSyncthingConfigPath: string;
  ConfiguredSyncthingBaseURL: string;
  UseManagedSyncthingConfig: Boolean;
  UB: TDeepBaseManager;
  InitStage: string;
  TaskComparer: IComparer<TOmniTask>;
  ConnectAttempt: Integer;
  Connected: Boolean;
  UseExplicitDataPath: Boolean;
  ShouldBootstrapSyncthing: Boolean;
begin
  inherited Create;
  InitStage := 'collections';
  try
    // Use explicit comparer to avoid relying on generic default comparer bootstrap timing.
    TaskComparer := TComparer<TOmniTask>.Construct(CompareOmniTaskRefs);
    FLocalTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FRemoteTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FCloudTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FRunningTaskIDs := TList<string>.Create;
    FCancelTokens := TDictionary<string, TEvent>.Create;
    FLocalWorkerThreads := TDictionary<string, TThread>.Create;
    FRealtimeEngines := TDictionary<string, uSyncEngine.TSyncTask>.Create;
    FRealtimeDatabases := TDictionary<string, TSyncDatabase>.Create;
    FRealtimeEnginesDraining := TList<TDrainingRealtimeEngine>.Create;
    FRealtimeEnginesDrainingLock := TCriticalSection.Create;
    FProgressHelpers := TObjectDictionary<string, TSyncProgressHelper>.Create([doOwnsValues]);
    FCompleteHelpers := TObjectDictionary<string, TSyncCompleteHelper>.Create([doOwnsValues]);
    FLogHelpers := TObjectDictionary<string, TSyncLogHelper>.Create([doOwnsValues]);
    FPendingConflicts := TList<TPendingTaskConflict>.Create;
    FPendingConflictsLock := TCriticalSection.Create;
    FOnCloudConflict := nil;
    FStartAllTasksThread := nil;
    FStartAllTasksCancel := nil;
    FStartAllTasksRunning := 0;
    FOrchestrationOutlivedShutdown := False;
    FWarmupOutlivedShutdown := False;
    FDispatchLogOnMainThread := True;
    FIsDestroying := False;
    FRealtimeStartupScanLock := TCriticalSection.Create;
    FRealtimeStartupScanActive := 0;
    FMaxConcurrentRealtimeStartupScans := EnsureRange(
      GetConfigInt('Sync.RealtimeStartupScanMaxConcurrent', 2), 1, 8);
    // 启动后要立即同步：监控器已先行启动（变化不会丢），这里只留一点点让 UI
    // 就绪的时间。真正的磁盘 IO 节流由上面的并发槽位负责，固定延迟只会叠加
    // "看到任务在跑但迟迟不同步"的感知时延。
    FRealtimeStartupScanDelayMs := Cardinal(Max(
      0, GetConfigInt('Sync.RealtimeStartupScanDelayMs', 200)));
    FLastSyncthingDeviceListError := '';
    FLastSyncthingDeviceListErrorTick := 0;
    FSyncthingWarmupThread := nil;

    InitStage := 'resolve-db-path';
    // 优先走 DeepBase 配置；若 DeepBase 未初始化，则回退到 ADataPath（便于测试与独立运行）
    UB := DeepBase.Manager.DeepBase;
    NormalizedExplicitDataDir := NormalizeDirectoryPath(ADataPath);
    NormalizedDeepBaseDataDir := '';
    if Assigned(UB) and UB.IsInitialized then
      NormalizedDeepBaseDataDir := NormalizeDirectoryPath(ResolveDataDirectory(UB.RootPath));
    UseExplicitDataPath := (NormalizedExplicitDataDir <> '') and
      ((NormalizedDeepBaseDataDir = '') or
       (not SameText(NormalizedExplicitDataDir, NormalizedDeepBaseDataDir)));

    if UseExplicitDataPath then
    begin
      DataDir := EnsureDataDirectory(ADataPath);
      DBPath := TPath.Combine(DataDir, 'deepsync.db');
    end
    else if Assigned(UB) then
    begin
      if UB.IsInitialized then
      begin
        RelDbPath := GetConfig('DB2.Path', '');
        if RelDbPath = '' then
          NormalizedRelDbPath := DATA_SUBDIR + PathDelim + 'deepsync.db'
        else if TPath.IsRelativePath(RelDbPath) then
        begin
          if SameText(ExtractFileName(ExcludeTrailingPathDelimiter(TPath.GetDirectoryName(RelDbPath))), 'data') then
            NormalizedRelDbPath := RelDbPath
          else
            NormalizedRelDbPath := TPath.Combine(DATA_SUBDIR, TPath.GetFileName(RelDbPath));
        end
        else
          NormalizedRelDbPath := TPath.Combine('data', TPath.GetFileName(RelDbPath));

        if not SameText(NormalizedRelDbPath, RelDbPath) then
          SetConfig('DB2.Path', NormalizedRelDbPath);

        if RelDbPath = '' then
          OldDBPath := ''
        else if TPath.IsRelativePath(RelDbPath) then
          OldDBPath := TPath.Combine(UB.RootPath, RelDbPath)
        else
          OldDBPath := RelDbPath;

        DataDir := EnsureDataDirectory(UB.RootPath);
        DBPath := TPath.Combine(DataDir, TPath.GetFileName(NormalizedRelDbPath));
        if OldDBPath <> '' then
          MoveFileToDataDirectory(OldDBPath, DBPath);
      end
      else
      begin
        if ADataPath <> '' then
        begin
          DataDir := EnsureDataDirectory(ADataPath);
          DBPath := TPath.Combine(DataDir, 'deepsync.db');
        end
        else
        begin
          DataDir := EnsureDataDirectory(TPath.GetTempPath);
          DBPath := TPath.Combine(DataDir, 'deepsync.db');
        end;
      end;
    end
    else
    begin
      if ADataPath <> '' then
      begin
        DataDir := EnsureDataDirectory(ADataPath);
        DBPath := TPath.Combine(DataDir, 'deepsync.db');
      end
      else
      begin
        DataDir := EnsureDataDirectory(TPath.GetTempPath);
        DBPath := TPath.Combine(DataDir, 'deepsync.db');
      end;
    end;

    InitStage := 'prepare-data-dir';
    FDataPath := TPath.GetDirectoryName(DBPath);
    if (FDataPath <> '') and not TDirectory.Exists(FDataPath) then
      TDirectory.CreateDirectory(FDataPath);

    InitStage := 'open-database';
    Connected := False;
    for ConnectAttempt := 1 to TASKMANAGER_DB_CONNECT_RETRY_COUNT do
    begin
      FreeAndNil(FSyncDatabase);
      FSyncDatabase := TSyncDatabase.Create(DBPath);
      if FSyncDatabase.Connect then
      begin
        Connected := True;
        Break;
      end;

      if ConnectAttempt < TASKMANAGER_DB_CONNECT_RETRY_COUNT then
      begin
        InitStage := Format('open-database-retry-%d', [ConnectAttempt]);
        Sleep(TASKMANAGER_DB_CONNECT_RETRY_DELAY_MS * ConnectAttempt);
      end;
    end;
    if not Connected then
      raise Exception.CreateFmt('Unable to connect sync database: %s', [DBPath]);
    FSyncEngine := TSyncEngine.CreateWithDatabase(nil, FSyncDatabase);

    InitStage := 'init-syncthing';
    // 初始化 Syncthing 进程管理和 API
    FSyncthingConnectLock := TCriticalSection.Create;
    FSyncthingWarmupLock := TCriticalSection.Create;
    FSyncthingWarmupBusy := False;
    // 自动重置事件：每一代暖机 worker 在 Start 之前显式 Reset，避免上一代的
    // SetEvent 让本代的"已启动"判断失真。
    FSyncthingWarmupStarted := TEvent.Create(nil, False, False, '');
    FBulkTaskOpLock := TCriticalSection.Create;
    FRunningStateLock := TCriticalSection.Create;
    FSyncthingProcess := TSyncthingProcess.Create;
    FSyncthingAPI := TSyncthingAPI.Create;

    ShouldBootstrapSyncthing := (not ADeferSyncthingBootstrap) and (not UseExplicitDataPath);
    if UseExplicitDataPath then
    begin
      ConfiguredSyncthingPath := '';
      ConfiguredSyncthingConfigPath := '';
      ConfiguredSyncthingBaseURL := '';
    end
    else
    begin
      ConfiguredSyncthingPath := ResolveOptionalPathFromRoot(GetConfig('Syncthing.Path', ''));
      ConfiguredSyncthingConfigPath := ResolveOptionalPathFromRoot(
        GetConfig('Syncthing.ConfigPath', ''));
      ConfiguredSyncthingBaseURL := Trim(GetConfig('Syncthing.BaseURL', ''));
    end;

    if ConfiguredSyncthingPath <> '' then
      FSyncthingProcess.SyncthingPath := ConfiguredSyncthingPath;
    if ConfiguredSyncthingConfigPath <> '' then
      FSyncthingProcess.ConfigPath := ConfiguredSyncthingConfigPath;
    if ConfiguredSyncthingBaseURL <> '' then
      FSyncthingProcess.GUIAddress := ConfiguredSyncthingBaseURL;

    if ShouldBootstrapSyncthing and
       ((ConfiguredSyncthingPath <> '') or (ConfiguredSyncthingConfigPath <> '')) then
      FSyncthingProcess.FindSyncthing;

    DefaultSyncthingConfigPath := GetDefaultSyncthingConfigPath;
    UseManagedSyncthingConfig := (ConfiguredSyncthingPath = '') and
      (ConfiguredSyncthingConfigPath = '');
    if UseManagedSyncthingConfig then
    begin
      if ShouldBootstrapSyncthing then
        SeedSyncthingConfigIfNeeded(DefaultSyncthingConfigPath);
      FSyncthingProcess.ConfigPath := DefaultSyncthingConfigPath;
    end;

    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
    FSyncthingAPI.OnEvent := HandleSyncthingEvent;
    FSyncthingAPI.OnError := HandleSyncthingError;

    InitStage := 'load-local-tasks';
    LoadLocalTasks;
    InitStage := 'migrate-legacy-runtime-state';
    MigrateLegacyLocalTaskRuntimeState;
    InitStage := 'load-remote-tasks';
    if ShouldBootstrapSyncthing then
      LoadRemoteTasks
    else
      FRemoteTasks.Clear;
    InitStage := 'load-cloud-tasks';
    LoadCloudTasks;
  except
    on E: Exception do
      raise Exception.CreateFmt('TTaskManager.Create failed at [%s]: %s: %s',
        [InitStage, E.ClassName, E.Message]);
  end;
end;

function TTaskManager.GetDefaultSyncthingConfigPath: string;
begin
  if Trim(FDataPath) <> '' then
    Result := TPath.Combine(FDataPath, 'syncthing-config')
  else
    Result := GetManagedSyncthingConfigPath;
end;

procedure TTaskManager.SeedSyncthingConfigIfNeeded(const ATargetConfigPath: string);
const
  FILE_NAMES: array[0..4] of string = (
    'config.xml',
    'cert.pem',
    'key.pem',
    'https-cert.pem',
    'https-key.pem'
  );
var
  CandidateDirs: TArray<string>;
  CandidateDir: string;
  FileName: string;
  SourcePath: string;
  TargetPath: string;
begin
  if ATargetConfigPath = '' then
    Exit;

  TDirectory.CreateDirectory(ATargetConfigPath);
  if TFile.Exists(TPath.Combine(ATargetConfigPath, 'config.xml')) then
    Exit;

  CandidateDirs := GetStandardSyncthingConfigDirs;

  for CandidateDir in CandidateDirs do
  begin
    if not TFile.Exists(TPath.Combine(CandidateDir, 'config.xml')) then
      Continue;

    for FileName in FILE_NAMES do
    begin
      SourcePath := TPath.Combine(CandidateDir, FileName);
      TargetPath := TPath.Combine(ATargetConfigPath, FileName);
      if TFile.Exists(SourcePath) and not TFile.Exists(TargetPath) then
        TFile.Copy(SourcePath, TargetPath);
    end;
    Break;
  end;
end;

function TTaskManager.GetAsyncLifetime: IAsyncLifetime;
begin
  Result := FAsyncLifetime;
  if not Assigned(Result) then
  begin
    Result := TAsyncLifetime.Create(Self,
      function: Boolean
      begin
        Result := not FIsDestroying;
      end);
    FAsyncLifetime := Result;
  end;
end;

procedure TTaskManager.DetachAsyncLifetime;
var
  Lifetime: IAsyncLifetime;
begin
  Lifetime := FAsyncLifetime;
  FAsyncLifetime := nil;
  if Assigned(Lifetime) then
    Lifetime.Detach;
end;

procedure TTaskManager.QueueToMainThread(const AProc: TAsyncProc);
begin
  TAsyncLifetime.QueueGuarded(GetAsyncLifetime, AProc);
end;

procedure TTaskManager.BeginShutdown;
var
  CancelEvent: TEvent;
  Task: TOmniTask;
begin
  if FIsDestroying then
    Exit;
  FIsDestroying := True;
  DetachAsyncLifetime;
  // MASTER-007 §4.1：关闭路径上的这次读取同样纳入锁。FRunningTaskIDs 是
  // TList<string>（非线程安全），"一次性读"不等于"安全读"——与 worker 收尾回调、
  // IPC 线程的 StartLocalTask 并发时照样可能读到撕裂状态。
  if Assigned(FRunningStateLock) then
    FRunningStateLock.Enter;
  try
    if Assigned(FLocalTasks) then
      for Task in FLocalTasks do
        if Assigned(Task) and (Task.TaskType = ottLocal) and Task.Enabled and
           (Task.LocalTaskData.SyncMode = 1) and
           ((Task.Status = otsRunning) or FRunningTaskIDs.Contains(Task.ID) or
            FRealtimeEngines.ContainsKey(Task.ID)) then
          SetLocalTaskResumeState(Task.ID, True);
  finally
    if Assigned(FRunningStateLock) then
      FRunningStateLock.Leave;
  end;
  if Assigned(FSyncthingWarmupThread) then
  begin
    try
      // 先等"已进入工作体"的握手再 Terminate。Cancel 里的 Terminate 若早于首次
      // 调度，RTL 会整段跳过 Execute，worker 永不发布 Finished、永久滞留隔离区，
      // 进而把整个 TTaskManager 拖进"保留不释放"路径。握手在微秒级返回，
      // 上界 500ms，不影响"快速关闭"的定位。
      if Assigned(FSyncthingWarmupStarted) then
        FSyncthingWarmupStarted.WaitFor(SYNCTHING_WARMUP_START_ACK_MS);
      // Cancel = 置 CancelEvent + Terminate；工作体在入口与关键步之间检查
      // CancelEvent，因此这里不需要（也不能）用无界 WaitFor 去等它。
      FSyncthingWarmupThread.Cancel;
    except
    end;
    // 保留线程对象所有权到析构阶段，避免后台暖机线程仍访问 Self 时，
    // 线程引用已经丢失导致释放顺序失控。
  end;
  // 三步编排线程同理：发取消信号让步间等待立即返回，线程对象留到 Destroy 回收
  if Assigned(FStartAllTasksCancel) then
  try
    FStartAllTasksCancel.SetEvent;
  except
  end;
  try
    if Assigned(FRunningStateLock) then
      FRunningStateLock.Enter;
    try
      if Assigned(FCancelTokens) then
        for CancelEvent in FCancelTokens.Values do
          CancelEvent.SetEvent;
    finally
      if Assigned(FRunningStateLock) then
        FRunningStateLock.Leave;
    end;
  except
  end;
end;

function TTaskManager.BuildLocalTaskSignature(const Data: TLocalTaskData): string;
var
  SyncModeValue: Integer;
  SyncDirectionValue: Integer;
  FileCategoryValue: Integer;
begin
  SyncModeValue := EnsureRange(Data.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  SyncDirectionValue := EnsureRange(Data.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  FileCategoryValue := EnsureRange(Data.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));

  Result := Format('%s|%s|%d|%d|%d', [
    NormalizeTaskPath(Data.SourcePath),
    NormalizeTaskPath(Data.TargetPath),
    SyncModeValue,
    SyncDirectionValue,
    FileCategoryValue
  ]);
end;

function TTaskManager.FindDuplicateLocalTask(const Data: TLocalTaskData; const IgnoreTaskID: string): TOmniTask;
var
  Task: TOmniTask;
  Signature: string;
begin
  Result := nil;
  Signature := BuildLocalTaskSignature(Data);
  for Task in FLocalTasks do
  begin
    if Task.TaskType <> ottLocal then
      Continue;
    if (IgnoreTaskID <> '') and SameText(Task.ID, IgnoreTaskID) then
      Continue;
    if SameText(BuildLocalTaskSignature(Task.LocalTaskData), Signature) then
      Exit(Task);
  end;
end;

function TTaskManager.GetLegacyLocalTaskRuntimeStatePath: string;
begin
  if Trim(FDataPath) = '' then
    Exit('');
  Result := TPath.Combine(FDataPath, 'local_task_runtime.json');
end;

procedure TTaskManager.MigrateLegacyLocalTaskRuntimeState;
var
  RuntimeStatePath: string;
  RuntimeStateJSON: string;
  Root: TJSONObject;
  ResumeTasks: TJSONArray;
  TaskID: string;
  DbID: Integer;
  Task: TOmniTask;
  I: Integer;
begin
  RuntimeStatePath := GetLegacyLocalTaskRuntimeStatePath;
  if (RuntimeStatePath = '') or not TFile.Exists(RuntimeStatePath) then
    Exit;

  Root := nil;
  try
    try
      RuntimeStateJSON := TFile.ReadAllText(RuntimeStatePath, TEncoding.UTF8);
      Root := TJSONObject.ParseJSONValue(RuntimeStateJSON) as TJSONObject;
      if not Assigned(Root) then
        Exit;

      ResumeTasks := Root.GetValue<TJSONArray>('resumeTasks');
      if not Assigned(ResumeTasks) then
        Exit;

      for I := 0 to ResumeTasks.Count - 1 do
      begin
        TaskID := Trim(ResumeTasks.Items[I].Value);
        if TaskID = '' then
          Continue;

        Task := GetTaskByID(TaskID);
        if Assigned(Task) and (Task.TaskType = ottLocal) then
          Task.AutoResume := True;

        if TryStrToInt(TaskID, DbID) and Assigned(FSyncDatabase) then
          FSyncDatabase.UpdateSyncTaskAutoResume(DbID, True);
      end;
    except
      on E: Exception do
        DoLog(Format('Legacy runtime state migration skipped: %s', [E.Message]), 1);
    end;
  finally
    Root.Free;
    try
      TFile.Delete(RuntimeStatePath);
    except
    end;
  end;
end;

procedure TTaskManager.SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
var
  Task: TOmniTask;
  DbID: Integer;
  RuntimeStatePath: string;
begin
  if Trim(TaskID) = '' then
    Exit;

  Task := GetTaskByID(TaskID);
  if Assigned(Task) then
    Task.AutoResume := AShouldResume;

  RuntimeStatePath := GetLegacyLocalTaskRuntimeStatePath;
  if (RuntimeStatePath <> '') and TFile.Exists(RuntimeStatePath) then
    try
      TFile.Delete(RuntimeStatePath);
    except
    end;

  if TryStrToInt(TaskID, DbID) then
  begin
    try
      if Assigned(FSyncDatabase) then
        FSyncDatabase.UpdateSyncTaskAutoResume(DbID, AShouldResume);
    except
      on E: Exception do
        DoLog('Failed to persist local task auto-resume state: ' + E.Message, 1);
    end;
  end;
end;

function TTaskManager.ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
begin
  Result := Assigned(ATask) and ATask.Enabled and
    (ATask.LocalTaskData.SyncMode = 1) and ATask.AutoResume;
end;

procedure TTaskManager.LogSyncthingDeviceListErrorThrottled(const ADetail: string);
const
  DEVICE_ERROR_COOLDOWN_MS = 15000;
var
  MessageText: string;
  NowTick: UInt64;
begin
  MessageText := TrFmt('TaskManager.Core.SyncthingDeviceListGetFailed', 'Syncthing 设备列表获取失败: %s', [ADetail]);
  NowTick := GetTaskManagerTickCount;
  if SameText(FLastSyncthingDeviceListError, MessageText) and
     (FLastSyncthingDeviceListErrorTick <> 0) and
     ((NowTick - FLastSyncthingDeviceListErrorTick) < DEVICE_ERROR_COOLDOWN_MS) then
    Exit;

  FLastSyncthingDeviceListError := MessageText;
  FLastSyncthingDeviceListErrorTick := NowTick;
  DoLog(MessageText, 2);
end;

class function TTaskManager.RetainedInstanceCount: Integer;
begin
  Result := GRetainedInstanceCount;
end;

procedure TTaskManager.MarkWarmupOutlivedShutdownForTest;
begin
  FWarmupOutlivedShutdown := True;
end;

procedure TTaskManager.ReleaseSyncthingWarmupThread;
const
  // 暖机线程可能在一次 Syncthing HTTP 连接里（单次响应超时 30s）。给它的
  // 关闭窗口与编排线程同一量级，超过就隔离，绝不无界等待。
  WARMUP_RELEASE_TIMEOUT_MS = 20000;
var
  Worker: TManagedWorker;
begin
  // 锁内摘除对象：编排线程可能正在 IsWarmupInProgress 里读它，
  // 先摘再等再释放，避免它拿到已释放的线程对象。
  FSyncthingWarmupLock.Enter;
  try
    Worker := FSyncthingWarmupThread;
    FSyncthingWarmupThread := nil;
  finally
    FSyncthingWarmupLock.Leave;
  end;

  if not Assigned(Worker) then
    Exit;

  // 先握手再取消：Cancel 会 Terminate，而 RTL 的线程入口在 Terminated 已置位时
  // 整段跳过 Execute —— 工作体没跑，Finished 永不发布，隔离区就永远扫不掉它
  // （连带它捕获的一切）。等它确认"已在执行"之后再 Terminate 才有意义。
  if Assigned(FSyncthingWarmupStarted) then
    if FSyncthingWarmupStarted.WaitFor(SYNCTHING_WARMUP_START_ACK_MS) <> wrSignaled then
      try
        UBLogger.Warn('ReleaseSyncthingWarmupThread: warmup worker did not ' +
          'acknowledge start within ' + IntToStr(SYNCTHING_WARMUP_START_ACK_MS) +
          'ms; cancelling anyway', 'DeepSync.TaskManager');
      except
      end;

  Worker.Cancel;
  // 有界等待：暖机内部可能正卡在 Syncthing 的 HTTP 连接（单次响应超时 30s），
  // 原来的无界 WaitFor 让 Destroy 完全受制于一个与关闭无关的网络探测。
  if Worker.Wait(WARMUP_RELEASE_TIMEOUT_MS) then
    FreeAndNil(Worker)
  else
  begin
    // 唯一合法出口：交给 TManagedWorker 隔离区，由看护线程在其结束后回收。
    // 但 worker 现在仍在跑工作体，会继续访问本实例的暖机锁、Syncthing 客户端
    // 与任务集合 —— 所以必须先置位 FWarmupOutlivedShutdown：Destroy 据此整块
    // 跳过释放，FreeInstance 据此阻断 FreeMem。少了这一步，Destroy 会紧接着
    // FreeAndNil(FSyncthingWarmupLock / FSyncthingAPI / FLocalTasks ...)，
    // worker 的下一次字段访问就是 UAF。
    FWarmupOutlivedShutdown := True;
    try
      UBLogger.Warn(Format('Syncthing warmup thread still running after %dms; ' +
        'evacuating it and skipping shared-state release to avoid use-after-free',
        [WARMUP_RELEASE_TIMEOUT_MS]), 'DeepSync.TaskManager');
    except
    end;
    Worker.Evacuate;
  end;
end;

procedure TTaskManager.NoteWarmupRequested;
begin
  // 由 Agent 的 QueueTaskManagerWarmup 在 spawn worker 之前调用。
  // "已请求"必须立刻可见：否则编排线程在 worker 轮到执行前读到 nil 线程对象，
  // 会整段跳过等待并与暖机并发跑 RestorePersistedLocalTasks /
  // RefreshRemoteTasksFromSyncthing，无锁写同一批集合（MASTER-006 §3）。
  FSyncthingWarmupLock.Enter;
  try
    FSyncthingWarmupBusy := True;
  finally
    FSyncthingWarmupLock.Leave;
  end;
end;

function TTaskManager.IsWarmupInProgress: Boolean;
begin
  // 锁内读：既覆盖"线程对象已建且未结束"，也覆盖"已请求但 worker 还没赋值线程对象"。
  FSyncthingWarmupLock.Enter;
  try
    Result := FSyncthingWarmupBusy or
      (Assigned(FSyncthingWarmupThread) and not FSyncthingWarmupThread.Finished);
  finally
    FSyncthingWarmupLock.Leave;
  end;
end;

procedure TTaskManager.ReleaseStartAllTasksThread;
const
  RELEASE_TIMEOUT_MS = 20000;
  RELEASE_SLICE_MS = 100;
var
  WaitedMs: Cardinal;
  ThreadDone: Boolean;
begin
  if Assigned(FStartAllTasksCancel) then
  try
    FStartAllTasksCancel.SetEvent;  // 让步间等待立即返回，编排线程尽快收尾
  except
  end;

  ThreadDone := not Assigned(FStartAllTasksThread);
  if Assigned(FStartAllTasksThread) then
  begin
    WaitedMs := 0;
    while (not FStartAllTasksThread.Finished) and (WaitedMs < RELEASE_TIMEOUT_MS) do
    begin
      Sleep(RELEASE_SLICE_MS);
      Inc(WaitedMs, RELEASE_SLICE_MS);
    end;
    ThreadDone := FStartAllTasksThread.Finished;
    if ThreadDone then
    begin
      try
        TThread.RemoveQueuedEvents(FStartAllTasksThread);
      except
      end;
      FreeAndNil(FStartAllTasksThread);
    end;
  end;

  if ThreadDone then
    FreeAndNil(FStartAllTasksCancel)
  else
  begin
    // 线程仍在执行（最坏卡在 StartRemoteTask 的 HTTP 响应超时里，步内不可中断）。
    // MASTER-006 §2：此时若让 Destroy 继续释放它要访问的集合（FLocalTasks/
    // FRemoteTasks/FCloudTasks/FCancelTokens/FRunningTaskIDs/FRealtimeEngines/
    // FSyncthingAPI…）就是必然 UAF——20s 等待窗口无法覆盖"多次 HTTP 超时串起来"
    // 的最坏情况（单次 30s × 若干次）。取舍：选"泄漏集合"而非"释放集合"：
    // 这些对象继续有效，线程跑完后自然退出；代价是进程退出前这一块内存不回收
    // （一次性、有日志、仅发生在"关闭恰好撞上在途编排"时）。绝不在线程存活时
    // 释放它访问的内存。
    FOrchestrationOutlivedShutdown := True;
    try
      UBLogger.Warn('Destroy step: start-all orchestration still running after ' +
        IntToStr(RELEASE_TIMEOUT_MS) + 'ms; leaking shared task state instead of ' +
        'freeing it under a live thread (UAV avoidance, MASTER-006 §2)',
        'DeepSync.TaskManager');
    except
    end;
  end;
end;

function TTaskManager.IsStartAllCancelled: Boolean;
begin
  Result := FIsDestroying or
    (Assigned(FStartAllTasksCancel) and
     (FStartAllTasksCancel.WaitFor(0) = wrSignaled));
end;

procedure TTaskManager.StartAllTasksInOrder;
begin
  if FIsDestroying then
    Exit;

  // 幂等：上一轮编排还在跑时合并请求（与 WarmupSyncthing 同策略，避免线程堆积）
  if TInterlocked.CompareExchange(FStartAllTasksRunning, 1, 0) <> 0 then
  begin
    DoLog('Start-all already in progress; request coalesced', 1);
    Exit;
  end;

  if not Assigned(FStartAllTasksCancel) then
    FStartAllTasksCancel := TEvent.Create(nil, True, False, '')
  else
    FStartAllTasksCancel.ResetEvent;

  FStartAllTasksThread := TThread.CreateAnonymousThread(
    procedure
    begin
      StartAllTasksInOrderWorker;
    end);
  FStartAllTasksThread.FreeOnTerminate := False;
  FStartAllTasksThread.Start;
end;

procedure TTaskManager.StartAllTasksInOrderWorker;
const
  WARMUP_WAIT_TIMEOUT_MS = 90000;
  POLL_INTERVAL_MS = 200;
var
  WarmupWaitedMs: Cardinal;
begin
  try
    try
      // 先等暖机收尾：暖机里有 EnsureSyncthingConnected 与
      // RestorePersistedLocalTasks，与编排第 1/2 步操作同一批集合。
      // 用 IsWarmupInProgress 而不是裸读线程对象：Agent 侧只排队 spawn，
      // 线程对象要等 worker 轮到执行才赋值，裸读会在那个窗口里误判"没有暖机"
      // 而整段跳过等待 ⇒ 两边并发无锁写同一批集合（MASTER-006 §3）。
      // 轮询而不是 WaitFor：WaitFor 不可取消，暖机卡住时销毁会跟着卡死。
      WarmupWaitedMs := 0;
      while IsWarmupInProgress and (WarmupWaitedMs < WARMUP_WAIT_TIMEOUT_MS) do
      begin
        if IsStartAllCancelled then
          Exit;
        if not WaitForCancelableDelay(FStartAllTasksCancel, POLL_INTERVAL_MS) then
          Exit;
        Inc(WarmupWaitedMs, POLL_INTERVAL_MS);
      end;

      if IsWarmupInProgress then
        DoLog(Format('StartAll: warmup still running after %dms; proceeding anyway ' +
          '(bounded wait, orchestration steps are individually cancellable)',
          [WarmupWaitedMs]), 1);

      // 第 1 步：局域网同步任务
      if not IsStartAllCancelled then
      begin
        DoLog('StartAll step 1/3: local sync tasks', 0);
        // 与暖机串行：暖机线程也在跑 RestorePersistedLocalTasks（MASTER-006 §3）
        FBulkTaskOpLock.Enter;
        try
          RestorePersistedLocalTasks;
        finally
          FBulkTaskOpLock.Leave;
        end;
        if WaitForLocalTasksReady(START_ALL_LOCAL_READY_TIMEOUT_MS) then
          DoLog('StartAll step 1/3: local tasks ready', 0);
      end;

      // 第 2 步：Syncthing 远程同步任务
      if not IsStartAllCancelled then
      begin
        DoLog('StartAll step 2/3: remote sync tasks', 0);
        StartRemoteTasksInOrder;
      end;

      // 第 3 步：网盘同步任务
      if not IsStartAllCancelled then
      begin
        DoLog('StartAll step 3/3: cloud sync tasks', 0);
        StartCloudTasksInOrder;
      end;

      if not IsStartAllCancelled then
        DoLog('StartAll: all steps dispatched', 0);
    except
      on E: Exception do
        if not FIsDestroying then
          DoLog(Format('Start-all-tasks failed: %s', [E.Message]), 1);
    end;
  finally
    TInterlocked.Exchange(FStartAllTasksRunning, 0);
  end;
end;

function TTaskManager.WaitForLocalTasksReady(ATimeoutMs: Cardinal): Boolean;
const
  POLL_INTERVAL_MS = 200;
var
  Task: TOmniTask;
  AllReady: Boolean;
  ElapsedMs: Cardinal;
begin
  // 只等"监听建立 + 首扫开始"，绝不等首扫完成：实测某任务预载 185776 条
  // file_states，等完成会把启动拖到几分钟。实时任务的 IsTaskRunning 恒真
  // （引擎常驻），判据用 RuntimePhase/FLastSync。
  Result := True;
  ElapsedMs := 0;
  while ElapsedMs < ATimeoutMs do
  begin
    if IsStartAllCancelled then
      Exit(False);

    AllReady := True;
    for Task in FLocalTasks do
    begin
      if not Assigned(Task) then
        Continue;
      // 只关心本编排启动的实时任务；没在跑的（手动停过/启动失败）不阻塞后续步骤
      if not ShouldResumeLocalTask(Task) or not IsTaskRunning(Task.ID) then
        Continue;
      if (Task.RuntimePhase = otrpWatchingAndScanning) or (Task.FLastSync > 0) then
        Continue;
      AllReady := False;
      Break;
    end;

    if AllReady then
      Exit;

    if not WaitForCancelableDelay(FStartAllTasksCancel, POLL_INTERVAL_MS) then
      Exit(False);
    Inc(ElapsedMs, POLL_INTERVAL_MS);
  end;

  // 超时 = 未就绪。旧实现这里仍返回 True，调用方便误报 "local tasks ready"，
  // 把"没等到"说成"等到了"（MASTER-006 §4.1）。
  DoLog('StartAll: local tasks not fully ready within timeout; continuing', 1);
  Result := False;
end;

procedure TTaskManager.StartRemoteTasksInOrder;
var
  Task: TOmniTask;
  StartedIDs: TList<string>;
begin
  StartedIDs := TList<string>.Create;
  try
    for Task in FRemoteTasks do
    begin
      if not Assigned(Task) then
        Continue;
      if not Task.Enabled or IsTaskRunning(Task.ID) then
        Continue;
      if IsStartAllCancelled then
        Break;
      try
        StartRemoteTask(Task.ID);
        StartedIDs.Add(Task.ID);
      except
        on E: Exception do
          DoLog(Format('StartAll: failed to start remote task "%s": %s',
            [Task.Name, E.Message]), 1);
      end;
    end;

    if StartedIDs.Count = 0 then
    begin
      DoLog('StartAll: no remote tasks to start', 0);
      Exit;
    end;

    // 有界等待远程进入稳态：Syncthing folder 状态 idle=已完成、error=失败、
    // scanning/syncing=仍在工作。不等首轮同步完成（大文件夹要很久），只确认
    // Syncthing 接受了配置；超时即放行，避免步骤间互相等到死。
    if WaitForRemoteTasksSettled(StartedIDs.ToArray,
       START_ALL_REMOTE_SETTLE_TIMEOUT_MS) then
      DoLog('StartAll: remote tasks settled', 0);
  finally
    StartedIDs.Free;
  end;
end;

function TTaskManager.WaitForRemoteTasksSettled(const AStartedIDs: TArray<string>;
  ATimeoutMs: Cardinal): Boolean;
const
  POLL_INTERVAL_MS = 1000;
var
  Task: TOmniTask;
  TaskID: string;
  AllSettled: Boolean;
  ElapsedMs: Cardinal;
begin
  Result := False;
  ElapsedMs := 0;
  while ElapsedMs < ATimeoutMs do
  begin
    if IsStartAllCancelled then
      Exit;

    try
      // 用 Syncthing 真实 folder 状态驱动：idle→complete、error→error、
      // scanning/syncing→running+真实百分比（RefreshRemoteTasksFromSyncthing 已实现映射）。
      // 加锁与暖机串行：两边都会写 FRemoteTasks（MASTER-006 §3）。
      FBulkTaskOpLock.Enter;
      try
        RefreshRemoteTasksFromSyncthing;
      finally
        FBulkTaskOpLock.Leave;
      end;
    except
      on E: Exception do
      begin
        DoLog(Format('StartAll: remote status refresh failed: %s', [E.Message]), 1);
        Exit;
      end;
    end;

    AllSettled := True;
    for TaskID in AStartedIDs do
    begin
      Task := GetTaskByID(TaskID);
      if not Assigned(Task) then
        Continue;  // 任务已被删除，视为终态
      if Task.FStatus in [otsComplete, otsError, otsPaused] then
        Continue;
      AllSettled := False;
      Break;
    end;

    if AllSettled then
      Exit(True);

    if not WaitForCancelableDelay(FStartAllTasksCancel, POLL_INTERVAL_MS) then
      Exit;
    Inc(ElapsedMs, POLL_INTERVAL_MS);
  end;

  DoLog('StartAll: remote tasks did not settle within timeout; continuing', 1);
end;

procedure TTaskManager.StartCloudTasksInOrder;
const
  // 步 3 的整体上界：StartCloudTask 本身只派发 worker（不阻塞），但"逐个启动"
  // 累计起来仍应有界——任一步卡住不得无限拖延（MASTER-006 §4.2）。
  STEP_DEADLINE_MS = 60000;
var
  Task: TOmniTask;
  StartedCount: Integer;
  Deadline: Cardinal;
begin
  StartedCount := 0;
  Deadline := TThread.GetTickCount + STEP_DEADLINE_MS;
  for Task in FCloudTasks do
  begin
    if not Assigned(Task) then
      Continue;
    if not Task.Enabled or IsTaskRunning(Task.ID) then
      Continue;
    if IsStartAllCancelled then
      Break;
    if TThread.GetTickCount >= Deadline then
    begin
      DoLog(Format('StartAll: cloud step hit its %dms deadline with %d started; ' +
        'remaining tasks are left for the next run', [STEP_DEADLINE_MS, StartedCount]), 1);
      Break;
    end;
    try
      // StartCloudTask 一次性跑完一轮（worker 自行收尾并置 complete/error），
      // 编排只负责"最后启动它"，不等同步完成
      StartCloudTask(Task.ID);
      Inc(StartedCount);
    except
      on E: Exception do
        DoLog(Format('StartAll: failed to start cloud task "%s": %s',
          [Task.Name, E.Message]), 1);
    end;
  end;

  DoLog(Format('StartAll: cloud tasks started (%d)', [StartedCount]), 0);
end;

procedure TTaskManager.RestorePersistedLocalTasks;
var
  Task: TOmniTask;
  RestoredCount: Integer;
begin
  if FIsDestroying then
    Exit;

  RestoredCount := 0;
  for Task in FLocalTasks do
  begin
    if not ShouldResumeLocalTask(Task) then
      Continue;
    if IsTaskRunning(Task.ID) then
      Continue;

    try
      StartLocalTask(Task.ID);
      Inc(RestoredCount);
    except
      on E: Exception do
      begin
        SetLocalTaskResumeState(Task.ID, False);
        DoLog(Format('Failed to restore local task "%s": %s', [Task.Name, E.Message]), 2);
      end;
    end;
  end;

  if RestoredCount > 0 then
    DoLog(Format('Restored %d local task(s) from previous session', [RestoredCount]), 0);
end;

procedure TTaskManager.FreeInstance;
begin
  if FOrchestrationOutlivedShutdown or FWarmupOutlivedShutdown then
  begin
    // 后台线程（编排 / 暖机 worker）仍在访问本实例。这里刻意不调用 inherited
    // （即不 FreeMem）：实例与其共享状态保持有效，线程跑完后自然退出，进程退出
    // 时由 OS 回收。若像原来那样只在 Destroy 里 Exit，编译器尾声照样 FreeMem(Self)，
    // 后台线程随后的每一次字段访问都是 UAF。
    Inc(GRetainedInstanceCount);
    try
      UBLogger.Warn('FreeInstance: instance retained because a background thread ' +
        '(orchestration=' + BoolToStr(FOrchestrationOutlivedShutdown, True) +
        ', syncthing-warmup=' + BoolToStr(FWarmupOutlivedShutdown, True) +
        ') outlived shutdown; FreeMem suppressed to avoid use-after-free ' +
        '(MASTER-006 §2)', 'DeepSync.TaskManager');
    except
    end;
    Exit;
  end;
  inherited;
end;

destructor TTaskManager.Destroy;
var
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
  DestroyStage: string;
  T0: UInt64;
begin
  DestroyStage := 'begin';
  try
    T0 := GetTaskManagerTickCount;
    DestroyStage := 'log-begin';
    try
      UBLogger.Info(Format('Destroy begin: Running=%d RealtimeEngines=%d CancelTokens=%d',
         [IfThen(Assigned(FRunningTaskIDs), FRunningTaskIDs.Count, 0),
          IfThen(Assigned(FRealtimeEngines), FRealtimeEngines.Count, 0),
          IfThen(Assigned(FCancelTokens), FCancelTokens.Count, 0)]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'mark-destroying';

    FIsDestroying := True;

    // 先关生命周期闸门再释放任何共享状态：此后所有在途投递的 TryAcquire 都失败，
    // 已在执行的回调由 Detach 等待其结束（主线程调用 Destroy 时在途计数必为 0，
    // 因为回调只能在主线程上跑）。
    DestroyStage := 'detach-async-lifetime';
    DetachAsyncLifetime;

    // 编排线程可能正在等暖机线程或步间等待，必须先取消并回收它：否则它继续
    // 访问即将释放的任务集合/取消令牌（暖机线程与 Destroy 的竞态有 216 崩溃史）。
    DestroyStage := 'wait-start-all-thread';
    ReleaseStartAllTasksThread;

    // 暖机线程必须在下面任何一次释放之前收掉，而且必须排在编排线程的"整块跳过"
    // 判断之前：它会访问 FSyncthingWarmupLock / FSyncthingAPI / FBulkTaskOpLock /
    // 任务集合。编排线程超时那条路径若直接 Exit，暖机 worker 就永远没人取消，
    // 而它照样在写这些成员。
    DestroyStage := 'wait-syncthing-warmup';
    ReleaseSyncthingWarmupThread;

    // MASTER-006 §2：编排线程在关闭窗口内没能结束 ⇒ 它随时可能访问下面的暖机线程
    // 对象、任务集合、取消令牌与 Syncthing 连接。此时任何释放都是 UAF，而"再等等"
    // 覆盖不了最坏情况（步内 HTTP 单次响应超时 30s，且可串多次）。
    // 取舍（方案 B）：整块跳过释放——连 inherited 一起跳过，让实例与共享状态继续
    // 有效，编排线程跑完后自然退出；代价是进程退出前这块内存不回收。
    // 注意：光在这里 Exit 不够——destructor 尾声仍会 FreeInstance -> FreeMem(Self)，
    // 所以内存回收的阻断由 FreeInstance 覆写承担（见 TTaskManager.FreeInstance）。
    // 一次性、有日志、仅"关闭恰好撞上在途编排"这一条路径，优于必然 UAF。
    if FOrchestrationOutlivedShutdown then
    begin
      try
        UBLogger.Warn('Destroy step: skipping shared-state release because the ' +
          'start-all orchestration thread is still running; leaking the instance ' +
          'instead of freeing state under a live thread (MASTER-006 §2)',
          'DeepSync.TaskManager');
      except
      end;
      Exit;
    end;

    // 暖机 worker 已被 Evacuate，但它仍在执行工作体（卡在 Syncthing HTTP 里）。
    // 与上面同一取舍，而且是同一处漏口的两半：只置标志不跳释放，Destroy 会在
    // 后面 FreeAndNil(FSyncthingWarmupLock/FSyncthingAPI/FLocalTasks/FSyncDatabase…)，
    // worker 恢复运行后每一次字段访问都是 UAF。
    if FWarmupOutlivedShutdown then
    begin
      try
        UBLogger.Warn('Destroy step: skipping shared-state release because the ' +
          'Syncthing warmup worker is still running; leaking the instance instead ' +
          'of freeing state under a live thread (MASTER-006 §2)',
          'DeepSync.TaskManager');
      except
      end;
      Exit;
    end;

    // 先发出取消信号，确保正在执行的同步/防抖线程尽快退出
    DestroyStage := 'signal-cancel';
    try
      if Assigned(FRunningStateLock) then
        FRunningStateLock.Enter;
      try
        if Assigned(FCancelTokens) then
          for CancelEvent in FCancelTokens.Values do
            CancelEvent.SetEvent;
      finally
        if Assigned(FRunningStateLock) then
          FRunningStateLock.Leave;
      end;
    except
      on E: Exception do
        try
          UBLogger.Debug('CancelTokens signaling error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;
    DestroyStage := 'log-cancel-signaled';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens signaled (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
      on E: Exception do
        try
          UBLogger.Debug('Log error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;

    DestroyStage := 'wait-local-workers';

    if Assigned(FLocalWorkerThreads) then
    begin
      var WorkerPairs := FLocalWorkerThreads.ToArray;
      for var WorkerPair in WorkerPairs do
        ReleaseLocalWorkerThread(WorkerPair.Key, WorkerPair.Value);
      FreeAndNil(FLocalWorkerThreads);
    end;

    DestroyStage := 'flush-queued-events';

    try
      CheckSynchronize(50);
      CheckSynchronize(50);
      CheckSynchronize(50);
    except
    end;

    // 清理所有实时同步引擎（先 Stop，再 Free）
    DestroyStage := 'free-realtime-engines';
    if Assigned(FRealtimeEngines) then
    begin
      var LEngineIDs: TArray<string>;
      FRunningStateLock.Enter;
      try
        LEngineIDs := FRealtimeEngines.Keys.ToArray;
      finally
        FRunningStateLock.Leave;
      end;
      for var LEngineID in LEngineIDs do
      begin
        var LPresent: Boolean;
        var LDb: TSyncDatabase;
        // 锁内摘除引用：StopRealtime 可能等待防抖线程，不得在持锁期间调用。
        FRunningStateLock.Enter;
        try
          LPresent := FRealtimeEngines.TryGetValue(LEngineID, RealtimeEngine);
          LDb := nil;
          if LPresent and Assigned(FRealtimeDatabases) then
          begin
            FRealtimeDatabases.TryGetValue(LEngineID, LDb);
            FRealtimeDatabases.Remove(LEngineID);
          end;
        finally
          FRunningStateLock.Leave;
        end;
        if not LPresent then
          Continue;
        var LName := '';
        try
          LName := RealtimeEngine.Name;
        except
          on E: Exception do
            LName := '(error)';
        end;
        try
          UBLogger.Info('Destroy step: stopping realtime engine ' + LName, 'DeepSync.TaskManager');
        except
        end;
        var LJoined: Boolean;
        LJoined := False;
        try
          LJoined := RealtimeEngine.StopRealtime;
        except
        end;
        // 引擎未 join 时绝不能 Free：防抖线程仍在访问它的字段与 FDatabase。
        // 与 StopLocalTask 同一策略——连同 DB 一起转入党回收集合，线程退出后再释放。
        if LJoined then
        begin
          try
            if Assigned(LDb) then
              LDb.Free;
            RealtimeEngine.Free;
          except
            on E: Exception do
              try
                UBLogger.Debug('RealtimeEngine cleanup error: ' + E.Message, 'DeepSync.TaskManager');
              except
              end;
          end;
        end
        else if Assigned(FRealtimeEnginesDraining) then
        begin
          try
            RetainDrainingRealtimeEngine(LEngineID, LName, RealtimeEngine, LDb);
          except
          end;
        end;
      end;
      FRunningStateLock.Enter;
      try
        FreeAndNil(FRealtimeEngines);
      finally
        FRunningStateLock.Leave;
      end;
    end;
    DestroyStage := 'log-realtime-engines-freed';
    try
      UBLogger.Info(Format('Destroy step: RealtimeEngines freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    // 清理所有实时同步数据库连接
    DestroyStage := 'free-realtime-databases';
    if Assigned(FRealtimeDatabases) then
    begin
      for RealtimeDb in FRealtimeDatabases.Values do
      begin
        try
          RealtimeDb.Free;
        except
          on E: Exception do
            try
              UBLogger.Debug('RealtimeDb cleanup error: ' + E.Message, 'DeepSync.TaskManager');
            except
            end;
        end;
      end;
      FRunningStateLock.Enter;
      try
        FreeAndNil(FRealtimeDatabases);
      finally
        FRunningStateLock.Leave;
      end;
    end;

    // 回收集合里的引擎/DB：线程已退出的立即释放，仍未退出的只能泄漏并留痕
    // （TTaskManager 即将消失，没有下一轮可以再等）
    DestroyStage := 'reclaim-draining-engines';
    try
      ReclaimDrainedRealtimeEngines;
      if Assigned(FRealtimeEnginesDraining) and (FRealtimeEnginesDraining.Count > 0) then
      begin
        try
          UBLogger.Info(Format(
            'Destroy step: leaking %d realtime engine(s) whose debounce thread is still running',
            [FRealtimeEnginesDraining.Count]), 'DeepSync.TaskManager');
        except
        end;
      end;
    except
    end;
    DestroyStage := 'free-draining-engines';
    if Assigned(FRealtimeEnginesDraining) then
      FreeAndNil(FRealtimeEnginesDraining);
    if Assigned(FRealtimeEnginesDrainingLock) then
      FreeAndNil(FRealtimeEnginesDrainingLock);

    // 运行中任务可能仍在退出过程中回调 helper（特别是后台线程尚未完全退出时）。
    // 这里先释放实时引擎相关资源，最后再释放取消令牌与 helper，降低 UAF/卡死风险。
    DestroyStage := 'free-helpers';
    FRunningStateLock.Enter;
    try
      FreeAndNil(FProgressHelpers);
      FreeAndNil(FCompleteHelpers);
      FreeAndNil(FLogHelpers);
    finally
      FRunningStateLock.Leave;
    end;

    // 最后清理取消令牌（已在前面 SetEvent）。锁内摘出全部令牌，锁外释放。
    DestroyStage := 'free-cancel-tokens';
    var LCancelEvents: TArray<TEvent>;
    FRunningStateLock.Enter;
    try
      if Assigned(FCancelTokens) then
        LCancelEvents := FCancelTokens.Values.ToArray;
      FreeAndNil(FCancelTokens);
    finally
      FRunningStateLock.Leave;
    end;
    try
      for CancelEvent in LCancelEvents do
        CancelEvent.Free;
    except
      on E: Exception do
        try
          UBLogger.Debug('CancelTokens cleanup error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;
    DestroyStage := 'log-cancel-freed';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'log-realtime-resources-freed';

    try
      UBLogger.Info(Format('Destroy step: Realtime resources freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'save-local-tasks';

    SaveLocalTasks;
    DestroyStage := 'save-cloud-tasks';
    SaveCloudTasks;
    DestroyStage := 'free-running-ids';
    FRunningStateLock.Enter;
    try
      FreeAndNil(FRunningTaskIDs);
    finally
      FRunningStateLock.Leave;
    end;
    DestroyStage := 'free-syncthing-api';
    FreeAndNil(FSyncthingAPI);
    DestroyStage := 'free-syncthing-process';
    FreeAndNil(FSyncthingProcess);
    DestroyStage := 'free-syncthing-connect-lock';
    FreeAndNil(FSyncthingConnectLock);
    FreeAndNil(FSyncthingWarmupStarted);
    FreeAndNil(FSyncthingWarmupLock);
    FreeAndNil(FBulkTaskOpLock);
    FreeAndNil(FRunningStateLock);
    DestroyStage := 'free-realtime-startup-scan-lock';
    FreeAndNil(FRealtimeStartupScanLock);
    DestroyStage := 'free-sync-engine';
    FreeAndNil(FSyncEngine);
    DestroyStage := 'free-sync-database';
    FreeAndNil(FSyncDatabase);
    DestroyStage := 'free-local-tasks';
    FreeAndNil(FLocalTasks);
    DestroyStage := 'free-remote-tasks';
    FreeAndNil(FRemoteTasks);
    DestroyStage := 'free-cloud-tasks';
    FreeAndNil(FCloudTasks);
    DestroyStage := 'free-pending-conflicts';
    FreeAndNil(FPendingConflicts);
    FreeAndNil(FPendingConflictsLock);

    DestroyStage := 'log-end';
    try
      UBLogger.Info(Format('Destroy end (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;
  except
    on E: Exception do
      try
        UBLogger.Error(Format('TTaskManager.Destroy failed at [%s]: %s: %s',
          [DestroyStage, E.ClassName, E.Message]), 'DeepSync.TaskManager');
      except
      end;
  end;

  inherited;
end;

function TTaskManager.HandleCloudConflict(const ATaskID: string;
  const AConflict: TConflictInfo; out AResolution: TConflictResolution;
  out AApplyToAll: Boolean): Boolean;
const
  // 待决冲突队列的硬上限。数量级选 1000：一条冲突约 200 字节路径，1000 条
  // 也就是几百 KB，足够覆盖一次大批量同步里人工介入前的积压。
  MAX_PENDING_CONFLICTS = 1000;
var
  Pending: TPendingTaskConflict;
  Handled: Boolean;
  Evicted: Boolean;
begin
  AResolution := crSkip;
  AApplyToAll := False;
  Result := False;
  if FIsDestroying then
    Exit;

  Handled := False;
  if Assigned(FOnCloudConflict) then
  begin
    try
      FOnCloudConflict(Self, ATaskID, AConflict, AResolution, AApplyToAll,
        Handled);
    except
      on E: Exception do
      begin
        DoLog(Format('Cloud conflict handler failed: %s', [E.Message]), 2);
        Handled := False;
        AResolution := crSkip;
        AApplyToAll := False;
      end;
    end;
  end;

  Result := Handled;
  if Handled then
    Exit;

  // Headless Agent: record the conflict and skip the item. The UI process
  // reads GetPendingConflicts through IPC and posts the user decision back.
  Pending.ConflictID := TGUID.NewGuid.ToString;
  Pending.TaskID := ATaskID;
  Pending.Info := AConflict;
  Pending.DetectedAt := Now;
  Evicted := False;
  if Assigned(FPendingConflictsLock) then
    FPendingConflictsLock.Enter;
  try
    if Assigned(FPendingConflicts) then
    begin
      // WO-002 R4 返工：队列必须有界。无人值守的 Agent 上每条冲突都带两个路径
      // 字符串，长时间运行会无限增长；超限淘汰最旧的一条，保证内存有界且最新
      // 冲突仍然可见。
      while FPendingConflicts.Count >= MAX_PENDING_CONFLICTS do
      begin
        FPendingConflicts.Delete(0);
        Evicted := True;
      end;
      FPendingConflicts.Add(Pending);
    end;
  finally
    if Assigned(FPendingConflictsLock) then
      FPendingConflictsLock.Leave;
  end;
  if Evicted then
    DoLog(Format('Pending conflict queue is full (%d entries); oldest conflicts dropped',
      [MAX_PENDING_CONFLICTS]), 1);
  DoLog(Format('Cloud conflict queued for task %s (%s vs %s); skipping item',
    [ATaskID, AConflict.SourcePath, AConflict.TargetPath]), 1);
end;

function TTaskManager.GetPendingConflicts: TArray<TPendingTaskConflict>;
var
  I: Integer;
begin
  Result := nil;
  if not Assigned(FPendingConflicts) then
    Exit;
  if Assigned(FPendingConflictsLock) then
    FPendingConflictsLock.Enter;
  try
    SetLength(Result, FPendingConflicts.Count);
    for I := 0 to FPendingConflicts.Count - 1 do
      Result[I] := FPendingConflicts[I];
  finally
    if Assigned(FPendingConflictsLock) then
      FPendingConflictsLock.Leave;
  end;
end;

function TTaskManager.GetSyncHistory(const ATaskID: Integer;
  const ALimit: Integer): TArray<uSyncDatabase.TSyncHistory>;
begin
  if Assigned(FSyncDatabase) then
    Result := FSyncDatabase.GetSyncHistory(ATaskID, ALimit)
  else
    Result := nil;
end;

function TTaskManager.ResolvePendingConflict(const AConflictID: string;
  out APending: TPendingTaskConflict): Boolean;
var
  I: Integer;
begin
  Result := False;
  APending := Default(TPendingTaskConflict);
  if (Trim(AConflictID) = '') or (Length(AConflictID) > 128) or
     not Assigned(FPendingConflicts) then
    Exit;
  if Assigned(FPendingConflictsLock) then
    FPendingConflictsLock.Enter;
  try
    for I := 0 to FPendingConflicts.Count - 1 do
      if SameText(FPendingConflicts[I].ConflictID, AConflictID) then
      begin
        APending := FPendingConflicts[I];
        FPendingConflicts.Delete(I);
        Exit(True);
      end;
  finally
    if Assigned(FPendingConflictsLock) then
      FPendingConflictsLock.Leave;
  end;
end;

function TTaskManager.WaitForCancelableDelay(const ACancelEvent: TEvent;
  ADelayMs: Cardinal): Boolean;
const
  WAIT_SLICE_MS = 200;
var
  RemainingMs: Cardinal;
  SliceMs: Cardinal;
begin
  Result := True;
  RemainingMs := ADelayMs;
  while RemainingMs > 0 do
  begin
    if FIsDestroying then
      Exit(False);
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(0) = wrSignaled) then
      Exit(False);

    SliceMs := Min(RemainingMs, WAIT_SLICE_MS);
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(SliceMs) = wrSignaled) then
      Exit(False);
    Dec(RemainingMs, SliceMs);
  end;
end;

procedure TTaskManager.RefreshRemoteTasksFromSyncthing;
var
  Folders: TObjectList<TSTFolder>;
  Folder: TSTFolder;
  Task: TOmniTask;
  LocalDeviceID: string;
  DeviceID: string;
  RemoteDeviceIDs: TArray<string>;
  FolderStatus: TSTFolderStatus;
  I: Integer;
  FolderFound: Boolean;
  LanLimit, NewFolders: Integer;
begin
  LanLimit := DeepSyncUnlock.GetQuota('sync_lan_count');
  NewFolders := 0;
  Folders := nil;
  try
    LocalDeviceID := Trim(GetSyncthingLocalDeviceID);
    Folders := FSyncthingAPI.GetFolders;
    if not Assigned(Folders) then
      Exit;

    for Folder in Folders do
    begin
      if not Assigned(Folder) then
        Continue;

      Task := nil;
      for I := 0 to FRemoteTasks.Count - 1 do
        if SameText(FRemoteTasks[I].ID, Folder.FolderID) then
        begin
          Task := FRemoteTasks[I];
          Break;
        end;

      SetLength(RemoteDeviceIDs, 0);
      for DeviceID in Folder.Devices do
      begin
        if Trim(DeviceID) = '' then
          Continue;
        if (LocalDeviceID <> '') and SameText(DeviceID, LocalDeviceID) then
          Continue;
        SetLength(RemoteDeviceIDs, Length(RemoteDeviceIDs) + 1);
        RemoteDeviceIDs[High(RemoteDeviceIDs)] := DeviceID;
      end;

      if (Task = nil) and (Length(RemoteDeviceIDs) = 0) then
        Continue;

      if not Assigned(Task) then
      begin
        // 本机 Syncthing 里被外部加进来的共享 folder 也算局域网同步任务，
        // 不能绕过 sync_lan_count；超额的 folder 不进任务列表（Syncthing 侧保持原样）。
        if (LanLimit >= 0) and (FRemoteTasks.Count >= LanLimit) then
        begin
          Inc(NewFolders);
          Continue;
        end;
        Task := TOmniTask.Create;
        Task.FID := Folder.FolderID;
        Task.FTaskType := ottRemote;
        Task.FTargetPath := Tr('TaskManager.Core.RemoteTargetPath', 'Syncthing 多设备同步');
        FRemoteTasks.Add(Task);
      end;

      Task.FName := Folder.DisplayLabel;
      if Trim(Task.FName) = '' then
        Task.FName := Folder.FolderID;
      Task.FSourcePath := Folder.Path;
      Task.FEnabled := not Folder.Paused;
      Task.FRemoteTaskData.FolderID := Folder.FolderID;
      Task.FRemoteTaskData.FolderLabel := Task.FName;
      Task.FRemoteTaskData.LocalPath := Folder.Path;
      Task.FRemoteTaskData.DeviceIDs := Copy(RemoteDeviceIDs);
      Task.FRemoteTaskData.Enabled := Task.FEnabled;

      if Folder.Paused then
      begin
        Task.FStatus := otsPaused;
        Continue;
      end;

      // 状态与实际对齐：轮询刷新时用 Syncthing 真实 folder 状态驱动进度/最近同步，
      // 而不是把所有非暂停任务一律显示成“运行中 0% | 尚未完成同步”。
      Task.FStatus := otsRunning;
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
      begin
        FolderStatus := nil;
        try
          FolderStatus := FSyncthingAPI.GetFolderStatus(Folder.FolderID);
          if Assigned(FolderStatus) then
          begin
            if SameText(FolderStatus.State, 'error') then
              Task.FStatus := otsError
            else if SameText(FolderStatus.State, 'idle') then
            begin
              // idle = 已同步完成；写真实完成进度与最近同步时间
              if (Task.FStatus <> otsError) then
              begin
                Task.FStatus := otsComplete;
                Task.FProgress := 100;
                if Task.FLastSync <= 0 then
                  Task.FLastSync := Now;
              end;
            end
            else
            begin
              // scanning / syncing：用 db/completion 接口取真实百分比（0-100）
              Task.FStatus := otsRunning;
              if Length(RemoteDeviceIDs) > 0 then
                Task.FProgress := FSyncthingAPI.GetCompletion(
                  RemoteDeviceIDs[0], Folder.FolderID);
            end;
          end;
        finally
          FolderStatus.Free;
        end;
      end;
    end;

    if NewFolders > 0 then
      DoLog(Format('Skipped %d shared folder(s): sync_lan_count quota is %d',
        [NewFolders, LanLimit]), 1);

    // 列表与实际对齐：把 Syncthing 中已不存在对应 folder 的远程任务标记为失效。
    // 这类任务在 Syncthing 侧已被删除（例如上一轮删除任务流程把 folder 移除了），
    // 但 FRemoteTasks 仍残留旧条目并显示陈旧状态，造成“列表显示与实际不一致”。
    // 这里不删除条目（用户需要看到它以便手动清理），而是置为错误态让其诚实可见。
    for I := 0 to FRemoteTasks.Count - 1 do
    begin
      Task := FRemoteTasks[I];
      if not Assigned(Task) or (Task.TaskType <> ottRemote) then
        Continue;
      if (Task.ID = '') or SameText(Task.ID, '') then
        Continue;
      FolderFound := False;
      for Folder in Folders do
        if Assigned(Folder) and SameText(Folder.FolderID, Task.ID) then
        begin
          FolderFound := True;
          Break;
        end;
      if not FolderFound and (Task.FStatus <> otsError) then
        Task.FStatus := otsError;
    end;
  except
    on E: Exception do
      DoLog(TrFmt('TaskManager.Core.LoadRemoteTasksFailed', '恢复远端同步任务失败: %s', [E.Message]), 2);
  end;
end;

function TTaskManager.WaitForRealtimeStartupScanSlot(
  const ACancelEvent: TEvent): Boolean;
const
  WAIT_SLICE_MS = 200;
begin
  Result := False;
  while not FIsDestroying do
  begin
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(0) = wrSignaled) then
      Exit(False);

    FRealtimeStartupScanLock.Enter;
    try
      if FRealtimeStartupScanActive < FMaxConcurrentRealtimeStartupScans then
      begin
        Inc(FRealtimeStartupScanActive);
        Exit(True);
      end;
    finally
      FRealtimeStartupScanLock.Leave;
    end;

    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(WAIT_SLICE_MS) = wrSignaled) then
      Exit(False);
  end;
end;

procedure TTaskManager.ReleaseRealtimeStartupScanSlot;
begin
  if not Assigned(FRealtimeStartupScanLock) then
    Exit;

  FRealtimeStartupScanLock.Enter;
  try
    if FRealtimeStartupScanActive > 0 then
      Dec(FRealtimeStartupScanActive);
  finally
    FRealtimeStartupScanLock.Leave;
  end;
end;

function TTaskManager.GenerateTaskID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := LowerCase(StringReplace(GUIDToString(GUID), '-', '', [rfReplaceAll]));
  Result := Copy(Result, 2, 16);
end;

procedure TTaskManager.DoLog(const AMessage: string; ALevel: Integer);
begin
  if FIsDestroying then
    Exit;

  // UI-hosted task managers still marshal through the main thread. Headless agents
  // can dispatch directly to avoid queue backlogs during large scans.
  if Assigned(FOnLog) then
  begin
    if FDispatchLogOnMainThread then
      QueueToMainThread(
        procedure
        begin
          if FIsDestroying then Exit;
          if Assigned(FOnLog) then
            FOnLog(Self, AMessage, ALevel);
        end)
    else
      FOnLog(Self, AMessage, ALevel);
  end;

  // Also forward to DeepBase logger for persistent logging
  try
    case ALevel of
      0: UBLogger.Info(AMessage, 'DeepSync.TaskManager');
      1: UBLogger.Warn(AMessage, 'DeepSync.TaskManager');
      2: UBLogger.Error(AMessage, 'DeepSync.TaskManager');
    else
      UBLogger.Debug(AMessage, 'DeepSync.TaskManager');
    end;
  except
    // Never raise from logging
  end;
end;

procedure TTaskManager.DoLogSync(const AMessage: string; ALevel: Integer);
begin
  if FDispatchLogOnMainThread then
    QueueToMainThread(
      procedure
      begin
        if FIsDestroying then Exit;
        DoLog(AMessage, ALevel);
      end)
  else
    DoLog(AMessage, ALevel);
end;

procedure TTaskManager.DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
var
  LTaskID: string;
  LCurrent, LTotal: Integer;
  LItemName: string;
  LT: TOmniTask;
begin
  // Copy to local vars for closure capture
  LTaskID := ATaskID;
  LCurrent := ACurrent;
  LTotal := ATotal;
  LItemName := AItemName;

  if not FDispatchLogOnMainThread then
  begin
    LT := GetTaskByID(LTaskID);
    if Assigned(LT) and (LTotal > 0) then
    begin
      LT.FProgress := (LCurrent / LTotal) * 100;
      if Assigned(FOnTaskProgress) then
        FOnTaskProgress(Self, LT, LT.FProgress, LItemName);
    end;
    Exit;
  end;

  QueueToMainThread(
    procedure
    var LT: TOmniTask;
    begin
      if FIsDestroying then Exit;
      LT := GetTaskByID(LTaskID);
      if Assigned(LT) and (LTotal > 0) then
      begin
        LT.FProgress := (LCurrent / LTotal) * 100;
        if Assigned(FOnTaskProgress) then
          FOnTaskProgress(Self, LT, LT.FProgress, LItemName);
      end;
    end);
end;

procedure TTaskManager.ReleaseLocalWorkerThread(const TaskID: string; AThread: TThread);
var
  StoredThread: TThread;
  OwnsThread: Boolean;
begin
  if AThread = nil then
    Exit;

  OwnsThread := Assigned(FLocalWorkerThreads) and
    FLocalWorkerThreads.TryGetValue(TaskID, StoredThread) and
    (StoredThread = AThread);

  if not OwnsThread then
    Exit;

  FLocalWorkerThreads.Remove(TaskID);

  try
    TThread.RemoveQueuedEvents(AThread);
  except
  end;

  try
    AThread.WaitFor;
  except
  end;

  AThread.Free;
end;

{ 回收"已停止但防抖线程仍未退出"的实时引擎。StopRealtime 的有界等待超时后引擎
  不能被释放，只能留在这里等线程自己退出；一旦退出就立刻释放引擎与其数据库连接。
  不回收的后果是引擎连带 DB 一起泄漏，且 DeleteLocalTask 必须一直拒绝删除。
  释放与日志都在锁外进行：DoLog 会回调 UI 事件处理器，持锁回调有锁顺序反转风险。 }
procedure TTaskManager.ReclaimDrainedRealtimeEngines;
var
  I: Integer;
  Reclaimed: TArray<TDrainingRealtimeEngine>;
  Draining: TDrainingRealtimeEngine;
begin
  if not Assigned(FRealtimeEnginesDraining) then
    Exit;

  FRealtimeEnginesDrainingLock.Enter;
  try
    Reclaimed := nil;
    I := FRealtimeEnginesDraining.Count - 1;
    while I >= 0 do
    begin
      Draining := FRealtimeEnginesDraining[I];
      // WaitForDebounceExit(0) 只探测不等待：True 说明线程已退出、对象可安全释放
      if (not Assigned(Draining.Engine)) or Draining.Engine.WaitForDebounceExit(0) then
      begin
        Reclaimed := Reclaimed + [Draining];
        FRealtimeEnginesDraining.Delete(I);
      end;
      Dec(I);
    end;
  finally
    FRealtimeEnginesDrainingLock.Leave;
  end;

  for Draining in Reclaimed do
  begin
    if Assigned(Draining.Engine) then
    begin
      try
        Draining.Engine.Free;
      except
        on E: Exception do
          DoLog(Format('Failed to release drained engine for task "%s": %s',
            [Draining.TaskName, E.Message]), 2);
      end;
    end;
    if Assigned(Draining.Database) then
    begin
      try
        Draining.Database.Free;
      except
      end;
    end;
    // 从属对象：防抖线程退出后才允许释放（见 TDrainingRealtimeEngine 注释）
    if Assigned(Draining.CancelEvent) then
      Draining.CancelEvent.Free;
    if Assigned(Draining.ProgressHelper) then
      Draining.ProgressHelper.Free;
    if Assigned(Draining.CompleteHelper) then
      Draining.CompleteHelper.Free;
    if Assigned(Draining.LogHelper) then
      Draining.LogHelper.Free;
    DoLog(TrFmt('TaskManager.Core.RealtimeEngineReleasedAfterDrain', '实时同步引擎已在其防抖线程退出后释放: %s', [Draining.TaskName]), 0);
  end;
end;

{ 把"还不能释放"的引擎（及其数据库连接）移入回收集合，所有权随之转移。
  返回 True 表示所有权已被接管，调用方不得再释放这些对象。 }
function TTaskManager.RetainDrainingRealtimeEngine(const TaskID, TaskName: string;
  AEngine: uSyncEngine.TSyncTask; ADatabase: TSyncDatabase): Boolean;
var
  Draining: TDrainingRealtimeEngine;
begin
  Result := False;
  if (not Assigned(AEngine)) and (not Assigned(ADatabase)) then
    Exit;

  // ExtractPair 走 cnExtracted，不会触发 TObjectDictionary 的 odRemoved 释放，
  // 因此可以把对象从字典里摘出来而不释放，所有权随之转移给回收集合。
  // 四个字典与 StartLocalTask/StopLocalTask 的运行登记共用 FRunningStateLock：
  // 摘除必须与那些登记原子，否则会漏摘或释放仍被 worker 引用的 helper。
  if Assigned(FRunningStateLock) then
    FRunningStateLock.Enter;
  try
    if Assigned(FCancelTokens) then
      Draining.CancelEvent := FCancelTokens.ExtractPair(TaskID).Value;
    if Assigned(FProgressHelpers) then
      Draining.ProgressHelper := FProgressHelpers.ExtractPair(TaskID).Value;
    if Assigned(FCompleteHelpers) then
      Draining.CompleteHelper := FCompleteHelpers.ExtractPair(TaskID).Value;
    if Assigned(FLogHelpers) then
      Draining.LogHelper := FLogHelpers.ExtractPair(TaskID).Value;
  finally
    if Assigned(FRunningStateLock) then
      FRunningStateLock.Leave;
  end;

  FRealtimeEnginesDrainingLock.Enter;
  try
    Draining.TaskID := TaskID;
    Draining.TaskName := TaskName;
    Draining.Engine := AEngine;
    Draining.Database := ADatabase;
    FRealtimeEnginesDraining.Add(Draining);
  finally
    FRealtimeEnginesDrainingLock.Leave;
  end;

  DoLog(Format('Realtime engine retained until its debounce thread exits: %s',
    [TaskName]), 2);
  Result := True;
end;

function TTaskManager.IsRealtimeEngineDraining(const TaskID: string): Boolean;
var
  Draining: TDrainingRealtimeEngine;
begin
  Result := False;
  if not Assigned(FRealtimeEnginesDraining) then
    Exit;

  FRealtimeEnginesDrainingLock.Enter;
  try
    for Draining in FRealtimeEnginesDraining do
      if Draining.TaskID = TaskID then
        Exit(True);
  finally
    FRealtimeEnginesDrainingLock.Leave;
  end;
end;

function TTaskManager.EnsureSyncthingApiReady: Boolean;
var
  Deadline: UInt64;
  ErrorDetails: string;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  if Assigned(FSyncthingConnectLock) then
    FSyncthingConnectLock.Enter;
  try
    if not EnsureSyncthingProcessReady then
      Exit(False);

    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
    FSyncthingAPI.ApiKey := '';

    Deadline := GetTaskManagerTickCount + 10000;
    while GetTaskManagerTickCount < Deadline do
    begin
      if FIsDestroying then
        Exit(False);
      if FSyncthingAPI.IsRunning and FSyncthingAPI.LoadApiKey then
        Exit(True);
      TThread.Sleep(200);
    end;

    if FSyncthingAPI.IsRunning and FSyncthingAPI.LoadApiKey then
      Exit(True);

    ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
    if ErrorDetails <> '' then
      DoLog(TrFmt('TaskManager.Core.SyncthingStartFailedFmt', 'Syncthing：启动失败: %s', [ErrorDetails]), 2)
    else
      DoLog(Tr('TaskManager.Core.SyncthingApiKeyFailed', 'Syncthing: 无法加载 API Key，请检查配置'), 2);
  finally
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Leave;
  end;
end;

function TTaskManager.EnsureSyncthingConnected: Boolean;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  if Assigned(FSyncthingConnectLock) then
    FSyncthingConnectLock.Enter;
  try
    if not EnsureSyncthingApiReady then
      Exit(False);

    if FSyncthingAPI.Connected and FSyncthingAPI.IsRunning then
      Exit(True);

    if FSyncthingAPI.Connected then
      FSyncthingAPI.Disconnect;

    Result := FSyncthingAPI.Connect;
    if Result then
      DoLog(TrFmt('TaskManager.Core.SyncthingConnected', 'Syncthing: 已连接 (ID: %s...)', [Copy(FSyncthingAPI.SystemStatus.MyID, 1, 7)]), 0)
    else
      DoLog(Tr('TaskManager.Core.SyncthingConnectionFailed', 'Syncthing: 连接 API 失败'), 2);
  finally
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Leave;
  end;
end;

function TTaskManager.EnsureSyncthingProcessReady: Boolean;
var
  Deadline: UInt64;
  ErrorDetails, ConfigFile, BeforeXml, AfterXml: string;
  WasRunning, OptionsChanged: Boolean;
  AirGapConfig: TAirGapConfig;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  if Assigned(FSyncthingConnectLock) then
    FSyncthingConnectLock.Enter;
  try
    AirGapConfig := TAirGapConfig.Default;
    AirGapConfig.AirGappedMode := GetConfigBool('Network.AirGappedMode', False);
    AirGapConfig.DiscoveryServer := GetConfig('Network.DiscoveryServer', '');
    AirGapConfig.RelayServer := GetConfig('Network.RelayServer', '');

    if (AirGapConfig.AirGappedMode and not DeepSyncUnlock.HasFeature(dfAirGappedMode)) or
       (((AirGapConfig.DiscoveryServer <> '') or (AirGapConfig.RelayServer <> '')) and
        not DeepSyncUnlock.HasFeature(dfPrivateRelay)) then
    begin
      if FSyncthingAPI.Connected then
        FSyncthingAPI.Disconnect;
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;
      DoLog('Network policy requires an active Professional or Enterprise entitlement', 2);
      Exit(False);
    end;

    if not FSyncthingProcess.FindSyncthing then
    begin
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;
      ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      if ErrorDetails <> '' then
        DoLog(TrFmt('TaskManager.Core.SyncthingStartFailedFmt', 'Syncthing：启动失败: %s', [ErrorDetails]), 2)
      else
        DoLog(Tr('TaskManager.Core.SyncthingNotFound', 'Syncthing: 未找到 syncthing.exe'), 2);
      Exit(False);
    end;

    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;

    WasRunning := FSyncthingProcess.IsRunning;
    if AirGapConfig.AirGappedMode then
    begin
      ConfigFile := TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml');
      if TFile.Exists(ConfigFile) then
        BeforeXml := TFile.ReadAllText(ConfigFile)
      else
        BeforeXml := '';

      if not FSyncthingAPI.EnsureAirGappedOptions then
      begin
        if FSyncthingAPI.Connected then
          FSyncthingAPI.Disconnect;
        if FSyncthingProcess.IsRunning then
          FSyncthingProcess.Stop;
        Exit(False);
      end;

      AfterXml := TFile.ReadAllText(ConfigFile);
      OptionsChanged := BeforeXml <> AfterXml;
      if WasRunning and OptionsChanged then
      begin
        if FSyncthingAPI.Connected then
          FSyncthingAPI.Disconnect;
        FSyncthingProcess.Stop;
        if not FSyncthingAPI.EnsureAirGappedOptions then
        begin
          if FSyncthingProcess.IsRunning then
            FSyncthingProcess.Stop;
          Exit(False);
        end;
      end;
    end;

    if not FSyncthingProcess.IsRunning then
    begin
      DoLog(Tr('TaskManager.Core.SyncthingStarting', 'Syncthing: 正在启动服务...'), 0);
      if not FSyncthingProcess.Start then
      begin
        ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
        if ErrorDetails <> '' then
          DoLog(TrFmt('TaskManager.Core.SyncthingStartFailedFmt', 'Syncthing：启动失败: %s', [ErrorDetails]), 2)
        else
          DoLog(Tr('TaskManager.Core.SyncthingStartFailed', 'Syncthing: 启动失败'), 2);
        Exit(False);
      end;
    end;

    // 接管/启动后可能改写了 SyncthingPath / ConfigPath（例如接管了本机用户自己装的
    // Syncthing，见 TSyncthingProcess.TryAdoptLocalInstance）。持久化这两条路径：
    // 下次启动即使该实例尚未运行，也会用同一份 exe 与 home（同一设备身份、已有
    // 远端设备与共享文件夹），而不是回到托管目录重新生成一套新身份。
    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
    if (FSyncthingProcess.SyncthingPath <> '') and
       not SameText(Trim(GetConfig('Syncthing.Path', '')), FSyncthingProcess.SyncthingPath) then
      SetConfig('Syncthing.Path', FSyncthingProcess.SyncthingPath);
    if (FSyncthingProcess.ConfigPath <> '') and
       not SameText(Trim(GetConfig('Syncthing.ConfigPath', '')), FSyncthingProcess.ConfigPath) then
      SetConfig('Syncthing.ConfigPath', FSyncthingProcess.ConfigPath);

    Deadline := GetTaskManagerTickCount + 10000;
    while (GetTaskManagerTickCount < Deadline) and
          (not FSyncthingProcess.IsRunning or
           not TFile.Exists(TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml'))) do
    begin
      if FIsDestroying then
        Exit(False);
      TThread.Sleep(200);
    end;

    Result := FSyncthingProcess.IsRunning and
              TFile.Exists(TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml'));
    if not Result then
    begin
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;
      Exit(False);
    end;

    if AirGapConfig.AirGappedMode and
       not FSyncthingAPI.EnsureAirGappedOptions then
    begin
      if FSyncthingAPI.Connected then
        FSyncthingAPI.Disconnect;
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;
      Exit(False);
    end;
  finally
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Leave;
  end;
end;

procedure TTaskManager.WarmupSyncthing;
var
  ConfiguredSyncthingPath: string;
  ConfiguredSyncthingConfigPath: string;
  ConfiguredSyncthingBaseURL: string;
  Coalesced: Boolean;
  // 闭包可见的取消探针：匿名方法按引用捕获局部变量，Start 之前必已赋值。
  WorkerRef: TManagedWorker;
begin
  if FIsDestroying then
    Exit;

  // 幂等：上一轮暖机（启动 Syncthing + 恢复任务 + 拉起实时引擎）还在跑时直接返回。
  // 若在这里 Terminate/FreeAndNil 它，而它正卡在 RestorePersistedLocalTasks 里，
  // 线程会继续访问已释放的 TTaskManager 成员 —— 实测就是进程级 Runtime error 216
  // （崩溃点落在 RTL 的 System.@DoneExcept，即线程 try..finally 收尾阶段）。
  // 合并判断锁内读；合并分支不清 Busy：在跑的那一代暖机结束后由它自己清。
  FSyncthingWarmupLock.Enter;
  try
    Coalesced := Assigned(FSyncthingWarmupThread) and
      not FSyncthingWarmupThread.Finished;
  finally
    FSyncthingWarmupLock.Leave;
  end;

  if Coalesced then
  begin
    DoLog('Syncthing warmup already in progress; request coalesced', 1);
    Exit;
  end;

  if Assigned(FSyncthingWarmupThread) then
    ReleaseSyncthingWarmupThread;

  ConfiguredSyncthingPath := ResolveOptionalPathFromRoot(GetConfig('Syncthing.Path', ''));
  ConfiguredSyncthingConfigPath := ResolveOptionalPathFromRoot(
    GetConfig('Syncthing.ConfigPath', ''));
  ConfiguredSyncthingBaseURL := Trim(GetConfig('Syncthing.BaseURL', ''));

  if ConfiguredSyncthingPath <> '' then
    FSyncthingProcess.SyncthingPath := ConfiguredSyncthingPath;
  if ConfiguredSyncthingConfigPath <> '' then
    FSyncthingProcess.ConfigPath := ConfiguredSyncthingConfigPath;
  if ConfiguredSyncthingBaseURL <> '' then
    FSyncthingProcess.GUIAddress := ConfiguredSyncthingBaseURL;

  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;

  FSyncthingWarmupLock.Enter;
  try
    WorkerRef := nil;
    // 每一代 worker 单独计时：上一代的 SetEvent 不得让本代的"已启动"判断失真
    // （自动重置事件在无人等待时会保持置位）。
    if Assigned(FSyncthingWarmupStarted) then
      FSyncthingWarmupStarted.ResetEvent;
    FSyncthingWarmupThread := TManagedWorker.Create(
      procedure
      begin
        // 第一条语句：确认"已在执行"。ReleaseSyncthingWarmupThread 据此再发 Cancel，
        // 避免 RTL 因 Terminated 早到而整段跳过 Execute，使本 worker 永不发布
        // Finished、永久滞留隔离区。
        if Assigned(FSyncthingWarmupStarted) then
          FSyncthingWarmupStarted.SetEvent;
        // 注意：本线程会经 EnsureSyncthingConnected -> TryAdoptRunningConfiguration ->
        // TryLoadRuntimeConfigFromConfigDir 创建并加载 TXMLDocument。Windows 上默认 XML
        // DOM vendor 是基于 COM 的（MSXML），要求调用线程先 CoInitialize；
        // TThread.CreateAnonymousThread 不做这件事。实测"有 syncthing-config 就崩
        // （+5s exit 216）、没有就不崩"正是由此触发。修法见 docs/debt.md：
        // 在本线程入口 CoInitialize/出口 CoUninitialize，或改用非 COM 的 DOM vendor。
        try
          // 协作取消入口检查：Cancel 置 CancelEvent 后，正在排队的暖机不再启动
          // Syncthing、不再改任务集合。WorkerRef 在 Start 之前必定已赋值。
          if Assigned(WorkerRef) and
             (WorkerRef.CancelEvent.WaitFor(0) = wrSignaled) then
            Exit;
          try
            if not FIsDestroying then
            begin
              if EnsureSyncthingConnected then
              begin
                // 与开机编排串行：两边都会写 FRemoteTasks（MASTER-006 §3）
                FBulkTaskOpLock.Enter;
                try
                  RefreshRemoteTasksFromSyncthing;
                finally
                  FBulkTaskOpLock.Leave;
                end;
              end;
              if not FIsDestroying then
              begin
                // 与开机编排串行：两边都会遍历 FLocalTasks 并启动实时引擎
                FBulkTaskOpLock.Enter;
                try
                  RestorePersistedLocalTasks;
                finally
                  FBulkTaskOpLock.Leave;
                end;
              end;
            end;
          except
            on E: Exception do
            begin
              if not FIsDestroying then
                DoLog(Format('Syncthing warmup failed: %s', [E.Message]), 1);
            end;
          end;
        finally
          // 暖机真正结束（无论成功/失败/被取消）才清除"已请求"标记，
          // 让编排线程的等待覆盖整个暖机生命周期（MASTER-006 §3）。
          // 注意：Delphi 的 try 只能带 except 或 finally 之一，故这里嵌套两层。
          FSyncthingWarmupLock.Enter;
          try
            FSyncthingWarmupBusy := False;
          finally
            FSyncthingWarmupLock.Leave;
          end;
        end;
      end, 'SyncthingWarmup');
    WorkerRef := FSyncthingWarmupThread;
  finally
    FSyncthingWarmupLock.Leave;
  end;
  FSyncthingWarmupThread.Start;
end;

procedure TTaskManager.HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);

  procedure NotifyTaskUpdated(ATask: TOmniTask);
  begin
    if not Assigned(FOnTaskUpdated) then Exit;
    if FDispatchLogOnMainThread then
      QueueToMainThread(
        procedure
        begin
          if not FIsDestroying and Assigned(FOnTaskUpdated) then
            FOnTaskUpdated(Self, ATask);
        end)
    else
      FOnTaskUpdated(Self, ATask);
  end;

var
  Task: TOmniTask;
  MatchedTask: TOmniTask;
  FolderID, DeviceID, DeviceName, FileName, FromState, ToState: string;
  Completion: Double;
  NeedBytes, GlobalBytes: Int64;
  ProgressPercent: Integer;
  LogMessage: string;
  LogLevel: Integer;
  ShouldNotify: Boolean;
begin
  // 本回调来自 Syncthing 事件线程，FRemoteTasks 同时被 IPC/编排线程写。
  // 临界区内只改任务字段、收集日志文本；DoLog/NotifyTaskUpdated 留到锁外。
  FolderID := '';
  LogMessage := '';
  LogLevel := 0;
  ShouldNotify := False;
  MatchedTask := nil;
  if AEvent.EventType = TSTEventTypes.FolderCompletion then
  begin
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    Completion := AEvent.Data.GetValue<Double>('completion', 0);
    NeedBytes := AEvent.Data.GetValue<Int64>('needBytes', 0);
    GlobalBytes := AEvent.Data.GetValue<Int64>('globalBytes', 0);
    FBulkTaskOpLock.Enter;
    try
      for Task in FRemoteTasks do
      begin
        if Task.RemoteTaskData.FolderID <> FolderID then
          Continue;
        Task.FProgress := Completion;
        if Completion >= 100 then
        begin
          Task.FStatus := otsComplete;
          LogMessage := TrFmt('TaskManager.Core.SyncthingRemoteSyncCompleted', '远程同步完成: %s', [Task.Name]);
        end
        else if Completion > 0 then
        begin
          Task.FStatus := otsRunning;
          if (GlobalBytes > 0) and (NeedBytes > 0) then
          begin
            ProgressPercent := Round((GlobalBytes - NeedBytes) / GlobalBytes * 100);
            LogMessage := TrFmt('TaskManager.Core.SyncthingRemoteSyncProgress', '%s: %.1f%% (剩余 %.2f MB)', [ProgressPercent]);
          end;
        end;
        MatchedTask := Task;
        ShouldNotify := True;
        Break;
      end;
    finally
      FBulkTaskOpLock.Leave;
    end;
    if LogMessage <> '' then
      DoLog(LogMessage, 0);
    if ShouldNotify then
      NotifyTaskUpdated(MatchedTask);
  end
  else if AEvent.EventType = TSTEventTypes.FolderSummary then
  begin
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FBulkTaskOpLock.Enter;
    try
      for Task in FRemoteTasks do
      begin
        if Task.RemoteTaskData.FolderID = FolderID then
        begin
          MatchedTask := Task;
          ShouldNotify := True;
          Break;
        end;
      end;
    finally
      FBulkTaskOpLock.Leave;
    end;
    if ShouldNotify then
      NotifyTaskUpdated(MatchedTask);
  end
  else if AEvent.EventType = TSTEventTypes.DeviceConnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DeviceName := AEvent.Data.GetValue<string>('deviceName', DeviceID);
    DoLog(TrFmt('TaskManager.Core.SyncthingDeviceConnected', '🟢 设备已连接: %s', [DeviceName]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.DeviceDisconnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DoLog(TrFmt('TaskManager.Core.SyncthingDeviceDisconnected', '🔴 设备已断开: %s...', [Copy(DeviceID, 1, 7)]), 1);
  end
  else if AEvent.EventType = TSTEventTypes.ItemFinished then
  begin
    FileName := AEvent.Data.GetValue<string>('item', '');
    if FileName <> '' then
      DoLog(TrFmt('TaskManager.Core.SyncthingFileSynced', '✓ 文件同步: %s', [ExtractFileName(FileName)]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.StateChanged then
  begin
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FromState := AEvent.Data.GetValue<string>('from', '');
    ToState := AEvent.Data.GetValue<string>('to', '');
    LogLevel := 0;
    FBulkTaskOpLock.Enter;
    try
      for Task in FRemoteTasks do
      begin
        if Task.RemoteTaskData.FolderID <> FolderID then
          Continue;
        if ToState = 'syncing' then
        begin
          Task.FStatus := otsRunning;
          LogMessage := TrFmt('TaskManager.Core.SyncthingSyncing', '🔄 正在同步: %s', [Task.Name]);
        end
        else if ToState = 'idle' then
        begin
          if Task.FProgress >= 100 then
            Task.FStatus := otsComplete
          else
            Task.FStatus := otsIdle;
        end
        else if ToState = 'scanning' then
          LogMessage := TrFmt('TaskManager.Core.SyncthingScanning', '🔍 正在扫描: %s', [Task.Name])
        else if ToState = 'error' then
        begin
          Task.FStatus := otsError;
          LogMessage := TrFmt('TaskManager.Core.SyncthingError', '❌ 同步错误: %s', [Task.Name]);
          LogLevel := 2;
        end;
        MatchedTask := Task;
        ShouldNotify := True;
        Break;
      end;
    finally
      FBulkTaskOpLock.Leave;
    end;
    if LogMessage <> '' then
      DoLog(LogMessage, LogLevel);
    if ShouldNotify then
      NotifyTaskUpdated(MatchedTask);
  end;
end;

procedure TTaskManager.HandleSyncthingError(Sender: TObject; const AError: string);
begin
  DoLog(TrFmt('TaskManager.Core.SyncthingError2', 'Syncthing 错误: %s', [AError]), 2);
end;

procedure TTaskManager.RecordTaskMRU(Task: TOmniTask);
var
  UB: TDeepBaseManager;
  Category, ItemKey, DisplayName: string;
begin
  if not Assigned(Task) then Exit;
  
  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) or not UB.IsInitialized then Exit;
  
  try
    // Determine category based on task type
    case Task.TaskType of
      ottLocal: Category := 'SyncTask.Local';
      ottRemote: Category := 'SyncTask.Remote';
      ottCloud: Category := 'SyncTask.Cloud';
    else
      Category := 'SyncTask.Other';
    end;
    
    // Use task ID as unique key
    ItemKey := Task.ID;
    
    // Display name shows task name and paths
    DisplayName := Format('%s (%s -> %s)', [Task.Name, Task.SourcePath, Task.TargetPath]);
    
    // Record to MRU (accessed/completed task)
    UB.MRU.AddMRU(Category, ItemKey, DisplayName, 0);
  except
    // MRU recording is non-critical, silently ignore errors
  end;
end;

procedure TTaskManager.LoadLocalTasks;
var
  DbTasks: TArray<uSyncDatabase.TSyncTask>;
  DbTask: uSyncDatabase.TSyncTask;
  Task: TOmniTask;
begin
  FLocalTasks.Clear;
  try
    DbTasks := FSyncDatabase.GetAllSyncTasks;
    for DbTask in DbTasks do
    begin
      Task := TOmniTask.Create;
      Task.FID := IntToStr(DbTask.TaskID);
      Task.FTaskType := ottLocal;
      Task.FName := DbTask.Name;
      Task.FSourcePath := DbTask.SourcePath;
      Task.FTargetPath := DbTask.TargetPath;
      Task.FEnabled := DbTask.IsEnabled;
      Task.FAutoResume := DbTask.AutoResume;
      Task.FStatus := otsIdle;
      
      Task.FLocalTaskData.TaskName := Task.FName;
      Task.FLocalTaskData.SourcePath := Task.FSourcePath;
      Task.FLocalTaskData.TargetPath := Task.FTargetPath;
      Task.FLocalTaskData.SyncMode := Integer(DbTask.SyncMode);
      Task.FLocalTaskData.SyncDirection := Integer(DbTask.SyncDirection);
      Task.FLocalTaskData.FileCategory := Integer(DbTask.FileType);
      Task.FLocalTaskData.Enabled := Task.FEnabled;
      Task.FLocalTaskData.FilterRules := DbTask.FilterRules;
      Task.FLocalTaskData.UseDefaultExcludes := DbTask.UseDefaultExcludes;

      if Assigned(FindDuplicateLocalTask(Task.LocalTaskData)) then
        Task.Free
      else
        FLocalTasks.Add(Task);
    end;
  except
    on E: Exception do
      DoLog(TrFmt('TaskManager.Core.LoadingDbFailed', '从数据库加载局域网任务失败: %s', [E.Message]), 2);
  end;

  if FLocalTasks.Count > 0 then
    DoLog(TrFmt('TaskManager.Core.LoadingFromDb', '已从数据库加载 %d 个局域网同步任务', [FLocalTasks.Count]), 0);
end;

procedure TTaskManager.LoadRemoteTasks;
var
  Folders: TObjectList<TSTFolder>;
  Folder: TSTFolder;
  Task: TOmniTask;
  LocalDeviceID: string;
  DeviceID: string;
  RemoteDeviceIDs: TArray<string>;
  RemoteCount: Integer;
begin
  FRemoteTasks.Clear;
  Folders := nil;
  try
    LocalDeviceID := Trim(GetSyncthingLocalDeviceID);
    Folders := FSyncthingAPI.GetFolders;
    if not Assigned(Folders) then
      Exit;

    for Folder in Folders do
    begin
      if not Assigned(Folder) then
        Continue;

      SetLength(RemoteDeviceIDs, 0);
      for DeviceID in Folder.Devices do
      begin
        if Trim(DeviceID) = '' then
          Continue;
        if (LocalDeviceID <> '') and SameText(DeviceID, LocalDeviceID) then
          Continue;
        SetLength(RemoteDeviceIDs, Length(RemoteDeviceIDs) + 1);
        RemoteDeviceIDs[High(RemoteDeviceIDs)] := DeviceID;
      end;

      if Length(RemoteDeviceIDs) = 0 then
        Continue;

      Task := TOmniTask.Create;
      Task.FID := Folder.FolderID;
      Task.FTaskType := ottRemote;
      Task.FName := Folder.DisplayLabel;
      if Trim(Task.FName) = '' then
        Task.FName := Folder.FolderID;
      Task.FSourcePath := Folder.Path;
      Task.FTargetPath := Tr('TaskManager.Core.RemoteTargetPath', 'Syncthing 多设备同步');
      Task.FEnabled := not Folder.Paused;
      if Folder.Paused then
        Task.FStatus := otsPaused
      else
        Task.FStatus := otsRunning;
      Task.FRemoteTaskData.FolderID := Folder.FolderID;
      Task.FRemoteTaskData.FolderLabel := Task.FName;
      Task.FRemoteTaskData.LocalPath := Folder.Path;
      Task.FRemoteTaskData.DeviceIDs := Copy(RemoteDeviceIDs);
      Task.FRemoteTaskData.Enabled := Task.FEnabled;
      FRemoteTasks.Add(Task);
    end;
  except
    on E: Exception do
      DoLog(TrFmt('TaskManager.Core.LoadRemoteTasksFailed', '恢复远端同步任务失败: %s', [E.Message]), 2);
  end;

  RemoteCount := FRemoteTasks.Count;
  if RemoteCount > 0 then
    DoLog(TrFmt('TaskManager.Core.LoadedRemoteTasks', '已恢复 %d 个远端同步任务', [RemoteCount]), 0);
end;

procedure TTaskManager.SaveLocalTasks;
begin
  // 兼容旧调用；局域网任务持久化由 DataDB (TSyncDatabase.sync_tasks) 负责。
end;

function TTaskManager.BuildCloudTaskPayloadJSON(const ATask: TOmniTask): string;
var
  JSONObj: TJSONObject;
  DirInt: Integer;
  ConflictInt: Integer;
begin
  Result := '';
  if not Assigned(ATask) then
    Exit;

  JSONObj := TJSONObject.Create;
  try
    JSONObj.AddPair('id', ATask.ID);
    JSONObj.AddPair('name', ATask.Name);
    JSONObj.AddPair('localPath', ATask.CloudTaskData.LocalPath);
    JSONObj.AddPair('remotePath', ATask.CloudTaskData.RemotePath);
    JSONObj.AddPair('remoteFolderId', ATask.CloudTaskData.RemoteFolderId);
    JSONObj.AddPair('driveId', ATask.CloudTaskData.RemoteBucketOrDrive);
    JSONObj.AddPair('remoteBucketOrDrive', ATask.CloudTaskData.RemoteBucketOrDrive);
    JSONObj.AddPair('enabled', TJSONBool.Create(ATask.Enabled));
    JSONObj.AddPair('storageType', CloudStorageTypeName(ATask.CloudTaskData.StorageType));

    case ATask.CloudTaskData.Direction of
      ctdUpload: DirInt := 0;
      ctdDownload: DirInt := 1;
    else
      DirInt := 2;
    end;
    JSONObj.AddPair('direction', TJSONNumber.Create(DirInt));

    case ATask.CloudTaskData.ConflictStrategy of
      ccsLocalPriority: ConflictInt := 0;
      ccsRemotePriority: ConflictInt := 1;
      ccsNewerWins: ConflictInt := 2;
      ccsSkip: ConflictInt := 3;
      ccsManual: ConflictInt := 4;
    else
      ConflictInt := 2;
    end;
    JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(ConflictInt));

    JSONObj.AddPair('domainId', ATask.CloudTaskData.DomainId);
    JSONObj.AddPair('clientId', ATask.CloudTaskData.ClientId);
    JSONObj.AddPair('accessTokenRef',
      StoreCloudCredential(ATask.ID, 'accessToken', ATask.CloudTaskData.AccessToken));
    JSONObj.AddPair('refreshTokenRef',
      StoreCloudCredential(ATask.ID, 'refreshToken', ATask.CloudTaskData.RefreshToken));
    JSONObj.AddPair('tokenExpiresAt', TJSONNumber.Create(ATask.CloudTaskData.TokenExpiresAt));

    JSONObj.AddPair('s3AccessKey', ATask.CloudTaskData.S3AccessKey);
    JSONObj.AddPair('s3SecretKeyRef',
      StoreCloudCredential(ATask.ID, 's3SecretKey', ATask.CloudTaskData.S3SecretKey));
    JSONObj.AddPair('s3Endpoint', ATask.CloudTaskData.S3Endpoint);
    JSONObj.AddPair('s3Region', ATask.CloudTaskData.S3Region);

    JSONObj.AddPair('webdavUrl', ATask.CloudTaskData.WebDAVUrl);
    JSONObj.AddPair('webdavUsername', ATask.CloudTaskData.WebDAVUsername);
    JSONObj.AddPair('webdavPasswordRef',
      StoreCloudCredential(ATask.ID, 'webdavPassword', ATask.CloudTaskData.WebDAVPassword));

    JSONObj.AddPair('oneDriveClientId', ATask.CloudTaskData.OneDriveClientId);
    JSONObj.AddPair('oneDriveRedirectUri', ATask.CloudTaskData.OneDriveRedirectUri);

    JSONObj.AddPair('googleDriveClientSecretRef',
      StoreCloudCredential(ATask.ID, 'googleDriveClientSecret',
        ATask.CloudTaskData.GoogleDriveClientSecret));
    JSONObj.AddPair('googleDriveRedirectUri', ATask.CloudTaskData.GoogleDriveRedirectUri);

    JSONObj.AddPair('baiduPanAppKey', ATask.CloudTaskData.BaiduPanAppKey);
    JSONObj.AddPair('baiduPanSecretKeyRef',
      StoreCloudCredential(ATask.ID, 'baiduPanSecretKey',
        ATask.CloudTaskData.BaiduPanSecretKey));
    JSONObj.AddPair('baiduPanRemotePath', ATask.CloudTaskData.BaiduPanRemotePath);

    JSONObj.AddPair('credentialsEncrypted', TJSONBool.Create(True));
    JSONObj.AddPair('secretStoreVersion', TJSONNumber.Create(2));
    Result := JSONObj.ToJSON;
  finally
    JSONObj.Free;
  end;
end;

function TTaskManager.TryApplyCloudTaskPayloadJSON(ATask: TOmniTask;
  const APayloadJSON: string; out AMigrated: Boolean): Boolean;
var
  JSONObj: TJSONObject;
  TypeStr: string;
  DirInt: Integer;
  ConflictInt: Integer;
  SecretStoreVersion: Integer;
  SecretTaskID: string;
  RemoteRoot: string;
begin
  Result := False;
  AMigrated := False;
  if not Assigned(ATask) then
    Exit;
  if Trim(APayloadJSON) = '' then
    Exit;

  JSONObj := TJSONObject.ParseJSONValue(APayloadJSON) as TJSONObject;
  if not Assigned(JSONObj) then
    Exit;

  try
    if ATask.FID = '' then
      ATask.FID := JSONObj.GetValue<string>('id', '');
    ATask.FTaskType := ottCloud;
    ATask.FName := JSONObj.GetValue<string>('name', ATask.FName);
    ATask.FSourcePath := JSONObj.GetValue<string>('localPath', ATask.FSourcePath);
    ATask.FEnabled := JSONObj.GetValue<Boolean>('enabled', ATask.FEnabled);
    ATask.FStatus := otsIdle;

    ATask.FCloudTaskData.TaskName := ATask.FName;
    ATask.FCloudTaskData.LocalPath := ATask.FSourcePath;
    ATask.FCloudTaskData.RemotePath := JSONObj.GetValue<string>('remotePath', ATask.FCloudTaskData.RemotePath);
    ATask.FCloudTaskData.RemoteFolderId := JSONObj.GetValue<string>('remoteFolderId', ATask.FCloudTaskData.RemoteFolderId);
    RemoteRoot := JSONObj.GetValue<string>('remoteBucketOrDrive',
      JSONObj.GetValue<string>('driveId', ATask.FCloudTaskData.RemoteBucketOrDrive));
    ATask.FCloudTaskData.RemoteBucketOrDrive := RemoteRoot;
    ATask.FCloudTaskData.Enabled := ATask.FEnabled;

    TypeStr := JSONObj.GetValue<string>('storageType', 's3');
    try
      ATask.FCloudTaskData.StorageType := ParseCloudStorageType(TypeStr);
    except
      ATask.FCloudTaskData.StorageType := cstS3;
    end;

    DirInt := JSONObj.GetValue<Integer>('direction', 1);
    case DirInt of
      0: ATask.FCloudTaskData.Direction := ctdUpload;
      1: ATask.FCloudTaskData.Direction := ctdDownload;
    else
      ATask.FCloudTaskData.Direction := ctdTwoWay;
    end;

    ConflictInt := JSONObj.GetValue<Integer>('conflictStrategy', 2);
    case ConflictInt of
      0: ATask.FCloudTaskData.ConflictStrategy := ccsLocalPriority;
      1: ATask.FCloudTaskData.ConflictStrategy := ccsRemotePriority;
      2: ATask.FCloudTaskData.ConflictStrategy := ccsNewerWins;
      3: ATask.FCloudTaskData.ConflictStrategy := ccsSkip;
      4: ATask.FCloudTaskData.ConflictStrategy := ccsManual;
    else
      ATask.FCloudTaskData.ConflictStrategy := ccsNewerWins;
    end;

    SecretStoreVersion := JSONObj.GetValue<Integer>('secretStoreVersion', 1);
    SecretTaskID := JSONObj.GetValue<string>('id', ATask.FID);
    if SecretTaskID = '' then
      SecretTaskID := ATask.FID;

    ATask.FCloudTaskData.DomainId := JSONObj.GetValue<string>('domainId', '');
    ATask.FCloudTaskData.ClientId := JSONObj.GetValue<string>('clientId', '');
    if SecretStoreVersion < 2 then
      // 只要走到 legacy 分支就说明库里的 payload 还是 v1，需要回写成引用格式。
      AMigrated := True;
    if SecretStoreVersion >= 2 then
    begin
      ATask.FCloudTaskData.AccessToken := LoadCredentialRef(JSONObj, 'accessTokenRef');
      ATask.FCloudTaskData.RefreshToken := LoadCredentialRef(JSONObj, 'refreshTokenRef');
    end
    else
    begin
      // One-time migration of legacy in-DB credentials. Failures propagate.
      ATask.FCloudTaskData.AccessToken := MigrateLegacyCredential(JSONObj,
        'accessToken', TTaskManager.BuildCloudSecretName(SecretTaskID, 'accessToken'));
      ATask.FCloudTaskData.RefreshToken := MigrateLegacyCredential(JSONObj,
        'refreshToken', TTaskManager.BuildCloudSecretName(SecretTaskID, 'refreshToken'));
    end;
    ATask.FCloudTaskData.TokenExpiresAt := JSONObj.GetValue<Double>('tokenExpiresAt', 0);

    ATask.FCloudTaskData.S3AccessKey := JSONObj.GetValue<string>('s3AccessKey', '');
    if SecretStoreVersion >= 2 then
      ATask.FCloudTaskData.S3SecretKey := LoadCredentialRef(JSONObj, 's3SecretKeyRef')
    else
      ATask.FCloudTaskData.S3SecretKey := MigrateLegacyCredential(JSONObj,
        's3SecretKey', TTaskManager.BuildCloudSecretName(SecretTaskID, 's3SecretKey'));
    ATask.FCloudTaskData.S3Endpoint := JSONObj.GetValue<string>('s3Endpoint', '');
    ATask.FCloudTaskData.S3Region := JSONObj.GetValue<string>('s3Region', 'us-east-1');

    ATask.FCloudTaskData.WebDAVUrl := JSONObj.GetValue<string>('webdavUrl', '');
    ATask.FCloudTaskData.WebDAVUsername := JSONObj.GetValue<string>('webdavUsername', '');
    if SecretStoreVersion >= 2 then
      ATask.FCloudTaskData.WebDAVPassword := LoadCredentialRef(JSONObj, 'webdavPasswordRef')
    else
      ATask.FCloudTaskData.WebDAVPassword := MigrateLegacyCredential(JSONObj,
        'webdavPassword', TTaskManager.BuildCloudSecretName(SecretTaskID, 'webdavPassword'));

    ATask.FCloudTaskData.OneDriveClientId := JSONObj.GetValue<string>('oneDriveClientId', '');
    ATask.FCloudTaskData.OneDriveRedirectUri := JSONObj.GetValue<string>('oneDriveRedirectUri', 'http://localhost');

    if SecretStoreVersion >= 2 then
      ATask.FCloudTaskData.GoogleDriveClientSecret :=
        LoadCredentialRef(JSONObj, 'googleDriveClientSecretRef')
    else
      ATask.FCloudTaskData.GoogleDriveClientSecret := MigrateLegacyCredential(
        JSONObj, 'googleDriveClientSecret',
        TTaskManager.BuildCloudSecretName(SecretTaskID, 'googleDriveClientSecret'));
    ATask.FCloudTaskData.GoogleDriveRedirectUri := JSONObj.GetValue<string>('googleDriveRedirectUri', 'http://localhost');

    ATask.FCloudTaskData.BaiduPanAppKey := JSONObj.GetValue<string>('baiduPanAppKey', '');
    if SecretStoreVersion >= 2 then
      ATask.FCloudTaskData.BaiduPanSecretKey :=
        LoadCredentialRef(JSONObj, 'baiduPanSecretKeyRef')
    else
      ATask.FCloudTaskData.BaiduPanSecretKey := MigrateLegacyCredential(
        JSONObj, 'baiduPanSecretKey',
        TTaskManager.BuildCloudSecretName(SecretTaskID, 'baiduPanSecretKey'));
    ATask.FCloudTaskData.BaiduPanRemotePath := JSONObj.GetValue<string>('baiduPanRemotePath', '');

    if RemoteRoot <> '' then
      ATask.FTargetPath := RemoteRoot + '/' + ATask.FCloudTaskData.RemotePath
    else
      ATask.FTargetPath := ATask.FCloudTaskData.RemotePath;

    Result := True;
  finally
    JSONObj.Free;
  end;
end;

function TTaskManager.BuildCloudTaskRecord(
  const ATask: TOmniTask): uSyncDatabase.TCloudTaskRecord;
begin
  FillChar(Result, SizeOf(Result), 0);
  if not Assigned(ATask) then
    Exit;

  Result.TaskID := ATask.ID;
  Result.Name := ATask.Name;
  if ATask.CloudTaskData.LocalPath <> '' then
    Result.LocalPath := ATask.CloudTaskData.LocalPath
  else
    Result.LocalPath := ATask.SourcePath;

  if ATask.TargetPath <> '' then
    Result.RemotePath := ATask.TargetPath
  else if ATask.CloudTaskData.RemoteBucketOrDrive <> '' then
    Result.RemotePath := ATask.CloudTaskData.RemoteBucketOrDrive + '/' + ATask.CloudTaskData.RemotePath
  else
    Result.RemotePath := ATask.CloudTaskData.RemotePath;

  Result.IsEnabled := ATask.Enabled;
  Result.PayloadJSON := BuildCloudTaskPayloadJSON(ATask);
end;

procedure TTaskManager.LoadCloudTasks;
var
  DbTasks: TArray<uSyncDatabase.TCloudTaskRecord>;
  DbTask: uSyncDatabase.TCloudTaskRecord;
  Task: TOmniTask;
  Migrated: Boolean;
  AnyMigrated: Boolean;
begin
  FCloudTasks.Clear;
  AnyMigrated := False;

  try
    DbTasks := FSyncDatabase.GetAllCloudTasks;
    for DbTask in DbTasks do
    begin
      Task := TOmniTask.Create;
      try
        Task.FID := DbTask.TaskID;
        Task.FTaskType := ottCloud;
        Task.FName := DbTask.Name;
        Task.FSourcePath := DbTask.LocalPath;
        Task.FTargetPath := DbTask.RemotePath;
        Task.FEnabled := DbTask.IsEnabled;
        Task.FStatus := otsIdle;
        Migrated := False;
        // WO-002 R2 返工：单条迁移/解析失败必须独立隔离。原来整段 for 只包一层
        // try，任何一条任务抛异常（例如密钥存储不可用）都会让后面的任务全部
        // 加载不到——用户看到的是"任务列表少了一半"，而不是一条任务有问题。
        try
          if not TryApplyCloudTaskPayloadJSON(Task, DbTask.PayloadJSON, Migrated) then
          begin
            Task.FCloudTaskData.TaskName := Task.FName;
            Task.FCloudTaskData.LocalPath := Task.FSourcePath;
            Task.FCloudTaskData.RemotePath := DbTask.RemotePath;
            Task.FCloudTaskData.Enabled := Task.FEnabled;
          end;
        except
          on E: Exception do
          begin
            DoLog(Format('Cloud task %s failed to load and was skipped: %s',
              [DbTask.TaskID, E.Message]), 1);
            Migrated := False;
            Task.FCloudTaskData.TaskName := Task.FName;
            Task.FCloudTaskData.LocalPath := Task.FSourcePath;
            Task.FCloudTaskData.RemotePath := DbTask.RemotePath;
            Task.FCloudTaskData.Enabled := Task.FEnabled;
          end;
        end;
        FCloudTasks.Add(Task);
        if Migrated then
          AnyMigrated := True;
      except
        on E: Exception do
        begin
          // 连兜底填充都失败：这条任务无法安全加入集合，释放后继续下一条。
          Task.Free;
          DoLog(Format('Cloud task %s could not be constructed: %s',
            [DbTask.TaskID, E.Message]), 1);
        end;
      end;
    end;

    if FCloudTasks.Count > 0 then
      DoLog(TrFmt('TaskManager.Core.LoadedCloudTasks', '已加载 %d 个云同步任务', [FCloudTasks.Count]), 0);

    // 有任务从 v1 明文格式迁到引用格式：立刻回写，把 deepsync.db 升级为 v2。
    // 否则每次启动都要重新迁移一遍，且库里长期留着明文凭据。
    if AnyMigrated then
    begin
      SaveCloudTasks;
      DoLog('Cloud task payloads migrated to secret-reference format and persisted', 0);
    end;
  except
    on E: Exception do
      DoLog(TrFmt('TaskManager.Core.LoadCloudTasksFailed', '加载云同步任务失败: %s', [E.Message]), 2);
  end;
end;

procedure TTaskManager.SaveCloudTasks;
var
  Task: TOmniTask;
  RecordItem: uSyncDatabase.TCloudTaskRecord;
begin
  try
    for Task in FCloudTasks do
    begin
      RecordItem := BuildCloudTaskRecord(Task);
      FSyncDatabase.UpsertCloudTask(RecordItem);
    end;
  except
    on E: Exception do
      DoLog(TrFmt('TaskManager.Core.SaveCloudTasksFailed', '保存云同步任务失败: %s', [E.Message]), 2);
  end;
end;

function TTaskManager.AddLocalTask(const Data: TLocalTaskData): TOmniTask;
var
  DbTask: uSyncDatabase.TSyncTask;
  ExistingTask: TOmniTask;
  NewID: Integer;
  NormData: TLocalTaskData;
  SyncModeValue: Integer;
  SyncDirectionValue: Integer;
  FileCategoryValue: Integer;
begin
  Result := nil;
  NormData := Data;

  // Normalize incoming integer fields to valid enum ranges.
  SyncModeValue := EnsureRange(NormData.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  SyncDirectionValue := EnsureRange(NormData.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  FileCategoryValue := EnsureRange(NormData.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));
  NormData.SyncMode := SyncModeValue;
  NormData.SyncDirection := SyncDirectionValue;
  NormData.FileCategory := FileCategoryValue;

  // 检查路径嵌套
  if IsPathNested(NormData.SourcePath, NormData.TargetPath) then
  begin
    DoLog(Tr('TaskManager.Core.CreateTaskFailed', '创建任务失败: 源目录和目标目录不能相同或相互包含'), 2);
    Exit;
  end;

  ExistingTask := FindDuplicateLocalTask(NormData);
  if Assigned(ExistingTask) then
  begin
    DoLog(Format('Duplicate local task ignored: %s', [NormData.TaskName]), 1);
    Exit(ExistingTask);
  end;

  // 先写入 DataDB
  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := 0;
  DbTask.Name := NormData.TaskName;
  DbTask.SourcePath := NormData.SourcePath;
  DbTask.TargetPath := NormData.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(NormData.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(NormData.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := NormData.Enabled;
  DbTask.AutoResume := NormData.Enabled and (NormData.SyncMode = 1);
  DbTask.FilterRules := NormData.FilterRules;
  DbTask.UseDefaultExcludes := NormData.UseDefaultExcludes;
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(NormData.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    NewID := FSyncDatabase.CreateSyncTask(DbTask);
  except
    on E: Exception do
    begin
      DoLog(TrFmt('TaskManager.Core.CreateLocalTaskDbError', '创建局域网任务失败（数据库错误）: %s', [E.Message]), 2);
      Exit;
    end;
  end;

  if NewID <= 0 then
  begin
    DoLog(Tr('TaskManager.Core.CreateLocalTaskNoDb', '创建局域网任务失败: 无法写入数据库'), 2);
    Exit;
  end;

  // 建立内存对象
  Result := TOmniTask.Create;
  Result.FID := IntToStr(NewID);
  Result.FTaskType := ottLocal;
  Result.FName := NormData.TaskName;
  Result.FSourcePath := NormData.SourcePath;
  Result.FTargetPath := NormData.TargetPath;
  Result.FEnabled := NormData.Enabled;
  Result.FStatus := otsIdle;
  Result.FLocalTaskData := NormData;
  
  FLocalTasks.Add(Result);
  DoLog(TrFmt('TaskManager.Core.CreatedLocalTask', '创建局域网任务: %s', [NormData.TaskName]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
  
  // 任务创建后自动启动同步
  if Result.Enabled then
  begin
    DoLog(TrFmt('TaskManager.Core.AutoStartTask', '自动启动任务: %s', [NormData.TaskName]), 0);
    StartLocalTask(Result.ID);
  end;
end;

function TTaskManager.UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
var
  Task: TOmniTask;
  DbTask: uSyncDatabase.TSyncTask;
  DbID: Integer;
  ExistingTask: TOmniTask;
  NormData: TLocalTaskData;
begin
  Result := False;
  NormData := Data;
  NormData.SyncMode := EnsureRange(NormData.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  NormData.SyncDirection := EnsureRange(NormData.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  NormData.FileCategory := EnsureRange(NormData.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));

  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;

  // 调用方未携带排除规则时沿用存量值：DB 只走这条更新路径，空串写库等于清空用户配置
  if NormData.FilterRules = '' then
    NormData.FilterRules := Task.FLocalTaskData.FilterRules;

  // 检查路径嵌套
  if IsPathNested(NormData.SourcePath, NormData.TargetPath) then
  begin
    DoLog(Tr('TaskManager.Core.UpdateTaskFailed', '更新任务失败: 源目录和目标目录不能相同或相互包含'), 2);
    Exit;
  end;

  ExistingTask := FindDuplicateLocalTask(NormData, TaskID);
  if Assigned(ExistingTask) then
  begin
    DoLog(Format('Duplicate local task update ignored: %s', [NormData.TaskName]), 1);
    Exit;
  end;
  
  // 更新内存对象
  Task.FName := NormData.TaskName;
  Task.FSourcePath := NormData.SourcePath;
  Task.FTargetPath := NormData.TargetPath;
  Task.FEnabled := NormData.Enabled;
  Task.FLocalTaskData := NormData;

  // 更新 DataDB
  if not TryStrToInt(Task.ID, DbID) then
  begin
    DoLog(TrFmt('TaskManager.Core.UpdateLocalTaskInvalidIdFmt', '更新局域网任务失败: 无效的任务 ID（非数字）: %s', [Task.ID]), 2);
    Exit;
  end;

  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := DbID;
  DbTask.Name := NormData.TaskName;
  DbTask.SourcePath := NormData.SourcePath;
  DbTask.TargetPath := NormData.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(NormData.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(NormData.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := NormData.Enabled;
  DbTask.AutoResume := Task.AutoResume;
  DbTask.FilterRules := NormData.FilterRules;
  DbTask.UseDefaultExcludes := NormData.UseDefaultExcludes;
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(NormData.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    if not FSyncDatabase.UpdateSyncTask(DbTask) then
    begin
      DoLog(Tr('TaskManager.Core.UpdateLocalTaskDbFailed', '更新局域网任务失败: 数据库更新失败'), 2);
      Exit;
    end;
  except
    on E: Exception do
    begin
      DoLog(TrFmt('TaskManager.Core.UpdateLocalTaskDbError', '更新局域网任务失败（数据库错误）: %s', [E.Message]), 2);
      Exit;
    end;
  end;
  
  Result := True;
  DoLog(TrFmt('TaskManager.Core.UpdatedLocalTask', '更新局域网任务: %s', [Data.TaskName]), 0);

  // 修改运行中的任务：旧引擎仍持有修改前的路径/规则，会继续按旧配置同步，
  // 必须先停止（StopLocalTask 现为有界等待，不会卡住 Agent 的 IPC 线程），
  // 用户重新启动后才会以新配置运行
  if IsTaskRunning(TaskID) then
  begin
    StopLocalTask(TaskID);
    DoLog(Format('Local task config changed; engine stopped, restart to apply: %s',
      [Data.TaskName]), 1);
  end;

  if not NormData.Enabled then
    SetLocalTaskResumeState(TaskID, False);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteLocalTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
  DbID: Integer;
  DbDeleted: Boolean;
  Stopped: Boolean;
begin
  Result := False;
  for I := FLocalTasks.Count - 1 downto 0 do
  begin
    if FLocalTasks[I].ID = TaskID then
    begin
      Task := FLocalTasks[I];

      // 删除前先停止任务（尤其是实时同步），避免后台引擎继续运行
      Stopped := False;
      try
        Stopped := StopLocalTask(Task.ID);
      except
      end;

      // 引擎仍在等防抖线程退出：此时删除会让旧线程在已释放的引擎/数据库上继续跑。
      // 与 Agent 的 TASK_STOP 处理保持一致——拒绝删除并保留任务，让 UI 提示重试。
      // 另外，StopLocalTask 返回 True 只代表"引擎已 join"；实时任务的 worker 可能
      // 还在初始补偿扫描里（引擎尚未注册进 FRealtimeEngines），那种情况同样不能删。
      if (not Stopped) or
         ((Task.LocalTaskData.SyncMode = 1) and IsTaskRunning(TaskID)) then
      begin
        DoLog(TrFmt('TaskManager.Core.DeleteLocalTaskStillStopping', '暂无法删除任务（后台同步线程仍在退出）: %s', [Task.Name]), 2);
        Exit(False);
      end;

      SetLocalTaskResumeState(Task.ID, False);
      
      DbDeleted := False;
      if not TryStrToInt(Task.ID, DbID) then
      begin
        DoLog(TrFmt('TaskManager.Core.UpdateLocalTaskInvalidIdFmt', '更新局域网任务失败: 无效的任务 ID（非数字）: %s', [Task.ID]), 2);
        Exit(False);
      end;

      try
        DbDeleted := Assigned(FSyncDatabase) and FSyncDatabase.DeleteSyncTask(DbID);
        if not DbDeleted then
        begin
          DoLog(TrFmt('TaskManager.Core.DeleteLocalTaskDbWarning', '删除局域网任务数据库记录失败: %s', [Task.Name]), 1);
          Exit(False);
        end;
      except
        on E: Exception do
        begin
          DoLog(TrFmt('TaskManager.Core.DeleteLocalTaskDbError', '删除局域网任务数据库记录异常: %s', [E.Message]), 2);
          Exit(False);
        end;
      end;
      
      DoLog(TrFmt('TaskManager.Core.DeletedLocalTask', '删除局域网任务: %s', [Task.Name]), 0);
      
      // 触发 UI 事件
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
        
      FLocalTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskSource, TaskTarget: string;
  LocalDatabase: TSyncDatabase;
  DBPath: string;
  CancelEvent: TEvent;
  IsRealtimeMode: Boolean;
  WorkerThread: TThread;
  EffectiveLogInterval: Integer;
  BlockReason: Integer;  // 0=可启动并已登记 1=已在运行表 2=已有/回收中的实时引擎
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;

  BlockReason := 0;
  // 检查+登记必须原子：与编排线程的 IsTaskRunning 并发时，半更新状态会被读成
  // "已在运行"或漏登记（MASTER-006 §4.4）
  FRunningStateLock.Enter;
  try
    if FRunningTaskIDs.Contains(TaskID) then
      BlockReason := 1
    else if FRealtimeEngines.ContainsKey(TaskID) then
      BlockReason := 2
    else if IsRealtimeEngineDraining(TaskID) then
      BlockReason := 2
    else
      FRunningTaskIDs.Add(TaskID);
  finally
    FRunningStateLock.Leave;
  end;

  if BlockReason <> 0 then
  begin
    if BlockReason = 1 then
      DoLog(TrFmt('TaskManager.Core.TaskAlreadyRunning', '任务已在运行中: %s', [Task.Name]), 1)
    else
      DoLog(TrFmt('TaskManager.Core.RealtimeTaskAlreadyRunning', '实时同步任务已在运行中: %s', [Task.Name]), 1);
    Exit;
  end;

  // 创建取消令牌（运行登记已由上方锁内块完成）。登记与 FCancelTokens 写入
  // 必须在同一临界区内，避免 StopLocalTask/BeginShutdown 看到"已登记但无令牌"。
  CancelEvent := TEvent.Create(nil, True, False, '');
  FRunningStateLock.Enter;
  try
    FCancelTokens.AddOrSetValue(TaskID, CancelEvent);
  finally
    FRunningStateLock.Leave;
  end;

  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  SetLocalTaskResumeState(TaskID, True);
  DoLog(TrFmt('TaskManager.Core.StartedLocalTask', '启动局域网任务: %s', [Task.Name]), 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 复制任务参数用于线程
  TaskName := Task.Name;
  TaskSource := Task.SourcePath;
  TaskTarget := Task.TargetPath;
  DBPath := FSyncDatabase.DatabasePath;
  var TaskFileCategory := Task.LocalTaskData.FileCategory;
  var TaskIntID := StrToIntDef(Task.ID, 0);
  var TaskSyncDirection := Task.LocalTaskData.SyncDirection;
  var TaskSyncMode := Task.LocalTaskData.SyncMode;
  IsRealtimeMode := (TaskSyncMode = 1);
  if IsRealtimeMode then
    Task.FRuntimePhase := otrpPreparing
  else
    Task.FRuntimePhase := otrpNone;
  
  // 异步执行同步任务
  WorkerThread := TThread.CreateAnonymousThread(
    procedure
    var
      EngineTask: uSyncEngine.TSyncTask;
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
      KeepAlive: Boolean;
      FailureMessage: string;
    begin
      LocalDatabase := nil;
      EngineTask := nil;
      WasCancelled := False;
      KeepAlive := False;
      FailureMessage := '';
      try
        // 检查是否在开始前已取消
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
          Exit;
        end;
        
        // 创建独立的数据库连接
        LocalDatabase := TSyncDatabase.Create(DBPath);
        LocalDatabase.Connect;
        
        EngineTask := uSyncEngine.TSyncTask.CreateWithDatabase(LocalDatabase);
        try
          EngineTask.TaskID := TaskIntID;
          EngineTask.Name := TaskName;
          EngineTask.SourcePath := TaskSource;
          EngineTask.TargetPath := TaskTarget;
          // 设置同步模式：0=手动, 1=实时
          if IsRealtimeMode then
            EngineTask.Mode := uSyncDatabase.smRealtime
          else
            EngineTask.Mode := uSyncDatabase.smManual;
          // 设置同步方向：0=源→目标, 1=目标→源, 2=双向
          case TaskSyncDirection of
            0: EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
            1: EngineTask.SyncDirection := uSyncDatabase.sdTargetToSource;
            2: EngineTask.SyncDirection := uSyncDatabase.sdBidirectional;
          else
            EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
          end;
          EngineTask.Enabled := True;
          
          // 应用全局同步默认参数（来自设置）
          var Defaults := AppConfig.SyncTaskDefaults;
          EngineTask.UseParallelCopy := Defaults.UseParallelCopy;
          EngineTask.ParallelCopyThreads := Defaults.ParallelCopyThreads;
          EngineTask.UseHashComparison := Defaults.UseHashComparison;
          EffectiveLogInterval := Defaults.LogIntervalFiles;
          if (not FDispatchLogOnMainThread) and IsRealtimeMode and
             (EffectiveLogInterval > 0) and (EffectiveLogInterval < 500) then
            EffectiveLogInterval := 500;
          EngineTask.LogIntervalFiles := EffectiveLogInterval;
          EngineTask.RealtimeIntervalMs := Defaults.RealtimeIntervalMs;
          
          // 用户自定义排除规则 + 文件类型内置规则, 缺一不可
          // (否则 UI 配的 filter_rules 只落库不生效 — 缺陷C/D/E/WO-0274-D4 闭环)
          EngineTask.IgnoreRulesText := Task.LocalTaskData.FilterRules;
          var CategoryIgnore := GetFileCategoryIgnore(TaskFileCategory);
          if CategoryIgnore <> '' then
          begin
            if EngineTask.IgnoreRulesText <> '' then
              EngineTask.IgnoreRulesText := EngineTask.IgnoreRulesText + #10 + CategoryIgnore
            else
              EngineTask.IgnoreRulesText := CategoryIgnore;
          end;
          EngineTask.UseDefaultExcludes := Task.LocalTaskData.UseDefaultExcludes;

          // 设置取消令牌供引擎检查
          EngineTask.CancelEvent := CancelEvent;
          
          // 设置进度回调
          // MASTER-009 §1.1：三个 helper 字典与 FCancelTokens/FRealtimeDatabases 一并
          // 纳入 FRunningStateLock。它们由 Agent IPC 线程（Stop/Delete/Cancel）、
          // worker 线程（此处创建）与主线程队列过程（收尾摘除）并发读写，
          // TObjectDictionary 非线程安全。
          var ProgressHelper := TSyncProgressHelper.Create(Self, TaskID);
          var CompleteHelper := TSyncCompleteHelper.Create(Self, TaskID, TaskName);
          var LogHelper := TSyncLogHelper.Create(Self, TaskName);
          FRunningStateLock.Enter;
          try
            FProgressHelpers.AddOrSetValue(TaskID, ProgressHelper);
            FCompleteHelpers.AddOrSetValue(TaskID, CompleteHelper);
            FLogHelpers.AddOrSetValue(TaskID, LogHelper);
          finally
            FRunningStateLock.Leave;
          end;
          EngineTask.OnProgress := ProgressHelper.HandleProgress;
          EngineTask.OnComplete := CompleteHelper.HandleComplete;
          EngineTask.OnLog := LogHelper.HandleLog;

          // 实时模式：先启动 Watcher 立即捕获新变化，再后台节流补偿扫描
          // 手动模式：保持原有全速扫描行为
          if IsRealtimeMode then
          begin
            // 检查是否被取消
            if CancelEvent.WaitFor(0) = wrSignaled then
              WasCancelled := True;

            if not WasCancelled then
            begin
              // 实时模式：保持 EngineTask/LocalDatabase 存活，并启动文件监控
              KeepAlive := not FIsDestroying;
              if KeepAlive then
              begin
                EngineTask.Start;  // 先启动 Watcher，立即捕获新变化

                // Register engine/db on main thread (no Synchronize)
                // MASTER-009 §1.2：队列目标由 QueueThread（worker 自己）改为 nil（主线程）。
                // 语义说明（经 RTL 源码 System.Classes.pas:16331 核实）：CheckSynchronize
                // 只能在主线程调用，且执行全局 SyncList 中的全部记录、不按 FThread 过滤，
                // 因此两种写法在主线程有泵时都会执行。改为 nil 使 FThread 与
                // WakeMainThread/RemoveQueuedEvents 的意图一致，消除"排给自己"的误导。
                QueueToMainThread(
                  procedure
                  begin
                    if FIsDestroying then Exit;
                    if CancelEvent.WaitFor(0) = wrSignaled then
                      Exit;
                    var IsNew: Boolean;
                    var WatcherHealthText: string;
                    FRunningStateLock.Enter;
                    try
                      IsNew := not FRealtimeEngines.ContainsKey(TaskID);
                      FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                      FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                    finally
                      FRunningStateLock.Leave;
                    end;
                    WatcherHealthText := EngineTask.GetWatcherHealthText;
                    LocalTask := GetTaskByID(TaskID);
                    if Assigned(LocalTask) then
                    begin
                      LocalTask.FStatus := otsRunning;
                      LocalTask.FRuntimePhase := otrpWatchingAndScanning;
                      LocalTask.FWatcherHealthText := WatcherHealthText;
                      LocalTask.FLastSync := Now;
                      if Assigned(FOnTaskUpdated) then
                        FOnTaskUpdated(Self, LocalTask);
                    end;
                    if IsNew then
                      DoLog(TrFmt('TaskManager.Core.StartingRealtimeMonitor', '启动实时监控: %s', [TaskName]), 0);
                  end);

                // 后台节流补偿扫描（降低磁盘 IO / 峰值内存压力）。
                // 必须先延迟再竞争槽位：延迟期间不占槽，否则并发上限会被"空等"耗尽——
                // N 个任务时第 N 个要等 (N-1) 个 (延迟+整轮扫描) 才能开始扫描，
                // 表现为"启动后任务迟迟不同步"。
                if WaitForCancelableDelay(CancelEvent, FRealtimeStartupScanDelayMs) then
                begin
                  if WaitForRealtimeStartupScanSlot(CancelEvent) then
                  begin
                    try
                      EngineTask.ExecuteThrottled;
                    finally
                      ReleaseRealtimeStartupScanSlot;
                    end;
                  end
                  else
                  begin
                    WasCancelled := True;
                    KeepAlive := False;
                  end;
                end
                else
                begin
                  WasCancelled := True;
                  KeepAlive := False;
                end;

                if CancelEvent.WaitFor(0) = wrSignaled then
                begin
                  WasCancelled := True;
                  KeepAlive := False;
                end;
              end;
            end;
          end
          else
          begin
            // 手动模式：全速执行一次完整同步
            EngineTask.Execute;

            // 检查是否被取消
            if CancelEvent.WaitFor(0) = wrSignaled then
              WasCancelled := True;
          end;
          
          // 同步完成（禁止 Synchronize）
          // MASTER-009 §1.2：队列目标改为 nil（主线程）。语义见上方引擎注册处的说明——
          // 经 RTL 源码核实，原写法在主线程有泵时同样会执行；改为 nil 使 FThread 与
          // WakeMainThread/RemoveQueuedEvents 的意图一致。
          QueueToMainThread(
            procedure
            var
              Evt: TEvent;
              IsActiveRealtime: Boolean;
              FallbackRegistered: Boolean;
            begin
              // NOTE: 这里不要在 FIsDestroying 时直接 Exit；
              // 否则删除任务/退出应用时容易留下 CancelToken/RunningIDs，导致状态卡死。

              // NOTE: 由于主线程队列回调的执行顺序在复杂 UI 场景下可能被其它队列任务打断，
              // 这里不依赖“提前注册”的队列回调；在完成回调里做一次兜底注册，避免实时任务被误判为单次同步。
              // 五个运行态集合与 Stop/Delete/BeginShutdown 共用 FRunningStateLock；
              // 只在这里原子地改字典，DoLog/事件回调留到锁外，避免回调重入加锁。
              Evt := nil;
              FallbackRegistered := False;
              FRunningStateLock.Enter;
              try
                if (not WasCancelled) and ((not FRunningTaskIDs.Contains(TaskID)) or
                   (FCancelTokens.TryGetValue(TaskID, Evt) and (Evt.WaitFor(0) = wrSignaled))) then
                  WasCancelled := True;
                Evt := nil;
                if IsRealtimeMode and KeepAlive and (not WasCancelled) and (not FIsDestroying) then
                begin
                  if not FRealtimeEngines.ContainsKey(TaskID) then
                  begin
                    FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                    FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                    FallbackRegistered := True;
                  end;
                end;

                IsActiveRealtime := IsRealtimeMode and KeepAlive and
                  (not WasCancelled) and FRealtimeEngines.ContainsKey(TaskID);
              finally
                FRunningStateLock.Leave;
              end;
              if FallbackRegistered then
                DoLog(TrFmt('TaskManager.Core.StartingRealtimeMonitor', '启动实时监控: %s', [TaskName]), 0);

              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                if WasCancelled then
                begin
                  LocalTask.FStatus := otsPaused;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  if FIsDestroying and IsRealtimeMode then
                    SetLocalTaskResumeState(TaskID, True)
                  else
                    SetLocalTaskResumeState(TaskID, False);
                  DoLog(TrFmt('TaskManager.Core.CancelledLocalTask', '局域网任务已取消: %s', [TaskName]), 1);
                end
                else if IsActiveRealtime then
                begin
                  // 实时模式：保持运行状态（仅当仍处于实时运行）
                  LocalTask.FStatus := otsRunning;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  LocalTask.FLastSync := Now;
                  SetLocalTaskResumeState(TaskID, True);
                  DoLog(TrFmt('TaskManager.Core.StartedRealtimeSync', '实时同步已启动: %s', [TaskName]), 0);
                end
                else if IsRealtimeMode then
                begin
                  // 实时任务已被停止/删除（避免队列回调把状态改回 Running）
                  LocalTask.FStatus := otsPaused;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  if FIsDestroying then
                    SetLocalTaskResumeState(TaskID, True)
                  else
                    SetLocalTaskResumeState(TaskID, False);
                end
                else
                begin
                  // 手动模式：完成后清理
                  LocalTask.FStatus := otsComplete;
                  LocalTask.FProgress := 100;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  LocalTask.FLastSync := Now;
                  SetLocalTaskResumeState(TaskID, False);
                  DoLog(TrFmt('TaskManager.Core.CompletedLocalTask', '局域网任务完成: %s', [TaskName]), 0);
                  RecordTaskMRU(LocalTask);  // Record to MRU history
                end;

                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;

              // 非实时保活（或已取消/停止/删除）：清理运行标记与令牌。
              // 令牌要从字典摘出来，锁外 Free，避免持锁析构对象。
              if WasCancelled or (not IsActiveRealtime) then
              begin
                FRunningStateLock.Enter;
                try
                  if Assigned(FRealtimeEngines) and FRealtimeEngines.ContainsKey(TaskID) then
                    FRealtimeEngines.Remove(TaskID);

                  if Assigned(FRealtimeDatabases) and FRealtimeDatabases.ContainsKey(TaskID) then
                    FRealtimeDatabases.Remove(TaskID);

                  FRunningTaskIDs.Remove(TaskID);

                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                    FCancelTokens.Remove(TaskID);

                  // 清理 helper（字典拥有对象）
                  FProgressHelpers.Remove(TaskID);
                  FCompleteHelpers.Remove(TaskID);
                  FLogHelpers.Remove(TaskID);
                finally
                  FRunningStateLock.Leave;
                end;
                Evt.Free;
                if KeepAlive and Assigned(EngineTask) then
                begin
                  try EngineTask.StopRealtime; except end;
                  if EngineTask.WaitForDebounceExit(5000) then begin EngineTask.Free; FreeAndNil(LocalDatabase); end
                  else RetainDrainingRealtimeEngine(TaskID, TaskName, EngineTask, LocalDatabase);
                end;
              end;
              ReleaseLocalWorkerThread(TaskID, WorkerThread);
            end);
        except
          on E: Exception do
          begin
            FailureMessage := E.Message;
            // MASTER-009 §1.2：异常收尾的队列目标同样改为 nil（主线程）。
            // 这段做的是"任务置 otsError + 摘除引擎/DB/取消令牌/三个 helper"，
            // 是异常路径唯一的清理机会；语义说明见引擎注册处。
            QueueToMainThread(
              procedure
              var
                Evt: TEvent;
              begin
                // 同上：不要因为 FIsDestroying 直接 Exit，至少做清理

                Evt := nil;
                FRunningStateLock.Enter;
                try
                  if Assigned(FRealtimeEngines) and FRealtimeEngines.ContainsKey(TaskID) then
                    FRealtimeEngines.Remove(TaskID);

                  if Assigned(FRealtimeDatabases) and FRealtimeDatabases.ContainsKey(TaskID) then
                    FRealtimeDatabases.Remove(TaskID);

                  FRunningTaskIDs.Remove(TaskID);

                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                    FCancelTokens.Remove(TaskID);

                  FProgressHelpers.Remove(TaskID);
                  FCompleteHelpers.Remove(TaskID);
                  FLogHelpers.Remove(TaskID);
                finally
                  FRunningStateLock.Leave;
                end;
                Evt.Free;

                LocalTask := GetTaskByID(TaskID);
                if Assigned(LocalTask) then
                begin
                  LocalTask.FStatus := otsError;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  SetLocalTaskResumeState(TaskID, False);
                  DoLog(TrFmt('TaskManager.Core.FailedLocalTask', '局域网任务失败: %s - %s', [TaskName, FailureMessage]), 2);
                  if Assigned(FOnTaskUpdated) then
                    FOnTaskUpdated(Self, LocalTask);
                end;

                ReleaseLocalWorkerThread(TaskID, WorkerThread);
              end);
          end;
        end;
        // 如果不是实时模式或未保持存活，释放资源。
        // 防抖线程仍在引擎上运行时禁止释放（它会访问引擎字段与 FDatabase）；
        // 等不到退出就把引擎和 DB 一起交给回收集合，等线程退出后再释放，
        // 绝不 use-after-free，也不假装已经释放成功
        if (EngineTask <> nil) and (not KeepAlive) then
        begin
          if EngineTask.WaitForDebounceExit(5000) then
          begin
            EngineTask.Free;
            FreeAndNil(LocalDatabase);
          end
          else if RetainDrainingRealtimeEngine(TaskID, TaskName, EngineTask, LocalDatabase) then
            LocalDatabase := nil;  // 所有权已转移，finally 不得二次释放
        end;
      finally
        // 如果不是实时模式或未保持存活，释放数据库连接
        if not KeepAlive then
          FreeAndNil(LocalDatabase);
      end;    end);
  WorkerThread.FreeOnTerminate := False;
  FLocalWorkerThreads.AddOrSetValue(TaskID, WorkerThread);
  WorkerThread.Start;
end;

{ 停止本地任务。返回 True 表示引擎与数据库连接都已安全释放、任务可以立即删除；
  返回 False 表示防抖线程仍未退出，引擎已转入回收集合，调用方必须拒绝删除，
  否则旧线程会在已释放的引擎/数据库上继续跑（实测为 Agent 进程级 Runtime error 216）。 }
function TTaskManager.StopLocalTask(const TaskID: string): Boolean;
var
  Task: TOmniTask;
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
  WorkerThread: TThread;
  WorkerStillRunning: Boolean;
  EngineStopped: Boolean;
  // MASTER-009 §1.1：所有权转移延后到锁外执行，用这些标志跨锁边界传递意图
  RetainToDrain: Boolean;
  HasCancelToken: Boolean;
  HasRealtimeEngine: Boolean;
begin
  Result := True;
  RetainToDrain := False;
  HasCancelToken := False;
  HasRealtimeEngine := False;
  ReclaimDrainedRealtimeEngines;

  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;

  WorkerStillRunning := Assigned(FLocalWorkerThreads) and
    FLocalWorkerThreads.TryGetValue(TaskID, WorkerThread) and Assigned(WorkerThread);

  // 锁内只摘取局部引用与状态，不做 StopRealtime(5s join)、DoLog 回调或对象释放。
  FRunningStateLock.Enter;
  try
    HasRealtimeEngine := FRealtimeEngines.TryGetValue(TaskID, RealtimeEngine);
    if HasRealtimeEngine then
      FRealtimeEngines.Remove(TaskID);
    RealtimeDb := nil;
    FRealtimeDatabases.TryGetValue(TaskID, RealtimeDb);
    if HasRealtimeEngine then
      FRealtimeDatabases.Remove(TaskID);
  finally
    FRunningStateLock.Leave;
  end;

  if HasRealtimeEngine then
  begin
    // 先发取消信号，避免实时任务正在执行 Execute/ExecuteIncremental 时停不下来。
    // 令牌暂留在字典里：未 join 时由 RetainDrainingRealtimeEngine 连同引擎一起转移。
    CancelEvent := nil;
    FRunningStateLock.Enter;
    try
      FCancelTokens.TryGetValue(TaskID, CancelEvent);
    finally
      FRunningStateLock.Leave;
    end;
    if Assigned(CancelEvent) then
      CancelEvent.SetEvent;

    EngineStopped := False;
    try
      EngineStopped := RealtimeEngine.StopRealtime;
    except
    end;

    RetainToDrain := False;
    CancelEvent := nil;
    FRunningStateLock.Enter;
    try
      if EngineStopped and (not WorkerStillRunning) then
      begin
        if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
          FCancelTokens.Remove(TaskID);
        FProgressHelpers.Remove(TaskID);
        FCompleteHelpers.Remove(TaskID);
        FLogHelpers.Remove(TaskID);
        FRunningTaskIDs.Remove(TaskID);
      end
      else if not WorkerStillRunning then
      begin
        FRunningTaskIDs.Remove(TaskID);
        RetainToDrain := True;
      end
      else
      begin
        // 初始补偿扫描线程仍在跑：它自己的完成路径负责 join 或转回收集合
        FRunningTaskIDs.Remove(TaskID);
        Result := False;
      end;
    finally
      FRunningStateLock.Leave;
    end;

    if EngineStopped and (not WorkerStillRunning) then
    begin
      CancelEvent.Free;
      RealtimeDb.Free;
      RealtimeEngine.Free;
    end
    else if RetainToDrain then
    begin
      if RetainDrainingRealtimeEngine(TaskID, Task.Name, RealtimeEngine, RealtimeDb) then
        Result := False;
    end;

    SetLocalTaskResumeState(TaskID, False);
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TrFmt('TaskManager.Core.StoppedRealtimeSync', '停止实时同步: %s', [Task.Name]), 0);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
    Exit;
  end;

  // 发送取消信号（用于普通同步任务）
  // MASTER-009 §1.1：普通同步任务的取消令牌读取同样纳入锁
  FRunningStateLock.Enter;
  try
    HasCancelToken := FCancelTokens.TryGetValue(TaskID, CancelEvent);
  finally
    FRunningStateLock.Leave;
  end;
  if HasCancelToken then
  begin
    SetLocalTaskResumeState(TaskID, False);
    CancelEvent.SetEvent;
    // 立即更新状态为暂停，不等待线程响应
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TrFmt('TaskManager.Core.SendingCancelSignal', '发送取消信号: %s', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  else
  begin
    // 任务未在运行，直接更新状态
    SetLocalTaskResumeState(TaskID, False);
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TrFmt('TaskManager.Core.PausedLocalTask', '暂停局域网任务: %s', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsTaskRunning(const TaskID: string): Boolean;
begin
  // 锁内读：编排线程（WaitForLocalTasksReady / StartCloudTasksInOrder）与
  // IPC/worker 线程的登记/摘除并发访问这两个字典（MASTER-006 §4.4）。
  // 回收集合有自己的锁，放在锁外读，避免锁嵌套。
  FRunningStateLock.Enter;
  try
    Result := FRunningTaskIDs.Contains(TaskID) or FRealtimeEngines.ContainsKey(TaskID);
  finally
    FRunningStateLock.Leave;
  end;
  if not Result then
    Result := IsRealtimeEngineDraining(TaskID);  // 回收集合里的引擎仍有活着的防抖线程
end;

function TTaskManager.IsSyncthingInstalled: Boolean;
var
  LockAcquired: Boolean;
begin
  Result := False;
  try
    // 必须 TryEnter：本函数会被 Agent 快照线程在持有 TaskManagerAccess 时调用，
    // 而 warmup 线程正持 FSyncthingConnectLock 启动 Syncthing。阻塞式 Enter 会
    // 造成锁顺序反转死锁，快照线程永久卡住 -> UI 判定 Agent 离线 -> 反复重启。
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit;
    try
      Result := Assigned(FSyncthingProcess) and FSyncthingProcess.FindSyncthing;
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
  end;
end;

function TTaskManager.GetSyncthingPath: string;
var
  LockAcquired: Boolean;
begin
  Result := '';
  try
    // 同 IsSyncthingInstalled：Agent 快照线程路径上必须非阻塞，避免锁顺序反转
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit;
    try
      if Assigned(FSyncthingProcess) then
        Result := FSyncthingProcess.SyncthingPath;
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
  end;
end;

function TTaskManager.AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
var
  Existing: TOmniTask;
  Limit: Integer;
begin
  Result := nil;
  for Existing in FRemoteTasks do
  begin
    if SameText(Existing.RemoteTaskData.FolderID, Data.FolderID) then
    begin
      DoLog(TrFmt('TaskManager.Core.DuplicateRemoteTask', '已忽略重复的远端任务: %s', [Data.FolderLabel]), 1);
      Exit(Existing);
    end;
  end;

  Limit := DeepSyncUnlock.GetQuota('sync_lan_count');
  if (Limit >= 0) and (FRemoteTasks.Count >= Limit) then
  begin
    DoLog(Format('Syncthing task limit reached (%d): %s',
      [Limit, Data.FolderLabel]), 2);
    Exit;
  end;

  Result := TOmniTask.Create;
  Result.FID := Data.FolderID;
  Result.FTaskType := ottRemote;
  Result.FName := Data.FolderLabel;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := Tr('TaskManager.Core.RemoteTargetPath', 'Syncthing 多设备同步');
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FRemoteTaskData := Data;
  
  FRemoteTasks.Add(Result);
  DoLog(TrFmt('TaskManager.Core.CreatedRemoteTask', '创建远程任务: %s', [Data.FolderLabel]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
var
  Task: TOmniTask;
  UpdatedData: TRemoteTaskData;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;

  UpdatedData := Data;
  UpdatedData.FolderID := Task.ID;

  Task.FName := UpdatedData.FolderLabel;
  Task.FSourcePath := UpdatedData.LocalPath;
  Task.FEnabled := UpdatedData.Enabled;
  Task.FRemoteTaskData := UpdatedData;

  Result := True;
  DoLog(TrFmt('TaskManager.Core.UpdatedRemoteTask', '更新远程任务: %s', [UpdatedData.FolderLabel]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteRemoteTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
  FolderRemoved: Boolean;
  ExistingFolders: TObjectList<TSTFolder>;
  FolderExists: Boolean;
  Folder: TSTFolder;
  ConfigFile: string;
begin
  Result := False;
  for I := FRemoteTasks.Count - 1 downto 0 do
  begin
    if FRemoteTasks[I].ID = TaskID then
    begin
      Task := FRemoteTasks[I];
      FolderRemoved := False;
      try
        if Assigned(FSyncthingProcess) then
        begin
          FSyncthingProcess.FindSyncthing;
          if Assigned(FSyncthingAPI) then
          begin
            FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
            FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
          end;
        end;
        FolderRemoved := FSyncthingAPI.RemoveFolder(Task.RemoteTaskData.FolderID);
      except
        FolderRemoved := False;
      end;
      if not FolderRemoved then
      begin
        ExistingFolders := nil;
        FolderExists := False;
        try
          ExistingFolders := FSyncthingAPI.GetFolders;
          for Folder in ExistingFolders do
            if SameText(Folder.FolderID, Task.RemoteTaskData.FolderID) then
            begin
              FolderExists := True;
              Break;
            end;
        except
          FolderExists := True;
        end;
        FreeAndNil(ExistingFolders);

        if not FolderExists then
          FolderRemoved := True
        else
        begin
          ConfigFile := '';
          if Assigned(FSyncthingProcess) and (Trim(FSyncthingProcess.ConfigPath) <> '') then
            ConfigFile := TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml');
          if (ConfigFile = '') or not TFile.Exists(ConfigFile) then
            FolderRemoved := True;
        end;
      end;
      if not FolderRemoved then
      begin
        DoLog(TrFmt('TaskManager.Core.DeleteRemoteTaskFolderWarning', '删除远端任务时未能移除 Syncthing 文件夹: %s', [Task.Name]), 1);
        Exit(False);
      end;
      DoLog(TrFmt('TaskManager.Core.DeletedRemoteTask', '删除远程任务: %s', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FRemoteTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
  Folder: TSTFolder;
  ExistingFolder: TSTFolder;
  ExistingFolders: TObjectList<TSTFolder>;
  DeviceList: TArray<string>;
  RemoteDeviceCount: Integer;
  I: Integer;
  ErrorMsg: string;
  FolderUpdated: Boolean;
  UseConfigFallback: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;

  RemoteDeviceCount := Length(Task.RemoteTaskData.DeviceIDs);
  if RemoteDeviceCount = 0 then
  begin
    Task.FStatus := otsError;
    DoLog(Tr('TaskManager.Core.RemoteSyncMissingDevices', '启动远端任务失败：未选择远端设备'), 2);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
    Exit;
  end;

  // 更新状态为正在连接
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(Tr('TaskManager.Core.RemoteSyncConnecting', '正在连接 Syncthing...'), 0);
  // 占位符必须与参数数组一一对应：该串有 3 个占位符（%s / %s / %d），
  // 少传会抛 "No argument for format"，多传则静默丢弃。设备数复用上面已算好的
  // RemoteDeviceCount，不要在格式串里再调一次 Length。
  DoLog(TrFmt('TaskManager.Core.RemoteSyncPreparingFmt',
    '正在准备远端同步: %s | 本地文件夹: %s | 设备数: %d',
    [Task.Name, Task.RemoteTaskData.LocalPath, RemoteDeviceCount]), 0);
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 尝试通过 Syncthing API 启动文件夹同步
  try
    FolderUpdated := False;
    UseConfigFallback := False;

    SetLength(DeviceList, Length(Task.RemoteTaskData.DeviceIDs) + 1);
    DeviceList[0] := '';
    for I := 0 to High(Task.RemoteTaskData.DeviceIDs) do
      DeviceList[I + 1] := Task.RemoteTaskData.DeviceIDs[I];

    if EnsureSyncthingConnected then
    begin
      DoLog(Tr('TaskManager.Core.RemoteSyncConfiguring', 'Syncthing 已连接，正在配置文件夹...'), 0);
      DeviceList[0] := FSyncthingAPI.SystemStatus.MyID;
    end
    else if EnsureSyncthingProcessReady then
    begin
      UseConfigFallback := True;
      DoLog('Syncthing GUI/API unavailable, switching to config.xml fallback', 1);

      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;

      // 回退路径：从本机 device ID（config.xml 解析或 SystemStatus）取本机槽位，
      // 绝不能用 ExistingDevices[0] —— config.xml 中 device[0] 可能是远程设备
      // （实测本机配置里远程 KKM6RHY 排在第一位），会导致文件夹设备列表错位。
      DeviceList[0] := GetSyncthingLocalDeviceID;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := Tr('TaskManager.Core.RemoteSyncConnectionFailed', 'Syncthing 未连接');
      if GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI) <> '' then
        ErrorMsg := ErrorMsg + ': ' + GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      DoLog(ErrorMsg, 2);
      DoLog(Tr('TaskManager.Core.RemoteSyncNotConnectedHint', '提示: 请确保 Syncthing 已安装并正在运行'), 1);
      Exit;
    end;

    // GetFolders 返回的是 TSyncthingAPI 内部的 FFolders 列表，所有权归 API，不能释放。
    ExistingFolders := FSyncthingAPI.GetFolders;
    ExistingFolder := nil;
    for Folder in ExistingFolders do
    begin
      if SameText(Folder.FolderID, Task.RemoteTaskData.FolderID) then
      begin
        ExistingFolder := Folder;
        Break;
      end;
    end;

    if Assigned(ExistingFolder) then
    begin
      ExistingFolder.DisplayLabel := Task.RemoteTaskData.FolderLabel;
      ExistingFolder.Path := Task.RemoteTaskData.LocalPath;
      ExistingFolder.Devices := DeviceList;
      ExistingFolder.Paused := False;
      FolderUpdated := FSyncthingAPI.UpdateFolder(ExistingFolder);
      if FolderUpdated and (not UseConfigFallback) then
        FSyncthingAPI.ResumeFolder(Task.RemoteTaskData.FolderID);
    end
    else
    begin
      Folder := TSTFolder.Create;
      try
        Folder.FolderID := Task.RemoteTaskData.FolderID;
        Folder.DisplayLabel := Task.RemoteTaskData.FolderLabel;
        Folder.Path := Task.RemoteTaskData.LocalPath;
        Folder.Paused := False;
        Folder.Devices := DeviceList;
        FolderUpdated := FSyncthingAPI.AddFolder(Folder);
      finally
        Folder.Free;
      end;
    end;

    if FolderUpdated and UseConfigFallback then
      FolderUpdated := FSyncthingProcess.Start;

    if FolderUpdated then
    begin
      Task.FStatus := otsRunning;
      Task.FEnabled := True;
      DoLog(TrFmt('TaskManager.Core.RemoteSyncStarted', '启动远程任务成功: %s', [Task.Name]), 0);

      if not UseConfigFallback then
      begin
        DoLog(Tr('TaskManager.Core.RemoteSyncScanning', '正在扫描文件夹...'), 0);
        FSyncthingAPI.ScanFolder(Task.RemoteTaskData.FolderID);
      end;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := Tr('TaskManager.Core.RemoteSyncAddFolderFailed', '添加文件夹失败');
      if GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI) <> '' then
        ErrorMsg := ErrorMsg + ': ' + GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      DoLog(TrFmt('TaskManager.Core.RemoteSyncStartFailed', '启动远程任务失败: %s', [ErrorMsg]), 2);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsError;
      DoLog(TrFmt('TaskManager.Core.RemoteSyncStartException', '启动远程任务异常: %s', [E.Message]), 2);
      DoLog(Tr('TaskManager.Core.RemoteSyncRetryHint', '提示: Syncthing 服务可能未启动或网络不可用'), 1);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

procedure TTaskManager.StopRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
  PausedOk: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  // 通过 Syncthing API 暂停文件夹
  try
    if EnsureSyncthingConnected then
    begin
      FSyncthingAPI.GetFolders;
      PausedOk := FSyncthingAPI.PauseFolder(Task.RemoteTaskData.FolderID);
      if PausedOk then
      begin
        Task.FStatus := otsPaused;
        DoLog(TrFmt('TaskManager.Core.RemoteSyncPaused', '暂停远程任务: %s', [Task.Name]), 1);
      end
      else
      begin
        Task.FStatus := otsPaused;  // 即使 API 失败也标记为暂停
        DoLog(TrFmt('TaskManager.Core.RemoteSyncPausedApiError', '暂停远程任务 (API 响应异常): %s', [Task.Name]), 1);
      end;
    end
    else if EnsureSyncthingProcessReady then
    begin
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;

      FSyncthingAPI.GetFolders;
      PausedOk := FSyncthingAPI.PauseFolder(Task.RemoteTaskData.FolderID);
      if PausedOk then
        FSyncthingProcess.Start;

      Task.FStatus := otsPaused;
      if PausedOk then
        DoLog(TrFmt('TaskManager.Core.RemoteSyncPaused', '暂停远程任务: %s', [Task.Name]), 1)
      else
        DoLog(TrFmt('TaskManager.Core.RemoteSyncPausedApiError', '暂停远程任务 (API 响应异常): %s', [Task.Name]), 1);
    end
    else
    begin
      Task.FStatus := otsPaused;
      DoLog(Tr('TaskManager.Core.RemoteSyncPausedNotConnected', 'Syncthing 未连接，任务已标记为暂停'), 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsPaused;
      DoLog(TrFmt('TaskManager.Core.RemoteSyncPauseException', '暂停远程任务异常: %s', [E.Message]), 2);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

{ Cloud Tasks }

function TTaskManager.AddCloudTask(const Data: TCloudTaskData): TOmniTask;
begin
  Result := TOmniTask.Create;
  Result.FID := 'cloud_' + GenerateTaskID;
  Result.FTaskType := ottCloud;
  Result.FName := Data.TaskName;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := Data.RemoteBucketOrDrive + '/' + Data.RemotePath;
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FCloudTaskData := Data;

  FCloudTasks.Add(Result);
  SaveCloudTasks;  // 持久化
  DoLog(TrFmt('TaskManager.Core.CreatedCloudTask', '云同步任务已创建: %s', [Data.TaskName]), 0);

  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.PreserveStoredSecrets(const AStored,
  AIncoming: TCloudTaskData): TCloudTaskData;
begin
  Result := AIncoming;
  // 逐个字段判断：只补空值，用户真正重填的新凭据原样保留。
  if Result.AccessToken = '' then
    Result.AccessToken := AStored.AccessToken;
  if Result.RefreshToken = '' then
    Result.RefreshToken := AStored.RefreshToken;
  if Result.S3AccessKey = '' then
    Result.S3AccessKey := AStored.S3AccessKey;
  if Result.S3SecretKey = '' then
    Result.S3SecretKey := AStored.S3SecretKey;
  if Result.WebDAVPassword = '' then
    Result.WebDAVPassword := AStored.WebDAVPassword;
  if Result.GoogleDriveClientSecret = '' then
    Result.GoogleDriveClientSecret := AStored.GoogleDriveClientSecret;
  if Result.BaiduPanSecretKey = '' then
    Result.BaiduPanSecretKey := AStored.BaiduPanSecretKey;
  // 凭据标志位跟随合并结果，避免 UI 拿到"有密钥"的旧标志却对应空值。
  Result.HasAccessToken := (Result.AccessToken <> '') or AStored.HasAccessToken;
  Result.HasRefreshToken := (Result.RefreshToken <> '') or AStored.HasRefreshToken;
  Result.HasS3AccessKey := (Result.S3AccessKey <> '') or AStored.HasS3AccessKey;
  Result.HasS3SecretKey := (Result.S3SecretKey <> '') or AStored.HasS3SecretKey;
  Result.HasWebDAVPassword := (Result.WebDAVPassword <> '') or AStored.HasWebDAVPassword;
  Result.HasGoogleDriveClientSecret :=
    (Result.GoogleDriveClientSecret <> '') or AStored.HasGoogleDriveClientSecret;
  Result.HasBaiduPanSecretKey :=
    (Result.BaiduPanSecretKey <> '') or AStored.HasBaiduPanSecretKey;
end;

function TTaskManager.UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
var
  Task: TOmniTask;
  MergedData: TCloudTaskData;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  // WO-002 R2 返工：编辑态的 payload 不带明文凭据，空串必须理解为"保持原值"。
  // 合并放在持久化层而不是只放在 IPC handler，是为了让"编辑不擦密钥"成为
  // TaskManager 自身的不变量——任何调用方传脱敏数据都擦不掉已存密钥。
  MergedData := PreserveStoredSecrets(Task.CloudTaskData, Data);

  Task.FName := MergedData.TaskName;
  Task.FSourcePath := MergedData.LocalPath;
  Task.FTargetPath := MergedData.RemoteBucketOrDrive + '/' + MergedData.RemotePath;
  Task.FEnabled := MergedData.Enabled;
  Task.FCloudTaskData := MergedData;

  Result := True;
  SaveCloudTasks;  // 持久化
  DoLog(TrFmt('TaskManager.Core.UpdatedCloudTask', '云同步任务已更新: %s', [MergedData.TaskName]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteCloudTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
begin
  Result := False;
  for I := FCloudTasks.Count - 1 downto 0 do
  begin
    if FCloudTasks[I].ID = TaskID then
    begin
      Task := FCloudTasks[I];
      try
        FSyncDatabase.DeleteCloudTask(TaskID);
      except
        on E: Exception do
          DoLog(TrFmt('TaskManager.Core.SaveCloudTasksFailed', '保存云同步任务失败: %s', [E.Message]), 2);
      end;
      // WO-002 R2 返工：任务没了，它名下的密钥必须一起清掉，否则
      // DeepSync.AgentConfig.db 会永久留下无法再被任何任务引用的密钥行。
      DeleteCloudTaskSecrets(TaskID);
      DoLog(TrFmt('TaskManager.Core.DeletedCloudTask', '云同步任务已删除: %s', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FCloudTasks.Delete(I);
      SaveCloudTasks;  // 持久化
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.DeleteCloudTaskSecrets(const ATaskID: string);
const
  // 与 BuildCloudTaskItem 写引用名时使用的字段一一对应。
  SECRET_FIELDS: array[0..5] of string = (
    'accessToken', 'refreshToken', 's3SecretKey',
    'googleDriveClientSecret', 'baiduPanSecretKey', 'webdavPassword');
var
  Field: string;
  SecretName: string;
  UB: TDeepBaseManager;
begin
  if Trim(ATaskID) = '' then
    Exit;
  UB := DeepBase.Manager.DeepBase;
  if (UB = nil) or (not UB.IsInitialized) or (UB.Security = nil) then
    Exit;   // 没有安全存储就没有本任务名下的密钥，无需清理
  for Field in SECRET_FIELDS do
  begin
    SecretName := BuildCloudSecretName(ATaskID, Field);
    try
      UB.Security.DeleteSecret(SecretName);
    except
      on E: Exception do
        DoLog(Format('Failed to delete cloud secret %s: %s',
          [SecretName, E.Message]), 1);
    end;
  end;
end;

procedure TTaskManager.StartCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskLocal, TaskRemotePath, TaskDriveId: string;
  TaskS3AccessKey, TaskS3SecretKey, TaskS3Endpoint, TaskS3Region: string;
  TaskWebDAVUrl, TaskWebDAVUsername, TaskWebDAVPassword: string;
  TaskDirection: TCloudTaskDirection;
  TaskStorageType: TCloudStorageType;
  TaskConflictStrategy: TCloudConflictStrategy;
  CancelEvent: TEvent;
  FailureMessage: string;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;
  if (Task.CloudTaskData.StorageType = cstS3) and
     not DeepSyncUnlock.HasFeature(dfS3Sync) then
  begin
    Task.FStatus := otsError;
    DoLog('Cloud task requires a Professional or Enterprise license: ' + Task.Name, 2);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
    Exit;
  end;

  // 检查+登记原子化：与编排线程的 IsTaskRunning 并发（MASTER-006 §4.4）
  FRunningStateLock.Enter;
  try
    if FRunningTaskIDs.Contains(TaskID) then
    begin
      DoLog(TrFmt('TaskManager.Core.TaskAlreadyRunning', '任务已在运行中: %s', [Task.Name]), 1);
      Exit;
    end;
    FRunningTaskIDs.Add(TaskID);
  finally
    FRunningStateLock.Leave;
  end;

  CancelEvent := TEvent.Create(nil, True, False, '');
  FRunningStateLock.Enter;
  try
    FCancelTokens.AddOrSetValue(TaskID, CancelEvent);
  finally
    FRunningStateLock.Leave;
  end;

  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(TrFmt('TaskManager.Core.StartedCloudTask', '云同步任务已启动: %s', [Task.Name]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);

  // Copy task params
  TaskName := Task.Name;
  TaskLocal := Task.CloudTaskData.LocalPath;
  TaskRemotePath := Task.CloudTaskData.RemotePath;
  TaskDriveId := Task.CloudTaskData.RemoteBucketOrDrive;  // S3: Bucket
  TaskDirection := Task.CloudTaskData.Direction;
  TaskStorageType := Task.CloudTaskData.StorageType;
  TaskS3AccessKey := Task.CloudTaskData.S3AccessKey;
  TaskS3SecretKey := Task.CloudTaskData.S3SecretKey;
  TaskS3Endpoint := Task.CloudTaskData.S3Endpoint;
  TaskS3Region := Task.CloudTaskData.S3Region;
  TaskWebDAVUrl := Task.CloudTaskData.WebDAVUrl;
  TaskWebDAVUsername := Task.CloudTaskData.WebDAVUsername;
  TaskWebDAVPassword := Task.CloudTaskData.WebDAVPassword;
  TaskConflictStrategy := Task.CloudTaskData.ConflictStrategy;

  TThread.CreateAnonymousThread(
    procedure
    var
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
    begin
      WasCancelled := False;
      // 运行登记与取消令牌统一在完成/异常队列里注销；提前取消不再 Exit，
      // 保证 FRunningTaskIDs 与 TEvent 不会残留。
      try
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
        end
        else if (TaskStorageType = cstS3) and
                not DeepSyncUnlock.HasFeature(dfS3Sync) then
        begin
          // 授权在排队到 worker 之间可能被吊销（离线 lic 过期/换机）：执行边界再判一次。
          FailureMessage := 'S3 sync requires a Professional or Enterprise license';
        end
        else if (TaskStorageType = cstS3) or (TaskStorageType = cstWebDAV) then
        begin
          // S3 兼容存储与 WebDAV 共用同一套同步提供者，只是底层客户端不同
          var CloudClient: ICloudStorage := nil;
          var CloudProvider: TS3SyncProvider := nil;
          try
            if TaskStorageType = cstS3 then
            begin
              var S3Cfg: TS3Config := TS3Config.Create;
              S3Cfg.AccessKeyId := TaskS3AccessKey;
              S3Cfg.SecretAccessKey := TaskS3SecretKey;
              S3Cfg.Endpoint := TaskS3Endpoint;
              S3Cfg.Region := TaskS3Region;
              if TaskS3Region = '' then S3Cfg.Region := 'us-east-1';
              CloudClient := TS3Client.Create(S3Cfg, True);
            end
            else
              CloudClient := TCloudStorageFactory.CreateWebDAV(TaskWebDAVUrl,
                TaskWebDAVUsername, TaskWebDAVPassword);
            CloudProvider := TS3SyncProvider.Create(CloudClient, TaskDriveId);

            // 配置同步方向
            var SyncCfg := TS3SyncConfig.Default;
            case TaskDirection of
              ctdUpload: SyncCfg.Direction := ssdLocalToRemote;
              ctdDownload: SyncCfg.Direction := ssdRemoteToLocal;
              ctdTwoWay: SyncCfg.Direction := ssdBidirectional;
            end;

            // 配置冲突策略
            case TaskConflictStrategy of
              ccsLocalPriority: SyncCfg.ConflictStrategy := scsLocalWins;
              ccsRemotePriority: SyncCfg.ConflictStrategy := scsRemoteWins;
              ccsNewerWins: SyncCfg.ConflictStrategy := scsNewerWins;
              ccsSkip: SyncCfg.ConflictStrategy := scsSkip;
              ccsManual: SyncCfg.ConflictStrategy := scsManual;
            end;
            CloudProvider.Config := SyncCfg;

            // 设置进度回调
            CloudProvider.OnProgress := procedure(
              const ACurrentItem: string;
              AItemIndex, ATotalItems: Integer;
              ABytesTransferred, ATotalBytes: Int64;
              var ACancel: Boolean)
            var
              LProgressItem: string;
              LItemIndex, LTotalItems: Integer;
            begin
              // 检查取消信号
              if CancelEvent.WaitFor(0) = wrSignaled then
              begin
                ACancel := True;
                WasCancelled := True;
                Exit;
              end;

              // 捕获变量用于主线程队列回调
              LProgressItem := ACurrentItem;
              LItemIndex := AItemIndex;
              LTotalItems := ATotalItems;

              QueueToMainThread(
                procedure
                var LT: TOmniTask;
                begin
                  if FIsDestroying then Exit;
                  LT := GetTaskByID(TaskID);
                  if Assigned(LT) then
                  begin
                    if LTotalItems > 0 then
                      LT.FProgress := (LItemIndex / LTotalItems) * 100;
                    if Assigned(FOnTaskProgress) then
                      FOnTaskProgress(Self, LT, LT.FProgress, LProgressItem);
                  end;
                end);
            end;

            // 设置冲突解决回调（仅当策略为手动时有效）
            if TaskConflictStrategy = ccsManual then
            begin
              CloudProvider.OnConflict := function(
                const AConflict: TS3ConflictInfo;
                var AApplyToAll: Boolean): TS3ConflictResolution
              var
                ConflictInfo: TConflictInfo;
                Resolution: TConflictResolution;
                UserApplyToAll: Boolean;
                Decided: Boolean;
              begin
                Result := scrSkip;
                UserApplyToAll := False;

                // 构建冲突信息（不弹窗；Headless Agent 不得被模态框阻塞）
                ConflictInfo.SourcePath := AConflict.LocalPath;
                ConflictInfo.TargetPath := AConflict.RemoteKey;
                ConflictInfo.SourceSize := AConflict.LocalSize;
                ConflictInfo.TargetSize := AConflict.RemoteSize;
                ConflictInfo.SourceTime := AConflict.LocalModified;
                ConflictInfo.TargetTime := AConflict.RemoteModified;

                // UI / IPC subscribers decide asynchronously. With no
                // subscriber the conflict is queued and this item is skipped.
                Decided := HandleCloudConflict(TaskID, ConflictInfo,
                  Resolution, UserApplyToAll);

                if Decided then
                begin
                  AApplyToAll := UserApplyToAll;
                  case Resolution of
                    crKeepSource: Result := scrUseLocal;
                    crKeepTarget: Result := scrUseRemote;
                    crKeepBoth: Result := scrKeepBoth;
                    crSkip: Result := scrSkip;
                  end;
                end;
              end;
            end;

            // 执行同步
            DoLogSync('Cloud: starting sync with provider...', 0);
            var SyncResult := CloudProvider.Sync(TaskLocal, TaskRemotePath);

            // 报告结果
            DoLogSync(Format('Cloud: sync completed - uploaded: %d, downloaded: %d, skipped: %d, failed: %d',
              [SyncResult.UploadedCount, SyncResult.DownloadedCount,
               SyncResult.SkippedCount, SyncResult.FailedCount]), 0);

            if not SyncResult.Success then
            begin
              FailureMessage := SyncResult.ErrorMessage;
              if FailureMessage = '' then
                FailureMessage := Format('Sync failed for %d item(s)', [SyncResult.FailedCount]);
              DoLogSync('Cloud: ' + FailureMessage, 2);
            end;

          finally
            FreeAndNil(CloudProvider);
            CloudClient := nil;
          end;
        end
        else
          DoLogSync('Cloud: unsupported storage type', 2);

        QueueToMainThread(
          procedure
          var
            LocalTask: TOmniTask;
            Evt: TEvent;
          begin
            if FIsDestroying then Exit;

            Evt := nil;
            FRunningStateLock.Enter;
            try
              FRunningTaskIDs.Remove(TaskID);
              Evt := nil;
              if FCancelTokens.TryGetValue(TaskID, Evt) then
                FCancelTokens.Remove(TaskID);
            finally
              FRunningStateLock.Leave;
            end;
            Evt.Free;

            LocalTask := GetTaskByID(TaskID);
            if Assigned(LocalTask) then
            begin
              if WasCancelled then
              begin
                LocalTask.FStatus := otsPaused;
                DoLog(TrFmt('TaskManager.Core.CancelledCloudTask', '云同步任务已取消: %s', [TaskName]), 1);
              end
              else if FailureMessage <> '' then
              begin
                LocalTask.FStatus := otsError;
                DoLog(TrFmt('TaskManager.Core.FailedCloudTask', '云同步任务失败: %s - %s', [TaskName, FailureMessage]), 2);
              end
              else
              begin
                LocalTask.FStatus := otsComplete;
                LocalTask.FProgress := 100;
                LocalTask.FLastSync := Now;
                DoLog(TrFmt('TaskManager.Core.CompletedCloudTask', '云同步任务已完成: %s', [TaskName]), 0);
                RecordTaskMRU(LocalTask);
              end;

              if Assigned(FOnTaskUpdated) then
                FOnTaskUpdated(Self, LocalTask);
            end;
          end);
      except
        on E: Exception do
        begin
          FailureMessage := E.Message;
          QueueToMainThread(
            procedure
            var
              LocalTask: TOmniTask;
              Evt: TEvent;
            begin
              if FIsDestroying then Exit;

              Evt := nil;
              FRunningStateLock.Enter;
              try
                FRunningTaskIDs.Remove(TaskID);
                Evt := nil;
                if FCancelTokens.TryGetValue(TaskID, Evt) then
                  FCancelTokens.Remove(TaskID);
              finally
                FRunningStateLock.Leave;
              end;
              Evt.Free;

              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                LocalTask.FStatus := otsError;
                DoLog(TrFmt('TaskManager.Core.FailedCloudTask', '云同步任务失败: %s - %s', [TaskName, FailureMessage]), 2);
                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;
            end);
        end;
      end;
    end).Start;
end;

procedure TTaskManager.StopCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  CancelEvent := nil;
  FRunningStateLock.Enter;
  try
    FCancelTokens.TryGetValue(TaskID, CancelEvent);
  finally
    FRunningStateLock.Leave;
  end;
  if Assigned(CancelEvent) then
  begin
    CancelEvent.SetEvent;
    // 立即更新状态为暂停，不等待线程响应
    Task.FStatus := otsPaused;
    DoLog(TrFmt('TaskManager.Core.SendingCancelSignalCloud', '正在发送云任务取消信号: %s', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  else
  begin
    Task.FStatus := otsPaused;
    DoLog(TrFmt('TaskManager.Core.PausedCloudTask', '云同步任务已暂停: %s', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.GetSyncthingDevices: TArray<TSTDevice>;
var
  Devices: TObjectList<TSTDevice>;
  I: Integer;
begin
  SetLength(Result, 0);
  
  // 尝试连接并获取设备列表
  try
    if not EnsureSyncthingApiReady then
      Exit;
    
    // 连接并获取设备
    if FSyncthingAPI.Connect then
    begin
      Devices := FSyncthingAPI.GetDevices;
      SetLength(Result, Devices.Count);
      for I := 0 to Devices.Count - 1 do
      begin
        Result[I].DeviceID := Devices[I].DeviceID;
        Result[I].Name := Devices[I].Name;
        Result[I].Connected := Devices[I].Connected;
        Result[I].Addresses := Devices[I].Addresses;
      end;
    end;
  except
    on E: Exception do
    begin
      DoLog(TrFmt('TaskManager.Core.SyncthingDeviceGetFailed', 'Syncthing 设备获取失败: %s', [E.Message]), 2);
      SetLength(Result, 0);
    end;
  end;
end;

function TTaskManager.AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
var
  Devices: TObjectList<TSTDevice>;
  Limit: Integer;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Devices := FSyncthingAPI.GetDevices;
      Limit := DeepSyncUnlock.GetQuota('remote_devices');
      if (Limit >= 0) and Assigned(Devices) and (Devices.Count >= Limit) then
      begin
        DoLog(Format('Syncthing device limit reached (%d): %s',
          [Limit, ADevice.Name]), 2);
        Exit;
      end;
      Result := FSyncthingAPI.AddDevice(ADevice);
      if Result then
        DoLog(TrFmt('TaskManager.Core.AddDeviceSuccess', '添加设备成功: %s', [ADevice.Name]), 0)
      else
        DoLog(TrFmt('TaskManager.Core.AddDeviceFailed', '添加设备失败: %s', [ADevice.Name]), 2);
    end
    else
      DoLog(Tr('TaskManager.Core.AddDeviceNotConnected', 'Syncthing 未连接，无法添加设备'), 2);
  except
    on E: Exception do
    begin
      DoLog(TrFmt('TaskManager.Core.AddDeviceException', '添加设备异常: %s', [E.Message]), 2);
      Result := False;
    end;
  end;
end;

function TTaskManager.RemoveSyncthingDevice(const ADeviceID: string): Boolean;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Result := FSyncthingAPI.RemoveDevice(ADeviceID);
      if Result then
        DoLog(TrFmt('TaskManager.Core.RemoveDeviceSuccess', '移除设备成功: %s...', [Copy(ADeviceID, 1, 7)]), 0)
      else
        DoLog(Tr('TaskManager.Core.RemoveDeviceFailed', '移除设备失败'), 2);
    end
    else
      DoLog(Tr('TaskManager.Core.RemoveDeviceNotConnected', 'Syncthing 未连接，无法移除设备'), 2);
  except
    on E: Exception do
    begin
      DoLog(TrFmt('TaskManager.Core.RemoveDeviceException', '移除设备异常: %s', [E.Message]), 2);
      Result := False;
    end;
  end;
 end;

function TTaskManager.GetSyncthingDeviceList: TObjectList<TSTDevice>;
begin
  Result := nil;
  try
    // UI polling should only read the current cache; startup warmup owns the
    // actual connection flow to avoid concurrent connect races.
    if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
      Result := FSyncthingAPI.Devices;
  except
    on E: Exception do
      LogSyncthingDeviceListErrorThrottled(E.Message);
  end;
end;

function TTaskManager.LoadSyncthingDevicesFromConfig: TObjectList<TSTDevice>;
var
  Doc: IXMLDocument;
  Root, DeviceNode, AddrNode: IXMLNode;
  I, J: Integer;
  Device: TSTDevice;
  Addresses: TArray<string>;
  ConfigFile: string;
  function SafeNodeAttr(const ANode: IXMLNode; const AAttrName, ADefault: string): string;
  begin
    Result := ADefault;
    if not Assigned(ANode) then
      Exit;
    try
      if ANode.HasAttribute(AAttrName) then
        Result := VarToStrDef(ANode.Attributes[AAttrName], ADefault);
    except
      Result := ADefault;
    end;
  end;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  try
    if not Assigned(FSyncthingAPI) then
      Exit;

    ConfigFile := FSyncthingAPI.ConfigPath;
    if ConfigFile = '' then
      Exit;
    if not SameText(ExtractFileName(ConfigFile), 'config.xml') then
      ConfigFile := TPath.Combine(ConfigFile, 'config.xml');
    if not TFile.Exists(ConfigFile) then
      Exit;

    Doc := TXMLDocument.Create(nil);
    Doc.Active := True;
    Doc.LoadFromFile(ConfigFile);
    Root := Doc.DocumentElement;
    if not Assigned(Root) then
      Exit;

    for I := 0 to Root.ChildNodes.Count - 1 do
    begin
      DeviceNode := Root.ChildNodes[I];
      if not Assigned(DeviceNode) then
        Continue;
      if not SameText(DeviceNode.NodeName, 'device') then
        Continue;
      if SafeNodeAttr(DeviceNode, 'id', '') = '' then
        Continue;

      Device := TSTDevice.Create;
      Device.DeviceID := SafeNodeAttr(DeviceNode, 'id', '');
      Device.Name := SafeNodeAttr(DeviceNode, 'name', '');
      Device.Paused := SameText(SafeNodeAttr(DeviceNode, 'paused', 'false'), 'true');

      SetLength(Addresses, 0);
      for J := 0 to DeviceNode.ChildNodes.Count - 1 do
      begin
        AddrNode := DeviceNode.ChildNodes[J];
        if not Assigned(AddrNode) then
          Continue;
        if SameText(AddrNode.NodeName, 'address') then
        begin
          SetLength(Addresses, Length(Addresses) + 1);
          try
            Addresses[High(Addresses)] := AddrNode.Text;
          except
            Addresses[High(Addresses)] := '';
          end;
        end;
      end;
      Device.Addresses := Addresses;
      Result.Add(Device);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TTaskManager.GetConfigSyncthingLocalDeviceID: string;
var
  Devices: TObjectList<TSTDevice>;
  I: Integer;
begin
  Result := '';
  Devices := nil;
  try
    Devices := LoadSyncthingDevicesFromConfig;
    if Assigned(Devices) and (Devices.Count > 0) then
    begin
      // 本机 device 在 config.xml 中通常有 name 属性（如 Fy3700），
      // 远程配对设备往往无 name 或 name 为本机自定义。
      // 绝不能直接取 Devices[0] —— 实测远程设备可能排在第一位，会把远程 ID 写进本机槽位。
      for I := 0 to Devices.Count - 1 do
      begin
        if Trim(Devices[I].Name) <> '' then
        begin
          Result := Trim(Devices[I].DeviceID);
          Break;
        end;
      end;
      // 全部无 name 时回退到第一个 device（单机/无配对配置下即本机）
      if Result = '' then
        Result := Trim(Devices[0].DeviceID);
    end;
  finally
    Devices.Free;
  end;
end;

function TTaskManager.GetSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
var
  SourceDevices: TObjectList<TSTDevice>;
  SourceDevice: TSTDevice;
  CopyDevice: TSTDevice;
  LockAcquired: Boolean;
  ConfigDevices: TObjectList<TSTDevice>;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  ConfigDevices := nil;
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit;
    try
      SourceDevices := nil;
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
      begin
        // 远端节点通常在本机 Connect 之后才完成握手，缓存的 FDevices 只在 Connect 时
        // 加载过一次，直接读缓存会让 UI 永远显示“未连接”。快照需要实时连接态：
        // 向 REST 重新取设备列表（含 /rest/system/connections），失败退回配置文件来源。
        try
          SourceDevices := FSyncthingAPI.GetDevices;
        except
          SourceDevices := nil;
        end;
      end;
      if SourceDevices = nil then
      begin
        ConfigDevices := LoadSyncthingDevicesFromConfig;
        SourceDevices := ConfigDevices;
      end;

      if not Assigned(SourceDevices) then
        Exit;

      for SourceDevice in SourceDevices do
      begin
        if not Assigned(SourceDevice) then
          Continue;

        CopyDevice := TSTDevice.Create;
        CopyDevice.DeviceID := SourceDevice.DeviceID;
        CopyDevice.Name := SourceDevice.Name;
        CopyDevice.Addresses := Copy(SourceDevice.Addresses);
        CopyDevice.Connected := SourceDevice.Connected;
        CopyDevice.Paused := SourceDevice.Paused;
        CopyDevice.LastSeen := SourceDevice.LastSeen;
        CopyDevice.ConnectionState := SourceDevice.ConnectionState;
        Result.Add(CopyDevice);
      end;
    finally
      ConfigDevices.Free;
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
    begin
      Result.Clear;
      LogSyncthingDeviceListErrorThrottled(E.Message);
    end;
  end;
end;

function TTaskManager.GetSyncthingLocalDeviceID: string;
var
  LockAcquired: Boolean;
begin
  Result := '';
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit('');
    try
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
        Result := Trim(FSyncthingAPI.SystemStatus.MyID);
      if Result = '' then
        Result := GetConfigSyncthingLocalDeviceID;
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      LogSyncthingDeviceListErrorThrottled(E.Message);
  end;
end;

function TTaskManager.IsSyncthingProcessRunning: Boolean;
begin
  Result := False;
  if FIsDestroying then
    Exit;
  try
    Result := Assigned(FSyncthingProcess) and FSyncthingProcess.IsRunning;
  except
    Result := False;
  end;
end;

procedure TTaskManager.ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string);
begin
  if ASyncthingPath <> '' then
    FSyncthingProcess.SyncthingPath := ResolveOptionalPathFromRoot(ASyncthingPath);

  if Assigned(FSyncthingProcess) and
     ((ASyncthingPath <> '') or ((AConfigPath = '') and (ABaseURL = ''))) then
    FSyncthingProcess.FindSyncthing;

  if AConfigPath <> '' then
    FSyncthingProcess.ConfigPath := ResolveOptionalPathFromRoot(AConfigPath);

  if ABaseURL <> '' then
    FSyncthingProcess.GUIAddress := ABaseURL;

  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
end;

function TTaskManager.GetLocalTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FLocalTasks.Count);
  for I := 0 to FLocalTasks.Count - 1 do
    Result[I] := FLocalTasks[I];
end;

function TTaskManager.GetRemoteTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  RefreshRemoteTasksFromSyncthing;
  SetLength(Result, FRemoteTasks.Count);
  for I := 0 to FRemoteTasks.Count - 1 do
    Result[I] := FRemoteTasks[I];
end;

function TTaskManager.GetRemoteTasksSnapshot: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FRemoteTasks.Count);
  for I := 0 to FRemoteTasks.Count - 1 do
    Result[I] := FRemoteTasks[I];
end;

function TTaskManager.GetCloudTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FCloudTasks.Count);
  for I := 0 to FCloudTasks.Count - 1 do
    Result[I] := FCloudTasks[I];
end;

function TTaskManager.GetAllTasks: TArray<TOmniTask>;
var
  LocalArr, RemoteArr, CloudArr: TArray<TOmniTask>;
  I, Offset: Integer;
begin
  LocalArr := GetLocalTasks;
  RemoteArr := GetRemoteTasks;
  CloudArr := GetCloudTasks;
  SetLength(Result, Length(LocalArr) + Length(RemoteArr) + Length(CloudArr));
  Offset := 0;
  for I := 0 to High(LocalArr) do
    Result[Offset + I] := LocalArr[I];
  Inc(Offset, Length(LocalArr));
  for I := 0 to High(RemoteArr) do
    Result[Offset + I] := RemoteArr[I];
  Inc(Offset, Length(RemoteArr));
  for I := 0 to High(CloudArr) do
    Result[Offset + I] := CloudArr[I];
end;

function TTaskManager.GetTaskByID(const TaskID: string): TOmniTask;
var
  Task: TOmniTask;
begin
  Result := nil;
  for Task in FLocalTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FRemoteTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FCloudTasks do
    if Task.ID = TaskID then Exit(Task);
end;

function TTaskManager.GetRunningCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsRunning then Inc(Result);
end;

function TTaskManager.GetPausedCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsPaused then Inc(Result);
end;

function TTaskManager.GetTotalTaskCount: Integer;
begin
  Result := FLocalTasks.Count + FRemoteTasks.Count + FCloudTasks.Count;
end;

function TTaskManager.GetSyncthingStatusDetail: string;
var
  LockAcquired: Boolean;
begin
  Result := '';
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit('');
    try
      Result := Trim(GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI));
      if Result <> '' then
        Exit;

      if not Assigned(FSyncthingProcess) then
        Exit('');

      if not FSyncthingProcess.FindSyncthing then
        Exit(Trim(FSyncthingProcess.LastError));

      if Assigned(FSyncthingAPI) and not FSyncthingAPI.Connected and
         Assigned(FSyncthingProcess) and FSyncthingProcess.IsRunning and
         (Trim(FSyncthingAPI.LastError) <> '') then
        Exit(Trim(FSyncthingAPI.LastError));
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      Result := E.Message;
  end;
end;

end.

