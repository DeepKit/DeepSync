unit uSettingsForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants, System.Math,
  System.JSON, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.Effects,
  FMX.EditBox, FMX.SpinBox, FMX.Memo, FMX.ScrollBox, FMX.ListBox, FMX.TabControl,
  uAppTheme, uFormStateBinder, uAsyncLifetime,
  DeepBase.FMX.HB.Dialogs;

type
  /// <summary>一条待迁移的 DeepSync 凭据（仅内存态，落盘前整体加密）</summary>
  TSecretEntry = record
    Name: string;
    Value: string;
  end;
  TSecretEntryArray = array of TSecretEntry;

  /// <summary>
  /// 凭据加密导出/导入。逻辑与窗口解耦，测试可直接调用，无需构造 FMX 窗体。
  /// 导出写入的永远是 UBP1| 密文；解密在任何 WriteSecret 之前完成，失败即零写入。
  /// </summary>
  TSettingsConfigTransfer = class
  public
    class function EncryptSecrets(const ASecrets: TSecretEntryArray;
      const APassword: string): string; static;
    class function DecryptSecrets(const AEnvelope, APassword: string): TSecretEntryArray; static;
    class function ExportToFile(const AFileName, APassword: string): Integer; static;
    class function ImportFromFile(const AFileName, APassword: string): Integer; static;
  end;

  TSettingsForm = class;
  TSettingsFormSafeProc = reference to procedure(ASettingsForm: TSettingsForm);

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
    FAsyncRef: IAsyncLifetime;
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
    // 内网私有发现/中继（Air-Gapped 模式下唯一放行的地址）
    FLblDiscoveryServer: TLabel;
    FEditDiscoveryServer: TEdit;
    FLblRelayServer: TLabel;
    FEditRelayServer: TEdit;
    FLblAirGapHint: TLabel;
    FLblRemoteHint: TLabel;
    // 凭据加密导出/导入（按钮置于远程设置布局内）
    FBtnExportConfig: TRectangle;
    FLblBtnExportConfig: TLabel;
    FBtnImportConfig: TRectangle;
    FLblBtnImportConfig: TLabel;
    FLblTransferHint: TLabel;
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
    procedure CreateLanguageControls;
    procedure CreateThemeControls;
    procedure CreateDisplayControls;
    procedure BtnCopyIDClick(Sender: TObject);
    procedure BtnShowQRClick(Sender: TObject);
    procedure BtnBrowseSyncthingClick(Sender: TObject);
    procedure BtnRunSyncthingClick(Sender: TObject);
    procedure BtnExportConfigClick(Sender: TObject);
    procedure BtnImportConfigClick(Sender: TObject);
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
    function SaveSettings: Boolean;
    procedure LoadLanguageSettings;
    procedure SaveLanguageSettings;
    procedure LoadThemeSettings;
    procedure SaveThemeSettings;
    procedure LoadDisplaySettings;
    procedure SaveDisplaySettings;
    procedure DetachAsyncRef;
    function GetAsyncRef: IAsyncLifetime;
    procedure QueueUI(const AProc: TSettingsFormSafeProc);
  public
    destructor Destroy; override;
  end;

var
  SettingsForm: TSettingsForm;

implementation

{$R *.fmx}

uses
  uAppConfig, uSyncthingAPI, uSyncthingModels, uSyncthingProcess, uQRCode,
  uAgentSupervisor, uDeepSyncUnlock,
  {$IFDEF MSWINDOWS}
  uAutoStart,
  {$ENDIF}
  FMX.Platform, System.Rtti, DeepBase.i18n, DeepBase.Config, DeepBase.Manager,
  DeepBase.Protection, DeepBase.Security, DeepBase.Exceptions,
  uI18nText,
  FMX.DialogService;

type
  /// <summary>语言下拉选项：语言代码 + 本国显示名（endonym）</summary>
  TLanguageOption = record
    Code: string;
    DisplayName: string;
  end;

const
  // 与 TTaskManager.BuildCloudSecretName 使用的命名空间前缀保持一致（本单元
  // 不得改动 uTaskManager）；导出/导入只在此命名空间内操作。
  CLOUD_SECRET_PREFIX = 'DeepSync.CloudTask.';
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

{ TSettingsConfigTransfer }

class function TSettingsConfigTransfer.EncryptSecrets(
  const ASecrets: TSecretEntryArray; const APassword: string): string;
var
  Root: TJSONObject;
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: Integer;
  PlainJson: string;
begin
  // 明文 JSON 只存在于内存；交给 UBP1| 信封后整串即密文，文件里不会留下任何
  // 单独字段的明文（连 secret 名称也一并加密）。
  Root := TJSONObject.Create;
  try
    Arr := TJSONArray.Create;
    for I := 0 to High(ASecrets) do
    begin
      Obj := TJSONObject.Create;
      Obj.AddPair('name', ASecrets[I].Name);
      Obj.AddPair('value', ASecrets[I].Value);
      Arr.AddElement(Obj);
    end;
    Root.AddPair('format', 'DeepSync.Secrets.v1');
    Root.AddPair('secrets', Arr);
    PlainJson := Root.ToJSON;
  finally
    Root.Free;
  end;
  Result := TBasicProtection.EncryptSensitiveData(PlainJson, APassword);
end;

class function TSettingsConfigTransfer.DecryptSecrets(
  const AEnvelope, APassword: string): TSecretEntryArray;
var
  PlainJson: string;
  Value: TJSONValue;
  Root: TJSONObject;
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: Integer;
  NameV, ValueV: TJSONValue;
