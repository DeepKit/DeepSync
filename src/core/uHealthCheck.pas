unit uHealthCheck;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.DateUtils;

type
  /// <summary>健康检查状态</summary>
  THealthStatus = (hsHealthy, hsDegraded, hsUnhealthy);
  
  /// <summary>单个检查项的结果</summary>
  THealthCheckResult = record
    Name: string;
    Status: THealthStatus;
    Message: string;
    LastCheck: TDateTime;
    DurationMs: Int64;
    
    class function Healthy(const AName, AMessage: string): THealthCheckResult; static;
    class function Degraded(const AName, AMessage: string): THealthCheckResult; static;
    class function Unhealthy(const AName, AMessage: string): THealthCheckResult; static;
  end;
  
  /// <summary>健康检查报告</summary>
  THealthReport = class
  private
    FOverallStatus: THealthStatus;
    FChecks: TList<THealthCheckResult>;
    FTimestamp: TDateTime;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure AddCheck(const AResult: THealthCheckResult);
    procedure CalculateOverallStatus;
    
    property OverallStatus: THealthStatus read FOverallStatus;
    property Checks: TList<THealthCheckResult> read FChecks;
    property Timestamp: TDateTime read FTimestamp;
  end;
  
  /// <summary>健康检查事件</summary>
  TOnHealthStatusChanged = procedure(Sender: TObject; OldStatus, NewStatus: THealthStatus) of object;
  TOnHealthCheckComplete = procedure(Sender: TObject; Report: THealthReport) of object;
  
  /// <summary>
  /// 系统健康检查器 - 监控关键系统资源和服务
  /// </summary>
  THealthChecker = class
  private
    FCheckInterval: Integer;  // 检查间隔（秒）
    FLastStatus: THealthStatus;
    FLastReport: THealthReport;
    FMonitorThread: TThread;
    FStopMonitor: Boolean;
    FLock: TCriticalSection;
    
    // 阈值配置
    FDiskSpaceWarningPercent: Integer;   // 磁盘警告阈值百分比
    FDiskSpaceCriticalPercent: Integer;  // 磁盘临界阈值百分比
    FMinFreeDiskSpaceGB: Double;         // 最小空闲空间（GB）
    
    // 事件
    FOnStatusChanged: TOnHealthStatusChanged;
    FOnCheckComplete: TOnHealthCheckComplete;
    
    function CheckDiskSpace(const ADriveLetter: Char): THealthCheckResult;
    function CheckSyncthing: THealthCheckResult;
    function CheckQuickShareFolder: THealthCheckResult;
    function CheckNetworkConnectivity: THealthCheckResult;
  public
    constructor Create;
    destructor Destroy; override;
    
    /// <summary>执行一次完整的健康检查</summary>
    function PerformCheck: THealthReport;
    
    /// <summary>启动后台监控</summary>
    procedure StartMonitoring(IntervalSeconds: Integer = 60);
    
    /// <summary>停止后台监控</summary>
    procedure StopMonitoring;
    
    /// <summary>获取最近一次检查报告</summary>
    function GetLastReport: THealthReport;
    
    /// <summary>获取当前健康状态</summary>
    function GetCurrentStatus: THealthStatus;
    
    /// <summary>获取状态文本描述</summary>
    class function StatusToString(AStatus: THealthStatus): string;
    
    // 配置
    property DiskSpaceWarningPercent: Integer read FDiskSpaceWarningPercent write FDiskSpaceWarningPercent;
    property DiskSpaceCriticalPercent: Integer read FDiskSpaceCriticalPercent write FDiskSpaceCriticalPercent;
    property MinFreeDiskSpaceGB: Double read FMinFreeDiskSpaceGB write FMinFreeDiskSpaceGB;
    
    // 事件
    property OnStatusChanged: TOnHealthStatusChanged read FOnStatusChanged write FOnStatusChanged;
    property OnCheckComplete: TOnHealthCheckComplete read FOnCheckComplete write FOnCheckComplete;
  end;
  
  /// <summary>全局健康检查器</summary>
  function HealthChecker: THealthChecker;

implementation

uses
  System.IOUtils, System.Diagnostics, UniBase.Config, uStoragePaths
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.WinInet
  {$ENDIF};

