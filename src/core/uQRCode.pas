{ ============================================================================
  uQRCode - ISO/IEC 18004 QR Code encoder for DeepSync

  UTF-8 byte mode, Reed-Solomon error correction over GF(256), block
  interleaving, function patterns and all eight mask patterns with the four
  ISO penalty rules. Supports versions 1-40.
  ============================================================================ }

unit uQRCode;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Math,
  FMX.Graphics, FMX.Types, System.UITypes;

type
  TQRErrorCorrection = (qrLow, qrMedium, qrQuartile, qrHigh);

  TQRCodeData = array of array of Boolean;

  /// <summary>
  /// ISO/IEC 18004 QR Code generator (UTF-8 byte mode, versions 1-40).
  /// </summary>
  TQRCodeGenerator = class
  private
    FData: TQRCodeData;
    FFunction: TQRCodeData;
    FSize: Integer;
    FVersion: Integer;
    FErrorCorrection: TQRErrorCorrection;
    FDataCodewords: TBytes;
    FAllCodewords: TBytes;
    FChosenMask: Integer;
    FForcedMask: Integer;

    function GetECBits: Integer;
    function ECSlot: Integer;
    procedure GenerateQRCode(const Text: string; out OK: Boolean);
    function GetModuleSize: Integer;
    function GetModule(X, Y: Integer): Boolean;
    procedure SetModule(X, Y: Integer; Value: Boolean);

    procedure BuildFunctionPatterns;
    procedure SetFunction(X, Y: Integer; Dark: Boolean);
    procedure PlaceFinderAt(CX, CY: Integer);
    procedure PlaceAlignmentPatterns;
    procedure PlaceFormatInfo(Mask: Integer);
    procedure PlaceVersionInfo;
    procedure PlaceDarkModule;
    function AlignmentCount: Integer;
    function IsFunctionModule(X, Y: Integer): Boolean;

    function BuildCodewords(const TextBytes: TBytes): TBytes;
    procedure PlaceDataBits(const Data: TBytes);
    function MaskBit(Mask, X, Y: Integer): Boolean;
    procedure ApplyMask(Mask: Integer);
    function CalculatePenalty: Integer;

    function ChooseVersion(const TextBytes: TBytes; out OK: Boolean): Integer;
    function DataCapacity(Version: Integer): Integer;
    function GetBlock(Index: Integer): Integer;
    function GetSizeForVersion(Version: Integer): Integer;

  public
    constructor Create;
    destructor Destroy; override;

    /// <summary>
    /// Generate a QR symbol from UTF-8 text. False means the payload does not
    /// fit version 40 or could not be encoded.
    /// </summary>
    function Generate(const Text: string; ErrorLevel: TQRErrorCorrection = qrMedium): Boolean;

    /// <summary>
    /// Penalty score of the current module map for the mask-selection argument.
    /// </summary>
    function Penalty: Integer;

    /// <summary>
    /// Render QR code to bitmap
    /// </summary>
    function ToBitmap(ModuleSize: Integer = 10; QuietZone: Integer = 4;
      FgColor: TAlphaColor = TAlphaColorRec.Black;
      BgColor: TAlphaColor = TAlphaColorRec.White): TBitmap;

    { Test-only introspection of the last successful Generate call. }
    function ReadFormatBits: Integer;
    function ReadVersionBits: Integer;
    class function GetDataCodewordsForTest(const Text: string;
      ErrorLevel: TQRErrorCorrection): TBytes;
    class function GetAllCodewordsForTest(const Text: string;
      ErrorLevel: TQRErrorCorrection): TBytes;
    class function GetChosenMaskForTest(const Text: string;
      ErrorLevel: TQRErrorCorrection): Integer;
    class function GetECBitsForTest(ErrorLevel: TQRErrorCorrection): Integer;
    class function GetCapacityForTest(Version: Integer;
      ErrorLevel: TQRErrorCorrection): Integer;
    class function GetPositionForTest(const Text: string;
      ErrorLevel: TQRErrorCorrection): Integer;
    { Pins the mask of the next Generate call so each mask can be decoded on
      its own; pass -1 to restore automatic mask selection. }
    procedure SetForcedMaskForTest(Mask: Integer);

    property Size: Integer read FSize;
    property Version: Integer read FVersion;
    property Modules[X, Y: Integer]: Boolean read GetModule write SetModule;
    function IsFunctionForTest(X, Y: Integer): Boolean;
  end;

implementation

