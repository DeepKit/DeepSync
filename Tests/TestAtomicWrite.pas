unit TestAtomicWrite;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils, System.Classes,
  FMX.Graphics, uAtomicWrite, uQRCode;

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

  [TestFixture]
  TTestQRCode = class
  private
    class function Wide(const Codes: array of Word): string; static;
    class function BytesOf(const HexStr: string): TBytes; static;
    procedure CheckBytes(const HexStr: string; const Actual: TBytes);
    class function BCHVersion(Version: Integer): Integer; static;
    class function BCHFormat(Mask: Integer): Integer; static;
  public
    [Test]
    procedure Test_ISOFormatBits;
    [Test]
    procedure Test_ByteModeDataCodewords_HELLO_WORLD;
    [Test]
    procedure Test_ByteModeDataCodewords_Chinese;
    [Test]
    procedure Test_MultiBlockInterleave;
    [Test]
    procedure Test_VersionsAndCapacities;
    [Test]
    procedure Test_FormatInfoBits;
    [Test]
    procedure Test_VersionInfoBits;
    [Test]
    procedure Test_FunctionModulesReserved;
    [Test]
    procedure Test_VersionsBelow7CarryNoVersionBlocks;
    [Test]
    procedure Test_MaskInRange;
    [Test]
    procedure Test_BitmapDimensions;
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

{ TTestQRCode }

class function TTestQRCode.Wide(const Codes: array of Word): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Codes) do
    Result := Result + WideChar(Codes[I]);
end;

class function TTestQRCode.BytesOf(const HexStr: string): TBytes;
var
  I, N: Integer;
  S: string;
begin
  S := StringReplace(HexStr, ' ', '', [rfReplaceAll]);
  N := Length(S) div 2;
  SetLength(Result, N);
  for I := 0 to N - 1 do
    Result[I] := StrToInt('$' + Copy(S, I * 2 + 1, 2));
end;

procedure TTestQRCode.CheckBytes(const HexStr: string; const Actual: TBytes);
var
  Expected: TBytes;
  I: Integer;
begin
  Expected := BytesOf(HexStr);
  Assert.AreEqual(Length(Expected), Length(Actual));
  for I := 0 to High(Expected) do
    Assert.AreEqual(Integer(Expected[I]), Integer(Actual[I]));
end;

class function TTestQRCode.BCHFormat(Mask: Integer): Integer;
var
  Rem, I: Integer;
begin
  { ISO 18004 §8.9: five data bits (EC indicator 00 for M, mask pattern bbb)
    followed by ten BCH remainder bits, then xor 0x5412. }
  Rem := Mask shl 10;
  for I := 14 downto 10 do
    if ((Rem shr I) and 1) <> 0 then
      Rem := Rem xor ($537 shl (I - 10));
  Result := ((Mask shl 10) or Rem) xor $5412;
end;

class function TTestQRCode.BCHVersion(Version: Integer): Integer;
var
  Rem, I: Integer;
begin
  Rem := Version shl 12;
  for I := 17 downto 12 do
    if ((Rem shr I) and 1) <> 0 then
      Rem := Rem xor ($1F25 shl (I - 12));
  Result := (Version shl 12) or Rem;
end;

procedure TTestQRCode.Test_ISOFormatBits;
begin
  { ISO 18004 section 8.9: L=01, M=00, Q=11, H=10. EC bits and the
    BLOCK_TABLE slot must be kept in separate spaces (regression guard). }
  Assert.AreEqual(1, TQRCodeGenerator.GetECBitsForTest(qrLow));
  Assert.AreEqual(0, TQRCodeGenerator.GetECBitsForTest(qrMedium));
  Assert.AreEqual(3, TQRCodeGenerator.GetECBitsForTest(qrQuartile));
  Assert.AreEqual(2, TQRCodeGenerator.GetECBitsForTest(qrHigh));
end;

procedure TTestQRCode.Test_ByteModeDataCodewords_HELLO_WORLD;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('HELLO WORLD', qrMedium));
    Assert.AreEqual(1, G.Version);
    Assert.AreEqual(21, G.Size);
    CheckBytes('40 B4 84 54 C4 C4 F2 05 74 F5 24 C4 40 EC 11 EC',
      TQRCodeGenerator.GetDataCodewordsForTest('HELLO WORLD', qrMedium));
    CheckBytes('40 B4 84 54 C4 C4 F2 05 74 F5 24 C4 40 EC 11 EC ' +
      '0C 4B CF 9A 89 4F 65 09 97 CC',
      TQRCodeGenerator.GetAllCodewordsForTest('HELLO WORLD', qrMedium));
  finally
    G.Free;
  end;
end;

procedure TTestQRCode.Test_ByteModeDataCodewords_Chinese;
var
  Text: string;
begin
  Text := Wide([$4E2D, $6587, $6D4B, $8BD5]); // 中文测试, UTF-8 byte mode
  Assert.AreEqual(2, TQRCodeGenerator.GetPositionForTest(Text, qrQuartile));
  CheckBytes('40 CE 4B 8A DE 69 68 7E 6B 58 BE 8A F9 50 EC 11 ' +
    'EC 11 EC 11 EC 11',
    TQRCodeGenerator.GetDataCodewordsForTest(Text, qrQuartile));
  CheckBytes('40 CE 4B 8A DE 69 68 7E 6B 58 BE 8A F9 50 EC 11 ' +
    'EC 11 EC 11 EC 11 9A 5A A7 90 AF FE 4D E2 FB FC 57 45 29 ' +
    'A4 61 5D 14 9A 44 18 9B A4',
    TQRCodeGenerator.GetAllCodewordsForTest(Text, qrQuartile));
end;

procedure TTestQRCode.Test_MultiBlockInterleave;
const
  Url = 'https://deep-sync.example/api/v2?token=abc123';
