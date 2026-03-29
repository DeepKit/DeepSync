unit TestRelayAcceptanceHelper;

interface

const
  RELAY_ACCEPTANCE_MODE = '--relay-acceptance';

function TryRunRelayAcceptanceMode: Boolean;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.DateUtils, uSyncthingRelayProtocol;

const
  ENV_RELAY_URL = 'OMNISYNC_RELAY_URL';
  ENV_RELAY_TARGET_DEVICE_ID = 'OMNISYNC_RELAY_TARGET_DEVICE_ID';
  ENV_RELAY_CERT_FILE = 'OMNISYNC_RELAY_CERT_FILE';
  ENV_RELAY_KEY_FILE = 'OMNISYNC_RELAY_KEY_FILE';
  ENV_RELAY_CONFIG_PATH = 'OMNISYNC_RELAY_CONFIG_PATH';
  ENV_RELAY_TIMEOUT_MS = 'OMNISYNC_RELAY_TIMEOUT_MS';
  ENV_RELAY_LOG_PATH = 'OMNISYNC_RELAY_LOG_PATH';
  ENV_RELAY_LOCAL_DEVICE_ID = 'OMNISYNC_RELAY_LOCAL_DEVICE_ID';
  ENV_RELAY_PAYLOAD = 'OMNISYNC_RELAY_PAYLOAD';
  ENV_RELAY_ACK_PAYLOAD = 'OMNISYNC_RELAY_ACK_PAYLOAD';

  DEFAULT_RELAY_ACCEPTANCE_TIMEOUT_MS = 60000;
  DEFAULT_RELAY_PAYLOAD = 'relay-acceptance-ping';
  DEFAULT_RELAY_ACK_PAYLOAD = 'relay-acceptance-pong';

type
  TRelayAcceptanceRole = (rarListener, rarRequester);

  TRelayAcceptanceRunner = class
  private
    FRole: TRelayAcceptanceRole;
    FRelayURL: string;
    FTargetDeviceID: string;
    FLocalDeviceID: string;
    FExplicitCertFile: string;
    FExplicitKeyFile: string;
    FConfigPath: string;
    FLogPath: string;
    FPayload: string;
    FAckPayload: string;
    FTimeoutMs: Integer;
    FRelayInfo: TRelayURLInfo;
    FConnectionOptions: TRelayConnectionOptions;
    FControlConnection: TRelayControlConnection;
    FSessionConnection: TRelaySessionConnection;
    FLock: TCriticalSection;
    FInvitationReceived: Boolean;
    FInvitation: TRelaySessionInvitation;
    FSessionConnected: Boolean;
    FReceivedFlag: Boolean;
    FReceivedPayload: string;
    procedure Require(const ACondition: Boolean; const AMsg: string);
    procedure PrintUsage;
    procedure AppendLogLine(const AMsg: string);
    procedure Log(const AMsg: string);
    function GetRequiredEnv(const AName: string): string;
    function GetOptionalEnv(const AName, ADefault: string): string;
    procedure LoadConfiguration;
    function ParseRole(const ARawRole: string): TRelayAcceptanceRole;
    function ResolveClientCertFiles(out ACertFile, AKeyFile: string): Boolean;
    procedure ResolveConnectionOptions;
    procedure WaitForCondition(const ACondition: TFunc<Boolean>;
      const AFailMessage: string);
    function IsInvitationReceived: Boolean;
    function IsSessionConnected: Boolean;
    function IsPayloadReceived: Boolean;
    function GetInvitation: TRelaySessionInvitation;
    function GetReceivedPayload: string;
    procedure HandleControlLog(Sender: TObject; const Msg: string);
    procedure HandleControlState(Sender: TObject; Connected: Boolean);
    procedure HandleInvitation(Sender: TObject; const Invitation: TRelaySessionInvitation);
    procedure HandleSessionLog(Sender: TObject; const Msg: string);
    procedure HandleSessionState(Sender: TObject; Connected: Boolean);
    procedure HandleSessionData(Sender: TObject; Data: TBytes);
    procedure RunListener;
    procedure RunRequester;
  public
    constructor Create(const ARawRole: string);
    destructor Destroy; override;
    procedure Run;
  end;

constructor TRelayAcceptanceRunner.Create(const ARawRole: string);
begin
  inherited Create;
  FRole := ParseRole(ARawRole);
  FLock := TCriticalSection.Create;
end;

destructor TRelayAcceptanceRunner.Destroy;
begin
  FreeAndNil(FSessionConnection);
  FreeAndNil(FControlConnection);
  FreeAndNil(FLock);
  inherited;
end;

