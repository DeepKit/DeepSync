unit uExceptionHandler;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, Winapi.Windows, DeepBase.i18n;

type
  /// <summary>异常类别</summary>
  TExceptionCategory = (
    ecUnknown,        // 未知异常
    ecIO,             // I/O 异常（文件、网络）
    ecDatabase,       // 数据库异常
    ecNetwork,        // 网络连接异常
    ecSecurity,       // 安全相关异常
    ecConfiguration,  // 配置异常
    ecValidation,     // 验证异常
    ecSync,           // 同步逻辑异常
    ecPermission,     // 权限异常
    ecTimeout,        // 超时异常
    ecCancelled       // 用户取消
  );
  
  /// <summary>异常严重级别</summary>
  TExceptionSeverity = (
    esInfo,       // 信息级（可忽略）
    esWarning,    // 警告级（可继续）
    esError,      // 错误级（操作失败）
    esCritical,   // 严重级（需要用户干预）
    esFatal       // 致命级（程序无法继续）
  );
  
  /// <summary>异常处理结果</summary>
  TExceptionAction = (
    eaIgnore,     // 忽略继续
    eaRetry,      // 重试操作
    eaSkip,       // 跳过当前项
    eaAbort,      // 中止操作
    eaExit        // 退出程序
  );

  /// <summary>syncLocal 应用异常基类</summary>
  ESyncLocalException = class(Exception)
  private
    FCategory: TExceptionCategory;
    FSeverity: TExceptionSeverity;
    FErrorCode: Integer;
    FContext: string;
    FInnerException: Exception;
    FTimestamp: TDateTime;
  public
    constructor Create(const AMessage: string; ACategory: TExceptionCategory = ecUnknown;
      ASeverity: TExceptionSeverity = esError; AErrorCode: Integer = 0); overload;
    constructor Create(const AMessage, AContext: string; ACategory: TExceptionCategory;
      ASeverity: TExceptionSeverity = esError; AErrorCode: Integer = 0); overload;
    constructor CreateFmt(const AFormat: string; const AArgs: array of const;
      ACategory: TExceptionCategory = ecUnknown; ASeverity: TExceptionSeverity = esError);
      
    property Category: TExceptionCategory read FCategory;
    property Severity: TExceptionSeverity read FSeverity;
    property ErrorCode: Integer read FErrorCode;
    property Context: string read FContext;
    property InnerException: Exception read FInnerException write FInnerException;
    property Timestamp: TDateTime read FTimestamp;
    
    function GetCategoryName: string;
    function GetSeverityName: string;
    function GetFullMessage: string;
  end;
  
  // 具体异常类型
  EIOException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; AErrorCode: Integer = 0);
  end;
  
  EDatabaseException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; AErrorCode: Integer = 0);
  end;
  
  ENetworkException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; AErrorCode: Integer = 0);
  end;
  
  ESecurityException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; AErrorCode: Integer = 0);
  end;
  
  EConfigurationException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string);
  end;
  
  EValidationException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string);
  end;
  
  ESyncException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; ASeverity: TExceptionSeverity = esError);
  end;
  
  EPermissionException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string);
  end;
  
  ETimeoutException = class(ESyncLocalException)
  public
    constructor Create(const AMessage: string; ATimeoutMs: Integer);
  end;
  
  ECancelledException = class(ESyncLocalException)
  public
    // Default parameter must be a constant; use empty string and fill from i18n at runtime.
    constructor Create(const AMessage: string = '');
  end;

