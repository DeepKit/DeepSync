unit uNetworkRecovery;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, Winapi.Windows,
  System.SyncObjs, System.Generics.Collections, uLogger, uAppConfig,
  uExceptionHandler;

type
  TNetworkPathStatus = (npsUnknown, npsAvailable, npsUnavailable, npsRecovering);
  
  TNetworkRecoveryCallback = reference to procedure(const Path: string; Available: Boolean);
  
  TNetworkRecovery = class
  private
    FPath: string;
    FStatus: TNetworkPathStatus;
    FLastCheckTime: TDateTime;
    FCheckInterval: Integer; // 秒
    FRetryCount: Integer;
    FMaxRetries: Integer;
    FLock: TCriticalSection;
    FOnRecovered: TNetworkRecoveryCallback;
    
    function InternalCheckAvailability: Boolean;
  public
    constructor Create(const APath: string; ACheckInterval: Integer = 0; AMaxRetries: Integer = 0);
    destructor Destroy; override;
    
    function IsAvailable: Boolean;
    function CheckAndWaitIfNeeded(ACancelEvent: TEvent = nil): Boolean;
    procedure Reset;
    
    property Path: string read FPath;
    property Status: TNetworkPathStatus read FStatus;
    property OnRecovered: TNetworkRecoveryCallback read FOnRecovered write FOnRecovered;
  end;
  
  TNetworkRecoveryManager = class
  private
    class var FInstance: TNetworkRecoveryManager;
    class var FLock: TCriticalSection;
  private
    FRecoveries: TList<TNetworkRecovery>;
    FRecoveriesLock: TCriticalSection;
    
    constructor Create;
  public
    destructor Destroy; override;
    class function Instance: TNetworkRecoveryManager;
    class procedure ReleaseInstance;
    
    function GetOrCreateRecovery(const APath: string): TNetworkRecovery;
    procedure RemoveRecovery(const APath: string);
    function IsNetworkPath(const APath: string): Boolean;
    function CheckPathAvailability(const APath: string): Boolean;
  end;

implementation

uses
  System.DateUtils;

{ TNetworkRecovery }

constructor TNetworkRecovery.Create(const APath: string; ACheckInterval: Integer = 0; AMaxRetries: Integer = 0);
begin
  inherited Create;
  FPath := APath;
  FStatus := npsUnknown;
  FLastCheckTime := 0;
  // Use config defaults if parameters are 0
  if ACheckInterval = 0 then
    FCheckInterval := AppConfig.NetworkRecovery.CheckIntervalSec
  else
    FCheckInterval := ACheckInterval;
  FRetryCount := 0;
  if AMaxRetries = 0 then
    FMaxRetries := AppConfig.NetworkRecovery.MaxRetries
  else
    FMaxRetries := AMaxRetries;
  FLock := TCriticalSection.Create;
  FOnRecovered := nil;
  
  Logger.LogInfo('NetworkRecovery', 'Created recovery manager for: ' + APath);
end;

destructor TNetworkRecovery.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TNetworkRecovery.InternalCheckAvailability: Boolean;
var
  Handle: THandle;
  FindData: TWin32FindData;
begin
  Result := False;
  
  try
    // 尝试访问网络路径
    if not TDirectory.Exists(FPath) then
      Exit(False);
    
    // 尝试列出目录内容
    Handle := FindFirstFile(PChar(TPath.Combine(FPath, '*')), FindData);
    if Handle <> INVALID_HANDLE_VALUE then
    begin
      Winapi.Windows.FindClose(Handle);
      Result := True;
    end;
  except
    on E: Exception do
    begin
      ExceptionHandler.Handle(E, 'NetworkRecovery.CheckPath:' + FPath);
      Result := False;
    end;
  end;
end;

function TNetworkRecovery.IsAvailable: Boolean;
var
  NeedCheck: Boolean;
  SecondsSinceCheck: Integer;
begin
  FLock.Enter;
  try
    // 如果状态未知或距离上次检查超过间隔时间，则重新检查
    if FStatus = npsUnknown then
      NeedCheck := True
    else
    begin
      SecondsSinceCheck := SecondsBetween(Now, FLastCheckTime);
      NeedCheck := SecondsSinceCheck >= FCheckInterval;
    end;
    
    if NeedCheck then
    begin
      FLastCheckTime := Now;
      if InternalCheckAvailability then
      begin
        if FStatus = npsUnavailable then
          Logger.LogInfo('NetworkRecovery', 'Path recovered: ' + FPath);
        
        FStatus := npsAvailable;
        FRetryCount := 0;
        
        if Assigned(FOnRecovered) then
          FOnRecovered(FPath, True);
      end
      else
      begin
        if FStatus <> npsUnavailable then
          Logger.LogWarning('NetworkRecovery', 'Path became unavailable: ' + FPath);
        
        FStatus := npsUnavailable;
        Inc(FRetryCount);
      end;
    end;
    
    Result := FStatus = npsAvailable;
  finally
    FLock.Leave;
  end;
end;

function TNetworkRecovery.CheckAndWaitIfNeeded(ACancelEvent: TEvent = nil): Boolean;
var
  I: Integer;
  Delay: Integer;
  ConfigRetryDelays: TArray<Integer>;
