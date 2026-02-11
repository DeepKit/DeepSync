unit uSyncthingRelay;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections,
  System.SyncObjs, Winapi.Windows, Winapi.Winsock2,
  uSyncthingAPI, uSyncthingModels;

type
  TDeviceConnectionInfo = record
    DeviceID: string;
    DeviceName: string;
    Address: string;       // 实际连接地址，如 "tcp://1.2.3.4:22000"
    Connected: Boolean;
    IsRelay: Boolean;      // 是否通过 Relay 连接
    Paused: Boolean;
  end;

  TOnConnectionLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnDataReceived = procedure(Sender: TObject; Data: TBytes) of object;
  TOnConnectionStateChanged = procedure(Sender: TObject; Connected: Boolean) of object;

  { TSyncthingDeviceLocator - 获取 Syncthing 设备的连接地址 }
  TSyncthingDeviceLocator = class
  private
    FSyncthingAPI: TSyncthingAPI;
    FOwnsAPI: Boolean;
    FOnLog: TOnConnectionLog;
    procedure DoLog(const Msg: string);
  public
    constructor Create(AAPI: TSyncthingAPI = nil);
    destructor Destroy; override;
    
    function GetConnectedDevices: TArray<TDeviceConnectionInfo>;
    function GetDeviceAddress(const ADeviceID: string): string;
    function GetDeviceAddressEx(const ADeviceID: string; out AInfo: TDeviceConnectionInfo): Boolean;
    function IsDeviceConnected(const ADeviceID: string): Boolean;
    function ExtractIPPort(const AAddress: string; out AIP: string; out APort: Word): Boolean;
    
    property SyncthingAPI: TSyncthingAPI read FSyncthingAPI;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

  { TDirectConnection - 直接 TCP 连接（复用 Syncthing 打通的地址） }
  TDirectConnection = class
  private
    FSocket: Winapi.Winsock2.TSocket;
    FConnected: Boolean;
    FReceiveThread: TThread;
    FRunning: Boolean;
    FRemoteIP: string;
    FRemotePort: Word;
    FLocalPort: Word;
    FIsServer: Boolean;
    
    FOnDataReceived: TOnDataReceived;
    FOnStateChanged: TOnConnectionStateChanged;
    FOnLog: TOnConnectionLog;
    
    procedure DoLog(const Msg: string);
    procedure DoStateChanged(AConnected: Boolean);
    procedure ReceiveLoop;
    class procedure InitWinsock;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Connect(const AIP: string; APort: Word; ALocalPort: Word = 0): Boolean;
    function Listen(APort: Word): Boolean;
    function Accept(ATimeoutMs: Integer = 5000): Boolean;
    procedure Disconnect;
    function Send(const AData: TBytes): Boolean;
    
    property Connected: Boolean read FConnected;
    property RemoteIP: string read FRemoteIP;
    property RemotePort: Word read FRemotePort;
    property LocalPort: Word read FLocalPort;
    
    property OnDataReceived: TOnDataReceived read FOnDataReceived write FOnDataReceived;
    property OnStateChanged: TOnConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

  { TSyncthingScreenShareBridge - 基于 Syncthing 的屏幕共享桥接 }
  TSyncthingScreenShareBridge = class
  private
    FLocator: TSyncthingDeviceLocator;
    FConnection: TDirectConnection;
    FServerMode: Boolean;
    FServerRunning: Boolean;  // 用于控制后台线程退出
    FAcceptThread: TThread;   // 后台接受连接的线程
    FListenPort: Word;
    FTargetDeviceID: string;
    
    FOnDataReceived: TOnDataReceived;
    FOnStateChanged: TOnConnectionStateChanged;
    FOnLog: TOnConnectionLog;
    
    procedure DoLog(const Msg: string);
    procedure HandleDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleStateChanged(Sender: TObject; Connected: Boolean);
    function GetConnected: Boolean;
  public
    constructor Create(AAPI: TSyncthingAPI);
    destructor Destroy; override;
    
    // 服务端模式：等待连接
    function StartServer(AListenPort: Word = 9528): Boolean;
    
    // 客户端模式：连接到指定设备
    function ConnectToDevice(const ADeviceID: string; APort: Word = 9528): Boolean;
    
    procedure Stop;
    function Send(const AData: TBytes): Boolean;
    
    function GetAvailableDevices: TArray<TDeviceConnectionInfo>;
    
    property Connected: Boolean read GetConnected;
    property ServerMode: Boolean read FServerMode;
    property TargetDeviceID: string read FTargetDeviceID;
    
    property OnDataReceived: TOnDataReceived read FOnDataReceived write FOnDataReceived;
    property OnStateChanged: TOnConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

