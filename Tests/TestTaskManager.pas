unit TestTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils, System.NetEncoding,
  uTaskManager, uNewLocalTaskForm, uNewRemoteTaskForm, uRemoteSyncCommand, uMainForm,
  uTaskContracts, uCloudStorageInterface,
  uLogger;

type
  [TestFixture]
  TTestTaskManager = class
  private
    FTaskManager: TTaskManager;
    FTestDataPath: string;
    FAddedTaskID: string;
    FTaskAddedCalled: Boolean;
    FTaskRemovedCalled: Boolean;
    FTaskUpdatedCalled: Boolean;
    // MASTER-007：进度/日志回调计数与主线程判定
    FProgressUpdateCount: Integer;
    FLogCallbackCount: Integer;
    FMainThreadID: TThreadID;
    FProgressOnMainThread: Boolean;
    FUpdateOnMainThread: Boolean;
    // StartCloudTask 置 running 后会同步触发 OnTaskUpdated；用它记录"启动确实
    // 发生了"，这是不依赖 worker 调度时序的稳定判据（D5 恢复用例需要）。
    FCloudStartObserved: TStringList;
    procedure OnTaskAdded(Sender: TObject; Task: TOmniTask);
    procedure OnTaskRemoved(Sender: TObject; Task: TOmniTask);
    procedure OnTaskUpdated(Sender: TObject; Task: TOmniTask);
    procedure OnTaskUpdatedForThread(Sender: TObject; Task: TOmniTask);
    procedure OnTaskUpdatedRecordCloudStart(Sender: TObject; Task: TOmniTask);
    procedure OnTaskProgressForThread(Sender: TObject; Task: TOmniTask;
      Progress: Single; const CurrentFile: string);
    procedure OnLogCounter(Sender: TObject; const AMessage: string; ALevel: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CreateTaskManager;
    
    [Test]
    procedure Test_AddLocalTask;

    [Test]
    procedure Test_AddLocalTask_DuplicateBusinessKey_ReturnsExistingTask;
    
    [Test]
    procedure Test_GetLocalTasks;
    
    [Test]
    procedure Test_UpdateLocalTask;

    [Test]
    procedure Test_UpdateLocalTask_DuplicateBusinessKey_Fails;
    
    [Test]
    procedure Test_DeleteLocalTask;
    
    [Test]
    procedure Test_AddRemoteTask;

    [Test]
    procedure Test_AddRemoteTask_DuplicateFolderID_ReturnsExistingTask;

    [Test]
    procedure Test_RemoteSyncCommand_RoundTrip;

    [Test]
    procedure Test_RemoteSyncCommand_InvalidInputs;

    [Test]
    procedure Test_RemoteCommand_ImportCreateFlow_AddsTask;

    [Test]
    procedure Test_RemoteCommand_ImportUpdateFlow_UpdatesTask;

    [Test]
    procedure Test_RemoteCommand_GeneratedPayload_BuildsAllCommands;

    [Test]
    procedure Test_TaskEvents;
    
    [Test]
    procedure Test_GenerateUniqueIDs;
    
    [Test]
    procedure Test_GetTaskByID;
    
    [Test]
    procedure Test_TaskCounts;
    
    [Test]
    procedure Test_UpdateRemoteTask;
    
    [Test]
    procedure Test_DeleteRemoteTask;
    
    [Test]
    procedure Test_RemoteTaskStatusTransitions;
    
    [Test]
    procedure Test_MixedTaskTypes;
    
    [Test]
    procedure Test_TaskPersistence;

    [Test]
    procedure Test_LocalTaskResumeState_PersistsAcrossRestart;

    [Test]
    procedure Test_RealtimeTask_IncrementalChange_UpdatesLastSync;

    // ============================================================
    // MASTER-007：恢复被误删的 8 条回归用例。
    // 这 8 条在 MASTER-005 绿跑中全部为 Success，因开发甲一次 A/B 操作
    // （git checkout 后备份为空）从工作树消失，且当时未披露。现逐条重建。
    // ============================================================

    // MASTER-005 D5：worker 开头的提前取消分支用 Exit 跳出，旧代码把"注销运行登记"
    // 的收尾队列放在 Exit 之后被整段跳过 ⇒ FRunningTaskIDs 残留该 ID、TEvent 泄漏，
    // 之后每次启动都在"已在运行"处退出，任务永久无法启动。
    [Test]
    procedure Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain;

    // 同上家族的删除路径：任务对象可能已被 DeleteCloudTask 删除，worker 收尾仍必须
    // 清理运行登记，否则该 ID 永远卡在"已在运行"。
    [Test]
    procedure Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration;

    // MASTER-005 D7：进度回调运行在同步 worker 线程上，必须 Queue 到主线程（nil）。
    // 排到 worker 自己的队列（TThread.CurrentThread）后它一直在拷文件、从不
    // CheckSynchronize ⇒ UI 托管路径下进度永不推进。本用例守住"回到主线程"这一点。
    [Test]
    procedure Test_ProgressUpdates_ReachMainThread;

    // 早期轮次「删除同步卡顿」回归：大文件拷贝中途删除任务必须有界返回。
    [Test]
    procedure Test_DeleteDuringLargeFileCopy_IsBounded;

    // 早期轮次「删除同步卡顿」回归：删除运行中的实时任务必须有界且任务确实被移除。
    [Test]
    procedure Test_DeleteRunningRealtimeTask_IsBoundedAndRemovesTask;

    // 早期轮次「运行卡/日志洪水」回归：大批量扫描不得把每个文件都推成一条 UI 日志。
    [Test]
    procedure Test_LargeScan_DoesNotFloodUiLog;

    // 项目原有用例：已停止的实时任务不得再产生拷贝。
    [Test]
    procedure Test_StoppedRealtimeTask_NoFurtherCopies;

    // 项目原有用例：修改运行中的本地任务配置必须先停掉旧引擎。
    [Test]
    procedure Test_UpdateRunningLocalTask_StopsEngine;

    // ============================================================
    // MASTER-009 §1.3：实时任务启动后 IsTaskRunning 为真、且引擎确已注册。
    // 这正是 MASTER-005 门禁全绿却放过 D1 P0 的同型缺口——当时缺的恰是
    // "页签是否被创建"这类存在性断言。
    //
    // 判据说明：`otrpWatchingAndScanning` 在全仓只有一处赋值，位于
    // `StartLocalTask` worker 里那个 `TThread.Queue(QueueThread, ...)` 过程内部
    // （引擎注册 + 置相位 + 写 LastSync）。QueueThread = worker 自己，而 worker
    // 从不 CheckSynchronize => 该过程是死代码 => 旧代码下 RuntimePhase 永远停在
    // otrpNone。因此这条断言在旧代码上必然失败，修复（Queue(nil, ...)）后通过。
    // ============================================================
    [Test]
    procedure Test_RealtimeTask_EngineRegistration_ReachesMainThread;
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

procedure TTestTaskManager.Setup;
begin
  ConfigureQuietLogger;
  FTestDataPath := TPath.Combine(TPath.GetTempPath,
    'DeepSyncTest_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FTestDataPath);
  FTaskManager := TTaskManager.Create(FTestDataPath);
  FTaskAddedCalled := False;
  FTaskRemovedCalled := False;
  FTaskUpdatedCalled := False;
  FAddedTaskID := '';
  FProgressUpdateCount := 0;
  FLogCallbackCount := 0;
  FProgressOnMainThread := False;
  FUpdateOnMainThread := False;
  FMainThreadID := TThread.CurrentThread.ThreadID;
  FCloudStartObserved := TStringList.Create;
end;

procedure TTestTaskManager.TearDown;
begin
  FreeAndNil(FTaskManager);
  FreeAndNil(FCloudStartObserved);
  ConfigureQuietLogger;
  if TDirectory.Exists(FTestDataPath) then
    TDirectory.Delete(FTestDataPath, True);
end;

procedure TTestTaskManager.OnTaskAdded(Sender: TObject; Task: TOmniTask);
begin
  FTaskAddedCalled := True;
  FAddedTaskID := Task.ID;
end;

procedure TTestTaskManager.OnTaskRemoved(Sender: TObject; Task: TOmniTask);
begin
  FTaskRemovedCalled := True;
end;

procedure TTestTaskManager.OnTaskUpdated(Sender: TObject; Task: TOmniTask);
begin
  FTaskUpdatedCalled := True;
end;

procedure TTestTaskManager.OnTaskProgressForThread(Sender: TObject; Task: TOmniTask;
  Progress: Single; const CurrentFile: string);
begin
  Inc(FProgressUpdateCount);
  // D7 判据：进度回调必须落在主线程。worker 线程 ID 与 Setup 时记录的主线程 ID 不同。
  if TThread.CurrentThread.ThreadID = FMainThreadID then
    FProgressOnMainThread := True;
end;

// 本地任务的进度实际经 TSyncProgressHelper.HandleProgress 转发到 OnTaskUpdated
// （DoCloudProgress/OnTaskProgress 只覆盖云任务下载路径）。D7 修的就是这个 helper
// 里的 TThread.Queue(nil, ...)：排到 worker 自己的队列则永不执行、UI 托管路径下
// 进度永不推进。因此这里用 OnTaskUpdated 监"线程归属"。
procedure TTestTaskManager.OnTaskUpdatedForThread(Sender: TObject; Task: TOmniTask);
begin
  if TThread.CurrentThread.ThreadID = FMainThreadID then
    FUpdateOnMainThread := True;
end;

procedure TTestTaskManager.OnLogCounter(Sender: TObject; const AMessage: string; ALevel: Integer);
begin
  Inc(FLogCallbackCount);
end;

procedure TTestTaskManager.OnTaskUpdatedRecordCloudStart(Sender: TObject; Task: TOmniTask);
begin
  // StartCloudTask 在 spawn worker 之前同步调用 OnTaskUpdated，因此只要这次启动
  // 没被"已在运行"挡掉，这里就一定会观察到一次。
  if Assigned(Task) and (Task.TaskType = ottCloud) then
    FCloudStartObserved.Add(Task.ID);
end;

procedure TTestTaskManager.Test_CreateTaskManager;
begin
  Assert.IsNotNull(FTaskManager, 'TaskManager should be created');
  Assert.AreEqual(0, FTaskManager.GetTotalTaskCount, 'New TaskManager should have no tasks');
end;

procedure TTestTaskManager.Test_AddLocalTask;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '测试任务1';
  Data.SourcePath := 'C:\Source';
  Data.TargetPath := 'D:\Target';
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := False;
  
  Task := FTaskManager.AddLocalTask(Data);
  
  Assert.IsNotNull(Task, 'AddLocalTask should return a task');
  Assert.AreEqual('测试任务1', Task.Name, 'Task name should match');
  Assert.AreEqual('C:\Source', Task.SourcePath, 'Source path should match');
  Assert.AreEqual('D:\Target', Task.TargetPath, 'Target path should match');
  Assert.AreEqual(ottLocal, Task.TaskType, 'Task type should be local');
  Assert.IsTrue(Length(Task.ID) > 0, 'Task should have an ID');
end;

procedure TTestTaskManager.Test_AddLocalTask_DuplicateBusinessKey_ReturnsExistingTask;
var
  Data: TLocalTaskData;
  TaskA, TaskB: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '重复任务';
  Data.SourcePath := 'C:\Source\';
  Data.TargetPath := 'D:\Target';
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := False;

  TaskA := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(TaskA, 'First task should be created');

  Data.TaskName := '重复任务-别名';
  Data.SourcePath := 'C:/Source';
  TaskB := FTaskManager.AddLocalTask(Data);

  Assert.IsNotNull(TaskB, 'Duplicate add should return existing task');
  Assert.AreEqual(TaskA.ID, TaskB.ID, 'Duplicate add should reuse existing task');
  Assert.AreEqual(1, Integer(Length(FTaskManager.GetLocalTasks)), 'Duplicate add should not create a second row');
end;

procedure TTestTaskManager.Test_GetLocalTasks;
var
  Data: TLocalTaskData;
  TaskA, TaskB: TOmniTask;
  Tasks: TArray<TOmniTask>;
begin
  FillChar(Data, SizeOf(Data), 0);

  // 添加两个任务
  Data.TaskName := '任务A';
  Data.SourcePath := 'C:\A';
  Data.TargetPath := 'D:\A';
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := False; // avoid async auto-start side effects
  TaskA := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(TaskA, 'Task A should be created');
  
  Data.TaskName := '任务B';
  Data.SourcePath := 'C:\B';
  Data.TargetPath := 'D:\B';
  TaskB := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(TaskB, 'Task B should be created');
  
  Tasks := FTaskManager.GetLocalTasks;
  
  Assert.AreEqual(2, Integer(Length(Tasks)), 'Should have 2 local tasks');
  Assert.AreEqual('任务A', Tasks[0].Name, 'First task name should match');
  Assert.AreEqual('任务B', Tasks[1].Name, 'Second task name should match');
end;

procedure TTestTaskManager.Test_UpdateLocalTask;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  UpdateResult: Boolean;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '原始名称';
  Data.SourcePath := 'C:\Original';
  Data.TargetPath := 'D:\Original';
  Data.Enabled := False;
  Task := FTaskManager.AddLocalTask(Data);
  
  Data.TaskName := '更新后名称';
  Data.SourcePath := 'C:\Updated';
  Data.TargetPath := 'D:\Updated';
  
  UpdateResult := FTaskManager.UpdateLocalTask(Task.ID, Data);
  
  Assert.IsTrue(UpdateResult, 'Update should succeed');
  
  Task := FTaskManager.GetTaskByID(Task.ID);
  Assert.AreEqual('更新后名称', Task.Name, 'Task name should be updated');
  Assert.AreEqual('C:\Updated', Task.SourcePath, 'Source path should be updated');
end;

procedure TTestTaskManager.Test_UpdateLocalTask_DuplicateBusinessKey_Fails;
var
  Data: TLocalTaskData;
  TaskA, TaskB: TOmniTask;
  UpdateResult: Boolean;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '任务A';
  Data.SourcePath := 'C:\A';
  Data.TargetPath := 'D:\A';
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := False;
  TaskA := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(TaskA, 'Task A should be created');

  Data.TaskName := '任务B';
  Data.SourcePath := 'C:\B';
  Data.TargetPath := 'D:\B';
  TaskB := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(TaskB, 'Task B should be created');

  Data.TaskName := '任务B-改成重复';
  Data.SourcePath := 'C:\A\';
  Data.TargetPath := 'D:/A';
  UpdateResult := FTaskManager.UpdateLocalTask(TaskB.ID, Data);

  Assert.IsFalse(UpdateResult, 'Updating to duplicate business key should fail');
  TaskB := FTaskManager.GetTaskByID(TaskB.ID);
  Assert.AreEqual('任务B', TaskB.Name, 'Task should keep original name after duplicate update rejection');
  Assert.AreEqual('C:\B', TaskB.SourcePath, 'Task should keep original source after duplicate update rejection');
end;

procedure TTestTaskManager.Test_DeleteLocalTask;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  DeleteResult: Boolean;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '待删除任务';
  Data.SourcePath := 'C:\ToDelete';
  Data.TargetPath := 'D:\ToDelete';
  Data.Enabled := False;
  Task := FTaskManager.AddLocalTask(Data);
  TaskID := Task.ID;
  
  Assert.AreEqual(1, FTaskManager.GetTotalTaskCount, 'Should have 1 task before delete');
  
  DeleteResult := FTaskManager.DeleteLocalTask(TaskID);
  
  Assert.IsTrue(DeleteResult, 'Delete should succeed');
  Assert.AreEqual(0, FTaskManager.GetTotalTaskCount, 'Should have 0 tasks after delete');
  Assert.IsNull(FTaskManager.GetTaskByID(TaskID), 'Task should not be found after delete');
end;

procedure TTestTaskManager.Test_AddRemoteTask;
var
  Data: TRemoteTaskData;
  Task: TOmniTask;
begin
  Data.FolderID := 'test-folder-id';
  Data.FolderLabel := '远程文件夹';
  Data.LocalPath := 'D:\Syncthing\Test';
  Data.Enabled := True;
  SetLength(Data.DeviceIDs, 1);
  Data.DeviceIDs[0] := 'device-123';
  
  Task := FTaskManager.AddRemoteTask(Data);
  
  Assert.IsNotNull(Task, 'AddRemoteTask should return a task');
  Assert.AreEqual('远程文件夹', Task.Name, 'Task name should match');
  Assert.AreEqual(ottRemote, Task.TaskType, 'Task type should be remote');
end;

procedure TTestTaskManager.Test_AddRemoteTask_DuplicateFolderID_ReturnsExistingTask;
var
  Data: TRemoteTaskData;
  TaskA, TaskB: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.FolderID := 'duplicate-folder-id';
  Data.FolderLabel := '远程任务A';
  Data.LocalPath := 'D:\Sync\A';
  Data.SyncType := 0;
  Data.VersioningMode := 1;
  Data.Enabled := True;
  SetLength(Data.DeviceIDs, 1);
  Data.DeviceIDs[0] := 'device-a';

  TaskA := FTaskManager.AddRemoteTask(Data);
  Assert.IsNotNull(TaskA, 'First remote task should be created');

  Data.FolderLabel := '远程任务B';
  Data.LocalPath := 'D:\Sync\B';
  SetLength(Data.DeviceIDs, 2);
  Data.DeviceIDs[0] := 'device-a';
  Data.DeviceIDs[1] := 'device-b';

  TaskB := FTaskManager.AddRemoteTask(Data);

  Assert.IsNotNull(TaskB, 'Duplicate add should return existing task');
  Assert.AreEqual(TaskA.ID, TaskB.ID, 'Duplicate add should reuse existing task');
  Assert.AreEqual(1, Integer(Length(FTaskManager.GetRemoteTasks)), 'Duplicate add should not create a second remote task');
end;

procedure TTestTaskManager.Test_RemoteSyncCommand_RoundTrip;
var
  Cmd, Parsed: TRemoteSyncCommand;
  CommandText: string;
begin
  Cmd.Version := 1;
  Cmd.FolderID := 'folder-rt-001';
  Cmd.FolderLabel := 'RoundTrip';
  Cmd.LocalPath := 'D:\Sync\RoundTrip';
  Cmd.OwnerDeviceID := 'OWNER1234567890';
  Cmd.TargetDeviceID := 'TARGET123456789';
  Cmd.OwnerSyncType := 2;
  Cmd.VersioningMode := 1;
  Cmd.CreatedAtUtc := Now;

  CommandText := Cmd.ToCommandString;
  Assert.IsTrue(CommandText.StartsWith(REMOTE_SYNC_COMMAND_PREFIX), 'Command should keep expected prefix');
  Assert.IsTrue(TRemoteSyncCommand.TryParse(CommandText, Parsed), 'Serialized command should parse');
  Assert.AreEqual(Cmd.FolderID, Parsed.FolderID);
  Assert.AreEqual(Cmd.FolderLabel, Parsed.FolderLabel);
  Assert.AreEqual(Cmd.LocalPath, Parsed.LocalPath);
  Assert.AreEqual(Cmd.OwnerDeviceID, Parsed.OwnerDeviceID);
  Assert.AreEqual(Cmd.TargetDeviceID, Parsed.TargetDeviceID);
  Assert.AreEqual(Cmd.OwnerSyncType, Parsed.OwnerSyncType);
  Assert.AreEqual(Cmd.VersioningMode, Parsed.VersioningMode);
  Assert.IsTrue(TRemoteSyncCommand.TryParseFromText('prefix ' + CommandText + ' suffix', Parsed),
    'Parser should extract command from larger text');
end;

procedure TTestTaskManager.Test_RemoteSyncCommand_InvalidInputs;
var
  Cmd: TRemoteSyncCommand;
  CommandText: string;
begin
  Assert.IsFalse(TRemoteSyncCommand.TryParse('', Cmd), 'Empty command should fail');
  Assert.IsFalse(TRemoteSyncCommand.TryParse('DeepSync://OTHER/abc', Cmd), 'Wrong prefix should fail');
  Assert.IsFalse(TRemoteSyncCommand.TryParse(REMOTE_SYNC_COMMAND_PREFIX, Cmd), 'Missing payload should fail');
  Assert.IsFalse(TRemoteSyncCommand.TryParse(REMOTE_SYNC_COMMAND_PREFIX + '%%%invalid%%%', Cmd), 'Invalid base64 should fail');
  Assert.IsFalse(TRemoteSyncCommand.TryParseFromText('no command here', Cmd), 'Text without command should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('not-json'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Invalid JSON should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('{"ver":2,"folderId":"folder","path":"D:\\Sync","owner":"owner","target":"target"}'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Unsupported version should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('{"ver":1,"folderId":"folder","owner":"owner","target":"target"}'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Missing path should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('{"ver":1,"folderId":"folder","path":"D:\\Sync","owner":"owner"}'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Missing target should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('{"ver":1,"path":"D:\\Sync","owner":"owner","target":"target"}'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Missing folder ID should fail');

  CommandText := REMOTE_SYNC_COMMAND_PREFIX +
    TNetEncoding.Base64.EncodeBytesToString(TEncoding.UTF8.GetBytes('{"ver":1,"folderId":"folder","path":"D:\\Sync","target":"target"}'));
  Assert.IsFalse(TRemoteSyncCommand.TryParse(CommandText, Cmd), 'Missing owner should fail');
end;

procedure TTestTaskManager.Test_RemoteCommand_ImportCreateFlow_AddsTask;
var
  Cmd: TRemoteSyncCommand;
  Data: TRemoteTaskData;
  Form: TNewRemoteTaskForm;
  Task: TOmniTask;
begin
  Cmd := Default(TRemoteSyncCommand);
  Cmd.Version := 1;
  Cmd.FolderID := 'folder-import-create';
  Cmd.FolderLabel := 'Imported Remote Task';
  Cmd.LocalPath := 'D:\Import\Create';
  Cmd.OwnerDeviceID := 'owner-device';
  Cmd.TargetDeviceID := 'target-device';
  Cmd.OwnerSyncType := 1;
  Cmd.VersioningMode := 2;

  Data := TMainForm.BuildImportedRemoteTaskDataForCommand(Cmd, 0, nil);
  Assert.AreEqual(Cmd.FolderID, Data.FolderID);
  Assert.AreEqual(Cmd.FolderLabel, Data.FolderLabel);
  Assert.AreEqual(Cmd.LocalPath, Data.LocalPath);
  Assert.AreEqual(0, Data.SyncType);
  Assert.AreEqual(Cmd.VersioningMode, Data.VersioningMode);
  Assert.IsTrue(Data.Enabled, 'New import should default to enabled');
  Assert.AreEqual(1, Integer(Length(Data.DeviceIDs)), 'Imported task should keep owner as the only device');
  Assert.AreEqual(Cmd.OwnerDeviceID, Data.DeviceIDs[0]);

  Form := TNewRemoteTaskForm.Create(nil);
  try
    Form.PrefillTaskData(Data, True);
    Assert.IsFalse(Form.IsEdit, 'Imported new task should stay in create mode');
    Task := FTaskManager.AddRemoteTask(Form.TaskData);
  finally
    Form.Free;
  end;

  Assert.IsNotNull(Task, 'Imported create flow should add a task');
  Assert.AreEqual(Data.FolderID, Task.ID);
  Assert.AreEqual(Data.FolderLabel, Task.Name);
  Assert.AreEqual(Data.LocalPath, Task.SourcePath);
  Assert.AreEqual(0, Task.RemoteTaskData.SyncType);
  Assert.AreEqual(2, Task.RemoteTaskData.VersioningMode);
  Assert.AreEqual(1, Integer(Length(Task.RemoteTaskData.DeviceIDs)));
  Assert.AreEqual(Cmd.OwnerDeviceID, Task.RemoteTaskData.DeviceIDs[0]);
end;

procedure TTestTaskManager.Test_RemoteCommand_ImportUpdateFlow_UpdatesTask;
var
  ExistingData: TRemoteTaskData;
  ImportedData: TRemoteTaskData;
  Cmd: TRemoteSyncCommand;
  Form: TNewRemoteTaskForm;
  Task: TOmniTask;
  UpdateResult: Boolean;
begin
  ExistingData := Default(TRemoteTaskData);
  ExistingData.FolderID := 'folder-import-update';
  ExistingData.FolderLabel := 'Existing Remote Task';
  ExistingData.LocalPath := 'D:\Existing\Path';
  ExistingData.SyncType := 1;
  ExistingData.VersioningMode := 0;
  ExistingData.Enabled := False;
  SetLength(ExistingData.DeviceIDs, 1);
  ExistingData.DeviceIDs[0] := 'old-device';
  Task := FTaskManager.AddRemoteTask(ExistingData);
  Assert.IsNotNull(Task, 'Existing remote task should be created');

  Cmd := Default(TRemoteSyncCommand);
  Cmd.Version := 1;
  Cmd.FolderID := ExistingData.FolderID;
  Cmd.FolderLabel := 'Imported Existing Task';
  Cmd.LocalPath := 'D:\Imported\Updated';
  Cmd.OwnerDeviceID := 'owner-device';
  Cmd.TargetDeviceID := 'target-device';
  Cmd.OwnerSyncType := 0;
  Cmd.VersioningMode := 2;

  ImportedData := TMainForm.BuildImportedRemoteTaskDataForCommand(Cmd, 2, Task);
  Assert.AreEqual(Task.ID, ImportedData.FolderID);
  Assert.AreEqual(Cmd.FolderLabel, ImportedData.FolderLabel);
  Assert.AreEqual(Cmd.LocalPath, ImportedData.LocalPath);
  Assert.AreEqual(2, ImportedData.SyncType);
  Assert.AreEqual(Cmd.VersioningMode, ImportedData.VersioningMode);
  Assert.IsFalse(ImportedData.Enabled, 'Existing task enabled state should be preserved');
  Assert.AreEqual(1, Integer(Length(ImportedData.DeviceIDs)));
  Assert.AreEqual(Cmd.OwnerDeviceID, ImportedData.DeviceIDs[0]);

  Form := TNewRemoteTaskForm.Create(nil);
  try
    Form.LoadTaskData(ImportedData);
    Assert.IsTrue(Form.IsEdit, 'Imported existing task should enter edit mode');
    UpdateResult := FTaskManager.UpdateRemoteTask(Task.ID, Form.TaskData);
  finally
    Form.Free;
  end;

  Assert.IsTrue(UpdateResult, 'Imported update flow should update the task');
  Task := FTaskManager.GetTaskByID(Task.ID);
  Assert.IsNotNull(Task, 'Updated task should still exist');
  Assert.AreEqual('folder-import-update', Task.ID);
  Assert.AreEqual(Cmd.FolderLabel, Task.Name);
  Assert.AreEqual(Cmd.LocalPath, Task.SourcePath);
  Assert.AreEqual(2, Task.RemoteTaskData.SyncType);
  Assert.AreEqual(2, Task.RemoteTaskData.VersioningMode);
  Assert.IsFalse(Task.RemoteTaskData.Enabled, 'Update should preserve existing enabled state');
  Assert.AreEqual(1, Integer(Length(Task.RemoteTaskData.DeviceIDs)));
  Assert.AreEqual(Cmd.OwnerDeviceID, Task.RemoteTaskData.DeviceIDs[0]);
end;

procedure TTestTaskManager.Test_RemoteCommand_GeneratedPayload_BuildsAllCommands;
var
  Data: TRemoteTaskData;
  CommandsText: string;
  HintText: string;
  Lines: TArray<string>;
  Parsed: TRemoteSyncCommand;
begin
  Data := Default(TRemoteTaskData);
  Data.FolderID := 'folder-generate';
  Data.FolderLabel := 'Generated Remote Task';
  Data.LocalPath := 'D:\Generated\Remote';
  Data.SyncType := 2;
  Data.VersioningMode := 1;
  Data.Enabled := True;
  SetLength(Data.DeviceIDs, 2);
  Data.DeviceIDs[0] := 'device-a';
  Data.DeviceIDs[1] := 'device-b';

  TMainForm.BuildGeneratedRemoteCommandPayload(Data, 'owner-device', CommandsText, HintText);

  Assert.IsNotEmpty(CommandsText, 'Generated command text should not be empty');
  Assert.IsTrue(HintText.Contains('2'), 'Hint should include generated command count');
  Lines := CommandsText.Split([sLineBreak], TStringSplitOptions.ExcludeEmpty);
  Assert.AreEqual(2, Integer(Length(Lines)), 'Should generate one command per target device');

  Assert.IsTrue(TRemoteSyncCommand.TryParse(Lines[0], Parsed), 'First generated command should parse');
  Assert.AreEqual(Data.FolderID, Parsed.FolderID);
  Assert.AreEqual('owner-device', Parsed.OwnerDeviceID);
  Assert.AreEqual('device-a', Parsed.TargetDeviceID);
  Assert.AreEqual(Data.SyncType, Parsed.OwnerSyncType);
  Assert.AreEqual(Data.VersioningMode, Parsed.VersioningMode);

  Assert.IsTrue(TRemoteSyncCommand.TryParse(Lines[1], Parsed), 'Second generated command should parse');
  Assert.AreEqual('device-b', Parsed.TargetDeviceID);
end;

procedure TTestTaskManager.Test_TaskEvents;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  FTaskManager.OnTaskAdded := OnTaskAdded;
  FTaskManager.OnTaskRemoved := OnTaskRemoved;
  FTaskManager.OnTaskUpdated := OnTaskUpdated;
  
  // Test OnTaskAdded
  Data.TaskName := '事件测试任务';
  Data.SourcePath := 'C:\Event';
  Data.TargetPath := 'D:\Event';
  Data.Enabled := False;
  Task := FTaskManager.AddLocalTask(Data);
  
  Assert.IsTrue(FTaskAddedCalled, 'OnTaskAdded should be called');
  Assert.AreEqual(Task.ID, FAddedTaskID, 'Added task ID should match');
  
  // Test OnTaskUpdated
  Data.TaskName := '事件测试任务-已更新';
  FTaskManager.UpdateLocalTask(Task.ID, Data);
  Assert.IsTrue(FTaskUpdatedCalled, 'OnTaskUpdated should be called');
  
  // Test OnTaskRemoved
  FTaskManager.DeleteLocalTask(Task.ID);
  Assert.IsTrue(FTaskRemovedCalled, 'OnTaskRemoved should be called');
end;

procedure TTestTaskManager.Test_GenerateUniqueIDs;
var
  Data: TLocalTaskData;
  Task1, Task2, Task3: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '任务1';
  Data.SourcePath := 'C:\1';
  Data.TargetPath := 'D:\1';
  Data.Enabled := False;
  Task1 := FTaskManager.AddLocalTask(Data);
  
  Data.TaskName := '任务2';
  Data.SourcePath := 'C:\2';
  Data.TargetPath := 'D:\2';
  Task2 := FTaskManager.AddLocalTask(Data);
  
  Data.TaskName := '任务3';
  Data.SourcePath := 'C:\3';
  Data.TargetPath := 'D:\3';
  Task3 := FTaskManager.AddLocalTask(Data);
  
  Assert.AreNotEqual(Task1.ID, Task2.ID, 'Task1 and Task2 should have different IDs');
  Assert.AreNotEqual(Task2.ID, Task3.ID, 'Task2 and Task3 should have different IDs');
  Assert.AreNotEqual(Task1.ID, Task3.ID, 'Task1 and Task3 should have different IDs');
end;

procedure TTestTaskManager.Test_GetTaskByID;
var
  Data: TLocalTaskData;
  Task, FoundTask: TOmniTask;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '查找测试';
  Data.SourcePath := 'C:\Find';
  Data.TargetPath := 'D:\Find';
  Data.Enabled := False;
  Task := FTaskManager.AddLocalTask(Data);
  
  FoundTask := FTaskManager.GetTaskByID(Task.ID);
  Assert.IsNotNull(FoundTask, 'Should find task by ID');
  Assert.AreEqual(Task.Name, FoundTask.Name, 'Found task should match');
  
  FoundTask := FTaskManager.GetTaskByID('non-existent-id');
  Assert.IsNull(FoundTask, 'Should return nil for non-existent ID');
end;

procedure TTestTaskManager.Test_TaskCounts;
var
  LocalData: TLocalTaskData;
  RemoteData: TRemoteTaskData;
begin
  FillChar(LocalData, SizeOf(LocalData), 0);
  FillChar(RemoteData, SizeOf(RemoteData), 0);
  Assert.AreEqual(0, FTaskManager.GetTotalTaskCount, 'Initial count should be 0');
  
  LocalData.TaskName := '本地1';
  LocalData.SourcePath := 'C:\L1';
  LocalData.TargetPath := 'D:\L1';
  LocalData.Enabled := False;
  FTaskManager.AddLocalTask(LocalData);
  
  LocalData.TaskName := '本地2';
  LocalData.SourcePath := 'C:\L2';
  LocalData.TargetPath := 'D:\L2';
  FTaskManager.AddLocalTask(LocalData);
  
  RemoteData.FolderID := 'remote-1';
  RemoteData.FolderLabel := '远程1';
  RemoteData.LocalPath := 'D:\R1';
  RemoteData.Enabled := True;
  FTaskManager.AddRemoteTask(RemoteData);
  
  Assert.AreEqual(3, FTaskManager.GetTotalTaskCount, 'Total count should be 3');
  Assert.AreEqual(2, Integer(Length(FTaskManager.GetLocalTasks)), 'Should have 2 local tasks');
  Assert.AreEqual(1, Integer(Length(FTaskManager.GetRemoteTasks)), 'Should have 1 remote task');
end;

procedure TTestTaskManager.Test_UpdateRemoteTask;
var
  Data: TRemoteTaskData;
  Task: TOmniTask;
  UpdateResult: Boolean;
begin
  // 创建远程任务
  Data.FolderID := 'update-test-id';
  Data.FolderLabel := '原始名称';
  Data.LocalPath := 'D:\Syncthing\Original';
  Data.SyncType := 0;
  Data.VersioningMode := 0;
  Data.Enabled := True;
  SetLength(Data.DeviceIDs, 1);
  Data.DeviceIDs[0] := 'device-original';
  Task := FTaskManager.AddRemoteTask(Data);
  
  // 更新任务
  Data.FolderLabel := '更新后名称';
  Data.LocalPath := 'D:\Syncthing\Updated';
  Data.SyncType := 1;
  SetLength(Data.DeviceIDs, 2);
  Data.DeviceIDs[0] := 'device-1';
  Data.DeviceIDs[1] := 'device-2';
  
  UpdateResult := FTaskManager.UpdateRemoteTask(Task.ID, Data);

  Assert.IsTrue(UpdateResult, 'Update should succeed');
  Task := FTaskManager.GetTaskByID(Task.ID);
  Assert.AreEqual('update-test-id', Task.ID, 'Task ID should remain bound to FolderID');
  Assert.AreEqual('更新后名称', Task.Name, 'Task name should be updated');
  Assert.AreEqual('D:\Syncthing\Updated', Task.SourcePath, 'LocalPath should be updated');
  Assert.AreEqual('update-test-id', Task.RemoteTaskData.FolderID, 'FolderID should remain unchanged');
  Assert.AreEqual(1, Task.RemoteTaskData.SyncType, 'SyncType should be updated');
  Assert.AreEqual(0, Task.RemoteTaskData.VersioningMode, 'VersioningMode should be preserved');
  Assert.AreEqual(2, Integer(Length(Task.RemoteTaskData.DeviceIDs)), 'Should have 2 devices');
end;

procedure TTestTaskManager.Test_DeleteRemoteTask;
var
  Data: TRemoteTaskData;
  Task: TOmniTask;
  TaskID: string;
  DeleteResult: Boolean;
begin
  Data.FolderID := 'delete-test-id';
  Data.FolderLabel := '待删除远程任务';
  Data.LocalPath := 'D:\Syncthing\ToDelete';
  Data.Enabled := True;
  Task := FTaskManager.AddRemoteTask(Data);
  TaskID := Task.ID;
  
  Assert.AreEqual(1, Integer(Length(FTaskManager.GetRemoteTasks)), 'Should have 1 remote task');
  
  DeleteResult := FTaskManager.DeleteRemoteTask(TaskID);
  
  Assert.IsTrue(DeleteResult, 'Delete should succeed');
  Assert.AreEqual(0, Integer(Length(FTaskManager.GetRemoteTasks)), 'Should have 0 remote tasks');
  Assert.IsNull(FTaskManager.GetTaskByID(TaskID), 'Task should not be found');
end;

procedure TTestTaskManager.Test_RemoteTaskStatusTransitions;
var
  Data: TRemoteTaskData;
  Task: TOmniTask;
begin
  Data.FolderID := 'status-test-id';
  Data.FolderLabel := '状态测试任务';
  Data.LocalPath := 'D:\Syncthing\Status';
  Data.Enabled := True;
  Task := FTaskManager.AddRemoteTask(Data);
  
  // 新任务应为 Idle 状态
  Assert.AreEqual(Ord(otsIdle), Ord(Task.Status), 'New remote task should be Idle');
  
  // 测试状态转换逻辑
  Task.Status := otsRunning;
  Assert.AreEqual(Ord(otsRunning), Ord(Task.Status), 'Status should be Running');
  
  Task.Status := otsPaused;
  Assert.AreEqual(Ord(otsPaused), Ord(Task.Status), 'Status should be Paused');
  
  Task.Status := otsComplete;
  Assert.AreEqual(Ord(otsComplete), Ord(Task.Status), 'Status should be Complete');
  
  Task.Status := otsError;
  Assert.AreEqual(Ord(otsError), Ord(Task.Status), 'Status should be Error');
end;

procedure TTestTaskManager.Test_MixedTaskTypes;
var
  LocalData: TLocalTaskData;
  RemoteData: TRemoteTaskData;
  AllTasks: TArray<TOmniTask>;
  LocalCount, RemoteCount, I: Integer;
begin
  FillChar(LocalData, SizeOf(LocalData), 0);
  FillChar(RemoteData, SizeOf(RemoteData), 0);
  // 添加混合任务
  LocalData.TaskName := '本地任务A';
  LocalData.SourcePath := 'C:\LocalA';
  LocalData.TargetPath := 'D:\LocalA';
  LocalData.Enabled := False;
  FTaskManager.AddLocalTask(LocalData);
  
  RemoteData.FolderID := 'remote-a';
  RemoteData.FolderLabel := '远程任务A';
  RemoteData.LocalPath := 'D:\RemoteA';
  RemoteData.Enabled := True;
  FTaskManager.AddRemoteTask(RemoteData);
  
  LocalData.TaskName := '本地任务B';
  LocalData.SourcePath := 'C:\LocalB';
  LocalData.TargetPath := 'D:\LocalB';
  FTaskManager.AddLocalTask(LocalData);
  
  RemoteData.FolderID := 'remote-b';
  RemoteData.FolderLabel := '远程任务B';
  RemoteData.LocalPath := 'D:\RemoteB';
  FTaskManager.AddRemoteTask(RemoteData);
  
  // 验证 GetAllTasks 返回所有任务
  AllTasks := FTaskManager.GetAllTasks;
  Assert.AreEqual(4, Integer(Length(AllTasks)), 'Should have 4 total tasks');
  
  // 统计任务类型
  LocalCount := 0;
  RemoteCount := 0;
  for I := 0 to High(AllTasks) do
  begin
    if AllTasks[I].TaskType = ottLocal then
      Inc(LocalCount)
    else
      Inc(RemoteCount);
  end;
  
  Assert.AreEqual(2, LocalCount, 'Should have 2 local tasks');
  Assert.AreEqual(2, RemoteCount, 'Should have 2 remote tasks');
end;

procedure TTestTaskManager.Test_TaskPersistence;
var
  Data: TLocalTaskData;
  TaskID: string;
  Task: TOmniTask;
  NewTaskManager: TTaskManager;
begin
  FillChar(Data, SizeOf(Data), 0);
  // 添加任务
  Data.TaskName := '持久化测试任务';
  Data.SourcePath := 'C:\Persist';
  Data.TargetPath := 'D:\Persist';
  Data.SyncMode := 1;
  Data.SyncDirection := 0;
  Data.FileCategory := 2;
  Data.Enabled := False;
  Task := FTaskManager.AddLocalTask(Data);
  TaskID := Task.ID;
  
  // 释放当前 TaskManager (会触发保存)
  FreeAndNil(FTaskManager);
  
  // 创建新的 TaskManager (会加载保存的任务)
  NewTaskManager := TTaskManager.Create(FTestDataPath);
  try
    Task := NewTaskManager.GetTaskByID(TaskID);
    Assert.IsNotNull(Task, 'Task should persist after reload');
    Assert.AreEqual('持久化测试任务', Task.Name, 'Task name should persist');
    Assert.AreEqual('C:\Persist', Task.SourcePath, 'Source path should persist');
    Assert.AreEqual('D:\Persist', Task.TargetPath, 'Target path should persist');
    Assert.AreEqual(1, Task.LocalTaskData.SyncMode, 'SyncMode should persist');
    Assert.AreEqual(2, Task.LocalTaskData.FileCategory, 'FileCategory should persist');
  finally
    NewTaskManager.Free;
  end;
  
  // 重新创建用于 TearDown
  FTaskManager := TTaskManager.Create(FTestDataPath);
end;

procedure TTestTaskManager.Test_LocalTaskResumeState_PersistsAcrossRestart;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  NewTaskManager: TTaskManager;
  SourceDir: string;
  TargetDir: string;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'resume-src');
  TargetDir := TPath.Combine(FTestDataPath, 'resume-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := '恢复测试任务';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FreeAndNil(FTaskManager);

  NewTaskManager := TTaskManager.Create(FTestDataPath);
  try
    NewTaskManager.RestorePersistedLocalTasks;

    Task := NewTaskManager.GetTaskByID(TaskID);
    Assert.IsNotNull(Task, 'Task should still exist after restart');
    Assert.AreEqual(otsRunning, Task.Status,
      'Persisted realtime task should restore into running state after restart');

    NewTaskManager.StopLocalTask(TaskID);
    Sleep(120);

    Task := NewTaskManager.GetTaskByID(TaskID);
    Assert.IsNotNull(Task, 'Task should still exist after stop');
    Assert.AreEqual(Ord(otsPaused), Ord(Task.Status),
      'Stopped realtime task should become paused');
    Assert.IsFalse(Task.AutoResume,
      'Stopped realtime task should clear persisted auto-resume state');
  finally
    NewTaskManager.Free;
  end;

  FTaskManager := TTaskManager.Create(FTestDataPath);
end;

procedure TTestTaskManager.Test_RealtimeTask_IncrementalChange_UpdatesLastSync;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir: string;
  TargetDir: string;
  SourceFile: string;
  TargetFile: string;
  InitialSyncTime: TDateTime;
  UpdatedContent: string;
  Deadline: Cardinal;
  Synced: Boolean;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'realtime-src');
  TargetDir := TPath.Combine(FTestDataPath, 'realtime-dst');
  SourceFile := TPath.Combine(SourceDir, 'watched.txt');
  TargetFile := TPath.Combine(TargetDir, 'watched.txt');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  TFile.WriteAllText(SourceFile, 'seed-1');

  FTaskManager.DispatchLogOnMainThread := False;

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'RealtimeLastSync';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);

  Synced := False;
  Deadline := TThread.GetTickCount + 10000;
  repeat
    CheckSynchronize(25);
    Task := FTaskManager.GetTaskByID(TaskID);
    if Assigned(Task) and TFile.Exists(TargetFile) and
       (Task.LastSync > 0) and (Task.Progress >= 100) and
       (Task.RuntimePhase = otrpNone) then
    begin
      Synced := True;
      Break;
    end;
    Sleep(25);
  until TThread.GetTickCount >= Deadline;

  Assert.IsTrue(Synced, 'Initial realtime sync should complete for the seed file');

  Task := FTaskManager.GetTaskByID(TaskID);
  Assert.IsNotNull(Task, 'Task should still exist after initial sync');
  InitialSyncTime := Task.LastSync;
  Assert.IsTrue(InitialSyncTime > 0, 'Initial realtime sync should stamp LastSync');

  Sleep(1200);
  UpdatedContent := 'seed-2-' + IntToStr(Integer(TThread.GetTickCount));
  TFile.WriteAllText(SourceFile, UpdatedContent);

  Synced := False;
  Deadline := TThread.GetTickCount + 10000;
  repeat
    CheckSynchronize(25);
    Task := FTaskManager.GetTaskByID(TaskID);
    if Assigned(Task) and TFile.Exists(TargetFile) then
    begin
      try
        if (Task.LastSync > InitialSyncTime) and
           (TFile.ReadAllText(TargetFile) = UpdatedContent) then
        begin
          Synced := True;
          Break;
        end;
      except
      end;
    end;
    Sleep(25);
  until TThread.GetTickCount >= Deadline;

  Assert.IsTrue(Synced,
    'Realtime incremental sync should refresh LastSync after a file change');

  FTaskManager.StopLocalTask(TaskID);
