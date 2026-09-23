unit TestTaskContracts;

{*******************************************************************************
  DeepSync - WO-20260922-0276 任务契约下沉 + file_states 死数据清理契约测试

  覆盖契约 RZC-20260923-0276 的 REQ-003/REQ-004/REQ-005/REQ-006:

  REQ-003  FilterRules/UseDefaultExcludes 全链路反序列化不丢失
           - DB 段:      TSyncTask -> sync_tasks -> GetSyncTask
           - Agent IPC 段: payload JSON -> TOmniAgentSupervisor.FillTaskFromJSON
  REQ-004  死数据识别与引擎实际生效的排除规则同一口径
           (任务 filter_rules + use_default_excludes + 出厂默认集)
  REQ-005  dry-run (PreviewExcludedFileStates) 严禁发生任何 DELETE
  REQ-006  实际删除按 task_id 分批并在事务内执行, 只删判死行, 不留半清状态

  SPW H4 注意: 本文件在 Tests/ scope 内, 严禁手写 INSERT/UPDATE/DELETE SQL 字面量
  (会触发 SCAN_DIRECT_DB_WRITE 误报)。所有 seed 一律走 TSyncDatabase 公开 API
  (CreateSyncTask / UpdateFileState), 查询走被测的新 API。

  这些测用真实临时 SQLite 库 (TSyncDatabase.Create(FDBPath)+Connect), 不 mock。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.JSON,
  System.Generics.Collections, System.IOUtils,
  uSyncDatabase, uTaskContracts, uTaskManager, uAgentSupervisor;

type
  [TestFixture]
  TTestTaskContracts = class
  private
    FTempDir: string;
    FDBPath: string;
    function MakeState(ATaskID: Integer; const APath: string;
      ASize: Int64): TFileState;
    // file_states.task_id 外键引 sync_tasks.id, seed 前必须先建任务拿真 TaskID
    function CreateTask(DB: TSyncDatabase; const AName: string;
      const AFilterRules: string; AUseDefaultExcludes: Boolean): Integer;
    function CountStates(DB: TSyncDatabase; ATaskID: Integer): Integer;
    function ContainsPath(const APaths: TArray<TDeadFileState>;
      const APath: string; out AMatchedRule: string): Boolean;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    { REQ-003: 契约字段全链路 }
    [Test]
    procedure Test_LocalTaskData_FilterRules_RoundTrip_Database;

    [Test]
    procedure Test_LocalTaskData_FilterRules_Survive_AgentIpcDeserialize;

    [Test]
    procedure Test_LocalTaskData_UseDefaultExcludes_DefaultsTrue_WhenAbsentFromPayload;

    { REQ-004: 死数据识别口径 }
    [Test]
    procedure Test_DeadData_IdentifiesOnlyExcludedPaths;

    [Test]
    procedure Test_DeadData_HonoursTaskSpecificRules_NotOneGlobalSet;

    [Test]
    procedure Test_DeadData_UseDefaultExcludesFalse_SparesDefaultMatches;

    { REQ-005 / AC-004: dry-run 不删除 }
    [Test]
    procedure Test_Preview_DoesNotDelete_AnyRow;

    [Test]
    procedure Test_Preview_OnCleanDatabase_ReturnsEmpty;

    { REQ-006: 显式删除语义 }
    [Test]
    procedure Test_DeleteExcluded_RemovesOnlyDeadRows;

    [Test]
    procedure Test_DeleteExcluded_IsIdempotent;
  end;

implementation

procedure TTestTaskContracts.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncC_' + TGUID.NewGuid.ToString);
  FTempDir := StringReplace(FTempDir, '{', '', [rfReplaceAll]);
  FTempDir := StringReplace(FTempDir, '}', '', [rfReplaceAll]);
  ForceDirectories(FTempDir);
  FDBPath := TPath.Combine(FTempDir, 'test_contract.db');
end;

procedure TTestTaskContracts.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
    end;
  end;
end;

function TTestTaskContracts.MakeState(ATaskID: Integer; const APath: string;
  ASize: Int64): TFileState;
begin
  Result := Default(TFileState);
  Result.TaskID := ATaskID;
  Result.FilePath := APath;
  Result.FileHash := 'sha256:dummy';
  Result.FileSize := ASize;
  Result.ModifiedTime := EncodeDate(2026, 1, 5);
  Result.LastSyncTime := Now;
  Result.SyncStatus := 'synced';
  Result.ExistsInSource := True;
  Result.ExistsInTarget := True;
end;

function TTestTaskContracts.CreateTask(DB: TSyncDatabase; const AName: string;
  const AFilterRules: string; AUseDefaultExcludes: Boolean): Integer;
var
  DBTask: uSyncDatabase.TSyncTask;
  TaskDir: string;
begin
  // 每个任务用独立目录: sync_tasks 有 idx_sync_tasks_unique_local
  //   (source_path,target_path) 唯一约束, 共享目录会直接撞约束
  TaskDir := TPath.Combine(FTempDir, AName);
  ForceDirectories(TaskDir);
  DBTask := Default(uSyncDatabase.TSyncTask);
  DBTask.Name := AName;
  DBTask.SourcePath := TaskDir;
  DBTask.TargetPath := TPath.Combine(TaskDir, 'target');
  DBTask.SyncMode := uSyncDatabase.smManual;
  DBTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
  DBTask.IsEnabled := True;
  DBTask.FilterRules := AFilterRules;
  DBTask.UseDefaultExcludes := AUseDefaultExcludes;
  Result := DB.CreateSyncTask(DBTask);
  Assert.IsTrue(Result > 0, 'CreateSyncTask returned id > 0');
end;

function TTestTaskContracts.CountStates(DB: TSyncDatabase;
  ATaskID: Integer): Integer;
begin
  Result := Length(DB.GetFileStates(ATaskID));
end;

function TTestTaskContracts.ContainsPath(const APaths: TArray<TDeadFileState>;
  const APath: string; out AMatchedRule: string): Boolean;
var
  I: Integer;
begin
  AMatchedRule := '';
  for I := 0 to High(APaths) do
    if APaths[I].FilePath = APath then
    begin
      AMatchedRule := APaths[I].MatchedRule;
      Exit(True);
    end;
  Result := False;
end;

{ REQ-003: DB 段 }

procedure TTestTaskContracts.Test_LocalTaskData_FilterRules_RoundTrip_Database;
var
  DB: TSyncDatabase;
  Task: uSyncDatabase.TSyncTask;
  Read: uSyncDatabase.TSyncTask;
  TID: Integer;
  Rules: string;
begin
  Rules := '*.tmp' + #10 + 'build/';
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'RoundTrip', Rules, False);

    Task := DB.GetSyncTask(TID);
    Assert.AreEqual<string>(Rules, Task.FilterRules,
      'FilterRules survives DB round-trip verbatim');
    Assert.IsFalse(Task.UseDefaultExcludes,
      'UseDefaultExcludes=False survives DB round-trip');

    Read := DB.GetSyncTask(TID);
    Assert.AreEqual<string>(Rules, Read.FilterRules,
      'FilterRules stable across repeated reads');
    Assert.IsFalse(Read.UseDefaultExcludes,
      'UseDefaultExcludes stable across repeated reads');
  finally
    DB.Free;
  end;
