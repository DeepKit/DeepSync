unit uRecycleManagerForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.StrUtils,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.ComCtrls, FireDAC.Comp.Client, FireDAC.Stan.Param,
  uSyncDatabase;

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
    procedure LoadRecycleItems;
    procedure UpdateSummary;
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
  SizeValue: Double;
  PurgedStr: string;
const
  SQL_TEXT =
    'SELECT ri.id, ri.task_id, st.name AS task_name, ' +
    'ri.original_path, ri.recycle_path, ri.deleted_at, ri.scheduled_purge, ' +
    'ri.file_size, ri.is_purged ' +
    'FROM recycle_items ri ' +
    'LEFT JOIN sync_tasks st ON st.id = ri.task_id ' +
    'ORDER BY ri.deleted_at DESC';
begin
  lvRecycleItems.Items.BeginUpdate;
  try
    lvRecycleItems.Items.Clear;

    if not Assigned(FDatabase) or not Assigned(FDatabase.Connection) then
      Exit;

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FDatabase.Connection;
      Query.SQL.Text := SQL_TEXT;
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
        PurgedStr := IfThen(Query.FieldByName('is_purged').AsBoolean, '是', '否');

        Item := lvRecycleItems.Items.Add;
        Item.Caption := TaskName;
        Item.SubItems.Add(Query.FieldByName('original_path').AsString);
        Item.SubItems.Add(Query.FieldByName('recycle_path').AsString);
        Item.SubItems.Add(DeletedAtStr);
        Item.SubItems.Add(ScheduledStr);
        Item.SubItems.Add(FormatFloat('#,##0', SizeValue));
        Item.SubItems.Add(PurgedStr);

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
  lblSummary.Caption := Format('共 %d 个回收文件', [lvRecycleItems.Items.Count]);
end;

end.
