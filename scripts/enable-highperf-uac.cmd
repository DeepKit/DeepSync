@echo off
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"
set "NO_PAUSE=0"
if /I "%~1"=="--no-pause" set "NO_PAUSE=1"

net session >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [DeepSync] Requesting administrator elevation to enable High-Perf service...
    set "SELF_CMD=%~f0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "$q=[char]34; $arg='/c '+$q+$q+$env:SELF_CMD+$q+' '+$env:SELF_ARGS+$q; $p=Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -Verb RunAs -Wait -PassThru; if ($null -eq $p) { exit 1 } else { exit $p.ExitCode }"
    exit /b %ERRORLEVEL%
)

echo [DeepSync] Enabling DeepSyncAgent service via install-agent-service.ps1...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%install-agent-service.ps1" -StartAfterInstall
set "RC=%ERRORLEVEL%"

if %RC% EQU 0 (
    echo [DeepSync] OK: DeepSyncAgent service installed/started.
    echo [DeepSync] NOTE: NTFS USN indexer DeepIndexSvc.exe activates in DS-WP1B ^(Gate-H5^).
    echo [DeepSync] Standard Tier-0 scanner remains the safe default fallback.
) else (
    echo [DeepSync] FAILED: install-agent-service.ps1 exited with code %RC%.
)

if "%NO_PAUSE%"=="0" pause
exit /b %RC%
