unit uScreenViewerForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants, System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation,
  uAppTheme, uSyncthingAPI, uSyncScreenShare, uScreenCursorOverlay,
  uScreenViewerRuntime, uAgentSupervisor;

type
  TScreenViewerFormLogEvent = procedure(Sender: TObject; const Msg: string) of object;

  TScreenViewerForm = class(TForm)
    RectBackground: TRectangle;
    ImageScreen: TImage;
    LayoutStatusBar: TLayout;
    RectStatusBg: TRectangle;
    LblConnectionStatus: TLabel;
    LblFPS: TLabel;
    BtnDisconnect: TRectangle;
    LblBtnDisconnect: TLabel;
    BtnFullscreen: TRectangle;
    LblBtnFullscreen: TLabel;
    BtnTopMost: TRectangle;
    LblBtnTopMost: TLabel;
    TimerFPS: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnDisconnectClick(Sender: TObject);
    procedure BtnFullscreenClick(Sender: TObject);
    procedure BtnTopMostClick(Sender: TObject);
    procedure TimerFPSTimer(Sender: TObject);
  private
    FViewerRuntime: TScreenViewerRuntime;
    FAgentSupervisor: TOmniAgentSupervisor;
    FAgentManaged: Boolean;
    FAgentManagedDeviceID: string;
    FAgentManagedPort: Word;
    FAgentFrameSequence: Int64;
    FAgentCursorSequence: Int64;
    FAgentLastError: string;
    FIsFullscreen: Boolean;
    FIsTopMost: Boolean;
    FSavedBounds: TRectF;
    FSavedWindowState: TWindowState;
    FCursorOverlay: TScreenCursorOverlay;
    FOnExternalLog: TScreenViewerFormLogEvent;
    procedure ClampToWorkArea;
    procedure ApplyTheme;
    procedure EmitLog(const Msg: string);
    procedure HandleFrameReceived(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleStateChanged(Sender: TObject; Connected: Boolean);
    procedure HandleStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
    procedure HandleCursor(Sender: TObject; const Info: TScreenShareCursorInfo);
    procedure UpdateConnectionStatus(Connected: Boolean);
    procedure ToggleFullscreen;
    procedure ToggleTopMost;
    procedure ResetAgentViewerState(AClearImage: Boolean = True;
      AResetDevice: Boolean = True);
    function CanUseScreenAgentViewer: Boolean;
    function ConnectToDeviceViaScreenAgent(const ADeviceID: string;
      APort: Word): Boolean;
    function PollScreenAgentViewer: Boolean;
    procedure ApplyScreenAgentViewerStatus(
      const AStatus: TOmniScreenViewerStatus);
    procedure ApplyScreenAgentViewerFrame(
      const AFrame: TOmniScreenViewerFrame);
    procedure LoadAgentFrameBase64(const AImageBase64: string);
    procedure PresentViewerConnectError(const AMessage: string);
    function GetDeviceID: string;
  protected
    function HasSyncthingAPIConfigured: Boolean;
    function GetConfiguredSyncthingBaseURL: string;
  public
    procedure SetAgentSupervisor(ASupervisor: TOmniAgentSupervisor);
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    procedure ConnectToDevice(const ADeviceID: string; APort: Word);
    procedure Disconnect;
    property DeviceID: string read GetDeviceID;
    property OnExternalLog: TScreenViewerFormLogEvent read FOnExternalLog write FOnExternalLog;
  end;

var
  ScreenViewerForm: TScreenViewerForm;

implementation

{$R *.fmx}

uses
  System.NetEncoding,
  DeepBase.i18n, DeepBase.Manager
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, FMX.Platform.Win
  {$ENDIF}
  ;

function IsViewerTopMostSupported: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

procedure TScreenViewerForm.FormCreate(Sender: TObject);
begin
  FViewerRuntime := TScreenViewerRuntime.Create;
  FViewerRuntime.OnFrame := HandleFrameReceived;
  FViewerRuntime.OnLog := HandleLog;
  FViewerRuntime.OnState := HandleStateChanged;
  FViewerRuntime.OnStats := HandleStats;
  FViewerRuntime.OnCursor := HandleCursor;

  FAgentSupervisor := nil;
  FAgentManaged := False;
  FAgentManagedDeviceID := '';
  FAgentManagedPort := 9528;
  FAgentFrameSequence := 0;
  FAgentCursorSequence := 0;
  FAgentLastError := '';
  FIsFullscreen := False;
  FIsTopMost := False;
  FOnExternalLog := nil;
  FCursorOverlay := TScreenCursorOverlay.Create(ImageScreen);

  ApplyTheme;

  LblBtnDisconnect.Text := T('Buttons.Disconnect');
  LblBtnFullscreen.Text := T('Buttons.Fullscreen');
  LblBtnTopMost.Text := T('Buttons.TopMost');
  BtnTopMost.Visible := IsViewerTopMostSupported;
  TimerFPS.Interval := 150;
  TimerFPS.Enabled := True;

  UpdateConnectionStatus(False);

  {$IFDEF MSWINDOWS}
  try
    if UBFormState.FormStateExists('ScreenViewerForm') then
      UBFormState.RestoreFormState(Self);
  except
  end;
  ClampToWorkArea;
  {$ENDIF}
end;

procedure TScreenViewerForm.ClampToWorkArea;
var
  Display: TDisplay;
  Bounds: TRectF;
  Center: TPointF;
  MaxLeft: Single;
  MaxTop: Single;
  NewLeft: Single;
  NewTop: Single;
begin
  if WindowState = TWindowState.wsMinimized then
    Exit;
  Center := PointF(Left + (Width * 0.5), Top + (Height * 0.5));
  Display := Screen.DisplayFromPoint(Center);
  Bounds := Display.WorkArea;
  if (Bounds.Width <= 0) or (Bounds.Height <= 0) then
    Bounds := Display.Bounds;

  MaxLeft := Bounds.Right - Width;
  MaxTop := Bounds.Bottom - Height;
  if MaxLeft < Bounds.Left then
    MaxLeft := Bounds.Left;
  if MaxTop < Bounds.Top then
    MaxTop := Bounds.Top;

  NewLeft := Left;
  NewTop := Top;
  if NewLeft < Bounds.Left then
    NewLeft := Bounds.Left
  else if NewLeft > MaxLeft then
    NewLeft := MaxLeft;
  if NewTop < Bounds.Top then
    NewTop := Bounds.Top
  else if NewTop > MaxTop then
    NewTop := MaxTop;

  Left := Round(NewLeft);
  Top := Round(NewTop);
end;

procedure TScreenViewerForm.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FViewerRuntime);
  FreeAndNil(FCursorOverlay);
