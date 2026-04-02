unit uMainForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.StrUtils,
  System.Generics.Collections, System.IOUtils, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.Objects,
  FMX.Layouts, FMX.StdCtrls, FMX.Controls.Presentation, FMX.ScrollBox, FMX.Memo,
  FMX.Effects, FMX.Memo.Types, FMX.ListBox, FMX.Platform, FMX.TabControl,
  uAppTheme, uFrameDeviceCard, uFrameQuickTransmit, uTaskManager,
  uAddMachineWizardForm,
  uImportRemoteSyncWizardForm,
  uDeviceManagerForm, uSettingsForm,
  uSyncthingModels,
  uQuickShareManager, uScreenShareForm, uStatusPanelForm, uStatusPanelFrame,
  uNewRemoteTaskForm, uRemoteSyncCommand, uRemoteCommandDialog, uRemoteSyncModeDialog,
  uSimpleConfirmDialog, uFlashWaitForm, uRemoteProxyTunnel,
  FMX.Ani,
  uNewLocalTaskForm
  {$IFDEF MSWINDOWS}
  , FireDAC.UI.Intf, FireDAC.FMXUI.Wait, FireDAC.Stan.Intf, FireDAC.Comp.UI
  {$ENDIF};

type
  TDeviceViewMode = (dvmCards, dvmList);
  TServiceHealthState = (shPending, shMissing, shStarting, shConnecting, shApiError, shReady);

  TMainForm = class(TForm)
    LayoutRoot: TLayout;
    RectBackground: TRectangle;
    LayoutTopBar: TLayout;
    HeaderRect: TRectangle;
    HeaderShadow: TShadowEffect;
    LblLogo: TLabel;
    LblSelfStatus: TLabel;
    BtnAddDevice: TButton;
    BtnWebDrop: TButton;
    BtnSettings: TButton;
    ScrollBoxDeviceFlow: TVertScrollBox;
    FlowLayoutCards: TFlowLayout;
    OverlayRegion: TLayout;
    LayoutLog: TLayout;
    LogPanel: TRectangle;
    LogPanelShadow: TShadowEffect;
    LblLogTitle: TLabel;
    BtnClearLog: TRectangle;
    LblBtnClearLog: TLabel;
    BtnExportLog: TRectangle;
    LblBtnExportLog: TLabel;
    LogRect: TRectangle;
    MemoLog: TMemo;
    StatusBar: TLayout;
    LblStatusInfo: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnClearLogClick(Sender: TObject);
    procedure BtnExportLogClick(Sender: TObject);
  private
    FDeviceCards: TObjectList<TFrameDeviceCard>;
    FDeviceListBox: TListBox;
    FBtnLocalSync: TButton;
    FBtnPasteRemoteCommand: TButton;
    FSyncTabs: TTabControl;
    FTabLocalSync: TTabItem;
    FTabRemoteSync: TTabItem;
    FMainTabs: TTabControl;
    FTabSyncList: TTabItem;
    FTabMachineList: TTabItem;
    FTabLogWindow: TTabItem;
    FLogTabs: TTabControl;
    FTabLogAll: TTabItem;
    FTabLogSync: TTabItem;
    FTabLogMachine: TTabItem;
    FTabLogScreenShare: TTabItem;
    FTabLogError: TTabItem;
    FMemoLogSync: TMemo;
    FMemoLogMachine: TMemo;
    FMemoLogScreenShare: TMemo;
    FMemoLogError: TMemo;
    FInfoBanner: TRectangle;
    FLblInfoBanner: TLabel;
    FMachinePageLayout: TLayout;
    FMachineActionBar: TLayout;
    FMachineStatusPanel: TRectangle;
    FLblMachineStatusTitle: TLabel;
    FLblMachineStatusSummary: TLabel;
    FBtnMachineAdd: TButton;
    FBtnMachineImport: TButton;
    FTaskPanel: TRectangle;
    FLblTaskTitle: TLabel;
    FLblTaskSummary: TLabel;
    FTaskListBox: TListBox;
    FRemoteTaskPanel: TRectangle;
    FLblRemoteTaskTitle: TLabel;
    FLblRemoteTaskSummary: TLabel;
    FRemoteTaskListBox: TListBox;
    FLogBuffer: TStringList;
    FLocalTaskLogState: TDictionary<string, string>;
    FTaskManager: TTaskManager;
    FQuickShareManager: TQuickShareManager;
    FRemoteProxyRuntime: TRemoteProxyRuntimeManager;
    FBackgroundRefreshTimer: TTimer;
    FScreenShareForm: TScreenShareForm;
    FStatusPanelForm: TStatusPanelForm;
    FFlashWaitForm: TFlashWaitForm;
    FDeviceManagerForm: TDeviceManagerForm;
    FIsDestroying: Boolean;
    FStartupAutoInitQueued: Boolean;
    FTransientActionPending: Boolean;
    FShutdownCloseQueued: Boolean;
    FLastServiceDiagnostic: string;
    FDeviceViewMode: TDeviceViewMode;
    FSelectedDeviceID: string;
    FSelectedDeviceName: string;
    // --- Overlay Integration ---
    FOverlayDimmer: TRectangle;
    FQuickTransmitFrame: TFrameQuickTransmit;
    FOverlayVisible: Boolean;
    FPendingDropFiles: TArray<string>;
    FDeviceCardMap: TDictionary<string, TFrameDeviceCard>;
    FDeviceListItemMap: TDictionary<string, TListBoxItem>;
    FOnlineDeviceCount: Integer;
    {$IFDEF MSWINDOWS}
    FFDGUIxWaitCursor: TFDGUIxWaitCursor;
    {$ENDIF}
    procedure InitializeLanguage;
    procedure InitializeTaskManager;
    procedure InitializeQuickShare;
    procedure CreateBackgroundRefreshTimer;
    function EnsureTaskManagerReady: Boolean;
    function EnsureQuickShareManagerReady: Boolean;
    procedure EnsureRemoteProxyRuntime;
    procedure RefreshRemoteProxyRuntime(const AForceReload: Boolean = False);
    procedure ApplyLocalizedText;
    procedure ApplyTheme;
    procedure ConfigureTopBar;
    procedure CheckSyncthingStatus;
    procedure QueueStartupAutoInitialization;
    procedure QueueStartupDeviceRefresh;
    procedure CreateInfoBanner;
    procedure CreateMainTabs;
    procedure CreateSyncTabs;
    procedure CreateLogTabs;
    function CreateLogMemo(AParent: TFmxObject): TMemo;
    procedure CreateLocalSyncButton;
    procedure CreatePasteRemoteCommandButton;
    procedure CreateTaskPanel;
    procedure CreateRemoteTaskPanel;
    procedure CreateMachineActionBar;
    procedure CreateDeviceListBox;
    procedure CreateMachineStatusPanel;
    procedure LoadDeviceViewMode;
    procedure ApplyDeviceViewMode;
    function IsSyncthingServiceReachable: Boolean;
    function IsSyncthingServiceConnected: Boolean;
    function GetServiceHealthState: TServiceHealthState;
    function GetServiceStateText: string;
    function GetServiceDiagnosticText: string;
    function BuildProxyChainStatusText: string;
    procedure AddDevicePlaceholderActions(AParent: TFmxObject; const ATop: Single);
    procedure GetDevicePlaceholderCopy(out ATitle: string; out AHint: string);
    function GetLocalDeviceID: string;
    function IsLocalDevice(const ADevice: TSTDevice): Boolean;
    function ShouldRefreshForTaskLog(const AMessage: string): Boolean;
    procedure RefreshDeviceCards;
    procedure RefreshLocalTaskList;
    procedure RefreshRemoteTaskList;
    procedure ClearDeviceCards;
    procedure ClearDeviceList;
    procedure ClearTaskList;
    procedure ClearRemoteTaskList;
    procedure AddPlaceholderCard(const ATitle: string = ''; const AHint: string = '');
    procedure AddPlaceholderListItem(const ATitle: string = ''; const AHint: string = '');
    procedure AddTaskListPlaceholder(const AText: string);
    procedure AddRemoteTaskListPlaceholder(const AText: string);
    procedure AddDeviceCard(ADevice: TSTDevice);
    procedure AddDeviceListItem(ADevice: TSTDevice);
    procedure AddLocalTaskListItem(ATask: TOmniTask);
    procedure AddRemoteTaskListItem(ATask: TOmniTask);
    class function GetTaskStatusText(ATask: TOmniTask): string; static;
    class function GetLocalTaskModeText(ATask: TOmniTask): string; static;
    class function GetLocalTaskDirectionText(ATask: TOmniTask): string; static;
    class function GetTaskDisplayFileName(const APath: string): string; static;
    function BuildLocalTaskLogSignature(ATask: TOmniTask; out AMessage: string;
      out ALevel: Integer): string;
    procedure MaybeLogLocalTaskSummary(ATask: TOmniTask);
    procedure UpdateTaskSummary;
    procedure UpdateRemoteTaskSummary;
    procedure UpdateMachineStatusSummary;
    procedure UpdateSelfStatus;
    procedure ShowInfoBanner(const AMessage: string);
    procedure HideInfoBanner;
    procedure AppendLogLine(AMemo: TMemo; const ALine: string);
    function IsSyncLogMessage(const AMessage: string): Boolean;
    function IsMachineLogMessage(const AMessage: string): Boolean;
    function IsScreenShareLogMessage(const AMessage: string): Boolean;
    procedure RefreshCurrentMainTabAsync(const AReason: string = '');
    procedure RefreshCurrentSyncTabAsync(const AReason: string = '');
    procedure PositionStandaloneForm(AForm: TForm; const AOffsetX, AOffsetY: Integer);
    procedure EnsureScreenShareForm;
    procedure EnsureFlashWaitForm;
    procedure ShowFlashWait(const AMessage: string);
    procedure HideFlashWait;
    procedure ExecuteDeferredTransientAction(const AWaitMessage: string;
      const AAction: TThreadProcedure);
    procedure EnsureStatusPanelForm;
    procedure RefreshStatusPanel;
    procedure ShowStatusPanel;
    procedure HideStatusPanel;
    function BuildStatusPanelTasks: TArray<TStatusPanelTaskInfo>;
    function MapTaskStatusToPanelStatus(ATaskStatus: TOmniTaskStatus): TSyncStatus;
    procedure HandleStatusInfoClick(Sender: TObject);
    procedure HandleStatusPanelClose(Sender: TObject);
    procedure HandleStatusPanelQuickText(Sender: TObject);
    procedure HandleStatusPanelQuickImage(Sender: TObject);
    procedure HandleStatusPanelQuickFile(Sender: TObject);
    procedure HandleStatusPanelDrop(Sender: TObject; const Data: TDragObject);
    procedure OpenQuickShareForDevice(const ADeviceID, ADeviceName: string;
      const ADropFiles: TArray<string> = nil);
    procedure OpenScreenShareForDevice(const ADeviceID, ADeviceName: string);
    procedure OpenScreenShareForDeviceCore(const ADeviceID, ADeviceName: string);
    procedure ShowLocalSyncDialog;
    procedure ShowEditLocalTaskDialog(const ATaskID: string);
    procedure ShowSettingsInfo;
    procedure ShowDevicesInfo;
    procedure ShowDevicesInfoCore;
    procedure TestAddedMachineAsync(const ADeviceID, ADeviceName: string);
    procedure OpenRemoteTaskDialogForDevice(const ADeviceID, ADeviceName: string);
    procedure OpenRemoteTaskDialogForDeviceCore(const ADeviceID, ADeviceName: string);
    function TryCopyTextToClipboard(const AText: string): Boolean;
    function TryReadClipboardText(out AText: string): Boolean;
    function FindSyncthingDevice(const ADeviceID: string; out ADevice: TSTDevice): Boolean;
    function EnsureRemoteCommandDevice(const ACommand: TRemoteSyncCommand): Boolean;
    function ImportRemoteCommand(const ACommand: TRemoteSyncCommand): Boolean;
    procedure ShowGeneratedRemoteCommands(const ATaskData: TRemoteTaskData);
    procedure HandlePasteRemoteCommandClick(Sender: TObject);
    procedure HandleDeviceAdded(Sender: TObject);
    procedure HandleDeviceRemoved(Sender: TObject);
    procedure RefreshDeviceManagerList;
    procedure HandleHeaderLocalSyncClick(Sender: TObject);
    procedure HandleHeaderAddDeviceClick(Sender: TObject);
    procedure HandleHeaderQuickShareClick(Sender: TObject);
    procedure HandleHeaderPasteRemoteCommandClick(Sender: TObject);
    procedure HandleHeaderSettingsClick(Sender: TObject);
    procedure HandleHeaderCopyLocalIDClick(Sender: TObject);
    procedure HandleHeaderShareScreenClick(Sender: TObject);
    procedure HandleMainTabsChange(Sender: TObject);
    procedure HandleSyncTabsChange(Sender: TObject);
    procedure HandleMachineAddClick(Sender: TObject);
    procedure HandleMachineImportClick(Sender: TObject);
    procedure HandleLocalTaskOpenSourceClick(Sender: TObject);
    procedure HandleLocalTaskOpenTargetClick(Sender: TObject);
    procedure HandleLocalTaskToggleClick(Sender: TObject);
    procedure HandleLocalTaskEditClick(Sender: TObject);
    procedure HandleLocalTaskDeleteClick(Sender: TObject);
    procedure HandleRemoteTaskToggleClick(Sender: TObject);
    procedure HandleRemoteTaskDeleteClick(Sender: TObject);
    procedure HandleCardQuickShareClick(Sender: TObject);
    procedure HandleCardSyncClick(Sender: TObject);
    procedure HandleCardScreenShareClick(Sender: TObject);
    procedure HandleCardFilesDropped(Sender: TObject; const AFiles: TArray<string>);
    procedure HandleListQuickShareClick(Sender: TObject);
    procedure HandleListSyncClick(Sender: TObject);
    procedure HandleListScreenShareClick(Sender: TObject);
    procedure HandleListCopyDeviceIDClick(Sender: TObject);
    procedure HandleListDeleteDeviceClick(Sender: TObject);
    procedure HandleTaskAdded(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
    procedure HandleQuickShareLog(Sender: TObject; const Msg: string);
    procedure HandleScreenShareFormLog(Sender: TObject; const Msg: string);
    procedure HandleRemoteProxyLog(Sender: TObject; const Msg: string);
    procedure HandleBackgroundRefreshTimer(Sender: TObject);
    procedure HandlePlaceholderActionClick(Sender: TObject);
    procedure Log(const AMessage: string; ALevel: Integer = 0);
    // --- Overlay Management ---
    procedure EnsureOverlayComponents;
    procedure ShowTransmitOverlay(const ADeviceID, ADeviceName: string;
      const ADropFiles: TArray<string> = nil);
    procedure HideTransmitOverlay;
    procedure DismissTransientUI(const AKeepWait: Boolean = False);
    procedure HandleOverlayDimmerClick(Sender: TObject);
    procedure HandleTransmitFrameClose(Sender: TObject);
  public
    class function ShortDisplayDeviceID(const ADeviceID: string): string; static;
    class function GetTaskLastSyncText(ATask: TOmniTask): string; static;
    class function BuildLocalTaskOverviewText(const ATasks: TArray<TOmniTask>): string; static;
    class function BuildLocalTaskListItem(AOwner: TComponent; AListBox: TListBox;
      ATask: TOmniTask; const AOpenSourceHandler, AOpenTargetHandler,
      AToggleHandler, AEditHandler, ADeleteHandler: TNotifyEvent): TListBoxItem; static;
    class function BuildRemoteSyncCommandData(const ATaskData: TRemoteTaskData;
      const AOwnerDeviceID, ATargetDeviceID: string): TRemoteSyncCommand; static;
    class function BuildImportedRemoteTaskDataForCommand(const ACommand: TRemoteSyncCommand;
      const ASelectedMode: Integer; const AExistingTask: TOmniTask): TRemoteTaskData; static;
    class procedure BuildGeneratedRemoteCommandPayload(const ATaskData: TRemoteTaskData;
      const AOwnerDeviceID: string; out ACommandsText, AHintText: string); static;
    procedure UpdateStatusBar;
    procedure ToggleMainWindow;
  end;

var
  MainForm: TMainForm;

implementation

{$R *.fmx}

uses
  UniBase.Manager, UniBase.Config, UniBase.i18n,
  uLanguageImporter, uStoragePaths, uAtomicWrite, uPlatformUtils;

procedure AppendStartupTrace(const AMessage: string);
var
  TraceFile: string;
  Line: string;
begin
  try
    TraceFile := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetTempPath,
      'OmniSync_startup_trace.log');
    Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + AMessage + sLineBreak;
    TFile.AppendAllText(TraceFile, Line, TEncoding.UTF8);
  except
    // Ignore tracing failures during startup diagnostics.
  end;
end;

function GetDataRootPath: string;
var
  UB: TUniBaseManager;
begin
  UB := UniBase.Manager.UniBase;
  if Assigned(UB) and UB.IsInitialized and (UB.RootPath <> '') then
    Result := EnsureDataDirectory(UB.RootPath)
  else
    Result := EnsureDataDirectory(ReadOrCreateRootPath);
end;

function GetMachineName: string;
begin
  Result := Trim(GetConfig('Device.Name', ''));
  if Result = '' then
    Result := Trim(GetEnvironmentVariable('COMPUTERNAME'));
  if Result = '' then
    Result := 'This-PC';
end;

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

procedure TMainForm.FormCreate(Sender: TObject);
begin
  AppendStartupTrace('FormCreate begin');
  ShowHint := True;
  FIsDestroying := False;
  FSelectedDeviceID := '';
  FSelectedDeviceName := '';
  FScreenShareForm := nil;
  FStatusPanelForm := nil;
  FFlashWaitForm := nil;
  FDeviceManagerForm := nil;
  FTaskManager := nil;
  FQuickShareManager := nil;
  FRemoteProxyRuntime := nil;
  FBackgroundRefreshTimer := nil;
  FStartupAutoInitQueued := False;
  FTransientActionPending := False;
  FShutdownCloseQueued := False;
  FLastServiceDiagnostic := '';
  FDeviceViewMode := dvmCards;
  FBtnLocalSync := nil;
  FBtnPasteRemoteCommand := nil;
  FSyncTabs := nil;
  FTabLocalSync := nil;
  FTabRemoteSync := nil;
  FMainTabs := nil;
  FTabSyncList := nil;
  FTabMachineList := nil;
  FTabLogWindow := nil;
  FLogTabs := nil;
  FTabLogAll := nil;
  FTabLogSync := nil;
  FTabLogMachine := nil;
  FTabLogScreenShare := nil;
  FTabLogError := nil;
  FMemoLogSync := nil;
  FMemoLogMachine := nil;
  FMemoLogScreenShare := nil;
  FMemoLogError := nil;
  FInfoBanner := nil;
  FLblInfoBanner := nil;
  FMachinePageLayout := nil;
  FMachineActionBar := nil;
  FMachineStatusPanel := nil;
  FLblMachineStatusTitle := nil;
  FLblMachineStatusSummary := nil;
  FBtnMachineAdd := nil;
  FBtnMachineImport := nil;
  FTaskPanel := nil;
  FLblTaskTitle := nil;
  FLblTaskSummary := nil;
  FTaskListBox := nil;
  FRemoteTaskPanel := nil;
  FLblRemoteTaskTitle := nil;
  FLblRemoteTaskSummary := nil;
  FRemoteTaskListBox := nil;
  FDeviceCardMap := TDictionary<string, TFrameDeviceCard>.Create;
  FDeviceListItemMap := TDictionary<string, TListBoxItem>.Create;
  FOnlineDeviceCount := 0;

  if Assigned(ScrollBoxDeviceFlow) then
    ScrollBoxDeviceFlow.ClipChildren := True;
  if Assigned(OverlayRegion) then
    OverlayRegion.Visible := False;

  FDeviceCards := TObjectList<TFrameDeviceCard>.Create(False);
  FLogBuffer := TStringList.Create;
  FLocalTaskLogState := TDictionary<string, string>.Create;
  CreateInfoBanner;
  CreateMainTabs;
  CreateLogTabs;
  CreateSyncTabs;
  CreateMachineActionBar;
  CreateDeviceListBox;
  CreateTaskPanel;
  CreateLocalSyncButton;
  CreateRemoteTaskPanel;
  CreatePasteRemoteCommandButton;
  CreateBackgroundRefreshTimer;
  {$IFDEF MSWINDOWS}
  FFDGUIxWaitCursor := TFDGUIxWaitCursor.Create(Self);
  {$ENDIF}

  AppendStartupTrace('FormCreate init-theme');
  TAppTheme.Initialize;
  ConfigureTopBar;
  ApplyTheme;

  AppendStartupTrace('FormCreate init-language');
  InitializeLanguage;
  LoadDeviceViewMode;

  if Assigned(FBtnLocalSync) then
    FBtnLocalSync.OnClick := HandleHeaderLocalSyncClick;
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.OnClick := HandleHeaderPasteRemoteCommandClick;
  if Assigned(BtnAddDevice) then
    BtnAddDevice.OnClick := HandleHeaderShareScreenClick;
  if Assigned(BtnWebDrop) then
    BtnWebDrop.OnClick := HandleHeaderCopyLocalIDClick;
  if Assigned(BtnSettings) then
    BtnSettings.OnClick := HandleHeaderSettingsClick;
  if Assigned(FBtnMachineAdd) then
    FBtnMachineAdd.OnClick := HandleMachineAddClick;
  if Assigned(FBtnMachineImport) then
    FBtnMachineImport.OnClick := HandleMachineImportClick;
  if Assigned(FMainTabs) then
    FMainTabs.OnChange := HandleMainTabsChange;
  if Assigned(FSyncTabs) then
    FSyncTabs.OnChange := HandleSyncTabsChange;
  if Assigned(LblStatusInfo) then
    LblStatusInfo.OnClick := HandleStatusInfoClick;

  AppendStartupTrace('FormCreate cleanup-temp');
  TAtomicWrite.CleanupAppTempFiles;

  AppendStartupTrace('FormCreate placeholder');
  Log(Tr('Main.UI.Loaded', 'Device-first interface loaded. Background services initialize on demand.'), 0);
  try
    AddPlaceholderCard;
  except
    on E: Exception do
    begin
      AppendStartupTrace('AddPlaceholderCard failed: ' + E.ClassName + ': ' + E.Message);
      Log(TrFmt('Main.UI.PlaceholderCreateFailedFmt', 'Failed to create placeholder card: %s', [E.Message]), 2);
    end;
  end;

  AppendStartupTrace('FormCreate statusbar');
  UpdateStatusBar;
  RefreshLocalTaskList;
  RefreshRemoteTaskList;
  QueueStartupAutoInitialization;
  AppendStartupTrace('FormCreate end');
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  FIsDestroying := True;
  if Assigned(FBackgroundRefreshTimer) then
    FBackgroundRefreshTimer.Enabled := False;

  if Assigned(FTaskManager) then
    FTaskManager.BeginShutdown;

  FreeAndNil(FRemoteProxyRuntime);
  FreeAndNil(FScreenShareForm);
  FreeAndNil(FStatusPanelForm);
  FreeAndNil(FFlashWaitForm);
  FreeAndNil(FQuickShareManager);
  if Assigned(FTaskManager) then
  begin
    FTaskManager.OnTaskAdded := nil;
    FTaskManager.OnTaskRemoved := nil;
    FTaskManager.OnTaskUpdated := nil;
    FTaskManager.OnTaskProgress := nil;
    FTaskManager.OnLog := nil;
  end;
  FreeAndNil(FTaskManager);
  FreeAndNil(FLocalTaskLogState);
  FreeAndNil(FDeviceCardMap);
  FreeAndNil(FDeviceListItemMap);
  FreeAndNil(FLogBuffer);

  if Assigned(FDeviceCards) then
  begin
    ClearDeviceCards;
    FreeAndNil(FDeviceCards);
  end;
  FreeAndNil(FDeviceListBox);
