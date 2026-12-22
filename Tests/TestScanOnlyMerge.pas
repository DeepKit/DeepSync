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
  System.DateUtils, System.Types, System.Generics.Collections, Winapi.Windows,
  DeepBase.FS.Glob, DeepBase.FS.IndexContract, uFileScanner, uSyncDatabase,
  uSyncBaselineReconciler, uSyncHighPerfEngine, uSyncEngine;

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

    /// P0-08: 全量快照 4,999 / 5,000 / 5,001 / 12,005 边界不得丢失前批已落盘记录
    [Test]
    procedure Test_FullSnapshot_Boundaries_4999_5000_5001_12005;

    /// P0-08: 中途落盘失败 / 取消 / safe_for_reconcile=False 必须 fail-closed 保护原基线
    [Test]
    procedure Test_FailClosed_MidScanError_And_UnsafeReconcile;

    /// P0-07: DFS 与 SQLite BINARY 字节序对抗路径集零误删零误增
    [Test]
    procedure Test_Adversarial_DfsVsAscii_PathOrdering;

    /// P1-05: TranslateLegacyIgnoreToGlobs 与 TFileScanner.MatchesPattern 差分一致性
    [Test]
    procedure Test_TranslateLegacyIgnoreToGlobs_Parity;

    /// Tier-0 默认零 UAC 与 Tier-1 显式 UAC 拒绝/成功脚本路径验证
    [Test]
    procedure Test_HighPerfUacShell_And_Tier0Fallback;

    /// DS-WP1B: Tier-1 ScanTree staging、UTF16B64 解码与 SafeForReconcile=False 删除守卫
    [Test]
    procedure Test_Tier1_ScanTree_Staging_And_SafeForReconcile_Guard;

    /// DS-WP1B: Tier-1 Changes + ReconcileScopes 子树精确增删改与零变更快路径
    [Test]
    procedure Test_Tier1_Changes_ReconcileScopes_Subtree_AddModifyDelete;

    /// DS-WP1B: ResyncRequired 与 RootIdentityChanged 自动回退全量 ScanTree
    [Test]
    procedure Test_Tier1_Changes_ResyncRequired_And_RootIdentityChanged_Fallback;

    /// DS-WP1B: 安全与过渡态错误严格 Fail-Closed，严禁静默降级 Tier-0
    [Test]
    procedure Test_Tier1_FailClosed_Security_And_Transition_Errors;

    /// DS-WP1B: 仅 erServiceNotInstalled / erServiceStopped 允许回退 Tier-0
    [Test]
    procedure Test_Tier1_OnlyNotInstalledOrStopped_FallbackToTier0;

    /// DS-WP1B: 忽略规则摘要变更强制触发全量 ScanTree 重建基线
    [Test]
    procedure Test_Tier1_RuleDigestChange_TriggersResync;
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

function BucketRelPath(AIndex: Integer): string;
begin
  Result := Format('b_%3.3d\f_%5.5d.txt', [AIndex div 500, AIndex]);
end;

procedure CreateTinyFilesRange(const ARoot: string; AStartIdx, AEndIdx: Integer);
var
  I: Integer;
  Full, Dir: string;
  Fs: TFileStream;
  B: Byte;
begin
  B := Ord('x');
  for I := AStartIdx to AEndIdx do
  begin
    Full := TPath.Combine(ARoot, BucketRelPath(I));
    Dir := TPath.GetDirectoryName(Full);
    if not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    Fs := TFileStream.Create(Full, fmCreate);
    try
      Fs.Write(B, 1);
    finally
      Fs.Free;
    end;
  end;
end;

procedure TTestScanOnlyMerge.Test_FullSnapshot_Boundaries_4999_5000_5001_12005;
const
  BOUNDARIES: array[0..3] of Integer = (4999, 5000, 5001, 12005);
var
  PrevCount, TargetCount, Idx: Integer;
  BaselineMissing: Boolean;
  Cached: TFileStateCache;
begin
  PrevCount := 0;
  for Idx := Low(BOUNDARIES) to High(BOUNDARIES) do
  begin
    TargetCount := BOUNDARIES[Idx];
    CreateTinyFilesRange(FSourceRoot, PrevCount, TargetCount - 1);
    PrevCount := TargetCount;

    CollectScan(True, BaselineMissing);
    Assert.IsFalse(BaselineMissing, 'Full snapshot must not report baseline missing');
    Assert.AreEqual<Integer>(TargetCount, FDB.GetFileStateCount(FTaskID),
      Format('Full snapshot count mismatch at boundary %d', [TargetCount]));
    Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID),
      Format('Staging must be empty after commit at boundary %d', [TargetCount]));
    Assert.IsTrue(FDB.GetFileState(FTaskID, BucketRelPath(0), Cached),
      Format('First-batch file missing at boundary %d', [TargetCount]));
    Assert.IsTrue(FDB.GetFileState(FTaskID, BucketRelPath(TargetCount - 1), Cached),
      Format('Last-batch file missing at boundary %d', [TargetCount]));
  end;

  Assert.IsTrue(FDB.GetFileState(FTaskID, BucketRelPath(4999), Cached),
    'Batch-1 tail file missing after 12005 snapshot');
  Assert.IsTrue(FDB.GetFileState(FTaskID, BucketRelPath(5000), Cached),
    'Batch-2 head file missing after 12005 snapshot');
end;

