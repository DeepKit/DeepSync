# DeepSync API Reference

**Version**: v1.1.1-dev  
**Last Updated**: 2026-03-26

---

## Overview

This document describes the public APIs provided by DeepSync core modules:
- **Quick Share Manager** - File and text quick transfer
- **Screen Share Protocol** - Screen capture and streaming
- **Transfer Protocol** - Low-level transfer protocol
- **Connection Manager** - Device connection management
- **Parallel Transfer** - Multi-threaded large file transfer

### Implementation Status Notes

- `TQuickShareTransferMode.qtmDirect` currently logs not implemented and falls back to local copy flow.
- `uConnectionManager` now supports signaling-based WebRTC/P2P connect flow; `ctWebRTC` is only selectable when `LocalDeviceID + SignalingServerURL` are configured.
- `uSyncScreenShare` / `uSyncthingRelay` now expose the same signaling-based P2P path to the screen-share flow when `WebRTC.SignalingServerURL` is configured; direct TCP remains first choice.
- `uSyncthingRelay` currently does not implement Relay protocol tunneling (`relay://`), but screen-share Relay devices now surface explicit “signaling required�?/ “WebRTC/P2P fallback failed�?reasons instead of a generic connect failure.
- `uScreenCapture` / `uAudioCapture` now expose `IsSupported`; non-Windows targets currently compile with explicit degraded stubs rather than full screen/audio capture support.
- `uSyncthingRelay.TDirectConnection` now exposes `IsSupported`; non-Windows targets currently compile with explicit degraded direct-TCP behavior rather than full direct socket support.
- `TAliyunDriveClient` includes resumable interface declarations, but multipart/range methods remain unimplemented.
- `uGoogleDriveClient` is now wired into the main cloud-task creation/execution flow.

---

## Quick Share Manager

### Unit: `uQuickShareManager`

The Quick Share Manager handles file and text transfers between devices.

### Types

```pascal
TQuickShareType = (qstFile, qstText);
TQuickSharePriority = (qspNormal, qspHigh, qspUrgent);
TQuickShareStatus = (qssQueued, qssTransferring, qssCompleted, qssFailed);
TQuickShareTransferMode = (qtmSyncthing, qtmDirect);

TQuickShareItem = class
  property ID: string;
  property ShareType: TQuickShareType;
  property FileName: string;
  property FilePath: string;
  property TextContent: string;
  property SenderDevice: string;
  property Timestamp: TDateTime;
  property FileSize: Int64;
  property IsReceived: Boolean;
  property Priority: TQuickSharePriority;
  property Status: TQuickShareStatus;
end;
```

### TQuickShareManager

#### Constructor

```pascal
constructor Create(const ABasePath: string; const AEnableBackgroundThreads: Boolean = True);
```

Creates a new Quick Share Manager.
- `ABasePath`: Base directory for storing quick share files
- `AEnableBackgroundThreads`: Enable background file monitoring (default: True)

#### Methods

**SendFile**
```pascal
function SendFile(const FilePath: string; 
  Priority: TQuickSharePriority = qspUrgent): Boolean;
```
Sends a single file. Returns True if successfully queued.

**SendFiles**
```pascal
function SendFiles(const FilePaths: TArray<string>; 
  Priority: TQuickSharePriority = qspUrgent): Boolean;
```
Sends multiple files at once.

**SendText**
```pascal
function SendText(const Text: string; const Title: string = ''; 
  Priority: TQuickSharePriority = qspUrgent): Boolean;
```
Sends text content with optional title.

**SendFileUrgent / SendTextUrgent**
```pascal
function SendFileUrgent(const FilePath: string): Boolean;
function SendTextUrgent(const Text: string; const Title: string = ''): Boolean;
```
Send with highest priority (jumps to front of queue).

