# OmniSync Architecture Design

**Version**: v1.1.0-rc.2  
**Last Updated**: 2025-12-28

---

## Overview

OmniSync is a cross-device synchronization application built with Delphi FMX, designed for file transfer, text sharing, and screen sharing between devices. The architecture follows a layered design with clear separation of concerns.

---

## System Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        UI Layer (FMX)                           │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐ ┌───────────┐  │
│  │ MainForm    │ │ QuickShare  │ │ ScreenShare │ │ Settings  │  │
│  │             │ │ Form        │ │ Form        │ │ Form      │  │
│  └─────────────┘ └─────────────┘ └─────────────┘ └───────────┘  │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                     Manager Layer                                │
│  ┌─────────────────┐ ┌─────────────────┐ ┌──────────────────┐   │
│  │ QuickShare      │ │ ScreenShare     │ │ Connection       │   │
│  │ Manager         │ │ Manager         │ │ Manager          │   │
│  └─────────────────┘ └─────────────────┘ └──────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                       Core Layer                                 │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐ ┌───────────┐  │
│  │ Transfer    │ │ Parallel    │ │ Screen      │ │ Thumbnail │  │
│  │ Protocol    │ │ Transfer    │ │ Capture     │ │ Generator │  │
│  └─────────────┘ └─────────────┘ └─────────────┘ └───────────┘  │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐                │
│  │ Adaptive    │ │ TCP         │ │ Cursor      │                │
│  │ Encoder     │ │ Transfer    │ │ Overlay     │                │
│  └─────────────┘ └─────────────┘ └─────────────┘                │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                     Infrastructure Layer                         │
│  ┌─────────────────┐ ┌─────────────────┐ ┌──────────────────┐   │
│  │ Syncthing API   │ │ Indy TCP        │ │ Windows API      │   │
│  │                 │ │ Components      │ │ (GDI/DirectX)    │   │
│  └─────────────────┘ └─────────────────┘ └──────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

---

## Module Structure

### Directory Layout

```
OmniSync/
├── src/
│   ├── core/           # Core business logic
│   │   ├── uQuickShareManager.pas
│   │   ├── uScreenShareProtocol.pas
│   │   ├── uScreenShareServer.pas
│   │   ├── uScreenShareClient.pas
│   │   ├── uTransferProtocol.pas
│   │   ├── uTCPTransfer.pas
│   │   ├── uParallelTransfer.pas
│   │   ├── uConnectionManager.pas
│   │   ├── uAdaptiveEncoder.pas
│   │   ├── uScreenCapture.pas
│   │   ├── uScreenCursorOverlay.pas
│   │   └── uThumbnailGenerator.pas
│   ├── forms/          # UI forms
│   │   ├── uMainForm.pas
│   │   ├── uQuickShareForm.pas
│   │   ├── uScreenShareForm.pas
│   │   ├── uSettingsForm.pas
│   │   └── ...
│   ├── api/            # External API wrappers
│   │   ├── uSyncthingAPI.pas
│   │   └── uSyncthingModels.pas
│   └── utils/          # Utility modules
│       ├── uAsyncLogger.pas
│       ├── uAtomicWrite.pas
│       └── uSingleInstance.pas
├── docs/               # Documentation
├── Tests/              # Unit tests
├── langs/              # i18n language files
└── config/             # Configuration files
```

---

## Core Components

### 1. Quick Share System

```
┌────────────────────────────────────────────────────────────┐
│                  TQuickShareManager                         │
├────────────────────────────────────────────────────────────┤
│ Responsibilities:                                           │
│ - File/text queuing and priority management                 │
│ - Background file monitoring                                │
│ - History management                                        │
│ - Transfer coordination                                     │
├────────────────────────────────────────────────────────────┤
│ Key Components:                                             │
│ - FReceivedItems: TObjectList<TQuickShareItem>             │
│ - FSentItems: TObjectList<TQuickShareItem>                 │
│ - FPriorityQueue: TObjectList<TQuickShareItem>             │
│ - FWatchThread: TThread (directory monitoring)              │
│ - FQueueThread: TThread (queue processing)                  │
└────────────────────────────────────────────────────────────┘
```

