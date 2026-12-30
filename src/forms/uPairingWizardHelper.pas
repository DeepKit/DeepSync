{ ============================================================================
  uPairingWizardHelper - DeepSync 全能同步第 2 线 FMX 三步配对向导与外壳适配

  Gate 0:
  1. 复用检查：现有最近邻是 src/forms/uMainForm.pas（9608 行）与 uUpgradeForm.pas（1030 行）。
  2. 不复用理由：保持成熟 FMX 架构不重写为 VCL，且不触碰 9608 行主窗体，通过 DeepSync.dpr
     外挂挂载 13 套主题条、纯工具态开关、三步非阻塞配对向导、两步伴生引擎引导、
     双通道一次性买断与免短信找回对话框及 --shots-only 三张实拍。
  3. 落位：src/forms/uPairingWizardHelper.pas（纯 FMX，零 Vcl.*，<=800 行）。
  ============================================================================ }

unit uPairingWizardHelper;

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Controls.Presentation, FMX.Forms, FMX.Graphics,
  FMX.StdCtrls, FMX.Objects, FMX.Layouts, FMX.Edit, FMX.Dialogs,
  uDeepKitPaletteTokens,
  uSyncEnginePackBootstrap,
  uSyncConflictDualKeep,
  uNativeLanSyncTrack,
  DeepBase.Funnel.Telemetry;
type
  TPairingStep = (psChooseFolder, psPairDevice, psStartSync);

  TDsVanguardHost = class(TComponent)
  private
    FOwnerForm: TForm;
    FStripBar: TRectangle;
    FBtnPureTool: TRectangle; FLblPureTool: TLabel; FLblBadge: TLabel;
    FBtnWizard: TRectangle; FLblWizard: TLabel; FBtnWan: TRectangle; FLblWan: TLabel;
    FBtnTasks: TRectangle; FLblTasks: TLabel; FBtnEngine: TRectangle; FLblEngine: TLabel;
    FBtnCashier: TRectangle; FLblCashier: TLabel; FBtnTheme: TRectangle; FLblTheme: TLabel;
    FPureToolMode: Boolean; FThemeIndex: Integer;
    FVault: TSyncConflictDualKeep; FLicense: TDsLicenseGuard;
    FFunnel: TFunnelTelemetryClient; FQuote: TDsCatalogQuote;
    FWanCoord: TObject; FScheduler: TObject;
    procedure BuildStripBar(AParent: TForm);
    function MakeChipButton(AParent: TControl; const AText: string; AWidth: Single;
      AOnClick: TNotifyEvent; out ALbl: TLabel): TRectangle;
    procedure EnsureWanRuntime;
    procedure DoPureToolClick(Sender: TObject);
    procedure DoWizardClick(Sender: TObject);
    procedure DoWanClick(Sender: TObject);
    procedure DoTasksClick(Sender: TObject);
    procedure DoEngineClick(Sender: TObject);
    procedure DoCashierClick(Sender: TObject);
    procedure DoThemeClick(Sender: TObject);
  public
    constructor CreateHost(AOwnerForm: TForm);
    destructor Destroy; override;
    procedure ApplyThemeTokens;
    procedure SetPureToolMode(AEnabled: Boolean);
    procedure RefreshBadge;
    property PureToolMode: Boolean read FPureToolMode;
    property Vault: TSyncConflictDualKeep read FVault;
    property License: TDsLicenseGuard read FLicense;
    property Funnel: TFunnelTelemetryClient read FFunnel;
    property Quote: TDsCatalogQuote read FQuote;
  end;
  TPairingWizardDialog = class(TForm)
  private
    FToken: TDeepKitThemeToken;
    FStep: TPairingStep;
    FGenerationId: Int64;
    FCancelled: Boolean;
    FEngineReady: Boolean;
    FUseNativeTrack: Boolean;
    FPureToolMode: Boolean;
    FRootBg: TRectangle;
    FStageRect: TRectangle;
    FLblTitle: TLabel;
    FLblSubtitle: TLabel;
    FBadgeRect: TRectangle;
    FLblBadge: TLabel;
    FStepCards: array[0..2] of TRectangle;
    FStepTitles: array[0..2] of TLabel;
    FStepDescs: array[0..2] of TLabel;
    FEdtFolder: TEdit;
    FEdtCode: TEdit;
    FInfoRect: TRectangle;
    FLblInfoTitle: TLabel;
    FLblInfoBody: TLabel;
    FLblStatus: TLabel;
    FBtnPrev: TRectangle;
    FBtnNext: TRectangle; FLblNext: TLabel;
    FBtnCancelTask: TRectangle;
    procedure BuildUi;
    procedure UpdateStepUi;
    procedure DoNextClick(Sender: TObject);
    procedure DoPrevClick(Sender: TObject);
    procedure DoCancelClick(Sender: TObject);
  public
    constructor CreateWizard(AOwner: TComponent; const AThemeId: string;
      APureToolMode, AEngineReady: Boolean);
    procedure CancelInFlightPairing;
    procedure ApplyPairingResult(AGenId: Int64; const AStatusText: string);
    property GenerationId: Int64 read FGenerationId;
    property CurrentStep: TPairingStep read FStep;
    property RootCanvas: TRectangle read FRootBg;
  end;
  TDsDualPayCashierDialog = class(TForm)
  private
    FToken: TDeepKitThemeToken;
    FQuote: TDsCatalogQuote;
    FLicense: TDsLicenseGuard;
    FProvider: string;
    FRootBg: TRectangle;
    FStageRect: TRectangle;
    FBtnWechat: TRectangle;
    FBtnAlipay: TRectangle; FLblWechat: TLabel;
    FLblAlipay: TLabel;
    FLblStatus: TLabel;
    FEdtCode: TEdit;
    procedure BuildUi;
    procedure RefreshProviders;
    procedure DoWechatClick(Sender: TObject);
    procedure DoAlipayClick(Sender: TObject);
    procedure DoActivateClick(Sender: TObject);
    procedure DoCloseClick(Sender: TObject);
  public
    constructor CreateCashier(AOwner: TComponent; const AThemeId: string;
      const AQuote: TDsCatalogQuote; ALicense: TDsLicenseGuard);
    property SelectedProvider: string read FProvider;
    property RootCanvas: TRectangle read FRootBg;
  end;
