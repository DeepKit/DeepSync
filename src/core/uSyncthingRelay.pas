unit uSyncthingRelay;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections,
  System.SyncObjs, System.DateUtils, System.IOUtils,
  {$IFDEF MSWINDOWS}
  Winapi.Winsock2,
  {$ENDIF}
  uSyncthingAPI, uSyncthingModels, uP2PConnection, uP2PSignalingRuntime,
  uSyncthingRelayProtocol;

type
  {$IFDEF MSWINDOWS}
  TDirectSocketHandle = type Winapi.Winsock2.TSocket;
  {$ELSE}
  TDirectSocketHandle = type NativeInt;
  {$ENDIF}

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

  TScreenShareTransport = (sstNone, sstDirectTCP, sstP2P, sstRelaySession);

function GetScreenShareDeviceDisplayText(const AInfo: TDeviceConnectionInfo;
  AHasWebRTCSignaling: Boolean): string;
function GetScreenShareRelayConnectError(AHasWebRTCSignaling: Boolean): string;

type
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
    FSocket: TDirectSocketHandle;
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
    class function IsSupported: Boolean; static;
    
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
    FP2PConnection: TP2PConnection;
    FSignalingRuntime: TP2PSignalingRuntime;
    FRelayControlConnections: TObjectDictionary<string, TRelayControlConnection>;
    FRelaySessionConnection: TRelaySessionConnection;
    FServerMode: Boolean;
    FServerRunning: Boolean;  // 用于控制后台线程退出
    FAcceptThread: TThread;   // 后台接受连接的线程
    FListenPort: Word;
    FTargetDeviceID: string;
    FLocalDeviceID: string;
    FSignalingServerURL: string;
    FActiveTransport: TScreenShareTransport;
    FLastConnectError: string;
    FLastP2PAnswerPeerID: string;
    FLastP2PAnswerMessage: string;
    
    FOnDataReceived: TOnDataReceived;
    FOnStateChanged: TOnConnectionStateChanged;
    FOnLog: TOnConnectionLog;
    
    procedure DoLog(const Msg: string);
    procedure HandleDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleStateChanged(Sender: TObject; Connected: Boolean);
    procedure HandleP2PDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleP2PStateChanged(Sender: TObject; State: TP2PConnectionState);
    procedure HandleP2PLog(Sender: TObject; const Msg: string);
    procedure HandleRelayDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleRelayStateChanged(Sender: TObject; Connected: Boolean);
    procedure HandleRelayInvitation(Sender: TObject; const Invitation: TRelaySessionInvitation);
    procedure HandleRelayLog(Sender: TObject; const Msg: string);
    procedure HandleSignalingMessage(const AFromID, AMessage: string);
    function GetConnected: Boolean;
    procedure SetLocalDeviceID(const Value: string);
    procedure SetSignalingServerURL(const Value: string);
    function EnsureP2PConnection: Boolean;
    procedure ReleaseP2PConnection;
    function EnsureRelaySessionConnection: Boolean;
    procedure ReleaseRelaySessionConnection;
    function TryResolveRelayClientCertFiles(out ACertFile, AKeyFile: string): Boolean;
    function BuildRelayConnectionOptions(const ARelayInfo: TRelayURLInfo;
      out AOptions: TRelayConnectionOptions; out AErrorMessage: string): Boolean;
    function StartRelayListeners: Boolean;
    procedure StopRelayListeners;
    function TryConnectRelay(const ARelayAddress, ADeviceID: string;
      out AErrorMessage: string): Boolean;
    function EnsureSignalingClient: Boolean;
    procedure StartSignalPolling;
    procedure StopSignalPolling;
    procedure RegisterSignalingPresence;
    function NormalizeSignalMessage(const AMessage: string; out ASignalType, APayload: string): Boolean;
    procedure ClearCachedP2PAnswer;
    function TryConnectP2P(const ADeviceID: string): Boolean;
    procedure ActivateTransport(ATransport: TScreenShareTransport);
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
    function HasWebRTCSignaling: Boolean;
    
    property Connected: Boolean read GetConnected;
    property ServerMode: Boolean read FServerMode;
    property TargetDeviceID: string read FTargetDeviceID;
    property LocalDeviceID: string read FLocalDeviceID write SetLocalDeviceID;
    property SignalingServerURL: string read FSignalingServerURL write SetSignalingServerURL;
    property ActiveTransport: TScreenShareTransport read FActiveTransport;
    property LastConnectError: string read FLastConnectError;
    
    property OnDataReceived: TOnDataReceived read FOnDataReceived write FOnDataReceived;
    property OnStateChanged: TOnConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

const
  SCREEN_SHARE_PORT = 9528;

implementation

uses
  UniBase.i18n, System.NetEncoding, System.StrUtils;

const
  SCREEN_SHARE_WEBRTC_TIMEOUT_MS = 20000;
  SCREEN_SHARE_WEBRTC_OFFER_RESEND_INTERVAL_MS = 500;
  SCREEN_SHARE_SIGNAL_POLL_INTERVAL_MS = 500;
  SCREEN_SHARE_SIGNAL_REGISTER_INTERVAL_MS = 30000;
  {$IFDEF MSWINDOWS}
  INVALID_DIRECT_SOCKET: TDirectSocketHandle = Winapi.Winsock2.INVALID_SOCKET;
  {$ELSE}
  INVALID_DIRECT_SOCKET: TDirectSocketHandle = -1;
  {$ENDIF}

function GetScreenShareDeviceDisplayText(const AInfo: TDeviceConnectionInfo;
  AHasWebRTCSignaling: Boolean): string;
begin
  if AInfo.IsRelay then
  begin
    if AHasWebRTCSignaling then
      Result := TFmt('ScreenShare.DeviceRelayWithP2P', [AInfo.DeviceName])
    else
      Result := TFmt('ScreenShare.DeviceRelayNeedsSignaling', [AInfo.DeviceName]);
    Exit;
  end;

  Result := TFmt('ScreenShare.DeviceDirect', [AInfo.DeviceName]);
end;

function GetScreenShareRelayConnectError(AHasWebRTCSignaling: Boolean): string;
begin
  if AHasWebRTCSignaling then
    Result := T('ScreenShare.RelayP2PConnectFailed')
  else
    Result := T('ScreenShare.RelayConnectNeedsSignaling');
end;

function TryFindSyncthingDevice(const ADevices: TObjectList<TSTDevice>;
  const ADeviceID: string; out ADevice: TSTDevice): Boolean;
var
  Device: TSTDevice;
begin
  Result := False;
  ADevice := nil;
  if not Assigned(ADevices) then
    Exit;

  for Device in ADevices do
  begin
    if SameText(Device.DeviceID, ADeviceID) then
    begin
      ADevice := Device;
      Exit(True);
    end;
  end;
end;

function GetRelayCandidateKey(const AInfo: TRelayURLInfo): string;
begin
  Result := LowerCase(Format('%s:%d', [Trim(AInfo.Host), AInfo.Port]));
end;