var
  _HealthChecker: THealthChecker;
  _HealthCheckerLock: TCriticalSection;

function HealthChecker: THealthChecker;
begin
  if not Assigned(_HealthChecker) then
  begin
    _HealthCheckerLock.Enter;
    try
      if not Assigned(_HealthChecker) then
        _HealthChecker := THealthChecker.Create;
    finally
      _HealthCheckerLock.Leave;
    end;
  end;
  Result := _HealthChecker;
end;

{ THealthCheckResult }

class function THealthCheckResult.Healthy(const AName, AMessage: string): THealthCheckResult;
begin
  Result.Name := AName;
  Result.Status := hsHealthy;
  Result.Message := AMessage;
  Result.LastCheck := Now;
  Result.DurationMs := 0;
end;

class function THealthCheckResult.Degraded(const AName, AMessage: string): THealthCheckResult;
begin
  Result.Name := AName;
  Result.Status := hsDegraded;
  Result.Message := AMessage;
  Result.LastCheck := Now;
  Result.DurationMs := 0;
end;

class function THealthCheckResult.Unhealthy(const AName, AMessage: string): THealthCheckResult;
begin
  Result.Name := AName;
  Result.Status := hsUnhealthy;
  Result.Message := AMessage;
  Result.LastCheck := Now;
  Result.DurationMs := 0;
end;

{ THealthReport }

constructor THealthReport.Create;
begin
  inherited Create;
  FChecks := TList<THealthCheckResult>.Create;
  FTimestamp := Now;
  FOverallStatus := hsHealthy;
end;

destructor THealthReport.Destroy;
begin
  FreeAndNil(FChecks);
  inherited;
end;

procedure THealthReport.AddCheck(const AResult: THealthCheckResult);
begin
  FChecks.Add(AResult);
end;

procedure THealthReport.CalculateOverallStatus;
var
  Check: THealthCheckResult;
  HasDegraded, HasUnhealthy: Boolean;
begin
  HasDegraded := False;
  HasUnhealthy := False;
  
  for Check in FChecks do
  begin
    case Check.Status of
      hsDegraded: HasDegraded := True;
      hsUnhealthy: HasUnhealthy := True;
    end;
  end;
  
  if HasUnhealthy then
    FOverallStatus := hsUnhealthy
  else if HasDegraded then
    FOverallStatus := hsDegraded
  else
    FOverallStatus := hsHealthy;
end;

{ THealthChecker }

constructor THealthChecker.Create;
begin
  inherited Create;
  FCheckInterval := 60;
  FLastStatus := hsHealthy;
  FLastReport := nil;
  FMonitorThread := nil;
  FStopMonitor := True;
  FLock := TCriticalSection.Create;
  
  // 默认阈值
  FDiskSpaceWarningPercent := 80;   // 80% 使用率警告
  FDiskSpaceCriticalPercent := 95;  // 95% 使用率临界
  FMinFreeDiskSpaceGB := 1.0;       // 最小 1GB 空闲
end;

destructor THealthChecker.Destroy;
begin
  StopMonitoring;
  FreeAndNil(FLastReport);
  FreeAndNil(FLock);
  inherited;
end;

function THealthChecker.CheckDiskSpace(const ADriveLetter: Char): THealthCheckResult;
{$IFDEF MSWINDOWS}
var
  FreeBytes, TotalBytes, TotalFreeBytes: Int64;
  UsedPercent: Double;
  FreeGB: Double;
  DrivePath: string;
  Stopwatch: TStopwatch;
