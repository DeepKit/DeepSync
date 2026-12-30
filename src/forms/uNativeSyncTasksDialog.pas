unit uNativeSyncTasksDialog;

{*******************************************************************************
  uNativeSyncTasksDialog - FMX.HB Semantic UI for Persistent LAN & Bidirectional
  WAN Sync Tasks (consumes StatusStrip, Breadcrumb, VirtualList & CommitmentGate)

  Gate 0:
  1. 复用检查：现有最近邻是 src/forms/uWanPairingDialog.pas（466 行）与 src/forms/uPairingWizardHelper.pas（794 行）。
  2. 不复用理由：uPairingWizardHelper 已逼近 800 行红线，且 uWanPairingDialog 专注一次性配对与 SAS 核对；持久化定时同步任务管理、双向结果展示与高风险移除确认需要独立组合 HB 跨平台语义组件，不碰 9608 行主窗体。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/forms/uNativeSyncTasksDialog.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.DateUtils,
  FMX.Types,
  FMX.Controls,
  FMX.Forms,
  FMX.Graphics,
  FMX.Edit,
  FMX.Objects,
  FMX.StdCtrls,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.StatusStrip,
  DeepBase.FMX.HB.Breadcrumb,
  DeepBase.FMX.HB.VirtualList,
  DeepBase.FMX.HB.CommitmentGate,
  uDeepKitPaletteTokens,
  uNativeLanSyncTrack,
  uNativeTrackScheduler;

type
  TNativeSyncTasksDialog = class(TForm)
  private
    FScheduler: TDsNativeTrackScheduler;
    FToken: TDeepKitThemeToken;
    FRootBg: TRectangle;
    FTopStrip: THbFmxStatusStrip;
    FBreadcrumb: THbFmxBreadcrumbBar;
    FTaskList: THbVirtualList;
    FEditorPanel: TRectangle;
    FEdtName: TEdit;
    FEdtFolder: TEdit;
    FEdtTarget: TEdit;
    FEdtInterval: TEdit;
    FAddModeWan: Boolean;
    FRiskBar: THbFmxRiskConfirmBar;
    FPendingRemoveTaskId: string;
    FBottomStrip: THbFmxStatusStrip;
    FSelectedTaskId: string;
    procedure BuildUi;
    procedure RefreshList;
    procedure UpdateBreadcrumb(const ATaskName: string);
    procedure SetStatusMessage(const AText: string; ATone: THbBadgeTone = btNeutral);
    procedure HandleTopStripClick(Sender: TObject; const AItemId: string);
    procedure HandleBreadcrumbClick(Sender: TObject; AIndex: Integer;
      const ASegment: THbBreadcrumbSegment);
    procedure HandleTaskSelectionChange(Sender: TObject; const ASelectedIds: TArray<string>);
    procedure HandleSaveTaskClick(Sender: TObject);
    procedure HandleRiskVerdict(Sender: TObject; const AVerdict: TGateVerdict;
      const AReasonText: string);
    procedure OpenAddPanel(AWanMode: Boolean);
    procedure OpenRemoveGate;
    function SelectedTask(out ATask: TDsNativeSyncTaskDef): Boolean;
  public
    constructor CreateDialog(AOwner: TComponent; AScheduler: TDsNativeTrackScheduler;
      const AThemeId: string = '');
    property TopStrip: THbFmxStatusStrip read FTopStrip;
    property Breadcrumb: THbFmxBreadcrumbBar read FBreadcrumb;
    property TaskList: THbVirtualList read FTaskList;
    property RiskBar: THbFmxRiskConfirmBar read FRiskBar;
  end;

function AddWanPairedTaskToScheduler(AScheduler: TDsNativeTrackScheduler;
  const ALocalFolder, APeerDeviceIdHex: string; out AMessageZh: string): Boolean;

implementation

uses
  DeepBase.Sync.WanTypes,
  uWanIdentityVault;

function ToAlphaColor(ARgb: Cardinal): TAlphaColor;
begin
  Result := TAlphaColor($FF000000 or (ARgb and $00FFFFFF));
end;

function AddWanPairedTaskToScheduler(AScheduler: TDsNativeTrackScheduler;
  const ALocalFolder, APeerDeviceIdHex: string; out AMessageZh: string): Boolean;
var
  LTask: TDsNativeSyncTaskDef;
  LPeer: TDsWanPinnedPeer;
  LDir, LPeerHex, LErr: string;
begin
  Result := False;
  AMessageZh := '';
  if AScheduler = nil then
  begin
    AMessageZh := '后台任务调度器未初始化。';
    Exit;
  end;
  LDir := Trim(ALocalFolder);
  LPeerHex := LowerCase(Trim(APeerDeviceIdHex));
  if (LDir = '') or (LPeerHex = '') then
  begin
    AMessageZh := '请先完成配对并填写本地同步文件夹。';
    Exit;
  end;
  LTask := Default(TDsNativeSyncTaskDef);
  LTask.TaskId := 'wan-' + Copy(LPeerHex, 1, 12);
  LTask.Name := '广域网双向同步 ' + Copy(LPeerHex, 1, 8);
  LTask.Track := retNativeWanDirect;
  LTask.LocalFolder := LDir;
  LTask.PeerDeviceIdHex := LPeerHex;
  LTask.IntervalSec := DS_DEFAULT_TASK_INTERVAL_SEC;
  LTask.Enabled := True;
  LTask.HostListenEnabled := False;
  if (AScheduler.WanCoordinator <> nil) and
     AScheduler.WanCoordinator.Vault.TryFindPeer(LPeerHex, LPeer) then
    LTask.Candidates := LPeer.LastCandidates;
  if AScheduler.AddOrUpdateTask(LTask, LErr) then
  begin
    AMessageZh := '已加入广域网双向自动同步任务队列。';
    Result := True;
  end
  else
    AMessageZh := LErr;
end;

{ TNativeSyncTasksDialog }

constructor TNativeSyncTasksDialog.CreateDialog(AOwner: TComponent;
  AScheduler: TDsNativeTrackScheduler; const AThemeId: string);
begin
  inherited CreateNew(AOwner);
  FScheduler := AScheduler;
  FToken := FindDeepKitTheme(AThemeId);
  FAddModeWan := False;
  Width := 820;
  Height := 560;
  BorderStyle := TFmxFormBorderStyle.Sizeable;
  Position := TFormPosition.ScreenCenter;
  Caption := 'DeepSync 全能同步 — 直连与广域网定时同步任务';
  BuildUi;
  RefreshList;
end;

procedure TNativeSyncTasksDialog.BuildUi;
var
  LBtnSave: TRectangle;
  LSaveLbl, LHint: TLabel;
begin
  FRootBg := TRectangle.Create(Self);
  FRootBg.Parent := Self;
  FRootBg.Align := TAlignLayout.Client;
  FRootBg.Fill.Color := ToAlphaColor(FToken.BgRgb);
  FRootBg.Stroke.Kind := TBrushKind.None;

  FTopStrip := THbFmxStatusStrip.Create(Self);
  FTopStrip.Parent := FRootBg;
  FTopStrip.Align := TAlignLayout.Top;
  FTopStrip.StripRole := srTopControlBar;
  FTopStrip.OnItemClick := HandleTopStripClick;
  FTopStrip.AddItem(THbStatusStripItem.Create('title', '直连自动同步', ssLeft, sikDotLabel, 100, btSuccess, 130));
  FTopStrip.AddItem(THbStatusStripItem.Create('add_lan', '新增局域网', ssRight, sikActionButton, 90, btBrand, 96));
  FTopStrip.AddItem(THbStatusStripItem.Create('add_wan', '新增广域网', ssRight, sikActionButton, 85, btBrand, 96));
  FTopStrip.AddItem(THbStatusStripItem.Create('run_now', '立即同步', ssRight, sikActionButton, 80, btNeutral, 84));
  FTopStrip.AddItem(THbStatusStripItem.Create('toggle', '暂停/恢复', ssRight, sikActionButton, 75, btNeutral, 88));
  FTopStrip.AddItem(THbStatusStripItem.Create('remove', '移除任务', ssRight, sikActionButton, 70, btDanger, 84));

  FBreadcrumb := THbFmxBreadcrumbBar.Create(Self);
  FBreadcrumb.Parent := FRootBg;
  FBreadcrumb.Align := TAlignLayout.Top;
  FBreadcrumb.OnSegmentClick := HandleBreadcrumbClick;
  UpdateBreadcrumb('');

  FBottomStrip := THbFmxStatusStrip.Create(Self);
  FBottomStrip.Parent := FRootBg;
  FBottomStrip.Align := TAlignLayout.Bottom;
  FBottomStrip.StripRole := srBottomStatusBar;
  FBottomStrip.AddItem(THbStatusStripItem.Create('status', '就绪。默认启用热文件 10 秒冷却保护与冲突双留。',
    ssLeft, sikText, 100, btNeutral, 520));
  FBottomStrip.AddItem(THbStatusStripItem.Create('count', '0 个任务', ssRight, sikPillBadge, 90, btNeutral, 90));

  FRiskBar := THbFmxRiskConfirmBar.Create(Self);
  FRiskBar.Parent := FRootBg;
  FRiskBar.Align := TAlignLayout.Bottom;
  FRiskBar.Visible := False;
  FRiskBar.Height := 168;
  FRiskBar.OnVerdict := HandleRiskVerdict;

  FEditorPanel := TRectangle.Create(Self);
  FEditorPanel.Parent := FRootBg;
  FEditorPanel.Align := TAlignLayout.Top;
  FEditorPanel.Height := 86;
  FEditorPanel.Fill.Color := ToAlphaColor(FToken.SurfaceRgb);
  FEditorPanel.Stroke.Color := ToAlphaColor(FToken.MutedRgb);
  FEditorPanel.Stroke.Thickness := 0.8;
  FEditorPanel.Visible := False;

  FEdtName := TEdit.Create(FEditorPanel);
  FEdtName.Parent := FEditorPanel;
  FEdtName.SetBounds(14, 12, 180, 28);
  FEdtName.TextPrompt := '任务名称';

  FEdtFolder := TEdit.Create(FEditorPanel);
  FEdtFolder.Parent := FEditorPanel;
  FEdtFolder.SetBounds(204, 12, 290, 28);
  FEdtFolder.TextPrompt := '本地同步文件夹完整路径';

  FEdtInterval := TEdit.Create(FEditorPanel);
  FEdtInterval.Parent := FEditorPanel;
  FEdtInterval.SetBounds(504, 12, 92, 28);
  FEdtInterval.Text := '60';
  FEdtInterval.TextPrompt := '周期(秒)';

  FEdtTarget := TEdit.Create(FEditorPanel);
  FEdtTarget.Parent := FEditorPanel;
  FEdtTarget.SetBounds(14, 48, 582, 28);
  FEdtTarget.TextPrompt := 'DSLAN1:... 配对票据 或 已配对设备编号';

  LHint := TLabel.Create(FEditorPanel);
  LHint.Parent := FEditorPanel;
  LHint.StyledSettings := [];
  LHint.SetBounds(610, 14, 190, 24);
  LHint.Text := '密钥自动使用系统加密保存';
  LHint.TextSettings.Font.Size := 11;
  LHint.TextSettings.FontColor := ToAlphaColor(FToken.MutedRgb);

  LBtnSave := TRectangle.Create(FEditorPanel);
  LBtnSave.Parent := FEditorPanel;
  LBtnSave.SetBounds(610, 46, 188, 30);
  LBtnSave.XRadius := 8;
  LBtnSave.YRadius := 8;
  LBtnSave.Fill.Color := ToAlphaColor(FToken.AccentRgb);
  LBtnSave.Stroke.Kind := TBrushKind.None;
  LBtnSave.Cursor := crHandPoint;
  LBtnSave.OnClick := HandleSaveTaskClick;
  LSaveLbl := TLabel.Create(LBtnSave);
  LSaveLbl.Parent := LBtnSave;
  LSaveLbl.StyledSettings := [];
  LSaveLbl.Align := TAlignLayout.Client;
  LSaveLbl.Text := '保存并启用任务';
  LSaveLbl.TextSettings.Font.Size := 12;
  LSaveLbl.TextSettings.Font.Style := [TFontStyle.fsBold];
  LSaveLbl.TextSettings.FontColor := TAlphaColors.White;
  LSaveLbl.TextSettings.HorzAlign := TTextAlign.Center;
  LSaveLbl.TextSettings.VertAlign := TTextAlign.Center;
  LSaveLbl.HitTest := False;

  FTaskList := THbVirtualList.Create(Self);
  FTaskList.Parent := FRootBg;
  FTaskList.Align := TAlignLayout.Client;
  FTaskList.Density := ldComfort;
  FTaskList.OnSelectionChange := HandleTaskSelectionChange;
end;

procedure TNativeSyncTasksDialog.UpdateBreadcrumb(const ATaskName: string);
begin
  if Trim(ATaskName) = '' then
    FBreadcrumb.SetSegments([
      THbBreadcrumbSegment.Create('root', '全能同步'),
      THbBreadcrumbSegment.Create('tasks', '直连自动任务')
    ])
  else
    FBreadcrumb.SetSegments([
      THbBreadcrumbSegment.Create('root', '全能同步'),
      THbBreadcrumbSegment.Create('tasks', '直连自动任务'),
      THbBreadcrumbSegment.Create('sel', ATaskName)
    ]);
end;

procedure TNativeSyncTasksDialog.SetStatusMessage(const AText: string; ATone: THbBadgeTone);
begin
  FBottomStrip.UpdateItemCaption('status', AText);
  FBottomStrip.UpdateItemTone('status', ATone);
end;

procedure TNativeSyncTasksDialog.RefreshList;
var
  LTasks: TArray<TDsNativeSyncTaskDef>;
  LTask: TDsNativeSyncTaskDef;
  LTrackLabel, LStateText, LSub1, LSub2: string;
  LTone: THbBadgeTone;
begin
  if FScheduler = nil then
    SetLength(LTasks, 0)
  else
    LTasks := FScheduler.SnapshotTasks;

  FTaskList.BeginReplaceItems;
  try
    for LTask in LTasks do
    begin
      if LTask.Track = retNativeWanDirect then
        LTrackLabel := '广域网双向'
      else
        LTrackLabel := '局域网直连';
      if LTask.Enabled then
      begin
        LStateText := '运行中';
        LTone := btSuccess;
      end
      else
      begin
        LStateText := '已暂停';
        LTone := btWarning;
      end;
      LSub1 := Format('%s · 目录：%s · 周期 %d 秒', [LTrackLabel, LTask.LocalFolder, LTask.IntervalSec]);
      LSub2 := Format('最近结果：%s（拉取 %d / 推送 %d / 延后 %d / 冲突 %d）',
        [LTask.LastSummaryZh, LTask.LastPulledCount, LTask.LastCommittedCount,
         LTask.LastDeferredHotCount, LTask.LastConflictCount]);
      FTaskList.AddItem(LTask.TaskId, RemoteTrackName(LTask.Track), LTrackLabel,
        LTask.Name, LSub1, LSub2, LTone, LStateText, nil);
    end;
  finally
    FTaskList.EndReplaceItems;
  end;

  if FScheduler = nil then
  begin
    FTaskList.DataState := THbDataState.CreateEmptyRecords('tasks');
    FBottomStrip.UpdateItemCaption('count', '0 个任务');
  end
  else if Length(LTasks) = 0 then
  begin
    FTaskList.DataState := THbDataState.CreateVerifiedEmpty('tasks', '暂无自动任务，点击右上角新增');
    FBottomStrip.UpdateItemCaption('count', '0 个任务');
  end
  else
  begin
    FTaskList.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(Length(LTasks)), 'tasks');
    FBottomStrip.UpdateItemCaption('count', Format('%d 个任务', [Length(LTasks)]));
  end;
