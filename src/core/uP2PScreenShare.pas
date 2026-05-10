unit uP2PScreenShare;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  FMX.Graphics,
  uP2PConnection, uScreenCapture, uAudioCapture;

type
  TP2PScreenShareMode = (psmBroadcaster, psmViewer);
  
  TOnP2PFrameReceived = procedure(Sender: TObject; ABitmap: TBitmap) of object;
  TOnP2PAudioReceived = procedure(Sender: TObject; Data: Pointer; Size: Integer) of object;
  TOnP2PScreenShareLog = procedure(Sender: TObject; const Msg: string) of object;
  TOnP2PScreenShareStateChanged = procedure(Sender: TObject; Connected: Boolean) of object;

  TP2PScreenShare = class
  private
    FMode: TP2PScreenShareMode;
    FP2P: TP2PConnection;
    FScreenCapture: TScreenCapture;
    FAudioCapture: TAudioCapture;
    FAudioPlayer: TAudioPlayer;
    
    FCaptureThread: TThread;
    FRunning: Boolean;
    FFrameRate: Integer;
    FJPEGQuality: Integer;
    FAudioEnabled: Boolean;
    
    FOnFrameReceived: TOnP2PFrameReceived;
    FOnAudioReceived: TOnP2PAudioReceived;
    FOnLog: TOnP2PScreenShareLog;
    FOnStateChanged: TOnP2PScreenShareStateChanged;
    
    procedure DoLog(const Msg: string);
    procedure HandleP2PStateChanged(Sender: TObject; State: TP2PConnectionState);
    procedure HandleP2PDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleP2PLog(Sender: TObject; const Msg: string);
    procedure HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
    procedure StartCapture;
    procedure StopCapture;
    procedure SendFrame(AStream: TMemoryStream);
    procedure SendAudio(Data: Pointer; Size: Integer);
    procedure ProcessReceivedData(const Data: TBytes);
  public
    constructor Create(const ALocalID: string; AMode: TP2PScreenShareMode);
    destructor Destroy; override;
    
    // 信令消息处理
    function CreateOffer: string;
    function CreateAnswer(const OfferSDP: string): string;
    procedure ProcessAnswer(const AnswerSDP: string);
    
    // 控制
    procedure Start;
    procedure Stop;
    
    // 捕获源设置 (仅广播模式)
    procedure SetCaptureFullScreen;
    procedure SetCaptureMonitor(MonitorIndex: Integer);
    procedure SetCaptureWindow(WndHandle: NativeUInt);
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<TWindowInfo>;
    
    property Mode: TP2PScreenShareMode read FMode;
    property FrameRate: Integer read FFrameRate write FFrameRate;
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property AudioEnabled: Boolean read FAudioEnabled write FAudioEnabled;
    property Connected: Boolean read FP2P.Connected;
    property P2PConnection: TP2PConnection read FP2P;
    
    property OnFrameReceived: TOnP2PFrameReceived read FOnFrameReceived write FOnFrameReceived;
    property OnAudioReceived: TOnP2PAudioReceived read FOnAudioReceived write FOnAudioReceived;
    property OnLog: TOnP2PScreenShareLog read FOnLog write FOnLog;
    property OnStateChanged: TOnP2PScreenShareStateChanged read FOnStateChanged write FOnStateChanged;
  end;

const
  DATA_TYPE_VIDEO = 1;
  DATA_TYPE_AUDIO = 2;

implementation

uses
  DeepBase.i18n;

{ TP2PScreenShare }

constructor TP2PScreenShare.Create(const ALocalID: string; AMode: TP2PScreenShareMode);
begin
  inherited Create;
  FMode := AMode;
  FRunning := False;
  FFrameRate := 15;
  FJPEGQuality := 60;
  FAudioEnabled := False;
  
  FP2P := TP2PConnection.Create(ALocalID);
  FP2P.OnStateChanged := HandleP2PStateChanged;
  FP2P.OnDataReceived := HandleP2PDataReceived;
  FP2P.OnLog := HandleP2PLog;
  
  if AMode = psmBroadcaster then
  begin
    FScreenCapture := TScreenCapture.Create;
    FAudioCapture := TAudioCapture.Create;
    FAudioCapture.OnAudioData := HandleAudioData;
  end
  else
  begin
    FAudioPlayer := TAudioPlayer.Create;
  end;
