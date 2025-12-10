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
  uAppTheme, uScreenCapture, uSyncthingModels, uSyncthingAPI,
  uSyncScreenShare, uSyncthingRelay;

type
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
    FCaptureSources: TList<TPair<string, NativeInt>>;  // Name -> Handle/Index
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure RefreshCaptureSources;
    procedure RefreshConnectedDevices;
    procedure LoadDevices(ADevices: TObjectList<TSTDevice>);
    procedure LoadConnectedDevices;
    procedure UpdateStatus;
    procedure AddLog(const Msg: string);
    procedure HandleScreenShareLog(Sender: TObject; const Msg: string);
    procedure HandleScreenShareState(Sender: TObject; Connected: Boolean);
    procedure HandleScreenShareStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
    procedure HandleScreenShareFrame(Sender: TObject; ABitmap: TBitmap);
    procedure OnDeviceCheckChange(Sender: TObject);
    function GetSelectedDeviceID: string;
  public
    procedure SetSyncthingAPI(AAPI: TSyncthingAPI);
    procedure RefreshDeviceList(ADevices: TObjectList<TSTDevice>);
    property IsSharing: Boolean read FIsSharing;
  end;

var
  ScreenShareForm: TScreenShareForm;

implementation

{$R *.fmx}

uses
  uScreenViewerForm;

procedure TScreenShareForm.FormCreate(Sender: TObject);
begin
  FDeviceCheckBoxes := TDictionary<string, TCheckBox>.Create;
  FCaptureSources := TList<TPair<string, NativeInt>>.Create;
  FSyncthingAPI := nil;
  FScreenShare := nil;
  FIsSharing := False;
  
  ApplyTheme;
  InitializeUI;
  RefreshCaptureSources;
end;

procedure TScreenShareForm.FormDestroy(Sender: TObject);
begin
  if Assigned(FScreenShare) then
  begin
    FScreenShare.Stop;
    FreeAndNil(FScreenShare);
  end;
  FreeAndNil(FCaptureSources);
  FreeAndNil(FDeviceCheckBoxes);
end;

procedure TScreenShareForm.SetSyncthingAPI(AAPI: TSyncthingAPI);
begin
  FSyncthingAPI := AAPI;
  RefreshConnectedDevices;
end;

procedure TScreenShareForm.RefreshConnectedDevices;
var
  Locator: TSyncthingDeviceLocator;
begin
  if not Assigned(FSyncthingAPI) then Exit;
  
  Locator := TSyncthingDeviceLocator.Create(FSyncthingAPI);
  try
    FConnectedDevices := Locator.GetConnectedDevices;
    LoadConnectedDevices;
    AddLog(Format('已刷新 Syncthing 设备列表 (%d 台在线)', [Length(FConnectedDevices)]));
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
    
    if Info.IsRelay then
      CheckBox.Text := Format('🔄 %s (中继)', [Info.DeviceName])
    else
      CheckBox.Text := Format('🟢 %s (直连)', [Info.DeviceName]);
    
    FDeviceCheckBoxes.Add(Info.DeviceID, CheckBox);
  end;
  
  if Length(FConnectedDevices) = 0 then
    AddLog('没有发现在线的 Syncthing 设备');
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
  
  // 观看区域
  LblViewTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  BtnConnect.Fill.Color := TAppTheme.Primary;
  BtnConnect.XRadius := 8;
  BtnConnect.YRadius := 8;
  LblBtnConnect.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 日志区域
  LblLogTitle.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TScreenShareForm.InitializeUI;
begin
  LblBtnStartStop.Text := '开始共享';
  LblStatus.Text := '未共享';
  TrackFrameRate.Value := 15;
  TrackQuality.Value := 60;
  LblFrameRateValue.Text := '15 FPS';
  LblQualityValue.Text := '60%';
  EditHostIP.Text := '';
  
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
  
  Capture := TScreenCapture.Create;
  try
    // 添加全屏选项
    ComboSource.Items.Add('🖥 全部屏幕');
    FCaptureSources.Add(TPair<string, NativeInt>.Create('fullscreen', 0));
    
    // 添加显示器
    Monitors := Capture.GetMonitors;
    for I := 0 to High(Monitors) do
    begin
      ComboSource.Items.Add('📺 ' + Monitors[I].Name);
      FCaptureSources.Add(TPair<string, NativeInt>.Create('monitor', I));
    end;
    
    // 添加窗口
    Windows := Capture.GetWindows;
    for I := 0 to High(Windows) do
    begin
      ComboSource.Items.Add('🪟 ' + Windows[I].Title);
      FCaptureSources.Add(TPair<string, NativeInt>.Create('window', Windows[I].Handle));
    end;
  finally
    Capture.Free;
  end;
  
  if ComboSource.Items.Count > 0 then
    ComboSource.ItemIndex := 0;
    
  AddLog(Format('已刷新捕获源列表 (显示器: %d, 窗口: %d)', [Length(Monitors), Length(Windows)]));
end;

procedure TScreenShareForm.ComboSourceChange(Sender: TObject);
var
  Idx: Integer;
  SourceType: string;
begin
  Idx := ComboSource.ItemIndex;
  if (Idx < 0) or (Idx >= FCaptureSources.Count) then Exit;
  
  SourceType := FCaptureSources[Idx].Key;
  AddLog('捕获源已切换: ' + ComboSource.Items[Idx]);
end;

procedure TScreenShareForm.BtnRefreshSourceClick(Sender: TObject);
begin
  RefreshCaptureSources;
end;

