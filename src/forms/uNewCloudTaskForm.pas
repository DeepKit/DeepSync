unit uNewCloudTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}
{$WARN SYMBOL_DEPRECATED OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Math,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  DeepBase.i18n, DeepBase.FMX.HB.Dialogs,
  uAppTheme, uCloudStorageInterface, uCloudStorageFactory, System.JSON,
  uPlatformUtils, uTaskContracts, uDeepSyncUnlock;

type
  TNewCloudTaskForm = class(TForm)
  private
    // Layouts
    RectBackground: TRectangle;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    // Labels / Inputs
    LblTitle: TLabel;
    LblTaskName: TLabel; EditTaskName: TEdit;
    LblStorageType: TLabel; ComboStorageType: TComboBox;
    LblLocalPath: TLabel; EditLocalPath: TEdit; BtnBrowseLocal: TButton;
    LblRemoteBucketOrDrive: TLabel; EditRemoteBucketOrDrive: TEdit;
    LblRemotePath: TLabel; EditRemotePath: TEdit; BtnBrowseRemote: TButton;
    LblDirection: TLabel; ComboDirection: TComboBox;
    LblConflictStrategy: TLabel; ComboConflictStrategy: TComboBox;
    // S3 专用字段
    LblS3AccessKey: TLabel; EditS3AccessKey: TEdit;
    LblS3SecretKey: TLabel; EditS3SecretKey: TEdit;
    LblS3Endpoint: TLabel; EditS3Endpoint: TEdit;
    LblS3Region: TLabel; EditS3Region: TEdit;
    // Buttons
    BtnCancel: TButton; BtnCreate: TButton; BtnTest: TButton;
    // Data
    FTaskData: TCloudTaskData;
    // 授权凭据占位（S3 不使用；保留字段以兼容 TCloudTaskData 回填）
    FAccessToken: string;
    FRefreshToken: string;
    FRemoteFolderId: string;
    FClientId: string;
    FTokenExpiresAt: TDateTime;
    FIsEdit: Boolean;
    // 上一次生效的存储类型下标：用户切换类型时据此丢弃上一家的 OAuth 结果
    FPreviousStorageIndex: Integer;
    // LoadTaskData 回填期间置 True：回填会以编程方式改 ComboStorageType.ItemIndex，
    // 而 FMX 的 TComboBox 改 ItemIndex 会触发 OnChange——不屏蔽就会把刚回填的
    // token 当成"用户切换了类型"而清空（编辑已授权任务时授权状态丢失）。
    FApplyingTaskData: Boolean;
    // True = 回填的任务存储类型在本表单无对应选项（不受支持的类型/未知）。保存时若用户
    // 没有显式另选类型，必须拒绝而不是静默降级成 S3（MASTER-006 §5.1）。
    FUnsupportedStorageLoaded: Boolean;
    // 本会话内最近一次完成授权的存储类型下标：用户切回它时提示需要重新授权（§5.6）
    FLastAuthorizedStorageIndex: Integer;
  private
    procedure ApplyTheme;
    procedure BuildUI;
    procedure OnBrowseLocalClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
    procedure OnCreateClick(Sender: TObject);
    procedure OnStorageTypeChange(Sender: TObject);
    procedure OnTestClick(Sender: TObject);
    procedure OnBrowseRemoteClick(Sender: TObject);
    procedure OnDirectionChange(Sender: TObject);
    function GetHasAuthorization: Boolean;
    /// <summary>
    /// 编辑已有任务且 Agent 侧确认已存有 S3 凭据时，密钥框允许留空（= 保持原密钥）。
    /// 新建任务或原本没有凭据时仍强制填写。
    /// </summary>
    function SecretFieldMayBeEmpty: Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    property TaskData: TCloudTaskData read FTaskData;
    property IsEdit: Boolean read FIsEdit;
    // 当前是否持有可用 access token。UI 可据此提示"已完成授权"，
    // 切换存储类型后它变 False——用户必须为新类型重新授权（C-5）。
    property HasAuthorization: Boolean read GetHasAuthorization;
    procedure LoadTaskData(const AData: TCloudTaskData);
  end;

implementation

{ TNewCloudTaskForm }

function TNewCloudTaskForm.SecretFieldMayBeEmpty: Boolean;
begin
  Result := FIsEdit and FTaskData.HasS3SecretKey and FTaskData.HasS3AccessKey;
end;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

constructor TNewCloudTaskForm.Create(AOwner: TComponent);
begin
  // 动态构建 UI，无 .fmx 资源，使用 CreateNew 避免资源加载异常
  inherited CreateNew(AOwner);
  // defaults
  FIsEdit := False;
  FPreviousStorageIndex := 0;
  FApplyingTaskData := False;
  FUnsupportedStorageLoaded := False;
  FLastAuthorizedStorageIndex := -1;
  FTaskData.Enabled := True;
  FTaskData.Direction := ctdUpload;
  FTaskData.StorageType := cstS3;
  // build UI dynamically
  BuildUI;
  ApplyTheme;
end;

procedure TNewCloudTaskForm.LoadTaskData(const AData: TCloudTaskData);
begin
  // 回填期间屏蔽"切换类型即清 OAuth"逻辑：见 FApplyingTaskData 注释
  FApplyingTaskData := True;
  try
    FTaskData := AData;
    FIsEdit := True;

    EditTaskName.Text := AData.TaskName;
    EditLocalPath.Text := AData.LocalPath;
    EditRemoteBucketOrDrive.Text := AData.RemoteBucketOrDrive;
    EditRemotePath.Text := AData.RemotePath;

    EditS3AccessKey.Text := AData.S3AccessKey;
    EditS3SecretKey.Text := AData.S3SecretKey;
    EditS3Endpoint.Text := AData.S3Endpoint;
    EditS3Region.Text := AData.S3Region;

    FRemoteFolderId := AData.RemoteFolderId;
    FClientId := AData.ClientId;
    FAccessToken := AData.AccessToken;
    FRefreshToken := AData.RefreshToken;
    FTokenExpiresAt := AData.TokenExpiresAt;

    if AData.StorageType = cstS3 then
      ComboStorageType.ItemIndex := 0
    else
    begin
      ComboStorageType.ItemIndex := 0;
      FUnsupportedStorageLoaded := True;
    end;

    case AData.Direction of
      ctdUpload: ComboDirection.ItemIndex := 0;
      ctdDownload: ComboDirection.ItemIndex := 1;
    else
      ComboDirection.ItemIndex := 2;
    end;

    case AData.ConflictStrategy of
      ccsLocalPriority: ComboConflictStrategy.ItemIndex := 0;
      ccsRemotePriority: ComboConflictStrategy.ItemIndex := 1;
      ccsNewerWins: ComboConflictStrategy.ItemIndex := 2;
      ccsSkip: ComboConflictStrategy.ItemIndex := 3;
      ccsManual: ComboConflictStrategy.ItemIndex := 4;
    else
      ComboConflictStrategy.ItemIndex := 2;
    end;

    LblTitle.Text := Tr('CloudTask.TitleEdit', 'Edit Cloud Sync Task');
    BtnCreate.Text := Tr('CloudTask.SaveChanges', 'Save Changes');
  finally
    FApplyingTaskData := False;
  end;

  OnStorageTypeChange(nil);
  OnDirectionChange(nil);
end;

procedure TNewCloudTaskForm.ApplyTheme;
begin
  // 背景遮罩与卡片样式（与其它表单一致风格）
  RectBackground.Fill.Color := TAppTheme.Overlay;
  RectPanel.Fill.Color := TAppTheme.BgCard;
  RectPanel.XRadius := TAppTheme.CardRadius;
  RectPanel.YRadius := TAppTheme.CardRadius;
  ShadowEffect.Distance := 4;
  ShadowEffect.Softness := 0.4;
  ShadowEffect.Opacity := 0.15;

  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 20;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
end;

function CreateLabel(AOwner: TComponent; AParent: TFmxObject; const S: string; AX, AY: Single): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AParent;
  Result.Position.X := AX;
  Result.Position.Y := AY;
  Result.Text := S;
  Result.StyledSettings := [];
end;

function CreateEdit(AOwner: TComponent; AParent: TFmxObject;
  const AName: string; AX, AY, AWidth: Single): TEdit;
begin
  Result := TEdit.Create(AOwner);
  Result.Parent := AParent;
  Result.Name := AName;
  Result.Position.X := AX;
  Result.Position.Y := AY;
  Result.Width := AWidth;
  Result.Height := 30;
end;

function CreateCombo(AOwner: TComponent; AParent: TFmxObject;
  const AName: string; AX, AY, AWidth: Single): TComboBox;
begin
  Result := TComboBox.Create(AOwner);
  Result.Parent := AParent;
  Result.Name := AName;
  Result.Position.X := AX;
  Result.Position.Y := AY;
  Result.Width := AWidth;
  Result.Height := 30;
end;

procedure TNewCloudTaskForm.BuildUI;
var
  Y, H, Sp, Rw: Single;
begin
  // base containers
  RectBackground := TRectangle.Create(Self);
  RectBackground.Parent := Self;
  RectBackground.Align := TAlignLayout.Contents;
  RectBackground.Fill.Color := TAppTheme.Overlay;

  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := Self;
  RectPanel.Position.X := 120;
  RectPanel.Position.Y := 40;
  RectPanel.Width := 560;
  // 低分屏自适应（MASTER-006 §5.3）：固定 620 在 768 高的屏上会顶出窗外。
  // 面板内容按 620 设计，这里只做上界裁剪；底部按钮锚在面板底缘，
  // 因此裁剪后仍然可达（字段区超出部分由窗体自身裁剪）。
  RectPanel.Height := Min(620, Max(420, Self.Height - 100));
  ShadowEffect := TShadowEffect.Create(Self);
  ShadowEffect.Parent := RectPanel;

  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := RectPanel;
  LblTitle.Position.X := 24;
  LblTitle.Position.Y := 16;
  LblTitle.Text := Tr('CloudTask.TitleNew', 'New Cloud Sync Task');
  LblTitle.StyledSettings := [];

  // dynamic inputs
  Y := 56; H := 30; Sp := 10; Rw := 440;
  LblTaskName := CreateLabel(Self, RectPanel, Tr('CloudTask.TaskName', 'Task Name'), 24, Y);
  Y := Y + 22;
  EditTaskName := CreateEdit(Self, RectPanel, 'EditTaskName', 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblStorageType := CreateLabel(Self, RectPanel, Tr('CloudTask.Provider', 'Cloud storage type'), 24, Y);
  Y := Y + 22;
  ComboStorageType := CreateCombo(Self, RectPanel, 'ComboStorageType', 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderS3Compatible', 'S3 / OSS / COS'));
  ComboStorageType.ItemIndex := 0;
  ComboStorageType.OnChange := OnStorageTypeChange;

  LblLocalPath := CreateLabel(Self, RectPanel, Tr('CloudTask.LocalPath', 'Local path'), 24, Y);
  Y := Y + 22;
  EditLocalPath := CreateEdit(Self, RectPanel, 'EditLocalPath', 24, Y, Rw - 100);
  BtnBrowseLocal := TButton.Create(Self);
  BtnBrowseLocal.Name := 'BtnBrowseLocal';
  BtnBrowseLocal.Parent := RectPanel;
  BtnBrowseLocal.Text := Tr('Common.Browse', 'Browse...');
  BtnBrowseLocal.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseLocal.Position.Y := Y;
  BtnBrowseLocal.Width := 88;
  BtnBrowseLocal.OnClick := OnBrowseLocalClick;
  Y := Y + H + Sp + 6;

  LblRemoteBucketOrDrive := CreateLabel(Self, RectPanel, Tr('CloudTask.RemoteBucketOrDrive', 'Bucket / DriveId'), 24, Y);
  Y := Y + 22;
  EditRemoteBucketOrDrive := CreateEdit(Self, RectPanel, 'EditRemoteBucketOrDrive', 24, Y, Rw);
  EditRemoteBucketOrDrive.TextPrompt := '';
  Y := Y + H + Sp + 6;


  // S3 专用字段
  LblS3AccessKey := CreateLabel(Self, RectPanel, Tr('CloudTask.AccessKey', 'AccessKey ID'), 24, Y);
  Y := Y + 22;
  EditS3AccessKey := CreateEdit(Self, RectPanel, 'EditS3AccessKey', 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblS3SecretKey := CreateLabel(Self, RectPanel, Tr('CloudTask.SecretKey', 'SecretAccessKey'), 24, Y);
  Y := Y + 22;
  EditS3SecretKey := CreateEdit(Self, RectPanel, 'EditS3SecretKey', 24, Y, Rw);
  EditS3SecretKey.Password := True;
  Y := Y + H + Sp + 6;

  LblS3Endpoint := CreateLabel(Self, RectPanel, 'Endpoint', 24, Y);
  Y := Y + 22;
  EditS3Endpoint := CreateEdit(Self, RectPanel, 'EditS3Endpoint', 24, Y, Rw);
  EditS3Endpoint.TextPrompt := 's3.us-east-1.amazonaws.com';
  Y := Y + H + Sp + 6;

  LblS3Region := CreateLabel(Self, RectPanel, 'Region', 24, Y);
  Y := Y + 22;
  EditS3Region := CreateEdit(Self, RectPanel, 'EditS3Region', 24, Y, Rw);
  EditS3Region.Text := 'us-east-1';
  Y := Y + H + Sp + 6;

  LblRemotePath := CreateLabel(Self, RectPanel, Tr('CloudTask.RemotePath', 'Remote path/prefix'), 24, Y);
  Y := Y + 22;
  EditRemotePath := CreateEdit(Self, RectPanel, 'EditRemotePath', 24, Y, Rw - 100);
  EditRemotePath.TextPrompt := Tr('CloudTask.RemotePathHint', 'Leave empty to sync entire bucket');
  BtnBrowseRemote := TButton.Create(Self);
  BtnBrowseRemote.Name := 'BtnBrowseRemote';
  BtnBrowseRemote.Parent := RectPanel;
  BtnBrowseRemote.Text := Tr('CloudTask.BrowseRemote', 'Browse Remote');
  BtnBrowseRemote.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseRemote.Position.Y := Y;
  BtnBrowseRemote.Width := 88;
  BtnBrowseRemote.OnClick := OnBrowseRemoteClick;
  Y := Y + H + Sp + 6;

  LblDirection := CreateLabel(Self, RectPanel, Tr('CloudTask.SyncDirection', 'Sync direction'), 24, Y);
  Y := Y + 22;
  ComboDirection := CreateCombo(Self, RectPanel, 'ComboDirection', 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboDirection.Items.Add(Tr('CloudTask.DirectionUpload', 'Upload to cloud'));
  ComboDirection.Items.Add(Tr('CloudTask.DirectionDownload', 'Download from cloud'));
  ComboDirection.Items.Add(Tr('CloudTask.DirectionBidirectional', 'Bidirectional sync'));
  ComboDirection.ItemIndex := 0;
  ComboDirection.OnChange := OnDirectionChange;

  // 冲突策略（仅双向同步时显示）
  LblConflictStrategy := CreateLabel(Self, RectPanel, Tr('CloudTask.ConflictStrategy', 'Conflict Strategy'), 24, Y);
  Y := Y + 22;
  ComboConflictStrategy := CreateCombo(Self, RectPanel, 'ComboConflictStrategy', 24, Y, Rw);
  ComboConflictStrategy.Items.Add(Tr('CloudTask.ConflictLocalPriority', 'Local Priority'));
  ComboConflictStrategy.Items.Add(Tr('CloudTask.ConflictRemotePriority', 'Remote Priority'));
  ComboConflictStrategy.Items.Add(Tr('CloudTask.ConflictNewerWins', 'Newer Wins'));
  ComboConflictStrategy.Items.Add(Tr('CloudTask.ConflictSkip', 'Skip'));
  ComboConflictStrategy.Items.Add(Tr('CloudTask.ConflictManual', 'Manual Selection'));
  ComboConflictStrategy.ItemIndex := 2;  // 默认较新优先
  // 初始隐藏（只有双向同步时显示）
  LblConflictStrategy.Visible := False;
  ComboConflictStrategy.Visible := False;

  // Buttons bottom-right
  BtnCancel := TButton.Create(Self);
  BtnCancel.Name := 'BtnCancel';
  BtnCancel.Parent := RectPanel;
  BtnCancel.Text := Tr('Common.Cancel', 'Cancel');
  BtnCancel.Position.X := RectPanel.Width - 200;
  BtnCancel.Position.Y := RectPanel.Height - 54;
  BtnCancel.Width := 80;
  BtnCancel.OnClick := OnCancelClick;

  BtnCreate := TButton.Create(Self);
  BtnCreate.Name := 'BtnCreate';
  BtnCreate.Parent := RectPanel;
  BtnCreate.Text := Tr('CloudTask.Create', 'Create Task');
  BtnCreate.Position.X := RectPanel.Width - 110;
  BtnCreate.Position.Y := RectPanel.Height - 54;
  BtnCreate.Width := 80;
  BtnCreate.OnClick := OnCreateClick;

  BtnTest := TButton.Create(Self);
  BtnTest.Name := 'BtnTest';
  BtnTest.Parent := RectPanel;
  BtnTest.Text := Tr('CloudTask.TestConnection', 'Test connection');
  BtnTest.Position.X := RectPanel.Width - 300;
  BtnTest.Position.Y := RectPanel.Height - 54;
  BtnTest.Width := 100;
  BtnTest.OnClick := OnTestClick;

  // 初始化显示状态
  OnStorageTypeChange(nil);
end;

procedure TNewCloudTaskForm.OnBrowseLocalClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := Tr('CloudTask.SelectLocalFolderDialogTitle', 'Select any local file in the target folder');
    if Dlg.Execute then
      EditLocalPath.Text := ExtractFilePath(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TNewCloudTaskForm.OnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TNewCloudTaskForm.OnCreateClick(Sender: TObject);
var
  ValidationError: string;
begin
  // 表单已从主界面接入，保存前必须校验：空名称/空路径/缺凭据的任务进库后只会
  // 在同步时报错，用户拿不到任何可操作的反馈（C-8）。
  ValidationError := '';
  // §5.1：回填的任务存储类型本表单不支持（已裁剪的消费云类型等）。若用户没有显式另选类型，
  // 保存就会把任务静默改写成 S3 —— 明确拒绝，不静默降级。
  if FUnsupportedStorageLoaded and (ComboStorageType.ItemIndex = 0) then
  begin
    THbDialog.ShowInfo(Tr('CloudTask.TitleEdit', 'Edit Cloud Sync Task'),
      Tr('CloudTask.UnsupportedStorageTypeEdit',
        '该任务的存储类型暂不支持在界面编辑。请先选择一种受支持的存储类型，或删除后重新创建。'));
    Exit;
  end;

  if Trim(EditTaskName.Text) = '' then
    ValidationError := Tr('CloudTask.ValidationTaskName', '请填写任务名称')
  else if Trim(EditLocalPath.Text) = '' then
    ValidationError := Tr('CloudTask.ValidationLocalPath', '请选择本地目录')
  else
    // WO-002 R2 返工：编辑已有任务时，密钥框留空表示"保持原密钥"。
    // IPC/快照不再回传明文，所以回填时框里本来就是空的；若仍按"必填"校验，
    // 用户只改路径就会被拦下，或者被迫重填导致密钥被覆盖。
    if not SecretFieldMayBeEmpty then
      if (Trim(EditS3AccessKey.Text) = '') or (Trim(EditS3SecretKey.Text) = '') then
        ValidationError := Tr('CloudTask.ValidationS3Keys', '请填写 S3 的 AccessKey 与 SecretKey');

  if ValidationError <> '' then
  begin
    THbDialog.ShowInfo(Tr('CloudTask.TitleNew', 'New Cloud Sync Task'), ValidationError);
    Exit;  // 不置 ModalResult：对话框保持打开，用户改完就能直接保存
  end;

  // 填充 TaskData（不落库，交由调用方处理）
  FTaskData.TaskName := Trim(EditTaskName.Text);
  FTaskData.StorageType := cstS3;
  FTaskData.LocalPath := Trim(EditLocalPath.Text);
  FTaskData.RemoteBucketOrDrive := Trim(EditRemoteBucketOrDrive.Text);
  FTaskData.RemotePath := NormalizeCloudPath(Trim(EditRemotePath.Text));
  FTaskData.RemoteFolderId := FRemoteFolderId;
  case ComboDirection.ItemIndex of
    0: FTaskData.Direction := ctdUpload;
    1: FTaskData.Direction := ctdDownload;
  else FTaskData.Direction := ctdTwoWay;
  end;
  FTaskData.Enabled := True;
  // Auth fields (data contract retained for task data compatibility)
  FTaskData.ClientId := FClientId;
  FTaskData.AccessToken := FAccessToken;
  FTaskData.RefreshToken := FRefreshToken;
  FTaskData.TokenExpiresAt := FTokenExpiresAt;
  // Auth fields (S3)
  FTaskData.S3AccessKey := Trim(EditS3AccessKey.Text);
  FTaskData.S3SecretKey := Trim(EditS3SecretKey.Text);
  FTaskData.S3Endpoint := Trim(EditS3Endpoint.Text);
  FTaskData.S3Region := Trim(EditS3Region.Text);
  if FTaskData.S3Region = '' then FTaskData.S3Region := 'us-east-1';
  // Conflict strategy
  case ComboConflictStrategy.ItemIndex of
    0: FTaskData.ConflictStrategy := ccsLocalPriority;
    1: FTaskData.ConflictStrategy := ccsRemotePriority;
    2: FTaskData.ConflictStrategy := ccsNewerWins;
    3: FTaskData.ConflictStrategy := ccsSkip;
    4: FTaskData.ConflictStrategy := ccsManual;
  else FTaskData.ConflictStrategy := ccsNewerWins;
  end;
  ModalResult := mrOk;
end;

procedure TNewCloudTaskForm.OnDirectionChange(Sender: TObject);
var
  IsTwoWay: Boolean;
begin
  IsTwoWay := (ComboDirection.ItemIndex = 2);  // 双向同步
  if Assigned(LblConflictStrategy) then
    LblConflictStrategy.Visible := IsTwoWay;
  if Assigned(ComboConflictStrategy) then
    ComboConflictStrategy.Visible := IsTwoWay;
end;

function TNewCloudTaskForm.GetHasAuthorization: Boolean;
begin
  Result := FAccessToken <> '';
end;

procedure TNewCloudTaskForm.OnStorageTypeChange(Sender: TObject);
begin
  // v2.0: S3 兼容存储为唯一云后端。保留方法以维持 ComboStorageType.OnChange 绑定。
  LblRemoteBucketOrDrive.Text := Tr('CloudTask.Bucket', 'Bucket');
  if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := Tr('CloudTask.AccessKey', 'AccessKey ID');
  if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := Tr('CloudTask.SecretKey', 'SecretAccessKey');
end;

procedure TNewCloudTaskForm.OnTestClick(Sender: TObject);
var
  Json: TJSONObject;
  Storage: ICloudStorage;
  ResultMsg: string;
  R: TCloudResult;
begin
  if not DeepSyncUnlock.HasFeature(dfS3Sync) then
  begin
    THbDialog.ShowInfo(Tr('CloudTask.TestConnection', 'Test Connection'),
      Tr('Upgrade.FeatureUnavailable',
        'This feature requires a Professional or Enterprise edition'));
    Exit;
  end;
  Json := TJSONObject.Create;
  try
    try
      Json.AddPair('type', 's3');
      Json.AddPair('accessKey', Trim(EditS3AccessKey.Text));
      Json.AddPair('secretKey', Trim(EditS3SecretKey.Text));
      Json.AddPair('region', Trim(EditS3Region.Text));
      Json.AddPair('endpoint', Trim(EditS3Endpoint.Text));
      Storage := TCloudStorageFactory.CreateFromJSON(Json.ToJSON);
      R := Storage.TestConnection;
      if R.Success then
        ResultMsg := Tr('CloudTask.TestConnectionSuccess', 'Connection successful')
      else
        ResultMsg := Format(Tr('CloudTask.TestConnectionFailedFmt', 'Connection failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]);
      THbDialog.ShowInfo(Tr('CloudTask.TestConnection', 'Test Connection'), ResultMsg);
    except
      on E: Exception do
        THbDialog.ShowInfo(Tr('CloudTask.TestConnection', 'Test Connection'),
          Format(Tr('CloudTask.TestExceptionFmt', 'Test exception: %s'), [E.Message]));
    end;
  finally
    Json.Free;
  end;
end;

procedure TNewCloudTaskForm.OnBrowseRemoteClick(Sender: TObject);
begin
  THbDialog.ShowInfo(Tr('CloudTask.TitleNew', 'New Cloud Sync Task'),
    TrFmt('CloudTask.RemoteBrowseNotImplementedFmt',
      'Remote browsing for %s is not implemented yet. Enter the bucket / folder ID manually.',
      [Tr('CloudTask.ProviderS3Compatible', 'S3 / OSS / COS')]));
end;

end.
