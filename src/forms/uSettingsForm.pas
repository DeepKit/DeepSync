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
    {$ENDIF}
    // 远程同步设置
    FLayoutRemote: TLayout;
    FLblRemoteTitle: TLabel;
    FLblMyDeviceID: TLabel;
    FEditMyDeviceID: TEdit;
    FBtnCopyID: TRectangle;
    FLblBtnCopyID: TLabel;
    FLblRemoteHint: TLabel;
    {$IFDEF MSWINDOWS}
    procedure CreateStartupControls;
    {$ENDIF}
    procedure CreateRemoteControls;
    procedure BtnCopyIDClick(Sender: TObject);
    procedure LoadMyDeviceID;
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
  uAppConfig, uSyncthingAPI, uSyncthingModels
  {$IFDEF MSWINDOWS}
  , uAutoStart
  {$ENDIF}
  , FMX.Platform, System.Rtti;

procedure TSettingsForm.FormCreate(Sender: TObject);
begin
  {$IFDEF MSWINDOWS}
  CreateStartupControls;
  {$ENDIF}
  CreateRemoteControls;
  ApplyTheme;
  InitializeUI;
  LoadSettings;
  LoadMyDeviceID;
end;

procedure TSettingsForm.CreateRemoteControls;
begin
  // 创建远程同步设置布局
  FLayoutRemote := TLayout.Create(Self);
  FLayoutRemote.Parent := ScrollContent;
  FLayoutRemote.Align := TAlignLayout.Top;
  FLayoutRemote.Height := 130;
  FLayoutRemote.Position.Y := LayoutLog.Position.Y + LayoutLog.Height + 10;
  
  // 分组标题
  FLblRemoteTitle := TLabel.Create(Self);
  FLblRemoteTitle.Parent := FLayoutRemote;
  FLblRemoteTitle.Align := TAlignLayout.Top;
  FLblRemoteTitle.Height := 30;
  FLblRemoteTitle.Text := '🌐 远程同步';
  FLblRemoteTitle.StyledSettings := [];
  FLblRemoteTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblRemoteTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 本机设备ID标签
  FLblMyDeviceID := TLabel.Create(Self);
  FLblMyDeviceID.Parent := FLayoutRemote;
  FLblMyDeviceID.Position.X := 10;
  FLblMyDeviceID.Position.Y := 35;
  FLblMyDeviceID.Width := 100;
  FLblMyDeviceID.Text := '本机设备 ID';
  FLblMyDeviceID.StyledSettings := [];
  FLblMyDeviceID.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 本机设备ID输入框（只读）
  FEditMyDeviceID := TEdit.Create(Self);
  FEditMyDeviceID.Parent := FLayoutRemote;
  FEditMyDeviceID.Position.X := 10;
  FEditMyDeviceID.Position.Y := 55;
  FEditMyDeviceID.Width := 350;
  FEditMyDeviceID.Height := 28;
  FEditMyDeviceID.ReadOnly := True;
  FEditMyDeviceID.TextPrompt := '正在获取...';
  
  // 复制按钮
  FBtnCopyID := TRectangle.Create(Self);
  FBtnCopyID.Parent := FLayoutRemote;
  FBtnCopyID.Position.X := 370;
  FBtnCopyID.Position.Y := 55;
  FBtnCopyID.Width := 80;
  FBtnCopyID.Height := 28;
  FBtnCopyID.Fill.Color := TAppTheme.Primary;
  FBtnCopyID.XRadius := 6;
  FBtnCopyID.YRadius := 6;
  FBtnCopyID.OnClick := BtnCopyIDClick;
  FBtnCopyID.Cursor := crHandPoint;
  
  FLblBtnCopyID := TLabel.Create(Self);
  FLblBtnCopyID.Parent := FBtnCopyID;
  FLblBtnCopyID.Align := TAlignLayout.Client;
  FLblBtnCopyID.Text := '📋 复制';
  FLblBtnCopyID.StyledSettings := [];
  FLblBtnCopyID.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  FLblBtnCopyID.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnCopyID.HitTest := False;
  
  // 帮助说明
  FLblRemoteHint := TLabel.Create(Self);
  FLblRemoteHint.Parent := FLayoutRemote;
  FLblRemoteHint.Position.X := 10;
  FLblRemoteHint.Position.Y := 88;
  FLblRemoteHint.Width := 450;
  FLblRemoteHint.Height := 36;
  FLblRemoteHint.WordWrap := True;
  FLblRemoteHint.StyledSettings := [];
  FLblRemoteHint.TextSettings.Font.Size := 11;
  FLblRemoteHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblRemoteHint.Text := '将此 ID 分享给其他设备，对方在"设备管理"中添加后即可建立连接。' + sLineBreak +
                         '双方都需要添加对方的设备 ID 才能同步。';
end;

procedure TSettingsForm.BtnCopyIDClick(Sender: TObject);
var
  ClipboardService: IFMXClipboardService;
begin
  if FEditMyDeviceID.Text = '' then Exit;
  
  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService) then
  begin
    ClipboardService.SetClipboard(TValue.From<string>(FEditMyDeviceID.Text));
    FLblBtnCopyID.Text := '✓ 已复制';
    // 2秒后恢复
    TThread.CreateAnonymousThread(procedure
    begin
      Sleep(2000);
      TThread.Queue(nil, procedure
      begin
        if Assigned(FLblBtnCopyID) then
          FLblBtnCopyID.Text := '📋 复制';
      end);
    end).Start;
  end;
end;

procedure TSettingsForm.LoadMyDeviceID;
var
  Form: TSettingsForm;
begin
  Form := Self;
  TThread.CreateAnonymousThread(procedure
  var
    API: TSyncthingAPI;
    Status: TSTSystemStatus;
    MyID: string;
  begin
    MyID := '';
    try
      API := TSyncthingAPI.Create('http://127.0.0.1:8384', '');
      try
        if API.Connect then
        begin
          Status := API.GetSystemStatus;
          MyID := Status.MyID;
        end;
      finally
        API.Free;
      end;
    except
    end;
    
    TThread.Queue(nil, procedure
    begin
      if Assigned(Form) and Assigned(Form.FEditMyDeviceID) then
      begin
        if MyID <> '' then
          Form.FEditMyDeviceID.Text := MyID
        else
          Form.FEditMyDeviceID.TextPrompt := 'Syncthing 未运行';
      end;
    end);
  end).Start;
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
  // 初始界面使用英文，避免在翻译前出现乱码
  LblTitle.Text := '⚙️ Settings';
  
  // 同步设置
  LblSyncTitle.Text := '🔄 Sync settings';
  LblParallelCopy.Text := 'Enable parallel copy';
  LblParallelThreads.Text := 'Parallel threads';
  LblHashCompare.Text := 'Enable hash comparison';
  
  // 文件复制设置
  LblFileCopyTitle.Text := '📁 File copy';
  LblBufferSize.Text := 'Buffer size (MB)';
  LblRetryCount.Text := 'Retry count';
  
  // 回收站设置
  LblRecycleTitle.Text := '🗑️ Recycle bin';
  LblRetentionDays.Text := 'Retention days';
  LblCleanupInterval.Text := 'Cleanup interval (hours)';
  
  // 日志设置
  LblLogTitle.Text := '📝 Logs';
  LblDebugOutput.Text := 'Debug output';
  LblFileLogging.Text := 'File logging';
  
  // 按钮
  LblBtnSave.Text := '💾 Save';
  LblBtnReset.Text := '🔄 Reset defaults';
  LblBtnCancel.Text := 'Cancel';
  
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
