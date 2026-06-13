unit uTCPTransfer;

{*******************************************************************************
  DeepSync - TCP Chunked File Transfer
  
  实现分块文件传输：
  - 64KB 分块传输
  - CRC32 校验
  - 断点续传
  - ZLIB 压缩
  
  使用 Indy TCP 组件
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.ZLib, System.Hash, System.IOUtils, System.Math,
  IdTCPClient, IdTCPServer, IdContext, IdGlobal, IdIOHandler,
  uTransferProtocol;

type
  // 传输任务信息
  TTransferTask = class
  private
    FTransferID: TGUID;
    FFileName: string;
    FFilePath: string;
    FFileSize: Int64;
    FTotalChunks: UInt32;
    FCurrentChunk: UInt32;
    FBytesTransferred: Int64;
    FState: TTransferState;
    FUseCompression: Boolean;
    FChunkSize: UInt32;
    FStartTime: TDateTime;
    FLastActivityTime: TDateTime;
    FErrorMessage: string;
    FTempFilePath: string;     // 接收时的临时文件
    FFileStream: TFileStream;
    FLock: TCriticalSection;
  public
    constructor Create;
    destructor Destroy; override;
    
    property TransferID: TGUID read FTransferID write FTransferID;
    property FileName: string read FFileName write FFileName;
    property FilePath: string read FFilePath write FFilePath;
    property FileSize: Int64 read FFileSize write FFileSize;
    property TotalChunks: UInt32 read FTotalChunks write FTotalChunks;
    property CurrentChunk: UInt32 read FCurrentChunk write FCurrentChunk;
    property BytesTransferred: Int64 read FBytesTransferred write FBytesTransferred;
    property State: TTransferState read FState write FState;
    property UseCompression: Boolean read FUseCompression write FUseCompression;
    property ChunkSize: UInt32 read FChunkSize write FChunkSize;
    property StartTime: TDateTime read FStartTime write FStartTime;
    property LastActivityTime: TDateTime read FLastActivityTime write FLastActivityTime;
    property ErrorMessage: string read FErrorMessage write FErrorMessage;
    property TempFilePath: string read FTempFilePath write FTempFilePath;
    property FileStream: TFileStream read FFileStream write FFileStream;
    property Lock: TCriticalSection read FLock;
  end;

  // TCP 文件发送器
  TTCPFileSender = class
  private
    FClient: TIdTCPClient;
    FTask: TTransferTask;
    FOnProgress: TTransferProgressEvent;
    FOnStateChange: TTransferStateChangeEvent;
    FOnError: TTransferErrorEvent;
    FCancelled: Boolean;
    FDeviceID: string;
    FDeviceName: string;
    
    procedure SetState(AState: TTransferState);
    procedure DoProgress;
    procedure DoError(ACode: Integer; const AMessage: string);
    function SendPacket(AType: TTransferPacketType; const AData: TBytes): Boolean;
    function ReceivePacket(out AType: TTransferPacketType; out AData: TBytes; ATimeout: Integer = READ_TIMEOUT_MS): Boolean;
    function DoHandshake: Boolean;
    function SendFileHeader: Boolean;
    function SendChunk(AChunkIndex: UInt32): Boolean;
    function WaitForChunkAck(AChunkIndex: UInt32): Boolean;
    function CompressChunk(const AData: TBytes): TBytes;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Connect(const AHost: string; APort: Word): Boolean;
    procedure Disconnect;
    function SendFile(const AFilePath: string): Boolean;
    function ResumeFromChunk(AChunkIndex: UInt32): Boolean;
    procedure Cancel;
    
    property DeviceID: string read FDeviceID write FDeviceID;
    property DeviceName: string read FDeviceName write FDeviceName;
    property Task: TTransferTask read FTask;
    property OnProgress: TTransferProgressEvent read FOnProgress write FOnProgress;
    property OnStateChange: TTransferStateChangeEvent read FOnStateChange write FOnStateChange;
    property OnError: TTransferErrorEvent read FOnError write FOnError;
  end;

  // TCP 文件接收器
  TTCPFileReceiver = class
  private
    FServer: TIdTCPServer;
    FTasks: TObjectDictionary<TGUID, TTransferTask>;
    FTasksLock: TCriticalSection;
    FOnProgress: TTransferProgressEvent;
    FOnStateChange: TTransferStateChangeEvent;
    FOnError: TTransferErrorEvent;
    FOnFileReceived: TNotifyEvent;
    FSaveDirectory: string;
    FDeviceID: string;
    FDeviceName: string;
    FPort: Word;
    
    procedure ServerConnect(AContext: TIdContext);
    procedure ServerDisconnect(AContext: TIdContext);
    procedure ServerExecute(AContext: TIdContext);
    procedure HandleHandshake(AContext: TIdContext; const AData: TBytes);
    procedure HandleFileHeader(AContext: TIdContext; const AData: TBytes);
    procedure HandleFileChunk(AContext: TIdContext; const AData: TBytes);
    procedure HandleFileResume(AContext: TIdContext; const AData: TBytes);
    procedure HandleFileComplete(AContext: TIdContext; const AData: TBytes);
    function SendPacket(AContext: TIdContext; AType: TTransferPacketType; const AData: TBytes): Boolean;
    function DecompressChunk(const AData: TBytes; AUncompressedSize: UInt32): TBytes;
    procedure DoProgress(ATask: TTransferTask);
    procedure DoError(ATask: TTransferTask; ACode: Integer; const AMessage: string);
  public
    constructor Create;
    destructor Destroy; override;
    
    function Start(APort: Word): Boolean;
    procedure Stop;
    function GetTask(const ATransferID: TGUID): TTransferTask;
    function GetPendingResumeInfo(const ATransferID: TGUID): TFileResumeData;
    
    property Port: Word read FPort;
    property SaveDirectory: string read FSaveDirectory write FSaveDirectory;
    property DeviceID: string read FDeviceID write FDeviceID;
    property DeviceName: string read FDeviceName write FDeviceName;
    property OnProgress: TTransferProgressEvent read FOnProgress write FOnProgress;
    property OnStateChange: TTransferStateChangeEvent read FOnStateChange write FOnStateChange;
    property OnError: TTransferErrorEvent read FOnError write FOnError;
    property OnFileReceived: TNotifyEvent read FOnFileReceived write FOnFileReceived;
  end;

implementation

uses
  DeepBase.i18n, uStoragePaths;

{ TTransferTask }

constructor TTransferTask.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FChunkSize := DEFAULT_CHUNK_SIZE;
  FState := tsIdle;
  FTransferID := GenerateTransferID;
end;

destructor TTransferTask.Destroy;
begin
  if Assigned(FFileStream) then
    FreeAndNil(FFileStream);
  FLock.Free;
  inherited;
end;

{ TTCPFileSender }

constructor TTCPFileSender.Create;
begin
  inherited;
  FClient := TIdTCPClient.Create(nil);
  FClient.ConnectTimeout := CONNECT_TIMEOUT_MS;
  FClient.ReadTimeout := READ_TIMEOUT_MS;
  FTask := TTransferTask.Create;
  FCancelled := False;
end;

destructor TTCPFileSender.Destroy;
begin
  Disconnect;
  FTask.Free;
  FClient.Free;
  inherited;
end;

procedure TTCPFileSender.SetState(AState: TTransferState);
var
  OldState: TTransferState;
begin
  FTask.Lock.Enter;
  try
    OldState := FTask.State;
    FTask.State := AState;
  finally
    FTask.Lock.Leave;
  end;
  
  if Assigned(FOnStateChange) then
    FOnStateChange(Self, FTask.TransferID, OldState, AState);
end;

procedure TTCPFileSender.DoProgress;
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, FTask.TransferID, FTask.BytesTransferred, FTask.FileSize,
      FTask.CurrentChunk, FTask.TotalChunks);