end;

procedure TMainForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := TCloseAction.caFree;
  if FShutdownCloseQueued then
    Exit;

  FShutdownCloseQueued := True;
  if Assigned(FBackgroundRefreshTimer) then
    FBackgroundRefreshTimer.Enabled := False;
  DismissTransientUI;
  FIsDestroying := True;
  if Assigned(FTaskManager) then
    FTaskManager.BeginShutdown;
end;

procedure TMainForm.InitializeLanguage;
var
  UB: TUniBaseManager;
  Lang: string;
begin
  UB := UniBase.Manager.UniBase;
  if not Assigned(UB) or not UB.IsInitialized then
    Exit;

  ImportLanguageFiles;
  Lang := Trim(UB.I18n.CurrentLanguage);
  if Lang = '' then
    Lang := Trim(GetConfig('App.Language', ''));
  if Lang = '' then
    Lang := Trim(GetConfig('UI.Language', ''));
  if Lang = '' then
    Lang := 'en-US';

  SetConfig('UI.Language', Lang);
  SetConfig('App.Language', Lang);
  UB.I18n.CurrentLanguage := Lang;
  ApplyLocalizedText;
end;

procedure TMainForm.CreateInfoBanner;
begin
  if Assigned(FInfoBanner) or not Assigned(LayoutRoot) then
    Exit;

  FInfoBanner := TRectangle.Create(Self);
  FInfoBanner.Parent := LayoutRoot;
  FInfoBanner.Align := TAlignLayout.Top;
  FInfoBanner.Stored := False;
  FInfoBanner.Height := 0;
  FInfoBanner.Visible := False;
  FInfoBanner.Stroke.Kind := TBrushKind.None;
  FInfoBanner.Fill.Color := $FFE0F2FE;

  FLblInfoBanner := TLabel.Create(Self);
  FLblInfoBanner.Parent := FInfoBanner;
  FLblInfoBanner.Align := TAlignLayout.Client;
  FLblInfoBanner.Margins.Left := 16;
  FLblInfoBanner.Margins.Right := 16;
  FLblInfoBanner.StyledSettings := [];
  FLblInfoBanner.TextSettings.Font.Size := 11;
  FLblInfoBanner.TextSettings.FontColor := $FF075985;
  FLblInfoBanner.TextSettings.VertAlign := TTextAlign.Center;
  FLblInfoBanner.Text := '';
end;

procedure TMainForm.CreateMainTabs;
begin
  if Assigned(FMainTabs) or not Assigned(LayoutRoot) then
    Exit;

  FMainTabs := TTabControl.Create(Self);
  FMainTabs.Parent := LayoutRoot;
  FMainTabs.Align := TAlignLayout.Client;
  FMainTabs.Margins.Left := 20;
  FMainTabs.Margins.Top := 16;
  FMainTabs.Margins.Right := 20;
  FMainTabs.Margins.Bottom := 20;
  FMainTabs.Stored := False;

  FTabSyncList := TTabItem.Create(Self);
  FTabSyncList.Parent := FMainTabs;
  FTabSyncList.Stored := False;

  FTabMachineList := TTabItem.Create(Self);
  FTabMachineList.Parent := FMainTabs;
  FTabMachineList.Stored := False;

  FTabLogWindow := TTabItem.Create(Self);
  FTabLogWindow.Parent := FMainTabs;
  FTabLogWindow.Stored := False;

  if Assigned(ScrollBoxDeviceFlow) then
  begin
    ScrollBoxDeviceFlow.Parent := FTabMachineList;
    ScrollBoxDeviceFlow.Align := TAlignLayout.Client;
    ScrollBoxDeviceFlow.Margins.Left := 0;
    ScrollBoxDeviceFlow.Margins.Top := 0;
    ScrollBoxDeviceFlow.Margins.Right := 0;
    ScrollBoxDeviceFlow.Margins.Bottom := 0;
    ScrollBoxDeviceFlow.Visible := True;
  end;

  if Assigned(LayoutLog) then
  begin
    LayoutLog.Parent := FTabLogWindow;
    LayoutLog.Align := TAlignLayout.Client;
    LayoutLog.Margins.Left := 0;
    LayoutLog.Margins.Top := 0;
    LayoutLog.Margins.Right := 0;
    LayoutLog.Margins.Bottom := 0;
  end;

  if Assigned(FMainTabs) and Assigned(FTabSyncList) then
    FMainTabs.ActiveTab := FTabSyncList;

  if Assigned(OverlayRegion) then
    OverlayRegion.BringToFront;
  if Assigned(LayoutTopBar) then
    LayoutTopBar.BringToFront;
end;

procedure TMainForm.CreateSyncTabs;
begin
  if Assigned(FSyncTabs) or not Assigned(FTabSyncList) then
    Exit;

  FSyncTabs := TTabControl.Create(Self);
  FSyncTabs.Parent := FTabSyncList;
  FSyncTabs.Align := TAlignLayout.Client;
  FSyncTabs.Stored := False;
  FSyncTabs.TabPosition := TTabPosition.Bottom;

  FTabLocalSync := TTabItem.Create(Self);
  FTabLocalSync.Parent := FSyncTabs;
  FTabLocalSync.Stored := False;

  FTabRemoteSync := TTabItem.Create(Self);
  FTabRemoteSync.Parent := FSyncTabs;
  FTabRemoteSync.Stored := False;

  FSyncTabs.ActiveTab := FTabLocalSync;
end;

function TMainForm.CreateLogMemo(AParent: TFmxObject): TMemo;
begin
  Result := TMemo.Create(Self);
  Result.Parent := AParent;
  Result.Align := TAlignLayout.Client;
  Result.Margins.Left := 10;
  Result.Margins.Top := 10;
  Result.Margins.Right := 10;
  Result.Margins.Bottom := 10;
  Result.Stored := False;
  Result.ReadOnly := True;
  Result.TabStop := False;
  Result.StyledSettings := [];
end;

procedure TMainForm.CreateLogTabs;
begin
  if Assigned(FLogTabs) or not Assigned(LogRect) then
    Exit;

  FLogTabs := TTabControl.Create(Self);
  FLogTabs.Parent := LogRect;
  FLogTabs.Align := TAlignLayout.Client;
  FLogTabs.Stored := False;

  FTabLogAll := TTabItem.Create(Self);
  FTabLogAll.Parent := FLogTabs;
  FTabLogAll.Stored := False;

  FTabLogSync := TTabItem.Create(Self);
  FTabLogSync.Parent := FLogTabs;
  FTabLogSync.Stored := False;

  FTabLogMachine := TTabItem.Create(Self);
  FTabLogMachine.Parent := FLogTabs;
  FTabLogMachine.Stored := False;

  FTabLogScreenShare := TTabItem.Create(Self);
  FTabLogScreenShare.Parent := FLogTabs;
  FTabLogScreenShare.Stored := False;

  FTabLogError := TTabItem.Create(Self);
  FTabLogError.Parent := FLogTabs;
  FTabLogError.Stored := False;

  if Assigned(MemoLog) then
  begin
    MemoLog.Parent := FTabLogAll;
    MemoLog.Align := TAlignLayout.Client;
    MemoLog.Margins.Left := 10;
    MemoLog.Margins.Top := 10;
    MemoLog.Margins.Right := 10;
    MemoLog.Margins.Bottom := 10;
    MemoLog.Stored := False;
  end;

  FMemoLogSync := CreateLogMemo(FTabLogSync);
  FMemoLogMachine := CreateLogMemo(FTabLogMachine);
  FMemoLogScreenShare := CreateLogMemo(FTabLogScreenShare);
  FMemoLogError := CreateLogMemo(FTabLogError);
  FLogTabs.ActiveTab := FTabLogAll;
end;

procedure TMainForm.CreateMachineActionBar;
begin
  if Assigned(FMachineActionBar) or not Assigned(FTabMachineList) then
    Exit;

  FMachinePageLayout := TLayout.Create(Self);
  FMachinePageLayout.Parent := FTabMachineList;
  FMachinePageLayout.Align := TAlignLayout.Client;
  FMachinePageLayout.Stored := False;

  FMachineActionBar := TLayout.Create(Self);
  FMachineActionBar.Parent := FMachinePageLayout;
  FMachineActionBar.Align := TAlignLayout.Top;
  FMachineActionBar.Height := 42;
  FMachineActionBar.Stored := False;

  FBtnMachineImport := TButton.Create(Self);
  FBtnMachineImport.Parent := FMachineActionBar;
  FBtnMachineImport.Align := TAlignLayout.Right;
  FBtnMachineImport.Margins.Left := 8;
  FBtnMachineImport.Width := 132;
  FBtnMachineImport.Height := 34;
  FBtnMachineImport.Stored := False;

  FBtnMachineAdd := TButton.Create(Self);
  FBtnMachineAdd.Parent := FMachineActionBar;
  FBtnMachineAdd.Align := TAlignLayout.Right;
  FBtnMachineAdd.Margins.Left := 8;
  FBtnMachineAdd.Width := 124;
  FBtnMachineAdd.Height := 34;
  FBtnMachineAdd.Stored := False;

  CreateMachineStatusPanel;

  if Assigned(ScrollBoxDeviceFlow) then
  begin
    ScrollBoxDeviceFlow.Parent := FMachinePageLayout;
    ScrollBoxDeviceFlow.Align := TAlignLayout.Client;
    ScrollBoxDeviceFlow.Margins.Top := 8;
  end;
end;

procedure TMainForm.CreateMachineStatusPanel;
begin
  if Assigned(FMachineStatusPanel) or not Assigned(FMachinePageLayout) then
    Exit;

  FMachineStatusPanel := TRectangle.Create(Self);
  FMachineStatusPanel.Parent := FMachinePageLayout;
  FMachineStatusPanel.Align := TAlignLayout.Top;
  FMachineStatusPanel.Height := 72;
  FMachineStatusPanel.Margins.Top := 8;
  FMachineStatusPanel.Stored := False;
  FMachineStatusPanel.XRadius := 12;
  FMachineStatusPanel.YRadius := 12;

  FLblMachineStatusTitle := TLabel.Create(Self);
  FLblMachineStatusTitle.Parent := FMachineStatusPanel;
  FLblMachineStatusTitle.Position.X := 16;
  FLblMachineStatusTitle.Position.Y := 10;
  FLblMachineStatusTitle.Width := 220;
  FLblMachineStatusTitle.Height := 24;
  FLblMachineStatusTitle.Stored := False;
  FLblMachineStatusTitle.StyledSettings := [];
  FLblMachineStatusTitle.HitTest := False;

  FLblMachineStatusSummary := TLabel.Create(Self);
  FLblMachineStatusSummary.Parent := FMachineStatusPanel;
  FLblMachineStatusSummary.Position.X := 16;
  FLblMachineStatusSummary.Position.Y := 34;
  FLblMachineStatusSummary.Width := 820;
  FLblMachineStatusSummary.Height := 28;
  FLblMachineStatusSummary.Stored := False;
  FLblMachineStatusSummary.StyledSettings := [];
  FLblMachineStatusSummary.WordWrap := True;
  FLblMachineStatusSummary.HitTest := False;
end;

procedure TMainForm.InitializeTaskManager;
var
  SyncthingPath: string;
begin
  FTaskManager := TTaskManager.Create(GetDataRootPath);
  SyncthingPath := Trim(GetConfig('Syncthing.Path', ''));
  if SyncthingPath <> '' then
    FTaskManager.ConfigureSyncthingPaths(SyncthingPath, '');
  FTaskManager.OnTaskAdded := HandleTaskAdded;
  FTaskManager.OnTaskRemoved := HandleTaskRemoved;
  FTaskManager.OnTaskUpdated := HandleTaskUpdated;
  FTaskManager.OnLog := HandleTaskLog;
  FTaskManager.RestorePersistedLocalTasks;
  RefreshRemoteProxyRuntime(True);
end;

procedure TMainForm.InitializeQuickShare;
begin
  FQuickShareManager := TQuickShareManager.Create(GetDataRootPath, False);
  FQuickShareManager.OnLog := HandleQuickShareLog;
end;

procedure TMainForm.CreateBackgroundRefreshTimer;
begin
  if Assigned(FBackgroundRefreshTimer) then
    Exit;

  FBackgroundRefreshTimer := TTimer.Create(Self);
  FBackgroundRefreshTimer.Enabled := True;
  FBackgroundRefreshTimer.Interval := 3000;
  FBackgroundRefreshTimer.OnTimer := HandleBackgroundRefreshTimer;
end;

function TMainForm.EnsureTaskManagerReady: Boolean;
begin
  Result := Assigned(FTaskManager);
  if Result then
    Exit;

  try
    InitializeTaskManager;
    Result := Assigned(FTaskManager);
    if Result then
      Log(Tr('Main.UI.TaskServiceReady', 'Task service initialized'), 0);
  except
    on E: Exception do
    begin
      Result := False;
      Log(TrFmt('Main.UI.TaskServiceFailedFmt', 'Failed to initialize task service: %s', [E.Message]), 2);
    end;
  end;
end;

function TMainForm.EnsureQuickShareManagerReady: Boolean;
begin
  Result := Assigned(FQuickShareManager);
  if Result then
    Exit;

  try
    InitializeQuickShare;
    Result := Assigned(FQuickShareManager);
    if Result then
      Log(Tr('Main.UI.QuickShareServiceReady', 'Quick share service initialized'), 0);
  except
    on E: Exception do
    begin
      Result := False;
      Log(TrFmt('Main.UI.QuickShareServiceFailedFmt', 'Failed to initialize quick share service: %s', [E.Message]), 2);
    end;
  end;
end;

procedure TMainForm.EnsureRemoteProxyRuntime;
begin
  if Assigned(FRemoteProxyRuntime) then
    Exit;

  FRemoteProxyRuntime := TRemoteProxyRuntimeManager.Create;
  FRemoteProxyRuntime.OnLog := HandleRemoteProxyLog;
end;

procedure TMainForm.RefreshRemoteProxyRuntime(const AForceReload: Boolean);
begin
  if not Assigned(FTaskManager) then
    Exit;

  EnsureRemoteProxyRuntime;
  FRemoteProxyRuntime.SetSyncthingAPI(FTaskManager.SyncthingAPI);
  if AForceReload then
    FRemoteProxyRuntime.ForceReload
  else
    FRemoteProxyRuntime.RefreshFromConfig;
end;

procedure TMainForm.ApplyLocalizedText;
begin
  Caption := Tr('App.Name', 'OmniSync');
  if Assigned(LblLogo) then
    LblLogo.Text := Tr('App.Name', 'OmniSync');
  if Assigned(FTabSyncList) then
    FTabSyncList.Text := Tr('Main.UI.TabSyncList', 'Sync List');
  if Assigned(FTabMachineList) then
    FTabMachineList.Text := Tr('Main.UI.TabMachineList', 'Machine List');
  if Assigned(FTabLogWindow) then
    FTabLogWindow.Text := Tr('Main.UI.TabLogWindow', 'Log Window');
  if Assigned(FTabLogAll) then
    FTabLogAll.Text := Tr('Main.UI.LogTabAll', 'All');
  if Assigned(FTabLogSync) then
    FTabLogSync.Text := Tr('Main.UI.LogTabSync', 'Sync');
  if Assigned(FTabLogMachine) then
    FTabLogMachine.Text := Tr('Main.UI.LogTabMachine', 'Machine');
  if Assigned(FTabLogScreenShare) then
    FTabLogScreenShare.Text := Tr('Main.UI.LogTabScreenShare', 'Screen Share');
  if Assigned(FTabLogError) then
    FTabLogError.Text := Tr('Main.UI.LogTabError', 'Error');
  if Assigned(FTabLocalSync) then
    FTabLocalSync.Text := Tr('Main.UI.TabLocalSyncTasks', 'Local Sync Tasks');
  if Assigned(FTabRemoteSync) then
    FTabRemoteSync.Text := Tr('Main.UI.TabRemoteSyncTasks', 'Remote Sync Tasks');
  if Assigned(FLblTaskTitle) then
    FLblTaskTitle.Text := Tr('Main.UI.LocalTasksTitle', 'Local Sync Tasks');
  if Assigned(FLblRemoteTaskTitle) then
    FLblRemoteTaskTitle.Text := Tr('Main.UI.RemoteTasksTitle', 'Remote Sync Tasks');
  if Assigned(FLblMachineStatusTitle) then
    FLblMachineStatusTitle.Text := Tr('Main.UI.LocalMachineStatusTitle', 'Local Syncthing Status');
  if Assigned(FLblTaskSummary) then
  begin
    FLblTaskSummary.Hint := Tr('Main.UI.TaskSummaryHint',
      'Realtime tasks usually pass through preparing, then watching changes while the initial scan continues in the background. If you see those states, the task is still working.');
    FLblTaskSummary.ShowHint := True;
  end;
  if Assigned(FBtnLocalSync) then
  begin
    FBtnLocalSync.Text := Tr('Main.UI.LocalSync', 'Local Sync');
    FBtnLocalSync.Hint := Tr('Main.UI.LocalSyncHint',
      'Create a sync task between two folders on this PC');
    FBtnLocalSync.ShowHint := True;
  end;
  if Assigned(FBtnPasteRemoteCommand) then
  begin
    FBtnPasteRemoteCommand.Text := Tr('Main.UI.ImportRemoteSync', 'Import Remote Sync');
    FBtnPasteRemoteCommand.Hint := Tr('Main.UI.ImportRemoteSyncHint',
      'Import a remote sync invitation from the clipboard');
    FBtnPasteRemoteCommand.ShowHint := True;
  end;
  if Assigned(FBtnMachineAdd) then
  begin
    FBtnMachineAdd.Text := Tr('Main.UI.AddMachine', 'Add Machine');
    FBtnMachineAdd.Hint := Tr('Main.UI.AddMachineHint',
      'Add or manage another computer in the machine list');
    FBtnMachineAdd.ShowHint := True;
  end;
  if Assigned(FBtnMachineImport) then
  begin
    FBtnMachineImport.Text := Tr('Main.UI.ImportRemoteSync', 'Import Remote Sync');
    FBtnMachineImport.Hint := Tr('Main.UI.ImportRemoteSyncHint',
      'Import a remote sync invitation from the clipboard');
    FBtnMachineImport.ShowHint := True;
  end;
  if Assigned(BtnAddDevice) then
  begin
    BtnAddDevice.Text := Tr('Nav.ScreenShare', 'Share Screen');
    BtnAddDevice.Hint := Tr('Nav.ScreenShareDesc',
      'Share your local screen with other devices');
    BtnAddDevice.ShowHint := True;
  end;
  if Assigned(BtnWebDrop) then
  begin
    BtnWebDrop.Text := Tr('Main.UI.CopyLocalDeviceID', 'Copy Local ID');
    BtnWebDrop.Hint := Tr('Main.UI.CopyLocalDeviceIDHint',
      'Copy this computer device ID to the clipboard');
    BtnWebDrop.ShowHint := True;
  end;
  if Assigned(BtnSettings) then
  begin
    BtnSettings.Text := Tr('Nav.Settings', 'Settings');
    BtnSettings.Hint := Tr('Main.UI.SettingsHint',
      'Open app, path and device service settings');
    BtnSettings.ShowHint := True;
  end;
  if Assigned(LblLogTitle) then
    LblLogTitle.Text := Tr('Main.UI.LogTitle', 'Realtime Log');
  if Assigned(LblBtnClearLog) then
    LblBtnClearLog.Text := Tr('Common.Clear', 'Clear');
  if Assigned(LblBtnExportLog) then
    LblBtnExportLog.Text := Tr('Common.Export', 'Export');
  RefreshLocalTaskList;
  RefreshRemoteTaskList;
  UpdateTaskSummary;
  UpdateRemoteTaskSummary;
  UpdateMachineStatusSummary;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.ConfigureTopBar;
begin
  if Assigned(FBtnLocalSync) then
  begin
    FBtnLocalSync.Width := 118;
    FBtnLocalSync.HitTest := True;
    FBtnLocalSync.BringToFront;
  end;
  if Assigned(FBtnPasteRemoteCommand) then
  begin
    FBtnPasteRemoteCommand.Width := 156;
    FBtnPasteRemoteCommand.HitTest := True;
    FBtnPasteRemoteCommand.BringToFront;
  end;
  if Assigned(FBtnMachineAdd) then
  begin
    FBtnMachineAdd.Width := 124;
    FBtnMachineAdd.HitTest := True;
  end;
  if Assigned(FBtnMachineImport) then
  begin
    FBtnMachineImport.Width := 132;
    FBtnMachineImport.HitTest := True;
  end;
  if Assigned(BtnAddDevice) then
  begin
    BtnAddDevice.Width := 116;
    BtnAddDevice.HitTest := True;
    BtnAddDevice.BringToFront;
  end;
  if Assigned(BtnWebDrop) then
  begin
    BtnWebDrop.Width := 116;
    BtnWebDrop.HitTest := True;
    BtnWebDrop.BringToFront;
  end;
  if Assigned(BtnSettings) then
  begin
    BtnSettings.Width := 84;
    BtnSettings.HitTest := True;
    BtnSettings.BringToFront;
  end;

  if Assigned(LayoutTopBar) then
    LayoutTopBar.Height := 72;

  if Assigned(LblSelfStatus) then
  begin
    LblSelfStatus.Width := 340;
    LblSelfStatus.WordWrap := True;
    LblSelfStatus.HitTest := False;
  end;
  if Assigned(LblLogo) then
    LblLogo.HitTest := False;
  if Assigned(LayoutTopBar) then
    LayoutTopBar.BringToFront;
  if Assigned(HeaderRect) then
    HeaderRect.BringToFront;
  if Assigned(StatusBar) then
    StatusBar.Height := 24;
  if Assigned(LblStatusInfo) then
  begin
    LblStatusInfo.Margins.Left := 20;
    LblStatusInfo.Cursor := crHandPoint;
    LblStatusInfo.HitTest := True;
  end;
