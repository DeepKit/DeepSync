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
  uOmniIPC,
  uNamedPipeJsonTransport,
  uAgentSnapshotStore,
  uTaskManager,
  uSyncthingModels,
  uStoragePaths,
  uNewLocalTaskForm,
  uNewRemoteTaskForm,
  uNewCloudTaskForm,
  uCloudStorageInterface;

type
  TAgentEventItem = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: TDateTime;
    Level: Integer;
  end;

  TAgentHost = class
  private
    FCommandServer: TNamedPipeJsonServer;
    FStopRequested: Integer;
    FTaskManager: TTaskManager;
    FSnapshotStore: TAgentSnapshotStore;
    FSnapshotThread: TThread;
    FSnapshotWakeEvent: TEvent;
    FStartedAt: TDateTime;
    FTaskManagerWarmupInFlight: Integer;
    FTaskManagerInitLock: TCriticalSection;
    FTaskManagerAccessLock: TObject;
    FEventLock: TCriticalSection;
    FEventItems: TList<TAgentEventItem>;
    FNextEventSequence: Int64;
    FMachineSnapshotFailureCount: Integer;
    FMachineSnapshotAutoRefreshStopped: Integer;
    function GetStopRequested: Boolean;
    procedure RequestStop;
    procedure AcquireTaskManagerAccess;
    procedure ReleaseTaskManagerAccess;
    function TryAcquireTaskManagerAccess(ATimeoutMs: Cardinal): Boolean;
    procedure QueueTaskManagerWarmup;
    procedure StartSnapshotWriter;
    procedure StopSnapshotWriter;
    procedure RequestSnapshotRefresh;
    procedure AddEvent(const AEventName, AMessage: string; ALevel: Integer = 0);
    procedure HandleTaskManagerLog(Sender: TObject; const Message: string; Level: Integer);
    procedure HandleTaskManagerChanged(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskManagerProgress(Sender: TObject; Task: TOmniTask;
      Progress: Single; const CurrentFile: string);
    procedure ResetMachineSnapshotFailureBudget;
    function CanAutoRefreshMachineSnapshots: Boolean;
    procedure RecordMachineSnapshotAttempt(ASucceeded: Boolean);
    class function MachineSnapshotPayloadLooksHealthy(const AStatusPayload,
      ADevicePayload: TJSONObject): Boolean; static;
    procedure EnsureTaskManager;
    function BuildTaskItem(ATask: TOmniTask): TJSONObject;
    function BuildTaskPayload(const ATasks: TArray<TOmniTask>): TJSONObject;
    function BuildDevicePayload: TJSONObject;
    function BuildSyncthingStatusPayload: TJSONObject;
    function BuildEventPollPayload(ASinceSequence: Int64): TJSONObject;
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
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    property StopRequested: Boolean read GetStopRequested;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.DateUtils,
  DeepBase.Manager,
  DeepBase.Config,
  uLogger;

constructor TAgentHost.Create;
var
  DataRoot: string;
begin
  inherited Create;
  FStopRequested := 0;
  FStartedAt := Now;
  FTaskManager := nil;
  DataRoot := GetDeepBaseDataPath;
  FSnapshotStore := TAgentSnapshotStore.Create(DataRoot);
  FSnapshotThread := nil;
  FSnapshotWakeEvent := TEvent.Create(nil, True, False, '');
  FTaskManagerInitLock := TCriticalSection.Create;
  FTaskManagerWarmupInFlight := 0;
  FTaskManagerAccessLock := TObject.Create;
  FEventLock := TCriticalSection.Create;
  FEventItems := TList<TAgentEventItem>.Create;
  FNextEventSequence := 1;
  FMachineSnapshotFailureCount := 0;
  FMachineSnapshotAutoRefreshStopped := 0;
  FCommandServer := TNamedPipeJsonServer.Create(OMNI_PIPE_AGENT_COMMAND, HandleCommand);
end;

destructor TAgentHost.Destroy;
begin
  Stop;
  if Assigned(FTaskManager) then
    FTaskManager.BeginShutdown;
  FreeAndNil(FTaskManager);
  FreeAndNil(FTaskManagerAccessLock);
  FreeAndNil(FTaskManagerInitLock);
  FreeAndNil(FSnapshotWakeEvent);
  FreeAndNil(FSnapshotStore);
  FreeAndNil(FSnapshotThread);
  FreeAndNil(FCommandServer);
  FreeAndNil(FEventItems);
  FreeAndNil(FEventLock);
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
  if Assigned(FSnapshotWakeEvent) then
    FSnapshotWakeEvent.SetEvent;
end;

procedure TAgentHost.AcquireTaskManagerAccess;
begin
  if Assigned(FTaskManagerAccessLock) then
    TMonitor.Enter(FTaskManagerAccessLock);
end;

procedure TAgentHost.ReleaseTaskManagerAccess;
begin
  if Assigned(FTaskManagerAccessLock) then
    TMonitor.Exit(FTaskManagerAccessLock);
end;

function TAgentHost.TryAcquireTaskManagerAccess(ATimeoutMs: Cardinal): Boolean;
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

procedure TAgentHost.QueueTaskManagerWarmup;
var
  Worker: TThread;
begin
  ResetMachineSnapshotFailureBudget;
  if TInterlocked.CompareExchange(FTaskManagerWarmupInFlight, 1, 0) <> 0 then
    Exit;

  Worker := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        AcquireTaskManagerAccess;
        try
          EnsureTaskManager;
          if Assigned(FTaskManager) then
            FTaskManager.WarmupSyncthing;
        finally
          ReleaseTaskManagerAccess;
        end;
        RequestSnapshotRefresh;
      except
        on E: Exception do
        begin
          try
            Logger.LogError('AgentWarmup', E.ClassName + ': ' + E.Message);
          except
          end;
        end;
      end;
      TInterlocked.Exchange(FTaskManagerWarmupInFlight, 0);
    end);
  Worker.FreeOnTerminate := True;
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

        if Assigned(FSnapshotWakeEvent) then
        begin
          if FSnapshotWakeEvent.WaitFor(WAIT_SLICE_MS) = wrSignaled then
          begin
            FSnapshotWakeEvent.ResetEvent;
            LastLightTick := 0;
            LastHeavyTick := 0;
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

  if Assigned(FSnapshotWakeEvent) then
    FSnapshotWakeEvent.SetEvent;
  try
    FSnapshotThread.WaitFor;
  except
  end;
  FreeAndNil(FSnapshotThread);