const
  SCREEN_SHARE_PORT = 9528;

implementation

uses
  UniBase.i18n;

{ TSyncthingDeviceLocator }

constructor TSyncthingDeviceLocator.Create(AAPI: TSyncthingAPI);
begin
  inherited Create;
  if Assigned(AAPI) then
  begin
    FSyncthingAPI := AAPI;
    FOwnsAPI := False;
  end
  else
  begin
    FSyncthingAPI := TSyncthingAPI.Create;
    FSyncthingAPI.LoadApiKey;
    FOwnsAPI := True;
  end;
end;

destructor TSyncthingDeviceLocator.Destroy;
begin
  if FOwnsAPI then
    FreeAndNil(FSyncthingAPI);
  inherited;
end;

procedure TSyncthingDeviceLocator.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

function TSyncthingDeviceLocator.GetConnectedDevices: TArray<TDeviceConnectionInfo>;
var
  Response: string;
  Json, Connections, DevConn: TJSONObject;
  Pair: TJSONPair;
  Info: TDeviceConnectionInfo;
  List: TList<TDeviceConnectionInfo>;
  Device: TSTDevice;
begin
  List := TList<TDeviceConnectionInfo>.Create;
  try
    try
      // 获取所有连接状态
      Response := FSyncthingAPI.DoGet('/rest/system/connections');
      Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
      try
        Connections := Json.GetValue<TJSONObject>('connections');
        if Assigned(Connections) then
        begin
          for Pair in Connections do
          begin
            DevConn := Pair.JsonValue as TJSONObject;
            
            Info.DeviceID := Pair.JsonString.Value;
            Info.Address := DevConn.GetValue<string>('address', '');
            Info.Connected := DevConn.GetValue<Boolean>('connected', False);
            Info.Paused := DevConn.GetValue<Boolean>('paused', False);
            Info.IsRelay := Pos('relay://', LowerCase(Info.Address)) > 0;
            
            // 获取设备名称
            Info.DeviceName := Info.DeviceID;
            for Device in FSyncthingAPI.Devices do
            begin
              if Device.DeviceID = Info.DeviceID then
              begin
                Info.DeviceName := Device.Name;
                Break;
              end;
            end;
            
            // 只添加已连接的设备
            if Info.Connected then
            begin
              DoLog(TFmt('ScreenShare.DeviceFoundFmt', [Info.DeviceName, Info.DeviceID, Info.Address]));
              List.Add(Info);
            end;
          end;
        end;
      finally
        Json.Free;
      end;
    except
      on E: Exception do
        DoLog(TFmt('ScreenShare.GetDeviceListFailedFmt', [E.Message]));
    end;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncthingDeviceLocator.GetDeviceAddress(const ADeviceID: string): string;
var
  Info: TDeviceConnectionInfo;
begin
  if GetDeviceAddressEx(ADeviceID, Info) then
    Result := Info.Address
  else
    Result := '';
end;

function TSyncthingDeviceLocator.GetDeviceAddressEx(const ADeviceID: string; 
  out AInfo: TDeviceConnectionInfo): Boolean;
var
  Response: string;
  Json, Connections, DevConn: TJSONObject;
begin
  Result := False;
  
  try
    Response := FSyncthingAPI.DoGet('/rest/system/connections');
    Json := TJSONObject.ParseJSONValue(Response) as TJSONObject;
    try
      Connections := Json.GetValue<TJSONObject>('connections');
      if Assigned(Connections) then
      begin
        DevConn := Connections.GetValue<TJSONObject>(ADeviceID);
        if Assigned(DevConn) then
        begin
          AInfo.DeviceID := ADeviceID;
          AInfo.Address := DevConn.GetValue<string>('address', '');
          AInfo.Connected := DevConn.GetValue<Boolean>('connected', False);
          AInfo.Paused := DevConn.GetValue<Boolean>('paused', False);
          AInfo.IsRelay := Pos('relay://', LowerCase(AInfo.Address)) > 0;
          
          Result := AInfo.Connected and (AInfo.Address <> '');
          
          DoLog(TFmt('ScreenShare.DeviceAddressFmt',
            [ADeviceID, AInfo.Address, BoolToStr(AInfo.IsRelay, True)]));
        end;
      end;
    finally
      Json.Free;
    end;
  except
    on E: Exception do
      DoLog(TFmt('ScreenShare.GetDeviceAddressFailedFmt', [E.Message]));
  end;
