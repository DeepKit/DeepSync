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
    class function BuildForm(const ACommands, AHint: string): TForm; static;
    class procedure Execute(const ACommands, AHint: string); static;
  end;

implementation

class function TRemoteCommandDialog.BuildForm(const ACommands, AHint: string): TForm;
var
  Panel: TRectangle;
  LblTitle: TLabel;
  LblHint: TLabel;
  Memo: TMemo;
  BtnOK: TButton;
begin
  Result := TForm.Create(nil);
  Result.Width := 520;
  Result.Height := 360;
  Result.Position := TFormPosition.ScreenCenter;
  Result.BorderStyle := TFmxFormBorderStyle.Single;
  Result.Caption := T('RemoteCommand.CommandDialogTitle');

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
  LblTitle.Text := T('RemoteCommand.CommandDialogTitle');
  LblTitle.StyledSettings := [];
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 15;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  LblHint := TLabel.Create(Result);
  LblHint.Parent := Panel;
  LblHint.Position.X := 16;
  LblHint.Position.Y := 40;
  LblHint.Width := Result.Width - 32;
  LblHint.Height := 20;
  LblHint.Text := AHint;
  LblHint.StyledSettings := [];
  LblHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblHint.TextSettings.Font.Size := 12;
  LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;

  Memo := TMemo.Create(Result);
  Memo.Parent := Panel;
  Memo.Position.X := 16;
  Memo.Position.Y := 70;
  Memo.Width := Result.Width - 32;
  Memo.Height := Result.Height - 120;
  Memo.ReadOnly := True;
  Memo.WordWrap := True;
  Memo.ShowScrollBars := True;
  Memo.StyledSettings := [];
  Memo.TextSettings.Font.Family := TAppTheme.FontFamily;
  Memo.TextSettings.Font.Size := 12;
  Memo.TextSettings.FontColor := TAppTheme.TextPrimary;
  Memo.Lines.Text := ACommands;

  BtnOK := TButton.Create(Result);
  BtnOK.Parent := Panel;
  BtnOK.Width := 100;
  BtnOK.Height := 32;
  BtnOK.Position.X := Result.Width - 16 - 100;
  BtnOK.Position.Y := Result.Height - 16 - 32;
  BtnOK.Text := T('Common.OK');
  BtnOK.ModalResult := mrOk;
end;

class procedure TRemoteCommandDialog.Execute(const ACommands, AHint: string);
var
  Form: TForm;
begin
  Form := BuildForm(ACommands, AHint);
  try
    Form.ShowModal;
  finally
    Form.Free;
  end;
end;

end.
