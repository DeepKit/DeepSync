unit TestScreenShareBridgeProcessHelper;

interface

const
  SCREEN_SHARE_BRIDGE_HELPER_MODE = '--screen-share-bridge-helper';

function TryRunScreenShareBridgeHelperMode: Boolean;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils,
  uSyncthingAPI, uSyncthingRelay;

const
  SCREEN_SHARE_BRIDGE_HELPER_TIMEOUT_MS = 45000;

var
  GLogLock: TObject;

function ScreenShareTransportToString(ATransport: TScreenShareTransport): string;
begin
  case ATransport of
    sstNone:
      Result := 'none';
    sstDirectTCP:
      Result := 'direct';
    sstP2P:
      Result := 'p2p';
    sstRelaySession:
      Result := 'relay';
  else
    Result := 'unknown';
  end;
end;

procedure AppendLog(const ALogPath, AMsg: string);
var
  LogDir: string;
begin
  if Trim(ALogPath) = '' then
    Exit;

  TMonitor.Enter(GLogLock);
  try
    LogDir := TPath.GetDirectoryName(ALogPath);
    if LogDir <> '' then
      ForceDirectories(LogDir);

    TFile.AppendAllText(ALogPath,
      FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + AMsg + sLineBreak,
      TEncoding.UTF8);
  finally
    TMonitor.Exit(GLogLock);
  end;
end;

type
  TScreenShareBridgeHelperRunner = class
  private
    FConnectionsBaseURL: string;
    FSignalingBaseURL: string;
    FLocalID: string;
    FListenPort: Word;
    FExpectedPayload: string;
    FAckPayload: string;
    FLogPath: string;
    FAPI: TSyncthingAPI;
    FBridge: TSyncthingScreenShareBridge;
    FReceivedFlag: Boolean;
    FReceivedPayload: string;
    FAckSent: Boolean;
    procedure Log(const AMsg: string);
    procedure HandleData(Sender: TObject; Data: TBytes);
    procedure HandleBridgeLog(Sender: TObject; const Msg: string);
  public
    constructor Create(const AConnectionsBaseURL, ASignalingBaseURL, ALocalID: string;
      AListenPort: Word; const AExpectedPayload, AAckPayload, ALogPath: string);
    destructor Destroy; override;
    procedure Run;
  end;

constructor TScreenShareBridgeHelperRunner.Create(const AConnectionsBaseURL,
  ASignalingBaseURL, ALocalID: string; AListenPort: Word;
  const AExpectedPayload, AAckPayload, ALogPath: string);
begin
  inherited Create;
  FConnectionsBaseURL := Trim(AConnectionsBaseURL);
  FSignalingBaseURL := Trim(ASignalingBaseURL);
  FLocalID := Trim(ALocalID);
  FListenPort := AListenPort;
  FExpectedPayload := AExpectedPayload;
  FAckPayload := AAckPayload;
  FLogPath := Trim(ALogPath);

  FAPI := TSyncthingAPI.Create(FConnectionsBaseURL, 'test-key');
  FBridge := TSyncthingScreenShareBridge.Create(FAPI);
  FBridge.LocalDeviceID := FLocalID;
  FBridge.SignalingServerURL := FSignalingBaseURL;
  FBridge.OnDataReceived := HandleData;
  FBridge.OnLog := HandleBridgeLog;
end;

destructor TScreenShareBridgeHelperRunner.Destroy;
begin
  if Assigned(FBridge) then
    FBridge.Stop;
  FreeAndNil(FBridge);
  FreeAndNil(FAPI);
  inherited;
end;

procedure TScreenShareBridgeHelperRunner.Log(const AMsg: string);
begin
  AppendLog(FLogPath, AMsg);
end;

procedure TScreenShareBridgeHelperRunner.HandleData(Sender: TObject; Data: TBytes);
begin
  FReceivedPayload := TEncoding.UTF8.GetString(Data);
  FReceivedFlag := True;
  Log(Format('payload received (%d bytes): %s', [Length(Data), FReceivedPayload]));
end;

procedure TScreenShareBridgeHelperRunner.HandleBridgeLog(Sender: TObject;
  const Msg: string);
begin
  Log('bridge log: ' + Msg);
end;

procedure TScreenShareBridgeHelperRunner.Run;
var
  StartedAt: TDateTime;
begin
  Log(Format('helper starting: local=%s listen=%d signaling=%s',
    [FLocalID, FListenPort, FSignalingBaseURL]));

  if not FBridge.StartServer(FListenPort) then
    raise Exception.Create('screen-share bridge helper failed to start server');

  StartedAt := Now;
  while MilliSecondsBetween(Now, StartedAt) < SCREEN_SHARE_BRIDGE_HELPER_TIMEOUT_MS do
  begin
    CheckSynchronize(10);

    if FReceivedFlag and not FAckSent then
    begin
      Log(Format('payload compare expected(%d)=%s actual(%d)=%s',
        [Length(FExpectedPayload), FExpectedPayload, Length(FReceivedPayload), FReceivedPayload]));
      if FReceivedPayload <> FExpectedPayload then
        raise Exception.CreateFmt('unexpected payload: %s', [FReceivedPayload]);

      Log('payload ready: connected=' + BoolToStr(FBridge.Connected, True) +
        ' transport=' + ScreenShareTransportToString(FBridge.ActiveTransport));

      if FBridge.ActiveTransport <> sstP2P then
      begin
        Sleep(20);
        Continue;
      end;

      if not FBridge.Connected then
      begin
        Sleep(20);
        Continue;
      end;

      if FAckPayload <> '' then
      begin
        if not FBridge.Send(TEncoding.UTF8.GetBytes(FAckPayload)) then
        begin
          Log('ack send not ready yet; retrying');
          Sleep(20);
          Continue;
        end;
      end;

      FAckSent := True;
      Log('ack sent over ' + ScreenShareTransportToString(FBridge.ActiveTransport));
      Break;
    end;

    Sleep(20);
  end;

  if not FAckSent then
    raise Exception.Create('bridge helper timed out waiting for caller payload / ack readiness');

  Sleep(400);
  Log('helper finished successfully');
end;

function TryRunScreenShareBridgeHelperMode: Boolean;
var
  Runner: TScreenShareBridgeHelperRunner;
  ListenPortValue: Integer;
  LogPath: string;
begin
  Result := SameText(ParamStr(1), SCREEN_SHARE_BRIDGE_HELPER_MODE);
  if not Result then
    Exit;

  try
    if ParamCount < 7 then
      raise Exception.Create('Screen-share bridge helper requires arguments: connectionsBaseURL signalingBaseURL localID listenPort expectedPayload ackPayload logPath');

    if not TryStrToInt(ParamStr(5), ListenPortValue) or
       (ListenPortValue <= 0) or (ListenPortValue > High(Word)) then
      raise Exception.Create('Invalid listen port: ' + ParamStr(5));

    if ParamCount >= 8 then
      LogPath := ParamStr(8)
    else
      LogPath := '';

    Runner := TScreenShareBridgeHelperRunner.Create(
      ParamStr(2),
      ParamStr(3),
      ParamStr(4),
      Word(ListenPortValue),
      ParamStr(6),
      ParamStr(7),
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
      AppendLog(LogPath, 'helper failed: ' + E.Message);
      System.Writeln('Screen-share bridge helper failed: ' + E.Message);
      System.ExitCode := 1;
    end;
  end;
end;

initialization
  GLogLock := TObject.Create;

finalization
  GLogLock.Free;

end.