begin
  if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(0) = wrSignaled) then
    Exit(False);

  Result := IsAvailable;
  if Result then Exit;
  
  // Get retry delays from config
  ConfigRetryDelays := AppConfig.NetworkRecovery.RetryDelays;
  if Length(ConfigRetryDelays) = 0 then
    ConfigRetryDelays := [5, 10, 20, 30, 60]; // fallback
  
  Logger.LogInfo('NetworkRecovery', Format('Starting recovery attempts for: %s (max %d retries)', [FPath, FMaxRetries]));
  
  for I := 0 to FMaxRetries - 1 do
  begin
    if I < Length(ConfigRetryDelays) then
      Delay := ConfigRetryDelays[I]
    else
      Delay := ConfigRetryDelays[High(ConfigRetryDelays)];
    
    Logger.LogInfo('NetworkRecovery', Format('Retry %d/%d after %d seconds...', [I + 1, FMaxRetries, Delay]));
    if Assigned(ACancelEvent) then
    begin
      if ACancelEvent.WaitFor(Delay * 1000) = wrSignaled then
        Exit(False);
    end
    else
      Sleep(Delay * 1000);
    
    FLock.Enter;
    try
      FLastCheckTime := 0; // 强制重新检查
    finally
      FLock.Leave;
    end;
    
    Result := IsAvailable;
    if Result then
    begin
      Logger.LogInfo('NetworkRecovery', Format('Path recovered after %d retries: %s', [I + 1, FPath]));
      Exit;
    end;
  end;
  
  Logger.LogError('NetworkRecovery', Format('Failed to recover path after %d retries: %s', [FMaxRetries, FPath]));
end;

procedure TNetworkRecovery.Reset;
begin
  FLock.Enter;
  try
    FStatus := npsUnknown;
    FLastCheckTime := 0;
    FRetryCount := 0;
  finally
    FLock.Leave;
  end;
end;

{ TNetworkRecoveryManager }

class function TNetworkRecoveryManager.Instance: TNetworkRecoveryManager;
var
  NewLock: TCriticalSection;
begin
  // 线程安全创建锁
  if not Assigned(FLock) then
  begin
    NewLock := TCriticalSection.Create;
    if InterlockedCompareExchangePointer(Pointer(FLock), NewLock, nil) <> nil then
      NewLock.Free; // 另一个线程已经创建了锁
  end;
  
  FLock.Enter;
  try
    if not Assigned(FInstance) then
      FInstance := TNetworkRecoveryManager.Create;
    Result := FInstance;
  finally
    FLock.Leave;
  end;
end;

class procedure TNetworkRecoveryManager.ReleaseInstance;
begin
  if Assigned(FLock) then
  begin
    FLock.Enter;
    try
      if Assigned(FInstance) then
        FreeAndNil(FInstance);
    finally
      FLock.Leave;
    end;
  end;
end;

constructor TNetworkRecoveryManager.Create;
begin
  inherited Create;
  FRecoveries := TList<TNetworkRecovery>.Create;
  FRecoveriesLock := TCriticalSection.Create;
end;

destructor TNetworkRecoveryManager.Destroy;
var
  Recovery: TNetworkRecovery;
begin
  FRecoveriesLock.Enter;
  try
    for Recovery in FRecoveries do
      Recovery.Free;
    FRecoveries.Clear;
  finally
    FRecoveriesLock.Leave;
  end;
  
  FRecoveries.Free;
  FRecoveriesLock.Free;
  inherited Destroy;
end;

function TNetworkRecoveryManager.GetOrCreateRecovery(const APath: string): TNetworkRecovery;
var
  Recovery: TNetworkRecovery;
  NormalizedPath: string;
begin
  NormalizedPath := ExcludeTrailingPathDelimiter(APath.ToUpper);
  
  FRecoveriesLock.Enter;
  try
    for Recovery in FRecoveries do
    begin
      if ExcludeTrailingPathDelimiter(Recovery.Path.ToUpper) = NormalizedPath then
        Exit(Recovery);
    end;
    
    // 创建新的恢复管理器
    Recovery := TNetworkRecovery.Create(APath);
    FRecoveries.Add(Recovery);
    Result := Recovery;
  finally
    FRecoveriesLock.Leave;
  end;
end;

procedure TNetworkRecoveryManager.RemoveRecovery(const APath: string);
var
  Recovery: TNetworkRecovery;
  NormalizedPath: string;
  I: Integer;
begin
  NormalizedPath := ExcludeTrailingPathDelimiter(APath.ToUpper);
  
  FRecoveriesLock.Enter;
  try
    for I := FRecoveries.Count - 1 downto 0 do
    begin
      Recovery := FRecoveries[I];
      if ExcludeTrailingPathDelimiter(Recovery.Path.ToUpper) = NormalizedPath then
      begin
        FRecoveries.Delete(I);
        Recovery.Free;
        Break;
      end;
    end;
  finally
    FRecoveriesLock.Leave;
  end;
end;

function TNetworkRecoveryManager.IsNetworkPath(const APath: string): Boolean;
var
  DriveType: UINT;
  RootPath: string;
begin
  Result := False;
  if APath.IsEmpty then Exit;
  
  // UNC 路径（\\server\share）
  if APath.StartsWith('\\') or APath.StartsWith('//') then
    Exit(True);
  
  // 检查驱动器类型
  if (Length(APath) >= 2) and (APath[2] = ':') then
  begin
    RootPath := Copy(APath, 1, 3);
    DriveType := GetDriveType(PChar(RootPath));
    Result := DriveType = DRIVE_REMOTE;
  end;
end;

function TNetworkRecoveryManager.CheckPathAvailability(const APath: string): Boolean;
var
  Recovery: TNetworkRecovery;
begin
  if not IsNetworkPath(APath) then
    Exit(True); // 本地路径始终可用
  
  Recovery := GetOrCreateRecovery(APath);
  Result := Recovery.IsAvailable;
end;

initialization

finalization
  TNetworkRecoveryManager.ReleaseInstance;
  // 释放类级别的锁
  FreeAndNil(TNetworkRecoveryManager.FLock);

end.
