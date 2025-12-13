@echo off
setlocal

REM Setup environment
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"

REM Build Tests
cd /d "D:\_Progs\02Business\OmniSync\Tests"

set UNIT_PATHS=D:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX

echo Building OmniSyncTests...
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"..\bin\Win64\Debug" -N0"..\bin\Win64\Debug" -DDEBUG OmniSyncTests.dpr

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo TEST BUILD FAILED
    goto :end
)

echo.
echo Running Tests...
echo ========================================
cd /d "D:\_Progs\02Business\OmniSync\bin\Win64\Debug"
OmniSyncTests.exe --exit:Continue

:end
endlocal
