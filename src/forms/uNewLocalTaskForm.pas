unit uNewLocalTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  uAppTheme, uFilterRulesForm;

type
  TLocalTaskData = record
    TaskName: string;
    SourcePath: string;
    TargetPath: string;
    SyncMode: Integer;      // 0=手动, 1=实时
    SyncDirection: Integer; // 0=单向备份, 1=单向反向, 2=双向同步
    FileCategory: Integer;  // 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=代码
    Enabled: Boolean;
    FilterRules: string;      // 用户自定义排除规则 (分号/换行分隔)
    UseDefaultExcludes: Boolean; // 是否启用出厂排除规则集 (默认 True)
  end;

  TNewLocalTaskForm = class(TForm)
    RectBackground: TRectangle;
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
  FMX.Platform, System.IOUtils, DeepBase.i18n;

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
begin
  // 同步模式说明
  LblSyncModeHint := TLabel.Create(Self);
  LblSyncModeHint.Parent := RectPanel;
  LblSyncModeHint.Position.X := ComboSyncMode.Position.X;
  LblSyncModeHint.Position.Y := ComboSyncMode.Position.Y + ComboSyncMode.Height + 2;
  LblSyncModeHint.Width := 350;
  LblSyncModeHint.Height := 16;
  LblSyncModeHint.StyledSettings := [];
  
  // 同步方向标签
  LblSyncDirection := TLabel.Create(Self);
  LblSyncDirection.Parent := RectPanel;
  LblSyncDirection.Position.X := LblSyncMode.Position.X;
  LblSyncDirection.Position.Y := LblSyncMode.Position.Y + 65;
  LblSyncDirection.Width := 80;
  LblSyncDirection.Height := 20;
  LblSyncDirection.Text := T('LocalTask.DirectionLabel');
  LblSyncDirection.StyledSettings := [];
  
  // 同步方向下拉框
  ComboSyncDirection := TComboBox.Create(Self);
  ComboSyncDirection.Parent := RectPanel;
  ComboSyncDirection.Position.X := ComboSyncMode.Position.X;
  ComboSyncDirection.Position.Y := ComboSyncMode.Position.Y + 65;
  ComboSyncDirection.Width := ComboSyncMode.Width;
  ComboSyncDirection.Height := 30;
  ComboSyncDirection.OnChange := ComboSyncDirectionChange;
  
  // 同步方向说明
  LblSyncDirectionHint := TLabel.Create(Self);
  LblSyncDirectionHint.Parent := RectPanel;
  LblSyncDirectionHint.Position.X := ComboSyncDirection.Position.X;
  LblSyncDirectionHint.Position.Y := ComboSyncDirection.Position.Y + ComboSyncDirection.Height + 2;
  LblSyncDirectionHint.Width := 350;
  LblSyncDirectionHint.Height := 16;
  LblSyncDirectionHint.StyledSettings := [];
  
  // 删除行为说明
  LblDeleteBehavior := TLabel.Create(Self);
  LblDeleteBehavior.Parent := RectPanel;
  LblDeleteBehavior.Position.X := ComboSyncDirection.Position.X;
  LblDeleteBehavior.Position.Y := LblSyncDirectionHint.Position.Y + 18;
  LblDeleteBehavior.Width := 350;
  LblDeleteBehavior.Height := 16;
  LblDeleteBehavior.StyledSettings := [];
  
  // 排除规则标签
  LblFilterRules := TLabel.Create(Self);
  LblFilterRules.Parent := RectPanel;
  LblFilterRules.Position.X := ComboSyncDirection.Position.X;
  LblFilterRules.Position.Y := LblDeleteBehavior.Position.Y + 20;
  LblFilterRules.Width := 80;
  LblFilterRules.Height := 20;
  LblFilterRules.Text := T('LocalTask.FilterRulesLabel');
  LblFilterRules.StyledSettings := [];

  // 排除规则输入框（展示当前规则；点击右侧按钮打开规则编辑器）
  EditFilterRules := TEdit.Create(Self);
  EditFilterRules.Parent := RectPanel;
  EditFilterRules.Position.X := ComboSyncDirection.Position.X;
  EditFilterRules.Position.Y := LblFilterRules.Position.Y + 24;
  EditFilterRules.Width := 290;
  EditFilterRules.Height := 30;
  EditFilterRules.TextPrompt := T('LocalTask.FilterRulesPrompt');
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
  LblBtnFilterRules.Text := T('LocalTask.FilterRulesEdit');
  LblBtnFilterRules.StyledSettings := [];
  LblBtnFilterRules.HitTest := False;

  // 排除规则说明（告知用户当前会排除什么）
  LblFilterRulesHint := TLabel.Create(Self);
  LblFilterRulesHint.Parent := RectPanel;
  LblFilterRulesHint.Position.X := ComboSyncDirection.Position.X;
  LblFilterRulesHint.Position.Y := EditFilterRules.Position.Y + EditFilterRules.Height + 2;
  LblFilterRulesHint.Width := 350;
  LblFilterRulesHint.Height := 16;
  LblFilterRulesHint.StyledSettings := [];

  // 出厂排除规则开关
  ChkUseDefaultExcludes := TCheckBox.Create(Self);
  ChkUseDefaultExcludes.Parent := RectPanel;
  ChkUseDefaultExcludes.Position.X := ComboSyncDirection.Position.X;
  ChkUseDefaultExcludes.Position.Y := LblFilterRulesHint.Position.Y + 18;
  ChkUseDefaultExcludes.Width := 120;
  ChkUseDefaultExcludes.Height := 22;
  ChkUseDefaultExcludes.Text := T('LocalTask.UseDefaultExcludes');
  ChkUseDefaultExcludes.IsChecked := True;
  ChkUseDefaultExcludes.OnChange := ChkUseDefaultExcludesChange;

  LblUseDefaultExcludesHint := TLabel.Create(Self);
  LblUseDefaultExcludesHint.Parent := RectPanel;
  LblUseDefaultExcludesHint.Position.X := ComboSyncDirection.Position.X;
  LblUseDefaultExcludesHint.Position.Y := ChkUseDefaultExcludes.Position.Y + 24;
  LblUseDefaultExcludesHint.Width := 350;
  LblUseDefaultExcludesHint.Height := 16;
  LblUseDefaultExcludesHint.StyledSettings := [];

  // 调整文件类型位置
  LblFileCategory.Position.Y := LblFileCategory.Position.Y + 165;
  ComboFileCategory.Position.Y := ComboFileCategory.Position.Y + 165;

  // 调整按钮区域位置
  LayoutButtons.Position.Y := LayoutButtons.Position.Y + 165;

  // 调整面板高度
  RectPanel.Height := RectPanel.Height + 165;
  LayoutContent.Height := LayoutContent.Height + 165;

  // 同步扩展内容后，宿主窗体也要跟着增高，否则底部边框会被裁掉。
  if ClientHeight < Round(LayoutContent.Height + 56) then
    ClientHeight := Round(LayoutContent.Height + 56);
