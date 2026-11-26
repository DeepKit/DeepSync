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
  uAppTheme, uFrameDeviceCard, uTaskManager, uTaskContracts,
  uCloudStorageInterface,
  uFormStateBinder,
  uAddMachineWizardForm,
  uImportRemoteSyncWizardForm,
  uDeviceManagerForm, uSettingsForm, uUpgradeForm,
  uSyncthingModels,
  uSyncthingAPI,
  uStatusPanelForm, uStatusPanelFrame,
  uNewRemoteTaskForm, uRemoteSyncCommand, uRemoteCommandDialog, uRemoteSyncModeDialog,
  uSimpleConfirmDialog, uFlashWaitForm,
  uRemoteTaskWizardForm,
  FMX.Ani,
  uNewLocalTaskForm,
  uNewCloudTaskForm,
  uAgentSupervisor,
  uAgentSnapshotStore,
  DeepBase.AutoFix,
  DeepBase.AutoFix.ScenarioRunner,
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef
  {$IFDEF MSWINDOWS}
  , uTrayIcon
  {$ENDIF};

type
  TMainForm = class;
  TMainFormSafeProc = reference to procedure(AMainForm: TMainForm);

  IMainFormAsyncRef = interface
    ['{83A3A51A-6D2D-485A-8304-6A2F951C73C2}']
    procedure Detach;
    function TryGetOwner(out AOwner: TMainForm): Boolean;
    procedure Queue(const AProc: TMainFormSafeProc);
    procedure QueueDelayed(ADelayMs: Cardinal; const AProc: TMainFormSafeProc);
  end;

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
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure BtnClearLogClick(Sender: TObject);
    procedure BtnExportLogClick(Sender: TObject);
  private
    FDeviceCards: TObjectList<TFrameDeviceCard>;
    FDeviceListBox: TListBox;
    FBtnLocalSync: TButton;
    FBtnLocalTaskRefresh: TButton;
    FBtnPasteRemoteCommand: TButton;
    FSyncTabs: TTabControl;
    FTabLocalSync: TTabItem;
    FTabRemoteSync: TTabItem;
    FTabCloudSync: TTabItem;
    FMainTabs: TTabControl;
    FTabSyncList: TTabItem;
    FTabMachineList: TTabItem;
    FTabLogWindow: TTabItem;
    FTabFeatureIntro: TTabItem;
    FLogTabs: TTabControl;
    FTabLogAll: TTabItem;
    FTabLogSync: TTabItem;
    FTabLogMachine: TTabItem;
    FTabLogError: TTabItem;
    FLogTabAllSurface: TRectangle;
    FLogTabSyncSurface: TRectangle;
    FLogTabMachineSurface: TRectangle;
    FLogTabErrorSurface: TRectangle;
    FFeatureIntroScroll: TVertScrollBox;
    FFeatureIntroLayout: TLayout;
    FMemoLogSync: TMemo;
    FMemoLogMachine: TMemo;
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
    FBtnMachineRefresh: TButton;
    FTaskPanel: TRectangle;
    FLblTaskTitle: TLabel;
    FLblTaskSummary: TLabel;
    FTaskListBox: TListBox;
    FRemoteTaskPanel: TRectangle;
    FLblRemoteTaskTitle: TLabel;
    FLblRemoteTaskSummary: TLabel;
    FRemoteTaskListBox: TListBox;
    FBtnRemoteTaskRefresh: TButton;
    FBtnRemoteTaskWizard: TButton;
    FCloudTaskPanel: TRectangle;
    FLblCloudTaskTitle: TLabel;
    FLblCloudTaskSummary: TLabel;
    FCloudTaskListBox: TListBox;
    FBtnCloudTaskRefresh: TButton;
    FBtnCloudSync: TButton;
    FAgentLocalTasks: TObjectList<TOmniTask>;
    FAgentRemoteTasks: TObjectList<TOmniTask>;
    FAgentCloudTasks: TObjectList<TOmniTask>;
    FAgentDevices: TObjectList<TSTDevice>;
    FAgentSyncthingStatus: TOmniAgentSyncthingStatus;
    FLogBuffer: TStringList;
    FLocalSyncthingAPI: TSyncthingAPI;
    FAgentSupervisor: TOmniAgentSupervisor;
    FAgentSnapshotStore: TAgentSnapshotStore;
    FBackgroundRefreshTimer: TTimer;
    FStatusPanelForm: TStatusPanelForm;
    FFlashWaitForm: TFlashWaitForm;
    FDeviceManagerForm: TDeviceManagerForm;
    FAsyncRef: IMainFormAsyncRef;
    FIsDestroying: Boolean;
    FStartupAutoInitQueued: Boolean;
    FTransientActionPending: Boolean;
    FShutdownCloseQueued: Boolean;
    FAllowCloseToExit: Boolean;
    FSuspendBackgroundRefresh: Boolean;
    FBackgroundRefreshInFlight: Integer;
    FLastServiceDiagnostic: string;
    FLastAgentServiceLog: string;
    FLastAgentServiceReady: Boolean;
    FLastAgentEventSequence: Int64;
    FLastAgentLogMessage: string;
    FLastAgentLogTick: UInt64;
    FLastAgentDeviceError: string;
    FLastAgentDeviceErrorTick: UInt64;
    FLastAgentStatusError: string;
    FLastAgentStatusErrorTick: UInt64;
    FAgentLocalTasksTick: UInt64;
    FAgentLocalTasksUpdatedAt: TDateTime;
    // 最近一次由 IPC 返回值直接写入本地任务快照的时刻（权威值）。Agent 快照库是
    // 该状态的缓存，updated_at 早于本时刻的快照不得覆盖它，否则新建的任务会在
    // 列表里闪断（D2 的第二个成因：缓存回写覆盖权威值）。
    FAgentLocalTasksAuthoritativeAt: TDateTime;
    FAgentRemoteTasksTick: UInt64;
    FAgentCloudTasksTick: UInt64;
    FAgentDevicesTick: UInt64;
    FAgentDevicesRetryTick: UInt64;
    FAgentSyncthingStatusTick: UInt64;
    FAgentSyncthingRetryTick: UInt64;
    FRecentAgentSyncFiles: TObjectDictionary<string, TStringList>;
    FDeviceViewMode: TDeviceViewMode;
    FSelectedDeviceID: string;
    FSelectedDeviceName: string;
    // --- Overlay Integration ---
    FDeviceCardMap: TDictionary<string, TFrameDeviceCard>;
    FDeviceListItemMap: TDictionary<string, TListBoxItem>;
    FOnlineDeviceCount: Integer;
    StatusBar: TLayout;
    LblStatusInfo: TLabel;
    {$IFDEF MSWINDOWS}
    FTrayIcon: TTrayIcon;
    {$ENDIF}
    procedure InitializeLanguage;
    procedure InitializeAgentSupervisor;
    procedure InitializeAgentSnapshotStore;
    procedure InitializeLocalSyncthingAPI;
    procedure CreateBackgroundRefreshTimer;
    function EnsureLocalSyncthingAPIReady(const AWarmupViaAgent: Boolean = True;
      const ALogFailures: Boolean = False): Boolean;
    function GetLocalSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
    function TryAddLocalSyncthingDevice(const ADevice: TSTDevice): Boolean;
    function TryRemoveLocalSyncthingDevice(const ADeviceID: string): Boolean;
    function TryLoadLocalTasksFromDatabaseSnapshot: Boolean;
    procedure ClearAgentSnapshots;
    function ReplaceAgentTaskSnapshot(var ATarget: TObjectList<TOmniTask>;
      const ASource: TObjectList<TOmniTask>): Boolean;
    procedure UpsertAgentTaskSnapshot(var ATarget: TObjectList<TOmniTask>;
      ATask: TOmniTask);
    function ReplaceAgentDeviceSnapshot(const ASource: TObjectList<TSTDevice>): Boolean;
    function EnsureAgentLocalTasksLoaded: Boolean;
    function EnsureAgentRemoteTasksLoaded: Boolean;
    function EnsureAgentCloudTasksLoaded: Boolean;
    function EnsureAgentDevicesLoaded: Boolean;
    function EnsureAgentSyncthingStatusLoaded: Boolean;
    function BuildLocalTaskStatusText(ATask: TOmniTask): string;
    procedure RequestBackgroundSnapshotRefresh;
    function CanUseAgentService: Boolean;
    function TryGetTaskSnapshot(const ATaskID: string; out ATask: TOmniTask): Boolean;
    function GetOwnedDeviceSnapshot: TObjectList<TSTDevice>;
    function GetAgentTotalTaskCount: Integer;
    function GetAgentRunningTaskCount: Integer;
    function GetAgentPausedTaskCount: Integer;
    procedure DetachAsyncRef;
    function GetAsyncRef: IMainFormAsyncRef;
    procedure QueueUI(const AProc: TMainFormSafeProc);
    procedure QueueUIDelayed(ADelayMs: Cardinal; const AProc: TMainFormSafeProc);
    procedure QueueDeferredLanguageInitialization;
    procedure HandleLanguageChanged(Sender: TObject);
    procedure ApplyLocalizedText(const ARefreshRuntimeState: Boolean = True);
    procedure ApplyTheme;
    procedure ApplyLogMemoTheme(AMemo: TMemo; const AFontColor: TAlphaColor);
    procedure ConfigureTopBar;
    procedure CheckSyncthingStatus;
    procedure QueueStartupAutoInitialization;
    procedure EnsureSyncthingRunningDirect(AAsyncRef: IMainFormAsyncRef);
    procedure WaitForLocalSyncthingApiReady(AAsyncRef: IMainFormAsyncRef;
      const AConfigPath: string; AMaxWaitMs: Cardinal);
    class function GetUITickCount: UInt64; static;
    function IsAgentCacheFresh(ALastTick: UInt64; AIntervalMs: Cardinal): Boolean;
    procedure InvalidateAgentDeviceSnapshot;
    procedure LogThrottled(var ALastMessage: string; var ALastTick: UInt64;
      const AMessage: string; ALevel: Integer; ACooldownMs: Cardinal);
    procedure CreateInfoBanner;
    procedure CreateMainTabs;
    procedure CreateSyncTabs;
    procedure CreateLogTabs;
    function CreateLogTabSurface(ATab: TTabItem): TRectangle;
    function CreateLogMemo(AParent: TFmxObject): TMemo;
    procedure CreateLocalSyncButton;
    procedure CreateCloudSyncButton;
    procedure CreatePasteRemoteCommandButton;
    procedure CreateTaskPanel;
    procedure CreateRemoteTaskPanel;
    procedure CreateCloudTaskPanel;
    procedure CreateMachineActionBar;
    procedure CreateFeatureIntroPage;
    procedure CreateStatusBar;
    procedure ApplyStartupPlaceholders;
    procedure PopulateFeatureIntroPage;
    procedure RelayoutAdaptiveControls;
    procedure CreateDeviceListBox;
    procedure CreateMachineStatusPanel;
    procedure EnsureMachinePageCreated;
    procedure EnsureRemoteSyncPageCreated;
    procedure EnsureCloudSyncPageCreated;
    procedure EnsureLogPageCreated;
    procedure EnsureFeatureIntroPageCreated;
    procedure LoadDeviceViewMode;
    procedure ApplyDeviceViewMode;
    function IsSyncthingServiceReachable: Boolean;
    function IsSyncthingServiceConnected: Boolean;
    function GetServiceHealthState: TServiceHealthState;
    function GetServiceStateText: string;
    function GetServiceDiagnosticText: string;
    function GetSnapshotTaskCount: Integer;
    function GetSnapshotOnlineDeviceCount: Integer;
    function GetServiceHealthStateFromSnapshot: TServiceHealthState;
    function GetServiceStateTextFromSnapshot: string;
    function GetServiceDiagnosticTextFromSnapshot: string;
    function GetSnapshotTaskCountFromSnapshot: Integer;
    function GetSnapshotOnlineDeviceCountFromSnapshot: Integer;
    function BuildProxyChainStatusText: string;
    function BuildProxyChainStatusTextFromSnapshot: string;
    procedure AddDevicePlaceholderActions(AParent: TFmxObject; const ATop: Single);
    procedure GetDevicePlaceholderCopy(out ATitle: string; out AHint: string);
    function GetLocalDeviceID: string;
    function GetLocalDeviceIDFromSnapshot: string;
    function IsLocalDevice(const ADevice: TSTDevice): Boolean;
    procedure InjectLocalDevice(ADevices: TObjectList<TSTDevice>);
    procedure RefreshDeviceCards;
    procedure RefreshLocalTaskList;
    procedure RefreshRemoteTaskList;
    procedure RefreshCloudTaskList;
    procedure RefreshLocalTaskListFromSnapshot;
    procedure RefreshRemoteTaskListFromSnapshot;
    procedure RefreshCloudTaskListFromSnapshot;
    procedure ClearDeviceCards;
    procedure ClearDeviceList;
    procedure ClearTaskList;
    procedure ClearRemoteTaskList;
    procedure ClearCloudTaskList;
    procedure AddPlaceholderCard(const ATitle: string = ''; const AHint: string = '');
    procedure AddPlaceholderListItem(const ATitle: string = ''; const AHint: string = '');
    procedure AddTaskListPlaceholder(const AText: string);
    procedure AddRemoteTaskListPlaceholder(const AText: string);
    procedure AddCloudTaskListPlaceholder(const AText: string);
    procedure AddDeviceCard(ADevice: TSTDevice);
    procedure AddDeviceListItem(ADevice: TSTDevice);
    procedure AddLocalTaskListItem(ATask: TOmniTask);
    procedure AddRemoteTaskListItem(ATask: TOmniTask);
    procedure AddCloudTaskListItem(ATask: TOmniTask);
    procedure UpdateLocalTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
    procedure UpdateRemoteTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
    procedure UpdateCloudTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
    function TryRefreshLocalTaskListInPlace(const ATasks: TArray<TOmniTask>): Boolean;
    function TryRefreshRemoteTaskListInPlace(const ATasks: TArray<TOmniTask>): Boolean;
    function TryRefreshCloudTaskListInPlace(const ATasks: TArray<TOmniTask>): Boolean;
    class function GetTaskStatusText(ATask: TOmniTask): string; static;
    class function GetLocalTaskModeText(ATask: TOmniTask): string; static;
    class function GetLocalTaskDirectionText(ATask: TOmniTask): string; static;
    class function GetCloudStorageTypeText(ATask: TOmniTask): string; static;
    class function GetCloudTaskDirectionText(ATask: TOmniTask): string; static;
    class function GetTaskDisplayFileName(const APath: string): string; static;
    procedure UpdateTaskSummary;
    procedure UpdateRemoteTaskSummary;
    procedure UpdateCloudTaskSummary;
    procedure UpdateMachineStatusSummary;
    procedure UpdateSelfStatus;
    procedure UpdateTaskSummaryFromSnapshot;
    procedure UpdateRemoteTaskSummaryFromSnapshot;
    procedure UpdateCloudTaskSummaryFromSnapshot;
    procedure UpdateMachineStatusSummaryFromSnapshot;
    procedure UpdateSelfStatusFromSnapshot;
    procedure UpdateStatusBarFromSnapshot;
    procedure ShowInfoBanner(const AMessage: string);
    procedure HideInfoBanner;
    procedure AppendLogLine(AMemo: TMemo; const ALine: string);
    function IsSyncLogMessage(const AMessage: string): Boolean;
    function IsMachineLogMessage(const AMessage: string): Boolean;
    class function GetAgentEventTaskKey(const APrefix: string): string; static;
    procedure RememberAgentSyncFileName(const APrefix, AFileName: string);
    function TryGetRecentAgentSyncFilesText(const APrefix: string; out AText: string): Boolean;
    procedure ClearRecentAgentSyncFiles(const APrefix: string);
    function TryResolveAgentEventFileName(const APrefix: string; out AFileName: string): Boolean;
    function NormalizeAgentEventMessage(const AMessage: string): string;
    procedure ApplyAgentEvents(const AEvents: TArray<TOmniAgentEvent>);
    procedure RefreshCurrentMainTabAsync(const AReason: string = '');
    procedure RefreshCurrentSyncTabAsync(const AReason: string = '');
    procedure PositionStandaloneForm(AForm: TForm; const AOffsetX, AOffsetY: Integer);
    procedure EnsureFlashWaitForm;
    procedure ShowFlashWait(const AMessage: string);
    procedure HideFlashWait;
    procedure ExecuteDeferredTransientAction(const AWaitMessage: string;
      const AAction: TThreadProcedure);
    procedure ExecuteTransientBackgroundAction(const AWaitMessage: string;
      const AAction: TThreadProcedure; const AOnDone: TMainFormSafeProc = nil);
    procedure EnsureStatusPanelForm;
    procedure RefreshStatusPanel;
    procedure RefreshStatusPanelFromSnapshot;
    procedure ShowStatusPanel;
    procedure HideStatusPanel;
    function BuildStatusPanelTasks: TArray<TStatusPanelTaskInfo>;
    function BuildStatusPanelTasksFromSnapshot: TArray<TStatusPanelTaskInfo>;
    function MapTaskStatusToPanelStatus(ATaskStatus: TOmniTaskStatus): uAppTheme.TSyncStatus;
    procedure HandleStatusInfoClick(Sender: TObject);
    procedure HandleStatusPanelClose(Sender: TObject);
    procedure ShowLocalSyncDialog;
    procedure ShowEditLocalTaskDialog(const ATaskID: string);
    procedure ShowCloudSyncDialog;
    procedure ShowEditCloudTaskDialog(const ATaskID: string);
    procedure ShowRemoteTaskWizard;
    function WizardCreateRemoteTask(const ATaskData: TRemoteTaskData;
      out AFolderID: string): Boolean;
    procedure HandleWizardOpenDeviceManager(Sender: TObject);
    procedure ShowSettingsInfo;
    procedure ShowDevicesInfoCore;
    procedure TestAddedMachineAsync(const ADeviceID, ADeviceName: string);
    procedure OpenRemoteTaskDialogForDevice(const ADeviceID, ADeviceName: string);
    procedure OpenRemoteTaskDialogForDeviceCore(const ADeviceID, ADeviceName: string);
    function TryCopyTextToClipboard(const AText: string): Boolean;
    function FindSyncthingDevice(const ADeviceID: string; out ADevice: TSTDevice): Boolean;
    function EnsureRemoteCommandDevice(const ACommand: TRemoteSyncCommand): Boolean;
    function ImportRemoteCommand(const ACommand: TRemoteSyncCommand): Boolean;
    procedure ShowGeneratedRemoteCommands(const ATaskData: TRemoteTaskData);
    procedure HandleDeviceAdded(Sender: TObject);
    procedure HandleDeviceRemoved(Sender: TObject);
    procedure RefreshDeviceManagerList;
    procedure HandleHeaderLocalSyncClick(Sender: TObject);
    procedure HandleHeaderCloudSyncClick(Sender: TObject);
    procedure HandleHeaderPasteRemoteCommandClick(Sender: TObject);
    procedure HandleHeaderSettingsClick(Sender: TObject);
    procedure HandleHeaderCopyLocalIDClick(Sender: TObject);
    procedure HandleMainTabsChange(Sender: TObject);
    procedure HandleSyncTabsChange(Sender: TObject);
    procedure HandleMachineAddClick(Sender: TObject);
    procedure HandleMachineImportClick(Sender: TObject);
    procedure HandleMachineRefreshClick(Sender: TObject);
    procedure HandleLocalTaskRefreshClick(Sender: TObject);
    procedure HandleRemoteTaskRefreshClick(Sender: TObject);
    procedure HandleCloudTaskRefreshClick(Sender: TObject);
    procedure HandleRemoteTaskWizardClick(Sender: TObject);
    procedure HandleLocalTaskOpenSourceClick(Sender: TObject);
    procedure HandleLocalTaskOpenTargetClick(Sender: TObject);
    procedure HandleLocalTaskToggleClick(Sender: TObject);
    procedure HandleLocalTaskEditClick(Sender: TObject);
    procedure HandleLocalTaskDeleteClick(Sender: TObject);
    procedure HandleRemoteTaskOpenFolderClick(Sender: TObject);
    procedure HandleRemoteTaskToggleClick(Sender: TObject);
    procedure HandleRemoteTaskDeleteClick(Sender: TObject);
    procedure HandleCloudTaskOpenFolderClick(Sender: TObject);
    procedure HandleCloudTaskToggleClick(Sender: TObject);
    procedure HandleCloudTaskEditClick(Sender: TObject);
    procedure HandleCloudTaskDeleteClick(Sender: TObject);
    procedure HandleCardSyncClick(Sender: TObject);
    procedure HandleCardFilesDropped(Sender: TObject; const AFiles: TArray<string>);
    procedure HandleListSyncClick(Sender: TObject);
    procedure HandleListCopyDeviceIDClick(Sender: TObject);
    procedure HandleListDeleteDeviceClick(Sender: TObject);
    procedure HandleBackgroundRefreshTimer(Sender: TObject);
    procedure HandlePlaceholderActionClick(Sender: TObject);
    procedure Log(const AMessage: string; ALevel: Integer = 0);
    procedure StartAllTasks;
    procedure PauseAllTasks;
    {$IFDEF MSWINDOWS}
    procedure EnsureTrayIcon;
    procedure ApplyTaskbarVisibility(const AShowInTaskbar: Boolean);
    procedure RestoreMainWindowFromTray;
    procedure HandleTrayToggle(Sender: TObject);
    procedure HandleTrayShow(Sender: TObject);
    procedure HandleTrayExit(Sender: TObject);
    procedure HandleTrayStartAll(Sender: TObject);
    procedure HandleTrayPauseAll(Sender: TObject);
    procedure HandleTrayQueryTooltip(Sender: TObject; var ATooltip: string);
    {$ENDIF}
    // --- Overlay Management ---
    procedure DismissTransientUI(const AKeepWait: Boolean = False);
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
    // 三个同步页签（局域网/远程/网盘）的创建。公有：一是让 CreateSyncTabs 保持薄壳，
    // 二是让回归用例能在不实例化主窗体的情况下断言"页签确实被创建"——
    // MASTER-005 曾因漏建云端页签（P0）而门禁全绿，根因就是没有用例覆盖这件事。
    class function BuildSyncTabs(AOwner: TComponent; AParent: TFmxObject;
      out ALocalTab, ARemoteTab, ACloudTab: TTabItem): TTabControl; static;
    procedure UpdateStatusBar;
    procedure ToggleMainWindow;
    procedure MinimizeToTray(const AShowBalloon: Boolean);
  end;

var
  MainForm: TMainForm;

implementation

{$R *.fmx}

uses
  System.DateUtils,
  System.SyncObjs,
  System.JSON,
  DeepBase.Manager, DeepBase.Config, DeepBase.i18n,
  uStoragePaths, uAtomicWrite, uPlatformUtils, uSyncDatabase, uOmniIPC
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, FMX.Platform.Win
  {$ENDIF}
  ;

type
  TMainFormAsyncRef = class(TInterfacedObject, IMainFormAsyncRef)
  private
    FOwner: TMainForm;
  public
    constructor Create(AOwner: TMainForm);
    procedure Detach;
    function TryGetOwner(out AOwner: TMainForm): Boolean;
    procedure Queue(const AProc: TMainFormSafeProc);
    procedure QueueDelayed(ADelayMs: Cardinal; const AProc: TMainFormSafeProc);
  end;

  TBackgroundRefreshResult = class
  public
    AgentReady: Boolean;
    StatusLoaded: Boolean;
    LocalTasksLoaded: Boolean;
    LocalTasksUpdatedAt: TDateTime;
    RemoteTasksLoaded: Boolean;
    CloudTasksLoaded: Boolean;
    DevicesLoaded: Boolean;
    ErrorText: string;
    DiagnosticText: string;
    Status: TOmniAgentSyncthingStatus;
    LocalTasks: TObjectList<TOmniTask>;
    RemoteTasks: TObjectList<TOmniTask>;
    CloudTasks: TObjectList<TOmniTask>;
    Devices: TObjectList<TSTDevice>;
    Events: TArray<TOmniAgentEvent>;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TBackgroundRefreshResult.Create;
begin
  inherited Create;
  Status := Default(TOmniAgentSyncthingStatus);
  LocalTasksUpdatedAt := 0;
  LocalTasks := nil;
  RemoteTasks := nil;
  CloudTasks := nil;
  Devices := nil;
end;

destructor TBackgroundRefreshResult.Destroy;
begin
  Devices.Free;
  CloudTasks.Free;
  RemoteTasks.Free;
  LocalTasks.Free;
  inherited Destroy;
end;

constructor TMainFormAsyncRef.Create(AOwner: TMainForm);
begin
  inherited Create;
  FOwner := AOwner;
end;

procedure TMainFormAsyncRef.Detach;
begin
  TMonitor.Enter(Self);
  try
    FOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

function TMainFormAsyncRef.TryGetOwner(out AOwner: TMainForm): Boolean;
begin
  TMonitor.Enter(Self);
  try
    AOwner := FOwner;
    Result := Assigned(AOwner) and
      not (csDestroying in AOwner.ComponentState) and
      not AOwner.FIsDestroying;
    if not Result then
      AOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TMainFormAsyncRef.Queue(const AProc: TMainFormSafeProc);
var
  AsyncRef: IMainFormAsyncRef;
begin
  if not Assigned(AProc) then
    Exit;

  AsyncRef := Self;
  TThread.ForceQueue(nil,
    procedure
    var
      MainForm: TMainForm;
    begin
      if AsyncRef.TryGetOwner(MainForm) then
        AProc(MainForm);
    end);
end;

procedure TMainFormAsyncRef.QueueDelayed(ADelayMs: Cardinal;
  const AProc: TMainFormSafeProc);
var
  AsyncRef: IMainFormAsyncRef;
begin
  if not Assigned(AProc) then
    Exit;

  AsyncRef := Self;
  TThread.CreateAnonymousThread(
    procedure
    begin
      if ADelayMs > 0 then
        Sleep(ADelayMs);
      AsyncRef.Queue(AProc);
    end).Start;
end;

procedure AppendStartupTrace(const AMessage: string);
var
  TraceFile: string;
  Line: string;
begin
  try
    TraceFile := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetTempPath,
      'DeepSync_startup_trace.log');
    Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + AMessage + sLineBreak;
    TFile.AppendAllText(TraceFile, Line, TEncoding.UTF8);
  except
    // Ignore tracing failures during startup diagnostics.
  end;
end;

function GetDataRootPath: string;
var
  UB: TDeepBaseManager;
begin
  UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized and (UB.RootPath <> '') then
    Result := EnsureDataDirectory(UB.RootPath)
  else
    Result := GetDeepBaseDataPath;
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

function CloneTaskForUI(ASource: TOmniTask): TOmniTask;
begin
  Result := nil;
  if not Assigned(ASource) then
    Exit;

  Result := TOmniTask.Create;
  Result.ID := ASource.ID;
  Result.TaskType := ASource.TaskType;
  Result.Name := ASource.Name;
  Result.SourcePath := ASource.SourcePath;
  Result.TargetPath := ASource.TargetPath;
  Result.Status := ASource.Status;
  Result.Progress := ASource.Progress;
  Result.CurrentFile := ASource.CurrentFile;
  Result.Enabled := ASource.Enabled;
  Result.AutoResume := ASource.AutoResume;
  Result.LastSync := ASource.LastSync;
  Result.RuntimePhase := ASource.RuntimePhase;
  Result.LocalTaskData := ASource.LocalTaskData;
  Result.RemoteTaskData := ASource.RemoteTaskData;
  Result.CloudTaskData := ASource.CloudTaskData;
end;

function CloneDeviceForUI(ASource: TSTDevice): TSTDevice;
begin
  Result := nil;
  if not Assigned(ASource) then
    Exit;

  Result := TSTDevice.Create;
  Result.DeviceID := ASource.DeviceID;
  Result.Name := ASource.Name;
  Result.Addresses := Copy(ASource.Addresses);
  Result.Connected := ASource.Connected;
  Result.Paused := ASource.Paused;
  Result.LastSeen := ASource.LastSeen;
  Result.ConnectionState := ASource.ConnectionState;
end;

function CloneDeviceListForUI(ASource: TObjectList<TSTDevice>): TObjectList<TSTDevice>;
var
  SourceDevice: TSTDevice;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  if not Assigned(ASource) then
    Exit;

  for SourceDevice in ASource do
    Result.Add(CloneDeviceForUI(SourceDevice));
end;

const
  AGENT_UI_CACHE_MS = 1200;
  AGENT_UI_ERROR_COOLDOWN_MS = 15000;
  AGENT_UI_FAILURE_RETRY_MS = 1500;

class function TMainForm.GetUITickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function TMainForm.IsAgentCacheFresh(ALastTick: UInt64; AIntervalMs: Cardinal): Boolean;
begin
  Result := (ALastTick <> 0) and ((GetUITickCount - ALastTick) < AIntervalMs);
end;

procedure TMainForm.InvalidateAgentDeviceSnapshot;
begin
  if Assigned(FAgentDevices) then
    FAgentDevices.Clear;
  FAgentSyncthingStatus := Default(TOmniAgentSyncthingStatus);
  FAgentDevicesTick := 0;
  FAgentDevicesRetryTick := 0;
  FAgentSyncthingStatusTick := 0;
  FAgentSyncthingRetryTick := 0;
  FLastAgentDeviceError := '';
  FLastAgentDeviceErrorTick := 0;
  FLastAgentStatusError := '';
  FLastAgentStatusErrorTick := 0;
end;

procedure TMainForm.LogThrottled(var ALastMessage: string; var ALastTick: UInt64;
  const AMessage: string; ALevel: Integer; ACooldownMs: Cardinal);
var
  CurrentTick: UInt64;
begin
  CurrentTick := GetUITickCount;
  if SameText(ALastMessage, AMessage) and (ALastTick <> 0) and
     ((CurrentTick - ALastTick) < ACooldownMs) then
    Exit;
  ALastMessage := AMessage;
  ALastTick := CurrentTick;
  Log(AMessage, ALevel);
end;

