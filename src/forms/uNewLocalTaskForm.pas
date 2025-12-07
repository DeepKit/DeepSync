unit uNewLocalTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  uAppTheme;

type
  TLocalTaskData = record
    TaskName: string;
    SourcePath: string;
    TargetPath: string;
    SyncMode: Integer;      // 0=手动, 1=实时
    FileCategory: Integer;  // 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=代码
    Enabled: Boolean;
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
    LblFileCategory: TLabel;
    ComboFileCategory: TComboBox;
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
    procedure ApplyTheme;
    procedure InitializeUI;
    function ValidateInput: Boolean;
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
  FMX.Platform, System.IOUtils;

procedure TNewLocalTaskForm.FormCreate(Sender: TObject);
begin
  FIsEdit := False;
  FTaskData.Enabled := True;
  ApplyTheme;
  InitializeUI;
end;

procedure TNewLocalTaskForm.ApplyTheme;
begin
  // 背景遮罩
  RectBackground.Fill.Color := $80000000;
  
  // 面板
  RectPanel.Fill.Color := TAppTheme.BgCard;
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
  LblTitle.Text := '🏠 新建局域网同步任务';
  LblTaskName.Text := '任务名称';
  LblSourcePath.Text := '源路径';
  LblTargetPath.Text := '目标路径';
  LblSyncMode.Text := '同步模式';
  LblFileCategory.Text := '文件类型';
  LblBtnBrowseSource.Text := '浏览...';
  LblBtnBrowseTarget.Text := '浏览...';
  LblBtnCancel.Text := '取消';
  LblBtnCreate.Text := '创建任务';
  
  // 同步模式
  ComboSyncMode.Items.Clear;
  ComboSyncMode.Items.Add('手动同步');
  ComboSyncMode.Items.Add('实时同步');
  ComboSyncMode.ItemIndex := 0;
  
  // 文件类型
  ComboFileCategory.Items.Clear;
  ComboFileCategory.Items.Add('自定义');
  ComboFileCategory.Items.Add('图片文件');
  ComboFileCategory.Items.Add('音乐文件');
  ComboFileCategory.Items.Add('视频文件');
  ComboFileCategory.Items.Add('文档文件');
  ComboFileCategory.Items.Add('代码项目');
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
  ComboFileCategory.ItemIndex := AData.FileCategory;
  
  LblTitle.Text := '🏠 编辑局域网同步任务';
  LblBtnCreate.Text := '保存更改';
end;

procedure TNewLocalTaskForm.BtnBrowseSourceClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder('选择源文件夹');
  if SelectedPath <> '' then
    EditSourcePath.Text := SelectedPath;
end;

procedure TNewLocalTaskForm.BtnBrowseTargetClick(Sender: TObject);
var
  SelectedPath: string;
begin
  SelectedPath := BrowseForFolder('选择目标文件夹');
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
    ShowMessage('请输入任务名称');
    EditTaskName.SetFocus;
    Exit;
  end;
  
  SrcPath := Trim(EditSourcePath.Text);
  DstPath := Trim(EditTargetPath.Text);
  
  if SrcPath = '' then
  begin
    ShowMessage('请选择源路径');
    EditSourcePath.SetFocus;
    Exit;
  end;
  
  if DstPath = '' then
  begin
    ShowMessage('请选择目标路径');
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 验证源路径存在
  if not System.IOUtils.TDirectory.Exists(SrcPath) then
  begin
    ShowMessage('源路径不存在，请选择有效的文件夹');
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
        ShowMessage('目标路径无法创建: ' + E.Message);
        EditTargetPath.SetFocus;
        Exit;
      end;
    end;
  end;
  
  // 验证路径不能相同或嵌套
  if SameText(SrcPath, DstPath) then
  begin
    ShowMessage('源路径和目标路径不能相同');
    EditTargetPath.SetFocus;
    Exit;
  end;
  
  // 检查路径嵌套
  if SrcPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(DstPath.ToLower)) or
     DstPath.ToLower.StartsWith(IncludeTrailingPathDelimiter(SrcPath.ToLower)) then
  begin
    ShowMessage('源路径和目标路径不能相互包含');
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
    FTaskData.FileCategory := ComboFileCategory.ItemIndex;
    FTaskData.Enabled := True;
    
    ModalResult := mrOk;
  end;
end;

end.
