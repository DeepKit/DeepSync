unit uScreenShareForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Memo, FMX.Memo.Types, FMX.ScrollBox,
  uAppTheme, uScreenCapture, uAudioCapture, uSyncthingModels, uSyncthingAPI,
  uSyncScreenShare, uSyncthingRelay, uScreenShareToolbarForm, uAgentSupervisor,
  uScreenViewerForm;

type
  TScreenShareFormLogEvent = procedure(Sender: TObject; const Msg: string) of object;

  TScreenShareForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    LblTitle: TLabel;
    LayoutStatus: TLayout;
    LblStatus: TLabel;
    BtnStartStop: TRectangle;
    LblBtnStartStop: TLabel;
    LayoutSettings: TLayout;
    LblFrameRate: TLabel;
    TrackFrameRate: TTrackBar;
    LblFrameRateValue: TLabel;
    LblQuality: TLabel;
    TrackQuality: TTrackBar;
    LblQualityValue: TLabel;
    LblCaptureSource: TLabel;
    ComboSource: TComboBox;
    BtnRefreshSource: TRectangle;
    LblBtnRefresh: TLabel;
    ChkAudio: TCheckBox;
    LblDeviceListTitle: TLabel;
    ListDevices: TListBox;
    LayoutViewSection: TLayout;
    LblViewTitle: TLabel;
    LayoutViewControls: TLayout;
    EditHostIP: TEdit;
    BtnConnect: TRectangle;
    LblBtnConnect: TLabel;
    LayoutLog: TLayout;
    LblLogTitle: TLabel;
    MemoLog: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure BtnStartStopClick(Sender: TObject);
    procedure BtnConnectClick(Sender: TObject);
    procedure TrackFrameRateChange(Sender: TObject);
    procedure TrackQualityChange(Sender: TObject);
    procedure ComboSourceChange(Sender: TObject);
    procedure BtnRefreshSourceClick(Sender: TObject);
  private
    FSyncthingAPI: TSyncthingAPI;
    FScreenShare: TSyncScreenShare;
    FDeviceCheckBoxes: TDictionary<string, TCheckBox>;
    FConnectedDevices: TArray<TDeviceConnectionInfo>;
    FIsSharing: Boolean;
    FBroadcastViaAgent: Boolean;
    FCaptureSources: TList<TPair<string, NativeInt>>;  // Name -> Handle/Index
    FToolbar: TScreenShareToolbarForm;
    FAgentSupervisor: TOmniAgentSupervisor;
    FAgentStatusTimer: TTimer;
    FLastScreenAgentEventSequence: Int64;
    FApplyingScreenAgentState: Boolean;
    FViewerForms: TList<TScreenViewerForm>;
    FOnExternalLog: TScreenShareFormLogEvent;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure RefreshCaptureSources;
    procedure RefreshConnectedDevices;
    procedure LoadDevices(ADevices: TObjectList<TSTDevice>);
    procedure LoadConnectedDevices;
    procedure UpdateBroadcastCapabilityUI;
    procedure UpdateStatus;
    procedure AddLog(const Msg: string);
    procedure HandleScreenShareLog(Sender: TObject; const Msg: string);
    procedure HandleScreenShareState(Sender: TObject; Connected: Boolean);
    procedure HandleScreenShareStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
    procedure OnDeviceCheckChange(Sender: TObject);
    function HasWebRTCSignalingConfigured: Boolean;
    function GetLocalDeviceID: string;
    function GetSelectedDeviceIDs: TArray<string>;
    function GetSelectedDeviceID: string;
    function GetDeviceDisplayName(const ADeviceID: string): string;
    function TryGetConnectedDeviceInfo(const ADeviceID: string; out AInfo: TDeviceConnectionInfo): Boolean;
    function CanUseScreenAgentBroadcast: Boolean;
    function BuildScreenBroadcastSettings: TOmniScreenBroadcastSettings;
    function StartBroadcastViaScreenAgent: Boolean;
    function StopBroadcastViaScreenAgent: Boolean;
    function SyncBroadcastSettingsToScreenAgent(ALogFailures: Boolean): Boolean;
    function PollScreenAgentEvents: Boolean;
    procedure ApplyScreenAgentStatusToControls(
      const AStatus: TOmniScreenBroadcastStatus);
    procedure RefreshFromScreenAgentStatus;
    procedure HandleAgentStatusTimer(Sender: TObject);
    procedure HandleScreenAgentUnavailable;
    procedure EnsureToolbar;
    procedure HandleToolbarStopRequested(Sender: TObject);
    procedure HandleToolbarCursorChanged(Sender: TObject; Enabled: Boolean);
    function HasEquivalentSyncthingAPI(AAPI: TSyncthingAPI): Boolean;
    function EnsureSyncthingAPIConnected(ALogFailures: Boolean): Boolean;
    procedure ReplaceSyncthingAPI(AAPI: TSyncthingAPI);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure RegisterViewerForm(AViewerForm: TScreenViewerForm);
    function HasSyncthingAPIConfigured: Boolean;
    function GetConfiguredSyncthingBaseURL: string;
  public
    procedure SetAgentSupervisor(ASupervisor: TOmniAgentSupervisor);
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    procedure RefreshDeviceList(ADevices: TObjectList<TSTDevice>);
    procedure SelectTargetDevice(const ADeviceID: string);
    property IsSharing: Boolean read FIsSharing;
    property OnExternalLog: TScreenShareFormLogEvent read FOnExternalLog write FOnExternalLog;
  end;

var
  ScreenShareForm: TScreenShareForm;

implementation

{$R *.fmx}

uses
  DeepBase.i18n, DeepBase.Config;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const AArgs: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), AArgs);
end;