procedure TTestScanOnlyMerge.Test_FailClosed_MidScanError_And_UnsafeReconcile;
const
  SEED_COUNT = 5001;
var
  BaselineMissing: Boolean;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
  Raised: Boolean;
  I, DeletedEvents, CancelCalls: Integer;
begin
  CreateTinyFilesRange(FSourceRoot, 0, SEED_COUNT - 1);
  CollectScan(True, BaselineMissing);
  Assert.AreEqual<Integer>(SEED_COUNT, FDB.GetFileStateCount(FTaskID), 'Initial seed count must be 5001');

  // (a) Simulate failure on staging flush batch #2: error propagates, staging cleared, baseline intact.
  Raised := False;
  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.FlushBatchSize := 5000;
  Req.OnBeforeStagingFlush :=
    procedure(const ABatchIndex, ABatchCount: Integer)
    begin
      if ABatchIndex = 2 then
        raise Exception.Create('Simulated batch 2 staging failure');
    end;
  try
    TSyncBaselineReconciler.Execute(Req);
  except
    on E: Exception do
      Raised := Pos('Simulated batch 2 staging failure', E.Message) > 0;
  end;
  Assert.IsTrue(Raised, 'Staging flush exception must propagate (fail-closed)');
  Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID),
    'Staging rows must be discarded on failure');
  Assert.AreEqual<Integer>(SEED_COUNT, FDB.GetFileStateCount(FTaskID),
    'Original 5001 baseline must stay intact after batch-2 error');

  // Remove 10 files so an unsafe incremental scan would falsely emit 10 deletes if not guarded.
  for I := 0 to 9 do
    TFile.Delete(TPath.Combine(FSourceRoot, BucketRelPath(I)));

  // (b) Mid-scan cancellation emits 0 deletes and keeps baseline intact.
  DeletedEvents := 0;
  CancelCalls := 0;
  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := False;
  Req.IsCancelled :=
    function: Boolean
    begin
      Inc(CancelCalls);
      Result := CancelCalls >= 2;
    end;
  Req.Callback :=
    procedure(const AAction, AAbsPath: string; ASize: Int64;
      AMtime: TDateTime; const AHash, AFromPath: string)
    begin
      if AAction = 'deleted' then
        Inc(DeletedEvents);
    end;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.Status = scCancelled, 'Cancelled scan must return scCancelled');
  Assert.IsFalse(Res.SafeForReconcile, 'Cancelled scan must mark SafeForReconcile=False');
  Assert.AreEqual<Integer>(0, DeletedEvents, 'Cancelled scan must emit 0 delete events');
  Assert.AreEqual<Integer>(0, Res.DeletedCount, 'Cancelled scan DeletedCount must be 0');
  Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID),
    'Cancelled scan must clear staging');
  Assert.AreEqual<Integer>(SEED_COUNT, FDB.GetFileStateCount(FTaskID),
    'Cancelled scan must preserve original 5001 baseline');

  // (c) ForceUnsafeForReconcile (scPartial) emits 0 deletes and keeps baseline intact.
  DeletedEvents := 0;
  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := False;
  Req.ForceUnsafeForReconcile := True;
  Req.Callback :=
    procedure(const AAction, AAbsPath: string; ASize: Int64;
      AMtime: TDateTime; const AHash, AFromPath: string)
    begin
      if AAction = 'deleted' then
        Inc(DeletedEvents);
    end;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.Status = scPartial, 'Unsafe scan must return scPartial');
  Assert.IsFalse(Res.SafeForReconcile, 'Unsafe scan must mark SafeForReconcile=False');
  Assert.AreEqual<Integer>(0, DeletedEvents, 'Unsafe scan must emit 0 delete events');
  Assert.AreEqual<Integer>(0, Res.DeletedCount, 'Unsafe scan DeletedCount must be 0');
  Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID),
    'Unsafe scan must clear staging');
  Assert.AreEqual<Integer>(SEED_COUNT, FDB.GetFileStateCount(FTaskID),
    'Unsafe scan must preserve original 5001 baseline');
end;

procedure TTestScanOnlyMerge.Test_Adversarial_DfsVsAscii_PathOrdering;
var
  BaseMtime: TDateTime;
  BaselineMissing: Boolean;
  Events: TArray<string>;

  function HasEvent(const AAction, ARel: string): Boolean;
  var
    E: string;
  begin
    Result := False;
    for E in Events do
      if E = AAction + '|' + LowerCase(NormRel(ARel)) then
      begin
        Result := True;
        Break;
      end;
  end;

