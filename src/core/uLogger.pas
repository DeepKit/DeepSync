unit uLogger;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  Winapi.Windows;

type
  TLogLevel = (llDebug, llInfo, llWarning, llError, llFatal);
  
  TLogTarget = (ltNone, ltDebugOutput, ltFile, ltMemory);
  TLogTargets = set of TLogTarget;
  
  TLogEntry = record
    Timestamp: TDateTime;
    ThreadID: Cardinal;
    Level: TLogLevel;
    Category: string;
    Message: string;
  end;
  
  TLogger = class
  private
    class var FInstance: TLogger;
    class var FClassLock: TCriticalSection;
  private
    FLogFile: TextFile;
    FLogFilePath: string;
    FLogFileOpen: Boolean;
    FTargets: TLogTargets;
    FMinLevel: TLogLevel;
    FMemoryBuffer: TList<TLogEntry>;
    FMaxMemoryEntries: Integer;
    FInstanceLock: TCriticalSection;
    // 批量写入优化
    FAsyncQueue: TList<TLogEntry>;
    FAsyncThread: TThread;
    FAsyncEvent: TEvent;
    FAsyncEnabled: Boolean;
    FFlushIntervalMs: Integer;
    FBatchSize: Integer;
    FShutdown: Boolean;
    FLastFlushTime: TDateTime;
    
    procedure WriteToDebugOutput(const AEntry: TLogEntry);
    procedure WriteToFile(const AEntry: TLogEntry);
    procedure WriteToMemory(const AEntry: TLogEntry);
    procedure WriteBatchToFile(const Entries: TArray<TLogEntry>);
    function FormatLogEntry(const AEntry: TLogEntry): string;
    function GetLevelString(ALevel: TLogLevel): string;
    procedure AsyncWriteLoop;
    procedure FlushAsyncQueue;
    
    constructor Create;
  public
    destructor Destroy; override;
    class function Instance: TLogger;
    class procedure ReleaseInstance;
    
    procedure Log(ALevel: TLogLevel; const ACategory, AMessage: string); overload;
    procedure Log(ALevel: TLogLevel; const AMessage: string); overload;
    procedure LogDebug(const ACategory, AMessage: string);
    procedure LogInfo(const ACategory, AMessage: string);
    procedure LogWarning(const ACategory, AMessage: string);
    procedure LogError(const ACategory, AMessage: string);
    procedure LogFatal(const ACategory, AMessage: string);
    
    procedure SetLogFile(const AFilePath: string);
    procedure CloseLogFile;
    function GetMemoryLog: TArray<TLogEntry>;
    procedure ClearMemoryLog;
    
    property Targets: TLogTargets read FTargets write FTargets;
    property MinLevel: TLogLevel read FMinLevel write FMinLevel;
    property MaxMemoryEntries: Integer read FMaxMemoryEntries write FMaxMemoryEntries;
    property AsyncEnabled: Boolean read FAsyncEnabled write FAsyncEnabled;
    property FlushIntervalMs: Integer read FFlushIntervalMs write FFlushIntervalMs;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    procedure Flush;
  end;

function Logger: TLogger;

implementation

uses
  System.IOUtils,
  DeepBase.Manager;

function Logger: TLogger;
begin
  Result := TLogger.Instance;
end;

{ TLogger }

class function TLogger.Instance: TLogger;
var
  NewLock: TCriticalSection;
begin
  // 使用双重检查锁定和原子操作确保线程安全
  if not Assigned(FClassLock) then
  begin
    NewLock := TCriticalSection.Create;
    if TInterlocked.CompareExchange(Pointer(FClassLock), Pointer(NewLock), nil) <> nil then
      NewLock.Free;  // 另一个线程已创建锁，释放我们创建的
  end;
  
  FClassLock.Enter;
  try
    if not Assigned(FInstance) then
      FInstance := TLogger.Create;
    Result := FInstance;
  finally
    FClassLock.Leave;
  end;
end;

class procedure TLogger.ReleaseInstance;
begin
  if Assigned(FClassLock) then
  begin
    FClassLock.Enter;
    try
      if Assigned(FInstance) then
        FreeAndNil(FInstance);
    finally
      FClassLock.Leave;
    end;
  end;
end;

constructor TLogger.Create;
begin
  inherited Create;
  FInstanceLock := TCriticalSection.Create;
  FMemoryBuffer := TList<TLogEntry>.Create;
  FAsyncQueue := TList<TLogEntry>.Create;
  FAsyncEvent := TEvent.Create(nil, False, False, '');
  FTargets := [ltDebugOutput];
  FMinLevel := llInfo;
  FMaxMemoryEntries := 1000;
  FLogFileOpen := False;
  FAsyncEnabled := True;
  FFlushIntervalMs := 1000;
  FBatchSize := 100;
  FShutdown := False;
  FLastFlushTime := Now;