end;

procedure TAgentHost.RequestSnapshotRefresh;
begin
  if Assigned(FSnapshotWakeEvent) then
    FSnapshotWakeEvent.SetEvent;
end;

procedure TAgentHost.AddEvent(const AEventName, AMessage: string; ALevel: Integer);
var
  Item: TAgentEventItem;
begin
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

procedure TAgentHost.HandleTaskManagerLog(Sender: TObject; const Message: string;
  Level: Integer);
begin
  AddEvent('log', Message, Level);
end;

procedure TAgentHost.HandleTaskManagerChanged(Sender: TObject; Task: TOmniTask);
begin
  RequestSnapshotRefresh;
end;

procedure TAgentHost.HandleTaskManagerProgress(Sender: TObject; Task: TOmniTask;
  Progress: Single; const CurrentFile: string);
begin
  // The snapshot writer already runs on a cadence. Avoid waking it for every
  // progress callback, which can flood IPC/UI refresh during active syncs.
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

function TAgentHost.BuildInfoPayload: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('role', 'agent');
  Result.AddPair('version', '1.1.1-dev');
  {$IFDEF MSWINDOWS}
  Result.AddPair('pid', TJSONNumber.Create(GetCurrentProcessId));
  {$ENDIF}
  Result.AddPair('startedAt', DateToISO8601(FStartedAt, True));
  Result.AddPair('commandPipe', OMNI_PIPE_AGENT_COMMAND);
  Result.AddPair('eventPipe', OMNI_PIPE_AGENT_EVENTS);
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

  FEventLock.Acquire;
  try
    for EventItem in FEventItems do
      if EventItem.Sequence > ASinceSequence then
      begin
        Entry := TJSONObject.Create;
        Entry.AddPair('sequence', TJSONNumber.Create(EventItem.Sequence));
        Entry.AddPair('event', EventItem.EventName);
        Entry.AddPair('message', EventItem.Message);
        Entry.AddPair('loggedAt', DateToISO8601(EventItem.LoggedAt, True));
        Entry.AddPair('level', TJSONNumber.Create(EventItem.Level));
        Items.AddElement(Entry);
      end;
  finally
    FEventLock.Release;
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

