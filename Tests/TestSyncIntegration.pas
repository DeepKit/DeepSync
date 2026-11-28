unit TestSyncIntegration;

{*******************************************************************************
  DeepSync - Sync Engine Integration Tests

  端到端集成测试覆盖：
  - 源→目标完整同步
  - 增量同步（仅复制变化文件）
  - 双向同步
  - 删除传播
  - 忽略规则
  - 取消操作
  - 冲突策略

  这些测试使用真实的文件系统和 SQLite 数据库，验证核心同步功能可用。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.Types, System.SyncObjs, System.DateUtils;

type
  [TestFixture]
  TTestSyncE2E = class
  private
    FTempDir: string;
    FSourceDir: string;
    FTargetDir: string;
    FDBPath: string;
    FCompleteCalled: Boolean;
    FCompleteSuccess: Boolean;
    procedure CreateTestFile(const ADir, AName, AContent: string);
    function ReadTestFile(const ADir, AName: string): string;
    function FileExistsIn(const ADir, AName: string): Boolean;
    function GetFileCount(const ADir: string): Integer;
    procedure HandleComplete(Success: Boolean; const Msg: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_FullSync_SourceToTarget;

    [Test]
    procedure Test_FullSync_OnlyNewOrModified;

    [Test]
    procedure Test_FullSync_Bidirectional;

    [Test]
    procedure Test_DeletePropagation;

    [Test]
    procedure Test_IgnoreRules;

    [Test]
    procedure Test_CancelDuringSync;

    [Test]
    procedure Test_EmptySource_NoError;

    [Test]
    procedure Test_NestedDirectories;

    [Test]
    procedure Test_LargeFileCopy;

    [Test]
    procedure Test_IncrementalSkip_DBCache;

    [Test]
    procedure Test_FileScanner_IgnorePatternPrunesDirectorySubtree;

    [Test]
    procedure Test_FileScanner_ReservedDevicePathIgnored;

    [Test]
    procedure Test_DebounceThreadOutlivedDestroy_SuppressesFreeMem;

    [Test]
    procedure Test_FileSystemWatcherOutlivedDestroy_SuppressesFreeMem;

    [Test]
    procedure Test_UnstableSource_IsNotCopied;

    [Test]
    procedure Test_MoveToRecycle_SameNameCollisions_KeepBothFiles;

    // Diagnostic tests to isolate the sync failure
    [Test]
    procedure Test_Diag_ScannerFindsFiles;
    [Test]
    procedure Test_Diag_CopierCopiesFile;
    [Test]
    procedure Test_Diag_SyncFlowStepByStep;
    [Test]
    procedure Test_CleanupStaleRecords_RemovesOldSyncHistoryByStartTime;
  end;

implementation

uses
  uSyncEngine, uSyncDatabase, uFileScanner, uFileCopyUtils, uFileSystemWatcher,
  uDelayedDelete, System.Generics.Collections;

{ TTestSyncE2E }

procedure TTestSyncE2E.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncE2E_' + TGUID.NewGuid.ToString);
  FSourceDir := TPath.Combine(FTempDir, 'source');
  FTargetDir := TPath.Combine(FTempDir, 'target');
  FDBPath := TPath.Combine(FTempDir, 'test_sync.db');
  ForceDirectories(FSourceDir);
  ForceDirectories(FTargetDir);
end;

procedure TTestSyncE2E.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
    end;
  end;
end;

procedure TTestSyncE2E.CreateTestFile(const ADir, AName, AContent: string);
var
  FilePath, Dir: string;
begin
  FilePath := TPath.Combine(ADir, AName);
  Dir := TPath.GetDirectoryName(FilePath);
  if not TDirectory.Exists(Dir) then
    ForceDirectories(Dir);
  TFile.WriteAllText(FilePath, AContent);
end;

function TTestSyncE2E.ReadTestFile(const ADir, AName: string): string;
begin
  Result := TFile.ReadAllText(TPath.Combine(ADir, AName));
end;

function TTestSyncE2E.FileExistsIn(const ADir, AName: string): Boolean;
begin
  Result := TFile.Exists(TPath.Combine(ADir, AName));
end;

function TTestSyncE2E.GetFileCount(const ADir: string): Integer;
var
  Files: TStringDynArray;
begin
  if not TDirectory.Exists(ADir) then
    Exit(0);
  Files := TDirectory.GetFiles(ADir, '*', TSearchOption.soAllDirectories);
  Result := Length(Files);
end;

procedure TTestSyncE2E.HandleComplete(Success: Boolean; const Msg: string);
begin
  FCompleteCalled := True;
  FCompleteSuccess := Success;
end;

procedure TTestSyncE2E.Test_FullSync_SourceToTarget;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
begin
  // 准备：在源目录创建文件
  CreateTestFile(FSourceDir, 'hello.txt', 'Hello World');
  CreateTestFile(FSourceDir, 'data.json', '{"key": "value"}');
  CreateTestFile(FSourceDir, 'readme.md', '# Test');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-FullSync';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.Mode := uSyncDatabase.smManual;
      Task.UseParallelCopy := False;

      FCompleteCalled := False;
      FCompleteSuccess := False;
      Task.OnComplete := HandleComplete;

      Task.Execute;

      Assert.IsTrue(FCompleteCalled, 'OnComplete should be called');
      Assert.IsTrue(FCompleteSuccess, 'Sync should succeed');

      // 验证文件已同步
      Assert.IsTrue(FileExistsIn(FTargetDir, 'hello.txt'), 'hello.txt should exist in target');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'data.json'), 'data.json should exist in target');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'readme.md'), 'readme.md should exist in target');

      // 验证内容一致
      Assert.AreEqual('Hello World', ReadTestFile(FTargetDir, 'hello.txt'));
      Assert.AreEqual('{"key": "value"}', ReadTestFile(FTargetDir, 'data.json'));
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_FullSync_OnlyNewOrModified;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  OriginalTime: TDateTime;
begin
  // 准备：源和目标都有相同文件
  CreateTestFile(FSourceDir, 'same.txt', 'unchanged');
  CreateTestFile(FTargetDir, 'same.txt', 'unchanged');
  // 源有新文件
  CreateTestFile(FSourceDir, 'new.txt', 'new file');
  // 源有修改的文件
  CreateTestFile(FSourceDir, 'modified.txt', 'version 2');
  CreateTestFile(FTargetDir, 'modified.txt', 'version 1');

  // 确保源文件时间戳更新（目标文件更旧）
  Sleep(100);
  OriginalTime := Now - (1.0 / 24);  // 1小时前
  TFile.SetLastWriteTime(TPath.Combine(FTargetDir, 'modified.txt'), OriginalTime);

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-Incremental';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;

      Task.Execute;

      // 新文件应该被复制
      Assert.IsTrue(FileExistsIn(FTargetDir, 'new.txt'), 'new.txt should be synced');
      Assert.AreEqual('new file', ReadTestFile(FTargetDir, 'new.txt'));

      // 修改的文件应该被更新（源更新）
      Assert.AreEqual('version 2', ReadTestFile(FTargetDir, 'modified.txt'));
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_FullSync_Bidirectional;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
begin
  // 源只有a.txt，目标只有b.txt
  CreateTestFile(FSourceDir, 'a.txt', 'from source');
  CreateTestFile(FTargetDir, 'b.txt', 'from target');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-Bidirectional';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdBidirectional;
      Task.UseParallelCopy := False;

      Task.Execute;

      // 双向同步后
      Assert.IsTrue(FileExistsIn(FTargetDir, 'a.txt'), 'a.txt should be in target');
      Assert.IsTrue(FileExistsIn(FSourceDir, 'b.txt'), 'b.txt should be in source');
      Assert.AreEqual('from source', ReadTestFile(FTargetDir, 'a.txt'));
      Assert.AreEqual('from target', ReadTestFile(FSourceDir, 'b.txt'));
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_DeletePropagation;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  DBTask: uSyncDatabase.TSyncTask;
  TaskID: Integer;