**Data Flow:**
```
User Action → Manager → Priority Queue → Transfer Thread → Syncthing Folder
                                    ↓
                              Status Update → UI Callback
```

### 2. Screen Share System

```
┌────────────────────────────────────────────────────────────┐
│                Screen Share Architecture                    │
├────────────────────────────────────────────────────────────┤
│                                                             │
│  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐  │
│  │ TScreenCapture│───▶│TAdaptiveEncoder│───▶│ TScreenShare │  │
│  │              │    │              │    │ Server       │  │
│  └──────────────┘    └──────────────┘    └──────────────┘  │
│         │                   │                   │          │
│         │                   │                   ▼          │
│         │                   │            ┌──────────────┐  │
│         │                   │            │  TCP/WebRTC  │  │
│         │                   │            │  Transport   │  │
│         │                   │            └──────────────┘  │
│         │                   │                   │          │
│         ▼                   ▼                   ▼          │
│  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐  │
│  │TCursorOverlay│    │   Quality    │    │ TScreenShare │  │
│  │              │    │   Feedback   │    │ Client       │  │
│  └──────────────┘    └──────────────┘    └──────────────┘  │
└────────────────────────────────────────────────────────────┘
```

**Protocol Stack:**
```
Application Layer: Screen Share Protocol (SSHP)
                       │
Transport Layer:   TCP Direct / WebRTC / Syncthing Relay
                       │
Network Layer:     IPv4 / IPv6
```

### 3. Transfer Protocol

```
┌────────────────────────────────────────────────────────────┐
│              Transfer Protocol Stack                        │
├────────────────────────────────────────────────────────────┤
│                                                             │
│  ┌─────────────────────────────────────────────────────┐   │
│  │         Application Protocol (OSFT)                  │   │
│  │  ┌─────────┐ ┌─────────┐ ┌─────────┐ ┌──────────┐   │   │
│  │  │Handshake│ │FileHeader│ │FileChunk│ │ Control  │   │   │
│  │  └─────────┘ └─────────┘ └─────────┘ └──────────┘   │   │
│  └─────────────────────────────────────────────────────┘   │
│                          │                                  │
│  ┌─────────────────────────────────────────────────────┐   │
│  │              Packet Layer                            │   │
│  │  ┌────────────────────────────────────────────┐     │   │
│  │  │ Magic │ Ver │ Type │ Flags │ Size │ CRC32 │     │   │
│  │  └────────────────────────────────────────────┘     │   │
│  └─────────────────────────────────────────────────────┘   │
│                          │                                  │
│  ┌─────────────────────────────────────────────────────┐   │
│  │              Transport Layer                         │   │
│  │         TCP Socket (Indy TIdTCPClient)               │   │
│  └─────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────┘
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
┌────────────────────────────────────────────────────────────┐
│              TConnectionManager                             │
├────────────────────────────────────────────────────────────┤
│                                                             │
│  Device Discovery                                           │
│  ┌────────────────────────────────────────────────────┐    │
│  │ Syncthing Discovery ────▶ Device Registry          │    │
│  └────────────────────────────────────────────────────┘    │
│                          │                                  │
│  Connection Strategy                                        │
│  ┌────────────────────────────────────────────────────┐    │
│  │ 1. Try TCP Direct (same LAN)                        │    │
│  │    ├─ Success → ctTCPDirect                         │    │
│  │    └─ Fail → Try WebRTC                             │    │
│  │ 2. Try WebRTC Relay                                 │    │
│  │    ├─ Success → ctWebRTC                            │    │
│  │    └─ Fail → Use Syncthing                          │    │
│  │ 3. Fallback to Syncthing Relay                      │    │
│  │    └─ ctSyncthing                                   │    │
│  └────────────────────────────────────────────────────┘    │
│                                                             │
│  Connection Pool                                            │
│  ┌────────────────────────────────────────────────────┐    │
│  │ FDevices: TDictionary<DeviceID, TDeviceInfo>       │    │
│  │ FConnections: TDictionary<DeviceID, TConnectionType>│   │
│  └────────────────────────────────────────────────────┘    │
└────────────────────────────────────────────────────────────┘
```

