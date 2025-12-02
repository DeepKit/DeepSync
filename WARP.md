# WARP.md

This file provides guidance to WARP (warp.dev) when working with code in this repository.

## Project Overview

**syncLocal** is a Delphi (Object Pascal) Windows application for real-time and manual local file synchronization. It uses FireDAC with SQLite for persistence and VCL for the GUI.

## Build Commands

```powershell
# Compile main application (64-bit)
& "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\dcc64.exe" -B "D:\_Progs\02Business\syncLocal\syncLocal.dpr"

# Compile test project
& "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\dcc64.exe" -B "D:\_Progs\02Business\syncLocal\Tests\syncLocalTests.dpr"
```

## Running Tests

Tests use **DUnitX** framework.

```powershell
# Run all tests
.\Tests\syncLocalTests.exe

# Quiet mode (CI-friendly)
.\Tests\syncLocalTests.exe -console:quiet

# Generate XML report
.\Tests\syncLocalTests.exe -xml:test-results.xml
```

## Command-Line Parameters

- `/silent` - Start minimized to system tray (for autostart)
- `/config` - Open settings dialog on launch
- `/sync` - Run one-off sync for all enabled tasks and exit (headless mode)

## Runtime Requirements

The application requires a `root.txt` file in the same directory as the executable. This file must contain the path to the project root directory where `<ExeName>.db` (SQLite database) is located. If either is missing, the application exits immediately (fail-closed).

## Architecture

### Core Components

| Module | Responsibility |
|--------|----------------|
| `syncLocal.dpr` | Application entry point, single-instance mutex, database bootstrap |
| `uSyncEngine.pas` | Core sync engine: `TSyncTask` (individual task) and `TSyncEngine` (task manager). Handles manual/realtime sync, debouncing, file stability detection, retry logic |
| `uSyncDatabase.pas` | SQLite data access layer via FireDAC. Thread-safe with `TCriticalSection`. Manages tasks, presets, history, and file states |
| `uSyncLocalMain.pas` | Main VCL form, tray icon, timers for periodic full rescan (60min) and recycle bin cleanup (6hr) |
| `uFileSystemWatcher.pas` + `uNativeFileWatcher.pas` | File system monitoring (native API with polling fallback) |
| `uRealtimeSyncManager.pas` | Alternative realtime scheduler with debounce configuration |

### Supporting Modules

- `uDatabaseConfig.pas` - Reads `root.txt` and resolves database path
- `uDelayedDelete.pas` - Soft-delete with `.syncLocal_recycle/` directory
- `uSyncPresets.pas` - File type filter presets (images, videos, documents, etc.)
- `uConflictResolver.pas` - Bidirectional sync conflict resolution
- `uNetworkPathManager.pas` / `uNetworkRecovery.pas` - UNC path handling and reconnection
- `uLogger.pas` - Structured logging to file/debug output
- `uPathSecurity.pas` - Path traversal and symlink protection
- `uFileHasher.pas` - SHA-256 hashing (full, sample, quick modes)
- `uFileScanner.pas` - Iterative directory scanning
- `uFailedFileRetry.pas` - Failed file queue with exponential backoff

### Sync Flow

1. **Manual mode**: User triggers sync via UI or `/sync` CLI
2. **Realtime mode**: Native file watcher → debounce (2s default) → incremental sync
3. **Fallback**: If native watch fails, falls back to 500ms polling
4. **Large files**: Stability check (10s quiet, 2min timeout) → shared-read test → copy with 3 retries (10s/30s/60s)
5. **Full rescan**: Every 60 minutes as a consistency safety net

### Key Types (uSyncDatabase.pas)

- `TSyncMode`: `smManual`, `smRealtime`
- `TSyncDirection`: `sdSourceToTarget`, `sdTargetToSource`, `sdBidirectional`
- `TSyncStatus`: `ssIdle`, `ssRunning`, `ssPaused`, `ssError`, `ssCompleted`
- `TConflictStrategy`: `csSourcePriority`, `csTargetPriority`, `csNewerPriority`, `csAskUser`

## Conventions

- Unit names follow `u<ModuleName>.pas` pattern
- Form units include both `.pas` and `.dfm` files
- Test units follow `u<ModuleName>Tests.pas` pattern in `Tests/` directory
- Logs written to `logs/syncLocal.log` relative to executable
- Registry key for settings: `HKCU\Software\syncLocal`
