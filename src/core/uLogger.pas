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
    // 文件写入专用锁：异步批写线程与任意线程的 Flush/Rotate 会同时操作同一个
    // TextFile，不串行化会出现行交错、写已关闭句柄。用 TMonitor（可重入）是因为
    // WriteToFile/WriteBatchToFile 内部还会触发 CheckRotateLogFile → RotateLogFiles。
    FFileWriteLock: TObject;
    // 批量写入优化
    FAsyncQueue: TList<TLogEntry>;
    FAsyncThread: TThread;
    FAsyncEvent: TEvent;
    FAsyncEnabled: Boolean;
    FFlushIntervalMs: Integer;
    FBatchSize: Integer;
    FShutdown: Boolean;
    FLastFlushTime: TDateTime;
    // 日志轮转与重复抑制 (Defect D3)
    FMaxLogFileSize: Int64;
    FMaxLogFiles: Integer;
    FCurrentFileSize: Int64;
    FSuppressConsecutiveDuplicates: Boolean;
    FLastMessage: string;
    FLastCategory: string;
    FLastLevel: TLogLevel;
    FDuplicateCount: Integer;
    
    procedure WriteToDebugOutput(const AEntry: TLogEntry);
    procedure WriteToFile(const AEntry: TLogEntry);
    procedure WriteToMemory(const AEntry: TLogEntry);
    procedure WriteBatchToFile(const Entries: TArray<TLogEntry>);
    procedure WriteEntryToTargets(const Entry: TLogEntry);
    function FormatLogEntry(const AEntry: TLogEntry): string;
    function GetLevelString(ALevel: TLogLevel): string;
    procedure AsyncWriteLoop;
    procedure FlushAsyncQueue;
    procedure CheckRotateLogFile(AddedBytes: Int64);
    function GetRotatedFileName(Index: Integer): string;
    procedure FlushDuplicates;
    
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
    procedure RotateLogFiles;
    function GetMemoryLog: TArray<TLogEntry>;
    procedure ClearMemoryLog;
    
    property Targets: TLogTargets read FTargets write FTargets;
    property MinLevel: TLogLevel read FMinLevel write FMinLevel;
    property MaxMemoryEntries: Integer read FMaxMemoryEntries write FMaxMemoryEntries;
    property AsyncEnabled: Boolean read FAsyncEnabled write FAsyncEnabled;
    property FlushIntervalMs: Integer read FFlushIntervalMs write FFlushIntervalMs;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    property MaxLogFileSize: Int64 read FMaxLogFileSize write FMaxLogFileSize;
    property MaxLogFiles: Integer read FMaxLogFiles write FMaxLogFiles;
    property SuppressConsecutiveDuplicates: Boolean read FSuppressConsecutiveDuplicates write FSuppressConsecutiveDuplicates;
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
  FFileWriteLock := TObject.Create;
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
  FMaxLogFileSize := 100 * 1024 * 1024; // 100 MB default
  FMaxLogFiles := 5;
  FCurrentFileSize := 0;
  FSuppressConsecutiveDuplicates := True;
  FLastMessage := '';
  FLastCategory := '';
  FLastLevel := llInfo;
  FDuplicateCount := 0;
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
  FreeAndNil(FFileWriteLock);
  inherited Destroy;
end;

procedure TLogger.WriteEntryToTargets(const Entry: TLogEntry);
var
  NeedFlush: Boolean;
begin
  if ltDebugOutput in FTargets then
    WriteToDebugOutput(Entry);

  if ltFile in FTargets then
  begin
    if FAsyncEnabled then
    begin
      FAsyncQueue.Add(Entry);
      NeedFlush := (FAsyncQueue.Count >= FBatchSize) or (Entry.Level >= llError);
      if not Assigned(FAsyncThread) then
      begin
        FAsyncThread := TThread.CreateAnonymousThread(AsyncWriteLoop);
        FAsyncThread.FreeOnTerminate := False;
        FAsyncThread.Start;
      end;
      if NeedFlush then
        FAsyncEvent.SetEvent;
    end
    else
      WriteToFile(Entry);
  end;

  if ltMemory in FTargets then
    WriteToMemory(Entry);
end;

procedure TLogger.FlushDuplicates;
var
  SummaryEntry: TLogEntry;
begin
  if FDuplicateCount >= 3 then
  begin
    SummaryEntry.Timestamp := Now;
    SummaryEntry.ThreadID := GetCurrentThreadId;
    SummaryEntry.Level := FLastLevel;
    SummaryEntry.Category := FLastCategory;
    SummaryEntry.Message := Format('[Suppressed %d repeated messages: %s]',
      [FDuplicateCount - 2, FLastMessage]);
    WriteEntryToTargets(SummaryEntry);
  end;
  FDuplicateCount := 0;
  FLastMessage := '';
  FLastCategory := '';
end;

procedure TLogger.Log(ALevel: TLogLevel; const ACategory, AMessage: string);
var
  Entry: TLogEntry;
  IsDup: Boolean;
begin
  if ALevel < FMinLevel then Exit;
  
  Entry.Timestamp := Now;
  Entry.ThreadID := GetCurrentThreadId;
  Entry.Level := ALevel;
  Entry.Category := ACategory;
  Entry.Message := AMessage;
  
  FInstanceLock.Enter;
  try
    if FSuppressConsecutiveDuplicates then
    begin
      IsDup := (ALevel = FLastLevel) and (ACategory = FLastCategory) and (AMessage = FLastMessage);
      if IsDup then
      begin
        Inc(FDuplicateCount);
        if FDuplicateCount < 3 then
          WriteEntryToTargets(Entry);
        Exit;
      end
      else
      begin
        FlushDuplicates;
        FLastLevel := ALevel;
        FLastCategory := ACategory;
        FLastMessage := AMessage;
        FDuplicateCount := 1;
        WriteEntryToTargets(Entry);
      end;
    end
    else
      WriteEntryToTargets(Entry);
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