procedure TMainForm.FormCreate(Sender: TObject);
begin
  AppendStartupTrace('FormCreate begin');
  ShowHint := True;
  FIsDestroying := False;
  FSelectedDeviceID := '';
  FSelectedDeviceName := '';
  FStatusPanelForm := nil;
  FFlashWaitForm := nil;
  FDeviceManagerForm := nil;
  FAgentSupervisor := nil;
  FAgentSnapshotStore := nil;
  FBackgroundRefreshTimer := nil;
  FAsyncRef := nil;
  FStartupAutoInitQueued := False;
  FTransientActionPending := False;
  FShutdownCloseQueued := False;
  FAllowCloseToExit := False;
  FSuspendBackgroundRefresh := False;
  FBackgroundRefreshInFlight := 0;
  FLastServiceDiagnostic := '';
  FLastAgentServiceLog := '';
  FLastAgentServiceReady := False;
  FLastAgentEventSequence := 0;
  FLastAgentLogMessage := '';
  FLastAgentLogTick := 0;
  FLastAgentDeviceError := '';
  FLastAgentDeviceErrorTick := 0;
  FLastAgentStatusError := '';
  FLastAgentStatusErrorTick := 0;
  FAgentLocalTasksTick := 0;
  FAgentLocalTasksUpdatedAt := 0;
  FAgentLocalTasksAuthoritativeAt := 0;
  FAgentRemoteTasksTick := 0;
  FAgentCloudTasksTick := 0;
  FAgentDevicesTick := 0;
  FAgentDevicesRetryTick := 0;
  FAgentSyncthingStatusTick := 0;
  FAgentSyncthingRetryTick := 0;
  FDeviceViewMode := dvmCards;
  FBtnLocalSync := nil;
  FBtnLocalTaskRefresh := nil;
  FBtnPasteRemoteCommand := nil;
  FSyncTabs := nil;
  FTabLocalSync := nil;
  FTabRemoteSync := nil;
  FTabCloudSync := nil;
  FMainTabs := nil;
  FTabSyncList := nil;
  FTabMachineList := nil;
  FTabLogWindow := nil;
  FTabFeatureIntro := nil;
  FLogTabs := nil;
  FTabLogAll := nil;
  FTabLogSync := nil;
  FTabLogMachine := nil;
  FTabLogError := nil;
  FLogTabAllSurface := nil;
  FLogTabSyncSurface := nil;
  FLogTabMachineSurface := nil;
  FLogTabErrorSurface := nil;
  FFeatureIntroScroll := nil;
  FFeatureIntroLayout := nil;
  FMemoLogSync := nil;
  FMemoLogMachine := nil;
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
  FBtnMachineRefresh := nil;
  FTaskPanel := nil;
  FLblTaskTitle := nil;
  FLblTaskSummary := nil;
  FTaskListBox := nil;
  StatusBar := nil;
  LblStatusInfo := nil;
  FRemoteTaskPanel := nil;
  FLblRemoteTaskTitle := nil;
  FLblRemoteTaskSummary := nil;
  FRemoteTaskListBox := nil;
  FBtnRemoteTaskRefresh := nil;
  FBtnRemoteTaskWizard := nil;
  FCloudTaskPanel := nil;
  FLblCloudTaskTitle := nil;
  FLblCloudTaskSummary := nil;
  FCloudTaskListBox := nil;
  FBtnCloudTaskRefresh := nil;
  FBtnCloudSync := nil;
  FAgentLocalTasks := TObjectList<TOmniTask>.Create(True);
  FAgentRemoteTasks := TObjectList<TOmniTask>.Create(True);
  FAgentCloudTasks := TObjectList<TOmniTask>.Create(True);
  FAgentDevices := TObjectList<TSTDevice>.Create(True);
  FAgentSyncthingStatus := Default(TOmniAgentSyncthingStatus);
  FRecentAgentSyncFiles := TObjectDictionary<string, TStringList>.Create([doOwnsValues]);
  FDeviceCardMap := TDictionary<string, TFrameDeviceCard>.Create;
  FDeviceListItemMap := TDictionary<string, TListBoxItem>.Create;
  FOnlineDeviceCount := 0;
  {$IFDEF MSWINDOWS}
  FTrayIcon := nil;
  {$ENDIF}

  Touch.InteractiveGestures := [];
  // 允许用户拖动边框改窗口大小；下限卡在设计基准附近，再小顶部栏和操作按钮会相互叠住。
  BorderStyle := TFmxFormBorderStyle.Sizeable;
  Constraints.MinWidth := 720;
  Constraints.MinHeight := 540;
  WindowState := TWindowState.wsNormal;
  if Assigned(ScrollBoxDeviceFlow) then
  begin
    ScrollBoxDeviceFlow.Touch.InteractiveGestures := [];
    ScrollBoxDeviceFlow.ClipChildren := True;
    ScrollBoxDeviceFlow.Visible := False;
  end;
  if Assigned(MemoLog) then
    MemoLog.Touch.InteractiveGestures := [TInteractiveGesture.Pan, TInteractiveGesture.LongTap];
  if Assigned(LayoutLog) then
    LayoutLog.Visible := False;
  if Assigned(OverlayRegion) then
    OverlayRegion.Visible := False;

  FDeviceCards := TObjectList<TFrameDeviceCard>.Create(False);
  FLogBuffer := TStringList.Create;
  GetAsyncRef;
  CreateInfoBanner;
  CreateMainTabs;
  CreateSyncTabs;
  CreateTaskPanel;
  // 云端面板与本地面板一样在此建成：它的新建按钮（FBtnCloudSync）在面板内部创建，
  // 若只依赖 EnsureCloudSyncPageCreated（由页签切换/顶栏按钮触发）就会出现
  // "按钮的 OnClick 去创建该按钮"的不可达链路（MASTER-006 §1 后果链 5）。
  CreateCloudTaskPanel;
  CreateLocalSyncButton;
  CreateCloudSyncButton;
  CreatePasteRemoteCommandButton;
  CreateStatusBar;
  CreateBackgroundRefreshTimer;

  AppendStartupTrace('FormCreate init-theme');
  TAppTheme.Initialize;
  ConfigureTopBar;
  ApplyTheme;

  AppendStartupTrace('FormCreate apply-default-text');
  ApplyLocalizedText(False);
  LoadDeviceViewMode;
  OnResize := FormResize;
  RelayoutAdaptiveControls;
  {$IFDEF MSWINDOWS}
  EnsureTrayIcon;
  {$ENDIF}

  // 记住用户拖边框选中的窗口尺寸/位置（存 ConfigDB 的 FormStates 表）。
  // 必须在 RelayoutAdaptiveControls 之后：恢复会把 SetBounds 打进来触发一次 OnResize，
  // 而 Constraints 下限正好在那之前设好，能把上一次的极端尺寸夹回可用范围。
  BindFormState(Self, 'MainForm');

  if Assigned(FBtnLocalSync) then
    FBtnLocalSync.OnClick := HandleHeaderLocalSyncClick;
  if Assigned(FBtnCloudSync) then
    FBtnCloudSync.OnClick := HandleHeaderCloudSyncClick;
  if Assigned(FBtnLocalTaskRefresh) then
    FBtnLocalTaskRefresh.OnClick := HandleLocalTaskRefreshClick;
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.OnClick := HandleHeaderPasteRemoteCommandClick;
  if Assigned(BtnWebDrop) then
    BtnWebDrop.OnClick := HandleHeaderCopyLocalIDClick;
  if Assigned(BtnSettings) then
    BtnSettings.OnClick := HandleHeaderSettingsClick;
  if Assigned(FBtnMachineAdd) then
    FBtnMachineAdd.OnClick := HandleMachineAddClick;
  if Assigned(FBtnMachineImport) then
    FBtnMachineImport.OnClick := HandleMachineImportClick;
  if Assigned(FBtnMachineRefresh) then
    FBtnMachineRefresh.OnClick := HandleMachineRefreshClick;
  if Assigned(FBtnRemoteTaskRefresh) then
    FBtnRemoteTaskRefresh.OnClick := HandleRemoteTaskRefreshClick;
  if Assigned(FMainTabs) then
    FMainTabs.OnChange := HandleMainTabsChange;
  if Assigned(FSyncTabs) then
    FSyncTabs.OnChange := HandleSyncTabsChange;
  if Assigned(LblStatusInfo) then
    LblStatusInfo.OnClick := HandleStatusInfoClick;

  AppendStartupTrace('FormCreate cleanup-temp');
  TAtomicWrite.CleanupAppTempFiles;

  AppendStartupTrace('FormCreate placeholder deferred');
  Log(Tr('Main.UI.Loaded', '主界面已加载，后台服务会按需初始化。'), 0);

  AppendStartupTrace('FormCreate startup-placeholders');
  ApplyStartupPlaceholders;
  QueueStartupAutoInitialization;
  AppendStartupTrace('FormCreate end');
  QueueDeferredLanguageInitialization;

  AutoFix.NotifyShellShown;
  if AutoFix.Active then
  begin
    // Scenario registration only. Running the list here would (a) execute the
    // scenarios on the UI thread during FormCreate, before the form is painted,
    // and (b) run them a SECOND time when NotifyShellShown's queued call fires.
    // Run belongs to NotifyShellShown, which queues it to the next idle frame.
    TAutoFixScenarioRunner.RegisterScenario('smoke', procedure begin end);
  end;
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  FIsDestroying := True;
  if Assigned(FBackgroundRefreshTimer) then
  begin
    FBackgroundRefreshTimer.Enabled := False;
    FBackgroundRefreshTimer.OnTimer := nil;
  end;
  DetachAsyncRef;


  // Unsubscribe language change to avoid dangling callback.
  var UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized then
    UB.I18n.UnsubscribeLanguageChange(HandleLanguageChanged);

  FreeAndNil(FAgentSupervisor);
  FreeAndNil(FAgentSnapshotStore);
  FreeAndNil(FStatusPanelForm);
  FreeAndNil(FFlashWaitForm);
  {$IFDEF MSWINDOWS}
  FreeAndNil(FTrayIcon);
  {$ENDIF}
  FreeAndNil(FLocalSyncthingAPI);
  FreeAndNil(FAgentLocalTasks);
  FreeAndNil(FAgentRemoteTasks);
  FreeAndNil(FAgentCloudTasks);
  FreeAndNil(FAgentDevices);
  FreeAndNil(FRecentAgentSyncFiles);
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
  if FShutdownCloseQueued then
    Exit;

  if not FAllowCloseToExit then
  begin
    Action := TCloseAction.caNone;
    MinimizeToTray(True);
    Exit;
  end;

  Action := TCloseAction.caFree;

  FShutdownCloseQueued := True;
  if Assigned(FBackgroundRefreshTimer) then
  begin
    FBackgroundRefreshTimer.Enabled := False;
    FBackgroundRefreshTimer.OnTimer := nil;
  end;
  DismissTransientUI;
  FIsDestroying := True;
  DetachAsyncRef;
end;

procedure TMainForm.FormResize(Sender: TObject);
begin
  if FIsDestroying or FShutdownCloseQueued or FAllowCloseToExit then
    Exit;

  RelayoutAdaptiveControls;

  if WindowState = TWindowState.wsMinimized then
    MinimizeToTray(True);
end;

// 这些控件是绝对定位 + 写死宽度的，Align 帮不上忙：窗口一变宽它们就停在原地留出空白，
// 一变窄就直接越界或被下一个控件盖住。所以每次尺寸变化后按当前宽度重算一次。
// 各面板自身是 Align=Client/Top，宽度会自动跟上，这里只用它们的实时宽度做基准。
procedure TMainForm.RelayoutAdaptiveControls;
var
  Card: TRectangle;
  Child: TControl;
  SelfStatusWidth: Single;
  IntroWidth: Single;
  I, J: Integer;
begin
  // 顶栏左段固定 150(Logo)+340(状态)，右段三个按钮固定 356；窄窗口下状态标签必须先让位。
  SelfStatusWidth := ClientWidth - 550;
  if SelfStatusWidth > 340 then
    SelfStatusWidth := 340
  else if SelfStatusWidth < 160 then
    SelfStatusWidth := 160;
  if Assigned(LblSelfStatus) then
    LblSelfStatus.Width := SelfStatusWidth;

  if Assigned(FTaskPanel) then
  begin
    if Assigned(FBtnLocalSync) then
      FBtnLocalSync.Position.X := FTaskPanel.Width - 14 - FBtnLocalSync.Width;
    if Assigned(FBtnLocalTaskRefresh) and Assigned(FBtnLocalSync) then
      FBtnLocalTaskRefresh.Position.X := FBtnLocalSync.Position.X - 8 - FBtnLocalTaskRefresh.Width;
    if Assigned(FLblTaskSummary) then
      FLblTaskSummary.Width := FTaskPanel.Width - 36;
  end;

  if Assigned(FRemoteTaskPanel) then
  begin
    if Assigned(FBtnRemoteTaskRefresh) then
      FBtnRemoteTaskRefresh.Position.X := FRemoteTaskPanel.Width - 14 - FBtnRemoteTaskRefresh.Width;
    if Assigned(FBtnRemoteTaskWizard) and Assigned(FBtnRemoteTaskRefresh) then
      FBtnRemoteTaskWizard.Position.X := FBtnRemoteTaskRefresh.Position.X - 8 - FBtnRemoteTaskWizard.Width;
    if Assigned(FLblRemoteTaskSummary) then
      FLblRemoteTaskSummary.Width := FRemoteTaskPanel.Width - 36;
  end;

  if Assigned(FCloudTaskPanel) then
  begin
    if Assigned(FBtnCloudSync) then
      FBtnCloudSync.Position.X := FCloudTaskPanel.Width - 14 - FBtnCloudSync.Width;
    if Assigned(FBtnCloudTaskRefresh) and Assigned(FBtnCloudSync) then
      FBtnCloudTaskRefresh.Position.X := FBtnCloudSync.Position.X - 8 - FBtnCloudTaskRefresh.Width;
    if Assigned(FLblCloudTaskSummary) then
      FLblCloudTaskSummary.Width := FCloudTaskPanel.Width - 36;
  end;

  if Assigned(FMachineStatusPanel) and Assigned(FLblMachineStatusSummary) then
    FLblMachineStatusSummary.Width := FMachineStatusPanel.Width - 32;

  if Assigned(LogPanel) and Assigned(BtnExportLog) then
  begin
    BtnExportLog.Position.X := LogPanel.Width - 20 - BtnExportLog.Width;
    if Assigned(BtnClearLog) then
      BtnClearLog.Position.X := BtnExportLog.Position.X - 10 - BtnClearLog.Width;
  end;

  // 引导页卡片建时按当时的页宽生成，窗口变了要连卡片里的标题/正文一起拉宽。
  if Assigned(FFeatureIntroLayout) and Assigned(FTabFeatureIntro) then
  begin
    IntroWidth := FTabFeatureIntro.Width - 24;
    if IntroWidth < 840 then
      IntroWidth := 840;
    FFeatureIntroLayout.Width := IntroWidth;
    for I := 0 to FFeatureIntroLayout.ControlsCount - 1 do
    begin
      if not (FFeatureIntroLayout.Controls[I] is TRectangle) then
        Continue;
      Card := TRectangle(FFeatureIntroLayout.Controls[I]);
      Card.Width := IntroWidth;
      for J := 0 to Card.ControlsCount - 1 do
      begin
        if not (Card.Controls[J] is TLabel) then
          Continue;
        Child := TControl(Card.Controls[J]);
        Child.Width := IntroWidth - 2 * Child.Position.X;
      end;
    end;
  end;
end;

procedure TMainForm.InitializeLanguage;
var
  UB: TDeepBaseManager;
  LangMode: string;
  Lang: string;
  RefreshRuntimeState: Boolean;
