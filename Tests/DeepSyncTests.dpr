program DeepSyncTests;

{$IFNDEF TESTDeepInsight}
{$APPTYPE CONSOLE}
{$ENDIF}

{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  System.IOUtils,
  Winapi.Windows,
  System.Classes,
  uLogger,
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
  TestImeGuard in 'TestImeGuard.pas',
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
  TestTaskContracts in 'TestTaskContracts.pas',
  TestSyncSchemaUpgrade in 'TestSyncSchemaUpgrade.pas',
  TestLanguageImportEncoding in 'TestLanguageImportEncoding.pas';

{$IFNDEF TESTDeepInsight}
type
  TCrashLogger = class(TInterfacedObject, ITestLogger)
  private
    FCrashLogPath: string;
    FLastProgressTick: UInt64;
    FCurrentTest: string;
    FHangWatchdog: TThread;
    procedure WriteLine(const ALine: string);
    procedure MarkProgress;
    procedure HangWatchdogLoop;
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
  FLastProgressTick := GetTickCount64;
  FCurrentTest := '(not started)';
end;

procedure TCrashLogger.MarkProgress;
begin
  FLastProgressTick := GetTickCount64;
end;

// DUnitX 没有用例级超时。某条用例一旦死等（TTaskManager.Destroy 里有多个无超时
// WaitFor，实测会挂在 Manager.Free 上），runner 只会永远挂着，外部超时杀掉它时
// 连"卡在哪一条"都不会留下 —— 之前就是这样反复漏出孤儿 syncthing 进程的。
// 这里把所有用例编排之外的时间都变成可观测的失败：超时就落盘现场并立刻终止。
procedure TCrashLogger.HangWatchdogLoop;
const
  HANG_TIMEOUT_MS = 300000; // 实测最慢的正常用例 53s，5 分钟有 6 倍余量
  HANG_POLL_MS = 10000;
var
  IdleMs: UInt64;
  Entries: TArray<TLogEntry>;
  Parts: TStringBuilder;
  I: Integer;
begin
  while True do
  begin
    Sleep(HANG_POLL_MS);
    IdleMs := GetTickCount64 - FLastProgressTick;
    if IdleMs <= HANG_TIMEOUT_MS then
      Continue;

    WriteLine(Format('<<< HANG: %s - no test progress for %d ms',
      [FCurrentTest, IdleMs]));
    try
      Entries := Logger.GetMemoryLog;
      Parts := TStringBuilder.Create;
      try
        if Length(Entries) > 40 then
          I := Length(Entries) - 40
        else
          I := 0;
        while I < Length(Entries) do
        begin
          Parts.Append(Entries[I].Message).Append(' | ');
          Inc(I);
        end;
        WriteLine('<<< HANG LOG TAIL: ' + Parts.ToString);
      finally
        Parts.Free;
      end;
    except
      on E: Exception do
        WriteLine('<<< HANG LOG TAIL unavailable: ' + E.Message);
    end;

    TerminateProcess(GetCurrentProcess, 99);
  end;
end;

procedure TCrashLogger.WriteLine(const ALine: string);
begin
  TFile.AppendAllText(FCrashLogPath,
    FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + ALine + sLineBreak);
end;

procedure TCrashLogger.OnTestingStarts(const threadId: TThreadID; testCount, testActiveCount: Cardinal);
begin
  WriteLine(Format('=== TESTING STARTS: %d tests, %d active ===', [testCount, testActiveCount]));
  MarkProgress;
  if not Assigned(FHangWatchdog) then
  begin
    FHangWatchdog := TThread.CreateAnonymousThread(HangWatchdogLoop);
    FHangWatchdog.FreeOnTerminate := False;
    FHangWatchdog.Start;
  end;
end;

procedure TCrashLogger.OnStartTestFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
  MarkProgress;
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
  FCurrentTest := Test.FullName;
  MarkProgress;
  WriteLine('>>> BEGIN: ' + Test.FullName);
end;

procedure TCrashLogger.OnSetupTest(const threadId: TThreadID; const Test: ITestInfo);
begin
  MarkProgress;
end;

procedure TCrashLogger.OnEndSetupTest(const threadId: TThreadID; const Test: ITestInfo);
begin
end;

procedure TCrashLogger.OnExecuteTest(const threadId: TThreadID; const Test: ITestInfo);
begin
  MarkProgress;
end;

procedure TCrashLogger.OnTestSuccess(const threadId: TThreadID; const Test: ITestResult);
begin
  MarkProgress;
  WriteLine('<<< PASS: ' + Test.Test.FullName);
end;

procedure TCrashLogger.OnTestError(const threadId: TThreadID; const Error: ITestError);
begin
  MarkProgress;
  WriteLine('<<< ERROR: ' + Error.Test.FullName + ' - ' + Error.Message);
end;

procedure TCrashLogger.OnTestFailure(const threadId: TThreadID; const Failure: ITestError);
begin
  MarkProgress;
  WriteLine('<<< FAIL: ' + Failure.Test.FullName + ' - ' + Failure.Message);
end;

procedure TCrashLogger.OnTestIgnored(const threadId: TThreadID; const AIgnored: ITestResult);
begin
  MarkProgress;
  WriteLine('<<< IGNORED: ' + AIgnored.Test.FullName);
end;

procedure TCrashLogger.OnTestMemoryLeak(const threadId: TThreadID; const Test: ITestResult);
begin
  MarkProgress;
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
  MarkProgress;
end;

procedure TCrashLogger.OnTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnEndTearDownFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo);
begin
end;

procedure TCrashLogger.OnEndTestFixture(const threadId: TThreadID; const results: IFixtureResult);
begin
  MarkProgress;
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