begin
  { Regression guard for versions 1-4 where the second block group S2=0:
    the interleave must not skip data (a prior bug did exactly that). }
  Assert.AreEqual(4, TQRCodeGenerator.GetPositionForTest(Url, qrMedium));
  CheckBytes('42 63 D6 23 87 F7 47 46 47 F6 07 B6 33 56 A2 E3 F2 ' +
    'D6 F6 16 46 26 56 33 57 13 02 23 D7 30 37 EC 96 11 E6 EC ' +
    '32 11 E6 EC 57 11 86 EC 16 11 D7 EC 06 11 C6 EC 52 11 F6 ' +
    'EC 17 11 06 EC 92 11 F7 EC 9D 32 D9 CE C0 60 21 75 D6 58 ' +
    'F4 6A 3F 5F 2B B1 58 D4 A1 AF 93 CB 82 FF A8 03 41 A1 AF ' +
    'BE 84 66 90 02 A9 3F',
    TQRCodeGenerator.GetAllCodewordsForTest(Url, qrMedium));
end;

procedure TTestQRCode.Test_VersionsAndCapacities;
begin
  Assert.AreEqual(19, TQRCodeGenerator.GetCapacityForTest(1, qrLow));
  Assert.AreEqual(16, TQRCodeGenerator.GetCapacityForTest(1, qrMedium));
  Assert.AreEqual(13, TQRCodeGenerator.GetCapacityForTest(1, qrQuartile));
  Assert.AreEqual(9,  TQRCodeGenerator.GetCapacityForTest(1, qrHigh));
  Assert.AreEqual(28, TQRCodeGenerator.GetCapacityForTest(2, qrMedium));
  Assert.AreEqual(2956, TQRCodeGenerator.GetCapacityForTest(40, qrLow));
end;

procedure TTestQRCode.Test_FormatInfoBits;
var
  G: TQRCodeGenerator;
  Mask: Integer;
begin
  { M=00: format word = BCH(00 bbb) xor 0x5412. The expected word is derived
    from the chosen mask, so the assertion holds whichever mask wins penalty
    scoring; Test_ISOFormatBits pins the EC indicators separately. }
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('HELLO WORLD', qrMedium));
    Mask := G.GetChosenMaskForTest('HELLO WORLD', qrMedium) and $7;
    Assert.IsTrue((Mask >= 0) and (Mask <= 7), Format('unexpected mask %d', [Mask]));
    Assert.AreEqual(BCHFormat(Mask), G.ReadFormatBits);
  finally
    G.Free;
  end;
end;

procedure TTestQRCode.Test_VersionInfoBits;
var
  G: TQRCodeGenerator;
  V: Integer;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate(StringOfChar('A', 200), qrLow));
    V := G.Version;
    Assert.IsTrue(V >= 7);
    Assert.AreEqual(BCHVersion(V), G.ReadVersionBits);
  finally
    G.Free;
  end;
end;

procedure TTestQRCode.Test_FunctionModulesReserved;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('HELLO WORLD', qrMedium));
    Assert.IsTrue(G.IsFunctionForTest(0, 0));    // finder
    Assert.IsTrue(G.IsFunctionForTest(6, 10));   // timing
    Assert.IsTrue(G.IsFunctionForTest(8, 0));    // format
    Assert.IsTrue(G.IsFunctionForTest(8, 13));   // dark module
    Assert.IsFalse(G.IsFunctionForTest(10, 10)); // data region
  finally
    G.Free;
  end;
end;

procedure TTestQRCode.Test_VersionsBelow7CarryNoVersionBlocks;
const
  /// <summary>v2 has 359 data modules = 44 codewords x 8 bits + 7 remainder bits.</summary>
  V2DataModules = 359;
  V2Codewords = 44;
var
  G: TQRCodeGenerator;
  X, Y, DataCells: Integer;
  Codewords: TBytes;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('penalty-edge-probe', qrLow));
    Assert.AreEqual(2, G.Version);
    { ISO/IEC 18004 §7.10: the 3x6 version blocks exist only from version 7,
      so the left/top cells of the top-right and bottom-left blocks are data. }
    Assert.IsFalse(G.IsFunctionForTest(G.Size - 9, 0));
    Assert.IsFalse(G.IsFunctionForTest(0, G.Size - 9));
    Assert.IsTrue(G.IsFunctionForTest(8, G.Size - 8)); { dark module stays reserved }

    DataCells := 0;
    for Y := 0 to G.Size - 1 do
      for X := 0 to G.Size - 1 do
        if not G.IsFunctionForTest(X, Y) then Inc(DataCells);
    Assert.AreEqual(V2DataModules, DataCells);
    Codewords := TQRCodeGenerator.GetAllCodewordsForTest('penalty-edge-probe', qrLow);
    Assert.AreEqual<Integer>(V2Codewords, Length(Codewords));
  finally
    G.Free;
  end;
end;

procedure TTestQRCode.Test_MaskInRange;
var
  Mask: Integer;
begin
  Mask := TQRCodeGenerator.GetChosenMaskForTest('https://x.cn', qrLow);
  Assert.IsTrue((Mask >= 0) and (Mask <= 7));
end;

procedure TTestQRCode.Test_BitmapDimensions;
var
  G: TQRCodeGenerator;
  Bmp: TBitmap;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('HELLO WORLD', qrMedium));
    Bmp := G.ToBitmap(6, 4);
    try
      Assert.AreEqual(174, Bmp.Width);  // (21 + 8) * 6
      Assert.AreEqual(174, Bmp.Height);
    finally
      Bmp.Free;
    end;
  finally
    G.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestAtomicWrite);
  TDUnitX.RegisterTestFixture(TTestQRCode);

end.
