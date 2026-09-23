unit TestAsyncLogger;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils, System.Classes,
  System.SyncObjs,
  uLogger;

type
  [TestFixture]
  TTestAsyncLogger = class
  private
    FTestDir: string;
    FLogFile: string;
    function GetEntries: TArray<TLogEntry>;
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
    procedure Test_ConsecutiveDuplicates_AreSuppressed;

    [Test]
    procedure Test_LogFormat_ContainsTimestamp;
    
    [Test]
    procedure Test_LogFormat_ContainsLevel;
    
    [Test]
    procedure Test_LogFormat_ContainsCategory;
  end;

implementation

function TTestAsyncLogger.GetEntries: TArray<TLogEntry>;
begin
  Logger.Flush;
  Result := Logger.GetMemoryLog;
end;

procedure TTestAsyncLogger.Setup;
var
  L: TLogger;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'LoggerTest_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FTestDir);
  FLogFile := TPath.Combine(FTestDir, 'test.log');

  L := Logger;
  L.CloseLogFile;
  L.Targets := [ltFile, ltMemory];
  L.MinLevel := llDebug;
  L.AsyncEnabled := False;
  // 本夹具要验证"并发写不丢条目"，而 D3 的连续重复抑制会把完全相同的消息
  // 折叠成 2 条 + 1 条汇总。抑制行为由 Test_ConsecutiveDuplicates_AreSuppressed 覆盖。
  L.SuppressConsecutiveDuplicates := False;
  L.ClearMemoryLog;
  L.SetLogFile(FLogFile);
end;

procedure TTestAsyncLogger.TearDown;
var
  L: TLogger;
  Retry: Integer;
begin
  try
    L := Logger;
    L.Flush;
    L.CloseLogFile;
    L.Targets := [ltDebugOutput];
    L.AsyncEnabled := True;
    L.SuppressConsecutiveDuplicates := True;
    L.ClearMemoryLog;
  except
  end;

  if TDirectory.Exists(FTestDir) then
    for Retry := 1 to 10 do
    begin
      try
        TDirectory.Delete(FTestDir, True);
        Break;
      except
        Sleep(20);
      end;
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
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogInfo('Test', 'Info message');
  Entries := GetEntries;
  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist');
  Assert.AreEqual(1, Integer(Length(Entries)), 'Memory log should contain 1 entry');
  Assert.AreEqual('Info message', Entries[High(Entries)].Message);
  Assert.AreEqual(Ord(llInfo), Ord(Entries[High(Entries)].Level));
end;

procedure TTestAsyncLogger.Test_LogError_WritesToFile;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogError('Test', 'Error message');
  Entries := GetEntries;
  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist');
  Assert.AreEqual('Error message', Entries[High(Entries)].Message);
  Assert.AreEqual(Ord(llError), Ord(Entries[High(Entries)].Level));
end;

procedure TTestAsyncLogger.Test_LogWarning_WritesToFile;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogWarning('Test', 'Warning message');
  Entries := GetEntries;
  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist');
  Assert.AreEqual('Warning message', Entries[High(Entries)].Message);
  Assert.AreEqual(Ord(llWarning), Ord(Entries[High(Entries)].Level));
end;

procedure TTestAsyncLogger.Test_LogDebug_WritesToFile;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogDebug('Test', 'Debug message');
  Entries := GetEntries;
  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist');
  Assert.AreEqual('Debug message', Entries[High(Entries)].Message);
  Assert.AreEqual(Ord(llDebug), Ord(Entries[High(Entries)].Level));
end;

procedure TTestAsyncLogger.Test_MultipleLogEntries;
var
  I: Integer;
  Entries: TArray<TLogEntry>;
begin
  for I := 1 to 10 do
    Logger.LogInfo('Test', 'Entry ' + IntToStr(I));
  Entries := GetEntries;
  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist');
  Assert.AreEqual(10, Integer(Length(Entries)), 'Memory log should contain 10 entries');
  Assert.AreEqual('Entry 1', Entries[0].Message);
  Assert.AreEqual('Entry 10', Entries[High(Entries)].Message);
end;

procedure TTestAsyncLogger.Test_ConcurrentLogging;
var
  Threads: array[0..4] of TThread;
  I: Integer;
  Entries: TArray<TLogEntry>;
begin
  // 启动 5 个并发任务，每个写入 20 条日志
  for I := 0 to 4 do
  begin
    Threads[I] := TThread.CreateAnonymousThread(
      procedure
      var
        K: Integer;
      begin
        for K := 1 to 20 do
          Logger.LogInfo('Thread', 'Concurrent log entry');
      end);
    Threads[I].FreeOnTerminate := False;
    Threads[I].Start;
  end;
  
  // 等待所有线程完成
  for I := 0 to High(Threads) do
  begin
    Threads[I].WaitFor;
    Threads[I].Free;
  end;
  Entries := GetEntries;

  Assert.IsTrue(TFile.Exists(FLogFile), 'Log file should exist after concurrent writes');
  Assert.AreEqual(100, Integer(Length(Entries)), 'Concurrent logging should produce 100 entries');
  Assert.AreEqual('Concurrent log entry', Entries[High(Entries)].Message);
end;

procedure TTestAsyncLogger.Test_ConsecutiveDuplicates_AreSuppressed;
var
  L: TLogger;
  I: Integer;
  Entries: TArray<TLogEntry>;
begin
  // D3：连续重复消息保留前 2 条，其余折叠成 1 条汇总
  L := Logger;
  L.SuppressConsecutiveDuplicates := True;
  try
    L.ClearMemoryLog;
    for I := 1 to 5 do
      L.LogInfo('Dup', 'Same message');
    Entries := GetEntries;

    Assert.AreEqual(3, Integer(Length(Entries)),
      'Five identical consecutive messages should collapse to 2 entries plus a summary');
    Assert.AreEqual('Same message', Entries[0].Message);
    Assert.AreEqual('Same message', Entries[1].Message);
    Assert.IsTrue(Entries[2].Message.Contains('Suppressed'),
      'Third entry should be the duplicate-suppression summary');
  finally
    L.SuppressConsecutiveDuplicates := False;
    L.ClearMemoryLog;
  end;
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsTimestamp;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogInfo('Test', 'Timestamp test');
  Entries := GetEntries;
  Assert.IsTrue(Entries[High(Entries)].Timestamp > 0, 'Log entry should include timestamp');
  Assert.AreEqual('Timestamp test', Entries[High(Entries)].Message);
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsLevel;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogError('Test', 'Level test');
  Entries := GetEntries;
  Assert.AreEqual(Ord(llError), Ord(Entries[High(Entries)].Level));
end;

procedure TTestAsyncLogger.Test_LogFormat_ContainsCategory;
var
  Entries: TArray<TLogEntry>;
begin
  Logger.LogInfo('MyCategory', 'Category test');
  Entries := GetEntries;
  Assert.AreEqual('MyCategory', Entries[High(Entries)].Category);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestAsyncLogger);

end.
