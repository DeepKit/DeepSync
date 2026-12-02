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
  System.Types, System.SyncObjs, System.DateUtils, DeepBase.Manager;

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

    [Test]
    procedure Test_GetSyncHistory_GlobalLimitAndOrderAcrossTasks;
  end;

  // M2.4: 加密配置导出/导入的加解密内核验证。
  // 生产导出/导入接线不在本测试文件 Ownership 内；此处对真实 DeepBase.Protection
  // API 做往返、零明文、错口令 fail-closed 与导入目标密钥名合法性验证。
  [TestFixture]
  TTestEncryptedConfigTransfer = class
  public
    [Test]
    procedure Test_EncryptedConfig_RoundTrip_PreservesAllFields;

    [Test]
    procedure Test_EncryptedConfig_ExportContainsNoPlaintextSecret;

    [Test]
    procedure Test_EncryptedConfig_WrongPassword_FailsClosed;

    [Test]
    procedure Test_EncryptedConfig_TamperedPayload_FailsClosed;

    [Test]
    procedure Test_EncryptedConfig_ImportSecretNames_UseValidCharset;

    [Test]
    procedure Test_ProductionTransfer_EncryptSecrets_RoundTripAndZeroPlaintext;

    [Test]
    procedure Test_ProductionTransfer_WrongPassword_FailsClosed;
  end;

  [TestFixture]
  TTestHistoryCsv = class
  public
    [Test]
    procedure Test_Csv_RFC4180_EscapesCommaQuoteAndNewline;
    [Test]
    procedure Test_Csv_NeutralizesSpreadsheetFormulaPrefixes;
    [Test]
    procedure Test_CsvFile_WritesUTF8BOM_AndPreservesUnicode;
    [Test]
    procedure Test_HistoryForm_ConstructsAndRenders_WithoutListViewNPE;
  end;

  [TestFixture]
  TTestConfigTransferStore = class
  private
    FTempDir: string;
    FSecretName: string;
    FUB: TDeepBaseManager;
    FOriginalDBPath: string;
    FInitializedHere: Boolean;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Test_ImportFromFile_WritesDecryptedSecretToTargetStore;
    [Test]
    procedure Test_ImportFromFile_WrongPassword_LeavesTargetStoreUnchanged;
    [Test]
    procedure Test_ImportFromFile_InvalidLaterEntry_WritesNothing;
  end;

  [TestFixture]
  TTestAirGap = class
  private
    FTempDir: string;
    FUB: TDeepBaseManager;
    FInitializedHere: Boolean;
    FOriginalAirGap: Boolean;
    FOriginalDiscovery: string;
    FOriginalRelay: string;
    procedure WriteConfig(const AXml: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure Test_AirGappedOptions_WriteHardCutAndPrivateEndpoints;
    [Test]
    procedure Test_AirGappedOptions_DefaultListenerIsSingleValidAddress;
    [Test]
    procedure Test_AirGappedOptions_PublicEndpointLeavesConfigUnchanged;
    [Test]
    procedure Test_AirGappedOptions_SanitizesExistingDeviceAddresses;
    [Test]
    procedure Test_AirGappedOptions_ColdStartKeepsOnlyDynamicDeviceAddress;
    [Test]
    procedure Test_PrivateEndpointPolicy_AllowsLanAndRejectsPublic;
    [Test]
    procedure Test_AllowedDeviceAddressPolicy_KeepsDynamicAndPrivateOnly;
    [Test]
    procedure Test_PrivateHostPolicy_UsesParsedAddressRanges;
    [Test]
    procedure Test_PrivateHostPolicy_RejectsNonIpv6Brackets;
    [Test]
    procedure Test_DiscoveryEndpointPolicy_AllowsOnlyValidCertificatePin;
    [Test]
    procedure Test_AirGappedOptions_TempWriteFailurePreservesConfig;
    [Test]
    procedure Test_AirGappedOptions_ReplaceFailurePreservesConfig;
    [Test]
    procedure Test_SentryWithDSN_DisabledInAirGappedMode;
  end;

implementation

uses
  uSyncEngine, uSyncDatabase, uFileScanner, uFileCopyUtils, uFileSystemWatcher,
  uDelayedDelete, System.Generics.Collections,
  DeepBase.Protection, DeepBase.Exceptions, DeepBase.Security, DeepBase.Config,
  uSyncthingAPI, uSentryClient,
  uSettingsForm, uSyncHistoryForm, uAgentSupervisor;

procedure AssertRaisesException(const AAction: TTestLocalMethod;
  const AExceptionClass: ExceptClass; const AMessage: string);
var
  Raised: Boolean;
begin
  Raised := False;
  try
    AAction;
  except
    on E: Exception do
      if (AExceptionClass = nil) or E.InheritsFrom(AExceptionClass) then
        Raised := True
      else
        raise;
  end;
  Assert.IsTrue(Raised, AMessage);
end;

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

procedure TTestSyncE2E.Test_GetSyncHistory_GlobalLimitAndOrderAcrossTasks;
var
  DB: TSyncDatabase;
  DBTask: uSyncDatabase.TSyncTask;
  Task1, Task2: Integer;
  History: TArray<uSyncDatabase.TSyncHistory>;
begin
  DB := TSyncDatabase.Create(FDBPath);
  try
    Assert.IsTrue(DB.Connect);
    FillChar(DBTask, SizeOf(DBTask), 0);
    DBTask.Name := 'history-task-1';
    DBTask.SourcePath := FSourceDir;
    DBTask.TargetPath := FTargetDir;
    DBTask.SyncMode := smManual;
    DBTask.SyncDirection := sdSourceToTarget;
    DBTask.IsEnabled := True;
    Task1 := DB.CreateSyncTask(DBTask);
    DBTask.Name := 'history-task-2';
    DBTask.TargetPath := TPath.Combine(FTempDir, 'target-2');
    Task2 := DB.CreateSyncTask(DBTask);
    Assert.IsTrue((Task1 > 0) and (Task2 > 0));

    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (:task, ''manual'', ''2026-01-01 10:00:00'', ''oldest'')', [Task1]);
    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (:task, ''manual'', ''2026-01-01 12:00:00'', ''newest'')', [Task2]);
    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (:task, ''manual'', ''2026-01-01 11:00:00'', ''tie-task-1'')', [Task1]);
    DB.Connection.ExecSQL(
      'INSERT INTO sync_history (task_id, sync_type, start_time, status) ' +
      'VALUES (:task, ''manual'', ''2026-01-01 11:00:00'', ''tie-task-2'')', [Task2]);

    History := DB.GetSyncHistory(0, 3);
    Assert.AreEqual<Integer>(3, Length(History),
      'The global limit must apply to the combined result, not once per task');
    Assert.AreEqual('newest', History[0].Status);
    Assert.AreEqual('tie-task-2', History[1].Status,
      'Equal timestamps must be ordered by descending row ID');
    Assert.AreEqual('tie-task-1', History[2].Status);
  finally
    DB.Free;
  end;
end;

{ TTestEncryptedConfigTransfer }

procedure TTestEncryptedConfigTransfer.Test_EncryptedConfig_RoundTrip_PreservesAllFields;
const
  Password = 'Correct-Passphrase';
var
  Plain, Encrypted, Decrypted: string;
begin
  Plain :=
    'S3AccessKey=AKIA-DUMMY-KEY-0001'#13#10 +
    'S3SecretKey=s3cr3t/plus+equals='#13#10 +
    'Network.DiscoveryServer=https://10.0.0.9:8443/?id=ABC'#13#10 +
    'Network.RelayServer=relay://10.0.0.10:22067/?id=' + StringOfChar('A', 56);
  Encrypted := TBasicProtection.EncryptSensitiveData(Plain, Password);
  Assert.IsTrue(Encrypted.StartsWith('UBP1|'),
    'Export must use PBKDF2-HMAC-SHA256 + AES-256-GCM (UBP1| envelope)');
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted, Password);
  Assert.AreEqual(Plain, Decrypted,
    'Round-trip must preserve every exported field byte-for-byte');