function AttachDeepSyncVanguardChrome(AMainForm: TForm): TDsVanguardHost;
function RunDeepSyncShotsOnly(const AOutDir: string): Integer;
implementation
uses uWanSyncCoordinator, uWanPairingDialog, uNativeTrackScheduler, uNativeSyncTasksDialog;
function OpaqueColor(ARgb: Cardinal): TAlphaColor;
begin
  Result := TAlphaColor($FF000000 or (ARgb and $00FFFFFF));
end;

function CreateStyledLabel(AParent: TFmxObject; const AText: string; ASize: Single;
  AColor: TAlphaColor; ABold: Boolean = False): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent; Result.StyledSettings := [];
  Result.Text := AText; Result.TextSettings.Font.Size := ASize;
  Result.TextSettings.FontColor := AColor;
  if ABold then
    Result.TextSettings.Font.Style := [TFontStyle.fsBold];
  Result.WordWrap := True;
end;

function CreatePillButton(AParent: TFmxObject; const AText: string; AX, AY, AW, AH: Single;
  AFill, AStroke, ATextColor: TAlphaColor; AOnClick: TNotifyEvent; out ALbl: TLabel): TRectangle;
begin
  Result := TRectangle.Create(AParent);
  Result.Parent := AParent;
    Result.SetBounds(AX, AY, AW, AH);
  Result.XRadius := 8; Result.YRadius := 8; Result.Fill.Color := AFill; Result.Stroke.Color := AStroke; Result.Stroke.Thickness := 1;
  Result.Cursor := crHandPoint; Result.OnClick := AOnClick;
  ALbl := CreateStyledLabel(Result, AText, 12.5, ATextColor, True);
  ALbl.Align := TAlignLayout.Client;
  ALbl.TextSettings.HorzAlign := TTextAlign.Center; ALbl.TextSettings.VertAlign := TTextAlign.Center;
  ALbl.HitTest := False;
end;

function CaptureFmxFormPng(AForm: TForm; ARoot: TControl; const APath: string): Boolean;
var
  Bmp: TBitmap;
begin
  Result := False;
  AForm.Left := 20; AForm.Top := 20;
  AForm.Show;
  Application.ProcessMessages;
  Sleep(220);
  Application.ProcessMessages;
  if ARoot = nil then Exit;
  Bmp := ARoot.MakeScreenshot;
  try
    if (Bmp = nil) or (Bmp.Width <= 0) or (Bmp.Height <= 0) then Exit;
    ForceDirectories(ExtractFileDir(APath));
    Bmp.SaveToFile(APath);
    Result := TFile.Exists(APath) and (TFile.GetSize(APath) > 4000);
  finally
    Bmp.Free;
  end;
end;

{ TDsVanguardHost }

constructor TDsVanguardHost.CreateHost(AOwnerForm: TForm);
begin
  inherited Create(AOwnerForm);
  FOwnerForm := AOwnerForm;
  FThemeIndex := 0;
  FVault := TSyncConflictDualKeep.Create;
  FLicense := TDsLicenseGuard.Create;
  FFunnel := CreateSafeDsFunnel(False);
  TDsCatalogQuoteLoader.LoadFromFile(TDsCatalogQuoteLoader.DefaultQuotePath, FQuote);
  BuildStripBar(AOwnerForm);
  ApplyThemeTokens;
  RefreshBadge;
end;

destructor TDsVanguardHost.Destroy;
begin
  if FScheduler <> nil then TDsNativeTrackScheduler(FScheduler).StopScheduler;
  FreeAndNil(FScheduler); FreeAndNil(FWanCoord); FreeAndNil(FFunnel);
  FreeAndNil(FLicense); FreeAndNil(FVault);
  inherited Destroy;
end;

function TDsVanguardHost.MakeChipButton(AParent: TControl; const AText: string; AWidth: Single;
  AOnClick: TNotifyEvent; out ALbl: TLabel): TRectangle;
var
  Tok: TDeepKitThemeToken;
begin
  Tok := DEEPKIT_THEMES[FThemeIndex];
  Result := CreatePillButton(AParent, AText, 0, 5, AWidth, 28,
    OpaqueColor(Tok.SurfaceRgb), OpaqueColor(Tok.MutedRgb), OpaqueColor(Tok.InkRgb), AOnClick, ALbl);
  Result.Align := TAlignLayout.Left; Result.Margins.Left := 6;
  Result.Margins.Top := 5; Result.Margins.Bottom := 5;