const
  { ISO 18004 table 9, entries per version and EC slot (index 0=L, 1=M, 2=Q, 3=H):
    group1 count/total/data, group2 count/total/data. }
  BLOCK_TABLE: array[1..40, 0..3, 0..5] of Integer = (
    ((1,26,19,0,0,0), (1,26,16,0,0,0), (1,26,13,0,0,0), (1,26,9,0,0,0)), // v1
    ((1,44,34,0,0,0), (1,44,28,0,0,0), (1,44,22,0,0,0), (1,44,16,0,0,0)), // v2
    ((1,70,55,0,0,0), (1,70,44,0,0,0), (2,35,17,0,0,0), (2,35,13,0,0,0)), // v3
    ((1,100,80,0,0,0), (2,50,32,0,0,0), (2,50,24,0,0,0), (4,25,9,0,0,0)), // v4
    ((1,134,108,0,0,0), (2,67,43,0,0,0), (2,33,15,2,34,16), (2,33,11,2,34,12)), // v5
    ((2,86,68,0,0,0), (4,43,27,0,0,0), (4,43,19,0,0,0), (4,43,15,0,0,0)), // v6
    ((2,98,78,0,0,0), (4,49,31,0,0,0), (2,32,14,4,33,15), (4,39,13,1,40,14)), // v7
    ((2,121,97,0,0,0), (2,60,38,2,61,39), (4,40,18,2,41,19), (4,40,14,2,41,15)), // v8
    ((2,146,116,0,0,0), (3,58,36,2,59,37), (4,36,16,4,37,17), (4,36,12,4,37,13)), // v9
    ((2,86,68,2,87,69), (4,69,43,1,70,44), (6,43,19,2,44,20), (6,43,15,2,44,16)), // v10
    ((4,101,81,0,0,0), (1,80,50,4,81,51), (4,50,22,4,51,23), (3,36,12,8,37,13)), // v11
    ((2,116,92,2,117,93), (6,58,36,2,59,37), (4,46,20,6,47,21), (7,42,14,4,43,15)), // v12
    ((4,133,107,0,0,0), (8,59,37,1,60,38), (8,44,20,4,45,21), (12,33,11,4,34,12)), // v13
    ((3,145,115,1,146,116), (4,64,40,5,65,41), (11,36,16,5,37,17), (11,36,12,5,37,13)), // v14
    ((5,109,87,1,110,88), (5,65,41,5,66,42), (5,54,24,7,55,25), (11,36,12,7,37,13)), // v15
    ((5,122,98,1,123,99), (7,73,45,3,74,46), (15,43,19,2,44,20), (3,45,15,13,46,16)), // v16
    ((1,135,107,5,136,108), (10,74,46,1,75,47), (1,50,22,15,51,23), (2,42,14,17,43,15)), // v17
    ((5,150,120,1,151,121), (9,69,43,4,70,44), (17,50,22,1,51,23), (2,42,14,19,43,15)), // v18
    ((3,141,113,4,142,114), (3,70,44,11,71,45), (17,47,21,4,48,22), (9,39,13,16,40,14)), // v19
    ((3,135,107,5,136,108), (3,67,41,13,68,42), (15,54,24,5,55,25), (15,43,15,10,44,16)), // v20
    ((4,144,116,4,145,117), (17,68,42,0,0,0), (17,50,22,6,51,23), (19,46,16,6,47,17)), // v21
    ((2,139,111,7,140,112), (17,74,46,0,0,0), (7,54,24,16,55,25), (34,37,13,0,0,0)), // v22
    ((4,151,121,5,152,122), (4,75,47,14,76,48), (11,54,24,14,55,25), (16,45,15,14,46,16)), // v23
    ((6,147,117,4,148,118), (6,73,45,14,74,46), (11,54,24,16,55,25), (30,46,16,2,47,17)), // v24
    ((8,132,106,4,133,107), (8,75,47,13,76,48), (7,54,24,22,55,25), (22,45,15,13,46,16)), // v25
    ((10,142,114,2,143,115), (19,74,46,4,75,47), (28,50,22,6,51,23), (33,46,16,4,47,17)), // v26
    ((8,152,122,4,153,123), (22,73,45,3,74,46), (8,53,23,26,54,24), (12,45,15,28,46,16)), // v27
    ((3,147,117,10,148,118), (3,73,45,23,74,46), (4,54,24,31,55,25), (11,45,15,31,46,16)), // v28
    ((7,146,116,7,147,117), (21,73,45,7,74,46), (1,53,23,37,54,24), (19,45,15,26,46,16)), // v29
    ((5,145,115,10,146,116), (19,75,47,10,76,48), (15,54,24,25,55,25), (23,45,15,25,46,16)), // v30
    ((13,145,115,3,146,116), (2,74,46,29,75,47), (42,54,24,1,55,25), (23,45,15,28,46,16)), // v31
    ((17,145,115,0,0,0), (10,74,46,23,75,47), (10,54,24,35,55,25), (19,45,15,35,46,16)), // v32
    ((17,145,115,1,146,116), (14,74,46,21,75,47), (29,54,24,19,55,25), (11,45,15,46,46,16)), // v33
    ((13,145,115,6,146,116), (14,74,46,23,75,47), (44,54,24,7,55,25), (59,46,16,1,47,17)), // v34
    ((12,151,121,7,152,122), (12,75,47,26,76,48), (39,54,24,14,55,25), (22,45,15,41,46,16)), // v35
    ((6,151,121,14,152,122), (6,75,47,34,76,48), (46,54,24,10,55,25), (2,45,15,64,46,16)), // v36
    ((17,152,122,4,153,123), (29,74,46,14,75,47), (49,54,24,10,55,25), (24,45,15,46,46,16)), // v37
    ((4,152,122,18,153,123), (13,74,46,32,75,47), (48,54,24,14,55,25), (42,45,15,32,46,16)), // v38
    ((20,147,117,4,148,118), (40,75,47,7,76,48), (43,54,24,22,55,25), (10,45,15,67,46,16)), // v39
    ((19,148,118,6,149,119), (18,75,47,31,76,48), (34,54,24,34,55,25), (20,45,15,61,46,16))  // v40
  );

  { ISO 18004 alignment pattern center coordinates per version. }
  ALIGNMENT_POSITIONS: array[2..40, 0..6] of Integer = (
    (6, 18, 0, 0, 0, 0, 0), // v2
    (6, 22, 0, 0, 0, 0, 0), // v3
    (6, 26, 0, 0, 0, 0, 0), // v4
    (6, 30, 0, 0, 0, 0, 0), // v5
    (6, 34, 0, 0, 0, 0, 0), // v6
    (6, 22, 38, 0, 0, 0, 0), // v7
    (6, 24, 42, 0, 0, 0, 0), // v8
    (6, 26, 46, 0, 0, 0, 0), // v9
    (6, 28, 50, 0, 0, 0, 0), // v10
    (6, 30, 54, 0, 0, 0, 0), // v11
    (6, 32, 58, 0, 0, 0, 0), // v12
    (6, 34, 62, 0, 0, 0, 0), // v13
    (6, 26, 46, 66, 0, 0, 0), // v14
    (6, 26, 48, 70, 0, 0, 0), // v15
    (6, 26, 50, 74, 0, 0, 0), // v16
    (6, 30, 54, 78, 0, 0, 0), // v17
    (6, 30, 56, 82, 0, 0, 0), // v18
    (6, 30, 58, 86, 0, 0, 0), // v19
    (6, 34, 62, 90, 0, 0, 0), // v20
    (6, 28, 50, 72, 94, 0, 0), // v21
    (6, 26, 50, 74, 98, 0, 0), // v22
    (6, 30, 54, 78, 102, 0, 0), // v23
    (6, 28, 54, 80, 106, 0, 0), // v24
    (6, 32, 58, 84, 110, 0, 0), // v25
    (6, 30, 58, 86, 114, 0, 0), // v26
    (6, 34, 62, 90, 118, 0, 0), // v27
    (6, 26, 50, 74, 98, 122, 0), // v28
    (6, 30, 54, 78, 102, 126, 0), // v29
    (6, 26, 52, 78, 104, 130, 0), // v30
    (6, 30, 56, 82, 108, 134, 0), // v31
    (6, 34, 60, 86, 112, 138, 0), // v32
    (6, 30, 58, 86, 114, 142, 0), // v33
    (6, 34, 62, 90, 118, 146, 0), // v34
    (6, 30, 54, 78, 102, 126, 150), // v35
    (6, 24, 50, 76, 102, 128, 154), // v36
    (6, 28, 54, 80, 106, 132, 158), // v37
    (6, 32, 58, 84, 110, 136, 162), // v38
    (6, 26, 54, 82, 110, 138, 166), // v39
    (6, 30, 58, 86, 114, 142, 170)  // v40
  );

