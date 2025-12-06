unit uFilterRulesEditorForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  Vcl.Menus, System.Masks, System.RegularExpressions, System.Generics.Collections;

type
  TFilterRuleType = (frtWildcard, frtRegex, frtSizeMin, frtSizeMax, frtTimeAfter, frtTimeBefore);

  TFilterRule = record
    RuleType: TFilterRuleType;
    Pattern: string;
    Enabled: Boolean;
    function ToString: string;
    class function Parse(const S: string): TFilterRule; static;
    class function GetTypeName(RT: TFilterRuleType): string; static;
  end;

  TfrmFilterRulesEditor = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlBottom: TPanel;
    btnOK: TButton;
    btnCancel: TButton;
    pnlMain: TPanel;
    Splitter1: TSplitter;
    pnlLeft: TPanel;
    pnlRight: TPanel;
    lvRules: TListView;
    pnlListButtons: TPanel;
    btnAdd: TButton;
    btnEdit: TButton;
    btnDelete: TButton;
    btnMoveUp: TButton;
    btnMoveDown: TButton;
    grpRuleEdit: TGroupBox;
    lblRuleType: TLabel;
    cmbRuleType: TComboBox;
    lblPattern: TLabel;
    edtPattern: TEdit;
    chkEnabled: TCheckBox;
    btnApplyRule: TButton;
    grpTest: TGroupBox;
    lblTestPath: TLabel;
    edtTestPath: TEdit;
    btnTest: TButton;
    lblTestResult: TLabel;
    grpPreview: TGroupBox;
    memoPreview: TMemo;
    
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnAddClick(Sender: TObject);
    procedure btnEditClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
    procedure btnMoveUpClick(Sender: TObject);
    procedure btnMoveDownClick(Sender: TObject);
    procedure btnApplyRuleClick(Sender: TObject);
    procedure btnTestClick(Sender: TObject);
    procedure btnOKClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure lvRulesSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure cmbRuleTypeChange(Sender: TObject);
    
  private
    FRules: TList<TFilterRule>;
    FEditingIndex: Integer;
    procedure RefreshListView;
    procedure RefreshPreview;
    procedure LoadRuleToEditor(const Rule: TFilterRule);
    function GetRuleFromEditor: TFilterRule;
    function TestPath(const APath: string): Boolean;
    procedure UpdatePatternHint;
    
  public
    procedure SetRulesText(const ARulesText: string);
    function GetRulesText: string;
    class function EditRules(AOwner: TComponent; var ARulesText: string): Boolean;
  end;

var
  frmFilterRulesEditor: TfrmFilterRulesEditor;

implementation

{$R *.dfm}

{ TFilterRule }

function TFilterRule.ToString: string;
begin
  case RuleType of
    frtWildcard:   Result := Pattern;
    frtRegex:      Result := 're:' + Pattern;
    frtSizeMin:    Result := 'size>' + Pattern;
    frtSizeMax:    Result := 'size<' + Pattern;
    frtTimeAfter:  Result := 'mtime>' + Pattern;
    frtTimeBefore: Result := 'mtime<' + Pattern;
  else
    Result := Pattern;
  end;
end;

class function TFilterRule.Parse(const S: string): TFilterRule;
var
  Trimmed: string;