end;

{ REQ-003: Agent IPC 段 }

procedure TTestTaskContracts.Test_LocalTaskData_FilterRules_Survive_AgentIpcDeserialize;
var
  Payload, Item: TJSONObject;
  Items: TJSONArray;
  Tasks: TObjectList<TOmniTask>;
  Rules: string;
begin
  // 走真实 IPC 载荷形状 {"items":[<task>...]}, 经公开入口
  //   TOmniAgentSupervisor.BuildTaskListFromPayload 反序列化。
  Rules := '*.log;node_modules/';
  Payload := TJSONObject.Create;
  Items := TJSONArray.Create;
  try
    Item := TJSONObject.Create;
    Item.AddPair('id', 'task-1');
    Item.AddPair('taskType', 'local');
    Item.AddPair('name', 'ipc-task');
    Item.AddPair('status', 'idle');
    Item.AddPair('filterRules', Rules);
    Item.AddPair('useDefaultExcludes', TJSONBool.Create(False));
    Items.Add(Item);
    Payload.AddPair('items', Items);

    Tasks := TOmniAgentSupervisor.BuildTaskListFromPayload(Payload);
    try
      Assert.AreEqual<Integer>(1, Tasks.Count, 'one task deserialized');
      Assert.IsTrue(Tasks[0].TaskType = uTaskManager.ottLocal, 'parsed as local task');
      Assert.AreEqual<string>(Rules, Tasks[0].LocalTaskData.FilterRules,
        'filterRules survives IPC deserialize into TLocalTaskData');
      Assert.IsFalse(Tasks[0].LocalTaskData.UseDefaultExcludes,
        'useDefaultExcludes=False survives IPC deserialize');
    finally
      Tasks.Free;
    end;
  finally
    Payload.Free;
  end;
