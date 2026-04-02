unit uScreenViewerForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants, System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation,
  uAppTheme, uSyncthingAPI, uSyncScreenShare, uScreenCursorOverlay;

type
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
    FSyncthingAPI: TSyncthingAPI;
    FScreenShare: TSyncScreenShare;
    FDeviceID: string;
    FIsFullscreen: Boolean;
    FIsTopMost: Boolean;
    FSavedBounds: TRectF;
    FSavedWindowState: TWindowState;
    FCursorOverlay: TScreenCursorOverlay;
    procedure ClampToWorkArea;
    procedure ApplyTheme;
    procedure HandleFrameReceived(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleStateChanged(Sender: TObject; Connected: Boolean);
    procedure HandleStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
    procedure HandleCursor(Sender: TObject; const Info: TScreenShareCursorInfo);
    procedure UpdateConnectionStatus(Connected: Boolean);
    procedure ToggleFullscreen;
    procedure ToggleTopMost;
  public
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    procedure ConnectToDevice(const ADeviceID: string; APort: Word);
    procedure Disconnect;
    property DeviceID: string read FDeviceID;
  end;

var
  ScreenViewerForm: TScreenViewerForm;

implementation

{$R *.fmx}

uses
  UniBase.i18n, UniBase.Manager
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
  FSyncthingAPI := nil;
  FScreenShare := nil;
  FIsFullscreen := False;
  FIsTopMost := False;
  FCursorOverlay := TScreenCursorOverlay.Create(ImageScreen);
  
  ApplyTheme;

  LblBtnDisconnect.Text := T('Buttons.Disconnect');
  LblBtnFullscreen.Text := T('Buttons.Fullscreen');
  LblBtnTopMost.Text := T('Buttons.TopMost');
  BtnTopMost.Visible := IsViewerTopMostSupported;

  UpdateConnectionStatus(False);
  
  // Restore window position from UniBase.FormState
  {$IFDEF MSWINDOWS}
  try
    if UBFormState.FormStateExists('ScreenViewerForm') then
      UBFormState.RestoreFormState(Self);
  except
    // Ignore errors to avoid blocking startup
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
  if Assigned(FScreenShare) then
  begin
    FScreenShare.Stop;
    FreeAndNil(FScreenShare);
  end;
  FreeAndNil(FCursorOverlay);
end;

procedure TScreenViewerForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  // Save window position before closing
  {$IFDEF MSWINDOWS}
  try
    // Don't save when fullscreen or minimized
    if (not FIsFullscreen) and (Self.WindowState <> TWindowState.wsMinimized) then
      UBFormState.SaveFormState(Self);
  except
    // Ignore persistence errors on close
  end;
  {$ENDIF}
  
  if Assigned(FScreenShare) then
    FScreenShare.Stop;
  Action := TCloseAction.caFree;
end;

procedure TScreenViewerForm.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  FSyncthingAPI := AAPI;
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

procedure TScreenViewerForm.UpdateConnectionStatus(Connected: Boolean);
begin
  if Connected then
  begin
    LblConnectionStatus.Text := TFmt('ScreenShare.ViewerConnectedFmt', [FDeviceID]);
    LblConnectionStatus.TextSettings.FontColor := TAppTheme.Success;
    BtnDisconnect.Visible := True;
    Caption := TFmt('ScreenShare.ViewerCaptionFmt', [FDeviceID]);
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
  ImageScreen.Bitmap.Assign(ABitmap);
  // 图像尺寸更新后，同步刷新光标位置
  if Assigned(FCursorOverlay) then
    FCursorOverlay.Tick;
end;

procedure TScreenViewerForm.HandleLog(Sender: TObject; const Msg: string);
begin
  // 可以在这里显示日志
end;

procedure TScreenViewerForm.HandleStateChanged(Sender: TObject; Connected: Boolean);
begin
  UpdateConnectionStatus(Connected);
  
  if not Connected and (FDeviceID <> '') then
  begin
    // 连接断开
    ImageScreen.Bitmap.SetSize(0, 0);
  end;
end;

procedure TScreenViewerForm.HandleStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
begin
  LblFPS.Text := TFmt('ScreenShare.ViewerStatsFmt', [FPS, Bitrate]);
end;

procedure TScreenViewerForm.HandleCursor(Sender: TObject; const Info: TScreenShareCursorInfo);
begin
  if Assigned(FCursorOverlay) then
    FCursorOverlay.UpdateCursor(Info);
end;

procedure TScreenViewerForm.ConnectToDevice(const ADeviceID: string; APort: Word);
begin
  if not Assigned(FSyncthingAPI) then
  begin
    LblConnectionStatus.Text := T('ScreenShare.APINotInitialized');
    LblConnectionStatus.TextSettings.FontColor := $FFF44336;
    Exit;
  end;
  
  FDeviceID := ADeviceID;
  LblConnectionStatus.Text := TFmt('ScreenShare.ConnectingTo', [ADeviceID]);
  LblConnectionStatus.TextSettings.FontColor := TAppTheme.Warning;
  
  // 创建观看端
  if Assigned(FScreenShare) then
    FreeAndNil(FScreenShare);
    
  FScreenShare := TSyncScreenShare.Create(FSyncthingAPI, ssmViewer);
  FScreenShare.OnFrame := HandleFrameReceived;
  FScreenShare.OnLog := HandleLog;
  FScreenShare.OnState := HandleStateChanged;
  FScreenShare.OnStats := HandleStats;
  FScreenShare.OnCursor := HandleCursor;
  
  if not FScreenShare.ConnectToDevice(ADeviceID, APort) then
  begin
    if Trim(FScreenShare.LastConnectError) <> '' then
      LblConnectionStatus.Text := FScreenShare.LastConnectError
    else
      LblConnectionStatus.Text := T('ScreenShare.ConnectFailed');
    LblConnectionStatus.TextSettings.FontColor := $FFF44336;
  end;
end;

procedure TScreenViewerForm.Disconnect;
begin
  if Assigned(FScreenShare) then
    FScreenShare.Stop;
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
    // 保存当前窗口状态
    FSavedBounds := BoundsF;
    FSavedWindowState := WindowState;
    
    // 进入全屏
    LayoutStatusBar.Visible := False;
    BorderStyle := TFmxFormBorderStyle.None;
    WindowState := TWindowState.wsMaximized;
    LblBtnFullscreen.Text := T('Buttons.ExitFullscreen');
  end
  else
  begin
    // 退出全屏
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
  // 由分享屏幕层统计 FPS，这里只更新显示
  if Assigned(FCursorOverlay) then
    FCursorOverlay.Tick;
end;

end.
