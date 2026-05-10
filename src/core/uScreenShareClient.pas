unit uScreenShareClient;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Types,
  IdTCPClient, IdGlobal,
  FMX.Graphics, uScreenShareProtocol;

type
  TOnFrameReceived = procedure(Sender: TObject; ABitmap: TBitmap) of object;
  TOnClientLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnConnectionStateChanged = procedure(Sender: TObject; Connected: Boolean) of object;

  TScreenShareClientViewer = class
  private
    FTCPClient: TIdTCPClient;
    FPacketParser: TPacketParser;
    FReceiveThread: TThread;
    FRunning: Boolean;
    FConnected: Boolean;
    FLock: TCriticalSection;
    FLocalDeviceID: string;
    FLocalDeviceName: string;
    FServerHost: string;
    FServerPort: Word;
    FLastFrameBitmap: TBitmap;
    FFrameCount: Int64;
    FLastFPSTime: TDateTime;
    FCurrentFPS: Integer;
    FFrameQueued: Integer;
    
    FOnFrameReceived: TOnFrameReceived;
    FOnLog: TOnClientLog;
    FOnConnectionStateChanged: TOnConnectionStateChanged;
    
    procedure DoLog(const Msg: string);
    procedure NotifyUIUpdate;
    procedure DoConnectionStateChanged(AConnected: Boolean);
    procedure ReceiveLoop;
    function SendAuth: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Connect(const AHost: string; APort: Word): Boolean;
    procedure Disconnect;
    
    property LocalDeviceID: string read FLocalDeviceID write FLocalDeviceID;
    property LocalDeviceName: string read FLocalDeviceName write FLocalDeviceName;
    property ServerHost: string read FServerHost;
    property ServerPort: Word read FServerPort;
    property Connected: Boolean read FConnected;
    property CurrentFPS: Integer read FCurrentFPS;
    property FrameCount: Int64 read FFrameCount;
    
    property OnFrameReceived: TOnFrameReceived read FOnFrameReceived write FOnFrameReceived;
    property OnLog: TOnClientLog read FOnLog write FOnLog;
    property OnConnectionStateChanged: TOnConnectionStateChanged read FOnConnectionStateChanged write FOnConnectionStateChanged;
  end;

const
  SCREEN_SHARE_PORT = 9527;
  PROTOCOL_MAGIC = $53534852;
  CMD_AUTH = 1;
  CMD_FRAME = 2;
  CMD_AUDIO = 3;
  CMD_DELTA_FRAME = 4;
  CMD_AUTH_OK = 10;
  CMD_AUTH_FAIL = 11;

implementation

uses
  System.DateUtils, FMX.Types, DeepBase.i18n;

constructor TScreenShareClientViewer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FTCPClient := TIdTCPClient.Create(nil);
  FTCPClient.ConnectTimeout := 5000;
  FTCPClient.ReadTimeout := 30000;
  FPacketParser := TPacketParser.Create;
  FLastFrameBitmap := TBitmap.Create;
  FRunning := False;
  FConnected := False;
  FFrameCount := 0;
  FCurrentFPS := 0;
  FFrameQueued := 0;
  FLastFPSTime := Now;
end;

destructor TScreenShareClientViewer.Destroy;
begin
  Disconnect;
  FreeAndNil(FPacketParser);
  FreeAndNil(FLastFrameBitmap);
  FreeAndNil(FTCPClient);
  FreeAndNil(FLock);
  inherited;
end;

procedure TScreenShareClientViewer.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    TThread.Queue(nil, procedure
    begin
      FOnLog(Self, Msg);
    end);
end;

procedure TScreenShareClientViewer.NotifyUIUpdate;
begin
  if not Assigned(FOnFrameReceived) then
    Exit;

  // Throttle: only one queued UI update at a time (drops intermediate frames)
  if TInterlocked.CompareExchange(FFrameQueued, 1, 0) = 0 then
    TThread.Queue(nil,
      procedure
      var
        LCopy: TBitmap;
      begin
        try
          if Assigned(FOnFrameReceived) then
          begin
            LCopy := TBitmap.Create;
            try
              FLock.Enter;
              try
                LCopy.Assign(FLastFrameBitmap);
              finally
                FLock.Leave;
              end;

              FOnFrameReceived(Self, LCopy);
            finally
              LCopy.Free;
            end;
          end;
        finally
          TInterlocked.Exchange(FFrameQueued, 0);
        end;
      end);
end;

procedure TScreenShareClientViewer.DoConnectionStateChanged(AConnected: Boolean);
begin
  if Assigned(FOnConnectionStateChanged) then
    TThread.Queue(nil, procedure
    begin
      FOnConnectionStateChanged(Self, AConnected);
    end);
end;

function TScreenShareClientViewer.SendAuth: Boolean;
var
  IDBytes, NameBytes: TBytes;
begin
  Result := False;
  
  try
    IDBytes := TEncoding.UTF8.GetBytes(FLocalDeviceID);
    NameBytes := TEncoding.UTF8.GetBytes(FLocalDeviceName);
    
    FTCPClient.IOHandler.Write(Cardinal(PROTOCOL_MAGIC));
    FTCPClient.IOHandler.Write(Byte(CMD_AUTH));
    FTCPClient.IOHandler.Write(Word(Length(IDBytes)));
    FTCPClient.IOHandler.Write(TIdBytes(IDBytes));
    FTCPClient.IOHandler.Write(Word(Length(NameBytes)));
    FTCPClient.IOHandler.Write(TIdBytes(NameBytes));
    
    // 等待认证响应
    var Response := FTCPClient.IOHandler.ReadByte;
    Result := (Response = CMD_AUTH_OK);
    
    if not Result then
      DoLog(T('ScreenShare.AuthFailedUnauthorizedViewer'));
  except
    on E: Exception do
      DoLog(TFmt('ScreenShare.AuthErrorFmt', [E.Message]));
  end;
