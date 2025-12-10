unit uScreenShareServer;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  Winapi.Windows,
  IdContext, IdTCPServer, IdGlobal, IdIOHandler,
  uScreenCapture, uAudioCapture;

type
  TScreenShareClient = class
  private
    FDeviceID: string;
    FDeviceName: string;
    FContext: TIdContext;
    FConnectedTime: TDateTime;
    FAuthorized: Boolean;
  public
    property DeviceID: string read FDeviceID write FDeviceID;
    property DeviceName: string read FDeviceName write FDeviceName;
    property Context: TIdContext read FContext write FContext;
    property ConnectedTime: TDateTime read FConnectedTime write FConnectedTime;
    property Authorized: Boolean read FAuthorized write FAuthorized;
  end;

  TOnClientConnect = procedure(Sender: TObject; const DeviceID, DeviceName: string) of object;
  TOnClientDisconnect = procedure(Sender: TObject; const DeviceID: string) of object;
  TOnServerLog = procedure(Sender: TObject; const Msg: string) of object;

  TScreenShareServer = class
  private
    FTCPServer: TIdTCPServer;
    FScreenCapture: TScreenCapture;
    FAudioCapture: TAudioCapture;
    FClients: TObjectDictionary<string, TScreenShareClient>;
    FAuthorizedDevices: TList<string>;
    FLock: TCriticalSection;
    FCaptureThread: TThread;
    FRunning: Boolean;
    FPort: Word;
    FFrameRate: Integer;
    FJPEGQuality: Integer;
    FAudioEnabled: Boolean;
    
    FOnClientConnect: TOnClientConnect;
    FOnClientDisconnect: TOnClientDisconnect;
    FOnLog: TOnServerLog;
    
    procedure DoLog(const Msg: string);
    procedure TCPServerConnect(AContext: TIdContext);
    procedure TCPServerDisconnect(AContext: TIdContext);
    procedure TCPServerExecute(AContext: TIdContext);
    procedure StartCaptureThread;
    procedure StopCaptureThread;
    procedure BroadcastFrame(AStream: TMemoryStream);
    procedure BroadcastAudio(Data: Pointer; Size: Integer);
    procedure HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
    function ReadClientInfo(AContext: TIdContext; out DeviceID, DeviceName: string): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Start: Boolean;
    procedure Stop;
    
    procedure AuthorizeDevice(const ADeviceID: string);
    procedure RevokeDevice(const ADeviceID: string);
    procedure SetAuthorizedDevices(const ADeviceIDs: TArray<string>);
    function IsDeviceAuthorized(const ADeviceID: string): Boolean;
    function GetConnectedClients: TArray<TScreenShareClient>;
    
    // 捕获源设置
    procedure SetCaptureFullScreen;
    procedure SetCaptureMonitor(MonitorIndex: Integer);
    procedure SetCaptureWindow(WndHandle: HWND);
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<TWindowInfo>;
    
    property Port: Word read FPort write FPort;
    property FrameRate: Integer read FFrameRate write FFrameRate;
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property AudioEnabled: Boolean read FAudioEnabled write FAudioEnabled;
    property Running: Boolean read FRunning;
    property ScreenCapture: TScreenCapture read FScreenCapture;
    
    property OnClientConnect: TOnClientConnect read FOnClientConnect write FOnClientConnect;
    property OnClientDisconnect: TOnClientDisconnect read FOnClientDisconnect write FOnClientDisconnect;
    property OnLog: TOnServerLog read FOnLog write FOnLog;
  end;

const
  SCREEN_SHARE_PORT = 9527;
  PROTOCOL_MAGIC = $53534852;  // 'SSHR' - Screen Share
  CMD_AUTH = 1;
  CMD_FRAME = 2;
  CMD_AUDIO = 3;
  CMD_AUTH_OK = 10;
  CMD_AUTH_FAIL = 11;

implementation

constructor TScreenShareServer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FClients := TObjectDictionary<string, TScreenShareClient>.Create([doOwnsValues]);
  FAuthorizedDevices := TList<string>.Create;
  FScreenCapture := TScreenCapture.Create;
  FAudioCapture := TAudioCapture.Create;
  FAudioCapture.OnAudioData := HandleAudioData;
  
  FTCPServer := TIdTCPServer.Create(nil);
  FTCPServer.OnConnect := TCPServerConnect;
  FTCPServer.OnDisconnect := TCPServerDisconnect;
  FTCPServer.OnExecute := TCPServerExecute;
  
  FPort := SCREEN_SHARE_PORT;
  FFrameRate := 15;
  FJPEGQuality := 60;
  FAudioEnabled := False;
  FRunning := False;
end;