function GetRelayCandidateScore(const AInfo: TRelayURLInfo): Integer;
begin
  Result := 0;
  if AInfo.UseTLS then
    Inc(Result, 1);
  if Trim(AInfo.Token) <> '' then
    Inc(Result, 2);
  if Trim(AInfo.RelayID) <> '' then
    Inc(Result, 4);
end;

function MergeRelayInfo(const APreferred, AOther: TRelayURLInfo): TRelayURLInfo;
begin
  Result := APreferred;
  if Trim(Result.RelayID) = '' then
    Result.RelayID := Trim(AOther.RelayID);
  if Trim(Result.Token) = '' then
    Result.Token := Trim(AOther.Token);
  if (not Result.UseTLS) and AOther.UseTLS and
     ((Trim(Result.RelayID) <> '') or (Trim(Result.Token) <> '') or
      (Trim(AOther.RelayID) <> '') or (Trim(AOther.Token) <> '')) then
    Result.UseTLS := True;
end;

function SelectPreferredRelayInfo(const AExisting, ACandidate: TRelayURLInfo): TRelayURLInfo;
begin
  if GetRelayCandidateScore(ACandidate) > GetRelayCandidateScore(AExisting) then
    Result := MergeRelayInfo(ACandidate, AExisting)
  else
    Result := MergeRelayInfo(AExisting, ACandidate);
end;

function FormatRelayHost(const AHost: string): string;
begin
  Result := Trim(AHost);
  if (Pos(':', Result) > 0) and not StartsText('[', Result) then
    Result := '[' + Result + ']';
end;

function BuildRelayAddress(const AInfo: TRelayURLInfo): string;
var
  Query: string;
  procedure AppendQuery(const AKey, AValue: string);
  begin
    if Query <> '' then
      Query := Query + '&';
    Query := Query + AKey + '=' + TNetEncoding.URL.Encode(AValue);
  end;
begin
  Query := '';
  if Trim(AInfo.RelayID) <> '' then
    AppendQuery('id', Trim(AInfo.RelayID));
  if Trim(AInfo.Token) <> '' then
    AppendQuery('token', Trim(AInfo.Token));
  if AInfo.UseTLS then
    AppendQuery('tls', '1')
  else
    AppendQuery('insecure', '1');

  Result := Format('relay://%s:%d/', [FormatRelayHost(AInfo.Host), AInfo.Port]);
  if Query <> '' then
    Result := Result + '?' + Query;
end;

function MergeRelayAddressIfSameEndpoint(const ACurrentAddress,
  AFallbackAddress: string): string;
var
  CurrentInfo: TRelayURLInfo;
  FallbackInfo: TRelayURLInfo;
begin
  Result := Trim(ACurrentAddress);
  if (Result = '') or (Trim(AFallbackAddress) = '') then
    Exit;

  if not TRelayProtocol.TryParseRelayURL(Result, CurrentInfo) then
    Exit;
  if not TRelayProtocol.TryParseRelayURL(Trim(AFallbackAddress), FallbackInfo) then
    Exit;
  if GetRelayCandidateKey(CurrentInfo) <> GetRelayCandidateKey(FallbackInfo) then
    Exit;

  Result := BuildRelayAddress(SelectPreferredRelayInfo(CurrentInfo, FallbackInfo));
end;

function TrySelectSyncthingDeviceAddress(const ADevice: TSTDevice;
  out AAddress: string): Boolean;
var
  DeviceAddress: string;
  NormalizedAddress: string;
  FallbackAddress: string;
  RelayAddress: string;
  RelayInfo: TRelayURLInfo;
  BestRelayInfo: TRelayURLInfo;
  HasBestRelayInfo: Boolean;
begin
  Result := False;
  AAddress := '';
  FallbackAddress := '';
  RelayAddress := '';
  HasBestRelayInfo := False;
  if not Assigned(ADevice) then
    Exit;

  for DeviceAddress in ADevice.Addresses do
  begin
    NormalizedAddress := Trim(DeviceAddress);
    if SameText(NormalizedAddress, 'dynamic') or (NormalizedAddress = '') then
      Continue;

    if Pos('relay://', LowerCase(NormalizedAddress)) = 1 then
    begin
      if RelayAddress = '' then
      begin
        RelayAddress := NormalizedAddress;
        HasBestRelayInfo := TRelayProtocol.TryParseRelayURL(RelayAddress, BestRelayInfo);
      end
      else if HasBestRelayInfo and
              TRelayProtocol.TryParseRelayURL(NormalizedAddress, RelayInfo) and
              (GetRelayCandidateKey(BestRelayInfo) = GetRelayCandidateKey(RelayInfo)) then
      begin
        BestRelayInfo := SelectPreferredRelayInfo(BestRelayInfo, RelayInfo);
        RelayAddress := BuildRelayAddress(BestRelayInfo);
      end;
      Continue;
    end;

    if FallbackAddress = '' then
      FallbackAddress := NormalizedAddress;
  end;

  if RelayAddress <> '' then
  begin
    AAddress := RelayAddress;
    Exit(True);
  end;

  AAddress := FallbackAddress;
  Result := AAddress <> '';
end;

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
  SeenIndices: TDictionary<string, Integer>;
  Device: TSTDevice;
  ConfiguredDevice: TSTDevice;
  ConfiguredDevices: TObjectList<TSTDevice>;
  FallbackAddress: string;
  ExistingIndex: Integer;
  DeviceKey: string;
  procedure AddOrUpdateInfo(const AInfo: TDeviceConnectionInfo);
  begin
    DeviceKey := LowerCase(Trim(AInfo.DeviceID));
    if SeenIndices.TryGetValue(DeviceKey, ExistingIndex) then
      List[ExistingIndex] := AInfo
    else
    begin
      SeenIndices.Add(DeviceKey, List.Count);
      List.Add(AInfo);
    end;
  end;
