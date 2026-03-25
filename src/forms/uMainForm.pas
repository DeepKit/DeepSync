unit uMainForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.StrUtils,
  System.Generics.Collections, System.IOUtils, System.Rtti,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.Objects,
  FMX.Layouts, FMX.StdCtrls, FMX.Controls.Presentation, FMX.ScrollBox, FMX.Memo,
  FMX.Effects, FMX.Memo.Types, FMX.ListBox, FMX.Platform,
  uAppTheme, uFrameDeviceCard, uFrameQuickTransmit, uTaskManager,
  uDeviceManagerForm, uSettingsForm,
  uSyncthingModels,
  uQuickShareManager, uScreenShareForm, uStatusPanelForm, uStatusPanelFrame,
  uNewRemoteTaskForm, uRemoteSyncCommand, uRemoteCommandDialog, uRemoteSyncModeDialog,
  uSimpleConfirmDialog, uFlashWaitForm,
  FMX.Ani,
  uNewLocalTaskForm
  {$IFDEF MSWINDOWS}
  , FireDAC.UI.Intf, FireDAC.FMXUI.Wait, FireDAC.Stan.Intf, FireDAC.Comp.UI
  {$ENDIF};

type
  TDeviceViewMode = (dvmCards, dvmList);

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
    FTaskPanel: TRectangle;
    FLblTaskTitle: TLabel;
    FTaskListBox: TListBox;
    FLogBuffer: TStringList;
    FLocalTaskLogState: TDictionary<string, string>;
    FTaskManager: TTaskManager;
    FQuickShareManager: TQuickShareManager;
    FScreenShareForm: TScreenShareForm;
    FStatusPanelForm: TStatusPanelForm;
    FFlashWaitForm: TFlashWaitForm;
    FDeviceManagerForm: TDeviceManagerForm;
    FIsDestroying: Boolean;
    FStartupAutoInitQueued: Boolean;
    FTransientActionPending: Boolean;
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
    function EnsureTaskManagerReady: Boolean;
    function EnsureQuickShareManagerReady: Boolean;
    procedure ApplyLocalizedText;
    procedure ApplyTheme;
    procedure ConfigureTopBar;
    procedure CheckSyncthingStatus;
    procedure QueueStartupAutoInitialization;
    procedure QueueStartupDeviceRefresh;
    procedure CreateLocalSyncButton;
    procedure CreatePasteRemoteCommandButton;
    procedure CreateTaskPanel;
    procedure CreateDeviceListBox;
    procedure LoadDeviceViewMode;
    procedure ApplyDeviceViewMode;
    function GetLocalDeviceID: string;
    function IsLocalDevice(const ADevice: TSTDevice): Boolean;
    function ShouldRefreshForTaskLog(const AMessage: string): Boolean;
    procedure RefreshDeviceCards;
    procedure RefreshLocalTaskList;
    procedure ClearDeviceCards;
    procedure ClearDeviceList;
    procedure ClearTaskList;
    procedure AddPlaceholderCard(const ATitle: string = ''; const AHint: string = '');
    procedure AddPlaceholderListItem(const ATitle: string = ''; const AHint: string = '');
    procedure AddTaskListPlaceholder(const AText: string);
    procedure AddDeviceCard(ADevice: TSTDevice);
    procedure AddDeviceListItem(ADevice: TSTDevice);
    procedure AddLocalTaskListItem(ATask: TOmniTask);
    function GetTaskStatusText(ATask: TOmniTask): string;
    function GetLocalTaskModeText(ATask: TOmniTask): string;
    function GetLocalTaskDirectionText(ATask: TOmniTask): string;
    function GetTaskDisplayFileName(const APath: string): string;
    function BuildLocalTaskLogSignature(ATask: TOmniTask; out AMessage: string;
      out ALevel: Integer): string;
    procedure MaybeLogLocalTaskSummary(ATask: TOmniTask);
    procedure UpdateSelfStatus;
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
    procedure HandleLocalTaskOpenSourceClick(Sender: TObject);
    procedure HandleLocalTaskOpenTargetClick(Sender: TObject);
    procedure HandleLocalTaskToggleClick(Sender: TObject);
    procedure HandleLocalTaskEditClick(Sender: TObject);
    procedure HandleLocalTaskDeleteClick(Sender: TObject);
    procedure HandleCardQuickShareClick(Sender: TObject);
    procedure HandleCardSyncClick(Sender: TObject);
    procedure HandleCardScreenShareClick(Sender: TObject);
    procedure HandleCardFilesDropped(Sender: TObject; const AFiles: TArray<string>);
    procedure HandleListQuickShareClick(Sender: TObject);
    procedure HandleListSyncClick(Sender: TObject);
    procedure HandleListScreenShareClick(Sender: TObject);
    procedure HandleTaskAdded(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
    procedure HandleQuickShareLog(Sender: TObject; const Msg: string);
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
  FIsDestroying := False;
  FSelectedDeviceID := '';
  FSelectedDeviceName := '';
  FScreenShareForm := nil;
  FStatusPanelForm := nil;
  FFlashWaitForm := nil;
  FDeviceManagerForm := nil;
  FTaskManager := nil;
  FQuickShareManager := nil;
  FStartupAutoInitQueued := False;
  FTransientActionPending := False;
  FDeviceViewMode := dvmCards;
  FBtnLocalSync := nil;
  FBtnPasteRemoteCommand := nil;
  FTaskPanel := nil;
  FLblTaskTitle := nil;
  FTaskListBox := nil;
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
  CreateDeviceListBox;
  CreateLocalSyncButton;
  CreatePasteRemoteCommandButton;
  CreateTaskPanel;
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
    BtnAddDevice.OnClick := HandleHeaderAddDeviceClick;
  if Assigned(BtnWebDrop) then
    BtnWebDrop.OnClick := HandleHeaderQuickShareClick;
  if Assigned(BtnSettings) then
    BtnSettings.OnClick := HandleHeaderSettingsClick;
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
  QueueStartupAutoInitialization;
  AppendStartupTrace('FormCreate end');
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  FIsDestroying := True;

  if Assigned(FTaskManager) then
    FTaskManager.BeginShutdown;

  FreeAndNil(FScreenShareForm);
  FreeAndNil(FStatusPanelForm);
  FreeAndNil(FFlashWaitForm);
  FreeAndNil(FQuickShareManager);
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
  DismissTransientUI;
  FIsDestroying := True;
  if Assigned(FTaskManager) then
    FTaskManager.BeginShutdown;
  Action := TCloseAction.caFree;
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
end;

procedure TMainForm.InitializeQuickShare;
begin
  FQuickShareManager := TQuickShareManager.Create(GetDataRootPath, False);
  FQuickShareManager.OnLog := HandleQuickShareLog;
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

procedure TMainForm.ApplyLocalizedText;
begin
  Caption := Tr('App.Name', 'OmniSync');
  if Assigned(LblLogo) then
    LblLogo.Text := Tr('App.Name', 'OmniSync');
  if Assigned(FLblTaskTitle) then
    FLblTaskTitle.Text := Tr('Main.UI.LocalTasksTitle', 'Local Sync Tasks');
  if Assigned(FBtnLocalSync) then
    FBtnLocalSync.Text := Tr('Main.UI.LocalSync', 'Local Sync');
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.Text := Tr('Buttons.PasteRemoteCommand', 'Paste Command');
  if Assigned(BtnAddDevice) then
    BtnAddDevice.Text := Tr('Main.UI.AddDevice', 'Other Computers');
  if Assigned(BtnWebDrop) then
    BtnWebDrop.Text := Tr('Main.UI.QuickShare', 'Quick Share');
  if Assigned(BtnSettings) then
    BtnSettings.Text := Tr('Nav.Settings', 'Settings');
  if Assigned(LblLogTitle) then
    LblLogTitle.Text := Tr('Main.UI.LogTitle', 'Realtime Log');
  if Assigned(LblBtnClearLog) then
    LblBtnClearLog.Text := Tr('Common.Clear', 'Clear');
  if Assigned(LblBtnExportLog) then
    LblBtnExportLog.Text := Tr('Common.Export', 'Export');
  RefreshLocalTaskList;
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.ConfigureTopBar;
begin
  if Assigned(FBtnLocalSync) then
    FBtnLocalSync.Width := 108;
  if Assigned(FBtnPasteRemoteCommand) then
    FBtnPasteRemoteCommand.Width := 116;
  if Assigned(BtnAddDevice) then
    BtnAddDevice.Width := 136;
  if Assigned(BtnWebDrop) then
    BtnWebDrop.Width := 112;
  if Assigned(BtnSettings) then
    BtnSettings.Width := 84;

  if Assigned(LblSelfStatus) then
    LblSelfStatus.Width := 240;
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
  if Assigned(FTaskPanel) then
  begin
    FTaskPanel.Fill.Color := TAppTheme.BgCard;
    FTaskPanel.Stroke.Color := TAppTheme.Border;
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
    LblSelfStatus.TextSettings.Font.Size := 12;
    LblSelfStatus.TextSettings.FontColor := TAppTheme.TextSecondary;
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
    LogPanel.XRadius := 12;
    LogPanel.YRadius := 12;
  end;
  if Assigned(LogRect) then
  begin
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
    FDeviceListBox.ItemHeight := 76;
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
          end;

          UpdateSelfStatus;
          UpdateStatusBar;
        end);
    end).Start;
