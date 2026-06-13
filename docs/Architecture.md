# DeepSync Architecture Design

**Version**: v1.1.0-rc.2  
**Last Updated**: 2025-12-28

---

## Overview

DeepSync is a cross-device synchronization application built with Delphi FMX, designed for file transfer, text sharing, and screen sharing between devices. The architecture follows a layered design with clear separation of concerns.

---

## System Architecture

```
┌─────────────────────────────────────────────────────────────────�?
�?                       UI Layer (FMX + Skia)                    �?
�? ┌─────────────�?┌────────────────�?┌───────────────────�?      �?
�? �?MainForm    �?�?TFrame         �?�?TFrameOverlayBase �?      �?
�? �?            �?�?DeviceCard     �?�?(Dialog/Settings) �?      �?
�? └─────────────�?└────────────────�?└───────────────────�?      �?
�?                 ┌────────────────�?┌───────────────────�?      �?
�?                 �?TFrame         �?�?TFrameSyncFolder  �?      �?
�?                 �?QuickTransmit  �?�?Manager           �?      �?
�?                 └────────────────�?└───────────────────�?      �?
└─────────────────────────────────────────────────────────────────�?
                              �?
                              �?
┌─────────────────────────────────────────────────────────────────�?
�?                    Manager Layer                                �?
�? ┌─────────────────�?┌─────────────────�?┌──────────────────�?  �?
�? �?QuickShare      �?�?ScreenShare     �?�?Connection       �?  �?
�? �?Manager         �?�?Manager         �?�?Manager          �?  �?
�? └─────────────────�?└─────────────────�?└──────────────────�?  �?
└─────────────────────────────────────────────────────────────────�?
                              �?
                              �?
┌─────────────────────────────────────────────────────────────────�?
�?                      Core Layer                                 �?
�? ┌─────────────�?┌─────────────�?┌─────────────�?┌───────────�? �?
�? �?Transfer    �?�?Parallel    �?�?Screen      �?�?Thumbnail �? �?
�? �?Protocol    �?�?Transfer    �?�?Capture     �?�?Generator �? �?
�? └─────────────�?└─────────────�?└─────────────�?└───────────�? �?
�? ┌─────────────�?┌─────────────�?┌─────────────�?               �?
�? �?Adaptive    �?�?TCP         �?�?Cursor      �?               �?
�? �?Encoder     �?�?Transfer    �?�?Overlay     �?               �?
�? └─────────────�?└─────────────�?└─────────────�?               �?
└─────────────────────────────────────────────────────────────────�?
                              �?
                              �?
┌─────────────────────────────────────────────────────────────────�?
�?                    Infrastructure Layer                         �?
�? ┌─────────────────�?┌─────────────────�?┌──────────────────�?  �?
�? �?Syncthing API   �?�?Indy TCP        �?�?Windows API      �?  �?
�? �?                �?�?Components      �?�?(GDI/DirectX)    �?  �?
�? └─────────────────�?└─────────────────�?└──────────────────�?  �?
└─────────────────────────────────────────────────────────────────�?
```

---

## Module Structure

### Directory Layout

All source files use a flat layout with `u` prefix. Classification is by directory, not subdirectories.

```
DeepSync/
├── src/
�?  ├── core/           # All core logic (flat, prefix-based classification)
�?  �?  ├── uQuickShare*.pas      # Quick Share (Manager, Crypto)
�?  �?  ├── uScreenShare*.pas     # Screen Share (Protocol, Server, Client)
�?  �?  ├── uScreenCapture.pas    # Screen capture & delta encoding
�?  �?  ├── uAdaptiveEncoder.pas  # Adaptive quality encoder
�?  �?  ├── uTransferProtocol.pas # TCP transfer protocol (OSFT)
�?  �?  ├── uTCPTransfer.pas      # TCP transfer implementation
�?  �?  ├── uParallelTransfer.pas # Multi-threaded parallel download
�?  �?  ├── uConnectionManager.pas# Device connection management
�?  �?  ├── uTaskManager.pas      # Sync task management
�?  �?  ├── uConflictManager.pas  # Sync conflict detection & resolution
�?  �?  ├── uS3Client.pas         # S3-compatible cloud storage
�?  �?  ├── uOneDriveClient.pas   # OneDrive API client
�?  �?  ├── uBaiduPanClient.pas   # BaiduPan API client
�?  �?  ├── uAliyunDriveClient.pas# AliyunDrive API client
�?  �?  ├── uCloudStorageInterface.pas  # Unified ICloudStorage
�?  �?  ├── uSyncthingAPI.pas     # Syncthing REST API
�?  �?  ├── uNetworkResilience.pas# Retry + circuit breaker
�?  �?  ├── uHealthCheck.pas      # System health monitoring
�?  �?  ├── uGlobalHotkeys.pas    # Global hotkey registration
�?  �?  ├── uAppTheme.pas         # Light/Dark/System theme
�?  �?  ├── uLanguageImporter.pas # i18n import to DeepBase
�?  �?  ├── uThumbnailGenerator.pas
�?  �?  ├── uAtomicWrite.pas      # Atomic file write
�?  �?  ├── uSingleInstance.pas   # Single instance enforcement
�?  �?  └── ...                   # ~39 units total
�?  ├── forms/          # UI forms (uMainForm - single window strategy)
�?  └── frames/         # Reusable FMX+Skia frames (uFrameDeviceCard, uFrameOverlayBase, uFrameQuickTransmit)
├── docs/               # Documentation
├── tests/              # DUnitX unit tests
└── langs/              # i18n language files (.ini, auto-imported to DeepBase)
```