end;

procedure TMainForm.ApplyTheme;
begin
  if Assigned(RectBackground) then
    RectBackground.Fill.Color := TAppTheme.BgMain;
  if Assigned(HeaderRect) then
    HeaderRect.Fill.Color := TAppTheme.BgCard;
  if Assigned(FInfoBanner) then
  begin
    FInfoBanner.Fill.Color := $FFE0F2FE;
    FInfoBanner.Stroke.Kind := TBrushKind.None;
  end;
  if Assigned(FLblInfoBanner) then
  begin
    FLblInfoBanner.StyledSettings := [];
    FLblInfoBanner.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblInfoBanner.TextSettings.FontColor := $FF075985;
  end;
  if Assigned(FTaskPanel) then
  begin
    FTaskPanel.Fill.Color := TAppTheme.BgCard;
    FTaskPanel.Stroke.Color := TAppTheme.Border;
  end;
  if Assigned(FRemoteTaskPanel) then
  begin
    FRemoteTaskPanel.Fill.Color := TAppTheme.BgCard;
    FRemoteTaskPanel.Stroke.Color := TAppTheme.Border;
  end;
  if Assigned(HeaderShadow) then
  begin
    HeaderShadow.Opacity := 0.08;
    HeaderShadow.Softness := 0.3;
  end;

  if Assigned(LblLogo) then
  begin
    LblLogo.StyledSettings := [];
    LblLogo.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblLogo.TextSettings.Font.Size := 20;
    LblLogo.TextSettings.Font.Style := [TFontStyle.fsBold];
    LblLogo.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;

  if Assigned(LblSelfStatus) then
  begin
    LblSelfStatus.StyledSettings := [];
    LblSelfStatus.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblSelfStatus.TextSettings.Font.Size := 11;
    LblSelfStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
    LblSelfStatus.TextSettings.VertAlign := TTextAlign.Center;
  end;

  if Assigned(BtnAddDevice) then
    BtnAddDevice.StyledSettings := [];
  if Assigned(FBtnLocalSync) then
    FBtnLocalSync.StyledSettings := [];
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.StyledSettings := [];
  if Assigned(BtnWebDrop) then
    BtnWebDrop.StyledSettings := [];
  if Assigned(BtnSettings) then
    BtnSettings.StyledSettings := [];

  if Assigned(LogPanel) then
  begin
    LogPanel.Fill.Color := TAppTheme.BgCard;
    LogPanel.Stroke.Color := TAppTheme.Border;
    LogPanel.XRadius := 12;
    LogPanel.YRadius := 12;
  end;
  if Assigned(LogRect) then
  begin
    LogRect.Align := TAlignLayout.Client;
    LogRect.Margins.Left := 14;
    LogRect.Margins.Top := 44;
    LogRect.Margins.Right := 14;
    LogRect.Margins.Bottom := 14;
    LogRect.Fill.Color := TAppTheme.BgLog;
    LogRect.XRadius := 8;
    LogRect.YRadius := 8;
  end;
  if Assigned(MemoLog) then
  begin
    MemoLog.StyledSettings := [];
    MemoLog.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
    MemoLog.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
    MemoLog.TextSettings.FontColor := TAppTheme.TextLog;
  end;
  if Assigned(FMemoLogSync) then
  begin
    FMemoLogSync.StyledSettings := [];
    FMemoLogSync.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
    FMemoLogSync.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
    FMemoLogSync.TextSettings.FontColor := TAppTheme.TextLog;
  end;
  if Assigned(FMemoLogMachine) then
  begin
    FMemoLogMachine.StyledSettings := [];
    FMemoLogMachine.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
    FMemoLogMachine.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
    FMemoLogMachine.TextSettings.FontColor := TAppTheme.TextLog;
  end;
  if Assigned(FMemoLogError) then
  begin
    FMemoLogError.StyledSettings := [];
    FMemoLogError.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
    FMemoLogError.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
    FMemoLogError.TextSettings.FontColor := $FFFCA5A5;
  end;

  if Assigned(LblLogTitle) then
  begin
    LblLogTitle.StyledSettings := [];
    LblLogTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblLogTitle.TextSettings.Font.Size := 15;
    LblLogTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    LblLogTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;

  if Assigned(FLblTaskTitle) then
  begin
    FLblTaskTitle.StyledSettings := [];
    FLblTaskTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblTaskTitle.TextSettings.Font.Size := 15;
    FLblTaskTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    FLblTaskTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;

  if Assigned(FLblTaskSummary) then
  begin
    FLblTaskSummary.StyledSettings := [];
    FLblTaskSummary.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblTaskSummary.TextSettings.Font.Size := 10;
    FLblTaskSummary.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;
  if Assigned(FLblRemoteTaskTitle) then
  begin
    FLblRemoteTaskTitle.StyledSettings := [];
    FLblRemoteTaskTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblRemoteTaskTitle.TextSettings.Font.Size := 15;
    FLblRemoteTaskTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    FLblRemoteTaskTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;
  if Assigned(FLblRemoteTaskSummary) then
  begin
    FLblRemoteTaskSummary.StyledSettings := [];
    FLblRemoteTaskSummary.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblRemoteTaskSummary.TextSettings.Font.Size := 10;
    FLblRemoteTaskSummary.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;
  if Assigned(FMachineStatusPanel) then
  begin
    FMachineStatusPanel.Fill.Color := TAppTheme.BgCard;
    FMachineStatusPanel.Stroke.Color := TAppTheme.Border;
  end;
  if Assigned(FLblMachineStatusTitle) then
  begin
    FLblMachineStatusTitle.StyledSettings := [];
    FLblMachineStatusTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblMachineStatusTitle.TextSettings.Font.Size := 15;
    FLblMachineStatusTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
    FLblMachineStatusTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  end;
  if Assigned(FLblMachineStatusSummary) then
  begin
    FLblMachineStatusSummary.StyledSettings := [];
    FLblMachineStatusSummary.TextSettings.Font.Family := TAppTheme.FontFamily;
    FLblMachineStatusSummary.TextSettings.Font.Size := 11;
    FLblMachineStatusSummary.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;

  if Assigned(LblBtnClearLog) then
  begin
    LblBtnClearLog.StyledSettings := [];
    LblBtnClearLog.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;
  if Assigned(LblBtnExportLog) then
  begin
    LblBtnExportLog.StyledSettings := [];
    LblBtnExportLog.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;

  if Assigned(LblStatusInfo) then
  begin
    LblStatusInfo.StyledSettings := [];
    LblStatusInfo.TextSettings.Font.Family := TAppTheme.FontFamily;
    LblStatusInfo.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
    LblStatusInfo.TextSettings.FontColor := TAppTheme.TextSecondary;
  end;

  if Assigned(FDeviceListBox) then
    FDeviceListBox.ItemHeight := 92;
  if Assigned(FTaskListBox) then
    FTaskListBox.ItemHeight := 52;
  if Assigned(FRemoteTaskListBox) then
    FRemoteTaskListBox.ItemHeight := 58;
end;

procedure TMainForm.CheckSyncthingStatus;
begin
  if not EnsureTaskManagerReady then
    Exit;

  if not Assigned(FTaskManager) then
    Exit;

  if FTaskManager.IsSyncthingInstalled then
  begin
    Log(TrFmt('Main.Tasks.SyncthingReady', 'Syncthing ready: %s', [FTaskManager.GetSyncthingPath]), 0);
    FTaskManager.WarmupSyncthing;
  end
  else
    Log(Tr('Main.Tasks.SyncthingNotReady', 'Syncthing not ready; the device list may be empty.'), 1);
end;

procedure TMainForm.QueueStartupAutoInitialization;
begin
  if FStartupAutoInitQueued then
    Exit;

  FStartupAutoInitQueued := True;
  TThread.Queue(nil,
    procedure
    begin
      if FIsDestroying then
        Exit;

      AppendStartupTrace('Startup auto-init begin');
      try
        try
          if EnsureTaskManagerReady then
          begin
            AppendStartupTrace('Startup auto-init task-manager-ready');
            Log(Tr('Main.UI.AutoInitStarting',
              'Initializing background services automatically...'), 0);
            CheckSyncthingStatus;
            AppendStartupTrace('Startup auto-init warmup-requested');
            QueueStartupDeviceRefresh;
          end;
        except
          on E: Exception do
          begin
            AppendStartupTrace('Startup auto-init failed: ' + E.ClassName + ': ' + E.Message);
            Log(TrFmt('Main.UI.TaskServiceFailedFmt',
              'Failed to initialize task service: %s', [E.Message]), 2);
          end;
        end;
      finally
        AppendStartupTrace('Startup auto-init end');
      end;
    end);
end;

procedure TMainForm.QueueStartupDeviceRefresh;
begin
  TThread.CreateAnonymousThread(
    procedure
    var
      Attempt: Integer;
    begin
      for Attempt := 1 to 60 do
      begin
        if FIsDestroying then
          Exit;

        if Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) and
           FTaskManager.SyncthingAPI.Connected then
          Break;

        Sleep(250);
      end;

      TThread.Queue(nil,
        procedure
        begin
          if FIsDestroying then
            Exit;

          if Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) and
             FTaskManager.SyncthingAPI.Connected then
          begin
            AppendStartupTrace('Startup auto-init ui-refresh');
            Log(Tr('Main.UI.AutoInitCompleted', 'Background services are ready.'), 0);
            RefreshDeviceCards;
          end
          else
          begin
            AppendStartupTrace('Startup auto-init ui-refresh-timeout');
            Log(Tr('Main.UI.AutoInitWaiting',
              'Background services are still starting. The device list will refresh automatically when ready.'), 1);
            RefreshDeviceCards;
          end;

          UpdateSelfStatus;
          UpdateStatusBar;
        end);
    end).Start;
end;

procedure TMainForm.CreateLocalSyncButton;
begin
  if Assigned(FBtnLocalSync) or not Assigned(FTaskPanel) then
    Exit;

  FBtnLocalSync := TButton.Create(Self);
  FBtnLocalSync.Parent := FTaskPanel;
  FBtnLocalSync.Position.X := 650;
  FBtnLocalSync.Position.Y := 12;
  FBtnLocalSync.Width := 118;
  FBtnLocalSync.Height := 28;
  FBtnLocalSync.Stored := False;
  FBtnLocalSync.Text := 'Local Sync';
end;

procedure TMainForm.CreatePasteRemoteCommandButton;
begin
  Exit;
end;

procedure TMainForm.CreateTaskPanel;
var
  ParentControl: TFmxObject;
begin
  if Assigned(FTaskPanel) or not Assigned(LayoutRoot) then
    Exit;

  if Assigned(FTabLocalSync) then
    ParentControl := FTabLocalSync
  else
    ParentControl := LayoutRoot;

  FTaskPanel := TRectangle.Create(Self);
  FTaskPanel.Parent := ParentControl;
  FTaskPanel.Align := TAlignLayout.Client;
  FTaskPanel.Margins.Left := 0;
  FTaskPanel.Margins.Top := 0;
  FTaskPanel.Margins.Right := 0;
  FTaskPanel.Margins.Bottom := 0;
  FTaskPanel.Height := 194;
  FTaskPanel.Stored := False;
  FTaskPanel.XRadius := 12;
  FTaskPanel.YRadius := 12;

  FLblTaskTitle := TLabel.Create(Self);
  FLblTaskTitle.Parent := FTaskPanel;
  FLblTaskTitle.Position.X := 18;
  FLblTaskTitle.Position.Y := 14;
  FLblTaskTitle.Width := 240;
  FLblTaskTitle.Height := 24;
  FLblTaskTitle.Stored := False;
  FLblTaskTitle.StyledSettings := [];
  FLblTaskTitle.HitTest := False;
  FLblTaskTitle.Text := 'Local Tasks';

  FLblTaskSummary := TLabel.Create(Self);
  FLblTaskSummary.Parent := FTaskPanel;
  FLblTaskSummary.Position.X := 18;
  FLblTaskSummary.Position.Y := 34;
  FLblTaskSummary.Width := 760;
  FLblTaskSummary.Height := 18;
  FLblTaskSummary.Stored := False;
  FLblTaskSummary.StyledSettings := [];
  FLblTaskSummary.HitTest := True;
  FLblTaskSummary.ShowHint := True;
  FLblTaskSummary.Text := 'Waiting for local task service...';

  FTaskListBox := TListBox.Create(Self);
  FTaskListBox.Parent := FTaskPanel;
  FTaskListBox.Align := TAlignLayout.Client;
  FTaskListBox.Margins.Left := 14;
  FTaskListBox.Margins.Top := 58;
  FTaskListBox.Margins.Right := 14;
  FTaskListBox.Margins.Bottom := 10;
  FTaskListBox.Stored := False;
  FTaskListBox.ItemHeight := 52;
  FTaskListBox.ShowScrollBars := True;
  FTaskListBox.TabStop := False;
end;

procedure TMainForm.CreateRemoteTaskPanel;
var
  ParentControl: TFmxObject;
begin
  if Assigned(FRemoteTaskPanel) or not Assigned(LayoutRoot) then
    Exit;

  if Assigned(FTabRemoteSync) then
    ParentControl := FTabRemoteSync
  else
    ParentControl := LayoutRoot;

  FRemoteTaskPanel := TRectangle.Create(Self);
  FRemoteTaskPanel.Parent := ParentControl;
  FRemoteTaskPanel.Align := TAlignLayout.Client;
  FRemoteTaskPanel.Stored := False;
  FRemoteTaskPanel.XRadius := 12;
  FRemoteTaskPanel.YRadius := 12;

  FLblRemoteTaskTitle := TLabel.Create(Self);
  FLblRemoteTaskTitle.Parent := FRemoteTaskPanel;
  FLblRemoteTaskTitle.Position.X := 18;
  FLblRemoteTaskTitle.Position.Y := 14;
  FLblRemoteTaskTitle.Width := 240;
  FLblRemoteTaskTitle.Height := 24;
  FLblRemoteTaskTitle.Stored := False;
  FLblRemoteTaskTitle.StyledSettings := [];
  FLblRemoteTaskTitle.HitTest := False;
  FLblRemoteTaskTitle.Text := 'Remote Sync Tasks';

  FLblRemoteTaskSummary := TLabel.Create(Self);
  FLblRemoteTaskSummary.Parent := FRemoteTaskPanel;
  FLblRemoteTaskSummary.Position.X := 18;
  FLblRemoteTaskSummary.Position.Y := 34;
  FLblRemoteTaskSummary.Width := 760;
  FLblRemoteTaskSummary.Height := 18;
  FLblRemoteTaskSummary.Stored := False;
  FLblRemoteTaskSummary.StyledSettings := [];
  FLblRemoteTaskSummary.HitTest := False;
  FLblRemoteTaskSummary.Text := 'Waiting for remote sync tasks...';

  FRemoteTaskListBox := TListBox.Create(Self);
  FRemoteTaskListBox.Parent := FRemoteTaskPanel;
  FRemoteTaskListBox.Align := TAlignLayout.Client;
  FRemoteTaskListBox.Margins.Left := 14;
  FRemoteTaskListBox.Margins.Top := 58;
  FRemoteTaskListBox.Margins.Right := 14;
  FRemoteTaskListBox.Margins.Bottom := 10;
  FRemoteTaskListBox.Stored := False;
  FRemoteTaskListBox.ItemHeight := 58;
  FRemoteTaskListBox.ShowScrollBars := True;
  FRemoteTaskListBox.TabStop := False;
end;

procedure TMainForm.CreateDeviceListBox;
var
  ParentControl: TFmxObject;
begin
  if Assigned(FDeviceListBox) or not Assigned(LayoutRoot) then
    Exit;

  if Assigned(FMachinePageLayout) then
    ParentControl := FMachinePageLayout
  else
    ParentControl := LayoutRoot;

  FDeviceListBox := TListBox.Create(Self);
  FDeviceListBox.Parent := ParentControl;
  FDeviceListBox.Align := TAlignLayout.Client;
  FDeviceListBox.Margins.Left := 0;
  FDeviceListBox.Margins.Top := 8;
  FDeviceListBox.Margins.Right := 0;
  FDeviceListBox.Margins.Bottom := 0;
  FDeviceListBox.Visible := False;
  FDeviceListBox.Stored := False;
  FDeviceListBox.ShowScrollBars := True;
  FDeviceListBox.ItemHeight := 76;
  FDeviceListBox.TabStop := False;
end;

procedure TMainForm.LoadDeviceViewMode;
begin
  FDeviceViewMode := dvmList;
  ApplyDeviceViewMode;
end;

procedure TMainForm.ApplyDeviceViewMode;
begin
  if Assigned(ScrollBoxDeviceFlow) then
    ScrollBoxDeviceFlow.Visible := FDeviceViewMode = dvmCards;
  if Assigned(FDeviceListBox) then
    FDeviceListBox.Visible := FDeviceViewMode = dvmList;
end;

function TMainForm.IsSyncthingServiceReachable: Boolean;
begin
  try
    Result := Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) and
      FTaskManager.SyncthingAPI.IsRunning;
  except
    Result := False;
  end;
end;

function TMainForm.IsSyncthingServiceConnected: Boolean;
begin
  try
    Result := Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) and
      FTaskManager.SyncthingAPI.Connected;
  except
    Result := False;
  end;
end;

function TMainForm.GetServiceHealthState: TServiceHealthState;
var
  DetailText: string;
begin
  if not Assigned(FTaskManager) then
    Exit(shPending);

  if IsSyncthingServiceConnected then
    Exit(shReady);

  if not FTaskManager.IsSyncthingInstalled then
    Exit(shMissing);

  DetailText := AnsiLowerCase(GetServiceDiagnosticText);
  if (DetailText <> '') and
     ((Pos('api', DetailText) > 0) or
      (Pos('connection', DetailText) > 0) or
      (Pos('connect', DetailText) > 0) or
      (Pos('key', DetailText) > 0) or
      (Pos('refused', DetailText) > 0) or
      (Pos('timeout', DetailText) > 0) or
      (Pos('retry', DetailText) > 0)) then
    Exit(shApiError);

  if IsSyncthingServiceReachable then
    Exit(shConnecting);

  Result := shStarting;
end;

function TMainForm.GetServiceStateText: string;
begin
  case GetServiceHealthState of
    shMissing:
      Result := Tr('Main.UI.ServiceStateMissing', 'Missing');
    shStarting:
      Result := Tr('Main.UI.ServiceStateStarting', 'Starting');
    shConnecting:
      Result := Tr('Main.UI.ServiceStateConnecting', 'Connecting');
    shApiError:
      Result := Tr('Main.UI.ServiceStateError', 'Needs attention');
    shReady:
      Result := Tr('Main.UI.ServiceStateReady', 'Ready');
  else
    Result := Tr('Main.UI.ServiceStatePending', 'Pending');
  end;
end;

function TMainForm.GetServiceDiagnosticText: string;
begin
  Result := '';
  if not Assigned(FTaskManager) then
    Exit;

  Result := Trim(FTaskManager.GetSyncthingStatusDetail);
end;

function TMainForm.BuildProxyChainStatusText: string;
var
  Settings: TRemoteProxySettings;
  Parts: TStringList;
  StateText: string;
  ListenPort: Word;
begin
  Settings := TRemoteProxySettings.LoadFromConfig;
  if not Settings.ShareEnabled and not Settings.ClientEnabled then
    Exit(Tr('Main.UI.ProxyChainDisabled', 'Proxy chain: disabled'));

  Parts := TStringList.Create;
  try
    Parts.Delimiter := '|';
    Parts.StrictDelimiter := True;

    if Settings.ShareEnabled then
    begin
      if Assigned(FRemoteProxyRuntime) and FRemoteProxyRuntime.HasHostService then
        StateText := Tr('Main.UI.ProxyChainStateRunning', 'running')
      else if IsSyncthingServiceConnected then
        StateText := Tr('Main.UI.ProxyChainStateConfigured', 'configured')
      else
        StateText := Tr('Main.UI.ProxyChainStatePending', 'pending');

      Parts.Add(TrFmt('Main.UI.ProxyChainHostFmt', 'Host %s %s:%d',
        [StateText, Settings.ShareTargetHost, Settings.ShareTargetPort]));
    end;

    if Settings.ClientEnabled then
    begin
      ListenPort := Settings.ClientListenPort;
      if Assigned(FRemoteProxyRuntime) and FRemoteProxyRuntime.HasClientService then
      begin
        StateText := Tr('Main.UI.ProxyChainStateRunning', 'running');
        ListenPort := FRemoteProxyRuntime.GetClientEffectiveListenPort;
      end
      else if IsSyncthingServiceConnected then
        StateText := Tr('Main.UI.ProxyChainStateConfigured', 'configured')
      else
        StateText := Tr('Main.UI.ProxyChainStatePending', 'pending');

      Parts.Add(TrFmt('Main.UI.ProxyChainClientFmt', 'Consumer %s %s:%d -> %s',
        [StateText, Settings.ClientListenHost, ListenPort,
         ShortDisplayDeviceID(Settings.ClientDeviceID)]));
    end;

    Result := TrFmt('Main.UI.ProxyChainSummaryFmt', 'Proxy chain: %s',
      [StringReplace(Parts.DelimitedText, '|', ' | ', [rfReplaceAll])]);
  finally
    Parts.Free;
  end;
end;

procedure TMainForm.AddDevicePlaceholderActions(AParent: TFmxObject; const ATop: Single);
var
  Layout: TLayout;
  BtnPrimary: TButton;
  BtnSecondary: TButton;
  OwnerComponent: TComponent;
  HealthState: TServiceHealthState;
  PrimaryAction: string;
  SecondaryAction: string;
  PrimaryText: string;
  SecondaryText: string;
