unit uSyncthingRelayProtocol;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.NetEncoding,
  IdTCPClient, IdIOHandler, IdSSLOpenSSL, IdSSL,
  uScreenShareProtocol;

type
  TRelayMessageType = (
    rmtPing = 0,
    rmtPong = 1,
    rmtJoinRelayRequest = 2,
    rmtJoinSessionRequest = 3,
    rmtResponse = 4,
    rmtConnectRequest = 5,
    rmtSessionInvitation = 6,
    rmtRelayFull = 7
  );

  TRelayResponseCode = (
    rrcSuccess = 0,
    rrcNotFound = 1,
    rrcAlreadyConnected = 2,
    rrcInternalError = 99,
    rrcUnexpectedMessage = 100
  );

  TRelayMessageHeader = record
    Magic: UInt32;
    MessageType: Integer;
    MessageLength: Integer;
  end;

  TRelayResponse = record
    Code: Integer;
    MessageText: string;
  end;

  TRelaySessionInvitation = record
    FromID: string;
    SessionKey: string;
    Address: string;
    Port: Word;
    ServerSocket: Boolean;
  end;

  TRelayURLInfo = record
    Host: string;
    Port: Word;
    RelayID: string;
    Token: string;
    UseTLS: Boolean;
  end;

  TRelayConnectionOptions = record
    UseTLS: Boolean;
    ClientCertFile: string;
    ClientKeyFile: string;
    VerifyPeer: Boolean;
    ServerName: string;
    ExpectedRelayID: string;
  end;

  TOnRelayInvitation = procedure(Sender: TObject;
    const Invitation: TRelaySessionInvitation) of object;
  TOnRelayDataReceived = procedure(Sender: TObject; Data: TBytes) of object;
  TOnRelayConnectionStateChanged = procedure(Sender: TObject; Connected: Boolean) of object;
  TOnRelayLog = procedure(Sender: TObject; const Msg: string) of object;

  TRelayProtocol = class
  public
    class function TryParseRelayURL(const AURL: string; out AInfo: TRelayURLInfo): Boolean; static;
    class function NormalizeRelayID(const ARelayID: string): string; static;
    class function BuildRelayIDBodyFromSHA256(const ASHA256Digest: TBytes): string; static;
    class function IsRelayCertificateSHA256Match(const ASHA256Digest: TBytes;
      const AExpectedRelayID: string): Boolean; static;
    class function BuildFrame(AMessageType: TRelayMessageType; const APayload: TBytes): TBytes; static;
    class function TryParseFrame(const AData: TBytes; out AHeader: TRelayMessageHeader;
      out APayload: TBytes): Boolean; static;
    class procedure WriteFrame(AIOHandler: TIdIOHandler; AMessageType: TRelayMessageType;
      const APayload: TBytes); overload; static;
    class procedure WriteFrame(AClient: TIdTCPClient; AMessageType: TRelayMessageType;
      const APayload: TBytes); overload; static;
    class function ReadFrame(AIOHandler: TIdIOHandler; out AHeader: TRelayMessageHeader;
      out APayload: TBytes): Boolean; overload; static;
    class function ReadFrame(AClient: TIdTCPClient; out AHeader: TRelayMessageHeader;
      out APayload: TBytes): Boolean; overload; static;
    class function BuildJoinRelayRequest(const ADeviceID: string = ''): TBytes; static;
    class function TryParseJoinRelayRequest(const APayload: TBytes;
      out ADeviceID: string): Boolean; static;
    class function BuildJoinSessionRequest(const AKey: string): TBytes; static;
    class function TryParseJoinSessionRequest(const APayload: TBytes; out AKey: string): Boolean; static;
    class function BuildConnectRequest(const ADeviceID: string): TBytes; static;
    class function TryParseConnectRequest(const APayload: TBytes; out ADeviceID: string): Boolean; static;
    class function BuildResponse(ACode: Integer; const AMessage: string): TBytes; static;
    class function TryParseResponse(const APayload: TBytes; out AResponse: TRelayResponse): Boolean; static;
    class function BuildSessionInvitation(const AInvitation: TRelaySessionInvitation): TBytes; static;
    class function TryParseSessionInvitation(const APayload: TBytes;
      out AInvitation: TRelaySessionInvitation): Boolean; static;
  end;

  TRelayControlConnection = class
  private
    FClient: TIdTCPClient;
    FLock: TCriticalSection;
    FReceiveThread: TThread;
    FRunning: Boolean;
    FConnected: Boolean;
    FRemoteHost: string;
    FRemotePort: Word;
    FLocalDeviceID: string;
    FConnectionOptions: TRelayConnectionOptions;
    FOnInvitation: TOnRelayInvitation;
    FOnStateChanged: TOnRelayConnectionStateChanged;
    FOnLog: TOnRelayLog;
    procedure DoLog(const AMsg: string);
    procedure DoInvitation(const AInvitation: TRelaySessionInvitation);
    procedure DoStateChanged(AConnected: Boolean);
    procedure ReceiveLoop;
  public
    constructor Create;
    destructor Destroy; override;
    function JoinRelay(const AHost: string; APort: Word; const ALocalDeviceID: string): Boolean;
    procedure Disconnect;
    class function RequestSession(const AHost: string; APort: Word; const ADeviceID: string;
      const AOptions: TRelayConnectionOptions; out AInvitation: TRelaySessionInvitation;
      out AErrorMessage: string): Boolean; static;
    property Connected: Boolean read FConnected;
    property RemoteHost: string read FRemoteHost;
    property RemotePort: Word read FRemotePort;
    property LocalDeviceID: string read FLocalDeviceID;
    property ConnectionOptions: TRelayConnectionOptions read FConnectionOptions write FConnectionOptions;
    property OnInvitation: TOnRelayInvitation read FOnInvitation write FOnInvitation;
    property OnStateChanged: TOnRelayConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnRelayLog read FOnLog write FOnLog;
  end;

  TRelaySessionConnection = class
  private
    FClient: TIdTCPClient;
    FLock: TCriticalSection;
    FReceiveThread: TThread;
    FRunning: Boolean;
    FConnected: Boolean;
    FRemoteHost: string;
    FRemotePort: Word;
    FSessionKey: string;
    FConnectionOptions: TRelayConnectionOptions;
    FOnDataReceived: TOnRelayDataReceived;
    FOnStateChanged: TOnRelayConnectionStateChanged;
    FOnLog: TOnRelayLog;
    procedure DoLog(const AMsg: string);
    procedure DoStateChanged(AConnected: Boolean);
    procedure ReceiveLoop;
  public
    constructor Create;
    destructor Destroy; override;
    function Connect(const AHost: string; APort: Word; const ASessionKey: string): Boolean;
    procedure Disconnect;
    function Send(const AData: TBytes): Boolean;
    property Connected: Boolean read FConnected;
    property RemoteHost: string read FRemoteHost;
    property RemotePort: Word read FRemotePort;
    property SessionKey: string read FSessionKey;
    property ConnectionOptions: TRelayConnectionOptions read FConnectionOptions write FConnectionOptions;
    property OnDataReceived: TOnRelayDataReceived read FOnDataReceived write FOnDataReceived;
    property OnStateChanged: TOnRelayConnectionStateChanged read FOnStateChanged write FOnStateChanged;
    property OnLog: TOnRelayLog read FOnLog write FOnLog;
  end;

