unit uConflictStrategyForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  System.Win.Registry, uSyncDatabase, uConflictResolver;

type
  // 任务冲突策略配置
  TTaskConflictConfig = record
    DefaultStrategy: TConflictStrategy;
    ContentStrategy: TConflictResolutionStrategy;
    TimestampStrategy: TConflictResolutionStrategy;
    SizeStrategy: TConflictResolutionStrategy;
    AutoResolveEnabled: Boolean;
    KeepBothOnHighSeverity: Boolean;
  end;

  TfrmConflictStrategy = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    pnlBottom: TPanel;
    btnOK: TButton;
    btnCancel: TButton;
    btnReset: TButton;
    pnlMain: TPanel;
    grpDefault: TGroupBox;
    lblDefaultStrategy: TLabel;
    cmbDefaultStrategy: TComboBox;
    lblDefaultHint: TLabel;
    grpByType: TGroupBox;
    lblContentConflict: TLabel;
    cmbContentStrategy: TComboBox;
    lblTimestampConflict: TLabel;
    cmbTimestampStrategy: TComboBox;
    lblSizeConflict: TLabel;
    cmbSizeStrategy: TComboBox;
    grpAuto: TGroupBox;
    chkAutoResolve: TCheckBox;
    chkKeepBothOnHigh: TCheckBox;
    lblAutoHint: TLabel;
    
    procedure FormCreate(Sender: TObject);
    procedure btnOKClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure btnResetClick(Sender: TObject);
    procedure cmbDefaultStrategyChange(Sender: TObject);
    
  private
    FConfig: TTaskConflictConfig;
    procedure InitializeComboBoxes;
    procedure LoadConfig;
    procedure SaveConfig;
    procedure ApplyDefaultToAll;
    
  public
    procedure SetConfig(const AConfig: TTaskConflictConfig);
    function GetConfig: TTaskConflictConfig;
    class function EditConfig(AOwner: TComponent; var AConfig: TTaskConflictConfig): Boolean;
    class function GetDefaultConfig: TTaskConflictConfig;
    class procedure LoadConfigFromRegistry(var AConfig: TTaskConflictConfig);
    class procedure SaveConfigToRegistry(const AConfig: TTaskConflictConfig);
  end;

var
  frmConflictStrategy: TfrmConflictStrategy;

implementation

{$R *.dfm}

const
  RegPath = 'Software\MoveC\syncLocal\ConflictStrategy';

{ TfrmConflictStrategy }

procedure TfrmConflictStrategy.FormCreate(Sender: TObject);
begin
  InitializeComboBoxes;
  FConfig := GetDefaultConfig;
  LoadConfig;
end;

procedure TfrmConflictStrategy.InitializeComboBoxes;
begin
  // 默认策略（简化版，对应 TConflictStrategy）
  cmbDefaultStrategy.Items.Clear;
  cmbDefaultStrategy.Items.Add('源文件优先 - 始终使用源文件覆盖');
  cmbDefaultStrategy.Items.Add('目标文件优先 - 始终保留目标文件');
  cmbDefaultStrategy.Items.Add('较新优先 - 保留修改时间较新的文件');
  cmbDefaultStrategy.Items.Add('询问用户 - 每次冲突都询问');
  cmbDefaultStrategy.ItemIndex := 2; // 默认：较新优先
  
  // 内容冲突策略（详细版，对应 TConflictResolutionStrategy）
  cmbContentStrategy.Items.Clear;
  cmbContentStrategy.Items.Add('源文件优先');
  cmbContentStrategy.Items.Add('目标文件优先');
  cmbContentStrategy.Items.Add('较新优先');
  cmbContentStrategy.Items.Add('较大优先');
  cmbContentStrategy.Items.Add('较小优先');
  cmbContentStrategy.Items.Add('询问用户');
  cmbContentStrategy.Items.Add('保留两者');
  cmbContentStrategy.Items.Add('跳过');
  cmbContentStrategy.Items.Add('自动选择');
  cmbContentStrategy.ItemIndex := 6; // 默认：保留两者
  
  // 时间戳冲突策略
  cmbTimestampStrategy.Items.Assign(cmbContentStrategy.Items);
  cmbTimestampStrategy.ItemIndex := 2; // 默认：较新优先
  
  // 大小冲突策略
  cmbSizeStrategy.Items.Assign(cmbContentStrategy.Items);
  cmbSizeStrategy.ItemIndex := 5; // 默认：询问用户
end;

procedure TfrmConflictStrategy.LoadConfig;
begin
  // 默认策略
  case FConfig.DefaultStrategy of
    csSourcePriority: cmbDefaultStrategy.ItemIndex := 0;
    csTargetPriority: cmbDefaultStrategy.ItemIndex := 1;
    csNewerPriority:  cmbDefaultStrategy.ItemIndex := 2;
    csAskUser:        cmbDefaultStrategy.ItemIndex := 3;
  else
    cmbDefaultStrategy.ItemIndex := 2;
  end;
  
  // 内容冲突
  cmbContentStrategy.ItemIndex := Ord(FConfig.ContentStrategy);
  
  // 时间戳冲突
  cmbTimestampStrategy.ItemIndex := Ord(FConfig.TimestampStrategy);
  
  // 大小冲突
  cmbSizeStrategy.ItemIndex := Ord(FConfig.SizeStrategy);
  
  // 自动解决
  chkAutoResolve.Checked := FConfig.AutoResolveEnabled;
  chkKeepBothOnHigh.Checked := FConfig.KeepBothOnHighSeverity;
end;

