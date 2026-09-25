# Changelog

All notable changes to DeepSync will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.1.3] - 2026-09-25

> 本条目自 2026-08-13 首版后持续追加；1.1.3 尚未发版，以下内容随首个 1.1.3 正式包一并交付。

### Added
- DeepSync.Scan.exe 增量扫描 CLI（Delphi 13.1 dcc64 Release），按 100 万级量最大化设计，归并式流式架构
- QuickShare 发送前 `EnsureQuickShareFolder` 注册 Syncthing folder（双端硬约束）+ `ScanFolder` 触发
- 主窗体与设置窗体的窗口几何跨启动持久化（DeepBase `TDeepBaseFormState`，经 `src/forms/uFormStateBinder.pas` 接入）
- 新建本地任务窗体改滚动框布局，消除坐标重叠与底部裁切

### Fixed
- 远程同步封版审计 4 项缺陷：config.xml 回退本机 ID 错位（致命）、QuickShare 假成功（致命）、Syncthing CSRF Token 缺失（重要）、`TThread.Queue(nil)` 不兼容（重要）
- DeepSync.Scan 缺陷 A-F 全链：deleted 大小写、file_state 残留、file_path 相对路径、单实例锁范围、source_path 撞库、ScanOnly 双游标流式归并
- DeepBase i18n 深度集成：托盘 lang.ini 桥残留 + zh-CN 硬编码、切语言不即时刷新、DB 8 条 zh-CN 乱码、`langs/en-US.ini` 22 处 UTF-8 乱码

### Fixed（2026-08-13 ~ 2026-09-25 追加）
- **本机同步任务整批静默停摆**（`d1251eb`）：`sync_tasks` 加列未递增 `OMNISYNC_DB_SCHEMA_VERSION`，存量库 ALTER 从未执行，任务列表全空且只在日志留一行 WARN
- **Syncthing 停不掉**（`1afd404`）：`Stop` 只杀父进程，re-exec 子进程占死端口与 `--home`
- **i18n 导入按 ANSI 写库**（`5a3933c` / `67798db`）：未声明字符集致 emoji/阿拉伯/泰文全写成 `?`，且指纹判鲜让烂数据永不自愈；19 个被破坏的语言包已恢复
- **主窗体不可缩放**（`dd07ce4`）：改为 Sizeable 并按新尺寸重排自适应控件
- **测试门禁假绿灯**（`bb1515f` / `32b6c2e`）：runner 被杀/挂死时只看退出码会误判；契约测试源码缺 UTF-8 BOM 致字面量被按 CP936 读成乱码，断言形同虚设
- **Syncthing 解析/解包目标**（`27e331e`）：固定为 `<root>\bin\syncthing`，解包不再落到不可预期的目录

### Changed
- 托盘菜单直读 DeepBase `T()`，删 lang.ini 桥；主窗体/设置窗体订阅 `SubscribeLanguageChange` 切语言即时刷新 UI
- 任务数据契约下沉至 `src/core/uTaskContracts.pas`；`file_states` 死数据清理改为只读预览 + 双键幂等删除两段式
- 构建链自包含：`scripts/env/delphi-13.1.bat` 收入库，`build.bat`/`run_tests.bat` 位置无关并 fail-fast，全新克隆可构建可测
- DeepBase 依赖显式契约化（`scripts/deepbase-contract.json`），不再 vendored / 不 submodule
- DeepSyncConfig.db 修复 8 条 zh-CN 基础按钮文案

## [1.1.1] - 2026-05-11

### ?? Delphi 13.1 Migration
- Migrated from Delphi 12.3 to 13.1
- Upgraded 3 dproj files (DeepSync / Agent / ScreenAgent)
- Search Path: added `../DeepBase/TestResults/dcu64/dcp64` and `../DeepBase/Features`; removed `Studio\23.0` hardcoded paths
- FastReport BPL reference updated to version 370
- Applied ternary operator + inline var refactoring to `uStoragePaths.pas`
- Win64 Release Build: 90,535 lines / 5.33s ↙ `bin\Win64\Release\DeepSync.exe` (26 MB)