begin
  List := TList<TDeviceConnectionInfo>.Create;
  SeenIndices := TDictionary<string, Integer>.Create;
  ConfiguredDevices := nil;
  try
    try
      ConfiguredDevices := FSyncthingAPI.GetDevices;
    except
      on E: Exception do
      begin
        ConfiguredDevices := nil;
        DoLog('Screen-share device metadata fallback unavailable: ' + E.Message);
      end;
    end;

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
            Info.Address := Trim(DevConn.GetValue<string>('address', ''));
            Info.Connected := DevConn.GetValue<Boolean>('connected', False);
            Info.Paused := DevConn.GetValue<Boolean>('paused', False);
            Info.DeviceName := Info.DeviceID;

            if TryFindSyncthingDevice(ConfiguredDevices, Info.DeviceID, ConfiguredDevice) then
            begin
              if Trim(ConfiguredDevice.Name) <> '' then
                Info.DeviceName := ConfiguredDevice.Name;
              Info.Paused := Info.Paused or ConfiguredDevice.Paused;

              if TrySelectSyncthingDeviceAddress(ConfiguredDevice, FallbackAddress) then
              begin
                if Info.Address = '' then
                  Info.Address := FallbackAddress
                else
                  Info.Address := MergeRelayAddressIfSameEndpoint(Info.Address, FallbackAddress);
              end;
            end;

            Info.IsRelay := Pos('relay://', LowerCase(Info.Address)) = 1;

            if Info.Connected then
            begin
              DoLog(TFmt('ScreenShare.DeviceFoundFmt', [Info.DeviceName, Info.DeviceID, Info.Address]));
              AddOrUpdateInfo(Info);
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

    if Assigned(ConfiguredDevices) then
    begin
      for Device in ConfiguredDevices do
      begin
        DeviceKey := LowerCase(Trim(Device.DeviceID));
        if SeenIndices.ContainsKey(DeviceKey) then
          Continue;
        if not TrySelectSyncthingDeviceAddress(Device, FallbackAddress) then
          Continue;

        Info := Default(TDeviceConnectionInfo);
        Info.DeviceID := Device.DeviceID;
        if Trim(Device.Name) <> '' then
          Info.DeviceName := Device.Name
        else
          Info.DeviceName := Device.DeviceID;
        Info.Address := FallbackAddress;
        Info.Connected := False;
        Info.Paused := Device.Paused;
        Info.IsRelay := Pos('relay://', LowerCase(Info.Address)) = 1;

        if not Info.IsRelay then
          Continue;

        DoLog(TFmt('ScreenShare.DeviceFoundFmt', [Info.DeviceName, Info.DeviceID, Info.Address]));
        AddOrUpdateInfo(Info);
      end;
    end;
    
    Result := List.ToArray;
  finally
    SeenIndices.Free;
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
  Device: TSTDevice;
  ConfiguredDevices: TObjectList<TSTDevice>;
  ConfiguredDevicesLoaded: Boolean;
  FallbackAddress: string;
  function GetConfiguredDevices: TObjectList<TSTDevice>;
  begin
    if not ConfiguredDevicesLoaded then
    begin
      ConfiguredDevicesLoaded := True;
      try
        ConfiguredDevices := FSyncthingAPI.GetDevices;
      except
        on E: Exception do
        begin
          ConfiguredDevices := nil;
          DoLog('Screen-share device metadata fallback unavailable: ' + E.Message);
        end;
      end;
    end;

    Result := ConfiguredDevices;
  end;
begin
  Result := False;
  AInfo := Default(TDeviceConnectionInfo);
  ConfiguredDevices := nil;
  ConfiguredDevicesLoaded := False;
  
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
          AInfo.Address := Trim(DevConn.GetValue<string>('address', ''));
          AInfo.Connected := DevConn.GetValue<Boolean>('connected', False);
          AInfo.Paused := DevConn.GetValue<Boolean>('paused', False);

          if TryFindSyncthingDevice(GetConfiguredDevices, ADeviceID, Device) then
          begin
            if Trim(Device.Name) <> '' then
              AInfo.DeviceName := Device.Name
            else
              AInfo.DeviceName := ADeviceID;
            AInfo.Paused := AInfo.Paused or Device.Paused;

            if TrySelectSyncthingDeviceAddress(Device, FallbackAddress) then
            begin
              if AInfo.Address = '' then
                AInfo.Address := FallbackAddress
              else
                AInfo.Address := MergeRelayAddressIfSameEndpoint(AInfo.Address, FallbackAddress);
            end;
          end
          else
            AInfo.DeviceName := ADeviceID;

          AInfo.IsRelay := Pos('relay://', LowerCase(AInfo.Address)) = 1;
          
          Result := AInfo.Connected and (Trim(AInfo.Address) <> '');
          
          DoLog(TFmt('ScreenShare.DeviceAddressFmt',
            [ADeviceID, AInfo.Address, BoolToStr(AInfo.IsRelay, True)]));
          if Result then
            Exit;
        end;
      end;
    finally
      Json.Free;
    end;
  except
    on E: Exception do
      DoLog(TFmt('ScreenShare.GetDeviceAddressFailedFmt', [E.Message]));
  end;

  FallbackAddress := '';
  try
    ConfiguredDevices := GetConfiguredDevices;
    if Assigned(ConfiguredDevices) then
      for Device in ConfiguredDevices do
      begin
        if not SameText(Device.DeviceID, ADeviceID) then
          Continue;

        AInfo.DeviceID := Device.DeviceID;
        if Trim(Device.Name) <> '' then
          AInfo.DeviceName := Device.Name
        else
          AInfo.DeviceName := Device.DeviceID;
        AInfo.Connected := False;
        AInfo.Paused := Device.Paused;

        if TrySelectSyncthingDeviceAddress(Device, FallbackAddress) then
        begin
          AInfo.Address := FallbackAddress;
          AInfo.IsRelay := Pos('relay://', LowerCase(AInfo.Address)) = 1;
          DoLog(TFmt('ScreenShare.DeviceAddressFmt',
            [ADeviceID, AInfo.Address, BoolToStr(AInfo.IsRelay, True)]));
          Exit(True);
        end;

        Break;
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
{$IFDEF MSWINDOWS}
var
  WSAData: TWSAData;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  if not GWinsockInitialized then
  begin
    if WSAStartup($0202, WSAData) = 0 then
      GWinsockInitialized := True;
  end;
  {$ENDIF}
end;

constructor TDirectConnection.Create;
begin
  inherited Create;
  InitWinsock;
  FSocket := INVALID_DIRECT_SOCKET;
  FConnected := False;
  FRunning := False;
  FIsServer := False;
end;

destructor TDirectConnection.Destroy;
begin
  Disconnect;
  inherited;
end;

class function TDirectConnection.IsSupported: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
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
{$IFDEF MSWINDOWS}
var
  Addr: TSockAddrIn;
  LocalAddr: TSockAddrIn;
{$ENDIF}
begin
  Result := False;
  {$IFDEF MSWINDOWS}
  try
    Disconnect;
    
    FSocket := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FSocket = INVALID_DIRECT_SOCKET then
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
        FSocket := INVALID_DIRECT_SOCKET;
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
      FSocket := INVALID_DIRECT_SOCKET;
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
  {$ELSE}
  Disconnect;
  DoLog(T('ScreenShare.DirectTCPUnsupported'));
  Exit(False);
  {$ENDIF}
end;

function TDirectConnection.Listen(APort: Word): Boolean;
{$IFDEF MSWINDOWS}
var
  Addr: TSockAddrIn;
{$ENDIF}
begin
  Result := False;
  {$IFDEF MSWINDOWS}
  try
    Disconnect;
    
    FSocket := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FSocket = INVALID_DIRECT_SOCKET then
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
      FSocket := INVALID_DIRECT_SOCKET;
      Exit;
    end;
    
    if Winapi.Winsock2.listen(FSocket, 5) <> 0 then
    begin
      DoLog(T('ScreenShare.ListenFailed'));
      closesocket(FSocket);
      FSocket := INVALID_DIRECT_SOCKET;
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
  {$ELSE}
  Disconnect;
  DoLog(T('ScreenShare.DirectTCPUnsupported'));
  Exit(False);
  {$ENDIF}
