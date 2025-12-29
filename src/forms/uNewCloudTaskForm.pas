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
  UniBase.i18n,
  uAppTheme, uCloudStorageInterface, uCloudStorageFactory, System.JSON,
  uOAuthPKCE, uAliyunDriveClient, uOneDriveClient, uBaiduPanClient, uCloudPathBrowserForm
  {$IFDEF MSWINDOWS}
  , Winapi.ShellAPI, Winapi.Windows
  {$ENDIF}
  ;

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
  end;

implementation

{ TNewCloudTaskForm }

constructor TNewCloudTaskForm.Create(AOwner: TComponent);
begin
  inherited;
  // defaults
  FTaskData.Enabled := True;
  FTaskData.Direction := ctdUpload;
  FTaskData.StorageType := cstS3;
  // build UI dynamically
  BuildUI;
  ApplyTheme;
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
  LblTitle.Text := '新建云同步任务';
  LblTitle.StyledSettings := [];

  // dynamic inputs
  Y := 56; H := 30; Sp := 10; Rw := 440;
  LblTaskName := CreateLabel(Self, RectPanel, '任务名称', 24, Y);
  Y := Y + 22;
  EditTaskName := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblStorageType := CreateLabel(Self, RectPanel, '云存储类型', 24, Y);
  Y := Y + 22;
  ComboStorageType := CreateCombo(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboStorageType.Items.Add('S3 / OSS / COS');
  ComboStorageType.Items.Add('阿里云盘');
  ComboStorageType.Items.Add('OneDrive');
  ComboStorageType.Items.Add('百度网盘');
  ComboStorageType.ItemIndex := 0;
  ComboStorageType.OnChange := OnStorageTypeChange;

  LblLocalPath := CreateLabel(Self, RectPanel, '本地路径', 24, Y);
  Y := Y + 22;
  EditLocalPath := CreateEdit(Self, RectPanel, 24, Y, Rw - 100);
  BtnBrowseLocal := TButton.Create(Self);
  BtnBrowseLocal.Parent := RectPanel;
  BtnBrowseLocal.Text := '浏览...';
  BtnBrowseLocal.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseLocal.Position.Y := Y;
  BtnBrowseLocal.Width := 88;
  BtnBrowseLocal.OnClick := OnBrowseLocalClick;
  Y := Y + H + Sp + 6;

  LblRemoteBucketOrDrive := CreateLabel(Self, RectPanel, 'Bucket / DriveId', 24, Y);
  Y := Y + 22;
  EditRemoteBucketOrDrive := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  // AliyunDrive 专用：DomainId
  LblDomainId := CreateLabel(Self, RectPanel, 'Aliyun DomainId', 24, Y);
  Y := Y + 22;
  EditDomainId := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  // S3 专用字段
  LblS3AccessKey := CreateLabel(Self, RectPanel, 'Access Key', 24, Y);
  Y := Y + 22;
  EditS3AccessKey := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblS3SecretKey := CreateLabel(Self, RectPanel, 'Secret Key', 24, Y);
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

  LblRemotePath := CreateLabel(Self, RectPanel, '远程路径/前缀', 24, Y);
  Y := Y + 22;
  EditRemotePath := CreateEdit(Self, RectPanel, 24, Y, Rw - 100);
  BtnBrowseRemote := TButton.Create(Self);
  BtnBrowseRemote.Parent := RectPanel;
  BtnBrowseRemote.Text := '浏览远程';
  BtnBrowseRemote.Position.X := 24 + (Rw - 100) + 12;
  BtnBrowseRemote.Position.Y := Y;
  BtnBrowseRemote.Width := 88;
  BtnBrowseRemote.OnClick := OnBrowseRemoteClick;
  Y := Y + H + Sp + 6;

  LblDirection := CreateLabel(Self, RectPanel, '同步方向', 24, Y);
  Y := Y + 22;
  ComboDirection := CreateCombo(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboDirection.Items.Add('上传到云端');
  ComboDirection.Items.Add('从云端下载');
  ComboDirection.Items.Add('双向同步');
  ComboDirection.ItemIndex := 0;
  ComboDirection.OnChange := OnDirectionChange;

  // 冲突策略（仅双向同步时显示）
  LblConflictStrategy := CreateLabel(Self, RectPanel, '冲突策略', 24, Y);
  Y := Y + 22;
  ComboConflictStrategy := CreateCombo(Self, RectPanel, 24, Y, Rw);
  ComboConflictStrategy.Items.Add('本地优先');
  ComboConflictStrategy.Items.Add('远程优先');
  ComboConflictStrategy.Items.Add('较新优先');
  ComboConflictStrategy.Items.Add('跳过');
  ComboConflictStrategy.Items.Add('手动选择');
  ComboConflictStrategy.ItemIndex := 2;  // 默认较新优先
  // 初始隐藏（只有双向同步时显示）
  LblConflictStrategy.Visible := False;
  ComboConflictStrategy.Visible := False;

  // Buttons bottom-right
  BtnCancel := TButton.Create(Self);
  BtnCancel.Parent := RectPanel;
  BtnCancel.Text := '取消';
  BtnCancel.Position.X := RectPanel.Width - 200;
  BtnCancel.Position.Y := RectPanel.Height - 54;
  BtnCancel.Width := 80;
  BtnCancel.OnClick := OnCancelClick;

  BtnCreate := TButton.Create(Self);
  BtnCreate.Parent := RectPanel;
  BtnCreate.Text := '创建';
  BtnCreate.Position.X := RectPanel.Width - 110;
  BtnCreate.Position.Y := RectPanel.Height - 54;
  BtnCreate.Width := 80;
  BtnCreate.OnClick := OnCreateClick;

  BtnTest := TButton.Create(Self);
  BtnTest.Parent := RectPanel;
  BtnTest.Text := '测试连接';
  BtnTest.Position.X := RectPanel.Width - 300;
  BtnTest.Position.Y := RectPanel.Height - 54;
  BtnTest.Width := 100;
  BtnTest.OnClick := OnTestClick;

  // OAuth buttons (AliyunDrive)
  BtnAuthorize := TButton.Create(Self);
  BtnAuthorize.Parent := RectPanel;
  BtnAuthorize.Text := '授权登录';
  BtnAuthorize.Position.X := 24;
  BtnAuthorize.Position.Y := RectPanel.Height - 54;
  BtnAuthorize.Width := 90;
  BtnAuthorize.OnClick := OnAuthorizeClick;

  BtnPasteCode := TButton.Create(Self);
  BtnPasteCode.Parent := RectPanel;
  BtnPasteCode.Text := '粘贴授权码';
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
    Dlg.Title := '选择本地任意文件所在目录（用于选中路径）';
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
  // Auth fields (BaiduPan)
  if ComboStorageType.ItemIndex = 3 then
  begin
    FTaskData.BaiduPanAppKey := Trim(EditS3AccessKey.Text);
    FTaskData.BaiduPanSecretKey := Trim(EditS3SecretKey.Text);
    FTaskData.BaiduPanRemotePath := Trim(EditRemoteBucketOrDrive.Text);
    if FTaskData.BaiduPanRemotePath = '' then
      FTaskData.BaiduPanRemotePath := '/apps/OmniSync';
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
  IsS3, IsAliyun, IsOneDrive, IsBaiduPan: Boolean;
begin
  IsS3 := (ComboStorageType.ItemIndex = 0);
  IsAliyun := (ComboStorageType.ItemIndex = 1);
  IsOneDrive := (ComboStorageType.ItemIndex = 2);
  IsBaiduPan := (ComboStorageType.ItemIndex = 3);

  // 设置标签文本
  if IsS3 then
    LblRemoteBucketOrDrive.Text := T('CloudTask.Bucket')
  else if IsOneDrive then
    LblRemoteBucketOrDrive.Text := T('CloudTask.OneDriveDriveIdHint')
  else if IsBaiduPan then
    LblRemoteBucketOrDrive.Text := T('CloudTask.BaiduPanRoot')
  else
    LblRemoteBucketOrDrive.Text := 'DriveId';

  // S3 字段可见性
  if Assigned(LblS3AccessKey) then LblS3AccessKey.Visible := IsS3 or IsBaiduPan;
  if Assigned(EditS3AccessKey) then EditS3AccessKey.Visible := IsS3 or IsBaiduPan;
  if Assigned(LblS3SecretKey) then LblS3SecretKey.Visible := IsS3 or IsBaiduPan;
  if Assigned(EditS3SecretKey) then EditS3SecretKey.Visible := IsS3 or IsBaiduPan;
  if Assigned(LblS3Endpoint) then LblS3Endpoint.Visible := IsS3;
  if Assigned(EditS3Endpoint) then EditS3Endpoint.Visible := IsS3;
  if Assigned(LblS3Region) then LblS3Region.Visible := IsS3;
  if Assigned(EditS3Region) then EditS3Region.Visible := IsS3;

  // 修改标签文本 (BaiduPan 使用 AppKey/SecretKey)
  if IsBaiduPan then
  begin
    if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := T('CloudTask.BaiduPanAppKey');
    if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := T('CloudTask.BaiduPanSecretKey');
  end
  else
  begin
    if Assigned(LblS3AccessKey) then LblS3AccessKey.Text := T('CloudTask.AccessKey');
    if Assigned(LblS3SecretKey) then LblS3SecretKey.Text := T('CloudTask.SecretKey');
  end;

  // Aliyun DomainId 字段可见性
  LblDomainId.Visible := IsAliyun;
  EditDomainId.Visible := IsAliyun;

  // OAuth 按钮可见性（Aliyun、OneDrive、BaiduPan 都需要）
  if Assigned(BtnAuthorize) then BtnAuthorize.Visible := IsAliyun or IsOneDrive or IsBaiduPan;
  if Assigned(BtnPasteCode) then BtnPasteCode.Visible := IsAliyun or IsOneDrive or IsBaiduPan;
end;

procedure TNewCloudTaskForm.OnTestClick(Sender: TObject);
var
  Json: TJSONObject;
  Storage: ICloudStorage;
  ResultMsg: string;
  R: TCloudResult;
  OneDriveCfg: TOneDriveConfig;
  OneDriveCli: TOneDriveClient;
  BaiduCfg: TBaiduPanConfig;
  BaiduCli: TBaiduPanClient;
begin
  // BaiduPan 使用专门的测试方式
  if ComboStorageType.ItemIndex = 3 then
  begin
    if FAccessToken = '' then
    begin
      ShowMessage('请先完成百度网盘授权');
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
        BaiduCfg.RemotePath := '/apps/OmniSync';
      BaiduCli := TBaiduPanClient.Create(BaiduCfg, True);
      try
        R := BaiduCli.TestConnection;
        if R.Success then
          ResultMsg := '连接成功'
        else
          ResultMsg := Format('连接失败: %s - %s', [R.ErrorCode, R.ErrorMessage]);
        ShowMessage(ResultMsg);
      finally
        // BaiduCli 拥有 BaiduCfg
      end;
    except
      on E: Exception do
        ShowMessage('测试异常: ' + E.Message);
    end;
    Exit;
  end;

  // OneDrive 使用专门的测试方式
  if ComboStorageType.ItemIndex = 2 then
  begin
    if FAccessToken = '' then
    begin
      ShowMessage('请先完成 OneDrive 授权');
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
          ResultMsg := '连接成功'
        else
          ResultMsg := Format('连接失败: %s - %s', [R.ErrorCode, R.ErrorMessage]);
        ShowMessage(ResultMsg);
      finally
        // OneDriveCli 拥有 OneDriveCfg
      end;
    except
      on E: Exception do
        ShowMessage('测试异常: ' + E.Message);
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
      ResultMsg := '连接成功'
    else
      ResultMsg := Format('连接失败: %s - %s', [R.ErrorCode, R.ErrorMessage]);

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
      ShowMessage('请先填写 DomainId 与 DriveId，并完成授权');
      Exit;
    end;
    if FAccessToken = '' then
    begin
      ShowMessage('请先点击“授权登录”并粘贴授权码获取 AccessToken');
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
    ShowMessage('S3 远程路径浏览未实现，请手动输入 Bucket/Prefix');
  end;
end;

procedure TNewCloudTaskForm.OnAuthorizeClick(Sender: TObject);
var
  ClientId, RedirectURI, CodeChallenge, Url: string;
  Values: array[0..0] of string;
  AppKey: string;
begin
  // BaiduPan 授权
  if ComboStorageType.ItemIndex = 3 then
  begin
    AppKey := Trim(EditS3AccessKey.Text);
    if AppKey = '' then
    begin
      ShowMessage('请先填写百度网盘的 App Key');
      Exit;
    end;
    FClientId := AppKey;  // 复用 FClientId 存储 AppKey

    RedirectURI := 'oob';
    Url := TBaiduPanClient.BuildAuthorizeUrl(AppKey, RedirectURI);

    {$IFDEF MSWINDOWS}
    ShellExecute(0, 'open', PChar(Url), nil, nil, SW_SHOWNORMAL);
    {$ENDIF}
    Exit;
  end;

  // OneDrive 授权
  if ComboStorageType.ItemIndex = 2 then
  begin
    // 让用户输入 ClientId
    Values[0] := FClientId;
    if not InputQuery('ClientId', ['请输入 OneDrive 应用的 ClientId：'], Values) then Exit;
    ClientId := Values[0];
    if ClientId = '' then Exit;
    FClientId := ClientId;

    RedirectURI := 'http://localhost';
    FCodeVerifier := GenerateCodeVerifier(64);
    FAuthState := IntToHex(Random(MaxInt), 8);
    CodeChallenge := CodeChallengeFromVerifier(FCodeVerifier);

    Url := TOneDriveClient.BuildAuthorizeUrl(ClientId, RedirectURI, CodeChallenge, FAuthState);

    {$IFDEF MSWINDOWS}
    ShellExecute(0, 'open', PChar(Url), nil, nil, SW_SHOWNORMAL);
    {$ENDIF}
    Exit;
  end;

  // Aliyun 授权
  if ComboStorageType.ItemIndex <> 1 then
  begin
    ShowMessage('仅阿里云盘、OneDrive 和百度网盘需要授权登录');
    Exit;
  end;
  if Trim(EditDomainId.Text) = '' then
  begin
    ShowMessage('请先填写 Aliyun DomainId');
    Exit;
  end;
  // 让用户输入/配置 ClientId
  Values[0] := FClientId;  // 预填上次使用的 ClientId
  if not InputQuery('ClientId', ['请输入阿里云盘应用的 ClientId：'], Values) then Exit;
  ClientId := Values[0];
  if ClientId = '' then Exit;
  FClientId := ClientId;  // 保存以便后续使用

  // 约定回调：建议使用 http://localhost/omnisync-pkce（手动粘贴 code）
  RedirectURI := 'http://localhost/omnisync-pkce';
  FCodeVerifier := GenerateCodeVerifier(64);
  FAuthState := IntToHex(Random(MaxInt), 8);
  CodeChallenge := CodeChallengeFromVerifier(FCodeVerifier);

  Url := TAliyunDriveClient.BuildAuthorizeUrl(Trim(EditDomainId.Text), ClientId, RedirectURI, CodeChallenge, FAuthState);

  {$IFDEF MSWINDOWS}
  ShellExecute(0, 'open', PChar(Url), nil, nil, SW_SHOWNORMAL);
  {$ELSE}
  // 默认使用 FMX 平台接口打开浏览器（此处省略代码）
  {$ENDIF}
end;

procedure TNewCloudTaskForm.OnPasteCodeClick(Sender: TObject);
var
  Code, ClientId, RedirectURI: string;
  Values: array[0..0] of string;
  Cfg: TAliyunDriveConfig;
  Cli: TAliyunDriveClient;
  OneDriveCfg: TOneDriveConfig;
  OneDriveCli: TOneDriveClient;
  BaiduCfg: TBaiduPanConfig;
  BaiduCli: TBaiduPanClient;
  R: TCloudResult;
begin
  Values[0] := '';
  if not InputQuery('授权码', ['请粘贴浏览器地址栏 code 参数值：'], Values) then Exit;
  Code := Values[0];
  if Code = '' then Exit;

  ClientId := FClientId;
  if (ClientId = '') and (ComboStorageType.ItemIndex <> 3) then
  begin
    ShowMessage('请先点击“授权登录”按钮输入 ClientId');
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
          ShowMessage('授权成功，已获取 AccessToken。现在可点击“测试连接”。');
        end
        else
          ShowMessage(Format('授权失败: %s - %s', [R.ErrorCode, R.ErrorMessage]));
      finally
        // BaiduCli 持有 BaiduCfg
      end;
    except
      on E: Exception do
        ShowMessage('授权异常: ' + E.Message);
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
          ShowMessage('授权成功，已获取 AccessToken。现在可点击“测试连接”。');
        end
        else
          ShowMessage(Format('授权失败: %s - %s', [R.ErrorCode, R.ErrorMessage]));
      finally
        // OneDriveCli 持有 OneDriveCfg
      end;
    except
      on E: Exception do
        ShowMessage('授权异常: ' + E.Message);
    end;
    Exit;
  end;

  // Aliyun Token 交换
  if ComboStorageType.ItemIndex <> 1 then Exit;
  RedirectURI := 'http://localhost/omnisync-pkce';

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
        ShowMessage('授权成功，已获取 AccessToken。现在可点击“测试连接”。');
      end
      else
        ShowMessage(Format('授权失败: %s - %s', [R.ErrorCode, R.ErrorMessage]));
    finally
      // Cli 持有 Cfg 所以不手动 Free Cfg
    end;
  except
    on E: Exception do
      ShowMessage('授权异常: ' + E.Message);
  end;
end;

end.
