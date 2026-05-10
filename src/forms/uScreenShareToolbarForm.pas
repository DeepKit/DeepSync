unit uScreenShareToolbarForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects, FMX.StdCtrls, FMX.Layouts, FMX.Graphics,
  uAppTheme;

 type
  TOnToolbarStopRequested = procedure(Sender: TObject) of object;
  TOnToolbarCursorEnabledChanged = procedure(Sender: TObject; Enabled: Boolean) of object;

  TScreenShareToolbarForm = class(TForm)
  private
    FRootRect: TRectangle;
    FMainLayout: TLayout;
    FLblTitle: TLabel;
    FLblStats: TLabel;
    FLblUnlock: TLabel;
    FChkCursor: TCheckBox;
    FBtnStop: TRectangle;
    FLblBtnStop: TLabel;
    FCursorEnabled: Boolean;
    FOnStopRequested: TOnToolbarStopRequested;
    FOnCursorEnabledChanged: TOnToolbarCursorEnabledChanged;
    FDragging: Boolean;
    FDragStart: TPointF;
    procedure ApplyTheme;
    procedure BtnStopClick(Sender: TObject);
    procedure CursorCheckChange(Sender: TObject);
    procedure SetCursorEnabled(const Value: Boolean);
    procedure HandleDragMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleDragMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Single);
    procedure HandleDragMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
  public
    constructor Create(AOwner: TComponent); override;
    procedure ClampToWorkArea;
    procedure UpdateStats(AFPS: Single; ABitrateKbps: Integer);
    procedure UpdateShareState(ASharing: Boolean);
    procedure UpdateUnlockInfo;
    property CursorEnabled: Boolean read FCursorEnabled write SetCursorEnabled;
    property OnStopRequested: TOnToolbarStopRequested read FOnStopRequested write FOnStopRequested;
    property OnCursorEnabledChanged: TOnToolbarCursorEnabledChanged read FOnCursorEnabledChanged write FOnCursorEnabledChanged;
  end;

implementation

uses
  System.Math,
  DeepBase.i18n, uDeepSyncUnlock;

{ TScreenShareToolbarForm }

constructor TScreenShareToolbarForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);

  // 基本窗口属性：无边框、半透明、置顶小工具条
  BorderStyle := TFmxFormBorderStyle.None;
  Transparency := True;
  FormStyle := TFormStyle.StayOnTop;
  Width := 420;
  Height := 120;

  // 根背景
  FRootRect := TRectangle.Create(Self);
  FRootRect.Parent := Self;
  FRootRect.Align := TAlignLayout.Client;
  FRootRect.XRadius := 12;
  FRootRect.YRadius := 12;
  FRootRect.Margins.Rect := TRectF.Create(0, 0, 0, 0);
  FRootRect.OnMouseDown := HandleDragMouseDown;
  FRootRect.OnMouseMove := HandleDragMouseMove;
  FRootRect.OnMouseUp := HandleDragMouseUp;

  // 内部布局
  FMainLayout := TLayout.Create(Self);
  FMainLayout.Parent := FRootRect;
  FMainLayout.Align := TAlignLayout.Client;
  FMainLayout.Margins.Rect := TRectF.Create(12, 10, 12, 10);
  FMainLayout.OnMouseDown := HandleDragMouseDown;
  FMainLayout.OnMouseMove := HandleDragMouseMove;
  FMainLayout.OnMouseUp := HandleDragMouseUp;

  // 标题
  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := FMainLayout;
  FLblTitle.Align := TAlignLayout.Top;
  FLblTitle.Height := 24;
  FLblTitle.StyledSettings := [];
  FLblTitle.TextSettings.Font.Size := 13;
  FLblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  FLblTitle.HitTest := True;
  FLblTitle.Cursor := crSizeAll;
  FLblTitle.OnMouseDown := HandleDragMouseDown;
  FLblTitle.OnMouseMove := HandleDragMouseMove;
  FLblTitle.OnMouseUp := HandleDragMouseUp;

  // 统计信息
  FLblStats := TLabel.Create(Self);
  FLblStats.Parent := FMainLayout;
  FLblStats.Align := TAlignLayout.Top;
  FLblStats.Height := 20;
  FLblStats.Margins.Top := 2;
  FLblStats.StyledSettings := [];
  FLblStats.TextSettings.Font.Size := 11;

  // 解锁信息
  FLblUnlock := TLabel.Create(Self);
  FLblUnlock.Parent := FMainLayout;
  FLblUnlock.Align := TAlignLayout.Top;
  FLblUnlock.Height := 20;
  FLblUnlock.Margins.Top := 2;
  FLblUnlock.StyledSettings := [];
  FLblUnlock.TextSettings.Font.Size := 10;

  // 光标开关
  FChkCursor := TCheckBox.Create(Self);
  FChkCursor.Parent := FMainLayout;
  FChkCursor.Align := TAlignLayout.Left;
  FChkCursor.Width := 200;
  FChkCursor.Margins.Top := 6;
  FChkCursor.StyledSettings := [];
  FChkCursor.OnChange := CursorCheckChange;

  // 停止按钮
  FBtnStop := TRectangle.Create(Self);
  FBtnStop.Parent := FMainLayout;
  FBtnStop.Align := TAlignLayout.Right;
  FBtnStop.Width := 100;
  FBtnStop.Height := 30;
  FBtnStop.Margins.Top := 4;
  FBtnStop.XRadius := 8;
  FBtnStop.YRadius := 8;
  FBtnStop.Cursor := crHandPoint;
  FBtnStop.OnClick := BtnStopClick;

  FLblBtnStop := TLabel.Create(Self);
  FLblBtnStop.Parent := FBtnStop;
  FLblBtnStop.Align := TAlignLayout.Client;
  FLblBtnStop.StyledSettings := [];
  FLblBtnStop.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnStop.TextSettings.VertAlign := TTextAlign.Center;

  FCursorEnabled := True;

  ApplyTheme;
  UpdateShareState(False);
  UpdateStats(0, 0);
  UpdateUnlockInfo;

  // 默认位置：屏幕左上角附近，调用方可根据需要调整
  Left := 80;
  Top := 80;
  FDragging := False;