---

## Communication Protocols

### 1. Screen Share Protocol (SSHP)

**Message Types:**
| Type | Value | Direction | Description |
|------|-------|-----------|-------------|
| StartShare | 0x01 | C→S | Start screen sharing |
| StopShare | 0x02 | C→S | Stop sharing |
| Frame | 0x10 | S→C | Screen frame data |
| CursorUpdate | 0x11 | S→C | Mouse cursor position |
| ViewerJoin | 0x20 | S→C | New viewer connected |
| ViewerLeave | 0x21 | S→C | Viewer disconnected |

**Frame Packet:**
```
┌──────────────────────────────────────────────────────────┐
│ Frame Header (16 bytes)                                   │
├───────────┬───────────┬───────────┬───────────┬─────────┤
│ Width     │ Height    │ Quality   │ Timestamp │ DataLen │
│ (4 bytes) │ (4 bytes) │ (1 byte)  │ (4 bytes) │(4 bytes)│
├───────────┴───────────┴───────────┴───────────┴─────────┤
│ JPEG Compressed Frame Data                               │
└──────────────────────────────────────────────────────────┘
```

### 2. File Transfer Protocol (OSFT)

**Transfer State Machine:**
```
         ┌─────────┐
         │  Idle   │
         └────┬────┘
              │ Connect
              ▼
         ┌─────────┐
    ┌────│Connecting│────┐
    │    └────┬────┘    │
    │         │ Success  │ Fail
    │         ▼          ▼
    │    ┌─────────┐ ┌─────────┐
    │    │Handshake│ │  Error  │
    │    └────┬────┘ └─────────┘
    │         │ Ack
    │         ▼
    │    ┌─────────┐
    │    │Transferring│◀─────────┐
    │    └────┬────┘             │
    │         │                   │ Resume
    │    ┌────┴────┐              │
    │    │         │              │
    │    ▼         ▼              │
    │ ┌─────────┐ ┌─────────┐     │
    │ │Complete │ │ Paused  │─────┘
    │ └─────────┘ └─────────┘
    │
    └──────────▶ Cancel ──▶ ┌─────────┐
                            │Cancelled│
                            └─────────┘
```

---

## Data Flow

### Quick Share Flow

```
┌──────────────────────────────────────────────────────────────┐
│ SENDER                                                        │
│                                                               │
│  User selects file                                            │
│       │                                                       │
│       ▼                                                       │
│  QuickShareManager.SendFile()                                 │
│       │                                                       │
│       ▼                                                       │
│  Enqueue with priority                                        │
│       │                                                       │
│       ▼                                                       │
│  Queue Thread picks item                                      │
│       │                                                       │
│       ▼                                                       │
│  Copy to Syncthing QuickShare folder                         │
│       │                                                       │
│       ▼                                                       │
│  Syncthing syncs to remote device                            │
└──────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌──────────────────────────────────────────────────────────────┐
│ RECEIVER                                                      │
│                                                               │
│  Watch Thread detects new file                                │
│       │                                                       │
│       ▼                                                       │
│  Parse .quicktext or copy file                               │
│       │                                                       │
│       ▼                                                       │
│  Create TQuickShareItem                                       │
│       │                                                       │
│       ▼                                                       │
│  Add to ReceivedItems                                         │
│       │                                                       │
│       ▼                                                       │
│  Fire OnReceived callback                                     │
│       │                                                       │
│       ▼                                                       │
│  UI displays notification                                     │
└──────────────────────────────────────────────────────────────┘
```

### Screen Share Flow

