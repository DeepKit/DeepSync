unit uScreenShareServer;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.Diagnostics,
  Winapi.Windows,
  IdContext, IdTCPServer, IdGlobal, IdIOHandler,
  uScreenCapture, uAudioCapture, uAdaptiveEncoder;

type
  // 观众权限类型
  TViewerPermission = (
    vpView,           // 基本观看权限
    vpCursorVisible,  // 光标对其他观众可见
    vpRemoteControl,  // 远程控制权限
    vpAudio           // 音频接收权限
  );
  TViewerPermissions = set of TViewerPermission;

  // 默认权限集
  const
    DEFAULT_VIEWER_PERMISSIONS: TViewerPermissions = [vpView, vpCursorVisible, vpAudio];
    FULL_VIEWER_PERMISSIONS: TViewerPermissions = [vpView, vpCursorVisible, vpRemoteControl, vpAudio];
    MINIMAL_VIEWER_PERMISSIONS: TViewerPermissions = [vpView];

type
  TScreenShareClient = class
  private
    FDeviceID: string;
    FDeviceName: string;
    FContext: TIdContext;
    FConnectedTime: TDateTime;
    FAuthorized: Boolean;
    FPermissions: TViewerPermissions;
    FNickname: string;
  public
    constructor Create;
    function HasPermission(APermission: TViewerPermission): Boolean;
    procedure GrantPermission(APermission: TViewerPermission);
    procedure RevokePermission(APermission: TViewerPermission);
    
    property DeviceID: string read FDeviceID write FDeviceID;
    property DeviceName: string read FDeviceName write FDeviceName;
    property Nickname: string read FNickname write FNickname;
    property Context: TIdContext read FContext write FContext;
    property ConnectedTime: TDateTime read FConnectedTime write FConnectedTime;
    property Authorized: Boolean read FAuthorized write FAuthorized;
    property Permissions: TViewerPermissions read FPermissions write FPermissions;
  end;

  TOnClientConnect = procedure(Sender: TObject; const DeviceID, DeviceName: string) of object;
  TOnClientDisconnect = procedure(Sender: TObject; const DeviceID: string) of object;
  TOnServerLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnPermissionChanged = procedure(Sender: TObject; const DeviceID: string; 
    OldPerms, NewPerms: TViewerPermissions) of object;
  
  // 屏幕共享统计信息
  TScreenShareStats = record
    FrameRate: Double;            // 实际帧率
    CurrentQuality: Integer;      // 当前 JPEG 质量
    AvgFrameSize: Int64;          // 平均帧大小 (字节)
    AvgEncodeTime: Double;        // 平均编码时间 (毫秒)
    BandwidthKBps: Double;        // 带宽 (KB/s)
    DroppedFrames: Integer;       // 丢弃帧数
    TotalFrames: Integer;         // 总帧数
    KeyFrameRatio: Double;        // 关键帧比例
    QueueDepth: Integer;          // 发送队列深度
    ClientCount: Integer;         // 客户端数量
  end;
  
  TOnStatsUpdate = procedure(Sender: TObject; const Stats: TScreenShareStats) of object;

  TScreenShareServer = class
  private
    FTCPServer: TIdTCPServer;
    FScreenCapture: TScreenCapture;
    FAudioCapture: TAudioCapture;
    FAdaptiveEncoder: TAdaptiveEncoder;
    FClients: TObjectDictionary<string, TScreenShareClient>;
    FAuthorizedDevices: TList<string>;
    FLock: TCriticalSection;
    FCaptureThread: TThread;
    FRunning: Boolean;
    FPort: Word;
    FFrameRate: Integer;
    FJPEGQuality: Integer;
    FAudioEnabled: Boolean;
    FDefaultPermissions: TViewerPermissions;
    
    // 智能帧控制
    FEnableAdaptive: Boolean;     // 启用自适应质量
    FEnableDeltaFrame: Boolean;   // 启用增量帧
    FMaxQueueDepth: Integer;      // 最大队列深度
    FCurrentQueueDepth: Integer;  // 当前队列深度
    FStatsUpdateInterval: Integer; // 统计更新间隔 (ms)
    FLastStatsUpdate: Int64;
    
    FOnClientConnect: TOnClientConnect;
    FOnClientDisconnect: TOnClientDisconnect;
    FOnLog: TOnServerLog;
    FOnPermissionChanged: TOnPermissionChanged;
    FOnStatsUpdate: TOnStatsUpdate;
    
    procedure DoLog(const Msg: string);
    procedure DoPermissionChanged(const ADeviceID: string; AOld, ANew: TViewerPermissions);
    procedure DoStatsUpdate;
    procedure TCPServerConnect(AContext: TIdContext);
    procedure TCPServerDisconnect(AContext: TIdContext);
    procedure TCPServerExecute(AContext: TIdContext);
    procedure StartCaptureThread;
    procedure StopCaptureThread;
    procedure BroadcastFrame(AStream: TMemoryStream);
    procedure BroadcastFrameData(const AFrameData: TCaptureFrameData);
    procedure BroadcastAudio(Data: Pointer; Size: Integer);
    procedure HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
    function ReadClientInfo(AContext: TIdContext; out DeviceID, DeviceName: string): Boolean;
    function ShouldSkipFrame: Boolean;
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
    
    // 权限控制 API
    procedure SetClientPermissions(const ADeviceID: string; APermissions: TViewerPermissions);
    procedure GrantClientPermission(const ADeviceID: string; APermission: TViewerPermission);
    procedure RevokeClientPermission(const ADeviceID: string; APermission: TViewerPermission);
    function GetClientPermissions(const ADeviceID: string): TViewerPermissions;
    function ClientHasPermission(const ADeviceID: string; APermission: TViewerPermission): Boolean;
    procedure SetAllClientsPermissions(APermissions: TViewerPermissions);
    
    // 捕获源设置
    procedure SetCaptureFullScreen;
    procedure SetCaptureMonitor(MonitorIndex: Integer);
    procedure SetCaptureWindow(WndHandle: HWND);
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<TWindowInfo>;
    
    // 性能统计
    function GetStats: TScreenShareStats;
    procedure ResetStats;
    
    property Port: Word read FPort write FPort;
    property FrameRate: Integer read FFrameRate write FFrameRate;
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property AudioEnabled: Boolean read FAudioEnabled write FAudioEnabled;
    property Running: Boolean read FRunning;
    property ScreenCapture: TScreenCapture read FScreenCapture;
    property DefaultPermissions: TViewerPermissions read FDefaultPermissions write FDefaultPermissions;
    property EnableAdaptive: Boolean read FEnableAdaptive write FEnableAdaptive;
    property EnableDeltaFrame: Boolean read FEnableDeltaFrame write FEnableDeltaFrame;
    property MaxQueueDepth: Integer read FMaxQueueDepth write FMaxQueueDepth;
    property StatsUpdateInterval: Integer read FStatsUpdateInterval write FStatsUpdateInterval;
    property AdaptiveEncoder: TAdaptiveEncoder read FAdaptiveEncoder;
    
    property OnClientConnect: TOnClientConnect read FOnClientConnect write FOnClientConnect;
    property OnClientDisconnect: TOnClientDisconnect read FOnClientDisconnect write FOnClientDisconnect;
    property OnLog: TOnServerLog read FOnLog write FOnLog;
    property OnPermissionChanged: TOnPermissionChanged read FOnPermissionChanged write FOnPermissionChanged;
    property OnStatsUpdate: TOnStatsUpdate read FOnStatsUpdate write FOnStatsUpdate;
  end;