end;

procedure TScreenViewerForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  {$IFDEF MSWINDOWS}
  try
    if (not FIsFullscreen) and (Self.WindowState <> TWindowState.wsMinimized) then
      UBFormState.SaveFormState(Self);
  except
  end;
  {$ENDIF}

  Disconnect;
  Action := TCloseAction.caFree;
end;

procedure TScreenViewerForm.SetAgentSupervisor(ASupervisor: TOmniAgentSupervisor);
begin
  FAgentSupervisor := ASupervisor;
end;

procedure TScreenViewerForm.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  if Assigned(FViewerRuntime) then
    FViewerRuntime.SetSyncthingAPI(AAPI);
end;

function TScreenViewerForm.HasSyncthingAPIConfigured: Boolean;
begin
  Result := Assigned(FViewerRuntime) and FViewerRuntime.HasSyncthingAPIConfigured;
end;

function TScreenViewerForm.GetConfiguredSyncthingBaseURL: string;
begin
  if Assigned(FViewerRuntime) then
    Result := FViewerRuntime.GetConfiguredSyncthingBaseURL
  else
    Result := '';
end;

function TScreenViewerForm.GetDeviceID: string;
begin
  if Trim(FAgentManagedDeviceID) <> '' then
    Exit(FAgentManagedDeviceID);

  if Assigned(FViewerRuntime) then
    Result := FViewerRuntime.DeviceID
  else
    Result := '';
