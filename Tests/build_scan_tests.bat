@echo off
rem Build DeepSyncScanTests.exe (DUnitX runner for uScanCli logic tests only)
rem Isolated from DeepSyncTests.dpr which currently cannot link due to
rem DeepBase.AutoFix.ErrorRecorder inline-if compile issue in DeepBase repo.
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs -ED:\_Progs\02Business\DeepSync\bin\Win64\Debug -N0D:\_Progs\02Business\DeepSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\DeepSync\Tests\DeepSyncScanTests.dpr