begin
  SetLength(Result, 0);
  // 口令错误 / 密文被篡改时 DecryptSensitiveData 抛 EDecryptionException；
  // 不在这里吞掉，调用方据此 fail-closed（零写入）。
  PlainJson := TBasicProtection.DecryptSensitiveData(AEnvelope, APassword);
  Value := TJSONObject.ParseJSONValue(PlainJson);
  if not (Value is TJSONObject) then
  begin
    Value.Free;
    raise Exception.Create('Invalid secret export payload');
  end;
  Root := TJSONObject(Value);
  try
    Value := Root.GetValue('secrets');
    if not (Value is TJSONArray) then
      raise Exception.Create('Invalid secret export payload: missing secrets');
    Arr := TJSONArray(Value);
    SetLength(Result, Arr.Count);
    for I := 0 to Arr.Count - 1 do
    begin
      if not (Arr.Items[I] is TJSONObject) then
        raise Exception.Create('Invalid secret export payload: bad entry');
      Obj := TJSONObject(Arr.Items[I]);
      NameV := Obj.GetValue('name');
      ValueV := Obj.GetValue('value');
      if (NameV = nil) or (ValueV = nil) then
        raise Exception.Create('Invalid secret export payload: incomplete entry');
      Result[I].Name := NameV.Value;
      Result[I].Value := ValueV.Value;
    end;
  finally
    Root.Free;
  end;
end;

class function TSettingsConfigTransfer.ExportToFile(
  const AFileName, APassword: string): Integer;
var
  UB: TDeepBaseManager;
  Names: TArray<string>;
  Secrets: TSecretEntryArray;
  Name: string;
  Plain: string;
  I, Count: Integer;
begin
  Result := 0;
  UB := DeepBase.Manager.DeepBase;
  if (UB = nil) or (not UB.IsInitialized) or (UB.Security = nil) then
    raise Exception.Create('DeepBase.Security unavailable: cannot export secrets');
  if Trim(APassword) = '' then
    raise Exception.Create('Export password must not be empty');

  Names := UB.Security.GetSecretNames;
  SetLength(Secrets, Length(Names));
  Count := 0;
  // 只导出 DeepSync 云任务凭据，与 TTaskManager.BuildCloudSecretName 的命名
  // 约定一致；不碰其它模块存在同一密钥库里的秘密。
  for I := 0 to High(Names) do
  begin
    Name := Names[I];
    if Pos(CLOUD_SECRET_PREFIX, Name) <> 1 then
      Continue;
    Plain := UB.Security.LoadSecret(Name);
    if Plain = '' then
      Continue;
    Secrets[Count].Name := Name;
    Secrets[Count].Value := Plain;
    Inc(Count);
  end;
  SetLength(Secrets, Count);

  TFile.WriteAllText(AFileName, EncryptSecrets(Secrets, APassword), TEncoding.UTF8);
  Result := Count;
end;

class function TSettingsConfigTransfer.ImportFromFile(
  const AFileName, APassword: string): Integer;
var
  Envelope: string;
  Secrets: TSecretEntryArray;
  UB: TDeepBaseManager;
  I: Integer;
begin
  Result := 0;
  Envelope := TFile.ReadAllText(AFileName, TEncoding.UTF8);
  Secrets := DecryptSecrets(Envelope, APassword); // 口令错误/篡改时在此抛出，零写入

  UB := DeepBase.Manager.DeepBase;
  if (UB = nil) or (not UB.IsInitialized) or (UB.Security = nil) then
    raise Exception.Create('DeepBase.Security unavailable: cannot import secrets');

  for I := 0 to High(Secrets) do
  begin
    if Pos(CLOUD_SECRET_PREFIX, Secrets[I].Name) <> 1 then
      raise Exception.Create('Refusing to import a secret outside the DeepSync task namespace');
    if not TDeepBaseSecurity.IsValidSecretName(Secrets[I].Name) then
      raise Exception.Create('Refusing to import a secret with an invalid name');
  end;

  for I := 0 to High(Secrets) do
  begin
    UB.Security.SaveSecret(Secrets[I].Name, Secrets[I].Value,
      'DeepSync imported task credential');
    Inc(Result);
  end;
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
  AsyncRef: IAsyncLifetime;
begin
  AsyncRef := FAsyncRef;
  FAsyncRef := nil;
  if Assigned(AsyncRef) then
    AsyncRef.Detach;
end;

function TSettingsForm.GetAsyncRef: IAsyncLifetime;
begin
  Result := FAsyncRef;
  if not Assigned(Result) then
  begin
    Result := TAsyncLifetime.Create(Self,
      function: Boolean
      begin
        Result := not (csDestroying in ComponentState) and not FIsDestroying;
      end);
    FAsyncRef := Result;
  end;
end;

