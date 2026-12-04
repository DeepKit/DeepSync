unit uFilterRulesForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Controls.Presentation, FMX.Effects,
  FMX.Memo, FMX.Memo.Types, FMX.ScrollBox, FMX.ListBox,
  uAppTheme;

type
  TFilterRulesForm = class(TForm)
  private
    FFilterRules: string;
    // UI 控件
    RectBackground: TRectangle;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    LblDescription: TLabel;
    // 预设区
    LayoutPresets: TLayout;
    LblPresets: TLabel;
    ListPresets: TListBox;
    // 编辑区
    LayoutEditor: TLayout;
    LblRules: TLabel;
    MemoRules: TMemo;
    LblHelp: TLabel;
    // 底部按钮
    LayoutButtons: TLayout;
    BtnCancel: TRectangle;
    LblBtnCancel: TLabel;
    BtnSave: TRectangle;
    LblBtnSave: TLabel;
    
    procedure CreateControls;
    procedure ApplyTheme;
    procedure LoadPresets;
    procedure ListPresetsItemClick(const Sender: TCustomListBox; const Item: TListBoxItem);
    procedure BtnCancelClick(Sender: TObject);
    procedure BtnSaveClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    property FilterRules: string read FFilterRules write FFilterRules;
    procedure LoadRules(const ARules: string);
    function GetRules: string;
  end;

function ShowFilterRulesDialog(var ARules: string): Boolean;

implementation

uses
  DeepBase.i18n, uI18nText;

function ShowFilterRulesDialog(var ARules: string): Boolean;
var
  Dlg: TFilterRulesForm;
begin
  Result := False;
  Dlg := TFilterRulesForm.Create(nil);
  try
    Dlg.LoadRules(ARules);
    if Dlg.ShowModal = mrOk then
    begin
      ARules := Dlg.GetRules;
      Result := True;
    end;
  finally
    Dlg.Free;
  end;
end;

constructor TFilterRulesForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  
  Self.Caption := Tr('FilterRules.Caption', '过滤规则');
  Self.ClientWidth := 600;
  Self.ClientHeight := 500;
  Self.Position := TFormPosition.ScreenCenter;
  Self.BorderStyle := TFmxFormBorderStyle.None;
  Self.Fill.Kind := TBrushKind.Solid;
  Self.Fill.Color := TAppTheme.Transparent;
  Self.Transparency := True;
  
  CreateControls;
  ApplyTheme;
  LoadPresets;
end;

