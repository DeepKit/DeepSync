unit uNewLocalTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  uAppTheme, uFilterRulesForm, uTaskContracts, DeepBase.FMX.HB.Dialogs;

type
  TNewLocalTaskForm = class(TForm)
    RectBackground: TRectangle;
    ScrollForm: TVertScrollBox;
    LayoutContent: TLayout;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LblTitle: TLabel;
    LblTaskName: TLabel;
    EditTaskName: TEdit;
    LblSourcePath: TLabel;
    LayoutSource: TLayout;
    EditSourcePath: TEdit;
    BtnBrowseSource: TRectangle;
    LblBtnBrowseSource: TLabel;
    LblTargetPath: TLabel;
    LayoutTarget: TLayout;
    EditTargetPath: TEdit;
    BtnBrowseTarget: TRectangle;
    LblBtnBrowseTarget: TLabel;
    LblSyncMode: TLabel;
    ComboSyncMode: TComboBox;
    LblSyncModeHint: TLabel;
    LblSyncDirection: TLabel;
    ComboSyncDirection: TComboBox;
    LblSyncDirectionHint: TLabel;
    LblDeleteBehavior: TLabel;
    LblFileCategory: TLabel;
    ComboFileCategory: TComboBox;
    LblFilterRules: TLabel;
    LblFilterRulesHint: TLabel;
    EditFilterRules: TEdit;
    BtnFilterRules: TRectangle;
    LblBtnFilterRules: TLabel;
    ChkUseDefaultExcludes: TCheckBox;
    LblUseDefaultExcludesHint: TLabel;
    LayoutButtons: TLayout;
    BtnCancel: TRectangle;
    LblBtnCancel: TLabel;
    BtnCreate: TRectangle;
    LblBtnCreate: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure BtnBrowseSourceClick(Sender: TObject);
    procedure BtnBrowseTargetClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure BtnCreateClick(Sender: TObject);
  private
    FTaskData: TLocalTaskData;
    FIsEdit: Boolean;
    FDragging: Boolean;
    FDragStart: TPointF;
    procedure ApplyTheme;
    procedure InitializeUI;
    procedure CreateDynamicControls;
    procedure ComboSyncDirectionChange(Sender: TObject);
    procedure BtnFilterRulesClick(Sender: TObject);
    procedure ChkUseDefaultExcludesChange(Sender: TObject);
    function FilterSummary(const ARules: string): string;
    function ValidateInput: Boolean;
    procedure HandleTitleMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure HandleTitleMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Single);
    procedure HandleTitleMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
  public
    property TaskData: TLocalTaskData read FTaskData write FTaskData;
    property IsEdit: Boolean read FIsEdit write FIsEdit;
    procedure LoadTaskData(const AData: TLocalTaskData);
  end;

var
  NewLocalTaskForm: TNewLocalTaskForm;

implementation

{$R *.fmx}

uses
  {$IFDEF MSWINDOWS}
  uDialogUtils,
  {$ENDIF}
  FMX.Platform, System.IOUtils, DeepBase.i18n, uI18nText;

procedure TNewLocalTaskForm.FormCreate(Sender: TObject);
begin
  FIsEdit := False;
  FDragging := False;
  FTaskData.Enabled := True;
  FTaskData.SyncDirection := 0;
  CreateDynamicControls;
  ApplyTheme;
  InitializeUI;
  
  // 标题栏拖动支持
  LblTitle.Cursor := crSizeAll;
  LblTitle.HitTest := True;
  LblTitle.OnMouseDown := HandleTitleMouseDown;
  LblTitle.OnMouseMove := HandleTitleMouseMove;
  LblTitle.OnMouseUp := HandleTitleMouseUp;
end;

procedure TNewLocalTaskForm.HandleTitleMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if Button = TMouseButton.mbLeft then
  begin
    FDragging := True;
    Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
    if Assigned(TControl(Sender).Scene) then
      Pt := TControl(Sender).Scene.LocalToScreen(Pt);
    FDragStart := Pt;
  end;
