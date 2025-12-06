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
    LblVersioning: TLabel;
    ComboVersioning: TComboBox;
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
  Winapi.Windows, Winapi.ShlObj, Winapi.ActiveX,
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
  ApplyTheme;
  InitializeUI;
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
  
  LblTitle.Text := '🌐 编辑远程同步任务';
  LblBtnCreate.Text := '保存更改';
end;

procedure TNewRemoteTaskForm.LoadAvailableDevices(const ADevices, ADeviceNames: TArray<string>);
var
  I: Integer;
  Item: TListBoxItem;
begin
  ListDevices.Items.Clear;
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

{$IFDEF MSWINDOWS}
function BrowseForFolderRemote(const ATitle: string): string;
var
  BrowseInfo: TBrowseInfo;
  ItemIDList: PItemIDList;
  DisplayName: array[0..MAX_PATH] of Char;
  PathBuf: array[0..MAX_PATH] of Char;
begin
  Result := '';
  FillChar(BrowseInfo, SizeOf(BrowseInfo), 0);
  BrowseInfo.hwndOwner := 0;
  BrowseInfo.pszDisplayName := @DisplayName[0];
  BrowseInfo.lpszTitle := PChar(ATitle);
  BrowseInfo.ulFlags := BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE;
  
  CoInitialize(nil);
  try
    ItemIDList := SHBrowseForFolder(BrowseInfo);
    if ItemIDList <> nil then
    begin
      if SHGetPathFromIDList(ItemIDList, PathBuf) then
        Result := PathBuf;
      CoTaskMemFree(ItemIDList);
    end;
  finally
    CoUninitialize;
  end;
end;
{$ELSE}
function BrowseForFolderRemote(const ATitle: string): string;
begin
  Result := '';
end;
{$ENDIF}

procedure TNewRemoteTaskForm.BtnBrowsePathClick(Sender: TObject);
var
  Path: string;
begin
  Path := BrowseForFolderRemote('选择本地文件夹');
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
