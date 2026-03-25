unit uSimpleConfirmDialog;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Layouts,
  FMX.Controls.Presentation, FMX.Graphics,
  uAppTheme;

type
  TSimpleConfirmDialog = class
  public
    class function Execute(const ATitle, AMessage, AConfirmText, ACancelText: string): Boolean; static;
  end;

implementation

class function TSimpleConfirmDialog.Execute(const ATitle, AMessage,
  AConfirmText, ACancelText: string): Boolean;
var
  Form: TForm;
  Panel: TRectangle;
  LblTitle: TLabel;
  LblMessage: TLabel;
  BtnOK: TButton;
  BtnCancel: TButton;
begin
  Result := False;
  Form := TForm.Create(nil);
  try
    Form.Width := 420;
    Form.Height := 220;
    Form.Position := TFormPosition.ScreenCenter;
    Form.BorderStyle := TFmxFormBorderStyle.Single;
    Form.Caption := ATitle;

    Panel := TRectangle.Create(Form);
    Panel.Parent := Form;
    Panel.Align := TAlignLayout.Client;
    Panel.Fill.Color := TAppTheme.BgCard;
    Panel.Stroke.Kind := TBrushKind.None;

    LblTitle := TLabel.Create(Form);
    LblTitle.Parent := Panel;
    LblTitle.Position.X := 16;
    LblTitle.Position.Y := 12;
    LblTitle.Width := Form.Width - 32;
    LblTitle.Height := 24;
    LblTitle.Text := ATitle;
    LblTitle.StyledSettings := [];
    LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblTitle.TextSettings.Font.Size := 15;
    LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

    LblMessage := TLabel.Create(Form);
    LblMessage.Parent := Panel;
    LblMessage.Position.X := 16;
    LblMessage.Position.Y := 44;
    LblMessage.Width := Form.Width - 32;
    LblMessage.Height := 100;
    LblMessage.Text := AMessage;
    LblMessage.WordWrap := True;
    LblMessage.StyledSettings := [];
    LblMessage.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblMessage.TextSettings.Font.Size := 12;
    LblMessage.TextSettings.FontColor := TAppTheme.TextSecondary;

    BtnOK := TButton.Create(Form);
    BtnOK.Parent := Panel;
    BtnOK.Width := 100;
    BtnOK.Height := 32;
    BtnOK.Position.X := Form.Width - 16 - 100 - 110;
    BtnOK.Position.Y := Form.Height - 16 - 32;
    BtnOK.Text := AConfirmText;
    BtnOK.ModalResult := mrOk;

    BtnCancel := TButton.Create(Form);
    BtnCancel.Parent := Panel;
    BtnCancel.Width := 100;
    BtnCancel.Height := 32;
    BtnCancel.Position.X := Form.Width - 16 - 100;
    BtnCancel.Position.Y := Form.Height - 16 - 32;
    BtnCancel.Text := ACancelText;
    BtnCancel.ModalResult := mrCancel;

    Result := Form.ShowModal = mrOk;
  finally
    Form.Free;
  end;
end;

end.
