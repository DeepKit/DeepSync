unit uNewRemoteTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects, FMX.Memo,
  uAppTheme, uTaskContracts, DeepBase.FMX.HB.Dialogs;

type
  TNewRemoteTaskForm = class(TForm)
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    LblFolderLabel: TLabel;
    EditFolderLabel: TEdit;
    LblFolderID: TLabel;
    EditFolderID: TEdit;
    LblLocalPath: TLabel;
    LayoutPath: TLayout;
    EditLocalPath: TEdit;
    BtnBrowsePath: TRectangle;
    LblBtnBrowsePath: TLabel;
    LblSyncType: TLabel;
    ComboSyncType: TComboBox;
    LblSyncTypeHint: TLabel;
    LblVersioning: TLabel;
    ComboVersioning: TComboBox;
    LblVersioningHint: TLabel;
    LblDevices: TLabel;
    ListDevices: TListBox;
    BtnManageDevices: TRectangle;
    LblBtnManageDevices: TLabel;
    LayoutButtons: TLayout;
    BtnCancel: TRectangle;
    LblBtnCancel: TLabel;
    BtnCreate: TRectangle;
    LblBtnCreate: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure BtnBrowsePathClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure BtnCreateClick(Sender: TObject);
    procedure BtnManageDevicesClick(Sender: TObject);
  private
    FTaskData: TRemoteTaskData;
    FIsEdit: Boolean;
    FDragging: Boolean;
    FDragStart: TPointF;
    LblFolderIDHint: TLabel;
    FOnManageDevices: TNotifyEvent;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateDynamicControls;
    procedure ReflowLayout;
    procedure ComboSyncTypeChange(Sender: TObject);
    procedure ComboVersioningChange(Sender: TObject);
    procedure ApplySelectedDevices;
    function ValidateInput: Boolean;
    function GenerateFolderID: string;
    procedure HandleTitleMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleTitleMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Single);
    procedure HandleTitleMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
  public
    property TaskData: TRemoteTaskData read FTaskData write FTaskData;
    property IsEdit: Boolean read FIsEdit write FIsEdit;
    property OnManageDevices: TNotifyEvent read FOnManageDevices write FOnManageDevices;
    procedure PrefillTaskData(const AData: TRemoteTaskData; const ALockFolderID: Boolean = False);
    procedure LoadTaskData(const AData: TRemoteTaskData);
    procedure LoadAvailableDevices(const ADevices: TArray<string>; const ADeviceNames: TArray<string>);
    function GetSelectedDevices: TArray<string>;
  end;

var
  NewRemoteTaskForm: TNewRemoteTaskForm;

implementation

{$R *.fmx}

uses
  {$IFDEF MSWINDOWS}
  uDialogUtils,
  {$ENDIF}
  FMX.Platform, DeepBase.i18n, uI18nText;

function TNewRemoteTaskForm.GenerateFolderID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := LowerCase(Copy(GUIDToString(GUID), 2, 8));
end;

procedure TNewRemoteTaskForm.FormCreate(Sender: TObject);
begin
  FIsEdit := False;
  FDragging := False;
  FTaskData.Enabled := True;
  CreateDynamicControls;
  ApplyTheme;
  InitializeUI;
  
  // 标题栏拖动支持
  LblTitle.Cursor := crSizeAll;
  LblTitle.HitTest := True;
  LblTitle.OnMouseDown := HandleTitleMouseDown;
  LblTitle.OnMouseMove := HandleTitleMouseMove;
  LblTitle.OnMouseUp := HandleTitleMouseUp;
end;

procedure TNewRemoteTaskForm.HandleTitleMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if Button = TMouseButton.mbLeft then
  begin
    FDragging := True;
    Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
    if Assigned(TControl(Sender).Scene) then
      Pt := TControl(Sender).Scene.LocalToScreen(Pt);
    FDragStart := Pt;
  end;
end;

procedure TNewRemoteTaskForm.HandleTitleMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if FDragging then
  begin
    Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
    if Assigned(TControl(Sender).Scene) then
      Pt := TControl(Sender).Scene.LocalToScreen(Pt);
    Left := Left + Round(Pt.X - FDragStart.X);
    Top := Top + Round(Pt.Y - FDragStart.Y);
    FDragStart := Pt;
  end;
end;

procedure TNewRemoteTaskForm.HandleTitleMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button = TMouseButton.mbLeft then
    FDragging := False;
end;

