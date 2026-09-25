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
REM DeepBase\FMX (plus VCL and the prebuilt dcu64/dcp64 dirs), so any test unit that
REM touched a DeepBase.FMX.* helper died with F2613 even though the app build found it.
set UNIT_PATHS=%ROOT%;%ROOT%\src\core;%ROOT%\src\frames;%ROOT%\src\forms;%DEEPBASE_ROOT%\Core;%DEEPBASE_ROOT%\VCL;%DEEPBASE_ROOT%\Features;%DEEPBASE_ROOT%\Persistence;%DEEPBASE_ROOT%\FMX;%DEEPBASE_ROOT%\TestResults\dcu64;%DEEPBASE_ROOT%\TestResults\dcp64

if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

echo Building DeepSyncTests...
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"%OUT_DIR%" -N0"%OUT_DIR%" -DDEBUG "%TESTS_DIR%\DeepSyncTests.dpr"

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo TEST BUILD FAILED
    goto :end
)

echo.
echo ========================================
echo Core fixtures: everything except the environment-dependent categories.
echo.
echo NOTE: do NOT reintroduce a fixture-name allow-list (-r:) here. The previous
echo one listed 20 names of which 8 no longer exist (TestStress/TestCompatibility/
echo TestCloudStorage were split into sub-fixtures) while silently skipping 41
echo registered fixtures -- including TestScanCli (the spec contract tests) and
echo TestQuickShareManager. New fixtures must be picked up automatically, so gate
echo by category (-e:) instead of by hand-maintained fixture names.
echo ========================================

set "RUN_ARGS=-e:Subprocess,CrossProcess,SlowIntegration -b -cm:quiet -exit:Continue"
REM DUnitX accepts only "--xmlfile:" or "-xml:" (single-dash "-xmlfile:" is rejected).
if not "%~1"=="" set "RUN_ARGS=%RUN_ARGS% -xml:%~f1"

REM DS-006: DUnitX 的退出码和控制台摘要都证明不了"这一轮跑完了"——runner 挂死被外部
REM 杀掉时汇总根本不会出现，退出码也可能不是 0。唯一可靠依据是 av_crash_log.txt 里
REM 的 "=== TESTING ENDS:"。这个日志是追加写的，所以先复制一份当区间边界，
REM 稍后只校验本次新增的尾部（否则上一轮的 ENDS 行会把本轮挂死也判成通过）。
set "CRASH_LOG=%OUT_DIR%\av_crash_log.txt"
set "CRASH_PREV=%OUT_DIR%\av_crash_log.prev.txt"
set "CONSOLE_LOG=%OUT_DIR%\_test_console.log"
if exist "%CRASH_LOG%" copy /y "%CRASH_LOG%" "%CRASH_PREV%" >nul

cd /d "%OUT_DIR%"
.\DeepSyncTests.exe %RUN_ARGS% > "%CONSOLE_LOG%" 2>&1
set "TEST_EXIT=%ERRORLEVEL%"
type "%CONSOLE_LOG%"

echo.
echo ========================================
echo Integrity check (WO-20260924-DeepSync-OPT-001 / DS-006)...
python -X utf8 "%~dp0scripts\check_test_integrity.py" "%CRASH_LOG%" "%CRASH_PREV%" "%CONSOLE_LOG%"
if errorlevel 1 (
    echo.
    echo TEST GATE FAILED - see the integrity check above. ^(exit=%TEST_EXIT%^)
    REM 必须显式 exit /b：上面的 echo 会把 errorlevel 清成 0，
    REM 那样 CI 会拿到一个假的绿灯。
    endlocal
    exit /b 1
)
if %TEST_EXIT% NEQ 0 echo [TEST] WARN: DeepSyncTests.exe exited with %TEST_EXIT% ^(integrity check passed^)

echo.
echo ========================================
echo To run slow integration tests separately:
echo   DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:SlowIntegration -b -cm:quiet -exit:Continue
echo ========================================

:end
endlocal