end;

procedure TDsVanguardHost.BuildStripBar(AParent: TForm);
var
  Tok: TDeepKitThemeToken;
begin
  Tok := DEEPKIT_THEMES[FThemeIndex];
  FStripBar := TRectangle.Create(Self);
  FStripBar.Parent := AParent; FStripBar.Align := TAlignLayout.Top;
  FStripBar.Height := 38; FStripBar.Stroke.Kind := TBrushKind.None;
  FStripBar.Fill.Color := OpaqueColor(Tok.BgRgb);

  FBtnPureTool := MakeChipButton(FStripBar, '纯工具态：关', 102, DoPureToolClick, FLblPureTool);
  FBtnWizard := MakeChipButton(FStripBar, '配对向导', 76, DoWizardClick, FLblWizard);
  FBtnWan := MakeChipButton(FStripBar, '远程同步', 76, DoWanClick, FLblWan);
  FBtnTasks := MakeChipButton(FStripBar, '同步任务', 76, DoTasksClick, FLblTasks);
  FBtnEngine := MakeChipButton(FStripBar, '引擎导入', 76, DoEngineClick, FLblEngine);
  FBtnCashier := MakeChipButton(FStripBar, '买断授权', 76, DoCashierClick, FLblCashier);
  FBtnTheme := MakeChipButton(FStripBar, '换主题', 66, DoThemeClick, FLblTheme);

  FLblBadge := CreateStyledLabel(FStripBar, '', 11.5, OpaqueColor(Tok.MutedRgb));
  FLblBadge.Align := TAlignLayout.Client;
  FLblBadge.Margins.Left := 12;
  FLblBadge.TextSettings.VertAlign := TTextAlign.Center;
  FLblBadge.WordWrap := False;
end;

procedure TDsVanguardHost.ApplyThemeTokens;
var
  Tok: TDeepKitThemeToken;
  BtnBg, StrokeCol, InkCol, MutedCol: TAlphaColor;
begin
  Tok := DEEPKIT_THEMES[FThemeIndex];
  BtnBg := OpaqueColor(Tok.SurfaceRgb);
  StrokeCol := OpaqueColor(Tok.MutedRgb);
  InkCol := OpaqueColor(Tok.InkRgb);
  MutedCol := OpaqueColor(Tok.MutedRgb);
  if FStripBar <> nil then FStripBar.Fill.Color := OpaqueColor(Tok.BgRgb);
  if FLblBadge <> nil then FLblBadge.TextSettings.FontColor := MutedCol;
  for var R in [FBtnPureTool, FBtnWizard, FBtnWan, FBtnTasks, FBtnEngine, FBtnCashier, FBtnTheme] do
    if R <> nil then begin R.Fill.Color := BtnBg; R.Stroke.Color := StrokeCol; end;
  for var L in [FLblPureTool, FLblWizard, FLblWan, FLblTasks, FLblEngine, FLblCashier, FLblTheme] do
    if L <> nil then L.TextSettings.FontColor := InkCol;
end;

procedure TDsVanguardHost.SetPureToolMode(AEnabled: Boolean);
begin
  FPureToolMode := AEnabled;
  if FLblPureTool <> nil then
    if FPureToolMode then FLblPureTool.Text := '纯工具态：开'
    else FLblPureTool.Text := '纯工具态：关';
  if FBtnCashier <> nil then FBtnCashier.Visible := not FPureToolMode;
  if FFunnel <> nil then FFunnel.SetPureToolMode(FPureToolMode);
end;

procedure TDsVanguardHost.RefreshBadge;
begin
  if (FLblBadge = nil) or (FVault = nil) then Exit;
  if FVault.IsReadOnly then
    FLblBadge.Text := '便携目录只读，已停止写入（不会改写注册表）'
  else
    FLblBadge.Text := Format('冲突双方永久保留护盾已开 · 已保管 %d 份资产',
      [FVault.OwnedConflictOrLayoutCount]);
end;

procedure TDsVanguardHost.DoPureToolClick(Sender: TObject);
begin
  SetPureToolMode(not FPureToolMode);
end;

procedure TDsVanguardHost.DoWizardClick(Sender: TObject);
var
  Dlg: TPairingWizardDialog;
  EngPath: string;
  VerRes: TEngineVerifyResult;
begin
  EngPath := System.IOUtils.TPath.Combine(
    System.IOUtils.TPath.Combine(ExtractFileDir(ParamStr(0)), 'syncthing'),
    TRUSTED_SYNCTHING_FILENAME);
  VerRes := TSyncEnginePackBootstrap.VerifyEngineBinary(EngPath);
  Dlg := TPairingWizardDialog.CreateWizard(FOwnerForm, DEEPKIT_THEMES[FThemeIndex].ThemeId,
    FPureToolMode, VerRes.Status = eisReady);
  try
    Dlg.ShowModal;
  finally
    Dlg.CancelInFlightPairing;
    Dlg.Free;
  end;
end;