const
  RELAY_PROTOCOL_MAGIC = UInt32($9E79BC40);
  DEFAULT_RELAY_PORT = 22067;
  RELAY_MAX_MESSAGE_SIZE = 1024 * 1024;
  RELAY_CONTROL_READ_TIMEOUT_MS = 500;
  RELAY_CONTROL_PING_INTERVAL_MS = 30000;

implementation

uses
  System.StrUtils, System.DateUtils, IdGlobal, IdExceptionCore;

type
  TByteArray = array of Byte;

  TRelayTLSVerifier = class
  private
    FVerifyPeer: Boolean;
    FExpectedRelayID: string;
    FLastVerifyError: string;
    FLastPeerSubject: string;
    FLastPeerRelayID: string;
  public
    procedure Configure(const AOptions: TRelayConnectionOptions);
    procedure Reset;
    function HandleVerifyPeer(Certificate: TIdX509; AOk: Boolean; ADepth,
      AError: Integer): Boolean;
    property LastVerifyError: string read FLastVerifyError;
  end;

  TRelaySSLIOHandlerSocketOpenSSL = class(TIdSSLIOHandlerSocketOpenSSL)
  private
    FRelayTLSVerifier: TRelayTLSVerifier;
  public
    constructor Create(AOwner: TComponent); reintroduce;
    destructor Destroy; override;
    procedure ApplyRelayConnectionOptions(const AHost: string;
      const AOptions: TRelayConnectionOptions);
    function GetRelayVerifyError: string;
  end;

function BytesToString(const AData: TBytes): string;
begin
  if Length(AData) = 0 then
    Exit('');
  Result := TEncoding.UTF8.GetString(AData);
end;

function StringToBytes(const AValue: string): TBytes;
begin
  if AValue = '' then
    Exit(nil);
  Result := TEncoding.UTF8.GetBytes(AValue);
end;

function IsLoopbackHost(const AHost: string): Boolean;
var
  HostText: string;
begin
  HostText := LowerCase(Trim(AHost));
  Result := (HostText = '127.0.0.1') or (HostText = 'localhost') or
    (HostText = '::1') or (HostText = '[::1]');
end;

function EncodeBase32NoPadding(const AData: TBytes): string;
const
  BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
var
  Buffer: UInt32;
  BitsLeft: Integer;
  I: Integer;
begin
  Result := '';
  if Length(AData) = 0 then
    Exit;

  Buffer := 0;
  BitsLeft := 0;
  for I := 0 to High(AData) do
  begin
    Buffer := (Buffer shl 8) or UInt32(AData[I]);
    Inc(BitsLeft, 8);

    while BitsLeft >= 5 do
    begin
      Result := Result + BASE32_ALPHABET[((Buffer shr (BitsLeft - 5)) and $1F) + 1];
      Dec(BitsLeft, 5);
      if BitsLeft > 0 then
        Buffer := Buffer and ((UInt32(1) shl BitsLeft) - 1)
      else
        Buffer := 0;
    end;
  end;

  if BitsLeft > 0 then
    Result := Result + BASE32_ALPHABET[((Buffer shl (5 - BitsLeft)) and $1F) + 1];
end;

function DigestToBytes(const ADigest: TIdSSLEVP_MD): TBytes;
var
  DigestLength: Integer;
  I: Integer;
begin
  DigestLength := Integer(ADigest.Length);
  if DigestLength < 0 then
    DigestLength := 0
  else if DigestLength > Length(ADigest.MD) then
    DigestLength := Length(ADigest.MD);

  SetLength(Result, DigestLength);
  for I := 0 to DigestLength - 1 do
    Result[I] := Byte(Ord(ADigest.MD[I]));
end;

function TryGetCertificateRelayID(const ACertificate: TIdX509;
  out ARelayIDBody: string): Boolean;