---

## Core Components

### 1. Quick Share System

```
┌────────────────────────────────────────────────────────────�?
�?                 TQuickShareManager                         �?
├────────────────────────────────────────────────────────────�?
�?Responsibilities:                                           �?
�?- File/text queuing and priority management                 �?
�?- Background file monitoring                                �?
�?- HiDeepDeepDeepDeepDeepStory management                                        �?
�?- Transfer coordination                                     �?
├────────────────────────────────────────────────────────────�?
�?Key Components:                                             �?
�?- FReceivedItems: TObjectList<TQuickShareItem>             �?
�?- FSentItems: TObjectList<TQuickShareItem>                 �?
�?- FPriorityQueue: TObjectList<TQuickShareItem>             �?
�?- FWatchThread: TThread (directory monitoring)              �?
�?- FQueueThread: TThread (queue processing)                  �?
└────────────────────────────────────────────────────────────�?
```

**Data Flow:**
```
User Action �?Manager �?Priority Queue �?Transfer Thread �?Syncthing Folder
                                    �?
                              Status Update �?UI Callback
```

### 2. Screen Share System

```
┌────────────────────────────────────────────────────────────�?
�?               Screen Share Architecture                    �?
├────────────────────────────────────────────────────────────�?
�?                                                            �?
�? ┌──────────────�?   ┌──────────────�?   ┌──────────────�? �?
�? �?TScreenCapture│───▶│TAdaptiveEncoder│───▶│ TScreenShare �? �?
�? �?             �?   �?             �?   �?Server       �? �?
�? └──────────────�?   └──────────────�?   └──────────────�? �?
�?        �?                  �?                  �?         �?
�?        �?                  �?                  �?         �?
�?        �?                  �?           ┌──────────────�? �?
�?        �?                  �?           �? TCP/WebRTC  �? �?
�?        �?                  �?           �? Transport   �? �?
�?        �?                  �?           └──────────────�? �?
�?        �?                  �?                  �?         �?
�?        �?                  �?                  �?         �?
�? ┌──────────────�?   ┌──────────────�?   ┌──────────────�? �?
�? │TCursorOverlay�?   �?  Quality    �?   �?TScreenShare �? �?
�? �?             �?   �?  Feedback   �?   �?Client       �? �?
�? └──────────────�?   └──────────────�?   └──────────────�? �?
└────────────────────────────────────────────────────────────�?
```

**Protocol Stack:**
```
Application Layer: DeepSync Screen Share Protocol (OSSP)
                       �?
Transport Layer:   TCP Direct / WebRTC / Syncthing Relay
                       �?
Network Layer:     IPv4 / IPv6
```

### 3. Transfer Protocol