begin
  Stopwatch := TStopwatch.StartNew;
  DrivePath := ADriveLetter + ':\';
  
  if GetDiskFreeSpaceEx(PChar(DrivePath), FreeBytes, TotalBytes, @TotalFreeBytes) then
  begin
    UsedPercent := ((TotalBytes - FreeBytes) / TotalBytes) * 100;
    FreeGB := FreeBytes / (1024 * 1024 * 1024);
    
    Stopwatch.Stop;
    
    if (UsedPercent >= FDiskSpaceCriticalPercent) or (FreeGB < FMinFreeDiskSpaceGB) then
    begin
      Result := THealthCheckResult.Unhealthy('DiskSpace',
        Format('磁盘 %s: 使用率 %.1f%%, 剩余 %.2f GB - 空间严重不足', [ADriveLetter, UsedPercent, FreeGB]));
    end
    else if UsedPercent >= FDiskSpaceWarningPercent then
    begin
      Result := THealthCheckResult.Degraded('DiskSpace',
        Format('磁盘 %s: 使用率 %.1f%%, 剩余 %.2f GB - 空间不足警告', [ADriveLetter, UsedPercent, FreeGB]));
    end
    else
    begin
      Result := THealthCheckResult.Healthy('DiskSpace',
        Format('磁盘 %s: 使用率 %.1f%%, 剩余 %.2f GB', [ADriveLetter, UsedPercent, FreeGB]));
    end;
    
    Result.DurationMs := Stopwatch.ElapsedMilliseconds;
  end
  else
  begin
    Stopwatch.Stop;
    Result := THealthCheckResult.Unhealthy('DiskSpace', Format('无法获取磁盘 %s 信息', [ADriveLetter]));
    Result.DurationMs := Stopwatch.ElapsedMilliseconds;
  end;
end;
{$ELSE}
begin
  Result := THealthCheckResult.Healthy('DiskSpace', '磁盘检查仅支持 Windows');
end;
{$ENDIF}

function THealthChecker.CheckSyncthing: THealthCheckResult;
var
  Stopwatch: TStopwatch;
  ConfigPath: string;
begin
  Stopwatch := TStopwatch.StartNew;
  
  ConfigPath := ResolveOptionalPathFromRoot(GetConfig('Syncthing.ConfigPath', ''));
  if ConfigPath = '' then
    ConfigPath := GetManagedSyncthingConfigPath;
  
  if TDirectory.Exists(ConfigPath) then
  begin
    // 检查 config.xml 是否存在
    if TFile.Exists(TPath.Combine(ConfigPath, 'config.xml')) then
    begin
      Stopwatch.Stop;
      Result := THealthCheckResult.Healthy('Syncthing', 'Syncthing 配置正常');
    end
    else
    begin
      Stopwatch.Stop;
      Result := THealthCheckResult.Degraded('Syncthing', 'Syncthing 配置文件缺失');
    end;
  end
  else
  begin
    Stopwatch.Stop;
    Result := THealthCheckResult.Degraded('Syncthing', 'Syncthing 未配置');
  end;
  
  Result.DurationMs := Stopwatch.ElapsedMilliseconds;
end;

function THealthChecker.CheckQuickShareFolder: THealthCheckResult;
var
  Stopwatch: TStopwatch;
  QuickSharePath: string;
begin
  Stopwatch := TStopwatch.StartNew;
  
  // 检查快传文件夹
  QuickSharePath := TPath.Combine(TPath.GetDocumentsPath, 'OmniSync\QuickShare');
  
  if TDirectory.Exists(QuickSharePath) then
  begin
    Stopwatch.Stop;
    Result := THealthCheckResult.Healthy('QuickShare', '快传文件夹正常');
  end
  else
  begin
    // 尝试创建
    try
      TDirectory.CreateDirectory(QuickSharePath);
      Stopwatch.Stop;
      Result := THealthCheckResult.Healthy('QuickShare', '快传文件夹已创建');
    except
      on E: Exception do
      begin
        Stopwatch.Stop;
        Result := THealthCheckResult.Unhealthy('QuickShare', '无法创建快传文件夹: ' + E.Message);
      end;
    end;
  end;
  
  Result.DurationMs := Stopwatch.ElapsedMilliseconds;
end;

function THealthChecker.CheckNetworkConnectivity: THealthCheckResult;
{$IFDEF MSWINDOWS}
var
  Stopwatch: TStopwatch;
  Flags: DWORD;
