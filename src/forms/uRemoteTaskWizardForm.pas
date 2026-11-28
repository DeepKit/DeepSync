unit uRemoteTaskWizardForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

// 布局契约：与 uAddMachineWizardForm 相同——BuildUI 内所有子控件按绝对坐标摆放，
// 没有 OnResize/Relayout 逻辑，因此不得对本窗体调用 BindFormState。

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Math,
  System.Rtti, System.Generics.Collections,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.StdCtrls,
  FMX.Objects, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.Controls.Presentation,
  FMX.TabControl,
  uAppTheme, DeepBase.FMX.HB.Controls, uTaskContracts, uSyncthingModels;

type
  { 向导的数据边界（WO-003 R1）：本机同步服务状态、设备清单、首轮进度一律经宿主
    （TMainForm → Agent Supervisor IPC / 快照）取得。UI 进程不得再直连 syncthing，
    否则与 Agent 各持一份连接形成裂脑。 }
  IRemoteTaskWizardHost = interface
    ['{9E4C1B7A-52D8-4C61-8F03-7A2B5C9E41D0}']
    function SyncServiceReady(out ALocalDeviceID: string;
      out ADetail: string): Boolean;
    function GetDeviceList(out ADevices: TObjectList<TSTDevice>;
      out AError: string): Boolean;
    function AddDevice(const ADeviceID: string; out AError: string): Boolean;
    { AState: error / idle / syncing / unknown；AHasCompletion=False 时
      ACompletion 无意义（首轮任务尚未进入快照或 Agent 未回传百分比）。 }
    function TaskProgress(const AFolderID: string; out AState: string;
      out ACompletion: Double; out AHasCompletion: Boolean): Boolean;
  end;

  { 创建远程任务并启动。由调用方（uMainForm）实现：向导只负责收集参数与展示进度，
    不直接碰 Agent IPC。返回 True 时 AFolderID 带出已创建任务的 folder 标识。 }
  TRemoteTaskWizardCreateFunc = reference to function(
    const ATaskData: TRemoteTaskData; out AFolderID: string): Boolean;

  TRemoteTaskWizardForm = class(TForm)
  private
    // 外壳
    FRoot: TLayout;
    FBackdrop: TRectangle;
    FPanel: TRectangle;
    FTitleLabel: TLabel;
    FSubtitleLabel: TLabel;
    FStepBadge: TLabel;
    FTabControl: TTabControl;
    FBackButton: TButton;
    FNextButton: TButton;
    FCancelButton: TButton;
    FProgressTimer: TTimer;
    // 步骤 1：说明 + 本机服务检测
    FTabIntro: TTabItem;
    FIntroText: TLabel;
    FServiceStateLabel: TLabel;
    FServiceDetailLabel: TLabel;
    FBServiceRetry: TButton;
    // 步骤 2：本地目录
    FTabFolder: TTabItem;
    FTaskNameLabel: TLabel;
    FTaskNameEdit: TEdit;
    FLocalPathLabel: TLabel;
    FLocalPathEdit: TEdit;
    FBrowseLocal: TButton;
    FLocalPathHint: TLabel;
    // 步骤 3：对端设备
    FTabDevices: TTabItem;
    FDeviceIDLabel: TLabel;
    FDeviceIDEdit: TEdit;
    FBPasteDeviceID: TButton;
    FBAddDevice: TButton;
    FDeviceList: TListBox;
    FBManageDevices: TButton;
    FDeviceHint: TLabel;
    // 步骤 4：确认
    FTabConfirm: TTabItem;
    FConfirmText: TLabel;
    // 步骤 5：首轮进度
    FTabProgress: TTabItem;
    FProgressStateLabel: TLabel;
    FProgressPercentLabel: TLabel;
    FProgressHint: TLabel;

    // 状态
    FHost: IRemoteTaskWizardHost;
    FOnOpenDeviceManager: TNotifyEvent;
    FOnCreateTask: TRemoteTaskWizardCreateFunc;
    FServiceReady: Boolean;
    FServiceDetail: string;
    FSelectedDeviceIDs: TList<string>;
    FResultTaskData: TRemoteTaskData;
    FCreatedFolderID: string;

    procedure BuildUI;
    procedure BuildIntroTab;
    procedure BuildFolderTab;
    procedure BuildDevicesTab;
    procedure BuildConfirmTab;
    procedure BuildProgressTab;
    procedure ApplyTheme;
    procedure ApplyLocalizedText;
    procedure UpdateStepState;
    procedure Notify(const AMessage: string);
    procedure RenderTaskProgress;
    procedure RefreshServiceState;
    procedure RefreshDeviceList;
    function ValidateDeviceID(const ADeviceID: string): Boolean;
    function CollectTaskData: TRemoteTaskData;
    procedure EnterProgressStep;
    procedure HandleServiceRetryClick(Sender: TObject);
    procedure HandleBrowseLocalClick(Sender: TObject);
    procedure HandlePasteDeviceIDClick(Sender: TObject);
    procedure HandleAddDeviceClick(Sender: TObject);
    procedure HandleManageDevicesClick(Sender: TObject);
    procedure HandleBackClick(Sender: TObject);
    procedure HandleNextClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    procedure HandleProgressTimer(Sender: TObject);
    function TryReadClipboardText(out AText: string): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    class function Execute(AOwner: TComponent; AHost: IRemoteTaskWizardHost;
      AOnOpenDeviceManager: TNotifyEvent; AOnCreateTask: TRemoteTaskWizardCreateFunc;
      out ATaskData: TRemoteTaskData): Boolean;
  end;

