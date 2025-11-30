unit uFileScannerTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  uFileScanner;

type
  [TestFixture]
  TFileScannerTests = class
  private
    FTestDir: string;
    procedure CreateTestDirectory;
    procedure CleanTestDirectory;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_ScanEmptyDirectory;
    [Test]
    procedure Test_ScanSimpleDirectory;
    [Test]
    procedure Test_ScanRecursiveDirectory;
    [Test]
    procedure Test_ScanWithIgnorePatterns;
    [Test]
    procedure Test_BatchProcessing;
    [Test]
    procedure Test_IteratorMode;
  end;

implementation

procedure TFileScannerTests.CreateTestDirectory;
var
  SubDir1, SubDir2: string;
begin
  // 创建测试目录结构
  // TestDir\
  //   ├─ file1.txt
  //   ├─ file2.doc
  //   ├─ SubDir1\
  //   │   ├─ file3.txt
  //   │   └─ file4.tmp
  //   └─ SubDir2\
  //       └─ file5.log
  
  TDirectory.CreateDirectory(FTestDir);
  
  TFile.WriteAllText(TPath.Combine(FTestDir, 'file1.txt'), 'Test content 1');
  TFile.WriteAllText(TPath.Combine(FTestDir, 'file2.doc'), 'Test content 2');
  
  SubDir1 := TPath.Combine(FTestDir, 'SubDir1');
  TDirectory.CreateDirectory(SubDir1);
  TFile.WriteAllText(TPath.Combine(SubDir1, 'file3.txt'), 'Test content 3');
  TFile.WriteAllText(TPath.Combine(SubDir1, 'file4.tmp'), 'Test content 4');
  
  SubDir2 := TPath.Combine(FTestDir, 'SubDir2');
  TDirectory.CreateDirectory(SubDir2);
  TFile.WriteAllText(TPath.Combine(SubDir2, 'file5.log'), 'Test content 5');
end;

procedure TFileScannerTests.CleanTestDirectory;
begin
  if TDirectory.Exists(FTestDir) then
    TDirectory.Delete(FTestDir, True);
end;

procedure TFileScannerTests.Setup;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'ScannerTest_' + FormatDateTime('yyyymmddhhnnss', Now));
  CreateTestDirectory;
end;

procedure TFileScannerTests.TearDown;
begin
  CleanTestDirectory;
end;

procedure TFileScannerTests.Test_ScanEmptyDirectory;
var
  Scanner: TFileScanner;
  Files: TList<string>;
  EmptyDir: string;
begin
  EmptyDir := TPath.Combine(FTestDir, 'Empty');
  TDirectory.CreateDirectory(EmptyDir);
  
  Scanner := TFileScanner.Create(EmptyDir, True);
  try
    Files := TList<string>.Create;
    try
      Scanner.Scan(
        procedure(const AFile: string; var Continue: Boolean)
        begin
          Files.Add(AFile);
        end);
      
      Assert.AreEqual(0, Files.Count, 'Empty directory should have no files');
    finally
      Files.Free;
    end;
  finally
    Scanner.Free;
  end;
end;

procedure TFileScannerTests.Test_ScanSimpleDirectory;
var
  Scanner: TFileScanner;
  Files: TList<string>;
begin
  Scanner := TFileScanner.Create(FTestDir, False); // 不递归
  try
    Files := TList<string>.Create;
    try
      Scanner.Scan(
        procedure(const AFile: string; var Continue: Boolean)
        begin
          Files.Add(AFile);
        end);
      
      Assert.AreEqual(2, Files.Count, 'Should find 2 files in root directory');
      Assert.IsTrue(Files.Contains(TPath.Combine(FTestDir, 'file1.txt')), 'Should find file1.txt');
      Assert.IsTrue(Files.Contains(TPath.Combine(FTestDir, 'file2.doc')), 'Should find file2.doc');
    finally
      Files.Free;
    end;
  finally
    Scanner.Free;
  end;
end;

procedure TFileScannerTests.Test_ScanRecursiveDirectory;
var
  Scanner: TFileScanner;
  Files: TList<string>;
begin
  Scanner := TFileScanner.Create(FTestDir, True); // 递归
  try
    Files := TList<string>.Create;
    try
      Scanner.Scan(
        procedure(const AFile: string; var Continue: Boolean)
        begin
          Files.Add(AFile);
        end);
      
      Assert.AreEqual(5, Files.Count, 'Should find all 5 files recursively');
    finally
      Files.Free;
    end;
  finally
    Scanner.Free;
  end;
end;

procedure TFileScannerTests.Test_ScanWithIgnorePatterns;
var
  Scanner: TFileScanner;
  Files: TList<string>;
  IgnorePatterns: TArray<string>;
begin
  Scanner := TFileScanner.Create(FTestDir, True);
  try
    SetLength(IgnorePatterns, 2);
    IgnorePatterns[0] := '*.tmp';
    IgnorePatterns[1] := '*.log';
    Scanner.IgnorePatterns := IgnorePatterns;
    
    Files := TList<string>.Create;
    try
      Scanner.Scan(
        procedure(const AFile: string; var Continue: Boolean)
        begin
          Files.Add(AFile);
        end);
      
      Assert.AreEqual(3, Files.Count, 'Should find 3 files (excluding .tmp and .log)');
      
      // 验证被排除的文件
      for var F in Files do
      begin
        Assert.IsFalse(F.EndsWith('.tmp'), 'Should not include .tmp files');
        Assert.IsFalse(F.EndsWith('.log'), 'Should not include .log files');
      end;
    finally
      Files.Free;
    end;
  finally
    Scanner.Free;
  end;
end;

procedure TFileScannerTests.Test_BatchProcessing;
var
  Scanner: TFileScanner;
  BatchCount: Integer;
  TotalFiles: Integer;
begin
  Scanner := TFileScanner.Create(FTestDir, True);
  try
    Scanner.BatchSize := 2; // 每批2个文件
    
    BatchCount := 0;
    TotalFiles := 0;
    
    Scanner.Scan(
        procedure(const AFile: string; var Continue: Boolean)
        begin
          Inc(TotalFiles);
        end);
    
    Assert.AreEqual(5, TotalFiles, 'Should process all 5 files in batches');
  finally
    Scanner.Free;
  end;
end;

procedure TFileScannerTests.Test_IteratorMode;
var
  Scanner: TFileScanner;
  FileList: TStringList;
  FilePath: string;
begin
  Scanner := TFileScanner.Create(FTestDir, True);
  try
    Scanner.BatchSize := 2;
    FileList := TStringList.Create;
    try
      while Scanner.GetNextBatch(FileList) do
      begin
        Assert.IsTrue(FileList.Count > 0, 'Batch should contain files');
        Assert.IsTrue(FileList.Count <= 2, 'Batch size should not exceed 2');
        
        for FilePath in FileList do
        begin
          Assert.IsTrue(TFile.Exists(FilePath), 'File should exist: ' + FilePath);
        end;
      end;
    finally
      FileList.Free;
    end;
  finally
    Scanner.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFileScannerTests);

end.