end;

procedure TMainForm.CreateLocalSyncButton;
begin
  if Assigned(FBtnLocalSync) or not Assigned(HeaderRect) then
    Exit;

  FBtnLocalSync := TButton.Create(Self);
  FBtnLocalSync.Parent := HeaderRect;
  FBtnLocalSync.Align := TAlignLayout.Right;
  FBtnLocalSync.Margins.Right := 10;
  FBtnLocalSync.Width := 108;
  FBtnLocalSync.Height := 60;
  FBtnLocalSync.Stored := False;
  FBtnLocalSync.Text := 'Local Sync';
end;

procedure TMainForm.CreatePasteRemoteCommandButton;
begin
  if Assigned(FBtnPasteRemoteCommand) or not Assigned(HeaderRect) then
    Exit;

  FBtnPasteRemoteCommand := TButton.Create(Self);
  FBtnPasteRemoteCommand.Parent := HeaderRect;
  FBtnPasteRemoteCommand.Align := TAlignLayout.Right;
  FBtnPasteRemoteCommand.Margins.Right := 10;
  FBtnPasteRemoteCommand.Width := 116;
  FBtnPasteRemoteCommand.Height := 60;
  FBtnPasteRemoteCommand.Stored := False;
  FBtnPasteRemoteCommand.Text := 'Paste Command';
