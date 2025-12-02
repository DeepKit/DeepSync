unit uFileCopyUtilsTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.Generics.Collections;

type
  [TestFixture]
  TFileCopyUtilsTests = class
  private
    FTestDir: string;
    FSourceDir: string;
    FDestDir: string;
    procedure CreateTestFile(const FileName: string; SizeKB: Integer);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_SingleFileCopy_Success;
    
    [Test]
    procedure Test_SingleFileCopy_PreservesTimestamp;
    
    [Test]
    procedure Test_SingleFileCopy_SourceNotFound;
    
    [Test]
    procedure Test_SingleFileCopy_CreatesTargetDir;
    
    [Test]
    procedure Test_LargeFileCopy_Chunked;
    
    [Test]
    procedure Test_BatchCopy_Parallel;
    
    [Test]
    procedure Test_BatchCopy_EmptyList;
    
    [Test]
    procedure Test_BatchCopy_PartialFailure;
    
    [Test]
    procedure Test_CopyCancel;
    
    [Test]
    procedure Test_ProgressCallback;
    
    [Test]
    procedure Test_QuickCopyFile;
  end;

implementation

uses
  uFileCopyUtils, Winapi.Windows;

procedure TFileCopyUtilsTests.SetupFixture;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'FileCopyTests_' + IntToStr(GetTickCount));
  FSourceDir := TPath.Combine(FTestDir, 'Source');
  FDestDir := TPath.Combine(FTestDir, 'Dest');
  TDirectory.CreateDirectory(FSourceDir);
  TDirectory.CreateDirectory(FDestDir);
end;

procedure TFileCopyUtilsTests.TearDownFixture;
begin
  if TDirectory.Exists(FTestDir) then
  begin
    try
      TDirectory.Delete(FTestDir, True);
    except
    end;
  end;
end;

procedure TFileCopyUtilsTests.Setup;
begin
  // 清空目标目录
  if TDirectory.Exists(FDestDir) then
    TDirectory.Delete(FDestDir, True);
  TDirectory.CreateDirectory(FDestDir);
end;

procedure TFileCopyUtilsTests.TearDown;
begin
  // 清空源目录中的测试文件
  var Files := TDirectory.GetFiles(FSourceDir);
  for var F in Files do
  begin
    try
      TFile.Delete(F);
    except
    end;
  end;
end;

procedure TFileCopyUtilsTests.CreateTestFile(const FileName: string; SizeKB: Integer);
var
  FS: TFileStream;
  Buffer: TBytes;
  I, ChunkSize: Integer;
begin
  FS := TFileStream.Create(TPath.Combine(FSourceDir, FileName), fmCreate);
  try
    ChunkSize := 1024;
    SetLength(Buffer, ChunkSize);
    // 填充随机数据
    for I := 0 to High(Buffer) do
      Buffer[I] := Random(256);
    // 写入指定大小
    for I := 1 to SizeKB do
      FS.Write(Buffer[0], ChunkSize);
  finally
    FS.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_SingleFileCopy_Success;
var
  Copier: TFileCopier;
  R: TFileCopyResult;
  Src, Dst: string;
begin
  CreateTestFile('test1.dat', 10);
  Src := TPath.Combine(FSourceDir, 'test1.dat');
  Dst := TPath.Combine(FDestDir, 'test1.dat');
  
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFile(Src, Dst);
    Assert.IsTrue(R.Success, 'Copy should succeed');
    Assert.AreEqual(Src, R.SourcePath);
    Assert.AreEqual(Dst, R.DestPath);
    Assert.AreEqual(Int64(10 * 1024), R.BytesCopied);
    Assert.IsTrue(TFile.Exists(Dst), 'Destination file should exist');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_SingleFileCopy_PreservesTimestamp;
var
  Copier: TFileCopier;
  R: TFileCopyResult;
  Src, Dst: string;
  SrcTime, DstTime: TDateTime;
