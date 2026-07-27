unit TestSyncDatabaseFileStates;

{*******************************************************************************
  DeepSync - 缺陷F 流式比对 DB 层契约测试

  覆盖 TSyncDatabase 缺陷F 新增两方法的车轮契约:
  - GetFileState(task, path, out state): 单行点查 (走 idx_file_states_unique_path)
  - GetFileStatePathsPaged(task, limit, last): keyset 分页扫基线 file_path

  SPW H4 注意: 本文件在 Tests/ scope 内, 严禁手写 INSERT/UPDATE/DELETE SQL 字面量
  (会触发 SCAN_DIRECT_DB_WRITE 误报)。所有 seed 一律走 TSyncDatabase 公开 API
  (UpdateFileState / BatchUpdateFileStates), 查询走被测的新 API。

  这些测用真实临时 SQLite 库 (TSyncDatabase.Create(FDBPath)+Connect), 不 mock。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.DateUtils, uSyncDatabase;

type
  [TestFixture]
  TTestSyncDatabaseFileStates = class
  private
    FTempDir: string;
    FDBPath: string;
    function MakeFileState(ATaskID: Integer; const APath: string;
      ASize: Int64; AModified: TDateTime; const AHash, AStatus: string): TFileState;
    function MakeState(ATaskID: Integer; const APath: string;
      ASize: Int64): TFileState;
    // file_states.task_id 外键引 sync_tasks.id, seed 前必须先建任务拿真 TaskID。
    function CreateTask(DB: TSyncDatabase; const AName: string): Integer;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // GetFileState 契约
    [Test]
    procedure Test_GetFileState_Hit_PreservesOriginalCase;

    [Test]
    procedure Test_GetFileState_Miss_NoThrow;

    [Test]
    procedure Test_GetFileState_CaseSensitiveMiss;

    // GetFileStatePathsPaged 契约
    [Test]
    procedure Test_Paged_FirstPageBoundary;

    [Test]
    procedure Test_Paged_NextPageNoDupAtBoundary;

    [Test]
    procedure Test_Paged_LastPageEmptyTerminates;

    [Test]
    procedure Test_Paged_EmptyTaskReturnsEmpty;

    [Test]
    procedure Test_Paged_StableUnderConcurrentInsert;
  end;

implementation

{ TTestSyncDatabaseFileStates }

procedure TTestSyncDatabaseFileStates.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncF_' + TGUID.NewGuid.ToString);
  FTempDir := StringReplace(FTempDir, '{', '', [rfReplaceAll]);
  FTempDir := StringReplace(FTempDir, '}', '', [rfReplaceAll]);
  ForceDirectories(FTempDir);
  FDBPath := TPath.Combine(FTempDir, 'test_fs.db');
end;

procedure TTestSyncDatabaseFileStates.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
    end;
  end;
end;

function TTestSyncDatabaseFileStates.MakeFileState(ATaskID: Integer;
  const APath: string; ASize: Int64; AModified: TDateTime;
  const AHash, AStatus: string): TFileState;
begin
  Result := Default(TFileState);
  Result.TaskID := ATaskID;
  Result.FilePath := APath;
  Result.FileHash := AHash;
  Result.FileSize := ASize;
  Result.ModifiedTime := AModified;
  Result.LastSyncTime := Now;
  Result.SyncStatus := AStatus;
  Result.ExistsInSource := True;
  Result.ExistsInTarget := True;
end;

function TTestSyncDatabaseFileStates.MakeState(ATaskID: Integer;
  const APath: string; ASize: Int64): TFileState;
begin
  Result := MakeFileState(ATaskID, APath, ASize, EncodeDate(2026, 1, 5),
    'sha256:dummy', 'synced');
end;

function TTestSyncDatabaseFileStates.CreateTask(DB: TSyncDatabase;
  const AName: string): Integer;
var
  DBTask: uSyncDatabase.TSyncTask;
begin
  // file_states.task_id 外键引 sync_tasks.id。seed 前必建任务拿真 ID
  //   (CreateSyncTask 不接受调用方指定的 ID, 返自增 id)。
  DBTask := Default(uSyncDatabase.TSyncTask);
  DBTask.Name := AName;
  DBTask.SourcePath := FTempDir;
  DBTask.TargetPath := FTempDir;
  DBTask.SyncMode := uSyncDatabase.smManual;
  DBTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
  DBTask.IsEnabled := True;
  Result := DB.CreateSyncTask(DBTask);
  Assert.IsTrue(Result > 0, 'CreateSyncTask returned id > 0');
end;

{ GetFileState 契约 }

procedure TTestSyncDatabaseFileStates.Test_GetFileState_Hit_PreservesOriginalCase;
var
  DB: TSyncDatabase;
  St: TFileStateCache;
  Path: string;
  TID: Integer;
begin
  // 证明点查命中后, AFileState.FilePath 保留列里存的原大小写 (大小写混合)
  Path := 'docs\API_Reference.md';
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'HitCase');
    Assert.IsTrue(DB.UpdateFileState(MakeFileState(TID, Path, 4096,
      EncodeDate(2026, 2, 3), 'sha256:abc', 'synced')), 'seed UpdateFileState');

    Assert.IsTrue(DB.GetFileState(TID, Path, St), 'GetFileState should hit');
    Assert.AreEqual<string>(Path, St.FilePath, 'FilePath preserves original case');
    Assert.AreEqual<Int64>(Int64(4096), St.FileSize, 'FileSize roundtrip');
    Assert.IsTrue(St.IsSynced, 'IsSynced true for status=synced');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_GetFileState_Miss_NoThrow;
