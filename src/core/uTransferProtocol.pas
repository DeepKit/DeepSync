unit uTransferProtocol;

{*******************************************************************************
  DeepSync - Transfer Protocol Definitions
  
  定义 TCP 分块传输协议，支持：
  - 64KB 分块传输
  - 断点续传
  - ZLIB 压缩
  - CRC32 校验
  
  协议版本: 1.0
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Hash;

const
  // 协议版本
  TRANSFER_PROTOCOL_VERSION = 1;
  
  // 分块大小: 64KB
  DEFAULT_CHUNK_SIZE = 64 * 1024;
  
  // 最大文件名长度
  MAX_FILENAME_LENGTH = 512;
  
  // 魔数用于协议识别
  TRANSFER_MAGIC: UInt32 = $4F534654; // 'OSFT' - DeepSync File Transfer
  
  // 超时设置(毫秒)
  CONNECT_TIMEOUT_MS = 5000;
  READ_TIMEOUT_MS = 30000;
  WRITE_TIMEOUT_MS = 30000;
  
  // 最大单包负载大小(防止异常包导致内存暴涨)
  MAX_TRANSFER_PAYLOAD = 16 * 1024 * 1024; // 16MB

type
  // 传输包类型
  TTransferPacketType = (
    tptHandshake = 1,       // 握手请求
    tptHandshakeAck = 2,    // 握手确认
    tptFileHeader = 10,     // 文件头信息
    tptFileHeaderAck = 11,  // 文件头确认
    tptFileChunk = 20,      // 文件分块数据
    tptFileChunkAck = 21,   // 分块接收确认
    tptFileResume = 30,     // 断点续传请求
    tptFileResumeAck = 31,  // 断点续传响应
    tptFileComplete = 40,   // 文件传输完成
    tptFileCompleteAck = 41,// 完成确认
    tptFileCancel = 50,     // 取消传输
    tptError = 99           // 错误包
  );
  
  // 传输状态
  TTransferState = (
    tsIdle,           // 空闲
    tsConnecting,     // 连接中
    tsHandshaking,    // 握手中
    tsSendingHeader,  // 发送文件头
    tsTransferring,   // 传输中
    tsPaused,         // 暂停
    tsResuming,       // 恢复中
    tsCompleting,     // 完成中
    tsCompleted,      // 已完成
    tsCancelled,      // 已取消
    tsError           // 错误
  );
  
  // 压缩类型
  TCompressionType = (
    ctNone = 0,       // 无压缩
    ctZLib = 1        // ZLIB 压缩
  );
  
  // 传输协议包头 (固定 16 字节)
  TTransferPacketHeader = packed record
    Magic: UInt32;           // 魔数 'OSFT'
    Version: Byte;           // 协议版本
    PacketType: Byte;        // 包类型
    Flags: UInt16;           // 标志位
    PayloadSize: UInt32;     // 数据负载大小
    Checksum: UInt32;        // 负载 CRC32 校验
  end;
  
  // 握手请求数据
  THandshakeData = packed record
    ProtocolVersion: Byte;
    DeviceID: array[0..31] of AnsiChar;  // 设备 ID (32字节)
    DeviceName: array[0..63] of AnsiChar; // 设备名称 (64字节)
    Capabilities: UInt32;    // 功能标志 (支持压缩等)
  end;
  
  // 文件头信息
  TFileHeaderData = packed record
    TransferID: array[0..15] of Byte; // 传输 ID (GUID)
    FileSize: Int64;         // 文件大小
    FileName: array[0..MAX_FILENAME_LENGTH-1] of WideChar; // 文件名 (Unicode)
    FileHash: array[0..31] of Byte; // MD5 或 SHA256 哈希
    ChunkSize: UInt32;       // 分块大小
    TotalChunks: UInt32;     // 总分块数
    Compression: Byte;       // 压缩类型
    Reserved: array[0..6] of Byte;
  end;
  
  // 文件分块数据头
  TFileChunkHeader = packed record
    TransferID: array[0..15] of Byte; // 传输 ID
    ChunkIndex: UInt32;      // 分块索引 (从0开始)
    ChunkOffset: Int64;      // 在文件中的偏移
    ChunkSize: UInt32;       // 分块数据大小
    UncompressedSize: UInt32;// 解压后大小 (压缩时使用)
    Checksum: UInt32;        // 分块数据 CRC32
  end;
  
  // 分块确认
  TFileChunkAck = packed record
    TransferID: array[0..15] of Byte;
    ChunkIndex: UInt32;
    Status: Byte;            // 0=成功, 1=校验失败需重传
    Reserved: array[0..2] of Byte;
  end;
  
  // 断点续传请求
  TFileResumeData = packed record
    TransferID: array[0..15] of Byte;
    ReceivedBytes: Int64;    // 已接收字节数
    LastChunkIndex: UInt32;  // 最后成功接收的分块索引
    FileHash: array[0..31] of Byte; // 部分文件哈希 (验证用)
  end;
  
  // 断点续传响应
  TFileResumeAck = packed record
    TransferID: array[0..15] of Byte;
    AcceptResume: Byte;      // 0=拒绝(重新开始), 1=接受
    ResumeFromChunk: UInt32; // 从哪个分块继续
    Reserved: array[0..2] of Byte;
  end;
  
  // 传输完成数据
  TFileCompleteData = packed record
    TransferID: array[0..15] of Byte;
    TotalBytes: Int64;
    TotalChunks: UInt32;
    FinalHash: array[0..31] of Byte; // 完整文件哈希
  end;
  
  // 错误数据
  TTransferErrorData = packed record
    TransferID: array[0..15] of Byte;
    ErrorCode: UInt32;
    ErrorMessage: array[0..255] of AnsiChar;
  end;

  // 传输进度回调
  TTransferProgressEvent = procedure(Sender: TObject; const TransferID: TGUID;
    BytesSent, TotalBytes: Int64; ChunkIndex, TotalChunks: UInt32) of object;
  
  // 传输状态变化回调
  TTransferStateChangeEvent = procedure(Sender: TObject; const TransferID: TGUID;
    OldState, NewState: TTransferState) of object;
  
  // 传输错误回调
  TTransferErrorEvent = procedure(Sender: TObject; const TransferID: TGUID;
    ErrorCode: Integer; const ErrorMessage: string) of object;

// 辅助函数
function CalcCRC32(const Data: TBytes): UInt32; overload;
function CalcCRC32(const Data: Pointer; Size: Integer): UInt32; overload;
function GUIDToTransferID(const AGUID: TGUID): TBytes;
function TransferIDToGUID(const ATransferID: array of Byte): TGUID;
function GenerateTransferID: TGUID;
function TransferStateToString(AState: TTransferState): string;
function PacketTypeToString(AType: TTransferPacketType): string;
function IsCompressibleFile(const AFileName: string): Boolean;

implementation

uses
  System.ZLib;

// CRC32 查找表
var
  CRC32Table: array[0..255] of UInt32;
  CRC32TableInitialized: Boolean = False;

procedure InitCRC32Table;
var
  I, J: Integer;
  CRC: UInt32;
begin
  if CRC32TableInitialized then Exit;
  
  for I := 0 to 255 do
  begin
    CRC := I;
    for J := 0 to 7 do
    begin
      if (CRC and 1) <> 0 then
        CRC := (CRC shr 1) xor $EDB88320
      else
        CRC := CRC shr 1;
    end;
    CRC32Table[I] := CRC;
  end;
  CRC32TableInitialized := True;
end;

function CalcCRC32(const Data: Pointer; Size: Integer): UInt32;
var
  I: Integer;
  P: PByte;
begin
  InitCRC32Table;
  Result := $FFFFFFFF;
  P := Data;
  for I := 0 to Size - 1 do
  begin
    Result := CRC32Table[(Result xor P^) and $FF] xor (Result shr 8);
    Inc(P);
  end;
  Result := Result xor $FFFFFFFF;
end;

function CalcCRC32(const Data: TBytes): UInt32;
begin
  if Length(Data) = 0 then
    Result := 0
  else
    Result := CalcCRC32(@Data[0], Length(Data));
end;

function GUIDToTransferID(const AGUID: TGUID): TBytes;
begin
  SetLength(Result, 16);
  Move(AGUID, Result[0], 16);
end;

function TransferIDToGUID(const ATransferID: array of Byte): TGUID;
begin
  if Length(ATransferID) >= 16 then
    Move(ATransferID[0], Result, 16)
  else
    Result := TGUID.Empty;
end;

function GenerateTransferID: TGUID;
begin
  CreateGUID(Result);
end;

function TransferStateToString(AState: TTransferState): string;
begin
  case AState of
    tsIdle:         Result := 'Idle';
    tsConnecting:   Result := 'Connecting';
    tsHandshaking:  Result := 'Handshaking';
    tsSendingHeader:Result := 'SendingHeader';
    tsTransferring: Result := 'Transferring';
    tsPaused:       Result := 'Paused';
    tsResuming:     Result := 'Resuming';
    tsCompleting:   Result := 'Completing';
    tsCompleted:    Result := 'Completed';
    tsCancelled:    Result := 'Cancelled';
    tsError:        Result := 'Error';
  else
    Result := 'Unknown';
  end;
end;

function PacketTypeToString(AType: TTransferPacketType): string;
begin
  case AType of
    tptHandshake:       Result := 'Handshake';
    tptHandshakeAck:    Result := 'HandshakeAck';
    tptFileHeader:      Result := 'FileHeader';
    tptFileHeaderAck:   Result := 'FileHeaderAck';
    tptFileChunk:       Result := 'FileChunk';
    tptFileChunkAck:    Result := 'FileChunkAck';
    tptFileResume:      Result := 'FileResume';
    tptFileResumeAck:   Result := 'FileResumeAck';
    tptFileComplete:    Result := 'FileComplete';
    tptFileCompleteAck: Result := 'FileCompleteAck';
    tptFileCancel:      Result := 'FileCancel';
    tptError:           Result := 'Error';
  else
    Result := 'Unknown';
  end;
end;

function IsCompressibleFile(const AFileName: string): Boolean;
const
  // 已压缩格式，不需要再压缩
  COMPRESSED_EXTENSIONS: array[0..19] of string = (
    '.zip', '.rar', '.7z', '.gz', '.bz2', '.xz',
    '.jpg', '.jpeg', '.png', '.gif', '.webp',
    '.mp3', '.mp4', '.avi', '.mkv', '.mov',
    '.pdf', '.docx', '.xlsx', '.pptx'
  );
  // 可压缩格式
  COMPRESSIBLE_EXTENSIONS: array[0..14] of string = (
    '.txt', '.log', '.csv', '.json', '.xml', '.html', '.htm',
    '.pas', '.dpr', '.c', '.cpp', '.h', '.py', '.js', '.css'
  );
var
  Ext: string;
  I: Integer;
begin
  Ext := LowerCase(ExtractFileExt(AFileName));
  
  // 检查是否已压缩
  for I := Low(COMPRESSED_EXTENSIONS) to High(COMPRESSED_EXTENSIONS) do
    if Ext = COMPRESSED_EXTENSIONS[I] then
      Exit(False);
  
  // 检查是否可压缩
  for I := Low(COMPRESSIBLE_EXTENSIONS) to High(COMPRESSIBLE_EXTENSIONS) do
    if Ext = COMPRESSIBLE_EXTENSIONS[I] then
      Exit(True);
  
  // 默认不压缩（保守策略）
  Result := False;
end;

end.
