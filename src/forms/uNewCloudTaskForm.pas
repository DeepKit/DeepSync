unit uNewCloudTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}
{$WARN SYMBOL_DEPRECATED OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  DeepBase.i18n,
  uAppTheme, uCloudStorageInterface, uCloudStorageFactory, System.JSON,
  uOAuthPKCE, uAliyunDriveClient, uOneDriveClient, uBaiduPanClient,
  uGoogleDriveClient, uCloudPathBrowserForm, uPlatformUtils;

type
  TCloudTaskDirection = (ctdUpload, ctdDownload, ctdTwoWay);
  
  /// <summary>双向同步冲突策略</summary>
  TCloudConflictStrategy = (
    ccsLocalPriority,    // 本地优先：冲突时保留本地文件
    ccsRemotePriority,   // 远程优先：冲突时保留远程文件
    ccsNewerWins,        // 新版本优先：保留修改时间较新的文件
    ccsSkip,             // 跳过：不处理冲突文件
    ccsManual            // 手动选择：弹窗让用户选择
  );

  TCloudTaskData = record
    TaskName: string;
    StorageType: TCloudStorageType; // cstS3 / cstAliyunDrive 先期支持两类
    LocalPath: string;
    RemoteBucketOrDrive: string;    // S3: Bucket；AliyunDrive: DriveId
    RemotePath: string;             // 远程路径/前缀
    RemoteFolderId: string;         // AliyunDrive: file_id of remote folder
    Direction: TCloudTaskDirection;
    ConflictStrategy: TCloudConflictStrategy;  // 双向同步冲突策略
    Enabled: Boolean;
    // Authentication (AliyunDrive)
    DomainId: string;
    ClientId: string;
    AccessToken: string;
    RefreshToken: string;
    TokenExpiresAt: TDateTime;
    // Authentication (S3)
    S3AccessKey: string;
    S3SecretKey: string;
    S3Endpoint: string;
    S3Region: string;
    // Authentication (OneDrive)
    OneDriveClientId: string;
    OneDriveRedirectUri: string;
    // Authentication (Google Drive)
    GoogleDriveClientSecret: string;
    GoogleDriveRedirectUri: string;
    // Authentication (BaiduPan)
    BaiduPanAppKey: string;
    BaiduPanSecretKey: string;
    BaiduPanRemotePath: string;
  end;

  TNewCloudTaskForm = class(TForm)
  private
    // Layouts
    RectBackground: TRectangle;
    RectPanel: TRectangle;
    ShadowEffect: TShadowEffect;
    LayoutContent: TLayout;
    LayoutButtons: TLayout;
    // Labels / Inputs
    LblTitle: TLabel;
    LblTaskName: TLabel; EditTaskName: TEdit;
    LblStorageType: TLabel; ComboStorageType: TComboBox;
    LblLocalPath: TLabel; EditLocalPath: TEdit; BtnBrowseLocal: TButton;
    LblRemoteBucketOrDrive: TLabel; EditRemoteBucketOrDrive: TEdit;
    LblDomainId: TLabel; EditDomainId: TEdit;
    LblRemotePath: TLabel; EditRemotePath: TEdit; BtnBrowseRemote: TButton;
    LblDirection: TLabel; ComboDirection: TComboBox;
    LblConflictStrategy: TLabel; ComboConflictStrategy: TComboBox;
    // S3 专用字段
    LblS3AccessKey: TLabel; EditS3AccessKey: TEdit;
    LblS3SecretKey: TLabel; EditS3SecretKey: TEdit;
    LblS3Endpoint: TLabel; EditS3Endpoint: TEdit;
    LblS3Region: TLabel; EditS3Region: TEdit;
    // Buttons
    BtnCancel: TButton; BtnCreate: TButton; BtnTest: TButton; BtnAuthorize: TButton; BtnPasteCode: TButton;
    // Data
    FTaskData: TCloudTaskData;
    // OAuth (AliyunDrive)
    FCodeVerifier: string;
    FAuthState: string;
    FAccessToken: string;
    FRefreshToken: string;
    FRemoteFolderId: string;
    FClientId: string;
    FTokenExpiresAt: TDateTime;
    FIsEdit: Boolean;
  private
    procedure ApplyTheme;
    procedure BuildUI;
    procedure OnBrowseLocalClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
    procedure OnCreateClick(Sender: TObject);
    procedure OnStorageTypeChange(Sender: TObject);
    procedure OnTestClick(Sender: TObject);
    procedure OnAuthorizeClick(Sender: TObject);
    procedure OnPasteCodeClick(Sender: TObject);
    procedure OnBrowseRemoteClick(Sender: TObject);
    procedure OnDirectionChange(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    property TaskData: TCloudTaskData read FTaskData;
    property IsEdit: Boolean read FIsEdit;
    procedure LoadTaskData(const AData: TCloudTaskData);
  end;

implementation

{ TNewCloudTaskForm }

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

constructor TNewCloudTaskForm.Create(AOwner: TComponent);
begin
  // 动态构建 UI，无 .fmx 资源，使用 CreateNew 避免资源加载异常
  inherited CreateNew(AOwner);
  // defaults
  FIsEdit := False;
  FTaskData.Enabled := True;
  FTaskData.Direction := ctdUpload;
  FTaskData.StorageType := cstS3;
  // build UI dynamically
  BuildUI;
  ApplyTheme;
end;

procedure TNewCloudTaskForm.LoadTaskData(const AData: TCloudTaskData);
begin
  FTaskData := AData;
  FIsEdit := True;

  EditTaskName.Text := AData.TaskName;
  EditLocalPath.Text := AData.LocalPath;
  EditRemoteBucketOrDrive.Text := AData.RemoteBucketOrDrive;
  EditRemotePath.Text := AData.RemotePath;
  EditDomainId.Text := AData.DomainId;

  EditS3AccessKey.Text := AData.S3AccessKey;
  EditS3SecretKey.Text := AData.S3SecretKey;
  EditS3Endpoint.Text := AData.S3Endpoint;
  EditS3Region.Text := AData.S3Region;

  FRemoteFolderId := AData.RemoteFolderId;
  FClientId := AData.ClientId;
  FAccessToken := AData.AccessToken;
  FRefreshToken := AData.RefreshToken;
  FTokenExpiresAt := AData.TokenExpiresAt;

  case AData.StorageType of
    cstS3: ComboStorageType.ItemIndex := 0;
    cstAliyunDrive: ComboStorageType.ItemIndex := 1;
    cstOneDrive: ComboStorageType.ItemIndex := 2;
    cstBaiduPan: ComboStorageType.ItemIndex := 3;
    cstGoogleDrive: ComboStorageType.ItemIndex := 4;
  else
    ComboStorageType.ItemIndex := 0;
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

  // OneDrive 回填
  if AData.OneDriveClientId <> '' then
    FClientId := AData.OneDriveClientId;

  if AData.StorageType = cstGoogleDrive then
  begin
    EditS3AccessKey.Text := AData.ClientId;
    EditS3SecretKey.Text := AData.GoogleDriveClientSecret;
  end;

  // 百度网盘回填（复用 S3 的 AppKey/SecretKey 输入框）
  if AData.StorageType = cstBaiduPan then
  begin
    EditS3AccessKey.Text := AData.BaiduPanAppKey;
    EditS3SecretKey.Text := AData.BaiduPanSecretKey;
    if AData.BaiduPanRemotePath <> '' then
      EditRemoteBucketOrDrive.Text := AData.BaiduPanRemotePath;
  end;

  LblTitle.Text := Tr('CloudTask.TitleEdit', 'Edit Cloud Sync Task');
  BtnCreate.Text := Tr('CloudTask.SaveChanges', 'Save Changes');

  OnStorageTypeChange(nil);
  OnDirectionChange(nil);
end;

procedure TNewCloudTaskForm.ApplyTheme;
begin
  // 背景遮罩与卡片样式（与其它表单一致风格）
  RectBackground.Fill.Color := $80000000;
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

function CreateEdit(AOwner: TComponent; AParent: TFmxObject; AX, AY, AWidth: Single): TEdit;
begin
  Result := TEdit.Create(AOwner);
  Result.Parent := AParent;
  Result.Position.X := AX;
  Result.Position.Y := AY;
  Result.Width := AWidth;
  Result.Height := 30;
end;

function CreateCombo(AOwner: TComponent; AParent: TFmxObject; AX, AY, AWidth: Single): TComboBox;
begin
  Result := TComboBox.Create(AOwner);
  Result.Parent := AParent;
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
  RectBackground.Fill.Color := $80000000;

  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := Self;
  RectPanel.Position.X := 120;
  RectPanel.Position.Y := 40;
  RectPanel.Width := 560;
  RectPanel.Height := 620;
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
  EditTaskName := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblStorageType := CreateLabel(Self, RectPanel, Tr('CloudTask.Provider', 'Cloud storage type'), 24, Y);
  Y := Y + 22;
  ComboStorageType := CreateCombo(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderS3Compatible', 'S3 / OSS / COS'));
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderAliyunDrive', 'Aliyun Drive'));
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderOneDrive', 'OneDrive'));
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderBaiduPan', 'Baidu Netdisk'));
  ComboStorageType.Items.Add(Tr('CloudTask.ProviderGoogleDrive', 'Google Drive'));
  ComboStorageType.ItemIndex := 0;
  ComboStorageType.OnChange := OnStorageTypeChange;

  LblLocalPath := CreateLabel(Self, RectPanel, Tr('CloudTask.LocalPath', 'Local path'), 24, Y);
  Y := Y + 22;
  EditLocalPath := CreateEdit(Self, RectPanel, 24, Y, Rw - 100);
  BtnBrowseLocal := TButton.Create(Self);
  BtnBrowseLocal.Parent := RectPanel;
  BtnBrowseLocal.Text := Tr('Common.Browse', 'Browse...');
  BtnBrowseLocal.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseLocal.Position.Y := Y;
  BtnBrowseLocal.Width := 88;
  BtnBrowseLocal.OnClick := OnBrowseLocalClick;
  Y := Y + H + Sp + 6;

  LblRemoteBucketOrDrive := CreateLabel(Self, RectPanel, Tr('CloudTask.RemoteBucketOrDrive', 'Bucket / DriveId'), 24, Y);
  Y := Y + 22;
  EditRemoteBucketOrDrive := CreateEdit(Self, RectPanel, 24, Y, Rw);
  EditRemoteBucketOrDrive.TextPrompt := '';
  Y := Y + H + Sp + 6;

  // AliyunDrive 专用：DomainId
  LblDomainId := CreateLabel(Self, RectPanel, Tr('CloudTask.AliyunDomainId', 'Aliyun DomainId'), 24, Y);
  Y := Y + 22;
  EditDomainId := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  // S3 专用字段
  LblS3AccessKey := CreateLabel(Self, RectPanel, Tr('CloudTask.AccessKey', 'AccessKey ID'), 24, Y);
  Y := Y + 22;
  EditS3AccessKey := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblS3SecretKey := CreateLabel(Self, RectPanel, Tr('CloudTask.SecretKey', 'SecretAccessKey'), 24, Y);
  Y := Y + 22;
  EditS3SecretKey := CreateEdit(Self, RectPanel, 24, Y, Rw);
  EditS3SecretKey.Password := True;
  Y := Y + H + Sp + 6;

  LblS3Endpoint := CreateLabel(Self, RectPanel, 'Endpoint', 24, Y);
  Y := Y + 22;
  EditS3Endpoint := CreateEdit(Self, RectPanel, 24, Y, Rw);
  EditS3Endpoint.TextPrompt := 's3.us-east-1.amazonaws.com';
  Y := Y + H + Sp + 6;

  LblS3Region := CreateLabel(Self, RectPanel, 'Region', 24, Y);
  Y := Y + 22;
  EditS3Region := CreateEdit(Self, RectPanel, 24, Y, Rw);
  EditS3Region.Text := 'us-east-1';
  Y := Y + H + Sp + 6;

  LblRemotePath := CreateLabel(Self, RectPanel, Tr('CloudTask.RemotePath', 'Remote path/prefix'), 24, Y);
  Y := Y + 22;
  EditRemotePath := CreateEdit(Self, RectPanel, 24, Y, Rw - 100);
  EditRemotePath.TextPrompt := Tr('CloudTask.RemotePathHint', 'Leave empty to sync entire bucket');
  BtnBrowseRemote := TButton.Create(Self);
  BtnBrowseRemote.Parent := RectPanel;
  BtnBrowseRemote.Text := Tr('CloudTask.BrowseRemote', 'Browse Remote');
  BtnBrowseRemote.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseRemote.Position.Y := Y;
  BtnBrowseRemote.Width := 88;
  BtnBrowseRemote.OnClick := OnBrowseRemoteClick;
  Y := Y + H + Sp + 6;

  LblDirection := CreateLabel(Self, RectPanel, Tr('CloudTask.SyncDirection', 'Sync direction'), 24, Y);
  Y := Y + 22;
  ComboDirection := CreateCombo(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboDirection.Items.Add(Tr('CloudTask.DirectionUpload', 'Upload to cloud'));
  ComboDirection.Items.Add(Tr('CloudTask.DirectionDownload', 'Download from cloud'));
  ComboDirection.Items.Add(Tr('CloudTask.DirectionBidirectional', 'Bidirectional sync'));
  ComboDirection.ItemIndex := 0;
  ComboDirection.OnChange := OnDirectionChange;

  // 冲突策略（仅双向同步时显示）
  LblConflictStrategy := CreateLabel(Self, RectPanel, Tr('CloudTask.ConflictStrategy', 'Conflict Strategy'), 24, Y);
  Y := Y + 22;
  ComboConflictStrategy := CreateCombo(Self, RectPanel, 24, Y, Rw);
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
  BtnCancel.Parent := RectPanel;
  BtnCancel.Text := Tr('Common.Cancel', 'Cancel');
  BtnCancel.Position.X := RectPanel.Width - 200;
  BtnCancel.Position.Y := RectPanel.Height - 54;
  BtnCancel.Width := 80;
  BtnCancel.OnClick := OnCancelClick;

  BtnCreate := TButton.Create(Self);
  BtnCreate.Parent := RectPanel;
  BtnCreate.Text := Tr('CloudTask.Create', 'Create Task');
  BtnCreate.Position.X := RectPanel.Width - 110;
  BtnCreate.Position.Y := RectPanel.Height - 54;
  BtnCreate.Width := 80;
  BtnCreate.OnClick := OnCreateClick;

  BtnTest := TButton.Create(Self);
  BtnTest.Parent := RectPanel;
  BtnTest.Text := Tr('CloudTask.TestConnection', 'Test connection');
  BtnTest.Position.X := RectPanel.Width - 300;
  BtnTest.Position.Y := RectPanel.Height - 54;
  BtnTest.Width := 100;
  BtnTest.OnClick := OnTestClick;

  // OAuth buttons (AliyunDrive)
  BtnAuthorize := TButton.Create(Self);
  BtnAuthorize.Parent := RectPanel;
  BtnAuthorize.Text := Tr('CloudTask.Authorize', 'Authorize');
  BtnAuthorize.Position.X := 24;
  BtnAuthorize.Position.Y := RectPanel.Height - 54;
  BtnAuthorize.Width := 90;
  BtnAuthorize.OnClick := OnAuthorizeClick;

  BtnPasteCode := TButton.Create(Self);
  BtnPasteCode.Parent := RectPanel;
  BtnPasteCode.Text := Tr('CloudTask.PasteAuthCode', 'Paste Code');
  BtnPasteCode.Position.X := 24 + 100;
  BtnPasteCode.Position.Y := RectPanel.Height - 54;
  BtnPasteCode.Width := 100;
  BtnPasteCode.OnClick := OnPasteCodeClick;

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
begin
  // 填充 TaskData（不落库，交由调用方处理）
  FTaskData.TaskName := Trim(EditTaskName.Text);
  case ComboStorageType.ItemIndex of
    0: FTaskData.StorageType := cstS3;
    1: FTaskData.StorageType := cstAliyunDrive;
    2: FTaskData.StorageType := cstOneDrive;
    3: FTaskData.StorageType := cstBaiduPan;
    4: FTaskData.StorageType := cstGoogleDrive;
  else
    FTaskData.StorageType := cstS3;
  end;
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
  // Auth fields (Aliyun)
  FTaskData.DomainId := Trim(EditDomainId.Text);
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
  // Auth fields (OneDrive)
  if ComboStorageType.ItemIndex = 2 then
  begin
    FTaskData.OneDriveClientId := FClientId;
    FTaskData.OneDriveRedirectUri := 'http://localhost';
  end;
  if ComboStorageType.ItemIndex = 4 then
  begin
    FTaskData.ClientId := Trim(EditS3AccessKey.Text);
    FTaskData.GoogleDriveClientSecret := Trim(EditS3SecretKey.Text);
    FTaskData.GoogleDriveRedirectUri := 'http://localhost';
  end;
  // Auth fields (BaiduPan)
  if ComboStorageType.ItemIndex = 3 then
  begin
    FTaskData.BaiduPanAppKey := Trim(EditS3AccessKey.Text);
    FTaskData.BaiduPanSecretKey := Trim(EditS3SecretKey.Text);
    FTaskData.BaiduPanRemotePath := Trim(EditRemoteBucketOrDrive.Text);
    if FTaskData.BaiduPanRemotePath = '' then
      FTaskData.BaiduPanRemotePath := '/apps/DeepSync';
  end;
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

procedure TNewCloudTaskForm.OnStorageTypeChange(Sender: TObject);
var
  IsS3, IsAliyun, IsOneDrive, IsBaiduPan, IsGoogleDrive: Boolean;
begin
  IsS3 := (ComboStorageType.ItemIndex = 0);
  IsAliyun := (ComboStorageType.ItemIndex = 1);
  IsOneDrive := (ComboStorageType.ItemIndex = 2);
  IsBaiduPan := (ComboStorageType.ItemIndex = 3);
  IsGoogleDrive := (ComboStorageType.ItemIndex = 4);

  // 设置标签文本
  if IsS3 then
    LblRemoteBucketOrDrive.Text := T('CloudTask.Bucket')
  else if IsOneDrive then
    LblRemoteBucketOrDrive.Text := Tr('CloudTask.DriveId', 'DriveId')
  else if IsGoogleDrive then
    LblRemoteBucketOrDrive.Text := Tr('CloudTask.GoogleDriveRootFolderId', 'Root Folder ID')
  else if IsBaiduPan then
    LblRemoteBucketOrDrive.Text := T('CloudTask.BaiduPanRoot')
  else
    LblRemoteBucketOrDrive.Text := Tr('CloudTask.DriveId', 'DriveId');

  if Assigned(EditRemoteBucketOrDrive) then
  begin
    if IsOneDrive then
      EditRemoteBucketOrDrive.TextPrompt := Tr('CloudTask.OneDriveDriveIdHint', 'Leave empty to use default Drive')
    else if IsGoogleDrive then
      EditRemoteBucketOrDrive.TextPrompt := Tr('CloudTask.GoogleDriveRootFolderHint', 'Leave empty to use Drive root')
    else
      EditRemoteBucketOrDrive.TextPrompt := '';
  end;

  // S3 字段可见性
  if Assigned(LblS3AccessKey) then LblS3AccessKey.Visible := IsS3 or IsBaiduPan or IsGoogleDrive;
  if Assigned(EditS3AccessKey) then EditS3AccessKey.Visible := IsS3 or IsBaiduPan or IsGoogleDrive;
  if Assigned(LblS3SecretKey) then LblS3SecretKey.Visible := IsS3 or IsBaiduPan or IsGoogleDrive;
  if Assigned(EditS3SecretKey) then EditS3SecretKey.Visible := IsS3 or IsBaiduPan or IsGoogleDrive;
  if Assigned(LblS3Endpoint) then LblS3Endpoint.Visible := IsS3;
  if Assigned(EditS3Endpoint) then EditS3Endpoint.Visible := IsS3;
  if Assigned(LblS3Region) then LblS3Region.Visible := IsS3;
  if Assigned(EditS3Region) then EditS3Region.Visible := IsS3;

  // 修改标签文本
  if IsBaiduPan then
  begin
    if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := T('CloudTask.BaiduPanAppKey');
    if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := T('CloudTask.BaiduPanSecretKey');
  end
  else if IsGoogleDrive then
  begin
    if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := Tr('CloudTask.GoogleDriveClientId', 'Client ID');
    if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := Tr('CloudTask.GoogleDriveClientSecret', 'Client Secret');
  end
  else
  begin
    if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := T('CloudTask.AccessKey');
    if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := T('CloudTask.SecretKey');
  end;

  // Aliyun DomainId 字段可见性
  LblDomainId.Visible := IsAliyun;
  EditDomainId.Visible := IsAliyun;

  // OAuth 按钮可见性（Aliyun、OneDrive、BaiduPan、Google Drive 都需要）
  if Assigned(BtnAuthorize) then BtnAuthorize.Visible := IsAliyun or IsOneDrive or IsBaiduPan or IsGoogleDrive;
  if Assigned(BtnPasteCode) then BtnPasteCode.Visible := IsAliyun or IsOneDrive or IsBaiduPan or IsGoogleDrive;
end;

procedure TNewCloudTaskForm.OnTestClick(Sender: TObject);
var
  Json: TJSONObject;
  Storage: ICloudStorage;
  ResultMsg: string;
  R: TCloudResult;
  OneDriveCfg: TOneDriveConfig;
  OneDriveCli: TOneDriveClient;
  GoogleCfg: TGoogleDriveConfig;
  GoogleCli: TGoogleDriveClient;
  BaiduCfg: TBaiduPanConfig;
  BaiduCli: TBaiduPanClient;
begin
  // BaiduPan 使用专门的测试方式
  if ComboStorageType.ItemIndex = 3 then
  begin
    if FAccessToken = '' then
    begin
      ShowMessage(Tr('CloudTask.BaiduPanAuthorizeFirst', 'Complete Baidu Netdisk authorization first'));
      Exit;
    end;
    BaiduCfg := TBaiduPanConfig.Create;
    try
      BaiduCfg.AppKey := Trim(EditS3AccessKey.Text);
      BaiduCfg.SecretKey := Trim(EditS3SecretKey.Text);
      BaiduCfg.AccessToken := FAccessToken;
      BaiduCfg.RefreshToken := FRefreshToken;
      BaiduCfg.RemotePath := Trim(EditRemoteBucketOrDrive.Text);
      if BaiduCfg.RemotePath = '' then
        BaiduCfg.RemotePath := '/apps/DeepSync';
      BaiduCli := TBaiduPanClient.Create(BaiduCfg, True);
      try
        R := BaiduCli.TestConnection;
        if R.Success then
          ResultMsg := Tr('CloudTask.TestConnectionSuccess', 'Connection successful')
        else
          ResultMsg := Format(Tr('CloudTask.TestConnectionFailedFmt', 'Connection failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]);
        ShowMessage(ResultMsg);
      finally
        // BaiduCli 拥有 BaiduCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.TestExceptionFmt', 'Test exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // OneDrive 使用专门的测试方式
  if ComboStorageType.ItemIndex = 2 then
  begin
    if FAccessToken = '' then
    begin
      ShowMessage(Tr('CloudTask.OneDriveAuthorizeFirst', 'Complete OneDrive authorization first'));
      Exit;
    end;
    OneDriveCfg := TOneDriveConfig.Create;
    try
      OneDriveCfg.ClientId := FClientId;
      OneDriveCfg.AccessToken := FAccessToken;
      OneDriveCfg.RefreshToken := FRefreshToken;
      OneDriveCfg.DriveId := Trim(EditRemoteBucketOrDrive.Text);
      OneDriveCli := TOneDriveClient.Create(OneDriveCfg, True);
      try
        R := OneDriveCli.TestConnection;
        if R.Success then
          ResultMsg := Tr('CloudTask.TestConnectionSuccess', 'Connection successful')
        else
          ResultMsg := Format(Tr('CloudTask.TestConnectionFailedFmt', 'Connection failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]);
        ShowMessage(ResultMsg);
      finally
        // OneDriveCli 拥有 OneDriveCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.TestExceptionFmt', 'Test exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // Google Drive 使用专门的测试方式
  if ComboStorageType.ItemIndex = 4 then
  begin
    if FAccessToken = '' then
    begin
      ShowMessage(Tr('CloudTask.GoogleDriveAuthorizeFirst', 'Complete Google Drive authorization first'));
      Exit;
    end;
    GoogleCfg := TGoogleDriveConfig.Create;
    try
      GoogleCfg.ClientId := Trim(EditS3AccessKey.Text);
      GoogleCfg.ClientSecret := Trim(EditS3SecretKey.Text);
      GoogleCfg.RedirectUri := 'http://localhost';
      GoogleCfg.AccessToken := FAccessToken;
      GoogleCfg.RefreshToken := FRefreshToken;
      GoogleCfg.RootFolderId := Trim(EditRemoteBucketOrDrive.Text);
      if GoogleCfg.RootFolderId = '' then
        GoogleCfg.RootFolderId := 'root';
      GoogleCli := TGoogleDriveClient.Create(GoogleCfg, True);
      try
        R := GoogleCli.TestConnection;
        if R.Success then
          ResultMsg := Tr('CloudTask.TestConnectionSuccess', 'Connection successful')
        else
          ResultMsg := Format(Tr('CloudTask.TestConnectionFailedFmt', 'Connection failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]);
        ShowMessage(ResultMsg);
      finally
        // GoogleCli 拥有 GoogleCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.TestExceptionFmt', 'Test exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // S3 / Aliyun 使用 Factory
  Json := TJSONObject.Create;
  try
    if ComboStorageType.ItemIndex = 0 then
      Json.AddPair('type', 's3')
    else
      Json.AddPair('type', 'aliyundrive');

    if ComboStorageType.ItemIndex = 0 then
    begin
      Json.AddPair('accessKey', Trim(EditS3AccessKey.Text));
      Json.AddPair('secretKey', Trim(EditS3SecretKey.Text));
      Json.AddPair('region', Trim(EditS3Region.Text));
      Json.AddPair('endpoint', Trim(EditS3Endpoint.Text));
    end
    else
    begin
      Json.AddPair('domainId', Trim(EditDomainId.Text));
      Json.AddPair('driveId', Trim(EditRemoteBucketOrDrive.Text));
      Json.AddPair('accessToken', FAccessToken);
      Json.AddPair('refreshToken', FRefreshToken);
    end;

    Storage := TCloudStorageFactory.CreateFromJSON(Json.ToJSON);
    R := Storage.TestConnection;
    if R.Success then
      ResultMsg := Tr('CloudTask.TestConnectionSuccess', 'Connection successful')
    else
      ResultMsg := Format(Tr('CloudTask.TestConnectionFailedFmt', 'Connection failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]);

    ShowMessage(ResultMsg);
  finally
    Json.Free;
  end;
end;

procedure TNewCloudTaskForm.OnBrowseRemoteClick(Sender: TObject);
begin
  if ComboStorageType.ItemIndex = 1 then
  begin
    // AliyunDrive 浏览（需要 DomainId、DriveId、AccessToken）
    if (Trim(EditDomainId.Text) = '') or (Trim(EditRemoteBucketOrDrive.Text) = '') then
    begin
      ShowMessage(Tr('CloudTask.FillDomainAndDriveFirst', 'Fill in DomainId and DriveId, then complete authorization'));
      Exit;
    end;
    if FAccessToken = '' then
    begin
      ShowMessage(Tr('CloudTask.GetAccessTokenFirst', 'Authorize first, then paste the code to obtain an access token'));
      Exit;
    end;
    // 打开浏览器窗体
    var B := uCloudPathBrowserForm.TCloudPathBrowserForm.Create(Self);
    try
      B.InitAliyun(Trim(EditDomainId.Text), Trim(EditRemoteBucketOrDrive.Text), FAccessToken);
      if B.ShowModal = mrOk then
      begin
        EditRemotePath.Text := B.SelectedPath;
        FRemoteFolderId := B.SelectedFolderId;
      end;
    finally
      B.Free;
    end;
  end
  else
  begin
    ShowMessage(Tr('CloudTask.RemoteBrowseNotImplemented', 'Remote browsing for S3 is not implemented yet. Enter Bucket/Prefix manually.'));
  end;
end;

procedure TNewCloudTaskForm.OnAuthorizeClick(Sender: TObject);
var
  ClientId, RedirectURI, CodeChallenge, Url: string;
  Values: array[0..0] of string;
  AppKey: string;
begin
  // Google Drive 授权
  if ComboStorageType.ItemIndex = 4 then
  begin
    ClientId := Trim(EditS3AccessKey.Text);
    if ClientId = '' then
    begin
      ShowMessage(Tr('CloudTask.FillGoogleDriveClientIdFirst', 'Fill in the Google Drive Client ID first'));
      Exit;
    end;

    RedirectURI := 'http://localhost';
    FCodeVerifier := GenerateCodeVerifier(64);
    FAuthState := IntToHex(Random(MaxInt), 8);
    CodeChallenge := CodeChallengeFromVerifier(FCodeVerifier);
    Url := TGoogleDriveClient.BuildAuthorizeUrl(ClientId, RedirectURI, CodeChallenge, FAuthState);
    TPlatformUtils.OpenURL(Url);
    Exit;
  end;

  // BaiduPan 授权
  if ComboStorageType.ItemIndex = 3 then
  begin
    AppKey := Trim(EditS3AccessKey.Text);
    if AppKey = '' then
    begin
      ShowMessage(Tr('CloudTask.FillBaiduPanAppKeyFirst', 'Fill in the Baidu Netdisk App Key first'));
      Exit;
    end;
    FClientId := AppKey;  // 复用 FClientId 存储 AppKey

    RedirectURI := 'oob';
    Url := TBaiduPanClient.BuildAuthorizeUrl(AppKey, RedirectURI);
    TPlatformUtils.OpenURL(Url);
    Exit;
  end;

  // OneDrive 授权
  if ComboStorageType.ItemIndex = 2 then
  begin
    // 让用户输入 ClientId
    Values[0] := FClientId;
    if not InputQuery(Tr('CloudTask.ClientIdTitle', 'ClientId'),
      [Tr('CloudTask.OneDriveClientIdPrompt', 'Enter the OneDrive app ClientId:')], Values) then Exit;
    ClientId := Values[0];
    if ClientId = '' then Exit;
    FClientId := ClientId;

    RedirectURI := 'http://localhost';
    FCodeVerifier := GenerateCodeVerifier(64);
    FAuthState := IntToHex(Random(MaxInt), 8);
    CodeChallenge := CodeChallengeFromVerifier(FCodeVerifier);

    Url := TOneDriveClient.BuildAuthorizeUrl(ClientId, RedirectURI, CodeChallenge, FAuthState);
    TPlatformUtils.OpenURL(Url);
    Exit;
  end;

  // Aliyun 授权
  if ComboStorageType.ItemIndex <> 1 then
  begin
    ShowMessage(Tr('CloudTask.AuthorizeSupportedOnly', 'Authorization is only required for Aliyun Drive, OneDrive, Google Drive, and Baidu Netdisk'));
    Exit;
  end;
  if Trim(EditDomainId.Text) = '' then
  begin
    ShowMessage(Tr('CloudTask.FillAliyunDomainFirst', 'Fill in the Aliyun DomainId first'));
    Exit;
  end;
  // 让用户输入/配置 ClientId
  Values[0] := FClientId;  // 预填上次使用的 ClientId
  if not InputQuery(Tr('CloudTask.ClientIdTitle', 'ClientId'),
    [Tr('CloudTask.AliyunClientIdPrompt', 'Enter the Aliyun Drive app ClientId:')], Values) then Exit;
  ClientId := Values[0];
  if ClientId = '' then Exit;
  FClientId := ClientId;  // 保存以便后续使用

  // 约定回调：建议使用 http://localhost/deepsync-pkce（手动粘贴 code）
  RedirectURI := 'http://localhost/deepsync-pkce';
  FCodeVerifier := GenerateCodeVerifier(64);
  FAuthState := IntToHex(Random(MaxInt), 8);
  CodeChallenge := CodeChallengeFromVerifier(FCodeVerifier);

  Url := TAliyunDriveClient.BuildAuthorizeUrl(Trim(EditDomainId.Text), ClientId, RedirectURI, CodeChallenge, FAuthState);
  TPlatformUtils.OpenURL(Url);
end;

procedure TNewCloudTaskForm.OnPasteCodeClick(Sender: TObject);
var
  Code, ClientId, RedirectURI: string;
  Values: array[0..0] of string;
  Cfg: TAliyunDriveConfig;
  Cli: TAliyunDriveClient;
  OneDriveCfg: TOneDriveConfig;
  OneDriveCli: TOneDriveClient;
  GoogleCfg: TGoogleDriveConfig;
  GoogleCli: TGoogleDriveClient;
  BaiduCfg: TBaiduPanConfig;
  BaiduCli: TBaiduPanClient;
  R: TCloudResult;
begin
  Values[0] := '';
  if not InputQuery(Tr('CloudTask.AuthorizationCodeTitle', 'Authorization Code'),
    [Tr('CloudTask.AuthorizationCodePrompt', 'Paste the code parameter from the browser address bar:')], Values) then Exit;
  Code := Values[0];
  if Code = '' then Exit;

  ClientId := FClientId;
  if ComboStorageType.ItemIndex = 4 then
    ClientId := Trim(EditS3AccessKey.Text);

  if (ClientId = '') and (ComboStorageType.ItemIndex <> 3) then
  begin
    ShowMessage(Tr('CloudTask.FillClientIdFirst', 'Click Authorize first and enter the ClientId'));
    Exit;
  end;

  // BaiduPan Token 交换
  if ComboStorageType.ItemIndex = 3 then
  begin
    BaiduCfg := TBaiduPanConfig.Create;
    try
      BaiduCfg.AppKey := Trim(EditS3AccessKey.Text);
      BaiduCfg.SecretKey := Trim(EditS3SecretKey.Text);
      BaiduCli := TBaiduPanClient.Create(BaiduCfg, True);
      try
        R := BaiduCli.ExchangeCodeForToken(Code);
        if R.Success then
        begin
          FAccessToken := BaiduCli.Config.AccessToken;
          FRefreshToken := BaiduCli.Config.RefreshToken;
          FTokenExpiresAt := BaiduCli.Config.TokenExpiresAt;
          ShowMessage(Tr('CloudTask.AuthorizationSuccess', 'Authorization successful. Access token acquired. You can test the connection now.'));
        end
        else
          ShowMessage(Format(Tr('CloudTask.AuthorizationFailedFmt', 'Authorization failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]));
      finally
        // BaiduCli 持有 BaiduCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.AuthorizationExceptionFmt', 'Authorization exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // OneDrive Token 交换
  if ComboStorageType.ItemIndex = 2 then
  begin
    RedirectURI := 'http://localhost';
    OneDriveCfg := TOneDriveConfig.Create;
    try
      OneDriveCfg.ClientId := ClientId;
      OneDriveCfg.RedirectUri := RedirectURI;
      OneDriveCli := TOneDriveClient.Create(OneDriveCfg, True);
      try
        R := OneDriveCli.ExchangeCodeForToken(Code, FCodeVerifier);
        if R.Success then
        begin
          FAccessToken := OneDriveCli.Config.AccessToken;
          FRefreshToken := OneDriveCli.Config.RefreshToken;
          FTokenExpiresAt := OneDriveCli.Config.TokenExpiresAt;
          ShowMessage(Tr('CloudTask.AuthorizationSuccess', 'Authorization successful. Access token acquired. You can test the connection now.'));
        end
        else
          ShowMessage(Format(Tr('CloudTask.AuthorizationFailedFmt', 'Authorization failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]));
      finally
        // OneDriveCli 持有 OneDriveCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.AuthorizationExceptionFmt', 'Authorization exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // Google Drive Token 交换
  if ComboStorageType.ItemIndex = 4 then
  begin
    RedirectURI := 'http://localhost';
    GoogleCfg := TGoogleDriveConfig.Create;
    try
      GoogleCfg.ClientId := ClientId;
      GoogleCfg.ClientSecret := Trim(EditS3SecretKey.Text);
      GoogleCfg.RedirectUri := RedirectURI;
      GoogleCli := TGoogleDriveClient.Create(GoogleCfg, True);
      try
        R := GoogleCli.ExchangeCodeForToken(Code, FCodeVerifier);
        if R.Success then
        begin
          FAccessToken := GoogleCli.Config.AccessToken;
          FRefreshToken := GoogleCli.Config.RefreshToken;
          FTokenExpiresAt := GoogleCli.Config.TokenExpiresAt;
          ShowMessage(Tr('CloudTask.AuthorizationSuccess', 'Authorization successful. Access token acquired. You can test the connection now.'));
        end
        else
          ShowMessage(Format(Tr('CloudTask.AuthorizationFailedFmt', 'Authorization failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]));
      finally
        // GoogleCli 持有 GoogleCfg
      end;
    except
      on E: Exception do
        ShowMessage(Format(Tr('CloudTask.AuthorizationExceptionFmt', 'Authorization exception: %s'), [E.Message]));
    end;
    Exit;
  end;

  // Aliyun Token 交换
  if ComboStorageType.ItemIndex <> 1 then Exit;
  RedirectURI := 'http://localhost/deepsync-pkce';

  Cfg := TAliyunDriveConfig.Create;
  try
    Cfg.DomainId := Trim(EditDomainId.Text);
    Cli := TAliyunDriveClient.Create(Cfg, True);
    try
      R := Cli.ExchangeCodeForToken(Code, FCodeVerifier, ClientId, RedirectURI);
      if R.Success then
      begin
        FAccessToken := Cli.Config.AccessToken;
        FRefreshToken := Cli.Config.RefreshToken;
        FTokenExpiresAt := Cli.Config.TokenExpiresAt;
        ShowMessage(Tr('CloudTask.AuthorizationSuccess', 'Authorization successful. Access token acquired. You can test the connection now.'));
      end
      else
        ShowMessage(Format(Tr('CloudTask.AuthorizationFailedFmt', 'Authorization failed: %s - %s'), [R.ErrorCode, R.ErrorMessage]));
    finally
      // Cli 持有 Cfg 所以不手动 Free Cfg
    end;
  except
    on E: Exception do
      ShowMessage(Format(Tr('CloudTask.AuthorizationExceptionFmt', 'Authorization exception: %s'), [E.Message]));
end;
end;

end.
