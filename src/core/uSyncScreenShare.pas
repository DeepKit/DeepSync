unit uSyncScreenShare;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.Types,
  FMX.Graphics, FMX.Types,
  uSyncthingAPI, uSyncthingRelay, uScreenShareProtocol, uScreenCapture, uAudioCapture;

type
  TSyncScreenShareMode = (ssmBroadcaster, ssmViewer);
  
  TOnScreenShareFrame = procedure(Sender: TObject; ABitmap: TBitmap) of object;
  TOnScreenShareAudio = procedure(Sender: TObject; Data: Pointer; Size: Integer) of object;
  TOnScreenShareLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnScreenShareState = procedure(Sender: TObject; Connected: Boolean) of object;
  TOnScreenShareStats = procedure(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer) of object;

  TScreenShareCursorInfo = record
    DeviceID: string;
    Nickname: string;
    XNorm: Single; // 0..1
    YNorm: Single; // 0..1
  end;

  TOnScreenShareCursor = procedure(Sender: TObject; const Info: TScreenShareCursorInfo) of object;

  { TSyncScreenShare - 基于 Syncthing 的屏幕共享服务 }
  TSyncScreenShare = class
  private
    FMode: TSyncScreenShareMode;
    FSyncthingAPI: TSyncthingAPI;
    FBridge: TSyncthingScreenShareBridge;
    
    // 广播端
    FScreenCapture: TScreenCapture;
    FAudioCapture: TAudioCapture;
    FPacketBuilder: TPacketBuilder;
    FDeltaEncoder: TDeltaEncoder;
    FCaptureThread: TThread;
    
    // 观看端
    FPacketParser: TPacketParser;
    FAudioPlayer: TAudioPlayer;
    FDisplayBitmap: TBitmap;
    
    // 设置
    FFrameRate: Integer;
    FJPEGQuality: Integer;
    FAudioEnabled: Boolean;
    FUseDeltaEncoding: Boolean;
    FKeyFrameInterval: Integer;  // 关键帧间隔（帧数）
    
    // 状态
    FRunning: Boolean;
    FFrameCount: Integer;       // 用于关键帧间隔计数
    FStatFrameCount: Integer;   // 用于 FPS 统计
    FBytesSent: Int64;
    FBytesReceived: Int64;
    FCursorEnabled: Boolean;  // 是否发送本机光标（主播端权限开关）
    FLastStatsTime: UInt64;
    FCurrentFPS: Single;
    FCurrentBitrate: Integer;
    
    // 本地身份（用于多光标标识）
    FLocalDeviceID: string;
    FLocalDeviceName: string;
    
    // 事件
    FOnFrame: TOnScreenShareFrame;
    FOnAudio: TOnScreenShareAudio;
    FOnLog: TOnScreenShareLog;
    FOnState: TOnScreenShareState;
    FOnStats: TOnScreenShareStats;
    FOnCursor: TOnScreenShareCursor;
    
    procedure DoLog(const Msg: string);
    procedure DoStateChanged(AConnected: Boolean);
    procedure DoCursor(const Info: TScreenShareCursorInfo);
    procedure HandleBridgeData(Sender: TObject; Data: TBytes);
    procedure HandleBridgeState(Sender: TObject; Connected: Boolean);
    procedure HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
    
    procedure CaptureLoop;
    procedure ProcessPacket(const APacket: TScreenSharePacket);
    procedure UpdateStats;
    function GetConnected: Boolean;
    function GetLastConnectError: string;
    procedure InitLocalIdentity;
  public
    constructor Create(AAPI: TSyncthingAPI; AMode: TSyncScreenShareMode);
    destructor Destroy; override;
    
    // 广播端接口
    function StartBroadcast(APort: Word = 9528): Boolean;
    procedure SetCaptureSource(ASourceType: TCaptureSourceType; AIndex: NativeInt = 0);
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<uScreenCapture.TWindowInfo>;
    
    // 观看端接口
    function ConnectToDevice(const ADeviceID: string; APort: Word = 9528): Boolean;
    procedure RequestKeyFrame;
    
    // 通用接口
    procedure Stop;
    function GetAvailableDevices: TArray<TDeviceConnectionInfo>;
    
    /// <summary>在广播端发送当前光标位置（0..1 归一化坐标，仅 ssmBroadcaster 有效）</summary>
    procedure SendCursor(AXNorm, AYNorm: Single);
    
    // 属性
    property Mode: TSyncScreenShareMode read FMode;
    property Running: Boolean read FRunning;
    property Connected: Boolean read GetConnected;
    property LastConnectError: string read GetLastConnectError;
    
    property FrameRate: Integer read FFrameRate write FFrameRate;
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property AudioEnabled: Boolean read FAudioEnabled write FAudioEnabled;
    property UseDeltaEncoding: Boolean read FUseDeltaEncoding write FUseDeltaEncoding;
    property KeyFrameInterval: Integer read FKeyFrameInterval write FKeyFrameInterval;
    
    /// <summary>是否启用光标广播（仅 ssmBroadcaster 有效）</summary>
    property CursorEnabled: Boolean read FCursorEnabled write FCursorEnabled;
    
    property CurrentFPS: Single read FCurrentFPS;
    property CurrentBitrate: Integer read FCurrentBitrate;
    
    // 事件
    property OnFrame: TOnScreenShareFrame read FOnFrame write FOnFrame;
    property OnAudio: TOnScreenShareAudio read FOnAudio write FOnAudio;
    property OnLog: TOnScreenShareLog read FOnLog write FOnLog;
    property OnState: TOnScreenShareState read FOnState write FOnState;
    property OnStats: TOnScreenShareStats read FOnStats write FOnStats;
    property OnCursor: TOnScreenShareCursor read FOnCursor write FOnCursor;
  end;