begin
  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) or not UB.IsInitialized then
    Exit;

  LangMode := Trim(GetConfig('UI.LanguageMode', 'auto'));
  Lang := Trim(UB.I18n.CurrentLanguage);
  if Lang = '' then
    Lang := Trim(GetConfig('App.Language', ''));
  if Lang = '' then
    Lang := Trim(GetConfig('UI.Language', ''));
  if (Lang = '') and SameText(LangMode, 'auto') then
    Lang := 'zh-CN';
  if Lang = '' then
    Lang := 'zh-CN';

  SetConfig('UI.Language', Lang);
  SetConfig('App.Language', Lang);

  RefreshRuntimeState := not SameText(Trim(UB.I18n.CurrentLanguage), Lang);
  if RefreshRuntimeState then
    UB.I18n.CurrentLanguage := Lang;
  ApplyLocalizedText(False);

  // Subscribe to language changes so the UI refreshes immediately without
  // restart. Unsubscribe first to keep this idempotent.
  UB.I18n.UnsubscribeLanguageChange(HandleLanguageChanged);
  UB.I18n.SubscribeLanguageChange(HandleLanguageChanged);

  if RefreshRuntimeState then
    QueueUIDelayed(120,
      procedure(AMainForm: TMainForm)
      begin
        if not Assigned(AMainForm.FMainTabs) then
          Exit;

        if AMainForm.FMainTabs.ActiveTab = AMainForm.FTabSyncList then
        begin
          if Assigned(AMainForm.FSyncTabs) and
             (AMainForm.FSyncTabs.ActiveTab = AMainForm.FTabRemoteSync) then
            AMainForm.RefreshRemoteTaskList
          else if Assigned(AMainForm.FSyncTabs) and
             (AMainForm.FSyncTabs.ActiveTab = AMainForm.FTabCloudSync) then
            AMainForm.RefreshCloudTaskList
          else
            AMainForm.RefreshLocalTaskList;
        end
        else if AMainForm.FMainTabs.ActiveTab = AMainForm.FTabMachineList then
        begin
          AMainForm.EnsureMachinePageCreated;
          AMainForm.RefreshDeviceCards;
        end;

        AMainForm.UpdateTaskSummary;
        AMainForm.UpdateRemoteTaskSummary;
        AMainForm.UpdateCloudTaskSummary;
        AMainForm.UpdateMachineStatusSummary;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
end;

procedure TMainForm.HandleLanguageChanged(Sender: TObject);
begin
  // Fired by DeepBase i18n when the language changes. Refresh all UI text
  // immediately (no restart needed) and rebuild the tray menu.
  if FIsDestroying then
    Exit;
  ApplyLocalizedText(False);
  {$IFDEF MSWINDOWS}
  if Assigned(FTrayIcon) then
    FTrayIcon.RefreshTrayMenu;
  {$ENDIF}
end;

procedure TMainForm.QueueDeferredLanguageInitialization;
var
  AsyncRef: IMainFormAsyncRef;
begin
  AsyncRef := GetAsyncRef;
  AsyncRef.QueueDelayed(1800,
    procedure(AMainForm: TMainForm)
    begin
      AppendStartupTrace('Deferred init-language begin');
      AMainForm.InitializeLanguage;
      AppendStartupTrace('Deferred init-language end');
    end);
end;

procedure TMainForm.ApplyStartupPlaceholders;
begin
  if Assigned(FTaskListBox) then
  begin
    ClearTaskList;
    AddTaskListPlaceholder(Tr('Main.UI.TaskListLoading', '正在加载本机同步任务...'));
  end;

  if Assigned(FRemoteTaskListBox) then
  begin
    ClearRemoteTaskList;
    AddRemoteTaskListPlaceholder(Tr('Main.UI.RemoteTaskListLoading',
      '正在加载远程同步任务...'));
  end;

  if Assigned(FCloudTaskListBox) then
  begin
    ClearCloudTaskList;
    AddCloudTaskListPlaceholder(Tr('Main.UI.CloudTaskListLoading',
      '正在加载网盘同步任务...'));
  end;

  if Assigned(FLblTaskSummary) then
    FLblTaskSummary.Text := Tr('Main.UI.TaskSummaryPending',
      '正在等待本机同步服务就绪...');

  if Assigned(FLblRemoteTaskSummary) then
    FLblRemoteTaskSummary.Text := Tr('Main.UI.RemoteTaskSummaryPending',
      '正在等待远程同步任务...');

  if Assigned(FLblCloudTaskSummary) then
    FLblCloudTaskSummary.Text := Tr('Main.UI.CloudTaskSummaryPending',
      '正在等待网盘同步任务...');

  if Assigned(LblStatusInfo) then
    LblStatusInfo.Text := Tr('Main.UI.AutoInitStarting',
      'Initializing background services automatically...');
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
  FMainTabs.Touch.InteractiveGestures := [];

  FTabSyncList := TTabItem.Create(Self);
  FTabSyncList.Parent := FMainTabs;
  FTabSyncList.Stored := False;
  FTabSyncList.Text := Tr('Main.UI.TabSyncList', '同步列表');

  FTabMachineList := TTabItem.Create(Self);
  FTabMachineList.Parent := FMainTabs;
  FTabMachineList.Stored := False;
  FTabMachineList.Text := Tr('Main.UI.TabMachineList', '机器列表');

  FTabLogWindow := TTabItem.Create(Self);
  FTabLogWindow.Parent := FMainTabs;
  FTabLogWindow.Stored := False;
  FTabLogWindow.Text := Tr('Main.UI.TabLogWindow', '日志窗口');

  FTabFeatureIntro := TTabItem.Create(Self);
  FTabFeatureIntro.Parent := FMainTabs;
  FTabFeatureIntro.Stored := False;
  FTabFeatureIntro.Text := Tr('Main.UI.TabFeatureIntro', '功能介绍');

  if Assigned(FMainTabs) and Assigned(FTabSyncList) then
    FMainTabs.ActiveTab := FTabSyncList;

  if Assigned(OverlayRegion) then
    OverlayRegion.BringToFront;
  if Assigned(LayoutTopBar) then
    LayoutTopBar.BringToFront;
end;

class function TMainForm.BuildSyncTabs(AOwner: TComponent; AParent: TFmxObject;
  out ALocalTab, ARemoteTab, ACloudTab: TTabItem): TTabControl;
begin
  Result := TTabControl.Create(AOwner);
  Result.Parent := AParent;
  Result.Align := TAlignLayout.Client;
  Result.Stored := False;
  Result.TabPosition := TTabPosition.Bottom;
  Result.Touch.InteractiveGestures := [];

  ALocalTab := TTabItem.Create(AOwner);
  ALocalTab.Parent := Result;
  ALocalTab.Stored := False;
  ALocalTab.Text := Tr('Main.UI.TabLocalSyncTasks', '局域网同步任务');

  ARemoteTab := TTabItem.Create(AOwner);
  ARemoteTab.Parent := Result;
  ARemoteTab.Stored := False;
  ARemoteTab.Text := Tr('Main.UI.TabRemoteSyncTasks', '远程同步任务');

  // 网盘页签：MASTER-005 曾整块漏掉创建（13 处引用、0 处创建），
  // 导致云端 UI 全程不可达而门禁全绿。三个页签必须在此成对建成。
  ACloudTab := TTabItem.Create(AOwner);
  ACloudTab.Parent := Result;
  ACloudTab.Stored := False;
  ACloudTab.Text := Tr('Main.UI.TabCloudSyncTasks', '网盘同步任务');

  Result.ActiveTab := ALocalTab;
end;

procedure TMainForm.CreateSyncTabs;
begin
  if Assigned(FSyncTabs) or not Assigned(FTabSyncList) then
    Exit;

  FSyncTabs := BuildSyncTabs(Self, FTabSyncList,
    FTabLocalSync, FTabRemoteSync, FTabCloudSync);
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
  Result.Touch.InteractiveGestures := [TInteractiveGesture.Pan, TInteractiveGesture.LongTap];
  ApplyLogMemoTheme(Result, TAppTheme.TextLog);
end;

function TMainForm.CreateLogTabSurface(ATab: TTabItem): TRectangle;
begin
  Result := TRectangle.Create(Self);
  Result.Parent := ATab;
  Result.Align := TAlignLayout.Client;
  Result.Stored := False;
  Result.Stroke.Kind := TBrushKind.None;
  Result.XRadius := 0;
  Result.YRadius := 0;
end;

procedure TMainForm.CreateLogTabs;
begin
  if Assigned(FLogTabs) or not Assigned(LogRect) then
    Exit;

  FLogTabs := TTabControl.Create(Self);
  FLogTabs.Parent := LogRect;
  FLogTabs.Align := TAlignLayout.Client;
  FLogTabs.Stored := False;
  FLogTabs.Touch.InteractiveGestures := [];

  FTabLogAll := TTabItem.Create(Self);
  FTabLogAll.Parent := FLogTabs;
  FTabLogAll.Stored := False;
  FTabLogAll.Text := Tr('Main.UI.LogTabAll', '全部');

  FTabLogSync := TTabItem.Create(Self);
  FTabLogSync.Parent := FLogTabs;
  FTabLogSync.Stored := False;
  FTabLogSync.Text := Tr('Main.UI.LogTabSync', '同步');

  FTabLogMachine := TTabItem.Create(Self);
  FTabLogMachine.Parent := FLogTabs;
  FTabLogMachine.Stored := False;
  FTabLogMachine.Text := Tr('Main.UI.LogTabMachine', '机器');


  FTabLogError := TTabItem.Create(Self);
  FTabLogError.Parent := FLogTabs;
  FTabLogError.Stored := False;
  FTabLogError.Text := Tr('Main.UI.LogTabError', '错误');

  FLogTabAllSurface := CreateLogTabSurface(FTabLogAll);
  FLogTabSyncSurface := CreateLogTabSurface(FTabLogSync);
  FLogTabMachineSurface := CreateLogTabSurface(FTabLogMachine);
  FLogTabErrorSurface := CreateLogTabSurface(FTabLogError);

  if Assigned(MemoLog) then
  begin
    MemoLog.Parent := FLogTabAllSurface;
    MemoLog.Align := TAlignLayout.Client;
    MemoLog.Margins.Left := 10;
    MemoLog.Margins.Top := 10;
    MemoLog.Margins.Right := 10;
    MemoLog.Margins.Bottom := 10;
    MemoLog.Stored := False;
  end;

  FMemoLogSync := CreateLogMemo(FLogTabSyncSurface);
  FMemoLogMachine := CreateLogMemo(FLogTabMachineSurface);
  FMemoLogError := CreateLogMemo(FLogTabErrorSurface);
  FLogTabs.ActiveTab := FTabLogAll;
  ApplyTheme;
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
  FBtnMachineImport.Name := 'BtnMachineImport';
  FBtnMachineImport.Text := Tr('Main.UI.ImportRemoteSync', '导入远程同步');
  FBtnMachineImport.Hint := Tr('Main.UI.ImportRemoteSyncHint',
    '从剪贴板导入远程同步邀请');
  FBtnMachineImport.ShowHint := True;
  FBtnMachineImport.OnClick := HandleMachineImportClick;

  FBtnMachineAdd := TButton.Create(Self);
  FBtnMachineAdd.Parent := FMachineActionBar;
  FBtnMachineAdd.Align := TAlignLayout.Right;
  FBtnMachineAdd.Margins.Left := 8;
  FBtnMachineAdd.Width := 124;
  FBtnMachineAdd.Height := 34;
  FBtnMachineAdd.Stored := False;
  FBtnMachineAdd.Name := 'BtnMachineAdd';
  FBtnMachineAdd.Text := Tr('Main.UI.AddMachine', '添加机器');
  FBtnMachineAdd.Hint := Tr('Main.UI.AddMachineHint',
    '在机器列表中添加或管理另一台电脑');
  FBtnMachineAdd.ShowHint := True;
  FBtnMachineAdd.OnClick := HandleMachineAddClick;

  FBtnMachineRefresh := TButton.Create(Self);
  FBtnMachineRefresh.Parent := FMachineActionBar;
  FBtnMachineRefresh.Align := TAlignLayout.Right;
  FBtnMachineRefresh.Margins.Left := 8;
  FBtnMachineRefresh.Width := 132;
  FBtnMachineRefresh.Height := 34;
  FBtnMachineRefresh.Stored := False;
  FBtnMachineRefresh.Name := 'BtnMachineRefresh';
  FBtnMachineRefresh.Text := Tr('Main.UI.RefreshMachineList', '刷新机器列表');
  FBtnMachineRefresh.Hint := Tr('Main.UI.RefreshDevicesHint',
    '重新连接设备服务并刷新设备列表');
  FBtnMachineRefresh.ShowHint := True;
  FBtnMachineRefresh.OnClick := HandleMachineRefreshClick;

  CreateMachineStatusPanel;
  if Assigned(FLblMachineStatusTitle) then
    FLblMachineStatusTitle.Text := Tr('Main.UI.LocalMachineStatusTitle', '本机 Syncthing 状态');

  if Assigned(ScrollBoxDeviceFlow) then
  begin
    ScrollBoxDeviceFlow.Parent := FMachinePageLayout;
    ScrollBoxDeviceFlow.Align := TAlignLayout.Client;
    ScrollBoxDeviceFlow.Margins.Top := 8;
    ScrollBoxDeviceFlow.Visible := True;
  end;

  ApplyTheme;
  UpdateMachineStatusSummary;
end;

procedure TMainForm.CreateFeatureIntroPage;
begin
  if Assigned(FFeatureIntroScroll) or not Assigned(FTabFeatureIntro) then
    Exit;

  FFeatureIntroScroll := TVertScrollBox.Create(Self);
  FFeatureIntroScroll.Parent := FTabFeatureIntro;
  FFeatureIntroScroll.Align := TAlignLayout.Client;
  FFeatureIntroScroll.Stored := False;
  FFeatureIntroScroll.ShowScrollBars := True;
  FFeatureIntroScroll.Touch.InteractiveGestures := [];

  FFeatureIntroLayout := TLayout.Create(Self);
  FFeatureIntroLayout.Parent := FFeatureIntroScroll;
  FFeatureIntroLayout.Align := TAlignLayout.Top;
  FFeatureIntroLayout.Stored := False;
  FFeatureIntroLayout.Height := 32;

  PopulateFeatureIntroPage;
end;

procedure TMainForm.CreateStatusBar;
begin
  if Assigned(StatusBar) or not Assigned(LayoutRoot) then
    Exit;

  StatusBar := TLayout.Create(Self);
  StatusBar.Parent := LayoutRoot;
  StatusBar.Align := TAlignLayout.Bottom;
  StatusBar.Height := 24;
  StatusBar.Stored := False;
  StatusBar.Margins.Left := 20;
  StatusBar.Margins.Right := 20;
  StatusBar.Margins.Bottom := 8;

  LblStatusInfo := TLabel.Create(Self);
  LblStatusInfo.Parent := StatusBar;
  LblStatusInfo.Align := TAlignLayout.Client;
  LblStatusInfo.Stored := False;
  LblStatusInfo.StyledSettings := [];
  LblStatusInfo.HitTest := True;
  LblStatusInfo.Text := Tr('Main.UI.StatusPending',
    '总任务 0 | 运行 0 | 暂停 0 | 在线设备 0 | 服务待初始化');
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

procedure TMainForm.EnsureMachinePageCreated;
begin
  if not Assigned(FMachineActionBar) then
    CreateMachineActionBar;
  if not Assigned(FDeviceListBox) then
    CreateDeviceListBox;
  if Assigned(ScrollBoxDeviceFlow) and (ScrollBoxDeviceFlow.Parent <> FMachinePageLayout) then
  begin
    ScrollBoxDeviceFlow.Parent := FMachinePageLayout;
    ScrollBoxDeviceFlow.Align := TAlignLayout.Client;
    ScrollBoxDeviceFlow.Margins.Top := 8;
    ScrollBoxDeviceFlow.Visible := True;
  end;
  ApplyDeviceViewMode;
  RelayoutAdaptiveControls;
end;

procedure TMainForm.EnsureRemoteSyncPageCreated;
begin
  if not Assigned(FRemoteTaskPanel) then
  begin
    CreateRemoteTaskPanel;
    ConfigureTopBar;
    ApplyTheme;
    ApplyLocalizedText;
    RelayoutAdaptiveControls;
  end;
end;

procedure TMainForm.EnsureCloudSyncPageCreated;
begin
  if not Assigned(FCloudTaskPanel) then
  begin
    CreateCloudTaskPanel;
    ConfigureTopBar;
    ApplyTheme;
    ApplyLocalizedText;
    RelayoutAdaptiveControls;
  end;
end;

procedure TMainForm.EnsureLogPageCreated;
begin
  if not Assigned(FLogTabs) then
  begin
    if Assigned(LayoutLog) and Assigned(FTabLogWindow) then
    begin
      LayoutLog.Parent := FTabLogWindow;
      LayoutLog.Align := TAlignLayout.Client;
      LayoutLog.Margins.Left := 0;
      LayoutLog.Margins.Top := 0;
      LayoutLog.Margins.Right := 0;
      LayoutLog.Margins.Bottom := 0;
      LayoutLog.Visible := True;
    end;
    CreateLogTabs;
    ApplyTheme;
    RelayoutAdaptiveControls;
  end;
end;

procedure TMainForm.EnsureFeatureIntroPageCreated;
begin
  if not Assigned(FFeatureIntroScroll) then
    CreateFeatureIntroPage;
  RelayoutAdaptiveControls;
end;

procedure TMainForm.PopulateFeatureIntroPage;
var
  TopPos: Single;

  procedure ClearIntroContent;
  begin
    while Assigned(FFeatureIntroLayout) and (FFeatureIntroLayout.ControlsCount > 0) do
      FFeatureIntroLayout.Controls[0].Free;
  end;

  procedure AddHero;
  var
    Card: TRectangle;
    TitleLabel: TLabel;
    BodyLabel: TLabel;
  begin
    Card := TRectangle.Create(Self);
    Card.Parent := FFeatureIntroLayout;
    Card.Position.X := 0;
    Card.Position.Y := TopPos;
    Card.Width := FFeatureIntroLayout.Width;
    Card.Height := 152;
    Card.Stored := False;
    Card.Fill.Color := TAppTheme.BgCard;
    Card.Stroke.Color := TAppTheme.Border;
    Card.XRadius := 14;
    Card.YRadius := 14;

    TitleLabel := TLabel.Create(Self);
    TitleLabel.Parent := Card;
    TitleLabel.Position.X := 18;
    TitleLabel.Position.Y := 18;
    TitleLabel.Width := Card.Width - 36;
    TitleLabel.Height := 30;
    TitleLabel.Stored := False;
    TitleLabel.StyledSettings := [];
    TitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
    TitleLabel.TextSettings.Font.Size := 20;
    TitleLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
    TitleLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
    TitleLabel.WordWrap := True;
    TitleLabel.Text := Tr('Main.UI.FeatureIntroHeroTitle',
      '一套界面，打通局域网同步、远程同步、快传、链式代理和分享屏幕');
    TitleLabel.HitTest := False;

    BodyLabel := TLabel.Create(Self);
    BodyLabel.Parent := Card;
    BodyLabel.Position.X := 18;
    BodyLabel.Position.Y := 58;
    BodyLabel.Width := Card.Width - 36;
    BodyLabel.Height := 72;
    BodyLabel.Stored := False;
    BodyLabel.StyledSettings := [];
    BodyLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
    BodyLabel.TextSettings.Font.Size := 12;
    BodyLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
    BodyLabel.WordWrap := True;
    BodyLabel.Text := Tr('Main.UI.FeatureIntroHeroBody',
      '全能同步把本机文件夹同步、多机器协作、代理机/消费机链式代理、快传与分享屏幕放进同一套工作流里。用户不需要在多个工具之间切换，就能看清当前设备、任务和链路是否在线。');
    BodyLabel.HitTest := False;

    TopPos := TopPos + Card.Height + 14;
  end;

  procedure AddCard(const ATitleKey, ATitleDefault, ABodyKey, ABodyDefault: string;
    const AAccentColor: TAlphaColor);
  var
    Card: TRectangle;
    Accent: TRectangle;
    TitleLabel: TLabel;
    BodyLabel: TLabel;
  begin
    Card := TRectangle.Create(Self);
    Card.Parent := FFeatureIntroLayout;
    Card.Position.X := 0;
    Card.Position.Y := TopPos;
    Card.Width := FFeatureIntroLayout.Width;
    Card.Height := 112;
    Card.Stored := False;
    Card.Fill.Color := TAppTheme.BgCard;
    Card.Stroke.Color := TAppTheme.Border;
    Card.XRadius := 12;
    Card.YRadius := 12;

    Accent := TRectangle.Create(Self);
    Accent.Parent := Card;
    Accent.Position.X := 0;
    Accent.Position.Y := 0;
    Accent.Width := 6;
    Accent.Height := Card.Height;
    Accent.Stored := False;
    Accent.Fill.Color := AAccentColor;
    Accent.Stroke.Kind := TBrushKind.None;
    Accent.XRadius := 12;
    Accent.YRadius := 12;

    TitleLabel := TLabel.Create(Self);
    TitleLabel.Parent := Card;
    TitleLabel.Position.X := 20;
    TitleLabel.Position.Y := 14;
    TitleLabel.Width := Card.Width - 40;
    TitleLabel.Height := 22;
    TitleLabel.Stored := False;
    TitleLabel.StyledSettings := [];
    TitleLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
    TitleLabel.TextSettings.Font.Size := 14;
    TitleLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
    TitleLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
    TitleLabel.Text := Tr(ATitleKey, ATitleDefault);
    TitleLabel.HitTest := False;

    BodyLabel := TLabel.Create(Self);
    BodyLabel.Parent := Card;
    BodyLabel.Position.X := 20;
    BodyLabel.Position.Y := 42;
    BodyLabel.Width := Card.Width - 40;
    BodyLabel.Height := 54;
    BodyLabel.Stored := False;
    BodyLabel.StyledSettings := [];
    BodyLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
    BodyLabel.TextSettings.Font.Size := 11;
    BodyLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
    BodyLabel.WordWrap := True;
    BodyLabel.Text := Tr(ABodyKey, ABodyDefault);
    BodyLabel.HitTest := False;

    TopPos := TopPos + Card.Height + 12;
  end;

begin
  if not Assigned(FFeatureIntroLayout) or not Assigned(FTabFeatureIntro) then
    Exit;

  FFeatureIntroLayout.Width := FTabFeatureIntro.Width - 24;
  if FFeatureIntroLayout.Width < 840 then
    FFeatureIntroLayout.Width := 840;
  ClearIntroContent;
  TopPos := 0;

  AddHero;
  AddCard('Main.UI.FeatureIntroSyncTitle', '同步列表一眼看清',
    'Main.UI.FeatureIntroSyncBody',
    '同步列表拆分为局域网同步任务和远程同步任务。每个任务行直接展示状态、最近同步时间和常用操作，便于判断它到底是在运行、首次扫描，还是需要处理。',
    $FF0EA5E9);
  AddCard('Main.UI.FeatureIntroMachinesTitle', '机器列表就是远程能力入口',
    'Main.UI.FeatureIntroMachinesBody',
    '机器列表集中展示在线状态、本机 Syncthing 服务状态、添加机器、导入远程同步和复制设备 ID，用户不再需要猜“其它电脑”按钮到底属于哪里。',
    $FF10B981);
  AddCard('Main.UI.FeatureIntroProxyTitle', '代理机/消费机链式代理',
    'Main.UI.FeatureIntroProxyBody',
    '一台机器可作为代理机输出海外代理，另一台消费机按规则把目标流量转给它。链式代理状态直接显示在主界面顶部，便于确认是否真正可用。',
    $FFF59E0B);
  AddCard('Main.UI.FeatureIntroFastTitle', '快传与分享屏幕不打断协作',
    'Main.UI.FeatureIntroFastBody',
    '不需要建同步任务时，可直接做临时快传；需要协作时，可把本机屏幕分享给指定机器。两个能力都围绕“机器”工作流展开，不再各自为战。',
    $FF8B5CF6);
  AddCard('Main.UI.FeatureIntroLogTitle', '日志按场景分类，排障更快',
    'Main.UI.FeatureIntroLogBody',
    '日志窗口分为全部、同步、机器、屏幕共享和错误。用户可以直接定位是哪条链路出问题，而不是在一大段混合日志里盲找。',
    $FFEF4444);

  FFeatureIntroLayout.Height := TopPos + 8;
end;

procedure TMainForm.InitializeAgentSupervisor;
begin
  if Assigned(FAgentSupervisor) then
    Exit;
  FAgentSupervisor := TOmniAgentSupervisor.Create;
end;

procedure TMainForm.InitializeAgentSnapshotStore;
begin
  if Assigned(FAgentSnapshotStore) then
    Exit;
  FAgentSnapshotStore := TAgentSnapshotStore.Create(GetDataRootPath);
end;

procedure TMainForm.InitializeLocalSyncthingAPI;
begin
  if Assigned(FLocalSyncthingAPI) then
    Exit;

  FLocalSyncthingAPI := TSyncthingAPI.Create;
  FLocalSyncthingAPI.AutoStartEventListener := False;
end;

procedure TMainForm.CreateBackgroundRefreshTimer;
begin
  if Assigned(FBackgroundRefreshTimer) then
    Exit;

  FBackgroundRefreshTimer := TTimer.Create(Self);
  FBackgroundRefreshTimer.Enabled := False;
  FBackgroundRefreshTimer.Interval := 5000;
  FBackgroundRefreshTimer.OnTimer := HandleBackgroundRefreshTimer;
end;

procedure TMainForm.DetachAsyncRef;
var
  AsyncRef: IMainFormAsyncRef;
begin
  AsyncRef := FAsyncRef;
  FAsyncRef := nil;
  if Assigned(AsyncRef) then
    AsyncRef.Detach;
end;

function TMainForm.GetAsyncRef: IMainFormAsyncRef;
begin
  Result := FAsyncRef;
  if not Assigned(Result) then
  begin
    Result := TMainFormAsyncRef.Create(Self);
    FAsyncRef := Result;
  end;
end;

procedure TMainForm.QueueUI(const AProc: TMainFormSafeProc);
begin
  GetAsyncRef.Queue(AProc);
end;

procedure TMainForm.QueueUIDelayed(ADelayMs: Cardinal;
  const AProc: TMainFormSafeProc);
begin
  GetAsyncRef.QueueDelayed(ADelayMs, AProc);
end;

function TMainForm.EnsureLocalSyncthingAPIReady(const AWarmupViaAgent,
  ALogFailures: Boolean): Boolean;
begin
  Result := False;
  try
    InitializeLocalSyncthingAPI;
    if not Assigned(FLocalSyncthingAPI) then
      Exit(False);

    if FLocalSyncthingAPI.Connected and FLocalSyncthingAPI.IsRunning then
      Exit(True);

    if AWarmupViaAgent and CanUseAgentService and Assigned(FAgentSupervisor) then
      FAgentSupervisor.TryWarmupSyncthing;

    if FLocalSyncthingAPI.Connected then
      FLocalSyncthingAPI.Disconnect;

    FLocalSyncthingAPI.LoadApiKey;
    Result := FLocalSyncthingAPI.Connect;
    if not Result and ALogFailures then
      LogThrottled(FLastAgentStatusError, FLastAgentStatusErrorTick,
        TrFmt('Main.UI.ServiceStatusReadFailedFmt',
        'Failed to load device service status: %s',
        [FLocalSyncthingAPI.LastError]), 1, AGENT_UI_ERROR_COOLDOWN_MS);
  except
    on E: Exception do
    begin
      Result := False;
      if ALogFailures then
        LogThrottled(FLastAgentStatusError, FLastAgentStatusErrorTick,
          TrFmt('Main.UI.ServiceStatusReadFailedFmt',
          'Failed to load device service status: %s', [E.Message]), 1,
          AGENT_UI_ERROR_COOLDOWN_MS);
    end;
  end;
end;

function TMainForm.GetLocalSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
begin
  Result := nil;
  if not EnsureLocalSyncthingAPIReady(CanUseAgentService, False) then
    Exit;

  try
    Result := CloneDeviceListForUI(FLocalSyncthingAPI.GetDevices);
  except
    on E: Exception do
    begin
      Result.Free;
      Result := nil;
      LogThrottled(FLastAgentDeviceError, FLastAgentDeviceErrorTick,
        TrFmt('Main.UI.DeviceListReadFailedFmt',
        'Failed to load device list: %s', [E.Message]), 2,
        AGENT_UI_ERROR_COOLDOWN_MS);
    end;
  end;
end;

function TMainForm.TryAddLocalSyncthingDevice(const ADevice: TSTDevice): Boolean;
begin
  Result := Assigned(ADevice) and EnsureLocalSyncthingAPIReady(CanUseAgentService, False);
  if not Result then
    Exit(False);

  try
    Result := FLocalSyncthingAPI.AddDevice(ADevice);
    if Result then
      FLocalSyncthingAPI.GetDevices;
  except
    Result := False;
  end;
end;

function TMainForm.TryRemoveLocalSyncthingDevice(const ADeviceID: string): Boolean;
begin
  Result := (Trim(ADeviceID) <> '') and
    EnsureLocalSyncthingAPIReady(CanUseAgentService, False);
  if not Result then
    Exit(False);

  try
    Result := FLocalSyncthingAPI.RemoveDevice(ADeviceID);
    if Result then
      FLocalSyncthingAPI.GetDevices;
  except
    Result := False;
  end;
end;

function TMainForm.TryLoadLocalTasksFromDatabaseSnapshot: Boolean;
var
  DatabasePath: string;
  SnapshotPath: string;
  Conn: TFDConnection;
  Q: TFDQuery;
  Task: TOmniTask;
  LocalData: TLocalTaskData;
  PayloadText: string;
  Root: TJSONObject;
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
  Tasks: TObjectList<TOmniTask>;
  UpdatedAtText: string;
  UpdatedAt: TDateTime;
  StatusText: string;
  LastSyncText: string;

  // 裸 TFDConnection + TFDQuery 读取，与下方 deepsync.db 回退路径同构。
  // 不能走 TAgentSnapshotStore/DoQry：那条路径会翻开 DeepBase 的进程级
  // 预编译语句池和 DirectSQL 全局开关，而本函数在主线程被同步调用，
  // 会与后台刷新线程及 uSyncDatabase 的写连接竞争，实测引发 Runtime error 216。
  function OpenSnapshotQuery(const ASQL: string): Boolean;
  begin
    Result := False;
    Conn := TFDConnection.Create(nil);
    Q := TFDQuery.Create(nil);
    Conn.DriverName := 'SQLite';
    Conn.Params.Values['Database'] := SnapshotPath;
    Conn.Params.Values['LockingMode'] := 'Normal';
    Conn.Params.Values['JournalMode'] := 'WAL';
    Conn.Params.Values['Synchronous'] := 'Normal';
    Conn.Params.Values['BusyTimeout'] := '5000';
    Conn.Params.Values['OpenMode'] := 'ReadOnly';
    Conn.LoginPrompt := False;
    Conn.Connected := True;
    Q.Connection := Conn;
    Q.SQL.Text := ASQL;
    Q.Open;
    Result := True;
  end;

begin
  Result := False;

  // 首选 Agent 快照库：任务状态由 Agent 实时写入（running/paused/...）。
  // deepsync.db 只是持久层，没有运行状态，从那里读会把运行中的任务误标为
  // 空闲，用户随后的"启动"就会与 Agent 实际状态冲突而失败。
  // 心跳过期说明 Agent 已不在线，此时任务必然都未运行，直接走 deepsync.db。
  SnapshotPath := System.IOUtils.TPath.Combine(GetDataRootPath, 'agent_snapshot.db');
  if TFile.Exists(SnapshotPath) then
  try
    Conn := nil;
    Q := nil;
    try
      if OpenSnapshotQuery(
        'SELECT updated_at_utc, payload_json FROM agent_snapshots ' +
        'WHERE kind = ''heartbeat''') and (not Q.IsEmpty) then
      try
        UpdatedAtText := Trim(Q.FieldByName('updated_at_utc').AsString);
        if (UpdatedAtText <> '') and
           TryISO8601ToDate(UpdatedAtText, UpdatedAt, True) and
           (MilliSecondsBetween(Now, UpdatedAt) <=
             AGENT_SNAPSHOT_HEARTBEAT_MAX_AGE_MS) then
        begin
          Q.Close;
          Q.SQL.Text :=
            'SELECT payload_json FROM agent_snapshots WHERE kind = ''local_tasks''';
          Q.Open;
          if not Q.IsEmpty then
          begin
            PayloadText := Trim(Q.FieldByName('payload_json').AsString);
            if PayloadText <> '' then
            begin
              Root := TJSONObject.ParseJSONValue(PayloadText) as TJSONObject;
              if Assigned(Root) then
              try
                Items := Root.GetValue<TJSONArray>('items');
                if Assigned(Items) then
                begin
                  Tasks := TObjectList<TOmniTask>.Create(True);
                  try
                    for I := 0 to Items.Count - 1 do
                    begin
                      Item := Items.Items[I] as TJSONObject;
                      if not Assigned(Item) then
                        Continue;
                      Task := TOmniTask.Create;
                      Task.ID := TOmniIPC.GetString(Item, 'id', '');
                      Task.TaskType := ottLocal;
                      Task.Name := TOmniIPC.GetString(Item, 'name', '');
                      Task.SourcePath := TOmniIPC.GetString(Item, 'sourcePath', '');
                      Task.TargetPath := TOmniIPC.GetString(Item, 'targetPath', '');
                      Task.Enabled := Item.GetValue<Boolean>('enabled', True);
                      StatusText := AnsiLowerCase(TOmniIPC.GetString(Item, 'status', 'idle'));
                      if StatusText = 'running' then
                        Task.Status := otsRunning
                      else if StatusText = 'paused' then
                        Task.Status := otsPaused
                      else if StatusText = 'error' then
                        Task.Status := otsError
                      else if StatusText = 'complete' then
                        Task.Status := otsComplete
                      else
                        Task.Status := otsIdle;
                      Task.Progress := Item.GetValue<Single>('progress', 0);
                      Task.CurrentFile := TOmniIPC.GetString(Item, 'currentFile', '');
                      // runtimePhase 决定"正在建立监听/首次扫描"等真实工作状态文案；
                      // 不解析时恒为 otrpNone，启动头几百毫秒会把运行中的实时任务
                      // 显示成"待机"（D8）。字符串契约由 Agent 侧单点定义。
                      Task.RuntimePhase := TAgentSnapshotStore.ParseRuntimePhase(
                        TOmniIPC.GetString(Item, 'runtimePhase', 'none'));
                      LastSyncText := Trim(TOmniIPC.GetString(Item, 'lastSyncIso', ''));
                      if LastSyncText <> '' then
                      try
                        Task.LastSync := ISO8601ToDate(LastSyncText, True);
                      except
                        // 时间戳格式异常时保留 0：UI 显示"尚未同步"比显示错误时间更好
                        Task.LastSync := 0;
                      end;
                      LocalData := Default(TLocalTaskData);
                      LocalData.TaskName := Task.Name;
                      LocalData.SourcePath := Task.SourcePath;
                      LocalData.TargetPath := Task.TargetPath;
                      LocalData.SyncMode := Item.GetValue<Integer>('syncMode', 0);
                      LocalData.SyncDirection := Item.GetValue<Integer>('syncDirection', 0);
                      LocalData.FileCategory := Item.GetValue<Integer>('fileCategory', 0);
                      LocalData.Enabled := Task.Enabled;
                      LocalData.FilterRules := TOmniIPC.GetString(Item, 'filterRules', '');
                      LocalData.UseDefaultExcludes :=
                        Item.GetValue<Boolean>('useDefaultExcludes', True);
                      Task.LocalTaskData := LocalData;
                      Tasks.Add(Task);
                    end;
                    // ReplaceAgentTaskSnapshot 会接管并释放 ASource（见其 finally
                    // 里的 ASource.Free）。这里必须把本地引用置空，否则下方 finally
                    // 的 Tasks.Free 就是二次释放 —— 实测即启动路径上的
                    // "Invalid pointer operation"（每次快照加载成功都会触发一次）。
                    ReplaceAgentTaskSnapshot(FAgentLocalTasks, Tasks);
                    Tasks := nil;
                    FAgentLocalTasksTick := GetUITickCount;
                    FAgentLocalTasksUpdatedAt := 0;
                    Exit(True);
                  finally
                    Tasks.Free;
                  end;
                end;
              finally
                Root.Free;
              end;
            end;
          end;
        end;
      finally
      end;
    finally
      Q.Free;
      Conn.Free;
    end;
  except
    // 快照库损坏/被锁时回退到 deepsync.db 只读加载
    on E: Exception do
      AppendStartupTrace('Agent snapshot fallback failed: ' + E.Message);
  end;

  // 回退：Agent 从未写过快照（如首次启动前），从 deepsync.db 只读加载；
  // 此时任务均为未运行状态，otsIdle 是真实状态而非猜测
  DatabasePath := System.IOUtils.TPath.Combine(GetDataRootPath, 'deepsync.db');
  if not TFile.Exists(DatabasePath) then
    Exit(False);

  Conn := TFDConnection.Create(nil);
  Q := TFDQuery.Create(nil);
  try
    try
      Conn.DriverName := 'SQLite';
      Conn.Params.Values['Database'] := DatabasePath;
      // FireDAC defaults: Exclusive locking, Delete journal, no busy timeout.
      // Override so this read-only snapshot coexists with the Agent's
      // write connection (both must use Normal locking + WAL).
      Conn.Params.Values['LockingMode'] := 'Normal';
      Conn.Params.Values['JournalMode'] := 'WAL';
      Conn.Params.Values['Synchronous'] := 'Normal';
      Conn.Params.Values['BusyTimeout'] := '10000';
      Conn.Params.Values['OpenMode'] := 'ReadOnly';
      Conn.LoginPrompt := False;
      Conn.Connected := True;

      Q.Connection := Conn;
      Q.SQL.Text :=
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, created_at, updated_at ' +
        'FROM sync_tasks ORDER BY name';
      Q.Open;

      if not Assigned(FAgentLocalTasks) then
        FAgentLocalTasks := TObjectList<TOmniTask>.Create(True)
      else
        FAgentLocalTasks.Clear;

      while not Q.Eof do
      begin
        Task := TOmniTask.Create;
        Task.ID := IntToStr(Q.FieldByName('id').AsInteger);
        Task.TaskType := ottLocal;
        Task.Name := Q.FieldByName('name').AsString;
        Task.SourcePath := Q.FieldByName('source_path').AsString;
        Task.TargetPath := Q.FieldByName('target_path').AsString;
        Task.Enabled := Q.FieldByName('is_enabled').AsBoolean;
        Task.AutoResume := Q.FieldByName('auto_resume').AsBoolean;
        Task.Status := otsIdle;
        LocalData := Default(TLocalTaskData);
        LocalData.TaskName := Task.Name;
        LocalData.SourcePath := Task.SourcePath;
        LocalData.TargetPath := Task.TargetPath;
        LocalData.SyncMode := Q.FieldByName('sync_mode').AsInteger;
        LocalData.SyncDirection := Q.FieldByName('sync_direction').AsInteger;
        LocalData.FileCategory := Q.FieldByName('file_type').AsInteger;
        LocalData.Enabled := Task.Enabled;
        LocalData.FilterRules := Q.FieldByName('filter_rules').AsString;
        LocalData.UseDefaultExcludes := Q.FieldByName('use_default_excludes').AsBoolean;
        Task.LocalTaskData := LocalData;
        FAgentLocalTasks.Add(Task);
        Q.Next;
      end;

      FAgentLocalTasksTick := GetUITickCount;
      FAgentLocalTasksUpdatedAt := 0;
      Result := True;
    except
      on E: Exception do
        AppendStartupTrace('Local DB fallback failed: ' + E.Message);
    end;
  finally
    Q.Free;
    Conn.Free;
  end;
end;

procedure TMainForm.ClearAgentSnapshots;
begin
  if Assigned(FAgentLocalTasks) then
    FAgentLocalTasks.Clear;
  if Assigned(FAgentRemoteTasks) then
    FAgentRemoteTasks.Clear;
  if Assigned(FAgentCloudTasks) then
    FAgentCloudTasks.Clear;
  if Assigned(FRecentAgentSyncFiles) then
    FRecentAgentSyncFiles.Clear;
  FAgentLocalTasksTick := 0;
  FAgentLocalTasksUpdatedAt := 0;
  FAgentRemoteTasksTick := 0;
  FAgentCloudTasksTick := 0;
  InvalidateAgentDeviceSnapshot;
end;

function TMainForm.ReplaceAgentTaskSnapshot(var ATarget: TObjectList<TOmniTask>;
  const ASource: TObjectList<TOmniTask>): Boolean;
var
  SourceTask: TOmniTask;
  ClonedTask: TOmniTask;
begin
  Result := False;
  try
    if not Assigned(ASource) then
      Exit;

    if not Assigned(ATarget) then
      ATarget := TObjectList<TOmniTask>.Create(True)
    else
      ATarget.Clear;

    for SourceTask in ASource do
    begin
      ClonedTask := CloneTaskForUI(SourceTask);
      if Assigned(ClonedTask) then
        ATarget.Add(ClonedTask);
    end;

    Result := True;
  finally
    ASource.Free;
  end;
end;

// 用 IPC 返回值立刻上屏：克隆后按 ID 替换/插入，调用方保留 ATask 的所有权并负责释放。
// 与 ReplaceAgentTaskSnapshot 的区别是增量——不清空整个列表，因此其它任务不闪断。
procedure TMainForm.UpsertAgentTaskSnapshot(var ATarget: TObjectList<TOmniTask>;
  ATask: TOmniTask);
var
  I: Integer;
  ClonedTask: TOmniTask;
begin
  if not Assigned(ATask) then
    Exit;

  if not Assigned(ATarget) then
    ATarget := TObjectList<TOmniTask>.Create(True);

  for I := ATarget.Count - 1 downto 0 do
    if Assigned(ATarget[I]) and SameText(ATarget[I].ID, ATask.ID) then
      ATarget.Delete(I);  // TObjectList(True) 拥有并释放被替换的旧项

  ClonedTask := CloneTaskForUI(ATask);
  if Assigned(ClonedTask) then
    ATarget.Add(ClonedTask);
end;

function TMainForm.ReplaceAgentDeviceSnapshot(
  const ASource: TObjectList<TSTDevice>): Boolean;
var
  SourceDevice: TSTDevice;
  ClonedDevice: TSTDevice;
begin
  Result := False;
  try
    if not Assigned(ASource) then
      Exit;

    if not Assigned(FAgentDevices) then
      FAgentDevices := TObjectList<TSTDevice>.Create(True)
    else
      FAgentDevices.Clear;

    for SourceDevice in ASource do
    begin
      ClonedDevice := CloneDeviceForUI(SourceDevice);
      if Assigned(ClonedDevice) then
        FAgentDevices.Add(ClonedDevice);
    end;

    // Inject local device — agent /rest/config/devices never returns itself
    InjectLocalDevice(FAgentDevices);

    Result := True;
  finally
    ASource.Free;
  end;
end;

function TMainForm.EnsureAgentLocalTasksLoaded: Boolean;
begin
  if Assigned(FAgentLocalTasks) and
     ((FAgentLocalTasksTick <> 0) or (FAgentLocalTasks.Count > 0)) then
  begin
    if not IsAgentCacheFresh(FAgentLocalTasksTick, AGENT_UI_CACHE_MS) then
      RequestBackgroundSnapshotRefresh;
    Exit(True);
  end;

  if TryLoadLocalTasksFromDatabaseSnapshot then
    Exit(True);

  RequestBackgroundSnapshotRefresh;
  Result := False;
end;

function TMainForm.EnsureAgentRemoteTasksLoaded: Boolean;
begin
  if Assigned(FAgentRemoteTasks) and
     ((FAgentRemoteTasksTick <> 0) or (FAgentRemoteTasks.Count > 0)) then
  begin
    if not IsAgentCacheFresh(FAgentRemoteTasksTick, AGENT_UI_CACHE_MS) then
      RequestBackgroundSnapshotRefresh;
    Exit(True);
  end;

  RequestBackgroundSnapshotRefresh;
  Result := False;
end;

function TMainForm.EnsureAgentCloudTasksLoaded: Boolean;
begin
  if Assigned(FAgentCloudTasks) and
     ((FAgentCloudTasksTick <> 0) or (FAgentCloudTasks.Count > 0)) then
  begin
    if not IsAgentCacheFresh(FAgentCloudTasksTick, AGENT_UI_CACHE_MS) then
      RequestBackgroundSnapshotRefresh;
    Exit(True);
  end;

  RequestBackgroundSnapshotRefresh;
  Result := False;
end;

function TMainForm.EnsureAgentDevicesLoaded: Boolean;
begin
  if Assigned(FAgentDevices) and
     ((FAgentDevicesTick <> 0) or (FAgentDevices.Count > 0)) then
  begin
    if not IsAgentCacheFresh(FAgentDevicesTick, AGENT_UI_CACHE_MS) then
      RequestBackgroundSnapshotRefresh;
    Exit(True);
  end;
  if IsAgentCacheFresh(FAgentDevicesRetryTick, AGENT_UI_FAILURE_RETRY_MS) then
    Exit(False);

  FAgentDevicesRetryTick := GetUITickCount;
  RequestBackgroundSnapshotRefresh;
  Result := False;
end;

function TMainForm.EnsureAgentSyncthingStatusLoaded: Boolean;
begin
  if FAgentSyncthingStatus.Valid and
     IsAgentCacheFresh(FAgentSyncthingStatusTick, AGENT_UI_CACHE_MS) then
    Exit(True);
  if FAgentSyncthingStatus.Valid then
  begin
    RequestBackgroundSnapshotRefresh;
    Exit(True);
  end;
  if IsAgentCacheFresh(FAgentSyncthingRetryTick, AGENT_UI_FAILURE_RETRY_MS) then
    Exit(False);

  FAgentSyncthingRetryTick := GetUITickCount;
  RequestBackgroundSnapshotRefresh;
  Result := False;
end;

procedure TMainForm.RequestBackgroundSnapshotRefresh;
begin
  if FIsDestroying or FSuspendBackgroundRefresh then
    Exit;

  if TInterlocked.CompareExchange(FBackgroundRefreshInFlight, 0, 0) <> 0 then
    Exit;

  HandleBackgroundRefreshTimer(nil);
end;

function TMainForm.CanUseAgentService: Boolean;
begin
  InitializeAgentSupervisor;
  InitializeAgentSnapshotStore;
  Result := Assigned(FAgentSupervisor);
end;

function TMainForm.TryGetTaskSnapshot(const ATaskID: string; out ATask: TOmniTask): Boolean;
var
  SourceTask: TOmniTask;
begin
  Result := False;
  ATask := nil;
  if Trim(ATaskID) = '' then
    Exit;

  if CanUseAgentService then
  begin
    if EnsureAgentLocalTasksLoaded then
      for SourceTask in FAgentLocalTasks do
        if Assigned(SourceTask) and SameText(SourceTask.ID, ATaskID) then
        begin
          ATask := CloneTaskForUI(SourceTask);
          Exit(Assigned(ATask));
        end;

    if EnsureAgentRemoteTasksLoaded then
      for SourceTask in FAgentRemoteTasks do
        if Assigned(SourceTask) and SameText(SourceTask.ID, ATaskID) then
        begin
          ATask := CloneTaskForUI(SourceTask);
          Exit(Assigned(ATask));
        end;

    if EnsureAgentCloudTasksLoaded then
      for SourceTask in FAgentCloudTasks do
        if Assigned(SourceTask) and SameText(SourceTask.ID, ATaskID) then
        begin
          ATask := CloneTaskForUI(SourceTask);
          Exit(Assigned(ATask));
        end;
  end;
end;

function TMainForm.GetOwnedDeviceSnapshot: TObjectList<TSTDevice>;
begin
  Result := nil;
  if CanUseAgentService and EnsureAgentDevicesLoaded then
    Exit(CloneDeviceListForUI(FAgentDevices));

  Result := GetLocalSyncthingDeviceSnapshot;
end;

function TMainForm.GetAgentTotalTaskCount: Integer;
begin
  Result := 0;
  if Assigned(FAgentLocalTasks) then
    Inc(Result, FAgentLocalTasks.Count);
  if Assigned(FAgentRemoteTasks) then
    Inc(Result, FAgentRemoteTasks.Count);
  if Assigned(FAgentCloudTasks) then
    Inc(Result, FAgentCloudTasks.Count);
end;

function TMainForm.GetAgentRunningTaskCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  if Assigned(FAgentLocalTasks) then
    for Task in FAgentLocalTasks do
      if Assigned(Task) and (Task.Status = otsRunning) then
        Inc(Result);
  if Assigned(FAgentRemoteTasks) then
    for Task in FAgentRemoteTasks do
      if Assigned(Task) and (Task.Status = otsRunning) then
        Inc(Result);
  if Assigned(FAgentCloudTasks) then
    for Task in FAgentCloudTasks do
      if Assigned(Task) and (Task.Status = otsRunning) then
        Inc(Result);
end;

function TMainForm.GetAgentPausedTaskCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  if Assigned(FAgentLocalTasks) then
    for Task in FAgentLocalTasks do
      if Assigned(Task) and (Task.Status = otsPaused) then
        Inc(Result);
  if Assigned(FAgentRemoteTasks) then
    for Task in FAgentRemoteTasks do
      if Assigned(Task) and (Task.Status = otsPaused) then
        Inc(Result);
  if Assigned(FAgentCloudTasks) then
    for Task in FAgentCloudTasks do
      if Assigned(Task) and (Task.Status = otsPaused) then
        Inc(Result);
end;

procedure TMainForm.ApplyLocalizedText(const ARefreshRuntimeState: Boolean);
begin
  Caption := Tr('App.Name', '全能同步');
  if Assigned(LblLogo) then
    LblLogo.Text := Tr('App.Name', '全能同步');
  if Assigned(FTabSyncList) then
    FTabSyncList.Text := Tr('Main.UI.TabSyncList', '同步列表');
  if Assigned(FTabMachineList) then
    FTabMachineList.Text := Tr('Main.UI.TabMachineList', '机器列表');
  if Assigned(FTabLogWindow) then
    FTabLogWindow.Text := Tr('Main.UI.TabLogWindow', '日志窗口');
  if Assigned(FTabFeatureIntro) then
    FTabFeatureIntro.Text := Tr('Main.UI.TabFeatureIntro', '功能介绍');
  if Assigned(FTabLogAll) then
    FTabLogAll.Text := Tr('Main.UI.LogTabAll', '全部');
  if Assigned(FTabLogSync) then
    FTabLogSync.Text := Tr('Main.UI.LogTabSync', '同步');
  if Assigned(FTabLogMachine) then
    FTabLogMachine.Text := Tr('Main.UI.LogTabMachine', '机器');
  if Assigned(FTabLogError) then
    FTabLogError.Text := Tr('Main.UI.LogTabError', '错误');
  if Assigned(FTabLocalSync) then
    FTabLocalSync.Text := Tr('Main.UI.TabLocalSyncTasks', '局域网同步任务');
  if Assigned(FTabRemoteSync) then
    FTabRemoteSync.Text := Tr('Main.UI.TabRemoteSyncTasks', '远程同步任务');
  if Assigned(FTabCloudSync) then
    FTabCloudSync.Text := Tr('Main.UI.TabCloudSyncTasks', '网盘同步任务');
  if Assigned(FLblTaskTitle) then
    FLblTaskTitle.Text := Tr('Main.UI.LocalTasksTitle', '局域网同步任务');
  if Assigned(FLblRemoteTaskTitle) then
    FLblRemoteTaskTitle.Text := Tr('Main.UI.RemoteTasksTitle', '远程同步任务');
  if Assigned(FLblCloudTaskTitle) then
    FLblCloudTaskTitle.Text := Tr('Main.UI.CloudTasksTitle', '网盘同步任务');
  if Assigned(FLblMachineStatusTitle) then
    FLblMachineStatusTitle.Text := Tr('Main.UI.LocalMachineStatusTitle', '本机 Syncthing 状态');
  if Assigned(FLblTaskSummary) then
  begin
    FLblTaskSummary.Hint := Tr('Main.UI.TaskSummaryHint',
      'Realtime tasks usually pass through preparing, then watching changes while the initial scan continues in the background. If you see those states, the task is still working.');
    FLblTaskSummary.ShowHint := True;
  end;
  if Assigned(FBtnLocalSync) then
  begin
    FBtnLocalSync.Text := Tr('Main.UI.LocalSync', '增加局域网同步');
    FBtnLocalSync.Hint := Tr('Main.UI.LocalSyncHint',
      'Create a sync task between two folders on this PC');
    FBtnLocalSync.ShowHint := True;
  end;
  if Assigned(FBtnCloudSync) then
  begin
    FBtnCloudSync.Text := Tr('Main.UI.CloudSync', '增加网盘同步');
    FBtnCloudSync.Hint := Tr('Main.UI.CloudSyncHint',
      'Create a sync task between a local folder and cloud storage');
    FBtnCloudSync.ShowHint := True;
  end;
  if Assigned(FBtnLocalTaskRefresh) then
  begin
    FBtnLocalTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
    FBtnLocalTaskRefresh.Hint := Tr('Main.UI.RefreshLocalTasksHint',
      'Refresh the local sync task list');
    FBtnLocalTaskRefresh.ShowHint := True;
  end;
  if Assigned(FBtnPasteRemoteCommand) then
  begin
    FBtnPasteRemoteCommand.Text := Tr('Main.UI.ImportRemoteSync', '导入远程同步');
    FBtnPasteRemoteCommand.Hint := Tr('Main.UI.ImportRemoteSyncHint',
      'Import a remote sync invitation from the clipboard');
    FBtnPasteRemoteCommand.ShowHint := True;
  end;
  if Assigned(FBtnMachineAdd) then
  begin
    FBtnMachineAdd.Text := Tr('Main.UI.AddMachine', '添加机器');
    FBtnMachineAdd.Hint := Tr('Main.UI.AddMachineHint',
      'Add or manage another computer in the machine list');
    FBtnMachineAdd.ShowHint := True;
  end;
  if Assigned(FBtnMachineRefresh) then
  begin
    FBtnMachineRefresh.Text := Tr('Main.UI.RefreshMachineList', '刷新机器列表');
    FBtnMachineRefresh.Hint := Tr('Main.UI.RefreshDevicesHint',
      '重新连接设备服务并刷新设备列表');
    FBtnMachineRefresh.ShowHint := True;
  end;
  if Assigned(FBtnMachineImport) then
  begin
    FBtnMachineImport.Text := Tr('Main.UI.ImportRemoteSync', '导入远程同步');
    FBtnMachineImport.Hint := Tr('Main.UI.ImportRemoteSyncHint',
      'Import a remote sync invitation from the clipboard');
    FBtnMachineImport.ShowHint := True;
  end;
  if Assigned(FBtnRemoteTaskRefresh) then
  begin
    FBtnRemoteTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
    FBtnRemoteTaskRefresh.Hint := Tr('Main.UI.RefreshRemoteTasksHint',
      'Refresh the remote sync task list');
    FBtnRemoteTaskRefresh.ShowHint := True;
  end;
  if Assigned(FBtnRemoteTaskWizard) then
  begin
    FBtnRemoteTaskWizard.Text := Tr('Main.UI.RemoteTaskWizard', '新建向导');
    FBtnRemoteTaskWizard.Hint := Tr('Main.UI.RemoteTaskWizardHint',
      '用向导创建远程同步任务：确认服务、选择目录、添加对端设备、查看首轮进度');
    FBtnRemoteTaskWizard.ShowHint := True;
  end;
  if Assigned(FBtnCloudTaskRefresh) then
  begin
    FBtnCloudTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
    FBtnCloudTaskRefresh.Hint := Tr('Main.UI.RefreshCloudTasksHint',
      'Refresh the cloud sync task list');
    FBtnCloudTaskRefresh.ShowHint := True;
  end;
  if Assigned(BtnWebDrop) then
  begin
    BtnWebDrop.Text := Tr('Main.UI.CopyLocalDeviceID', '复制本机ID');
    BtnWebDrop.Hint := Tr('Main.UI.CopyLocalDeviceIDHint',
      'Copy this computer device ID to the clipboard');
    BtnWebDrop.ShowHint := True;
  end;
  if Assigned(BtnSettings) then
  begin
    BtnSettings.Text := Tr('Nav.Settings', '设置');
    BtnSettings.Hint := Tr('Main.UI.SettingsHint',
      'Open app, path and device service settings');
    BtnSettings.ShowHint := True;
  end;
  if Assigned(LblLogTitle) then
    LblLogTitle.Text := Tr('Main.UI.LogTitle', '实时日志');
  if Assigned(LblBtnClearLog) then
    LblBtnClearLog.Text := Tr('Common.Clear', '清空');
  if Assigned(LblBtnExportLog) then
    LblBtnExportLog.Text := Tr('Common.Export', '导出');
  if Assigned(FFeatureIntroScroll) then
    PopulateFeatureIntroPage;
  if ARefreshRuntimeState then
  begin
    RefreshLocalTaskList;
    RefreshRemoteTaskList;
    RefreshCloudTaskList;
    UpdateTaskSummary;
    UpdateRemoteTaskSummary;
    UpdateCloudTaskSummary;
    UpdateMachineStatusSummary;
    UpdateSelfStatus;
    UpdateStatusBar;
  end;
  {$IFDEF MSWINDOWS}
  if Assigned(FTrayIcon) then
    FTrayIcon.RefreshTrayMenu;
  {$ENDIF}
end;

procedure TMainForm.ConfigureTopBar;
begin
  if Assigned(FBtnLocalSync) then
  begin
    FBtnLocalSync.Width := 134;
    FBtnLocalSync.HitTest := True;
    FBtnLocalSync.BringToFront;
  end;
  if Assigned(FBtnLocalTaskRefresh) then
  begin
    FBtnLocalTaskRefresh.Width := 72;
    FBtnLocalTaskRefresh.HitTest := True;
    FBtnLocalTaskRefresh.BringToFront;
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
  if Assigned(FBtnMachineRefresh) then
  begin
    FBtnMachineRefresh.Width := 132;
    FBtnMachineRefresh.HitTest := True;
  end;
  if Assigned(FBtnMachineImport) then
  begin
    FBtnMachineImport.Width := 132;
    FBtnMachineImport.HitTest := True;
  end;
  if Assigned(FBtnRemoteTaskRefresh) then
  begin
    FBtnRemoteTaskRefresh.Width := 72;
    FBtnRemoteTaskRefresh.HitTest := True;
    FBtnRemoteTaskRefresh.BringToFront;
  end;
  if Assigned(FBtnRemoteTaskWizard) then
  begin
    FBtnRemoteTaskWizard.Width := 156;
    FBtnRemoteTaskWizard.HitTest := True;
    FBtnRemoteTaskWizard.BringToFront;
  end;
  if Assigned(FBtnCloudSync) then
  begin
    FBtnCloudSync.Width := 134;
    FBtnCloudSync.HitTest := True;
    FBtnCloudSync.BringToFront;
  end;
  if Assigned(FBtnCloudTaskRefresh) then
  begin
    FBtnCloudTaskRefresh.Width := 72;
    FBtnCloudTaskRefresh.HitTest := True;
    FBtnCloudTaskRefresh.BringToFront;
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
  if Assigned(FCloudTaskPanel) then
  begin
    FCloudTaskPanel.Fill.Color := TAppTheme.BgCard;
    FCloudTaskPanel.Stroke.Color := TAppTheme.Border;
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
  if Assigned(FBtnLocalTaskRefresh) then
    FBtnLocalTaskRefresh.StyledSettings := [];
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.StyledSettings := [];
  if Assigned(FBtnRemoteTaskRefresh) then
    FBtnRemoteTaskRefresh.StyledSettings := [];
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
    LogRect.Fill.Color := TAppTheme.BgInput;
    LogRect.Stroke.Color := TAppTheme.BorderLight;
    LogRect.XRadius := 8;
    LogRect.YRadius := 8;
  end;
  if Assigned(FLogTabAllSurface) then
    FLogTabAllSurface.Fill.Color := TAppTheme.BgInput;
  if Assigned(FLogTabSyncSurface) then
    FLogTabSyncSurface.Fill.Color := TAppTheme.BgInput;
  if Assigned(FLogTabMachineSurface) then
    FLogTabMachineSurface.Fill.Color := TAppTheme.BgInput;
  if Assigned(FLogTabErrorSurface) then
    FLogTabErrorSurface.Fill.Color := TAppTheme.BgInput;
  if Assigned(MemoLog) then
    ApplyLogMemoTheme(MemoLog, TAppTheme.TextLog);
  if Assigned(FMemoLogSync) then
    ApplyLogMemoTheme(FMemoLogSync, TAppTheme.TextLog);
  if Assigned(FMemoLogMachine) then
    ApplyLogMemoTheme(FMemoLogMachine, TAppTheme.TextLog);
  if Assigned(FMemoLogError) then
    ApplyLogMemoTheme(FMemoLogError, $FFFCA5A5);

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
    FRemoteTaskListBox.ItemHeight := 52;
end;

procedure TMainForm.ApplyLogMemoTheme(AMemo: TMemo; const AFontColor: TAlphaColor);
  procedure ApplyMemoStyle(AObject: TFmxObject);
  var
    I: Integer;
  begin
    if not Assigned(AObject) then
      Exit;

    if AObject is TRectangle then
    begin
      TRectangle(AObject).Fill.Color := TAppTheme.BgInput;
      TRectangle(AObject).Stroke.Color := TAppTheme.BorderLight;
    end;

    for I := 0 to AObject.ChildrenCount - 1 do
      ApplyMemoStyle(AObject.Children[I]);
  end;
var
  StyleObject: TFmxObject;
begin
  if not Assigned(AMemo) then
    Exit;

  AMemo.StyledSettings := [];
  AMemo.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
  AMemo.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  AMemo.TextSettings.FontColor := AFontColor;
  AMemo.ApplyStyleLookup;

  StyleObject := AMemo.FindStyleResource('background');
  if Assigned(StyleObject) then
    ApplyMemoStyle(StyleObject);
  StyleObject := AMemo.FindStyleResource('content');
  if Assigned(StyleObject) then
    ApplyMemoStyle(StyleObject);
end;

procedure TMainForm.CheckSyncthingStatus;
begin
  if CanUseAgentService then
  begin
    if EnsureAgentSyncthingStatusLoaded and FAgentSyncthingStatus.Installed then
    begin
      Log(TrFmt('Main.Tasks.SyncthingReady', 'Syncthing ready: %s', [FAgentSyncthingStatus.Path]), 0);
      if not FAgentSupervisor.TryWarmupSyncthing then
        Log(TrFmt('Main.UI.ServiceStatusReadFailedFmt',
          'Failed to load device service status: %s', [FAgentSupervisor.LastError]), 1);
    end
    else
      Log(Tr('Main.Tasks.SyncthingNotReady', 'Syncthing not ready; the device list may be empty.'), 1);
    Exit;
  end;

  if EnsureLocalSyncthingAPIReady(False, False) and Assigned(FLocalSyncthingAPI) then
  begin
    Log(TrFmt('Main.Tasks.SyncthingReady', 'Syncthing ready: %s',
      [FLocalSyncthingAPI.ConfigPath]), 0);
    Exit;
  end;

  Log(Tr('Main.Tasks.SyncthingNotReady',
    'Syncthing not ready; the device list may be empty.'), 1);
end;

{ 有界轮询等待本地 Syncthing API 就绪。就绪立即返回，不再固定空等；
   AMaxWaitMs 只是上界，正常情况远小于它。由 EnsureSyncthingRunningDirect
   在启动后台线程里调用，日志同样派送回主线程。 }
procedure TMainForm.WaitForLocalSyncthingApiReady(AAsyncRef: IMainFormAsyncRef;
  const AConfigPath: string; AMaxWaitMs: Cardinal);
const
  POLL_MS = 250;
var
  Deadline: UInt64;
  procedure BLog(const AMessage: string; ALevel: Integer);
  begin
    if TThread.CurrentThread.ThreadID = MainThreadID then
      Log(AMessage, ALevel)
    else if Assigned(AAsyncRef) then
      AAsyncRef.Queue(
        procedure(AMainFormRef: TMainForm)
        begin
          AMainFormRef.Log(AMessage, ALevel);
        end);
  end;
begin
  if FLocalSyncthingAPI = nil then
  begin
    BLog(Tr('Main.UI.SyncthingAPINil', 'Syncthing API object is nil'), 1);
    Exit;
  end;

  FLocalSyncthingAPI.BaseURL := 'http://127.0.0.1:8384';
  FLocalSyncthingAPI.ConfigPath := AConfigPath;

  Deadline := TThread.GetTickCount + AMaxWaitMs;
  while TThread.GetTickCount < Deadline do
  begin
    try
      if FLocalSyncthingAPI.IsRunning then
      begin
        BLog(Tr('Main.UI.SyncthingAPIReady', 'Syncthing API is ready'), 0);
        Exit;
      end;
    except
      on E: Exception do
        BLog(Tr('Main.UI.SyncthingAPIError', 'Syncthing API error: %s') + E.Message, 1);
    end;
    TThread.Sleep(POLL_MS);
  end;

  BLog(Tr('Main.UI.SyncthingAPINotReady', 'Syncthing API not ready yet'), 1);
end;

procedure TMainForm.EnsureSyncthingRunningDirect(AAsyncRef: IMainFormAsyncRef);
var
  SyncthingExe: string;
  ConfigPath: string;
  WorkDir: string;
  CmdLine: string;
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  ExeDir: string;
  SyncthingRunning: Boolean;
  // 本函数在启动后台线程里执行：FMX 控件与日志缓冲只能由主线程碰，
  // 所有日志经 IMainFormAsyncRef 派送回主线程（TryGetOwner 保证窗体已销毁时安全跳过）。
  procedure BLog(const AMessage: string; ALevel: Integer);
  begin
    if TThread.CurrentThread.ThreadID = MainThreadID then
      Log(AMessage, ALevel)
    else if Assigned(AAsyncRef) then
      AAsyncRef.Queue(
        procedure(AMainFormRef: TMainForm)
        begin
          AMainFormRef.Log(AMessage, ALevel);
        end);
  end;
begin
  {$IFDEF MSWINDOWS}
  try
    BLog(Tr('Main.UI.DirectSyncthingCheck', 'Checking if Syncthing needs to be started...'), 0);

    // Find Syncthing executable
    ExeDir := System.IOUtils.TPath.GetDirectoryName(ParamStr(0));
    SyncthingExe := System.IOUtils.TPath.Combine(System.IOUtils.TPath.Combine(ExeDir, 'syncthing'), 'syncthing.exe');

    BLog(Tr('Main.UI.DirectSyncthingPath', 'Looking for Syncthing at: %s') + SyncthingExe, 0);

    if not System.IOUtils.TFile.Exists(SyncthingExe) then
    begin
      BLog(Tr('Main.UI.SyncthingNotFound', 'Syncthing executable not found: %s') + SyncthingExe, 1);
      Exit;
    end;

    BLog(Tr('Main.UI.SyncthingFound', 'Syncthing executable found'), 0);

    // Check if already running by trying to find the process
    SyncthingRunning := False;
    if FLocalSyncthingAPI <> nil then
    begin
      try
        SyncthingRunning := FLocalSyncthingAPI.IsRunning;
        if SyncthingRunning then
        begin
          BLog(Tr('Main.UI.SyncthingAlreadyRunning', 'Syncthing is already running'), 0);
          Exit;
        end;
      except
        on E: Exception do
          BLog(Tr('Main.UI.SyncthingCheckError', 'Error checking Syncthing status: %s') + E.Message, 1);
      end;
    end;

    // Prepare config path
    ConfigPath := System.IOUtils.TPath.Combine(DeepBase.Manager.DeepBase.RootPath, 'data\syncthing-config');
    BLog(Tr('Main.UI.DirectSyncthingConfig', 'Using Syncthing config: %s') + ConfigPath, 0);

    if not System.IOUtils.TDirectory.Exists(ConfigPath) then
    begin
      BLog(Tr('Main.UI.DirectSyncthingCreateConfig', 'Creating Syncthing config directory'), 0);
      System.IOUtils.TDirectory.CreateDirectory(ConfigPath);
    end;

    // Start Syncthing
    BLog(Tr('Main.UI.StartingSyncthing', 'Starting Syncthing...'), 0);

    FillChar(StartupInfo, SizeOf(StartupInfo), 0);
    StartupInfo.cb := SizeOf(StartupInfo);
    StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
    StartupInfo.wShowWindow := SW_HIDE;

    FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);

    WorkDir := System.IOUtils.TPath.GetDirectoryName(SyncthingExe);
    CmdLine := Format('"%s" serve --no-browser --no-restart --no-upgrade --gui-address=http://127.0.0.1:8384 --home="%s"',
      [SyncthingExe, ConfigPath]);
    UniqueString(CmdLine);

    BLog(Tr('Main.UI.DirectSyncthingCmd', 'Command: %s') + CmdLine, 0);

    if CreateProcess(nil, PChar(CmdLine), nil, nil, False, CREATE_NO_WINDOW, nil,
      PChar(WorkDir), StartupInfo, ProcessInfo) then
    begin
      CloseHandle(ProcessInfo.hProcess);
      CloseHandle(ProcessInfo.hThread);
      BLog(Tr('Main.UI.SyncthingStarted', 'Syncthing started successfully'), 0);

      // 轮询等待 API 就绪（有界、就绪即返回）：原来是固定 Sleep(5000)，
      // 不管 200ms 就好了还是 30s 都好不了都一律卡 5 秒，且整段跑在 UI 线程上，
      // 整个窗口无响应——这就是"启动慢/运行卡"的直接原因。
      WaitForLocalSyncthingApiReady(AAsyncRef, ConfigPath, 15000);
    end
    else
    begin
      BLog(Tr('Main.UI.SyncthingStartFailed', 'Failed to start Syncthing: %s') + SysErrorMessage(GetLastError), 2);
    end;
  except
    on E: Exception do
      BLog(Tr('Main.UI.SyncthingStartError', 'Error starting Syncthing: %s') + E.Message, 2);
  end;
  {$ENDIF}