begin
  ARelayIDBody := '';
  if not Assigned(ACertificate) then
    Exit(False);

  ARelayIDBody := TRelayProtocol.BuildRelayIDBodyFromSHA256(
    DigestToBytes(ACertificate.Fingerprints.SHA256));
  Result := ARelayIDBody <> '';
end;

function DescribeTCPClientSecurityError(AClient: TIdTCPClient;
  const ADefaultMessage: string): string;
var
  SSLHandler: TRelaySSLIOHandlerSocketOpenSSL;
  VerifyError: string;
begin
  Result := ADefaultMessage;
  if Assigned(AClient) and Assigned(AClient.IOHandler) and
     (AClient.IOHandler is TRelaySSLIOHandlerSocketOpenSSL) then
  begin
    SSLHandler := TRelaySSLIOHandlerSocketOpenSSL(AClient.IOHandler);
    VerifyError := Trim(SSLHandler.GetRelayVerifyError);
    if VerifyError <> '' then
    begin
      if Result <> '' then
        Result := VerifyError + ' [' + Result + ']'
      else
        Result := VerifyError;
    end;
  end;
end;

{ TRelayTLSVerifier }

procedure TRelayTLSVerifier.Configure(const AOptions: TRelayConnectionOptions);
begin
  FVerifyPeer := AOptions.VerifyPeer;
  FExpectedRelayID := Trim(AOptions.ExpectedRelayID);
  Reset;
end;

procedure TRelayTLSVerifier.Reset;
begin
  FLastVerifyError := '';
  FLastPeerSubject := '';
  FLastPeerRelayID := '';
end;

function TRelayTLSVerifier.HandleVerifyPeer(Certificate: TIdX509; AOk: Boolean;
  ADepth, AError: Integer): Boolean;
var
  ExpectedRelayIDBody: string;
  PeerRelayIDBody: string;
begin
  if Assigned(Certificate) and Assigned(Certificate.Subject) and (ADepth = 0) then
    FLastPeerSubject := Trim(Certificate.Subject.OneLine);

  if not FVerifyPeer then
    Exit(AOk);

  if ADepth > 0 then
    Exit(True);

  ExpectedRelayIDBody := TRelayProtocol.NormalizeRelayID(FExpectedRelayID);
  if ExpectedRelayIDBody = '' then
  begin
    FLastVerifyError := 'Relay TLS verify enabled but expected relay id is invalid';
    Exit(False);
  end;

  if not TryGetCertificateRelayID(Certificate, PeerRelayIDBody) then
  begin
    FLastVerifyError := 'Relay TLS could not compute peer relay id from certificate';
    if FLastPeerSubject <> '' then
      FLastVerifyError := FLastVerifyError + ' (' + FLastPeerSubject + ')';
    Exit(False);
  end;

  FLastPeerRelayID := PeerRelayIDBody;
  Result := SameText(PeerRelayIDBody, ExpectedRelayIDBody);
  if Result then
    Exit;

  FLastVerifyError := Format(
    'Relay peer certificate id mismatch: expected %s, got %s',
    [ExpectedRelayIDBody, PeerRelayIDBody]);
  if FLastPeerSubject <> '' then
    FLastVerifyError := FLastVerifyError + ' (' + FLastPeerSubject + ')';
end;

{ TRelaySSLIOHandlerSocketOpenSSL }

constructor TRelaySSLIOHandlerSocketOpenSSL.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRelayTLSVerifier := TRelayTLSVerifier.Create;
end;

destructor TRelaySSLIOHandlerSocketOpenSSL.Destroy;
begin
  FreeAndNil(FRelayTLSVerifier);
  inherited;
end;

procedure TRelaySSLIOHandlerSocketOpenSSL.ApplyRelayConnectionOptions(
  const AHost: string; const AOptions: TRelayConnectionOptions);
var
  ServerName: string;
begin
  PassThrough := False;
  SSLOptions.Mode := sslmClient;
  {$IF Declared(sslvTLSv1_3)}
  SSLOptions.SSLVersions := [sslvTLSv1_2, sslvTLSv1_3];
  {$ELSE}
  SSLOptions.SSLVersions := [sslvTLSv1_2];
  {$IFEND}
  SSLOptions.VerifyDepth := 2;
  SSLOptions.CertFile := Trim(AOptions.ClientCertFile);
  SSLOptions.KeyFile := Trim(AOptions.ClientKeyFile);

  FRelayTLSVerifier.Configure(AOptions);
  if AOptions.VerifyPeer then
  begin
    SSLOptions.VerifyMode := [sslvrfPeer];
    OnVerifyPeer := FRelayTLSVerifier.HandleVerifyPeer;
  end
  else
  begin
    SSLOptions.VerifyMode := [];
    OnVerifyPeer := nil;
  end;

  ServerName := Trim(AOptions.ServerName);
  if ServerName = '' then
    ServerName := Trim(AHost);
  Host := ServerName;
end;

function TRelaySSLIOHandlerSocketOpenSSL.GetRelayVerifyError: string;
begin
  Result := Trim(FRelayTLSVerifier.LastVerifyError);
end;

procedure ConfigureTCPClientSecurity(AClient: TIdTCPClient;
  const AOptions: TRelayConnectionOptions);
var
  SSLHandler: TRelaySSLIOHandlerSocketOpenSSL;
