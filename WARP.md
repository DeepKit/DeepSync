# WARP.md

This file provides guidance to WARP (warp.dev) when working with code in this repository.

## Project overview

DeepSync is a Windows-focused, Delphi-based file synchronization suite built on top of the mature `syncLocal` engine and expanded with a cross-platform FMX UI and optional P2P screen-sharing.

Key pieces:
- **FMX desktop app (`DeepSync.dpr` at repo root)** �?Main GUI application (`src/forms/uMainForm.pas`, `src/frames/*`, `src/core/*`) that manages sync tasks, integrates with Syncthing, exposes quick file sharing, and screen sharing.
- **Core sync engine (`uSync*`, `uFile*`, `uWebDAV*`, etc.)** �?VCL-style units at repo root implementing scanning, comparison, copying, delayed delete/recycle, WebDAV sync, path security, credential storage, logging, performance monitoring, and exception handling. These are consumed by both the legacy `syncLocal` app and the FMX DeepSync frontend via `uTaskManager`.
- **Syncthing integration (`src/core/uSyncthing*.pas`)** �?Wraps the Syncthing process and REST API to provide device and folder management and remote-sync capabilities.
- **QuickShare & screen sharing (`src/core/uQuickShare*`, `src/core/uScreenShare*`, `src/forms/uQuickShareForm.pas`, `uScreenShareForm.pas`, `uScreenViewerForm.pas`)** �?Local quick-send flows and screen-sharing features that reuse the sync engine for data transfer and can also leverage a WebRTC path.
- **WebRTC layer (`webrtc/js/*.js`, `scripts/signaling_server.py`)** �?Browser-based WebRTC frontend (embedded via WebView2) plus a small Python signaling server, used for P2P screen broadcasting and viewing.
- **Tests (`tests/*.pas`, `tests/DeepSyncTests.dpr`)** �?DUnitX test runner plus focused unit tests around logging, atomic writes, TaskManager behavior, UI-related DTOs, and screen sharing. NUnit XML output is written to `tests/dunitx-results.xml`.
- **FMX prototype under `DeepSync/`** �?Earlier cross-platform DeepSync project with its own `DeepSync.dpr` and `src/` tree. It mirrors the main app’s structure and is useful as reference, but the primary shipping app and build script target the root-level `DeepSync.dpr`.
- **Documentation (`docs/*.md`)** �?`docs/hiDeepDeepDeepDeepDeepStory.md` and `docs/tasks.md` describe the phased development, list major subsystems (sync engine, WebDAV, logging, exception framework, WebDAV resume, secure strings, i18n, performance monitor, etc.), and are the best entry point to understand past decisions and completed work.

High-level architecture:
- **Sync engine layer (root `u*` units)**
  - `uSyncEngine`, `uSyncTask*`, `uSyncFilter`, `uSyncPresets`, `uSyncDatabase`, `uSyncTaskExecutor`, `uSyncTaskMonitor`, `uSyncTaskRepository` implement task modeling, scheduling, persistence, and execution.
  - `uFileScanner`, `uFastFileEnumerator`, `uFileSyncComparer*` handle filesystem traversal and change detection.
  - `uFileCopyUtils` handles high-performance, resumable file copying with chunking and parallelism.
  - `uDelayedDelete`, `uRecycleManager*`, and the `recycle_items` table manage recycle-bin-style delayed deletes.
  - `uWebDAVClient` and `uWebDAVSyncProvider` implement WebDAV as an alternative remote backend, including resumable transfers.
  - Cross-cutting concerns: `uExceptionHandler` (centralized exception taxonomy and handling), `uAppConfig` (configuration), `uPathSecurity` and `uAntiTamperPackage` (safety checks), `uBasicProtection` (AES-256 encryption, machine fingerprint key, credential storage), `uNetworkResilience` (retry + circuit breaker).
- **Legacy Windows UI (`syncLocal.dpr` and related forms)**
  - Classic Win32/VCL UI (e.g. `uSyncLocalMain.pas`, `uSyncSettings*`, `uSyncTaskEdit*`, `uSyncHiDeepDeepDeepDeepDeepStory*`, WebDAV dialogs) built directly on the sync engine. Still provides many dialogs and flows referenced in documentation and tests.
