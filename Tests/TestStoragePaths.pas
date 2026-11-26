unit TestStoragePaths;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  uStoragePaths;

type
  [TestFixture]
  TTestStoragePaths = class
  public
    [Test]
    procedure Test_NormalizeDirectoryPath_AppendsDelimiter;

    [Test]
    procedure Test_MoveFileToDataDirectory_MovesWhenTargetMissing;

    [Test]
    procedure Test_EnsureDataDirectory_AlwaysUsesDataSubdir;

    [Test]
    procedure Test_BuildAgentMutexName_IsStableAcrossPathCasing;
    [Test]
    procedure Test_BuildAgentMutexName_IsolatedPerDataRoot;
    [Test]
    procedure Test_BuildAgentMutexName_RejectsEmptyRoot;
    [Test]
    procedure Test_BuildAgentMutexName_NormalizesTrailingDelimiterAndSpaces;
  end;

  [TestFixture]
  TTestPathSecurityResolveFileName = class
  public
    [Test]
    procedure Test_ResolveFileName_RejectsTraversal;
    [Test]
    procedure Test_ResolveFileName_RejectsAlternateDataStream;
    [Test]
    procedure Test_ResolveFileName_RejectsReservedDeviceName;
    [Test]
    procedure Test_ResolveFileName_RejectsEmptyRoot;
    [Test]
    procedure Test_ResolveFileName_AcceptsChineseFileName;
    [Test]
    procedure Test_ReservedDeviceName_EquivalentFormsAreRejected;
    [Test]
    procedure Test_ResolveFileName_RejectsRootDirectoryItself;
    [Test]
    procedure Test_ResolveFileName_RejectsTrailingSpaceOrDot;
    [Test]
    procedure Test_ResolveFileName_RejectsDeviceNameVariants;
    [Test]
    procedure Test_IsSymbolicLink_DetectsDanglingJunction;
    [Test]
    procedure Test_ResolveFileName_RejectsRootUnderJunction;
  end;

implementation

uses
  uPathSecurity,
  Winapi.Windows;

/// <summary>
/// 同步执行一条命令行并取回退出码。测试里只用来跑 mklink /J（目录联结点不需要
/// 管理员权限，符号链接需要，所以用联结点构造重解析点）。
/// </summary>
function RunAndWait(const ACmdLine: string; out AExitCode: DWORD): Boolean;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
begin
  Result := False;
  AExitCode := 1;
  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);
  if not CreateProcess(nil, PChar(ACmdLine), nil, nil, False,
    CREATE_NO_WINDOW, nil, nil, StartupInfo, ProcessInfo) then
    Exit;
  try
    WaitForSingleObject(ProcessInfo.hProcess, 30000);
    Result := GetExitCodeProcess(ProcessInfo.hProcess, AExitCode);
  finally
    CloseHandle(ProcessInfo.hThread);
    CloseHandle(ProcessInfo.hProcess);
  end;
end;

function CreateJunction(const ALinkPath, ATargetPath: string): Boolean;
var
  ExitCode: DWORD;
begin
  Result := RunAndWait(Format('cmd.exe /c mklink /J "%s" "%s"',
    [ALinkPath, ATargetPath]), ExitCode) and (ExitCode = 0);
end;

function NewSecurityTempDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    'PathSecurity_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Result);
end;

procedure TTestStoragePaths.Test_NormalizeDirectoryPath_AppendsDelimiter;
var
  TempDir: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'StoragePaths_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    Assert.AreEqual(
      IncludeTrailingPathDelimiter(TPath.GetFullPath(TempDir)),
      NormalizeDirectoryPath(TempDir),
      'NormalizeDirectoryPath should return a canonical path with trailing delimiter');
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestStoragePaths.Test_MoveFileToDataDirectory_MovesWhenTargetMissing;
var
  TempDir: string;
  SourcePath: string;
  TargetPath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'StoragePaths_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    SourcePath := TPath.Combine(TempDir, 'legacy.db');
    TargetPath := TPath.Combine(TempDir, 'data\legacy.db');
    TFile.WriteAllText(SourcePath, 'hello', TEncoding.UTF8);

    MoveFileToDataDirectory(SourcePath, TargetPath);

    Assert.IsFalse(TFile.Exists(SourcePath), 'source file should be removed after move');
    Assert.IsTrue(TFile.Exists(TargetPath), 'target file should exist after move');
    Assert.AreEqual('hello', TFile.ReadAllText(TargetPath, TEncoding.UTF8), 'file content should be preserved');
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestStoragePaths.Test_EnsureDataDirectory_AlwaysUsesDataSubdir;
var
  TempDir: string;
  DataDir: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'StoragePaths_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    DataDir := EnsureDataDirectory(TempDir);
    Assert.AreEqual(NormalizeDirectoryPath(TPath.Combine(TempDir, 'data')), DataDir, 'base directory should resolve to data subdir');

    DataDir := EnsureDataDirectory(DataDir);
    Assert.AreEqual(NormalizeDirectoryPath(TPath.Combine(TempDir, 'data')), DataDir, 'data directory input should remain stable');
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestStoragePaths.Test_BuildAgentMutexName_IsStableAcrossPathCasing;
var
  RootA: string;
  RootB: string;
  NameA: string;
  NameB: string;