procedure TSettingsForm.QueueUI(const AProc: TSettingsFormSafeProc);
begin
  TAsyncLifetime.Queue(GetAsyncRef,
    procedure(AOwner: TObject)
    begin
      AProc(TSettingsForm(AOwner));
    end);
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
  FTabGeneral.Text := uI18nText.Tr('Settings.SyncSection', 'Sync');

  FTabRemote := TTabItem.Create(Self);
  FTabRemote.Parent := FSettingsTabs;
  FTabRemote.Stored := False;
  FTabRemote.Text := uI18nText.Tr('Settings.RemoteSection', 'Remote');

  FTabAppearance := TTabItem.Create(Self);
  FTabAppearance.Parent := FSettingsTabs;
  FTabAppearance.Stored := False;
  FTabAppearance.Text := uI18nText.Tr('Settings.ThemeMode', 'Appearance');

  {$IFDEF MSWINDOWS}
  FTabStartup := TTabItem.Create(Self);
  FTabStartup.Parent := FSettingsTabs;
  FTabStartup.Stored := False;
  FTabStartup.Text := uI18nText.Tr('Settings.StartupSection', 'Startup');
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
  FLayoutRemote.Height := 372;
  FLayoutRemote.Margins.Bottom := 12;
  
  // 分组标题
  FLblRemoteTitle := TLabel.Create(Self);
  FLblRemoteTitle.Parent := FLayoutRemote;
  FLblRemoteTitle.Align := TAlignLayout.Top;
  FLblRemoteTitle.Height := 30;
  FLblRemoteTitle.Text := '🌐 ' + Tr('Settings.RemoteSection', '远程同步');
  FLblRemoteTitle.StyledSettings := [];
  FLblRemoteTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblRemoteTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 本机设备ID标签
  FLblMyDeviceID := TLabel.Create(Self);
  FLblMyDeviceID.Parent := FLayoutRemote;
  FLblMyDeviceID.Position.X := 10;
  FLblMyDeviceID.Position.Y := 35;
  FLblMyDeviceID.Width := 100;
  FLblMyDeviceID.Text := Tr('Settings.MyDeviceID', '本机设备 ID');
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
  FEditMyDeviceID.TextPrompt := Tr('Settings.MyDeviceIDUnavailable', 'Syncthing 未运行');
  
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
  FLblBtnCopyID.Text := '📋 ' + Tr('Settings.CopyID', '复制');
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
  FLblBtnShowQR.Text := Tr('Settings.ShowQR', '二维码');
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
  FLblSyncthingPath.Text := Tr('Settings.SyncthingPath', 'Syncthing 可执行文件路径');

  FEditSyncthingPath := TEdit.Create(Self);
  FEditSyncthingPath.Parent := FLayoutRemote;
  FEditSyncthingPath.Position.X := 10;
  FEditSyncthingPath.Position.Y := 110;
  FEditSyncthingPath.Width := 350;
  FEditSyncthingPath.Height := 28;
  FEditSyncthingPath.TextPrompt := Tr('Settings.SyncthingPathHint', '可选：syncthing.exe 的完整路径');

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
  FLblBtnBrowseSyncthing.Text := Tr('Common.Browse', 'Browse...');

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
  FLblBtnRunSyncthing.Text := uI18nText.Tr('Settings.RunSyncthing', '运行');

  // 帮助说明
  // 私有发现服务器：Air-Gapped 模式下写入 Syncthing globalAnnounceServer；留空=不启用公网发现
  FLblDiscoveryServer := TLabel.Create(Self);
  FLblDiscoveryServer.Parent := FLayoutRemote;
  FLblDiscoveryServer.Position.X := 10;
  FLblDiscoveryServer.Position.Y := 145;
  FLblDiscoveryServer.Width := 200;
  FLblDiscoveryServer.StyledSettings := [];
  FLblDiscoveryServer.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblDiscoveryServer.Text := uI18nText.Tr('Settings.PrivateDiscoveryServer', '私有发现服务器');

  FEditDiscoveryServer := TEdit.Create(Self);
  FEditDiscoveryServer.Parent := FLayoutRemote;
  FEditDiscoveryServer.Position.X := 10;
  FEditDiscoveryServer.Position.Y := 163;
  FEditDiscoveryServer.Width := 485;
  FEditDiscoveryServer.Height := 28;
  FEditDiscoveryServer.TextPrompt := uI18nText.Tr('Settings.PrivateDiscoveryServerHint', 'https://192.168.x.x:8443/?id=SERVER_ID，留空不启用');

  // 私有中继地址：显式 relay:// 监听；仅在填写时启用 Syncthing relay 支持
  FLblRelayServer := TLabel.Create(Self);
  FLblRelayServer.Parent := FLayoutRemote;
  FLblRelayServer.Position.X := 10;
  FLblRelayServer.Position.Y := 198;
  FLblRelayServer.Width := 200;
  FLblRelayServer.StyledSettings := [];
  FLblRelayServer.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblRelayServer.Text := uI18nText.Tr('Settings.PrivateRelayAddress', '私有中继地址');

  FEditRelayServer := TEdit.Create(Self);
  FEditRelayServer.Parent := FLayoutRemote;
  FEditRelayServer.Position.X := 10;
  FEditRelayServer.Position.Y := 216;
  FEditRelayServer.Width := 485;
  FEditRelayServer.Height := 28;
  FEditRelayServer.TextPrompt := uI18nText.Tr('Settings.PrivateRelayAddressHint', 'relay://192.168.x.x:22067/?id=<RELAY_DEVICE_ID>，留空使用默认监听');

  FLblAirGapHint := TLabel.Create(Self);
  FLblAirGapHint.Parent := FLayoutRemote;
  FLblAirGapHint.Position.X := 10;
  FLblAirGapHint.Position.Y := 250;
  FLblAirGapHint.Width := 485;
  FLblAirGapHint.Height := 32;
  FLblAirGapHint.WordWrap := True;
  FLblAirGapHint.StyledSettings := [];
  FLblAirGapHint.TextSettings.Font.Size := 11;
  FLblAirGapHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblAirGapHint.Text := uI18nText.Tr('Settings.AirGapNetworkHint', '仅放行显式填写的内网地址；公网地址视为配置错误。修改后需重启 Syncthing。');

  FLblRemoteHint := TLabel.Create(Self);
  FLblRemoteHint.Parent := FLayoutRemote;
  FLblRemoteHint.Position.X := 10;
  FLblRemoteHint.Position.Y := 290;
  FLblRemoteHint.Width := 450;
  FLblRemoteHint.Height := 36;
  FLblRemoteHint.WordWrap := True;
  FLblRemoteHint.StyledSettings := [];
  FLblRemoteHint.TextSettings.Font.Size := 11;
  FLblRemoteHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblRemoteHint.Text := Tr('Settings.RemoteHint', '将此 ID 分享给其他设备，对方在"设备管理"中添加后即可建立连接。\n双方都需要添加对方的设备 ID 才能同步。');

  // 凭据加密导出/导入：口令保护，导出的文件不含任何明文凭据。
  FBtnExportConfig := TRectangle.Create(Self);
  FBtnExportConfig.Parent := FLayoutRemote;
  FBtnExportConfig.Position.X := 10;
  FBtnExportConfig.Position.Y := 330;
  FBtnExportConfig.Width := 90;
  FBtnExportConfig.Height := 28;
  FBtnExportConfig.Fill.Color := TAppTheme.BgInput;
  FBtnExportConfig.Stroke.Color := TAppTheme.Border;
  FBtnExportConfig.XRadius := 6;
  FBtnExportConfig.YRadius := 6;
  FBtnExportConfig.OnClick := BtnExportConfigClick;
  FBtnExportConfig.Cursor := crHandPoint;

  FLblBtnExportConfig := TLabel.Create(Self);
  FLblBtnExportConfig.Parent := FBtnExportConfig;
  FLblBtnExportConfig.Align := TAlignLayout.Client;
  FLblBtnExportConfig.StyledSettings := [];
  FLblBtnExportConfig.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblBtnExportConfig.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnExportConfig.HitTest := False;
  FLblBtnExportConfig.Text := uI18nText.Tr('Settings.ExportSecrets', '导出凭据');

  FBtnImportConfig := TRectangle.Create(Self);
  FBtnImportConfig.Parent := FLayoutRemote;
  FBtnImportConfig.Position.X := 108;
  FBtnImportConfig.Position.Y := 330;
  FBtnImportConfig.Width := 90;
  FBtnImportConfig.Height := 28;
  FBtnImportConfig.Fill.Color := TAppTheme.BgInput;
  FBtnImportConfig.Stroke.Color := TAppTheme.Border;
  FBtnImportConfig.XRadius := 6;
  FBtnImportConfig.YRadius := 6;
  FBtnImportConfig.OnClick := BtnImportConfigClick;
  FBtnImportConfig.Cursor := crHandPoint;

  FLblBtnImportConfig := TLabel.Create(Self);
  FLblBtnImportConfig.Parent := FBtnImportConfig;
  FLblBtnImportConfig.Align := TAlignLayout.Client;
  FLblBtnImportConfig.StyledSettings := [];
  FLblBtnImportConfig.TextSettings.FontColor := TAppTheme.TextPrimary;
  FLblBtnImportConfig.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnImportConfig.HitTest := False;
  FLblBtnImportConfig.Text := uI18nText.Tr('Settings.ImportSecrets', '导入凭据');

  FLblTransferHint := TLabel.Create(Self);
  FLblTransferHint.Parent := FLayoutRemote;
  FLblTransferHint.Position.X := 206;
  FLblTransferHint.Position.Y := 330;
  FLblTransferHint.Width := 290;
  FLblTransferHint.Height := 28;
  FLblTransferHint.WordWrap := True;
  FLblTransferHint.StyledSettings := [];
  FLblTransferHint.TextSettings.Font.Size := 11;
  FLblTransferHint.TextSettings.FontColor := TAppTheme.TextMuted;
  FLblTransferHint.Text := uI18nText.Tr('Settings.SecretTransferHint',
    '导出文件整体加密；导入会覆盖同名任务凭据。');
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
  FLblLanguageTitle.Text := '🌐 ' + Tr('Settings.LanguageSection', '语言');
  FLblLanguageTitle.StyledSettings := [];
  FLblLanguageTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblLanguageTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 跟随系统标签
  FLblFollowSystem := TLabel.Create(Self);
  FLblFollowSystem.Parent := FLayoutLanguage;
  FLblFollowSystem.Position.X := 10;
  FLblFollowSystem.Position.Y := 40;
  FLblFollowSystem.Width := 200;
  FLblFollowSystem.Text := Tr('Settings.FollowSystemLanguage', '跟随系统语言');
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
  FLblLanguage.Text := Tr('Settings.Language', '界面语言');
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
  FLblThemeTitle.Text := '🎨 ' + Tr('Settings.ThemeSection', '主题');
  FLblThemeTitle.StyledSettings := [];
  FLblThemeTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblThemeTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 主题模式标签
  FLblThemeMode := TLabel.Create(Self);
  FLblThemeMode.Parent := FLayoutTheme;
  FLblThemeMode.Position.X := 10;
  FLblThemeMode.Position.Y := 40;
  FLblThemeMode.Width := 200;
  FLblThemeMode.Text := Tr('Settings.ThemeMode', 'Appearance');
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
  FCboThemeMode.Items.Add(Tr('Settings.ThemeSystem', '跟随系统'));  // 跟随系统
  FCboThemeMode.Items.Add(Tr('Settings.ThemeLight', '浅色模式'));   // 浅色
  FCboThemeMode.Items.Add(Tr('Settings.ThemeDark', '深色模式'));    // 深色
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
  FLblDisplayTitle.Text := Tr('Settings.DisplaySection', '显示');
  FLblDisplayTitle.StyledSettings := [];
  FLblDisplayTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblDisplayTitle.TextSettings.Font.Style := [TFontStyle.fsBold];

  FLblDeviceView := TLabel.Create(Self);
  FLblDeviceView.Parent := FLayoutDisplay;
  FLblDeviceView.Position.X := 10;
  FLblDeviceView.Position.Y := 40;
  FLblDeviceView.Width := 200;
  FLblDeviceView.Text := Tr('Settings.DeviceViewMode', '设备视图');
  FLblDeviceView.StyledSettings := [];
  FLblDeviceView.TextSettings.FontColor := TAppTheme.TextPrimary;

  FCboDeviceView := TComboBox.Create(Self);
  FCboDeviceView.Parent := FLayoutDisplay;
  FCboDeviceView.Position.X := 220;
  FCboDeviceView.Position.Y := 35;
  FCboDeviceView.Width := 180;
  FCboDeviceView.Height := 28;
  FCboDeviceView.Items.Add(Tr('Settings.DeviceViewCards', '卡片'));
  FCboDeviceView.Items.Add(Tr('Settings.DeviceViewList', '列表'));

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
  FLblDeviceViewHint.Text := Tr('Settings.DeviceViewHint', '多数用户使用卡片视图即可。当设备较多、需要更密集地浏览时切换到列表视图。');