procedure TRelayAcceptanceRunner.Require(const ACondition: Boolean; const AMsg: string);
begin
  if not ACondition then
    raise Exception.Create(AMsg);
end;

procedure TRelayAcceptanceRunner.PrintUsage;
begin
  System.Writeln('Usage: OmniSyncTests.exe --relay-acceptance listener|requester');
  System.Writeln('Required env:');
  System.Writeln('  ' + ENV_RELAY_URL + '=relay://host:port/?id=...');
  System.Writeln('Requester also requires:');
  System.Writeln('  ' + ENV_RELAY_TARGET_DEVICE_ID + '=TARGET_DEVICE_ID');
  System.Writeln('Optional env:');
  System.Writeln('  ' + ENV_RELAY_CERT_FILE + '=path\cert.pem');
  System.Writeln('  ' + ENV_RELAY_KEY_FILE + '=path\key.pem');
  System.Writeln('  ' + ENV_RELAY_CONFIG_PATH + '=path\syncthing-config or path\config.xml');
  System.Writeln('  ' + ENV_RELAY_TIMEOUT_MS + '=60000');
  System.Writeln('  ' + ENV_RELAY_LOG_PATH + '=path\relay_acceptance.log');
  System.Writeln('  ' + ENV_RELAY_LOCAL_DEVICE_ID + '=optional listener device id hint for insecure relay');
  System.Writeln('  ' + ENV_RELAY_PAYLOAD + '=' + DEFAULT_RELAY_PAYLOAD);
  System.Writeln('  ' + ENV_RELAY_ACK_PAYLOAD + '=' + DEFAULT_RELAY_ACK_PAYLOAD);
end;

procedure TRelayAcceptanceRunner.AppendLogLine(const AMsg: string);
var
  LogDir: string;
begin
  if Trim(FLogPath) = '' then
    Exit;

  LogDir := TPath.GetDirectoryName(FLogPath);
  if LogDir <> '' then
    ForceDirectories(LogDir);

  TFile.AppendAllText(FLogPath,
    FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + AMsg + sLineBreak,
    TEncoding.UTF8);
end;

procedure TRelayAcceptanceRunner.Log(const AMsg: string);
begin
  System.Writeln(AMsg);
  AppendLogLine(AMsg);
end;

function TRelayAcceptanceRunner.GetRequiredEnv(const AName: string): string;
begin
  Result := Trim(GetEnvironmentVariable(AName));
  if Result = '' then
    raise Exception.CreateFmt('Missing required environment variable: %s', [AName]);
end;

function TRelayAcceptanceRunner.GetOptionalEnv(const AName, ADefault: string): string;
begin
  Result := Trim(GetEnvironmentVariable(AName));
  if Result = '' then
    Result := ADefault;
end;

procedure TRelayAcceptanceRunner.LoadConfiguration;
var
  TimeoutText: string;
begin
  FRelayURL := GetRequiredEnv(ENV_RELAY_URL);
  FTargetDeviceID := Trim(GetEnvironmentVariable(ENV_RELAY_TARGET_DEVICE_ID));
  FLocalDeviceID := Trim(GetEnvironmentVariable(ENV_RELAY_LOCAL_DEVICE_ID));
  FExplicitCertFile := Trim(GetEnvironmentVariable(ENV_RELAY_CERT_FILE));
  FExplicitKeyFile := Trim(GetEnvironmentVariable(ENV_RELAY_KEY_FILE));
  FConfigPath := Trim(GetEnvironmentVariable(ENV_RELAY_CONFIG_PATH));
  FLogPath := Trim(GetEnvironmentVariable(ENV_RELAY_LOG_PATH));
  FPayload := GetOptionalEnv(ENV_RELAY_PAYLOAD, DEFAULT_RELAY_PAYLOAD);
  FAckPayload := GetOptionalEnv(ENV_RELAY_ACK_PAYLOAD, DEFAULT_RELAY_ACK_PAYLOAD);

  TimeoutText := GetOptionalEnv(ENV_RELAY_TIMEOUT_MS,
    IntToStr(DEFAULT_RELAY_ACCEPTANCE_TIMEOUT_MS));
  Require(TryStrToInt(TimeoutText, FTimeoutMs) and (FTimeoutMs > 0),
    'Invalid relay acceptance timeout: ' + TimeoutText);

  if not TRelayProtocol.TryParseRelayURL(FRelayURL, FRelayInfo) then
    raise Exception.Create('Invalid relay URL: ' + FRelayURL);

  if FRole = rarRequester then
    Require(FTargetDeviceID <> '',
      'Requester mode requires ' + ENV_RELAY_TARGET_DEVICE_ID);

  Log(Format('Relay URL parsed: host=%s port=%d tls=%s relay-id=%s',
    [FRelayInfo.Host, FRelayInfo.Port, BoolToStr(FRelayInfo.UseTLS, True),
     TRelayProtocol.NormalizeRelayID(FRelayInfo.RelayID)]));
  if Trim(FRelayInfo.Token) <> '' then
    Log('Relay token present in URL');
  if FConfigPath <> '' then
    Log('Relay config path hint: ' + FConfigPath);
  if FLocalDeviceID <> '' then
    Log('Local device id hint: ' + FLocalDeviceID);
