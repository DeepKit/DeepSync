unit uPerformanceMonitor;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.DateUtils, System.Math, Winapi.Windows, Winapi.PsAPI;

type
  /// <summary>
  /// 性能快照
  /// </summary>
  TPerformanceSnapshot = record
    Timestamp: TDateTime;
    BytesTransferred: Int64;
    FilesTransferred: Integer;
    BytesPerSecond: Double;      // 传输速度 (bytes/sec)
    FilesPerSecond: Double;      // 文件处理速度 (files/sec)
    MemoryUsageMB: Double;       // 内存使用 (MB)
    CPUPercent: Double;          // CPU 使用率 (%)
    ElapsedMs: Int64;            // 已耗时 (ms)
    EstimatedRemainingMs: Int64; // 预估剩余时间 (ms)
    function GetSpeedFormatted: string;
    function GetElapsedFormatted: string;
    function GetRemainingFormatted: string;
  end;

  /// <summary>
  /// 同步任务性能统计
  /// </summary>
  TSyncPerformanceStats = record
    TaskID: Integer;
    TaskName: string;
    StartTime: TDateTime;
    EndTime: TDateTime;
    TotalBytes: Int64;
    TotalFiles: Integer;
    SuccessFiles: Integer;
    FailedFiles: Integer;
    AverageSpeedBps: Double;     // 平均速度 (bytes/sec)
    PeakSpeedBps: Double;        // 峰值速度 (bytes/sec)
    MinSpeedBps: Double;         // 最低速度 (bytes/sec)
    PeakMemoryMB: Double;        // 峰值内存 (MB)
    procedure Reset;
    function GetDurationMs: Int64;
    function GetSummary: string;
  end;

  /// <summary>
  /// 性能监控器 (单例)
  /// </summary>
  TPerformanceMonitor = class
  private
    class var FInstance: TPerformanceMonitor;
    class var FLock: TCriticalSection;
  private
    FActiveSessions: TDictionary<Integer, TSyncPerformanceStats>;
    FSessionLock: TCriticalSection;
    FSpeedHistory: TList<TPerformanceSnapshot>;
    FHistoryLock: TCriticalSection;
    FMaxHistorySize: Integer;
    
    // 实时数据
    FCurrentTaskID: Integer;
    FStartTick: UInt64;
    FTotalBytesToTransfer: Int64;
    FTotalFilesToTransfer: Integer;
    FBytesTransferred: Int64;
    FFilesTransferred: Integer;
    FLastUpdateTick: UInt64;
    FLastBytesTransferred: Int64;
    FCurrentSpeedBps: Double;
    
    constructor Create;
    function GetProcessMemoryMB: Double;
    function GetProcessCPUPercent: Double;
  public
    destructor Destroy; override;
    
    class function Instance: TPerformanceMonitor;
    class procedure ReleaseInstance;
    
    /// <summary>
    /// 开始监控会话
    /// </summary>
    procedure StartSession(TaskID: Integer; const TaskName: string;
      TotalBytes: Int64; TotalFiles: Integer);
    
    /// <summary>
    /// 更新进度
    /// </summary>
    procedure UpdateProgress(BytesTransferred: Int64; FilesTransferred: Integer);
    
    /// <summary>
    /// 添加已传输字节（增量）
    /// </summary>
    procedure AddBytesTransferred(BytesDelta: Int64);
    
    /// <summary>
    /// 添加已传输文件（增量）
    /// </summary>
    procedure AddFileTransferred(Success: Boolean);
    
    /// <summary>
    /// 结束监控会话
    /// </summary>
    function EndSession(TaskID: Integer): TSyncPerformanceStats;
    
    /// <summary>
    /// 获取当前快照
    /// </summary>
    function GetCurrentSnapshot: TPerformanceSnapshot;
    
    /// <summary>
    /// 获取任务统计
    /// </summary>
    function GetTaskStats(TaskID: Integer): TSyncPerformanceStats;
    
    /// <summary>
    /// 获取速度历史
    /// </summary>
    function GetSpeedHistory: TArray<TPerformanceSnapshot>;
    
    /// <summary>
    /// 清除历史
    /// </summary>
    procedure ClearHistory;
    
    /// <summary>
    /// 是否有活动会话
    /// </summary>
    function HasActiveSession: Boolean;
    
    property MaxHistorySize: Integer read FMaxHistorySize write FMaxHistorySize;
    property CurrentSpeedBps: Double read FCurrentSpeedBps;
    property BytesTransferred: Int64 read FBytesTransferred;
    property FilesTransferred: Integer read FFilesTransferred;
    property TotalBytesToTransfer: Int64 read FTotalBytesToTransfer;
    property TotalFilesToTransfer: Integer read FTotalFilesToTransfer;
  end;