begin
  if not AOptions.UseTLS then
  begin
    if Assigned(AClient.IOHandler) and (AClient.IOHandler is TIdSSLIOHandlerSocketOpenSSL) then
    begin
      AClient.IOHandler.Free;
      AClient.IOHandler := nil;
    end;
    Exit;
  end;

  if Assigned(AClient.IOHandler) and
     not (AClient.IOHandler is TRelaySSLIOHandlerSocketOpenSSL) then
  begin
    AClient.IOHandler.Free;
    AClient.IOHandler := nil;
  end;

  if not Assigned(AClient.IOHandler) then
    AClient.IOHandler := TRelaySSLIOHandlerSocketOpenSSL.Create(nil);

  SSLHandler := TRelaySSLIOHandlerSocketOpenSSL(AClient.IOHandler);
  SSLHandler.ApplyRelayConnectionOptions(AClient.Host, AOptions);
end;

procedure AppendBytes(var ABuffer: TBytes; const AData: TBytes);
var
  OldLen: Integer;
begin
  OldLen := Length(ABuffer);
  SetLength(ABuffer, OldLen + Length(AData));
  if Length(AData) > 0 then
    Move(AData[0], ABuffer[OldLen], Length(AData));
end;

procedure AppendUInt32(var ABuffer: TBytes; const AValue: UInt32);
var
  NetValue: UInt32;
  OldLen: Integer;
begin
  NetValue := HostToNetwork(AValue);
  OldLen := Length(ABuffer);
  SetLength(ABuffer, OldLen + SizeOf(NetValue));
  Move(NetValue, ABuffer[OldLen], SizeOf(NetValue));
end;

procedure AppendOpaqueString(var ABuffer: TBytes; const AValue: string);
var
  ValueBytes: TBytes;
begin
  ValueBytes := StringToBytes(AValue);
  AppendUInt32(ABuffer, Length(ValueBytes));
  AppendBytes(ABuffer, ValueBytes);
end;

function TryReadUInt32(const AData: TBytes; var AOffset: Integer; out AValue: UInt32): Boolean;
begin
  Result := False;
  AValue := 0;
  if (AOffset < 0) or (AOffset + SizeOf(UInt32) > Length(AData)) then
    Exit;
  AValue := NetworkToHost(PUInt32(@AData[AOffset])^);
  Inc(AOffset, SizeOf(UInt32));
  Result := True;
end;

function TryReadOpaqueString(const AData: TBytes; var AOffset: Integer; out AValue: string): Boolean;
var
  LengthValue: UInt32;
begin
  Result := False;
  AValue := '';
  if not TryReadUInt32(AData, AOffset, LengthValue) then
    Exit;
  if AOffset + Integer(LengthValue) > Length(AData) then
    Exit;
  AValue := TEncoding.UTF8.GetString(Copy(AData, AOffset, Integer(LengthValue)));
  Inc(AOffset, Integer(LengthValue));
  Result := True;
end;

class function TRelayProtocol.TryParseRelayURL(const AURL: string; out AInfo: TRelayURLInfo): Boolean;
var
  Raw: string;
  HostPort: string;
  QueryText: string;
  SlashPos: Integer;
  ColonPos: Integer;
  HostText: string;
  QueryItems: TArray<string>;
  QueryItem: string;
  EqualPos: Integer;
  QueryKey: string;
  QueryValue: string;
begin
  Result := False;
  AInfo := Default(TRelayURLInfo);
  AInfo.UseTLS := True;

  Raw := Trim(AURL);
  if not StartsText('relay://', Raw) then
    Exit;

  Raw := Copy(Raw, Length('relay://') + 1, MaxInt);
  SlashPos := Pos('/', Raw);
  if SlashPos > 0 then
  begin
    HostPort := Copy(Raw, 1, SlashPos - 1);
    QueryText := Copy(Raw, SlashPos + 1, MaxInt);
  end
  else
  begin
    HostPort := Raw;
    QueryText := '';
  end;

  if StartsText('?', QueryText) then
    Delete(QueryText, 1, 1)
  else if StartsText('/?', QueryText) then
    Delete(QueryText, 1, 2);

  HostText := HostPort;
  AInfo.Port := DEFAULT_RELAY_PORT;
  if HostText = '' then
    Exit;

  if StartsText('[', HostText) then
  begin
    SlashPos := Pos(']', HostText);
    if SlashPos <= 0 then
      Exit;
    AInfo.Host := Copy(HostText, 2, SlashPos - 2);
    if (SlashPos < Length(HostText)) and (HostText[SlashPos + 1] = ':') then
      AInfo.Port := StrToIntDef(Copy(HostText, SlashPos + 2, MaxInt), 0);
  end
  else
  begin
    ColonPos := LastDelimiter(':', HostText);
    if (ColonPos > 0) and (Pos(':', Copy(HostText, ColonPos + 1, MaxInt)) = 0) then
    begin
      AInfo.Host := Copy(HostText, 1, ColonPos - 1);
      AInfo.Port := StrToIntDef(Copy(HostText, ColonPos + 1, MaxInt), 0);
    end
    else
      AInfo.Host := HostText;
  end;

  if (Trim(AInfo.Host) = '') or (AInfo.Port = 0) then
    Exit;

  if QueryText <> '' then
  begin
    QueryItems := QueryText.Split(['&']);
    for QueryItem in QueryItems do
    begin
      EqualPos := Pos('=', QueryItem);
      if EqualPos <= 0 then
        Continue;
      QueryKey := LowerCase(Copy(QueryItem, 1, EqualPos - 1));
      QueryValue := TNetEncoding.URL.Decode(Copy(QueryItem, EqualPos + 1, MaxInt));
      if QueryKey = 'id' then
        AInfo.RelayID := QueryValue
      else if QueryKey = 'token' then
        AInfo.Token := QueryValue
      else if QueryKey = 'insecure' then
        AInfo.UseTLS := not SameText(QueryValue, '1') and
          not SameText(QueryValue, 'true') and not SameText(QueryValue, 'yes')
      else if QueryKey = 'tls' then
        AInfo.UseTLS := SameText(QueryValue, '1') or
          SameText(QueryValue, 'true') or SameText(QueryValue, 'yes');
    end;
  end;

  if IsLoopbackHost(AInfo.Host) and (Pos('insecure=', LowerCase(QueryText)) = 0) and
     (Pos('tls=', LowerCase(QueryText)) = 0) then
    AInfo.UseTLS := False;

  Result := True;