- **FMX DeepSync UI layer (`DeepSync.dpr` + `src/*` at root)**
  - Entry point `DeepSync.dpr` starts an FMX app and, on Windows, wires in `uSingleInstance`, `uAutoStart`, `uTrayIcon`, `uDialogUtils`, and `uAtomicWrite` for single-instance behavior, auto-start, system tray, dialogs, and atomic file operations.
  - `uMainForm` is the primary shell: it owns the side panel (`uSidePanelFrame`), task cards (`uTaskCardFrame`), log panel, status bar, empty state, tray icon (Windows), quick share entry points, and screen share entry points.
  - `uTaskManager` bridges the UI to the sync engine and Syncthing:
    - Holds in-memory representations of local and remote tasks and persists them via `TSyncDatabase`.
    - Owns a `TSyncEngine` instance and drives it asynchronously (using anonymous threads and cancellation tokens) while synchronizing progress back to the UI via `TThread.Synchronize`.
    - Manages a `TSyncthingProcess` and `TSyncthingAPI` to start/stop Syncthing, track devices/folders, and react to Syncthing events.
  - Forms such as `uNewLocalTaskForm`, `uNewRemoteTaskForm`, `uDeviceManagerForm`, `uSettingsForm`, `uConflictResolveForm`, `uSyncHiDeepDeepDeepDeepDeepStoryForm`, and `uFilterRulesForm` encapsulate discrete workflows and dialogs.
  - The FMX project is explicitly structured to be cross-platform, but many integrations (tray icon, auto-start, single-instance) are `{$IFDEF MSWINDOWS}` and only active on Windows.
- **QuickShare and screen sharing**
  - `uQuickShareManager` and `uQuickShareForm` provide a simplified “send this quickly�?flow on top of existing sync capabilities.
  - Screen sharing is split across core units (`uScreenCapture`, `uScreenShareServer`, `uScreenShareClient`, `uAudioCapture`, `uScreenShareProtocol`, `uSyncScreenShare`, `uSyncthingRelay`) and forms (`uScreenShareForm`, `uScreenViewerForm`).
  - The browser-based WebRTC frontend in `webrtc/js` uses:
    - `WebRTCManager` for getting a display capture stream and managing `RTCPeerConnection` instances.
    - `SignalingClient` for WebSocket/HTTP signaling.
    - `App` (`app.js`) to drive broadcast/view modes, UI state, and integration with Delphi via `window.chrome.webview.postMessage` and message listeners.
  - `scripts/signaling_server.py` is a minimal Flask-based signaling hub for exchanging SDP and ICE candidates, with in-memory user and message storage and simple `/register`, `/users`, `/signal`, `/poll`, `/offer`, `/answer`, `/candidate`, and `/health` endpoints.

The `docs/hiDeepDeepDeepDeepDeepStory.md` file documents each development phase in detail and is the best reference for understanding which units own which responsibilities, how they evolved, and what technical debt has already been addressed.

## Version and branching

- **v1.0.0** (tag on master): First stable release with LAN sync, Syncthing remote sync, QuickShare, screen sharing, WebDAV support.
- **v1.1.0-rc.2** (dev): Cloud storage, E2E encryption, resilience, themes. 266 tests (252 passed, 14 ignored).
- **master branch**: Stable release branch. Only merge verified features.
- **dev branch**: Active development.

### Phase 11 focus: Cloud storage integration
Planned cloud storage backends:
- **S3-compatible**: AWS S3, Alibaba OSS, Tencent COS, MinIO, Huawei OBS
- **Chinese cloud drives**: Baidu Pan, Aliyun Drive (via OAuth2 + REST API)
- **International**: OneDrive (Microsoft Graph API), Google Drive (optional)

Existing cloud/NAS support in v1.0.0:
- WebDAV (Synology, QNAP, Jianguoyun, NextCloud)
- SMB/CIFS network shares
- Syncthing P2P

## Common commands and workflows

