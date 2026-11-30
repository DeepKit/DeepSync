unit TestTaskManagerSmoke;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.Classes, System.IOUtils, System.JSON, System.DateUtils,
  System.Generics.Collections,
  uTaskManager, uNewLocalTaskForm, uTaskContracts, uLogger,
  uAgentHost, uAgentSnapshotStore, uCloudStorageFactory,
  uCloudStorageInterface, uStoragePaths, DeepBase.Manager, DeepBase.Config,
  DeepBase.ManagedWorker, uAgentSupervisor, uS3Client, uOmniIPC,
  uNamedPipeJsonTransport, uSyncthingProcess, uDeepSyncUnlock,
  TestSyncthingManagement, FireDAC.Comp.Client;

type
  [TestFixture]
  TTestTaskManagerSmoke = class
  public
    [Test]
    procedure Test_CreateAndDestroy;

    [Test]
    procedure Test_AutoStartEnabledTask_DestroyImmediately_NoAV;

    [Test]
    procedure Test_AutoStartEnabledTask_StopThenDestroy_NoAV;

    [Test]
    procedure Test_MultipleAutoStartTasks_DestroyImmediately_NoAV;

    [Test]
    procedure Test_RealtimeTask_StopDuringInitialScan_Destroy_NoAV;

    [Test]
    procedure Test_HeadlessConflict_NoHandler_QueuesAndSkips;
    [Test]
    procedure Test_HeadlessConflict_WithHandler_UsesDecision;
    [Test]
    procedure Test_HeadlessConflict_QueueIsBounded;
  private
    FHandlerCalls: Integer;
    procedure ResolveConflict(Sender: TObject; const ATaskID: string;
      const AConflict: TConflictInfo; var AResolution: TConflictResolution;
      var AApplyToAll: Boolean; var AHandled: Boolean);
  end;

  [TestFixture]
  TTestSecretHygiene = class
  public
    [Test]
    procedure Test_BuildTaskItem_StripsSecretsAndAddsFlags;
    [Test]
    procedure Test_SnapshotDatabase_HasNoPlaintextSecret;
    [Test]
    procedure Test_SnapshotStore_ReusesWriteConnection;
    [Test]
    procedure Test_SnapshotStore_LockErrorClassification;
    [Test]
    procedure Test_SnapshotStore_RebuildsDisconnectedWriteConnection;
    [Test]
    procedure Test_CloudPayloadJSON_StoresReferencesOnly;
    [Test]
    procedure Test_StoreCloudSecret_FailsClosedOnEmptyName;
    [Test]
    procedure Test_StoreCloudSecret_FailsClosedWhenSecurityUnavailable;
    [Test]
    procedure Test_MinIODefaultsToSSL;
    [Test]
    procedure Test_BuildCloudTaskPayload_OmitsEmptySecrets;
    [Test]
    procedure Test_DeleteCloudTask_ClearsSecrets;
    [Test]
    procedure Test_UpdateCloudTask_EmptySecretKeepsStoredKey;
  end;

  [TestFixture]
  TTestAgentHostShutdown = class
  public
    [Test]
    procedure Test_AgentHost_Destroy50Cycles_NoAV;
    [Test]
    procedure Test_AgentHost_DestroyWhileWarmupInFlight_NoAV;
    [Test]
    procedure Test_AgentHost_DestroyTimeout_EvacuatesWithoutUAF;
    [Test]
    procedure Test_ManagedWorker_EvacuateReclaimsAfterFinish;
    [Test]
    procedure Test_SharedState_SurvivesHostRelease;
    [Test]
    procedure Test_TaskManager_WarmupOutlivedShutdown_SuppressesFreeMem;
    [Test]
    procedure Test_AgentHost_ConflictIPC_ListResolveDequeues;
    [Test]
    procedure Test_AgentHost_NetworkApply_StartsAndFailClosedStops;
  end;

implementation

procedure ConfigureQuietLogger;
var
  L: TLogger;
begin
  L := Logger;
  L.CloseLogFile;
  L.Targets := [ltNone];
  L.AsyncEnabled := False;
  L.ClearMemoryLog;
end;

function EnsureDeepBaseForTest(const ADBPath: string;
  out AInitializedHere: Boolean; out AOriginalDBPath: string): TDeepBaseManager;
begin
  AInitializedHere := False;
  Result := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(Result, 'DeepBase manager should be available');
  AOriginalDBPath := Result.ConfigDBPath;
  if not Result.IsInitialized then
  begin
    Assert.IsTrue(Result.InitializeWithDB(ADBPath),
      'DeepBase must initialize for the secret store: ' + Result.LastError);
    AInitializedHere := True;
  end;
end;

procedure ReleaseDeepBaseForTest(UB: TDeepBaseManager; AInitializedHere: Boolean;
  const AOriginalDBPath: string);
begin
  if not AInitializedHere then
    Exit;
  // Other fixtures rely on DeepBase.Security (e.g. S3 secret persistence).
  // Restore a usable global instance instead of leaving it finalized.
  UB.Finalize;
  if AOriginalDBPath <> '' then
    Assert.IsTrue(UB.InitializeWithDB(AOriginalDBPath),
      'DeepBase must be restored for later fixtures: ' + UB.LastError)
  else
    Assert.IsTrue(UB.Initialize,
      'DeepBase must be restored for later fixtures: ' + UB.LastError);
end;

procedure TTestTaskManagerSmoke.Test_CreateAndDestroy;
var
  DataPath: string;
  Manager: TTaskManager;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerSmoke_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  Manager := nil;
  Stage := 'create';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      Assert.IsNotNull(Manager);
      Stage := 'destroy';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_AutoStartEnabledTask_DestroyImmediately_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStart1_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'a.txt'), 'test');

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'AutoStartDestroyNow';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 0;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-enabled-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Enabled task should be created');

      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_AutoStartEnabledTask_StopThenDestroy_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStart2_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'b.txt'), StringOfChar('x', 1024 * 128));

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'AutoStartStopDestroy';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 0;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-enabled-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Enabled task should be created');

      Sleep(120);
      Stage := 'stop-local-task';
      Manager.StopLocalTask(Task.ID);

      Sleep(80);
      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_MultipleAutoStartTasks_DestroyImmediately_NoAV;