end;

procedure TMainForm.CreateTaskPanel;
begin
  if Assigned(FTaskPanel) or not Assigned(LayoutRoot) then
    Exit;

  FTaskPanel := TRectangle.Create(Self);
  FTaskPanel.Parent := LayoutRoot;
  FTaskPanel.Align := TAlignLayout.Top;
  FTaskPanel.Margins.Left := 20;
  FTaskPanel.Margins.Top := 16;
  FTaskPanel.Margins.Right := 20;
  FTaskPanel.Margins.Bottom := 12;
  FTaskPanel.Height := 196;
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

  FTaskListBox := TListBox.Create(Self);
  FTaskListBox.Parent := FTaskPanel;
  FTaskListBox.Align := TAlignLayout.Client;
  FTaskListBox.Margins.Left := 14;
  FTaskListBox.Margins.Top := 44;
  FTaskListBox.Margins.Right := 14;
  FTaskListBox.Margins.Bottom := 12;
  FTaskListBox.Stored := False;
  FTaskListBox.ItemHeight := 92;
  FTaskListBox.ShowScrollBars := True;
  FTaskListBox.TabStop := False;
end;

procedure TMainForm.CreateDeviceListBox;
begin
  if Assigned(FDeviceListBox) or not Assigned(LayoutRoot) then
    Exit;

  FDeviceListBox := TListBox.Create(Self);
  FDeviceListBox.Parent := LayoutRoot;
  FDeviceListBox.Align := TAlignLayout.Client;
  FDeviceListBox.Margins.Left := 20;
  FDeviceListBox.Margins.Top := 20;
  FDeviceListBox.Margins.Right := 20;
  FDeviceListBox.Margins.Bottom := 20;
  FDeviceListBox.Visible := False;
  FDeviceListBox.Stored := False;
  FDeviceListBox.ShowScrollBars := True;
  FDeviceListBox.ItemHeight := 76;
  FDeviceListBox.TabStop := False;
end;

procedure TMainForm.LoadDeviceViewMode;
var
  Mode: string;
begin
  Mode := Trim(GetConfig('Main.DeviceViewMode', 'cards'));
  if SameText(Mode, 'list') then
    FDeviceViewMode := dvmList
  else
    FDeviceViewMode := dvmCards;
  ApplyDeviceViewMode;