end;

procedure TMainForm.QueueStartupAutoInitialization;
var
  AsyncRef: IMainFormAsyncRef;
begin
  if FStartupAutoInitQueued then
    Exit;

  FStartupAutoInitQueued := True;

  // Agent 探测、Syncthing 直启、暖机都放进后台线程：直启里含"等 Syncthing API
  // 就绪"的有界轮询，放在 UI 线程上会让整个窗口在启动期间无响应。
  InitializeAgentSupervisor;
  AsyncRef := GetAsyncRef;
  TThread.CreateAnonymousThread(
    procedure
    var
      ProbeSupervisor: TOmniAgentSupervisor;
      AgentReady: Boolean;
      ErrorText: string;
      MismatchReason: string;
    begin
      AppendStartupTrace('Startup auto-init begin');
      // Start Syncthing directly first (bypass Agent if needed)
      try
        EnsureSyncthingRunningDirect(AsyncRef);
      except
        on E: Exception do
          AsyncRef.Queue(
            procedure(AMainFormRef: TMainForm)
            begin
              AMainFormRef.Log(Tr('Main.UI.DirectSyncthingStartError',
                'Direct Syncthing start error: %s') + E.Message, 1);
            end);
      end;

      ProbeSupervisor := TOmniAgentSupervisor.Create;
      AgentReady := False;
      ErrorText := '';
      try
        try
          AgentReady := ProbeSupervisor.EnsureAgentRunning;
          if AgentReady then
          begin
            AppendStartupTrace('Startup auto-init agent-ready');
            // 双方数据目录不一致是"Agent 一直离线"与 Agent 崩溃（Runtime error 216）
            // 的常见上游原因，这里必须显式报出来，不能让它伪装成离线
            AppendStartupTrace(Format('Startup auto-init root-check ui=%s agent=%s',
              [GetDataRootPath, ProbeSupervisor.AgentDataPath]));
            if ProbeSupervisor.AgentDataRootMismatch(GetDataRootPath, MismatchReason) then
            begin
              AppendStartupTrace('Startup auto-init DATA ROOT MISMATCH: ' + MismatchReason);
              AsyncRef.Queue(
                procedure(AMainFormRef: TMainForm)
                begin
                  AMainFormRef.Log(MismatchReason, 2);
                end);
            end;
            ProbeSupervisor.TryWarmupSyncthing;
            AppendStartupTrace('Startup auto-init warmup-requested');
            // 三步编排由 UI 显式发起（不放 Agent EnsureTaskManager：mixed-runtime
            // 阶段要求 Agent 保持被动）。Agent 侧先等暖机收尾再按
            // 局域网→远程→网盘 启动，每步有超时，进度走 Agent 日志上屏。
            if ProbeSupervisor.TryStartAllTasksInOrder then
              AppendStartupTrace('Startup auto-init start-all-requested')
            else
              AppendStartupTrace('Startup auto-init start-all-failed: ' +
                ProbeSupervisor.LastError);
          end;
          ErrorText := ProbeSupervisor.LastError;
        except
          on E: Exception do
            ErrorText := E.Message;
        end;
      finally
        AppendStartupTrace('Startup auto-init end');
        ProbeSupervisor.Free;
      end;

      AsyncRef.Queue(
        procedure(AMainForm2: TMainForm)
        var
          LogText: string;
        begin
          AppendStartupTrace('Startup auto-init ui-callback begin');
          if AgentReady then
          begin
            LogText := Tr('Main.UI.AgentServiceReady', 'Agent service ready.');
            AMainForm2.FLastAgentServiceReady := True;
            AMainForm2.FLastAgentServiceLog := LogText;
            AMainForm2.Log(Tr('Main.UI.AutoInitStarting',
              'Initializing background services automatically...'), 0);
            AMainForm2.Log(LogText, 0);
            if AMainForm2.FAgentLocalTasksTick = 0 then
              AMainForm2.TryLoadLocalTasksFromDatabaseSnapshot;
            AMainForm2.RefreshLocalTaskListFromSnapshot;
            AMainForm2.UpdateSelfStatusFromSnapshot;
            AMainForm2.UpdateStatusBarFromSnapshot;
            // Keep startup UI responsive. Heavy status/task/device refresh work
            // is deferred to the regular background timer or explicit user
            // actions instead of running synchronously on the UI thread here.
            AppendStartupTrace('Startup auto-init ui-callback ready');
            if Assigned(AMainForm2.FBackgroundRefreshTimer) then
              AMainForm2.FBackgroundRefreshTimer.Enabled := True;
            AMainForm2.HandleBackgroundRefreshTimer(nil);
          end
          else
          begin
            AppendStartupTrace('Startup auto-init failed: ' + ErrorText);
            AMainForm2.FLastAgentServiceReady := False;
            AMainForm2.FLastAgentServiceLog := ErrorText;
            AMainForm2.Log(TrFmt('Main.UI.TaskServiceFailedFmt',
              'Failed to initialize task service: %s', [ErrorText]), 2);
            if Assigned(AMainForm2.FBackgroundRefreshTimer) then
              AMainForm2.FBackgroundRefreshTimer.Enabled := True;
            AMainForm2.HandleBackgroundRefreshTimer(nil);
          end;
          AppendStartupTrace('Startup auto-init ui-callback end');
        end);
    end).Start;
end;

procedure TMainForm.CreateLocalSyncButton;
begin
  if Assigned(FBtnLocalSync) or not Assigned(FTaskPanel) then
    Exit;

  FBtnLocalSync := TButton.Create(Self);
  FBtnLocalSync.Parent := FTaskPanel;
  FBtnLocalSync.Position.X := 648;
  FBtnLocalSync.Position.Y := 12;
  FBtnLocalSync.Width := 134;
  FBtnLocalSync.Height := 28;
  FBtnLocalSync.Stored := False;
  FBtnLocalSync.Name := 'BtnLocalSyncAdd';
  FBtnLocalSync.Text := Tr('Main.UI.LocalSync', '增加局域网同步');
end;

procedure TMainForm.CreateCloudSyncButton;
begin
  if Assigned(FBtnCloudSync) or not Assigned(FCloudTaskPanel) then
    Exit;

  FBtnCloudSync := TButton.Create(Self);
  FBtnCloudSync.Parent := FCloudTaskPanel;
  FBtnCloudSync.Position.X := 648;
  FBtnCloudSync.Position.Y := 12;
  FBtnCloudSync.Width := 134;
  FBtnCloudSync.Height := 28;
  FBtnCloudSync.Stored := False;
  FBtnCloudSync.Name := 'BtnCloudSyncAdd';
  FBtnCloudSync.Text := Tr('Main.UI.CloudSync', '增加网盘同步');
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
  FLblTaskTitle.Text := Tr('Main.UI.LocalTasksTitle', '局域网同步任务');

  FBtnLocalTaskRefresh := TButton.Create(Self);
  FBtnLocalTaskRefresh.Parent := FTaskPanel;
  FBtnLocalTaskRefresh.Position.X := 568;
  FBtnLocalTaskRefresh.Position.Y := 12;
  FBtnLocalTaskRefresh.Width := 72;
  FBtnLocalTaskRefresh.Height := 28;
  FBtnLocalTaskRefresh.Stored := False;
  FBtnLocalTaskRefresh.Name := 'BtnLocalTaskRefresh';
  FBtnLocalTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
  FBtnLocalTaskRefresh.OnClick := HandleLocalTaskRefreshClick;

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
  FLblTaskSummary.Text := Tr('Main.UI.TaskSummaryPending', '正在等待本机同步服务...');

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
  FTaskListBox.Touch.InteractiveGestures := [];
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
  FLblRemoteTaskTitle.Text := Tr('Main.UI.RemoteTasksTitle', '远程同步任务');

  FBtnRemoteTaskRefresh := TButton.Create(Self);
  FBtnRemoteTaskRefresh.Parent := FRemoteTaskPanel;
  FBtnRemoteTaskRefresh.Position.X := 710;
  FBtnRemoteTaskRefresh.Position.Y := 12;
  FBtnRemoteTaskRefresh.Width := 72;
  FBtnRemoteTaskRefresh.Height := 28;
  FBtnRemoteTaskRefresh.Stored := False;
  FBtnRemoteTaskRefresh.Name := 'BtnRemoteTaskRefresh';
  FBtnRemoteTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
  FBtnRemoteTaskRefresh.OnClick := HandleRemoteTaskRefreshClick;

  // §3.4：空页签的"无从下手"入口——向导带着用户走完 服务→目录→设备→确认→进度
  FBtnRemoteTaskWizard := TButton.Create(Self);
  FBtnRemoteTaskWizard.Parent := FRemoteTaskPanel;
  FBtnRemoteTaskWizard.Position.X := 548;
  FBtnRemoteTaskWizard.Position.Y := 12;
  FBtnRemoteTaskWizard.Width := 156;
  FBtnRemoteTaskWizard.Height := 28;
  FBtnRemoteTaskWizard.Stored := False;
  FBtnRemoteTaskWizard.Name := 'BtnRemoteTaskWizard';
  FBtnRemoteTaskWizard.Text := Tr('Main.UI.RemoteTaskWizard', '新建向导');
  FBtnRemoteTaskWizard.OnClick := HandleRemoteTaskWizardClick;

  FLblRemoteTaskSummary := TLabel.Create(Self);
  FLblRemoteTaskSummary.Parent := FRemoteTaskPanel;
  FLblRemoteTaskSummary.Position.X := 18;
  FLblRemoteTaskSummary.Position.Y := 34;
  FLblRemoteTaskSummary.Width := 760;
  FLblRemoteTaskSummary.Height := 18;
  FLblRemoteTaskSummary.Stored := False;
  FLblRemoteTaskSummary.StyledSettings := [];
  FLblRemoteTaskSummary.HitTest := False;
  FLblRemoteTaskSummary.Text := Tr('Main.UI.RemoteTaskSummaryPending', '正在等待远程同步任务...');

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
  FRemoteTaskListBox.Touch.InteractiveGestures := [];
end;

procedure TMainForm.CreateCloudTaskPanel;
begin
  if Assigned(FCloudTaskPanel) or not Assigned(LayoutRoot) then
    Exit;

  // 父容器必须是云端页签。本方法只在 CreateSyncTabs 之后被调用（FormCreate 与
  // EnsureCloudSyncPageCreated），不存在"页签还没建"的时序——MASTER-005 曾因页签
  // 漏建而回退到 LayoutRoot，面板挂错容器且不报错，所以这里不再保留兜底分支。
  FCloudTaskPanel := TRectangle.Create(Self);
  FCloudTaskPanel.Parent := FTabCloudSync;
  FCloudTaskPanel.Align := TAlignLayout.Client;
  FCloudTaskPanel.Stored := False;
  FCloudTaskPanel.XRadius := 12;
  FCloudTaskPanel.YRadius := 12;

  FLblCloudTaskTitle := TLabel.Create(Self);
  FLblCloudTaskTitle.Parent := FCloudTaskPanel;
  FLblCloudTaskTitle.Position.X := 18;
  FLblCloudTaskTitle.Position.Y := 14;
  FLblCloudTaskTitle.Width := 240;
  FLblCloudTaskTitle.Height := 24;
  FLblCloudTaskTitle.Stored := False;
  FLblCloudTaskTitle.StyledSettings := [];
  FLblCloudTaskTitle.HitTest := False;
  FLblCloudTaskTitle.Text := Tr('Main.UI.CloudTasksTitle', '网盘同步任务');

  FBtnCloudTaskRefresh := TButton.Create(Self);
  FBtnCloudTaskRefresh.Parent := FCloudTaskPanel;
  FBtnCloudTaskRefresh.Position.X := 568;
  FBtnCloudTaskRefresh.Position.Y := 12;
  FBtnCloudTaskRefresh.Width := 72;
  FBtnCloudTaskRefresh.Height := 28;
  FBtnCloudTaskRefresh.Stored := False;
  FBtnCloudTaskRefresh.Name := 'BtnCloudTaskRefresh';
  FBtnCloudTaskRefresh.Text := Tr('Buttons.Refresh', '刷新');
  FBtnCloudTaskRefresh.OnClick := HandleCloudTaskRefreshClick;

  FLblCloudTaskSummary := TLabel.Create(Self);
  FLblCloudTaskSummary.Parent := FCloudTaskPanel;
  FLblCloudTaskSummary.Position.X := 18;
  FLblCloudTaskSummary.Position.Y := 34;
  FLblCloudTaskSummary.Width := 760;
  FLblCloudTaskSummary.Height := 18;
  FLblCloudTaskSummary.Stored := False;
  FLblCloudTaskSummary.StyledSettings := [];
  FLblCloudTaskSummary.HitTest := False;
  FLblCloudTaskSummary.Text := Tr('Main.UI.CloudTaskSummaryPending', '正在等待网盘同步任务...');

  FCloudTaskListBox := TListBox.Create(Self);
  FCloudTaskListBox.Parent := FCloudTaskPanel;
  FCloudTaskListBox.Align := TAlignLayout.Client;
  FCloudTaskListBox.Margins.Left := 14;
  FCloudTaskListBox.Margins.Top := 58;
  FCloudTaskListBox.Margins.Right := 14;
  FCloudTaskListBox.Margins.Bottom := 10;
  FCloudTaskListBox.Stored := False;
  FCloudTaskListBox.ItemHeight := 58;
  FCloudTaskListBox.ShowScrollBars := True;
  FCloudTaskListBox.TabStop := False;
  FCloudTaskListBox.Touch.InteractiveGestures := [];

  // 新建入口与刷新按钮同在标题行；CreateCloudSyncButton 要求面板已存在
  CreateCloudSyncButton;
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
  FDeviceListBox.Touch.InteractiveGestures := [];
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
  if CanUseAgentService then
  begin
    if not FAgentSyncthingStatus.Valid then
      EnsureAgentSyncthingStatusLoaded;
    Exit(FAgentSyncthingStatus.Valid and FAgentSyncthingStatus.Running);
  end;

  Result := EnsureLocalSyncthingAPIReady(False, False) and
    Assigned(FLocalSyncthingAPI) and FLocalSyncthingAPI.IsRunning;
end;

function TMainForm.IsSyncthingServiceConnected: Boolean;
begin
  if CanUseAgentService then
  begin
    if not FAgentSyncthingStatus.Valid then
      EnsureAgentSyncthingStatusLoaded;
    Exit(FAgentSyncthingStatus.Valid and FAgentSyncthingStatus.Connected);
  end;

  Result := EnsureLocalSyncthingAPIReady(False, False) and
    Assigned(FLocalSyncthingAPI) and FLocalSyncthingAPI.Connected;
end;

function TMainForm.GetServiceHealthState: TServiceHealthState;
var
  DetailText: string;
begin
  if CanUseAgentService then
  begin
    if not FAgentSyncthingStatus.Valid then
      EnsureAgentSyncthingStatusLoaded;
  end
  else if not Assigned(FLocalSyncthingAPI) and not IsSyncthingServiceReachable then
    Exit(shPending);

  if IsSyncthingServiceConnected then
    Exit(shReady);

  if CanUseAgentService then
  begin
    if FAgentSyncthingStatus.Valid and not FAgentSyncthingStatus.Installed then
      Exit(shMissing);
  end;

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
      Result := Tr('Main.UI.ServiceStateMissing', '未找到');
    shStarting:
      Result := Tr('Main.UI.ServiceStateStarting', '启动中');
    shConnecting:
      Result := Tr('Main.UI.ServiceStateConnecting', '连接中');
    shApiError:
      Result := Tr('Main.UI.ServiceStateError', '需处理');
    shReady:
      Result := Tr('Main.UI.ServiceStateReady', '已就绪');
  else
    Result := Tr('Main.UI.ServiceStatePending', '待初始化');
  end;
end;

function TMainForm.GetServiceDiagnosticText: string;
begin
  Result := '';
  if CanUseAgentService then
  begin
    if not FAgentSyncthingStatus.Valid then
      EnsureAgentSyncthingStatusLoaded;
    if FAgentSyncthingStatus.Valid then
      Exit(Trim(FAgentSyncthingStatus.Detail));
    Exit;
  end;

  if Assigned(FLocalSyncthingAPI) then
    Exit(Trim(FLocalSyncthingAPI.LastError));
end;

function TMainForm.GetSnapshotTaskCount: Integer;
begin
  if CanUseAgentService then
  begin
    EnsureAgentLocalTasksLoaded;
    EnsureAgentRemoteTasksLoaded;
    EnsureAgentCloudTasksLoaded;
    Exit(GetAgentTotalTaskCount);
  end;
  Result := 0;
end;

function TMainForm.GetSnapshotOnlineDeviceCount: Integer;
var
  Device: TSTDevice;
  Devices: TObjectList<TSTDevice>;
begin
  Result := 0;
  if CanUseAgentService then
  begin
    // Keep status-bar and summary updates lightweight. Device refresh should
    // only happen during startup probing, when the machine tab is opened, or
    // after the user explicitly requests a refresh.
    if not Assigned(FAgentDevices) then
      Exit(FOnlineDeviceCount);

    for Device in FAgentDevices do
      if Assigned(Device) and Device.Connected and not IsLocalDevice(Device) then
        Inc(Result);
    if (Result = 0) and (FAgentDevicesTick = 0) then
      Result := FOnlineDeviceCount;
    Exit;
  end;

  Devices := GetLocalSyncthingDeviceSnapshot;
  try
    if not Assigned(Devices) then
      Exit;
    for Device in Devices do
      if Assigned(Device) and Device.Connected and not IsLocalDevice(Device) then
        Inc(Result);
  finally
    Devices.Free;
  end;
end;

function TMainForm.GetServiceHealthStateFromSnapshot: TServiceHealthState;
var
  DetailText: string;
begin
  if not FAgentSyncthingStatus.Valid then
    Exit(shPending);

  if FAgentSyncthingStatus.Connected then
    Exit(shReady);

  if not FAgentSyncthingStatus.Installed then
    Exit(shMissing);

  DetailText := AnsiLowerCase(Trim(FAgentSyncthingStatus.Detail));
  if (DetailText <> '') and
     ((Pos('api', DetailText) > 0) or
      (Pos('connection', DetailText) > 0) or
      (Pos('connect', DetailText) > 0) or
      (Pos('key', DetailText) > 0) or
      (Pos('refused', DetailText) > 0) or
      (Pos('timeout', DetailText) > 0) or
      (Pos('retry', DetailText) > 0)) then
    Exit(shApiError);

  if FAgentSyncthingStatus.Running then
    Exit(shConnecting);

  Result := shStarting;
end;

function TMainForm.GetServiceStateTextFromSnapshot: string;
begin
  case GetServiceHealthStateFromSnapshot of
    shMissing:
      Result := Tr('Main.UI.ServiceStateMissing', '未找到');
    shStarting:
      Result := Tr('Main.UI.ServiceStateStarting', '启动中');
    shConnecting:
      Result := Tr('Main.UI.ServiceStateConnecting', '连接中');
    shApiError:
      Result := Tr('Main.UI.ServiceStateError', '需处理');
    shReady:
      Result := Tr('Main.UI.ServiceStateReady', '已就绪');
  else
    Result := Tr('Main.UI.ServiceStatePending', '待初始化');
  end;
end;

function TMainForm.GetServiceDiagnosticTextFromSnapshot: string;
begin
  if FAgentSyncthingStatus.Valid then
    Exit(Trim(FAgentSyncthingStatus.Detail));

  if not FLastAgentServiceReady then
    Exit(Trim(FLastAgentServiceLog));

  Result := '';
end;

function TMainForm.GetSnapshotTaskCountFromSnapshot: Integer;
begin
  Result := GetAgentTotalTaskCount;
end;

function TMainForm.GetLocalDeviceIDFromSnapshot: string;
begin
  if FAgentSyncthingStatus.Valid then
    Exit(Trim(FAgentSyncthingStatus.LocalDeviceID));
  Result := '';
end;

function TMainForm.GetSnapshotOnlineDeviceCountFromSnapshot: Integer;
var
  Device: TSTDevice;
  LocalID: string;
begin
  Result := 0;
  LocalID := GetLocalDeviceIDFromSnapshot;
  if not Assigned(FAgentDevices) then
    Exit(FOnlineDeviceCount);

  for Device in FAgentDevices do
  begin
    if not Assigned(Device) or not Device.Connected then
      Continue;
    if (LocalID <> '') and SameText(Trim(Device.DeviceID), LocalID) then
      Continue;
    Inc(Result);
  end;

  if (Result = 0) and (FAgentDevicesTick = 0) then
    Result := FOnlineDeviceCount;
end;

function TMainForm.BuildProxyChainStatusText: string;
begin
  Result := Tr('Main.UI.ProxyChainDisabled', '链式代理: 未启用');
end;
function TMainForm.BuildProxyChainStatusTextFromSnapshot: string;
begin
  Result := Tr('Main.UI.ProxyChainDisabled', '链式代理: 未启用');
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
    ATitle := Tr('Main.UI.ServiceStartingTitle', '正在准备机器列表');
    AHint := Tr('Main.UI.ServiceStartingHint',
      '这里用于显示机器和设备状态。后台服务仍在启动，准备好后会自动加载。');
    Exit;
  end;

  if HealthState = shMissing then
  begin
    ATitle := Tr('Main.UI.ServiceMissingTitle', '暂时无法显示机器列表');
    AHint := Tr('Main.UI.ServiceMissingHint',
      '尚未找到 Syncthing。这里用于显示机器列表，请到设置中检查服务路径。');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', '原因: %s', [DetailText]);
    Exit;
  end;

  if HealthState = shApiError then
  begin
    ATitle := Tr('Main.UI.ServiceApiErrorTitle', '设备服务需要处理');
    AHint := Tr('Main.UI.ServiceApiErrorHint',
      'Syncthing 已启动，但 DeepSync 尚未完成 API 连接。请到设置中检查 API 地址、配置目录与密钥。');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', '原因: %s', [DetailText]);
    Exit;
  end;

  if HealthState = shConnecting then
  begin
    ATitle := Tr('Main.UI.ServiceConnectingTitle', '正在连接机器列表');
    AHint := Tr('Main.UI.ServiceConnectingHint',
      '设备服务已启动，DeepSync 正在连接它。连接完成后，这里会显示机器列表。');
    if DetailText <> '' then
      AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', '原因: %s', [DetailText]);
    Exit;
  end;

  ATitle := Tr('Main.UI.ServiceStartingTitle', '正在准备机器列表');
  AHint := Tr('Main.UI.ServiceStartingHint',
    '这里用于显示机器和设备状态。后台服务仍在启动，准备好后会自动加载。');
  if DetailText <> '' then
    AHint := AHint + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', '原因: %s', [DetailText]);
end;