end;

procedure TNewLocalTaskForm.HandleTitleMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Single);
var
  Pt: TPointF;
begin
  if FDragging then
  begin
    Pt := TControl(Sender).LocalToAbsolute(TPointF.Create(X, Y));
    if Assigned(TControl(Sender).Scene) then
      Pt := TControl(Sender).Scene.LocalToScreen(Pt);
    Left := Left + Round(Pt.X - FDragStart.X);
    Top := Top + Round(Pt.Y - FDragStart.Y);
    FDragStart := Pt;
  end;
end;

procedure TNewLocalTaskForm.HandleTitleMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  if Button = TMouseButton.mbLeft then
    FDragging := False;
end;

procedure TNewLocalTaskForm.CreateDynamicControls;
const
  Margin = 24;
  ContentWidth = 432;
  GapTight = 4;      // 控件与其说明文字
  GapLabel = 16;     // 说明文字与下一个标签
  GapSection = 20;   // 分组之间的间距
var
  Y: Single;
begin
  // 本窗体的字段全部按顺序纵向排布在 RectPanel 上，滚动由 ScrollForm 负责。
  // 早期用魔法偏移量(+165)把面板顶高，结果标签和下拉框互相压住、底部被裁，
  // 现在改成单一 Y 游标顺序推进，绝不再出现坐标重叠。
  Y := ComboSyncMode.Position.Y + ComboSyncMode.Height + 12;

  // 同步模式说明
  LblSyncModeHint := TLabel.Create(Self);
  LblSyncModeHint.Parent := RectPanel;
  LblSyncModeHint.Position.X := Margin;
  LblSyncModeHint.Position.Y := Y;
  LblSyncModeHint.Width := ContentWidth;
  LblSyncModeHint.Height := 16;
  LblSyncModeHint.StyledSettings := [];

  Y := LblSyncModeHint.Position.Y + LblSyncModeHint.Height + GapLabel;

  // 同步方向标签
  LblSyncDirection := TLabel.Create(Self);
  LblSyncDirection.Parent := RectPanel;
  LblSyncDirection.Position.X := Margin;
  LblSyncDirection.Position.Y := Y;
  LblSyncDirection.Width := 100;
  LblSyncDirection.Height := 20;
  LblSyncDirection.Text := Tr('LocalTask.DirectionLabel', '同步方向');
  LblSyncDirection.StyledSettings := [];

  Y := LblSyncDirection.Position.Y + LblSyncDirection.Height + GapTight;

  // 同步方向下拉框
  ComboSyncDirection := TComboBox.Create(Self);
  ComboSyncDirection.Parent := RectPanel;
  ComboSyncDirection.Position.X := Margin;
  ComboSyncDirection.Position.Y := Y;
  ComboSyncDirection.Width := ComboSyncMode.Width;
  ComboSyncDirection.Height := 30;
  ComboSyncDirection.OnChange := ComboSyncDirectionChange;

  Y := ComboSyncDirection.Position.Y + ComboSyncDirection.Height + GapTight;

  // 同步方向说明
  LblSyncDirectionHint := TLabel.Create(Self);
  LblSyncDirectionHint.Parent := RectPanel;
  LblSyncDirectionHint.Position.X := Margin;
  LblSyncDirectionHint.Position.Y := Y;
  LblSyncDirectionHint.Width := ContentWidth;
  LblSyncDirectionHint.Height := 16;
  LblSyncDirectionHint.StyledSettings := [];

  Y := LblSyncDirectionHint.Position.Y + LblSyncDirectionHint.Height + GapTight;

  // 删除行为说明
  LblDeleteBehavior := TLabel.Create(Self);
  LblDeleteBehavior.Parent := RectPanel;
  LblDeleteBehavior.Position.X := Margin;
  LblDeleteBehavior.Position.Y := Y;
  LblDeleteBehavior.Width := ContentWidth;
  LblDeleteBehavior.Height := 16;
  LblDeleteBehavior.StyledSettings := [];

  Y := LblDeleteBehavior.Position.Y + LblDeleteBehavior.Height + GapSection;

  // 排除规则标签
  LblFilterRules := TLabel.Create(Self);
  LblFilterRules.Parent := RectPanel;
  LblFilterRules.Position.X := Margin;
  LblFilterRules.Position.Y := Y;
  LblFilterRules.Width := 100;
  LblFilterRules.Height := 20;
  LblFilterRules.Text := Tr('LocalTask.FilterRulesLabel', '过滤规则');
  LblFilterRules.StyledSettings := [];

  Y := LblFilterRules.Position.Y + LblFilterRules.Height + GapTight;

  // 排除规则输入框（展示当前规则；点击右侧按钮打开规则编辑器）
  EditFilterRules := TEdit.Create(Self);
  EditFilterRules.Parent := RectPanel;
  EditFilterRules.Position.X := Margin;
  EditFilterRules.Position.Y := Y;
  EditFilterRules.Width := 290;
  EditFilterRules.Height := 30;
  EditFilterRules.TextPrompt := Tr('LocalTask.FilterRulesPrompt', '分号分隔的规则，例如 *.tmp;.git');
  EditFilterRules.ReadOnly := True;

  BtnFilterRules := TRectangle.Create(Self);
  BtnFilterRules.Parent := RectPanel;
  BtnFilterRules.Position.X := EditFilterRules.Position.X + EditFilterRules.Width + 10;
  BtnFilterRules.Position.Y := EditFilterRules.Position.Y;
  BtnFilterRules.Width := 60;
  BtnFilterRules.Height := 30;
  BtnFilterRules.OnClick := BtnFilterRulesClick;

  LblBtnFilterRules := TLabel.Create(Self);
  LblBtnFilterRules.Parent := BtnFilterRules;
  LblBtnFilterRules.Align := TAlignLayout.Client;
  LblBtnFilterRules.Text := Tr('LocalTask.FilterRulesEdit', '编辑');
  LblBtnFilterRules.StyledSettings := [];
  LblBtnFilterRules.HitTest := False;

  Y := EditFilterRules.Position.Y + EditFilterRules.Height + GapTight;

  // 排除规则说明（告知用户当前会排除什么）
  LblFilterRulesHint := TLabel.Create(Self);
  LblFilterRulesHint.Parent := RectPanel;
  LblFilterRulesHint.Position.X := Margin;
  LblFilterRulesHint.Position.Y := Y;
  LblFilterRulesHint.Width := ContentWidth;
  LblFilterRulesHint.Height := 16;
  LblFilterRulesHint.StyledSettings := [];

  Y := LblFilterRulesHint.Position.Y + LblFilterRulesHint.Height + 12;

  // 出厂排除规则开关
  ChkUseDefaultExcludes := TCheckBox.Create(Self);
  ChkUseDefaultExcludes.Parent := RectPanel;
  ChkUseDefaultExcludes.Position.X := Margin;
  ChkUseDefaultExcludes.Position.Y := Y;
  ChkUseDefaultExcludes.Width := 120;
  ChkUseDefaultExcludes.Height := 22;
  ChkUseDefaultExcludes.Text := Tr('LocalTask.UseDefaultExcludes', '使用默认排除规则');
  ChkUseDefaultExcludes.IsChecked := True;
  ChkUseDefaultExcludes.OnChange := ChkUseDefaultExcludesChange;

  Y := ChkUseDefaultExcludes.Position.Y + ChkUseDefaultExcludes.Height + GapTight;

  LblUseDefaultExcludesHint := TLabel.Create(Self);
  LblUseDefaultExcludesHint.Parent := RectPanel;
  LblUseDefaultExcludesHint.Position.X := Margin;
  LblUseDefaultExcludesHint.Position.Y := Y;
  LblUseDefaultExcludesHint.Width := ContentWidth;
  LblUseDefaultExcludesHint.Height := 16;
  LblUseDefaultExcludesHint.StyledSettings := [];

  // LayoutButtons 是 Align=Bottom，始终贴面板底部；面板高度取
  // "最后一个控件 + 24 间距 + 40 按钮 + 24 边距"，保证按钮不与内容重叠。
  RectPanel.Height := Ceil(LblUseDefaultExcludesHint.Position.Y +
    LblUseDefaultExcludesHint.Height + 24 + LayoutButtons.Height + 24);
  LayoutContent.Height := RectPanel.Height;