All shell examples assume Windows + PowerShell (`pwsh`) from the repo root `D:\_Progs\02Business\DeepSync`.

### Build DeepSync (FMX app)

The main build is driven by `scripts/build.ps1`, which compiles the root `DeepSync.dpr` with the 64-bit Delphi compiler and optionally packages a distributable ZIP.

- **Debug build (no clean, no packaging):**
  - `pwsh -File .\scripts\build.ps1`
- **Release build:**
  - `pwsh -File .\scripts\build.ps1 -Release`
- **Clean and rebuild release:**
  - `pwsh -File .\scripts\build.ps1 -Clean -Release`
- **Release build and create ZIP package under `dist/`:**
  - `pwsh -File .\scripts\build.ps1 -Release -Package`

Notes:
- The script assumes a Delphi installation at `d:\Program Files (x86)\Embarcadero\Studio\23.0` and uses `bin\dcc64.exe`. If your Delphi is installed elsewhere, update `$DelphiPath` in `scripts/build.ps1`.
- Output binaries are written to `bin\DeepSync.exe` if `bin/` exists, otherwise next to `DeepSync.dpr`. Packaged releases land under `dist/DeepSync-<version>-win64/` and `dist/DeepSync-<version>-win64.zip`.

### Run the built app

After a successful build (via the script or IDE), run the main app from PowerShell:
- If `bin\DeepSync.exe` exists:
  - `.& .\bin\DeepSync.exe`
- If built next to the project file:
  - `.& .\DeepSync.exe`

Command-line options used by the app:
- `--minimized` or `-m` �?Start minimized to the system tray (see `uMainForm.FormCreate`).

### Running tests (DUnitX)

Tests are written using DUnitX and wired together in `tests/DeepSyncTests.dpr`:
- Open `tests/DeepSyncTests.dpr` in the Delphi IDE, build a 64-bit console executable (commonly `tests\DeepSyncTests.exe`).
- From the repo root, run the tests executable in PowerShell:
  - `.& .\tests\DeepSyncTests.exe`
- Test results are emitted both to the console and as an NUnit-style XML report at the path configured by `TDUnitX.Options.XMLOutputFile` (by default, `tests\dunitx-results.xml` already exists as an example).

DUnitX supports command-line filters via `TDUnitX.CheckCommandLine`. To focus on a subset of tests, you can pass options such as:
- `.& .\tests\DeepSyncTests.exe --run=TestTaskManager.TTestTaskManager.Test_AddLocalTask`

Refer to the DUnitX documentation for the full set of command-line options.

### WebRTC signaling server

The WebRTC screen-sharing prototype expects a signaling server defined in `scripts/signaling_server.py`.

Local development workflow:
1. Install dependencies (once):
   - `pip install flask flask-cors`
2. Start the signaling server:
   - `python .\scripts\signaling_server.py`
3. By default the server listens on `http://<host>:8080` and exposes:
   - `/register`, `/users`, `/signal`, `/poll`, `/offer`, `/answer`, `/candidate`, `/health`, and a simple HTML status page at `/`.
4. In the WebRTC web UI, set the signaling server URL to match (e.g. `ws://localhost:8080` or `http://localhost:8080` for HTTP polling).

For production-like deployment, the script’s header comments outline a minimal approach using `gunicorn` behind an HTTP(S) proxy; follow those notes if you need a hardened deployment.

### WebRTC browser client

The front-end code in `webrtc/js` is plain JavaScript and does not require a build step.

Typical development steps:
- Serve the `webrtc` directory (e.g., using a static file server or embedding it in the Delphi app via WebView2).
- Start the signaling server as described above.
- Use the web UI to:
  - Start a broadcast session (screen capture via `WebRTCManager.captureScreen`) and share screen/audio.
  - Connect from a viewer using the broadcaster’s ID and observe remote video playback, stats, and optional full-screen/PiP controls.
- The JS `App` object communicates with Delphi through `window.chrome.webview.postMessage` and a matching message listener to synchronize state and invoke app actions from the Delphi side.

## Quick transfer and screen sharing architecture (Phase 9)