/// <summary>
/// 全局性能监控器
/// </summary>
function PerfMonitor: TPerformanceMonitor;

/// <summary>
/// 格式化字节大小
/// </summary>
function FormatByteSize(Bytes: Int64): string;

/// <summary>
/// 格式化传输速度
/// </summary>
function FormatSpeed(BytesPerSecond: Double): string;

/// <summary>
/// 格式化时间间隔
/// </summary>
function FormatDuration(Ms: Int64): string;

implementation

uses
  uLogger;

function PerfMonitor: TPerformanceMonitor;
begin
  Result := TPerformanceMonitor.Instance;
end;

function FormatByteSize(Bytes: Int64): string;
const
  KB = 1024;
  MB = KB * 1024;
  GB = MB * 1024;
begin
  if Bytes >= GB then
    Result := Format('%.2f GB', [Bytes / GB])
  else if Bytes >= MB then
    Result := Format('%.2f MB', [Bytes / MB])
  else if Bytes >= KB then
    Result := Format('%.2f KB', [Bytes / KB])
  else
    Result := Format('%d B', [Bytes]);
end;

function FormatSpeed(BytesPerSecond: Double): string;
const
  KB = 1024;
  MB = KB * 1024;
begin
  if BytesPerSecond >= MB then
    Result := Format('%.2f MB/s', [BytesPerSecond / MB])
  else if BytesPerSecond >= KB then
    Result := Format('%.2f KB/s', [BytesPerSecond / KB])
  else
    Result := Format('%.0f B/s', [BytesPerSecond]);
end;

function FormatDuration(Ms: Int64): string;
var
  Secs, Mins, Hours: Integer;
begin
  Secs := Ms div 1000;
  Mins := Secs div 60;
  Hours := Mins div 60;
  Secs := Secs mod 60;
  Mins := Mins mod 60;
  
  if Hours > 0 then
    Result := Format('%d:%02d:%02d', [Hours, Mins, Secs])
  else if Mins > 0 then
    Result := Format('%d:%02d', [Mins, Secs])
  else
    Result := Format('%d sec', [Secs]);
end;

{ TPerformanceSnapshot }

function TPerformanceSnapshot.GetSpeedFormatted: string;
begin
  Result := FormatSpeed(BytesPerSecond);
end;

function TPerformanceSnapshot.GetElapsedFormatted: string;
begin
  Result := FormatDuration(ElapsedMs);
end;

function TPerformanceSnapshot.GetRemainingFormatted: string;
begin
  if EstimatedRemainingMs < 0 then
    Result := '计算中...'
  else
    Result := FormatDuration(EstimatedRemainingMs);
end;

{ TSyncPerformanceStats }

procedure TSyncPerformanceStats.Reset;
begin
  TaskID := 0;
  TaskName := '';
  StartTime := 0;
  EndTime := 0;
  TotalBytes := 0;
  TotalFiles := 0;
  SuccessFiles := 0;
  FailedFiles := 0;
  AverageSpeedBps := 0;
  PeakSpeedBps := 0;
  MinSpeedBps := 1.7e+308; // Max Double value
  PeakMemoryMB := 0;
end;

function TSyncPerformanceStats.GetDurationMs: Int64;
begin
  if EndTime > StartTime then
    Result := MilliSecondsBetween(EndTime, StartTime)
  else if StartTime > 0 then
    Result := MilliSecondsBetween(Now, StartTime)
  else
    Result := 0;
end;

function TSyncPerformanceStats.GetSummary: string;
begin
  Result := Format('Task [%s]: %s in %s, %d/%d files, avg %s, peak %s',
    [TaskName, FormatByteSize(TotalBytes), FormatDuration(GetDurationMs),
     SuccessFiles, TotalFiles, FormatSpeed(AverageSpeedBps), FormatSpeed(PeakSpeedBps)]);
end;

{ TPerformanceMonitor }

constructor TPerformanceMonitor.Create;
begin
  inherited Create;
  FActiveSessions := TDictionary<Integer, TSyncPerformanceStats>.Create;
  FSessionLock := TCriticalSection.Create;
  FSpeedHistory := TList<TPerformanceSnapshot>.Create;
  FHistoryLock := TCriticalSection.Create;
  FMaxHistorySize := 1000;
  FCurrentTaskID := -1;
  FStartTick := 0;
  FTotalBytesToTransfer := 0;
  FTotalFilesToTransfer := 0;
  FBytesTransferred := 0;
  FFilesTransferred := 0;
  FLastUpdateTick := 0;
  FLastBytesTransferred := 0;
  FCurrentSpeedBps := 0;
end;

destructor TPerformanceMonitor.Destroy;
begin
  FreeAndNil(FActiveSessions);
  FreeAndNil(FSessionLock);
  FreeAndNil(FSpeedHistory);
  FreeAndNil(FHistoryLock);
  inherited;