end;

destructor TP2PScreenShare.Destroy;
begin
  Stop;
  FreeAndNil(FAudioPlayer);
  FreeAndNil(FAudioCapture);
  FreeAndNil(FScreenCapture);
  FreeAndNil(FP2P);
  inherited;
end;

procedure TP2PScreenShare.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    TThread.Queue(nil, procedure
    begin
      FOnLog(Self, Msg);
    end);
end;

procedure TP2PScreenShare.HandleP2PStateChanged(Sender: TObject; State: TP2PConnectionState);
begin
  case State of
    p2pConnected:
    begin
      DoLog(T('P2P.ConnectionEstablished'));
      if FMode = psmBroadcaster then
        StartCapture
      else if Assigned(FAudioPlayer) then
      begin
        if TAudioPlayer.IsSupported then
          FAudioPlayer.Open
        else
          DoLog(T('ScreenShare.AudioPlaybackUnsupported'));
      end;
        
      if Assigned(FOnStateChanged) then
        TThread.Queue(nil, procedure
        begin
          FOnStateChanged(Self, True);
        end);
    end;
    
    p2pDisconnected, p2pFailed:
    begin
      DoLog(T('P2P.ConnectionDisconnected'));
      if FMode = psmBroadcaster then
        StopCapture
      else if Assigned(FAudioPlayer) then
        FAudioPlayer.Close;
        
      if Assigned(FOnStateChanged) then
        TThread.Queue(nil, procedure
        begin
          FOnStateChanged(Self, False);
        end);
    end;
  end;
end;

procedure TP2PScreenShare.HandleP2PDataReceived(Sender: TObject; Data: TBytes);
begin
  ProcessReceivedData(Data);
end;

procedure TP2PScreenShare.HandleP2PLog(Sender: TObject; const Msg: string);
begin
  DoLog('[P2P] ' + Msg);
end;

procedure TP2PScreenShare.HandleAudioData(Sender: TObject; Data: Pointer; Size: Integer);
begin
  if FRunning and FP2P.Connected and FAudioEnabled then
    SendAudio(Data, Size);
end;

function TP2PScreenShare.CreateOffer: string;
begin
  Result := FP2P.CreateOffer;
end;

function TP2PScreenShare.CreateAnswer(const OfferSDP: string): string;
begin
  Result := FP2P.CreateAnswer(OfferSDP);
end;

procedure TP2PScreenShare.ProcessAnswer(const AnswerSDP: string);
begin
  FP2P.ProcessAnswer(AnswerSDP);
end;

procedure TP2PScreenShare.Start;
begin
  if FRunning then Exit;
  FRunning := True;
  
  if (FMode = psmBroadcaster) and FP2P.Connected then
    StartCapture;
end;

procedure TP2PScreenShare.Stop;
begin
  if not FRunning then Exit;
  FRunning := False;
  
  StopCapture;
  FP2P.Disconnect;
end;

procedure TP2PScreenShare.StartCapture;
begin
  if FMode <> psmBroadcaster then Exit;
  if not Assigned(FScreenCapture) then Exit;
  if not TScreenCapture.IsSupported then
  begin
    DoLog(T('ScreenShare.ScreenCaptureUnsupported'));
    Exit;
  end;
  
  FScreenCapture.JPEGQuality := FJPEGQuality;
  
  // 启动音频采集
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
  
  // 启动视频捕获线程
  FCaptureThread := TThread.CreateAnonymousThread(
    procedure
    var
      Stream: TMemoryStream;
      FrameInterval: Integer;
    begin
      FrameInterval := 1000 div FFrameRate;
      
      while FRunning and FP2P.Connected do
      begin
        try
          Stream := FScreenCapture.CaptureToJPEG;
          if Stream <> nil then
          begin
            try
              SendFrame(Stream);
            finally
              Stream.Free;
            end;
          end;
        except
          on E: Exception do
            DoLog(TFmt('P2P.CaptureErrorFmt', [E.Message]));
        end;
        
        TThread.Sleep(FrameInterval);
      end;
    end);
  FCaptureThread.FreeOnTerminate := False;
  FCaptureThread.Start;
  
  DoLog(T('P2P.ScreenCaptureStarted'));
end;