procedure TScreenShareForm.FormCreate(Sender: TObject);
begin
  FDeviceCheckBoxes := TDictionary<string, TCheckBox>.Create;
  FCaptureSources := TList<TPair<string, NativeInt>>.Create;
  FSyncthingAPI := nil;
  FScreenShare := nil;
  FToolbar := nil;
  FIsSharing := False;
  FBroadcastViaAgent := False;
  FAgentSupervisor := nil;
  FLastScreenAgentEventSequence := 0;
  FViewerForms := TList<TScreenViewerForm>.Create;
  FAgentStatusTimer := TTimer.Create(Self);
  FAgentStatusTimer.Enabled := False;
  FAgentStatusTimer.Interval := 1000;
  FAgentStatusTimer.OnTimer := HandleAgentStatusTimer;
  
  ApplyTheme;
  InitializeUI;
  UpdateBroadcastCapabilityUI;
  
  // 延迟加载捕获源，避免阻塞UI
  if TScreenCapture.IsSupported then
    TThread.ForceQueue(nil,
      procedure
      begin
        RefreshCaptureSources;
      end)
  else
    RefreshCaptureSources;
end;

procedure TScreenShareForm.FormDestroy(Sender: TObject);
var
  ViewerForm: TScreenViewerForm;
begin
  if Assigned(FViewerForms) then
    for ViewerForm in FViewerForms do
      if Assigned(ViewerForm) then
      begin
        ViewerForm.OnExternalLog := nil;
        ViewerForm.RemoveFreeNotification(Self);
      end;

  if FBroadcastViaAgent then
    StopBroadcastViaScreenAgent;

  if Assigned(FAgentStatusTimer) then
  begin
    FAgentStatusTimer.Enabled := False;
    FAgentStatusTimer.OnTimer := nil;
  end;

  if Assigned(FScreenShare) then
  begin
    FScreenShare.OnLog := nil;
    FScreenShare.OnState := nil;
    FScreenShare.OnStats := nil;
    FScreenShare.Stop;
    FreeAndNil(FScreenShare);
  end;

  if Assigned(FSyncthingAPI) then
  begin
    FSyncthingAPI.OnEvent := nil;
    FSyncthingAPI.OnError := nil;
    FreeAndNil(FSyncthingAPI);
  end;

  FreeAndNil(FAgentStatusTimer);
  if Assigned(FToolbar) then
    FreeAndNil(FToolbar);
  FreeAndNil(FCaptureSources);
  FreeAndNil(FDeviceCheckBoxes);
  FreeAndNil(FViewerForms);
end;

procedure TScreenShareForm.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited;
  if (Operation = TOperation.opRemove) and Assigned(FViewerForms) and
     (AComponent is TScreenViewerForm) then
    FViewerForms.Remove(TScreenViewerForm(AComponent));
end;

procedure TScreenShareForm.RegisterViewerForm(AViewerForm: TScreenViewerForm);
begin
  if not Assigned(AViewerForm) then
    Exit;

  if Assigned(FViewerForms) and (FViewerForms.IndexOf(AViewerForm) < 0) then
  begin
    FViewerForms.Add(AViewerForm);
    AViewerForm.FreeNotification(Self);
  end;
  AViewerForm.OnExternalLog := HandleScreenShareLog;
end;

procedure TScreenShareForm.SetAgentSupervisor(ASupervisor: TOmniAgentSupervisor);
begin
  FAgentSupervisor := ASupervisor;
  RefreshFromScreenAgentStatus;
end;

procedure TScreenShareForm.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  ReplaceSyncthingAPI(AAPI);
  if Assigned(AAPI) and AAPI.Connected then
    RefreshConnectedDevices;
end;

function TScreenShareForm.HasEquivalentSyncthingAPI(AAPI: TSyncthingAPI): Boolean;
begin
  Result := Assigned(FSyncthingAPI) and Assigned(AAPI) and
    SameText(FSyncthingAPI.BaseURL, AAPI.BaseURL) and
    (FSyncthingAPI.ApiKey = AAPI.ApiKey) and
    SameText(FSyncthingAPI.ConfigPath, AAPI.ConfigPath) and
    (FSyncthingAPI.MaxRetries = AAPI.MaxRetries) and
    (FSyncthingAPI.RetryDelayMs = AAPI.RetryDelayMs);
end;

function TScreenShareForm.EnsureSyncthingAPIConnected(
  ALogFailures: Boolean): Boolean;
begin
  Result := False;
  if not Assigned(FSyncthingAPI) then
    Exit;

  try
    if FSyncthingAPI.Connected and FSyncthingAPI.IsRunning then
      Exit(True);

    if FSyncthingAPI.Connected then
      FSyncthingAPI.Disconnect;

    if Trim(FSyncthingAPI.ApiKey) = '' then
      FSyncthingAPI.LoadApiKey;

    Result := FSyncthingAPI.Connect;
    if not Result and ALogFailures then
      AddLog(TFmt('ScreenShare.GetDeviceAddressFailedFmt', [FSyncthingAPI.LastError]));
  except
    on E: Exception do
    begin
      if ALogFailures then
        AddLog(TFmt('ScreenShare.GetDeviceAddressFailedFmt', [E.Message]));
      Result := False;
    end;
  end;
end;

procedure TScreenShareForm.ReplaceSyncthingAPI(AAPI: TSyncthingAPI);
begin
  if HasEquivalentSyncthingAPI(AAPI) then
    Exit;

  if Assigned(FScreenShare) and not FBroadcastViaAgent then
    Exit;

  FreeAndNil(FSyncthingAPI);
  if not Assigned(AAPI) then
    Exit;

  FSyncthingAPI := TSyncthingAPI.Create(AAPI.BaseURL, AAPI.ApiKey);
  FSyncthingAPI.ConfigPath := AAPI.ConfigPath;
  FSyncthingAPI.MaxRetries := AAPI.MaxRetries;
  FSyncthingAPI.RetryDelayMs := AAPI.RetryDelayMs;
  FSyncthingAPI.AutoStartEventListener := False;
end;

function TScreenShareForm.HasSyncthingAPIConfigured: Boolean;
begin
  Result := Assigned(FSyncthingAPI);
end;

