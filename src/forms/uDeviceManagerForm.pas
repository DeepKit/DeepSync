unit uDeviceManagerForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects, FMX.Memo,
  uAppTheme, uSyncthingModels, DeepBase.FMX.HB.Dialogs;

type
  TDeviceManagerForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    LayoutDeviceList: TLayout;
    LblDeviceListTitle: TLabel;
    ListDevices: TListBox;
    LayoutAddDevice: TLayout;
    LblAddDeviceTitle: TLabel;
    LblDeviceID: TLabel;
    EditDeviceID: TEdit;
    LblDeviceName: TLabel;
    EditDeviceName: TEdit;
    LblAddresses: TLabel;
    EditAddresses: TEdit;
    LayoutButtons: TLayout;
    BtnAdd: TRectangle;
    LblBtnAdd: TLabel;
    BtnRemove: TRectangle;
    LblBtnRemove: TLabel;
    BtnClose: TRectangle;
    LblBtnClose: TLabel;
    BtnPaste: TRectangle;
    LblBtnPaste: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure BtnAddClick(Sender: TObject);
    procedure BtnRemoveClick(Sender: TObject);
    procedure BtnPasteClick(Sender: TObject);
    procedure ListDevicesChange(Sender: TObject);
  private
    FDevices: TObjectList<TSTDevice>;
    FOnDeviceAdded: TNotifyEvent;
    FOnDeviceRemoved: TNotifyEvent;
    FLblHelpTitle: TLabel;
    FLblHelpText: TLabel;
    // 设备预览
    FRectPreview: TRectangle;
    FLblPreviewTitle: TLabel;
    FLblPreviewID: TLabel;
    FLblPreviewName: TLabel;
    FLblPreviewAddr: TLabel;
    FLblPreviewStatus: TLabel;
    FBtnPreview: TRectangle;
    FLblBtnPreview: TLabel;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateHelpSection;
    procedure CreatePreviewSection;
    procedure RefreshDeviceList;
    procedure BtnPreviewClick(Sender: TObject);
    procedure UpdatePreview;
    function ValidateDeviceID(const AID: string): Boolean;
    function CheckDeviceExists(const AID: string): TSTDevice;
  public
    destructor Destroy; override;
    procedure LoadDevices(ADevices: TObjectList<TSTDevice>);
    function GetNewDevice: TSTDevice;
    function GetSelectedDeviceID: string;
    
    property OnDeviceAdded: TNotifyEvent read FOnDeviceAdded write FOnDeviceAdded;
    property OnDeviceRemoved: TNotifyEvent read FOnDeviceRemoved write FOnDeviceRemoved;
  end;

var
  DeviceManagerForm: TDeviceManagerForm;

implementation

{$R *.fmx}

uses
  FMX.Platform, FMX.DialogService, DeepBase.i18n;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if Result = AKey then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

function CloneDevices(ADevices: TObjectList<TSTDevice>): TObjectList<TSTDevice>;
var
  SourceDevice: TSTDevice;
  TargetDevice: TSTDevice;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  if not Assigned(ADevices) then
    Exit;

  for SourceDevice in ADevices do
  begin
    TargetDevice := TSTDevice.Create;
    TargetDevice.DeviceID := SourceDevice.DeviceID;
    TargetDevice.Name := SourceDevice.Name;
    TargetDevice.Addresses := Copy(SourceDevice.Addresses);
    TargetDevice.Connected := SourceDevice.Connected;
    TargetDevice.Paused := SourceDevice.Paused;
    TargetDevice.LastSeen := SourceDevice.LastSeen;
    TargetDevice.ConnectionState := SourceDevice.ConnectionState;
    Result.Add(TargetDevice);
  end;
end;

procedure TDeviceManagerForm.FormCreate(Sender: TObject);
begin
  FDevices := TObjectList<TSTDevice>.Create(True);
  CreateHelpSection;
  CreatePreviewSection;
  ApplyTheme;
  InitializeUI;
end;

destructor TDeviceManagerForm.Destroy;
begin
  FreeAndNil(FDevices);
  inherited;
end;