**GetReceivedItems / GetSentItems / GetQueuedItems**
```pascal
function GetReceivedItems: TArray<TQuickShareItem>;
function GetSentItems: TArray<TQuickShareItem>;
function GetQueuedItems: TArray<TQuickShareItem>;
```
Retrieve hiDeepDeepDeepDeepDeepStory and queue items.

**DeleteHiDeepDeepDeepDeepDeepStoryItem / ResendHiDeepDeepDeepDeepDeepStoryItem**
```pascal
function DeleteHiDeepDeepDeepDeepDeepStoryItem(const AID: string): Boolean;
function ResendHiDeepDeepDeepDeepDeepStoryItem(const AID: string): Boolean;
```
Manage hiDeepDeepDeepDeepDeepStory items.

**ClearHiDeepDeepDeepDeepDeepStory / ClearQueue**
```pascal
procedure ClearHiDeepDeepDeepDeepDeepStory;
procedure ClearQueue;
```
Clear all hiDeepDeepDeepDeepDeepStory or pending queue items.

#### Properties

```pascal
property QuickSharePath: string;           // Storage path
property TransferMode: TQuickShareTransferMode; // Transfer mode
```

#### Events

```pascal
property OnReceived: TOnQuickShareReceived;  // Item received
property OnProgress: TOnQuickShareProgress;  // Transfer progress
property OnError: TOnQuickShareError;        // Error occurred
property OnLog: TOnQuickShareLog;            // Log message
```

---

## Screen Share Protocol

### Unit: `uScreenShareProtocol`

Defines the screen sharing communication protocol (OSSP).

### Constants

```pascal
PACKET_MAGIC = $4F53;              // 'OS' for DeepSync
PACKET_VERSION = 1;
MAX_PACKET_SIZE = 1024 * 1024;     // 1MB max packet
```

### Types

```pascal
TFrameType = (
  ftKeyFrame,      // Full JPEG key frame
  ftDeltaFrame,    // Delta frame (changed region only)
  ftAudio,         // Audio data
  ftCursor,        // Multi-cursor data (normalized coords + device/nickname)
  ftControl,       // Control message
  ftHeartbeat      // Heartbeat keepalive
);

TControlCommand = (
  ccRequestKeyFrame,  // Request key frame
  ccPause,            // Pause
  ccResume,           // Resume
  ccSetQuality,       // Set quality
  ccSetFrameRate,     // Set frame rate
  ccDisconnect        // Disconnect
);

TScreenSharePacket = record
  FrameType: TFrameType;
  Timestamp: UInt64;
  SequenceNum: UInt32;
  DataSize: UInt32;
  Data: TBytes;
  // Delta frame only:
  RegionX, RegionY: UInt16;
  RegionW, RegionH: UInt16;

  function Serialize: TBytes;
  class function Deserialize(const AData: TBytes;
    out APacket: TScreenSharePacket): Boolean; static;
end;
```

### TPacketBuilder

Builds protocol packets for transmission.

```pascal
function BuildKeyFrame(const AJpegData: TBytes): TBytes;
function BuildDeltaFrame(const AJpegData: TBytes; X, Y, W, H: Integer): TBytes;
function BuildAudioPacket(const AAudioData: TBytes): TBytes;
function BuildCursorPacket(const ADeviceID, ANickname: string; AXNorm, AYNorm: Single): TBytes;
function BuildControlPacket(ACommand: TControlCommand; AValue: Integer = 0): TBytes;
function BuildHeartbeat: TBytes;
```

### TPacketParser

Parses incoming protocol data.

```pascal
procedure AddData(const AData: TBytes);
function TryParsePacket(out APacket: TScreenSharePacket): Boolean;
procedure Clear;
```

### TDeltaEncoder

Delta encoding �?only transmits changed screen regions.

```pascal
function DetectChangedRegions(const ACurrentFrame: TBytes;
  AWidth, AHeight: Integer): TArray<TRect>;
procedure UpdateLastFrame(const AFrame: TBytes; AWidth, AHeight: Integer);
procedure Reset;
property BlockSize: Integer;
property ChangeThreshold: Integer;
```

