@echo off
setlocal

REM Canonical env (BDS 37.0). The old Studio\23.0 path is gone on this machine
REM and rsvars.bat does not propagate failure, which silently produced false passes.
call "%~dp0..\scripts\env\delphi-13.1.bat"
if not exist "%BDS%\bin\dcc32.exe" (
    echo [COMPILE] FATAL: BDS="%BDS%" has no dcc32.exe - refusing to continue.
    exit /b 1
)

echo ========================================
echo COMPILING DeepSync.dproj (Release Win64)
echo ========================================
echo.

cd /d "%~dp0"
msbuild DeepSync.dproj /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal

if %ERRORLEVEL% EQU 0 (
    echo.
    echo ========================================
    echo BUILD SUCCESSFUL
    echo ========================================
) else (
    echo.
    echo ========================================
    echo BUILD FAILED with error code %ERRORLEVEL%
    echo ========================================
)

echo.
echo ========================================
echo COMPILING DeepSyncTests.dpr (Debug Win64)
echo ========================================
echo.

cd /d "%~dp0"
call tests\build_tests.bat

if %ERRORLEVEL% EQU 0 (
    echo.
    echo ========================================
    echo TEST BUILD SUCCESSFUL
    echo ========================================
) else (
    echo.
    echo ========================================
    echo TEST BUILD FAILED with error code %ERRORLEVEL%
    echo ========================================
)

exit /b 0