begin
  RootA := TPath.Combine(TPath.GetFullPath(TPath.GetTempPath), 'DeepSyncAgentA');
  RootB := TPath.Combine(TPath.GetFullPath(TPath.GetTempPath), 'deepsyncagenta');
  NameA := BuildAgentMutexName(RootA);
  NameB := BuildAgentMutexName(RootB);

  Assert.AreEqual(NameA, NameB,
    'Mutex name must be stable for the same data root regardless of casing');
  Assert.IsTrue(NameA.StartsWith('DeepSync_Agent_Mutex_'),
    'Mutex name must carry the hashed-instance prefix');
  Assert.AreNotEqual('DeepSync_Agent_SingleInstance_Mutex', NameA,
    'The old process-global mutex name must no longer be used');
end;

procedure TTestStoragePaths.Test_BuildAgentMutexName_IsolatedPerDataRoot;
var
  RootA: string;
  RootB: string;
begin
  RootA := TPath.Combine(TPath.GetFullPath(TPath.GetTempPath), 'DeepSyncAgentA');
  RootB := TPath.Combine(TPath.GetFullPath(TPath.GetTempPath), 'DeepSyncAgentB');
  Assert.AreNotEqual(BuildAgentMutexName(RootA), BuildAgentMutexName(RootB),
    'Different data roots must produce different agent mutex names');
end;

procedure TTestStoragePaths.Test_BuildAgentMutexName_RejectsEmptyRoot;
begin
  Assert.WillRaise(
    procedure
    begin
      BuildAgentMutexName('');
    end, Exception,
    'An empty data root must fail closed instead of producing a global mutex');
end;

procedure TTestStoragePaths.Test_BuildAgentMutexName_NormalizesTrailingDelimiterAndSpaces;
var
  Base: string;
  WithTrailing: string;
  WithSpaces: string;
begin
  Base := TPath.Combine(TPath.GetFullPath(TPath.GetTempPath), 'DeepSyncAgentRoot');
  WithTrailing := IncludeTrailingPathDelimiter(Base);
  WithSpaces := '  ' + Base + '  ';

  // WO-002 R6 返工：同一个数据目录的不同书写方式必须派生同一个 Mutex，
  // 否则同一目录能被拉起两个 Agent，单实例保护形同虚设。
  Assert.AreEqual(BuildAgentMutexName(Base), BuildAgentMutexName(WithTrailing),
    'A trailing path delimiter must not change the agent mutex name');
  Assert.AreEqual(BuildAgentMutexName(Base), BuildAgentMutexName(WithSpaces),
    'Surrounding whitespace must not change the agent mutex name');
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsTraversal;var
  TempDir: string;
  SafePath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'PathSecurity_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, '..\evil.dll', SafePath),
      'Traversal in external name must be rejected');
    Assert.AreEqual('', SafePath, 'Rejected input must not produce an output path');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'sub\evil.dll', SafePath),
      'External names with a directory component must be rejected');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsAlternateDataStream;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'PathSecurity_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'a.txt:ads', SafePath),
      'NTFS alternate data streams must be rejected');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsReservedDeviceName;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'PathSecurity_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'CON.log', SafePath),
      'CON with extension must be rejected');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'NUL', SafePath),
      'NUL must be rejected');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'com1.txt', SafePath),
      'COM1 with extension must be rejected');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsEmptyRoot;
var
  SafePath: string;
begin
  Assert.IsFalse(TPathSecurity.ResolveFileName('', 'a.txt', SafePath),
    'Empty root directory must fail closed');
  Assert.AreEqual('', SafePath, 'Empty root must not produce an output path');
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_AcceptsChineseFileName;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath,
    'PathSecurity_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    Assert.IsTrue(TPathSecurity.ResolveFileName(TempDir, '同步数据.json', SafePath),
      'A plain Chinese file name inside the root should be accepted');
    Assert.AreEqual(TPath.Combine(TPath.GetFullPath(TempDir), '同步数据.json'),
      SafePath, 'Resolved path should be the root joined with the file name');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ReservedDeviceName_EquivalentFormsAreRejected;
