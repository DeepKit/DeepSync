@echo off
rem Build DeepSyncFileStateTests.exe (DUnitX runner for uSyncDatabase file_states
rem contract tests only — 缺陷F 流式比对 DB 层). Isolated from DeepSyncTests.dpr
rem which currently cannot link due to DeepBase.AutoFix.ErrorRecorder inline-if
rem compile issue in DeepBase repo (same isolation rationale as build_scan_tests.bat).
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs -ED:\_Progs\02Business\DeepSync\bin\Win64\Debug -N0D:\_Progs\02Business\DeepSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\DeepSync\Tests\DeepSyncFileStateTests.dpr