end;

procedure TTestEncryptedConfigTransfer.Test_EncryptedConfig_ExportContainsNoPlaintextSecret;
const
  Secret = 'TOP-SECRET-S3-KEY-DO-NOT-LEAK';
  Password = 'Correct-Passphrase';
var
  Encrypted: string;
begin
  Encrypted := TBasicProtection.EncryptSensitiveData(Secret, Password);
  Assert.IsFalse(Encrypted.Contains(Secret),
    'Export file must contain zero plaintext secrets');
  Assert.IsFalse(Encrypted.Contains('TOP-SECRET'),
    'Even a plaintext secret prefix must not appear in export');
  Assert.IsTrue(Encrypted.StartsWith('UBP1|'),
    'Export must be a protected envelope, not plaintext');
end;

procedure TTestEncryptedConfigTransfer.Test_EncryptedConfig_WrongPassword_FailsClosed;
const
  Password = 'Correct-Passphrase';
var
  Encrypted: string;
begin
  Encrypted := TBasicProtection.EncryptSensitiveData(
    'S3SecretKey=s3cr3t', Password);
  AssertRaisesException(
    procedure
    begin
      TBasicProtection.DecryptSensitiveData(Encrypted, 'Wrong-Passphrase');
    end,
    EDecryptionException,
    'Wrong import password must fail closed with EDecryptionException');
end;

procedure TTestEncryptedConfigTransfer.Test_EncryptedConfig_TamperedPayload_FailsClosed;
const
  Password = 'Correct-Passphrase';
var
  Encrypted, Tampered: string;
begin
  Encrypted := TBasicProtection.EncryptSensitiveData(
    'S3SecretKey=s3cr3t', Password);
  // Flip the last hex pair of the payload to simulate a tampered export file.
  Tampered := Copy(Encrypted, 1, Length(Encrypted) - 2) +
    IntToHex(StrToInt('$' + Copy(Encrypted, Length(Encrypted) - 1, 2)) xor $01, 2);
  AssertRaisesException(
    procedure
    begin
      TBasicProtection.DecryptSensitiveData(Tampered, Password);
    end,
    EDecryptionException,
    'Tampered export must fail closed via AES-GCM authentication');
