program LoggerStressDemo;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  uLogger;

// {$R *.res}  // 无单独的资源文件

type
  TWorkerThread = class(TThread)
  private
    FIndex: Integer;
    FIterations: Integer;
    FErrorCount: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(AIndex, AIterations: Integer);
    property ErrorCount: Integer read FErrorCount;
  end;

constructor TWorkerThread.Create(AIndex, AIterations: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FIndex := AIndex;
  FIterations := AIterations;
  FErrorCount := 0;
end;

procedure TWorkerThread.Execute;
var
  I: Integer;
  ThreadName: string;
begin
  ThreadName := Format('Thread-%d', [FIndex]);
  try
    for I := 1 to FIterations do
      Logger.LogInfo(ThreadName, Format('Message %d', [I]));
  except
    on E: Exception do
    begin
      Inc(FErrorCount);
      try
        Logger.LogError(ThreadName, 'Exception in worker: ' + E.ClassName + ' - ' + E.Message);
      except
        // 如果 logger 自身出错，就不要再向 logger 写日志了
      end;
    end;
  end;
end;

procedure RunStressTest;
const
  CThreadCount = 16;
  CIterationsPerThread = 5000;
var
  Threads: array of TWorkerThread;
  I: Integer;
  TotalErrors: Integer;
  LogFile: string;
  Logs: TArray<TLogEntry>;
begin
  Writeln('syncLocal Logger Stress Demo');
  Writeln(Format('Threads: %d, Iterations per thread: %d', [CThreadCount, CIterationsPerThread]));

  // 配置 logger
  Logger.MinLevel := llDebug;
  Logger.MaxMemoryEntries := CThreadCount * CIterationsPerThread * 2; // 足够大的环形缓冲区
  Logger.Targets := [ltMemory];

  // 也可以同时写文件，方便在外部分析日志（如需要可以取消下面注释）
  // LogFile := TPath.Combine(TPath.GetTempPath, 'syncLocal_LoggerStress_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.log');
  // Logger.Targets := [ltMemory, ltFile];
  // Logger.SetLogFile(LogFile);

  SetLength(Threads, CThreadCount);
  try
    // 创建线程
    for I := 0 to CThreadCount - 1 do
      Threads[I] := TWorkerThread.Create(I + 1, CIterationsPerThread);

    // 启动线程
    for I := 0 to CThreadCount - 1 do
      Threads[I].Start;

    // 等待完成
    TotalErrors := 0;
    for I := 0 to CThreadCount - 1 do
    begin
      Threads[I].WaitFor;
      Inc(TotalErrors, Threads[I].ErrorCount);
    end;

    Writeln(Format('All threads finished. Worker-level exceptions: %d', [TotalErrors]));

    // 检查内存日志数量（只作参考，logger 有环形缓冲，不保证精确值）
    Logs := Logger.GetMemoryLog;
    Writeln(Format('Memory log entries captured: %d', [Length(Logs)]));

    if TotalErrors = 0 then
      Writeln('Stress test completed without worker exceptions.')
    else
      Writeln('Stress test detected worker exceptions, please inspect logs or run under debugger.');

  finally
    for I := 0 to High(Threads) do
      Threads[I].Free;
  end;
end;

begin
  try
    RunStressTest;
  except
    on E: Exception do
    begin
      Writeln('FATAL exception in main: ' + E.ClassName + ' - ' + E.Message);
    end;
  end;

  Writeln;
  Writeln('Press ENTER to exit...');
  Readln;
end.