---

## Cloud Storage

### Units: `uCloudStorageInterface`, `uS3Client`, `uS3SyncProvider`, `uCloudStorageFactory`

S3-compatible cloud storage client and sync provider, plus OneDrive/BaiduPan/AliyunDrive clients.

#### Quick Start (Code)
```pascal
uses uCloudStorageFactory, uS3Client, uS3SyncProvider;

var
  Storage: ICloudStorage;
  Config: TS3Config;
  Sync: TS3SyncProvider;
  R: TCloudResult;
begin
  Config := TS3ConfigBuilder.Create
    .Provider(s3pAWS)
    .AccessKey('AKID')
    .SecretKey('SECRET')
    .Region('us-east-1')
    .Endpoint('s3.us-east-1.amazonaws.com')
    .UseSSL(True)
    .Build;

  Storage := TCloudStorageFactory.CreateS3(Config);
  R := Storage.TestConnection;
  // ... handle R.Success

  Sync := TS3SyncProvider.Create(Storage as TS3Client, 'my-bucket');
  try
    // Local �?S3 example
    var Result := Sync.Sync('D:\\data', 'backup/');
  finally
    Sync.Free;
  end;
end;
```

#### Notes
- Credentials are kept in-memory using DPAPI/AES (Windows) via DeepBase.Security.
- Multipart upload is automatically used for files over `MultipartThreshold` (default 100MB).
- `TS3Client.DeleteObjects` uses S3 batch delete API (`?delete`) with Content-MD5.
- Cancellation is thread-safe; multipart uploads are aborted on errors.
- Current flow status:
  - S3 / OneDrive / BaiduPan: integrated in cloud task execution path.
  - AliyunDrive: basic operations available; resumable/range methods pending.
  - GoogleDrive: integrated in cloud task UI / factory / execution path.

---

## Transfer Protocol

### Unit: `uTransferProtocol`

Low-level transfer protocol definitions.

### Constants

```pascal
TRANSFER_PROTOCOL_VERSION = 1;
DEFAULT_CHUNK_SIZE = 64 * 1024;    // 64KB chunks
MAX_FILENAME_LENGTH = 512;
TRANSFER_MAGIC = $4F534654;         // 'OSFT'
CONNECT_TIMEOUT_MS = 5000;
READ_TIMEOUT_MS = 30000;
WRITE_TIMEOUT_MS = 30000;
```

### Types

```pascal
TTransferPacketType = (
  tptHandshake = 1,
  tptHandshakeAck = 2,
  tptFileHeader = 10,
  tptFileHeaderAck = 11,
  tptFileChunk = 20,
  tptFileChunkAck = 21,
  tptFileResume = 30,
  tptFileResumeAck = 31,
  tptFileComplete = 40,
  tptFileCompleteAck = 41,
  tptFileCancel = 50,
  tptError = 99
);

TTransferState = (
  tsIdle, tsConnecting, tsHandshaking, tsSendingHeader,
  tsTransferring, tsPaused, tsResuming, tsCompleting,
  tsCompleted, tsCancelled, tsError
);

TTransferPacketHeader = packed record
  Magic: UInt32;
  Version: Byte;
  PacketType: Byte;
  Flags: UInt16;
  PayloadSize: UInt32;
  Checksum: UInt32;
end;
```

### Helper Functions

```pascal
function CalcCRC32(const Data: TBytes): UInt32;
function CalcCRC32(const Data: Pointer; Size: Integer): UInt32;
```
Calculate CRC32 checksum for data integrity.

```pascal
function GUIDToTransferID(const AGUID: TGUID): TBytes;
function TransferIDToGUID(const ATransferID: array of Byte): TGUID;
function GenerateTransferID: TGUID;
```
Transfer ID conversion utilities.

```pascal
function TransferStateToString(AState: TTransferState): string;
function PacketTypeToString(AType: TTransferPacketType): string;
function IsCompressibleFile(const AFileName: string): Boolean;
```
Utility functions.