procedure TLogger.CheckRotateLogFile(AddedBytes: Int64);
begin
  if (FMaxLogFileSize > 0) and (FCurrentFileSize + AddedBytes >= FMaxLogFileSize) then
    RotateLogFiles;
end;

function TLogger.GetRotatedFileName(Index: Integer): string;
var
  Dir, Name, Ext: string;
begin
  Dir := TPath.GetDirectoryName(FLogFilePath);
  Ext := TPath.GetExtension(FLogFilePath);
  Name := TPath.GetFileNameWithoutExtension(FLogFilePath);
  Result := TPath.Combine(Dir, Format('%s.%d%s', [Name, Index, Ext]));
end;

procedure TLogger.RotateLogFiles;
var
  I: Integer;
  OldFile, NewFile: string;
begin
  if not FLogFileOpen then Exit;

  TMonitor.Enter(FFileWriteLock);
  try
    try
      WriteLn(FLogFile, '========== Log Rotated (Size Limit Exceeded) ==========');
      CloseFile(FLogFile);
    except
    end;
    FLogFileOpen := False;

    for I := FMaxLogFiles - 1 downto 1 do
    begin
      OldFile := GetRotatedFileName(I);
      if TFile.Exists(OldFile) then
      begin
        NewFile := GetRotatedFileName(I + 1);
        if TFile.Exists(NewFile) then
          TFile.Delete(NewFile);
        if I + 1 <= FMaxLogFiles then
          TFile.Move(OldFile, NewFile)
        else
          TFile.Delete(OldFile);
      end;
    end;

    NewFile := GetRotatedFileName(1);
    if TFile.Exists(NewFile) then
      TFile.Delete(NewFile);
    if TFile.Exists(FLogFilePath) then
      TFile.Move(FLogFilePath, NewFile);

    try
      AssignFile(FLogFile, FLogFilePath);
      Rewrite(FLogFile);
      FLogFileOpen := True;
      FCurrentFileSize := 0;
      WriteLn(FLogFile, '');
      WriteLn(FLogFile, '========== Log Session Continued After Rotation ==========');
      System.Flush(FLogFile);
    except
      on E: Exception do
      begin
        FLogFileOpen := False;
        try
          UBLogger.Error('Logger: Failed to reopen log after rotation: ' + E.Message, 'DeepSync.Logger');
        except
        end;
      end;
    end;
  finally
    TMonitor.Exit(FFileWriteLock);
  end;
end;

procedure TLogger.WriteToFile(const AEntry: TLogEntry);
var
  Line: string;
  LineBytes: Int64;
begin
  if not FLogFileOpen then Exit;

  TMonitor.Enter(FFileWriteLock);
  try
    try
      Line := FormatLogEntry(AEntry);
      LineBytes := Length(Line) + 2;
      CheckRotateLogFile(LineBytes);
      if FLogFileOpen then
      begin
        WriteLn(FLogFile, Line);
        Inc(FCurrentFileSize, LineBytes);
      end;
    except
    end;
  finally
    TMonitor.Exit(FFileWriteLock);
  end;
end;

procedure TLogger.WriteBatchToFile(const Entries: TArray<TLogEntry>);
var
  Entry: TLogEntry;
  Line: string;
  LineBytes: Int64;
begin
  if not FLogFileOpen then Exit;
  if Length(Entries) = 0 then Exit;

  TMonitor.Enter(FFileWriteLock);
  try
    try
      for Entry in Entries do
      begin
        Line := FormatLogEntry(Entry);
        LineBytes := Length(Line) + 2;
        CheckRotateLogFile(LineBytes);
        if FLogFileOpen then
        begin
          WriteLn(FLogFile, Line);
          Inc(FCurrentFileSize, LineBytes);
        end;
      end;
      if FLogFileOpen then
        System.Flush(FLogFile);
    except
    end;
  finally
    TMonitor.Exit(FFileWriteLock);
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
  FInstanceLock.Enter;
  try
    FlushDuplicates;
  finally
    FInstanceLock.Leave;
  end;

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
    FlushDuplicates;
    CloseLogFile;
    
    FLogFilePath := AFilePath;
    LogDir := TPath.GetDirectoryName(AFilePath);
    
    if not LogDir.IsEmpty and not TDirectory.Exists(LogDir) then
      TDirectory.CreateDirectory(LogDir);
    
    TMonitor.Enter(FFileWriteLock);
    try
      try
        if TFile.Exists(FLogFilePath) then
          FCurrentFileSize := TFile.GetSize(FLogFilePath)
        else
          FCurrentFileSize := 0;

        AssignFile(FLogFile, FLogFilePath);
        if TFile.Exists(FLogFilePath) then
          Append(FLogFile)
        else
          Rewrite(FLogFile);

        FLogFileOpen := True;
        WriteLn(FLogFile, '');
        WriteLn(FLogFile, '========== Log Session Started ==========');
        System.Flush(FLogFile);

        if (FMaxLogFileSize > 0) and (FCurrentFileSize >= FMaxLogFileSize) then
          RotateLogFiles;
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
      TMonitor.Exit(FFileWriteLock);
    end;
  finally
    FInstanceLock.Leave;
  end;
end;

procedure TLogger.CloseLogFile;
begin
  FlushDuplicates;
  if FLogFileOpen then
  begin
    TMonitor.Enter(FFileWriteLock);
    try
      try
        WriteLn(FLogFile, '========== Log Session Ended ==========');
        CloseFile(FLogFile);
      except
      end;
      FLogFileOpen := False;
    finally
      TMonitor.Exit(FFileWriteLock);
    end;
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
