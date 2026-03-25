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
  uAppTheme, uSyncthingModels;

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
  FMX.Platform, FMX.DialogService, UniBase.i18n;

procedure TDeviceManagerForm.FormCreate(Sender: TObject);
begin
  FDevices := nil;
  CreateHelpSection;
  CreatePreviewSection;
  ApplyTheme;
  InitializeUI;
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
  FLblBtnPreview.Text := '🔍 ' + T('DeviceManager.Preview');
  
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
  FLblPreviewTitle.Text := T('DeviceManager.PreviewTitle');
  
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
  RectBackground.Fill.Color := $80000000;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;
  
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
  BtnAdd.Fill.Color := $FF4CAF50;  // Green
  BtnAdd.XRadius := TAppTheme.ButtonRadius;
  BtnAdd.YRadius := TAppTheme.ButtonRadius;
  LblBtnAdd.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 删除按钮
  BtnRemove.Fill.Color := $FFF44336;  // Red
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
  LblTitle.Text := '📱 ' + T('DeviceManager.Title');
  LblDeviceListTitle.Text := T('DeviceManager.ConnectedDevices');
  LblAddDeviceTitle.Text := T('DeviceManager.AddDevice');
  LblDeviceID.Text := T('DeviceManager.DeviceID');
  LblDeviceName.Text := T('DeviceManager.DeviceName');
  LblAddresses.Text := T('DeviceManager.Addresses');
  LblBtnPaste.Text := '📋 ' + T('Common.Paste');
  LblBtnAdd.Text := '➕ ' + T('DeviceManager.AddButton');
  LblBtnRemove.Text := '🗑️ ' + T('DeviceManager.RemoveButton');
  LblBtnClose.Text := T('Common.Close');
  
  EditDeviceID.TextPrompt := T('DeviceManager.PasteDeviceIDPrompt');
  EditDeviceName.TextPrompt := T('DeviceManager.DeviceNamePrompt');
  EditAddresses.TextPrompt := T('DeviceManager.AddressPrompt');
  
  BtnRemove.Enabled := False;
  
  // 帮助文本使用i18n
  FLblHelpTitle.Text := '💡 ' + T('DeviceManager.HelpTitle');
  FLblHelpText.Text := T('DeviceManager.HelpText');
  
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
    FLblPreviewTitle.Text := T('DeviceManager.PreviewInvalidID');
    FLblPreviewTitle.TextSettings.FontColor := $FFFF6B6B;  // 红色
    FLblPreviewID.Text := T('DeviceManager.PreviewIDFormat');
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
    DevName := Format(T('DeviceManager.DeviceDefaultNameFmt'), [Copy(CleanID, 1, 7)]);
  
  AddrStr := Trim(EditAddresses.Text);
  if AddrStr = '' then
    AddrStr := T('DeviceManager.PreviewAddrDynamic');
  
  // 检查设备是否已存在
  ExistingDevice := CheckDeviceExists(Trim(EditDeviceID.Text));
  if Assigned(ExistingDevice) then
  begin
    // 设备已存在
    if ExistingDevice.Connected then
      StatusStr := T('DeviceManager.PreviewStatusExistsOnline')
    else
      StatusStr := T('DeviceManager.PreviewStatusExistsOffline');
  end
  else
    StatusStr := T('DeviceManager.PreviewStatusNew');
  
  // 显示预览
  FRectPreview.Visible := True;
  FLblPreviewTitle.Text := T('DeviceManager.PreviewTitle');
  FLblPreviewTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblPreviewID.Text := Format(T('DeviceManager.PreviewIDLabel'), [DevID]);
  FLblPreviewName.Text := Format(T('DeviceManager.PreviewNameLabel'), [DevName]);
  FLblPreviewAddr.Text := Format(T('DeviceManager.PreviewAddrLabel'), [AddrStr]);
  FLblPreviewStatus.Text := StatusStr;
end;

procedure TDeviceManagerForm.LoadDevices(ADevices: TObjectList<TSTDevice>);
begin
  FDevices := ADevices;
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
    ShowMessage(T('DeviceManager.ErrorEnterDeviceID'));
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if not ValidateDeviceID(DevID) then
  begin
    ShowMessage(T('DeviceManager.ErrorInvalidDeviceID'));
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if DevName = '' then
    DevName := TFmt('DeviceManager.DeviceDefaultNameFmt', [Copy(DevID, 1, 7)]);
  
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
  
  TDialogService.MessageDialog(T('DeviceManager.ConfirmRemove'), 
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
    Result.Name := TFmt('DeviceManager.DeviceDefaultNameFmt', [Copy(Result.DeviceID, 1, 7)]);
  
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
