unit uSyncthingAPI;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Net.HttpClient,
  System.Net.URLClient, System.Generics.Collections, System.SyncObjs,
  uSyncthingModels;

type
  TSyncthingAPIError = class(Exception);
  
  TOnSyncthingEvent = procedure(Sender: TObject; const AEvent: TSTEvent) of object;
  TOnSyncthingError = procedure(Sender: TObject; const AError: string) of object;
  TOnSyncthingConnected = procedure(Sender: TObject) of object;
  
  TSyncthingAPI = class
  private
    FBaseURL: string;
    FApiKey: string;
    FHttpClient: THTTPClient;
    FConnected: Boolean;
    FSystemStatus: TSTSystemStatus;
    FDevices: TObjectList<TSTDevice>;
    FFolders: TObjectList<TSTFolder>;
    FEventThread: TThread;
    FLastEventID: Int64;
    FStopEvents: Boolean;
    FLock: TCriticalSection;
    FMaxRetries: Integer;
    FRetryDelayMs: Integer;
    FLastError: string;
    FConnectionAttempts: Integer;
    
    // 事件
    FOnEvent: TOnSyncthingEvent;
    FOnError: TOnSyncthingError;
    FOnConnected: TOnSyncthingConnected;
    
    function DoRequest(const AMethod, APath: string; const ABody: string = ''): string;
    function DoRequestWithRetry(const AMethod, APath: string; const ABody: string = ''): string;
    function DoPost(const APath: string; const ABody: string = ''): string;
    function DoPut(const APath: string; const ABody: string): string;
    function DoDelete(const APath: string): string;
    procedure StartEventListener;
    procedure StopEventListener;
    procedure ProcessEvents(const AEventsJson: string);
  public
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
    
    // 属性
    property BaseURL: string read FBaseURL write FBaseURL;
    property ApiKey: string read FApiKey write FApiKey;
    property Connected: Boolean read FConnected;
    property SystemStatus: TSTSystemStatus read FSystemStatus;
    property Devices: TObjectList<TSTDevice> read FDevices;
    property Folders: TObjectList<TSTFolder> read FFolders;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property RetryDelayMs: Integer read FRetryDelayMs write FRetryDelayMs;
    property LastError: string read FLastError;
    property ConnectionAttempts: Integer read FConnectionAttempts;
    
    // 事件
    property OnEvent: TOnSyncthingEvent read FOnEvent write FOnEvent;
    property OnError: TOnSyncthingError read FOnError write FOnError;
    property OnConnected: TOnSyncthingConnected read FOnConnected write FOnConnected;
  end;

implementation

uses
  System.IOUtils, System.NetEncoding, UniBase.i18n, uNetworkResilience
  {$IFDEF MSWINDOWS}
  , Winapi.Windows
  {$ENDIF};

{ TSyncthingAPI }

constructor TSyncthingAPI.Create(const ABaseURL: string; const AApiKey: string);
begin
  inherited Create;
  FBaseURL := ABaseURL;
  FApiKey := AApiKey;
  FConnected := False;
  FLastEventID := 0;
  FStopEvents := True;
  FMaxRetries := 3;
  FRetryDelayMs := 1000;
  FLastError := '';
  FConnectionAttempts := 0;
  
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := 5000;
  FHttpClient.ResponseTimeout := 30000;
  
  FSystemStatus := TSTSystemStatus.Create;
  FDevices := TObjectList<TSTDevice>.Create(True);
  FFolders := TObjectList<TSTFolder>.Create(True);
  FLock := TCriticalSection.Create;
end;

destructor TSyncthingAPI.Destroy;
begin
  StopEventListener;
  FreeAndNil(FLock);
  FreeAndNil(FFolders);
  FreeAndNil(FDevices);
  FreeAndNil(FSystemStatus);
  FreeAndNil(FHttpClient);
  inherited;
end;

function TSyncthingAPI.DoRequest(const AMethod, APath: string; const ABody: string): string;
var
  Response: IHTTPResponse;
  URL: string;
  Content: TStringStream;
  Headers: TArray<TNameValuePair>;
begin
  URL := FBaseURL + APath;
  
  SetLength(Headers, 1);
  Headers[0] := TNameValuePair.Create('X-API-Key', FApiKey);
  
  Content := nil;
  try
    if ABody <> '' then
    begin
      Content := TStringStream.Create(ABody, TEncoding.UTF8);
      SetLength(Headers, 2);
      Headers[1] := TNameValuePair.Create('Content-Type', 'application/json');
    end;
    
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
    
    if Response.StatusCode >= 400 then
      raise TSyncthingAPIError.CreateFmt('HTTP Error %d: %s', [Response.StatusCode, Response.StatusText]);
    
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
      raise TSyncthingAPIError.CreateFmt(T('Syncthing.RequestFailedRetryFmt'), [FMaxRetries, FLastError]);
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
begin
  Result := False;
  Inc(FConnectionAttempts);
  
  try
    // 使用不带重试的请求检测连接
    Response := DoRequest('GET', '/rest/system/status');
    Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
    try
      if Assigned(Json) then
      begin
        FSystemStatus.LoadFromJSON(Json);
        FConnected := True;
        FLastError := '';
        FConnectionAttempts := 0;  // 重置连接尝试计数
        Result := True;
        
        // 加载设备和文件夹
        GetDevices;
        GetFolders;
        
        // 启动事件监听
        StartEventListener;
        
        if Assigned(FOnConnected) then
          FOnConnected(Self);
      end;
    finally
      Json.Free;
    end;
  except
    on E: Exception do
    begin
      FConnected := False;
      FLastError := E.Message;
      if Assigned(FOnError) then
        FOnError(Self, TFmt('Syncthing.ConnectionAttemptFailedFmt', [FConnectionAttempts, E.Message]));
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
    Result := False;
  end;
