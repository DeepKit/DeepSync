unit uSyncTaskEditForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  System.JSON, System.Masks, System.RegularExpressions, System.DateUtils, System.IOUtils,
  uSyncDatabase, uFilterRulesEditorForm, uConflictStrategyForm, uWebDAVClient,
  uWebDAVCredentialForm;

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
    FGrpIgnore: TGroupBox;
    FMemoIgnore: TMemo;
    FPresetsCombo: TComboBox;
    FPresetIds: TStringList;
    FBtnImportPreset: TButton;
    FBtnTestRules: TButton;
    FEdtTestPath: TEdit;
    FLblTestResult: TLabel;
    FLblRegexHint: TLabel;
    FFiltersPanel: TPanel;
    FChkSizeMin: TCheckBox;
    FEdtSizeMin: TEdit;
    FChkSizeMax: TCheckBox;
    FEdtSizeMax: TEdit;
    FChkTimeAfter: TCheckBox;
    FTimeAfterPicker: TDateTimePicker;
    FChkTimeBefore: TCheckBox;
    FTimeBeforePicker: TDateTimePicker;
    FBtnApplyFilters: TButton;
    FBtnAdvancedEdit: TButton;
    FBtnConflictStrategy: TButton;
    FConflictConfig: TTaskConflictConfig;
    // WebDAV 相关控件
    FChkTargetWebDAV: TCheckBox;
    FBtnWebDAVCredential: TButton;
    FBtnTestWebDAV: TButton;
    FLblWebDAVStatus: TLabel;
    // 异步复制相关控件
    FChkUseAsyncCopy: TCheckBox;
    FChkCallbackOnMainThread: TCheckBox;
    procedure LoadPresets;
    procedure btnImportPresetClick(Sender: TObject);
    procedure btnTestRulesClick(Sender: TObject);
    procedure btnAdvancedEditClick(Sender: TObject);
    procedure btnConflictStrategyClick(Sender: TObject);
    function ShouldIgnoreTest(const APath: string; const MasksText: string): Boolean;
    procedure btnApplyFiltersClick(Sender: TObject);
    procedure LoadFiltersFromMemo;
    procedure ApplyFilterControlsToMemo;
    // WebDAV 相关
    procedure chkTargetWebDAVClick(Sender: TObject);
    procedure btnWebDAVCredentialClick(Sender: TObject);
    procedure btnTestWebDAVClick(Sender: TObject);
    procedure UpdateWebDAVUI;
    function ValidateWebDAVURL(const AURL: string): Boolean;
    
  public
    procedure Initialize(ADatabase: TSyncDatabase; ATaskID: Integer = 0);
    function GetTaskID: Integer;
  end;



var
  frmSyncTaskEdit: TfrmSyncTaskEdit;

implementation

{$R *.dfm}

uses
  Vcl.FileCtrl, uAppConfig;