```
┌────────────────────────────────────────────────────────────�?
�?             Transfer Protocol Stack                        �?
├────────────────────────────────────────────────────────────�?
�?                                                            �?
�? ┌─────────────────────────────────────────────────────�?  �?
�? �?        Application Protocol (OSFT)                  �?  �?
�? �? ┌─────────�?┌─────────�?┌─────────�?┌──────────�?  �?  �?
�? �? │Handshake�?│FileHeader�?│FileChunk�?�?Control  �?  �?  �?
�? �? └─────────�?└─────────�?└─────────�?└──────────�?  �?  �?
�? └─────────────────────────────────────────────────────�?  �?
�?                         �?                                 �?
�? ┌─────────────────────────────────────────────────────�?  �?
�? �?             Packet Layer                            �?  �?
�? �? ┌────────────────────────────────────────────�?    �?  �?
�? �? �?Magic �?Ver �?Type �?Flags �?Size �?CRC32 �?    �?  �?
�? �? └────────────────────────────────────────────�?    �?  �?
�? └─────────────────────────────────────────────────────�?  �?
�?                         �?                                 �?
�? ┌─────────────────────────────────────────────────────�?  �?
�? �?             Transport Layer                         �?  �?
�? �?        TCP Socket (Indy TIdTCPClient)               �?  �?
�? └─────────────────────────────────────────────────────�?  �?
└────────────────────────────────────────────────────────────�?
```

**Packet Structure:**
```
+--------+------+------+-------+--------+----------+---------+
| Magic  | Ver  | Type | Flags |  Size  | Checksum | Payload |
| 4 bytes| 1 byte|1 byte|2 bytes|4 bytes | 4 bytes  | N bytes |
+--------+------+------+-------+--------+----------+---------+
```

### 4. Connection Management

```
┌────────────────────────────────────────────────────────────�?
�?             TConnectionManager                             �?
├────────────────────────────────────────────────────────────�?
�?                                                            �?
�? Device Discovery                                           �?
�? ┌────────────────────────────────────────────────────�?   �?
�? �?Syncthing Discovery ────�?Device Registry          �?   �?
�? └────────────────────────────────────────────────────�?   �?
�?                         �?                                 �?
�? Connection Strategy                                        �?
�? ┌────────────────────────────────────────────────────�?   �?
�? �?1. Try TCP Direct (same LAN)                        �?   �?
�? �?   ├─ Success �?ctTCPDirect                         �?   �?
�? �?   └─ Fail �?Try WebRTC                             �?   �?
�? �?2. Try WebRTC Relay                                 �?   �?
�? �?   ├─ Success �?ctWebRTC                            �?   �?
�? �?   └─ Fail �?Use Syncthing                          �?   �?
�? �?3. Fallback to Syncthing Relay                      �?   �?
�? �?   └─ ctSyncthing                                   �?   �?
�? └────────────────────────────────────────────────────�?   �?
�?                                                            �?
�? Connection Pool                                            �?
�? ┌────────────────────────────────────────────────────�?   �?
�? �?FDevices: TDictionary<DeviceID, TDeviceInfo>       �?   �?
�? �?FConnections: TDictionary<DeviceID, TConnectionType>�?  �?
�? └────────────────────────────────────────────────────�?   �?
└────────────────────────────────────────────────────────────�?
```

---

## Communication Protocols

### 1. Screen Share Protocol (OSSP)

**Frame Types (`TFrameType`):**
| Type | Value | Description |
|------|-------|-------------|
| ftKeyFrame | 0 | Full JPEG key frame |
| ftDeltaFrame | 1 | Delta frame (changed region only) |
| ftAudio | 2 | Audio data |
| ftCursor | 3 | Multi-cursor data (normalized coords + device/nickname) |
| ftControl | 4 | Control message (RequestKeyFrame, Pause, Resume, SetQuality, etc.) |
| ftHeartbeat | 5 | Heartbeat keepalive |

**Packet Header (20 bytes, 28 bytes for delta frames):**
```
+-------+-----+-----------+-----------+--------+----------+
| Magic | Ver | FrameType | Timestamp | SeqNum | DataSize |
| 2 bytes| 1B  | 1 byte    | 8 bytes   | 4 bytes| 4 bytes  |
+-------+-----+-----------+-----------+--------+----------+
| [RegionX | RegionY | RegionW | RegionH]  (delta only, +8 bytes)
+---------------------------------------------------+
| Frame Data (JPEG / audio / cursor / control)       |
+---------------------------------------------------+
```

**Constants:** Magic = `$4F53` ('OS'), Version = 1, MaxPacketSize = 1MB

### 2. File Transfer Protocol (OSFT)

