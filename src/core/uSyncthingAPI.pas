unit uSyncthingAPI;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Net.HttpClient,
  System.Net.URLClient, System.Generics.Collections, System.SyncObjs,
  Xml.XMLIntf, Xml.XMLDom, Xml.OmniXmlDom, Winapi.Winsock2,
  uSyncthingModels, uAsyncLifetime, uAtomicWrite;

type
  TSyncthingAPIError = class(Exception);
  
  TOnSyncthingEvent = procedure(Sender: TObject; const AEvent: TSTEvent) of object;
  TOnSyncthingError = procedure(Sender: TObject; const AError: string) of object;
  TOnSyncthingConnected = procedure(Sender: TObject) of object;
  
  TSyncthingAPI = class
  private
    FBaseURL: string;
    FApiKey: string;
    FConfigPath: string;
    FHttpClient: THTTPClient;
    // 串行化 FHttpClient 的访问：THTTPClient 非线程安全，而暖机/快照/IPC 三线程并发调用
    FHttpLock: TCriticalSection;
    // 端口上的实例已拒绝过我们的 API key（极可能是别人的 Syncthing 占着地址）。
    // 置位后不再向该实例发任何请求，避免 key 外泄与反复触发崩溃路径。
    FRejectedByInstance: Boolean;
    FConnected: Boolean;
    FSystemStatus: TSTSystemStatus;
    FDevices: TObjectList<TSTDevice>;
    FFolders: TObjectList<TSTFolder>;
    FEventThread: TThread;
    FLastEventID: Int64;
    FAutoStartEventListener: Boolean;
    FLock: TCriticalSection;
    FMaxRetries: Integer;
    FRetryDelayMs: Integer;
    FLastError: string;
    FConnectionAttempts: Integer;
    FDispatchCallbacksOnMainThread: Boolean;
    // Syncthing CSRF 防护：GET 响应的 Set-Cookie 携带 X-CSRF-Token，
    // 后续 POST/PUT/DELETE 必须附带同名 header，否则写操作被服务端拒绝。
    FCSRFToken: string;

    // 事件
    FOnEvent: TOnSyncthingEvent;
    FOnError: TOnSyncthingError;
    FOnConnected: TOnSyncthingConnected;
    
    procedure SetAutoStartEventListener(const Value: Boolean);
    procedure SetOnEvent(const Value: TOnSyncthingEvent);
    procedure SetOnError(const Value: TOnSyncthingError);
    procedure UpdateEventListenerState;
    function DoRequest(const AMethod, APath: string; const ABody: string = ''): string;
    function DoRequestWithRetry(const AMethod, APath: string; const ABody: string = ''): string;
    function DoPost(const APath: string; const ABody: string = ''): string;
    function DoPut(const APath: string; const ABody: string): string;
    function DoDelete(const APath: string): string;
    procedure StartEventListener;
    procedure StopEventListener;
    function GetConfigDirectories: TArray<string>;
    function TryLoadApiKeyFromConfigDir(const AConfigDir: string; out AApiKey: string): Boolean;
    function TryLoadRuntimeConfigFromConfigDir(const AConfigDir: string;
      out AApiKey, ABaseURL: string): Boolean;
    function NormalizeGuiAddress(const ARawAddress: string; AUseTls: Boolean): string;
    function TryAdoptRunningConfiguration: Boolean;
    function GetConfigFilePath: string;
    function LoadConfigXml(out ADoc: IXMLDocument): Boolean;
    function SaveConfigXml(const ADoc: IXMLDocument): Boolean;
    function GetNodeAttr(const ANode: IXMLNode; const AAttrName: string; const ADefault: string = ''): string;
    procedure LoadFoldersFromConfigXml(const ADoc: IXMLDocument);
    procedure LoadDevicesFromConfigXml(const ADoc: IXMLDocument);
    function FindFolderNode(const ARoot: IXMLNode; const AFolderID: string): IXMLNode;
    procedure ClearChildNodesByName(const ANode: IXMLNode; const AChildName: string);
    class procedure SanitizeDeviceAddressNodes(const ARoot: IXMLNode);
    procedure ApplyFolderToNode(const AFolderNode: IXMLNode; const AFolder: TSTFolder);
    function AddFolderViaConfigXml(const AFolder: TSTFolder): Boolean;
    function RemoveFolderViaConfigXml(const AFolderID: string): Boolean;
    function UpdateFolderViaConfigXml(const AFolder: TSTFolder): Boolean;
    function SetFolderPausedViaConfigXml(const AFolderID: string; const APaused: Boolean): Boolean;
    class procedure SetXmlText(const ANode: IXMLNode; const AName, AValue: string);
  public
    class function IsPrivateEndpoint(const AValue: string;
      const ASchemes: array of string): Boolean; static;
    class function IsPrivateHost(const AHost: string): Boolean; static;
    /// <summary>Air-Gap 设备地址策略：dynamic 或私网 tcp/quic 字面量，其余（含 relay 锚点）一律丢弃。</summary>
    class function IsAllowedDeviceAddress(const AAddress: string): Boolean; static;
    /// <summary>按 IsAllowedDeviceAddress 过滤设备地址；全部被丢弃时回填 dynamic。</summary>
    class function SanitizeDeviceAddressList(
      const AAddresses: TArray<string>): TArray<string>; static;
    function DoGet(const APath: string): string;
    constructor Create(const ABaseURL: string = 'http://127.0.0.1:8384'; const AApiKey: string = '');
    destructor Destroy; override;
    
    // 连接管理
    function Connect: Boolean;
    procedure Disconnect;
    function IsRunning: Boolean;
    function LoadApiKey: Boolean;
    
    // 系统 API
    function GetSystemStatus: TSTSystemStatus;
    function GetSystemVersion: string;
    function Restart: Boolean;
    function Shutdown: Boolean;
    
    // 配置 API
    function GetConfig: TJSONObject;
    function EnsureAirGappedOptions: Boolean;
    class function IsPrivateDiscoveryServer(const AValue: string): Boolean; static;
    class function IsPrivateRelayAddress(const AValue: string): Boolean; static;
    function GetDevices: TObjectList<TSTDevice>;
    function GetFolders: TObjectList<TSTFolder>;
    function AddDevice(const ADevice: TSTDevice): Boolean;
    function RemoveDevice(const ADeviceID: string): Boolean;
    function AddFolder(const AFolder: TSTFolder): Boolean;
    function RemoveFolder(const AFolderID: string): Boolean;
    function UpdateFolder(const AFolder: TSTFolder): Boolean;
    
    /// <summary>更新已存在设备的名称（同步到 Syncthing 配置 / config.xml）。</summary>
    function UpdateDeviceName(const ADeviceID, ANewName: string): Boolean;
    
    // 状态 API
    function GetFolderStatus(const AFolderID: string): TSTFolderStatus;
    function GetConnectionStatus(const ADeviceID: string): TJSONObject;
    function GetCompletion(const ADeviceID, AFolderID: string): Double;
    
    // 操作 API
    function ScanFolder(const AFolderID: string): Boolean;
    function PauseDevice(const ADeviceID: string): Boolean;
    function ResumeDevice(const ADeviceID: string): Boolean;
    function PauseFolder(const AFolderID: string): Boolean;
    function ResumeFolder(const AFolderID: string): Boolean;
    
    // 属性。BaseURL/ApiKey/ConfigPath 的读写都走加锁的 getter/setter：
    // 暖机线程会写（WarmupSyncthing / LoadApiKey / TryAdoptRunningConfiguration），
    // 快照线程与 IPC 线程会读，无锁并发读写 UnicodeString 会破坏引用计数。
    function GetBaseURL: string;
    procedure SetBaseURL(const AValue: string);
    function GetApiKey: string;
    procedure SetApiKey(const AValue: string);
    function GetConfigPathSync: string;
    procedure SetConfigPath(const AValue: string);
    property BaseURL: string read GetBaseURL write SetBaseURL;
    property ApiKey: string read GetApiKey write SetApiKey;
    property ConfigPath: string read GetConfigPathSync write SetConfigPath;
    property Connected: Boolean read FConnected;
    property SystemStatus: TSTSystemStatus read FSystemStatus;
    property Devices: TObjectList<TSTDevice> read FDevices;
    property Folders: TObjectList<TSTFolder> read FFolders;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property RetryDelayMs: Integer read FRetryDelayMs write FRetryDelayMs;
    property LastError: string read FLastError;
    property ConnectionAttempts: Integer read FConnectionAttempts;
    property DispatchCallbacksOnMainThread: Boolean read FDispatchCallbacksOnMainThread write FDispatchCallbacksOnMainThread;
    property AutoStartEventListener: Boolean read FAutoStartEventListener write SetAutoStartEventListener;
    
    // 事件
    property OnEvent: TOnSyncthingEvent read FOnEvent write SetOnEvent;
    property OnError: TOnSyncthingError read FOnError write SetOnError;
    property OnConnected: TOnSyncthingConnected read FOnConnected write FOnConnected;
  end;

implementation

uses
  System.IOUtils, System.NetEncoding, System.Variants, Xml.XMLDoc,
  DeepBase.Config, DeepBase.i18n, uNetworkResilience, uStoragePaths, uI18nText;

function InetPtonW(Family: Integer; AddressString: PWideChar;
  AddressBuffer: Pointer): Integer; stdcall;
  external 'ws2_32.dll';

const
  EVENT_POLL_INTERVAL_MS = 250;
  EVENT_REQUEST_TIMEOUT_MS = 1000;
  EVENT_STOP_WAIT_MS = 1500;