end;

function TDirectConnection.Accept(ATimeoutMs: Integer): Boolean;
{$IFDEF MSWINDOWS}
var
  ClientSocket: TDirectSocketHandle;
  ClientAddr: TSockAddrIn;
  AddrLen: Integer;
  FDSet: TFDSet;
  Timeout: TTimeVal;
  SelectResult: Integer;
{$ENDIF}
begin
  Result := False;
  {$IFDEF MSWINDOWS}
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
    if ClientSocket <> INVALID_DIRECT_SOCKET then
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
  {$ELSE}
  Exit(False);
  {$ENDIF}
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
  
  {$IFDEF MSWINDOWS}
  if FSocket <> INVALID_DIRECT_SOCKET then
  begin
    closesocket(FSocket);
    FSocket := INVALID_DIRECT_SOCKET;
  end;
  {$ELSE}
  FSocket := INVALID_DIRECT_SOCKET;
  {$ENDIF}
  
  DoStateChanged(False);
end;

function TDirectConnection.Send(const AData: TBytes): Boolean;
var
  Sent, Total, Remaining: Integer;
begin
  Result := False;
  if not FConnected or (FSocket = INVALID_DIRECT_SOCKET) then Exit;
  {$IFDEF MSWINDOWS}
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
  {$ELSE}
  DoLog(T('ScreenShare.DirectTCPUnsupported'));
  Exit(False);
  {$ENDIF}
end;

procedure TDirectConnection.ReceiveLoop;
var
  Buffer, Data: TBytes;
  Received: Integer;
  LCallback: TOnDataReceived;
  LSelf: TDirectConnection;
begin
  {$IFDEF MSWINDOWS}
  SetLength(Buffer, 65536);
  
  while FRunning and FConnected and (FSocket <> INVALID_DIRECT_SOCKET) do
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
  {$ELSE}
  FConnected := False;
  DoStateChanged(False);
  {$ENDIF}
end;

{ TSyncthingScreenShareBridge }

constructor TSyncthingScreenShareBridge.Create(AAPI: TSyncthingAPI);
begin
  inherited Create;
  FLocator := TSyncthingDeviceLocator.Create(AAPI);
  FConnection := TDirectConnection.Create;
  FP2PConnection := nil;
  FRelayControlConnections := TObjectDictionary<string, TRelayControlConnection>.Create([doOwnsValues]);
  FRelaySessionConnection := nil;
  FSignalingRuntime := TP2PSignalingRuntime.Create;
  FSignalingRuntime.SignalPollInterval := SCREEN_SHARE_SIGNAL_POLL_INTERVAL_MS;
  FSignalingRuntime.RegisterInterval := SCREEN_SHARE_SIGNAL_REGISTER_INTERVAL_MS;
  FSignalingRuntime.OnMessage :=
    procedure(AFromID, AMessage: string)
    begin
      HandleSignalingMessage(AFromID, AMessage);
    end;
  FSignalingRuntime.OnLog :=
    procedure(Msg: string)
    begin
      DoLog(Msg);
    end;
  FConnection.OnDataReceived := HandleDataReceived;
  FConnection.OnStateChanged := HandleStateChanged;
  FServerMode := False;
  FServerRunning := False;
  FAcceptThread := nil;
  FListenPort := SCREEN_SHARE_PORT;
  FLocalDeviceID := '';
  FSignalingServerURL := '';
  FActiveTransport := sstNone;
  FLastP2PAnswerPeerID := '';
  FLastP2PAnswerMessage := '';
end;

destructor TSyncthingScreenShareBridge.Destroy;
begin
  Stop;
  ReleaseP2PConnection;
  ReleaseRelaySessionConnection;
  FreeAndNil(FRelayControlConnections);
  FreeAndNil(FSignalingRuntime);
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
  case FActiveTransport of
    sstDirectTCP:
      Result := Assigned(FConnection) and FConnection.Connected;
    sstP2P:
      Result := Assigned(FP2PConnection) and FP2PConnection.Connected;
    sstRelaySession:
      Result := Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected;
  else
    Result := (Assigned(FConnection) and FConnection.Connected) or
      (Assigned(FP2PConnection) and FP2PConnection.Connected) or
      (Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected);
  end;
end;

procedure TSyncthingScreenShareBridge.HandleDataReceived(Sender: TObject; Data: TBytes);
begin
  if FActiveTransport = sstNone then
    ActivateTransport(sstDirectTCP);
  if Assigned(FOnDataReceived) then
    FOnDataReceived(Self, Data);
end;

procedure TSyncthingScreenShareBridge.HandleStateChanged(Sender: TObject; Connected: Boolean);
begin
  if Connected then
  begin
    if FActiveTransport in [sstNone, sstDirectTCP] then
      ActivateTransport(sstDirectTCP)
    else
    begin
      FConnection.Disconnect;
      Exit;
    end;
  end
  else if FActiveTransport = sstDirectTCP then
    FActiveTransport := sstNone;

  if Connected or (FActiveTransport = sstNone) then
    if Assigned(FOnStateChanged) then
      FOnStateChanged(Self, Connected);
end;

procedure TSyncthingScreenShareBridge.HandleP2PDataReceived(Sender: TObject; Data: TBytes);
begin
  if FActiveTransport = sstNone then
    ActivateTransport(sstP2P);
  if Assigned(FOnDataReceived) then
    FOnDataReceived(Self, Data);
end;

procedure TSyncthingScreenShareBridge.HandleP2PStateChanged(Sender: TObject;
  State: TP2PConnectionState);
var
  Connected: Boolean;
begin
  case State of
    p2pConnected:
    begin
      if FActiveTransport in [sstNone, sstP2P] then
        ActivateTransport(sstP2P)
      else
      begin
        if Assigned(FP2PConnection) then
          FP2PConnection.Disconnect;
        Exit;
      end;
      Connected := True;
    end;
    p2pDisconnected, p2pFailed:
    begin
      if FActiveTransport = sstP2P then
        FActiveTransport := sstNone;
      Connected := False;
    end;
  else
    Exit;
  end;

  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, Connected);
end;

procedure TSyncthingScreenShareBridge.HandleP2PLog(Sender: TObject; const Msg: string);
begin
  DoLog('[WebRTC] ' + Msg);
end;

procedure TSyncthingScreenShareBridge.HandleRelayDataReceived(Sender: TObject; Data: TBytes);
begin
  if FActiveTransport = sstNone then
    ActivateTransport(sstRelaySession);
  if Assigned(FOnDataReceived) then
    FOnDataReceived(Self, Data);
end;

procedure TSyncthingScreenShareBridge.HandleRelayStateChanged(Sender: TObject;
  Connected: Boolean);
begin
  if Connected then
  begin
    if FActiveTransport in [sstNone, sstRelaySession] then
      ActivateTransport(sstRelaySession)
    else
    begin
      if Assigned(FRelaySessionConnection) then
        FRelaySessionConnection.Disconnect;
      Exit;
    end;
  end
  else if FActiveTransport = sstRelaySession then
    FActiveTransport := sstNone;

  if Connected or (FActiveTransport = sstNone) then
    if Assigned(FOnStateChanged) then
      FOnStateChanged(Self, Connected);