function TMainForm.GetLocalDeviceID: string;
begin
  Result := '';
  if CanUseAgentService then
  begin
    if not FAgentSyncthingStatus.Valid then
      EnsureAgentSyncthingStatusLoaded;
    if FAgentSyncthingStatus.Valid and (Trim(FAgentSyncthingStatus.LocalDeviceID) <> '') then
      Exit(Trim(FAgentSyncthingStatus.LocalDeviceID));
  end;

  if EnsureLocalSyncthingAPIReady(CanUseAgentService, False) and
     Assigned(FLocalSyncthingAPI) then
    Exit(Trim(FLocalSyncthingAPI.SystemStatus.MyID));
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

procedure TMainForm.InjectLocalDevice(ADevices: TObjectList<TSTDevice>);
var
  LocalID: string;
  Device: TSTDevice;
begin
  if not Assigned(ADevices) then
    Exit;

  LocalID := GetLocalDeviceID;
  if LocalID = '' then
    Exit;

  // Check if already present
  for Device in ADevices do
    if SameText(Trim(Device.DeviceID), LocalID) then
      Exit;

  Device := TSTDevice.Create;
  Device.DeviceID := LocalID;
  Device.Name := Tr('Main.UI.DeviceLocalName', 'This Computer');
  Device.Connected := True;
  Device.ConnectionState := csConnected;
  Device.Compression := 'metadata';
  Device.Introducer := False;
  ADevices.Insert(0, Device);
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
    StatusText := Tr('Main.UI.DeviceOnline', '在线')
  else if ADevice.Paused then
    StatusText := Tr('Main.UI.DevicePaused', '已暂停')
  else
    StatusText := Tr('Main.UI.DeviceOffline', '离线');

  if IsLocalDevice(ADevice) then
    StatusText := StatusText + ' (' + Tr('Main.UI.DeviceLocal', '本机') + ')';

  Card.SetDeviceInfo(ADevice.DeviceID, ADevice.Name, 'computer', StatusText);
  Card.ActionsEnabled := ADevice.DeviceID <> '';
  Card.SyncEnabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  Card.OnSyncClick := HandleCardSyncClick;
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
  BtnSync: TButton;
  BtnCopyID: TButton;
  BtnDelete: TButton;
  StatusText: string;
begin
  if not Assigned(FDeviceListBox) then
    Exit;

  if ADevice.Connected then
    StatusText := Tr('Main.UI.DeviceOnline', '在线')
  else if ADevice.Paused then
    StatusText := Tr('Main.UI.DevicePaused', '已暂停')
  else
    StatusText := Tr('Main.UI.DeviceOffline', '离线');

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
  if IsLocalDevice(ADevice) then
    NameLabel.Text := ADevice.Name + ' (' + Tr('Main.UI.DeviceLocal', '本机') + ')'
  else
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
    DetailLabel.Text := Tr('Main.UI.DevicePending', '待处理');
  DetailLabel.HitTest := False;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 396;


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


  BtnCopyID := TButton.Create(Item);
  BtnCopyID.Parent := ButtonLayout;
  BtnCopyID.Position.X := 244;
  BtnCopyID.Position.Y := 28;
  BtnCopyID.Width := 72;
  BtnCopyID.Height := 26;
  BtnCopyID.Text := Tr('Main.UI.CopyDeviceID', '复制ID');
  BtnCopyID.TagString := ADevice.DeviceID;
  BtnCopyID.Hint := Tr('Main.UI.CopyDeviceIDHint', '复制这台机器的设备 ID');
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
  BtnDelete.Text := Tr('Common.Delete', '删除');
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

  Devices := nil;

  if CanUseAgentService then
  begin
    if not EnsureAgentSyncthingStatusLoaded then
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

    if EnsureAgentDevicesLoaded then
      Devices := CloneDeviceListForUI(FAgentDevices);
  end
  else
  begin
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

    try
      Devices := GetLocalSyncthingDeviceSnapshot;
    except
      on E: Exception do
      begin
        Devices := nil;
        Log(TrFmt('Main.UI.DeviceListReadFailedFmt', 'Failed to load device list: %s', [E.Message]), 2);
      end;
    end;
  end;

  // Inject local device into the list — Syncthing /rest/config/devices never
  // returns the local machine, only configured peers.  Without this the local
  // machine is invisible in the device list even when Syncthing is healthy.
  if Assigned(Devices) then
    InjectLocalDevice(Devices);

  try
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
      DevicesToKeep.Add(Device.DeviceID);
      if Device.Connected and not IsLocalDevice(Device) then
        Inc(FOnlineDeviceCount);

      if FDeviceViewMode = dvmCards then
      begin
        if FDeviceCardMap.TryGetValue(Device.DeviceID, ExistingCard) then
        begin
          // Update existing card status
          var StatusText: string;
          if Device.Connected then StatusText := Tr('Main.UI.DeviceOnline', '在线')
          else if Device.Paused then StatusText := Tr('Main.UI.DevicePaused', '已暂停')
          else StatusText := Tr('Main.UI.DeviceOffline', '离线');
          ExistingCard.SetDeviceInfo(Device.DeviceID, Device.Name, 'computer', StatusText);
          ExistingCard.ActionsEnabled := Device.DeviceID <> '';
          ExistingCard.SyncEnabled := (Device.DeviceID <> '') and Device.Connected;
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

procedure TMainForm.ClearCloudTaskList;
begin
  if Assigned(FCloudTaskListBox) then
    FCloudTaskListBox.Clear;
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

procedure TMainForm.AddCloudTaskListPlaceholder(const AText: string);
var
  Item: TListBoxItem;
  LabelCtrl: TLabel;
begin
  if not Assigned(FCloudTaskListBox) then
    Exit;

  Item := TListBoxItem.Create(FCloudTaskListBox);
  Item.Parent := FCloudTaskListBox;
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
    Exit(Tr('Main.UI.TaskStatusUnknown', '未知'));

  case ATask.Status of
    otsRunning:
      begin
        if ATask.LocalTaskData.SyncMode = 1 then
        begin
          if ATask.RuntimePhase = otrpPreparing then
            Result := Tr('Main.UI.TaskPreparingRealtime', '正在建立监听并准备首次扫描')
          else if ATask.RuntimePhase = otrpWatchingAndScanning then
          begin
            if (ATask.Progress > 0) and (ATask.Progress < 100) then
              Result := TrFmt('Main.UI.TaskWatchingAndScanFmt',
                '已建立监听，首次扫描 %.0f%%', [ATask.Progress])
            else
              Result := Tr('Main.UI.TaskWatchingAndScan',
                '已建立监听，后台仍在首次扫描');
          end
          else if (ATask.Progress > 0) and (ATask.Progress < 100) then
          begin
            if Trim(ATask.CurrentFile) <> '' then
              Result := TrFmt('Main.UI.TaskSyncingFmt', '同步中 %.0f%%', [ATask.Progress])
            else
              Result := TrFmt('Main.UI.TaskInitialScanFmt', '首次扫描 %.0f%%', [ATask.Progress]);
          end
          else if ATask.LastSync > 0 then
            Result := Tr('Main.UI.TaskWatching', '监听中，等待文件变化')
          else
            Result := Tr('Main.UI.TaskPreparingRealtime', '正在建立监听并准备首次扫描');
        end
        else
          Result := TrFmt('Main.UI.TaskRunningFmt', '运行中 %.0f%%', [ATask.Progress]);
      end;
    otsPaused:
      Result := Tr('Main.UI.TaskPaused', '已暂停');
    otsComplete:
      Result := Tr('Main.UI.TaskCompleted', '已完成');
    otsError:
      Result := Tr('Main.UI.TaskError', '错误');
  else
    Result := Tr('Main.UI.TaskIdle', '待机');
  end;
end;

class function TMainForm.GetTaskLastSyncText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskNeverSynced', '尚未完成同步'));

  if ATask.LastSync > 0 then
    Result := TrFmt('Main.UI.TaskLastSyncFmt', '最近同步 %s',
      [FormatDateTime('yyyy-mm-dd hh:nn', ATask.LastSync)])
  else
    Result := Tr('Main.UI.TaskNeverSynced', '尚未完成同步');
end;

function TMainForm.BuildLocalTaskStatusText(ATask: TOmniTask): string;
begin
  Result := GetTaskStatusText(ATask) + ' | ' + GetTaskLastSyncText(ATask);

  if not Assigned(ATask) then
    Exit;

  if (ATask.Status = otsRunning) and (ATask.LocalTaskData.SyncMode = 1) and
     (FAgentLocalTasksUpdatedAt > 0) and
     ((ATask.LastSync <= 0) or
      (MinutesBetween(FAgentLocalTasksUpdatedAt, ATask.LastSync) >= 1)) then
    Result := Result + ' | ' + TrFmt('Main.UI.TaskStateRefreshedFmt',
      '刷新 %s', [FormatDateTime('hh:nn', FAgentLocalTasksUpdatedAt)]);

  if (ATask.RuntimePhase = otrpWatchingAndScanning) and (ATask.WatcherHealthText <> '') then
  begin
    if ATask.WatcherHealthText.StartsWith('polling-fallback') then
      Result := Result + ' | ' + Tr('Main.UI.WatcherPollingFallback', '已回退轮询')
    else if ATask.WatcherHealthText.StartsWith('inactive') then
      Result := Result + ' | ' + Tr('Main.UI.WatcherInactive', '监听已失联')
    else if ATask.WatcherHealthText.StartsWith('monitoring') then
      Result := Result + ' | ' + Tr('Main.UI.WatcherMonitoring', '空闲监听');
  end;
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
      '还没有局域网同步任务。点击“增加局域网同步”创建第一个任务。'));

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
    '共 %d 个任务 | 运行 %d | 暂停 %d | 错误 %d',
    [Length(ATasks), RunningCount, PausedCount, ErrorCount]);

  if Assigned(FocusTask) then
  begin
    FocusText := GetTaskStatusText(FocusTask);
    if Trim(FocusTask.CurrentFile) <> '' then
      FocusText := FocusText + ' | ' + TrFmt('Main.UI.TaskCurrentFileFmt',
        '文件: %s', [GetTaskDisplayFileName(FocusTask.CurrentFile)])
    else
      FocusText := FocusText + ' | ' + GetTaskLastSyncText(FocusTask);
    Result := Result + ' | ' + TrFmt('Main.UI.TaskSummaryFocusFmt',
      '当前关注: %s - %s', [FocusTask.Name, FocusText]);
  end;
end;

class function TMainForm.GetLocalTaskModeText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskModeUnknown', '未知'));

  if ATask.LocalTaskData.SyncMode = 1 then
    Result := T('SyncMode.Realtime')
  else
    Result := T('SyncMode.Manual');

  if (Result = '') or SameText(Result, 'SyncMode.Realtime') then
    Result := Tr('Main.UI.TaskModeRealtime', '实时')
  else if SameText(Result, 'SyncMode.Manual') then
    Result := Tr('Main.UI.TaskModeManual', '手动');
end;

class function TMainForm.GetLocalTaskDirectionText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskDirectionUnknown', '未知'));

  case ATask.LocalTaskData.SyncDirection of
    1: Result := T('LocalTask.DirectionReverse');
    2: Result := T('LocalTask.DirectionTwoWay');
  else
    Result := T('LocalTask.DirectionOneWay');
  end;

  if (Result = '') or SameText(Result, 'LocalTask.DirectionOneWay') then
    Result := Tr('Main.UI.TaskDirectionOneWay', '单向')
  else if SameText(Result, 'LocalTask.DirectionReverse') then
    Result := Tr('Main.UI.TaskDirectionReverse', '反向')
  else if SameText(Result, 'LocalTask.DirectionTwoWay') then
    Result := Tr('Main.UI.TaskDirectionTwoWay', '双向');
end;

class function TMainForm.GetCloudStorageTypeText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskModeUnknown', '未知'));

  case ATask.CloudTaskData.StorageType of
    cstS3:
      Result := T('CloudTask.ProviderS3Compatible');
    cstAliyunDrive:
      Result := T('CloudTask.ProviderAliyunDrive');
    cstOneDrive:
      Result := T('CloudTask.ProviderOneDrive');
    cstBaiduPan:
      Result := T('CloudTask.ProviderBaiduPan');
    cstGoogleDrive:
      Result := T('CloudTask.ProviderGoogleDrive');
    cstWebDAV:
      Result := T('CloudTask.ProviderWebDAV');
  else
    Result := T('CloudTask.ProviderS3Compatible');
  end;

  // 与 NewCloudTaskForm 的 combo 文案同一批键，缺 key 时回退中文默认值
  if (Result = '') or SameText(Result, 'CloudTask.ProviderS3Compatible') then
    Result := Tr('CloudTask.ProviderS3Compatible', 'S3 / OSS / COS')
  else if SameText(Result, 'CloudTask.ProviderAliyunDrive') then
    Result := Tr('CloudTask.ProviderAliyunDrive', '阿里云盘')
  else if SameText(Result, 'CloudTask.ProviderOneDrive') then
    Result := Tr('CloudTask.ProviderOneDrive', 'OneDrive')
  else if SameText(Result, 'CloudTask.ProviderBaiduPan') then
    Result := Tr('CloudTask.ProviderBaiduPan', '百度网盘')
  else if SameText(Result, 'CloudTask.ProviderGoogleDrive') then
    Result := Tr('CloudTask.ProviderGoogleDrive', 'Google Drive')
  else if SameText(Result, 'CloudTask.ProviderWebDAV') then
    Result := Tr('CloudTask.ProviderWebDAV', 'WebDAV');
end;

class function TMainForm.GetCloudTaskDirectionText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskDirectionUnknown', '未知'));

  case ATask.CloudTaskData.Direction of
    ctdUpload: Result := T('CloudTask.DirectionUpload');
    ctdDownload: Result := T('CloudTask.DirectionDownload');
  else
    Result := T('CloudTask.DirectionBidirectional');
  end;

  if (Result = '') or SameText(Result, 'CloudTask.DirectionUpload') then
    Result := Tr('CloudTask.DirectionUpload', '上传到云端')
  else if SameText(Result, 'CloudTask.DirectionDownload') then
    Result := Tr('CloudTask.DirectionDownload', '从云端下载')
  else if SameText(Result, 'CloudTask.DirectionBidirectional') then
    Result := Tr('CloudTask.DirectionBidirectional', '双向同步');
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
  Item.TagString := ATask.ID;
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
  NameLabel.Name := 'LblTaskName';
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
  PathLabel.Name := 'LblTaskPath';
  PathLabel.WordWrap := False;
  PathText := TrFmt('Main.UI.TaskPathFmt', '来源: %s -> 目标: %s', [ATask.SourcePath, ATask.TargetPath]);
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
  MetaLabel.Name := 'LblTaskMeta';
  MetaText := TrFmt('Main.UI.TaskMetaFmt', '%s | %s', [GetLocalTaskModeText(ATask), GetLocalTaskDirectionText(ATask)]);
  if Trim(ATask.CurrentFile) <> '' then
    MetaText := MetaText + ' | ' +
      TrFmt('Main.UI.TaskCurrentFileFmt', '文件: %s', [ExtractFileName(ATask.CurrentFile)]);
  MetaLabel.Text := MetaText;
  MetaLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Position.X := 206;
  StatusLabel.Position.Y := 6;
  StatusLabel.Width := 250;
  StatusLabel.Height := 14;
  StatusLabel.StyledSettings := [];
  StatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  StatusLabel.TextSettings.Font.Size := 9;
  StatusLabel.TextSettings.HorzAlign := TTextAlign.Trailing;
  StatusLabel.Name := 'LblTaskStatus';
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
  StatusLabel.Hint := StatusText;
  StatusLabel.ShowHint := True;
  StatusLabel.HitTest := False;
  StatusLabel.AutoSize := False;
  StatusLabel.TextSettings.Trimming := TTextTrimming.None;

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
  BtnOpenTarget.Text := Tr('Main.UI.OpenTarget', '目标');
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
  BtnOpenSource.Text := Tr('Main.UI.OpenSource', '来源');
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
  BtnDelete.Text := Tr('Common.Delete', '删除');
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
  BtnEdit.Text := Tr('Common.Edit', '编辑');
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
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  BtnToggle.HitTest := True;
  BtnToggle.Cursor := crHandPoint;
  BtnToggle.Hint := Tr('Main.UI.ToggleTaskHint', 'Start or pause this local sync task');
  BtnToggle.ShowHint := True;
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := AToggleHandler;
  Result := Item;
end;

procedure TMainForm.AddLocalTaskListItem(ATask: TOmniTask);
var
  Item: TListBoxItem;
begin
  Item := BuildLocalTaskListItem(Self, FTaskListBox, ATask,
    HandleLocalTaskOpenSourceClick,
    HandleLocalTaskOpenTargetClick,
    HandleLocalTaskToggleClick,
    HandleLocalTaskEditClick,
    HandleLocalTaskDeleteClick);
  UpdateLocalTaskListItem(Item, ATask);
end;

procedure TMainForm.UpdateLocalTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
var
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  BtnOpenSource: TButton;
  BtnOpenTarget: TButton;
  BtnToggle: TButton;
  BtnEdit: TButton;
  BtnDelete: TButton;
  PathText: string;
  MetaText: string;
  StatusText: string;
begin
  if not Assigned(AItem) or not Assigned(ATask) then
    Exit;

  AItem.TagString := ATask.ID;

  NameLabel := AItem.FindComponent('LblTaskName') as TLabel;
  PathLabel := AItem.FindComponent('LblTaskPath') as TLabel;
  MetaLabel := AItem.FindComponent('LblTaskMeta') as TLabel;
  StatusLabel := AItem.FindComponent('LblTaskStatus') as TLabel;
  BtnOpenSource := AItem.FindComponent('BtnOpenSource') as TButton;
  BtnOpenTarget := AItem.FindComponent('BtnOpenTarget') as TButton;
  BtnToggle := AItem.FindComponent('BtnToggle') as TButton;
  BtnEdit := AItem.FindComponent('BtnEdit') as TButton;
  BtnDelete := AItem.FindComponent('BtnDelete') as TButton;

  if Assigned(NameLabel) then
    NameLabel.Text := ATask.Name;

  PathText := TrFmt('Main.UI.TaskPathFmt', '来源: %s -> 目标: %s',
    [ATask.SourcePath, ATask.TargetPath]);
  if Assigned(PathLabel) then
  begin
    PathLabel.Text := PathText;
    PathLabel.Hint := PathText;
  end;

  MetaText := TrFmt('Main.UI.TaskMetaFmt', '%s | %s',
    [GetLocalTaskModeText(ATask), GetLocalTaskDirectionText(ATask)]);
  if Trim(ATask.CurrentFile) <> '' then
    MetaText := MetaText + ' | ' +
      TrFmt('Main.UI.TaskCurrentFileFmt', '文件: %s',
        [GetTaskDisplayFileName(ATask.CurrentFile)]);
  if Assigned(MetaLabel) then
    MetaLabel.Text := MetaText;

  StatusText := BuildLocalTaskStatusText(ATask);
  if Assigned(StatusLabel) then
  begin
    case ATask.Status of
      otsRunning: StatusLabel.TextSettings.FontColor := $FF16A34A;
      otsPaused: StatusLabel.TextSettings.FontColor := $FFF59E0B;
      otsError: StatusLabel.TextSettings.FontColor := $FFDC2626;
    else
      StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
    end;
    StatusLabel.Text := StatusText;
    StatusLabel.Hint := StatusText;
    StatusLabel.ShowHint := True;
  end;

  if Assigned(BtnOpenSource) then
    BtnOpenSource.TagString := ATask.SourcePath;
  if Assigned(BtnOpenTarget) then
    BtnOpenTarget.TagString := ATask.TargetPath;
  if Assigned(BtnToggle) then
  begin
    BtnToggle.TagString := ATask.ID;
    if ATask.Status = otsRunning then
      BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
    else
      BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  end;
  if Assigned(BtnEdit) then
    BtnEdit.TagString := ATask.ID;
  if Assigned(BtnDelete) then
    BtnDelete.TagString := ATask.ID;
end;

function TMainForm.TryRefreshLocalTaskListInPlace(const ATasks: TArray<TOmniTask>): Boolean;
var
  I: Integer;
  Item: TListBoxItem;
begin
  Result := False;
  if not Assigned(FTaskListBox) then
    Exit;

  if FTaskListBox.Count <> Length(ATasks) then
    Exit;

  for I := 0 to High(ATasks) do
  begin
    if not (FTaskListBox.ListItems[I] is TListBoxItem) then
      Exit;
    Item := TListBoxItem(FTaskListBox.ListItems[I]);
    if not SameText(Item.TagString, ATasks[I].ID) then
      Exit;
  end;

  FTaskListBox.BeginUpdate;
  try
    for I := 0 to High(ATasks) do
      UpdateLocalTaskListItem(TListBoxItem(FTaskListBox.ListItems[I]), ATasks[I]);
  finally
    FTaskListBox.EndUpdate;
  end;
  Result := True;
end;

function TMainForm.TryRefreshRemoteTaskListInPlace(
  const ATasks: TArray<TOmniTask>): Boolean;
var
  I: Integer;
  Item: TListBoxItem;
begin
  Result := False;
  if not Assigned(FRemoteTaskListBox) then
    Exit;

  if FRemoteTaskListBox.Count <> Length(ATasks) then
    Exit;

  for I := 0 to High(ATasks) do
  begin
    if not (FRemoteTaskListBox.ListItems[I] is TListBoxItem) then
      Exit;
    Item := TListBoxItem(FRemoteTaskListBox.ListItems[I]);
    if not SameText(Item.TagString, ATasks[I].ID) then
      Exit;
  end;

  FRemoteTaskListBox.BeginUpdate;
  try
    for I := 0 to High(ATasks) do
      UpdateRemoteTaskListItem(TListBoxItem(FRemoteTaskListBox.ListItems[I]),
        ATasks[I]);
  finally
    FRemoteTaskListBox.EndUpdate;
  end;
  Result := True;
end;

function TMainForm.TryRefreshCloudTaskListInPlace(
  const ATasks: TArray<TOmniTask>): Boolean;
var
  I: Integer;
  Item: TListBoxItem;
begin
  Result := False;
  if not Assigned(FCloudTaskListBox) then
    Exit;

  if FCloudTaskListBox.Count <> Length(ATasks) then
    Exit;

  for I := 0 to High(ATasks) do
  begin
    if not (FCloudTaskListBox.ListItems[I] is TListBoxItem) then
      Exit;
    Item := TListBoxItem(FCloudTaskListBox.ListItems[I]);
    if not SameText(Item.TagString, ATasks[I].ID) then
      Exit;
  end;

  FCloudTaskListBox.BeginUpdate;
  try
    for I := 0 to High(ATasks) do
      UpdateCloudTaskListItem(TListBoxItem(FCloudTaskListBox.ListItems[I]),
        ATasks[I]);
  finally
    FCloudTaskListBox.EndUpdate;
  end;
  Result := True;
end;

procedure TMainForm.AddRemoteTaskListItem(ATask: TOmniTask);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  ButtonLayout: TLayout;
  BtnOpenFolder: TButton;
  BtnToggle: TButton;
  BtnDelete: TButton;
  LocalPath: string;
  PathText: string;
  MetaText: string;
  StatusText: string;
begin
  if not Assigned(FRemoteTaskListBox) or not Assigned(ATask) then
    Exit;

  Item := TListBoxItem.Create(FRemoteTaskListBox);
  Item.Parent := FRemoteTaskListBox;
  Item.Height := 52;
  Item.Selectable := False;
  Item.StyledSettings := [];
  Item.TagString := ATask.ID;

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
  NameLabel.Name := 'LblRemoteTaskName';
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
  PathLabel.Name := 'LblRemoteTaskPath';
  PathLabel.Position.X := 12;
  PathLabel.Position.Y := 21;
  PathLabel.Width := 280;
  PathLabel.Height := 14;
  PathLabel.StyledSettings := [];
  PathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  PathLabel.TextSettings.Font.Size := 9;
  PathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  LocalPath := Trim(ATask.RemoteTaskData.LocalPath);
  if LocalPath = '' then
    LocalPath := Trim(ATask.SourcePath);
  PathText := TrFmt('Main.UI.RemoteTaskPathFmt', '本地目录: %s', [LocalPath]);
  PathLabel.Text := PathText;
  PathLabel.Hint := PathText;
  PathLabel.ShowHint := True;
  PathLabel.HitTest := False;

  MetaLabel := TLabel.Create(Item);
  MetaLabel.Parent := Bg;
  MetaLabel.Name := 'LblRemoteTaskMeta';
  MetaLabel.Position.X := 12;
  MetaLabel.Position.Y := 35;
  MetaLabel.Width := 280;
  MetaLabel.Height := 12;
  MetaLabel.StyledSettings := [];
  MetaLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  MetaLabel.TextSettings.Font.Size := 9;
  MetaLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  MetaText := TrFmt('Main.UI.RemoteTaskFolderFmt', '共享标识: %s',
    [ATask.RemoteTaskData.FolderID]);
  if Trim(ATask.RemoteTaskData.FolderLabel) <> '' then
    MetaText := Trim(ATask.RemoteTaskData.FolderLabel) + ' | ' + MetaText;
  MetaText := MetaText + ' | ' + TrFmt('Main.UI.RemoteTaskDeviceCountFmt', '设备 %d',
    [Length(ATask.RemoteTaskData.DeviceIDs)]);
  MetaLabel.Text := MetaText;
  MetaLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Name := 'LblRemoteTaskStatus';
  StatusLabel.Position.X := 206;
  StatusLabel.Position.Y := 6;
  StatusLabel.Width := 250;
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
  StatusText := GetTaskStatusText(ATask) + ' | ' + GetTaskLastSyncText(ATask);
  StatusLabel.Text := StatusText;
  StatusLabel.HitTest := False;
  StatusLabel.AutoSize := False;
  StatusLabel.TextSettings.Trimming := TTextTrimming.None;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 162;

  BtnOpenFolder := TButton.Create(Item);
  BtnOpenFolder.Parent := ButtonLayout;
  BtnOpenFolder.Name := 'BtnRemoteOpenFolder';
  BtnOpenFolder.Position.X := 0;
  BtnOpenFolder.Position.Y := 14;
  BtnOpenFolder.Width := 50;
  BtnOpenFolder.Height := 22;
  BtnOpenFolder.Text := Tr('Main.UI.OpenFolder', '目录');
  BtnOpenFolder.TagString := LocalPath;
  BtnOpenFolder.OnClick := HandleRemoteTaskOpenFolderClick;
  BtnOpenFolder.HitTest := True;
  BtnOpenFolder.Cursor := crHandPoint;
  BtnOpenFolder.Hint := Tr('Main.UI.OpenRemoteFolderHint', '打开这个远程同步任务在本机的文件夹');
  BtnOpenFolder.ShowHint := True;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Name := 'BtnRemoteDelete';
  BtnDelete.Position.X := 112;
  BtnDelete.Position.Y := 14;
  BtnDelete.Width := 50;
  BtnDelete.Height := 22;
  BtnDelete.Text := Tr('Common.Delete', '删除');
  BtnDelete.TagString := ATask.ID;
  BtnDelete.OnClick := HandleRemoteTaskDeleteClick;
  BtnDelete.HitTest := True;
  BtnDelete.Cursor := crHandPoint;

  BtnToggle := TButton.Create(Item);
  BtnToggle.Parent := ButtonLayout;
  BtnToggle.Name := 'BtnRemoteToggle';
  BtnToggle.Position.X := 56;
  BtnToggle.Position.Y := 14;
  BtnToggle.Width := 50;
  BtnToggle.Height := 22;
  if ATask.Status = otsRunning then
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := HandleRemoteTaskToggleClick;
  BtnToggle.HitTest := True;
  BtnToggle.Cursor := crHandPoint;
end;

procedure TMainForm.UpdateRemoteTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
var
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  BtnOpenFolder: TButton;
  BtnToggle: TButton;
  BtnDelete: TButton;
  LocalPath: string;
  PathText: string;
  MetaText: string;
  StatusText: string;
begin
  if not Assigned(AItem) or not Assigned(ATask) then
    Exit;

  AItem.TagString := ATask.ID;

  NameLabel := AItem.FindComponent('LblRemoteTaskName') as TLabel;
  PathLabel := AItem.FindComponent('LblRemoteTaskPath') as TLabel;
  MetaLabel := AItem.FindComponent('LblRemoteTaskMeta') as TLabel;
  StatusLabel := AItem.FindComponent('LblRemoteTaskStatus') as TLabel;
  BtnOpenFolder := AItem.FindComponent('BtnRemoteOpenFolder') as TButton;
  BtnToggle := AItem.FindComponent('BtnRemoteToggle') as TButton;
  BtnDelete := AItem.FindComponent('BtnRemoteDelete') as TButton;

  if Assigned(NameLabel) then
    NameLabel.Text := ATask.Name;

  LocalPath := Trim(ATask.RemoteTaskData.LocalPath);
  if LocalPath = '' then
    LocalPath := Trim(ATask.SourcePath);
  PathText := TrFmt('Main.UI.RemoteTaskPathFmt', '本地目录: %s', [LocalPath]);
  if Assigned(PathLabel) then
  begin
    PathLabel.Text := PathText;
    PathLabel.Hint := PathText;
  end;

  MetaText := TrFmt('Main.UI.RemoteTaskFolderFmt', '共享标识: %s',
    [ATask.RemoteTaskData.FolderID]);
  if Trim(ATask.RemoteTaskData.FolderLabel) <> '' then
    MetaText := Trim(ATask.RemoteTaskData.FolderLabel) + ' | ' + MetaText;
  MetaText := MetaText + ' | ' + TrFmt('Main.UI.RemoteTaskDeviceCountFmt',
    '设备 %d', [Length(ATask.RemoteTaskData.DeviceIDs)]);
  if Assigned(MetaLabel) then
    MetaLabel.Text := MetaText;

  StatusText := GetTaskStatusText(ATask) + ' | ' + GetTaskLastSyncText(ATask);
  if Assigned(StatusLabel) then
  begin
    case ATask.Status of
      otsRunning: StatusLabel.TextSettings.FontColor := $FF16A34A;
      otsPaused: StatusLabel.TextSettings.FontColor := $FFF59E0B;
      otsError: StatusLabel.TextSettings.FontColor := $FFDC2626;
    else
      StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
    end;
    StatusLabel.Text := StatusText;
  end;

  if Assigned(BtnOpenFolder) then
    BtnOpenFolder.TagString := LocalPath;
  if Assigned(BtnToggle) then
  begin
    BtnToggle.TagString := ATask.ID;
    if ATask.Status = otsRunning then
      BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
    else
      BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  end;
  if Assigned(BtnDelete) then
    BtnDelete.TagString := ATask.ID;
end;

procedure TMainForm.AddCloudTaskListItem(ATask: TOmniTask);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  ButtonLayout: TLayout;
  BtnOpenFolder: TButton;
  BtnToggle: TButton;
  BtnEdit: TButton;
  BtnDelete: TButton;
  LocalPath: string;
  RemoteText: string;
  PathText: string;
  MetaText: string;
  StatusText: string;
begin
  if not Assigned(FCloudTaskListBox) or not Assigned(ATask) then
    Exit;

  Item := TListBoxItem.Create(FCloudTaskListBox);
  Item.Parent := FCloudTaskListBox;
  Item.Height := 52;
  Item.Selectable := False;
  Item.StyledSettings := [];
  Item.TagString := ATask.ID;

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
  NameLabel.Name := 'LblCloudTaskName';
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
  PathLabel.Name := 'LblCloudTaskPath';
  PathLabel.Position.X := 12;
  PathLabel.Position.Y := 21;
  PathLabel.Width := 280;
  PathLabel.Height := 14;
  PathLabel.StyledSettings := [];
  PathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  PathLabel.TextSettings.Font.Size := 9;
  PathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  LocalPath := Trim(ATask.CloudTaskData.LocalPath);
  if LocalPath = '' then
    LocalPath := Trim(ATask.SourcePath);
  PathText := TrFmt('Main.UI.RemoteTaskPathFmt', '本地目录: %s', [LocalPath]);
  PathLabel.Text := PathText;
  PathLabel.Hint := PathText;
  PathLabel.ShowHint := True;
  PathLabel.HitTest := False;

  MetaLabel := TLabel.Create(Item);
  MetaLabel.Parent := Bg;
  MetaLabel.Name := 'LblCloudTaskMeta';
  MetaLabel.Position.X := 12;
  MetaLabel.Position.Y := 35;
  MetaLabel.Width := 280;
  MetaLabel.Height := 12;
  MetaLabel.StyledSettings := [];
  MetaLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  MetaLabel.TextSettings.Font.Size := 9;
  MetaLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  RemoteText := Trim(ATask.CloudTaskData.RemoteBucketOrDrive);
  if RemoteText = '' then
    RemoteText := Trim(ATask.CloudTaskData.RemotePath);
  MetaText := GetCloudStorageTypeText(ATask) + ' | ' +
    GetCloudTaskDirectionText(ATask) + ' | ' +
    TrFmt('Main.UI.CloudTaskRemoteFmt', '远程: %s', [RemoteText]);
  MetaLabel.Text := MetaText;
  MetaLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Name := 'LblCloudTaskStatus';
  StatusLabel.Position.X := 206;
  StatusLabel.Position.Y := 6;
  StatusLabel.Width := 250;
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
  StatusText := GetTaskStatusText(ATask) + ' | ' + GetTaskLastSyncText(ATask);
  StatusLabel.Text := StatusText;
  StatusLabel.Hint := StatusText;
  StatusLabel.ShowHint := True;
  StatusLabel.HitTest := False;
  StatusLabel.AutoSize := False;
  StatusLabel.TextSettings.Trimming := TTextTrimming.None;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 212;

  BtnOpenFolder := TButton.Create(Item);
  BtnOpenFolder.Parent := ButtonLayout;
  BtnOpenFolder.Name := 'BtnCloudOpenFolder';
  BtnOpenFolder.Position.X := 0;
  BtnOpenFolder.Position.Y := 14;
  BtnOpenFolder.Width := 50;
  BtnOpenFolder.Height := 22;
  BtnOpenFolder.Text := Tr('Main.UI.OpenFolder', '目录');
  BtnOpenFolder.TagString := LocalPath;
  BtnOpenFolder.OnClick := HandleCloudTaskOpenFolderClick;
  BtnOpenFolder.HitTest := True;
  BtnOpenFolder.Cursor := crHandPoint;
  BtnOpenFolder.Hint := Tr('Main.UI.OpenRemoteFolderHint', '打开这个远程同步任务在本机的文件夹');
  BtnOpenFolder.ShowHint := True;

  BtnToggle := TButton.Create(Item);
  BtnToggle.Parent := ButtonLayout;
  BtnToggle.Name := 'BtnCloudToggle';
  BtnToggle.Position.X := 56;
  BtnToggle.Position.Y := 14;
  BtnToggle.Width := 50;
  BtnToggle.Height := 22;
  if ATask.Status = otsRunning then
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := HandleCloudTaskToggleClick;
  BtnToggle.HitTest := True;
  BtnToggle.Cursor := crHandPoint;

  BtnEdit := TButton.Create(Item);
  BtnEdit.Parent := ButtonLayout;
  BtnEdit.Name := 'BtnCloudEdit';
  BtnEdit.Position.X := 112;
  BtnEdit.Position.Y := 14;
  BtnEdit.Width := 50;
  BtnEdit.Height := 22;
  BtnEdit.Text := Tr('Common.Edit', '编辑');
  BtnEdit.TagString := ATask.ID;
  BtnEdit.OnClick := HandleCloudTaskEditClick;
  BtnEdit.HitTest := True;
  BtnEdit.Cursor := crHandPoint;
  BtnEdit.Hint := Tr('Main.UI.EditCloudTaskHint', '编辑这个网盘同步任务');
  BtnEdit.ShowHint := True;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Name := 'BtnCloudDelete';
  BtnDelete.Position.X := 162;
  BtnDelete.Position.Y := 14;
  BtnDelete.Width := 50;
  BtnDelete.Height := 22;
  BtnDelete.Text := Tr('Common.Delete', '删除');
  BtnDelete.TagString := ATask.ID;
  BtnDelete.OnClick := HandleCloudTaskDeleteClick;
  BtnDelete.HitTest := True;
  BtnDelete.Cursor := crHandPoint;
  BtnDelete.Hint := Tr('Main.UI.DeleteCloudTaskHint', '删除这个网盘同步任务');
  BtnDelete.ShowHint := True;
