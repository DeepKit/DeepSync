unit uFrameDeviceCard;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Effects,
  FMX.Graphics,
  FMX.Controls.Presentation, FMX.Ani, System.Skia, FMX.Skia,
  uAppTheme, DeepBase.i18n;

type
  TDeviceCardState = (dcsIdle, dcsHover, dcsDragOver, dcsTransferring, dcsError);

  TDeviceFilesDroppedEvent = procedure(Sender: TObject;
    const AFiles: TArray<string>) of object;

  TFrameDeviceCard = class(TFrame)
    BgRectangle: TRectangle;
    ShadowEffect: TShadowEffect;
    DeviceIconSvg: TSkSvg;
    DeviceNameLabel: TLabel;
    DeviceStatusLabel: TLabel;
    HoverOverlay: TRectangle;
    BtnQuickShare: TButton;
    BtnSync: TButton;
    BtnScreenShare: TButton;
    FloatAnimationBorder: TFloatAnimation;
    procedure FrameMouseEnter(Sender: TObject);
    procedure FrameMouseLeave(Sender: TObject);
    procedure FrameDragOver(Sender: TObject; const Data: TDragObject;
      const Point: TPointF; var Operation: TDragOperation);
    procedure FrameDragDrop(Sender: TObject; const Data: TDragObject;
      const Point: TPointF);
  private
    FDeviceID: string;
    FDeviceName: string;
    FDeviceType: string;
    FDeviceStatus: string;
    FState: TDeviceCardState;
    FActionsEnabled: Boolean;
    FQuickShareEnabled: Boolean;
    FSyncEnabled: Boolean;
    FScreenShareEnabled: Boolean;
    FOnQuickShareClick: TNotifyEvent;
    FOnSyncClick: TNotifyEvent;
    FOnScreenShareClick: TNotifyEvent;
    FOnFilesDropped: TDeviceFilesDroppedEvent;
    procedure HandleQuickShareClick(Sender: TObject);
    procedure HandleSyncClick(Sender: TObject);
    procedure HandleScreenShareClick(Sender: TObject);
    procedure ApplyLocalizedText;
    procedure UpdateUIState;
    procedure SetIsDraggingOver(const Value: Boolean);
    procedure SetActionsEnabled(const Value: Boolean);
    procedure SetQuickShareEnabled(const Value: Boolean);
    procedure SetSyncEnabled(const Value: Boolean);
    procedure SetScreenShareEnabled(const Value: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetDeviceInfo(const ADeviceID, ADeviceName, ADeviceType, AStatus: string);
    procedure OnTransferStateChanged(const AState: string; AProgress: Single);
    property DeviceID: string read FDeviceID;
    property DeviceName: string read FDeviceName;
    property DeviceType: string read FDeviceType;
    property DeviceStatus: string read FDeviceStatus;
    property State: TDeviceCardState read FState;
    property ActionsEnabled: Boolean read FActionsEnabled write SetActionsEnabled;
    property QuickShareEnabled: Boolean read FQuickShareEnabled write SetQuickShareEnabled;
    property SyncEnabled: Boolean read FSyncEnabled write SetSyncEnabled;
    property ScreenShareEnabled: Boolean read FScreenShareEnabled write SetScreenShareEnabled;
    property OnQuickShareClick: TNotifyEvent read FOnQuickShareClick write FOnQuickShareClick;
    property OnSyncClick: TNotifyEvent read FOnSyncClick write FOnSyncClick;
    property OnScreenShareClick: TNotifyEvent read FOnScreenShareClick write FOnScreenShareClick;
    property OnFilesDropped: TDeviceFilesDroppedEvent read FOnFilesDropped write FOnFilesDropped;
  end;

implementation

{$R *.fmx}

constructor TFrameDeviceCard.Create(AOwner: TComponent);
begin
  inherited;
  Name := '';
  FState := dcsIdle;
  FActionsEnabled := True;
  FQuickShareEnabled := True;
  FSyncEnabled := True;
  FScreenShareEnabled := True;

  HoverOverlay.Visible := False;
  HoverOverlay.Opacity := 0;
  HoverOverlay.HitTest := True;

  ApplyLocalizedText;
  BtnQuickShare.OnClick := HandleQuickShareClick;
  BtnSync.OnClick := HandleSyncClick;
  BtnScreenShare.OnClick := HandleScreenShareClick;

  UpdateUIState;
end;

procedure TFrameDeviceCard.ApplyLocalizedText;
begin
  BtnQuickShare.Text := T('DeviceCard.QuickShare');
  if (BtnQuickShare.Text = '') or SameText(BtnQuickShare.Text, 'DeviceCard.QuickShare') then
    BtnQuickShare.Text := 'Quick';
  BtnQuickShare.Hint := T('DeviceCard.QuickShareHint');
  if (BtnQuickShare.Hint = '') or SameText(BtnQuickShare.Hint, 'DeviceCard.QuickShareHint') then
    BtnQuickShare.Hint := 'Quick share with this computer';
  BtnQuickShare.ShowHint := True;

  BtnSync.Text := T('DeviceCard.Sync');
  if (BtnSync.Text = '') or SameText(BtnSync.Text, 'DeviceCard.Sync') then
    BtnSync.Text := 'Sync';
  BtnSync.Hint := T('DeviceCard.SyncHint');
  if (BtnSync.Hint = '') or SameText(BtnSync.Hint, 'DeviceCard.SyncHint') then
    BtnSync.Hint := 'Create or manage sync with this computer';
  BtnSync.ShowHint := True;

  BtnScreenShare.Text := T('DeviceCard.ScreenShare');
  if (BtnScreenShare.Text = '') or SameText(BtnScreenShare.Text, 'DeviceCard.ScreenShare') then
    BtnScreenShare.Text := 'Share';
  BtnScreenShare.Hint := T('DeviceCard.ScreenShareHint');
  if (BtnScreenShare.Hint = '') or SameText(BtnScreenShare.Hint, 'DeviceCard.ScreenShareHint') then
    BtnScreenShare.Hint := 'Open share screen with this computer';
  BtnScreenShare.ShowHint := True;
end;

procedure TFrameDeviceCard.SetDeviceInfo(const ADeviceID, ADeviceName,
  ADeviceType, AStatus: string);
begin
  FDeviceID := ADeviceID;
  FDeviceName := ADeviceName;
  FDeviceType := ADeviceType;
  FDeviceStatus := AStatus;

  DeviceNameLabel.Text := ADeviceName;
  DeviceStatusLabel.Text := AStatus;
  ApplyLocalizedText;  // Re-apply button texts for current i18n language
  UpdateUIState;
end;

procedure TFrameDeviceCard.SetIsDraggingOver(const Value: Boolean);
var
  NewState: TDeviceCardState;
begin
  if Value then
    NewState := dcsDragOver
  else
    NewState := dcsIdle;
  if FState <> NewState then
  begin
    FState := NewState;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.SetActionsEnabled(const Value: Boolean);
begin
  if FActionsEnabled <> Value then
  begin
    FActionsEnabled := Value;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.SetQuickShareEnabled(const Value: Boolean);
begin
  if FQuickShareEnabled <> Value then
  begin
    FQuickShareEnabled := Value;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.SetSyncEnabled(const Value: Boolean);
begin
  if FSyncEnabled <> Value then
  begin
    FSyncEnabled := Value;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.SetScreenShareEnabled(const Value: Boolean);
begin
  if FScreenShareEnabled <> Value then
  begin
    FScreenShareEnabled := Value;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.UpdateUIState;
var
  StrokeColor: TAlphaColor;
  QuickEnabled: Boolean;
  SyncEnabled: Boolean;
  ScreenEnabled: Boolean;
begin
  BgRectangle.Fill.Color := TAppTheme.BgCard;
  BgRectangle.Stroke.Kind := TBrushKind.Solid;
  BgRectangle.Stroke.Thickness := 1;

  case FState of
    dcsDragOver:
    begin
      StrokeColor := TAppTheme.Primary;
      BgRectangle.Stroke.Thickness := 2;
    end;
    dcsTransferring:
    begin
      StrokeColor := TAppTheme.StatusRunning;
      BgRectangle.Stroke.Thickness := 2;
    end;
    dcsError:
    begin
      StrokeColor := TAppTheme.StatusError;
      BgRectangle.Stroke.Thickness := 2;
    end;
  else
    StrokeColor := TAppTheme.Border;
  end;

  BgRectangle.Stroke.Color := StrokeColor;

  QuickEnabled := FActionsEnabled and FQuickShareEnabled;
  SyncEnabled := FActionsEnabled and FSyncEnabled;
  ScreenEnabled := FActionsEnabled and FScreenShareEnabled;

  BtnQuickShare.Enabled := QuickEnabled;
  BtnSync.Enabled := SyncEnabled;
  BtnScreenShare.Enabled := ScreenEnabled;

  if QuickEnabled then
    BtnQuickShare.Opacity := 1
  else
    BtnQuickShare.Opacity := 0.45;

  if SyncEnabled then
    BtnSync.Opacity := 1
  else
    BtnSync.Opacity := 0.45;

  if ScreenEnabled then
    BtnScreenShare.Opacity := 1
  else
    BtnScreenShare.Opacity := 0.45;
end;

procedure TFrameDeviceCard.FrameMouseEnter(Sender: TObject);
begin
  HoverOverlay.Visible := True;
  TAnimator.AnimateFloat(HoverOverlay, 'Opacity', 1.0, 0.15);
end;

procedure TFrameDeviceCard.FrameMouseLeave(Sender: TObject);
begin
  SetIsDraggingOver(False);
  HoverOverlay.Opacity := 0;
  HoverOverlay.Visible := False;
end;

procedure TFrameDeviceCard.FrameDragOver(Sender: TObject; const Data: TDragObject;
  const Point: TPointF; var Operation: TDragOperation);
begin
  if FActionsEnabled and FQuickShareEnabled and (Length(Data.Files) > 0) then
  begin
    Operation := TDragOperation.Copy;
    SetIsDraggingOver(True);
  end
  else
    Operation := TDragOperation.None;
end;

procedure TFrameDeviceCard.FrameDragDrop(Sender: TObject; const Data: TDragObject;
  const Point: TPointF);
var
  DroppedFiles: TArray<string>;
  I: Integer;
begin
  SetIsDraggingOver(False);
  if FActionsEnabled and FQuickShareEnabled and (Length(Data.Files) > 0) then
  begin
    // Collect file paths
    SetLength(DroppedFiles, Length(Data.Files));
    for I := 0 to High(Data.Files) do
      DroppedFiles[I] := Data.Files[I];

    // Fire the OnFilesDropped event if assigned
    if Assigned(FOnFilesDropped) then
      FOnFilesDropped(Self, DroppedFiles)
    else if Assigned(FOnQuickShareClick) then
      FOnQuickShareClick(Self);
  end;
end;

procedure TFrameDeviceCard.HandleQuickShareClick(Sender: TObject);
begin
  if FActionsEnabled and FQuickShareEnabled and Assigned(FOnQuickShareClick) then
    FOnQuickShareClick(Self);
end;

procedure TFrameDeviceCard.HandleSyncClick(Sender: TObject);
begin
  if FActionsEnabled and FSyncEnabled and Assigned(FOnSyncClick) then
    FOnSyncClick(Self);
end;

procedure TFrameDeviceCard.HandleScreenShareClick(Sender: TObject);
begin
  if FActionsEnabled and FScreenShareEnabled and Assigned(FOnScreenShareClick) then
    FOnScreenShareClick(Self);
end;

procedure TFrameDeviceCard.OnTransferStateChanged(const AState: string; AProgress: Single);
var
  UpdateProc: TThreadProcedure;
begin
  UpdateProc :=
    procedure
    begin
      if SameText(AState, 'Transferring') then
      begin
        FloatAnimationBorder.Enabled := True;
        DeviceStatusLabel.Text := Format(T('DeviceCard.TransferringFmt'), [AProgress * 100]);
        if SameText(DeviceStatusLabel.Text, 'DeviceCard.TransferringFmt') then
          DeviceStatusLabel.Text := Format('Transferring %.0f%%', [AProgress * 100]);
      end
      else
      begin
        FloatAnimationBorder.Enabled := False;
        DeviceStatusLabel.Text := FDeviceStatus;
      end;
    end;
  TThread.Queue(nil, UpdateProc);
end;

end.
