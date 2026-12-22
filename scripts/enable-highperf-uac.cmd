@echo off
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"
set "NO_PAUSE=0"
set "FORWARD_ARGS="
for %%A in (%*) do (
    if /I "%%~A"=="--no-pause" (
        set "NO_PAUSE=1"
    ) else (
        call set "FORWARD_ARGS=%%FORWARD_ARGS%% %%~A"
    )
)

net session >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [DeepSync] Requesting administrator elevation to enable High-Perf NTFS USN service...
    set "SELF_CMD=%~f0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "$q=[char]34; $arg='/c '+$q+$q+$env:SELF_CMD+$q+' '+$env:SELF_ARGS+$q; $p=Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -Verb RunAs -Wait -PassThru; if ($null -eq $p) { exit 1 } else { exit $p.ExitCode }"
    exit /b %ERRORLEVEL%
)

set "INDEX_SVC_EXE="
if exist "%SCRIPT_DIR%..\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\DeepIndexSvc.exe"
if not defined INDEX_SVC_EXE if exist "%SCRIPT_DIR%..\bin\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\bin\DeepIndexSvc.exe"
if not defined INDEX_SVC_EXE if exist "%SCRIPT_DIR%..\..\DeepBase\BuildOutput\index-service\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\..\DeepBase\BuildOutput\index-service\DeepIndexSvc.exe"

if not defined INDEX_SVC_EXE (
    echo [DeepSync] ERROR: DeepIndexSvc.exe not found next to DeepSync package or sibling DeepBase BuildOutput.
    if "%NO_PAUSE%"=="0" pause
    exit /b 2
)

echo [DeepSync] Using index service binary: %INDEX_SVC_EXE%
sc.exe query DeepBaseFsIndexSvc >nul 2>&1
if %ERRORLEVEL% EQU 0 goto :do_upgrade

echo [DeepSync] Installing DeepBaseFsIndexSvc...
"%INDEX_SVC_EXE%" --install
set "RC=%ERRORLEVEL%"
goto :after_install

:do_upgrade
echo [DeepSync] DeepBaseFsIndexSvc already installed; upgrading in place...
"%INDEX_SVC_EXE%" --upgrade
set "RC=%ERRORLEVEL%"

:after_install
if %RC% NEQ 0 (
    echo [DeepSync] FAILED: DeepIndexSvc install/upgrade exited with code %RC%.
    if "%NO_PAUSE%"=="0" pause
    exit /b %RC%
)

"%INDEX_SVC_EXE%" --status
set "STATUS_RC=%ERRORLEVEL%"
if %STATUS_RC% NEQ 0 (
    echo [DeepSync] FAILED: DeepBaseFsIndexSvc status check returned code %STATUS_RC%.
    if "%NO_PAUSE%"=="0" pause
    exit /b %STATUS_RC%
)

set "AGENT_EXE="
if exist "%SCRIPT_DIR%..\DeepSync.Agent.exe" set "AGENT_EXE=%SCRIPT_DIR%..\DeepSync.Agent.exe"
if not defined AGENT_EXE if exist "%SCRIPT_DIR%..\bin\DeepSync.Agent.exe" set "AGENT_EXE=%SCRIPT_DIR%..\bin\DeepSync.Agent.exe"
if not defined AGENT_EXE if exist "%SCRIPT_DIR%..\bin\Win64\Debug\DeepSync.Agent.exe" set "AGENT_EXE=%SCRIPT_DIR%..\bin\Win64\Debug\DeepSync.Agent.exe"

if not defined AGENT_EXE goto :done_ok
if not exist "%SCRIPT_DIR%install-agent-service.ps1" goto :done_ok
echo [DeepSync] Installing/starting DeepSyncAgent service...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%install-agent-service.ps1" -AgentPath "%AGENT_EXE%" -StartAfterInstall
set "AGENT_RC=%ERRORLEVEL%"
if %AGENT_RC% NEQ 0 (
    echo [DeepSync] WARNING: install-agent-service.ps1 exited with code %AGENT_RC%; DeepBaseFsIndexSvc remains active.
)

:done_ok
echo [DeepSync] OK: High-Perf NTFS USN service (DeepBaseFsIndexSvc) is running.
if "%NO_PAUSE%"=="0" pause
exit /b 0