begin
  BaseMtime := EncodeDate(2026, 2, 1) + EncodeTime(12, 0, 0, 0);
  CreateDiskFile('a.txt', 10, BaseMtime);
  CreateDiskFile('a-dir\z.txt', 20, BaseMtime);
  CreateDiskFile('a\b.txt', 30, BaseMtime);
  CreateDiskFile('a_file.txt', 40, BaseMtime);
  CreateDiskFile('A_Upper\x.txt', 50, BaseMtime);
  CreateDiskFile('z-1\m.txt', 60, BaseMtime);

  CollectScan(True, BaselineMissing);
  Assert.AreEqual<Integer>(6, FDB.GetFileStateCount(FTaskID), 'Initial adversarial baseline count must be 6');

  Events := CollectScan(False, BaselineMissing);
  Assert.IsFalse(BaselineMissing, 'Baseline must be present');
  Assert.AreEqual<Integer>(0, Length(Events),
    'No-op incremental on adversarial paths must yield 0 events');

  // Mixed mutation across '-' vs '\' vs '_' boundaries.
  TFile.Delete(TPath.Combine(FSourceRoot, 'a-dir\z.txt'));
  CreateDiskFile('a\b.txt', 99, IncSecond(BaseMtime, 10));
  CreateDiskFile('a-dir\new.txt', 15, BaseMtime);
  CreateDiskFile('a\c.txt', 25, BaseMtime);

  Events := CollectScan(False, BaselineMissing);
  Assert.IsTrue(HasEvent('deleted', 'a-dir\z.txt'), 'missing deleted a-dir\z.txt');
  Assert.IsTrue(HasEvent('modified', 'a\b.txt'), 'missing modified a\b.txt');
  Assert.IsTrue(HasEvent('added', 'a-dir\new.txt'), 'missing added a-dir\new.txt');
  Assert.IsTrue(HasEvent('added', 'a\c.txt'), 'missing added a\c.txt');
  Assert.AreEqual<Integer>(4, Length(Events), 'Expected exactly 4 mixed events');
  Assert.AreEqual<Integer>(7, FDB.GetFileStateCount(FTaskID), 'Updated baseline count must be 7');

  Events := CollectScan(False, BaselineMissing);
  Assert.AreEqual<Integer>(0, Length(Events), 'Follow-up incremental must converge to 0 events');
end;

procedure TTestScanOnlyMerge.Test_TranslateLegacyIgnoreToGlobs_Parity;
const
  PATTERNS: array[0..7] of string = (
    'node_modules', '.git', '*.tmp', 'sub/dir', 'bin', 'pytest-*', 'docs/*.md', 'a/b/**'
  );
  PATHS: array[0..21] of string = (
    'node_modules\pkg\index.js',
    'src\node_modules\pkg\index.js',
    'my_node_modules\index.js',
    '.git\config',
    '.gitignore',
    'repo\.git\HEAD',
    'file.tmp',
    'dir.tmp\a.txt',
    'file.tmp.bak',
    'sub\dir\a.txt',
    'x\sub\dir\b.txt',
    'my_sub\dir\a.txt',
    'sub\dir2\a.txt',
    'bin\app.exe',
    'proj\bin\x.dll',
    'cabin\room.txt',
    'pytest-123\out.log',
    'mypytest-1\out.log',
    'docs\readme.md',
    'root\docs\readme.md',
    'docs\readme.txt',
    'a\b\c\d.txt'
  );
var
  Pat, Path, ErrText: string;
  Globs: TArray<string>;
  G: string;
  LegacyMatch, GlobMatch: Boolean;
begin
  for Pat in PATTERNS do
  begin
    Globs := TranslateLegacyIgnoreToGlobs([Pat]);
    Assert.AreEqual<Integer>(1, Length(Globs), 'Expected 1 glob for pattern: ' + Pat);
    for G in Globs do
      Assert.IsTrue(TDbGlob.IsValid(G, ErrText),
        Format('Translated glob invalid for "%s" -> "%s": %s', [Pat, G, ErrText]));

    for Path in PATHS do
    begin
      LegacyMatch := TFileScanner.MatchesPattern(Path, Pat);
      GlobMatch := MatchesAnyTranslatedGlob(Path, Globs, True);
      Assert.AreEqual<Boolean>(LegacyMatch, GlobMatch,
        Format('Parity mismatch: pat="%s" glob="%s" path="%s" legacy=%s glob=%s',
          [Pat, Globs[0], Path, BoolToStr(LegacyMatch, True), BoolToStr(GlobMatch, True)]));
    end;
  end;
end;

procedure TTestScanOnlyMerge.Test_HighPerfUacShell_And_Tier0Fallback;
var
  ScriptsDir: string;
  CallCount: Integer;
  LastScript, LastParams: string;
  SimulateCancel: Boolean;
  Provider: ISyncFastIndexProvider;
  Caps: TSyncFastIndexCapabilities;
  UacRes: TSyncUacResult;