procedure TFilterRulesForm.CreateControls;
begin
  // 背景遮罩
  RectBackground := TRectangle.Create(Self);
  RectBackground.Parent := Self;
  RectBackground.Align := TAlignLayout.Client;
  RectBackground.Stroke.Kind := TBrushKind.None;
  
  // 内容布局
  LayoutContent := TLayout.Create(Self);
  LayoutContent.Parent := RectBackground;
  LayoutContent.Align := TAlignLayout.Center;
  LayoutContent.Width := 550;
  LayoutContent.Height := 470;
  
  // 面板
  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := LayoutContent;
  RectPanel.Align := TAlignLayout.Client;
  RectPanel.Stroke.Kind := TBrushKind.None;
  
  ShadowEffect := TShadowEffect.Create(Self);
  ShadowEffect.Parent := RectPanel;
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;
  
  // 标题
  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := RectPanel;
  LblTitle.Position.X := 25;
  LblTitle.Position.Y := 20;
  LblTitle.Width := 300;
  LblTitle.Height := 30;
  LblTitle.Text := Tr('FilterRules.Title', '📝 过滤规则编辑');
  LblTitle.StyledSettings := [];
  
  // 描述
  LblDescription := TLabel.Create(Self);
  LblDescription.Parent := RectPanel;
  LblDescription.Position.X := 25;
  LblDescription.Position.Y := 50;
  LblDescription.Width := 500;
  LblDescription.Height := 20;
  LblDescription.Text := Tr('FilterRules.Description', '定义要排除的文件和目录，支持通配符和正则表达式');
  LblDescription.StyledSettings := [];
  
  // 预设区
  LayoutPresets := TLayout.Create(Self);
  LayoutPresets.Parent := RectPanel;
  LayoutPresets.Position.X := 25;
  LayoutPresets.Position.Y := 80;
  LayoutPresets.Width := 160;
  LayoutPresets.Height := 300;
  
  LblPresets := TLabel.Create(Self);
  LblPresets.Parent := LayoutPresets;
  LblPresets.Position.X := 0;
  LblPresets.Position.Y := 0;
  LblPresets.Width := 150;
  LblPresets.Height := 20;
  LblPresets.Text := Tr('FilterRules.Presets', '常用预设：');
  LblPresets.StyledSettings := [];
  
  ListPresets := TListBox.Create(Self);
  ListPresets.Parent := LayoutPresets;
  ListPresets.Position.X := 0;
  ListPresets.Position.Y := 25;
  ListPresets.Width := 150;
  ListPresets.Height := 270;
  ListPresets.OnItemClick := ListPresetsItemClick;
  
  // 编辑区
  LayoutEditor := TLayout.Create(Self);
  LayoutEditor.Parent := RectPanel;
  LayoutEditor.Position.X := 195;
  LayoutEditor.Position.Y := 80;
  LayoutEditor.Width := 330;
  LayoutEditor.Height := 300;
  
  LblRules := TLabel.Create(Self);
  LblRules.Parent := LayoutEditor;
  LblRules.Position.X := 0;
  LblRules.Position.Y := 0;
  LblRules.Width := 320;
  LblRules.Height := 20;
  LblRules.Text := Tr('FilterRules.Rules', '排除规则（每行一条）：');
  LblRules.StyledSettings := [];
  
  MemoRules := TMemo.Create(Self);
  MemoRules.Parent := LayoutEditor;
  MemoRules.Position.X := 0;
  MemoRules.Position.Y := 25;
  MemoRules.Width := 320;
  MemoRules.Height := 180;
  MemoRules.StyledSettings := [];
  
  LblHelp := TLabel.Create(Self);
  LblHelp.Parent := LayoutEditor;
  LblHelp.Position.X := 0;
  LblHelp.Position.Y := 210;
  LblHelp.Width := 320;
  LblHelp.Height := 90;
  LblHelp.WordWrap := True;
  LblHelp.StyledSettings := [];
  LblHelp.Text :=
    Tr('FilterRules.HelpHeader', '语法说明：') + sLineBreak +
    Tr('FilterRules.HelpWildcards', '• 通配符: *.tmp, *.bak, temp*') + sLineBreak +
    Tr('FilterRules.HelpRegex', '• 正则: re:^\\..*  (以点开头的文件)') + sLineBreak +
    Tr('FilterRules.HelpSize', '• 大小过滤: size>100MB, size<1KB') + sLineBreak +
    Tr('FilterRules.HelpTime', '• 时间过滤: mtime>2024-01-01');
  
  // 底部按钮
  LayoutButtons := TLayout.Create(Self);
  LayoutButtons.Parent := RectPanel;
  LayoutButtons.Position.X := 25;
  LayoutButtons.Position.Y := 395;
  LayoutButtons.Width := 500;
  LayoutButtons.Height := 45;
  
  BtnCancel := TRectangle.Create(Self);
  BtnCancel.Parent := LayoutButtons;
  BtnCancel.Position.X := 300;
  BtnCancel.Position.Y := 0;
  BtnCancel.Width := 100;
  BtnCancel.Height := 36;
  BtnCancel.Stroke.Kind := TBrushKind.None;
  BtnCancel.OnClick := BtnCancelClick;
  
  LblBtnCancel := TLabel.Create(Self);
  LblBtnCancel.Parent := BtnCancel;
  LblBtnCancel.Align := TAlignLayout.Client;
  LblBtnCancel.Text := Tr('Common.Cancel', '取消');
  LblBtnCancel.StyledSettings := [];
  LblBtnCancel.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnCancel.HitTest := False;
  
  BtnSave := TRectangle.Create(Self);
  BtnSave.Parent := LayoutButtons;
  BtnSave.Position.X := 410;
  BtnSave.Position.Y := 0;
  BtnSave.Width := 100;
  BtnSave.Height := 36;
  BtnSave.Stroke.Kind := TBrushKind.None;
  BtnSave.OnClick := BtnSaveClick;
  
  LblBtnSave := TLabel.Create(Self);
  LblBtnSave.Parent := BtnSave;
  LblBtnSave.Align := TAlignLayout.Client;
  LblBtnSave.Text := Tr('Common.Save', '保存');
  LblBtnSave.StyledSettings := [];
  LblBtnSave.TextSettings.HorzAlign := TTextAlign.Center;
  LblBtnSave.HitTest := False;
end;