end;

procedure TScreenViewerForm.ApplyTheme;
begin
  RectBackground.Fill.Color := $FF1A1A1A;
  RectStatusBg.Fill.Color := $FF2D2D2D;

  LblConnectionStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblConnectionStatus.TextSettings.Font.Size := 12;

  LblFPS.TextSettings.FontColor := TAppTheme.TextMuted;
  LblFPS.TextSettings.Font.Size := 12;

  BtnDisconnect.Fill.Color := $FFF44336;
  BtnDisconnect.XRadius := 4;
  BtnDisconnect.YRadius := 4;
  LblBtnDisconnect.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  LblBtnDisconnect.TextSettings.Font.Size := 12;

  BtnFullscreen.Fill.Color := TAppTheme.Primary;
  BtnFullscreen.XRadius := 4;
  BtnFullscreen.YRadius := 4;
  LblBtnFullscreen.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  LblBtnFullscreen.TextSettings.Font.Size := 12;

  BtnTopMost.Fill.Color := TAppTheme.BgInput;
  BtnTopMost.Stroke.Color := TAppTheme.Border;
  BtnTopMost.XRadius := 4;
  BtnTopMost.YRadius := 4;
  LblBtnTopMost.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblBtnTopMost.TextSettings.Font.Size := 12;
end;

procedure TScreenViewerForm.EmitLog(const Msg: string);
begin
  if (Trim(Msg) <> '') and Assigned(FOnExternalLog) then
    FOnExternalLog(Self, Msg);
end;

procedure TScreenViewerForm.UpdateConnectionStatus(Connected: Boolean);
begin
  if Connected then
  begin
    LblConnectionStatus.Text := TFmt('ScreenShare.ViewerConnectedFmt', [DeviceID]);
    LblConnectionStatus.TextSettings.FontColor := TAppTheme.Success;
    BtnDisconnect.Visible := True;
    Caption := TFmt('ScreenShare.ViewerCaptionFmt', [DeviceID]);
  end
  else
  begin
    LblConnectionStatus.Text := T('ScreenShare.ViewerNotConnected');
    LblConnectionStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
    BtnDisconnect.Visible := False;
    LblFPS.Text := T('ScreenShare.ViewerStatsZero');
    Caption := T('ScreenShare.ViewerCaption');
  end;
end;

