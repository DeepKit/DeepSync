@echo off
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"
set "NO_PAUSE=0"
set "PURGE_DATA=0"
for %%A in (%*) do (
    if /I "%%~A"=="--no-pause" set "NO_PAUSE=1"
    if /I "%%~A"=="--purge-data" set "PURGE_DATA=1"
)

net session >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [DeepSync] Requesting administrator elevation to disable High-Perf NTFS USN service...
    set "SELF_CMD=%~f0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "$q=[char]34; $arg='/c '+$q+$q+$env:SELF_CMD+$q+' '+$env:SELF_ARGS+$q; $p=Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -Verb RunAs -Wait -PassThru; if ($null -eq $p) { exit 1 } else { exit $p.ExitCode }"
    exit /b %ERRORLEVEL%
)

set "RC=0"
set "INDEX_SVC_EXE="
if exist "%SCRIPT_DIR%..\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\DeepIndexSvc.exe"
if not defined INDEX_SVC_EXE if exist "%SCRIPT_DIR%..\bin\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\bin\DeepIndexSvc.exe"
if not defined INDEX_SVC_EXE if exist "%SCRIPT_DIR%..\..\DeepBase\BuildOutput\index-service\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%SCRIPT_DIR%..\..\DeepBase\BuildOutput\index-service\DeepIndexSvc.exe"
if not defined INDEX_SVC_EXE if exist "%ProgramFiles%\DeepBase\IndexSvc\DeepIndexSvc.exe" set "INDEX_SVC_EXE=%ProgramFiles%\DeepBase\IndexSvc\DeepIndexSvc.exe"

if not defined INDEX_SVC_EXE goto :fallback_sc
if "%PURGE_DATA%"=="1" goto :uninstall_purge
echo [DeepSync] Uninstalling DeepBaseFsIndexSvc...
"%INDEX_SVC_EXE%" --uninstall
set "RC=%ERRORLEVEL%"
goto :after_index_uninstall

:uninstall_purge
echo [DeepSync] Uninstalling DeepBaseFsIndexSvc and purging index data...
"%INDEX_SVC_EXE%" --uninstall --purge-data
set "RC=%ERRORLEVEL%"
goto :after_index_uninstall

:fallback_sc
sc.exe query DeepBaseFsIndexSvc >nul 2>&1
if %ERRORLEVEL% NEQ 0 goto :after_index_uninstall
echo [DeepSync] Removing DeepBaseFsIndexSvc via sc.exe...
sc.exe stop DeepBaseFsIndexSvc >nul 2>&1
sc.exe delete DeepBaseFsIndexSvc >nul 2>&1
set "RC=%ERRORLEVEL%"

:after_index_uninstall
if %RC% EQU 0 (
    if exist "%ProgramFiles%\DeepBase\IndexSvc" rd /s /q "%ProgramFiles%\DeepBase\IndexSvc" >nul 2>&1
    if "%PURGE_DATA%"=="1" if exist "%ProgramData%\DeepBase\IndexSvc" rd /s /q "%ProgramData%\DeepBase\IndexSvc" >nul 2>&1
)
sc.exe query DeepIndexSvc >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    echo [DeepSync] Removing legacy DeepIndexSvc service...
    sc.exe stop DeepIndexSvc >nul 2>&1
    sc.exe delete DeepIndexSvc >nul 2>&1
)

if not exist "%SCRIPT_DIR%uninstall-agent-service.ps1" goto :after_agent_uninstall
echo [DeepSync] Stopping and removing DeepSyncAgent service...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%uninstall-agent-service.ps1" -Force
set "AGENT_RC=%ERRORLEVEL%"
if %AGENT_RC% NEQ 0 (
    if %RC% EQU 0 set "RC=%AGENT_RC%"
)

:after_agent_uninstall
if %RC% EQU 0 (
    echo [DeepSync] OK: Restored zero-service Tier-0 portable state.
) else (
    echo [DeepSync] FAILED: uninstall exited with code %RC%.
)

if "%NO_PAUSE%"=="0" pause
exit /b %RC%
