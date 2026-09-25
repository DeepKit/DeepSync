unit uSettingsForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants, System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.Effects,
  FMX.EditBox, FMX.SpinBox, FMX.Memo, FMX.ScrollBox, FMX.ListBox, FMX.TabControl,
  uAppTheme, uFormStateBinder;

type
  TSettingsForm = class;
  TSettingsFormSafeProc = reference to procedure(ASettingsForm: TSettingsForm);

  ISettingsFormAsyncRef = interface
    ['{3D1EA4BE-7A6B-4D6C-B07A-717530F8C23A}']
    procedure Detach;
    function TryGetOwner(out AOwner: TSettingsForm): Boolean;
    procedure Queue(const AProc: TSettingsFormSafeProc);
  end;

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
    LblLogInterval: TLabel;
    SpinLogInterval: TSpinBox;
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
    FAsyncRef: ISettingsFormAsyncRef;
    FIsDestroying: Boolean;
    FSettingsTabs: TTabControl;
    FTabGeneral: TTabItem;
    FTabRemote: TTabItem;
    FTabAppearance: TTabItem;
    FGeneralSurface: TRectangle;
    FRemoteSurface: TRectangle;
    FAppearanceSurface: TRectangle;
    FRemoteScroll: TVertScrollBox;
    FAppearanceScroll: TVertScrollBox;
    {$IFDEF MSWINDOWS}
    FTabStartup: TTabItem;
    FStartupSurface: TRectangle;
    FStartupScroll: TVertScrollBox;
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
    FBtnShowQR: TRectangle;
    FLblBtnShowQR: TLabel;
    FLblSyncthingPath: TLabel;
    FEditSyncthingPath: TEdit;
    FBtnBrowseSyncthing: TRectangle;
    FLblBtnBrowseSyncthing: TLabel;
    FBtnRunSyncthing: TRectangle;
    FLblBtnRunSyncthing: TLabel;
    FLblWebRTCSignalingURL: TLabel;
    FEditWebRTCSignalingURL: TEdit;
    FLblRemoteHint: TLabel;
    FLblRemoteProxyTitle: TLabel;
    FLblRemoteProxyShareEnabled: TLabel;
    FSwitchRemoteProxyShareEnabled: TSwitch;
    FLblRemoteProxyShareTarget: TLabel;
    FEditRemoteProxyShareHost: TEdit;
    FEditRemoteProxySharePort: TEdit;
    FLblRemoteProxyClientEnabled: TLabel;
    FSwitchRemoteProxyClientEnabled: TSwitch;
    FLblRemoteProxyClientDeviceID: TLabel;
    FEditRemoteProxyClientDeviceID: TEdit;
    FLblRemoteProxyListen: TLabel;
    FEditRemoteProxyListenHost: TEdit;
    FEditRemoteProxyListenPort: TEdit;
    FLblRemoteProxyTunnelPort: TLabel;
    FEditRemoteProxyTunnelPort: TEdit;
    FLblRemoteProxyHint: TLabel;
    // 快传设置
    FLayoutQuickShare: TLayout;
    FLblQuickShareTitle: TLabel;
    FLblSoundNotification: TLabel;
    FSwitchSoundNotification: TSwitch;
    FLblE2EEncryption: TLabel;
    FSwitchE2EEncryption: TSwitch;
    FLblE2EKey: TLabel;
    FEditE2EKey: TEdit;
    FBtnGenerateKey: TRectangle;
    FLblBtnGenerateKey: TLabel;
    FLblE2EHint: TLabel;
    // 语言设置
    FLayoutLanguage: TLayout;
    FLblLanguageTitle: TLabel;
    FLblLanguage: TLabel;
    FCboLanguage: TComboBox;
    FLblFollowSystem: TLabel;
    FSwitchFollowSystem: TSwitch;
    // 主题设置
    FLayoutTheme: TLayout;
    FLblThemeTitle: TLabel;
    FLblThemeMode: TLabel;
    FCboThemeMode: TComboBox;
    FLayoutDisplay: TLayout;
    FLblDisplayTitle: TLabel;
    FLblDeviceView: TLabel;
    FLblDeviceViewHint: TLabel;
    FCboDeviceView: TComboBox;
    {$IFDEF MSWINDOWS}
    procedure CreateStartupControls;
    {$ENDIF}
    procedure CreateRemoteControls;
    procedure CreateQuickShareControls;
    procedure CreateLanguageControls;
    procedure CreateThemeControls;
    procedure CreateDisplayControls;
    procedure BtnCopyIDClick(Sender: TObject);
    procedure BtnShowQRClick(Sender: TObject);
    procedure BtnBrowseSyncthingClick(Sender: TObject);
    procedure BtnRunSyncthingClick(Sender: TObject);
    procedure BtnGenerateKeyClick(Sender: TObject);
    procedure SwitchFollowSystemSwitch(Sender: TObject);
    procedure LoadMyDeviceID;
    procedure LoadMyDeviceIDAsync(const APreferredSyncthingPath: string = '');
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure ApplyLocalizedText;
    procedure HandleLanguageChanged(Sender: TObject);
    procedure ConfigureWindowLayout;
    procedure CreateCategoryTabs;
    function CreateTabSurface(ATab: TTabItem): TRectangle;
    function CreateTabScrollBox(ATab: TTabItem; out ASurface: TRectangle): TVertScrollBox;
    procedure LoadSettings;
    procedure SaveSettings;
    procedure LoadLanguageSettings;
    procedure SaveLanguageSettings;
    procedure LoadThemeSettings;
    procedure SaveThemeSettings;
    procedure LoadDisplaySettings;
    procedure SaveDisplaySettings;
    procedure DetachAsyncRef;
    function GetAsyncRef: ISettingsFormAsyncRef;
  public
    destructor Destroy; override;
  end;

var
  SettingsForm: TSettingsForm;

implementation

{$R *.fmx}

uses
  uAppConfig, uSyncthingAPI, uSyncthingModels, uSyncthingProcess, uQRCode, uQuickShareCrypto,
  uRemoteProxyTunnel
  {$IFDEF MSWINDOWS}
  , uAutoStart
  {$ENDIF}
  , FMX.Platform, System.Rtti, DeepBase.i18n, DeepBase.Config, DeepBase.Manager,
  FMX.DialogService;

type
  /// <summary>语言下拉选项：语言代码 + 本国显示名（endonym）</summary>
  TLanguageOption = record
    Code: string;
    DisplayName: string;
  end;

const
  /// <summary>全部 20 个语言包（与 I18nTexts 的 LangCode 对齐），顺序即下拉顺序</summary>
  CLanguageOptions: array[0..19] of TLanguageOption = (
    (Code: 'zh-CN'; DisplayName: '简体中文'),
    (Code: 'en-US'; DisplayName: 'English (US)'),
    (Code: 'zh-TW'; DisplayName: '繁體中文'),
    (Code: 'ja-JP'; DisplayName: '日本語'),
    (Code: 'ko-KR'; DisplayName: '한국어'),
    (Code: 'de-DE'; DisplayName: 'Deutsch'),
    (Code: 'fr-FR'; DisplayName: 'Français'),
    (Code: 'es-ES'; DisplayName: 'Español'),
    (Code: 'it-IT'; DisplayName: 'Italiano'),
    (Code: 'pt-BR'; DisplayName: 'Português (Brasil)'),
    (Code: 'ru-RU'; DisplayName: 'Русский'),
    (Code: 'ar-SA'; DisplayName: 'العربية'),
    (Code: 'nl-NL'; DisplayName: 'Nederlands'),
    (Code: 'pl-PL'; DisplayName: 'Polski'),
    (Code: 'sv-SE'; DisplayName: 'Svenska'),
    (Code: 'th-TH'; DisplayName: 'ไทย'),
    (Code: 'tr-TR'; DisplayName: 'Türkçe'),
    (Code: 'vi-VN'; DisplayName: 'Tiếng Việt'),
    (Code: 'hi-IN'; DisplayName: 'हिन्दी'),
    (Code: 'id-ID'; DisplayName: 'Bahasa Indonesia')
  );

type
  TSettingsFormAsyncRef = class(TInterfacedObject, ISettingsFormAsyncRef)
  private
    FOwner: TSettingsForm;
  public
    constructor Create(AOwner: TSettingsForm);
    procedure Detach;
    function TryGetOwner(out AOwner: TSettingsForm): Boolean;
    procedure Queue(const AProc: TSettingsFormSafeProc);
  end;

