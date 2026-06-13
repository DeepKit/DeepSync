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
    class function BuildForm(const ATitle, AMessage, AConfirmText, ACancelText: string): TForm; static;
    class function Execute(const ATitle, AMessage, AConfirmText, ACancelText: string): Boolean; static;
  end;

implementation

class function TSimpleConfirmDialog.BuildForm(const ATitle, AMessage,
  AConfirmText, ACancelText: string): TForm;
var
  Panel: TRectangle;
  LblTitle: TLabel;
  LblMessage: TLabel;
  BtnOK: TButton;
  BtnCancel: TButton;
begin
  Result := TForm.CreateNew(nil);
  Result.Width := 420;
  Result.Height := 220;
  Result.Position := TFormPosition.ScreenCenter;
  Result.BorderStyle := TFmxFormBorderStyle.Single;
  Result.Caption := ATitle;

  Panel := TRectangle.Create(Result);
  Panel.Parent := Result;
  Panel.Align := TAlignLayout.Client;
  Panel.Fill.Color := TAppTheme.BgCard;
  Panel.Stroke.Kind := TBrushKind.None;

  LblTitle := TLabel.Create(Result);
  LblTitle.Parent := Panel;
  LblTitle.Position.X := 16;
  LblTitle.Position.Y := 12;
  LblTitle.Width := Result.Width - 32;
  LblTitle.Height := 24;
  LblTitle.Text := ATitle;
  LblTitle.StyledSettings := [];
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 15;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  LblMessage := TLabel.Create(Result);
  LblMessage.Parent := Panel;
  LblMessage.Position.X := 16;
  LblMessage.Position.Y := 44;
  LblMessage.Width := Result.Width - 32;
  LblMessage.Height := 100;
  LblMessage.Text := AMessage;
  LblMessage.WordWrap := True;
  LblMessage.StyledSettings := [];
  LblMessage.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblMessage.TextSettings.Font.Size := 12;
  LblMessage.TextSettings.FontColor := TAppTheme.TextSecondary;

  BtnOK := TButton.Create(Result);
  BtnOK.Parent := Panel;
  BtnOK.Width := 100;
  BtnOK.Height := 32;
  BtnOK.Position.X := Result.Width - 16 - 100 - 110;
  BtnOK.Position.Y := Result.Height - 16 - 32;
  BtnOK.Text := AConfirmText;
  BtnOK.ModalResult := mrOk;

  BtnCancel := TButton.Create(Result);
  BtnCancel.Parent := Panel;
  BtnCancel.Width := 100;
  BtnCancel.Height := 32;
  BtnCancel.Position.X := Result.Width - 16 - 100;
  BtnCancel.Position.Y := Result.Height - 16 - 32;
  BtnCancel.Text := ACancelText;
  BtnCancel.ModalResult := mrCancel;
end;

class function TSimpleConfirmDialog.Execute(const ATitle, AMessage,
  AConfirmText, ACancelText: string): Boolean;
var
  Form: TForm;
begin
  Form := BuildForm(ATitle, AMessage, AConfirmText, ACancelText);
  try
    Result := Form.ShowModal = mrOk;
  finally
    Form.Free;
  end;
end;

end.
