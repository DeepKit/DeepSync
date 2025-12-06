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
    
    procedure WriteToDebugOutput(const AEntry: TLogEntry);
    procedure WriteToFile(const AEntry: TLogEntry);
    procedure WriteToMemory(const AEntry: TLogEntry);
    function FormatLogEntry(const AEntry: TLogEntry): string;
    function GetLevelString(ALevel: TLogLevel): string;
    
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
  end;

function Logger: TLogger;

implementation

uses
  System.IOUtils;

function Logger: TLogger;
begin
  Result := TLogger.Instance;
end;

{ TLogger }

class function TLogger.Instance: TLogger;
begin
  if not Assigned(FClassLock) then
    FClassLock := TCriticalSection.Create;
  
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
  FTargets := [ltDebugOutput];
  FMinLevel := llInfo;
  FMaxMemoryEntries := 1000;
  FLogFileOpen := False;
end;

destructor TLogger.Destroy;
begin
  CloseLogFile;
  FreeAndNil(FMemoryBuffer);
  FreeAndNil(FInstanceLock);
  inherited Destroy;
end;

procedure TLogger.Log(ALevel: TLogLevel; const ACategory, AMessage: string);
var
  Entry: TLogEntry;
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
      WriteToFile(Entry);
    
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
  OutputDebugString(PChar(FormatLogEntry(AEntry)));
end;

procedure TLogger.WriteToFile(const AEntry: TLogEntry);
begin
  if not FLogFileOpen then Exit;
  
  try
    WriteLn(FLogFile, FormatLogEntry(AEntry));
    Flush(FLogFile);
  except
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
      Flush(FLogFile);
    except
      on E: Exception do
      begin
        FLogFileOpen := False;
        OutputDebugString(PChar('Logger: Failed to open log file: ' + E.Message));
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
  except
    // 忽略关闭日志时的异常，避免影响程序退出/测试结果
  end;

end.