begin
  // 准备：先同步，然后删除源文件
  CreateTestFile(FSourceDir, 'keep.txt', 'keep me');
  CreateTestFile(FSourceDir, 'remove.txt', 'delete me');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    // 注册任务到数据库（删除传播需要TaskID）
    FillChar(DBTask, SizeOf(DBTask), 0);
    DBTask.Name := 'E2E-Delete';
    DBTask.SourcePath := FSourceDir;
    DBTask.TargetPath := FTargetDir;
    DBTask.SyncMode := uSyncDatabase.smManual;
    DBTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
    DBTask.IsEnabled := True;
    TaskID := DB.CreateSyncTask(DBTask);
    Assert.IsTrue(TaskID > 0, 'TaskID should be > 0');

    // 第一次同步：复制所有文件
    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.TaskID := TaskID;
      Task.Name := 'E2E-Delete';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;
      Task.Execute;

      Assert.IsTrue(FileExistsIn(FTargetDir, 'keep.txt'), 'keep.txt should be synced');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'remove.txt'), 'remove.txt should be synced');
    finally
      Task.Free;
    end;

    // 删除源中的remove.txt
    TFile.Delete(TPath.Combine(FSourceDir, 'remove.txt'));

    // 第二次同步：应检测删除
    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.TaskID := TaskID;
      Task.Name := 'E2E-Delete';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;
      Task.Execute;

      // keep.txt 仍在
      Assert.IsTrue(FileExistsIn(FTargetDir, 'keep.txt'), 'keep.txt should still exist');
      // remove.txt 应该被移到回收站（不再在原位置）
      Assert.IsFalse(FileExistsIn(FTargetDir, 'remove.txt'),
        'remove.txt should be moved to recycle bin');
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_IgnoreRules;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
begin
  CreateTestFile(FSourceDir, 'include.txt', 'should sync');
  CreateTestFile(FSourceDir, 'exclude.tmp', 'should ignore');
  CreateTestFile(FSourceDir, 'backup.bak', 'should ignore');
  CreateTestFile(FSourceDir, 'code.pas', 'should sync');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-Ignore';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.IgnoreRulesText := '*.tmp;*.bak';
      Task.UseParallelCopy := False;

      Task.Execute;

      Assert.IsTrue(FileExistsIn(FTargetDir, 'include.txt'), 'include.txt should be synced');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'code.pas'), 'code.pas should be synced');
      Assert.IsFalse(FileExistsIn(FTargetDir, 'exclude.tmp'), '*.tmp should be ignored');
      Assert.IsFalse(FileExistsIn(FTargetDir, 'backup.bak'), '*.bak should be ignored');
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_CancelDuringSync;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  CancelEvent: TEvent;
begin
  // 创建一些文件
  for var I := 1 to 20 do
    CreateTestFile(FSourceDir, Format('file_%02d.txt', [I]),
      StringOfChar('X', 1024));

  CancelEvent := TEvent.Create(nil, True, False, '');
  try
    // 预先触发取消信号
    CancelEvent.SetEvent;

    DB := TSyncDatabase.Create(FDBPath);
    try
      Assert.IsTrue(DB.Connect, 'Database should connect');

      Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
      try
        Task.Name := 'E2E-Cancel';
        Task.SourcePath := FSourceDir;
        Task.TargetPath := FTargetDir;
        Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
        Task.CancelEvent := CancelEvent;
        Task.UseParallelCopy := False;

        Task.Execute;

        // 取消后不应复制所有文件
        Assert.IsTrue(GetFileCount(FTargetDir) < 20,
          'Cancelled sync should not copy all files');
      finally
        Task.Free;
      end;
    finally
      DB.Free;
    end;
  finally
    CancelEvent.Free;
  end;
