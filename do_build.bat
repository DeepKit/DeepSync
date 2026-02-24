@echo off
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"
msbuild "D:\_Progs\02Business\OmniSync\OmniSync.dproj" /t:Build /p:Config=Release /p:Platform=Win64 /v:minimal > "D:\_Progs\02Business\OmniSync\build.log" 2>&1
echo EXIT_CODE=%ERRORLEVEL% >> "D:\_Progs\02Business\OmniSync\build.log"