implementation

uses
  FMX.Platform,
  DeepBase.i18n, DeepBase.Config,
  uSyncthingModels;

function GetScreenShareTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function TryGetScreenShareCursorPos(out APoint: TPoint): Boolean;
var
  MouseService: IFMXMouseService;
  MousePos: TPointF;
begin
  APoint := Point(0, 0);
  Result := TPlatformServices.Current.SupportsPlatformService(
    IFMXMouseService, MouseService);
  if not Result then
    Exit;

  MousePos := MouseService.GetMousePos;
  APoint := Point(Round(MousePos.X), Round(MousePos.Y));
end;

{ TSyncScreenShare }

constructor TSyncScreenShare.Create(AAPI: TSyncthingAPI; AMode: TSyncScreenShareMode);
begin
  inherited Create;
  FMode := AMode;
  FSyncthingAPI := AAPI;
  FRunning := False;
  FLocalDeviceID := '';
  FLocalDeviceName := '';
  
  InitLocalIdentity;
  
  // 默认设置
  FFrameRate := 15;
  FJPEGQuality := 60;
  FAudioEnabled := False;
  FUseDeltaEncoding := True;
  FKeyFrameInterval := 30;  // 每 30 帧一个关键帧
  FCursorEnabled := True;
  
  // 创建桥接
  FBridge := TSyncthingScreenShareBridge.Create(AAPI);
  FBridge.LocalDeviceID := FLocalDeviceID;
  FBridge.SignalingServerURL := Trim(GetConfig('WebRTC.SignalingServerURL', ''));
  FBridge.OnDataReceived := HandleBridgeData;
  FBridge.OnStateChanged := HandleBridgeState;
  
  // 创建通用组件
  FPacketBuilder := TPacketBuilder.Create;
  
  // 根据模式创建组件
  if AMode = ssmBroadcaster then
  begin
    FScreenCapture := TScreenCapture.Create;
    FAudioCapture := TAudioCapture.Create;
    FAudioCapture.OnAudioData := HandleAudioData;
    FDeltaEncoder := TDeltaEncoder.Create;
  end
  else
  begin
    FPacketParser := TPacketParser.Create;
    FAudioPlayer := TAudioPlayer.Create;
    FDisplayBitmap := FMX.Graphics.TBitmap.Create;
  end;
end;

destructor TSyncScreenShare.Destroy;
begin
  Stop;
  
  FreeAndNil(FDisplayBitmap);
  FreeAndNil(FAudioPlayer);
  FreeAndNil(FPacketParser);
  FreeAndNil(FDeltaEncoder);
  FreeAndNil(FPacketBuilder);
  FreeAndNil(FAudioCapture);
  FreeAndNil(FScreenCapture);
  FreeAndNil(FBridge);
  
  inherited;
end;