var
  DataPath: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  I: Integer;
  SrcDir, DstDir: string;
  Task: TOmniTask;
  TaskIDs: array[1..3] of string;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStartMulti_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);

      for I := 1 to 3 do
      begin
        SrcDir := TPath.Combine(DataPath, 'src' + IntToStr(I));
        DstDir := TPath.Combine(DataPath, 'dst' + IntToStr(I));
        TDirectory.CreateDirectory(SrcDir);
        TDirectory.CreateDirectory(DstDir);
        TFile.WriteAllText(TPath.Combine(SrcDir, 'file' + IntToStr(I) + '.txt'),
          StringOfChar(Char(Ord('a') + I - 1), 4096));

        FillChar(Data, SizeOf(Data), 0);
        Data.TaskName := 'AutoStartMulti' + IntToStr(I);
        Data.SourcePath := SrcDir;
        Data.TargetPath := DstDir;
        Data.SyncMode := 0;
        Data.SyncDirection := 0;
        Data.FileCategory := 0;
        Data.Enabled := False;

        Stage := 'add-task-' + IntToStr(I);
        Task := Manager.AddLocalTask(Data);
        Assert.IsNotNull(Task, 'Task ' + IntToStr(I) + ' should be created');
        TaskIDs[I] := Task.ID;
      end;

      for I := 1 to 3 do
      begin
        Stage := 'start-task-' + IntToStr(I);
        Manager.StartLocalTask(TaskIDs[I]);
      end;

      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_RealtimeTask_StopDuringInitialScan_Destroy_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  I: Integer;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerRealtimeStop_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);

  for I := 1 to 2000 do
    TFile.WriteAllText(TPath.Combine(SrcDir, Format('f%.4d.txt', [I])), 'realtime');

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);

      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'RealtimeStopDestroy';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 1;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-realtime-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Realtime task should be created');

      Sleep(80);
      Stage := 'stop-realtime-task';
      Manager.StopLocalTask(Task.ID);

      Sleep(120);
      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.ResolveConflict(Sender: TObject;
  const ATaskID: string; const AConflict: TConflictInfo;
  var AResolution: TConflictResolution; var AApplyToAll: Boolean;
  var AHandled: Boolean);
begin
  Inc(FHandlerCalls);
  AResolution := crKeepTarget;
  AApplyToAll := True;
  AHandled := True;
end;

function MakeConflictInfo: TConflictInfo;
begin
  Result.SourcePath := 'local\photo.jpg';
  Result.TargetPath := 'remote/photo.jpg';
  Result.SourceSize := 1024;
  Result.TargetSize := 2048;
  Result.SourceTime := Now;
  Result.TargetTime := Now;
end;