implementation

uses
  FMX.Platform, DeepBase.i18n, DeepBase.FMX.HB.Dialogs;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

constructor TRemoteTaskWizardForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  BorderStyle := TFmxFormBorderStyle.Sizeable;
  Position := TFormPosition.ScreenCenter;
  Width := 660;
  Height := 460;
  Constraints.MinWidth := 560;
  Constraints.MinHeight := 400;
  Caption := Tr('RemoteWizard.Title', '远程同步任务向导');

  FSelectedDeviceIDs := TList<string>.Create;
  FServiceReady := False;
  FServiceDetail := '';
  FCreatedFolderID := '';

  BuildUI;
  ApplyTheme;
  ApplyLocalizedText;
  RefreshServiceState;
  RefreshDeviceList;
  UpdateStepState;
end;

destructor TRemoteTaskWizardForm.Destroy;
begin
  FSelectedDeviceIDs.Free;
  inherited Destroy;
end;

class function TRemoteTaskWizardForm.Execute(AOwner: TComponent;
  AHost: IRemoteTaskWizardHost; AOnOpenDeviceManager: TNotifyEvent;
  AOnCreateTask: TRemoteTaskWizardCreateFunc;
  out ATaskData: TRemoteTaskData): Boolean;
var
  Form: TRemoteTaskWizardForm;
begin
  ATaskData := Default(TRemoteTaskData);
  Form := TRemoteTaskWizardForm.Create(AOwner);
  try
    Form.FHost := AHost;
    Form.FOnOpenDeviceManager := AOnOpenDeviceManager;
    Form.FOnCreateTask := AOnCreateTask;
    // 依赖注入完成后重新检测一次：Create 里宿主还是 nil
    Form.RefreshServiceState;
    Form.RefreshDeviceList;
    Form.UpdateStepState;
    Result := Form.ShowModal = mrOk;
    if Result then
      ATaskData := Form.FResultTaskData;
  finally
    Form.Free;
  end;
end;

procedure TRemoteTaskWizardForm.BuildUI;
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
  FTitleLabel.Width := 380;
  FTitleLabel.Height := 28;
  FTitleLabel.Stored := False;
  FTitleLabel.StyledSettings := [];

  FStepBadge := TLabel.Create(Self);
  FStepBadge.Parent := FPanel;
  FStepBadge.Align := TAlignLayout.Right;
  FStepBadge.Margins.Top := 20;
  FStepBadge.Margins.Right := 24;
  FStepBadge.Width := 130;
  FStepBadge.Height := 24;
  FStepBadge.Stored := False;
  FStepBadge.StyledSettings := [];
  FStepBadge.TextSettings.HorzAlign := TTextAlign.Center;
  FStepBadge.TextSettings.VertAlign := TTextAlign.Center;

  FSubtitleLabel := TLabel.Create(Self);
  FSubtitleLabel.Parent := FPanel;
  FSubtitleLabel.Position.X := 24;
  FSubtitleLabel.Position.Y := 52;
  FSubtitleLabel.Width := 560;
  FSubtitleLabel.Height := 40;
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
  ContentLayout.Margins.Top := 100;
  ContentLayout.Margins.Right := 24;
  ContentLayout.Margins.Bottom := 8;
  ContentLayout.Stored := False;

  FTabControl := TTabControl.Create(Self);
  FTabControl.Parent := ContentLayout;
  FTabControl.Align := TAlignLayout.Client;
  FTabControl.Stored := False;
  FTabControl.TabPosition := TTabPosition.None;

  BuildIntroTab;
  BuildFolderTab;
  BuildDevicesTab;
  BuildConfirmTab;
  BuildProgressTab;

  FTabControl.ActiveTab := FTabIntro;

  FProgressTimer := TTimer.Create(Self);
  FProgressTimer.Enabled := False;
  FProgressTimer.Interval := 1000;
  FProgressTimer.OnTimer := HandleProgressTimer;
end;

