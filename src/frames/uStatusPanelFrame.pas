unit uStatusPanelFrame;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes,
  System.Math, System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Objects, FMX.Layouts, FMX.StdCtrls, FMX.Effects,
  uAppTheme, DeepBase.i18n;

type
  TStatusPanelTaskType = (sptLocal, sptRemote);

  TStatusPanelTaskInfo = record
    Name: string;
    TaskType: TStatusPanelTaskType;
    Status: TSyncStatus;
  end;

  TStatusPanelDropEvent = procedure(Sender: TObject; const Data: TDragObject) of object;

  TStatusPanelFrame = class(TFrame)
  private
    FRootRect: TRectangle;
    FShadow: TShadowEffect;
    FHeaderArea: TLayout;
    FHeaderGrip: TRectangle;
    FHeaderTitle: TLabel;
    FCloseButton: TRectangle;
    FCloseLabel: TLabel;
    FTaskArea: TVertScrollBox;
    FButtonArea: TLayout;
    FBtnQuickText: TRectangle;
    FBtnQuickImage: TRectangle;
    FBtnQuickFile: TRectangle;
    FTaskRows: TObjectList<TControl>;
    FMouseDown: Boolean;
    FDragging: Boolean;
    FDragStartAbs: TPointF;
    FDragStartPos: TPointF;
    FDragThreshold: Single;
    FOnQuickText: TProc<TObject>;
    FOnQuickImage: TProc<TObject>;
    FOnQuickFile: TProc<TObject>;
    FOnPanelDrop: TStatusPanelDropEvent;
    FOnClose: TProc<TObject>;
    procedure BuildUI;
    procedure BuildIconButton(out AButton: TRectangle; const ALeft, ATop: Single; const APathData: string);
    procedure AddTaskRow(const ATask: TStatusPanelTaskInfo; const ATop: Single);
    procedure HandleButtonClick(Sender: TObject);
    procedure HandlePanelMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure HandlePanelMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Single);
    procedure HandlePanelMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure HandlePanelMouseLeave(Sender: TObject);
    procedure HandleDragOver(Sender: TObject; const Data: TDragObject; const Point: TPointF; var Operation: TDragOperation);
    procedure HandleDragDrop(Sender: TObject; const Data: TDragObject; const Point: TPointF);
    procedure HandleCloseClick(Sender: TObject);
    procedure HandleCloseMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure HandleCloseMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    function StatusColor(const AStatus: TSyncStatus): TAlphaColor;
    function ResolveHostForm: TCommonCustomForm;
    function LocalToScreenPoint(ACtrl: TControl; const ALocal: TPointF): TPointF;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetTasks(const ATasks: TArray<TStatusPanelTaskInfo>);
    property OnQuickText: TProc<TObject> read FOnQuickText write FOnQuickText;
    property OnQuickImage: TProc<TObject> read FOnQuickImage write FOnQuickImage;
    property OnQuickFile: TProc<TObject> read FOnQuickFile write FOnQuickFile;
    property OnPanelDrop: TStatusPanelDropEvent read FOnPanelDrop write FOnPanelDrop;
    property OnClose: TProc<TObject> read FOnClose write FOnClose;
  end;

implementation

{$R *.fmx}

constructor TStatusPanelFrame.Create(AOwner: TComponent);
begin
  inherited;
  FTaskRows := TObjectList<TControl>.Create(True);
  FMouseDown := False;
  FDragging := False;
  FDragThreshold := 3;
  BuildUI;
end;

destructor TStatusPanelFrame.Destroy;
begin
  FreeAndNil(FTaskRows);
  inherited;
end;

function TStatusPanelFrame.StatusColor(const AStatus: TSyncStatus): TAlphaColor;
begin
  case AStatus of
    ssRunning:  Result := TAppTheme.StatusRunning;
    ssPaused:   Result := TAppTheme.StatusPaused;
    ssComplete: Result := TAppTheme.StatusComplete;
    ssError:    Result := TAppTheme.StatusError;
  else
    Result := TAppTheme.StatusIdle;
  end;