end;

procedure TTestTaskContracts.Test_LocalTaskData_UseDefaultExcludes_DefaultsTrue_WhenAbsentFromPayload;
var
  Payload, Item: TJSONObject;
  Items: TJSONArray;
  Tasks: TObjectList<TOmniTask>;
begin
  // 老 agent / 老快照不带 useDefaultExcludes 键时必须回退 True,
  //   否则旧任务会突然丢掉出厂排除集(与 uAgentSnapshotStore 的默认值一致)
  Payload := TJSONObject.Create;
  Items := TJSONArray.Create;
  try
    Item := TJSONObject.Create;
    Item.AddPair('id', 'task-2');
    Item.AddPair('taskType', 'local');
    Item.AddPair('name', 'legacy-task');
    Item.AddPair('status', 'idle');
    Items.Add(Item);
    Payload.AddPair('items', Items);

    Tasks := TOmniAgentSupervisor.BuildTaskListFromPayload(Payload);
    try
      Assert.AreEqual<Integer>(1, Tasks.Count, 'one task deserialized');
      Assert.IsTrue(Tasks[0].LocalTaskData.UseDefaultExcludes,
        'missing useDefaultExcludes in payload must default to True');
    finally
      Tasks.Free;
    end;
  finally
    Payload.Free;
  end;
end;

{ REQ-004: 死数据识别口径 }

procedure TTestTaskContracts.Test_DeadData_IdentifiesOnlyExcludedPaths;
var
  DB: TSyncDatabase;
  Dead: TArray<TDeadFileState>;
  TID: Integer;
  Matched: string;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    // 任务规则只加 *.tmp; 其余默认排除集仍生效
    TID := CreateTask(DB, 'Identify', '*.tmp', True);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'keep.txt', 10)), 'seed keep');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'junk.tmp', 20)), 'seed junk');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'build\x.dcu', 30)), 'seed dcu');

    Dead := DB.PreviewExcludedFileStates(TID);

    Assert.AreEqual<Integer>(2, Length(Dead), 'exactly 2 dead rows');
    Assert.IsTrue(ContainsPath(Dead, 'junk.tmp', Matched), 'junk.tmp is dead');
    Assert.AreEqual<string>('*.tmp', Matched, 'junk.tmp matched the task rule');
    Assert.IsTrue(ContainsPath(Dead, 'build\x.dcu', Matched),
      'build\x.dcu is dead via default excludes');
    Assert.AreEqual<string>('build/', Matched,
      'build\x.dcu matched the factory default exclude');
    Assert.IsFalse(ContainsPath(Dead, 'keep.txt', Matched),
      'keep.txt must not be flagged dead');
  finally
    DB.Free;
  end;
end;

procedure TTestTaskContracts.Test_DeadData_HonoursTaskSpecificRules_NotOneGlobalSet;
var
  DB: TSyncDatabase;
  DeadA, DeadB: TArray<TDeadFileState>;
  TIDA, TIDB: Integer;
  Matched: string;
begin
  // 同一路径 'a.md' 在 A 任务是死数据, 在 B 任务不是 ——
  // 证明规则集逐任务解析, 没有用一个全局规则集套所有行
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TIDA := CreateTask(DB, 'TaskA', '*.md', False);
    TIDB := CreateTask(DB, 'TaskB', '', False);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TIDA, 'a.md', 10)), 'seed A a.md');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TIDB, 'a.md', 10)), 'seed B a.md');

    DeadA := DB.PreviewExcludedFileStates(TIDA);
    DeadB := DB.PreviewExcludedFileStates(TIDB);

    Assert.AreEqual<Integer>(1, Length(DeadA), 'TaskA flags a.md');
    Assert.IsTrue(ContainsPath(DeadA, 'a.md', Matched), 'a.md dead in TaskA');
    Assert.AreEqual<string>('*.md', Matched, 'matched TaskA rule *.md');
    Assert.AreEqual<Integer>(0, Length(DeadB),
      'TaskB has no rules -> a.md is not dead there');
  finally
    DB.Free;
  end;
end;

