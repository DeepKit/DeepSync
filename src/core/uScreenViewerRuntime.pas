unit uScreenViewerRuntime;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  uSyncthingAPI,
  uSyncScreenShare;

type
  TScreenViewerRuntime = class
  private
    FSyncthingAPI: TSyncthingAPI;
    FScreenShare: TSyncScreenShare;
    FDeviceID: string;
    FOnFrame: TOnScreenShareFrame;
    FOnLog: TOnScreenShareLog;
    FOnState: TOnScreenShareState;
    FOnStats: TOnScreenShareStats;
    FOnCursor: TOnScreenShareCursor;
    procedure ApplyCallbacks;
    procedure ReplaceSyncthingAPI(AAPI: TSyncthingAPI);
  public
    constructor Create;
    destructor Destroy; override;
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    function ConnectToDevice(const ADeviceID: string; APort: Word;
      out AErrorMessage: string): Boolean;
    procedure Disconnect;
    function HasSyncthingAPIConfigured: Boolean;
    function GetConfiguredSyncthingBaseURL: string;
    property DeviceID: string read FDeviceID;
    property OnFrame: TOnScreenShareFrame read FOnFrame write FOnFrame;
    property OnLog: TOnScreenShareLog read FOnLog write FOnLog;
    property OnState: TOnScreenShareState read FOnState write FOnState;
    property OnStats: TOnScreenShareStats read FOnStats write FOnStats;
    property OnCursor: TOnScreenShareCursor read FOnCursor write FOnCursor;
  end;

implementation

uses
  DeepBase.i18n;

constructor TScreenViewerRuntime.Create;
begin
  inherited Create;
  FSyncthingAPI := nil;
  FScreenShare := nil;
  FDeviceID := '';
end;

destructor TScreenViewerRuntime.Destroy;
begin
  Disconnect;
  FreeAndNil(FScreenShare);
  FreeAndNil(FSyncthingAPI);
  inherited;
end;

procedure TScreenViewerRuntime.ApplyCallbacks;
begin
  if not Assigned(FScreenShare) then
    Exit;

  FScreenShare.OnFrame := FOnFrame;
  FScreenShare.OnLog := FOnLog;
  FScreenShare.OnState := FOnState;
  FScreenShare.OnStats := FOnStats;
  FScreenShare.OnCursor := FOnCursor;
end;

procedure TScreenViewerRuntime.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  ReplaceSyncthingAPI(AAPI);
end;

procedure TScreenViewerRuntime.ReplaceSyncthingAPI(AAPI: TSyncthingAPI);
begin
  Disconnect;
  FreeAndNil(FScreenShare);
  FreeAndNil(FSyncthingAPI);
  if not Assigned(AAPI) then
    Exit;

  FSyncthingAPI := TSyncthingAPI.Create(AAPI.BaseURL, AAPI.ApiKey);
  FSyncthingAPI.ConfigPath := AAPI.ConfigPath;
  FSyncthingAPI.MaxRetries := AAPI.MaxRetries;
  FSyncthingAPI.RetryDelayMs := AAPI.RetryDelayMs;
  FSyncthingAPI.AutoStartEventListener := False;
  if Trim(FSyncthingAPI.ApiKey) = '' then
    FSyncthingAPI.LoadApiKey;
end;

function TScreenViewerRuntime.ConnectToDevice(const ADeviceID: string; APort: Word;
  out AErrorMessage: string): Boolean;
begin
  Result := False;
  AErrorMessage := '';

  if not Assigned(FSyncthingAPI) then
  begin
    AErrorMessage := T('ScreenShare.APINotInitialized');
    Exit;
  end;

  try
    if not FSyncthingAPI.Connected then
      if not FSyncthingAPI.Connect then
      begin
        AErrorMessage := Trim(FSyncthingAPI.LastError);
        if AErrorMessage = '' then
          AErrorMessage := T('ScreenShare.APINotInitialized');
        Exit;
      end;
  except
    on E: Exception do
    begin
      AErrorMessage := E.Message;
      Exit;
    end;
  end;

  FDeviceID := ADeviceID;
  FreeAndNil(FScreenShare);

  FScreenShare := TSyncScreenShare.Create(FSyncthingAPI, ssmViewer);
  ApplyCallbacks;

  if not FScreenShare.ConnectToDevice(ADeviceID, APort) then
  begin
    if Trim(FScreenShare.LastConnectError) <> '' then
      AErrorMessage := FScreenShare.LastConnectError
    else
      AErrorMessage := T('ScreenShare.ConnectFailed');
    Exit;
  end;

  Result := True;
end;

procedure TScreenViewerRuntime.Disconnect;
begin
  if Assigned(FScreenShare) then
    FScreenShare.Stop;
end;

function TScreenViewerRuntime.HasSyncthingAPIConfigured: Boolean;
begin
  Result := Assigned(FSyncthingAPI);
end;

function TScreenViewerRuntime.GetConfiguredSyncthingBaseURL: string;
begin
  if Assigned(FSyncthingAPI) then
    Result := FSyncthingAPI.BaseURL
  else
    Result := '';
end;

end.