procedure TTestTaskManagerSmoke.Test_HeadlessConflict_NoHandler_QueuesAndSkips;
var
  DataPath: string;
  Manager: TTaskManager;
  Resolution: TConflictResolution;
  ApplyToAll: Boolean;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerConflict_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  Manager := TTaskManager.Create(DataPath, True);
  try
    Assert.IsFalse(Manager.HandleCloudConflict('task-no-ui', MakeConflictInfo,
      Resolution, ApplyToAll),
      'Headless conflict without a UI handler must be queued, not modal');
    Assert.AreEqual(crSkip, Resolution,
      'Queued conflict must skip the item instead of blocking');
    Assert.AreEqual(1, Integer(Length(Manager.GetPendingConflicts)),
      'One pending conflict should be recorded for the UI process');
    Assert.AreEqual('task-no-ui', Manager.GetPendingConflicts[0].TaskID,
      'Pending conflict should retain the originating task id');
  finally
    Manager.Free;
    TDirectory.Delete(DataPath, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestTaskManagerSmoke.Test_HeadlessConflict_WithHandler_UsesDecision;
var
  DataPath: string;
  Manager: TTaskManager;
  Resolution: TConflictResolution;
  ApplyToAll: Boolean;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerConflict_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  Manager := TTaskManager.Create(DataPath, True);
  try
    Manager.OnCloudConflict := ResolveConflict;
    FHandlerCalls := 0;
    Assert.IsTrue(Manager.HandleCloudConflict('task-with-handler',
      MakeConflictInfo, Resolution, ApplyToAll),
      'An asynchronous UI/IPC handler should be able to decide the conflict');
    Assert.AreEqual(1, FHandlerCalls, 'Conflict handler should be called once');
    Assert.AreEqual(crKeepTarget, Resolution, 'Handler decision should be honoured');
    Assert.IsTrue(ApplyToAll, 'ApplyToAll flag should be honoured');
    Assert.AreEqual(0, Integer(Length(Manager.GetPendingConflicts)),
      'Handled conflicts must not remain in the pending queue');
  finally
    Manager.Free;
    TDirectory.Delete(DataPath, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestTaskManagerSmoke.Test_HeadlessConflict_QueueIsBounded;
const
  // 上限是 1000（TTaskManager.HandleCloudConflict 内的 MAX_PENDING_CONFLICTS）。
  OVERFLOW_COUNT = 1200;
var
  DataPath: string;
  Manager: TTaskManager;
  Resolution: TConflictResolution;
  ApplyToAll: Boolean;
  Info: TConflictInfo;
  Conflicts: TArray<TPendingTaskConflict>;
  I: Integer;
begin
  // WO-002 R4 返工：无人值守的 Agent 上冲突队列必须有界，否则长时间运行会
  // 无限堆积（每条冲突带两个路径字符串）。超限淘汰最旧、保留最新。
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerConflictBounded_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  Manager := TTaskManager.Create(DataPath, True);
  try
    for I := 1 to OVERFLOW_COUNT do
    begin
      Info := MakeConflictInfo;
      Info.SourcePath := 'local\' + IntToStr(I) + '.txt';
      Manager.HandleCloudConflict('task-' + IntToStr(I), Info, Resolution, ApplyToAll);
    end;

    Conflicts := Manager.GetPendingConflicts;
    Assert.IsTrue(Length(Conflicts) = 1000,
      Format('Pending conflict queue must be capped at 1000 entries, got %d',
        [Length(Conflicts)]));
    Assert.AreEqual('task-' + IntToStr(OVERFLOW_COUNT), Conflicts[High(Conflicts)].TaskID,
      'The newest conflict must be retained');
    Assert.AreEqual('task-' + IntToStr(OVERFLOW_COUNT - 999), Conflicts[0].TaskID,
      'The oldest conflicts must be evicted first');
  finally
    Manager.Free;
    TDirectory.Delete(DataPath, True);
    ConfigureQuietLogger;
  end;
end;

function ContainsUtf8Bytes(const AData: TBytes; const AText: string): Boolean;
var
  Needle: TBytes;
  I, J: Integer;
begin
  Result := False;
  Needle := TEncoding.UTF8.GetBytes(AText);
  if Length(Needle) = 0 then
    Exit;
  for I := 0 to Length(AData) - Length(Needle) do
  begin
    for J := 0 to High(Needle) do
      if AData[I + J] <> Needle[J] then
        Break;
    if J > High(Needle) then
      Exit(True);
  end;
end;

const
  TEST_SECRET = 'SuperSecretDoNotLeak123';

function MakeCloudTaskWithSecrets: TOmniTask;
var
  Data: TCloudTaskData;
begin
  Result := TOmniTask.Create;
  Result.ID := 'task-secret-1';
  Result.TaskType := ottCloud;
  Result.Name := 'Secret cloud task';
  Data := Result.CloudTaskData;
  Data.StorageType := cstS3;
  Data.S3AccessKey := 'AKIA_TEST_ACCESS_KEY';
  Data.S3SecretKey := TEST_SECRET;
  Data.AccessToken := 'access-token-plaintext';
  Data.RefreshToken := 'refresh-token-plaintext';
  Data.GoogleDriveClientSecret := 'gdrive-secret-plaintext';
  Data.BaiduPanSecretKey := 'baidu-secret-plaintext';
  Result.CloudTaskData := Data;
end;

procedure TTestSecretHygiene.Test_BuildTaskItem_StripsSecretsAndAddsFlags;
var
  Task: TOmniTask;
  Item: TJSONObject;
  Serialized: string;
begin
  Task := MakeCloudTaskWithSecrets;
  try
    Item := TAgentHost.BuildTaskItemForSnapshot(Task);
    try
      Serialized := Item.ToJSON;
      Assert.IsFalse(Serialized.Contains(TEST_SECRET),
        'S3 secret key must never appear in IPC task JSON');
      Assert.IsFalse(Serialized.Contains('access-token-plaintext'),
        'Access token must never appear in IPC task JSON');
      Assert.IsFalse(Serialized.Contains('refresh-token-plaintext'),
        'Refresh token must never appear in IPC task JSON');
      Assert.IsFalse(Serialized.Contains('gdrive-secret-plaintext'),
        'Google Drive client secret must never appear in IPC task JSON');
      Assert.IsFalse(Serialized.Contains('baidu-secret-plaintext'),
        'Baidu secret key must never appear in IPC task JSON');
      Assert.IsTrue(Item.GetValue<Boolean>('hasS3SecretKey', False),
        'IPC payload should expose a hasS3SecretKey mask instead of the value');
    finally
      Item.Free;
    end;
  finally
    Task.Free;
  end;
end;

procedure TTestSecretHygiene.Test_SnapshotDatabase_HasNoPlaintextSecret;
var
  DataRoot: string;
  DBPath: string;
  Store: TAgentSnapshotStore;
  Task: TOmniTask;
  Item: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  Bytes: TBytes;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'SnapshotSecrets_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  Store := nil;
  Task := nil;
  Payload := nil;
  try
    Store := TAgentSnapshotStore.Create(DataRoot);
    Task := MakeCloudTaskWithSecrets;
    Item := TAgentHost.BuildTaskItemForSnapshot(Task);
    Payload := TJSONObject.Create;
    Items := TJSONArray.Create;
    Items.AddElement(Item);
    Payload.AddPair('items', Items);
    Assert.IsTrue(Store.WriteSnapshot(askCloudTasks, Payload),
      'Cloud task snapshot should be written');
    DBPath := Store.GetDatabasePath;
    Assert.IsTrue(TFile.Exists(DBPath),
      'Snapshot database file should exist');
    // 持久写连接会一直持有 db 句柄；先释放让 FireDAC checkpoint 并关闭文件，
    // 再读字节，避免与 WAL 连接争抢同一个文件。
    FreeAndNil(Store);
    Bytes := TFile.ReadAllBytes(DBPath);
    Assert.IsFalse(ContainsUtf8Bytes(Bytes, TEST_SECRET),
      'agent_snapshot.db must not contain the plaintext S3 secret');
    Assert.IsFalse(ContainsUtf8Bytes(Bytes, 'access-token-plaintext'),
      'agent_snapshot.db must not contain the plaintext access token');
  finally
    Payload.Free;
    Task.Free;
    Store.Free;
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestSecretHygiene.Test_SnapshotStore_LockErrorClassification;
begin
  Assert.IsTrue(TAgentSnapshotStore.IsLockError('database is locked'),
    'SQLite locked must be classified as a lock error');
  Assert.IsTrue(TAgentSnapshotStore.IsLockError('SQLITE_BUSY: database is busy'),
    'SQLite busy must be classified as a lock error');
  Assert.IsFalse(TAgentSnapshotStore.IsLockError('disk I/O error'),
    'Unrelated errors must not be treated as lock contention');
end;

procedure TTestSecretHygiene.Test_SnapshotStore_RebuildsDisconnectedWriteConnection;
var
  DataRoot: string;
  Store: TAgentSnapshotStore;
  Payload: TJSONObject;
  FirstConn, RebuiltConn: TFDConnection;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'SnapshotReconnect_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  Store := TAgentSnapshotStore.Create(DataRoot);
  Payload := TJSONObject.Create;
  try
    Payload.AddPair('kind', TJSONString.Create('probe'));
    FirstConn := Store.GetWriteConnection;
    Assert.IsNotNull(FirstConn, 'Write connection should be created lazily');
    Assert.IsTrue(FirstConn.Connected, 'Fresh write connection should be connected');
    Assert.IsTrue(Store.WriteSnapshot(askLocalTasks, Payload),
      'Baseline snapshot write should succeed');
    FirstConn.Tag := 20261128;
    FirstConn.Close;
    RebuiltConn := Store.GetWriteConnection;
    Assert.IsNotNull(RebuiltConn, 'Disconnected write connection should be rebuilt');
    Assert.IsTrue(RebuiltConn.Connected, 'Rebuilt write connection should be connected');
    Assert.AreNotEqual(20261128, Integer(RebuiltConn.Tag),
      'GetWriteConnection must replace a closed connection');
    Assert.IsTrue(Store.WriteSnapshot(askRemoteTasks, Payload),
      'Snapshot write after disconnection should succeed');
  finally
    Payload.Free;
    Store.Free;
    TDirectory.Delete(DataRoot, True);
  end;
end;

procedure TTestSecretHygiene.Test_CloudPayloadJSON_StoresReferencesOnly;
var
  DataPath: string;
  Manager: TTaskManager;
  Task: TOmniTask;
  Serialized: string;
  Json: TJSONObject;
  UB: TDeepBaseManager;
  InitializedHere: Boolean;
  OriginalDBPath: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'CloudPayloadSecrets_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataPath, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  Manager := TTaskManager.Create(DataPath, True);
  Task := MakeCloudTaskWithSecrets;
  try
    Serialized := Manager.BuildCloudTaskPayloadJSON(Task);
    Assert.IsFalse(Serialized.Contains(TEST_SECRET),
      'Persisted cloud payload must not contain the plaintext S3 secret');
    Assert.IsFalse(Serialized.Contains('access-token-plaintext'),
      'Persisted cloud payload must not contain the plaintext access token');
    Json := TJSONObject.ParseJSONValue(Serialized) as TJSONObject;
    try
      Assert.IsTrue(Json.GetValue<Boolean>('credentialsEncrypted', False),
        'Persisted payload should carry the DPAPI-backed marker');
      Assert.IsTrue(Json.GetValue<string>('s3SecretKeyRef', '') <> '',
        'Persisted payload should carry a DeepBase.Security secret reference');
    finally
      Json.Free;
    end;
  finally
    Task.Free;
    Manager.Free;
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataPath, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestSecretHygiene.Test_StoreCloudSecret_FailsClosedOnEmptyName;
begin
  Assert.WillRaiseAny(
    procedure
    begin
      TTaskManager.StoreCloudSecret('', TEST_SECRET);
    end,
    'Empty secret name must fail closed instead of writing a global secret');
end;

procedure TTestSecretHygiene.Test_StoreCloudSecret_FailsClosedWhenSecurityUnavailable;
var
  UB: TDeepBaseManager;
  OriginalDBPath: string;
  Raised: Boolean;
  MessageText: string;
begin
  // WO-002 R2 返工2：密钥写入必须是 fail-closed —— 安全存储不可用时抛异常，
  // 而不是静默降级（静默降级 = 明文留在 payload 里，或密钥根本没落库却报告成功）。
  ConfigureQuietLogger;
  UB := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(UB, 'DeepBase manager should be available');
  OriginalDBPath := UB.ConfigDBPath;
  if UB.IsInitialized then
    UB.Finalize;
  try
    Raised := False;
    MessageText := '';
    try
      TTaskManager.StoreCloudSecret('DeepSync.CloudTask.probe.s3SecretKey',
        'plain-probe');
    except
      on E: Exception do
      begin
        Raised := True;
        MessageText := E.Message;
      end;
    end;
    Assert.IsTrue(Raised,
      'StoreCloudSecret must raise when DeepBase.Security is unavailable ' +
      'instead of silently dropping the credential');
    Assert.IsTrue(Pos('unavailable', LowerCase(MessageText)) > 0,
      'Failure must come from the Security-unavailable guard, got: ' + MessageText);
  finally
    // 后续 fixture 依赖可用的 DeepBase.Security（S3 密钥持久化），必须恢复。
    if OriginalDBPath <> '' then
      Assert.IsTrue(UB.InitializeWithDB(OriginalDBPath),
        'DeepBase must be restored for later fixtures: ' + UB.LastError)
    else
      Assert.IsTrue(UB.Initialize,
        'DeepBase must be restored for later fixtures: ' + UB.LastError);
    ConfigureQuietLogger;
  end;
end;

procedure TTestSecretHygiene.Test_MinIODefaultsToSSL;
var
  Storage: ICloudStorage;
  Client: TS3Client;
begin
  // WO-002 R2 返工：真实走工厂的默认参数路径，而不是断言一个常量。
  // 只断言常量等于"没验证实现"，常量改成 False 而工厂另写死 False 也照样过。
  Storage := TCloudStorageFactory.CreateMinIO('ak', 'sk', 'https://127.0.0.1:9000');
  Assert.IsNotNull(Storage, 'CreateMinIO must return a client');
  Client := Storage as TS3Client;
  Assert.IsNotNull(Client, 'CreateMinIO must return an S3 client');
  Assert.IsTrue(Client.Config.UseSSL,
    'CreateMinIO must default to HTTPS; HTTP requires an explicit opt-in');
  Assert.IsTrue(Client.Config.UsePathStyle, 'MinIO requires path-style addressing');
end;

procedure TTestSecretHygiene.Test_BuildCloudTaskPayload_OmitsEmptySecrets;
var
  Data: TCloudTaskData;
  Payload: TJSONObject;
begin
  // WO-002 R2 返工：编辑已有任务时用户不回填密钥，payload 必须省略该键。
  // 若发 's3SecretKey': ''，Agent 侧 ParseCloudTaskData 见到键存在就会把
  // 已存密钥覆盖成空串——改个路径就把凭据擦没了。
  Data := Default(TCloudTaskData);
  Data.TaskName := 'edit-without-secret';
  Data.StorageType := cstS3;
  Data.LocalPath := 'D:\data';
  Data.RemoteBucketOrDrive := 'bucket';
  Data.S3Endpoint := 'https://s3.example.com';
  Data.S3Region := 'us-east-1';
  // 所有凭据字段留空 = 用户没有重填
  Payload := TOmniAgentSupervisor.BuildCloudTaskPayload(Data, 'task-1');
  try
    Assert.IsNull(Payload.GetValue('s3SecretKey'),
      'empty s3SecretKey must be omitted, never sent as an empty string');
    Assert.IsNull(Payload.GetValue('s3AccessKey'),
      'empty s3AccessKey must be omitted');
    Assert.IsNull(Payload.GetValue('accessToken'),
      'empty accessToken must be omitted');
    Assert.IsNull(Payload.GetValue('refreshToken'),
      'empty refreshToken must be omitted');
    Assert.IsNull(Payload.GetValue('googleDriveClientSecret'),
      'empty googleDriveClientSecret must be omitted');
    Assert.IsNull(Payload.GetValue('baiduPanSecretKey'),
      'empty baiduPanSecretKey must be omitted');
    // 非凭据字段照常发送，不能因为省略逻辑漏字段
    Assert.IsNotNull(Payload.GetValue('taskName'), 'taskName must still be sent');
    Assert.IsNotNull(Payload.GetValue('s3Endpoint'), 's3Endpoint must still be sent');
    Assert.AreEqual('task-1', Payload.GetValue<string>('taskId'));
  finally
    Payload.Free;
  end;

  // 用户确实重填了密钥：必须原样发送（否则新密钥永远存不进去）
  Data.S3SecretKey := 'new-secret';
  Data.S3AccessKey := 'new-access';
  Payload := TOmniAgentSupervisor.BuildCloudTaskPayload(Data, 'task-1');
  try
    Assert.AreEqual('new-secret', Payload.GetValue<string>('s3SecretKey'));
    Assert.AreEqual('new-access', Payload.GetValue<string>('s3AccessKey'));
  finally
    Payload.Free;
  end;
end;

procedure PrepareAgentHostTestConfig(const ADataRoot: string);
begin
  // Keep the warmup away from a developer's real Syncthing GUI listener: the
  // configured GUI address is a closed port and the config directory is
  // private to the test run. FindSyncthing() still prefers
  // <root>\bin\syncthing over the configured path, so the bundled binary may
  // be started once per warmup; that is why the multi-cycle stress below does
  // not request a warmup and the warmup lifetime is covered by a single-cycle
  // regression instead.
  DeepBase.Config.SetConfig('Syncthing.Path',
    TPath.Combine(ADataRoot, 'missing-syncthing.exe'));
  DeepBase.Config.SetConfig('Syncthing.ConfigPath',
    TPath.Combine(ADataRoot, 'missing-syncthing-config'));
  DeepBase.Config.SetConfig('Syncthing.BaseURL', 'http://127.0.0.1:1');
end;

procedure TTestAgentHostShutdown.Test_AgentHost_ConflictIPC_ListResolveDequeues;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Host: TAgentHost;
  InitializedHere: Boolean;
  OriginalDBPath: string;
  Info: TConflictInfo;
  Resolution: TConflictResolution;
  ApplyToAll: Boolean;
  Response, Payload: TJSONObject;
  Decision: TJSONObject;
  Items: TJSONArray;
  ConflictID: string;

  function CallAgent(const AAction: string; ARequestPayload: TJSONObject): TJSONObject;
  var
    ResponseJSON: string;
  begin
    ResponseJSON := TNamedPipeJsonClient.Call(OMNI_PIPE_AGENT_COMMAND,
      TOmniIPC.BuildRequest(AAction, ARequestPayload), 3000);
    if not TOmniIPC.TryParseObject(ResponseJSON, Result) then
      raise Exception.CreateFmt('Invalid Agent IPC response for %s: %s',
        [AAction, ResponseJSON]);
  end;

  function ResolveConflict(const AConflictID: string): TJSONObject;
  var
    Decision: TJSONObject;
  begin
    Decision := TJSONObject.Create;
    try
      Decision.AddPair('conflictId', AConflictID);
      Decision.AddPair('resolution', TJSONNumber.Create(Ord(crKeepTarget)));
      Decision.AddPair('applyToAll', TJSONBool.Create(True));
      Result := CallAgent(OMNI_IPC_ACTION_CONFLICTS_RESOLVE, Decision);
    finally
      Decision.Free;
    end;
  end;

begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'AgentHostConflictIPC_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  Host := nil;
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  PrepareAgentHostTestConfig(DataRoot);
  try
    Host := TAgentHost.Create;
    Host.Start;

    Response := CallAgent(OMNI_IPC_ACTION_CONFLICTS_LIST, nil);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Initial conflicts.list must succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'conflicts.list must return a payload');
      Assert.AreEqual(0, Payload.GetValue<Integer>('count', -1),
        'A new Agent must have no pending conflicts');
    finally
      Response.Free;
    end;
    Assert.IsNotNull(Host.TaskManager,
      'conflicts.list must initialize the real Agent TaskManager');

    Info := MakeConflictInfo;
    Info.SourceTime := EncodeDateTime(2026, 11, 29, 10, 0, 0, 0);
    Info.TargetTime := Info.SourceTime + 1 / 24 / 60;
    Resolution := crSkip;
    ApplyToAll := False;
    Assert.IsFalse(Host.TaskManager.HandleCloudConflict('task-conflict-ipc',
      Info, Resolution, ApplyToAll),
      'Headless Agent conflict must enter the pending queue');
    Assert.AreEqual(crSkip, Resolution,
      'Queued conflict must skip the current item while awaiting a decision');

    Response := CallAgent(OMNI_IPC_ACTION_CONFLICTS_LIST, nil);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Populated conflicts.list must succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Populated conflicts.list must return a payload');
      Assert.AreEqual(1, Payload.GetValue<Integer>('count', -1),
        'Real conflict must be visible through named-pipe IPC');
      Items := Payload.GetValue<TJSONArray>('items');
      Assert.IsNotNull(Items, 'conflicts.list must include an items array');
      Assert.AreEqual(1, Items.Count, 'One conflict must be returned');
      Assert.IsTrue(Items[0] is TJSONObject, 'Conflict item must be an object');
      Decision := TJSONObject(Items[0]);
      Assert.AreEqual('task-conflict-ipc',
        TOmniIPC.GetString(Decision, 'taskId', ''), 'Task id must survive IPC');
      Assert.AreEqual(Info.SourcePath,
        TOmniIPC.GetString(Decision, 'sourcePath', ''), 'Source path must survive IPC');
      Assert.AreEqual(Info.TargetPath,
        TOmniIPC.GetString(Decision, 'targetPath', ''), 'Target path must survive IPC');
      ConflictID := TOmniIPC.GetString(Decision, 'conflictId', '');
      Assert.IsTrue(ConflictID <> '', 'Conflict list must return a stable conflictId');
      Assert.AreEqual(DateToISO8601(Info.SourceTime, True),
        TOmniIPC.GetString(Decision, 'sourceTime', ''),
        'Source timestamp must survive IPC exactly');
      Assert.AreEqual(DateToISO8601(Info.TargetTime, True),
        TOmniIPC.GetString(Decision, 'targetTime', ''),
        'Target timestamp must survive IPC exactly');
    finally
      Response.Free;
    end;

    Response := ResolveConflict('stale-conflict-id');
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'A wrong stable ID must fail without consuming the queued conflict');
    finally
      Response.Free;
    end;
    Assert.AreEqual(1, Integer(Length(Host.TaskManager.GetPendingConflicts)),
      'Wrong-ID resolution must leave the real conflict queued');

    Response := ResolveConflict(ConflictID);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'conflicts.resolve must accept a valid decision');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'conflicts.resolve must return a payload');
      Assert.IsTrue(Payload.GetValue<Boolean>('settled', False),
        'Resolve response must confirm the conflict was consumed');
      Assert.IsTrue(Payload.GetValue<Boolean>('applyToAll', False),
        'Resolve response must preserve applyToAll');
      Assert.AreEqual(Ord(crKeepTarget), Payload.GetValue<Integer>('resolution', -1),
        'Resolve response must preserve the user decision');
      Assert.AreEqual(0, Payload.GetValue<Integer>('remaining', -1),
        'Resolve response must report no remaining conflicts');
    finally
      Response.Free;
    end;

    Response := ResolveConflict(ConflictID);
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'Duplicate resolution of the same stable ID must fail idempotently');
    finally
      Response.Free;
    end;

    Response := CallAgent(OMNI_IPC_ACTION_CONFLICTS_LIST, nil);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Post-resolve conflicts.list must succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Post-resolve list must return a payload');
      Assert.AreEqual(0, Payload.GetValue<Integer>('count', -1),
        'Resolved conflict must be absent from the next IPC snapshot');
    finally
      Response.Free;
    end;
    Assert.AreEqual(0, Integer(Length(Host.TaskManager.GetPendingConflicts)),
      'IPC decision must dequeue the real TaskManager conflict');
  finally
    Host.Free;
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_AgentHost_NetworkApply_StartsAndFailClosedStops;
var
  DataRoot, ConfigPath, BinDir, SyncthingExe, IsolatedSyncthingExe: string;
  BaseURL, OriginalDiscovery, OriginalRelay: string;
  OriginalAirGapEnabled: Boolean;
  UB: TDeepBaseManager;
  Host: TAgentHost;
  InitializedHere: Boolean;
  OriginalDBPath: string;
  Response: TJSONObject;

  function CallAgent(const AAction: string): TJSONObject;
  var
    ResponseJSON: string;
  begin
    ResponseJSON := TNamedPipeJsonClient.Call(OMNI_PIPE_AGENT_COMMAND,
      TOmniIPC.BuildRequest(AAction, nil), 15000);
    if not TOmniIPC.TryParseObject(ResponseJSON, Result) then
      raise Exception.CreateFmt('Invalid Agent IPC response for %s: %s',
        [AAction, ResponseJSON]);
  end;

  procedure WaitUntilStopped;
  var
    WaitDeadline: Cardinal;
  begin
    WaitDeadline := TThread.GetTickCount + 5000;
    while Host.TaskManager.IsSyncthingProcessRunning and
          (TThread.GetTickCount < WaitDeadline) do
      TThread.Sleep(100);
  end;