end;

class function TRelayProtocol.NormalizeRelayID(const ARelayID: string): string;
var
  CleanRelayID: string;
  Ch: Char;
  I: Integer;
begin
  CleanRelayID := '';
  for Ch in UpperCase(Trim(ARelayID)) do
  begin
    case Ch of
      'A'..'Z', '2'..'7':
        CleanRelayID := CleanRelayID + Ch;
      '0':
        CleanRelayID := CleanRelayID + 'O';
      '1':
        CleanRelayID := CleanRelayID + 'I';
      '8':
        CleanRelayID := CleanRelayID + 'B';
    end;
  end;

  if Length(CleanRelayID) = 56 then
  begin
    Result := '';
    for I := 1 to Length(CleanRelayID) do
    begin
      if (I mod 14) <> 0 then
        Result := Result + CleanRelayID[I];
    end;
    Exit;
  end;

  if Length(CleanRelayID) = 52 then
    Result := CleanRelayID
  else
    Result := '';
end;

class function TRelayProtocol.BuildRelayIDBodyFromSHA256(
  const ASHA256Digest: TBytes): string;
begin
  if Length(ASHA256Digest) <> 32 then
    Exit('');
  Result := EncodeBase32NoPadding(ASHA256Digest);
end;

class function TRelayProtocol.IsRelayCertificateSHA256Match(
  const ASHA256Digest: TBytes; const AExpectedRelayID: string): Boolean;
var
  ExpectedRelayIDBody: string;
begin
  ExpectedRelayIDBody := NormalizeRelayID(AExpectedRelayID);
  Result := (ExpectedRelayIDBody <> '') and
    SameText(BuildRelayIDBodyFromSHA256(ASHA256Digest), ExpectedRelayIDBody);
end;

class function TRelayProtocol.BuildFrame(AMessageType: TRelayMessageType;
  const APayload: TBytes): TBytes;
begin
  Result := nil;
  AppendUInt32(Result, RELAY_PROTOCOL_MAGIC);
  AppendUInt32(Result, Ord(AMessageType));
  AppendUInt32(Result, Length(APayload));
  AppendBytes(Result, APayload);
end;

class function TRelayProtocol.TryParseFrame(const AData: TBytes;
  out AHeader: TRelayMessageHeader; out APayload: TBytes): Boolean;
var
  Offset: Integer;
  MagicValue: UInt32;
  MessageTypeValue: UInt32;
  MessageLengthValue: UInt32;
begin
  Result := False;
  AHeader := Default(TRelayMessageHeader);
  APayload := nil;
  Offset := 0;

  if Length(AData) < 12 then
    Exit;
  if not TryReadUInt32(AData, Offset, MagicValue) then
    Exit;
  if not TryReadUInt32(AData, Offset, MessageTypeValue) then
    Exit;
  if not TryReadUInt32(AData, Offset, MessageLengthValue) then
    Exit;
  if MagicValue <> RELAY_PROTOCOL_MAGIC then
    Exit;
  if Integer(MessageLengthValue) < 0 then
    Exit;
  if Integer(MessageLengthValue) > RELAY_MAX_MESSAGE_SIZE then
    Exit;
  if Length(AData) <> Offset + Integer(MessageLengthValue) then
    Exit;

  AHeader.Magic := MagicValue;
  AHeader.MessageType := Integer(MessageTypeValue);
  AHeader.MessageLength := Integer(MessageLengthValue);
  APayload := Copy(AData, Offset, AHeader.MessageLength);
  Result := True;
end;

class procedure TRelayProtocol.WriteFrame(AIOHandler: TIdIOHandler;
  AMessageType: TRelayMessageType; const APayload: TBytes);
var
  Frame: TBytes;
begin
  Frame := BuildFrame(AMessageType, APayload);
  AIOHandler.Write(TIdBytes(Frame), Length(Frame));
end;

class procedure TRelayProtocol.WriteFrame(AClient: TIdTCPClient;
  AMessageType: TRelayMessageType; const APayload: TBytes);
begin
  WriteFrame(AClient.IOHandler, AMessageType, APayload);
end;

class function TRelayProtocol.ReadFrame(AIOHandler: TIdIOHandler;
  out AHeader: TRelayMessageHeader; out APayload: TBytes): Boolean;
var
  HeaderBytes: TIdBytes;
  PayloadBytes: TIdBytes;
begin
  Result := False;
  AHeader := Default(TRelayMessageHeader);
  APayload := nil;

  SetLength(HeaderBytes, 12);
  AIOHandler.ReadBytes(HeaderBytes, 12, False);
  if Length(HeaderBytes) <> 12 then
    Exit;
  AHeader.Magic := NetworkToHost(PUInt32(@HeaderBytes[0])^);
  AHeader.MessageType := Integer(NetworkToHost(PUInt32(@HeaderBytes[4])^));
  AHeader.MessageLength := Integer(NetworkToHost(PUInt32(@HeaderBytes[8])^));
  if (AHeader.Magic <> RELAY_PROTOCOL_MAGIC) or
     (AHeader.MessageLength < 0) or (AHeader.MessageLength > RELAY_MAX_MESSAGE_SIZE) then
    Exit;

  if AHeader.MessageLength > 0 then
  begin
    SetLength(PayloadBytes, AHeader.MessageLength);
    AIOHandler.ReadBytes(PayloadBytes, AHeader.MessageLength, False);
    APayload := TBytes(PayloadBytes);
  end
  else
    APayload := nil;

  Result := True;