end;

procedure TMainForm.UpdateCloudTaskListItem(AItem: TListBoxItem; ATask: TOmniTask);
var
  NameLabel: TLabel;
  PathLabel: TLabel;
  MetaLabel: TLabel;
  StatusLabel: TLabel;
  BtnOpenFolder: TButton;
  BtnToggle: TButton;
  BtnEdit: TButton;
  BtnDelete: TButton;
  LocalPath: string;
  RemoteText: string;
  PathText: string;
  MetaText: string;
  StatusText: string;
begin
  if not Assigned(AItem) or not Assigned(ATask) then
    Exit;

  AItem.TagString := ATask.ID;

  NameLabel := AItem.FindComponent('LblCloudTaskName') as TLabel;
  PathLabel := AItem.FindComponent('LblCloudTaskPath') as TLabel;
  MetaLabel := AItem.FindComponent('LblCloudTaskMeta') as TLabel;
  StatusLabel := AItem.FindComponent('LblCloudTaskStatus') as TLabel;
  BtnOpenFolder := AItem.FindComponent('BtnCloudOpenFolder') as TButton;
  BtnToggle := AItem.FindComponent('BtnCloudToggle') as TButton;
  BtnEdit := AItem.FindComponent('BtnCloudEdit') as TButton;
  BtnDelete := AItem.FindComponent('BtnCloudDelete') as TButton;

  if Assigned(NameLabel) then
    NameLabel.Text := ATask.Name;

  LocalPath := Trim(ATask.CloudTaskData.LocalPath);
  if LocalPath = '' then
    LocalPath := Trim(ATask.SourcePath);
  PathText := TrFmt('Main.UI.RemoteTaskPathFmt', '本地目录: %s', [LocalPath]);
  if Assigned(PathLabel) then
  begin
    PathLabel.Text := PathText;
    PathLabel.Hint := PathText;
  end;

  RemoteText := Trim(ATask.CloudTaskData.RemoteBucketOrDrive);
  if RemoteText = '' then
    RemoteText := Trim(ATask.CloudTaskData.RemotePath);
  MetaText := GetCloudStorageTypeText(ATask) + ' | ' +
    GetCloudTaskDirectionText(ATask) + ' | ' +
    TrFmt('Main.UI.CloudTaskRemoteFmt', '远程: %s', [RemoteText]);
  if Assigned(MetaLabel) then
    MetaLabel.Text := MetaText;

  StatusText := GetTaskStatusText(ATask) + ' | ' + GetTaskLastSyncText(ATask);
  if Assigned(StatusLabel) then
  begin
    case ATask.Status of
      otsRunning: StatusLabel.TextSettings.FontColor := $FF16A34A;
      otsPaused: StatusLabel.TextSettings.FontColor := $FFF59E0B;
      otsError: StatusLabel.TextSettings.FontColor := $FFDC2626;
    else
      StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
    end;
    StatusLabel.Text := StatusText;
    StatusLabel.Hint := StatusText;
  end;

  if Assigned(BtnOpenFolder) then
    BtnOpenFolder.TagString := LocalPath;
  if Assigned(BtnToggle) then
  begin
    BtnToggle.TagString := ATask.ID;
    if ATask.Status = otsRunning then
      BtnToggle.Text := Tr('Main.UI.TaskPauseAction', '暂停')
    else
      BtnToggle.Text := Tr('Main.UI.TaskStartAction', '启动');
  end;
  if Assigned(BtnEdit) then
    BtnEdit.TagString := ATask.ID;
  if Assigned(BtnDelete) then
    BtnDelete.TagString := ATask.ID;
end;

procedure TMainForm.UpdateTaskSummary;
var
  Tasks: TArray<TOmniTask>;
begin
  if not Assigned(FLblTaskSummary) then
    Exit;

  FLblTaskSummary.Hint := Tr('Main.UI.TaskSummaryHint',
    'Realtime tasks usually pass through preparing, then watching changes while the initial scan continues in the background. If you see those states, the task is still working.');

  if CanUseAgentService and EnsureAgentLocalTasksLoaded then
    Tasks := FAgentLocalTasks.ToArray
  else
  begin
    FLblTaskSummary.Text := Tr('Main.UI.TaskSummaryPending',
      '正在等待本机同步服务就绪...');
    Exit;
  end;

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

  if CanUseAgentService and EnsureAgentRemoteTasksLoaded then
    Tasks := FAgentRemoteTasks.ToArray
  else
  begin
    FLblRemoteTaskSummary.Text := Tr('Main.UI.RemoteTaskSummaryPending',
      '正在等待远程同步任务...');
    Exit;
  end;

  RunningCount := 0;
  for I := 0 to High(Tasks) do
    if Assigned(Tasks[I]) and (Tasks[I].Status = otsRunning) then
      Inc(RunningCount);
  FLblRemoteTaskSummary.Text := TrFmt('Main.UI.RemoteTaskSummaryFmt',
    '共 %d 个远程任务 | 运行 %d', [Length(Tasks), RunningCount]);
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
    LocalID := Tr('Main.UI.DevicePending', '待处理');

  SummaryText := TrFmt('Main.UI.LocalMachineStatusSummaryFmt',
    '设备服务: %s | 本机 ID: %s | 远程同步是否可工作取决于这个服务是否在线',
    [GetServiceStateText, LocalID]);

  DetailText := GetServiceDiagnosticText;
  if DetailText <> '' then
    SummaryText := SummaryText + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt', '原因: %s', [DetailText]);

  FLblMachineStatusSummary.Text := SummaryText;
end;

procedure TMainForm.UpdateTaskSummaryFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
begin
  if not Assigned(FLblTaskSummary) then
    Exit;

  FLblTaskSummary.Hint := Tr('Main.UI.TaskSummaryHint',
    'Realtime tasks usually pass through preparing, then watching changes while the initial scan continues in the background. If you see those states, the task is still working.');

  if FAgentLocalTasksTick = 0 then
  begin
    FLblTaskSummary.Text := Tr('Main.UI.TaskSummaryPending',
      '正在等待本机同步服务就绪...');
    Exit;
  end;

  Tasks := FAgentLocalTasks.ToArray;
  FLblTaskSummary.Text := BuildLocalTaskOverviewText(Tasks);
end;

procedure TMainForm.UpdateRemoteTaskSummaryFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
  RunningCount: Integer;
  I: Integer;
begin
  if not Assigned(FLblRemoteTaskSummary) then
    Exit;

  if FAgentRemoteTasksTick = 0 then
  begin
    FLblRemoteTaskSummary.Text := Tr('Main.UI.RemoteTaskSummaryPending',
      '正在等待远程同步任务...');
    Exit;
  end;

  Tasks := FAgentRemoteTasks.ToArray;
  RunningCount := 0;
  for I := 0 to High(Tasks) do
    if Assigned(Tasks[I]) and (Tasks[I].Status = otsRunning) then
      Inc(RunningCount);
  FLblRemoteTaskSummary.Text := TrFmt('Main.UI.RemoteTaskSummaryFmt',
    '共 %d 个远程任务 | 运行 %d', [Length(Tasks), RunningCount]);
end;

procedure TMainForm.UpdateCloudTaskSummary;
var
  Tasks: TArray<TOmniTask>;
  RunningCount: Integer;
  I: Integer;
begin
  if not Assigned(FLblCloudTaskSummary) then
    Exit;

  if CanUseAgentService and EnsureAgentCloudTasksLoaded then
    Tasks := FAgentCloudTasks.ToArray
  else
  begin
    FLblCloudTaskSummary.Text := Tr('Main.UI.CloudTaskSummaryPending',
      '正在等待网盘同步任务...');
    Exit;
  end;

  RunningCount := 0;
  for I := 0 to High(Tasks) do
    if Assigned(Tasks[I]) and (Tasks[I].Status = otsRunning) then
      Inc(RunningCount);
  FLblCloudTaskSummary.Text := TrFmt('Main.UI.CloudTaskSummaryFmt',
    '共 %d 个网盘任务 | 运行 %d', [Length(Tasks), RunningCount]);
end;

procedure TMainForm.UpdateCloudTaskSummaryFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
  RunningCount: Integer;
  I: Integer;
begin
  if not Assigned(FLblCloudTaskSummary) then
    Exit;

  if FAgentCloudTasksTick = 0 then
  begin
    FLblCloudTaskSummary.Text := Tr('Main.UI.CloudTaskSummaryPending',
      '正在等待网盘同步任务...');
    Exit;
  end;

  Tasks := FAgentCloudTasks.ToArray;
  RunningCount := 0;
  for I := 0 to High(Tasks) do
    if Assigned(Tasks[I]) and (Tasks[I].Status = otsRunning) then
      Inc(RunningCount);
  FLblCloudTaskSummary.Text := TrFmt('Main.UI.CloudTaskSummaryFmt',
    '共 %d 个网盘任务 | 运行 %d', [Length(Tasks), RunningCount]);
end;

procedure TMainForm.UpdateMachineStatusSummaryFromSnapshot;
var
  LocalID: string;
  SummaryText: string;
  DetailText: string;
begin
  if not Assigned(FLblMachineStatusSummary) then
    Exit;

  LocalID := GetLocalDeviceIDFromSnapshot;
  if LocalID <> '' then
    LocalID := Copy(LocalID, 1, 12) + '...'
  else
    LocalID := Tr('Main.UI.DevicePending', '待处理');

  SummaryText := TrFmt('Main.UI.LocalMachineStatusSummaryFmt',
    '设备服务: %s | 本机 ID: %s | 远程同步是否可工作取决于这个服务是否在线',
    [GetServiceStateTextFromSnapshot, LocalID]);

  DetailText := GetServiceDiagnosticTextFromSnapshot;
  if DetailText <> '' then
    SummaryText := SummaryText + sLineBreak + TrFmt('Main.UI.ServiceDetailFmt',
      '原因: %s', [DetailText]);

  FLblMachineStatusSummary.Text := SummaryText;
end;

procedure TMainForm.UpdateSelfStatusFromSnapshot;
var
  OnlineCount: Integer;
  TaskCount: Integer;
  SummaryText: string;
begin
  OnlineCount := GetSnapshotOnlineDeviceCountFromSnapshot;
  TaskCount := GetSnapshotTaskCountFromSnapshot;

  UpdateMachineStatusSummaryFromSnapshot;

  if Assigned(LblSelfStatus) then
  begin
    SummaryText := TrFmt('Main.UI.SelfStatusFmt', '[本机] %s | %d 个任务 | %d 台在线 | 设备服务: %s',
      [GetMachineName, TaskCount, OnlineCount, GetServiceStateTextFromSnapshot]);
    LblSelfStatus.Text := SummaryText + sLineBreak + BuildProxyChainStatusTextFromSnapshot;
  end;
end;

procedure TMainForm.RefreshLocalTaskListFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FTaskListBox) then
    Exit;

  if FAgentLocalTasksTick = 0 then
  begin
    if not TryLoadLocalTasksFromDatabaseSnapshot then
    begin
      ClearTaskList;
      AddTaskListPlaceholder(Tr('Main.UI.TaskListLoading', '正在加载本机同步任务...'));
      UpdateTaskSummaryFromSnapshot;
      Exit;
    end;
  end;

  Tasks := FAgentLocalTasks.ToArray;
  if Length(Tasks) = 0 then
  begin
    ClearTaskList;
    AddTaskListPlaceholder(Tr('Main.UI.NoLocalTasksHint',
      '还没有局域网同步任务。点击“增加局域网同步”创建第一个任务。'));
    UpdateTaskSummaryFromSnapshot;
    Exit;
  end;

  if TryRefreshLocalTaskListInPlace(Tasks) then
  begin
    UpdateTaskSummaryFromSnapshot;
    Exit;
  end;

  FTaskListBox.BeginUpdate;
  try
    ClearTaskList;
    for Task in Tasks do
      AddLocalTaskListItem(Task);
  finally
    FTaskListBox.EndUpdate;
  end;

  UpdateTaskSummaryFromSnapshot;
end;

procedure TMainForm.RefreshRemoteTaskListFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FRemoteTaskListBox) then
    Exit;

  if FAgentRemoteTasksTick = 0 then
  begin
    ClearRemoteTaskList;
    AddRemoteTaskListPlaceholder(Tr('Main.UI.RemoteTaskListLoading',
      '正在加载远程同步任务...'));
    UpdateRemoteTaskSummaryFromSnapshot;
    Exit;
  end;

  Tasks := FAgentRemoteTasks.ToArray;
  if Length(Tasks) = 0 then
  begin
    ClearRemoteTaskList;
    AddRemoteTaskListPlaceholder(Tr('Main.UI.NoRemoteTasksHint',
      '还没有远程同步任务。请先在“机器列表”中添加机器，或导入远程同步邀请。'));
    UpdateRemoteTaskSummaryFromSnapshot;
    Exit;
  end;

  if TryRefreshRemoteTaskListInPlace(Tasks) then
  begin
    UpdateRemoteTaskSummaryFromSnapshot;
    Exit;
  end;

  ClearRemoteTaskList;
  for Task in Tasks do
    AddRemoteTaskListItem(Task);

  UpdateRemoteTaskSummaryFromSnapshot;
end;

procedure TMainForm.RefreshCloudTaskListFromSnapshot;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FCloudTaskListBox) then
    Exit;

  if FAgentCloudTasksTick = 0 then
  begin
    ClearCloudTaskList;
    AddCloudTaskListPlaceholder(Tr('Main.UI.CloudTaskListLoading',
      '正在加载网盘同步任务...'));
    UpdateCloudTaskSummaryFromSnapshot;
    Exit;
  end;

  Tasks := FAgentCloudTasks.ToArray;
  if Length(Tasks) = 0 then
  begin
    ClearCloudTaskList;
    AddCloudTaskListPlaceholder(Tr('Main.UI.NoCloudTasksHint',
      '还没有网盘同步任务。点击“增加网盘同步”创建第一个任务。'));
    UpdateCloudTaskSummaryFromSnapshot;
    Exit;
  end;

  if TryRefreshCloudTaskListInPlace(Tasks) then
  begin
    UpdateCloudTaskSummaryFromSnapshot;
    Exit;
  end;

  ClearCloudTaskList;
  for Task in Tasks do
    AddCloudTaskListItem(Task);

  UpdateCloudTaskSummaryFromSnapshot;
end;

procedure TMainForm.RefreshLocalTaskList;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FTaskListBox) then
    Exit;

  if CanUseAgentService then
  begin
    if not EnsureAgentLocalTasksLoaded then
    begin
      if TryLoadLocalTasksFromDatabaseSnapshot then
      begin
        Tasks := FAgentLocalTasks.ToArray;
        if Length(Tasks) > 0 then
        begin
          if TryRefreshLocalTaskListInPlace(Tasks) then
          begin
            UpdateTaskSummary;
            Exit;
          end;
          FTaskListBox.BeginUpdate;
          try
            ClearTaskList;
            for Task in Tasks do
              AddLocalTaskListItem(Task);
          finally
            FTaskListBox.EndUpdate;
          end;
          UpdateTaskSummary;
          Exit;
        end;
      end;
      ClearTaskList;
      AddTaskListPlaceholder(Tr('Main.UI.TaskListLoading', '正在加载本机同步任务...'));
      UpdateTaskSummary;
      Exit;
    end;
    Tasks := FAgentLocalTasks.ToArray;
  end
  else
  begin
    ClearTaskList;
    AddTaskListPlaceholder(Tr('Main.UI.TaskListLoading', '正在加载本机同步任务...'));
    UpdateTaskSummary;
    Exit;
  end;

  if Length(Tasks) = 0 then
  begin
    ClearTaskList;
    AddTaskListPlaceholder(Tr('Main.UI.NoLocalTasksHint',
      '还没有局域网同步任务。点击“增加局域网同步”创建第一个任务。'));
    UpdateTaskSummary;
    Exit;
  end;

  if TryRefreshLocalTaskListInPlace(Tasks) then
  begin
    UpdateTaskSummary;
    Exit;
  end;

  FTaskListBox.BeginUpdate;
  try
    ClearTaskList;
    for Task in Tasks do
      AddLocalTaskListItem(Task);
  finally
    FTaskListBox.EndUpdate;
  end;

  UpdateTaskSummary;
end;

procedure TMainForm.RefreshRemoteTaskList;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FRemoteTaskListBox) then
    Exit;

  if CanUseAgentService then
  begin
    if not EnsureAgentRemoteTasksLoaded then
    begin
      ClearRemoteTaskList;
      AddRemoteTaskListPlaceholder(Tr('Main.UI.RemoteTaskListLoading',
        '正在加载远程同步任务...'));
      UpdateRemoteTaskSummary;
      Exit;
    end;
    Tasks := FAgentRemoteTasks.ToArray;
  end
  else
  begin
    AddRemoteTaskListPlaceholder(Tr('Main.UI.RemoteTaskListLoading',
      '正在加载远程同步任务...'));
    UpdateRemoteTaskSummary;
    Exit;
  end;

  if Length(Tasks) = 0 then
  begin
    ClearRemoteTaskList;
    AddRemoteTaskListPlaceholder(Tr('Main.UI.NoRemoteTasksHint',
      '还没有远程同步任务。请先在“机器列表”中添加机器，或导入远程同步邀请。'));
    UpdateRemoteTaskSummary;
    Exit;
  end;

  if TryRefreshRemoteTaskListInPlace(Tasks) then
  begin
    UpdateRemoteTaskSummary;
    Exit;
  end;

  ClearRemoteTaskList;
  for Task in Tasks do
    AddRemoteTaskListItem(Task);

  UpdateRemoteTaskSummary;
end;

procedure TMainForm.RefreshCloudTaskList;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if not Assigned(FCloudTaskListBox) then
    Exit;

  if CanUseAgentService then
  begin
    if not EnsureAgentCloudTasksLoaded then
    begin
      ClearCloudTaskList;
      AddCloudTaskListPlaceholder(Tr('Main.UI.CloudTaskListLoading',
        '正在加载网盘同步任务...'));
      UpdateCloudTaskSummary;
      Exit;
    end;
    Tasks := FAgentCloudTasks.ToArray;
  end
  else
  begin
    ClearCloudTaskList;
    AddCloudTaskListPlaceholder(Tr('Main.UI.CloudTaskListLoading',
      '正在加载网盘同步任务...'));
    UpdateCloudTaskSummary;
    Exit;
  end;

  if Length(Tasks) = 0 then
  begin
    ClearCloudTaskList;
    AddCloudTaskListPlaceholder(Tr('Main.UI.NoCloudTasksHint',
      '还没有网盘同步任务。点击“增加网盘同步”创建第一个任务。'));
    UpdateCloudTaskSummary;
    Exit;
  end;

  if TryRefreshCloudTaskListInPlace(Tasks) then
  begin
    UpdateCloudTaskSummary;
    Exit;
  end;

  ClearCloudTaskList;
  for Task in Tasks do
    AddCloudTaskListItem(Task);

  UpdateCloudTaskSummary;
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
  if CanUseAgentService then
  begin
    TaskCount := GetSnapshotTaskCount;
    OnlineCount := GetSnapshotOnlineDeviceCount;
  end
  else
  begin
    try
      Devices := GetLocalSyncthingDeviceSnapshot;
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
    SummaryText := TrFmt('Main.UI.SelfStatusFmt', '[本机] %s | %d 个任务 | %d 台在线 | 设备服务: %s',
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
  if FIsDestroying or (csDestroying in ComponentState) or not Assigned(AMemo) then
    Exit;

  try
    AMemo.Lines.Add(ALine);
    while AMemo.Lines.Count > MAX_LOG_LINES do
      AMemo.Lines.Delete(0);
    AMemo.GoToTextEnd;
  except
    // Avoid surfacing UI teardown races as repeated popup errors.
  end;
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

class function TMainForm.GetAgentEventTaskKey(const APrefix: string): string;
begin
  Result := Trim(APrefix);
  if (Length(Result) >= 2) and (Result[1] = '[') and
     (Result[Length(Result)] = ']') then
    Result := Trim(Copy(Result, 2, Length(Result) - 2));
  Result := AnsiLowerCase(Result);
end;

procedure TMainForm.RememberAgentSyncFileName(const APrefix, AFileName: string);
const
  MAX_RECENT_AGENT_SYNC_FILES = 5;
var
  TaskKey: string;
  Files: TStringList;
  ExistingIndex: Integer;
  NormalizedFileName: string;
begin
  if not Assigned(FRecentAgentSyncFiles) then
    Exit;

  TaskKey := GetAgentEventTaskKey(APrefix);
  NormalizedFileName := Trim(AFileName);
  if (TaskKey = '') or (NormalizedFileName = '') then
    Exit;

  if not FRecentAgentSyncFiles.TryGetValue(TaskKey, Files) then
  begin
    Files := TStringList.Create;
    FRecentAgentSyncFiles.Add(TaskKey, Files);
  end;

  ExistingIndex := Files.IndexOf(NormalizedFileName);
  if ExistingIndex >= 0 then
    Files.Delete(ExistingIndex);

  Files.Add(NormalizedFileName);
  while Files.Count > MAX_RECENT_AGENT_SYNC_FILES do
    Files.Delete(0);
end;

function TMainForm.TryGetRecentAgentSyncFilesText(const APrefix: string;
  out AText: string): Boolean;
var
  TaskKey: string;
  Files: TStringList;
  I: Integer;
begin
  AText := '';
  if not Assigned(FRecentAgentSyncFiles) then
    Exit(False);

  TaskKey := GetAgentEventTaskKey(APrefix);
  if (TaskKey = '') or
     (not FRecentAgentSyncFiles.TryGetValue(TaskKey, Files)) or
     (not Assigned(Files)) or (Files.Count = 0) then
    Exit(False);

  for I := 0 to Files.Count - 1 do
  begin
    if AText <> '' then
      AText := AText + ', ';
    AText := AText + Files[I];
  end;

  Result := AText <> '';
end;

procedure TMainForm.ClearRecentAgentSyncFiles(const APrefix: string);
var
  TaskKey: string;
begin
  if not Assigned(FRecentAgentSyncFiles) then
    Exit;

  TaskKey := GetAgentEventTaskKey(APrefix);
  if TaskKey <> '' then
    FRecentAgentSyncFiles.Remove(TaskKey);
end;

function TMainForm.TryResolveAgentEventFileName(const APrefix: string; out AFileName: string): Boolean;
var
  TaskName: string;
  Task: TOmniTask;
begin
  AFileName := '';
  TaskName := Trim(APrefix);
  if (Length(TaskName) >= 2) and (TaskName[1] = '[') and (TaskName[Length(TaskName)] = ']') then
    TaskName := Trim(Copy(TaskName, 2, Length(TaskName) - 2));

  if not Assigned(FAgentLocalTasks) then
    Exit(False);

  for Task in FAgentLocalTasks do
  begin
    if not Assigned(Task) or (Trim(Task.CurrentFile) = '') then
      Continue;
    if (TaskName = '') or SameText(Task.Name, TaskName) then
    begin
      AFileName := GetTaskDisplayFileName(Task.CurrentFile);
      Exit(AFileName <> '');
    end;
  end;

  Result := False;
end;

function TMainForm.NormalizeAgentEventMessage(const AMessage: string): string;
  function SanitizeFormatText(const AText: string): string;
  var
    I: Integer;
  begin
    Result := '';
    I := 1;
    while I <= Length(AText) do
    begin
      if AText[I] <> '%' then
      begin
        Result := Result + AText[I];
        Inc(I);
        Continue;
      end;

      if (I < Length(AText)) and (AText[I + 1] = '%') then
      begin
        Result := Result + '%';
        Inc(I, 2);
        Continue;
      end;

      Inc(I);
      while (I <= Length(AText)) and CharInSet(AText[I],
        ['0'..'9', '.', '-', '+', '#', ' ']) do
        Inc(I);
      if (I <= Length(AText)) and CharInSet(AText[I],
        ['d', 'D', 'u', 'U', 'f', 'F', 'g', 'G', 'n', 'N', 'm', 'M',
         'p', 'P', 's', 'S', 'x', 'X']) then
        Inc(I);
      Result := Result + '…';
    end;
  end;
var
  Prefix: string;
  KeyText: string;
  MessageKey: string;
  PrefixPos: Integer;
  Translated: string;
  ResolvedFileName: string;
  RecentFilesText: string;
begin
  Result := Trim(AMessage);
  if Result = '' then
    Exit;

  Prefix := '';
  KeyText := Result;
  PrefixPos := Pos('] ', KeyText);
  if (Length(KeyText) > 0) and (KeyText[1] = '[') and (PrefixPos > 0) then
  begin
    Prefix := Copy(KeyText, 1, PrefixPos + 1);
    KeyText := Trim(Copy(KeyText, PrefixPos + 2, MaxInt));
  end;

  MessageKey := KeyText;
  Translated := T(MessageKey);
  if (Translated <> '') and (not SameText(Translated, MessageKey)) then
  begin
    if SameText(MessageKey, 'SyncEngine.RealtimeFileAdded') and
      TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileAdded', '同步新文件: %s',
        [ResolvedFileName]);
    end
    else if SameText(MessageKey, 'SyncEngine.RealtimeFileModified') and
      TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileModified', '同步已修改: %s',
        [ResolvedFileName]);
    end
    else if SameText(MessageKey, 'SyncEngine.RealtimeFileDeleted') and
      TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileDeleted', '已删除(回收站): %s',
        [ResolvedFileName]);
    end
    else if SameText(MessageKey, 'SyncEngine.TaskIncrementalCompleteFmt') or
      SameText(MessageKey, 'SyncEngine.IncrementalSummaryFmt') or
      SameText(MessageKey, 'SyncEngine.IncrementalSummaryWithSamplesFmt') then
    begin
      if TryGetRecentAgentSyncFilesText(Prefix, RecentFilesText) then
        KeyText := TrFmt('Main.Logs.AgentIncrementalSyncCompletedWithFilesFmt',
          '本批增量同步完成: %s', [RecentFilesText])
      else
        KeyText := Tr('Main.Logs.AgentIncrementalSyncCompleted', '增量同步完成');
      ClearRecentAgentSyncFiles(Prefix);
    end
    else if SameText(MessageKey, 'SyncEngine.IncrementalSummaryFailedFmt') then
    begin
      if TryGetRecentAgentSyncFilesText(Prefix, RecentFilesText) then
        KeyText := TrFmt('Main.Logs.AgentIncrementalSyncFailedWithFilesFmt',
          '增量同步失败: %s', [RecentFilesText])
      else
        KeyText := Tr('Main.Logs.AgentIncrementalSyncFailed', '增量同步失败');
      ClearRecentAgentSyncFiles(Prefix);
    end
    else if SameText(MessageKey, 'SyncEngine.IncrementalSummaryNoop') then
      KeyText := Tr('Main.Logs.AgentIncrementalNoChanges', '检测到变更，但无需同步')
    else if Pos('%', Translated) = 0 then
      KeyText := Translated
    else
      KeyText := SanitizeFormatText(Translated);
  end
  else if SameText(MessageKey, 'TaskManager.Core.CreatedLocalTask') then
    KeyText := Tr('Main.Logs.AgentLocalTaskCreated', '已创建局域网同步任务')
  else if SameText(MessageKey, 'TaskManager.Core.StartedLocalTask') then
    KeyText := Tr('Main.Logs.AgentLocalTaskStarted', '已启动局域网同步任务')
  else if SameText(MessageKey, 'TaskManager.Core.StartingRealtimeMonitor') then
    KeyText := Tr('Main.Logs.AgentRealtimeMonitorStarting', '已启动实时监听，准备首次扫描')
  else if SameText(MessageKey, 'TaskManager.Core.SyncCompleted') then
    KeyText := Tr('Main.Logs.AgentSyncCompleted', '同步完成')
  else if SameText(MessageKey, 'TaskManager.Core.StartedRealtimeSync') then
    KeyText := Tr('Main.Logs.AgentRealtimeSyncRunning', '实时同步已进入监听状态')
  else if SameText(MessageKey, 'TaskManager.Core.StoppedRealtimeSync') then
    KeyText := Tr('Main.Logs.AgentRealtimeSyncStopped', '实时同步已暂停')
  else if SameText(MessageKey, 'SyncEngine.BackgroundScanStarted') then
    KeyText := Tr('Main.Logs.AgentBackgroundScanStarted', '开始首次后台扫描')
  else if SameText(MessageKey, 'SyncEngine.BackgroundScanCompleted') then
    KeyText := Tr('Main.Logs.AgentBackgroundScanCompleted', '首次后台扫描完成')
  else if SameText(MessageKey, 'SyncEngine.TaskIncrementalCompleteFmt') or
    SameText(MessageKey, 'SyncEngine.IncrementalSummaryFmt') or
    SameText(MessageKey, 'SyncEngine.IncrementalSummaryWithSamplesFmt') then
  begin
    if TryGetRecentAgentSyncFilesText(Prefix, RecentFilesText) then
      KeyText := TrFmt('Main.Logs.AgentIncrementalSyncCompletedWithFilesFmt',
        '本批增量同步完成: %s', [RecentFilesText])
    else
      KeyText := Tr('Main.Logs.AgentIncrementalSyncCompleted', '增量同步完成');
    ClearRecentAgentSyncFiles(Prefix);
  end
  else if SameText(MessageKey, 'SyncEngine.IncrementalSummaryFailedFmt') then
  begin
    if TryGetRecentAgentSyncFilesText(Prefix, RecentFilesText) then
      KeyText := TrFmt('Main.Logs.AgentIncrementalSyncFailedWithFilesFmt',
        '增量同步失败: %s', [RecentFilesText])
    else
      KeyText := Tr('Main.Logs.AgentIncrementalSyncFailed', '增量同步失败');
    ClearRecentAgentSyncFiles(Prefix);
  end
  else if SameText(MessageKey, 'SyncEngine.IncrementalSummaryNoop') then
    KeyText := Tr('Main.Logs.AgentIncrementalNoChanges', '检测到变更，但无需同步')
  else if SameText(MessageKey, 'SyncEngine.StartCopyFilesFmt') then
    KeyText := Tr('Main.Logs.AgentCopyFilesStarted', '开始复制待同步文件')
  else if SameText(MessageKey, 'SyncEngine.CopyFailedCountFmt') then
    KeyText := Tr('Main.Logs.AgentCopyFilesFailed', '存在文件复制失败')
  else if SameText(MessageKey, 'SyncEngine.TaskSyncFailedFmt') then
    KeyText := Tr('Main.Logs.AgentTaskSyncFailed', '同步失败：…')
  else if SameText(MessageKey, 'SyncEngine.RealtimeFileAdded') then
  begin
    if TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileAdded', '同步新文件: %s',
        [ResolvedFileName]);
    end
    else
      KeyText := Tr('Main.Logs.AgentRealtimeFileAdded', '检测到新增文件');
  end
  else if SameText(MessageKey, 'SyncEngine.RealtimeFileModified') then
  begin
    if TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileModified', '同步已修改: %s',
        [ResolvedFileName]);
    end
    else
      KeyText := Tr('Main.Logs.AgentRealtimeFileModified', '检测到文件变更');
  end
  else if SameText(MessageKey, 'SyncEngine.RealtimeFileDeleted') then
  begin
    if TryResolveAgentEventFileName(Prefix, ResolvedFileName) then
    begin
      RememberAgentSyncFileName(Prefix, ResolvedFileName);
      KeyText := TrFmt('SyncEngine.RealtimeFileDeleted', '已删除(回收站): %s',
        [ResolvedFileName]);
    end
    else
      KeyText := Tr('Main.Logs.AgentRealtimeFileDeleted', '检测到文件删除');
  end;

  if Prefix <> '' then
    Result := Prefix + KeyText
  else
    Result := KeyText;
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
  if Assigned(FMainTabs) and (FMainTabs.ActiveTab = FTabFeatureIntro) then
  begin
    EnsureFeatureIntroPageCreated;
    HideInfoBanner;
    Exit;
  end;

  BannerText := Tr('Main.UI.Refreshing', '正在刷新...');
  if AReason <> '' then
    BannerText := AReason;
  ShowInfoBanner(BannerText);
  QueueUIDelayed(10,
    procedure(AMainForm: TMainForm)
    begin
      try
        if Assigned(AMainForm.FMainTabs) and
           (AMainForm.FMainTabs.ActiveTab = AMainForm.FTabMachineList) then
        begin
          AMainForm.EnsureMachinePageCreated;
          AMainForm.RefreshDeviceCards;
        end
        else
        begin
          AMainForm.EnsureLogPageCreated;
          AMainForm.UpdateStatusBar;
        end;
      finally
        AMainForm.HideInfoBanner;
      end;
    end);
end;

procedure TMainForm.RefreshCurrentSyncTabAsync(const AReason: string);
var
  BannerText: string;