procedure TfrmSyncTaskEdit.FormCreate(Sender: TObject);
begin
  FTaskID := 0;
  FIsEditMode := False;
  FGrpIgnore := TGroupBox.Create(Self);
  FGrpIgnore.Parent := pnlContent;
  FGrpIgnore.Caption := '忽略规则 (掩码与高级过滤，可用逗号、分号或换行分隔)';
  FGrpIgnore.Align := alBottom;
  FGrpIgnore.Height := 220;
  FMemoIgnore := TMemo.Create(Self);
  FMemoIgnore.Parent := FGrpIgnore;
  FMemoIgnore.Align := alClient;
  FMemoIgnore.ScrollBars := ssVertical;
  FMemoIgnore.WordWrap := False;

  // Regex hint
  FLblRegexHint := TLabel.Create(Self);
  FLblRegexHint.Parent := FGrpIgnore;
  FLblRegexHint.AlignWithMargins := True;
  FLblRegexHint.Align := alTop;
  FLblRegexHint.Caption := '提示：支持正则表达式，使用前缀 re: ，例如 re:^~\\$.*';

  // Advanced filters panel
  FFiltersPanel := TPanel.Create(Self);
  FFiltersPanel.Parent := FGrpIgnore;
  FFiltersPanel.AlignWithMargins := True;
  FFiltersPanel.Align := alTop;
  FFiltersPanel.BevelOuter := bvNone;
  FFiltersPanel.Height := 64;

  FChkSizeMin := TCheckBox.Create(Self);
  FChkSizeMin.Parent := FFiltersPanel;
  FChkSizeMin.Left := 8;
  FChkSizeMin.Top := 8;
  FChkSizeMin.Caption := '最小大小(size>)';

  FEdtSizeMin := TEdit.Create(Self);
  FEdtSizeMin.Parent := FFiltersPanel;
  FEdtSizeMin.Left := 140;
  FEdtSizeMin.Top := 6;
  FEdtSizeMin.Width := 80;
  FEdtSizeMin.TextHint := '如 10MB';

  FChkSizeMax := TCheckBox.Create(Self);
  FChkSizeMax.Parent := FFiltersPanel;
  FChkSizeMax.Left := 240;
  FChkSizeMax.Top := 8;
  FChkSizeMax.Caption := '最大大小(size<)';

  FEdtSizeMax := TEdit.Create(Self);
  FEdtSizeMax.Parent := FFiltersPanel;
  FEdtSizeMax.Left := 372;
  FEdtSizeMax.Top := 6;
  FEdtSizeMax.Width := 80;
  FEdtSizeMax.TextHint := '如 1GB';

  FChkTimeAfter := TCheckBox.Create(Self);
  FChkTimeAfter.Parent := FFiltersPanel;
  FChkTimeAfter.Left := 8;
  FChkTimeAfter.Top := 36;
  FChkTimeAfter.Caption := '修改时间晚于(mtime>)';

  FTimeAfterPicker := TDateTimePicker.Create(Self);
  FTimeAfterPicker.Parent := FFiltersPanel;
  FTimeAfterPicker.Left := 160;
  FTimeAfterPicker.Top := 34;
  FTimeAfterPicker.Width := 140;
  FTimeAfterPicker.Format := 'yyyy-mm-dd';

  FChkTimeBefore := TCheckBox.Create(Self);
  FChkTimeBefore.Parent := FFiltersPanel;
  FChkTimeBefore.Left := 320;
  FChkTimeBefore.Top := 36;
  FChkTimeBefore.Caption := '修改时间早于(mtime<)';

  FTimeBeforePicker := TDateTimePicker.Create(Self);
  FTimeBeforePicker.Parent := FFiltersPanel;
  FTimeBeforePicker.Left := 480;
  FTimeBeforePicker.Top := 34;
  FTimeBeforePicker.Width := 140;
  FTimeBeforePicker.Format := 'yyyy-mm-dd';

  FBtnApplyFilters := TButton.Create(Self);
  FBtnApplyFilters.Parent := FGrpIgnore;
  FBtnApplyFilters.AlignWithMargins := True;
  FBtnApplyFilters.Align := alTop;
  FBtnApplyFilters.Height := 24;
  FBtnApplyFilters.Caption := '应用高级过滤到规则';
  FBtnApplyFilters.OnClick := btnApplyFiltersClick;

  // Preset selector and import button
  FPresetsCombo := TComboBox.Create(Self);
  FPresetsCombo.Parent := FGrpIgnore;
  FPresetsCombo.Align := alTop;
  FPresetsCombo.Style := csDropDownList;
  FPresetsCombo.Height := 22;
  FPresetsCombo.Margins.Bottom := 4;
  FPresetIds := TStringList.Create;

  FBtnImportPreset := TButton.Create(Self);
  FBtnImportPreset.Parent := FGrpIgnore;
  FBtnImportPreset.AlignWithMargins := True;
  FBtnImportPreset.Align := alTop;
  FBtnImportPreset.Caption := '从预设导入';
  FBtnImportPreset.Height := 24;
  FBtnImportPreset.OnClick := btnImportPresetClick;

  // Rule tester controls
  FEdtTestPath := TEdit.Create(Self);
  FEdtTestPath.Parent := FGrpIgnore;
  FEdtTestPath.AlignWithMargins := True;
  FEdtTestPath.Align := alTop;
  FEdtTestPath.TextHint := '输入要测试的路径...';
  FEdtTestPath.Height := 22;

  FBtnTestRules := TButton.Create(Self);
  FBtnTestRules.Parent := FGrpIgnore;
  FBtnTestRules.AlignWithMargins := True;
  FBtnTestRules.Align := alTop;
  FBtnTestRules.Caption := '测试规则';
  FBtnTestRules.Height := 24;
  FBtnTestRules.OnClick := btnTestRulesClick;

  FLblTestResult := TLabel.Create(Self);
  FLblTestResult.Parent := FGrpIgnore;
  FLblTestResult.AlignWithMargins := True;
  FLblTestResult.Align := alTop;
  FLblTestResult.Caption := '';

  // 高级编辑按钮
  FBtnAdvancedEdit := TButton.Create(Self);
  FBtnAdvancedEdit.Parent := FGrpIgnore;
  FBtnAdvancedEdit.AlignWithMargins := True;
  FBtnAdvancedEdit.Align := alTop;
  FBtnAdvancedEdit.Caption := '高级编辑器...';
  FBtnAdvancedEdit.Height := 24;
  FBtnAdvancedEdit.OnClick := btnAdvancedEditClick;

  // 冲突策略按钮
  FBtnConflictStrategy := TButton.Create(Self);
  FBtnConflictStrategy.Parent := FGrpIgnore;
  FBtnConflictStrategy.AlignWithMargins := True;
  FBtnConflictStrategy.Align := alTop;
  FBtnConflictStrategy.Caption := '冲突解决策略...';
  FBtnConflictStrategy.Height := 24;
  FBtnConflictStrategy.OnClick := btnConflictStrategyClick;

  // WebDAV 目标选项 - 创建在任务编辑区域
  FChkTargetWebDAV := TCheckBox.Create(Self);
  FChkTargetWebDAV.Parent := grpTask;
  FChkTargetWebDAV.Left := 100;
  FChkTargetWebDAV.Top := 207;
  FChkTargetWebDAV.Width := 150;
  FChkTargetWebDAV.Caption := '使用 WebDAV 目标';
  FChkTargetWebDAV.OnClick := chkTargetWebDAVClick;

  FBtnWebDAVCredential := TButton.Create(Self);
  FBtnWebDAVCredential.Parent := grpTask;
  FBtnWebDAVCredential.Left := 260;
  FBtnWebDAVCredential.Top := 204;
  FBtnWebDAVCredential.Width := 80;
  FBtnWebDAVCredential.Height := 23;
  FBtnWebDAVCredential.Caption := '凭据...';
  FBtnWebDAVCredential.OnClick := btnWebDAVCredentialClick;
  FBtnWebDAVCredential.Visible := False;

  FBtnTestWebDAV := TButton.Create(Self);
  FBtnTestWebDAV.Parent := grpTask;
  FBtnTestWebDAV.Left := 346;
  FBtnTestWebDAV.Top := 204;
  FBtnTestWebDAV.Width := 80;
  FBtnTestWebDAV.Height := 23;
  FBtnTestWebDAV.Caption := '测试连接';
  FBtnTestWebDAV.OnClick := btnTestWebDAVClick;
  FBtnTestWebDAV.Visible := False;

  FLblWebDAVStatus := TLabel.Create(Self);
  FLblWebDAVStatus.Parent := grpTask;
  FLblWebDAVStatus.Left := 100;
  FLblWebDAVStatus.Top := 230;
  FLblWebDAVStatus.Width := 330;
  FLblWebDAVStatus.AutoSize := False;
  FLblWebDAVStatus.Caption := '';
  FLblWebDAVStatus.Visible := False;

  // 异步复制相关选项（当前不持久化，仅展示/提示默认值）
  FChkUseAsyncCopy := TCheckBox.Create(Self);
  FChkUseAsyncCopy.Parent := grpTask;
  FChkUseAsyncCopy.Left := 100;
  FChkUseAsyncCopy.Top := 260;
  FChkUseAsyncCopy.Width := 280;
  FChkUseAsyncCopy.Caption := '启用异步复制 (UseAsyncCopy)';

  FChkCallbackOnMainThread := TCheckBox.Create(Self);
  FChkCallbackOnMainThread.Parent := grpTask;
  FChkCallbackOnMainThread.Left := 100;
  FChkCallbackOnMainThread.Top := 284;
  FChkCallbackOnMainThread.Width := 320;
  FChkCallbackOnMainThread.Caption := '在主线程触发回调 (CallbackOnMainThread)';

  // 加载默认冲突策略配置
  TfrmConflictStrategy.LoadConfigFromRegistry(FConflictConfig);

  // load filters from memo (if any persisted tokens)
  LoadFiltersFromMemo;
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
    FMemoIgnore.Lines.Text := Task.FilterRules;
    // 检测是否为 WebDAV 目标
    FChkTargetWebDAV.Checked := IsWebDAVPath(Task.TargetPath);
    UpdateWebDAVUI;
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
    FMemoIgnore.Clear;
    FChkTargetWebDAV.Checked := False;
    UpdateWebDAVUI;
  end;
  // 初始化异步复制选项（来自 AppConfig 默认值）
  try
    FChkUseAsyncCopy.Checked := AppConfig.SyncTaskDefaults.UseAsyncCopy;
    FChkCallbackOnMainThread.Checked := AppConfig.SyncTaskDefaults.CallbackOnMainThread;
  except
  end;
  // Sync advanced filter controls from current memo content
  LoadFiltersFromMemo;
  LoadPresets;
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
  
  // WebDAV URL 验证
  if FChkTargetWebDAV.Checked then
  begin
    if not ValidateWebDAVURL(edtTargetPath.Text) then
    begin
      ShowMessage('请输入有效的 WebDAV URL (http:// 或 https://)');
      edtTargetPath.SetFocus;
      Exit;
    end;
  end
  else
  begin
    // Check whether the source path exists
    if not System.SysUtils.DirectoryExists(edtSourcePath.Text) then
    begin
      if MessageDlg('Source path does not exist. Continue saving?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
        Exit;
    end;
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
  // 使用配置的冲突策略
  if Task.SyncDirection = sdBidirectional then
    Task.ConflictStrategy := FConflictConfig.DefaultStrategy
  else
    Task.ConflictStrategy := csSourcePriority;
  Task.FileType := TFileCategory(cmbFileType.ItemIndex); // 文件类型
  Task.FilterRules := FMemoIgnore.Lines.Text; // 忽略/过滤规则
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

procedure TfrmSyncTaskEdit.LoadPresets;
var
  Presets: TArray<TSyncPreset>;
  P: TSyncPreset;
begin
  if not Assigned(FDatabase) then Exit;
  FPresetsCombo.Items.BeginUpdate;
  try
    FPresetsCombo.Items.Clear;
    FPresetIds.Clear;
    Presets := FDatabase.GetAllPresets;
    for P in Presets do
    begin
      FPresetsCombo.Items.Add(P.Name);
      FPresetIds.Add(IntToStr(P.ID));
    end;
    if FPresetsCombo.Items.Count > 0 then
      FPresetsCombo.ItemIndex := 0;
  finally
    FPresetsCombo.Items.EndUpdate;
  end;
end;

procedure TfrmSyncTaskEdit.btnImportPresetClick(Sender: TObject);
var
  Idx: Integer;
  PresetId: Integer;
  P: TSyncPreset;
  JO: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  L: TStringList;
  S: string;
begin
  Idx := FPresetsCombo.ItemIndex;
  if (Idx < 0) or (Idx >= FPresetIds.Count) then Exit;
  PresetId := StrToIntDef(FPresetIds[Idx], 0);
  if PresetId <= 0 then Exit;
  P := FDatabase.GetPreset(PresetId);
  if P.ID <= 0 then Exit;
  L := TStringList.Create;
  try
    L.Text := FMemoIgnore.Lines.Text;
    JO := TJSONObject(TJSONObject.ParseJSONValue(P.FilterRules));
    try
      if JO <> nil then
      begin
        // exclude_extensions -> direct masks
        Arr := JO.GetValue<TJSONArray>('exclude_extensions');
        if Assigned(Arr) then
          for I := 0 to Arr.Count - 1 do
          begin
            S := Arr.Items[I].Value;
            if S <> '' then L.Add(S);
          end;
        // exclude_directories -> convert to path masks
        Arr := JO.GetValue<TJSONArray>('exclude_directories');
        if Assigned(Arr) then
          for I := 0 to Arr.Count - 1 do
          begin
            S := Arr.Items[I].Value;
            if S <> '' then L.Add('*\\' + S + '\\*');
          end;
      end;
    finally
      JO.Free;
    end;
    // de-dup
    L.CaseSensitive := False;
    L.Sorted := True;
    L.Duplicates := dupIgnore;
    FMemoIgnore.Lines.Assign(L);
  finally
    L.Free;
  end;
end;

function TfrmSyncTaskEdit.ShouldIgnoreTest(const APath: string; const MasksText: string): Boolean;
var
  Parts: TArray<string>;
  Token, TrimmedToken, FN, Pattern: string;
  RE: TRegEx;
  HasSizeMin, HasSizeMax, HasTimeAfter, HasTimeBefore: Boolean;
  SizeMinBytes, SizeMaxBytes: Int64;
  TimeAfter, TimeBefore: TDateTime;
  Sz: Int64;
  MT: TDateTime;
  function ParseSizeToBytes(const Txt: string; out Value: Int64): Boolean;
  var
    N: Double;
    U, Dig: string;
    C: Char;
  begin
    Result := False;
    Dig := '';
    U := '';
    for C in Txt do
      if CharInSet(C, ['0'..'9','.']) then
        Dig := Dig + C
      else if not (C = ' ') then
        U := U + C;
    if Dig = '' then Exit(False);
    N := StrToFloatDef(Dig, -1);
    if N < 0 then Exit(False);
    U := LowerCase(Trim(U));
    if (U = '') or (U = 'b') then
      Value := Trunc(N)
    else if (U = 'kb') or (U = 'k') then
      Value := Trunc(N * 1024)
    else if (U = 'mb') or (U = 'm') then
      Value := Trunc(N * 1024 * 1024)
    else if (U = 'gb') or (U = 'g') then
      Value := Trunc(N * 1024 * 1024 * 1024)
    else
      Exit(False);
    Result := True;
  end;
  function TryParseDate(const Txt: string; out D: TDateTime): Boolean;
  begin
    Result := TryISO8601ToDate(Txt, D) or TryStrToDate(Txt, D);
  end;
begin
  Result := False;
  FN := ExtractFileName(APath);
  HasSizeMin := False;
  HasSizeMax := False;
  HasTimeAfter := False;
  HasTimeBefore := False;
  SizeMinBytes := 0;
  SizeMaxBytes := 0;
  TimeAfter := 0;
  TimeBefore := 0;
  Parts := MasksText.Split([',',';',#10,#13], TStringSplitOptions.ExcludeEmpty);
  for Token in Parts do
  begin
    TrimmedToken := Trim(Token);
    if TrimmedToken = '' then Continue;
    if (Length(TrimmedToken) >= 3) and SameText(Copy(TrimmedToken, 1, 3), 're:') then
    begin
      Pattern := Trim(Copy(TrimmedToken, 4, MaxInt));
      if Pattern = '' then Continue;
      try
        RE := TRegEx.Create(Pattern, [roIgnoreCase]);
        if RE.IsMatch(APath) or RE.IsMatch(FN) then
          Exit(True);
      except
      end;
    end
    else if (Length(TrimmedToken) > 5) and SameText(Copy(TrimmedToken, 1, 5), 'size>') then
    begin
      var ValTxt := Trim(Copy(TrimmedToken, 6, MaxInt));
      var Bytes: Int64;
      if ParseSizeToBytes(ValTxt, Bytes) then
      begin
        HasSizeMin := True;
        SizeMinBytes := Bytes;
      end;
    end
    else if (Length(TrimmedToken) > 5) and SameText(Copy(TrimmedToken, 1, 5), 'size<') then
    begin
      var ValTxt := Trim(Copy(TrimmedToken, 6, MaxInt));
      var Bytes: Int64;
      if ParseSizeToBytes(ValTxt, Bytes) then
      begin
        HasSizeMax := True;
        SizeMaxBytes := Bytes;
      end;
    end
    else if (Length(TrimmedToken) > 6) and SameText(Copy(TrimmedToken, 1, 6), 'mtime>') then
    begin
      var ValTxt := Trim(Copy(TrimmedToken, 7, MaxInt));
      var D: TDateTime;
      if TryParseDate(ValTxt, D) then
      begin
        HasTimeAfter := True;
        TimeAfter := D;
      end;
    end
    else if (Length(TrimmedToken) > 6) and SameText(Copy(TrimmedToken, 1, 6), 'mtime<') then
    begin
      var ValTxt := Trim(Copy(TrimmedToken, 7, MaxInt));
      var D: TDateTime;
      if TryParseDate(ValTxt, D) then
      begin
        HasTimeBefore := True;
        TimeBefore := D;
      end;
    end
    else
    begin
      if MatchesMask(FN, TrimmedToken) or MatchesMask(APath, TrimmedToken) then
        Exit(True);
    end;
  end;
  if TFile.Exists(APath) then
  begin
    if HasSizeMin or HasSizeMax then
    begin
      try
        Sz := TFile.GetSize(APath);
        if HasSizeMin and (Sz < SizeMinBytes) then Exit(True);
        if HasSizeMax and (Sz > SizeMaxBytes) then Exit(True);
      except
      end;
    end;
    if HasTimeAfter or HasTimeBefore then
    begin
      try
        MT := TFile.GetLastWriteTime(APath);
        if HasTimeAfter and (MT < TimeAfter) then Exit(True);
        if HasTimeBefore and (MT > TimeBefore) then Exit(True);
      except
      end;
    end;
  end;
end;

procedure TfrmSyncTaskEdit.btnTestRulesClick(Sender: TObject);
var
  Path: string;
  Ign: Boolean;
begin
  Path := Trim(FEdtTestPath.Text);
  if Path = '' then
  begin
    FLblTestResult.Caption := '请输入测试路径';
    Exit;
  end;
  Ign := ShouldIgnoreTest(Path, FMemoIgnore.Lines.Text);
  if Ign then
  begin
    FLblTestResult.Font.Color := clRed;
    FLblTestResult.Caption := '匹配：该路径将被忽略';
  end
  else
  begin
    FLblTestResult.Font.Color := clGreen;
    FLblTestResult.Caption := '不匹配：该路径不会被忽略';
  end;
end;

procedure TfrmSyncTaskEdit.btnApplyFiltersClick(Sender: TObject);
begin
  ApplyFilterControlsToMemo;
end;

procedure TfrmSyncTaskEdit.LoadFiltersFromMemo;
var
  Tokens: TArray<string>;
  Tkn: string;
  function HasPrefix(const S, Pfx: string): Boolean;
  begin
    Result := (Length(S) >= Length(Pfx)) and SameText(Copy(S, 1, Length(Pfx)), Pfx);
  end;
begin
  Tokens := FMemoIgnore.Lines.Text.Split([',',';',#10,#13], TStringSplitOptions.ExcludeEmpty);
  for Tkn in Tokens do
  begin
    var S := Trim(Tkn);
    if HasPrefix(S, 'size>') then
    begin
      FChkSizeMin.Checked := True;
      FEdtSizeMin.Text := Trim(Copy(S, 6, MaxInt));
    end
    else if HasPrefix(S, 'size<') then
    begin
      FChkSizeMax.Checked := True;
      FEdtSizeMax.Text := Trim(Copy(S, 6, MaxInt));
    end
    else if HasPrefix(S, 'mtime>') then
    begin
      FChkTimeAfter.Checked := True;
      var D: TDateTime;
      if TryISO8601ToDate(Trim(Copy(S, 7, MaxInt)), D) or TryStrToDate(Trim(Copy(S, 7, MaxInt)), D) then
        FTimeAfterPicker.Date := D;
    end
    else if HasPrefix(S, 'mtime<') then
    begin
      FChkTimeBefore.Checked := True;
      var D: TDateTime;
      if TryISO8601ToDate(Trim(Copy(S, 7, MaxInt)), D) or TryStrToDate(Trim(Copy(S, 7, MaxInt)), D) then
        FTimeBeforePicker.Date := D;
    end;
  end;
end;

procedure TfrmSyncTaskEdit.ApplyFilterControlsToMemo;
var
  Tokens: TArray<string>;
  Kept: TStringList;
  Tkn: string;
begin
  Kept := TStringList.Create;
  try
    Tokens := FMemoIgnore.Lines.Text.Split([',',';',#10,#13], TStringSplitOptions.ExcludeEmpty);
    for Tkn in Tokens do
    begin
      var S := Trim(Tkn);
      if (S = '') then Continue;
      if SameText(Copy(S,1,5),'size>') or SameText(Copy(S,1,5),'size<') or
         SameText(Copy(S,1,6),'mtime>') or SameText(Copy(S,1,6),'mtime<') then
        Continue;
      Kept.Add(S);
    end;
    if FChkSizeMin.Checked and (Trim(FEdtSizeMin.Text) <> '') then
      Kept.Add('size>' + Trim(FEdtSizeMin.Text));
    if FChkSizeMax.Checked and (Trim(FEdtSizeMax.Text) <> '') then
      Kept.Add('size<' + Trim(FEdtSizeMax.Text));
    if FChkTimeAfter.Checked then
      Kept.Add('mtime>' + FormatDateTime('yyyy-mm-dd', FTimeAfterPicker.Date));
    if FChkTimeBefore.Checked then
      Kept.Add('mtime<' + FormatDateTime('yyyy-mm-dd', FTimeBeforePicker.Date));
    FMemoIgnore.Lines.Text := StringReplace(Trim(Kept.Text), sLineBreak, #13#10, [rfReplaceAll]);
  finally
    Kept.Free;
  end;
end;

procedure TfrmSyncTaskEdit.btnAdvancedEditClick(Sender: TObject);
var
  RulesText: string;
begin
  RulesText := FMemoIgnore.Lines.Text;
  if TfrmFilterRulesEditor.EditRules(Self, RulesText) then
  begin
    FMemoIgnore.Lines.Text := RulesText;
    LoadFiltersFromMemo;
  end;
end;

procedure TfrmSyncTaskEdit.btnConflictStrategyClick(Sender: TObject);
begin
  if TfrmConflictStrategy.EditConfig(Self, FConflictConfig) then
  begin
    // 保存到注册表
    TfrmConflictStrategy.SaveConfigToRegistry(FConflictConfig);
  end;
end;

procedure TfrmSyncTaskEdit.chkTargetWebDAVClick(Sender: TObject);
begin
  UpdateWebDAVUI;
  if FChkTargetWebDAV.Checked then
  begin
    // 清空目标路径让用户输入 WebDAV URL
    if not IsWebDAVPath(edtTargetPath.Text) then
    begin
      edtTargetPath.Text := '';
      edtTargetPath.TextHint := 'https://server.com/webdav/folder/';
    end;
  end
  else
  begin
    edtTargetPath.TextHint := '';
    FLblWebDAVStatus.Caption := '';
  end;
end;

procedure TfrmSyncTaskEdit.UpdateWebDAVUI;
var
  IsWebDAV: Boolean;
begin
  IsWebDAV := FChkTargetWebDAV.Checked;
  FBtnWebDAVCredential.Visible := IsWebDAV;
  FBtnTestWebDAV.Visible := IsWebDAV;
  FLblWebDAVStatus.Visible := IsWebDAV;
  btnBrowseTarget.Visible := not IsWebDAV;
  
  if IsWebDAV then
    btnBrowseTarget.Enabled := False
  else
    btnBrowseTarget.Enabled := True;
end;

procedure TfrmSyncTaskEdit.btnWebDAVCredentialClick(Sender: TObject);
begin
  if edtTargetPath.Text = '' then
  begin
    ShowMessage('请先输入 WebDAV URL');
    Exit;
  end;
  
  if not ValidateWebDAVURL(edtTargetPath.Text) then
  begin
    ShowMessage('请输入有效的 WebDAV URL');
    Exit;
  end;
  
  TfrmWebDAVCredential.EditCredential(edtTargetPath.Text);
end;

procedure TfrmSyncTaskEdit.btnTestWebDAVClick(Sender: TObject);
var
  Config: TWebDAVConfig;
  Client: TWebDAVClient;
  TestResult: TWebDAVResult;
  UserName, Password: string;
begin
  if edtTargetPath.Text = '' then
  begin
    FLblWebDAVStatus.Caption := '请输入 WebDAV URL';
    FLblWebDAVStatus.Font.Color := clRed;
    Exit;
  end;
  
  if not ValidateWebDAVURL(edtTargetPath.Text) then
  begin
    FLblWebDAVStatus.Caption := '无效的 WebDAV URL';
    FLblWebDAVStatus.Font.Color := clRed;
    Exit;
  end;
  
  Screen.Cursor := crHourGlass;
  try
    Config := TWebDAVConfig.Default;
    Config.BaseURL := ExtractWebDAVBaseURL(edtTargetPath.Text);
    Config.TimeoutSec := 10;
    
    // 尝试获取保存的凭据
    if TfrmWebDAVCredential.GetWebDAVCredential(edtTargetPath.Text, UserName, Password) then
    begin
      Config.Username := UserName;
      Config.Password := Password;
    end;
    
    Client := TWebDAVClient.Create(Config);
    try
      TestResult := Client.TestConnection;
      if TestResult.Success then
      begin
        FLblWebDAVStatus.Caption := '连接成功！';
        FLblWebDAVStatus.Font.Color := clGreen;
      end
      else
      begin
        if TestResult.StatusCode = 401 then
          FLblWebDAVStatus.Caption := '认证失败，请配置凭据'
        else
          FLblWebDAVStatus.Caption := '连接失败: ' + TestResult.ErrorMessage;
        FLblWebDAVStatus.Font.Color := clRed;
      end;
    finally
      Client.Free;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

function TfrmSyncTaskEdit.ValidateWebDAVURL(const AURL: string): Boolean;
begin
  Result := IsWebDAVPath(AURL);
end;

end.