end;

procedure TSettingsForm.BtnCopyIDClick(Sender: TObject);
var
  ClipboardService: IFMXClipboardService;
  AsyncRef: IAsyncLifetime;
begin
  if FEditMyDeviceID.Text = '' then Exit;

  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService) then
  begin
    ClipboardService.SetClipboard(TValue.From<string>(FEditMyDeviceID.Text));
    FLblBtnCopyID.Text := '✓ ' + Tr('Settings.CopyIDSucceeded', '已复制');
    AsyncRef := GetAsyncRef;
    TAsyncLifetime.QueueDelayed(2000, AsyncRef,
      procedure(AOwner: TObject)
      begin
        TSettingsForm(AOwner).FLblBtnCopyID.Text := '📋 ' + Tr('Settings.CopyID', '复制');
      end);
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
    THbDialog.ShowInfo(Tr('Settings.Title', '设置'), Tr('Settings.MyDeviceIDUnavailable', 'Syncthing 未运行'));
    Exit;
  end;
  
  QRGen := TQRCodeGenerator.Create;
  try
    if not QRGen.Generate(DeviceID, qrMedium) then
    begin
      THbDialog.ShowInfo(Tr('Settings.Title', '设置'), Tr('Settings.QRCodeGenerateFailed', '二维码生成失败'));
      Exit;
    end;
    
    QRBitmap := QRGen.ToBitmap(6, 4);
    try
      // 创建弹出窗口显示 QR 码
      QRForm := TForm.CreateNew(Self);
      try
        QRForm.Caption := Tr('Settings.QRCodeTitle', '设备 ID 二维码');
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
        LblHint.Text := Tr('Settings.QRCodeHint', '其他设备可扫描此二维码快速添加本设备');
        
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
    Dlg.Title := Tr('Settings.SyncthingSelectTitle', '选择 syncthing.exe');
    Dlg.Filter := 'syncthing.exe|syncthing.exe|' + Tr('Common.AllFiles', '所有文件') + '|*.*';
    Dlg.Options := [TOpenOption.ofFileMustExist];
    if Dlg.Execute and Assigned(FEditSyncthingPath) then
      FEditSyncthingPath.Text := Dlg.FileName;
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.BtnExportConfigClick(Sender: TObject);
var
  Dlg: TSaveDialog;
  FileName, Password: string;
  Count: Integer;
