@echo off
REM ===== DeepSync Test Build Script (Delphi 13.1 / BDS 37.0) =====
REM Canonical test build. run_tests.bat delegates here.

REM rsvars.bat uses `call` and does not propagate failure, so a stale BDS path
REM silently no-ops and dcc64 then resolves from the system PATH -> false pass.
call "%~dp0..\..\scripts\env\delphi-13.1.bat"
if "%BDS%"=="" (
    echo [TEST-BUILD] FATAL: BDS is empty - env script did not run. Refusing to build to avoid a false pass.
    exit /b 1
)
if not exist "%BDS%\bin\dcc64.exe" (
    echo [TEST-BUILD] FATAL: dcc64.exe not found under BDS="%BDS%".
    echo [TEST-BUILD] Expected the canonical env at ..\..\scripts\env\delphi-13.1.bat ^(BDS 37.0^).
    echo [TEST-BUILD] A stale script pointing at a missing Studio install ^(e.g. 23.0/12.0^) produces a FALSE pass - fix the env, not this script.
    exit /b 1
)
for /f "usebackq tokens=*" %%i in (`where dcc64 2^>nul`) do set DCC64_ON_PATH=%%i
if not defined DCC64_ON_PATH (
    echo [TEST-BUILD] FATAL: dcc64.exe not on PATH after rsvars - the environment is not usable.
    exit /b 1
)
echo [TEST-BUILD] dcc64 resolved: %DCC64_ON_PATH%

cd /d "%~dp0"
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net;DUnitX;DUnitX.Loggers -UD:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepSync\src\agents;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs;D:\_Progs\02Business\DeepBase\include -ED:\_Progs\02Business\DeepSync\bin\Win64\Debug -N0D:\_Progs\02Business\DeepSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\DeepSync\Tests\DeepSyncTests.dpr

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo TEST BUILD FAILED
    exit /b %ERRORLEVEL%
)

echo.
echo TEST BUILD SUCCESSFUL
exit /b 0
