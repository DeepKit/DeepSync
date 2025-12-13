unit uTaskCardFrame;

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Graphics, FMX.Controls, FMX.Forms, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Effects, FMX.Controls.Presentation,
  uAppTheme, UniBase.i18n;

type
  TTaskCardFrame = class(TFrame)
    CardRect: TRectangle;
    StatusBar: TRectangle;
    ShadowEffect: TShadowEffect;
    LayoutContent: TLayout;
    LblTitle: TLabel;
    LblSourcePath: TLabel;
    LblTargetPath: TLabel;
    ProgressBar: TProgressBar;
    LblProgress: TLabel;
    StatusBadge: TRectangle;
    LblStatus: TLabel;
    BtnAction: TRectangle;
    LblBtnAction: TLabel;
    procedure FrameResize(Sender: TObject);
    procedure BtnActionClick(Sender: TObject);
  private
    FTaskID: string;
    FTaskName: string;
    FSourcePath: string;
    FTargetPath: string;
    FStatus: TSyncStatus;
    FSyncType: TSyncType;
    FProgress: Single;
    FOnStartClick: TNotifyEvent;
    FOnPauseClick: TNotifyEvent;
    FOnDeleteClick: TNotifyEvent;
    procedure SetTaskName(const Value: string);
    procedure SetSourcePath(const Value: string);
    procedure SetTargetPath(const Value: string);
    procedure SetStatus(const Value: TSyncStatus);
    procedure SetSyncType(const Value: TSyncType);
    procedure SetProgress(const Value: Single);
    procedure UpdateStatusAppearance;
    procedure UpdateSyncTypeBadge;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ApplyTheme;
    
    property TaskID: string read FTaskID write FTaskID;
    property TaskName: string read FTaskName write SetTaskName;
    property SourcePath: string read FSourcePath write SetSourcePath;
    property TargetPath: string read FTargetPath write SetTargetPath;
    property Status: TSyncStatus read FStatus write SetStatus;
    property SyncType: TSyncType read FSyncType write SetSyncType;
    property Progress: Single read FProgress write SetProgress;
    property OnStartClick: TNotifyEvent read FOnStartClick write FOnStartClick;
    property OnPauseClick: TNotifyEvent read FOnPauseClick write FOnPauseClick;
    property OnDeleteClick: TNotifyEvent read FOnDeleteClick write FOnDeleteClick;
  end;

implementation

{$R *.fmx}

constructor TTaskCardFrame.Create(AOwner: TComponent);
begin
  inherited;
  FStatus := ssIdle;
  FSyncType := stLocal;
  FProgress := 0;
  ApplyTheme;
end;

procedure TTaskCardFrame.ApplyTheme;
begin
  // 卡片背景
  CardRect.Fill.Color := TAppTheme.BgCard;
  CardRect.XRadius := TAppTheme.CardRadius;
  CardRect.YRadius := TAppTheme.CardRadius;
  CardRect.Stroke.Kind := TBrushKind.None;
  
  // 阴影效果
  ShadowEffect.Distance := 2;
  ShadowEffect.Softness := 0.3;
  ShadowEffect.Opacity := 0.08;
  ShadowEffect.ShadowColor := TAlphaColors.Black;
  
  // 状态条
  StatusBar.XRadius := TAppTheme.CardRadius / 2;
  StatusBar.YRadius := TAppTheme.CardRadius / 2;
  StatusBar.Height := TAppTheme.StatusBarHeight;
  
  // 标题
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 16;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 路径标签
  LblSourcePath.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSourcePath.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LblSourcePath.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblTargetPath.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTargetPath.TextSettings.Font.Size := TAppTheme.FontSizeTiny;
  LblTargetPath.TextSettings.FontColor := TAppTheme.TextMuted;
  
  // 进度标签
  LblProgress.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblProgress.TextSettings.Font.Size := TAppTheme.FontSizeTiny;
  LblProgress.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 状态徽章
  StatusBadge.XRadius := 5;
  StatusBadge.YRadius := 5;
  LblStatus.TextSettings.Font.Size := 10;
  
  // 操作按钮
  BtnAction.XRadius := 5;
  BtnAction.YRadius := 5;
  LblBtnAction.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  
  UpdateStatusAppearance;
end;

procedure TTaskCardFrame.SetTaskName(const Value: string);
begin
  FTaskName := Value;
  UpdateSyncTypeBadge;
end;

procedure TTaskCardFrame.SetSourcePath(const Value: string);
begin
  FSourcePath := Value;
  LblSourcePath.Text := Value;