function LanguageOptionIndex(const ALangCode: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := Low(CLanguageOptions) to High(CLanguageOptions) do
    if SameText(CLanguageOptions[I].Code, ALangCode) then
    begin
      Result := I;
      Exit;
    end;
end;

constructor TSettingsFormAsyncRef.Create(AOwner: TSettingsForm);
begin
  inherited Create;
  FOwner := AOwner;
end;

procedure TSettingsFormAsyncRef.Detach;
begin
  TMonitor.Enter(Self);
  try
    FOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

function TSettingsFormAsyncRef.TryGetOwner(out AOwner: TSettingsForm): Boolean;
begin
  TMonitor.Enter(Self);
  try
    AOwner := FOwner;
    Result := Assigned(AOwner) and
      not (csDestroying in AOwner.ComponentState) and
      not AOwner.FIsDestroying;
    if not Result then
      AOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TSettingsFormAsyncRef.Queue(const AProc: TSettingsFormSafeProc);
var
  AsyncRef: ISettingsFormAsyncRef;
begin
  if not Assigned(AProc) then
    Exit;

  AsyncRef := Self;
  TThread.ForceQueue(nil,
    procedure
    var
      SettingsFormRef: TSettingsForm;
    begin
      if AsyncRef.TryGetOwner(SettingsFormRef) then
        AProc(SettingsFormRef);
    end);
end;

function Tr(const Key, Fallback: string): string;
begin
  Result := T(Key);
  if SameText(Result, Key) or (Trim(Result) = '') then
    Result := Fallback;
end;

procedure TSettingsForm.FormCreate(Sender: TObject);
begin
  FIsDestroying := False;
  ConfigureWindowLayout;
  CreateCategoryTabs;
  {$IFDEF MSWINDOWS}
  CreateStartupControls;
  {$ENDIF}
  CreateRemoteControls;
  CreateQuickShareControls;
  CreateLanguageControls;
  CreateThemeControls;
  CreateDisplayControls;
  ApplyTheme;
  InitializeUI;
  LoadSettings;

  // Live language refresh: re-apply UI text when the language changes.
  var UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized then
  begin
    UB.I18n.UnsubscribeLanguageChange(HandleLanguageChanged);
    UB.I18n.SubscribeLanguageChange(HandleLanguageChanged);
  end;

  // 记住设置窗口的尺寸/位置（同样落 ConfigDB，不新增配置文件）。
  // 放在 ConfigureWindowLayout 之后，避免它把面板按默认尺寸排好又被恢复值打断。
  BindFormState(Self, 'SettingsForm');
end;

destructor TSettingsForm.Destroy;
begin
  FIsDestroying := True;
  var UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized then
    UB.I18n.UnsubscribeLanguageChange(HandleLanguageChanged);
  DetachAsyncRef;
  inherited;
end;

procedure TSettingsForm.DetachAsyncRef;
var
  AsyncRef: ISettingsFormAsyncRef;
begin
  AsyncRef := FAsyncRef;
  FAsyncRef := nil;
  if Assigned(AsyncRef) then
    AsyncRef.Detach;
end;

function TSettingsForm.GetAsyncRef: ISettingsFormAsyncRef;
begin
  Result := FAsyncRef;
  if not Assigned(Result) then
  begin
    Result := TSettingsFormAsyncRef.Create(Self);
    FAsyncRef := Result;
  end;
end;

procedure TSettingsForm.ConfigureWindowLayout;
begin
  ClientWidth := 620;
  ClientHeight := 500;
  LayoutContent.Width := 580;
  LayoutContent.Height := 460;
end;

function TSettingsForm.CreateTabSurface(ATab: TTabItem): TRectangle;
begin
  Result := TRectangle.Create(Self);
  Result.Parent := ATab;
  Result.Align := TAlignLayout.Client;
  Result.Stored := False;
  Result.Stroke.Kind := TBrushKind.None;
  Result.Fill.Color := TAppTheme.BgCard;
end;

function TSettingsForm.CreateTabScrollBox(ATab: TTabItem;
  out ASurface: TRectangle): TVertScrollBox;
begin
  ASurface := CreateTabSurface(ATab);
  Result := TVertScrollBox.Create(Self);
  Result.Parent := ASurface;
  Result.Align := TAlignLayout.Client;
  Result.Stored := False;
end;

procedure TSettingsForm.CreateCategoryTabs;
begin
  FSettingsTabs := TTabControl.Create(Self);
  FSettingsTabs.Parent := RectPanel;
  FSettingsTabs.Align := TAlignLayout.Client;
  FSettingsTabs.Margins.Left := 20;
  FSettingsTabs.Margins.Top := 10;
  FSettingsTabs.Margins.Right := 20;
  FSettingsTabs.Margins.Bottom := 70;
  FSettingsTabs.Stored := False;

  FTabGeneral := TTabItem.Create(Self);
  FTabGeneral.Parent := FSettingsTabs;
  FTabGeneral.Stored := False;
  FTabGeneral.Text := Tr('Settings.SyncSection', 'Sync');

  FTabRemote := TTabItem.Create(Self);
  FTabRemote.Parent := FSettingsTabs;
  FTabRemote.Stored := False;
  FTabRemote.Text := Tr('Settings.RemoteSection', 'Remote');

  FTabAppearance := TTabItem.Create(Self);
  FTabAppearance.Parent := FSettingsTabs;
  FTabAppearance.Stored := False;
  FTabAppearance.Text := Tr('Settings.ThemeMode', 'Appearance');

  {$IFDEF MSWINDOWS}
  FTabStartup := TTabItem.Create(Self);
  FTabStartup.Parent := FSettingsTabs;
  FTabStartup.Stored := False;
  FTabStartup.Text := Tr('Settings.StartupSection', 'Startup');
  {$ENDIF}

  FGeneralSurface := CreateTabSurface(FTabGeneral);
  ScrollContent.Parent := FGeneralSurface;
  ScrollContent.Align := TAlignLayout.Client;
  ScrollContent.Stored := False;
  ScrollContent.Margins.Left := 0;
  ScrollContent.Margins.Top := 0;
  ScrollContent.Margins.Right := 0;
  ScrollContent.Margins.Bottom := 0;

  FRemoteScroll := CreateTabScrollBox(FTabRemote, FRemoteSurface);
  FAppearanceScroll := CreateTabScrollBox(FTabAppearance, FAppearanceSurface);
  {$IFDEF MSWINDOWS}
  FStartupScroll := CreateTabScrollBox(FTabStartup, FStartupSurface);
  {$ENDIF}

  FSettingsTabs.ActiveTab := FTabGeneral;
  LblTitle.BringToFront;
  LayoutButtons.BringToFront;
end;

procedure TSettingsForm.CreateRemoteControls;
begin
  // 创建远程同步设置布局
  FLayoutRemote := TLayout.Create(Self);
  if Assigned(FRemoteScroll) then
    FLayoutRemote.Parent := FRemoteScroll
  else
    FLayoutRemote.Parent := ScrollContent;
  FLayoutRemote.Align := TAlignLayout.Top;
  FLayoutRemote.Height := 550;
  FLayoutRemote.Margins.Bottom := 12;
  
  // 分组标题
  FLblRemoteTitle := TLabel.Create(Self);
  FLblRemoteTitle.Parent := FLayoutRemote;
  FLblRemoteTitle.Align := TAlignLayout.Top;
  FLblRemoteTitle.Height := 30;
  FLblRemoteTitle.Text := '🌐 ' + T('Settings.RemoteSection');
  FLblRemoteTitle.StyledSettings := [];
  FLblRemoteTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblRemoteTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 本机设备ID标签
  FLblMyDeviceID := TLabel.Create(Self);
  FLblMyDeviceID.Parent := FLayoutRemote;
  FLblMyDeviceID.Position.X := 10;
  FLblMyDeviceID.Position.Y := 35;
  FLblMyDeviceID.Width := 100;
  FLblMyDeviceID.Text := T('Settings.MyDeviceID');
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
  FEditMyDeviceID.TextPrompt := T('Settings.MyDeviceIDUnavailable');
  
  // 复制按钮
  FBtnCopyID := TRectangle.Create(Self);
  FBtnCopyID.Parent := FLayoutRemote;
  FBtnCopyID.Position.X := 370;
  FBtnCopyID.Position.Y := 55;
  FBtnCopyID.Width := 60;
  FBtnCopyID.Height := 28;
  FBtnCopyID.Fill.Color := TAppTheme.Primary;
  FBtnCopyID.XRadius := 6;
  FBtnCopyID.YRadius := 6;
  FBtnCopyID.OnClick := BtnCopyIDClick;
  FBtnCopyID.Cursor := crHandPoint;
  
  FLblBtnCopyID := TLabel.Create(Self);
  FLblBtnCopyID.Parent := FBtnCopyID;
  FLblBtnCopyID.Align := TAlignLayout.Client;
  FLblBtnCopyID.Text := '📋 ' + T('Settings.CopyID');
  FLblBtnCopyID.StyledSettings := [];
  FLblBtnCopyID.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  FLblBtnCopyID.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnCopyID.HitTest := False;
  
  // QR码按钮
  FBtnShowQR := TRectangle.Create(Self);
  FBtnShowQR.Parent := FLayoutRemote;
  FBtnShowQR.Position.X := 435;
  FBtnShowQR.Position.Y := 55;
  FBtnShowQR.Width := 60;
  FBtnShowQR.Height := 28;
  FBtnShowQR.Fill.Color := TAppTheme.BgInput;
  FBtnShowQR.Stroke.Color := TAppTheme.Border;
  FBtnShowQR.XRadius := 6;
  FBtnShowQR.YRadius := 6;
  FBtnShowQR.OnClick := BtnShowQRClick;
  FBtnShowQR.Cursor := crHandPoint;
  
  FLblBtnShowQR := TLabel.Create(Self);
  FLblBtnShowQR.Parent := FBtnShowQR;
  FLblBtnShowQR.Align := TAlignLayout.Client;
  FLblBtnShowQR.Text := T('Settings.ShowQR');
  FLblBtnShowQR.StyledSettings := [];
  FLblBtnShowQR.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblBtnShowQR.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnShowQR.HitTest := False;
  
  // Syncthing 路径
  FLblSyncthingPath := TLabel.Create(Self);
  FLblSyncthingPath.Parent := FLayoutRemote;
  FLblSyncthingPath.Position.X := 10;
  FLblSyncthingPath.Position.Y := 90;
  FLblSyncthingPath.Width := 160;
  FLblSyncthingPath.StyledSettings := [];
  FLblSyncthingPath.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblSyncthingPath.Text := T('Settings.SyncthingPath');

  FEditSyncthingPath := TEdit.Create(Self);
  FEditSyncthingPath.Parent := FLayoutRemote;
  FEditSyncthingPath.Position.X := 10;
  FEditSyncthingPath.Position.Y := 110;
  FEditSyncthingPath.Width := 350;
  FEditSyncthingPath.Height := 28;
  FEditSyncthingPath.TextPrompt := T('Settings.SyncthingPathHint');

  FBtnBrowseSyncthing := TRectangle.Create(Self);
  FBtnBrowseSyncthing.Parent := FLayoutRemote;
  FBtnBrowseSyncthing.Position.X := 370;
  FBtnBrowseSyncthing.Position.Y := 110;
  FBtnBrowseSyncthing.Width := 60;
  FBtnBrowseSyncthing.Height := 28;
  FBtnBrowseSyncthing.Fill.Color := TAppTheme.BgInput;
  FBtnBrowseSyncthing.Stroke.Color := TAppTheme.Border;
  FBtnBrowseSyncthing.XRadius := 6;
  FBtnBrowseSyncthing.YRadius := 6;
  FBtnBrowseSyncthing.OnClick := BtnBrowseSyncthingClick;
  FBtnBrowseSyncthing.Cursor := crHandPoint;

  FLblBtnBrowseSyncthing := TLabel.Create(Self);
  FLblBtnBrowseSyncthing.Parent := FBtnBrowseSyncthing;
  FLblBtnBrowseSyncthing.Align := TAlignLayout.Client;
  FLblBtnBrowseSyncthing.StyledSettings := [];
  FLblBtnBrowseSyncthing.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblBtnBrowseSyncthing.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnBrowseSyncthing.HitTest := False;
  FLblBtnBrowseSyncthing.Text := T('Common.Browse');

  FBtnRunSyncthing := TRectangle.Create(Self);
  FBtnRunSyncthing.Parent := FLayoutRemote;
  FBtnRunSyncthing.Position.X := 435;
  FBtnRunSyncthing.Position.Y := 110;
  FBtnRunSyncthing.Width := 60;
  FBtnRunSyncthing.Height := 28;
  FBtnRunSyncthing.Fill.Color := TAppTheme.Primary;
  FBtnRunSyncthing.XRadius := 6;
  FBtnRunSyncthing.YRadius := 6;
  FBtnRunSyncthing.OnClick := BtnRunSyncthingClick;
  FBtnRunSyncthing.Cursor := crHandPoint;

  FLblBtnRunSyncthing := TLabel.Create(Self);
  FLblBtnRunSyncthing.Parent := FBtnRunSyncthing;
  FLblBtnRunSyncthing.Align := TAlignLayout.Client;
  FLblBtnRunSyncthing.StyledSettings := [];
  FLblBtnRunSyncthing.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  FLblBtnRunSyncthing.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnRunSyncthing.HitTest := False;
  FLblBtnRunSyncthing.Text := Tr('Settings.RunSyncthing', '运行');

  FLblWebRTCSignalingURL := TLabel.Create(Self);
  FLblWebRTCSignalingURL.Parent := FLayoutRemote;
  FLblWebRTCSignalingURL.Position.X := 10;
  FLblWebRTCSignalingURL.Position.Y := 145;
  FLblWebRTCSignalingURL.Width := 220;
  FLblWebRTCSignalingURL.StyledSettings := [];
  FLblWebRTCSignalingURL.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblWebRTCSignalingURL.Text := Tr('Settings.WebRTCSignalingURL', 'WebRTC Signaling URL');

  FEditWebRTCSignalingURL := TEdit.Create(Self);
  FEditWebRTCSignalingURL.Parent := FLayoutRemote;
  FEditWebRTCSignalingURL.Position.X := 10;
  FEditWebRTCSignalingURL.Position.Y := 165;
  FEditWebRTCSignalingURL.Width := 485;
  FEditWebRTCSignalingURL.Height := 28;
  FEditWebRTCSignalingURL.TextPrompt :=
    Tr('Settings.WebRTCSignalingURLHint', 'Optional, e.g. http://127.0.0.1:8080');

  // 帮助说明
  FLblRemoteHint := TLabel.Create(Self);
  FLblRemoteHint.Parent := FLayoutRemote;
  FLblRemoteHint.Position.X := 10;
  FLblRemoteHint.Position.Y := 198;
  FLblRemoteHint.Width := 450;
  FLblRemoteHint.Height := 36;
  FLblRemoteHint.WordWrap := True;
  FLblRemoteHint.StyledSettings := [];
  FLblRemoteHint.TextSettings.Font.Size := 11;
  FLblRemoteHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblRemoteHint.Text := T('Settings.RemoteHint');

  FLblRemoteProxyTitle := TLabel.Create(Self);
  FLblRemoteProxyTitle.Parent := FLayoutRemote;
  FLblRemoteProxyTitle.Position.X := 10;
  FLblRemoteProxyTitle.Position.Y := 246;
  FLblRemoteProxyTitle.Width := 320;
  FLblRemoteProxyTitle.Height := 24;
  FLblRemoteProxyTitle.StyledSettings := [];
  FLblRemoteProxyTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblRemoteProxyTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  FLblRemoteProxyTitle.Text := Tr('Settings.RemoteProxySection', 'Remote proxy tunnel (preview)');

  FLblRemoteProxyShareEnabled := TLabel.Create(Self);
  FLblRemoteProxyShareEnabled.Parent := FLayoutRemote;
  FLblRemoteProxyShareEnabled.Position.X := 10;
  FLblRemoteProxyShareEnabled.Position.Y := 276;
  FLblRemoteProxyShareEnabled.Width := 210;
  FLblRemoteProxyShareEnabled.Text := Tr('Settings.RemoteProxyShareEnabled', 'Share this computer proxy');
  FLblRemoteProxyShareEnabled.StyledSettings := [];
  FLblRemoteProxyShareEnabled.TextSettings.FontColor := TAppTheme.TextPrimary;

  FSwitchRemoteProxyShareEnabled := TSwitch.Create(Self);
  FSwitchRemoteProxyShareEnabled.Parent := FLayoutRemote;
  FSwitchRemoteProxyShareEnabled.Position.X := 220;
  FSwitchRemoteProxyShareEnabled.Position.Y := 276;

  FLblRemoteProxyShareTarget := TLabel.Create(Self);
  FLblRemoteProxyShareTarget.Parent := FLayoutRemote;
  FLblRemoteProxyShareTarget.Position.X := 10;
  FLblRemoteProxyShareTarget.Position.Y := 306;
  FLblRemoteProxyShareTarget.Width := 240;
  FLblRemoteProxyShareTarget.Text := Tr('Settings.RemoteProxyShareTarget', 'Local proxy on this PC');
  FLblRemoteProxyShareTarget.StyledSettings := [];
  FLblRemoteProxyShareTarget.TextSettings.FontColor := TAppTheme.TextPrimary;

  FEditRemoteProxyShareHost := TEdit.Create(Self);
  FEditRemoteProxyShareHost.Parent := FLayoutRemote;
  FEditRemoteProxyShareHost.Position.X := 10;
  FEditRemoteProxyShareHost.Position.Y := 326;
  FEditRemoteProxyShareHost.Width := 320;
  FEditRemoteProxyShareHost.Height := 28;
  FEditRemoteProxyShareHost.TextPrompt := Tr('Settings.RemoteProxyHostHint', '127.0.0.1');

  FEditRemoteProxySharePort := TEdit.Create(Self);
  FEditRemoteProxySharePort.Parent := FLayoutRemote;
  FEditRemoteProxySharePort.Position.X := 338;
  FEditRemoteProxySharePort.Position.Y := 326;
  FEditRemoteProxySharePort.Width := 72;
  FEditRemoteProxySharePort.Height := 28;
  FEditRemoteProxySharePort.TextPrompt := TRemoteProxySettings.DefaultShareTargetPort.ToString;

  FLblRemoteProxyClientEnabled := TLabel.Create(Self);
  FLblRemoteProxyClientEnabled.Parent := FLayoutRemote;
  FLblRemoteProxyClientEnabled.Position.X := 10;
  FLblRemoteProxyClientEnabled.Position.Y := 362;
  FLblRemoteProxyClientEnabled.Width := 210;
  FLblRemoteProxyClientEnabled.Text := Tr('Settings.RemoteProxyClientEnabled', 'Use another computer proxy');
  FLblRemoteProxyClientEnabled.StyledSettings := [];
  FLblRemoteProxyClientEnabled.TextSettings.FontColor := TAppTheme.TextPrimary;

  FSwitchRemoteProxyClientEnabled := TSwitch.Create(Self);
  FSwitchRemoteProxyClientEnabled.Parent := FLayoutRemote;
  FSwitchRemoteProxyClientEnabled.Position.X := 220;
  FSwitchRemoteProxyClientEnabled.Position.Y := 362;

  FLblRemoteProxyClientDeviceID := TLabel.Create(Self);
  FLblRemoteProxyClientDeviceID.Parent := FLayoutRemote;
  FLblRemoteProxyClientDeviceID.Position.X := 10;
  FLblRemoteProxyClientDeviceID.Position.Y := 392;
  FLblRemoteProxyClientDeviceID.Width := 240;
  FLblRemoteProxyClientDeviceID.Text := Tr('Settings.RemoteProxyClientDeviceID', 'Target device ID');
  FLblRemoteProxyClientDeviceID.StyledSettings := [];
  FLblRemoteProxyClientDeviceID.TextSettings.FontColor := TAppTheme.TextPrimary;

  FEditRemoteProxyClientDeviceID := TEdit.Create(Self);
  FEditRemoteProxyClientDeviceID.Parent := FLayoutRemote;
  FEditRemoteProxyClientDeviceID.Position.X := 10;
  FEditRemoteProxyClientDeviceID.Position.Y := 412;
  FEditRemoteProxyClientDeviceID.Width := 400;
  FEditRemoteProxyClientDeviceID.Height := 28;
  FEditRemoteProxyClientDeviceID.TextPrompt := Tr('Settings.RemoteProxyDeviceIDHint', 'Paste the device ID of the proxy host');

  FLblRemoteProxyListen := TLabel.Create(Self);
  FLblRemoteProxyListen.Parent := FLayoutRemote;
  FLblRemoteProxyListen.Position.X := 10;
  FLblRemoteProxyListen.Position.Y := 446;
  FLblRemoteProxyListen.Width := 280;
  FLblRemoteProxyListen.Text := Tr('Settings.RemoteProxyListen', 'Local expose address on this PC');
  FLblRemoteProxyListen.StyledSettings := [];
  FLblRemoteProxyListen.TextSettings.FontColor := TAppTheme.TextPrimary;

  FEditRemoteProxyListenHost := TEdit.Create(Self);
  FEditRemoteProxyListenHost.Parent := FLayoutRemote;
  FEditRemoteProxyListenHost.Position.X := 10;
  FEditRemoteProxyListenHost.Position.Y := 466;
  FEditRemoteProxyListenHost.Width := 180;
  FEditRemoteProxyListenHost.Height := 28;
  FEditRemoteProxyListenHost.TextPrompt := Tr('Settings.RemoteProxyHostHint', '127.0.0.1');

  FEditRemoteProxyListenPort := TEdit.Create(Self);
  FEditRemoteProxyListenPort.Parent := FLayoutRemote;
  FEditRemoteProxyListenPort.Position.X := 198;
  FEditRemoteProxyListenPort.Position.Y := 466;
  FEditRemoteProxyListenPort.Width := 72;
  FEditRemoteProxyListenPort.Height := 28;
  FEditRemoteProxyListenPort.TextPrompt := TRemoteProxySettings.DefaultClientListenPort.ToString;

  FLblRemoteProxyTunnelPort := TLabel.Create(Self);
  FLblRemoteProxyTunnelPort.Parent := FLayoutRemote;
  FLblRemoteProxyTunnelPort.Position.X := 278;
  FLblRemoteProxyTunnelPort.Position.Y := 446;
  FLblRemoteProxyTunnelPort.Width := 132;
  FLblRemoteProxyTunnelPort.Text := Tr('Settings.RemoteProxyTunnelPort', 'Tunnel port');
  FLblRemoteProxyTunnelPort.StyledSettings := [];
  FLblRemoteProxyTunnelPort.TextSettings.FontColor := TAppTheme.TextPrimary;

  FEditRemoteProxyTunnelPort := TEdit.Create(Self);
  FEditRemoteProxyTunnelPort.Parent := FLayoutRemote;
  FEditRemoteProxyTunnelPort.Position.X := 278;
  FEditRemoteProxyTunnelPort.Position.Y := 466;
  FEditRemoteProxyTunnelPort.Width := 72;
  FEditRemoteProxyTunnelPort.Height := 28;
  FEditRemoteProxyTunnelPort.TextPrompt := TRemoteProxySettings.DefaultTunnelPort.ToString;

  FLblRemoteProxyHint := TLabel.Create(Self);
  FLblRemoteProxyHint.Parent := FLayoutRemote;
  FLblRemoteProxyHint.Position.X := 10;
  FLblRemoteProxyHint.Position.Y := 498;
  FLblRemoteProxyHint.Width := 470;
  FLblRemoteProxyHint.Height := 42;
  FLblRemoteProxyHint.WordWrap := True;
  FLblRemoteProxyHint.StyledSettings := [];
  FLblRemoteProxyHint.TextSettings.Font.Size := 11;
  FLblRemoteProxyHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblRemoteProxyHint.Text := Tr('Settings.RemoteProxyHint',
    'The proxy host shares its local proxy, and the consumer host exposes a local TCP port for your split-routing proxy app. v1 only forwards TCP and is not a VPN.');
end;

procedure TSettingsForm.CreateQuickShareControls;
begin
  // 创建快传设置布局
  FLayoutQuickShare := TLayout.Create(Self);
  if Assigned(FRemoteScroll) then
    FLayoutQuickShare.Parent := FRemoteScroll
  else
    FLayoutQuickShare.Parent := ScrollContent;
  FLayoutQuickShare.Align := TAlignLayout.Top;
  FLayoutQuickShare.Height := 180;  // 增加高度以容纳 E2E 设置
  FLayoutQuickShare.Margins.Bottom := 12;
  
  // 分组标题
  FLblQuickShareTitle := TLabel.Create(Self);
  FLblQuickShareTitle.Parent := FLayoutQuickShare;
  FLblQuickShareTitle.Align := TAlignLayout.Top;
  FLblQuickShareTitle.Height := 30;
  FLblQuickShareTitle.Text := '⚡ ' + T('Settings.QuickShareSection');
  FLblQuickShareTitle.StyledSettings := [];
  FLblQuickShareTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblQuickShareTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 声音提示标签
  FLblSoundNotification := TLabel.Create(Self);
  FLblSoundNotification.Parent := FLayoutQuickShare;
  FLblSoundNotification.Position.X := 10;
  FLblSoundNotification.Position.Y := 40;
  FLblSoundNotification.Width := 200;
  FLblSoundNotification.Text := T('Settings.SoundNotification');
  FLblSoundNotification.StyledSettings := [];
  FLblSoundNotification.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 声音提示开关
  FSwitchSoundNotification := TSwitch.Create(Self);
  FSwitchSoundNotification.Parent := FLayoutQuickShare;
  FSwitchSoundNotification.Position.X := 220;
  FSwitchSoundNotification.Position.Y := 40;
  
  // E2E 加密标签
  FLblE2EEncryption := TLabel.Create(Self);
  FLblE2EEncryption.Parent := FLayoutQuickShare;
  FLblE2EEncryption.Position.X := 10;
  FLblE2EEncryption.Position.Y := 70;
  FLblE2EEncryption.Width := 200;
  FLblE2EEncryption.Text := T('Settings.E2EEncryption');
  FLblE2EEncryption.StyledSettings := [];
  FLblE2EEncryption.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // E2E 加密开关
  FSwitchE2EEncryption := TSwitch.Create(Self);
  FSwitchE2EEncryption.Parent := FLayoutQuickShare;
  FSwitchE2EEncryption.Position.X := 220;
  FSwitchE2EEncryption.Position.Y := 70;
  
  // 共享密钥标签
  FLblE2EKey := TLabel.Create(Self);
  FLblE2EKey.Parent := FLayoutQuickShare;
  FLblE2EKey.Position.X := 10;
  FLblE2EKey.Position.Y := 105;
  FLblE2EKey.Width := 200;
  FLblE2EKey.Text := T('Settings.E2ESharedKey');
  FLblE2EKey.StyledSettings := [];
  FLblE2EKey.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 共享密钥输入框
  FEditE2EKey := TEdit.Create(Self);
  FEditE2EKey.Parent := FLayoutQuickShare;
  FEditE2EKey.Position.X := 10;
  FEditE2EKey.Position.Y := 125;
  FEditE2EKey.Width := 300;
  FEditE2EKey.Height := 28;
  FEditE2EKey.Password := True;  // 密码模式显示
  FEditE2EKey.TextPrompt := T('Settings.E2EKeyPlaceholder');
  
  // 生成密钥按钮
  FBtnGenerateKey := TRectangle.Create(Self);
  FBtnGenerateKey.Parent := FLayoutQuickShare;
  FBtnGenerateKey.Position.X := 320;
  FBtnGenerateKey.Position.Y := 125;
  FBtnGenerateKey.Width := 80;
  FBtnGenerateKey.Height := 28;
  FBtnGenerateKey.Fill.Color := TAppTheme.Primary;
  FBtnGenerateKey.XRadius := 6;
  FBtnGenerateKey.YRadius := 6;
  FBtnGenerateKey.OnClick := BtnGenerateKeyClick;
  FBtnGenerateKey.Cursor := crHandPoint;
  
  FLblBtnGenerateKey := TLabel.Create(Self);
  FLblBtnGenerateKey.Parent := FBtnGenerateKey;
  FLblBtnGenerateKey.Align := TAlignLayout.Client;
  FLblBtnGenerateKey.Text := T('Settings.GenerateKey');
  FLblBtnGenerateKey.StyledSettings := [];
  FLblBtnGenerateKey.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  FLblBtnGenerateKey.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnGenerateKey.HitTest := False;
  
  // E2E 说明
  FLblE2EHint := TLabel.Create(Self);
  FLblE2EHint.Parent := FLayoutQuickShare;
  FLblE2EHint.Position.X := 10;
  FLblE2EHint.Position.Y := 158;
  FLblE2EHint.Width := 450;
  FLblE2EHint.Height := 20;
  FLblE2EHint.Text := T('Settings.E2EHint');
  FLblE2EHint.StyledSettings := [];
  FLblE2EHint.TextSettings.Font.Size := 11;
  FLblE2EHint.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TSettingsForm.CreateLanguageControls;
var
  I: Integer;
begin
  // 创建语言设置布局
  FLayoutLanguage := TLayout.Create(Self);
  if Assigned(FAppearanceScroll) then
    FLayoutLanguage.Parent := FAppearanceScroll
  else
    FLayoutLanguage.Parent := ScrollContent;
  FLayoutLanguage.Align := TAlignLayout.Top;
  FLayoutLanguage.Height := 110;
  FLayoutLanguage.Margins.Bottom := 12;
  
  // 分组标题
  FLblLanguageTitle := TLabel.Create(Self);
  FLblLanguageTitle.Parent := FLayoutLanguage;
  FLblLanguageTitle.Align := TAlignLayout.Top;
  FLblLanguageTitle.Height := 30;
  FLblLanguageTitle.Text := '🌐 ' + T('Settings.LanguageSection');
  FLblLanguageTitle.StyledSettings := [];
  FLblLanguageTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblLanguageTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 跟随系统标签
  FLblFollowSystem := TLabel.Create(Self);
  FLblFollowSystem.Parent := FLayoutLanguage;
  FLblFollowSystem.Position.X := 10;
  FLblFollowSystem.Position.Y := 40;
  FLblFollowSystem.Width := 200;
  FLblFollowSystem.Text := T('Settings.FollowSystemLanguage');
  FLblFollowSystem.StyledSettings := [];
  FLblFollowSystem.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 跟随系统开关
  FSwitchFollowSystem := TSwitch.Create(Self);
  FSwitchFollowSystem.Parent := FLayoutLanguage;
  FSwitchFollowSystem.Position.X := 220;
  FSwitchFollowSystem.Position.Y := 40;
  FSwitchFollowSystem.OnSwitch := SwitchFollowSystemSwitch;
  
  // 语言选择标签
  FLblLanguage := TLabel.Create(Self);
  FLblLanguage.Parent := FLayoutLanguage;
  FLblLanguage.Position.X := 10;
  FLblLanguage.Position.Y := 75;
  FLblLanguage.Width := 200;
  FLblLanguage.Text := T('Settings.Language');
  FLblLanguage.StyledSettings := [];
  FLblLanguage.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 语言下拉框
  FCboLanguage := TComboBox.Create(Self);
  FCboLanguage.Parent := FLayoutLanguage;
  FCboLanguage.Position.X := 220;
  FCboLanguage.Position.Y := 70;
  FCboLanguage.Width := 180;
  FCboLanguage.Height := 28;
  
  // 添加全部 20 个语言选项（本国显示名）
  for I := Low(CLanguageOptions) to High(CLanguageOptions) do
    FCboLanguage.Items.Add(CLanguageOptions[I].DisplayName);
end;

procedure TSettingsForm.CreateThemeControls;
begin
  // 创建主题设置布局
  FLayoutTheme := TLayout.Create(Self);
  if Assigned(FAppearanceScroll) then
    FLayoutTheme.Parent := FAppearanceScroll
  else
    FLayoutTheme.Parent := ScrollContent;
  FLayoutTheme.Align := TAlignLayout.Top;
  FLayoutTheme.Height := 80;
  FLayoutTheme.Margins.Bottom := 12;
  
  // 分组标题
  FLblThemeTitle := TLabel.Create(Self);
  FLblThemeTitle.Parent := FLayoutTheme;
  FLblThemeTitle.Align := TAlignLayout.Top;
  FLblThemeTitle.Height := 30;
  FLblThemeTitle.Text := '🎨 ' + T('Settings.ThemeSection');
  FLblThemeTitle.StyledSettings := [];
  FLblThemeTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblThemeTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 主题模式标签
  FLblThemeMode := TLabel.Create(Self);
  FLblThemeMode.Parent := FLayoutTheme;
  FLblThemeMode.Position.X := 10;
  FLblThemeMode.Position.Y := 40;
  FLblThemeMode.Width := 200;
  FLblThemeMode.Text := T('Settings.ThemeMode');
  FLblThemeMode.StyledSettings := [];
  FLblThemeMode.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 主题模式下拉框
  FCboThemeMode := TComboBox.Create(Self);
  FCboThemeMode.Parent := FLayoutTheme;
  FCboThemeMode.Position.X := 220;
  FCboThemeMode.Position.Y := 35;
  FCboThemeMode.Width := 180;
  FCboThemeMode.Height := 28;
  
  // 添加主题选项
  FCboThemeMode.Items.Add(T('Settings.ThemeSystem'));  // 跟随系统
  FCboThemeMode.Items.Add(T('Settings.ThemeLight'));   // 浅色
  FCboThemeMode.Items.Add(T('Settings.ThemeDark'));    // 深色
end;

procedure TSettingsForm.CreateDisplayControls;
begin
  FLayoutDisplay := TLayout.Create(Self);
  if Assigned(FAppearanceScroll) then
    FLayoutDisplay.Parent := FAppearanceScroll
  else
    FLayoutDisplay.Parent := ScrollContent;
  FLayoutDisplay.Align := TAlignLayout.Top;
  FLayoutDisplay.Height := 112;

  FLblDisplayTitle := TLabel.Create(Self);
  FLblDisplayTitle.Parent := FLayoutDisplay;
  FLblDisplayTitle.Align := TAlignLayout.Top;
  FLblDisplayTitle.Height := 30;
  FLblDisplayTitle.Text := T('Settings.DisplaySection');
  FLblDisplayTitle.StyledSettings := [];
  FLblDisplayTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblDisplayTitle.TextSettings.Font.Style := [TFontStyle.fsBold];

  FLblDeviceView := TLabel.Create(Self);
  FLblDeviceView.Parent := FLayoutDisplay;
  FLblDeviceView.Position.X := 10;
  FLblDeviceView.Position.Y := 40;
  FLblDeviceView.Width := 200;
  FLblDeviceView.Text := T('Settings.DeviceViewMode');
  FLblDeviceView.StyledSettings := [];
  FLblDeviceView.TextSettings.FontColor := TAppTheme.TextPrimary;

  FCboDeviceView := TComboBox.Create(Self);
  FCboDeviceView.Parent := FLayoutDisplay;
  FCboDeviceView.Position.X := 220;
  FCboDeviceView.Position.Y := 35;
  FCboDeviceView.Width := 180;
  FCboDeviceView.Height := 28;
  FCboDeviceView.Items.Add(T('Settings.DeviceViewCards'));
  FCboDeviceView.Items.Add(T('Settings.DeviceViewList'));

  FLblDeviceViewHint := TLabel.Create(Self);
  FLblDeviceViewHint.Parent := FLayoutDisplay;
  FLblDeviceViewHint.Position.X := 10;
  FLblDeviceViewHint.Position.Y := 72;
  FLblDeviceViewHint.Width := 470;
  FLblDeviceViewHint.Height := 32;
  FLblDeviceViewHint.WordWrap := True;
  FLblDeviceViewHint.StyledSettings := [];
  FLblDeviceViewHint.TextSettings.Font.Size := 11;
  FLblDeviceViewHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblDeviceViewHint.Text := T('Settings.DeviceViewHint');
end;

procedure TSettingsForm.BtnCopyIDClick(Sender: TObject);
var
  ClipboardService: IFMXClipboardService;
  AsyncRef: ISettingsFormAsyncRef;
begin
  if FEditMyDeviceID.Text = '' then Exit;

  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService) then
  begin
    ClipboardService.SetClipboard(TValue.From<string>(FEditMyDeviceID.Text));
    FLblBtnCopyID.Text := '✓ ' + T('Settings.CopyIDSucceeded');
    AsyncRef := GetAsyncRef;
    TThread.CreateAnonymousThread(procedure
    begin
      Sleep(2000);
      AsyncRef.Queue(
        procedure(AForm: TSettingsForm)
        begin
          AForm.FLblBtnCopyID.Text := '📋 ' + T('Settings.CopyID');
        end);
    end).Start;
  end;