procedure TSyncScreenShare.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

procedure TSyncScreenShare.DoCursor(const Info: TScreenShareCursorInfo);
begin
  if Assigned(FOnCursor) then
    FOnCursor(Self, Info);
end;

procedure TSyncScreenShare.DoStateChanged(AConnected: Boolean);
begin
  if Assigned(FOnState) then
    FOnState(Self, AConnected);
end;

function TSyncScreenShare.GetConnected: Boolean;
begin
  Result := Assigned(FBridge) and FBridge.Connected;
end;

procedure TSyncScreenShare.InitLocalIdentity;
var
  Dev: TSTDevice;
begin
  if not Assigned(FSyncthingAPI) then
    Exit;

  try
    // 使用 Syncthing 的 MyID 作为设备标识
    if (FSyncthingAPI.SystemStatus.MyID <> '') then
      FLocalDeviceID := FSyncthingAPI.SystemStatus.MyID
    else
      FLocalDeviceID := 'HOST';

    // 从设备列表中查找本机名称
    FLocalDeviceName := '';
    for Dev in FSyncthingAPI.Devices do
    begin
      if Dev.DeviceID = FLocalDeviceID then
      begin
        FLocalDeviceName := Dev.Name;
        Break;
      end;
    end;

    if FLocalDeviceName = '' then
      FLocalDeviceName := T('ScreenShare.HostName');
  except
    // 静默失败，使用默认值
    if FLocalDeviceID = '' then
      FLocalDeviceID := 'HOST';
    if FLocalDeviceName = '' then
      FLocalDeviceName := T('ScreenShare.HostName');
  end;
end;

procedure TSyncScreenShare.HandleBridgeData(Sender: TObject; Data: TBytes);
var
  Packet: TScreenSharePacket;
begin
  if FMode = ssmViewer then
  begin
    FBytesReceived := FBytesReceived + Length(Data);
    FPacketParser.AddData(Data);
    
    while FPacketParser.TryParsePacket(Packet) do
      ProcessPacket(Packet);
  end;
end;

procedure TSyncScreenShare.HandleBridgeState(Sender: TObject; Connected: Boolean);
begin
  DoStateChanged(Connected);
  
  if Connected then
  begin
    DoLog(T('ScreenShare.ConnectionEstablished'));
    
    if FMode = ssmViewer then
    begin
      // 观看端：开始播放音频
      if FAudioEnabled and Assigned(FAudioPlayer) then
      begin
        if TAudioPlayer.IsSupported then
          FAudioPlayer.Open
        else
          DoLog(T('ScreenShare.AudioPlaybackUnsupported'));
      end;
        
      // 请求关键帧
      RequestKeyFrame;
    end;
  end
  else
  begin
    DoLog(T('ScreenShare.ConnectionDisconnected'));
    
    if FMode = ssmViewer then
    begin
      if Assigned(FAudioPlayer) then
        FAudioPlayer.Close;
    end;
  end;
end;

procedure TSyncScreenShare.HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
var
  AudioPacket: TBytes;
  AudioData: TBytes;
begin
  if not FRunning or not FAudioEnabled then Exit;
  if not FBridge.Connected then Exit;
  
  SetLength(AudioData, Size);
  Move(Data^, AudioData[0], Size);
  
  AudioPacket := FPacketBuilder.BuildAudioPacket(AudioData);
  FBridge.Send(AudioPacket);
  FBytesSent := FBytesSent + Length(AudioPacket);
end;

function TSyncScreenShare.StartBroadcast(APort: Word): Boolean;
begin
  Result := False;
  if FMode <> ssmBroadcaster then Exit;
  if FRunning then Exit;
  if not TScreenCapture.IsSupported then
  begin
    DoLog(T('ScreenShare.ScreenCaptureUnsupported'));
    Exit;
  end;
  
  FBridge.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.BroadcastStartingFmt', [APort]));
  
  if not FBridge.StartServer(APort) then
  begin
    DoLog(T('ScreenShare.BroadcastFailed'));
    Exit;
  end;
  
  FRunning := True;
  FFrameCount := 0;
  FStatFrameCount := 0;
  FBytesSent := 0;
  FLastStatsTime := GetScreenShareTickCount;
  
  // 启动捕获线程
  FCaptureThread := TThread.CreateAnonymousThread(CaptureLoop);
  FCaptureThread.FreeOnTerminate := False;
  FCaptureThread.Start;
  
  // 启动音频捕获
  if FAudioEnabled and Assigned(FAudioCapture) then
  begin
    if TAudioCapture.IsSupported then
    begin
      if not FAudioCapture.Start then
        DoLog(T('ScreenShare.AudioCaptureStartFailed'));
    end
    else
      DoLog(T('ScreenShare.AudioCaptureUnsupported'));
  end;
  
  DoLog(T('ScreenShare.BroadcastStarted'));
  Result := True;