type
  TExceptionHandlerCallback = reference to procedure(E: Exception; var Action: TExceptionAction);
  
  /// <summary>全局异常处理器</summary>
  TExceptionHandler = class
  private
    class var FInstance: TExceptionHandler;
    class var FOnException: TExceptionHandlerCallback;
  private
    FLogExceptions: Boolean;
    FShowUserMessages: Boolean;
    FCollectStatistics: Boolean;
    FExceptionCount: Integer;
    FLastException: Exception;
    
    procedure DoLogException(E: Exception);
    function ClassifyException(E: Exception): TExceptionCategory;
  public
    constructor Create;
    
    class function Instance: TExceptionHandler;
    class procedure ReleaseInstance;
    
    /// <summary>处理异常</summary>
    function Handle(E: Exception; const AContext: string = ''): TExceptionAction;
    
    /// <summary>安全执行（捕获异常）</summary>
    function SafeExecute(const AProc: TProc; const AContext: string = ''): Boolean; overload;
    function SafeExecute<T>(const AFunc: TFunc<T>; const ADefault: T; const AContext: string = ''): T; overload;
    
    /// <summary>包装异常为 ESyncLocalException</summary>
    function Wrap(E: Exception; ACategory: TExceptionCategory; const AContext: string = ''): ESyncLocalException;
    
    /// <summary>获取用户友好的错误消息</summary>
    function GetUserMessage(E: Exception): string;
    
    /// <summary>判断是否可重试</summary>
    function IsRetryable(E: Exception): Boolean;
    
    /// <summary>获取建议的重试延迟（毫秒）</summary>
    function GetRetryDelay(E: Exception; AttemptNumber: Integer): Integer;
    
    property LogExceptions: Boolean read FLogExceptions write FLogExceptions;
    property ShowUserMessages: Boolean read FShowUserMessages write FShowUserMessages;
    property CollectStatistics: Boolean read FCollectStatistics write FCollectStatistics;
    property ExceptionCount: Integer read FExceptionCount;
    property LastException: Exception read FLastException;
    
    class property OnException: TExceptionHandlerCallback read FOnException write FOnException;
  end;

/// <summary>全局异常处理器快捷访问</summary>
function ExceptionHandler: TExceptionHandler;

/// <summary>安全执行过程</summary>
function SafeExecute(const AProc: TProc; const AContext: string = ''): Boolean;

implementation

uses
  System.Math, System.SyncObjs, uLogger, uI18nText;

const
  CategoryNames: array[TExceptionCategory] of string = (
    'Unknown', 'IO', 'Database', 'Network', 'Security',
    'Configuration', 'Validation', 'Sync', 'Permission', 'Timeout', 'Cancelled'
  );
  
  SeverityNames: array[TExceptionSeverity] of string = (
    'Info', 'Warning', 'Error', 'Critical', 'Fatal'
  );

{ ESyncLocalException }

constructor ESyncLocalException.Create(const AMessage: string; ACategory: TExceptionCategory;
  ASeverity: TExceptionSeverity; AErrorCode: Integer);
begin
  inherited Create(AMessage);
  FCategory := ACategory;
  FSeverity := ASeverity;
  FErrorCode := AErrorCode;
  FContext := '';
  FInnerException := nil;
  FTimestamp := Now;
end;

constructor ESyncLocalException.Create(const AMessage, AContext: string; ACategory: TExceptionCategory;
  ASeverity: TExceptionSeverity; AErrorCode: Integer);
begin
  Create(AMessage, ACategory, ASeverity, AErrorCode);
  FContext := AContext;
end;

constructor ESyncLocalException.CreateFmt(const AFormat: string; const AArgs: array of const;
  ACategory: TExceptionCategory; ASeverity: TExceptionSeverity);
begin
  Create(Format(AFormat, AArgs), ACategory, ASeverity);
end;

function ESyncLocalException.GetCategoryName: string;
begin
  Result := CategoryNames[FCategory];
end;

function ESyncLocalException.GetSeverityName: string;
begin
  Result := SeverityNames[FSeverity];
end;

function ESyncLocalException.GetFullMessage: string;
begin
  Result := Format('[%s][%s] %s', [GetSeverityName, GetCategoryName, Message]);
  if FContext <> '' then
    Result := Result + ' (Context: ' + FContext + ')';
  if FErrorCode <> 0 then
    Result := Result + Format(' (Code: %d)', [FErrorCode]);
  if Assigned(FInnerException) then
    Result := Result + ' -> ' + FInnerException.Message;
end;

{ EIOException }

constructor EIOException.Create(const AMessage: string; AErrorCode: Integer);
begin
  inherited Create(AMessage, ecIO, esError, AErrorCode);
end;

{ EDatabaseException }

constructor EDatabaseException.Create(const AMessage: string; AErrorCode: Integer);
begin
  inherited Create(AMessage, ecDatabase, esError, AErrorCode);