end;

procedure TSettingsForm.BtnShowQRClick(Sender: TObject);
var
  QRGen: TQRCodeGenerator;
  QRBitmap: TBitmap;
  QRForm: TForm;
  QRImage: TImage;
  LblHint: TLabel;
  DeviceID: string;
begin
  DeviceID := FEditMyDeviceID.Text;
  if DeviceID = '' then
  begin
    ShowMessage(T('Settings.MyDeviceIDUnavailable'));
    Exit;
  end;
  
  QRGen := TQRCodeGenerator.Create;
  try
    if not QRGen.Generate(DeviceID, qrMedium) then
    begin
      ShowMessage(T('Settings.QRCodeGenerateFailed'));
      Exit;
    end;
    
    QRBitmap := QRGen.ToBitmap(6, 2, TAlphaColorRec.Black, TAlphaColorRec.White);
    try
      // 创建弹出窗口显示 QR 码
      QRForm := TForm.CreateNew(Self);
      try
        QRForm.Caption := T('Settings.QRCodeTitle');
        QRForm.ClientWidth := 280;
        QRForm.ClientHeight := 320;
        QRForm.Position := TFormPosition.ScreenCenter;
        QRForm.BorderStyle := TFmxFormBorderStyle.ToolWindow;
        QRForm.FormStyle := TFormStyle.StayOnTop;
        
        QRImage := TImage.Create(QRForm);
        QRImage.Parent := QRForm;
        QRImage.Align := TAlignLayout.Top;
        QRImage.Height := 250;
        QRImage.Margins.Left := 15;
        QRImage.Margins.Top := 15;
        QRImage.Margins.Right := 15;
        QRImage.WrapMode := TImageWrapMode.Fit;
        QRImage.Bitmap.Assign(QRBitmap);
        
        LblHint := TLabel.Create(QRForm);
        LblHint.Parent := QRForm;
        LblHint.Align := TAlignLayout.Client;
        LblHint.Margins.Left := 15;
        LblHint.Margins.Right := 15;
        LblHint.Margins.Bottom := 15;
        LblHint.TextSettings.HorzAlign := TTextAlign.Center;
        LblHint.StyledSettings := [];
        LblHint.TextSettings.Font.Size := 11;
        LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;
        LblHint.WordWrap := True;
        LblHint.Text := T('Settings.QRCodeHint');
        
        QRForm.ShowModal;
      finally
        QRForm.Free;
      end;
    finally
      QRBitmap.Free;
    end;
  finally
    QRGen.Free;
  end;
 end;

