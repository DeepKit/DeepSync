unit uSimpleConfirmDialog;

interface

type
  TSimpleConfirmDialog = class
  public
    class function Execute(const ATitle, AMessage, AConfirmText, ACancelText: string): Boolean; static;
  end;

implementation

uses
  DeepBase.FMX.HB.Dialogs, DeepBase.HB.Dialogs.Types;

class function TSimpleConfirmDialog.Execute(const ATitle, AMessage,
  AConfirmText, ACancelText: string): Boolean;
var
  Options: THbDialogOptions;
  InputValue: string;
begin
  Options := Default(THbDialogOptions);
  Options.Kind := dkConfirm;
  Options.Title := ATitle;
  Options.Summary := AMessage;
  Options.OkCaption := AConfirmText;
  Options.CancelCaption := ACancelText;
  Result := THbDialog.Execute(Options, InputValue) = drOk;
end;

end.