begin
  ScriptsDir := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\..\scripts'));
  Assert.IsTrue(TFile.Exists(TPath.Combine(ScriptsDir, 'enable-highperf-uac.cmd')),
    'enable-highperf-uac.cmd must exist at ' + ScriptsDir);
  Assert.IsTrue(TFile.Exists(TPath.Combine(ScriptsDir, 'disable-highperf-uac.cmd')),
    'disable-highperf-uac.cmd must exist at ' + ScriptsDir);

  CallCount := 0;
  LastScript := '';
  LastParams := '';
  SimulateCancel := True;

  Provider := TStandardTier0FallbackProvider.Create(ScriptsDir,
    function(const AScriptPath, AParameters: string; ATimeoutMs: Cardinal;
      out AExitCode: DWORD; out ACancelledByUser: Boolean; out AErrorText: string): Boolean
    begin
      Inc(CallCount);
      LastScript := AScriptPath;
      LastParams := AParameters;
      if SimulateCancel then
      begin
        AExitCode := ERROR_CANCELLED;
        ACancelledByUser := True;
        AErrorText := 'Simulated user declined UAC';
        Result := False;
      end
      else
      begin
        AExitCode := 0;
        ACancelledByUser := False;
        AErrorText := '';
        Result := True;
      end;
    end);

  Assert.IsTrue(Provider.GetEngineMode = semStandardTier0, 'Default cold-start mode must be Tier-0');
  Assert.IsTrue(Provider.QueryEffectiveMode(FSourceRoot) = semStandardTier0,
    'Effective mode must remain Tier-0 in DS-WP1A');
  Assert.IsFalse(Provider.IsAvailableForRoot('\\nonexistent-server\share\folder'),
    'UNC path must fall back to Tier-0 without crash');
  Caps := Provider.ProbeCapabilities('\\nonexistent-server\share\folder');
  Assert.IsFalse(Caps.IsNtfsVolume, 'UNC path must report IsNtfsVolume=False');
  Assert.AreEqual<Integer>(0, CallCount, 'Cold-start and probes must emit zero UAC calls');

  // Simulated UAC refusal.
  UacRes := Provider.RequestEnableHighPerfModeUac(5000);
  Assert.IsFalse(UacRes.Succeeded, 'Refused UAC must report Succeeded=False');
  Assert.IsTrue(UacRes.CancelledByUser, 'Refused UAC must report CancelledByUser=True');
  Assert.AreEqual<DWORD>(ERROR_CANCELLED, UacRes.ExitCode, 'Refused UAC ExitCode must be ERROR_CANCELLED');
  Assert.IsTrue(UacRes.ModeAfter = semStandardTier0, 'Refused UAC must stay on Tier-0');
  Assert.AreEqual<Integer>(1, CallCount, 'Enable call must invoke executor once');
  Assert.IsTrue(SameText(LastScript, TPath.Combine(ScriptsDir, 'enable-highperf-uac.cmd')),
    'Enable must launch enable-highperf-uac.cmd');
  Assert.AreEqual<string>('--no-pause', LastParams, 'Enable must pass --no-pause');

  // Simulated UAC success for enable and disable.
  SimulateCancel := False;
  UacRes := Provider.RequestEnableHighPerfModeUac(5000);
  Assert.IsTrue(UacRes.Succeeded, 'Accepted enable UAC must report Succeeded=True');
  Assert.IsTrue(UacRes.ModeAfter = semStandardTier0,
    'Fallback provider stays on Tier-0 when service is not running');

  UacRes := Provider.RequestDisableHighPerfModeUac(5000);
  Assert.IsTrue(UacRes.Succeeded, 'Accepted disable UAC must report Succeeded=True');
  Assert.IsTrue(UacRes.ModeAfter = semStandardTier0, 'Disable must stay on Tier-0');
  Assert.IsTrue(SameText(LastScript, TPath.Combine(ScriptsDir, 'disable-highperf-uac.cmd')),
    'Disable must launch disable-highperf-uac.cmd');
  Assert.AreEqual<string>('--no-pause', LastParams, 'Disable must pass --no-pause');
  Assert.AreEqual<Integer>(3, CallCount, 'Total simulated UAC calls must be 3');
end;