begin
  if not Assigned(AParent) then
    Exit;

  PrimaryAction := '';
  SecondaryAction := '';
  PrimaryText := '';
  SecondaryText := '';
  HealthState := GetServiceHealthState;
  if AParent is TComponent then
    OwnerComponent := TComponent(AParent)
  else
    OwnerComponent := nil;

  if (HealthState = shPending) or (HealthState = shStarting) then
  begin
    PrimaryAction := 'retry-service';
    PrimaryText := Tr('Main.UI.RetryServiceAction', 'Retry Service');
    SecondaryAction := 'settings';
    SecondaryText := Tr('Main.UI.OpenSettingsAction', 'Open Settings');
  end
  else if HealthState = shMissing then
  begin
    PrimaryAction := 'settings';
    PrimaryText := Tr('Main.UI.OpenSettingsAction', 'Open Settings');
    SecondaryAction := 'retry-service';
    SecondaryText := Tr('Main.UI.RetryServiceAction', 'Retry Service');
  end
  else if (HealthState = shConnecting) or (HealthState = shApiError) then
  begin
    PrimaryAction := 'retry-service';
    PrimaryText := Tr('Main.UI.RetryServiceAction', 'Retry Service');
    SecondaryAction := 'settings';
    SecondaryText := Tr('Main.UI.OpenSettingsAction', 'Open Settings');
  end
  else
  begin
    PrimaryAction := 'other-computers';
    PrimaryText := Tr('Main.UI.OpenOtherComputersAction', 'Other Computers');
    SecondaryAction := 'local-sync';
    SecondaryText := Tr('Main.UI.OpenLocalSyncAction', 'Local Sync');
  end;

  Layout := TLayout.Create(OwnerComponent);
  Layout.Parent := AParent;
  Layout.Position.X := 20;
  Layout.Position.Y := ATop;
  Layout.Width := 280;
  Layout.Height := 28;
  Layout.Stored := False;

  BtnPrimary := TButton.Create(OwnerComponent);
  BtnPrimary.Parent := Layout;
  BtnPrimary.Position.X := 0;
  BtnPrimary.Position.Y := 0;
  BtnPrimary.Width := 128;
  BtnPrimary.Height := 28;
  BtnPrimary.Text := PrimaryText;
  BtnPrimary.TagString := PrimaryAction;
  BtnPrimary.OnClick := HandlePlaceholderActionClick;
  BtnPrimary.ShowHint := True;
  BtnPrimary.Hint := PrimaryText;

  BtnSecondary := TButton.Create(OwnerComponent);
  BtnSecondary.Parent := Layout;
  BtnSecondary.Position.X := 140;
  BtnSecondary.Position.Y := 0;
  BtnSecondary.Width := 128;
  BtnSecondary.Height := 28;
  BtnSecondary.Text := SecondaryText;
  BtnSecondary.TagString := SecondaryAction;
  BtnSecondary.OnClick := HandlePlaceholderActionClick;
  BtnSecondary.ShowHint := True;
  BtnSecondary.Hint := SecondaryText;
end;

procedure TMainForm.GetDevicePlaceholderCopy(out ATitle: string; out AHint: string);
var
  DetailText: string;
  HealthState: TServiceHealthState;
begin
  DetailText := GetServiceDiagnosticText;
  HealthState := GetServiceHealthState;

  if HealthState = shPending then
  begin
    ATitle := Tr('Main.UI.ServiceStartingTitle', 'Preparing Other Computers');
    AHint := Tr('Main.UI.ServiceStartingHint',
      'This area shows other computers and device status. The background service is still starting and will load here automatically.');
    Exit;
  end;

  if HealthState = shMissing then
  begin
    ATitle := Tr('Main.UI.ServiceMissingTitle', 'Cannot Show Other Computers');
    AHint := Tr('Main.UI.ServiceMissingHint',
      'Syncthing is not available yet. This area is used to show other computers, not a separate page. Please check the service path in Settings.');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', 'Reason: %s', [DetailText]);
    Exit;
  end;

  if HealthState = shApiError then
  begin
    ATitle := Tr('Main.UI.ServiceApiErrorTitle', 'Device Service Needs Attention');
    AHint := Tr('Main.UI.ServiceApiErrorHint',
      'Syncthing is already running, but OmniSync could not finish connecting to its API. Check the API address, config and key in Settings, then retry.');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', 'Reason: %s', [DetailText]);
    Exit;
  end;

  if HealthState = shConnecting then
  begin
    ATitle := Tr('Main.UI.ServiceConnectingTitle', 'Connecting Other Computers');
    AHint := Tr('Main.UI.ServiceConnectingHint',
      'The device service is running and OmniSync is connecting to it. Other computers will appear here after the connection is ready.');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', 'Reason: %s', [DetailText]);
    Exit;
  end;

  ATitle := Tr('Main.UI.ServiceStartingTitle', 'Preparing Other Computers');
  AHint := Tr('Main.UI.ServiceStartingHint',
    'This area shows other computers and device status. The background service is still starting and will load here automatically.');
  if DetailText <> '' then
    AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', 'Reason: %s', [DetailText]);
end;

function TMainForm.GetLocalDeviceID: string;
begin
  Result := '';
  if Assigned(FTaskManager) then
    Result := FTaskManager.GetSyncthingLocalDeviceID;
end;

function TMainForm.IsLocalDevice(const ADevice: TSTDevice): Boolean;
var
  LocalID: string;
begin
  Result := False;
  if not Assigned(ADevice) then
    Exit;

  LocalID := GetLocalDeviceID;
  if LocalID = '' then
    Exit;

  Result := SameText(Trim(ADevice.DeviceID), LocalID);
end;

function TMainForm.ShouldRefreshForTaskLog(const AMessage: string): Boolean;
begin
  Result :=
    StartsText('Syncthing:', AMessage) or
    StartsText(Format(T('TaskManager.Core.SyncthingDeviceConnected'), ['']), AMessage) or
    StartsText(Format(T('TaskManager.Core.SyncthingDeviceDisconnected'), ['']), AMessage);
end;

procedure TMainForm.ClearDeviceCards;
var
  Card: TFrameDeviceCard;
begin
  if not Assigned(FDeviceCards) then
    Exit;

  if Assigned(FDeviceCardMap) then
    FDeviceCardMap.Clear;

  while FDeviceCards.Count > 0 do
  begin
    Card := FDeviceCards[0];
    FDeviceCards.Delete(0);
    Card.Parent := nil;
    Card.Free;
  end;

  if Assigned(FlowLayoutCards) then
    FlowLayoutCards.Height := 0;
end;

procedure TMainForm.ClearDeviceList;
begin
  if Assigned(FDeviceListItemMap) then
    FDeviceListItemMap.Clear;
  if Assigned(FDeviceListBox) then
    FDeviceListBox.Clear;
end;

procedure TMainForm.AddPlaceholderCard(const ATitle: string; const AHint: string);
var
  Card: TFrameDeviceCard;
  TitleText: string;
  HintText: string;
  DefaultTitle: string;
  DefaultHint: string;
begin
  Card := TFrameDeviceCard.Create(nil);
  if not Assigned(FlowLayoutCards) then
  begin
    Card.Free;
    Exit;
  end;
  Card.Parent := FlowLayoutCards;
  Card.Width := 260;
  Card.Height := 120;
  Card.Margins.Right := 16;
  Card.Margins.Bottom := 16;
  GetDevicePlaceholderCopy(DefaultTitle, DefaultHint);
  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := DefaultTitle;
  if AHint <> '' then
    HintText := AHint
  else
    HintText := DefaultHint;
  Card.SetDeviceInfo('',
    TitleText,
    'empty',
    HintText);
  Card.ActionsEnabled := False;
  AddDevicePlaceholderActions(Card, 52);
  FDeviceCards.Add(Card);
  FlowLayoutCards.Height := 132;
end;

procedure TMainForm.AddPlaceholderListItem(const ATitle: string; const AHint: string);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  TitleLabel: TLabel;
  HintLabel: TLabel;
  TitleText: string;
  HintText: string;
  DefaultTitle: string;
  DefaultHint: string;
begin
  if not Assigned(FDeviceListBox) then
    Exit;

  GetDevicePlaceholderCopy(DefaultTitle, DefaultHint);
  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := DefaultTitle;
  if AHint <> '' then
    HintText := AHint
  else
    HintText := DefaultHint;

  Item := TListBoxItem.Create(FDeviceListBox);
  Item.Parent := FDeviceListBox;
  Item.Height := 120;
  Item.Selectable := False;
  Item.StyledSettings := [];

  Bg := TRectangle.Create(Item);
  Bg.Parent := Item;
  Bg.Align := TAlignLayout.Client;
  Bg.Fill.Color := TAppTheme.BgCard;
  Bg.Stroke.Color := TAppTheme.Border;
  Bg.XRadius := TAppTheme.CardRadius;
  Bg.YRadius := TAppTheme.CardRadius;
  Bg.HitTest := False;

  TitleLabel := TLabel.Create(Item);
  TitleLabel.Parent := Bg;
  TitleLabel.Position.X := 20;
  TitleLabel.Position.Y := 16;
  TitleLabel.Width := 320;
  TitleLabel.Height := 24;
  TitleLabel.StyledSettings := [];
  TitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  TitleLabel.TextSettings.Font.Size := 16;
  TitleLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  TitleLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  TitleLabel.Text := TitleText;
  TitleLabel.HitTest := False;

  HintLabel := TLabel.Create(Item);
  HintLabel.Parent := Bg;
  HintLabel.Position.X := 20;
  HintLabel.Position.Y := 46;
  HintLabel.Width := 520;
  HintLabel.Height := 22;
  HintLabel.StyledSettings := [];
  HintLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  HintLabel.TextSettings.Font.Size := 12;
  HintLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  HintLabel.WordWrap := True;
  HintLabel.Text := HintText;
  HintLabel.HitTest := False;

  AddDevicePlaceholderActions(Bg, 58);
end;

procedure TMainForm.AddDeviceCard(ADevice: TSTDevice);
var
  Card: TFrameDeviceCard;
  StatusText: string;
begin
  if not Assigned(FlowLayoutCards) then
    Exit;

  Card := TFrameDeviceCard.Create(nil);
  Card.Parent := FlowLayoutCards;
  Card.Width := 260;
  Card.Height := 84;
  Card.Margins.Right := 16;
  Card.Margins.Bottom := 16;

  if ADevice.Connected then
    StatusText := Tr('Main.UI.DeviceOnline', 'Online')
  else if ADevice.Paused then
    StatusText := Tr('Main.UI.DevicePaused', 'Paused')
  else
    StatusText := Tr('Main.UI.DeviceOffline', 'Offline');

  Card.SetDeviceInfo(ADevice.DeviceID, ADevice.Name, 'computer', StatusText);
  Card.ActionsEnabled := ADevice.DeviceID <> '';
  Card.QuickShareEnabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  Card.SyncEnabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  Card.ScreenShareEnabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  Card.OnQuickShareClick := HandleCardQuickShareClick;
  Card.OnSyncClick := HandleCardSyncClick;
  Card.OnScreenShareClick := HandleCardScreenShareClick;
  Card.OnFilesDropped := HandleCardFilesDropped;

  FDeviceCards.Add(Card);
  if ADevice.DeviceID <> '' then
    FDeviceCardMap.AddOrSetValue(ADevice.DeviceID, Card);
end;

procedure TMainForm.AddDeviceListItem(ADevice: TSTDevice);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  NameLabel: TLabel;
  StatusLabel: TLabel;
  DetailLabel: TLabel;
  ButtonLayout: TLayout;
  BtnQuickShare: TButton;
  BtnSync: TButton;
  BtnScreenShare: TButton;
  BtnCopyID: TButton;
  BtnDelete: TButton;
  StatusText: string;
begin
  if not Assigned(FDeviceListBox) then
    Exit;

  if ADevice.Connected then
    StatusText := Tr('Main.UI.DeviceOnline', 'Online')
  else if ADevice.Paused then
    StatusText := Tr('Main.UI.DevicePaused', 'Paused')
  else
    StatusText := Tr('Main.UI.DeviceOffline', 'Offline');

  Item := TListBoxItem.Create(FDeviceListBox);
  Item.Parent := FDeviceListBox;
  Item.Height := 92;
  Item.Selectable := False;
  Item.StyledSettings := [];

  Bg := TRectangle.Create(Item);
  Bg.Parent := Item;
  Bg.Align := TAlignLayout.Client;
  Bg.Fill.Color := TAppTheme.BgCard;
  Bg.Stroke.Color := TAppTheme.Border;
  Bg.XRadius := TAppTheme.CardRadius;
  Bg.YRadius := TAppTheme.CardRadius;
  Bg.HitTest := False;

  NameLabel := TLabel.Create(Item);
  NameLabel.Parent := Bg;
  NameLabel.Position.X := 18;
  NameLabel.Position.Y := 10;
  NameLabel.Width := 300;
  NameLabel.Height := 24;
  NameLabel.StyledSettings := [];
  NameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  NameLabel.TextSettings.Font.Size := 15;
  NameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  NameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  NameLabel.Text := ADevice.Name;
  NameLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Position.X := 18;
  StatusLabel.Position.Y := 38;
  StatusLabel.Width := 120;
  StatusLabel.Height := 20;
  StatusLabel.StyledSettings := [];
  StatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  StatusLabel.TextSettings.Font.Size := 12;
  if ADevice.Connected then
    StatusLabel.TextSettings.FontColor := $FF16A34A
  else
    StatusLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  StatusLabel.Text := StatusText;
  StatusLabel.HitTest := False;

  DetailLabel := TLabel.Create(Item);
  DetailLabel.Parent := Bg;
  DetailLabel.Position.X := 128;
  DetailLabel.Position.Y := 38;
  DetailLabel.Width := 320;
  DetailLabel.Height := 20;
  DetailLabel.StyledSettings := [];
  DetailLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  DetailLabel.TextSettings.Font.Size := 11;
  DetailLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  if ADevice.DeviceID <> '' then
    DetailLabel.Text := Copy(ADevice.DeviceID, 1, 12) + '...'
  else
    DetailLabel.Text := Tr('Main.UI.DevicePending', 'Pending');
  DetailLabel.HitTest := False;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 396;

  BtnScreenShare := TButton.Create(Item);
  BtnScreenShare.Parent := ButtonLayout;
  BtnScreenShare.Position.X := 158;
  BtnScreenShare.Position.Y := 28;
  BtnScreenShare.Width := 78;
  BtnScreenShare.Height := 26;
  BtnScreenShare.Text := Tr('DeviceCard.ScreenShare', 'Share Screen');
  BtnScreenShare.TagString := ADevice.DeviceID;
  BtnScreenShare.Hint := TrFmt('Main.UI.DeviceScreenShareHintFmt',
    'Open share screen for %s', [ADevice.Name]);
  BtnScreenShare.ShowHint := True;
  BtnScreenShare.Enabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  BtnScreenShare.OnClick := HandleListScreenShareClick;
  BtnScreenShare.HitTest := True;

  BtnSync := TButton.Create(Item);
  BtnSync.Parent := ButtonLayout;
  BtnSync.Position.X := 80;
  BtnSync.Position.Y := 28;
  BtnSync.Width := 70;
  BtnSync.Height := 26;
  BtnSync.Text := Tr('DeviceCard.Sync', 'Sync');
  BtnSync.TagString := ADevice.DeviceID;
  BtnSync.Hint := TrFmt('Main.UI.DeviceSyncHintFmt',
    'Create or manage sync with %s', [ADevice.Name]);
  BtnSync.ShowHint := True;
  BtnSync.Enabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  BtnSync.OnClick := HandleListSyncClick;
  BtnSync.HitTest := True;

  BtnQuickShare := TButton.Create(Item);
  BtnQuickShare.Parent := ButtonLayout;
  BtnQuickShare.Position.X := 0;
  BtnQuickShare.Position.Y := 28;
  BtnQuickShare.Width := 72;
  BtnQuickShare.Height := 26;
  BtnQuickShare.Text := Tr('DeviceCard.QuickShare', 'Quick');
  BtnQuickShare.TagString := ADevice.DeviceID;
  BtnQuickShare.Hint := TrFmt('Main.UI.DeviceQuickShareHintFmt',
    'Quick share with %s', [ADevice.Name]);
  BtnQuickShare.ShowHint := True;
  BtnQuickShare.Enabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  BtnQuickShare.OnClick := HandleListQuickShareClick;
  BtnQuickShare.HitTest := True;

  BtnCopyID := TButton.Create(Item);
  BtnCopyID.Parent := ButtonLayout;
  BtnCopyID.Position.X := 244;
  BtnCopyID.Position.Y := 28;
  BtnCopyID.Width := 72;
  BtnCopyID.Height := 26;
  BtnCopyID.Text := Tr('Main.UI.CopyDeviceID', 'Copy ID');
  BtnCopyID.TagString := ADevice.DeviceID;
  BtnCopyID.Hint := Tr('Main.UI.CopyDeviceIDHint', 'Copy this machine device ID');
  BtnCopyID.ShowHint := True;
  BtnCopyID.Enabled := ADevice.DeviceID <> '';
  BtnCopyID.OnClick := HandleListCopyDeviceIDClick;
  BtnCopyID.HitTest := True;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Position.X := 324;
  BtnDelete.Position.Y := 28;
  BtnDelete.Width := 66;
  BtnDelete.Height := 26;
  BtnDelete.Text := Tr('Common.Delete', 'Delete');
  BtnDelete.TagString := ADevice.DeviceID;
  BtnDelete.Hint := ADevice.Name;
  BtnDelete.ShowHint := True;
  BtnDelete.Enabled := ADevice.DeviceID <> '';
  BtnDelete.OnClick := HandleListDeleteDeviceClick;
  BtnDelete.HitTest := True;
end;

procedure TMainForm.RefreshDeviceCards;
var
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
  CardRows: Integer;
  RenderedCount: Integer;
  EmptyTitle: string;
  EmptyHint: string;
  ExistingCard: TFrameDeviceCard;
  DevicesToKeep: TList<string>;
  Key: string;
begin
  ApplyDeviceViewMode;

  if not EnsureTaskManagerReady then
  begin
    ClearDeviceCards;
    ClearDeviceList;
    FOnlineDeviceCount := 0;
    if FDeviceViewMode = dvmList then
      AddPlaceholderListItem
    else
      AddPlaceholderCard;
    UpdateSelfStatus;
    UpdateStatusBar;
    Exit;
  end;

  if not IsSyncthingServiceConnected then
  begin
    ClearDeviceCards;
    ClearDeviceList;
    FOnlineDeviceCount := 0;
    if FDeviceViewMode = dvmList then
      AddPlaceholderListItem
    else
      AddPlaceholderCard;
    UpdateSelfStatus;
    UpdateStatusBar;
    Exit;
  end;

  Devices := nil;
  try
    try
      Devices := FTaskManager.GetSyncthingDeviceSnapshot;
    except
      on E: Exception do
        Log(TrFmt('Main.UI.DeviceListReadFailedFmt', 'Failed to load device list: %s', [E.Message]), 2);
    end;

    if (Devices = nil) or (Devices.Count = 0) then
    begin
      ClearDeviceCards;
      ClearDeviceList;
      FOnlineDeviceCount := 0;
      EmptyTitle := Tr('Main.UI.NoPeerDevicesTitle', 'No Other Computers Yet');
      EmptyHint := Tr('Main.UI.NoPeerDevicesHint',
        'Use Local Sync to sync folders on this PC, or click Other Computers to connect another computer.');
      if FDeviceViewMode = dvmList then
        AddPlaceholderListItem(EmptyTitle, EmptyHint)
      else
        AddPlaceholderCard(EmptyTitle, EmptyHint);
      UpdateStatusBar;
      Exit;
    end;

    FOnlineDeviceCount := 0;
    RenderedCount := 0;
    DevicesToKeep := TList<string>.Create;
    try
    if (FDeviceViewMode = dvmCards) and (FDeviceCards.Count > 0) and
       (FDeviceCardMap.Count = 0) then
      ClearDeviceCards;

    // 1. Update existing or add new
    for Device in Devices do
    begin
      if IsLocalDevice(Device) then Continue;
      
      DevicesToKeep.Add(Device.DeviceID);
      if Device.Connected then
        Inc(FOnlineDeviceCount);

      if FDeviceViewMode = dvmCards then
      begin
        if FDeviceCardMap.TryGetValue(Device.DeviceID, ExistingCard) then
        begin
          // Update existing card status
          var StatusText: string;
          if Device.Connected then StatusText := Tr('Main.UI.DeviceOnline', 'Online')
          else if Device.Paused then StatusText := Tr('Main.UI.DevicePaused', 'Paused')
          else StatusText := Tr('Main.UI.DeviceOffline', 'Offline');
          ExistingCard.SetDeviceInfo(Device.DeviceID, Device.Name, 'computer', StatusText);
          ExistingCard.ActionsEnabled := Device.DeviceID <> '';
          ExistingCard.QuickShareEnabled := (Device.DeviceID <> '') and Device.Connected;
          ExistingCard.SyncEnabled := (Device.DeviceID <> '') and Device.Connected;
          ExistingCard.ScreenShareEnabled := (Device.DeviceID <> '') and Device.Connected;
        end
        else
          AddDeviceCard(Device);
        Inc(RenderedCount);
      end
      else // dvmList
      begin
        // List mode still uses full refresh for simplicity in this pass
        if RenderedCount = 0 then ClearDeviceList; 
        AddDeviceListItem(Device);
        Inc(RenderedCount);
      end;
    end;

    // 2. Remove gone devices (for Cards mode)
    if FDeviceViewMode = dvmCards then
    begin
      var KeysToRemove: TList<string>;
      KeysToRemove := TList<string>.Create;
      try
        for Key in FDeviceCardMap.Keys do
          if not DevicesToKeep.Contains(Key) then
            KeysToRemove.Add(Key);
            
        for Key in KeysToRemove do
        begin
          var Card := FDeviceCardMap[Key];
          FDeviceCardMap.Remove(Key);
          FDeviceCards.Remove(Card);
          Card.Parent := nil;
          Card.Free;
        end;
      finally
        KeysToRemove.Free;
      end;
      
      if RenderedCount > 0 then
      begin
        CardRows := (FDeviceCards.Count + 2) div 3;
        if CardRows < 1 then CardRows := 1;
        FlowLayoutCards.Height := CardRows * 100;
      end;
    end; // if Cards mode
    finally
      DevicesToKeep.Free;
    end;
  finally
    Devices.Free;
  end;

  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.ClearTaskList;
begin
  if Assigned(FTaskListBox) then
    FTaskListBox.Clear;
end;

procedure TMainForm.ClearRemoteTaskList;
begin
  if Assigned(FRemoteTaskListBox) then
    FRemoteTaskListBox.Clear;
end;

procedure TMainForm.AddTaskListPlaceholder(const AText: string);
var
  Item: TListBoxItem;
  LabelCtrl: TLabel;
begin
  if not Assigned(FTaskListBox) then
    Exit;

  Item := TListBoxItem.Create(FTaskListBox);
  Item.Parent := FTaskListBox;
  Item.Height := 44;
  Item.Selectable := False;

  LabelCtrl := TLabel.Create(Item);
  LabelCtrl.Parent := Item;
  LabelCtrl.Align := TAlignLayout.Client;
  LabelCtrl.StyledSettings := [];
  LabelCtrl.TextSettings.Font.Family := TAppTheme.FontFamily;
  LabelCtrl.TextSettings.Font.Size := 12;
  LabelCtrl.TextSettings.FontColor := TAppTheme.TextSecondary;
  LabelCtrl.TextSettings.VertAlign := TTextAlign.Center;
  LabelCtrl.Text := AText;
  LabelCtrl.HitTest := False;
end;

procedure TMainForm.AddRemoteTaskListPlaceholder(const AText: string);
var
  Item: TListBoxItem;
  LabelCtrl: TLabel;