procedure TSettingsForm.BtnBrowseSyncthingClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := T('Settings.SyncthingSelectTitle');
    Dlg.Filter := 'syncthing.exe|syncthing.exe|' + T('Common.AllFiles') + '|*.*';
    Dlg.Options := [TOpenOption.ofFileMustExist];
    if Dlg.Execute and Assigned(FEditSyncthingPath) then
      FEditSyncthingPath.Text := Dlg.FileName;
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.BtnGenerateKeyClick(Sender: TObject);
begin
  if Assigned(FEditE2EKey) then
    FEditE2EKey.Text := TQuickShareCrypto.GenerateSharedKey;
end;

procedure TSettingsForm.SwitchFollowSystemSwitch(Sender: TObject);
begin
  // 开关改变时禁用/启用语言下拉框
  if Assigned(FCboLanguage) then
    FCboLanguage.Enabled := not FSwitchFollowSystem.IsChecked;
end;

procedure TSettingsForm.LoadMyDeviceID;
begin
  LoadMyDeviceIDAsync;
end;

procedure TSettingsForm.LoadMyDeviceIDAsync(const APreferredSyncthingPath: string);
var
  AsyncRef: ISettingsFormAsyncRef;
  PreferredPath: string;
begin
  PreferredPath := Trim(APreferredSyncthingPath);
  if PreferredPath = '' then
    PreferredPath := Trim(GetConfig('Syncthing.Path', ''));
  AsyncRef := GetAsyncRef;

  if Assigned(FEditMyDeviceID) then
  begin
    FEditMyDeviceID.Text := '';
    FEditMyDeviceID.TextPrompt := T('Settings.MyDeviceIDLoading');
  end;

  TThread.CreateAnonymousThread(procedure
  var
    API: TSyncthingAPI;
    ProcessHelper: TSyncthingProcess;
    Status: TSTSystemStatus;
    MyID: string;
    ConfigPath: string;
    BaseURL: string;
  begin
    MyID := '';
    ConfigPath := '';
    BaseURL := '';
    try
      ProcessHelper := TSyncthingProcess.Create;
      try
        if PreferredPath <> '' then
          ProcessHelper.SyncthingPath := PreferredPath;
        ProcessHelper.FindSyncthing;
        ConfigPath := ProcessHelper.ConfigPath;
        BaseURL := ProcessHelper.GUIAddress;
      finally
        ProcessHelper.Free;
      end;

      API := TSyncthingAPI.Create;
      try
        if ConfigPath <> '' then
          API.ConfigPath := ConfigPath;
        if BaseURL <> '' then
          API.BaseURL := BaseURL;
        API.LoadApiKey;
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

    AsyncRef.Queue(
      procedure(ASettingsForm: TSettingsForm)
      begin
        if not Assigned(ASettingsForm.FEditMyDeviceID) then
          Exit;

        if MyID <> '' then
          ASettingsForm.FEditMyDeviceID.Text := MyID
        else
          ASettingsForm.FEditMyDeviceID.TextPrompt := T('Settings.MyDeviceIDUnavailable');
      end);
  end).Start;