var
  GF_EXP: array[0..509] of Byte;
  GF_LOG: array[0..255] of Integer;
  GFTablesReady: Boolean = False;

procedure InitGFTables;
var
  I, X: Integer;
begin
  if GFTablesReady then Exit;
  X := 1;
  for I := 0 to 254 do
  begin
    GF_EXP[I] := Byte(X);
    GF_LOG[X] := I;
    X := X shl 1;
    if (X and $100) <> 0 then X := X xor $11D;
  end;
  for I := 255 to 509 do GF_EXP[I] := GF_EXP[I - 255];
  GFTablesReady := True;
end;

function GFMul(A, B: Byte): Byte;
begin
  if (A = 0) or (B = 0) then
    Result := 0
  else
    Result := GF_EXP[GF_LOG[A] + GF_LOG[B]];
end;

{ Generator polynomial coefficients (highest degree first) of prod(x + a^i). }
function RSGenerator(Degree: Integer): TBytes;
var
  I, J: Integer;
  Next: TBytes;
begin
  SetLength(Result, 1);
  Result[0] := 1;
  for I := 0 to Degree - 1 do
  begin
    SetLength(Next, Length(Result) + 1);
    for J := 0 to High(Next) do Next[J] := 0;
    for J := 0 to High(Result) do
    begin
      Next[J] := Next[J] xor Result[J];
      Next[J + 1] := Next[J + 1] xor GFMul(Result[J], GF_EXP[I]);
    end;
    Result := Next;
  end;
end;

{ Remainder of Data (Count bytes) divided by the RS generator of Degree. }
function RSRemainder(const Data: TBytes; Count, Degree: Integer): TBytes;
var
  Gen, Work: TBytes;
  I, J, Factor: Integer;