end;

function TSyncthingDeviceLocator.IsDeviceConnected(const ADeviceID: string): Boolean;
var
  Info: TDeviceConnectionInfo;
begin
  Result := GetDeviceAddressEx(ADeviceID, Info) and Info.Connected;
end;

function TSyncthingDeviceLocator.ExtractIPPort(const AAddress: string; 
  out AIP: string; out APort: Word): Boolean;
var
  Addr: string;
  ColonPos: Integer;
begin
  Result := False;
  AIP := '';
  APort := 0;
  
  // 格式: tcp://192.168.1.100:22000 或 relay://...
  Addr := AAddress;
  
  // 移除协议前缀
  if Pos('tcp://', LowerCase(Addr)) = 1 then
    Delete(Addr, 1, 6)
  else if Pos('quic://', LowerCase(Addr)) = 1 then
    Delete(Addr, 1, 7)
  else if Pos('relay://', LowerCase(Addr)) = 1 then
  begin
    // Relay 地址需要特殊处理
    DoLog(TFmt('ScreenShare.RelayAddressNotSupportedFmt', [AAddress]));
    Exit;
  end;
  
  // 处理 IPv6 地址 [::1]:22000
  if (Length(Addr) > 0) and (Addr[1] = '[') then
  begin
    ColonPos := Pos(']:', Addr);
    if ColonPos > 0 then
    begin
      AIP := Copy(Addr, 2, ColonPos - 2);
      APort := StrToIntDef(Copy(Addr, ColonPos + 2, MaxInt), 0);
      Result := (AIP <> '') and (APort > 0);
    end;
  end
  else
  begin
    // IPv4 地址
    ColonPos := LastDelimiter(':', Addr);
    if ColonPos > 0 then
    begin
      AIP := Copy(Addr, 1, ColonPos - 1);
      APort := StrToIntDef(Copy(Addr, ColonPos + 1, MaxInt), 0);
      Result := (AIP <> '') and (APort > 0);
    end;
  end;
  
  if Result then
    DoLog(TFmt('ScreenShare.ParseAddressFmt', [AAddress, AIP, APort]));
end;

{ TDirectConnection }

var
  GWinsockInitialized: Boolean = False;

class procedure TDirectConnection.InitWinsock;
var
  WSAData: TWSAData;
begin
  if not GWinsockInitialized then
  begin
    if WSAStartup($0202, WSAData) = 0 then
      GWinsockInitialized := True;
  end;
end;

constructor TDirectConnection.Create;
begin
  inherited Create;
  InitWinsock;
  FSocket := INVALID_SOCKET;
  FConnected := False;
  FRunning := False;
  FIsServer := False;
end;

destructor TDirectConnection.Destroy;
begin
  Disconnect;
  inherited;
end;

procedure TDirectConnection.DoLog(const Msg: string);
var
  LMsg: string;
  LCallback: TOnConnectionLog;
  LSelf: TDirectConnection;
begin
  if Assigned(FOnLog) then
  begin
    LMsg := Msg;
    LCallback := FOnLog;
    LSelf := Self;
    TThread.Queue(nil, procedure
    begin
      LCallback(LSelf, LMsg);
    end);
  end;
end;

procedure TDirectConnection.DoStateChanged(AConnected: Boolean);
var
  LConnected: Boolean;
  LCallback: TOnConnectionStateChanged;
  LSelf: TDirectConnection;
begin
  if Assigned(FOnStateChanged) then
  begin
    LConnected := AConnected;
    LCallback := FOnStateChanged;
    LSelf := Self;
    TThread.Queue(nil, procedure
    begin
      LCallback(LSelf, LConnected);
    end);
  end;
