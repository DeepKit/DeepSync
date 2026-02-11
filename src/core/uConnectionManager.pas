unit uConnectionManager;

{*******************************************************************************
  OmniSync - Connection Manager
  
  实现多种连接策略：
  1. TCP 直连 (优先)
  2. WebRTC 中继 (降级)
  3. Syncthing 中转 (最后手段)
  
  自动选择最优连接方式
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.Net.Socket, System.DateUtils,
  IdTCPClient, IdGlobal,
  uTransferProtocol;

type
  // 连接类型
  TConnectionType = (
    ctNone,           // 无连接
    ctTCPDirect,      // TCP 直连
    ctWebRTC,         // WebRTC 中继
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
    FLock: TCriticalSection;
    FTCPTimeout: Integer;
    FWebRTCTimeout: Integer;
    FOnConnectionStateChange: TConnectionStateEvent;
    
    function TryTCPConnect(const ADevice: TDeviceInfo; out AClient: TIdTCPClient): Boolean;
    function TestTCPConnection(const AHost: string; APort: Word; ATimeout: Integer): Integer;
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
    
    // 配置
    property TCPTimeout: Integer read FTCPTimeout write FTCPTimeout;
    property WebRTCTimeout: Integer read FWebRTCTimeout write FWebRTCTimeout;
    property OnConnectionStateChange: TConnectionStateEvent read FOnConnectionStateChange write FOnConnectionStateChange;
  end;

// 辅助函数
function ConnectionTypeToString(AType: TConnectionType): string;
function GetLocalIPAddress: string;
function IsPrivateIP(const AIP: string): Boolean;

implementation

uses
  Winapi.Windows, Winapi.Winsock2;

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
var
  WSAData: TWSAData;
  HostEnt: PHostEnt;
  HostName: array[0..255] of AnsiChar;
  Addr: PAnsiChar;
begin
  Result := '127.0.0.1';
  
  if WSAStartup($0202, WSAData) = 0 then
  try
    if gethostname(HostName, SizeOf(HostName)) = 0 then
    begin
      HostEnt := gethostbyname(HostName);
      if Assigned(HostEnt) and Assigned(HostEnt^.h_addr_list^) then
      begin
        Addr := HostEnt^.h_addr_list^;
        Result := Format('%d.%d.%d.%d', [
          Byte(Addr[0]), Byte(Addr[1]), Byte(Addr[2]), Byte(Addr[3])
        ]);
      end;
    end;
  finally
    WSACleanup;
  end;
end;

function IsPrivateIP(const AIP: string): Boolean;
var
  Parts: TArray<string>;
  First, Second: Integer;
begin
  Result := False;
  Parts := AIP.Split(['.']);
  if Length(Parts) <> 4 then Exit;
  
  First := StrToIntDef(Parts[0], 0);
  Second := StrToIntDef(Parts[1], 0);
  
  // 10.x.x.x
  if First = 10 then Exit(True);
  
  // 172.16.x.x - 172.31.x.x
  if (First = 172) and (Second >= 16) and (Second <= 31) then Exit(True);
  
  // 192.168.x.x
  if (First = 192) and (Second = 168) then Exit(True);
  
  // 127.x.x.x (localhost)
  if First = 127 then Exit(True);
end;

{ TConnectionManager }

constructor TConnectionManager.Create;
begin
  inherited;
  FDevices := TDictionary<string, TDeviceInfo>.Create;
  FConnections := TDictionary<string, TConnectionType>.Create;
  FLock := TCriticalSection.Create;
  FTCPTimeout := CONNECT_TIMEOUT_MS;
  FWebRTCTimeout := 10000;
end;

destructor TConnectionManager.Destroy;
begin
  DisconnectAll;
  FConnections.Free;
  FDevices.Free;
  FLock.Free;
  inherited;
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
begin
  FLock.Enter;
  try
    FDevices.Remove(ADeviceID);
    FConnections.Remove(ADeviceID);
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
  StartTime: UInt64;
begin
  Result := -1;
  Client := TIdTCPClient.Create(nil);
  try
    Client.Host := AHost;
    Client.Port := APort;
    Client.ConnectTimeout := ATimeout;
    Client.ReadTimeout := ATimeout;
    
    StartTime := GetTickCount64;
    try
      Client.Connect;
      if Client.Connected then
      begin
        Result := GetTickCount64 - StartTime;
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
  
  if (ADevice.IPAddress = '') or (ADevice.TCPPort = 0) then Exit;
  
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

function TConnectionManager.Connect(const ADeviceID: string): TConnectionResult;
var
  Device: TDeviceInfo;
  Client: TIdTCPClient;
  StartTime: UInt64;
  OldType: TConnectionType;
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
  
  StartTime := GetTickCount64;
  
  // 1. 尝试 TCP 直连
  if (Device.IPAddress <> '') and (Device.TCPPort > 0) then
  begin
    if TryTCPConnect(Device, Client) then
    begin
      Result.Success := True;
      Result.ConnectionType := ctTCPDirect;
      Result.ConnectTime := GetTickCount64 - StartTime;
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
  
  // 2. 尝试 WebRTC (如果可用)
  if Device.WebRTCAvailable then
  begin
    // WebRTC 连接逻辑 (需要信令服务器)
    // 暂时跳过，标记为可用但未实现
    Result.ConnectionType := ctWebRTC;
    // TODO: 实现 WebRTC 连接
  end;
  
  // 3. 尝试 Syncthing 中继 (如果可用)
  if Device.SyncthingAvailable then
  begin
    Result.Success := True;
    Result.ConnectionType := ctSyncthing;
    Result.ConnectTime := GetTickCount64 - StartTime;
    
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
  Result.ErrorMessage := 'All connection methods failed';
  Result.ConnectTime := GetTickCount64 - StartTime;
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
begin
  Found := False;
  OldType := ctNone;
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
  
  if Device.DeviceID = '' then Exit;
  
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
  if Device.WebRTCAvailable then
    Exit(ctWebRTC);
  
  // 3. Syncthing
  if Device.SyncthingAvailable then
    Exit(ctSyncthing);
end;

end.
