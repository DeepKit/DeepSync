unit uUpgradeForm;

{ ============================================================================
  DeepSync 升级/付费界面 - 简化版
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.JSON, System.Threading,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.Effects,
  FMX.Memo, FMX.ScrollBox, FMX.ListBox, FMX.Platform,
  uAppTheme, uDeepSyncUnlock, uQRCode, DeepBase.i18n, DeepBase.Licensing,
  DeepBase.Commerce.Types, DeepBase.FMX.HB.Dialogs;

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

    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure BtnApplyCodeClick(Sender: TObject);
    procedure BtnCancelPaymentClick(Sender: TObject);
    procedure HandleBuyButtonClick(Sender: TObject);
  private
    FIsDestroying: Boolean;
    FProducts: TArray<TCommerceProductData>;
    FCurrentProduct: TCommerceProductData;
    FPaymentCancelled: Boolean;
    FQRCodeGenerator: TQRCodeGenerator;

    procedure BuildUI;
    procedure ApplyTheme;
    procedure LoadCurrentStatus;
    procedure LoadProducts;
    procedure DisplayProducts;
    procedure DisplayPaymentQR(const AQRData: string);
    procedure HidePayment;
    procedure StartPurchase(const AProduct: TCommerceProductData);
    procedure ApplyUnlockCodeInternal;
  public
    class procedure ShowUpgradeDialog;
  end;

implementation

{$R *.fmx}

uses
  System.Math;

function Tr(const Key, Fallback: string): string;
begin
  Result := T(Key);
  if Result = '' then
    Result := Fallback;
end;

{ TUpgradeForm }

procedure TUpgradeForm.HandleBuyButtonClick(Sender: TObject);
var
  Idx: Integer;
begin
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
  FIsDestroying := False;
  FPaymentCancelled := False;
  FQRCodeGenerator := TQRCodeGenerator.Create;

  BuildUI;
  ApplyTheme;
  LoadCurrentStatus;
  LoadProducts;
end;

procedure TUpgradeForm.FormDestroy(Sender: TObject);
begin
  FIsDestroying := True;
  FPaymentCancelled := True;
  FQRCodeGenerator.Free;
  inherited;
end;

procedure TUpgradeForm.BuildUI;
var
  MainLayout: TLayout;
  LayoutHeader: TLayout;
begin
  MainLayout := TLayout.Create(Self);
  MainLayout.Align := TAlignLayout.Client;
  AddObject(MainLayout);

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
  BtnClose.Fill.Color := TAlphaColors.LightGray;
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
  LblBtnClose.TextSettings.FontColor := TAlphaColors.Black;
  BtnClose.AddObject(LblBtnClose);

  ScrollContent := TVertScrollBox.Create(Self);
  ScrollContent.Align := TAlignLayout.Client;
  MainLayout.AddObject(ScrollContent);

  LayoutStatus := TLayout.Create(Self);
  LayoutStatus.Height := 80;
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
  LblTierValue.TextSettings.FontColor := TAlphaColors.DodgerBlue;
  LblTierValue.Margins.Left := 10;
  LayoutStatus.AddObject(LblTierValue);

  LblTrialInfo := TLabel.Create(Self);
  LblTrialInfo.Text := '';
  LblTrialInfo.Align := TAlignLayout.Top;
  LblTrialInfo.Height := 25;
  LblTrialInfo.StyledSettings := [];
  LblTrialInfo.Font.Size := 12;
  LblTrialInfo.TextSettings.FontColor := TAlphaColors.Gray;
  LblTrialInfo.Margins.Left := 10;
  LayoutStatus.AddObject(LblTrialInfo);

  LayoutFeatures := TLayout.Create(Self);
  LayoutFeatures.Height := 200;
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
  CircleLoading.Fill.Color := TAlphaColors.DodgerBlue;
  CircleLoading.Stroke.Kind := TBrushKind.None;
  CircleLoading.Margins.Left := 10;
  LayoutLoading.AddObject(CircleLoading);

  LblLoading := TLabel.Create(Self);
  LblLoading.Text := Tr('Upgrade.Loading', '加载中...');
  LblLoading.Align := TAlignLayout.Left;
  LblLoading.Width := 200;
  LblLoading.Height := 30;
  LblLoading.StyledSettings := [];
  LblLoading.Font.Size := 12;
  LblLoading.TextSettings.FontColor := TAlphaColors.Gray;
  LblLoading.Margins.Left := 10;
  LayoutLoading.AddObject(LblLoading);

  LayoutPayment := TLayout.Create(Self);
  LayoutPayment.Height := 280;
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
  RectQRCode.Fill.Color := TAlphaColors.White;
  RectQRCode.Stroke.Color := TAlphaColors.LightGray;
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
  LblPaymentHint.TextSettings.FontColor := TAlphaColors.Gray;
  LblPaymentHint.TextAlign := TTextAlign.Center;
  LayoutPayment.AddObject(LblPaymentHint);

  LblOrderStatus := TLabel.Create(Self);
  LblOrderStatus.Text := '';
  LblOrderStatus.Align := TAlignLayout.Top;
  LblOrderStatus.Height := 25;
  LblOrderStatus.StyledSettings := [];
  LblOrderStatus.Font.Size := 12;
  LblOrderStatus.TextSettings.FontColor := TAlphaColors.Green;
  LblOrderStatus.TextAlign := TTextAlign.Center;
  LayoutPayment.AddObject(LblOrderStatus);

  BtnCancelPayment := TRectangle.Create(Self);
  BtnCancelPayment.Width := 100;
  BtnCancelPayment.Height := 35;
  BtnCancelPayment.Align := TAlignLayout.Top;
  BtnCancelPayment.Fill.Color := TAlphaColors.LightGray;
  BtnCancelPayment.Stroke.Kind := TBrushKind.None;
  BtnCancelPayment.XRadius := 5;
  BtnCancelPayment.YRadius := 5;
  BtnCancelPayment.OnClick := BtnCancelPaymentClick;
  LayoutPayment.AddObject(BtnCancelPayment);

  LblBtnCancelPayment := TLabel.Create(Self);
  LblBtnCancelPayment.Text := Tr('Upgrade.CancelPayment', '取消支付');
  LblBtnCancelPayment.Align := TAlignLayout.Client;
  LblBtnCancelPayment.TextAlign := TTextAlign.Center;
  LblBtnCancelPayment.TextSettings.FontColor := TAlphaColors.Black;
  BtnCancelPayment.AddObject(LblBtnCancelPayment);

  LayoutUnlock := TLayout.Create(Self);
  LayoutUnlock.Height := 120;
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
  BtnApplyCode.Fill.Color := TAlphaColors.DodgerBlue;
  BtnApplyCode.Stroke.Kind := TBrushKind.None;
  BtnApplyCode.XRadius := 5;
  BtnApplyCode.YRadius := 5;
  BtnApplyCode.OnClick := BtnApplyCodeClick;
  LayoutUnlock.AddObject(BtnApplyCode);

  LblBtnApplyCode := TLabel.Create(Self);
  LblBtnApplyCode.Text := Tr('Upgrade.ApplyCode', '激活');
  LblBtnApplyCode.Align := TAlignLayout.Client;
  LblBtnApplyCode.TextAlign := TTextAlign.Center;
  LblBtnApplyCode.TextSettings.FontColor := TAlphaColors.White;
  BtnApplyCode.AddObject(LblBtnApplyCode);

  LblUnlockHint := TLabel.Create(Self);
  LblUnlockHint.Text := Tr('Upgrade.UnlockHint', '关注微信公众号获取解锁码');
  LblUnlockHint.Align := TAlignLayout.Top;
  LblUnlockHint.Height := 25;
  LblUnlockHint.StyledSettings := [];
  LblUnlockHint.Font.Size := 11;
  LblUnlockHint.TextSettings.FontColor := TAlphaColors.Gray;
  LblUnlockHint.Margins.Left := 10;
  LayoutUnlock.AddObject(LblUnlockHint);
end;

procedure TUpgradeForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAlphaColors.White;
  RectPanel.Fill.Color := TAlphaColors.White;
  RectPanel.Stroke.Color := TAlphaColors.LightGray;
end;

procedure TUpgradeForm.LoadCurrentStatus;
var
  Unlock: TDeepSyncUnlock;
  TierName: string;
  TrialDays: Integer;
begin
  Unlock := DeepSyncUnlock;

  if Unlock.IsFullyUnlocked then
    TierName := Tr('Upgrade.TierPro', 'PRO')
  else
    TierName := Tr('Upgrade.TierFree', '免费版');

  LblTierValue.Text := TierName;

  if Unlock.Licensing.IsTrialActive then
  begin
    TrialDays := Unlock.Licensing.GetTrialDaysRemaining;
    if TrialDays > 0 then
      LblTrialInfo.Text := Format(Tr('Upgrade.TrialDays', '试用剩余 %d 天'), [TrialDays])
    else
      LblTrialInfo.Text := Tr('Upgrade.TrialExpired', '试用已过期');
  end
  else if not Unlock.IsFullyUnlocked then
    LblTrialInfo.Text := Tr('Upgrade.FreeUser', '当前为免费版');
end;

procedure TUpgradeForm.LoadProducts;
var
  I: Integer;
  ProductsJSON: string;
  Arr: TJSONArray;
begin
  LayoutLoading.Visible := True;
  ScrollProducts.Visible := False;

  try
    ProductsJSON := DeepSyncUnlock.Licensing.ListProducts;

    Arr := TJSONObject.ParseJSONValue(ProductsJSON) as TJSONArray;
    if Assigned(Arr) then
    try
      SetLength(FProducts, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        FProducts[I].ProductId := Arr.Items[I].GetValue<string>('product_id', '');
        FProducts[I].Name := Arr.Items[I].GetValue<string>('name', '');
        FProducts[I].Description := Arr.Items[I].GetValue<string>('description', '');
        FProducts[I].AmountMinor := Arr.Items[I].GetValue<Int64>('amount_minor', 0);
        FProducts[I].Currency := Arr.Items[I].GetValue<string>('currency', 'CNY');
      end;

      DisplayProducts;
    finally
      Arr.Free;
    end;
  except
    on E: Exception do
      ; // Ignore errors silently
  end;

  LayoutLoading.Visible := False;
  ScrollProducts.Visible := True;
end;

procedure TUpgradeForm.DisplayProducts;
var
  I: Integer;
  ProductLayout: TLayout;
  ProductPrice: string;
  BtnBuy: TRectangle;
  LblName, LblDesc, LblPrice: TLabel;
  ProductIndex: Integer;
begin
  // Clear existing products
  while ScrollProducts.Content.ChildrenCount > 0 do
    ScrollProducts.Content.Children[0].Free;

  for I := 0 to Length(FProducts) - 1 do
  begin
    ProductLayout := TLayout.Create(Self);
    ProductLayout.Height := 60;
    ProductLayout.Align := TAlignLayout.Top;
    ScrollProducts.AddObject(ProductLayout);

    LblName := TLabel.Create(Self);
    LblName.Text := FProducts[I].Name;
    LblName.Align := TAlignLayout.Top;
    LblName.Height := 20;
    LblName.StyledSettings := [];
    LblName.Font.Size := 13;
    LblName.Font.Style := [TFontStyle.fsBold];
    LblName.Margins.Left := 10;
    ProductLayout.AddObject(LblName);

    LblDesc := TLabel.Create(Self);
    LblDesc.Text := FProducts[I].Description;
    LblDesc.Align := TAlignLayout.Top;
    LblDesc.Height := 18;
    LblDesc.StyledSettings := [];
    LblDesc.Font.Size := 11;
    LblDesc.TextSettings.FontColor := TAlphaColors.Gray;
    LblDesc.Margins.Left := 10;
    ProductLayout.AddObject(LblDesc);

    ProductPrice := Format('%.2f %s', [FProducts[I].AmountMinor / 100, FProducts[I].Currency]);

    ProductIndex := I;
    BtnBuy := TRectangle.Create(Self);
    BtnBuy.Width := 80;
    BtnBuy.Height := 30;
    BtnBuy.Align := TAlignLayout.Right;
    BtnBuy.Fill.Color := TAlphaColors.DodgerBlue;
    BtnBuy.Stroke.Kind := TBrushKind.None;
    BtnBuy.XRadius := 5;
    BtnBuy.YRadius := 5;
    BtnBuy.Tag := ProductIndex;
    BtnBuy.OnClick := HandleBuyButtonClick;
    ProductLayout.AddObject(BtnBuy);

    LblPrice := TLabel.Create(Self);
    LblPrice.Text := ProductPrice;
    LblPrice.Align := TAlignLayout.Client;
    LblPrice.TextAlign := TTextAlign.Center;
    LblPrice.TextSettings.FontColor := TAlphaColors.White;
    BtnBuy.AddObject(LblPrice);
  end;
end;

procedure TUpgradeForm.StartPurchase(const AProduct: TCommerceProductData);
var
  QR: string;
  OK: Boolean;
begin
  FCurrentProduct := AProduct;
  FPaymentCancelled := False;

  LayoutPayment.Visible := True;
  LblOrderStatus.Text := Tr('Upgrade.CreatingOrder', '创建订单中...');

  try
    OK := DeepSyncUnlock.Licensing.StartPurchase(AProduct.ProductId, QR);

    if OK and not FPaymentCancelled then
    begin
      DisplayPaymentQR(QR);
      LblOrderStatus.Text := Tr('Upgrade.WaitingPayment', '等待支付...');
      // Note: In a real implementation, you'd poll for payment status here
      // For now, we just show the QR code
    end
    else if not FPaymentCancelled then
    begin
      LblOrderStatus.Text := Tr('Upgrade.CreateOrderFailed', '创建订单失败');
      LblOrderStatus.TextSettings.FontColor := TAlphaColors.Red;
    end;
  except
    on E: Exception do
    begin
      if not FPaymentCancelled then
      begin
        LblOrderStatus.Text := Tr('Upgrade.Error', '错误：') + E.Message;
        LblOrderStatus.TextSettings.FontColor := TAlphaColors.Red;
      end;
    end;
  end;
end;

procedure TUpgradeForm.DisplayPaymentQR(const AQRData: string);
var
  QRBitmap: TBitmap;
begin
  try
    if FQRCodeGenerator.Generate(AQRData) then
    begin
      QRBitmap := FQRCodeGenerator.ToBitmap(8, 4);
      if Assigned(QRBitmap) then
      try
        ImgQRCode.Bitmap.Assign(QRBitmap);
      finally
        QRBitmap.Free;
      end;
    end;
  except
    on E: Exception do
      ; // Ignore QR errors
  end;
end;

procedure TUpgradeForm.HidePayment;
var
  EmptyBitmap: TBitmap;
begin
  LayoutPayment.Visible := False;
  EmptyBitmap := TBitmap.Create(1, 1);
  try
    ImgQRCode.Bitmap.Assign(EmptyBitmap);
  finally
    EmptyBitmap.Free;
  end;
  LblOrderStatus.Text := '';
  FPaymentCancelled := True;
end;

procedure TUpgradeForm.BtnCancelPaymentClick(Sender: TObject);
begin
  FPaymentCancelled := True;
  HidePayment;
end;

procedure TUpgradeForm.BtnApplyCodeClick(Sender: TObject);
begin
  ApplyUnlockCodeInternal;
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
      THbDialog.ShowInfo(Tr('Upgrade.Title', '升级到 PRO'), Tr('Upgrade.UnlockFailed', '解锁失败：') + ErrorMsg);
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
