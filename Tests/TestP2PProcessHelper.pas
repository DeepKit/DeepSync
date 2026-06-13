unit TestP2PProcessHelper;

interface

const
  P2P_HELPER_MODE = '--p2p-helper';

function TryRunP2PHelperMode: Boolean;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.DateUtils, System.IOUtils,
  uP2PConnection, uP2PSignalingRuntime;

const
  HELPER_TIMEOUT_MS = 15000;

function NormalizeSignalCandidatesToLoopback(const ASignalJSON: string): string;
var
  JSON: TJSONObject;
  Candidates: TJSONArray;
  Candidate: TJSONObject;
  I: Integer;
begin
  Result := ASignalJSON;
  JSON := TJSONObject.ParseJSONValue(ASignalJSON) as TJSONObject;
  if JSON = nil then
    Exit;
  try
    Candidates := JSON.GetValue<TJSONArray>('candidates');
    if Candidates <> nil then
    begin
      for I := 0 to Candidates.Count - 1 do
      begin
        Candidate := Candidates.Items[I] as TJSONObject;
        if Candidate <> nil then
        begin
          Candidate.RemovePair('ip').Free;
          Candidate.AddPair('ip', '127.0.0.1');
        end;
      end;
    end;
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
end;

procedure AppendLog(const ALogPath, AMsg: string);
begin
  if Trim(ALogPath) = '' then
    Exit;

  TFile.AppendAllText(ALogPath,
    FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + AMsg + sLineBreak,
    TEncoding.UTF8);
end;

type
  TP2PHelperRunner = class
  private
    FBaseURL: string;
    FLocalID: string;
    FRemoteID: string;
    FExpectedPayload: string;
    FAckPayload: string;
    FLogPath: string;
    FClient: TSignalingClient;
    FP2P: TP2PConnection;
    FReceivedFlag: Boolean;
    FReceivedPayload: string;
    FAckSent: Boolean;
    procedure Log(const AMsg: string);
    procedure HandleData(Sender: TObject; Data: TBytes);
    procedure HandleSignal(AFromID, AMessage: string);
  public
    constructor Create(const ABaseURL, ALocalID, ARemoteID, AExpectedPayload,
      AAckPayload, ALogPath: string);
    destructor Destroy; override;
    procedure Run;
  end;

constructor TP2PHelperRunner.Create(const ABaseURL, ALocalID, ARemoteID,
  AExpectedPayload, AAckPayload, ALogPath: string);
begin
  inherited Create;
  FBaseURL := ABaseURL;
  FLocalID := ALocalID;
  FRemoteID := ARemoteID;
  FExpectedPayload := AExpectedPayload;
  FAckPayload := AAckPayload;
  FLogPath := ALogPath;
  FClient := TSignalingClient.Create(FBaseURL, FLocalID);
  FP2P := TP2PConnection.Create(FLocalID);
  FP2P.UseStun := False;
  FP2P.OnDataReceived := HandleData;
  FClient.OnMessage :=
    procedure(AFromID, AMessage: string)
    begin
      HandleSignal(AFromID, AMessage);
    end;
end;

destructor TP2PHelperRunner.Destroy;
begin
  FreeAndNil(FP2P);
  FreeAndNil(FClient);
  inherited;
end;

procedure TP2PHelperRunner.Log(const AMsg: string);
begin
  AppendLog(FLogPath, AMsg);
end;

procedure TP2PHelperRunner.HandleData(Sender: TObject; Data: TBytes);
begin
  FReceivedPayload := TEncoding.UTF8.GetString(Data);
  FReceivedFlag := True;
  Log('received payload: ' + FReceivedPayload);
end;

procedure TP2PHelperRunner.HandleSignal(AFromID, AMessage: string);
var
  SignalType: string;
  Payload: string;
  Answer: string;
begin
  Log('signal from ' + AFromID);
  if (FRemoteID <> '') and (not SameText(FRemoteID, AFromID)) then
    Exit;

  if not TP2PSignalingRuntime.NormalizeSignalMessage(AMessage, SignalType, Payload) then
    Exit;

  FP2P.Connect(AFromID);

  if SignalType = 'offer' then
  begin
    Answer := FP2P.CreateAnswer(NormalizeSignalCandidatesToLoopback(Payload));
    if Answer = '' then
      raise Exception.Create('helper failed to create answer');
    FClient.SendSignal(AFromID, NormalizeSignalCandidatesToLoopback(Answer));
    Log('answer sent to ' + AFromID);
  end
  else if SignalType = 'answer' then
    FP2P.ProcessAnswer(NormalizeSignalCandidatesToLoopback(Payload))
  else if SignalType = 'candidate' then
    FP2P.AddRemoteCandidate(Payload)
  else if SignalType = 'bye' then
    FP2P.Disconnect;
end;

procedure TP2PHelperRunner.Run;
var
  StartTime: TDateTime;
begin
  Log('helper starting: ' + FLocalID + ' -> ' + FRemoteID);
  FReceivedFlag := False;
  FReceivedPayload := '';
  FAckSent := False;

  FClient.RegisterPresence;
  Log('presence registered');

  StartTime := Now;
  while MilliSecondsBetween(Now, StartTime) < HELPER_TIMEOUT_MS do
  begin
    CheckSynchronize(10);
    FClient.Poll;

    if FReceivedFlag and not FAckSent then
    begin
      if FReceivedPayload <> FExpectedPayload then
        raise Exception.CreateFmt('unexpected payload: %s', [FReceivedPayload]);

      if not FP2P.Connected then
        raise Exception.Create('helper received payload before connection was established');

      if FAckPayload <> '' then
      begin
        if not FP2P.Send(TEncoding.UTF8.GetBytes(FAckPayload)) then
          raise Exception.Create('helper failed to send ack payload');
        Log('ack sent');
      end;

      FAckSent := True;
      Break;
    end;

    Sleep(20);
  end;

  if not FAckSent then
    raise Exception.Create('helper timed out waiting for caller payload');

  Sleep(100);
  Log('helper finished successfully');
end;

function TryRunP2PHelperMode: Boolean;
var
  Runner: TP2PHelperRunner;
  LogPath: string;
begin
  Result := SameText(ParamStr(1), P2P_HELPER_MODE);
  if not Result then
    Exit;

  try
    if ParamCount < 6 then
      raise Exception.Create('P2P helper requires arguments: baseURL localID remoteID expectedPayload ackPayload logPath');

    if ParamCount >= 7 then
      LogPath := ParamStr(7)
    else
      LogPath := '';

    Runner := TP2PHelperRunner.Create(
      ParamStr(2),
      ParamStr(3),
      ParamStr(4),
      ParamStr(5),
      ParamStr(6),
      LogPath
    );
    try
      Runner.Run;
    finally
      Runner.Free;
    end;
    System.ExitCode := 0;
  except
    on E: Exception do
    begin
      System.Writeln('P2P helper failed: ' + E.Message);
      System.ExitCode := 1;
    end;
  end;
end;

end.
