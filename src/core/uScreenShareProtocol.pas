unit uScreenShareProtocol;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Types,
  System.Math;

type
  PUInt16 = ^UInt16;
  PUInt32 = ^UInt32;
  PUInt64 = ^UInt64;

type
  TFrameType = (
    ftKeyFrame,      // 关键帧 (完整 JPEG)
    ftDeltaFrame,    // 差分帧 (仅变化区域)
    ftAudio,         // 音频数据
    ftCursor,        // 多光标数据 (归一化坐标 + 设备/昵称)
    ftControl,       // 控制消息
    ftHeartbeat      // 心跳
  );

  TControlCommand = (
    ccRequestKeyFrame,  // 请求关键帧
    ccPause,            // 暂停
    ccResume,           // 恢复
    ccSetQuality,       // 设置质量
    ccSetFrameRate,     // 设置帧率
    ccDisconnect        // 断开
  );

  { TScreenSharePacket - 屏幕共享数据包 }
  TScreenSharePacket = record
    FrameType: TFrameType;
    Timestamp: UInt64;
    SequenceNum: UInt32;
    DataSize: UInt32;
    Data: TBytes;
    
    // 差分帧专用
    RegionX, RegionY: UInt16;
    RegionW, RegionH: UInt16;
    
    function Serialize: TBytes;
    class function Deserialize(const AData: TBytes; out APacket: TScreenSharePacket): Boolean; static;
  end;

  { TPacketBuilder - 数据包构建器 }
  TPacketBuilder = class
  private
    FSequenceNum: UInt32;
    FQuality: Integer;
    FMaxPacketSize: Integer;
  public
    constructor Create;
    
    function BuildKeyFrame(const AJpegData: TBytes): TBytes;
    function BuildDeltaFrame(const AJpegData: TBytes; X, Y, W, H: Integer): TBytes;
    function BuildAudioPacket(const AAudioData: TBytes): TBytes;
    function BuildCursorPacket(const ADeviceID, ANickname: string; AXNorm, AYNorm: Single): TBytes;
    function BuildControlPacket(ACommand: TControlCommand; AValue: Integer = 0): TBytes;
    function BuildHeartbeat: TBytes;
    
    property Quality: Integer read FQuality write FQuality;
    property MaxPacketSize: Integer read FMaxPacketSize write FMaxPacketSize;
  end;

  { TPacketParser - 数据包解析器 }
  TPacketParser = class
  private
    FBuffer: TBytes;
    FBufferPos: Integer;
  public
    constructor Create;
    
    procedure AddData(const AData: TBytes);
    function TryParsePacket(out APacket: TScreenSharePacket): Boolean;
    procedure Clear;
  end;

  { TDeltaEncoder - 差分编码器 (只传输变化区域) }
  TDeltaEncoder = class
  private
    FLastFrame: TBytes;
    FLastWidth, FLastHeight: Integer;
    FBlockSize: Integer;
    FChangeThreshold: Integer;
  public
    constructor Create;
    
    function DetectChangedRegions(const ACurrentFrame: TBytes; 
      AWidth, AHeight: Integer): TArray<TRect>;
    procedure UpdateLastFrame(const AFrame: TBytes; AWidth, AHeight: Integer);
    procedure Reset;
    
    property BlockSize: Integer read FBlockSize write FBlockSize;
    property ChangeThreshold: Integer read FChangeThreshold write FChangeThreshold;
  end;

const
  PACKET_MAGIC = $4F53; // 'OS' for OmniSync
  PACKET_VERSION = 1;
  MAX_PACKET_SIZE = 1024 * 1024; // 1MB

function HostToNetwork(const AValue: UInt16): UInt16; overload;
function HostToNetwork(const AValue: UInt32): UInt32; overload;
function HostToNetwork(const AValue: UInt64): UInt64; overload;
function NetworkToHost(const AValue: UInt16): UInt16; overload;
function NetworkToHost(const AValue: UInt32): UInt32; overload;
function NetworkToHost(const AValue: UInt64): UInt64; overload;

implementation

function GetScreenShareProtocolTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function HostToNetwork(const AValue: UInt16): UInt16; overload;
begin
  Result := (AValue shr 8) or (AValue shl 8);
end;

function HostToNetwork(const AValue: UInt32): UInt32; overload;
begin
  Result := ((AValue and $FF) shl 24) or ((AValue and $FF00) shl 8) or
            ((AValue and $FF0000) shr 8) or ((AValue and $FF000000) shr 24);
end;

function HostToNetwork(const AValue: UInt64): UInt64; overload;
begin
  Result := ((AValue and $FF) shl 56) or ((AValue and $FF00) shl 40) or
            ((AValue and $FF0000) shl 24) or ((AValue and $FF000000) shl 8) or
            ((AValue and $FF00000000) shr 8) or ((AValue and $FF0000000000) shr 24) or
            ((AValue and $FF000000000000) shr 40) or ((AValue and $FF00000000000000) shr 56);
end;

function NetworkToHost(const AValue: UInt16): UInt16; overload;
begin
  Result := HostToNetwork(AValue);
end;

function NetworkToHost(const AValue: UInt32): UInt32; overload;
begin
  Result := HostToNetwork(AValue);
end;

function NetworkToHost(const AValue: UInt64): UInt64; overload;
begin
  Result := HostToNetwork(AValue);
end;

{ TScreenSharePacket }

function TScreenSharePacket.Serialize: TBytes;
var
  Header: array[0..27] of Byte;
  HeaderSize: Integer;
begin
  // 包头格式:
  // [2] Magic (0x4F53)
  // [1] Version
  // [1] FrameType
  // [8] Timestamp
  // [4] SequenceNum
  // [4] DataSize
  // [8] Region (X,Y,W,H) - 仅差分帧
  
  HeaderSize := 20;
  if FrameType = ftDeltaFrame then
    HeaderSize := 28;
  
  // Magic
  Header[0] := (PACKET_MAGIC shr 8) and $FF;
  Header[1] := PACKET_MAGIC and $FF;
  
  // Version
  Header[2] := PACKET_VERSION;
  
  // FrameType
  Header[3] := Ord(FrameType);
  
  // Timestamp (Big Endian)
  PUInt64(@Header[4])^ := HostToNetwork(Timestamp);
  
  // SequenceNum
  PUInt32(@Header[12])^ := HostToNetwork(SequenceNum);
  
  // DataSize
  PUInt32(@Header[16])^ := HostToNetwork(DataSize);
  
  // Region (差分帧)
  if FrameType = ftDeltaFrame then
  begin
    PUInt16(@Header[20])^ := HostToNetwork(RegionX);
    PUInt16(@Header[22])^ := HostToNetwork(RegionY);
    PUInt16(@Header[24])^ := HostToNetwork(RegionW);
    PUInt16(@Header[26])^ := HostToNetwork(RegionH);
  end;
  
  // 组装完整数据包
  SetLength(Result, HeaderSize + Length(Data));
  Move(Header[0], Result[0], HeaderSize);
  if Length(Data) > 0 then
    Move(Data[0], Result[HeaderSize], Length(Data));
end;

class function TScreenSharePacket.Deserialize(const AData: TBytes; 
  out APacket: TScreenSharePacket): Boolean;
var
  Magic: Word;
  Version: Byte;
  HeaderSize: Integer;