end;

procedure TNewLocalTaskForm.ComboSyncDirectionChange(Sender: TObject);
begin
  case ComboSyncDirection.ItemIndex of
    0: begin
      LblSyncDirectionHint.Text := Tr('LocalTask.DirectionHintOneWay', '源文件夹的更改将同步到目标文件夹');
      LblDeleteBehavior.Text := Tr('LocalTask.DeleteBehaviorOneWay', '⚠️ 源文件删除后，目标对应文件将移入回收站');
    end;
    1: begin
      LblSyncDirectionHint.Text := Tr('LocalTask.DirectionHintReverse', '目标文件夹的更改将同步到源文件夹');
      LblDeleteBehavior.Text := Tr('LocalTask.DeleteBehaviorReverse', '⚠️ 目标文件删除后，源对应文件将移入回收站');
    end;
    2: begin
      LblSyncDirectionHint.Text := Tr('LocalTask.DirectionHintTwoWay', '两个文件夹相互同步，保持一致');
      LblDeleteBehavior.Text := Tr('LocalTask.DeleteBehaviorTwoWay', '⚠️ 任一方删除文件，另一方对应文件将移入回收站');
    end;
  end;
end;

function TNewLocalTaskForm.FilterSummary(const ARules: string): string;
begin
  if StringReplace(ARules, ';', '', [rfReplaceAll]).Trim() <> '' then
    Result := Tr('LocalTask.FilterRulesAppliedFmt', '已应用过滤规则') + ': ' + ARules
  else
    Result := Tr('LocalTask.FilterRulesAppliedEmpty', '未配置过滤规则');