function TScreenShareForm.GetConfiguredSyncthingBaseURL: string;
begin
  if Assigned(FSyncthingAPI) then
    Result := FSyncthingAPI.BaseURL
  else
    Result := '';
end;

procedure TScreenShareForm.RefreshConnectedDevices;
var
  Locator: TSyncthingDeviceLocator;
begin
  if not Assigned(FSyncthingAPI) then
    Exit;
  if not EnsureSyncthingAPIConnected(False) then
  begin
    SetLength(FConnectedDevices, 0);
    Exit;
  end;
  
  Locator := TSyncthingDeviceLocator.Create(FSyncthingAPI);
  try
    FConnectedDevices := Locator.GetConnectedDevices;
    AddLog(TFmt('ScreenShare.DevicesRefreshed', [Length(FConnectedDevices)]));
  finally
    Locator.Free;
  end;
end;

procedure TScreenShareForm.LoadConnectedDevices;
var
  I: Integer;
  Item: TListBoxItem;
  CheckBox: TCheckBox;
  Info: TDeviceConnectionInfo;
begin
  ListDevices.Clear;
  FDeviceCheckBoxes.Clear;
  
  for I := 0 to High(FConnectedDevices) do
  begin
    Info := FConnectedDevices[I];
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Parent := ListDevices;
    Item.Height := 44;
    Item.TagString := Info.DeviceID;
    Item.Text := '';
    
    CheckBox := TCheckBox.Create(Item);
    CheckBox.Parent := Item;
    CheckBox.Align := TAlignLayout.Client;
    CheckBox.TagString := Info.DeviceID;
    CheckBox.IsChecked := False;
    CheckBox.OnChange := OnDeviceCheckChange;
    CheckBox.StyledSettings := [];
    CheckBox.TextSettings.FontColor := TAppTheme.TextPrimary;
    
    CheckBox.Text := GetScreenShareDeviceDisplayText(Info, HasWebRTCSignalingConfigured);
    
    FDeviceCheckBoxes.Add(Info.DeviceID, CheckBox);
  end;
  
  if Length(FConnectedDevices) = 0 then
    AddLog(T('ScreenShare.NoOnlineDevices'));
end;

procedure TScreenShareForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.BgMain;
  
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  
  LblStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 开始/停止按钮
  BtnStartStop.Fill.Color := TAppTheme.Primary;
  BtnStartStop.XRadius := 8;
  BtnStartStop.YRadius := 8;
  LblBtnStartStop.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 设置项标签
  LblFrameRate.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblFrameRateValue.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblQuality.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblQualityValue.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 设备列表标题
  LblDeviceListTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 旧的观看区已废弃，保留控件但隐藏
  LayoutViewSection.Visible := False;
  
  // 日志区域
  LblLogTitle.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TScreenShareForm.InitializeUI;
begin
  Caption := T('ScreenShare.Title');
  LblTitle.Text := '🖥 ' + T('ScreenShare.Title');
  LblBtnStartStop.Text := T('ScreenShare.StartShare');
  LblStatus.Text := T('ScreenShare.StatusIdle');
  LblCaptureSource.Text := T('ScreenShare.CaptureSource') + ':';
  LblBtnRefresh.Text := T('Buttons.Refresh');
  LblFrameRate.Text := T('ScreenShare.FrameRate') + ':';
  LblQuality.Text := T('ScreenShare.Quality') + ':';
  ChkAudio.Text := T('ScreenShare.IncludeAudio');
  LblDeviceListTitle.Text := T('ScreenShare.DeviceList');
  LblLogTitle.Text := T('ScreenShare.LogTitle');
  TrackFrameRate.Value := 15;
  TrackQuality.Value := 60;
  LblFrameRateValue.Text := TFmt('ScreenShare.FrameRateValueFmt', [Round(TrackFrameRate.Value)]);
  LblQualityValue.Text := TFmt('ScreenShare.QualityValueFmt', [Round(TrackQuality.Value)]);
  // 刷新按钮样式
  BtnRefreshSource.Fill.Color := TAppTheme.BgInput;
  BtnRefreshSource.Stroke.Color := TAppTheme.Border;
  BtnRefreshSource.XRadius := 6;
  BtnRefreshSource.YRadius := 6;
  LblBtnRefresh.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 捕获源标签
  LblCaptureSource.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 音频复选框
  ChkAudio.TextSettings.FontColor := TAppTheme.TextSecondary;

  LayoutViewSection.Visible := False;
  LayoutViewSection.Height := 0;
end;

procedure TScreenShareForm.RefreshCaptureSources;
var
  Capture: TScreenCapture;
  Monitors: TArray<TMonitorInfo>;
  Windows: TArray<TWindowInfo>;
  I: Integer;
begin
  ComboSource.Clear;
  FCaptureSources.Clear;

  if not TScreenCapture.IsSupported then
  begin
    ComboSource.Items.Add(T('ScreenShare.ScreenCaptureUnsupported'));
    ComboSource.ItemIndex := 0;
    AddLog(T('ScreenShare.ScreenCaptureUnsupported'));
    Exit;
  end;
  
  Capture := TScreenCapture.Create;
  try
    // 添加全屏选项
    ComboSource.Items.Add(T('ScreenShare.AllScreens'));
    FCaptureSources.Add(TPair<string, NativeInt>.Create('fullscreen', 0));
    
    // 添加显示器
    Monitors := Capture.GetMonitors;
    for I := 0 to High(Monitors) do
    begin
      ComboSource.Items.Add(Monitors[I].Name);
      FCaptureSources.Add(TPair<string, NativeInt>.Create('monitor', I));
    end;
    
    // 添加窗口
    Windows := Capture.GetWindows;
    for I := 0 to High(Windows) do
    begin
      ComboSource.Items.Add(Windows[I].Title);
      FCaptureSources.Add(TPair<string, NativeInt>.Create('window', Windows[I].Handle));
    end;
  finally
    Capture.Free;
  end;
  
  if ComboSource.Items.Count > 0 then
    ComboSource.ItemIndex := 0;
    
  AddLog(TFmt('ScreenShare.SourcesRefreshed', [Length(Monitors), Length(Windows)]));
  RefreshFromScreenAgentStatus;