end;

procedure TTCPFileSender.DoError(ACode: Integer; const AMessage: string);
begin
  FTask.ErrorMessage := AMessage;
  SetState(tsError);
  if Assigned(FOnError) then
    FOnError(Self, FTask.TransferID, ACode, AMessage);
end;

function TTCPFileSender.SendPacket(AType: TTransferPacketType; const AData: TBytes): Boolean;
var
  Header: TTransferPacketHeader;
  Buffer: TBytes;
begin
  Result := False;
  if not FClient.Connected then Exit;
  
  try
    if Length(AData) > MAX_TRANSFER_PAYLOAD then
    begin
      DoError(5, 'Payload too large');
      Exit;
    end;
    
    Header.Magic := TRANSFER_MAGIC;
    Header.Version := TRANSFER_PROTOCOL_VERSION;
    Header.PacketType := Ord(AType);
    Header.Flags := 0;
    Header.PayloadSize := Length(AData);
    Header.Checksum := CalcCRC32(AData);
    
    SetLength(Buffer, SizeOf(Header) + Length(AData));
    Move(Header, Buffer[0], SizeOf(Header));
    if Length(AData) > 0 then
      Move(AData[0], Buffer[SizeOf(Header)], Length(AData));
    
    FClient.IOHandler.Write(TIdBytes(Buffer), Length(Buffer));
    Result := True;
  except
    on E: Exception do
      DoError(1, 'Send packet failed: ' + E.Message);
  end;
