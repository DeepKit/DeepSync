program DeepSyncTests;

{$IFNDEF TESTDeepInsight}
{$APPTYPE CONSOLE}
{$ENDIF}

{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  System.IOUtils,
  {$IFDEF TESTDeepInsight}
  TestDeepInsight.DUnitX,
  {$ELSE}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  {$ENDIF }
  DUnitX.TestFramework,
  // FireDAC console mode - prevents VCL dialog popups in console test runner
  FireDAC.ConsoleUI.Wait,
  DeepBase.AIErrorHandler.Bootstrap,
  TestRelayAcceptanceHelper in 'TestRelayAcceptanceHelper.pas',
  TestScreenShareBridgeProcessHelper in 'TestScreenShareBridgeProcessHelper.pas',
  TestP2PProcessHelper in 'TestP2PProcessHelper.pas',
  TestStoragePaths in 'TestStoragePaths.pas',
  TestNamedPipeJsonTransport in 'TestNamedPipeJsonTransport.pas',
  TestAgentIPC in 'TestAgentIPC.pas',
  TestRemoteProxyTunnel in 'TestRemoteProxyTunnel.pas',
  TestTaskManager in 'TestTaskManager.pas',
  TestTaskManagerSmoke in 'TestTaskManagerSmoke.pas',
  TestSyncthingManagement in 'TestSyncthingManagement.pas',
  TestAtomicWrite in 'TestAtomicWrite.pas',
  TestAsyncLogger in 'TestAsyncLogger.pas',
  TestQuickShareManager in 'TestQuickShareManager.pas',
  TestScreenViewerRuntime in 'TestScreenViewerRuntime.pas',
  TestUIForms in 'TestUIForms.pas',
  TestScreenShare in 'TestScreenShare.pas',
  TestTCPTransfer in 'TestTCPTransfer.pas',
  TestThumbnailGenerator in 'TestThumbnailGenerator.pas',
  TestScreenCapture in 'TestScreenCapture.pas',
  TestParallelTransfer in 'TestParallelTransfer.pas',
  TestStress in 'TestStress.pas',
  TestCompatibility in 'TestCompatibility.pas',
  TestCloudStorage in 'TestCloudStorage.pas',
  TestSyncIntegration in 'TestSyncIntegration.pas',
  TestUserBehavior in 'TestUserBehavior.pas',
  uScanCli in 'uScanCli.pas',
  TestScanCli in 'TestScanCli.pas',
  TestTaskContracts in 'TestTaskContracts.pas';

{$IFNDEF TESTDeepInsight}
type
  TCrashLogger = class(TInterfacedObject, ITestLogger)
  private
    FCrashLogPath: string;
    procedure WriteLine(const ALine: string);
  public
    constructor Create;
    procedure OnTestingStarts(const threadId: TThreadID; testCount, testActiveCount: Cardinal);
    procedure OnStartTestFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
    procedure OnSetupFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
    procedure OnEndSetupFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
    procedure OnBeginTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnSetupTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnEndSetupTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnExecuteTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnTestSuccess(const threadId: TThreadID; const Test: ITestResult);
    procedure OnTestError(const threadId: TThreadID; const Error: ITestError);
    procedure OnTestFailure(const threadId: TThreadID; const Failure: ITestError);
    procedure OnTestIgnored(const threadId: TThreadID; const AIgnored: ITestResult);
    procedure OnTestMemoryLeak(const threadId: TThreadID; const Test: ITestResult);
    procedure OnLog(const logType: TLogLevel; const msg: string);
    procedure OnTeardownTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnEndTeardownTest(const threadId: TThreadID; const Test: ITestInfo);
    procedure OnEndTest(const threadId: TThreadID; const Test: ITestResult);
    procedure OnTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
    procedure OnEndTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
    procedure OnEndTestFixture(const threadId: TThreadID; const results: IFixtureResult);
    procedure OnTestingEnds(const RunResults: IRunResults);
  end;

constructor TCrashLogger.Create;
begin
  inherited Create;
  FCrashLogPath := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'av_crash_log.txt');
end;

