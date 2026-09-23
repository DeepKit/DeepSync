unit TestDefect0274;

{*******************************************************************************
  DeepSync - WO-20260921-0274 缺陷测试套件 (D1 - D5)
  
  覆盖范围:
  - D1 (P0): 长路径写入支持 (ToLongPath, 路径 >= 268 字符拷贝落盘成功)
  - D2 (P0): 永久性错误熔断、指数退避、冷却跳过与超期归档
  - D3 (P1): 日志大小超限自动轮转与重复日志折叠抑制
  - D4 (P1): 出厂默认忽略规则集扩充与任务级开关继承
  - D5 (P2): 回收站物理清理与 SQLite VACUUM 维护
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.DateUtils, System.Variants, FireDAC.Comp.Client,
  uFileCopyUtils, uFailedFileRetry, uLogger, uScanPolicy, uSyncDatabase,
  uDelayedDelete, uSyncEngine;

type
  [TestFixture]
  TTestDefect0274 = class
  private
    FTempDir: string;
    FDBPath: string;
    FDB: TSyncDatabase;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // D1: 长路径拷贝与前缀处理
    [Test]
    procedure Test_D1_ToLongPath_Formatting;
    [Test]
    procedure Test_D1_LongPath_FileCopy;

    // D2: 永久性错误熔断与重试管理
    [Test]
    procedure Test_D2_PermanentError_CircuitBreaker;
    [Test]
    procedure Test_D2_ExponentialBackoff_And_Archive;

    // D3: 日志轮转与重复消息抑制
    [Test]
    procedure Test_D3_Logger_DuplicateSuppression;
    [Test]
    procedure Test_D3_Logger_FileRotation;

    // D4: 出厂默认排除规则
    [Test]
    procedure Test_D4_DefaultExcludes_RulesCount;
    [Test]
    procedure Test_D4_SyncTask_DefaultExcludes_Inheritance;

    // D5: 数据库物理清理与 VACUUM
    [Test]
    procedure Test_D5_RecycleItems_PhysicalPurge;
    [Test]
    procedure Test_D5_Database_Vacuum_And_Cleanup;
  end;

implementation

{ TTestDefect0274 }

procedure TTestDefect0274.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'deepsync_test_0274_' + TGUID.NewGuid.ToString.Substring(1, 8));
  TDirectory.CreateDirectory(FTempDir);
  FDBPath := TPath.Combine(FTempDir, 'test_db.sqlite');
  FDB := TSyncDatabase.Create(FDBPath);
  FDB.Connect;
end;

procedure TTestDefect0274.TearDown;
begin
  try
    if Assigned(FDB) then
      FreeAndNil(FDB);
    if TDirectory.Exists(FTempDir) then
      TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestDefect0274.Test_D1_ToLongPath_Formatting;
var
  P: string;
begin
  // 普通驱动器绝对路径自动加 \\?\
  P := ToLongPath('D:\project\file.txt');
  Assert.AreEqual('\\?\D:\project\file.txt', P);

  // 规范化正斜杠
  P := ToLongPath('D:/project/sub/file.txt');
  Assert.AreEqual('\\?\D:\project\sub\file.txt', P);

  // 已有 \\?\ 前缀不重复添加
  P := ToLongPath('\\?\D:\project\file.txt');
  Assert.AreEqual('\\?\D:\project\file.txt', P);

  // UNC 路径支持
  P := ToLongPath('\\server\share\file.txt');
  Assert.AreEqual('\\?\UNC\server\share\file.txt', P);
end;

procedure TTestDefect0274.Test_D1_LongPath_FileCopy;
var
  SrcFile, DstFile, DeepSub: string;
  I: Integer;
  Copier: TFileCopier;
  Res: TFileCopyResult;
  Content: string;