type
  TMockFsIndexClient = class(TInterfacedObject, IDbFsIndexClient)
  public
    HelloOk: Boolean;
    HelloErr: TDbFsErrorReason;
    ScanOk: Boolean;
    ScanSafe: Boolean;
    ScanResync: Boolean;
    ScanErr: TDbFsErrorReason;
    ScanItems: TArray<TDbFsTreeItem>;
    ScanCursor: TDbFsCursor;
    ScanCalls: Integer;
    LastScanPolicyDigest: string;
    LastChangesPolicyDigest: string;
    ChangesOk: Boolean;
    ChangesSafe: Boolean;
    ChangesResync: Boolean;
    ChangesRootChanged: Boolean;
    ChangesErr: TDbFsErrorReason;
    ChangesCursorOut: TDbFsCursor;
    ChangesScopes: TArray<string>;
    ChangesCalls: Integer;
    ChangesEpochSeqs: TList<string>;
    OneShotResync: Boolean;
    OneShotRootChanged: Boolean;
    constructor Create;
    destructor Destroy; override;
    function Hello(const Req: TDbFsHelloRequest): TDbFsHelloResponse;
    function Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
    function ScanTree(const Req: TDbFsScanTreeRequest;
      const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
    function Changes(const Req: TDbFsChangesRequest): TDbFsChangesResult;
    function Stats(const Req: TDbFsStatsRequest): TDbFsStatsResult;
  end;

constructor TMockFsIndexClient.Create;
begin
  inherited Create;
  HelloOk := True;
  HelloErr := erNone;
  ScanOk := True;
  ScanSafe := True;
  ScanResync := False;
  ScanErr := erNone;
  ChangesOk := True;
  ChangesSafe := True;
  ChangesResync := False;
  ChangesRootChanged := False;
  ChangesErr := erNone;
  ChangesEpochSeqs := TList<string>.Create;
end;

destructor TMockFsIndexClient.Destroy;
begin
  ChangesEpochSeqs.Free;
  inherited Destroy;
end;

function TMockFsIndexClient.Hello(const Req: TDbFsHelloRequest): TDbFsHelloResponse;
begin
  Result := Default(TDbFsHelloResponse);
  Result.Ok := HelloOk;
  Result.ErrorReason := HelloErr;
  if HelloOk then
  begin
    Result.Backend := fbIndexService;
    Result.Capabilities := [capSearch, capPinyin, capScanTree, capChanges, capStats];
    Result.ChangeLogEpochGuid := ScanCursor.ChangeLogEpochGuid;
  end;
end;

function TMockFsIndexClient.Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
begin
  Result := Default(TDbFsSearchResult);
  Result.Ok := True;
  Result.Backend := fbIndexService;
end;

function TMockFsIndexClient.ScanTree(const Req: TDbFsScanTreeRequest;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
begin
  Inc(ScanCalls);
  LastScanPolicyDigest := Req.PolicyDigest;
  Result := Default(TDbFsScanTreeResult);
  Result.Backend := fbIndexService;
  Result.Ok := ScanOk;
  Result.ErrorReason := ScanErr;
  if ScanOk then
  begin
    if (Length(ScanItems) > 0) and Assigned(OnBatch) then
      OnBatch(ScanItems);
    Result.ItemCount := UInt64(Length(ScanItems));
    Result.Complete := True;
    Result.SafeForReconcile := ScanSafe;
    Result.ResyncRequired := ScanResync;
    Result.Cursor := ScanCursor;
    Result.Cursor.PolicyDigest := Req.PolicyDigest;
  end;
end;

function TMockFsIndexClient.Changes(const Req: TDbFsChangesRequest): TDbFsChangesResult;
begin
  Inc(ChangesCalls);
  LastChangesPolicyDigest := Req.PolicyDigest;
  ChangesEpochSeqs.Add(Req.Cursor.ChangeLogEpochGuid + ':' + UIntToStr(Req.Cursor.Seq));
  Result := Default(TDbFsChangesResult);
  Result.Backend := fbIndexService;
  if (Req.Cursor.PolicyDigest <> '') and (Req.PolicyDigest <> '') and
     (Req.Cursor.PolicyDigest <> Req.PolicyDigest) then
  begin
    Result.Ok := False;
    Result.ErrorReason := erResyncRequired;
  end
  else
  begin
    Result.Ok := ChangesOk;
    Result.ErrorReason := ChangesErr;
    if ChangesOk then
    begin
      Result.SafeForReconcile := ChangesSafe;
      Result.ResyncRequired := ChangesResync or OneShotResync;
      Result.RootIdentityChanged := ChangesRootChanged or OneShotRootChanged;
      OneShotResync := False;
      OneShotRootChanged := False;
      Result.ReconcileScopes := ChangesScopes;
      Result.Cursor := ChangesCursorOut;
      if Result.Cursor.IsEmpty then
        Result.Cursor := Req.Cursor
      else if Result.Cursor.PolicyDigest = '' then
        Result.Cursor.PolicyDigest := Req.Cursor.PolicyDigest;
    end;
  end;
end;

function TMockFsIndexClient.Stats(const Req: TDbFsStatsRequest): TDbFsStatsResult;
begin
  Result := Default(TDbFsStatsResult);
  Result.Ok := True;
  Result.Backend := fbIndexService;
end;

function MakeMockCursor(const AEpoch: string; ASeq: UInt64): TDbFsCursor;
begin
  Result := Default(TDbFsCursor);
  Result.VolumeGuid := '{11111111-2222-3333-4444-555555555555}';
  Result.RootFileId := TDbFileId128.Create(42, 0);
  Result.ChangeLogEpochGuid := AEpoch;
  Result.Seq := ASeq;
  Result.CallerVisibilityContextId := 'ctx-mock';
  Result.PolicyDigest := '';
end;

function MakeTreeItemFromFile(const AAbsPath: string; AUseB64: Boolean): TDbFsTreeItem;
begin
  Result := Default(TDbFsTreeItem);
  Result.Name := ExtractFileName(AAbsPath);
  if AUseB64 then
  begin
    Result.NameEncoding := neUtf16LeB64;
    Result.PathUtf16B64 := EncodeUtf16LeBase64(AAbsPath);
  end
  else
  begin
    Result.NameEncoding := neUtf8;
    Result.RelativePath := AAbsPath;
  end;
  Result.IsDir := False;
  Result.MetaAvailable := False;
end;

function LocalDateTimeToUtcFileTimeUInt64(ALocalTime: TDateTime): UInt64;
var
  SysTime: TSystemTime;
  LocalFt, UtcFt: TFileTime;
begin
  DateTimeToSystemTime(ALocalTime, SysTime);
  SystemTimeToFileTime(SysTime, LocalFt);
  LocalFileTimeToFileTime(LocalFt, UtcFt);
  Result := (UInt64(UtcFt.dwHighDateTime) shl 32) or UInt64(UtcFt.dwLowDateTime);
end;

procedure TTestScanOnlyMerge.Test_Tier1_ScanTree_Staging_And_SafeForReconcile_Guard;
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  Provider: ISyncFastIndexProvider;
  BaseMtime: TDateTime;
  F1, F2, FIgn, SavedRoot, SavedDigest: string;
  F1Item: TDbFsTreeItem;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
  SavedCur: TDbFsCursor;
begin
  BaseMtime := EncodeDate(2026, 3, 1) + EncodeTime(9, 0, 0, 0);
  CreateDiskFile('keep.txt', 100, BaseMtime);
  CreateDiskFile('b64_name.txt', 200, BaseMtime);
  CreateDiskFile('tmp\junk.tmp', 50, BaseMtime);
  F1 := TPath.Combine(FSourceRoot, 'keep.txt');
  F2 := TPath.Combine(FSourceRoot, 'b64_name.txt');
  FIgn := TPath.Combine(FSourceRoot, 'tmp\junk.tmp');

  F1Item := MakeTreeItemFromFile(F1, False);
  F1Item.MetaAvailable := True;
  F1Item.EndOfFile := 100;
  F1Item.LastWriteTimeUtc := LocalDateTimeToUtcFileTimeUInt64(BaseMtime);

  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanCursor := MakeMockCursor('41444198-0f26-45e6-83b2-d4ee05fe2496', 10);
  Mock.ChangesCursorOut := MakeMockCursor('41444198-0f26-45e6-83b2-d4ee05fe2496', 10);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    F1Item,
    MakeTreeItemFromFile(F2, True),
    MakeTreeItemFromFile(FIgn, False));

  Provider := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);

  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.IgnorePatterns := TArray<string>.Create('*.tmp');
  Req.HighPerfProvider := Provider;

  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.UsedHighPerfTier1, 'Must use Tier-1 ScanTree');
  Assert.IsTrue(Res.Status = TScanCompletionStatus.scComplete, 'Initial Tier-1 scan must complete');
  Assert.IsTrue(Res.SafeForReconcile, 'Initial Tier-1 scan must be safe');
  Assert.IsTrue(Mock.LastScanPolicyDigest <> '', 'PolicyDigest must be non-empty for round-trip validation');
  Assert.AreEqual<Integer>(2, FDB.GetFileStateCount(FTaskID), 'Excluded *.tmp must be filtered; keep 2 files');
  Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID), 'Staging must be empty');
  Assert.IsTrue(TSyncBaselineReconciler.LoadIndexCursor(FDB, FTaskID, SavedRoot, SavedCur, SavedDigest),
    'Cursor must be persisted after safe ScanTree');
  Assert.AreEqual<UInt64>(10, SavedCur.Seq, 'Saved cursor seq must equal 10');
  Assert.AreEqual<string>('41444198-0f26-45e6-83b2-d4ee05fe2496', SavedCur.ChangeLogEpochGuid,
    '36-char lowercase UUID epoch_guid must survive SQLite persistence without ftGuid coercion');
  Assert.AreEqual<string>(Mock.LastScanPolicyDigest, SavedCur.PolicyDigest,
    'Saved cursor PolicyDigest must round-trip ScanTree digest');

  // Now simulate SafeForReconcile=False (e.g. crPartialIo): 0 deletes, baseline intact.
  Mock.ScanSafe := False;
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(MakeTreeItemFromFile(F1, False));
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.UsedHighPerfTier1, 'Unsafe scan still reports Tier-1');
  Assert.IsTrue(Res.Status = TScanCompletionStatus.scPartial, 'Unsafe ScanTree must return scPartial');
  Assert.IsFalse(Res.SafeForReconcile, 'Unsafe ScanTree must set SafeForReconcile=False');
  Assert.AreEqual<Integer>(0, Res.DeletedCount, 'Unsafe ScanTree must emit 0 deletes');
  Assert.AreEqual<Integer>(2, FDB.GetFileStateCount(FTaskID), 'Original 2-row baseline must be preserved');
  Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID), 'Staging cleared on unsafe');