procedure TScreenViewerForm.HandleFrameReceived(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
begin
  if FAgentManaged then
    Exit;

  ImageScreen.Bitmap.Assign(ABitmap);
  if Assigned(FCursorOverlay) then
    FCursorOverlay.Tick;
end;

procedure TScreenViewerForm.HandleLog(Sender: TObject; const Msg: string);
begin
  if not FAgentManaged then
    EmitLog(Msg);
end;

procedure TScreenViewerForm.HandleStateChanged(Sender: TObject; Connected: Boolean);
begin
  if FAgentManaged then
    Exit;

  UpdateConnectionStatus(Connected);

  if not Connected and (DeviceID <> '') then
  begin
    ImageScreen.Bitmap.SetSize(0, 0);
    if Assigned(FCursorOverlay) then
      FCursorOverlay.Clear;
  end;
end;

procedure TScreenViewerForm.HandleStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
begin
  if not FAgentManaged then
    LblFPS.Text := TFmt('ScreenShare.ViewerStatsFmt', [FPS, Bitrate]);
end;

procedure TScreenViewerForm.HandleCursor(Sender: TObject; const Info: TScreenShareCursorInfo);
begin
  if (not FAgentManaged) and Assigned(FCursorOverlay) then
    FCursorOverlay.UpdateCursor(Info);
end;

procedure TScreenViewerForm.ResetAgentViewerState(AClearImage,
  AResetDevice: Boolean);
begin
  FAgentManaged := False;
  FAgentFrameSequence := 0;
  FAgentCursorSequence := 0;
  FAgentLastError := '';
  if AResetDevice then
  begin
    FAgentManagedDeviceID := '';
    FAgentManagedPort := 9528;
  end;

  if AClearImage then
    ImageScreen.Bitmap.SetSize(0, 0);
  if Assigned(FCursorOverlay) then
    FCursorOverlay.Clear;
  LblFPS.Text := T('ScreenShare.ViewerStatsZero');
end;

function TScreenViewerForm.CanUseScreenAgentViewer: Boolean;
begin
  Result := Assigned(FAgentSupervisor);
end;

function TScreenViewerForm.ConnectToDeviceViaScreenAgent(const ADeviceID: string;
  APort: Word): Boolean;
var
  Status: TOmniScreenViewerStatus;
begin
  Result := False;
  if not CanUseScreenAgentViewer then
    Exit;

  FAgentLastError := '';
  LblConnectionStatus.Text := TFmt('ScreenShare.ConnectingTo', [ADeviceID]);
  LblConnectionStatus.TextSettings.FontColor := TAppTheme.Warning;
  BtnDisconnect.Visible := True;

  Status := Default(TOmniScreenViewerStatus);
  if not FAgentSupervisor.TryStartScreenViewer(ADeviceID, APort, Status) then
  begin
    FAgentLastError := Trim(FAgentSupervisor.LastError);
    BtnDisconnect.Visible := False;
    Exit(False);
  end;

  FAgentManaged := True;
  FAgentManagedDeviceID := ADeviceID;
  FAgentManagedPort := APort;
  FAgentFrameSequence := 0;
  FAgentCursorSequence := 0;
  FAgentLastError := '';
  if Assigned(FCursorOverlay) then
    FCursorOverlay.Clear;

  ApplyScreenAgentViewerStatus(Status);
  PollScreenAgentViewer;
  Result := True;
end;

procedure TScreenViewerForm.ApplyScreenAgentViewerStatus(
  const AStatus: TOmniScreenViewerStatus);
begin
  if not AStatus.Valid then
    Exit;

  if AStatus.Connected then
  begin
    UpdateConnectionStatus(True);
    LblFPS.Text := TFmt('ScreenShare.ViewerStatsFmt',
      [AStatus.CurrentFPS, AStatus.CurrentBitrate]);
  end
  else if AStatus.Running then
  begin
    LblConnectionStatus.Text := TFmt('ScreenShare.ConnectingTo', [DeviceID]);
    LblConnectionStatus.TextSettings.FontColor := TAppTheme.Warning;
    BtnDisconnect.Visible := True;
    Caption := TFmt('ScreenShare.ViewerCaptionFmt', [DeviceID]);
    LblFPS.Text := TFmt('ScreenShare.ViewerStatsFmt',
      [AStatus.CurrentFPS, AStatus.CurrentBitrate]);
  end
  else
  begin
    UpdateConnectionStatus(False);
    ImageScreen.Bitmap.SetSize(0, 0);
    if Assigned(FCursorOverlay) then
      FCursorOverlay.Clear;
  end;

  if Trim(AStatus.LastError) <> '' then
  begin
    if not SameText(Trim(AStatus.LastError), Trim(FAgentLastError)) then
      EmitLog(AStatus.LastError);
    FAgentLastError := AStatus.LastError;
  end
  else
    FAgentLastError := '';
end;

procedure TScreenViewerForm.LoadAgentFrameBase64(const AImageBase64: string);
var
  Bytes: TBytes;
  Stream: TMemoryStream;
begin
  if Trim(AImageBase64) = '' then
    Exit;

  Bytes := TNetEncoding.Base64.DecodeStringToBytes(AImageBase64);
  Stream := TMemoryStream.Create;
  try
    if Length(Bytes) > 0 then
      Stream.WriteBuffer(Bytes[0], Length(Bytes));
    Stream.Position := 0;
    ImageScreen.Bitmap.LoadFromStream(Stream);
  finally
    Stream.Free;
  end;

  if Assigned(FCursorOverlay) then
    FCursorOverlay.Tick;
end;

procedure TScreenViewerForm.ApplyScreenAgentViewerFrame(
  const AFrame: TOmniScreenViewerFrame);
var
  OldCursorSequence: Int64;
  CursorInfo: TScreenShareCursorInfo;
  CursorItem: TOmniScreenViewerCursorInfo;
begin
  if not AFrame.Valid then
    Exit;

  if AFrame.HasFrame and (AFrame.FrameSequence > FAgentFrameSequence) then
    LoadAgentFrameBase64(AFrame.ImageBase64);

  OldCursorSequence := FAgentCursorSequence;
  if AFrame.CursorSequence > FAgentCursorSequence then
  begin
    FAgentCursorSequence := AFrame.CursorSequence;
    if Assigned(FCursorOverlay) and (AFrame.CursorSequence > OldCursorSequence) then
    begin
      FCursorOverlay.Clear;
      for CursorItem in AFrame.Cursors do
      begin
        CursorInfo.DeviceID := CursorItem.DeviceID;
        CursorInfo.Nickname := CursorItem.Nickname;
        CursorInfo.XNorm := CursorItem.XNorm;
        CursorInfo.YNorm := CursorItem.YNorm;
        FCursorOverlay.UpdateCursor(CursorInfo);
      end;
    end;
  end;

  if AFrame.FrameSequence > FAgentFrameSequence then
    FAgentFrameSequence := AFrame.FrameSequence;

  if Trim(AFrame.LastError) <> '' then
  begin
    if not SameText(Trim(AFrame.LastError), Trim(FAgentLastError)) then
      EmitLog(AFrame.LastError);
    FAgentLastError := AFrame.LastError;
  end;
end;

procedure TScreenViewerForm.PresentViewerConnectError(const AMessage: string);
begin
  LblConnectionStatus.Text := AMessage;
  LblConnectionStatus.TextSettings.FontColor := $FFF44336;
  BtnDisconnect.Visible := False;
  EmitLog(LblConnectionStatus.Text);
end;

function TScreenViewerForm.PollScreenAgentViewer: Boolean;
var
  Status: TOmniScreenViewerStatus;
  Frame: TOmniScreenViewerFrame;
  ErrorMessage: string;
begin
  Result := False;
  if not (FAgentManaged and Assigned(FAgentSupervisor) and
          (Trim(FAgentManagedDeviceID) <> '')) then
    Exit;

  Status := Default(TOmniScreenViewerStatus);
  if not FAgentSupervisor.TryGetScreenViewerStatusIfRunning(Status,
    FAgentManagedDeviceID) then
  begin
    ErrorMessage := Trim(FAgentSupervisor.LastError);
    if (ErrorMessage <> '') and not SameText(ErrorMessage, FAgentLastError) then
      EmitLog(ErrorMessage);
    FAgentLastError := ErrorMessage;
    ResetAgentViewerState(True, False);
    UpdateConnectionStatus(False);
    Exit(False);
  end;

  ApplyScreenAgentViewerStatus(Status);
  if not Status.Running then
  begin
    ResetAgentViewerState(True, False);
    UpdateConnectionStatus(False);
    Exit(True);
  end;

  Frame := Default(TOmniScreenViewerFrame);
  if FAgentSupervisor.TryGetScreenViewerFrameIfRunning(FAgentManagedDeviceID,
    FAgentFrameSequence, FAgentCursorSequence, Frame) then
    ApplyScreenAgentViewerFrame(Frame);

  Result := True;
end;

procedure TScreenViewerForm.ConnectToDevice(const ADeviceID: string; APort: Word);
var
  ErrorMessage: string;
begin
  FAgentLastError := '';
  if CanUseScreenAgentViewer then
  begin
    if ConnectToDeviceViaScreenAgent(ADeviceID, APort) then
      Exit;

    if not HasSyncthingAPIConfigured then
    begin
      ErrorMessage := Trim(FAgentLastError);
      if ErrorMessage = '' then
        ErrorMessage := T('ScreenShare.APINotInitialized');
      PresentViewerConnectError(ErrorMessage);
      Exit;
    end;

    if Trim(FAgentLastError) <> '' then
      EmitLog(TFmt('ScreenShare.ScreenAgentViewerStartFailedFallbackFmt',
        [FAgentLastError]));
  end;

  if not Assigned(FViewerRuntime) then
  begin
    ErrorMessage := Trim(FAgentLastError);
    if ErrorMessage = '' then
      ErrorMessage := T('ScreenShare.APINotInitialized');
    PresentViewerConnectError(ErrorMessage);
    Exit;
  end;

  LblConnectionStatus.Text := TFmt('ScreenShare.ConnectingTo', [ADeviceID]);
  LblConnectionStatus.TextSettings.FontColor := TAppTheme.Warning;

  ErrorMessage := '';
  if not FViewerRuntime.ConnectToDevice(ADeviceID, APort, ErrorMessage) then
  begin
    if Trim(ErrorMessage) = '' then
      ErrorMessage := T('ScreenShare.ConnectFailed');
    PresentViewerConnectError(ErrorMessage);
  end;
end;

procedure TScreenViewerForm.Disconnect;
var
  Status: TOmniScreenViewerStatus;
begin
  if FAgentManaged then
  begin
    if Assigned(FAgentSupervisor) then
    begin
      Status := Default(TOmniScreenViewerStatus);
      FAgentSupervisor.TryStopScreenViewer(Status, FAgentManagedDeviceID);
    end;
    ResetAgentViewerState(True);
    UpdateConnectionStatus(False);
    Exit;
  end;

  if Assigned(FViewerRuntime) then
    FViewerRuntime.Disconnect;
end;

procedure TScreenViewerForm.BtnDisconnectClick(Sender: TObject);
begin
  Disconnect;
end;

procedure TScreenViewerForm.BtnFullscreenClick(Sender: TObject);
begin
  ToggleFullscreen;
end;

procedure TScreenViewerForm.BtnTopMostClick(Sender: TObject);
begin
  ToggleTopMost;
end;

procedure TScreenViewerForm.ToggleFullscreen;
begin
  FIsFullscreen := not FIsFullscreen;

  if FIsFullscreen then
  begin
    FSavedBounds := BoundsF;
    FSavedWindowState := WindowState;

    LayoutStatusBar.Visible := False;
    BorderStyle := TFmxFormBorderStyle.None;
    WindowState := TWindowState.wsMaximized;
    LblBtnFullscreen.Text := T('Buttons.ExitFullscreen');
  end
  else
  begin
    WindowState := TWindowState.wsNormal;
    BorderStyle := TFmxFormBorderStyle.Sizeable;
    LayoutStatusBar.Visible := True;
    SetBoundsF(FSavedBounds);
    ClampToWorkArea;
    LblBtnFullscreen.Text := T('Buttons.Fullscreen');
  end;
end;

procedure TScreenViewerForm.ToggleTopMost;
{$IFDEF MSWINDOWS}
var
  Wnd: HWND;
{$ENDIF}
begin
  if not IsViewerTopMostSupported then
    Exit;

  FIsTopMost := not FIsTopMost;

  {$IFDEF MSWINDOWS}
  Wnd := WindowHandleToPlatform(Self.Handle).Wnd;
  if FIsTopMost then
  begin
    SetWindowPos(Wnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE);
    BtnTopMost.Fill.Color := TAppTheme.Primary;
    LblBtnTopMost.TextSettings.FontColor := TAppTheme.TextOnPrimary;
    LblBtnTopMost.Text := T('Buttons.CancelTopMost');
  end
  else
  begin
    SetWindowPos(Wnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE);
    BtnTopMost.Fill.Color := TAppTheme.BgInput;
    LblBtnTopMost.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblBtnTopMost.Text := T('Buttons.TopMost');
  end;
  {$ENDIF}
end;

procedure TScreenViewerForm.TimerFPSTimer(Sender: TObject);
begin
  if FAgentManaged then
    PollScreenAgentViewer;

  if Assigned(FCursorOverlay) then
    FCursorOverlay.Tick;
end;

end.
