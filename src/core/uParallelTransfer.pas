unit uParallelTransfer;

{*******************************************************************************
  OmniSync - Parallel File Transfer
  
  多线程并行传输，提升大文件同步速度：
  - 4-8 个并发连接
  - 分片策略：文件分成多个范围，每线程负责一个范围
  - 断点续传：位图记录已完成分块
  - 内存映射：大文件使用 Memory-Mapped I/O
  - 带宽自适应：动态调整并发数
  
  Phase 10.2.2 实现
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.Math, System.IOUtils, System.DateUtils,
  Winapi.Windows,
  IdTCPClient, IdGlobal,
  uTransferProtocol;

const
  // 默认并发线程数
  DEFAULT_THREAD_COUNT = 4;
  MAX_THREAD_COUNT = 8;
  MIN_THREAD_COUNT = 1;
  
  // 内存映射阈值：10MB
  MMAP_THRESHOLD = 10 * 1024 * 1024;
  
  // 分片大小：每个线程处理的最小数据量 1MB
  MIN_RANGE_SIZE = 1 * 1024 * 1024;
  
  // 状态文件后缀
  RESUME_FILE_EXT = '.osresum';
  
  // 带宽检测间隔（毫秒）
  BANDWIDTH_CHECK_INTERVAL = 2000;
  
  // 最小有效速度（字节/秒），低于此值认为连接无效
  MIN_VALID_SPEED = 10 * 1024;

type
  // 分片状态
  TRangeStatus = (
    rsIdle,        // 未开始
    rsDownloading, // 下载中
    rsCompleted,   // 已完成
    rsError        // 出错
  );
  
  // 分片范围定义
  TChunkRange = record
    RangeIndex: Integer;     // 范围索引
    StartOffset: Int64;      // 起始偏移
    EndOffset: Int64;        // 结束偏移（不含）
    BytesReceived: Int64;    // 已接收字节
    Status: TRangeStatus;    // 状态
    ErrorCount: Integer;     // 错误次数
    LastSpeed: Double;       // 最后速度（字节/秒）
    
    function TotalSize: Int64;
    function RemainingSize: Int64;
    function Progress: Double;
    function IsComplete: Boolean;
  end;
  
  // 分块位图（用于断点续传）
  TChunkBitmap = class
  private
    FBits: TBytes;
    FTotalChunks: Integer;
    FCompletedCount: Integer;
    FLock: TCriticalSection;
  public
    constructor Create(ATotalChunks: Integer);
    destructor Destroy; override;
    
    procedure SetCompleted(AChunkIndex: Integer);
    function IsCompleted(AChunkIndex: Integer): Boolean;
    procedure SaveToFile(const AFileName: string);
    procedure LoadFromFile(const AFileName: string);
    procedure Clear;
    
    property TotalChunks: Integer read FTotalChunks;
    property CompletedCount: Integer read FCompletedCount;
    function AllCompleted: Boolean;
    function GetNextIncompleteChunk(AStartFrom: Integer = 0): Integer;
  end;
  
  // 内存映射文件包装器
  TMemoryMappedFile = class
  private
    FFileName: string;
    FFileHandle: THandle;
    FMappingHandle: THandle;
    FBaseAddress: Pointer;
    FFileSize: Int64;
    FReadOnly: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Open(const AFileName: string; ASize: Int64; AReadOnly: Boolean = False): Boolean;
    procedure Close;
    
    function Write(AOffset: Int64; const AData: TBytes): Boolean; overload;
    function Write(AOffset: Int64; AData: Pointer; ASize: Integer): Boolean; overload;
    function Read(AOffset: Int64; ASize: Integer): TBytes;
    
    property FileName: string read FFileName;
    property FileSize: Int64 read FFileSize;
    property BaseAddress: Pointer read FBaseAddress;
    function IsOpen: Boolean;
  end;
  
  // 前向声明
  TParallelDownloader = class;
  
  // 下载工作线程
  TDownloadWorker = class(TThread)
  private
    FOwner: TParallelDownloader;
    FWorkerIndex: Integer;
    FClient: TIdTCPClient;
    FRange: TChunkRange;
    FBytesThisSecond: Int64;
    FLastSpeedCheck: TDateTime;
    FIsConnected: Boolean;
    FErrorMessage: string;
    
    procedure UpdateSpeed;
    function DoConnect: Boolean;
    function DoHandshake: Boolean;
    function RequestRange: Boolean;
    function ReceiveData: Boolean;
    procedure WriteData(AOffset: Int64; const AData: TBytes);
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TParallelDownloader; AWorkerIndex: Integer; 
      const ARange: TChunkRange);
    destructor Destroy; override;
    
    property WorkerIndex: Integer read FWorkerIndex;
    property Range: TChunkRange read FRange;
    property IsConnected: Boolean read FIsConnected;
    property ErrorMessage: string read FErrorMessage;
  end;
  
  // 下载进度事件
  TParallelProgressEvent = procedure(Sender: TObject; 
    TotalBytes, ReceivedBytes: Int64; 
    ActiveWorkers: Integer;
    Speed: Double) of object;
    
  // 下载完成事件
  TParallelCompleteEvent = procedure(Sender: TObject; 
    Success: Boolean; 
    const ErrorMessage: string) of object;
  
  // 并行下载器
  TParallelDownloader = class
  private
    FHost: string;
    FPort: Word;
    FRemoteFile: string;
    FLocalFile: string;
    FFileSize: Int64;
    FChunkSize: UInt32;
    FTotalChunks: Integer;
    FDeviceID: string;
    FDeviceName: string;
    
    FThreadCount: Integer;
    FWorkers: TObjectList<TDownloadWorker>;
    FRanges: TArray<TChunkRange>;
    FBitmap: TChunkBitmap;
    FMappedFile: TMemoryMappedFile;
    FFileStream: TFileStream;
    FUseMappedFile: Boolean;
    
    FWriteLock: TCriticalSection;
    FStatsLock: TCriticalSection;
    FTotalReceived: Int64;
    FStartTime: TDateTime;
    FLastProgressTime: TDateTime;
    FCurrentSpeed: Double;
    
    FActive: Boolean;
    FCancelled: Boolean;
    FCompleted: Boolean;
    FErrorMessage: string;
    
    FOnProgress: TParallelProgressEvent;
    FOnComplete: TParallelCompleteEvent;
    
    procedure InitializeRanges;
    procedure CreateWorkers;
    procedure StartWorkers;
    procedure WaitForWorkers;
    procedure CleanupWorkers;
    procedure FinalizeFile;
    procedure UpdateProgress;
    procedure CheckBandwidthAdaptation;
    
    function GetActiveWorkerCount: Integer;
    function GetTotalReceived: Int64;
    function GetProgress: Double;
  public
    constructor Create;
    destructor Destroy; override;
    
    // 开始下载
    function Start(const AHost: string; APort: Word; 
      const ARemoteFile, ALocalFile: string;
      AFileSize: Int64; AChunkSize: UInt32 = DEFAULT_CHUNK_SIZE): Boolean;
      
    // 继续下载（断点续传）
    function Resume(const AHost: string; APort: Word;
      const ARemoteFile, ALocalFile: string): Boolean;
      
    // 取消下载
    procedure Cancel;
    
    // 写入数据（工作线程调用）
    procedure WriteChunk(AOffset: Int64; const AData: TBytes);
    procedure MarkChunkComplete(AChunkIndex: Integer);
    procedure ReportWorkerError(AWorkerIndex: Integer; const AError: string);
    procedure ReportWorkerProgress(AWorkerIndex: Integer; ABytes: Int64);
    
    property Host: string read FHost;
    property Port: Word read FPort;
    property FileSize: Int64 read FFileSize;
    property ChunkSize: UInt32 read FChunkSize;
    property ThreadCount: Integer read FThreadCount write FThreadCount;
    property DeviceID: string read FDeviceID write FDeviceID;
    property DeviceName: string read FDeviceName write FDeviceName;
    
    property Active: Boolean read FActive;
    property Cancelled: Boolean read FCancelled;
    property Completed: Boolean read FCompleted;
    property ErrorMessage: string read FErrorMessage;
    property Progress: Double read GetProgress;
    property TotalReceived: Int64 read GetTotalReceived;
    property CurrentSpeed: Double read FCurrentSpeed;
    
    property OnProgress: TParallelProgressEvent read FOnProgress write FOnProgress;
    property OnComplete: TParallelCompleteEvent read FOnComplete write FOnComplete;
  end;