end;

procedure TNewLocalTaskForm.BtnFilterRulesClick(Sender: TObject);
var
  Rules: string;
begin
  Rules := EditFilterRules.Text;
  if ShowFilterRulesDialog(Rules) then
  begin
    EditFilterRules.Text := Rules;
    LblFilterRulesHint.Text := LblFilterRulesHint.Text + #13#10 + Tr('LocalTask.FilterRulesRestartRequired', '修改过滤规则后需要重启任务才会生效');
  end;
end;

procedure TNewLocalTaskForm.ChkUseDefaultExcludesChange(Sender: TObject);
begin
  if Assigned(ChkUseDefaultExcludes) then
  begin
    if ChkUseDefaultExcludes.IsChecked and (LblUseDefaultExcludesHint <> nil) then
      LblUseDefaultExcludesHint.Text := Tr('LocalTask.UseDefaultExcludesHintOn', '已启用默认排除规则（临时文件、缓存、版本控制目录等）')
    else if LblUseDefaultExcludesHint <> nil then
      LblUseDefaultExcludesHint.Text := Tr('LocalTask.UseDefaultExcludesHintOff', '未启用默认排除规则，将同步目录下所有文件');
    LblFilterRulesHint.Text := FilterSummary(EditFilterRules.Text);
  end;
end;