end;

function TTCPFileSender.ReceivePacket(out AType: TTransferPacketType; out AData: TBytes; 
  ATimeout: Integer): Boolean;
var
  Header: TTransferPacketHeader;
  HeaderBytes: TIdBytes;
  DataBytes: TIdBytes;
  RecvCRC: UInt32;
begin
  Result := False;
  AType := tptError;
  SetLength(AData, 0);
  
  if not FClient.Connected then Exit;
  
  try
    FClient.IOHandler.ReadTimeout := ATimeout;
    
    // 读取包头
    SetLength(HeaderBytes, SizeOf(Header));
    FClient.IOHandler.ReadBytes(HeaderBytes, SizeOf(Header), False);
    Move(HeaderBytes[0], Header, SizeOf(Header));
    
    // 验证魔数
    if Header.Magic <> TRANSFER_MAGIC then
    begin
      DoError(2, 'Invalid packet magic');
      Exit;
    end;
    
    // 校验 payload 大小
    if Header.PayloadSize > MAX_TRANSFER_PAYLOAD then
    begin
      DoError(5, 'Payload too large');
      Exit;
    end;
    
    // 读取数据
    if Header.PayloadSize > 0 then
    begin
      SetLength(DataBytes, Header.PayloadSize);
      FClient.IOHandler.ReadBytes(DataBytes, Header.PayloadSize, False);
      
      // 验证校验和
      RecvCRC := CalcCRC32(@DataBytes[0], Length(DataBytes));
      if RecvCRC <> Header.Checksum then
      begin
        DoError(3, 'Checksum mismatch');
        Exit;
      end;
      
      SetLength(AData, Length(DataBytes));
      Move(DataBytes[0], AData[0], Length(DataBytes));
    end;
    
    AType := TTransferPacketType(Header.PacketType);
    Result := True;
  except
    on E: Exception do
      DoError(4, 'Receive packet failed: ' + E.Message);
  end;
end;

function TTCPFileSender.Connect(const AHost: string; APort: Word): Boolean;
begin
  Result := False;
  try
    SetState(tsConnecting);
    FClient.Host := AHost;
    FClient.Port := APort;
    FClient.Connect;
    Result := FClient.Connected;
    
    if Result then
      Result := DoHandshake;
      
    if not Result then
      SetState(tsError);
  except
    on E: Exception do
    begin
      DoError(10, 'Connect failed: ' + E.Message);
      Result := False;
    end;
  end;
end;

procedure TTCPFileSender.Disconnect;
begin
  if FClient.Connected then
    FClient.Disconnect;
end;

function TTCPFileSender.DoHandshake: Boolean;
var
  HandshakeData: THandshakeData;
  SendData, RecvData: TBytes;
  RecvType: TTransferPacketType;
begin
  Result := False;
  SetState(tsHandshaking);
  
  // 准备握手数据
  FillChar(HandshakeData, SizeOf(HandshakeData), 0);
  HandshakeData.ProtocolVersion := TRANSFER_PROTOCOL_VERSION;
  StrPLCopy(HandshakeData.DeviceID, AnsiString(FDeviceID), 31);
  StrPLCopy(HandshakeData.DeviceName, AnsiString(FDeviceName), 63);
  HandshakeData.Capabilities := 1; // 支持压缩
  
  SetLength(SendData, SizeOf(HandshakeData));
  Move(HandshakeData, SendData[0], SizeOf(HandshakeData));
  
  if not SendPacket(tptHandshake, SendData) then Exit;
  if not ReceivePacket(RecvType, RecvData) then Exit;
  
  Result := (RecvType = tptHandshakeAck);
end;

function TTCPFileSender.SendFileHeader: Boolean;
var
  HeaderData: TFileHeaderData;
  SendData, RecvData: TBytes;
  RecvType: TTransferPacketType;
  TransferIDBytes: TBytes;
