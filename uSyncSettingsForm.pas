unit uSyncSettingsForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  System.Win.Registry,
  uSyncDatabase, uAppConfig;

type
  TSettingsChangedProc = reference to procedure;

  TfrmSyncSettings = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlContent: TPanel;
    pnlBottom: TPanel;
    btnSave: TButton;
    btnCancel: TButton;
    grpGeneral: TGroupBox;
    chkMinimizeToTray: TCheckBox;
    chkShowNotifications: TCheckBox;
    chkAutoStart: TCheckBox;
    chkEnableLogging: TCheckBox;
    grpRecycle: TGroupBox;
    lblRetentionDays: TLabel;
    edtRetentionDays: TEdit;
    lblRetentionDaysHint: TLabel;
    lblRetentionDaysDesc: TLabel;
    
    procedure FormCreate(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure FormShow(Sender: TObject);
    
  private
    FDatabase: TSyncDatabase;
    FOnSettingsChanged: TSettingsChangedProc;
    // 动态创建的控件：异步复制开关
    FGrpCopy: TGroupBox;
    FChkUseAsyncCopy: TCheckBox;
    FChkCallbackOnMainThread: TCheckBox;
    procedure LoadSettings;
    procedure SaveSettings;
    procedure SetupAutoStart(AEnable: Boolean);
    
  public
    procedure Initialize(ADatabase: TSyncDatabase);
    property OnSettingsChanged: TSettingsChangedProc read FOnSettingsChanged write FOnSettingsChanged;
  end;

var
  frmSyncSettings: TfrmSyncSettings;

implementation

{$R *.dfm}

procedure TfrmSyncSettings.FormCreate(Sender: TObject);
begin
  // 动态添加“复制与回调”设置
  FGrpCopy := TGroupBox.Create(Self);
  FGrpCopy.Parent := pnlContent;
  FGrpCopy.AlignWithMargins := True;
  FGrpCopy.Align := alTop;
  FGrpCopy.Caption := '复制与回调';
  FGrpCopy.Height := 80;

  FChkUseAsyncCopy := TCheckBox.Create(Self);
  FChkUseAsyncCopy.Parent := FGrpCopy;
  FChkUseAsyncCopy.Left := 12;
  FChkUseAsyncCopy.Top := 24;
  FChkUseAsyncCopy.Caption := '启用异步复制 (UseAsyncCopy)';

  FChkCallbackOnMainThread := TCheckBox.Create(Self);
  FChkCallbackOnMainThread.Parent := FGrpCopy;
  FChkCallbackOnMainThread.Left := 12;
  FChkCallbackOnMainThread.Top := 48;
  FChkCallbackOnMainThread.Caption := '在主线程触发回调 (CallbackOnMainThread)';
end;

procedure TfrmSyncSettings.FormShow(Sender: TObject);
begin
  LoadSettings;
end;

procedure TfrmSyncSettings.Initialize(ADatabase: TSyncDatabase);
begin
  FDatabase := ADatabase;
end;

procedure TfrmSyncSettings.LoadSettings;
const
  RegPath = 'Software\MoveC\syncLocal';
var
  Registry: TRegistry;
begin
  Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, False) then
    begin
      if Registry.ValueExists('MinimizeToTray') then
        chkMinimizeToTray.Checked := Registry.ReadBool('MinimizeToTray')
      else
        chkMinimizeToTray.Checked := True;
      
      if Registry.ValueExists('ShowNotifications') then
        chkShowNotifications.Checked := Registry.ReadBool('ShowNotifications')
      else
        chkShowNotifications.Checked := True;
      
      if Registry.ValueExists('AutoStart') then
        chkAutoStart.Checked := Registry.ReadBool('AutoStart')
      else
        chkAutoStart.Checked := False;
      
      if Registry.ValueExists('EnableLogging') then
        chkEnableLogging.Checked := Registry.ReadBool('EnableLogging')
      else
        chkEnableLogging.Checked := True;
      
      if Registry.ValueExists('RecycleRetentionDays') then
        edtRetentionDays.Text := IntToStr(Registry.ReadInteger('RecycleRetentionDays'))
      else
        edtRetentionDays.Text := '7';
      
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;

  // 从 AppConfig 读取默认的同步任务配置
  try
    FChkUseAsyncCopy.Checked := AppConfig.SyncTaskDefaults.UseAsyncCopy;
    FChkCallbackOnMainThread.Checked := AppConfig.SyncTaskDefaults.CallbackOnMainThread;
  except
    // 忽略异常，保持控件默认状态
  end;
end;

procedure TfrmSyncSettings.SetupAutoStart(AEnable: Boolean);
const
  RunRegPath = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RunRegKey = 'syncLocal';
var
  Registry: TRegistry;
begin
  Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RunRegPath, True) then
    begin
      if AEnable then
        Registry.WriteString(RunRegKey, '"' + ParamStr(0) + '" /silent')
      else
      begin
        if Registry.ValueExists(RunRegKey) then
          Registry.DeleteValue(RunRegKey);
      end;
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;

procedure TfrmSyncSettings.SaveSettings;
const
  RegPath = 'Software\MoveC\syncLocal';
var
  Registry: TRegistry;
begin
  Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, True) then
    begin
      Registry.WriteBool('MinimizeToTray', chkMinimizeToTray.Checked);
      Registry.WriteBool('ShowNotifications', chkShowNotifications.Checked);
      Registry.WriteBool('AutoStart', chkAutoStart.Checked);
      Registry.WriteBool('EnableLogging', chkEnableLogging.Checked);
      Registry.WriteInteger('RecycleRetentionDays', StrToIntDef(edtRetentionDays.Text, 7));
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
  
  // 同步写入 Run 注册表（开机自启）
  SetupAutoStart(chkAutoStart.Checked);
  
  // 将复制相关设置写入 AppConfig 并保存
  try
    var D := AppConfig.SyncTaskDefaults;
    D.UseAsyncCopy := FChkUseAsyncCopy.Checked;
    D.CallbackOnMainThread := FChkCallbackOnMainThread.Checked;
    AppConfig.SyncTaskDefaults := D;
    AppConfig.SaveToFile;
  except
    // 忽略异常
  end;

  // 触发设置变更回调
  if Assigned(FOnSettingsChanged) then
    FOnSettingsChanged();
end;

procedure TfrmSyncSettings.btnSaveClick(Sender: TObject);
begin
  SaveSettings;
  ModalResult := mrOk;
end;

procedure TfrmSyncSettings.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