end;

function TNativeSyncTasksDialog.SelectedTask(out ATask: TDsNativeSyncTaskDef): Boolean;
var
  LIds: TArray<string>;
begin
  Result := False;
  ATask := Default(TDsNativeSyncTaskDef);
  if FScheduler = nil then Exit;
  LIds := FTaskList.SelectedIds;
  if Length(LIds) > 0 then
    FSelectedTaskId := LIds[0];
  if FSelectedTaskId <> '' then
    Result := FScheduler.GetTaskById(FSelectedTaskId, ATask);
end;

procedure TNativeSyncTasksDialog.OpenAddPanel(AWanMode: Boolean);
begin
  FAddModeWan := AWanMode;
  FRiskBar.Visible := False;
  FEditorPanel.Visible := True;
  if AWanMode then
  begin
    FEdtName.TextPrompt := '广域网双向任务名';
    FEdtTarget.TextPrompt := '输入已配对设备的 32 位编号（十六进制）';
  end
  else
  begin
    FEdtName.TextPrompt := '局域网直连任务名';
    FEdtTarget.TextPrompt := '输入 DSLAN1:... 配对票据或 IP:端口#密钥';
  end;
end;

procedure TNativeSyncTasksDialog.OpenRemoveGate;
var
  LTask: TDsNativeSyncTaskDef;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