end;

procedure TSyncthingScreenShareBridge.HandleRelayInvitation(Sender: TObject;
  const Invitation: TRelaySessionInvitation);
var
  RelayHost: string;
  RelayPort: Word;
  ConnectionOptions: TRelayConnectionOptions;
  ErrorMessage: string;
  ControlConnection: TRelayControlConnection;
begin
  if not FServerRunning then
    Exit;

  RelayHost := Trim(Invitation.Address);
  RelayPort := Invitation.Port;
  if Sender is TRelayControlConnection then
    ControlConnection := TRelayControlConnection(Sender)
  else
    ControlConnection := nil;

  if RelayHost = '' then
  begin
    if Assigned(ControlConnection) then
      RelayHost := Trim(ControlConnection.RemoteHost);
    if RelayHost = '' then
      Exit;
  end;
  if RelayPort = 0 then
  begin
    if Assigned(ControlConnection) and (ControlConnection.RemotePort <> 0) then
      RelayPort := ControlConnection.RemotePort
    else
      RelayPort := DEFAULT_RELAY_PORT;
  end;

  if Connected and (FActiveTransport <> sstRelaySession) then
  begin
    DoLog('Relay invitation ignored because another screen-share transport is already active');
    Exit;
  end;

  if not EnsureRelaySessionConnection then
    Exit;

  if Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected then
  begin
    DoLog('Relay invitation ignored because the relay session is already connected');
    Exit;
  end;

  if Assigned(ControlConnection) then
    ConnectionOptions := ControlConnection.ConnectionOptions
  else
  begin
    ConnectionOptions := Default(TRelayConnectionOptions);
    ConnectionOptions.UseTLS := not SameText(RelayHost, '127.0.0.1') and
      not SameText(RelayHost, 'localhost') and
      not SameText(RelayHost, '::1');
    if ConnectionOptions.UseTLS and
       (not TryResolveRelayClientCertFiles(ConnectionOptions.ClientCertFile,
         ConnectionOptions.ClientKeyFile)) then
    begin
      ErrorMessage := 'Syncthing relay client certificate not found (cert.pem/key.pem)';
      DoLog('Relay invitation connect skipped: ' + ErrorMessage);
      Exit;
    end;
  end;

  DoLog(Format('Relay invitation accepted for %s:%d', [RelayHost, RelayPort]));
  FRelaySessionConnection.ConnectionOptions := ConnectionOptions;
  if not FRelaySessionConnection.Connect(RelayHost, RelayPort, Invitation.SessionKey) then
    DoLog(TFmt('ScreenShare.ConnectFailedFmt', ['Relay invitation session connect failed']));
end;

procedure TSyncthingScreenShareBridge.HandleRelayLog(Sender: TObject; const Msg: string);
begin
  DoLog('[Relay] ' + Msg);
end;

function TSyncthingScreenShareBridge.HasWebRTCSignaling: Boolean;
begin
  Result := Assigned(FSignalingRuntime) and FSignalingRuntime.Configured;
end;

procedure TSyncthingScreenShareBridge.SetLocalDeviceID(const Value: string);
begin
  if FLocalDeviceID = Trim(Value) then
    Exit;

  if Connected or FServerRunning then
    Stop
  else
  begin
    ReleaseP2PConnection;
    ReleaseRelaySessionConnection;
    StopRelayListeners;
  end;

  FLocalDeviceID := Trim(Value);
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.Configure(FLocalDeviceID, FSignalingServerURL);
end;

procedure TSyncthingScreenShareBridge.SetSignalingServerURL(const Value: string);
begin
  if FSignalingServerURL = Trim(Value) then
    Exit;

  FSignalingServerURL := Trim(Value);
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.Configure(FLocalDeviceID, FSignalingServerURL);

  if FServerRunning and HasWebRTCSignaling then
    StartSignalPolling;
end;

function TSyncthingScreenShareBridge.EnsureP2PConnection: Boolean;
begin
  Result := False;
  if Trim(FLocalDeviceID) = '' then
    Exit;

  if not Assigned(FP2PConnection) then
  begin
    FP2PConnection := TP2PConnection.Create(FLocalDeviceID);
    FP2PConnection.OnDataReceived := HandleP2PDataReceived;
    FP2PConnection.OnStateChanged := HandleP2PStateChanged;
    FP2PConnection.OnLog := HandleP2PLog;
  end;

  Result := Assigned(FP2PConnection);
end;

procedure TSyncthingScreenShareBridge.ReleaseP2PConnection;
begin
  if not Assigned(FP2PConnection) then
    Exit;

  ClearCachedP2PAnswer;
  FP2PConnection.OnDataReceived := nil;
  FP2PConnection.OnStateChanged := nil;
  FP2PConnection.OnLog := nil;
  FP2PConnection.Disconnect;
  FreeAndNil(FP2PConnection);
end;

function TSyncthingScreenShareBridge.EnsureRelaySessionConnection: Boolean;
begin
  Result := False;
  if not Assigned(FRelaySessionConnection) then
  begin
    FRelaySessionConnection := TRelaySessionConnection.Create;
    FRelaySessionConnection.OnDataReceived := HandleRelayDataReceived;
    FRelaySessionConnection.OnStateChanged := HandleRelayStateChanged;
    FRelaySessionConnection.OnLog := HandleRelayLog;
  end;

  Result := Assigned(FRelaySessionConnection);
end;

procedure TSyncthingScreenShareBridge.ReleaseRelaySessionConnection;
begin
  if not Assigned(FRelaySessionConnection) then
    Exit;

  FRelaySessionConnection.OnDataReceived := nil;
  FRelaySessionConnection.OnStateChanged := nil;
  FRelaySessionConnection.OnLog := nil;
  FRelaySessionConnection.Disconnect;
  FreeAndNil(FRelaySessionConnection);
end;

function TSyncthingScreenShareBridge.TryResolveRelayClientCertFiles(out ACertFile,
  AKeyFile: string): Boolean;
var
  CandidateDirs: TList<string>;
  CandidateDir: string;
  ConfigPath: string;
  HomePath: string;
  procedure AddCandidateDir(const ADir: string);
  var
    ExistingDir: string;
    NormalizedDir: string;
  begin
    NormalizedDir := Trim(ADir);
    if NormalizedDir = '' then
      Exit;
    if SameText(ExtractFileName(NormalizedDir), 'config.xml') then
      NormalizedDir := ExtractFileDir(NormalizedDir);
    if NormalizedDir = '' then
      Exit;
    for ExistingDir in CandidateDirs do
      if SameText(ExistingDir, NormalizedDir) then
        Exit;
    CandidateDirs.Add(NormalizedDir);
  end;