begin
  if not Assigned(FRemoteTaskListBox) then
    Exit;

  Item := TListBoxItem.Create(FRemoteTaskListBox);
  Item.Parent := FRemoteTaskListBox;
  Item.Height := 54;
  Item.Selectable := False;
  Item.StyledSettings := [];

  LabelCtrl := TLabel.Create(Item);
  LabelCtrl.Parent := Item;
  LabelCtrl.Align := TAlignLayout.Client;
  LabelCtrl.Margins.Left := 12;
  LabelCtrl.Margins.Right := 12;
  LabelCtrl.StyledSettings := [];
  LabelCtrl.TextSettings.Font.Family := TAppTheme.FontFamily;
  LabelCtrl.TextSettings.Font.Size := 11;
  LabelCtrl.TextSettings.FontColor := TAppTheme.TextSecondary;
  LabelCtrl.TextSettings.VertAlign := TTextAlign.Center;
  LabelCtrl.Text := AText;
  LabelCtrl.HitTest := False;
end;

class function TMainForm.GetTaskStatusText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskStatusUnknown', 'Unknown'));

  case ATask.Status of
    otsRunning:
      begin
        if ATask.LocalTaskData.SyncMode = 1 then
        begin
          if ATask.RuntimePhase = otrpPreparing then
            Result := Tr('Main.UI.TaskPreparingRealtime', 'Preparing watch and initial scan')
          else if ATask.RuntimePhase = otrpWatchingAndScanning then
          begin
            if (ATask.Progress > 0) and (ATask.Progress < 100) then
              Result := TrFmt('Main.UI.TaskWatchingAndScanFmt',
                'Watching changes, initial scan %.0f%%', [ATask.Progress])
            else
              Result := Tr('Main.UI.TaskWatchingAndScan',
                'Watching changes, initial scan running');
          end
          else if (ATask.Progress > 0) and (ATask.Progress < 100) then
          begin
            if Trim(ATask.CurrentFile) <> '' then
              Result := TrFmt('Main.UI.TaskSyncingFmt', 'Syncing %.0f%%', [ATask.Progress])
            else
              Result := TrFmt('Main.UI.TaskInitialScanFmt', 'Initial scan %.0f%%', [ATask.Progress]);
          end
          else if ATask.LastSync > 0 then
            Result := Tr('Main.UI.TaskWatching', 'Watching for changes')
          else
            Result := Tr('Main.UI.TaskPreparingRealtime', 'Preparing watch and initial scan');
        end
        else
          Result := TrFmt('Main.UI.TaskRunningFmt', 'Running %.0f%%', [ATask.Progress]);
      end;
    otsPaused:
      Result := Tr('Main.UI.TaskPaused', 'Paused');
    otsComplete:
      Result := Tr('Main.UI.TaskCompleted', 'Completed');
    otsError:
      Result := Tr('Main.UI.TaskError', 'Error');
  else
    Result := Tr('Main.UI.TaskIdle', 'Idle');
  end;
end;

class function TMainForm.GetTaskLastSyncText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskNeverSynced', 'No completed sync yet'));

  if ATask.LastSync > 0 then
    Result := TrFmt('Main.UI.TaskLastSyncFmt', 'Recent sync %s',
      [FormatDateTime('yyyy-mm-dd hh:nn', ATask.LastSync)])
  else
    Result := Tr('Main.UI.TaskNeverSynced', 'No completed sync yet');
end;

class function TMainForm.GetTaskDisplayFileName(const APath: string): string;
begin
  Result := Trim(ExtractFileName(Trim(APath)));
  if Result = '' then
    Result := Trim(APath);
end;

class function TMainForm.BuildLocalTaskOverviewText(const ATasks: TArray<TOmniTask>): string;
var
  Task: TOmniTask;
  RunningCount: Integer;
  PausedCount: Integer;
  ErrorCount: Integer;
  FocusTask: TOmniTask;
  FocusScore: Integer;
  CurrentScore: Integer;
  FocusText: string;
begin
  if Length(ATasks) = 0 then
    Exit(Tr('Main.UI.TaskSummaryNoTasks',
      'No local sync tasks yet. Click Local Sync to create your first task.'));

  RunningCount := 0;
  PausedCount := 0;
  ErrorCount := 0;
  FocusTask := nil;
  FocusScore := Low(Integer);

  for Task in ATasks do
  begin
    case Task.Status of
      otsRunning: Inc(RunningCount);
      otsPaused: Inc(PausedCount);
      otsError: Inc(ErrorCount);
    end;

    CurrentScore := 0;
    case Task.Status of
      otsError:
        CurrentScore := 500;
      otsRunning:
        begin
          CurrentScore := 300;
          if Trim(Task.CurrentFile) <> '' then
            Inc(CurrentScore, 80)
          else if Task.RuntimePhase = otrpWatchingAndScanning then
            Inc(CurrentScore, 70)
          else if Task.RuntimePhase = otrpPreparing then
            Inc(CurrentScore, 60)
          else if Task.LocalTaskData.SyncMode = 1 then
            Inc(CurrentScore, 50);
        end;
      otsPaused:
        CurrentScore := 200;
      otsComplete:
        CurrentScore := 100;
    end;

    if (FocusTask = nil) or (CurrentScore > FocusScore) then
    begin
      FocusTask := Task;
      FocusScore := CurrentScore;
    end;
  end;

  Result := TrFmt('Main.UI.TaskSummaryCountsFmt',
    'Total %d | Running %d | Paused %d | Error %d',
    [Length(ATasks), RunningCount, PausedCount, ErrorCount]);

  if Assigned(FocusTask) then
  begin
    FocusText := GetTaskStatusText(FocusTask);
    if Trim(FocusTask.CurrentFile) <> '' then
      FocusText := FocusText + ' | ' + TrFmt('Main.UI.TaskCurrentFileFmt',
        'File: %s', [GetTaskDisplayFileName(FocusTask.CurrentFile)])
    else
      FocusText := FocusText + ' | ' + GetTaskLastSyncText(FocusTask);
    Result := Result + ' | ' + TrFmt('Main.UI.TaskSummaryFocusFmt',
      'Focus: %s - %s', [FocusTask.Name, FocusText]);
  end;
end;

function TMainForm.BuildLocalTaskLogSignature(ATask: TOmniTask; out AMessage: string;
  out ALevel: Integer): string;
var
  FileName: string;
begin
  Result := '';
  AMessage := '';
  ALevel := 0;

  if not Assigned(ATask) or (ATask.TaskType <> ottLocal) then
    Exit;

  case ATask.Status of
    otsRunning:
      begin
        FileName := GetTaskDisplayFileName(ATask.CurrentFile);
        if FileName <> '' then
        begin
          Result := 'running:file:' + AnsiLowerCase(FileName);
          AMessage := TrFmt('Main.UI.LocalTaskLogSyncingFmt',
            'Local task "%s" is syncing %s', [ATask.Name, FileName]);
          Exit;
        end;

        if ATask.LocalTaskData.SyncMode = 1 then
        begin
          if ATask.RuntimePhase = otrpPreparing then
          begin
            Result := 'running:preparing';
            AMessage := TrFmt('Main.UI.LocalTaskLogPreparingFmt',
              'Local task "%s" is preparing watch and initial scan', [ATask.Name]);
          end
          else if ATask.RuntimePhase = otrpWatchingAndScanning then
          begin
            if (ATask.Progress > 0) and (ATask.Progress < 100) then
            begin
              Result := 'running:watching-scan:' + IntToStr(Round(ATask.Progress));
              AMessage := TrFmt('Main.UI.LocalTaskLogWatchingAndScanFmt',
                'Local task "%s" is watching changes and scanning initial data (%.0f%%)', [ATask.Name, ATask.Progress]);
            end
            else
            begin
              Result := 'running:watching-scan';
              AMessage := TrFmt('Main.UI.LocalTaskLogWatchingAndScanNoProgressFmt',
                'Local task "%s" is watching changes and scanning initial data', [ATask.Name]);
            end;
          end
          else if (ATask.Progress > 0) and (ATask.Progress < 100) then
          begin
            Result := 'running:initial-scan:' + IntToStr(Round(ATask.Progress));
            AMessage := TrFmt('Main.UI.LocalTaskLogInitialScanFmt',
              'Local task "%s" is running its initial scan (%.0f%%)', [ATask.Name, ATask.Progress]);
          end
          else if ATask.LastSync > 0 then
          begin
            Result := 'running:watching';
            AMessage := TrFmt('Main.UI.LocalTaskLogWatchingFmt',
              'Local task "%s" is watching for changes', [ATask.Name]);
          end
          else
          begin
            Result := 'running:preparing';
            AMessage := TrFmt('Main.UI.LocalTaskLogPreparingFmt',
              'Local task "%s" is preparing watch and initial scan', [ATask.Name]);
          end;
        end
        else
        begin
          Result := 'running:manual';
          AMessage := TrFmt('Main.UI.LocalTaskLogRunningFmt',
            'Local task "%s" is running', [ATask.Name]);
        end;
      end;
    otsPaused:
      begin
        Result := 'paused';
        ALevel := 1;
        AMessage := TrFmt('Main.UI.LocalTaskLogPausedFmt',
          'Local task "%s" is paused', [ATask.Name]);
      end;
    otsComplete:
      begin
        Result := 'complete';
        AMessage := TrFmt('Main.UI.LocalTaskLogCompletedFmt',
          'Local task "%s" completed', [ATask.Name]);
      end;
    otsError:
      begin
        Result := 'error';
        ALevel := 2;
        AMessage := TrFmt('Main.UI.LocalTaskLogErrorFmt',
          'Local task "%s" needs attention', [ATask.Name]);
      end;
  end;
end;

procedure TMainForm.MaybeLogLocalTaskSummary(ATask: TOmniTask);
var
  Signature: string;
  PrevSignature: string;
  MessageText: string;
  Level: Integer;
begin
  if not Assigned(ATask) or (ATask.TaskType <> ottLocal) then
    Exit;
  if not Assigned(FLocalTaskLogState) then
    Exit;

  Signature := BuildLocalTaskLogSignature(ATask, MessageText, Level);
  if Signature = '' then
  begin
    FLocalTaskLogState.Remove(ATask.ID);
    Exit;
  end;

  if FLocalTaskLogState.TryGetValue(ATask.ID, PrevSignature) and
     SameText(PrevSignature, Signature) then
    Exit;

  FLocalTaskLogState.AddOrSetValue(ATask.ID, Signature);
  Log(MessageText, Level);
end;

class function TMainForm.GetLocalTaskModeText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskModeUnknown', 'Unknown'));

  if ATask.LocalTaskData.SyncMode = 1 then
    Result := T('SyncMode.Realtime')
  else
    Result := T('SyncMode.Manual');

  if (Result = '') or SameText(Result, 'SyncMode.Realtime') then
    Result := Tr('Main.UI.TaskModeRealtime', 'Realtime')
  else if SameText(Result, 'SyncMode.Manual') then
    Result := Tr('Main.UI.TaskModeManual', 'Manual');
end;

class function TMainForm.GetLocalTaskDirectionText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskDirectionUnknown', 'Unknown'));

  case ATask.LocalTaskData.SyncDirection of
    1: Result := T('LocalTask.DirectionReverse');
    2: Result := T('LocalTask.DirectionTwoWay');
  else
    Result := T('LocalTask.DirectionOneWay');
  end;

  if (Result = '') or SameText(Result, 'LocalTask.DirectionOneWay') then
    Result := Tr('Main.UI.TaskDirectionOneWay', 'One-way')
  else if SameText(Result, 'LocalTask.DirectionReverse') then
    Result := Tr('Main.UI.TaskDirectionReverse', 'Reverse')
  else if SameText(Result, 'LocalTask.DirectionTwoWay') then
    Result := Tr('Main.UI.TaskDirectionTwoWay', 'Two-way');
end;

class function TMainForm.BuildLocalTaskListItem(AOwner: TComponent; AListBox: TListBox;
  ATask: TOmniTask; const AOpenSourceHandler, AOpenTargetHandler,
  AToggleHandler, AEditHandler, ADeleteHandler: TNotifyEvent): TListBoxItem;
var
  Item: TListBoxItem;
  Bg: TRectangle;
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  ButtonLayout: TLayout;
  BtnOpenSource: TButton;
  BtnOpenTarget: TButton;
  BtnToggle: TButton;
  BtnEdit: TButton;
  BtnDelete: TButton;
  StatusText: string;
  PathText: string;
  MetaText: string;
begin
  Result := nil;
  if not Assigned(AListBox) or not Assigned(ATask) then
    Exit;

  Item := TListBoxItem.Create(AListBox);
  Item.Parent := AListBox;
  Item.Height := 52;
  Item.Selectable := False;

  Bg := TRectangle.Create(Item);
  Bg.Parent := Item;
  Bg.Align := TAlignLayout.Client;
  Bg.Fill.Color := TAppTheme.BgMain;
  Bg.Stroke.Color := TAppTheme.Border;
  Bg.XRadius := 10;
  Bg.YRadius := 10;
  Bg.HitTest := False;

  NameLabel := TLabel.Create(Item);
  NameLabel.Parent := Bg;
  NameLabel.Position.X := 12;
  NameLabel.Position.Y := 6;
  NameLabel.Width := 210;
  NameLabel.Height := 16;
  NameLabel.StyledSettings := [];
  NameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  NameLabel.TextSettings.Font.Size := 12;
  NameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  NameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  NameLabel.Text := ATask.Name;
  NameLabel.HitTest := False;

  PathLabel := TLabel.Create(Item);
  PathLabel.Parent := Bg;
  PathLabel.Position.X := 12;
  PathLabel.Position.Y := 21;
  PathLabel.Width := 280;
  PathLabel.Height := 14;
  PathLabel.StyledSettings := [];
  PathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  PathLabel.TextSettings.Font.Size := 9;
  PathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  PathLabel.WordWrap := False;
  PathText := TrFmt('Main.UI.TaskPathFmt', 'A: %s | B: %s', [ATask.SourcePath, ATask.TargetPath]);
  PathLabel.Text := PathText;
  PathLabel.Hint := PathText;
  PathLabel.ShowHint := True;
  PathLabel.HitTest := False;

  MetaLabel := TLabel.Create(Item);
  MetaLabel.Parent := Bg;
  MetaLabel.Position.X := 12;
  MetaLabel.Position.Y := 35;
  MetaLabel.Width := 280;
  MetaLabel.Height := 12;
  MetaLabel.StyledSettings := [];
  MetaLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  MetaLabel.TextSettings.Font.Size := 9;
  MetaLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  MetaText := TrFmt('Main.UI.TaskMetaFmt', '%s | %s', [GetLocalTaskModeText(ATask), GetLocalTaskDirectionText(ATask)]);
  if Trim(ATask.CurrentFile) <> '' then
    MetaText := MetaText + ' | ' +
      TrFmt('Main.UI.TaskCurrentFileFmt', 'File: %s', [ExtractFileName(ATask.CurrentFile)]);
  MetaLabel.Text := MetaText;
  MetaLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Position.X := 206;
  StatusLabel.Position.Y := 6;
  StatusLabel.Width := 190;
  StatusLabel.Height := 14;
  StatusLabel.StyledSettings := [];
  StatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  StatusLabel.TextSettings.Font.Size := 9;
  StatusLabel.TextSettings.HorzAlign := TTextAlign.Trailing;
  case ATask.Status of
    otsRunning: StatusLabel.TextSettings.FontColor := $FF16A34A;
    otsPaused: StatusLabel.TextSettings.FontColor := $FFF59E0B;
    otsError: StatusLabel.TextSettings.FontColor := $FFDC2626;
  else
    StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  end;
  StatusText := GetTaskStatusText(ATask);
  StatusText := StatusText + ' | ' + GetTaskLastSyncText(ATask);
  StatusLabel.Text := StatusText;
  StatusLabel.HitTest := False;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 274;
  ButtonLayout.BringToFront;

  BtnOpenTarget := TButton.Create(Item);
  BtnOpenTarget.Parent := ButtonLayout;
  BtnOpenTarget.Position.X := 56;
  BtnOpenTarget.Position.Y := 14;
  BtnOpenTarget.Width := 50;
  BtnOpenTarget.Height := 22;
  BtnOpenTarget.Name := 'BtnOpenTarget';
  BtnOpenTarget.Text := Tr('Main.UI.OpenTarget', 'Target');
  BtnOpenTarget.HitTest := True;
  BtnOpenTarget.Cursor := crHandPoint;
  BtnOpenTarget.Hint := Tr('Main.UI.OpenTargetHint', 'Open target folder');
  BtnOpenTarget.ShowHint := True;
  BtnOpenTarget.TagString := ATask.TargetPath;
  BtnOpenTarget.OnClick := AOpenTargetHandler;

  BtnOpenSource := TButton.Create(Item);
  BtnOpenSource.Parent := ButtonLayout;
  BtnOpenSource.Position.X := 0;
  BtnOpenSource.Position.Y := 14;
  BtnOpenSource.Width := 50;
  BtnOpenSource.Height := 22;
  BtnOpenSource.Name := 'BtnOpenSource';
  BtnOpenSource.Text := Tr('Main.UI.OpenSource', 'Source');
  BtnOpenSource.HitTest := True;
  BtnOpenSource.Cursor := crHandPoint;
  BtnOpenSource.Hint := Tr('Main.UI.OpenSourceHint', 'Open source folder');
  BtnOpenSource.ShowHint := True;
  BtnOpenSource.TagString := ATask.SourcePath;
  BtnOpenSource.OnClick := AOpenSourceHandler;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Position.X := 224;
  BtnDelete.Position.Y := 14;
  BtnDelete.Width := 50;
  BtnDelete.Height := 22;
  BtnDelete.Name := 'BtnDelete';
  BtnDelete.Text := Tr('Common.Delete', 'Delete');
  BtnDelete.HitTest := True;
  BtnDelete.Cursor := crHandPoint;
  BtnDelete.Hint := Tr('Main.UI.DeleteTaskHint', 'Delete this local sync task');
  BtnDelete.ShowHint := True;
  BtnDelete.TagString := ATask.ID;
  BtnDelete.OnClick := ADeleteHandler;

  BtnEdit := TButton.Create(Item);
  BtnEdit.Parent := ButtonLayout;
  BtnEdit.Position.X := 168;
  BtnEdit.Position.Y := 14;
  BtnEdit.Width := 50;
  BtnEdit.Height := 22;
  BtnEdit.Name := 'BtnEdit';
  BtnEdit.Text := Tr('Common.Edit', 'Edit');
  BtnEdit.HitTest := True;
  BtnEdit.Cursor := crHandPoint;
  BtnEdit.Hint := Tr('Main.UI.EditTaskHint', 'Edit this local sync task');
  BtnEdit.ShowHint := True;
  BtnEdit.TagString := ATask.ID;
  BtnEdit.OnClick := AEditHandler;

  BtnToggle := TButton.Create(Item);
  BtnToggle.Parent := ButtonLayout;
  BtnToggle.Position.X := 112;
  BtnToggle.Position.Y := 14;
  BtnToggle.Width := 50;
  BtnToggle.Height := 22;
  BtnToggle.Name := 'BtnToggle';
  if ATask.Status = otsRunning then
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', 'Pause')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', 'Start');
  BtnToggle.HitTest := True;
  BtnToggle.Cursor := crHandPoint;
  BtnToggle.Hint := Tr('Main.UI.ToggleTaskHint', 'Start or pause this local sync task');
  BtnToggle.ShowHint := True;
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := AToggleHandler;
  Result := Item;
end;

procedure TMainForm.AddLocalTaskListItem(ATask: TOmniTask);
begin
  BuildLocalTaskListItem(Self, FTaskListBox, ATask,
    HandleLocalTaskOpenSourceClick,
    HandleLocalTaskOpenTargetClick,
    HandleLocalTaskToggleClick,
    HandleLocalTaskEditClick,
    HandleLocalTaskDeleteClick);
end;

procedure TMainForm.AddRemoteTaskListItem(ATask: TOmniTask);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  NameLabel: TLabel;
  PathLabel: TLabel;
  StatusLabel: TLabel;
  ButtonLayout: TLayout;
  BtnToggle: TButton;
  BtnDelete: TButton;
  PathText: string;
begin
  if not Assigned(FRemoteTaskListBox) or not Assigned(ATask) then
    Exit;

  Item := TListBoxItem.Create(FRemoteTaskListBox);
  Item.Parent := FRemoteTaskListBox;
  Item.Height := 58;
  Item.Selectable := False;
  Item.StyledSettings := [];

  Bg := TRectangle.Create(Item);
  Bg.Parent := Item;
  Bg.Align := TAlignLayout.Client;
  Bg.Fill.Color := TAppTheme.BgMain;
  Bg.Stroke.Color := TAppTheme.Border;
  Bg.XRadius := 10;
  Bg.YRadius := 10;
  Bg.HitTest := False;

  NameLabel := TLabel.Create(Item);
  NameLabel.Parent := Bg;
  NameLabel.Position.X := 12;
  NameLabel.Position.Y := 8;
  NameLabel.Width := 320;
  NameLabel.Height := 18;
  NameLabel.StyledSettings := [];
  NameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  NameLabel.TextSettings.Font.Size := 12;
  NameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  NameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  NameLabel.Text := ATask.Name;
  NameLabel.HitTest := False;

  PathLabel := TLabel.Create(Item);
  PathLabel.Parent := Bg;
  PathLabel.Position.X := 12;
  PathLabel.Position.Y := 30;
  PathLabel.Width := 420;
  PathLabel.Height := 14;
  PathLabel.StyledSettings := [];
  PathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  PathLabel.TextSettings.Font.Size := 9;
  PathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  PathText := ATask.SourcePath;
  if Assigned(ATask) and (ATask.RemoteTaskData.FolderID <> '') then
    PathText := PathText + ' | ' + ATask.RemoteTaskData.FolderID;
  PathLabel.Text := PathText;
  PathLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Position.X := 438;
  StatusLabel.Position.Y := 8;
  StatusLabel.Width := 160;
  StatusLabel.Height := 18;
  StatusLabel.StyledSettings := [];
  StatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  StatusLabel.TextSettings.Font.Size := 10;
  StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  StatusLabel.TextSettings.HorzAlign := TTextAlign.Trailing;
  StatusLabel.Text := GetTaskStatusText(ATask);
  StatusLabel.HitTest := False;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 146;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Position.X := 76;
  BtnDelete.Position.Y := 16;
  BtnDelete.Width := 64;
  BtnDelete.Height := 24;
  BtnDelete.Text := Tr('Common.Delete', 'Delete');
  BtnDelete.TagString := ATask.ID;
  BtnDelete.OnClick := HandleRemoteTaskDeleteClick;
  BtnDelete.HitTest := True;

  BtnToggle := TButton.Create(Item);
  BtnToggle.Parent := ButtonLayout;
  BtnToggle.Position.X := 0;
  BtnToggle.Position.Y := 16;
  BtnToggle.Width := 68;
  BtnToggle.Height := 24;
  if ATask.Status = otsRunning then
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', 'Pause')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', 'Start');
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := HandleRemoteTaskToggleClick;
  BtnToggle.HitTest := True;