end;

procedure TTestScanOnlyMerge.Test_Tier1_Changes_ReconcileScopes_Subtree_AddModifyDelete;
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  Provider: ISyncFastIndexProvider;
  BaseMtime: TDateTime;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
  Events: TList<string>;
  DirA, SavedRoot, SavedDigest: string;
  SavedCur: TDbFsCursor;
begin
  BaseMtime := EncodeDate(2026, 3, 2) + EncodeTime(10, 0, 0, 0);
  CreateDiskFile('dirA\keep.txt', 10, BaseMtime);
  CreateDiskFile('dirA\mod.txt', 20, BaseMtime);
  CreateDiskFile('dirA\del.txt', 30, BaseMtime);
  CreateDiskFile('dirB\untouched.txt', 40, BaseMtime);

  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanCursor := MakeMockCursor('epoch-2', 100);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-2', 100);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'dirA\keep.txt'), False),
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'dirA\mod.txt'), False),
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'dirA\del.txt'), False),
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'dirB\untouched.txt'), False));

  Provider := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);

  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.HighPerfProvider := Provider;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.AreEqual<Integer>(4, FDB.GetFileStateCount(FTaskID), 'Seed baseline must hold 4 files');

  // Mutate only dirA; dirB stays untouched outside reconcile scope.
  TFile.Delete(TPath.Combine(FSourceRoot, 'dirA\del.txt'));
  CreateDiskFile('dirA\mod.txt', 99, IncSecond(BaseMtime, 15));
  CreateDiskFile('dirA\added.txt', 55, BaseMtime);

  DirA := TPath.Combine(FSourceRoot, 'dirA');
  Mock.ChangesScopes := TArray<string>.Create(DirA);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-2', 105);

  Events := TList<string>.Create;
  try
    Req.FullSnapshot := False;
    Req.Callback :=
      procedure(const AAction, AAbsPath: string; ASize: Int64;
        AMtime: TDateTime; const AHash, AFromPath: string)
      begin
        Events.Add(AAction + '|' + RelKey(FSourceRoot, AAbsPath));
      end;
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsTrue(Res.UsedHighPerfTier1, 'Incremental must use Tier-1');
    Assert.IsTrue(Res.UsedIncrementalChanges, 'Incremental must use Changes()');
    Assert.AreEqual<Integer>(1, Res.ReconciledScopeCount, 'Only dirA should be reconciled');
    Assert.AreEqual<Integer>(1, Res.AddedCount, 'Expected 1 added');
    Assert.AreEqual<Integer>(1, Res.ModifiedCount, 'Expected 1 modified');
    Assert.AreEqual<Integer>(1, Res.DeletedCount, 'Expected 1 deleted');
    Assert.IsTrue(Events.Contains('added|dira\added.txt'), 'Missing added|dira\added.txt');
    Assert.IsTrue(Events.Contains('modified|dira\mod.txt'), 'Missing modified|dira\mod.txt');
    Assert.IsTrue(Events.Contains('deleted|dira\del.txt'), 'Missing deleted|dira\del.txt');
    Assert.IsFalse(Events.Contains('deleted|dirb\untouched.txt'), 'dirB must never be deleted');
    Assert.AreEqual<Integer>(4, FDB.GetFileStateCount(FTaskID), 'Updated baseline must still have 4 files');
    Assert.IsTrue(TSyncBaselineReconciler.LoadIndexCursor(FDB, FTaskID, SavedRoot, SavedCur, SavedDigest));
    Assert.AreEqual<UInt64>(105, SavedCur.Seq, 'Cursor seq must advance to 105');

    // Zero-change fast path advances cursor with 0 events.
    Events.Clear;
    Mock.ChangesScopes := nil;
    Mock.ChangesCursorOut := MakeMockCursor('epoch-2', 110);
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsTrue(Res.UsedIncrementalChanges, 'Zero-change path must use Changes()');
    Assert.AreEqual<Integer>(0, Res.ReconciledScopeCount, 'Zero scopes on no-op');
    Assert.AreEqual<Integer>(0, Events.Count, 'Zero events on no-op');
    Assert.IsTrue(TSyncBaselineReconciler.LoadIndexCursor(FDB, FTaskID, SavedRoot, SavedCur, SavedDigest));
    Assert.AreEqual<UInt64>(110, SavedCur.Seq, 'Cursor seq must advance to 110');
  finally
    Events.Free;
  end;