procedure TNewRemoteTaskForm.CreateDynamicControls;
begin
  // 文件夹ID说明
  LblFolderIDHint := TLabel.Create(Self);
  LblFolderIDHint.Parent := RectPanel;
  LblFolderIDHint.Position.X := EditFolderID.Position.X;
  LblFolderIDHint.Position.Y := EditFolderID.Position.Y + EditFolderID.Height + 2;
  LblFolderIDHint.Width := 432;
  LblFolderIDHint.Height := 32;
  LblFolderIDHint.WordWrap := True;
  LblFolderIDHint.StyledSettings := [];

  // 同步类型说明
  LblSyncTypeHint := TLabel.Create(Self);
  LblSyncTypeHint.Parent := RectPanel;
  LblSyncTypeHint.Position.X := ComboSyncType.Position.X;
  LblSyncTypeHint.Position.Y := ComboSyncType.Position.Y + ComboSyncType.Height + 2;
  LblSyncTypeHint.Width := 350;
  LblSyncTypeHint.Height := 32;
  LblSyncTypeHint.WordWrap := True;
  LblSyncTypeHint.StyledSettings := [];
  
  // 版本管理说明
  LblVersioningHint := TLabel.Create(Self);
  LblVersioningHint.Parent := RectPanel;
  LblVersioningHint.Position.X := ComboVersioning.Position.X;
  LblVersioningHint.Position.Y := ComboVersioning.Position.Y + ComboVersioning.Height + 2;
  LblVersioningHint.Width := 350;
  LblVersioningHint.Height := 32;
  LblVersioningHint.WordWrap := True;
  LblVersioningHint.StyledSettings := [];
  
  // 绑定事件
  ComboSyncType.OnChange := ComboSyncTypeChange;
  ComboVersioning.OnChange := ComboVersioningChange;
end;

procedure TNewRemoteTaskForm.ComboSyncTypeChange(Sender: TObject);
begin
  case ComboSyncType.ItemIndex of
    0: LblSyncTypeHint.Text := Tr('RemoteTask.SyncTypeHintSendReceive', '双向同步：本地和远程设备相互同步，保持文件一致');
    1: LblSyncTypeHint.Text := Tr('RemoteTask.SyncTypeHintSendOnly', '仅发送：本地文件发送到远程，远程更改不会同步回来');
    2: LblSyncTypeHint.Text := Tr('RemoteTask.SyncTypeHintReceiveOnly', '仅接收：接收远程文件，本地更改不会发送出去');
  end;
end;

procedure TNewRemoteTaskForm.ComboVersioningChange(Sender: TObject);
begin
  case ComboVersioning.ItemIndex of
    0: LblVersioningHint.Text := Tr('RemoteTask.VersioningHintNone', '不保留历史版本，文件覆盖后旧版本丢失');
    1: LblVersioningHint.Text := Tr('RemoteTask.VersioningHintSimple', '保留被覆盖文件到 .stversions 目录');
    2: LblVersioningHint.Text := Tr('RemoteTask.VersioningHintTimestamp', '保留带时间戳的历史版本，可追溯文件变更');
  end;
end;

procedure TNewRemoteTaskForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.Stroke.Kind := TBrushKind.Solid;
  RectPanel.Stroke.Color := TAppTheme.Border;
  RectPanel.Stroke.Thickness := 1;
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
  
  // 标签
  LblFolderLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblFolderID.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblLocalPath.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblSyncType.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblVersioning.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblDevices.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 说明标签样式
  LblFolderIDHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblFolderIDHint.TextSettings.Font.Size := 11;
  LblFolderIDHint.TextSettings.FontColor := TAppTheme.TextMuted;

  LblSyncTypeHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSyncTypeHint.TextSettings.Font.Size := 11;
  LblSyncTypeHint.TextSettings.FontColor := TAppTheme.TextMuted;
  
  LblVersioningHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblVersioningHint.TextSettings.Font.Size := 11;
  LblVersioningHint.TextSettings.FontColor := TAppTheme.TextMuted;
  
  // 浏览按钮
  BtnBrowsePath.Fill.Color := TAppTheme.BgInput;
  BtnBrowsePath.Stroke.Color := TAppTheme.Border;
  BtnBrowsePath.XRadius := 6;
  BtnBrowsePath.YRadius := 6;
  
  // 取消按钮
  BtnCancel.Fill.Color := TAppTheme.BgInput;
  BtnCancel.Stroke.Color := TAppTheme.Border;
  BtnCancel.XRadius := TAppTheme.ButtonRadius;
  BtnCancel.YRadius := TAppTheme.ButtonRadius;
  LblBtnCancel.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 创建按钮
  BtnCreate.Fill.Color := TAppTheme.Primary;
  BtnCreate.XRadius := TAppTheme.ButtonRadius;
  BtnCreate.YRadius := TAppTheme.ButtonRadius;
  LblBtnCreate.TextSettings.FontColor := TAppTheme.TextOnPrimary;

  // 设备管理按钮
  if Assigned(BtnManageDevices) then
  begin
    BtnManageDevices.Fill.Color := TAppTheme.BgInput;
    BtnManageDevices.Stroke.Color := TAppTheme.Border;
    BtnManageDevices.XRadius := 6;
    BtnManageDevices.YRadius := 6;
  end;
  if Assigned(LblBtnManageDevices) then
    LblBtnManageDevices.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TNewRemoteTaskForm.InitializeUI;