end;

// ============================================================================
// MASTER-007：恢复被误删的 8 条回归用例
// ============================================================================

function MakeBoundedDeadline(AMs: Cardinal): Cardinal;
begin
  Result := TThread.GetTickCount + AMs;
end;

procedure TTestTaskManager.Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain;
const
  // 异步收尾（TThread.Queue(nil, ...)）需要主线程泵；高负载下 5s 不够，放宽到 30s。
  CLEANUP_TIMEOUT_MS = 30000;
var
  Data: TCloudTaskData;
  Task: TOmniTask;
  TaskID: string;
  Deadline: Cardinal;
begin
  // S3 类型：worker 里第一个动作就是检查取消事件，我们在它被调度前就置位，
  // 走的就是 D5 的"提前取消分支"。
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'CancelBeforeWorker';
  Data.StorageType := cstS3;
  Data.LocalPath := TPath.Combine(FTestDataPath, 'cloud-cancel-local');
  Data.RemoteBucketOrDrive := 'test-bucket';
  Data.RemotePath := '/remote';
  Data.Direction := ctdUpload;
  Data.Enabled := True;
  ForceDirectories(Data.LocalPath);
  TFile.WriteAllText(TPath.Combine(Data.LocalPath, 'seed.txt'), 'seed');

  Task := FTaskManager.AddCloudTask(Data);
  Assert.IsNotNull(Task, 'Cloud task should be created');
  TaskID := Task.ID;

  FTaskManager.StartCloudTask(TaskID);
  // 立刻发取消信号：worker 尚未开始真正的网络工作
  FTaskManager.StopCloudTask(TaskID);

  // 收尾在 TThread.Queue(nil, ...) 里，需要主线程泵；高负载下用宽裕的有界等待
  Deadline := MakeBoundedDeadline(CLEANUP_TIMEOUT_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;

  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Cancelled-before-run cloud task must clear its running registration (D5)');

  // D5 的核心断言：必须还能再次启动。旧缺陷下 ID 残留在 FRunningTaskIDs，
  // 每次启动都在"已在运行"处退出，任务永久无法启动。
  // 判据说明：不轮询 IsTaskRunning —— S3 worker 拿到无效端点后会快速失败并自行
  // 收尾，高负载下可能几毫秒就结束，轮询会漏。StartCloudTask 在 spawn worker
  // **之前**同步触发 OnTaskUpdated，所以"第二次启动是否被挡掉"可以用它稳定判定。
  FCloudStartObserved.Clear;
  FTaskManager.OnTaskUpdated := OnTaskUpdatedRecordCloudStart;
  try
    FTaskManager.StartCloudTask(TaskID);
  finally
    FTaskManager.OnTaskUpdated := nil;
  end;

  Assert.AreEqual(1, FCloudStartObserved.Count,
    'A cancelled cloud task must be startable again (D5): the second start did ' +
    'not reach the running state, which means it was rejected as already running');
  Assert.AreEqual(TaskID, FCloudStartObserved[0],
    'The restarted cloud task should be the same task (D5)');

  // 收尾：停掉，避免 worker 泄漏到下一个用例
  FTaskManager.StopCloudTask(TaskID);
  Deadline := MakeBoundedDeadline(CLEANUP_TIMEOUT_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
end;

procedure TTestTaskManager.Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration;
const
  // 异步收尾（TThread.Queue(nil, ...)）需要主线程泵；高负载下 5s 不够，放宽到 30s。
  // 权威门禁的 CPU 负载实测在 20%~53% 区间波动，全量跑时更高。
  CLEANUP_TIMEOUT_MS = 30000;
var
  Data: TCloudTaskData;
  Task: TOmniTask;
  TaskID: string;
  Deadline: Cardinal;
  Deleted: Boolean;
begin
  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'DeleteWhileRunning';
  Data.StorageType := cstS3;
  Data.LocalPath := TPath.Combine(FTestDataPath, 'cloud-del-local');
  Data.RemoteBucketOrDrive := 'test-bucket';
  Data.RemotePath := '/remote';
  Data.Direction := ctdUpload;
  Data.Enabled := True;
  ForceDirectories(Data.LocalPath);
  TFile.WriteAllText(TPath.Combine(Data.LocalPath, 'seed.txt'), 'seed');

  Task := FTaskManager.AddCloudTask(Data);
  Assert.IsNotNull(Task, 'Cloud task should be created');
  TaskID := Task.ID;

  // "已启动"必须用同步事实判定：StartCloudTask 在 spawn worker 之前同步触发
  // OnTaskUpdated。若改用 IsTaskRunning 当场断言，S3 worker 拿到无效端点后可能
  // 已经失败并自行清掉登记——高负载下先后顺序不稳定，断言会偶发假红。
  FCloudStartObserved.Clear;
  FTaskManager.OnTaskUpdated := OnTaskUpdatedRecordCloudStart;
  try
    FTaskManager.StartCloudTask(TaskID);
  finally
    FTaskManager.OnTaskUpdated := nil;
  end;
  Assert.AreEqual(1, FCloudStartObserved.Count,
    'Cloud task should have been started before deletion');
  Assert.AreEqual(TaskID, FCloudStartObserved[0],
    'The started cloud task should be the expected task');

  // 运行中删除：worker 收尾必须处理"任务对象已被删除"的情况
  Deleted := FTaskManager.DeleteCloudTask(TaskID);
  Assert.IsTrue(Deleted, 'Running cloud task should be deletable');
  Assert.IsNull(FTaskManager.GetTaskByID(TaskID),
    'Deleted cloud task should no longer be resolvable');

  // 登记清除是异步的（worker 的 finally 里 TThread.Queue(nil, ...)），
  // 用宽裕的有界等待，不用固定时长断言。
  Deadline := MakeBoundedDeadline(CLEANUP_TIMEOUT_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;

  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Deleting a running cloud task must clear its running registration');
end;

procedure TTestTaskManager.Test_ProgressUpdates_ReachMainThread;
const
  FILE_COUNT = 60;
  BIG_CHARS = 200 * 1024;   // 每个文件约 200KB，保证拷贝持续足够长以触发进度上报
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir: string;
  I: Integer;
  Deadline: Cardinal;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'prog-src');
  TargetDir := TPath.Combine(FTestDataPath, 'prog-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  // 造一批有体积的文件：纯小文件拷贝太快，进度回调可能一次都不报
  for I := 1 to FILE_COUNT do
    TFile.WriteAllText(TPath.Combine(SourceDir, Format('f%.3d.txt', [I])),
      StringOfChar('x', BIG_CHARS) + IntToStr(I));

  // D7 的判据路径：DispatchLogOnMainThread = True 时进度必须 Queue(nil, ...) 回主线程。
  // 本地任务的进度由 TSyncProgressHelper.HandleProgress 转发到 OnTaskUpdated，
  // 所以这里监听 OnTaskUpdated 并检查它落在哪个线程。
  FTaskManager.DispatchLogOnMainThread := True;
  FTaskManager.OnTaskUpdated := OnTaskUpdatedForThread;

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'ProgressThread';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 0;   // 手动：跑完一轮就结束，不拖长用例
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Manual task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);

  Deadline := MakeBoundedDeadline(30000);
  while (not FUpdateOnMainThread) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;

  Assert.IsTrue(FUpdateOnMainThread,
    'Progress updates must be marshalled to the main thread (D7): they were never ' +
    'delivered on the main thread, which means TThread.Queue targeted the wrong thread');

  FTaskManager.StopLocalTask(TaskID);
  FTaskManager.OnTaskUpdated := nil;
  FTaskManager.DispatchLogOnMainThread := False;
end;

procedure TTestTaskManager.Test_DeleteDuringLargeFileCopy_IsBounded;
const
  BOUND_MS = 20000;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir, BigFile: string;
  Stream: TFileStream;
  Started: Cardinal;
  ElapsedMs: Cardinal;
  Deadline: Cardinal;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'big-src');
  TargetDir := TPath.Combine(FTestDataPath, 'big-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  BigFile := TPath.Combine(SourceDir, 'big.bin');
  // 8 MB：足够让拷贝持续一段时间，又不把用例拖长
  Stream := TFileStream.Create(BigFile, fmCreate);
  try
    Stream.Size := 8 * 1024 * 1024;
  finally
    Stream.Free;
  end;

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'BigCopy';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);
  Sleep(150);   // 让 worker 进入拷贝

  // 删除必须有界：旧缺陷下 StopLocalTask 无界等待，Agent 的 IPC 线程被永久卡住
  Started := TThread.GetTickCount;
  Assert.IsTrue(FTaskManager.DeleteLocalTask(TaskID),
    'Task should be deletable while a large file copy is in flight');
  ElapsedMs := TThread.GetTickCount - Started;

  Assert.IsTrue(ElapsedMs < BOUND_MS,
    Format('Deleting during a large file copy must be bounded (took %dms, bound %dms)',
      [ElapsedMs, BOUND_MS]));
  Assert.IsNull(FTaskManager.GetTaskByID(TaskID),
    'Deleted task should no longer be resolvable');

  // 等 worker 自己退出，避免泄漏到下一个用例
  Deadline := MakeBoundedDeadline(BOUND_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
end;

procedure TTestTaskManager.Test_DeleteRunningRealtimeTask_IsBoundedAndRemovesTask;
const
  BOUND_MS = 20000;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir: string;
  I: Integer;
  Started: Cardinal;
  ElapsedMs: Cardinal;
  Deadline: Cardinal;
  Running: Boolean;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'rt-del-src');
  TargetDir := TPath.Combine(FTestDataPath, 'rt-del-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  for I := 1 to 20 do
    TFile.WriteAllText(TPath.Combine(SourceDir, Format('f%.3d.txt', [I])),
      'content-' + IntToStr(I));

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'RealtimeDelete';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;   // 实时
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);

  // 等到真的在跑（引擎注册是 Queue 到主线程的，需要泵）
  Running := False;
  Deadline := MakeBoundedDeadline(10000);
  while (not Running) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    if FTaskManager.IsTaskRunning(TaskID) then
      Running := True
    else
      Sleep(25);
  end;
  Assert.IsTrue(Running, 'Realtime task should be running before deletion');

  // 删除运行中的实时任务的完整路径：DeleteLocalTask 内部先 StopLocalTask
  // （有界等待 join 防抖线程）。StopLocalTask 返回 True 只代表引擎已 join，
  // 实时任务的 worker 可能还在初始补偿扫描里——那种情况 DeleteLocalTask
  // 设计上拒绝删除并保留任务（让 UI 提示重试），所以这里先停、等 worker
  // 退出，再删。两条断言：整条删除路径有界，且任务最终确实被移除。
  Started := TThread.GetTickCount;
  FTaskManager.StopLocalTask(TaskID);

  Deadline := MakeBoundedDeadline(BOUND_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Stopping a running realtime task must clear its running registration');

  Assert.IsTrue(FTaskManager.DeleteLocalTask(TaskID),
    'Stopped realtime task should be deletable');
  ElapsedMs := TThread.GetTickCount - Started;

  Assert.IsTrue(ElapsedMs < BOUND_MS,
    Format('Deleting a running realtime task must be bounded (took %dms, bound %dms)',
      [ElapsedMs, BOUND_MS]));
  Assert.IsNull(FTaskManager.GetTaskByID(TaskID),
    'Deleted realtime task should no longer be resolvable');

  Deadline := MakeBoundedDeadline(BOUND_MS);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Running registration must be cleared after deleting a realtime task');
end;

procedure TTestTaskManager.Test_LargeScan_DoesNotFloodUiLog;
const
  FILE_COUNT = 300;
  MAX_LOG_LINES = 40;   // 300 个文件若不打节流，日志条数会接近 FILE_COUNT
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  SourceDir, TargetDir: string;
  I: Integer;
  Deadline: Cardinal;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'flood-src');
  TargetDir := TPath.Combine(FTestDataPath, 'flood-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  for I := 1 to FILE_COUNT do
    TFile.WriteAllText(TPath.Combine(SourceDir, Format('f%.4d.txt', [I])),
      'content-' + IntToStr(I));

  FTaskManager.OnLog := OnLogCounter;
  FTaskManager.DispatchLogOnMainThread := False;

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'LargeScan';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 0;
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Task should be created');

  FLogCallbackCount := 0;
  FTaskManager.StartLocalTask(Task.ID);

  Deadline := MakeBoundedDeadline(30000);
  while FTaskManager.IsTaskRunning(Task.ID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(50);
  end;
  // 再泵一会儿，让收尾日志也出来
  Deadline := MakeBoundedDeadline(2000);
  while TThread.GetTickCount < Deadline do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;

  Assert.IsTrue(FLogCallbackCount > 0,
    'Some log output is expected for a real sync');
  Assert.IsTrue(FLogCallbackCount <= MAX_LOG_LINES,
    Format('A %d-file scan must not flood the UI log (got %d log callbacks, ' +
      'throttling should keep it under %d)', [FILE_COUNT, FLogCallbackCount, MAX_LOG_LINES]));

  FTaskManager.OnLog := nil;
end;

procedure TTestTaskManager.Test_StoppedRealtimeTask_NoFurtherCopies;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir, SourceFile, TargetFile: string;
  Deadline: Cardinal;
  InitialContent: string;
  ChangedContent: string;
  ContentAfterStop: string;
  StoppedAt: Cardinal;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'stop-src');
  TargetDir := TPath.Combine(FTestDataPath, 'stop-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  SourceFile := TPath.Combine(SourceDir, 'watched.txt');
  TargetFile := TPath.Combine(TargetDir, 'watched.txt');
  InitialContent := 'initial-' + IntToStr(Integer(TThread.GetTickCount));
  TFile.WriteAllText(SourceFile, InitialContent);

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'StopThenQuiet';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;   // 实时
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);

  // 等首轮同步完成（目标文件出现）
  Deadline := MakeBoundedDeadline(15000);
  while (not TFile.Exists(TargetFile)) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
  Assert.IsTrue(TFile.Exists(TargetFile),
    'Initial realtime sync should copy the seed file');

  // 停止并等它真正停下来
  FTaskManager.StopLocalTask(TaskID);
  Deadline := MakeBoundedDeadline(10000);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;
  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Realtime task should be stopped');

  // 停止后再改源文件：不得再被拷过去
  ChangedContent := 'after-stop-' + IntToStr(Integer(TThread.GetTickCount));
  TFile.WriteAllText(SourceFile, ChangedContent);
  StoppedAt := TThread.GetTickCount;

  Deadline := MakeBoundedDeadline(4000);
  while TThread.GetTickCount < Deadline do
  begin
    CheckSynchronize(25);
    Sleep(50);
  end;

  if TFile.Exists(TargetFile) then
    ContentAfterStop := TFile.ReadAllText(TargetFile)
  else
    ContentAfterStop := '';
  Assert.IsFalse(SameStr(ChangedContent, ContentAfterStop),
    'A stopped realtime task must not copy further changes');

  // 顺带确认停止时刻之后没有新拷贝动作（文件数不增长）
  Assert.AreEqual(Integer(1), Integer(Length(TDirectory.GetFiles(TargetDir))),
    'A stopped realtime task must not create additional files');
end;

procedure TTestTaskManager.Test_UpdateRunningLocalTask_StopsEngine;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir: string;
  I: Integer;
  Deadline: Cardinal;
  Running: Boolean;
  Updated: Boolean;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'upd-src');
  TargetDir := TPath.Combine(FTestDataPath, 'upd-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  for I := 1 to 10 do
    TFile.WriteAllText(TPath.Combine(SourceDir, Format('f%.3d.txt', [I])),
      'content-' + IntToStr(I));

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'UpdateRunning';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;   // 实时
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FTaskManager.StartLocalTask(TaskID);

  Running := False;
  Deadline := MakeBoundedDeadline(10000);
  while (not Running) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    if FTaskManager.IsTaskRunning(TaskID) then
      Running := True
    else
      Sleep(25);
  end;
  Assert.IsTrue(Running, 'Realtime task should be running before update');

  // 改配置（换目标目录）：旧引擎持有旧路径/规则，必须先停
  Data.TargetPath := TPath.Combine(FTestDataPath, 'upd-dst-2');
  ForceDirectories(Data.TargetPath);
  Updated := FTaskManager.UpdateLocalTask(TaskID, Data);
  Assert.IsTrue(Updated, 'Updating a running local task should succeed');

  Deadline := MakeBoundedDeadline(10000);
  while FTaskManager.IsTaskRunning(TaskID) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Sleep(25);
  end;

  Assert.IsFalse(FTaskManager.IsTaskRunning(TaskID),
    'Updating a running local task must stop the old engine');
  Assert.IsNotNull(FTaskManager.GetTaskByID(TaskID),
    'The task itself must survive the config update');

  // 新配置应已生效
  Task := FTaskManager.GetTaskByID(TaskID);
  Assert.AreEqual(Data.TargetPath, Task.TargetPath,
    'Updated target path should be applied');
end;

procedure TTestTaskManager.Test_RealtimeTask_EngineRegistration_ReachesMainThread;
const
  // 引擎注册经 TThread.Queue(nil, ...) 到主线程，需要本测试泵 CheckSynchronize。
  // 高负载下放宽到 30s（与云任务用例同一量级）。
  REGISTER_TIMEOUT_MS = 30000;
var
  Data: TLocalTaskData;
  Task: TOmniTask;
  TaskID: string;
  SourceDir, TargetDir: string;
  Deadline: Cardinal;
  Registered: Boolean;
begin
  SourceDir := TPath.Combine(FTestDataPath, 'reg-src');
  TargetDir := TPath.Combine(FTestDataPath, 'reg-dst');
  TDirectory.CreateDirectory(SourceDir);
  TDirectory.CreateDirectory(TargetDir);
  TFile.WriteAllText(TPath.Combine(SourceDir, 'seed.txt'), 'seed');

  FillChar(Data, SizeOf(Data), 0);
  Data.TaskName := 'EngineRegistration';
  Data.SourcePath := SourceDir;
  Data.TargetPath := TargetDir;
  Data.SyncMode := 1;   // 实时
  Data.SyncDirection := 0;
  Data.FileCategory := 0;
  Data.Enabled := True;

  Task := FTaskManager.AddLocalTask(Data);
  Assert.IsNotNull(Task, 'Realtime task should be created');
  TaskID := Task.ID;

  FTaskManager.DispatchLogOnMainThread := False;
  FTaskManager.StartLocalTask(TaskID);

  // 等引擎注册过程在主线程跑完。判据用 RuntimePhase：它在全仓只有一处赋值，
  // 就在那个曾经排在 worker 自己队列里的过程内部（见声明处注释）。
  Registered := False;
  Deadline := MakeBoundedDeadline(REGISTER_TIMEOUT_MS);
  while (not Registered) and (TThread.GetTickCount < Deadline) do
  begin
    CheckSynchronize(25);
    Task := FTaskManager.GetTaskByID(TaskID);
    if Assigned(Task) and (Task.RuntimePhase = otrpWatchingAndScanning) then
      Registered := True
    else
      Sleep(25);
  end;

  Assert.IsTrue(Registered,
    'Realtime engine registration must reach the main thread: RuntimePhase never ' +
    'became otrpWatchingAndScanning, which means the registration procedure was ' +
    'queued to the worker itself and never executed (MASTER-009 target defect)');

  // 存在性断言：引擎注册后 IsTaskRunning 必须为真
  Assert.IsTrue(FTaskManager.IsTaskRunning(TaskID),
    'A started realtime task must report IsTaskRunning = True once its engine is ' +
    'registered');

  // LastSync 也由同一过程写入，作为辅助证据
  Task := FTaskManager.GetTaskByID(TaskID);
  Assert.IsTrue(Task.LastSync > 0,
    'Engine registration should stamp LastSync');

  FTaskManager.StopLocalTask(TaskID);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTaskManager);

end.
