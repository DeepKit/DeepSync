unit uSentryClient;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Net.HttpClient,
  System.SyncObjs, Winapi.Windows,
  uLogger;

type
  /// <summary>
  /// Sentry 客户端配置
  /// </summary>
  TSentryConfig = record
    DSN: string;              // Sentry DSN (Data Source Name)
    Environment: string;      // 环境 (production, staging, development)
    Release: string;          // 版本号
    SampleRate: Double;       // 采样率 (0.0 - 1.0)
    EnableAutoCapture: Boolean; // 自动捕获未处理异常
    MaxQueueSize: Integer;    // 最大队列大小
  end;

  /// <summary>
  /// Sentry 事件级别
  /// </summary>
  TSentryLevel = (
    slDebug,
    slInfo,
    slWarning,
    slError,
    slFatal
  );

  /// <summary>
  /// Sentry 客户端 - 崩溃报告集成
  /// </summary>
  TSentryClient = class
  private
    FConfig: TSentryConfig;
    FEnabled: Boolean;
    FClient: THTTPClient;
    FQueue: TThreadList;
    FQueueLock: TCriticalSection;
    FWorkerThread: TThread;
    FIsShuttingDown: Boolean;

    procedure DoCaptureException(E: Exception; const AContext: string = '');
    function BuildSentryEvent(E: Exception; const AContext: string): TJSONObject;
    function LevelToString(ALevel: TSentryLevel): string;
    procedure SendEvent(const EventJson: TJSONObject);
    procedure ProcessQueue;
    class function GetDefaultConfig: TSentryConfig; static;
  public
    constructor Create(const AConfig: TSentryConfig);
    destructor Destroy; override;

    /// <summary>
    /// 初始化 Sentry 客户端
    /// </summary>
    procedure Initialize;

    /// <summary>
    /// 捕获异常
    /// </summary>
    procedure CaptureException(E: Exception; const AContext: string = ''); overload;

    /// <summary>
    /// 捕获消息
    /// </summary>
    procedure CaptureMessage(const AMessage: string; ALevel: TSentryLevel = slInfo);

    /// <summary>
    /// 捕获自定义数据
    /// </summary>
    procedure CaptureBreadcrumb(const ACategory, AMessage: string;
      ALevel: TSentryLevel = slInfo);

    /// <summary>
    /// 设置用户信息
    /// </summary>
    procedure SetUser(const AUserId, AEmail: string);

    /// <summary>
    /// 添加标签
    /// </summary>
    procedure SetTag(const AKey, AValue: string);

    /// <summary>
    /// 添加额外数据
    /// </summary>
    procedure SetExtra(const AKey, AValue: string);

    /// <summary>
    /// 刷新队列 (在程序退出前调用)
    /// </summary>
    procedure Flush;

    /// <summary>
    /// 启用/禁用
    /// </summary>
    property Enabled: Boolean read FEnabled write FEnabled;
    property Config: TSentryConfig read FConfig;
  end;

  /// <summary>
  /// 全局 Sentry 客户端
  /// </summary>
  function SentryClient: TSentryClient;

  /// <summary>
  /// 初始化 Sentry (从配置读取 DSN)
  /// </summary>
  procedure InitSentry(const ADSN: string; const AEnvironment: string = 'production';
    const ARelease: string = '');

  /// <summary>
  /// 关闭并释放 Sentry
  /// </summary>
  procedure CloseSentry;

  /// <summary>
  /// 读取当前 EXE 的文件版本资源（x.y.z.w）。版本资源是崩溃归因的唯一凭据，
  /// 放接口区以便启动链路复用。
  /// </summary>
  function GetExecutableVersion: string;

implementation

uses
  System.Math, System.TimeSpan,
  DeepBase.Config;

function GetExecutableVersion: string;
var
  Handle: DWORD;
  VersionSize: DWORD;
  VersionData: TBytes;
  FixedInfo: PVSFixedFileInfo;
  FixedInfoSize: UINT;