begin
  Result := False;
  SetState(tsSendingHeader);
  
  // 准备文件头
  FillChar(HeaderData, SizeOf(HeaderData), 0);
  TransferIDBytes := GUIDToTransferID(FTask.TransferID);
  Move(TransferIDBytes[0], HeaderData.TransferID[0], 16);
  HeaderData.FileSize := FTask.FileSize;
  StrPLCopy(HeaderData.FileName, FTask.FileName, MAX_FILENAME_LENGTH - 1);
  HeaderData.ChunkSize := FTask.ChunkSize;
  HeaderData.TotalChunks := FTask.TotalChunks;
  if FTask.UseCompression then
    HeaderData.Compression := Ord(ctZLib)
  else
    HeaderData.Compression := Ord(ctNone);
  
  SetLength(SendData, SizeOf(HeaderData));
  Move(HeaderData, SendData[0], SizeOf(HeaderData));
  
  if not SendPacket(tptFileHeader, SendData) then Exit;
  if not ReceivePacket(RecvType, RecvData) then Exit;
  
  Result := (RecvType = tptFileHeaderAck);
end;

function TTCPFileSender.CompressChunk(const AData: TBytes): TBytes;
var
  Compressed: TBytes;
  CompStream: TMemoryStream;
  ZStream: TZCompressionStream;
begin
  if not FTask.UseCompression or (Length(AData) < 100) then
    Exit(AData);
    
  CompStream := TMemoryStream.Create;
  try
    ZStream := TZCompressionStream.Create(clDefault, CompStream);
    try
      ZStream.WriteBuffer(AData[0], Length(AData));
    finally
      ZStream.Free;
    end;
    
    // 只有压缩后更小才使用压缩
    if CompStream.Size < Length(AData) then
    begin
      SetLength(Compressed, CompStream.Size);
      CompStream.Position := 0;
      CompStream.ReadBuffer(Compressed[0], CompStream.Size);
      Result := Compressed;
    end
    else
      Result := AData;
  finally
    CompStream.Free;
  end;
end;

function TTCPFileSender.SendChunk(AChunkIndex: UInt32): Boolean;
var
  ChunkHeader: TFileChunkHeader;
  ChunkData, CompressedData, SendData: TBytes;
  FileStream: TFileStream;
  Offset: Int64;
  BytesToRead: Integer;
  TransferIDBytes: TBytes;
begin
  Result := False;
  
  FileStream := TFileStream.Create(FTask.FilePath, fmOpenRead or fmShareDenyNone);
  try
    // 计算偏移和读取大小
    Offset := Int64(AChunkIndex) * FTask.ChunkSize;
    BytesToRead := Min(FTask.ChunkSize, FTask.FileSize - Offset);
    
    if BytesToRead <= 0 then Exit;
    
    // 读取分块数据
    FileStream.Position := Offset;
    SetLength(ChunkData, BytesToRead);
    FileStream.ReadBuffer(ChunkData[0], BytesToRead);
    
    // 压缩(如果启用)
    CompressedData := CompressChunk(ChunkData);
    
    // 准备分块头
    FillChar(ChunkHeader, SizeOf(ChunkHeader), 0);
    TransferIDBytes := GUIDToTransferID(FTask.TransferID);
    Move(TransferIDBytes[0], ChunkHeader.TransferID[0], 16);
    ChunkHeader.ChunkIndex := AChunkIndex;
    ChunkHeader.ChunkOffset := Offset;
    ChunkHeader.ChunkSize := Length(CompressedData);
    ChunkHeader.UncompressedSize := Length(ChunkData);
    ChunkHeader.Checksum := CalcCRC32(CompressedData);
    
    // 组装发送数据: 分块头 + 分块数据
    SetLength(SendData, SizeOf(ChunkHeader) + Length(CompressedData));
    Move(ChunkHeader, SendData[0], SizeOf(ChunkHeader));
    Move(CompressedData[0], SendData[SizeOf(ChunkHeader)], Length(CompressedData));
    
    Result := SendPacket(tptFileChunk, SendData);
  finally
    FileStream.Free;
  end;
end;

function TTCPFileSender.WaitForChunkAck(AChunkIndex: UInt32): Boolean;
var
  RecvType: TTransferPacketType;
  RecvData: TBytes;
  AckData: TFileChunkAck;
begin
  Result := False;
  
  if not ReceivePacket(RecvType, RecvData) then Exit;
  if RecvType <> tptFileChunkAck then Exit;
  if Length(RecvData) < SizeOf(AckData) then Exit;
  
  Move(RecvData[0], AckData, SizeOf(AckData));
  Result := (AckData.ChunkIndex = AChunkIndex) and (AckData.Status = 0);
end;

function TTCPFileSender.SendFile(const AFilePath: string): Boolean;
var
  I: UInt32;
  CompleteData: TFileCompleteData;
  SendData, RecvData: TBytes;
  RecvType: TTransferPacketType;
  TransferIDBytes: TBytes;