end;

procedure TScreenShareToolbarForm.ApplyTheme;
begin
  FRootRect.Fill.Color := TAppTheme.BgCard;
  FRootRect.Opacity := 0.95;
  FRootRect.Stroke.Color := TAppTheme.Border;
  FRootRect.Stroke.Kind := TBrushKind.Solid;

  FLblTitle.Text := T('ScreenShare.Title');
  FLblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  FLblStats.Text := '';
  FLblStats.TextSettings.FontColor := TAppTheme.TextSecondary;

  FLblUnlock.TextSettings.FontColor := TAppTheme.TextMuted;

  FChkCursor.Text := T('ScreenShare.CursorToggle');
  FChkCursor.TextSettings.FontColor := TAppTheme.TextSecondary;

  FBtnStop.Fill.Color := $FFF44336;
  FBtnStop.Stroke.Kind := TBrushKind.None;
  FLblBtnStop.Text := T('ScreenShare.StopShare');
  FLblBtnStop.TextSettings.FontColor := TAppTheme.TextOnPrimary;
end;

procedure TScreenShareToolbarForm.BtnStopClick(Sender: TObject);
begin
  if Assigned(FOnStopRequested) then
    FOnStopRequested(Self);
end;

procedure TScreenShareToolbarForm.HandleDragMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if Button <> TMouseButton.mbLeft then
    Exit;

  FDragging := True;
  Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
  if Assigned(TControl(Sender).Scene) then
    Pt := TControl(Sender).Scene.LocalToScreen(Pt);
  FDragStart := Pt;
end;

procedure TScreenShareToolbarForm.HandleDragMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if not FDragging then
    Exit;

  Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
  if Assigned(TControl(Sender).Scene) then
    Pt := TControl(Sender).Scene.LocalToScreen(Pt);

  Left := Left + Round(Pt.X - FDragStart.X);
  Top := Top + Round(Pt.Y - FDragStart.Y);
  FDragStart := Pt;
  ClampToWorkArea;
end;

procedure TScreenShareToolbarForm.HandleDragMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button = TMouseButton.mbLeft then
    FDragging := False;
end;

procedure TScreenShareToolbarForm.ClampToWorkArea;
var
  Display: TDisplay;
  Bounds: TRectF;
  Center: TPointF;
  MaxLeft: Single;
  MaxTop: Single;
  NewLeft: Single;
  NewTop: Single;
begin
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

procedure TScreenShareToolbarForm.CursorCheckChange(Sender: TObject);
begin
  SetCursorEnabled(FChkCursor.IsChecked);
end;

procedure TScreenShareToolbarForm.SetCursorEnabled(const Value: Boolean);
begin
  FCursorEnabled := Value;
  if Assigned(FChkCursor) then
    FChkCursor.IsChecked := Value;

  if Assigned(FOnCursorEnabledChanged) then
    FOnCursorEnabledChanged(Self, Value);
end;

procedure TScreenShareToolbarForm.UpdateShareState(ASharing: Boolean);
begin
  if ASharing then
    FLblTitle.Text := T('ScreenShare.StatusSharing')
  else
    FLblTitle.Text := T('ScreenShare.StatusIdle');
end;

procedure TScreenShareToolbarForm.UpdateStats(AFPS: Single; ABitrateKbps: Integer);
begin
  if (AFPS <= 0) and (ABitrateKbps <= 0) then
    FLblStats.Text := ''
  else
    FLblStats.Text := TFmt('ScreenShare.ToolbarStatsFmt', [AFPS, ABitrateKbps]);
end;

procedure TScreenShareToolbarForm.UpdateUnlockInfo;
var
  LevelText: string;
  CursorLimit: Integer;
  Prefix, CursorLine: string;
begin
  LevelText := DeepSyncUnlock.GetStatusText;
  CursorLimit := DeepSyncUnlock.GetCursorLimit;

  Prefix := T('Unlock.StatusPrefix') + ' ' + LevelText;
  CursorLine := TFmt('Unlock.CursorLimit', [CursorLimit]);
  FLblUnlock.Text := Prefix + '  •  ' + CursorLine;
end;

end.
