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
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateHelpSection;
    procedure RefreshDeviceList;
    function ValidateDeviceID(const AID: string): Boolean;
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
  FMX.Platform, FMX.DialogService;

procedure TDeviceManagerForm.FormCreate(Sender: TObject);
begin
  FDevices := nil;
  CreateHelpSection;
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
  FLblHelpTitle.Text := '💡 如何获取对方设备 ID？';
  FLblHelpTitle.StyledSettings := [];
  FLblHelpTitle.TextSettings.FontColor := TAppTheme.Primary;
  FLblHelpTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  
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
  FLblHelpText.Text := 
    '1. 在对方电脑上打开 OmniSync → 设置 → 复制本机设备 ID' + sLineBreak +
    '2. 或访问对方的 Syncthing 界面 (http://localhost:8384)' + sLineBreak +
    '3. 将对方的设备 ID 粘贴到上方输入框' + sLineBreak +
    '4. 注意：双方都需要添加对方的设备 ID 才能建立连接';
  
  // 调整面板高度
  RectPanel.Height := RectPanel.Height + 95;
  LayoutContent.Height := LayoutContent.Height + 95;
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
end;

procedure TDeviceManagerForm.InitializeUI;
begin
  LblTitle.Text := '📱 设备管理';
  LblDeviceListTitle.Text := '已连接设备';
  LblAddDeviceTitle.Text := '添加新设备';
  LblDeviceID.Text := '设备 ID';
  LblDeviceName.Text := '设备名称';
  LblAddresses.Text := '地址 (可选)';
  LblBtnPaste.Text := '📋 粘贴';
  LblBtnAdd.Text := '➕ 添加设备';
  LblBtnRemove.Text := '🗑️ 移除选中';
  LblBtnClose.Text := '关闭';
  
  EditDeviceID.TextPrompt := '粘贴 Syncthing 设备 ID...';
  EditDeviceName.TextPrompt := '输入设备名称...';
  EditAddresses.TextPrompt := 'dynamic, tcp://192.168.1.x:22000';
  
  BtnRemove.Enabled := False;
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
    ShowMessage('请输入设备 ID');
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if not ValidateDeviceID(DevID) then
  begin
    ShowMessage('设备 ID 格式无效。' + sLineBreak + 
                '正确格式: XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX');
    EditDeviceID.SetFocus;
    Exit;
  end;
  
  if DevName = '' then
    DevName := '设备 ' + Copy(DevID, 1, 7);
  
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
  
  TDialogService.MessageDialog('确定要移除选中的设备吗？', 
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
    Result.Name := '设备 ' + Copy(Result.DeviceID, 1, 7);
  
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
    AddrArr[0] := 'dynamic';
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