begin
  Result := False;
  
  if Length(AData) < 20 then Exit;
  
  // 检查 Magic
  Magic := PWord(@AData[0])^;
  // Magic is bytes, check bytes directly or swap
  if (AData[0] <> (PACKET_MAGIC shr 8)) or (AData[1] <> (PACKET_MAGIC and $FF)) then Exit;
  
  // 检查版本
  Version := AData[2];
  if Version <> PACKET_VERSION then Exit;
  
  // 解析头部
  APacket.FrameType := TFrameType(AData[3]);
  APacket.Timestamp := NetworkToHost(PUInt64(@AData[4])^);
  APacket.SequenceNum := NetworkToHost(PUInt32(@AData[12])^);
  APacket.DataSize := NetworkToHost(PUInt32(@AData[16])^);
  
  HeaderSize := 20;
  
  // 解析差分帧区域
  if APacket.FrameType = ftDeltaFrame then
  begin
    if Length(AData) < 28 then Exit;
    APacket.RegionX := NetworkToHost(PUInt16(@AData[20])^);
    APacket.RegionY := NetworkToHost(PUInt16(@AData[22])^);
    APacket.RegionW := NetworkToHost(PUInt16(@AData[24])^);
    APacket.RegionH := NetworkToHost(PUInt16(@AData[26])^);
    HeaderSize := 28;
  end;
  
  // 检查数据长度
  if Length(AData) < HeaderSize + Integer(APacket.DataSize) then Exit;
  
  // 复制数据
  SetLength(APacket.Data, APacket.DataSize);
  if APacket.DataSize > 0 then
    Move(AData[HeaderSize], APacket.Data[0], APacket.DataSize);
  
  Result := True;
end;

{ TPacketBuilder }

constructor TPacketBuilder.Create;
begin
  inherited;
  FSequenceNum := 0;
  FQuality := 60;
  FMaxPacketSize := MAX_PACKET_SIZE;
end;

function TPacketBuilder.BuildKeyFrame(const AJpegData: TBytes): TBytes;
var
  Packet: TScreenSharePacket;
begin
  Inc(FSequenceNum);
  
  Packet.FrameType := ftKeyFrame;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  Packet.DataSize := Length(AJpegData);
  Packet.Data := AJpegData;
  
  Result := Packet.Serialize;
end;

function TPacketBuilder.BuildDeltaFrame(const AJpegData: TBytes; 
  X, Y, W, H: Integer): TBytes;
var
  Packet: TScreenSharePacket;
begin
  Inc(FSequenceNum);
  
  Packet.FrameType := ftDeltaFrame;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  Packet.DataSize := Length(AJpegData);
  Packet.Data := AJpegData;
  Packet.RegionX := X;
  Packet.RegionY := Y;
  Packet.RegionW := W;
  Packet.RegionH := H;
  
  Result := Packet.Serialize;
end;

function TPacketBuilder.BuildAudioPacket(const AAudioData: TBytes): TBytes;
var
  Packet: TScreenSharePacket;
begin
  Inc(FSequenceNum);
  
  Packet.FrameType := ftAudio;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  Packet.DataSize := Length(AAudioData);
  Packet.Data := AAudioData;
  
  Result := Packet.Serialize;
end;

function FloatToWordNorm(const AValue: Single): Word;
var
  V: Single;
begin
  // 将 0..1 归一化为 0..65535，超出范围的值进行裁剪
  V := AValue;
  if V < 0 then
    V := 0
  else if V > 1 then
    V := 1;
  Result := Round(V * 65535);
end;

function TPacketBuilder.BuildCursorPacket(const ADeviceID, ANickname: string;
  AXNorm, AYNorm: Single): TBytes;
var
  Packet: TScreenSharePacket;
  DevBytes, NameBytes: TBytes;
  Data: TBytes;
  Offset: Integer;
  XWord, YWord: Word;
begin
  Inc(FSequenceNum);
  
  DevBytes := TEncoding.UTF8.GetBytes(ADeviceID);
  NameBytes := TEncoding.UTF8.GetBytes(ANickname);
  XWord := FloatToWordNorm(AXNorm);
  YWord := FloatToWordNorm(AYNorm);
  
  // 数据格式:
  // [2] XNorm (0..65535)
  // [2] YNorm (0..65535)
  // [1] DeviceIDLen (0..255)
  // [N] DeviceID (UTF-8)
  // [1] NickLen (0..255)
  // [M] Nickname (UTF-8)
  if Length(DevBytes) > 255 then
    SetLength(DevBytes, 255);
  if Length(NameBytes) > 255 then
    SetLength(NameBytes, 255);
  
  SetLength(Data, 2 + 2 + 1 + Length(DevBytes) + 1 + Length(NameBytes));
  
  // 写入坐标
  PUInt16(@Data[0])^ := HostToNetwork(XWord);
  PUInt16(@Data[2])^ := HostToNetwork(YWord);
  
  // 写入 DeviceID
  Offset := 4;
  Data[Offset] := Byte(Length(DevBytes));
  Inc(Offset);
  if Length(DevBytes) > 0 then
  begin
    Move(DevBytes[0], Data[Offset], Length(DevBytes));
    Inc(Offset, Length(DevBytes));
  end;
  
  // 写入昵称
  Data[Offset] := Byte(Length(NameBytes));
  Inc(Offset);
  if Length(NameBytes) > 0 then
  begin
    Move(NameBytes[0], Data[Offset], Length(NameBytes));
    Inc(Offset, Length(NameBytes));
  end;
  
  Packet.FrameType := ftCursor;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  Packet.DataSize := Length(Data);
  Packet.Data := Data;
  
  Result := Packet.Serialize;
