@echo off
setlocal

REM Setup environment
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"

REM Build Tests
cd /d "D:\_Progs\02Business\OmniSync\Tests"

set UNIT_PATHS=D:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX

echo Building OmniSyncTests...
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"..\bin\Win64\Debug" -N0"..\bin\Win64\Debug" -DDEBUG OmniSyncTests.dpr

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
cd /d "D:\_Progs\02Business\OmniSync\bin\Win64\Debug"
OmniSyncTests.exe -r:TestStoragePaths,TestNamedPipeJsonTransport,TestRemoteProxyTunnel,TestTaskManager,TestTaskManagerSmoke,TestSyncthingManagement,TestAtomicWrite,TestAsyncLogger,TestQuickShareManager,TestScreenViewerRuntime,TestUIForms,TestTCPTransfer,TestThumbnailGenerator,TestScreenCapture,TestParallelTransfer,TestStress,TestCompatibility,TestCloudStorage,TestSyncIntegration,TestUserBehavior -b -cm:quiet -exit:Continue

echo.
echo ========================================
echo.
echo To run slow integration tests separately:
echo   OmniSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
echo   OmniSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
echo   OmniSyncTests.exe -i:SlowIntegration -b -cm:quiet -exit:Continue
echo ========================================

:end
endlocal