procedure TDsVanguardHost.EnsureWanRuntime;
var LDataDir: string;
begin
  LDataDir := System.IOUtils.TPath.Combine(ExtractFileDir(ParamStr(0)), 'data');
  if FWanCoord = nil then
    FWanCoord := TDsWanCoordinator.Create(System.IOUtils.TPath.Combine(LDataDir, 'wan-vault'));
  if FScheduler = nil then
  begin
    FScheduler := TDsNativeTrackScheduler.Create(LDataDir, TDsWanCoordinator(FWanCoord).Guard,
      TDsWanCoordinator(FWanCoord));
    TDsNativeTrackScheduler(FScheduler).StartScheduler;
  end;
end;

procedure TDsVanguardHost.DoWanClick(Sender: TObject);
var Dlg: TWanPairingDialog;
begin
  EnsureWanRuntime;
  Dlg := TWanPairingDialog.CreateDialog(FOwnerForm, TDsWanCoordinator(FWanCoord),
    DEEPKIT_THEMES[FThemeIndex].ThemeId, TDsNativeTrackScheduler(FScheduler));
  try Dlg.ShowModal; finally Dlg.Free; end;
end;

procedure TDsVanguardHost.DoTasksClick(Sender: TObject);
var Dlg: TNativeSyncTasksDialog;
begin
  EnsureWanRuntime;
  Dlg := TNativeSyncTasksDialog.CreateDialog(FOwnerForm,
    TDsNativeTrackScheduler(FScheduler), DEEPKIT_THEMES[FThemeIndex].ThemeId);
  try Dlg.ShowModal; finally Dlg.Free; end;
end;

procedure TDsVanguardHost.DoEngineClick(Sender: TObject);
var
  Msg: string;
begin
  Msg := TSyncEnginePackBootstrap.GuideTwoStepZh + sLineBreak + sLineBreak +
    '局域网连不上时两步自愈：' + sLineBreak +
    '1. 确认两台电脑连的是同一个家庭或办公室路由器（先关访客隔离）；' + sLineBreak +
    '2. 在系统防火墙弹窗里手动允许本软件访问专用网络（本程序绝不静默改写系统规则）。';
  ShowMessage(Msg);
end;

procedure TDsVanguardHost.DoCashierClick(Sender: TObject);
var
  Dlg: TDsDualPayCashierDialog;
begin
  if FPureToolMode then Exit;
  Dlg := TDsDualPayCashierDialog.CreateCashier(FOwnerForm,
    DEEPKIT_THEMES[FThemeIndex].ThemeId, FQuote, FLicense);
  try
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

procedure TDsVanguardHost.DoThemeClick(Sender: TObject);
begin
  FThemeIndex := (FThemeIndex + 1) mod DEEPKIT_THEME_COUNT;
  ApplyThemeTokens;
end;

{ TPairingWizardDialog }

constructor TPairingWizardDialog.CreateWizard(AOwner: TComponent; const AThemeId: string;
  APureToolMode, AEngineReady: Boolean);
begin
  inherited CreateNew(AOwner);
  FToken := FindDeepKitTheme(AThemeId);
  FPureToolMode := APureToolMode;
  FEngineReady := AEngineReady;
  FUseNativeTrack := True;
  FStep := psChooseFolder;
  FGenerationId := 1;
  FCancelled := False;
  Caption := 'DeepSync 全能同步 — 三步配对向导';
  Width := 920; Height := 590;
  Position := TFormPosition.Designed;
  BuildUi;
  UpdateStepUi;
end;

procedure TPairingWizardDialog.BuildUi;
const
  STEP_HEADS: array[0..2] of string = (
    '第 1 步 · 选同步文件夹',
    '第 2 步 · 输短码配对',
    '第 3 步 · 开始双留同步'
  );
  STEP_BODIES: array[0..2] of string = (
    '选定这台电脑里的文档目录，无需改动原文件位置。',
    '输入另一台电脑显示的短码；对端确认前不会误报已认证。',
    '遇冲突自动保存双方副本，永久保留，绝不 30 天自动删稿。'
  );
var
  I: Integer;
  X: Single;
  DummyLbl: TLabel;