end;

function TPacketBuilder.BuildControlPacket(ACommand: TControlCommand; 
  AValue: Integer): TBytes;
var
  Packet: TScreenSharePacket;
begin
  Inc(FSequenceNum);
  
  Packet.FrameType := ftControl;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  
  SetLength(Packet.Data, 5);
  Packet.Data[0] := Ord(ACommand);
  PInteger(@Packet.Data[1])^ := HostToNetwork(Integer(AValue));
  Packet.DataSize := 5;
  
  Result := Packet.Serialize;
end;

function TPacketBuilder.BuildHeartbeat: TBytes;
var
  Packet: TScreenSharePacket;
begin
  Packet.FrameType := ftHeartbeat;
  Packet.Timestamp := GetScreenShareProtocolTickCount;
  Packet.SequenceNum := FSequenceNum;
  Packet.DataSize := 0;
  SetLength(Packet.Data, 0);
  
  Result := Packet.Serialize;
end;

{ TPacketParser }

constructor TPacketParser.Create;
begin
  inherited;
  SetLength(FBuffer, 0);
  FBufferPos := 0;
end;

procedure TPacketParser.AddData(const AData: TBytes);
var
  OldLen: Integer;
begin
  if Length(AData) = 0 then Exit;
  OldLen := Length(FBuffer);
  SetLength(FBuffer, OldLen + Length(AData));
  Move(AData[0], FBuffer[OldLen], Length(AData));
end;

function TPacketParser.TryParsePacket(out APacket: TScreenSharePacket): Boolean;
var
  Magic: Word;
  DataSize: UInt32;
  HeaderSize, PacketSize: Integer;
  FrameType: TFrameType;
begin
  Result := False;
  
  // 需要至少 20 字节头部
  if Length(FBuffer) - FBufferPos < 20 then Exit;
  
  // 查找 Magic
  while FBufferPos < Length(FBuffer) - 1 do
  begin
    // Magic check (Big Endian)
    if (FBuffer[FBufferPos] = (PACKET_MAGIC shr 8)) and 
       (FBuffer[FBufferPos + 1] = (PACKET_MAGIC and $FF)) then
      Break;
    Inc(FBufferPos);
  end;
  
  if Length(FBuffer) - FBufferPos < 20 then Exit;
  
  // 确定头部大小
  FrameType := TFrameType(FBuffer[FBufferPos + 3]);
  if FrameType = ftDeltaFrame then
    HeaderSize := 28
  else
    HeaderSize := 20;
  
  if Length(FBuffer) - FBufferPos < HeaderSize then Exit;
  
  // 读取数据大小 (Big Endian)
  DataSize := NetworkToHost(PUInt32(@FBuffer[FBufferPos + 16])^);
  
  // 检查数据大小合法性
  if DataSize > MAX_PACKET_SIZE then
  begin
    Inc(FBufferPos, 2); // 跳过无效 Magic
    Exit;
  end;
  
  PacketSize := HeaderSize + Integer(DataSize);
  
  // 检查是否有完整数据包
  if Length(FBuffer) - FBufferPos < PacketSize then Exit;
  
  // 解析数据包
  var PacketData: TBytes;
  SetLength(PacketData, PacketSize);
  Move(FBuffer[FBufferPos], PacketData[0], PacketSize);
  
  Result := TScreenSharePacket.Deserialize(PacketData, APacket);
  
  if Result then
  begin
    Inc(FBufferPos, PacketSize);
    
    // 压缩缓冲区
    if FBufferPos > 1024 * 1024 then
    begin
      Delete(FBuffer, 0, FBufferPos);
      FBufferPos := 0;
    end;
  end
  else
    Inc(FBufferPos, 2); // 跳过无效数据