begin
  if not SelectedTask(LTask) then
  begin
    SetStatusMessage('请先在列表中选中一个要移除的任务。', btWarning);
    Exit;
  end;
  FPendingRemoveTaskId := LTask.TaskId;
  LGuard := THbValidityGuard.Create('native-tasks', 1, LTask.TaskId, 1,
    TEhaiUtc.FromUnixMs((DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 300) * 1000));
  LReq := THbCommitmentRequest.Create(
    'remove_native_sync_task',
    '移除自动同步任务：' + LTask.Name,
    '仅移除定时调度记录，不会删除电脑上的任何本地文件或冲突副本。',
    hrlHigh,
    hcrReasonRequired,
    LGuard,
    '高风险操作：请填写移除理由后再确认。',
    2);
  LReq.ConfirmButtonCaption := '确认移除';
  LReq.CancelButtonCaption := '取消';
  FRiskBar.Configure(LReq);
  FRiskBar.SetLiveContext('native-tasks', 1, LTask.TaskId, 1);
  FEditorPanel.Visible := False;
  FRiskBar.Visible := True;
end;

procedure TNativeSyncTasksDialog.HandleTopStripClick(Sender: TObject; const AItemId: string);
var
  LTask: TDsNativeSyncTaskDef;
  LMsg: string;