function TAgentHost.BuildTaskItem(ATask: TOmniTask): TJSONObject;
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
        Result.AddPair('accessToken', ATask.CloudTaskData.AccessToken);
        Result.AddPair('refreshToken', ATask.CloudTaskData.RefreshToken);
        Result.AddPair('tokenExpiresAtIso',
          DateToISO8601(ATask.CloudTaskData.TokenExpiresAt, True));
        Result.AddPair('domainId', ATask.CloudTaskData.DomainId);
        Result.AddPair('s3AccessKey', ATask.CloudTaskData.S3AccessKey);
        Result.AddPair('s3SecretKey', ATask.CloudTaskData.S3SecretKey);
        Result.AddPair('s3Endpoint', ATask.CloudTaskData.S3Endpoint);
        Result.AddPair('s3Region', ATask.CloudTaskData.S3Region);
        Result.AddPair('oneDriveClientId', ATask.CloudTaskData.OneDriveClientId);
        Result.AddPair('oneDriveRedirectUri', ATask.CloudTaskData.OneDriveRedirectUri);
        Result.AddPair('googleDriveClientSecret', ATask.CloudTaskData.GoogleDriveClientSecret);
        Result.AddPair('googleDriveRedirectUri', ATask.CloudTaskData.GoogleDriveRedirectUri);
        Result.AddPair('baiduPanAppKey', ATask.CloudTaskData.BaiduPanAppKey);
        Result.AddPair('baiduPanSecretKey', ATask.CloudTaskData.BaiduPanSecretKey);
        Result.AddPair('baiduPanRemotePath', ATask.CloudTaskData.BaiduPanRemotePath);
      end;
  end;
end;

function TAgentHost.BuildTaskPayload(const ATasks: TArray<TOmniTask>): TJSONObject;
var
  Root: TJSONObject;
  Items: TJSONArray;
  Task: TOmniTask;