end;

procedure TTaskCardFrame.SetTargetPath(const Value: string);
begin
  FTargetPath := Value;
  LblTargetPath.Text := '→ ' + Value;
end;

procedure TTaskCardFrame.SetStatus(const Value: TSyncStatus);
begin
  FStatus := Value;
  UpdateStatusAppearance;
end;

procedure TTaskCardFrame.SetSyncType(const Value: TSyncType);
begin
  FSyncType := Value;
  UpdateSyncTypeBadge;
end;

procedure TTaskCardFrame.UpdateSyncTypeBadge;
begin
  // 更新标题前缀显示同步类型
  if FSyncType = stLocal then
    LblTitle.Text := '🏠 ' + FTaskName   // 局域网用房子图标
  else
    LblTitle.Text := '🌐 ' + FTaskName;  // 远程用地球图标
end;

procedure TTaskCardFrame.SetProgress(const Value: Single);
begin
  FProgress := Value;
  ProgressBar.Value := Value;
  
  if FStatus = ssRunning then
    LblProgress.Text := TFmt('TaskCard.ProgressSyncing', [Value])
  else if FStatus = ssComplete then
    LblProgress.Text := T('TaskCard.ProgressComplete')
  else if FStatus = ssPaused then
    LblProgress.Text := TFmt('TaskCard.ProgressPaused', [Value])
  else
    LblProgress.Text := '';
end;

procedure TTaskCardFrame.UpdateStatusAppearance;
var
  StatusColor: TAlphaColor;
begin
  StatusColor := TAppTheme.GetStatusColor(Ord(FStatus));
  
  // 更新状态条颜色
  StatusBar.Fill.Color := StatusColor;
  
  // 更新状态徽章
  LblStatus.Text := TAppTheme.GetStatusText(Ord(FStatus));
  
  case FStatus of
    ssRunning:
      begin
        StatusBadge.Fill.Color := $FFDCFCE7;  // 浅绿背景
        LblStatus.TextSettings.FontColor := $FF16A34A;
        BtnAction.Fill.Color := TAppTheme.BgInput;
        LblBtnAction.Text := '⏸';
        LblBtnAction.TextSettings.FontColor := TAppTheme.TextSecondary;
        ProgressBar.Visible := True;
      end;
    ssPaused:
      begin
        StatusBadge.Fill.Color := $FFFEF3C7;  // 浅橙背景
        LblStatus.TextSettings.FontColor := $FFD97706;
        BtnAction.Fill.Color := TAppTheme.BgInput;
        LblBtnAction.Text := '▶';
        LblBtnAction.TextSettings.FontColor := TAppTheme.TextSecondary;
        ProgressBar.Visible := True;
      end;
    ssComplete:
      begin
        StatusBadge.Fill.Color := $FFE0F2FE;  // 浅蓝背景
        LblStatus.TextSettings.FontColor := $FF0284C7;
        BtnAction.Fill.Color := TAppTheme.BgInput;
        LblBtnAction.Text := T('TaskCard.ActionRestart');
        LblBtnAction.TextSettings.FontColor := TAppTheme.TextSecondary;
        ProgressBar.Visible := False;
      end;
    ssError:
      begin
        StatusBadge.Fill.Color := $FFFEE2E2;  // 浅红背景
        LblStatus.TextSettings.FontColor := $FFDC2626;
        BtnAction.Fill.Color := TAppTheme.Primary;
        LblBtnAction.Text := T('TaskCard.ActionRetry');
        LblBtnAction.TextSettings.FontColor := TAppTheme.TextOnPrimary;
        ProgressBar.Visible := False;
      end;
  else // ssIdle
    begin
      StatusBadge.Fill.Color := TAppTheme.BgInput;
      LblStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
      BtnAction.Fill.Color := TAppTheme.Primary;
      LblBtnAction.Text := T('TaskCard.ActionStart');
      LblBtnAction.TextSettings.FontColor := TAppTheme.TextOnPrimary;
      ProgressBar.Visible := False;
    end;
  end;
end;

procedure TTaskCardFrame.FrameResize(Sender: TObject);
begin
  // 响应式调整
end;

procedure TTaskCardFrame.BtnActionClick(Sender: TObject);
begin
  case FStatus of
    ssRunning:
      if Assigned(FOnPauseClick) then FOnPauseClick(Self);
    ssIdle, ssPaused, ssComplete, ssError:
      if Assigned(FOnStartClick) then FOnStartClick(Self);
  end;
end;

end.
