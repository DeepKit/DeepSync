unit uFileHasherTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  uFileHasher;

type
  [TestFixture]
  TFileHasherTests = class
  private
    FTestFile1: string;
    FTestFile2: string;
    FTestFile3: string;
    procedure CreateTestFile(const AFileName: string; const AContent: string; ASize: Int64 = 0);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_ComputeSHA256_FullHash;
    [Test]
    procedure Test_ComputeSHA256_SampleHash;
    [Test]
    procedure Test_ComputeSHA256_QuickHash;
    [Test]
    procedure Test_CompareFiles_Identical;
    [Test]
    procedure Test_CompareFiles_Different;
    [Test]
    procedure Test_CompareFiles_DifferentSize;
    [Test]
    procedure Test_VerifyFile;
    [Test]
    procedure Test_LargeFile_SampleHash;
  end;

implementation

procedure TFileHasherTests.CreateTestFile(const AFileName: string; const AContent: string; ASize: Int64 = 0);
var
  Stream: TFileStream;
  Content: TBytes;
  I: Integer;
begin
  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    if ASize > 0 then
    begin
      // 创建指定大小的文件
      SetLength(Content, 1024);
      for I := 0 to High(Content) do
        Content[I] := Byte(I mod 256);
      
      while Stream.Size < ASize do
      begin
        if Stream.Size + Length(Content) > ASize then
          Stream.WriteBuffer(Content[0], ASize - Stream.Size)
        else
          Stream.WriteBuffer(Content[0], Length(Content));
      end;
    end
    else
    begin
      // 写入文本内容
      Content := TEncoding.UTF8.GetBytes(AContent);
      Stream.WriteBuffer(Content[0], Length(Content));
    end;
  finally
    Stream.Free;
  end;
end;

procedure TFileHasherTests.Setup;
begin
  // 创建临时测试文件
  FTestFile1 := TPath.Combine(TPath.GetTempPath, 'test_hash_1.txt');
  FTestFile2 := TPath.Combine(TPath.GetTempPath, 'test_hash_2.txt');
  FTestFile3 := TPath.Combine(TPath.GetTempPath, 'test_hash_3.txt');
  
  CreateTestFile(FTestFile1, 'Test content for hashing');
  CreateTestFile(FTestFile2, 'Test content for hashing'); // 相同内容
  CreateTestFile(FTestFile3, 'Different content here'); // 不同内容
end;

procedure TFileHasherTests.TearDown;
begin
  // 删除临时文件
  if TFile.Exists(FTestFile1) then TFile.Delete(FTestFile1);
  if TFile.Exists(FTestFile2) then TFile.Delete(FTestFile2);
  if TFile.Exists(FTestFile3) then TFile.Delete(FTestFile3);
end;

procedure TFileHasherTests.Test_ComputeSHA256_FullHash;
var
  Hash1, Hash2: string;
begin
  Hash1 := TFileHasher.ComputeSHA256(FTestFile1, hoFullHash);
  Assert.AreEqual(64, Length(Hash1), 'SHA-256 hash should be 64 characters (hex)');
  
  Hash2 := TFileHasher.ComputeSHA256(FTestFile2, hoFullHash);
  Assert.AreEqual(Hash1, Hash2, 'Identical files should have identical full hashes');
  
  Hash2 := TFileHasher.ComputeSHA256(FTestFile3, hoFullHash);
  Assert.AreNotEqual(Hash1, Hash2, 'Different files should have different hashes');
end;

procedure TFileHasherTests.Test_ComputeSHA256_SampleHash;
var
  Hash1, Hash2: string;
begin
  Hash1 := TFileHasher.ComputeSHA256(FTestFile1, hoSampleHash);
  Assert.AreEqual(64, Length(Hash1), 'Sample hash should also be 64 characters');
  
  Hash2 := TFileHasher.ComputeSHA256(FTestFile2, hoSampleHash);
  Assert.AreEqual(Hash1, Hash2, 'Identical files should have identical sample hashes');
end;