end;

procedure TNewLocalTaskForm.ComboSyncDirectionChange(Sender: TObject);
begin
  case ComboSyncDirection.ItemIndex of
    0: begin
      LblSyncDirectionHint.Text := T('LocalTask.DirectionHintOneWay');
      LblDeleteBehavior.Text := T('LocalTask.DeleteBehaviorOneWay');
    end;
    1: begin
      LblSyncDirectionHint.Text := T('LocalTask.DirectionHintReverse');
      LblDeleteBehavior.Text := T('LocalTask.DeleteBehaviorReverse');
    end;
    2: begin
      LblSyncDirectionHint.Text := T('LocalTask.DirectionHintTwoWay');
      LblDeleteBehavior.Text := T('LocalTask.DeleteBehaviorTwoWay');
    end;
  end;
end;

function TNewLocalTaskForm.FilterSummary(const ARules: string): string;
begin
  if StringReplace(ARules, ';', '', [rfReplaceAll]).Trim() <> '' then
    Result := T('LocalTask.FilterRulesAppliedFmt') + ': ' + ARules
  else
    Result := T('LocalTask.FilterRulesAppliedEmpty');
end;

procedure TNewLocalTaskForm.BtnFilterRulesClick(Sender: TObject);
var
  Rules: string;
begin
  Rules := EditFilterRules.Text;
  if ShowFilterRulesDialog(Rules) then
  begin
    EditFilterRules.Text := Rules;
    LblFilterRulesHint.Text := LblFilterRulesHint.Text + #13#10 + T('LocalTask.FilterRulesRestartRequired');
  end;