end;

function TStatusPanelFrame.ResolveHostForm: TCommonCustomForm;
begin
  Result := nil;
  if Parent is TCommonCustomForm then
    Result := TCommonCustomForm(Parent)
  else if Owner is TCommonCustomForm then
    Result := TCommonCustomForm(Owner);
end;

function TStatusPanelFrame.LocalToScreenPoint(ACtrl: TControl; const ALocal: TPointF): TPointF;
begin
  Result := ALocal;
  if not Assigned(ACtrl) then
    Exit;

  Result := ACtrl.LocalToAbsolute(ALocal);
  if Assigned(ACtrl.Scene) then
    Result := ACtrl.Scene.LocalToScreen(Result);
end;

procedure TStatusPanelFrame.BuildIconButton(out AButton: TRectangle; const ALeft,
  ATop: Single; const APathData: string);
var
  IconPath: TPath;
const
  BTN_SIZE = 48;
  ICON_SIZE = 18;
begin
  AButton := TRectangle.Create(Self);
  AButton.Parent := FButtonArea;
  AButton.Position.X := ALeft;
  AButton.Position.Y := ATop;
  AButton.Width := BTN_SIZE;
  AButton.Height := BTN_SIZE;
  if TAppTheme.IsDarkTheme then
    AButton.Fill.Color := $33FFFFFF
  else
    AButton.Fill.Color := $11000000;
  AButton.Stroke.Color := TAppTheme.Border;
  AButton.Stroke.Thickness := 1;
  AButton.XRadius := 8;
  AButton.YRadius := 8;
  AButton.OnClick := HandleButtonClick;
  AButton.Cursor := crHandPoint;

  IconPath := TPath.Create(Self);
  IconPath.Parent := AButton;
  IconPath.Align := TAlignLayout.Center;
  IconPath.Width := ICON_SIZE;
  IconPath.Height := ICON_SIZE;
  IconPath.Fill.Kind := TBrushKind.None;
  IconPath.Stroke.Color := TAppTheme.TextPrimary;
  IconPath.Stroke.Thickness := 1.8;
  IconPath.Data.Data := APathData;
  IconPath.HitTest := False;
end;

procedure TStatusPanelFrame.BuildUI;
const
  PANEL_WIDTH = 180;
  PANEL_HEIGHT = 150;
  PADDING = 8;
  HEADER_HEIGHT = 18;
  BTN_SIZE = 48;
  BTN_GAP = 8;
  BUTTON_HEIGHT = BTN_SIZE;
  DIVIDER_GAP = 6;
var
  Divider: TLine;
  ButtonStartX: Single;