end;

class function TPerformanceMonitor.Instance: TPerformanceMonitor;
begin
  if not Assigned(FLock) then
    FLock := TCriticalSection.Create;
    
  FLock.Enter;
  try
    if not Assigned(FInstance) then
      FInstance := TPerformanceMonitor.Create;
    Result := FInstance;
  finally
    FLock.Leave;
  end;
end;

class procedure TPerformanceMonitor.ReleaseInstance;
begin
  if Assigned(FLock) then
  begin
    FLock.Enter;
    try
      FreeAndNil(FInstance);
    finally
      FLock.Leave;
    end;
    FreeAndNil(FLock);
  end;
end;

function TPerformanceMonitor.GetProcessMemoryMB: Double;
var
  MemCounters: TProcessMemoryCounters;
begin
  Result := 0;
  FillChar(MemCounters, SizeOf(MemCounters), 0);
  MemCounters.cb := SizeOf(MemCounters);
  
  if GetProcessMemoryInfo(GetCurrentProcess, @MemCounters, SizeOf(MemCounters)) then
    Result := MemCounters.WorkingSetSize / (1024 * 1024);
end;

function TPerformanceMonitor.GetProcessCPUPercent: Double;
begin
  // 简化实现：返回 0，真实 CPU 监控需要更复杂的采样逻辑
  // 可以在后续版本中使用 PDH 或 WMI 实现
  Result := 0;
end;

procedure TPerformanceMonitor.StartSession(TaskID: Integer; const TaskName: string;
  TotalBytes: Int64; TotalFiles: Integer);
var
  Stats: TSyncPerformanceStats;
begin
  FSessionLock.Enter;
  try
    Stats.Reset;
    Stats.TaskID := TaskID;
    Stats.TaskName := TaskName;
    Stats.StartTime := Now;
    Stats.TotalBytes := TotalBytes;
    Stats.TotalFiles := TotalFiles;
    
    FActiveSessions.AddOrSetValue(TaskID, Stats);
    
    FCurrentTaskID := TaskID;
    FStartTick := GetTickCount64;
    FTotalBytesToTransfer := TotalBytes;
    FTotalFilesToTransfer := TotalFiles;
    FBytesTransferred := 0;
    FFilesTransferred := 0;
    FLastUpdateTick := FStartTick;
    FLastBytesTransferred := 0;
    FCurrentSpeedBps := 0;
  finally
    FSessionLock.Leave;
  end;
  
  ClearHistory;
  
  Logger.LogInfo('PerfMonitor', Format('Session started: Task [%s], %s, %d files',
    [TaskName, FormatByteSize(TotalBytes), TotalFiles]));
end;

procedure TPerformanceMonitor.UpdateProgress(BytesTransferred: Int64; FilesTransferred: Integer);
var
  NowTick: UInt64;
  ElapsedMs: UInt64;
  BytesDelta: Int64;
  TimeDelta: Double;
  Snapshot: TPerformanceSnapshot;
  Stats: TSyncPerformanceStats;
begin
  NowTick := GetTickCount64;
  
  FSessionLock.Enter;
  try
    FBytesTransferred := BytesTransferred;
    FFilesTransferred := FilesTransferred;
    
    // 计算速度（至少间隔 500ms 更新一次）
    ElapsedMs := NowTick - FLastUpdateTick;
    if ElapsedMs >= 500 then
    begin
      BytesDelta := BytesTransferred - FLastBytesTransferred;
      TimeDelta := ElapsedMs / 1000.0;
      
      if TimeDelta > 0 then
        FCurrentSpeedBps := BytesDelta / TimeDelta
      else
        FCurrentSpeedBps := 0;
      
      FLastUpdateTick := NowTick;
      FLastBytesTransferred := BytesTransferred;
      
      // 更新任务统计
      if (FCurrentTaskID >= 0) and FActiveSessions.TryGetValue(FCurrentTaskID, Stats) then
      begin
        if FCurrentSpeedBps > Stats.PeakSpeedBps then
          Stats.PeakSpeedBps := FCurrentSpeedBps;
        if (FCurrentSpeedBps > 0) and (FCurrentSpeedBps < Stats.MinSpeedBps) then
          Stats.MinSpeedBps := FCurrentSpeedBps;
        
        var MemUsage := GetProcessMemoryMB;
        if MemUsage > Stats.PeakMemoryMB then
          Stats.PeakMemoryMB := MemUsage;
        
        FActiveSessions.AddOrSetValue(FCurrentTaskID, Stats);
      end;
      
      // 记录快照
      Snapshot := GetCurrentSnapshot;
      
      FHistoryLock.Enter;
      try
        FSpeedHistory.Add(Snapshot);
        while FSpeedHistory.Count > FMaxHistorySize do
          FSpeedHistory.Delete(0);
      finally
        FHistoryLock.Leave;
      end;
    end;
  finally
    FSessionLock.Leave;
  end;