begin
  LblTitle.Text := Tr('RemoteTask.TitleNew', '新建远程同步任务');
  LblFolderLabel.Text := Tr('RemoteTask.FolderLabel', '文件夹名称');
  LblFolderID.Text := Tr('RemoteTask.FolderID', '文件夹ID');
  LblLocalPath.Text := Tr('RemoteTask.LocalPath', '本地路径');
  LblSyncType.Text := Tr('RemoteTask.SyncType', '同步类型');
  LblVersioning.Text := Tr('RemoteTask.Versioning', '版本管理');
  LblDevices.Text := Tr('RemoteTask.DevicesLabel', '同步设备');
  if Assigned(LblBtnManageDevices) then
    LblBtnManageDevices.Text := Tr('DeviceManager.Title', '设备管理');
  LblBtnBrowsePath.Text := Tr('RemoteTask.Browse', '浏览...');
  LblBtnCancel.Text := Tr('Common.Cancel', '取消');
  LblBtnCreate.Text := Tr('RemoteTask.Create', '创建任务');
  
  // 生成默认ID
  EditFolderID.Text := GenerateFolderID;
  LblFolderIDHint.Text := Tr('RemoteTask.FolderIDHintNew', '自动生成的唯一标识，用于在多台设备间匹配同一个同步文件夹。对端设备创建任务时必须填写相同的文件夹 ID。');
  
  // 同步类型
  ComboSyncType.Items.Clear;
  ComboSyncType.Items.Add(Tr('RemoteTask.SyncTypeSendReceive', '发送与接收'));
  ComboSyncType.Items.Add(Tr('RemoteTask.SyncTypeSendOnly', '仅发送'));
  ComboSyncType.Items.Add(Tr('RemoteTask.SyncTypeReceiveOnly', '仅接收'));
  ComboSyncType.ItemIndex := 0;
  
  // 版本管理
  ComboVersioning.Items.Clear;
  ComboVersioning.Items.Add(Tr('RemoteTask.VersioningNone', '无'));
  ComboVersioning.Items.Add(Tr('RemoteTask.VersioningSimple', '简单版本'));
  ComboVersioning.Items.Add(Tr('RemoteTask.VersioningTimestamp', '带时间戳'));
  ComboVersioning.ItemIndex := 0;
  
  // 触发初始说明更新
  ComboSyncTypeChange(nil);
  ComboVersioningChange(nil);
  ReflowLayout;
end;

procedure TNewRemoteTaskForm.PrefillTaskData(const AData: TRemoteTaskData;
  const ALockFolderID: Boolean = False);
begin
  FTaskData := AData;

  EditFolderLabel.Text := AData.FolderLabel;
  EditFolderID.Text := AData.FolderID;
  EditFolderID.ReadOnly := ALockFolderID;
  if ALockFolderID then
    LblFolderIDHint.Text := Tr('RemoteTask.FolderIDHintEdit', '文件夹 ID 是本同步任务的唯一标识，创建后不可更改。对端设备必须使用相同 ID 才能同步。')
  else
    LblFolderIDHint.Text := Tr('RemoteTask.FolderIDHintNew', '自动生成的唯一标识，用于在多台设备间匹配同一个同步文件夹。对端设备创建任务时必须填写相同的文件夹 ID。');
  EditLocalPath.Text := AData.LocalPath;

  if (AData.SyncType >= 0) and (AData.SyncType < ComboSyncType.Items.Count) then
    ComboSyncType.ItemIndex := AData.SyncType
  else
    ComboSyncType.ItemIndex := 0;

  if (AData.VersioningMode >= 0) and (AData.VersioningMode < ComboVersioning.Items.Count) then
    ComboVersioning.ItemIndex := AData.VersioningMode
  else
    ComboVersioning.ItemIndex := 0;

  ComboSyncTypeChange(nil);
  ComboVersioningChange(nil);
  ApplySelectedDevices;