end;

procedure TScreenShareForm.ComboSourceChange(Sender: TObject);
var
  Idx: Integer;
  SourceType: string;
  SourceVal: NativeInt;
begin
  if FApplyingScreenAgentState then
    Exit;

  Idx := ComboSource.ItemIndex;
  if (Idx < 0) or (Idx >= FCaptureSources.Count) then Exit;
  
  SourceType := FCaptureSources[Idx].Key;
  SourceVal := FCaptureSources[Idx].Value;
  AddLog(T('ScreenShare.SourceSwitched') + ': ' + ComboSource.Items[Idx]);

  // Apply capture source immediately when broadcasting
  if FIsSharing and Assigned(FScreenShare) then
  begin
    if SourceType = 'fullscreen' then
      FScreenShare.SetCaptureSource(cstFullScreen, 0)
    else if SourceType = 'monitor' then
      FScreenShare.SetCaptureSource(cstMonitor, SourceVal)
    else if SourceType = 'window' then
      FScreenShare.SetCaptureSource(cstWindow, SourceVal);
  end;

  if FIsSharing and FBroadcastViaAgent then
    SyncBroadcastSettingsToScreenAgent(True);
end;

procedure TScreenShareForm.BtnRefreshSourceClick(Sender: TObject);
begin
  RefreshCaptureSources;
end;

procedure TScreenShareForm.UpdateBroadcastCapabilityUI;
var
  CaptureSupported: Boolean;
  AudioSupported: Boolean;
begin
  CaptureSupported := TScreenCapture.IsSupported;
  AudioSupported := TAudioCapture.IsSupported;

  BtnStartStop.Enabled := CaptureSupported;
  BtnStartStop.Opacity := 1.0;
  if not CaptureSupported then
    BtnStartStop.Opacity := 0.55;

  ComboSource.Enabled := CaptureSupported;
  ComboSource.Opacity := 1.0;
  if not CaptureSupported then
    ComboSource.Opacity := 0.6;

  BtnRefreshSource.Enabled := CaptureSupported;
  BtnRefreshSource.Opacity := 1.0;
  if not CaptureSupported then
    BtnRefreshSource.Opacity := 0.55;

  TrackFrameRate.Enabled := CaptureSupported;
  TrackQuality.Enabled := CaptureSupported;

  if not AudioSupported then
    ChkAudio.IsChecked := False;
  ChkAudio.Enabled := CaptureSupported and AudioSupported;
end;

procedure TScreenShareForm.UpdateStatus;
begin
  if not TScreenCapture.IsSupported then
  begin
    LblStatus.Text := T('ScreenShare.ScreenCaptureUnsupported');
    LblStatus.TextSettings.FontColor := TAppTheme.Warning;
    LblBtnStartStop.Text := T('ScreenShare.StartShare');
    BtnStartStop.Fill.Color := TAppTheme.BgInput;
    if Assigned(FToolbar) then
    begin
      FToolbar.UpdateShareState(False);
      FToolbar.Hide;
    end;
    Exit;
  end;

  if FIsSharing then
  begin
    LblStatus.Text := TFmt('ScreenShare.StatusSharingPortFmt', [9528]);
    LblStatus.TextSettings.FontColor := TAppTheme.Success;
    LblBtnStartStop.Text := T('ScreenShare.StopShare');
    BtnStartStop.Fill.Color := $FFF44336;
    if Assigned(FToolbar) then
    begin
      FToolbar.UpdateShareState(True);
    end;
  end
  else
  begin
    LblStatus.Text := T('ScreenShare.StatusIdle');
    LblStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblBtnStartStop.Text := T('ScreenShare.StartShare');
    BtnStartStop.Fill.Color := TAppTheme.Primary;
    if Assigned(FToolbar) then
    begin
      FToolbar.UpdateShareState(False);
      FToolbar.Hide;
    end;
  end;
end;

procedure TScreenShareForm.AddLog(const Msg: string);
var
  Line: string;
begin
  Line := FormatDateTime('hh:nn:ss', Now) + ' ' + Msg;
  MemoLog.Lines.Add(Line);
  MemoLog.GoToTextEnd;
  if Assigned(FOnExternalLog) then
    FOnExternalLog(Self, Msg);
end;

procedure TScreenShareForm.HandleScreenShareLog(Sender: TObject; const Msg: string);
begin
  AddLog(Msg);
end;

procedure TScreenShareForm.HandleScreenShareState(Sender: TObject; Connected: Boolean);
begin
  if Connected then
    AddLog(T('ScreenShare.StatusConnected'))
  else
    AddLog(T('ScreenShare.StatusDisconnected'));
  UpdateStatus;
end;

procedure TScreenShareForm.HandleScreenShareStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
begin
  if FIsSharing then
  begin
    LblStatus.Text := TFmt('ScreenShare.StatusSharingFmt', [FPS, Bitrate]);
    if Assigned(FToolbar) then
      FToolbar.UpdateStats(FPS, Bitrate);
  end
  else
    LblStatus.Text := TFmt('ScreenShare.StatusViewingFmt', [FPS, Bitrate]);
end;

procedure TScreenShareForm.LoadDevices(ADevices: TObjectList<TSTDevice>);
var
  Device: TSTDevice;
  Item: TListBoxItem;
  CheckBox: TCheckBox;
  DeviceName: string;
  StatusText: string;
