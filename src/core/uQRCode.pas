{ ============================================================================
  uQRCode - Simple QR Code Generator for OmniSync
  
  Description: Pure Delphi QR Code encoding implementation.
               Based on ZXing QR code encoding algorithm.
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
  /// Simple QR Code Generator
  /// </summary>
  TQRCodeGenerator = class
  private
    FData: TQRCodeData;
    FSize: Integer;
    FVersion: Integer;
    FErrorCorrection: TQRErrorCorrection;
    
    procedure GenerateQRCode(const Text: string);
    function GetModuleSize: Integer;
    function GetModule(X, Y: Integer): Boolean;
    procedure SetModule(X, Y: Integer; Value: Boolean);
    
    // QR Code encoding steps
    procedure EncodeData(const Text: string; out Bits: TBits);
    procedure PlaceFinderPatterns;
    procedure PlaceAlignmentPatterns;
    procedure PlaceTimingPatterns;
    procedure PlaceFormatInfo;
    procedure PlaceVersionInfo;
    procedure PlaceDataBits(const DataBits: TBits);
    procedure ApplyBestMask;
    function CalculatePenalty: Integer;
    
    // Helper functions
    function GetVersionForLength(DataLen: Integer): Integer;
    function GetDataCapacity(Version: Integer): Integer;
    function GetSizeForVersion(Version: Integer): Integer;
    function GetECLevel: Integer;
    
  public
    constructor Create;
    destructor Destroy; override;
    
    /// <summary>
    /// Generate QR code from text
    /// </summary>
    function Generate(const Text: string; ErrorLevel: TQRErrorCorrection = qrMedium): Boolean;
    
    /// <summary>
    /// Render QR code to bitmap
    /// </summary>
    function ToBitmap(ModuleSize: Integer = 10; QuietZone: Integer = 4;
      FgColor: TAlphaColor = TAlphaColorRec.Black;
      BgColor: TAlphaColor = TAlphaColorRec.White): TBitmap;
    
    /// <summary>
    /// QR code size (modules)
    /// </summary>
    property Size: Integer read FSize;
    
    /// <summary>
    /// QR code version (1-40)
    /// </summary>
    property Version: Integer read FVersion;
    
    /// <summary>
    /// Get module value at position
    /// </summary>
    property Modules[X, Y: Integer]: Boolean read GetModule write SetModule;
  end;

implementation

const
  // Format info bits for each error correction level and mask pattern
  FORMAT_INFO: array[0..3, 0..7] of Integer = (
    ($77C4, $72F3, $7DAA, $789D, $662F, $6318, $6C41, $6976),  // L
    ($5412, $5125, $5E7C, $5B4B, $45F9, $40CE, $4F97, $4AA0),  // M
    ($355F, $3068, $3F31, $3A06, $24B4, $2183, $2EDA, $2BED),  // Q
    ($1689, $13BE, $1CE7, $19D0, $0762, $0255, $0D0C, $083B)   // H
  );
  
  // Version info for versions 7-40
  VERSION_INFO: array[7..40] of Integer = (
    $07C94, $085BC, $09A99, $0A4D3, $0BBF6, $0C762, $0D847, $0E60D,
    $0F928, $10B78, $1145D, $12A17, $13532, $149A6, $15683, $168C9,
    $177EC, $18EC4, $191E1, $1AFAB, $1B08E, $1CC1A, $1D33F, $1ED75,
    $1F250, $209D5, $216F0, $228BA, $2379F, $24B0B, $2542E, $26A64,
    $27541, $28C69
  );
  
  // Alignment pattern positions
  ALIGNMENT_POSITIONS: array[2..40] of array[0..6] of Integer = (
    (6, 18, 0, 0, 0, 0, 0),
    (6, 22, 0, 0, 0, 0, 0),
    (6, 26, 0, 0, 0, 0, 0),
    (6, 30, 0, 0, 0, 0, 0),
    (6, 34, 0, 0, 0, 0, 0),
    (6, 22, 38, 0, 0, 0, 0),
    (6, 24, 42, 0, 0, 0, 0),
    (6, 26, 46, 0, 0, 0, 0),
    (6, 28, 50, 0, 0, 0, 0),
    (6, 30, 54, 0, 0, 0, 0),
    (6, 32, 58, 0, 0, 0, 0),
    (6, 34, 62, 0, 0, 0, 0),
    (6, 26, 46, 66, 0, 0, 0),
    (6, 26, 48, 70, 0, 0, 0),
    (6, 26, 50, 74, 0, 0, 0),
    (6, 30, 54, 78, 0, 0, 0),
    (6, 30, 56, 82, 0, 0, 0),
    (6, 30, 58, 86, 0, 0, 0),
    (6, 34, 62, 90, 0, 0, 0),
    (6, 28, 50, 72, 94, 0, 0),
    (6, 26, 50, 74, 98, 0, 0),
    (6, 30, 54, 78, 102, 0, 0),
    (6, 28, 54, 80, 106, 0, 0),
    (6, 32, 58, 84, 110, 0, 0),
    (6, 30, 58, 86, 114, 0, 0),
    (6, 34, 62, 90, 118, 0, 0),
    (6, 26, 50, 74, 98, 122, 0),
    (6, 30, 54, 78, 102, 126, 0),
    (6, 26, 52, 78, 104, 130, 0),
    (6, 30, 56, 82, 108, 134, 0),
    (6, 34, 60, 86, 112, 138, 0),
    (6, 30, 58, 86, 114, 142, 0),
    (6, 34, 62, 90, 118, 146, 0),
    (6, 30, 54, 78, 102, 126, 150),
    (6, 24, 50, 76, 102, 128, 154),
    (6, 28, 54, 80, 106, 132, 158),
    (6, 32, 58, 84, 110, 136, 162),
    (6, 26, 54, 82, 110, 138, 166),
    (6, 30, 58, 86, 114, 142, 170)
  );

{ TQRCodeGenerator }

constructor TQRCodeGenerator.Create;
begin
  inherited Create;
  FSize := 0;
  FVersion := 0;
  FErrorCorrection := qrMedium;
end;

destructor TQRCodeGenerator.Destroy;
begin
  SetLength(FData, 0);
  inherited;
end;

function TQRCodeGenerator.GetSizeForVersion(Version: Integer): Integer;
begin
  Result := 17 + Version * 4;
end;

function TQRCodeGenerator.GetECLevel: Integer;
begin
  case FErrorCorrection of
    qrLow: Result := 0;
    qrMedium: Result := 1;
    qrQuartile: Result := 2;
    qrHigh: Result := 3;
  else
    Result := 1;
  end;
end;

function TQRCodeGenerator.GetDataCapacity(Version: Integer): Integer;
const
  // Data capacity in bytes for Version 1-10 at Medium EC level
  CAPACITY: array[1..10] of Integer = (
    14, 26, 42, 62, 84, 106, 122, 152, 180, 213
  );
begin
  if (Version >= 1) and (Version <= 10) then
    Result := CAPACITY[Version]
  else if Version > 10 then
    Result := CAPACITY[10] + (Version - 10) * 40  // Approximate
  else
    Result := 14;
end;

function TQRCodeGenerator.GetVersionForLength(DataLen: Integer): Integer;
var
  V: Integer;
begin
  // Find minimum version that can hold the data
  for V := 1 to 40 do
  begin
    if GetDataCapacity(V) >= DataLen then
    begin
      Result := V;
      Exit;
    end;
  end;
  Result := 40;  // Max version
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

function TQRCodeGenerator.Generate(const Text: string; ErrorLevel: TQRErrorCorrection): Boolean;
begin
  Result := False;
  try
    FErrorCorrection := ErrorLevel;
    GenerateQRCode(Text);
    Result := FSize > 0;
  except
    Result := False;
  end;
end;

procedure TQRCodeGenerator.GenerateQRCode(const Text: string);
var
  DataBits: TBits;
  DataLen: Integer;
begin
  // Calculate required version
  DataLen := Length(Text) + 3;  // Text + mode indicator + length + terminator
  FVersion := GetVersionForLength(DataLen);
  FSize := GetSizeForVersion(FVersion);
  
  // Initialize data array
  SetLength(FData, FSize);
  for var I := 0 to FSize - 1 do
  begin
    SetLength(FData[I], FSize);
    for var J := 0 to FSize - 1 do
      FData[I, J] := False;
  end;
  
  // Encode data
  DataBits := TBits.Create;
  try
    EncodeData(Text, DataBits);
    
    // Place patterns
    PlaceFinderPatterns;
    PlaceTimingPatterns;
    if FVersion >= 2 then
      PlaceAlignmentPatterns;
    PlaceFormatInfo;
    if FVersion >= 7 then
      PlaceVersionInfo;
    
    // Place data
    PlaceDataBits(DataBits);
    
    // Apply mask
    ApplyBestMask;
  finally
    DataBits.Free;
  end;
end;

procedure TQRCodeGenerator.EncodeData(const Text: string; out Bits: TBits);
var
  I: Integer;
  B: Byte;
begin
  Bits := TBits.Create;
  Bits.Size := 0;
  
  // Mode indicator: Byte mode (0100)
  for I := 3 downto 0 do
    Bits[Bits.Size] := ((4 shr I) and 1) = 1;
  
  // Character count indicator (8 bits for version 1-9, 16 for 10+)
  if FVersion <= 9 then
  begin
    for I := 7 downto 0 do
      Bits[Bits.Size] := ((Length(Text) shr I) and 1) = 1;
  end
  else
  begin
    for I := 15 downto 0 do
      Bits[Bits.Size] := ((Length(Text) shr I) and 1) = 1;
  end;
  
  // Data
  for I := 1 to Length(Text) do
  begin
    B := Ord(Text[I]);
    for var J := 7 downto 0 do
      Bits[Bits.Size] := ((B shr J) and 1) = 1;
  end;
  
  // Terminator (up to 4 zeros)
  for I := 1 to Min(4, GetDataCapacity(FVersion) * 8 - Bits.Size) do
    Bits[Bits.Size] := False;
  
  // Pad to byte boundary
  while (Bits.Size mod 8) <> 0 do
    Bits[Bits.Size] := False;
  
  // Pad bytes (alternating 236, 17)
  I := 0;
  while Bits.Size < GetDataCapacity(FVersion) * 8 do
  begin
    if (I mod 2) = 0 then
      B := 236
    else
      B := 17;
    for var J := 7 downto 0 do
      Bits[Bits.Size] := ((B shr J) and 1) = 1;
    Inc(I);
  end;
end;

procedure TQRCodeGenerator.PlaceFinderPatterns;
  
  procedure PlaceFinderAt(CX, CY: Integer);
  var
    X, Y: Integer;
  begin
    for Y := -4 to 4 do
      for X := -4 to 4 do
      begin
        if (CX + X < 0) or (CX + X >= FSize) or
           (CY + Y < 0) or (CY + Y >= FSize) then
          Continue;
           
        // Finder pattern: 7x7 with separators
        if (Abs(X) = 4) or (Abs(Y) = 4) then
          FData[CY + Y, CX + X] := False  // Separator
        else if (Abs(X) = 3) or (Abs(Y) = 3) then
          FData[CY + Y, CX + X] := True   // Outer black
        else if (Abs(X) = 2) or (Abs(Y) = 2) then
          FData[CY + Y, CX + X] := False  // White ring
        else
          FData[CY + Y, CX + X] := True;  // Inner 3x3 black
      end;
  end;
  
begin
  PlaceFinderAt(3, 3);            // Top-left
  PlaceFinderAt(FSize - 4, 3);    // Top-right
  PlaceFinderAt(3, FSize - 4);    // Bottom-left
end;

procedure TQRCodeGenerator.PlaceTimingPatterns;
var
  I: Integer;
begin
  for I := 8 to FSize - 9 do
  begin
    FData[6, I] := (I mod 2) = 0;  // Horizontal
    FData[I, 6] := (I mod 2) = 0;  // Vertical
  end;
end;

procedure TQRCodeGenerator.PlaceAlignmentPatterns;
var
  Positions: array of Integer;
  I, J, CX, CY, X, Y: Integer;
  Count: Integer;
begin
  if FVersion < 2 then Exit;
  
  // Get alignment positions for this version
  Count := 0;
  for I := 0 to 6 do
  begin
    if ALIGNMENT_POSITIONS[FVersion, I] = 0 then Break;
    Inc(Count);
  end;
  
  SetLength(Positions, Count);
  for I := 0 to Count - 1 do
    Positions[I] := ALIGNMENT_POSITIONS[FVersion, I];
  
  // Place alignment patterns
  for I := 0 to Count - 1 do
    for J := 0 to Count - 1 do
    begin
      CX := Positions[I];
      CY := Positions[J];
      
      // Skip if overlapping with finder patterns
      if ((CX <= 8) and (CY <= 8)) or
         ((CX <= 8) and (CY >= FSize - 9)) or
         ((CX >= FSize - 9) and (CY <= 8)) then
        Continue;
      
      // Place 5x5 alignment pattern
      for Y := -2 to 2 do
        for X := -2 to 2 do
        begin
          if (Abs(X) = 2) or (Abs(Y) = 2) then
            FData[CY + Y, CX + X] := True
          else if (X = 0) and (Y = 0) then
            FData[CY + Y, CX + X] := True
          else
            FData[CY + Y, CX + X] := False;
        end;
    end;
end;

procedure TQRCodeGenerator.PlaceFormatInfo;
var
  FormatBits: Integer;
  I: Integer;
begin
  // Get format info for EC level 1 (Medium) and mask 0
  FormatBits := FORMAT_INFO[GetECLevel, 0];
  
  // Place format info around finder patterns
  // Top-left finder (horizontal)
  for I := 0 to 5 do
    FData[8, I] := ((FormatBits shr (14 - I)) and 1) = 1;
  FData[8, 7] := ((FormatBits shr 8) and 1) = 1;
  FData[8, 8] := ((FormatBits shr 7) and 1) = 1;
  FData[7, 8] := ((FormatBits shr 6) and 1) = 1;
  
  // Top-left finder (vertical)
  for I := 0 to 5 do
    FData[I, 8] := ((FormatBits shr I) and 1) = 1;
  
  // Bottom-left finder (vertical)
  for I := 0 to 6 do
    FData[FSize - 1 - I, 8] := ((FormatBits shr (14 - I)) and 1) = 1;
  
  // Top-right finder (horizontal)
  for I := 0 to 7 do
    FData[8, FSize - 8 + I] := ((FormatBits shr I) and 1) = 1;
  
  // Dark module
  FData[FSize - 8, 8] := True;
end;

procedure TQRCodeGenerator.PlaceVersionInfo;
var
  VersionBits: Integer;
  I, J: Integer;
begin
  if FVersion < 7 then Exit;
  
  VersionBits := VERSION_INFO[FVersion];
  
  // Place version info (bottom-left and top-right)
  for I := 0 to 5 do
    for J := 0 to 2 do
    begin
      FData[FSize - 11 + J, I] := ((VersionBits shr (I * 3 + J)) and 1) = 1;
      FData[I, FSize - 11 + J] := ((VersionBits shr (I * 3 + J)) and 1) = 1;
    end;
end;

procedure TQRCodeGenerator.PlaceDataBits(const DataBits: TBits);
var
  X, Y, BitIndex: Integer;
  Upward: Boolean;
  
  function IsReserved(AX, AY: Integer): Boolean;
  begin
    // Check if position is reserved for patterns
    Result := False;
    
    // Finder patterns + separators
    if ((AX <= 8) and (AY <= 8)) or
       ((AX <= 8) and (AY >= FSize - 8)) or
       ((AX >= FSize - 8) and (AY <= 8)) then
      Result := True;
    
    // Timing patterns
    if (AX = 6) or (AY = 6) then
      Result := True;
    
    // Version info areas
    if FVersion >= 7 then
    begin
      if ((AX < 6) and (AY >= FSize - 11)) or
         ((AY < 6) and (AX >= FSize - 11)) then
        Result := True;
    end;
  end;
  
begin
  BitIndex := 0;
  Upward := True;
  X := FSize - 1;
  
  while X >= 0 do
  begin
    // Skip timing pattern column
    if X = 6 then
      Dec(X);
    
    if Upward then
    begin
      for Y := FSize - 1 downto 0 do
      begin
        if not IsReserved(X, Y) and (BitIndex < DataBits.Size) then
        begin
          FData[Y, X] := DataBits[BitIndex];
          Inc(BitIndex);
        end;
        if (X > 0) and not IsReserved(X - 1, Y) and (BitIndex < DataBits.Size) then
        begin
          FData[Y, X - 1] := DataBits[BitIndex];
          Inc(BitIndex);
        end;
      end;
    end
    else
    begin
      for Y := 0 to FSize - 1 do
      begin
        if not IsReserved(X, Y) and (BitIndex < DataBits.Size) then
        begin
          FData[Y, X] := DataBits[BitIndex];
          Inc(BitIndex);
        end;
        if (X > 0) and not IsReserved(X - 1, Y) and (BitIndex < DataBits.Size) then
        begin
          FData[Y, X - 1] := DataBits[BitIndex];
          Inc(BitIndex);
        end;
      end;
    end;
    
    Upward := not Upward;
    Dec(X, 2);
  end;
end;

procedure TQRCodeGenerator.ApplyBestMask;
var
  X, Y: Integer;
begin
  // Apply mask pattern 0 (simplest: (i + j) mod 2 == 0)
  for Y := 0 to FSize - 1 do
    for X := 0 to FSize - 1 do
    begin
      // Only mask data area (not function patterns)
      // For simplicity, we apply a simple XOR mask
      if ((X + Y) mod 2 = 0) then
      begin
        // Check if not in reserved area
        if not (((X <= 8) and (Y <= 8)) or
                ((X <= 8) and (Y >= FSize - 8)) or
                ((X >= FSize - 8) and (Y <= 8)) or
                (X = 6) or (Y = 6)) then
          FData[Y, X] := not FData[Y, X];
      end;
    end;
end;

function TQRCodeGenerator.CalculatePenalty: Integer;
begin
  // Simplified penalty calculation
  Result := 0;
end;

function TQRCodeGenerator.ToBitmap(ModuleSize: Integer; QuietZone: Integer;
  FgColor, BgColor: TAlphaColor): TBitmap;
var
  BmpWidth, BmpHeight: Integer;
  X, Y, PX, PY: Integer;
  BmpData: TBitmapData;
begin
  BmpWidth := (FSize + QuietZone * 2) * ModuleSize;
  BmpHeight := BmpWidth;
  
  Result := TBitmap.Create(BmpWidth, BmpHeight);
  
  if Result.Map(TMapAccess.Write, BmpData) then
  try
    // Fill background
    for PY := 0 to BmpHeight - 1 do
      for PX := 0 to BmpWidth - 1 do
        BmpData.SetPixel(PX, PY, BgColor);
    
    // Draw modules
    for Y := 0 to FSize - 1 do
      for X := 0 to FSize - 1 do
      begin
        if FData[Y, X] then
        begin
          for PY := 0 to ModuleSize - 1 do
            for PX := 0 to ModuleSize - 1 do
              BmpData.SetPixel(
                (QuietZone + X) * ModuleSize + PX,
                (QuietZone + Y) * ModuleSize + PY,
                FgColor);
        end;
      end;
  finally
    Result.Unmap(BmpData);
  end;
end;

end.
