@echo off
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"
set "NO_PAUSE=0"
if /I "%~1"=="--no-pause" set "NO_PAUSE=1"

net session >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [DeepSync] Requesting administrator elevation to disable High-Perf service...
    set "SELF_CMD=%~f0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "$q=[char]34; $arg='/c '+$q+$q+$env:SELF_CMD+$q+' '+$env:SELF_ARGS+$q; $p=Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -Verb RunAs -Wait -PassThru; if ($null -eq $p) { exit 1 } else { exit $p.ExitCode }"
    exit /b %ERRORLEVEL%
)

echo [DeepSync] Stopping and removing DeepSyncAgent service...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%uninstall-agent-service.ps1" -Force
set "RC=%ERRORLEVEL%"

sc.exe query DeepIndexSvc >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    echo [DeepSync] Stopping and removing DeepIndexSvc service...
    sc.exe stop DeepIndexSvc >nul 2>&1
    sc.exe delete DeepIndexSvc >nul 2>&1
)

if %RC% EQU 0 (
    echo [DeepSync] OK: Restored zero-service Tier-0 state.
) else (
    echo [DeepSync] FAILED: uninstall-agent-service.ps1 exited with code %RC%.
)

if "%NO_PAUSE%"=="0" pause
exit /b %RC%