end;

procedure TPerformanceMonitor.AddBytesTransferred(BytesDelta: Int64);
begin
  FSessionLock.Enter;
  try
    Inc(FBytesTransferred, BytesDelta);
  finally
    FSessionLock.Leave;
  end;
  
  UpdateProgress(FBytesTransferred, FFilesTransferred);
end;

procedure TPerformanceMonitor.AddFileTransferred(Success: Boolean);
var
  Stats: TSyncPerformanceStats;
begin
  FSessionLock.Enter;
  try
    Inc(FFilesTransferred);
    
    if (FCurrentTaskID >= 0) and FActiveSessions.TryGetValue(FCurrentTaskID, Stats) then
    begin
      if Success then
        Inc(Stats.SuccessFiles)
      else
        Inc(Stats.FailedFiles);
      FActiveSessions.AddOrSetValue(FCurrentTaskID, Stats);
    end;
  finally
    FSessionLock.Leave;
  end;
end;

function TPerformanceMonitor.EndSession(TaskID: Integer): TSyncPerformanceStats;
var
  DurationMs: Int64;
begin
  Result.Reset;
  
  FSessionLock.Enter;
  try
    if FActiveSessions.TryGetValue(TaskID, Result) then
    begin
      Result.EndTime := Now;
      Result.TotalBytes := FBytesTransferred;
      
      DurationMs := Result.GetDurationMs;
      if DurationMs > 0 then
        Result.AverageSpeedBps := (Result.TotalBytes * 1000.0) / DurationMs
      else
        Result.AverageSpeedBps := 0;
      
      FActiveSessions.Remove(TaskID);
      
      if FCurrentTaskID = TaskID then
      begin
        FCurrentTaskID := -1;
        FStartTick := 0;
      end;
    end;
  finally
    FSessionLock.Leave;
  end;
  
  Logger.LogInfo('PerfMonitor', Result.GetSummary);
end;

function TPerformanceMonitor.GetCurrentSnapshot: TPerformanceSnapshot;
var
  NowTick: UInt64;
  ElapsedMs: UInt64;
  RemainingBytes: Int64;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Timestamp := Now;
  
  FSessionLock.Enter;
  try
    Result.BytesTransferred := FBytesTransferred;
    Result.FilesTransferred := FFilesTransferred;
    Result.BytesPerSecond := FCurrentSpeedBps;
    
    if FTotalFilesToTransfer > 0 then
      Result.FilesPerSecond := FFilesTransferred / Max(1, (GetTickCount64 - FStartTick) / 1000.0)
    else
      Result.FilesPerSecond := 0;
    
    Result.MemoryUsageMB := GetProcessMemoryMB;
    Result.CPUPercent := GetProcessCPUPercent;
    
    NowTick := GetTickCount64;
    if FStartTick > 0 then
      Result.ElapsedMs := NowTick - FStartTick
    else
      Result.ElapsedMs := 0;
    
    // 估算剩余时间
    if FCurrentSpeedBps > 0 then
    begin
      RemainingBytes := FTotalBytesToTransfer - FBytesTransferred;
      if RemainingBytes > 0 then
        Result.EstimatedRemainingMs := Round((RemainingBytes / FCurrentSpeedBps) * 1000)
      else
        Result.EstimatedRemainingMs := 0;
    end
    else
      Result.EstimatedRemainingMs := -1; // 未知
  finally
    FSessionLock.Leave;
  end;
end;

function TPerformanceMonitor.GetTaskStats(TaskID: Integer): TSyncPerformanceStats;
begin
  Result.Reset;
  
  FSessionLock.Enter;
  try
    FActiveSessions.TryGetValue(TaskID, Result);
  finally
    FSessionLock.Leave;
  end;
end;

function TPerformanceMonitor.GetSpeedHistory: TArray<TPerformanceSnapshot>;
begin
  FHistoryLock.Enter;
  try
    Result := FSpeedHistory.ToArray;
  finally
    FHistoryLock.Leave;
  end;
end;

procedure TPerformanceMonitor.ClearHistory;
begin
  FHistoryLock.Enter;
  try
    FSpeedHistory.Clear;
  finally
    FHistoryLock.Leave;
  end;
end;

function TPerformanceMonitor.HasActiveSession: Boolean;
begin
  FSessionLock.Enter;
  try
    Result := FCurrentTaskID >= 0;
  finally
    FSessionLock.Leave;
  end;
end;

initialization
  TPerformanceMonitor.FInstance := nil;
  TPerformanceMonitor.FLock := nil;

finalization
  TPerformanceMonitor.ReleaseInstance;

end.