end;

function TScreenShareClientViewer.Connect(const AHost: string; APort: Word): Boolean;
begin
  Result := False;
  
  if FConnected then
    Disconnect;
  
  FServerHost := AHost;
  FServerPort := APort;
  
  try
    FTCPClient.Host := AHost;
    FTCPClient.Port := APort;
    FTCPClient.Connect;
    
    if not SendAuth then
    begin
      FTCPClient.Disconnect;
      Exit;
    end;
    
    FConnected := True;
    FRunning := True;
    FFrameCount := 0;
    FLastFPSTime := Now;
    
    // 启动接收线程
    FReceiveThread := TThread.CreateAnonymousThread(ReceiveLoop);
    FReceiveThread.FreeOnTerminate := False;
    FReceiveThread.Start;
    
    DoLog(TFmt('ScreenShare.ClientConnectedFmt', [AHost, APort]));
    DoConnectionStateChanged(True);
    Result := True;
  except
    on E: Exception do
    begin
      DoLog(TFmt('ScreenShare.ConnectFailedFmt', [E.Message]));
      FConnected := False;
    end;
  end;
end;

procedure TScreenShareClientViewer.Disconnect;
begin
  FRunning := False;
  
  if Assigned(FReceiveThread) then
  begin
    FReceiveThread.Terminate;
    FReceiveThread.WaitFor;
    FreeAndNil(FReceiveThread);
  end;
  
  if FTCPClient.Connected then
  begin
    try
      FTCPClient.Disconnect;
    except
    end;
  end;
  
  if FConnected then
  begin
    FConnected := False;
    DoLog(T('ScreenShare.ConnectionDisconnected'));
    DoConnectionStateChanged(False);
  end;
end;

procedure TScreenShareClientViewer.ReceiveLoop;
var
  Packet: TScreenSharePacket;
  Stream: TMemoryStream;
  TempBmp: TBitmap;
  ReadBuf: TIdBytes;
  InputLen: Integer;
  SecondsPassed: Double;
begin
  Stream := TMemoryStream.Create;
  TempBmp := TBitmap.Create;
  try
    while FRunning and FTCPClient.Connected do
    begin
      try
        FTCPClient.IOHandler.CheckForDataOnSource(10);
        if FTCPClient.IOHandler.InputBufferIsEmpty then Continue;
        
        InputLen := FTCPClient.IOHandler.InputBuffer.Size;
        if InputLen > 0 then
        begin
          FTCPClient.IOHandler.ReadBytes(ReadBuf, InputLen, False);
          FPacketParser.AddData(TBytes(ReadBuf));
          
          while FPacketParser.TryParsePacket(Packet) do
          begin
            case Packet.FrameType of
              ftKeyFrame:
              begin
                if Length(Packet.Data) > 0 then
                begin
                  Stream.Clear;
                  Stream.WriteBuffer(Packet.Data[0], Length(Packet.Data));
                  Stream.Position := 0;
                  TempBmp.LoadFromStream(Stream);
                  
                  FLock.Enter;
                  try
                    FLastFrameBitmap.Assign(TempBmp);
                  finally
                    FLock.Leave;
                  end;
                  NotifyUIUpdate;
                  
                  // Stats
                  Inc(FFrameCount);
                  SecondsPassed := SecondSpan(Now, FLastFPSTime);
                  if SecondsPassed >= 1.0 then
                  begin
                    FCurrentFPS := Round(FFrameCount / SecondsPassed);
                    FFrameCount := 0;
                    FLastFPSTime := Now;
                  end;
                end;
              end;
              
              ftDeltaFrame:
              begin
                if (Length(Packet.Data) > 0) and (Packet.RegionW > 0) and (Packet.RegionH > 0) then
                begin
                  Stream.Clear;
                  Stream.WriteBuffer(Packet.Data[0], Length(Packet.Data));
                  Stream.Position := 0;
                  TempBmp.LoadFromStream(Stream);
                  
                  FLock.Enter;
                  try
                    // Draw delta frame on top of last frame
                    if FLastFrameBitmap.Canvas.BeginScene then
                    try
                      FLastFrameBitmap.Canvas.DrawBitmap(TempBmp,
                        RectF(0, 0, TempBmp.Width, TempBmp.Height),
                        RectF(Packet.RegionX, Packet.RegionY,
                              Packet.RegionX + Packet.RegionW,
                              Packet.RegionY + Packet.RegionH),
                        1.0);
                    finally
                      FLastFrameBitmap.Canvas.EndScene;
                    end;
                  finally
                    FLock.Leave;
                  end;
                  NotifyUIUpdate;
                  // Note: We don't increment FFrameCount for Delta to match previous behavior?
                  // Or we should? uSyncScreenShare increments it.
                  // For TCP mode, we might receive many small packets.
                  // Let's increment it to be consistent with uSyncScreenShare.
                  Inc(FFrameCount);
                end;
              end;
              
              ftAudio:
              begin
                // Audio not implemented in Viewer yet
              end;
            end;
          end;
        end;
      except
        on E: Exception do
        begin
          if FRunning then
          begin
            DoLog(TFmt('ScreenShare.ReceiveErrorFmt', [E.Message]));
            Break;
          end;
        end;
      end;
    end;
  finally
    TempBmp.Free;
    Stream.Free;
  end;
  
  if FConnected then
  begin
    FConnected := False;
    DoConnectionStateChanged(False);
  end;
end;

end.
