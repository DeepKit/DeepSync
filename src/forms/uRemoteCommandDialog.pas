unit uRemoteCommandDialog;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Layouts,
  FMX.Controls.Presentation, FMX.Memo, FMX.ScrollBox, FMX.Memo.Types, FMX.Graphics,
  uAppTheme, UniBase.i18n;

type
  TRemoteCommandDialog = class
  public
    class procedure Execute(const ACommands, AHint: string); static;
  end;

implementation

class procedure TRemoteCommandDialog.Execute(const ACommands, AHint: string);
var
  Form: TForm;
  Panel: TRectangle;
  LblTitle: TLabel;
  LblHint: TLabel;
  Memo: TMemo;
  BtnOK: TButton;
begin
  Form := TForm.Create(nil);
  try
    Form.Width := 520;
    Form.Height := 360;
    Form.Position := TFormPosition.ScreenCenter;
    Form.BorderStyle := TFmxFormBorderStyle.Single;
    Form.Caption := T('RemoteCommand.CommandDialogTitle');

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
    LblTitle.Text := T('RemoteCommand.CommandDialogTitle');
    LblTitle.StyledSettings := [];
    LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblTitle.TextSettings.Font.Size := 15;
    LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

    LblHint := TLabel.Create(Form);
    LblHint.Parent := Panel;
    LblHint.Position.X := 16;
    LblHint.Position.Y := 40;
    LblHint.Width := Form.Width - 32;
    LblHint.Height := 20;
    LblHint.Text := AHint;
    LblHint.StyledSettings := [];
    LblHint.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblHint.TextSettings.Font.Size := 12;
    LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;

    Memo := TMemo.Create(Form);
    Memo.Parent := Panel;
    Memo.Position.X := 16;
    Memo.Position.Y := 70;
    Memo.Width := Form.Width - 32;
    Memo.Height := Form.Height - 120;
    Memo.ReadOnly := True;
    Memo.WordWrap := True;
    Memo.ShowScrollBars := True;
    Memo.StyledSettings := [];
    Memo.TextSettings.Font.Family := TAppTheme.FontFamily;
    Memo.TextSettings.Font.Size := 12;
    Memo.TextSettings.FontColor := TAppTheme.TextPrimary;
    Memo.Lines.Text := ACommands;

    BtnOK := TButton.Create(Form);
    BtnOK.Parent := Panel;
    BtnOK.Width := 100;
    BtnOK.Height := 32;
    BtnOK.Position.X := Form.Width - 16 - 100;
    BtnOK.Position.Y := Form.Height - 16 - 32;
    BtnOK.Text := T('Common.OK');
    BtnOK.ModalResult := mrOk;

    Form.ShowModal;
  finally
    Form.Free;
  end;
end;

end.