end;

procedure TTestSyncE2E.Test_EmptySource_NoError;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
begin
  // 源目录为空
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-Empty';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;

      FCompleteCalled := False;
      FCompleteSuccess := False;
      Task.OnComplete := HandleComplete;

      Task.Execute;

      Assert.IsTrue(FCompleteSuccess, 'Empty source sync should succeed');
      Assert.AreEqual(0, GetFileCount(FTargetDir), 'Target should remain empty');
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_NestedDirectories;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
begin
  // 创建嵌套目录结构
  CreateTestFile(FSourceDir, 'root.txt', 'root');
  CreateTestFile(FSourceDir, 'sub1\a.txt', 'sub1-a');
  CreateTestFile(FSourceDir, 'sub1\sub2\b.txt', 'sub2-b');
  CreateTestFile(FSourceDir, 'sub1\sub2\sub3\c.txt', 'sub3-c');
  CreateTestFile(FSourceDir, 'other\d.txt', 'other-d');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-Nested';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;

      Task.Execute;

      Assert.IsTrue(FileExistsIn(FTargetDir, 'root.txt'), 'root.txt should sync');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'sub1\a.txt'), 'sub1\a.txt should sync');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'sub1\sub2\b.txt'), 'nested file should sync');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'sub1\sub2\sub3\c.txt'), 'deep nested should sync');
      Assert.IsTrue(FileExistsIn(FTargetDir, 'other\d.txt'), 'other dir should sync');

      Assert.AreEqual('sub3-c', ReadTestFile(FTargetDir, 'sub1\sub2\sub3\c.txt'));
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_LargeFileCopy;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  FS: TFileStream;
  Buffer: TBytes;
  SrcSize, DstSize: Int64;