begin
  if FIsDestroying then
    Exit;

  BannerText := Tr('Main.UI.Refreshing', '正在刷新...');
  if AReason <> '' then
    BannerText := AReason;
  ShowInfoBanner(BannerText);
  QueueUIDelayed(10,
    procedure(AMainForm: TMainForm)
    begin
      try
        if Assigned(AMainForm.FSyncTabs) and
           (AMainForm.FSyncTabs.ActiveTab = AMainForm.FTabRemoteSync) then
        begin
          AMainForm.EnsureRemoteSyncPageCreated;
          AMainForm.RefreshRemoteTaskList;
        end
        else if Assigned(AMainForm.FSyncTabs) and
           (AMainForm.FSyncTabs.ActiveTab = AMainForm.FTabCloudSync) then
        begin
          AMainForm.EnsureCloudSyncPageCreated;
          AMainForm.RefreshCloudTaskList;
        end
        else
          AMainForm.RefreshLocalTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      finally
        AMainForm.HideInfoBanner;
      end;
    end);
end;

procedure TMainForm.HandleBackgroundRefreshTimer(Sender: TObject);
var
  AsyncRef: IMainFormAsyncRef;
  IsMachineTabVisible: Boolean;
  IsSyncTabVisible: Boolean;
  IsRemoteSyncVisible: Boolean;
  IsCloudSyncVisible: Boolean;
  IsLogTabVisible: Boolean;
  LastEventSequence: Int64;
  SnapshotDataRoot: string;
begin
  if FIsDestroying or FSuspendBackgroundRefresh then
    Exit;

  if TInterlocked.CompareExchange(FBackgroundRefreshInFlight, 1, 0) <> 0 then
    Exit;

  InitializeAgentSnapshotStore;
  AppendStartupTrace('Background refresh requested');

  IsMachineTabVisible := Assigned(FMainTabs) and (FMainTabs.ActiveTab = FTabMachineList);
  IsSyncTabVisible := (not Assigned(FMainTabs)) or (FMainTabs.ActiveTab = FTabSyncList);
  IsRemoteSyncVisible := IsSyncTabVisible and Assigned(FSyncTabs) and
    (FSyncTabs.ActiveTab = FTabRemoteSync);
  IsCloudSyncVisible := IsSyncTabVisible and Assigned(FSyncTabs) and
    (FSyncTabs.ActiveTab = FTabCloudSync);
  IsLogTabVisible := Assigned(FMainTabs) and (FMainTabs.ActiveTab = FTabLogWindow);
  LastEventSequence := FLastAgentEventSequence;
  SnapshotDataRoot := GetDataRootPath;
  AsyncRef := GetAsyncRef;

  TThread.CreateAnonymousThread(
    procedure
    var
      RefreshResult: TBackgroundRefreshResult;
      SnapshotStore: TAgentSnapshotStore;
      SnapshotBatch: TAgentSnapshotBatch;
      DiagnosticText: string;
      QueuedToUI: Boolean;
    begin
      RefreshResult := TBackgroundRefreshResult.Create;
      SnapshotStore := TAgentSnapshotStore.Create(SnapshotDataRoot);
      SnapshotBatch := Default(TAgentSnapshotBatch);
      QueuedToUI := False;
      AppendStartupTrace('Background refresh thread begin');
      try
        try
          SnapshotStore.TryReadBatch(LastEventSequence, True, IsLogTabVisible,
            SnapshotBatch);

          RefreshResult.AgentReady := SnapshotBatch.AgentReady;
          if not RefreshResult.AgentReady then
            RefreshResult.ErrorText := 'agent snapshot heartbeat missing'
          else
            RefreshResult.ErrorText := '';

          if RefreshResult.AgentReady then
            AppendStartupTrace('Background refresh agent-ready')
          else
            AppendStartupTrace('Background refresh agent-not-ready: ' + RefreshResult.ErrorText);

          RefreshResult.StatusLoaded := SnapshotBatch.StatusLoaded;
          if RefreshResult.StatusLoaded then
            RefreshResult.Status := SnapshotBatch.Status;
          if RefreshResult.StatusLoaded then
            DiagnosticText := Trim(RefreshResult.Status.Detail)
          else
            DiagnosticText := '';
          RefreshResult.DiagnosticText := DiagnosticText;

          RefreshResult.DevicesLoaded := SnapshotBatch.DevicesLoaded;
          if RefreshResult.DevicesLoaded then
          begin
            RefreshResult.Devices := SnapshotBatch.Devices;
            SnapshotBatch.Devices := nil;
          end;

          RefreshResult.LocalTasksLoaded := SnapshotBatch.LocalTasksLoaded;
          if RefreshResult.LocalTasksLoaded then
          begin
            RefreshResult.LocalTasksUpdatedAt := SnapshotBatch.LocalTasksUpdatedAt;
            RefreshResult.LocalTasks := SnapshotBatch.LocalTasks;
            SnapshotBatch.LocalTasks := nil;
          end;

          RefreshResult.RemoteTasksLoaded := SnapshotBatch.RemoteTasksLoaded;
          if RefreshResult.RemoteTasksLoaded then
          begin
            RefreshResult.RemoteTasks := SnapshotBatch.RemoteTasks;
            SnapshotBatch.RemoteTasks := nil;
          end;

          RefreshResult.CloudTasksLoaded := SnapshotBatch.CloudTasksLoaded;
          if RefreshResult.CloudTasksLoaded then
          begin
            RefreshResult.CloudTasks := SnapshotBatch.CloudTasks;
            SnapshotBatch.CloudTasks := nil;
          end;

          if SnapshotBatch.EventsLoaded then
            RefreshResult.Events := SnapshotBatch.Events
          else
            SetLength(RefreshResult.Events, 0);
          AppendStartupTrace(Format(
            'Background refresh snapshots status=%s devices=%s local=%s remote=%s cloud=%s events=%d',
            [BoolToStr(RefreshResult.StatusLoaded, True),
             BoolToStr(RefreshResult.DevicesLoaded, True),
             BoolToStr(RefreshResult.LocalTasksLoaded, True),
             BoolToStr(RefreshResult.RemoteTasksLoaded, True),
             BoolToStr(RefreshResult.CloudTasksLoaded, True),
             Length(RefreshResult.Events)]));
        except
          on E: Exception do
          begin
            RefreshResult.AgentReady := False;
            RefreshResult.ErrorText := E.Message;
            AppendStartupTrace('Background refresh exception: ' + E.Message);
          end;
        end;

        QueuedToUI := True;
        AppendStartupTrace('Background refresh queue-ui');
        AsyncRef.Queue(
          procedure(AMainForm: TMainForm)
          var
            NewDiagnosticText: string;
          begin
            AppendStartupTrace('Background refresh ui-begin');
            try
              if AMainForm.FSuspendBackgroundRefresh then
                Exit;

              AMainForm.FLastAgentServiceReady := RefreshResult.AgentReady;
              if RefreshResult.AgentReady then
                AMainForm.FLastAgentServiceLog := ''
              else if Trim(RefreshResult.ErrorText) <> '' then
                AMainForm.FLastAgentServiceLog := RefreshResult.ErrorText;

              if RefreshResult.StatusLoaded then
              begin
                AMainForm.FAgentSyncthingStatus := RefreshResult.Status;
                AMainForm.FAgentSyncthingStatusTick := TMainForm.GetUITickCount;
                AMainForm.FAgentSyncthingRetryTick := 0;
                AMainForm.FLastAgentStatusError := '';
                AMainForm.FLastAgentStatusErrorTick := 0;
              end
              else if not RefreshResult.AgentReady then
                AMainForm.FAgentSyncthingRetryTick := TMainForm.GetUITickCount;

              if RefreshResult.DevicesLoaded then
              begin
                AMainForm.ReplaceAgentDeviceSnapshot(RefreshResult.Devices);
                RefreshResult.Devices := nil;
                AMainForm.FAgentDevicesTick := TMainForm.GetUITickCount;
                AMainForm.FAgentDevicesRetryTick := 0;
              end
              else if RefreshResult.AgentReady then
                AMainForm.FAgentDevicesRetryTick := TMainForm.GetUITickCount;

              if RefreshResult.LocalTasksLoaded and
                 (RefreshResult.LocalTasksUpdatedAt >=
                  AMainForm.FAgentLocalTasksAuthoritativeAt) then
              begin
                AMainForm.ReplaceAgentTaskSnapshot(AMainForm.FAgentLocalTasks,
                  RefreshResult.LocalTasks);
                RefreshResult.LocalTasks := nil;
                AMainForm.FAgentLocalTasksTick := TMainForm.GetUITickCount;
                AMainForm.FAgentLocalTasksUpdatedAt := RefreshResult.LocalTasksUpdatedAt;
              end;
              // 快照比 IPC 返回值旧时跳过替换：来源列表留给 TBackgroundRefreshResult
              // 析构释放，下一轮快照（Agent 侧已立即补写）再正常替换。

              if RefreshResult.RemoteTasksLoaded then
              begin
                AMainForm.ReplaceAgentTaskSnapshot(AMainForm.FAgentRemoteTasks,
                  RefreshResult.RemoteTasks);
                RefreshResult.RemoteTasks := nil;
                AMainForm.FAgentRemoteTasksTick := TMainForm.GetUITickCount;
              end;

              if RefreshResult.CloudTasksLoaded then
              begin
                AMainForm.ReplaceAgentTaskSnapshot(AMainForm.FAgentCloudTasks,
                  RefreshResult.CloudTasks);
                RefreshResult.CloudTasks := nil;
                AMainForm.FAgentCloudTasksTick := TMainForm.GetUITickCount;
              end;

              if Length(RefreshResult.Events) > 0 then
                AMainForm.ApplyAgentEvents(RefreshResult.Events);

              NewDiagnosticText := RefreshResult.DiagnosticText;
              if not SameText(NewDiagnosticText, AMainForm.FLastServiceDiagnostic) then
              begin
                AMainForm.FLastServiceDiagnostic := NewDiagnosticText;
                if NewDiagnosticText <> '' then
                  AMainForm.Log(TrFmt('Main.UI.ServiceDiagnosticFmt',
                    'Device service detail: %s', [NewDiagnosticText]), 1);
              end;

              if IsSyncTabVisible and not IsRemoteSyncVisible and
                 not IsCloudSyncVisible then
                AMainForm.RefreshLocalTaskListFromSnapshot;

              if IsRemoteSyncVisible then
              begin
                AMainForm.EnsureRemoteSyncPageCreated;
                AMainForm.RefreshRemoteTaskListFromSnapshot;
              end;

              if IsCloudSyncVisible then
              begin
                AMainForm.EnsureCloudSyncPageCreated;
                AMainForm.RefreshCloudTaskListFromSnapshot;
              end;

              if IsMachineTabVisible then
              begin
                AMainForm.UpdateMachineStatusSummaryFromSnapshot;
                AMainForm.RefreshDeviceCards;
              end;

              AMainForm.UpdateSelfStatusFromSnapshot;
              AMainForm.UpdateStatusBarFromSnapshot;
              AppendStartupTrace('Background refresh ui-end');
            finally
              TInterlocked.Exchange(AMainForm.FBackgroundRefreshInFlight, 0);
              RefreshResult.Free;
            end;
          end);
      finally
        TAgentSnapshotStore.ReleaseBatch(SnapshotBatch);
        SnapshotStore.Free;
        if not QueuedToUI then
        begin
          AppendStartupTrace('Background refresh thread cleanup-without-ui');
          TInterlocked.Exchange(FBackgroundRefreshInFlight, 0);
          RefreshResult.Free;
        end;
      end;
    end).Start;
end;

procedure TMainForm.ApplyAgentEvents(const AEvents: TArray<TOmniAgentEvent>);
var
  EventItem: TOmniAgentEvent;
  MessageText: string;
  LogLevel: Integer;
begin
  for EventItem in AEvents do
  begin
    if EventItem.Sequence > FLastAgentEventSequence then
      FLastAgentEventSequence := EventItem.Sequence;

    MessageText := Trim(EventItem.Message);
    if MessageText = '' then
      MessageText := Trim(EventItem.EventName);
    if MessageText = '' then
      Continue;
    MessageText := NormalizeAgentEventMessage(MessageText);

    LogLevel := EventItem.Level;
    if LogLevel < 0 then
      LogLevel := 0
    else if LogLevel > 2 then
      LogLevel := 2;

    LogThrottled(FLastAgentLogMessage, FLastAgentLogTick, MessageText,
      LogLevel, 3000);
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
    if CanUseAgentService then
      FAgentSupervisor.TryWarmupSyncthing;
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
  QueueUI(
    procedure(AMainForm: TMainForm)
    begin
      try
        AAction();
      finally
        AMainForm.HideFlashWait;
        AMainForm.FTransientActionPending := False;
      end;
        end);
end;

procedure TMainForm.ExecuteTransientBackgroundAction(const AWaitMessage: string;
  const AAction: TThreadProcedure; const AOnDone: TMainFormSafeProc);
var
  AsyncRef: IMainFormAsyncRef;
begin
  if FIsDestroying then
    Exit;

  // 上一动作还没回来时丢弃新请求；不写日志的话用户只会觉得"点了没反应"
  if FTransientActionPending then
  begin
    Log(Tr('Main.UI.ActionBusySkipped',
      'Another task operation is still in progress; please wait'), 1);
    Exit;
  end;

  FTransientActionPending := True;
  ShowFlashWait(AWaitMessage);
  AsyncRef := GetAsyncRef;
  TThread.CreateAnonymousThread(
    procedure
    var
      ErrorText: string;
    begin
      ErrorText := '';
      try
        try
          if Assigned(AAction) then
            AAction();
        except
          on E: Exception do
            ErrorText := E.Message;
        end;
      finally
        AsyncRef.Queue(
          procedure(AMainForm: TMainForm)
          begin
            try
              if ErrorText <> '' then
              begin
                AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt',
                  'Action failed: %s', [ErrorText]), 2);
                ShowMessage(TrFmt('Main.UI.ActionFailedFmt',
                  'Action failed: %s', [ErrorText]));
              end;
              if Assigned(AOnDone) then
                AOnDone(AMainForm);
            finally
              AMainForm.HideFlashWait;
              AMainForm.FTransientActionPending := False;
            end;
          end);
      end;
    end).Start;
end;

procedure TMainForm.EnsureStatusPanelForm;
begin
  if Assigned(FStatusPanelForm) then
    Exit;

  FStatusPanelForm := TStatusPanelForm.Create(nil);
  PositionStandaloneForm(FStatusPanelForm, 24, 72);
  FStatusPanelForm.OnPanelClose := HandleStatusPanelClose;
end;

function TMainForm.MapTaskStatusToPanelStatus(
  ATaskStatus: TOmniTaskStatus): uAppTheme.TSyncStatus;
begin
  case ATaskStatus of
    otsRunning:
      Result := uAppTheme.ssRunning;
    otsPaused:
      Result := uAppTheme.ssPaused;
    otsError:
      Result := uAppTheme.ssError;
    otsComplete:
      Result := uAppTheme.ssComplete;
  else
    Result := uAppTheme.ssIdle;
  end;
end;

function TMainForm.BuildStatusPanelTasks: TArray<TStatusPanelTaskInfo>;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  PanelTask: TStatusPanelTaskInfo;
  Count: Integer;
  UseAgent: Boolean;
begin
  SetLength(Result, 0);
  UseAgent := CanUseAgentService;
  if UseAgent then
  begin
    EnsureAgentLocalTasksLoaded;
    EnsureAgentRemoteTasksLoaded;
    EnsureAgentCloudTasksLoaded;
    SetLength(Tasks, GetAgentTotalTaskCount);
    Count := 0;
    for Task in FAgentLocalTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentRemoteTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentCloudTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
  end;

  SetLength(Result, Length(Tasks));
  Count := 0;
  for Task in Tasks do
  begin
    if not Assigned(Task) then
      Continue;

    PanelTask.Name := Task.Name;
    case Task.TaskType of
      ottRemote: PanelTask.TaskType := sptRemote;
      ottCloud: PanelTask.TaskType := sptCloud;
    else
      PanelTask.TaskType := sptLocal;
    end;
    PanelTask.Status := MapTaskStatusToPanelStatus(Task.Status);
    Result[Count] := PanelTask;
    Inc(Count);
  end;

  SetLength(Result, Count);
end;

function TMainForm.BuildStatusPanelTasksFromSnapshot: TArray<TStatusPanelTaskInfo>;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  PanelTask: TStatusPanelTaskInfo;
  Count: Integer;
begin
  SetLength(Tasks, GetAgentTotalTaskCount);
  Count := 0;

  for Task in FAgentLocalTasks do
  begin
    Tasks[Count] := Task;
    Inc(Count);
  end;
  for Task in FAgentRemoteTasks do
  begin
    Tasks[Count] := Task;
    Inc(Count);
  end;
  for Task in FAgentCloudTasks do
  begin
    Tasks[Count] := Task;
    Inc(Count);
  end;

  SetLength(Result, Count);
  Count := 0;
  for Task in Tasks do
  begin
    if not Assigned(Task) then
      Continue;

    PanelTask.Name := Task.Name;
    case Task.TaskType of
      ottRemote: PanelTask.TaskType := sptRemote;
      ottCloud: PanelTask.TaskType := sptCloud;
    else
      PanelTask.TaskType := sptLocal;
    end;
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

procedure TMainForm.RefreshStatusPanelFromSnapshot;
begin
  if Assigned(FStatusPanelForm) then
    FStatusPanelForm.SetTasks(BuildStatusPanelTasksFromSnapshot);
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

procedure TMainForm.ShowLocalSyncDialog;
var
  Dlg: TNewLocalTaskForm;
  NewTaskData: TLocalTaskData;
  Task: TOmniTask;
  CreateSucceeded: Boolean;
  CreatedName: string;
  ActionError: string;
begin
  DismissTransientUI;
  Log(Tr('Main.UI.OpeningLocalSyncDialog', 'Opening local sync editor...'), 0);
  Dlg := TNewLocalTaskForm.Create(Self);
  try
    PositionStandaloneForm(Dlg, 72, 72);
    if Dlg.ShowModal <> mrOk then
      Exit;

    // 先拷出记录再交给后台线程：对话框马上要释放，闭包不能引用 Dlg
    NewTaskData := Dlg.TaskData;

    if not CanUseAgentService then
    begin
      Log(Tr('Main.UI.LocalTaskCreateFailed', 'Failed to create local sync task'), 2);
      Exit;
    end;

    // IPC 在后台线程执行：Agent 忙时主线程同步等待会把整个界面冻住数十秒
    CreateSucceeded := False;
    CreatedName := NewTaskData.TaskName;
    ActionError := '';
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
      procedure
      begin
        Task := nil;
        try
          CreateSucceeded := FAgentSupervisor.TryAddLocalTask(NewTaskData, Task);
          if not CreateSucceeded then
            ActionError := FAgentSupervisor.LastError;
        except
          on E: Exception do
          begin
            // 异常路径下所有权仍在本地，立即释放；成功路径的所有权转交主线程回调
            CreateSucceeded := False;
            ActionError := E.Message;
            Task.Free;
            Task := nil;
          end;
        end;
      end,
      procedure(AMainForm: TMainForm)
      begin
        try
          if CreateSucceeded then
          begin
            AMainForm.Log(TrFmt('Main.UI.LocalTaskCreatedFmt',
              'Local sync task created: %s', [CreatedName]), 0);
            // 用返回值立刻上屏：Agent 快照库约 1 秒才落一轮，删掉 Task 再等快照
            // 轮询会让新任务在保存成功后头一秒内不可见（D2）。
            if Assigned(Task) then
            begin
              AMainForm.UpsertAgentTaskSnapshot(AMainForm.FAgentLocalTasks, Task);
              AMainForm.FAgentLocalTasksAuthoritativeAt := Now;
            end;
            AMainForm.RequestBackgroundSnapshotRefresh;
            AMainForm.RefreshLocalTaskList;
            AMainForm.UpdateSelfStatus;
            AMainForm.UpdateStatusBar;
          end
          else
          begin
            if ActionError <> '' then
              AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
                [ActionError]), 2)
            else
              AMainForm.Log(Tr('Main.UI.LocalTaskCreateFailed',
                'Failed to create local sync task'), 2);
          end;
        finally
          Task.Free;
        end;
      end);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowEditLocalTaskDialog(const ATaskID: string);
var
  Task: TOmniTask;
  UpdatedTask: TOmniTask;
  NewTaskData: TLocalTaskData;
  Dlg: TNewLocalTaskForm;
  UpdateSucceeded: Boolean;
  UpdatedName: string;
  ActionError: string;
begin
  Task := nil;
  if not TryGetTaskSnapshot(ATaskID, Task) then
    Exit;
  try
    if not Assigned(Task) or (Task.TaskType <> ottLocal) then
      Exit;

    Dlg := TNewLocalTaskForm.Create(Self);
    try
      PositionStandaloneForm(Dlg, 72, 72);
      Dlg.LoadTaskData(Task.LocalTaskData);
      if Dlg.ShowModal <> mrOk then
        Exit;

      // 先拷出记录再交给后台线程：对话框马上要释放，闭包不能引用 Dlg
      NewTaskData := Dlg.TaskData;

      if not CanUseAgentService then
      begin
        Log(Tr('Main.UI.LocalTaskUpdateFailed', 'Failed to update local sync task'), 2);
        Exit;
      end;

      // IPC 在后台线程执行：Agent 忙时主线程同步等待会把整个界面冻住数十秒
      UpdateSucceeded := False;
      UpdatedName := NewTaskData.TaskName;
      ActionError := '';
      ExecuteTransientBackgroundAction(
        Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
        procedure
        begin
          UpdatedTask := nil;
          try
            UpdateSucceeded := FAgentSupervisor.TryUpdateLocalTask(ATaskID,
              NewTaskData, UpdatedTask);
            if not UpdateSucceeded then
              ActionError := FAgentSupervisor.LastError;
          except
            on E: Exception do
            begin
              // 异常路径下所有权仍在本地；成功路径转交主线程回调（见 D2）
              UpdateSucceeded := False;
              ActionError := E.Message;
              UpdatedTask.Free;
              UpdatedTask := nil;
            end;
          end;
        end,
        procedure(AMainForm: TMainForm)
        begin
          try
            if UpdateSucceeded then
            begin
              AMainForm.Log(TrFmt('Main.UI.LocalTaskUpdatedFmt',
                'Local sync task updated: %s', [UpdatedName]), 0);
              if Assigned(UpdatedTask) then
              begin
                AMainForm.UpsertAgentTaskSnapshot(AMainForm.FAgentLocalTasks, UpdatedTask);
                AMainForm.FAgentLocalTasksAuthoritativeAt := Now;
              end;
              AMainForm.RequestBackgroundSnapshotRefresh;
              AMainForm.RefreshLocalTaskList;
              AMainForm.UpdateSelfStatus;
              AMainForm.UpdateStatusBar;
            end
            else
            begin
              if ActionError <> '' then
                AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
                  [ActionError]), 2)
              else
                AMainForm.Log(Tr('Main.UI.LocalTaskUpdateFailed',
                  'Failed to update local sync task'), 2);
            end;
          finally
            UpdatedTask.Free;
          end;
        end);
    finally
      Dlg.Free;
    end;
  finally
    Task.Free;
  end;
end;

procedure TMainForm.ShowCloudSyncDialog;
var
  Dlg: TNewCloudTaskForm;
  NewTaskData: TCloudTaskData;
  Task: TOmniTask;
  CreateSucceeded: Boolean;
  CreatedName: string;
  ActionError: string;
begin
  DismissTransientUI;
  Log(Tr('Main.UI.OpeningCloudSyncDialog', 'Opening cloud sync editor...'), 0);
  Dlg := TNewCloudTaskForm.Create(Self);
  try
    PositionStandaloneForm(Dlg, 72, 72);
    if Dlg.ShowModal <> mrOk then
      Exit;

    // 先拷出记录再交给后台线程：对话框马上要释放，闭包不能引用 Dlg
    NewTaskData := Dlg.TaskData;

    if not CanUseAgentService then
    begin
      Log(Tr('Main.UI.CloudTaskCreateFailed', 'Failed to create cloud sync task'), 2);
      Exit;
    end;

    // IPC 在后台线程执行，保存成功后用返回值立刻上屏（与局域网任务同路径，D2）
    CreateSucceeded := False;
    CreatedName := NewTaskData.TaskName;
    ActionError := '';
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
      procedure
      begin
        Task := nil;
        try
          CreateSucceeded := FAgentSupervisor.TryAddCloudTask(NewTaskData, Task);
          if not CreateSucceeded then
            ActionError := FAgentSupervisor.LastError;
        except
          on E: Exception do
          begin
            CreateSucceeded := False;
            ActionError := E.Message;
            Task.Free;
            Task := nil;
          end;
        end;
      end,
      procedure(AMainForm: TMainForm)
      begin
        try
          if CreateSucceeded then
          begin
            AMainForm.Log(TrFmt('Main.UI.CloudTaskCreatedFmt',
              'Cloud sync task created: %s', [CreatedName]), 0);
            if Assigned(Task) then
              AMainForm.UpsertAgentTaskSnapshot(AMainForm.FAgentCloudTasks, Task);
            AMainForm.RequestBackgroundSnapshotRefresh;
            AMainForm.RefreshCloudTaskList;
            AMainForm.UpdateSelfStatus;
            AMainForm.UpdateStatusBar;
          end
          else
          begin
            if ActionError <> '' then
              AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
                [ActionError]), 2)
            else
              AMainForm.Log(Tr('Main.UI.CloudTaskCreateFailed',
                'Failed to create cloud sync task'), 2);
          end;
        finally
          Task.Free;
        end;
      end);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowEditCloudTaskDialog(const ATaskID: string);
var
  Task: TOmniTask;
  UpdatedTask: TOmniTask;
  Dlg: TNewCloudTaskForm;
  UpdateSucceeded: Boolean;
  UpdatedName: string;
  ActionError: string;
begin
  Task := nil;
  if not TryGetTaskSnapshot(ATaskID, Task) then
    Exit;
  try
    if not Assigned(Task) or (Task.TaskType <> ottCloud) then
      Exit;

    // WebDAV 任务在表单里没有对应选项，直接编辑会被静默改成 S3（A-5）。
    // 表单不做假支持：明确拒绝并说明原因，保住数据不被悄悄改写。
    if Task.CloudTaskData.StorageType = cstWebDAV then
    begin
      ShowMessage(Tr('Main.UI.CloudTaskWebDAVEditUnsupported',
        'WebDAV 任务暂不支持在界面编辑（该存储类型尚未接入同步引擎）。'));
      Exit;
    end;

    Dlg := TNewCloudTaskForm.Create(Self);
    try
      PositionStandaloneForm(Dlg, 72, 72);
      Dlg.LoadTaskData(Task.CloudTaskData);
      if Dlg.ShowModal <> mrOk then
        Exit;

      if not CanUseAgentService then
      begin
        Log(Tr('Main.UI.CloudTaskUpdateFailed', 'Failed to update cloud sync task'), 2);
        Exit;
      end;

      UpdateSucceeded := False;
      UpdatedName := Dlg.TaskData.TaskName;
      ActionError := '';
      // TaskData 是只读属性，在后台线程闭包外先取快照，避免引用即将释放的对话框
      var EditTaskData := Dlg.TaskData;
      ExecuteTransientBackgroundAction(
        Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
        procedure
        begin
          UpdatedTask := nil;
          try
            UpdateSucceeded := FAgentSupervisor.TryUpdateCloudTask(ATaskID,
              EditTaskData, UpdatedTask);
            if not UpdateSucceeded then
              ActionError := FAgentSupervisor.LastError;
          except
            on E: Exception do
            begin
              UpdateSucceeded := False;
              ActionError := E.Message;
              UpdatedTask.Free;
              UpdatedTask := nil;
            end;
          end;
        end,
        procedure(AMainForm: TMainForm)
        begin
          try
            if UpdateSucceeded then
            begin
              AMainForm.Log(TrFmt('Main.UI.CloudTaskUpdatedFmt',
                'Cloud sync task updated: %s', [UpdatedName]), 0);
              if Assigned(UpdatedTask) then
                AMainForm.UpsertAgentTaskSnapshot(AMainForm.FAgentCloudTasks, UpdatedTask);
              AMainForm.RequestBackgroundSnapshotRefresh;
              AMainForm.RefreshCloudTaskList;
              AMainForm.UpdateSelfStatus;
              AMainForm.UpdateStatusBar;
            end
            else
            begin
              if ActionError <> '' then
                AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
                  [ActionError]), 2)
              else
                AMainForm.Log(Tr('Main.UI.CloudTaskUpdateFailed',
                  'Failed to update cloud sync task'), 2);
            end;
          finally
            UpdatedTask.Free;
          end;
        end);
    finally
      Dlg.Free;
    end;
  finally
    Task.Free;
  end;
end;

procedure TMainForm.ShowSettingsInfo;
var
  Dlg: TSettingsForm;
  ResumeTimer: Boolean;
begin
  DismissTransientUI;
  Log(Tr('Main.UI.OpeningSettings', 'Opening settings...'), 0);
  FSuspendBackgroundRefresh := True;
  ResumeTimer := Assigned(FBackgroundRefreshTimer) and FBackgroundRefreshTimer.Enabled;
  if ResumeTimer then
    FBackgroundRefreshTimer.Enabled := False;

  Dlg := nil;
  try
    Dlg := TSettingsForm.Create(nil);
    PositionStandaloneForm(Dlg, 80, 64);
    if Dlg.ShowModal = mrOk then
    begin
      InitializeLanguage;
      LoadDeviceViewMode;
      Log(Tr('Main.Logs.SettingsSaved', 'Settings saved'), 0);
      CheckSyncthingStatus;
      RefreshDeviceCards;
    end
    else
      Log(Tr('Main.Logs.SettingsCancelled', 'Settings not saved'), 1);
  finally
    Dlg.Free;
    FSuspendBackgroundRefresh := False;
    if ResumeTimer and Assigned(FBackgroundRefreshTimer) and not FIsDestroying then
      FBackgroundRefreshTimer.Enabled := True;
    RequestBackgroundSnapshotRefresh;
  end;
end;

procedure TMainForm.RefreshDeviceManagerList;
var
  Devices: TObjectList<TSTDevice>;
begin
  if not Assigned(FDeviceManagerForm) then
    Exit;

  Devices := GetOwnedDeviceSnapshot;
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
  if not Assigned(FDeviceManagerForm) then
    Exit;

  NewDevice := FDeviceManagerForm.GetNewDevice;
  try
    if CanUseAgentService and FAgentSupervisor.TryAddDevice(NewDevice) then
    begin
      Log(TrFmt('Main.Tasks.DeviceAddedSuccess', 'Device added successfully: %s', [NewDevice.Name]), 0);
      ClearAgentSnapshots;
      RefreshDeviceManagerList;
      RefreshDeviceCards;
    end
    else if TryAddLocalSyncthingDevice(NewDevice) then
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

  if CanUseAgentService and FAgentSupervisor.TryRemoveDevice(SelectedID) then
  begin
    Log(TrFmt('Main.Tasks.DeviceRemovedSuccess', 'Device removed successfully: %s...', [Copy(SelectedID, 1, 7)]), 0);
    ClearAgentSnapshots;
    RefreshDeviceManagerList;
    RefreshDeviceCards;
  end
  else if TryRemoveLocalSyncthingDevice(SelectedID) then
  begin
    Log(TrFmt('Main.Tasks.DeviceRemovedSuccess', 'Device removed successfully: %s...', [Copy(SelectedID, 1, 7)]), 0);
    RefreshDeviceManagerList;
    RefreshDeviceCards;
  end
  else
    Log(Tr('Main.Tasks.DeviceRemoveFailed', 'Failed to remove device'), 2);
end;

procedure TMainForm.ShowDevicesInfoCore;
var
  OwnedEmptyList: TObjectList<TSTDevice>;
  Devices: TObjectList<TSTDevice>;
begin
  DismissTransientUI(True);
  OwnedEmptyList := nil;
  Devices := GetOwnedDeviceSnapshot;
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
  QueueUIDelayed(1200,
    procedure(AMainForm: TMainForm)
    var
      Device: TSTDevice;
    begin
      try
        AMainForm.RefreshDeviceCards;
        if AMainForm.FindSyncthingDevice(ADeviceID, Device) then
          try
            if Device.Connected then
              AMainForm.Log(TrFmt('MachineWizard.TestConnectedFmt',
                'Machine "%s" is reachable now.', [ADeviceName]), 0)
            else
              AMainForm.Log(TrFmt('MachineWizard.TestPendingFmt',
                'Machine "%s" has been added. Waiting for the other side to accept or come online.',
                [ADeviceName]), 1);
          finally
            Device.Free;
          end
        else
          AMainForm.Log(TrFmt('MachineWizard.TestConfigOnlyFmt',
            'Machine "%s" was saved locally. Its status will appear after the device service refreshes.',
            [ADeviceName]), 1);
      finally
        AMainForm.HideInfoBanner;
      end;
    end);
end;

