unit uRemoteProxyTunnel;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.DateUtils,
  IdContext, IdCustomTCPServer, IdTCPServer, IdTCPClient, IdGlobal, IdIOHandler,
  uSyncthingAPI, uSyncthingRelay;

type
  TRemoteProxyFrameType = (
    rpftOpenChannel = 1,
    rpftOpenResult = 2,
    rpftData = 3,
    rpftCloseChannel = 4
  );

  TRemoteProxyFrame = record
    FrameType: TRemoteProxyFrameType;
    ChannelID: UInt32;
    Payload: TBytes;
    function Serialize: TBytes;
    class function Deserialize(const AData: TBytes;
      out AFrame: TRemoteProxyFrame): Boolean; static;
  end;

  TRemoteProxyFrameParser = class
  private
    FBuffer: TBytes;
    FBufferPos: Integer;
  public
    constructor Create;
    procedure AddData(const AData: TBytes);
    function TryParseFrame(out AFrame: TRemoteProxyFrame): Boolean;
    procedure Clear;
  end;

  TRemoteTunnelTransport = class
  private
    FOnDataReceived: TOnDataReceived;
    FOnStateChanged: TOnConnectionStateChanged;
    FOnLog: TOnConnectionLog;
  protected
    procedure DoDataReceived(const AData: TBytes);
    procedure DoStateChanged(AConnected: Boolean);
    procedure DoLog(const AMsg: string);
  public
    function StartServer(APort: Word): Boolean; virtual; abstract;
    function ConnectToDevice(const ADeviceID: string; APort: Word): Boolean; virtual; abstract;
    procedure Stop; virtual; abstract;
    function Send(const AData: TBytes): Boolean; virtual; abstract;
    function GetConnected: Boolean; virtual; abstract;
    function GetLastConnectError: string; virtual; abstract;
    procedure SetLocalDeviceID(const AValue: string); virtual;

    property Connected: Boolean read GetConnected;
    property LastConnectError: string read GetLastConnectError;
    property OnDataReceived: TOnDataReceived read FOnDataReceived write FOnDataReceived;
    property OnStateChanged: TOnConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

  TSyncthingRemoteTunnelTransport = class(TRemoteTunnelTransport)
  private
    FBridge: TSyncthingScreenShareBridge;
    procedure HandleDataReceived(Sender: TObject; Data: TBytes);
    procedure HandleStateChanged(Sender: TObject; Connected: Boolean);
    procedure HandleLog(Sender: TObject; const Msg: string);
  public
    constructor Create(AAPI: TSyncthingAPI);
    destructor Destroy; override;
    function StartServer(APort: Word): Boolean; override;
    function ConnectToDevice(const ADeviceID: string; APort: Word): Boolean; override;
    procedure Stop; override;
    function Send(const AData: TBytes): Boolean; override;
    function GetConnected: Boolean; override;
    function GetLastConnectError: string; override;
    procedure SetLocalDeviceID(const AValue: string); override;
  end;

  TLoopbackRemoteTunnelTransport = class(TRemoteTunnelTransport)
  private
    FPeer: TLoopbackRemoteTunnelTransport;
    FListening: Boolean;
    FConnected: Boolean;
    FLastConnectError: string;
  public
    procedure AttachPeer(APeer: TLoopbackRemoteTunnelTransport);
    function StartServer(APort: Word): Boolean; override;
    function ConnectToDevice(const ADeviceID: string; APort: Word): Boolean; override;
    procedure Stop; override;
    function Send(const AData: TBytes): Boolean; override;
    function GetConnected: Boolean; override;
    function GetLastConnectError: string; override;
  end;

  TRemoteProxySettings = record
    ShareEnabled: Boolean;
    ShareTargetHost: string;
    ShareTargetPort: Word;
    ClientEnabled: Boolean;
    ClientDeviceID: string;
    ClientListenHost: string;
    ClientListenPort: Word;
    TunnelPort: Word;
    class function LoadFromConfig: TRemoteProxySettings; static;
    class function DefaultTunnelPort: Word; static;
    class function DefaultShareTargetPort: Word; static;
    class function DefaultClientListenPort: Word; static;
    function Signature: string;
  end;

  TRemoteProxyHostService = class
  private
    type
      TOutboundChannel = class
      public
        ChannelID: UInt32;
        Upstream: TIdTCPClient;
        ReadThread: TThread;
        constructor Create;
        destructor Destroy; override;
      end;
  private
    FAPI: TSyncthingAPI;
    FTransport: TRemoteTunnelTransport;
    FOwnsTransport: Boolean;
    FParser: TRemoteProxyFrameParser;
    FSendLock: TCriticalSection;
    FLock: TCriticalSection;
    FChannels: TObjectDictionary<UInt32, TOutboundChannel>;
    FShareHost: string;
    FSharePort: Word;
    FTunnelPort: Word;
    FRunning: Boolean;
    FOnLog: TOnConnectionLog;
    procedure DoLog(const AMsg: string);
    procedure HandleTransportData(Sender: TObject; Data: TBytes);
    procedure HandleTransportState(Sender: TObject; Connected: Boolean);
    procedure HandleTransportLog(Sender: TObject; const Msg: string);
    procedure HandleFrame(const AFrame: TRemoteProxyFrame);
    procedure OpenChannel(AChannelID: UInt32);
    procedure CloseChannel(AChannelID: UInt32; const AReason: string = '');
    procedure CloseAllChannels;
    procedure StartReadLoop(AChannel: TOutboundChannel);
    function SendFrame(AFrameType: TRemoteProxyFrameType; AChannelID: UInt32;
      const APayload: TBytes): Boolean;
  public
    constructor Create(AAPI: TSyncthingAPI; ATransport: TRemoteTunnelTransport = nil);
    destructor Destroy; override;
    function Start(const AShareHost: string; ASharePort, ATunnelPort: Word): Boolean;
    procedure Stop;
    property Running: Boolean read FRunning;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

  TRemoteProxyClientService = class
  private
    const
      OPEN_TIMEOUT_MS = 10000;
    type
      TClientChannel = class
      public
        ChannelID: UInt32;
        LocalContext: TIdServerContext;
        OpenEvent: TEvent;
        OpenCompleted: Boolean;
        OpenSucceeded: Boolean;
        OpenRequestedAt: UInt64;
        ErrorMessage: string;
        constructor Create;
        destructor Destroy; override;
      end;
  private
    FAPI: TSyncthingAPI;
    FTransport: TRemoteTunnelTransport;
    FOwnsTransport: Boolean;
    FParser: TRemoteProxyFrameParser;
    FListener: TIdTCPServer;
    FLock: TCriticalSection;
    FSendLock: TCriticalSection;
    FChannelsByID: TObjectDictionary<UInt32, TClientChannel>;
    FChannelsByContext: TDictionary<TIdServerContext, TClientChannel>;
    FRemoteDeviceID: string;
    FListenHost: string;
    FListenPort: Word;
    FTunnelPort: Word;
    FStarted: Boolean;
    FNextChannelID: UInt32;
    FOnLog: TOnConnectionLog;
    procedure DoLog(const AMsg: string);
    procedure HandleTransportData(Sender: TObject; Data: TBytes);
    procedure HandleTransportState(Sender: TObject; Connected: Boolean);
    procedure HandleTransportLog(Sender: TObject; const Msg: string);
    function EnsureTransportConnected: Boolean;
    function NextChannelID: UInt32;
    function FindChannelByContext(AContext: TIdServerContext): TClientChannel;
    procedure ListenerConnect(AContext: TIdContext);
    procedure ListenerDisconnect(AContext: TIdContext);
    procedure ListenerExecute(AContext: TIdContext);
    function SendFrame(AFrameType: TRemoteProxyFrameType; AChannelID: UInt32;
      const APayload: TBytes): Boolean;
    procedure SendCloseFrame(AChannelID: UInt32; const AReason: string = '');
    procedure DisconnectAllLocalClients;
    function GetEffectiveListenPort: Word;
    procedure HandleFrame(const AFrame: TRemoteProxyFrame);
  public
    constructor Create(AAPI: TSyncthingAPI; ATransport: TRemoteTunnelTransport = nil);
    destructor Destroy; override;
    function Start(const ARemoteDeviceID, AListenHost: string;
      AListenPort, ATunnelPort: Word): Boolean;
    procedure Stop;
    property Started: Boolean read FStarted;
    property EffectiveListenPort: Word read GetEffectiveListenPort;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

  TRemoteProxyRuntimeManager = class
  private
    FAPI: TSyncthingAPI;
    FServer: TRemoteProxyHostService;
    FClient: TRemoteProxyClientService;
    FAppliedSignature: string;
    FOnLog: TOnConnectionLog;
    FAPIWasReady: Boolean;
    FLastApiNotReadyLogTick: UInt64;
    procedure DoLog(const AMsg: string);
    procedure HandleServiceLog(Sender: TObject; const Msg: string);
    procedure StopServices;
  public
    destructor Destroy; override;
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    procedure RefreshFromConfig;
    procedure ForceReload;
    function HasHostService: Boolean;
    function HasClientService: Boolean;
    function GetClientEffectiveListenPort: Word;
    property OnLog: TOnConnectionLog read FOnLog write FOnLog;
  end;