procedure TNewLocalTaskForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := TAppTheme.Overlay;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.Stroke.Kind := TBrushKind.Solid;
  RectPanel.Stroke.Color := TAppTheme.Border;
  RectPanel.Stroke.Thickness := 1;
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
  LblTaskName.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblSourcePath.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblTargetPath.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblSyncMode.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblFileCategory.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  // 动态创建的控件样式
  LblSyncDirection.TextSettings.FontColor := TAppTheme.TextPrimary;
  LblSyncDirection.TextSettings.Font.Family := TAppTheme.FontFamily;
  
  LblSyncModeHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSyncModeHint.TextSettings.Font.Size := 11;
  LblSyncModeHint.TextSettings.FontColor := TAppTheme.TextMuted;
  
  LblSyncDirectionHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblSyncDirectionHint.TextSettings.Font.Size := 11;
  LblSyncDirectionHint.TextSettings.FontColor := TAppTheme.TextMuted;
  
  LblDeleteBehavior.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblDeleteBehavior.TextSettings.Font.Size := 11;
  LblDeleteBehavior.TextSettings.FontColor := TAppTheme.Warning;
  
  // 浏览按钮
  BtnBrowseSource.Fill.Color := TAppTheme.BgInput;
  BtnBrowseSource.Stroke.Color := TAppTheme.Border;
  BtnBrowseSource.XRadius := 6;
  BtnBrowseSource.YRadius := 6;
  
  BtnBrowseTarget.Fill.Color := TAppTheme.BgInput;
  BtnBrowseTarget.Stroke.Color := TAppTheme.Border;
  BtnBrowseTarget.XRadius := 6;
  BtnBrowseTarget.YRadius := 6;
  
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

procedure TNewLocalTaskForm.InitializeUI;
begin
  LblTitle.Text := Tr('LocalTask.TitleNew', '新建局域网同步任务');
  LblTaskName.Text := Tr('NewTask.TaskName', '任务名称');
  LblSourcePath.Text := Tr('NewTask.SourcePath', '源路径');
  LblTargetPath.Text := Tr('NewTask.TargetPath', '目标路径');
  LblSyncMode.Text := Tr('NewTask.SyncMode', '同步模式');
  LblFileCategory.Text := Tr('LocalTask.FileCategoryLabel', '文件类型');
  LblBtnBrowseSource.Text := Tr('LocalTask.Browse', '浏览...');
  LblBtnBrowseTarget.Text := Tr('LocalTask.Browse', '浏览...');
  LblBtnCancel.Text := Tr('Common.Cancel', '取消');
  LblBtnCreate.Text := Tr('LocalTask.Create', '创建任务');
  
  // 同步模式
  ComboSyncMode.Items.Clear;
  ComboSyncMode.Items.Add(Tr('SyncMode.Manual', '手动'));
  ComboSyncMode.Items.Add(Tr('SyncMode.Realtime', '实时'));
  ComboSyncMode.ItemIndex := 0;
  LblSyncModeHint.Text := Tr('LocalTask.SyncModeHint', '手动：需手动触发 | 实时：文件变化自动同步');
  
  // 同步方向
  ComboSyncDirection.Items.Clear;
  ComboSyncDirection.Items.Add(Tr('LocalTask.DirectionOneWay', '单向备份 (源 → 目标)'));
  ComboSyncDirection.Items.Add(Tr('LocalTask.DirectionReverse', '单向反向 (目标 → 源)'));
  ComboSyncDirection.Items.Add(Tr('LocalTask.DirectionTwoWay', '双向同步 (相互同步)'));
  ComboSyncDirection.ItemIndex := 0;
  ComboSyncDirectionChange(nil); // 触发初始说明更新
  
  // 文件类型
  ComboFileCategory.Items.Clear;
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryCustom', '自定义'));
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryImages', '图片文件'));
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryMusic', '音乐文件'));
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryVideo', '视频文件'));
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryDocs', '文档文件'));
  ComboFileCategory.Items.Add(Tr('LocalTask.FileCategoryCode', '代码项目'));
  ComboFileCategory.ItemIndex := 0;
end;