begin
  Width := PANEL_WIDTH;
  Height := PANEL_HEIGHT;
  HitTest := True;

  FRootRect := TRectangle.Create(Self);
  FRootRect.Parent := Self;
  FRootRect.Align := TAlignLayout.Client;
  FRootRect.Fill.Kind := TBrushKind.Gradient;
  if TAppTheme.IsDarkTheme then
  begin
    FRootRect.Fill.Gradient.Color := $FF0F172A;
    FRootRect.Fill.Gradient.Color1 := $FF1E293B;
  end
  else
  begin
    FRootRect.Fill.Gradient.Color := $FFFFFFFF;
    FRootRect.Fill.Gradient.Color1 := $FFF1F5F9;
  end;
  FRootRect.Fill.Gradient.Style := TGradientStyle.Linear;
  FRootRect.Fill.Gradient.StartPosition.Point := PointF(0, 0);
  FRootRect.Fill.Gradient.StopPosition.Point := PointF(0, 1);
  FRootRect.Stroke.Color := TAppTheme.Border;
  FRootRect.Stroke.Thickness := 1;
  FRootRect.XRadius := 8;
  FRootRect.YRadius := 8;
  FRootRect.OnMouseDown := HandlePanelMouseDown;
  FRootRect.OnMouseMove := HandlePanelMouseMove;
  FRootRect.OnMouseUp := HandlePanelMouseUp;
  FRootRect.OnMouseLeave := HandlePanelMouseLeave;
  FRootRect.OnDragOver := HandleDragOver;
  FRootRect.OnDragDrop := HandleDragDrop;

  FShadow := TShadowEffect.Create(Self);
  FShadow.Parent := FRootRect;
  FShadow.Distance := 4;
  FShadow.Opacity := 0.3;
  FShadow.Softness := 0.5;
  FShadow.ShadowColor := $FF000000;

  FHeaderArea := TLayout.Create(Self);
  FHeaderArea.Parent := FRootRect;
  FHeaderArea.Position.X := PADDING;
  FHeaderArea.Position.Y := PADDING;
  FHeaderArea.Width := PANEL_WIDTH - PADDING * 2;
  FHeaderArea.Height := HEADER_HEIGHT;
  FHeaderArea.OnMouseDown := HandlePanelMouseDown;
  FHeaderArea.OnMouseMove := HandlePanelMouseMove;
  FHeaderArea.OnMouseUp := HandlePanelMouseUp;
  FHeaderArea.OnMouseLeave := HandlePanelMouseLeave;

  FHeaderTitle := TLabel.Create(Self);
  FHeaderTitle.Parent := FHeaderArea;
  FHeaderTitle.Align := TAlignLayout.Left;
  FHeaderTitle.Width := FHeaderArea.Width - 20;
  FHeaderTitle.Text := T('StatusPanel.ToggleSync');
  if (FHeaderTitle.Text = '') or SameText(FHeaderTitle.Text, 'StatusPanel.ToggleSync') then
    FHeaderTitle.Text := 'Sync';
  FHeaderTitle.StyledSettings := [];
  FHeaderTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  FHeaderTitle.TextSettings.Font.Size := 9;
  FHeaderTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  FHeaderTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  FHeaderTitle.HitTest := False;

  FHeaderGrip := TRectangle.Create(Self);
  FHeaderGrip.Parent := FHeaderArea;
  FHeaderGrip.Align := TAlignLayout.None;
  FHeaderGrip.Width := 16;
  FHeaderGrip.Height := 3;
  FHeaderGrip.Position.X := FHeaderArea.Width - 32;
  FHeaderGrip.Position.Y := (HEADER_HEIGHT - FHeaderGrip.Height) * 0.5;
  if TAppTheme.IsDarkTheme then
    FHeaderGrip.Fill.Color := $55FFFFFF
  else
    FHeaderGrip.Fill.Color := $22000000;
  FHeaderGrip.Stroke.Kind := TBrushKind.None;
  FHeaderGrip.XRadius := 2;
  FHeaderGrip.YRadius := 2;
  FHeaderGrip.HitTest := False;

  FCloseButton := TRectangle.Create(Self);
  FCloseButton.Parent := FHeaderArea;
  FCloseButton.Width := 12;
  FCloseButton.Height := 12;
  FCloseButton.Position.X := FHeaderArea.Width - FCloseButton.Width;
  FCloseButton.Position.Y := (HEADER_HEIGHT - FCloseButton.Height) * 0.5;
  if TAppTheme.IsDarkTheme then
    FCloseButton.Fill.Color := $33FFFFFF
  else
    FCloseButton.Fill.Color := $11000000;
  FCloseButton.Stroke.Kind := TBrushKind.None;
  FCloseButton.XRadius := 4;
  FCloseButton.YRadius := 4;
  FCloseButton.Cursor := crHandPoint;
  FCloseButton.OnClick := HandleCloseClick;
  FCloseButton.OnMouseDown := HandleCloseMouseDown;
  FCloseButton.OnMouseUp := HandleCloseMouseUp;
  FCloseButton.HitTest := True;

  FCloseLabel := TLabel.Create(Self);
  FCloseLabel.Parent := FCloseButton;
  FCloseLabel.Align := TAlignLayout.Client;
  FCloseLabel.Text := '×';
  FCloseLabel.StyledSettings := [];
  FCloseLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FCloseLabel.TextSettings.Font.Size := 9;
  FCloseLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  FCloseLabel.TextSettings.HorzAlign := TTextAlign.Center;
  FCloseLabel.TextSettings.VertAlign := TTextAlign.Center;
  FCloseLabel.HitTest := False;

  FTaskArea := TVertScrollBox.Create(Self);
  FTaskArea.Parent := FRootRect;
  FTaskArea.Position.X := PADDING;
  FTaskArea.Position.Y := PADDING + HEADER_HEIGHT + 4;
  FTaskArea.Width := PANEL_WIDTH - PADDING * 2;
  FTaskArea.Height := PANEL_HEIGHT - (PADDING * 3 + HEADER_HEIGHT + BUTTON_HEIGHT + DIVIDER_GAP);
  FTaskArea.ShowScrollBars := True;
  FTaskArea.HitTest := True;

  Divider := TLine.Create(Self);
  Divider.Parent := FRootRect;
  Divider.Position.X := PADDING;
  Divider.Position.Y := PANEL_HEIGHT - BUTTON_HEIGHT - PADDING;
  Divider.Width := PANEL_WIDTH - PADDING * 2;
  Divider.Height := 1;
  Divider.Stroke.Color := TAppTheme.BorderLight;
  Divider.HitTest := False;

  FButtonArea := TLayout.Create(Self);
  FButtonArea.Parent := FRootRect;
  FButtonArea.Position.X := PADDING;
  FButtonArea.Position.Y := PANEL_HEIGHT - BUTTON_HEIGHT - PADDING + DIVIDER_GAP;
  FButtonArea.Width := PANEL_WIDTH - PADDING * 2;
  FButtonArea.Height := BUTTON_HEIGHT;
  FButtonArea.OnDragOver := HandleDragOver;
  FButtonArea.OnDragDrop := HandleDragDrop;

  ButtonStartX := Max(0, (FButtonArea.Width - (BTN_SIZE * 3 + BTN_GAP * 2)) * 0.5);
  BuildIconButton(FBtnQuickText, ButtonStartX, 0,
    'M3,3 L21,3 L21,21 L3,21 Z M7,8 L17,8 M7,12 L17,12 M7,16 L14,16');
  BuildIconButton(FBtnQuickImage, ButtonStartX + BTN_SIZE + BTN_GAP, 0,
    'M3,4 L21,4 L21,20 L3,20 Z M5,16 L10,11 L14,15 L18,10 L21,14');
  BuildIconButton(FBtnQuickFile, ButtonStartX + (BTN_SIZE + BTN_GAP) * 2, 0,
    'M6,3 L15,3 L21,9 L21,21 L6,21 Z M15,3 L15,9 L21,9 M9,13 L18,13 M9,17 L15,17');