begin
  Result := False;
  FCancelled := False;
  
  if not FileExists(AFilePath) then
  begin
    DoError(20, 'File not found: ' + AFilePath);
    Exit;
  end;
  
  // 初始化任务
  FTask.FilePath := AFilePath;
  FTask.FileName := ExtractFileName(AFilePath);
  FTask.FileSize := TFile.GetSize(AFilePath);
  FTask.ChunkSize := DEFAULT_CHUNK_SIZE;
  FTask.TotalChunks := (FTask.FileSize + FTask.ChunkSize - 1) div FTask.ChunkSize;
  FTask.UseCompression := IsCompressibleFile(AFilePath);
  FTask.CurrentChunk := 0;
  FTask.BytesTransferred := 0;
  FTask.StartTime := Now;
  
  // 发送文件头
  if not SendFileHeader then Exit;
  
  // 发送分块
  SetState(tsTransferring);
  for I := 0 to FTask.TotalChunks - 1 do
  begin
    if FCancelled then
    begin
      SetState(tsCancelled);
      Exit;
    end;
    
    if not SendChunk(I) then Exit;
    if not WaitForChunkAck(I) then Exit;
    
    FTask.CurrentChunk := I + 1;
    FTask.BytesTransferred := Min(Int64(FTask.CurrentChunk) * FTask.ChunkSize, FTask.FileSize);
    FTask.LastActivityTime := Now;
    DoProgress;
  end;
  
  // 发送完成确认
  SetState(tsCompleting);
  FillChar(CompleteData, SizeOf(CompleteData), 0);
  TransferIDBytes := GUIDToTransferID(FTask.TransferID);
  Move(TransferIDBytes[0], CompleteData.TransferID[0], 16);
  CompleteData.TotalBytes := FTask.FileSize;
  CompleteData.TotalChunks := FTask.TotalChunks;
  
  SetLength(SendData, SizeOf(CompleteData));
  Move(CompleteData, SendData[0], SizeOf(CompleteData));
  
  if not SendPacket(tptFileComplete, SendData) then Exit;
  if not ReceivePacket(RecvType, RecvData) then Exit;
  
  if RecvType = tptFileCompleteAck then
  begin
    SetState(tsCompleted);
    Result := True;
  end;
end;

function TTCPFileSender.ResumeFromChunk(AChunkIndex: UInt32): Boolean;
var
  I: UInt32;
begin
  Result := False;
  if AChunkIndex >= FTask.TotalChunks then Exit;
  
  FTask.CurrentChunk := AChunkIndex;
  FTask.BytesTransferred := Int64(AChunkIndex) * FTask.ChunkSize;
  
  SetState(tsResuming);
  
  for I := AChunkIndex to FTask.TotalChunks - 1 do
  begin
    if FCancelled then
    begin
      SetState(tsCancelled);
      Exit;
    end;
    
    if not SendChunk(I) then Exit;
    if not WaitForChunkAck(I) then Exit;
    
    FTask.CurrentChunk := I + 1;
    FTask.BytesTransferred := Min(Int64(FTask.CurrentChunk) * FTask.ChunkSize, FTask.FileSize);
    FTask.LastActivityTime := Now;
    DoProgress;
  end;
  
  Result := True;
end;

procedure TTCPFileSender.Cancel;
begin
  FCancelled := True;
  SendPacket(tptFileCancel, nil);
end;

{ TTCPFileReceiver }

constructor TTCPFileReceiver.Create;
begin
  inherited;
  FServer := TIdTCPServer.Create(nil);
  FServer.OnConnect := ServerConnect;
  FServer.OnDisconnect := ServerDisconnect;
  FServer.OnExecute := ServerExecute;
  FTasks := TObjectDictionary<TGUID, TTransferTask>.Create([doOwnsValues]);
  FTasksLock := TCriticalSection.Create;
  FSaveDirectory := GetDeepBaseDataPath;
end;

destructor TTCPFileReceiver.Destroy;
begin
  Stop;
  FTasks.Free;
  FTasksLock.Free;
  FServer.Free;
  inherited;
end;

function TTCPFileReceiver.Start(APort: Word): Boolean;
begin
  Result := False;
  try
    FServer.DefaultPort := APort;
    FServer.Active := True;
    FPort := APort;
    Result := True;
  except
    on E: Exception do
      DoError(nil, 11, 'Server start failed: ' + E.Message);
  end;
end;

procedure TTCPFileReceiver.Stop;
begin
  if FServer.Active then
    FServer.Active := False;
end;

procedure TTCPFileReceiver.ServerConnect(AContext: TIdContext);
begin
  // 连接建立
