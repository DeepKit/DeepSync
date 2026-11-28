unit uAgentSnapshotStore;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  FireDAC.Stan.Param,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  FireDAC.Phys.SQLiteWrapper.Stat,
  System.SyncObjs,
  DeepBase.DB.DoQry,
  uCloudStorageInterface,
  uTaskContracts,
  uTaskManager,
  uSyncthingModels,
  uAgentSupervisor;

const
  AGENT_SNAPSHOT_HEARTBEAT_MAX_AGE_MS = 15000;
  AGENT_SNAPSHOT_LOCK_RETRY_COUNT = 6;
  AGENT_SNAPSHOT_LOCK_RETRY_DELAY_MS = 75;

type
  TAgentSnapshotKind = (
    askHeartbeat,
    askLocalTasks,
    askRemoteTasks,
    askCloudTasks,
    askDevices,
    askSyncthingStatus,
    askEvents
  );

  TAgentSnapshotBatch = record
    AgentReady: Boolean;
    HeartbeatInfo: string;
    HeartbeatUpdatedAt: TDateTime;
    HeartbeatFresh: Boolean;
    AgentInstanceID: string;
    AgentStartedAt: TDateTime;
    LocalTasksLoaded: Boolean;
    LocalTasksUpdatedAt: TDateTime;
    LocalTasks: TObjectList<TOmniTask>;
    LocalTasksVersion: Int64;
    RemoteTasksLoaded: Boolean;
    RemoteTasksUpdatedAt: TDateTime;
    RemoteTasks: TObjectList<TOmniTask>;
    RemoteTasksVersion: Int64;
    CloudTasksLoaded: Boolean;
    CloudTasksUpdatedAt: TDateTime;
    CloudTasks: TObjectList<TOmniTask>;
    CloudTasksVersion: Int64;
    DevicesLoaded: Boolean;
    DevicesUpdatedAt: TDateTime;
    Devices: TObjectList<TSTDevice>;
    StatusLoaded: Boolean;
    StatusUpdatedAt: TDateTime;
    Status: TOmniAgentSyncthingStatus;
    EventsLoaded: Boolean;
    EventsUpdatedAt: TDateTime;
    Events: TArray<TOmniAgentEvent>;
  end;

  TAgentSnapshotStore = class
  private
    FDatabasePath: string;
    FWriteLock: TCriticalSection;
    FWriteConnection: TFDConnection;
    class function KindToName(AKind: TAgentSnapshotKind): string; static;
    function CreateConnection(AForWrite: Boolean): TFDConnection;
    procedure EnsureSchema(AConnection: TFDConnection);
    function TryReadSnapshotInternal(AConnection: TFDConnection;
      AKind: TAgentSnapshotKind; out APayload: TJSONObject;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadSnapshotInternal(AKind: TAgentSnapshotKind;
      out APayload: TJSONObject; out AUpdatedAt: TDateTime): Boolean; overload;
    class function TryParseIsoDateTime(const AValue: string;
      out ADateTime: TDateTime): Boolean; static;
    class function ParseTaskType(const AValue: string): TOmniTaskType; static;
    class function ParseTaskStatus(const AValue: string): TOmniTaskStatus; static;
    class function ParseConnectionState(const AValue: string): TSTConnectionState; static;
    class function ParseCloudDirection(const AValue: string): TCloudTaskDirection; static;
    class function ParseCloudConflictStrategy(
      const AValue: string): TCloudConflictStrategy; static;
    class procedure FillTaskFromJSON(ATask: TOmniTask; AItem: TJSONObject); static;
    class function BuildTaskListFromPayload(
      APayload: TJSONObject): TObjectList<TOmniTask>; static;
    class procedure FillDeviceFromJSON(ADevice: TSTDevice; AItem: TJSONObject); static;
    class function BuildDeviceListFromPayload(
      APayload: TJSONObject): TObjectList<TSTDevice>; static;
    class function BuildAgentInfoSummary(APayload: TJSONObject): string; static;
    class function BuildAgentEventsFromPayload(APayload: TJSONObject;
      ASinceSequence: Int64): TArray<TOmniAgentEvent>; static;
    class function TryParseSyncthingStatusPayload(APayload: TJSONObject;
      out AStatus: TOmniAgentSyncthingStatus): Boolean; static;
  public
    constructor Create(const ADataRoot: string = '');
    destructor Destroy; override;
    // 供 UI 快照兜底路径复用：runtimePhase 的字符串契约只有这一份解析实现
    class function ParseRuntimePhase(const AValue: string): TOmniTaskRuntimePhase; static;
    class function IsLockError(const AMessage: string): Boolean; static;
    function GetDatabasePath: string;
    function GetWriteConnection: TFDConnection;
    function WriteSnapshot(AKind: TAgentSnapshotKind;
      APayload: TJSONObject): Boolean; overload;
    function WriteSnapshotJSON(AKind: TAgentSnapshotKind;
      const APayloadJSON: string): Boolean; overload;
    class procedure ReleaseBatch(var ABatch: TAgentSnapshotBatch); static;
    function TryReadBatch(ASinceSequence: Int64; AIncludeCloud,
      AIncludeEvents: Boolean; out ABatch: TAgentSnapshotBatch): Boolean;
    function TryReadHeartbeat(out AInfoSummary: string;
      out AUpdatedAt: TDateTime): Boolean;
    function IsHeartbeatFresh(
      AMaxAgeMs: Cardinal = AGENT_SNAPSHOT_HEARTBEAT_MAX_AGE_MS): Boolean;
    function TryReadLocalTasks(out ATasks: TObjectList<TOmniTask>;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadLocalTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryReadRemoteTasks(out ATasks: TObjectList<TOmniTask>;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadRemoteTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryReadCloudTasks(out ATasks: TObjectList<TOmniTask>;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadCloudTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryReadDevices(out ADevices: TObjectList<TSTDevice>;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadDevices(out ADevices: TObjectList<TSTDevice>): Boolean; overload;
    function TryReadSyncthingStatus(out AStatus: TOmniAgentSyncthingStatus;
      out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadSyncthingStatus(
      out AStatus: TOmniAgentSyncthingStatus): Boolean; overload;
    function TryReadEventsSince(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>; out AUpdatedAt: TDateTime): Boolean; overload;
    function TryReadEventsSince(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>): Boolean; overload;
  end;

implementation

uses
  uStoragePaths,
  uOmniIPC;

{ TAgentSnapshotStore }

constructor TAgentSnapshotStore.Create(const ADataRoot: string);
var
  DataRoot: string;
begin
  inherited Create;
  if Trim(ADataRoot) <> '' then
    DataRoot := EnsureDataDirectory(ADataRoot)
  else
    DataRoot := GetDeepBaseDataPath;
  FDatabasePath := TPath.Combine(DataRoot, 'agent_snapshot.db');
  FWriteLock := TCriticalSection.Create;
  FWriteConnection := nil;
end;

destructor TAgentSnapshotStore.Destroy;
begin
  FreeAndNil(FWriteConnection);
  FreeAndNil(FWriteLock);
  inherited Destroy;
end;

function TAgentSnapshotStore.GetWriteConnection: TFDConnection;
begin
  FWriteLock.Enter;
  try
    if Assigned(FWriteConnection) and not FWriteConnection.Connected then
      FreeAndNil(FWriteConnection);
    if not Assigned(FWriteConnection) then
    begin
      try
        FWriteConnection := CreateConnection(True);
      except
        on E: Exception do
        begin
          if not IsLockError(E.Message) then
            raise;
          // 首连即遇锁竞争：短暂退避后重试一次，仍失败则交给调用方重试循环
          TThread.Sleep(AGENT_SNAPSHOT_LOCK_RETRY_DELAY_MS);
          FWriteConnection := CreateConnection(True);
        end;
      end;
    end;
    Result := FWriteConnection;
  finally
    FWriteLock.Leave;
  end;
end;

function TAgentSnapshotStore.GetDatabasePath: string;
begin
  Result := FDatabasePath;
end;

class function TAgentSnapshotStore.KindToName(AKind: TAgentSnapshotKind): string;
begin
  case AKind of
    askHeartbeat:
      Result := 'heartbeat';
    askLocalTasks:
      Result := 'local_tasks';
    askRemoteTasks:
      Result := 'remote_tasks';
    askCloudTasks:
      Result := 'cloud_tasks';
    askDevices:
      Result := 'devices';
    askSyncthingStatus:
      Result := 'syncthing_status';
    askEvents:
      Result := 'events';
  else
    Result := 'unknown';
  end;
end;

function TAgentSnapshotStore.CreateConnection(AForWrite: Boolean): TFDConnection;
begin
  // DeepBase DoQry defaults to GDirectSQLAllowed=False, requiring all SQL
  // to be whitelisted in a Queries table. The snapshot store uses inline SQL
  // and does not maintain a Queries table, so enable direct SQL mode.
  UniDbSetDirectSQLAllowed(True);
  Result := TFDConnection.Create(nil);
  Result.DriverName := 'SQLite';
  Result.Params.Values['Database'] := FDatabasePath;
  // FireDAC defaults: LockingMode=Exclusive, JournalMode=Delete.
  // Override at the connection-param level so FireDAC's internal SetPragma
  // uses these values instead of its defaults.  Normal locking + WAL is
  // required for multi-process coexistence (UI + Agent).
  Result.Params.Values['LockingMode'] := 'Normal';
  Result.Params.Values['JournalMode'] := 'WAL';
  Result.Params.Values['Synchronous'] := 'Normal';
  Result.Params.Values['BusyTimeout'] := '10000';
  if not AForWrite then
    Result.Params.Values['OpenMode'] := 'ReadOnly';
  Result.LoginPrompt := False;
  Result.Connected := True;

  if AForWrite then
  begin
    Result.ExecSQL('PRAGMA temp_store = MEMORY');
    EnsureSchema(Result);
  end
  else
    Result.ExecSQL('PRAGMA query_only = ON');

  // DeepBase.DoQry prepared-statement pooling is a process-wide toggle.
// uSyncDatabase.Connect previously disabled it globally, which broke
// UniDbExec / UniDbSelect here.  Ensure pooling stays enabled for the
// lifetime of this process — do NOT call UniDbClearPreparedStatements
// here as it would race with other threads that hold valid pooled defs.
end;

procedure TAgentSnapshotStore.EnsureSchema(AConnection: TFDConnection);
begin
  if not Assigned(AConnection) then
    Exit;

  AConnection.ExecSQL(
    'CREATE TABLE IF NOT EXISTS agent_snapshots (' +
    '  kind TEXT PRIMARY KEY,' +
    '  payload_json TEXT NOT NULL,' +
    '  updated_at_utc TEXT NOT NULL' +
    ')');
end;

function TAgentSnapshotStore.WriteSnapshot(AKind: TAgentSnapshotKind;
  APayload: TJSONObject): Boolean;
begin
  Result := Assigned(APayload) and
    WriteSnapshotJSON(AKind, APayload.ToJSON);
end;

function TAgentSnapshotStore.WriteSnapshotJSON(AKind: TAgentSnapshotKind;
  const APayloadJSON: string): Boolean;
var
  Attempt: Integer;
  Query: TFDQuery;
begin
  Result := False;
  for Attempt := 1 to AGENT_SNAPSHOT_LOCK_RETRY_COUNT do
  begin
    Query := nil;
    FWriteLock.Enter;
    try
      try
        Query := TFDQuery.Create(nil);
        Query.Connection := GetWriteConnection;
        Query.SQL.Text :=
          'REPLACE INTO agent_snapshots(kind, payload_json, updated_at_utc) ' +
          'VALUES (:kind, :payload_json, :updated_at_utc)';
        Query.ParamByName('kind').AsString := KindToName(AKind);
        Query.ParamByName('payload_json').AsString := APayloadJSON;
        Query.ParamByName('updated_at_utc').AsString := DateToISO8601(Now, True);
        Query.ExecSQL;
        Result := True;
        Exit;
      except
        on E: Exception do
        begin
          if not IsLockError(E.Message) then
          begin
            FreeAndNil(FWriteConnection);
            raise;
          end;
          // 持久连接上的锁错误不能靠重开连接解决；短暂退避后复用同一连接重试
          if Attempt >= AGENT_SNAPSHOT_LOCK_RETRY_COUNT then
            raise;
        end;
      end;
    finally
      Query.Free;
      FWriteLock.Leave;
    end;
    TThread.Sleep(AGENT_SNAPSHOT_LOCK_RETRY_DELAY_MS * Attempt);
  end;
end;

class function TAgentSnapshotStore.IsLockError(const AMessage: string): Boolean;
var
  Normalized: string;
begin
  Normalized := LowerCase(Trim(AMessage));
  Result := (Pos('locked', Normalized) > 0) or
    (Pos('busy', Normalized) > 0);
end;

function TAgentSnapshotStore.TryReadSnapshotInternal(AConnection: TFDConnection;
  AKind: TAgentSnapshotKind; out APayload: TJSONObject;
  out AUpdatedAt: TDateTime): Boolean;
var
  Query: TFDQuery;
  PayloadText: string;
begin
  Result := False;
  APayload := nil;
  AUpdatedAt := 0;
  if not Assigned(AConnection) then
    Exit(False);

  // 裸 TFDQuery 读取：不经过 DeepBase DoQry。DoQry 的预编译语句池与
  // GDirectSQLAllowed 是进程级全局状态，被快照线程与同步引擎线程并发访问会
  // 破坏内存（实测进程级 Runtime error 216，崩溃点落在 RTL 异常收尾）。
  Query := nil;
  try
    Query := TFDQuery.Create(nil);
    Query.Connection := AConnection;
    Query.SQL.Text :=
      'SELECT payload_json, updated_at_utc FROM agent_snapshots WHERE kind = :kind';
    Query.ParamByName('kind').AsString := KindToName(AKind);
    Query.Open;

    if Query.IsEmpty then
      Exit(False);

    PayloadText := Trim(Query.FieldByName('payload_json').AsString);
    if PayloadText = '' then
      Exit(False);
    if not TOmniIPC.TryParseObject(PayloadText, APayload) then
      Exit(False);

    TryParseIsoDateTime(Trim(Query.FieldByName('updated_at_utc').AsString), AUpdatedAt);
    Result := Assigned(APayload);
  finally
    if not Result and Assigned(APayload) then
      APayload.Free;
    Query.Free;
  end;
end;

function TAgentSnapshotStore.TryReadSnapshotInternal(AKind: TAgentSnapshotKind;
  out APayload: TJSONObject; out AUpdatedAt: TDateTime): Boolean;
var
  Attempt: Integer;
  Connection: TFDConnection;
begin
  Result := False;
  APayload := nil;
  AUpdatedAt := 0;
  if not TFile.Exists(FDatabasePath) then
    Exit(False);

  for Attempt := 1 to AGENT_SNAPSHOT_LOCK_RETRY_COUNT do
  begin
    Connection := nil;
    try
      try
        Connection := CreateConnection(False);
        Exit(TryReadSnapshotInternal(Connection, AKind, APayload, AUpdatedAt));
      except
        on E: Exception do
        begin
          if (Attempt >= AGENT_SNAPSHOT_LOCK_RETRY_COUNT) or
             (not IsLockError(E.Message)) then
            raise;
          TThread.Sleep(AGENT_SNAPSHOT_LOCK_RETRY_DELAY_MS * Attempt);
        end;
      end;
    finally
      Connection.Free;
    end;
  end;
end;

class procedure TAgentSnapshotStore.ReleaseBatch(var ABatch: TAgentSnapshotBatch);
begin
  ABatch.LocalTasks.Free;
  ABatch.RemoteTasks.Free;
  ABatch.CloudTasks.Free;
  ABatch.Devices.Free;
  ABatch.AgentReady := False;
  ABatch.HeartbeatInfo := '';
  ABatch.HeartbeatUpdatedAt := 0;
  ABatch.HeartbeatFresh := False;
  ABatch.AgentInstanceID := '';
  ABatch.AgentStartedAt := 0;
  ABatch.LocalTasksLoaded := False;
  ABatch.LocalTasksUpdatedAt := 0;
  ABatch.LocalTasks := nil;
  ABatch.LocalTasksVersion := 0;
  ABatch.RemoteTasksLoaded := False;
  ABatch.RemoteTasksUpdatedAt := 0;
  ABatch.RemoteTasks := nil;
  ABatch.RemoteTasksVersion := 0;
  ABatch.CloudTasksLoaded := False;
  ABatch.CloudTasksUpdatedAt := 0;
  ABatch.CloudTasks := nil;
  ABatch.CloudTasksVersion := 0;
  ABatch.DevicesLoaded := False;
  ABatch.DevicesUpdatedAt := 0;
  ABatch.Devices := nil;
  ABatch.StatusLoaded := False;
  ABatch.StatusUpdatedAt := 0;
  ABatch.Status := Default(TOmniAgentSyncthingStatus);
  ABatch.EventsLoaded := False;
  ABatch.EventsUpdatedAt := 0;
  SetLength(ABatch.Events, 0);
end;

function TAgentSnapshotStore.TryReadBatch(ASinceSequence: Int64; AIncludeCloud,
  AIncludeEvents: Boolean; out ABatch: TAgentSnapshotBatch): Boolean;
var
  Attempt: Integer;
  Connection: TFDConnection;
  Payload: TJSONObject;
  Version: TOmniAgentTaskListVersion;
  HeartbeatAgeMs: Int64;
begin
  ABatch := Default(TAgentSnapshotBatch);
  Result := False;
  if not TFile.Exists(FDatabasePath) then
    Exit(False);

  for Attempt := 1 to AGENT_SNAPSHOT_LOCK_RETRY_COUNT do
  begin
    Connection := nil;
    try
      try
        Connection := CreateConnection(False);

        Payload := nil;
        if TryReadSnapshotInternal(Connection, askHeartbeat, Payload,
          ABatch.HeartbeatUpdatedAt) then
        try
          ABatch.HeartbeatInfo := BuildAgentInfoSummary(Payload);
          if TOmniIPC.TryParseTaskListVersion(Payload, Version) then
          begin
            ABatch.AgentInstanceID := Version.AgentInstanceID;
            ABatch.AgentStartedAt := Version.AgentStartedAt;
          end;
          HeartbeatAgeMs := MilliSecondsBetween(Now, ABatch.HeartbeatUpdatedAt);
          ABatch.HeartbeatFresh := (ABatch.HeartbeatUpdatedAt > 0) and
            (HeartbeatAgeMs >= 0) and
            (HeartbeatAgeMs <= AGENT_SNAPSHOT_HEARTBEAT_MAX_AGE_MS);
          ABatch.AgentReady := ABatch.HeartbeatFresh and (ABatch.HeartbeatInfo <> '');
        finally
          Payload.Free;
        end;

        Payload := nil;
        if TryReadSnapshotInternal(Connection, askSyncthingStatus, Payload,
          ABatch.StatusUpdatedAt) then
        try
          ABatch.StatusLoaded := TryParseSyncthingStatusPayload(Payload, ABatch.Status);
        finally
          Payload.Free;
        end;

        Payload := nil;
        if TryReadSnapshotInternal(Connection, askDevices, Payload,
          ABatch.DevicesUpdatedAt) then
        try
          ABatch.Devices := BuildDeviceListFromPayload(Payload);
          ABatch.DevicesLoaded := Assigned(ABatch.Devices);
        finally
          Payload.Free;
        end;

        Payload := nil;
        if TryReadSnapshotInternal(Connection, askLocalTasks, Payload,
          ABatch.LocalTasksUpdatedAt) then
        try
          ABatch.LocalTasks := BuildTaskListFromPayload(Payload);
          ABatch.LocalTasksLoaded := Assigned(ABatch.LocalTasks);
          if TOmniIPC.TryParseTaskListVersion(Payload, Version) then
            ABatch.LocalTasksVersion := Version.Revision;
        finally
          Payload.Free;
        end;

        Payload := nil;
        if TryReadSnapshotInternal(Connection, askRemoteTasks, Payload,
          ABatch.RemoteTasksUpdatedAt) then
        try
          ABatch.RemoteTasks := BuildTaskListFromPayload(Payload);
          ABatch.RemoteTasksLoaded := Assigned(ABatch.RemoteTasks);
          if TOmniIPC.TryParseTaskListVersion(Payload, Version) then
            ABatch.RemoteTasksVersion := Version.Revision;
        finally
          Payload.Free;
        end;

        if AIncludeCloud then
        begin
          Payload := nil;
          if TryReadSnapshotInternal(Connection, askCloudTasks, Payload,
            ABatch.CloudTasksUpdatedAt) then
          try
            ABatch.CloudTasks := BuildTaskListFromPayload(Payload);
            ABatch.CloudTasksLoaded := Assigned(ABatch.CloudTasks);
            if TOmniIPC.TryParseTaskListVersion(Payload, Version) then
              ABatch.CloudTasksVersion := Version.Revision;
          finally
            Payload.Free;
          end;
        end;

        if AIncludeEvents then
        begin
          Payload := nil;
          if TryReadSnapshotInternal(Connection, askEvents, Payload,
            ABatch.EventsUpdatedAt) then
          try
            ABatch.Events := BuildAgentEventsFromPayload(Payload, ASinceSequence);
            ABatch.EventsLoaded := True;
          finally
            Payload.Free;
          end;
        end;

        Exit(ABatch.AgentReady or ABatch.StatusLoaded or ABatch.DevicesLoaded or
          ABatch.LocalTasksLoaded or ABatch.RemoteTasksLoaded or
          ABatch.CloudTasksLoaded or ABatch.EventsLoaded);
      except
        on E: Exception do
        begin
          ReleaseBatch(ABatch);
          if (Attempt >= AGENT_SNAPSHOT_LOCK_RETRY_COUNT) or
             (not IsLockError(E.Message)) then
            raise;
          TThread.Sleep(AGENT_SNAPSHOT_LOCK_RETRY_DELAY_MS * Attempt);
        end;
      end;
    finally
      Connection.Free;
    end;
  end;
end;

class function TAgentSnapshotStore.TryParseIsoDateTime(const AValue: string;
  out ADateTime: TDateTime): Boolean;
begin
  Result := False;
  ADateTime := 0;
  if Trim(AValue) = '' then
    Exit(False);
  try
    ADateTime := ISO8601ToDate(AValue, True);
    Result := True;
  except
    ADateTime := 0;
  end;
end;

class function TAgentSnapshotStore.ParseTaskType(
  const AValue: string): TOmniTaskType;
begin
  if SameText(AValue, 'remote') then
    Exit(ottRemote);
  if SameText(AValue, 'cloud') then
    Exit(ottCloud);
  Result := ottLocal;
end;

class function TAgentSnapshotStore.ParseTaskStatus(
  const AValue: string): TOmniTaskStatus;
begin
  if SameText(AValue, 'running') then
    Exit(otsRunning);
  if SameText(AValue, 'paused') then
    Exit(otsPaused);
  if SameText(AValue, 'error') then
    Exit(otsError);
  if SameText(AValue, 'complete') then
    Exit(otsComplete);
  Result := otsIdle;
end;

class function TAgentSnapshotStore.ParseRuntimePhase(
  const AValue: string): TOmniTaskRuntimePhase;
begin
  if SameText(AValue, 'preparing') then
    Exit(otrpPreparing);
  if SameText(AValue, 'watching-and-scanning') then
    Exit(otrpWatchingAndScanning);
  Result := otrpNone;
end;

class function TAgentSnapshotStore.ParseConnectionState(
  const AValue: string): TSTConnectionState;
begin
  if SameText(AValue, 'connecting') then
    Exit(csConnecting);
  if SameText(AValue, 'connected') then
    Exit(csConnected);
  if SameText(AValue, 'syncing') then
    Exit(csSyncing);
  if SameText(AValue, 'error') then
    Exit(csError);
  Result := csDisconnected;
end;

class function TAgentSnapshotStore.ParseCloudDirection(
  const AValue: string): TCloudTaskDirection;
begin
  if SameText(AValue, 'download') then
    Exit(ctdDownload);
  if SameText(AValue, 'two-way') then
    Exit(ctdTwoWay);
  Result := ctdUpload;
end;

class function TAgentSnapshotStore.ParseCloudConflictStrategy(
  const AValue: string): TCloudConflictStrategy;
begin
  if SameText(AValue, 'local-priority') then
    Exit(ccsLocalPriority);
  if SameText(AValue, 'remote-priority') then
    Exit(ccsRemotePriority);
  if SameText(AValue, 'skip') then
    Exit(ccsSkip);
  if SameText(AValue, 'manual') then
    Exit(ccsManual);
  Result := ccsNewerWins;
end;

class procedure TAgentSnapshotStore.FillTaskFromJSON(ATask: TOmniTask;
  AItem: TJSONObject);
var
  LastSync: TDateTime;
  DeviceIDsValue: TJSONArray;
  LocalData: TLocalTaskData;
  RemoteData: TRemoteTaskData;
  CloudData: TCloudTaskData;
  RemoteDeviceIDs: TArray<string>;
  I: Integer;
begin
  if not Assigned(ATask) or not Assigned(AItem) then
    Exit;

  ATask.ID := TOmniIPC.GetString(AItem, 'id', '');
  ATask.TaskType := ParseTaskType(TOmniIPC.GetString(AItem, 'taskType', 'local'));
  ATask.Name := TOmniIPC.GetString(AItem, 'name', '');
  ATask.Status := ParseTaskStatus(TOmniIPC.GetString(AItem, 'status', 'idle'));
  ATask.Progress := AItem.GetValue<Double>('progress', 0);
  ATask.Enabled := AItem.GetValue<Boolean>('enabled', False);
  ATask.AutoResume := AItem.GetValue<Boolean>('autoResume', False);
  ATask.RuntimePhase := ParseRuntimePhase(
    TOmniIPC.GetString(AItem, 'runtimePhase', 'none'));
  ATask.SourcePath := TOmniIPC.GetString(AItem, 'sourcePath', '');
  ATask.TargetPath := TOmniIPC.GetString(AItem, 'targetPath', '');
  ATask.CurrentFile := TOmniIPC.GetString(AItem, 'currentFile', '');
  if TryParseIsoDateTime(TOmniIPC.GetString(AItem, 'lastSyncIso', ''), LastSync) then
    ATask.LastSync := LastSync
  else
    ATask.LastSync := 0;

  case ATask.TaskType of
    ottLocal:
      begin
        LocalData := Default(TLocalTaskData);
        LocalData.TaskName := ATask.Name;
        LocalData.SourcePath := ATask.SourcePath;
        LocalData.TargetPath := ATask.TargetPath;
        LocalData.SyncMode := AItem.GetValue<Integer>('syncMode', 0);
        LocalData.SyncDirection := AItem.GetValue<Integer>('syncDirection', 0);
        LocalData.FileCategory := AItem.GetValue<Integer>('fileCategory', 0);
        LocalData.Enabled := ATask.Enabled;
        LocalData.FilterRules := TOmniIPC.GetString(AItem, 'filterRules', '');
        LocalData.UseDefaultExcludes := AItem.GetValue<Boolean>('useDefaultExcludes', True);
        ATask.LocalTaskData := LocalData;
      end;
    ottRemote:
      begin
        RemoteData := Default(TRemoteTaskData);
        RemoteData.FolderID := TOmniIPC.GetString(AItem, 'folderId', '');
        RemoteData.FolderLabel := TOmniIPC.GetString(AItem, 'folderLabel', '');
        RemoteData.LocalPath := TOmniIPC.GetString(AItem, 'localPath', '');
        RemoteData.SyncType := AItem.GetValue<Integer>('syncType', 0);
        RemoteData.VersioningMode := AItem.GetValue<Integer>('versioningMode', 0);
        RemoteData.Enabled := ATask.Enabled;
        DeviceIDsValue := AItem.GetValue<TJSONArray>('deviceIds');
        if Assigned(DeviceIDsValue) then
        begin
          SetLength(RemoteDeviceIDs, DeviceIDsValue.Count);
          for I := 0 to DeviceIDsValue.Count - 1 do
            RemoteDeviceIDs[I] := DeviceIDsValue.Items[I].Value;
        end
        else
          SetLength(RemoteDeviceIDs, 0);
        RemoteData.DeviceIDs := RemoteDeviceIDs;
        ATask.RemoteTaskData := RemoteData;
      end;
    ottCloud:
      begin
        CloudData := Default(TCloudTaskData);
        CloudData.TaskName := ATask.Name;
        CloudData.StorageType := ParseCloudStorageType(
          TOmniIPC.GetString(AItem, 'storageType', 's3'));
        CloudData.LocalPath := TOmniIPC.GetString(AItem, 'localPath', '');
        CloudData.RemoteBucketOrDrive := TOmniIPC.GetString(AItem, 'remoteBucketOrDrive', '');
        CloudData.RemotePath := TOmniIPC.GetString(AItem, 'remotePath', '');
        CloudData.RemoteFolderId := TOmniIPC.GetString(AItem, 'remoteFolderId', '');
        CloudData.Direction := ParseCloudDirection(
          TOmniIPC.GetString(AItem, 'direction', 'upload'));
        CloudData.ConflictStrategy := ParseCloudConflictStrategy(
          TOmniIPC.GetString(AItem, 'conflictStrategy', 'newer-wins'));
        CloudData.Enabled := ATask.Enabled;
        CloudData.DomainId := TOmniIPC.GetString(AItem, 'domainId', '');
        CloudData.ClientId := TOmniIPC.GetString(AItem, 'clientId', '');
        CloudData.AccessToken := TOmniIPC.GetString(AItem, 'accessToken', '');
        CloudData.RefreshToken := TOmniIPC.GetString(AItem, 'refreshToken', '');
        if not TryParseIsoDateTime(
          TOmniIPC.GetString(AItem, 'tokenExpiresAtIso', ''), CloudData.TokenExpiresAt) then
          CloudData.TokenExpiresAt := AItem.GetValue<Double>('tokenExpiresAt', 0);
        CloudData.S3AccessKey := TOmniIPC.GetString(AItem, 's3AccessKey', '');
        CloudData.S3SecretKey := TOmniIPC.GetString(AItem, 's3SecretKey', '');
        CloudData.S3Endpoint := TOmniIPC.GetString(AItem, 's3Endpoint', '');
        CloudData.S3Region := TOmniIPC.GetString(AItem, 's3Region', '');
        CloudData.OneDriveClientId := TOmniIPC.GetString(AItem, 'oneDriveClientId', '');
        CloudData.OneDriveRedirectUri := TOmniIPC.GetString(AItem, 'oneDriveRedirectUri', '');
        CloudData.GoogleDriveClientSecret := TOmniIPC.GetString(AItem, 'googleDriveClientSecret', '');
        CloudData.GoogleDriveRedirectUri := TOmniIPC.GetString(AItem, 'googleDriveRedirectUri', '');
        CloudData.BaiduPanAppKey := TOmniIPC.GetString(AItem, 'baiduPanAppKey', '');
        CloudData.BaiduPanSecretKey := TOmniIPC.GetString(AItem, 'baiduPanSecretKey', '');
        CloudData.BaiduPanRemotePath := TOmniIPC.GetString(AItem, 'baiduPanRemotePath', '');
        // WO-002 R2 返工：payload 只带"是否已存有密钥"标志，明文不出 Agent。
        CloudData.HasAccessToken := AItem.GetValue<Boolean>('hasAccessToken', False);
        CloudData.HasRefreshToken := AItem.GetValue<Boolean>('hasRefreshToken', False);
        CloudData.HasS3AccessKey := AItem.GetValue<Boolean>('hasS3AccessKey', False);
        CloudData.HasS3SecretKey := AItem.GetValue<Boolean>('hasS3SecretKey', False);
        CloudData.HasGoogleDriveClientSecret :=
          AItem.GetValue<Boolean>('hasGoogleDriveClientSecret', False);
        CloudData.HasBaiduPanSecretKey := AItem.GetValue<Boolean>('hasBaiduPanSecretKey', False);
        ATask.CloudTaskData := CloudData;
      end;
  end;
end;

class function TAgentSnapshotStore.BuildTaskListFromPayload(
  APayload: TJSONObject): TObjectList<TOmniTask>;
var
  Items: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  Task: TOmniTask;
begin
  Result := TObjectList<TOmniTask>.Create(True);
  if not Assigned(APayload) then
    Exit;

  Items := APayload.GetValue<TJSONArray>('items');
  if not Assigned(Items) then
    Exit;

  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONObject) then
      Continue;
    Item := TJSONObject(Items.Items[I]);
    Task := TOmniTask.Create;
    FillTaskFromJSON(Task, Item);
    Result.Add(Task);
  end;
end;

class procedure TAgentSnapshotStore.FillDeviceFromJSON(ADevice: TSTDevice;
  AItem: TJSONObject);
var
  LastSeen: TDateTime;
  AddressesValue: TJSONArray;
  Addresses: TArray<string>;
  I: Integer;
begin
  if not Assigned(ADevice) or not Assigned(AItem) then
    Exit;

  ADevice.DeviceID := TOmniIPC.GetString(AItem, 'deviceId', '');
  ADevice.Name := TOmniIPC.GetString(AItem, 'name', '');
  ADevice.Connected := AItem.GetValue<Boolean>('connected', False);
  ADevice.Paused := AItem.GetValue<Boolean>('paused', False);
  ADevice.ConnectionState := ParseConnectionState(
    TOmniIPC.GetString(AItem, 'connectionState', 'disconnected'));
  if TryParseIsoDateTime(TOmniIPC.GetString(AItem, 'lastSeenIso', ''), LastSeen) then
    ADevice.LastSeen := LastSeen
  else
    ADevice.LastSeen := 0;

  AddressesValue := AItem.GetValue<TJSONArray>('addresses');
  if Assigned(AddressesValue) then
  begin
    SetLength(Addresses, AddressesValue.Count);
    for I := 0 to AddressesValue.Count - 1 do
      Addresses[I] := AddressesValue.Items[I].Value;
  end
  else
    SetLength(Addresses, 0);
  ADevice.Addresses := Addresses;
end;

class function TAgentSnapshotStore.BuildDeviceListFromPayload(
  APayload: TJSONObject): TObjectList<TSTDevice>;
var
  Items: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  Device: TSTDevice;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  if not Assigned(APayload) then
    Exit;

  Items := APayload.GetValue<TJSONArray>('items');
  if not Assigned(Items) then
    Exit;

  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONObject) then
      Continue;
    Item := TJSONObject(Items.Items[I]);
    Device := TSTDevice.Create;
    FillDeviceFromJSON(Device, Item);
    Result.Add(Device);
  end;
end;

class function TAgentSnapshotStore.TryParseSyncthingStatusPayload(
  APayload: TJSONObject; out AStatus: TOmniAgentSyncthingStatus): Boolean;
begin
  AStatus := Default(TOmniAgentSyncthingStatus);
  Result := Assigned(APayload);
  if not Result then
    Exit(False);

  AStatus.Installed := APayload.GetValue<Boolean>('installed', False);
  AStatus.Path := TOmniIPC.GetString(APayload, 'path', '');
  AStatus.LocalDeviceID := TOmniIPC.GetString(APayload, 'localDeviceId', '');
  AStatus.Detail := TOmniIPC.GetString(APayload, 'detail', '');
  AStatus.Connected := APayload.GetValue<Boolean>('connected', False);
  AStatus.Running := APayload.GetValue<Boolean>('running', False);
  AStatus.Valid := True;
end;

class function TAgentSnapshotStore.BuildAgentInfoSummary(
  APayload: TJSONObject): string;
var
  Role: string;
  Version: string;
  Pid: Integer;
begin
  if not Assigned(APayload) then
    Exit('');

  Role := TOmniIPC.GetString(APayload, 'role', 'agent');
  Version := TOmniIPC.GetString(APayload, 'version', 'unknown');
  Pid := APayload.GetValue<Integer>('pid', 0);
  Result := Format('%s pid=%d version=%s', [Role, Pid, Version]);
end;

class function TAgentSnapshotStore.BuildAgentEventsFromPayload(
  APayload: TJSONObject; ASinceSequence: Int64): TArray<TOmniAgentEvent>;
var
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
  Count: Integer;
  Sequence: Int64;
begin
  SetLength(Result, 0);
  if not Assigned(APayload) then
    Exit;

  Items := APayload.GetValue<TJSONArray>('items');
  if not Assigned(Items) then
    Exit;

  Count := 0;
  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONObject) then
      Continue;
    Item := TJSONObject(Items.Items[I]);
    Sequence := Item.GetValue<Int64>('sequence', 0);
    if Sequence <= ASinceSequence then
      Continue;

    SetLength(Result, Count + 1);
    Result[Count].Sequence := Sequence;
    Result[Count].EventName := TOmniIPC.GetString(Item, 'event', '');
    Result[Count].Message := TOmniIPC.GetString(Item, 'message', '');
    Result[Count].LoggedAt := TOmniIPC.GetString(Item, 'loggedAt', '');
    Result[Count].Level := Item.GetValue<Integer>('level', 0);
    Inc(Count);
  end;
end;

function TAgentSnapshotStore.TryReadHeartbeat(out AInfoSummary: string;
  out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  AInfoSummary := '';
  Payload := nil;
  Result := False;
  try
    if not TryReadSnapshotInternal(askHeartbeat, Payload, AUpdatedAt) then
      Exit(False);
    AInfoSummary := BuildAgentInfoSummary(Payload);
    Result := AInfoSummary <> '';
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.IsHeartbeatFresh(AMaxAgeMs: Cardinal): Boolean;
var
  UpdatedAt: TDateTime;
  InfoSummary: string;
begin
  Result := TryReadHeartbeat(InfoSummary, UpdatedAt) and
    (UpdatedAt > 0) and (MilliSecondsBetween(Now, UpdatedAt) <= Integer(AMaxAgeMs));
end;

function TAgentSnapshotStore.TryReadLocalTasks(out ATasks: TObjectList<TOmniTask>;
  out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  ATasks := nil;
  Payload := nil;
  Result := False;
  try
    if not TryReadSnapshotInternal(askLocalTasks, Payload, AUpdatedAt) then
      Exit(False);
    ATasks := BuildTaskListFromPayload(Payload);
    Result := Assigned(ATasks);
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadLocalTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadLocalTasks(ATasks, UpdatedAt);
end;

function TAgentSnapshotStore.TryReadRemoteTasks(out ATasks: TObjectList<TOmniTask>;
  out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  ATasks := nil;
  Payload := nil;
  Result := False;
  try
    if not TryReadSnapshotInternal(askRemoteTasks, Payload, AUpdatedAt) then
      Exit(False);
    ATasks := BuildTaskListFromPayload(Payload);
    Result := Assigned(ATasks);
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadRemoteTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadRemoteTasks(ATasks, UpdatedAt);
end;

function TAgentSnapshotStore.TryReadCloudTasks(out ATasks: TObjectList<TOmniTask>;
  out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  ATasks := nil;
  Payload := nil;
  Result := False;
  try
    if not TryReadSnapshotInternal(askCloudTasks, Payload, AUpdatedAt) then
      Exit(False);
    ATasks := BuildTaskListFromPayload(Payload);
    Result := Assigned(ATasks);
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadCloudTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadCloudTasks(ATasks, UpdatedAt);
end;

function TAgentSnapshotStore.TryReadDevices(out ADevices: TObjectList<TSTDevice>;
  out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  ADevices := nil;
  Payload := nil;
  Result := False;
  try
    if not TryReadSnapshotInternal(askDevices, Payload, AUpdatedAt) then
      Exit(False);
    ADevices := BuildDeviceListFromPayload(Payload);
    Result := Assigned(ADevices);
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadDevices(
  out ADevices: TObjectList<TSTDevice>): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadDevices(ADevices, UpdatedAt);
end;

function TAgentSnapshotStore.TryReadSyncthingStatus(
  out AStatus: TOmniAgentSyncthingStatus; out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  Payload := nil;
  AStatus := Default(TOmniAgentSyncthingStatus);
  Result := False;
  try
    if not TryReadSnapshotInternal(askSyncthingStatus, Payload, AUpdatedAt) then
      Exit(False);
    Result := TryParseSyncthingStatusPayload(Payload, AStatus);
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadSyncthingStatus(
  out AStatus: TOmniAgentSyncthingStatus): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadSyncthingStatus(AStatus, UpdatedAt);
end;

function TAgentSnapshotStore.TryReadEventsSince(ASinceSequence: Int64;
  out AEvents: TArray<TOmniAgentEvent>; out AUpdatedAt: TDateTime): Boolean;
var
  Payload: TJSONObject;
begin
  Payload := nil;
  SetLength(AEvents, 0);
  Result := False;
  try
    if not TryReadSnapshotInternal(askEvents, Payload, AUpdatedAt) then
      Exit(False);
    AEvents := BuildAgentEventsFromPayload(Payload, ASinceSequence);
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TAgentSnapshotStore.TryReadEventsSince(ASinceSequence: Int64;
  out AEvents: TArray<TOmniAgentEvent>): Boolean;
var
  UpdatedAt: TDateTime;
begin
  Result := TryReadEventsSince(ASinceSequence, AEvents, UpdatedAt);
end;

end.