begin
  // 构造深度嵌套路径使完整路径 > 260 字符
  DeepSub := FTempDir;
  for I := 1 to 10 do
  begin
    DeepSub := TPath.Combine(DeepSub, 'very_long_nested_directory_level_' + IntToStr(I));
  end;
  EnsureDirectoryExists(DeepSub);

  SrcFile := TPath.Combine(DeepSub, 'source_test_data_long_path_file.txt');
  DstFile := TPath.Combine(DeepSub, 'dest_test_data_long_path_file.txt');

  Assert.IsTrue(Length(SrcFile) > 260, 'SrcFile path length should exceed MAX_PATH (260)');

  Content := 'DeepSync long path copy test data - ' + DateTimeToStr(Now);
  TFile.WriteAllText(ToLongPath(SrcFile), Content);
  Assert.IsTrue(TFile.Exists(ToLongPath(SrcFile)), 'Source file should exist via long path');

  Copier := TFileCopier.Create(TFileCopyOptions.Default);
  try
    Res := Copier.CopyFile(SrcFile, DstFile);
    Assert.IsTrue(Res.Success, 'File copy should succeed for long path without EFCreateError');
    Assert.IsFalse(Res.IsPermanentFailure, 'Should not be permanent failure');
    Assert.IsTrue(TFile.Exists(ToLongPath(DstFile)), 'Dest file should exist on disk');
    Assert.AreEqual(Content, TFile.ReadAllText(ToLongPath(DstFile)));
  finally
    Copier.Free;
  end;
end;

procedure TTestDefect0274.Test_D2_PermanentError_CircuitBreaker;
var
  RetryMgr: TFailedFileRetryManager;
  Pending: TArray<TFailedFileRecord>;
  Archived: TArray<TFailedFileRecord>;
  CooldownPaths: TArray<string>;
begin
  RetryMgr := TFailedFileRetryManager.Create(FDB.Connection);
  try
    // 记录一个永久性错误
    RetryMgr.RecordFailure(1001, 'D:\bad\invalid_chars_file.txt', 'D:\dst\invalid.txt',
      ffoCopy, 'Path too long or invalid characters', 5, True);

    // 永久性错误立即触发熔断，不进入待重试活动队列
    Pending := RetryMgr.GetPendingRetries(1001);
    Assert.AreEqual<NativeInt>(0, Length(Pending), 'Permanent error must NOT be in pending retries queue');

    // 永久性错误在冷却期与扫描排除集合中
    Assert.IsTrue(RetryMgr.IsFileInCooldown(1001, 'D:\bad\invalid_chars_file.txt'),
      'Permanent error file should be marked as in cooldown');

    CooldownPaths := RetryMgr.GetCooldownSourcePaths(1001);
    Assert.AreEqual<NativeInt>(1, Length(CooldownPaths));
    Assert.AreEqual('D:\bad\invalid_chars_file.txt', CooldownPaths[0]);

    // 永久性错误进入归档集合
    Archived := RetryMgr.GetArchivedFailures(1001);
    Assert.AreEqual<NativeInt>(1, Length(Archived));
    Assert.IsTrue(Archived[0].IsPermanent);
    Assert.IsTrue(Archived[0].IsArchived);
  finally
    RetryMgr.Free;
  end;
end;

procedure TTestDefect0274.Test_D2_ExponentialBackoff_And_Archive;
var
  RetryMgr: TFailedFileRetryManager;
  Pending: TArray<TFailedFileRecord>;
begin
  RetryMgr := TFailedFileRetryManager.Create(FDB.Connection);
  try
    // 记录瞬时错误
    RetryMgr.RecordFailure(1002, 'D:\temp\locked.dat', 'D:\dst\locked.dat',
      ffoCopy, 'Sharing violation (file locked)', 5, False);

    // 瞬时错误进入队列，但由于 next_retry_at = Now + 5min，当前不在 pending 活动集中
    Pending := RetryMgr.GetPendingRetries(1002);
    Assert.AreEqual<NativeInt>(0, Length(Pending), 'Pending retries should respect initial 5m backoff cooldown');

    // 冷却状态检查为 True
    Assert.IsTrue(RetryMgr.IsFileInCooldown(1002, 'D:\temp\locked.dat'),
      'Transient error during backoff period must be in cooldown');

    // 测试超期归档 (设置过期时间为 0 小时前，即立即归档)
    RetryMgr.ArchiveExpiredRetries(0);
    Assert.AreEqual<NativeInt>(1, Length(RetryMgr.GetArchivedFailures(1002)));
  finally
    RetryMgr.Free;
  end;
end;