end;

procedure TTestEncryptedConfigTransfer.Test_EncryptedConfig_ImportSecretNames_UseValidCharset;
begin
  // Import writes secrets into DeepBase.Security via SaveSecret; the store
  // accepts only [A-Za-z0-9_.-] names. Guard the names the importer emits.
  Assert.IsTrue(TDeepBaseSecurity.IsValidSecretName('deepsync.s3.access_key'),
    'Dotted underscore secret name must be importable');
  Assert.IsTrue(TDeepBaseSecurity.IsValidSecretName('deepsync-s3-secret-key-1'),
    'Hyphenated secret name must be importable');
  Assert.IsFalse(TDeepBaseSecurity.IsValidSecretName('bad name/with space'),
    'Invalid charset must be rejected before SaveSecret is called');
end;

procedure TTestEncryptedConfigTransfer.Test_ProductionTransfer_EncryptSecrets_RoundTripAndZeroPlaintext;
const
  Password = 'Prod-Passphrase';
  N1 = 'deepsync.cloudtask.s3.accesskey';
  V1 = 'AKIA-DUMMY-KEY-0001';
  N2 = 'deepsync.cloudtask.s3.secretkey';
  V2 = 's3cr3t/plus+equals=';
var
  Secrets, Decoded: TSecretEntryArray;
  Envelope: string;
begin
  SetLength(Secrets, 2);
  Secrets[0].Name := N1; Secrets[0].Value := V1;
  Secrets[1].Name := N2; Secrets[1].Value := V2;
  Envelope := TSettingsConfigTransfer.EncryptSecrets(Secrets, Password);
  // 真实生产导出文件：仅 UBP1| 密文，零明文密钥/名称
  Assert.IsTrue(Envelope.StartsWith('UBP1|'),
    'Production export must be a UBP1| envelope');
  Assert.IsFalse(Envelope.Contains(V1), 'Access key must not appear in plaintext');
  Assert.IsFalse(Envelope.Contains(V2), 'Secret key must not appear in plaintext');
  Assert.IsFalse(Envelope.Contains(N1), 'Secret name must not appear in plaintext');
  Decoded := TSettingsConfigTransfer.DecryptSecrets(Envelope, Password);
  Assert.AreEqual<Integer>(2, Length(Decoded), 'Round-trip must preserve secret count');
  Assert.AreEqual(N1, Decoded[0].Name, 'First secret name preserved');
  Assert.AreEqual(V1, Decoded[0].Value, 'First secret value preserved');
  Assert.AreEqual(N2, Decoded[1].Name, 'Second secret name preserved');
  Assert.AreEqual(V2, Decoded[1].Value, 'Second secret value preserved');
end;

procedure TTestEncryptedConfigTransfer.Test_ProductionTransfer_WrongPassword_FailsClosed;
const
  Password = 'Prod-Passphrase';
var
  Secrets: TSecretEntryArray;
  Envelope: string;
begin
  SetLength(Secrets, 1);
  Secrets[0].Name := 'deepsync.cloudtask.s3.secretkey';
  Secrets[0].Value := 's3cr3t';
  Envelope := TSettingsConfigTransfer.EncryptSecrets(Secrets, Password);
  AssertRaisesException(
    procedure
    begin
      TSettingsConfigTransfer.DecryptSecrets(Envelope, 'Wrong-Passphrase');
    end,
    EDecryptionException,
    'Production import must fail closed on wrong password before any Secret is written');
end;

procedure TTestHistoryCsv.Test_Csv_RFC4180_EscapesCommaQuoteAndNewline;
var
  Items: TArray<TOmniHistoryItem>;
  Csv: string;