var
  DB: TSyncDatabase;
  St: TFileStateCache;
  TID: Integer;
begin
  // 无此 path: 返 False 不抛异常, out 参数为 Default (FilePath='')
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'MissCase');
    Assert.IsFalse(DB.GetFileState(TID, 'does\not\exist.txt', St),
      'missing path returns False');
    Assert.AreEqual<string>('', St.FilePath, 'default FilePath on miss');
    Assert.AreEqual<Int64>(Int64(0), St.FileSize, 'default FileSize on miss');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_GetFileState_CaseSensitiveMiss;
var
  DB: TSyncDatabase;
  St: TFileStateCache;
  TID: Integer;
begin
  // 证明 idx_file_states_unique_path BINARY collation: 存 'Docs\X.md',
  //   查 'docs\X.md' (仅大小写不同) → miss。ScanOnly 流式路径必须传原大小写。
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'CaseCase');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'Docs\X.md', 100)),
      'seed original-case');

    Assert.IsFalse(DB.GetFileState(TID, 'docs\X.md', St),
      'case-sensitive index: different case must miss');
    Assert.IsTrue(DB.GetFileState(TID, 'Docs\X.md', St),
      'exact original case must hit');
  finally
    DB.Free;
  end;
end;

{ GetFileStatePathsPaged 契约 }

procedure TTestSyncDatabaseFileStates.Test_Paged_FirstPageBoundary;
var
  DB: TSyncDatabase;
  Page: TArray<string>;
  TID: Integer;
begin
  // limit=2, last='' → 首页取按字典序最小的前 2 条
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'Pg1Case');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.txt', 1)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'b.txt', 1)), 'seed b');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'c.txt', 1)), 'seed c');

    Page := DB.GetFileStatePathsPaged(TID, 2, '');
    Assert.AreEqual<Integer>(2, Length(Page), 'first page size 2');
    Assert.AreEqual<string>('a.txt', Page[0], 'page[0]=a.txt');
    Assert.AreEqual<string>('b.txt', Page[1], 'page[1]=b.txt');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_Paged_NextPageNoDupAtBoundary;
var
  DB: TSyncDatabase;
  Page: TArray<string>;
  TID: Integer;