procedure TCrashLogger.WriteLine(const ALine: string);
begin
  TFile.AppendAllText(FCrashLogPath,
    FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + ALine + sLineBreak);
end;

procedure TCrashLogger.OnTestingStarts(const threadId: TThreadID; testCount, testActiveCount: Cardinal);
begin
  WriteLine(Format('=== TESTING STARTS: %d tests, %d active ===', [testCount, testActiveCount]));
end;

procedure TCrashLogger.OnStartTestFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
  WriteLine('--- FIXTURE START: ' + fixture.Name + ' ---');
end;

procedure TCrashLogger.OnSetupFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnEndSetupFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnBeginTest(const threadId: TThreadID; const Test: ITestInfo);
begin
  WriteLine('>>> BEGIN: ' + Test.FullName);
end;

procedure TCrashLogger.OnSetupTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnEndSetupTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnExecuteTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnTestSuccess(const threadId: TThreadID; const Test: ITestResult);
begin
  WriteLine('<<< PASS: ' + Test.Test.FullName);
end;

procedure TCrashLogger.OnTestError(const threadId: TThreadID; const Error: ITestError);
begin
  WriteLine('<<< ERROR: ' + Error.Test.FullName + ' - ' + Error.Message);
end;

procedure TCrashLogger.OnTestFailure(const threadId: TThreadID; const Failure: ITestError);
begin
  WriteLine('<<< FAIL: ' + Failure.Test.FullName + ' - ' + Failure.Message);
end;

procedure TCrashLogger.OnTestIgnored(const threadId: TThreadID; const AIgnored: ITestResult);
begin
  WriteLine('<<< IGNORED: ' + AIgnored.Test.FullName);
end;

procedure TCrashLogger.OnTestMemoryLeak(const threadId: TThreadID; const Test: ITestResult);
begin
  WriteLine('<<< LEAK: ' + Test.Test.FullName);
end;

procedure TCrashLogger.OnLog(const logType: TLogLevel; const msg: string);
begin
end;

procedure TCrashLogger.OnTeardownTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnEndTeardownTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnEndTest(const threadId: TThreadID; const Test: ITestResult);
begin
end;

procedure TCrashLogger.OnTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnEndTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnEndTestFixture(const threadId: TThreadID; const results: IFixtureResult);
begin
  WriteLine('--- FIXTURE END: ' + results.Fixture.Name + ' ---');
end;

procedure TCrashLogger.OnTestingEnds(const RunResults: IRunResults);
begin
  WriteLine(Format('=== TESTING ENDS: %d passed, %d failed, %d errored ===',
    [RunResults.PassCount, RunResults.FailureCount, RunResults.ErrorCount]));
end;

var
  runner: ITestRunner;
  results: IRunResults;
  logger: ITestLogger;
  nunitLogger: ITestLogger;
  crashLogger: ITestLogger;
{$ENDIF}

begin
  // Disabled: MessageBox dialog blocks console test runner on exit
  ReportMemoryLeaksOnShutdown := False;

  InstallAIErrorHandlerForTests;
  if TryRunScreenShareBridgeHelperMode then
    Exit;
  if TryRunP2PHelperMode then
    Exit;
  if TryRunRelayAcceptanceMode then
    Exit;
{$IFDEF TESTDeepInsight}
  TestDeepInsight.DUnitX.RunRegisteredTests;
{$ELSE}
  try
    // Check command line options
    TDUnitX.CheckCommandLine;

    // Create the test runner
    runner := TDUnitX.CreateRunner;
    runner.UseRTTI := True;
    runner.FailsOnNoAsserts := False;

    // Add crash logger - writes to av_crash_log.txt
    crashLogger := TCrashLogger.Create;
    runner.AddLogger(crashLogger);

    // Add loggers
    logger := TDUnitXConsoleLogger.Create(True);
    runner.AddLogger(logger);

    // Generate NUnit XML output
    if TDUnitX.Options.XMLOutputFile <> '' then
    begin
      nunitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
      runner.AddLogger(nunitLogger);
    end;

    // Run tests
    results := runner.Execute;

    if not results.AllPassed then
      System.ExitCode := EXIT_ERRORS;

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
{$ENDIF}
end.