begin
  if not TSyncthingProcess.IsSupported then
    Exit;

  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath,
    'AgentHostNetworkIPC_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  ConfigPath := TPath.Combine(DataRoot, 'syncthing-config');
  BinDir := TPath.Combine(DataRoot, 'syncthing-bin');
  TDirectory.CreateDirectory(ConfigPath);
  TDirectory.CreateDirectory(BinDir);
  SyncthingExe := FindBundledSyncthingExe;
  Assert.IsTrue(TFile.Exists(SyncthingExe),
    'bundled syncthing.exe must be available for the network IPC integration test');
  IsolatedSyncthingExe := TPath.Combine(BinDir, 'syncthing.exe');
  TFile.Copy(SyncthingExe, IsolatedSyncthingExe, True);
  BaseURL := Format('http://127.0.0.1:%d', [AcquireFreeTcpPort]);

  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  OriginalAirGapEnabled := GetConfigBool('Network.AirGappedMode', False);
  OriginalDiscovery := GetConfig('Network.DiscoveryServer', '');
  OriginalRelay := GetConfig('Network.RelayServer', '');
  SetConfigBool('Network.AirGappedMode', False);
  SetConfig('Network.DiscoveryServer', '');
  SetConfig('Network.RelayServer', '');

  Host := nil;
  try
    Assert.IsFalse(DeepSyncUnlock.IsOfflineLicenseActive,
      'network policy negative cases require a free test entitlement');
    Assert.IsFalse(DeepSyncUnlock.IsOfflineTrialActive,
      'network policy negative cases require an inactive trial');
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfAirGappedMode));
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfPrivateRelay));
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfS3Sync));
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfConfigTransfer));
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfServiceInstall));
    Assert.IsFalse(DeepSyncUnlock.HasFeature(dfAuditExport));
    Assert.AreEqual(3, DeepSyncUnlock.GetQuota('sync_lan_count'));
    Assert.AreEqual(4, DeepSyncUnlock.GetQuota('remote_devices'));

    Host := TAgentHost.Create;
    Host.Start;
    Response := CallAgent(OMNI_IPC_ACTION_TASK_LIST_LOCAL);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'task.list-local must initialize the real Agent TaskManager');
    finally
      Response.Free;
    end;
    Assert.IsNotNull(Host.TaskManager);
    Host.TaskManager.ConfigureSyncthingPaths(IsolatedSyncthingExe,
      ConfigPath, BaseURL);

    Response := CallAgent(OMNI_IPC_ACTION_NETWORK_APPLY);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'agent.network.apply must start isolated Syncthing for a free network policy');
    finally
      Response.Free;
    end;
    Assert.IsTrue(Host.TaskManager.IsSyncthingProcessRunning,
      'network.apply must leave the real Syncthing process running');
    Assert.IsTrue(TFile.Exists(TPath.Combine(ConfigPath, 'config.xml')),
      'network.apply must wait for Syncthing to create config.xml');

    SetConfigBool('Network.AirGappedMode', True);
    Response := CallAgent(OMNI_IPC_ACTION_NETWORK_APPLY);
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'unlicensed Air-Gapped mode must fail closed through IPC');
    finally
      Response.Free;
    end;
    WaitUntilStopped;
    Assert.IsFalse(Host.TaskManager.IsSyncthingProcessRunning,
      'an unlicensed Air-Gapped policy must stop an already-running Syncthing');
    Assert.AreEqual<Integer>(0,
      Integer(Length(Host.TaskManager.GetSyncthingDevices)),
      'the API readiness path must not bypass a rejected network policy');
    Assert.IsFalse(Host.TaskManager.IsSyncthingProcessRunning,
      'a rejected Air-Gapped policy must not be restarted by API connection recovery');

    SetConfigBool('Network.AirGappedMode', False);
    Response := CallAgent(OMNI_IPC_ACTION_NETWORK_APPLY);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'network policy must be applicable again after entitlement rejection');
    finally
      Response.Free;
    end;
    Assert.IsTrue(Host.TaskManager.IsSyncthingProcessRunning);

    SetConfig('Network.RelayServer',
      'relay://127.0.0.1:22067/?id=' + StringOfChar('A', 56));
    Response := CallAgent(OMNI_IPC_ACTION_NETWORK_APPLY);
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'unlicensed private relay configuration must fail closed through IPC');
    finally
      Response.Free;
    end;
    WaitUntilStopped;
    Assert.IsFalse(Host.TaskManager.IsSyncthingProcessRunning,
      'an unlicensed private relay policy must stop an already-running Syncthing');
  finally
    SetConfigBool('Network.AirGappedMode', OriginalAirGapEnabled);
    SetConfig('Network.DiscoveryServer', OriginalDiscovery);
    SetConfig('Network.RelayServer', OriginalRelay);
    Host.Free;
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    DeleteTreeWithRetry(DataRoot);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_AgentHost_Destroy50Cycles_NoAV;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Host: TAgentHost;
  I: Integer;
  InitializedHere: Boolean;
  OriginalDBPath: string;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'AgentHostShutdown_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  PrepareAgentHostTestConfig(DataRoot);
  try
    // Regression target: 50 create/destroy cycles must not leak, double free or
    // access freed state. The warmup workload is deliberately excluded here so
    // the loop stays independent of Syncthing process start/stop latency; the
    // "destroy while the warmup worker is still alive" case is covered by
    // Test_AgentHost_DestroyWhileWarmupInFlight_NoAV.
    for I := 1 to 50 do
    begin
      Host := TAgentHost.Create;
      Host.Free;
    end;
  finally
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_AgentHost_DestroyWhileWarmupInFlight_NoAV;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Host: TAgentHost;
  InitializedHere: Boolean;
  OriginalDBPath: string;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'AgentHostWarmupShutdown_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  PrepareAgentHostTestConfig(DataRoot);
  try
    // WO-002 R3: Destroy must cancel and join the warmup worker that captured
    // Self. Freeing the host while that worker is still alive used to be a
    // use-after-free (Runtime error 216 / 217).
    Host := TAgentHost.Create;
    Host.QueueTaskManagerWarmup;
    Host.Free;
  finally
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_AgentHost_DestroyTimeout_EvacuatesWithoutUAF;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Host: TAgentHost;
  InitializedHere: Boolean;
  OriginalDBPath: string;
  StartedAt: UInt64;
  ElapsedMs: UInt64;
  WaitedMs: Integer;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'AgentHostEvacuate_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  PrepareAgentHostTestConfig(DataRoot);
  try
    // WO-002 R3 返工：关闭预算设为 0，Destroy 必须立刻放行，绝不等一个可能卡在
    // Syncthing 网络探测里的 worker。原来的实现是 Exit 跳过 inherited，但编译器
    // 尾声照样 FreeInstance -> FreeMem(Self)，暖机闭包随后写的就是已回收内存。
    Host := TAgentHost.Create(0);
    Host.QueueTaskManagerWarmup;
    TThread.Sleep(100);

    StartedAt := TThread.GetTickCount;
    Host.Free;
    ElapsedMs := UInt64(TThread.GetTickCount) - StartedAt;
    // 上界只用来排除"被 worker 劫持"：Destroy 自身还有 BeginShutdown 与快照线程
    // 收尾等固定开销，真正要排除的是去等一个不可中断的暖机线程。
    Assert.IsTrue(ElapsedMs < 10000,
      Format('Destroy with 0ms budget must not wait for the warmup worker, ' +
        'took %d ms', [ElapsedMs]));

    // 若确实走到超时分支（worker 在飞），它必须进了隔离区而不是被就地释放；
    // 且跑完后由看护线程回收，共享状态随之销毁（零永久泄漏）。
    // 超时分支本身的确定性覆盖见 Test_ManagedWorker_EvacuateReclaimsAfterFinish
    // 与 Test_SharedState_SurvivesHostRelease：暖机 worker 的第一条语句就是
    // 上报"已启动"，正常路径下它总能先看到关闭标志，因此这里不断言必然隔离。
    if TManagedWorker.QuarantinedWorkerCount > 0 then
    begin
      WaitedMs := 0;
      while (TManagedWorker.QuarantinedWorkerCount > 0) and (WaitedMs < 60000) do
      begin
        TThread.Sleep(50);
        Inc(WaitedMs, 50);
      end;
      Assert.AreEqual(0, TManagedWorker.QuarantinedWorkerCount,
        'Evacuated warmup worker must be reclaimed after it finishes ' +
        '(no permanent leak of the shared state)');
    end;
  finally
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_ManagedWorker_EvacuateReclaimsAfterFinish;
var
  Worker: TManagedWorker;
  WaitedMs: Integer;