procedure TRemoteTaskWizardForm.BuildIntroTab;
begin
  FTabIntro := TTabItem.Create(Self);
  FTabIntro.Parent := FTabControl;
  FTabIntro.Stored := False;

  FIntroText := TLabel.Create(Self);
  FIntroText.Parent := FTabIntro;
  FIntroText.Align := TAlignLayout.Top;
  FIntroText.Margins.Top := 4;
  FIntroText.Height := 92;
  FIntroText.Stored := False;
  FIntroText.StyledSettings := [];
  FIntroText.WordWrap := True;

  FServiceStateLabel := TLabel.Create(Self);
  FServiceStateLabel.Parent := FTabIntro;
  FServiceStateLabel.Align := TAlignLayout.Top;
  FServiceStateLabel.Margins.Top := 8;
  FServiceStateLabel.Height := 24;
  FServiceStateLabel.Stored := False;
  FServiceStateLabel.StyledSettings := [];

  FServiceDetailLabel := TLabel.Create(Self);
  FServiceDetailLabel.Parent := FTabIntro;
  FServiceDetailLabel.Align := TAlignLayout.Top;
  FServiceDetailLabel.Margins.Top := 4;
  FServiceDetailLabel.Height := 48;
  FServiceDetailLabel.Stored := False;
  FServiceDetailLabel.StyledSettings := [];
  FServiceDetailLabel.WordWrap := True;

  FBServiceRetry := TButton.Create(Self);
  FBServiceRetry.Parent := FTabIntro;
  FBServiceRetry.Align := TAlignLayout.Top;
  FBServiceRetry.Margins.Top := 10;
  FBServiceRetry.Height := 32;
  FBServiceRetry.Width := 140;
  FBServiceRetry.Stored := False;
  FBServiceRetry.OnClick := HandleServiceRetryClick;
end;

procedure TRemoteTaskWizardForm.BuildFolderTab;
begin
  FTabFolder := TTabItem.Create(Self);
  FTabFolder.Parent := FTabControl;
  FTabFolder.Stored := False;

  FTaskNameLabel := TLabel.Create(Self);
  FTaskNameLabel.Parent := FTabFolder;
  FTaskNameLabel.Align := TAlignLayout.Top;
  FTaskNameLabel.Margins.Top := 8;
  FTaskNameLabel.Height := 20;
  FTaskNameLabel.Stored := False;
  FTaskNameLabel.StyledSettings := [];

  FTaskNameEdit := TEdit.Create(Self);
  FTaskNameEdit.Parent := FTabFolder;
  FTaskNameEdit.Align := TAlignLayout.Top;
  FTaskNameEdit.Margins.Top := 4;
  FTaskNameEdit.Height := 34;
  FTaskNameEdit.Stored := False;
  FTaskNameEdit.Name := 'EditWizardTaskName';

  FLocalPathLabel := TLabel.Create(Self);
  FLocalPathLabel.Parent := FTabFolder;
  FLocalPathLabel.Align := TAlignLayout.Top;
  FLocalPathLabel.Margins.Top := 14;
  FLocalPathLabel.Height := 20;
  FLocalPathLabel.Stored := False;
  FLocalPathLabel.StyledSettings := [];

  FLocalPathEdit := TEdit.Create(Self);
  FLocalPathEdit.Parent := FTabFolder;
  FLocalPathEdit.Align := TAlignLayout.Top;
  FLocalPathEdit.Margins.Top := 4;
  FLocalPathEdit.Height := 34;
  FLocalPathEdit.Stored := False;
  FLocalPathEdit.Name := 'EditWizardLocalPath';

  FBrowseLocal := TButton.Create(Self);
  FBrowseLocal.Parent := FTabFolder;
  FBrowseLocal.Align := TAlignLayout.Top;
  FBrowseLocal.Margins.Top := 8;
  FBrowseLocal.Height := 32;
  FBrowseLocal.Width := 140;
  FBrowseLocal.Stored := False;
  FBrowseLocal.OnClick := HandleBrowseLocalClick;

  FLocalPathHint := TLabel.Create(Self);
  FLocalPathHint.Parent := FTabFolder;
  FLocalPathHint.Align := TAlignLayout.Top;
  FLocalPathHint.Margins.Top := 12;
  FLocalPathHint.Height := 60;
  FLocalPathHint.Stored := False;
  FLocalPathHint.StyledSettings := [];
  FLocalPathHint.WordWrap := True;
end;

