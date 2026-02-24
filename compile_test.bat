@echo off
cd /d D:\_Progs\02Business\OmniSync
echo Compiling uSentryClient.pas...
"d:\Program Files (x86)\Embarcadero\Studio\23.0\bin\dcc64.exe" -E"bin\Win64\Debug" -Usrc\core;src\frames;src\forms -NS"System;Xml;Data;Datasnap;Web;Soap" src\core\uSentryClient.pas > compile_sentry.log 2>&1
type compile_sentry.log
echo.
echo === Sentry compile result: %ERRORLEVEL% ===

echo.
echo Compiling uPlatformUtils.pas...
"d:\Program Files (x86)\Embarcadero\Studio\23.0\bin\dcc64.exe" -E"bin\Win64\Debug" -Usrc\core;src\frames;src\forms -NS"System;Xml;Data;Datasnap;Web;Soap" src\core\uPlatformUtils.pas >> compile_sentry.log 2>&1
type compile_sentry.log
echo.
echo === PlatformUtils compile result: %ERRORLEVEL% ===