procedure TP2PScreenShare.StopCapture;
begin
  if Assigned(FCaptureThread) then
  begin
    FCaptureThread.Terminate;
    FCaptureThread.WaitFor;
    FreeAndNil(FCaptureThread);
  end;
  
  if Assigned(FAudioCapture) and FAudioCapture.Running then
    FAudioCapture.Stop;
    
  DoLog(T('P2P.ScreenCaptureStopped'));
end;

procedure TP2PScreenShare.SendFrame(AStream: TMemoryStream);
var
  Data: TBytes;
begin
  if not FP2P.Connected then Exit;
  
  // 格式: [1字节类型][4字节长度][数据]
  SetLength(Data, 5 + AStream.Size);
  Data[0] := DATA_TYPE_VIDEO;
  Data[1] := (AStream.Size shr 24) and $FF;
  Data[2] := (AStream.Size shr 16) and $FF;
  Data[3] := (AStream.Size shr 8) and $FF;
  Data[4] := AStream.Size and $FF;
  
  AStream.Position := 0;
  AStream.ReadBuffer(Data[5], AStream.Size);
  
  FP2P.Send(Data);
end;

procedure TP2PScreenShare.SendAudio(Data: Pointer; Size: Integer);
var
  Packet: TBytes;
begin
  if not FP2P.Connected then Exit;
  
  SetLength(Packet, 5 + Size);
  Packet[0] := DATA_TYPE_AUDIO;
  Packet[1] := (Size shr 24) and $FF;
  Packet[2] := (Size shr 16) and $FF;
  Packet[3] := (Size shr 8) and $FF;
  Packet[4] := Size and $FF;
  
  Move(Data^, Packet[5], Size);
  
  FP2P.Send(Packet);
end;

procedure TP2PScreenShare.ProcessReceivedData(const Data: TBytes);
var
  DataType: Byte;
  DataLen: Cardinal;
  Stream: TMemoryStream;
  Bitmap: TBitmap;
begin
  if Length(Data) < 5 then Exit;
  
  DataType := Data[0];
  DataLen := (Cardinal(Data[1]) shl 24) or (Cardinal(Data[2]) shl 16) or
             (Cardinal(Data[3]) shl 8) or Cardinal(Data[4]);
  
  if Length(Data) < 5 + Integer(DataLen) then Exit;
  
  case DataType of
    DATA_TYPE_VIDEO:
    begin
      Stream := TMemoryStream.Create;
      try
        Stream.WriteBuffer(Data[5], DataLen);
        Stream.Position := 0;
        
        Bitmap := TBitmap.Create;
        try
          Bitmap.LoadFromStream(Stream);
          
          if Assigned(FOnFrameReceived) then
          begin
            // Queue to UI thread; transfer ownership of Bitmap to queued callback
            var LBitmap := Bitmap;
            Bitmap := nil;
            TThread.Queue(nil,
              procedure
              begin
                try
                  if Assigned(FOnFrameReceived) then
                    FOnFrameReceived(Self, LBitmap);
                finally
                  LBitmap.Free;
                end;
              end);
          end;
        finally
          Bitmap.Free;
        end;
      finally
        Stream.Free;
      end;
    end;
    
    DATA_TYPE_AUDIO:
    begin
      if Assigned(FAudioPlayer) and FAudioPlayer.Playing then
        FAudioPlayer.PlayData(@Data[5], DataLen);
        
      if Assigned(FOnAudioReceived) then
        FOnAudioReceived(Self, @Data[5], DataLen);
    end;
  end;
end;

procedure TP2PScreenShare.SetCaptureFullScreen;
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureFullScreen;
end;

procedure TP2PScreenShare.SetCaptureMonitor(MonitorIndex: Integer);
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureMonitor(MonitorIndex);
end;

procedure TP2PScreenShare.SetCaptureWindow(WndHandle: NativeUInt);
begin
  if Assigned(FScreenCapture) then
    FScreenCapture.SetCaptureWindow(WndHandle);
end;

function TP2PScreenShare.GetMonitors: TArray<TMonitorInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetMonitors
  else
    SetLength(Result, 0);
end;

function TP2PScreenShare.GetWindows: TArray<TWindowInfo>;
begin
  if Assigned(FScreenCapture) then
    Result := FScreenCapture.GetWindows
  else
    SetLength(Result, 0);
end;

end.
