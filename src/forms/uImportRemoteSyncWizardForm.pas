unit uImportRemoteSyncWizardForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

// 布局契约（WO-20260925-DeepBase-INT-001 决策 D-1）：本窗体 BorderStyle 虽是
// Sizeable，但 BuildUI 里所有子控件均按绝对坐标摆放，没有 OnResize / Relayout /
// Anchors 重排逻辑。因此**不得**对本窗体调用 BindFormState —— 那会把用户随手
// 拖出的任意尺寸持久化下来，下一次启动时内部布局是破裂的。若要纳入 FormState，
// 先补自适应布局（见该工单 I-7），再绑定。

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls, FMX.Objects,
  FMX.Layouts, FMX.Controls.Presentation, FMX.Memo, FMX.TabControl,
  uAppTheme, DeepBase.FMX.HB.Controls, uRemoteSyncCommand, DeepBase.FMX.HB.Dialogs;

type
  TImportRemoteSyncWizardForm = class(TForm)
  private
    FRoot: TLayout;
    FBackdrop: TRectangle;
    FPanel: TRectangle;
    FTitleLabel: TLabel;
    FSubtitleLabel: TLabel;
    FStepBadge: TLabel;
    FTabControl: TTabControl;
    FTabPaste: TTabItem;
    FTabPreview: TTabItem;
    FCommandLabel: TLabel;
    FCommandMemo: TMemo;
    FPasteButton: TButton;
    FCommandHint: TLabel;
    FPreviewFolderLabel: TLabel;
    FPreviewOwnerLabel: TLabel;
    FPreviewTargetLabel: TLabel;
    FPreviewPathLabel: TLabel;
    FPreviewHintLabel: TLabel;
    FBackButton: TButton;
    FNextButton: TButton;
    FCancelButton: TButton;
    FResultCommand: TRemoteSyncCommand;
    procedure BuildUI;
    procedure ApplyTheme;
    procedure ApplyLocalizedText;
    procedure UpdateStepState;
    procedure HandlePasteClick(Sender: TObject);
    procedure HandleBackClick(Sender: TObject);
    procedure HandleNextClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    function TryReadClipboardText(out AText: string): Boolean;
    function ParseCommandFromInput(out ACommand: TRemoteSyncCommand): Boolean;
    procedure LoadPreview(const ACommand: TRemoteSyncCommand);
    class function ShortDeviceID(const ADeviceID: string): string; static;
  public
    constructor Create(AOwner: TComponent); override;
    class function Execute(AOwner: TComponent; out ACommand: TRemoteSyncCommand): Boolean;
  end;

implementation

uses
  FMX.Platform, DeepBase.i18n, System.StrUtils;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

constructor TImportRemoteSyncWizardForm.Create(AOwner: TComponent);
var
  ClipboardText: string;
begin
  inherited CreateNew(AOwner);
  BorderStyle := TFmxFormBorderStyle.Sizeable;
  Position := TFormPosition.ScreenCenter;
  Width := 700;
  Height := 460;
  Constraints.MinWidth := 620;
  Constraints.MinHeight := 400;
  Caption := Tr('RemoteCommand.ImportWizardTitle', 'Import Remote Sync');
  BuildUI;
  ApplyTheme;
  ApplyLocalizedText;
  UpdateStepState;

  if TryReadClipboardText(ClipboardText) and (Trim(ClipboardText) <> '') then
    FCommandMemo.Lines.Text := ClipboardText;
end;

class function TImportRemoteSyncWizardForm.Execute(AOwner: TComponent;
  out ACommand: TRemoteSyncCommand): Boolean;
var
  Form: TImportRemoteSyncWizardForm;
begin
  FillChar(ACommand, SizeOf(ACommand), 0);
  Form := TImportRemoteSyncWizardForm.Create(AOwner);
  try
    Result := Form.ShowModal = mrOk;
    if Result then
      ACommand := Form.FResultCommand;
  finally
    Form.Free;
  end;