implementation

uses
  System.StrUtils, System.Math,
  DeepBase.Config, DeepBase.i18n,
  uScreenShareProtocol;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

const
  REMOTE_PROXY_MAGIC = $4F50;
  REMOTE_PROXY_VERSION = 1;
  REMOTE_PROXY_MAX_FRAME_SIZE = 64 * 1024;
  REMOTE_PROXY_HEADER_SIZE = 12;
  REMOTE_PROXY_STREAM_CHUNK = 16 * 1024;
  REMOTE_PROXY_API_NOT_READY_LOG_COOLDOWN_MS = 60000;

function GetRemoteProxyTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function StringToBytes(const AValue: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(AValue);
end;

function BytesToString(const AValue: TBytes): string;
begin
  if Length(AValue) = 0 then
    Result := ''
  else
    Result := TEncoding.UTF8.GetString(AValue);
end;

function BytesToIdBytes(const AValue: TBytes): TIdBytes;
begin
  SetLength(Result, Length(AValue));
  if Length(AValue) > 0 then
    Move(AValue[0], Result[0], Length(AValue));
end;

function IdBytesToBytes(const AValue: TIdBytes): TBytes;
begin
  SetLength(Result, Length(AValue));
  if Length(AValue) > 0 then
    Move(AValue[0], Result[0], Length(AValue));
end;

{ TRemoteProxyFrame }

function TRemoteProxyFrame.Serialize: TBytes;
var
  PayloadSize: UInt32;
begin
  PayloadSize := Length(Payload);
  SetLength(Result, REMOTE_PROXY_HEADER_SIZE + PayloadSize);
  Result[0] := (REMOTE_PROXY_MAGIC shr 8) and $FF;
  Result[1] := REMOTE_PROXY_MAGIC and $FF;
  Result[2] := REMOTE_PROXY_VERSION;
  Result[3] := Ord(FrameType);
  PUInt32(@Result[4])^ := HostToNetwork(ChannelID);
  PUInt32(@Result[8])^ := HostToNetwork(PayloadSize);
  if PayloadSize > 0 then
    Move(Payload[0], Result[REMOTE_PROXY_HEADER_SIZE], PayloadSize);
end;

class function TRemoteProxyFrame.Deserialize(const AData: TBytes;
  out AFrame: TRemoteProxyFrame): Boolean;
var
  PayloadSize: UInt32;
begin
  Result := False;
  if Length(AData) < REMOTE_PROXY_HEADER_SIZE then
    Exit;
  if (AData[0] <> ((REMOTE_PROXY_MAGIC shr 8) and $FF)) or
     (AData[1] <> (REMOTE_PROXY_MAGIC and $FF)) then
    Exit;
  if AData[2] <> REMOTE_PROXY_VERSION then
    Exit;

  AFrame.FrameType := TRemoteProxyFrameType(AData[3]);
  AFrame.ChannelID := NetworkToHost(PUInt32(@AData[4])^);
  PayloadSize := NetworkToHost(PUInt32(@AData[8])^);
  if PayloadSize > REMOTE_PROXY_MAX_FRAME_SIZE then
    Exit;
  if Length(AData) < REMOTE_PROXY_HEADER_SIZE + Integer(PayloadSize) then
    Exit;

  SetLength(AFrame.Payload, PayloadSize);
  if PayloadSize > 0 then
    Move(AData[REMOTE_PROXY_HEADER_SIZE], AFrame.Payload[0], PayloadSize);
  Result := True;
end;

{ TRemoteProxyFrameParser }

constructor TRemoteProxyFrameParser.Create;
begin
  inherited Create;
  SetLength(FBuffer, 0);
  FBufferPos := 0;
end;

procedure TRemoteProxyFrameParser.AddData(const AData: TBytes);
var
  OldLen: Integer;
begin
  if Length(AData) = 0 then
    Exit;
  OldLen := Length(FBuffer);
  SetLength(FBuffer, OldLen + Length(AData));
  Move(AData[0], FBuffer[OldLen], Length(AData));
end;

function TRemoteProxyFrameParser.TryParseFrame(out AFrame: TRemoteProxyFrame): Boolean;
var
  PayloadSize: UInt32;
  PacketSize: Integer;
  PacketData: TBytes;
begin
  Result := False;
  while FBufferPos < Length(FBuffer) - 1 do
  begin
    if (FBuffer[FBufferPos] = ((REMOTE_PROXY_MAGIC shr 8) and $FF)) and
       (FBuffer[FBufferPos + 1] = (REMOTE_PROXY_MAGIC and $FF)) then
      Break;
    Inc(FBufferPos);
  end;

  if Length(FBuffer) - FBufferPos < REMOTE_PROXY_HEADER_SIZE then
    Exit;

  PayloadSize := NetworkToHost(PUInt32(@FBuffer[FBufferPos + 8])^);
  if PayloadSize > REMOTE_PROXY_MAX_FRAME_SIZE then
  begin
    Inc(FBufferPos, 2);
    Exit;
  end;

  PacketSize := REMOTE_PROXY_HEADER_SIZE + Integer(PayloadSize);
  if Length(FBuffer) - FBufferPos < PacketSize then
    Exit;

  SetLength(PacketData, PacketSize);
  Move(FBuffer[FBufferPos], PacketData[0], PacketSize);
  Result := TRemoteProxyFrame.Deserialize(PacketData, AFrame);
  if Result then
  begin
    Inc(FBufferPos, PacketSize);
    if FBufferPos >= Length(FBuffer) then
      Clear
    else if FBufferPos > REMOTE_PROXY_MAX_FRAME_SIZE then
    begin
      Delete(FBuffer, 0, FBufferPos);
      FBufferPos := 0;
    end;
  end
  else
    Inc(FBufferPos, 2);
end;

procedure TRemoteProxyFrameParser.Clear;
begin
  SetLength(FBuffer, 0);
  FBufferPos := 0;
end;

{ TRemoteTunnelTransport }

procedure TRemoteTunnelTransport.DoDataReceived(const AData: TBytes);
begin
  if Assigned(FOnDataReceived) then
    FOnDataReceived(Self, AData);
end;

procedure TRemoteTunnelTransport.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

procedure TRemoteTunnelTransport.DoStateChanged(AConnected: Boolean);
begin
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, AConnected);
end;