const
  SCREEN_SHARE_PORT = 9527;
  PROTOCOL_MAGIC = $53534852;  // 'SSHR' - Screen Share
  CMD_AUTH = 1;
  CMD_FRAME = 2;
  CMD_AUDIO = 3;
  CMD_DELTA_FRAME = 4;  // 增量帧
  CMD_AUTH_OK = 10;
  CMD_AUTH_FAIL = 11;
  
  DEFAULT_MAX_QUEUE_DEPTH = 5;
  DEFAULT_STATS_UPDATE_INTERVAL = 1000;  // 1 秒

implementation

uses
  UniBase.i18n;

function HostToNetwork(const AValue: UInt16): UInt16; overload;
begin
  Result := (AValue shr 8) or (AValue shl 8);
end;

function HostToNetwork(const AValue: UInt32): UInt32; overload;
begin
  Result := ((AValue and $FF) shl 24) or ((AValue and $FF00) shl 8) or
            ((AValue and $FF0000) shr 8) or ((AValue and $FF000000) shr 24);
end;

function HostToNetwork(const AValue: UInt64): UInt64; overload;
begin
  Result := ((AValue and $FF) shl 56) or ((AValue and $FF00) shl 40) or
            ((AValue and $FF0000) shl 24) or ((AValue and $FF000000) shl 8) or
            ((AValue and $FF00000000) shr 8) or ((AValue and $FF0000000000) shr 24) or
            ((AValue and $FF000000000000) shr 40) or ((AValue and $FF00000000000000) shr 56);