const
  FILE_SIZE = 5 * 1024 * 1024; // 5MB
begin
  // 创建 5MB 文件
  SetLength(Buffer, 64 * 1024);
  FillChar(Buffer[0], Length(Buffer), $AA);
  FS := TFileStream.Create(TPath.Combine(FSourceDir, 'large.bin'), fmCreate);
  try
    while FS.Size < FILE_SIZE do
      FS.WriteBuffer(Buffer[0], Length(Buffer));
  finally
    FS.Free;
  end;

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'E2E-LargeFile';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;

      Task.Execute;

      Assert.IsTrue(FileExistsIn(FTargetDir, 'large.bin'), 'large.bin should sync');
      SrcSize := TFile.GetSize(TPath.Combine(FSourceDir, 'large.bin'));
      DstSize := TFile.GetSize(TPath.Combine(FTargetDir, 'large.bin'));
      Assert.AreEqual(SrcSize, DstSize, 'File sizes should match');
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_IncrementalSkip_DBCache;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  DBTask: uSyncDatabase.TSyncTask;
  TaskID: Integer;
  TargetTimeBefore, TargetTimeAfter: TDateTime;
begin
  // 创建文件并做首次同步
  CreateTestFile(FSourceDir, 'cached.txt', 'cache test');

  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Database should connect');

    // 注册任务到数据库
    FillChar(DBTask, SizeOf(DBTask), 0);
    DBTask.Name := 'E2E-Cache';
    DBTask.SourcePath := FSourceDir;
    DBTask.TargetPath := FTargetDir;
    DBTask.SyncMode := uSyncDatabase.smManual;
    DBTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
    DBTask.IsEnabled := True;
    TaskID := DB.CreateSyncTask(DBTask);

    // 第一次同步
    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.TaskID := TaskID;
      Task.Name := 'E2E-Cache';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;
      Task.Execute;

      Assert.IsTrue(FileExistsIn(FTargetDir, 'cached.txt'), 'File should be synced');
    finally
      Task.Free;
    end;

    // 记录目标文件时间
    TargetTimeBefore := TFile.GetLastWriteTime(TPath.Combine(FTargetDir, 'cached.txt'));
    Sleep(1100); // 确保时间有差异

    // 第二次同步（文件未变化，DB 缓存应跳过）
    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.TaskID := TaskID;
      Task.Name := 'E2E-Cache';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.UseParallelCopy := False;
      Task.Execute;

      // 目标文件时间戳不应改变
      TargetTimeAfter := TFile.GetLastWriteTime(TPath.Combine(FTargetDir, 'cached.txt'));
      Assert.AreEqual(TargetTimeBefore, TargetTimeAfter,
        'Target file should not be recopied when unchanged');
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_FileScanner_IgnorePatternPrunesDirectorySubtree;
var
  Scanner: TFileScanner;
  FoundFiles: TList<string>;