begin
  // TAgentHost.Destroy 超时分支依赖的组件契约：Evacuate 之后 worker 不会被就地
  // 释放，而是在跑完后由看护线程回收。这里直接验证该契约，不依赖任何时序巧合。
  Worker := TManagedWorker.Create(
    procedure
    begin
      TThread.Sleep(300);
    end, 'EvacuateProbe');
  try
    Worker.Start;
    TThread.Sleep(50);   // 确保线程已进入工作体（避免"首次调度前被取消"的退化情形）
    Worker.Evacuate;
    Worker := nil;       // 所有权已移交隔离区，调用方不得再引用
    Assert.IsTrue(TManagedWorker.QuarantinedWorkerCount >= 1,
      'Evacuated worker must be registered in the quarantine');

    WaitedMs := 0;
    while (TManagedWorker.QuarantinedWorkerCount > 0) and (WaitedMs < 30000) do
    begin
      TThread.Sleep(50);
      Inc(WaitedMs, 50);
    end;
    Assert.AreEqual(0, TManagedWorker.QuarantinedWorkerCount,
      'Quarantined worker must be reclaimed once it finishes');
  finally
    // Worker 已移交隔离区；若上面断言前就异常，这里也不再释放（所有权已让渡）。
  end;
end;

procedure TTestAgentHostShutdown.Test_SharedState_SurvivesHostRelease;
var
  DataRoot: string;
  First, Second: IAgentHostSharedState;
  Events: TArray<TAgentEventItem>;