begin
  ACertFile := '';
  AKeyFile := '';

  if Assigned(FLocator) and Assigned(FLocator.SyncthingAPI) then
    ConfigPath := Trim(FLocator.SyncthingAPI.ConfigPath)
  else
    ConfigPath := '';

  HomePath := TPath.GetHomePath;
  CandidateDirs := TList<string>.Create;
  try
    AddCandidateDir(ConfigPath);
    AddCandidateDir(TPath.Combine(ExtractFilePath(ParamStr(0)), 'data\syncthing-config'));
    AddCandidateDir(TPath.Combine(ExtractFilePath(ParamStr(0)), 'syncthing\config'));
    AddCandidateDir(GetEnvironmentVariable('LOCALAPPDATA') + '\Syncthing');
    AddCandidateDir(GetEnvironmentVariable('APPDATA') + '\Syncthing');
    AddCandidateDir(TPath.Combine(HomePath, '.config\syncthing'));
    AddCandidateDir(TPath.Combine(HomePath, '.local\state\syncthing'));
    AddCandidateDir(TPath.Combine(HomePath, 'Library\Application Support\Syncthing'));

    for CandidateDir in CandidateDirs do
    begin
      ACertFile := TPath.Combine(CandidateDir, 'cert.pem');
      AKeyFile := TPath.Combine(CandidateDir, 'key.pem');
      if TFile.Exists(ACertFile) and TFile.Exists(AKeyFile) then
        Exit(True);
    end;
  finally
    CandidateDirs.Free;
  end;

  ACertFile := '';
  AKeyFile := '';
  Result := False;
end;

function TSyncthingScreenShareBridge.BuildRelayConnectionOptions(
  const ARelayInfo: TRelayURLInfo; out AOptions: TRelayConnectionOptions;
  out AErrorMessage: string): Boolean;
begin
  Result := False;
  AOptions := Default(TRelayConnectionOptions);
  AErrorMessage := '';

  AOptions.UseTLS := ARelayInfo.UseTLS;
  AOptions.ServerName := Trim(ARelayInfo.Host);
  AOptions.ExpectedRelayID := Trim(ARelayInfo.RelayID);
  AOptions.VerifyPeer := AOptions.UseTLS and (AOptions.ExpectedRelayID <> '');

  if not AOptions.UseTLS then
    Exit(True);

  if AOptions.ExpectedRelayID = '' then
  begin
    AErrorMessage := 'Syncthing relay TLS endpoint is missing ?id= relay device id';
    Exit(False);
  end;

  if not TryResolveRelayClientCertFiles(AOptions.ClientCertFile, AOptions.ClientKeyFile) then
  begin
    AErrorMessage := 'Syncthing relay client certificate not found (cert.pem/key.pem)';
    Exit(False);
  end;

  Result := True;
end;

function TSyncthingScreenShareBridge.StartRelayListeners: Boolean;
var
  DeviceInfo: TDeviceConnectionInfo;
  Device: TSTDevice;
  DeviceAddress: string;
  RelayInfo: TRelayURLInfo;
  RelayKey: string;
  RelayPair: TPair<string, TRelayURLInfo>;
  RelayCandidates: TDictionary<string, TRelayURLInfo>;
  ControlConnection: TRelayControlConnection;
  ConnectionOptions: TRelayConnectionOptions;
  ErrorMessage: string;
  procedure AddRelayCandidate(const AAddress, ASource: string);
  var
    CandidateInfo: TRelayURLInfo;
    CandidateKey: string;
    ExistingInfo: TRelayURLInfo;
  begin
    if not TRelayProtocol.TryParseRelayURL(AAddress, CandidateInfo) then
      Exit;

    CandidateKey := GetRelayCandidateKey(CandidateInfo);
    if RelayCandidates.TryGetValue(CandidateKey, ExistingInfo) then
    begin
      RelayCandidates.AddOrSetValue(CandidateKey,
        SelectPreferredRelayInfo(ExistingInfo, CandidateInfo));
      Exit;
    end;

    RelayCandidates.Add(CandidateKey, CandidateInfo);
    if ASource <> '' then
      DoLog(Format('Relay candidate discovered via %s: %s:%d',
        [ASource, CandidateInfo.Host, CandidateInfo.Port]));
  end;
begin
  Result := False;
  if Trim(FLocalDeviceID) = '' then
    Exit;
  if not Assigned(FRelayControlConnections) then
    Exit;

  RelayCandidates := TDictionary<string, TRelayURLInfo>.Create;
  try
    for DeviceInfo in FLocator.GetConnectedDevices do
    begin
      if DeviceInfo.IsRelay then
        AddRelayCandidate(DeviceInfo.Address, 'active connection ' + DeviceInfo.DeviceID);
    end;

    if Assigned(FLocator) and Assigned(FLocator.SyncthingAPI) then
    begin
      try
        for Device in FLocator.SyncthingAPI.GetDevices do
        begin
          for DeviceAddress in Device.Addresses do
          begin
            if Pos('relay://', LowerCase(Trim(DeviceAddress))) = 1 then
              AddRelayCandidate(DeviceAddress, 'device addresses ' + Device.DeviceID);
          end;
        end;
      except
        on E: Exception do
          DoLog('Relay device-address discovery failed: ' + E.Message);
      end;
    end;

    for RelayPair in RelayCandidates do
    begin
      RelayKey := RelayPair.Key;
      RelayInfo := RelayPair.Value;

      if not BuildRelayConnectionOptions(RelayInfo, ConnectionOptions, ErrorMessage) then
      begin
        DoLog('Relay listener skipped: ' + ErrorMessage);
        Continue;
      end;

      if FRelayControlConnections.ContainsKey(RelayKey) then
      begin
        Result := True;
        Continue;
      end;

      ControlConnection := TRelayControlConnection.Create;
      ControlConnection.ConnectionOptions := ConnectionOptions;
      ControlConnection.OnInvitation := HandleRelayInvitation;
      ControlConnection.OnStateChanged := nil;
      ControlConnection.OnLog := HandleRelayLog;

      if ControlConnection.JoinRelay(RelayInfo.Host, RelayInfo.Port, FLocalDeviceID) then
      begin
        FRelayControlConnections.Add(RelayKey, ControlConnection);
        DoLog(Format('Relay listener ready on %s:%d', [RelayInfo.Host, RelayInfo.Port]));
        Result := True;
      end
      else
        ControlConnection.Free;
    end;
  finally
    RelayCandidates.Free;
  end;
end;

procedure TSyncthingScreenShareBridge.StopRelayListeners;
begin
  ReleaseRelaySessionConnection;
  if Assigned(FRelayControlConnections) then
    FRelayControlConnections.Clear;
end;

function TSyncthingScreenShareBridge.TryConnectRelay(const ARelayAddress,
  ADeviceID: string; out AErrorMessage: string): Boolean;
var
  RelayInfo: TRelayURLInfo;
  Invitation: TRelaySessionInvitation;
  InvitationHost: string;
  InvitationPort: Word;
  ConnectionOptions: TRelayConnectionOptions;
