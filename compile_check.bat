@echo off
setlocal

REM Setup environment
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"

echo ========================================
echo COMPILING OmniSync.dproj (Release Win64)
echo ========================================
echo.

cd /d "D:\_Progs\02Business\OmniSync"
msbuild OmniSync.dproj /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal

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
echo COMPILING OmniSyncTests.dproj (Debug Win64)
echo ========================================
echo.

cd /d "D:\_Progs\02Business\OmniSync\tests"
msbuild OmniSyncTests.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal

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

endlocal
