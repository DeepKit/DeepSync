unit uSyncHistory;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.StrUtils,
  Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.Dialogs,
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Phys.SQLite, Data.DB, System.IOUtils,
  System.DateUtils,
  uDatabaseConfig;

type
  TfrmSyncHistory = class(TForm)
    cbTasks: TComboBox;
    lblTask: TLabel;
    lvHistory: TListView;
    btnClose: TButton;
    btnRefresh: TButton;
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure cbTasksChange(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
  private
    FConn: TFDConnection;
    FTaskId: string;
    FTaskIds: TStringList;
    FDateFrom: TDateTimePicker;
    FDateTo: TDateTimePicker;
    FDateFilter: TCheckBox;
    btnExport: TButton;
    FLblStats: TLabel;
    procedure EnsureDatabase;
    procedure LoadTasks;
    procedure LoadHistory;
    procedure DateFilterChanged(Sender: TObject);
    procedure lvHistoryDblClick(Sender: TObject);
    procedure btnExportClick(Sender: TObject);
    procedure UpdateStats;
  public
    class procedure ShowHistory(AOwner: TComponent; const ATaskId: string = ''); static;
  end;

implementation

{$R *.dfm}

class procedure TfrmSyncHistory.ShowHistory(AOwner: TComponent; const ATaskId: string);
var
  F: TfrmSyncHistory;
begin
  F := TfrmSyncHistory.Create(AOwner);
  try
    F.FTaskId := ATaskId;
    F.ShowModal;
  finally
    F.Free;
  end;
end;

procedure TfrmSyncHistory.EnsureDatabase;
begin
  if not Assigned(FConn) then
  begin
    FConn := TFDConnection.Create(Self);
    FConn.DriverName := 'SQLite';
    FConn.LoginPrompt := False;
    FConn.Params.Values['Database'] := TDatabaseConfig.GetDatabasePath;
    FConn.Connected := True;
  end;
end;

procedure TfrmSyncHistory.FormShow(Sender: TObject);
begin
  EnsureDatabase;
  if not Assigned(FTaskIds) then
    FTaskIds := TStringList.Create;
  // setup columns
  lvHistory.ViewStyle := vsReport;
  lvHistory.Columns.Clear;
  with lvHistory.Columns.Add do Caption := '开始时间';
  with lvHistory.Columns.Add do Caption := '结束时间';
  with lvHistory.Columns.Add do Caption := '状态';
  with lvHistory.Columns.Add do Caption := '错误信息';

  // setup runtime controls for date filter and export
  if not Assigned(FDateFilter) then
  begin
    FDateFilter := TCheckBox.Create(Self);
    FDateFilter.Parent := Self;
    FDateFilter.Caption := '按日期';
    FDateFilter.Top := cbTasks.Top + 2;
    FDateFilter.Left := cbTasks.Left + cbTasks.Width + 16;
    FDateFilter.OnClick := DateFilterChanged;
    FDateFilter.Anchors := [akTop, akLeft];
  end;
  if not Assigned(FDateFrom) then
  begin
    FDateFrom := TDateTimePicker.Create(Self);
    FDateFrom.Parent := Self;
    FDateFrom.Kind := dtkDate;
    FDateFrom.Format := 'yyyy-MM-dd';
    FDateFrom.Date := Date;
    FDateFrom.Top := cbTasks.Top;
    FDateFrom.Left := FDateFilter.Left + FDateFilter.Width + 8;
    FDateFrom.OnChange := DateFilterChanged;
    FDateFrom.Anchors := [akTop, akLeft];
  end;
  if not Assigned(FDateTo) then
  begin
    FDateTo := TDateTimePicker.Create(Self);
    FDateTo.Parent := Self;
    FDateTo.Kind := dtkDate;
    FDateTo.Format := 'yyyy-MM-dd';
    FDateTo.Date := Date;
    FDateTo.Top := cbTasks.Top;
    FDateTo.Left := FDateFrom.Left + FDateFrom.Width + 8;
    FDateTo.OnChange := DateFilterChanged;
    FDateTo.Anchors := [akTop, akLeft];
  end;
  if not Assigned(btnExport) then
  begin
    btnExport := TButton.Create(Self);
    btnExport.Parent := Self;
    btnExport.Caption := '导出CSV';
    btnExport.Top := btnRefresh.Top;
    btnExport.Left := btnRefresh.Left + btnRefresh.Width + 8;
    btnExport.OnClick := btnExportClick;
    btnExport.Anchors := [akTop, akLeft];
  end;

  // double-click to view error details
  lvHistory.OnDblClick := lvHistoryDblClick;

  // stats label at bottom-left
  if not Assigned(FLblStats) then
  begin
    FLblStats := TLabel.Create(Self);
    FLblStats.Parent := Self;
    FLblStats.AutoSize := True;
    FLblStats.Caption := '';
    FLblStats.Left := lvHistory.Left;
    try
      FLblStats.Top := btnClose.Top + 3;
    except
      FLblStats.Top := ClientHeight - 24;
    end;
    FLblStats.Anchors := [akLeft, akBottom];
  end;

  LoadTasks;
  LoadHistory;
end;

procedure TfrmSyncHistory.FormDestroy(Sender: TObject);
begin
  if Assigned(FConn) then
  begin
    try FConn.Connected := False; except end;
    FreeAndNil(FConn);
  end;
  FreeAndNil(FTaskIds);
end;

procedure TfrmSyncHistory.LoadTasks;
var
  Q: TFDQuery;
  Id: Integer;
  TaskName: string;
  I, IndexToSelect: Integer;
begin
  cbTasks.Items.BeginUpdate;
  try
    cbTasks.Clear;
    if not Assigned(FTaskIds) then
      FTaskIds := TStringList.Create
    else
      FTaskIds.Clear;
    cbTasks.Items.Add('全部任务');
    FTaskIds.Add('');
    EnsureDatabase;
    Q := TFDQuery.Create(Self);
    try
      Q.Connection := FConn;
      Q.SQL.Text := 'SELECT id, name FROM sync_tasks ORDER BY name';
      Q.Open;
      while not Q.Eof do
      begin
        Id := Q.FieldByName('id').AsInteger;
        TaskName := Q.FieldByName('name').AsString;
        cbTasks.Items.Add(TaskName);
        FTaskIds.Add(IntToStr(Id));
        Q.Next;
      end;
    finally
      Q.Free;
    end;
  finally
    cbTasks.Items.EndUpdate;
  end;
  // preselect
  IndexToSelect := 0;
  if FTaskId <> '' then
  begin
    for I := 1 to FTaskIds.Count - 1 do
      if SameText(FTaskIds[I], FTaskId) then
      begin
        IndexToSelect := I;
        Break;
      end;
  end;
  cbTasks.ItemIndex := IndexToSelect;
end;

procedure TfrmSyncHistory.LoadHistory;
var
  Q: TFDQuery;
  It: TListItem;
  SelId: string;
  SQLText: string;
  HasWhere: Boolean;
  FromDT, ToDT: TDateTime;
begin
  lvHistory.Items.BeginUpdate;
  try
    lvHistory.Items.Clear;
    EnsureDatabase;
    // selected task id
    SelId := '';
    if (cbTasks.ItemIndex >= 0) and (cbTasks.ItemIndex < FTaskIds.Count) then
      SelId := FTaskIds[cbTasks.ItemIndex];
    Q := TFDQuery.Create(Self);
    try
      Q.Connection := FConn;
      SQLText := 'SELECT start_time, end_time, status, error_message FROM sync_history';
      HasWhere := False;
      if SelId <> '' then
      begin
        SQLText := SQLText + ' WHERE task_id = :id';
        HasWhere := True;
      end;
      if Assigned(FDateFilter) and FDateFilter.Checked and Assigned(FDateFrom) and Assigned(FDateTo) then
      begin
        if HasWhere then SQLText := SQLText + ' AND ' else SQLText := SQLText + ' WHERE ';
        SQLText := SQLText + ' start_time >= :from AND start_time < :to';
      end;
      SQLText := SQLText + ' ORDER BY start_time DESC';
      Q.SQL.Text := SQLText;

      if SelId <> '' then
        Q.ParamByName('id').AsInteger := StrToIntDef(SelId, 0);
      if Assigned(FDateFilter) and FDateFilter.Checked and Assigned(FDateFrom) and Assigned(FDateTo) then
      begin
        FromDT := StartOfTheDay(FDateFrom.Date);
        ToDT := IncDay(StartOfTheDay(FDateTo.Date), 1);
        Q.ParamByName('from').AsDateTime := FromDT;
        Q.ParamByName('to').AsDateTime := ToDT;
      end;
      Q.Open;
      while not Q.Eof do
      begin
        It := lvHistory.Items.Add;
        It.Caption := Q.FieldByName('start_time').AsString;
        It.SubItems.Add(Q.FieldByName('end_time').AsString);
        It.SubItems.Add(Q.FieldByName('status').AsString);
        It.SubItems.Add(Q.FieldByName('error_message').AsString);
        Q.Next;
      end;
    finally
      Q.Free;
    end;
  finally
    lvHistory.Items.EndUpdate;
  end;
  UpdateStats;
end;

procedure TfrmSyncHistory.cbTasksChange(Sender: TObject);
begin
  LoadHistory;
end;

procedure TfrmSyncHistory.btnRefreshClick(Sender: TObject);
begin
  LoadHistory;
end;

procedure TfrmSyncHistory.DateFilterChanged(Sender: TObject);
begin
  LoadHistory;
end;

procedure TfrmSyncHistory.lvHistoryDblClick(Sender: TObject);
var
  It: TListItem;
  Msg: string;
begin
  It := lvHistory.ItemFocused;
  if Assigned(It) then
  begin
    if It.SubItems.Count >= 3 then
      Msg := It.SubItems[2]
    else
      Msg := '';
    if Msg <> '' then
      MessageDlg(Msg, mtError, [mbOK], 0)
    else
      MessageDlg('没有错误信息。', mtInformation, [mbOK], 0);
  end;
end;

procedure TfrmSyncHistory.btnExportClick(Sender: TObject);
var
  SD: TSaveDialog;
  SL: TStringList;
  I: Integer;
  It: TListItem;
  function CsvEsc(const S: string): string;
  var T: string;
  begin
    T := StringReplace(S, '"', '""', [rfReplaceAll]);
    Result := '"' + T + '"';
  end;
begin
  SD := TSaveDialog.Create(Self);
  try
    SD.Filter := 'CSV 文件 (*.csv)|*.csv|所有文件 (*.*)|*.*';
    SD.DefaultExt := 'csv';
    SD.FileName := 'sync_history.csv';
    if SD.Execute then
    begin
      SL := TStringList.Create;
      try
        SL.Add('开始时间,结束时间,状态,错误信息');
        for I := 0 to lvHistory.Items.Count - 1 do
        begin
          It := lvHistory.Items[I];
          SL.Add(
            CsvEsc(It.Caption) + ',' +
            CsvEsc(IfThen(It.SubItems.Count>0, It.SubItems[0], '')) + ',' +
            CsvEsc(IfThen(It.SubItems.Count>1, It.SubItems[1], '')) + ',' +
            CsvEsc(IfThen(It.SubItems.Count>2, It.SubItems[2], ''))
          );
        end;
        TFile.WriteAllText(SD.FileName, SL.Text, TEncoding.UTF8);
        MessageDlg('已导出：' + SD.FileName, mtInformation, [mbOK], 0);
      finally
        SL.Free;
      end;
    end;
  finally
    SD.Free;
  end;
end;

procedure TfrmSyncHistory.UpdateStats;
var
  Q: TFDQuery;
  SelId: string;
  SQLText: string;
  HasWhere: Boolean;
  FromDT, ToDT: TDateTime;
  TotalCnt, SuccCnt, ErrCnt, CancelCnt, RunCnt, Completed: Integer;
  RateText: string;
begin
  if not Assigned(FLblStats) then Exit;
  EnsureDatabase;
  SelId := '';
  if (cbTasks.ItemIndex >= 0) and (cbTasks.ItemIndex < FTaskIds.Count) then
    SelId := FTaskIds[cbTasks.ItemIndex];

  Q := TFDQuery.Create(Self);
  try
    Q.Connection := FConn;
    SQLText := 'SELECT ' +
      'COUNT(*) AS total_cnt, ' +
      'SUM(CASE WHEN status = ''success'' THEN 1 ELSE 0 END) AS succ_cnt, ' +
      'SUM(CASE WHEN status = ''error'' THEN 1 ELSE 0 END) AS err_cnt, ' +
      'SUM(CASE WHEN status = ''cancelled'' THEN 1 ELSE 0 END) AS cancel_cnt, ' +
      'SUM(CASE WHEN status = ''running'' THEN 1 ELSE 0 END) AS run_cnt ' +
      'FROM sync_history';
    HasWhere := False;
    if SelId <> '' then
    begin
      SQLText := SQLText + ' WHERE task_id = :id';
      HasWhere := True;
    end;
    if Assigned(FDateFilter) and FDateFilter.Checked and Assigned(FDateFrom) and Assigned(FDateTo) then
    begin
      if HasWhere then SQLText := SQLText + ' AND ' else SQLText := SQLText + ' WHERE ';
      SQLText := SQLText + ' start_time >= :from AND start_time < :to';
    end;
    Q.SQL.Text := SQLText;
    if SelId <> '' then
      Q.ParamByName('id').AsInteger := StrToIntDef(SelId, 0);
    if Assigned(FDateFilter) and FDateFilter.Checked and Assigned(FDateFrom) and Assigned(FDateTo) then
    begin
      FromDT := StartOfTheDay(FDateFrom.Date);
      ToDT := IncDay(StartOfTheDay(FDateTo.Date), 1);
      Q.ParamByName('from').AsDateTime := FromDT;
      Q.ParamByName('to').AsDateTime := ToDT;
    end;
    Q.Open;
    TotalCnt := Q.FieldByName('total_cnt').AsInteger;
    SuccCnt := Q.FieldByName('succ_cnt').AsInteger;
    ErrCnt := Q.FieldByName('err_cnt').AsInteger;
    CancelCnt := Q.FieldByName('cancel_cnt').AsInteger;
    RunCnt := Q.FieldByName('run_cnt').AsInteger;
  finally
    Q.Free;
  end;

  Completed := TotalCnt - RunCnt;
  if Completed > 0 then
    RateText := FormatFloat('0.0%', SuccCnt / Completed)
  else
    RateText := '-';

  FLblStats.Caption := Format('统计: 共 %d 条，成功 %d，失败 %d，取消 %d，进行中 %d，成功率 %s',
    [TotalCnt, SuccCnt, ErrCnt, CancelCnt, RunCnt, RateText]);
end;

end.

