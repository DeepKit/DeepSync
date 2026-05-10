@echo off
setlocal

REM Setup environment
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"

echo ========================================
echo COMPILING DeepSync.dproj (Release Win64)
echo ========================================
echo.

cd /d "D:\_Progs\02Business\DeepSync"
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

cd /d "D:\_Progs\02Business\DeepSync"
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

endlocal