```
┌─────────────────────────────────────────────────────────────────┐
│ SERVER (Broadcaster)                                             │
│                                                                  │
│  ┌──────────┐     ┌──────────┐     ┌──────────┐                 │
│  │ Capture  │────▶│  Encode  │────▶│  Send    │                 │
│  │ Screen   │     │  JPEG    │     │  Frame   │                 │
│  └──────────┘     └──────────┘     └──────────┘                 │
│       │                │                │                        │
│       │ 30 FPS         │ Quality        │ TCP/WebRTC            │
│       │ Timer          │ Adaptive       │                        │
│       ▼                ▼                ▼                        │
│  GDI BitBlt      Turbo JPEG       Socket Send                   │
│  or DXGI         Compression      Buffer Queue                   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ Network
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│ CLIENT (Viewer)                                                  │
│                                                                  │
│  ┌──────────┐     ┌──────────┐     ┌──────────┐                 │
│  │ Receive  │────▶│  Decode  │────▶│  Display │                 │
│  │  Frame   │     │  JPEG    │     │  Image   │                 │
│  └──────────┘     └──────────┘     └──────────┘                 │
│       │                │                │                        │
│       │ Async          │ Turbo JPEG     │ TImage.Bitmap         │
│       │ Read           │                │                        │
│       ▼                ▼                ▼                        │
│  Socket Recv      Decompress       FMX Painting                 │
│  Background       to TBitmap       Main Thread                   │
└─────────────────────────────────────────────────────────────────┘
```

---

## Threading Model

```
┌─────────────────────────────────────────────────────────────────┐
│                     Thread Architecture                          │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  Main Thread (VCL/FMX)                                          │
│  ├── UI Event Loop                                               │
│  ├── Form Rendering                                              │
│  └── TThread.Queue callbacks                                     │
│                                                                  │
│  QuickShare Threads                                              │
│  ├── Watch Thread: Directory monitoring                         │
│  └── Queue Thread: Item processing                              │
│                                                                  │
│  Screen Share Threads                                            │
│  ├── Capture Thread: Screen capture + encode                    │
│  ├── Send Thread: Frame transmission                            │
│  └── Receive Thread: Frame reception + decode                   │
│                                                                  │
│  Transfer Threads                                                │
│  ├── Download Workers (4-8): Parallel chunk download            │
│  └── Upload Workers: File upload                                │
│                                                                  │
│  Utility Threads                                                 │
│  ├── Thumbnail Worker: Async thumbnail generation               │
│  └── Syncthing Monitor: API polling                             │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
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
- All transfers use CRC32 checksum verification
- File integrity verified after transfer
- Sensitive data not logged

### Network Security
- TCP connections use configured ports
- Syncthing provides end-to-end encryption
- Private IP detection for LAN optimization

### Access Control
- Viewer permission system for screen sharing
- Device authorization via Syncthing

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

### Config File Structure (config.json)

```json
{
  "device": {
    "name": "My Device",
    "id": "auto-generated"
  },
  "quickshare": {
    "storagePath": "%APPDATA%/OmniSync/QuickShare",
    "maxHistoryItems": 100,
    "maxFileSizeMB": 100
  },
  "screenshare": {
    "defaultFPS": 30,
    "defaultQuality": 75,
    "maxViewers": 5
  },
  "transfer": {
    "chunkSizeKB": 64,
    "parallelThreads": 4,
    "timeout": 30000
  },
  "syncthing": {
    "apiPort": 8384,
    "syncPort": 22000
  }
}
```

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
| Regular Expressions | System.RegularExpressions | Pattern matching |

---

## Future Roadmap

1. **WebRTC Integration** - Direct P2P connections
2. **Remote Control** - Mouse/keyboard input
3. **Audio Streaming** - Real-time audio sharing
4. **File Diff Sync** - Rsync-like delta sync
5. **Cross-platform** - macOS and Linux support
6. **Mobile Apps** - iOS and Android clients

---

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 1.0.0 | 2025-12-13 | Initial architecture design |