procedure TRemoteTaskWizardForm.BuildDevicesTab;
begin
  FTabDevices := TTabItem.Create(Self);
  FTabDevices.Parent := FTabControl;
  FTabDevices.Stored := False;

  FDeviceIDLabel := TLabel.Create(Self);
  FDeviceIDLabel.Parent := FTabDevices;
  FDeviceIDLabel.Align := TAlignLayout.Top;
  FDeviceIDLabel.Margins.Top := 8;
  FDeviceIDLabel.Height := 20;
  FDeviceIDLabel.Stored := False;
  FDeviceIDLabel.StyledSettings := [];

  FDeviceIDEdit := TEdit.Create(Self);
  FDeviceIDEdit.Parent := FTabDevices;
  FDeviceIDEdit.Align := TAlignLayout.Top;
  FDeviceIDEdit.Margins.Top := 4;
  FDeviceIDEdit.Height := 34;
  FDeviceIDEdit.Stored := False;
  FDeviceIDEdit.Name := 'EditWizardDeviceID';

  FBPasteDeviceID := TButton.Create(Self);
  FBPasteDeviceID.Parent := FTabDevices;
  FBPasteDeviceID.Align := TAlignLayout.Top;
  FBPasteDeviceID.Margins.Top := 6;
  FBPasteDeviceID.Height := 30;
  FBPasteDeviceID.Width := 120;
  FBPasteDeviceID.Stored := False;
  FBPasteDeviceID.OnClick := HandlePasteDeviceIDClick;

  FBAddDevice := TButton.Create(Self);
  FBAddDevice.Parent := FTabDevices;
  FBAddDevice.Align := TAlignLayout.Top;
  FBAddDevice.Margins.Top := 6;
  FBAddDevice.Height := 30;
  FBAddDevice.Width := 160;
  FBAddDevice.Stored := False;
  FBAddDevice.OnClick := HandleAddDeviceClick;

  FDeviceList := TListBox.Create(Self);
  FDeviceList.Parent := FTabDevices;
  FDeviceList.Align := TAlignLayout.Client;
  FDeviceList.Margins.Top := 12;
  FDeviceList.Stored := False;
  FDeviceList.ShowCheckboxes := True;
  FDeviceList.TabStop := False;

  FBManageDevices := TButton.Create(Self);
  FBManageDevices.Parent := FTabDevices;
  FBManageDevices.Align := TAlignLayout.Bottom;
  FBManageDevices.Height := 32;
  FBManageDevices.Width := 200;
  FBManageDevices.Stored := False;
  FBManageDevices.OnClick := HandleManageDevicesClick;

  FDeviceHint := TLabel.Create(Self);
  FDeviceHint.Parent := FTabDevices;
  FDeviceHint.Align := TAlignLayout.Bottom;
  FDeviceHint.Margins.Bottom := 6;
  FDeviceHint.Height := 40;
  FDeviceHint.Stored := False;
  FDeviceHint.StyledSettings := [];
  FDeviceHint.WordWrap := True;
end;

procedure TRemoteTaskWizardForm.BuildConfirmTab;
begin
  FTabConfirm := TTabItem.Create(Self);
  FTabConfirm.Parent := FTabControl;
  FTabConfirm.Stored := False;

  FConfirmText := TLabel.Create(Self);
  FConfirmText.Parent := FTabConfirm;
  FConfirmText.Align := TAlignLayout.Client;
  FConfirmText.Margins.Top := 8;
  FConfirmText.Stored := False;
  FConfirmText.StyledSettings := [];
  FConfirmText.WordWrap := True;
end;

procedure TRemoteTaskWizardForm.BuildProgressTab;
begin
  FTabProgress := TTabItem.Create(Self);
  FTabProgress.Parent := FTabControl;
  FTabProgress.Stored := False;

  FProgressStateLabel := TLabel.Create(Self);
  FProgressStateLabel.Parent := FTabProgress;
  FProgressStateLabel.Align := TAlignLayout.Top;
  FProgressStateLabel.Margins.Top := 12;
  FProgressStateLabel.Height := 26;
  FProgressStateLabel.Stored := False;
  FProgressStateLabel.StyledSettings := [];

  FProgressPercentLabel := TLabel.Create(Self);
  FProgressPercentLabel.Parent := FTabProgress;
  FProgressPercentLabel.Align := TAlignLayout.Top;
  FProgressPercentLabel.Margins.Top := 8;
  FProgressPercentLabel.Height := 40;
  FProgressPercentLabel.Stored := False;
  FProgressPercentLabel.StyledSettings := [];

  FProgressHint := TLabel.Create(Self);
  FProgressHint.Parent := FTabProgress;
  FProgressHint.Align := TAlignLayout.Top;
  FProgressHint.Margins.Top := 16;
  FProgressHint.Height := 80;
  FProgressHint.Stored := False;
  FProgressHint.StyledSettings := [];
  FProgressHint.WordWrap := True;
end;