end;

destructor TLogger.Destroy;
begin
  FShutdown := True;
  
  // 停止异步线程
  if Assigned(FAsyncThread) then
  begin
    FAsyncEvent.SetEvent;
    FAsyncThread.WaitFor;
    FreeAndNil(FAsyncThread);
  end;
  
  // 刷新剩余日志
  FlushAsyncQueue;
  
  CloseLogFile;
  FreeAndNil(FAsyncQueue);
  FreeAndNil(FAsyncEvent);
  FreeAndNil(FMemoryBuffer);
  FreeAndNil(FInstanceLock);
  inherited Destroy;
end;

procedure TLogger.Log(ALevel: TLogLevel; const ACategory, AMessage: string);
var
  Entry: TLogEntry;
  NeedFlush: Boolean;
begin
  if ALevel < FMinLevel then Exit;
  
  Entry.Timestamp := Now;
  Entry.ThreadID := GetCurrentThreadId;
  Entry.Level := ALevel;
  Entry.Category := ACategory;
  Entry.Message := AMessage;
  
  FInstanceLock.Enter;
  try
    if ltDebugOutput in FTargets then
      WriteToDebugOutput(Entry);
    
    if ltFile in FTargets then
    begin
      if FAsyncEnabled then
      begin
        // 异步模式：加入队列
        FAsyncQueue.Add(Entry);
        NeedFlush := (FAsyncQueue.Count >= FBatchSize) or (ALevel >= llError);
        
        // 启动异步写入线程（如果未启动）
        if not Assigned(FAsyncThread) then
        begin
          FAsyncThread := TThread.CreateAnonymousThread(AsyncWriteLoop);
          FAsyncThread.FreeOnTerminate := False;
          FAsyncThread.Start;
        end;
        
        // 触发写入
        if NeedFlush then
          FAsyncEvent.SetEvent;
      end
      else
        WriteToFile(Entry);
    end;
    
    if ltMemory in FTargets then
      WriteToMemory(Entry);
  finally
    FInstanceLock.Leave;
  end;
end;

procedure TLogger.Log(ALevel: TLogLevel; const AMessage: string);
begin
  Log(ALevel, '', AMessage);
end;

procedure TLogger.LogDebug(const ACategory, AMessage: string);
begin
  Log(llDebug, ACategory, AMessage);
end;

procedure TLogger.LogInfo(const ACategory, AMessage: string);
begin
  Log(llInfo, ACategory, AMessage);
end;

procedure TLogger.LogWarning(const ACategory, AMessage: string);
begin
  Log(llWarning, ACategory, AMessage);
end;

procedure TLogger.LogError(const ACategory, AMessage: string);
begin
  Log(llError, ACategory, AMessage);
end;

procedure TLogger.LogFatal(const ACategory, AMessage: string);
begin
  Log(llFatal, ACategory, AMessage);
end;

function TLogger.GetLevelString(ALevel: TLogLevel): string;
begin
  case ALevel of
    llDebug:   Result := 'DEBUG';
    llInfo:    Result := 'INFO ';
    llWarning: Result := 'WARN ';
    llError:   Result := 'ERROR';
    llFatal:   Result := 'FATAL';
  else
    Result := 'UNKN ';
  end;
end;

function TLogger.FormatLogEntry(const AEntry: TLogEntry): string;
begin
  Result := Format('[%s] [%s] [T:%d]',
    [FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', AEntry.Timestamp),
     GetLevelString(AEntry.Level),
     AEntry.ThreadID]);
  
  if not AEntry.Category.IsEmpty then
    Result := Result + ' [' + AEntry.Category + ']';
  
  Result := Result + ' ' + AEntry.Message;
end;

procedure TLogger.WriteToDebugOutput(const AEntry: TLogEntry);
begin
  // Route to DeepBase persistent logger (avoid direct OutputDebugString usage)
  try
    case AEntry.Level of
      llDebug:   UBLogger.Debug(AEntry.Message, AEntry.Category);
      llInfo:    UBLogger.Info(AEntry.Message, AEntry.Category);
      llWarning: UBLogger.Warn(AEntry.Message, AEntry.Category);
      llError:   UBLogger.Error(AEntry.Message, AEntry.Category);
      llFatal:   UBLogger.Fatal(AEntry.Message, AEntry.Category);
    end;
  except
    // Never raise from logging
  end;