begin
  if AItemId = 'add_lan' then
    OpenAddPanel(False)
  else if AItemId = 'add_wan' then
    OpenAddPanel(True)
  else if AItemId = 'run_now' then
  begin
    if not SelectedTask(LTask) then
    begin
      SetStatusMessage('请先选中一个任务再立即同步。', btWarning);
      Exit;
    end;
    if (FScheduler <> nil) and FScheduler.RunTaskNow(LTask.TaskId, LMsg) then
      SetStatusMessage(LMsg, btSuccess)
    else
      SetStatusMessage(LMsg, btWarning);
    RefreshList;
  end
  else if AItemId = 'toggle' then
  begin
    if not SelectedTask(LTask) then
    begin
      SetStatusMessage('请先选中一个任务再切换暂停或恢复。', btWarning);
      Exit;
    end;
    if (FScheduler <> nil) and FScheduler.SetTaskEnabled(LTask.TaskId, not LTask.Enabled, LMsg) then
      SetStatusMessage(IfThen(not LTask.Enabled, '任务已恢复调度。', '任务已暂停调度。'), btSuccess)
    else
      SetStatusMessage(LMsg, btWarning);
    RefreshList;
  end
  else if AItemId = 'remove' then
    OpenRemoveGate;
end;

procedure TNativeSyncTasksDialog.HandleBreadcrumbClick(Sender: TObject; AIndex: Integer;
  const ASegment: THbBreadcrumbSegment);