**Transfer State Machine:**
```
         ┌─────────�?
         �? Idle   �?
         └────┬────�?
              �?Connect
              �?
         ┌─────────�?
    ┌────│Connecting│────�?
    �?   └────┬────�?   �?
    �?        �?Success  �?Fail
    �?        �?         �?
    �?   ┌─────────�?┌─────────�?
    �?   │Handshake�?�? Error  �?
    �?   └────┬────�?└─────────�?
    �?        �?Ack
    �?        �?
    �?   ┌─────────�?
    �?   │Transferring│◀─────────�?
    �?   └────┬────�?            �?
    �?        �?                  �?Resume
    �?   ┌────┴────�?             �?
    �?   �?        �?             �?
    �?   �?        �?             �?
    �?┌─────────�?┌─────────�?    �?
    �?│Complete �?�?Paused  │─────�?
    �?└─────────�?└─────────�?
    �?
    └──────────�?Cancel ──�?┌─────────�?
                            │Cancelled�?
                            └─────────�?
```

---

## Data Flow

### Quick Share Flow

```
┌──────────────────────────────────────────────────────────────�?
�?SENDER                                                        �?
�?                                                              �?
�? User selects file                                            �?
�?      �?                                                      �?
�?      �?                                                      �?
�? QuickShareManager.SendFile()                                 �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Enqueue with priority                                        �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Queue Thread picks item                                      �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Copy to Syncthing QuickShare folder                         �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Syncthing syncs to remote device                            �?
└──────────────────────────────────────────────────────────────�?
                              �?
                              �?
┌──────────────────────────────────────────────────────────────�?
�?RECEIVER                                                      �?
�?                                                              �?
�? Watch Thread detects new file                                �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Parse .quicktext or copy file                               �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Create TQuickShareItem                                       �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Add to ReceivedItems                                         �?
�?      �?                                                      �?
�?      �?                                                      �?
�? Fire OnReceived callback                                     �?
�?      �?                                                      �?
�?      �?                                                      �?
�? UI displays notification                                     �?
└──────────────────────────────────────────────────────────────�?
```

### Screen Share Flow

```
┌─────────────────────────────────────────────────────────────────�?
�?SERVER (Broadcaster)                                             �?
�?                                                                 �?
�? ┌──────────�?    ┌──────────�?    ┌──────────�?                �?
�? �?Capture  │────▶│  Encode  │────▶│  Send    �?                �?
�? �?Screen   �?    �? JPEG    �?    �? Frame   �?                �?
�? └──────────�?    └──────────�?    └──────────�?                �?
�?      �?               �?               �?                       �?
�?      �?30 FPS         �?Quality        �?TCP/WebRTC            �?
�?      �?Timer          �?Adaptive       �?                       �?
�?      �?               �?               �?                       �?
�? GDI BitBlt      Turbo JPEG       Socket Send                   �?
�? or DXGI         Compression      Buffer Queue                   �?
└─────────────────────────────────────────────────────────────────�?
                              �?
                              �?Network
                              �?
┌─────────────────────────────────────────────────────────────────�?
�?CLIENT (Viewer)                                                  �?
�?                                                                 �?
�? ┌──────────�?    ┌──────────�?    ┌──────────�?                �?
�? �?Receive  │────▶│  Decode  │────▶│  Display �?                �?
�? �? Frame   �?    �? JPEG    �?    �? Image   �?                �?
�? └──────────�?    └──────────�?    └──────────�?                �?
�?      �?               �?               �?                       �?
�?      �?Async          �?Turbo JPEG     �?TImage.Bitmap         �?
�?      �?Read           �?               �?                       �?
�?      �?               �?               �?                       �?
�? Socket Recv      Decompress       FMX Painting                 �?
�? Background       to TBitmap       Main Thread                   �?
└─────────────────────────────────────────────────────────────────�?
```

---

## Threading Model

```
┌─────────────────────────────────────────────────────────────────�?
�?                    Thread Architecture                          �?
├─────────────────────────────────────────────────────────────────�?
�?                                                                 �?
�? Main Thread (VCL/FMX)                                          �?
�? ├── UI Event Loop                                               �?
�? ├── Form Rendering                                              �?
�? └── TThread.Queue callbacks                                     �?
�?                                                                 �?
�? QuickShare Threads                                              �?
�? ├── Watch Thread: Directory monitoring                         �?
�? └── Queue Thread: Item processing                              �?
�?                                                                 �?
�? Screen Share Threads                                            �?
�? ├── Capture Thread: Screen capture + encode                    �?
�? ├── Send Thread: Frame transmission                            �?
�? └── Receive Thread: Frame reception + decode                   �?
�?                                                                 �?
�? Transfer Threads                                                �?
�? ├── Download Workers (4-8): Parallel chunk download            �?
�? └── Upload Workers: File upload                                �?
�?                                                                 �?
�? Utility Threads                                                 �?
�? ├── Thumbnail Worker: Async thumbnail generation               �?
�? └── Syncthing Monitor: API polling                             �?
�?                                                                 �?
└─────────────────────────────────────────────────────────────────�?
```