end;

procedure TMainForm.ApplyDeviceViewMode;
begin
  if Assigned(ScrollBoxDeviceFlow) then
    ScrollBoxDeviceFlow.Visible := FDeviceViewMode = dvmCards;
  if Assigned(FDeviceListBox) then
    FDeviceListBox.Visible := FDeviceViewMode = dvmList;
end;

function TMainForm.GetLocalDeviceID: string;
begin
  Result := '';
  if Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) and
     FTaskManager.SyncthingAPI.Connected then
    Result := Trim(FTaskManager.SyncthingAPI.SystemStatus.MyID);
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

  while FDeviceCards.Count > 0 do
  begin
    Card := FDeviceCards[0];
    FDeviceCards.Delete(0);
    Card.Parent := nil;
    Card.Free;
  end;

  FlowLayoutCards.Height := 0;
end;

procedure TMainForm.ClearDeviceList;
begin
  if Assigned(FDeviceListBox) then
    FDeviceListBox.Clear;
end;

procedure TMainForm.AddPlaceholderCard(const ATitle: string; const AHint: string);
var
  Card: TFrameDeviceCard;
  TitleText: string;
  HintText: string;
begin
  Card := TFrameDeviceCard.Create(Self);
  if not Assigned(FlowLayoutCards) then
  begin
    Card.Free;
    Exit;
  end;
  Card.Parent := FlowLayoutCards;
  Card.Width := 260;
  Card.Height := 84;
  Card.Margins.Right := 16;
  Card.Margins.Bottom := 16;
  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := Tr('Main.UI.PlaceholderTitle', 'Preparing Devices');
  if AHint <> '' then
    HintText := AHint
  else
    HintText := Tr('Main.UI.PlaceholderHint',
      'Background services are starting automatically. The device list will appear shortly.');
  Card.SetDeviceInfo('',
    TitleText,
    'empty',
    HintText);
  Card.ActionsEnabled := False;
  FDeviceCards.Add(Card);
  FlowLayoutCards.Height := 110;
end;

procedure TMainForm.AddPlaceholderListItem(const ATitle: string; const AHint: string);
var
  Item: TListBoxItem;
  Bg: TRectangle;
  TitleLabel: TLabel;
  HintLabel: TLabel;
  TitleText: string;
  HintText: string;
begin
  if not Assigned(FDeviceListBox) then
    Exit;

  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := Tr('Main.UI.PlaceholderTitle', 'Preparing Devices');
  if AHint <> '' then
    HintText := AHint
  else
    HintText := Tr('Main.UI.PlaceholderHint',
      'Background services start automatically. Device details will appear here shortly.');

  Item := TListBoxItem.Create(FDeviceListBox);
  Item.Parent := FDeviceListBox;
  Item.Height := 88;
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
  HintLabel.Text := HintText;
  HintLabel.HitTest := False;
end;

procedure TMainForm.AddDeviceCard(ADevice: TSTDevice);
var
  Card: TFrameDeviceCard;
  StatusText: string;