end;

procedure TStatusPanelFrame.AddTaskRow(const ATask: TStatusPanelTaskInfo; const ATop: Single);
var
  Row: TLayout;
  Dot: TCircle;
  NameLabel: TLabel;
  Prefix: string;
  DisplayName: string;
begin
  Row := TLayout.Create(Self);
  Row.Parent := FTaskArea.Content;
  Row.Position.X := 0;
  Row.Position.Y := ATop;
  Row.Width := FTaskArea.Width - 4;
  Row.Height := 18;
  Row.HitTest := False;

  Dot := TCircle.Create(Self);
  Dot.Parent := Row;
  Dot.Position.X := 0;
  Dot.Position.Y := 6;
  Dot.Width := 5;
  Dot.Height := 5;
  Dot.Fill.Color := StatusColor(ATask.Status);
  Dot.Stroke.Kind := TBrushKind.None;
  Dot.HitTest := False;

  NameLabel := TLabel.Create(Self);
  NameLabel.Parent := Row;
  NameLabel.Position.X := 10;
  NameLabel.Position.Y := 0;
  NameLabel.Width := Row.Width - 10;
  NameLabel.Height := 18;
  NameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  NameLabel.TextSettings.Font.Size := 9;
  if TAppTheme.IsDarkTheme then
    NameLabel.TextSettings.FontColor := $FFF8FAFC
  else
    NameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  NameLabel.TextSettings.HorzAlign := TTextAlign.Leading;
  NameLabel.TextSettings.VertAlign := TTextAlign.Center;
  NameLabel.HitTest := False;

  if ATask.TaskType = sptLocal then
    Prefix := T('StatusPanel.TaskPrefixLocal')
  else
    Prefix := T('StatusPanel.TaskPrefixRemote');

  if (Prefix = '') or
     ((ATask.TaskType = sptLocal) and SameText(Prefix, 'StatusPanel.TaskPrefixLocal')) or
     ((ATask.TaskType = sptRemote) and SameText(Prefix, 'StatusPanel.TaskPrefixRemote')) then
    if ATask.TaskType = sptLocal then
      Prefix := '[LAN] '
    else
      Prefix := '[REMOTE] ';

  DisplayName := Prefix + ATask.Name;
  NameLabel.Text := DisplayName;

  FTaskRows.Add(Row);