### ?? Changed
- Main UI machine flow now uses a dedicated two-step add-machine wizard instead of routing users back through the legacy device-manager window
- Realtime log page now includes secondary tabs for `All | Sync | Machines | Errors`
- Main header local-machine summary now renders a second line for proxy-chain status so testers can directly see `disabled / configured / pending / running`
- English and Simplified Chinese language packs were aligned with all currently referenced runtime keys, including remote-sync import wizard, proxy-chain summary, screen-share permission logs, cloud-task logs, and conflict-state text
- Added a remote proxy tunnel MVP so the consumer host can expose a local TCP port and forward selected traffic through the proxy host's existing local proxy endpoint
- Settings now expose remote proxy sharing / remote proxy usage fields, and the main form now hot-reloads the runtime tunnel manager after settings changes
- Project status is now documented as code-complete pending external validation; remaining open items are limited to public relay acceptance, real Google account verification, Linux/macOS real-machine validation, and manual acceptance
- Google Drive is now wired into cloud-task create/auth/test/execute flow (`uGoogleDriveClient`, factory, form, task manager)
- `TConnectionManager` now includes signaling-based WebRTC/P2P backend polling and fallback gating instead of a placeholder `ctWebRTC` branch
- `TSyncScreenShare` / `TSyncthingScreenShareBridge` now route detach-screen traffic through direct TCP first and WebRTC/P2P fallback when `WebRTC.SignalingServerURL` is configured
- Screen-share Relay devices now expose signaling-aware labels and explicit failure reasons instead of falling back to a generic `ConnectFailed`
- `uScreenCapture` / `uAudioCapture` now expose platform capability checks and non-Windows compile-safe fallback stubs instead of hard failing on Windows-only types
- `uSyncthingRelay.TDirectConnection` now exposes platform capability checks and non-Windows compile-safe direct-TCP degradation instead of hard failing on Winsock-only symbols
- Settings now expose a WebRTC signaling server URL field for screen-share/P2P configuration
- Core platform helpers (`uOAuthPKCE`, `uPlatformUtils`, `uConnectionManager`, `uSTUNClient`) removed a first round of Windows-only dependencies from the bring-up path
- Task card edit flow integrated in main UI (double-click and context menu share unified edit handling)
- Local and remote task edit dialogs now support data backfill and save workflow
- Cloud task edit flow added (load existing config, edit, save through `UpdateCloudTask`)
- Remote task edit dialog now restores selected devices from existing `DeviceIDs`
- QuickShare callback dispatch refactored from per-event `TThread.Queue` to batched UI callback flushing
- `TTaskManager.Create` now normalizes all DataDB paths into `data\\DeepSync.db`, even when DeepBase is not initialized
- `root.txt` and runtime storage paths are now canonicalized through `uStoragePaths`; first run auto-creates `root.txt` and `data\\`
- Local task persistence now deduplicates existing `sync_tasks` rows and blocks duplicate task creation/update in code
- Syncthing management now uses an API-first strategy with `config.xml` fallback when the embedded GUI/API is not yet reachable
- Remote task start/stop can now update Syncthing folder config through `config.xml` and restart the process to apply changes
- Syncthing startup command line is now aligned with Syncthing 2.x `serve` mode and disables self-restart/auto-upgrade under DeepSync management
- `TTaskManager.Destroy` hardened for test/non-DeepBase environments (safe logger fallback in exception paths)
- `AddLocalTask` / `UpdateLocalTask` now normalize enum-like integer inputs before DB/model use
- GitHub Actions test job now compiles and runs `tests\DeepSyncTests.dpr` (replacing stale `tests\TestRunner.exe` path)
- `TTaskManager` now tracks local task worker threads and removes their queued main-thread callbacks before shutdown, preventing exit-phase hangs in combined suites