procedure TFileHasherTests.Test_ComputeSHA256_QuickHash;
var
  Hash1, Hash2: string;
begin
  Hash1 := TFileHasher.ComputeSHA256(FTestFile1, hoQuickHash);
  Assert.AreEqual(64, Length(Hash1), 'Quick hash should also be 64 characters');
  
  Hash2 := TFileHasher.ComputeSHA256(FTestFile2, hoQuickHash);
  Assert.AreEqual(Hash1, Hash2, 'Identical files should have identical quick hashes');
end;

procedure TFileHasherTests.Test_CompareFiles_Identical;
var
  Result: Boolean;
begin
  Result := TFileHasher.CompareFiles(FTestFile1, FTestFile2, hoFullHash);
  Assert.IsTrue(Result, 'Identical files should compare as equal (FullHash)');
  
  Result := TFileHasher.CompareFiles(FTestFile1, FTestFile2, hoSampleHash);
  Assert.IsTrue(Result, 'Identical files should compare as equal (SampleHash)');
  
  Result := TFileHasher.CompareFiles(FTestFile1, FTestFile2, hoQuickHash);
  Assert.IsTrue(Result, 'Identical files should compare as equal (QuickHash)');
end;

procedure TFileHasherTests.Test_CompareFiles_Different;
var
  Result: Boolean;
begin
  Result := TFileHasher.CompareFiles(FTestFile1, FTestFile3, hoFullHash);
  Assert.IsFalse(Result, 'Different files should compare as not equal');
end;

procedure TFileHasherTests.Test_CompareFiles_DifferentSize;
var
  TempFile: string;
  Result: Boolean;
begin
  TempFile := TPath.Combine(TPath.GetTempPath, 'test_hash_temp.txt');
  try
    CreateTestFile(TempFile, 'Short');
    
    Result := TFileHasher.CompareFiles(FTestFile1, TempFile, hoFullHash);
    Assert.IsFalse(Result, 'Files with different sizes should compare as not equal');
  finally
    if TFile.Exists(TempFile) then
      TFile.Delete(TempFile);
  end;
end;

procedure TFileHasherTests.Test_VerifyFile;
var
  Hash: string;
  Result: Boolean;
begin
  Hash := TFileHasher.ComputeSHA256(FTestFile1, hoFullHash);
  
  Result := TFileHasher.VerifyFile(FTestFile1, Hash, hoFullHash);
  Assert.IsTrue(Result, 'File should verify against its own hash');
  
  Result := TFileHasher.VerifyFile(FTestFile3, Hash, hoFullHash);
  Assert.IsFalse(Result, 'Different file should not verify against hash');
end;

procedure TFileHasherTests.Test_LargeFile_SampleHash;
var
  LargeFile: string;
  Hash1, Hash2: string;
  StartTime, EndTime: TDateTime;
  FullHashTime, SampleHashTime: Double;
begin
  // 创建一个 10MB 的测试文件
  LargeFile := TPath.Combine(TPath.GetTempPath, 'test_large.dat');
  try
    CreateTestFile(LargeFile, '', 10 * 1024 * 1024);
    
    // 测试全量哈希时间
    StartTime := Now;
    Hash1 := TFileHasher.ComputeSHA256(LargeFile, hoFullHash);
    EndTime := Now;
    FullHashTime := (EndTime - StartTime) * 24 * 60 * 60; // 转换为秒
    
    // 测试抽样哈希时间
    StartTime := Now;
    Hash2 := TFileHasher.ComputeSHA256(LargeFile, hoSampleHash);
    EndTime := Now;
    SampleHashTime := (EndTime - StartTime) * 24 * 60 * 60;
    
    Assert.IsTrue(SampleHashTime < FullHashTime, 'Sample hash should be faster than full hash');
    Assert.AreEqual(64, Length(Hash1), 'Full hash should be valid');
    Assert.AreEqual(64, Length(Hash2), 'Sample hash should be valid');
  finally
    if TFile.Exists(LargeFile) then
      TFile.Delete(LargeFile);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFileHasherTests);

end.
