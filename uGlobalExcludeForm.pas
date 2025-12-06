unit uGlobalExcludeForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  System.Win.Registry;

type
  TfrmGlobalExclude = class(TForm)
    lblTitle: TLabel;
    lblHint: TLabel;
    memoRules: TMemo;
    btnOK: TButton;
    btnCancel: TButton;
    procedure FormShow(Sender: TObject);
    procedure btnOKClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
  private
    procedure LoadRulesFromRegistry;
    procedure SaveRulesToRegistry;
  public
    class function EditRules(AOwner: TComponent): Boolean; static;
  end;

var
  frmGlobalExclude: TfrmGlobalExclude;

implementation

{$R *.dfm}

const
  RegPath = 'Software\MoveC\syncLocal';
  RegValue = 'GlobalExcludeRules';

{ TfrmGlobalExclude }

class function TfrmGlobalExclude.EditRules(AOwner: TComponent): Boolean;
var
  F: TfrmGlobalExclude;
begin
  F := TfrmGlobalExclude.Create(AOwner);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

procedure TfrmGlobalExclude.FormShow(Sender: TObject);
begin
  LoadRulesFromRegistry;
end;

procedure TfrmGlobalExclude.LoadRulesFromRegistry;
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKey(RegPath, False) then
    begin
      if R.ValueExists(RegValue) then
        memoRules.Text := R.ReadString(RegValue)
      else
        memoRules.Clear;
      R.CloseKey;
    end
    else
      memoRules.Clear;
  finally
    R.Free;
  end;
end;

procedure TfrmGlobalExclude.SaveRulesToRegistry;
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKey(RegPath, True) then
    begin
      R.WriteString(RegValue, memoRules.Text);
      R.CloseKey;
    end;
  finally
    R.Free;
  end;
end;

procedure TfrmGlobalExclude.btnOKClick(Sender: TObject);
begin
  SaveRulesToRegistry;
  ModalResult := mrOk;
end;

procedure TfrmGlobalExclude.btnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