end;

procedure TTestScanOnlyMerge.Test_Tier1_Changes_ResyncRequired_And_RootIdentityChanged_Fallback;
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  Provider: ISyncFastIndexProvider;
  BaseMtime: TDateTime;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
begin
  BaseMtime := EncodeDate(2026, 3, 3) + EncodeTime(11, 0, 0, 0);
  CreateDiskFile('one.txt', 11, BaseMtime);
  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanCursor := MakeMockCursor('epoch-3', 20);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-3', 20);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'one.txt'), False));

  Provider := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);

  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.HighPerfProvider := Provider;
  TSyncBaselineReconciler.Execute(Req);
  Assert.AreEqual<Integer>(1, Mock.ScanCalls, 'Initial seed calls ScanTree once');

  // Case 1: ResyncRequired=True (one-shot on stale epoch) triggers automatic ScanTree rebuild.
  CreateDiskFile('two.txt', 22, BaseMtime);
  Mock.OneShotResync := True;
  Mock.ScanCursor := MakeMockCursor('epoch-4', 30);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-4', 30);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'one.txt'), False),
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'two.txt'), False));

  Req.FullSnapshot := False;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.TriggeredResync, 'ResyncRequired must trigger full resync');
  Assert.AreEqual<Integer>(2, Mock.ScanCalls, 'ScanTree must be called again on ResyncRequired');
  Assert.AreEqual<Integer>(2, FDB.GetFileStateCount(FTaskID), 'Baseline rebuilt to 2 files');

  // Case 2: RootIdentityChanged=True (one-shot on stale epoch) triggers automatic ScanTree rebuild.
  Mock.OneShotRootChanged := True;
  Mock.ScanCursor := MakeMockCursor('epoch-5', 40);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-5', 40);
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.TriggeredResync, 'RootIdentityChanged must trigger full resync');
  Assert.AreEqual<Integer>(3, Mock.ScanCalls, 'ScanTree must be called again on RootIdentityChanged');
  Assert.AreEqual<Integer>(2, FDB.GetFileStateCount(FTaskID), 'Baseline preserved accurately at 2 files');
end;

procedure TTestScanOnlyMerge.Test_Tier1_FailClosed_Security_And_Transition_Errors;
const
  STRICT_ERRORS: array[0..4] of TDbFsErrorReason = (
    erAccessDenied,
    erUntrustedServer,
    erServiceTransitioning,
    erVersionMismatch,
    erProtocolError
  );
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  Provider: ISyncFastIndexProvider;
  Req: TBaselineReconcileRequest;
  Err: TDbFsErrorReason;
  Raised: Boolean;