begin
  Result := '';

  VersionSize := GetFileVersionInfoSize(PChar(ParamStr(0)), Handle);
  if VersionSize = 0 then
    Exit;

  SetLength(VersionData, VersionSize);
  if not GetFileVersionInfo(PChar(ParamStr(0)), Handle, VersionSize, @VersionData[0]) then
    Exit;

  if not VerQueryValue(@VersionData[0], '\', Pointer(FixedInfo), FixedInfoSize) then
    Exit;

  if (FixedInfo = nil) or (FixedInfoSize < SizeOf(TVSFixedFileInfo)) then
    Exit;

  Result := Format('%d.%d.%d.%d', [
    HiWord(FixedInfo.dwFileVersionMS),
    LoWord(FixedInfo.dwFileVersionMS),
    HiWord(FixedInfo.dwFileVersionLS),
    LoWord(FixedInfo.dwFileVersionLS)
  ]);
end;

var
  FSentryInstance: TSentryClient;

{ TSentryClient }

constructor TSentryClient.Create(const AConfig: TSentryConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FEnabled := False;
  FClient := THTTPClient.Create;
  FClient.UserAgent := 'DeepSync-Sentry/1.0';
  // Note: THTTPClient 没有 Timeout 属性，使用默认超时
  FQueue := TThreadList.Create;
  FQueueLock := TCriticalSection.Create;
  FIsShuttingDown := False;
end;

destructor TSentryClient.Destroy;
begin
  FIsShuttingDown := True;
  Flush;
  FWorkerThread.Free;
  FQueueLock.Free;
  FQueue.Free;
  FClient.Free;
  inherited Destroy;
end;

procedure TSentryClient.Initialize;
begin
  if GetConfigBool('Network.AirGappedMode', False) then
  begin
    Logger.LogInfo('Sentry', 'Air-gapped mode, Sentry disabled');
    Exit;
  end;

  if FConfig.DSN = '' then
  begin
    Logger.LogWarning('Sentry', 'DSN not configured, Sentry disabled');
    Exit;
  end;

  FEnabled := True;
  Logger.LogInfo('Sentry', Format('Sentry initialized: env=%s, release=%s',
    [FConfig.Environment, FConfig.Release]));

  // 注册全局异常处理 (需要在主应用程序中手动调用)
  // 示例: Application.OnException := SentryClient.DoCaptureException;
  // 由于 uSentryClient 是独立模块，这里不直接依赖 Application
end;

procedure TSentryClient.DoCaptureException(E: Exception; const AContext: string);
begin
  if FEnabled and not FIsShuttingDown then
    CaptureException(E, AContext);
end;

procedure TSentryClient.CaptureException(E: Exception; const AContext: string);
var
  EventJson: TJSONObject;
begin
  if not FEnabled or FIsShuttingDown then Exit;

  // 采样检查
  if (FConfig.SampleRate < 1.0) and (Random > FConfig.SampleRate) then
  begin
    Logger.LogDebug('Sentry', 'Event dropped due to sampling');
    Exit;
  end;

  try
    EventJson := BuildSentryEvent(E, AContext);
    try
      // 加入队列异步发送
      FQueueLock.Enter;
      try
        var List := FQueue.LockList;
        try
          if List.Count < FConfig.MaxQueueSize then
            List.Add(EventJson)
          else
          begin
            Logger.LogWarning('Sentry', 'Queue full, dropping event');
            EventJson.Free;
          end;
        finally
          FQueue.UnlockList;
        end;
      finally
        FQueueLock.Leave;
      end;
    except
      EventJson.Free;
      raise;
    end;
  except
    on Err: Exception do
      Logger.LogError('Sentry', 'Failed to capture exception: ' + Err.Message);
  end;
end;

procedure TSentryClient.CaptureMessage(const AMessage: string; ALevel: TSentryLevel);
var
  EventJson: TJSONObject;
begin
  if not FEnabled or FIsShuttingDown then Exit;

  try
    EventJson := TJSONObject.Create;
    EventJson.AddPair('event_id', TJSONNull.Create); // 将由后端生成
    EventJson.AddPair('timestamp', FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz"Z"', Now));
    EventJson.AddPair('level', LevelToString(ALevel));
    EventJson.AddPair('message', AMessage);

    // 添加 platform
    EventJson.AddPair('platform', 'other');

    // 添加 sdk
    var SDK := TJSONObject.Create;
    SDK.AddPair('name', 'deepsync-sentry');
    SDK.AddPair('version', '1.0.0');
    EventJson.AddPair('sdk', SDK);

    SendEvent(EventJson);
  except
    on Err: Exception do
      Logger.LogError('Sentry', 'Failed to capture message: ' + Err.Message);
  end;
end;

procedure TSentryClient.CaptureBreadcrumb(const ACategory, AMessage: string;
  ALevel: TSentryLevel);
begin
  // 面包屑功能可以扩展
  // 当前简化实现
  Logger.LogDebug('Sentry.Breadcrumb', Format('[%s] %s', [ACategory, AMessage]));
end;

procedure TSentryClient.SetUser(const AUserId, AEmail: string);
begin
  // 用户信息可以存储在 ThreadLocal 或 Extra 中
  // 简化实现
end;

procedure TSentryClient.SetTag(const AKey, AValue: string);
begin
  // 标签可以存储在 Extra 中
  // 简化实现
end;

procedure TSentryClient.SetExtra(const AKey, AValue: string);
begin
  // 额外数据可以存储在 Extra 中
  // 简化实现
end;

procedure TSentryClient.Flush;
begin
  ProcessQueue;
end;

function TSentryClient.BuildSentryEvent(E: Exception; const AContext: string): TJSONObject;
var
  ExceptionObj: TJSONObject;
  ExceptionValues: TJSONArray;
  Stacktrace: TJSONArray;
  DeviceObj: TJSONObject;
  OSObj: TJSONObject;
  AppObj: TJSONObject;
  Contexts: TJSONObject;
begin
  Result := TJSONObject.Create;

  // event_id
  Result.AddPair('event_id', TJSONNull.Create);

  // timestamp
  Result.AddPair('timestamp', FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz"Z"', Now));

  // level - default to error for all exceptions
  Result.AddPair('level', 'error');

  // message
  Result.AddPair('message', E.Message);

  // platform
  Result.AddPair('platform', 'other');

  // logger
  Result.AddPair('logger', 'DeepSync');

  // exception
  ExceptionValues := TJSONArray.Create;
  ExceptionObj := TJSONObject.Create;

  ExceptionObj.AddPair('type', E.ClassName);
  ExceptionObj.AddPair('value', E.Message);

  // 简化 stacktrace (Delphi 需要额外处理)
  Stacktrace := TJSONArray.Create;
  ExceptionObj.AddPair('stacktrace', Stacktrace);

  ExceptionValues.Add(ExceptionObj);
  Result.AddPair('exception', ExceptionValues);

  // 额外上下文
  if AContext <> '' then
  begin
    Contexts := TJSONObject.Create;
    Contexts.AddPair('extra', TJSONObject.Create.AddPair('context', AContext));
    Result.AddPair('contexts', Contexts);
  end;

  // 环境信息
  DeviceObj := TJSONObject.Create;
  
  // 获取计算机名
  var ComputerName: array[0..MAX_COMPUTERNAME_LENGTH] of WideChar;
  var Size: DWORD := MAX_COMPUTERNAME_LENGTH + 1;
  if Winapi.Windows.GetComputerNameW(ComputerName, Size) then
    DeviceObj.AddPair('hostname', ComputerName)
  else
    DeviceObj.AddPair('hostname', 'unknown');
    
  DeviceObj.AddPair('arch', 'x64');

  OSObj := TJSONObject.Create;
  OSObj.AddPair('name', 'Windows');
  
  // 获取 Windows 版本
  var OSVersionInfo: TOSVersionInfo;
  OSVersionInfo.dwOSVersionInfoSize := SizeOf(TOSVersionInfo);
  if Winapi.Windows.GetVersionEx(OSVersionInfo) then
    OSObj.AddPair('version', Format('%d.%d.%d', [OSVersionInfo.dwMajorVersion, OSVersionInfo.dwMinorVersion, OSVersionInfo.dwBuildNumber]))
  else
    OSObj.AddPair('version', 'unknown');
    
  DeviceObj.AddPair('os', OSObj);

  AppObj := TJSONObject.Create;
  AppObj.AddPair('app_start_time', FormatDateTime('yyyy-mm-dd"T"hh:nn:ss"Z"', Now));
  AppObj.AddPair('app_version', FConfig.Release);
  DeviceObj.AddPair('app', AppObj);

  Result.AddPair('device', DeviceObj);

  // tags
  var Tags := TJSONObject.Create;
  Tags.AddPair('environment', FConfig.Environment);
  Tags.AddPair('release', FConfig.Release);
  Result.AddPair('tags', Tags);

  // sdk
  var SDK := TJSONObject.Create;
  SDK.AddPair('name', 'deepsync-sentry');
  SDK.AddPair('version', '1.0.0');
  Result.AddPair('sdk', SDK);
end;

function TSentryClient.LevelToString(ALevel: TSentryLevel): string;
begin
  case ALevel of
    slDebug: Result := 'debug';
    slInfo: Result := 'info';
    slWarning: Result := 'warning';
    slError: Result := 'error';
    slFatal: Result := 'fatal';
  else
    Result := 'error';
  end;
end;

procedure TSentryClient.SendEvent(const EventJson: TJSONObject);
var
  Response: IHTTPResponse;
  Url: string;
begin
  if (FConfig.DSN = '') or GetConfigBool('Network.AirGappedMode', False) then
    Exit;

  try
    // 从 DSN 提取 URL
    // DSN 格式: https://[PUBLIC_KEY]@sentry.io/[PROJECT_ID]
    Url := FConfig.DSN;
    if Url.StartsWith('https://') then
    begin
      // 替换为 API URL
      var idx := Url.LastIndexOf('@sentry.io/');
      if idx > 0 then
        Url := 'https://sentry.io/api/0/projects/' + Url.Substring(idx + 11) + '/events/';
    end;

    // 使用 THTTPClient.Post 方法
    Response := FClient.Post(Url, TStringStream.Create(EventJson.ToJSON, TEncoding.UTF8, True));
    try
      if Response.StatusCode in [200, 201] then
        Logger.LogDebug('Sentry', 'Event sent successfully')
      else if Response.StatusCode = 429 then
        Logger.LogWarning('Sentry', 'Rate limited')
      else
        Logger.LogWarning('Sentry', Format('Failed to send event: %d %s',
          [Response.StatusCode, Response.StatusText]));
    finally
      // IHTTPResponse 是接口，由引用计数管理
    end;
  except
    on Err: Exception do
    begin
      // 网络错误静默处理，避免死循环
      Logger.LogDebug('Sentry', 'Network error: ' + Err.Message);
    end;
  end;
end;

procedure TSentryClient.ProcessQueue;
var
  List: TList;
  EventJson: TJSONObject;
begin
  FQueueLock.Enter;
  try
    List := FQueue.LockList;
    try
      while List.Count > 0 do
      begin
        EventJson := TJSONObject(List[0]);
        List.Delete(0);
        try
          SendEvent(EventJson);
        finally
          EventJson.Free;
        end;
      end;
    finally
      FQueue.UnlockList;
    end;
  finally
    FQueueLock.Leave;
  end;
end;

class function TSentryClient.GetDefaultConfig: TSentryConfig;
begin
  Result.DSN := '';
  Result.Environment := 'production';
  Result.Release := '1.0.0';
  Result.SampleRate := 1.0;
  Result.EnableAutoCapture := True;
  Result.MaxQueueSize := 100;
end;

{ Global Functions }

function SentryClient: TSentryClient;
begin
  Result := FSentryInstance;
end;

procedure InitSentry(const ADSN: string; const AEnvironment: string;
  const ARelease: string);
var
  Config: TSentryConfig;
  DetectedRelease: string;
begin
  if FSentryInstance <> nil then
  begin
    Logger.LogWarning('Sentry', 'Already initialized');
    Exit;
  end;

  Config := TSentryClient.GetDefaultConfig;
  Config.DSN := ADSN;
  Config.Environment := AEnvironment;
  if ARelease <> '' then
    Config.Release := ARelease
  else
  begin
    DetectedRelease := GetExecutableVersion;
    if DetectedRelease <> '' then
      Config.Release := DetectedRelease
    else
      Config.Release := '1.1.1-dev';
  end;

  FSentryInstance := TSentryClient.Create(Config);
  FSentryInstance.Initialize;
end;

procedure CloseSentry;
begin
  if FSentryInstance <> nil then
  begin
    FSentryInstance.Flush;
    FSentryInstance.Free;
    FSentryInstance := nil;
  end;
end;

initialization
  Randomize;

finalization
  CloseSentry;

end.