type
  TSyncthingEventListenerThread = class(TThread)
  private
    FBaseURL: string;
    FApiKey: string;
    FLock: TCriticalSection;
    FActiveRequest: IHTTPRequest;
    FOnEvent: TOnSyncthingEvent;
    FOnError: TOnSyncthingError;
    FSender: TObject;
    FLastEventID: Int64;
    FDispatchOnMainThread: Boolean;
    // WO-003 R2: 线程停止后队列里仍可能留有已投递的回调。闸门让它们在接收方销毁时
    // 直接跳过，载荷版本保证事件对象无论闸门是否放行都被释放。
    FAsyncLifetime: IAsyncLifetime;
    function DoEventGet(const APath: string): string;
    procedure ProcessEvents(const AEventsJson: string);
    procedure QueueError(const AError: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const ABaseURL, AApiKey: string; AStartEventID: Int64;
      ASender: TObject; const AOnEvent: TOnSyncthingEvent; const AOnError: TOnSyncthingError;
      ADispatchOnMainThread: Boolean);
    destructor Destroy; override;
    procedure RequestStop;
    procedure DetachCallbacks;
    procedure UpdateCallbacks(ASender: TObject; const AOnEvent: TOnSyncthingEvent;
      const AOnError: TOnSyncthingError; ADispatchOnMainThread: Boolean);
    property LastEventID: Int64 read FLastEventID;
  end;

function LooksLikeConfigXmlPath(const APath: string): Boolean;
begin
  Result := SameText(ExtractFileName(Trim(APath)), 'config.xml');
end;

function WaitForEventThreadToStop(AThread: TThread; ATimeoutMs: Cardinal): Boolean;
var
  Deadline: UInt64;
begin
  if not Assigned(AThread) then
    Exit(True);

  Deadline := TThread.GetTickCount + ATimeoutMs;
  while not AThread.Finished do
  begin
    if TThread.GetTickCount >= Deadline then
      Exit(False);
    TThread.Sleep(50);
  end;

  try
    AThread.WaitFor;
  except
  end;
  Result := True;
end;

{ TSyncthingEventListenerThread }