procedure TTestTaskContracts.Test_DeadData_UseDefaultExcludesFalse_SparesDefaultMatches;
var
  DB: TSyncDatabase;
  Dead: TArray<TDeadFileState>;
  TID: Integer;
  Matched: string;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    // 关闭出厂排除集后, 只有任务自身规则生效
    TID := CreateTask(DB, 'NoDefaults', '*.tmp', False);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'x.dcu', 10)), 'seed dcu');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'y.tmp', 10)), 'seed tmp');

    Dead := DB.PreviewExcludedFileStates(TID);

    Assert.AreEqual<Integer>(1, Length(Dead), 'only the task-rule match is dead');
    Assert.IsTrue(ContainsPath(Dead, 'y.tmp', Matched), 'y.tmp dead via task rule');
    Assert.IsFalse(ContainsPath(Dead, 'x.dcu', Matched),
      'x.dcu spared because factory defaults are off for this task');
  finally
    DB.Free;
  end;
end;

{ REQ-005 / AC-004: dry-run 不删除 }

procedure TTestTaskContracts.Test_Preview_DoesNotDelete_AnyRow;
var
  DB: TSyncDatabase;
  Dead: TArray<TDeadFileState>;
  TID: Integer;
  Before, After: Integer;
begin
  // REQ-005 硬断言: 预览两次, 行数必须一列不减, 且第二次预览结果不变
  //   (若 Preview 内部发生任何 DELETE, 第二次就会少行)
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'DryRun', '*.tmp', True);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'keep.txt', 10)), 'seed keep');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.tmp', 10)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'b.tmp', 10)), 'seed b');

    Before := CountStates(DB, TID);
    Dead := DB.PreviewExcludedFileStates(TID);
    Assert.AreEqual<Integer>(2, Length(Dead), 'preview reports 2 dead rows');
    After := CountStates(DB, TID);
    Assert.AreEqual<Integer>(Before, After,
      'REQ-005: dry-run must not delete any file_states row');

    Dead := DB.PreviewExcludedFileStates(TID);
    Assert.AreEqual<Integer>(2, Length(Dead),
      'REQ-005: repeated preview still reports the same dead rows');
    Assert.AreEqual<Integer>(Before, CountStates(DB, TID),
      'REQ-005: row count still unchanged after second preview');
  finally
    DB.Free;
  end;
end;

procedure TTestTaskContracts.Test_Preview_OnCleanDatabase_ReturnsEmpty;
var
  DB: TSyncDatabase;
  Dead: TArray<TDeadFileState>;
  TID: Integer;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'Clean', '', True);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'keep.txt', 10)), 'seed keep');

    Dead := DB.PreviewExcludedFileStates(TID);
    Assert.AreEqual<Integer>(0, Length(Dead), 'no dead rows on a clean database');
    Assert.AreEqual<Integer>(0, DB.DeleteExcludedFileStates(TID),
      'nothing to delete on a clean database');
  finally
    DB.Free;
  end;
end;

{ REQ-006: 显式删除语义 }

procedure TTestTaskContracts.Test_DeleteExcluded_RemovesOnlyDeadRows;
var
  DB: TSyncDatabase;
  Dead: TArray<TDeadFileState>;
  TID: Integer;
  Remaining: TArray<TFileState>;
  I: Integer;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'Delete', '*.tmp', True);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'keep.txt', 10)), 'seed keep');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.tmp', 10)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'build\x.dcu', 10)), 'seed dcu');

    Dead := DB.PreviewExcludedFileStates(TID);
    Assert.AreEqual<Integer>(2, Length(Dead), '2 dead rows before delete');

    Assert.AreEqual<Integer>(2, DB.DeleteExcludedFileStates(TID),
      'deleted row count equals preview count');

    Remaining := DB.GetFileStates(TID);
    Assert.AreEqual<Integer>(1, Length(Remaining), 'exactly the live row survives');
    Assert.AreEqual<string>('keep.txt', Remaining[0].FilePath,
      'the surviving row is the non-excluded one');
    for I := 0 to High(Remaining) do
      Assert.AreNotEqual<string>('a.tmp', Remaining[I].FilePath,
        'dead row a.tmp must be gone');
  finally
    DB.Free;
  end;
end;

procedure TTestTaskContracts.Test_DeleteExcluded_IsIdempotent;
var
  DB: TSyncDatabase;
  TID: Integer;
begin
  // 中断后重跑不得二次误删: 第一轮删净后, 第二轮必须报告 0
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'Idem', '*.tmp', True);
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.tmp', 10)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'b.tmp', 10)), 'seed b');

    Assert.AreEqual<Integer>(2, DB.DeleteExcludedFileStates(TID), 'first pass deletes 2');
    Assert.AreEqual<Integer>(0, DB.DeleteExcludedFileStates(TID),
      'second pass finds nothing left to delete');
    Assert.AreEqual<Integer>(0, CountStates(DB, TID), 'no rows remain');
  finally
    DB.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTaskContracts);

end.
