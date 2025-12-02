unit uSyncDatabaseTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  uSyncDatabase;

type
  [TestFixture]
  TSyncDatabaseTests = class
  private
    FDbPath: string;
    FDb: TSyncDatabase;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // Connection tests
    [Test]
    procedure Test_Connect_Creates_Database;
    [Test]
    procedure Test_Reconnect_Works;

    // Task CRUD tests
    [Test]
    procedure Test_CreateTask_Returns_Valid_ID;
    [Test]
    procedure Test_GetTask_Returns_Correct_Data;
    [Test]
    procedure Test_UpdateTask_Persists_Changes;
    [Test]
    procedure Test_DeleteTask_Removes_Record;
    [Test]
    procedure Test_GetAllTasks_Returns_All;
    [Test]
    procedure Test_GetEnabledTasks_Filters_Disabled;

    // Preset tests
    [Test]
    procedure Test_CreatePreset_Returns_Valid_ID;
    [Test]
    procedure Test_GetAllPresets_Returns_Presets;
    [Test]
    procedure Test_SystemPresets_Are_Created;

    // History tests
    [Test]
    procedure Test_CreateHistory_Returns_Valid_ID;
    [Test]
    procedure Test_GetHistory_Returns_Records;

    // Transaction tests
    [Test]
    procedure Test_Transaction_Commit;
    [Test]
    procedure Test_Transaction_Rollback;

    // Thread safety tests (可选，如需可使用外部压力测试工具)
    // [Test]
    // procedure Test_Concurrent_Task_Creation;
  end;

implementation

uses
  System.Threading,
  System.SyncObjs;