end;

procedure TNewLocalTaskForm.ChkUseDefaultExcludesChange(Sender: TObject);
begin
  if Assigned(ChkUseDefaultExcludes) then
  begin
    if ChkUseDefaultExcludes.IsChecked and (LblUseDefaultExcludesHint <> nil) then
      LblUseDefaultExcludesHint.Text := T('LocalTask.UseDefaultExcludesHintOn')
    else if LblUseDefaultExcludesHint <> nil then
      LblUseDefaultExcludesHint.Text := T('LocalTask.UseDefaultExcludesHintOff');
    LblFilterRulesHint.Text := FilterSummary(EditFilterRules.Text);
  end;
end;

procedure TNewLocalTaskForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := $80000000;
  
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
  LblTitle.Text := T('LocalTask.TitleNew');
  LblTaskName.Text := T('NewTask.TaskName');
  LblSourcePath.Text := T('NewTask.SourcePath');
  LblTargetPath.Text := T('NewTask.TargetPath');
  LblSyncMode.Text := T('NewTask.SyncMode');
  LblFileCategory.Text := T('LocalTask.FileCategoryLabel');
  LblBtnBrowseSource.Text := T('LocalTask.Browse');
  LblBtnBrowseTarget.Text := T('LocalTask.Browse');
  LblBtnCancel.Text := T('Common.Cancel');
  LblBtnCreate.Text := T('LocalTask.Create');
  
  // 同步模式
  ComboSyncMode.Items.Clear;
  ComboSyncMode.Items.Add(T('SyncMode.Manual'));
  ComboSyncMode.Items.Add(T('SyncMode.Realtime'));
  ComboSyncMode.ItemIndex := 0;
  LblSyncModeHint.Text := T('LocalTask.SyncModeHint');
  
  // 同步方向
  ComboSyncDirection.Items.Clear;
  ComboSyncDirection.Items.Add(T('LocalTask.DirectionOneWay'));
  ComboSyncDirection.Items.Add(T('LocalTask.DirectionReverse'));
  ComboSyncDirection.Items.Add(T('LocalTask.DirectionTwoWay'));
  ComboSyncDirection.ItemIndex := 0;
  ComboSyncDirectionChange(nil); // 触发初始说明更新
  
  // 文件类型
  ComboFileCategory.Items.Clear;
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryCustom'));
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryImages'));
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryMusic'));
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryVideo'));
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryDocs'));
  ComboFileCategory.Items.Add(T('LocalTask.FileCategoryCode'));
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

  LblTitle.Text := T('LocalTask.TitleEdit');
  LblBtnCreate.Text := T('LocalTask.SaveChanges');
end;

procedure TNewLocalTaskForm.BtnBrowseSourceClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder(T('LocalTask.SelectSourceFolder'));
  if SelectedPath <> '' then
    EditSourcePath.Text := SelectedPath;
end;

procedure TNewLocalTaskForm.BtnBrowseTargetClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder(T('LocalTask.SelectTargetFolder'));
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
    ShowMessage(T('NewTask.EnterTaskName'));
    EditTaskName.SetFocus;
    Exit;
  end;
  
  SrcPath := Trim(EditSourcePath.Text);
  DstPath := Trim(EditTargetPath.Text);
  
  if SrcPath = '' then
  begin
    ShowMessage(T('NewTask.SelectSourcePath'));
    EditSourcePath.SetFocus;
    Exit;
  end;
  
  if DstPath = '' then
  begin
    ShowMessage(T('NewTask.SelectTargetPath'));
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 验证源路径存在
  if not System.IOUtils.TDirectory.Exists(SrcPath) then
  begin
    ShowMessage(T('TaskManager.SourceNotExist'));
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
        ShowMessage(TFmt('TaskManager.CreateTargetFailed', [E.Message]));
        EditTargetPath.SetFocus;
        Exit;
      end;
    end;
  end;
  
  // 验证路径不能相同或嵌套
  if SameText(SrcPath, DstPath) then
  begin
    ShowMessage(T('TaskManager.SamePathError'));
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 检查路径嵌套
  if SrcPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(DstPath.ToLower)) or
     DstPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(SrcPath.ToLower)) then
  begin
    ShowMessage(T('TaskManager.SamePathError'));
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