end;

procedure TNewRemoteTaskForm.LoadTaskData(const AData: TRemoteTaskData);
begin
  FIsEdit := True;
  PrefillTaskData(AData, True);

  LblTitle.Text := Tr('RemoteTask.TitleEdit', '编辑远程同步任务');
  LblBtnCreate.Text := Tr('RemoteTask.SaveChanges', '保存更改');
  ReflowLayout;
end;

procedure TNewRemoteTaskForm.LoadAvailableDevices(const ADevices, ADeviceNames: TArray<string>);
var
  I: Integer;
  Item: TListBoxItem;
begin
  ListDevices.Items.Clear;
  
  // 空设备列表提示
  if Length(ADevices) = 0 then
  begin
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := Tr('RemoteTask.NoDevicesTitle', '⚠️ 尚未添加任何设备');
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 25;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.Warning;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := Tr('RemoteTask.NoDevicesIntro', '请先执行以下步骤：');
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 22;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := Tr('RemoteTask.NoDevicesStep1', '1. 设置 → 复制本机设备 ID → 发给对方');
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := Tr('RemoteTask.NoDevicesStep2', '2. 获取对方设备 ID → 设备管理 → 添加');
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := Tr('RemoteTask.NoDevicesStep3', '3. 等待双方都添加完成后，设备将出现在此');
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    if Assigned(BtnCreate) then
    begin
      BtnCreate.Enabled := False;
      BtnCreate.Opacity := 0.6;
    end;
    if Assigned(LblBtnCreate) then
      LblBtnCreate.Enabled := False;
    Exit;
  end;
  
  for I := 0 to High(ADevices) do
  begin
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := ADeviceNames[I];
    Item.TagString := ADevices[I];
    Item.IsChecked := False;
    ListDevices.AddObject(Item);
  end;

  if Assigned(BtnCreate) then
  begin
    BtnCreate.Enabled := True;
    BtnCreate.Opacity := 1.0;
  end;
  if Assigned(LblBtnCreate) then
    LblBtnCreate.Enabled := True;

  ApplySelectedDevices;
end;

procedure TNewRemoteTaskForm.ApplySelectedDevices;
var
  I, J: Integer;
  IsSelected: Boolean;
begin
  if Length(FTaskData.DeviceIDs) = 0 then Exit;

  for I := 0 to ListDevices.Items.Count - 1 do
  begin
    IsSelected := False;
    for J := 0 to High(FTaskData.DeviceIDs) do
    begin
      if SameText(ListDevices.ListItems[I].TagString, FTaskData.DeviceIDs[J]) then
      begin
        IsSelected := True;
        Break;
      end;
    end;
    ListDevices.ListItems[I].IsChecked := IsSelected;
  end;
end;

function TNewRemoteTaskForm.GetSelectedDevices: TArray<string>;
var
  I: Integer;
  SelectedList: TStringList;
begin
  SelectedList := TStringList.Create;
  try
    for I := 0 to ListDevices.Items.Count - 1 do
    begin
      if ListDevices.ListItems[I].IsChecked then
        SelectedList.Add(ListDevices.ListItems[I].TagString);
    end;
    Result := SelectedList.ToStringArray;
  finally
    SelectedList.Free;
  end;
end;

function TNewRemoteTaskForm.ValidateInput: Boolean;
begin
  Result := False;
  
  if Trim(EditFolderLabel.Text) = '' then
  begin
    THbDialog.ShowInfo(Tr('RemoteTask.TitleNew', '新建远程同步任务'), Tr('RemoteTask.EnterFolderLabel', '请输入文件夹名称'));
    EditFolderLabel.SetFocus;
    Exit;
  end;
  
  if Trim(EditFolderID.Text) = '' then
  begin
    THbDialog.ShowInfo(Tr('RemoteTask.TitleNew', '新建远程同步任务'), Tr('RemoteTask.EnterFolderID', '请输入文件夹ID'));
    EditFolderID.SetFocus;
    Exit;
  end;
  
  if Trim(EditLocalPath.Text) = '' then
  begin
    THbDialog.ShowInfo(Tr('RemoteTask.TitleNew', '新建远程同步任务'), Tr('RemoteTask.SelectLocalPath', '请选择本地路径'));
    EditLocalPath.SetFocus;
    Exit;
  end;

  if Length(GetSelectedDevices) = 0 then
  begin
    THbDialog.ShowInfo(Tr('RemoteTask.TitleNew', '新建远程同步任务'), Tr('RemoteTask.SelectDevices', '请至少选择一台设备'));
    Exit;
  end;
  
  Result := True;