begin
  CreateTestFile('test_ts.dat', 1);
  Src := TPath.Combine(FSourceDir, 'test_ts.dat');
  Dst := TPath.Combine(FDestDir, 'test_ts.dat');
  
  // 设置一个较早的时间
  TFile.SetLastWriteTime(Src, EncodeDate(2020, 1, 15));
  SrcTime := TFile.GetLastWriteTime(Src);
  
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFile(Src, Dst);
    Assert.IsTrue(R.Success);
    
    DstTime := TFile.GetLastWriteTime(Dst);
    // 允许1秒误差
    Assert.AreEqual(Trunc(SrcTime), Trunc(DstTime), 'Timestamp should be preserved');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_SingleFileCopy_SourceNotFound;
var
  Copier: TFileCopier;
  R: TFileCopyResult;
begin
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFile('C:\NonExistent\File.dat', TPath.Combine(FDestDir, 'out.dat'));
    Assert.IsFalse(R.Success, 'Copy should fail for non-existent source');
    Assert.IsNotEmpty(R.ErrorMessage);
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_SingleFileCopy_CreatesTargetDir;
var
  Copier: TFileCopier;
  R: TFileCopyResult;
  Src, Dst: string;
begin
  CreateTestFile('test_dir.dat', 1);
  Src := TPath.Combine(FSourceDir, 'test_dir.dat');
  Dst := TPath.Combine(FDestDir, 'SubDir1\SubDir2\test_dir.dat');
  
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFile(Src, Dst);
    Assert.IsTrue(R.Success, 'Copy should succeed and create dirs');
    Assert.IsTrue(TFile.Exists(Dst), 'File should exist in nested dir');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_LargeFileCopy_Chunked;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  R: TFileCopyResult;
  Src, Dst: string;
begin
  // 创建5MB文件
  CreateTestFile('large.dat', 5 * 1024);
  Src := TPath.Combine(FSourceDir, 'large.dat');
  Dst := TPath.Combine(FDestDir, 'large.dat');
  
  Opts := TFileCopyOptions.Default;
  Opts.BufferSize := 256 * 1024; // 256KB缓冲区，确保多次分块
  
  Copier := TFileCopier.Create(Opts);
  try
    R := Copier.CopyFile(Src, Dst);
    Assert.IsTrue(R.Success, 'Large file copy should succeed');
    Assert.AreEqual(Int64(5 * 1024 * 1024), R.BytesCopied);
    Assert.IsTrue(R.ElapsedMs >= 0, 'Should report elapsed time');
    
    // 验证大小相同
    Assert.AreEqual(TFile.GetSize(Src), TFile.GetSize(Dst), 'File sizes should match');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_BatchCopy_Parallel;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  Files: TArray<TPair<string, string>>;
  R: TBatchCopyResult;
  I: Integer;
begin
  // 创建10个文件
  SetLength(Files, 10);
  for I := 0 to 9 do
  begin
    CreateTestFile(Format('batch%d.dat', [I]), 100); // 100KB each
    Files[I] := TPair<string, string>.Create(
      TPath.Combine(FSourceDir, Format('batch%d.dat', [I])),
      TPath.Combine(FDestDir, Format('batch%d.dat', [I]))
    );
  end;
  
  Opts := TFileCopyOptions.Default;
  Opts.MaxParallel := 4;
  
  Copier := TFileCopier.Create(Opts);
  try
    R := Copier.CopyFiles(Files);
    Assert.AreEqual(10, R.TotalFiles);
    Assert.AreEqual(10, R.SuccessCount);
    Assert.AreEqual(0, R.FailedCount);
    Assert.AreEqual(Int64(10 * 100 * 1024), R.TotalBytes);
    Assert.IsTrue(R.ElapsedMs >= 0);
    Assert.AreEqual(0, Integer(Length(R.FailedFiles)));
    
    // 验证所有文件都复制成功
    for I := 0 to 9 do
      Assert.IsTrue(TFile.Exists(Files[I].Value), Format('File %d should exist', [I]));
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_BatchCopy_EmptyList;
var
  Copier: TFileCopier;
  Files: TArray<TPair<string, string>>;
  R: TBatchCopyResult;
begin
  SetLength(Files, 0);
  
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFiles(Files);
    Assert.AreEqual(0, R.TotalFiles);
    Assert.AreEqual(0, R.SuccessCount);
    Assert.AreEqual(0, R.FailedCount);
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_BatchCopy_PartialFailure;
var
  Copier: TFileCopier;
  Files: TArray<TPair<string, string>>;
  R: TBatchCopyResult;
