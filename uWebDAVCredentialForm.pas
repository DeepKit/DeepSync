unit uWebDAVCredentialForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  uCredentialManager, uWebDAVClient;

type
  TfrmWebDAVCredential = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlContent: TPanel;
    pnlBottom: TPanel;
    btnSave: TButton;
    btnCancel: TButton;
    btnTest: TButton;
    btnDelete: TButton;
    grpCredential: TGroupBox;
    lblURL: TLabel;
    edtURL: TEdit;
    lblUserName: TLabel;
    edtUserName: TEdit;
    lblPassword: TLabel;
    edtPassword: TEdit;
    chkShowPassword: TCheckBox;
    chkVerifySSL: TCheckBox;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure btnTestClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
    procedure chkShowPasswordClick(Sender: TObject);
    procedure edtURLChange(Sender: TObject);
  private
    FWebDAVURL: string;
    procedure UpdateStatus(const AMsg: string; ASuccess: Boolean);
    procedure LoadExistingCredential;
    function GetCredentialKey(const AURL: string): string;
  public
    class function EditCredential(const AWebDAVURL: string): Boolean;
    class function GetWebDAVCredential(const AURL: string; out UserName, Password: string): Boolean;
    property WebDAVURL: string read FWebDAVURL write FWebDAVURL;
  end;

var
  frmWebDAVCredential: TfrmWebDAVCredential;

implementation

{$R *.dfm}

uses
  System.IOUtils, System.NetEncoding, uLogger;

const
  WEBDAV_CREDENTIAL_PREFIX = 'syncLocal_WebDAV:';

procedure TfrmWebDAVCredential.FormCreate(Sender: TObject);
begin
  edtPassword.PasswordChar := '*';
  lblStatus.Caption := '';
  chkVerifySSL.Checked := True;
end;

function TfrmWebDAVCredential.GetCredentialKey(const AURL: string): string;
var
  BaseURL: string;
begin
  // 从 URL 提取基础地址作为凭据键
  BaseURL := ExtractWebDAVBaseURL(AURL);
  if BaseURL = '' then
    BaseURL := AURL;
  Result := WEBDAV_CREDENTIAL_PREFIX + BaseURL;
end;

procedure TfrmWebDAVCredential.edtURLChange(Sender: TObject);
begin
  LoadExistingCredential;
end;

procedure TfrmWebDAVCredential.LoadExistingCredential;
var
  UserName, Password: string;
  CredKey: string;
begin
  if edtURL.Text = '' then Exit;
  
  CredKey := GetCredentialKey(edtURL.Text);
  if TCredentialManager.GetNetworkCredential(CredKey, UserName, Password) then
  begin
    edtUserName.Text := UserName;
    edtPassword.Text := Password;
    UpdateStatus('已加载保存的凭据', True);
  end
  else
  begin
    edtUserName.Text := '';
    edtPassword.Text := '';
    UpdateStatus('', False);
  end;
end;

procedure TfrmWebDAVCredential.UpdateStatus(const AMsg: string; ASuccess: Boolean);
begin
  lblStatus.Caption := AMsg;
  if ASuccess then
    lblStatus.Font.Color := clGreen
  else
    lblStatus.Font.Color := clRed;
end;

procedure TfrmWebDAVCredential.chkShowPasswordClick(Sender: TObject);
begin
  if chkShowPassword.Checked then
    edtPassword.PasswordChar := #0
  else
    edtPassword.PasswordChar := '*';
end;

procedure TfrmWebDAVCredential.btnSaveClick(Sender: TObject);
var
  CredKey: string;
