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
    procedure NoteWorkerStarted;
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
    procedure NoteWorkerStarted;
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
    FCommandPipeName: string;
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
    class function CommandNeedsTaskManagerLock(const AAction: string): Boolean; static;
    function HandleCommand(const ARequestJSON: string): string;
    function BuildInfoPayload: TJSONObject;
    property SharedWakeEvent: TEvent read GetSharedWakeEvent;
  public
    constructor Create(AWarmupShutdownWaitMs: Cardinal = R3_WARMUP_SHUTDOWN_WAIT_MS;
      const APipeName: string = OMNI_PIPE_AGENT_COMMAND;
      const ADataPath: string = '');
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
  uDeepSyncUnlock,
  uAgentHostCodecs;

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
  UseIsolatedPath: Boolean;
begin
  if Assigned(FTaskManager) then
    Exit;

  FTaskManagerInitLock.Acquire;
  try
    if Assigned(FTaskManager) then
      Exit;

    UB := DeepBase.Manager.DeepBase;
    UseIsolatedPath := (FDataPath <> '') and
      ((not Assigned(UB)) or (not UB.IsInitialized) or
       (not SameText(NormalizeDirectoryPath(FDataPath),
                     NormalizeDirectoryPath(ResolveDataDirectory(UB.RootPath)))));
    // Avoid redundant UB.Initialize / SetConfig SQLite writes when DeepBase is
    // already initialized (e.g. by DeepSync.Agent.dpr) or when an isolated test
    // data directory is explicitly configured.
    if Assigned(UB) and (not UB.IsInitialized) and (not UseIsolatedPath) then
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
        if Trim(GetConfig('UI.Language', '')) = '' then
          SetConfig('UI.Language', Lang);
        if Trim(GetConfig('App.Language', '')) = '' then
          SetConfig('App.Language', Lang);
      end;
    end
    else if Assigned(UB) and UB.IsInitialized and (not UseIsolatedPath) and
            (Trim(UB.I18n.CurrentLanguage) = '') then
    begin
      Lang := Trim(GetConfig('App.Language', ''));
      if Lang = '' then
        Lang := Trim(GetConfig('UI.Language', ''));
      if Lang = '' then
        Lang := 'zh-CN';
      UB.I18n.CurrentLanguage := Lang;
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
      FTaskManager.SyncthingAPI.AutoStartEventListener := False;
    end;
    FTaskManager.OnLog := HandleTaskManagerLog;
    // Stay passive: do not auto-restore local tasks on startup.
    AddEvent('service', 'Agent runtime attached on demand', 0);
    RequestSnapshotRefresh;
  finally
    FTaskManagerInitLock.Release;
  end;
end;

constructor TAgentHost.Create(AWarmupShutdownWaitMs: Cardinal;
  const APipeName: string; const ADataPath: string);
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
  if Trim(ADataPath) <> '' then
    DataRoot := EnsureDataDirectory(ADataPath)
  else
    DataRoot := GetDeepBaseDataPath;
  FDataPath := DataRoot;
  if Trim(APipeName) <> '' then
    FCommandPipeName := Trim(APipeName)
  else
    FCommandPipeName := OMNI_PIPE_AGENT_COMMAND;
  FShared := TAgentHostSharedState.Create(DataRoot);
  FSnapshotStore := TAgentSnapshotStore.Create(DataRoot);
  FSnapshotThread := nil;
  FWarmupThread := nil;
  FMachineSnapshotFailureCount := 0;
  FMachineSnapshotAutoRefreshStopped := 0;
  FCommandServer := TNamedPipeJsonServer.Create(FCommandPipeName, HandleCommand);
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
  Result.AddPair('commandPipe', FCommandPipeName);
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

