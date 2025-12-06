unit uNetworkCredentialForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  uCredentialManager;

type
  TfrmNetworkCredential = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlContent: TPanel;
    pnlBottom: TPanel;
    btnSave: TButton;
    btnCancel: TButton;
    btnTest: TButton;
    btnDelete: TButton;
    grpCredential: TGroupBox;
    lblPath: TLabel;
    edtPath: TEdit;
    lblDomain: TLabel;
    edtDomain: TEdit;
    lblUserName: TLabel;
    edtUserName: TEdit;
    lblPassword: TLabel;
    edtPassword: TEdit;
    chkShowPassword: TCheckBox;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure btnTestClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
    procedure chkShowPasswordClick(Sender: TObject);
    procedure edtPathChange(Sender: TObject);
  private
    FNetworkPath: string;
    procedure UpdateStatus(const AMsg: string; ASuccess: Boolean);
    procedure LoadExistingCredential;
  public
    class function EditCredential(const ANetworkPath: string): Boolean;
    property NetworkPath: string read FNetworkPath write FNetworkPath;
  end;

var
  frmNetworkCredential: TfrmNetworkCredential;

implementation

{$R *.dfm}

uses
  System.IOUtils, uLogger;

procedure TfrmNetworkCredential.FormCreate(Sender: TObject);
begin
  edtPassword.PasswordChar := '*';
  lblStatus.Caption := '';
end;

procedure TfrmNetworkCredential.edtPathChange(Sender: TObject);
begin
  LoadExistingCredential;
end;

procedure TfrmNetworkCredential.LoadExistingCredential;
var
  UserName, Password: string;
begin
  if edtPath.Text = '' then Exit;
  
  if TCredentialManager.GetNetworkCredential(edtPath.Text, UserName, Password) then
  begin
    // 解析域名和用户名
    var SlashPos := Pos('\', UserName);
    if SlashPos > 0 then
    begin
      edtDomain.Text := Copy(UserName, 1, SlashPos - 1);
      edtUserName.Text := Copy(UserName, SlashPos + 1, MaxInt);
    end
    else
    begin
      edtDomain.Text := '';
      edtUserName.Text := UserName;
    end;
    edtPassword.Text := Password;
    UpdateStatus('已加载保存的凭据', True);
  end
  else
  begin
    edtDomain.Text := '';
    edtUserName.Text := '';
    edtPassword.Text := '';
    UpdateStatus('未找到保存的凭据', False);
  end;
end;

procedure TfrmNetworkCredential.UpdateStatus(const AMsg: string; ASuccess: Boolean);
begin
  lblStatus.Caption := AMsg;
  if ASuccess then
    lblStatus.Font.Color := clGreen
  else
    lblStatus.Font.Color := clRed;
end;

procedure TfrmNetworkCredential.chkShowPasswordClick(Sender: TObject);
begin
  if chkShowPassword.Checked then
    edtPassword.PasswordChar := #0
  else
    edtPassword.PasswordChar := '*';
end;

procedure TfrmNetworkCredential.btnSaveClick(Sender: TObject);
begin
  if edtPath.Text = '' then
  begin
    UpdateStatus('请输入网络路径', False);
    edtPath.SetFocus;
    Exit;
  end;
  
  if edtUserName.Text = '' then
  begin
    UpdateStatus('请输入用户名', False);
    edtUserName.SetFocus;
    Exit;
  end;
  
  if TCredentialManager.SaveNetworkCredential(
    edtPath.Text, edtUserName.Text, edtPassword.Text, edtDomain.Text) then
  begin
    UpdateStatus('凭据已保存', True);
    Logger.LogInfo('NetworkCredentialForm', 'Credential saved for: ' + edtPath.Text);
    ModalResult := mrOk;
  end
  else
  begin
    UpdateStatus('保存凭据失败', False);
    Logger.LogError('NetworkCredentialForm', 'Failed to save credential for: ' + edtPath.Text);
  end;
end;

procedure TfrmNetworkCredential.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TfrmNetworkCredential.btnTestClick(Sender: TObject);
begin
  if edtPath.Text = '' then
  begin
    UpdateStatus('请输入网络路径', False);
    Exit;
  end;
  
  Screen.Cursor := crHourGlass;
  try
    // 先保存临时凭据
    if edtUserName.Text <> '' then
      TCredentialManager.SaveNetworkCredential(
        edtPath.Text, edtUserName.Text, edtPassword.Text, edtDomain.Text);
    
    // 尝试连接
    if TCredentialManager.ConnectWithCredential(edtPath.Text) then
    begin
      // 测试访问
      if TDirectory.Exists(edtPath.Text) then
      begin
        UpdateStatus('连接成功！路径可访问', True);
        Logger.LogInfo('NetworkCredentialForm', 'Connection test succeeded: ' + edtPath.Text);
      end
      else
      begin
        UpdateStatus('已连接，但路径不存在', False);
      end;
    end
    else
    begin
      // 可能没有保存凭据，直接测试路径
      if TDirectory.Exists(edtPath.Text) then
        UpdateStatus('路径可访问（无需凭据）', True)
      else
        UpdateStatus('连接失败，请检查凭据', False);
    end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TfrmNetworkCredential.btnDeleteClick(Sender: TObject);
begin
  if edtPath.Text = '' then
  begin
    UpdateStatus('请输入网络路径', False);
    Exit;
  end;
  
  if MessageDlg('确定要删除此路径的保存凭据吗？', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
  begin
    if TCredentialManager.DeleteNetworkCredential(edtPath.Text) then
    begin
      edtDomain.Text := '';
      edtUserName.Text := '';
      edtPassword.Text := '';
      UpdateStatus('凭据已删除', True);
      Logger.LogInfo('NetworkCredentialForm', 'Credential deleted for: ' + edtPath.Text);
    end
    else
    begin
      UpdateStatus('删除凭据失败', False);
    end;
  end;
end;

class function TfrmNetworkCredential.EditCredential(const ANetworkPath: string): Boolean;
var
  Form: TfrmNetworkCredential;
begin
  Form := TfrmNetworkCredential.Create(Application);
  try
    Form.FNetworkPath := ANetworkPath;
    Form.edtPath.Text := ANetworkPath;
    
    // 如果是已知路径，设为只读
    if ANetworkPath <> '' then
    begin
      Form.edtPath.ReadOnly := True;
      Form.edtPath.Color := clBtnFace;
      Form.LoadExistingCredential;
    end;
    
    Result := Form.ShowModal = mrOk;
  finally
    Form.Free;
  end;
end;

end.
