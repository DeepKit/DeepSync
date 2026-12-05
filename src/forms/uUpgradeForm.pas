unit uUpgradeForm;

{ ============================================================================
  DeepSync upgrade and licensing UI
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.JSON, System.Threading, System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.Effects,
  FMX.Memo, FMX.ScrollBox, FMX.ListBox, FMX.Platform,
  uAppTheme, uDeepSyncUnlock, uQRCode, uAsyncLifetime, DeepBase.i18n,
  DeepBase.Licensing, DeepBase.Commerce.Types, DeepBase.FMX.HB.Dialogs,
  uAgentSupervisor, uI18nText;

type
  TUpgradeForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    BtnClose: TRectangle;
    LblBtnClose: TLabel;
    ScrollContent: TVertScrollBox;

    LayoutStatus: TLayout;
    LblCurrentTier: TLabel;
    LblTierValue: TLabel;
    LblTrialInfo: TLabel;

    LayoutFeatures: TLayout;
    LblFeaturesTitle: TLabel;
    ScrollFeatures: TVertScrollBox;

    LayoutProducts: TLayout;
    LblProductsTitle: TLabel;
    ScrollProducts: TVertScrollBox;
    LayoutLoading: TLayout;
    CircleLoading: TCircle;
    LblLoading: TLabel;

    LayoutPayment: TLayout;
    LblPaymentTitle: TLabel;
    RectQRCode: TRectangle;
    ImgQRCode: TImage;
    LblPaymentHint: TLabel;
    LblOrderStatus: TLabel;
    BtnCancelPayment: TRectangle;
    LblBtnCancelPayment: TLabel;

    LayoutUnlock: TLayout;
    LblUnlockTitle: TLabel;
    EditUnlockCode: TEdit;
    BtnApplyCode: TRectangle;
    LblBtnApplyCode: TLabel;
    LblUnlockHint: TLabel;
    BtnImportLicense: TRectangle;
    LblBtnImportLicense: TLabel;
    BtnStartTrial: TRectangle;
    LblBtnStartTrial: TLabel;

    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure BtnApplyCodeClick(Sender: TObject);
    procedure BtnCancelPaymentClick(Sender: TObject);
    procedure BtnImportLicenseClick(Sender: TObject);
    procedure BtnStartTrialClick(Sender: TObject);
    procedure HandleBuyButtonClick(Sender: TObject);
  private
    FLifetime: IAsyncLifetime;
    FProducts: TArray<TCommerceProductData>;
    FPurchaseGate: IAsyncInFlight;
    FQRCodeGenerator: TQRCodeGenerator;

    procedure BuildUI;
    procedure ApplyTheme;
    procedure LoadCurrentStatus;
    procedure LoadFeatures;
    procedure ApplyOfflineControls;
    procedure LoadProducts;
    procedure DisplayProducts;
    procedure DisplayPaymentQR(const AQRData: string);
    procedure ClearQRImage;
    procedure HidePayment;
    procedure StartPurchase(const AProduct: TCommerceProductData);
    procedure PurchaseStarted(const AGate: IAsyncInFlight; AStarted: Boolean;
      const AQRData, AError: string);
    procedure PurchaseFinished(const AGate: IAsyncInFlight; ASuccess: Boolean;
      ATimedOut: Boolean; const AError: string);
    procedure ImportOfflineLicense;
    procedure StartOfflineTrial;
    procedure ApplyOfflineNetworkPolicy;
    procedure ApplyUnlockCodeInternal;
  public
    class procedure ShowUpgradeDialog;
  end;

implementation

{$R *.fmx}

{ TUpgradeForm }

procedure TUpgradeForm.HandleBuyButtonClick(Sender: TObject);
var
  Idx: Integer;
begin
  if DeepSyncUnlock.AirGappedMode then
  begin
    ImportOfflineLicense;
    Exit;
  end;
  Idx := TRectangle(Sender).Tag;
  if (Idx >= 0) and (Idx < Length(FProducts)) then
    StartPurchase(FProducts[Idx]);
end;

class procedure TUpgradeForm.ShowUpgradeDialog;
var
  Form: TUpgradeForm;
begin
  Form := TUpgradeForm.Create(nil);
  try
    Form.ShowModal;
  finally
    Form.Free;
  end;
end;

procedure TUpgradeForm.FormCreate(Sender: TObject);
begin
  Caption := Tr('Upgrade.Title', '升级到 PRO');
  FLifetime := TAsyncLifetime.Create(Self);
  FQRCodeGenerator := TQRCodeGenerator.Create;

  BuildUI;
  ApplyTheme;
  LoadCurrentStatus;
  LoadProducts;
end;

procedure TUpgradeForm.FormDestroy(Sender: TObject);
begin
  if Assigned(FPurchaseGate) then
    FPurchaseGate.Finish;
  FLifetime.Detach;
  FQRCodeGenerator.Free;
  inherited;
end;

procedure TUpgradeForm.BuildUI;
var
  MainLayout: TLayout;
  LayoutHeader: TLayout;
begin
  RectBackground := TRectangle.Create(Self);
  RectBackground.Align := TAlignLayout.Client;
  RectBackground.Stroke.Kind := TBrushKind.None;
  AddObject(RectBackground);

  RectPanel := TRectangle.Create(Self);
  RectPanel.Align := TAlignLayout.Client;
  RectPanel.Margins.Left := 12;
  RectPanel.Margins.Right := 12;
  RectPanel.Margins.Top := 12;
  RectPanel.Margins.Bottom := 12;
  RectPanel.XRadius := 8;
  RectPanel.YRadius := 8;
  RectBackground.AddObject(RectPanel);

  MainLayout := TLayout.Create(Self);
  MainLayout.Align := TAlignLayout.Client;
  RectPanel.AddObject(MainLayout);

  LayoutHeader := TLayout.Create(Self);
  LayoutHeader.Height := 40;
  LayoutHeader.Align := TAlignLayout.Top;
  MainLayout.AddObject(LayoutHeader);

  LblTitle := TLabel.Create(Self);
  LblTitle.Text := Tr('Upgrade.Title', '升级到 PRO');
  LblTitle.Font.Size := 18;
  LblTitle.Font.Style := [TFontStyle.fsBold];
  LblTitle.Align := TAlignLayout.Left;
  LblTitle.Margins.Left := 10;
  LayoutHeader.AddObject(LblTitle);

  BtnClose := TRectangle.Create(Self);
  BtnClose.Width := 60;
  BtnClose.Height := 30;
  BtnClose.Align := TAlignLayout.Right;
  BtnClose.Stroke.Kind := TBrushKind.None;
  BtnClose.XRadius := 5;
  BtnClose.YRadius := 5;
  BtnClose.OnClick := BtnCloseClick;
  BtnClose.Margins.Right := 10;
  LayoutHeader.AddObject(BtnClose);

  LblBtnClose := TLabel.Create(Self);
  LblBtnClose.Text := Tr('Common.Close', '关闭');
  LblBtnClose.Align := TAlignLayout.Client;
  LblBtnClose.TextAlign := TTextAlign.Center;
  BtnClose.AddObject(LblBtnClose);

  ScrollContent := TVertScrollBox.Create(Self);
  ScrollContent.Align := TAlignLayout.Client;
  MainLayout.AddObject(ScrollContent);

  LayoutStatus := TLayout.Create(Self);
  LayoutStatus.Height := 95;
  LayoutStatus.Align := TAlignLayout.Top;
  ScrollContent.AddObject(LayoutStatus);

  LblCurrentTier := TLabel.Create(Self);
  LblCurrentTier.Text := Tr('Upgrade.CurrentTier', '当前等级：');
  LblCurrentTier.Align := TAlignLayout.Top;
  LblCurrentTier.Height := 25;
  LblCurrentTier.StyledSettings := [];
  LblCurrentTier.Font.Size := 14;
  LblCurrentTier.Margins.Left := 10;
  LayoutStatus.AddObject(LblCurrentTier);

  LblTierValue := TLabel.Create(Self);
  LblTierValue.Text := '';
  LblTierValue.Align := TAlignLayout.Top;
  LblTierValue.Height := 30;
  LblTierValue.StyledSettings := [];
  LblTierValue.Font.Size := 18;
  LblTierValue.Font.Style := [TFontStyle.fsBold];
  LblTierValue.Margins.Left := 10;
  LayoutStatus.AddObject(LblTierValue);

  LblTrialInfo := TLabel.Create(Self);
  LblTrialInfo.Text := '';
  LblTrialInfo.Align := TAlignLayout.Top;
  LblTrialInfo.Height := 30;
  LblTrialInfo.StyledSettings := [];
  LblTrialInfo.Font.Size := 12;
  LblTrialInfo.Margins.Left := 10;
  LayoutStatus.AddObject(LblTrialInfo);

  LayoutFeatures := TLayout.Create(Self);
  LayoutFeatures.Height := 210;
  LayoutFeatures.Align := TAlignLayout.Top;
  ScrollContent.AddObject(LayoutFeatures);

  LblFeaturesTitle := TLabel.Create(Self);
  LblFeaturesTitle.Text := Tr('Upgrade.Features', 'PRO 功能');
  LblFeaturesTitle.Align := TAlignLayout.Top;
  LblFeaturesTitle.Height := 25;
  LblFeaturesTitle.StyledSettings := [];
  LblFeaturesTitle.Font.Size := 14;
  LblFeaturesTitle.Font.Style := [TFontStyle.fsBold];
  LblFeaturesTitle.Margins.Left := 10;
  LayoutFeatures.AddObject(LblFeaturesTitle);

  ScrollFeatures := TVertScrollBox.Create(Self);
  ScrollFeatures.Align := TAlignLayout.Client;
  LayoutFeatures.AddObject(ScrollFeatures);

  LayoutProducts := TLayout.Create(Self);
  LayoutProducts.Height := 180;
  LayoutProducts.Align := TAlignLayout.Top;
  ScrollContent.AddObject(LayoutProducts);

  LblProductsTitle := TLabel.Create(Self);
  LblProductsTitle.Text := Tr('Upgrade.Products', '选择套餐');
  LblProductsTitle.Align := TAlignLayout.Top;
  LblProductsTitle.Height := 25;
  LblProductsTitle.StyledSettings := [];
  LblProductsTitle.Font.Size := 14;
  LblProductsTitle.Font.Style := [TFontStyle.fsBold];
  LblProductsTitle.Margins.Left := 10;
  LayoutProducts.AddObject(LblProductsTitle);

  ScrollProducts := TVertScrollBox.Create(Self);
  ScrollProducts.Align := TAlignLayout.Client;
  LayoutProducts.AddObject(ScrollProducts);

  LayoutLoading := TLayout.Create(Self);
  LayoutLoading.Height := 60;
  LayoutLoading.Align := TAlignLayout.Top;
  LayoutLoading.Visible := False;
  ScrollContent.AddObject(LayoutLoading);

  CircleLoading := TCircle.Create(Self);
  CircleLoading.Width := 30;
  CircleLoading.Height := 30;
  CircleLoading.Align := TAlignLayout.Left;
  CircleLoading.Stroke.Kind := TBrushKind.None;
  CircleLoading.Margins.Left := 10;
  LayoutLoading.AddObject(CircleLoading);

  LblLoading := TLabel.Create(Self);
  LblLoading.Text := Tr('Upgrade.Loading', '加载中...');
  LblLoading.Align := TAlignLayout.Left;
  LblLoading.Width := 240;
  LblLoading.Height := 30;
  LblLoading.StyledSettings := [];
  LblLoading.Font.Size := 12;
  LblLoading.Margins.Left := 10;
  LayoutLoading.AddObject(LblLoading);

  LayoutPayment := TLayout.Create(Self);
  LayoutPayment.Height := 290;
  LayoutPayment.Align := TAlignLayout.Top;
  LayoutPayment.Visible := False;
  ScrollContent.AddObject(LayoutPayment);

  LblPaymentTitle := TLabel.Create(Self);
  LblPaymentTitle.Text := Tr('Upgrade.Payment', '扫码支付');
  LblPaymentTitle.Align := TAlignLayout.Top;
  LblPaymentTitle.Height := 25;
  LblPaymentTitle.StyledSettings := [];
  LblPaymentTitle.Font.Size := 14;
  LblPaymentTitle.Font.Style := [TFontStyle.fsBold];
  LblPaymentTitle.Margins.Left := 10;
  LayoutPayment.AddObject(LblPaymentTitle);

  RectQRCode := TRectangle.Create(Self);
  RectQRCode.Width := 200;
  RectQRCode.Height := 200;
  RectQRCode.Align := TAlignLayout.Top;
  RectQRCode.XRadius := 8;
  RectQRCode.YRadius := 8;
  LayoutPayment.AddObject(RectQRCode);

  ImgQRCode := TImage.Create(Self);
  ImgQRCode.Align := TAlignLayout.Client;
  ImgQRCode.WrapMode := TImageWrapMode.Stretch;
  RectQRCode.AddObject(ImgQRCode);

  LblPaymentHint := TLabel.Create(Self);
  LblPaymentHint.Text := Tr('Upgrade.PaymentHint', '请使用微信或支付宝扫码支付');
  LblPaymentHint.Align := TAlignLayout.Top;
  LblPaymentHint.Height := 25;
  LblPaymentHint.StyledSettings := [];
  LblPaymentHint.Font.Size := 12;
  LblPaymentHint.TextAlign := TTextAlign.Center;
  LayoutPayment.AddObject(LblPaymentHint);

  LblOrderStatus := TLabel.Create(Self);
  LblOrderStatus.Text := '';
  LblOrderStatus.Align := TAlignLayout.Top;
  LblOrderStatus.Height := 25;
  LblOrderStatus.StyledSettings := [];
  LblOrderStatus.Font.Size := 12;
  LblOrderStatus.TextAlign := TTextAlign.Center;
  LayoutPayment.AddObject(LblOrderStatus);

  BtnCancelPayment := TRectangle.Create(Self);
  BtnCancelPayment.Width := 100;
  BtnCancelPayment.Height := 35;
  BtnCancelPayment.Align := TAlignLayout.Top;
  BtnCancelPayment.Stroke.Kind := TBrushKind.None;
  BtnCancelPayment.XRadius := 5;
  BtnCancelPayment.YRadius := 5;
  BtnCancelPayment.OnClick := BtnCancelPaymentClick;
  LayoutPayment.AddObject(BtnCancelPayment);

  LblBtnCancelPayment := TLabel.Create(Self);
  LblBtnCancelPayment.Text := Tr('Upgrade.CancelPayment', '取消支付');
  LblBtnCancelPayment.Align := TAlignLayout.Client;
  LblBtnCancelPayment.TextAlign := TTextAlign.Center;
  BtnCancelPayment.AddObject(LblBtnCancelPayment);

  LayoutUnlock := TLayout.Create(Self);
  LayoutUnlock.Height := 230;
  LayoutUnlock.Align := TAlignLayout.Top;
  ScrollContent.AddObject(LayoutUnlock);

  LblUnlockTitle := TLabel.Create(Self);
  LblUnlockTitle.Text := Tr('Upgrade.UnlockCode', '解锁码');
  LblUnlockTitle.Align := TAlignLayout.Top;
  LblUnlockTitle.Height := 25;
  LblUnlockTitle.StyledSettings := [];
  LblUnlockTitle.Font.Size := 14;
  LblUnlockTitle.Font.Style := [TFontStyle.fsBold];
  LblUnlockTitle.Margins.Left := 10;
  LayoutUnlock.AddObject(LblUnlockTitle);

  EditUnlockCode := TEdit.Create(Self);
  EditUnlockCode.Align := TAlignLayout.Top;
  EditUnlockCode.Height := 35;
  EditUnlockCode.TextPrompt := Tr('Upgrade.EnterCode', '输入解锁码');
  EditUnlockCode.TextSettings.Font.Size := 14;
  EditUnlockCode.Margins.Left := 10;
  EditUnlockCode.Margins.Right := 10;
  LayoutUnlock.AddObject(EditUnlockCode);

  BtnApplyCode := TRectangle.Create(Self);
  BtnApplyCode.Width := 120;
  BtnApplyCode.Height := 35;
  BtnApplyCode.Align := TAlignLayout.Top;
  BtnApplyCode.Stroke.Kind := TBrushKind.None;
  BtnApplyCode.XRadius := 5;
  BtnApplyCode.YRadius := 5;
  BtnApplyCode.OnClick := BtnApplyCodeClick;
  LayoutUnlock.AddObject(BtnApplyCode);

  LblBtnApplyCode := TLabel.Create(Self);
  LblBtnApplyCode.Text := Tr('Upgrade.ApplyCode', '激活');
  LblBtnApplyCode.Align := TAlignLayout.Client;
  LblBtnApplyCode.TextAlign := TTextAlign.Center;
  BtnApplyCode.AddObject(LblBtnApplyCode);

  LblUnlockHint := TLabel.Create(Self);
  LblUnlockHint.Text := Tr('Upgrade.UnlockHint', '输入授权解锁码，或导入离线许可证文件（.lic）');
  LblUnlockHint.Align := TAlignLayout.Top;
  LblUnlockHint.Height := 30;
  LblUnlockHint.StyledSettings := [];
  LblUnlockHint.Font.Size := 11;
  LblUnlockHint.Margins.Left := 10;
  LayoutUnlock.AddObject(LblUnlockHint);

  BtnImportLicense := TRectangle.Create(Self);
  BtnImportLicense.Width := 280;
  BtnImportLicense.Height := 35;
  BtnImportLicense.Align := TAlignLayout.Top;
  BtnImportLicense.Stroke.Kind := TBrushKind.None;
  BtnImportLicense.XRadius := 5;
  BtnImportLicense.YRadius := 5;
  BtnImportLicense.OnClick := BtnImportLicenseClick;
  LayoutUnlock.AddObject(BtnImportLicense);

  LblBtnImportLicense := TLabel.Create(Self);
  LblBtnImportLicense.Text := Tr('Upgrade.ImportLicense', '导入许可证');
  LblBtnImportLicense.Align := TAlignLayout.Client;
  LblBtnImportLicense.TextAlign := TTextAlign.Center;
  BtnImportLicense.AddObject(LblBtnImportLicense);

  BtnStartTrial := TRectangle.Create(Self);
  BtnStartTrial.Width := 280;
  BtnStartTrial.Height := 35;
  BtnStartTrial.Align := TAlignLayout.Top;
  BtnStartTrial.Stroke.Kind := TBrushKind.None;
  BtnStartTrial.XRadius := 5;
  BtnStartTrial.YRadius := 5;
  BtnStartTrial.OnClick := BtnStartTrialClick;
  LayoutUnlock.AddObject(BtnStartTrial);

  LblBtnStartTrial := TLabel.Create(Self);
  LblBtnStartTrial.Text := Tr('Upgrade.StartTrial', '开始试用');
  LblBtnStartTrial.Align := TAlignLayout.Client;
  LblBtnStartTrial.TextAlign := TTextAlign.Center;
  BtnStartTrial.AddObject(LblBtnStartTrial);
end;

procedure TUpgradeForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.BgMain;
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.Stroke.Color := TAppTheme.Border;

  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblBtnClose.TextSettings.FontColor := TAppTheme.TextPrimary;
  BtnClose.Fill.Color := TAppTheme.BgInput;
  LblCurrentTier.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblTierValue.TextSettings.FontColor := TAppTheme.Primary;
  LblTrialInfo.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblFeaturesTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblProductsTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblLoading.TextSettings.FontColor := TAppTheme.TextSecondary;
  CircleLoading.Fill.Color := TAppTheme.Primary;
  LblPaymentTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  RectQRCode.Fill.Color := TAppTheme.TextOnPrimary;
  RectQRCode.Stroke.Color := TAppTheme.Border;
  LblPaymentHint.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblOrderStatus.TextSettings.FontColor := TAppTheme.Success;
  BtnCancelPayment.Fill.Color := TAppTheme.BgInput;
  LblBtnCancelPayment.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblUnlockTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  BtnApplyCode.Fill.Color := TAppTheme.Primary;
  LblBtnApplyCode.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  LblUnlockHint.TextSettings.FontColor := TAppTheme.TextSecondary;
  BtnImportLicense.Fill.Color := TAppTheme.Primary;
  LblBtnImportLicense.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  BtnStartTrial.Fill.Color := TAppTheme.BgInput;
  BtnStartTrial.Stroke.Color := TAppTheme.Border;
  LblBtnStartTrial.TextSettings.FontColor := TAppTheme.TextPrimary;
end;

procedure TUpgradeForm.LoadCurrentStatus;
var
  Unlock: TDeepSyncUnlock;
  TrialDays: Integer;
begin
  Unlock := DeepSyncUnlock;
  LblTierValue.Text := Unlock.GetStatusText;
  LblTrialInfo.Text := '';

  if Unlock.IsOfflineTrialActive then
  begin
    TrialDays := Unlock.TrialDaysRemaining;
    LblTrialInfo.Text := Format(Tr('Upgrade.TrialDays', '试用剩余 %d 天'), [TrialDays]);
  end
  else if not Unlock.AirGappedMode and Unlock.Licensing.IsTrialActive then
  begin
    TrialDays := Unlock.Licensing.GetTrialDaysRemaining;
    if TrialDays > 0 then
      LblTrialInfo.Text := Format(Tr('Upgrade.TrialDays', '试用剩余 %d 天'), [TrialDays])
    else
      LblTrialInfo.Text := Tr('Upgrade.TrialExpired', '试用已过期');
  end
  else if not Unlock.IsFullyUnlocked then
    LblTrialInfo.Text := Tr('Upgrade.FreeUser', '当前为免费版');

  LoadFeatures;
  ApplyOfflineControls;
end;

procedure TUpgradeForm.LoadFeatures;
const
  FeatureKeys: array[TDeepSyncFeature] of string = (
    'Upgrade.FeatureS3Sync', 'Upgrade.FeatureAirGapped',
    'Upgrade.FeatureConfigTransfer', 'Upgrade.FeatureServiceInstall',
    'Upgrade.FeatureAuditExport', 'Upgrade.FeaturePrivateRelay',
    'Upgrade.FeatureUnlimitedSync');
  // 动态键不能走静态正则审计，必须在调用点给出中文兜底，杜绝裸键外泄。
  FeatureDefaults: array[TDeepSyncFeature] of string = (
    'S3 云同步', '纯离线内网模式',
    '配置导入导出', '后台服务安装',
    '审计记录导出', '私有中继转发',
    '不限设备数量');
var
  Feature: TDeepSyncFeature;
  FeatureLabel: TLabel;
  Enabled: Boolean;
begin
  while ScrollFeatures.Content.ChildrenCount > 0 do
    ScrollFeatures.Content.Children[0].Free;

  for Feature := Low(TDeepSyncFeature) to High(TDeepSyncFeature) do
  begin
    Enabled := DeepSyncUnlock.HasFeature(Feature);
    FeatureLabel := TLabel.Create(Self);
    FeatureLabel.Align := TAlignLayout.Top;
    FeatureLabel.Height := 20;
    FeatureLabel.StyledSettings := [];
    FeatureLabel.Font.Size := 11;
    FeatureLabel.Margins.Left := 10;
    if Enabled then
    begin
      FeatureLabel.Text := '[x] ' + Tr(FeatureKeys[Feature], FeatureDefaults[Feature]);
      FeatureLabel.TextSettings.FontColor := TAppTheme.Success;
    end
    else
    begin
      FeatureLabel.Text := '[ ] ' + Tr(FeatureKeys[Feature], FeatureDefaults[Feature]);
      FeatureLabel.TextSettings.FontColor := TAppTheme.TextMuted;
    end;
    ScrollFeatures.AddObject(FeatureLabel);
  end;
end;

procedure TUpgradeForm.ApplyOfflineControls;
var
  Unlock: TDeepSyncUnlock;
begin
  Unlock := DeepSyncUnlock;
  if Unlock.AirGappedMode then
  begin
    LblUnlockTitle.Text := Tr('Upgrade.OfflineLicense', '离线许可证');
    LblUnlockHint.Text := Tr('Upgrade.OfflineLicenseHint', '无网络时请导入离线许可证文件');
    HidePayment;
  end
  else
  begin
    LblUnlockTitle.Text := Tr('Upgrade.UnlockCode', '解锁码');
    LblUnlockHint.Text := Tr('Upgrade.UnlockHint', '输入授权解锁码，或导入离线许可证文件（.lic）');
  end;
  EditUnlockCode.Visible := not Unlock.AirGappedMode;
  BtnApplyCode.Visible := not Unlock.AirGappedMode;
  BtnStartTrial.Visible := not Unlock.IsOfflineLicenseActive;
end;

procedure TUpgradeForm.LoadProducts;
var
  LLifetime: IAsyncLifetime;
begin
  LblProductsTitle.Text := Tr('Upgrade.Products', '选择套餐');
  if DeepSyncUnlock.AirGappedMode then
  begin
    SetLength(FProducts, 2);
    FProducts[0].ProductId := 'offline-pro';
    FProducts[0].Name := Tr('Upgrade.ProductPro', '专业版');
    FProducts[0].Description := Tr('Upgrade.ProductProDescription', '适用于个人高阶需求');
    FProducts[0].Currency := 'CNY';
    FProducts[1].ProductId := 'offline-enterprise';
    FProducts[1].Name := Tr('Upgrade.ProductEnterprise', '企业版');
    FProducts[1].Description := Tr('Upgrade.ProductEnterpriseDescription', '适用于团队与多设备场景');
    FProducts[1].Currency := 'CNY';
    LayoutLoading.Visible := False;
    ScrollProducts.Visible := True;
    DisplayProducts;
    Exit;
  end;

  SetLength(FProducts, 0);
  LblLoading.Text := Tr('Upgrade.Loading', '加载中...');
  LayoutLoading.Visible := True;
  ScrollProducts.Visible := False;
  LLifetime := FLifetime;

  TTask.Run(
    procedure
    var
      I: Integer;
      ProductsJSON: string;
      Arr: TJSONArray;
      Products: TArray<TCommerceProductData>;
    begin
      try
        ProductsJSON := DeepSyncUnlock.Licensing.ListProducts;
        Arr := TJSONObject.ParseJSONValue(ProductsJSON) as TJSONArray;
        if Assigned(Arr) then
        try
          SetLength(Products, Arr.Count);
          for I := 0 to Arr.Count - 1 do
          begin
            Products[I].ProductId := Arr.Items[I].GetValue<string>('product_id', '');
            Products[I].Name := Arr.Items[I].GetValue<string>('name', '');
            Products[I].Description := Arr.Items[I].GetValue<string>('description', '');
            Products[I].AmountMinor := Arr.Items[I].GetValue<Int64>('amount_minor', 0);
            Products[I].Currency := Arr.Items[I].GetValue<string>('currency', 'CNY');
          end;
        finally
          Arr.Free;
        end;
      except
        Products := nil;
      end;

      TAsyncLifetime.Queue(LLifetime,
        procedure(AOwner: TObject)
        begin
          if DeepSyncUnlock.AirGappedMode then
          begin
            TUpgradeForm(AOwner).LoadProducts;
            Exit;
          end;
          TUpgradeForm(AOwner).FProducts := Products;
          TUpgradeForm(AOwner).DisplayProducts;
          TUpgradeForm(AOwner).LayoutLoading.Visible := False;
          TUpgradeForm(AOwner).ScrollProducts.Visible := True;
          if Length(Products) = 0 then
            TUpgradeForm(AOwner).LblProductsTitle.Text := Tr('Upgrade.ProductsUnavailable', '套餐暂时不可用，请稍后重试');
        end);
    end);
end;

procedure TUpgradeForm.DisplayProducts;
var
  I: Integer;
  ProductLayout: TLayout;
  BtnBuy: TRectangle;
  LblName, LblDesc, LblPrice: TLabel;
  ProductIndex: Integer;
begin
  while ScrollProducts.Content.ChildrenCount > 0 do
    ScrollProducts.Content.Children[0].Free;

  for I := 0 to Length(FProducts) - 1 do
  begin
    ProductLayout := TLayout.Create(Self);
    ProductLayout.Height := 65;
    ProductLayout.Align := TAlignLayout.Top;
    ScrollProducts.AddObject(ProductLayout);

    LblName := TLabel.Create(Self);
    LblName.Text := FProducts[I].Name;
    LblName.Align := TAlignLayout.Top;
    LblName.Height := 20;
    LblName.StyledSettings := [];
    LblName.Font.Size := 13;
    LblName.Font.Style := [TFontStyle.fsBold];
    LblName.TextSettings.FontColor := TAppTheme.TextPrimary;
    LblName.Margins.Left := 10;
    ProductLayout.AddObject(LblName);

    LblDesc := TLabel.Create(Self);
    LblDesc.Text := FProducts[I].Description;
    LblDesc.Align := TAlignLayout.Top;
    LblDesc.Height := 18;
    LblDesc.StyledSettings := [];
    LblDesc.Font.Size := 11;
    LblDesc.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblDesc.Margins.Left := 10;
    LblDesc.Margins.Right := 110;
    ProductLayout.AddObject(LblDesc);

    ProductIndex := I;
    BtnBuy := TRectangle.Create(Self);
    BtnBuy.Width := 100;
    BtnBuy.Height := 30;
    BtnBuy.Align := TAlignLayout.Right;
    BtnBuy.Fill.Color := TAppTheme.Primary;
    BtnBuy.Stroke.Kind := TBrushKind.None;
    BtnBuy.XRadius := 5;
    BtnBuy.YRadius := 5;
    BtnBuy.Tag := ProductIndex;
    BtnBuy.OnClick := HandleBuyButtonClick;
    ProductLayout.AddObject(BtnBuy);

    LblPrice := TLabel.Create(Self);
    if DeepSyncUnlock.AirGappedMode then
      LblPrice.Text := Tr('Upgrade.ImportLicenseShort', '导入许可证')
    else
      LblPrice.Text := Format('%.2f %s',
        [FProducts[I].AmountMinor / 100, FProducts[I].Currency]);
    LblPrice.Align := TAlignLayout.Client;
    LblPrice.TextAlign := TTextAlign.Center;
    LblPrice.TextSettings.FontColor := TAppTheme.TextOnPrimary;
    BtnBuy.AddObject(LblPrice);
  end;
end;

procedure TUpgradeForm.StartPurchase(const AProduct: TCommerceProductData);
const
  PURCHASE_TIMEOUT_MS = 300000;
var
  Gate: IAsyncInFlight;
  Lifetime: IAsyncLifetime;
  ProductId: string;
begin
  if DeepSyncUnlock.AirGappedMode then
  begin
    ImportOfflineLicense;
    Exit;
  end;

  if Assigned(FPurchaseGate) then
    FPurchaseGate.Finish;
  Gate := TAsyncInFlight.Create;
  FPurchaseGate := Gate;
  Lifetime := FLifetime;
  ProductId := AProduct.ProductId;

  LayoutPayment.Visible := True;
  LblOrderStatus.Text := Tr('Upgrade.CreatingOrder', '创建订单中...');
  LblOrderStatus.TextSettings.FontColor := TAppTheme.TextSecondary;

  TTask.Run(
    procedure
    var
      Unlock: TDeepSyncUnlock;
      Deadline: UInt64;
      QR: string;
      Started, Confirmed, TimedOut: Boolean;
      ErrorText: string;
    begin
      if not Gate.Active then
        Exit;
      Unlock := DeepSyncUnlock;
      try
        Started := Unlock.Licensing.StartPurchase(ProductId, QR);
        if not Started then
          ErrorText := Tr('Upgrade.CreateOrderFailed', '创建订单失败');
      except
        on E: Exception do
        begin
          Started := False;
          ErrorText := Tr('Upgrade.Error', '错误：') + E.Message;
        end;
      end;

      if not Gate.Active then
        Exit;
      TAsyncLifetime.Queue(Lifetime,
        procedure(AOwner: TObject)
        begin
          TUpgradeForm(AOwner).PurchaseStarted(Gate, Started, QR, ErrorText);
        end);
      if not Started or not Gate.Active then
        Exit;

      Deadline := TThread.GetTickCount64 + PURCHASE_TIMEOUT_MS;
      TimedOut := False;
      Confirmed := False;
      while Gate.Active do
      begin
        try
          Confirmed := Unlock.Licensing.ConfirmPurchase(1);
        except
          on E: Exception do
          begin
            Confirmed := False;
            ErrorText := Tr('Upgrade.Error', '错误：') + E.Message;
          end;
        end;
        if Confirmed then
          Break;
        if TThread.GetTickCount64 >= Deadline then
        begin
          TimedOut := True;
          Break;
        end;
      end;
      if not Gate.Active then
        Exit;

      TAsyncLifetime.Queue(Lifetime,
        procedure(AOwner: TObject)
        begin
          TUpgradeForm(AOwner).PurchaseFinished(Gate, Confirmed, TimedOut,
            ErrorText);
        end);
    end);
end;

procedure TUpgradeForm.PurchaseStarted(const AGate: IAsyncInFlight;
  AStarted: Boolean; const AQRData, AError: string);
begin
  if not AGate.Active then
    Exit;
  if not AStarted then
  begin
    LblOrderStatus.Text := AError;
    LblOrderStatus.TextSettings.FontColor := TAppTheme.Error;
    AGate.Finish;
    Exit;
  end;
  DisplayPaymentQR(AQRData);
  LblOrderStatus.Text := Tr('Upgrade.WaitingPayment', '等待支付...');
  LblOrderStatus.TextSettings.FontColor := TAppTheme.Success;
end;

procedure TUpgradeForm.PurchaseFinished(const AGate: IAsyncInFlight;
  ASuccess: Boolean; ATimedOut: Boolean; const AError: string);
begin
  if not AGate.Active then
    Exit;
  if ASuccess then
  begin
    HidePayment;
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.PurchaseSuccess', '购买成功'));
    LoadCurrentStatus;
    Exit;
  end;
  if ATimedOut then
  begin
    LblOrderStatus.Text := Tr('Upgrade.PaymentTimeout', '支付超时，请重新发起');
    LblOrderStatus.TextSettings.FontColor := TAppTheme.Warning;
  end
  else
  begin
    LblOrderStatus.Text := AError;
    LblOrderStatus.TextSettings.FontColor := TAppTheme.Error;
  end;
  AGate.Finish;
end;

procedure TUpgradeForm.DisplayPaymentQR(const AQRData: string);
var
  QRBitmap: TBitmap;
  Rendered: Boolean;
begin
  // 生成失败必须把上一张二维码从界面上清掉：残留图样会让用户扫到过期订单。
  Rendered := False;
  try
    if FQRCodeGenerator.Generate(AQRData) then
    begin
      QRBitmap := FQRCodeGenerator.ToBitmap(8, 4);
      try
        if Assigned(QRBitmap) and (QRBitmap.Width > 0) then
        begin
          ImgQRCode.Bitmap.Assign(QRBitmap);
          Rendered := True;
        end;
      finally
        QRBitmap.Free;
      end;
    end;
  except
    Rendered := False;
  end;
  if Rendered then
    Exit;
  ClearQRImage;
  LblOrderStatus.Text := Tr('Upgrade.QRUnavailable', '二维码生成失败，请稍后重试或改用解锁码');
  LblOrderStatus.TextSettings.FontColor := TAppTheme.Warning;
end;

procedure TUpgradeForm.ClearQRImage;
var
  EmptyBitmap: TBitmap;
begin
  EmptyBitmap := TBitmap.Create(1, 1);
  try
    ImgQRCode.Bitmap.Assign(EmptyBitmap);
  finally
    EmptyBitmap.Free;
  end;
end;

procedure TUpgradeForm.HidePayment;
begin
  LayoutPayment.Visible := False;
  ClearQRImage;
  LblOrderStatus.Text := '';
  if Assigned(FPurchaseGate) then
    FPurchaseGate.Finish;
end;

procedure TUpgradeForm.BtnCancelPaymentClick(Sender: TObject);
begin
  HidePayment;
end;

procedure TUpgradeForm.BtnApplyCodeClick(Sender: TObject);
begin
  ApplyUnlockCodeInternal;
end;

procedure TUpgradeForm.BtnImportLicenseClick(Sender: TObject);
begin
  ImportOfflineLicense;
end;

procedure TUpgradeForm.BtnStartTrialClick(Sender: TObject);
begin
  StartOfflineTrial;
end;

procedure TUpgradeForm.ImportOfflineLicense;
var
  Dialog: TOpenDialog;
  ErrorMsg: string;
  Success: Boolean;
begin
  Dialog := TOpenDialog.Create(Self);
  try
    Dialog.Title := Tr('Upgrade.SelectLicense', '选择许可证文件');
    Dialog.Filter := Tr('Upgrade.LicenseFileFilter', '许可证文件 (*.lic)|*.lic|所有文件 (*.*)|*.*');
    if not Dialog.Execute then
      Exit;
    Success := DeepSyncUnlock.ImportOfflineLicenseFile(Dialog.FileName, ErrorMsg);
  finally
    Dialog.Free;
  end;

  if Success then
  begin
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.ImportLicenseSuccess', '许可证导入成功'));
    ApplyOfflineNetworkPolicy;
    LoadCurrentStatus;
    LoadProducts;
  end
  else
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'),
      Tr('Upgrade.ImportLicenseFailed', '许可证导入失败：') + ErrorMsg);