end;

procedure TNewRemoteTaskForm.BtnBrowsePathClick(Sender: TObject);
var
  Path: string;
begin
  Path := BrowseForFolder(Tr('RemoteTask.SelectLocalFolder', '选择本地文件夹'));
  if Path <> '' then
    EditLocalPath.Text := Path;
end;

procedure TNewRemoteTaskForm.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TNewRemoteTaskForm.BtnCreateClick(Sender: TObject);
begin
  if ValidateInput then
  begin
    FTaskData.FolderLabel := EditFolderLabel.Text;
    FTaskData.FolderID := EditFolderID.Text;
    FTaskData.LocalPath := EditLocalPath.Text;
    FTaskData.SyncType := ComboSyncType.ItemIndex;
    FTaskData.VersioningMode := ComboVersioning.ItemIndex;
    FTaskData.DeviceIDs := GetSelectedDevices;
    FTaskData.Enabled := True;
    
    ModalResult := mrOk;
  end;
end;

procedure TNewRemoteTaskForm.BtnManageDevicesClick(Sender: TObject);
begin
  if Assigned(FOnManageDevices) then
    FOnManageDevices(Self);
end;

procedure TNewRemoteTaskForm.ReflowLayout;
const
  GAP_SMALL = 4;
  GAP_SECTION = 12;
  FOLDER_HINT_HEIGHT = 44;
  HINT_HEIGHT = 36;
var
  RowBottom: Single;
begin
  if not Assigned(EditFolderLabel) then Exit;

  // 基础区域：文件夹名称
  EditFolderLabel.Position.Y := LblFolderLabel.Position.Y + LblFolderLabel.Height + GAP_SMALL;

  // 文件夹ID + 说明
  LblFolderID.Position.Y := EditFolderLabel.Position.Y + EditFolderLabel.Height + GAP_SECTION;
  EditFolderID.Position.Y := LblFolderID.Position.Y + LblFolderID.Height + GAP_SMALL;
  LblFolderIDHint.Position.Y := EditFolderID.Position.Y + EditFolderID.Height + 2;
  LblFolderIDHint.Height := FOLDER_HINT_HEIGHT;

  // 本地路径
  LblLocalPath.Position.Y := LblFolderIDHint.Position.Y + LblFolderIDHint.Height + GAP_SECTION;
  LayoutPath.Position.Y := LblLocalPath.Position.Y + LblLocalPath.Height + GAP_SMALL;

  // 同步类型 + 版本管理
  LblSyncType.Position.Y := LayoutPath.Position.Y + LayoutPath.Height + GAP_SECTION;
  ComboSyncType.Position.Y := LblSyncType.Position.Y + LblSyncType.Height + GAP_SMALL;
  LblSyncTypeHint.Position.Y := ComboSyncType.Position.Y + ComboSyncType.Height + 2;
  LblSyncTypeHint.Height := HINT_HEIGHT;

  LblVersioning.Position.Y := LblSyncType.Position.Y;
  ComboVersioning.Position.Y := ComboSyncType.Position.Y;
  LblVersioningHint.Position.Y := LblSyncTypeHint.Position.Y;
  LblVersioningHint.Height := HINT_HEIGHT;

  RowBottom := LblSyncTypeHint.Position.Y + LblSyncTypeHint.Height;
  if (LblVersioningHint.Position.Y + LblVersioningHint.Height) > RowBottom then
    RowBottom := LblVersioningHint.Position.Y + LblVersioningHint.Height;

  // 设备列表
  LblDevices.Position.Y := RowBottom + GAP_SECTION;
  ListDevices.Position.Y := LblDevices.Position.Y + LblDevices.Height + GAP_SMALL;

  // 设备管理按钮（放在设备标题右侧）
  if Assigned(BtnManageDevices) then
  begin
    BtnManageDevices.Position.X := ListDevices.Position.X + ListDevices.Width - BtnManageDevices.Width;
    BtnManageDevices.Position.Y := LblDevices.Position.Y - 2;
  end;
end;

end.