end;

procedure TMainForm.UpdateTaskSummary;
var
  Tasks: TArray<TOmniTask>;
begin
  if not Assigned(FLblTaskSummary) then
    Exit;

  FLblTaskSummary.Hint := Tr('Main.UI.TaskSummaryHint',
    'Realtime tasks usually pass through preparing, then watching changes while the initial scan continues in the background. If you see those states, the task is still working.');

  if not Assigned(FTaskManager) then
  begin
    FLblTaskSummary.Text := Tr('Main.UI.TaskSummaryPending',
      'Waiting for local task service...');
    Exit;
  end;

  Tasks := FTaskManager.GetLocalTasks;
  FLblTaskSummary.Text := BuildLocalTaskOverviewText(Tasks);
end;

procedure TMainForm.UpdateRemoteTaskSummary;
var
  Tasks: TArray<TOmniTask>;
  RunningCount: Integer;
  I: Integer;
begin
  if not Assigned(FLblRemoteTaskSummary) then
    Exit;

  if not Assigned(FTaskManager) then
  begin
    FLblRemoteTaskSummary.Text := Tr('Main.UI.RemoteTaskSummaryPending',
      'Waiting for remote sync tasks...');
    Exit;
  end;

  Tasks := FTaskManager.GetRemoteTasks;
  RunningCount := 0;
  for I := 0 to High(Tasks) do
    if Assigned(Tasks[I]) and (Tasks[I].Status = otsRunning) then
      Inc(RunningCount);
  FLblRemoteTaskSummary.Text := TrFmt('Main.UI.RemoteTaskSummaryFmt',
    'Total %d | Running %d', [Length(Tasks), RunningCount]);
end;

procedure TMainForm.UpdateMachineStatusSummary;
var
  LocalID: string;
  SummaryText: string;
  DetailText: string;
begin
  if not Assigned(FLblMachineStatusSummary) then
    Exit;

  LocalID := GetLocalDeviceID;
  if LocalID <> '' then
    LocalID := Copy(LocalID, 1, 12) + '...'
  else
    LocalID := Tr('Main.UI.DevicePending', 'Pending');

  SummaryText := TrFmt('Main.UI.LocalMachineStatusSummaryFmt',
    'Device service: %s | Local ID: %s | Remote sync depends on this service being online',
    [GetServiceStateText, LocalID]);

  DetailText := GetServiceDiagnosticText;
  if DetailText <> '' then
    SummaryText := SummaryText + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', 'Reason: %s', [DetailText]);

  FLblMachineStatusSummary.Text := SummaryText;
end;

procedure TMainForm.RefreshLocalTaskList;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FTaskListBox) then
    Exit;

  ClearTaskList;

  if not EnsureTaskManagerReady then
  begin
    AddTaskListPlaceholder(Tr('Main.UI.TaskListLoading', 'Loading local tasks...'));
    UpdateTaskSummary;
    Exit;
  end;

  Tasks := FTaskManager.GetLocalTasks;
  if Length(Tasks) = 0 then
  begin
    AddTaskListPlaceholder(Tr('Main.UI.NoLocalTasksHint',
      'No local sync tasks yet. Click Local Sync to create your first task.'));
    UpdateTaskSummary;
    Exit;
  end;

  for Task in Tasks do
    AddLocalTaskListItem(Task);

  UpdateTaskSummary;
end;

procedure TMainForm.RefreshRemoteTaskList;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FRemoteTaskListBox) then
    Exit;

  ClearRemoteTaskList;

  if not EnsureTaskManagerReady then
  begin
    AddRemoteTaskListPlaceholder(Tr('Main.UI.RemoteTaskListLoading',
      'Loading remote sync tasks...'));
    UpdateRemoteTaskSummary;
    Exit;
  end;

  Tasks := FTaskManager.GetRemoteTasks;
  if Length(Tasks) = 0 then
  begin
    AddRemoteTaskListPlaceholder(Tr('Main.UI.NoRemoteTasksHint',
      'No remote sync tasks yet. Add a machine or import a remote sync invitation in Machine List.'));
    UpdateRemoteTaskSummary;
    Exit;
  end;

  for Task in Tasks do
    AddRemoteTaskListItem(Task);

  UpdateRemoteTaskSummary;
end;

procedure TMainForm.UpdateSelfStatus;
var
  OnlineCount: Integer;
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
  TaskCount: Integer;
  SummaryText: string;
begin
  OnlineCount := 0;
  TaskCount := 0;
  Devices := nil;
  if Assigned(FTaskManager) then
  begin
    TaskCount := FTaskManager.GetTotalTaskCount;
    try
      Devices := FTaskManager.GetSyncthingDeviceSnapshot;
      if Assigned(Devices) then
        for Device in Devices do
          if Device.Connected and not IsLocalDevice(Device) then
            Inc(OnlineCount);
    except
      OnlineCount := 0;
    end;
    Devices.Free;
  end;

  UpdateMachineStatusSummary;

  if Assigned(LblSelfStatus) then
  begin
    SummaryText := TrFmt('Main.UI.SelfStatusFmt', '[This PC] %s | %d tasks | %d online | Service: %s',
      [GetMachineName, TaskCount, OnlineCount, GetServiceStateText]);
    LblSelfStatus.Text := SummaryText + sLineBreak + BuildProxyChainStatusText;
  end;
end;

procedure TMainForm.ShowInfoBanner(const AMessage: string);
begin
  if not Assigned(FInfoBanner) or not Assigned(FLblInfoBanner) then
    Exit;
  FLblInfoBanner.Text := AMessage;
  FInfoBanner.Height := 28;
  FInfoBanner.Visible := True;
  FInfoBanner.BringToFront;
  if Assigned(LayoutTopBar) then
    LayoutTopBar.BringToFront;
end;

procedure TMainForm.HideInfoBanner;
begin
  if not Assigned(FInfoBanner) then
    Exit;
  FInfoBanner.Visible := False;
  FInfoBanner.Height := 0;
end;

procedure TMainForm.AppendLogLine(AMemo: TMemo; const ALine: string);
const
  MAX_LOG_LINES = 500;
begin
  if not Assigned(AMemo) then
    Exit;

  AMemo.Lines.Add(ALine);
  while AMemo.Lines.Count > MAX_LOG_LINES do
    AMemo.Lines.Delete(0);
  AMemo.GoToTextEnd;
end;

function TMainForm.IsSyncLogMessage(const AMessage: string): Boolean;
begin
  Result := ContainsText(AMessage, 'sync') or
    ContainsText(AMessage, 'task') or
    ContainsText(AMessage, 'folder') or
    ContainsText(AMessage, 'watch') or
    ContainsText(AMessage, 'scan') or
    ContainsText(AMessage, '同步') or
    ContainsText(AMessage, '任务') or
    ContainsText(AMessage, '监听') or
    ContainsText(AMessage, '扫描');
end;

function TMainForm.IsMachineLogMessage(const AMessage: string): Boolean;
begin
  Result := ContainsText(AMessage, 'device') or
    ContainsText(AMessage, 'machine') or
    ContainsText(AMessage, 'peer') or
    ContainsText(AMessage, 'clipboard') or
    ContainsText(AMessage, 'quick share') or
    ContainsText(AMessage, 'share screen') or
    ContainsText(AMessage, 'screen') or
    ContainsText(AMessage, 'proxy') or
    ContainsText(AMessage, '设备') or
    ContainsText(AMessage, '机器') or
    ContainsText(AMessage, '剪贴板') or
    ContainsText(AMessage, '快传') or
    ContainsText(AMessage, '分享屏幕') or
    ContainsText(AMessage, '屏幕') or
    ContainsText(AMessage, '代理');
end;

function TMainForm.IsScreenShareLogMessage(const AMessage: string): Boolean;
begin
  Result := ContainsText(AMessage, 'screen share') or
    ContainsText(AMessage, 'share screen') or
    ContainsText(AMessage, 'viewer') or
    ContainsText(AMessage, 'broadcast') or
    ContainsText(AMessage, 'webrtc') or
    ContainsText(AMessage, 'relay') or
    ContainsText(AMessage, '屏幕共享') or
    ContainsText(AMessage, '分享屏幕') or
    ContainsText(AMessage, '共享屏幕');
end;

procedure TMainForm.RefreshCurrentMainTabAsync(const AReason: string);
var
  BannerText: string;
begin
  if FIsDestroying then
    Exit;

  if Assigned(FMainTabs) and (FMainTabs.ActiveTab = FTabSyncList) then
  begin
    RefreshCurrentSyncTabAsync(AReason);
    Exit;
  end;

  BannerText := Tr('Main.UI.Refreshing', 'Refreshing...');
  if AReason <> '' then
    BannerText := AReason;
  ShowInfoBanner(BannerText);
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(10);
      TThread.Queue(nil,
        procedure
        begin
          try
            if FIsDestroying then
              Exit;
            if Assigned(FMainTabs) and (FMainTabs.ActiveTab = FTabMachineList) then
              RefreshDeviceCards
            else
              UpdateStatusBar;
          finally
            HideInfoBanner;
          end;
        end);
    end).Start;
end;

procedure TMainForm.RefreshCurrentSyncTabAsync(const AReason: string);
var
  BannerText: string;
begin
  if FIsDestroying then
    Exit;

  BannerText := Tr('Main.UI.Refreshing', 'Refreshing...');
  if AReason <> '' then
    BannerText := AReason;
  ShowInfoBanner(BannerText);
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(10);
      TThread.Queue(nil,
        procedure
        begin
          try
            if FIsDestroying then
              Exit;
            if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabRemoteSync) then
              RefreshRemoteTaskList
            else
              RefreshLocalTaskList;
            UpdateSelfStatus;
            UpdateStatusBar;
          finally
            HideInfoBanner;
          end;
        end);
    end).Start;
end;

procedure TMainForm.HandleBackgroundRefreshTimer(Sender: TObject);
var
  DiagnosticText: string;
begin
  if FIsDestroying or not Assigned(FTaskManager) then
    Exit;

  try
    if not IsSyncthingServiceConnected then
      FTaskManager.WarmupSyncthing;

    RefreshRemoteProxyRuntime(False);

    DiagnosticText := GetServiceDiagnosticText;
    if not SameText(DiagnosticText, FLastServiceDiagnostic) then
    begin
      FLastServiceDiagnostic := DiagnosticText;
      if DiagnosticText <> '' then
        Log(TrFmt('Main.UI.ServiceDiagnosticFmt',
          'Device service detail: %s', [DiagnosticText]), 1);
    end;

    if (not IsSyncthingServiceConnected) or IsSyncthingServiceReachable then
      RefreshDeviceCards;

    if FTaskManager.GetRunningCount > 0 then
      RefreshLocalTaskList;
    if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabRemoteSync) then
      RefreshRemoteTaskList;

    UpdateSelfStatus;
    UpdateStatusBar;
  except
    on E: Exception do
      Log(TrFmt('Main.UI.BackgroundRefreshFailedFmt',
        'Background refresh failed: %s', [E.Message]), 2);
  end;
end;

procedure TMainForm.HandlePlaceholderActionClick(Sender: TObject);
var
  ActionName: string;
begin
  if not (Sender is TButton) then
    Exit;

  ActionName := TButton(Sender).TagString;
  if SameText(ActionName, 'settings') then
    HandleHeaderSettingsClick(Sender)
  else if SameText(ActionName, 'retry-service') then
  begin
    if Assigned(FTaskManager) then
      FTaskManager.WarmupSyncthing;
    RefreshDeviceCards;
    UpdateSelfStatus;
    UpdateStatusBar;
  end
  else if SameText(ActionName, 'other-computers') then
    HandleMachineAddClick(Sender)
  else if SameText(ActionName, 'local-sync') then
    HandleHeaderLocalSyncClick(Sender);
end;

procedure TMainForm.PositionStandaloneForm(AForm: TForm; const AOffsetX, AOffsetY: Integer);
begin
  if not Assigned(AForm) then
    Exit;

  AForm.Left := Self.Left + AOffsetX;
  AForm.Top := Self.Top + AOffsetY;
end;

procedure TMainForm.EnsureScreenShareForm;
begin
  if Assigned(FScreenShareForm) then
    Exit;

  FScreenShareForm := TScreenShareForm.Create(Self);
  FScreenShareForm.OnExternalLog := HandleScreenShareFormLog;
  PositionStandaloneForm(FScreenShareForm, 72, 96);
end;

procedure TMainForm.EnsureFlashWaitForm;
begin
  if Assigned(FFlashWaitForm) then
    Exit;

  FFlashWaitForm := TFlashWaitForm.Create(nil);
end;

procedure TMainForm.ShowFlashWait(const AMessage: string);
begin
  if FIsDestroying then
    Exit;

  DismissTransientUI(True);
  EnsureFlashWaitForm;
  FFlashWaitForm.UpdateMessage(AMessage);
  FFlashWaitForm.ShowCentered(Self);
  FFlashWaitForm.Show;
  FFlashWaitForm.BringToFront;
end;

procedure TMainForm.HideFlashWait;
begin
  if Assigned(FFlashWaitForm) then
    FFlashWaitForm.Hide;
end;

procedure TMainForm.ExecuteDeferredTransientAction(const AWaitMessage: string;
  const AAction: TThreadProcedure);
begin
  if FTransientActionPending or FIsDestroying then
    Exit;

  FTransientActionPending := True;
  ShowFlashWait(AWaitMessage);
  TThread.Queue(nil,
    procedure
    begin
      try
        if FIsDestroying then
          Exit;
        AAction();
      finally
        HideFlashWait;
        FTransientActionPending := False;
      end;
    end);
end;

procedure TMainForm.EnsureStatusPanelForm;
begin
  if Assigned(FStatusPanelForm) then
    Exit;

  FStatusPanelForm := TStatusPanelForm.Create(nil);
  PositionStandaloneForm(FStatusPanelForm, 24, 72);
  FStatusPanelForm.OnPanelClose := HandleStatusPanelClose;
  FStatusPanelForm.OnQuickText := HandleStatusPanelQuickText;
  FStatusPanelForm.OnQuickImage := HandleStatusPanelQuickImage;
  FStatusPanelForm.OnQuickFile := HandleStatusPanelQuickFile;
  FStatusPanelForm.OnPanelDrop := HandleStatusPanelDrop;
end;

function TMainForm.MapTaskStatusToPanelStatus(ATaskStatus: TOmniTaskStatus): TSyncStatus;
begin
  case ATaskStatus of
    otsRunning:
      Result := ssRunning;
    otsPaused:
      Result := ssPaused;
    otsError:
      Result := ssError;
    otsComplete:
      Result := ssComplete;
  else
    Result := ssIdle;
  end;
end;

function TMainForm.BuildStatusPanelTasks: TArray<TStatusPanelTaskInfo>;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  PanelTask: TStatusPanelTaskInfo;
  Count: Integer;
begin
  SetLength(Result, 0);
  if not Assigned(FTaskManager) then
    Exit;

  Tasks := FTaskManager.GetAllTasks;
  SetLength(Result, Length(Tasks));
  Count := 0;
  for Task in Tasks do
  begin
    if not Assigned(Task) then
      Continue;

    PanelTask.Name := Task.Name;
    if Task.TaskType = ottRemote then
      PanelTask.TaskType := sptRemote
    else
      PanelTask.TaskType := sptLocal;
    PanelTask.Status := MapTaskStatusToPanelStatus(Task.Status);
    Result[Count] := PanelTask;
    Inc(Count);
  end;

  SetLength(Result, Count);
end;

procedure TMainForm.RefreshStatusPanel;
begin
  if Assigned(FStatusPanelForm) then
    FStatusPanelForm.SetTasks(BuildStatusPanelTasks);
end;

procedure TMainForm.ShowStatusPanel;
begin
  DismissTransientUI;
  EnsureStatusPanelForm;
  RefreshStatusPanel;
  FStatusPanelForm.Show;
  FStatusPanelForm.BringToFront;
  Log(Tr('Main.UI.StatusPanelOpened', 'Status panel opened'), 0);
end;

procedure TMainForm.HideStatusPanel;
begin
  if Assigned(FStatusPanelForm) then
    FStatusPanelForm.Hide;
end;

procedure TMainForm.HandleStatusInfoClick(Sender: TObject);
begin
  ShowStatusPanel;
end;

procedure TMainForm.HandleStatusPanelClose(Sender: TObject);
begin
  HideStatusPanel;
end;

procedure TMainForm.HandleStatusPanelQuickText(Sender: TObject);
var
  ClipboardText: string;
begin
  if TryReadClipboardText(ClipboardText) and (Trim(ClipboardText) <> '') and
     EnsureQuickShareManagerReady and FQuickShareManager.SendText(ClipboardText, 'StatusPanel') then
    Log(Tr('QuickShare.ClipboardTextSent', 'Clipboard text sent'), 0)
  else
    OpenQuickShareForDevice('', '');
end;

procedure TMainForm.HandleStatusPanelQuickImage(Sender: TObject);
var
  ClipboardService: IFMXClipboardService;
  ClipboardValue: TValue;
  Bitmap: TBitmap;
  ImageFile: string;
begin
  if TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, ClipboardService) then
  begin
    ClipboardValue := ClipboardService.GetClipboard;
    if ClipboardValue.IsObject and (ClipboardValue.AsObject is TBitmap) and
       EnsureQuickShareManagerReady then
    begin
      Bitmap := TBitmap(ClipboardValue.AsObject);
      if (Bitmap.Width > 0) and (Bitmap.Height > 0) then
      begin
        ImageFile := System.IOUtils.TPath.Combine(FQuickShareManager.QuickSharePath,
          'img_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.png');
        try
          Bitmap.SaveToFile(ImageFile);
          if FQuickShareManager.SendFile(ImageFile) then
          begin
            Log(Tr('QuickShare.ImageSentToQuickShare', 'Image sent to quick share folder'), 0);
            Exit;
          end;
        except
          on E: Exception do
            Log(TrFmt('QuickShare.SaveOrSendImageFailed', 'Failed to save or send image: %s', [E.Message]), 2);
        end;
      end;
    end;
  end;

  OpenQuickShareForDevice('', '');
end;

procedure TMainForm.HandleStatusPanelQuickFile(Sender: TObject);
begin
  OpenQuickShareForDevice('', '');
end;

procedure TMainForm.HandleStatusPanelDrop(Sender: TObject; const Data: TDragObject);
var
  DroppedFiles: TArray<string>;
  I: Integer;
begin
  if Length(Data.Files) > 0 then
  begin
    SetLength(DroppedFiles, Length(Data.Files));
    for I := 0 to High(Data.Files) do
      DroppedFiles[I] := Data.Files[I];
    OpenQuickShareForDevice('', '', DroppedFiles);
  end
  else
    OpenQuickShareForDevice('', '');
end;

procedure TMainForm.OpenQuickShareForDevice(const ADeviceID, ADeviceName: string;
  const ADropFiles: TArray<string>);
begin
  DismissTransientUI;
  ShowTransmitOverlay(ADeviceID, ADeviceName, ADropFiles);
end;

procedure TMainForm.OpenScreenShareForDevice(const ADeviceID, ADeviceName: string);
begin
  ExecuteDeferredTransientAction(
    Tr('Main.UI.LoadingDevices', 'Loading devices...'),
    procedure
    begin
      OpenScreenShareForDeviceCore(ADeviceID, ADeviceName);
    end);
end;

procedure TMainForm.OpenScreenShareForDeviceCore(const ADeviceID, ADeviceName: string);
var
  Devices: TObjectList<TSTDevice>;
  TargetName: string;
begin
  DismissTransientUI(True);
  if not EnsureTaskManagerReady then
    Exit;

  Devices := FTaskManager.GetSyncthingDeviceSnapshot;
  try
    HideFlashWait;
    if (ADeviceID <> '') and ((Devices = nil) or (Devices.Count = 0)) then
    begin
      ShowMessage(Tr('Main.UI.AddPeerFirst', 'Add another computer first.'));
      HandleMachineAddClick(nil);
      Exit;
    end;

    EnsureScreenShareForm;
    FScreenShareForm.SetSyncthingAPI(FTaskManager.SyncthingAPI);
    FScreenShareForm.RefreshDeviceList(Devices);
  finally
    Devices.Free;
  end;
  if ADeviceID <> '' then
    FScreenShareForm.SelectTargetDevice(ADeviceID);
  if not FScreenShareForm.Visible then
    FScreenShareForm.Show;
  FScreenShareForm.BringToFront;

  if ADeviceName <> '' then
    TargetName := ADeviceName
  else if ADeviceID <> '' then
    TargetName := ADeviceID
  else
    TargetName := Tr('Main.UI.ScreenShareOpened', 'Share screen window opened');

  if ADeviceID <> '' then
    Log(TrFmt('Main.UI.ScreenShareTargetFmt', 'Share screen target: %s', [TargetName]), 0)
  else
    Log(Tr('Main.UI.ScreenShareOpened', 'Share screen window opened'), 0);
end;

procedure TMainForm.ShowLocalSyncDialog;
var
  Dlg: TNewLocalTaskForm;
  Task: TOmniTask;
begin
  DismissTransientUI;
  if not EnsureTaskManagerReady then
    Exit;

  Log(Tr('Main.UI.OpeningLocalSyncDialog', 'Opening local sync editor...'), 0);
  Dlg := TNewLocalTaskForm.Create(Self);
  try
    PositionStandaloneForm(Dlg, 72, 72);
    if Dlg.ShowModal = mrOk then
    begin
      Task := FTaskManager.AddLocalTask(Dlg.TaskData);
      if Assigned(Task) then
      begin
        Log(TrFmt('Main.UI.LocalTaskCreatedFmt', 'Local sync task created: %s', [Task.Name]), 0);
        RefreshLocalTaskList;
        UpdateSelfStatus;
        UpdateStatusBar;
      end
      else
        Log(Tr('Main.UI.LocalTaskCreateFailed', 'Failed to create local sync task'), 2);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowEditLocalTaskDialog(const ATaskID: string);
var
  Task: TOmniTask;
  Dlg: TNewLocalTaskForm;