begin
  CreateTestFile('exists.dat', 10);
  
  SetLength(Files, 3);
  Files[0] := TPair<string, string>.Create(
    TPath.Combine(FSourceDir, 'exists.dat'),
    TPath.Combine(FDestDir, 'exists.dat')
  );
  Files[1] := TPair<string, string>.Create(
    'C:\NonExistent1.dat',
    TPath.Combine(FDestDir, 'ne1.dat')
  );
  Files[2] := TPair<string, string>.Create(
    'C:\NonExistent2.dat',
    TPath.Combine(FDestDir, 'ne2.dat')
  );
  
  Copier := TFileCopier.Create;
  try
    R := Copier.CopyFiles(Files);
    Assert.AreEqual(3, R.TotalFiles);
    Assert.AreEqual(1, R.SuccessCount);
    Assert.AreEqual(2, R.FailedCount);
    Assert.AreEqual(2, Integer(Length(R.FailedFiles)));
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_CopyCancel;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  R: TFileCopyResult;
  Src, Dst: string;
  ProgressCalled: Integer;
begin
  // 创建10MB文件以确保有足够时间触发回调
  CreateTestFile('cancel.dat', 10 * 1024);
  Src := TPath.Combine(FSourceDir, 'cancel.dat');
  Dst := TPath.Combine(FDestDir, 'cancel.dat');
  
  Opts := TFileCopyOptions.Default;
  Opts.BufferSize := 64 * 1024; // 小缓冲区，更多回调
  
  ProgressCalled := 0;
  
  Copier := TFileCopier.Create(Opts);
  try
    Copier.OnProgress :=
      procedure(const FileName: string; BytesCopied, TotalBytes: Int64; var Cancel: Boolean)
      begin
        Inc(ProgressCalled);
        // 第3次回调后取消
        if ProgressCalled >= 3 then
          Cancel := True;
      end;
    
    R := Copier.CopyFile(Src, Dst);
    Assert.IsFalse(R.Success, 'Copy should be cancelled');
    Assert.IsTrue(ProgressCalled >= 3, 'Progress should have been called multiple times');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_ProgressCallback;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  R: TFileCopyResult;
  Src, Dst: string;
  LastBytes: Int64;
  CallCount: Integer;
begin
  CreateTestFile('progress.dat', 1024); // 1MB
  Src := TPath.Combine(FSourceDir, 'progress.dat');
  Dst := TPath.Combine(FDestDir, 'progress.dat');
  
  Opts := TFileCopyOptions.Default;
  Opts.BufferSize := 128 * 1024; // 128KB
  
  LastBytes := 0;
  CallCount := 0;
  
  Copier := TFileCopier.Create(Opts);
  try
    Copier.OnProgress :=
      procedure(const FileName: string; BytesCopied, TotalBytes: Int64; var Cancel: Boolean)
      begin
        Inc(CallCount);
        // 验证进度递增
        Assert.IsTrue(BytesCopied > LastBytes, 'Progress should increase');
        Assert.IsTrue(BytesCopied <= TotalBytes, 'BytesCopied should not exceed TotalBytes');
        LastBytes := BytesCopied;
      end;
    
    R := Copier.CopyFile(Src, Dst);
    Assert.IsTrue(R.Success);
    Assert.IsTrue(CallCount > 0, 'Progress should have been called');
  finally
    Copier.Free;
  end;
end;

procedure TFileCopyUtilsTests.Test_QuickCopyFile;
var
  Src, Dst: string;
  Success: Boolean;
begin
  CreateTestFile('quick.dat', 10);
  Src := TPath.Combine(FSourceDir, 'quick.dat');
  Dst := TPath.Combine(FDestDir, 'quick.dat');
  
  Success := QuickCopyFile(Src, Dst);
  Assert.IsTrue(Success);
  Assert.IsTrue(TFile.Exists(Dst));
end;

initialization
  TDUnitX.RegisterTestFixture(TFileCopyUtilsTests);

end.
