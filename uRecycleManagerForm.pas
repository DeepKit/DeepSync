unit uRecycleManagerForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.StrUtils,
  System.IOUtils,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.ComCtrls, Vcl.Menus, Winapi.ShellAPI,
  FireDAC.Comp.Client, FireDAC.Stan.Param,
  uSyncDatabase, uDelayedDelete;

type
  TfrmRecycleManager = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    btnRefresh: TButton;
    lvRecycleItems: TListView;
    pnlBottom: TPanel;
    btnClose: TButton;
    lblSummary: TLabel;
    procedure FormShow(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
  private
    FDatabase: TSyncDatabase;
    FPopup: TPopupMenu;
    FTaskFilter: TComboBox;
    FTaskIds: TStringList;
    FInitialized: Boolean;
    FTotalSize: Int64;
    procedure LoadRecycleItems;
    procedure UpdateSummary;
    procedure SetupUIRuntime;
    procedure SetupPopupMenu;
    procedure TaskFilterChange(Sender: TObject);
    procedure ActPreviewClick(Sender: TObject);
    procedure ActRestoreClick(Sender: TObject);
    procedure ActDeleteClick(Sender: TObject);
    procedure ActRevealClick(Sender: TObject);
    procedure BtnEmptyClick(Sender: TObject);
    function GetSelectedId: Integer;
    function GetSelectedRecyclePath(out APath: string): Boolean;
    function GetSelectedOriginalPath(out APath: string): Boolean;
    function ExtractBasePathFromRecycle(const RecyclePath: string): string;
  public
    procedure Initialize(ADatabase: TSyncDatabase);
  end;

implementation

{$R *.dfm}

procedure TfrmRecycleManager.btnRefreshClick(Sender: TObject);
begin
  LoadRecycleItems;
end;

procedure TfrmRecycleManager.FormShow(Sender: TObject);
begin
  if not FInitialized then
  begin
    SetupUIRuntime;
    SetupPopupMenu;
    FInitialized := True;
  end;
  LoadRecycleItems;
end;

procedure TfrmRecycleManager.Initialize(ADatabase: TSyncDatabase);
begin
  FDatabase := ADatabase;
end;

procedure TfrmRecycleManager.LoadRecycleItems;
var
  Query: TFDQuery;
  Item: TListItem;
  TaskName: string;
  DeletedAtStr: string;
  ScheduledStr: string;
  PurgedStr: string;
  SizeValue: Double;
  TaskIdFilter: Integer;
const
  SQL_TEXT =
    'SELECT ri.id, ri.task_id, st.name AS task_name, ' +
    'ri.original_path, ri.recycle_path, ri.deleted_at, ri.scheduled_purge, ' +
    'ri.file_size, ri.is_purged ' +
    'FROM recycle_items ri ' +
    'LEFT JOIN sync_tasks st ON st.id = ri.task_id ';
begin
  lvRecycleItems.Items.BeginUpdate;
  try
    lvRecycleItems.Items.Clear;
    FTotalSize := 0;

    if not Assigned(FDatabase) or not Assigned(FDatabase.Connection) then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FDatabase.Connection;
      // optional filter by task
      TaskIdFilter := -1;
      if Assigned(FTaskFilter) and Assigned(FTaskIds) and (FTaskFilter.ItemIndex >= 0) and (FTaskFilter.ItemIndex < FTaskIds.Count) then
      begin
        TaskIdFilter := StrToIntDef(FTaskIds[FTaskFilter.ItemIndex], -1);
      end;

      if TaskIdFilter > 0 then
        Query.SQL.Text := SQL_TEXT + 'WHERE ri.task_id = :tid ORDER BY ri.deleted_at DESC'
      else
        Query.SQL.Text := SQL_TEXT + 'ORDER BY ri.deleted_at DESC';

      if TaskIdFilter > 0 then
        Query.ParamByName('tid').AsInteger := TaskIdFilter;
      Query.Open;
      while not Query.Eof do
      begin
        TaskName := Query.FieldByName('task_name').AsString;
        if TaskName = '' then
          TaskName := Format('任务 #%d', [Query.FieldByName('task_id').AsInteger]);

        if Query.FieldByName('deleted_at').IsNull then
          DeletedAtStr := ''
        else
          DeletedAtStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', Query.FieldByName('deleted_at').AsDateTime);

        if Query.FieldByName('scheduled_purge').IsNull then
          ScheduledStr := ''
        else
          ScheduledStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', Query.FieldByName('scheduled_purge').AsDateTime);

        SizeValue := Query.FieldByName('file_size').AsFloat;
        FTotalSize := FTotalSize + Trunc(SizeValue);
        PurgedStr := IfThen(Query.FieldByName('is_purged').AsBoolean, '是', '否');

        Item := lvRecycleItems.Items.Add;
        Item.Caption := TaskName;
        Item.SubItems.Add(Query.FieldByName('original_path').AsString);
        Item.SubItems.Add(Query.FieldByName('recycle_path').AsString);
        Item.SubItems.Add(DeletedAtStr);
        Item.SubItems.Add(ScheduledStr);
        Item.SubItems.Add(FormatFloat('#,##0', SizeValue));
        Item.SubItems.Add(PurgedStr);
        // store ID in Data
        Item.Data := Pointer(NativeInt(Query.FieldByName('id').AsInteger));

        Query.Next;
      end;
    finally
      Query.Free;
    end;
  finally
    lvRecycleItems.Items.EndUpdate;
    UpdateSummary;
  end;
end;

procedure TfrmRecycleManager.UpdateSummary;
begin
  lblSummary.Caption := Format('共 %d 个回收文件 | 总大小 %s', [lvRecycleItems.Items.Count, FormatFloat('#,##0', FTotalSize)]);
end;

procedure TfrmRecycleManager.SetupUIRuntime;
var
  Lbl: TLabel;
  BtnEmpty: TButton;
  Q: TFDQuery;
begin
  // Task filter
  if not Assigned(FTaskIds) then FTaskIds := TStringList.Create;
  Lbl := TLabel.Create(Self);
  Lbl.Parent := pnlTop;
  Lbl.Caption := '任务筛选：';
  Lbl.Left := lblTitle.Left;
  Lbl.Top := lblTitle.Top + lblTitle.Height + 6;

  FTaskFilter := TComboBox.Create(Self);
  FTaskFilter.Parent := pnlTop;
  FTaskFilter.Left := Lbl.Left + Lbl.Width + 8;
  FTaskFilter.Top := Lbl.Top - 4;
  FTaskFilter.Width := 240;
  FTaskFilter.Style := csDropDownList;
  FTaskFilter.OnChange := TaskFilterChange;

  // load tasks into filter
  FTaskFilter.Items.BeginUpdate;
  try
    FTaskFilter.Items.Clear;
    FTaskIds.Clear;
    FTaskFilter.Items.Add('全部任务');
    FTaskIds.Add('0');
    if Assigned(FDatabase) and Assigned(FDatabase.Connection) then
    begin
      Q := TFDQuery.Create(nil);
      try
        Q.Connection := FDatabase.Connection;
        Q.SQL.Text := 'SELECT id, name FROM sync_tasks ORDER BY name';
        Q.Open;
        while not Q.Eof do
        begin
          FTaskFilter.Items.Add(Q.FieldByName('name').AsString);
          FTaskIds.Add(IntToStr(Q.FieldByName('id').AsInteger));
          Q.Next;
        end;
      finally
        Q.Free;
      end;
    end;
    FTaskFilter.ItemIndex := 0;
  finally
    FTaskFilter.Items.EndUpdate;
  end;

  // Empty bin button
  BtnEmpty := TButton.Create(Self);
  BtnEmpty.Parent := pnlBottom;
  BtnEmpty.Caption := '清空回收站';
  BtnEmpty.Left := btnClose.Left - 100 - 8;
  BtnEmpty.Top := btnClose.Top;
  BtnEmpty.Width := 100;
  BtnEmpty.OnClick := BtnEmptyClick;
end;

procedure TfrmRecycleManager.BtnEmptyClick(Sender: TObject);
var
  RecyclePath, BasePath: string;
  Q2: TFDQuery;
  FilterTaskID: Integer;
begin
  if lvRecycleItems.Items.Count = 0 then Exit;
  if MessageDlg('确定要清空回收站吗？此操作不可恢复。', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;
  // derive base path from first item
  if not GetSelectedRecyclePath(RecyclePath) then
  begin
    // if none selected, pick first
    if lvRecycleItems.Items.Count > 0 then
      RecyclePath := lvRecycleItems.Items[0].SubItems[1]
    else
      Exit;
  end;
  BasePath := ExtractBasePathFromRecycle(RecyclePath);
  if BasePath = '' then Exit;
  TDelayedDeleteManager.EmptyRecycleBin(BasePath);
  // mark purged in DB for current filter
  if Assigned(FDatabase) and Assigned(FDatabase.Connection) then
  begin
    FilterTaskID := -1;
    if Assigned(FTaskFilter) and (FTaskFilter.ItemIndex >= 0) and (FTaskFilter.ItemIndex < FTaskIds.Count) then
      FilterTaskID := StrToIntDef(FTaskIds[FTaskFilter.ItemIndex], -1);
    Q2 := TFDQuery.Create(nil);
    try
      Q2.Connection := FDatabase.Connection;
      if FilterTaskID > 0 then
      begin
        Q2.SQL.Text := 'UPDATE recycle_items SET is_purged = 1 WHERE task_id = :tid';
        Q2.ParamByName('tid').AsInteger := FilterTaskID;
      end
      else
        Q2.SQL.Text := 'UPDATE recycle_items SET is_purged = 1';
      Q2.ExecSQL;
    finally
      Q2.Free;
    end;
  end;
  LoadRecycleItems;
end;

procedure TfrmRecycleManager.SetupPopupMenu;
var
  MI: TMenuItem;
begin
  FPopup := TPopupMenu.Create(Self);
  // 预览
  MI := TMenuItem.Create(FPopup);
  MI.Caption := '预览(&V)';
  MI.OnClick := ActPreviewClick;
  FPopup.Items.Add(MI);
  // 恢复
  MI := TMenuItem.Create(FPopup);
  MI.Caption := '恢复到原位置(&R)';
  MI.OnClick := ActRestoreClick;
  FPopup.Items.Add(MI);
  // 永久删除
  MI := TMenuItem.Create(FPopup);
  MI.Caption := '永久删除(&D)';
  MI.OnClick := ActDeleteClick;
  FPopup.Items.Add(MI);
  // 在资源管理器中显示
  MI := TMenuItem.Create(FPopup);
  MI.Caption := '在资源管理器中显示(&E)';
  MI.OnClick := ActRevealClick;
  FPopup.Items.Add(MI);
  lvRecycleItems.PopupMenu := FPopup;
  // 双击预览
  lvRecycleItems.OnDblClick := ActPreviewClick;
end;

procedure TfrmRecycleManager.TaskFilterChange(Sender: TObject);
begin
  LoadRecycleItems;
end;

function TfrmRecycleManager.GetSelectedId: Integer;
begin
  Result := 0;
  if Assigned(lvRecycleItems.Selected) and Assigned(lvRecycleItems.Selected.Data) then
    Result := Integer(NativeInt(lvRecycleItems.Selected.Data));
end;

function TfrmRecycleManager.GetSelectedRecyclePath(out APath: string): Boolean;
begin
  Result := False;
  APath := '';
  if Assigned(lvRecycleItems.Selected) and (lvRecycleItems.Selected.SubItems.Count >= 2) then
  begin
    APath := lvRecycleItems.Selected.SubItems[1];
    Result := APath <> '';
  end;
end;

function TfrmRecycleManager.GetSelectedOriginalPath(out APath: string): Boolean;
begin
  Result := False;
  APath := '';
  if Assigned(lvRecycleItems.Selected) and (lvRecycleItems.Selected.SubItems.Count >= 1) then
  begin
    APath := lvRecycleItems.Selected.SubItems[0];
    Result := APath <> '';
  end;
end;

function TfrmRecycleManager.ExtractBasePathFromRecycle(const RecyclePath: string): string;
var
  P: Integer;
  Lower: string;
  Marker: string;
begin
  Result := '';
  Lower := RecyclePath.ToLower;
  Marker := '\' + RECYCLE_DIR_NAME.ToLower;
  P := Pos(Marker, Lower);
  if P > 0 then
    Result := Copy(RecyclePath, 1, P-1);
end;

procedure TfrmRecycleManager.ActPreviewClick(Sender: TObject);
var
  Path: string;
begin
  if GetSelectedRecyclePath(Path) then
    ShellExecute(0, 'open', PChar(Path), nil, nil, SW_SHOWNORMAL);
end;

procedure TfrmRecycleManager.ActRestoreClick(Sender: TObject);
var
  Recycled, Original: string;
  Q: TFDQuery;
  Id: Integer;
begin
  if not GetSelectedRecyclePath(Recycled) then Exit;
  if not GetSelectedOriginalPath(Original) then Exit;
  if TFile.Exists(Original) then
  begin
    if MessageDlg('原位置已存在同名文件，是否覆盖？', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
    try
      TFile.Delete(Original);
    except
    end;
  end;
  if TDelayedDeleteManager.RestoreFromRecycle(Recycled, Original) then
  begin
    // 删除数据库记录
    Id := GetSelectedId;
    if (Id > 0) and Assigned(FDatabase) and Assigned(FDatabase.Connection) then
    begin
      Q := TFDQuery.Create(nil);
      try
        Q.Connection := FDatabase.Connection;
        Q.SQL.Text := 'DELETE FROM recycle_items WHERE id = :id';
        Q.ParamByName('id').AsInteger := Id;
        Q.ExecSQL;
      finally
        Q.Free;
      end;
    end;
    LoadRecycleItems;
  end
  else
    ShowMessage('恢复失败。');
end;

procedure TfrmRecycleManager.ActDeleteClick(Sender: TObject);
var
  Recycled: string;
  Q: TFDQuery;
  Id: Integer;
begin
  if not GetSelectedRecyclePath(Recycled) then Exit;
  if MessageDlg('确定要永久删除选中文件吗？此操作不可恢复。', mtWarning, [mbYes, mbNo], 0) <> mrYes then Exit;
  try
    if TFile.Exists(Recycled) then
      TFile.Delete(Recycled);
  except
  end;
  // 标记为已清理
  Id := GetSelectedId;
  if (Id > 0) and Assigned(FDatabase) and Assigned(FDatabase.Connection) then
  begin
    Q := TFDQuery.Create(nil);
    try
      Q.Connection := FDatabase.Connection;
      Q.SQL.Text := 'UPDATE recycle_items SET is_purged = 1 WHERE id = :id';
      Q.ParamByName('id').AsInteger := Id;
      Q.ExecSQL;
    finally
      Q.Free;
    end;
  end;
  LoadRecycleItems;
end;

procedure TfrmRecycleManager.ActRevealClick(Sender: TObject);
var
  Path: string;
  Cmd: string;
begin
  if GetSelectedRecyclePath(Path) then
  begin
    Cmd := '/select,"' + Path + '"';
    ShellExecute(0, 'open', 'explorer.exe', PChar(Cmd), nil, SW_SHOWNORMAL);
  end;
end;
end.