end;

procedure TSettingsForm.BtnRunSyncthingClick(Sender: TObject);
var
  AsyncRef: ISettingsFormAsyncRef;
  SyncthingPath: string;
begin
  SyncthingPath := '';
  if Assigned(FEditSyncthingPath) then
    SyncthingPath := Trim(FEditSyncthingPath.Text);
  AsyncRef := GetAsyncRef;

  if SyncthingPath <> '' then
    SetConfig('Syncthing.Path', SyncthingPath);

  if Assigned(FLblBtnRunSyncthing) then
    FLblBtnRunSyncthing.Text := Tr('Settings.StartingSyncthing', '启动中');

  TThread.CreateAnonymousThread(procedure
  var
    ProcessHelper: TSyncthingProcess;
    Started: Boolean;
    ErrorText: string;
  begin
    Started := False;
    ErrorText := '';
    try
      ProcessHelper := TSyncthingProcess.Create;
      try
        if SyncthingPath <> '' then
          ProcessHelper.SyncthingPath := SyncthingPath;
        ProcessHelper.FindSyncthing;
        Started := ProcessHelper.Start;
        if not Started then
          ErrorText := ProcessHelper.LastError;
      finally
        ProcessHelper.Free;
      end;
    except
      on E: Exception do
        ErrorText := E.Message;
    end;

    AsyncRef.Queue(
      procedure(ASettingsForm: TSettingsForm)
      begin
        if Assigned(ASettingsForm.FLblBtnRunSyncthing) then
          ASettingsForm.FLblBtnRunSyncthing.Text := Tr('Settings.RunSyncthing', '运行');

        if Started then
        begin
          ASettingsForm.LoadMyDeviceIDAsync(SyncthingPath);
          ShowMessage(Tr('Settings.SyncthingStarted', 'Syncthing 已启动，正在读取机器 ID。'));
        end
        else
          ShowMessage(Format(
            Tr('Settings.SyncthingStartFailedFmt', 'Syncthing 启动失败: %s'),
            [ErrorText]));
      end);
  end).Start;
