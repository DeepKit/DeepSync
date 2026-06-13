@echo off
REM ===== DeepSync Build Script (Delphi 13.1) =====
REM Usage: build.bat [Debug|Release] [Win32|Win64]
REM Default: Release Win64

call "%~dp0..\scripts\env\delphi-13.1.bat"

setlocal enabledelayedexpansion

set CONFIG=%~1
set PLATFORM=%~2

if "%CONFIG%"=="" set CONFIG=Release
if "%PLATFORM%"=="" set PLATFORM=Win64

echo Building DeepSync - Configuration: %CONFIG%, Platform: %PLATFORM%

%MSBUILD% DeepSync.dproj /p:Configuration=%CONFIG% /p:Platform=%PLATFORM% /t:Build /v:minimal

if errorlevel 1 (
    echo BUILD FAILED
    exit /b 1
)

echo.
echo BUILD SUCCESSFUL
echo Output: bin\%PLATFORM%\%CONFIG%\DeepSync.exe

exit /b 0
