@echo off
rem Build DeepSync.Scan.exe RELEASE (scan-only CLI, no transfer)
rem Auth: Amy 2026-07-24, BCW-TD20260724-001 se 5.2
rem Delphi 13.1 / Florence (BDS 37.0), daduode by boss. Compile Pascal via dcc64.exe.
rem Note: bcc64.exe is the C/C++ compiler - cannot compile .dpr.
rem Strategy: reuse existing 167 Release dcu (deps), only compile Scan units,
rem           output to isolated Release_v37probe to avoid contaminating existing dcu.
call "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
set OUTDIR=D:\_Progs\02Business\DeepSync\bin\Win64\Release_v37probe
if not exist "%OUTDIR%" mkdir "%OUTDIR%"
if not exist "%OUTDIR%\dcu" mkdir "%OUTDIR%\dcu"
dcc64.exe -Q -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\DeepSync\bin\Win64\Release;D:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs;D:\_Progs\02Business\ArtifactOS\dcu\Win64\Release -E%OUTDIR% -N0%OUTDIR%\dcu D:\_Progs\02Business\DeepSync\Tests\DeepSync.Scan.dpr
echo BUILD_RELEASE_ERRORLEVEL=%ERRORLEVEL%
