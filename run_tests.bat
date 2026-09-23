@echo off
setlocal

REM Canonical env (BDS 37.0). The old Studio\23.0 path no longer exists and
REM rsvars.bat swallows the failure, which used to cause false "builds".
call "%~dp0..\scripts\env\delphi-13.1.bat"
if not exist "%BDS%\bin\dcc64.exe" (
    echo [TEST] FATAL: BDS="%BDS%" has no dcc64.exe - refusing to continue.
    exit /b 1
)

REM Build Tests
cd /d "D:\_Progs\02Business\DeepSync\Tests"

set UNIT_PATHS=D:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\Libs;D:\_Progs\02Business\DeepBase\include

echo Building DeepSyncTests...
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"..\bin\Win64\Debug" -N0"..\bin\Win64\Debug" -DDEBUG DeepSyncTests.dpr

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo TEST BUILD FAILED
    goto :end
)

echo.
echo Running Core Test Suite...
echo ========================================
echo Core fixtures: all except Subprocess/SlowIntegration
echo.
cd /d "D:\_Progs\02Business\DeepSync\bin\Win64\Debug"
.\DeepSyncTests.exe -r:TestStoragePaths,TestNamedPipeJsonTransport,TestRemoteProxyTunnel,TestTaskManager,TestTaskManagerSmoke,TestSyncthingManagement,TestAtomicWrite,TestAsyncLogger,TestQuickShareManager,TestScreenViewerRuntime,TestUIForms,TestTCPTransfer,TestThumbnailGenerator,TestScreenCapture,TestParallelTransfer,TestStress,TestCompatibility,TestCloudStorage,TestSyncIntegration,TestUserBehavior -b -cm:quiet -exit:Continue

echo.
echo ========================================
echo.
echo To run slow integration tests separately:
echo   DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:SlowIntegration -b -cm:quiet -exit:Continue
echo ========================================

:end
endlocal
