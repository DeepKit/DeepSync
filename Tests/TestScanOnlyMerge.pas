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
  System.DateUtils, System.Types, Winapi.Windows,
  DeepBase.FS.Glob, uFileScanner, uSyncDatabase, uSyncBaselineReconciler,
  uSyncHighPerfEngine, uSyncEngine;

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
    'Tier-0 stays active until DS-WP1B/Gate-H5 enables DeepIndexSvc');

  UacRes := Provider.RequestDisableHighPerfModeUac(5000);
  Assert.IsTrue(UacRes.Succeeded, 'Accepted disable UAC must report Succeeded=True');
  Assert.IsTrue(UacRes.ModeAfter = semStandardTier0, 'Disable must stay on Tier-0');
  Assert.IsTrue(SameText(LastScript, TPath.Combine(ScriptsDir, 'disable-highperf-uac.cmd')),
    'Disable must launch disable-highperf-uac.cmd');
  Assert.AreEqual<string>('--no-pause', LastParams, 'Disable must pass --no-pause');
  Assert.AreEqual<Integer>(3, CallCount, 'Total simulated UAC calls must be 3');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScanOnlyMerge);

end.
