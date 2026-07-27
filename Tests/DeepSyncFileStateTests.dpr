program DeepSyncFileStateTests;

{
  DeepSync 缺陷F 流式比对 — DB 层契约 DUnitX runner。
  仅链 uSyncDatabase + TestSyncDatabaseFileStates, 与主测试项目 DeepSyncTests.dpr
  隔离 (后者依赖 DeepBase.AutoFix/ErrorRecorder, 该单元当前在 DeepBase 仓库有
  内联 if-expression 编译问题, 见 DeepSyncScanTests.dpr 既定隔离先例)。
  uSyncDatabase 的 uses 链 (build_scan 证实) 不触碰 AutoFix.ErrorRecorder。
  构建: tests\build_filestate_tests.bat
}

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  DUnitX.TestFramework,
  uSyncDatabase in '..\src\core\uSyncDatabase.pas',
  TestSyncDatabaseFileStates in 'TestSyncDatabaseFileStates.pas';

var
  runner: ITestRunner;
  results: IRunResults;
  logger: ITestLogger;
  nunitLogger: ITestLogger;
begin
  try
    TDUnitX.CheckCommandLine;
    runner := TDUnitX.CreateRunner;
    logger := TDUnitXConsoleLogger.Create(True);
    runner.AddLogger(logger);

    if TDUnitX.Options.XMLOutputFile <> '' then
    begin
      nunitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
      runner.AddLogger(nunitLogger);
    end;

    results := runner.Execute;
    if not results.AllPassed then
      System.ExitCode := 1;

    {$IFNDEF CI}
    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
    begin
      System.Write('Press Enter to exit...');
      System.Readln;
    end;
    {$ENDIF}
  except
    on E: Exception do
      System.Writeln(E.ClassName, ': ', E.Message);
  end;
end.