procedure TFilterRulesForm.ApplyTheme;
begin
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblDescription.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblDescription.TextSettings.Font.Size := 12;
  LblDescription.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  LblPresets.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblPresets.TextSettings.Font.Size := 13;
  LblPresets.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblPresets.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblRules.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblRules.TextSettings.Font.Size := 13;
  LblRules.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblRules.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  MemoRules.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
  MemoRules.TextSettings.Font.Size := 12;
  MemoRules.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblHelp.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblHelp.TextSettings.Font.Size := 11;
  LblHelp.TextSettings.FontColor := TAppTheme.TextMuted;
  
  BtnCancel.Fill.Color := TAppTheme.BgInput;
  BtnCancel.XRadius := 6;
  BtnCancel.YRadius := 6;
  BtnCancel.Stroke.Color := TAppTheme.Border;
  BtnCancel.Stroke.Kind := TBrushKind.Solid;
  LblBtnCancel.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnCancel.TextSettings.Font.Size := 13;
  LblBtnCancel.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  BtnSave.Fill.Color := TAppTheme.Primary;
  BtnSave.XRadius := 6;
  BtnSave.YRadius := 6;
  LblBtnSave.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblBtnSave.TextSettings.Font.Size := 13;
  LblBtnSave.TextSettings.FontColor := TAppTheme.TextOnPrimary;
end;

procedure TFilterRulesForm.LoadPresets;
var
  Item: TListBoxItem;
begin
  // 临时文件
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetTempFiles', '临时文件');
  Item.TagString := '*.tmp'#13#10'*.temp'#13#10'~$*'#13#10'*.swp'#13#10'.DS_Store'#13#10'Thumbs.db';
  ListPresets.AddObject(Item);
  
  // 编译产物
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetBuildArtifacts', '编译产物');
  Item.TagString := '*.exe'#13#10'*.dll'#13#10'*.obj'#13#10'*.o'#13#10'*.dcu'#13#10'*.pdb'#13#10'*.res'#13#10'bin'#13#10'obj'#13#10'Debug'#13#10'Release';
  ListPresets.AddObject(Item);
  
  // 版本控制
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetVCS', '版本控制');
  Item.TagString := '.git'#13#10'.svn'#13#10'.hg'#13#10'.bzr';
  ListPresets.AddObject(Item);
  
  // 包管理
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetPackageDirs', '包管理目录');
  Item.TagString := 'node_modules'#13#10'__pycache__'#13#10'.venv'#13#10'venv'#13#10'vendor'#13#10'.nuget';
  ListPresets.AddObject(Item);
  
  // 日志文件
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetLogFiles', '日志文件');
  Item.TagString := '*.log'#13#10'*.logs'#13#10'logs';
  ListPresets.AddObject(Item);
  
  // 备份文件
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetBackupFiles', '备份文件');
  Item.TagString := '*.bak'#13#10'*.backup'#13#10'*.old'#13#10'*~';
  ListPresets.AddObject(Item);
  
  // 大文件
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetLargeFiles', '大文件 (>100MB)');
  Item.TagString := 'size>100MB';
  ListPresets.AddObject(Item);
  
  // 隐藏文件
  Item := TListBoxItem.Create(ListPresets);
  Item.Text := Tr('FilterRules.PresetHiddenFiles', '隐藏文件');
  Item.TagString := 're:^\..*';
  ListPresets.AddObject(Item);
end;

procedure TFilterRulesForm.ListPresetsItemClick(const Sender: TCustomListBox; const Item: TListBoxItem);
var
  PresetRules, CurrentRules: string;
begin
  if not Assigned(Item) then Exit;
  
  PresetRules := Item.TagString;
  CurrentRules := MemoRules.Lines.Text;
  
  // 追加预设规则到现有规则
  if CurrentRules.Trim <> '' then
    MemoRules.Lines.Text := CurrentRules + #13#10 + PresetRules
  else
    MemoRules.Lines.Text := PresetRules;
end;

procedure TFilterRulesForm.LoadRules(const ARules: string);
begin
  FFilterRules := ARules;
  // 将分号/逗号分隔转换为换行
  MemoRules.Lines.Text := ARules.Replace(';', #13#10).Replace(',', #13#10);
end;

function TFilterRulesForm.GetRules: string;
var
  Lines: TArray<string>;
  Line: string;
  Result_: string;
begin
  // 将换行转换回分号分隔
  Result_ := '';
  Lines := MemoRules.Lines.Text.Split([#13#10, #13, #10]);
  for Line in Lines do
  begin
    if Line.Trim <> '' then
    begin
      if Result_ <> '' then
        Result_ := Result_ + ';';
      Result_ := Result_ + Line.Trim;
    end;
  end;
  Result := Result_;
end;

procedure TFilterRulesForm.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TFilterRulesForm.BtnSaveClick(Sender: TObject);
begin
  FFilterRules := GetRules;
  ModalResult := mrOk;
end;

end.