procedure TTestDefect0274.Test_D3_Logger_DuplicateSuppression;
var
  LogInstance: TLogger;
  Entries: TArray<TLogEntry>;
  I: Integer;
begin
  LogInstance := TLogger.Instance;
  LogInstance.Targets := [ltMemory];
  LogInstance.SuppressConsecutiveDuplicates := True;
  LogInstance.ClearMemoryLog;

  // 连续输出 10 条完全相同的日志
  for I := 1 to 10 do
    LogInstance.LogWarning('SyncTask', 'Repeated warning message for same file');

  // 打断连续，触发折叠汇总输出
  LogInstance.LogInfo('SyncTask', 'Different message arrived');

  Entries := LogInstance.GetMemoryLog;
  // 预期: 初始前 2 条正常记录 + 1 条 [Suppressed 8 repeated messages] + 1 条新消息 = 4 条
  Assert.AreEqual<NativeInt>(4, Length(Entries), 'Consecutive identical messages must be folded');
  Assert.IsTrue(Entries[2].Message.Contains('Suppressed 8 repeated messages'));
end;

procedure TTestDefect0274.Test_D3_Logger_FileRotation;
var
  LogInstance: TLogger;
  LogFile: string;
  Rotated1: string;
  I: Integer;
begin
  LogFile := TPath.Combine(FTempDir, 'test_rotation.log');
  Rotated1 := TPath.Combine(FTempDir, 'test_rotation.1.log');

  LogInstance := TLogger.Instance;
  LogInstance.Targets := [ltFile];
  LogInstance.AsyncEnabled := False;
  LogInstance.SuppressConsecutiveDuplicates := False;
  LogInstance.MaxLogFileSize := 500; // 500 字节极小阈值触发切分
  LogInstance.MaxLogFiles := 3;

  LogInstance.SetLogFile(LogFile);
  try
    // 写入足够多的日志使其超过 500 字节
    for I := 1 to 20 do
      LogInstance.LogInfo('Test', 'Log entry payload line to exceed max log file size ' + IntToStr(I));

    LogInstance.Flush;
  finally
    LogInstance.CloseLogFile;
  end;

  Assert.IsTrue(TFile.Exists(Rotated1), 'Rotated backup log file test_rotation.1.log must exist');
end;

procedure TTestDefect0274.Test_D4_DefaultExcludes_RulesCount;
var
  Rules: TArray<string>;
  HasGit, HasPycache, HasClaude, HasNodeModules, HasBuild: Boolean;
  R: string;
begin
  Rules := GetDefaultExcludePatterns;
  Assert.AreEqual<NativeInt>(22, Length(Rules), 'Default excludes count should be 22');

  HasGit := False;
  HasPycache := False;
  HasClaude := False;
  HasNodeModules := False;
  HasBuild := False;

  for R in Rules do
  begin
    if R = '.git/' then HasGit := True;
    if R = '__pycache__/' then HasPycache := True;
    if R = '.claude/' then HasClaude := True;
    if R = 'node_modules/' then HasNodeModules := True;
    if R = 'build/' then HasBuild := True;
  end;

  Assert.IsTrue(HasGit, 'Should contain .git/');
  Assert.IsTrue(HasPycache, 'Should contain __pycache__/');
  Assert.IsTrue(HasClaude, 'Should contain .claude/');
  Assert.IsTrue(HasNodeModules, 'Should contain node_modules/');
  Assert.IsTrue(HasBuild, 'Should contain build/');
end;

procedure TTestDefect0274.Test_D4_SyncTask_DefaultExcludes_Inheritance;
var
  Task: TSyncTask;
  HasGit, HasCustom: Boolean;
  M: string;
