unit uFrameDeviceCard;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Effects,
  FMX.Graphics,
  FMX.Controls.Presentation, FMX.Ani, System.Skia, FMX.Skia,
  uAppTheme, uAsyncLifetime, DeepBase.i18n, uI18nText;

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
    BtnSync: TButton;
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
    FSyncEnabled: Boolean;
    FOnSyncClick: TNotifyEvent;
    FOnFilesDropped: TDeviceFilesDroppedEvent;
    // WO-003 R2: 传输状态回调来自设备运行时线程，卡片可能先被释放。闸门保证
    // 队列里的更新不再解引用已销毁的控件。
    FAsyncLifetime: IAsyncLifetime;
    procedure HandleSyncClick(Sender: TObject);
    procedure ApplyLocalizedText;
    procedure UpdateUIState;
    procedure SetIsDraggingOver(const Value: Boolean);
    procedure SetActionsEnabled(const Value: Boolean);
    procedure SetSyncEnabled(const Value: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetDeviceInfo(const ADeviceID, ADeviceName, ADeviceType, AStatus: string);
    procedure OnTransferStateChanged(const AState: string; AProgress: Single);
    procedure SetStateForTest(AState: TDeviceCardState);
    property DeviceID: string read FDeviceID;
    property DeviceName: string read FDeviceName;
    property DeviceType: string read FDeviceType;
    property DeviceStatus: string read FDeviceStatus;
    property State: TDeviceCardState read FState;
    property ActionsEnabled: Boolean read FActionsEnabled write SetActionsEnabled;
    property SyncEnabled: Boolean read FSyncEnabled write SetSyncEnabled;
    property OnSyncClick: TNotifyEvent read FOnSyncClick write FOnSyncClick;
    property OnFilesDropped: TDeviceFilesDroppedEvent read FOnFilesDropped write FOnFilesDropped;
  end;

implementation

{$R *.fmx}

constructor TFrameDeviceCard.Create(AOwner: TComponent);
begin
  inherited;
  FAsyncLifetime := TAsyncLifetime.Create(Self);
  Name := '';
  FState := dcsIdle;
  FActionsEnabled := True;
  FSyncEnabled := True;

  HoverOverlay.Visible := False;
  HoverOverlay.Opacity := 0;
  HoverOverlay.HitTest := True;
  HoverOverlay.Fill.Color := TAppTheme.Shadow;
  ShadowEffect.ShadowColor := TAppTheme.Shadow;
  DeviceNameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  DeviceNameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  DeviceStatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  DeviceStatusLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  ApplyLocalizedText;
  BtnSync.OnClick := HandleSyncClick;

  UpdateUIState;
end;

procedure TFrameDeviceCard.ApplyLocalizedText;
begin
  BtnSync.Text := Tr('DeviceCard.Sync', 'Sync');
  if (BtnSync.Text = '') or SameText(BtnSync.Text, 'DeviceCard.Sync') then
    BtnSync.Text := 'Sync';
  BtnSync.Hint := Tr('DeviceCard.SyncHint', '与这台电脑创建或管理同步');
  if (BtnSync.Hint = '') or SameText(BtnSync.Hint, 'DeviceCard.SyncHint') then
    BtnSync.Hint := 'Create or manage sync with this computer';
  BtnSync.ShowHint := True;
end;

procedure TFrameDeviceCard.SetStateForTest(AState: TDeviceCardState);
begin
  FState := AState;
  UpdateUIState;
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

procedure TFrameDeviceCard.SetSyncEnabled(const Value: Boolean);
begin
  if FSyncEnabled <> Value then
  begin
    FSyncEnabled := Value;
    UpdateUIState;
  end;
end;

procedure TFrameDeviceCard.UpdateUIState;
var
  StrokeColor: TAlphaColor;
  SyncEnabled: Boolean;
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

  SyncEnabled := FActionsEnabled and FSyncEnabled;

  BtnSync.Enabled := SyncEnabled;

  if SyncEnabled then
    BtnSync.Opacity := 1
  else
    BtnSync.Opacity := 0.45;

end;

procedure TFrameDeviceCard.FrameMouseEnter(Sender: TObject);
begin
  HoverOverlay.Visible := True;
  TAnimator.AnimateFloat(HoverOverlay, 'Opacity', 1.0, 0.15);
end;

procedure TFrameDeviceCard.FrameMouseLeave(Sender: TObject);
begin
  // 鼠标离开只撤销拖拽高亮；传输中/错误态由业务事件驱动，不能被悬停事件抹掉
  if FState = dcsDragOver then
    SetIsDraggingOver(False);
  HoverOverlay.Opacity := 0;
  HoverOverlay.Visible := False;
end;

procedure TFrameDeviceCard.FrameDragOver(Sender: TObject; const Data: TDragObject;
  const Point: TPointF; var Operation: TDragOperation);
begin
  Operation := TDragOperation.None;
end;
procedure TFrameDeviceCard.FrameDragDrop(Sender: TObject; const Data: TDragObject;
  const Point: TPointF);
begin
  SetIsDraggingOver(False);
end;
procedure TFrameDeviceCard.HandleSyncClick(Sender: TObject);
begin
  if FActionsEnabled and FSyncEnabled and Assigned(FOnSyncClick) then
    FOnSyncClick(Self);
end;

destructor TFrameDeviceCard.Destroy;
var
  Lifetime: IAsyncLifetime;
begin
  Lifetime := FAsyncLifetime;
  FAsyncLifetime := nil;
  if Assigned(Lifetime) then
    Lifetime.Detach;
  inherited;
end;

procedure TFrameDeviceCard.OnTransferStateChanged(const AState: string; AProgress: Single);
begin
  TAsyncLifetime.QueueGuarded(FAsyncLifetime,
    procedure
    begin
      if SameText(AState, 'Transferring') then
      begin
        FloatAnimationBorder.Enabled := True;
        DeviceStatusLabel.Text := Format(Tr('DeviceCard.TransferringFmt', '传输中 %.0f%%'), [AProgress * 100]);
        if SameText(DeviceStatusLabel.Text, 'DeviceCard.TransferringFmt') then
          DeviceStatusLabel.Text := Format('Transferring %.0f%%', [AProgress * 100]);
      end
      else
      begin
        FloatAnimationBorder.Enabled := False;
        DeviceStatusLabel.Text := FDeviceStatus;
      end;
    end);
end;

end.