begin
  Root := TJSONObject.Create;
  Items := TJSONArray.Create;
  Root.AddPair('items', Items);

  for Task in ATasks do
    if Assigned(Task) then
      Items.AddElement(BuildTaskItem(Task));

  Root.AddPair('count', TJSONNumber.Create(Items.Count));
  Result := Root;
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
  if not Assigned(FTaskManager) then
  begin
    Root.AddPair('count', TJSONNumber.Create(0));
    Exit(Root);
  end;

  Devices := FTaskManager.GetSyncthingDeviceSnapshot;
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
  Root.AddPair('installed', TJSONBool.Create(FTaskManager.IsSyncthingInstalled));
  Root.AddPair('path', FTaskManager.GetSyncthingPath);
  Root.AddPair('localDeviceId', FTaskManager.GetSyncthingLocalDeviceID);
  Root.AddPair('detail', FTaskManager.GetSyncthingStatusDetail);
  Root.AddPair('connected', TJSONBool.Create(
    Assigned(FTaskManager.SyncthingAPI) and FTaskManager.SyncthingAPI.Connected));
  Root.AddPair('running', TJSONBool.Create(FTaskManager.IsSyncthingProcessRunning));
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

  if not Assigned(FTaskManager) then
    Exit;
  if not TryAcquireTaskManagerAccess(25) then
    Exit;
  try
    if not Assigned(FTaskManager) then
      Exit;

    WriteSnapshotPayload(askLocalTasks, BuildTaskPayload(FTaskManager.GetLocalTasks));
    WriteSnapshotPayload(askCloudTasks, BuildTaskPayload(FTaskManager.GetCloudTasks));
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
           (not (Assigned(FTaskManager.SyncthingAPI) and
                 FTaskManager.SyncthingAPI.Connected)) then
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
      WriteSnapshotPayload(askRemoteTasks, BuildTaskPayload(FTaskManager.GetRemoteTasksSnapshot));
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
  AData.AccessToken := TOmniIPC.GetString(APayload, 'accessToken', '');
  AData.RefreshToken := TOmniIPC.GetString(APayload, 'refreshToken', '');
  if not TryISO8601ToDate(TOmniIPC.GetString(APayload, 'tokenExpiresAtIso', ''), AData.TokenExpiresAt, True) then
    AData.TokenExpiresAt := APayload.GetValue<Double>('tokenExpiresAt', 0);

  AData.S3AccessKey := TOmniIPC.GetString(APayload, 's3AccessKey', '');
  AData.S3SecretKey := TOmniIPC.GetString(APayload, 's3SecretKey', '');
  AData.S3Endpoint := TOmniIPC.GetString(APayload, 's3Endpoint', '');
  AData.S3Region := TOmniIPC.GetString(APayload, 's3Region', '');

  AData.OneDriveClientId := TOmniIPC.GetString(APayload, 'oneDriveClientId', '');
  AData.OneDriveRedirectUri := TOmniIPC.GetString(APayload, 'oneDriveRedirectUri', '');
  AData.GoogleDriveClientSecret := TOmniIPC.GetString(APayload, 'googleDriveClientSecret', '');
  AData.GoogleDriveRedirectUri := TOmniIPC.GetString(APayload, 'googleDriveRedirectUri', '');
  AData.BaiduPanAppKey := TOmniIPC.GetString(APayload, 'baiduPanAppKey', '');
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
      if Assigned(FTaskManager) then
        FTaskManager.BeginShutdown;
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

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_LOCAL) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(FTaskManager.GetLocalTasks);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_REMOTE) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(FTaskManager.GetRemoteTasksSnapshot);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_LIST_CLOUD) then
    begin
      EnsureTaskManager;
      Payload := BuildTaskPayload(FTaskManager.GetCloudTasks);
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
      Task := FTaskManager.AddLocalTask(LocalTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create local task'));
      Payload := BuildTaskItem(Task);
      try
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
      if not FTaskManager.UpdateLocalTask(TaskID, LocalTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update local task'));
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated local task not found'));
      Payload := BuildTaskItem(Task);
      try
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
      Task := FTaskManager.AddRemoteTask(RemoteTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create remote task'));
      Payload := BuildTaskItem(Task);
      try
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
      if not FTaskManager.UpdateRemoteTask(TaskID, RemoteTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update remote task'));
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated remote task not found'));
      Payload := BuildTaskItem(Task);
      try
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
      Task := FTaskManager.AddCloudTask(CloudTaskData);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to create cloud task'));
      Payload := BuildTaskItem(Task);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_TASK_UPDATE_CLOUD) then
    begin
      EnsureTaskManager;
      TaskID := TOmniIPC.GetString(RequestPayload, 'taskId', '');
      if (TaskID = '') or not ParseCloudTaskData(RequestPayload, CloudTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Missing cloud-task update payload'));
      if not FTaskManager.UpdateCloudTask(TaskID, CloudTaskData) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to update cloud task'));
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Updated cloud task not found'));
      Payload := BuildTaskItem(Task);
      try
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
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal: FTaskManager.StartLocalTask(TaskID);
        ottRemote: FTaskManager.StartRemoteTask(TaskID);
        ottCloud: FTaskManager.StartCloudTask(TaskID);
      end;
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found after start'));
      Payload := BuildTaskItem(Task);
      try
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
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal: FTaskManager.StopLocalTask(TaskID);
        ottRemote: FTaskManager.StopRemoteTask(TaskID);
        ottCloud: FTaskManager.StopCloudTask(TaskID);
      end;
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found after stop'));
      Payload := BuildTaskItem(Task);
      try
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
      Task := FTaskManager.GetTaskByID(TaskID);
      if not Assigned(Task) or (Task.TaskType <> TaskType) then
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Task not found'));
      case TaskType of
        ottLocal:
          if not FTaskManager.DeleteLocalTask(TaskID) then
            Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete local task'));
        ottRemote:
          if not FTaskManager.DeleteRemoteTask(TaskID) then
            Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete remote task'));
        ottCloud:
          if not FTaskManager.DeleteCloudTask(TaskID) then
            Exit(TOmniIPC.BuildResponse(RequestID, False, nil, 'Failed to delete cloud task'));
      end;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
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
        if not FTaskManager.AddSyncthingDevice(Device) then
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
      if not FTaskManager.RemoveSyncthingDevice(TaskID) then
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
      QueueTaskManagerWarmup;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    Result := TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported action: ' + Action);
  finally
    if HasTaskManagerAccess then
      ReleaseTaskManagerAccess;
    RequestObj.Free;
  end;
end;

end.
