@echo off
cd /d %~dp0

call "%~dp0..\scripts\env\delphi-13.1.bat"
if not exist "%BDS%\bin\dcc64.exe" (
    echo [COMPILE-TEST] FATAL: BDS="%BDS%" has no dcc64.exe - refusing to continue.
    exit /b 1
)

echo Compiling uSentryClient.pas...
"%BDS%\bin\dcc64.exe" -E"bin\Win64\Debug" -Usrc\core;src\frames;src\forms -NS"System;Xml;Data;Datasnap;Web;Soap" src\core\uSentryClient.pas > compile_sentry.log 2>&1
type compile_sentry.log
echo.
echo === Sentry compile result: %ERRORLEVEL% ===

echo.
echo Compiling uPlatformUtils.pas...
"%BDS%\bin\dcc64.exe" -E"bin\Win64\Debug" -Usrc\core;src\frames;src\forms -NS"System;Xml;Data;Datasnap;Web;Soap" src\core\uPlatformUtils.pas >> compile_sentry.log 2>&1
type compile_sentry.log
echo.
echo === PlatformUtils compile result: %ERRORLEVEL% ===
