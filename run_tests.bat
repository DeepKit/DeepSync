@echo off
setlocal

REM Canonical env (BDS 37.0). The old Studio\23.0 path no longer exists and
REM rsvars.bat swallows the failure, which used to cause false "builds".
call "%~dp0scripts\env\delphi-13.1.bat"
if not exist "%BDS%\bin\dcc64.exe" (
    echo [TEST] FATAL: BDS="%BDS%" has no dcc64.exe - refusing to continue.
    exit /b 1
)

REM Repo-relative so this script works from any checkout path (CI, fresh clone).
set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "TESTS_DIR=%ROOT%\Tests"
set "OUT_DIR=%ROOT%\bin\Win64\Debug"

REM ===== Test temp root: decouple from the caller's %TEMP% (2026-10-26 rework) =====
REM Symptom: the same sources and the same script produced 423 passed / 0 failed in one
REM   session and 178 failed+errored in another. Every failure was "access denied" while
REM   creating a temp directory, across fixtures unrelated to the change (TestAtomicWrite,
REM   TestLogger, TestTaskManager, ...).
REM Root cause: the suite builds temp paths with TPath.GetTempPath in 47 places, and the
REM   DSH sandbox rewrites %TEMP% per session to ...\Temp\dsh-<session>, writable only for
REM   the owning session. Once %TEMP% points at an unauthorized path (different session,
REM   cleaned-up dir, restricted shell), CreateDirectory returns ERROR_ACCESS_DENIED for
REM   every one of them -- an environment dependency, not a code defect.
REM Fix: point TEMP/TMP at the repo-local out\testtemp (already covered by .gitignore) so
REM   the gate result no longer depends on the caller's environment, and fail fast with a
REM   clear reason when it is not writable instead of emitting a hundred confusing errors.
REM   Why out\ and not .tmp\: the sync engine's default/user ignore rules match path
REM   segments, and a *.tmp rule (see TestSyncIntegration.Test_IgnoreRules) makes the engine
REM   skip any tree under a ".tmp" directory -- using .tmp\ as the test root silently broke
REM   that test (14/15 -> 15/15 once moved). out\ is in the repo Layout whitelist, gitignored,
REM   and absent from the 22 built-in exclude patterns.
set "TEST_TEMP=%ROOT%\out\testtemp"
if not exist "%TEST_TEMP%" mkdir "%TEST_TEMP%"
if not exist "%TEST_TEMP%\" (
    echo [TEST] FATAL: cannot create test temp dir: %TEST_TEMP%
    echo [TEST] caller TEMP=%TEMP% ; the suite relies on TPath.GetTempPath in 47 places.
    exit /b 1
)
set "TEMP=%TEST_TEMP%"
set "TMP=%TEST_TEMP%"
> "%TEST_TEMP%\.write-probe" 2>nul echo probe
if errorlevel 1 (
    echo [TEST] FATAL: test temp dir is not writable: %TEST_TEMP%
    echo [TEST] every fixture Setup creates a temp dir there; unwritable means all fail.
    exit /b 1
)
del "%TEST_TEMP%\.write-probe" >nul 2>&1

REM The vendored env script hardcodes an absolute DEEPBASE_ROOT default, which is wrong
REM for a fresh clone living elsewhere. Verify it and fall back to the sibling next to
REM this repo, so "DeepBase missing" is reported instead of silently compiling against
REM a stranger's checkout.
if not exist "%DEEPBASE_ROOT%\Core" set "DEEPBASE_ROOT=%ROOT%\..\DeepBase"

REM Contract check (fail-fast): required dirs + 18 required units + commit baseline.
REM Replaces the old "does Core\ exist" guard, which a stale/partial/wrong-branch
REM DeepBase could satisfy and then surface as bogus dcc64 errors.
python -X utf8 "%~dp0scripts\check-deepbase.py" "%DEEPBASE_ROOT%"
if errorlevel 1 (
    echo [TEST] FATAL: DeepBase contract check failed - refusing to build tests.
    exit /b 1
)