procedure TDeviceManagerForm.CreateHelpSection;
begin
  // 帮助标题
  FLblHelpTitle := TLabel.Create(Self);
  FLblHelpTitle.Parent := RectPanel;
  FLblHelpTitle.Position.X := LayoutAddDevice.Position.X;
  FLblHelpTitle.Position.Y := LayoutAddDevice.Position.Y + LayoutAddDevice.Height + 10;
  FLblHelpTitle.Width := 450;
  FLblHelpTitle.Height := 20;
  FLblHelpTitle.StyledSettings := [];
  FLblHelpTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblHelpTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  // 文本在 InitializeUI 中设置
  
  // 帮助内容
  FLblHelpText := TLabel.Create(Self);
  FLblHelpText.Parent := RectPanel;
  FLblHelpText.Position.X := LayoutAddDevice.Position.X;
  FLblHelpText.Position.Y := FLblHelpTitle.Position.Y + 22;
  FLblHelpText.Width := 450;
  FLblHelpText.Height := 60;
  FLblHelpText.WordWrap := True;
  FLblHelpText.StyledSettings := [];
  FLblHelpText.TextSettings.Font.Size := 11;
  FLblHelpText.TextSettings.FontColor := TAppTheme.TextMuted;
  // 文本在 InitializeUI 中设置
  
  // 面板高度已在 FMX 中预设足够大
end;

procedure TDeviceManagerForm.CreatePreviewSection;
begin
  // 预览按钮 - 放在粘贴按钮旁边
  FBtnPreview := TRectangle.Create(Self);
  FBtnPreview.Parent := LayoutAddDevice;
  FBtnPreview.Width := 70;
  FBtnPreview.Height := 28;
  FBtnPreview.Position.X := BtnPaste.Position.X + BtnPaste.Width + 8;
  FBtnPreview.Position.Y := BtnPaste.Position.Y;
  FBtnPreview.HitTest := True;
  FBtnPreview.OnClick := BtnPreviewClick;
  
  FLblBtnPreview := TLabel.Create(Self);
  FLblBtnPreview.Parent := FBtnPreview;
  FLblBtnPreview.Align := TAlignLayout.Client;
  FLblBtnPreview.TextSettings.HorzAlign := TTextAlign.Center;
  FLblBtnPreview.HitTest := False;
  FLblBtnPreview.StyledSettings := [];
  FLblBtnPreview.TextSettings.Font.Size := 12;
  FLblBtnPreview.Text := '🔍 ' + Tr('DeviceManager.Preview', 'Preview');
  
  // 预览面板 - 放在帮助文本下方
  FRectPreview := TRectangle.Create(Self);
  FRectPreview.Parent := RectPanel;
  FRectPreview.Position.X := LayoutAddDevice.Position.X;
  FRectPreview.Position.Y := FLblHelpText.Position.Y + FLblHelpText.Height + 15;
  FRectPreview.Width := 450;
  FRectPreview.Height := 100;
  FRectPreview.XRadius := 8;
  FRectPreview.YRadius := 8;
  FRectPreview.Visible := False;
  
  // 预览标题
  FLblPreviewTitle := TLabel.Create(Self);
  FLblPreviewTitle.Parent := FRectPreview;
  FLblPreviewTitle.Position.X := 10;
  FLblPreviewTitle.Position.Y := 8;
  FLblPreviewTitle.Width := 430;
  FLblPreviewTitle.Height := 18;
  FLblPreviewTitle.StyledSettings := [];
  FLblPreviewTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  FLblPreviewTitle.TextSettings.Font.Size := 13;
  FLblPreviewTitle.Text := Tr('DeviceManager.PreviewTitle', 'Device Preview');
  
  // 设备ID预览
  FLblPreviewID := TLabel.Create(Self);
  FLblPreviewID.Parent := FRectPreview;
  FLblPreviewID.Position.X := 10;
  FLblPreviewID.Position.Y := 30;
  FLblPreviewID.Width := 430;
  FLblPreviewID.Height := 16;
  FLblPreviewID.StyledSettings := [];
  FLblPreviewID.TextSettings.Font.Size := 11;
  
  // 设备名称预览
  FLblPreviewName := TLabel.Create(Self);
  FLblPreviewName.Parent := FRectPreview;
  FLblPreviewName.Position.X := 10;
  FLblPreviewName.Position.Y := 48;
  FLblPreviewName.Width := 430;
  FLblPreviewName.Height := 16;
  FLblPreviewName.StyledSettings := [];
  FLblPreviewName.TextSettings.Font.Size := 11;
  
  // 地址预览
  FLblPreviewAddr := TLabel.Create(Self);
  FLblPreviewAddr.Parent := FRectPreview;
  FLblPreviewAddr.Position.X := 10;
  FLblPreviewAddr.Position.Y := 66;
  FLblPreviewAddr.Width := 430;
  FLblPreviewAddr.Height := 16;
  FLblPreviewAddr.StyledSettings := [];
  FLblPreviewAddr.TextSettings.Font.Size := 11;
  
  // 状态预览
  FLblPreviewStatus := TLabel.Create(Self);
  FLblPreviewStatus.Parent := FRectPreview;
  FLblPreviewStatus.Position.X := 10;
  FLblPreviewStatus.Position.Y := 84;
  FLblPreviewStatus.Width := 430;
  FLblPreviewStatus.Height := 16;
  FLblPreviewStatus.StyledSettings := [];
  FLblPreviewStatus.TextSettings.Font.Size := 11;
  
  // 面板高度已在 FMX 中预设足够大