begin
  if edtURL.Text = '' then
  begin
    UpdateStatus('请输入 WebDAV URL', False);
    edtURL.SetFocus;
    Exit;
  end;
  
  if not IsWebDAVPath(edtURL.Text) then
  begin
    UpdateStatus('无效的 WebDAV URL (需要 http:// 或 https://)', False);
    edtURL.SetFocus;
    Exit;
  end;
  
  if edtUserName.Text = '' then
  begin
    UpdateStatus('请输入用户名', False);
    edtUserName.SetFocus;
    Exit;
  end;
  
  CredKey := GetCredentialKey(edtURL.Text);
  if TCredentialManager.SaveNetworkCredential(CredKey, edtUserName.Text, edtPassword.Text, '') then
  begin
    UpdateStatus('凭据已保存', True);
    Logger.LogInfo('WebDAVCredentialForm', 'Credential saved for: ' + edtURL.Text);
    ModalResult := mrOk;
  end
  else
  begin
    UpdateStatus('保存凭据失败', False);
    Logger.LogError('WebDAVCredentialForm', 'Failed to save credential for: ' + edtURL.Text);
  end;
end;

procedure TfrmWebDAVCredential.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TfrmWebDAVCredential.btnTestClick(Sender: TObject);
var
  Config: TWebDAVConfig;
  Client: TWebDAVClient;
  TestResult: TWebDAVResult;
begin
  if edtURL.Text = '' then
  begin
    UpdateStatus('请输入 WebDAV URL', False);
    Exit;
  end;
  
  if not IsWebDAVPath(edtURL.Text) then
  begin
    UpdateStatus('无效的 WebDAV URL', False);
    Exit;
  end;
  
  Screen.Cursor := crHourGlass;
  try
    Config := TWebDAVConfig.Default;
    Config.BaseURL := ExtractWebDAVBaseURL(edtURL.Text);
    Config.Username := edtUserName.Text;
    Config.Password := edtPassword.Text;
    Config.VerifySSL := chkVerifySSL.Checked;
    Config.TimeoutSec := 10;
    
    Client := TWebDAVClient.Create(Config);
    try
      TestResult := Client.TestConnection;
      if TestResult.Success then
      begin
        UpdateStatus('连接成功！', True);
        Logger.LogInfo('WebDAVCredentialForm', 'Connection test succeeded: ' + edtURL.Text);
      end
      else
      begin
        UpdateStatus('连接失败: ' + TestResult.ErrorMessage, False);
        Logger.LogError('WebDAVCredentialForm', 'Connection test failed: ' + TestResult.ErrorMessage);
      end;
    finally
      Client.Free;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TfrmWebDAVCredential.btnDeleteClick(Sender: TObject);
var
  CredKey: string;
begin
  if edtURL.Text = '' then
  begin
    UpdateStatus('请输入 WebDAV URL', False);
    Exit;
  end;
  
  if MessageDlg('确定要删除此 URL 的保存凭据吗？', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
  begin
    CredKey := GetCredentialKey(edtURL.Text);
    if TCredentialManager.DeleteNetworkCredential(CredKey) then
    begin
      edtUserName.Text := '';
      edtPassword.Text := '';
      UpdateStatus('凭据已删除', True);
      Logger.LogInfo('WebDAVCredentialForm', 'Credential deleted for: ' + edtURL.Text);
    end
    else
    begin
      UpdateStatus('删除凭据失败或凭据不存在', False);
    end;
  end;
end;

class function TfrmWebDAVCredential.EditCredential(const AWebDAVURL: string): Boolean;
var
  Form: TfrmWebDAVCredential;
begin
  Form := TfrmWebDAVCredential.Create(Application);
  try
    Form.FWebDAVURL := AWebDAVURL;
    Form.edtURL.Text := AWebDAVURL;
    
    // 如果是已知 URL，加载凭据
    if AWebDAVURL <> '' then
    begin
      Form.edtURL.ReadOnly := True;
      Form.edtURL.Color := clBtnFace;
      Form.LoadExistingCredential;
    end;
    
    Result := Form.ShowModal = mrOk;
  finally
    Form.Free;
  end;
end;

class function TfrmWebDAVCredential.GetWebDAVCredential(const AURL: string; out UserName, Password: string): Boolean;
var
  CredKey: string;
begin
  CredKey := WEBDAV_CREDENTIAL_PREFIX + ExtractWebDAVBaseURL(AURL);
  Result := TCredentialManager.GetNetworkCredential(CredKey, UserName, Password);
end;

end.