procedure TMainForm.OpenRemoteTaskDialogForDevice(const ADeviceID, ADeviceName: string);
begin
  ExecuteDeferredTransientAction(
    Tr('Main.UI.LoadingDevices', '正在加载设备...'),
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
  StartedTask: TOmniTask;
begin
  DismissTransientUI(True);
  Devices := GetOwnedDeviceSnapshot;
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
      ExistingTask := nil;
      Task := nil;
      StartedTask := nil;
      TryGetTaskSnapshot(Dlg.TaskData.FolderID, ExistingTask);
      if CanUseAgentService then
      begin
        if not Assigned(ExistingTask) then
          FAgentSupervisor.TryAddRemoteTask(Dlg.TaskData, Task)
        else
          Task := CloneTaskForUI(ExistingTask);
      end;

      if Assigned(Task) then
      begin
        if Assigned(ExistingTask) and (ExistingTask.TaskType = ottRemote) then
          ShowMessage(Tr('RemoteCommand.DuplicateFolder',
            'A remote task with the same folder ID already exists. Import cancelled'))
        else
        begin
          if CanUseAgentService then
            FAgentSupervisor.TryStartTask(ottRemote, Task.ID, StartedTask);
          Log(TrFmt('Main.UI.RemoteTaskCreatedFmt', 'Created remote sync task: %s -> %s',
            [Dlg.TaskData.FolderLabel, ADeviceName]), 0);
          ClearAgentSnapshots;
          ShowGeneratedRemoteCommands(Dlg.TaskData);
        end;
        UpdateStatusBar;
        UpdateSelfStatus;
      end
      else
        Log(Tr('Main.UI.RemoteTaskCreateFailed', 'Failed to create remote sync task'), 2);
      StartedTask.Free;
      if CanUseAgentService then
        Task.Free;
      ExistingTask.Free;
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

function TMainForm.FindSyncthingDevice(const ADeviceID: string;
  out ADevice: TSTDevice): Boolean;
var
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
  UseAgent: Boolean;
begin
  Result := False;
  ADevice := nil;
  Devices := nil;
  UseAgent := CanUseAgentService;
  if UseAgent then
  begin
    if not EnsureAgentDevicesLoaded then
      Exit;
    Devices := FAgentDevices;
  end
  else
    Devices := GetLocalSyncthingDeviceSnapshot;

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
    if not UseAgent then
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

    if CanUseAgentService then
      Result := FAgentSupervisor.TryAddDevice(NewDevice)
    else
      Result := TryAddLocalSyncthingDevice(NewDevice);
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
  StartedTask: TOmniTask;
  I: Integer;
  IsUpdate: Boolean;
begin
  Result := False;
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

  ExistingTask := nil;
  TryGetTaskSnapshot(ACommand.FolderID, ExistingTask);
  if Assigned(ExistingTask) and (ExistingTask.TaskType <> ottRemote) then
  begin
    ShowMessage(Tr('RemoteCommand.DuplicateFolder',
      'A remote task with the same folder ID already exists. Import cancelled'));
    ExistingTask.Free;
    Exit;
  end;

  if not EnsureRemoteCommandDevice(ACommand) then
  begin
    ExistingTask.Free;
    Exit;
  end;

  if not TRemoteSyncModeDialog.Execute(ACommand.OwnerSyncType, SelectedMode) then
  begin
    ExistingTask.Free;
    Exit;
  end;

  Devices := GetOwnedDeviceSnapshot;
  if (Devices = nil) or (Devices.Count = 0) then
  begin
    Devices.Free;
    ExistingTask.Free;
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

    Task := nil;
    StartedTask := nil;
    if IsUpdate then
    begin
      if CanUseAgentService then
      begin
        if not FAgentSupervisor.TryUpdateRemoteTask(ExistingTask.ID, Dlg.TaskData, Task) then
          Exit;
        FreeAndNil(Task);
      end
      else
        Exit;
      ShowMessage(TrFmt('TaskManager.Core.UpdatedRemoteTask', 'Remote task updated: %s',
        [Dlg.TaskData.FolderLabel]));
    end
    else
    begin
      ExistingTask.Free;
      ExistingTask := nil;
      TryGetTaskSnapshot(Dlg.TaskData.FolderID, ExistingTask);
      if Assigned(ExistingTask) then
      begin
        ShowMessage(Tr('RemoteCommand.DuplicateFolder',
          'A remote task with the same folder ID already exists. Import cancelled'));
        Exit;
      end;

      if CanUseAgentService then
      begin
        if not FAgentSupervisor.TryAddRemoteTask(Dlg.TaskData, Task) then
          Exit;
      end;
      if not Assigned(Task) then
        Exit;

      if CanUseAgentService then
      begin
        if not FAgentSupervisor.TryStartTask(ottRemote, Task.ID, StartedTask) then
          Exit;
      end;
      ShowMessage(Tr('RemoteCommand.ImportSuccess',
        'Remote sync created and started'));
    end;

    ClearAgentSnapshots;
    UpdateStatusBar;
    UpdateSelfStatus;
    Result := True;
  finally
    StartedTask.Free;
    if CanUseAgentService then
      Task.Free;
    ExistingTask.Free;
    Devices.Free;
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

procedure TMainForm.HandleMachineAddClick(Sender: TObject);
var
  DeviceID: string;
  DeviceName: string;
  ExistingDevice: TSTDevice;
  NewDevice: TSTDevice;
  Addresses: TArray<string>;
begin
  try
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

      if CanUseAgentService then
      begin
        if not FAgentSupervisor.TryAddDevice(NewDevice) then
        begin
          Log(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]), 2);
          ShowMessage(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]));
          Exit;
        end;
        ClearAgentSnapshots;
      end
      else
      begin
        if not TryAddLocalSyncthingDevice(NewDevice) then
        begin
          Log(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]), 2);
          ShowMessage(TrFmt('Main.UI.AddDeviceFailed', 'Failed to add device: %s', [DeviceName]));
          Exit;
        end;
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

procedure TMainForm.HandleHeaderCloudSyncClick(Sender: TObject);
begin
  try
    if Assigned(FMainTabs) then
      FMainTabs.ActiveTab := FTabSyncList;
    if Assigned(FSyncTabs) then
      FSyncTabs.ActiveTab := FTabCloudSync;
    EnsureCloudSyncPageCreated;
    ShowCloudSyncDialog;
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
    ShowMessage(Tr('Common.ClipboardAccessFailed', 'Cannot access clipboard'));

    Exit;
  end;
  Log(Tr('Main.UI.LocalDeviceIDCopied', 'Local device ID copied'), 0);
  ShowInfoBanner(Tr('Main.UI.LocalDeviceIDCopied', 'Local device ID copied'));
  QueueUIDelayed(1200,
    procedure(AMainForm: TMainForm)
    begin
      AMainForm.HideInfoBanner;
    end);
end;

procedure TMainForm.HandleMainTabsChange(Sender: TObject);
begin
  if Assigned(FMainTabs) then
  begin
    if FMainTabs.ActiveTab = FTabMachineList then
    begin
      // Don't invalidate snapshot here — it clears FAgentSyncthingStatus
      // which makes IsSyncthingServiceConnected return False, preventing
      // device cards from rendering. Let background refresh update data.
      // InvalidateAgentDeviceSnapshot;
      EnsureMachinePageCreated
    end
    else if FMainTabs.ActiveTab = FTabLogWindow then
      EnsureLogPageCreated
    else if FMainTabs.ActiveTab = FTabFeatureIntro then
    begin
      EnsureFeatureIntroPageCreated;
      Exit;
    end;
    RefreshCurrentMainTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
  end;
end;

procedure TMainForm.HandleSyncTabsChange(Sender: TObject);
begin
  if Assigned(FSyncTabs) then
  begin
    if FSyncTabs.ActiveTab = FTabRemoteSync then
      EnsureRemoteSyncPageCreated
    else if FSyncTabs.ActiveTab = FTabCloudSync then
      EnsureCloudSyncPageCreated;
    RefreshCurrentSyncTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
  end;
end;

procedure TMainForm.HandleMachineRefreshClick(Sender: TObject);
begin
  InvalidateAgentDeviceSnapshot;
  if CanUseAgentService and Assigned(FAgentSupervisor) then
    FAgentSupervisor.TryWarmupSyncthing;
  RefreshCurrentMainTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
end;

procedure TMainForm.HandleLocalTaskRefreshClick(Sender: TObject);
begin
  if Assigned(FAgentLocalTasks) then
    FAgentLocalTasks.Clear;
  FAgentLocalTasksTick := 0;
  RefreshCurrentSyncTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
end;

procedure TMainForm.HandleRemoteTaskRefreshClick(Sender: TObject);
begin
  if Assigned(FAgentRemoteTasks) then
    FAgentRemoteTasks.Clear;
  FAgentRemoteTasksTick := 0;
  RefreshCurrentSyncTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
end;

// §3.4 远程任务向导入口：空页签的用户从这里获得"下一步该做什么"
procedure TMainForm.HandleRemoteTaskWizardClick(Sender: TObject);
begin
  if Assigned(FMainTabs) then
    FMainTabs.ActiveTab := FTabSyncList;
  if Assigned(FSyncTabs) then
    FSyncTabs.ActiveTab := FTabRemoteSync;
  ShowRemoteTaskWizard;
end;

// 向导内"打开设备管理"：复用主界面的设备管理窗体做设备发现
procedure TMainForm.HandleWizardOpenDeviceManager(Sender: TObject);
begin
  ShowDevicesInfoCore;
end;

procedure TMainForm.ShowRemoteTaskWizard;
var
  TaskData: TRemoteTaskData;
begin
  EnsureRemoteSyncPageCreated;

  if TRemoteTaskWizardForm.Execute(Self, FLocalSyncthingAPI,
    HandleWizardOpenDeviceManager, WizardCreateRemoteTask, TaskData) then
  begin
    // 创建与启动已在回调内同步完成（向导第 1 步已验证同步服务在线，IPC 走本地
    // 管道，量级在百毫秒）；这里只把结果落到日志与列表。
    Log(TrFmt('Main.UI.RemoteTaskCreatedFmt',
      'Created remote sync task: %s -> %s',
      [TaskData.LocalPath, TaskData.FolderLabel]), 0);
    ClearAgentSnapshots;
    RequestBackgroundSnapshotRefresh;
    RefreshRemoteTaskList;
    UpdateSelfStatus;
    UpdateStatusBar;
  end;
end;

function TMainForm.WizardCreateRemoteTask(const ATaskData: TRemoteTaskData;
  out AFolderID: string): Boolean;
var
  AddedTask: TOmniTask;
  StartedTask: TOmniTask;
  TaskID: string;
begin
  // 向导"创建并启动"：同步完成创建 + 启动，FolderID 回传给向导用于展示首轮进度。
  // 向导第 1 步已确认本机 Syncthing 在线，两条 IPC 都是本地管道调用。
  AFolderID := '';
  Result := False;
  AddedTask := nil;
  StartedTask := nil;
  TaskID := '';
  if not CanUseAgentService or not Assigned(FAgentSupervisor) then
    Exit;

  if not FAgentSupervisor.TryAddRemoteTask(ATaskData, AddedTask) then
    Exit;
  if not Assigned(AddedTask) then
    Exit;
  try
    AFolderID := AddedTask.RemoteTaskData.FolderID;
    TaskID := AddedTask.ID;
    // 立刻上屏（不等快照轮询，与 D2 同路径）
    UpsertAgentTaskSnapshot(FAgentRemoteTasks, AddedTask);
  finally
    AddedTask.Free;
  end;

  // 注意：TryStartTask 的 out 参数会整体覆盖传入引用，必须用独立变量，
  // 否则上面已释放所有权的 AddedTask 引用被丢掉变成泄漏。
  Result := FAgentSupervisor.TryStartTask(ottRemote, TaskID, StartedTask);
  if Assigned(StartedTask) then
    StartedTask.Free;

  RequestBackgroundSnapshotRefresh;
  RefreshRemoteTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleCloudTaskRefreshClick(Sender: TObject);
begin
  if Assigned(FAgentCloudTasks) then
    FAgentCloudTasks.Clear;
  FAgentCloudTasksTick := 0;
  RefreshCurrentSyncTabAsync(Tr('Main.UI.Refreshing', '正在刷新...'));
end;

procedure TMainForm.HandleCloudTaskOpenFolderClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
  begin
    Log(Tr('Main.UI.PathMissing', '路径为空'), 1);
    Exit;
  end;

  if not TDirectory.Exists(Button.TagString) and not TFile.Exists(Button.TagString) then
  begin
    ShowMessage(TrFmt('Main.UI.PathNotFoundFmt', '路径不存在: %s', [Button.TagString]));
    Log(TrFmt('Main.UI.PathNotFoundFmt', '路径不存在: %s', [Button.TagString]), 2);
    Exit;
  end;

  TPlatformUtils.OpenFile(Button.TagString);
end;

procedure TMainForm.HandleCloudTaskToggleClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
  TaskID: string;
  TaskName: string;
  WasRunning: Boolean;
  ActionSucceeded: Boolean;
  ActionError: string;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
  begin
    Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
    RefreshCloudTaskList;
    Exit;
  end;
  try
    if not Assigned(Task) or (Task.TaskType <> ottCloud) then
    begin
      Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
      Exit;
    end;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
    begin
      RefreshCloudTaskList;
      UpdateSelfStatus;
      UpdateStatusBar;
      Exit;
    end;

    TaskID := Task.ID;
    TaskName := Task.Name;
    WasRunning := Task.Status = otsRunning;
    ActionSucceeded := False;
    ActionError := '';
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
      procedure
      var
        UpdatedTask: TOmniTask;
      begin
        UpdatedTask := nil;
        try
          if WasRunning then
            ActionSucceeded := FAgentSupervisor.TryStopTask(ottCloud, TaskID, UpdatedTask)
          else
            ActionSucceeded := FAgentSupervisor.TryStartTask(ottCloud, TaskID, UpdatedTask);
          if not ActionSucceeded then
            ActionError := FAgentSupervisor.LastError;
        finally
          UpdatedTask.Free;
        end;
      end,
      procedure(AMainForm: TMainForm)
      begin
        if not ActionSucceeded then
          AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
            [ActionError]), 2)
        else if WasRunning then
          AMainForm.Log(TrFmt('TaskManager.Core.PausedCloudTask',
            'Paused cloud task: %s', [TaskName]), 0)
        else
          AMainForm.Log(TrFmt('TaskManager.Core.StartedCloudTask',
            'Started cloud task: %s', [TaskName]), 0);

        AMainForm.ClearAgentSnapshots;
        AMainForm.RequestBackgroundSnapshotRefresh;
        AMainForm.RefreshCloudTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  finally
    Task.Free;
  end;
end;

procedure TMainForm.HandleCloudTaskEditClick(Sender: TObject);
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
    ShowEditCloudTaskDialog(Button.TagString);
  except
    on E: Exception do
    begin
      Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]), 2);
      ShowMessage(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s', [E.Message]));
    end;
  end;
end;

procedure TMainForm.HandleCloudTaskDeleteClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
  TaskID: string;
  TaskName: string;
  DeleteSucceeded: Boolean;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
    Exit;
  try
    if not Assigned(Task) or (Task.TaskType <> ottCloud) then
      Exit;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
      Exit;

    TaskID := Task.ID;
    TaskName := Task.Name;

    // 删除网盘任务只会移除本地任务配置，不动云端文件；仍做二次确认防止误删
    if not TSimpleConfirmDialog.Execute(
      Tr('Common.Confirm', 'Confirm'),
      TrFmt('Main.UI.CloudTaskDeleteConfirmFmt',
        '确定要删除网盘同步任务 "%s" 吗？删除后该任务将不再同步，云端已上传的文件不会被删除。',
        [TaskName]),
      Tr('Common.Delete', '删除'),
      Tr('Common.Cancel', 'Cancel')) then
      Exit;

    DeleteSucceeded := False;
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskDeleteProcessing', '正在删除任务...'),
      procedure
      begin
        DeleteSucceeded := FAgentSupervisor.TryDeleteTask(ottCloud, TaskID);
      end,
      procedure(AMainForm: TMainForm)
      begin
        if DeleteSucceeded then
        begin
          AMainForm.ClearAgentSnapshots;
          AMainForm.RequestBackgroundSnapshotRefresh;
          AMainForm.Log(TrFmt('Main.UI.CloudTaskDeletedFmt',
            'Cloud sync task deleted: %s', [TaskName]), 1);
        end;
        if not DeleteSucceeded then
          AMainForm.Log(Tr('Main.UI.CloudTaskDeleteFailed',
            'Failed to delete cloud sync task'), 2);
        AMainForm.RefreshCloudTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  finally
    Task.Free;
  end;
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
  TaskID: string;
  TaskName: string;
  WasRunning: Boolean;
  ActionSucceeded: Boolean;
  ActionError: string;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
  begin
    Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
    RefreshLocalTaskList;
    Exit;
  end;
  try
    if not Assigned(Task) or (Task.TaskType <> ottLocal) then
    begin
      Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
      Exit;
    end;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
    begin
      RefreshLocalTaskList;
      UpdateSelfStatus;
      UpdateStatusBar;
      Exit;
    end;

    TaskID := Task.ID;
    TaskName := Task.Name;
    WasRunning := Task.Status = otsRunning;
    ActionSucceeded := False;
    ActionError := '';
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
      procedure
      var
        UpdatedTask: TOmniTask;
      begin
        UpdatedTask := nil;
        try
          if WasRunning then
            ActionSucceeded := FAgentSupervisor.TryStopTask(ottLocal, TaskID, UpdatedTask)
          else
            ActionSucceeded := FAgentSupervisor.TryStartTask(ottLocal, TaskID, UpdatedTask);
          if not ActionSucceeded then
            ActionError := FAgentSupervisor.LastError;
        finally
          UpdatedTask.Free;
        end;
      end,
      procedure(AMainForm: TMainForm)
      begin
        if not ActionSucceeded then
          AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
            [ActionError]), 2)
        else if WasRunning then
          AMainForm.Log(TrFmt('TaskManager.Core.PausedLocalTask',
            'Paused local task: %s', [TaskName]), 0)
        else
          AMainForm.Log(TrFmt('TaskManager.Core.StartedLocalTask',
            'Started local task: %s', [TaskName]), 0);

        AMainForm.ClearAgentSnapshots;
        AMainForm.RequestBackgroundSnapshotRefresh;
        AMainForm.RefreshLocalTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  finally
    Task.Free;
  end;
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
  TaskID: string;
  TaskName: string;
  DeleteSucceeded: Boolean;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
    Exit;
  try
    if not Assigned(Task) or (Task.TaskType <> ottLocal) then
    begin
      ShowMessage(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'));
      Exit;
    end;
    TaskName := Task.Name;
    TaskID := Task.ID;
    DeleteSucceeded := False;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
    begin
      Log(Tr('Main.UI.LocalTaskDeleteFailed', 'Failed to delete local sync task'), 2);
      Exit;
    end;

    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskDeleteProcessing', '正在删除任务...'),
      procedure
      begin
        DeleteSucceeded := FAgentSupervisor.TryDeleteTask(ottLocal, TaskID);
      end,
      procedure(AMainForm: TMainForm)
      begin
        if DeleteSucceeded then
        begin
          AMainForm.ClearAgentSnapshots;
          AMainForm.RequestBackgroundSnapshotRefresh;
          AMainForm.Log(TrFmt('Main.UI.LocalTaskDeletedFmt',
            'Local sync task deleted: %s', [TaskName]), 1);
        end
        else
          AMainForm.Log(Tr('Main.UI.LocalTaskDeleteFailed',
            'Failed to delete local sync task'), 2);

        AMainForm.RefreshLocalTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  finally
    Task.Free;
  end;
end;

procedure TMainForm.HandleRemoteTaskOpenFolderClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
  begin
    Log(Tr('Main.UI.PathMissing', '路径为空'), 1);
    Exit;
  end;

  if not TDirectory.Exists(Button.TagString) and not TFile.Exists(Button.TagString) then
  begin
    ShowMessage(TrFmt('Main.UI.PathNotFoundFmt', '路径不存在: %s', [Button.TagString]));
    Log(TrFmt('Main.UI.PathNotFoundFmt', '路径不存在: %s', [Button.TagString]), 2);
    Exit;
  end;

  TPlatformUtils.OpenFile(Button.TagString);
end;

procedure TMainForm.HandleRemoteTaskToggleClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
  TaskID: string;
  TaskName: string;
  WasRunning: Boolean;
  ActionSucceeded: Boolean;
  ActionError: string;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
  begin
    Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
    RefreshRemoteTaskList;
    Exit;
  end;
  try
    if not Assigned(Task) or (Task.TaskType <> ottRemote) then
    begin
      Log(Tr('Main.UI.TaskNotFound', 'Task not found. Refresh the list and try again.'), 1);
      Exit;
    end;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
    begin
      RefreshRemoteTaskList;
      UpdateSelfStatus;
      UpdateStatusBar;
      Exit;
    end;

    TaskID := Task.ID;
    TaskName := Task.Name;
    WasRunning := Task.Status = otsRunning;
    ActionSucceeded := False;
    ActionError := '';
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskActionProcessing', '正在处理任务...'),
      procedure
      var
        UpdatedTask: TOmniTask;
      begin
        UpdatedTask := nil;
        try
          if WasRunning then
            ActionSucceeded := FAgentSupervisor.TryStopTask(ottRemote, TaskID, UpdatedTask)
          else
            ActionSucceeded := FAgentSupervisor.TryStartTask(ottRemote, TaskID, UpdatedTask);
          if not ActionSucceeded then
            ActionError := FAgentSupervisor.LastError;
        finally
          UpdatedTask.Free;
        end;
      end,
      procedure(AMainForm: TMainForm)
      begin
        if not ActionSucceeded then
          AMainForm.Log(TrFmt('Main.UI.ActionFailedFmt', 'Action failed: %s',
            [ActionError]), 2)
        else if WasRunning then
          AMainForm.Log(TrFmt('TaskManager.Core.PausedRemoteTask',
            'Paused remote task: %s', [TaskName]), 0)
        else
          AMainForm.Log(TrFmt('TaskManager.Core.StartedRemoteTask',
            'Started remote task: %s', [TaskName]), 0);

        AMainForm.ClearAgentSnapshots;
        AMainForm.RequestBackgroundSnapshotRefresh;
        AMainForm.RefreshRemoteTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  finally
    Task.Free;
  end;
end;

procedure TMainForm.HandleRemoteTaskDeleteClick(Sender: TObject);
var
  Button: TButton;
  Task: TOmniTask;
  TaskID: string;
  TaskName: string;
  DeleteSucceeded: Boolean;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  Task := nil;
  if not TryGetTaskSnapshot(Button.TagString, Task) then
    Exit;
  try
    if not Assigned(Task) or (Task.TaskType <> ottRemote) then
      Exit;

    if not CanUseAgentService or not Assigned(FAgentSupervisor) then
      Exit;

    TaskID := Task.ID;
    TaskName := Task.Name;

    // 删除远程同步任务会同时从 Syncthing 移除共享文件夹配置（RemoveFolder），
    // 属于不可逆操作 —— 删除前必须二次确认，防止误删导致同步停摆。
    if not TSimpleConfirmDialog.Execute(
      Tr('Common.Confirm', 'Confirm'),
      TrFmt('Main.UI.RemoteTaskDeleteConfirmFmt',
        '确定要删除远程同步任务 "%s" 吗？删除后将从 Syncthing 移除该共享文件夹，对端将不再收到该文件夹的同步。',
        [TaskName]),
      Tr('Common.Delete', '删除'),
      Tr('Common.Cancel', 'Cancel')) then
      Exit;

    DeleteSucceeded := False;
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.TaskDeleteProcessing', '正在删除任务...'),
      procedure
      begin
        DeleteSucceeded := FAgentSupervisor.TryDeleteTask(ottRemote, TaskID);
      end,
      procedure(AMainForm: TMainForm)
      begin
        if DeleteSucceeded then
        begin
          AMainForm.ClearAgentSnapshots;
          AMainForm.RequestBackgroundSnapshotRefresh;
          AMainForm.Log(TrFmt('Main.UI.RemoteTaskDeletedFmt',
            'Remote sync task deleted: %s', [TaskName]), 1);
        end;
        if not DeleteSucceeded then
          AMainForm.Log(Tr('Main.UI.RemoteTaskDeleteFailed',
            'Failed to delete remote sync task'), 2);
        AMainForm.RefreshRemoteTaskList;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end)
  finally
    Task.Free;
  end;
end;

procedure TMainForm.HandleCardSyncClick(Sender: TObject);
var
  Card: TFrameDeviceCard;
begin
  if not (Sender is TFrameDeviceCard) then
    Exit;

  Card := TFrameDeviceCard(Sender);
  if SameText(Card.DeviceID, GetLocalDeviceID) then
  begin
    ShowMessage(Tr('Main.UI.CannotSyncWithSelf', 'Cannot sync with the local machine'));
    Exit;
  end;
  OpenRemoteTaskDialogForDevice(Card.DeviceID, Card.DeviceName);
end;

procedure TMainForm.HandleCardFilesDropped(Sender: TObject; const AFiles: TArray<string>);
begin
  Log(Tr('Main.UI.FilesDroppedUnavailable', 'File drop is not available in this build'), 1);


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
  if SameText(Button.TagString, GetLocalDeviceID) then
  begin
    ShowMessage(Tr('Main.UI.CannotSyncWithSelf', 'Cannot sync with the local machine'));
    Exit;
  end;
  if FindSyncthingDevice(Button.TagString, Device) then
    try
      DeviceName := Device.Name;
    finally
      Device.Free;
    end;
  OpenRemoteTaskDialogForDevice(Button.TagString, DeviceName);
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
  DeviceID: string;
  DeviceHint: string;
  RemoveSucceeded: Boolean;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) = '' then
    Exit;
  DeviceID := Button.TagString;
  DeviceHint := Button.Hint;
  if CanUseAgentService and Assigned(FAgentSupervisor) then
  begin
    RemoveSucceeded := False;
    ExecuteTransientBackgroundAction(
      Tr('Main.UI.DeviceRemoveProcessing', '正在移除设备...'),
      procedure
      begin
        RemoveSucceeded := FAgentSupervisor.TryRemoveDevice(DeviceID);
      end,
      procedure(AMainForm: TMainForm)
      begin
        if RemoveSucceeded then
        begin
          AMainForm.ClearAgentSnapshots;
          AMainForm.RequestBackgroundSnapshotRefresh;
          AMainForm.Log(TrFmt('Main.UI.DeviceRemovedFmt',
            'Removed machine: %s', [DeviceHint]), 1);
        end;
        if not RemoveSucceeded then
          AMainForm.Log(Tr('Main.UI.DeviceRemoveFailed',
            'Failed to remove machine'), 2);
        AMainForm.RefreshDeviceCards;
        AMainForm.UpdateSelfStatus;
        AMainForm.UpdateStatusBar;
      end);
  end
  else if TryRemoveLocalSyncthingDevice(DeviceID) then
  begin
    Log(TrFmt('Main.UI.DeviceRemovedFmt', 'Removed machine: %s', [DeviceHint]), 1);
    RefreshDeviceCards;
    UpdateSelfStatus;
    UpdateStatusBar;
  end;
end;

class function TMainForm.ShortDisplayDeviceID(const ADeviceID: string): string;
begin
  Result := Trim(ADeviceID);
  if Result = '' then
    Exit(Tr('Main.UI.DevicePending', '待处理'));
  if Length(Result) > 15 then
    Result := Copy(Result, 1, 12) + '...';
end;

procedure TMainForm.Log(const AMessage: string; ALevel: Integer);
const
  MAX_LOG_LINES = 500;
var
  Prefix: string;
  Line: string;
begin
  if FIsDestroying or (csDestroying in ComponentState) or not Assigned(FLogBuffer) then
    Exit;

  case ALevel of
    1: Prefix := '[WARN]';
    2: Prefix := '[ERR ]';
  else
    Prefix := '[INFO]';
  end;

  Line := Format('%s %s %s', [FormatDateTime('hh:nn:ss', Now), Prefix, AMessage]);
  try
    FLogBuffer.Add(Line);
    AppendLogLine(MemoLog, Line);
    if IsSyncLogMessage(AMessage) then
      AppendLogLine(FMemoLogSync, Line);
    if IsMachineLogMessage(AMessage) then
      AppendLogLine(FMemoLogMachine, Line);
    if ALevel >= 2 then
      AppendLogLine(FMemoLogError, Line);

    while FLogBuffer.Count > MAX_LOG_LINES do
      FLogBuffer.Delete(0);
  except
    // Logging should never destabilize the main window.
  end;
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
    'deepsync-ui-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.log');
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

  if CanUseAgentService then
  begin
    EnsureAgentLocalTasksLoaded;
    EnsureAgentRemoteTasksLoaded;
    EnsureAgentCloudTasksLoaded;
    EnsureAgentSyncthingStatusLoaded;
    RunningCount := GetAgentRunningTaskCount;
    PausedCount := GetAgentPausedTaskCount;
    if Assigned(LblStatusInfo) then
      LblStatusInfo.Text := TrFmt('Main.StatusBarFmt', '总任务 %d | 运行 %d | 暂停 %d | 在线设备 %d | 服务 %s',
        [GetAgentTotalTaskCount, RunningCount, PausedCount, GetSnapshotOnlineDeviceCount, GetServiceStateText]);
    RefreshStatusPanel;
    Exit;
  end;

  if Assigned(LblStatusInfo) then
    LblStatusInfo.Text := TrFmt('Main.StatusBarFmt', '总任务 %d | 运行 %d | 暂停 %d | 在线设备 %d | 服务 %s',
      [GetSnapshotTaskCount, RunningCount, PausedCount, GetSnapshotOnlineDeviceCount, GetServiceStateText]);
  RefreshStatusPanel;
end;

procedure TMainForm.UpdateStatusBarFromSnapshot;
var
  RunningCount: Integer;
  PausedCount: Integer;
begin
  RunningCount := GetAgentRunningTaskCount;
  PausedCount := GetAgentPausedTaskCount;

  if Assigned(LblStatusInfo) then
    LblStatusInfo.Text := TrFmt('Main.StatusBarFmt',
      '总任务 %d | 运行 %d | 暂停 %d | 在线设备 %d | 服务 %s',
      [GetSnapshotTaskCountFromSnapshot, RunningCount, PausedCount,
       GetSnapshotOnlineDeviceCountFromSnapshot, GetServiceStateTextFromSnapshot]);

  RefreshStatusPanelFromSnapshot;
end;

procedure TMainForm.StartAllTasks;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  UpdatedTask: TOmniTask;
  Count: Integer;
  UseAgent: Boolean;
begin
  UseAgent := CanUseAgentService;
  if UseAgent then
  begin
    EnsureAgentLocalTasksLoaded;
    EnsureAgentRemoteTasksLoaded;
    EnsureAgentCloudTasksLoaded;
    SetLength(Tasks, GetAgentTotalTaskCount);
    Count := 0;
    for Task in FAgentLocalTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentRemoteTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentCloudTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
  end
  else
    Exit;

  for Task in Tasks do
  begin
    if not Assigned(Task) or not Task.Enabled then
      Continue;
    if Task.Status = otsRunning then
      Continue;

    case Task.TaskType of
      ottLocal, ottRemote, ottCloud:
        begin
          if UseAgent then
          begin
            UpdatedTask := nil;
            try
              FAgentSupervisor.TryStartTask(Task.TaskType, Task.ID, UpdatedTask);
            finally
              UpdatedTask.Free;
            end;
          end
        end;
    end;
  end;

  ClearAgentSnapshots;
  RefreshLocalTaskList;
  if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabRemoteSync) then
  begin
    EnsureRemoteSyncPageCreated;
    RefreshRemoteTaskList;
  end;
  if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabCloudSync) then
  begin
    EnsureCloudSyncPageCreated;
    RefreshCloudTaskList;
  end;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.PauseAllTasks;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  UpdatedTask: TOmniTask;
  Count: Integer;
  UseAgent: Boolean;
begin
  UseAgent := CanUseAgentService;
  if UseAgent then
  begin
    EnsureAgentLocalTasksLoaded;
    EnsureAgentRemoteTasksLoaded;
    EnsureAgentCloudTasksLoaded;
    SetLength(Tasks, GetAgentTotalTaskCount);
    Count := 0;
    for Task in FAgentLocalTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentRemoteTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
    for Task in FAgentCloudTasks do
    begin
      Tasks[Count] := Task;
      Inc(Count);
    end;
  end
  else
    Exit;

  for Task in Tasks do
  begin
    if not Assigned(Task) or (Task.Status <> otsRunning) then
      Continue;

    case Task.TaskType of
      ottLocal, ottRemote, ottCloud:
        begin
          if UseAgent then
          begin
            UpdatedTask := nil;
            try
              FAgentSupervisor.TryStopTask(Task.TaskType, Task.ID, UpdatedTask);
            finally
              UpdatedTask.Free;
            end;
          end
        end;
    end;
  end;

  ClearAgentSnapshots;
  RefreshLocalTaskList;
  if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabRemoteSync) then
  begin
    EnsureRemoteSyncPageCreated;
    RefreshRemoteTaskList;
  end;
  if Assigned(FSyncTabs) and (FSyncTabs.ActiveTab = FTabCloudSync) then
  begin
    EnsureCloudSyncPageCreated;
    RefreshCloudTaskList;
  end;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

{$IFDEF MSWINDOWS}
procedure TMainForm.EnsureTrayIcon;
begin
  if not Assigned(FTrayIcon) then
  begin
    FTrayIcon := TTrayIcon.Create(Self);
    FTrayIcon.OnClick := HandleTrayToggle;
    FTrayIcon.OnDblClick := HandleTrayShow;
    FTrayIcon.OnShowClick := HandleTrayShow;
    FTrayIcon.OnExitClick := HandleTrayExit;
    FTrayIcon.OnStartAllClick := HandleTrayStartAll;
    FTrayIcon.OnPauseAllClick := HandleTrayPauseAll;
    FTrayIcon.OnQueryTooltip := HandleTrayQueryTooltip;
  end;
  FTrayIcon.Show;
end;

procedure TMainForm.ApplyTaskbarVisibility(const AShowInTaskbar: Boolean);
var
  Wnd: HWND;
begin
  Wnd := ApplicationHWND;
  if Wnd = 0 then
    Exit;

  if AShowInTaskbar then
  begin
    Winapi.Windows.SetWindowText(Wnd, PChar(Caption));
    Winapi.Windows.ShowWindow(Wnd, Winapi.Windows.SW_SHOWNOACTIVATE);
  end
  else
    Winapi.Windows.ShowWindow(Wnd, Winapi.Windows.SW_HIDE);
end;

procedure TMainForm.RestoreMainWindowFromTray;
begin
  WindowState := TWindowState.wsNormal;
  ApplyTaskbarVisibility(True);
  Show;
  BringToFront;
end;

procedure TMainForm.HandleTrayToggle(Sender: TObject);
begin
  ToggleMainWindow;
end;

procedure TMainForm.HandleTrayShow(Sender: TObject);
begin
  RestoreMainWindowFromTray;
end;

procedure TMainForm.HandleTrayExit(Sender: TObject);
begin
  FAllowCloseToExit := True;
  Close;
end;

procedure TMainForm.HandleTrayStartAll(Sender: TObject);
begin
  StartAllTasks;
end;

procedure TMainForm.HandleTrayPauseAll(Sender: TObject);
begin
  PauseAllTasks;
end;

procedure TMainForm.HandleTrayQueryTooltip(Sender: TObject; var ATooltip: string);
begin
  ATooltip := Caption + sLineBreak + LblStatusInfo.Text;
end;
{$ENDIF}

procedure TMainForm.ToggleMainWindow;
begin
  if Visible then
    MinimizeToTray(False)
  else
    {$IFDEF MSWINDOWS}
    RestoreMainWindowFromTray
    {$ELSE}
    begin
      WindowState := TWindowState.wsNormal;
      Show;
      BringToFront;
    end
    {$ENDIF};
end;

procedure TMainForm.MinimizeToTray(const AShowBalloon: Boolean);
begin
  DismissTransientUI;
  {$IFDEF MSWINDOWS}
  EnsureTrayIcon;
  {$ENDIF}
  Hide;
  {$IFDEF MSWINDOWS}
  ApplyTaskbarVisibility(False);
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  if AShowBalloon and Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon(
      Tr('Minimized', 'Minimized to system tray'),
      Tr('MinimizedBalloon',
        'Program minimized to tray, double-click icon to open main window'));
  {$ENDIF}
end;

procedure TMainForm.DismissTransientUI(const AKeepWait: Boolean);
begin
  HideStatusPanel;
  if not AKeepWait then
    HideFlashWait;
end;

end.