end;

class function TRelayProtocol.ReadFrame(AClient: TIdTCPClient;
  out AHeader: TRelayMessageHeader; out APayload: TBytes): Boolean;
begin
  Result := ReadFrame(AClient.IOHandler, AHeader, APayload);
end;

class function TRelayProtocol.BuildJoinRelayRequest(const ADeviceID: string): TBytes;
begin
  // Relay v1 permanent submode derives identity from TLS. The optional device-id
  // payload is kept only for insecure/mock test relays that do not have TLS.
  if Trim(ADeviceID) = '' then
    Result := nil
  else
    Result := StringToBytes(Trim(ADeviceID));
end;

class function TRelayProtocol.TryParseJoinRelayRequest(const APayload: TBytes;
  out ADeviceID: string): Boolean;
begin
  if Length(APayload) = 0 then
  begin
    ADeviceID := '';
    Exit(True);
  end;

  ADeviceID := BytesToString(APayload);
  Result := Trim(ADeviceID) <> '';
end;

class function TRelayProtocol.BuildJoinSessionRequest(const AKey: string): TBytes;
begin
  Result := nil;
  AppendOpaqueString(Result, AKey);
end;

class function TRelayProtocol.TryParseJoinSessionRequest(const APayload: TBytes;
  out AKey: string): Boolean;
var
  Offset: Integer;
begin
  Offset := 0;
  Result := TryReadOpaqueString(APayload, Offset, AKey) and (Offset = Length(APayload));
end;

class function TRelayProtocol.BuildConnectRequest(const ADeviceID: string): TBytes;
begin
  Result := nil;
  AppendOpaqueString(Result, ADeviceID);
end;

class function TRelayProtocol.TryParseConnectRequest(const APayload: TBytes;
  out ADeviceID: string): Boolean;
var
  Offset: Integer;
begin
  Offset := 0;
  Result := TryReadOpaqueString(APayload, Offset, ADeviceID) and (Offset = Length(APayload));
end;

class function TRelayProtocol.BuildResponse(ACode: Integer;
  const AMessage: string): TBytes;
begin
  Result := nil;
  AppendUInt32(Result, UInt32(ACode));
  AppendOpaqueString(Result, AMessage);
end;

class function TRelayProtocol.TryParseResponse(const APayload: TBytes;
  out AResponse: TRelayResponse): Boolean;
var
  Offset: Integer;
  CodeValue: UInt32;
begin
  Offset := 0;
  AResponse := Default(TRelayResponse);
  if not TryReadUInt32(APayload, Offset, CodeValue) then
    Exit(False);
  AResponse.Code := Integer(CodeValue);
  Result := TryReadOpaqueString(APayload, Offset, AResponse.MessageText) and
    (Offset = Length(APayload));
end;

class function TRelayProtocol.BuildSessionInvitation(
  const AInvitation: TRelaySessionInvitation): TBytes;
begin
  Result := nil;
  AppendOpaqueString(Result, AInvitation.FromID);
  AppendOpaqueString(Result, AInvitation.SessionKey);
  AppendOpaqueString(Result, AInvitation.Address);
  AppendUInt32(Result, AInvitation.Port);
  AppendUInt32(Result, Ord(AInvitation.ServerSocket));
end;

class function TRelayProtocol.TryParseSessionInvitation(const APayload: TBytes;
  out AInvitation: TRelaySessionInvitation): Boolean;
var
  Offset: Integer;
  PortValue: UInt32;
  ServerSocketValue: UInt32;
begin
  Offset := 0;
  AInvitation := Default(TRelaySessionInvitation);
  if not TryReadOpaqueString(APayload, Offset, AInvitation.FromID) then
    Exit(False);
  if not TryReadOpaqueString(APayload, Offset, AInvitation.SessionKey) then
    Exit(False);
  if not TryReadOpaqueString(APayload, Offset, AInvitation.Address) then
    Exit(False);
  if not TryReadUInt32(APayload, Offset, PortValue) then
    Exit(False);
  if not TryReadUInt32(APayload, Offset, ServerSocketValue) then
    Exit(False);
  AInvitation.Port := Word(PortValue and $FFFF);
  AInvitation.ServerSocket := (ServerSocketValue and 1) = 1;
  Result := Offset = Length(APayload);
end;

{ TRelayControlConnection }

constructor TRelayControlConnection.Create;
begin
  inherited Create;
  FClient := TIdTCPClient.Create(nil);
  FClient.ConnectTimeout := 5000;
  FClient.ReadTimeout := RELAY_CONTROL_READ_TIMEOUT_MS;
  FLock := TCriticalSection.Create;
end;

destructor TRelayControlConnection.Destroy;
begin
  Disconnect;
  FreeAndNil(FLock);
  FreeAndNil(FClient);
  inherited;
end;

procedure TRelayControlConnection.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

procedure TRelayControlConnection.DoInvitation(
  const AInvitation: TRelaySessionInvitation);
begin
  if Assigned(FOnInvitation) then
    FOnInvitation(Self, AInvitation);
end;

procedure TRelayControlConnection.DoStateChanged(AConnected: Boolean);
begin
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, AConnected);
end;