begin
  Result := False;
  AErrorMessage := '';

  if not TRelayProtocol.TryParseRelayURL(ARelayAddress, RelayInfo) then
  begin
    AErrorMessage := 'invalid Relay URL';
    Exit;
  end;

  if not BuildRelayConnectionOptions(RelayInfo, ConnectionOptions, AErrorMessage) then
    Exit;

  if not TRelayControlConnection.RequestSession(RelayInfo.Host, RelayInfo.Port,
    ADeviceID, ConnectionOptions, Invitation, AErrorMessage) then
    Exit;

  if not EnsureRelaySessionConnection then
  begin
    AErrorMessage := 'relay session runtime initialization failed';
    Exit;
  end;

  InvitationHost := Trim(Invitation.Address);
  if InvitationHost = '' then
    InvitationHost := RelayInfo.Host;
  InvitationPort := Invitation.Port;
  if InvitationPort = 0 then
    InvitationPort := RelayInfo.Port;

  FRelaySessionConnection.ConnectionOptions := ConnectionOptions;
  Result := FRelaySessionConnection.Connect(InvitationHost, InvitationPort,
    Invitation.SessionKey);
  if not Result then
    AErrorMessage := 'relay session connect failed';
end;

function TSyncthingScreenShareBridge.EnsureSignalingClient: Boolean;
begin
  Result := Assigned(FSignalingRuntime) and FSignalingRuntime.EnsureClient;
end;

procedure TSyncthingScreenShareBridge.RegisterSignalingPresence;
begin
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.RegisterPresence;
end;

procedure TSyncthingScreenShareBridge.StartSignalPolling;
begin
  if Assigned(FSignalingRuntime) then
  begin
    FSignalingRuntime.SignalPollInterval := SCREEN_SHARE_SIGNAL_POLL_INTERVAL_MS;
    FSignalingRuntime.RegisterInterval := SCREEN_SHARE_SIGNAL_REGISTER_INTERVAL_MS;
    FSignalingRuntime.StartPolling;
  end;
end;

procedure TSyncthingScreenShareBridge.StopSignalPolling;
begin
  if Assigned(FSignalingRuntime) then
    FSignalingRuntime.StopPolling;
end;

procedure TSyncthingScreenShareBridge.ClearCachedP2PAnswer;
begin
  FLastP2PAnswerPeerID := '';
  FLastP2PAnswerMessage := '';
end;

function TSyncthingScreenShareBridge.NormalizeSignalMessage(const AMessage: string;
  out ASignalType, APayload: string): Boolean;
begin
  Result := TP2PSignalingRuntime.NormalizeSignalMessage(AMessage, ASignalType, APayload);
end;

procedure TSyncthingScreenShareBridge.HandleSignalingMessage(const AFromID,
  AMessage: string);
var
  SignalType: string;
  Payload: string;
  Answer: string;
  SendError: string;
begin
  if not NormalizeSignalMessage(AMessage, SignalType, Payload) then
    Exit;
  if not EnsureP2PConnection then
    Exit;

  if (FTargetDeviceID <> '') and (not SameText(FTargetDeviceID, AFromID)) then
    Exit;

  if FTargetDeviceID = '' then
    FTargetDeviceID := AFromID;

  FP2PConnection.Connect(AFromID);

  if SignalType = 'offer' then
  begin
    if SameText(FLastP2PAnswerPeerID, AFromID) and
       (FLastP2PAnswerMessage <> '') and
       (FP2PConnection.State in [p2pConnecting, p2pConnected]) then
      Answer := FLastP2PAnswerMessage
    else
    begin
      Answer := FP2PConnection.CreateAnswer(Payload);
      if Answer <> '' then
      begin
        FLastP2PAnswerPeerID := AFromID;
        FLastP2PAnswerMessage := Answer;
      end;
    end;
    if (Answer <> '') and Assigned(FSignalingRuntime) and
       (not FSignalingRuntime.SendSignal(AFromID, Answer, SendError)) and
       (SendError <> '') then
      DoLog('WebRTC signaling send failed: ' + SendError);
  end
  else if SignalType = 'answer' then
    FP2PConnection.ProcessAnswer(Payload)
  else if SignalType = 'candidate' then
    FP2PConnection.AddRemoteCandidate(Payload)
  else if SignalType = 'bye' then
  begin
    ClearCachedP2PAnswer;
    FP2PConnection.Disconnect;
  end;
end;

procedure TSyncthingScreenShareBridge.ActivateTransport(ATransport: TScreenShareTransport);
begin
  if FActiveTransport = ATransport then
    Exit;
  if (FActiveTransport <> sstNone) and (FActiveTransport <> ATransport) then
    Exit;

  FActiveTransport := ATransport;

  if (ATransport = sstDirectTCP) and Assigned(FP2PConnection) and FP2PConnection.Connected then
    FP2PConnection.Disconnect
  else if (ATransport = sstP2P) and Assigned(FConnection) and FConnection.Connected then
    FConnection.Disconnect
  else if (ATransport = sstRelaySession) and Assigned(FConnection) and FConnection.Connected then
    FConnection.Disconnect;

  if (ATransport = sstDirectTCP) and Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected then
    FRelaySessionConnection.Disconnect
  else if (ATransport = sstP2P) and Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected then
    FRelaySessionConnection.Disconnect
  else if (ATransport = sstRelaySession) and Assigned(FP2PConnection) and FP2PConnection.Connected then
    FP2PConnection.Disconnect;
end;

function TSyncthingScreenShareBridge.TryConnectP2P(const ADeviceID: string): Boolean;
var
  Offer: string;
  StartTime: TDateTime;
  LastOfferSentAt: TDateTime;
  SendError: string;
  OfferRetryCount: Integer;
  function SendOfferSignal(ARetry: Boolean): Boolean;
  begin
    Result := Assigned(FSignalingRuntime) and
      FSignalingRuntime.SendSignal(ADeviceID, Offer, SendError);

    if Result then
    begin
      LastOfferSentAt := Now;
      Exit;
    end;

    if SendError = '' then
      SendError := 'unknown signaling send failure';

    if ARetry then
      DoLog(Format('WebRTC signaling offer retry failed (%d): %s',
        [OfferRetryCount, SendError]))
    else
      DoLog('WebRTC signaling send failed: ' + SendError);
  end;