end;

function TSyncScreenShare.ConnectToDevice(const ADeviceID: string; APort: Word): Boolean;
begin
  Result := False;
  if FMode <> ssmViewer then Exit;
  if FRunning then Exit;
  
  FBridge.OnLog := FOnLog;
  
  DoLog(TFmt('ScreenShare.ConnectingTo', [ADeviceID]));
  
  FRunning := True;
  FBytesReceived := 0;
  FLastStatsTime := GetScreenShareTickCount;
  
  Result := FBridge.ConnectToDevice(ADeviceID, APort);
  
  if not Result then
    FRunning := False;
end;

function TSyncScreenShare.GetLastConnectError: string;
begin
  if Assigned(FBridge) then
    Result := FBridge.LastConnectError
  else
    Result := '';
end;

procedure TSyncScreenShare.Stop;
begin
  FRunning := False;
  
  // 停止捕获线程
  if Assigned(FCaptureThread) then
  begin
    FCaptureThread.Terminate;
    FCaptureThread.WaitFor;
    FreeAndNil(FCaptureThread);
  end;
  
  // 停止音频
  if Assigned(FAudioCapture) and FAudioCapture.Running then
    FAudioCapture.Stop;
    
  if Assigned(FAudioPlayer) then
    FAudioPlayer.Close;
  
  // 停止连接
  FBridge.Stop;
  
  // 重置差分编码器
  if Assigned(FDeltaEncoder) then
    FDeltaEncoder.Reset;
    
  if Assigned(FPacketParser) then
    FPacketParser.Clear;
  
  DoLog(T('ScreenShare.Stopped'));
end;

procedure TSyncScreenShare.CaptureLoop;
var
  Frame: TCaptureFrameData;
  Packet: TBytes;
  FrameInterval: Integer;
  CursorPos: TPoint;
  ScreenRect: TRect;
  XNorm, YNorm: Single;
  I: Integer;
begin
  FrameInterval := 1000 div FFrameRate;
  FScreenCapture.JPEGQuality := FJPEGQuality;
  FScreenCapture.EnableDelta := FUseDeltaEncoding;
  FScreenCapture.KeyFrameInterval := FKeyFrameInterval;
  
  while FRunning do
  begin
    try
      // 检查是否有连接
      if not FBridge.Connected then
      begin
        TThread.Sleep(100);
        Continue;
      end;
      
      // 捕获帧（自动处理关键帧/增量帧判断）
      Frame := FScreenCapture.CaptureFrame;
      
      Inc(FFrameCount);
      Inc(FStatFrameCount);
      
      if Frame.FrameType = cftKeyFrame then
      begin
        // 关键帧：发送完整 JPEG
        if Length(Frame.FullData) > 0 then
        begin
          Packet := FPacketBuilder.BuildKeyFrame(Frame.FullData);
          if FBridge.Send(Packet) then
            FBytesSent := FBytesSent + Length(Packet);
        end;
      end
      else
      begin
        // 增量帧：逐个脏矩形发送
        for I := 0 to High(Frame.DirtyRects) do
        begin
          if Length(Frame.DirtyRects[I].Data) > 0 then
          begin
            Packet := FPacketBuilder.BuildDeltaFrame(
              Frame.DirtyRects[I].Data,
              Frame.DirtyRects[I].Rect.Left,
              Frame.DirtyRects[I].Rect.Top,
              Frame.DirtyRects[I].Rect.Width,
              Frame.DirtyRects[I].Rect.Height);
            if FBridge.Send(Packet) then
              FBytesSent := FBytesSent + Length(Packet);
          end;
        end;
      end;
      
      // 发送当前光标位置（仅广播端）
      if FBridge.Connected then
      begin
        ScreenRect := FScreenCapture.CaptureRect;
        if (ScreenRect.Width > 0) and (ScreenRect.Height > 0) then
        begin
          if TryGetScreenShareCursorPos(CursorPos) then
          begin
            XNorm := (CursorPos.X - ScreenRect.Left) / ScreenRect.Width;
            YNorm := (CursorPos.Y - ScreenRect.Top) / ScreenRect.Height;
            SendCursor(XNorm, YNorm);
          end;
        end;
      end;
      
      // 更新统计
      UpdateStats;
      
      TThread.Sleep(FrameInterval);
    except
      on E: Exception do
        DoLog(TFmt('ScreenShare.CaptureErrorFmt', [E.Message]));
    end;
  end;