destructor TScreenShareServer.Destroy;
begin
  Stop;
  FreeAndNil(FTCPServer);
  FreeAndNil(FAudioCapture);
  FreeAndNil(FScreenCapture);
  FreeAndNil(FAuthorizedDevices);
  FreeAndNil(FClients);
  FreeAndNil(FLock);
  inherited;
end;

procedure TScreenShareServer.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    TThread.Queue(nil, procedure
    begin
      FOnLog(Self, Msg);
    end);
end;

function TScreenShareServer.Start: Boolean;
begin
  Result := False;
  if FRunning then Exit(True);
  
  try
    FTCPServer.DefaultPort := FPort;
    FTCPServer.Active := True;
    FScreenCapture.JPEGQuality := FJPEGQuality;
    FRunning := True;
    StartCaptureThread;
    
    // 启动音频采集
    if FAudioEnabled then
    begin
      if FAudioCapture.Start then
        DoLog('音频采集已启动')
      else
        DoLog('音频采集启动失败');
    end;
    
    DoLog(Format('屏幕共享服务已启动，端口: %d', [FPort]));
    Result := True;
  except
    on E: Exception do
    begin
      DoLog('启动失败: ' + E.Message);
      FRunning := False;
    end;
  end;
end;

procedure TScreenShareServer.Stop;
begin
  if not FRunning then Exit;
  
  FRunning := False;
  StopCaptureThread;
  
  // 停止音频采集
  if FAudioCapture.Running then
    FAudioCapture.Stop;
  
  try
    FTCPServer.Active := False;
  except
  end;
  
  FLock.Enter;
  try
    FClients.Clear;
  finally
    FLock.Leave;
  end;
  
  DoLog('屏幕共享服务已停止');
end;

procedure TScreenShareServer.StartCaptureThread;
begin
  FCaptureThread := TThread.CreateAnonymousThread(
    procedure
    var
      Stream: TMemoryStream;
      FrameInterval: Integer;
    begin
      FrameInterval := 1000 div FFrameRate;
      
      while FRunning do
      begin
        try
          Stream := FScreenCapture.CaptureToJPEG;
          if Stream <> nil then
          begin
            try
              BroadcastFrame(Stream);
            finally
              Stream.Free;
            end;
          end;
        except
          on E: Exception do
            DoLog('捕获错误: ' + E.Message);
        end;
        
        Sleep(FrameInterval);
      end;
    end);
  FCaptureThread.FreeOnTerminate := False;
  FCaptureThread.Start;
end;

procedure TScreenShareServer.StopCaptureThread;
begin
  if Assigned(FCaptureThread) then
  begin
    FCaptureThread.Terminate;
    FCaptureThread.WaitFor;
    FreeAndNil(FCaptureThread);
  end;
end;

procedure TScreenShareServer.BroadcastFrame(AStream: TMemoryStream);
var
  Client: TScreenShareClient;
  FrameSize: Cardinal;
  Cmd: Byte;
begin
  FLock.Enter;
  try
    for Client in FClients.Values do
    begin
      if not Client.Authorized then Continue;
      if Client.Context = nil then Continue;
      if Client.Context.Connection = nil then Continue;
      if not Client.Context.Connection.Connected then Continue;
      
      try
        AStream.Position := 0;
        FrameSize := AStream.Size;
        Cmd := CMD_FRAME;
        
        Client.Context.Connection.IOHandler.Write(Cmd);
        Client.Context.Connection.IOHandler.Write(FrameSize);
        Client.Context.Connection.IOHandler.Write(AStream, FrameSize);
      except
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TScreenShareServer.ReadClientInfo(AContext: TIdContext; 
  out DeviceID, DeviceName: string): Boolean;
var
  Magic: Cardinal;
  Cmd: Byte;
  IDLen, NameLen: Word;
begin
  Result := False;
  DeviceID := '';
  DeviceName := '';
  
  try
    Magic := AContext.Connection.IOHandler.ReadLongWord;
    if Magic <> PROTOCOL_MAGIC then Exit;
    
    Cmd := AContext.Connection.IOHandler.ReadByte;
    if Cmd <> CMD_AUTH then Exit;
    
    IDLen := AContext.Connection.IOHandler.ReadWord;
    DeviceID := AContext.Connection.IOHandler.ReadString(IDLen, IndyTextEncoding_UTF8);
    
    NameLen := AContext.Connection.IOHandler.ReadWord;
    DeviceName := AContext.Connection.IOHandler.ReadString(NameLen, IndyTextEncoding_UTF8);
    
    Result := DeviceID <> '';
  except
  end;
end;

procedure TScreenShareServer.TCPServerConnect(AContext: TIdContext);
var
  DeviceID, DeviceName: string;
  Client: TScreenShareClient;
  IsAuthorized: Boolean;