procedure TfrmConflictStrategy.SaveConfig;
begin
  // 默认策略
  case cmbDefaultStrategy.ItemIndex of
    0: FConfig.DefaultStrategy := csSourcePriority;
    1: FConfig.DefaultStrategy := csTargetPriority;
    2: FConfig.DefaultStrategy := csNewerPriority;
    3: FConfig.DefaultStrategy := csAskUser;
  else
    FConfig.DefaultStrategy := csNewerPriority;
  end;
  
  // 内容冲突
  FConfig.ContentStrategy := TConflictResolutionStrategy(cmbContentStrategy.ItemIndex);
  
  // 时间戳冲突
  FConfig.TimestampStrategy := TConflictResolutionStrategy(cmbTimestampStrategy.ItemIndex);
  
  // 大小冲突
  FConfig.SizeStrategy := TConflictResolutionStrategy(cmbSizeStrategy.ItemIndex);
  
  // 自动解决
  FConfig.AutoResolveEnabled := chkAutoResolve.Checked;
  FConfig.KeepBothOnHighSeverity := chkKeepBothOnHigh.Checked;
end;

procedure TfrmConflictStrategy.ApplyDefaultToAll;
var
  Strategy: TConflictResolutionStrategy;
begin
  case cmbDefaultStrategy.ItemIndex of
    0: Strategy := crsSourcePriority;
    1: Strategy := crsTargetPriority;
    2: Strategy := crsNewerPriority;
    3: Strategy := crsAskUser;
  else
    Strategy := crsNewerPriority;
  end;
  
  cmbContentStrategy.ItemIndex := Ord(Strategy);
  cmbTimestampStrategy.ItemIndex := Ord(Strategy);
  cmbSizeStrategy.ItemIndex := Ord(Strategy);
end;

procedure TfrmConflictStrategy.cmbDefaultStrategyChange(Sender: TObject);
begin
  // 可选：同步更新所有类型策略
  // ApplyDefaultToAll;
end;

procedure TfrmConflictStrategy.SetConfig(const AConfig: TTaskConflictConfig);
begin
  FConfig := AConfig;
  LoadConfig;
end;

function TfrmConflictStrategy.GetConfig: TTaskConflictConfig;
begin
  SaveConfig;
  Result := FConfig;
end;

procedure TfrmConflictStrategy.btnOKClick(Sender: TObject);
begin
  SaveConfig;
  ModalResult := mrOK;
end;

procedure TfrmConflictStrategy.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TfrmConflictStrategy.btnResetClick(Sender: TObject);
begin
  FConfig := GetDefaultConfig;
  LoadConfig;
end;

class function TfrmConflictStrategy.EditConfig(AOwner: TComponent; var AConfig: TTaskConflictConfig): Boolean;
var
  Frm: TfrmConflictStrategy;
begin
  Frm := TfrmConflictStrategy.Create(AOwner);
  try
    Frm.SetConfig(AConfig);
    Result := Frm.ShowModal = mrOK;
    if Result then
      AConfig := Frm.GetConfig;
  finally
    Frm.Free;
  end;
end;

class function TfrmConflictStrategy.GetDefaultConfig: TTaskConflictConfig;
begin
  Result.DefaultStrategy := csNewerPriority;
  Result.ContentStrategy := crsKeepBoth;
  Result.TimestampStrategy := crsNewerPriority;
  Result.SizeStrategy := crsAskUser;
  Result.AutoResolveEnabled := False;
  Result.KeepBothOnHighSeverity := True;
end;

class procedure TfrmConflictStrategy.LoadConfigFromRegistry(var AConfig: TTaskConflictConfig);
var
  Reg: TRegistry;
begin
  AConfig := GetDefaultConfig;
  
  Reg := TRegistry.Create;
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey(RegPath, False) then
    begin
      if Reg.ValueExists('DefaultStrategy') then
        AConfig.DefaultStrategy := TConflictStrategy(Reg.ReadInteger('DefaultStrategy'));
      if Reg.ValueExists('ContentStrategy') then
        AConfig.ContentStrategy := TConflictResolutionStrategy(Reg.ReadInteger('ContentStrategy'));
      if Reg.ValueExists('TimestampStrategy') then
        AConfig.TimestampStrategy := TConflictResolutionStrategy(Reg.ReadInteger('TimestampStrategy'));
      if Reg.ValueExists('SizeStrategy') then
        AConfig.SizeStrategy := TConflictResolutionStrategy(Reg.ReadInteger('SizeStrategy'));
      if Reg.ValueExists('AutoResolveEnabled') then
        AConfig.AutoResolveEnabled := Reg.ReadBool('AutoResolveEnabled');
      if Reg.ValueExists('KeepBothOnHighSeverity') then
        AConfig.KeepBothOnHighSeverity := Reg.ReadBool('KeepBothOnHighSeverity');
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
end;

class procedure TfrmConflictStrategy.SaveConfigToRegistry(const AConfig: TTaskConflictConfig);
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create;
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey(RegPath, True) then
    begin
      Reg.WriteInteger('DefaultStrategy', Ord(AConfig.DefaultStrategy));
      Reg.WriteInteger('ContentStrategy', Ord(AConfig.ContentStrategy));
      Reg.WriteInteger('TimestampStrategy', Ord(AConfig.TimestampStrategy));
      Reg.WriteInteger('SizeStrategy', Ord(AConfig.SizeStrategy));
      Reg.WriteBool('AutoResolveEnabled', AConfig.AutoResolveEnabled);
      Reg.WriteBool('KeepBothOnHighSeverity', AConfig.KeepBothOnHighSeverity);
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
end;

end.
