program DeepSyncScanMergeTests;

{$APPTYPE CONSOLE}

{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  DUnitX.TestFramework,
  uSyncDatabase in '..\src\core\uSyncDatabase.pas',
  uSyncBaselineReconciler in '..\src\core\uSyncBaselineReconciler.pas',
  uSyncHighPerfEngine in '..\src\core\uSyncHighPerfEngine.pas',
  uSyncEngine in '..\src\core\uSyncEngine.pas',
  uFileScanner in '..\src\core\uFileScanner.pas',
  TestScanOnlyMerge in 'TestScanOnlyMerge.pas';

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