end;

procedure TDeviceManagerForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;
  ShadowEffect.ShadowColor := TAppTheme.Shadow;
  
  // 标题
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 子标题
  LblDeviceListTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblDeviceListTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblAddDeviceTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblAddDeviceTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
  // 标签
  LblDeviceID.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblDeviceName.TextSettings.FontColor := TAppTheme.TextSecondary;
  LblAddresses.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 粘贴按钮
  BtnPaste.Fill.Color := TAppTheme.BgInput;
  BtnPaste.Stroke.Color := TAppTheme.Border;
  BtnPaste.XRadius := 6;
  BtnPaste.YRadius := 6;
  LblBtnPaste.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 添加按钮
  BtnAdd.Fill.Color := TAppTheme.Success;
  BtnAdd.XRadius := TAppTheme.ButtonRadius;
  BtnAdd.YRadius := TAppTheme.ButtonRadius;
  LblBtnAdd.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 删除按钮
  BtnRemove.Fill.Color := TAppTheme.Error;
  BtnRemove.XRadius := TAppTheme.ButtonRadius;
  BtnRemove.YRadius := TAppTheme.ButtonRadius;
  LblBtnRemove.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 关闭按钮
  BtnClose.Fill.Color := TAppTheme.BgInput;
  BtnClose.Stroke.Color := TAppTheme.Border;
  BtnClose.XRadius := TAppTheme.ButtonRadius;
  BtnClose.YRadius := TAppTheme.ButtonRadius;
  LblBtnClose.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 预览按钮
  FBtnPreview.Fill.Color := TAppTheme.BgInput;
  FBtnPreview.Stroke.Color := TAppTheme.Border;
  FBtnPreview.XRadius := 6;
  FBtnPreview.YRadius := 6;
  FLblBtnPreview.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 预览面板
  FRectPreview.Fill.Color := TAppTheme.BgInput;
  FRectPreview.Stroke.Color := TAppTheme.Border;
  FLblPreviewTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblPreviewID.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblPreviewName.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblPreviewAddr.TextSettings.FontColor := TAppTheme.TextSecondary;
  FLblPreviewStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TDeviceManagerForm.InitializeUI;
begin
  LblTitle.Text := '📱 ' + Tr('DeviceManager.Title', 'Manage Devices');
  LblDeviceListTitle.Text := Tr('DeviceManager.ConnectedDevices', 'Connected Devices');
  LblAddDeviceTitle.Text := Tr('DeviceManager.AddDevice', 'Add Device');
  LblDeviceID.Text := Tr('DeviceManager.DeviceID', 'Device ID');
  LblDeviceName.Text := Tr('DeviceManager.DeviceName', 'Device Name');
  LblAddresses.Text := Tr('DeviceManager.Addresses', 'Addresses');
  LblBtnPaste.Text := '📋 ' + Tr('Common.Paste', 'Paste');
  LblBtnAdd.Text := '➕ ' + Tr('DeviceManager.AddButton', 'Add');
  LblBtnRemove.Text := '🗑️ ' + Tr('DeviceManager.RemoveButton', 'Remove');
  LblBtnClose.Text := Tr('Common.Close', 'Close');
  
  EditDeviceID.TextPrompt := Tr('DeviceManager.PasteDeviceIDPrompt',
    'Paste or enter Syncthing device ID');
  EditDeviceName.TextPrompt := Tr('DeviceManager.DeviceNamePrompt',
    'Optional device name');
  EditAddresses.TextPrompt := Tr('DeviceManager.AddressPrompt',
    'Optional addresses, comma separated');
  
  BtnRemove.Enabled := False;
  
  // 帮助文本使用i18n
  FLblHelpTitle.Text := '💡 ' + Tr('DeviceManager.HelpTitle', 'Tips');
  FLblHelpText.Text := Tr('DeviceManager.HelpText',
    'Paste a valid Syncthing device ID, optionally set a custom name and addresses, then add the device.');
  
  // 预览默认隐藏
  FRectPreview.Visible := False;
end;

procedure TDeviceManagerForm.BtnPreviewClick(Sender: TObject);
begin
  UpdatePreview;
