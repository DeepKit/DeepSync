unit uSyncTaskEditForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  uSyncDatabase;

type
  TfrmSyncTaskEdit = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlContent: TPanel;
    pnlBottom: TPanel;
    btnSave: TButton;
    btnCancel: TButton;
    grpTask: TGroupBox;
    lblName: TLabel;
    edtName: TEdit;
    lblSourcePath: TLabel;
    edtSourcePath: TEdit;
    btnBrowseSource: TButton;
    lblTargetPath: TLabel;
    edtTargetPath: TEdit;
    btnBrowseTarget: TButton;
    lblFileType: TLabel;
    cmbFileType: TComboBox;
    lblSyncDirection: TLabel;
    cmbSyncDirection: TComboBox;
    chkEnabled: TCheckBox;
    
    procedure FormCreate(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure btnBrowseSourceClick(Sender: TObject);
    procedure btnBrowseTargetClick(Sender: TObject);
    
  private
    FDatabase: TSyncDatabase;
    FTaskID: Integer;
    FIsEditMode: Boolean;
    
  public
    procedure Initialize(ADatabase: TSyncDatabase; ATaskID: Integer = 0);
    function GetTaskID: Integer;
  end;

var
  frmSyncTaskEdit: TfrmSyncTaskEdit;

implementation

{$R *.dfm}

uses
  Vcl.FileCtrl;

procedure TfrmSyncTaskEdit.FormCreate(Sender: TObject);
begin
  FTaskID := 0;
  FIsEditMode := False;
end;

procedure TfrmSyncTaskEdit.Initialize(ADatabase: TSyncDatabase; ATaskID: Integer = 0);
var
  Task: TSyncTask;
begin
  FDatabase := ADatabase;
  FTaskID := ATaskID;
  FIsEditMode := (ATaskID > 0);
  
  // 初始化下拉框
  cmbFileType.ItemIndex := 0; // 默认自定义
  cmbSyncDirection.ItemIndex := 0; // 默认源→目标
  
  if FIsEditMode then
  begin
    lblTitle.Caption := '编辑同步任务';
    Caption := '编辑同步任务';
    
    // 加载现有任务数据
    Task := FDatabase.GetSyncTask(ATaskID);
    edtName.Text := Task.Name;
    edtSourcePath.Text := Task.SourcePath;
    edtTargetPath.Text := Task.TargetPath;
    chkEnabled.Checked := Task.IsEnabled;
    cmbFileType.ItemIndex := Integer(Task.FileType);
    cmbSyncDirection.ItemIndex := Integer(Task.SyncDirection);
  end
  else
  begin
    lblTitle.Caption := '添加同步任务';
    Caption := '添加同步任务';
    
    edtName.Text := '';
    edtSourcePath.Text := '';
    edtTargetPath.Text := '';
    chkEnabled.Checked := True;
    cmbFileType.ItemIndex := 0;
    cmbSyncDirection.ItemIndex := 0;
  end;
end;

function TfrmSyncTaskEdit.GetTaskID: Integer;
begin
  Result := FTaskID;
end;

procedure TfrmSyncTaskEdit.btnSaveClick(Sender: TObject);
var
  Task: TSyncTask;
begin
  // Validate inputs
  if Trim(edtName.Text) = '' then
  begin
    ShowMessage('Please enter a task name.');
    edtName.SetFocus;
    Exit;
  end;
  
  if Trim(edtSourcePath.Text) = '' then
  begin
    ShowMessage('Please select a source path.');
    edtSourcePath.SetFocus;
    Exit;
  end;
  
  if Trim(edtTargetPath.Text) = '' then
  begin
    ShowMessage('Please select a target path.');
    edtTargetPath.SetFocus;
    Exit;
  end;
  
  // Check whether the source path exists
  if not DirectoryExists(edtSourcePath.Text) then
  begin
    if MessageDlg('Source path does not exist. Continue saving?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  end;
  
  // Prepare task record
  Task := Default(TSyncTask);
  Task.TaskID := FTaskID;
  Task.Name := Trim(edtName.Text);
  Task.SourcePath := Trim(edtSourcePath.Text);
  Task.TargetPath := Trim(edtTargetPath.Text);
  Task.IsEnabled := chkEnabled.Checked;
  Task.SyncMode := smManual; // 手动模式
  Task.SyncDirection := TSyncDirection(cmbSyncDirection.ItemIndex); // 同步方向
  // 双向同步时使用时间优先策略
  if Task.SyncDirection = sdBidirectional then
    Task.ConflictStrategy := csNewerPriority
  else
    Task.ConflictStrategy := csSourcePriority;
  Task.FileType := TFileCategory(cmbFileType.ItemIndex); // 文件类型
  Task.FilterRules := ''; // 默认无过滤规则
  Task.PresetID := 0;
  
  try
    if FIsEditMode then
    begin
      if FDatabase.UpdateSyncTask(Task) then
      begin
        ShowMessage('Task updated successfully.');
        ModalResult := mrOk;
      end
      else
        ShowMessage('Failed to update the task.');
    end
    else
    begin
      FTaskID := FDatabase.CreateSyncTask(Task);
      if FTaskID > 0 then
      begin
        ShowMessage('Task created successfully.');
        ModalResult := mrOk;
      end
      else
        ShowMessage('Failed to create the task.');
    end;
  except
    on E: Exception do
      ShowMessage('Save failed: ' + E.Message);
  end;
end;

procedure TfrmSyncTaskEdit.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TfrmSyncTaskEdit.btnBrowseSourceClick(Sender: TObject);
var
  Dir: string;
begin
  Dir := edtSourcePath.Text;
  if SelectDirectory('选择源目录', '', Dir) then
    edtSourcePath.Text := Dir;
end;

procedure TfrmSyncTaskEdit.btnBrowseTargetClick(Sender: TObject);
var
  Dir: string;
begin
  Dir := edtTargetPath.Text;
  if SelectDirectory('选择目标目录', '', Dir) then
    edtTargetPath.Text := Dir;
end;

end.