end;

procedure TLogger.WriteToFile(const AEntry: TLogEntry);
begin
  if not FLogFileOpen then Exit;
  
  try
    WriteLn(FLogFile, FormatLogEntry(AEntry));
    // 不在每次写入后 Flush，由批量写入或定时刷新处理
  except
  end;
end;

procedure TLogger.WriteBatchToFile(const Entries: TArray<TLogEntry>);
var
  Entry: TLogEntry;
begin
  if not FLogFileOpen then Exit;
  if Length(Entries) = 0 then Exit;
  
  try
    for Entry in Entries do
      WriteLn(FLogFile, FormatLogEntry(Entry));
    System.Flush(FLogFile);
  except
  end;
end;

procedure TLogger.AsyncWriteLoop;
var
  Entries: TArray<TLogEntry>;
  WaitResult: TWaitResult;
begin
  while not FShutdown do
  begin
    WaitResult := FAsyncEvent.WaitFor(FFlushIntervalMs);
    
    if FShutdown then Break;
    
    // 获取队列中的日志条目
    FInstanceLock.Enter;
    try
      if FAsyncQueue.Count > 0 then
      begin
        Entries := FAsyncQueue.ToArray;
        FAsyncQueue.Clear;
      end
      else
        SetLength(Entries, 0);
    finally
      FInstanceLock.Leave;
    end;
    
    // 批量写入文件
    if Length(Entries) > 0 then
      WriteBatchToFile(Entries);
  end;
end;

procedure TLogger.FlushAsyncQueue;
var
  Entries: TArray<TLogEntry>;
begin
  FInstanceLock.Enter;
  try
    if FAsyncQueue.Count > 0 then
    begin
      Entries := FAsyncQueue.ToArray;
      FAsyncQueue.Clear;
    end
    else
      SetLength(Entries, 0);
  finally
    FInstanceLock.Leave;
  end;
  
  if Length(Entries) > 0 then
    WriteBatchToFile(Entries);
end;

procedure TLogger.Flush;
begin
  if FAsyncEnabled then
    FlushAsyncQueue
  else if FLogFileOpen then
  begin
    try
      System.Flush(FLogFile);
    except
    end;
  end;
end;

procedure TLogger.WriteToMemory(const AEntry: TLogEntry);
begin
  if FMemoryBuffer.Count >= FMaxMemoryEntries then
    FMemoryBuffer.Delete(0);
  
  FMemoryBuffer.Add(AEntry);
end;

procedure TLogger.SetLogFile(const AFilePath: string);
var
  LogDir: string;
begin
  FInstanceLock.Enter;
  try
    CloseLogFile;
    
    FLogFilePath := AFilePath;
    LogDir := TPath.GetDirectoryName(AFilePath);
    
    if not LogDir.IsEmpty and not TDirectory.Exists(LogDir) then
      TDirectory.CreateDirectory(LogDir);
    
    try
      AssignFile(FLogFile, FLogFilePath);
      if TFile.Exists(FLogFilePath) then
        Append(FLogFile)
      else
        Rewrite(FLogFile);
      
      FLogFileOpen := True;
      WriteLn(FLogFile, '');
      WriteLn(FLogFile, '========== Log Session Started ==========');
      System.Flush(FLogFile);
    except
      on E: Exception do
      begin
        FLogFileOpen := False;
        try
          UBLogger.Error('Logger: Failed to open log file: ' + E.Message, 'DeepSync.Logger');
        except
          // Never raise from logging
        end;
      end;
    end;
  finally
    FInstanceLock.Leave;
  end;
end;

procedure TLogger.CloseLogFile;
begin
  if FLogFileOpen then
  begin
    try
      WriteLn(FLogFile, '========== Log Session Ended ==========');
      CloseFile(FLogFile);
    except
    end;
    FLogFileOpen := False;
  end;
end;

function TLogger.GetMemoryLog: TArray<TLogEntry>;
begin
  FInstanceLock.Enter;
  try
    Result := FMemoryBuffer.ToArray;
  finally
    FInstanceLock.Leave;
  end;
end;

procedure TLogger.ClearMemoryLog;
begin
  FInstanceLock.Enter;
  try
    FMemoryBuffer.Clear;
  finally
    FInstanceLock.Leave;
  end;
end;

initialization

finalization
  try
    TLogger.ReleaseInstance;
    // 释放类级别的锁
    FreeAndNil(TLogger.FClassLock);
  except
    // 忽略关闭日志时的异常，避免影响程序退出/测试结果
  end;

end.