begin
  if not ReadClientInfo(AContext, DeviceID, DeviceName) then
  begin
    AContext.Connection.Disconnect;
    Exit;
  end;
  
  IsAuthorized := IsDeviceAuthorized(DeviceID);
  
  // 发送认证结果
  if IsAuthorized then
    AContext.Connection.IOHandler.Write(Byte(CMD_AUTH_OK))
  else
    AContext.Connection.IOHandler.Write(Byte(CMD_AUTH_FAIL));
  
  if not IsAuthorized then
  begin
    DoLog(Format('设备 %s (%s) 连接被拒绝 - 未授权', [DeviceName, DeviceID]));
    AContext.Connection.Disconnect;
    Exit;
  end;
  
  Client := TScreenShareClient.Create;
  Client.DeviceID := DeviceID;
  Client.DeviceName := DeviceName;
  Client.Context := AContext;
  Client.ConnectedTime := Now;
  Client.Authorized := True;
  
  FLock.Enter;
  try
    FClients.AddOrSetValue(DeviceID, Client);
  finally
    FLock.Leave;
  end;
  
  DoLog(Format('设备已连接: %s (%s)', [DeviceName, DeviceID]));
  
  if Assigned(FOnClientConnect) then
    TThread.Queue(nil, procedure
    begin
      FOnClientConnect(Self, DeviceID, DeviceName);
    end);
end;

procedure TScreenShareServer.TCPServerDisconnect(AContext: TIdContext);
var
  DeviceID: string;
  Pair: TPair<string, TScreenShareClient>;
begin
  DeviceID := '';
  
  FLock.Enter;
  try
    for Pair in FClients do
    begin
      if Pair.Value.Context = AContext then
      begin
        DeviceID := Pair.Key;
        Break;
      end;
    end;
    
    if DeviceID <> '' then
      FClients.Remove(DeviceID);
  finally
    FLock.Leave;
  end;
  
  if DeviceID <> '' then
  begin
    DoLog(Format('设备已断开: %s', [DeviceID]));
    
    if Assigned(FOnClientDisconnect) then
      TThread.Queue(nil, procedure
      begin
        FOnClientDisconnect(Self, DeviceID);
      end);
  end;
end;

procedure TScreenShareServer.TCPServerExecute(AContext: TIdContext);
begin
  // 保持连接活跃，实际数据由 BroadcastFrame 发送
  Sleep(100);
end;

procedure TScreenShareServer.AuthorizeDevice(const ADeviceID: string);
begin
  FLock.Enter;
  try
    if not FAuthorizedDevices.Contains(ADeviceID) then
      FAuthorizedDevices.Add(ADeviceID);
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.RevokeDevice(const ADeviceID: string);
var
  Client: TScreenShareClient;
begin
  FLock.Enter;
  try
    FAuthorizedDevices.Remove(ADeviceID);
    
    if FClients.TryGetValue(ADeviceID, Client) then
    begin
      Client.Authorized := False;
      if (Client.Context <> nil) and Client.Context.Connection.Connected then
        Client.Context.Connection.Disconnect;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.SetAuthorizedDevices(const ADeviceIDs: TArray<string>);
var
  ID: string;
begin
  FLock.Enter;
  try
    FAuthorizedDevices.Clear;
    for ID in ADeviceIDs do
      FAuthorizedDevices.Add(ID);
  finally
    FLock.Leave;
  end;
end;

function TScreenShareServer.IsDeviceAuthorized(const ADeviceID: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FAuthorizedDevices.Contains(ADeviceID);
  finally
    FLock.Leave;
  end;
end;

function TScreenShareServer.GetConnectedClients: TArray<TScreenShareClient>;
var
  I: Integer;
  Client: TScreenShareClient;
begin
  FLock.Enter;
  try
    SetLength(Result, FClients.Count);
    I := 0;
    for Client in FClients.Values do
    begin
      Result[I] := Client;
      Inc(I);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.BroadcastAudio(Data: Pointer; Size: Integer);
begin
  // TODO: Implement audio broadcast
end;

procedure TScreenShareServer.HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
begin
  if FRunning then
    BroadcastAudio(Data, Size);
end;

procedure TScreenShareServer.SetCaptureFullScreen;
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureFullScreen;
end;

procedure TScreenShareServer.SetCaptureMonitor(MonitorIndex: Integer);
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureMonitor(MonitorIndex);
end;

procedure TScreenShareServer.SetCaptureWindow(WndHandle: HWND);
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureWindow(WndHandle);
end;

function TScreenShareServer.GetMonitors: TArray<TMonitorInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetMonitors
  else
    SetLength(Result, 0);
end;

function TScreenShareServer.GetWindows: TArray<TWindowInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetWindows
  else
    SetLength(Result, 0);
end;

end.