end;

{$IFDEF MSWINDOWS}
procedure TSettingsForm.CreateStartupControls;
begin
  // 创建启动设置布局
  FLayoutStartup := TLayout.Create(Self);
  if Assigned(FStartupScroll) then
    FLayoutStartup.Parent := FStartupScroll
  else
    FLayoutStartup.Parent := ScrollContent;
  FLayoutStartup.Align := TAlignLayout.Top;
  FLayoutStartup.Height := 80;
  
  // 分组标题
  FLblStartupTitle := TLabel.Create(Self);
  FLblStartupTitle.Parent := FLayoutStartup;
  FLblStartupTitle.Align := TAlignLayout.Top;
  FLblStartupTitle.Height := 30;
  FLblStartupTitle.Text := '🚀 ' + T('Settings.StartupSection');
  FLblStartupTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblStartupTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 开机自启动标签
  FLblAutoStart := TLabel.Create(Self);
  FLblAutoStart.Parent := FLayoutStartup;
  FLblAutoStart.Position.X := 10;
  FLblAutoStart.Position.Y := 35;
  FLblAutoStart.Width := 200;
  FLblAutoStart.Text := T('Settings.AutoStart');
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

  if Assigned(FGeneralSurface) then
    FGeneralSurface.Fill.Color := TAppTheme.BgCard;
  if Assigned(FRemoteSurface) then
    FRemoteSurface.Fill.Color := TAppTheme.BgCard;
  if Assigned(FAppearanceSurface) then
    FAppearanceSurface.Fill.Color := TAppTheme.BgCard;
  {$IFDEF MSWINDOWS}
  if Assigned(FStartupSurface) then
    FStartupSurface.Fill.Color := TAppTheme.BgCard;
  {$ENDIF}
  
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
  if Assigned(FLblDisplayTitle) then
  begin
    FLblDisplayTitle.StyledSettings := [];
    FLblDisplayTitle.TextSettings.FontColor := TAppTheme.Primary;
    FLblDisplayTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  end;
  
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
  LblLogInterval.TextSettings.FontColor := TAppTheme.TextPrimary;
  if Assigned(FLblDeviceView) then
  begin
    FLblDeviceView.StyledSettings := [];
    FLblDeviceView.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;
  if Assigned(FLblDeviceViewHint) then
  begin
    FLblDeviceViewHint.StyledSettings := [];
    FLblDeviceViewHint.TextSettings.FontColor := TAppTheme.TextMuted;
  end;
  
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
  // 标题
  LblTitle.Text := '⚙️ ' + T('Settings.Title');

  if Assigned(FTabGeneral) then
    FTabGeneral.Text := Tr('Settings.SyncSection', 'Sync');
  if Assigned(FTabRemote) then
    FTabRemote.Text := Tr('Settings.RemoteSection', 'Remote');
  if Assigned(FTabAppearance) then
    FTabAppearance.Text := Tr('Settings.ThemeMode', 'Appearance');
  {$IFDEF MSWINDOWS}
  if Assigned(FTabStartup) then
    FTabStartup.Text := Tr('Settings.StartupSection', 'Startup');
  {$ENDIF}
  
  // 同步设置
  LblSyncTitle.Text := '🔄 ' + T('Settings.SyncSection');
  LblParallelCopy.Text := T('Settings.ParallelCopy');
  LblParallelThreads.Text := T('Settings.ParallelThreads');
  LblHashCompare.Text := T('Settings.HashCompare');
  
  // 文件复制设置
  LblFileCopyTitle.Text := '📁 ' + T('Settings.FileCopySection');
  LblBufferSize.Text := T('Settings.BufferSize');
  LblRetryCount.Text := T('Settings.RetryCount');
  
  // 回收站设置
  LblRecycleTitle.Text := '🗑️ ' + T('Settings.RecycleSection');
  LblRetentionDays.Text := T('Settings.RetentionDays');
  LblCleanupInterval.Text := T('Settings.CleanupInterval');
  
  // 日志设置
  LblLogTitle.Text := '📝 ' + T('Settings.LogSection');
  LblDebugOutput.Text := T('Settings.DebugOutput');
  LblFileLogging.Text := T('Settings.FileLogging');
  LblLogInterval.Text := T('Settings.LogInterval');
  
  // 按钮
  LblBtnSave.Text := '💾 ' + T('Common.Save');
  LblBtnReset.Text := '🔄 ' + T('Settings.ResetDefaults');
  LblBtnCancel.Text := T('Common.Cancel');

  if Assigned(FLblDisplayTitle) then
    FLblDisplayTitle.Text := '🗂️ ' + T('Settings.DisplaySection');
  if Assigned(FLblDeviceView) then
    FLblDeviceView.Text := T('Settings.DeviceViewMode');
  if Assigned(FLblDeviceViewHint) then
    FLblDeviceViewHint.Text := T('Settings.DeviceViewHint');
  if Assigned(FCboDeviceView) then
  begin
    FCboDeviceView.Items.Clear;
    FCboDeviceView.Items.Add(T('Settings.DeviceViewCards'));
    FCboDeviceView.Items.Add(T('Settings.DeviceViewList'));
  end;
  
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
  SpinLogInterval.Min := 1;
  SpinLogInterval.Max := 1000;