end;

procedure TImportRemoteSyncWizardForm.BuildUI;
var
  ButtonBar: THbFlexPanel;
  ContentLayout: TLayout;
begin
  FRoot := TLayout.Create(Self);
  FRoot.Parent := Self;
  FRoot.Align := TAlignLayout.Client;
  FRoot.Stored := False;

  FBackdrop := TRectangle.Create(Self);
  FBackdrop.Parent := FRoot;
  FBackdrop.Align := TAlignLayout.Client;
  FBackdrop.Stored := False;
  FBackdrop.Stroke.Kind := TBrushKind.None;

  FPanel := TRectangle.Create(Self);
  FPanel.Parent := FRoot;
  FPanel.Align := TAlignLayout.Client;
  FPanel.Margins.Left := 18;
  FPanel.Margins.Top := 18;
  FPanel.Margins.Right := 18;
  FPanel.Margins.Bottom := 18;
  FPanel.Stored := False;
  FPanel.XRadius := 14;
  FPanel.YRadius := 14;

  FTitleLabel := TLabel.Create(Self);
  FTitleLabel.Parent := FPanel;
  FTitleLabel.Position.X := 24;
  FTitleLabel.Position.Y := 20;
  FTitleLabel.Width := 420;
  FTitleLabel.Height := 28;
  FTitleLabel.Stored := False;
  FTitleLabel.StyledSettings := [];

  FStepBadge := TLabel.Create(Self);
  FStepBadge.Parent := FPanel;
  FStepBadge.Align := TAlignLayout.Right;
  FStepBadge.Margins.Top := 20;
  FStepBadge.Margins.Right := 24;
  FStepBadge.Width := 120;
  FStepBadge.Height := 24;
  FStepBadge.Stored := False;
  FStepBadge.StyledSettings := [];
  FStepBadge.TextSettings.HorzAlign := TTextAlign.Center;
  FStepBadge.TextSettings.VertAlign := TTextAlign.Center;

  FSubtitleLabel := TLabel.Create(Self);
  FSubtitleLabel.Parent := FPanel;
  FSubtitleLabel.Position.X := 24;
  FSubtitleLabel.Position.Y := 52;
  FSubtitleLabel.Width := 620;
  FSubtitleLabel.Height := 38;
  FSubtitleLabel.Stored := False;
  FSubtitleLabel.StyledSettings := [];
  FSubtitleLabel.WordWrap := True;

  ButtonBar := THbFlexPanel.Create(Self);
  ButtonBar.Parent := FPanel;
  ButtonBar.Align := TAlignLayout.Bottom;
  ButtonBar.Height := 58;
  ButtonBar.Stored := False;
  THbFlexPanel(ButtonBar).Direction := fdHorizontal;
  THbFlexPanel(ButtonBar).Wrap := False;
  THbFlexPanel(ButtonBar).ContentPadding := 10;
  THbFlexPanel(ButtonBar).Gap := 8;

  FCancelButton := TButton.Create(Self);
  FCancelButton.Parent := ButtonBar;
  FCancelButton.Width := 96;
  FCancelButton.Height := 36;
  FCancelButton.Stored := False;
  FCancelButton.OnClick := HandleCancelClick;

  FNextButton := TButton.Create(Self);
  FNextButton.Parent := ButtonBar;
  FNextButton.Width := 118;
  FNextButton.Height := 36;
  FNextButton.Stored := False;
  FNextButton.OnClick := HandleNextClick;

  FBackButton := TButton.Create(Self);
  FBackButton.Parent := ButtonBar;
  FBackButton.Width := 92;
  FBackButton.Height := 36;
  FBackButton.Stored := False;
  FBackButton.OnClick := HandleBackClick;

  ContentLayout := TLayout.Create(Self);
  ContentLayout.Parent := FPanel;
  ContentLayout.Align := TAlignLayout.Client;
  ContentLayout.Margins.Left := 24;
  ContentLayout.Margins.Top := 96;
  ContentLayout.Margins.Right := 24;
  ContentLayout.Margins.Bottom := 8;
  ContentLayout.Stored := False;

  FTabControl := TTabControl.Create(Self);
  FTabControl.Parent := ContentLayout;
  FTabControl.Align := TAlignLayout.Client;
  FTabControl.Stored := False;
  FTabControl.TabPosition := TTabPosition.None;

  FTabPaste := TTabItem.Create(Self);
  FTabPaste.Parent := FTabControl;
  FTabPaste.Stored := False;

  FTabPreview := TTabItem.Create(Self);
  FTabPreview.Parent := FTabControl;
  FTabPreview.Stored := False;

  FCommandLabel := TLabel.Create(Self);
  FCommandLabel.Parent := FTabPaste;
  FCommandLabel.Align := TAlignLayout.Top;
  FCommandLabel.Height := 26;
  FCommandLabel.Stored := False;
  FCommandLabel.StyledSettings := [];

  FPasteButton := TButton.Create(Self);
  FPasteButton.Parent := FTabPaste;
  FPasteButton.Align := TAlignLayout.Top;
  FPasteButton.Margins.Top := 8;
  FPasteButton.Width := 140;
  FPasteButton.Height := 34;
  FPasteButton.Stored := False;
  FPasteButton.OnClick := HandlePasteClick;

  FCommandMemo := TMemo.Create(Self);
  FCommandMemo.Parent := FTabPaste;
  FCommandMemo.Align := TAlignLayout.Client;
  FCommandMemo.Margins.Top := 10;
  FCommandMemo.Stored := False;
  FCommandMemo.WordWrap := True;

  FCommandHint := TLabel.Create(Self);
  FCommandHint.Parent := FTabPaste;
  FCommandHint.Align := TAlignLayout.Bottom;
  FCommandHint.Height := 52;
  FCommandHint.Stored := False;
  FCommandHint.StyledSettings := [];
  FCommandHint.WordWrap := True;

  FPreviewFolderLabel := TLabel.Create(Self);
  FPreviewFolderLabel.Parent := FTabPreview;
  FPreviewFolderLabel.Align := TAlignLayout.Top;
  FPreviewFolderLabel.Height := 34;
  FPreviewFolderLabel.Stored := False;
  FPreviewFolderLabel.StyledSettings := [];

  FPreviewOwnerLabel := TLabel.Create(Self);
  FPreviewOwnerLabel.Parent := FTabPreview;
  FPreviewOwnerLabel.Align := TAlignLayout.Top;
  FPreviewOwnerLabel.Height := 30;
  FPreviewOwnerLabel.Margins.Top := 8;
  FPreviewOwnerLabel.Stored := False;
  FPreviewOwnerLabel.StyledSettings := [];

  FPreviewTargetLabel := TLabel.Create(Self);
  FPreviewTargetLabel.Parent := FTabPreview;
  FPreviewTargetLabel.Align := TAlignLayout.Top;
  FPreviewTargetLabel.Height := 30;
  FPreviewTargetLabel.Stored := False;
  FPreviewTargetLabel.StyledSettings := [];

  FPreviewPathLabel := TLabel.Create(Self);
  FPreviewPathLabel.Parent := FTabPreview;
  FPreviewPathLabel.Align := TAlignLayout.Top;
  FPreviewPathLabel.Height := 56;
  FPreviewPathLabel.Stored := False;
  FPreviewPathLabel.StyledSettings := [];
  FPreviewPathLabel.WordWrap := True;

  FPreviewHintLabel := TLabel.Create(Self);
  FPreviewHintLabel.Parent := FTabPreview;
  FPreviewHintLabel.Align := TAlignLayout.Top;
  FPreviewHintLabel.Height := 84;
  FPreviewHintLabel.Margins.Top := 10;
  FPreviewHintLabel.Stored := False;
  FPreviewHintLabel.StyledSettings := [];
  FPreviewHintLabel.WordWrap := True;
