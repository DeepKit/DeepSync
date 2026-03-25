# Changelog

All notable changes to OmniSync will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### ✨ Changed
- Task card edit flow integrated in main UI (double-click and context menu share unified edit handling)
- Local and remote task edit dialogs now support data backfill and save workflow
- Cloud task edit flow added (load existing config, edit, save through `UpdateCloudTask`)
- Remote task edit dialog now restores selected devices from existing `DeviceIDs`
- QuickShare callback dispatch refactored from per-event `TThread.Queue` to batched UI callback flushing
- `TTaskManager.Create` now normalizes all DataDB paths into `data\\omnisync.db`, even when UniBase is not initialized
- `root.txt` and runtime storage paths are now canonicalized through `uStoragePaths`; first run auto-creates `root.txt` and `data\\`
- Local task persistence now deduplicates existing `sync_tasks` rows and blocks duplicate task creation/update in code
- Syncthing management now uses an API-first strategy with `config.xml` fallback when the embedded GUI/API is not yet reachable
- Remote task start/stop can now update Syncthing folder config through `config.xml` and restart the process to apply changes
- Syncthing startup command line is now aligned with Syncthing 2.x `serve` mode and disables self-restart/auto-upgrade under OmniSync management
- `TTaskManager.Destroy` hardened for test/non-UniBase environments (safe logger fallback in exception paths)
- `AddLocalTask` / `UpdateLocalTask` now normalize enum-like integer inputs before DB/model use
- GitHub Actions test job now compiles and runs `tests\OmniSyncTests.dpr` (replacing stale `tests\TestRunner.exe` path)
- `TTaskManager` now tracks local task worker threads and removes their queued main-thread callbacks before shutdown, preventing exit-phase hangs in combined suites

### 🧪 Testing
- Rebuilt and reran DUnitX test suite on 2026-03-10
- Restored full `TestTaskManager` suite (removed historical `Ignore` markers) and extended `TestTaskManagerSmoke` concurrency coverage
- Added UI edit-flow integration regression test for task-card edit pipeline (event -> form backfill -> save -> card refresh)
- Added `TestStoragePaths` and duplicate-local-task regressions
- Expanded `TestSyncthingManagement` to cover remote-task `config.xml` write/pause regression
- Current baseline: 322 found, 319 passed, 3 ignored, 0 failed, 0 errored