end;

procedure TPacketParser.Clear;
begin
  SetLength(FBuffer, 0);
  FBufferPos := 0;
end;

{ TDeltaEncoder }

constructor TDeltaEncoder.Create;
begin
  inherited;
  FBlockSize := 64;  // 64x64 像素块
  FChangeThreshold := 10; // 变化阈值
  SetLength(FLastFrame, 0);
  FLastWidth := 0;
  FLastHeight := 0;
end;

function TDeltaEncoder.DetectChangedRegions(const ACurrentFrame: TBytes;
  AWidth, AHeight: Integer): TArray<TRect>;
var
  Regions: TList<TRect>;
  X, Y, BX, BY: Integer;
  BlockW, BlockH: Integer;
  LastIdx, CurrIdx: Integer;
  Diff, PixelCount: Integer;
  HasChange: Boolean;
  I: Integer;
begin
  Regions := TList<TRect>.Create;
  try
    // 如果没有上一帧，返回整个屏幕
    if (Length(FLastFrame) = 0) or (FLastWidth <> AWidth) or (FLastHeight <> AHeight) then
    begin
      SetLength(Result, 1);
      Result[0] := Rect(0, 0, AWidth, AHeight);
      Exit;
    end;
    
    // 按块比较
    BY := 0;
    while BY < AHeight do
    begin
      BlockH := Min(FBlockSize, AHeight - BY);
      BX := 0;
      
      while BX < AWidth do
      begin
        BlockW := Min(FBlockSize, AWidth - BX);
        
        // 比较这个块是否变化
        Diff := 0;
        PixelCount := 0;
        HasChange := False;
        
        for Y := BY to BY + BlockH - 1 do
        begin
          for X := BX to BX + BlockW - 1 do
          begin
            // 假设 BGRA 格式，每像素 4 字节
            CurrIdx := (Y * AWidth + X) * 4;
            LastIdx := CurrIdx;
            
            if (CurrIdx + 3 < Length(ACurrentFrame)) and 
               (LastIdx + 3 < Length(FLastFrame)) then
            begin
              // 计算像素差异
              for I := 0 to 2 do
                Diff := Diff + Abs(Integer(ACurrentFrame[CurrIdx + I]) - Integer(FLastFrame[LastIdx + I]));
              Inc(PixelCount);
            end;
          end;
        end;
        
        // 判断是否变化
        if PixelCount > 0 then
          HasChange := (Diff div PixelCount) > FChangeThreshold;
        
        if HasChange then
          Regions.Add(Rect(BX, BY, BX + BlockW, BY + BlockH));
        
        Inc(BX, FBlockSize);
      end;
      
      Inc(BY, FBlockSize);
    end;
    
    // 如果变化区域太多 (>50%)，返回整个屏幕
    if Regions.Count > (AWidth div FBlockSize) * (AHeight div FBlockSize) div 2 then
    begin
      SetLength(Result, 1);
      Result[0] := Rect(0, 0, AWidth, AHeight);
    end
    else
      Result := Regions.ToArray;
  finally
    Regions.Free;
  end;
end;

procedure TDeltaEncoder.UpdateLastFrame(const AFrame: TBytes; AWidth, AHeight: Integer);
begin
  FLastFrame := Copy(AFrame);
  FLastWidth := AWidth;
  FLastHeight := AHeight;
end;

procedure TDeltaEncoder.Reset;
begin
  SetLength(FLastFrame, 0);
  FLastWidth := 0;
  FLastHeight := 0;
end;

end.