begin
  // WO-002 R3 返工的核心机制：暖机 worker 只持有 IAgentHostSharedState。
  // 宿主丢引用之后，只要 worker 还持有引用，共享状态（含 TaskManager、锁、
  // 唤醒事件）就必须继续有效——这正是"超时后照常 Free 宿主"不会 UAF 的原因。
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'AgentSharedState_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  try
    First := TAgentHostSharedState.Create(DataRoot);
    Second := First;
    First := nil;   // 模拟宿主释放自己的引用

    // 仍有引用：共享状态必须可正常使用（不 AV、不返回空）
    Second.AddEvent('test', 'still alive', 0);
    Events := Second.SnapshotEvents(0);
    Assert.IsTrue(Length(Events) = 1, 'Shared state must survive host release');
    Assert.AreEqual('still alive', Events[0].Message);
    Assert.IsFalse(Second.IsShuttingDown);

    // 最后一个引用释放 → 销毁（无异常即通过；若提前释放，上面已 AV）
    Second := nil;
  finally
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestAgentHostShutdown.Test_TaskManager_WarmupOutlivedShutdown_SuppressesFreeMem;
var
  DataRoot: string;
  Manager: TTaskManager;
  BeforeCount, AfterCount: Integer;
begin
  // WO-002 R3 返工2：ReleaseSyncthingWarmupThread 超时撤离暖机 worker 之后，
  // Destroy 必须整块跳过共享状态释放，FreeInstance 必须阻断 FreeMem。
  // 否则 worker 恢复运行后的下一次字段访问就是 UAF——这条用例直接钉住
  // "确实走了保留路径"（诊断计数器），而不是靠"没崩"这种弱证据。
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'WarmupOutlived_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  Manager := nil;
  try
    Manager := TTaskManager.Create(DataRoot, True);
    BeforeCount := TTaskManager.RetainedInstanceCount;

    Manager.MarkWarmupOutlivedShutdownForTest;
    Manager.Free;
    Manager := nil;

    AfterCount := TTaskManager.RetainedInstanceCount;
    Assert.AreEqual(BeforeCount + 1, AfterCount,
      'FreeInstance must suppress FreeMem when the Syncthing warmup worker ' +
      'outlived shutdown; otherwise the still-running worker writes freed memory');
  finally
    Manager.Free;
    ConfigureQuietLogger;
    // 实例被刻意保留，它持有的 SQLite 连接与锁不会关闭 —— 临时目录删不掉是
    // 预期结果，不能因此让用例失败。
    try
      if TDirectory.Exists(DataRoot) then
        TDirectory.Delete(DataRoot, True);
    except
    end;
  end;