begin
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := OpaqueColor(FToken.BgRgb);

  FRootBg := TRectangle.Create(Self);
  FRootBg.Parent := Self; FRootBg.Align := TAlignLayout.Client;
  FRootBg.Stroke.Kind := TBrushKind.None; FRootBg.Fill.Color := OpaqueColor(FToken.BgRgb);

  FStageRect := TRectangle.Create(FRootBg);
  FStageRect.Parent := FRootBg; FStageRect.Align := TAlignLayout.Client;
  FStageRect.Margins.Left := 18; FStageRect.Margins.Right := 18; FStageRect.Margins.Top := 16; FStageRect.Margins.Bottom := 16;
  FStageRect.XRadius := 14; FStageRect.YRadius := 14; FStageRect.Fill.Color := OpaqueColor(FToken.SurfaceRgb); FStageRect.Stroke.Color := OpaqueColor(FToken.MutedRgb); FStageRect.Stroke.Thickness := 0.8;

  FLblTitle := CreateStyledLabel(FStageRect, 'DeepSync 全能同步 · 三步轻松配对', 22,
    OpaqueColor(FToken.InkRgb), True);
  FLblTitle.SetBounds(28, 22, 620, 34);

  if FPureToolMode then
    FLblBadge := CreateStyledLabel(FStageRect, '纯工具态：开 · 商业入口已隐藏', 12,
      OpaqueColor(FToken.AccentRgb), True)
  else
    FLblBadge := CreateStyledLabel(FStageRect, '纯工具态：关 · 免费版含冲突双留', 12,
      OpaqueColor(FToken.AccentRgb), True);
  FBadgeRect := TRectangle.Create(FStageRect);
  FBadgeRect.Parent := FStageRect; FBadgeRect.SetBounds(650, 24, 206, 30);
  FBadgeRect.XRadius := 8; FBadgeRect.YRadius := 8; FBadgeRect.Fill.Color := OpaqueColor(FToken.BgRgb);
  FBadgeRect.Stroke.Color := OpaqueColor(FToken.AccentRgb); FBadgeRect.Stroke.Thickness := 1;
  FLblBadge.Parent := FBadgeRect; FLblBadge.Align := TAlignLayout.Client;
  FLblBadge.TextSettings.HorzAlign := TTextAlign.Center; FLblBadge.TextSettings.VertAlign := TTextAlign.Center;

  FLblSubtitle := CreateStyledLabel(FStageRect,
    '保留您熟悉的跨平台界面，两台电脑直连互备；到期仍永久可读导出全部配置与冲突副本。',
    13, OpaqueColor(FToken.MutedRgb));
  FLblSubtitle.SetBounds(28, 62, 820, 24);

  for I := 0 to 2 do
  begin
    X := 28 + I * 282;
    FStepCards[I] := TRectangle.Create(FStageRect);
    FStepCards[I].Parent := FStageRect;
    FStepCards[I].SetBounds(X, 102, 264, 96);
    FStepCards[I].XRadius := 10;
    FStepCards[I].YRadius := 10;
    FStepCards[I].Fill.Color := OpaqueColor(FToken.BgRgb);
    FStepCards[I].Stroke.Color := OpaqueColor(FToken.MutedRgb);
    FStepCards[I].Stroke.Thickness := 1;

    FStepTitles[I] := CreateStyledLabel(FStepCards[I], STEP_HEADS[I], 14,
      OpaqueColor(FToken.InkRgb), True);
    FStepTitles[I].SetBounds(14, 12, 236, 24);

    FStepDescs[I] := CreateStyledLabel(FStepCards[I], STEP_BODIES[I], 12,
      OpaqueColor(FToken.MutedRgb));
    FStepDescs[I].SetBounds(14, 42, 236, 46);
  end;

  CreateStyledLabel(FStageRect, '本地同步目录', 12.5, OpaqueColor(FToken.InkRgb), True)
    .SetBounds(28, 222, 160, 22);
  FEdtFolder := TEdit.Create(FStageRect);
  FEdtFolder.Parent := FStageRect; FEdtFolder.SetBounds(28, 246, 510, 34);
  FEdtFolder.Text := 'D:\我的同步文档';

  CreateStyledLabel(FStageRect, '对端短配对码（非真实连接前不标记已认证）', 12.5,
    OpaqueColor(FToken.InkRgb), True).SetBounds(560, 222, 296, 22);
  FEdtCode := TEdit.Create(FStageRect);
  FEdtCode.Parent := FStageRect; FEdtCode.SetBounds(560, 246, 296, 34);
  FEdtCode.TextPrompt := '例如：AB12-CD34';

  FInfoRect := TRectangle.Create(FStageRect);
  FInfoRect.Parent := FStageRect; FInfoRect.SetBounds(28, 302, 828, 152);
  FInfoRect.XRadius := 10; FInfoRect.YRadius := 10; FInfoRect.Fill.Color := OpaqueColor(FToken.BgRgb);
  FInfoRect.Stroke.Color := OpaqueColor(FToken.MutedRgb); FInfoRect.Stroke.Thickness := 0.8;

  FLblInfoTitle := CreateStyledLabel(FInfoRect, '', 14, OpaqueColor(FToken.InkRgb), True);
  FLblInfoTitle.SetBounds(18, 14, 790, 24);
  FLblInfoBody := CreateStyledLabel(FInfoRect, '', 12.5, OpaqueColor(FToken.MutedRgb));
  FLblInfoBody.SetBounds(18, 44, 790, 96);

  FLblStatus := CreateStyledLabel(FStageRect, '', 12.5, OpaqueColor(FToken.AccentRgb), True);
  FLblStatus.SetBounds(28, 472, 470, 30);
  FLblStatus.TextSettings.VertAlign := TTextAlign.Center;

  FBtnCancelTask := CreatePillButton(FStageRect, '取消当前配对', 506, 472, 114, 34,
    OpaqueColor(FToken.BgRgb), OpaqueColor(FToken.MutedRgb), OpaqueColor(FToken.InkRgb),
    DoCancelClick, DummyLbl);
  FBtnPrev := CreatePillButton(FStageRect, '上一步', 630, 472, 92, 34,
    OpaqueColor(FToken.BgRgb), OpaqueColor(FToken.MutedRgb), OpaqueColor(FToken.InkRgb),
    DoPrevClick, DummyLbl);
  FBtnNext := CreatePillButton(FStageRect, '下一步', 732, 472, 124, 34,
    OpaqueColor(FToken.AccentRgb), OpaqueColor(FToken.AccentRgb), OpaqueColor($FFFFFF),
    DoNextClick, FLblNext);
end;

procedure TPairingWizardDialog.UpdateStepUi;
var
  I, Cur: Integer;