procedure TRemoteTunnelTransport.SetLocalDeviceID(const AValue: string);
begin
end;

{ TSyncthingRemoteTunnelTransport }

constructor TSyncthingRemoteTunnelTransport.Create(AAPI: TSyncthingAPI);
begin
  inherited Create;
  FBridge := TSyncthingScreenShareBridge.Create(AAPI);
  FBridge.SignalingServerURL := '';
  FBridge.OnDataReceived := HandleDataReceived;
  FBridge.OnStateChanged := HandleStateChanged;
  FBridge.OnLog := HandleLog;
end;

destructor TSyncthingRemoteTunnelTransport.Destroy;
begin
  FreeAndNil(FBridge);
  inherited;
end;

function TSyncthingRemoteTunnelTransport.StartServer(APort: Word): Boolean;
begin
  Result := FBridge.StartServer(APort);
end;

function TSyncthingRemoteTunnelTransport.ConnectToDevice(const ADeviceID: string;
  APort: Word): Boolean;
begin
  Result := FBridge.ConnectToDevice(ADeviceID, APort);
end;

procedure TSyncthingRemoteTunnelTransport.Stop;
begin
  if Assigned(FBridge) then
    FBridge.Stop;
end;

function TSyncthingRemoteTunnelTransport.Send(const AData: TBytes): Boolean;
begin
  Result := Assigned(FBridge) and FBridge.Send(AData);
end;

function TSyncthingRemoteTunnelTransport.GetConnected: Boolean;
begin
  Result := Assigned(FBridge) and FBridge.Connected;
end;

function TSyncthingRemoteTunnelTransport.GetLastConnectError: string;
begin
  if Assigned(FBridge) then
    Result := FBridge.LastConnectError
  else
    Result := '';
end;

procedure TSyncthingRemoteTunnelTransport.SetLocalDeviceID(const AValue: string);
begin
  if Assigned(FBridge) then
    FBridge.LocalDeviceID := Trim(AValue);
end;

procedure TSyncthingRemoteTunnelTransport.HandleDataReceived(Sender: TObject;
  Data: TBytes);
begin
  DoDataReceived(Data);
end;

procedure TSyncthingRemoteTunnelTransport.HandleStateChanged(Sender: TObject;
  Connected: Boolean);
begin
  DoStateChanged(Connected);
end;

procedure TSyncthingRemoteTunnelTransport.HandleLog(Sender: TObject;
  const Msg: string);
begin
  DoLog(Msg);
end;

{ TLoopbackRemoteTunnelTransport }

procedure TLoopbackRemoteTunnelTransport.AttachPeer(
  APeer: TLoopbackRemoteTunnelTransport);
begin
  FPeer := APeer;
end;

function TLoopbackRemoteTunnelTransport.StartServer(APort: Word): Boolean;
begin
  FListening := True;
  Result := True;
end;

function TLoopbackRemoteTunnelTransport.ConnectToDevice(const ADeviceID: string;
  APort: Word): Boolean;
begin
  Result := Assigned(FPeer) and FPeer.FListening;
  if not Result then
  begin
    FLastConnectError := 'loopback peer is not listening';
    Exit;
  end;

  FConnected := True;
  FPeer.FConnected := True;
  DoStateChanged(True);
  FPeer.DoStateChanged(True);
end;

procedure TLoopbackRemoteTunnelTransport.Stop;
var
  Peer: TLoopbackRemoteTunnelTransport;