begin
  if (AIndex <= 1) then
  begin
    FEditorPanel.Visible := False;
    FRiskBar.Visible := False;
    UpdateBreadcrumb('');
  end;
end;

procedure TNativeSyncTasksDialog.HandleTaskSelectionChange(Sender: TObject;
  const ASelectedIds: TArray<string>);
var
  LTask: TDsNativeSyncTaskDef;
begin
  if (Length(ASelectedIds) > 0) and (FScheduler <> nil) and
     FScheduler.GetTaskById(ASelectedIds[0], LTask) then
  begin
    FSelectedTaskId := LTask.TaskId;
    UpdateBreadcrumb(LTask.Name);
  end
  else
  begin
    FSelectedTaskId := '';
    UpdateBreadcrumb('');
  end;
end;

procedure TNativeSyncTasksDialog.HandleSaveTaskClick(Sender: TObject);
var
  LTask: TDsNativeSyncTaskDef;
  LTicket: TDsNativePairingTicket;
  LErr, LPlainSecret: string;
begin
  if FScheduler = nil then Exit;
  LTask := Default(TDsNativeSyncTaskDef);
  LTask.Name := Trim(FEdtName.Text);
  LTask.LocalFolder := Trim(FEdtFolder.Text);
  LTask.IntervalSec := StrToIntDef(Trim(FEdtInterval.Text), DS_DEFAULT_TASK_INTERVAL_SEC);
  if LTask.IntervalSec < 5 then LTask.IntervalSec := 5;
  LTask.Enabled := True;
  LPlainSecret := '';
  if FAddModeWan then
  begin
    LTask.Track := retNativeWanDirect;
    LTask.PeerDeviceIdHex := LowerCase(Trim(FEdtTarget.Text));
    LTask.TaskId := 'wan-' + Copy(LTask.PeerDeviceIdHex, 1, 12);
    if LTask.Name = '' then LTask.Name := '广域网双向同步 ' + Copy(LTask.PeerDeviceIdHex, 1, 8);
  end
  else
  begin
    if not TDsNativePairingTicket.TryDecodeTicket(Trim(FEdtTarget.Text), LTicket, LErr) then
    begin
      SetStatusMessage(LErr, btDanger);
      Exit;
    end;
    LTask.Track := retNativeLanDirect;
    LTask.LanHost := LTicket.Host;
    LTask.LanPort := LTicket.Port;
    LPlainSecret := LTicket.PairingSecret;
    LTask.TaskId := Format('lan-%s-%d', [LowerCase(LTicket.Host), LTicket.Port]);
    if LTask.Name = '' then LTask.Name := Format('局域网直连 %s:%d', [LTicket.Host, LTicket.Port]);
  end;
  if FScheduler.AddOrUpdateTask(LTask, LErr, LPlainSecret) then
  begin
    FEditorPanel.Visible := False;
    FEdtTarget.Text := '';
    SetStatusMessage('任务已加密保存并加入后台定时队列。', btSuccess);
    RefreshList;
  end
  else
    SetStatusMessage(LErr, btDanger);
end;

procedure TNativeSyncTasksDialog.HandleRiskVerdict(Sender: TObject;
  const AVerdict: TGateVerdict; const AReasonText: string);
begin
  if not AVerdict.IsApproved then
  begin
    if SameText(AVerdict.Reason, 'COMMITMENT_CANCELLED') then
    begin
      FRiskBar.Visible := False;
      FPendingRemoveTaskId := '';
      SetStatusMessage('已取消移除任务。', btNeutral);
    end
    else
      SetStatusMessage('未执行移除：' + AVerdict.Reason, btWarning);
    Exit;
  end;
  if (FScheduler <> nil) and (FPendingRemoveTaskId <> '') and
     FScheduler.RemoveTask(FPendingRemoveTaskId) then
  begin
    SetStatusMessage('已移除自动同步任务（理由：' + Trim(AReasonText) + '）。', btSuccess);
    FSelectedTaskId := '';
    UpdateBreadcrumb('');
  end
  else
    SetStatusMessage('未能找到待移除的任务。', btWarning);
  FPendingRemoveTaskId := '';
  FRiskBar.Visible := False;
  RefreshList;
end;

end.
