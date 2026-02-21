@echo off
D:\_Progs\02Business\OmniSync\bin\Win64\Debug\OmniSyncTests.exe -cm:Verbose --exitbehavior:Continue --run:TestSyncIntegration.TTestSyncE2E
echo ERRORLEVEL=%ERRORLEVEL%
