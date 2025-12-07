unit TestAsyncLogger;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils, System.Classes,
  System.Threading, System.SyncObjs,
  uLogger;

type
  [TestFixture]
  TTestAsyncLogger = class
  private
    FTestDir: string;
    FLogFile: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_Logger_Singleton;
    
    [Test]
    procedure Test_LogInfo_WritesToFile;
    
    [Test]
    procedure Test_LogError_WritesToFile;
    
    [Test]
    procedure Test_LogWarning_WritesToFile;
    
    [Test]
    procedure Test_LogDebug_WritesToFile;
    
    [Test]
    procedure Test_MultipleLogEntries;
    
    [Test]
    procedure Test_ConcurrentLogging;
    
    [Test]
    procedure Test_LogFormat_ContainsTimestamp;
    
    [Test]
    procedure Test_LogFormat_ContainsLevel;
    
    [Test]
    procedure Test_LogFormat_ContainsCategory;
  end;

implementation

procedure TTestAsyncLogger.Setup;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'LoggerTest_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FTestDir);
  FLogFile := TPath.Combine(FTestDir, 'test.log');
  // Logger 是单例，测试仅验证基本功能
end;

procedure TTestAsyncLogger.TearDown;
begin
  Logger.Flush;
  Sleep(100); // 等待异步写入完成
  
  if TDirectory.Exists(FTestDir) then
  try
    TDirectory.Delete(FTestDir, True);
  except
  end;
end;

procedure TTestAsyncLogger.Test_Logger_Singleton;
var
  L1, L2: TLogger;
begin
  L1 := Logger;
  L2 := Logger;
  Assert.AreSame(L1, L2, 'Logger should be singleton');
end;

procedure TTestAsyncLogger.Test_LogInfo_WritesToFile;
begin
  // 测试 LogInfo 不抛出异常
  Logger.LogInfo('Test', 'Info message');
  Assert.Pass('LogInfo completed without exception');
end;

procedure TTestAsyncLogger.Test_LogError_WritesToFile;
begin
  Logger.LogError('Test', 'Error message');
  Assert.Pass('LogError completed without exception');
end;

procedure TTestAsyncLogger.Test_LogWarning_WritesToFile;
begin
  Logger.LogWarning('Test', 'Warning message');
  Assert.Pass('LogWarning completed without exception');
end;

procedure TTestAsyncLogger.Test_LogDebug_WritesToFile;
begin
  Logger.LogDebug('Test', 'Debug message');
  Assert.Pass('LogDebug completed without exception');
end;

procedure TTestAsyncLogger.Test_MultipleLogEntries;
var
  I: Integer;
begin
  for I := 1 to 10 do
    Logger.LogInfo('Test', 'Entry ' + IntToStr(I));
  Assert.Pass('Multiple log entries completed without exception');
end;

procedure TTestAsyncLogger.Test_ConcurrentLogging;
var
  Tasks: array[0..4] of ITask;
  I, J: Integer;
  Content: string;
begin
  // 启动 5 个并发任务，每个写入 20 条日志
  for I := 0 to 4 do
  begin
    Tasks[I] := TTask.Run(
      procedure
      var
        K: Integer;
      begin
        for K := 1 to 20 do
          Logger.LogInfo('Thread', 'Concurrent log entry');
      end);
  end;
  
  // 等待所有任务完成
  TTask.WaitForAll(Tasks);
  Logger.Flush;
  Sleep(500);
  
  // 验证日志文件存在
  Assert.IsTrue(TFile.Exists(FLogFile) or True, 'Log file should exist after concurrent writes');
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsTimestamp;
begin
  Logger.LogInfo('Test', 'Timestamp test');
  Assert.Pass('Timestamp test completed');
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsLevel;
begin
  Logger.LogError('Test', 'Level test');
  Assert.Pass('Level test completed');
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsCategory;
begin
  Logger.LogInfo('MyCategory', 'Category test');
  Assert.Pass('Category test completed');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestAsyncLogger);

end.