end;

procedure TUpgradeForm.StartOfflineTrial;
var
  ErrorMsg: string;
begin
  if DeepSyncUnlock.StartOfflineTrial(ErrorMsg) then
  begin
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.StartTrialSuccess', '试用已开始'));
    ApplyOfflineNetworkPolicy;
    LoadCurrentStatus;
    LoadProducts;
  end
  else
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'),
      Tr('Upgrade.StartTrialFailed', '试用开启失败：') + ErrorMsg);
end;

procedure TUpgradeForm.ApplyOfflineNetworkPolicy;
var
  Supervisor: TOmniAgentSupervisor;
begin
  Supervisor := TOmniAgentSupervisor.Create;
  try
    if not Supervisor.TryApplyNetworkPolicy then
      THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'),
        Format(Tr('Upgrade.NetworkApplyFailedFmt', '网络申请失败：%s'), [Supervisor.LastError]));
  finally
    Supervisor.Free;
  end;
end;

procedure TUpgradeForm.ApplyUnlockCodeInternal;
var
  Code: string;
  ErrorMsg: string;
  Success: Boolean;
begin
  Code := Trim(EditUnlockCode.Text);
  if Code.IsEmpty then
  begin
    THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.CodeEmpty', '请输入解锁码'));
    Exit;
  end;

  BtnApplyCode.Enabled := False;
  try
    Success := DeepSyncUnlock.ApplyUnlockCode(Code, ErrorMsg);

    if Success then
    begin
      THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.UnlockSuccess', '解锁成功！'));
      EditUnlockCode.Text := '';
      LoadCurrentStatus;
    end
    else
    begin
      THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'),
        Tr('Upgrade.UnlockFailed', '解锁失败：') + ErrorMsg);
    end;
  finally
    BtnApplyCode.Enabled := True;
  end;
end;

procedure TUpgradeForm.BtnCloseClick(Sender: TObject);
begin
  Close;
end;

end.