begin
  ListDevices.Clear;
  FDeviceCheckBoxes.Clear;
  
  if ADevices = nil then Exit;
  
  for Device in ADevices do
  begin
    if SameText(Device.DeviceID, GetLocalDeviceID) then
      Continue;

    Item := TListBoxItem.Create(ListDevices);
    Item.Parent := ListDevices;
    Item.Height := 44;
    Item.TagString := Device.DeviceID;
    Item.Text := '';
    
    CheckBox := TCheckBox.Create(Item);
    CheckBox.Parent := Item;
    CheckBox.Align := TAlignLayout.Client;
    CheckBox.Text := Device.Name;
    CheckBox.TagString := Device.DeviceID;
    CheckBox.IsChecked := False;
    CheckBox.OnChange := OnDeviceCheckChange;
    CheckBox.StyledSettings := [];
    CheckBox.TextSettings.FontColor := TAppTheme.TextPrimary;

    if Trim(Device.Name) <> '' then
      DeviceName := Device.Name
    else
      DeviceName := Copy(Device.DeviceID, 1, 12) + '...';
    if Device.Connected then
      StatusText := Tr('Main.UI.DeviceOnline', 'Online')
    else
      StatusText := Tr('Main.UI.DeviceOffline', 'Offline');
    CheckBox.Text := DeviceName + '  [' + StatusText + ']';
    CheckBox.Hint := Device.DeviceID;
    CheckBox.ShowHint := True;
    
    FDeviceCheckBoxes.Add(Device.DeviceID, CheckBox);
  end;
end;

procedure TScreenShareForm.RefreshDeviceList(ADevices: TObjectList<TSTDevice>);
begin
  LoadDevices(ADevices);
end;

procedure TScreenShareForm.SelectTargetDevice(const ADeviceID: string);
var
  Pair: TPair<string, TCheckBox>;
  TargetCheckBox: TCheckBox;
begin
  if ADeviceID = '' then
    Exit;

  TargetCheckBox := nil;
  for Pair in FDeviceCheckBoxes do
  begin
    Pair.Value.IsChecked := SameText(Pair.Key, ADeviceID);
    if Pair.Value.IsChecked then
      TargetCheckBox := Pair.Value;
  end;

  if Assigned(TargetCheckBox) then
    ListDevices.ItemIndex := TargetCheckBox.Parent.Index
  else
    ListDevices.ItemIndex := -1;
end;

procedure TScreenShareForm.OnDeviceCheckChange(Sender: TObject);
begin
  if not (Sender is TCheckBox) then
    Exit;
end;

function TScreenShareForm.HasWebRTCSignalingConfigured: Boolean;
begin
  Result := Trim(GetConfig('WebRTC.SignalingServerURL', '')) <> '';
end;

function TScreenShareForm.GetLocalDeviceID: string;
begin
  Result := '';
  if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
    Result := Trim(FSyncthingAPI.SystemStatus.MyID);
end;

function TScreenShareForm.GetSelectedDeviceIDs: TArray<string>;
var
  Pair: TPair<string, TCheckBox>;
  Count: Integer;
begin
  Count := 0;
  SetLength(Result, FDeviceCheckBoxes.Count);
  for Pair in FDeviceCheckBoxes do
    if Pair.Value.IsChecked then
    begin
      Result[Count] := Pair.Key;
      Inc(Count);
    end;
  SetLength(Result, Count);
end;

function TScreenShareForm.GetSelectedDeviceID: string;
var
  SelectedDeviceIDs: TArray<string>;
begin
  SelectedDeviceIDs := GetSelectedDeviceIDs;
  if Length(SelectedDeviceIDs) > 0 then
    Result := SelectedDeviceIDs[0]
  else
    Result := '';
end;

function TScreenShareForm.GetDeviceDisplayName(const ADeviceID: string): string;
var
  Pair: TPair<string, TCheckBox>;
begin
  Result := ADeviceID;
  for Pair in FDeviceCheckBoxes do
  begin
    if SameText(Pair.Key, ADeviceID) then
    begin
      Result := Pair.Value.Text;
      Exit;
    end;
  end;
end;

function TScreenShareForm.TryGetConnectedDeviceInfo(const ADeviceID: string;
  out AInfo: TDeviceConnectionInfo): Boolean;
var
  Info: TDeviceConnectionInfo;
begin
  for Info in FConnectedDevices do
  begin
    if SameText(Info.DeviceID, ADeviceID) then
    begin
      AInfo := Info;
      Exit(True);
    end;
  end;

  AInfo.DeviceID := '';
  AInfo.DeviceName := '';
  AInfo.Address := '';
  AInfo.Connected := False;
  AInfo.IsRelay := False;
  AInfo.Paused := False;
  Result := False;
end;

function TScreenShareForm.CanUseScreenAgentBroadcast: Boolean;
begin
  Result := Assigned(FAgentSupervisor);
end;

function TScreenShareForm.BuildScreenBroadcastSettings: TOmniScreenBroadcastSettings;
var
  Idx: Integer;
begin
  Result := Default(TOmniScreenBroadcastSettings);
  Result.Port := 9528;
  Result.FrameRate := Round(TrackFrameRate.Value);
  Result.JPEGQuality := Round(TrackQuality.Value);
  Result.AudioEnabled := ChkAudio.IsChecked;
  Result.CursorEnabled := not Assigned(FToolbar) or FToolbar.CursorEnabled;
  Result.CaptureSourceType := 'fullscreen';
  Result.CaptureSourceValue := 0;

  Idx := ComboSource.ItemIndex;
  if (Idx >= 0) and (Idx < FCaptureSources.Count) then
  begin
    Result.CaptureSourceType := FCaptureSources[Idx].Key;
    Result.CaptureSourceValue := FCaptureSources[Idx].Value;
  end;
end;

function TScreenShareForm.StartBroadcastViaScreenAgent: Boolean;
var
  Status: TOmniScreenBroadcastStatus;
