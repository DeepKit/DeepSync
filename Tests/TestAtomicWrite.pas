unit TestAtomicWrite;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils, System.Classes,
  uAtomicWrite;

type
  [TestFixture]
  TTestAtomicWrite = class
  private
    FTestDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_WriteAllText_CreatesFile;
    
    [Test]
    procedure Test_WriteAllText_OverwritesExisting;
    
    [Test]
    procedure Test_WriteAllText_NoTmpFileLeft;
    
    [Test]
    procedure Test_WriteAllBytes_CreatesFile;
    
    [Test]
    procedure Test_SaveStringList_CreatesFile;
    
    [Test]
    procedure Test_CleanupTempFiles_RemovesTmpFiles;
    
    [Test]
    procedure Test_CleanupTempFiles_KeepsNormalFiles;
    
    [Test]
    procedure Test_WriteAllText_HandlesUnicode;
    
    [Test]
    procedure Test_WriteAllText_LargeFile;
  end;

implementation

procedure TTestAtomicWrite.Setup;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'AtomicWriteTest_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FTestDir);
end;

procedure TTestAtomicWrite.TearDown;
begin
  if TDirectory.Exists(FTestDir) then
    TDirectory.Delete(FTestDir, True);
end;

procedure TTestAtomicWrite.Test_WriteAllText_CreatesFile;
var
  FilePath, Content: string;
begin
  FilePath := TPath.Combine(FTestDir, 'test.txt');
  Content := 'Hello, World!';
  
  Assert.IsTrue(TAtomicWrite.WriteAllText(FilePath, Content));
  Assert.IsTrue(TFile.Exists(FilePath));
  Assert.AreEqual(Content, TFile.ReadAllText(FilePath));
end;

procedure TTestAtomicWrite.Test_WriteAllText_OverwritesExisting;
var
  FilePath, Content1, Content2: string;
begin
  FilePath := TPath.Combine(FTestDir, 'overwrite.txt');
  Content1 := 'Original content';
  Content2 := 'New content';
  
  TAtomicWrite.WriteAllText(FilePath, Content1);
  TAtomicWrite.WriteAllText(FilePath, Content2);
  
  Assert.AreEqual(Content2, TFile.ReadAllText(FilePath));
end;

procedure TTestAtomicWrite.Test_WriteAllText_NoTmpFileLeft;
var
  FilePath: string;
  Files: TArray<string>;
  FileCount: Integer;
begin
  FilePath := TPath.Combine(FTestDir, 'notmp.txt');
  
  TAtomicWrite.WriteAllText(FilePath, 'test');
  
  Files := TDirectory.GetFiles(FTestDir, '*.tmp');
  FileCount := Length(Files);
  Assert.AreEqual(0, FileCount, 'No .tmp files should remain');
end;

procedure TTestAtomicWrite.Test_WriteAllBytes_CreatesFile;
var
  FilePath: string;
  Data, ReadData: TBytes;
  I: Integer;
begin
  FilePath := TPath.Combine(FTestDir, 'binary.dat');
  SetLength(Data, 256);
  for I := 0 to 255 do
    Data[I] := Byte(I);
  
  Assert.IsTrue(TAtomicWrite.WriteAllBytes(FilePath, Data));
  Assert.IsTrue(TFile.Exists(FilePath));
  
  ReadData := TFile.ReadAllBytes(FilePath);
  Assert.AreEqual(Length(Data), Length(ReadData));
  for I := 0 to 255 do
    Assert.AreEqual(Integer(Data[I]), Integer(ReadData[I]));
end;

procedure TTestAtomicWrite.Test_SaveStringList_CreatesFile;
var
  FilePath: string;
  Lines: TStringList;
begin
  FilePath := TPath.Combine(FTestDir, 'lines.txt');
  Lines := TStringList.Create;
  try
    Lines.Add('Line 1');
    Lines.Add('Line 2');
    Lines.Add('Line 3');
    
    Assert.IsTrue(TAtomicWrite.SaveStringList(FilePath, Lines));
    Assert.IsTrue(TFile.Exists(FilePath));
    
    Lines.Clear;
    Lines.LoadFromFile(FilePath);
    Assert.AreEqual(3, Lines.Count);
    Assert.AreEqual('Line 1', Lines[0]);
  finally
    Lines.Free;
  end;
end;

procedure TTestAtomicWrite.Test_CleanupTempFiles_RemovesTmpFiles;
var
  TmpFile1, TmpFile2, NormalFile: string;
begin
  TmpFile1 := TPath.Combine(FTestDir, 'file1.tmp');
  TmpFile2 := TPath.Combine(FTestDir, 'file2.tmp');
  NormalFile := TPath.Combine(FTestDir, 'normal.txt');
  
  TFile.WriteAllText(TmpFile1, 'tmp1');
  TFile.WriteAllText(TmpFile2, 'tmp2');
  TFile.WriteAllText(NormalFile, 'normal');
  
  TAtomicWrite.CleanupTempFiles(FTestDir);
  
  Assert.IsFalse(TFile.Exists(TmpFile1));
  Assert.IsFalse(TFile.Exists(TmpFile2));
  Assert.IsTrue(TFile.Exists(NormalFile));
end;

procedure TTestAtomicWrite.Test_CleanupTempFiles_KeepsNormalFiles;
var
  NormalFiles: TArray<string>;
  FileCount: Integer;
begin
  TFile.WriteAllText(TPath.Combine(FTestDir, 'keep1.txt'), 'keep');
  TFile.WriteAllText(TPath.Combine(FTestDir, 'keep2.dat'), 'keep');
  TFile.WriteAllText(TPath.Combine(FTestDir, 'remove.tmp'), 'remove');
  
  TAtomicWrite.CleanupTempFiles(FTestDir);
  
  NormalFiles := TDirectory.GetFiles(FTestDir);
  FileCount := Length(NormalFiles);
  Assert.AreEqual(2, FileCount);
end;

procedure TTestAtomicWrite.Test_WriteAllText_HandlesUnicode;
var
  FilePath, Content, ReadContent: string;
begin
  FilePath := TPath.Combine(FTestDir, 'unicode.txt');
  Content := '中文测试 日本語 한국어';
  
  Assert.IsTrue(TAtomicWrite.WriteAllText(FilePath, Content));
  ReadContent := TFile.ReadAllText(FilePath, TEncoding.UTF8);
  Assert.AreEqual(Content, ReadContent);
end;

procedure TTestAtomicWrite.Test_WriteAllText_LargeFile;
var
  FilePath, Content: string;
  I: Integer;
begin
  FilePath := TPath.Combine(FTestDir, 'large.txt');
  Content := '';
  for I := 1 to 10000 do
    Content := Content + 'Line ' + IntToStr(I) + sLineBreak;
  
  Assert.IsTrue(TAtomicWrite.WriteAllText(FilePath, Content));
  Assert.IsTrue(TFile.Exists(FilePath));
  Assert.IsTrue(TFile.GetSize(FilePath) > 100000);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestAtomicWrite);

end.
