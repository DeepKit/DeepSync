unit uConnectionManager;

{*******************************************************************************
  OmniSync - Connection Manager

  实现多种连接策略：
  1. TCP 直连 (优先)
  2. WebRTC/P2P 直连 (降级)
  3. Syncthing 中转 (最后手段)

  自动选择最优连接方式
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.Net.Socket, System.DateUtils,
  IdTCPClient, IdGlobal,
  uTransferProtocol, uP2PConnection, uP2PSignalingRuntime;

type
  // 连接类型
  TConnectionType = (
    ctNone,           // 无连接
    ctTCPDirect,      // TCP 直连
    ctWebRTC,         // WebRTC / P2P 打洞
    ctSyncthing       // Syncthing 中转
  );

  // 设备信息
  TDeviceInfo = record
    DeviceID: string;
    DeviceName: string;
    IPAddress: string;
    TCPPort: Word;
    WebRTCAvailable: Boolean;
    SyncthingAvailable: Boolean;
    LastSeen: TDateTime;
    Latency: Integer;        // 延迟(ms)
  end;

  // 连接结果
  TConnectionResult = record
    Success: Boolean;
    ConnectionType: TConnectionType;
    ErrorMessage: string;
    ConnectTime: Integer;    // 连接耗时(ms)
  end;

  // 连接状态变化事件
  TConnectionStateEvent = procedure(Sender: TObject; const DeviceID: string;
    OldType, NewType: TConnectionType) of object;

  // 连接管理器
  TConnectionManager = class
  private
    FDevices: TDictionary<string, TDeviceInfo>;
    FConnections: TDictionary<string, TConnectionType>;
    FP2PConnections: TObjectDictionary<string, TP2PConnection>;
    FLock: TCriticalSection;
    FTCPTimeout: Integer;
    FWebRTCTimeout: Integer;
    FSignalPollInterval: Integer;
    FLocalDeviceID: string;
    FSignalingServerURL: string;
    FSignalingRuntime: TP2PSignalingRuntime;
    FOnConnectionStateChange: TConnectionStateEvent;

    function TryTCPConnect(const ADevice: TDeviceInfo; out AClient: TIdTCPClient): Boolean;
    function TestTCPConnection(const AHost: string; APort: Word; ATimeout: Integer): Integer;
    procedure SetLocalDeviceID(const Value: string);
    procedure SetSignalingServerURL(const Value: string);
    procedure SetSignalPollInterval(const Value: Integer);
    function EnsureSignalingClient: Boolean;
    procedure StartSignalPolling;
    procedure StopSignalPolling;
    procedure RegisterSignalingPresence;
    procedure ResetP2PConnections;
    function GetOrCreateP2PConnection(const ADeviceID: string): TP2PConnection;
    function TryGetP2PConnection(const ADeviceID: string; out AP2PConnection: TP2PConnection): Boolean;
    procedure HandleP2PStateChanged(Sender: TObject; State: TP2PConnectionState);
    procedure HandleSignalingMessage(const AFromID, AMessage: string);
    function NormalizeSignalMessage(const AMessage: string; out ASignalType, APayload: string): Boolean;
    function TryWebRTCConnect(const ADevice: TDeviceInfo; out AErrorMessage: string): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    // 设备管理
    procedure RegisterDevice(const ADevice: TDeviceInfo);
    procedure UpdateDeviceAddress(const ADeviceID, AIPAddress: string; APort: Word);
    procedure RemoveDevice(const ADeviceID: string);
    function GetDevice(const ADeviceID: string): TDeviceInfo;
    function GetAllDevices: TArray<TDeviceInfo>;
    function IsDeviceOnline(const ADeviceID: string): Boolean;

    // 连接管理
    function Connect(const ADeviceID: string): TConnectionResult;
    function GetConnectionType(const ADeviceID: string): TConnectionType;
    procedure Disconnect(const ADeviceID: string);
    procedure DisconnectAll;

    // 连接测试
    function PingDevice(const ADeviceID: string): Integer;
    function FindBestConnection(const ADeviceID: string): TConnectionType;
    function HasWebRTCSignaling: Boolean;

    // 配置
    property TCPTimeout: Integer read FTCPTimeout write FTCPTimeout;
    property WebRTCTimeout: Integer read FWebRTCTimeout write FWebRTCTimeout;
    property SignalPollInterval: Integer read FSignalPollInterval write SetSignalPollInterval;
    property LocalDeviceID: string read FLocalDeviceID write SetLocalDeviceID;
    property SignalingServerURL: string read FSignalingServerURL write SetSignalingServerURL;
    property OnConnectionStateChange: TConnectionStateEvent read FOnConnectionStateChange write FOnConnectionStateChange;
  end;

// 辅助函数
function ConnectionTypeToString(AType: TConnectionType): string;
function GetLocalIPAddress: string;
function IsPrivateIP(const AIP: string): Boolean;

implementation

uses
  IdStack;

function ConnectionTypeToString(AType: TConnectionType): string;
begin
  case AType of
    ctNone:      Result := 'None';
    ctTCPDirect: Result := 'TCP Direct';
    ctWebRTC:    Result := 'WebRTC';
    ctSyncthing: Result := 'Syncthing';
  else
    Result := 'Unknown';
  end;
end;

function GetLocalIPAddress: string;
begin
  Result := '127.0.0.1';
  try
    if Assigned(GStack) and (Trim(GStack.LocalAddress) <> '') then
      Result := GStack.LocalAddress;
  except
  end;
end;

function IsPrivateIP(const AIP: string): Boolean;
var
  Parts: TArray<string>;
  First, Second: Integer;
begin
  Result := False;
  Parts := AIP.Split(['.']);
  if Length(Parts) <> 4 then
    Exit;

  First := StrToIntDef(Parts[0], 0);
  Second := StrToIntDef(Parts[1], 0);

  // 10.x.x.x
  if First = 10 then
    Exit(True);

  // 172.16.x.x - 172.31.x.x
  if (First = 172) and (Second >= 16) and (Second <= 31) then
    Exit(True);

  // 192.168.x.x
  if (First = 192) and (Second = 168) then
    Exit(True);

  // 127.x.x.x (localhost)
  if First = 127 then
    Exit(True);
end;

{ TConnectionManager }

constructor TConnectionManager.Create;
begin
  inherited;
  FDevices := TDictionary<string, TDeviceInfo>.Create;
  FConnections := TDictionary<string, TConnectionType>.Create;
  FP2PConnections := TObjectDictionary<string, TP2PConnection>.Create([doOwnsValues]);
  FLock := TCriticalSection.Create;
  FSignalingRuntime := TP2PSignalingRuntime.Create;
  FSignalingRuntime.SignalPollInterval := DEFAULT_SIGNAL_POLL_INTERVAL_MS;
  FSignalingRuntime.RegisterInterval := DEFAULT_SIGNAL_REGISTER_INTERVAL_MS;
  FSignalingRuntime.OnMessage :=
    procedure(AFromID, AMessage: string)
    begin
      HandleSignalingMessage(AFromID, AMessage);
    end;
  FTCPTimeout := CONNECT_TIMEOUT_MS;
  FWebRTCTimeout := 10000;
  FSignalPollInterval := DEFAULT_SIGNAL_POLL_INTERVAL_MS;
end;

destructor TConnectionManager.Destroy;
begin
  StopSignalPolling;
  DisconnectAll;
  ResetP2PConnections;
  FreeAndNil(FSignalingRuntime);
  FP2PConnections.Free;
  FConnections.Free;
  FDevices.Free;
  FLock.Free;
  inherited;
end;

procedure TConnectionManager.SetLocalDeviceID(const Value: string);
begin
  if FLocalDeviceID = Trim(Value) then
    Exit;

  ResetP2PConnections;
  FLocalDeviceID := Trim(Value);
  FSignalingRuntime.Configure(FLocalDeviceID, FSignalingServerURL);

  if HasWebRTCSignaling then
    StartSignalPolling;
end;

procedure TConnectionManager.SetSignalingServerURL(const Value: string);
begin
  if FSignalingServerURL = Trim(Value) then
    Exit;

  FSignalingServerURL := Trim(Value);
  FSignalingRuntime.Configure(FLocalDeviceID, FSignalingServerURL);

  if HasWebRTCSignaling then
    StartSignalPolling;
end;

procedure TConnectionManager.SetSignalPollInterval(const Value: Integer);
begin
  if Value > 0 then
    FSignalPollInterval := Value
  else
    FSignalPollInterval := DEFAULT_SIGNAL_POLL_INTERVAL_MS;

  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.SignalPollInterval := FSignalPollInterval;
end;

function TConnectionManager.HasWebRTCSignaling: Boolean;
begin
  Result := Assigned(FSignalingRuntime) and FSignalingRuntime.Configured;
end;

function TConnectionManager.EnsureSignalingClient: Boolean;
begin
  Result := Assigned(FSignalingRuntime) and FSignalingRuntime.EnsureClient;
end;

procedure TConnectionManager.RegisterSignalingPresence;
begin
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.RegisterPresence;
end;

procedure TConnectionManager.StartSignalPolling;
begin
  if Assigned(FSignalingRuntime) then
  begin
    FSignalingRuntime.SignalPollInterval := FSignalPollInterval;
    FSignalingRuntime.StartPolling;
  end;
end;

procedure TConnectionManager.StopSignalPolling;
begin
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.StopPolling;
end;

procedure TConnectionManager.ResetP2PConnections;
var
  P2PConnections: TArray<TP2PConnection>;
  ClearedWebRTC: TList<string>;
  Pair: TPair<string, TConnectionType>;
  P2P: TP2PConnection;
  DeviceID: string;
begin
  ClearedWebRTC := TList<string>.Create;
  try
    FLock.Enter;
    try
      P2PConnections := FP2PConnections.Values.ToArray;
      for Pair in FConnections do
        if Pair.Value = ctWebRTC then
          ClearedWebRTC.Add(Pair.Key);
    finally
      FLock.Leave;
    end;

    for P2P in P2PConnections do
    begin
      P2P.OnStateChanged := nil;
      P2P.OnLog := nil;
      P2P.Disconnect;
    end;

    FLock.Enter;
    try
      FP2PConnections.Clear;
      for DeviceID in ClearedWebRTC do
        FConnections.Remove(DeviceID);
    finally
      FLock.Leave;
    end;

    for DeviceID in ClearedWebRTC do
      if Assigned(FOnConnectionStateChange) then
        FOnConnectionStateChange(Self, DeviceID, ctWebRTC, ctNone);
  finally
    ClearedWebRTC.Free;
  end;
end;

function TConnectionManager.GetOrCreateP2PConnection(const ADeviceID: string): TP2PConnection;
begin
  FLock.Enter;
  try
    if not FP2PConnections.TryGetValue(ADeviceID, Result) then
    begin
      Result := TP2PConnection.Create(FLocalDeviceID);
      Result.OnStateChanged := HandleP2PStateChanged;
      FP2PConnections.Add(ADeviceID, Result);
    end;
  finally
    FLock.Leave;
  end;
end;

function TConnectionManager.TryGetP2PConnection(const ADeviceID: string;
  out AP2PConnection: TP2PConnection): Boolean;
begin
  FLock.Enter;
  try
    Result := FP2PConnections.TryGetValue(ADeviceID, AP2PConnection);
  finally
    FLock.Leave;
  end;
end;

procedure TConnectionManager.HandleP2PStateChanged(Sender: TObject; State: TP2PConnectionState);
var
  P2P: TP2PConnection;
  DeviceID: string;
  OldType: TConnectionType;
  NewType: TConnectionType;
  ShouldNotify: Boolean;
begin
  if not (Sender is TP2PConnection) then
    Exit;

  P2P := TP2PConnection(Sender);
  DeviceID := P2P.RemoteID;
  if DeviceID = '' then
    Exit;

  OldType := ctNone;
  NewType := ctNone;
  ShouldNotify := False;

  FLock.Enter;
  try
    if not FConnections.TryGetValue(DeviceID, OldType) then
      OldType := ctNone;

    case State of
      p2pConnected:
      begin
        FConnections.AddOrSetValue(DeviceID, ctWebRTC);
        NewType := ctWebRTC;
      end;
      p2pDisconnected, p2pFailed:
      begin
        if OldType = ctWebRTC then
          FConnections.Remove(DeviceID);
        NewType := ctNone;
      end;
    else
      Exit;
    end;

    ShouldNotify := OldType <> NewType;
  finally
    FLock.Leave;
  end;

  if ShouldNotify and Assigned(FOnConnectionStateChange) then
    FOnConnectionStateChange(Self, DeviceID, OldType, NewType);
end;

function TConnectionManager.NormalizeSignalMessage(const AMessage: string;
  out ASignalType, APayload: string): Boolean;
begin
  Result := TP2PSignalingRuntime.NormalizeSignalMessage(AMessage, ASignalType, APayload);
end;

procedure TConnectionManager.HandleSignalingMessage(const AFromID, AMessage: string);
var
  SignalType: string;
  Payload: string;
  P2P: TP2PConnection;
  Answer: string;
  SendError: string;
begin
  if AFromID = '' then
    Exit;
  if not NormalizeSignalMessage(AMessage, SignalType, Payload) then
    Exit;

  P2P := GetOrCreateP2PConnection(AFromID);
  P2P.Connect(AFromID);

  if SignalType = 'offer' then
  begin
    Answer := P2P.CreateAnswer(Payload);
    if (Answer <> '') and Assigned(FSignalingRuntime) then
      FSignalingRuntime.SendSignal(AFromID, Answer, SendError);
  end
  else if SignalType = 'answer' then
    P2P.ProcessAnswer(Payload)
  else if SignalType = 'candidate' then
    P2P.AddRemoteCandidate(Payload)
  else if SignalType = 'bye' then
    P2P.Disconnect;
end;

procedure TConnectionManager.RegisterDevice(const ADevice: TDeviceInfo);
begin
  FLock.Enter;
  try
    FDevices.AddOrSetValue(ADevice.DeviceID, ADevice);
  finally
    FLock.Leave;
  end;
end;

procedure TConnectionManager.UpdateDeviceAddress(const ADeviceID, AIPAddress: string; APort: Word);
var
  Device: TDeviceInfo;
begin
  FLock.Enter;
  try
    if FDevices.TryGetValue(ADeviceID, Device) then
    begin
      Device.IPAddress := AIPAddress;
      Device.TCPPort := APort;
      Device.LastSeen := Now;
      FDevices.AddOrSetValue(ADeviceID, Device);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConnectionManager.RemoveDevice(const ADeviceID: string);
var
  P2P: TP2PConnection;
begin
  if TryGetP2PConnection(ADeviceID, P2P) then
    P2P.Disconnect;

  FLock.Enter;
  try
    FDevices.Remove(ADeviceID);
    FConnections.Remove(ADeviceID);
    FP2PConnections.Remove(ADeviceID);
  finally
    FLock.Leave;
  end;
end;

function TConnectionManager.GetDevice(const ADeviceID: string): TDeviceInfo;
begin
  Result := Default(TDeviceInfo);
  FLock.Enter;
  try
    FDevices.TryGetValue(ADeviceID, Result);
  finally
    FLock.Leave;
  end;
end;

function TConnectionManager.GetAllDevices: TArray<TDeviceInfo>;
begin
  FLock.Enter;
  try
    Result := FDevices.Values.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TConnectionManager.IsDeviceOnline(const ADeviceID: string): Boolean;
var
  Device: TDeviceInfo;
begin
  Result := False;
  FLock.Enter;
  try
    if FDevices.TryGetValue(ADeviceID, Device) then
      Result := MinutesBetween(Now, Device.LastSeen) < 5;
  finally
    FLock.Leave;
  end;
end;

function TConnectionManager.TestTCPConnection(const AHost: string; APort: Word;
  ATimeout: Integer): Integer;
var
  Client: TIdTCPClient;
  StartTime: TDateTime;
begin
  Result := -1;
  Client := TIdTCPClient.Create(nil);
  try
    Client.Host := AHost;
    Client.Port := APort;
    Client.ConnectTimeout := ATimeout;
    Client.ReadTimeout := ATimeout;

    StartTime := Now;
    try
      Client.Connect;
      if Client.Connected then
      begin
        Result := MilliSecondsBetween(Now, StartTime);
        Client.Disconnect;
      end;
    except
      Result := -1;
    end;
  finally
    Client.Free;
  end;
end;

function TConnectionManager.TryTCPConnect(const ADevice: TDeviceInfo;
  out AClient: TIdTCPClient): Boolean;
begin
  Result := False;
  AClient := nil;

  if (ADevice.IPAddress = '') or (ADevice.TCPPort = 0) then
    Exit;

  AClient := TIdTCPClient.Create(nil);
  try
    AClient.Host := ADevice.IPAddress;
    AClient.Port := ADevice.TCPPort;
    AClient.ConnectTimeout := FTCPTimeout;
    AClient.ReadTimeout := READ_TIMEOUT_MS;

    AClient.Connect;
    Result := AClient.Connected;
  except
    FreeAndNil(AClient);
    Result := False;
  end;

  if not Result and Assigned(AClient) then
    FreeAndNil(AClient);
end;

function TConnectionManager.TryWebRTCConnect(const ADevice: TDeviceInfo;
  out AErrorMessage: string): Boolean;
var
  P2P: TP2PConnection;
  Offer: string;
  StartTime: TDateTime;
  SendError: string;
begin
  Result := False;
  AErrorMessage := '';

  if not HasWebRTCSignaling then
  begin
    AErrorMessage := 'WebRTC signaling is not configured';
    Exit;
  end;

  if not EnsureSignalingClient then
  begin
    AErrorMessage := 'WebRTC signaling client initialization failed';
    Exit;
  end;

  StartSignalPolling;

  P2P := GetOrCreateP2PConnection(ADevice.DeviceID);
  if P2P.Connected then
  begin
    Result := True;
    Exit;
  end;

  P2P.Disconnect;
  P2P.Connect(ADevice.DeviceID);
  Offer := P2P.CreateOffer;
  if Offer = '' then
  begin
    AErrorMessage := 'Failed to create WebRTC offer';
    Exit;
  end;

  if (not Assigned(FSignalingRuntime)) or
     (not FSignalingRuntime.SendSignal(ADevice.DeviceID, Offer, SendError)) then
  begin
    if SendError = '' then
      AErrorMessage := 'WebRTC signaling send failed'
    else if Pos('WebRTC signaling client', SendError) = 1 then
      AErrorMessage := SendError
    else
      AErrorMessage := 'WebRTC signaling send failed: ' + SendError;
    Exit;
  end;

  StartTime := Now;
  while MilliSecondsBetween(Now, StartTime) < FWebRTCTimeout do
  begin
    if P2P.Connected then
      Exit(True);

    if P2P.State = p2pFailed then
      Break;

    Sleep(100);
  end;

  if P2P.State = p2pFailed then
    AErrorMessage := 'WebRTC hole punching failed'
  else
    AErrorMessage := 'WebRTC signaling timed out';

  P2P.Disconnect;
end;

function TConnectionManager.Connect(const ADeviceID: string): TConnectionResult;
var
  Device: TDeviceInfo;
  Client: TIdTCPClient;
  StartTime: TDateTime;
  OldType: TConnectionType;
  WebRTCError: string;
begin
  Result := Default(TConnectionResult);
  Result.ConnectionType := ctNone;

  // 获取设备信息
  Device := GetDevice(ADeviceID);
  if Device.DeviceID = '' then
  begin
    Result.ErrorMessage := 'Device not found: ' + ADeviceID;
    Exit;
  end;

  // 获取旧连接类型
  FLock.Enter;
  try
    if not FConnections.TryGetValue(ADeviceID, OldType) then
      OldType := ctNone;
  finally
    FLock.Leave;
  end;

  StartTime := Now;

  // 1. 尝试 TCP 直连
  if (Device.IPAddress <> '') and (Device.TCPPort > 0) then
  begin
    if TryTCPConnect(Device, Client) then
    begin
      Result.Success := True;
      Result.ConnectionType := ctTCPDirect;
      Result.ConnectTime := MilliSecondsBetween(Now, StartTime);
      Client.Free;

      FLock.Enter;
      try
        FConnections.AddOrSetValue(ADeviceID, ctTCPDirect);
      finally
        FLock.Leave;
      end;

      if (OldType <> ctTCPDirect) and Assigned(FOnConnectionStateChange) then
        FOnConnectionStateChange(Self, ADeviceID, OldType, ctTCPDirect);

      Exit;
    end;
  end;

  // 2. 尝试 WebRTC / P2P
  if Device.WebRTCAvailable then
  begin
    if TryWebRTCConnect(Device, WebRTCError) then
    begin
      Result.Success := True;
      Result.ConnectionType := ctWebRTC;
      Result.ConnectTime := MilliSecondsBetween(Now, StartTime);
      Exit;
    end;

    Result.ErrorMessage := WebRTCError;
  end;

  // 3. 尝试 Syncthing 中转
  if Device.SyncthingAvailable then
  begin
    Result.Success := True;
    Result.ConnectionType := ctSyncthing;
    Result.ConnectTime := MilliSecondsBetween(Now, StartTime);

    FLock.Enter;
    try
      FConnections.AddOrSetValue(ADeviceID, ctSyncthing);
    finally
      FLock.Leave;
    end;

    if (OldType <> ctSyncthing) and Assigned(FOnConnectionStateChange) then
      FOnConnectionStateChange(Self, ADeviceID, OldType, ctSyncthing);

    Exit;
  end;

  // 所有方式都失败
  if Result.ErrorMessage = '' then
    Result.ErrorMessage := 'All connection methods failed';
  Result.ConnectTime := MilliSecondsBetween(Now, StartTime);
end;

function TConnectionManager.GetConnectionType(const ADeviceID: string): TConnectionType;
begin
  FLock.Enter;
  try
    if not FConnections.TryGetValue(ADeviceID, Result) then
      Result := ctNone;
  finally
    FLock.Leave;
  end;
end;

procedure TConnectionManager.Disconnect(const ADeviceID: string);
var
  OldType: TConnectionType;
  Found: Boolean;
  P2P: TP2PConnection;
begin
  OldType := GetConnectionType(ADeviceID);
  if (OldType = ctWebRTC) and TryGetP2PConnection(ADeviceID, P2P) then
  begin
    P2P.Disconnect;
    Exit;
  end;

  Found := False;
  FLock.Enter;
  try
    if FConnections.TryGetValue(ADeviceID, OldType) then
    begin
      FConnections.Remove(ADeviceID);
      Found := True;
    end;
  finally
    FLock.Leave;
  end;

  // 在锁外触发回调，避免死锁
  if Found and Assigned(FOnConnectionStateChange) then
    FOnConnectionStateChange(Self, ADeviceID, OldType, ctNone);
end;

procedure TConnectionManager.DisconnectAll;
var
  DeviceID: string;
  DeviceIDs: TArray<string>;
begin
  FLock.Enter;
  try
    DeviceIDs := FConnections.Keys.ToArray;
  finally
    FLock.Leave;
  end;

  for DeviceID in DeviceIDs do
    Disconnect(DeviceID);
end;

function TConnectionManager.PingDevice(const ADeviceID: string): Integer;
var
  Device: TDeviceInfo;
begin
  Device := GetDevice(ADeviceID);
  if (Device.IPAddress = '') or (Device.TCPPort = 0) then
    Result := -1
  else
    Result := TestTCPConnection(Device.IPAddress, Device.TCPPort, 2000);
end;

function TConnectionManager.FindBestConnection(const ADeviceID: string): TConnectionType;
var
  Device: TDeviceInfo;
  Latency: Integer;
begin
  Result := ctNone;
  Device := GetDevice(ADeviceID);

  if Device.DeviceID = '' then
    Exit;

  // 1. 测试 TCP 直连
  if (Device.IPAddress <> '') and (Device.TCPPort > 0) then
  begin
    Latency := TestTCPConnection(Device.IPAddress, Device.TCPPort, FTCPTimeout);
    if Latency >= 0 then
    begin
      // 更新延迟
      FLock.Enter;
      try
        Device.Latency := Latency;
        FDevices.AddOrSetValue(ADeviceID, Device);
      finally
        FLock.Leave;
      end;
      Exit(ctTCPDirect);
    end;
  end;

  // 2. WebRTC
  if Device.WebRTCAvailable and HasWebRTCSignaling then
    Exit(ctWebRTC);

  // 3. Syncthing
  if Device.SyncthingAvailable then
    Exit(ctSyncthing);
end;

end.