end;

function TRelayAcceptanceRunner.ParseRole(const ARawRole: string): TRelayAcceptanceRole;
begin
  if SameText(Trim(ARawRole), 'listener') or SameText(Trim(ARawRole), 'listen') then
    Exit(rarListener);
  if SameText(Trim(ARawRole), 'requester') or SameText(Trim(ARawRole), 'request') then
    Exit(rarRequester);
  raise Exception.Create('Relay acceptance role must be listener or requester');
end;

function TRelayAcceptanceRunner.ResolveClientCertFiles(out ACertFile,
  AKeyFile: string): Boolean;
var
  CandidateDirs: TStringList;
  CandidateDir: string;
  HomePath: string;
  NormalizedDir: string;
  procedure AddCandidateDir(const ADir: string);
  begin
    NormalizedDir := Trim(ADir);
    if NormalizedDir = '' then
      Exit;
    if SameText(ExtractFileName(NormalizedDir), 'config.xml') then
      NormalizedDir := ExtractFileDir(NormalizedDir);
    if NormalizedDir = '' then
      Exit;
    if CandidateDirs.IndexOf(NormalizedDir) >= 0 then
      Exit;
    CandidateDirs.Add(NormalizedDir);
    Log('Relay cert discovery candidate: ' + NormalizedDir);
  end;
begin
  ACertFile := '';
  AKeyFile := '';

  if (FExplicitCertFile <> '') or (FExplicitKeyFile <> '') then
  begin
    Require((FExplicitCertFile <> '') and (FExplicitKeyFile <> ''),
      'Both ' + ENV_RELAY_CERT_FILE + ' and ' + ENV_RELAY_KEY_FILE + ' are required together');
    Require(TFile.Exists(FExplicitCertFile),
      'Relay client cert file not found: ' + FExplicitCertFile);
    Require(TFile.Exists(FExplicitKeyFile),
      'Relay client key file not found: ' + FExplicitKeyFile);
    ACertFile := FExplicitCertFile;
    AKeyFile := FExplicitKeyFile;
    Exit(True);
  end;

  HomePath := TPath.GetHomePath;
  CandidateDirs := TStringList.Create;
  try
    CandidateDirs.CaseSensitive := False;
    CandidateDirs.Sorted := False;
    AddCandidateDir(FConfigPath);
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

procedure TRelayAcceptanceRunner.ResolveConnectionOptions;
begin
  FConnectionOptions := Default(TRelayConnectionOptions);
  FConnectionOptions.UseTLS := FRelayInfo.UseTLS;
  FConnectionOptions.ServerName := Trim(FRelayInfo.Host);
  FConnectionOptions.ExpectedRelayID := Trim(FRelayInfo.RelayID);
  FConnectionOptions.VerifyPeer := FConnectionOptions.UseTLS and
    (FConnectionOptions.ExpectedRelayID <> '');

  if not FConnectionOptions.UseTLS then
  begin
    Log('Relay TLS disabled by URL semantics');
    Exit;
  end;

  Require(FConnectionOptions.ExpectedRelayID <> '',
    'Relay TLS acceptance requires ?id= relay device id');
  Require(ResolveClientCertFiles(FConnectionOptions.ClientCertFile,
    FConnectionOptions.ClientKeyFile),
    'Relay client certificate not found (cert.pem/key.pem)');

  Log('Relay client cert resolved: ' + FConnectionOptions.ClientCertFile);
  Log('Relay client key resolved: ' + FConnectionOptions.ClientKeyFile);
  Log('Relay TLS verify configured with SNI=' + FConnectionOptions.ServerName +
    ' relay-id=' + TRelayProtocol.NormalizeRelayID(FConnectionOptions.ExpectedRelayID));
end;

procedure TRelayAcceptanceRunner.WaitForCondition(const ACondition: TFunc<Boolean>;
  const AFailMessage: string);
var
  StartedAt: TDateTime;