begin
  Gen := RSGenerator(Degree);
  SetLength(Work, Count + Degree);
  for I := 0 to Count - 1 do Work[I] := Data[I];
  for I := Count to High(Work) do Work[I] := 0;
  for I := 0 to Count - 1 do
  begin
    Factor := Work[I];
    if Factor <> 0 then
      for J := 0 to Degree do
        Work[I + J] := Work[I + J] xor GFMul(Gen[J], Byte(Factor));
  end;
  SetLength(Result, Degree);
  for I := 0 to Degree - 1 do Result[I] := Work[Count + I];
end;

{ BCH(15,5) format information, masked with 101010000010010. }
function BCHFormat(ECBits, Mask: Integer): Integer;
var
  Data, Rem, I: Integer;
begin
  Data := (ECBits shl 3) or Mask;
  Rem := Data shl 10;
  for I := 14 downto 10 do
    if ((Rem shr I) and 1) <> 0 then
      Rem := Rem xor ($537 shl (I - 10));
  Result := ((Data shl 10) or Rem) xor $5412;
end;

{ BCH(18,6) version information. }
function BCHVersion(Version: Integer): Integer;
var
  Rem, I: Integer;
begin
  Rem := Version shl 12;
  for I := 17 downto 12 do
    if ((Rem shr I) and 1) <> 0 then
      Rem := Rem xor ($1F25 shl (I - 12));
  Result := (Version shl 12) or Rem;
end;

{ TQRCodeGenerator }

constructor TQRCodeGenerator.Create;
begin
  inherited Create;
  InitGFTables;
  FSize := 0;
  FVersion := 0;
  FErrorCorrection := qrMedium;
  FChosenMask := 0;
  FForcedMask := -1;
end;

destructor TQRCodeGenerator.Destroy;
begin
  SetLength(FData, 0);
  SetLength(FFunction, 0);
  inherited;
end;

{ ISO format bits: L=01, M=00, Q=11, H=10. }
function TQRCodeGenerator.GetECBits: Integer;
begin
  case FErrorCorrection of
    qrLow: Result := 1;
    qrQuartile: Result := 3;
    qrHigh: Result := 2;
  else
    Result := 0; // qrMedium
  end;
end;

{ BLOCK_TABLE index: L=0, M=1, Q=2, H=3. Distinct from ISO format bits. }
function TQRCodeGenerator.ECSlot: Integer;
begin
  case FErrorCorrection of
    qrLow: Result := 0;
    qrMedium: Result := 1;
    qrQuartile: Result := 2;
  else
    Result := 3; // qrHigh
  end;
end;

function TQRCodeGenerator.GetSizeForVersion(Version: Integer): Integer;
begin
  Result := 17 + Version * 4;
end;

function TQRCodeGenerator.GetBlock(Index: Integer): Integer;
begin
  Result := BLOCK_TABLE[FVersion, ECSlot, Index];
end;

function TQRCodeGenerator.DataCapacity(Version: Integer): Integer;
var
  E: Integer;
begin
  case FErrorCorrection of
    qrLow: E := 0;
    qrMedium: E := 1;
    qrQuartile: E := 2;
  else
    E := 3;
  end;
  Result := BLOCK_TABLE[Version, E, 2] * BLOCK_TABLE[Version, E, 0]
    + BLOCK_TABLE[Version, E, 5] * BLOCK_TABLE[Version, E, 3];
end;

function TQRCodeGenerator.ChooseVersion(const TextBytes: TBytes; out OK: Boolean): Integer;
var
  V, HeaderBits, NeedBits, Cap: Integer;
begin
  OK := False;
  for V := 1 to 40 do
  begin
    if V <= 9 then HeaderBits := 12 else HeaderBits := 20;
    NeedBits := HeaderBits + Length(TextBytes) * 8;
    Cap := DataCapacity(V) * 8;
    if NeedBits <= Cap then
    begin
      Result := V;
      OK := True;
      Exit;
    end;
  end;
  Result := 0;
end;

function TQRCodeGenerator.GetModuleSize: Integer;
begin
  Result := FSize;
end;

function TQRCodeGenerator.GetModule(X, Y: Integer): Boolean;
begin
  if (X >= 0) and (X < FSize) and (Y >= 0) and (Y < FSize) then
    Result := FData[Y, X]
  else
    Result := False;
end;

procedure TQRCodeGenerator.SetModule(X, Y: Integer; Value: Boolean);
begin
  if (X >= 0) and (X < FSize) and (Y >= 0) and (Y < FSize) then
    FData[Y, X] := Value;
end;

function TQRCodeGenerator.IsFunctionForTest(X, Y: Integer): Boolean;
begin
  Result := IsFunctionModule(X, Y);
end;

function TQRCodeGenerator.Generate(const Text: string; ErrorLevel: TQRErrorCorrection): Boolean;
var
  OK: Boolean;
begin
  Result := False;
  FSize := 0;
  FVersion := 0;
  SetLength(FDataCodewords, 0);
  SetLength(FAllCodewords, 0);
  try
    FErrorCorrection := ErrorLevel;
    GenerateQRCode(Text, OK);
    Result := OK and (FSize > 0);
  except
    Result := False;
  end;
end;

procedure AddByte(var Buf: TBytes; B: Byte);
var
  N: Integer;