end;

{ ENetworkException }

constructor ENetworkException.Create(const AMessage: string; AErrorCode: Integer);
begin
  inherited Create(AMessage, ecNetwork, esError, AErrorCode);
end;

{ ESecurityException }

constructor ESecurityException.Create(const AMessage: string; AErrorCode: Integer);
begin
  inherited Create(AMessage, ecSecurity, esCritical, AErrorCode);
end;

{ EConfigurationException }

constructor EConfigurationException.Create(const AMessage: string);
begin
  inherited Create(AMessage, ecConfiguration, esError);
end;

{ EValidationException }

constructor EValidationException.Create(const AMessage: string);
begin
  inherited Create(AMessage, ecValidation, esWarning);
end;

{ ESyncException }

constructor ESyncException.Create(const AMessage: string; ASeverity: TExceptionSeverity);
begin
  inherited Create(AMessage, ecSync, ASeverity);
end;

{ EPermissionException }

constructor EPermissionException.Create(const AMessage: string);
begin
  inherited Create(AMessage, ecPermission, esError, ERROR_ACCESS_DENIED);
end;

{ ETimeoutException }

constructor ETimeoutException.Create(const AMessage: string; ATimeoutMs: Integer);
begin
  inherited Create(AMessage + Format(' (Timeout: %dms)', [ATimeoutMs]), ecTimeout, esError);
end;

{ ECancelledException }

constructor ECancelledException.Create(const AMessage: string);
var
  Msg: string;
begin
  Msg := AMessage;
  if Msg = '' then
    Msg := Tr('Exception.Cancelled', '操作已取消');

  inherited Create(Msg, ecCancelled, esInfo);
end;

{ TExceptionHandler }

constructor TExceptionHandler.Create;
begin
  inherited Create;
  FLogExceptions := True;
  FShowUserMessages := True;
  FCollectStatistics := True;
  FExceptionCount := 0;
  FLastException := nil;
end;

class function TExceptionHandler.Instance: TExceptionHandler;
var
  NewInstance: TExceptionHandler;
begin
  // 使用原子操作确保线程安全
  if not Assigned(FInstance) then
  begin
    NewInstance := TExceptionHandler.Create;
    if TInterlocked.CompareExchange(Pointer(FInstance), Pointer(NewInstance), nil) <> nil then
      NewInstance.Free;  // 另一个线程已创建实例，释放我们创建的
  end;
  Result := FInstance;
end;

class procedure TExceptionHandler.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

function TExceptionHandler.ClassifyException(E: Exception): TExceptionCategory;
begin
  if E is ESyncLocalException then
    Exit(ESyncLocalException(E).Category);
    
  // 根据异常类型和消息分类
  if E is EInOutError then
    Exit(ecIO);
  if E is EAccessViolation then
    Exit(ecSecurity);
  if E is EAbort then
    Exit(ecCancelled);
    
  // 根据消息关键字分类
  var Msg := E.Message.ToLower;
  if Msg.Contains('network') or Msg.Contains('connection') or Msg.Contains('socket') then
    Exit(ecNetwork);
  if Msg.Contains('database') or Msg.Contains('sql') or Msg.Contains('query') then
    Exit(ecDatabase);
  if Msg.Contains('access') or Msg.Contains('permission') or Msg.Contains('denied') then
    Exit(ecPermission);
  if Msg.Contains('timeout') or Msg.Contains('timed out') then
    Exit(ecTimeout);
  if Msg.Contains('file') or Msg.Contains('path') or Msg.Contains('directory') then
    Exit(ecIO);
    
  Result := ecUnknown;
end;

procedure TExceptionHandler.DoLogException(E: Exception);
var
  Category: TExceptionCategory;
  LogLevel: TLogLevel;
begin
  if not FLogExceptions then Exit;
  
  Category := ClassifyException(E);
  
  // 确定日志级别
  if E is ESyncLocalException then
  begin
    case ESyncLocalException(E).Severity of
      esInfo: LogLevel := llInfo;
      esWarning: LogLevel := llWarning;
      esError, esCritical, esFatal: LogLevel := llError;
    else
      LogLevel := llError;
    end;
  end
  else
    LogLevel := llError;
  
  // 记录日志
  case LogLevel of
    llInfo: Logger.LogInfo('Exception', GetUserMessage(E));
    llWarning: Logger.LogWarning('Exception', GetUserMessage(E));
    llError: Logger.LogError('Exception', GetUserMessage(E));
  end;
