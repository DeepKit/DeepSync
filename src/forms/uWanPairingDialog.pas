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
  uWanSyncCoordinator;

type
  TWanPairingDialog = class(TForm)
  private
    FCoordinator: TDsWanCoordinator;
    FToken: TDeepKitThemeToken;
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
    procedure DoGenDswan3(Sender: TObject);
    procedure DoGenDsk3(Sender: TObject);
    procedure DoConnectPair(Sender: TObject);
    procedure DoExportVault(Sender: TObject);
    procedure DoCloseClick(Sender: TObject);
  public
    constructor CreateDialog(AOwner: TComponent; ACoordinator: TDsWanCoordinator;
      const AThemeId: string = '');
    property RootCanvas: TRectangle read FRootBg;
  end;

implementation

uses
  DeepBase.Sync.WanTypes;

function ToColor(ARgb: Cardinal): TAlphaColor;
begin
  Result := TAlphaColor($FF000000 or (ARgb and $00FFFFFF));
end;

{ TWanPairingDialog }

constructor TWanPairingDialog.CreateDialog(AOwner: TComponent;
  ACoordinator: TDsWanCoordinator; const AThemeId: string);
begin
  inherited CreateNew(AOwner);
  FCoordinator := ACoordinator;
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

  FLblStatus := AddLabel(FRootBg, '就绪。本机密钥默认绑定当前 Windows 账户。', 24, 434, 460, 44, 12, LMuted);
  AddBtn(FRootBg, '关闭', 504, 444, 88, 34, LSurface, LInk, DoCloseClick);
end;

procedure TWanPairingDialog.DoGenDswan3(Sender: TObject);
var
  LUri, LErr: string;
  LCands: TArray<TDbWanCandidate>;
begin
  if FCoordinator = nil then Exit;
  FCoordinator.PadControl4KiB := FChkPad4K.IsChecked;
  SetLength(LCands, 1);
  LCands[0].Host := '127.0.0.1';
  LCands[0].Port := 42999;
  if FCoordinator.CreateDswan3Offer(LCands, LUri, LErr) then
  begin
    FEdtToken.Text := LUri;
    FLblStatus.Text := '已生成 10 分钟有效的直连配对串，请复制到另一台电脑。';
  end
  else
    FLblStatus.Text := LErr;
end;

procedure TWanPairingDialog.DoGenDsk3(Sender: TObject);
var
  LKey, LErr: string;
  LCands: TArray<TDbWanCandidate>;
begin
  if FCoordinator = nil then Exit;
  FCoordinator.SignalingUrl := Trim(FEdtSignalUrl.Text);
  FCoordinator.PadControl4KiB := FChkPad4K.IsChecked;
  SetLength(LCands, 1);
  LCands[0].Host := '127.0.0.1';
  LCands[0].Port := 42999;
  if FCoordinator.CreateDsk3ServerOffer(LCands, LKey, LErr) then
  begin
    FEdtToken.Text := LKey;
    FLblStatus.Text := '已生成 5 分钟有效的配对钥匙，请发送给对方。';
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
      FLblSas.Text := '双屏核对验证码：' + ASas;
      Result := False; // Non-blocking safe default until user explicitly confirms match
    end;
  if SameText(Copy(LTok, 1, 7), 'DSWAN3:') then
    LOk := FCoordinator.PairWithDswan3Uri(Trim(FEdtFolder.Text), LTok, LAsk, LPeerId, LMsg)
  else
    LOk := FCoordinator.PairWithDsk3Key(Trim(FEdtFolder.Text), LTok, LAsk, LPeerId, LMsg);
  if LOk then
    FLblStatus.Text := '配对完成：' + LPeerId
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

procedure TWanPairingDialog.DoCloseClick(Sender: TObject);
begin
  Close;
end;

end.
