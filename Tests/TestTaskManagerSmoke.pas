unit TestTaskManagerSmoke;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  uTaskManager, uNewLocalTaskForm, uTaskContracts, uLogger,
  uAgentHost, uAgentSnapshotStore, uCloudStorageFactory,
  uCloudStorageInterface, uStoragePaths, DeepBase.Manager, DeepBase.Config;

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
    procedure Test_CloudPayloadJSON_StoresReferencesOnly;
    [Test]
    procedure Test_StoreCloudSecret_FailsClosedOnEmptyName;
    [Test]
    procedure Test_MinIODefaultsToSSL;
  end;

  [TestFixture]
  TTestAgentHostShutdown = class
  public
    [Test]
    procedure Test_AgentHost_Destroy50Cycles_NoAV;
    [Test]
    procedure Test_AgentHost_DestroyWhileWarmupInFlight_NoAV;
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
  Store := TAgentSnapshotStore.Create(DataRoot);
  Task := MakeCloudTaskWithSecrets;
  Item := TAgentHost.BuildTaskItemForSnapshot(Task);
  Payload := TJSONObject.Create;
  try
    Items := TJSONArray.Create;
    Items.AddElement(Item);
    Payload.AddPair('items', Items);
    Assert.IsTrue(Store.WriteSnapshot(askCloudTasks, Payload),
      'Cloud task snapshot should be written');
    Assert.IsTrue(TFile.Exists(Store.GetDatabasePath),
      'Snapshot database file should exist');
    Bytes := TFile.ReadAllBytes(Store.GetDatabasePath);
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

procedure TTestSecretHygiene.Test_MinIODefaultsToSSL;
begin
  Assert.IsTrue(MINIO_DEFAULT_USE_SSL,
    'MinIO factory must default to HTTPS; HTTP requires an explicit opt-in');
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

initialization
  TDUnitX.RegisterTestFixture(TTestTaskManagerSmoke);
  TDUnitX.RegisterTestFixture(TTestAgentHostShutdown);
  TDUnitX.RegisterTestFixture(TTestSecretHygiene);

end.