begin
  CreateDiskFile('secret.txt', 12, Now);
  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanCursor := MakeMockCursor('epoch-s', 1);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-s', 1);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'secret.txt'), False));

  Provider := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);

  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.HighPerfProvider := Provider;
  TSyncBaselineReconciler.Execute(Req);
  Assert.AreEqual<Integer>(1, FDB.GetFileStateCount(FTaskID), 'Seed baseline must be 1');

  for Err in STRICT_ERRORS do
  begin
    Assert.IsFalse(IsTier0FallbackAllowed(Err, True),
      'Strict error must NEVER allow Tier-0 fallback: ' + FsErrorReasonToStr(Err));
    Assert.IsTrue(IsStrictFailClosedError(Err),
      'Strict error must be classified fail-closed: ' + FsErrorReasonToStr(Err));

    Mock.ScanOk := False;
    Mock.ScanErr := Err;
    Mock.ChangesOk := False;
    Mock.ChangesErr := Err;
    Req.FullSnapshot := False;
    Raised := False;
    try
      TSyncBaselineReconciler.Execute(Req);
    except
      on E: Exception do
        Raised := Pos('fail-closed', LowerCase(E.Message)) > 0;
    end;
    Assert.IsTrue(Raised, 'Must raise fail-closed for error: ' + FsErrorReasonToStr(Err));
    Assert.AreEqual<Integer>(1, FDB.GetFileStateCount(FTaskID), 'Baseline must stay intact on fail-closed');
    Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(FDB, FTaskID), 'Staging must stay empty');
  end;
end;

procedure TTestScanOnlyMerge.Test_Tier1_OnlyNotInstalledOrStopped_FallbackToTier0;
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  AllowProv, StrictProv: ISyncFastIndexProvider;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
  Err: TDbFsErrorReason;
  Raised: Boolean;
begin
  CreateDiskFile('fb.txt', 16, Now);
  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanOk := False;
  Mock.ChangesOk := False;

  AllowProv := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);
  StrictProv := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, False);

  for Err in [erServiceNotInstalled, erServiceStopped] do
  begin
    Assert.IsTrue(IsTier0FallbackAllowed(Err, True), 'Must allow Tier-0 fallback when flag=True');
    Assert.IsFalse(IsTier0FallbackAllowed(Err, False), 'Must forbid Tier-0 fallback when flag=False');

    Mock.ScanErr := Err;
    Mock.ChangesErr := Err;

    Req := Default(TBaselineReconcileRequest);
    Req.Database := FDB;
    Req.TaskID := FTaskID;
    Req.SourcePath := FSourceRoot;
    Req.FullSnapshot := True;
    Req.HighPerfProvider := AllowProv;
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsFalse(Res.UsedHighPerfTier1, 'Must fall back to Tier-0 for ' + FsErrorReasonToStr(Err));
    Assert.IsTrue(Res.Status = TScanCompletionStatus.scComplete, 'Tier-0 fallback must succeed');
    Assert.AreEqual<Integer>(1, FDB.GetFileStateCount(FTaskID), 'Tier-0 fallback must index fb.txt');

    Req.HighPerfProvider := StrictProv;
    Raised := False;
    try
      TSyncBaselineReconciler.Execute(Req);
    except
      on E: Exception do
        Raised := Pos('fail-closed', LowerCase(E.Message)) > 0;
    end;
    Assert.IsTrue(Raised, 'Must fail closed when AllowTier0Fallback=False for ' + FsErrorReasonToStr(Err));
  end;
end;

procedure TTestScanOnlyMerge.Test_Tier1_RuleDigestChange_TriggersResync;
var
  Mock: TMockFsIndexClient;
  MockIntf: IDbFsIndexClient;
  Provider: ISyncFastIndexProvider;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
begin
  CreateDiskFile('keep.txt', 10, Now);
  CreateDiskFile('filter.log', 10, Now);
  Mock := TMockFsIndexClient.Create;
  MockIntf := Mock;
  Mock.ScanCursor := MakeMockCursor('epoch-r', 5);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-r', 5);
  Mock.ScanItems := TArray<TDbFsTreeItem>.Create(
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'keep.txt'), False),
    MakeTreeItemFromFile(TPath.Combine(FSourceRoot, 'filter.log'), False));

  Provider := TDeepBaseFsIndexProvider.Create('', nil,
    function: IDbFsIndexClient
    begin
      Result := MockIntf;
    end, True);

  Req := Default(TBaselineReconcileRequest);
  Req.Database := FDB;
  Req.TaskID := FTaskID;
  Req.SourcePath := FSourceRoot;
  Req.FullSnapshot := True;
  Req.IgnorePatterns := TArray<string>.Create('*.log');
  Req.HighPerfProvider := Provider;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.AreEqual<Integer>(1, FDB.GetFileStateCount(FTaskID), 'With *.log excluded, baseline count=1');
  Assert.AreEqual<Integer>(1, Mock.ScanCalls, 'Initial ScanTree count=1');

  // Change IgnorePatterns: incremental must bypass stale epoch-r cursor and re-run ScanTree.
  Mock.ChangesEpochSeqs.Clear;
  Mock.ScanCursor := MakeMockCursor('epoch-r2', 9);
  Mock.ChangesCursorOut := MakeMockCursor('epoch-r2', 9);
  Req.FullSnapshot := False;
  Req.IgnorePatterns := nil;
  Res := TSyncBaselineReconciler.Execute(Req);
  Assert.IsTrue(Res.UsedHighPerfTier1, 'Must rebuild with Tier-1');
  Assert.IsFalse(Mock.ChangesEpochSeqs.Contains('epoch-r:5'),
    'Stale epoch-r:5 cursor must not be queried after rule change');
  Assert.AreEqual<Integer>(2, Mock.ScanCalls, 'Rule digest change must re-run ScanTree');
  Assert.AreEqual<Integer>(2, FDB.GetFileStateCount(FTaskID), 'After removing *.log exclusion, count=2');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScanOnlyMerge);

end.