end;

function TDeviceManagerForm.CheckDeviceExists(const AID: string): TSTDevice;
var
  CleanID, DevCleanID: string;
  Device: TSTDevice;
begin
  Result := nil;
  if not Assigned(FDevices) then Exit;
  
  CleanID := StringReplace(AID, '-', '', [rfReplaceAll]).ToUpper;
  
  for Device in FDevices do
  begin
    DevCleanID := StringReplace(Device.DeviceID, '-', '', [rfReplaceAll]).ToUpper;
    if DevCleanID = CleanID then
    begin
      Result := Device;
      Exit;
    end;
  end;
end;

procedure TDeviceManagerForm.UpdatePreview;
var
  DevID, DevName, AddrStr, StatusStr: string;
  CleanID: string;
  ExistingDevice: TSTDevice;
begin
  DevID := Trim(EditDeviceID.Text);
  
  if DevID = '' then
  begin
    FRectPreview.Visible := False;
    Exit;
  end;
  
  if not ValidateDeviceID(DevID) then
  begin
    // 显示格式错误
    FRectPreview.Visible := True;
    FLblPreviewTitle.Text := Tr('DeviceManager.PreviewInvalidID', 'Invalid Device ID');
    FLblPreviewTitle.TextSettings.FontColor := TAppTheme.Error;
    FLblPreviewID.Text := Tr('DeviceManager.PreviewIDFormat',
      'Device ID must contain 56 characters (excluding hyphens).');
    FLblPreviewName.Text := '';
    FLblPreviewAddr.Text := '';
    FLblPreviewStatus.Text := '';
    Exit;
  end;
  
  // 格式化显示设备ID
  CleanID := StringReplace(DevID, '-', '', [rfReplaceAll]);
  DevID := Copy(CleanID, 1, 7) + '-****-****-****-****-****-****-' + Copy(CleanID, Length(CleanID) - 6, 7);
  
  DevName := Trim(EditDeviceName.Text);
  if DevName = '' then
    DevName := TrFmt('DeviceManager.DeviceDefaultNameFmt', 'Device %s',
      [Copy(CleanID, 1, 7)]);
  
  AddrStr := Trim(EditAddresses.Text);
  if AddrStr = '' then
    AddrStr := Tr('DeviceManager.PreviewAddrDynamic', 'dynamic');
  
  // 检查设备是否已存在
  ExistingDevice := CheckDeviceExists(Trim(EditDeviceID.Text));
  if Assigned(ExistingDevice) then
  begin
    // 设备已存在
    if ExistingDevice.Connected then
      StatusStr := Tr('DeviceManager.PreviewStatusExistsOnline',
        'Status: already added, online')
    else
      StatusStr := Tr('DeviceManager.PreviewStatusExistsOffline',
        'Status: already added, offline');
  end
  else
    StatusStr := Tr('DeviceManager.PreviewStatusNew', 'Status: new device');
  
  // 显示预览
  FRectPreview.Visible := True;
  FLblPreviewTitle.Text := Tr('DeviceManager.PreviewTitle', 'Device Preview');
  FLblPreviewTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblPreviewID.Text := TrFmt('DeviceManager.PreviewIDLabel', 'ID: %s', [DevID]);
  FLblPreviewName.Text := TrFmt('DeviceManager.PreviewNameLabel', 'Name: %s', [DevName]);
  FLblPreviewAddr.Text := TrFmt('DeviceManager.PreviewAddrLabel', 'Address: %s', [AddrStr]);
  FLblPreviewStatus.Text := StatusStr;
end;

procedure TDeviceManagerForm.LoadDevices(ADevices: TObjectList<TSTDevice>);
var
  ClonedDevices: TObjectList<TSTDevice>;
begin
  ClonedDevices := CloneDevices(ADevices);
  FreeAndNil(FDevices);
  FDevices := ClonedDevices;
  RefreshDeviceList;
end;

procedure TDeviceManagerForm.RefreshDeviceList;
var
  Device: TSTDevice;
  Item: TListBoxItem;
  StatusIcon: string;
begin
  ListDevices.Items.Clear;
  
  if not Assigned(FDevices) then Exit;
  
  for Device in FDevices do
  begin
    Item := TListBoxItem.Create(ListDevices);
    Item.Height := 50;
    Item.TagString := Device.DeviceID;
    
    if Device.Connected then
      StatusIcon := '🟢 '
    else
      StatusIcon := '⚪ ';
    
    Item.Text := StatusIcon + Device.Name;
    Item.ItemData.Detail := Copy(Device.DeviceID, 1, 7) + '...' + Copy(Device.DeviceID, Length(Device.DeviceID) - 6, 7);
    Item.StyleLookup := 'listboxitemrightdetail';
    
    ListDevices.AddObject(Item);
  end;
  
  BtnRemove.Enabled := False;
