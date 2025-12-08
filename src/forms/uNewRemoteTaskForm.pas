unit uNewRemoteTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects, FMX.Memo,
  uAppTheme;

type
  TRemoteTaskData = record
    FolderID: string;
    FolderLabel: string;
    LocalPath: string;
    SyncType: Integer;        // 0=发送与接收, 1=仅发送, 2=仅接收
    VersioningMode: Integer;  // 0=无, 1=简单, 2=带时间戳
    DeviceIDs: TArray<string>;
    Enabled: Boolean;
  end;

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
    LayoutButtons: TLayout;
    BtnCancel: TRectangle;
    LblBtnCancel: TLabel;
    BtnCreate: TRectangle;
    LblBtnCreate: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure BtnBrowsePathClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure BtnCreateClick(Sender: TObject);
  private
    FTaskData: TRemoteTaskData;
    FIsEdit: Boolean;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateDynamicControls;
    procedure ComboSyncTypeChange(Sender: TObject);
    procedure ComboVersioningChange(Sender: TObject);
    function ValidateInput: Boolean;
    function GenerateFolderID: string;
  public
    property TaskData: TRemoteTaskData read FTaskData write FTaskData;
    property IsEdit: Boolean read FIsEdit write FIsEdit;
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
  FMX.Platform;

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
  FTaskData.Enabled := True;
  CreateDynamicControls;
  ApplyTheme;
  InitializeUI;
end;

procedure TNewRemoteTaskForm.CreateDynamicControls;
begin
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
    0: LblSyncTypeHint.Text := '双向同步：本地和远程设备相互同步，保持文件一致';
    1: LblSyncTypeHint.Text := '仅发送：本地文件发送到远程，远程更改不会同步回来';
    2: LblSyncTypeHint.Text := '仅接收：接收远程文件，本地更改不会发送出去';
  end;
end;

procedure TNewRemoteTaskForm.ComboVersioningChange(Sender: TObject);
begin
  case ComboVersioning.ItemIndex of
    0: LblVersioningHint.Text := '不保留历史版本，文件覆盖后旧版本丢失';
    1: LblVersioningHint.Text := '保留被覆盖文件到 .stversions 目录';
    2: LblVersioningHint.Text := '保留带时间戳的历史版本，可追溯文件变更';
  end;
end;

procedure TNewRemoteTaskForm.ApplyTheme;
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
  
  // 标签
  LblFolderLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblFolderID.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblLocalPath.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblSyncType.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblVersioning.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblDevices.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 说明标签样式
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
end;

procedure TNewRemoteTaskForm.InitializeUI;
begin
  LblTitle.Text := '🌐 新建远程同步任务';
  LblFolderLabel.Text := '文件夹名称';
  LblFolderID.Text := '文件夹ID';
  LblLocalPath.Text := '本地路径';
  LblSyncType.Text := '同步类型';
  LblVersioning.Text := '版本管理';
  LblDevices.Text := '同步设备';
  LblBtnBrowsePath.Text := '浏览...';
  LblBtnCancel.Text := '取消';
  LblBtnCreate.Text := '创建任务';
  
  // 生成默认ID
  EditFolderID.Text := GenerateFolderID;
  
  // 同步类型
  ComboSyncType.Items.Clear;
  ComboSyncType.Items.Add('发送与接收');
  ComboSyncType.Items.Add('仅发送');
  ComboSyncType.Items.Add('仅接收');
  ComboSyncType.ItemIndex := 0;
  
  // 版本管理
  ComboVersioning.Items.Clear;
  ComboVersioning.Items.Add('无');
  ComboVersioning.Items.Add('简单版本');
  ComboVersioning.Items.Add('带时间戳');
  ComboVersioning.ItemIndex := 0;
  
  // 触发初始说明更新
  ComboSyncTypeChange(nil);
  ComboVersioningChange(nil);
end;

procedure TNewRemoteTaskForm.LoadTaskData(const AData: TRemoteTaskData);
begin
  FTaskData := AData;
  FIsEdit := True;
  
  EditFolderLabel.Text := AData.FolderLabel;
  EditFolderID.Text := AData.FolderID;
  EditFolderID.ReadOnly := True; // 编辑时不可修改ID
  EditLocalPath.Text := AData.LocalPath;
  ComboSyncType.ItemIndex := AData.SyncType;
  ComboVersioning.ItemIndex := AData.VersioningMode;
  
  // 更新说明
  ComboSyncTypeChange(nil);
  ComboVersioningChange(nil);
  
  LblTitle.Text := '🌐 编辑远程同步任务';
  LblBtnCreate.Text := '保存更改';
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
    Item.Text := '⚠️ 尚未添加任何设备';
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 25;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.Warning;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := '请先执行以下步骤：';
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 22;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := '1. 设置 → 复制本机设备 ID → 发给对方';
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := '2. 获取对方设备 ID → 设备管理 → 添加';
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
    
    Item := TListBoxItem.Create(ListDevices);
    Item.Text := '3. 等待双方都添加完成后，设备将出现在此';
    Item.Enabled := False;
    Item.Selectable := False;
    Item.Height := 20;
    Item.StyledSettings := [];
    Item.TextSettings.FontColor := TAppTheme.TextMuted;
    Item.TextSettings.Font.Size := 11;
    ListDevices.AddObject(Item);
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
    ShowMessage('请输入文件夹名称');
    EditFolderLabel.SetFocus;
    Exit;
  end;
  
  if Trim(EditFolderID.Text) = '' then
  begin
    ShowMessage('请输入文件夹ID');
    EditFolderID.SetFocus;
    Exit;
  end;
  
  if Trim(EditLocalPath.Text) = '' then
  begin
    ShowMessage('请选择本地路径');
    EditLocalPath.SetFocus;
    Exit;
  end;
  
  Result := True;
end;

procedure TNewRemoteTaskForm.BtnBrowsePathClick(Sender: TObject);
var
  Path: string;
begin
Path := BrowseForFolder('选择本地文件夹');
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

end.