begin
  Cur := Ord(FStep);
  for I := 0 to 2 do
    if I = Cur then
    begin FStepCards[I].Stroke.Color := OpaqueColor(FToken.AccentRgb); FStepCards[I].Stroke.Thickness := 2; end
    else
    begin FStepCards[I].Stroke.Color := OpaqueColor(FToken.MutedRgb); FStepCards[I].Stroke.Thickness := 1; end;

  if FUseNativeTrack then
  begin
    FLblInfoTitle.Text := '自研局域网加密直连轨道（内置免伴生包 · 双轨目录互斥）';
    FLblInfoBody.Text := '已内置自研局域网加密直连，免 34MB 伴生包即可直连同步；与伴生引擎目录严格互斥防双写。' + sLineBreak +
      '冲突双留状态：已识别 -> 保留中 -> 双方已保留 / 保留失败待处理 / 已人工裁决（永久保留不删稿）。';
  end
  else if FPureToolMode or (not FEngineReady) then
  begin
    FLblInfoTitle.Text := '两步导入伴生同步引擎（v2.1.7）与防火墙自愈贴士';
    FLblInfoBody.Text := TSyncEnginePackBootstrap.GuideTwoStepZh + sLineBreak +
      '局域网离线排障：1. 确认两台电脑连同一路由器（关访客隔离）；' +
      '2. 在系统防火墙弹窗手动允许专用网络访问（绝不静默改写系统规则）。';
  end
  else
  begin
    FLblInfoTitle.Text := '冲突双留护盾已启用（五态诚实状态机）';
    FLblInfoBody.Text := '状态路径：已识别 -> 保留中 -> 双方已保留 / 保留失败待处理 / 已人工裁决。' + sLineBreak +
      '本程序永久保留冲突副本，绝不静默覆盖旧稿，也不执行 30 天自动删稿。' + sLineBreak +
      '导出设置仅包含任务名称等脱敏明文，绝不携带设备私钥或访问令牌。';
  end;

  case FStep of
    psChooseFolder: begin FLblNext.Text := '下一步：配对'; FLblStatus.Text := '当前待选定目录，无需登录即可开始。'; end;
    psPairDevice: begin FLblNext.Text := '下一步：开启同步'; FLblStatus.Text := Format('等待对端在线确认（任务代号 #%d），未连通前不标记已认证。', [FGenerationId]); end;
    psStartSync: begin FLblNext.Text := '完成向导'; FLblStatus.Text := '已准备就绪：双方冲突副本将永久保留。'; end;
  end;
  FBtnPrev.Enabled := FStep > psChooseFolder;
end;

procedure TPairingWizardDialog.CancelInFlightPairing;
begin
  FCancelled := True;
  Inc(FGenerationId);
  if FLblStatus <> nil then
    FLblStatus.Text := '已取消本次配对请求（旧回调已被代号拦截）。';
end;

procedure TPairingWizardDialog.ApplyPairingResult(AGenId: Int64; const AStatusText: string);
begin
  // 代号不匹配或已取消时严禁悬空刷新界面
  if FCancelled or (AGenId <> FGenerationId) then Exit;
  if FLblStatus <> nil then FLblStatus.Text := AStatusText;
end;

procedure TPairingWizardDialog.DoNextClick(Sender: TObject);
var
  LCheck: TDsTrackCheckResult;
  LTicket: TDsNativePairingTicket;
  LErr: string;
begin
  if (FStep = psChooseFolder) and FUseNativeTrack then
  begin
    LCheck := TDsDualTrackFolderGuard.InspectOnDiskMarkers(Trim(FEdtFolder.Text), retNativeLanDirect);
    if not LCheck.Allowed then begin FLblStatus.Text := LCheck.MessageZh; Exit; end;
  end
  else if (FStep = psPairDevice) and FUseNativeTrack and (Trim(FEdtCode.Text) <> '') then
    if not TDsNativePairingTicket.TryDecodeTicket(Trim(FEdtCode.Text), LTicket, LErr) then
    begin FLblStatus.Text := LErr; Exit; end;
  if FStep < psStartSync then
  begin FStep := Succ(FStep); FCancelled := False; Inc(FGenerationId); UpdateStepUi; end
  else
    ModalResult := mrOk;
end;

procedure TPairingWizardDialog.DoPrevClick(Sender: TObject);
begin
  if FStep > psChooseFolder then begin FStep := Pred(FStep); UpdateStepUi; end;
end;

procedure TPairingWizardDialog.DoCancelClick(Sender: TObject);
begin
  CancelInFlightPairing;
end;

{ TDsDualPayCashierDialog }

constructor TDsDualPayCashierDialog.CreateCashier(AOwner: TComponent; const AThemeId: string;
  const AQuote: TDsCatalogQuote; ALicense: TDsLicenseGuard);
begin
  inherited CreateNew(AOwner);
  FToken := FindDeepKitTheme(AThemeId); FQuote := AQuote; FLicense := ALicense; FProvider := 'wechat';
  Caption := 'DeepSync 全能同步 — 双通道买断与免短信找回';
  Width := 680; Height := 540; Position := TFormPosition.Designed;
  BuildUi; RefreshProviders;
end;

procedure TDsDualPayCashierDialog.BuildUi;
var
  PlanBox, QrBox, RecoverBox: TRectangle;
  DummyLbl: TLabel;
  MonthlyTxt, BuyoutTxt: string;
  I: Integer;