begin
  // last='b.txt' (前一页末条) 作严格 > 下界 → 下一页不能重复含 b.txt
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'Pg2Case');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.txt', 1)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'b.txt', 1)), 'seed b');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'c.txt', 1)), 'seed c');

    Page := DB.GetFileStatePathsPaged(TID, 2, 'b.txt');
    Assert.AreEqual<Integer>(1, Length(Page), 'next page size 1 (only c.txt remains)');
    Assert.AreEqual<string>('c.txt', Page[0], 'page[0]=c.txt, b.txt not repeated');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_Paged_LastPageEmptyTerminates;
var
  DB: TSyncDatabase;
  Page: TArray<string>;
  TID: Integer;
begin
  // last 等于或越过最大 key → 返空数组 (上层据此判末页终止遍历)
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'PgEndCase');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'a.txt', 1)), 'seed a');
    Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'b.txt', 1)), 'seed b');

    Page := DB.GetFileStatePathsPaged(TID, 10, 'b.txt');
    Assert.AreEqual<Integer>(0, Length(Page), 'past-last cursor returns empty');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_Paged_EmptyTaskReturnsEmpty;
var
  DB: TSyncDatabase;
  Page: TArray<string>;
  TID: Integer;
begin
  // 任务存在但无任何 file_states 行 → 空数组 (不抛)
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'DB connect');
    TID := CreateTask(DB, 'EmptyCase');   // 建任务但不 seed 任何 file_state
    Page := DB.GetFileStatePathsPaged(TID, 10, '');
    Assert.AreEqual<Integer>(0, Length(Page), 'task with no rows returns empty');
  finally
    DB.Free;
  end;
end;

procedure TTestSyncDatabaseFileStates.Test_Paged_StableUnderConcurrentInsert;
var
  DB: TSyncDatabase;
  Collected: TStringList;
  Page: TArray<string>;
  LastPath: string;
  TID: Integer;
  S: string;
begin
  // keyset 游标在遍历中插入新行 (> 当前 last) 会被后续页正确捕到,
  //   且已取页无丢无重。模拟 ScanOnly deleted 扫描中 file_states 持续写入。
  Collected := TStringList.Create;
  Collected.Sorted := False;
  try
    DB := TSyncDatabase.Create(FDBPath);
    try
      Assert.IsTrue(DB.Connect, 'DB connect');
      TID := CreateTask(DB, 'ConcCase');
      Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'm01.bin', 1)), 'seed m01');
      Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'm02.bin', 1)), 'seed m02');

      // page=1: 拉到 m02 后插入 m03 (> m02, 会被后续页捕到)
      LastPath := '';
      while True do
      begin
        Page := DB.GetFileStatePathsPaged(TID, 1, LastPath);
        if Length(Page) = 0 then
          Break;
        Assert.AreEqual<Integer>(1, Length(Page), 'page size exactly 1');
        Assert.IsFalse(Collected.IndexOf(Page[0]) >= 0,
          'no duplicate across pages: ' + Page[0]);
        Collected.Add(Page[0]);
        LastPath := Page[0];
        if (LastPath = 'm02.bin') then
        begin
          // 遍历进行中插入: 模拟扫描期间其他路径写入该任务一条新基线行
          Assert.IsTrue(DB.UpdateFileState(MakeState(TID, 'm03.bin', 1)),
            'concurrent insert m03 while paging');
        end;
      end;

      // 期望全收齐, 无丢无重, m03 被后续页捕到
      Assert.IsTrue(Collected.Count >= 3, 'collected >= 3 (incl m03 inserted mid-scan)');
      Assert.IsTrue(Collected.IndexOf('m01.bin') >= 0, 'm01 collected');
      Assert.IsTrue(Collected.IndexOf('m02.bin') >= 0, 'm02 collected');
      Assert.IsTrue(Collected.IndexOf('m03.bin') >= 0,
        'm03 (inserted during paging) collected');
      for S in Collected do
        Assert.IsTrue(Pos('m0', S) = 1, 'all collected keys are m0x seeds');
    finally
      DB.Free;
    end;
  finally
    Collected.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncDatabaseFileStates);

end.