begin
  CreateTestFile(FSourceDir, 'keep\main.pas', 'unit Main;');
  CreateTestFile(FSourceDir, '.git\objects\aa\blob.bin', 'ignored');

  FoundFiles := TList<string>.Create;
  try
    Scanner := TFileScanner.Create(FSourceDir, 500);
    try
      Scanner.IgnorePatterns := ['.git'];
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        begin
          FoundFiles.Add(FilePath);
          Continue := True;
        end);
    finally
      Scanner.Free;
    end;

    Assert.AreEqual<Integer>(1, FoundFiles.Count,
      'Ignored directory subtree should be pruned during scan');
    Assert.IsTrue(FoundFiles[0].EndsWith('keep\main.pas'),
      'Only non-ignored file should remain');
  finally
    FoundFiles.Free;
  end;
end;

procedure TTestSyncE2E.Test_FileScanner_ReservedDevicePathIgnored;
var
  ReservedPath: string;
  NormalPath: string;
begin
  ReservedPath := TPath.Combine(FSourceDir, 'nul');
  NormalPath := TPath.Combine(FSourceDir, 'normal.txt');

  Assert.IsTrue(TFileScanner.IsReservedDevicePath(ReservedPath),
    'Windows reserved device path should be recognized');
  Assert.IsTrue(TFileScanner.PathMatchesIgnorePatterns(ReservedPath, []),
    'Reserved device path should always be ignored');
  Assert.IsFalse(TFileScanner.PathMatchesIgnorePatterns(NormalPath, []),
    'Normal path must not be ignored when no rules are provided');
end;

procedure TTestSyncE2E.Test_Diag_ScannerFindsFiles;
var
  Scanner: TFileScanner;
  Count: Integer;
  FoundFiles: TList<string>;
begin
  // Create test files
  CreateTestFile(FSourceDir, 'a.txt', 'aaa');
  CreateTestFile(FSourceDir, 'b.txt', 'bbb');
  CreateTestFile(FSourceDir, 'sub\c.txt', 'ccc');

  // Verify files exist on disk
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSourceDir, 'a.txt')), 'a.txt should exist on disk');
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSourceDir, 'b.txt')), 'b.txt should exist on disk');
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSourceDir, 'sub\c.txt')), 'sub\c.txt should exist on disk');

  Count := 0;
  FoundFiles := TList<string>.Create;
  try
    Scanner := TFileScanner.Create(FSourceDir, 500);
    try
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        begin
          Inc(Count);
          FoundFiles.Add(FilePath);
        end);
    finally
      Scanner.Free;
    end;

    Assert.AreEqual(3, Count, 'Scanner should find 3 files. Found: ' +
      IntToStr(Count) + ' files: ' + string.Join(', ', FoundFiles.ToArray));
  finally
    FoundFiles.Free;
  end;
end;

procedure TTestSyncE2E.Test_Diag_CopierCopiesFile;
var
  Copier: TFileCopier;
  CopyResult: TFileCopyResult;
  SrcFile, DstFile: string;
  Opts: TFileCopyOptions;
begin
  SrcFile := TPath.Combine(FSourceDir, 'copyme.txt');
  DstFile := TPath.Combine(FTargetDir, 'copyme.txt');
  TFile.WriteAllText(SrcFile, 'copy this content');
  Assert.IsTrue(TFile.Exists(SrcFile), 'Source file should exist');

  // Use explicit options to avoid AppConfig dependency
  Opts.BufferSize := 65536;
  Opts.MaxParallel := 1;
  Opts.RetryCount := 1;
  Opts.RetryDelayMs := 100;
  Opts.PreserveTimestamp := True;
  Opts.OverwriteExisting := True;
  Opts.AsyncEnabled := False;
  Opts.CallbackOnMainThread := False;
  Opts.SpeedLimitKBps := 0;

  Copier := TFileCopier.Create(Opts);
  try
    CopyResult := Copier.CopyFile(SrcFile, DstFile);
    Assert.IsTrue(CopyResult.Success,
      'CopyFile should succeed. Error: ' + CopyResult.ErrorMessage);
    Assert.IsTrue(TFile.Exists(DstFile), 'Target file should exist after copy');
    Assert.AreEqual('copy this content', TFile.ReadAllText(DstFile),
      'Content should match');
  finally
    Copier.Free;
  end;
end;

procedure TTestSyncE2E.Test_Diag_SyncFlowStepByStep;
var
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;
  TargetFiles: TStringDynArray;
  DiagMsg: string;
