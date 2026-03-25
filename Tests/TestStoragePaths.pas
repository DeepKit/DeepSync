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
    procedure Test_ReadOrCreateRootPath_CreatesCanonicalRootTxt;

    [Test]
    procedure Test_ReadOrCreateRootPath_NormalizesExistingValue;

    [Test]
    procedure Test_EnsureDataDirectory_AlwaysUsesDataSubdir;
  end;

implementation

procedure TTestStoragePaths.Test_ReadOrCreateRootPath_CreatesCanonicalRootTxt;
var
  TempDir: string;
  RootTxtPath: string;
  RootPath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'StoragePaths_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    RootTxtPath := GetRootTxtPath(TempDir);
    RootPath := ReadOrCreateRootPath(TempDir);

    Assert.IsTrue(TFile.Exists(RootTxtPath), 'root.txt should be created');
    Assert.AreEqual(NormalizeDirectoryPath(TempDir), RootPath, 'missing root.txt should default to the EXE directory');
    Assert.AreEqual(RootPath, TFile.ReadAllText(RootTxtPath, TEncoding.UTF8), 'root.txt should store canonical absolute path');
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestStoragePaths.Test_ReadOrCreateRootPath_NormalizesExistingValue;
var
  TempDir: string;
  ChildDir: string;
  RootTxtPath: string;
  RootPath: string;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'StoragePaths_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  ChildDir := TPath.Combine(TempDir, 'nested');
  TDirectory.CreateDirectory(ChildDir);
  try
    RootTxtPath := GetRootTxtPath(TempDir);
    TFile.WriteAllText(RootTxtPath, '.\nested', TEncoding.UTF8);

    RootPath := ReadOrCreateRootPath(TempDir);

    Assert.AreEqual(NormalizeDirectoryPath(ChildDir), RootPath, 'relative root.txt should be normalized against base directory');
    Assert.AreEqual(RootPath, TFile.ReadAllText(RootTxtPath, TEncoding.UTF8), 'root.txt should be rewritten to canonical absolute path');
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
