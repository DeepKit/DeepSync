@echo off
REM OmniSync Build Script
REM Usage: build.bat [Debug|Release] [Win32|Win64]
REM Default: Release Win64

setlocal enabledelayedexpansion

set CONFIG=%~1
set PLATFORM=%~2

if "%CONFIG%"=="" set CONFIG=Release
if "%PLATFORM%"=="" set PLATFORM=Win64

echo Building OmniSync - Configuration: %CONFIG%, Platform: %PLATFORM%

REM Check if RAD Studio is installed
if "%BDS%"=="" (
    echo ERROR: RAD Studio environment not found.
    echo Please run this script from RAD Studio command prompt or set BDS environment variable.
    exit /b 1
)

REM Set MSBuild path
set MSBUILD="%BDS%\bin\rsmsbuild.exe"
if not exist %MSBUILD% set MSBUILD=msbuild

REM Build the project
echo Compiling OmniSync.dproj...
%MSBUILD% OmniSync.dproj /p:Configuration=%CONFIG% /p:Platform=%PLATFORM% /t:Build /v:minimal

if errorlevel 1 (
    echo BUILD FAILED
    exit /b 1
)

echo.
echo BUILD SUCCESSFUL
echo Output: bin\%PLATFORM%\%CONFIG%\OmniSync.exe

exit /b 0
