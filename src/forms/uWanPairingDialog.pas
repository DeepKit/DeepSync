unit uWanPairingDialog;

{*******************************************************************************
  uWanPairingDialog - Pure-FMX WAN v3.1 Pairing, Bilateral SAS & Relay Dialog
  Programmatic layout matching uDeepKitPaletteTokens (zero dangling .fmx events).

  Gate 0:
  1. 复用检查：现有最近邻是 src/forms/uPairingWizardHelper.pas（796 行，近 800 行红线）。
  2. 不复用理由：uPairingWizardHelper 已逼近 Shell 800 行上限，故将远程配对钥匙、双屏 6 位
     SAS 确认、时钟偏差提示、便携备份与中转隐私告知独立为新窗体单元。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/forms/uWanPairingDialog.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  FMX.Types,
  FMX.Controls,
  FMX.Forms,
  FMX.Graphics,
  FMX.StdCtrls,
  FMX.Objects,
  FMX.Edit,
  FMX.Dialogs,
  uDeepKitPaletteTokens,
  uWanSyncCoordinator,
  uNativeTrackScheduler;

type
  TWanPairingDialog = class(TForm)
  private
    FCoordinator: TDsWanCoordinator;
    FScheduler: TDsNativeTrackScheduler;
    FLastPairedPeerIdHex: string;
    FToken: TDeepKitThemeToken;
    FOnConfirmSas: TFunc<string, Boolean>;
    FRootBg: TRectangle;
    FEdtFolder: TEdit;
    FEdtSignalUrl: TEdit;
    FEdtToken: TEdit;
    FEdtRelayHost: TEdit;
    FEdtBackupPwd: TEdit;
    FChkPad4K: TCheckBox;
    FLblSkewWarn: TLabel;
    FLblSas: TLabel;
    FLblStatus: TLabel;
    procedure BuildUi;
    function AddLabel(AParent: TFmxObject; const AText: string;
      AX, AY, AW, AH, ASize: Single; AColor: TAlphaColor; ABold: Boolean = False): TLabel;
    function AddBtn(AParent: TFmxObject; const AText: string;
      AX, AY, AW, AH: Single; AFill, ATextColor: TAlphaColor;
      AOnClick: TNotifyEvent): TRectangle;
    function EvaluateSasConfirmation(const ASas: string): Boolean;
    function PromptConfirmSasModal(const ASas: string): Boolean;
    procedure DoGenDswan3(Sender: TObject);
    procedure DoGenDsk3(Sender: TObject);
    procedure DoConnectPair(Sender: TObject);
    procedure DoExportVault(Sender: TObject);
    procedure DoAddAutoTask(Sender: TObject);
    procedure DoCloseClick(Sender: TObject);
  public
    constructor CreateDialog(AOwner: TComponent; ACoordinator: TDsWanCoordinator;
      const AThemeId: string = ''; AScheduler: TDsNativeTrackScheduler = nil);
    procedure TriggerGenDswan3;
    procedure TriggerGenDsk3;
    procedure TriggerConnectPair;
    property RootCanvas: TRectangle read FRootBg;
    property EdtFolder: TEdit read FEdtFolder;
    property EdtSignalUrl: TEdit read FEdtSignalUrl;
    property EdtToken: TEdit read FEdtToken;
    property LblSas: TLabel read FLblSas;
    property LblStatus: TLabel read FLblStatus;
    property LblSkewWarn: TLabel read FLblSkewWarn;
    property OnConfirmSas: TFunc<string, Boolean> read FOnConfirmSas write FOnConfirmSas;
  end;

function BuildSasConfirmModalForm(const ASas: string;
  out AConfirmBtn, ACancelBtn: TRectangle): TForm;

implementation

uses
  DeepBase.Sync.WanTypes,
  uNativeSyncTasksDialog;

type
  TSasConfirmModalForm = class(TForm)
  private
    procedure DoConfirmClick(Sender: TObject);
    procedure DoCancelClick(Sender: TObject);
  end;

function ToColor(ARgb: Cardinal): TAlphaColor;
begin
  Result := TAlphaColor($FF000000 or (ARgb and $00FFFFFF));
end;

procedure TSasConfirmModalForm.DoConfirmClick(Sender: TObject);
begin
  ModalResult := mrYes;
end;

procedure TSasConfirmModalForm.DoCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

function BuildSasConfirmModalForm(const ASas: string;
  out AConfirmBtn, ACancelBtn: TRectangle): TForm;
var
  LModal: TSasConfirmModalForm;
  LToken: TDeepKitThemeToken;
  LBg: TRectangle;
  LTitle, LSasLbl, LDesc, LBtnLbl: TLabel;
begin
  LToken := DEEPKIT_THEMES[0];
  LModal := TSasConfirmModalForm.CreateNew(nil);
  LModal.Width := 420;
  LModal.Height := 210;
  LModal.BorderStyle := TFmxFormBorderStyle.Single;
  LModal.Position := TFormPosition.ScreenCenter;
  LModal.Caption := '双屏安全验证码核对';

  LBg := TRectangle.Create(LModal);
  LBg.Parent := LModal;
  LBg.Align := TAlignLayout.Client;
  LBg.Fill.Color := ToColor(LToken.BgRgb);
  LBg.Stroke.Kind := TBrushKind.None;

  LTitle := TLabel.Create(LBg);
  LTitle.Parent := LBg;
  LTitle.StyledSettings := [];
  LTitle.SetBounds(20, 16, 380, 24);
  LTitle.Text := '请核对另一台电脑屏幕上的 6 位数字：';
  LTitle.TextSettings.Font.Size := 13;
  LTitle.TextSettings.FontColor := ToColor(LToken.InkRgb);

  LSasLbl := TLabel.Create(LBg);
  LSasLbl.Parent := LBg;
  LSasLbl.StyledSettings := [];
  LSasLbl.SetBounds(20, 46, 380, 44);
  LSasLbl.Text := ASas;
  LSasLbl.TextSettings.Font.Size := 26;
  LSasLbl.TextSettings.Font.Style := [TFontStyle.fsBold];
  LSasLbl.TextSettings.FontColor := ToColor(LToken.AccentRgb);
  LSasLbl.TextSettings.HorzAlign := TTextAlign.Center;

  LDesc := TLabel.Create(LBg);
  LDesc.Parent := LBg;
  LDesc.StyledSettings := [];
  LDesc.SetBounds(20, 96, 380, 32);
  LDesc.Text := '两边必须同时点击确认一致才会保存配对密钥；取消或不一致不会保存任何记录。';
  LDesc.TextSettings.Font.Size := 11.5;
  LDesc.TextSettings.FontColor := ToColor(LToken.MutedRgb);
  LDesc.WordWrap := True;

  AConfirmBtn := TRectangle.Create(LBg);
  AConfirmBtn.Parent := LBg;
  AConfirmBtn.SetBounds(20, 144, 184, 38);
  AConfirmBtn.XRadius := 8;
  AConfirmBtn.YRadius := 8;
  AConfirmBtn.Fill.Color := ToColor(LToken.AccentRgb);
  AConfirmBtn.Stroke.Kind := TBrushKind.None;
  AConfirmBtn.Cursor := crHandPoint;
  AConfirmBtn.OnClick := LModal.DoConfirmClick;
  LBtnLbl := TLabel.Create(AConfirmBtn);
  LBtnLbl.Parent := AConfirmBtn;
  LBtnLbl.StyledSettings := [];
  LBtnLbl.Align := TAlignLayout.Client;
  LBtnLbl.Text := '确认一致并保存配对';
  LBtnLbl.TextSettings.Font.Size := 12.5;
  LBtnLbl.TextSettings.Font.Style := [TFontStyle.fsBold];
  LBtnLbl.TextSettings.FontColor := TAlphaColors.White;
  LBtnLbl.TextSettings.HorzAlign := TTextAlign.Center;
  LBtnLbl.TextSettings.VertAlign := TTextAlign.Center;
  LBtnLbl.HitTest := False;

  ACancelBtn := TRectangle.Create(LBg);
  ACancelBtn.Parent := LBg;
  ACancelBtn.SetBounds(216, 144, 184, 38);
  ACancelBtn.XRadius := 8;
  ACancelBtn.YRadius := 8;
  ACancelBtn.Fill.Color := ToColor(LToken.SurfaceRgb);
  ACancelBtn.Stroke.Kind := TBrushKind.None;
  ACancelBtn.Cursor := crHandPoint;
  ACancelBtn.OnClick := LModal.DoCancelClick;
  LBtnLbl := TLabel.Create(ACancelBtn);
  LBtnLbl.Parent := ACancelBtn;
  LBtnLbl.StyledSettings := [];
  LBtnLbl.Align := TAlignLayout.Client;
  LBtnLbl.Text := '不一致 / 取消（零落盘）';
  LBtnLbl.TextSettings.Font.Size := 12;
  LBtnLbl.TextSettings.Font.Style := [TFontStyle.fsBold];
  LBtnLbl.TextSettings.FontColor := ToColor(LToken.InkRgb);
  LBtnLbl.TextSettings.HorzAlign := TTextAlign.Center;
  LBtnLbl.TextSettings.VertAlign := TTextAlign.Center;
  LBtnLbl.HitTest := False;

  Result := LModal;
end;

{ TWanPairingDialog }

constructor TWanPairingDialog.CreateDialog(AOwner: TComponent;
  ACoordinator: TDsWanCoordinator; const AThemeId: string;
  AScheduler: TDsNativeTrackScheduler);
begin
  inherited CreateNew(AOwner);
  FCoordinator := ACoordinator;
  FScheduler := AScheduler;
  FLastPairedPeerIdHex := '';
  FToken := DEEPKIT_THEMES[0];
  Width := 620;
  Height := 520;
  BorderStyle := TFmxFormBorderStyle.Single;
  Position := TFormPosition.ScreenCenter;
  Caption := '远程同步配对与安全设置（仅双端同时开机直连）';
  BuildUi;
end;

function TWanPairingDialog.AddLabel(AParent: TFmxObject; const AText: string;
  AX, AY, AW, AH, ASize: Single; AColor: TAlphaColor; ABold: Boolean): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent;
  Result.StyledSettings := [];
  Result.SetBounds(AX, AY, AW, AH);
  Result.Text := AText;
  Result.TextSettings.Font.Size := ASize;
  Result.TextSettings.FontColor := AColor;
  if ABold then Result.TextSettings.Font.Style := [TFontStyle.fsBold];
  Result.WordWrap := True;
end;

function TWanPairingDialog.AddBtn(AParent: TFmxObject; const AText: string;
  AX, AY, AW, AH: Single; AFill, ATextColor: TAlphaColor;
  AOnClick: TNotifyEvent): TRectangle;
var
  LLbl: TLabel;
begin
  Result := TRectangle.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(AX, AY, AW, AH);
  Result.XRadius := 8;
  Result.YRadius := 8;
  Result.Fill.Color := AFill;
  Result.Stroke.Kind := TBrushKind.None;
  Result.Cursor := crHandPoint;
  Result.OnClick := AOnClick;
  LLbl := AddLabel(Result, AText, 0, 0, AW, AH, 12.5, ATextColor, True);
  LLbl.Align := TAlignLayout.Client;
  LLbl.TextSettings.HorzAlign := TTextAlign.Center;
  LLbl.TextSettings.VertAlign := TTextAlign.Center;
  LLbl.HitTest := False;
end;

procedure TWanPairingDialog.BuildUi;
var
  LInk, LMuted, LAccent, LSurface: TAlphaColor;
begin
  LInk := ToColor(FToken.InkRgb);
  LMuted := ToColor(FToken.MutedRgb);
  LAccent := ToColor(FToken.AccentRgb);
  LSurface := ToColor(FToken.SurfaceRgb);

  FRootBg := TRectangle.Create(Self);
  FRootBg.Parent := Self;
  FRootBg.Align := TAlignLayout.Client;
  FRootBg.Fill.Color := ToColor(FToken.BgRgb);
  FRootBg.Stroke.Kind := TBrushKind.None;

  AddLabel(FRootBg, '远程同步安全配对（零官方文件流量）', 24, 18, 560, 26, 17, LInk, True);
  AddLabel(FRootBg, '仅限两台 Windows 电脑同时开机在线直连；官方服务器只转接极小配对信息，不保存任何文件。',
    24, 46, 560, 28, 12, LMuted);

  FLblSkewWarn := AddLabel(FRootBg, '', 24, 74, 560, 20, 11.5, TAlphaColor($FFB45309), True);

  AddLabel(FRootBg, '同步文件夹：', 24, 102, 100, 22, 12, LInk);
  FEdtFolder := TEdit.Create(FRootBg);
  FEdtFolder.Parent := FRootBg;
  FEdtFolder.SetBounds(124, 98, 468, 28);

  AddLabel(FRootBg, '信令地址（可选）：', 24, 140, 110, 22, 12, LInk);
  FEdtSignalUrl := TEdit.Create(FRootBg);
  FEdtSignalUrl.Parent := FRootBg;
  FEdtSignalUrl.SetBounds(134, 136, 458, 28);
  if FCoordinator <> nil then FEdtSignalUrl.Text := FCoordinator.SignalingUrl;

  AddLabel(FRootBg, '配对串 / 钥匙：', 24, 178, 100, 22, 12, LInk);
  FEdtToken := TEdit.Create(FRootBg);
  FEdtToken.Parent := FRootBg;
  FEdtToken.SetBounds(124, 174, 468, 28);

  AddBtn(FRootBg, '生成直连串 (DSWAN3)', 24, 214, 178, 34, LAccent, TAlphaColors.White, DoGenDswan3);
  AddBtn(FRootBg, '生成配对钥匙 (DSK3)', 214, 214, 178, 34, LSurface, LInk, DoGenDsk3);
  AddBtn(FRootBg, '连接并核对 6 位码', 404, 214, 188, 34, LAccent, TAlphaColors.White, DoConnectPair);

  FLblSas := AddLabel(FRootBg, '双屏核对验证码：待连接（两边必须同时确认一致才会保存信任关系）',
    24, 260, 568, 26, 13, LInk, True);

  AddLabel(FRootBg, '自建中转地址（可选）：', 24, 298, 140, 22, 12, LInk);
  FEdtRelayHost := TEdit.Create(FRootBg);
  FEdtRelayHost.Parent := FRootBg;
  FEdtRelayHost.SetBounds(164, 294, 428, 28);
  AddLabel(FRootBg, '隐私说明：中转看不到文件内容和文件名，但能看到连接时间和流量大小；可勾选下面选项补齐控制消息长度。',
    24, 326, 568, 30, 11, LMuted);

  FChkPad4K := TCheckBox.Create(FRootBg);
  FChkPad4K.Parent := FRootBg;
  FChkPad4K.SetBounds(24, 358, 360, 24);
  FChkPad4K.Text := '将控制消息补齐至 4 KB（降低流量特征）';

  AddLabel(FRootBg, '换机备份口令：', 24, 396, 100, 22, 12, LInk);
  FEdtBackupPwd := TEdit.Create(FRootBg);
  FEdtBackupPwd.Parent := FRootBg;
  FEdtBackupPwd.SetBounds(124, 392, 290, 28);
  FEdtBackupPwd.Password := True;
  AddBtn(FRootBg, '导出便携身份备份', 426, 390, 166, 32, LSurface, LInk, DoExportVault);

  FLblStatus := AddLabel(FRootBg, '就绪。本机密钥默认绑定当前 Windows 账户。', 24, 434, 316, 44, 12, LMuted);
  AddBtn(FRootBg, '加入自动同步', 350, 444, 144, 34, LSurface, LInk, DoAddAutoTask);
  AddBtn(FRootBg, '关闭', 504, 444, 88, 34, LSurface, LInk, DoCloseClick);
end;

function TWanPairingDialog.PromptConfirmSasModal(const ASas: string): Boolean;
var
  LForm: TForm;
  LYesBtn, LNoBtn: TRectangle;
begin
  LForm := BuildSasConfirmModalForm(ASas, LYesBtn, LNoBtn);
  try
    Result := LForm.ShowModal = mrYes;
  finally
    LForm.Free;
  end;
end;

function TWanPairingDialog.EvaluateSasConfirmation(const ASas: string): Boolean;
var
  LAnswer: Boolean;
begin
  if Assigned(FOnConfirmSas) then
  begin
    if TThread.Current.ThreadID = MainThreadID then
      FLblSas.Text := '双屏核对验证码：' + ASas;
    Result := FOnConfirmSas(ASas);
    Exit;
  end;
  if TThread.Current.ThreadID = MainThreadID then
  begin
    FLblSas.Text := '双屏核对验证码：' + ASas;
    Result := PromptConfirmSasModal(ASas);
  end
  else
  begin
    LAnswer := False;
    TThread.Synchronize(nil,
      procedure
      begin
        FLblSas.Text := '双屏核对验证码：' + ASas;
        LAnswer := PromptConfirmSasModal(ASas);
      end);
    Result := LAnswer;
  end;
end;

procedure TWanPairingDialog.TriggerGenDswan3;
begin
  DoGenDswan3(Self);
end;

procedure TWanPairingDialog.TriggerGenDsk3;
begin
  DoGenDsk3(Self);
end;

procedure TWanPairingDialog.TriggerConnectPair;
begin
  DoConnectPair(Self);
end;

procedure TWanPairingDialog.DoGenDswan3(Sender: TObject);
var
  LUri, LErr: string;
  LConfirm: TFunc<string, Boolean>;
begin
  if FCoordinator = nil then Exit;
  FCoordinator.PadControl4KiB := FChkPad4K.IsChecked;
  LConfirm := function(ASas: string): Boolean
    begin
      Result := EvaluateSasConfirmation(ASas);
    end;
  if FCoordinator.StartHostedDswan3Offer(nil, LConfirm, LUri, LErr) then
  begin
    FEdtToken.Text := LUri;
    FLblStatus.Text := '已生成 10 分钟有效的直连配对串并开启监听，请复制到另一台电脑。';
  end
  else
    FLblStatus.Text := LErr;
end;

procedure TWanPairingDialog.DoGenDsk3(Sender: TObject);
var
  LKey, LErr: string;
  LConfirm: TFunc<string, Boolean>;
begin
  if FCoordinator = nil then Exit;
  FCoordinator.SignalingUrl := Trim(FEdtSignalUrl.Text);
  FCoordinator.PadControl4KiB := FChkPad4K.IsChecked;
  LConfirm := function(ASas: string): Boolean
    begin
      Result := EvaluateSasConfirmation(ASas);
    end;
  if FCoordinator.StartHostedDsk3ServerOffer(nil, LConfirm, LKey, LErr) then
  begin
    FEdtToken.Text := LKey;
    FLblStatus.Text := '已生成 5 分钟有效的配对钥匙并开启监听，请发送给对方。';
  end
  else
    FLblStatus.Text := LErr;
end;

procedure TWanPairingDialog.DoConnectPair(Sender: TObject);
var
  LTok, LPeerId, LMsg: string;
  LOk: Boolean;
  LAsk: TFunc<string, Boolean>;
begin
  if FCoordinator = nil then Exit;
  FCoordinator.SignalingUrl := Trim(FEdtSignalUrl.Text);
  FCoordinator.RelayHost := Trim(FEdtRelayHost.Text);
  FCoordinator.PadControl4KiB := FChkPad4K.IsChecked;
  LTok := Trim(FEdtToken.Text);
  LAsk := function(ASas: string): Boolean
    begin
      Result := EvaluateSasConfirmation(ASas);
    end;
  if SameText(Copy(LTok, 1, 7), 'DSWAN3:') then
    LOk := FCoordinator.PairWithDswan3Uri(Trim(FEdtFolder.Text), LTok, LAsk, LPeerId, LMsg)
  else
    LOk := FCoordinator.PairWithDsk3Key(Trim(FEdtFolder.Text), LTok, LAsk, LPeerId, LMsg);
  if FCoordinator.LastDiagnostic.ShowClockSkewWarning then
    FLblSkewWarn.Text := Format('检测到系统时间偏差约 %d 秒，已自动切换抗偏移信箱模式。',
      [FCoordinator.LastDiagnostic.ClockSkewSec])
  else
    FLblSkewWarn.Text := '';
  if LOk then
  begin
    FLastPairedPeerIdHex := LPeerId;
    FLblStatus.Text := '配对完成：' + LPeerId;
  end
  else
    FLblStatus.Text := LMsg;
end;

procedure TWanPairingDialog.DoExportVault(Sender: TObject);
begin
  if FCoordinator = nil then Exit;
  try
    FCoordinator.Vault.ExportPortableVaultFile(
      FCoordinator.Vault.VaultDir + PathDelim + 'identity-backup.dbvault',
      FEdtBackupPwd.Text);
    FLblStatus.Text := '已导出口令保护的便携身份备份；换机导入后需重新确认已配对设备。';
  except
    on E: Exception do
      FLblStatus.Text := E.Message;
  end;
end;

procedure TWanPairingDialog.DoAddAutoTask(Sender: TObject);
var
  LPeerHex, LMsg: string;
begin
  LPeerHex := Trim(FLastPairedPeerIdHex);
  if (LPeerHex = '') and (FCoordinator <> nil) then
    LPeerHex := Trim(FCoordinator.LastHostedPeerIdHex);
  AddWanPairedTaskToScheduler(FScheduler, Trim(FEdtFolder.Text), LPeerHex, LMsg);
  FLblStatus.Text := LMsg;
end;

procedure TWanPairingDialog.DoCloseClick(Sender: TObject);
begin
  Close;
end;

end.