begin
  Task := TSyncTask.Create;
  try
    // 1. 默认 filter_rules 为空，UseDefaultExcludes 为 True -> 包含默认 22 条规则
    Task.FilterRules := '';
    Task.UseDefaultExcludes := True;
    Task.ParseIgnoreRules;
    HasGit := False;
    for M in Task.IgnoreMasks do
      if SameText(M, '.git/') then HasGit := True;
    Assert.IsTrue(HasGit, 'Default excludes should be inherited when filter_rules is empty');

    // 2. 自定义 filter_rules 与默认规则合并
    Task.FilterRules := '*.custom_tmp';
    Task.ParseIgnoreRules;
    HasGit := False;
    HasCustom := False;
    for M in Task.IgnoreMasks do
    begin
      if SameText(M, '.git/') then HasGit := True;
      if SameText(M, '*.custom_tmp') then HasCustom := True;
    end;
    Assert.IsTrue(HasGit and HasCustom, 'Default rules and custom filter_rules must merge');

    // 3. 显式关闭 UseDefaultExcludes
    Task.UseDefaultExcludes := False;
    Task.FilterRules := '*.only_custom';
    Task.ParseIgnoreRules;
    HasGit := False;
    HasCustom := False;
    for M in Task.IgnoreMasks do
    begin
      if SameText(M, '.git/') then HasGit := True;
      if SameText(M, '*.only_custom') then HasCustom := True;
    end;
    Assert.IsFalse(HasGit, 'Default rules must NOT be included when UseDefaultExcludes=False');
    Assert.IsTrue(HasCustom, 'Custom rule should remain');
  finally
    Task.Free;
  end;
end;

procedure TTestDefect0274.Test_D5_RecycleItems_PhysicalPurge;
var
  CutoffPast: TDateTime;
  DeletedCount: Integer;
  Val: Variant;
  TaskRec: uSyncDatabase.TSyncTask;
  TaskID: Integer;
begin
  CutoffPast := IncDay(Now, -40);

  // 创建合法任务以满足外键约束
  FillChar(TaskRec, SizeOf(TaskRec), 0);
  TaskRec.Name := 'TestTask0274';
  TaskRec.SourcePath := 'C:\fake\source';
  TaskRec.TargetPath := 'C:\fake\target';
  TaskRec.IsEnabled := True;
  TaskID := FDB.CreateSyncTask(TaskRec);
  Assert.IsTrue(TaskID > 0, 'Must create valid sync task for foreign key');

  // 插入软删除记录 (模拟 40 天前已标记 is_purged = 1)
  FDB.Connection.ExecSQL(
    'INSERT INTO recycle_items (task_id, original_path, recycle_path, deleted_at, scheduled_purge, is_purged) ' +
    'VALUES (:tid, "D:\old\file.txt", "D:\recycle\file.txt", :d1, :d2, 1)',
    [TaskID,
     FormatDateTime('yyyy-mm-dd hh:nn:ss', CutoffPast),
     FormatDateTime('yyyy-mm-dd hh:nn:ss', CutoffPast)]);

  // 插入未软删记录 (is_purged = 0)
  FDB.Connection.ExecSQL(
    'INSERT INTO recycle_items (task_id, original_path, recycle_path, deleted_at, scheduled_purge, is_purged) ' +
    'VALUES (:tid, "D:\live\file.txt", "D:\recycle\live.txt", :d1, :d2, 0)',
    [TaskID,
     FormatDateTime('yyyy-mm-dd hh:nn:ss', Now),
     FormatDateTime('yyyy-mm-dd hh:nn:ss', Now)]);

  // 执行物理清理 (保留期 30 天)
  DeletedCount := TDelayedDeleteManager.PurgeExpiredRecords(FDB.Connection, 30);
  Assert.AreEqual(1, DeletedCount, 'Should physically delete 1 expired purged record');

  // 验证软删除记录已被物理删除
  Val := FDB.Connection.ExecSQLScalar('SELECT COUNT(*) FROM recycle_items WHERE task_id = :tid', [TaskID]);
  Assert.AreEqual(1, Integer(Val), 'Only active record should remain in database');
end;

procedure TTestDefect0274.Test_D5_Database_Vacuum_And_Cleanup;
var
  VacSuccess: Boolean;
  CleanupCount: Integer;
begin
  // 执行 Vacuum
  VacSuccess := FDB.VacuumDatabase;
  Assert.IsTrue(VacSuccess, 'VacuumDatabase should succeed');

  // 执行 CleanupStaleRecords
  CleanupCount := FDB.CleanupStaleRecords(30);
  Assert.IsTrue(CleanupCount >= 0, 'CleanupStaleRecords should return count >= 0');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDefect0274);

end.