begin
  Peer := FPeer;
  FListening := False;
  if FConnected then
  begin
    FConnected := False;
    DoStateChanged(False);
  end;
  if Assigned(Peer) and Peer.FConnected then
  begin
    Peer.FConnected := False;
    Peer.DoStateChanged(False);
  end;
end;

function TLoopbackRemoteTunnelTransport.Send(const AData: TBytes): Boolean;
var
  CopyData: TBytes;
begin
  Result := FConnected and Assigned(FPeer) and FPeer.FConnected;
  if not Result then
    Exit;

  CopyData := Copy(AData);
  FPeer.DoDataReceived(CopyData);
end;

function TLoopbackRemoteTunnelTransport.GetConnected: Boolean;
begin
  Result := FConnected;
end;

function TLoopbackRemoteTunnelTransport.GetLastConnectError: string;
begin
  Result := FLastConnectError;
end;

{ TRemoteProxySettings }

class function TRemoteProxySettings.DefaultTunnelPort: Word;
begin
  Result := 9539;
end;

class function TRemoteProxySettings.DefaultShareTargetPort: Word;
begin
  Result := 7890;
end;

class function TRemoteProxySettings.DefaultClientListenPort: Word;
begin
  Result := 17890;
end;

class function TRemoteProxySettings.LoadFromConfig: TRemoteProxySettings;
begin
  Result.ShareEnabled := GetConfigBool('RemoteProxy.ShareEnabled', False);
  Result.ShareTargetHost := Trim(GetConfig('RemoteProxy.ShareTargetHost', '127.0.0.1'));
  if Result.ShareTargetHost = '' then
    Result.ShareTargetHost := '127.0.0.1';
  Result.ShareTargetPort := Word(EnsureRange(
    GetConfigInt('RemoteProxy.ShareTargetPort', DefaultShareTargetPort), 1, 65535));

  Result.ClientEnabled := GetConfigBool('RemoteProxy.ClientEnabled', False);
  Result.ClientDeviceID := Trim(GetConfig('RemoteProxy.ClientDeviceID', ''));
  Result.ClientListenHost := Trim(GetConfig('RemoteProxy.ClientListenHost', '127.0.0.1'));
  if Result.ClientListenHost = '' then
    Result.ClientListenHost := '127.0.0.1';
  Result.ClientListenPort := Word(EnsureRange(
    GetConfigInt('RemoteProxy.ClientListenPort', DefaultClientListenPort), 1, 65535));
  Result.TunnelPort := Word(EnsureRange(
    GetConfigInt('RemoteProxy.TunnelPort', DefaultTunnelPort), 1, 65535));
end;

function TRemoteProxySettings.Signature: string;
begin
  Result := Format('%s|%s|%d|%s|%s|%s|%d|%d', [
    BoolToStr(ShareEnabled, True),
    ShareTargetHost,
    ShareTargetPort,
    BoolToStr(ClientEnabled, True),
    ClientDeviceID,
    ClientListenHost,
    ClientListenPort,
    TunnelPort
  ]);
end;

{ TRemoteProxyHostService.TOutboundChannel }

constructor TRemoteProxyHostService.TOutboundChannel.Create;
begin
  inherited Create;
  Upstream := TIdTCPClient.Create(nil);
end;

destructor TRemoteProxyHostService.TOutboundChannel.Destroy;
begin
  if Assigned(ReadThread) then
  begin
    ReadThread.Terminate;
    ReadThread.WaitFor;
    TThread.RemoveQueuedEvents(ReadThread);
    FreeAndNil(ReadThread);
  end;
  if Assigned(Upstream) then
  begin
    try
      if Upstream.Connected then
        Upstream.Disconnect;
    except
    end;
  end;
  FreeAndNil(Upstream);
  inherited;
end;

{ TRemoteProxyHostService }

constructor TRemoteProxyHostService.Create(AAPI: TSyncthingAPI;
  ATransport: TRemoteTunnelTransport);
begin
  inherited Create;
  FAPI := AAPI;
  if Assigned(ATransport) then
  begin
    FTransport := ATransport;
    FOwnsTransport := False;
  end
  else
  begin
    FTransport := TSyncthingRemoteTunnelTransport.Create(AAPI);
    FOwnsTransport := True;
  end;

  FParser := TRemoteProxyFrameParser.Create;
  FSendLock := TCriticalSection.Create;
  FLock := TCriticalSection.Create;
  FChannels := TObjectDictionary<UInt32, TOutboundChannel>.Create([doOwnsValues]);

  FTransport.OnDataReceived := HandleTransportData;
  FTransport.OnStateChanged := HandleTransportState;
  FTransport.OnLog := HandleTransportLog;
end;

destructor TRemoteProxyHostService.Destroy;
begin
  Stop;
  FreeAndNil(FChannels);
  FreeAndNil(FLock);
  FreeAndNil(FSendLock);
  FreeAndNil(FParser);
  if FOwnsTransport then
    FreeAndNil(FTransport)
  else
    FTransport := nil;
  inherited;
end;

procedure TRemoteProxyHostService.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

function TRemoteProxyHostService.SendFrame(AFrameType: TRemoteProxyFrameType;
  AChannelID: UInt32; const APayload: TBytes): Boolean;
var
  Frame: TRemoteProxyFrame;
  Bytes: TBytes;
begin
  Frame.FrameType := AFrameType;
  Frame.ChannelID := AChannelID;
  Frame.Payload := APayload;
  Bytes := Frame.Serialize;
  FSendLock.Enter;
  try
    Result := Assigned(FTransport) and FTransport.Connected and FTransport.Send(Bytes);
  finally
    FSendLock.Leave;
  end;
end;

procedure TRemoteProxyHostService.HandleTransportData(Sender: TObject; Data: TBytes);
var
  Frame: TRemoteProxyFrame;
begin
  FParser.AddData(Data);
  while FParser.TryParseFrame(Frame) do
    HandleFrame(Frame);
end;

procedure TRemoteProxyHostService.HandleTransportState(Sender: TObject;
  Connected: Boolean);
begin
  if Connected then
    DoLog(TrFmt('RemoteProxy.ShareTunnelConnectedFmt',
      '[RemoteProxy][Host] tunnel connected, upstream %s:%d',
      [FShareHost, FSharePort]))
  else
  begin
    DoLog(Tr('RemoteProxy.ShareTunnelDisconnected',
      '[RemoteProxy][Host] tunnel disconnected'));
    CloseAllChannels;
    FParser.Clear;
  end;