### Quick transfer system
- **Fast file/text/image transfer** between connected devices
- **Floating dock window** that can be docked to main window or floating independently
- **Transfer modes**: Auto-select (local TCP for LAN, WebRTC for remote)
- **HiDeepDeepDeepDeepDeepStory tracking**: Persisted via DeepBase MRU
- **E2E encryption**: AES-256-CBC with PBKDF2-derived shared key
- **Implementation**: `UtilsQuickshare.pas` (mixed TCP + Syncthing transfer)

### Screen sharing with multi-cursor collaboration
- **Dual implementation**:
  - Delphi TCP: GDI + JPEG for LAN (primary, simple)
  - WebRTC: Browser-based for remote (secondary, advanced)
- **Multi-cursor system**: Up to 1+3 remote cursors
  - Auto-colored cursors with device names
  - Fade-out animation after idle
  - Broadcaster controls which viewers can show cursors
- **Floating toolbar**: Semi-transparent, draggable, 2-row layout showing viewer list and cursor toggles
- **Implementation**: `UtilsScreenShare.pas`, `HelperMultiCursor.pas`

### Syncthing integration
- **Auto-initialization**: Bundled `syncthing.exe` auto-extracted to `syncthing/` on first run
- **Silent operation**: No user prompts, runs in background
- **Device discovery**: All quick transfer and screen sharing features use Syncthing device list
- **P2P tunneling**: Automatic NAT traversal via Syncthing relay

### DeepBase framework integration
- **Config**: `DeepBase.Config` for all settings (not INI/JSON files)
- **i18n**: `T()` / `TFmt()` for all user-facing text
- **Logging**: `Logger()` for all logging
- **FormState**: `DeepBase.FormState` for window positions
- **MRU**: HiDeepDeepDeepDeepDeepStory records stored in DataDB (separate from ConfigDB)
- **Database separation**: ConfigDB (DeepBase 23 tables) + DataDB (DeepSync business tables)

## Working effectively in this codebase

### Where to start for new features

- **For core sync behavior changes** (e.g., new filtering rules, new remote backends, performance or safety tweaks):
  - Start from `docs/hiDeepDeepDeepDeepDeepStory.md` and locate the relevant module (e.g., `uSyncEngine`, `uSyncTaskExecutor`, `uFileCopyUtils`, `uWebDAVClient`, `uPathSecurity`, `uExceptionHandler`).
  - Trace into the corresponding unit(s) from the `uses` clauses in `DeepSync.dpr`, `syncLocal.dpr`, `uTaskManager`, or test units under `tests/`.
- **For UI flows in the FMX app**:
  - Begin with `src/forms/uMainForm.pas` for navigation, side panel, logging, and task card orchestration.
  - Use `uTaskManager` to find how a given UI action ultimately drives the sync engine or Syncthing.
  - Dialogs for conflicts, hiDeepDeepDeepDeepDeepStory, filter rules, settings, and device management each live in their own `u*.pas` unit under `src/forms`.
- **For screen sharing and WebRTC**:
  - Delphi side: `uScreenCapture`, `uScreenShareServer`, `uScreenShareClient`, `uAudioCapture`, `uScreenShareProtocol`, `uSyncScreenShare`, `uSyncthingRelay`, and associated forms.
  - JS side: `webrtc/js/app.js`, `webrtc/js/webrtc.js`, `webrtc/js/signaling.js`, plus `scripts/signaling_server.py`.

### Testing and verification strategy

- Use the DUnitX tests in `tests/` as a guide to expected behavior for key subsystems such as logging (`uLogger`), atomic writes (`uAtomicWrite`), TaskManager behavior, UI DTOs, and parts of the screen-sharing stack.
- When modifying or extending those units, add or adjust tests under `tests/*.pas` and re-run `DeepSyncTests.exe` to keep the NUnit XML output passing.
- For changes in WebDAV, credential management, secure strings, and exception handling, consult the sections in `docs/hiDeepDeepDeepDeepDeepStory.md` that describe the existing guarantees, since many edge cases (e.g., resume behavior, TLS minimum versions, secure memory clearing) are already carefully defined.