---

## Connection Manager

### Unit: `uConnectionManager`

Manages device connections with automatic fallback.

> Note: `ctWebRTC` now uses a signaling-based P2P backend. It requires `LocalDeviceID` and `SignalingServerURL`; otherwise `FindBestConnection` will skip WebRTC.

### Types

```pascal
TConnectionType = (
  ctNone,        // No connection
  ctTCPDirect,   // TCP direct connection
  ctWebRTC,      // WebRTC / P2P direct connection
  ctSyncthing    // Syncthing relay
);

TDeviceInfo = record
  DeviceID: string;
  DeviceName: string;
  IPAddress: string;
  TCPPort: Word;
  WebRTCAvailable: Boolean;
  SyncthingAvailable: Boolean;
  LastSeen: TDateTime;
  Latency: Integer;
end;

TConnectionResult = record
  Success: Boolean;
  ConnectionType: TConnectionType;
  ErrorMessage: string;
  ConnectTime: Integer;
end;
```

### TConnectionManager

#### Methods

**Device Management**
```pascal
procedure RegisterDevice(const ADevice: TDeviceInfo);
procedure UpdateDeviceAddress(const ADeviceID, AIPAddress: string; APort: Word);
procedure RemoveDevice(const ADeviceID: string);
function GetDevice(const ADeviceID: string): TDeviceInfo;
function GetAllDevices: TArray<TDeviceInfo>;
function IsDeviceOnline(const ADeviceID: string): Boolean;
```

**Connection Management**
```pascal
function Connect(const ADeviceID: string): TConnectionResult;
function GetConnectionType(const ADeviceID: string): TConnectionType;
procedure Disconnect(const ADeviceID: string);
procedure DisconnectAll;
function HasWebRTCSignaling: Boolean;
```

**Connection Testing**
```pascal
function PingDevice(const ADeviceID: string): Integer;
function FindBestConnection(const ADeviceID: string): TConnectionType;
```

#### Properties

```pascal
property TCPTimeout: Integer;     // TCP connection timeout (ms)
property WebRTCTimeout: Integer;  // WebRTC connection timeout (ms)
property SignalPollInterval: Integer;   // signaling poll interval (ms)
property LocalDeviceID: string;         // local signaling identity
property SignalingServerURL: string;    // signaling server base URL
```

#### Events

```pascal
property OnConnectionStateChange: TConnectionStateEvent;
```

### Helper Functions

```pascal
function ConnectionTypeToString(AType: TConnectionType): string;
function GetLocalIPAddress: string;
function IsPrivateIP(const AIP: string): Boolean;
```

---

## Parallel Transfer

### Unit: `uParallelTransfer`

Multi-threaded parallel file transfer for large files.

### Constants

```pascal
DEFAULT_THREAD_COUNT = 4;
MAX_THREAD_COUNT = 8;
MIN_THREAD_COUNT = 1;
MMAP_THRESHOLD = 10 * 1024 * 1024;  // 10MB
MIN_RANGE_SIZE = 1 * 1024 * 1024;   // 1MB
RESUME_FILE_EXT = '.osresum';
```

### Types

```pascal
TRangeStatus = (rsIdle, rsDownloading, rsCompleted, rsError);

TChunkRange = record
  RangeIndex: Integer;
  StartOffset: Int64;
  EndOffset: Int64;
  BytesReceived: Int64;
  Status: TRangeStatus;
  ErrorCount: Integer;
  LastSpeed: Double;
  
  function TotalSize: Int64;
  function RemainingSize: Int64;
  function Progress: Double;
  function IsComplete: Boolean;
end;
```

### TChunkBitmap

Tracks completed chunks for resume support.

```pascal
constructor Create(ATotalChunks: Integer);
procedure SetCompleted(AChunkIndex: Integer);
function IsCompleted(AChunkIndex: Integer): Boolean;
procedure SaveToFile(const AFileName: string);
procedure LoadFromFile(const AFileName: string);
procedure Clear;
function AllCompleted: Boolean;
function GetNextIncompleteChunk(AStartFrom: Integer = 0): Integer;
```