end;

procedure TStatusPanelFrame.SetTasks(const ATasks: TArray<TStatusPanelTaskInfo>);
const
  ROW_HEIGHT = 18;
var
  I: Integer;
  TopPos: Single;
  EmptyLabel: TLabel;
begin
  FTaskRows.Clear;

  TopPos := 0;
  for I := 0 to High(ATasks) do
  begin
    AddTaskRow(ATasks[I], TopPos);
    TopPos := TopPos + ROW_HEIGHT;
  end;

  if Length(ATasks) = 0 then
  begin
    EmptyLabel := TLabel.Create(Self);
    EmptyLabel.Parent := FTaskArea.Content;
    EmptyLabel.Align := TAlignLayout.Top;
    EmptyLabel.Height := 16;
    EmptyLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
    EmptyLabel.TextSettings.Font.Size := 9;
    if TAppTheme.IsDarkTheme then
      EmptyLabel.TextSettings.FontColor := $88E2E8F0
    else
      EmptyLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
    EmptyLabel.TextSettings.HorzAlign := TTextAlign.Leading;
    EmptyLabel.Text := T('StatusPanel.NoTasks');
    if (EmptyLabel.Text = '') or SameText(EmptyLabel.Text, 'StatusPanel.NoTasks') then
      EmptyLabel.Text := 'No tasks';
    EmptyLabel.HitTest := False;
    FTaskRows.Add(EmptyLabel);
  end;
end;

procedure TStatusPanelFrame.HandleButtonClick(Sender: TObject);
begin
  if (Sender = FBtnQuickText) and Assigned(FOnQuickText) then
    FOnQuickText(Self)
  else if (Sender = FBtnQuickImage) and Assigned(FOnQuickImage) then
    FOnQuickImage(Self)
  else if (Sender = FBtnQuickFile) and Assigned(FOnQuickFile) then
    FOnQuickFile(Self);
end;

procedure TStatusPanelFrame.HandleCloseClick(Sender: TObject);
begin
  if Assigned(FOnClose) then
    FOnClose(Self);
end;

procedure TStatusPanelFrame.HandleCloseMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button <> TMouseButton.mbLeft then
    Exit;
  // 避免拖拽逻辑抢占点击
  FMouseDown := False;
  FDragging := False;
end;

procedure TStatusPanelFrame.HandleCloseMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button <> TMouseButton.mbLeft then
    Exit;
  HandleCloseClick(Sender);
end;

procedure TStatusPanelFrame.HandlePanelMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Ctrl: TControl;
  HostForm: TCommonCustomForm;
  ClickAbs: TPointF;
  CloseTL: TPointF;
  CloseBR: TPointF;
  MinX, MaxX: Single;
  MinY, MaxY: Single;