end;

function TDirectConnection.Connect(const AIP: string; APort: Word; ALocalPort: Word): Boolean;
var
  Addr: TSockAddrIn;
  LocalAddr: TSockAddrIn;
begin
  Result := False;
  
  try
    Disconnect;
    
    FSocket := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FSocket = INVALID_SOCKET then
    begin
      DoLog(T('ScreenShare.SocketCreateFailed'));
      Exit;
    end;
    
    // 绑定本地端口（如果指定）
    if ALocalPort > 0 then
    begin
      FillChar(LocalAddr, SizeOf(LocalAddr), 0);
      LocalAddr.sin_family := AF_INET;
      LocalAddr.sin_port := htons(ALocalPort);
      LocalAddr.sin_addr.S_addr := INADDR_ANY;
      
      if bind(FSocket, TSockAddr(LocalAddr), SizeOf(LocalAddr)) <> 0 then
      begin
        DoLog(TFmt('ScreenShare.BindLocalPortFailedFmt', [ALocalPort]));
        closesocket(FSocket);
        FSocket := INVALID_SOCKET;
        Exit;
      end;
      FLocalPort := ALocalPort;
    end;
    
    // 连接远程地址
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(APort);
    Addr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(AIP)));
    
    if Winapi.Winsock2.connect(FSocket, TSockAddr(Addr), SizeOf(Addr)) <> 0 then
    begin
      DoLog(TFmt('ScreenShare.ConnectToHostFailedFmt', [AIP, APort, WSAGetLastError]));
      closesocket(FSocket);
      FSocket := INVALID_SOCKET;
      Exit;
    end;
    
    FRemoteIP := AIP;
    FRemotePort := APort;
    FConnected := True;
    FIsServer := False;
    
    DoLog(TFmt('ScreenShare.ClientConnectedFmt', [AIP, APort]));
    DoStateChanged(True);
    
    // 启动接收线程
    FRunning := True;
    FReceiveThread := TThread.CreateAnonymousThread(ReceiveLoop);
    FReceiveThread.FreeOnTerminate := False;
    FReceiveThread.Start;
    
    Result := True;
  except
    on E: Exception do
    begin
      DoLog(TFmt('ScreenShare.ConnectFailedFmt', [E.Message]));
      FConnected := False;
    end;
  end;
end;

function TDirectConnection.Listen(APort: Word): Boolean;
var
  Addr: TSockAddrIn;
begin
  Result := False;
  
  try
    Disconnect;
    
    FSocket := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FSocket = INVALID_SOCKET then
    begin
      DoLog(T('ScreenShare.SocketCreateFailed'));
      Exit;
    end;
    
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(APort);
    Addr.sin_addr.S_addr := INADDR_ANY;
    
    if bind(FSocket, TSockAddr(Addr), SizeOf(Addr)) <> 0 then
    begin
      DoLog(TFmt('ScreenShare.BindPortFailedFmt', [APort]));
      closesocket(FSocket);
      FSocket := INVALID_SOCKET;
      Exit;
    end;
    
    if Winapi.Winsock2.listen(FSocket, 5) <> 0 then
    begin
      DoLog(T('ScreenShare.ListenFailed'));
      closesocket(FSocket);
      FSocket := INVALID_SOCKET;
      Exit;
    end;
    
    FLocalPort := APort;
    FIsServer := True;
    DoLog(TFmt('ScreenShare.ListeningPortFmt', [APort]));
    
    Result := True;
  except
    on E: Exception do
      DoLog(TFmt('ScreenShare.ListenFailedFmt', [E.Message]));
  end;
end;

function TDirectConnection.Accept(ATimeoutMs: Integer): Boolean;
var
  ClientSocket: Winapi.Winsock2.TSocket;
  ClientAddr: TSockAddrIn;
  AddrLen: Integer;
  FDSet: TFDSet;
  Timeout: TTimeVal;
  SelectResult: Integer;