begin
  Trimmed := Trim(S);
  Result.Enabled := True;
  
  if SameText(Copy(Trimmed, 1, 3), 're:') then
  begin
    Result.RuleType := frtRegex;
    Result.Pattern := Trim(Copy(Trimmed, 4, MaxInt));
  end
  else if SameText(Copy(Trimmed, 1, 5), 'size>') then
  begin
    Result.RuleType := frtSizeMin;
    Result.Pattern := Trim(Copy(Trimmed, 6, MaxInt));
  end
  else if SameText(Copy(Trimmed, 1, 5), 'size<') then
  begin
    Result.RuleType := frtSizeMax;
    Result.Pattern := Trim(Copy(Trimmed, 6, MaxInt));
  end
  else if SameText(Copy(Trimmed, 1, 6), 'mtime>') then
  begin
    Result.RuleType := frtTimeAfter;
    Result.Pattern := Trim(Copy(Trimmed, 7, MaxInt));
  end
  else if SameText(Copy(Trimmed, 1, 6), 'mtime<') then
  begin
    Result.RuleType := frtTimeBefore;
    Result.Pattern := Trim(Copy(Trimmed, 7, MaxInt));
  end
  else
  begin
    Result.RuleType := frtWildcard;
    Result.Pattern := Trimmed;
  end;
end;

class function TFilterRule.GetTypeName(RT: TFilterRuleType): string;
begin
  case RT of
    frtWildcard:   Result := '通配符';
    frtRegex:      Result := '正则表达式';
    frtSizeMin:    Result := '最小大小';
    frtSizeMax:    Result := '最大大小';
    frtTimeAfter:  Result := '时间晚于';
    frtTimeBefore: Result := '时间早于';
  else
    Result := '未知';
  end;
end;

{ TfrmFilterRulesEditor }

procedure TfrmFilterRulesEditor.FormCreate(Sender: TObject);
begin
  FRules := TList<TFilterRule>.Create;
  FEditingIndex := -1;
  
  // 初始化规则类型下拉框
  cmbRuleType.Items.Clear;
  cmbRuleType.Items.Add('通配符 (如 *.tmp, *.log)');
  cmbRuleType.Items.Add('正则表达式 (如 ^~\$.*\.xlsx$)');
  cmbRuleType.Items.Add('最小大小 (如 10MB)');
  cmbRuleType.Items.Add('最大大小 (如 1GB)');
  cmbRuleType.Items.Add('修改时间晚于 (如 2024-01-01)');
  cmbRuleType.Items.Add('修改时间早于 (如 2025-12-31)');
  cmbRuleType.ItemIndex := 0;
  
  chkEnabled.Checked := True;
  UpdatePatternHint;
end;

procedure TfrmFilterRulesEditor.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FRules);
end;

procedure TfrmFilterRulesEditor.SetRulesText(const ARulesText: string);
var
  Parts: TArray<string>;
  S: string;
  Rule: TFilterRule;