end;

procedure TTCPFileReceiver.ServerDisconnect(AContext: TIdContext);
begin
  // 连接断开
end;

procedure TTCPFileReceiver.ServerExecute(AContext: TIdContext);
var
  Header: TTransferPacketHeader;
  HeaderBytes: TIdBytes;
  DataBytes: TIdBytes;
  PacketType: TTransferPacketType;
  Data: TBytes;
begin
  try
    AContext.Connection.IOHandler.ReadTimeout := READ_TIMEOUT_MS;
    
    // 读取包头
    SetLength(HeaderBytes, SizeOf(Header));
    AContext.Connection.IOHandler.ReadBytes(HeaderBytes, SizeOf(Header), False);
    Move(HeaderBytes[0], Header, SizeOf(Header));
    
    // 验证魔数
    if Header.Magic <> TRANSFER_MAGIC then Exit;
    
    // 校验 payload 大小
    if Header.PayloadSize > MAX_TRANSFER_PAYLOAD then
    begin
      AContext.Connection.Disconnect;
      Exit;
    end;
    
    // 读取数据
    SetLength(Data, 0);
    if Header.PayloadSize > 0 then
    begin
      SetLength(DataBytes, Header.PayloadSize);
      AContext.Connection.IOHandler.ReadBytes(DataBytes, Header.PayloadSize, False);
      
      // 验证校验和
      if CalcCRC32(@DataBytes[0], Length(DataBytes)) <> Header.Checksum then
        Exit;
        
      SetLength(Data, Length(DataBytes));
      Move(DataBytes[0], Data[0], Length(DataBytes));
    end;
    
    PacketType := TTransferPacketType(Header.PacketType);
    
    // 处理不同类型的包
    case PacketType of
      tptHandshake:    HandleHandshake(AContext, Data);
      tptFileHeader:   HandleFileHeader(AContext, Data);
      tptFileChunk:    HandleFileChunk(AContext, Data);
      tptFileResume:   HandleFileResume(AContext, Data);
      tptFileComplete: HandleFileComplete(AContext, Data);
    end;
    
  except
    on E: Exception do
      DoError(nil, 12, 'Packet processing error: ' + E.Message);
  end;
end;

function TTCPFileReceiver.SendPacket(AContext: TIdContext; AType: TTransferPacketType; 
  const AData: TBytes): Boolean;
var
  Header: TTransferPacketHeader;
  Buffer: TBytes;
begin
  Result := False;
  try
    Header.Magic := TRANSFER_MAGIC;
    Header.Version := TRANSFER_PROTOCOL_VERSION;
    Header.PacketType := Ord(AType);
    Header.Flags := 0;
    Header.PayloadSize := Length(AData);
    Header.Checksum := CalcCRC32(AData);
    
    SetLength(Buffer, SizeOf(Header) + Length(AData));
    Move(Header, Buffer[0], SizeOf(Header));
    if Length(AData) > 0 then
      Move(AData[0], Buffer[SizeOf(Header)], Length(AData));
    
    AContext.Connection.IOHandler.Write(TIdBytes(Buffer), Length(Buffer));
    Result := True;
  except
    on E: Exception do
      Result := False;
  end;
end;

procedure TTCPFileReceiver.HandleHandshake(AContext: TIdContext; const AData: TBytes);
var
  HandshakeData: THandshakeData;
  AckData: THandshakeData;
  SendData: TBytes;
begin
  if Length(AData) < SizeOf(HandshakeData) then Exit;
  Move(AData[0], HandshakeData, SizeOf(HandshakeData));
  
  // 准备响应
  FillChar(AckData, SizeOf(AckData), 0);
  AckData.ProtocolVersion := TRANSFER_PROTOCOL_VERSION;
  StrPLCopy(AckData.DeviceID, AnsiString(FDeviceID), 31);
  StrPLCopy(AckData.DeviceName, AnsiString(FDeviceName), 63);
  AckData.Capabilities := 1;
  
  SetLength(SendData, SizeOf(AckData));
  Move(AckData, SendData[0], SizeOf(AckData));
  SendPacket(AContext, tptHandshakeAck, SendData);
end;

procedure TTCPFileReceiver.HandleFileHeader(AContext: TIdContext; const AData: TBytes);
var
  HeaderData: TFileHeaderData;
  Task: TTransferTask;
  TransferID: TGUID;
  AckData: Byte;
  SendData: TBytes;