begin
  if not Assigned(FlowLayoutCards) then
    Exit;

  Card := TFrameDeviceCard.Create(Self);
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
  Card.QuickShareEnabled := ADevice.DeviceID <> '';
  Card.SyncEnabled := ADevice.DeviceID <> '';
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
  Item.Height := 76;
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
  NameLabel.Position.Y := 12;
  NameLabel.Width := 260;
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
  StatusLabel.Position.Y := 40;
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
  DetailLabel.Position.Y := 40;
  DetailLabel.Width := 220;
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
  ButtonLayout.Width := 286;
  ButtonLayout.Padding.Left := 8;
  ButtonLayout.Padding.Right := 12;

  BtnScreenShare := TButton.Create(Item);
  BtnScreenShare.Parent := ButtonLayout;
  BtnScreenShare.Align := TAlignLayout.Right;
  BtnScreenShare.Width := 88;
  BtnScreenShare.Text := Tr('DeviceCard.ScreenShare', 'Share');
  BtnScreenShare.TagString := ADevice.DeviceID;
  BtnScreenShare.Hint := ADevice.Name;
  BtnScreenShare.Enabled := (ADevice.DeviceID <> '') and ADevice.Connected;
  BtnScreenShare.OnClick := HandleListScreenShareClick;
  BtnScreenShare.HitTest := True;

  BtnSync := TButton.Create(Item);
  BtnSync.Parent := ButtonLayout;
  BtnSync.Align := TAlignLayout.Right;
  BtnSync.Width := 84;
  BtnSync.Margins.Right := 8;
  BtnSync.Text := Tr('DeviceCard.Sync', 'Sync');
  BtnSync.TagString := ADevice.DeviceID;
  BtnSync.Hint := ADevice.Name;
  BtnSync.Enabled := ADevice.DeviceID <> '';
  BtnSync.OnClick := HandleListSyncClick;
  BtnSync.HitTest := True;

  BtnQuickShare := TButton.Create(Item);
  BtnQuickShare.Parent := ButtonLayout;
  BtnQuickShare.Align := TAlignLayout.Right;
  BtnQuickShare.Width := 98;
  BtnQuickShare.Margins.Right := 8;
  BtnQuickShare.Text := Tr('DeviceCard.QuickShare', 'Quick');
  BtnQuickShare.TagString := ADevice.DeviceID;
  BtnQuickShare.Hint := ADevice.Name;
  BtnQuickShare.Enabled := ADevice.DeviceID <> '';
  BtnQuickShare.OnClick := HandleListQuickShareClick;
  BtnQuickShare.HitTest := True;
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

  Devices := nil;
  try
    Devices := FTaskManager.GetSyncthingDeviceList;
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
          ExistingCard.QuickShareEnabled := Device.DeviceID <> '';
          ExistingCard.SyncEnabled := Device.DeviceID <> '';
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
          Card.DisposeOf; 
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

  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.ClearTaskList;
begin
  if Assigned(FTaskListBox) then
    FTaskListBox.Clear;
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

function TMainForm.GetTaskStatusText(ATask: TOmniTask): string;
begin
  if not Assigned(ATask) then
    Exit(Tr('Main.UI.TaskStatusUnknown', 'Unknown'));

  case ATask.Status of
    otsRunning:
      begin
        if ATask.LocalTaskData.SyncMode = 1 then
        begin
          if (Trim(ATask.CurrentFile) <> '') and (ATask.Progress > 0) and (ATask.Progress < 100) then
            Result := TrFmt('Main.UI.TaskSyncingFmt', 'Syncing %.0f%%', [ATask.Progress])
          else if ATask.LastSync > 0 then
            Result := Tr('Main.UI.TaskWatching', 'Watching for changes')
          else
            Result := Tr('Main.UI.TaskStarting', 'Starting...');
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

function TMainForm.GetTaskDisplayFileName(const APath: string): string;
begin
  Result := Trim(ExtractFileName(Trim(APath)));
  if Result = '' then
    Result := Trim(APath);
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
          if ATask.LastSync > 0 then
          begin
            Result := 'running:watching';
            AMessage := TrFmt('Main.UI.LocalTaskLogWatchingFmt',
              'Local task "%s" is watching for changes', [ATask.Name]);
          end
          else
          begin
            Result := 'running:starting';
            AMessage := TrFmt('Main.UI.LocalTaskLogStartingFmt',
              'Local task "%s" is starting', [ATask.Name]);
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

function TMainForm.GetLocalTaskModeText(ATask: TOmniTask): string;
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

function TMainForm.GetLocalTaskDirectionText(ATask: TOmniTask): string;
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