begin
  if not DeepSyncUnlock.HasFeature(dfConfigTransfer) then
  begin
    THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
      uI18nText.Tr('Upgrade.FeatureUnavailable',
        'This feature requires a Professional or Enterprise edition'));
    Exit;
  end;
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Title := uI18nText.Tr('Settings.ExportSecretsTitle', '导出加密凭据');
    Dlg.Filter := 'DeepSync secrets|*.dss|' + uI18nText.Tr('Common.AllFiles', '所有文件') + '|*.*';
    Dlg.DefaultExt := 'dss';
    if not Dlg.Execute then
      Exit;
    FileName := Dlg.FileName;
  finally
    Dlg.Free;
  end;

  Password := '';
  if (not THbDialog.Prompt(uI18nText.Tr('Settings.ExportSecretsTitle', '导出加密凭据'),
    uI18nText.Tr('Settings.ExportPasswordPrompt', '设置导出口令（留空取消）：'), Password))
    or (Trim(Password) = '') then
    Exit;

  try
    Count := TSettingsConfigTransfer.ExportToFile(FileName, Password);
    THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
      Format(uI18nText.Tr('Settings.ExportDoneFmt', '已加密导出 %d 条凭据。'), [Count]));
  except
    on E: Exception do
      THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
        Format(uI18nText.Tr('Settings.ExportFailedFmt', '导出失败：%s'), [E.Message]));
  end;
end;

procedure TSettingsForm.BtnImportConfigClick(Sender: TObject);
var
  Dlg: TOpenDialog;
  FileName, Password: string;
  Count: Integer;
begin
  if not DeepSyncUnlock.HasFeature(dfConfigTransfer) then
  begin
    THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
      uI18nText.Tr('Upgrade.FeatureUnavailable',
        'This feature requires a Professional or Enterprise edition'));
    Exit;
  end;
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := uI18nText.Tr('Settings.ImportSecretsTitle', '导入加密凭据');
    Dlg.Filter := 'DeepSync secrets|*.dss|' + uI18nText.Tr('Common.AllFiles', '所有文件') + '|*.*';
    Dlg.Options := [TOpenOption.ofFileMustExist];
    if not Dlg.Execute then
      Exit;
    FileName := Dlg.FileName;
  finally
    Dlg.Free;
  end;

  Password := '';
  if (not THbDialog.Prompt(uI18nText.Tr('Settings.ImportSecretsTitle', '导入加密凭据'),
    uI18nText.Tr('Settings.ImportPasswordPrompt', '输入导出时设置的口令：'), Password))
    or (Trim(Password) = '') then
    Exit;

  try
    Count := TSettingsConfigTransfer.ImportFromFile(FileName, Password);
    THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
      Format(uI18nText.Tr('Settings.ImportDoneFmt', '已导入 %d 条凭据。'), [Count]));
  except
    on E: Exception do
      THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
        Format(uI18nText.Tr('Settings.ImportFailedFmt', '导入失败（口令错误或文件已损坏，未写入任何凭据）：%s'), [E.Message]));
  end;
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
  AsyncRef: IAsyncLifetime;
  PreferredPath: string;
begin
  PreferredPath := Trim(APreferredSyncthingPath);
  if PreferredPath = '' then
    PreferredPath := Trim(GetConfig('Syncthing.Path', ''));
  AsyncRef := GetAsyncRef;

  if Assigned(FEditMyDeviceID) then
  begin
    FEditMyDeviceID.Text := '';
    FEditMyDeviceID.TextPrompt := Tr('Settings.MyDeviceIDLoading', '正在获取...');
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

    TAsyncLifetime.Queue(AsyncRef,
      procedure(AOwner: TObject)
      var
        Form: TSettingsForm;
      begin
        Form := TSettingsForm(AOwner);
        if not Assigned(Form.FEditMyDeviceID) then
          Exit;

        if MyID <> '' then
          Form.FEditMyDeviceID.Text := MyID
        else
          Form.FEditMyDeviceID.TextPrompt := Tr('Settings.MyDeviceIDUnavailable', 'Syncthing 未运行');
      end);
  end).Start;
end;

procedure TSettingsForm.BtnRunSyncthingClick(Sender: TObject);
var
  AsyncRef: IAsyncLifetime;
  SyncthingPath: string;
