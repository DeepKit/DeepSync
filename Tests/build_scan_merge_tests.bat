@echo off
rem Build DeepSyncScanMergeTests.exe (Delphi 13.1 / BDS 37.0)
rem Canonical env matches Tests\build_tests.bat to avoid stale Studio\23.0 false pass.
call "%~dp0..\..\scripts\env\delphi-13.1.bat"
if "%BDS%"=="" (
  echo [SCAN-MERGE-BUILD] FATAL: BDS is empty - env script did not run.
  exit /b 1
)
if not exist "%BDS%\bin\dcc64.exe" (
  echo [SCAN-MERGE-BUILD] FATAL: dcc64.exe not found under BDS="%BDS%".
  exit /b 1
)
for /f "usebackq tokens=*" %%i in (`where dcc64 2^>nul`) do set DCC64_ON_PATH=%%i
if not defined DCC64_ON_PATH (
  echo [SCAN-MERGE-BUILD] FATAL: dcc64.exe not on PATH after rsvars.
  exit /b 1
)
echo [SCAN-MERGE-BUILD] dcc64 resolved: %DCC64_ON_PATH%

dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net;DUnitX;DUnitX.Loggers -UD:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepSync\src\agents;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs;D:\_Progs\02Business\DeepBase\include -ED:\_Progs\02Business\DeepSync\bin\Win64\Debug -N0D:\_Progs\02Business\DeepSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\DeepSync\Tests\DeepSyncScanMergeTests.dpr
if errorlevel 1 (
  echo BUILD FAILED: DeepSyncScanMergeTests.exe
  exit /b 1
)
echo BUILD OK: DeepSyncScanMergeTests.exe
exit /b 0
