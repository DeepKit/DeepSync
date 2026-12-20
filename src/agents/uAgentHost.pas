unit uAgentHost;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.IOUtils,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.ManagedWorker,
  uOmniIPC,
  uNamedPipeJsonTransport,
  uAgentSnapshotStore,
  uTaskManager,
  uSyncthingModels,
  uStoragePaths,
  uTaskContracts,
  uCloudStorageInterface;

const
  // 暖机 worker 在关闭时的等待上界：超过就 Evacuate，绝不无界等待一次不可中断的
  // Syncthing HTTP 探测。测试用 0 强制走超时分支（见 Test_AgentHost_...）。
  R3_WARMUP_SHUTDOWN_WAIT_MS = 5000;
  // 等暖机 worker 报告"已进入工作体"的上界。worker 的第一条语句就是上报，
  // 正常在微秒级；给 500ms 是为了容忍极端调度延迟。
  R3_WORKER_START_ACK_MS = 500;

type
  TAgentEventItem = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: TDateTime;
    Level: Integer;
  end;

  /// <summary>
  /// WO-002 R3 返工：暖机 worker 在宿主析构后仍可能存活（Syncthing HTTP 探测不可中断），
  /// 因此它触碰的每一个共享对象都必须由引用计数接口持有，闭包严禁捕获 TAgentHost。
  /// 宿主析构时只释放自己的接口引用；worker 结束后引用归零，共享状态才真正销毁。
  /// </summary>
  IAgentHostSharedState = interface
    ['{6F2A5C71-3D84-4E19-9B6A-7C1E8D40B5A2}']
    function GetTaskManager: TTaskManager;
    function GetWakeEvent: TEvent;
    function TryBeginWarmup: Boolean;
    procedure EndWarmup;
    /// <summary>worker 进入工作体的第一件事：向宿主确认"我已在执行"。</summary>
    procedure NoteWorkerStarted;
    /// <summary>
    /// 等 worker 确认已进入工作体。必要性：RTL 的 ThreadProc 在 Terminated 已置位时
    /// 会整段跳过 Execute，而 TManagedWorker 的 Finished 只在 Execute 内发布；若取消
    /// 信号赶在首次调度之前到达，该 worker 会永久滞留在隔离区（连带泄漏共享状态）。
    /// 先确认再取消，把这个窗口彻底消掉。
    /// </summary>
    function WaitWorkerStarted(ATimeoutMs: Cardinal): Boolean;
    procedure AcquireAccess;
    procedure ReleaseAccess;
    function TryAcquireAccess(ATimeoutMs: Cardinal): Boolean;
    procedure EnsureTaskManager;
    procedure RequestSnapshotRefresh;
    procedure AddEvent(const AEventName, AMessage: string; ALevel: Integer);
    function SnapshotEvents(ASinceSequence: Int64): TArray<TAgentEventItem>;
    function IsShuttingDown: Boolean;
    procedure BeginShutdown;
    property TaskManager: TTaskManager read GetTaskManager;
    property WakeEvent: TEvent read GetWakeEvent;
  end;

  /// <summary>暖机 worker 唯一可触达的共享状态实现；生命周期由接口引用计数决定。</summary>
  TAgentHostSharedState = class(TInterfacedObject, IAgentHostSharedState)
  private
    FDataPath: string;
    FTaskManager: TTaskManager;
    FTaskManagerInitLock: TCriticalSection;
    FTaskManagerAccessLock: TObject;
    FWakeEvent: TEvent;
    FWarmupInFlight: Integer;
    FWarmupStarted: TEvent;
    FShuttingDown: Integer;
    FEventLock: TCriticalSection;
    FEventItems: TList<TAgentEventItem>;
    FNextEventSequence: Int64;
    procedure HandleTaskManagerLog(Sender: TObject; const Message: string; Level: Integer);
    procedure HandleTaskManagerChanged(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskManagerProgress(Sender: TObject; Task: TOmniTask;
      Progress: Single; const CurrentFile: string);
  public
    constructor Create(const ADataPath: string);
    destructor Destroy; override;
    function GetTaskManager: TTaskManager;
    function GetWakeEvent: TEvent;
    function TryBeginWarmup: Boolean;
    procedure EndWarmup;
    /// <summary>worker 进入工作体的第一件事：向宿主确认"我已在执行"。</summary>
    procedure NoteWorkerStarted;
    /// <summary>
    /// 等 worker 确认已进入工作体。必要性：RTL 的 ThreadProc 在 Terminated 已置位时
    /// 会整段跳过 Execute，而 TManagedWorker 的 Finished 只在 Execute 内发布；若取消
    /// 信号赶在首次调度之前到达，该 worker 会永久滞留在隔离区（连带泄漏共享状态）。
    /// 先确认再取消，把这个窗口彻底消掉。
    /// </summary>
    function WaitWorkerStarted(ATimeoutMs: Cardinal): Boolean;
    procedure AcquireAccess;
    procedure ReleaseAccess;
    function TryAcquireAccess(ATimeoutMs: Cardinal): Boolean;
    procedure EnsureTaskManager;
    procedure RequestSnapshotRefresh;
    procedure AddEvent(const AEventName, AMessage: string; ALevel: Integer);
    function SnapshotEvents(ASinceSequence: Int64): TArray<TAgentEventItem>;
    function IsShuttingDown: Boolean;
    procedure BeginShutdown;
    property TaskManager: TTaskManager read GetTaskManager;
    property WakeEvent: TEvent read GetWakeEvent;
  end;

  TAgentHost = class
  private
    FCommandServer: TNamedPipeJsonServer;
    FStopRequested: Integer;
    // 暖机 worker 触碰的全部状态都在这一个接口里；宿主只持有引用，不持有对象。
    FShared: IAgentHostSharedState;
    FSnapshotStore: TAgentSnapshotStore;
    FSnapshotThread: TThread;
    // WO-002 R3: warmup is owned by TManagedWorker (cancel -> Wait -> free).
    // A bare TThread that outlived Destroy used to touch freed Self fields and
    // raised Runtime error 216.
    FWarmupThread: TManagedWorker;
    // 关闭时等待暖机 worker 的上界；默认 R3_WARMUP_SHUTDOWN_WAIT_MS。
    // 抽成可注入值是为了让测试能确定性地走"超时 -> Evacuate"分支（传 0），
    // 而不是靠赌一次真实的 Syncthing HTTP 耗时。
    FWarmupShutdownWaitMs: Cardinal;
    FStartedAt: TDateTime;
    FAgentInstanceID: string;
    FLocalTasksRevision: Int64;
    FRemoteTasksRevision: Int64;
    FCloudTasksRevision: Int64;
    // 主线程上解析一次的数据目录，随 sys.get-info 上报给 UI 做同目录校验
    FDataPath: string;
    FMachineSnapshotFailureCount: Integer;
    FMachineSnapshotAutoRefreshStopped: Integer;
    function GetStopRequested: Boolean;
    function GetTaskManager: TTaskManager;
    function GetSharedWakeEvent: TEvent;
    procedure RequestStop;
    procedure AcquireTaskManagerAccess;
    procedure ReleaseTaskManagerAccess;
    function TryAcquireTaskManagerAccess(ATimeoutMs: Cardinal): Boolean;
    procedure StartSnapshotWriter;
    procedure StopSnapshotWriter;
    procedure RequestSnapshotRefresh;
    procedure AddEvent(const AEventName, AMessage: string; ALevel: Integer = 0);
    procedure ResetMachineSnapshotFailureBudget;
    function CanAutoRefreshMachineSnapshots: Boolean;
    procedure RecordMachineSnapshotAttempt(ASucceeded: Boolean);
    class function MachineSnapshotPayloadLooksHealthy(const AStatusPayload,
      ADevicePayload: TJSONObject): Boolean; static;
    procedure EnsureTaskManager;
    function NextTaskListVersion(ATaskType: TOmniTaskType): TOmniAgentTaskListVersion;
    function BuildTaskItem(ATask: TOmniTask; AAllocateRevision: Boolean = False): TJSONObject;

    function BuildTaskPayload(ATaskType: TOmniTaskType;
      const ATasks: TArray<TOmniTask>): TJSONObject;
    function BuildDevicePayload: TJSONObject;
    function BuildSyncthingStatusPayload: TJSONObject;
    function BuildEventPollPayload(ASinceSequence: Int64): TJSONObject;
    function BuildHistoryPayload(ARequestPayload: TJSONObject): TJSONObject;
    function BuildConflictsPayload: TJSONObject;
    function BuildHeartbeatPayload: TJSONObject;
    procedure WriteSnapshotPayload(AKind: TAgentSnapshotKind; APayload: TJSONObject);
    procedure UpdateSnapshots(AIncludeHeavy: Boolean);
    function ParseLocalTaskData(APayload: TJSONObject; out AData: TLocalTaskData): Boolean;
    function ParseRemoteTaskData(APayload: TJSONObject; out AData: TRemoteTaskData): Boolean;
    function ParseCloudTaskData(APayload: TJSONObject; out AData: TCloudTaskData): Boolean;
    function ParseDevice(APayload: TJSONObject; out ADevice: TSTDevice): Boolean;
    class function TaskTypeToString(ATaskType: TOmniTaskType): string; static;
    class function TaskStatusToString(AStatus: TOmniTaskStatus): string; static;
    class function RuntimePhaseToString(APhase: TOmniTaskRuntimePhase): string; static;
    class function ConnectionStateToString(AState: TSTConnectionState): string; static;
    class function CloudStorageTypeToString(AStorageType: TCloudStorageType): string; static;
    class function CloudDirectionToString(ADirection: TCloudTaskDirection): string; static;
    class function CloudConflictStrategyToString(
      AConflictStrategy: TCloudConflictStrategy): string; static;
    class function TryParseTaskType(const AValue: string; out ATaskType: TOmniTaskType): Boolean; static;
    class function CommandNeedsTaskManagerLock(const AAction: string): Boolean; static;
    function HandleCommand(const ARequestJSON: string): string;
    function BuildInfoPayload: TJSONObject;
    property SharedWakeEvent: TEvent read GetSharedWakeEvent;
  public
    constructor Create(AWarmupShutdownWaitMs: Cardinal = R3_WARMUP_SHUTDOWN_WAIT_MS);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function QueueTaskManagerWarmup: Boolean;
    // WO-002 R2: single redaction implementation shared by IPC and snapshots.
    class function BuildTaskItemForSnapshot(ATask: TOmniTask): TJSONObject; static;
    property StopRequested: Boolean read GetStopRequested;
    property TaskManager: TTaskManager read GetTaskManager;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.DateUtils,
  DeepBase.Manager,
  DeepBase.Config,
  uSyncDatabase,
  uLogger,
  uDeepSyncUnlock;

{ TAgentHostSharedState }

constructor TAgentHostSharedState.Create(const ADataPath: string);
begin
  inherited Create;
  FDataPath := ADataPath;
  FTaskManager := nil;
  FTaskManagerInitLock := TCriticalSection.Create;
  FTaskManagerAccessLock := TObject.Create;
  FWakeEvent := TEvent.Create(nil, True, False, '');
  FWarmupInFlight := 0;
  FWarmupStarted := TEvent.Create(nil, True, False, '');
  FShuttingDown := 0;
  FEventLock := TCriticalSection.Create;
  FEventItems := TList<TAgentEventItem>.Create;
  FNextEventSequence := 1;
end;

destructor TAgentHostSharedState.Destroy;
begin
  // 能走到这里说明宿主已丢引用、且没有任何暖机 worker 还持有本接口，
  // 因此这里的每一次释放都不会被后台线程踩到。
  BeginShutdown;
  FreeAndNil(FTaskManager);
  FreeAndNil(FTaskManagerAccessLock);
  FreeAndNil(FTaskManagerInitLock);
  FreeAndNil(FEventItems);
  FreeAndNil(FEventLock);
  FreeAndNil(FWarmupStarted);
  FreeAndNil(FWakeEvent);
  inherited;
end;

function TAgentHostSharedState.GetTaskManager: TTaskManager;
begin
  Result := FTaskManager;
end;

function TAgentHostSharedState.GetWakeEvent: TEvent;
begin
  Result := FWakeEvent;
end;

function TAgentHostSharedState.IsShuttingDown: Boolean;
begin
  Result := TInterlocked.CompareExchange(FShuttingDown, 0, 0) <> 0;
end;

function TAgentHostSharedState.TryBeginWarmup: Boolean;
begin
  Result := TInterlocked.CompareExchange(FWarmupInFlight, 1, 0) = 0;
  // 每一代 worker 单独计时：上一代的 ack 不得让本代的"已启动"判断失真。
  if Result and Assigned(FWarmupStarted) then
    FWarmupStarted.ResetEvent;
end;

procedure TAgentHostSharedState.NoteWorkerStarted;
begin
  if Assigned(FWarmupStarted) then
    FWarmupStarted.SetEvent;
end;

function TAgentHostSharedState.WaitWorkerStarted(ATimeoutMs: Cardinal): Boolean;
begin
  if not Assigned(FWarmupStarted) then
    Exit(True);
  Result := FWarmupStarted.WaitFor(ATimeoutMs) = wrSignaled;
end;

procedure TAgentHostSharedState.EndWarmup;
begin
  TInterlocked.Exchange(FWarmupInFlight, 0);
end;

procedure TAgentHostSharedState.AcquireAccess;
begin
  if Assigned(FTaskManagerAccessLock) then
    TMonitor.Enter(FTaskManagerAccessLock);
end;

procedure TAgentHostSharedState.ReleaseAccess;
begin
  if Assigned(FTaskManagerAccessLock) then
    TMonitor.Exit(FTaskManagerAccessLock);
end;

function TAgentHostSharedState.TryAcquireAccess(ATimeoutMs: Cardinal): Boolean;
var
  CurrentTick: UInt64;
  DeadlineTick: UInt64;
begin
  if not Assigned(FTaskManagerAccessLock) then
    Exit(True);

  Result := TMonitor.TryEnter(FTaskManagerAccessLock);
  if Result or (ATimeoutMs = 0) then
    Exit;

  {$IFDEF MSWINDOWS}
  DeadlineTick := GetTickCount64 + ATimeoutMs;
  {$ELSE}
  DeadlineTick := TThread.GetTickCount + ATimeoutMs;
  {$ENDIF}
  while not Result do
  begin
    {$IFDEF MSWINDOWS}
    CurrentTick := GetTickCount64;
    {$ELSE}
    CurrentTick := TThread.GetTickCount;
    {$ENDIF}
    if CurrentTick >= DeadlineTick then
      Break;
    TThread.Sleep(1);
    Result := TMonitor.TryEnter(FTaskManagerAccessLock);
  end;
end;

procedure TAgentHostSharedState.BeginShutdown;
var
  Mgr: TTaskManager;
begin
  TInterlocked.Exchange(FShuttingDown, 1);
  // 先叫醒快照线程，让它尽快看到 StopRequested
  RequestSnapshotRefresh;
  AcquireAccess;
  try
    Mgr := FTaskManager;
  finally
    ReleaseAccess;
  end;
  if Assigned(Mgr) then
    Mgr.BeginShutdown;
end;

procedure TAgentHostSharedState.RequestSnapshotRefresh;
begin
  if Assigned(FWakeEvent) then
    FWakeEvent.SetEvent;
end;

procedure TAgentHostSharedState.AddEvent(const AEventName, AMessage: string;
  ALevel: Integer);
var
  Item: TAgentEventItem;
begin
  if not Assigned(FEventLock) or not Assigned(FEventItems) then
    Exit;
  FEventLock.Acquire;
  try
    Item.Sequence := FNextEventSequence;
    Inc(FNextEventSequence);
    Item.EventName := AEventName;
    Item.Message := AMessage;
    Item.LoggedAt := Now;
    Item.Level := ALevel;
    FEventItems.Add(Item);
    while FEventItems.Count > 300 do
      FEventItems.Delete(0);
  finally
    FEventLock.Release;
  end;
  RequestSnapshotRefresh;
end;

function TAgentHostSharedState.SnapshotEvents(
  ASinceSequence: Int64): TArray<TAgentEventItem>;
var
  Item: TAgentEventItem;
  Count: Integer;
begin
  SetLength(Result, 0);
  if not Assigned(FEventLock) or not Assigned(FEventItems) then
    Exit;
  FEventLock.Acquire;
  try
    Count := 0;
    SetLength(Result, FEventItems.Count);
    for Item in FEventItems do
      if Item.Sequence > ASinceSequence then
      begin
        Result[Count] := Item;
        Inc(Count);
      end;
    SetLength(Result, Count);
  finally
    FEventLock.Release;
  end;
end;

procedure TAgentHostSharedState.HandleTaskManagerLog(Sender: TObject;
  const Message: string; Level: Integer);
begin
  AddEvent('log', Message, Level);
end;

procedure TAgentHostSharedState.HandleTaskManagerChanged(Sender: TObject;
  Task: TOmniTask);
begin
  RequestSnapshotRefresh;
end;

procedure TAgentHostSharedState.HandleTaskManagerProgress(Sender: TObject;
  Task: TOmniTask; Progress: Single; const CurrentFile: string);
begin
  // 快照线程本来就按固定节奏跑，不为每次进度回调唤醒它，避免刷爆 IPC/UI。
end;

procedure TAgentHostSharedState.EnsureTaskManager;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  LangMode: string;
  Lang: string;
begin
  if Assigned(FTaskManager) then
    Exit;

  FTaskManagerInitLock.Acquire;
  try
    if Assigned(FTaskManager) then
      Exit;

    UB := DeepBase.Manager.DeepBase;
    if Assigned(UB) and not UB.IsInitialized then
    begin
      if UB.Initialize then
      begin
        LangMode := Trim(GetConfig('UI.LanguageMode', 'auto'));
        Lang := Trim(UB.I18n.CurrentLanguage);
        if Lang = '' then
          Lang := Trim(GetConfig('App.Language', ''));
        if Lang = '' then
          Lang := Trim(GetConfig('UI.Language', ''));
        if (Lang = '') and SameText(LangMode, 'auto') then
          Lang := 'zh-CN';
        if Lang = '' then
          Lang := 'zh-CN';

        UB.I18n.CurrentLanguage := Lang;
        SetConfig('UI.Language', Lang);
        SetConfig('App.Language', Lang);
      end;
    end;

    DataRoot := FDataPath;
    if DataRoot = '' then
      DataRoot := GetDeepBaseDataPath;
    FTaskManager := TTaskManager.Create(DataRoot, True);
    FTaskManager.DispatchLogOnMainThread := False;
    FTaskManager.OnTaskAdded := HandleTaskManagerChanged;
    FTaskManager.OnTaskRemoved := HandleTaskManagerChanged;
    FTaskManager.OnTaskUpdated := HandleTaskManagerChanged;
    FTaskManager.OnTaskProgress := HandleTaskManagerProgress;
    if Assigned(FTaskManager.SyncthingAPI) then
    begin
      FTaskManager.SyncthingAPI.DispatchCallbacksOnMainThread := False;
      // Headless agent should not start the Syncthing event listener thread
      // implicitly during warmup; the UI polls status/events explicitly.
      FTaskManager.SyncthingAPI.AutoStartEventListener := False;
    end;
    FTaskManager.OnLog := HandleTaskManagerLog;
    // Agent stays passive during the mixed-runtime phase. Do not auto-restore
    // local tasks here, otherwise startup spawns worker threads before any IPC
    // request and can race with the UI/runtime owner during shutdown.
    AddEvent('service', 'Agent runtime attached on demand', 0);
    RequestSnapshotRefresh;
  finally
    FTaskManagerInitLock.Release;
  end;
end;

constructor TAgentHost.Create(AWarmupShutdownWaitMs: Cardinal);
var
  DataRoot: string;
begin
  inherited Create;
  FStopRequested := 0;
  FWarmupShutdownWaitMs := AWarmupShutdownWaitMs;
  FStartedAt := Now;
  FAgentInstanceID := TOmniIPC.NewRequestID;
  FLocalTasksRevision := 0;
  FRemoteTasksRevision := 0;
  FCloudTasksRevision := 0;
  // 主线程上取一次数据目录并存下来：IPC/快照线程里再取 DeepBase.Manager.DeepBase
  // 可能拿不到已初始化的实例（实测返回空），导致自报的 dataPath 丢失
  DataRoot := GetDeepBaseDataPath;
  FDataPath := DataRoot;
  // 任务管理器、访问锁、快照唤醒事件、在飞标志、事件队列全部归 FShared 所有。
  // 宿主析构时只丢引用：暖机 worker 若仍在跑，它持有的接口会让这些对象继续有效。
  FShared := TAgentHostSharedState.Create(DataRoot);
  FSnapshotStore := TAgentSnapshotStore.Create(DataRoot);
  FSnapshotThread := nil;
  FWarmupThread := nil;
  FMachineSnapshotFailureCount := 0;
  FMachineSnapshotAutoRefreshStopped := 0;
  FCommandServer := TNamedPipeJsonServer.Create(OMNI_PIPE_AGENT_COMMAND, HandleCommand);
end;

destructor TAgentHost.Destroy;
var
  WarmupWorker: TManagedWorker;
begin
  Stop;
  // WO-002 R3 返工：Delphi 的 destructor 即使 Exit 跳过 inherited，编译器仍会在
  // 尾声调用 FreeInstance -> FreeMem(Self)。所以"超时就不释放宿主"并不成立：
  // 原来那句 Exit 之后内存照样被回收，而暖机闭包捕获的是 Self，写
  // FTaskManagerWarmupInFlight 就是 UAF。现在闭包只捕获 IAgentHostSharedState，
  // 超时后 Evacuate 把 worker 交给隔离区，宿主照常走完 inherited。
  WarmupWorker := FWarmupThread;
  FWarmupThread := nil;
  if Assigned(WarmupWorker) then
  begin
    FShared.BeginShutdown;
    // 先等 worker 确认进入工作体（首次调度窗口），再发取消。
    if not FShared.WaitWorkerStarted(R3_WORKER_START_ACK_MS) then
    begin
      try
        Logger.LogError('AgentWarmup',
          'Destroy: warmup worker did not acknowledge start within ' +
          IntToStr(R3_WORKER_START_ACK_MS) + 'ms');
      except
      end;
    end;
    WarmupWorker.Cancel;
    if WarmupWorker.Wait(FWarmupShutdownWaitMs) then
      FreeAndNil(WarmupWorker)
    else
    begin
      try
        Logger.LogError('AgentWarmup',
          'Destroy: warmup worker still running after ' +
          IntToStr(FWarmupShutdownWaitMs) + 'ms; evacuating it. ' +
          'Shared state stays alive through the worker''s interface reference.');
      except
      end;
      // 唯一合法出口：worker 由隔离区看护线程在其结束后回收；它捕获的
      // IAgentHostSharedState 引用同时保证共享状态在它退出前不会被销毁。
      WarmupWorker.Evacuate;
    end;
  end
  else
    FShared.BeginShutdown;

  // 顺序不可颠倒：快照线程循环里 WaitFor(SharedWakeEvent)，
  // 事件对象必须先于线程停止才能释放，否则就是 use-after-free（Runtime error 216）
  StopSnapshotWriter;
  FreeAndNil(FSnapshotStore);
  FreeAndNil(FSnapshotThread);
  FreeAndNil(FCommandServer);
  // 丢掉宿主的接口引用：没有暖机 worker 在跑时，这里就销毁共享状态（含 TaskManager）；
  // 若 worker 仍持有引用，真正的销毁延后到它退出，绝不会提前释放。
  FShared := nil;
  inherited;
end;

procedure TAgentHost.Start;
begin
  TInterlocked.Exchange(FStopRequested, 0);
  StartSnapshotWriter;
  AddEvent('service', 'Agent service ready', 0);
  FCommandServer.Start;
  RequestSnapshotRefresh;
end;

procedure TAgentHost.Stop;
begin
  RequestStop;
  StopSnapshotWriter;
  if Assigned(FCommandServer) then
    FCommandServer.Stop;
end;

function TAgentHost.GetStopRequested: Boolean;
begin
  Result := TInterlocked.CompareExchange(FStopRequested, 0, 0) <> 0;
end;

procedure TAgentHost.RequestStop;
begin
  TInterlocked.Exchange(FStopRequested, 1);
  RequestSnapshotRefresh;
end;

function TAgentHost.GetTaskManager: TTaskManager;
begin
  if Assigned(FShared) then
    Result := FShared.TaskManager
  else
    Result := nil;
end;

function TAgentHost.GetSharedWakeEvent: TEvent;
begin
  if Assigned(FShared) then
    Result := FShared.WakeEvent
  else
    Result := nil;
end;

procedure TAgentHost.AcquireTaskManagerAccess;
begin
  if Assigned(FShared) then
    FShared.AcquireAccess;
end;

procedure TAgentHost.ReleaseTaskManagerAccess;
begin
  if Assigned(FShared) then
    FShared.ReleaseAccess;
end;

function TAgentHost.TryAcquireTaskManagerAccess(ATimeoutMs: Cardinal): Boolean;
begin
  if Assigned(FShared) then
    Result := FShared.TryAcquireAccess(ATimeoutMs)
  else
    Result := True;
end;

function TAgentHost.QueueTaskManagerWarmup: Boolean;
var
  Worker: TManagedWorker;
  WorkerRef: TManagedWorker;
  Shared: IAgentHostSharedState;
  TaskMgr: TTaskManager;
begin
  Result := False;
  ResetMachineSnapshotFailureBudget;
  if not Assigned(FShared) then
    Exit;
  if not FShared.TryBeginWarmup then
    Exit;

  // 上一轮线程已结束则先回收，避免句柄/内存累积
  if Assigned(FWarmupThread) then
  begin
    if FWarmupThread.Finished then
      FreeAndNil(FWarmupThread)
    else
    begin
      // 仍在跑：放弃本次请求（在飞标记会被它自己清掉）
      FShared.EndWarmup;
      Exit;
    end;
  end;
  Result := True;

  // 暖机"已请求"必须在 spawn 之前就对编排线程可见（MASTER-006 §3）：
  // 开机编排由 UI 在 warmup IPC 之后紧接着发 start-all IPC，管道服务器串行处理，
  // 因此这里置位后，编排线程起步时一定能看到"暖机未结束"。
  // 若等到 worker 里再置位，编排线程可能在 worker 被调度前读到"没有暖机"而
  // 整段跳过等待，与暖机并发无锁写同一批任务集合。
  TaskMgr := nil;
  FShared.AcquireAccess;
  try
    FShared.EnsureTaskManager;
    TaskMgr := FShared.TaskManager;
  finally
    FShared.ReleaseAccess;
  end;
  if Assigned(TaskMgr) then
    TaskMgr.NoteWarmupRequested;

  // 闭包只捕获接口引用（Shared）与取消探针（WorkerRef），绝不捕获 Self：
  // 宿主析构后 worker 可能仍在跑，它写的每一个字节都必须属于仍然有效的对象。
  Shared := FShared;
  WorkerRef := nil;
  Worker := TManagedWorker.Create(
    procedure
    var
      TaskMgr: TTaskManager;
    begin
      // 第一件事：确认"已在执行"。宿主据此再发取消，避免 RTL 因 Terminated 早到
      // 而整段跳过 Execute，使本 worker 永远不发布 Finished 并滞留隔离区。
      Shared.NoteWorkerStarted;
      try
        // 协作取消：Cancel 会置 CancelEvent 并 Terminate。WorkerRef 在 Start 之前
        // 必定已赋值；闭包按引用捕获局部变量，故这里读到的是本 worker 自身。
        if Assigned(WorkerRef) and
           (WorkerRef.CancelEvent.WaitFor(0) = wrSignaled) then
          Exit;
        if Shared.IsShuttingDown then
          Exit;
        try
          // 只在取得实例的短临界区内持锁。WarmupSyncthing 内部会同步等待
          // Syncthing 启动并做 HTTP 连接（ResponseTimeout=30s），若在持锁期间
          // 执行，快照线程的 TryAcquireAccess(25ms) 会一直失败，
          // 心跳停更 -> UI 判定 Agent 离线而反复重启 Agent。
          TaskMgr := nil;
          Shared.AcquireAccess;
          try
            Shared.EnsureTaskManager;
            TaskMgr := Shared.TaskManager;
          finally
            Shared.ReleaseAccess;
          end;

          if Assigned(TaskMgr) then
            TaskMgr.WarmupSyncthing;

          // 后台失败必须同时出现在事件流和快照状态里：IPC 只回报 queued，
          // 调用方拿不到同步错误，只能靠这两条可观测通道感知。
          Shared.AddEvent('service', 'Syncthing warmup completed', 0);
        except
          on E: Exception do
          begin
            try
              Logger.LogError('AgentWarmup', E.ClassName + ': ' + E.Message);
              Shared.AddEvent('service', 'Syncthing warmup failed: ' + E.Message, 2);
            except
            end;
          end;
        end;
        Shared.RequestSnapshotRefresh;
      finally
        Shared.EndWarmup;
      end;
    end, 'AgentWarmup');
  // TManagedWorker owns cancel -> Wait -> free (or Evacuate) in TAgentHost.Destroy.
  WorkerRef := Worker;
  FWarmupThread := Worker;
  Worker.Start;
end;

procedure TAgentHost.StartSnapshotWriter;
begin
  if Assigned(FSnapshotThread) then
    Exit;

  FSnapshotThread := TThread.CreateAnonymousThread(
    procedure
    const
      LIGHT_INTERVAL_MS = 1000;
      HEAVY_INTERVAL_MS = 10000;
      WAIT_SLICE_MS = 250;
    var
      LastLightTick: UInt64;
      LastHeavyTick: UInt64;
      NowTick: UInt64;
      IncludeHeavy: Boolean;
    begin
      LastLightTick := 0;
      LastHeavyTick := 0;
      while not StopRequested do
      begin
        try
          {$IFDEF MSWINDOWS}
          NowTick := GetTickCount64;
          {$ELSE}
          NowTick := TThread.GetTickCount;
          {$ENDIF}
          IncludeHeavy := (LastHeavyTick = 0) or
            ((NowTick - LastHeavyTick) >= HEAVY_INTERVAL_MS);

          if (LastLightTick = 0) or ((NowTick - LastLightTick) >= LIGHT_INTERVAL_MS) then
          begin
            UpdateSnapshots(IncludeHeavy);
            LastLightTick := NowTick;
            if IncludeHeavy then
              LastHeavyTick := NowTick;
          end;
        except
          on E: Exception do
          begin
            try
              Logger.LogError('AgentSnapshot', E.Message);
            except
            end;
          end;
        end;

        if Assigned(SharedWakeEvent) then
        begin
          if SharedWakeEvent.WaitFor(WAIT_SLICE_MS) = wrSignaled then
          begin
            SharedWakeEvent.ResetEvent;
            LastLightTick := 0;            LastHeavyTick := 0;
          end;
        end
        else
          TThread.Sleep(WAIT_SLICE_MS);
      end;
    end);
  FSnapshotThread.FreeOnTerminate := False;
  FSnapshotThread.Start;
end;

procedure TAgentHost.StopSnapshotWriter;
begin
  if not Assigned(FSnapshotThread) then
    Exit;

  RequestSnapshotRefresh;
  try
    FSnapshotThread.WaitFor;
  except
  end;
  FreeAndNil(FSnapshotThread);
end;

procedure TAgentHost.RequestSnapshotRefresh;
begin
  if Assigned(FShared) then
    FShared.RequestSnapshotRefresh;
end;

procedure TAgentHost.AddEvent(const AEventName, AMessage: string; ALevel: Integer);
begin
  if Assigned(FShared) then
    FShared.AddEvent(AEventName, AMessage, ALevel);
end;

procedure TAgentHost.ResetMachineSnapshotFailureBudget;
begin
  TInterlocked.Exchange(FMachineSnapshotFailureCount, 0);
  TInterlocked.Exchange(FMachineSnapshotAutoRefreshStopped, 0);
end;

function TAgentHost.CanAutoRefreshMachineSnapshots: Boolean;
begin
  Result := TInterlocked.CompareExchange(FMachineSnapshotAutoRefreshStopped, 0, 0) = 0;
end;

procedure TAgentHost.RecordMachineSnapshotAttempt(ASucceeded: Boolean);
var
  FailureCount: Integer;
begin
  if ASucceeded then
  begin
    ResetMachineSnapshotFailureBudget;
    Exit;
  end;

  FailureCount := TInterlocked.Increment(FMachineSnapshotFailureCount);
  if FailureCount >= 3 then
    TInterlocked.Exchange(FMachineSnapshotAutoRefreshStopped, 1);
end;

class function TAgentHost.MachineSnapshotPayloadLooksHealthy(
  const AStatusPayload, ADevicePayload: TJSONObject): Boolean;
var
  Detail: string;
  Connected: Boolean;
  DeviceCount: Integer;
begin
  Detail := '';
  Connected := False;
  DeviceCount := 0;

  if Assigned(AStatusPayload) then
  begin
    Detail := Trim(TOmniIPC.GetString(AStatusPayload, 'detail', ''));
    Connected := AStatusPayload.GetValue<Boolean>('connected', False);
  end;

  if Assigned(ADevicePayload) then
    DeviceCount := ADevicePayload.GetValue<Integer>('count', 0);

  Result := (Detail = '') or Connected or (DeviceCount > 0);
end;

procedure TAgentHost.EnsureTaskManager;
begin
  // 实例化逻辑在 FShared 内：它才是 TaskManager 的持有者，暖机 worker 也只认它。
  if Assigned(FShared) then
    FShared.EnsureTaskManager;
end;

function TAgentHost.BuildInfoPayload: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('role', 'agent');
  Result.AddPair('version', '2.0.0.0');
  {$IFDEF MSWINDOWS}
  Result.AddPair('pid', TJSONNumber.Create(GetCurrentProcessId));
  {$ENDIF}
  Result.AddPair('startedAt', DateToISO8601(FStartedAt, True));
  Result.AddPair('agentInstanceId', FAgentInstanceID);
  Result.AddPair('commandPipe', OMNI_PIPE_AGENT_COMMAND);
  Result.AddPair('eventPipe', OMNI_PIPE_AGENT_EVENTS);
  // 上报本进程的数据目录：UI 与 Agent 若解析出不同的 data 目录，就会各读写各的
  // 快照/数据库，UI 永远读不到 Agent 写的快照（症状是"Agent 一直离线"），
  // 且重启/暖机竞态曾导致进程级 Runtime error 216。让 UI 能自己发现这个不匹配，
  // 而不是静默误判成离线。
  try
    if FDataPath <> '' then
      Result.AddPair('dataPath', FDataPath);
  except
    // 取不到就不上报该字段，UI 侧按"未知"处理，不影响其它信息
  end;
end;

function TAgentHost.BuildHistoryPayload(ARequestPayload: TJSONObject): TJSONObject;
var
  Items: TJSONArray;
  Entry: TJSONObject;
  TaskID: Integer;
  Limit: Integer;
  History: uSyncDatabase.TSyncHistory;
begin
  Result := TJSONObject.Create;
  Items := TJSONArray.Create;
  Result.AddPair('items', Items);

  if not Assigned(TaskManager) then
  begin
    Result.AddPair('count', TJSONNumber.Create(0));
    Exit;
  end;

  TaskID := 0;
  Limit := 100;
  if Assigned(ARequestPayload) then
  begin
    TaskID := ARequestPayload.GetValue<Integer>('taskId', 0);
    Limit := ARequestPayload.GetValue<Integer>('limit', 100);
  end;
  if Limit < 1 then
    Limit := 100;
  if Limit > 500 then
    Limit := 500;

  for History in TaskManager.GetSyncHistory(TaskID, Limit) do
  begin
    Entry := TJSONObject.Create;
    Entry.AddPair('id', TJSONNumber.Create(History.ID));
    Entry.AddPair('taskId', TJSONNumber.Create(History.TaskID));
    Entry.AddPair('syncType', History.SyncType);
    Entry.AddPair('startTime', DateToISO8601(History.StartTime, True));
    Entry.AddPair('endTime', DateToISO8601(History.EndTime, True));
    Entry.AddPair('filesScanned', TJSONNumber.Create(History.FilesScanned));
    Entry.AddPair('filesCopied', TJSONNumber.Create(History.FilesCopied));
    Entry.AddPair('filesUpdated', TJSONNumber.Create(History.FilesUpdated));
    Entry.AddPair('filesDeleted', TJSONNumber.Create(History.FilesDeleted));
    Entry.AddPair('filesSkipped', TJSONNumber.Create(History.FilesSkipped));
    Entry.AddPair('bytesTransferred', TJSONNumber.Create(History.BytesTransferred));
    Entry.AddPair('errorMessage', History.ErrorMessage);
    Entry.AddPair('status', History.Status);
    Items.AddElement(Entry);
  end;
  Result.AddPair('count', TJSONNumber.Create(Items.Count));
end;

function TAgentHost.BuildConflictsPayload: TJSONObject;
var
  Items: TJSONArray;
  Entry: TJSONObject;
  Pending: TPendingTaskConflict;
begin
  Result := TJSONObject.Create;
  Items := TJSONArray.Create;
  Result.AddPair('items', Items);

  if not Assigned(TaskManager) then
  begin
    Result.AddPair('count', TJSONNumber.Create(0));
    Exit;
  end;

  for Pending in TaskManager.GetPendingConflicts do
  begin
    Entry := TJSONObject.Create;
    Entry.AddPair('conflictId', Pending.ConflictID);
    Entry.AddPair('taskId', Pending.TaskID);
    Entry.AddPair('sourcePath', Pending.Info.SourcePath);
    Entry.AddPair('targetPath', Pending.Info.TargetPath);
    Entry.AddPair('sourceSize', TJSONNumber.Create(Pending.Info.SourceSize));
    Entry.AddPair('targetSize', TJSONNumber.Create(Pending.Info.TargetSize));
    Entry.AddPair('sourceTime', DateToISO8601(Pending.Info.SourceTime, True));
    Entry.AddPair('targetTime', DateToISO8601(Pending.Info.TargetTime, True));
    Entry.AddPair('detectedAt', DateToISO8601(Pending.DetectedAt, True));
    Items.AddElement(Entry);
  end;
  Result.AddPair('count', TJSONNumber.Create(Items.Count));
end;

function TAgentHost.BuildHeartbeatPayload: TJSONObject;
begin
  Result := BuildInfoPayload;
  Result.AddPair('snapshotAt', DateToISO8601(Now, True));
end;

function TAgentHost.BuildEventPollPayload(ASinceSequence: Int64): TJSONObject;
var
  Items: TJSONArray;
  EventItem: TAgentEventItem;
  Entry: TJSONObject;
begin
  Result := TJSONObject.Create;
  Items := TJSONArray.Create;
  Result.AddPair('items', Items);

  if not Assigned(FShared) then
  begin
    Result.AddPair('count', TJSONNumber.Create(0));
    Exit;
  end;

  for EventItem in FShared.SnapshotEvents(ASinceSequence) do
  begin
    Entry := TJSONObject.Create;
    Entry.AddPair('sequence', TJSONNumber.Create(EventItem.Sequence));
    Entry.AddPair('event', EventItem.EventName);
    Entry.AddPair('message', EventItem.Message);
    Entry.AddPair('loggedAt', DateToISO8601(EventItem.LoggedAt, True));
    Entry.AddPair('level', TJSONNumber.Create(EventItem.Level));
    Items.AddElement(Entry);
  end;

  Result.AddPair('count', TJSONNumber.Create(Items.Count));
end;

class function TAgentHost.TaskTypeToString(ATaskType: TOmniTaskType): string;
begin
  case ATaskType of
    ottLocal:
      Result := 'local';
    ottRemote:
      Result := 'remote';
    ottCloud:
      Result := 'cloud';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.TaskStatusToString(AStatus: TOmniTaskStatus): string;
begin
  case AStatus of
    otsIdle:
      Result := 'idle';
    otsRunning:
      Result := 'running';
    otsPaused:
      Result := 'paused';
    otsError:
      Result := 'error';
    otsComplete:
      Result := 'complete';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.RuntimePhaseToString(APhase: TOmniTaskRuntimePhase): string;
begin
  case APhase of
    otrpNone:
      Result := 'none';
    otrpPreparing:
      Result := 'preparing';
    otrpWatchingAndScanning:
      Result := 'watching-and-scanning';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.ConnectionStateToString(AState: TSTConnectionState): string;
begin
  case AState of
    csDisconnected:
      Result := 'disconnected';
    csConnecting:
      Result := 'connecting';
    csConnected:
      Result := 'connected';
    csSyncing:
      Result := 'syncing';
    csError:
      Result := 'error';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.CloudStorageTypeToString(AStorageType: TCloudStorageType): string;
begin
  case AStorageType of
    cstS3:
      Result := 's3';
    cstAliyunDrive:
      Result := 'aliyundrive';
    cstOneDrive:
      Result := 'onedrive';
    cstBaiduPan:
      Result := 'baidupan';
    cstGoogleDrive:
      Result := 'googledrive';
    cstWebDAV:
      Result := 'webdav';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.CloudDirectionToString(ADirection: TCloudTaskDirection): string;
begin
  case ADirection of
    ctdUpload:
      Result := 'upload';
    ctdDownload:
      Result := 'download';
    ctdTwoWay:
      Result := 'two-way';
  else
    Result := 'unknown';
  end;
end;

class function TAgentHost.CloudConflictStrategyToString(
  AConflictStrategy: TCloudConflictStrategy): string;
begin
  case AConflictStrategy of
    ccsLocalPriority:
      Result := 'local-priority';
    ccsRemotePriority:
      Result := 'remote-priority';
    ccsNewerWins:
      Result := 'newer-wins';
    ccsSkip:
      Result := 'skip';
    ccsManual:
      Result := 'manual';
  else
    Result := 'newer-wins';
  end;
end;

class function TAgentHost.TryParseTaskType(const AValue: string;
  out ATaskType: TOmniTaskType): Boolean;
begin
  Result := True;
  if SameText(AValue, 'local') then
    ATaskType := ottLocal
  else if SameText(AValue, 'remote') then
    ATaskType := ottRemote
  else if SameText(AValue, 'cloud') then
    ATaskType := ottCloud
  else
  begin
    ATaskType := ottLocal;
    Result := False;
  end;
end;

function TAgentHost.NextTaskListVersion(ATaskType: TOmniTaskType): TOmniAgentTaskListVersion;
begin
  // 命令路径已持锁，TMonitor 允许同线程重入；在这里集中加锁，避免未来新增
  // 分配点绕过 TaskManager 访问锁而破坏 Revision 的单调性。
  AcquireTaskManagerAccess;
  try
    Result := Default(TOmniAgentTaskListVersion);
    Result.AgentInstanceID := FAgentInstanceID;
    Result.AgentStartedAt := FStartedAt;
    case ATaskType of
      ottLocal:
        begin
          Inc(FLocalTasksRevision);
          Result.Revision := FLocalTasksRevision;
        end;
      ottRemote:
        begin
          Inc(FRemoteTasksRevision);
          Result.Revision := FRemoteTasksRevision;
        end;
      ottCloud:
        begin
          Inc(FCloudTasksRevision);
          Result.Revision := FCloudTasksRevision;
        end;
    end;
  finally
    ReleaseTaskManagerAccess;
  end;
end;

function TAgentHost.BuildTaskItem(ATask: TOmniTask; AAllocateRevision: Boolean): TJSONObject;
begin
  Result := BuildTaskItemForSnapshot(ATask);
  if AAllocateRevision then
    TOmniIPC.AddTaskListVersion(Result, NextTaskListVersion(ATask.TaskType));
end;

class function TAgentHost.BuildTaskItemForSnapshot(ATask: TOmniTask): TJSONObject;
var
  DeviceIDs: TJSONArray;
  DeviceID: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', ATask.ID);
  Result.AddPair('taskType', TaskTypeToString(ATask.TaskType));
  Result.AddPair('name', ATask.Name);
  Result.AddPair('status', TaskStatusToString(ATask.Status));
  Result.AddPair('progress', TJSONNumber.Create(ATask.Progress));
  Result.AddPair('enabled', TJSONBool.Create(ATask.Enabled));
  Result.AddPair('autoResume', TJSONBool.Create(ATask.AutoResume));
  Result.AddPair('runtimePhase', RuntimePhaseToString(ATask.RuntimePhase));
  Result.AddPair('sourcePath', ATask.SourcePath);
  Result.AddPair('targetPath', ATask.TargetPath);
  Result.AddPair('currentFile', ATask.CurrentFile);
  Result.AddPair('lastSyncIso', DateToISO8601(ATask.LastSync, True));

  case ATask.TaskType of
    ottLocal:
      begin
        Result.AddPair('syncMode', TJSONNumber.Create(ATask.LocalTaskData.SyncMode));
        Result.AddPair('syncDirection', TJSONNumber.Create(ATask.LocalTaskData.SyncDirection));
        Result.AddPair('fileCategory', TJSONNumber.Create(ATask.LocalTaskData.FileCategory));
        Result.AddPair('filterRules', ATask.LocalTaskData.FilterRules);
        Result.AddPair('useDefaultExcludes',
          TJSONBool.Create(ATask.LocalTaskData.UseDefaultExcludes));
      end;
    ottRemote:
      begin
        Result.AddPair('folderId', ATask.RemoteTaskData.FolderID);
        Result.AddPair('folderLabel', ATask.RemoteTaskData.FolderLabel);
        Result.AddPair('localPath', ATask.RemoteTaskData.LocalPath);
        Result.AddPair('syncType', TJSONNumber.Create(ATask.RemoteTaskData.SyncType));
        Result.AddPair('versioningMode', TJSONNumber.Create(ATask.RemoteTaskData.VersioningMode));
        DeviceIDs := TJSONArray.Create;
        for DeviceID in ATask.RemoteTaskData.DeviceIDs do
          DeviceIDs.Add(DeviceID);
        Result.AddPair('deviceIds', DeviceIDs);
      end;
    ottCloud:
      begin
        Result.AddPair('storageType', CloudStorageTypeToString(ATask.CloudTaskData.StorageType));
        Result.AddPair('localPath', ATask.CloudTaskData.LocalPath);
        Result.AddPair('remoteBucketOrDrive', ATask.CloudTaskData.RemoteBucketOrDrive);
        Result.AddPair('remotePath', ATask.CloudTaskData.RemotePath);
        Result.AddPair('remoteFolderId', ATask.CloudTaskData.RemoteFolderId);
        Result.AddPair('direction', CloudDirectionToString(ATask.CloudTaskData.Direction));
        Result.AddPair('conflictStrategy',
          CloudConflictStrategyToString(ATask.CloudTaskData.ConflictStrategy));
        Result.AddPair('clientId', ATask.CloudTaskData.ClientId);
        Result.AddPair('hasAccessToken',
          TJSONBool.Create(ATask.CloudTaskData.AccessToken <> ''));
        Result.AddPair('hasRefreshToken',
          TJSONBool.Create(ATask.CloudTaskData.RefreshToken <> ''));
        Result.AddPair('tokenExpiresAtIso',
          DateToISO8601(ATask.CloudTaskData.TokenExpiresAt, True));
        Result.AddPair('domainId', ATask.CloudTaskData.DomainId);
        Result.AddPair('hasS3AccessKey',
          TJSONBool.Create(ATask.CloudTaskData.S3AccessKey <> ''));
        Result.AddPair('hasS3SecretKey',
          TJSONBool.Create(ATask.CloudTaskData.S3SecretKey <> ''));
        Result.AddPair('s3Endpoint', ATask.CloudTaskData.S3Endpoint);
        Result.AddPair('s3Region', ATask.CloudTaskData.S3Region);
        Result.AddPair('webdavUrl', ATask.CloudTaskData.WebDAVUrl);
        Result.AddPair('webdavUsername', ATask.CloudTaskData.WebDAVUsername);
        Result.AddPair('hasWebDAVPassword',
          TJSONBool.Create(ATask.CloudTaskData.WebDAVPassword <> ''));
        Result.AddPair('oneDriveClientId', ATask.CloudTaskData.OneDriveClientId);
        Result.AddPair('oneDriveRedirectUri', ATask.CloudTaskData.OneDriveRedirectUri);
        Result.AddPair('hasGoogleDriveClientSecret',
          TJSONBool.Create(ATask.CloudTaskData.GoogleDriveClientSecret <> ''));
        Result.AddPair('googleDriveRedirectUri', ATask.CloudTaskData.GoogleDriveRedirectUri);
        Result.AddPair('baiduPanAppKey', ATask.CloudTaskData.BaiduPanAppKey);
        Result.AddPair('hasBaiduPanSecretKey',
          TJSONBool.Create(ATask.CloudTaskData.BaiduPanSecretKey <> ''));
        Result.AddPair('baiduPanRemotePath', ATask.CloudTaskData.BaiduPanRemotePath);
      end;
  end;
end;

function TAgentHost.BuildTaskPayload(ATaskType: TOmniTaskType;
  const ATasks: TArray<TOmniTask>): TJSONObject;
var
  Root: TJSONObject;
  Items: TJSONArray;
  Task: TOmniTask;
begin
  Root := TJSONObject.Create;
  try
    TOmniIPC.AddTaskListVersion(Root, NextTaskListVersion(ATaskType));
    Items := TJSONArray.Create;
    Root.AddPair('items', Items);

    for Task in ATasks do
      if Assigned(Task) then
        Items.AddElement(BuildTaskItem(Task, False));

    Root.AddPair('count', TJSONNumber.Create(Items.Count));
    Result := Root;
  except
    Root.Free;
    raise;
  end;
end;

function TAgentHost.BuildDevicePayload: TJSONObject;
var
  Root: TJSONObject;
  Items: TJSONArray;
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
  Item: TJSONObject;
  AddrArray: TJSONArray;
  Addr: string;
begin
  Root := TJSONObject.Create;
  Items := TJSONArray.Create;
  Root.AddPair('items', Items);
  if not Assigned(TaskManager) then
  begin
    Root.AddPair('count', TJSONNumber.Create(0));
    Exit(Root);
  end;

  Devices := TaskManager.GetSyncthingDeviceSnapshot;
  if Assigned(Devices) then
    Root.AddPair('count', TJSONNumber.Create(Devices.Count))
  else
    Root.AddPair('count', TJSONNumber.Create(0));

  if not Assigned(Devices) then
    Exit(Root);

  try
    for Device in Devices do
    begin
      if not Assigned(Device) then
        Continue;

      Item := TJSONObject.Create;
      Item.AddPair('deviceId', Device.DeviceID);
      Item.AddPair('name', Device.Name);
      Item.AddPair('connected', TJSONBool.Create(Device.Connected));
      Item.AddPair('paused', TJSONBool.Create(Device.Paused));
      Item.AddPair('connectionState', ConnectionStateToString(Device.ConnectionState));
      Item.AddPair('lastSeenIso', DateToISO8601(Device.LastSeen, True));
      AddrArray := TJSONArray.Create;
      for Addr in Device.Addresses do
        AddrArray.Add(Addr);
      Item.AddPair('addresses', AddrArray);
      Items.AddElement(Item);
    end;
  finally
    Devices.Free;
  end;
  Result := Root;
end;

function TAgentHost.BuildSyncthingStatusPayload: TJSONObject;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  Root.AddPair('installed', TJSONBool.Create(TaskManager.IsSyncthingInstalled));
  Root.AddPair('path', TaskManager.GetSyncthingPath);
  Root.AddPair('localDeviceId', TaskManager.GetSyncthingLocalDeviceID);
  Root.AddPair('detail', TaskManager.GetSyncthingStatusDetail);
  Root.AddPair('connected', TJSONBool.Create(
    Assigned(TaskManager.SyncthingAPI) and TaskManager.SyncthingAPI.Connected));
  Root.AddPair('running', TJSONBool.Create(TaskManager.IsSyncthingProcessRunning));
  Result := Root;
end;

procedure TAgentHost.WriteSnapshotPayload(AKind: TAgentSnapshotKind;
  APayload: TJSONObject);
begin
  try
    if Assigned(FSnapshotStore) and Assigned(APayload) then
      FSnapshotStore.WriteSnapshot(AKind, APayload);
  finally
    APayload.Free;
  end;
end;

procedure TAgentHost.UpdateSnapshots(AIncludeHeavy: Boolean);
var
  StatusPayload: TJSONObject;
  DevicePayload: TJSONObject;
  MachineSnapshotSucceeded: Boolean;
  StatusDetail: string;
begin
  WriteSnapshotPayload(askHeartbeat, BuildHeartbeatPayload);
  WriteSnapshotPayload(askEvents, BuildEventPollPayload(0));

  if not Assigned(TaskManager) then
    Exit;
  if not TryAcquireTaskManagerAccess(25) then
    Exit;
  try
    if not Assigned(TaskManager) then
      Exit;

    WriteSnapshotPayload(askLocalTasks,
      BuildTaskPayload(ottLocal, TaskManager.GetLocalTasks));
    WriteSnapshotPayload(askCloudTasks,
      BuildTaskPayload(ottCloud, TaskManager.GetCloudTasks));
    if AIncludeHeavy then
    begin
      if CanAutoRefreshMachineSnapshots then
      begin
        StatusPayload := nil;
        DevicePayload := nil;
        StatusPayload := BuildSyncthingStatusPayload;
        StatusDetail := Trim(TOmniIPC.GetString(StatusPayload, 'detail', ''));
        // If the API is connected, we can query devices even when there is
        // a diagnostic detail string (e.g. "syncthing.exe not found" while
        // the user runs syncthing from a different path).
        if (StatusDetail <> '') and
           (not (Assigned(TaskManager.SyncthingAPI) and
                 TaskManager.SyncthingAPI.Connected)) then
        begin
          DevicePayload := TJSONObject.Create;
          DevicePayload.AddPair('items', TJSONArray.Create);
          DevicePayload.AddPair('count', TJSONNumber.Create(0));
        end
        else
          DevicePayload := BuildDevicePayload;
        try
          MachineSnapshotSucceeded := MachineSnapshotPayloadLooksHealthy(
            StatusPayload, DevicePayload);
          WriteSnapshotPayload(askSyncthingStatus, StatusPayload);
          StatusPayload := nil;
          WriteSnapshotPayload(askDevices, DevicePayload);
          DevicePayload := nil;
          RecordMachineSnapshotAttempt(MachineSnapshotSucceeded);
        finally
          StatusPayload.Free;
          DevicePayload.Free;
        end;
      end;
      WriteSnapshotPayload(askRemoteTasks,
        BuildTaskPayload(ottRemote, TaskManager.GetRemoteTasksSnapshot));
    end;
  finally
    ReleaseTaskManagerAccess;
  end;
end;

function TAgentHost.ParseLocalTaskData(APayload: TJSONObject;
  out AData: TLocalTaskData): Boolean;
begin
  AData := Default(TLocalTaskData);
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.TaskName := TOmniIPC.GetString(APayload, 'taskName',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.SourcePath := TOmniIPC.GetString(APayload, 'sourcePath', '');
  AData.TargetPath := TOmniIPC.GetString(APayload, 'targetPath', '');
  AData.SyncMode := APayload.GetValue<Integer>('syncMode', 0);
  AData.SyncDirection := APayload.GetValue<Integer>('syncDirection', 0);
  AData.FileCategory := APayload.GetValue<Integer>('fileCategory', 0);
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);
  AData.FilterRules := TOmniIPC.GetString(APayload, 'filterRules', '');
  AData.UseDefaultExcludes := APayload.GetValue<Boolean>('useDefaultExcludes', True);
  Result := True;
end;

function TAgentHost.ParseRemoteTaskData(APayload: TJSONObject;
  out AData: TRemoteTaskData): Boolean;
var
  DeviceIDsValue: TJSONArray;
  I: Integer;
begin
  AData := Default(TRemoteTaskData);
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.FolderID := TOmniIPC.GetString(APayload, 'folderId', '');
  AData.FolderLabel := TOmniIPC.GetString(APayload, 'folderLabel',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.LocalPath := TOmniIPC.GetString(APayload, 'localPath',
    TOmniIPC.GetString(APayload, 'sourcePath', ''));
  AData.SyncType := APayload.GetValue<Integer>('syncType', 0);
  AData.VersioningMode := APayload.GetValue<Integer>('versioningMode', 0);
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);

  DeviceIDsValue := APayload.GetValue<TJSONArray>('deviceIds');
  if Assigned(DeviceIDsValue) then
  begin
    SetLength(AData.DeviceIDs, DeviceIDsValue.Count);
    for I := 0 to DeviceIDsValue.Count - 1 do
      AData.DeviceIDs[I] := DeviceIDsValue.Items[I].Value;
  end
  else
    SetLength(AData.DeviceIDs, 0);
  Result := True;
end;

function TAgentHost.ParseCloudTaskData(APayload: TJSONObject;
  out AData: TCloudTaskData): Boolean;
var
  ConflictValue: string;
begin
  AData := Default(TCloudTaskData);
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.TaskName := TOmniIPC.GetString(APayload, 'taskName',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.StorageType := ParseCloudStorageType(
    TOmniIPC.GetString(APayload, 'storageType', 's3'));
  AData.LocalPath := TOmniIPC.GetString(APayload, 'localPath',
    TOmniIPC.GetString(APayload, 'sourcePath', ''));
  AData.RemoteBucketOrDrive := TOmniIPC.GetString(APayload, 'remoteBucketOrDrive', '');
  AData.RemotePath := TOmniIPC.GetString(APayload, 'remotePath', '');
  AData.RemoteFolderId := TOmniIPC.GetString(APayload, 'remoteFolderId', '');
  if SameText(TOmniIPC.GetString(APayload, 'direction', 'upload'), 'download') then
    AData.Direction := ctdDownload
  else if SameText(TOmniIPC.GetString(APayload, 'direction', 'upload'), 'two-way') then
    AData.Direction := ctdTwoWay
  else
    AData.Direction := ctdUpload;
  ConflictValue := TOmniIPC.GetString(APayload, 'conflictStrategy', 'newer-wins');
  if SameText(ConflictValue, 'local-priority') then
    AData.ConflictStrategy := ccsLocalPriority
  else if SameText(ConflictValue, 'remote-priority') then
    AData.ConflictStrategy := ccsRemotePriority
  else if SameText(ConflictValue, 'skip') then
    AData.ConflictStrategy := ccsSkip
  else if SameText(ConflictValue, 'manual') then
    AData.ConflictStrategy := ccsManual
  else
    AData.ConflictStrategy := ccsNewerWins;
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);

  AData.DomainId := TOmniIPC.GetString(APayload, 'domainId', '');
  AData.ClientId := TOmniIPC.GetString(APayload, 'clientId', '');
  // Secrets are only accepted when the client explicitly submits them (i.e.
  // the user re-entered a credential). Missing keys preserve the stored value.
  if APayload.GetValue('accessToken') <> nil then
    AData.AccessToken := TOmniIPC.GetString(APayload, 'accessToken', '');
  if APayload.GetValue('refreshToken') <> nil then
    AData.RefreshToken := TOmniIPC.GetString(APayload, 'refreshToken', '');
  if not TryISO8601ToDate(TOmniIPC.GetString(APayload, 'tokenExpiresAtIso', ''), AData.TokenExpiresAt, True) then
    AData.TokenExpiresAt := APayload.GetValue<Double>('tokenExpiresAt', 0);

  if APayload.GetValue('s3AccessKey') <> nil then
    AData.S3AccessKey := TOmniIPC.GetString(APayload, 's3AccessKey', '');
  if APayload.GetValue('s3SecretKey') <> nil then
    AData.S3SecretKey := TOmniIPC.GetString(APayload, 's3SecretKey', '');
  AData.S3Endpoint := TOmniIPC.GetString(APayload, 's3Endpoint', '');
  AData.S3Region := TOmniIPC.GetString(APayload, 's3Region', '');
  AData.WebDAVUrl := TOmniIPC.GetString(APayload, 'webdavUrl', '');
  AData.WebDAVUsername := TOmniIPC.GetString(APayload, 'webdavUsername', '');
  if APayload.GetValue('webdavPassword') <> nil then
    AData.WebDAVPassword := TOmniIPC.GetString(APayload, 'webdavPassword', '');

  AData.OneDriveClientId := TOmniIPC.GetString(APayload, 'oneDriveClientId', '');
  AData.OneDriveRedirectUri := TOmniIPC.GetString(APayload, 'oneDriveRedirectUri', '');
  if APayload.GetValue('googleDriveClientSecret') <> nil then
    AData.GoogleDriveClientSecret := TOmniIPC.GetString(APayload, 'googleDriveClientSecret', '');
  AData.GoogleDriveRedirectUri := TOmniIPC.GetString(APayload, 'googleDriveRedirectUri', '');
  AData.BaiduPanAppKey := TOmniIPC.GetString(APayload, 'baiduPanAppKey', '');
  if APayload.GetValue('baiduPanSecretKey') <> nil then
    AData.BaiduPanSecretKey := TOmniIPC.GetString(APayload, 'baiduPanSecretKey', '');
  AData.BaiduPanRemotePath := TOmniIPC.GetString(APayload, 'baiduPanRemotePath', '');
  Result := True;
end;

function TAgentHost.ParseDevice(APayload: TJSONObject; out ADevice: TSTDevice): Boolean;
var
  AddressesValue: TJSONArray;
  Addresses: TArray<string>;
  I: Integer;
begin
  ADevice := nil;
  Result := Assigned(APayload);
  if not Result then
    Exit;

  ADevice := TSTDevice.Create;
  ADevice.DeviceID := TOmniIPC.GetString(APayload, 'deviceId', '');
  ADevice.Name := TOmniIPC.GetString(APayload, 'name', '');
  ADevice.Connected := APayload.GetValue<Boolean>('connected', False);
  ADevice.Paused := APayload.GetValue<Boolean>('paused', False);

  AddressesValue := APayload.GetValue<TJSONArray>('addresses');
  if Assigned(AddressesValue) then
  begin
    SetLength(Addresses, AddressesValue.Count);
    for I := 0 to AddressesValue.Count - 1 do
      Addresses[I] := AddressesValue.Items[I].Value;
  end
  else
    SetLength(Addresses, 0);
  ADevice.Addresses := Addresses;
  Result := True;
end;

class function TAgentHost.CommandNeedsTaskManagerLock(const AAction: string): Boolean;
begin
  Result :=
    not SameText(AAction, OMNI_IPC_ACTION_PING) and
    not SameText(AAction, OMNI_IPC_ACTION_GET_INFO) and
    not SameText(AAction, OMNI_IPC_ACTION_STOP) and
    not SameText(AAction, OMNI_IPC_ACTION_AGENT_EVENTS_POLL) and
    not SameText(AAction, OMNI_IPC_ACTION_SYNCTHING_WARMUP);
end;

function TAgentHost.HandleCommand(const ARequestJSON: string): string;
var
  HasTaskManagerAccess: Boolean;
  RequestObj: TJSONObject;
  RequestID: string;
  Action: string;
  Payload: TJSONObject;
  PayloadValue: TJSONValue;
  RequestPayload: TJSONObject;
  Task: TOmniTask;
  LocalTaskData: TLocalTaskData;
  RemoteTaskData: TRemoteTaskData;
  CloudTaskData: TCloudTaskData;
  Device: TSTDevice;
  TaskID: string;
  TaskType: TOmniTaskType;
  Queued: Boolean;
begin
  HasTaskManagerAccess := False;
  RequestObj := nil;
  if not TOmniIPC.TryParseObject(ARequestJSON, RequestObj) then
    Exit(TOmniIPC.BuildResponse('', False, nil, 'Invalid JSON request'));
  try
    RequestID := TOmniIPC.GetString(RequestObj, 'requestId', '');
    Action := TOmniIPC.GetString(RequestObj, 'action', '');
    try
      Logger.LogInfo('AgentIPC', Format('request action=%s requestId=%s',
        [Action, RequestID]));
    except
    end;
    PayloadValue := RequestObj.GetValue('payload');
    if PayloadValue is TJSONObject then
      RequestPayload := TJSONObject(PayloadValue)
    else
      RequestPayload := nil;

    if CommandNeedsTaskManagerLock(Action) then
    begin
      AcquireTaskManagerAccess;
      HasTaskManagerAccess := True;
    end;

    if SameText(Action, OMNI_IPC_ACTION_PING) then
    begin
      Payload := TJSONObject.Create;
      try
        Payload.AddPair('reply', 'pong');
        Payload.AddPair('role', 'agent');
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_GET_INFO) then
    begin
      Payload := BuildInfoPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_STOP) then
    begin
      if Assigned(TaskManager) then
        TaskManager.BeginShutdown;
      RequestStop;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    if SameText(Action, OMNI_IPC_ACTION_AGENT_EVENTS_POLL) then
    begin
      EnsureTaskManager;
      if Assigned(RequestPayload) then
        Payload := BuildEventPollPayload(RequestPayload.GetValue<Int64>('sinceSequence', 0))
      else
        Payload := BuildEventPollPayload(0);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_HISTORY_LIST) then
    begin
      // 只读：Agent 用自己的连接读历史，UI 绝不直连 SyncLocal.db。
      EnsureTaskManager;
      Payload := BuildHistoryPayload(RequestPayload);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_CONFLICTS_LIST) then
    begin
      EnsureTaskManager;
      Payload := BuildConflictsPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_CONFLICTS_RESOLVE) then
    begin
      EnsureTaskManager;
      if not Assigned(RequestPayload) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing conflicts.resolve payload'));
      var ConflictID := Trim(TOmniIPC.GetString(RequestPayload, 'conflictId', ''));
      var ResolutionOrdinal := RequestPayload.GetValue<Integer>('resolution', -1);
      if (ConflictID = '') or (Length(ConflictID) > 128) or
         (ResolutionOrdinal < Ord(Low(TConflictResolution))) or
         (ResolutionOrdinal > Ord(High(TConflictResolution))) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Invalid conflict decision'));
      var ApplyToAll := RequestPayload.GetValue<Boolean>('applyToAll', False);
      var Settled: TPendingTaskConflict;
      if not TaskManager.ResolvePendingConflict(ConflictID, Settled) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Conflict already resolved'));
      // 决策一经按稳定 ID 出队即生效；真正的落盘重放由同步引擎决策回路承担。
      AddEvent('conflict.resolved', Format('Conflict resolved for task %s (decision=%d, applyToAll=%s)',
        [Settled.TaskID, ResolutionOrdinal, BoolToStr(ApplyToAll, True)]), 0);
      Payload := TJSONObject.Create;
      try
        Payload.AddPair('settled', TJSONBool.Create(True));
        Payload.AddPair('applyToAll', TJSONBool.Create(ApplyToAll));
        Payload.AddPair('resolution', TJSONNumber.Create(ResolutionOrdinal));
        Payload.AddPair('remaining', TJSONNumber.Create(Length(TaskManager.GetPendingConflicts)));
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_LOCAL) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(ottLocal, TaskManager.GetLocalTasks);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_REMOTE) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(ottRemote, TaskManager.GetRemoteTasksSnapshot);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_CLOUD) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(ottCloud, TaskManager.GetCloudTasks);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_ADD_LOCAL) then
    begin
      EnsureTaskManager;
      if not ParseLocalTaskData(RequestPayload, LocalTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing local-task payload'));
      Task := TaskManager.AddLocalTask(LocalTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create local task'));
      Payload := BuildTaskItem(Task, True);
      try
        // 立即补写快照：否则 UI 侧后台刷新读到的是最多 1 秒前的旧快照，
        // 新建的任务会被旧快照整体覆盖而闪断（D2 的缓存回写竞态）。
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_UPDATE_LOCAL) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if (TaskID = '') or not ParseLocalTaskData(RequestPayload, LocalTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing local-task update payload'));
      if not TaskManager.UpdateLocalTask(TaskID, LocalTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update local task'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated local task not found'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_ADD_REMOTE) then
    begin
      EnsureTaskManager;
      if not ParseRemoteTaskData(RequestPayload, RemoteTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing remote-task payload'));
      Task := TaskManager.AddRemoteTask(RemoteTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create remote task'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_UPDATE_REMOTE) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if (TaskID = '') or not ParseRemoteTaskData(RequestPayload, RemoteTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing remote-task update payload'));
      if not TaskManager.UpdateRemoteTask(TaskID, RemoteTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update remote task'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated remote task not found'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_ADD_CLOUD) then
    begin
      EnsureTaskManager;
      if not ParseCloudTaskData(RequestPayload, CloudTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing cloud-task payload'));
      if (CloudTaskData.StorageType = cstS3) and
         not DeepSyncUnlock.HasFeature(dfS3Sync) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil,
          'S3 sync requires a Professional or Enterprise license'));
      Task := TaskManager.AddCloudTask(CloudTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create cloud task'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_UPDATE_CLOUD) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> ottCloud) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Cloud task not found'));
      // Redacted IPC payloads omit credentials; start from the stored data so
      // omitted secrets survive an unrelated edit.
      CloudTaskData := Task.CloudTaskData;
      if not ParseCloudTaskData(RequestPayload, CloudTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing cloud-task update payload'));
      if (CloudTaskData.StorageType = cstS3) and
         not DeepSyncUnlock.HasFeature(dfS3Sync) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil,
          'S3 sync requires a Professional or Enterprise license'));
      if not TaskManager.UpdateCloudTask(TaskID, CloudTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update cloud task'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated cloud task not found'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_START) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if not TryParseTaskType(TOmniIPC.GetString(RequestPayload, 'taskType', ''), TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported task type'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal: TaskManager.StartLocalTask(TaskID);
        ottRemote: TaskManager.StartRemoteTask(TaskID);
        ottCloud: TaskManager.StartCloudTask(TaskID);
      end;
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found after start'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        if Task.Status <> otsRunning then
          Exit(TOmniIPC.BuildResponse(RequestID, False, Payload,
            'Task did not enter running state'));
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_STOP) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if not TryParseTaskType(TOmniIPC.GetString(RequestPayload, 'taskType', ''), TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported task type'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal: TaskManager.StopLocalTask(TaskID);
        ottRemote: TaskManager.StopRemoteTask(TaskID);
        ottCloud: TaskManager.StopCloudTask(TaskID);
      end;
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found after stop'));
      Payload := BuildTaskItem(Task, True);
      try
        RequestSnapshotRefresh;
        if Task.Status = otsRunning then
          Exit(TOmniIPC.BuildResponse(RequestID, False, Payload,
            'Task is still running'));
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_DELETE) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if not TryParseTaskType(TOmniIPC.GetString(RequestPayload, 'taskType', ''), TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported task type'));
      Task := TaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal:
          // DeleteLocalTask 返回 False 的两种含义：DB 删除失败，或后台同步线程
          // 仍在退出（此时删除会让旧线程在已释放对象上继续跑）。后者必须明说，
          // 调用方才知道可以重试，而不是误以为任务已经删掉
          if not TaskManager.DeleteLocalTask(TaskID) then
          begin
            if TaskManager.IsTaskRunning(TaskID) then
              Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task is still stopping; retry'))
            else
              Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete local task'));
          end;
        ottRemote:
          if not TaskManager.DeleteRemoteTask(TaskID) then
            Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete remote task'));
        ottCloud:
          if not TaskManager.DeleteCloudTask(TaskID) then
            Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete cloud task'));
      end;
      Payload := TJSONObject.Create;
      try
        Payload.AddPair('taskId', TaskID);
        Payload.AddPair('taskType', TaskTypeToString(TaskType));
        TOmniIPC.AddTaskListVersion(Payload, NextTaskListVersion(TaskType));
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_DEVICE_LIST) then
    begin
      ResetMachineSnapshotFailureBudget;
      Payload := BuildDevicePayload;
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_DEVICE_ADD) then
    begin
      EnsureTaskManager;
      if not ParseDevice(RequestPayload, Device) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing device payload'));
      try
        if not TaskManager.AddSyncthingDevice(Device) then
          Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to add device'));
      finally
        Device.Free;
      end;
      RequestSnapshotRefresh;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    if SameText(Action, OMNI_IPC_ACTION_DEVICE_REMOVE) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'deviceId', '');
      if TaskID = '' then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing device id'));
      if not TaskManager.RemoveSyncthingDevice(TaskID) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to remove device'));
      RequestSnapshotRefresh;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    if SameText(Action, OMNI_IPC_ACTION_SYNCTHING_GET_STATUS) then
    begin
      EnsureTaskManager;
      ResetMachineSnapshotFailureBudget;
      Payload := BuildSyncthingStatusPayload;
      try
        RequestSnapshotRefresh;
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SYNCTHING_WARMUP) then
    begin
      Queued := QueueTaskManagerWarmup;
      Payload := TJSONObject.Create;
      try
        if Queued then
          Payload.AddPair('status', TJSONString.Create('queued'))
        else
          Payload.AddPair('status', TJSONString.Create('coalesced'));
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_NETWORK_APPLY) then
    begin
      EnsureTaskManager;
      if not TaskManager.EnsureSyncthingProcessReady then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil,
          'Failed to apply network policy'));
      RequestSnapshotRefresh;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_START_ALL_IN_ORDER) then
    begin
      // 开机三步编排。StartAllTasksInOrder 只派发线程就返回（内部先等暖机收尾，
      // 再按 局域网→远程→网盘 顺序启动，每步有超时），不会占住管道服务器。
      EnsureTaskManager;
      TaskManager.StartAllTasksInOrder;
      // 与其它任务类 action 保持同一惯例：立刻补写快照，编排进度不必等自然刷新
      // （MASTER-006 §4.3）。
      RequestSnapshotRefresh;
      Payload := TJSONObject.Create;
      try
        Payload.AddPair('status', TJSONString.Create('queued'));
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    Result := TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported action: ' + Action);
  finally
    if HasTaskManagerAccess then
      ReleaseTaskManagerAccess;
    RequestObj.Free;
  end;
end;

end.