procedure TRemoteTaskWizardForm.ApplyTheme;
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

  FIntroText.TextSettings.Font.Family := TAppTheme.FontFamily;
  FIntroText.TextSettings.Font.Size := 12;
  FIntroText.TextSettings.FontColor := TAppTheme.TextPrimary;

  FServiceStateLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FServiceStateLabel.TextSettings.Font.Size := 13;
  FServiceStateLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FServiceStateLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FServiceDetailLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FServiceDetailLabel.TextSettings.Font.Size := 11;
  FServiceDetailLabel.TextSettings.FontColor := TAppTheme.TextMuted;

  FTaskNameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FTaskNameLabel.TextSettings.Font.Size := 13;
  FTaskNameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FTaskNameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FLocalPathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FLocalPathLabel.TextSettings.Font.Size := 13;
  FLocalPathLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FLocalPathLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FLocalPathHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FLocalPathHint.TextSettings.Font.Size := 11;
  FLocalPathHint.TextSettings.FontColor := TAppTheme.TextMuted;

  FDeviceIDLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceIDLabel.TextSettings.Font.Size := 13;
  FDeviceIDLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FDeviceIDLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FDeviceHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FDeviceHint.TextSettings.Font.Size := 11;
  FDeviceHint.TextSettings.FontColor := TAppTheme.TextMuted;

  FConfirmText.TextSettings.Font.Family := TAppTheme.FontFamily;
  FConfirmText.TextSettings.Font.Size := 12;
  FConfirmText.TextSettings.FontColor := TAppTheme.TextPrimary;

  FProgressStateLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FProgressStateLabel.TextSettings.Font.Size := 14;
  FProgressStateLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FProgressStateLabel.TextSettings.FontColor := TAppTheme.TextPrimary;

  FProgressPercentLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  FProgressPercentLabel.TextSettings.Font.Size := 22;
  FProgressPercentLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  FProgressPercentLabel.TextSettings.FontColor := TAppTheme.Primary;

  FProgressHint.TextSettings.Font.Family := TAppTheme.FontFamily;
  FProgressHint.TextSettings.Font.Size := 11;
  FProgressHint.TextSettings.FontColor := TAppTheme.TextMuted;
end;

procedure TRemoteTaskWizardForm.ApplyLocalizedText;
begin
  Caption := Tr('RemoteWizard.Title', '远程同步任务向导');
  FTitleLabel.Text := Tr('RemoteWizard.Title', '远程同步任务向导');
  FIntroText.Text := Tr('RemoteWizard.IntroText',
    '远程同步任务通过本机 Syncthing 把一个文件夹与其它机器的文件夹保持同步。' +
    '向导会先确认本机同步服务可用，再让你选择本地目录与对端设备，' +
    '最后创建任务并展示首轮同步进度。');
  FBServiceRetry.Text := Tr('RemoteWizard.RetryService', '重新检测');
  FTaskNameLabel.Text := Tr('RemoteWizard.TaskNameLabel', '任务名称');
  FTaskNameEdit.TextPrompt := Tr('RemoteWizard.TaskNamePrompt', '留空则使用文件夹名称');
  FLocalPathLabel.Text := Tr('RemoteWizard.LocalPathLabel', '要同步的本地文件夹');
  FBrowseLocal.Text := Tr('Common.Browse', '浏览...');
  FLocalPathHint.Text := Tr('RemoteWizard.LocalPathHint',
    '选择一个本地文件夹。它会被加入 Syncthing 的共享文件夹列表，并与对端设备的同名文件夹互相同步。');
  FDeviceIDLabel.Text := Tr('RemoteWizard.DeviceIDLabel', '对端设备 ID');
  FDeviceIDEdit.TextPrompt := Tr('RemoteWizard.DeviceIDPrompt',
    '粘贴对端机器的 Syncthing 设备 ID');
  FBPasteDeviceID.Text := Tr('MachineWizard.PasteButton', '粘贴');
  FBAddDevice.Text := Tr('RemoteWizard.AddDevice', '添加到本机 Syncthing');
  FBManageDevices.Text := Tr('RemoteWizard.ManageDevices', '打开设备管理查找设备');
  FDeviceHint.Text := Tr('RemoteWizard.DeviceHint',
    '勾选要同步的对端设备。找不到设备 ID 时，可在对端机器上打开 DeepSync 的“复制本机ID”。');
  FProgressHint.Text := Tr('RemoteWizard.ProgressHint',
    '首轮同步会在后台继续。你可以稍后在“远程同步任务”页签查看实时进度，或直接关闭本向导。');
  FBackButton.Text := Tr('Common.Back', '上一步');
  FNextButton.Text := Tr('Common.Next', '下一步');
  FCancelButton.Text := Tr('Common.Cancel', '取消');
end;

procedure TRemoteTaskWizardForm.UpdateStepState;
var
  LocalPath: string;
  WizardTaskName: string;
  WizardLocalPath: string;
  StepIndex: Integer;