begin
  Result := False;
  if not HasWebRTCSignaling then
    Exit;
  if not EnsureP2PConnection then
    Exit;
  if not EnsureSignalingClient then
    Exit;

  StartSignalPolling;
  RegisterSignalingPresence;

  FTargetDeviceID := ADeviceID;
  ClearCachedP2PAnswer;
  FP2PConnection.Disconnect;
  FP2PConnection.Connect(ADeviceID);

  Offer := FP2PConnection.CreateOffer;
  if Offer = '' then
  begin
    DoLog('WebRTC offer creation failed');
    Exit;
  end;

  OfferRetryCount := 0;
  LastOfferSentAt := 0;
  SendError := '';

  if not SendOfferSignal(False) then
    Exit;

  StartTime := Now;
  while MilliSecondsBetween(Now, StartTime) < SCREEN_SHARE_WEBRTC_TIMEOUT_MS do
  begin
    CheckSynchronize(10);

    if ((FActiveTransport = sstP2P) and Assigned(FP2PConnection)) or
       (Assigned(FP2PConnection) and
        (FP2PConnection.Connected or (FP2PConnection.State = p2pConnected))) then
    begin
      ActivateTransport(sstP2P);
      Exit(True);
    end;

    if Assigned(FP2PConnection) and (FP2PConnection.State = p2pFailed) then
      Break;

    if (Assigned(FP2PConnection) and (FP2PConnection.State = p2pDisconnected)) and
       (MilliSecondsBetween(Now, LastOfferSentAt) >= SCREEN_SHARE_WEBRTC_OFFER_RESEND_INTERVAL_MS) then
    begin
      Inc(OfferRetryCount);
      DoLog(Format('WebRTC signaling offer retry (%d)', [OfferRetryCount]));
      SendError := '';
      SendOfferSignal(True);
    end;

    TThread.Sleep(90);
  end;

  if Assigned(FP2PConnection) then
    FP2PConnection.Disconnect;
end;

function TSyncthingScreenShareBridge.StartServer(AListenPort: Word): Boolean;
var
  Bridge: TSyncthingScreenShareBridge;
  DirectReady: Boolean;
  P2PReady: Boolean;
  RelayReady: Boolean;
begin
  FServerMode := True;
  FServerRunning := True;
  FListenPort := AListenPort;
  FActiveTransport := sstNone;
  
  FConnection.OnLog := FOnLog;
  FLocator.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.ServiceStartingFmt', [AListenPort]));
  
  DirectReady := FConnection.Listen(AListenPort);
  if DirectReady then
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
            TThread.Sleep(100);
        end;
      end);
    FAcceptThread.FreeOnTerminate := False;
    FAcceptThread.Start;
  end;

  P2PReady := False;
  if HasWebRTCSignaling then
  begin
    StartSignalPolling;
    P2PReady := Assigned(FSignalingRuntime) and FSignalingRuntime.IsPolling;
    if P2PReady then
      DoLog('WebRTC signaling listener ready');
  end;

  RelayReady := StartRelayListeners;

  Result := DirectReady or P2PReady or RelayReady;
  if not Result then
  begin
    FServerMode := False;
    FServerRunning := False;
  end;
end;

function TSyncthingScreenShareBridge.ConnectToDevice(const ADeviceID: string; 
  APort: Word): Boolean;
var
  Info: TDeviceConnectionInfo;
  IP: string;
  SyncPort: Word;
  DirectAvailable: Boolean;
  RelayErrorMessage: string;
begin
  Result := False;
  FServerMode := False;
  FTargetDeviceID := ADeviceID;
  FActiveTransport := sstNone;
  FLastConnectError := '';
  RelayErrorMessage := '';
  
  FConnection.OnLog := FOnLog;
  FLocator.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.GettingDeviceAddressFmt', [ADeviceID]));
  
  DirectAvailable := False;

  // 获取设备的 Syncthing 连接地址
  if FLocator.GetDeviceAddressEx(ADeviceID, Info) then
  begin
    if Info.IsRelay then
    begin
      DoLog(T('ScreenShare.DeviceIsRelayWarning'));
      if TryConnectRelay(Info.Address, ADeviceID, RelayErrorMessage) then
      begin
        FLastConnectError := '';
        DoLog('Relay control/session connection established');
        Exit(True);
      end;

      if RelayErrorMessage <> '' then
        DoLog('Relay control/session connect failed: ' + RelayErrorMessage);

      if not HasWebRTCSignaling then
      begin
        if RelayErrorMessage <> '' then
          FLastConnectError := TFmt('ScreenShare.ConnectFailedFmt', [RelayErrorMessage])
        else
          FLastConnectError := GetScreenShareRelayConnectError(False);
        DoLog(FLastConnectError);
        Exit(False);
      end;

      DoLog(T('ScreenShare.RelayFallbackToP2P'));
    end
    else if FLocator.ExtractIPPort(Info.Address, IP, SyncPort) then
      DirectAvailable := True
    else
      DoLog(TFmt('ScreenShare.ParseDeviceAddressFailedFmt', [Info.Address]));
  end
  else
    DoLog(T('ScreenShare.DeviceAddressUnavailable'));

  if DirectAvailable then
  begin
    // 连接到设备的屏幕共享端口
    DoLog(TFmt('ScreenShare.ConnectingToHostFmt', [IP, APort]));
    Result := FConnection.Connect(IP, APort);

    if Result then
    begin
      ActivateTransport(sstDirectTCP);
      DoLog(T('ScreenShare.ConnectionSucceeded'));
      Exit;
    end;

    DoLog('Direct TCP connect failed, trying WebRTC/P2P fallback');
  end;

  if TryConnectP2P(ADeviceID) then
  begin
    FLastConnectError := '';
    DoLog('WebRTC/P2P connection established');
    Exit(True);
  end;

  if Info.IsRelay then
  begin
    if RelayErrorMessage <> '' then
      FLastConnectError := TFmt('ScreenShare.ConnectFailedFmt', [RelayErrorMessage])
    else
      FLastConnectError := GetScreenShareRelayConnectError(True);
  end
  else
    FLastConnectError := T('ScreenShare.ConnectFailed');

  DoLog(FLastConnectError);
end;

procedure TSyncthingScreenShareBridge.Stop;
begin
  FServerRunning := False;  // 先通知后台线程退出
  FServerMode := False;
  FTargetDeviceID := '';
  ClearCachedP2PAnswer;
  FActiveTransport := sstNone;
  // 等待后台接受线程安全退出
  if Assigned(FAcceptThread) then
  begin
    FAcceptThread.Terminate;
    FAcceptThread.WaitFor;
    FreeAndNil(FAcceptThread);
  end;
  StopSignalPolling;
  StopRelayListeners;
  FConnection.Disconnect;
  if Assigned(FP2PConnection) then
    FP2PConnection.Disconnect;
end;

function TSyncthingScreenShareBridge.Send(const AData: TBytes): Boolean;
begin
  case FActiveTransport of
    sstDirectTCP:
      Result := FConnection.Send(AData);
    sstP2P:
      Result := Assigned(FP2PConnection) and FP2PConnection.Send(AData);
    sstRelaySession:
      Result := Assigned(FRelaySessionConnection) and FRelaySessionConnection.Send(AData);
  else
    Result := (Assigned(FRelaySessionConnection) and FRelaySessionConnection.Connected and
      FRelaySessionConnection.Send(AData)) or
      (Assigned(FP2PConnection) and FP2PConnection.Connected and FP2PConnection.Send(AData)) or
      FConnection.Send(AData);
  end;
end;

function TSyncthingScreenShareBridge.GetAvailableDevices: TArray<TDeviceConnectionInfo>;
begin
  FLocator.OnLog := FOnLog;
  Result := FLocator.GetConnectedDevices;
end;

end.
