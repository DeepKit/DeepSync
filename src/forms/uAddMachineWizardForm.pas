unit uAddMachineWizardForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

// 布局契约（WO-20260925-DeepBase-INT-001 决策 D-1）：本窗体 BorderStyle 虽是
// Sizeable，但 BuildUI 里所有子控件均按绝对坐标摆放，没有 OnResize / Relayout /
// Anchors 重排逻辑。因此**不得**对本窗体调用 BindFormState —— 那会把用户随手
// 拖出的任意尺寸持久化下来，下一次启动时内部布局是破裂的。若要纳入 FormState，
// 先补自适应布局（见该工单 I-7 同类项），再绑定。

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls, FMX.Objects,
  FMX.Layouts, FMX.Edit, FMX.Controls.Presentation, FMX.TabControl,
  uAppTheme, DeepBase.FMX.HB.Controls, DeepBase.FMX.HB.Dialogs;

type
  TAddMachineWizardForm = class(TForm)
  private
    FRoot: TLayout;
    FBackdrop: TRectangle;
    FPanel: TRectangle;
    FTitleLabel: TLabel;
    FSubtitleLabel: TLabel;
    FStepBadge: TLabel;
    FTabControl: TTabControl;
    FTabDeviceID: TTabItem;
    FTabName: TTabItem;
    FDeviceIDLabel: TLabel;
    FDeviceIDEdit: TEdit;
    FPasteButton: TButton;
    FDeviceIDHint: TLabel;
    FDeviceNameLabel: TLabel;
    FDeviceNameEdit: TEdit;
    FDeviceNameHint: TLabel;
    FDeviceAddressLabel: TLabel;
    FDeviceAddressEdit: TEdit;
    FDeviceAddressHint: TLabel;
    FBackButton: TButton;
    FNextButton: TButton;
    FCancelButton: TButton;
    FResultDeviceID: string;
    FResultDeviceName: string;
    FResultAddresses: TArray<string>;
    procedure BuildUI;
    procedure ApplyTheme;
    procedure ApplyLocalizedText;
    procedure UpdateStepState;
    procedure HandlePasteClick(Sender: TObject);
    procedure HandleBackClick(Sender: TObject);
    procedure HandleNextClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    function TryReadClipboardText(out AText: string): Boolean;
    function ValidateDeviceID(const ADeviceID: string): Boolean;
    function BuildDefaultDeviceName(const ADeviceID: string): string;
  public
    constructor Create(AOwner: TComponent); override;
    /// <summary>
    /// 解析向导里的设备地址输入：空串 = dynamic；否则按逗号/分号/空白分隔，
    /// 每项必须是 dynamic 或 TSyncthingAPI 允许的私网直连地址（tcp/quic 字面量）。
    /// 任一项非法即整体失败，不静默丢弃——否则用户以为填了地址，实际仍不可达。
    /// </summary>
    class function ParseAddresses(const AInput: string;
      out AAddresses: TArray<string>): Boolean; static;
    class function Execute(AOwner: TComponent; out ADeviceID, ADeviceName: string;
      out AAddresses: TArray<string>): Boolean;
  end;

implementation

uses
  FMX.Platform, DeepBase.i18n, uI18nText, System.Generics.Collections, uSyncthingAPI;

constructor TAddMachineWizardForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  BorderStyle := TFmxFormBorderStyle.Sizeable;
  Position := TFormPosition.ScreenCenter;
  Width := 620;
  Height := 450;
  Constraints.MinWidth := 520;
  Constraints.MinHeight := 400;
  Caption := Tr('MachineWizard.Title', 'Add Machine');
  BuildUI;
  ApplyTheme;
  ApplyLocalizedText;
  UpdateStepState;
end;

class function TAddMachineWizardForm.ParseAddresses(const AInput: string;
  out AAddresses: TArray<string>): Boolean;
var
  Parts: TArray<string>;
  Part: string;
  Existing: string;
  IsDuplicate: Boolean;