procedure TMainForm.AddLocalTaskListItem(ATask: TOmniTask);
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
  if not Assigned(FTaskListBox) or not Assigned(ATask) then
    Exit;

  Item := TListBoxItem.Create(FTaskListBox);
  Item.Parent := FTaskListBox;
  Item.Height := 92;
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
  NameLabel.Position.X := 14;
  NameLabel.Position.Y := 10;
  NameLabel.Width := 250;
  NameLabel.Height := 20;
  NameLabel.StyledSettings := [];
  NameLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  NameLabel.TextSettings.Font.Size := 14;
  NameLabel.TextSettings.Font.Style := [TFontStyle.fsBold];
  NameLabel.TextSettings.FontColor := TAppTheme.TextPrimary;
  NameLabel.Text := ATask.Name;
  NameLabel.HitTest := False;

  PathLabel := TLabel.Create(Item);
  PathLabel.Parent := Bg;
  PathLabel.Position.X := 14;
  PathLabel.Position.Y := 30;
  PathLabel.Width := 430;
  PathLabel.Height := 28;
  PathLabel.StyledSettings := [];
  PathLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  PathLabel.TextSettings.Font.Size := 11;
  PathLabel.TextSettings.FontColor := TAppTheme.TextSecondary;
  PathLabel.WordWrap := True;
  PathText := TrFmt('Main.UI.TaskPathFmt', 'A: %s | B: %s', [ATask.SourcePath, ATask.TargetPath]);
  PathLabel.Text := PathText;
  PathLabel.HitTest := False;

  MetaLabel := TLabel.Create(Item);
  MetaLabel.Parent := Bg;
  MetaLabel.Position.X := 14;
  MetaLabel.Position.Y := 60;
  MetaLabel.Width := 430;
  MetaLabel.Height := 16;
  MetaLabel.StyledSettings := [];
  MetaLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  MetaLabel.TextSettings.Font.Size := 11;
  MetaLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  MetaText := TrFmt('Main.UI.TaskMetaFmt', '%s | %s', [GetLocalTaskModeText(ATask), GetLocalTaskDirectionText(ATask)]);
  if Trim(ATask.CurrentFile) <> '' then
    MetaText := MetaText + ' | ' +
      TrFmt('Main.UI.TaskCurrentFileFmt', 'File: %s', [ExtractFileName(ATask.CurrentFile)]);
  MetaLabel.Text := MetaText;
  MetaLabel.HitTest := False;

  StatusLabel := TLabel.Create(Item);
  StatusLabel.Parent := Bg;
  StatusLabel.Position.X := 276;
  StatusLabel.Position.Y := 10;
  StatusLabel.Width := 168;
  StatusLabel.Height := 18;
  StatusLabel.StyledSettings := [];
  StatusLabel.TextSettings.Font.Family := TAppTheme.FontFamily;
  StatusLabel.TextSettings.Font.Size := 11;
  StatusLabel.TextSettings.HorzAlign := TTextAlign.Trailing;
  case ATask.Status of
    otsRunning: StatusLabel.TextSettings.FontColor := $FF16A34A;
    otsPaused: StatusLabel.TextSettings.FontColor := $FFF59E0B;
    otsError: StatusLabel.TextSettings.FontColor := $FFDC2626;
  else
    StatusLabel.TextSettings.FontColor := TAppTheme.TextMuted;
  end;
  StatusText := GetTaskStatusText(ATask);
  if ATask.LastSync > 0 then
    StatusText := StatusText + ' | ' + FormatDateTime('yyyy-mm-dd hh:nn', ATask.LastSync);
  StatusLabel.Text := StatusText;
  StatusLabel.HitTest := False;

  ButtonLayout := TLayout.Create(Item);
  ButtonLayout.Parent := Bg;
  ButtonLayout.Align := TAlignLayout.Right;
  ButtonLayout.Width := 352;
  ButtonLayout.Padding.Left := 8;
  ButtonLayout.Padding.Right := 10;

  BtnOpenTarget := TButton.Create(Item);
  BtnOpenTarget.Parent := ButtonLayout;
  BtnOpenTarget.Align := TAlignLayout.Right;
  BtnOpenTarget.Width := 76;
  BtnOpenTarget.Text := Tr('Main.UI.OpenB', 'Open B');
  BtnOpenTarget.TagString := ATask.TargetPath;
  BtnOpenTarget.OnClick := HandleLocalTaskOpenTargetClick;

  BtnOpenSource := TButton.Create(Item);
  BtnOpenSource.Parent := ButtonLayout;
  BtnOpenSource.Align := TAlignLayout.Right;
  BtnOpenSource.Width := 76;
  BtnOpenSource.Margins.Right := 8;
  BtnOpenSource.Text := Tr('Main.UI.OpenA', 'Open A');
  BtnOpenSource.TagString := ATask.SourcePath;
  BtnOpenSource.OnClick := HandleLocalTaskOpenSourceClick;

  BtnDelete := TButton.Create(Item);
  BtnDelete.Parent := ButtonLayout;
  BtnDelete.Align := TAlignLayout.Right;
  BtnDelete.Width := 64;
  BtnDelete.Text := Tr('Common.Delete', 'Delete');
  BtnDelete.TagString := ATask.ID;
  BtnDelete.OnClick := HandleLocalTaskDeleteClick;

  BtnEdit := TButton.Create(Item);
  BtnEdit.Parent := ButtonLayout;
  BtnEdit.Align := TAlignLayout.Right;
  BtnEdit.Width := 60;
  BtnEdit.Margins.Right := 8;
  BtnEdit.Text := Tr('Common.Edit', 'Edit');
  BtnEdit.TagString := ATask.ID;
  BtnEdit.OnClick := HandleLocalTaskEditClick;

  BtnToggle := TButton.Create(Item);
  BtnToggle.Parent := ButtonLayout;
  BtnToggle.Align := TAlignLayout.Right;
  BtnToggle.Width := 90;
  BtnToggle.Margins.Right := 8;
  if ATask.Status = otsRunning then
    BtnToggle.Text := Tr('Main.UI.TaskPauseAction', 'Pause')
  else
    BtnToggle.Text := Tr('Main.UI.TaskStartAction', 'Start');
  BtnToggle.TagString := ATask.ID;
  BtnToggle.OnClick := HandleLocalTaskToggleClick;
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
    Exit;
  end;

  Tasks := FTaskManager.GetLocalTasks;
  if Length(Tasks) = 0 then
  begin
    AddTaskListPlaceholder(Tr('Main.UI.NoLocalTasksHint',
      'No local sync tasks yet. Click Local Sync to create your first A -> B task.'));
    Exit;
  end;

  for Task in Tasks do
    AddLocalTaskListItem(Task);