REM Unit paths must mirror DeepSync.dproj's DCC_UnitSearchPath. They used to omit
REM DeepBase\FMX (plus the prebuilt dcu64/dcp64 dirs), so any test unit that touched a
REM DeepBase.FMX.* helper died with F2613 even though the app build found it. VCL is
REM deliberately absent: this is an FMX project (00.quickstart section 3).
set UNIT_PATHS=%ROOT%;%ROOT%\src\core;%ROOT%\src\agents;%ROOT%\src\frames;%ROOT%\src\forms;%DEEPBASE_ROOT%\Core;%DEEPBASE_ROOT%\Features;%DEEPBASE_ROOT%\Persistence;%DEEPBASE_ROOT%\FMX;%DEEPBASE_ROOT%\TestResults\dcu64;%DEEPBASE_ROOT%\TestResults\dcp64

if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

REM AgentIPC tests spawn DeepSync.Agent.exe from OUT_DIR. build_all.bat writes
REM the shippable agent to bin\; copy it here so the gate never runs a stale one.
copy /y "%ROOT%\bin\DeepSync.Agent.exe" "%OUT_DIR%\DeepSync.Agent.exe" >nul
if errorlevel 1 (
    echo [TEST] FATAL: cannot sync DeepSync.Agent.exe into %OUT_DIR%; run build_all.bat Release Win64 first.
    exit /b 1
)

echo Building DeepSyncTests...
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"%OUT_DIR%" -N0"%OUT_DIR%" -DDEBUG "%TESTS_DIR%\DeepSyncTests.dpr"

if %ERRORLEVEL% NEQ 0 (
    echo ========================================
    echo [TEST] FATAL: DeepSyncTests compile failed - refusing to run stale binaries.
    echo ========================================
    exit /b 1
)

echo WO-002 R6 gate: Fast fixtures, then full TestAgentIPC.
echo Both phases must finish with 0 failed / 0 errored and a valid
echo "=== TESTING ENDS:" sentinel in the newly appended crash log.
echo ========================================

call :run_phase Fast "-e:Subprocess,CrossProcess,SlowIntegration -b -cm:quiet -exit:Continue"
if errorlevel 1 goto :end_fail

call :run_phase AgentIPC "-i:Subprocess -b -cm:quiet -exit:Continue"
if errorlevel 1 goto :end_fail

echo.
echo [TEST] Both gate phases passed.
goto :end

:run_phase
set "PHASE=%~1"
set "PHASE_ARGS=%~2"
set "CRASH_LOG=%OUT_DIR%\av_crash_log.txt"
set "CRASH_PREV=%OUT_DIR%\av_crash_log.%PHASE%.prev.txt"
set "CONSOLE_LOG=%OUT_DIR%\_test_console_%PHASE%.log"
set "XML_LOG=%OUT_DIR%\dunitx-%PHASE%.xml"
if exist "%CRASH_LOG%" copy /y "%CRASH_LOG%" "%CRASH_PREV%" >nul
cd /d "%OUT_DIR%"
.\DeepSyncTests.exe %PHASE_ARGS% -xml:"%XML_LOG%" > "%CONSOLE_LOG%" 2>&1
set "TEST_EXIT=%ERRORLEVEL%"
type "%CONSOLE_LOG%"
echo.
echo Integrity check [%PHASE%]...
python -X utf8 "%~dp0scripts\check_test_integrity.py" "%CRASH_LOG%" "%CRASH_PREV%" "%CONSOLE_LOG%"
if errorlevel 1 (
    echo TEST GATE FAILED INTEGRITY [%PHASE%] ^(exit=%TEST_EXIT%^)
    exit /b 1
)
if %TEST_EXIT% NEQ 0 (
    echo TEST GATE FAILED EXIT [%PHASE%]: %TEST_EXIT%
    exit /b 1
)
exit /b 0

:end_fail
endlocal
exit /b 1

:end
endlocal