begin
  Fill.Kind := TBrushKind.Solid;
  Fill.Color := OpaqueColor(FToken.BgRgb);

  FRootBg := TRectangle.Create(Self);
  FRootBg.Parent := Self; FRootBg.Align := TAlignLayout.Client;
  FRootBg.Stroke.Kind := TBrushKind.None; FRootBg.Fill.Color := OpaqueColor(FToken.BgRgb);

  FStageRect := TRectangle.Create(FRootBg);
  FStageRect.Parent := FRootBg; FStageRect.Align := TAlignLayout.Client;
  FStageRect.Margins.Left := 16; FStageRect.Margins.Right := 16; FStageRect.Margins.Top := 16; FStageRect.Margins.Bottom := 16;
  FStageRect.XRadius := 14; FStageRect.YRadius := 14; FStageRect.Fill.Color := OpaqueColor(FToken.SurfaceRgb); FStageRect.Stroke.Color := OpaqueColor(FToken.MutedRgb); FStageRect.Stroke.Thickness := 0.8;

  CreateStyledLabel(FStageRect, 'DeepSync 全能同步 · 透明买断与自助找回', 19,
    OpaqueColor(FToken.InkRgb), True).SetBounds(24, 18, 590, 30);

  MonthlyTxt := '暂无实时报价';
  BuyoutTxt := '暂时无法获取报价，免费基础同步继续可用';
  if FQuote.Valid then
    for I := 0 to High(FQuote.Items) do
    begin
      if Pos('monthly', LowerCase(FQuote.Items[I].ProductId)) > 0 then
        MonthlyTxt := FQuote.Items[I].PriceLabel
      else if Pos('buyout', LowerCase(FQuote.Items[I].ProductId)) > 0 then
        BuyoutTxt := FQuote.Items[I].PriceLabel;
    end;

  PlanBox := TRectangle.Create(FStageRect);
  PlanBox.Parent := FStageRect; PlanBox.SetBounds(24, 60, 600, 92);
  PlanBox.XRadius := 10; PlanBox.YRadius := 10; PlanBox.Fill.Color := OpaqueColor(FToken.BgRgb);
  PlanBox.Stroke.Color := OpaqueColor(FToken.MutedRgb); PlanBox.Stroke.Thickness := 0.8;

  CreateStyledLabel(PlanBox, Format('主力推荐：%s   ｜   按月尝鲜：%s', [BuyoutTxt, MonthlyTxt]),
    14.5, OpaqueColor(FToken.InkRgb), True).SetBounds(16, 14, 568, 26);
  CreateStyledLabel(PlanBox,
    '免费开放本机目录双向同步、局域网直连与冲突双留保护。到期后仍永久保留并允许导出全部配置与副本，老客第 2 款起 7 折至 4 折（以服务端验单为准）。',
    11.5, OpaqueColor(FToken.MutedRgb)).SetBounds(16, 44, 568, 40);

  FBtnWechat := CreatePillButton(FStageRect, '微信支付扫码', 24, 168, 150, 36,
    OpaqueColor(FToken.AccentRgb), OpaqueColor(FToken.AccentRgb), OpaqueColor($FFFFFF),
    DoWechatClick, FLblWechat);
  FBtnAlipay := CreatePillButton(FStageRect, '支付宝扫码', 186, 168, 150, 36,
    OpaqueColor(FToken.BgRgb), OpaqueColor(FToken.MutedRgb), OpaqueColor(FToken.InkRgb),
    DoAlipayClick, FLblAlipay);

  QrBox := TRectangle.Create(FStageRect);
  QrBox.Parent := FStageRect; QrBox.SetBounds(24, 218, 164, 164);
  QrBox.XRadius := 10; QrBox.YRadius := 10; QrBox.Fill.Color := OpaqueColor($FFFFFF);
  QrBox.Stroke.Color := OpaqueColor(FToken.MutedRgb);
  CreateStyledLabel(QrBox, '扫码订单区' + sLineBreak + '（联网下单后' + sLineBreak + '自动出码激活）',
    12, OpaqueColor($555560), True).Align := TAlignLayout.Client;
  (QrBox.Children[0] as TLabel).TextSettings.HorzAlign := TTextAlign.Center;
  (QrBox.Children[0] as TLabel).TextSettings.VertAlign := TTextAlign.Center;

  RecoverBox := TRectangle.Create(FStageRect);
  RecoverBox.Parent := FStageRect; RecoverBox.SetBounds(206, 218, 418, 164);
  RecoverBox.XRadius := 10; RecoverBox.YRadius := 10; RecoverBox.Fill.Color := OpaqueColor(FToken.BgRgb);
  RecoverBox.Stroke.Color := OpaqueColor(FToken.MutedRgb); RecoverBox.Stroke.Thickness := 0.8;

  CreateStyledLabel(RecoverBox, '离线激活码（验签失败绝不清空原有授权）', 13,
    OpaqueColor(FToken.InkRgb), True).SetBounds(14, 12, 390, 22);
  FEdtCode := TEdit.Create(RecoverBox);
  FEdtCode.Parent := RecoverBox; FEdtCode.SetBounds(14, 38, 390, 32);
  FEdtCode.TextPrompt := '粘贴 DK1. 离线授权码';
  CreatePillButton(RecoverBox, '核验并激活', 14, 78, 122, 32,
    OpaqueColor(FToken.AccentRgb), OpaqueColor(FToken.AccentRgb), OpaqueColor($FFFFFF),
    DoActivateClick, DummyLbl);

  CreateStyledLabel(RecoverBox,
    '免短信自助找回：换电脑时凭「下单手机号 + 账单后 4 位 + 实付金额」仅恢复软件授权，不改动密码、不解锁私有目录。',
    11.5, OpaqueColor(FToken.MutedRgb)).SetBounds(14, 118, 390, 40);

  FLblStatus := CreateStyledLabel(FStageRect, '不设自动续费，买断一次长期使用。', 12,
    OpaqueColor(FToken.MutedRgb));
  FLblStatus.SetBounds(24, 402, 460, 28);

  CreatePillButton(FStageRect, '返回软件', 514, 444, 110, 36,
    OpaqueColor(FToken.BgRgb), OpaqueColor(FToken.MutedRgb), OpaqueColor(FToken.InkRgb),
    DoCloseClick, DummyLbl);
