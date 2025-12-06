program syncLocalTests;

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
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.Async,
  FireDAC.DApt,
  uLogger in '..\uLogger.pas',
  uLoggerTests in 'uLoggerTests.pas',
  uPathSecurity in '..\uPathSecurity.pas',
  uPathSecurityTests in 'uPathSecurityTests.pas',
  uFileHasher in '..\uFileHasher.pas',
  uFileHasherTests in 'uFileHasherTests.pas',
  uFileScanner in '..\uFileScanner.pas',
  uFileScannerTests in 'uFileScannerTests.pas',
  uNetworkRecovery in '..\uNetworkRecovery.pas',
  uNetworkRecoveryTests in 'uNetworkRecoveryTests.pas',
  uFailedFileRetry in '..\uFailedFileRetry.pas',
  uFailedFileRetryTests in 'uFailedFileRetryTests.pas',
  uSyncDatabase in '..\uSyncDatabase.pas',
  uSyncDatabaseTests in 'uSyncDatabaseTests.pas',
  uSyncEngine in '..\uSyncEngine.pas',
  uSyncEngineIntegrationTests in 'uSyncEngineIntegrationTests.pas',
  uDelayedDelete in '..\uDelayedDelete.pas',
  uFileCopyUtils in '..\uFileCopyUtils.pas',
  uFileCopyUtilsTests in 'uFileCopyUtilsTests.pas',
  uAppConfig in '..\uAppConfig.pas',
  uBasicProtection in '..\uBasicProtection.pas',
  uAntiTamperPackage in '..\uAntiTamperPackage.pas',
  uDatabaseConfig in '..\uDatabaseConfig.pas',
  uNativeFileWatcher in '..\uNativeFileWatcher.pas',
  uFileSystemWatcher in '..\uFileSystemWatcher.pas',
  uNetworkPathManager in '..\uNetworkPathManager.pas',
  uConflictResolver in '..\uConflictResolver.pas',
  uRealtimeSyncManager in '..\uRealtimeSyncManager.pas',
  uSyncPresets in '..\uSyncPresets.pas',
  uSyncFilter in '..\uSyncFilter.pas',
  uSyncTaskModel in '..\uSyncTaskModel.pas',
  uSyncTaskRepository in '..\uSyncTaskRepository.pas',
  uSyncTaskExecutor in '..\uSyncTaskExecutor.pas',
  uSyncTaskMonitor in '..\uSyncTaskMonitor.pas',
  uFileSyncComparerSimple in '..\uFileSyncComparerSimple.pas',
  uSyncExecutorSimple in '..\uSyncExecutorSimple.pas',
  uPerformanceMonitor in '..\uPerformanceMonitor.pas',
  uFastFileEnumerator in '..\uFastFileEnumerator.pas',
  uCredentialManager in '..\uCredentialManager.pas',
  uCredentialManagerTests in 'uCredentialManagerTests.pas',
  uExceptionHandler in '..\uExceptionHandler.pas',
  uExceptionHandlerTests in 'uExceptionHandlerTests.pas',
  uWebDAVClient in '..\uWebDAVClient.pas',
  uWebDAVSyncProvider in '..\uWebDAVSyncProvider.pas',
  uWebDAVCredentialForm in '..\uWebDAVCredentialForm.pas',
  uWebDAVResumeTests in 'uWebDAVResumeTests.pas',
  uSecureString in '..\uSecureString.pas',
  uSecureStringTests in 'uSecureStringTests.pas';

{$IFNDEF TESTINSIGHT}
var
  Runner: ITestRunner;
  Results: IRunResults;
  Logger: ITestLogger;
  NUnitLogger : ITestLogger;
{$ENDIF}

begin
{$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
{$ELSE}
  try
    // Check command line options, will take precedence over environment variables
    TDUnitX.CheckCommandLine;
    
    // Create the test runner
    Runner := TDUnitX.CreateRunner;
    
    // Tell the runner to use RTTI to find Fixtures
    Runner.UseRTTI := True;
    
    // When true, Assertions must be made during tests
    Runner.FailsOnNoAsserts := False;

    // Tell the runner how we will log things
    // Log to the console window if desired
    if TDUnitX.Options.ConsoleMode <> TDunitXConsoleMode.Off then
    begin
      Logger := TDUnitXConsoleLogger.Create(TDUnitX.Options.ConsoleMode = TDunitXConsoleMode.Quiet);
      Runner.AddLogger(Logger);
    end;
    
    // Generate an NUnit compatible XML File
    NUnitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
    Runner.AddLogger(NUnitLogger);

    // Run tests
    Results := Runner.Execute;
    
    if not Results.AllPassed then
      System.ExitCode := EXIT_ERRORS;

    {$IFNDEF CI}
    // We don't want this happening when running under CI.
    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
    begin
      System.Write('Done.. press <Enter> key to quit.');
      System.Readln;
    end;
    {$ENDIF}
  except
    on E: Exception do
      System.Writeln(E.ClassName, ': ', E.Message);
  end;
{$ENDIF}
end.