**Thread Safety:**
- All Manager classes use `TCriticalSection` for thread-safe access
- UI updates via `TThread.Queue` or `TThread.Synchronize`
- Shared data structures protected by locks
- Lock-free queues where possible (`TThreadedQueue`)

---

## Extension Points

### 1. Transport Plugins

New transport mechanisms can be added by implementing:

```pascal
ITransportPlugin = interface
  function Connect(const AHost: string; APort: Word): Boolean;
  function Send(const AData: TBytes): Boolean;
  function Receive(var AData: TBytes; ATimeout: Integer): Boolean;
  procedure Disconnect;
  function GetConnectionType: TConnectionType;
end;
```

### 2. Encoder Plugins

Custom encoders can be implemented:

```pascal
IEncoderPlugin = interface
  function Encode(ABitmap: TBitmap; AQuality: Integer): TBytes;
  function Decode(const AData: TBytes): TBitmap;
  function GetMimeType: string;
end;
```

### 3. Storage Plugins

Alternative storage backends:

```pascal
IStoragePlugin = interface
  function Save(const AKey: string; const AData: TBytes): Boolean;
  function Load(const AKey: string; var AData: TBytes): Boolean;
  function Delete(const AKey: string): Boolean;
  function List(const APrefix: string): TArray<string>;
end;
```

---

## Security Considerations

### Data Protection
- CRC32 checksum for transport error detection (not cryptographic)
- AES-256-CBC E2E encryption for QuickShare content
- Cloud credentials encrypted via DPAPI/AES-256
- File integrity verified after transfer
- Sensitive data not logged

### Network Security
- Syncthing provides TLS 1.2+ end-to-end encryption
- TCP connections use configured ports
- Private IP detection for LAN optimization

### Access Control
- Viewer permission system for screen sharing
- Device authorization via Syncthing

> See [Security.md](Security.md) for full security architecture.

---

## Performance Optimization

### Memory Management
- Memory-mapped files for large file transfers (>10MB)
- Bitmap pooling for screen capture
- LRU cache for thumbnails

### Network Optimization
- Adaptive quality based on bandwidth
- Delta encoding for cursor updates
- Parallel chunk transfers (4-8 threads)

### CPU Optimization
- Turbo JPEG for fast encoding/decoding
- GDI BitBlt for efficient screen capture
- Lazy loading of resources

---

## Configuration

### Storage: DeepBase ConfigDB (SQLite)

All configuration is persisted via DeepBase ConfigDB. Key configuration groups:

| Group | Key Examples | Description |
|-------|-------------|-------------|
| device | name, id | Device identity |
| quickshare | storagePath, maxHiDeepDeepDeepDeepDeepStoryItems, maxFileSizeMB | QuickShare settings |
| screenshare | defaultFPS, defaultQuality, maxViewers | Screen share defaults |
| transfer | chunkSizeKB, parallelThreads, timeout | Transfer tuning |
| syncthing | apiPort, syncPort | Syncthing ports |
| theme | mode (light/dark/system) | UI theme |
| e2e | enabled, sharedKey (DPAPI encrypted) | E2E encryption |

---

## Dependencies

| Component | Library | Purpose |
|-----------|---------|---------|
| TCP Network | Indy | Socket communication |
| JSON Parsing | System.JSON | Configuration and API |
| Image Processing | FMX.Graphics | Bitmap operations |
| JPEG Codec | System.JPEG | Image compression |
| Compression | System.ZLib | Data compression |
| HTTP Client | Indy | Syncthing API |
| Config/i18n/Logging | DeepBase | Unified app framework |
| Encryption | DeepBase.Crypto, Windows CryptoAPI | AES-256, PBKDF2, DPAPI |

---

## Future Roadmap

1. **WebRTC Integration** - Direct P2P connections
2. **Remote Control** - Mouse/keyboard input
3. **Audio Streaming** - Real-time audio sharing
4. **File Diff Sync** - Rsync-like delta sync
5. **Cross-platform** - macOS and Linux support
6. **Mobile Apps** - iOS and Android clients

---

## Version HiDeepDeepDeepDeepDeepStory

| Version | Date | Changes |
|---------|------|---------|
| 1.0.0 | 2025-12-13 | Initial architecture design |