begin
  if Length(AData) < SizeOf(HeaderData) then Exit;
  Move(AData[0], HeaderData, SizeOf(HeaderData));

  TransferID := TransferIDToGUID(HeaderData.TransferID);

  // 创建传输任务
  Task := TTransferTask.Create;
  try
    Task.TransferID := TransferID;
    Task.FileSize := HeaderData.FileSize;
    Task.FileName := HeaderData.FileName;
    Task.ChunkSize := HeaderData.ChunkSize;
    Task.TotalChunks := HeaderData.TotalChunks;
    Task.UseCompression := (HeaderData.Compression = Ord(ctZLib));
    Task.State := tsTransferring;
    Task.StartTime := Now;

    // 创建临时文件
    Task.TempFilePath := TPath.Combine(FSaveDirectory, Task.FileName + '.tmp');
    Task.FilePath := TPath.Combine(FSaveDirectory, Task.FileName);
    Task.FileStream := TFileStream.Create(Task.TempFilePath, fmCreate);

    FTasksLock.Enter;
    try
      FTasks.AddOrSetValue(TransferID, Task);
    finally
      FTasksLock.Leave;
    end;
    Task := nil; // Ownership transferred to FTasks
  except
    Task.Free;
    Exit;
  end;

  // 发送确认
  AckData := 0; // 接受
  SetLength(SendData, 1);
  SendData[0] := AckData;
  SendPacket(AContext, tptFileHeaderAck, SendData);
end;

function TTCPFileReceiver.DecompressChunk(const AData: TBytes; AUncompressedSize: UInt32): TBytes;
var
  DecompStream: TMemoryStream;
  ZStream: TZDecompressionStream;
  InStream: TBytesStream;
begin
  if (Length(AData) = AUncompressedSize) or (AUncompressedSize = 0) then
    Exit(AData);
    
  InStream := TBytesStream.Create(AData);
  DecompStream := TMemoryStream.Create;
  try
    ZStream := TZDecompressionStream.Create(InStream);
    try
      SetLength(Result, AUncompressedSize);
      ZStream.ReadBuffer(Result[0], AUncompressedSize);
    finally
      ZStream.Free;
    end;
  finally
    DecompStream.Free;
    InStream.Free;
  end;
end;

procedure TTCPFileReceiver.HandleFileChunk(AContext: TIdContext; const AData: TBytes);
var
  ChunkHeader: TFileChunkHeader;
  ChunkData, DecompressedData: TBytes;
  Task: TTransferTask;
  TransferID: TGUID;
  AckData: TFileChunkAck;
  SendData: TBytes;
  RecvCRC: UInt32;
begin
  if Length(AData) < SizeOf(ChunkHeader) then Exit;
  Move(AData[0], ChunkHeader, SizeOf(ChunkHeader));
  
  TransferID := TransferIDToGUID(ChunkHeader.TransferID);
  
  FTasksLock.Enter;
  try
    if not FTasks.TryGetValue(TransferID, Task) then Exit;
  finally
    FTasksLock.Leave;
  end;
  
  // 提取分块数据
  SetLength(ChunkData, ChunkHeader.ChunkSize);
  Move(AData[SizeOf(ChunkHeader)], ChunkData[0], ChunkHeader.ChunkSize);
  
  // 验证校验和
  RecvCRC := CalcCRC32(ChunkData);
  
  // 准备 ACK
  FillChar(AckData, SizeOf(AckData), 0);
  Move(ChunkHeader.TransferID[0], AckData.TransferID[0], 16);
  AckData.ChunkIndex := ChunkHeader.ChunkIndex;
  
  if RecvCRC <> ChunkHeader.Checksum then
  begin
    // 校验失败，请求重传
    AckData.Status := 1;
    SetLength(SendData, SizeOf(AckData));
    Move(AckData, SendData[0], SizeOf(AckData));
    SendPacket(AContext, tptFileChunkAck, SendData);
    Exit;
  end;
  
  // 解压数据
  DecompressedData := DecompressChunk(ChunkData, ChunkHeader.UncompressedSize);
  
  // 写入文件
  Task.Lock.Enter;
  try
    Task.FileStream.Position := ChunkHeader.ChunkOffset;
    Task.FileStream.WriteBuffer(DecompressedData[0], Length(DecompressedData));
    Task.CurrentChunk := ChunkHeader.ChunkIndex + 1;
    Task.BytesTransferred := Task.BytesTransferred + Length(DecompressedData);
    Task.LastActivityTime := Now;
  finally
    Task.Lock.Leave;
  end;
  
  // 发送成功 ACK
  AckData.Status := 0;
  SetLength(SendData, SizeOf(AckData));
  Move(AckData, SendData[0], SizeOf(AckData));
  SendPacket(AContext, tptFileChunkAck, SendData);
  
  DoProgress(Task);