### 📝 Documentation
- Aligned `README.md`, `tasks.md`, `history.md`, `Testing.md`, and `API_Reference.md` with current implementation status
- Updated status of QuickShare `TThread.Queue` optimization (#34) to completed
- Updated TaskManager AV issue (#39) to resolved with latest regression coverage
- Clarified partial/in-progress areas (ConnectionManager WebRTC path, Syncthing relay protocol, Aliyun resumable APIs, Google Drive main-flow integration)

---

## [1.1.0-rc.2] - 2025-12-28

### 🔒 Security Improvements
- **Machine Fingerprint Key**: Replaced hardcoded default password with machine-specific key derived from ComputerName + VolumeSerial + Salt (SHA-256)
- **Enhanced E2E Extension Protection**: Changed file extension encryption from XOR to AES-256-CBC
- **GetDynamicKey Cleanup**: Now returns machine fingerprint key instead of empty string

### ✨ New Features
- **Transfer Speed Limiting**: Added `SpeedLimitKBps` option to `TFileCopyOptions` for bandwidth control
- **Conflict Manager**: New `uConflictManager.pas` with conflict detection, recording, and batch resolution
- **Aliyun Drive Client**: Complete ICloudStorage implementation (GetObjectInfo, Download, Upload, Delete, Copy, CreateDirectory)

### 🐛 Bug Fixes
- Fixed `Test_AppTheme_Colors` test failure by adding `TAppTheme.Initialize` call
- Fixed encrypt/decrypt key inconsistency in `uBasicProtection.pas`
- Fixed memory leak in `uNetworkResilience.pas` ExecuteWithRetry

### 🧪 Testing
- Added `TestIntegration.pas` with integration tests for:
  - Network resilience (circuit breaker, retry policy)
  - Large file transfer (copy, progress, cancellation)
  - Conflict management
  - Speed limiting
- All 266 tests passing (252 passed, 14 ignored, 0 failed)

### 📝 Documentation
- Added Cloud Storage Clients section to API_Reference.md
- Created tasks.md for tracking improvement tasks

---

## [1.1.0-rc.1] - 2025-12-24

### 🎉 Highlights
- **Device Preview**: Preview device info before adding
- **Network Resilience**: Exponential backoff retry + circuit breaker pattern
- **Health Check**: System health monitoring (disk space, network, Syncthing)
- **Theme System**: Light/Dark/System theme switching

### ✨ New Features
- 🔍 Device preview panel showing ID (masked), name, address, and status
- 🔄 `TSimpleCircuitBreaker` - Circuit breaker for network fault tolerance
- 🔄 `TNetworkResilience.ExecuteWithRetry` - Exponential backoff retry
- 🏥 `THealthChecker` - System health monitoring with disk/network/Syncthing checks
- 🎨 Dynamic theme system with Light/Dark/System modes
- ⌨️ Global hotkeys: Ctrl+Shift+V (QuickShare), Ctrl+Shift+O (Main window)
- 🔐 E2E encryption for QuickShare (AES-256-CBC)
- 📱 QR code device pairing
- 🔊 Sound notification for received items
- 📋 QuickShare context menu (Copy/Open, Open folder, Resend, Delete)
- 🖱️ Drag-and-drop auto-send for QuickShare

### 🐛 Bug Fixes
- Fixed SyncthingAPI retry logic to use circuit breaker protection
- Fixed UniBase.Resilience generic compilation issues (replaced with simplified implementation)

### 🔧 Improvements
- Integrated UniBase.FormState for ScreenViewerForm window state persistence
- Integrated UniBase.MRU for QuickShare history persistence
- Integrated UniBase.Config for theme settings persistence
- Health check thresholds: 80% warning, 95% critical, 1GB minimum free space

### 📝 Documentation
- Streamlined README with Roadmap and FAQ sections
- Added CHANGELOG.md with standardized format

---

## [1.1.0-beta.2] - 2025-12-16

### 🎉 Highlights
- **UniBase Integration**: i18n, logging, and config system unified
- **BaiduPan & OneDrive**: Full cloud storage API support
- **S3 Conflict Resolution**: Manual conflict selection UI

### ✨ New Features
- 🌐 System language auto-detection on startup
- 🌐 Language settings UI with "Follow System" option
- ☁️ OneDrive API client with OAuth2 + PKCE
- ☁️ BaiduPan API client with chunked upload (4MB)
- 🔄 S3 manual conflict resolution with "Apply to all" option

### 🐛 Bug Fixes
- Fixed S3 `FOwnsConfig` ownership management
- Fixed S3 `AbortMultipartUpload` on exception
- Fixed S3 XML document parsing `Active` state check
- Fixed S3 stream position reset for retry

### 🔧 Improvements
- Logs routed to UniBase.Logging
- Config unified to UniBase.Config
- FormState for MainForm using UniBase.FormState

---

## [1.1.0-beta.1] - 2025-12-15

### 🎉 Highlights
- **Cloud Storage**: S3/AliyunDrive/OneDrive integration
- **i18n Expansion**: 20 languages supported

### ✨ New Features
- ☁️ S3-compatible storage support (AWS/OSS/COS/MinIO/OBS)
- ☁️ AliyunDrive API with OAuth2 PKCE
- 🌐 18 new language packs (ar-SA, de-DE, es-ES, fr-FR, hi-IN, id-ID, it-IT, ja-JP, ko-KR, nl-NL, pl-PL, pt-BR, ru-RU, sv-SE, th-TH, tr-TR, vi-VN, zh-TW)
- 📜 Language pack generation and translation scripts

### 🔧 Improvements
- S3 incremental sync with ETag/MD5 comparison
- S3 multipart upload for files >100MB
- Cloud storage unified abstraction layer (`ICloudStorage`)

---

## [1.0.0] - 2025-12-14

### 🎉 Highlights
- **Initial Release**: Core sync engine, QuickShare, Screen Share
- **Syncthing Integration**: P2P encrypted sync
- **Multi-platform**: Windows primary, macOS/Android planned

### ✨ New Features
- 📁 Local folder sync with bidirectional support
- 🔄 Syncthing integration for remote sync
- 📡 WebDAV sync for NAS/cloud storage
- ⚡ QuickShare: Text/file/image quick transfer
- 🖥️ Screen Share: Multi-cursor collaborative viewing
- 🗑️ Delayed delete with recycle bin management
- 📊 Sync history and statistics
- 🔔 System tray with notifications

### 🔧 Improvements
- Atomic file writing to prevent corruption
- Single instance enforcement
- Auto-start on Windows login
- Window position memory

---

## Version History Summary

| Version | Date | Highlights |
|---------|------|------------|
| 1.1.0-rc.2 | 2025-12-28 | Machine Fingerprint Key, Conflict Manager, Speed Limiting |
| 1.1.0-rc.1 | 2025-12-24 | Device Preview, Resilience, Health Check, Themes |
| 1.1.0-beta.2 | 2025-12-16 | UniBase Integration, BaiduPan, OneDrive |
| 1.1.0-beta.1 | 2025-12-15 | S3 Cloud Storage, i18n 20 Languages |
| 1.0.0 | 2025-12-14 | Initial Release |

---

[1.1.0-rc.2]: https://github.com/user/OmniSync/compare/v1.1.0-rc.1...v1.1.0-rc.2
[Unreleased]: https://github.com/user/OmniSync/compare/v1.1.0-rc.2...HEAD
[1.1.0-rc.1]: https://github.com/user/OmniSync/compare/v1.1.0-beta.2...v1.1.0-rc.1
[1.1.0-beta.2]: https://github.com/user/OmniSync/compare/v1.1.0-beta.1...v1.1.0-beta.2
[1.1.0-beta.1]: https://github.com/user/OmniSync/compare/v1.0.0...v1.1.0-beta.1
[1.0.0]: https://github.com/user/OmniSync/releases/tag/v1.0.0