begin
  N := Length(Buf);
  SetLength(Buf, N + 1);
  Buf[N] := B;
end;

function TQRCodeGenerator.BuildCodewords(const TextBytes: TBytes): TBytes;
var
  DataBits, DataBytes, All: TBytes;
  BitLen, Count, I, J, N1, S1, N2, S2, Total, Degree, Idx: Integer;
  Blocks, ECs: array of TBytes;

  procedure AppendBits(Value, Bits: Integer);
  var
    K: Integer;
  begin
    for K := Bits - 1 downto 0 do
    begin
      if BitLen >= Length(DataBits) then SetLength(DataBits, BitLen + 1);
      DataBits[BitLen] := (Value shr K) and 1;
      Inc(BitLen);
    end;
  end;

begin
  BitLen := 0;
  SetLength(DataBits, 0);
  AppendBits(4, 4); // byte mode
  if FVersion <= 9 then
    AppendBits(Length(TextBytes), 8)
  else
    AppendBits(Length(TextBytes), 16);
  for I := 0 to High(TextBytes) do AppendBits(TextBytes[I], 8);
  Count := DataCapacity(FVersion) * 8;
  for I := 1 to Min(4, Count - BitLen) do AppendBits(0, 1); // terminator
  while (BitLen mod 8) <> 0 do AppendBits(0, 1);
  I := 0;
  while BitLen < Count do
  begin
    if (I mod 2) = 0 then AppendBits(236, 8) else AppendBits(17, 8);
    Inc(I);
  end;

  SetLength(DataBytes, Count div 8);
  for I := 0 to High(DataBytes) do
    for J := 0 to 7 do
      if DataBits[I * 8 + J] <> 0 then
        DataBytes[I] := DataBytes[I] or (1 shl (7 - J));
  FDataCodewords := Copy(DataBytes);

  N1 := GetBlock(0); S1 := GetBlock(2);
  N2 := GetBlock(3); S2 := GetBlock(5);
  Total := N1 + N2;
  SetLength(Blocks, Total);
  SetLength(ECs, Total);
  Idx := 0;
  for I := 0 to Total - 1 do
  begin
    if I < N1 then
    begin
      Count := S1;
      Degree := GetBlock(1) - S1;
    end
    else
    begin
      Count := S2;
      Degree := GetBlock(4) - S2;
    end;
    SetLength(Blocks[I], Count);
    for J := 0 to Count - 1 do
    begin
      Blocks[I][J] := DataBytes[Idx];
      Inc(Idx);
    end;
    ECs[I] := RSRemainder(Blocks[I], Count, Degree);
  end;

  { Interleave data codewords column by column. Use Max(S1, S2): versions 1-4
    have S2 = 0, so iterating only to S2 would drop every data codeword. }
  SetLength(All, 0);
  for I := 0 to Max(S1, S2) - 1 do
    for J := 0 to Total - 1 do
      if I < Length(Blocks[J]) then AddByte(All, Blocks[J][I]);
  for I := 0 to High(ECs[0]) do
    for J := 0 to Total - 1 do
      AddByte(All, ECs[J][I]);
  Result := All;
end;

procedure TQRCodeGenerator.GenerateQRCode(const Text: string; out OK: Boolean);
var
  TextBytes, AllCodewords: TBytes;
  I, J, Mask, BestMask, BestScore, Score: Integer;
begin
  OK := False;
  TextBytes := TEncoding.UTF8.GetBytes(Text);
  FVersion := ChooseVersion(TextBytes, OK);
  if not OK then Exit;

  FSize := GetSizeForVersion(FVersion);
  SetLength(FData, FSize);
  SetLength(FFunction, FSize);
  for I := 0 to FSize - 1 do
  begin
    SetLength(FData[I], FSize);
    SetLength(FFunction[I], FSize);
    for J := 0 to FSize - 1 do
    begin
      FData[I, J] := False;
      FFunction[I, J] := False;
    end;
  end;

  AllCodewords := BuildCodewords(TextBytes);
  FAllCodewords := Copy(AllCodewords);
  BuildFunctionPatterns;

  BestMask := 0;
  BestScore := MaxInt;
  if FForcedMask >= 0 then
    BestMask := FForcedMask
  else
    for Mask := 0 to 7 do
    begin
      PlaceDataBits(AllCodewords);
      ApplyMask(Mask);
      { ISO/IEC 18004 §7.8: format info 在掩码之后写入，不受掩码 XOR 影响；
        因此必须在 ApplyMask 之后调用，否则格式位会被当作数据区一起取反。 }
      PlaceFormatInfo(Mask);
      Score := CalculatePenalty;
      if Score < BestScore then
      begin
        BestScore := Score;
        BestMask := Mask;
      end;
      ApplyMask(Mask); { XOR again to undo }
    end;

  PlaceDataBits(AllCodewords);
  ApplyMask(BestMask);
  PlaceFormatInfo(BestMask);
  FChosenMask := BestMask;
  OK := True;
end;

procedure TQRCodeGenerator.SetForcedMaskForTest(Mask: Integer);
begin
  FForcedMask := Mask;
end;