begin
  if Button <> TMouseButton.mbLeft then
    Exit;
  if not (Sender is TControl) then
    Exit;

  Ctrl := TControl(Sender);
  if Assigned(FCloseButton) then
  begin
    ClickAbs := LocalToScreenPoint(Ctrl, PointF(X, Y));
    CloseTL := LocalToScreenPoint(FCloseButton, PointF(0, 0));
    CloseBR := LocalToScreenPoint(FCloseButton, PointF(FCloseButton.Width, FCloseButton.Height));
    MinX := Min(CloseTL.X, CloseBR.X);
    MaxX := Max(CloseTL.X, CloseBR.X);
    MinY := Min(CloseTL.Y, CloseBR.Y);
    MaxY := Max(CloseTL.Y, CloseBR.Y);
    if (ClickAbs.X >= MinX) and (ClickAbs.X <= MaxX) and
       (ClickAbs.Y >= MinY) and (ClickAbs.Y <= MaxY) then
      Exit;
  end;

  FMouseDown := True;
  FDragging := False;
  FDragStartAbs := LocalToScreenPoint(Ctrl, PointF(X, Y));
  HostForm := ResolveHostForm;
  if Assigned(HostForm) then
    FDragStartPos := PointF(HostForm.Left, HostForm.Top)
  else
    FDragStartPos := Position.Point;

end;

procedure TStatusPanelFrame.HandlePanelMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Single);
var
  Ctrl: TControl;
  CurAbs: TPointF;
  NewX, NewY: Single;
  ParentCtrl: TControl;
  HostForm: TCommonCustomForm;
  Display: TDisplay;
  Bounds: TRectF;
begin
  if not FMouseDown then
    Exit;
  if not (Sender is TControl) then
    Exit;
  if not (ssLeft in Shift) then
  begin
    FMouseDown := False;
    FDragging := False;
    Exit;
  end;

  Ctrl := TControl(Sender);
  CurAbs := LocalToScreenPoint(Ctrl, PointF(X, Y));
  if not FDragging then
  begin
    if (Abs(CurAbs.X - FDragStartAbs.X) < FDragThreshold) and
       (Abs(CurAbs.Y - FDragStartAbs.Y) < FDragThreshold) then
      Exit;
    FDragging := True;
  end;
  NewX := FDragStartPos.X + (CurAbs.X - FDragStartAbs.X);
  NewY := FDragStartPos.Y + (CurAbs.Y - FDragStartAbs.Y);

  HostForm := ResolveHostForm;
  if Assigned(HostForm) then
  begin
    Display := Screen.DisplayFromPoint(CurAbs);
    Bounds := Display.Bounds;
    NewX := EnsureRange(NewX, Bounds.Left, Bounds.Right - HostForm.Width);
    NewY := EnsureRange(NewY, Bounds.Top, Bounds.Bottom - HostForm.Height);
    HostForm.Left := Round(NewX);
    HostForm.Top := Round(NewY);
    Exit;
  end;

  if Parent is TControl then
  begin
    ParentCtrl := TControl(Parent);
    NewX := EnsureRange(NewX, 0, Max(0, ParentCtrl.Width - Width));
    NewY := EnsureRange(NewY, 0, Max(0, ParentCtrl.Height - Height));
  end;

  Position.X := NewX;
  Position.Y := NewY;
end;

procedure TStatusPanelFrame.HandlePanelMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button = TMouseButton.mbLeft then
  begin
    FMouseDown := False;
    FDragging := False;
  end;
end;

procedure TStatusPanelFrame.HandlePanelMouseLeave(Sender: TObject);
begin
  FMouseDown := False;
  FDragging := False;
end;

procedure TStatusPanelFrame.HandleDragOver(Sender: TObject; const Data: TDragObject; const Point: TPointF; var Operation: TDragOperation);
begin
  if (Length(Data.Files) > 0) or Assigned(Data.Source) then
    Operation := TDragOperation.Copy
  else
    Operation := TDragOperation.None;
end;

procedure TStatusPanelFrame.HandleDragDrop(Sender: TObject; const Data: TDragObject; const Point: TPointF);
begin
  if Assigned(FOnPanelDrop) then
    FOnPanelDrop(Self, Data);
end;

end.
