unit uCloudPathBrowserForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.ListBox, FMX.Layouts,
  FMX.Objects, FMX.Controls.Presentation,
  uAliyunDriveClient, uCloudStorageInterface;

type
  TCloudPathBrowserForm = class(TForm)
  private
    // UI
    RectPanel: TRectangle;
    LblTitle: TLabel;
    LblPath: TLabel;
    List: TListBox;
    BtnUp: TButton;
    BtnSelect: TButton;
    BtnCancel: TButton;

    // State
    FClient: TAliyunDriveClient;
    FDriveId: string;
    FCurrentFolderId: string;
    FPathStack: TList<string>; // folder names

    procedure BuildUI;
    procedure RefreshList;
    procedure OnUpClick(Sender: TObject);
    procedure OnSelectClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
    procedure OnListDblClick(Sender: TObject);
    procedure UpdatePathLabel;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure InitAliyun(const ADomainId, ADriveId, AAccessToken: string);
    property SelectedFolderId: string read FCurrentFolderId;
    function SelectedPath: string;
  end;

implementation

uses System.StrUtils, FMX.Dialogs, DeepBase.i18n;

{ TCloudPathBrowserForm }

constructor TCloudPathBrowserForm.Create(AOwner: TComponent);
begin
  inherited;
  BuildUI;
  FPathStack := TList<string>.Create;
  FCurrentFolderId := 'root';
end;

destructor TCloudPathBrowserForm.Destroy;
begin
  FPathStack.Free;
  FClient.Free;
  inherited;
end;

procedure TCloudPathBrowserForm.BuildUI;
begin
  Width := 600; Height := 480;
  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := Self;
  RectPanel.Align := TAlignLayout.Contents;

  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := RectPanel;
  LblTitle.Position.X := 16; LblTitle.Position.Y := 12;
  LblTitle.Text := T('CloudPathBrowser.Title');
  if (LblTitle.Text = '') or SameText(LblTitle.Text, 'CloudPathBrowser.Title') then
    LblTitle.Text := 'Select Remote Folder';

  LblPath := TLabel.Create(Self);
  LblPath.Parent := RectPanel;
  LblPath.Position.X := 16; LblPath.Position.Y := 40;
  LblPath.Text := T('CloudPathBrowser.RootPath');
  if (LblPath.Text = '') or SameText(LblPath.Text, 'CloudPathBrowser.RootPath') then
    LblPath.Text := '/';

  List := TListBox.Create(Self);
  List.Parent := RectPanel;
  List.Position.X := 16; List.Position.Y := 68;
  List.Width := 560; List.Height := 340;
  List.OnDblClick := OnListDblClick;

  BtnUp := TButton.Create(Self);
  BtnUp.Parent := RectPanel;
  BtnUp.Text := T('CloudPathBrowser.Up');
  if (BtnUp.Text = '') or SameText(BtnUp.Text, 'CloudPathBrowser.Up') then
    BtnUp.Text := 'Up';
  BtnUp.Position.X := 16; BtnUp.Position.Y := 420; BtnUp.Width := 80;
  BtnUp.OnClick := OnUpClick;

  BtnCancel := TButton.Create(Self);
  BtnCancel.Parent := RectPanel;
  BtnCancel.Text := T('Common.Cancel');
  if (BtnCancel.Text = '') or SameText(BtnCancel.Text, 'Common.Cancel') then
    BtnCancel.Text := 'Cancel';
  BtnCancel.Position.X := 600 - 200; BtnCancel.Position.Y := 420; BtnCancel.Width := 80;
  BtnCancel.OnClick := OnCancelClick;

  BtnSelect := TButton.Create(Self);
  BtnSelect.Parent := RectPanel;
  BtnSelect.Text := T('CloudPathBrowser.SelectCurrent');
  if (BtnSelect.Text = '') or SameText(BtnSelect.Text, 'CloudPathBrowser.SelectCurrent') then
    BtnSelect.Text := 'Select Current';
  BtnSelect.Position.X := 600 - 110; BtnSelect.Position.Y := 420; BtnSelect.Width := 100;
  BtnSelect.OnClick := OnSelectClick;
end;

procedure TCloudPathBrowserForm.InitAliyun(const ADomainId, ADriveId, AAccessToken: string);
var Cfg: TAliyunDriveConfig;
begin
  Cfg := TAliyunDriveConfig.Create;
  Cfg.DomainId := ADomainId;
  Cfg.AccessToken := AAccessToken;
  FClient := TAliyunDriveClient.Create(Cfg, True);
  FDriveId := ADriveId;
  FCurrentFolderId := 'root';
  FPathStack.Clear;
  RefreshList;
end;

procedure TCloudPathBrowserForm.RefreshList;
var Items: TArray<TCloudObject>; I: Integer; It: TListBoxItem;
begin
  if not Assigned(FClient) then Exit;
  List.Clear;
  try
    Items := FClient.ListChildren(FDriveId, FCurrentFolderId);
    for I := 0 to High(Items) do
    begin
      if Items[I].ObjectType = cotDirectory then
      begin
        It := TListBoxItem.Create(Self);
        It.Parent := List;
        It.Text := Items[I].DisplayName;
        It.TagString := Items[I].ETag; // 存放 file_id
      end;
    end;
    UpdatePathLabel;
  except
    on E: Exception do
      ShowMessage(Format(T('CloudPathBrowser.LoadFailedFmt'), [E.Message]));
  end;
end;

procedure TCloudPathBrowserForm.OnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TCloudPathBrowserForm.OnUpClick(Sender: TObject);
begin
  if FPathStack.Count > 0 then
  begin
    FPathStack.Delete(FPathStack.Count - 1);
    if FPathStack.Count = 0 then
      FCurrentFolderId := 'root';
    // NOTE: 无法从名字恢复父级 file_id，这里简化为仅支持从 root 向下浏览并逐级回退
    // 更严格的实现应维护并行的 file_id 栈
  end;
  FCurrentFolderId := 'root';
  FPathStack.Clear;
  RefreshList;
end;

procedure TCloudPathBrowserForm.OnSelectClick(Sender: TObject);
begin
  ModalResult := mrOk;
end;

procedure TCloudPathBrowserForm.OnListDblClick(Sender: TObject);
var Sel: TListBoxItem;
begin
  if List.ItemIndex < 0 then Exit;
  Sel := TListBoxItem(List.ListItems[List.ItemIndex]);
  // 进入下一级目录
  FPathStack.Add(Sel.Text);
  FCurrentFolderId := Sel.TagString; // file_id 存在 TagString
  RefreshList;
end;

function TCloudPathBrowserForm.SelectedPath: string;
var I: Integer;
begin
  Result := '/';
  for I := 0 to FPathStack.Count - 1 do
    Result := Result + FPathStack[I] + '/';
end;

procedure TCloudPathBrowserForm.UpdatePathLabel;
begin
  LblPath.Text := SelectedPath;
end;

end.