begin
  Stopwatch := TStopwatch.StartNew;
  
  // 使用 WinInet 检查网络连接
  if InternetGetConnectedState(@Flags, 0) then
  begin
    Stopwatch.Stop;
    
    if (Flags and INTERNET_CONNECTION_LAN) <> 0 then
      Result := THealthCheckResult.Healthy('Network', '网络连接正常 (局域网)')
    else if (Flags and INTERNET_CONNECTION_MODEM) <> 0 then
      Result := THealthCheckResult.Healthy('Network', '网络连接正常 (拨号)')
    else
      Result := THealthCheckResult.Healthy('Network', '网络连接正常');
  end
  else
  begin
    Stopwatch.Stop;
    Result := THealthCheckResult.Unhealthy('Network', '网络未连接');
  end;
  
  Result.DurationMs := Stopwatch.ElapsedMilliseconds;
end;
{$ELSE}
begin
  Result := THealthCheckResult.Healthy('Network', '网络检查仅支持 Windows');
end;
{$ENDIF}

function THealthChecker.PerformCheck: THealthReport;
var
  Report: THealthReport;
  DataPath: string;
  DriveLetter: Char;
  OldStatus: THealthStatus;
begin
  Report := THealthReport.Create;
  try
    // 获取数据目录所在的驱动器
    DataPath := TPath.GetDocumentsPath;
    if Length(DataPath) >= 1 then
      DriveLetter := DataPath[1]
    else
      DriveLetter := 'C';
    
    // 执行各项检查
    Report.AddCheck(CheckDiskSpace(DriveLetter));
    Report.AddCheck(CheckSyncthing);
    Report.AddCheck(CheckQuickShareFolder);
    Report.AddCheck(CheckNetworkConnectivity);
    
    // 计算总体状态
    Report.CalculateOverallStatus;
    
    // 更新状态
    FLock.Enter;
    try
      OldStatus := FLastStatus;
      FLastStatus := Report.OverallStatus;
      
      // 替换旧报告
      FreeAndNil(FLastReport);
      FLastReport := Report;
      Report := nil;  // 防止被释放
    finally
      FLock.Leave;
    end;
    
    // 触发事件
    if (OldStatus <> FLastStatus) and Assigned(FOnStatusChanged) then
      FOnStatusChanged(Self, OldStatus, FLastStatus);
    
    if Assigned(FOnCheckComplete) then
      FOnCheckComplete(Self, FLastReport);
    
    Result := FLastReport;
  finally
    Report.Free;  // 如果没有被保存，释放它
  end;
end;

procedure THealthChecker.StartMonitoring(IntervalSeconds: Integer);
begin
  if not FStopMonitor then Exit;  // 已在运行
  
  FCheckInterval := IntervalSeconds;
  FStopMonitor := False;
  
  FMonitorThread := TThread.CreateAnonymousThread(
    procedure
    var
      WaitCount: Integer;
    begin
      while not FStopMonitor do
      begin
        try
          PerformCheck;
        except
          // 忽略检查错误
        end;
        
        // 分段等待，便于快速响应停止请求
        WaitCount := 0;
        while (not FStopMonitor) and (WaitCount < FCheckInterval * 10) do
        begin
          Sleep(100);
          Inc(WaitCount);
        end;
      end;
    end);
  FMonitorThread.FreeOnTerminate := False;
  FMonitorThread.Start;
end;

procedure THealthChecker.StopMonitoring;
begin
  if FStopMonitor then Exit;  // 未运行
  
  FStopMonitor := True;
  
  if Assigned(FMonitorThread) then
  begin
    FMonitorThread.WaitFor;
    FreeAndNil(FMonitorThread);
  end;
end;

function THealthChecker.GetLastReport: THealthReport;
begin
  FLock.Enter;
  try
    Result := FLastReport;
  finally
    FLock.Leave;
  end;
end;

function THealthChecker.GetCurrentStatus: THealthStatus;
begin
  FLock.Enter;
  try
    Result := FLastStatus;
  finally
    FLock.Leave;
  end;
end;

class function THealthChecker.StatusToString(AStatus: THealthStatus): string;
begin
  case AStatus of
    hsHealthy: Result := '✅ 健康';
    hsDegraded: Result := '⚠️ 降级';
    hsUnhealthy: Result := '❌ 异常';
  else
    Result := '❓ 未知';
  end;
end;

initialization
  _HealthCheckerLock := TCriticalSection.Create;

finalization
  FreeAndNil(_HealthChecker);
  FreeAndNil(_HealthCheckerLock);

end.