### ?? Fixed
- Fixed the Quick Share overlay runtime error `BgRectangle.Fill.Color: Invalid property value`
- Fixed intermittent `FrameDeviceCard already exists` errors during machine-list background refresh

### ?? Testing
- Revalidated build after the add-machine wizard, log sub-tabs, and UI runtime-fix pass on 2026-04-02:
  `build_tests.bat`
- Revalidated i18n-complete packaging pass on 2026-04-02:
  `build_tests.bat`
  language-key diff `0 missing / 0 missing` for `en-US.ini` and `zh-CN.ini`
- Added targeted remote-proxy tunnel regression coverage on 2026-04-01:
  `TestRemoteProxyTunnel = 2/2`
  `build_tests.bat`
  `DeepSync.dproj Debug Win64 build`
- Added final local closure regression pass on 2026-03-30:
  `build_tests.bat`
  `TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped = 1/1`
  `TestTCPTransfer = 37/37`
  `TestTaskManager = 27/27`
  `TestAtomicWrite = 9/9`
  `TestSyncthingManagement = 7/7`
  `TestCloudStorage.TTestCloudStorageFactory = 7/7`
  `TestUIForms.TTestUIForms = 32/32`
  `DeepSyncTests.exe --relay-acceptance help`
- Rebuilt and reran DUnitX test suite on 2026-03-10
- Added targeted Google Drive / ConnectionManager regression coverage on 2026-03-25:
  `TestCloudStorage.TTestCloudStorageFactory = 7/7`
  `TestUIForms.TTestUIForms = 30/30`
  `TestTaskManager = 27/27`
  `TestTCPTransfer.TTestConnectionManager = 11/11`
- Added targeted screen-share bridge regression coverage on 2026-03-26:
  `TestScreenShare = 38/38`
- Added local signaling-server round-trip regression coverage on 2026-03-26:
  `TestTCPTransfer.TTestSignalingClient = 2/2`
- Added local hole-punching and data-path regression coverage on 2026-03-26:
  `TestTCPTransfer.TTestP2PConnection = 1/1`
  `TestTCPTransfer = 33/33`
- Restored full `TestTaskManager` suite (removed historical `Ignore` markers) and extended `TestTaskManagerSmoke` concurrency coverage
- Added UI edit-flow integration regression test for task-card edit pipeline (event -> form backfill -> save -> card refresh)
- Added `TestStoragePaths` and duplicate-local-task regressions
- Expanded `TestSyncthingManagement` to cover remote-task `config.xml` write/pause regression
- Current baseline: 322 found, 319 passed, 3 ignored, 0 failed, 0 errored

### ?? Documentation
- Updated `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, `bugfix.md`, and `CHANGELOG.md` for the add-machine wizard, log sub-tabs, and UI runtime-fix pass
- Added `聆彸婦俋聆??md` for friend/external testers and linked it from `Testing.md`
- Reopened `tasks.md` / `hiDeepDeepDeepDeepDeepStory.md` / `CHANGELOG.md` for the new remote-proxy tunnel workstream and documented that this MVP is TCP tunnel forwarding, not a system VPN
- Updated `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, and `CHANGELOG.md` to reflect code-development closure while leaving external/public-environment validation explicitly pending
- Aligned `README.md`, `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, `Testing.md`, and `API_Reference.md` with current implementation status
- Updated status of QuickShare `TThread.Queue` optimization (#34) to completed
- Updated TaskManager AV issue (#39) to resolved with latest regression coverage
- Clarified current scope boundaries after Google Drive main-flow integration and screen-share WebRTC main-path landing; Syncthing relay protocol, cross-process/NAT-like signaling hole-punching validation, Aliyun resumable APIs, and full non-Windows support remain open
- Documented that `relay://` screen-share devices now stop early when signaling is missing and surface explicit WebRTC/P2P fallback failure reasons when relay tunneling is still unavailable
- Documented that non-Windows screen/audio capture is now a compile-safe degraded path with explicit unsupported logs, not a completed runtime implementation
- Documented that non-Windows direct TCP in `uSyncthingRelay` is now a compile-safe degraded path with explicit unsupported logs, not a completed runtime implementation

