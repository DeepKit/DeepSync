program OmniSyncTests;

{$IFNDEF TESTINSIGHT}
{$APPTYPE CONSOLE}
{$ENDIF}

{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ELSE}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  {$ENDIF }
  DUnitX.TestFramework,
  // FireDAC console mode - prevents VCL dialog popups in console test runner
  FireDAC.ConsoleUI.Wait,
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
  TestUserBehavior in 'TestUserBehavior.pas';

{$IFNDEF TESTINSIGHT}
var
  runner: ITestRunner;
  results: IRunResults;
  logger: ITestLogger;
  nunitLogger: ITestLogger;
{$ENDIF}

begin
  // Disabled: MessageBox dialog blocks console test runner on exit
  ReportMemoryLeaksOnShutdown := False;

  if TryRunScreenShareBridgeHelperMode then
    Exit;
  if TryRunP2PHelperMode then
    Exit;
  if TryRunRelayAcceptanceMode then
    Exit;
{$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
{$ELSE}
  try
    // Check command line options
    TDUnitX.CheckCommandLine;
    
    // Create the test runner
    runner := TDUnitX.CreateRunner;
    runner.UseRTTI := True;
    runner.FailsOnNoAsserts := False;
    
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