begin
  Result := False;
  
  try
    // 使用 select 实现超时
    FD_ZERO(FDSet);
    _FD_SET(FSocket, FDSet);
    Timeout.tv_sec := ATimeoutMs div 1000;
    Timeout.tv_usec := (ATimeoutMs mod 1000) * 1000;
    
    SelectResult := select(0, @FDSet, nil, nil, @Timeout);
    if SelectResult <= 0 then
      Exit;
    
    AddrLen := SizeOf(ClientAddr);
    ClientSocket := Winapi.Winsock2.accept(FSocket, @ClientAddr, @AddrLen);
    if ClientSocket <> INVALID_SOCKET then
    begin
      // 关闭监听 socket，保留客户端 socket
      closesocket(FSocket);
      FSocket := ClientSocket;
      
      FRemoteIP := string(inet_ntoa(ClientAddr.sin_addr));
      FRemotePort := ntohs(ClientAddr.sin_port);
      FConnected := True;
      FIsServer := False;
      
      DoLog(TFmt('ScreenShare.AcceptedConnectionFmt', [FRemoteIP, FRemotePort]));
      DoStateChanged(True);
      
      // 启动接收线程
      FRunning := True;
      FReceiveThread := TThread.CreateAnonymousThread(ReceiveLoop);
      FReceiveThread.FreeOnTerminate := False;
      FReceiveThread.Start;
      
      Result := True;
    end;
  except
    on E: Exception do
      DoLog(TFmt('ScreenShare.AcceptFailedFmt', [E.Message]));
  end;
end;

procedure TDirectConnection.Disconnect;
begin
  FRunning := False;
  FConnected := False;
  
  if Assigned(FReceiveThread) then
  begin
    FReceiveThread.Terminate;
    FReceiveThread.WaitFor;
    FreeAndNil(FReceiveThread);
  end;
  
  if FSocket <> INVALID_SOCKET then
  begin
    closesocket(FSocket);
    FSocket := INVALID_SOCKET;
  end;
  
  DoStateChanged(False);
end;

function TDirectConnection.Send(const AData: TBytes): Boolean;
var
  Sent, Total, Remaining: Integer;
begin
  Result := False;
  if not FConnected or (FSocket = INVALID_SOCKET) then Exit;
  
  try
    Total := 0;
    Remaining := Length(AData);
    
    while Remaining > 0 do
    begin
      Sent := Winapi.Winsock2.send(FSocket, AData[Total], Remaining, 0);
      if Sent <= 0 then
      begin
        DoLog(TFmt('ScreenShare.SendFailedFmt', [IntToStr(WSAGetLastError)]));
        Break;
      end;
      Inc(Total, Sent);
      Dec(Remaining, Sent);
    end;
    
    Result := (Remaining = 0);
  except
    on E: Exception do
    begin
      DoLog(TFmt('ScreenShare.SendFailedFmt', [E.Message]));
      Disconnect;
    end;
  end;
end;

procedure TDirectConnection.ReceiveLoop;
var
  Buffer, Data: TBytes;
  Received: Integer;
  LCallback: TOnDataReceived;
  LSelf: TDirectConnection;
begin
  SetLength(Buffer, 65536);
  
  while FRunning and FConnected and (FSocket <> INVALID_SOCKET) do
  begin
    try
      Received := recv(FSocket, Buffer[0], Length(Buffer), 0);
      if Received > 0 then
      begin
        if Assigned(FOnDataReceived) then
        begin
          SetLength(Data, Received);
          Move(Buffer[0], Data[0], Received);
          LCallback := FOnDataReceived;
          LSelf := Self;
          
          TThread.Queue(nil, procedure
          begin
            LCallback(LSelf, Data);
          end);
        end;
      end
      else if Received = 0 then
      begin
        DoLog(T('ScreenShare.ConnectionClosed'));
        Break;
      end
      else
      begin
        // recv 返回负数表示错误
        if FRunning then
          DoLog(TFmt('ScreenShare.ReceiveErrorFmt', [IntToStr(WSAGetLastError)]));
        Break;
      end;
    except
      on E: Exception do
      begin
        if FRunning then
          DoLog(TFmt('ScreenShare.ReceiveErrorFmt', [E.Message]));
        Break;
      end;
    end;
  end;
  
  FConnected := False;
  DoStateChanged(False);
end;

{ TSyncthingScreenShareBridge }