function TRelayControlConnection.JoinRelay(const AHost: string; APort: Word;
  const ALocalDeviceID: string): Boolean;
var
  Header: TRelayMessageHeader;
  Payload: TBytes;
  Response: TRelayResponse;
  JoinDeviceIDHint: string;
begin
  Result := False;
  Disconnect;

  FRemoteHost := Trim(AHost);
  FRemotePort := APort;
  FLocalDeviceID := Trim(ALocalDeviceID);

  try
    FClient.Host := FRemoteHost;
    FClient.Port := FRemotePort;
    ConfigureTCPClientSecurity(FClient, FConnectionOptions);
    FClient.Connect;

    if FConnectionOptions.UseTLS then
      JoinDeviceIDHint := ''
    else
      JoinDeviceIDHint := FLocalDeviceID;

    TRelayProtocol.WriteFrame(FClient, rmtJoinRelayRequest,
      TRelayProtocol.BuildJoinRelayRequest(JoinDeviceIDHint));

    if not TRelayProtocol.ReadFrame(FClient, Header, Payload) then
      Exit(False);
    if Header.MessageType <> Ord(rmtResponse) then
      Exit(False);
    if not TRelayProtocol.TryParseResponse(Payload, Response) then
      Exit(False);
    if Response.Code <> Ord(rrcSuccess) then
    begin
      DoLog('Relay join failed: ' + Response.MessageText);
      Exit(False);
    end;

    FConnected := True;
    FRunning := True;
    DoStateChanged(True);

    FReceiveThread := TThread.CreateAnonymousThread(
      procedure
      begin
        ReceiveLoop;
      end);
    FReceiveThread.FreeOnTerminate := False;
    FReceiveThread.Start;
    Result := True;
  except
    on E: Exception do
    begin
      DoLog('Relay control connect failed: ' +
        DescribeTCPClientSecurityError(FClient, E.Message));
      Disconnect;
      Result := False;
    end;
  end;
end;

procedure TRelayControlConnection.Disconnect;
begin
  FRunning := False;

  if Assigned(FReceiveThread) then
  begin
    FReceiveThread.Terminate;
    try
      FClient.Disconnect;
    except
    end;
    FReceiveThread.WaitFor;
    FreeAndNil(FReceiveThread);
  end
  else
  begin
    try
      FClient.Disconnect;
    except
    end;
  end;

  if FConnected then
  begin
    FConnected := False;
    DoStateChanged(False);
  end;
end;

class function TRelayControlConnection.RequestSession(const AHost: string;
  APort: Word; const ADeviceID: string; const AOptions: TRelayConnectionOptions;
  out AInvitation: TRelaySessionInvitation; out AErrorMessage: string): Boolean;
var
  Client: TIdTCPClient;
  Header: TRelayMessageHeader;
  Payload: TBytes;
  Response: TRelayResponse;
begin
  Result := False;
  AInvitation := Default(TRelaySessionInvitation);
  AErrorMessage := '';
  Client := TIdTCPClient.Create(nil);
  try
    try
      Client.ConnectTimeout := 5000;
      Client.ReadTimeout := RELAY_CONTROL_READ_TIMEOUT_MS;
      Client.Host := Trim(AHost);
      Client.Port := APort;
      ConfigureTCPClientSecurity(Client, AOptions);
      Client.Connect;

      TRelayProtocol.WriteFrame(Client, rmtConnectRequest,
        TRelayProtocol.BuildConnectRequest(ADeviceID));

      if not TRelayProtocol.ReadFrame(Client, Header, Payload) then
      begin
        AErrorMessage := 'Relay returned no response for ConnectRequest';
        Exit(False);
      end;

      if Header.MessageType = Ord(rmtSessionInvitation) then
      begin
        if not TRelayProtocol.TryParseSessionInvitation(Payload, AInvitation) then
        begin
          AErrorMessage := 'Relay returned an invalid SessionInvitation payload';
          Exit(False);
        end;

        Exit(True);
      end;

      if (Header.MessageType = Ord(rmtResponse)) and
         TRelayProtocol.TryParseResponse(Payload, Response) then
      begin
        if Response.MessageText <> '' then
          AErrorMessage := Response.MessageText
        else
          AErrorMessage := 'Relay ConnectRequest failed with code ' + IntToStr(Response.Code);
        Exit(False);
      end;

      AErrorMessage := 'Relay returned an unexpected message type ' + IntToStr(Header.MessageType);
    except
      on E: Exception do
      begin
        if AOptions.UseTLS and
           (Pos('could not load ssl library', LowerCase(E.Message)) > 0) then
          AErrorMessage := 'Relay TLS requires OpenSSL libraries: ' + E.Message
        else
          AErrorMessage := DescribeTCPClientSecurityError(Client, E.Message);
        Exit(False);
      end;
    end;
  finally
    try
      Client.Disconnect;
    except
    end;
    Client.Free;
  end;
end;

procedure TRelayControlConnection.ReceiveLoop;
var
  Header: TRelayMessageHeader;
  Payload: TBytes;
  Invitation: TRelaySessionInvitation;
  Response: TRelayResponse;
  LastPingAt: TDateTime;