end;

procedure TTestSecretHygiene.Test_DeleteCloudTask_ClearsSecrets;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Manager: TTaskManager;
  Data: TCloudTaskData;
  Task: TOmniTask;
  TaskID: string;
  SecretName: string;
  InitializedHere: Boolean;
  OriginalDBPath: string;
begin
  // WO-002 R2 返工：任务删除后它名下的密钥必须一起清掉，否则密钥库会永久
  // 留下无法再被任何任务引用的行（ConfigDB 无限膨胀）。
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'DeleteCloudSecret_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  Manager := nil;
  try
    Manager := TTaskManager.Create(DataRoot, True);
    Data := Default(TCloudTaskData);
    Data.TaskName := 'delete-secret-probe';
    Data.StorageType := cstS3;
    Data.LocalPath := TPath.Combine(DataRoot, 'local');
    Data.RemoteBucketOrDrive := 'bucket';
    Data.S3AccessKey := 'ak-probe';
    Data.S3SecretKey := 'sk-probe';
    Task := Manager.AddCloudTask(Data);
    Assert.IsNotNull(Task, 'AddCloudTask must return the created task');
    TaskID := Task.ID;
    Assert.IsTrue(TaskID <> '', 'created cloud task must have an id');

    // 用生产侧的名字构造器取名字，而不是在测试里手抄一遍格式：
    // BuildCloudSecretName 会把整串小写化（DeepBase.Security 的 Name 列是
    // 大小写敏感的 SQLite 文本比较），手抄的 'DeepSync.CloudTask.<id>.s3SecretKey'
    // 永远查不到，测试会变成"断言一个不存在的键"而不是验证真实行为。
    SecretName := TTaskManager.BuildCloudSecretName(TaskID, 's3SecretKey');
    Assert.AreEqual('sk-probe', UB.Security.LoadSecret(SecretName),
      'AddCloudTask must persist the S3 secret through DeepBase.Security');

    Assert.IsTrue(Manager.DeleteCloudTask(TaskID), 'DeleteCloudTask must succeed');
    Assert.AreEqual('', UB.Security.LoadSecret(SecretName),
      'Deleting a cloud task must clear its stored secrets');
  finally
    Manager.Free;
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;