end;

procedure TMainForm.UpdateSelfStatus;
var
  OnlineCount: Integer;
  Devices: TObjectList<TSTDevice>;
  Device: TSTDevice;
begin
  if not Assigned(FTaskManager) then
  begin
    if Assigned(LblSelfStatus) then
      LblSelfStatus.Text := TrFmt('Main.UI.SelfPendingFmt', '[This PC] %s | Service pending', [GetMachineName]);
    Exit;
  end;

  OnlineCount := 0;
  Devices := nil;
  try
    Devices := FTaskManager.GetSyncthingDeviceList;
    if Assigned(Devices) then
      for Device in Devices do
        if Device.Connected and not IsLocalDevice(Device) then
          Inc(OnlineCount);
  except
    OnlineCount := 0;
  end;

  if Assigned(LblSelfStatus) then
    LblSelfStatus.Text := TrFmt('Main.UI.SelfStatusFmt', '[This PC] %s | %d tasks | %d online',
      [GetMachineName, FTaskManager.GetTotalTaskCount, OnlineCount]);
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

  Devices := FTaskManager.GetSyncthingDeviceList;
  HideFlashWait;
  if (ADeviceID <> '') and ((Devices = nil) or (Devices.Count = 0)) then
  begin
    ShowMessage(Tr('Main.UI.AddPeerFirst', 'Add another computer first.'));
    ShowDevicesInfoCore;
    Exit;
  end;

  EnsureScreenShareForm;
  FScreenShareForm.SetSyncthingAPI(FTaskManager.SyncthingAPI);
  FScreenShareForm.RefreshDeviceList(Devices);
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
    TargetName := Tr('Main.UI.ScreenShareOpened', 'Screen sharing window opened');

  if ADeviceID <> '' then
    Log(TrFmt('Main.UI.ScreenShareTargetFmt', 'Screen share target: %s', [TargetName]), 0)
  else
    Log(Tr('Main.UI.ScreenShareOpened', 'Screen sharing window opened'), 0);
end;

procedure TMainForm.ShowLocalSyncDialog;
var
  Dlg: TNewLocalTaskForm;
  Task: TOmniTask;
begin
  DismissTransientUI;
  if not EnsureTaskManagerReady then
    Exit;

  Dlg := TNewLocalTaskForm.Create(Self);
  try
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
  Dlg := TSettingsForm.Create(Self);
  try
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

  Devices := FTaskManager.GetSyncthingDeviceList;
  if Assigned(Devices) then
    FDeviceManagerForm.LoadDevices(Devices);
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
    FreeAndNil(OwnedEmptyList);
    FreeAndNil(FDeviceManagerForm);
  end;

  RefreshDeviceCards;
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

  Devices := FTaskManager.GetSyncthingDeviceList;
  HideFlashWait;
  if (Devices = nil) or (Devices.Count = 0) then
  begin
    ShowMessage(Tr('Main.UI.AddPeerFirst', 'Add another computer first.'));
    ShowDevicesInfoCore;
    Exit;
  end;

  SetLength(IDs, Devices.Count);
  SetLength(Names, Devices.Count);
  for I := 0 to Devices.Count - 1 do
  begin
    IDs[I] := Devices[I].DeviceID;
    Names[I] := Devices[I].Name;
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

  Devices := FTaskManager.GetSyncthingDeviceList;
  if Devices = nil then
    Exit;

  for Device in Devices do
  begin
    if SameText(Device.DeviceID, ADeviceID) then
    begin
      ADevice := Device;
      Exit(True);
    end;
  end;