constructor TSyncthingScreenShareBridge.Create(AAPI: TSyncthingAPI);
begin
  inherited Create;
  FLocator := TSyncthingDeviceLocator.Create(AAPI);
  FConnection := TDirectConnection.Create;
  FConnection.OnDataReceived := HandleDataReceived;
  FConnection.OnStateChanged := HandleStateChanged;
  FServerMode := False;
  FServerRunning := False;
  FAcceptThread := nil;
  FListenPort := SCREEN_SHARE_PORT;
end;

destructor TSyncthingScreenShareBridge.Destroy;
begin
  Stop;
  FreeAndNil(FConnection);
  FreeAndNil(FLocator);
  inherited;
end;

procedure TSyncthingScreenShareBridge.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

function TSyncthingScreenShareBridge.GetConnected: Boolean;
begin
  Result := Assigned(FConnection) and FConnection.Connected;
end;

procedure TSyncthingScreenShareBridge.HandleDataReceived(Sender: TObject; Data: TBytes);
begin
  if Assigned(FOnDataReceived) then
    FOnDataReceived(Self, Data);
end;

procedure TSyncthingScreenShareBridge.HandleStateChanged(Sender: TObject; Connected: Boolean);
begin
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, Connected);
end;

function TSyncthingScreenShareBridge.StartServer(AListenPort: Word): Boolean;
var
  Bridge: TSyncthingScreenShareBridge;
begin
  FServerMode := True;
  FServerRunning := True;
  FListenPort := AListenPort;
  
  FConnection.OnLog := FOnLog;
  FLocator.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.ServiceStartingFmt', [AListenPort]));
  
  Result := FConnection.Listen(AListenPort);
  if Result then
  begin
    // 在后台线程等待连接
    Bridge := Self;
    FAcceptThread := TThread.CreateAnonymousThread(
      procedure
      begin
        while Bridge.FServerRunning do
        begin
          if Bridge.FConnection.Accept(1000) then
            Bridge.DoLog(T('ScreenShare.ViewerConnected'))
          else
            Sleep(100);
        end;
      end);
    FAcceptThread.FreeOnTerminate := False;
    FAcceptThread.Start;
  end;
end;

function TSyncthingScreenShareBridge.ConnectToDevice(const ADeviceID: string; 
  APort: Word): Boolean;
var
  Info: TDeviceConnectionInfo;
  IP: string;
  SyncPort: Word;
begin
  Result := False;
  FServerMode := False;
  FTargetDeviceID := ADeviceID;
  
  FConnection.OnLog := FOnLog;
  FLocator.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.GettingDeviceAddressFmt', [ADeviceID]));
  
  // 获取设备的 Syncthing 连接地址
  if not FLocator.GetDeviceAddressEx(ADeviceID, Info) then
  begin
    DoLog(T('ScreenShare.DeviceAddressUnavailable'));
    Exit;
  end;
  
  if Info.IsRelay then
  begin
    DoLog(T('ScreenShare.DeviceIsRelayWarning'));
    // TODO: 实现 Relay 协议支持
  end;
  
  // 解析 IP 地址
  if not FLocator.ExtractIPPort(Info.Address, IP, SyncPort) then
  begin
    DoLog(TFmt('ScreenShare.ParseDeviceAddressFailedFmt', [Info.Address]));
    Exit;
  end;
  
  // 连接到设备的屏幕共享端口
  DoLog(TFmt('ScreenShare.ConnectingToHostFmt', [IP, APort]));
  Result := FConnection.Connect(IP, APort);
  
  if Result then
    DoLog(T('ScreenShare.ConnectionSucceeded'))
  else
    DoLog(T('ScreenShare.ConnectFailed'));
end;

procedure TSyncthingScreenShareBridge.Stop;
begin
  FServerRunning := False;  // 先通知后台线程退出
  FServerMode := False;
  // 等待后台接受线程安全退出
  if Assigned(FAcceptThread) then
  begin
    FAcceptThread.Terminate;
    FAcceptThread.WaitFor;
    FreeAndNil(FAcceptThread);
  end;
  FConnection.Disconnect;
end;

function TSyncthingScreenShareBridge.Send(const AData: TBytes): Boolean;
begin
  Result := FConnection.Send(AData);
end;

function TSyncthingScreenShareBridge.GetAvailableDevices: TArray<TDeviceConnectionInfo>;
begin
  FLocator.OnLog := FOnLog;
  Result := FLocator.GetConnectedDevices;
end;

end.