end;

function TSyncthingAPI.LoadApiKey: Boolean;
var
  ConfigPath: string;
  ConfigXml: TStringList;
  I: Integer;
  Line: string;
begin
  Result := False;
  
  // Syncthing 配置文件路径
  ConfigPath := TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing\config.xml');
  
  if not TFile.Exists(ConfigPath) then
    Exit;
  
  ConfigXml := TStringList.Create;
  try
    ConfigXml.LoadFromFile(ConfigPath);
    for I := 0 to ConfigXml.Count - 1 do
    begin
      Line := ConfigXml[I];
      if Pos('<apikey>', Line) > 0 then
      begin
        FApiKey := Copy(Line, Pos('<apikey>', Line) + 8, 
                        Pos('</apikey>', Line) - Pos('<apikey>', Line) - 8);
        Result := FApiKey <> '';
        Break;
      end;
    end;
  finally
    ConfigXml.Free;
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
begin
  FLock.Enter;
  try
    FDevices.Clear;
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
begin
  FLock.Enter;
  try
    FFolders.Clear;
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
    Result := FFolders;
  finally
    FLock.Leave;
  end;
end;

function TSyncthingAPI.AddDevice(const ADevice: TSTDevice): Boolean;
var
  Json: TJSONObject;
begin
  try
    Json := ADevice.ToJSON;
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
    Result := False;
  end;
end;

function TSyncthingAPI.RemoveFolder(const AFolderID: string): Boolean;
begin
  try
    DoDelete('/rest/config/folders/' + TNetEncoding.URL.Encode(AFolderID));
    Result := True;
  except
    Result := False;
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
    Result := False;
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
  if Assigned(TargetFolder) then
    Result := UpdateFolder(TargetFolder);
end;

function TSyncthingAPI.ResumeFolder(const AFolderID: string): Boolean;
var
  Folder, TargetFolder: TSTFolder;
begin
  Result := False;
  TargetFolder := nil;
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
  if Assigned(TargetFolder) then
    Result := UpdateFolder(TargetFolder);
end;

procedure TSyncthingAPI.StartEventListener;
begin
  if Assigned(FEventThread) then Exit;
  
  FStopEvents := False;
  FEventThread := TThread.CreateAnonymousThread(
    procedure
    var
      Response: string;
    begin
      while not FStopEvents do
      begin
        try
          // 降低长轮询超时，确保退出时 StopEventListener 能在几秒内结束线程
          // 降低长轮询超时，确保退出时 StopEventListener 能更快结束
          Response := DoGet('/rest/events?since=' + IntToStr(FLastEventID) + '&timeout=2');
          ProcessEvents(Response);
        except
          on E: Exception do
          begin
            if not FStopEvents and Assigned(FOnError) then
            begin
              // 捕获局部变量避免 Self 被释放后 UAF
              var LCallback := FOnError;
              var LMsg := E.Message;
              var LSelf := Self;
              TThread.Queue(nil, procedure
              begin
                if Assigned(LCallback) then
                  LCallback(LSelf, LMsg);
              end);
            end;
            Sleep(5000);  // 出错后等待重试
          end;
        end;
      end;
    end
  );
  FEventThread.FreeOnTerminate := False;
  FEventThread.Start;
end;

procedure TSyncthingAPI.StopEventListener;
const
  MAX_WAIT_MS = 3000; // 最多等待3秒，避免主线程长时间阻塞
var
  WaitResult: DWORD;
begin
  FStopEvents := True;
  if Assigned(FEventThread) then
  begin
    FEventThread.Terminate;
    // 非阻塞等待，最多等待 MAX_WAIT_MS 毫秒
    WaitResult := WaitForSingleObject(FEventThread.Handle, MAX_WAIT_MS);
    if WaitResult = WAIT_TIMEOUT then
    begin
      // 线程未在预期时间内结束（可能被 HTTP 请求阻塞）
      // 兜底强制终止，避免进程退出时被后台线程拖住
      try
        TerminateThread(FEventThread.Handle, 0);
      except
      end;
      try
        FreeAndNil(FEventThread);
      except
        FEventThread := nil;
      end;
    end
    else
    begin
      // 正常结束，释放线程
      FreeAndNil(FEventThread);
    end;
  end;
end;

procedure TSyncthingAPI.ProcessEvents(const AEventsJson: string);
var
  JsonArray: TJSONArray;
  I: Integer;
  Event: TSTEvent;
  EventCopy: TSTEvent;
begin
  JsonArray := TJSONObject.ParseJSONValue(AEventsJson) as TJSONArray;
  if not Assigned(JsonArray) then Exit;
  
  try
    for I := 0 to JsonArray.Count - 1 do
    begin
      Event := TSTEvent.Create;
      try
        Event.LoadFromJSON(JsonArray.Items[I] as TJSONObject);
        FLastEventID := Event.ID;
        
        if Assigned(FOnEvent) then
        begin
          // 创建事件副本供异步处理
          EventCopy := TSTEvent.Create;
          EventCopy.CopyFrom(Event);
          
          TThread.Queue(nil,
            procedure
            var
              LocalEvent: TSTEvent;
            begin
              LocalEvent := EventCopy;
              try
                FOnEvent(Self, LocalEvent);
              finally
                LocalEvent.Free;
              end;
            end);
        end;
      finally
        Event.Free;
      end;
    end;
  finally
    JsonArray.Free;
  end;
end;

end.