end;

procedure TDeviceManagerForm.ListDevicesChange(Sender: TObject);
begin
  BtnRemove.Enabled := ListDevices.ItemIndex >= 0;
end;

function TDeviceManagerForm.ValidateDeviceID(const AID: string): Boolean;
var
  CleanID: string;
begin
  // Syncthing Device ID 格式: XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX
  // 共 56 个字符 (不含连字符) 或 63 个字符 (含连字符)
  CleanID := StringReplace(AID, '-', '', [rfReplaceAll]);
  CleanID := Trim(CleanID);
  Result := Length(CleanID) = 56;
end;

procedure TDeviceManagerForm.BtnPasteClick(Sender: TObject);
var
  ClipboardService: IFMXClipboardService;
  ClipboardValue: TValue;
begin
  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService) then
  begin
    ClipboardValue := ClipboardService.GetClipboard;
    if (not ClipboardValue.IsEmpty) and ClipboardValue.IsType<string> then
      EditDeviceID.Text := ClipboardValue.AsString;
  end;
end;

procedure TDeviceManagerForm.BtnAddClick(Sender: TObject);
var
  DevID, DevName: string;
begin
  DevID := Trim(EditDeviceID.Text);
  DevName := Trim(EditDeviceName.Text);
  
  if DevID = '' then
  begin
    THbDialog.ShowInfo(Tr('DeviceManager.Title', 'Manage Devices'),
      Tr('DeviceManager.ErrorEnterDeviceID', 'Please enter a device ID'));
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if not ValidateDeviceID(DevID) then
  begin
    THbDialog.ShowInfo(Tr('DeviceManager.Title', 'Manage Devices'),
      Tr('DeviceManager.ErrorInvalidDeviceID', 'Invalid device ID format'));
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if DevName = '' then
    DevName := TrFmt('DeviceManager.DeviceDefaultNameFmt', 'Device %s',
      [Copy(DevID, 1, 7)]);
  
  if Assigned(FOnDeviceAdded) then
    FOnDeviceAdded(Self);
    
  // 清空输入
  EditDeviceID.Text := '';
  EditDeviceName.Text := '';
  EditAddresses.Text := '';
end;

procedure TDeviceManagerForm.BtnRemoveClick(Sender: TObject);
begin
  if ListDevices.ItemIndex < 0 then Exit;
  
  TDialogService.MessageDialog(
    Tr('DeviceManager.ConfirmRemove', 'Remove the selected device?'),
    TMsgDlgType.mtConfirmation, [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo], 
    TMsgDlgBtn.mbNo, 0,
    procedure(const AResult: TModalResult)
    begin
      if AResult = mrYes then
      begin
        if Assigned(FOnDeviceRemoved) then
          FOnDeviceRemoved(Self);
      end;
    end);
end;

procedure TDeviceManagerForm.BtnCloseClick(Sender: TObject);
begin
  ModalResult := mrClose;
end;

function TDeviceManagerForm.GetNewDevice: TSTDevice;
var
  AddrStr: string;
  Addrs: TArray<string>;
  AddrArr: TArray<string>;
  I: Integer;
begin
  Result := TSTDevice.Create;
  Result.DeviceID := Trim(EditDeviceID.Text);
  Result.Name := Trim(EditDeviceName.Text);
  
  if Result.Name = '' then
    Result.Name := TrFmt('DeviceManager.DeviceDefaultNameFmt', 'Device %s',
      [Copy(Result.DeviceID, 1, 7)]);
  
  AddrStr := Trim(EditAddresses.Text);
  if AddrStr <> '' then
  begin
    Addrs := AddrStr.Split([',']);
    SetLength(AddrArr, Length(Addrs));
    for I := 0 to High(Addrs) do
      AddrArr[I] := Trim(Addrs[I]);
    Result.Addresses := AddrArr;
  end
  else
  begin
    SetLength(AddrArr, 1);
    AddrArr[0] := 'dynamic'; // Syncthing address token, keep literal protocol value
    Result.Addresses := AddrArr;
  end;
end;

function TDeviceManagerForm.GetSelectedDeviceID: string;
begin
  Result := '';
  if ListDevices.ItemIndex >= 0 then
    Result := ListDevices.ListItems[ListDevices.ItemIndex].TagString;
end;

end.