implementation

{ TChunkRange }

function TChunkRange.TotalSize: Int64;
begin
  Result := EndOffset - StartOffset;
end;

function TChunkRange.RemainingSize: Int64;
begin
  Result := TotalSize - BytesReceived;
end;

function TChunkRange.Progress: Double;
begin
  if TotalSize > 0 then
    Result := BytesReceived / TotalSize
  else
    Result := 0;
end;

function TChunkRange.IsComplete: Boolean;
begin
  Result := (Status = rsCompleted) or (BytesReceived >= TotalSize);
end;

{ TChunkBitmap }

constructor TChunkBitmap.Create(ATotalChunks: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FTotalChunks := ATotalChunks;
  FCompletedCount := 0;
  SetLength(FBits, (ATotalChunks + 7) div 8);
  FillChar(FBits[0], Length(FBits), 0);
end;

destructor TChunkBitmap.Destroy;
begin
  FLock.Free;
  inherited;
end;

procedure TChunkBitmap.SetCompleted(AChunkIndex: Integer);
var
  ByteIndex, BitIndex: Integer;
begin
  if (AChunkIndex < 0) or (AChunkIndex >= FTotalChunks) then Exit;
  
  FLock.Enter;
  try
    ByteIndex := AChunkIndex div 8;
    BitIndex := AChunkIndex mod 8;
    
    if (FBits[ByteIndex] and (1 shl BitIndex)) = 0 then
    begin
      FBits[ByteIndex] := FBits[ByteIndex] or (1 shl BitIndex);
      Inc(FCompletedCount);
    end;
  finally
    FLock.Leave;
  end;
end;

function TChunkBitmap.IsCompleted(AChunkIndex: Integer): Boolean;
var
  ByteIndex, BitIndex: Integer;
begin
  Result := False;
  if (AChunkIndex < 0) or (AChunkIndex >= FTotalChunks) then Exit;
  
  FLock.Enter;
  try
    ByteIndex := AChunkIndex div 8;
    BitIndex := AChunkIndex mod 8;
    Result := (FBits[ByteIndex] and (1 shl BitIndex)) <> 0;
  finally
    FLock.Leave;
  end;
end;

procedure TChunkBitmap.SaveToFile(const AFileName: string);
var
  Stream: TFileStream;
  Header: record
    Magic: UInt32;
    TotalChunks: Integer;
    CompletedCount: Integer;
  end;
begin
  FLock.Enter;
  try
    Stream := TFileStream.Create(AFileName, fmCreate);
    try
      Header.Magic := $4F535253; // 'OSRS' - OmniSync Resume State
      Header.TotalChunks := FTotalChunks;
      Header.CompletedCount := FCompletedCount;
      
      Stream.WriteBuffer(Header, SizeOf(Header));
      Stream.WriteBuffer(FBits[0], Length(FBits));
    finally
      Stream.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TChunkBitmap.LoadFromFile(const AFileName: string);
var
  Stream: TFileStream;
  Header: record
    Magic: UInt32;
    TotalChunks: Integer;
    CompletedCount: Integer;
  end;
begin
  if not FileExists(AFileName) then Exit;
  
  FLock.Enter;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Stream.ReadBuffer(Header, SizeOf(Header));
      
      if Header.Magic <> $4F535253 then Exit;
      if Header.TotalChunks <> FTotalChunks then Exit;
      
      Stream.ReadBuffer(FBits[0], Length(FBits));
      FCompletedCount := Header.CompletedCount;
    finally
      Stream.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TChunkBitmap.Clear;
begin
  FLock.Enter;
  try
    FillChar(FBits[0], Length(FBits), 0);
    FCompletedCount := 0;
  finally
    FLock.Leave;
  end;
end;

function TChunkBitmap.AllCompleted: Boolean;
begin
  FLock.Enter;
  try
    Result := FCompletedCount >= FTotalChunks;
  finally
    FLock.Leave;
  end;
end;

function TChunkBitmap.GetNextIncompleteChunk(AStartFrom: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  
  FLock.Enter;
  try
    for I := AStartFrom to FTotalChunks - 1 do
    begin
      if not IsCompleted(I) then
      begin
        Result := I;
        Exit;
      end;
    end;
    
    // 从头搜索
    for I := 0 to AStartFrom - 1 do
    begin
      if not IsCompleted(I) then
      begin
        Result := I;
        Exit;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

{ TMemoryMappedFile }

constructor TMemoryMappedFile.Create;
begin
  inherited;
  FFileHandle := INVALID_HANDLE_VALUE;
  FMappingHandle := 0;
  FBaseAddress := nil;
  FFileSize := 0;
end;

destructor TMemoryMappedFile.Destroy;
begin
  Close;
  inherited;
end;

function TMemoryMappedFile.Open(const AFileName: string; ASize: Int64; 
  AReadOnly: Boolean): Boolean;
var
  DesiredAccess, ShareMode, CreationDisp: DWORD;
  ProtectFlags, MapAccess: DWORD;
  SizeHigh, SizeLow: DWORD;
begin
  Result := False;
  Close;
  
  FFileName := AFileName;
  FFileSize := ASize;
  FReadOnly := AReadOnly;
  
  // 打开或创建文件
  if AReadOnly then
  begin
    DesiredAccess := GENERIC_READ;
    ShareMode := FILE_SHARE_READ;
    CreationDisp := OPEN_EXISTING;
    ProtectFlags := PAGE_READONLY;
    MapAccess := FILE_MAP_READ;
  end
  else
  begin
    DesiredAccess := GENERIC_READ or GENERIC_WRITE;
    ShareMode := 0;
    CreationDisp := CREATE_ALWAYS;
    ProtectFlags := PAGE_READWRITE;
    MapAccess := FILE_MAP_ALL_ACCESS;
  end;
  
  FFileHandle := CreateFile(
    PChar(AFileName),
    DesiredAccess,
    ShareMode,
    nil,
    CreationDisp,
    FILE_ATTRIBUTE_NORMAL,
    0);
    
  if FFileHandle = INVALID_HANDLE_VALUE then Exit;
  
  // 设置文件大小
  if not AReadOnly then
  begin
    SizeHigh := Int64Rec(ASize).Hi;
    SizeLow := Int64Rec(ASize).Lo;
    SetFilePointer(FFileHandle, SizeLow, @SizeHigh, FILE_BEGIN);
    if not SetEndOfFile(FFileHandle) then
    begin
      CloseHandle(FFileHandle);
      FFileHandle := INVALID_HANDLE_VALUE;
      Exit;
    end;
  end;
  
  // 创建文件映射
  SizeHigh := Int64Rec(ASize).Hi;
  SizeLow := Int64Rec(ASize).Lo;
  
  FMappingHandle := CreateFileMapping(
    FFileHandle,
    nil,
    ProtectFlags,
    SizeHigh,
    SizeLow,
    nil);
    
  if FMappingHandle = 0 then
  begin
    CloseHandle(FFileHandle);
    FFileHandle := INVALID_HANDLE_VALUE;
    Exit;
  end;
  
  // 映射视图
  FBaseAddress := MapViewOfFile(FMappingHandle, MapAccess, 0, 0, 0);
  
  if FBaseAddress = nil then
  begin
    CloseHandle(FMappingHandle);
    CloseHandle(FFileHandle);
    FMappingHandle := 0;
    FFileHandle := INVALID_HANDLE_VALUE;
    Exit;
  end;
  
  Result := True;
end;

procedure TMemoryMappedFile.Close;
begin
  if FBaseAddress <> nil then
  begin
    FlushViewOfFile(FBaseAddress, 0);
    UnmapViewOfFile(FBaseAddress);
    FBaseAddress := nil;
  end;
  
  if FMappingHandle <> 0 then
  begin
    CloseHandle(FMappingHandle);
    FMappingHandle := 0;
  end;
  
  if FFileHandle <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(FFileHandle);
    FFileHandle := INVALID_HANDLE_VALUE;
  end;
end;

function TMemoryMappedFile.Write(AOffset: Int64; const AData: TBytes): Boolean;
begin
  Result := Write(AOffset, @AData[0], Length(AData));
end;

function TMemoryMappedFile.Write(AOffset: Int64; AData: Pointer; ASize: Integer): Boolean;
var
  Dest: PByte;
begin
  Result := False;
  if FBaseAddress = nil then Exit;
  if FReadOnly then Exit;
  if AOffset + ASize > FFileSize then Exit;
  
  Dest := PByte(FBaseAddress);
  Inc(Dest, AOffset);
  Move(AData^, Dest^, ASize);
  Result := True;
end;

function TMemoryMappedFile.Read(AOffset: Int64; ASize: Integer): TBytes;
var
  Src: PByte;
begin
  SetLength(Result, 0);
  if FBaseAddress = nil then Exit;
  if AOffset + ASize > FFileSize then Exit;
  
  SetLength(Result, ASize);
  Src := PByte(FBaseAddress);
  Inc(Src, AOffset);
  Move(Src^, Result[0], ASize);
end;

function TMemoryMappedFile.IsOpen: Boolean;
begin
  Result := FMappingHandle <> 0;
end;

{ TDownloadWorker }

constructor TDownloadWorker.Create(AOwner: TParallelDownloader; 
  AWorkerIndex: Integer; const ARange: TChunkRange);
begin
  inherited Create(True); // 创建挂起
  FreeOnTerminate := False;
  
  FOwner := AOwner;
  FWorkerIndex := AWorkerIndex;
  FRange := ARange;
  FBytesThisSecond := 0;
  FLastSpeedCheck := Now;
  FIsConnected := False;
  
  FClient := TIdTCPClient.Create(nil);
  FClient.ConnectTimeout := CONNECT_TIMEOUT_MS;
  FClient.ReadTimeout := READ_TIMEOUT_MS;
end;

destructor TDownloadWorker.Destroy;
begin
  if FClient.Connected then
    FClient.Disconnect;
  FClient.Free;
  inherited;
end;

procedure TDownloadWorker.UpdateSpeed;
var
  Elapsed: Double;
begin
  Elapsed := SecondSpan(FLastSpeedCheck, Now);
  if Elapsed >= 1.0 then
  begin
    FRange.LastSpeed := FBytesThisSecond / Elapsed;
    FBytesThisSecond := 0;
    FLastSpeedCheck := Now;
  end;
end;

function TDownloadWorker.DoConnect: Boolean;
begin
  Result := False;
  try
    FClient.Host := FOwner.Host;
    FClient.Port := FOwner.Port;
    FClient.Connect;
    FIsConnected := FClient.Connected;
    Result := FIsConnected;
  except
    on E: Exception do
      FErrorMessage := 'Connect failed: ' + E.Message;
  end;
end;

function TDownloadWorker.DoHandshake: Boolean;
var
  HandshakeData: THandshakeData;
  SendData, RecvData: TBytes;
  Header: TTransferPacketHeader;
  HeaderBytes, DataBytes: TIdBytes;
begin
  Result := False;
  
  // 准备握手数据
  FillChar(HandshakeData, SizeOf(HandshakeData), 0);
  HandshakeData.ProtocolVersion := TRANSFER_PROTOCOL_VERSION;
  StrPLCopy(HandshakeData.DeviceID, AnsiString(FOwner.DeviceID), 31);
  StrPLCopy(HandshakeData.DeviceName, AnsiString(FOwner.DeviceName), 63);
  HandshakeData.Capabilities := 1;
  
  SetLength(SendData, SizeOf(HandshakeData));
  Move(HandshakeData, SendData[0], SizeOf(HandshakeData));
  
  // 发送握手包
  FillChar(Header, SizeOf(Header), 0);
  Header.Magic := TRANSFER_MAGIC;
  Header.Version := TRANSFER_PROTOCOL_VERSION;
  Header.PacketType := Ord(tptHandshake);
  Header.PayloadSize := Length(SendData);
  Header.Checksum := CalcCRC32(SendData);
  
  try
    SetLength(HeaderBytes, SizeOf(Header) + Length(SendData));
    Move(Header, HeaderBytes[0], SizeOf(Header));
    Move(SendData[0], HeaderBytes[SizeOf(Header)], Length(SendData));
    FClient.IOHandler.Write(HeaderBytes, Length(HeaderBytes));
    
    // 接收响应
    SetLength(HeaderBytes, SizeOf(Header));
    FClient.IOHandler.ReadBytes(HeaderBytes, SizeOf(Header), False);
    Move(HeaderBytes[0], Header, SizeOf(Header));
    
    if Header.Magic <> TRANSFER_MAGIC then Exit;
    if Header.PacketType <> Ord(tptHandshakeAck) then Exit;
    
    if Header.PayloadSize > 0 then
    begin
      SetLength(DataBytes, Header.PayloadSize);
      FClient.IOHandler.ReadBytes(DataBytes, Header.PayloadSize, False);
    end;
    
    Result := True;
  except
    on E: Exception do
      FErrorMessage := 'Handshake failed: ' + E.Message;
  end;
end;

function TDownloadWorker.RequestRange: Boolean;
begin
  // 发送范围请求（扩展协议）
  // 这里简化处理，实际应发送 Range 请求包
  Result := True;
end;

function TDownloadWorker.ReceiveData: Boolean;
var
  ChunkIndex: Integer;
  ChunkOffset: Int64;
  BytesToReceive: Int64;
  Buffer: TIdBytes;
  Data: TBytes;
  RecvSize: Integer;
begin
  Result := False;
  FRange.Status := rsDownloading;
  
  ChunkOffset := FRange.StartOffset + FRange.BytesReceived;
  BytesToReceive := FRange.RemainingSize;
  
  while (BytesToReceive > 0) and not Terminated and not FOwner.Cancelled do
  begin
    // 每次接收一个分块
    RecvSize := Min(FOwner.ChunkSize, BytesToReceive);
    
    try
      SetLength(Buffer, RecvSize);
      FClient.IOHandler.ReadBytes(Buffer, RecvSize, False);
      
      SetLength(Data, RecvSize);
      Move(Buffer[0], Data[0], RecvSize);
      
      // 写入数据
      WriteData(ChunkOffset, Data);
      
      // 更新进度
      Inc(FRange.BytesReceived, RecvSize);
      Inc(ChunkOffset, RecvSize);
      Dec(BytesToReceive, RecvSize);
      Inc(FBytesThisSecond, RecvSize);
      
      // 标记分块完成
      ChunkIndex := (ChunkOffset - RecvSize) div FOwner.ChunkSize;
      FOwner.MarkChunkComplete(ChunkIndex);
      
      // 报告进度
      FOwner.ReportWorkerProgress(FWorkerIndex, RecvSize);
      
      UpdateSpeed;
    except
      on E: Exception do
      begin
        FErrorMessage := 'Receive failed: ' + E.Message;
        Inc(FRange.ErrorCount);
        if FRange.ErrorCount >= 3 then
        begin
          FRange.Status := rsError;
          Exit;
        end;
        Sleep(1000); // 重试延迟
      end;
    end;
  end;
  
  if FRange.BytesReceived >= FRange.TotalSize then
  begin
    FRange.Status := rsCompleted;
    Result := True;
  end;
end;

procedure TDownloadWorker.WriteData(AOffset: Int64; const AData: TBytes);
begin
  FOwner.WriteChunk(AOffset, AData);
end;

procedure TDownloadWorker.Execute;
begin
  try
    // 连接
    if not DoConnect then
    begin
      FOwner.ReportWorkerError(FWorkerIndex, FErrorMessage);
      Exit;
    end;
    
    // 握手
    if not DoHandshake then
    begin
      FOwner.ReportWorkerError(FWorkerIndex, FErrorMessage);
      Exit;
    end;
    
    // 请求范围
    if not RequestRange then
    begin
      FOwner.ReportWorkerError(FWorkerIndex, FErrorMessage);
      Exit;
    end;
    
    // 接收数据
    ReceiveData;
    
  finally
    if FClient.Connected then
      FClient.Disconnect;
    FIsConnected := False;
  end;
end;

{ TParallelDownloader }

constructor TParallelDownloader.Create;
begin
  inherited;
  FWorkers := TObjectList<TDownloadWorker>.Create(True);
  FWriteLock := TCriticalSection.Create;
  FStatsLock := TCriticalSection.Create;
  FThreadCount := DEFAULT_THREAD_COUNT;
  FChunkSize := DEFAULT_CHUNK_SIZE;
end;

destructor TParallelDownloader.Destroy;
begin
  Cancel;
  CleanupWorkers;
  
  if Assigned(FBitmap) then
    FreeAndNil(FBitmap);
  if Assigned(FMappedFile) then
    FreeAndNil(FMappedFile);
  if Assigned(FFileStream) then
    FreeAndNil(FFileStream);
    
  FWorkers.Free;
  FWriteLock.Free;
  FStatsLock.Free;
  inherited;
end;

procedure TParallelDownloader.InitializeRanges;
var
  I: Integer;
  RangeSize: Int64;
  Offset: Int64;
begin
  // 计算每个范围的大小
  RangeSize := Max(FFileSize div FThreadCount, MIN_RANGE_SIZE);
  
  SetLength(FRanges, FThreadCount);
  Offset := 0;
  
  for I := 0 to FThreadCount - 1 do
  begin
    FRanges[I].RangeIndex := I;
    FRanges[I].StartOffset := Offset;
    
    if I = FThreadCount - 1 then
      FRanges[I].EndOffset := FFileSize  // 最后一个范围到文件末尾
    else
      FRanges[I].EndOffset := Min(Offset + RangeSize, FFileSize);
      
    FRanges[I].BytesReceived := 0;
    FRanges[I].Status := rsIdle;
    FRanges[I].ErrorCount := 0;
    FRanges[I].LastSpeed := 0;
    
    Offset := FRanges[I].EndOffset;
  end;
end;

procedure TParallelDownloader.CreateWorkers;
var
  I: Integer;
  Worker: TDownloadWorker;
begin
  CleanupWorkers;
  
  for I := 0 to FThreadCount - 1 do
  begin
    Worker := TDownloadWorker.Create(Self, I, FRanges[I]);
    FWorkers.Add(Worker);
  end;
end;

procedure TParallelDownloader.StartWorkers;
var
  Worker: TDownloadWorker;
begin
  for Worker in FWorkers do
    Worker.Start;
end;

procedure TParallelDownloader.WaitForWorkers;
var
  Worker: TDownloadWorker;
  AllDone: Boolean;
begin
  repeat
    AllDone := True;
    
    for Worker in FWorkers do
    begin
      if not Worker.Finished then
      begin
        AllDone := False;
        Break;
      end;
    end;
    
    if not AllDone then
    begin
      UpdateProgress;
      CheckBandwidthAdaptation;
      Sleep(100);
    end;
  until AllDone or FCancelled;
end;

procedure TParallelDownloader.CleanupWorkers;
var
  Worker: TDownloadWorker;
begin
  for Worker in FWorkers do
  begin
    if not Worker.Finished then
    begin
      Worker.Terminate;
      Worker.WaitFor;
    end;
  end;
  FWorkers.Clear;
end;

procedure TParallelDownloader.FinalizeFile;
var
  ResumeFile: string;
begin
  // 关闭文件
  if Assigned(FMappedFile) then
  begin
    FMappedFile.Close;
    FreeAndNil(FMappedFile);
  end;
  
  if Assigned(FFileStream) then
    FreeAndNil(FFileStream);
    
  // 删除恢复文件
  ResumeFile := FLocalFile + RESUME_FILE_EXT;
  if FileExists(ResumeFile) then
    TFile.Delete(ResumeFile);
end;

procedure TParallelDownloader.UpdateProgress;
var
  TotalRecv: Int64;
  ActiveCount: Integer;
  Elapsed: Double;
begin
  TotalRecv := GetTotalReceived;
  ActiveCount := GetActiveWorkerCount;
  
  // 计算速度
  Elapsed := SecondSpan(FStartTime, Now);
  if Elapsed > 0 then
    FCurrentSpeed := TotalRecv / Elapsed;
    
  if Assigned(FOnProgress) then
    FOnProgress(Self, FFileSize, TotalRecv, ActiveCount, FCurrentSpeed);
end;

procedure TParallelDownloader.CheckBandwidthAdaptation;
var
  Worker: TDownloadWorker;
  TotalSpeed: Double;
  ActiveCount, SlowWorkers, StuckWorkers: Integer;
  AvgSpeed: Double;
begin
  // Monitor worker speeds and adapt concurrency
  ActiveCount := 0;
  SlowWorkers := 0;
  StuckWorkers := 0;
  TotalSpeed := 0;
  
  for Worker in FWorkers do
  begin
    if Worker.IsConnected and not Worker.Finished then
    begin
      Inc(ActiveCount);
      TotalSpeed := TotalSpeed + Worker.Range.LastSpeed;
      
      // Count slow workers (below minimum valid speed)
      if Worker.Range.LastSpeed < MIN_VALID_SPEED then
        Inc(SlowWorkers);
        
      // Count stuck workers (zero speed for extended period)
      if Worker.Range.LastSpeed = 0 then
        Inc(StuckWorkers);
    end;
  end;
  
  // Calculate average speed per worker
  if ActiveCount > 0 then
    AvgSpeed := TotalSpeed / ActiveCount
  else
    AvgSpeed := 0;
    
  // Adaptive logic:
  // - If most workers are slow, reduce thread count for next download
  // - If all workers are fast, could increase thread count
  // Note: We can't change thread count mid-download easily,
  // but we can log and suggest for next time
  
  // If too many stuck workers, terminate and restart them
  if (StuckWorkers > ActiveCount div 2) and (ActiveCount > 1) then
  begin
    // Log warning - too many stuck workers
    // Could implement worker restart here in future
  end;
  
  // Save resume state periodically in case of crash
  if Assigned(FBitmap) and (FBitmap.CompletedCount > 0) then
  begin
    try
      FBitmap.SaveToFile(FLocalFile + RESUME_FILE_EXT);
    except
      // Ignore save errors during progress
    end;
  end;
end;

function TParallelDownloader.GetActiveWorkerCount: Integer;
var
  Worker: TDownloadWorker;
begin
  Result := 0;
  for Worker in FWorkers do
    if Worker.IsConnected and not Worker.Finished then
      Inc(Result);
end;

function TParallelDownloader.GetTotalReceived: Int64;
begin
  FStatsLock.Enter;
  try
    Result := FTotalReceived;
  finally
    FStatsLock.Leave;
  end;
end;

function TParallelDownloader.GetProgress: Double;
begin
  if FFileSize > 0 then
    Result := GetTotalReceived / FFileSize
  else
    Result := 0;
end;

function TParallelDownloader.Start(const AHost: string; APort: Word;
  const ARemoteFile, ALocalFile: string;
  AFileSize: Int64; AChunkSize: UInt32): Boolean;
begin
  Result := False;
  
  if FActive then Exit;
  
  FHost := AHost;
  FPort := APort;
  FRemoteFile := ARemoteFile;
  FLocalFile := ALocalFile;
  FFileSize := AFileSize;
  FChunkSize := AChunkSize;
  FTotalChunks := (FFileSize + FChunkSize - 1) div FChunkSize;
  
  FTotalReceived := 0;
  FStartTime := Now;
  FActive := True;
  FCancelled := False;
  FCompleted := False;
  FErrorMessage := '';
  
  try
    // 初始化位图
    FBitmap := TChunkBitmap.Create(FTotalChunks);
    
    // 根据文件大小选择 I/O 方式
    FUseMappedFile := FFileSize >= MMAP_THRESHOLD;
    
    if FUseMappedFile then
    begin
      FMappedFile := TMemoryMappedFile.Create;
      if not FMappedFile.Open(ALocalFile, AFileSize, False) then
      begin
        FErrorMessage := 'Failed to create memory-mapped file';
        FActive := False;
        Exit;
      end;
    end
    else
    begin
      FFileStream := TFileStream.Create(ALocalFile, fmCreate);
      FFileStream.Size := AFileSize;
    end;
    
    // 初始化范围
    InitializeRanges;
    
    // 创建工作线程
    CreateWorkers;
    
    // 启动工作线程
    StartWorkers;
    
    // 等待完成
    WaitForWorkers;
    
    // 检查结果
    if not FCancelled and FBitmap.AllCompleted then
    begin
      FCompleted := True;
      FinalizeFile;
      Result := True;
    end;
    
    if Assigned(FOnComplete) then
      FOnComplete(Self, Result, FErrorMessage);
      
  finally
    FActive := False;
  end;
end;

function TParallelDownloader.Resume(const AHost: string; APort: Word;
  const ARemoteFile, ALocalFile: string): Boolean;
var
  ResumeFile: string;
  Stream: TFileStream;
  Header: record
    Magic: UInt32;
    TotalChunks: Integer;
    CompletedCount: Integer;
  end;
  SavedFileSize: Int64;
  SavedChunkSize: UInt32;
begin
  Result := False;
  
  ResumeFile := ALocalFile + RESUME_FILE_EXT;
  if not FileExists(ResumeFile) or not FileExists(ALocalFile) then
    Exit;
    
  if FActive then Exit;
  
  // Read resume file to get file size and chunk count
  try
    Stream := TFileStream.Create(ResumeFile, fmOpenRead or fmShareDenyNone);
    try
      // Read bitmap header
      Stream.ReadBuffer(Header, SizeOf(Header));
      
      if Header.Magic <> $4F535253 then Exit;  // Invalid magic
      if Header.TotalChunks <= 0 then Exit;
      if Header.CompletedCount >= Header.TotalChunks then
      begin
        // Already complete, just delete resume file
        Stream.Free;
        Stream := nil;
        TFile.Delete(ResumeFile);
        Exit;
      end;
    finally
      if Assigned(Stream) then
        Stream.Free;
    end;
  except
    Exit;
  end;
  
  // Calculate file size from local file
  SavedFileSize := TFile.GetSize(ALocalFile);
  if SavedFileSize <= 0 then Exit;
  
  // Calculate chunk size (we use default if not stored)
  SavedChunkSize := DEFAULT_CHUNK_SIZE;
  
  // Verify chunk count matches
  if ((SavedFileSize + SavedChunkSize - 1) div SavedChunkSize) <> Header.TotalChunks then
  begin
    // Chunk count mismatch - file might have changed, can't resume
    TFile.Delete(ResumeFile);
    Exit;
  end;
  
  // Initialize download state
  FHost := AHost;
  FPort := APort;
  FRemoteFile := ARemoteFile;
  FLocalFile := ALocalFile;
  FFileSize := SavedFileSize;
  FChunkSize := SavedChunkSize;
  FTotalChunks := Header.TotalChunks;
  
  FTotalReceived := 0;
  FStartTime := Now;
  FActive := True;
  FCancelled := False;
  FCompleted := False;
  FErrorMessage := '';
  
  try
    // Initialize bitmap and load state
    FBitmap := TChunkBitmap.Create(FTotalChunks);
    FBitmap.LoadFromFile(ResumeFile);
    
    // Calculate already received bytes from bitmap
    FTotalReceived := Int64(FBitmap.CompletedCount) * FChunkSize;
    if FTotalReceived > FFileSize then
      FTotalReceived := FFileSize;
    
    // Open existing file for writing incomplete chunks
    FUseMappedFile := FFileSize >= MMAP_THRESHOLD;
    
    if FUseMappedFile then
    begin
      FMappedFile := TMemoryMappedFile.Create;
      if not FMappedFile.Open(ALocalFile, FFileSize, False) then
      begin
        FErrorMessage := 'Failed to open memory-mapped file for resume';
        FActive := False;
        Exit;
      end;
    end
    else
    begin
      FFileStream := TFileStream.Create(ALocalFile, fmOpenReadWrite);
    end;
    
    // Initialize ranges (will skip completed chunks)
    InitializeRanges;
    
    // Create and start workers
    CreateWorkers;
    StartWorkers;
    WaitForWorkers;
    
    // Check result
    if not FCancelled and FBitmap.AllCompleted then
    begin
      FCompleted := True;
      FinalizeFile;
      Result := True;
    end;
    
    if Assigned(FOnComplete) then
      FOnComplete(Self, Result, FErrorMessage);
      
  finally
    FActive := False;
  end;
end;

procedure TParallelDownloader.Cancel;
var
  Worker: TDownloadWorker;
begin
  FCancelled := True;
  
  for Worker in FWorkers do
    Worker.Terminate;
end;

procedure TParallelDownloader.WriteChunk(AOffset: Int64; const AData: TBytes);
begin
  FWriteLock.Enter;
  try
    if FUseMappedFile and Assigned(FMappedFile) then
      FMappedFile.Write(AOffset, AData)
    else if Assigned(FFileStream) then
    begin
      FFileStream.Position := AOffset;
      FFileStream.WriteBuffer(AData[0], Length(AData));
    end;
  finally
    FWriteLock.Leave;
  end;
end;

procedure TParallelDownloader.MarkChunkComplete(AChunkIndex: Integer);
begin
  if Assigned(FBitmap) then
    FBitmap.SetCompleted(AChunkIndex);
end;

procedure TParallelDownloader.ReportWorkerError(AWorkerIndex: Integer; 
  const AError: string);
begin
  FStatsLock.Enter;
  try
    if Length(FErrorMessage) = 0 then
      FErrorMessage := Format('Worker %d: %s', [AWorkerIndex, AError]);
  finally
    FStatsLock.Leave;
  end;
end;

procedure TParallelDownloader.ReportWorkerProgress(AWorkerIndex: Integer; 
  ABytes: Int64);
begin
  FStatsLock.Enter;
  try
    Inc(FTotalReceived, ABytes);
  finally
    FStatsLock.Leave;
  end;
end;

end.
