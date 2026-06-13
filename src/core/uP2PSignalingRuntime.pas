unit uP2PSignalingRuntime;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.DateUtils,
  System.JSON,
  uP2PConnection;

type
  TP2PSignalingRuntime = class
  private
    FLock: TCriticalSection;
    FLocalID: string;
    FServerURL: string;
    FSignalPollInterval: Integer;
    FRegisterInterval: Integer;
    FSignalingClient: TSignalingClient;
    FSignalPollThread: TThread;
    FStopSignalPolling: Boolean;
    FLastPresenceRegister: TDateTime;
    FOnMessage: TProc<string, string>;
    FOnLog: TProc<string>;
    function GetConfigured: Boolean;
    function GetIsPolling: Boolean;
    procedure SetOnMessage(const Value: TProc<string, string>);
    procedure DoLog(const AMsg: string);
  public
    constructor Create;
    destructor Destroy; override;

    procedure Configure(const ALocalID, AServerURL: string);
    function EnsureClient: Boolean;
    function SendSignal(const AToID, AMessage: string; out AErrorMessage: string): Boolean;
    procedure RegisterPresence;
    procedure StartPolling;
    procedure StopPolling;

    class function NormalizeSignalMessage(const AMessage: string;
      out ASignalType, APayload: string): Boolean; static;

    property Configured: Boolean read GetConfigured;
    property IsPolling: Boolean read GetIsPolling;
    property LocalID: string read FLocalID;
    property ServerURL: string read FServerURL;
    property SignalPollInterval: Integer read FSignalPollInterval write FSignalPollInterval;
    property RegisterInterval: Integer read FRegisterInterval write FRegisterInterval;
    property OnMessage: TProc<string, string> read FOnMessage write SetOnMessage;
    property OnLog: TProc<string> read FOnLog write FOnLog;
  end;

const
  DEFAULT_SIGNAL_POLL_INTERVAL_MS = 500;
  DEFAULT_SIGNAL_REGISTER_INTERVAL_MS = 30000;
  SIGNAL_POLL_MAX_BATCH = 16;

implementation

constructor TP2PSignalingRuntime.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSignalPollInterval := DEFAULT_SIGNAL_POLL_INTERVAL_MS;
  FRegisterInterval := DEFAULT_SIGNAL_REGISTER_INTERVAL_MS;
end;

destructor TP2PSignalingRuntime.Destroy;
begin
  StopPolling;
  FLock.Enter;
  try
    FreeAndNil(FSignalingClient);
  finally
    FLock.Leave;
  end;
  FreeAndNil(FLock);
  inherited;
end;

procedure TP2PSignalingRuntime.DoLog(const AMsg: string);
var
  LogProc: TProc<string>;
begin
  LogProc := FOnLog;
  if Assigned(LogProc) then
    LogProc(AMsg);
end;

procedure TP2PSignalingRuntime.Configure(const ALocalID, AServerURL: string);
var
  NewLocalID: string;
  NewServerURL: string;
  NeedsReset: Boolean;
begin
  NewLocalID := Trim(ALocalID);
  NewServerURL := Trim(AServerURL);

  FLock.Enter;
  try
    NeedsReset := (FLocalID <> NewLocalID) or (FServerURL <> NewServerURL);
  finally
    FLock.Leave;
  end;

  if not NeedsReset then
    Exit;

  StopPolling;

  FLock.Enter;
  try
    FLocalID := NewLocalID;
    FServerURL := NewServerURL;
    FreeAndNil(FSignalingClient);
    FLastPresenceRegister := 0;
  finally
    FLock.Leave;
  end;
end;

function TP2PSignalingRuntime.GetConfigured: Boolean;
begin
  FLock.Enter;
  try
    Result := (Trim(FLocalID) <> '') and (Trim(FServerURL) <> '');
  finally
    FLock.Leave;
  end;
end;

function TP2PSignalingRuntime.GetIsPolling: Boolean;
begin
  Result := Assigned(FSignalPollThread);
end;

procedure TP2PSignalingRuntime.SetOnMessage(const Value: TProc<string, string>);
begin
  FLock.Enter;
  try
    FOnMessage := Value;
    if Assigned(FSignalingClient) then
      FSignalingClient.OnMessage := Value;
  finally
    FLock.Leave;
  end;
end;

function TP2PSignalingRuntime.EnsureClient: Boolean;
begin
  Result := False;

  FLock.Enter;
  try
    if (Trim(FLocalID) = '') or (Trim(FServerURL) = '') then
      Exit;

    if not Assigned(FSignalingClient) then
    begin
      FSignalingClient := TSignalingClient.Create(FServerURL, FLocalID);
      FSignalingClient.OnMessage := FOnMessage;
      FLastPresenceRegister := 0;
    end;

    Result := Assigned(FSignalingClient);
  finally
    FLock.Leave;
  end;