constructor TSyncthingEventListenerThread.Create(const ABaseURL, AApiKey: string;
  AStartEventID: Int64; ASender: TObject; const AOnEvent: TOnSyncthingEvent;
  const AOnError: TOnSyncthingError; ADispatchOnMainThread: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FBaseURL := ABaseURL;
  FApiKey := AApiKey;
  FLastEventID := AStartEventID;
  FSender := ASender;
  FOnEvent := AOnEvent;
  FOnError := AOnError;
  FDispatchOnMainThread := ADispatchOnMainThread;
  FLock := TCriticalSection.Create;
  FAsyncLifetime := TAsyncLifetime.Create(Self);
end;

destructor TSyncthingEventListenerThread.Destroy;
var
  Lifetime: IAsyncLifetime;
begin
  // 先关闸再释放：此后任何在途回调都不会再解引用本线程与接收方。
  Lifetime := FAsyncLifetime;
  FAsyncLifetime := nil;
  if Assigned(Lifetime) then
    Lifetime.Detach;
  FreeAndNil(FLock);
  inherited;
end;

procedure TSyncthingEventListenerThread.UpdateCallbacks(ASender: TObject;
  const AOnEvent: TOnSyncthingEvent; const AOnError: TOnSyncthingError;
  ADispatchOnMainThread: Boolean);
begin
  FLock.Enter;
  try
    FSender := ASender;
    FOnEvent := AOnEvent;
    FOnError := AOnError;
    FDispatchOnMainThread := ADispatchOnMainThread;
  finally
    FLock.Leave;
  end;
end;

procedure TSyncthingEventListenerThread.DetachCallbacks;
begin
  UpdateCallbacks(nil, nil, nil, FDispatchOnMainThread);
end;

procedure TSyncthingEventListenerThread.RequestStop;
var
  ActiveRequest: IHTTPRequest;
begin
  Terminate;

  FLock.Enter;
  try
    ActiveRequest := FActiveRequest;
  finally
    FLock.Leave;
  end;

  if Assigned(ActiveRequest) then
  begin
    try
      ActiveRequest.Cancel;
    except
    end;
  end;
end;

function TSyncthingEventListenerThread.DoEventGet(const APath: string): string;
var
  HttpClient: THTTPClient;
  Request: IHTTPRequest;
  Response: IHTTPResponse;
begin
  HttpClient := THTTPClient.Create;
  try
    HttpClient.ConnectionTimeout := EVENT_REQUEST_TIMEOUT_MS;
    HttpClient.ResponseTimeout := EVENT_REQUEST_TIMEOUT_MS;

    Request := HttpClient.GetRequest('GET', FBaseURL + APath);
    Request.SetHeaderValue('X-API-Key', FApiKey);

    FLock.Enter;
    try
      FActiveRequest := Request;
    finally
      FLock.Leave;
    end;

    try
      Response := HttpClient.Execute(Request);
    finally
      FLock.Enter;
      try
        FActiveRequest := nil;
      finally
        FLock.Leave;
      end;
    end;

    if Response.StatusCode >= 400 then
      raise TSyncthingAPIError.CreateFmt('HTTP Error %d: %s', [Response.StatusCode, Response.StatusText]);

    Result := Response.ContentAsString;
  finally
    HttpClient.Free;
  end;
end;

procedure TSyncthingEventListenerThread.QueueError(const AError: string);
var
  ErrorCallback: TOnSyncthingError;
  ErrorSender: TObject;
  ErrorMessage: string;
  DispatchOnMainThread: Boolean;
begin
  if Terminated then
    Exit;

  FLock.Enter;
  try
    ErrorCallback := FOnError;
    ErrorSender := FSender;
    ErrorMessage := AError;
    DispatchOnMainThread := FDispatchOnMainThread;
  finally
    FLock.Leave;
  end;

  if not Assigned(ErrorCallback) then
    Exit;

  if DispatchOnMainThread then
    TAsyncLifetime.QueueGuarded(FAsyncLifetime,
      procedure
      begin
        if Assigned(ErrorCallback) then
          ErrorCallback(ErrorSender, ErrorMessage);
      end)
  else
    ErrorCallback(ErrorSender, ErrorMessage);
end;

procedure TSyncthingEventListenerThread.ProcessEvents(const AEventsJson: string);
var
  JsonArray: TJSONArray;
  I: Integer;
  Event: TSTEvent;
  EventCopy: TSTEvent;
  EventCallback: TOnSyncthingEvent;
  EventSender: TObject;
  DispatchOnMainThread: Boolean;
begin
  JsonArray := TJSONObject.ParseJSONValue(AEventsJson) as TJSONArray;
  if not Assigned(JsonArray) then
    Exit;

  try
    for I := 0 to JsonArray.Count - 1 do
    begin
      Event := TSTEvent.Create;
      try
        Event.LoadFromJSON(JsonArray.Items[I] as TJSONObject);
        FLastEventID := Event.ID;

        if Terminated then
          Break;

        FLock.Enter;
        try
          EventCallback := FOnEvent;
          EventSender := FSender;
          DispatchOnMainThread := FDispatchOnMainThread;
        finally
          FLock.Leave;
        end;

        if not Terminated and Assigned(EventCallback) then
        begin
          if DispatchOnMainThread then
          begin
            EventCopy := TSTEvent.Create;
            EventCopy.CopyFrom(Event);

            TAsyncLifetime.QueuePayload(FAsyncLifetime, EventCopy,
              procedure(AOwner: TObject; APayload: TObject)
              begin
                if Assigned(EventCallback) then
                  EventCallback(EventSender, TSTEvent(APayload));
              end,
              procedure(AOwner: TObject; APayload: TObject)
              begin
                APayload.Free;
              end);
          end
          else
            EventCallback(EventSender, Event);
        end;
      finally
        Event.Free;
      end;
    end;
  finally
    JsonArray.Free;
  end;
end;

procedure TSyncthingEventListenerThread.Execute;
var
  Response: string;
begin
  while not Terminated do
  begin
    try
      Response := DoEventGet('/rest/events?since=' + IntToStr(FLastEventID) + '&timeout=0');
      if Terminated then
        Break;
      ProcessEvents(Response);
      if not Terminated then
        TThread.Sleep(EVENT_POLL_INTERVAL_MS);
    except
      on E: Exception do
      begin
        if not Terminated then
          QueueError(E.Message);
        if not Terminated then
          TThread.Sleep(EVENT_POLL_INTERVAL_MS);
      end;
    end;
  end;
end;

{ TSyncthingAPI }

constructor TSyncthingAPI.Create(const ABaseURL: string; const AApiKey: string);
var
  DefaultDirs: TArray<string>;
begin
  inherited Create;
  FBaseURL := ABaseURL;
  FApiKey := AApiKey;
  try
    FConfigPath := GetManagedSyncthingConfigPath;
  except
    DefaultDirs := GetStandardSyncthingConfigDirs;
    if Length(DefaultDirs) > 0 then
      FConfigPath := DefaultDirs[0]
    else
      FConfigPath := '';
  end;
  FConnected := False;
  FLastEventID := 0;
  FAutoStartEventListener := True;
  FMaxRetries := 3;
  FRetryDelayMs := 1000;
  FLastError := '';
  FConnectionAttempts := 0;
  FDispatchCallbacksOnMainThread := True;
  
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := 5000;
  FHttpClient.ResponseTimeout := 30000;
  FHttpLock := TCriticalSection.Create;
  
  FSystemStatus := TSTSystemStatus.Create;
  FDevices := TObjectList<TSTDevice>.Create(True);
  FFolders := TObjectList<TSTFolder>.Create(True);
  FLock := TCriticalSection.Create;
end;

destructor TSyncthingAPI.Destroy;
begin
  StopEventListener;
  FOnConnected := nil;
  FOnError := nil;
  FOnEvent := nil;
  FreeAndNil(FLock);
  FreeAndNil(FFolders);
  FreeAndNil(FDevices);
  FreeAndNil(FSystemStatus);
  // 先释放 HTTP 锁再释放客户端：避免锁内引用已释放对象
  FreeAndNil(FHttpLock);
  FreeAndNil(FHttpClient);
  inherited;
end;

procedure TSyncthingAPI.SetAutoStartEventListener(const Value: Boolean);
begin
  if FAutoStartEventListener = Value then
    Exit;

  FAutoStartEventListener := Value;
  UpdateEventListenerState;
end;

procedure TSyncthingAPI.SetOnEvent(const Value: TOnSyncthingEvent);
begin
  FOnEvent := Value;
  UpdateEventListenerState;
end;

procedure TSyncthingAPI.SetOnError(const Value: TOnSyncthingError);
begin
  FOnError := Value;
  UpdateEventListenerState;
end;

procedure TSyncthingAPI.UpdateEventListenerState;
begin
  if not FAutoStartEventListener then
  begin
    StopEventListener;
    Exit;
  end;

  if not FConnected then
  begin
    if Assigned(FEventThread) and (FEventThread is TSyncthingEventListenerThread) then
      TSyncthingEventListenerThread(FEventThread).UpdateCallbacks(Self, FOnEvent,
        FOnError, FDispatchCallbacksOnMainThread);
    Exit;
  end;

  if Assigned(FOnEvent) or Assigned(FOnError) then
    StartEventListener
  else
    StopEventListener;
end;

function TSyncthingAPI.GetConfigDirectories: TArray<string>;
var
  ConfiguredPath: string;
  ConfiguredConfigPath: string;
  CandidateDir: string;
  Directories: TList<string>;
  StandardDirs: TArray<string>;
  procedure AddCandidate(const AValue: string);
  var
    Normalized: string;
  begin
    Normalized := Trim(AValue);
    if Normalized = '' then
      Exit;
    if LooksLikeConfigXmlPath(Normalized) then
      Normalized := ExtractFileDir(Normalized);
    if Directories.IndexOf(Normalized) < 0 then
      Directories.Add(Normalized);
  end;
begin
  ConfiguredPath := '';
  ConfiguredConfigPath := '';
  try
    ConfiguredPath := ResolveOptionalPathFromRoot(
      DeepBase.Config.GetConfig('Syncthing.Path', ''));
    ConfiguredConfigPath := ResolveOptionalPathFromRoot(
      DeepBase.Config.GetConfig('Syncthing.ConfigPath', ''));
  except
  end;

  Directories := TList<string>.Create;
  try
    AddCandidate(FConfigPath);
    AddCandidate(ConfiguredConfigPath);
    if ConfiguredPath <> '' then
    begin
      CandidateDir := ConfiguredPath;
      if TFile.Exists(CandidateDir) then
        CandidateDir := TPath.GetDirectoryName(CandidateDir);
      AddCandidate(CandidateDir);
    end;
    StandardDirs := GetStandardSyncthingConfigDirs;
    for CandidateDir in StandardDirs do
      AddCandidate(CandidateDir);
    Result := Directories.ToArray;
  finally
    Directories.Free;
  end;
end;

function TSyncthingAPI.TryLoadApiKeyFromConfigDir(const AConfigDir: string; out AApiKey: string): Boolean;
var
  ConfigFile: string;
  XmlText: string;
  StartPos, EndPos: Integer;
begin
  Result := False;
  AApiKey := '';

  if AConfigDir = '' then
    Exit;

  if LooksLikeConfigXmlPath(AConfigDir) then
    ConfigFile := AConfigDir
  else
    ConfigFile := TPath.Combine(AConfigDir, 'config.xml');
  if not TFile.Exists(ConfigFile) then
    Exit;

  XmlText := TFile.ReadAllText(ConfigFile, TEncoding.UTF8);
  StartPos := Pos('<apikey>', LowerCase(XmlText));
  EndPos := Pos('</apikey>', LowerCase(XmlText));
  if (StartPos <= 0) or (EndPos <= StartPos) then
    Exit;

  AApiKey := Trim(Copy(XmlText, StartPos + Length('<apikey>'),
    EndPos - (StartPos + Length('<apikey>'))));
  Result := AApiKey <> '';
end;

function TSyncthingAPI.NormalizeGuiAddress(const ARawAddress: string;
  AUseTls: Boolean): string;
var
  RawAddress: string;
  Uri: TURI;
  Scheme: string;
  Host: string;
begin
  Result := '';
  RawAddress := Trim(ARawAddress);
  if RawAddress = '' then
    Exit;

  if Pos('://', RawAddress) <= 0 then
  begin
    if RawAddress.StartsWith(':') then
      RawAddress := '127.0.0.1' + RawAddress;
    if AUseTls then
      RawAddress := 'https://' + RawAddress
    else
      RawAddress := 'http://' + RawAddress;
  end;

  try
    Uri := TURI.Create(RawAddress);
    Scheme := Trim(Uri.Scheme);
    if Scheme = '' then
    begin
      if AUseTls then
        Scheme := 'https'
      else
        Scheme := 'http';
    end;

    Host := Trim(Uri.Host);
    if (Host = '') or SameText(Host, '0.0.0.0') or SameText(Host, '::') or
       SameText(Host, '[::]') then
      Host := '127.0.0.1';

    Result := Scheme + '://' + Host;
    if Uri.Port > 0 then
      Result := Result + ':' + IntToStr(Uri.Port);
  except
    Result := '';
  end;
end;

function TSyncthingAPI.TryLoadRuntimeConfigFromConfigDir(const AConfigDir: string;
  out AApiKey, ABaseURL: string): Boolean;
var
  ConfigFile: string;
  Doc: IXMLDocument;
  Root: IXMLNode;
  GuiNode: IXMLNode;
  AddressNode: IXMLNode;
  UseTls: Boolean;
begin
  AApiKey := '';
  ABaseURL := '';
  Result := False;

  if not TryLoadApiKeyFromConfigDir(AConfigDir, AApiKey) then
    Exit(False);

  if LooksLikeConfigXmlPath(AConfigDir) then
    ConfigFile := AConfigDir
  else
    ConfigFile := TPath.Combine(AConfigDir, 'config.xml');

  try
    Doc := TXMLDocument.Create(nil);
    Doc.Active := True;
    Doc.LoadFromFile(ConfigFile);
    Root := Doc.DocumentElement;
    if Assigned(Root) then
    begin
      GuiNode := Root.ChildNodes.FindNode('gui');
      if Assigned(GuiNode) then
      begin
        UseTls := SameText(VarToStrDef(GuiNode.Attributes['tls'], 'false'), 'true');
        AddressNode := GuiNode.ChildNodes.FindNode('address');
        if Assigned(AddressNode) then
          ABaseURL := NormalizeGuiAddress(AddressNode.Text, UseTls);
      end;
    end;
  except
    ABaseURL := '';
  end;

  Result := AApiKey <> '';
end;

function TSyncthingAPI.TryAdoptRunningConfiguration: Boolean;
var
  CandidateKey: string;
  CandidateBaseURL: string;
  OldApiKey: string;
  OldBaseURL: string;
begin
  Result := False;
  // 只在已经指向的配置目录内发现运行时 GUI 地址与密钥。绝不允许把 API
  // 重定位到无关的 Syncthing 实例（例如用户本机的 %LOCALAPPDATA%\Syncthing）：
  // 调用方显式指定的 ConfigPath/BaseURL 是契约，抢占有率会导致后续
  // AddFolder/PauseFolder 全部写进别人的配置，把用户的同步目录改掉。
  if FConfigPath = '' then
    Exit;

  // 与 DoRequest 的读同锁：这三个字段被多线程并发读写，必须整体成 snapshot 使用
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    OldApiKey := FApiKey;
    OldBaseURL := FBaseURL;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;

  if not TryLoadRuntimeConfigFromConfigDir(FConfigPath, CandidateKey, CandidateBaseURL) then
    Exit;

  // 候选与当前完全一致时，重试只是把同一把 key 再往同一个 URL 发一遍——
  // 纯粹的无用功，而且是在把我们的 API key 发给端口上那个（可能是别人的）实例。
  // 端口被其它 Syncthing 占用时，这条路径会被 IsRunning 的异常分支反复走到，
  // 实测与进程级 Runtime error 216 直接相关（干净数据根 + 我们自己的
  // syncthing-config + 8384 被占 → 必崩；去掉 syncthing-config → 90s 不崩）。
  // 没有可采纳的变化就立刻返回，不再重试。
  if SameText(CandidateKey, OldApiKey) and
     ((CandidateBaseURL = '') or SameText(CandidateBaseURL, OldBaseURL)) then
    Exit;

  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    FApiKey := CandidateKey;
    if CandidateBaseURL <> '' then
      FBaseURL := CandidateBaseURL;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
  try
    DoRequest('GET', '/rest/system/ping');
    Exit(True);
  except
    if Assigned(FHttpLock) then FHttpLock.Enter;
    try
      FApiKey := OldApiKey;
      FBaseURL := OldBaseURL;
    finally
      if Assigned(FHttpLock) then FHttpLock.Leave;
    end;
    Result := False;
  end;
end;

function TSyncthingAPI.GetConfigFilePath: string;
begin
  if LooksLikeConfigXmlPath(FConfigPath) then
    Result := FConfigPath
  else
    Result := TPath.Combine(FConfigPath, 'config.xml');
end;

function TSyncthingAPI.LoadConfigXml(out ADoc: IXMLDocument): Boolean;
var
  ConfigFile: string;
begin
  Result := False;
  ADoc := nil;

  ConfigFile := GetConfigFilePath;

  // 配置目录还是全新的时候必须给出一棵可写的空 <configuration> 文档，
  // 否则 AddFolderViaConfigXml/UpdateFolderViaConfigXml 会在第一步就退出，
  // 全新安装环境下第一个远程文件夹永远建不出来。
  if not TFile.Exists(ConfigFile) then
  begin
    ADoc := TXMLDocument.Create(nil);
    try
      ADoc.Active := True;
      ADoc.Version := '1.0';
      ADoc.Encoding := 'UTF-8';
      ADoc.AddChild('configuration');
      Result := True;
    except
      ADoc := nil;
      Result := False;
    end;
    Exit;
  end;

  try
    ADoc := TXMLDocument.Create(nil);
    ADoc.Active := True;
    ADoc.LoadFromFile(ConfigFile);
    if not Assigned(ADoc.DocumentElement) then
    begin
      ADoc := nil;
      Exit(False);
    end;
    Result := True;
  except
    ADoc := nil;
    Result := False;
  end;
end;

function TSyncthingAPI.SaveConfigXml(const ADoc: IXMLDocument): Boolean;
begin
  Result := False;
  if not Assigned(ADoc) then
    Exit(False);

  try
    ADoc.Encoding := 'UTF-8';
    Result := TAtomicWrite.WriteAllText(GetConfigFilePath, ADoc.XML.Text, TEncoding.UTF8);
  except
    Result := False;
  end;
end;

function TSyncthingAPI.GetNodeAttr(const ANode: IXMLNode; const AAttrName,
  ADefault: string): string;
var
  V: OleVariant;
  ChildNode: IXMLNode;
begin
  Result := ADefault;
  if not Assigned(ANode) then
    Exit;

  if ANode.HasAttribute(AAttrName) then
  begin
    V := ANode.Attributes[AAttrName];
    if not VarIsNull(V) then
      Exit(VarToStr(V));
  end;

  ChildNode := ANode.ChildNodes.FindNode(AAttrName);
  if Assigned(ChildNode) and (Trim(ChildNode.Text) <> '') then
    Result := Trim(ChildNode.Text);
end;

class procedure TSyncthingAPI.SetXmlText(const ANode: IXMLNode; const AName, AValue: string);
var
  Child: IXMLNode;
begin
  Child := ANode.ChildNodes.FindNode(AName);
  if not Assigned(Child) then
    Child := ANode.AddChild(AName);
  Child.Text := AValue;
end;

class function TSyncthingAPI.IsPrivateEndpoint(const AValue: string;
  const ASchemes: array of string): Boolean;
var
  Uri: TUri;
  Scheme, RawValue, Query, Key, DeviceID, CompactID: string;
  Parts: TArray<string>;
  I, Separator: Integer;
begin
  Result := False;
  RawValue := Trim(AValue);
  if RawValue = '' then
    Exit(True);
  if (Pos('#', RawValue) > 0) or (Pos('@', RawValue) > 0) then
    Exit(False);

  try
    Uri := TUri.Create(RawValue);
    if (Uri.UserName <> '') or (Uri.Password <> '') or
       ((Uri.Path <> '') and (Uri.Path <> '/')) or
       (Uri.Fragment <> '') then
      Exit(False);

    Query := Trim(Uri.Query);
    if (Length(Query) > 0) and (Query[1] = '?') then
      Query := Copy(Query, 2, MaxInt);
    if Query = '' then
    begin
      if Pos('?', RawValue) > 0 then
        Exit(False);
    end
    else
    begin
      Parts := Query.Split(['&']);
      if Length(Parts) <> 1 then
        Exit(False);
      Separator := Pos('=', Parts[0]);
      if Separator <= 1 then
        Exit(False);
      Key := Copy(Parts[0], 1, Separator - 1);
      DeviceID := Copy(Parts[0], Separator + 1, MaxInt);
      if not SameText(Key, 'id') then
        Exit(False);

      CompactID := StringReplace(DeviceID, '-', '', [rfReplaceAll]);
      if Length(CompactID) <> 56 then
        Exit(False);
      for I := 1 to Length(CompactID) do
        if not ((CompactID[I] >= 'A') and (CompactID[I] <= 'Z')) and
           ((CompactID[I] < '2') or (CompactID[I] > '7')) then
          Exit(False);
    end;

    for Scheme in ASchemes do
    begin
      if SameText(Uri.Scheme, Scheme) then
        Exit(IsPrivateHost(Uri.Host));
    end;
  except
    Result := False;
  end;
end;

class function TSyncthingAPI.IsAllowedDeviceAddress(const AAddress: string): Boolean;
var
  AddressText: string;
begin
  AddressText := Trim(AAddress);
  if SameText(AddressText, 'dynamic') then
    Exit(True);
  // 设备级 relay 锚点会绕过 relaysEnabled 开关，Air-Gap 只保留动态发现和私网字面量直连。
  Result := (AddressText <> '') and
    IsPrivateEndpoint(AddressText, ['tcp', 'tcp4', 'tcp6', 'quic', 'quic4', 'quic6']);
end;

class function TSyncthingAPI.SanitizeDeviceAddressList(
  const AAddresses: TArray<string>): TArray<string>;
var
  Address: string;
begin
  SetLength(Result, 0);
  for Address in AAddresses do
    if IsAllowedDeviceAddress(Address) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Address;
    end;
  if Length(Result) = 0 then
    Result := ['dynamic'];
end;

class function TSyncthingAPI.IsPrivateHost(const AHost: string): Boolean;
var
  Host: string;
  V4: array [0..3] of Byte;
  V6: array [0..15] of Byte;
  I: Integer;
  IsMapped, IsLoopback: Boolean;
begin
  // DNS 查询本身可能离开内网，因此只接受可离线判定的私网字面量与 localhost。
  Result := False;
  Host := Trim(AHost);
  if (Length(Host) >= 2) and (Host[1] = '[') and (Host[Length(Host)] = ']') then
  begin
    Host := Copy(Host, 2, Length(Host) - 2);
    if Pos(':', Host) = 0 then
      Exit(False);
  end;
  if (Host = '') or (Pos('[', Host) > 0) or (Pos(']', Host) > 0) then
    Exit(False);

  if SameText(Host, 'localhost') then
    Exit(True);

  if Pos(':', Host) > 0 then
  begin
    if (Pos('%', Host) > 0) or
       (InetPtonW(AF_INET6, PWideChar(Host), @V6) <> 1) then
      Exit(False);

    IsMapped := True;
    for I := 0 to 9 do
      if V6[I] <> 0 then
        IsMapped := False;
    if IsMapped and (V6[10] = $FF) and (V6[11] = $FF) then
    begin
      V4[0] := V6[12];
      V4[1] := V6[13];
      V4[2] := V6[14];
      V4[3] := V6[15];
    end
    else
    begin
      IsLoopback := True;
      for I := 0 to 14 do
        if V6[I] <> 0 then
          IsLoopback := False;
      if IsLoopback and (V6[15] = 1) then
        Exit(True);
      if (V6[0] and $FE) = $FC then
        Exit(True);
      if (V6[0] = $FE) and ((V6[1] and $C0) = $80) then
        Exit(True);
      Exit(False);
    end;
  end
  else
  begin
    if InetPtonW(AF_INET, PWideChar(Host), @V4) <> 1 then
      Exit(False);
  end;

  if V4[0] = 10 then
    Exit(True);
  if (V4[0] = 127) and (V4[1] = 0) and (V4[2] = 0) and (V4[3] = 1) then
    Exit(True);
  if (V4[0] = 169) and (V4[1] = 254) then
    Exit(True);
  if (V4[0] = 172) and (V4[1] >= 16) and (V4[1] <= 31) then
    Exit(True);
  if (V4[0] = 192) and (V4[1] = 168) then
    Exit(True);
end;

class function TSyncthingAPI.IsPrivateDiscoveryServer(const AValue: string): Boolean;
begin
  Result := IsPrivateEndpoint(AValue, ['http', 'https']);
end;

class function TSyncthingAPI.IsPrivateRelayAddress(const AValue: string): Boolean;
var
  Uri: TUri;
  Query, Key, DeviceID, CompactID: string;
  Parts: TArray<string>;
  I, Separator: Integer;
begin
  Result := False;
  if Trim(AValue) = '' then
    Exit(True);

  try
    Uri := TUri.Create(Trim(AValue));
    if not SameText(Uri.Scheme, 'relay') or (Uri.UserName <> '') or
       (Uri.Password <> '') or (Uri.Fragment <> '') or
       ((Uri.Path <> '') and (Uri.Path <> '/')) or
       not IsPrivateHost(Uri.Host) then
      Exit(False);

    Query := Trim(Uri.Query);
    if (Length(Query) > 0) and (Query[1] = '?') then
      Query := Copy(Query, 2, MaxInt);
    if Query = '' then
      Exit(False);
    Parts := Query.Split(['&']);
    if Length(Parts) <> 1 then
      Exit(False);
    Separator := Pos('=', Parts[0]);
    if Separator <= 1 then
      Exit(False);
    Key := Copy(Parts[0], 1, Separator - 1);
    DeviceID := Copy(Parts[0], Separator + 1, MaxInt);
    if not SameText(Key, 'id') then
      Exit(False);

    CompactID := StringReplace(DeviceID, '-', '', [rfReplaceAll]);
    if Length(CompactID) <> 56 then
      Exit(False);
    for I := 1 to Length(CompactID) do
      if not ((CompactID[I] >= 'A') and (CompactID[I] <= 'Z')) and
         ((CompactID[I] < '2') or (CompactID[I] > '7')) then
        Exit(False);
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.EnsureAirGappedOptions: Boolean;
var
  Doc: IXMLDocument;
  Root, Options: IXMLNode;
  DiscoveryServer, RelayAddress, RelaysEnabled: string;
begin
  Result := False;
  DiscoveryServer := Trim(DeepBase.Config.GetConfig('Network.DiscoveryServer', ''));
  RelayAddress := Trim(DeepBase.Config.GetConfig('Network.RelayServer', ''));

  if not IsPrivateDiscoveryServer(DiscoveryServer) or
     not IsPrivateRelayAddress(RelayAddress) then
    Exit(False);

  if not LoadConfigXml(Doc) then
    Exit(False);

  Root := Doc.DocumentElement;
  if not Assigned(Root) then
    Exit(False);

  Options := Root.ChildNodes.FindNode('options');
  if not Assigned(Options) then
    Options := Root.AddChild('options');

  if RelayAddress <> '' then
    RelaysEnabled := 'true'
  else
    RelaysEnabled := 'false';
  if DiscoveryServer <> '' then
    SetXmlText(Options, 'globalAnnounceEnabled', 'true')
  else
    SetXmlText(Options, 'globalAnnounceEnabled', 'false');
  // Syncthing disables both relay listeners and dialers when this is false.
  SetXmlText(Options, 'relaysEnabled', RelaysEnabled);
  SetXmlText(Options, 'natEnabled', 'false');
  SetXmlText(Options, 'urAccepted', '-1');
  SetXmlText(Options, 'autoUpgradeIntervalH', '0');
  SetXmlText(Options, 'localAnnounceEnabled', 'false');
  ClearChildNodesByName(Options, 'globalAnnounceServer');
  SetXmlText(Options, 'globalAnnounceServer', DiscoveryServer);
  SetXmlText(Options, 'relayReconnectIntervalM', '0');
  SetXmlText(Options, 'stunServer', '');
  SetXmlText(Options, 'crashReportingEnabled', 'false');
  SetXmlText(Options, 'crashReportingURL', '');
  SetXmlText(Options, 'releasesURL', '');
  SetXmlText(Options, 'urURL', '');

  ClearChildNodesByName(Options, 'listenAddress');
  Options.AddChild('listenAddress').Text := 'tcp://0.0.0.0:22000';
  if RelayAddress <> '' then
    Options.AddChild('listenAddress').Text := RelayAddress;

  SanitizeDeviceAddressNodes(Root);

  Result := SaveConfigXml(Doc);
end;

class procedure TSyncthingAPI.SanitizeDeviceAddressNodes(const ARoot: IXMLNode);
var
  I, J: Integer;
  DeviceNode, AddrNode: IXMLNode;
  KeptCount: Integer;
begin
  if not Assigned(ARoot) then
    Exit;

  for I := 0 to ARoot.ChildNodes.Count - 1 do
  begin
    DeviceNode := ARoot.ChildNodes[I];
    if not SameText(DeviceNode.NodeName, 'device') then
      Continue;

    KeptCount := 0;
    for J := DeviceNode.ChildNodes.Count - 1 downto 0 do
    begin
      AddrNode := DeviceNode.ChildNodes[J];
      if not SameText(AddrNode.NodeName, 'address') then
        Continue;

      if IsAllowedDeviceAddress(AddrNode.Text) then
        Inc(KeptCount)
      else
        DeviceNode.ChildNodes.Delete(J);
    end;

    if KeptCount = 0 then
      DeviceNode.AddChild('address').Text := 'dynamic';
  end;
end;

procedure TSyncthingAPI.LoadFoldersFromConfigXml(const ADoc: IXMLDocument);
var
  Root, FolderNode, DeviceNode: IXMLNode;
  I, J: Integer;
  Folder: TSTFolder;
  Devices: TArray<string>;
begin
  FFolders.Clear;
  if not Assigned(ADoc) or not Assigned(ADoc.DocumentElement) then
    Exit;

  Root := ADoc.DocumentElement;
  for I := 0 to Root.ChildNodes.Count - 1 do
  begin
    FolderNode := Root.ChildNodes[I];
    if not SameText(FolderNode.NodeName, 'folder') then
      Continue;
    if GetNodeAttr(FolderNode, 'id', '') = '' then
      Continue;

    Folder := TSTFolder.Create;
    Folder.FolderID := GetNodeAttr(FolderNode, 'id', '');
    Folder.DisplayLabel := GetNodeAttr(FolderNode, 'label', Folder.FolderID);
    Folder.Path := GetNodeAttr(FolderNode, 'path', '');
    Folder.Paused := SameText(GetNodeAttr(FolderNode, 'paused', 'false'), 'true');

    SetLength(Devices, 0);
    for J := 0 to FolderNode.ChildNodes.Count - 1 do
    begin
      DeviceNode := FolderNode.ChildNodes[J];
      if SameText(DeviceNode.NodeName, 'device') then
      begin
        SetLength(Devices, Length(Devices) + 1);
        Devices[High(Devices)] := GetNodeAttr(DeviceNode, 'id', '');
      end;
    end;
    Folder.Devices := Devices;
    FFolders.Add(Folder);
  end;
end;

procedure TSyncthingAPI.LoadDevicesFromConfigXml(const ADoc: IXMLDocument);
var
  Root, DeviceNode, AddrNode: IXMLNode;
  I, J: Integer;
  Device: TSTDevice;
  Addresses: TArray<string>;
begin
  FDevices.Clear;
  if not Assigned(ADoc) or not Assigned(ADoc.DocumentElement) then
    Exit;

  Root := ADoc.DocumentElement;
  for I := 0 to Root.ChildNodes.Count - 1 do
  begin
    DeviceNode := Root.ChildNodes[I];
    if not SameText(DeviceNode.NodeName, 'device') then
      Continue;
    if GetNodeAttr(DeviceNode, 'id', '') = '' then
      Continue;

    Device := TSTDevice.Create;
    Device.DeviceID := GetNodeAttr(DeviceNode, 'id', '');
    Device.Name := GetNodeAttr(DeviceNode, 'name', '');
    Device.Paused := SameText(GetNodeAttr(DeviceNode, 'paused', 'false'), 'true');

    SetLength(Addresses, 0);
    for J := 0 to DeviceNode.ChildNodes.Count - 1 do
    begin
      AddrNode := DeviceNode.ChildNodes[J];
      if SameText(AddrNode.NodeName, 'address') then
      begin
        SetLength(Addresses, Length(Addresses) + 1);
        Addresses[High(Addresses)] := AddrNode.Text;
      end;
    end;
    Device.Addresses := Addresses;
    FDevices.Add(Device);
  end;
end;

function TSyncthingAPI.FindFolderNode(const ARoot: IXMLNode;
  const AFolderID: string): IXMLNode;
var
  I: Integer;
  Node: IXMLNode;
begin
  Result := nil;
  if not Assigned(ARoot) then
    Exit;

  for I := 0 to ARoot.ChildNodes.Count - 1 do
  begin
    Node := ARoot.ChildNodes[I];
    if SameText(Node.NodeName, 'folder') and SameText(GetNodeAttr(Node, 'id', ''), AFolderID) then
      Exit(Node);
  end;
end;

procedure TSyncthingAPI.ClearChildNodesByName(const ANode: IXMLNode;
  const AChildName: string);
var
  I: Integer;
begin
  if not Assigned(ANode) then
    Exit;

  for I := ANode.ChildNodes.Count - 1 downto 0 do
  begin
    if SameText(ANode.ChildNodes[I].NodeName, AChildName) then
      ANode.ChildNodes.Delete(I);
  end;
end;

procedure TSyncthingAPI.ApplyFolderToNode(const AFolderNode: IXMLNode;
  const AFolder: TSTFolder);
var
  DeviceID: string;
  DeviceNode: IXMLNode;
begin
  if not Assigned(AFolderNode) then
    Exit;

  AFolderNode.Attributes['id'] := AFolder.FolderID;
  AFolderNode.Attributes['label'] := AFolder.DisplayLabel;
  AFolderNode.Attributes['path'] := AFolder.Path;
  AFolderNode.Attributes['type'] := 'sendreceive';
  AFolderNode.Attributes['rescanIntervalS'] := '3600';
  AFolderNode.Attributes['fsWatcherEnabled'] := 'true';
  AFolderNode.Attributes['fsWatcherDelayS'] := '10';
  AFolderNode.Attributes['fsWatcherTimeoutS'] := '0';
  AFolderNode.Attributes['ignorePerms'] := 'false';
  AFolderNode.Attributes['autoNormalize'] := 'true';
  AFolderNode.Attributes['paused'] := LowerCase(BoolToStr(AFolder.Paused, True));

  if not Assigned(AFolderNode.ChildNodes.FindNode('filesystemType')) then
    AFolderNode.AddChild('filesystemType').Text := 'basic'
  else
    AFolderNode.ChildNodes['filesystemType'].Text := 'basic';

  ClearChildNodesByName(AFolderNode, 'device');
  for DeviceID in AFolder.Devices do
  begin
    if DeviceID = '' then
      Continue;
    DeviceNode := AFolderNode.AddChild('device');
    DeviceNode.Attributes['id'] := DeviceID;
    DeviceNode.Attributes['introducedBy'] := '';
    DeviceNode.AddChild('encryptionPassword').Text := '';
  end;
end;

function TSyncthingAPI.AddFolderViaConfigXml(const AFolder: TSTFolder): Boolean;
var
  Doc: IXMLDocument;
  Root, FolderNode: IXMLNode;
  I: Integer;
begin
  Result := False;
  if not LoadConfigXml(Doc) then
    Exit(False);

  Root := Doc.DocumentElement;
  FolderNode := FindFolderNode(Root, AFolder.FolderID);
  if not Assigned(FolderNode) then
  begin
    for I := 0 to Root.ChildNodes.Count - 1 do
    begin
      if SameText(Root.ChildNodes[I].NodeName, 'folder') and
         (GetNodeAttr(Root.ChildNodes[I], 'id', '') = '') then
      begin
        FolderNode := Root.ChildNodes[I];
        Break;
      end;
    end;
  end;

  if not Assigned(FolderNode) then
    FolderNode := Root.AddChild('folder');

  ApplyFolderToNode(FolderNode, AFolder);
  Result := SaveConfigXml(Doc);
end;

function TSyncthingAPI.RemoveFolderViaConfigXml(const AFolderID: string): Boolean;
var
  Doc: IXMLDocument;
  Root, FolderNode: IXMLNode;
  I: Integer;
begin
  Result := False;
  if not LoadConfigXml(Doc) then
    Exit(False);

  Root := Doc.DocumentElement;
  FolderNode := FindFolderNode(Root, AFolderID);
  if not Assigned(FolderNode) then
    Exit(True);

  for I := 0 to Root.ChildNodes.Count - 1 do
  begin
    if Root.ChildNodes[I] = FolderNode then
    begin
      Root.ChildNodes.Delete(I);
      Break;
    end;
  end;
  Result := SaveConfigXml(Doc);
end;

function TSyncthingAPI.UpdateFolderViaConfigXml(const AFolder: TSTFolder): Boolean;
var
  Doc: IXMLDocument;
  Root, FolderNode: IXMLNode;
begin
  Result := False;
  if not LoadConfigXml(Doc) then
    Exit(False);

  Root := Doc.DocumentElement;
  FolderNode := FindFolderNode(Root, AFolder.FolderID);
  if not Assigned(FolderNode) then
    Exit(AddFolderViaConfigXml(AFolder));

  ApplyFolderToNode(FolderNode, AFolder);
  Result := SaveConfigXml(Doc);
end;

// 暂停/恢复的 config.xml 兜底。PauseFolder/ResumeFolder 只会在运行时的 FFolders
// 里找文件夹，而 AddFolder 失败回退到 config.xml 写入时运行时根本没有这个文件夹
// （例如文件夹引用了 syncthing 还不认识的远端设备，REST 会整包拒绝），
// 此时暂停会被静默丢弃，而调用方 StopRemoteTask 仍然上报"已暂停"。
function TSyncthingAPI.SetFolderPausedViaConfigXml(const AFolderID: string;
  const APaused: Boolean): Boolean;
var
  Doc: IXMLDocument;
  Root, FolderNode: IXMLNode;
begin
  Result := False;
  if not LoadConfigXml(Doc) then
    Exit(False);

  Root := Doc.DocumentElement;
  FolderNode := FindFolderNode(Root, AFolderID);
  if not Assigned(FolderNode) then
    Exit(False);

  FolderNode.Attributes['paused'] := LowerCase(BoolToStr(APaused, True));
  Result := SaveConfigXml(Doc);
end;

function TSyncthingAPI.GetBaseURL: string;
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    Result := FBaseURL;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

procedure TSyncthingAPI.SetBaseURL(const AValue: string);
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    FBaseURL := AValue;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

function TSyncthingAPI.GetApiKey: string;
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    Result := FApiKey;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

procedure TSyncthingAPI.SetApiKey(const AValue: string);
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    FApiKey := AValue;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

function TSyncthingAPI.GetConfigPathSync: string;
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    Result := FConfigPath;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

procedure TSyncthingAPI.SetConfigPath(const AValue: string);
begin
  if Assigned(FHttpLock) then FHttpLock.Enter;
  try
    FConfigPath := AValue;
  finally
    if Assigned(FHttpLock) then FHttpLock.Leave;
  end;
end;

function TSyncthingAPI.DoRequest(const AMethod, APath: string; const ABody: string): string;
var
  Response: IHTTPResponse;
  URL: string;
  Content: TStringStream;
  Headers: TArray<TNameValuePair>;
  CookieHeader: string;
  HeaderIdx: Integer;
  IsWriteMethod: Boolean;
  LocalBaseURL: string;
  LocalApiKey: string;
  LocalCSRFToken: string;
begin
  // 已被目标实例拒绝过 key：不再发请求（见下方 401/403 处的说明）
  if FRejectedByInstance then
    raise TSyncthingAPIError.Create(
      'Refusing to talk to the Syncthing instance that rejected our API key. ' +
      'Another instance is occupying the configured address; stop it or change ' +
      'Syncthing.BaseURL.');

  // 先在同一把锁内取出本次请求需要的字段快照。这些字段会被暖机线程
  // （LoadApiKey / TryAdoptRunningConfiguration）并发写入，直接读 FApiKey/FCSRFToken
  // 属于并发读写同一 UnicodeString —— 引用计数被破坏后旧值被提前释放，
  // 读者拿着野指针去拼 header，实测表现为进程级 Runtime error 216。
  if Assigned(FHttpLock) then
    FHttpLock.Enter;
  try
    LocalBaseURL := FBaseURL;
    LocalApiKey := FApiKey;
    LocalCSRFToken := FCSRFToken;
  finally
    if Assigned(FHttpLock) then
      FHttpLock.Leave;
  end;

  URL := LocalBaseURL + APath;

  // Syncthing CSRF 防护：写方法(POST/PUT/DELETE)必须附带 X-CSRF-Token。
  // token 来自之前 GET 响应 Set-Cookie 中的 X-CSRF-Token cookie。
  IsWriteMethod := (AMethod = 'POST') or (AMethod = 'PUT') or (AMethod = 'DELETE');

  SetLength(Headers, 1);
  Headers[0] := TNameValuePair.Create('X-API-Key', LocalApiKey);

  HeaderIdx := 1;
  Content := nil;
  try
    if ABody <> '' then
    begin
      Content := TStringStream.Create(ABody, TEncoding.UTF8);
      SetLength(Headers, 2);
      Headers[HeaderIdx] := TNameValuePair.Create('Content-Type', 'application/json');
      Inc(HeaderIdx);
    end;

    if IsWriteMethod and (LocalCSRFToken <> '') then
    begin
      SetLength(Headers, HeaderIdx + 1);
      Headers[HeaderIdx] := TNameValuePair.Create('X-CSRF-Token', LocalCSRFToken);
      Inc(HeaderIdx);
    end;

    // FHttpClient 是进程内唯一共享实例，而 THTTPClient 并非线程安全：
    // Agent 的暖机线程（持 FSyncthingConnectLock 调 IsRunning/Connect）、
    // 快照线程（1s 轮询 Syncthing 状态）与 IPC 线程会并发进入这里。
    // 实测并发使用会破坏其内部状态，最终表现为进程级 Runtime error 216
    // （崩溃点落在 RTL 的 System.@DoneExcept，即异常展开阶段）。
    // 在这一处统一串行化，调用方无需各自加锁。
    if Assigned(FHttpLock) then
      FHttpLock.Enter;
    try
      if AMethod = 'GET' then
        Response := FHttpClient.Get(URL, nil, Headers)
      else if AMethod = 'POST' then
        Response := FHttpClient.Post(URL, Content, nil, Headers)
      else if AMethod = 'PUT' then
        Response := FHttpClient.Put(URL, Content, nil, Headers)
      else if AMethod = 'DELETE' then
        Response := FHttpClient.Delete(URL, nil, Headers)
      else
        raise TSyncthingAPIError.Create('Unknown HTTP method: ' + AMethod);
    finally
      if Assigned(FHttpLock) then
        FHttpLock.Leave;
    end;

    // THTTPClient 在个别失败路径上可能不抛异常而直接返回空接口。此处若不判空，
    // 后面 Response.HeaderValue / StatusCode / ContentAsString 就是一次裸指针解引用，
    // 表现为进程级 Runtime error 216（崩溃点落在 RTL 的 System.@DoneExcept）。
    if not Assigned(Response) then
      raise TSyncthingAPIError.CreateFmt(
        'No response from Syncthing at %s (%s %s). The instance may have closed the ' +
        'connection.', [LocalBaseURL, AMethod, APath]);

    // 从响应中捕获 CSRF token（GET/任意响应都可能有 Set-Cookie）。
    // Syncthing 在 Set-Cookie 中下发 X-CSRF-Token=<token>; Path=/; HttpOnly。
    // 必须与上面同锁：FCSRFToken 是字符串字段，两个线程并发读写同一 UnicodeString
    // 会破坏引用计数（旧值被提前释放），最终表现为进程级 Runtime error 216。
    if Assigned(FHttpLock) then
      FHttpLock.Enter;
    try
      if FCSRFToken = '' then
      begin
        CookieHeader := Response.HeaderValue['Set-Cookie'];
        if (CookieHeader <> '') and (Pos('X-CSRF-Token=', CookieHeader) > 0) then
        begin
          FCSRFToken := CookieHeader;
          FCSRFToken := Copy(FCSRFToken, Pos('X-CSRF-Token=', FCSRFToken) + Length('X-CSRF-Token='), MaxInt);
          if Pos(';', FCSRFToken) > 0 then
            FCSRFToken := Copy(FCSRFToken, 1, Pos(';', FCSRFToken) - 1);
          FCSRFToken := Trim(FCSRFToken);
        end;
      end;
    finally
      if Assigned(FHttpLock) then
        FHttpLock.Leave;
    end;

    if Response.StatusCode >= 400 then
    begin
      // 401/403 说明端口上那个实例不接受我们的 key —— 它极可能是别人的 Syncthing
      // （我们配置里的 GUI 地址被外部实例占用）。此时必须立刻停止向它发请求：
      // 继续发既是把自家 API key 反复外泄给第三方 HTTP 服务，也会让 IsRunning 的
      // 异常分支被反复走到，实测该路径会触发进程级 Runtime error 216
      // （干净数据根 + 我们自己的 syncthing-config + 8384 被占 → 必崩）。
      if (Response.StatusCode = 401) or (Response.StatusCode = 403) then
      begin
        if Assigned(FHttpLock) then FHttpLock.Enter;
        try
          FRejectedByInstance := True;
        finally
          if Assigned(FHttpLock) then FHttpLock.Leave;
        end;
        raise TSyncthingAPIError.CreateFmt(
          'Syncthing at %s rejected our API key (HTTP %d). Another Syncthing instance is ' +
          'probably occupying this address. Stop it, or point this application at a free ' +
          'Syncthing.BaseURL. Refusing further requests to that instance.',
          [LocalBaseURL, Response.StatusCode]);
      end;

      raise TSyncthingAPIError.CreateFmt('HTTP Error %d: %s', [Response.StatusCode, Response.StatusText]);
    end;

    Result := Response.ContentAsString;
  finally
    FreeAndNil(Content);
  end;
end;

function TSyncthingAPI.DoRequestWithRetry(const AMethod, APath: string; const ABody: string): string;
var
  Breaker: TSimpleCircuitBreaker;
  CapturedMethod, CapturedPath, CapturedBody: string;
  CapturedResult: string;
  Self_: TSyncthingAPI;
begin
  // 获取断路器
  Breaker := TNetworkResilience.GetSyncthingBreaker;
  
  // 检查断路器状态
  if not Breaker.AllowRequest then
  begin
    FLastError := 'Circuit breaker is open';
    raise TSyncthingAPIError.Create('Syncthing API circuit breaker is open - service temporarily unavailable');
  end;
  
  // 捕获变量以便在匿名方法中使用
  CapturedMethod := AMethod;
  CapturedPath := APath;
  CapturedBody := ABody;
  Self_ := Self;
  CapturedResult := '';
  
  try
    // 使用简化的重试策略执行
    TNetworkResilience.ExecuteWithRetry(
      procedure
      begin
        CapturedResult := Self_.DoRequest(CapturedMethod, CapturedPath, CapturedBody);
      end,
      FMaxRetries,
      Breaker);
    
    FLastError := '';
    Result := CapturedResult;
  except
    on E: Exception do
    begin
      FLastError := E.Message;
      raise TSyncthingAPIError.CreateFmt(Tr('Syncthing.RequestFailedRetryFmt', '请求失败 (已重试 %d 次): %s'), [FMaxRetries, FLastError]);
    end;
  end;
end;

function TSyncthingAPI.DoGet(const APath: string): string;
begin
  Result := DoRequestWithRetry('GET', APath);
end;

function TSyncthingAPI.DoPost(const APath: string; const ABody: string): string;
begin
  Result := DoRequestWithRetry('POST', APath, ABody);
end;

function TSyncthingAPI.DoPut(const APath: string; const ABody: string): string;
begin
  Result := DoRequestWithRetry('PUT', APath, ABody);
end;

function TSyncthingAPI.DoDelete(const APath: string): string;
begin
  Result := DoRequestWithRetry('DELETE', APath);
end;

function TSyncthingAPI.Connect: Boolean;
var
  Response: string;
  Json: TJSONObject;
  ConnectedCallback: TOnSyncthingConnected;
  ErrorCallback: TOnSyncthingError;
  ErrorMessage: string;
  function TryConnectCore: Boolean;
  begin
    Result := False;
    Response := DoRequest('GET', '/rest/system/status');
    Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
    try
      if Assigned(Json) then
      begin
        FSystemStatus.LoadFromJSON(Json);
        FLastError := '';
        FConnectionAttempts := 0;  // 重置连接尝试计数

        // 加载设备和文件夹
        GetDevices;
        GetFolders;

        FConnected := True;
        UpdateEventListenerState;
        Result := True;

        ConnectedCallback := FOnConnected;
        if Assigned(ConnectedCallback) then
          if FDispatchCallbacksOnMainThread then
            TThread.ForceQueue(nil,
              procedure
              begin
                if Assigned(ConnectedCallback) then
                  ConnectedCallback(Self);
              end)
          else
            ConnectedCallback(Self);
      end;
    finally
      Json.Free;
    end;
  end;
begin
  Result := False;
  Inc(FConnectionAttempts);
  
  try
    // 使用不带重试的请求检测连接
    Result := TryConnectCore;
  except
    on E: Exception do
    begin
      if TryAdoptRunningConfiguration then
      begin
        try
          Result := TryConnectCore;
          Exit;
        except
          on ERetry: Exception do
          begin
            FConnected := False;
            FLastError := ERetry.Message;
            ErrorCallback := FOnError;
            ErrorMessage := TrFmt('Syncthing.ConnectionAttemptFailedFmt', '连接失败 (第 %d 次尝试): %s', [FConnectionAttempts, ERetry.Message]);
            if Assigned(ErrorCallback) then
              if FDispatchCallbacksOnMainThread then
                TThread.ForceQueue(nil,
                  procedure
                  begin
                    if Assigned(ErrorCallback) then
                      ErrorCallback(Self, ErrorMessage);
                  end)
              else
                ErrorCallback(Self, ErrorMessage);
            Exit(False);
          end;
        end;
      end;

      FConnected := False;
      FLastError := E.Message;
      ErrorCallback := FOnError;
      ErrorMessage := TrFmt('Syncthing.ConnectionAttemptFailedFmt', '连接失败 (第 %d 次尝试): %s', [FConnectionAttempts, E.Message]);
      if Assigned(ErrorCallback) then
        if FDispatchCallbacksOnMainThread then
          TThread.ForceQueue(nil,
            procedure
            begin
              if Assigned(ErrorCallback) then
                ErrorCallback(Self, ErrorMessage);
            end)
        else
          ErrorCallback(Self, ErrorMessage);
    end;
  end;
end;

procedure TSyncthingAPI.Disconnect;
begin
  StopEventListener;
  FConnected := False;
end;

function TSyncthingAPI.IsRunning: Boolean;
begin
  try
    DoGet('/rest/system/ping');
    Result := True;
  except
    Result := TryAdoptRunningConfiguration;
  end;
end;

function TSyncthingAPI.LoadApiKey: Boolean;
var
  CandidateDir: string;
  CandidateKey: string;
begin
  Result := False;

  // 已指定 ConfigPath 时只认这个目录：取不到密钥就明确失败，
  // 不能顺手把 FConfigPath 改到别的实例上去（见 TryAdoptRunningConfiguration）。
  if FConfigPath <> '' then
  begin
    if TryLoadApiKeyFromConfigDir(FConfigPath, CandidateKey) then
    begin
      // 与 DoRequest 的读同锁：并发写 FApiKey 会破坏引用计数
      if Assigned(FHttpLock) then FHttpLock.Enter;
      try
        FApiKey := CandidateKey;
      finally
        if Assigned(FHttpLock) then FHttpLock.Leave;
      end;
      Exit(True);
    end;

    if Assigned(FHttpLock) then FHttpLock.Enter;
    try
      FApiKey := '';
    finally
      if Assigned(FHttpLock) then FHttpLock.Leave;
    end;
    Exit(False);
  end;

  for CandidateDir in GetConfigDirectories do
  begin
    if TryLoadApiKeyFromConfigDir(CandidateDir, CandidateKey) then
    begin
      if Assigned(FHttpLock) then FHttpLock.Enter;
      try
        FConfigPath := CandidateDir;
        FApiKey := CandidateKey;
      finally
        if Assigned(FHttpLock) then FHttpLock.Leave;
      end;
      Exit(True);
    end;
  end;
end;

function TSyncthingAPI.GetSystemStatus: TSTSystemStatus;
var
  Response: string;
  Json: TJSONObject;
begin
  Response := DoGet('/rest/system/status');
  Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
  try
    FSystemStatus.LoadFromJSON(Json);
    Result := FSystemStatus;
  finally
    Json.Free;
  end;
end;

function TSyncthingAPI.GetSystemVersion: string;
var
  Response: string;
  Json: TJSONObject;
begin
  Response := DoGet('/rest/system/version');
  Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
  try
    Result := Json.GetValue<string>('version', '');
  finally
    Json.Free;
  end;
end;

function TSyncthingAPI.Restart: Boolean;
begin
  try
    DoPost('/rest/system/restart');
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.Shutdown: Boolean;
begin
  try
    DoPost('/rest/system/shutdown');
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.GetConfig: TJSONObject;
var
  Response: string;
begin
  Response := DoGet('/rest/config');
  Result := TJSONObject.ParseJSONValue(Response) as TJSONObject;
end;

function TSyncthingAPI.GetDevices: TObjectList<TSTDevice>;
var
  Response: string;
  JsonArray: TJSONArray;
  I: Integer;
  Device: TSTDevice;
  Doc: IXMLDocument;
  ConnectionsJson: TJSONObject;
  DevConn: TJSONObject;
begin
  FLock.Enter;
  try
    FDevices.Clear;
    try
      Response := DoGet('/rest/config/devices');
      JsonArray := TJSONObject.ParseJSONValue(Response) as TJSONArray;
      try
        for I := 0 to JsonArray.Count - 1 do
        begin
          Device := TSTDevice.Create;
          Device.LoadFromJSON(JsonArray.Items[I] as TJSONObject);
          FDevices.Add(Device);
        end;
      finally
        JsonArray.Free;
      end;
    except
      if LoadConfigXml(Doc) then
        LoadDevicesFromConfigXml(Doc)
      else
        raise;
    end;

    // Update live connection state for each device from /rest/system/connections
    try
      Response := DoGet('/rest/system/connections');
      ConnectionsJson := TJSONObject.ParseJSONValue(Response) as TJSONObject;
      try
        if Assigned(ConnectionsJson) then
        begin
          for Device in FDevices do
          begin
            DevConn := ConnectionsJson.GetValue<TJSONObject>('connections.' + Device.DeviceID);
            if Assigned(DevConn) then
            begin
              Device.Connected := DevConn.GetValue<Boolean>('connected', False);
              if Device.Connected then
                Device.ConnectionState := csConnected;
            end;
          end;
        end;
      finally
        ConnectionsJson.Free;
      end;
    except
      // Non-fatal: connection state is best-effort, not critical
    end;

    Result := FDevices;
  finally
    FLock.Leave;
  end;
end;

function TSyncthingAPI.GetFolders: TObjectList<TSTFolder>;
var
  Response: string;
  JsonArray: TJSONArray;
  I: Integer;
  Folder: TSTFolder;
  Doc: IXMLDocument;
begin
  FLock.Enter;
  try
    FFolders.Clear;
    try
      Response := DoGet('/rest/config/folders');
      JsonArray := TJSONObject.ParseJSONValue(Response) as TJSONArray;
      try
        for I := 0 to JsonArray.Count - 1 do
        begin
          Folder := TSTFolder.Create;
          Folder.LoadFromJSON(JsonArray.Items[I] as TJSONObject);
          FFolders.Add(Folder);
        end;
      finally
        JsonArray.Free;
      end;
    except
      if LoadConfigXml(Doc) then
        LoadFoldersFromConfigXml(Doc)
      else
        raise;
    end;
    Result := FFolders;
  finally
    FLock.Leave;
  end;
end;

function TSyncthingAPI.AddDevice(const ADevice: TSTDevice): Boolean;
var
  Json: TJSONObject;
  Addresses: TArray<string>;
begin
  try
    // 运行期写入与配置清洗共用 IsAllowedDeviceAddress：不合规地址不能借 AddDevice 进入运行中配置。
    Addresses := ADevice.Addresses;
    if GetConfigBool('Network.AirGappedMode', False) then
      Addresses := SanitizeDeviceAddressList(Addresses);
    Json := ADevice.ToJSON(Addresses);
    try
      DoPost('/rest/config/devices', Json.ToString);
      Result := True;
    finally
      Json.Free;
    end;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.RemoveDevice(const ADeviceID: string): Boolean;
begin
  try
    DoDelete('/rest/config/devices/' + TNetEncoding.URL.Encode(ADeviceID));
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.UpdateDeviceName(const ADeviceID, ANewName: string): Boolean;
var
  DevicesJson: TJSONArray;
  Response: string;
  I: Integer;
  DevObj: TJSONObject;
begin
  Result := False;
  if ADeviceID = '' then
    Exit;

  FLock.Enter;
  try
    Response := DoGet('/rest/config/devices');
    DevicesJson := TJSONObject.ParseJSONValue(Response) as TJSONArray;
    try
      if DevicesJson = nil then
        Exit;

      for I := 0 to DevicesJson.Count - 1 do
      begin
        DevObj := DevicesJson.Items[I] as TJSONObject;
        if DevObj.GetValue<string>('deviceID', '') = ADeviceID then
        begin
          DevObj.RemovePair('name');
          DevObj.AddPair('name', ANewName);
          Break;
        end;
      end;

      // 将完整数组写回（Syncthing 会持久化到 config.xml）
      DoPost('/rest/config/devices', DevicesJson.ToString);
      Result := True;
    finally
      DevicesJson.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TSyncthingAPI.AddFolder(const AFolder: TSTFolder): Boolean;
var
  Json: TJSONObject;
begin
  try
    Json := AFolder.ToJSON;
    try
      DoPost('/rest/config/folders', Json.ToString);
      Result := True;
    finally
      Json.Free;
    end;
  except
    Result := AddFolderViaConfigXml(AFolder);
  end;
end;

function TSyncthingAPI.RemoveFolder(const AFolderID: string): Boolean;
begin
  try
    DoDelete('/rest/config/folders/' + TNetEncoding.URL.Encode(AFolderID));
    Result := True;
  except
    Result := RemoveFolderViaConfigXml(AFolderID);
  end;
end;

function TSyncthingAPI.UpdateFolder(const AFolder: TSTFolder): Boolean;
var
  Json: TJSONObject;
begin
  try
    Json := AFolder.ToJSON;
    try
      DoPut('/rest/config/folders/' + TNetEncoding.URL.Encode(AFolder.FolderID), Json.ToString);
      Result := True;
    finally
      Json.Free;
    end;
  except
    Result := UpdateFolderViaConfigXml(AFolder);
  end;
end;

// 注意: 调用者负责释放返回的 TSTFolderStatus 对象
function TSyncthingAPI.GetFolderStatus(const AFolderID: string): TSTFolderStatus;
var
  Response: string;
  Json: TJSONObject;
begin
  Result := TSTFolderStatus.Create;
  try
    Response := DoGet('/rest/db/status?folder=' + TNetEncoding.URL.Encode(AFolderID));
    Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
    try
      Result.LoadFromJSON(Json);
    finally
      Json.Free;
    end;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

function TSyncthingAPI.GetConnectionStatus(const ADeviceID: string): TJSONObject;
var
  Response: string;
  Json: TJSONObject;
begin
  Response := DoGet('/rest/system/connections');
  Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
  try
    Result := Json.GetValue<TJSONObject>('connections.' + ADeviceID);
    if Assigned(Result) then
      Result := TJSONObject(Result.Clone)
    else
      Result := TJSONObject.Create;
  finally
    Json.Free;
  end;
end;

function TSyncthingAPI.GetCompletion(const ADeviceID, AFolderID: string): Double;
var
  Response: string;
  Json: TJSONObject;
begin
  Response := DoGet('/rest/db/completion?device=' + TNetEncoding.URL.Encode(ADeviceID) + 
                    '&folder=' + TNetEncoding.URL.Encode(AFolderID));
  Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
  try
    Result := Json.GetValue<Double>('completion', 0);
  finally
    Json.Free;
  end;
end;

function TSyncthingAPI.ScanFolder(const AFolderID: string): Boolean;
begin
  try
    DoPost('/rest/db/scan?folder=' + TNetEncoding.URL.Encode(AFolderID));
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.PauseDevice(const ADeviceID: string): Boolean;
begin
  try
    DoPost('/rest/system/pause?device=' + TNetEncoding.URL.Encode(ADeviceID));
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.ResumeDevice(const ADeviceID: string): Boolean;
begin
  try
    DoPost('/rest/system/resume?device=' + TNetEncoding.URL.Encode(ADeviceID));
    Result := True;
  except
    Result := False;
  end;
end;

function TSyncthingAPI.PauseFolder(const AFolderID: string): Boolean;
var
  Folder, TargetFolder: TSTFolder;
begin
  Result := False;
  TargetFolder := nil;
  if FFolders.Count = 0 then
    GetFolders;
  FLock.Enter;
  try
    for Folder in FFolders do
    begin
      if Folder.FolderID = AFolderID then
      begin
        Folder.Paused := True;
        TargetFolder := Folder;
        Break;
      end;
    end;
  finally
    FLock.Leave;
  end;
  if not Assigned(TargetFolder) then
  begin
    GetFolders;
    FLock.Enter;
    try
      for Folder in FFolders do
      begin
        if Folder.FolderID = AFolderID then
        begin
          Folder.Paused := True;
          TargetFolder := Folder;
          Break;
        end;
      end;
    finally
      FLock.Leave;
    end;
  end;
  if Assigned(TargetFolder) then
    Result := UpdateFolder(TargetFolder)
  else
    Result := SetFolderPausedViaConfigXml(AFolderID, True);
end;

function TSyncthingAPI.ResumeFolder(const AFolderID: string): Boolean;
var
  Folder, TargetFolder: TSTFolder;
begin
  Result := False;
  TargetFolder := nil;
  if FFolders.Count = 0 then
    GetFolders;
  FLock.Enter;
  try
    for Folder in FFolders do
    begin
      if Folder.FolderID = AFolderID then
      begin
        Folder.Paused := False;
        TargetFolder := Folder;
        Break;
      end;
    end;
  finally
    FLock.Leave;
  end;
  if not Assigned(TargetFolder) then
  begin
    GetFolders;
    FLock.Enter;
    try
      for Folder in FFolders do
      begin
        if Folder.FolderID = AFolderID then
        begin
          Folder.Paused := False;
          TargetFolder := Folder;
          Break;
        end;
      end;
    finally
      FLock.Leave;
    end;
  end;
  if Assigned(TargetFolder) then
    Result := UpdateFolder(TargetFolder)
  else
    Result := SetFolderPausedViaConfigXml(AFolderID, False);
end;

procedure TSyncthingAPI.StartEventListener;
var
  ListenerThread: TSyncthingEventListenerThread;
begin
  if Assigned(FEventThread) then
  begin
    if FEventThread is TSyncthingEventListenerThread then
      TSyncthingEventListenerThread(FEventThread).UpdateCallbacks(Self, FOnEvent,
        FOnError, FDispatchCallbacksOnMainThread);
    Exit;
  end;

  ListenerThread := TSyncthingEventListenerThread.Create(
    FBaseURL,
    FApiKey,
    FLastEventID,
    Self,
    FOnEvent,
    FOnError,
    FDispatchCallbacksOnMainThread);
  FEventThread := ListenerThread;
  ListenerThread.Start;
end;

procedure TSyncthingAPI.StopEventListener;
var
  EventThread: TThread;
  ListenerThread: TSyncthingEventListenerThread;
begin
  EventThread := FEventThread;
  if not Assigned(EventThread) then
    Exit;

  FEventThread := nil;
  if EventThread is TSyncthingEventListenerThread then
  begin
    ListenerThread := TSyncthingEventListenerThread(EventThread);
    FLastEventID := ListenerThread.LastEventID;
    ListenerThread.RequestStop;
    ListenerThread.DetachCallbacks;
  end;
  
  try
    TThread.RemoveQueuedEvents(EventThread);
  except
  end;

  if WaitForEventThreadToStop(EventThread, EVENT_STOP_WAIT_MS) then
    EventThread.Free
  else
    EventThread.FreeOnTerminate := True;
end;


initialization
  // XML 解析改用非 COM 的 Omni XML DOM vendor。
  // Windows 上 Delphi 默认的 XML DOM vendor 是基于 COM 的 MSXML，要求调用线程先做过
  // CoInitialize；而本模块的 XML 解析会从 Agent 暖机线程（TThread.CreateAnonymousThread，
  // 不做 COM 初始化）走到 —— 实测即进程级 Runtime error 216 的根因：
  // "有 syncthing-config 就解析 XML → 必崩；没有就不解析 → 不崩"。
  // Omni XML 是纯 Pascal 实现，无 COM/线程归属依赖，从任何线程用都安全。
  try
    // DefaultDOMVendor 是字符串（vendor 名），不是 TDOMVendor 对象
    DefaultDOMVendor := 'Omni XML';
  except
    // 取不到就保持原默认；此时后台线程解析 XML 仍可能崩，但不应影响主流程启动
  end;

end.