begin
  if not EnsureTaskManagerReady then
    Exit;

  Task := FTaskManager.GetTaskByID(ATaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then
    Exit;

  Dlg := TNewLocalTaskForm.Create(Self);
  try
    PositionStandaloneForm(Dlg, 72, 72);
    Dlg.LoadTaskData(Task.LocalTaskData);
    if Dlg.ShowModal = mrOk then
    begin
      if FTaskManager.UpdateLocalTask(Task.ID, Dlg.TaskData) then
      begin
        Log(TrFmt('Main.UI.LocalTaskUpdatedFmt', 'Local sync task updated: %s', [Dlg.TaskData.TaskName]), 0);
        RefreshLocalTaskList;
      end
      else
        Log(Tr('Main.UI.LocalTaskUpdateFailed', 'Failed to update local sync task'), 2);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowSettingsInfo;
var
  Dlg: TSettingsForm;
begin
  DismissTransientUI;
  Log(Tr('Main.UI.OpeningSettings', 'Opening settings...'), 0);
  Dlg := TSettingsForm.Create(Self);
  try
    PositionStandaloneForm(Dlg, 80, 64);
    if Dlg.ShowModal = mrOk then
    begin
      InitializeLanguage;
      LoadDeviceViewMode;
      RefreshRemoteProxyRuntime(True);
      Log(Tr('Main.Logs.SettingsSaved', 'Settings saved'), 0);
      CheckSyncthingStatus;
      RefreshDeviceCards;
    end
    else
      Log(Tr('Main.Logs.SettingsCancelled', 'Settings not saved'), 1);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.RefreshDeviceManagerList;
var
  Devices: TObjectList<TSTDevice>;
begin
  if not EnsureTaskManagerReady then
    Exit;

  if not Assigned(FDeviceManagerForm) then
    Exit;

  Devices := FTaskManager.GetSyncthingDeviceSnapshot;
  try
    if Assigned(Devices) then
      FDeviceManagerForm.LoadDevices(Devices);
  finally
    Devices.Free;
  end;
end;

procedure TMainForm.HandleDeviceAdded(Sender: TObject);
var
  NewDevice: TSTDevice;
begin
  if not EnsureTaskManagerReady then
    Exit;

  if not Assigned(FDeviceManagerForm) then
    Exit;

  NewDevice := FDeviceManagerForm.GetNewDevice;
  try
    if FTaskManager.AddSyncthingDevice(NewDevice) then
    begin
      Log(TrFmt('Main.Tasks.DeviceAddedSuccess', 'Device added successfully: %s', [NewDevice.Name]), 0);
      RefreshDeviceManagerList;
      RefreshDeviceCards;
    end
    else
      Log(Tr('Main.Tasks.DeviceAddFailed', 'Failed to add device'), 2);
  finally
    NewDevice.Free;
  end;
end;

procedure TMainForm.HandleDeviceRemoved(Sender: TObject);
var
  SelectedID: string;
begin
  if not Assigned(FDeviceManagerForm) then
    Exit;

  SelectedID := FDeviceManagerForm.GetSelectedDeviceID;
  if SelectedID = '' then
    Exit;

  if FTaskManager.RemoveSyncthingDevice(SelectedID) then
  begin
    Log(TrFmt('Main.Tasks.DeviceRemovedSuccess', 'Device removed successfully: %s...', [Copy(SelectedID, 1, 7)]), 0);
    RefreshDeviceManagerList;
    RefreshDeviceCards;
  end
  else
    Log(Tr('Main.Tasks.DeviceRemoveFailed', 'Failed to remove device'), 2);
end;

procedure TMainForm.ShowDevicesInfo;
begin
  ExecuteDeferredTransientAction(
    Tr('Main.UI.LoadingDevices', 'Loading devices...'),
    procedure
    begin
      ShowDevicesInfoCore;
    end);
end;

procedure TMainForm.ShowDevicesInfoCore;
var
  OwnedEmptyList: TObjectList<TSTDevice>;
  Devices: TObjectList<TSTDevice>;
begin
  DismissTransientUI(True);
  if not EnsureTaskManagerReady then
    Exit;

  OwnedEmptyList := nil;
  Devices := FTaskManager.GetSyncthingDeviceList;
  HideFlashWait;

  FDeviceManagerForm := TDeviceManagerForm.Create(Self);
  try
    PositionStandaloneForm(FDeviceManagerForm, 72, 72);
    if Assigned(Devices) then
      FDeviceManagerForm.LoadDevices(Devices)
    else
    begin
      OwnedEmptyList := TObjectList<TSTDevice>.Create(True);
      FDeviceManagerForm.LoadDevices(OwnedEmptyList);
    end;

    FDeviceManagerForm.OnDeviceAdded := HandleDeviceAdded;
    FDeviceManagerForm.OnDeviceRemoved := HandleDeviceRemoved;
    FDeviceManagerForm.ShowModal;
  finally
    Devices.Free;
    FreeAndNil(OwnedEmptyList);
    FreeAndNil(FDeviceManagerForm);
  end;

  RefreshDeviceCards;
end;

procedure TMainForm.TestAddedMachineAsync(const ADeviceID, ADeviceName: string);
begin
  ShowInfoBanner(Tr('MachineWizard.Testing', 'Testing machine connection...'));
  TThread.CreateAnonymousThread(
    procedure
    var
      Device: TSTDevice;
    begin
      Sleep(1200);
      TThread.Queue(nil,
        procedure
        begin
          try
            if FIsDestroying then
              Exit;
            RefreshDeviceCards;
            if FindSyncthingDevice(ADeviceID, Device) then
              try
                if Device.Connected then
                  Log(TrFmt('MachineWizard.TestConnectedFmt',
                    'Machine "%s" is reachable now.', [ADeviceName]), 0)
                else
                  Log(TrFmt('MachineWizard.TestPendingFmt',
                    'Machine "%s" has been added. Waiting for the other side to accept or come online.',
                    [ADeviceName]), 1);
              finally
                Device.Free;
              end
            else
              Log(TrFmt('MachineWizard.TestConfigOnlyFmt',
                'Machine "%s" was saved locally. Its status will appear after the device service refreshes.',
                [ADeviceName]), 1);
          finally
            HideInfoBanner;
          end;
        end);
    end).Start;
end;

procedure TMainForm.OpenRemoteTaskDialogForDevice(const ADeviceID, ADeviceName: string);
begin
  ExecuteDeferredTransientAction(
    Tr('Main.UI.LoadingDevices', 'Loading devices...'),
    procedure
    begin
      OpenRemoteTaskDialogForDeviceCore(ADeviceID, ADeviceName);
    end);
end;

procedure TMainForm.OpenRemoteTaskDialogForDeviceCore(const ADeviceID, ADeviceName: string);
var
  Dlg: TNewRemoteTaskForm;
  Devices: TObjectList<TSTDevice>;
  IDs: TArray<string>;
  Names: TArray<string>;
  Data: TRemoteTaskData;
  I: Integer;
  Task: TOmniTask;
  ExistingTask: TOmniTask;
begin
  DismissTransientUI(True);
  if not EnsureTaskManagerReady then
    Exit;

  Devices := FTaskManager.GetSyncthingDeviceSnapshot;
  try
    HideFlashWait;
    if (Devices = nil) or (Devices.Count = 0) then
    begin
      ShowMessage(Tr('Main.UI.AddPeerFirst', 'Add another computer first.'));
      HandleMachineAddClick(nil);
      Exit;
    end;

    SetLength(IDs, Devices.Count);
    SetLength(Names, Devices.Count);
    for I := 0 to Devices.Count - 1 do
    begin
      IDs[I] := Devices[I].DeviceID;
      Names[I] := Devices[I].Name;
    end;
  finally
    Devices.Free;
  end;

  Data := Default(TRemoteTaskData);
  SetLength(Data.DeviceIDs, 1);
  Data.DeviceIDs[0] := ADeviceID;

  Dlg := TNewRemoteTaskForm.Create(Self);
  try
    Dlg.TaskData := Data;
    Dlg.LoadAvailableDevices(IDs, Names);

    if Dlg.ShowModal = mrOk then
    begin
      ExistingTask := FTaskManager.GetTaskByID(Dlg.TaskData.FolderID);
      Task := FTaskManager.AddRemoteTask(Dlg.TaskData);
      if Assigned(Task) then
      begin
        if Assigned(ExistingTask) and (ExistingTask.TaskType = ottRemote) then
          ShowMessage(Tr('RemoteCommand.DuplicateFolder',
            'A remote task with the same folder ID already exists. Import cancelled'))
        else
        begin
          FTaskManager.StartRemoteTask(Task.ID);
          Log(TrFmt('Main.UI.RemoteTaskCreatedFmt', 'Created remote sync task: %s -> %s',
            [Dlg.TaskData.FolderLabel, ADeviceName]), 0);
          ShowGeneratedRemoteCommands(Dlg.TaskData);
        end;
        UpdateStatusBar;
        UpdateSelfStatus;
      end
      else
        Log(Tr('Main.UI.RemoteTaskCreateFailed', 'Failed to create remote sync task'), 2);
    end;
  finally
    Dlg.Free;
  end;
end;

class function TMainForm.BuildRemoteSyncCommandData(const ATaskData: TRemoteTaskData;
  const AOwnerDeviceID, ATargetDeviceID: string): TRemoteSyncCommand;
begin
  Result := Default(TRemoteSyncCommand);
  Result.Version := 1;
  Result.FolderID := ATaskData.FolderID;
  Result.FolderLabel := ATaskData.FolderLabel;
  Result.LocalPath := ATaskData.LocalPath;
  Result.OwnerDeviceID := AOwnerDeviceID;
  Result.TargetDeviceID := ATargetDeviceID;
  Result.OwnerSyncType := ATaskData.SyncType;
  Result.VersioningMode := ATaskData.VersioningMode;
  Result.CreatedAtUtc := Now;
end;

class function TMainForm.BuildImportedRemoteTaskDataForCommand(
  const ACommand: TRemoteSyncCommand; const ASelectedMode: Integer;
  const AExistingTask: TOmniTask): TRemoteTaskData;
begin
  if Assigned(AExistingTask) and (AExistingTask.TaskType = ottRemote) then
    Result := AExistingTask.RemoteTaskData
  else
  begin
    Result := Default(TRemoteTaskData);
    Result.Enabled := True;
  end;

  Result.FolderID := ACommand.FolderID;
  if Trim(ACommand.FolderLabel) <> '' then
    Result.FolderLabel := ACommand.FolderLabel
  else
    Result.FolderLabel := TrFmt('RemoteCommand.DefaultFolderLabelFmt',
      'Remote Sync %s', [Copy(ACommand.FolderID, 1, 7)]);
  Result.LocalPath := ACommand.LocalPath;
  Result.SyncType := ASelectedMode;
  Result.VersioningMode := ACommand.VersioningMode;
  SetLength(Result.DeviceIDs, 1);
  Result.DeviceIDs[0] := ACommand.OwnerDeviceID;
end;

class procedure TMainForm.BuildGeneratedRemoteCommandPayload(
  const ATaskData: TRemoteTaskData; const AOwnerDeviceID: string;
  out ACommandsText, AHintText: string);
var
  Commands: TStringList;
  DeviceID: string;
begin
  ACommandsText := '';
  AHintText := '';

  if Length(ATaskData.DeviceIDs) = 0 then
    Exit;
  if Trim(AOwnerDeviceID) = '' then
    Exit;

  Commands := TStringList.Create;
  try
    for DeviceID in ATaskData.DeviceIDs do
      Commands.Add(BuildRemoteSyncCommandData(ATaskData, AOwnerDeviceID, DeviceID).ToCommandString);

    ACommandsText := Commands.Text.Trim;
    AHintText := TrFmt('RemoteCommand.CommandGeneratedFmt',
      'Generated %d sync commands and copied to clipboard', [Commands.Count]);
  finally
    Commands.Free;
  end;
end;

function TMainForm.TryCopyTextToClipboard(const AText: string): Boolean;
var
  ClipboardService: IFMXClipboardService;
begin
  Result := TPlatformServices.Current.SupportsPlatformService(
    IFMXClipboardService, ClipboardService);
  if Result then
    ClipboardService.SetClipboard(TValue.From<string>(AText));
end;

function TMainForm.TryReadClipboardText(out AText: string): Boolean;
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

function TMainForm.FindSyncthingDevice(const ADeviceID: string;
  out ADevice: TSTDevice): Boolean;
var
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
begin
  Result := False;
  ADevice := nil;
  if not EnsureTaskManagerReady then
    Exit;

  Devices := FTaskManager.GetSyncthingDeviceSnapshot;
  try
    if Devices = nil then
      Exit;

    for Device in Devices do
    begin
      if SameText(Device.DeviceID, ADeviceID) then
      begin
        ADevice := TSTDevice.Create;
        ADevice.DeviceID := Device.DeviceID;
        ADevice.Name := Device.Name;
        ADevice.Addresses := Copy(Device.Addresses);
        ADevice.Connected := Device.Connected;
        ADevice.Paused := Device.Paused;
        ADevice.LastSeen := Device.LastSeen;
        ADevice.ConnectionState := Device.ConnectionState;
        Exit(True);
      end;
    end;
  finally
    Devices.Free;
  end;
end;

function TMainForm.EnsureRemoteCommandDevice(
  const ACommand: TRemoteSyncCommand): Boolean;
var
  ExistingDevice: TSTDevice;
  NewDevice: TSTDevice;
  Addresses: TArray<string>;
begin
  ExistingDevice := nil;
  if FindSyncthingDevice(ACommand.OwnerDeviceID, ExistingDevice) then
  begin
    ExistingDevice.Free;
    Exit(True);
  end;

  if not TSimpleConfirmDialog.Execute(
    Tr('Common.Confirm', 'Confirm'),
    TrFmt('RemoteCommand.AddDeviceMessageFmt',
      'Device from command is not added yet: %s... Add it now?',
      [Copy(ACommand.OwnerDeviceID, 1, 7)]),
    Tr('Common.Yes', 'Yes'),
    Tr('Common.No', 'No')) then
    Exit(False);

  NewDevice := TSTDevice.Create;
  try
    NewDevice.DeviceID := ACommand.OwnerDeviceID;
    NewDevice.Name := TrFmt('DeviceManager.DeviceDefaultNameFmt', 'Device %s',
      [Copy(ACommand.OwnerDeviceID, 1, 7)]);
    SetLength(Addresses, 1);
    Addresses[0] := 'dynamic';
    NewDevice.Addresses := Addresses;

    Result := FTaskManager.AddSyncthingDevice(NewDevice);
  finally
    NewDevice.Free;
  end;

  if not Result then
  begin
    ShowMessage(Tr('RemoteCommand.AddDeviceFailed',
      'Failed to add device. Please add it in Device Manager'));
    Exit(False);
  end;

  RefreshDeviceCards;
end;

function TMainForm.ImportRemoteCommand(
  const ACommand: TRemoteSyncCommand): Boolean;
var
  LocalDeviceID: string;
  SelectedMode: Integer;
  Devices: TObjectList<TSTDevice>;
  IDs: TArray<string>;
  Names: TArray<string>;
  Data: TRemoteTaskData;
  Dlg: TNewRemoteTaskForm;
  Task: TOmniTask;
  ExistingTask: TOmniTask;
  I: Integer;
  IsUpdate: Boolean;
begin
  Result := False;
  if not EnsureTaskManagerReady then
    Exit;

  LocalDeviceID := GetLocalDeviceID;
  if LocalDeviceID = '' then
  begin
    ShowMessage(Tr('RemoteCommand.MyIdUnavailable',
      'Cannot read local Syncthing ID. Please make sure Syncthing is running'));
    Exit;
  end;

  if not SameText(LocalDeviceID, ACommand.TargetDeviceID) then
  begin
    ShowMessage(TrFmt('RemoteCommand.TargetMismatchFmt',
      'This command is not for this device (local ID: %s...)',
      [Copy(LocalDeviceID, 1, 7)]));
    Exit;
  end;

  ExistingTask := FTaskManager.GetTaskByID(ACommand.FolderID);
  if Assigned(ExistingTask) and (ExistingTask.TaskType <> ottRemote) then
  begin
    ShowMessage(Tr('RemoteCommand.DuplicateFolder',
      'A remote task with the same folder ID already exists. Import cancelled'));
    Exit;
  end;

  if not EnsureRemoteCommandDevice(ACommand) then
    Exit;

  if not TRemoteSyncModeDialog.Execute(ACommand.OwnerSyncType, SelectedMode) then
    Exit;

  Devices := FTaskManager.GetSyncthingDeviceList;
  if (Devices = nil) or (Devices.Count = 0) then
  begin
    ShowMessage(Tr('RemoteCommand.NoDevicesForCreate',
      'No sync devices found. Please add devices in Device Manager first'));
    Exit;
  end;

  SetLength(IDs, Devices.Count);
  SetLength(Names, Devices.Count);
  for I := 0 to Devices.Count - 1 do
  begin
    IDs[I] := Devices[I].DeviceID;
    Names[I] := Devices[I].Name;
  end;

  Data := BuildImportedRemoteTaskDataForCommand(ACommand, SelectedMode, ExistingTask);
  IsUpdate := Assigned(ExistingTask) and (ExistingTask.TaskType = ottRemote);

  Dlg := TNewRemoteTaskForm.Create(Self);
  try
    Dlg.LoadAvailableDevices(IDs, Names);
    if IsUpdate then
      Dlg.LoadTaskData(Data)
    else
      Dlg.PrefillTaskData(Data, True);

    if Dlg.ShowModal <> mrOk then
      Exit;

    if not TDirectory.Exists(Dlg.TaskData.LocalPath) then
    begin
      try
        TDirectory.CreateDirectory(Dlg.TaskData.LocalPath);
      except
        on E: Exception do
        begin
          ShowMessage(TrFmt('RemoteCommand.PathCreateFailedFmt',
            'Failed to create directory: %s', [E.Message]));
          Exit;
        end;
      end;
    end;

    if IsUpdate then
    begin
      if not FTaskManager.UpdateRemoteTask(ExistingTask.ID, Dlg.TaskData) then
        Exit;
      ShowMessage(TrFmt('TaskManager.Core.UpdatedRemoteTask', 'Remote task updated: %s',
        [Dlg.TaskData.FolderLabel]));
    end
    else
    begin
      ExistingTask := FTaskManager.GetTaskByID(Dlg.TaskData.FolderID);
      if Assigned(ExistingTask) then
      begin
        ShowMessage(Tr('RemoteCommand.DuplicateFolder',
          'A remote task with the same folder ID already exists. Import cancelled'));
        Exit;
      end;

      Task := FTaskManager.AddRemoteTask(Dlg.TaskData);
      if not Assigned(Task) then
        Exit;

      FTaskManager.StartRemoteTask(Task.ID);
      ShowMessage(Tr('RemoteCommand.ImportSuccess',
        'Remote sync created and started'));
    end;

    UpdateStatusBar;
    UpdateSelfStatus;
    Result := True;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowGeneratedRemoteCommands(const ATaskData: TRemoteTaskData);
var
  CommandsText: string;
  HintText: string;
  ClipboardCopied: Boolean;
begin
  if Length(ATaskData.DeviceIDs) = 0 then
  begin
    ShowMessage(Tr('RemoteCommand.NoDevicesForCreate',
      'No sync devices found. Please add devices in Device Manager first'));
    Exit;
  end;

  if GetLocalDeviceID = '' then
  begin
    ShowMessage(Tr('RemoteCommand.MyIdUnavailable',
      'Cannot read local Syncthing ID. Please make sure Syncthing is running'));
    Exit;
  end;

  BuildGeneratedRemoteCommandPayload(ATaskData, GetLocalDeviceID, CommandsText, HintText);
  ClipboardCopied := TryCopyTextToClipboard(CommandsText);
  if not ClipboardCopied then
    HintText := TrFmt('RemoteCommand.CommandGeneratedNoClipboard',
      'Generated %d sync commands but clipboard is unavailable', [Length(ATaskData.DeviceIDs)]);

  TRemoteCommandDialog.Execute(CommandsText, HintText);
end;

procedure TMainForm.HandlePasteRemoteCommandClick(Sender: TObject);
var
  ClipboardText: string;
  Command: TRemoteSyncCommand;
begin
  if not TryReadClipboardText(ClipboardText) then
  begin
    ShowMessage(Tr('RemoteCommand.ClipboardNotSupported',
      'Clipboard is not available on this platform'));
    Exit;
  end;

  if Trim(ClipboardText) = '' then
  begin
    ShowMessage(Tr('RemoteCommand.ClipboardEmpty',
      'Clipboard does not contain a sync command'));
    Exit;
  end;

  if not TRemoteSyncCommand.TryParseFromText(ClipboardText, Command) then
  begin
    ShowMessage(Tr('RemoteCommand.InvalidCommand',
      'Invalid or incomplete sync command'));
    Exit;
  end;

  ImportRemoteCommand(Command);
end;

procedure TMainForm.HandleHeaderAddDeviceClick(Sender: TObject);
begin
  HandleMachineAddClick(Sender);
end;

procedure TMainForm.HandleMachineAddClick(Sender: TObject);
var
  DeviceID: string;
  DeviceName: string;
  ExistingDevice: TSTDevice;
  NewDevice: TSTDevice;
  Addresses: TArray<string>;
begin
  try
    if not EnsureTaskManagerReady then
      Exit;

    if not TAddMachineWizardForm.Execute(Self, DeviceID, DeviceName) then
      Exit;

    if SameText(DeviceID, GetLocalDeviceID) then
    begin
      ShowMessage(Tr('MachineWizard.CannotAddSelf',
        'This device ID belongs to the current machine and cannot be added again.'));
      Exit;
    end;

    ExistingDevice := nil;
    if FindSyncthingDevice(DeviceID, ExistingDevice) then
    begin
      try
        ShowMessage(TrFmt('MachineWizard.AlreadyExistsFmt',
          'Machine "%s" already exists in the machine list.', [ExistingDevice.Name]));
      finally
        ExistingDevice.Free;
      end;
      Exit;
    end;

    Log(TrFmt('MachineWizard.AddingFmt', 'Adding machine: %s', [DeviceName]), 0);
    NewDevice := TSTDevice.Create;
    try
      NewDevice.DeviceID := DeviceID;
      NewDevice.Name := DeviceName;
      SetLength(Addresses, 1);
      Addresses[0] := 'dynamic';
      NewDevice.Addresses := Addresses;

      if not FTaskManager.AddSyncthingDevice(NewDevice) then
      begin
        Log(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]), 2);
        ShowMessage(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]));
        Exit;
      end;
    finally
      NewDevice.Free;
    end;

    Log(TrFmt('Main.UI.AddDeviceSuccess', 'Device added successfully: %s', [DeviceName]), 0);
    RefreshDeviceCards;
    UpdateSelfStatus;
    UpdateStatusBar;
    TestAddedMachineAsync(DeviceID, DeviceName);
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleHeaderLocalSyncClick(Sender: TObject);
begin
  try
    if Assigned(FMainTabs) then
      FMainTabs.ActiveTab := FTabSyncList;
    if Assigned(FSyncTabs) then
      FSyncTabs.ActiveTab := FTabLocalSync;
    ShowLocalSyncDialog;
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleHeaderQuickShareClick(Sender: TObject);
begin
  try
    Log(Tr('Main.UI.OpeningQuickShare', 'Opening quick share...'), 0);
    OpenQuickShareForDevice('', '');
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleHeaderPasteRemoteCommandClick(Sender: TObject);
begin
  HandleMachineImportClick(Sender);
end;

procedure TMainForm.HandleMachineImportClick(Sender: TObject);
var
  Command: TRemoteSyncCommand;
