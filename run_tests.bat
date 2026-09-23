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

if "%DEEPBASE_ROOT%"=="" set "DEEPBASE_ROOT=%ROOT%\..\DeepBase"
if not exist "%DEEPBASE_ROOT%\Core" (
    echo [TEST] FATAL: DeepBase not found at "%DEEPBASE_ROOT%".
    echo [TEST] DeepBase is a separate private repo (DeepKit/DeepBase^) and is NOT vendored.
    echo [TEST] Set DEEPBASE_ROOT to its checkout path before running tests.
    exit /b 1
)

set UNIT_PATHS=%ROOT%;%ROOT%\src\core;%ROOT%\src\frames;%ROOT%\src\forms;%DEEPBASE_ROOT%\Core;%DEEPBASE_ROOT%\FMX;%DEEPBASE_ROOT%\Features;%DEEPBASE_ROOT%\Persistence;%DEEPBASE_ROOT%\CloudServices;%DEEPBASE_ROOT%\Libs;%DEEPBASE_ROOT%\include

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

cd /d "%OUT_DIR%"
.\DeepSyncTests.exe %RUN_ARGS%

echo.
echo ========================================
echo To run slow integration tests separately:
echo   DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
echo   DeepSyncTests.exe -i:SlowIntegration -b -cm:quiet -exit:Continue
echo ========================================

:end
endlocal