begin
  SyncthingPath := '';
  if Assigned(FEditSyncthingPath) then
    SyncthingPath := Trim(FEditSyncthingPath.Text);

  if SyncthingPath <> '' then
    SetConfig('Syncthing.Path', SyncthingPath);

  if Assigned(FLblBtnRunSyncthing) then
    FLblBtnRunSyncthing.Text := uI18nText.Tr('Settings.StartingSyncthing', '启动中');

  AsyncRef := GetAsyncRef;
  // 启动权归 Agent 进程：UI 侧只发 IPC 请求，避免两套进程同时拉起 Syncthing
  TThread.CreateAnonymousThread(procedure
  var
    Supervisor: TOmniAgentSupervisor;
    Queued: Boolean;
    ErrorText: string;
  begin
    Queued := False;
    ErrorText := '';
    Supervisor := TOmniAgentSupervisor.Create;
    try
      try
        Queued := Supervisor.TryWarmupSyncthing;
        if not Queued then
          ErrorText := Supervisor.LastError;
      except
        on E: Exception do
          ErrorText := E.Message;
      end;
    finally
      Supervisor.Free;
    end;

    TAsyncLifetime.Queue(AsyncRef,
      procedure(AOwner: TObject)
      var
        Form: TSettingsForm;
      begin
        Form := TSettingsForm(AOwner);
        if Assigned(Form.FLblBtnRunSyncthing) then
          Form.FLblBtnRunSyncthing.Text := uI18nText.Tr('Settings.RunSyncthing', '运行');

        if Queued then
        begin
          Form.LoadMyDeviceIDAsync(SyncthingPath);
          THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'),
            uI18nText.Tr('Settings.SyncthingWarmupQueued',
              '已向设备服务请求启动 Syncthing，正在读取机器 ID。'));
        end
        else
          THbDialog.ShowInfo(uI18nText.Tr('Settings.Title', '设置'), Format(
            uI18nText.Tr('Settings.SyncthingStartFailedFmt', 'Syncthing 启动失败: %s'),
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
  FLblStartupTitle.Text := '🚀 ' + Tr('Settings.StartupSection', '启动设置');
  FLblStartupTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblStartupTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 开机自启动标签
  FLblAutoStart := TLabel.Create(Self);
  FLblAutoStart.Parent := FLayoutStartup;
  FLblAutoStart.Position.X := 10;
  FLblAutoStart.Position.Y := 35;
  FLblAutoStart.Width := 200;
  FLblAutoStart.Text := Tr('Settings.AutoStart', '开机自动启动');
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
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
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
  ShadowEffect.ShadowColor := TAppTheme.Shadow;
  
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
  BtnReset.Fill.Color := TAppTheme.Warning;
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
  LblTitle.Text := '⚙️ ' + Tr('Settings.Title', '设置');

  if Assigned(FTabGeneral) then
    FTabGeneral.Text := uI18nText.Tr('Settings.SyncSection', 'Sync');
  if Assigned(FTabRemote) then
    FTabRemote.Text := uI18nText.Tr('Settings.RemoteSection', 'Remote');
  if Assigned(FTabAppearance) then
    FTabAppearance.Text := uI18nText.Tr('Settings.ThemeMode', 'Appearance');
  {$IFDEF MSWINDOWS}
  if Assigned(FTabStartup) then
    FTabStartup.Text := uI18nText.Tr('Settings.StartupSection', 'Startup');
  {$ENDIF}
  
  // 同步设置
  LblSyncTitle.Text := '🔄 ' + Tr('Settings.SyncSection', '同步设置');
  LblParallelCopy.Text := Tr('Settings.ParallelCopy', '启用并行复制');
  LblParallelThreads.Text := Tr('Settings.ParallelThreads', '并行线程数');
  LblHashCompare.Text := Tr('Settings.HashCompare', '启用哈希比对');
  
  // 文件复制设置
  LblFileCopyTitle.Text := '📁 ' + Tr('Settings.FileCopySection', '文件复制');
  LblBufferSize.Text := Tr('Settings.BufferSize', '缓冲区大小 (MB)');
  LblRetryCount.Text := Tr('Settings.RetryCount', '重试次数');
  
  // 回收站设置
  LblRecycleTitle.Text := '🗑️ ' + Tr('Settings.RecycleSection', '回收站');
  LblRetentionDays.Text := Tr('Settings.RetentionDays', '保留天数');
  LblCleanupInterval.Text := Tr('Settings.CleanupInterval', '清理间隔 (小时)');
  
  // 日志设置
  LblLogTitle.Text := '📝 ' + Tr('Settings.LogSection', '日志');
  LblDebugOutput.Text := Tr('Settings.DebugOutput', '调试输出');
  LblFileLogging.Text := Tr('Settings.FileLogging', '文件日志');
  LblLogInterval.Text := Tr('Settings.LogInterval', '详细日志间隔（文件数）');
  
  // 按钮
  LblBtnSave.Text := '💾 ' + Tr('Common.Save', '保存');
  LblBtnReset.Text := '🔄 ' + Tr('Settings.ResetDefaults', '恢复默认');
  LblBtnCancel.Text := Tr('Common.Cancel', '取消');

  if Assigned(FLblDisplayTitle) then
    FLblDisplayTitle.Text := '🗂️ ' + Tr('Settings.DisplaySection', '显示');
  if Assigned(FLblDeviceView) then
    FLblDeviceView.Text := Tr('Settings.DeviceViewMode', '设备视图');
  if Assigned(FLblDeviceViewHint) then
    FLblDeviceViewHint.Text := Tr('Settings.DeviceViewHint', '多数用户使用卡片视图即可。当设备较多、需要更密集地浏览时切换到列表视图。');
  if Assigned(FCboDeviceView) then
  begin
    FCboDeviceView.Items.Clear;
    FCboDeviceView.Items.Add(Tr('Settings.DeviceViewCards', '卡片'));
    FCboDeviceView.Items.Add(Tr('Settings.DeviceViewList', '列表'));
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
    LblTitle.Text := '⚙️ ' + Tr('Settings.Title', '设置');

  // 分类 Tab
  if Assigned(FTabGeneral) then
    FTabGeneral.Text := uI18nText.Tr('Settings.SyncSection', 'Sync');
  if Assigned(FTabRemote) then
    FTabRemote.Text := uI18nText.Tr('Settings.RemoteSection', 'Remote');
  if Assigned(FTabAppearance) then
    FTabAppearance.Text := uI18nText.Tr('Settings.ThemeMode', 'Appearance');
  {$IFDEF MSWINDOWS}
  if Assigned(FTabStartup) then
    FTabStartup.Text := uI18nText.Tr('Settings.StartupSection', 'Startup');
  {$ENDIF}

  // 远程同步
  if Assigned(FLblRemoteTitle) then
    FLblRemoteTitle.Text := '🌐 ' + Tr('Settings.RemoteSection', '远程同步');
  if Assigned(FLblMyDeviceID) then
    FLblMyDeviceID.Text := Tr('Settings.MyDeviceID', '本机设备 ID');
  if Assigned(FEditMyDeviceID) then
    FEditMyDeviceID.TextPrompt := Tr('Settings.MyDeviceIDUnavailable', 'Syncthing 未运行');
  if Assigned(FLblBtnCopyID) then
    FLblBtnCopyID.Text := '📋 ' + Tr('Settings.CopyID', '复制');
  if Assigned(FLblBtnShowQR) then
    FLblBtnShowQR.Text := Tr('Settings.ShowQR', '二维码');
  if Assigned(FLblSyncthingPath) then
    FLblSyncthingPath.Text := Tr('Settings.SyncthingPath', 'Syncthing 可执行文件路径');
  if Assigned(FEditSyncthingPath) then
    FEditSyncthingPath.TextPrompt := Tr('Settings.SyncthingPathHint', '可选：syncthing.exe 的完整路径');
  if Assigned(FLblBtnBrowseSyncthing) then
    FLblBtnBrowseSyncthing.Text := Tr('Common.Browse', 'Browse...');
  if Assigned(FLblDiscoveryServer) then
    FLblDiscoveryServer.Text := uI18nText.Tr('Settings.PrivateDiscoveryServer', '私有发现服务器');
  if Assigned(FEditDiscoveryServer) then
    FEditDiscoveryServer.TextPrompt := uI18nText.Tr('Settings.PrivateDiscoveryServerHint', 'https://192.168.x.x:8443/?id=SERVER_ID，留空不启用');
  if Assigned(FLblRelayServer) then
    FLblRelayServer.Text := uI18nText.Tr('Settings.PrivateRelayAddress', '私有中继地址');
  if Assigned(FEditRelayServer) then
    FEditRelayServer.TextPrompt := uI18nText.Tr('Settings.PrivateRelayAddressHint', 'relay://192.168.x.x:22067/?id=<RELAY_DEVICE_ID>，留空使用默认监听');
  if Assigned(FLblAirGapHint) then
    FLblAirGapHint.Text := uI18nText.Tr('Settings.AirGapNetworkHint', '仅放行显式填写的内网地址；公网地址视为配置错误。修改后需重启 Syncthing。');
  if Assigned(FLblRemoteHint) then
    FLblRemoteHint.Text := Tr('Settings.RemoteHint', '将此 ID 分享给其他设备，对方在"设备管理"中添加后即可建立连接。\n双方都需要添加对方的设备 ID 才能同步。');
  if Assigned(FLblBtnExportConfig) then
    FLblBtnExportConfig.Text := uI18nText.Tr('Settings.ExportSecrets', '导出凭据');
  if Assigned(FLblBtnImportConfig) then
    FLblBtnImportConfig.Text := uI18nText.Tr('Settings.ImportSecrets', '导入凭据');
  if Assigned(FLblTransferHint) then
    FLblTransferHint.Text := uI18nText.Tr('Settings.SecretTransferHint',
      '导出文件整体加密；导入会覆盖同名任务凭据。');

  // 语言
  if Assigned(FLblLanguageTitle) then
    FLblLanguageTitle.Text := '🌐 ' + Tr('Settings.LanguageSection', '语言');
  if Assigned(FLblFollowSystem) then
    FLblFollowSystem.Text := Tr('Settings.FollowSystemLanguage', '跟随系统语言');
  if Assigned(FLblLanguage) then
    FLblLanguage.Text := Tr('Settings.Language', '界面语言');

  // 外观
  if Assigned(FLblThemeTitle) then
    FLblThemeTitle.Text := '🎨 ' + Tr('Settings.ThemeSection', '主题');
  if Assigned(FLblThemeMode) then
    FLblThemeMode.Text := Tr('Settings.ThemeMode', 'Appearance');
  if Assigned(FCboThemeMode) then
  begin
    ThemeIdx := FCboThemeMode.ItemIndex;
    FCboThemeMode.Items.Clear;
    FCboThemeMode.Items.Add(Tr('Settings.ThemeSystem', '跟随系统'));
    FCboThemeMode.Items.Add(Tr('Settings.ThemeLight', '浅色模式'));
    FCboThemeMode.Items.Add(Tr('Settings.ThemeDark', '深色模式'));
    FCboThemeMode.ItemIndex := ThemeIdx;
  end;

  // 显示
  if Assigned(FLblDisplayTitle) then
    FLblDisplayTitle.Text := '🗂️ ' + Tr('Settings.DisplaySection', '显示');
  if Assigned(FLblDeviceView) then
    FLblDeviceView.Text := Tr('Settings.DeviceViewMode', '设备视图');
  if Assigned(FLblDeviceViewHint) then
    FLblDeviceViewHint.Text := Tr('Settings.DeviceViewHint', '多数用户使用卡片视图即可。当设备较多、需要更密集地浏览时切换到列表视图。');
  if Assigned(FCboDeviceView) then
  begin
    DeviceIdx := FCboDeviceView.ItemIndex;
    FCboDeviceView.Items.Clear;
    FCboDeviceView.Items.Add(Tr('Settings.DeviceViewCards', '卡片'));
    FCboDeviceView.Items.Add(Tr('Settings.DeviceViewList', '列表'));
    FCboDeviceView.ItemIndex := DeviceIdx;
  end;

  // 启动
  {$IFDEF MSWINDOWS}
  if Assigned(FLblStartupTitle) then
    FLblStartupTitle.Text := '🚀 ' + Tr('Settings.StartupSection', '启动设置');
  if Assigned(FLblAutoStart) then
    FLblAutoStart.Text := Tr('Settings.AutoStart', '开机自动启动');
  {$ENDIF}

  // 同步设置
  if Assigned(LblSyncTitle) then
    LblSyncTitle.Text := '🔄 ' + Tr('Settings.SyncSection', '同步设置');
  if Assigned(LblParallelCopy) then
    LblParallelCopy.Text := Tr('Settings.ParallelCopy', '启用并行复制');
  if Assigned(LblParallelThreads) then
    LblParallelThreads.Text := Tr('Settings.ParallelThreads', '并行线程数');
  if Assigned(LblHashCompare) then
    LblHashCompare.Text := Tr('Settings.HashCompare', '启用哈希比对');

  // 文件复制设置
  if Assigned(LblFileCopyTitle) then
    LblFileCopyTitle.Text := '📁 ' + Tr('Settings.FileCopySection', '文件复制');
  if Assigned(LblBufferSize) then
    LblBufferSize.Text := Tr('Settings.BufferSize', '缓冲区大小 (MB)');
  if Assigned(LblRetryCount) then
    LblRetryCount.Text := Tr('Settings.RetryCount', '重试次数');

  // 回收站设置
  if Assigned(LblRecycleTitle) then
    LblRecycleTitle.Text := '🗑️ ' + Tr('Settings.RecycleSection', '回收站');
  if Assigned(LblRetentionDays) then
    LblRetentionDays.Text := Tr('Settings.RetentionDays', '保留天数');
  if Assigned(LblCleanupInterval) then
    LblCleanupInterval.Text := Tr('Settings.CleanupInterval', '清理间隔 (小时)');

  // 日志设置
  if Assigned(LblLogTitle) then
    LblLogTitle.Text := '📝 ' + Tr('Settings.LogSection', '日志');
  if Assigned(LblDebugOutput) then
    LblDebugOutput.Text := Tr('Settings.DebugOutput', '调试输出');
  if Assigned(LblFileLogging) then
    LblFileLogging.Text := Tr('Settings.FileLogging', '文件日志');
  if Assigned(LblLogInterval) then
    LblLogInterval.Text := Tr('Settings.LogInterval', '详细日志间隔（文件数）');

  // 按钮
  if Assigned(LblBtnSave) then
    LblBtnSave.Text := '💾 ' + Tr('Common.Save', '保存');
  if Assigned(LblBtnReset) then
    LblBtnReset.Text := '🔄 ' + Tr('Settings.ResetDefaults', '恢复默认');
  if Assigned(LblBtnCancel) then
    LblBtnCancel.Text := Tr('Common.Cancel', '取消');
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
  
  if Assigned(FEditSyncthingPath) then
    FEditSyncthingPath.Text := GetConfig('Syncthing.Path', '');

  // 内网私有发现/中继地址（DB1 Network.* 键；AirGappedMode 由任务管理器负责）
  if Assigned(FEditDiscoveryServer) then
    FEditDiscoveryServer.Text := Config.AirGap.DiscoveryServer;
  if Assigned(FEditRelayServer) then
    FEditRelayServer.Text := Config.AirGap.RelayServer;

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

function TSettingsForm.SaveSettings: Boolean;
var
  Config: TAppConfig;
  SyncDefaults: TSyncTaskDefaults;
  FileCopyConfig: TFileCopyConfig;
  RecycleConfig: TRecycleBinConfig;
  LogConfig: TLogConfig;
  AirGapConfig, PreviousAirGapConfig: TAirGapConfig;
  NetworkChanged: Boolean;
  Supervisor: TOmniAgentSupervisor;
begin
  Result := False;
  if (Assigned(FEditDiscoveryServer) and
      (Trim(FEditDiscoveryServer.Text) <> '') or
     Assigned(FEditRelayServer) and (Trim(FEditRelayServer.Text) <> '')) and
     not DeepSyncUnlock.HasFeature(dfPrivateRelay) then
  begin
    FLblAirGapHint.Text := uI18nText.Tr('Upgrade.FeatureUnavailable',
      'This feature requires a Professional or Enterprise edition');
    FLblAirGapHint.TextSettings.FontColor := TAppTheme.Error;
    Exit;
  end;
  if Assigned(FEditDiscoveryServer) and
     not TSyncthingAPI.IsPrivateDiscoveryServer(Trim(FEditDiscoveryServer.Text)) then
  begin
    FLblAirGapHint.Text := uI18nText.Tr('Settings.InvalidPrivateEndpoint',
      '发现服务器仅允许私网 IP、回环地址或 localhost；公网地址和主机名将被拒绝。');
    FLblAirGapHint.TextSettings.FontColor := TAppTheme.Error;
    Exit;
  end;
  if Assigned(FEditRelayServer) and
     not TSyncthingAPI.IsPrivateRelayAddress(Trim(FEditRelayServer.Text)) then
  begin
    FLblAirGapHint.Text := uI18nText.Tr('Settings.InvalidPrivateEndpoint',
      '中继地址仅允许私网 IP、回环地址或 localhost；公网地址和主机名将被拒绝。');
    FLblAirGapHint.TextSettings.FontColor := TAppTheme.Error;
    Exit;
  end;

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
  
  // 内网私有发现/中继地址（DB1 Network.* 键；不改 AirGappedMode）
  PreviousAirGapConfig := Config.AirGap;
  AirGapConfig := Config.AirGap;
  if Assigned(FEditDiscoveryServer) then
    AirGapConfig.DiscoveryServer := Trim(FEditDiscoveryServer.Text);
  if Assigned(FEditRelayServer) then
    AirGapConfig.RelayServer := Trim(FEditRelayServer.Text);
  Config.AirGap := AirGapConfig;
  NetworkChanged :=
    not SameText(PreviousAirGapConfig.DiscoveryServer, AirGapConfig.DiscoveryServer) or
    not SameText(PreviousAirGapConfig.RelayServer, AirGapConfig.RelayServer);

  // 保存到 DeepBase 配置库
  Config.Save;

  if Assigned(FEditSyncthingPath) then
    SetConfig('Syncthing.Path', Trim(FEditSyncthingPath.Text));

  if NetworkChanged then
  begin
    Supervisor := TOmniAgentSupervisor.Create;
    try
      if not Supervisor.TryApplyNetworkPolicy then
      begin
        FLblAirGapHint.Text := Format(uI18nText.Tr('Settings.NetworkApplyFailedFmt',
          '网络策略应用失败：%s'), [Supervisor.LastError]);
        FLblAirGapHint.TextSettings.FontColor := TAppTheme.Error;
        Exit;
      end;
    finally
      Supervisor.Free;
    end;
  end;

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
  Result := True;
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
    THbDialog.ShowInfo(Tr('Settings.Title', '设置'), Tr('Settings.LanguageChangeHint', '语言设置已变更，部分界面元素需重启后生效。'));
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
  if not SaveSettings then
    Exit;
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