end;

procedure TRemoteProxyHostService.HandleTransportLog(Sender: TObject;
  const Msg: string);
begin
  DoLog(TrFmt('RemoteProxy.TransportSharePrefixFmt',
    '[RemoteProxy][Transport][Host] %s', [Msg]));
end;

procedure TRemoteProxyHostService.HandleFrame(const AFrame: TRemoteProxyFrame);
var
  Channel: TOutboundChannel;
  DataBytes: TIdBytes;
begin
  case AFrame.FrameType of
    rpftOpenChannel:
      OpenChannel(AFrame.ChannelID);

    rpftData:
      begin
        FLock.Enter;
        try
          if not FChannels.TryGetValue(AFrame.ChannelID, Channel) then
            Channel := nil;
        finally
          FLock.Leave;
        end;

        if not Assigned(Channel) then
        begin
          SendFrame(rpftCloseChannel, AFrame.ChannelID,
            StringToBytes('upstream channel not found'));
          Exit;
        end;

        try
          DataBytes := BytesToIdBytes(AFrame.Payload);
          Channel.Upstream.IOHandler.Write(DataBytes);
        except
          on E: Exception do
          begin
            DoLog(TrFmt('RemoteProxy.ShareUpstreamWriteFailedFmt',
              '[RemoteProxy][Host] channel %d upstream write failed: %s',
              [AFrame.ChannelID, E.Message]));
            CloseChannel(AFrame.ChannelID, E.Message);
          end;
        end;
      end;

    rpftCloseChannel:
      CloseChannel(AFrame.ChannelID, BytesToString(AFrame.Payload));
  end;
end;

procedure TRemoteProxyHostService.OpenChannel(AChannelID: UInt32);
var
  Channel: TOutboundChannel;
begin
  Channel := TOutboundChannel.Create;
  try
    Channel.ChannelID := AChannelID;
    Channel.Upstream.Host := FShareHost;
    Channel.Upstream.Port := FSharePort;
    Channel.Upstream.ConnectTimeout := 3000;
    Channel.Upstream.ReadTimeout := 100;
    Channel.Upstream.Connect;

    FLock.Enter;
    try
      FChannels.AddOrSetValue(AChannelID, Channel);
    finally
      FLock.Leave;
    end;

    StartReadLoop(Channel);
    SendFrame(rpftOpenResult, AChannelID, nil);
    DoLog(TrFmt('RemoteProxy.ShareChannelConnectedFmt',
      '[RemoteProxy][Host] channel %d connected to %s:%d',
      [AChannelID, FShareHost, FSharePort]));
  except
    on E: Exception do
    begin
      DoLog(TrFmt('RemoteProxy.ShareChannelConnectFailedFmt',
        '[RemoteProxy][Host] channel %d connect failed: %s',
        [AChannelID, E.Message]));
      SendFrame(rpftOpenResult, AChannelID, StringToBytes(E.Message));
      Channel.Free;
    end;
  end;
end;

procedure TRemoteProxyHostService.StartReadLoop(AChannel: TOutboundChannel);
var
  ChannelID: UInt32;
  Service: TRemoteProxyHostService;
begin
  ChannelID := AChannel.ChannelID;
  Service := Self;
  AChannel.ReadThread := TThread.CreateAnonymousThread(
    procedure
    var
      Channel: TOutboundChannel;
      BytesAvailable: Integer;
      IdBytes: TIdBytes;
      DataBytes: TBytes;
      IO: TIdIOHandler;
      QueueThread: TThread;
    begin
      QueueThread := TThread.CurrentThread;
      while not TThread.CurrentThread.CheckTerminated do
      begin
        Service.FLock.Enter;
        try
          if not Service.FChannels.TryGetValue(ChannelID, Channel) then
            Exit;
        finally
          Service.FLock.Leave;
        end;

        IO := Channel.Upstream.IOHandler;
        if not Assigned(IO) or not Channel.Upstream.Connected then
          Break;

        try
          IO.CheckForDataOnSource(50);
          BytesAvailable := Integer(IO.InputBuffer.Size);
          if BytesAvailable > 0 then
          begin
            if BytesAvailable > REMOTE_PROXY_STREAM_CHUNK then
              BytesAvailable := REMOTE_PROXY_STREAM_CHUNK;
            SetLength(IdBytes, BytesAvailable);
            IO.InputBuffer.ExtractToBytes(IdBytes, BytesAvailable, False);
            DataBytes := IdBytesToBytes(IdBytes);
            if not Service.SendFrame(rpftData, ChannelID, DataBytes) then
              Break;
          end
          else
            TThread.Sleep(10);
        except
          Break;
        end;
      end;

      TThread.Queue(QueueThread,
        procedure
        begin
          if Service.FRunning then
            Service.CloseChannel(ChannelID, 'upstream closed');
        end);
    end);
  AChannel.ReadThread.FreeOnTerminate := False;
  AChannel.ReadThread.Start;
end;

function TRemoteProxyHostService.Start(const AShareHost: string; ASharePort,
  ATunnelPort: Word): Boolean;
var
  LocalID: string;
begin
  Stop;
  FShareHost := Trim(AShareHost);
  if FShareHost = '' then
    FShareHost := '127.0.0.1';
  FSharePort := ASharePort;
  FTunnelPort := ATunnelPort;

  LocalID := '';
  if Assigned(FAPI) then
    LocalID := Trim(FAPI.SystemStatus.MyID);
  FTransport.SetLocalDeviceID(LocalID);

  Result := FTransport.StartServer(FTunnelPort);
  FRunning := Result;
  if Result then
    DoLog(TrFmt('RemoteProxy.ShareServiceListeningFmt',
      '[RemoteProxy][Host] service listening on tunnel port %d -> %s:%d',
      [FTunnelPort, FShareHost, FSharePort]))
  else
    DoLog(TrFmt('RemoteProxy.ShareServiceListenFailedFmt',
      '[RemoteProxy][Host] failed to start tunnel listener on %d',
      [FTunnelPort]));
end;

procedure TRemoteProxyHostService.Stop;
begin
  FRunning := False;
  CloseAllChannels;
  FParser.Clear;
  if Assigned(FTransport) then
    FTransport.Stop;
