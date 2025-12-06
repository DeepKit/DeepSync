unit uSettingsForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.Effects,
  FMX.EditBox, FMX.SpinBox, FMX.Memo, FMX.ScrollBox,
  uAppTheme;

type
  TSettingsForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    ScrollContent: TVertScrollBox;
    LayoutSync: TLayout;
    LblSyncTitle: TLabel;
    LblParallelCopy: TLabel;
    SwitchParallelCopy: TSwitch;
    LblParallelThreads: TLabel;
    SpinParallelThreads: TSpinBox;
    LblHashCompare: TLabel;
    SwitchHashCompare: TSwitch;
    LayoutFileCopy: TLayout;
    LblFileCopyTitle: TLabel;
    LblBufferSize: TLabel;
    SpinBufferSize: TSpinBox;
    LblRetryCount: TLabel;
    SpinRetryCount: TSpinBox;
    LayoutRecycle: TLayout;
    LblRecycleTitle: TLabel;
    LblRetentionDays: TLabel;
    SpinRetentionDays: TSpinBox;
    LblCleanupInterval: TLabel;
    SpinCleanupInterval: TSpinBox;
    LayoutLog: TLayout;
    LblLogTitle: TLabel;
    LblDebugOutput: TLabel;
    SwitchDebugOutput: TSwitch;
    LblFileLogging: TLabel;
    SwitchFileLogging: TSwitch;
    LayoutButtons: TLayout;
    BtnSave: TRectangle;
    LblBtnSave: TLabel;
    BtnReset: TRectangle;
    LblBtnReset: TLabel;
    BtnCancel: TRectangle;
    LblBtnCancel: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure BtnSaveClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
  private
    {$IFDEF MSWINDOWS}
    FLblStartupTitle: TLabel;
    FLblAutoStart: TLabel;
    FSwitchAutoStart: TSwitch;
    FLayoutStartup: TLayout;
    procedure CreateStartupControls;
    {$ENDIF}
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure LoadSettings;
    procedure SaveSettings;
  public
  end;

var
  SettingsForm: TSettingsForm;

implementation

{$R *.fmx}

uses
  uAppConfig
  {$IFDEF MSWINDOWS}
  , uAutoStart
  {$ENDIF};

procedure TSettingsForm.FormCreate(Sender: TObject);
begin
  {$IFDEF MSWINDOWS}
  CreateStartupControls;
  {$ENDIF}
  ApplyTheme;
  InitializeUI;
  LoadSettings;
end;

{$IFDEF MSWINDOWS}
procedure TSettingsForm.CreateStartupControls;
begin
  // 创建启动设置布局
  FLayoutStartup := TLayout.Create(Self);
  FLayoutStartup.Parent := ScrollContent;
  FLayoutStartup.Align := TAlignLayout.Top;
  FLayoutStartup.Height := 80;
  FLayoutStartup.Position.Y := LayoutLog.Position.Y + LayoutLog.Height + 10;
  
  // 分组标题
  FLblStartupTitle := TLabel.Create(Self);
  FLblStartupTitle.Parent := FLayoutStartup;
  FLblStartupTitle.Align := TAlignLayout.Top;
  FLblStartupTitle.Height := 30;
  FLblStartupTitle.Text := '🚀 启动设置';
  FLblStartupTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblStartupTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 开机自启动标签
  FLblAutoStart := TLabel.Create(Self);
  FLblAutoStart.Parent := FLayoutStartup;
  FLblAutoStart.Position.X := 10;
  FLblAutoStart.Position.Y := 35;
  FLblAutoStart.Width := 200;
  FLblAutoStart.Text := '开机自动启动';
  FLblAutoStart.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 开机自启动开关
  FSwitchAutoStart := TSwitch.Create(Self);
  FSwitchAutoStart.Parent := FLayoutStartup;
  FSwitchAutoStart.Position.X := 220;
  FSwitchAutoStart.Position.Y := 35;
end;
{$ENDIF}

procedure TSettingsForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := $80000000;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;
  
  // 标题
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 分组标题样式
  LblSyncTitle.TextSettings.FontColor := TAppTheme.Primary;
  LblSyncTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblFileCopyTitle.TextSettings.FontColor := TAppTheme.Primary;
  LblFileCopyTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblRecycleTitle.TextSettings.FontColor := TAppTheme.Primary;
  LblRecycleTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblLogTitle.TextSettings.FontColor := TAppTheme.Primary;
  LblLogTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 标签样式
  LblParallelCopy.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblParallelThreads.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblHashCompare.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblBufferSize.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblRetryCount.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblRetentionDays.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblCleanupInterval.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblDebugOutput.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblFileLogging.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 保存按钮
  BtnSave.Fill.Color := TAppTheme.Primary;
  BtnSave.XRadius := TAppTheme.ButtonRadius;
  BtnSave.YRadius := TAppTheme.ButtonRadius;
  LblBtnSave.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 重置按钮
  BtnReset.Fill.Color := $FFF57C00;  // Orange
  BtnReset.XRadius := TAppTheme.ButtonRadius;
  BtnReset.YRadius := TAppTheme.ButtonRadius;
  LblBtnReset.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 取消按钮
  BtnCancel.Fill.Color := TAppTheme.BgInput;
  BtnCancel.Stroke.Color := TAppTheme.Border;
  BtnCancel.XRadius := TAppTheme.ButtonRadius;
  BtnCancel.YRadius := TAppTheme.ButtonRadius;
  LblBtnCancel.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TSettingsForm.InitializeUI;