begin
  Result := False;
  if not CanUseScreenAgentBroadcast then
    Exit;

  Status := Default(TOmniScreenBroadcastStatus);
  if not FAgentSupervisor.TryStartScreenBroadcast(BuildScreenBroadcastSettings, Status) then
  begin
    AddLog(TrFmt('ScreenShare.ScreenAgentStartFailedFallbackFmt',
      'ScreenAgent broadcast start failed, falling back to local runtime: %s',
      [FAgentSupervisor.LastError]));
    Exit(False);
  end;

  FIsSharing := True;
  FBroadcastViaAgent := True;
  FLastScreenAgentEventSequence := 0;
  UpdateStatus;
  if Assigned(FToolbar) then
  begin
    FToolbar.UpdateUnlockInfo;
    FToolbar.Show;
    FToolbar.ClampToWorkArea;
    FToolbar.UpdateStats(Status.CurrentFPS, Status.CurrentBitrate);
  end;
  if Assigned(FAgentStatusTimer) then
  begin
    FAgentStatusTimer.Enabled := True;
    HandleAgentStatusTimer(FAgentStatusTimer);
  end;
  AddLog(Tr('ScreenShare.ScreenAgentManaged',
    'Broadcast runtime is now managed by ScreenAgent.'));
  Result := True;
end;

function TScreenShareForm.StopBroadcastViaScreenAgent: Boolean;
var
  Status: TOmniScreenBroadcastStatus;
  InfoSummary: string;
begin
  Result := False;
  if not CanUseScreenAgentBroadcast then
    Exit;

  if not FAgentSupervisor.TryGetScreenAgentInfo(InfoSummary) then
  begin
    FIsSharing := False;
    FBroadcastViaAgent := False;
    FLastScreenAgentEventSequence := 0;
    if Assigned(FAgentStatusTimer) then
      FAgentStatusTimer.Enabled := False;
    UpdateStatus;
    Exit(True);
  end;

  Status := Default(TOmniScreenBroadcastStatus);
  Result := FAgentSupervisor.TryStopScreenBroadcast(Status);
  if Result then
  begin
    FIsSharing := False;
    FBroadcastViaAgent := False;
    FLastScreenAgentEventSequence := 0;
    if Assigned(FAgentStatusTimer) then
      FAgentStatusTimer.Enabled := False;
    UpdateStatus;
  end;
end;

function TScreenShareForm.SyncBroadcastSettingsToScreenAgent(
  ALogFailures: Boolean): Boolean;
var
  Status: TOmniScreenBroadcastStatus;
begin
  Result := False;
  if not (FIsSharing and FBroadcastViaAgent and CanUseScreenAgentBroadcast) then
    Exit;

  Status := Default(TOmniScreenBroadcastStatus);
  Result := FAgentSupervisor.TryUpdateScreenBroadcastSettings(
    BuildScreenBroadcastSettings, Status);
  if Result then
  begin
    if Assigned(FToolbar) then
      FToolbar.UpdateStats(Status.CurrentFPS, Status.CurrentBitrate);
  end
  else if ALogFailures then
    AddLog(TrFmt('ScreenShare.ScreenAgentUpdateFailedFmt',
      'Failed to update ScreenAgent broadcast settings: %s',
      [FAgentSupervisor.LastError]));
end;

function TScreenShareForm.PollScreenAgentEvents: Boolean;
var
  Events: TArray<TOmniScreenAgentEvent>;
  EventItem: TOmniScreenAgentEvent;
  MessageText: string;
begin
  Result := False;
  if not CanUseScreenAgentBroadcast then
    Exit;

  if not FAgentSupervisor.TryPollScreenEventsIfRunning(FLastScreenAgentEventSequence, Events) then
    Exit;

  Result := True;
  for EventItem in Events do
  begin
    if EventItem.Sequence > FLastScreenAgentEventSequence then
      FLastScreenAgentEventSequence := EventItem.Sequence;

    MessageText := Trim(EventItem.Message);
    if MessageText = '' then
      MessageText := Trim(EventItem.EventName);
    if MessageText <> '' then
      AddLog(MessageText);
  end;
end;

procedure TScreenShareForm.ApplyScreenAgentStatusToControls(
  const AStatus: TOmniScreenBroadcastStatus);
var
  MatchIndex: Integer;
  I: Integer;
  ShouldShowToolbar: Boolean;
begin
  FApplyingScreenAgentState := True;
  try
    TrackFrameRate.Value := AStatus.FrameRate;
    TrackQuality.Value := AStatus.JPEGQuality;
    ChkAudio.IsChecked := AStatus.AudioEnabled;
    LblFrameRateValue.Text := TFmt('ScreenShare.FrameRateValueFmt',
      [Round(TrackFrameRate.Value)]);
    LblQualityValue.Text := TFmt('ScreenShare.QualityValueFmt',
      [Round(TrackQuality.Value)]);

    MatchIndex := -1;
    for I := 0 to FCaptureSources.Count - 1 do
      if SameText(FCaptureSources[I].Key, AStatus.CaptureSourceType) and
         (FCaptureSources[I].Value = AStatus.CaptureSourceValue) then
      begin
        MatchIndex := I;
        Break;
      end;
    if (MatchIndex < 0) and SameText(AStatus.CaptureSourceType, 'fullscreen') and
       (ComboSource.Items.Count > 0) then
      MatchIndex := 0;
    if MatchIndex >= 0 then
      ComboSource.ItemIndex := MatchIndex;

    EnsureToolbar;
    if Assigned(FToolbar) then
    begin
      FToolbar.CursorEnabled := AStatus.CursorEnabled;
      FToolbar.UpdateUnlockInfo;
      FToolbar.UpdateStats(AStatus.CurrentFPS, AStatus.CurrentBitrate);
    end;
  finally
    FApplyingScreenAgentState := False;
  end;

  if AStatus.Running then
  begin
    FIsSharing := True;
    FBroadcastViaAgent := True;
  end
  else if FBroadcastViaAgent then
  begin
    FIsSharing := False;
    FBroadcastViaAgent := False;
  end;

  if Assigned(FAgentStatusTimer) then
    FAgentStatusTimer.Enabled := AStatus.Running and CanUseScreenAgentBroadcast;

  UpdateStatus;

  ShouldShowToolbar := AStatus.Running and Assigned(FToolbar);
  if ShouldShowToolbar then
  begin
    FToolbar.UpdateShareState(True);
    FToolbar.Show;
    FToolbar.ClampToWorkArea;
    if (AStatus.CurrentFPS > 0) or (AStatus.CurrentBitrate > 0) then
      LblStatus.Text := TFmt('ScreenShare.StatusSharingFmt',
        [AStatus.CurrentFPS, AStatus.CurrentBitrate])
    else
      LblStatus.Text := TFmt('ScreenShare.StatusSharingPortFmt', [AStatus.Port]);
  end
  else if Assigned(FToolbar) then
    FToolbar.Hide;