begin
  // 点号截断 + 尾随空格/点号归一化：这几种写法在 Win32 眼里都是同一个设备。
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('CON.log'),
    'CON with an extension must be a reserved device name');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('CON'),
    'bare CON must be a reserved device name');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('CON .txt'),
    'CON followed by a space is still the console device for Win32');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('CONIN$'),
    'CONIN$ is a reserved console device');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('CONOUT$'),
    'CONOUT$ is a reserved console device');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('NUL.txt'),
    'NUL with an extension must be rejected');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('com1.txt'),
    'COM1 with an extension must be rejected');
  Assert.IsTrue(TPathSecurity.IsReservedDeviceName('lpt9'),
    'LPT9 must be rejected');

  // 0-based 越界回归：IndexOf('.') 返回 3 时，名字部分应取前 3 个字符。
  // 旧实现取 DotPos-1 = 2，把 "CON.log" 截成 "CO"，设备名判断整体失效。
  Assert.IsFalse(TPathSecurity.IsReservedDeviceName('CO.log'),
    'CO is not a device name; the dot truncation must not cut the name short');
  Assert.IsFalse(TPathSecurity.IsReservedDeviceName('console.txt'),
    'CONSOLE is an ordinary file name');
  Assert.IsFalse(TPathSecurity.IsReservedDeviceName('COM0.txt'),
    'COM0 is not a reserved device name');
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsRootDirectoryItself;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := NewSecurityTempDir;
  try
    SafePath := 'not-empty';
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, '.', SafePath),
      'A bare dot resolves to the root directory itself and must be rejected');
    Assert.AreEqual('', SafePath, 'Rejected input must not produce an output path');

    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, '. ', SafePath),
      'Dot followed by a space must be rejected');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, '  ', SafePath),
      'A whitespace-only name must be rejected');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsTrailingSpaceOrDot;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := NewSecurityTempDir;
  try
    // Win32 会静默去掉尾随空格与点号，"evil.dll " 与 "evil.dll" 命中同一个文件。
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'evil.dll ', SafePath),
      'A trailing space would alias onto another file and must be rejected');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'evil.dll.', SafePath),
      'A trailing dot would alias onto another file and must be rejected');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'evil.dll . ', SafePath),
      'Trailing dot and space combinations must be rejected');

    // 正常的名字不受影响。
    Assert.IsTrue(TPathSecurity.ResolveFileName(TempDir, 'evil.dll', SafePath),
      'A plain file name must still be accepted');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsDeviceNameVariants;
var
  TempDir: string;
  SafePath: string;
begin
  TempDir := NewSecurityTempDir;
  try
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'CON.log', SafePath),
      'CON.log must be rejected end to end');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'CON .txt', SafePath),
      'CON followed by a space must be rejected end to end');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'CONIN$', SafePath),
      'CONIN$ must be rejected end to end');
    Assert.IsFalse(TPathSecurity.ResolveFileName(TempDir, 'CONOUT$.txt', SafePath),
      'CONOUT$.txt must be rejected end to end');
    Assert.AreEqual('', SafePath, 'Rejected inputs must not produce an output path');
  finally
    TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_IsSymbolicLink_DetectsDanglingJunction;
var
  TempDir: string;
  TargetDir: string;
  LinkPath: string;
begin
  TempDir := NewSecurityTempDir;
  TargetDir := TPath.Combine(TempDir, 'target');
  LinkPath := TPath.Combine(TempDir, 'dangling');
  TDirectory.CreateDirectory(TargetDir);
  try
    Assert.IsTrue(CreateJunction(LinkPath, TargetDir),
      'the environment must be able to create a directory junction (mklink /J)');
    Assert.IsTrue(TPathSecurity.IsSymbolicLink(LinkPath),
      'a live junction is a reparse point and must be detected');

    // 删掉目标：链接变成悬空重解析点。此时 TFile.Exists 与 TDirectory.Exists
    // 都返回 False —— 旧实现"先 Exists 再查属性"正是在这里漏判。
    TDirectory.Delete(TargetDir, True);
    Assert.IsFalse(TDirectory.Exists(LinkPath),
      'a dangling junction must not report as an existing directory');
    Assert.IsFalse(TFile.Exists(LinkPath),
      'a dangling junction must not report as an existing file');
    Assert.IsTrue(TPathSecurity.IsSymbolicLink(LinkPath),
      'a dangling junction is still a reparse point and must be detected');
  finally
    RemoveDirectoryW(PChar(LinkPath));
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsRootUnderJunction;
var
  TempDir: string;
  TargetDir: string;
  JunctionPath: string;
  RootUnderJunction: string;
  SafePath: string;
begin
  TempDir := NewSecurityTempDir;
  TargetDir := TPath.Combine(TempDir, 'target');
  JunctionPath := TPath.Combine(TempDir, 'junction');
  RootUnderJunction := TPath.Combine(JunctionPath, 'sub');
  TDirectory.CreateDirectory(TargetDir);
  TDirectory.CreateDirectory(TPath.Combine(TargetDir, 'sub'));
  try
    Assert.IsTrue(CreateJunction(JunctionPath, TargetDir),
      'the environment must be able to create a directory junction (mklink /J)');

    Assert.IsFalse(TPathSecurity.ResolveFileName(JunctionPath, 'a.txt', SafePath),
      'a root that is itself a reparse point must be rejected');
    // 根目录自身不是链接，但它的祖先（junction）是：向上的祖先检查必须拦住。
    Assert.IsFalse(TPathSecurity.ResolveFileName(RootUnderJunction, 'a.txt', SafePath),
      'a root whose ancestor is a reparse point must be rejected');
    Assert.AreEqual('', SafePath, 'Rejected roots must not produce an output path');
  finally
    RemoveDirectoryW(PChar(JunctionPath));
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestStoragePaths);
  TDUnitX.RegisterTestFixture(TTestPathSecurityResolveFileName);

end.