end;

procedure TRemoteProxyHostService.CloseAllChannels;
var
  ChannelIDs: TArray<UInt32>;
  ChannelID: UInt32;
begin
  FLock.Enter;
  try
    ChannelIDs := FChannels.Keys.ToArray;
  finally
    FLock.Leave;
  end;

  for ChannelID in ChannelIDs do
    CloseChannel(ChannelID);
end;

procedure TRemoteProxyHostService.CloseChannel(AChannelID: UInt32;
  const AReason: string);
begin
  FLock.Enter;
  try
    FChannels.Remove(AChannelID);
  finally
    FLock.Leave;
  end;

  if AReason <> '' then
    SendFrame(rpftCloseChannel, AChannelID, StringToBytes(AReason))
  else
    SendFrame(rpftCloseChannel, AChannelID, StringToBytes('closed'));
end;

{ TRemoteProxyClientService.TClientChannel }

constructor TRemoteProxyClientService.TClientChannel.Create;
begin
  inherited Create;
  OpenEvent := TEvent.Create(nil, True, False, '');
end;

destructor TRemoteProxyClientService.TClientChannel.Destroy;
begin
  FreeAndNil(OpenEvent);
  inherited;
end;

{ TRemoteProxyClientService }

constructor TRemoteProxyClientService.Create(AAPI: TSyncthingAPI;
  ATransport: TRemoteTunnelTransport);
begin
  inherited Create;
  FAPI := AAPI;
  if Assigned(ATransport) then
  begin
    FTransport := ATransport;
    FOwnsTransport := False;
  end
  else
  begin
    FTransport := TSyncthingRemoteTunnelTransport.Create(AAPI);
    FOwnsTransport := True;
  end;

  FParser := TRemoteProxyFrameParser.Create;
  FListener := TIdTCPServer.Create(nil);
  FListener.OnConnect := ListenerConnect;
  FListener.OnDisconnect := ListenerDisconnect;
  FListener.OnExecute := ListenerExecute;

  FLock := TCriticalSection.Create;
  FSendLock := TCriticalSection.Create;
  FChannelsByID := TObjectDictionary<UInt32, TClientChannel>.Create([doOwnsValues]);
  FChannelsByContext := TDictionary<TIdServerContext, TClientChannel>.Create;

  FTransport.OnDataReceived := HandleTransportData;
  FTransport.OnStateChanged := HandleTransportState;
  FTransport.OnLog := HandleTransportLog;
end;

destructor TRemoteProxyClientService.Destroy;
begin
  Stop;
  FreeAndNil(FChannelsByContext);
  FreeAndNil(FChannelsByID);
  FreeAndNil(FSendLock);
  FreeAndNil(FLock);
  FreeAndNil(FListener);
  FreeAndNil(FParser);
  if FOwnsTransport then
    FreeAndNil(FTransport)
  else
    FTransport := nil;
  inherited;
end;

procedure TRemoteProxyClientService.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

function TRemoteProxyClientService.NextChannelID: UInt32;
begin
  FLock.Enter;
  try
    Inc(FNextChannelID);
    if FNextChannelID = 0 then
      Inc(FNextChannelID);
    Result := FNextChannelID;
  finally
    FLock.Leave;
  end;
end;

function TRemoteProxyClientService.SendFrame(AFrameType: TRemoteProxyFrameType;
  AChannelID: UInt32; const APayload: TBytes): Boolean;
var
  Frame: TRemoteProxyFrame;
  Bytes: TBytes;
begin
  Frame.FrameType := AFrameType;
  Frame.ChannelID := AChannelID;
  Frame.Payload := APayload;
  Bytes := Frame.Serialize;
  FSendLock.Enter;
  try
    Result := Assigned(FTransport) and FTransport.Connected and FTransport.Send(Bytes);
  finally
    FSendLock.Leave;
  end;
end;

function TRemoteProxyClientService.EnsureTransportConnected: Boolean;
var
  LocalID: string;
begin
  Result := Assigned(FTransport) and FTransport.Connected;
  if Result then
    Exit;

  if Trim(FRemoteDeviceID) = '' then
  begin
    DoLog(Tr('RemoteProxy.UseTargetDeviceEmpty',
      '[RemoteProxy][Consumer] target device id is empty'));
    Exit(False);
  end;

  LocalID := '';
  if Assigned(FAPI) then
    LocalID := Trim(FAPI.SystemStatus.MyID);
  FTransport.SetLocalDeviceID(LocalID);

  Result := FTransport.ConnectToDevice(FRemoteDeviceID, FTunnelPort);
  if Result then
    DoLog(TrFmt('RemoteProxy.UseTunnelConnectedFmt',
      '[RemoteProxy][Consumer] tunnel connected to %s on port %d',
      [FRemoteDeviceID, FTunnelPort]))
  else
    DoLog(TrFmt('RemoteProxy.UseTunnelConnectFailedFmt',
      '[RemoteProxy][Consumer] tunnel connect failed: %s',
      [FTransport.LastConnectError]));
end;

function TRemoteProxyClientService.FindChannelByContext(
  AContext: TIdServerContext): TClientChannel;
begin
  FLock.Enter;
  try
    if not FChannelsByContext.TryGetValue(AContext, Result) then
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

procedure TRemoteProxyClientService.ListenerConnect(AContext: TIdContext);
var
  Channel: TClientChannel;
  ServerContext: TIdServerContext;
begin
  if not (AContext is TIdServerContext) then
    Exit;
  ServerContext := TIdServerContext(AContext);

  Channel := TClientChannel.Create;
  Channel.ChannelID := NextChannelID;
  Channel.LocalContext := ServerContext;
  Channel.OpenRequestedAt := GetRemoteProxyTickCount;

  FLock.Enter;
  try
    FChannelsByID.Add(Channel.ChannelID, Channel);
    FChannelsByContext.Add(ServerContext, Channel);
  finally
    FLock.Leave;
  end;

  if not EnsureTransportConnected then
  begin
    try
      ServerContext.Connection.Disconnect;
    except
    end;
    Exit;
  end;

  SendFrame(rpftOpenChannel, Channel.ChannelID, nil);
end;

procedure TRemoteProxyClientService.ListenerDisconnect(AContext: TIdContext);
var
  Channel: TClientChannel;
  ChannelID: UInt32;
  ServerContext: TIdServerContext;