begin
  LastPingAt := Now;

  while FRunning and FClient.Connected do
  begin
    try
      if MilliSecondsBetween(Now, LastPingAt) >= RELAY_CONTROL_PING_INTERVAL_MS then
      begin
        FLock.Enter;
        try
          TRelayProtocol.WriteFrame(FClient, rmtPing, nil);
        finally
          FLock.Leave;
        end;
        LastPingAt := Now;
      end;

      FClient.IOHandler.CheckForDataOnSource(100);
      if FClient.IOHandler.InputBuffer.Size < 12 then
      begin
        Sleep(10);
        Continue;
      end;

      if not TRelayProtocol.ReadFrame(FClient, Header, Payload) then
        Continue;

      case Header.MessageType of
        Ord(rmtPing):
          begin
            FLock.Enter;
            try
              TRelayProtocol.WriteFrame(FClient, rmtPong, nil);
            finally
              FLock.Leave;
            end;
          end;
        Ord(rmtPong):
          LastPingAt := Now;
        Ord(rmtSessionInvitation):
          begin
            if TRelayProtocol.TryParseSessionInvitation(Payload, Invitation) then
              DoInvitation(Invitation)
            else
              DoLog('Relay invitation parse failed');
          end;
        Ord(rmtResponse):
          begin
            if TRelayProtocol.TryParseResponse(Payload, Response) then
              DoLog('Relay control response: ' + Response.MessageText)
            else
              DoLog('Relay control response parse failed');
          end;
        Ord(rmtRelayFull):
          DoLog('Relay reported full');
      else
        DoLog('Relay control received unexpected message type ' +
          IntToStr(Header.MessageType));
      end;
    except
      on E: EIdReadTimeout do
        Continue;
      on E: Exception do
      begin
        DoLog('Relay control receive failed: ' + E.Message);
        Break;
      end;
    end;
  end;

  if FConnected then
  begin
    FConnected := False;
    DoStateChanged(False);
  end;
end;

constructor TRelaySessionConnection.Create;
begin
  inherited Create;
  FClient := TIdTCPClient.Create(nil);
  FClient.ConnectTimeout := 5000;
  FClient.ReadTimeout := 500;
  FLock := TCriticalSection.Create;
end;

destructor TRelaySessionConnection.Destroy;
begin
  Disconnect;
  FreeAndNil(FLock);
  FreeAndNil(FClient);
  inherited;
end;

procedure TRelaySessionConnection.DoLog(const AMsg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, AMsg);
end;

procedure TRelaySessionConnection.DoStateChanged(AConnected: Boolean);
begin
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self, AConnected);
end;

function TRelaySessionConnection.Connect(const AHost: string; APort: Word;
  const ASessionKey: string): Boolean;
var
  Header: TRelayMessageHeader;
  Payload: TBytes;
  Response: TRelayResponse;
begin
  Result := False;
  Disconnect;

  FRemoteHost := AHost;
  FRemotePort := APort;
  FSessionKey := ASessionKey;

  try
    FClient.Host := AHost;
    FClient.Port := APort;
    ConfigureTCPClientSecurity(FClient, FConnectionOptions);
    FClient.Connect;
    TRelayProtocol.WriteFrame(FClient, rmtJoinSessionRequest,
      TRelayProtocol.BuildJoinSessionRequest(ASessionKey));

    if not TRelayProtocol.ReadFrame(FClient, Header, Payload) then
      Exit(False);
    if Header.MessageType <> Ord(rmtResponse) then
      Exit(False);
    if not TRelayProtocol.TryParseResponse(Payload, Response) then
      Exit(False);
    if Response.Code <> Ord(rrcSuccess) then
    begin
      DoLog('Relay join session failed: ' + Response.MessageText);
      Exit(False);
    end;

    FConnected := True;
    FRunning := True;
    DoStateChanged(True);

    FReceiveThread := TThread.CreateAnonymousThread(
      procedure
      begin
        ReceiveLoop;
      end);
    FReceiveThread.FreeOnTerminate := False;
    FReceiveThread.Start;
    Result := True;
  except
    on E: Exception do
    begin
      DoLog('Relay session connect failed: ' +
        DescribeTCPClientSecurityError(FClient, E.Message));
      Disconnect;
      Result := False;
    end;
  end;
end;

procedure TRelaySessionConnection.Disconnect;
begin
  FRunning := False;

  if Assigned(FReceiveThread) then
  begin
    FReceiveThread.Terminate;
    try
      FClient.Disconnect;
    except
    end;
    FReceiveThread.WaitFor;
    FreeAndNil(FReceiveThread);
  end
  else
  begin
    try
      FClient.Disconnect;
    except
    end;
  end;

  if FConnected then
  begin
    FConnected := False;
    DoStateChanged(False);
  end;
end;

procedure TRelaySessionConnection.ReceiveLoop;
var
  Available: Integer;
  Buffer: TIdBytes;
begin
  while FRunning and FClient.Connected do
  begin
    try
      FClient.IOHandler.CheckForDataOnSource(100);
      Available := FClient.IOHandler.InputBuffer.Size;
      if Available > 0 then
      begin
        SetLength(Buffer, Available);
        FClient.IOHandler.ReadBytes(Buffer, Available, False);
        if Assigned(FOnDataReceived) then
          FOnDataReceived(Self, TBytes(Buffer));
      end
      else
        Sleep(10);
    except
      on E: EIdReadTimeout do
        Continue;
      on E: Exception do
      begin
        DoLog('Relay session receive failed: ' + E.Message);
        Break;
      end;
    end;
  end;

  if FConnected then
  begin
    FConnected := False;
    DoStateChanged(False);
  end;
end;

function TRelaySessionConnection.Send(const AData: TBytes): Boolean;
begin
  Result := False;
  if not FConnected then
    Exit;

  FLock.Enter;
  try
    try
      FClient.IOHandler.Write(TIdBytes(AData), Length(AData));
      Result := True;
    except
      on E: Exception do
        DoLog('Relay session send failed: ' + E.Message);
    end;
  finally
    FLock.Leave;
  end;
end;

end.