function TAgentHost.NextTaskListVersion(ATaskType: TOmniTaskType): TOmniAgentTaskListVersion;
begin
  AcquireTaskManagerAccess;
  try
    Result := Default(TOmniAgentTaskListVersion);
    Result.AgentInstanceID := FAgentInstanceID;
    Result.AgentStartedAt := FStartedAt;
    case ATaskType of
      ottLocal: begin Inc(FLocalTasksRevision); Result.Revision := FLocalTasksRevision; end;
      ottRemote: begin Inc(FRemoteTasksRevision); Result.Revision := FRemoteTasksRevision; end;
      ottCloud: begin Inc(FCloudTasksRevision); Result.Revision := FCloudTasksRevision; end;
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
begin
  Result := BuildTaskItemJson(ATask);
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
  if not Assigned(TaskManager) then
  begin
    Root.AddPair('installed', TJSONBool.Create(False));
    Root.AddPair('path', '');
    Root.AddPair('localDeviceId', '');
    Root.AddPair('detail', 'runtime not initialized');
    Root.AddPair('connected', TJSONBool.Create(False));
    Root.AddPair('running', TJSONBool.Create(False));
    Exit(Root);
  end;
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
  LocalPayload: TJSONObject;
  CloudPayload: TJSONObject;
  RemotePayload: TJSONObject;
  StatusPayload: TJSONObject;
  DevicePayload: TJSONObject;
  MachineSnapshotSucceeded: Boolean;
  StatusDetail: string;
  Mgr: TTaskManager;
begin
  WriteSnapshotPayload(askHeartbeat, BuildHeartbeatPayload);
  WriteSnapshotPayload(askEvents, BuildEventPollPayload(0));

  if StopRequested or (not Assigned(FShared)) or FShared.IsShuttingDown then
    Exit;
  if not Assigned(TaskManager) then
    Exit;

  // Capture task list payloads under a short lock only; run disk snapshot
  // writes and Syncthing process/HTTP probes outside TaskManagerAccessLock so
  // cold-start IPC write commands never block behind background refreshes.
  LocalPayload := nil;
  CloudPayload := nil;
  RemotePayload := nil;
  if not TryAcquireTaskManagerAccess(25) then
    Exit;
  try
    Mgr := TaskManager;
    if (not Assigned(Mgr)) or StopRequested or FShared.IsShuttingDown then
      Exit;
    LocalPayload := BuildTaskPayload(ottLocal, Mgr.GetLocalTasks);
    CloudPayload := BuildTaskPayload(ottCloud, Mgr.GetCloudTasks);
    if AIncludeHeavy then
      RemotePayload := BuildTaskPayload(ottRemote, Mgr.GetRemoteTasksSnapshot);
  finally
    ReleaseTaskManagerAccess;
  end;

  WriteSnapshotPayload(askLocalTasks, LocalPayload);
  WriteSnapshotPayload(askCloudTasks, CloudPayload);
  if not AIncludeHeavy then
    Exit;
  WriteSnapshotPayload(askRemoteTasks, RemotePayload);

  if StopRequested or FShared.IsShuttingDown or (not CanAutoRefreshMachineSnapshots) then
    Exit;

  StatusPayload := BuildSyncthingStatusPayload;
  StatusDetail := Trim(TOmniIPC.GetString(StatusPayload, 'detail', ''));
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

class function TAgentHost.CommandNeedsTaskManagerLock(const AAction: string): Boolean;
begin
  Result :=
    not SameText(AAction, OMNI_IPC_ACTION_PING) and
    not SameText(AAction, OMNI_IPC_ACTION_GET_INFO) and
    not SameText(AAction, OMNI_IPC_ACTION_STOP) and
    not SameText(AAction, OMNI_IPC_ACTION_AGENT_EVENTS_POLL) and
    not SameText(AAction, OMNI_IPC_ACTION_SYNCTHING_WARMUP) and
    not SameText(AAction, OMNI_IPC_ACTION_DEVICE_LIST) and
    not SameText(AAction, OMNI_IPC_ACTION_SYNCTHING_GET_STATUS);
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
      if Assigned(FShared) then
        FShared.BeginShutdown;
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
      CloudTaskData := Default(TCloudTaskData);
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