end;

procedure TSettingsForm.ApplyLocalizedText;
var
  ThemeIdx, DeviceIdx: Integer;
begin
  if FIsDestroying then
    Exit;

  // 标题
  if Assigned(LblTitle) then
    LblTitle.Text := '⚙️ ' + T('Settings.Title');

  // 分类 Tab
  if Assigned(FTabGeneral) then
    FTabGeneral.Text := Tr('Settings.SyncSection', 'Sync');
  if Assigned(FTabRemote) then
    FTabRemote.Text := Tr('Settings.RemoteSection', 'Remote');
  if Assigned(FTabAppearance) then
    FTabAppearance.Text := Tr('Settings.ThemeMode', 'Appearance');
  {$IFDEF MSWINDOWS}
  if Assigned(FTabStartup) then
    FTabStartup.Text := Tr('Settings.StartupSection', 'Startup');
  {$ENDIF}

  // 远程同步
  if Assigned(FLblRemoteTitle) then
    FLblRemoteTitle.Text := '🌐 ' + T('Settings.RemoteSection');
  if Assigned(FLblMyDeviceID) then
    FLblMyDeviceID.Text := T('Settings.MyDeviceID');
  if Assigned(FEditMyDeviceID) then
    FEditMyDeviceID.TextPrompt := T('Settings.MyDeviceIDUnavailable');
  if Assigned(FLblBtnCopyID) then
    FLblBtnCopyID.Text := '📋 ' + T('Settings.CopyID');
  if Assigned(FLblBtnShowQR) then
    FLblBtnShowQR.Text := T('Settings.ShowQR');
  if Assigned(FLblSyncthingPath) then
    FLblSyncthingPath.Text := T('Settings.SyncthingPath');
  if Assigned(FEditSyncthingPath) then
    FEditSyncthingPath.TextPrompt := T('Settings.SyncthingPathHint');
  if Assigned(FLblBtnBrowseSyncthing) then
    FLblBtnBrowseSyncthing.Text := T('Common.Browse');
  if Assigned(FLblRemoteHint) then
    FLblRemoteHint.Text := T('Settings.RemoteHint');

  // QuickShare
  if Assigned(FLblQuickShareTitle) then
    FLblQuickShareTitle.Text := '⚡ ' + T('Settings.QuickShareSection');
  if Assigned(FLblSoundNotification) then
    FLblSoundNotification.Text := T('Settings.SoundNotification');
  if Assigned(FLblE2EEncryption) then
    FLblE2EEncryption.Text := T('Settings.E2EEncryption');
  if Assigned(FLblE2EKey) then
    FLblE2EKey.Text := T('Settings.E2ESharedKey');
  if Assigned(FEditE2EKey) then
    FEditE2EKey.TextPrompt := T('Settings.E2EKeyPlaceholder');
  if Assigned(FLblBtnGenerateKey) then
    FLblBtnGenerateKey.Text := T('Settings.GenerateKey');
  if Assigned(FLblE2EHint) then
    FLblE2EHint.Text := T('Settings.E2EHint');

  // 语言
  if Assigned(FLblLanguageTitle) then
    FLblLanguageTitle.Text := '🌐 ' + T('Settings.LanguageSection');
  if Assigned(FLblFollowSystem) then
    FLblFollowSystem.Text := T('Settings.FollowSystemLanguage');
  if Assigned(FLblLanguage) then
    FLblLanguage.Text := T('Settings.Language');

  // 外观
  if Assigned(FLblThemeTitle) then
    FLblThemeTitle.Text := '🎨 ' + T('Settings.ThemeSection');
  if Assigned(FLblThemeMode) then
    FLblThemeMode.Text := T('Settings.ThemeMode');
  if Assigned(FCboThemeMode) then
  begin
    ThemeIdx := FCboThemeMode.ItemIndex;
    FCboThemeMode.Items.Clear;
    FCboThemeMode.Items.Add(T('Settings.ThemeSystem'));
    FCboThemeMode.Items.Add(T('Settings.ThemeLight'));
    FCboThemeMode.Items.Add(T('Settings.ThemeDark'));
    FCboThemeMode.ItemIndex := ThemeIdx;
  end;

  // 显示
  if Assigned(FLblDisplayTitle) then
    FLblDisplayTitle.Text := '🗂️ ' + T('Settings.DisplaySection');
  if Assigned(FLblDeviceView) then
    FLblDeviceView.Text := T('Settings.DeviceViewMode');
  if Assigned(FLblDeviceViewHint) then
    FLblDeviceViewHint.Text := T('Settings.DeviceViewHint');
  if Assigned(FCboDeviceView) then
  begin
    DeviceIdx := FCboDeviceView.ItemIndex;
    FCboDeviceView.Items.Clear;
    FCboDeviceView.Items.Add(T('Settings.DeviceViewCards'));
    FCboDeviceView.Items.Add(T('Settings.DeviceViewList'));
    FCboDeviceView.ItemIndex := DeviceIdx;
  end;

  // 启动
  {$IFDEF MSWINDOWS}
  if Assigned(FLblStartupTitle) then
    FLblStartupTitle.Text := '🚀 ' + T('Settings.StartupSection');
  if Assigned(FLblAutoStart) then
    FLblAutoStart.Text := T('Settings.AutoStart');
  {$ENDIF}

  // 同步设置
  if Assigned(LblSyncTitle) then
    LblSyncTitle.Text := '🔄 ' + T('Settings.SyncSection');
  if Assigned(LblParallelCopy) then
    LblParallelCopy.Text := T('Settings.ParallelCopy');
  if Assigned(LblParallelThreads) then
    LblParallelThreads.Text := T('Settings.ParallelThreads');
  if Assigned(LblHashCompare) then
    LblHashCompare.Text := T('Settings.HashCompare');

  // 文件复制设置
  if Assigned(LblFileCopyTitle) then
    LblFileCopyTitle.Text := '📁 ' + T('Settings.FileCopySection');
  if Assigned(LblBufferSize) then
    LblBufferSize.Text := T('Settings.BufferSize');
  if Assigned(LblRetryCount) then
    LblRetryCount.Text := T('Settings.RetryCount');

  // 回收站设置
  if Assigned(LblRecycleTitle) then
    LblRecycleTitle.Text := '🗑️ ' + T('Settings.RecycleSection');
  if Assigned(LblRetentionDays) then
    LblRetentionDays.Text := T('Settings.RetentionDays');
  if Assigned(LblCleanupInterval) then
    LblCleanupInterval.Text := T('Settings.CleanupInterval');

  // 日志设置
  if Assigned(LblLogTitle) then
    LblLogTitle.Text := '📝 ' + T('Settings.LogSection');
  if Assigned(LblDebugOutput) then
    LblDebugOutput.Text := T('Settings.DebugOutput');
  if Assigned(LblFileLogging) then
    LblFileLogging.Text := T('Settings.FileLogging');
  if Assigned(LblLogInterval) then
    LblLogInterval.Text := T('Settings.LogInterval');

  // 按钮
  if Assigned(LblBtnSave) then
    LblBtnSave.Text := '💾 ' + T('Common.Save');
  if Assigned(LblBtnReset) then
    LblBtnReset.Text := '🔄 ' + T('Settings.ResetDefaults');
  if Assigned(LblBtnCancel) then
    LblBtnCancel.Text := T('Common.Cancel');
end;

procedure TSettingsForm.HandleLanguageChanged(Sender: TObject);
begin
  if FIsDestroying then
    Exit;
  ApplyLocalizedText;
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
  SpinLogInterval.Value := Config.SyncTaskDefaults.LogIntervalFiles;
  
  // 快传设置
  if Assigned(FSwitchSoundNotification) then
    FSwitchSoundNotification.IsChecked := Config.QuickShare.EnableSoundNotification;
  
  // E2E 加密设置
  if Assigned(FSwitchE2EEncryption) then
    FSwitchE2EEncryption.IsChecked := Config.QuickShare.EnableE2EEncryption;
  if Assigned(FEditE2EKey) then
    FEditE2EKey.Text := Config.QuickShare.E2ESharedKey;

  if Assigned(FEditSyncthingPath) then
    FEditSyncthingPath.Text := GetConfig('Syncthing.Path', '');
  if Assigned(FEditWebRTCSignalingURL) then
    FEditWebRTCSignalingURL.Text := GetConfig('WebRTC.SignalingServerURL', '');
  if Assigned(FSwitchRemoteProxyShareEnabled) then
    FSwitchRemoteProxyShareEnabled.IsChecked := GetConfigBool('RemoteProxy.ShareEnabled', False);
  if Assigned(FEditRemoteProxyShareHost) then
    FEditRemoteProxyShareHost.Text := GetConfig('RemoteProxy.ShareTargetHost', '127.0.0.1');
  if Assigned(FEditRemoteProxySharePort) then
    FEditRemoteProxySharePort.Text := GetConfig('RemoteProxy.ShareTargetPort',
      TRemoteProxySettings.DefaultShareTargetPort.ToString);
  if Assigned(FSwitchRemoteProxyClientEnabled) then
    FSwitchRemoteProxyClientEnabled.IsChecked := GetConfigBool('RemoteProxy.ClientEnabled', False);
  if Assigned(FEditRemoteProxyClientDeviceID) then
    FEditRemoteProxyClientDeviceID.Text := GetConfig('RemoteProxy.ClientDeviceID', '');
  if Assigned(FEditRemoteProxyListenHost) then
    FEditRemoteProxyListenHost.Text := GetConfig('RemoteProxy.ClientListenHost', '127.0.0.1');
  if Assigned(FEditRemoteProxyListenPort) then
    FEditRemoteProxyListenPort.Text := GetConfig('RemoteProxy.ClientListenPort',
      TRemoteProxySettings.DefaultClientListenPort.ToString);
  if Assigned(FEditRemoteProxyTunnelPort) then
    FEditRemoteProxyTunnelPort.Text := GetConfig('RemoteProxy.TunnelPort',
      TRemoteProxySettings.DefaultTunnelPort.ToString);
  
  {$IFDEF MSWINDOWS}
  if Assigned(FSwitchAutoStart) then
    FSwitchAutoStart.IsChecked := TAutoStart.IsEnabled;
  {$ENDIF}
  
  // 语言设置
  LoadLanguageSettings;
  
  // 主题设置
  LoadThemeSettings;

  // 设备视图设置
  LoadDisplaySettings;