begin
  StepIndex := 0;
  if FTabControl.ActiveTab = FTabFolder then
    StepIndex := 1
  else if FTabControl.ActiveTab = FTabDevices then
    StepIndex := 2
  else if FTabControl.ActiveTab = FTabConfirm then
    StepIndex := 3
  else if FTabControl.ActiveTab = FTabProgress then
    StepIndex := 4;

  case StepIndex of
    0:
      begin
        FStepBadge.Text := Tr('RemoteWizard.StepOne', '第 1 步 / 共 4 步');
        FSubtitleLabel.Text := Tr('RemoteWizard.StepOneHint',
          '先确认本机同步服务可用，这是创建远程任务的前提。');
        FBackButton.Visible := False;
        FNextButton.Text := Tr('Common.Next', '下一步');
      end;
    1:
      begin
        FStepBadge.Text := Tr('RemoteWizard.StepTwo', '第 2 步 / 共 4 步');
        FSubtitleLabel.Text := Tr('RemoteWizard.StepTwoHint', '选择要同步的本地文件夹并给任务起个名字。');
        FBackButton.Visible := True;
        FNextButton.Text := Tr('Common.Next', '下一步');
      end;
    2:
      begin
        FStepBadge.Text := Tr('RemoteWizard.StepThree', '第 3 步 / 共 4 步');
        FSubtitleLabel.Text := Tr('RemoteWizard.StepThreeHint', '添加并勾选对端设备。');
        FBackButton.Visible := True;
        FNextButton.Text := Tr('Common.Next', '下一步');
      end;
    3:
      begin
        FStepBadge.Text := Tr('RemoteWizard.StepFour', '第 4 步 / 共 4 步');
        LocalPath := Trim(FLocalPathEdit.Text);
        if Trim(FTaskNameEdit.Text) <> '' then
          WizardTaskName := Trim(FTaskNameEdit.Text)
        else
          WizardTaskName := Tr('RemoteWizard.DefaultTaskName', '远程同步');
        if LocalPath <> '' then
          WizardLocalPath := LocalPath
        else
          WizardLocalPath := Tr('RemoteWizard.NotSet', '未设置');
        FConfirmText.Text := TrFmt('RemoteWizard.ConfirmTextFmt',
          '任务：%s' + sLineBreak +
          '本地文件夹：%s' + sLineBreak +
          '对端设备：%d 台' + sLineBreak + sLineBreak +
          '创建后任务会立即启动，首轮同步进度紧随其后展示。',
          [WizardTaskName, WizardLocalPath, FSelectedDeviceIDs.Count]);
        FBackButton.Visible := True;
        FNextButton.Text := Tr('RemoteWizard.CreateAndStart', '创建并启动');
      end;
  else
    begin
      FStepBadge.Text := Tr('RemoteWizard.StepProgress', '首轮同步');
      FSubtitleLabel.Text := Tr('RemoteWizard.StepProgressHint',
        '任务已创建。下面是首轮同步的实时进度。');
      FBackButton.Visible := False;
      FNextButton.Text := Tr('Common.Finish', '完成');
    end;
  end;
end;

procedure TRemoteTaskWizardForm.Notify(const AMessage: string);
begin
  THbDialog.ShowInfo(Tr('RemoteWizard.Title', '远程同步任务向导'), AMessage);
end;

procedure TRemoteTaskWizardForm.RefreshServiceState;
var
  LocalDeviceID: string;
begin
  FServiceReady := False;
  FServiceDetail := '';

  if not Assigned(FHost) then
  begin
    FServiceDetail := Tr('RemoteWizard.ServiceNoHost', '本机同步服务尚未初始化。');
    FServiceStateLabel.Text := Tr('RemoteWizard.ServiceUnknown', '同步服务状态未知');
    Exit;
  end;

  try
    FServiceReady := FHost.SyncServiceReady(LocalDeviceID, FServiceDetail);
    if FServiceReady then
    begin
      FServiceStateLabel.Text := TrFmt('RemoteWizard.ServiceRunningFmt',
        '同步服务运行中（本机 ID: %s）', [Copy(LocalDeviceID, 1, 12) + '...']);
      FServiceStateLabel.TextSettings.FontColor := TAppTheme.StatusRunning;
      Exit;
    end;

    if Trim(FServiceDetail) = '' then
      FServiceDetail := Tr('RemoteWizard.ServiceNotRunningDetail',
        '没有连上本机同步服务。可能它还没启动，或配置目录不对。' +
        '可以先到“机器列表”点刷新触发启动，然后回来重新检测。');
    FServiceStateLabel.Text := Tr('RemoteWizard.ServiceNotRunning', '同步服务未就绪');
    FServiceStateLabel.TextSettings.FontColor := TAppTheme.StatusError;
  except
    on E: Exception do
    begin
      // 失败必须给出明确原因，不能让用户对着一个转圈的界面猜
      FServiceDetail := E.Message;
      FServiceStateLabel.Text := Tr('RemoteWizard.ServiceCheckFailed', '同步服务检测失败');
      FServiceStateLabel.TextSettings.FontColor := TAppTheme.StatusError;
    end;
  end;
end;

procedure TRemoteTaskWizardForm.RefreshDeviceList;
var
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
  Item: TListBoxItem;
  LocalID: string;
  HostError: string;
