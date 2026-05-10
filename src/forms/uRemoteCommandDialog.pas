unit uRemoteCommandDialog;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.StdCtrls, FMX.Objects, FMX.Layouts,
  FMX.Controls.Presentation, FMX.Memo, FMX.ScrollBox, FMX.Memo.Types, FMX.Graphics,
  FMX.Platform,
  uAppTheme, DeepBase.i18n;

type
  TRemoteCommandDialog = class
  public
    class function BuildForm(const ACommands, AHint: string): TForm; static;
    class procedure Execute(const ACommands, AHint: string); static;
  end;

implementation

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if Result = AKey then
    Result := ADefault;
end;

type
  TRemoteCommandDialogForm = class(TForm)
  private
    FHintLabel: TLabel;
    FMemo: TMemo;
    procedure UpdateHint(const AText: string; const AColor: TAlphaColor);
    procedure HandleCopyClick(Sender: TObject);
    function TryCopyCommandsToClipboard: Boolean;
  end;

procedure TRemoteCommandDialogForm.UpdateHint(const AText: string;
  const AColor: TAlphaColor);
begin
  if not Assigned(FHintLabel) then
    Exit;

  FHintLabel.Text := AText;
  FHintLabel.TextSettings.FontColor := AColor;
end;

function TRemoteCommandDialogForm.TryCopyCommandsToClipboard: Boolean;
var
  ClipboardService: IFMXClipboardService;
begin
  Result := False;
  if (FMemo = nil) or (Trim(FMemo.Lines.Text) = '') then
    Exit;

  Result := TPlatformServices.Current.SupportsPlatformService(
    IFMXClipboardService, ClipboardService);
  if not Result then
    Exit;

  try
    ClipboardService.SetClipboard(TValue.From<string>(FMemo.Lines.Text));
  except
    Result := False;
  end;
end;

procedure TRemoteCommandDialogForm.HandleCopyClick(Sender: TObject);
begin
  if TryCopyCommandsToClipboard then
    UpdateHint(Tr('RemoteCommand.CommandCopied', 'Commands copied to clipboard'),
      TAppTheme.Success)
  else
    UpdateHint(Tr('RemoteCommand.CommandCopyFailed',
      'Failed to copy commands to clipboard'), TAppTheme.Warning);
end;

class function TRemoteCommandDialog.BuildForm(const ACommands, AHint: string): TForm;
var
  DialogForm: TRemoteCommandDialogForm;
  Panel: TRectangle;
  LblTitle: TLabel;
  LblHint: TLabel;
  Memo: TMemo;
  BtnCopy: TButton;
  BtnOK: TButton;
begin
  DialogForm := TRemoteCommandDialogForm.CreateNew(nil);
  Result := DialogForm;
  Result.Width := 520;
  Result.Height := 360;
  Result.Position := TFormPosition.ScreenCenter;
  Result.BorderStyle := TFmxFormBorderStyle.Single;
  Result.Caption := Tr('RemoteCommand.CommandDialogTitle', 'Sync Commands');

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
  LblTitle.Text := Tr('RemoteCommand.CommandDialogTitle', 'Sync Commands');
  LblTitle.StyledSettings := [];
  LblTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblTitle.TextSettings.Font.Size := 15;
  LblTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblTitle.TextSettings.FontColor := TAppTheme.TextPrimary;

  LblHint := TLabel.Create(Result);
  LblHint.Parent := Panel;
  LblHint.Name := 'LblHint';
  LblHint.Position.X := 16;
  LblHint.Position.Y := 40;
  LblHint.Width := Result.Width - 32;
  LblHint.Height := 32;
  LblHint.Text := AHint;
  LblHint.WordWrap := True;
  LblHint.StyledSettings := [];
  LblHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblHint.TextSettings.Font.Size := 12;
  LblHint.TextSettings.FontColor := TAppTheme.TextSecondary;

  Memo := TMemo.Create(Result);
  Memo.Parent := Panel;
  Memo.Name := 'MemoCommands';
  Memo.Position.X := 16;
  Memo.Position.Y := 80;
  Memo.Width := Result.Width - 32;
  Memo.Height := Result.Height - 144;
  Memo.ReadOnly := True;
  Memo.WordWrap := True;
  Memo.ShowScrollBars := True;
  Memo.StyledSettings := [];
  Memo.TextSettings.Font.Family := TAppTheme.FontFamily;
  Memo.TextSettings.Font.Size := 12;
  Memo.TextSettings.FontColor := TAppTheme.TextPrimary;
  Memo.Lines.Text := ACommands;

  BtnCopy := TButton.Create(Result);
  BtnCopy.Parent := Panel;
  BtnCopy.Name := 'BtnCopy';
  BtnCopy.Width := 100;
  BtnCopy.Height := 32;
  BtnCopy.Position.X := Result.Width - 16 - 100 - 110;
  BtnCopy.Position.Y := Result.Height - 16 - 32;
  BtnCopy.Text := Tr('RemoteCommand.CopyButton', 'Copy Again');
  BtnCopy.Enabled := Trim(ACommands) <> '';
  BtnCopy.OnClick := DialogForm.HandleCopyClick;

  BtnOK := TButton.Create(Result);
  BtnOK.Parent := Panel;
  BtnOK.Name := 'BtnOK';
  BtnOK.Width := 100;
  BtnOK.Height := 32;
  BtnOK.Position.X := Result.Width - 16 - 100;
  BtnOK.Position.Y := Result.Height - 16 - 32;
  BtnOK.Text := Tr('Common.OK', 'OK');
  BtnOK.ModalResult := mrOk;

  DialogForm.FHintLabel := LblHint;
  DialogForm.FMemo := Memo;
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