---

## [1.1.0-rc.2] - 2025-12-28

### ?? Security Improvements
- **Machine Fingerprint Key**: Replaced hardcoded default password with machine-specific key derived from ComputerName + VolumeSerial + Salt (SHA-256)
- **Enhanced E2E Extension Protection**: Changed file extension encryption from XOR to AES-256-CBC
- **GetDynamicKey Cleanup**: Now returns machine fingerprint key instead of empty string

### ??New Features
- **Transfer Speed Limiting**: Added `SpeedLimitKBps` option to `TFileCopyOptions` for bandwidth control
- **Conflict Manager**: New `uConflictManager.pas` with conflict detection, recording, and batch resolution
- **Aliyun Drive Client**: Complete ICloudStorage implementation (GetObjectInfo, Download, Upload, Delete, Copy, CreateDirectory)

### ?? Bug Fixes
- Fixed `Test_AppTheme_Colors` test failure by adding `TAppTheme.Initialize` call
- Fixed encrypt/decrypt key inconsistency in `uBasicProtection.pas`
- Fixed memory leak in `uNetworkResilience.pas` ExecuteWithRetry

### ?? Testing
- Added `TestIntegration.pas` with integration tests for:
  - Network resilience (circuit breaker, retry policy)
  - Large file transfer (copy, progress, cancellation)
  - Conflict management
  - Speed limiting
- All 266 tests passing (252 passed, 14 ignored, 0 failed)

### ?? Documentation
- Added Cloud Storage Clients section to API_Reference.md
- Created tasks.md for tracking improvement tasks

---

## [1.1.0-rc.1] - 2025-12-24

### ?? Highlights
- **Device Preview**: Preview device info before adding
- **Network Resilience**: Exponential backoff retry + circuit breaker pattern
- **Health Check**: System health monitoring (disk space, network, Syncthing)
- **Theme System**: Light/Dark/System theme switching

### ??New Features
- ?? Device preview panel showing ID (masked), name, address, and status
- ?? `TSimpleCircuitBreaker` - Circuit breaker for network fault tolerance
- ?? `TNetworkResilience.ExecuteWithRetry` - Exponential backoff retry
- ?? `THealthChecker` - System health monitoring with disk/network/Syncthing checks
- ?? Dynamic theme system with Light/Dark/System modes
- ?? Global hotkeys: Ctrl+Shift+V (QuickShare), Ctrl+Shift+O (Main window)
- ?? E2E encryption for QuickShare (AES-256-CBC)
- ?? QR code device pairing
- ?? Sound notification for received items
- ?? QuickShare context menu (Copy/Open, Open folder, Resend, Delete)
- ????Drag-and-drop auto-send for QuickShare

### ?? Bug Fixes
- Fixed SyncthingAPI retry logic to use circuit breaker protection
- Fixed DeepBase.Resilience generic compilation issues (replaced with simplified implementation)

### ?? Improvements
- Integrated DeepBase.FormState for ScreenViewerForm window state persistence
- Integrated DeepBase.MRU for QuickShare hiDeepDeepDeepDeepDeepStory persistence
- Integrated DeepBase.Config for theme settings persistence
- Health check thresholds: 80% warning, 95% critical, 1GB minimum free space

### ?? Documentation
- Streamlined README with Roadmap and FAQ sections
- Added CHANGELOG.md with standardized format

---

## [1.1.0-beta.2] - 2025-12-16

### ?? Highlights
- **DeepBase Integration**: i18n, logging, and config system unified
- **BaiduPan & OneDrive**: Full cloud storage API support
- **S3 Conflict Resolution**: Manual conflict selection UI