begin
  FDeviceList.Clear;
  if not Assigned(FHost) then
    Exit;

  Devices := nil;
  if not FHost.GetDeviceList(Devices, HostError) then
  begin
    if Trim(HostError) <> '' then
      FDeviceHint.Text := TrFmt('RemoteWizard.DeviceListFailedFmt',
        '读取设备列表失败：%s', [HostError]);
    Exit;
  end;

  try
    LocalID := '';
    FHost.SyncServiceReady(LocalID, HostError);
    for Device in Devices do
    begin
      if not Assigned(Device) then
        Continue;
      if Trim(Device.DeviceID) = '' then
        Continue;
      // 本机不需要出现在对端列表里
      if (LocalID <> '') and SameText(Trim(Device.DeviceID), LocalID) then
        Continue;

      Item := TListBoxItem.Create(FDeviceList);
      Item.Parent := FDeviceList;
      Item.Stored := False;
      Item.TagString := Trim(Device.DeviceID);
      if Trim(Device.Name) <> '' then
        Item.Text := Device.Name + '  (' + Copy(Trim(Device.DeviceID), 1, 12) + '...)'
      else
        Item.Text := Copy(Trim(Device.DeviceID), 1, 16) + '...';
      Item.IsChecked := FSelectedDeviceIDs.Contains(Trim(Device.DeviceID));
    end;
  finally
    Devices.Free;
  end;
end;

function TRemoteTaskWizardForm.ValidateDeviceID(const ADeviceID: string): Boolean;
var
  CleanID: string;
begin
  CleanID := StringReplace(Trim(ADeviceID), '-', '', [rfReplaceAll]);
  Result := Length(CleanID) = 56;
end;

function TRemoteTaskWizardForm.CollectTaskData: TRemoteTaskData;
var
  TaskName: string;
  LocalPath: string;
  I: Integer;
begin
  LocalPath := Trim(FLocalPathEdit.Text);
  TaskName := Trim(FTaskNameEdit.Text);
  if TaskName = '' then
    TaskName := ExtractFileName(ExcludeTrailingPathDelimiter(LocalPath));
  if TaskName = '' then
    TaskName := Tr('RemoteWizard.DefaultTaskName', '远程同步');

  Result := Default(TRemoteTaskData);
  Result.FolderLabel := TaskName;
  Result.LocalPath := LocalPath;
  Result.SyncType := 0;         // 发送与接收
  Result.VersioningMode := 0;   // 无
  Result.Enabled := True;
  SetLength(Result.DeviceIDs, FSelectedDeviceIDs.Count);
  for I := 0 to FSelectedDeviceIDs.Count - 1 do
    Result.DeviceIDs[I] := FSelectedDeviceIDs[I];
end;

procedure TRemoteTaskWizardForm.RenderTaskProgress;
var
  StateText: string;
  Completion: Double;
  HasCompletion: Boolean;
begin
  if not Assigned(FHost) or (FCreatedFolderID = '') then
    Exit;
  // 首轮进度取自主机侧的远程任务快照（Agent 已把 folder 状态折算成进度），
  // 单次读取失败不打断向导：下一个 tick 会重试。
  if not FHost.TaskProgress(FCreatedFolderID, StateText, Completion, HasCompletion) then
    Exit;

  if SameText(StateText, 'error') then
    FProgressStateLabel.Text := Tr('RemoteWizard.ProgressError', '同步服务报告错误，请检查目录与设备状态')
  else if SameText(StateText, 'idle') then
    FProgressStateLabel.Text := Tr('RemoteWizard.ProgressIdle', '已同步完成')
  else if SameText(StateText, 'syncing') then
    FProgressStateLabel.Text := Tr('RemoteWizard.ProgressScanning', '正在扫描/同步...');

  if HasCompletion then
    FProgressPercentLabel.Text := TrFmt('RemoteWizard.ProgressPercentFmt', '%.0f%%',
      [Completion]);
end;

procedure TRemoteTaskWizardForm.EnterProgressStep;
begin
  FTabControl.ActiveTab := FTabProgress;
  UpdateStepState;
  FProgressStateLabel.Text := Tr('RemoteWizard.ProgressStarting', '正在启动首轮同步...');
  FProgressPercentLabel.Text := '';
  FProgressTimer.Enabled := True;

  // 立即采一次，不用等一个 tick
  RenderTaskProgress;
end;

procedure TRemoteTaskWizardForm.HandleServiceRetryClick(Sender: TObject);
begin
  RefreshServiceState;
  RefreshDeviceList;
  UpdateStepState;
end;