procedure TQRCodeGenerator.SetFunction(X, Y: Integer; Dark: Boolean);
begin
  if (X >= 0) and (X < FSize) and (Y >= 0) and (Y < FSize) then
  begin
    FFunction[Y, X] := True;
    FData[Y, X] := Dark;
  end;
end;

procedure TQRCodeGenerator.BuildFunctionPatterns;
var
  I: Integer;
begin
  PlaceFinderAt(3, 3);
  PlaceFinderAt(FSize - 4, 3);
  PlaceFinderAt(3, FSize - 4);
  for I := 8 to FSize - 9 do
  begin
    SetFunction(6, I, (I mod 2) = 0);
    SetFunction(I, 6, (I mod 2) = 0);
  end;
  PlaceAlignmentPatterns;
  PlaceVersionInfo;
  PlaceFormatInfo(0);
  PlaceDarkModule;
end;

procedure TQRCodeGenerator.PlaceFinderAt(CX, CY: Integer);
var
  X, Y, DX, DY, M: Integer;
begin
  { M is the Chebyshev distance from the finder center: 3 = outer dark ring,
    2 = light ring, <=1 = center 3x3 dark, 4 = separator (always light). }
  for DY := -4 to 4 do
    for DX := -4 to 4 do
    begin
      X := CX + DX;
      Y := CY + DY;
      if (X < 0) or (X >= FSize) or (Y < 0) or (Y >= FSize) then Continue;
      M := Max(Abs(DX), Abs(DY));
      SetFunction(X, Y, (M = 3) or (M <= 1));
    end;
end;

function TQRCodeGenerator.AlignmentCount: Integer;
begin
  if FVersion < 2 then
    Result := 0
  else
  begin
    Result := 0;
    while (Result < 7) and (ALIGNMENT_POSITIONS[FVersion, Result] > 0) do
      Inc(Result);
  end;
end;

procedure TQRCodeGenerator.PlaceAlignmentPatterns;
var
  Count, I, J, CX, CY, DX, DY: Integer;
begin
  Count := AlignmentCount;
  if Count = 0 then Exit;
  for I := 0 to Count - 1 do
    for J := 0 to Count - 1 do
    begin
      { I is the column index, J the row index: the three alignment positions
        that overlap a finder pattern are (0,0), (last,0) and (0,last). }
      if ((I = 0) and (J = 0)) or ((I = Count - 1) and (J = 0)) or
         ((I = 0) and (J = Count - 1)) then Continue;
      CX := ALIGNMENT_POSITIONS[FVersion, I];
      CY := ALIGNMENT_POSITIONS[FVersion, J];
      for DY := -2 to 2 do
        for DX := -2 to 2 do
          SetFunction(CX + DX, CY + DY,
            (Abs(DX) = 2) or (Abs(DY) = 2) or ((DX = 0) and (DY = 0)));
    end;
end;

procedure TQRCodeGenerator.PlaceFormatInfo(Mask: Integer);
var
  Bits, I: Integer;

  procedure Put(X, Y, Bit: Integer);
  begin
    SetFunction(X, Y, ((Bits shr Bit) and 1) = 1);
  end;

begin
  Bits := BCHFormat(GetECBits, Mask);
  { Copy 1: around the top-left finder. }
  for I := 0 to 5 do Put(8, I, I);
  Put(8, 7, 6);
  Put(8, 8, 7);
  Put(7, 8, 8);
  for I := 9 to 14 do Put(14 - I, 8, I);
  { Copy 1 and copy 2 are the same 15 bits walked in opposite directions:
    copy 2 runs along row 8 from column FSize-1 to FSize-8, then down column 8
    from row FSize-7 to FSize-1. }
  for I := 0 to 7 do Put(FSize - 1 - I, 8, I);
  for I := 8 to 14 do Put(8, FSize - 15 + I, I);
end;

procedure TQRCodeGenerator.PlaceDarkModule;
begin
  SetFunction(8, FSize - 8, True);
end;

procedure TQRCodeGenerator.PlaceVersionInfo;
var
  Bits, I, A, B: Integer;
begin
  { The 3x6 version blocks exist only for versions >= 7 (§7.10). Versions 1-6
    carry no version bits there, so those modules are ordinary data cells; only
    the dark module at (8, Size-8) is reserved by PlaceDarkModule. Reserving
    the blocks here starves the data area below the codeword count (v2-L needs
    359 data modules) and silently truncates the tail codewords. }
  if FVersion < 7 then Exit;
  Bits := BCHVersion(FVersion);
  for I := 0 to 17 do
  begin
    A := FSize - 11 + (I mod 3);
    B := I div 3;
    SetFunction(A, B, ((Bits shr I) and 1) = 1);
    SetFunction(B, A, ((Bits shr I) and 1) = 1);
  end;
end;

function TQRCodeGenerator.IsFunctionModule(X, Y: Integer): Boolean;
begin
  if (X >= 0) and (X < FSize) and (Y >= 0) and (Y < FSize) then
    Result := FFunction[Y, X]
  else
    Result := False;
end;