begin
  if not (AContext is TIdServerContext) then
    Exit;
  ServerContext := TIdServerContext(AContext);
  ChannelID := 0;

  FLock.Enter;
  try
    if FChannelsByContext.TryGetValue(ServerContext, Channel) then
    begin
      ChannelID := Channel.ChannelID;
      FChannelsByContext.Remove(ServerContext);
      FChannelsByID.Remove(ChannelID);
    end;
  finally
    FLock.Leave;
  end;

  if ChannelID <> 0 then
    SendCloseFrame(ChannelID, 'local client disconnected');
end;

procedure TRemoteProxyClientService.ListenerExecute(AContext: TIdContext);
var
  Channel: TClientChannel;
  BytesAvailable: Integer;
  DataBytes: TBytes;
  IdBytes: TIdBytes;
  IO: TIdIOHandler;
  ServerContext: TIdServerContext;
begin
  if not (AContext is TIdServerContext) then
    Exit;
  ServerContext := TIdServerContext(AContext);
  Channel := FindChannelByContext(ServerContext);
  if not Assigned(Channel) then
    Exit;

  if not Channel.OpenCompleted then
  begin
    if Channel.OpenEvent.WaitFor(0) = wrSignaled then
    begin
      if not Channel.OpenSucceeded then
        ServerContext.Connection.Disconnect;
      Exit;
    end;

    if GetRemoteProxyTickCount - Channel.OpenRequestedAt > OPEN_TIMEOUT_MS then
    begin
      DoLog(TrFmt('RemoteProxy.UseChannelOpenTimedOutFmt',
        '[RemoteProxy][Consumer] channel %d open timed out',
        [Channel.ChannelID]));
      ServerContext.Connection.Disconnect;
    end
    else
      TThread.Sleep(10);
    Exit;
  end;

  if not Channel.OpenSucceeded then
  begin
    ServerContext.Connection.Disconnect;
    Exit;
  end;

  IO := ServerContext.Connection.IOHandler;
  if not Assigned(IO) then
    Exit;

  try
    IO.CheckForDataOnSource(10);
    BytesAvailable := Integer(IO.InputBuffer.Size);
    if BytesAvailable <= 0 then
    begin
      TThread.Sleep(5);
      Exit;
    end;

    if BytesAvailable > REMOTE_PROXY_STREAM_CHUNK then
      BytesAvailable := REMOTE_PROXY_STREAM_CHUNK;
    SetLength(IdBytes, BytesAvailable);
    IO.InputBuffer.ExtractToBytes(IdBytes, BytesAvailable, False);
    DataBytes := IdBytesToBytes(IdBytes);
    if not SendFrame(rpftData, Channel.ChannelID, DataBytes) then
      ServerContext.Connection.Disconnect;
  except
    on E: Exception do
    begin
      DoLog(TrFmt('RemoteProxy.UseLocalReadFailedFmt',
        '[RemoteProxy][Consumer] channel %d local read failed: %s',
        [Channel.ChannelID, E.Message]));
      ServerContext.Connection.Disconnect;
    end;
  end;
end;

procedure TRemoteProxyClientService.HandleTransportData(Sender: TObject;
  Data: TBytes);
var
  Frame: TRemoteProxyFrame;
begin
  FParser.AddData(Data);
  while FParser.TryParseFrame(Frame) do
    HandleFrame(Frame);
end;

procedure TRemoteProxyClientService.HandleTransportState(Sender: TObject;
  Connected: Boolean);
begin
  if Connected then
    DoLog(Tr('RemoteProxy.UseTunnelReady',
      '[RemoteProxy][Consumer] tunnel ready'))
  else
  begin
    DoLog(Tr('RemoteProxy.UseTunnelDisconnected',
      '[RemoteProxy][Consumer] tunnel disconnected'));
    FParser.Clear;
    DisconnectAllLocalClients;
  end;
end;

procedure TRemoteProxyClientService.HandleTransportLog(Sender: TObject;
  const Msg: string);
begin
  DoLog(TrFmt('RemoteProxy.TransportUsePrefixFmt',
    '[RemoteProxy][Transport][Consumer] %s', [Msg]));
end;

procedure TRemoteProxyClientService.HandleFrame(const AFrame: TRemoteProxyFrame);
var
  Channel: TClientChannel;
  IdBytes: TIdBytes;
begin
  case AFrame.FrameType of
    rpftOpenResult:
      begin
        FLock.Enter;
        try
          if FChannelsByID.TryGetValue(AFrame.ChannelID, Channel) then
          begin
            Channel.OpenCompleted := True;
            Channel.OpenSucceeded := Length(AFrame.Payload) = 0;
            Channel.ErrorMessage := BytesToString(AFrame.Payload);
            Channel.OpenEvent.SetEvent;
          end;
        finally
          FLock.Leave;
        end;
      end;

    rpftData:
      begin
        FLock.Enter;
        try
          if not FChannelsByID.TryGetValue(AFrame.ChannelID, Channel) then
            Channel := nil;
        finally
          FLock.Leave;
        end;

        if not Assigned(Channel) or not Assigned(Channel.LocalContext) or
           (not Channel.LocalContext.Connection.Connected) then
          Exit;

        try
          IdBytes := BytesToIdBytes(AFrame.Payload);
          Channel.LocalContext.Connection.IOHandler.Write(IdBytes);
        except
          on E: Exception do
          begin
            DoLog(TrFmt('RemoteProxy.UseLocalWriteFailedFmt',
              '[RemoteProxy][Consumer] channel %d local write failed: %s',
              [AFrame.ChannelID, E.Message]));
            Channel.LocalContext.Connection.Disconnect;
          end;
        end;
      end;

    rpftCloseChannel:
      begin
        FLock.Enter;
        try
          if not FChannelsByID.TryGetValue(AFrame.ChannelID, Channel) then
            Channel := nil;
        finally
          FLock.Leave;
        end;

        if Assigned(Channel) and Assigned(Channel.LocalContext) and
           Channel.LocalContext.Connection.Connected then
          Channel.LocalContext.Connection.Disconnect;
      end;
  end;
end;

procedure TRemoteProxyClientService.DisconnectAllLocalClients;
var
  Channels: TArray<TClientChannel>;
  Channel: TClientChannel;