begin
  StartedAt := Now;
  while MilliSecondsBetween(Now, StartedAt) < FTimeoutMs do
  begin
    CheckSynchronize(10);
    if ACondition() then
      Exit;
    Sleep(20);
  end;
  raise Exception.Create(AFailMessage);
end;

function TRelayAcceptanceRunner.IsInvitationReceived: Boolean;
begin
  FLock.Enter;
  try
    Result := FInvitationReceived;
  finally
    FLock.Leave;
  end;
end;

function TRelayAcceptanceRunner.IsSessionConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FSessionConnected;
  finally
    FLock.Leave;
  end;
end;

function TRelayAcceptanceRunner.IsPayloadReceived: Boolean;
begin
  FLock.Enter;
  try
    Result := FReceivedFlag;
  finally
    FLock.Leave;
  end;
end;

function TRelayAcceptanceRunner.GetInvitation: TRelaySessionInvitation;
begin
  FLock.Enter;
  try
    Result := FInvitation;
  finally
    FLock.Leave;
  end;
end;

function TRelayAcceptanceRunner.GetReceivedPayload: string;
begin
  FLock.Enter;
  try
    Result := FReceivedPayload;
  finally
    FLock.Leave;
  end;
end;

procedure TRelayAcceptanceRunner.HandleControlLog(Sender: TObject; const Msg: string);
begin
  Log('[relay-control] ' + Msg);
end;

procedure TRelayAcceptanceRunner.HandleControlState(Sender: TObject; Connected: Boolean);
begin
  Log('[relay-control] connected=' + BoolToStr(Connected, True));
end;

procedure TRelayAcceptanceRunner.HandleInvitation(Sender: TObject;
  const Invitation: TRelaySessionInvitation);
begin
  FLock.Enter;
  try
    FInvitation := Invitation;
    FInvitationReceived := True;
  finally
    FLock.Leave;
  end;

  Log(Format('[relay-control] invitation received: from=%s address=%s port=%d session-key-len=%d',
    [Invitation.FromID, Invitation.Address, Invitation.Port, Length(Invitation.SessionKey)]));
end;

procedure TRelayAcceptanceRunner.HandleSessionLog(Sender: TObject; const Msg: string);
begin
  Log('[relay-session] ' + Msg);
end;

procedure TRelayAcceptanceRunner.HandleSessionState(Sender: TObject; Connected: Boolean);
begin
  FLock.Enter;
  try
    FSessionConnected := Connected;
  finally
    FLock.Leave;
  end;
  Log('[relay-session] connected=' + BoolToStr(Connected, True));
end;

procedure TRelayAcceptanceRunner.HandleSessionData(Sender: TObject; Data: TBytes);
begin
  FLock.Enter;
  try
    FReceivedPayload := TEncoding.UTF8.GetString(Data);
    FReceivedFlag := True;
  finally
    FLock.Leave;
  end;

  Log('[relay-session] payload received: ' + GetReceivedPayload);
end;

procedure TRelayAcceptanceRunner.RunListener;
var
  Invitation: TRelaySessionInvitation;
  InvitationHost: string;
  InvitationPort: Word;
begin
  FControlConnection := TRelayControlConnection.Create;
  FControlConnection.ConnectionOptions := FConnectionOptions;
  FControlConnection.OnLog := HandleControlLog;
  FControlConnection.OnStateChanged := HandleControlState;
  FControlConnection.OnInvitation := HandleInvitation;

  Log('Joining relay control channel as listener');
  Require(FControlConnection.JoinRelay(FRelayInfo.Host, FRelayInfo.Port, FLocalDeviceID),
    'Relay listener join failed');

  WaitForCondition(IsInvitationReceived,
    'Timed out waiting for relay invitation');
  Invitation := GetInvitation;

  InvitationHost := Trim(Invitation.Address);
  if InvitationHost = '' then
  begin
    InvitationHost := FRelayInfo.Host;
    Log('Invitation address empty; falling back to relay control host ' + InvitationHost);
  end;

  InvitationPort := Invitation.Port;
  if InvitationPort = 0 then
  begin
    InvitationPort := FRelayInfo.Port;
    Log('Invitation port empty; falling back to relay control port ' + IntToStr(InvitationPort));
  end;

  FSessionConnection := TRelaySessionConnection.Create;
  FSessionConnection.ConnectionOptions := FConnectionOptions;
  FSessionConnection.OnLog := HandleSessionLog;
  FSessionConnection.OnStateChanged := HandleSessionState;
  FSessionConnection.OnDataReceived := HandleSessionData;

  Log(Format('Joining relay session as listener: %s:%d session-key-len=%d',
    [InvitationHost, InvitationPort, Length(Invitation.SessionKey)]));
  Require(FSessionConnection.Connect(InvitationHost, InvitationPort, Invitation.SessionKey),
    'Relay listener session connect failed');
  WaitForCondition(IsSessionConnected,
    'Timed out waiting for relay session connected state');

  if FPayload <> '' then
  begin
    WaitForCondition(IsPayloadReceived,
      'Timed out waiting for requester payload');
    Require(GetReceivedPayload = FPayload,
      'Unexpected requester payload: ' + GetReceivedPayload);
  end;

  if FAckPayload <> '' then
  begin
    Require(FSessionConnection.Send(TEncoding.UTF8.GetBytes(FAckPayload)),
      'Listener failed to send relay ack payload');
    Log('Relay listener ack payload sent');
  end;

  Sleep(100);
  Log('Relay acceptance listener completed successfully');