### ??New Features
- ?? System language auto-detection on startup
- ?? Language settings UI with "Follow System" option
- ?? OneDrive API client with OAuth2 + PKCE
- ?? BaiduPan API client with chunked upload (4MB)
- ?? S3 manual conflict resolution with "Apply to all" option

### ?? Bug Fixes
- Fixed S3 `FOwnsConfig` ownership management
- Fixed S3 `AbortMultipartUpload` on exception
- Fixed S3 XML document parsing `Active` state check
- Fixed S3 stream position reset for retry

### ?? Improvements
- Logs routed to DeepBase.Logging
- Config unified to DeepBase.Config
- FormState for MainForm using DeepBase.FormState

---

## [1.1.0-beta.1] - 2025-12-15

### ?? Highlights
- **Cloud Storage**: S3/AliyunDrive/OneDrive integration
- **i18n Expansion**: 20 languages supported

### ??New Features
- ?? S3-compatible storage support (AWS/OSS/COS/MinIO/OBS)
- ?? AliyunDrive API with OAuth2 PKCE
- ?? 18 new language packs (ar-SA, de-DE, es-ES, fr-FR, hi-IN, id-ID, it-IT, ja-JP, ko-KR, nl-NL, pl-PL, pt-BR, ru-RU, sv-SE, th-TH, tr-TR, vi-VN, zh-TW)
- ?? Language pack generation and translation scripts

### ?? Improvements
- S3 incremental sync with ETag/MD5 comparison
- S3 multipart upload for files >100MB
- Cloud storage unified abstraction layer (`ICloudStorage`)

---

## [1.0.0] - 2025-12-14

### ?? Highlights
- **Initial Release**: Core sync engine, QuickShare, Share Screen
- **Syncthing Integration**: P2P encrypted sync
- **Multi-platform**: Windows primary, macOS/Android planned

### ??New Features
- ?? Local folder sync with bidirectional support
- ?? Syncthing integration for remote sync
- ?? WebDAV sync for NAS/cloud storage
- ??QuickShare: Text/file/image quick transfer
- ????Share Screen: Multi-cursor collaborative viewing
- ????Delayed delete with recycle bin management
- ?? Sync hiDeepDeepDeepDeepDeepStory and statistics
- ?? System tray with notifications

### ?? Improvements
- Atomic file writing to prevent corruption
- Single instance enforcement
- Auto-start on Windows login
- Window position memory

---

## Version HiDeepDeepDeepDeepDeepStory Summary

| Version | Date | Highlights |
|---------|------|------------|
| 1.1.0-rc.2 | 2025-12-28 | Machine Fingerprint Key, Conflict Manager, Speed Limiting |
| 1.1.0-rc.1 | 2025-12-24 | Device Preview, Resilience, Health Check, Themes |
| 1.1.0-beta.2 | 2025-12-16 | DeepBase Integration, BaiduPan, OneDrive |
| 1.1.0-beta.1 | 2025-12-15 | S3 Cloud Storage, i18n 20 Languages |
| 1.0.0 | 2025-12-14 | Initial Release |

---

[1.1.0-rc.2]: https://github.com/user/DeepSync/compare/v1.1.0-rc.1...v1.1.0-rc.2
[1.1.1] - 2026-05-11: https://github.com/user/DeepSync/compare/v1.1.0-rc.2...HEAD
[1.1.0-rc.1]: https://github.com/user/DeepSync/compare/v1.1.0-beta.2...v1.1.0-rc.1
[1.1.0-beta.2]: https://github.com/user/DeepSync/compare/v1.1.0-beta.1...v1.1.0-beta.2
[1.1.0-beta.1]: https://github.com/user/DeepSync/compare/v1.0.0...v1.1.0-beta.1
[1.0.0]: https://github.com/user/DeepSync/releases/tag/v1.0.0