end;

function TP2PSignalingRuntime.SendSignal(const AToID, AMessage: string;
  out AErrorMessage: string): Boolean;
var
  Client: TSignalingClient;
begin
  Result := False;
  AErrorMessage := '';

  if not EnsureClient then
  begin
    AErrorMessage := 'WebRTC signaling client initialization failed';
    Exit;
  end;

  Client := nil;
  FLock.Enter;
  try
    Client := FSignalingClient;
  finally
    FLock.Leave;
  end;

  if not Assigned(Client) then
  begin
    AErrorMessage := 'WebRTC signaling client is unavailable';
    Exit;
  end;

  try
    Client.SendSignal(AToID, AMessage);
    Result := True;
  except
    on E: Exception do
      AErrorMessage := E.Message;
  end;
end;

procedure TP2PSignalingRuntime.RegisterPresence;
var
  Client: TSignalingClient;
begin
  Client := nil;

  FLock.Enter;
  try
    Client := FSignalingClient;
  finally
    FLock.Leave;
  end;

  if not Assigned(Client) then
    Exit;

  try
    Client.RegisterPresence;
    FLock.Enter;
    try
      FLastPresenceRegister := Now;
    finally
      FLock.Leave;
    end;
  except
    on E: Exception do
      DoLog('WebRTC signaling register failed: ' + E.Message);
  end;
end;

procedure TP2PSignalingRuntime.StartPolling;
begin
  if Assigned(FSignalPollThread) then
    Exit;
  if not EnsureClient then
    Exit;

  FStopSignalPolling := False;
  RegisterPresence;

  FSignalPollThread := TThread.CreateAnonymousThread(
    procedure
    var
      Client: TSignalingClient;
      LastRegister: TDateTime;
      PollInterval: Integer;
      RegisterInterval: Integer;
      BatchCount: Integer;
    begin
      while not FStopSignalPolling do
      begin
        Client := nil;
        PollInterval := DEFAULT_SIGNAL_POLL_INTERVAL_MS;
        RegisterInterval := DEFAULT_SIGNAL_REGISTER_INTERVAL_MS;

        FLock.Enter;
        try
          Client := FSignalingClient;
          LastRegister := FLastPresenceRegister;
          if FSignalPollInterval > 0 then
            PollInterval := FSignalPollInterval;
          if FRegisterInterval > 0 then
            RegisterInterval := FRegisterInterval;
        finally
          FLock.Leave;
        end;

        if Assigned(Client) then
        begin
          if MilliSecondsBetween(Now, LastRegister) >= RegisterInterval then
            RegisterPresence;

          try
            BatchCount := 0;
            while (BatchCount < SIGNAL_POLL_MAX_BATCH) and Client.PollOnce do
              Inc(BatchCount);
          except
            on E: Exception do
              DoLog('WebRTC signaling poll failed: ' + E.Message);
          end;
        end;

        TThread.Sleep(PollInterval);
      end;
    end);
  FSignalPollThread.FreeOnTerminate := False;
  FSignalPollThread.Start;
end;

procedure TP2PSignalingRuntime.StopPolling;
begin
  if Assigned(FSignalPollThread) then
  begin
    FStopSignalPolling := True;
    FSignalPollThread.Terminate;
    FSignalPollThread.WaitFor;
    FreeAndNil(FSignalPollThread);
  end;
end;

class function TP2PSignalingRuntime.NormalizeSignalMessage(const AMessage: string;
  out ASignalType, APayload: string): Boolean;
var
  MsgText: string;
  JSON: TJSONObject;
  ColonPos: Integer;
begin
  Result := False;
  ASignalType := '';
  APayload := '';

  MsgText := Trim(AMessage);
  if MsgText = '' then
    Exit;

  if MsgText[1] = '{' then
  begin
    JSON := TJSONObject.ParseJSONValue(MsgText) as TJSONObject;
    if JSON <> nil then
    try
      ASignalType := LowerCase(JSON.GetValue<string>('type', ''));
      APayload := MsgText;
      Result := (ASignalType = 'offer') or (ASignalType = 'answer') or
        (ASignalType = 'candidate') or (ASignalType = 'bye');
    finally
      JSON.Free;
    end;
    Exit;
  end;

  ColonPos := Pos(':', MsgText);
  if ColonPos <= 0 then
    Exit;

  ASignalType := LowerCase(Copy(MsgText, 1, ColonPos - 1));
  APayload := Copy(MsgText, ColonPos + 1, MaxInt);
  Result := (ASignalType = 'offer') or (ASignalType = 'answer') or
    (ASignalType = 'candidate') or (ASignalType = 'bye');
end;

end.
