@echo off
REM ===== DeepSync Build Script (Delphi 13.1) =====
REM Usage: build.bat [Debug|Release] [Win32|Win64]
REM Default: Release Win64
REM Location-independent: msbuild is driven against DeepSync.dproj in this script's
REM own directory, so it works from a double-click, an arbitrary CWD, or CI.

cd /d "%~dp0"

call "%~dp0scripts\env\delphi-13.1.bat"
if "%BDS%"=="" (
    echo [BUILD] FATAL: BDS is empty - env script did not run. Refusing to build to avoid a false pass.
    exit /b 1
)

setlocal enabledelayedexpansion

set CONFIG=%~1
set PLATFORM=%~2

if "%CONFIG%"=="" set CONFIG=Release
if "%PLATFORM%"=="" set PLATFORM=Win64

REM rsvars.bat uses `call` without propagating a failure code, so a wrong BDS path
REM fails silently and msbuild then resolves from the system PATH -> false pass.
if not exist "%BDS%\bin\dcc32.exe" (
    echo [BUILD] FATAL: dcc32.exe not found under BDS="%BDS%".
    echo [BUILD] Expected the canonical env at scripts\env\delphi-13.1.bat (BDS 37.0^).
    echo [BUILD] A stale script pointing at a missing Studio install (e.g. 23.0/12.0^) produces a FALSE pass - fix the env, not this script.
    exit /b 1
)

for /f "usebackq tokens=*" %%i in (`where dcc32 2^>nul`) do set DCC32_ON_PATH=%%i
if not defined DCC32_ON_PATH (
    echo [BUILD] FATAL: dcc32.exe not on PATH after rsvars - the environment is not usable.
    exit /b 1
)

echo [BUILD] dcc32 resolved: %DCC32_ON_PATH%

REM DeepBase is a shared sibling repo (30+ consumers), not vendored. msbuild reports a
REM missing/wrong-branch DeepBase as a pile of E2003/F2613 that looks like our own bug,
REM so check the contract before handing over to the IDE build.
if not exist "%DEEPBASE_ROOT%\Core" set "DEEPBASE_ROOT=%~dp0..\DeepBase"
python -X utf8 "%~dp0scripts\check-deepbase.py" "%DEEPBASE_ROOT%"
if errorlevel 1 (
    echo [BUILD] FATAL: DeepBase contract check failed - refusing to build.
    exit /b 1
)

echo Building DeepSync - Configuration: %CONFIG%, Platform: %PLATFORM%

%MSBUILD% DeepSync.dproj /p:Configuration=%CONFIG% /p:Platform=%PLATFORM% /t:Build /v:minimal

if errorlevel 1 (
    echo BUILD FAILED
    exit /b 1
)

echo.
echo BUILD SUCCESSFUL
echo Output: bin\DeepSync.exe

exit /b 0
