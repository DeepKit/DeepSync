unit uInitialSyncDialog;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ExtCtrls, System.Win.Registry;

type
  // 首次同步选择
  TInitialSyncChoice = (
    iscMerge,           // 合并文件（保留两边，冲突时保留较新的）
    iscSourceOverwrite, // 源目录优先
    iscTargetOverwrite, // 目标目录优先
    iscSkip             // 跳过首次同步
  );

  TfrmInitialSyncDialog = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblDesc: TLabel;
    pnlContent: TPanel;
    grpOptions: TGroupBox;
    rbMerge: TRadioButton;
    lblMergeDesc: TLabel;
    rbSourceOverwrite: TRadioButton;
    lblSourceDesc: TLabel;
    rbTargetOverwrite: TRadioButton;
    lblTargetDesc: TLabel;
    rbSkip: TRadioButton;
    pnlBottom: TPanel;
    chkRemember: TCheckBox;
    btnOK: TButton;
    btnCancel: TButton;
    procedure FormCreate(Sender: TObject);
    procedure btnOKClick(Sender: TObject);
  private
    FChoice: TInitialSyncChoice;
    FTaskID: Integer;
    procedure SaveRememberChoice;
  public
    property Choice: TInitialSyncChoice read FChoice;
    property TaskID: Integer read FTaskID write FTaskID;
    
    class function GetSavedChoice(TaskID: Integer; out Choice: TInitialSyncChoice): Boolean;
    class procedure ClearSavedChoice(TaskID: Integer);
  end;

var
  frmInitialSyncDialog: TfrmInitialSyncDialog;

implementation

{$R *.dfm}

const
  RegPath = 'Software\MoveC\syncLocal\InitialSync';

procedure TfrmInitialSyncDialog.FormCreate(Sender: TObject);
begin
  FChoice := iscMerge;
  FTaskID := 0;
  rbMerge.Checked := True;
end;

procedure TfrmInitialSyncDialog.btnOKClick(Sender: TObject);
begin
  // 确定用户选择
  if rbMerge.Checked then
    FChoice := iscMerge
  else if rbSourceOverwrite.Checked then
    FChoice := iscSourceOverwrite
  else if rbTargetOverwrite.Checked then
    FChoice := iscTargetOverwrite
  else if rbSkip.Checked then
    FChoice := iscSkip
  else
    FChoice := iscMerge; // 默认
    
  // 如果勾选了"记住我的选择"，保存到注册表
  if chkRemember.Checked then
    SaveRememberChoice;
end;

procedure TfrmInitialSyncDialog.SaveRememberChoice;
var
  Registry: TRegistry;
begin
  if FTaskID <= 0 then Exit;
  
  Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, True) then
    begin
      Registry.WriteInteger('Task_' + IntToStr(FTaskID), Ord(FChoice));
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;

class function TfrmInitialSyncDialog.GetSavedChoice(TaskID: Integer; out Choice: TInitialSyncChoice): Boolean;
var
  Registry: TRegistry;
  ValueName: string;
  ChoiceInt: Integer;
begin
  Result := False;
  Choice := iscMerge;
  
  if TaskID <= 0 then Exit;
  
  Registry := TRegistry.Create(KEY_READ);
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKeyReadOnly(RegPath) then
    begin
      ValueName := 'Task_' + IntToStr(TaskID);
      if Registry.ValueExists(ValueName) then
      begin
        ChoiceInt := Registry.ReadInteger(ValueName);
        if (ChoiceInt >= Ord(Low(TInitialSyncChoice))) and 
           (ChoiceInt <= Ord(High(TInitialSyncChoice))) then
        begin
          Choice := TInitialSyncChoice(ChoiceInt);
          Result := True;
        end;
      end;
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;

class procedure TfrmInitialSyncDialog.ClearSavedChoice(TaskID: Integer);
var
  Registry: TRegistry;
  ValueName: string;
begin
  if TaskID <= 0 then Exit;
  
  Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, False) then
    begin
      ValueName := 'Task_' + IntToStr(TaskID);
      if Registry.ValueExists(ValueName) then
        Registry.DeleteValue(ValueName);
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;

end.