end;

procedure TSyncScreenShare.ProcessPacket(const APacket: TScreenSharePacket);
var
  Stream: TMemoryStream;
  Info: TScreenShareCursorInfo;
  DevLen, NickLen: Integer;
  Offset: Integer;
  XWord, YWord: Word;
  DevBytes, NickBytes: TBytes;
begin
  case APacket.FrameType of
    ftKeyFrame:
    begin
      // 关键帧：加载完整 JPEG
      Stream := TMemoryStream.Create;
      try
        Stream.WriteBuffer(APacket.Data[0], Length(APacket.Data));
        Stream.Position := 0;
        
        FDisplayBitmap.LoadFromStream(Stream);
        
        if Assigned(FOnFrame) then
          FOnFrame(Self, FDisplayBitmap);
          
        Inc(FStatFrameCount);
        UpdateStats;
      finally
        Stream.Free;
      end;
    end;
    
    ftDeltaFrame:
    begin
      // 增量帧：解码区域 JPEG 并绘制到对应位置
      if (Length(APacket.Data) > 0) and (APacket.RegionW > 0) and (APacket.RegionH > 0) then
      begin
        var RegionBmp := FMX.Graphics.TBitmap.Create;
        try
          Stream := TMemoryStream.Create;
          try
            Stream.WriteBuffer(APacket.Data[0], Length(APacket.Data));
            Stream.Position := 0;
            RegionBmp.LoadFromStream(Stream);
          finally
            Stream.Free;
          end;
          
          // 绘制到显示位图的对应位置
          if FDisplayBitmap.Canvas.BeginScene then
          try
            FDisplayBitmap.Canvas.DrawBitmap(RegionBmp,
              RectF(0, 0, RegionBmp.Width, RegionBmp.Height),
              RectF(APacket.RegionX, APacket.RegionY,
                    APacket.RegionX + APacket.RegionW,
                    APacket.RegionY + APacket.RegionH),
              1.0);
          finally
            FDisplayBitmap.Canvas.EndScene;
          end;
        finally
          RegionBmp.Free;
        end;
        
        if Assigned(FOnFrame) then
          FOnFrame(Self, FDisplayBitmap);
          
        Inc(FStatFrameCount);
        UpdateStats;
      end;
    end;
    
    ftAudio:
    begin
      // 播放音频
      if FAudioEnabled and Assigned(FAudioPlayer) and (Length(APacket.Data) > 0) then
        FAudioPlayer.PlayData(@APacket.Data[0], Length(APacket.Data));
        
      if Assigned(FOnAudio) and (Length(APacket.Data) > 0) then
        FOnAudio(Self, @APacket.Data[0], Length(APacket.Data));
    end;
    
    ftCursor:
    begin
      // 多光标数据包解析
      if Length(APacket.Data) < 6 then
        Exit;
      
      XWord := NetworkToHost(PUInt16(@APacket.Data[0])^);
      YWord := NetworkToHost(PUInt16(@APacket.Data[2])^);
      Info.XNorm := XWord / 65535.0;
      Info.YNorm := YWord / 65535.0;
      
      Offset := 4;
      if Offset >= Length(APacket.Data) then
        Exit;
      
      DevLen := APacket.Data[Offset];
      Inc(Offset);
      if (DevLen < 0) or (Offset + DevLen > Length(APacket.Data)) then
        Exit;
      SetLength(DevBytes, DevLen);
      if DevLen > 0 then
      begin
        Move(APacket.Data[Offset], DevBytes[0], DevLen);
        Inc(Offset, DevLen);
      end;
      
      if Offset >= Length(APacket.Data) then
        Exit;
      NickLen := APacket.Data[Offset];
      Inc(Offset);
      if (NickLen < 0) or (Offset + NickLen > Length(APacket.Data)) then
        Exit;
      SetLength(NickBytes, NickLen);
      if NickLen > 0 then
        Move(APacket.Data[Offset], NickBytes[0], NickLen);
      
      Info.DeviceID := TEncoding.UTF8.GetString(DevBytes);
      Info.Nickname := TEncoding.UTF8.GetString(NickBytes);
      
      DoCursor(Info);
    end;
    
    ftControl:
    begin
      // 处理控制命令
      if Length(APacket.Data) >= 1 then
      begin
        case TControlCommand(APacket.Data[0]) of
          ccRequestKeyFrame:
            DoLog(T('ScreenShare.ReceivedKeyFrameRequest'));
          ccDisconnect:
          begin
            DoLog(T('ScreenShare.ReceivedDisconnectRequest'));
            Stop;
          end;
        end;
      end;
    end;
    
    ftHeartbeat:
    begin
      // 心跳，不处理
    end;
  end;