begin
  SetLength(Items, 1);
  Items[0].ID := 7;
  Items[0].TaskID := 11;
  Items[0].SyncType := 'local';
  Items[0].ErrorMessage := 'failed, said "bad"'#13#10'next line';
  Items[0].Status := 'error';
  Csv := TSyncHistoryForm.BuildCsv(Items);
  Assert.IsTrue(Csv.Contains('"failed, said ""bad""'#13#10'next line"'),
    'Commas, quotes and embedded CRLF must follow RFC4180 escaping');
  Assert.IsTrue(Csv.EndsWith(',error'#13#10),
    'Exported rows must retain CRLF record separators');
end;

procedure TTestHistoryCsv.Test_Csv_NeutralizesSpreadsheetFormulaPrefixes;
const
  Dangerous: array[0..6] of string = (
    '=1+1', '+SUM(A1:A2)', '-1+2', '@SUM(A1:A2)', #9'cmd',
    #13'cmd', #10'cmd');
var
  I: Integer;
  Escaped: string;
begin
  for I := 0 to High(Dangerous) do
  begin
    Escaped := TSyncHistoryForm.CsvEscape(Dangerous[I]);
    if (Dangerous[I][1] = #10) or (Dangerous[I][1] = #13) then
      Assert.IsTrue(Escaped.StartsWith('"''' + Dangerous[I]),
        Format('CSV value %d must quote the neutralized line break as text', [I]))
    else
      Assert.IsTrue(Escaped.StartsWith('''' + Dangerous[I]),
        Format('CSV value %d must be prefixed with an apostrophe before Excel evaluates it',
          [I]));
  end;
  Assert.AreEqual('plain text', TSyncHistoryForm.CsvEscape('plain text'),
    'Ordinary text must not be modified');
end;

procedure TTestHistoryCsv.Test_CsvFile_WritesUTF8BOM_AndPreservesUnicode;
var
  TempDir, FileName: string;
  Items: TArray<TOmniHistoryItem>;
  Bytes: TBytes;
  Text: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncHistoryCsv_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(TempDir);
  try
    FileName := TPath.Combine(TempDir, 'history.csv');
    SetLength(Items, 1);
    Items[0].ID := 1;
    Items[0].TaskID := 2;
    Items[0].SyncType := 'local';
    Items[0].ErrorMessage := '同步失败：文件不存在';
    Items[0].Status := 'error';
    TSyncHistoryForm.WriteCsvFile(FileName, Items);
    Bytes := TFile.ReadAllBytes(FileName);
    Assert.IsTrue(Length(Bytes) >= 3, 'CSV file must not be empty');
    Assert.AreEqual<Byte>($EF, Bytes[0], 'UTF-8 BOM byte 1');
    Assert.AreEqual<Byte>($BB, Bytes[1], 'UTF-8 BOM byte 2');
    Assert.AreEqual<Byte>($BF, Bytes[2], 'UTF-8 BOM byte 3');
    Text := TFile.ReadAllText(FileName, TEncoding.UTF8);
    Assert.IsTrue(Text.Contains(Items[0].ErrorMessage),
      'Chinese error text must round-trip as UTF-8');
    Assert.IsTrue(Text.StartsWith('id,taskId,syncType,'),
      'CSV must retain its stable header');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestHistoryCsv.Test_HistoryForm_ConstructsAndRenders_WithoutListViewNPE;
var
  Form: TSyncHistoryForm;
  Items: TArray<TOmniHistoryItem>;
begin
  // 回归：CreateControls 里 ComboFilter.ItemIndex := 0 会同步触发 DoChange，
  // 若此时 OnChange 已挂上，回调进 UpdateListView 就解引用尚未创建的 ListView。
  // 直接把整条构造+渲染路径跑一遍，构造期 AV 会在这里复现。
  Form := TSyncHistoryForm.Create(nil);
  try
    SetLength(Items, 2);
    Items[0].ID := 1;
    Items[0].TaskID := 5;
    Items[0].SyncType := 'manual';
    Items[0].Status := 'success';
    Items[0].StartTime := Now;
    Items[0].EndTime := Now;
    Items[1].ID := 2;
    Items[1].TaskID := 5;
    Items[1].SyncType := 'realtime';
    Items[1].Status := 'error';
    Items[1].ErrorMessage := 'boom';
    Items[1].StartTime := Now - 40;
    Items[1].EndTime := Now;

    Form.SetHistoryItems(Items, 5);
  finally
    Form.Free;
  end;
end;

procedure TTestConfigTransferStore.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncConfigTransfer_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FTempDir);
  FSecretName := 'DeepSync.CloudTask.' +
    StringReplace(StringReplace(StringReplace(TGUID.NewGuid.ToString,
      '-', '', [rfReplaceAll]), '{', '', [rfReplaceAll]), '}', '', [rfReplaceAll]) +
    '.s3SecretKey';
  FUB := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(FUB, 'DeepBase manager must be available');
  FOriginalDBPath := FUB.ConfigDBPath;
  FInitializedHere := False;
  if not FUB.IsInitialized then
  begin
    Assert.IsTrue(FUB.InitializeWithDB(TPath.Combine(FTempDir, 'deepbase.db')),
      'DeepBase must initialize for target-store import: ' + FUB.LastError);
    FInitializedHere := True;
  end;
  Assert.IsNotNull(FUB.Security, 'Target secret store must be available');
end;

procedure TTestConfigTransferStore.TearDown;
begin
  if Assigned(FUB) and Assigned(FUB.Security) and (FSecretName <> '') then
    FUB.Security.DeleteSecret(FSecretName);
  if FInitializedHere then
  begin
    FUB.Finalize;
    if FOriginalDBPath <> '' then
      Assert.IsTrue(FUB.InitializeWithDB(FOriginalDBPath),
        'DeepBase must be restored after target-store import: ' + FUB.LastError)
    else
      Assert.IsTrue(FUB.Initialize,
        'DeepBase must be restored after target-store import: ' + FUB.LastError);
  end;
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestConfigTransferStore.Test_ImportFromFile_WritesDecryptedSecretToTargetStore;
const
  Password = 'Target-Store-Passphrase';
  SecretValue = 'imported-s3-secret-value';
var
  Secrets: TSecretEntryArray;
  FileName: string;
begin
  SetLength(Secrets, 1);
  Secrets[0].Name := FSecretName;
  Secrets[0].Value := SecretValue;
  FileName := TPath.Combine(FTempDir, 'credentials.export');
  TFile.WriteAllText(FileName,
    TSettingsConfigTransfer.EncryptSecrets(Secrets, Password), TEncoding.UTF8);
  Assert.AreEqual(1, TSettingsConfigTransfer.ImportFromFile(FileName, Password),
    'Import must report the number of secrets written');
  Assert.AreEqual(SecretValue, FUB.Security.LoadSecret(FSecretName),
    'Import must write the decrypted value into the real DeepBase.Security store');
end;

procedure TTestConfigTransferStore.Test_ImportFromFile_WrongPassword_LeavesTargetStoreUnchanged;
const
  Password = 'Target-Store-Passphrase';
  OriginalValue = 'must-not-change';
var
  Secrets: TSecretEntryArray;
  FileName: string;
begin
  FUB.Security.SaveSecret(FSecretName, OriginalValue, 'pre-import value');
  SetLength(Secrets, 1);
  Secrets[0].Name := FSecretName;
  Secrets[0].Value := 'replacement-value';
  FileName := TPath.Combine(FTempDir, 'credentials.export');
  TFile.WriteAllText(FileName,
    TSettingsConfigTransfer.EncryptSecrets(Secrets, Password), TEncoding.UTF8);
  AssertRaisesException(
    procedure
    begin
      TSettingsConfigTransfer.ImportFromFile(FileName, 'Wrong-Passphrase');
    end,
    EDecryptionException,
    'Wrong password must fail before the target secret store is modified');
  Assert.AreEqual(OriginalValue, FUB.Security.LoadSecret(FSecretName),
    'Failed import must leave the pre-existing target secret unchanged');
end;

procedure TTestConfigTransferStore.Test_ImportFromFile_InvalidLaterEntry_WritesNothing;
const
  Password = 'Target-Store-Passphrase';
var
  Secrets: TSecretEntryArray;
  FileName: string;
begin
  SetLength(Secrets, 2);
  Secrets[0].Name := FSecretName;
  Secrets[0].Value := 'must-not-be-written';
  Secrets[1].Name := 'DeepSync.CloudTask.invalid name';
  Secrets[1].Value := 'invalid';
  FileName := TPath.Combine(FTempDir, 'credentials.export');
  TFile.WriteAllText(FileName,
    TSettingsConfigTransfer.EncryptSecrets(Secrets, Password), TEncoding.UTF8);
  AssertRaisesException(
    procedure
    begin
      TSettingsConfigTransfer.ImportFromFile(FileName, Password);
    end,
    Exception,
    'An invalid entry must reject the complete decrypted batch before any write');
  Assert.IsFalse(FUB.Security.SecretExists(FSecretName),
    'A valid earlier entry must remain unwritten when a later entry is invalid');
end;

{ TTestAirGap }

procedure TTestAirGap.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSyncAirGap_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FTempDir);
  FUB := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(FUB, 'DeepBase manager should be available');
  FInitializedHere := False;
  if not FUB.IsInitialized then
  begin
    Assert.IsTrue(FUB.InitializeWithDB(TPath.Combine(FTempDir, 'config.db')),
      'DeepBase must initialize for Air-Gap configuration tests: ' + FUB.LastError);
    FInitializedHere := True;
  end;
  FOriginalAirGap := GetConfigBool('Network.AirGappedMode', False);
  FOriginalDiscovery := GetConfig('Network.DiscoveryServer', '');
  FOriginalRelay := GetConfig('Network.RelayServer', '');
  SetConfigBool('Network.AirGappedMode', True);
end;

procedure TTestAirGap.TearDown;
begin
  SetConfigBool('Network.AirGappedMode', FOriginalAirGap);
  SetConfig('Network.DiscoveryServer', FOriginalDiscovery);
  SetConfig('Network.RelayServer', FOriginalRelay);
  if FInitializedHere then
    FUB.Finalize;
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestAirGap.WriteConfig(const AXml: string);
begin
  TFile.WriteAllText(TPath.Combine(FTempDir, 'config.xml'), AXml, TEncoding.UTF8);
end;

procedure TTestAirGap.Test_AirGappedOptions_WriteHardCutAndPrivateEndpoints;
var
  Api: TSyncthingAPI;
  Xml: string;
begin
  SetConfig('Network.DiscoveryServer', 'https://192.168.1.10:8443');
  SetConfig('Network.RelayServer',
    'relay://10.0.0.10:22067/?id=' + StringOfChar('A', 56));
  Assert.AreEqual('https://192.168.1.10:8443', GetConfig('Network.DiscoveryServer', ''));
  Assert.AreEqual('relay://10.0.0.10:22067/?id=' + StringOfChar('A', 56),
    GetConfig('Network.RelayServer', ''));
  WriteConfig('<configuration/>');
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsTrue(Api.EnsureAirGappedOptions,
      'Air-Gapped options must be written to a fresh configuration');
    Xml := TFile.ReadAllText(TPath.Combine(FTempDir, 'config.xml'));
    Assert.IsTrue(Xml.Contains('<globalAnnounceEnabled>true</globalAnnounceEnabled>'),
      'An explicit private discovery server must enable Syncthing discovery' + sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<relaysEnabled>true</relaysEnabled>'),
      'An explicit private relay requires Syncthing relay support' +
      sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<natEnabled>false</natEnabled>'));
    Assert.IsTrue(Xml.Contains('<urAccepted>-1</urAccepted>'));
    Assert.IsTrue(Xml.Contains('<autoUpgradeIntervalH>0</autoUpgradeIntervalH>'));
    Assert.IsTrue(Xml.Contains('<localAnnounceEnabled>false</localAnnounceEnabled>'),
      'Air-Gap must not enable LAN discovery alongside the explicit private service');
    Assert.IsTrue(Xml.Contains('<globalAnnounceServer>https://192.168.1.10:8443</globalAnnounceServer>'));
    Assert.IsTrue(Xml.Contains('<listenAddress>tcp://0.0.0.0:22000</listenAddress>'));
    Assert.IsTrue(Xml.Contains('<listenAddress>relay://10.0.0.10:22067/?id=' +
      StringOfChar('A', 56) + '</listenAddress>'));
    Assert.IsFalse(Xml.Contains('relays.syncthing.net'));
    Assert.IsFalse(Xml.Contains('crashReportingURL>https'), 'Crash reporting URL must be cleared');
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_AirGappedOptions_DefaultListenerIsSingleValidAddress;
var
  Api: TSyncthingAPI;
  Xml: string;
begin
  SetConfig('Network.DiscoveryServer', '');
  SetConfig('Network.RelayServer', '');
  WriteConfig('<configuration/>');
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsTrue(Api.EnsureAirGappedOptions);
    Xml := TFile.ReadAllText(TPath.Combine(FTempDir, 'config.xml'));
    Assert.IsTrue(Xml.Contains('<globalAnnounceEnabled>false</globalAnnounceEnabled>'),
      'Discovery must remain disabled when no private server is configured' + sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<localAnnounceEnabled>false</localAnnounceEnabled>'),
      'LAN discovery must remain disabled when no private server is configured' + sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<relaysEnabled>false</relaysEnabled>'),
      'No explicit relay must keep all relay use disabled' + sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<listenAddress>tcp://0.0.0.0:22000</listenAddress>'),
      'Default listener must be one valid Syncthing listen address');
    Assert.IsFalse(Xml.Contains(',quic://'), 'Comma-combined listen addresses are invalid');
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_AirGappedOptions_PublicEndpointLeavesConfigUnchanged;
const
  OriginalXml = '<configuration><options><listenAddress>tcp://10.0.0.5:22000</listenAddress></options></configuration>';
var
  Api: TSyncthingAPI;
  FileName: string;
begin
  FileName := TPath.Combine(FTempDir, 'config.xml');
  WriteConfig(OriginalXml);
  SetConfig('Network.DiscoveryServer', 'https://discovery.example.com');
  SetConfig('Network.RelayServer', '');
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsFalse(Api.EnsureAirGappedOptions,
      'A public endpoint must fail closed before configuration is rewritten');
    Assert.AreEqual(OriginalXml, TFile.ReadAllText(FileName),
      'Rejected Air-Gapped configuration must remain byte-for-byte stable');
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_AirGappedOptions_SanitizesExistingDeviceAddresses;
const
  ExistingXml =
    '<configuration>' +
    '<device id="AAAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA">' +
    '<address>tcp://93.184.216.34:22000</address>' +
    '<address>quic://192.168.1.20:22000</address>' +
    '<address>dynamic</address>' +
    '<address>relay://10.0.0.7:22067</address>' +
    '</device>' +
    '<device id="BBBBBBBB-BBBBBBB-BBBBBBB-BBBBBBB-BBBBBBB-BBBBBBB-BBBBBBB-BBBBBBB">' +
    '<address>tcp://203.0.113.9:22000</address>' +
    '</device>' +
    '</configuration>';
var
  Api: TSyncthingAPI;
  Xml: string;
begin
  SetConfig('Network.DiscoveryServer', '');
  SetConfig('Network.RelayServer', '');
  WriteConfig(ExistingXml);
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsTrue(Api.EnsureAirGappedOptions,
      'Air-Gapped options must be applied to an existing configuration');
    Xml := TFile.ReadAllText(TPath.Combine(FTempDir, 'config.xml'));
    Assert.IsFalse(Xml.Contains('93.184.216.34'),
      'A public device address must not survive Air-Gapped policy' + sLineBreak + Xml);
    Assert.IsFalse(Xml.Contains('203.0.113.9'),
      'A public device address must not survive Air-Gapped policy' + sLineBreak + Xml);
    Assert.IsFalse(Xml.Contains('relay://10.0.0.7'),
      'A device-level relay anchor would bypass relaysEnabled and must be removed' +
      sLineBreak + Xml);
    Assert.IsTrue(Xml.Contains('<address>quic://192.168.1.20:22000</address>'),
      'A private literal device address must survive Air-Gapped policy' + sLineBreak + Xml);
    Assert.AreEqual<Integer>(2, Length(Xml.Split(['<address>dynamic</address>'])) - 1,
      'Each device must keep one dynamic address after sanitization' + sLineBreak + Xml);
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_AirGappedOptions_ColdStartKeepsOnlyDynamicDeviceAddress;
const
  ColdXml =
    '<configuration>' +
    '<device id="LOCAL-DEVICE"><address>dynamic</address></device>' +
    '</configuration>';
var
  Api: TSyncthingAPI;
  Xml: string;
begin
  SetConfig('Network.DiscoveryServer', '');
  SetConfig('Network.RelayServer', '');
  WriteConfig(ColdXml);
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsTrue(Api.EnsureAirGappedOptions,
      'Air-Gapped options must apply to a cold-start configuration');
    Xml := TFile.ReadAllText(TPath.Combine(FTempDir, 'config.xml'));
    Assert.IsTrue(Xml.Contains('<address>dynamic</address>'),
      'A cold-start device must keep its dynamic address' + sLineBreak + Xml);
    Assert.AreEqual<Integer>(1, Length(Xml.Split(['<address>dynamic</address>'])) - 1,
      'Address sanitization must not duplicate dynamic addresses' + sLineBreak + Xml);
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_PrivateEndpointPolicy_AllowsLanAndRejectsPublic;
begin
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer(''));
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer('http://10.0.0.8:8443'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer('http://localhost:8080'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer('http://[fd00::1]:8080'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://discovery.example.com'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('http://stdiscosrv.local'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('http://8.8.8.8:8080'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('ftp://10.0.0.8/discovery'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('http://10.0.0.8,http://10.0.0.9'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://user:pass@10.0.0.8'));

  Assert.IsTrue(TSyncthingAPI.IsPrivateRelayAddress(''));
  Assert.IsTrue(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://192.168.1.2:22067/?id=' + StringOfChar('A', 56)));
  Assert.IsTrue(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://[fd00::2]:22067/?id=' + StringOfChar('B', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('relay://192.168.1.2:22067'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://192.168.1.2:22067/?id=short'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://192.168.1.2:22067/?id=' + StringOfChar('A', 55) + '0'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://192.168.1.2:22067/?id=' + StringOfChar('A', 56) + '&id=' + StringOfChar('B', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('tcp://192.168.1.2:22000'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('quic://[fd00::2]:22000'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('relay://relay:22067/?id=' + StringOfChar('A', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('relay://8.8.8.8:22067/?id=' + StringOfChar('A', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://relay.example.com:22067/?id=' + StringOfChar('A', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('relay://default'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress('https://10.0.0.2:22067/?id=' + StringOfChar('A', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateRelayAddress(
    'relay://user:pass@10.0.0.2:22067/?id=' + StringOfChar('A', 56)));
end;

procedure TTestAirGap.Test_AllowedDeviceAddressPolicy_KeepsDynamicAndPrivateOnly;
var
  Sanitized: TArray<string>;
begin
  Assert.IsTrue(TSyncthingAPI.IsAllowedDeviceAddress('dynamic'));
  Assert.IsTrue(TSyncthingAPI.IsAllowedDeviceAddress('tcp://10.0.0.5:22000'));
  Assert.IsTrue(TSyncthingAPI.IsAllowedDeviceAddress('quic://[fd00::5]:22000'));
  Assert.IsFalse(TSyncthingAPI.IsAllowedDeviceAddress('tcp://8.8.8.8:22000'));
  Assert.IsFalse(TSyncthingAPI.IsAllowedDeviceAddress('tcp://sync.example.com:22000'));
  Assert.IsFalse(TSyncthingAPI.IsAllowedDeviceAddress(
    'relay://10.0.0.9:22067/?id=' + StringOfChar('A', 56)),
    'A device-level relay anchor bypasses relaysEnabled and must be dropped');
  Assert.IsFalse(TSyncthingAPI.IsAllowedDeviceAddress(''), 'An empty address is not a usable endpoint');

  Sanitized := TSyncthingAPI.SanitizeDeviceAddressList(
    ['dynamic', 'tcp://10.0.0.5:22000', 'tcp://8.8.8.8:22000']);
  Assert.IsTrue(Length(Sanitized) = 2,
    'Only the dynamic entry and the private literal survive');
  Assert.IsTrue(Sanitized[0] = 'dynamic', 'The first surviving entry must be dynamic');
  Assert.IsTrue(Sanitized[1] = 'tcp://10.0.0.5:22000',
    'The private literal must survive the filter');

  Sanitized := TSyncthingAPI.SanitizeDeviceAddressList(['tcp://8.8.8.8:22000']);
  Assert.IsTrue(Length(Sanitized) = 1, 'An all-rejected list must yield exactly one entry');
  Assert.IsTrue(Sanitized[0] = 'dynamic',
    'A device stripped of every compliant address must fall back to dynamic discovery');
end;

procedure TTestAirGap.Test_PrivateHostPolicy_UsesParsedAddressRanges;
begin
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('10.0.0.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('172.16.0.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('172.31.255.255'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('192.168.1.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('169.254.1.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('127.0.0.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('::1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('[::1]'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('fc00::1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('fd00::1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('fe80::1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('febf::1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('::ffff:10.0.0.1'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('::ffff:127.0.0.1'));

  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('8.8.8.8'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('172.15.0.1'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('172.32.0.1'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('127.0.0.2'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('169.253.0.1'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('2001:4860:4860::8888'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('fec0::1'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('::'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('::ffff:8.8.8.8'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('fd00::gg'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('fc'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('fe80not-an-address'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('fe80::1%12'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('service.localhost'));
end;

procedure TTestAirGap.Test_PrivateHostPolicy_RejectsNonIpv6Brackets;
begin
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('[10.0.0.1]'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('[127.0.0.1]'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateHost('[localhost]'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('[::1]'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateHost('[fd00::1]'));
end;

procedure TTestAirGap.Test_DiscoveryEndpointPolicy_AllowsOnlyValidCertificatePin;
begin
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443/'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443/discovery'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443?id=ID'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443/?id=ID'));
  Assert.IsTrue(TSyncthingAPI.IsPrivateDiscoveryServer(
    'https://10.0.0.8:8443/?id=' + StringOfChar('A', 56)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer(
    'https://10.0.0.8:8443/?id=' + StringOfChar('A', 55)));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer(
    'https://10.0.0.8:8443/?id=' + StringOfChar('A', 56) + '&x=1'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443?'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443#fragment'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://10.0.0.8:8443#'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://user:pass@10.0.0.8:8443'));
  Assert.IsFalse(TSyncthingAPI.IsPrivateDiscoveryServer('https://@10.0.0.8:8443'));
end;

procedure TTestAirGap.Test_AirGappedOptions_TempWriteFailurePreservesConfig;
const
  OriginalXml = '<configuration><options><listenAddress>tcp://10.0.0.5:22000</listenAddress></options></configuration>';
var
  Api: TSyncthingAPI;
  FileName, TempPath: string;
begin
  FileName := TPath.Combine(FTempDir, 'config.xml');
  TempPath := FileName + '.tmp';
  WriteConfig(OriginalXml);
  TDirectory.CreateDirectory(TempPath);
  SetConfig('Network.DiscoveryServer', 'https://10.0.0.8:8443');
  SetConfig('Network.RelayServer', '');
  Api := TSyncthingAPI.Create;
  try
    Api.ConfigPath := FTempDir;
    Assert.IsFalse(Api.EnsureAirGappedOptions,
      'A failed temporary-file write must fail closed');
    Assert.AreEqual(OriginalXml, TFile.ReadAllText(FileName),
      'A failed configuration write must preserve the original bytes');
  finally
    Api.Free;
  end;
end;

procedure TTestAirGap.Test_AirGappedOptions_ReplaceFailurePreservesConfig;
const
  OriginalXml = '<configuration><options><listenAddress>tcp://10.0.0.5:22000</listenAddress></options></configuration>';
var
  Api: TSyncthingAPI;
  FileName: string;
  Lock: TFileStream;
begin
  FileName := TPath.Combine(FTempDir, 'config.xml');
  WriteConfig(OriginalXml);
  SetConfig('Network.DiscoveryServer', 'https://10.0.0.8:8443');
  SetConfig('Network.RelayServer', '');
  Lock := TFileStream.Create(FileName, fmOpenRead, fmShareDenyWrite);
  try
    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := FTempDir;
      Assert.IsFalse(Api.EnsureAirGappedOptions,
        'A failed atomic replacement must fail closed');
    finally
      Api.Free;
    end;
  finally
    Lock.Free;
  end;
  Assert.AreEqual(OriginalXml, TFile.ReadAllText(FileName),
    'A failed atomic replacement must preserve the original bytes');
  Assert.IsFalse(TFile.Exists(FileName + '.tmp'),
    'A failed atomic replacement must clean up its temporary file');
end;

procedure TTestAirGap.Test_SentryWithDSN_DisabledInAirGappedMode;
var
  SentryConfig: TSentryConfig;
  Sentry: TSentryClient;
begin
  SetConfigBool('Network.AirGappedMode', True);
  SentryConfig := Default(TSentryConfig);
  SentryConfig.DSN := 'https://public@example.invalid/1';
  SentryConfig.Environment := 'test';
  SentryConfig.Release := 'test';
  SentryConfig.SampleRate := 1.0;
  SentryConfig.MaxQueueSize := 1;
  Sentry := TSentryClient.Create(SentryConfig);
  try
    Sentry.Initialize;
    Sentry.CaptureMessage('must not leave the process');
    Assert.IsFalse(Sentry.Enabled,
      'A configured DSN must not enable Sentry while Air-Gapped mode is active');
  finally
    Sentry.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncE2E);
  TDUnitX.RegisterTestFixture(TTestEncryptedConfigTransfer);
  TDUnitX.RegisterTestFixture(TTestHistoryCsv);
  TDUnitX.RegisterTestFixture(TTestConfigTransferStore);
  TDUnitX.RegisterTestFixture(TTestAirGap);

end.