### TMemoryMappedFile

Memory-mapped file I/O for large files.

```pascal
constructor Create;
function Open(const AFileName: string; ASize: Int64; AReadOnly: Boolean = False): Boolean;
procedure Close;
function Write(AOffset: Int64; const AData: TBytes): Boolean;
function Read(AOffset: Int64; ASize: Integer): TBytes;
function IsOpen: Boolean;
```

### TParallelDownloader

Multi-threaded download manager.

```pascal
constructor Create;
destructor Destroy;

procedure Initialize(const AHost: string; APort: Word; 
  const ARemoteFile, ALocalFile: string; AFileSize: Int64);
procedure Start;
procedure Cancel;
procedure Pause;
procedure Resume;

property ThreadCount: Integer;
property Progress: Double;
property CurrentSpeed: Double;
property Active: Boolean;
property Completed: Boolean;

property OnProgress: TParallelProgressEvent;
property OnComplete: TParallelCompleteEvent;
```

---

## Thumbnail Generator

### Unit: `uThumbnailGenerator`

Generates thumbnails for file previews.

### Constants

```pascal
DEFAULT_THUMBNAIL_SIZE = 64;
MAX_THUMBNAIL_SIZE = 256;
THUMBNAIL_QUALITY = 80;
```

### Types

```pascal
TFileCategory = (
  fcUnknown, fcImage, fcVideo, fcAudio,
  fcDocument, fcArchive, fcCode, fcExecutable
);

TThumbnailRequest = record
  FilePath: string;
  Width, Height: Integer;
  Tag: NativeInt;
end;

TThumbnailResult = record
  FilePath: string;
  Bitmap: TBitmap;
  Success: Boolean;
  ErrorMessage: string;
  Tag: NativeInt;
  FromCache: Boolean;
end;
```

### TThumbnailGenerator

```pascal
constructor Create(const ACacheDir: string = '');

// Synchronous generation
function GetThumbnail(const AFilePath: string; 
  AWidth: Integer = 0; AHeight: Integer = 0): TBitmap;

// Asynchronous generation
procedure RequestThumbnail(const AFilePath: string; ATag: NativeInt = 0;
  AWidth: Integer = 0; AHeight: Integer = 0);
procedure RequestThumbnails(const AFilePaths: TArray<string>; 
  AWidth: Integer = 0; AHeight: Integer = 0);

// Cache management
procedure ClearMemoryCache;
procedure ClearDiskCache;
function GetCacheSize: Int64;

// Utility methods
class function GetFileCategory(const AFilePath: string): TFileCategory;
class function CanGenerateThumbnail(const AFilePath: string): Boolean;

property DefaultSize: Integer;
property MaxMemoryCacheItems: Integer;
property OnThumbnailReady: TThumbnailCallback;
```

### Global Instance

```pascal
function ThumbnailGen: TThumbnailGenerator;  // Thread-safe singleton
```

---

## Adaptive Encoder

### Unit: `uAdaptiveEncoder`

Adaptive screen encoder with dynamic quality adjustment.

### Types

```pascal
TEncoderProfile = (
  epLowBandwidth,   // 15 FPS, 40% quality
  epBalanced,       // 24 FPS, 60% quality  
  epHighQuality,    // 30 FPS, 80% quality
  epCustom          // Custom settings
);

TEncoderStats = record
  AverageFPS: Double;
  AverageBitrate: Int64;
  FrameDropCount: Integer;
  EncodeTimeMs: Double;
end;
```

### TAdaptiveEncoder

