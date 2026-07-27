@echo off
rem Build DeepSyncScanMergeTests.exe (DUnitX runner for ScanOnly merge-correctness)
rem 缺陷F TDD 回归锚: 锁定 ScanOnly 归并语义契约 (deleted/added/modified/unchanged)
rem 链 uSyncEngine+uSyncDatabase+uFileScanner (同 build_scan.bat unit path 集合).
rem 独立 dpr, 不进 DeepSyncScanTests.dpr 的 12 计数 (避免动 H3 cf_tests_pass 期望).
call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"
dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\DeepSync;D:\_Progs\02Business\DeepSync\src\core;D:\_Progs\02Business\DeepSync\src\frames;D:\_Progs\02Business\DeepSync\src\forms;D:\_Progs\02Business\DeepBase\Core;D:\_Progs\02Business\DeepBase\FMX;D:\_Progs\02Business\DeepBase\Persistence;D:\_Progs\02Business\DeepBase\Features;D:\_Progs\02Business\DeepBase\Governance;D:\_Progs\02Business\DeepBase\CloudServices;D:\_Progs\02Business\DeepBase\AI;D:\_Progs\02Business\DeepBase\Libs;D:\_Progs\02Business\ArtifactOS\dcu\Win64\Debug -ED:\_Progs\02Business\DeepSync\bin\Win64\Debug -N0D:\_Progs\02Business\DeepSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\DeepSync\Tests\DeepSyncScanMergeTests.dpr
if errorlevel 1 (
  echo BUILD FAILED: DeepSyncScanMergeTests.exe
  exit /b 1
)
echo BUILD OK: DeepSyncScanMergeTests.exe
