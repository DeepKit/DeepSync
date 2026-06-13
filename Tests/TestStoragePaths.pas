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
  end;

implementation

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

initialization
  TDUnitX.RegisterTestFixture(TTestStoragePaths);

end.