end;

procedure TRelayAcceptanceRunner.RunRequester;
var
  Invitation: TRelaySessionInvitation;
  InvitationHost: string;
  InvitationPort: Word;
  ErrorMessage: string;
begin
  Log('Requesting relay session for target device ' + FTargetDeviceID);
  Require(TRelayControlConnection.RequestSession(FRelayInfo.Host, FRelayInfo.Port,
    FTargetDeviceID, FConnectionOptions, Invitation, ErrorMessage),
    'Relay ConnectRequest failed: ' + ErrorMessage);

  Log(Format('Relay invitation received: from=%s address=%s port=%d session-key-len=%d',
    [Invitation.FromID, Invitation.Address, Invitation.Port, Length(Invitation.SessionKey)]));

  InvitationHost := Trim(Invitation.Address);
  if InvitationHost = '' then
  begin
    InvitationHost := FRelayInfo.Host;
    Log('Invitation address empty; falling back to relay control host ' + InvitationHost);
  end;

  InvitationPort := Invitation.Port;
  if InvitationPort = 0 then
  begin
    InvitationPort := FRelayInfo.Port;
    Log('Invitation port empty; falling back to relay control port ' + IntToStr(InvitationPort));
  end;

  FSessionConnection := TRelaySessionConnection.Create;
  FSessionConnection.ConnectionOptions := FConnectionOptions;
  FSessionConnection.OnLog := HandleSessionLog;
  FSessionConnection.OnStateChanged := HandleSessionState;
  FSessionConnection.OnDataReceived := HandleSessionData;

  Log(Format('Joining relay session as requester: %s:%d session-key-len=%d',
    [InvitationHost, InvitationPort, Length(Invitation.SessionKey)]));
  Require(FSessionConnection.Connect(InvitationHost, InvitationPort, Invitation.SessionKey),
    'Relay requester session connect failed');
  WaitForCondition(IsSessionConnected,
    'Timed out waiting for relay session connected state');

  if FPayload <> '' then
  begin
    Require(FSessionConnection.Send(TEncoding.UTF8.GetBytes(FPayload)),
      'Requester failed to send relay payload');
    Log('Relay requester payload sent');
  end;

  if FAckPayload <> '' then
  begin
    WaitForCondition(IsPayloadReceived,
      'Timed out waiting for listener ack payload');
    Require(GetReceivedPayload = FAckPayload,
      'Unexpected relay ack payload: ' + GetReceivedPayload);
  end;

  Sleep(100);
  Log('Relay acceptance requester completed successfully');
end;

procedure TRelayAcceptanceRunner.Run;
begin
  LoadConfiguration;
  ResolveConnectionOptions;

  case FRole of
    rarListener:
      RunListener;
    rarRequester:
      RunRequester;
  end;
end;

function TryRunRelayAcceptanceMode: Boolean;
var
  Role: string;
  Runner: TRelayAcceptanceRunner;
begin
  Result := SameText(ParamStr(1), RELAY_ACCEPTANCE_MODE);
  if not Result then
    Exit;

  Role := Trim(ParamStr(2));
  if SameText(Role, 'help') or SameText(Role, '--help') or SameText(Role, '/?') or
     (Role = '') then
  begin
    Runner := TRelayAcceptanceRunner.Create('listener');
    try
      Runner.PrintUsage;
      System.ExitCode := 0;
    finally
      Runner.Free;
    end;
    Exit;
  end;

  Runner := nil;
  try
    Runner := TRelayAcceptanceRunner.Create(Role);
    Runner.Run;
    System.ExitCode := 0;
  except
    on E: Exception do
    begin
      System.Writeln('Relay acceptance failed: ' + E.Message);
      System.ExitCode := 1;
    end;
  end;
  Runner.Free;
end;

end.