procedure TQRCodeGenerator.PlaceDataBits(const Data: TBytes);
var
  X, Y, BitIndex, TotalBits: Integer;
  Upward: Boolean;

  procedure Put(AX, AY: Integer);
  begin
    if IsFunctionModule(AX, AY) then Exit;
    if BitIndex >= TotalBits then Exit;
    FData[AY, AX] := (Data[BitIndex shr 3] and (1 shl (7 - (BitIndex and 7)))) <> 0;
    Inc(BitIndex);
  end;

begin
  BitIndex := 0;
  TotalBits := Length(Data) * 8;
  { The mask search calls this once per mask on the same grid. The tail data
    cells beyond TotalBits (remainder bits) are skipped by Put and would
    otherwise keep the previous mask's value, so start from a clean slate. }
  for Y := 0 to FSize - 1 do
    for X := 0 to FSize - 1 do
      if not FFunction[Y, X] then
        FData[Y, X] := False;
  Upward := True;
  X := FSize - 1;
  while X > 0 do
  begin
    if X = 6 then Dec(X); { skip timing column }
    if Upward then
      for Y := FSize - 1 downto 0 do begin Put(X, Y); Put(X - 1, Y); end
    else
      for Y := 0 to FSize - 1 do begin Put(X, Y); Put(X - 1, Y); end;
    Upward := not Upward;
    Dec(X, 2);
  end;
end;

function TQRCodeGenerator.MaskBit(Mask, X, Y: Integer): Boolean;
begin
  case Mask of
    0: Result := ((X + Y) mod 2) = 0;
    1: Result := (Y mod 2) = 0;
    2: Result := (X mod 3) = 0;
    3: Result := ((X + Y) mod 3) = 0;
    4: Result := ((Y div 2) + (X div 3)) mod 2 = 0;
    5: Result := ((X * Y) mod 2) + ((X * Y) mod 3) = 0;
    6: Result := (((X * Y) mod 2) + ((X * Y) mod 3)) mod 2 = 0;
    7: Result := (((X + Y) mod 2) + ((X * Y) mod 3)) mod 2 = 0;
  else
    Result := False;
  end;
end;

procedure TQRCodeGenerator.ApplyMask(Mask: Integer);
var
  X, Y: Integer;
begin
  for Y := 0 to FSize - 1 do
    for X := 0 to FSize - 1 do
      if (not IsFunctionModule(X, Y)) and MaskBit(Mask, X, Y) then
        FData[Y, X] := not FData[Y, X];
end;

function TQRCodeGenerator.CalculatePenalty: Integer;
var
  X, Y, K, Run, Dark, Score, Target: Integer;
  LightRight, LightLeft, LightBelow, LightAbove: Boolean;
begin
  Score := 0;

  { Rule 1: runs of five or more same-color modules cost 3 + (run - 5). }
  for Y := 0 to FSize - 1 do
  begin
    Run := 1;
    for X := 1 to FSize - 1 do
    begin
      if FData[Y, X] = FData[Y, X - 1] then Inc(Run)
      else
      begin
        if Run >= 5 then Inc(Score, Run - 2);
        Run := 1;
      end;
    end;
    if Run >= 5 then Inc(Score, Run - 2);
  end;
  for X := 0 to FSize - 1 do
  begin
    Run := 1;
    for Y := 1 to FSize - 1 do
    begin
      if FData[Y, X] = FData[Y - 1, X] then Inc(Run)
      else
      begin
        if Run >= 5 then Inc(Score, Run - 2);
        Run := 1;
      end;
    end;
    if Run >= 5 then Inc(Score, Run - 2);
  end;

  { Rule 2: uniform 2x2 blocks cost 3 each. }
  for Y := 0 to FSize - 2 do
    for X := 0 to FSize - 2 do
      if (FData[Y, X] = FData[Y, X + 1]) and (FData[Y, X] = FData[Y + 1, X]) and
         (FData[Y, X] = FData[Y + 1, X + 1]) then Inc(Score, 3);

  { Rule 3: a 1:1:3:1:1 sequence with four light modules on either side costs
    40. ISO 18004 §7.8.3.1 also charges the pattern when the light run falls
    outside the symbol, so cells beyond the edge count as light. }
  for Y := 0 to FSize - 1 do
    for X := 0 to FSize - 7 do
      if FData[Y, X] and not FData[Y, X + 1] and FData[Y, X + 2] and FData[Y, X + 3]
         and FData[Y, X + 4] and not FData[Y, X + 5] and FData[Y, X + 6] then
      begin
        LightRight := True;
        for K := X + 7 to X + 10 do
          if (K < FSize) and FData[Y, K] then
            LightRight := False;
        LightLeft := True;
        for K := X - 4 to X - 1 do
          if (K >= 0) and FData[Y, K] then
            LightLeft := False;
        if LightRight or LightLeft then Inc(Score, 40);
      end;
  for X := 0 to FSize - 1 do
    for Y := 0 to FSize - 7 do
      if FData[Y, X] and not FData[Y + 1, X] and FData[Y + 2, X] and FData[Y + 3, X]
         and FData[Y + 4, X] and not FData[Y + 5, X] and FData[Y + 6, X] then
      begin
        LightBelow := True;
        for K := Y + 7 to Y + 10 do
          if (K < FSize) and FData[K, X] then
            LightBelow := False;
        LightAbove := True;
        for K := Y - 4 to Y - 1 do
          if (K >= 0) and FData[K, X] then
            LightAbove := False;
        if LightBelow or LightAbove then Inc(Score, 40);
      end;

  { Rule 4: departure from 50 percent dark modules, in steps of five percent. }
  Dark := 0;
  for Y := 0 to FSize - 1 do
    for X := 0 to FSize - 1 do
      if FData[Y, X] then Inc(Dark);
  { ISO/IEC 18004 §7.8.3.1: the deviation from 50 percent is truncated to whole
    five percent steps, so 10 points are charged per step. }
  Target := FSize * FSize;
  Inc(Score, Abs(Dark * 2 - Target) * 10 div Target * 10);

  Result := Score;
end;

function TQRCodeGenerator.Penalty: Integer;
begin
  Result := CalculatePenalty;
end;

function TQRCodeGenerator.ReadFormatBits: Integer;
var
  I, V: Integer;
begin
  { Mirror PlaceFormatInfo copy 1: bit i sits at (col 8, row i) for i<6,
    then row 8 / col 7 for the remaining bits. }
  Result := 0;
  for I := 0 to 5 do
    if FData[I, 8] then Result := Result or (1 shl I);
  if FData[7, 8] then Result := Result or (1 shl 6);
  if FData[8, 8] then Result := Result or (1 shl 7);
  if FData[8, 7] then Result := Result or (1 shl 8);
  for I := 9 to 14 do
  begin
    V := 14 - I;
    if FData[8, V] then Result := Result or (1 shl I);
  end;
end;

function TQRCodeGenerator.ReadVersionBits: Integer;
var
  I, A, B: Integer;
begin
  Result := 0;
  if FVersion < 7 then Exit;
  for I := 0 to 17 do
  begin
    A := FSize - 11 + (I mod 3);
    B := I div 3;
    if FData[B, A] then Result := Result or (1 shl I);
  end;
end;

class function TQRCodeGenerator.GetDataCodewordsForTest(const Text: string;
  ErrorLevel: TQRErrorCorrection): TBytes;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    if G.Generate(Text, ErrorLevel) then
      Result := Copy(G.FDataCodewords)
    else
      SetLength(Result, 0);
  finally
    G.Free;
  end;
end;

class function TQRCodeGenerator.GetAllCodewordsForTest(const Text: string;
  ErrorLevel: TQRErrorCorrection): TBytes;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    if G.Generate(Text, ErrorLevel) then
      Result := Copy(G.FAllCodewords)
    else
      SetLength(Result, 0);
  finally
    G.Free;
  end;
end;

class function TQRCodeGenerator.GetChosenMaskForTest(const Text: string;
  ErrorLevel: TQRErrorCorrection): Integer;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    if G.Generate(Text, ErrorLevel) then
      Result := G.FChosenMask
    else
      Result := -1;
  finally
    G.Free;
  end;
end;

class function TQRCodeGenerator.GetECBitsForTest(ErrorLevel: TQRErrorCorrection): Integer;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    G.FErrorCorrection := ErrorLevel;
    Result := G.GetECBits;
  finally
    G.Free;
  end;
end;

class function TQRCodeGenerator.GetCapacityForTest(Version: Integer;
  ErrorLevel: TQRErrorCorrection): Integer;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    G.FErrorCorrection := ErrorLevel;
    Result := G.DataCapacity(Version);
  finally
    G.Free;
  end;
end;

class function TQRCodeGenerator.GetPositionForTest(const Text: string;
  ErrorLevel: TQRErrorCorrection): Integer;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    if G.Generate(Text, ErrorLevel) then
      Result := G.Version
    else
      Result := -1;
  finally
    G.Free;
  end;
end;

function TQRCodeGenerator.ToBitmap(ModuleSize: Integer; QuietZone: Integer;
  FgColor, BgColor: TAlphaColor): TBitmap;
var
  BmpWidth, BmpHeight, X, Y, PX, PY: Integer;
  BmpData: TBitmapData;
begin
  BmpWidth := (FSize + QuietZone * 2) * ModuleSize;
  BmpHeight := BmpWidth;
  Result := TBitmap.Create(BmpWidth, BmpHeight);
  if Result.Map(TMapAccess.Write, BmpData) then
  try
    for PY := 0 to BmpHeight - 1 do
      for PX := 0 to BmpWidth - 1 do
        BmpData.SetPixel(PX, PY, BgColor);
    for Y := 0 to FSize - 1 do
      for X := 0 to FSize - 1 do
        if FData[Y, X] then
          for PY := 0 to ModuleSize - 1 do
            for PX := 0 to ModuleSize - 1 do
              BmpData.SetPixel((QuietZone + X) * ModuleSize + PX,
                (QuietZone + Y) * ModuleSize + PY, FgColor);
  finally
    Result.Unmap(BmpData);
  end;
end;

end.