procedure TRemoteTaskWizardForm.HandleBrowseLocalClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  // 与云端任务表单一致的做法：选文件夹内任意文件，取其所在目录
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := Tr('RemoteWizard.SelectLocalFolderDialogTitle', '选择目标文件夹内的任意文件');
    if Dlg.Execute then
      FLocalPathEdit.Text := ExtractFilePath(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TRemoteTaskWizardForm.HandlePasteDeviceIDClick(Sender: TObject);
var
  Text: string;
begin
  if TryReadClipboardText(Text) then
    FDeviceIDEdit.Text := Trim(Text);
end;

procedure TRemoteTaskWizardForm.HandleAddDeviceClick(Sender: TObject);
var
  DeviceID: string;
  HostError: string;
begin
  DeviceID := Trim(FDeviceIDEdit.Text);
  if DeviceID = '' then
  begin
    Notify(Tr('RemoteWizard.EnterDeviceIDFirst', '请先填写对端设备 ID'));
    Exit;
  end;
  if not ValidateDeviceID(DeviceID) then
  begin
    Notify(Tr('RemoteWizard.InvalidDeviceID',
      '设备 ID 格式不正确。请粘贴完整的同步设备 ID。'));
    Exit;
  end;
  if not Assigned(FHost) then
  begin
    Notify(Tr('RemoteWizard.ServiceRequiredForDevice',
      '同步服务未就绪，先把本机同步服务连上再添加设备。'));
    Exit;
  end;

  HostError := '';
  try
    if FHost.AddDevice(DeviceID, HostError) then
    begin
      FDeviceIDEdit.Text := '';
      RefreshDeviceList;
    end
    else
    begin
      if Trim(HostError) = '' then
        HostError := Tr('RemoteWizard.AddDeviceFailed',
          '添加设备失败，请检查设备 ID 后重试。');
      Notify(HostError);
    end;
  except
    on E: Exception do
      Notify(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
  end;
end;

procedure TRemoteTaskWizardForm.HandleManageDevicesClick(Sender: TObject);
begin
  // 设备发现复用主界面的设备管理窗体；刷新发生在它关闭后
  if Assigned(FOnOpenDeviceManager) then
    FOnOpenDeviceManager(Self);
  RefreshDeviceList;
  UpdateStepState;
end;

procedure TRemoteTaskWizardForm.HandleBackClick(Sender: TObject);
begin
  if FTabControl.ActiveTab = FTabFolder then
    FTabControl.ActiveTab := FTabIntro
  else if FTabControl.ActiveTab = FTabDevices then
    FTabControl.ActiveTab := FTabFolder
  else if FTabControl.ActiveTab = FTabConfirm then
    FTabControl.ActiveTab := FTabDevices;
  UpdateStepState;
end;

procedure TRemoteTaskWizardForm.HandleNextClick(Sender: TObject);
var
  Item: TListBoxItem;
  I: Integer;
  FolderID: string;
begin
  if FTabControl.ActiveTab = FTabIntro then
  begin
    if not FServiceReady then
    begin
      Notify(TrFmt('RemoteWizard.ServiceNotReadyBlockFmt',
        '本机同步服务未就绪：%s', [FServiceDetail]));
      Exit;
    end;
    FTabControl.ActiveTab := FTabFolder;
    UpdateStepState;
    Exit;
  end;

  if FTabControl.ActiveTab = FTabFolder then
  begin
    if Trim(FLocalPathEdit.Text) = '' then
    begin
      Notify(Tr('RemoteWizard.SelectLocalFolderFirst', '请先选择要同步的本地文件夹'));
      Exit;
    end;
    FTabControl.ActiveTab := FTabDevices;
    UpdateStepState;
    Exit;
  end;

  if FTabControl.ActiveTab = FTabDevices then
  begin
    // 收集勾选状态
    FSelectedDeviceIDs.Clear;
    for I := 0 to FDeviceList.Count - 1 do
      if FDeviceList.ListItems[I] is TListBoxItem then
      begin
        Item := TListBoxItem(FDeviceList.ListItems[I]);
        if Item.IsChecked and (Trim(Item.TagString) <> '') then
          FSelectedDeviceIDs.Add(Trim(Item.TagString));
      end;

    if FSelectedDeviceIDs.Count = 0 then
    begin
      Notify(Tr('RemoteWizard.SelectDeviceFirst', '请至少勾选一台对端设备'));
      Exit;
    end;
    FTabControl.ActiveTab := FTabConfirm;
    UpdateStepState;
    Exit;
  end;

  if FTabControl.ActiveTab = FTabConfirm then
  begin
    if not Assigned(FOnCreateTask) then
    begin
      Notify(Tr('RemoteWizard.CreateCallbackMissing', '当前环境不支持创建任务。'));
      Exit;
    end;

    FResultTaskData := CollectTaskData;
    FolderID := '';
    if not FOnCreateTask(FResultTaskData, FolderID) then
    begin
      Notify(Tr('RemoteWizard.CreateFailed', '创建远程任务失败，请重试或查看日志。'));
      Exit;
    end;
    FCreatedFolderID := FolderID;
    EnterProgressStep;
    Exit;
  end;

  // 进度步的"下一步"即完成
  ModalResult := mrOk;
end;

procedure TRemoteTaskWizardForm.HandleCancelClick(Sender: TObject);
begin
  FProgressTimer.Enabled := False;
  ModalResult := mrCancel;
end;

procedure TRemoteTaskWizardForm.HandleProgressTimer(Sender: TObject);
begin
  if FTabControl.ActiveTab <> FTabProgress then
    Exit;
  if not Assigned(FHost) then
  begin
    FProgressStateLabel.Text := Tr('RemoteWizard.ServiceNotRunning', '同步服务未就绪');
    Exit;
  end;
  RenderTaskProgress;
end;

function TRemoteTaskWizardForm.TryReadClipboardText(out AText: string): Boolean;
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

end.