end;

procedure TScreenShareForm.RefreshFromScreenAgentStatus;
var
  Status: TOmniScreenBroadcastStatus;
begin
  if not CanUseScreenAgentBroadcast then
    Exit;

  Status := Default(TOmniScreenBroadcastStatus);
  if not FAgentSupervisor.TryGetScreenBroadcastStatusIfRunning(Status) then
    Exit;

  ApplyScreenAgentStatusToControls(Status);
  PollScreenAgentEvents;
end;

procedure TScreenShareForm.HandleAgentStatusTimer(Sender: TObject);
var
  Status: TOmniScreenBroadcastStatus;
  WasSharingViaAgent: Boolean;
begin
  if not (FIsSharing and FBroadcastViaAgent and CanUseScreenAgentBroadcast) then
  begin
    if Assigned(FAgentStatusTimer) then
      FAgentStatusTimer.Enabled := False;
    Exit;
  end;

  WasSharingViaAgent := FBroadcastViaAgent;
  PollScreenAgentEvents;

  Status := Default(TOmniScreenBroadcastStatus);
  if not FAgentSupervisor.TryGetScreenBroadcastStatusIfRunning(Status) then
  begin
    if WasSharingViaAgent then
      HandleScreenAgentUnavailable;
    Exit;
  end;

  ApplyScreenAgentStatusToControls(Status);
  if WasSharingViaAgent and not Status.Running then
    AddLog(T('ScreenShare.BroadcastStopped'));
end;

procedure TScreenShareForm.HandleScreenAgentUnavailable;
var
  Detail: string;
begin
  Detail := '';
  if Assigned(FAgentSupervisor) then
    Detail := Trim(FAgentSupervisor.LastError);

  FIsSharing := False;
  FBroadcastViaAgent := False;
  FLastScreenAgentEventSequence := 0;
  if Assigned(FAgentStatusTimer) then
    FAgentStatusTimer.Enabled := False;
  UpdateStatus;

  if Detail <> '' then
    AddLog(TrFmt('ScreenShare.ScreenAgentUnavailableFmt',
      'ScreenAgent became unavailable while broadcasting: %s',
      [Detail]))
  else
    AddLog(Tr('ScreenShare.ScreenAgentUnavailable',
      'ScreenAgent became unavailable while broadcasting.'));
end;

procedure TScreenShareForm.BtnStartStopClick(Sender: TObject);
var
  SelectedDeviceIDs: TArray<string>;
  DeviceID: string;
  DeviceInfo: TDeviceConnectionInfo;
begin
  if not Assigned(FSyncthingAPI) then
  begin
    AddLog(T('ScreenShare.APINotInitialized'));
    Exit;
  end;
  if not EnsureSyncthingAPIConnected(True) then
    Exit;
  
  if not FIsSharing then
  begin
    SelectedDeviceIDs := GetSelectedDeviceIDs;
    if Length(SelectedDeviceIDs) = 0 then
    begin
      AddLog(T('ScreenShare.SelectDeviceFirst'));
      Exit;
    end;

    EnsureToolbar;
    if StartBroadcastViaScreenAgent then
    begin
      for DeviceID in SelectedDeviceIDs do
      begin
        if TryGetConnectedDeviceInfo(DeviceID, DeviceInfo) and DeviceInfo.Connected then
          AddLog(TFmt('ScreenShare.ConnectingTo', [GetDeviceDisplayName(DeviceID)]))
        else
          AddLog(GetDeviceDisplayName(DeviceID) + ' ' +
            Tr('ScreenShare.TargetOfflineAllowed',
              'is offline now and stays in the allowed list. It can connect after it comes online.'));
      end;
      AddLog(T('ScreenShare.BroadcastStarted'));
      Exit;
    end;

    // 创建本地广播服务
    if Assigned(FScreenShare) then
      FreeAndNil(FScreenShare);

    FScreenShare := TSyncScreenShare.Create(FSyncthingAPI, ssmBroadcaster);
    FScreenShare.FrameRate := Round(TrackFrameRate.Value);
    FScreenShare.JPEGQuality := Round(TrackQuality.Value);
    FScreenShare.AudioEnabled := ChkAudio.IsChecked;
    FScreenShare.OnLog := HandleScreenShareLog;
    FScreenShare.OnState := HandleScreenShareState;
    FScreenShare.OnStats := HandleScreenShareStats;

    // Apply selected capture source before starting broadcast
    var Idx := ComboSource.ItemIndex;
    if (Idx >= 0) and (Idx < FCaptureSources.Count) then
    begin
      var SourceType := FCaptureSources[Idx].Key;
      var SourceVal := FCaptureSources[Idx].Value;
      if SourceType = 'fullscreen' then
        FScreenShare.SetCaptureSource(cstFullScreen, 0)
      else if SourceType = 'monitor' then
        FScreenShare.SetCaptureSource(cstMonitor, SourceVal)
      else if SourceType = 'window' then
        FScreenShare.SetCaptureSource(cstWindow, SourceVal);
    end;

    if Assigned(FToolbar) then
      FScreenShare.CursorEnabled := FToolbar.CursorEnabled
    else
      FScreenShare.CursorEnabled := True;

    if FScreenShare.StartBroadcast(9528) then
    begin
      FIsSharing := True;
      FBroadcastViaAgent := False;
      UpdateStatus;
      for DeviceID in SelectedDeviceIDs do
      begin
        if TryGetConnectedDeviceInfo(DeviceID, DeviceInfo) and DeviceInfo.Connected then
          AddLog(TFmt('ScreenShare.ConnectingTo', [GetDeviceDisplayName(DeviceID)]))
        else
          AddLog(GetDeviceDisplayName(DeviceID) + ' ' +
            Tr('ScreenShare.TargetOfflineAllowed',
              'is offline now and stays in the allowed list. It can connect after it comes online.'));
      end;
      if Assigned(FToolbar) then
      begin
        FToolbar.UpdateUnlockInfo;
        FToolbar.Show;
        FToolbar.ClampToWorkArea;
      end;
      AddLog(T('ScreenShare.BroadcastStarted'));
    end
    else
      AddLog(T('ScreenShare.BroadcastFailed'));
  end
  else
  begin
    if FBroadcastViaAgent then
    begin
      if not StopBroadcastViaScreenAgent then
      begin
        AddLog(TrFmt('ScreenShare.ScreenAgentStopFailedFmt',
          'Failed to stop ScreenAgent broadcast: %s',
          [FAgentSupervisor.LastError]));
        Exit;
      end;
    end
    else if Assigned(FScreenShare) then
    begin
      FScreenShare.Stop;
      FreeAndNil(FScreenShare);
      FIsSharing := False;
      FBroadcastViaAgent := False;
      UpdateStatus;
    end;
    AddLog(T('ScreenShare.BroadcastStopped'));
  end;
