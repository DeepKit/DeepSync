unit uScreenShareClient;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs,
  IdTCPClient, IdGlobal,
  FMX.Graphics;

type
  TOnFrameReceived = procedure(Sender: TObject; ABitmap: TBitmap) of object;
  TOnClientLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnConnectionStateChanged = procedure(Sender: TObject; Connected: Boolean) of object;

  TScreenShareClientViewer = class
  private
    FTCPClient: TIdTCPClient;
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
    procedure DoFrameReceived(ABitmap: TBitmap);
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
  System.DateUtils, FMX.Types, UniBase.i18n;

constructor TScreenShareClientViewer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FTCPClient := TIdTCPClient.Create(nil);
  FTCPClient.ConnectTimeout := 5000;
  FTCPClient.ReadTimeout := 30000;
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

procedure TScreenShareClientViewer.DoFrameReceived(ABitmap: TBitmap);
begin
  if not Assigned(FOnFrameReceived) then
    Exit;

  // Snapshot latest frame into shared buffer
  FLock.Enter;
  try
    FLastFrameBitmap.Assign(ABitmap);
  finally
    FLock.Leave;
  end;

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
  Cmd: Byte;
  FrameSize: Cardinal;
  Stream: TMemoryStream;
  Bitmap: TBitmap;
  SecondsPassed: Double;
  LEBuf: TIdBytes;
  DeltaRectCount: Word;
  DeltaDataLen: Cardinal;
  DeltaI: Integer;
begin
  Stream := TMemoryStream.Create;
  Bitmap := TBitmap.Create;
  try
    while FRunning and FTCPClient.Connected do
    begin
      try
        Cmd := FTCPClient.IOHandler.ReadByte;
        
        case Cmd of
          CMD_FRAME:
          begin
            FrameSize := FTCPClient.IOHandler.ReadUInt32;
            
            Stream.Clear;
            FTCPClient.IOHandler.ReadStream(Stream, FrameSize, False);
            Stream.Position := 0;
            
            // 解码 JPEG
            Bitmap.LoadFromStream(Stream);
            
            Inc(FFrameCount);
            
            // 计算 FPS
            SecondsPassed := SecondSpan(Now, FLastFPSTime);
            if SecondsPassed >= 1.0 then
            begin
              FCurrentFPS := Round(FFrameCount / SecondsPassed);
              FFrameCount := 0;
              FLastFPSTime := Now;
            end;
            
            DoFrameReceived(Bitmap);
          end;
          
          CMD_DELTA_FRAME:
          begin
            // 增量帧：服务器以原生字节序(LE)写入 TMemoryStream
            // 读取并丢弃数据以保持协议同步
            // 跳过: Timestamp(8) + FullWidth(4) + FullHeight(4) = 16 bytes
            FTCPClient.IOHandler.Discard(16);
            
            // RectCount: 2 bytes LE
            FTCPClient.IOHandler.ReadBytes(LEBuf, 2, False);
            DeltaRectCount := Word(LEBuf[0]) or (Word(LEBuf[1]) shl 8);
            
            for DeltaI := 0 to DeltaRectCount - 1 do
            begin
              // TRect = 4 x Integer = 16 bytes (跳过)
              FTCPClient.IOHandler.Discard(16);
              // DataLen: 4 bytes LE
              FTCPClient.IOHandler.ReadBytes(LEBuf, 4, False);
              DeltaDataLen := Cardinal(LEBuf[0]) or (Cardinal(LEBuf[1]) shl 8) or
                              (Cardinal(LEBuf[2]) shl 16) or (Cardinal(LEBuf[3]) shl 24);
              if DeltaDataLen > 0 then
                FTCPClient.IOHandler.Discard(DeltaDataLen);
            end;
          end;
          
          CMD_AUDIO:
          begin
            // 音频数据：服务器以大端序写入，可直接用 ReadUInt32
            FrameSize := FTCPClient.IOHandler.ReadUInt32;
            if FrameSize > 0 then
              FTCPClient.IOHandler.Discard(FrameSize);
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
    Bitmap.Free;
    Stream.Free;
  end;
  
  if FConnected then
  begin
    FConnected := False;
    DoConnectionStateChanged(False);
  end;
end;

end.
