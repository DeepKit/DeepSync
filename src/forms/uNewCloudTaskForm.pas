unit uNewCloudTaskForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.Effects,
  uAppTheme, uCloudStorageInterface, uCloudStorageFactory, System.JSON,
  uOAuthPKCE, uAliyunDriveClient, uCloudPathBrowserForm
  {$IFDEF MSWINDOWS}
  , Winapi.ShellAPI, Winapi.Windows
  {$ENDIF}
  ;

type
  TCloudTaskDirection = (ctdUpload, ctdDownload, ctdTwoWay);

  TCloudTaskData = record
    TaskName: string;
    StorageType: TCloudStorageType; // cstS3 / cstAliyunDrive 先期支持两类
    LocalPath: string;
    RemoteBucketOrDrive: string;    // S3: Bucket；AliyunDrive: DriveId
    RemotePath: string;             // 远程路径/前缀
    RemoteFolderId: string;         // AliyunDrive: file_id of remote folder
    Direction: TCloudTaskDirection;
    Enabled: Boolean;
    // Authentication (AliyunDrive)
    DomainId: string;
    ClientId: string;
    AccessToken: string;
    RefreshToken: string;
    TokenExpiresAt: TDateTime;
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
  Y, H, Sp, Lw, Rw: Single;
begin
  // base containers
  RectBackground := TRectangle.Create(Self);
  RectBackground.Parent := Self;
  RectBackground.Align := TAlignLayout.Contents;
  RectBackground.Fill.Color := $80000000;

  RectPanel := TRectangle.Create(Self);
  RectPanel.Parent := Self;
  RectPanel.Position.X := 120;
  RectPanel.Position.Y := 80;
  RectPanel.Width := 560;
  RectPanel.Height := 520;
  ShadowEffect := TShadowEffect.Create(Self);
  ShadowEffect.Parent := RectPanel;

  LblTitle := TLabel.Create(Self);
  LblTitle.Parent := RectPanel;
  LblTitle.Position.X := 24;
  LblTitle.Position.Y := 16;
  LblTitle.Text := '新建云同步任务';
  LblTitle.StyledSettings := [];

  // dynamic inputs
  Y := 56; H := 30; Sp := 10; Lw := 130; Rw := 440;
  LblTaskName := CreateLabel(Self, RectPanel, '任务名称', 24, Y);
  Y := Y + 22;
  EditTaskName := CreateEdit(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;

  LblStorageType := CreateLabel(Self, RectPanel, '云存储类型', 24, Y);
  Y := Y + 22;
  ComboStorageType := CreateCombo(Self, RectPanel, 24, Y, Rw);
  Y := Y + H + Sp + 6;
  ComboStorageType.Items.Add('S3 / 兼容');
  ComboStorageType.Items.Add('阿里云盘');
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
  if ComboStorageType.ItemIndex = 0 then
    FTaskData.StorageType := cstS3
  else
    FTaskData.StorageType := cstAliyunDrive;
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
  ModalResult := mrOk;
end;

procedure TNewCloudTaskForm.OnStorageTypeChange(Sender: TObject);
begin
  if ComboStorageType.ItemIndex = 0 then
  begin
    LblRemoteBucketOrDrive.Text := 'Bucket';
    LblDomainId.Visible := False;
    EditDomainId.Visible := False;
    if Assigned(BtnAuthorize) then BtnAuthorize.Visible := False;
    if Assigned(BtnPasteCode) then BtnPasteCode.Visible := False;
  end
  else
  begin
    LblRemoteBucketOrDrive.Text := 'DriveId';
    LblDomainId.Visible := True;
    EditDomainId.Visible := True;
    if Assigned(BtnAuthorize) then BtnAuthorize.Visible := True;
    if Assigned(BtnPasteCode) then BtnPasteCode.Visible := True;
  end;
end;

procedure TNewCloudTaskForm.OnTestClick(Sender: TObject);
var
  Json: TJSONObject;
  Storage: ICloudStorage;
  ResultMsg: string;
  R: TCloudResult;
begin
  Json := TJSONObject.Create;
  try
    if ComboStorageType.ItemIndex = 0 then
      Json.AddPair('type', 's3')
    else
      Json.AddPair('type', 'aliyundrive');

    if ComboStorageType.ItemIndex = 0 then
    begin
      Json.AddPair('accessKey', '');
      Json.AddPair('secretKey', '');
      Json.AddPair('region', 'us-east-1');
      Json.AddPair('endpoint', '');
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
var Dlg: TForm; Alias: string;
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
begin
  if ComboStorageType.ItemIndex <> 1 then
  begin
    ShowMessage('仅阿里云盘需要授权登录');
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
  R: TCloudResult;
begin
  if ComboStorageType.ItemIndex <> 1 then Exit;

  Values[0] := '';
  if not InputQuery('授权码', ['请粘贴浏览器地址栏 code 参数值：'], Values) then Exit;
  Code := Values[0];
  if Code = '' then Exit;

  // 使用已保存的 ClientId
  ClientId := FClientId;
  if ClientId = '' then
  begin
    ShowMessage('请先点击“授权登录”按钮输入 ClientId');
    Exit;
  end;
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