begin
  SetLength(AAddresses, 0);
  Parts := Trim(AInput).Split([',', ';', ' ', #9, #13, #10],
    TStringSplitOptions.ExcludeEmpty);
  if Length(Parts) = 0 then
  begin
    AAddresses := ['dynamic'];
    Exit(True);
  end;

  Result := True;
  for Part in Parts do
  begin
    if not TSyncthingAPI.IsAllowedDeviceAddress(Part) then
      Exit(False);
    IsDuplicate := False;
    for Existing in AAddresses do
      if SameText(Existing, Part) then
      begin
        IsDuplicate := True;
        Break;
      end;
    if not IsDuplicate then
    begin
      SetLength(AAddresses, Length(AAddresses) + 1);
      AAddresses[High(AAddresses)] := Part;
    end;
  end;
end;

class function TAddMachineWizardForm.Execute(AOwner: TComponent; out ADeviceID,
  ADeviceName: string; out AAddresses: TArray<string>): Boolean;
var
  Form: TAddMachineWizardForm;
begin
  ADeviceID := '';
  ADeviceName := '';
  SetLength(AAddresses, 0);
  Form := TAddMachineWizardForm.Create(AOwner);
  try
    Result := Form.ShowModal = mrOk;
    if Result then
    begin
      ADeviceID := Form.FResultDeviceID;
      ADeviceName := Form.FResultDeviceName;
      AAddresses := Form.FResultAddresses;
    end;
  finally
    Form.Free;
  end;
end;

procedure TAddMachineWizardForm.BuildUI;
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
  FTitleLabel.Width := 360;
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
  FSubtitleLabel.Width := 540;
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

  FTabDeviceID := TTabItem.Create(Self);
  FTabDeviceID.Parent := FTabControl;
  FTabDeviceID.Stored := False;

  FTabName := TTabItem.Create(Self);
  FTabName.Parent := FTabControl;
  FTabName.Stored := False;

  FDeviceIDLabel := TLabel.Create(Self);
  FDeviceIDLabel.Parent := FTabDeviceID;
  FDeviceIDLabel.Position.X := 0;
  FDeviceIDLabel.Position.Y := 8;
  FDeviceIDLabel.Width := 240;
  FDeviceIDLabel.Height := 22;
  FDeviceIDLabel.Stored := False;
  FDeviceIDLabel.StyledSettings := [];

  FPasteButton := TButton.Create(Self);
  FPasteButton.Parent := FTabDeviceID;
  FPasteButton.Position.X := 420;
  FPasteButton.Position.Y := 0;
  FPasteButton.Width := 92;
  FPasteButton.Height := 34;
  FPasteButton.Stored := False;
  FPasteButton.OnClick := HandlePasteClick;

  FDeviceIDEdit := TEdit.Create(Self);
  FDeviceIDEdit.Parent := FTabDeviceID;
  FDeviceIDEdit.Align := TAlignLayout.Top;
  FDeviceIDEdit.Margins.Top := 34;
  FDeviceIDEdit.Height := 40;
  FDeviceIDEdit.Stored := False;

  FDeviceIDHint := TLabel.Create(Self);
  FDeviceIDHint.Parent := FTabDeviceID;
  FDeviceIDHint.Align := TAlignLayout.Top;
  FDeviceIDHint.Margins.Top := 12;
  FDeviceIDHint.Height := 56;
  FDeviceIDHint.Stored := False;
  FDeviceIDHint.StyledSettings := [];
  FDeviceIDHint.WordWrap := True;

  FDeviceNameLabel := TLabel.Create(Self);
  FDeviceNameLabel.Parent := FTabName;
  FDeviceNameLabel.Align := TAlignLayout.Top;
  FDeviceNameLabel.Margins.Top := 4;
  FDeviceNameLabel.Height := 22;
  FDeviceNameLabel.Stored := False;
  FDeviceNameLabel.StyledSettings := [];

  FDeviceNameEdit := TEdit.Create(Self);
  FDeviceNameEdit.Parent := FTabName;
  FDeviceNameEdit.Align := TAlignLayout.Top;
  FDeviceNameEdit.Margins.Top := 4;
  FDeviceNameEdit.Height := 38;
  FDeviceNameEdit.Stored := False;

  FDeviceNameHint := TLabel.Create(Self);
  FDeviceNameHint.Parent := FTabName;
  FDeviceNameHint.Align := TAlignLayout.Top;
  FDeviceNameHint.Margins.Top := 6;
  FDeviceNameHint.Height := 40;
  FDeviceNameHint.Stored := False;
  FDeviceNameHint.StyledSettings := [];
  FDeviceNameHint.WordWrap := True;

  FDeviceAddressLabel := TLabel.Create(Self);
  FDeviceAddressLabel.Parent := FTabName;
  FDeviceAddressLabel.Align := TAlignLayout.Top;
  FDeviceAddressLabel.Margins.Top := 6;
  FDeviceAddressLabel.Height := 22;
  FDeviceAddressLabel.Stored := False;
  FDeviceAddressLabel.StyledSettings := [];

  FDeviceAddressEdit := TEdit.Create(Self);
  FDeviceAddressEdit.Parent := FTabName;
  FDeviceAddressEdit.Align := TAlignLayout.Top;
  FDeviceAddressEdit.Margins.Top := 4;
  FDeviceAddressEdit.Height := 38;
  FDeviceAddressEdit.Stored := False;

  FDeviceAddressHint := TLabel.Create(Self);
  FDeviceAddressHint.Parent := FTabName;
  FDeviceAddressHint.Align := TAlignLayout.Top;
  FDeviceAddressHint.Margins.Top := 6;
  FDeviceAddressHint.Height := 56;
  FDeviceAddressHint.Stored := False;
  FDeviceAddressHint.StyledSettings := [];
  FDeviceAddressHint.WordWrap := True;

  FTabControl.ActiveTab := FTabDeviceID;
end;

procedure TAddMachineWizardForm.ApplyTheme;
begin
  FBackdrop.Fill.Color := TAppTheme.BgMain;
  FPanel.Fill.Color := TAppTheme.BgCard;
  FPanel.Stroke.Color := TAppTheme.Border;

  FTitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FTitleLabel.TextSettings.Font.Size := 19;
  FTitleLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FTitleLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FSubtitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FSubtitleLabel.TextSettings.Font.Size := 12;
  FSubtitleLabel.TextSettings.FontColor := TAppTheme.TextSecondary;

  FStepBadge.TextSettings.Font.Family := TAppTheme.FontFamily;
  FStepBadge.TextSettings.Font.Size := 11;
  FStepBadge.TextSettings.Font.Style := [TFontStyle.fsBold];
  FStepBadge.TextSettings.FontColor := TAppTheme.Primary;

  FDeviceIDLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceIDLabel.TextSettings.Font.Size := 13;
  FDeviceIDLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FDeviceIDLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FDeviceIDHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceIDHint.TextSettings.Font.Size := 11;
  FDeviceIDHint.TextSettings.FontColor := TAppTheme.TextMuted;

  FDeviceNameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceNameLabel.TextSettings.Font.Size := 13;
  FDeviceNameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FDeviceNameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FDeviceNameHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceNameHint.TextSettings.Font.Size := 11;
  FDeviceNameHint.TextSettings.FontColor := TAppTheme.TextMuted;

  FDeviceAddressLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceAddressLabel.TextSettings.Font.Size := 13;
  FDeviceAddressLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FDeviceAddressLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FDeviceAddressHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceAddressHint.TextSettings.Font.Size := 11;
  FDeviceAddressHint.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TAddMachineWizardForm.ApplyLocalizedText;
begin
  Caption := Tr('MachineWizard.Title', 'Add Machine');
  FTitleLabel.Text := Tr('MachineWizard.Title', 'Add Machine');
  FDeviceIDLabel.Text := Tr('MachineWizard.DeviceIDLabel', 'Device ID');
  FDeviceIDEdit.TextPrompt := Tr('MachineWizard.DeviceIDPrompt',
    'Paste the remote Syncthing device ID');
  FPasteButton.Text := Tr('MachineWizard.PasteButton', 'Paste');
  FDeviceIDHint.Text := Tr('MachineWizard.DeviceIDHint',
    'Paste the device ID from the other machine. DeepSync will write it to the local Syncthing config first.');
  FDeviceNameLabel.Text := Tr('MachineWizard.DeviceNameLabel', 'Machine Name');
  FDeviceNameEdit.TextPrompt := Tr('MachineWizard.DeviceNamePrompt',
    'Optional. Leave empty to use the default name');
  FDeviceNameHint.Text := Tr('MachineWizard.DeviceNameHint',
    'This name is only for easier recognition in the machine list. On finish, DeepSync will save the machine and test whether the local side can already see its connection state.');
  FDeviceAddressLabel.Text := Tr('MachineWizard.DeviceAddressLabel',
    'Device Address (optional)');
  FDeviceAddressEdit.TextPrompt := Tr('MachineWizard.DeviceAddressPrompt',
    'e.g. tcp://192.168.1.20:22000');
  FDeviceAddressHint.Text := Tr('MachineWizard.DeviceAddressHint',
    'DeepSync runs Syncthing in air-gapped mode: public discovery and relays are off, so the remote device must be reachable on your LAN. Enter one or more private addresses (tcp:// or quic:// with an IP literal), separated by commas. Leave empty to use dynamic.');
  FBackButton.Text := Tr('Common.Back', 'Back');
  FNextButton.Text := Tr('Common.Next', 'Next');
  FCancelButton.Text := Tr('Common.Cancel', 'Cancel');
end;

procedure TAddMachineWizardForm.UpdateStepState;
var
  DeviceID: string;
begin
  DeviceID := Trim(FDeviceIDEdit.Text);
  if FTabControl.ActiveTab = FTabDeviceID then
  begin
    FStepBadge.Text := Tr('MachineWizard.StepOne', 'Step 1 / 2');
    FSubtitleLabel.Text := Tr('MachineWizard.StepOneHint',
      'Confirm the remote device ID first. This is the minimum information needed to add a machine.');
    FBackButton.Visible := False;
    FNextButton.Text := Tr('Common.Next', 'Next');
  end
  else
  begin
    FStepBadge.Text := Tr('MachineWizard.StepTwo', 'Step 2 / 2');
    FSubtitleLabel.Text := TrFmt('MachineWizard.StepTwoHintFmt',
      'Optionally name this machine. If left empty, DeepSync will use the default name "Device %s".',
      [Copy(StringReplace(DeviceID, '-', '', [rfReplaceAll]), 1, 7)]);
    FBackButton.Visible := True;
    FNextButton.Text := Tr('MachineWizard.FinishAndTest', 'Finish and Test');
  end;
end;

procedure TAddMachineWizardForm.HandlePasteClick(Sender: TObject);
var
  Text: string;
begin
  if TryReadClipboardText(Text) then
    FDeviceIDEdit.Text := Trim(Text);
end;

procedure TAddMachineWizardForm.HandleBackClick(Sender: TObject);
begin
  FTabControl.ActiveTab := FTabDeviceID;
  UpdateStepState;
end;

procedure TAddMachineWizardForm.HandleNextClick(Sender: TObject);
var
  DeviceID: string;
  DeviceName: string;
  Addresses: TArray<string>;
begin
  DeviceID := Trim(FDeviceIDEdit.Text);
  if FTabControl.ActiveTab = FTabDeviceID then
  begin
    if not ValidateDeviceID(DeviceID) then
    begin
      THbDialog.ShowInfo(Tr('MachineWizard.Title', 'Add Machine'),
        Tr('MachineWizard.InvalidDeviceID',
          'Invalid device ID format. Please paste the full Syncthing device ID.'));
      Exit;
    end;
    if Trim(FDeviceNameEdit.Text) = '' then
      FDeviceNameEdit.Text := BuildDefaultDeviceName(DeviceID);
    FTabControl.ActiveTab := FTabName;
    UpdateStepState;
    Exit;
  end;

  if not ValidateDeviceID(DeviceID) then
  begin
    THbDialog.ShowInfo(Tr('MachineWizard.Title', 'Add Machine'),
      Tr('MachineWizard.InvalidDeviceID',
        'Invalid device ID format. Please paste the full Syncthing device ID.'));
    FTabControl.ActiveTab := FTabDeviceID;
    UpdateStepState;
    Exit;
  end;

  DeviceName := Trim(FDeviceNameEdit.Text);
  if DeviceName = '' then
    DeviceName := BuildDefaultDeviceName(DeviceID);

  if not ParseAddresses(FDeviceAddressEdit.Text, Addresses) then
  begin
    THbDialog.ShowInfo(Tr('MachineWizard.Title', 'Add Machine'),
      Tr('MachineWizard.InvalidDeviceAddress',
        'Invalid device address. Use "dynamic" or private LAN endpoints such as tcp://192.168.1.20:22000 (tcp/quic with an IP literal, no paths or credentials).'));
    Exit;
  end;

  FResultDeviceID := DeviceID;
  FResultDeviceName := DeviceName;
  FResultAddresses := Addresses;
  ModalResult := mrOk;
end;

procedure TAddMachineWizardForm.HandleCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

function TAddMachineWizardForm.TryReadClipboardText(out AText: string): Boolean;
var
  ClipboardService: IFMXClipboardService;
  ClipboardValue: TValue;
begin
  AText := '';
  Result := TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService);
  if not Result then
    Exit;

  ClipboardValue := ClipboardService.GetClipboard;
  Result := (not ClipboardValue.IsEmpty) and ClipboardValue.IsType<string>;
  if Result then
    AText := ClipboardValue.AsString;
end;

function TAddMachineWizardForm.ValidateDeviceID(const ADeviceID: string): Boolean;
var
  CleanID: string;
begin
  CleanID := StringReplace(Trim(ADeviceID), '-', '', [rfReplaceAll]);
  Result := Length(CleanID) = 56;
end;

function TAddMachineWizardForm.BuildDefaultDeviceName(const ADeviceID: string): string;
var
  CleanID: string;
begin
  CleanID := StringReplace(Trim(ADeviceID), '-', '', [rfReplaceAll]);
  Result := TrFmt('DeviceManager.DeviceDefaultNameFmt', 'Device %s',
    [Copy(CleanID, 1, 7)]);
end;

end.