procedure TNewLocalTaskForm.LoadTaskData(const AData: TLocalTaskData);
begin
  FTaskData := AData;
  FIsEdit := True;
  
  EditTaskName.Text := AData.TaskName;
  EditSourcePath.Text := AData.SourcePath;
  EditTargetPath.Text := AData.TargetPath;
  ComboSyncMode.ItemIndex := AData.SyncMode;
  ComboSyncDirection.ItemIndex := AData.SyncDirection;
  ComboFileCategory.ItemIndex := AData.FileCategory;
  ComboSyncDirectionChange(nil); // 更新说明

  EditFilterRules.Text := AData.FilterRules;
  ChkUseDefaultExcludes.IsChecked := AData.UseDefaultExcludes;
  ChkUseDefaultExcludesChange(nil); // 更新说明

  LblTitle.Text := Tr('LocalTask.TitleEdit', '编辑局域网同步任务');
  LblBtnCreate.Text := Tr('LocalTask.SaveChanges', '保存更改');
end;

procedure TNewLocalTaskForm.BtnBrowseSourceClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder(Tr('LocalTask.SelectSourceFolder', '选择源文件夹'));
  if SelectedPath <> '' then
    EditSourcePath.Text := SelectedPath;
end;

procedure TNewLocalTaskForm.BtnBrowseTargetClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder(Tr('LocalTask.SelectTargetFolder', '选择目标文件夹'));
  if SelectedPath <> '' then
    EditTargetPath.Text := SelectedPath;
end;

procedure TNewLocalTaskForm.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

function TNewLocalTaskForm.ValidateInput: Boolean;
var
  SrcPath, DstPath: string;
begin
  Result := False;
  
  if Trim(EditTaskName.Text) = '' then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('NewTask.EnterTaskName', '请输入任务名称'));
    EditTaskName.SetFocus;
    Exit;
  end;
  
  SrcPath := Trim(EditSourcePath.Text);
  DstPath := Trim(EditTargetPath.Text);
  
  if SrcPath = '' then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('NewTask.SelectSourcePath', '请选择源路径'));
    EditSourcePath.SetFocus;
    Exit;
  end;
  
  if DstPath = '' then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('NewTask.SelectTargetPath', '请选择目标路径'));
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 验证源路径存在
  if not System.IOUtils.TDirectory.Exists(SrcPath) then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('TaskManager.SourceNotExist', '源路径不存在'));
    EditSourcePath.SetFocus;
    Exit;
  end;
  
  // 验证目标路径存在或可创建
  if not System.IOUtils.TDirectory.Exists(DstPath) then
  begin
    // 尝试创建目标目录
    try
      System.IOUtils.TDirectory.CreateDirectory(DstPath);
    except
      on E: Exception do
      begin
        THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), TrFmt('TaskManager.CreateTargetFailed', '创建目标目录失败: %s', [E.Message]));
        EditTargetPath.SetFocus;
        Exit;
      end;
    end;
  end;
  
  // 验证路径不能相同或嵌套
  if SameText(SrcPath, DstPath) then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('TaskManager.SamePathError', '源路径和目标路径不能相同'));
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 检查路径嵌套
  if SrcPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(DstPath.ToLower)) or
     DstPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(SrcPath.ToLower)) then
  begin
    THbDialog.ShowInfo(Tr('NewTask.LocalTaskTitle', '新建局域网同步任务'), Tr('TaskManager.SamePathError', '源路径和目标路径不能相同'));
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  Result := True;
end;

procedure TNewLocalTaskForm.BtnCreateClick(Sender: TObject);
begin
  if ValidateInput then
  begin
    FTaskData.TaskName := EditTaskName.Text;
    FTaskData.SourcePath := EditSourcePath.Text;
    FTaskData.TargetPath := EditTargetPath.Text;
    FTaskData.SyncMode := ComboSyncMode.ItemIndex;
    FTaskData.SyncDirection := ComboSyncDirection.ItemIndex;
    FTaskData.FileCategory := ComboFileCategory.ItemIndex;
    FTaskData.Enabled := True;
    FTaskData.FilterRules := EditFilterRules.Text;
    FTaskData.UseDefaultExcludes := ChkUseDefaultExcludes.IsChecked;
    
    ModalResult := mrOk;
  end;
end;

end.