end;

procedure TImportRemoteSyncWizardForm.ApplyTheme;
begin
  FBackdrop.Fill.Color := TAppTheme.BgMain;
  FPanel.Fill.Color := TAppTheme.BgCard;
  FPanel.Stroke.Color := TAppTheme.Border;
  FPanel.Stroke.Thickness := 1;

  FTitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FTitleLabel.TextSettings.Font.Size := 18;
  FTitleLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FTitleLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FSubtitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FSubtitleLabel.TextSettings.Font.Size := 12;
  FSubtitleLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  FStepBadge.TextSettings.Font.Family := TAppTheme.FontFamily;
  FStepBadge.TextSettings.Font.Size := 11;
  FStepBadge.TextSettings.FontColor := TAppTheme.TextOnPrimary;

  FCommandLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FCommandLabel.TextSettings.Font.Size := 13;
  FCommandLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FCommandLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FCommandMemo.StyledSettings := [];
  FCommandMemo.TextSettings.Font.Family := TAppTheme.FontFamily;
  FCommandMemo.TextSettings.Font.Size := 12;
  FCommandMemo.TextSettings.FontColor := TAppTheme.TextPrimary;

  FCommandHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FCommandHint.TextSettings.Font.Size := 11;
  FCommandHint.TextSettings.FontColor := TAppTheme.TextMuted;

  FPreviewFolderLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FPreviewFolderLabel.TextSettings.Font.Size := 15;
  FPreviewFolderLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FPreviewFolderLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FPreviewOwnerLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FPreviewOwnerLabel.TextSettings.Font.Size := 12;
  FPreviewOwnerLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  FPreviewTargetLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FPreviewTargetLabel.TextSettings.Font.Size := 12;
  FPreviewTargetLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  FPreviewPathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FPreviewPathLabel.TextSettings.Font.Size := 12;
  FPreviewPathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  FPreviewHintLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FPreviewHintLabel.TextSettings.Font.Size := 11;
  FPreviewHintLabel.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TImportRemoteSyncWizardForm.ApplyLocalizedText;