begin
  FLock.Enter;
  try
    Channels := FChannelsByID.Values.ToArray;
  finally
    FLock.Leave;
  end;

  for Channel in Channels do
  begin
    if Assigned(Channel.LocalContext) and Channel.LocalContext.Connection.Connected then
    begin
      try
        Channel.LocalContext.Connection.Disconnect;
      except
      end;
    end;
  end;
end;

function TRemoteProxyClientService.GetEffectiveListenPort: Word;
begin
  if Assigned(FListener) and FListener.Active and (FListener.Bindings.Count > 0) then
    Result := FListener.Bindings[0].Port
  else
    Result := FListenPort;
end;

function TRemoteProxyClientService.Start(const ARemoteDeviceID,
  AListenHost: string; AListenPort, ATunnelPort: Word): Boolean;
var
  LocalID: string;
begin
  Stop;
  FRemoteDeviceID := Trim(ARemoteDeviceID);
  FListenHost := Trim(AListenHost);
  if FListenHost = '' then
    FListenHost := '127.0.0.1';
  FListenPort := AListenPort;
  FTunnelPort := ATunnelPort;
  FNextChannelID := 0;
  FParser.Clear;

  FListener.DefaultPort := FListenPort;
  FListener.Bindings.Clear;
  with FListener.Bindings.Add do
  begin
    IP := FListenHost;
    Port := FListenPort;
  end;

  Result := False;
  try
    FListener.Active := True;
    FStarted := True;
    Result := True;
    DoLog(TrFmt('RemoteProxy.UseListeningFmt',
      '[RemoteProxy][Consumer] listening on %s:%d -> device %s (tunnel %d)',
      [FListenHost, EffectiveListenPort, FRemoteDeviceID, FTunnelPort]));

    LocalID := '';
    if Assigned(FAPI) then
      LocalID := Trim(FAPI.SystemStatus.MyID);
    FTransport.SetLocalDeviceID(LocalID);
    EnsureTransportConnected;
  except
    on E: Exception do
    begin
      DoLog(TrFmt('RemoteProxy.UseListenFailedFmt',
        '[RemoteProxy][Consumer] failed to listen on %s:%d: %s',
        [FListenHost, FListenPort, E.Message]));
      FStarted := False;
      Result := False;
    end;
  end;
end;

procedure TRemoteProxyClientService.Stop;
begin
  FStarted := False;
  try
    if Assigned(FListener) and FListener.Active then
      FListener.Active := False;
  except
  end;
  DisconnectAllLocalClients;
  FParser.Clear;
  if Assigned(FTransport) then
    FTransport.Stop;
end;

procedure TRemoteProxyClientService.SendCloseFrame(AChannelID: UInt32;
  const AReason: string);
begin
  if AChannelID <> 0 then
    SendFrame(rpftCloseChannel, AChannelID, StringToBytes(AReason));
end;

{ TRemoteProxyRuntimeManager }

destructor TRemoteProxyRuntimeManager.Destroy;
begin
  StopServices;
  inherited;
end;

procedure TRemoteProxyRuntimeManager.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

procedure TRemoteProxyRuntimeManager.HandleServiceLog(Sender: TObject;
  const Msg: string);
begin
  DoLog(Msg);
end;

procedure TRemoteProxyRuntimeManager.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  if FAPI = AAPI then
    Exit;
  FAPI := AAPI;
end;

procedure TRemoteProxyRuntimeManager.StopServices;
begin
  FreeAndNil(FClient);
  FreeAndNil(FServer);
  FAppliedSignature := '';
end;

procedure TRemoteProxyRuntimeManager.ForceReload;
begin
  StopServices;
  RefreshFromConfig;
end;

procedure TRemoteProxyRuntimeManager.RefreshFromConfig;
var
  Settings: TRemoteProxySettings;
  Signature: string;
  CurrentTick: UInt64;
begin
  Settings := TRemoteProxySettings.LoadFromConfig;
  Signature := Settings.Signature;
  if Assigned(FAPI) then
  begin
    FAPIWasReady := True;
    FLastApiNotReadyLogTick := 0;
    Signature := Signature + '|' + Trim(FAPI.SystemStatus.MyID);
  end;

  if Signature = FAppliedSignature then
    Exit;

  StopServices;

  if not Assigned(FAPI) then
  begin
    CurrentTick := GetRemoteProxyTickCount;
    if FAPIWasReady or (FLastApiNotReadyLogTick = 0) or
      ((CurrentTick - FLastApiNotReadyLogTick) >=
      REMOTE_PROXY_API_NOT_READY_LOG_COOLDOWN_MS) then
    begin
      DoLog(Tr('RemoteProxy.RuntimeSkippedApiNotReady',
        '[RemoteProxy] skipped refresh because Syncthing API is not ready'));
      FLastApiNotReadyLogTick := CurrentTick;
    end;
    FAPIWasReady := False;
    Exit;
  end;

  if Settings.ShareEnabled then
  begin
    FServer := TRemoteProxyHostService.Create(FAPI);
    FServer.OnLog := HandleServiceLog;
    FServer.Start(Settings.ShareTargetHost, Settings.ShareTargetPort, Settings.TunnelPort);
  end;

  if Settings.ClientEnabled then
  begin
    FClient := TRemoteProxyClientService.Create(FAPI);
    FClient.OnLog := HandleServiceLog;
    FClient.Start(Settings.ClientDeviceID, Settings.ClientListenHost,
      Settings.ClientListenPort, Settings.TunnelPort);
  end;

  if Settings.ShareEnabled or Settings.ClientEnabled then
    DoLog(Tr('RemoteProxy.RuntimeConfigApplied',
      '[RemoteProxy] configuration applied'))
  else
    DoLog(Tr('RemoteProxy.RuntimeDisabled',
      '[RemoteProxy] disabled'));

  FAppliedSignature := Signature;
end;

function TRemoteProxyRuntimeManager.HasHostService: Boolean;
begin
  Result := Assigned(FServer) and FServer.Running;
end;

function TRemoteProxyRuntimeManager.HasClientService: Boolean;
begin
  Result := Assigned(FClient) and FClient.Started;
end;

function TRemoteProxyRuntimeManager.GetClientEffectiveListenPort: Word;
begin
  if Assigned(FClient) then
    Result := FClient.EffectiveListenPort
  else
    Result := TRemoteProxySettings.DefaultClientListenPort;
end;

end.