begin
  try
    if Assigned(FMainTabs) then
      FMainTabs.ActiveTab := FTabMachineList;
    Log(Tr('Main.UI.OpeningPasteCommand', 'Opening remote sync import wizard...'), 0);
    if not TImportRemoteSyncWizardForm.Execute(Self, Command) then
      Exit;
    ImportRemoteCommand(Command);
    RefreshRemoteTaskList;
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleHeaderSettingsClick(Sender: TObject);
begin
  try
    ShowSettingsInfo;
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleHeaderCopyLocalIDClick(Sender: TObject);
var
  LocalID: string;
begin
  LocalID := GetLocalDeviceID;
  if LocalID = '' then
  begin
    ShowMessage(Tr('RemoteCommand.MyIdUnavailable',
      'Cannot read local Syncthing ID. Please make sure Syncthing is running'));
    Exit;
  end;
  if not TryCopyTextToClipboard(LocalID) then
  begin
    ShowMessage(Tr('QuickShare.ClipboardAccessFailed', 'Cannot access clipboard'));
    Exit;
  end;
  Log(Tr('Main.UI.LocalDeviceIDCopied', 'Local device ID copied'), 0);
  ShowInfoBanner(Tr('Main.UI.LocalDeviceIDCopied', 'Local device ID copied'));
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(1200);
      TThread.Queue(nil,
        procedure
        begin
          HideInfoBanner;
        end);
    end).Start;
end;

procedure TMainForm.HandleHeaderShareScreenClick(Sender: TObject);
begin
  try
    OpenScreenShareForDevice('', '');
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleMainTabsChange(Sender: TObject);
begin
  if Assigned(FMainTabs) then
    RefreshCurrentMainTabAsync(Tr('Main.UI.Refreshing', 'Refreshing...'));
end;

procedure TMainForm.HandleSyncTabsChange(Sender: TObject);
begin
  if Assigned(FSyncTabs) then
    RefreshCurrentSyncTabAsync(Tr('Main.UI.Refreshing', 'Refreshing...'));
end;

procedure TMainForm.HandleLocalTaskOpenSourceClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
  begin
    Log(Tr('Main.UI.PathMissing', 'Path is empty'), 1);
    Exit;
  end;
  if not TDirectory.Exists(Button.TagString) and not TFile.Exists(Button.TagString) then
  begin
    ShowMessage(TrFmt('Main.UI.PathNotFoundFmt', 'Path not found: %s', [Button.TagString]));
    Log(TrFmt('Main.UI.PathNotFoundFmt', 'Path not found: %s', [Button.TagString]), 2);
    Exit;
  end;
  TPlatformUtils.OpenFile(Button.TagString);
end;

procedure TMainForm.HandleLocalTaskOpenTargetClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
  begin
    Log(Tr('Main.UI.PathMissing', 'Path is empty'), 1);
    Exit;
  end;
  if not TDirectory.Exists(Button.TagString) and not TFile.Exists(Button.TagString) then
  begin
    ShowMessage(TrFmt('Main.UI.PathNotFoundFmt', 'Path not found: %s', [Button.TagString]));
    Log(TrFmt('Main.UI.PathNotFoundFmt', 'Path not found: %s', [Button.TagString]), 2);
    Exit;
  end;
  TPlatformUtils.OpenFile(Button.TagString);
end;

procedure TMainForm.HandleLocalTaskToggleClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
begin
  if not (Sender is TButton) then
    Exit;
  if not EnsureTaskManagerReady then
    Exit;

  Button := TButton(Sender);
  Task := FTaskManager.GetTaskByID(Button.TagString);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then
    Exit;

  if Task.Status = otsRunning then
    FTaskManager.StopLocalTask(Task.ID)
  else
    FTaskManager.StartLocalTask(Task.ID);

  RefreshLocalTaskList;
end;

procedure TMainForm.HandleLocalTaskEditClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  try
    if Trim(Button.TagString) = '' then
    begin
      ShowMessage(Tr('Main.UI.TaskIdentityMissing', 'Task identity is missing'));
      Exit;
    end;
    ShowEditLocalTaskDialog(Button.TagString);
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleLocalTaskDeleteClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
  TaskName: string;
begin
  if not (Sender is TButton) then
    Exit;
  if not EnsureTaskManagerReady then
    Exit;

  Button := TButton(Sender);
  Task := FTaskManager.GetTaskByID(Button.TagString);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then
  begin
    ShowMessage(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'));
    Exit;
  end;
  TaskName := Task.Name;

  try
    if FTaskManager.DeleteLocalTask(Task.ID) then
    begin
      Log(TrFmt('Main.UI.LocalTaskDeletedFmt', 'Local sync task deleted: %s', [TaskName]), 1);
      RefreshLocalTaskList;
      UpdateSelfStatus;
      UpdateStatusBar;
    end
    else
      Log(Tr('Main.UI.LocalTaskDeleteFailed', 'Failed to delete local sync task'), 2);
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleRemoteTaskToggleClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
begin
  if not (Sender is TButton) or not EnsureTaskManagerReady then
    Exit;
  Button := TButton(Sender);
  Task := FTaskManager.GetTaskByID(Button.TagString);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then
    Exit;

  if Task.Status = otsRunning then
    FTaskManager.StopRemoteTask(Task.ID)
  else
    FTaskManager.StartRemoteTask(Task.ID);

  RefreshRemoteTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleRemoteTaskDeleteClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
begin
  if not (Sender is TButton) or not EnsureTaskManagerReady then
    Exit;
  Button := TButton(Sender);
  Task := FTaskManager.GetTaskByID(Button.TagString);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then
    Exit;

  if FTaskManager.DeleteRemoteTask(Task.ID) then
  begin
    RefreshRemoteTaskList;
    UpdateSelfStatus;
    UpdateStatusBar;
  end;
end;

procedure TMainForm.HandleCardQuickShareClick(Sender: TObject);
var
  Card: TFrameDeviceCard;
begin
  if not (Sender is TFrameDeviceCard) then
    Exit;

  Card := TFrameDeviceCard(Sender);
  OpenQuickShareForDevice(Card.DeviceID, Card.DeviceName);
end;

procedure TMainForm.HandleCardSyncClick(Sender: TObject);
var
  Card: TFrameDeviceCard;
begin
  if not (Sender is TFrameDeviceCard) then
    Exit;

  Card := TFrameDeviceCard(Sender);
  OpenRemoteTaskDialogForDevice(Card.DeviceID, Card.DeviceName);
end;

procedure TMainForm.HandleCardScreenShareClick(Sender: TObject);
var
  Card: TFrameDeviceCard;
begin
  if not (Sender is TFrameDeviceCard) then
    Exit;

  Card := TFrameDeviceCard(Sender);
  OpenScreenShareForDevice(Card.DeviceID, Card.DeviceName);
end;

procedure TMainForm.HandleCardFilesDropped(Sender: TObject;
  const AFiles: TArray<string>);
var
  Card: TFrameDeviceCard;
begin
  if not (Sender is TFrameDeviceCard) then
    Exit;

  Card := TFrameDeviceCard(Sender);
  OpenQuickShareForDevice(Card.DeviceID, Card.DeviceName, AFiles);
end;

procedure TMainForm.HandleListQuickShareClick(Sender: TObject);
var
  Button: TButton;
  Device: TSTDevice;
  DeviceName: string;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  DeviceName := '';
  Device := nil;
  if FindSyncthingDevice(Button.TagString, Device) then
    try
      DeviceName := Device.Name;
    finally
      Device.Free;
    end;
  OpenQuickShareForDevice(Button.TagString, DeviceName);
end;

procedure TMainForm.HandleListSyncClick(Sender: TObject);
var
  Button: TButton;
  Device: TSTDevice;
  DeviceName: string;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  DeviceName := '';
  Device := nil;
  if FindSyncthingDevice(Button.TagString, Device) then
    try
      DeviceName := Device.Name;
    finally
      Device.Free;
    end;
  OpenRemoteTaskDialogForDevice(Button.TagString, DeviceName);
end;

procedure TMainForm.HandleListScreenShareClick(Sender: TObject);
var
  Button: TButton;
  Device: TSTDevice;
  DeviceName: string;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  DeviceName := '';
  Device := nil;
  if FindSyncthingDevice(Button.TagString, Device) then
    try
      DeviceName := Device.Name;
    finally
      Device.Free;
    end;
  OpenScreenShareForDevice(Button.TagString, DeviceName);
end;

procedure TMainForm.HandleListCopyDeviceIDClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if (Trim(Button.TagString) <> '') and TryCopyTextToClipboard(Button.TagString) then
    Log(TrFmt('Main.UI.DeviceIDCopiedFmt', 'Device ID copied: %s', [Copy(Button.TagString, 1, 12)]), 0);
end;

procedure TMainForm.HandleListDeleteDeviceClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) or not EnsureTaskManagerReady then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
    Exit;
  if FTaskManager.RemoveSyncthingDevice(Button.TagString) then
  begin
    Log(TrFmt('Main.UI.DeviceRemovedFmt', 'Removed machine: %s', [Button.Hint]), 1);
    RefreshDeviceCards;
    UpdateSelfStatus;
    UpdateStatusBar;
  end;
end;

procedure TMainForm.HandleTaskAdded(Sender: TObject; Task: TOmniTask);
begin
  if Assigned(Task) then
  begin
    Log(TrFmt('Main.UI.TaskAddedFmt', 'Task added: %s', [Task.Name]), 0);
    MaybeLogLocalTaskSummary(Task);
  end;
  RefreshLocalTaskList;
  RefreshRemoteTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
begin
  if Assigned(Task) and Assigned(FLocalTaskLogState) then
    FLocalTaskLogState.Remove(Task.ID);
  if Assigned(Task) then
    Log(TrFmt('Main.UI.TaskRemovedFmt', 'Task removed: %s', [Task.Name]), 1);
  RefreshLocalTaskList;
  RefreshRemoteTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
begin
  MaybeLogLocalTaskSummary(Task);
  RefreshLocalTaskList;
  RefreshRemoteTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
begin
  Log(Message, Level);
  if not FIsDestroying and ShouldRefreshForTaskLog(Message) then
  begin
    RefreshDeviceCards;
    RefreshDeviceManagerList;
  end;
end;

procedure TMainForm.HandleQuickShareLog(Sender: TObject; const Msg: string);
begin
  if FSelectedDeviceName <> '' then
    Log(TrFmt('Main.UI.QuickShareWithDeviceFmt', '[Quick Share][%s] %s', [FSelectedDeviceName, Msg]), 0)
  else
    Log(TrFmt('Main.UI.QuickSharePrefixFmt', '[Quick Share] %s', [Msg]), 0);
end;

procedure TMainForm.HandleScreenShareFormLog(Sender: TObject; const Msg: string);
begin
  Log(TrFmt('Main.UI.ScreenShareLogPrefixFmt', '[Screen Share] %s', [Msg]), 0);
end;

class function TMainForm.ShortDisplayDeviceID(const ADeviceID: string): string;
begin
  Result := Trim(ADeviceID);
  if Result = '' then
    Exit(Tr('Main.UI.DevicePending', 'Pending'));
  if Length(Result) > 15 then
    Result := Copy(Result, 1, 12) + '...';
end;

procedure TMainForm.HandleRemoteProxyLog(Sender: TObject; const Msg: string);
begin
  if ContainsText(Msg, 'failed') or ContainsText(Msg, 'error') then
    Log(Msg, 2)
  else if ContainsText(Msg, 'disconnected') or ContainsText(Msg, 'timed out') then
    Log(Msg, 1)
  else
    Log(Msg, 0);
end;

procedure TMainForm.Log(const AMessage: string; ALevel: Integer);
const
  MAX_LOG_LINES = 500;
var
  Prefix: string;
  Line: string;
begin
  if not Assigned(FLogBuffer) then
    Exit;

  case ALevel of
    1: Prefix := '[WARN]';
    2: Prefix := '[ERR ]';
  else
    Prefix := '[INFO]';
  end;

  Line := Format('%s %s %s', [FormatDateTime('hh:nn:ss', Now), Prefix, AMessage]);
  FLogBuffer.Add(Line);
  AppendLogLine(MemoLog, Line);
  if IsSyncLogMessage(AMessage) then
    AppendLogLine(FMemoLogSync, Line);
  if IsMachineLogMessage(AMessage) then
    AppendLogLine(FMemoLogMachine, Line);
  if IsScreenShareLogMessage(AMessage) then
    AppendLogLine(FMemoLogScreenShare, Line);
  if ALevel >= 2 then
    AppendLogLine(FMemoLogError, Line);

  while FLogBuffer.Count > MAX_LOG_LINES do
    FLogBuffer.Delete(0);
end;

procedure TMainForm.BtnClearLogClick(Sender: TObject);
begin
  if Assigned(FLogBuffer) then
    FLogBuffer.Clear;
  if Assigned(MemoLog) then
    MemoLog.Lines.Clear;
  if Assigned(FMemoLogSync) then
    FMemoLogSync.Lines.Clear;
  if Assigned(FMemoLogMachine) then
    FMemoLogMachine.Lines.Clear;
  if Assigned(FMemoLogScreenShare) then
    FMemoLogScreenShare.Lines.Clear;
  if Assigned(FMemoLogError) then
    FMemoLogError.Lines.Clear;
  Log(Tr('Common.LogCleared', 'Log cleared'), 0);
end;

procedure TMainForm.BtnExportLogClick(Sender: TObject);
var
  ExportDir: string;
  ExportFile: string;
begin
  if not Assigned(FLogBuffer) or (FLogBuffer.Count = 0) then
  begin
    Log(Tr('Common.LogEmpty', 'Log is empty, no need to export'), 1);
    Exit;
  end;

  ExportDir := System.IOUtils.TPath.Combine(GetDataRootPath, 'logs');
  if not TDirectory.Exists(ExportDir) then
    TDirectory.CreateDirectory(ExportDir);

  ExportFile := System.IOUtils.TPath.Combine(ExportDir,
    'omnisync-ui-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.log');
  FLogBuffer.SaveToFile(ExportFile, TEncoding.UTF8);
  Log(TrFmt('Common.LogExported', 'Log exported: %s', [ExportFile]), 0);
end;

procedure TMainForm.UpdateStatusBar;
var
  RunningCount: Integer;
  PausedCount: Integer;
begin
  RunningCount := 0;
  PausedCount := 0;

  if not Assigned(FTaskManager) then
  begin
    if Assigned(LblStatusInfo) then
      LblStatusInfo.Text := Tr('Main.UI.StatusPending', 'Total tasks: 0 | Running: 0 | Paused: 0 | Online devices: 0 | Service pending');
    RefreshStatusPanel;
    Exit;
  end;

  RunningCount := FTaskManager.GetRunningCount;
  PausedCount := FTaskManager.GetPausedCount;

  if Assigned(LblStatusInfo) then
    LblStatusInfo.Text := TrFmt('Main.StatusBarFmt', 'Total: %d | Running: %d | Paused: %d | Online: %d | Service: %s',
      [FTaskManager.GetTotalTaskCount, RunningCount, PausedCount, FOnlineDeviceCount, GetServiceStateText]);
  RefreshStatusPanel;
end;

procedure TMainForm.ToggleMainWindow;
begin
  if Visible then
  begin
    DismissTransientUI;
    Hide;
  end
  else
  begin
    Show;
    BringToFront;
  end;
end;

{ ============================================================================ }
{  Overlay Management - Inline QuickTransmit overlay                           }
{ ============================================================================ }

procedure TMainForm.EnsureOverlayComponents;
var
  BlurFx: TBlurEffect;
  HeaderBlur: TBlurEffect;
  FrameShadow: TShadowEffect;
begin
  if Assigned(FOverlayDimmer) then
    Exit;

  // --- Glassmorphism Layer 1: Blurred dimmer background ---
  FOverlayDimmer := TRectangle.Create(Self);
  FOverlayDimmer.Parent := OverlayRegion;
  FOverlayDimmer.Align := TAlignLayout.Client;
  FOverlayDimmer.Fill.Color := $40000000;  // 25% black — lighter for glass feel
  FOverlayDimmer.Stroke.Kind := TBrushKind.None;
  FOverlayDimmer.HitTest := True;
  FOverlayDimmer.OnClick := HandleOverlayDimmerClick;

  // Add blur to simulate frosted glass backdrop
  BlurFx := TBlurEffect.Create(FOverlayDimmer);
  BlurFx.Parent := FOverlayDimmer;
  BlurFx.Softness := 0.3;

  // Also blur the header when overlay is active for full cohesion
  if Assigned(HeaderRect) then
  begin
    HeaderBlur := TBlurEffect.Create(HeaderRect);
    HeaderBlur.Parent := HeaderRect;
    HeaderBlur.Softness := 0; // Start with 0, animate in ShowTransmitOverlay
    HeaderBlur.Name := 'HeaderBlurEffect';
  end;

  // --- Glassmorphism Layer 2: Frosted panel (QuickTransmit frame) ---
  FQuickTransmitFrame := TFrameQuickTransmit.Create(Self);
  FQuickTransmitFrame.Parent := OverlayRegion;
  FQuickTransmitFrame.Align := TAlignLayout.Center;
  FQuickTransmitFrame.Width := 380;
  FQuickTransmitFrame.Height := 480;

  // Apply glass styling to frame's background rectangle
  if Assigned(FQuickTransmitFrame.BgRectangle) then
  begin
    // Semi-transparent white for frosted glass
    if TAppTheme.IsDarkTheme then
      FQuickTransmitFrame.BgRectangle.Fill.Color := $E61E293B  // 90% slate-800
    else
      FQuickTransmitFrame.BgRectangle.Fill.Color := $E6FFFFFF;  // 90% white

    FQuickTransmitFrame.BgRectangle.XRadius := 16;
    FQuickTransmitFrame.BgRectangle.YRadius := 16;

    // Subtle glass border
    FQuickTransmitFrame.BgRectangle.Stroke.Kind := TBrushKind.Solid;
    if TAppTheme.IsDarkTheme then
      FQuickTransmitFrame.BgRectangle.Stroke.Color := $33FFFFFF  // 20% white border
    else
      FQuickTransmitFrame.BgRectangle.Stroke.Color := $33000000; // 20% dark border
    FQuickTransmitFrame.BgRectangle.Stroke.Thickness := 1;
  end;

  // Elevated shadow for depth perception
  FrameShadow := TShadowEffect.Create(FQuickTransmitFrame);
  FrameShadow.Parent := FQuickTransmitFrame;
  FrameShadow.Distance := 12;
  FrameShadow.Direction := 90;
  FrameShadow.Softness := 0.5;
  FrameShadow.Opacity := 0.25;
  FrameShadow.ShadowColor := TAlphaColorRec.Black;

  FQuickTransmitFrame.BringToFront;

  // Wire up the close button
  FQuickTransmitFrame.OnCloseClick := HandleTransmitFrameClose;

  // Connect the QuickShareManager for actual send operations
  if Assigned(FQuickShareManager) then
    FQuickTransmitFrame.SetQuickShareManager(FQuickShareManager);

  FOverlayVisible := False;
end;

procedure TMainForm.ShowTransmitOverlay(const ADeviceID, ADeviceName: string;
  const ADropFiles: TArray<string>);
var
  HBlur: TComponent;
begin
  if FIsDestroying then
    Exit;

  // Ensure QuickShareManager is ready for actual send operations
  EnsureQuickShareManagerReady;

  // Lazy-create overlay components
  EnsureOverlayComponents;

  // Configure the frame for this device
  FSelectedDeviceID := ADeviceID;
  FSelectedDeviceName := ADeviceName;
  FPendingDropFiles := ADropFiles;
  FQuickTransmitFrame.InitForDevice(ADeviceID, ADeviceName);

  // If files were dropped, auto-attach them
  if Length(FPendingDropFiles) > 0 then
  begin
    FQuickTransmitFrame.AttachFiles(FPendingDropFiles);
    Log(TrFmt('Main.UI.OverlayDropFilesFmt', 'Dropped %d file(s) for %s',
      [Length(FPendingDropFiles), ADeviceName]), 0);
  end;

  // Animate in: start invisible, slide up
  OverlayRegion.Opacity := 0;
  OverlayRegion.Visible := True;
  OverlayRegion.BringToFront;
  FQuickTransmitFrame.BringToFront;
  FQuickTransmitFrame.Position.Y := OverlayRegion.Height;  // start below

  // Animate header blur
  HBlur := HeaderRect.FindComponent('HeaderBlurEffect');
  if HBlur is TBlurEffect then
    TAnimator.AnimateFloat(TBlurEffect(HBlur), 'Softness', 0.5, 0.2);

  // Fade in the dimmer
  TAnimator.AnimateFloat(OverlayRegion, 'Opacity', 1.0, 0.2);

  // Slide in the transmit frame to center
  TAnimator.AnimateFloat(FQuickTransmitFrame, 'Position.Y',
    (OverlayRegion.Height - FQuickTransmitFrame.Height) / 2, 0.3,
    TAnimationType.Out, TInterpolationType.Back);

  FOverlayVisible := True;

  if ADeviceName <> '' then
    Log(TrFmt('Main.UI.OverlayOpenedFmt', 'Quick Transmit opened for %s', [ADeviceName]), 0)
  else
    Log(Tr('Main.UI.OverlayOpened', 'Quick Transmit overlay opened'), 0);
end;

procedure TMainForm.DismissTransientUI(const AKeepWait: Boolean);
begin
  HideStatusPanel;
  HideTransmitOverlay;
  if not AKeepWait then
    HideFlashWait;
end;

procedure TMainForm.HideTransmitOverlay;
var
  HBlur: TComponent;
  HideProc: TThreadProcedure;
begin
  if not FOverlayVisible then
    Exit;

  FOverlayVisible := False;

  // Animate out header blur
  HBlur := HeaderRect.FindComponent('HeaderBlurEffect');
  if HBlur is TBlurEffect then
    TAnimator.AnimateFloat(TBlurEffect(HBlur), 'Softness', 0, 0.2);

  // Animate out: slide down + fade
  if Assigned(FQuickTransmitFrame) then
    TAnimator.AnimateFloat(FQuickTransmitFrame, 'Position.Y',
      OverlayRegion.Height, 0.25);
  TAnimator.AnimateFloat(OverlayRegion, 'Opacity', 0, 0.2);

  // After animation completes, hide the region
  TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(280);
      HideProc :=
        procedure
        begin
          if not FIsDestroying and Assigned(OverlayRegion) and not FOverlayVisible then
            OverlayRegion.Visible := False;
        end;
      TThread.Queue(nil, HideProc);
    end).Start;
end;

procedure TMainForm.HandleOverlayDimmerClick(Sender: TObject);
begin
  DismissTransientUI;
end;

procedure TMainForm.HandleTransmitFrameClose(Sender: TObject);
begin
  DismissTransientUI;
end;

end.