end;

procedure TSettingsForm.LoadLanguageSettings;
var
  Mode, Lang: string;
begin
  // 从 DeepBase.Config 读取语言设置
  Mode := GetConfig('UI.LanguageMode', 'auto');
  Lang := GetConfig('UI.Language', 'zh-CN');
  
  // 设置“跟随系统”开关
  if Assigned(FSwitchFollowSystem) then
  begin
    FSwitchFollowSystem.IsChecked := SameText(Mode, 'auto');
    // 更新下拉框状态
    if Assigned(FCboLanguage) then
      FCboLanguage.Enabled := not FSwitchFollowSystem.IsChecked;
  end;
  
  // 设置语言下拉框选中项（按语言代码查索引）
  if Assigned(FCboLanguage) then
  begin
    FCboLanguage.ItemIndex := LanguageOptionIndex(Lang);
    // 默认选择第一项
    if FCboLanguage.ItemIndex < 0 then
      FCboLanguage.ItemIndex := 0;
  end;
end;

procedure TSettingsForm.SaveSettings;
var
  Config: TAppConfig;
  SyncDefaults: TSyncTaskDefaults;
  FileCopyConfig: TFileCopyConfig;
  RecycleConfig: TRecycleBinConfig;
  LogConfig: TLogConfig;
  QuickShareConfig: TQuickShareConfig;
begin
  Config := AppConfig;
  
  // 同步设置
  SyncDefaults := Config.SyncTaskDefaults;
  SyncDefaults.UseParallelCopy := SwitchParallelCopy.IsChecked;
  SyncDefaults.ParallelCopyThreads := Trunc(SpinParallelThreads.Value);
  SyncDefaults.UseHashComparison := SwitchHashCompare.IsChecked;
  SyncDefaults.LogIntervalFiles := Trunc(SpinLogInterval.Value);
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
  
  // 快传设置
  QuickShareConfig := Config.QuickShare;
  if Assigned(FSwitchSoundNotification) then
    QuickShareConfig.EnableSoundNotification := FSwitchSoundNotification.IsChecked;
  if Assigned(FSwitchE2EEncryption) then
    QuickShareConfig.EnableE2EEncryption := FSwitchE2EEncryption.IsChecked;
  if Assigned(FEditE2EKey) then
  begin
    QuickShareConfig.E2ESharedKey := FEditE2EKey.Text;
    // 如果密钥变化，清除已派生的密钥
    TQuickShareCrypto.ClearKey;
    if QuickShareConfig.EnableE2EEncryption and (QuickShareConfig.E2ESharedKey <> '') then
      TQuickShareCrypto.SetSharedKey(QuickShareConfig.E2ESharedKey);
  end;
  Config.QuickShare := QuickShareConfig;
  
  // 保存到 DeepBase 配置库
  Config.Save;

  if Assigned(FEditSyncthingPath) then
    SetConfig('Syncthing.Path', Trim(FEditSyncthingPath.Text));
  if Assigned(FEditWebRTCSignalingURL) then
    SetConfig('WebRTC.SignalingServerURL', Trim(FEditWebRTCSignalingURL.Text));
  if Assigned(FSwitchRemoteProxyShareEnabled) then
    SetConfigBool('RemoteProxy.ShareEnabled', FSwitchRemoteProxyShareEnabled.IsChecked);
  if Assigned(FEditRemoteProxyShareHost) then
    SetConfig('RemoteProxy.ShareTargetHost', Trim(FEditRemoteProxyShareHost.Text));
  if Assigned(FEditRemoteProxySharePort) then
    SetConfigInt('RemoteProxy.ShareTargetPort',
      EnsureRange(StrToIntDef(Trim(FEditRemoteProxySharePort.Text),
        TRemoteProxySettings.DefaultShareTargetPort), 1, 65535));
  if Assigned(FSwitchRemoteProxyClientEnabled) then
    SetConfigBool('RemoteProxy.ClientEnabled', FSwitchRemoteProxyClientEnabled.IsChecked);
  if Assigned(FEditRemoteProxyClientDeviceID) then
    SetConfig('RemoteProxy.ClientDeviceID', Trim(FEditRemoteProxyClientDeviceID.Text));
  if Assigned(FEditRemoteProxyListenHost) then
    SetConfig('RemoteProxy.ClientListenHost', Trim(FEditRemoteProxyListenHost.Text));
  if Assigned(FEditRemoteProxyListenPort) then
    SetConfigInt('RemoteProxy.ClientListenPort',
      EnsureRange(StrToIntDef(Trim(FEditRemoteProxyListenPort.Text),
        TRemoteProxySettings.DefaultClientListenPort), 1, 65535));
  if Assigned(FEditRemoteProxyTunnelPort) then
    SetConfigInt('RemoteProxy.TunnelPort',
      EnsureRange(StrToIntDef(Trim(FEditRemoteProxyTunnelPort.Text),
        TRemoteProxySettings.DefaultTunnelPort), 1, 65535));

  {$IFDEF MSWINDOWS}
  if Assigned(FSwitchAutoStart) then
    TAutoStart.SetEnabled(FSwitchAutoStart.IsChecked);
  {$ENDIF}
  
  // 保存语言设置
  SaveLanguageSettings;
  
  // 保存主题设置
  SaveThemeSettings;

  // 保存设备视图设置
  SaveDisplaySettings;
end;

procedure TSettingsForm.SaveLanguageSettings;
var
  NewMode, NewLang, OldLang: string;
begin
  // 确定语言模式
  if Assigned(FSwitchFollowSystem) and FSwitchFollowSystem.IsChecked then
    NewMode := 'auto'
  else
    NewMode := 'fixed';
  
  // 确定语言代码（按下拉索引查表）
  if Assigned(FCboLanguage) and (FCboLanguage.ItemIndex >= 0)
    and (FCboLanguage.ItemIndex <= High(CLanguageOptions)) then
    NewLang := CLanguageOptions[FCboLanguage.ItemIndex].Code
  else
    NewLang := 'en-US';
  
  // 获取旧语言，用于检查是否需要重启提示
  OldLang := GetConfig('UI.Language', '');
  
  // 保存到 DeepBase.Config
  SetConfig('UI.LanguageMode', NewMode);
  SetConfig('UI.Language', NewLang);
  
  // 如果语言改变，立即应用新语言
  if not SameText(OldLang, NewLang) then
  begin
    DeepBase.Manager.DeepBase.I18n.CurrentLanguage := NewLang;
    // 提示用户重启应用以完全应用新语言
    ShowMessage(T('Settings.LanguageChangeHint'));
  end;
end;

procedure TSettingsForm.LoadThemeSettings;
begin
  if not Assigned(FCboThemeMode) then Exit;
  
  // 根据当前主题模式设置下拉框
  case TAppTheme.GetThemeMode of
    tmSystem: FCboThemeMode.ItemIndex := 0;
    tmLight: FCboThemeMode.ItemIndex := 1;
    tmDark: FCboThemeMode.ItemIndex := 2;
  end;
end;

procedure TSettingsForm.SaveThemeSettings;
var
  NewMode: TThemeMode;
begin
  if not Assigned(FCboThemeMode) then Exit;
  
  case FCboThemeMode.ItemIndex of
    0: NewMode := tmSystem;
    1: NewMode := tmLight;
    2: NewMode := tmDark;
  else
    NewMode := tmSystem;
  end;
  
  // 应用新主题
  TAppTheme.SetThemeMode(NewMode);
end;

procedure TSettingsForm.LoadDisplaySettings;
var
  Mode: string;
begin
  if not Assigned(FCboDeviceView) then
    Exit;

  Mode := GetConfig('Main.DeviceViewMode', 'cards');
  if SameText(Mode, 'list') then
    FCboDeviceView.ItemIndex := 1
  else
    FCboDeviceView.ItemIndex := 0;
end;

procedure TSettingsForm.SaveDisplaySettings;
begin
  if not Assigned(FCboDeviceView) then
    Exit;

  if FCboDeviceView.ItemIndex = 1 then
    SetConfig('Main.DeviceViewMode', 'list')
  else
    SetConfig('Main.DeviceViewMode', 'cards');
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