```pascal
constructor Create;

procedure SetProfile(AProfile: TEncoderProfile);
procedure SetCustomSettings(AFPS: Integer; AQuality: Integer);
function EncodeFrame(ABitmap: TBitmap): TBytes;
function GetStats: TEncoderStats;

procedure AdaptToNetwork(ALatencyMs: Integer; ABandwidthBps: Int64);
procedure Reset;

property CurrentFPS: Integer;
property CurrentQuality: Integer;
property Profile: TEncoderProfile;
```

---

## Error Codes

Common error codes used across modules:

| Code | Name | Description |
|------|------|-------------|
| 0 | ERR_NONE | No error |
| 1 | ERR_CONNECTION_FAILED | Connection failed |
| 2 | ERR_TIMEOUT | Operation timeout |
| 3 | ERR_FILE_NOT_FOUND | File not found |
| 4 | ERR_PERMISSION_DENIED | Permission denied |
| 5 | ERR_DISK_FULL | Disk full |
| 6 | ERR_CHECKSUM_MISMATCH | CRC checksum mismatch |
| 7 | ERR_PROTOCOL_ERROR | Protocol error |
| 8 | ERR_CANCELLED | Operation cancelled |
| 9 | ERR_ALREADY_EXISTS | File already exists |
| 10 | ERR_INVALID_STATE | Invalid state |

---

## Cloud Storage Clients

DeepSync supports multiple cloud storage providers through a unified interface.

### Common Interface: `ICloudStorage`

All cloud storage clients implement this interface:

```pascal
ICloudStorage = interface
  function GetStorageType: TCloudStorageType;
  function TestConnection: TCloudResult;
  function ListObjects(const ABucket, APrefix: string; const AOptions: TCloudListOptions): TCloudListResult;
  function GetObjectInfo(const ABucket, AKey: string): TCloudObject;
  function ObjectExists(const ABucket, AKey: string): Boolean;
  function DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
  function DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
  function UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
  function UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
  function DeleteObject(const ABucket, AKey: string): TCloudResult;
  function CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
  function CreateDirectory(const ABucket, APath: string): TCloudResult;
  function ListBuckets: TArray<string>;
  procedure SetOnProgress(AEvent: TCloudProgressEvent);
  procedure Cancel;
  procedure Reset;
end;
```

### Unit: `uOneDriveClient`

Microsoft OneDrive client using Microsoft Graph API.

```pascal
TOneDriveConfig = class(TCloudStorageConfig)
  property ClientId: string;
  property RedirectUri: string;
  property AccessToken: string;
  property RefreshToken: string;
  property TokenExpiresAt: TDateTime;
  property DriveId: string;
end;

TOneDriveClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  constructor Create(AConfig: TOneDriveConfig; AOwnsConfig: Boolean = True);
  
  // OAuth2 helpers
  class function BuildAuthorizeUrl(const AClientId, ARedirectUri, ACodeChallenge, AState: string;
    const AScopes: string = 'Files.ReadWrite.All offline_access'): string;
  function ExchangeCodeForToken(const ACode, ACodeVerifier: string): TCloudResult;
  function RefreshAccessToken: TCloudResult;
  
  // OneDrive specific
  function ListChildren(const AItemId: string): TArray<TCloudObject>;
  function GetItemByPath(const APath: string): TCloudObject;
  function GetDelta(var ADeltaLink: string): TArray<TCloudObject>;
  function CreateFolder(const AParentId, AFolderName: string): TCloudResult;
end;
```

### Unit: `uBaiduPanClient`

Baidu Pan (百度网盘) client using Baidu Open API.