end;

procedure TDsDualPayCashierDialog.RefreshProviders;
var
  OnWx: Boolean;
begin
  OnWx := SameText(FProvider, 'wechat');
  if OnWx then
  begin
    FBtnWechat.Fill.Color := OpaqueColor(FToken.AccentRgb);
    FLblWechat.TextSettings.FontColor := OpaqueColor($FFFFFF);
    FBtnAlipay.Fill.Color := OpaqueColor(FToken.BgRgb);
    FLblAlipay.TextSettings.FontColor := OpaqueColor(FToken.InkRgb);
  end
  else
  begin
    FBtnAlipay.Fill.Color := OpaqueColor(FToken.AccentRgb);
    FLblAlipay.TextSettings.FontColor := OpaqueColor($FFFFFF);
    FBtnWechat.Fill.Color := OpaqueColor(FToken.BgRgb);
    FLblWechat.TextSettings.FontColor := OpaqueColor(FToken.InkRgb);
  end;
end;

procedure TDsDualPayCashierDialog.DoWechatClick(Sender: TObject);
begin
  FProvider := 'wechat';
  RefreshProviders;
end;

procedure TDsDualPayCashierDialog.DoAlipayClick(Sender: TObject);
begin
  FProvider := 'alipay';
  RefreshProviders;
end;

procedure TDsDualPayCashierDialog.DoActivateClick(Sender: TObject);
var
  SaveState: TSafeSaveState;
  Reason: string;
begin
  if FLicense = nil then Exit;
  if FLicense.ApplyCandidateCode(Trim(FEdtCode.Text), SaveState, Reason) then
    FLblStatus.Text := '授权核验通过，已原子写入正式授权文件。'
  else if Reason = 'persist_failed_kept_previous' then
    FLblStatus.Text := '验签已通过，但写入正式授权文件失败，已保留原有授权不变。'
  else
    FLblStatus.Text := '离线码未通过验签，已保留原有合法授权不变。';
end;

procedure TDsDualPayCashierDialog.DoCloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

function AttachDeepSyncVanguardChrome(AMainForm: TForm): TDsVanguardHost;
begin
  Result := TDsVanguardHost.CreateHost(AMainForm);
end;

function RunDeepSyncShotsOnly(const AOutDir: string): Integer;
var
  Dir: string;
  Wiz1, Wiz2: TPairingWizardDialog;
  Cashier: TDsDualPayCashierDialog;
  Q: TDsCatalogQuote;
  Lic: TDsLicenseGuard;
  OkAll: Boolean;
begin
  OkAll := True;
  Dir := ExcludeTrailingPathDelimiter(Trim(AOutDir));
  if Dir = '' then
    Dir := System.IOUtils.TPath.Combine(ExtractFileDir(ParamStr(0)), 'shots');
  ForceDirectories(Dir);

  Wiz1 := TPairingWizardDialog.CreateWizard(nil, 'apple-light', False, True);
  try
    OkAll := CaptureFmxFormPng(Wiz1, Wiz1.RootCanvas,
      System.IOUtils.TPath.Combine(Dir, '01_deepsync_light_wizard.png')) and OkAll;
  finally
    Wiz1.Free;
  end;

  Wiz2 := TPairingWizardDialog.CreateWizard(nil, 'obsidian-dark', True, False);
  try
    OkAll := CaptureFmxFormPng(Wiz2, Wiz2.RootCanvas,
      System.IOUtils.TPath.Combine(Dir, '02_deepsync_dark_puretool.png')) and OkAll;
  finally
    Wiz2.Free;
  end;

  TDsCatalogQuoteLoader.LoadFromFile(TDsCatalogQuoteLoader.DefaultQuotePath, Q);
  Lic := TDsLicenseGuard.Create;
  Cashier := TDsDualPayCashierDialog.CreateCashier(nil, 'apple-light', Q, Lic);
  try
    OkAll := CaptureFmxFormPng(Cashier, Cashier.RootCanvas,
      System.IOUtils.TPath.Combine(Dir, '03_deepsync_dualpay_cashier.png')) and OkAll;
  finally
    Cashier.Free;
    Lic.Free;
  end;

  if OkAll then Result := 0 else Result := 2;
end;

end.