begin
  FTitleLabel.Text := Tr('RemoteCommand.ImportWizardTitle', 'Import Remote Sync');
  FCommandLabel.Text := Tr('RemoteCommand.ImportWizardCommand', 'Paste the remote sync command');
  FPasteButton.Text := Tr('Common.Paste', 'Paste');
  FCommandHint.Text := Tr('RemoteCommand.ImportWizardHint',
    'Paste the full command from the other machine. The wizard will validate it first, then show a preview before import.');
  FCancelButton.Text := Tr('Common.Cancel', 'Cancel');
  UpdateStepState;
end;

procedure TImportRemoteSyncWizardForm.UpdateStepState;
begin
  if FTabControl.ActiveTab = FTabPaste then
  begin
    FSubtitleLabel.Text := Tr('RemoteCommand.ImportWizardStep1Hint',
      'Step 1: paste or confirm the command from the other machine.');
    FStepBadge.Text := Tr('Common.Step1Of2', 'Step 1/2');
    FStepBadge.TextSettings.FontColor := TAppTheme.TextOnPrimary;
    FBackButton.Enabled := False;
    FNextButton.Text := Tr('Common.Next', 'Next');
  end
  else
  begin
    FSubtitleLabel.Text := Tr('RemoteCommand.ImportWizardStep2Hint',
      'Step 2: confirm the target folder and machine IDs, then import and start the remote sync.');
    FStepBadge.Text := Tr('Common.Step2Of2', 'Step 2/2');
    FStepBadge.TextSettings.FontColor := TAppTheme.TextOnPrimary;
    FBackButton.Enabled := True;
    FNextButton.Text := Tr('RemoteCommand.ImportNow', 'Import Now');
  end;
end;

function TImportRemoteSyncWizardForm.TryReadClipboardText(out AText: string): Boolean;
var
  ClipboardService: IFMXClipboardService;
  ClipboardValue: TValue;