end;

function TMainForm.EnsureRemoteCommandDevice(
  const ACommand: TRemoteSyncCommand): Boolean;
var
  ExistingDevice: TSTDevice;
  NewDevice: TSTDevice;
  Addresses: TArray<string>;
begin
  if FindSyncthingDevice(ACommand.OwnerDeviceID, ExistingDevice) then
    Exit(True);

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
      ShowMessage(TrFmt('UpdatedRemoteTask', 'Remote task updated: %s',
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
  if EnsureTaskManagerReady then
    ShowDevicesInfo;
end;

procedure TMainForm.HandleHeaderLocalSyncClick(Sender: TObject);
begin
  ShowLocalSyncDialog;
end;

procedure TMainForm.HandleHeaderQuickShareClick(Sender: TObject);
begin
  OpenQuickShareForDevice('', '');
end;

procedure TMainForm.HandleHeaderPasteRemoteCommandClick(Sender: TObject);
begin
  HandlePasteRemoteCommandClick(Sender);
end;

procedure TMainForm.HandleHeaderSettingsClick(Sender: TObject);
begin
  ShowSettingsInfo;
end;

procedure TMainForm.HandleLocalTaskOpenSourceClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) <> '' then
    TPlatformUtils.OpenFile(Button.TagString);
end;

procedure TMainForm.HandleLocalTaskOpenTargetClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  if Trim(Button.TagString) <> '' then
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
  ShowEditLocalTaskDialog(Button.TagString);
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
    Exit;
  TaskName := Task.Name;

  if FTaskManager.DeleteLocalTask(Task.ID) then
  begin
    Log(TrFmt('Main.UI.LocalTaskDeletedFmt', 'Local sync task deleted: %s', [TaskName]), 1);
    RefreshLocalTaskList;
    UpdateSelfStatus;
    UpdateStatusBar;
  end
  else
    Log(Tr('Main.UI.LocalTaskDeleteFailed', 'Failed to delete local sync task'), 2);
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
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  OpenQuickShareForDevice(Button.TagString, Button.Hint);
end;

procedure TMainForm.HandleListSyncClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;
  Button := TButton(Sender);
  OpenRemoteTaskDialogForDevice(Button.TagString, Button.Hint);
end;

procedure TMainForm.HandleListScreenShareClick(Sender: TObject);
var
  Button: TButton;
begin
  if not (Sender is TButton) then
    Exit;

  Button := TButton(Sender);
  OpenScreenShareForDevice(Button.TagString, Button.Hint);
end;

procedure TMainForm.HandleTaskAdded(Sender: TObject; Task: TOmniTask);
begin
  if Assigned(Task) then
  begin
    Log(TrFmt('Main.UI.TaskAddedFmt', 'Task added: %s', [Task.Name]), 0);
    MaybeLogLocalTaskSummary(Task);
  end;
  RefreshLocalTaskList;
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
  UpdateSelfStatus;
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
begin
  MaybeLogLocalTaskSummary(Task);
  RefreshLocalTaskList;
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
  if Assigned(MemoLog) then
  begin
    MemoLog.Lines.Add(Line);
    MemoLog.GoToTextEnd;
  end;

  while FLogBuffer.Count > MAX_LOG_LINES do
    FLogBuffer.Delete(0);
  if Assigned(MemoLog) then
    while MemoLog.Lines.Count > MAX_LOG_LINES do
      MemoLog.Lines.Delete(0);
end;

procedure TMainForm.BtnClearLogClick(Sender: TObject);
begin
  if Assigned(FLogBuffer) then
    FLogBuffer.Clear;
  if Assigned(MemoLog) then
    MemoLog.Lines.Clear;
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
    LblStatusInfo.Text := TrFmt('Main.StatusBarFmt', 'Running | Total: %d | Running: %d | Paused: %d | Online: %d',
      [FTaskManager.GetTotalTaskCount, RunningCount, PausedCount, FOnlineDeviceCount]);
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