begin
  FRules.Clear;
  Parts := ARulesText.Split([',', ';', #10, #13], TStringSplitOptions.ExcludeEmpty);
  for S in Parts do
  begin
    if Trim(S) = '' then Continue;
    Rule := TFilterRule.Parse(S);
    if Rule.Pattern <> '' then
      FRules.Add(Rule);
  end;
  RefreshListView;
  RefreshPreview;
end;

function TfrmFilterRulesEditor.GetRulesText: string;
var
  SL: TStringList;
  Rule: TFilterRule;
begin
  SL := TStringList.Create;
  try
    for Rule in FRules do
    begin
      if Rule.Enabled and (Rule.Pattern <> '') then
        SL.Add(Rule.ToString);
    end;
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

class function TfrmFilterRulesEditor.EditRules(AOwner: TComponent; var ARulesText: string): Boolean;
var
  Frm: TfrmFilterRulesEditor;
begin
  Frm := TfrmFilterRulesEditor.Create(AOwner);
  try
    Frm.SetRulesText(ARulesText);
    Result := Frm.ShowModal = mrOK;
    if Result then
      ARulesText := Frm.GetRulesText;
  finally
    Frm.Free;
  end;
end;

procedure TfrmFilterRulesEditor.RefreshListView;
var
  I: Integer;
  Item: TListItem;
  Rule: TFilterRule;
begin
  lvRules.Items.BeginUpdate;
  try
    lvRules.Items.Clear;
    for I := 0 to FRules.Count - 1 do
    begin
      Rule := FRules[I];
      Item := lvRules.Items.Add;
      Item.Caption := IntToStr(I + 1);
      Item.SubItems.Add(TFilterRule.GetTypeName(Rule.RuleType));
      Item.SubItems.Add(Rule.Pattern);
      if Rule.Enabled then
        Item.SubItems.Add('是')
      else
        Item.SubItems.Add('否');
      Item.Data := Pointer(I);
    end;
  finally
    lvRules.Items.EndUpdate;
  end;
end;

procedure TfrmFilterRulesEditor.RefreshPreview;
var
  Rule: TFilterRule;
begin
  memoPreview.Lines.BeginUpdate;
  try
    memoPreview.Lines.Clear;
    for Rule in FRules do
    begin
      if Rule.Enabled then
        memoPreview.Lines.Add(Rule.ToString)
      else
        memoPreview.Lines.Add('# (禁用) ' + Rule.ToString);
    end;
  finally
    memoPreview.Lines.EndUpdate;
  end;
end;

procedure TfrmFilterRulesEditor.LoadRuleToEditor(const Rule: TFilterRule);
begin
  cmbRuleType.ItemIndex := Ord(Rule.RuleType);
  edtPattern.Text := Rule.Pattern;
  chkEnabled.Checked := Rule.Enabled;
  UpdatePatternHint;
end;

function TfrmFilterRulesEditor.GetRuleFromEditor: TFilterRule;
begin
  Result.RuleType := TFilterRuleType(cmbRuleType.ItemIndex);
  Result.Pattern := Trim(edtPattern.Text);
  Result.Enabled := chkEnabled.Checked;
end;

procedure TfrmFilterRulesEditor.UpdatePatternHint;
begin
  case cmbRuleType.ItemIndex of
    0: edtPattern.TextHint := '*.tmp, *.log, ~$*, .DS_Store';
    1: edtPattern.TextHint := '^~\$.*\.xlsx$, \.bak$, thumbs\.db$';
    2: edtPattern.TextHint := '10MB, 100KB, 1GB';
    3: edtPattern.TextHint := '500MB, 2GB';
    4: edtPattern.TextHint := '2024-01-01';
    5: edtPattern.TextHint := '2025-12-31';
  end;
end;

procedure TfrmFilterRulesEditor.cmbRuleTypeChange(Sender: TObject);
begin
  UpdatePatternHint;
end;

procedure TfrmFilterRulesEditor.btnAddClick(Sender: TObject);
var
  Rule: TFilterRule;
begin
  FEditingIndex := -1;
  Rule.RuleType := frtWildcard;
  Rule.Pattern := '';
  Rule.Enabled := True;
  LoadRuleToEditor(Rule);
  edtPattern.SetFocus;
end;

procedure TfrmFilterRulesEditor.btnEditClick(Sender: TObject);
begin
  if lvRules.Selected = nil then Exit;
  FEditingIndex := Integer(lvRules.Selected.Data);
  if (FEditingIndex >= 0) and (FEditingIndex < FRules.Count) then
    LoadRuleToEditor(FRules[FEditingIndex]);
end;

procedure TfrmFilterRulesEditor.btnDeleteClick(Sender: TObject);
var
  Idx: Integer;
begin
  if lvRules.Selected = nil then Exit;
  Idx := Integer(lvRules.Selected.Data);
  if (Idx >= 0) and (Idx < FRules.Count) then
  begin
    FRules.Delete(Idx);
    FEditingIndex := -1;
    RefreshListView;
    RefreshPreview;
  end;
end;

procedure TfrmFilterRulesEditor.btnMoveUpClick(Sender: TObject);
var
  Idx: Integer;
  Temp: TFilterRule;
begin
  if lvRules.Selected = nil then Exit;
  Idx := Integer(lvRules.Selected.Data);
  if (Idx > 0) and (Idx < FRules.Count) then
  begin
    Temp := FRules[Idx];
    FRules[Idx] := FRules[Idx - 1];
    FRules[Idx - 1] := Temp;
    RefreshListView;
    RefreshPreview;
    lvRules.Items[Idx - 1].Selected := True;
  end;
end;

procedure TfrmFilterRulesEditor.btnMoveDownClick(Sender: TObject);
var
  Idx: Integer;
  Temp: TFilterRule;
begin
  if lvRules.Selected = nil then Exit;
  Idx := Integer(lvRules.Selected.Data);
  if (Idx >= 0) and (Idx < FRules.Count - 1) then
  begin
    Temp := FRules[Idx];
    FRules[Idx] := FRules[Idx + 1];
    FRules[Idx + 1] := Temp;
    RefreshListView;
    RefreshPreview;
    lvRules.Items[Idx + 1].Selected := True;
  end;
end;

procedure TfrmFilterRulesEditor.btnApplyRuleClick(Sender: TObject);
var
  Rule: TFilterRule;
begin
  Rule := GetRuleFromEditor;
  if Rule.Pattern = '' then
  begin
    ShowMessage('请输入规则内容');
    Exit;
  end;
  
  // 验证正则表达式
  if Rule.RuleType = frtRegex then
  begin
    try
      TRegEx.Create(Rule.Pattern);
    except
      on E: Exception do
      begin
        ShowMessage('无效的正则表达式: ' + E.Message);
        Exit;
      end;
    end;
  end;
  
  if FEditingIndex >= 0 then
  begin
    // 更新现有规则
    FRules[FEditingIndex] := Rule;
  end
  else
  begin
    // 添加新规则
    FRules.Add(Rule);
  end;
  
  FEditingIndex := -1;
  RefreshListView;
  RefreshPreview;
end;

procedure TfrmFilterRulesEditor.lvRulesSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if Selected and (Item <> nil) then
  begin
    FEditingIndex := Integer(Item.Data);
    if (FEditingIndex >= 0) and (FEditingIndex < FRules.Count) then
      LoadRuleToEditor(FRules[FEditingIndex]);
  end;
end;

function TfrmFilterRulesEditor.TestPath(const APath: string): Boolean;
var
  Rule: TFilterRule;
  FileName: string;
  RE: TRegEx;
begin
  Result := False;
  FileName := ExtractFileName(APath);
  
  for Rule in FRules do
  begin
    if not Rule.Enabled then Continue;
    
    case Rule.RuleType of
      frtWildcard:
        if MatchesMask(FileName, Rule.Pattern) or MatchesMask(APath, Rule.Pattern) then
          Exit(True);
          
      frtRegex:
        begin
          try
            RE := TRegEx.Create(Rule.Pattern, [roIgnoreCase]);
            if RE.IsMatch(APath) or RE.IsMatch(FileName) then
              Exit(True);
          except
          end;
        end;
        
      // 大小和时间过滤需要实际文件，这里只测试通配符和正则
      frtSizeMin, frtSizeMax, frtTimeAfter, frtTimeBefore:
        ; // 跳过，无法在测试中验证
    end;
  end;
end;

procedure TfrmFilterRulesEditor.btnTestClick(Sender: TObject);
var
  Path: string;
  Matched: Boolean;
begin
  Path := Trim(edtTestPath.Text);
  if Path = '' then
  begin
    lblTestResult.Caption := '请输入测试路径';
    lblTestResult.Font.Color := clWindowText;
    Exit;
  end;
  
  Matched := TestPath(Path);
  if Matched then
  begin
    lblTestResult.Caption := '✓ 匹配：该路径将被忽略';
    lblTestResult.Font.Color := clRed;
  end
  else
  begin
    lblTestResult.Caption := '✗ 不匹配：该路径不会被忽略';
    lblTestResult.Font.Color := clGreen;
  end;
end;

procedure TfrmFilterRulesEditor.btnOKClick(Sender: TObject);
begin
  ModalResult := mrOK;
end;

procedure TfrmFilterRulesEditor.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