procedure TScreenShareForm.UpdateStatus;
begin
  if FIsSharing then
  begin
    LblStatus.Text := '正在共享 (端口: 9528)';
    LblStatus.TextSettings.FontColor := TAppTheme.Success;
    LblBtnStartStop.Text := '停止共享';
    BtnStartStop.Fill.Color := $FFF44336;
  end
  else
  begin
    LblStatus.Text := '未共享';
    LblStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblBtnStartStop.Text := '开始共享';
    BtnStartStop.Fill.Color := TAppTheme.Primary;
  end;
end;

procedure TScreenShareForm.AddLog(const Msg: string);
begin
  MemoLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + ' ' + Msg);
  MemoLog.GoToTextEnd;
end;

procedure TScreenShareForm.HandleScreenShareLog(Sender: TObject; const Msg: string);
begin
  AddLog(Msg);
end;

procedure TScreenShareForm.HandleScreenShareState(Sender: TObject; Connected: Boolean);
begin
  if Connected then
    AddLog('连接已建立')
  else
    AddLog('连接已断开');
  UpdateStatus;
end;

procedure TScreenShareForm.HandleScreenShareStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
begin
  if FIsSharing then
    LblStatus.Text := Format('正在共享 | %.1f FPS | %d kbps', [FPS, Bitrate])
  else
    LblStatus.Text := Format('正在观看 | %.1f FPS | %d kbps', [FPS, Bitrate]);
end;

procedure TScreenShareForm.HandleScreenShareFrame(Sender: TObject; ABitmap: TBitmap);
begin
  // 观看模式：显示收到的帧
  // TODO: 如果需要在当前窗口显示预览
end;

procedure TScreenShareForm.LoadDevices(ADevices: TObjectList<TSTDevice>);
var
  Device: TSTDevice;
  Item: TListBoxItem;
  CheckBox: TCheckBox;
begin
  ListDevices.Clear;
  FDeviceCheckBoxes.Clear;
  
  if ADevices = nil then Exit;
  
  for Device in ADevices do
  begin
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
    
    if Device.Connected then
      CheckBox.Text := '🟢 ' + Device.Name
    else
      CheckBox.Text := '⚪ ' + Device.Name;
    
    FDeviceCheckBoxes.Add(Device.DeviceID, CheckBox);
  end;
end;

procedure TScreenShareForm.RefreshDeviceList(ADevices: TObjectList<TSTDevice>);
begin
  LoadDevices(ADevices);
end;

procedure TScreenShareForm.OnDeviceCheckChange(Sender: TObject);
begin
  // 设备选择变化时的处理
end;

function TScreenShareForm.GetSelectedDeviceID: string;
var
  Pair: TPair<string, TCheckBox>;
begin
  Result := '';
  for Pair in FDeviceCheckBoxes do
  begin
    if Pair.Value.IsChecked then
    begin
      Result := Pair.Key;
      Exit;
    end;
  end;
end;

procedure TScreenShareForm.BtnStartStopClick(Sender: TObject);
begin
  if not Assigned(FSyncthingAPI) then
  begin
    AddLog('Syncthing API 未初始化');
    Exit;
  end;
  
  if not FIsSharing then
  begin
    // 创建广播服务
    if Assigned(FScreenShare) then
      FreeAndNil(FScreenShare);
      
    FScreenShare := TSyncScreenShare.Create(FSyncthingAPI, ssmBroadcaster);
    FScreenShare.FrameRate := Round(TrackFrameRate.Value);
    FScreenShare.JPEGQuality := Round(TrackQuality.Value);
    FScreenShare.AudioEnabled := ChkAudio.IsChecked;
    FScreenShare.OnLog := HandleScreenShareLog;
    FScreenShare.OnState := HandleScreenShareState;
    FScreenShare.OnStats := HandleScreenShareStats;
    
    // 启动广播
    if FScreenShare.StartBroadcast(9528) then
    begin
      FIsSharing := True;
      UpdateStatus;
      AddLog('屏幕广播已启动，等待其他设备连接...');
    end
    else
      AddLog('启动广播失败');
  end
  else
  begin
    // 停止广播
    if Assigned(FScreenShare) then
    begin
      FScreenShare.Stop;
      FreeAndNil(FScreenShare);
    end;
    FIsSharing := False;
    UpdateStatus;
    AddLog('屏幕广播已停止');
  end;
end;

procedure TScreenShareForm.BtnConnectClick(Sender: TObject);
var
  DeviceID: string;
  ViewerForm: TScreenViewerForm;
begin
  if not Assigned(FSyncthingAPI) then
  begin
    AddLog('Syncthing API 未初始化');
    Exit;
  end;
  
  // 获取选中的设备
  DeviceID := GetSelectedDeviceID;
  if DeviceID = '' then
  begin
    AddLog('请先选择要观看的设备');
    Exit;
  end;
  
  AddLog('正在连接到设备: ' + DeviceID);
  
  // 创建观看窗口
  ViewerForm := TScreenViewerForm.Create(Application);
  ViewerForm.SetSyncthingAPI(FSyncthingAPI);
  ViewerForm.Show;
  ViewerForm.ConnectToDevice(DeviceID, 9528);
end;

procedure TScreenShareForm.TrackFrameRateChange(Sender: TObject);
begin
  LblFrameRateValue.Text := Format('%d FPS', [Round(TrackFrameRate.Value)]);
  if FIsSharing and Assigned(FScreenShare) then
    FScreenShare.FrameRate := Round(TrackFrameRate.Value);
end;

procedure TScreenShareForm.TrackQualityChange(Sender: TObject);
begin
  LblQualityValue.Text := Format('%d%%', [Round(TrackQuality.Value)]);
  if FIsSharing and Assigned(FScreenShare) then
    FScreenShare.JPEGQuality := Round(TrackQuality.Value);
end;

end.
