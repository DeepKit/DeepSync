unit uRemoteSyncModeDialog;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Layouts,
  FMX.Controls.Presentation, FMX.Graphics,
  uAppTheme, UniBase.i18n;

type
  TRemoteSyncModeDialog = class
  public
    class function Execute(const AOwnerMode: Integer; out ASelectedMode: Integer): Boolean; static;
  end;

implementation

function GetModeName(const Mode: Integer): string;
begin
  case Mode of
    1: Result := T('RemoteTask.SyncTypeSendOnly');
    2: Result := T('RemoteTask.SyncTypeReceiveOnly');
  else
    Result := T('RemoteTask.SyncTypeSendReceive');
  end;
end;

class function TRemoteSyncModeDialog.Execute(const AOwnerMode: Integer;
  out ASelectedMode: Integer): Boolean;
var
  Form: TForm;
  Panel: TRectangle;
  LblTitle: TLabel;
  LblHint: TLabel;
  LblOwner: TLabel;
  RadioSendReceive: TRadioButton;
  RadioSendOnly: TRadioButton;
  RadioReceiveOnly: TRadioButton;
  BtnOK: TButton;
  BtnCancel: TButton;
begin
  Result := False;
  ASelectedMode := 0;

  Form := TForm.Create(nil);
  try
    Form.Width := 420;
    Form.Height := 260;
    Form.Position := TFormPosition.ScreenCenter;
    Form.BorderStyle := TFmxFormBorderStyle.Single;
    Form.Caption := T('RemoteCommand.SyncModeTitle');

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
    LblTitle.Text := T('RemoteCommand.SyncModeTitle');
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
    LblHint.Text := T('RemoteCommand.SyncModeHint');
    LblHint.StyledSettings := [];
    LblHint.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblHint.TextSettings.Font.Size := 12;
    LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;

    LblOwner := TLabel.Create(Form);
    LblOwner.Parent := Panel;
    LblOwner.Position.X := 16;
    LblOwner.Position.Y := 62;
    LblOwner.Width := Form.Width - 32;
    LblOwner.Height := 20;
    LblOwner.Text := TFmt('RemoteCommand.OwnerModeFmt', [GetModeName(AOwnerMode)]);
    LblOwner.StyledSettings := [];
    LblOwner.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblOwner.TextSettings.Font.Size := 12;
    LblOwner.TextSettings.FontColor := TAppTheme.TextMuted;

    RadioSendReceive := TRadioButton.Create(Form);
    RadioSendReceive.Parent := Panel;
    RadioSendReceive.Position.X := 20;
    RadioSendReceive.Position.Y := 94;
    RadioSendReceive.Width := Form.Width - 40;
    RadioSendReceive.Text := T('RemoteTask.SyncTypeSendReceive');

    RadioSendOnly := TRadioButton.Create(Form);
    RadioSendOnly.Parent := Panel;
    RadioSendOnly.Position.X := 20;
    RadioSendOnly.Position.Y := 124;
    RadioSendOnly.Width := Form.Width - 40;
    RadioSendOnly.Text := T('RemoteTask.SyncTypeSendOnly');

    RadioReceiveOnly := TRadioButton.Create(Form);
    RadioReceiveOnly.Parent := Panel;
    RadioReceiveOnly.Position.X := 20;
    RadioReceiveOnly.Position.Y := 154;
    RadioReceiveOnly.Width := Form.Width - 40;
    RadioReceiveOnly.Text := T('RemoteTask.SyncTypeReceiveOnly');

    case AOwnerMode of
      1: RadioSendOnly.IsChecked := True;
      2: RadioReceiveOnly.IsChecked := True;
    else
      RadioSendReceive.IsChecked := True;
    end;

    BtnOK := TButton.Create(Form);
    BtnOK.Parent := Panel;
    BtnOK.Width := 100;
    BtnOK.Height := 32;
    BtnOK.Position.X := Form.Width - 16 - 100 - 110;
    BtnOK.Position.Y := Form.Height - 16 - 32;
    BtnOK.Text := T('Common.OK');
    BtnOK.ModalResult := mrOk;

    BtnCancel := TButton.Create(Form);
    BtnCancel.Parent := Panel;
    BtnCancel.Width := 100;
    BtnCancel.Height := 32;
    BtnCancel.Position.X := Form.Width - 16 - 100;
    BtnCancel.Position.Y := Form.Height - 16 - 32;
    BtnCancel.Text := T('Common.Cancel');
    BtnCancel.ModalResult := mrCancel;

    if Form.ShowModal = mrOk then
    begin
      if RadioSendOnly.IsChecked then
        ASelectedMode := 1
      else if RadioReceiveOnly.IsChecked then
        ASelectedMode := 2
      else
        ASelectedMode := 0;
      Result := True;
    end;
  finally
    Form.Free;
  end;
end;

end.