end;

{ TScreenShareClient }

constructor TScreenShareClient.Create;
begin
  inherited Create;
  FPermissions := DEFAULT_VIEWER_PERMISSIONS;
  FAuthorized := False;
  FNickname := '';
end;

function TScreenShareClient.HasPermission(APermission: TViewerPermission): Boolean;
begin
  Result := APermission in FPermissions;
end;

procedure TScreenShareClient.GrantPermission(APermission: TViewerPermission);
begin
  Include(FPermissions, APermission);
end;

procedure TScreenShareClient.RevokePermission(APermission: TViewerPermission);
begin
  Exclude(FPermissions, APermission);
end;

{ TScreenShareServer }

constructor TScreenShareServer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FClients := TObjectDictionary<string, TScreenShareClient>.Create([doOwnsValues]);
  FAuthorizedDevices := TList<string>.Create;
  FScreenCapture := TScreenCapture.Create;
  FAudioCapture := TAudioCapture.Create;
  FAudioCapture.OnAudioData := HandleAudioData;
  FAdaptiveEncoder := TAdaptiveEncoder.Create;
  
  FTCPServer := TIdTCPServer.Create(nil);
  FTCPServer.OnConnect := TCPServerConnect;
  FTCPServer.OnDisconnect := TCPServerDisconnect;
  FTCPServer.OnExecute := TCPServerExecute;
  
  FPort := SCREEN_SHARE_PORT;
  FFrameRate := 15;
  FJPEGQuality := 60;
  FAudioEnabled := False;
  FRunning := False;
  FDefaultPermissions := DEFAULT_VIEWER_PERMISSIONS;
  
  // 智能帧控制默认值
  FEnableAdaptive := True;
  FEnableDeltaFrame := True;
  FMaxQueueDepth := DEFAULT_MAX_QUEUE_DEPTH;
  FCurrentQueueDepth := 0;
  FStatsUpdateInterval := DEFAULT_STATS_UPDATE_INTERVAL;
  FLastStatsUpdate := 0;
end;

destructor TScreenShareServer.Destroy;
begin
  Stop;
  FreeAndNil(FTCPServer);
  FreeAndNil(FAudioCapture);
  FreeAndNil(FScreenCapture);
  FreeAndNil(FAdaptiveEncoder);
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

procedure TScreenShareServer.DoPermissionChanged(const ADeviceID: string; 
  AOld, ANew: TViewerPermissions);
begin
  if Assigned(FOnPermissionChanged) then
    TThread.Queue(nil, procedure
    begin
      FOnPermissionChanged(Self, ADeviceID, AOld, ANew);
    end);
end;

procedure TScreenShareServer.DoStatsUpdate;
var
  Stats: TScreenShareStats;