begin
  // Step 1: Create source file
  CreateTestFile(FSourceDir, 'step.txt', 'step content');
  Assert.IsTrue(TFile.Exists(TPath.Combine(FSourceDir, 'step.txt')),
    'STEP1: Source file should exist');

  // Step 2: Create DB and connect
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'STEP2: Database should connect');

    // Step 3: Create and configure task
    Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
    try
      Task.Name := 'Diag-StepByStep';
      Task.SourcePath := FSourceDir;
      Task.TargetPath := FTargetDir;
      Task.SyncDirection := uSyncDatabase.sdSourceToTarget;
      Task.Mode := uSyncDatabase.smManual;
      Task.UseParallelCopy := False;
      Task.UseHashComparison := False;

      FCompleteCalled := False;
      FCompleteSuccess := False;
      Task.OnComplete := HandleComplete;

      // Step 4: Execute sync
      Task.Execute;

      // Step 5: Check completion callback
      Assert.IsTrue(FCompleteCalled,
        'STEP5: OnComplete should be called');

      // Step 6: Check success
      DiagMsg := 'STEP6: Sync should succeed. CompleteCalled=' +
        BoolToStr(FCompleteCalled, True) + ' CompleteSuccess=' +
        BoolToStr(FCompleteSuccess, True);
      Assert.IsTrue(FCompleteSuccess, DiagMsg);

      // Step 7: List files in target
      if TDirectory.Exists(FTargetDir) then
      begin
        TargetFiles := TDirectory.GetFiles(FTargetDir, '*',
          TSearchOption.soAllDirectories);
        DiagMsg := 'STEP7: Target has ' + IntToStr(Length(TargetFiles)) + ' files.';
        if Length(TargetFiles) > 0 then
        begin
          DiagMsg := DiagMsg + ' Files: ';
          for var I := 0 to High(TargetFiles) do
          begin
            if I > 0 then DiagMsg := DiagMsg + ', ';
            DiagMsg := DiagMsg + TargetFiles[I];
          end;
        end;
      end
      else
        DiagMsg := 'STEP7: Target directory does not exist!';

      Assert.IsTrue(FileExistsIn(FTargetDir, 'step.txt'), DiagMsg);
    finally
      Task.Free;
    end;
  finally
    DB.Free;
  end;
end;

procedure TTestSyncE2E.Test_DebounceThreadOutlivedDestroy_SuppressesFreeMem;
var
  BeforeCount, AfterCount: Integer;
  Task: uSyncEngine.TSyncTask;
begin
  Task := uSyncEngine.TSyncTask.Create;
  try
    BeforeCount := uSyncEngine.TSyncTask.RetainedInstanceCount;
    Task.MarkDebounceOutlivedDestroyForTest;
    Task.Free;
    Task := nil;
    AfterCount := uSyncEngine.TSyncTask.RetainedInstanceCount;
    Assert.AreEqual(BeforeCount + 1, AfterCount,
      'FreeInstance must suppress FreeMem when the debounce thread outlived Destroy');
  finally
    Task.Free;
  end;
end;

procedure TTestSyncE2E.Test_FileSystemWatcherOutlivedDestroy_SuppressesFreeMem;
var
  BeforeCount, AfterCount: Integer;
  Watcher: uFileSystemWatcher.TFileSystemWatcher;
begin
  Watcher := uFileSystemWatcher.TFileSystemWatcher.Create(nil);
  try
    BeforeCount := uFileSystemWatcher.TFileSystemWatcher.RetainedInstanceCount;
    Watcher.MarkWatchThreadOutlivedDestroyForTest;
    Watcher.Free;
    Watcher := nil;
    AfterCount := uFileSystemWatcher.TFileSystemWatcher.RetainedInstanceCount;
    Assert.AreEqual(BeforeCount + 1, AfterCount,
      'FreeInstance must suppress FreeMem when the watch thread outlived Destroy');
  finally
    Watcher.Free;
  end;
end;

procedure TTestSyncE2E.Test_UnstableSource_IsNotCopied;
var
  Task: uSyncEngine.TSyncTask;
  Src, Dst, Err: string;
  StopWrite: TEvent;
  Writer: TThread;
  Copied: Boolean;