end;

procedure TTCPFileReceiver.HandleFileResume(AContext: TIdContext; const AData: TBytes);
var
  ResumeData: TFileResumeData;
  ResumeAck: TFileResumeAck;
  Task: TTransferTask;
  TransferID: TGUID;
  SendData: TBytes;
begin
  if Length(AData) < SizeOf(ResumeData) then Exit;
  Move(AData[0], ResumeData, SizeOf(ResumeData));
  
  TransferID := TransferIDToGUID(ResumeData.TransferID);
  
  FTasksLock.Enter;
  try
    FTasks.TryGetValue(TransferID, Task);
  finally
    FTasksLock.Leave;
  end;
  
  FillChar(ResumeAck, SizeOf(ResumeAck), 0);
  Move(ResumeData.TransferID[0], ResumeAck.TransferID[0], 16);
  
  if Assigned(Task) then
  begin
    ResumeAck.AcceptResume := 1;
    ResumeAck.ResumeFromChunk := Task.CurrentChunk;
  end
  else
  begin
    ResumeAck.AcceptResume := 0;
    ResumeAck.ResumeFromChunk := 0;
  end;
  
  SetLength(SendData, SizeOf(ResumeAck));
  Move(ResumeAck, SendData[0], SizeOf(ResumeAck));
  SendPacket(AContext, tptFileResumeAck, SendData);
end;

procedure TTCPFileReceiver.HandleFileComplete(AContext: TIdContext; const AData: TBytes);
var
  CompleteData: TFileCompleteData;
  Task: TTransferTask;
  TransferID: TGUID;
  AckData: Byte;
  SendData: TBytes;
begin
  if Length(AData) < SizeOf(CompleteData) then Exit;
  Move(AData[0], CompleteData, SizeOf(CompleteData));

  TransferID := TransferIDToGUID(CompleteData.TransferID);

  FTasksLock.Enter;
  try
    if not FTasks.TryGetValue(TransferID, Task) then Exit;
  finally
    FTasksLock.Leave;
  end;

  // 关闭文件流并完成传输
  Task.Lock.Enter;
  try
    try
      if Assigned(Task.FileStream) then
      begin
        FreeAndNil(Task.FileStream);
        // 重命名临时文件
        if TFile.Exists(Task.FilePath) then
          TFile.Delete(Task.FilePath);
        TFile.Move(Task.TempFilePath, Task.FilePath);
      end;
      Task.State := tsCompleted;
    except
      on E: Exception do
      begin
        FreeAndNil(Task.FileStream);
        Task.State := tsError;
        Task.ErrorMessage := E.Message;
      end;
    end;
  finally
    Task.Lock.Leave;
  end;

  // 发送完成确认
  AckData := 0;
  SetLength(SendData, 1);
  SendData[0] := AckData;
  SendPacket(AContext, tptFileCompleteAck, SendData);

  if Assigned(FOnFileReceived) then
    FOnFileReceived(Self);
end;

procedure TTCPFileReceiver.DoProgress(ATask: TTransferTask);
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, ATask.TransferID, ATask.BytesTransferred, ATask.FileSize,
      ATask.CurrentChunk, ATask.TotalChunks);
end;

procedure TTCPFileReceiver.DoError(ATask: TTransferTask; ACode: Integer; const AMessage: string);
begin
  ATask.ErrorMessage := AMessage;
  ATask.State := tsError;
  if Assigned(FOnError) then
    FOnError(Self, ATask.TransferID, ACode, AMessage);
end;

function TTCPFileReceiver.GetTask(const ATransferID: TGUID): TTransferTask;
begin
  FTasksLock.Enter;
  try
    if not FTasks.TryGetValue(ATransferID, Result) then
      Result := nil;
  finally
    FTasksLock.Leave;
  end;
end;

function TTCPFileReceiver.GetPendingResumeInfo(const ATransferID: TGUID): TFileResumeData;
var
  Task: TTransferTask;
  TransferIDBytes: TBytes;
begin
  FillChar(Result, SizeOf(Result), 0);
  
  Task := GetTask(ATransferID);
  if Assigned(Task) then
  begin
    TransferIDBytes := GUIDToTransferID(ATransferID);
    Move(TransferIDBytes[0], Result.TransferID[0], 16);
    Result.ReceivedBytes := Task.BytesTransferred;
    Result.LastChunkIndex := Task.CurrentChunk;
  end;
end;

end.
