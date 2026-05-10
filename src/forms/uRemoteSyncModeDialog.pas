unit uRemoteSyncModeDialog;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Layouts,
  FMX.Controls.Presentation, FMX.Graphics,
  uAppTheme, DeepBase.i18n;

type
  TRemoteSyncModeDialog = class
  public
    class function BuildForm(const AOwnerMode: Integer;
      out ARadioSendOnly, ARadioReceiveOnly: TRadioButton): TForm; static;
    class function Execute(const AOwnerMode: Integer; out ASelectedMode: Integer): Boolean; static;
  end;

implementation

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if Result = AKey then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

function GetModeName(const Mode: Integer): string;
begin
  case Mode of
    1: Result := Tr('RemoteTask.SyncTypeSendOnly', 'Send only');
    2: Result := Tr('RemoteTask.SyncTypeReceiveOnly', 'Receive only');
  else
    Result := Tr('RemoteTask.SyncTypeSendReceive', 'Send and receive');
  end;
end;

class function TRemoteSyncModeDialog.BuildForm(const AOwnerMode: Integer;
  out ARadioSendOnly, ARadioReceiveOnly: TRadioButton): TForm;
var
  Panel: TRectangle;
  LblTitle: TLabel;
  LblHint: TLabel;
  LblOwner: TLabel;
  RadioSendReceive: TRadioButton;
  BtnOK: TButton;
  BtnCancel: TButton;
begin
  Result := TForm.CreateNew(nil);
  Result.Width := 420;
  Result.Height := 260;
  Result.Position := TFormPosition.ScreenCenter;
  Result.BorderStyle := TFmxFormBorderStyle.Single;
  Result.Caption := Tr('RemoteCommand.SyncModeTitle', 'Select local sync mode');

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
  LblTitle.Text := Tr('RemoteCommand.SyncModeTitle', 'Select local sync mode');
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
  LblHint.Text := Tr('RemoteCommand.SyncModeHint',
    'Select the local sync mode (can differ from peer)');
  LblHint.StyledSettings := [];
  LblHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblHint.TextSettings.Font.Size := 12;
  LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;

  LblOwner := TLabel.Create(Result);
  LblOwner.Parent := Panel;
  LblOwner.Position.X := 16;
  LblOwner.Position.Y := 62;
  LblOwner.Width := Result.Width - 32;
  LblOwner.Height := 20;
  LblOwner.Text := TrFmt('RemoteCommand.OwnerModeFmt', 'Peer mode: %s',
    [GetModeName(AOwnerMode)]);
  LblOwner.StyledSettings := [];
  LblOwner.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblOwner.TextSettings.Font.Size := 12;
  LblOwner.TextSettings.FontColor := TAppTheme.TextMuted;

  RadioSendReceive := TRadioButton.Create(Result);
  RadioSendReceive.Parent := Panel;
  RadioSendReceive.Position.X := 20;
  RadioSendReceive.Position.Y := 94;
  RadioSendReceive.Width := Result.Width - 40;
  RadioSendReceive.Text := Tr('RemoteTask.SyncTypeSendReceive', 'Send and receive');

  ARadioSendOnly := TRadioButton.Create(Result);
  ARadioSendOnly.Parent := Panel;
  ARadioSendOnly.Position.X := 20;
  ARadioSendOnly.Position.Y := 124;
  ARadioSendOnly.Width := Result.Width - 40;
  ARadioSendOnly.Text := Tr('RemoteTask.SyncTypeSendOnly', 'Send only');

  ARadioReceiveOnly := TRadioButton.Create(Result);
  ARadioReceiveOnly.Parent := Panel;
  ARadioReceiveOnly.Position.X := 20;
  ARadioReceiveOnly.Position.Y := 154;
  ARadioReceiveOnly.Width := Result.Width - 40;
  ARadioReceiveOnly.Text := Tr('RemoteTask.SyncTypeReceiveOnly', 'Receive only');

  case AOwnerMode of
    1: ARadioSendOnly.IsChecked := True;
    2: ARadioReceiveOnly.IsChecked := True;
  else
    RadioSendReceive.IsChecked := True;
  end;

  BtnOK := TButton.Create(Result);
  BtnOK.Parent := Panel;
  BtnOK.Width := 100;
  BtnOK.Height := 32;
  BtnOK.Position.X := Result.Width - 16 - 100 - 110;
  BtnOK.Position.Y := Result.Height - 16 - 32;
  BtnOK.Text := Tr('Common.OK', 'OK');
  BtnOK.ModalResult := mrOk;

  BtnCancel := TButton.Create(Result);
  BtnCancel.Parent := Panel;
  BtnCancel.Width := 100;
  BtnCancel.Height := 32;
  BtnCancel.Position.X := Result.Width - 16 - 100;
  BtnCancel.Position.Y := Result.Height - 16 - 32;
  BtnCancel.Text := Tr('Common.Cancel', 'Cancel');
  BtnCancel.ModalResult := mrCancel;
end;

class function TRemoteSyncModeDialog.Execute(const AOwnerMode: Integer;
  out ASelectedMode: Integer): Boolean;
var
  Form: TForm;
  RadioSendOnly: TRadioButton;
  RadioReceiveOnly: TRadioButton;
begin
  Result := False;
  ASelectedMode := 0;
  Form := BuildForm(AOwnerMode, RadioSendOnly, RadioReceiveOnly);
  try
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