end;

procedure TScreenShareForm.BtnConnectClick(Sender: TObject);
var
  DeviceID: string;
  Info: TDeviceConnectionInfo;
  ViewerForm: TScreenViewerForm;
  ExistingViewer: TScreenViewerForm;
begin
  if not Assigned(FSyncthingAPI) and not Assigned(FAgentSupervisor) then
  begin
    AddLog(T('ScreenShare.APINotInitialized'));
    Exit;
  end;
  if Assigned(FSyncthingAPI) and not EnsureSyncthingAPIConnected(True) and
     not Assigned(FAgentSupervisor) then
    Exit;

  // 获取选中的设备
  DeviceID := GetSelectedDeviceID;
  if DeviceID = '' then
  begin
    AddLog(T('ScreenShare.SelectDeviceFirst'));
    Exit;
  end;

  AddLog(TFmt('ScreenShare.ConnectingTo', [GetDeviceDisplayName(DeviceID)]));

  if TryGetConnectedDeviceInfo(DeviceID, Info) and Info.IsRelay and
     (not HasWebRTCSignalingConfigured) then
  begin
    AddLog(T('ScreenShare.RelayConnectNeedsSignaling'));
    Exit;
  end;

  if Assigned(FViewerForms) then
    for ExistingViewer in FViewerForms do
      if Assigned(ExistingViewer) and SameText(ExistingViewer.DeviceID, DeviceID) then
      begin
        ExistingViewer.Show;
        ExistingViewer.BringToFront;
        ExistingViewer.Activate;
        AddLog(TFmt('ScreenShare.ViewerConnectedFmt', [GetDeviceDisplayName(DeviceID)]));
        Exit;
      end;

  // 创建观看窗口
  ViewerForm := TScreenViewerForm.Create(Application);
  RegisterViewerForm(ViewerForm);
  ViewerForm.SetAgentSupervisor(FAgentSupervisor);
  if Assigned(FSyncthingAPI) then
    ViewerForm.SetSyncthingAPI(FSyncthingAPI);
  ViewerForm.Show;
  ViewerForm.ConnectToDevice(DeviceID, 9528);
end;

procedure TScreenShareForm.TrackFrameRateChange(Sender: TObject);
begin
  LblFrameRateValue.Text := TFmt('ScreenShare.FrameRateValueFmt', [Round(TrackFrameRate.Value)]);
  if FApplyingScreenAgentState then
    Exit;
  if FIsSharing and FBroadcastViaAgent then
    SyncBroadcastSettingsToScreenAgent(False)
  else if FIsSharing and Assigned(FScreenShare) then
    FScreenShare.FrameRate := Round(TrackFrameRate.Value);
end;

procedure TScreenShareForm.TrackQualityChange(Sender: TObject);
begin
  LblQualityValue.Text := TFmt('ScreenShare.QualityValueFmt', [Round(TrackQuality.Value)]);
  if FApplyingScreenAgentState then
    Exit;
  if FIsSharing and FBroadcastViaAgent then
    SyncBroadcastSettingsToScreenAgent(False)
  else if FIsSharing and Assigned(FScreenShare) then
    FScreenShare.JPEGQuality := Round(TrackQuality.Value);
end;

procedure TScreenShareForm.EnsureToolbar;
begin
  if not Assigned(FToolbar) then
  begin
    FToolbar := TScreenShareToolbarForm.Create(Self);
    FToolbar.OnStopRequested := HandleToolbarStopRequested;
    FToolbar.OnCursorEnabledChanged := HandleToolbarCursorChanged;
    FToolbar.CursorEnabled := True;
    FToolbar.UpdateUnlockInfo;
    // 初始位置：主窗体上方偏右，可由用户拖动（如果未来加入拖拽）
    FToolbar.Left := Self.Left + 60;
    FToolbar.Top := Self.Top + 40;
    FToolbar.ClampToWorkArea;
  end;
end;

procedure TScreenShareForm.HandleToolbarStopRequested(Sender: TObject);
begin
  // 工具栏点击停止时，复用同一套 Start/Stop 逻辑
  BtnStartStopClick(Sender);
end;

procedure TScreenShareForm.HandleToolbarCursorChanged(Sender: TObject; Enabled: Boolean);
begin
  if FApplyingScreenAgentState then
    Exit;
  if FIsSharing and FBroadcastViaAgent then
    SyncBroadcastSettingsToScreenAgent(True)
  else if Assigned(FScreenShare) then
    FScreenShare.CursorEnabled := Enabled;
end;

end.
