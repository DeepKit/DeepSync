unit uNetworkResilience;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.DateUtils,
  System.Generics.Collections;

type
  /// <summary>简化的断路器状态</summary>
  TSimpleCircuitState = (scsClosed, scsOpen, scsHalfOpen);
  
  /// <summary>
  /// 简化的断路器实现 - 不使用泛型，避免编译问题
  /// </summary>
  TSimpleCircuitBreaker = class
  private
    FName: string;
    FState: TSimpleCircuitState;
    FFailureCount: Integer;
    FSuccessCount: Integer;
    FFailureThreshold: Integer;
    FSuccessThreshold: Integer;
    FOpenDurationMs: Int64;
    FLastStateChange: TDateTime;
    FLock: TCriticalSection;
    
    procedure SetState(NewState: TSimpleCircuitState);
    procedure CheckHalfOpenTransition;
  public
    constructor Create(const AName: string = 'default');
    destructor Destroy; override;
    
    function AllowRequest: Boolean;
    procedure RecordSuccess;
    procedure RecordFailure;
    procedure Reset;
    
    property Name: string read FName;
    property State: TSimpleCircuitState read FState;
    property FailureCount: Integer read FFailureCount;
  end;
  
  /// <summary>断路器注册表</summary>
  TSimpleBreakerRegistry = class
  private
    FBreakers: TObjectDictionary<string, TSimpleCircuitBreaker>;
    FLock: TCriticalSection;
    class var FInstance: TSimpleBreakerRegistry;
  public
    constructor Create;
    destructor Destroy; override;
    
    function GetOrCreate(const Name: string): TSimpleCircuitBreaker;
    function TryGet(const Name: string; out Breaker: TSimpleCircuitBreaker): Boolean;
    procedure Clear;
    
    class function Instance: TSimpleBreakerRegistry;
    class destructor ClassDestroy;
  end;
  
  /// <summary>
  /// 网络弹性策略工厂 - 提供预配置的重试策略和断路器
  /// </summary>
  TNetworkResilience = class
  public
    /// <summary>获取 Syncthing API 的断路器</summary>
    class function GetSyncthingBreaker: TSimpleCircuitBreaker;
    
    /// <summary>获取 S3 存储的断路器</summary>
    class function GetS3Breaker: TSimpleCircuitBreaker;
    
    /// <summary>获取 OneDrive API 的断路器</summary>
    class function GetOneDriveBreaker: TSimpleCircuitBreaker;
    
    /// <summary>获取百度网盘 API 的断路器</summary>
    class function GetBaiduPanBreaker: TSimpleCircuitBreaker;
    
    /// <summary>获取阿里云盘 API 的断路器</summary>
    class function GetAliyunDriveBreaker: TSimpleCircuitBreaker;
    
    /// <summary>执行带重试的操作 (指数退避)</summary>
    class procedure ExecuteWithRetry(Proc: TProc; MaxRetries: Integer = 3;
      Breaker: TSimpleCircuitBreaker = nil);
    
    /// <summary>重置所有断路器状态</summary>
    class procedure ResetAllBreakers;
  end;

implementation

const
  // 断路器配置
  BREAKER_FAILURE_THRESHOLD = 5;     // 连续失败 5 次后开启断路器
  BREAKER_SUCCESS_THRESHOLD = 2;     // 半开状态下 2 次成功后关闭
  BREAKER_OPEN_DURATION_MS  = 30000; // 断路器开启后 30 秒后尝试半开

  // 重试配置
  RETRY_BASE_DELAY_MS = 500;         // 首次重试延迟 500ms
  RETRY_MAX_DELAY_MS  = 10000;       // 最大延迟 10 秒
  RETRY_MULTIPLIER    = 2.0;         // 指数退避倍数

{ TSimpleCircuitBreaker }

constructor TSimpleCircuitBreaker.Create(const AName: string);
begin
  inherited Create;
  FName := AName;
  FState := scsClosed;
  FFailureCount := 0;
  FSuccessCount := 0;
  FFailureThreshold := BREAKER_FAILURE_THRESHOLD;
  FSuccessThreshold := BREAKER_SUCCESS_THRESHOLD;
  FOpenDurationMs := BREAKER_OPEN_DURATION_MS;
  FLastStateChange := Now;
  FLock := TCriticalSection.Create;
end;

destructor TSimpleCircuitBreaker.Destroy;
begin
  FreeAndNil(FLock);
  inherited;
end;

procedure TSimpleCircuitBreaker.SetState(NewState: TSimpleCircuitState);
begin
  if FState <> NewState then
  begin
    FState := NewState;
    FLastStateChange := Now;
  end;
end;

procedure TSimpleCircuitBreaker.CheckHalfOpenTransition;
var
  ElapsedMs: Int64;
begin
  if FState = scsOpen then
  begin
    ElapsedMs := MilliSecondsBetween(Now, FLastStateChange);
    if ElapsedMs >= FOpenDurationMs then
    begin
      SetState(scsHalfOpen);
      FSuccessCount := 0;
    end;
  end;
end;

function TSimpleCircuitBreaker.AllowRequest: Boolean;
begin
  FLock.Enter;
  try
    CheckHalfOpenTransition;
    
    case FState of
      scsClosed:
        Result := True;
      scsOpen:
        Result := False;
      scsHalfOpen:
        Result := True;  // 允许探测请求
    else
      Result := False;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TSimpleCircuitBreaker.RecordSuccess;
begin
  FLock.Enter;
  try
    case FState of
      scsClosed:
        FFailureCount := 0;
      scsHalfOpen:
      begin
        Inc(FSuccessCount);
        if FSuccessCount >= FSuccessThreshold then
        begin
          SetState(scsClosed);
          FFailureCount := 0;
        end;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TSimpleCircuitBreaker.RecordFailure;
