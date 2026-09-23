unit TestTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils, System.NetEncoding,
  uTaskManager, uNewLocalTaskForm, uNewRemoteTaskForm, uRemoteSyncCommand, uMainForm,
  uTaskContracts,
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
    procedure OnTaskAdded(Sender: TObject; Task: TOmniTask);
    procedure OnTaskRemoved(Sender: TObject; Task: TOmniTask);
    procedure OnTaskUpdated(Sender: TObject; Task: TOmniTask);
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
end;

procedure TTestTaskManager.TearDown;
begin
  FreeAndNil(FTaskManager);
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

initialization
  TDUnitX.RegisterTestFixture(TTestTaskManager);

end.
