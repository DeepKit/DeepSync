unit TestScanOnlyMerge;

{*******************************************************************************
  DeepSync - 缺陷F 流式归并比对 正确性契约测试

  锁定 ScanOnly 的归并语义契约 (不依赖实现是 dict+SeenKeys 还是 keyset 双游标):
  - baseline 有 A/B/C, 磁盘有 B/C/D (C 改 size)
    => deleted=[A], added=[D], modified=[C], unchanged=[B]
  - 基线行数超 SYNC_PRELOAD_FILE_STATE_LIMIT(6万) 时不再误判基线缺失
    (此条由 h3_counterfactual cf_streaming_merge 在 exe 层断言, 本单元测正确性不测阈值)

  SPW H4 注意: 本文件在 Tests/ scope 内, 严禁手写 INSERT/UPDATE/DELETE SQL 字面量
  (会触发 SCAN_DIRECT_DB_WRITE 误报)。seed 一律走 TSyncDatabase 公开 API
  (CreateSyncTask / UpdateFileState), 调用走被测的 TSyncTask.ScanOnly。
  用真实临时 SQLite 库, 不 mock。

  TDD 策略: 本测试当前对"全量 dict"实现也绿 (它测契约非实现), 重构为流式归并后仍须绿,
  即作为回归锚保护重构不破坏正确性。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.DateUtils, System.Types,
  uSyncDatabase, uSyncEngine;

type
  [TestFixture]
  TTestScanOnlyMerge = class
  private
    FTempDir: string;
    FDBPath: string;
    FDB: TSyncDatabase;
    FTaskID: Integer;
    FSourceRoot: string;
    procedure SeedFileState(const ARelPath: string; ASize: Int64; AMtime: TDateTime);
    procedure CreateDiskFile(const ARelPath: string; ASize: Int64; AMtime: TDateTime);
    function CollectScan(const AFullSnapshot: Boolean; out ABaselineMissing: Boolean):
      TArray<string>;  // 返回 ["action|relpath", ...] 便于断言
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    /// 基线 A/B/C, 磁盘 B/C/D(C改size) => deleted=[A] added=[D] modified=[C] unchanged=[B]
    [Test]
    procedure Test_Merge_DeletedAddedModifiedUnchanged;

    /// 基线非空 (count>0) 时增量模式不得返 BaselineMissing=True
    [Test]
    procedure Test_NonEmptyBaselineNotMissing;

    /// 基线真空 (count=0) 时增量模式须返 BaselineMissing=True
    [Test]
    procedure Test_EmptyBaselineMissing;
  end;

implementation

{ -- 工具: 构造相对路径 (反斜杠, 与引擎 ExtractRelativePath 输出同形) -- }
function NormRel(const S: string): string;
begin
  Result := StringReplace(S, '/', '\', [rfReplaceAll]);
end;

{ -- 工具: 从 AbsPath 取相对 LocalBase 的 key (小写反斜杠), 供断言比对 -- }
function RelKey(const ABase, AAbs: string): string;
var
  R: string;
begin
  R := ExtractRelativePath(IncludeTrailingPathDelimiter(ABase), AAbs);
  Result := LowerCase(NormRel(R));
end;

procedure TTestScanOnlyMerge.Setup;
var
  T: uSyncDatabase.TSyncTask;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'dsmergetest_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
  FSourceRoot := TPath.Combine(FTempDir, 'src');
  TDirectory.CreateDirectory(FSourceRoot);
  FDBPath := TPath.Combine(FTempDir, 'mergetest.sqlite');

  FDB := TSyncDatabase.Create(FDBPath);
  FDB.Connect;

  T := Default(uSyncDatabase.TSyncTask);
  T.Name := 'mergetest';
  T.SourcePath := FSourceRoot;
  T.TargetPath := FSourceRoot;
  T.IsEnabled := False;
  T.UseHashComparison := False;
  FTaskID := FDB.CreateSyncTask(T);
  Assert.IsTrue(FTaskID > 0, 'CreateSyncTask 返回有效 task_id');
end;

procedure TTestScanOnlyMerge.TearDown;
var
  DB: TSyncDatabase;
begin
  DB := FDB;
  FDB := nil;
  FreeAndNil(DB);
  try
    if TDirectory.Exists(FTempDir) then
      TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestScanOnlyMerge.SeedFileState(const ARelPath: string; ASize: Int64;
  AMtime: TDateTime);
var
  S: TFileState;
begin
  S := Default(TFileState);
  S.TaskID := FTaskID;
  S.FilePath := NormRel(ARelPath);
  S.FileSize := ASize;
  S.ModifiedTime := AMtime;
  S.LastSyncTime := Now;
  S.SyncStatus := 'synced';
  S.ExistsInSource := True;
  S.ExistsInTarget := True;
  Assert.IsTrue(FDB.UpdateFileState(S), 'UpdateFileState seed 失败: ' + ARelPath);
end;

procedure TTestScanOnlyMerge.CreateDiskFile(const ARelPath: string; ASize: Int64;
  AMtime: TDateTime);
var
  Full, Dir: string;
  Fs: TFileStream;
  I: Integer;
  Buf: array[0..1023] of Byte;
begin
  Full := TPath.Combine(FSourceRoot, NormRel(ARelPath));
  Dir := TPath.GetDirectoryName(Full);
  if (Dir <> '') and not TDirectory.Exists(Dir) then
    TDirectory.CreateDirectory(Dir);
  Fs := TFileStream.Create(Full, fmCreate);
  try
    // 写 ASize 字节 (填充 0)
    for I := 1 to ASize div SizeOf(Buf) do
      Fs.Write(Buf, SizeOf(Buf));
    if (ASize mod SizeOf(Buf)) > 0 then
      Fs.Write(Buf, ASize mod SizeOf(Buf));
  finally
    Fs.Free;
  end;
  TFile.SetLastWriteTime(Full, AMtime);
end;

function TTestScanOnlyMerge.CollectScan(const AFullSnapshot: Boolean;
  out ABaselineMissing: Boolean): TArray<string>;
var
  Task: uSyncEngine.TSyncTask;
  Collected: TArray<string>;
begin
  ABaselineMissing := False;
  Collected := nil;
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDB);
  try
    // Load 按 task_id 回填 SourcePath/Name 等 (引擎内部 FSourcePath 来源)
    Task.TaskID := FTaskID;
    Task.SourcePath := FSourceRoot;
    Task.TargetPath := FSourceRoot;
    Task.Name := 'mergetest';
    Task.ScanOnly(
      AFullSnapshot,
      @ABaselineMissing,
      procedure(const AAction, AAbsPath: string;
        ASize: Int64; AMtime: TDateTime; const AHash, AFromPath: string)
      var
        Entry: string;
      begin
        Entry := AAction + '|' + RelKey(FSourceRoot, AAbsPath);
        SetLength(Collected, Length(Collected) + 1);
        Collected[High(Collected)] := Entry;
      end);
  finally
    Task.Free;
  end;
  Result := Collected;
end;

procedure TTestScanOnlyMerge.Test_Merge_DeletedAddedModifiedUnchanged;
const
  CBaseSize = 100;
var
  Events: TArray<string>;

  function Has(const AAction, AKey: string): Boolean;
  var
    E: string;
  begin
    Result := False;
    for E in Events do
      if E = AAction + '|' + AKey then
        Exit(True);
  end;

var
  BaseMtime: TDateTime;
  BaselineMissing: Boolean;
  I: Integer;
begin
  // 基线: A=100B, B=100B, C=100B (同一 mtime 基线)
  BaseMtime := EncodeDate(2026, 1, 1) + EncodeTime(10, 0, 0, 0);
  SeedFileState('a.txt', CBaseSize, BaseMtime);
  SeedFileState('b.txt', CBaseSize, BaseMtime);
  SeedFileState('c.txt', CBaseSize, BaseMtime);

  // 磁盘: B=100B(同,unchanged), C=200B(改size=modified), D=50B(新增=added)
  // A 不在磁盘 => deleted
  CreateDiskFile('b.txt', CBaseSize, BaseMtime);
  CreateDiskFile('c.txt', CBaseSize * 2, BaseMtime);
  CreateDiskFile('d.txt', 50, BaseMtime);

  Events := CollectScan(False {增量}, BaselineMissing);
  Assert.IsFalse(BaselineMissing, '非空基线不应返 BaselineMissing');

  // 不应出现 unchanged 事件 (引擎仅对 added/modified/deleted 回调)
  // deleted=a, added=d, modified=c, b=无事件
  Assert.IsTrue(Has('deleted', 'a.txt'), 'missing deleted:a.txt');
  Assert.IsTrue(Has('added', 'd.txt'), 'missing added:d.txt');
  Assert.IsTrue(Has('modified', 'c.txt'), 'missing modified:c.txt');
  Assert.IsFalse(Has('added', 'b.txt'), 'b.txt 不应 added (应 unchanged 无事件)');
  Assert.IsFalse(Has('modified', 'b.txt'), 'b.txt 不应 modified');
  Assert.IsFalse(Has('deleted', 'b.txt'), 'b.txt 不应 deleted');
  Assert.IsFalse(Has('deleted', 'c.txt'), 'c.txt 不应 deleted (在磁盘)');
  Assert.IsFalse(Has('added', 'c.txt'), 'c.txt 不应 added (在基线, 是 modified)');
  Assert.IsFalse(Has('modified', 'd.txt'), 'd.txt 不应 modified (基线无, 是 added)');

  // 事件总数 = 3 (deleted a + added d + modified c)
  Assert.AreEqual<Integer>(3, Length(Events),
    '事件数应为 3, 实得 ' + IntToStr(Length(Events)));
end;

procedure TTestScanOnlyMerge.Test_NonEmptyBaselineNotMissing;
var
  Events: TArray<string>;
  BaselineMissing: Boolean;
begin
  // 基线仅 1 行 (远低于 6 万阈值, 但足以验证"有基线不报缺失")
  SeedFileState('only.txt', 10, Now);
  CreateDiskFile('only.txt', 10, Now);

  Events := CollectScan(False, BaselineMissing);
  Assert.IsFalse(BaselineMissing,
    '非空基线增量扫描不得返 BaselineMissing=True (缺陷F根因)');
end;

procedure TTestScanOnlyMerge.Test_EmptyBaselineMissing;
var
  Events: TArray<string>;
  BaselineMissing: Boolean;
begin
  // 无任何基线 + 无任何磁盘文件 => 增量模式须提示先跑 full-snapshot
  Events := CollectScan(False, BaselineMissing);
  Assert.IsTrue(BaselineMissing,
    '真空基线增量扫描须返 BaselineMissing=True (规格§6 提示先 full-snapshot)');
  Assert.AreEqual<Integer>(0, Length(Events), '基线缺失时应无任何比对事件');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScanOnlyMerge);

end.