end;

procedure TSyncScreenShare.SendCursor(AXNorm, AYNorm: Single);
var
  Packet: TBytes;
  X, Y: Single;
begin
  if FMode <> ssmBroadcaster then
    Exit;
  if not FRunning then
    Exit;
  if not FBridge.Connected then
    Exit;
  if not FCursorEnabled then
    Exit;

  // 归一化范围裁剪
  X := AXNorm;
  Y := AYNorm;
  if X < 0 then X := 0 else if X > 1 then X := 1;
  if Y < 0 then Y := 0 else if Y > 1 then Y := 1;

  Packet := FPacketBuilder.BuildCursorPacket(FLocalDeviceID, FLocalDeviceName, X, Y);
  if FBridge.Send(Packet) then
    FBytesSent := FBytesSent + Length(Packet);
end;

procedure TSyncScreenShare.UpdateStats;
var
  Now: UInt64;
  Elapsed: UInt64;
  Bytes: Int64;
begin
  Now := GetScreenShareTickCount;
  Elapsed := Now - FLastStatsTime;
  
  if Elapsed >= 1000 then
  begin
    // 计算 FPS
    FCurrentFPS := FStatFrameCount * 1000 / Elapsed;
    
    // 计算比特率
    if FMode = ssmBroadcaster then
      Bytes := FBytesSent
    else
      Bytes := FBytesReceived;
      
    FCurrentBitrate := Round(Bytes * 8 / Elapsed); // kbps
    
    // 触发统计事件
    if Assigned(FOnStats) then
      FOnStats(Self, FCurrentFPS, FCurrentBitrate, 0);
    
    // 重置统计计数器（不重置 FFrameCount，关键帧间隔依赖它）
    FStatFrameCount := 0;
    FBytesSent := 0;
    FBytesReceived := 0;
    FLastStatsTime := Now;
  end;
end;

procedure TSyncScreenShare.SetCaptureSource(ASourceType: TCaptureSourceType; AIndex: NativeInt);
begin
  if not Assigned(FScreenCapture) then Exit;

  case ASourceType of
    cstFullScreen:
      FScreenCapture.SetCaptureFullScreen;
    cstMonitor:
      FScreenCapture.SetCaptureMonitor(Integer(AIndex));
    cstWindow:
      FScreenCapture.SetCaptureWindow(TCaptureWindowHandle(AIndex));
    cstRegion:
      ;
  end;
end;

function TSyncScreenShare.GetMonitors: TArray<TMonitorInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetMonitors
  else
    SetLength(Result, 0);
end;

function TSyncScreenShare.GetWindows: TArray<uScreenCapture.TWindowInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetWindows
  else
    SetLength(Result, 0);
end;

procedure TSyncScreenShare.RequestKeyFrame;
var
  Packet: TBytes;
begin
  if not FBridge.Connected then Exit;
  
  Packet := FPacketBuilder.BuildControlPacket(ccRequestKeyFrame);
  FBridge.Send(Packet);
end;

function TSyncScreenShare.GetAvailableDevices: TArray<TDeviceConnectionInfo>;
begin
  Result := FBridge.GetAvailableDevices;
end;

end.