procedure TSyncDatabaseTests.Setup;
begin
  FDbPath := TPath.Combine(TPath.GetTempPath, 'test_syncdb_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '.db');
  FDb := TSyncDatabase.Create(FDbPath);
  Assert.IsTrue(FDb.Connect, 'Database should connect');
end;

procedure TSyncDatabaseTests.TearDown;
begin
  if Assigned(FDb) then
  begin
    FDb.Disconnect;
    FDb.Free;
  end;
  
  // Clean up database files
  if TFile.Exists(FDbPath) then
    TFile.Delete(FDbPath);
  if TFile.Exists(FDbPath + '-wal') then
    TFile.Delete(FDbPath + '-wal');
  if TFile.Exists(FDbPath + '-shm') then
    TFile.Delete(FDbPath + '-shm');
end;

procedure TSyncDatabaseTests.Test_Connect_Creates_Database;
begin
  Assert.IsTrue(TFile.Exists(FDbPath), 'Database file should be created');
  Assert.IsTrue(FDb.IsConnected, 'Database should be connected');
end;

procedure TSyncDatabaseTests.Test_Reconnect_Works;
begin
  FDb.Disconnect;
  Assert.IsFalse(FDb.IsConnected, 'Should be disconnected');
  
  Assert.IsTrue(FDb.Connect, 'Should reconnect successfully');
  Assert.IsTrue(FDb.IsConnected, 'Should be connected again');
end;

procedure TSyncDatabaseTests.Test_CreateTask_Returns_Valid_ID;
var
  Task: TSyncTask;
  TaskID: Integer;
begin
  Task := Default(TSyncTask);
  Task.Name := 'Test Task';
  Task.SourcePath := 'C:\Source';
  Task.TargetPath := 'C:\Target';
  Task.SyncMode := smManual;
  Task.SyncDirection := sdSourceToTarget;
  Task.ConflictStrategy := csNewerPriority;
  Task.IsEnabled := True;
  Task.FilterRules := '*.tmp';
  
  TaskID := FDb.CreateSyncTask(Task);
  
  Assert.IsTrue(TaskID > 0, 'Task ID should be greater than 0');
end;

procedure TSyncDatabaseTests.Test_GetTask_Returns_Correct_Data;
var
  Task, Retrieved: TSyncTask;
  TaskID: Integer;
begin
  Task := Default(TSyncTask);
  Task.Name := 'Retrieve Test';
  Task.SourcePath := 'D:\Src';
  Task.TargetPath := 'D:\Dst';
  Task.SyncMode := smRealtime;
  Task.SyncDirection := sdBidirectional;
  Task.ConflictStrategy := csAskUser;
  Task.IsEnabled := False;
  Task.FilterRules := '*.log;*.bak';
  Task.FileType := fcDocument;
  
  TaskID := FDb.CreateSyncTask(Task);
  Retrieved := FDb.GetSyncTask(TaskID);
  
  Assert.AreEqual('Retrieve Test', Retrieved.Name);
  Assert.AreEqual('D:\Src', Retrieved.SourcePath);
  Assert.AreEqual('D:\Dst', Retrieved.TargetPath);
  Assert.AreEqual(Integer(smRealtime), Integer(Retrieved.SyncMode));
  Assert.AreEqual(Integer(sdBidirectional), Integer(Retrieved.SyncDirection));
  Assert.AreEqual(Integer(csAskUser), Integer(Retrieved.ConflictStrategy));
  Assert.IsFalse(Retrieved.IsEnabled);
  Assert.AreEqual('*.log;*.bak', Retrieved.FilterRules);
  Assert.AreEqual(Integer(fcDocument), Integer(Retrieved.FileType));
end;

procedure TSyncDatabaseTests.Test_UpdateTask_Persists_Changes;
var
  Task, Updated: TSyncTask;
  TaskID: Integer;
begin
  Task := Default(TSyncTask);
  Task.Name := 'Original Name';
  Task.SourcePath := 'C:\Old';
  Task.TargetPath := 'C:\OldDst';
  Task.IsEnabled := True;
  
  TaskID := FDb.CreateSyncTask(Task);
  
  // Update the task
  Task.TaskID := TaskID;
  Task.Name := 'Updated Name';
  Task.SourcePath := 'C:\New';
  Task.IsEnabled := False;
  
  Assert.IsTrue(FDb.UpdateSyncTask(Task), 'Update should succeed');
  
  Updated := FDb.GetSyncTask(TaskID);
  Assert.AreEqual('Updated Name', Updated.Name);
  Assert.AreEqual('C:\New', Updated.SourcePath);
  Assert.IsFalse(Updated.IsEnabled);
end;

procedure TSyncDatabaseTests.Test_DeleteTask_Removes_Record;
var
  Task, Deleted: TSyncTask;
  TaskID: Integer;
begin
  Task := Default(TSyncTask);
  Task.Name := 'Delete Me';
  Task.SourcePath := 'C:\Src';
  Task.TargetPath := 'C:\Dst';
  
  TaskID := FDb.CreateSyncTask(Task);
  Assert.IsTrue(TaskID > 0);
  
  Assert.IsTrue(FDb.DeleteSyncTask(TaskID), 'Delete should succeed');
  
  Deleted := FDb.GetSyncTask(TaskID);
  // 当前实现中，未找到任务时 TaskID 被初始化为 -1
  Assert.AreEqual(-1, Deleted.TaskID, 'Deleted task should not be found');
end;

procedure TSyncDatabaseTests.Test_GetAllTasks_Returns_All;
var
  Task: TSyncTask;
  Tasks: TArray<TSyncTask>;
  I: Integer;
begin
  // Create multiple tasks
  for I := 1 to 5 do
  begin
    Task := Default(TSyncTask);
    Task.Name := 'Task ' + IntToStr(I);
    Task.SourcePath := 'C:\Src' + IntToStr(I);
    Task.TargetPath := 'C:\Dst' + IntToStr(I);
    Task.IsEnabled := (I mod 2 = 0); // Even = enabled
    FDb.CreateSyncTask(Task);
  end;
  
  Tasks := FDb.GetAllSyncTasks;
  Assert.IsTrue(Length(Tasks) = 5, 'Should return all 5 tasks');
end;

procedure TSyncDatabaseTests.Test_GetEnabledTasks_Filters_Disabled;
var
  Task: TSyncTask;
  Tasks: TArray<TSyncTask>;
  I: Integer;
begin
  // Create 5 tasks: 2 enabled, 3 disabled
  for I := 1 to 5 do
  begin
    Task := Default(TSyncTask);
    Task.Name := 'Task ' + IntToStr(I);
    Task.SourcePath := 'C:\Src' + IntToStr(I);
    Task.TargetPath := 'C:\Dst' + IntToStr(I);
    Task.IsEnabled := (I <= 2); // First 2 enabled
    FDb.CreateSyncTask(Task);
  end;
  
  Tasks := FDb.GetEnabledSyncTasks;
  Assert.IsTrue(Length(Tasks) = 2, 'Should return only 2 enabled tasks');
end;

procedure TSyncDatabaseTests.Test_CreatePreset_Returns_Valid_ID;
var
  Preset: TSyncPreset;
  PresetID: Integer;
begin
  Preset := Default(TSyncPreset);
  Preset.Name := 'Custom Preset';
  Preset.Description := 'Test preset';
  Preset.FilterRules := '{"exclude_extensions": ["*.tmp"]}';
  Preset.ConflictStrategy := csNewerPriority;
  Preset.IsSystem := False;
  
  PresetID := FDb.CreatePreset(Preset);
  
  Assert.IsTrue(PresetID > 0, 'Preset ID should be greater than 0');
end;

procedure TSyncDatabaseTests.Test_GetAllPresets_Returns_Presets;
var
  Presets: TArray<TSyncPreset>;
begin
  Presets := FDb.GetAllPresets;
  // System presets are created on database init
  Assert.IsTrue(Length(Presets) > 0, 'Should have some presets');
end;

procedure TSyncDatabaseTests.Test_SystemPresets_Are_Created;
var
  Presets: TArray<TSyncPreset>;
  HasImagePreset: Boolean;
  P: TSyncPreset;
begin
  Presets := FDb.GetSystemPresets;
  HasImagePreset := False;
  
  for P in Presets do
  begin
    if P.Name = '图片同步' then
      HasImagePreset := True;
  end;
  
  // 当前版本默认创建 3 个系统预设：基础文件同步 / 图片同步 / 文档同步
  Assert.IsTrue(Length(Presets) >= 3, 'Should have at least 3 system presets');
  Assert.IsTrue(HasImagePreset, 'Image preset (图片同步) should exist');
end;

procedure TSyncDatabaseTests.Test_CreateHistory_Returns_Valid_ID;
var
  Task: TSyncTask;
  History: TSyncHistory;
  TaskID, HistoryID: Integer;
begin
  // First create a task
  Task := Default(TSyncTask);
  Task.Name := 'History Task';
  Task.SourcePath := 'C:\Src';
  Task.TargetPath := 'C:\Dst';
  TaskID := FDb.CreateSyncTask(Task);
  
  // Create history record
  History := Default(TSyncHistory);
  History.TaskID := TaskID;
  History.SyncType := 'manual';
  History.StartTime := Now;
  History.EndTime := Now;
  History.FilesScanned := 100;
  History.FilesCopied := 50;
  History.FilesUpdated := 10;
  History.FilesDeleted := 5;
  History.FilesSkipped := 35;
  History.BytesTransferred := 1024 * 1024;
  History.Status := 'success';
  
  HistoryID := FDb.CreateSyncHistory(History);
  
  Assert.IsTrue(HistoryID > 0, 'History ID should be greater than 0');
end;

procedure TSyncDatabaseTests.Test_GetHistory_Returns_Records;
var
  Task: TSyncTask;
  History: TSyncHistory;
  Records: TArray<TSyncHistory>;
  TaskID, I: Integer;
begin
  Task := Default(TSyncTask);
  Task.Name := 'History Test';
  Task.SourcePath := 'C:\Src';
  Task.TargetPath := 'C:\Dst';
  TaskID := FDb.CreateSyncTask(Task);
  
  // Create multiple history records
  for I := 1 to 3 do
  begin
    History := Default(TSyncHistory);
    History.TaskID := TaskID;
    History.SyncType := 'manual';
    History.StartTime := Now - I;
    History.EndTime := Now - I + 0.001;
    History.Status := 'success';
    FDb.CreateSyncHistory(History);
  end;
  
  Records := FDb.GetSyncHistory(TaskID);
  Assert.IsTrue(Length(Records) = 3, 'Should return 3 history records');
end;

procedure TSyncDatabaseTests.Test_Transaction_Commit;
var
  Task: TSyncTask;
  Tasks: TArray<TSyncTask>;
begin
  FDb.BeginTransaction;
  
  Task := Default(TSyncTask);
  Task.Name := 'Transaction Task';
  Task.SourcePath := 'C:\Src';
  Task.TargetPath := 'C:\Dst';
  FDb.CreateSyncTask(Task);
  
  FDb.CommitTransaction;
  
  Tasks := FDb.GetAllSyncTasks;
  Assert.IsTrue(Length(Tasks) >= 1, 'Task should be committed');
end;

procedure TSyncDatabaseTests.Test_Transaction_Rollback;
var
  Task: TSyncTask;
  Tasks: TArray<TSyncTask>;
  CountBefore, CountAfter: Integer;
begin
  Tasks := FDb.GetAllSyncTasks;
  CountBefore := Length(Tasks);
  
  FDb.BeginTransaction;
  
  Task := Default(TSyncTask);
  Task.Name := 'Rollback Task';
  Task.SourcePath := 'C:\Src';
  Task.TargetPath := 'C:\Dst';
  FDb.CreateSyncTask(Task);
  
  FDb.RollbackTransaction;
  
  Tasks := FDb.GetAllSyncTasks;
  CountAfter := Length(Tasks);
  
  Assert.AreEqual(CountBefore, CountAfter, 'Task should be rolled back');
end;

//procedure TSyncDatabaseTests.Test_Concurrent_Task_Creation;
//var
//  Tasks: array[0..4] of TTask;
//  IDs: array[0..4] of Integer;
//  I: Integer;
//  AllUnique: Boolean;
//begin
//  // 并发测试可以在集成环境或压力测试工具中完成，这里仅保留串行用例
//end;

initialization
  TDUnitX.RegisterTestFixture(TSyncDatabaseTests);

end.