begin
  Src := TPath.Combine(FSourceDir, 'unstable.bin');
  Dst := TPath.Combine(FTargetDir, 'unstable.bin');
  TFile.WriteAllText(Src, 'partial');
  StopWrite := TEvent.Create(nil, True, False, '');
  Writer := TThread.CreateAnonymousThread(
    procedure
    var
      S: TFileStream;
      B: Byte;
    begin
      B := Ord('x');
      while StopWrite.WaitFor(40) <> wrSignaled do
      begin
        try
          S := TFileStream.Create(Src, fmOpenWrite or fmShareDenyNone);
          try
            S.Position := S.Size;
            S.WriteBuffer(B, 1);
          finally
            S.Free;
          end;
        except
        end;
      end;
    end);
  Writer.FreeOnTerminate := False;
  Task := uSyncEngine.TSyncTask.Create;
  try
    Task.SetStableWaitForTest(1000, 400);
    Writer.Start;
    Assert.IsFalse(Task.WaitUntilStableForTest(Src, 1000, 400),
      'Continuously written source must never be reported as stable');
    Copied := Task.SafeCopyWithRetryForTest(Src, Dst, Err);
    Assert.IsFalse(Copied, 'Unstable source must not be copied');
    Assert.IsFalse(TFile.Exists(Dst), 'No partial file should be written to target');
    Assert.IsTrue(Err <> '', 'An instability error must be reported');
  finally
    StopWrite.SetEvent;
    Writer.WaitFor;
    Writer.Free;
    StopWrite.Free;
    Task.Free;
  end;
end;

procedure TTestSyncE2E.Test_MoveToRecycle_SameNameCollisions_KeepBothFiles;
var
  BasePath, FilePath: string;
  I, Count: Integer;
  Files: TArray<string>;
  F: string;
begin
  BasePath := TPath.Combine(FTempDir, 'recycle_base');
  TDirectory.CreateDirectory(BasePath);
  FilePath := TPath.Combine(BasePath, 'same_name.txt');

  for I := 1 to 2 do
  begin
    TFile.WriteAllText(FilePath, 'content-' + IntToStr(I));
    Assert.IsTrue(TDelayedDeleteManager.MoveToRecycle(FilePath, BasePath),
      'MoveToRecycle should succeed for pass ' + IntToStr(I));
    Assert.IsFalse(TFile.Exists(FilePath), 'Source should be moved away');
  end;

  Files := TDelayedDeleteManager.GetRecycledFiles(BasePath);
  Count := 0;
  for F in Files do
    if Pos('same_name.txt', TPath.GetFileName(F)) > 0 then
      Inc(Count);
  Assert.AreEqual(2, Count,
    'Both same-name deletions must survive in the recycle bin without overwriting');
end;

procedure TTestSyncE2E.Test_CleanupStaleRecords_RemovesOldSyncHistoryByStartTime;
var
  DB: uSyncDatabase.TSyncDatabase;
  OldTS, NewTS: string;
  Removed: Integer;
  Remaining: Integer;
begin
  DB := uSyncDatabase.TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect, 'Test database should connect');
    DB.Connection.ExecSQL(
      'INSERT INTO sync_tasks (name, source_path, target_path) ' +
      'VALUES (''cleanup regression'', :src, :dst)',
      [TPath.Combine(FTempDir, 'src'), TPath.Combine(FTempDir, 'dst')]);
    OldTS := FormatDateTime('yyyy-mm-dd hh:nn:ss', IncDay(Now, -45));
    NewTS := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (1, ''manual'', :old_ts, ''success'')', [OldTS]);
    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (1, ''manual'', :new_ts, ''success'')', [NewTS]);
    Removed := DB.CleanupStaleRecords(30);
    Assert.IsTrue(Removed >= 1, 'CleanupStaleRecords should remove the stale history row');
    Remaining := DB.Connection.ExecSQLScalar(
      'SELECT COUNT(*) FROM sync_history WHERE start_time = :new_ts', [NewTS]);
    Assert.AreEqual(1, Integer(Remaining),
      'Fresh sync_history row must survive CleanupStaleRecords');
  finally
    DB.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncE2E);

end.