procedure TTestSecretHygiene.Test_UpdateCloudTask_EmptySecretKeepsStoredKey;
var
  DataRoot: string;
  UB: TDeepBaseManager;
  Manager: TTaskManager;
  Reloaded: TTaskManager;
  Data: TCloudTaskData;
  Edited: TCloudTaskData;
  Task: TOmniTask;
  TaskID: string;
  SecretName: string;
  InitializedHere: Boolean;
  OriginalDBPath: string;
begin
  // WO-002 R2 返工：编辑已有 S3 任务时凭据框留空（IPC payload 里凭据键缺失），
  // 既不能删掉已存密钥，也不能把 payload 里的引用抹成空串——否则用户只改个
  // 路径，任务下次启动就没密钥了。
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'UpdateCloudSecret_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  UB := EnsureDeepBaseForTest(TPath.Combine(DataRoot, 'deepbase.db'),
    InitializedHere, OriginalDBPath);
  Manager := nil;
  Reloaded := nil;
  try
    Manager := TTaskManager.Create(DataRoot, True);
    Data := Default(TCloudTaskData);
    Data.TaskName := 'update-secret-probe';
    Data.StorageType := cstS3;
    Data.LocalPath := TPath.Combine(DataRoot, 'local');
    Data.RemoteBucketOrDrive := 'bucket';
    Data.S3AccessKey := 'ak-probe';
    Data.S3SecretKey := 'sk-probe';
    Task := Manager.AddCloudTask(Data);
    Assert.IsNotNull(Task, 'AddCloudTask must return the created task');
    TaskID := Task.ID;
    SecretName := TTaskManager.BuildCloudSecretName(TaskID, 's3SecretKey');
    Assert.AreEqual('sk-probe', UB.Security.LoadSecret(SecretName),
      'AddCloudTask must persist the S3 secret through DeepBase.Security');

    // 模拟 UI 编辑：只改名字，凭据框留空（脱敏 payload 解析出来的就是空串）。
    Edited := Task.CloudTaskData;
    Edited.TaskName := 'update-secret-probe-renamed';
    Edited.S3AccessKey := '';
    Edited.S3SecretKey := '';
    Edited.HasS3AccessKey := False;
    Edited.HasS3SecretKey := False;
    Assert.IsTrue(Manager.UpdateCloudTask(TaskID, Edited),
      'UpdateCloudTask must succeed for an existing cloud task');

    Assert.AreEqual('sk-probe', UB.Security.LoadSecret(SecretName),
      'editing a task with empty credential fields must not delete the stored secret');

    FreeAndNil(Manager);
    // 重新从库里加载：断言持久化下来的引用没被抹掉，密钥在重启后依然可用。
    Reloaded := TTaskManager.Create(DataRoot, True);
    Task := Reloaded.GetTaskByID(TaskID);
    Assert.IsNotNull(Task, 'reloaded manager must still see the edited task');
    Assert.AreEqual('update-secret-probe-renamed', Task.Name,
      'the rename must be persisted');
    Assert.AreEqual('sk-probe', Task.CloudTaskData.S3SecretKey,
      'the persisted secret reference must survive an edit that omitted the credential');
  finally
    Reloaded.Free;
    Manager.Free;
    ReleaseDeepBaseForTest(UB, InitializedHere, OriginalDBPath);
    TDirectory.Delete(DataRoot, True);
    ConfigureQuietLogger;
  end;
end;


procedure TTestSecretHygiene.Test_SnapshotStore_ReusesWriteConnection;
var
  DataRoot: string;
  Store: TAgentSnapshotStore;
  Payload: TJSONObject;
  FirstConn, SecondConn: TFDConnection;
begin
  ConfigureQuietLogger;
  DataRoot := TPath.Combine(TPath.GetTempPath, 'SnapshotConn_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataRoot);
  Store := TAgentSnapshotStore.Create(DataRoot);
  Payload := TJSONObject.Create;
  try
    Payload.AddPair('kind', TJSONString.Create('probe'));
    FirstConn := Store.GetWriteConnection;
    Assert.IsNotNull(FirstConn, 'Write connection should be created lazily');
    Assert.IsTrue(Store.WriteSnapshot(askLocalTasks, Payload),
      'First snapshot write should succeed');
    SecondConn := Store.GetWriteConnection;
    Assert.AreSame(FirstConn, SecondConn,
      'Snapshot writes must reuse the persistent write connection');
    Assert.IsTrue(Store.WriteSnapshot(askRemoteTasks, Payload),
      'Second snapshot write should succeed on the reused connection');
  finally
    Payload.Free;
    Store.Free;
    TDirectory.Delete(DataRoot, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTaskManagerSmoke);
  TDUnitX.RegisterTestFixture(TTestAgentHostShutdown);
  TDUnitX.RegisterTestFixture(TTestSecretHygiene);

end.