end;

function TExceptionHandler.Handle(E: Exception; const AContext: string): TExceptionAction;
begin
  Result := eaAbort;
  
  // 更新统计
  if FCollectStatistics then
  begin
    Inc(FExceptionCount);
    FLastException := E;
  end;
  
  // 记录日志
  DoLogException(E);
  
  // 调用回调
  if Assigned(FOnException) then
    FOnException(E, Result);
    
  // 根据异常类型确定默认操作
  if Result = eaAbort then
  begin
    if E is ECancelledException then
      Result := eaAbort
    else if IsRetryable(E) then
      Result := eaRetry
    else if E is EValidationException then
      Result := eaSkip
    else if E is ESyncLocalException then
    begin
      case ESyncLocalException(E).Severity of
        esInfo, esWarning: Result := eaIgnore;
        esError: Result := eaAbort;
        esCritical, esFatal: Result := eaExit;
      end;
    end;
  end;
end;

function TExceptionHandler.SafeExecute(const AProc: TProc; const AContext: string): Boolean;
begin
  Result := False;
  try
    AProc();
    Result := True;
  except
    on E: Exception do
      Handle(E, AContext);
  end;
end;

function TExceptionHandler.SafeExecute<T>(const AFunc: TFunc<T>; const ADefault: T;
  const AContext: string): T;
begin
  Result := ADefault;
  try
    Result := AFunc();
  except
    on E: Exception do
      Handle(E, AContext);
  end;
end;

function TExceptionHandler.Wrap(E: Exception; ACategory: TExceptionCategory;
  const AContext: string): ESyncLocalException;
begin
  if E is ESyncLocalException then
    Result := ESyncLocalException(E)
  else
  begin
    Result := ESyncLocalException.Create(E.Message, AContext, ACategory);
    Result.InnerException := E;
  end;
end;

function TExceptionHandler.GetUserMessage(E: Exception): string;
begin
  if E is ESyncLocalException then
    Result := ESyncLocalException(E).GetFullMessage
  else
    Result := E.ClassName + ': ' + E.Message;
end;

function TExceptionHandler.IsRetryable(E: Exception): Boolean;
var
  Category: TExceptionCategory;
begin
  Category := ClassifyException(E);
  Result := Category in [ecIO, ecNetwork, ecTimeout, ecDatabase];
  
  // 特定错误码不可重试
  if E is ESyncLocalException then
  begin
    case ESyncLocalException(E).ErrorCode of
      ERROR_ACCESS_DENIED,
      ERROR_FILE_NOT_FOUND,
      ERROR_PATH_NOT_FOUND,
      ERROR_INVALID_PARAMETER:
        Result := False;
    end;
  end;
end;

function TExceptionHandler.GetRetryDelay(E: Exception; AttemptNumber: Integer): Integer;
var
  BaseDelay: Integer;
begin
  // 指数退避策略
  case ClassifyException(E) of
    ecNetwork: BaseDelay := 5000;   // 网络异常 5 秒起
    ecTimeout: BaseDelay := 10000;  // 超时异常 10 秒起
    ecIO: BaseDelay := 2000;        // IO 异常 2 秒起
    ecDatabase: BaseDelay := 1000;  // 数据库异常 1 秒起
  else
    BaseDelay := 3000;
  end;
  
  // 指数退避，最大 60 秒
  Result := Min(BaseDelay * (1 shl (AttemptNumber - 1)), 60000);
end;

{ 全局函数 }

function ExceptionHandler: TExceptionHandler;
begin
  Result := TExceptionHandler.Instance;
end;

function SafeExecute(const AProc: TProc; const AContext: string): Boolean;
begin
  Result := TExceptionHandler.Instance.SafeExecute(AProc, AContext);
end;

initialization

finalization
  TExceptionHandler.ReleaseInstance;

end.