begin
  FLock.Enter;
  try
    case FState of
      scsClosed:
      begin
        Inc(FFailureCount);
        if FFailureCount >= FFailureThreshold then
          SetState(scsOpen);
      end;
      scsHalfOpen:
      begin
        SetState(scsOpen);
        FFailureCount := 0;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TSimpleCircuitBreaker.Reset;
begin
  FLock.Enter;
  try
    FState := scsClosed;
    FFailureCount := 0;
    FSuccessCount := 0;
    FLastStateChange := Now;
  finally
    FLock.Leave;
  end;
end;

{ TSimpleBreakerRegistry }

constructor TSimpleBreakerRegistry.Create;
begin
  inherited Create;
  FBreakers := TObjectDictionary<string, TSimpleCircuitBreaker>.Create([doOwnsValues]);
  FLock := TCriticalSection.Create;
end;

destructor TSimpleBreakerRegistry.Destroy;
begin
  FreeAndNil(FBreakers);
  FreeAndNil(FLock);
  inherited;
end;

function TSimpleBreakerRegistry.GetOrCreate(const Name: string): TSimpleCircuitBreaker;
begin
  FLock.Enter;
  try
    if not FBreakers.TryGetValue(Name, Result) then
    begin
      Result := TSimpleCircuitBreaker.Create(Name);
      FBreakers.Add(Name, Result);
    end;
  finally
    FLock.Leave;
  end;
end;

function TSimpleBreakerRegistry.TryGet(const Name: string; out Breaker: TSimpleCircuitBreaker): Boolean;
begin
  FLock.Enter;
  try
    Result := FBreakers.TryGetValue(Name, Breaker);
  finally
    FLock.Leave;
  end;
end;

procedure TSimpleBreakerRegistry.Clear;
begin
  FLock.Enter;
  try
    FBreakers.Clear;
  finally
    FLock.Leave;
  end;
end;

class function TSimpleBreakerRegistry.Instance: TSimpleBreakerRegistry;
begin
  if not Assigned(FInstance) then
    FInstance := TSimpleBreakerRegistry.Create;
  Result := FInstance;
end;

class destructor TSimpleBreakerRegistry.ClassDestroy;
begin
  FreeAndNil(FInstance);
end;

{ TNetworkResilience }

class function TNetworkResilience.GetSyncthingBreaker: TSimpleCircuitBreaker;
begin
  Result := TSimpleBreakerRegistry.Instance.GetOrCreate('syncthing');
end;

class function TNetworkResilience.GetS3Breaker: TSimpleCircuitBreaker;
begin
  Result := TSimpleBreakerRegistry.Instance.GetOrCreate('s3');
end;

class function TNetworkResilience.GetOneDriveBreaker: TSimpleCircuitBreaker;
begin
  Result := TSimpleBreakerRegistry.Instance.GetOrCreate('onedrive');
end;

class function TNetworkResilience.GetBaiduPanBreaker: TSimpleCircuitBreaker;
begin
  Result := TSimpleBreakerRegistry.Instance.GetOrCreate('baidupan');
end;

class function TNetworkResilience.GetAliyunDriveBreaker: TSimpleCircuitBreaker;
begin
  Result := TSimpleBreakerRegistry.Instance.GetOrCreate('aliyundrive');
end;

class procedure TNetworkResilience.ExecuteWithRetry(Proc: TProc; MaxRetries: Integer;
  Breaker: TSimpleCircuitBreaker);
var
  RetryCount: Integer;
  DelayMs: Integer;
  LastException: Exception;
  PrevException: Exception;
  Success: Boolean;
begin
  // 检查断路器
  if Assigned(Breaker) and not Breaker.AllowRequest then
    raise Exception.Create('Circuit breaker is open - service temporarily unavailable');
  
  LastException := nil;
  DelayMs := RETRY_BASE_DELAY_MS;
  Success := False;
  
  for RetryCount := 0 to MaxRetries do
  begin
    try
      Proc;
      Success := True;
      Break;
    except
      on E: Exception do
      begin
        // 释放之前的异常对象，避免内存泄漏
        PrevException := LastException;
        LastException := Exception(AcquireExceptionObject);
        if Assigned(PrevException) then
          PrevException.Free;
        
        if RetryCount < MaxRetries then
        begin
          Sleep(DelayMs);
          DelayMs := Round(DelayMs * RETRY_MULTIPLIER);
          if DelayMs > RETRY_MAX_DELAY_MS then
            DelayMs := RETRY_MAX_DELAY_MS;
        end;
      end;
    end;
  end;
  
  // 记录断路器结果
  if Assigned(Breaker) then
  begin
    if Success then
      Breaker.RecordSuccess
    else
      Breaker.RecordFailure;
  end;
  
  // 如果成功但有之前的异常对象，释放它
  if Success and Assigned(LastException) then
    LastException.Free
  // 如果失败，抛出最后一个异常（调用者负责释放）
  else if not Success and Assigned(LastException) then
    raise LastException;
end;

class procedure TNetworkResilience.ResetAllBreakers;
var
  Breaker: TSimpleCircuitBreaker;
begin
  if TSimpleBreakerRegistry.Instance.TryGet('syncthing', Breaker) then
    Breaker.Reset;
  if TSimpleBreakerRegistry.Instance.TryGet('s3', Breaker) then
    Breaker.Reset;
  if TSimpleBreakerRegistry.Instance.TryGet('onedrive', Breaker) then
    Breaker.Reset;
  if TSimpleBreakerRegistry.Instance.TryGet('baidupan', Breaker) then
    Breaker.Reset;
  if TSimpleBreakerRegistry.Instance.TryGet('aliyundrive', Breaker) then
    Breaker.Reset;
end;

end.