begin
  AText := '';
  Result := TPlatformServices.Current.SupportsPlatformService(
    IFMXClipboardService, ClipboardService);
  if not Result then
    Exit;

  ClipboardValue := ClipboardService.GetClipboard;
  if ClipboardValue.IsType<string> then
    AText := ClipboardValue.AsString;
end;

function TImportRemoteSyncWizardForm.ParseCommandFromInput(
  out ACommand: TRemoteSyncCommand): Boolean;
var
  RawText: string;
begin
  FillChar(ACommand, SizeOf(ACommand), 0);
  RawText := Trim(FCommandMemo.Lines.Text);
  if RawText = '' then
  begin
    THbDialog.ShowInfo(Tr('RemoteCommand.ImportWizardTitle', 'Import Remote Sync'),
      Tr('RemoteCommand.ClipboardEmpty', 'Clipboard does not contain a sync command'));
    Exit(False);
  end;

  Result := TRemoteSyncCommand.TryParseFromText(RawText, ACommand);
  if not Result then
    THbDialog.ShowInfo(Tr('RemoteCommand.ImportWizardTitle', 'Import Remote Sync'),
      Tr('RemoteCommand.InvalidCommand', 'Invalid or incomplete sync command'));
end;

class function TImportRemoteSyncWizardForm.ShortDeviceID(const ADeviceID: string): string;
begin
  Result := Trim(ADeviceID);
  if Length(Result) > 15 then
    Result := Copy(Result, 1, 12) + '...';
end;

procedure TImportRemoteSyncWizardForm.LoadPreview(const ACommand: TRemoteSyncCommand);
begin
  FPreviewFolderLabel.Text := Tr('RemoteCommand.ImportWizardPreviewFolder', 'Folder') +
    ': ' + IfThen(Trim(ACommand.FolderLabel) <> '', ACommand.FolderLabel, ACommand.FolderID);
  FPreviewOwnerLabel.Text := Tr('RemoteCommand.ImportWizardPreviewOwner', 'Source machine ID') +
    ': ' + ShortDeviceID(ACommand.OwnerDeviceID);
  FPreviewTargetLabel.Text := Tr('RemoteCommand.ImportWizardPreviewTarget', 'Target machine ID') +
    ': ' + ShortDeviceID(ACommand.TargetDeviceID);
  FPreviewPathLabel.Text := Tr('RemoteCommand.ImportWizardPreviewPath', 'Suggested local path') +
    ': ' + ACommand.LocalPath;
  FPreviewHintLabel.Text := Tr('RemoteCommand.ImportWizardPreviewHint',
    'After clicking Import Now, DeepSync will add the source machine if needed, let you confirm sync mode, create the remote sync task, and start it immediately.');
end;

procedure TImportRemoteSyncWizardForm.HandlePasteClick(Sender: TObject);
var
  ClipboardText: string;
begin
  if TryReadClipboardText(ClipboardText) then
    FCommandMemo.Lines.Text := ClipboardText
  else
    THbDialog.ShowInfo(Tr('RemoteCommand.ImportWizardTitle', 'Import Remote Sync'),
      Tr('RemoteCommand.ClipboardNotSupported',
        'Clipboard is not available on this platform'));
end;

procedure TImportRemoteSyncWizardForm.HandleBackClick(Sender: TObject);
begin
  FTabControl.ActiveTab := FTabPaste;
  UpdateStepState;
end;

procedure TImportRemoteSyncWizardForm.HandleNextClick(Sender: TObject);
var
  Command: TRemoteSyncCommand;
begin
  if FTabControl.ActiveTab = FTabPaste then
  begin
    if not ParseCommandFromInput(Command) then
      Exit;
    FResultCommand := Command;
    LoadPreview(Command);
    FTabControl.ActiveTab := FTabPreview;
    UpdateStepState;
    Exit;
  end;

  ModalResult := mrOk;
end;

procedure TImportRemoteSyncWizardForm.HandleCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