begin
  LblTitle.Text := '⚙️ 应用设置';
  
  // 同步设置
  LblSyncTitle.Text := '🔄 同步设置';
  LblParallelCopy.Text := '启用并行复制';
  LblParallelThreads.Text := '并行线程数';
  LblHashCompare.Text := '启用哈希比较';
  
  // 文件复制设置
  LblFileCopyTitle.Text := '📁 文件复制';
  LblBufferSize.Text := '缓冲区大小 (MB)';
  LblRetryCount.Text := '失败重试次数';
  
  // 回收站设置
  LblRecycleTitle.Text := '🗑️ 回收站';
  LblRetentionDays.Text := '保留天数';
  LblCleanupInterval.Text := '清理间隔 (小时)';
  
  // 日志设置
  LblLogTitle.Text := '📝 日志';
  LblDebugOutput.Text := '调试输出';
  LblFileLogging.Text := '文件日志';
  
  // 按钮
  LblBtnSave.Text := '💾 保存';
  LblBtnReset.Text := '🔄 重置默认';
  LblBtnCancel.Text := '取消';
  
  // SpinBox 范围
  SpinParallelThreads.Min := 1;
  SpinParallelThreads.Max := 16;
  SpinBufferSize.Min := 1;
  SpinBufferSize.Max := 64;
  SpinRetryCount.Min := 0;
  SpinRetryCount.Max := 10;
  SpinRetentionDays.Min := 1;
  SpinRetentionDays.Max := 90;
  SpinCleanupInterval.Min := 1;
  SpinCleanupInterval.Max := 168;  // 7 days
end;

procedure TSettingsForm.LoadSettings;
var
  Config: TAppConfig;
begin
  Config := AppConfig;
  
  // 同步设置
  SwitchParallelCopy.IsChecked := Config.SyncTaskDefaults.UseParallelCopy;
  SpinParallelThreads.Value := Config.SyncTaskDefaults.ParallelCopyThreads;
  SwitchHashCompare.IsChecked := Config.SyncTaskDefaults.UseHashComparison;
  
  // 文件复制设置
  SpinBufferSize.Value := Config.FileCopy.BufferSize div (1024 * 1024);  // 转换为 MB
  SpinRetryCount.Value := Config.FileCopy.RetryCount;
  
  // 回收站设置
  SpinRetentionDays.Value := Config.RecycleBin.DefaultRetentionDays;
  SpinCleanupInterval.Value := Config.RecycleBin.CleanupIntervalHours;
  
  // 日志设置
  SwitchDebugOutput.IsChecked := Config.Log.EnableDebugOutput;
  SwitchFileLogging.IsChecked := Config.Log.EnableFileLogging;
  
  {$IFDEF MSWINDOWS}
  if Assigned(FSwitchAutoStart) then
    FSwitchAutoStart.IsChecked := TAutoStart.IsEnabled;
  {$ENDIF}
end;

procedure TSettingsForm.SaveSettings;
var
  Config: TAppConfig;
  SyncDefaults: TSyncTaskDefaults;
  FileCopyConfig: TFileCopyConfig;
  RecycleConfig: TRecycleBinConfig;
  LogConfig: TLogConfig;
begin
  Config := AppConfig;
  
  // 同步设置
  SyncDefaults := Config.SyncTaskDefaults;
  SyncDefaults.UseParallelCopy := SwitchParallelCopy.IsChecked;
  SyncDefaults.ParallelCopyThreads := Trunc(SpinParallelThreads.Value);
  SyncDefaults.UseHashComparison := SwitchHashCompare.IsChecked;
  Config.SyncTaskDefaults := SyncDefaults;
  
  // 文件复制设置
  FileCopyConfig := Config.FileCopy;
  FileCopyConfig.BufferSize := Trunc(SpinBufferSize.Value) * 1024 * 1024;  // 转换为字节
  FileCopyConfig.RetryCount := Trunc(SpinRetryCount.Value);
  Config.FileCopy := FileCopyConfig;
  
  // 回收站设置
  RecycleConfig := Config.RecycleBin;
  RecycleConfig.DefaultRetentionDays := Trunc(SpinRetentionDays.Value);
  RecycleConfig.CleanupIntervalHours := Trunc(SpinCleanupInterval.Value);
  Config.RecycleBin := RecycleConfig;
  
  // 日志设置
  LogConfig := Config.Log;
  LogConfig.EnableDebugOutput := SwitchDebugOutput.IsChecked;
  LogConfig.EnableFileLogging := SwitchFileLogging.IsChecked;
  Config.Log := LogConfig;
  
  // 保存到文件
  Config.SaveToFile;
  
  {$IFDEF MSWINDOWS}
  if Assigned(FSwitchAutoStart) then
    TAutoStart.SetEnabled(FSwitchAutoStart.IsChecked);
  {$ENDIF}
end;

procedure TSettingsForm.BtnSaveClick(Sender: TObject);
begin
  SaveSettings;
  ModalResult := mrOk;
end;

procedure TSettingsForm.BtnResetClick(Sender: TObject);
begin
  AppConfig.ResetToDefaults;
  LoadSettings;
end;

procedure TSettingsForm.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