begin
  if not Assigned(FOnStatsUpdate) then Exit;
  
  Stats := GetStats;
  TThread.Queue(nil, procedure
  begin
    FOnStatsUpdate(Self, Stats);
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
        DoLog(T('ScreenShare.AudioCaptureStarted'))
      else
        DoLog(T('ScreenShare.AudioCaptureStartFailed'));
    end;
    
    DoLog(TFmt('ScreenShare.ServiceStartedFmt', [FPort]));
    Result := True;
  except
    on E: Exception do
    begin
      DoLog(TFmt('ScreenShare.ServiceStartFailedFmt', [E.Message]));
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
  
  DoLog(T('ScreenShare.ServiceStopped'));
end;

function TScreenShareServer.ShouldSkipFrame: Boolean;
begin
  // 当队列深度超过阈值时跳过帧
  Result := FCurrentQueueDepth > FMaxQueueDepth;
end;

procedure TScreenShareServer.StartCaptureThread;
begin
  FAdaptiveEncoder.Reset;
  FLastStatsUpdate := GetTickCount64;
  
  FCaptureThread := TThread.CreateAnonymousThread(
    procedure
    var
      FrameData: TCaptureFrameData;
      FrameInterval: Integer;
      StartTime: Int64;
      EncodeTime: Double;
      CurrentQuality: Integer;
      Now: Int64;
    begin
      FrameInterval := 1000 div FFrameRate;
      FAdaptiveEncoder.TargetFrameRate := FFrameRate;
      
      while FRunning do
      begin
        try
          // 智能帧丢弃：队列太深时跳过
          if ShouldSkipFrame then
          begin
            FAdaptiveEncoder.RecordDroppedFrame;
            Sleep(FrameInterval div 2);  // 省略一半时间
            Continue;
          end;
          
          // 获取自适应质量
          if FEnableAdaptive then
            CurrentQuality := FAdaptiveEncoder.GetRecommendedQuality
          else
            CurrentQuality := FJPEGQuality;
          
          FScreenCapture.JPEGQuality := CurrentQuality;
          FScreenCapture.EnableDelta := FEnableDeltaFrame;
          
          StartTime := GetTickCount64;
          
          // 捕获帧（支持增量编码）
          if FEnableDeltaFrame then
          begin
            FrameData := FScreenCapture.CaptureFrame;
            EncodeTime := GetTickCount64 - StartTime;
            
            if FrameData.FullWidth > 0 then
            begin
              BroadcastFrameData(FrameData);
              FAdaptiveEncoder.RecordFrame(
                FrameData.TotalSize, 
                EncodeTime, 
                FrameData.FrameType = cftKeyFrame
              );
            end;
          end
          else
          begin
            // 传统全帧模式
            var Stream := FScreenCapture.CaptureToJPEG;
            EncodeTime := GetTickCount64 - StartTime;
            
            if Stream <> nil then
            begin
              try
                BroadcastFrame(Stream);
                FAdaptiveEncoder.RecordFrame(Stream.Size, EncodeTime, True);
              finally
                Stream.Free;
              end;
            end;
          end;
          
          // 记录队列深度
          FAdaptiveEncoder.RecordQueueDepth(FCurrentQueueDepth);
          
          // 更新统计
          Now := GetTickCount64;
          if Now - FLastStatsUpdate >= FStatsUpdateInterval then
          begin
            FLastStatsUpdate := Now;
            DoStatsUpdate;
          end;
        except
          on E: Exception do
            DoLog(TFmt('ScreenShare.CaptureErrorFmt', [E.Message]));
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
  SentCount: Integer;
begin
  SentCount := 0;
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
        
        Inc(FCurrentQueueDepth);
        try
        Client.Context.Connection.IOHandler.Write(Cmd);
          // FrameSize is Cardinal, Write(Cardinal) is BE
          Client.Context.Connection.IOHandler.Write(FrameSize);
          Client.Context.Connection.IOHandler.Write(AStream, FrameSize);
          Inc(SentCount);
        finally
          Dec(FCurrentQueueDepth);
        end;
      except
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.BroadcastFrameData(const AFrameData: TCaptureFrameData);
var
  Client: TScreenShareClient;
  Stream: TMemoryStream;
  Cmd: Byte;
  FrameSize: Cardinal;
  RectCount: Word;
  I: Integer;
  R: TRect;
  DataLen: Cardinal;
  // Temp vars for BE conversion
  TempInt64: Int64;
  TempInt32: Integer;
  TempWord: Word;
  TempCardinal: Cardinal;
  TempRect: TRect;
begin
  // 构建帧数据流
  Stream := TMemoryStream.Create;
  try
    if AFrameData.FrameType = cftKeyFrame then
    begin
      // 关键帧：简单格式
      Cmd := CMD_FRAME;
      // FrameSize is Cardinal
      FrameSize := Length(AFrameData.FullData);
      TempCardinal := HostToNetwork(Cardinal(FrameSize)); // Explicit BE
      
      Stream.WriteBuffer(Cmd, 1);
      Stream.WriteBuffer(TempCardinal, SizeOf(Cardinal));
      if FrameSize > 0 then
        Stream.WriteBuffer(AFrameData.FullData[0], FrameSize);
    end
    else
    begin
      // 增量帧：带脏矩形列表
      Cmd := CMD_DELTA_FRAME;
      Stream.WriteBuffer(Cmd, 1);
      
      // Timestamp (BE)
      TempInt64 := HostToNetwork(AFrameData.Timestamp);
      Stream.WriteBuffer(TempInt64, SizeOf(Int64));
      
      // FullWidth (BE)
      TempInt32 := Integer(HostToNetwork(Cardinal(AFrameData.FullWidth)));
      Stream.WriteBuffer(TempInt32, SizeOf(Integer));
      
      // FullHeight (BE)
      TempInt32 := Integer(HostToNetwork(Cardinal(AFrameData.FullHeight)));
      Stream.WriteBuffer(TempInt32, SizeOf(Integer));
      
      RectCount := Length(AFrameData.DirtyRects);
      TempWord := HostToNetwork(RectCount);
      Stream.WriteBuffer(TempWord, SizeOf(Word));
      
      for I := 0 to RectCount - 1 do
      begin
        R := AFrameData.DirtyRects[I].Rect;
        // Rect (4x Integer BE)
        TempRect.Left := Integer(HostToNetwork(Cardinal(R.Left)));
        TempRect.Top := Integer(HostToNetwork(Cardinal(R.Top)));
        TempRect.Right := Integer(HostToNetwork(Cardinal(R.Right)));
        TempRect.Bottom := Integer(HostToNetwork(Cardinal(R.Bottom)));
        Stream.WriteBuffer(TempRect, SizeOf(TRect));
        
        DataLen := Length(AFrameData.DirtyRects[I].Data);
        TempCardinal := HostToNetwork(DataLen);
        Stream.WriteBuffer(TempCardinal, SizeOf(Cardinal));
        
        if DataLen > 0 then
          Stream.WriteBuffer(AFrameData.DirtyRects[I].Data[0], DataLen);
      end;
    end;
    
    // 广播给所有客户端
    FLock.Enter;
    try
      for Client in FClients.Values do
      begin
        if not Client.Authorized then Continue;
        if Client.Context = nil then Continue;
        if Client.Context.Connection = nil then Continue;
        if not Client.Context.Connection.Connected then Continue;
        
        try
          Stream.Position := 0;
          Inc(FCurrentQueueDepth);
          try
            Client.Context.Connection.IOHandler.Write(Stream, Stream.Size);
          finally
            Dec(FCurrentQueueDepth);
          end;
        except
        end;
      end;
    finally
      FLock.Leave;
    end;
  finally
    Stream.Free;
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
    Magic := AContext.Connection.IOHandler.ReadUInt32;
    if Magic <> PROTOCOL_MAGIC then Exit;
    
    Cmd := AContext.Connection.IOHandler.ReadByte;
    if Cmd <> CMD_AUTH then Exit;
    
    IDLen := AContext.Connection.IOHandler.ReadUInt16;
    DeviceID := AContext.Connection.IOHandler.ReadString(IDLen, IndyTextEncoding_UTF8);
    
    NameLen := AContext.Connection.IOHandler.ReadUInt16;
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
    DoLog(TFmt('ScreenShare.DeviceRejectedUnauthorizedFmt', [DeviceName, DeviceID]));
    AContext.Connection.Disconnect;
    Exit;
  end;
  
  Client := TScreenShareClient.Create;
  Client.DeviceID := DeviceID;
  Client.DeviceName := DeviceName;
  Client.Context := AContext;
  Client.ConnectedTime := Now;
  Client.Authorized := True;
  Client.Permissions := FDefaultPermissions;
  
  FLock.Enter;
  try
    FClients.AddOrSetValue(DeviceID, Client);
  finally
    FLock.Leave;
  end;
  
  DoLog(TFmt('ScreenShare.DeviceConnectedFmt', [DeviceName, DeviceID]));
  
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
    DoLog(TFmt('ScreenShare.DeviceDisconnectedFmt', [DeviceID]));
    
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
var
  Client: TScreenShareClient;
  AudioData: TIdBytes;
begin
  if (Data = nil) or (Size <= 0) then Exit;
  
  // 构建音频数据包
  SetLength(AudioData, Size + 5);  // 1 byte cmd + 4 bytes size + data
  AudioData[0] := CMD_AUDIO;
  AudioData[1] := (Size shr 24) and $FF;
  AudioData[2] := (Size shr 16) and $FF;
  AudioData[3] := (Size shr 8) and $FF;
  AudioData[4] := Size and $FF;
  Move(Data^, AudioData[5], Size);
  
  FLock.Enter;
  try
    for Client in FClients.Values do
    begin
      if not Client.Authorized then Continue;
      if Client.Context = nil then Continue;
      if Client.Context.Connection = nil then Continue;
      if not Client.Context.Connection.Connected then Continue;
      
      try
        Client.Context.Connection.IOHandler.Write(AudioData);
      except
        // 忽略单个客户端的发送错误
      end;
    end;
  finally
    FLock.Leave;
  end;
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

{ Performance Stats }

function TScreenShareServer.GetStats: TScreenShareStats;
var
  EncoderStats: TEncoderStats;
begin
  EncoderStats := FAdaptiveEncoder.Stats;
  
  Result.FrameRate := EncoderStats.FrameRate;
  Result.CurrentQuality := EncoderStats.CurrentQuality;
  Result.AvgFrameSize := EncoderStats.AvgFrameSize;
  Result.AvgEncodeTime := EncoderStats.AvgEncodeTime;
  Result.BandwidthKBps := EncoderStats.BandwidthKBps;
  Result.DroppedFrames := EncoderStats.DroppedFrames;
  Result.TotalFrames := EncoderStats.TotalFrames;
  Result.KeyFrameRatio := EncoderStats.KeyFrameRatio;
  Result.QueueDepth := FCurrentQueueDepth;
  
  FLock.Enter;
  try
    Result.ClientCount := FClients.Count;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.ResetStats;
begin
  FAdaptiveEncoder.Reset;
end;

{ Permission Control API }

procedure TScreenShareServer.SetClientPermissions(const ADeviceID: string; 
  APermissions: TViewerPermissions);
var
  Client: TScreenShareClient;
  OldPerms: TViewerPermissions;
begin
  FLock.Enter;
  try
    if FClients.TryGetValue(ADeviceID, Client) then
    begin
      OldPerms := Client.Permissions;
      if OldPerms <> APermissions then
      begin
        Client.Permissions := APermissions;
        DoPermissionChanged(ADeviceID, OldPerms, APermissions);
        DoLog(TFmt('ScreenShare.PermissionChangedFmt', [Client.DeviceName]));
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.GrantClientPermission(const ADeviceID: string; 
  APermission: TViewerPermission);
var
  Client: TScreenShareClient;
  OldPerms: TViewerPermissions;
begin
  FLock.Enter;
  try
    if FClients.TryGetValue(ADeviceID, Client) then
    begin
      if not (APermission in Client.Permissions) then
      begin
        OldPerms := Client.Permissions;
        Client.GrantPermission(APermission);
        DoPermissionChanged(ADeviceID, OldPerms, Client.Permissions);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.RevokeClientPermission(const ADeviceID: string; 
  APermission: TViewerPermission);
var
  Client: TScreenShareClient;
  OldPerms: TViewerPermissions;
begin
  FLock.Enter;
  try
    if FClients.TryGetValue(ADeviceID, Client) then
    begin
      if APermission in Client.Permissions then
      begin
        OldPerms := Client.Permissions;
        Client.RevokePermission(APermission);
        DoPermissionChanged(ADeviceID, OldPerms, Client.Permissions);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TScreenShareServer.GetClientPermissions(const ADeviceID: string): TViewerPermissions;
var
  Client: TScreenShareClient;
begin
  Result := [];
  FLock.Enter;
  try
    if FClients.TryGetValue(ADeviceID, Client) then
      Result := Client.Permissions;
  finally
    FLock.Leave;
  end;
end;

function TScreenShareServer.ClientHasPermission(const ADeviceID: string; 
  APermission: TViewerPermission): Boolean;
var
  Client: TScreenShareClient;
begin
  Result := False;
  FLock.Enter;
  try
    if FClients.TryGetValue(ADeviceID, Client) then
      Result := Client.HasPermission(APermission);
  finally
    FLock.Leave;
  end;
end;

procedure TScreenShareServer.SetAllClientsPermissions(APermissions: TViewerPermissions);
var
  Client: TScreenShareClient;
  OldPerms: TViewerPermissions;
begin
  FLock.Enter;
  try
    for Client in FClients.Values do
    begin
      OldPerms := Client.Permissions;
      if OldPerms <> APermissions then
      begin
        Client.Permissions := APermissions;
        DoPermissionChanged(Client.DeviceID, OldPerms, APermissions);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

end.
