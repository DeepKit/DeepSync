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
  end;

implementation

uses
  uPathSecurity;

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

procedure TTestPathSecurityResolveFileName.Test_ResolveFileName_RejectsTraversal;
var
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

initialization
  TDUnitX.RegisterTestFixture(TTestStoragePaths);
  TDUnitX.RegisterTestFixture(TTestPathSecurityResolveFileName);

end.