```pascal
TBaiduPanConfig = class(TCloudStorageConfig)
  property AppKey: string;
  property SecretKey: string;
  property AccessToken: string;
  property RefreshToken: string;
  property TokenExpiresAt: TDateTime;
  property RemotePath: string;  // Default: /apps/DeepSync
end;

TBaiduPanClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  constructor Create(AConfig: TBaiduPanConfig; AOwnsConfig: Boolean = True);
  
  // OAuth2 helpers
  class function BuildAuthorizeUrl(const AAppKey, ARedirectUri: string;
    const AScope: string = 'basic,netdisk'): string;
  function ExchangeCodeForToken(const ACode: string): TCloudResult;
  function RefreshAccessToken: TCloudResult;
  
  // BaiduPan specific
  function GetUserInfo: TJSONObject;
  function GetQuota: TJSONObject;
  function ListFiles(const APath: string; AStart: Integer = 0; ALimit: Integer = 1000): TArray<TCloudObject>;
  function GetFileMetaByPath(const APath: string): TCloudObject;
  function CreateRemoteFolder(const APath: string): TCloudResult;
end;
```

### Unit: `uAliyunDriveClient`

Aliyun Drive (阿里云盘) client using PDS API.

```pascal
TAliyunDriveConfig = class(TCloudStorageConfig)
  property DomainId: string;
  property DriveId: string;
  property AccessToken: string;
  property RefreshToken: string;
  property TokenExpiresAt: TDateTime;
end;

TAliyunDriveClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  constructor Create(AConfig: TAliyunDriveConfig; AOwnsConfig: Boolean = True);
  
  // OAuth helpers
  class function BuildAuthorizeUrl(const ADomainId, AClientId, ARedirectURI,
    ACodeChallenge, AState: string): string;
  function ExchangeCodeForToken(const ACode, ACodeVerifier, AClientId, ARedirectURI: string): TCloudResult;
  function RefreshAccessToken(const ARefreshToken, AClientId: string): TCloudResult;
  
  // AliyunDrive specific
  function ListChildren(const ADriveId, AParentFileId: string): TArray<TCloudObject>;
  function GetDownloadUrl(const ADriveId, AFileId: string): string;
  function DownloadFileById(const ADriveId, AFileId, ALocalPath: string): TCloudResult;
  function UploadFile(const ADriveId, AParentFileId, AFileName, ALocalPath: string): TCloudUploadResult;
  function CreateFolder(const ADriveId, AParentFileId, AFolderName: string): TCloudResult;
end;
```

### Unit: `uS3Client`

S3-compatible storage client (AWS S3, Aliyun OSS, Tencent COS, MinIO, Huawei OBS).

```pascal
TS3Provider = (s3pAWS, s3pAliyunOSS, s3pTencentCOS, s3pMinIO, s3pHuaweiOBS, s3pCustom);

TS3Config = class(TCloudStorageConfig)
  property Provider: TS3Provider;
  property AccessKeyId: string;
  property SecretAccessKey: string;
  property Endpoint: string;
  property Region: string;
  property UseSSL: Boolean;
  property UsePathStyle: Boolean;
  property SignatureVersion: Integer;  // 2 or 4
  
  class function CreateForProvider(AProvider: TS3Provider; const ARegion: string = ''): TS3Config;
end;

TS3Client = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  constructor Create(AConfig: TS3Config; AOwnsConfig: Boolean = False);
  
  // Implements ICloudStorage and ICloudStorageResumable
  // Uses AWS Signature V4 for authentication
end;
```

---

## Thread Safety

- `TQuickShareManager`: Thread-safe with internal locking
- `TConnectionManager`: Thread-safe with internal locking
- `TParallelDownloader`: Thread-safe, uses worker threads
- `TChunkBitmap`: Thread-safe with internal locking
- `TThumbnailGenerator`: Thread-safe, uses worker thread
- `TOneDriveClient`: Thread-safe with Cancel support
- `TBaiduPanClient`: Thread-safe with Cancel support
- `TAliyunDriveClient`: Thread-safe with Cancel support
- `TS3Client`: Thread-safe with Cancel support
- Global instances: Thread-safe singleton pattern

---

## Version HiDeepDeepDeepDeepDeepStory

| Version | Date | Changes |
|---------|------|---------|
| 1.0.0 | 2025-12-13 | Initial release |
| 1.1.0 | 2025-12-28 | Added cloud storage client APIs (OneDrive, BaiduPan, AliyunDrive, S3) |
