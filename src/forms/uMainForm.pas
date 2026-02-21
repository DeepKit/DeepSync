unit uMainForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.Objects,
  FMX.Layouts, FMX.StdCtrls, FMX.Controls.Presentation, FMX.ScrollBox, FMX.Memo,
  FMX.Effects, FMX.Memo.Types, FMX.TabControl,
  uAppTheme, uSidePanelFrame, uTaskCardFrame, uTaskManager,
  uNewLocalTaskForm, uNewRemoteTaskForm, uDeviceManagerForm, uSettingsForm,
  uQuickShareForm, uQuickShareManager,
  uScreenShareForm, uSyncthingRelay,
  uNewCloudTaskForm, uGlobalHotkeys
  {$IFDEF MSWINDOWS}
  , uTrayIcon, FireDAC.UI.Intf, FireDAC.FMXUI.Wait, FireDAC.Stan.Intf,
  FireDAC.Comp.UI
  {$ENDIF};

type
  TMainForm = class(TForm)
    LayoutRoot: TLayout;
    RectBackground: TRectangle;
    LayoutSidebar: TLayout;
    LayoutContent: TLayout;
    LayoutHeader: TLayout;
    HeaderRect: TRectangle;
    HeaderShadow: TShadowEffect;
    LblPageTitle: TLabel;
    LblPageSubtitle: TLabel;
    SearchBox: TRectangle;
    LblSearchPlaceholder: TLabel;
    BtnNewTask: TRectangle;
    LblBtnNewTask: TLabel;
    LayoutCards: TLayout;
    ScrollBoxCards: TVertScrollBox;
    FlowLayoutCards: TFlowLayout;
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
    LayoutEmptyState: TLayout;
    RectEmptyState: TRectangle;
    LblEmptyIcon: TLabel;
    LblEmptyTitle: TLabel;
    LblEmptySubtitle: TLabel;
    BtnEmptyCreate: TRectangle;
    LblBtnEmptyCreate: TLabel;
    FDGUIxWaitCursor1: TFDGUIxWaitCursor;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnNewTaskClick(Sender: TObject);
    procedure BtnClearLogClick(Sender: TObject);
    procedure BtnExportLogClick(Sender: TObject);
  private
    FSidePanel: TSidePanelFrame;
    FTaskCards: TObjectList<TTaskCardFrame>;
    FLogBuffer: TStringList;
    FCenterMemo: TMemo;
    FCurrentFilter: TSyncType;
    FShowAllTasks: Boolean;
    FTaskManager: TTaskManager;
    FDeviceManagerForm: TDeviceManagerForm;
    FQuickShareManager: TQuickShareManager;
    FQuickShareForm: TQuickShareForm;
    FQuickShareFloatingForm: TQuickShareForm;
    FQuickShareDockMode: TQuickShareDockMode;
    FScreenShareForm: TScreenShareForm;
    FForceClose: Boolean;
    FIsDestroying: Boolean;
    FLastTrayStatus: string;      // 上次托盘状态
    {$IFDEF MSWINDOWS}
    FTrayIcon: TTrayIcon;
    procedure InitializeTrayIcon;
    procedure HandleTrayClick(Sender: TObject);
    procedure HandleTrayDblClick(Sender: TObject);
    procedure HandleTrayShowClick(Sender: TObject);
    procedure HandleTrayExitClick(Sender: TObject);
    procedure HandleTrayStartAllClick(Sender: TObject);
    procedure HandleTrayPauseAllClick(Sender: TObject);
    procedure HandleTrayQueryTooltip(Sender: TObject; var ATooltip: string);
    {$ENDIF}
  procedure InitializeSidePanel;
    procedure InitializeTaskManager;
    procedure InitializeLanguage;
    procedure InitializeUI;
    procedure ApplyTheme;
    procedure HandleNavItemClick(Sender: TObject; NavItem: TNavItemType);
    procedure HandleTaskStartClick(Sender: TObject);
    procedure HandleTaskPauseClick(Sender: TObject);
    procedure HandleTaskDeleteClick(Sender: TObject);
    procedure HandleTaskEditClick(Sender: TObject);
    procedure HandleTaskCardClick(Sender: TObject);
    procedure HandleTaskAdded(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
    procedure HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
    procedure HandleDeviceAdded(Sender: TObject);
    procedure HandleDeviceRemoved(Sender: TObject);
    procedure LoadTasksFromManager;
    procedure FilterTasksByType(ASyncType: TSyncType);
    procedure CreateTaskCard(Task: TOmniTask);
    procedure Log(const AMessage: string; AType: Integer = 0);
    function FindCardByTaskID(const TaskID: string): TTaskCardFrame;
    procedure ShowNewLocalTaskDialog;
    procedure ShowNewRemoteTaskDialog;
    procedure ShowStatsInfo;
    procedure BuildStatsLines(ALines: TStrings);
    procedure ShowSettingsInfo;
    procedure ShowDevicesInfo;
    procedure ShowQuickShareInfo;
    procedure ShowScreenShareInfo;
    procedure InitializeQuickShare;
    procedure ShowNewCloudTaskDialog; // 新建云任务
    procedure HandleQuickShareLog(Sender: TObject; const Msg: string);
    procedure HandleQuickShareDockModeChanged(Sender: TObject; NewMode: TQuickShareDockMode);
    procedure RefreshDeviceManagerList;
    procedure CheckSyncthingStatus;
    procedure LoadWindowPosition;
    procedure SaveWindowPosition;
    procedure UpdateEmptyState;
    procedure AutoStartRealtimeTasks;
    procedure InitializeGlobalHotkeys;
    procedure HandleGlobalHotkey(Action: THotkeyAction);
    procedure QuickSendClipboard;
  public
    procedure UpdateStatusBar;
    procedure ShowQuickShareWindow;
    procedure ToggleMainWindow;
  end;

var
  MainForm: TMainForm;

implementation

{$R *.fmx}

uses
  System.DateUtils, uSyncthingModels, uAtomicWrite,
  FMX.DialogService, UniBase.FormState, UniBase.i18n, UniBase.Manager, UniBase.Config,
  uLanguageImporter
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.ShellAPI, FMX.Platform.Win
  {$ENDIF};

function GetDataRootPath: string;
begin
  // Temporarily use exe directory instead of UniBase RootPath
  Result := System.IOUtils.TPath.Combine(
    System.IOUtils.TPath.GetDirectoryName(ParamStr(0)), 'data');
end;

function GetSystemLanguageCode: string;
{$IFDEF MSWINDOWS}
var
  LangID: Winapi.Windows.LANGID;
  Primary: Word;
begin
  LangID := GetUserDefaultUILanguage;
  Primary := LangID and $3FF;
  case Primary of
    LANG_CHINESE: Result := 'zh-CN';
    LANG_ENGLISH: Result := 'en-US';
  else
    Result := 'en-US';
  end;
end;
{$ELSE}
begin
  Result := 'en-US';
end;
{$ENDIF}

procedure TMainForm.FormCreate(Sender: TObject);
var
  StartMinimized: Boolean;
  I: Integer;
begin
  // Prevent children (e.g., embedded forms) from painting outside the task area
  LayoutCards.ClipChildren := True;
  
  FTaskCards := TObjectList<TTaskCardFrame>.Create(False);
  FLogBuffer := TStringList.Create;
  FCenterMemo := TMemo.Create(Self);
  FCenterMemo.Parent := LayoutCards;
  FCenterMemo.Align := TAlignLayout.Client;
  FCenterMemo.ReadOnly := True;
  FCenterMemo.Visible := False;
  FCenterMemo.StyledSettings := [];
  FCenterMemo.TextSettings.Assign(MemoLog.TextSettings);

  FCurrentFilter := stLocal;
  FShowAllTasks := False;
  FForceClose := False;
  FIsDestroying := False;
  FLastTrayStatus := '';
  FQuickShareForm := nil;
  FQuickShareFloatingForm := nil;
  FQuickShareDockMode := qsdDocked;
  
  // 清理残留的临时文件
  TAtomicWrite.CleanupAppTempFiles;
  
  // 语言初始化（强制导入并设置当前语言）
  InitializeLanguage;
  
  // 检查是否以最小化模式启动
  StartMinimized := False;
  for I := 1 to ParamCount do
  begin
    if (ParamStr(I) = '--minimized') or (ParamStr(I) = '-m') then
    begin
      StartMinimized := True;
      Break;
    end;
  end;
  
  // 初始化主题系统
  TAppTheme.Initialize;
  
  InitializeSidePanel;
  InitializeTaskManager;
  {$IFDEF MSWINDOWS}
  InitializeTrayIcon;
  {$ENDIF}
  ApplyTheme;
  InitializeUI;
  LoadWindowPosition;
  LoadTasksFromManager;
  FilterTasksByType(stLocal);  // 默认显示局域网任务
  UpdateStatusBar;

  // 任务区与底部日志均使用 Align 布局，不需要再额外用 Margins.Bottom 预留空间
  LayoutLog.Visible := True;
  LayoutCards.Margins.Bottom := 0;
  
  Log(T('App.Started'), 0);
  Log(T('App.StartedFMX'), 0);
  
  // 初始化全局快捷键
  {$IFDEF MSWINDOWS}
  InitializeGlobalHotkeys;
  {$ENDIF}
  
  // 检测 Syncthing 安装状态
  CheckSyncthingStatus;
  
  // 程序启动时自动启动所有启用的实时同步任务
  AutoStartRealtimeTasks;
  
  // 如果是最小化启动，隐藏窗口
  if StartMinimized then
  begin
    {$IFDEF MSWINDOWS}
    // 使用 Windows API 确保窗口完全隐藏
    ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_HIDE);
    {$ELSE}
    Self.Hide;
    {$ENDIF}
    Log(T('App.StartedMinimized'), 0);
  end;
end;

procedure TMainForm.FormDestroy(Sender: TObject);
{$IFDEF MSWINDOWS}
var
  HK: TGlobalHotkeyManager;
  T0: UInt64;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  T0 := GetTickCount64;
  try
    UBLogger.Info('MainForm.FormDestroy begin', 'OmniSync.MainForm');
  except
  end;
  {$ENDIF}

  // 立即设置标志，阻止所有后续事件回调
  FIsDestroying := True;
  
  // 清除所有事件回调，避免在释放过程中被调用
  if Assigned(FTaskManager) then
  begin
    FTaskManager.OnTaskAdded := nil;
    FTaskManager.OnTaskRemoved := nil;
    FTaskManager.OnTaskUpdated := nil;
    FTaskManager.OnLog := nil;
  end;
  
  if Assigned(FSidePanel) then
    FSidePanel.OnNavItemClick := nil;
  
  SaveWindowPosition;
  
  // 清除全局热键回调
  {$IFDEF MSWINDOWS}
  HK := GlobalHotkeys;
  if Assigned(HK) then
  begin
    HK.OnHotkey := nil;
    HK.UnregisterAll;
  end;
  {$ENDIF}
  
  // 释放 TaskManager（内部已尽量避免无限等待）
  try
    FreeAndNil(FTaskManager);
  except
    // 忽略释放异常
  end;
  {$IFDEF MSWINDOWS}
  try
    UBLogger.Info(Format('MainForm.FormDestroy after TaskManager freed (%dms)', [GetTickCount64 - T0]), 'OmniSync.MainForm');
  except
  end;
  {$ENDIF}
  
  {$IFDEF MSWINDOWS}
  // 清除托盘图标回调后再释放
  if Assigned(FTrayIcon) then
  begin
    FTrayIcon.OnClick := nil;
    FTrayIcon.OnDblClick := nil;
    FTrayIcon.OnShowClick := nil;
    FTrayIcon.OnExitClick := nil;
    FTrayIcon.OnStartAllClick := nil;
    FTrayIcon.OnPauseAllClick := nil;
    try
      FreeAndNil(FTrayIcon);
    except
    end;
  end;
  {$ENDIF}
  
  // 先将嵌入的窗体从父控件移除，避免释放时的 Access Violation
  if Assigned(FScreenShareForm) then
  begin
    FScreenShareForm.Parent := nil;
    try
      FreeAndNil(FScreenShareForm);
    except
    end;
  end;
  
  if Assigned(FQuickShareFloatingForm) then
  begin
    FQuickShareFloatingForm.Parent := nil;
    try
      FreeAndNil(FQuickShareFloatingForm);
    except
    end;
  end;
  
  if Assigned(FQuickShareForm) then
  begin
    FQuickShareForm.Parent := nil;
    try
      FreeAndNil(FQuickShareForm);
    except
    end;
  end;
  
  try
    FreeAndNil(FQuickShareManager);
  except
  end;
  
  // 释放设备管理窗体
  if Assigned(FDeviceManagerForm) then
  begin
    try
      FreeAndNil(FDeviceManagerForm);
    except
    end;
  end;
  
  // 释放侧边栏
  if Assigned(FSidePanel) then
  begin
    FSidePanel.Parent := nil;
    try
      FreeAndNil(FSidePanel);
    except
    end;
  end;

  FreeAndNil(FLogBuffer);
  FreeAndNil(FCenterMemo);
  
  // FTaskCards 的 OwnsObjects=False，卡片由 FlowLayoutCards 管理
  // 只需清空列表，不释放对象
  if Assigned(FTaskCards) then
  begin
    FTaskCards.Clear;
    FreeAndNil(FTaskCards);
  end;

  {$IFDEF MSWINDOWS}
  try
    UBLogger.Info(Format('MainForm.FormDestroy end (%dms)', [GetTickCount64 - T0]), 'OmniSync.MainForm');
  except
  end;
  {$ENDIF}
end;

procedure TMainForm.FormClose(Sender: TObject; var Action: TCloseAction);
{$IFDEF MSWINDOWS}
var
  Wnd: HWND;
{$ENDIF}
begin
  if not FForceClose then
  begin
    // 最小化到托盘而不是关闭
    Action := TCloseAction.caNone;
    {$IFDEF MSWINDOWS}
    // 使用 Windows API 确保窗口完全隐藏
    Wnd := FMX.Platform.Win.FormToHWND(Self);
    if Wnd <> 0 then
      ShowWindow(Wnd, SW_HIDE);
    if Assigned(FTrayIcon) then
      FTrayIcon.ShowBalloon(T('App.Name'), T('App.MinimizedBalloon'));
    {$ELSE}
    Self.Hide;
    {$ENDIF}
    Log(T('App.Minimized'), 0);
  end
  else
  begin
    // 立即隐藏窗口，让用户感觉已退出，后台继续清理
    {$IFDEF MSWINDOWS}
    ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_HIDE);
    {$ELSE}
    Self.Hide;
    {$ENDIF}
    Action := TCloseAction.caFree;
  end;
end;

{$IFDEF MSWINDOWS}
procedure TMainForm.InitializeTrayIcon;
begin
  FTrayIcon := TTrayIcon.Create(Self);
  FTrayIcon.OnClick := HandleTrayClick;
  FTrayIcon.OnDblClick := HandleTrayDblClick;
  FTrayIcon.OnShowClick := HandleTrayShowClick;
  FTrayIcon.OnExitClick := HandleTrayExitClick;
  FTrayIcon.OnStartAllClick := HandleTrayStartAllClick;
  FTrayIcon.OnPauseAllClick := HandleTrayPauseAllClick;
  FTrayIcon.OnQueryTooltip := HandleTrayQueryTooltip;
  FTrayIcon.UpdateTooltip(T('App.Name'));
  FTrayIcon.Show;
end;

procedure TMainForm.HandleTrayClick(Sender: TObject);
begin
  if FIsDestroying then Exit;
  // 单击显示窗口
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayDblClick(Sender: TObject);
begin
  if FIsDestroying then Exit;
  // 双击显示窗口
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayShowClick(Sender: TObject);
begin
  if FIsDestroying then Exit;
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayExitClick(Sender: TObject);
var
  RunningCount: Integer;
  Card: TTaskCardFrame;
begin
  if FIsDestroying then Exit;
  // 检查是否有运行中的任务
  RunningCount := 0;
  for Card in FTaskCards do
    if Card.Status = ssRunning then
      Inc(RunningCount);
  
  if RunningCount > 0 then
  begin
    // 显示确认对话框
    TDialogService.MessageDialog(
      TFmt('App.ExitConfirm', [RunningCount]),
      TMsgDlgType.mtConfirmation,
      [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
      TMsgDlgBtn.mbNo,
      0,
      procedure(const AResult: TModalResult)
      begin
        if AResult = mrYes then
        begin
          FForceClose := True;
          Log(T('App.UserExit'), 0);
          Application.Terminate;
        end;
      end);
  end
  else
  begin
    FForceClose := True;
    Log(T('App.UserExit'), 0);
    Application.Terminate;
  end;
end;

procedure TMainForm.HandleTrayStartAllClick(Sender: TObject);
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if FIsDestroying then Exit;
  if not Assigned(FTaskManager) then Exit;
  Tasks := FTaskManager.GetAllTasks;
  for Task in Tasks do
  begin
    if Task.TaskType = ottLocal then
      FTaskManager.StartLocalTask(Task.ID)
    else
      FTaskManager.StartRemoteTask(Task.ID);
  end;
  Log(T('App.AllTasksStarted'), 0);
  if Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon(T('App.Name'), T('App.AllTasksStarted'));
end;

procedure TMainForm.HandleTrayPauseAllClick(Sender: TObject);
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  if FIsDestroying then Exit;
  if not Assigned(FTaskManager) then Exit;
  Tasks := FTaskManager.GetAllTasks;
  for Task in Tasks do
  begin
    if Task.TaskType = ottLocal then
      FTaskManager.StopLocalTask(Task.ID)
    else
      FTaskManager.StopRemoteTask(Task.ID);
  end;
  Log(T('App.AllTasksPaused'), 0);
  if Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon(T('App.Name'), T('App.AllTasksPaused'));
end;

procedure TMainForm.HandleTrayQueryTooltip(Sender: TObject; var ATooltip: string);
var
  RunningCount, PausedCount, ErrorCount: Integer;
  Card: TTaskCardFrame;
  AppName: string;
begin
  if FIsDestroying then Exit;
  if not Assigned(FTaskCards) then Exit;
  
  RunningCount := 0;
  PausedCount := 0;
  ErrorCount := 0;
  
  for Card in FTaskCards do
  begin
    case Card.Status of
      ssRunning: Inc(RunningCount);
      ssPaused: Inc(PausedCount);
      ssError: Inc(ErrorCount);
    end;
  end;
  
  AppName := T('App.Name');
  if ErrorCount > 0 then
    ATooltip := TFmt('Main.TrayStatusErrorFmt', [AppName, ErrorCount])
  else if RunningCount > 0 then
    ATooltip := TFmt('Main.TrayStatusSyncingFmt', [AppName, RunningCount])
  else if PausedCount > 0 then
    ATooltip := TFmt('Main.TrayStatusPausedFmt', [AppName, PausedCount])
  else if FTaskCards.Count > 0 then
    ATooltip := TFmt('Main.TrayStatusReadyFmt', [AppName, FTaskCards.Count])
  else
    ATooltip := TFmt('Main.TrayStatusIdleFmt', [AppName]);
end;
{$ENDIF}

procedure TMainForm.InitializeTaskManager;
var
  DataPath: string;
begin
  DataPath := GetDataRootPath;
  FTaskManager := TTaskManager.Create(DataPath);
  FTaskManager.OnTaskAdded := HandleTaskAdded;
  FTaskManager.OnTaskRemoved := HandleTaskRemoved;
  FTaskManager.OnTaskUpdated := HandleTaskUpdated;
  FTaskManager.OnLog := HandleTaskLog;
end;

procedure TMainForm.InitializeLanguage;
var
  UB: TUniBaseManager;
  Lang: string;
begin
  UB := UniBase.Manager.UniBase;
  if not Assigned(UB) or not UB.IsInitialized then
    Exit;

  // 导入语言文件到数据库（带版本控制，不会每次都重复导入）
  ImportLanguageFiles;

  // 读取用户配置语言或系统语言
  Lang := GetConfig('UI.Language', '');
  if Lang = '' then
    Lang := GetSystemLanguageCode;

  SetConfig('UI.Language', Lang);
  SetConfig('App.Language', Lang);

  // 设置当前语言
  UB.I18n.CurrentLanguage := Lang;
end;

procedure TMainForm.InitializeSidePanel;
{$IFDEF MSWINDOWS}
var
  DataPath: string;
  DriveLetter: string;
  FreeBytes, TotalBytes, TotalFreeBytes: Int64;
{$ENDIF}
begin
  FSidePanel := TSidePanelFrame.Create(Self);
  FSidePanel.Name := '';  // 清除名称避免冲突
  FSidePanel.Parent := LayoutSidebar;
  FSidePanel.Align := TAlignLayout.Client;
  FSidePanel.OnNavItemClick := HandleNavItemClick;
  FSidePanel.RunningCount := 0;
  FSidePanel.PausedCount := 0;
  
  {$IFDEF MSWINDOWS}
  // 获取 OmniSync 数据目录所在磁盘的空间信息
  DataPath := System.IOUtils.TPath.GetDocumentsPath;
  if Length(DataPath) >= 1 then
    DriveLetter := DataPath[1]
  else
    DriveLetter := 'C';
    
  if GetDiskFreeSpaceEx(PChar(DriveLetter + ':\'), FreeBytes, TotalBytes, @TotalFreeBytes) then
    FSidePanel.SetStorageInfo(TotalBytes - FreeBytes, TotalBytes, DriveLetter)
  else
    FSidePanel.SetStorageInfo(0, 0, DriveLetter);
  {$ELSE}
  FSidePanel.SetStorageInfo(0, 0);
  {$ENDIF}
end;

procedure TMainForm.ApplyTheme;
begin
  // 主背景
  RectBackground.Fill.Color := TAppTheme.BgMain;
  
  // 侧边栏
  LayoutSidebar.Width := TAppTheme.SidebarWidth;
  
  // 头部
  HeaderRect.Fill.Color := TAppTheme.BgCard;
  HeaderShadow.Distance := 2;
  HeaderShadow.Softness := 0.3;
  HeaderShadow.Opacity := 0.08;
  
  LblPageTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblPageTitle.TextSettings.Font.Size := TAppTheme.FontSizeTitle;
  LblPageTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblPageTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  LblPageSubtitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblPageSubtitle.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LblPageSubtitle.TextSettings.FontColor := TAppTheme.TextSecondary;
  
  // 搜索框
  SearchBox.Fill.Color := TAppTheme.BgInput;
  SearchBox.Stroke.Color := TAppTheme.Border;
  SearchBox.XRadius := TAppTheme.InputRadius;
  SearchBox.YRadius := TAppTheme.InputRadius;
  LblSearchPlaceholder.TextSettings.FontColor := TAppTheme.TextMuted;
  
  // 新建按钮
  BtnNewTask.Fill.Color := TAppTheme.Primary;
  BtnNewTask.XRadius := TAppTheme.ButtonRadius;
  BtnNewTask.YRadius := TAppTheme.ButtonRadius;
  LblBtnNewTask.TextSettings.FontColor := TAppTheme.TextOnPrimary;
  
  // 日志区域
  LogPanel.Fill.Color := TAppTheme.BgCard;
  LogPanel.XRadius := TAppTheme.CardRadius;
  LogPanel.YRadius := TAppTheme.CardRadius;
  LogPanelShadow.Distance := 2;
  LogPanelShadow.Softness := 0.3;
  LogPanelShadow.Opacity := 0.08;
  
  LblLogTitle.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblLogTitle.TextSettings.Font.Size := 15;
  LblLogTitle.TextSettings.Font.Style := [TFontStyle.fsBold];
  LblLogTitle.TextSettings.FontColor := TAppTheme.TextPrimary;
  
  BtnClearLog.Fill.Color := TAppTheme.BgInput;
  BtnClearLog.Stroke.Color := TAppTheme.Border;
  BtnClearLog.XRadius := 5;
  BtnClearLog.YRadius := 5;
  
  BtnExportLog.Fill.Color := TAppTheme.BgInput;
  BtnExportLog.Stroke.Color := TAppTheme.Border;
  BtnExportLog.XRadius := 5;
  BtnExportLog.YRadius := 5;
  
  LogRect.Fill.Color := TAppTheme.BgLog;
  LogRect.XRadius := 8;
  LogRect.YRadius := 8;
  
  MemoLog.TextSettings.Font.Family := TAppTheme.FontFamilyLog;
  MemoLog.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  MemoLog.TextSettings.FontColor := TAppTheme.TextLog;
  
  // 状态栏
  LblStatusInfo.TextSettings.Font.Family := TAppTheme.FontFamily;
  LblStatusInfo.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LblStatusInfo.TextSettings.FontColor := TAppTheme.TextSecondary;
end;

procedure TMainForm.InitializeUI;
begin
  // UI 文本通过 i18n 设置
  Caption := TFmt('Main.WindowCaptionFmt', [T('App.Name')]);
  LblPageTitle.Text := T('Nav.LocalTasks');
  LblPageSubtitle.Text := T('Nav.LocalTasksDesc');
  LblSearchPlaceholder.Text := T('Common.Search') + '...';
  LblBtnNewTask.Text := T('Buttons.NewLocalTask');
  LblLogTitle.Text := T('Nav.Logs');
  LblBtnClearLog.Text := T('Common.Clear');
  LblBtnExportLog.Text := T('Common.Export');
end;

procedure TMainForm.HandleNavItemClick(Sender: TObject; NavItem: TNavItemType);
var
  ShowTaskUI: Boolean;
begin
  ShowTaskUI := NavItem in [navLocalTasks, navRemoteTasks];
  
  // 显示/隐藏任务相关 UI（任务卡片只在本地/远程任务页显示）
  BtnNewTask.Visible := ShowTaskUI;
  SearchBox.Visible := ShowTaskUI;
  ScrollBoxCards.Visible := ShowTaskUI;
  LayoutEmptyState.Visible := ShowTaskUI and (FTaskCards.Count = 0);
  
  // 统计/同步日志：使用中间 Memo 全屏显示内容，并隐藏底部日志面板
  if NavItem in [navStats, navLogs] then
  begin
    FCenterMemo.Visible := True;
    LayoutLog.Visible := False;
  end
  else
  begin
    FCenterMemo.Visible := False;
    LayoutLog.Visible := True;
  end;
  
  // 隐藏快传界面（如果不在快传页）
  if (NavItem <> navQuickShare) and Assigned(FQuickShareForm) then
    FQuickShareForm.Visible := False;
  
  // 隐藏屏幕共享界面（如果不在屏幕共享页）
  if (NavItem <> navScreenShare) and Assigned(FScreenShareForm) then
    FScreenShareForm.Visible := False;
  
  case NavItem of
    navLocalTasks:
      begin
        LblPageTitle.Text := T('Nav.LocalTasks');
        LblPageSubtitle.Text := T('Nav.LocalTasksDesc');
        LblBtnNewTask.Text := T('Buttons.NewLocalTask');
        FilterTasksByType(stLocal);

        // 从“统计”回到任务页面时，恢复日志显示
        if Assigned(FLogBuffer) then
        begin
          MemoLog.Lines.BeginUpdate;
          try
            MemoLog.Lines.Assign(FLogBuffer);
          finally
            MemoLog.Lines.EndUpdate;
          end;
          MemoLog.GoToTextEnd;
        end;
      end;
    navRemoteTasks:
      begin
        LblPageTitle.Text := T('Nav.RemoteTasks');
        LblPageSubtitle.Text := T('Nav.RemoteTasksDesc');
        LblBtnNewTask.Text := T('Buttons.NewRemoteTask');
        FilterTasksByType(stRemote);

        // 从“统计”回到任务页面时，恢复日志显示
        if Assigned(FLogBuffer) then
        begin
          MemoLog.Lines.BeginUpdate;
          try
            MemoLog.Lines.Assign(FLogBuffer);
          finally
            MemoLog.Lines.EndUpdate;
          end;
          MemoLog.GoToTextEnd;
        end;
      end;
    navQuickShare:
      begin
        LblPageTitle.Text := T('Nav.QuickShare');
        LblPageSubtitle.Text := T('Nav.QuickShareDesc');
        ShowQuickShareInfo;
      end;
    navScreenShare:
      begin
        LblPageTitle.Text := T('Nav.ScreenShare');
        LblPageSubtitle.Text := T('Nav.ScreenShareDesc');
        ShowScreenShareInfo;
      end;
    navStats:
      begin
        LblPageTitle.Text := T('Nav.Stats');
        LblPageSubtitle.Text := T('Nav.StatsDesc');
        // 在中间区域显示统计信息
        BuildStatsLines(FCenterMemo.Lines);
      end;
    navLogs:
      begin
        LblPageTitle.Text := T('Nav.Logs');
        LblPageSubtitle.Text := T('Nav.LogsDesc');
        // 在中间区域显示同步日志
        if Assigned(FLogBuffer) then
        begin
          FCenterMemo.Lines.BeginUpdate;
          try
            FCenterMemo.Lines.Assign(FLogBuffer);
          finally
            FCenterMemo.Lines.EndUpdate;
          end;
          FCenterMemo.GoToTextEnd;
        end;
      end;
    navSettings:
      begin
        LblPageTitle.Text := T('Nav.Settings');
        LblPageSubtitle.Text := T('Nav.SettingsDesc');
        ShowSettingsInfo;
      end;
    navDevices:
      begin
        LblPageTitle.Text := T('Nav.Devices');
        LblPageSubtitle.Text := T('Nav.DevicesDesc');
        ShowDevicesInfo;
      end;
  end;
end;

procedure TMainForm.FilterTasksByType(ASyncType: TSyncType);
var
  Card: TTaskCardFrame;
begin
  FCurrentFilter := ASyncType;
  FShowAllTasks := False;
  
  for Card in FTaskCards do
  begin
    Card.Visible := (Card.SyncType = ASyncType);
  end;
  
  UpdateEmptyState;
end;

procedure TMainForm.LoadTasksFromManager;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  Card: TTaskCardFrame;
begin
  // 清空现有卡片
  while FTaskCards.Count > 0 do
  begin
    Card := FTaskCards[0];
    FTaskCards.Delete(0);
    Card.Parent := nil;
    Card.Free;
  end;
  
  // 加载局域网任务
  Tasks := FTaskManager.GetLocalTasks;
  for Task in Tasks do
    CreateTaskCard(Task);
  
  // 加载远程任务
  Tasks := FTaskManager.GetRemoteTasks;
  for Task in Tasks do
    CreateTaskCard(Task);

  // 加载云同步任务
  Tasks := FTaskManager.GetCloudTasks;
  for Task in Tasks do
    CreateTaskCard(Task);
    
  // 如果没有任务，显示示例
  if FTaskCards.Count = 0 then
  begin
    Log(T('Main.Tasks.NoTasksHint'), 0);
  end;
end;

procedure TMainForm.CreateTaskCard(Task: TOmniTask);
var
  Card: TTaskCardFrame;
  CardStatus: TSyncStatus;
  NewHeight: Single;
begin
  // 检查是否已存在相同任务的卡片
  if FindCardByTaskID(Task.ID) <> nil then
    Exit;
    
  Card := TTaskCardFrame.Create(Self);
  Card.Name := '';  // 清除名称避免冲突
  Card.Parent := FlowLayoutCards;
  Card.Width := 310;
  Card.Height := 155;
  Card.Margins.Right := 20;
  Card.Margins.Bottom := 15;
  
  // 设置任务类型
  case Task.TaskType of
    ottLocal: Card.SyncType := stLocal;
    ottRemote: Card.SyncType := stRemote;
    ottCloud: Card.SyncType := stCloud;
  else
    Card.SyncType := stLocal;
  end;
  
  // 转换状态
  case Task.Status of
    otsIdle: CardStatus := ssIdle;
    otsRunning: CardStatus := ssRunning;
    otsPaused: CardStatus := ssPaused;
    otsError: CardStatus := ssError;
    otsComplete: CardStatus := ssComplete;
  else
    CardStatus := ssIdle;
  end;
  
  Card.TaskID := Task.ID;
  Card.TaskName := Task.Name;
  Card.SourcePath := Task.SourcePath;
  Card.TargetPath := Task.TargetPath;
  Card.Status := CardStatus;
  Card.Progress := Task.Progress;
  
  Card.OnStartClick := HandleTaskStartClick;
  Card.OnPauseClick := HandleTaskPauseClick;
  Card.OnDeleteClick := HandleTaskDeleteClick;
  Card.OnEditClick := HandleTaskEditClick;
  
  FTaskCards.Add(Card);
  
  // 动态调整 FlowLayoutCards 高度以支持滚动
  // 每行可放2个卡片(310+20=330px)，每个卡片高度155+15=170px
  NewHeight := ((FTaskCards.Count + 1) div 2) * 170 + 20;
  if NewHeight < 340 then NewHeight := 340;
  FlowLayoutCards.Height := NewHeight;
end;

function TMainForm.FindCardByTaskID(const TaskID: string): TTaskCardFrame;
var
  Card: TTaskCardFrame;
begin
  Result := nil;
  for Card in FTaskCards do
    if Card.TaskID = TaskID then
      Exit(Card);
end;

procedure TMainForm.HandleTaskStartClick(Sender: TObject);
var
  Card: TTaskCardFrame;
begin
  if Sender is TTaskCardFrame then
  begin
    Card := TTaskCardFrame(Sender);
    case Card.SyncType of
      stLocal: FTaskManager.StartLocalTask(Card.TaskID);
      stRemote: FTaskManager.StartRemoteTask(Card.TaskID);
      stCloud: FTaskManager.StartCloudTask(Card.TaskID);
    end;
  end;
end;

procedure TMainForm.HandleTaskPauseClick(Sender: TObject);
var
  Card: TTaskCardFrame;
begin
  if Sender is TTaskCardFrame then
  begin
    Card := TTaskCardFrame(Sender);
    case Card.SyncType of
      stLocal: FTaskManager.StopLocalTask(Card.TaskID);
      stRemote: FTaskManager.StopRemoteTask(Card.TaskID);
      stCloud: FTaskManager.StopCloudTask(Card.TaskID);
    end;
  end;
end;

procedure TMainForm.HandleTaskDeleteClick(Sender: TObject);
var
  Card: TTaskCardFrame;
  TaskID, TaskName: string;
  TaskSyncType: TSyncType;
begin
  if FIsDestroying then Exit;
  if not (Sender is TTaskCardFrame) then Exit;
  
  Card := TTaskCardFrame(Sender);
  TaskID := Card.TaskID;
  TaskName := Card.TaskName;
  TaskSyncType := Card.SyncType;
  
  Log(TFmt('Main.Tasks.DeleteRequest', [TaskName, TaskID]), 0);
  
  // 二次确认删除
  TDialogService.MessageDialog(
    TFmt('Main.Tasks.DeleteConfirm', [TaskName]),
    TMsgDlgType.mtConfirmation,
    [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
    TMsgDlgBtn.mbNo,
    0,
    procedure(const AResult: TModalResult)
    var
      DeleteResult: Boolean;
    begin
      // 检查是否正在销毁
      if FIsDestroying then Exit;
      if not Assigned(FTaskManager) then Exit;
      
      if AResult = mrYes then
      begin
        Log(TFmt('Main.Tasks.DeletingTask', [TaskName]), 0);
        DeleteResult := False;
        try
          case TaskSyncType of
            stLocal: DeleteResult := FTaskManager.DeleteLocalTask(TaskID);
            stRemote: DeleteResult := FTaskManager.DeleteRemoteTask(TaskID);
            stCloud: DeleteResult := FTaskManager.DeleteCloudTask(TaskID);
          end;
        except
          on E: Exception do
          begin
            Log('Delete exception: ' + E.Message, 2);
            DeleteResult := False;
          end;
        end;
        
        if DeleteResult then
        begin
          Log(TFmt('Main.Tasks.TaskDeleted', [TaskName]), 0);
          // 立刻刷新列表，避免 UI 事件/队列未及时执行导致卡片残留
          LoadTasksFromManager;
          FilterTasksByType(FCurrentFilter);
          UpdateStatusBar;
          UpdateEmptyState;
        end
        else
          Log(TFmt('Main.Tasks.DeleteFailed', [TaskName]), 2);
      end
      else
        Log(T('Main.Tasks.DeleteCancelled'), 0);
    end);
end;

procedure TMainForm.HandleTaskEditClick(Sender: TObject);
begin
  // 右键菜单编辑功能，复用卡片点击的编辑逻辑
  HandleTaskCardClick(Sender);
end;

procedure TMainForm.HandleTaskCardClick(Sender: TObject);
var
  Card: TTaskCardFrame;
  Task: TOmniTask;
  LocalDlg: TNewLocalTaskForm;
  RemoteDlg: TNewRemoteTaskForm;
  LocalData: TLocalTaskData;
  RemoteData: TRemoteTaskData;
  Devices: TArray<TSTDevice>;
  DeviceIDs, DeviceNames: TArray<string>;
  I: Integer;
begin
  if Sender is TTaskCardFrame then
  begin
    Card := TTaskCardFrame(Sender);
    Task := FTaskManager.GetTaskByID(Card.TaskID);
    
    if not Assigned(Task) then Exit;
    
    case Card.SyncType of
      stLocal:
      begin
        // 编辑局域网任务
        LocalDlg := TNewLocalTaskForm.Create(Self);
        try
          LocalData := Task.LocalTaskData;
          LocalDlg.LoadTaskData(LocalData);
          
          if LocalDlg.ShowModal = mrOk then
          begin
            FTaskManager.UpdateLocalTask(Task.ID, LocalDlg.TaskData);
            Log(TFmt('Main.Tasks.TaskUpdated', [LocalDlg.TaskData.TaskName]), 0);
          end;
        finally
          LocalDlg.Free;
        end;
      end;
      stRemote:
      begin
        // 编辑远程任务
        RemoteDlg := TNewRemoteTaskForm.Create(Self);
        try
          // 加载可用设备
          Devices := FTaskManager.GetSyncthingDevices;
          SetLength(DeviceIDs, Length(Devices));
          SetLength(DeviceNames, Length(Devices));
          for I := 0 to High(Devices) do
          begin
            DeviceIDs[I] := Devices[I].DeviceID;
            DeviceNames[I] := Devices[I].Name;
          end;
          RemoteDlg.LoadAvailableDevices(DeviceIDs, DeviceNames);
          
          // 加载现有任务数据
          RemoteData := Task.RemoteTaskData;
          RemoteDlg.LoadTaskData(RemoteData);
          
          if RemoteDlg.ShowModal = mrOk then
          begin
            FTaskManager.UpdateRemoteTask(Task.ID, RemoteDlg.TaskData);
            Log(TFmt('Main.Tasks.RemoteTaskUpdated', [RemoteDlg.TaskData.FolderLabel]), 0);
          end;
        finally
          RemoteDlg.Free;
        end;
      end;
      stCloud:
      begin
        // 云任务编辑（目前显示信息，暂不支持完整编辑）
        Log(TFmt('Main.Tasks.CloudTaskInfoFmt', [Task.Name, Task.SourcePath, Task.TargetPath]), 0);
      end;
    end;
  end;
end;

procedure TMainForm.HandleTaskAdded(Sender: TObject; Task: TOmniTask);
begin
  if FIsDestroying then Exit;
  // 检查是否已存在相同任务的卡片，避免重复创建
  if FindCardByTaskID(Task.ID) <> nil then
    Exit;
  CreateTaskCard(Task);
  FilterTasksByType(FCurrentFilter);
  UpdateStatusBar;
  UpdateEmptyState;
end;

procedure TMainForm.HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
var
  RemovedName: string;
begin
  if FIsDestroying then Exit;

  RemovedName := '';
  if Assigned(Task) then
    RemovedName := Task.Name;

  // 若回调本就在主线程，直接刷新 UI，避免队列积压导致“删了但卡片还在”。
  if TThread.Current.ThreadID = MainThreadID then
  begin
    LoadTasksFromManager;
    FilterTasksByType(FCurrentFilter);
    UpdateStatusBar;
    UpdateEmptyState;
    if RemovedName <> '' then
      Log(TFmt('Main.Tasks.CardRemoved', [RemovedName, IntToStr(FTaskCards.Count)]), 0);
  end
  else
  begin
    TThread.Queue(nil,
      procedure
      begin
        if FIsDestroying then Exit;
        LoadTasksFromManager;
        FilterTasksByType(FCurrentFilter);
        UpdateStatusBar;
        UpdateEmptyState;
        if RemovedName <> '' then
          Log(TFmt('Main.Tasks.CardRemoved', [RemovedName, IntToStr(FTaskCards.Count)]), 0);
      end);
  end;
end;

procedure TMainForm.HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
var
  Card: TTaskCardFrame;
  CardStatus: TSyncStatus;
  OldStatus: TSyncStatus;
begin
  if FIsDestroying then Exit;
  Card := FindCardByTaskID(Task.ID);
  if not Assigned(Card) then Exit;
  
  OldStatus := Card.Status;
  
  // 转换状态
  case Task.Status of
    otsIdle: CardStatus := ssIdle;
    otsRunning: CardStatus := ssRunning;
    otsPaused: CardStatus := ssPaused;
    otsError: CardStatus := ssError;
    otsComplete: CardStatus := ssComplete;
  else
    CardStatus := ssIdle;
  end;
  
  Card.TaskName := Task.Name;
  Card.SourcePath := Task.SourcePath;
  Card.TargetPath := Task.TargetPath;
  Card.Status := CardStatus;
  Card.Progress := Task.Progress;
  
  // 任务完成通知
  {$IFDEF MSWINDOWS}
  if (CardStatus = ssComplete) and (OldStatus = ssRunning) and Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon(
      T('TaskManager.SyncComplete'),
      TFmt('TaskManager.TaskCompletedFmt', [Task.Name])
    );
  if (CardStatus = ssError) and (OldStatus = ssRunning) and Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon(
      T('TaskManager.SyncErrorTitle'),
      TFmt('TaskManager.TaskErrorFmt', [Task.Name]),
      NIIF_ERROR
    );
  {$ENDIF}
  
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
begin
  if FIsDestroying then Exit;
  Log(Message, Level);
end;

procedure TMainForm.Log(const AMessage: string; AType: Integer);
const
  MAX_LOG_LINES = 2000;
var
  TimeStr: string;
  Prefix: string;
  Msg: string;
begin
  // 在销毁过程中跳过 UI 日志，但仍继续记录到文件
  if FIsDestroying then
  begin
    try
      UBLogger.Info(AMessage, 'OmniSync.MainForm');
    except
    end;
    Exit;
  end;
  
  TimeStr := FormatDateTime('hh:nn:ss', Now);
  
  case AType of
    0: Prefix := '✓';
    1: Prefix := '⚠';
    2: Prefix := '✗';
  else
    Prefix := '•';
  end;
  
  Msg := Format('[%s] %s %s', [TimeStr, Prefix, AMessage]);
  
  // 缓存到内存日志（用于在“统计”/“同步日志”页面集中展示）
  if Assigned(FLogBuffer) then
  begin
    if FLogBuffer.Count >= MAX_LOG_LINES then
      while FLogBuffer.Count > (MAX_LOG_LINES - 100) do
        FLogBuffer.Delete(0);
    FLogBuffer.Add(Msg);
  end;

  // 底部日志区域：除“统计信息”外始终实时输出
  if (not Assigned(FSidePanel)) or (FSidePanel.SelectedNav <> navStats) then
  begin
    if MemoLog.Lines.Count >= MAX_LOG_LINES then
    begin
      MemoLog.Lines.BeginUpdate;
      try
        while MemoLog.Lines.Count > (MAX_LOG_LINES - 100) do
          MemoLog.Lines.Delete(0);
      finally
        MemoLog.Lines.EndUpdate;
      end;
    end;

    MemoLog.Lines.Add(Msg);
    MemoLog.GoToTextEnd;
  end;

  // 中间“同步日志”视图：在 navLogs 时实时滚动显示
  if Assigned(FCenterMemo) and Assigned(FSidePanel) and (FSidePanel.SelectedNav = navLogs) then
  begin
    if FCenterMemo.Lines.Count >= MAX_LOG_LINES then
    begin
      FCenterMemo.Lines.BeginUpdate;
      try
        while FCenterMemo.Lines.Count > (MAX_LOG_LINES - 100) do
          FCenterMemo.Lines.Delete(0);
      finally
        FCenterMemo.Lines.EndUpdate;
      end;
    end;
    FCenterMemo.Lines.Add(Msg);
    FCenterMemo.GoToTextEnd;
  end;
  
  // Forward logs to UniBase logger (if available)
  try
    case AType of
      0: UBLogger.Info(AMessage, 'OmniSync.MainForm');
      1: UBLogger.Warn(AMessage, 'OmniSync.MainForm');
      2: UBLogger.Error(AMessage, 'OmniSync.MainForm');
    else
      UBLogger.Debug(AMessage, 'OmniSync.MainForm');
    end;
  except
    // Logging must never break the UI
  end;
end;

procedure TMainForm.UpdateStatusBar;
var
  RunningCount, PausedCount, ErrorCount: Integer;
  OnlineDevices: Integer;
  Card: TTaskCardFrame;
  Dev: TSTDevice;
  TrayStatus: string;
begin
  if FIsDestroying then Exit;
  if not Assigned(FTaskCards) then Exit;
  
  RunningCount := 0;
  PausedCount := 0;
  ErrorCount := 0;
  
  for Card in FTaskCards do
  begin
    case Card.Status of
      ssRunning: Inc(RunningCount);
      ssPaused: Inc(PausedCount);
      ssError: Inc(ErrorCount);
    end;
  end;
  
  FSidePanel.RunningCount := RunningCount;
  FSidePanel.PausedCount := PausedCount;
  
  OnlineDevices := 0;
  try
    if Assigned(FTaskManager) and Assigned(FTaskManager.SyncthingAPI) then
    begin
      for Dev in FTaskManager.SyncthingAPI.Devices do
        if Dev.Connected then
          Inc(OnlineDevices);
    end;
  except
    OnlineDevices := 0;
  end;

  LblStatusInfo.Text := TFmt('Main.StatusBarFmt',
    [FTaskCards.Count, RunningCount, OnlineDevices]);
  
  {$IFDEF MSWINDOWS}
  // 更新托盘图标状态提示（仅在状态变化时更新）
  if Assigned(FTrayIcon) then
  begin
    var AppName := T('App.Name');
    if ErrorCount > 0 then
      TrayStatus := TFmt('Main.TrayStatusErrorFmt', [AppName, ErrorCount])
    else if RunningCount > 0 then
      TrayStatus := TFmt('Main.TrayStatusSyncingFmt', [AppName, RunningCount])
    else if PausedCount > 0 then
      TrayStatus := TFmt('Main.TrayStatusPausedFmt', [AppName, PausedCount])
    else if FTaskCards.Count > 0 then
      TrayStatus := TFmt('Main.TrayStatusReadyFmt', [AppName, FTaskCards.Count])
    else
      TrayStatus := TFmt('Main.TrayStatusIdleFmt', [AppName]);
    // 仅在状态真正变化时更新托盘图标
    if TrayStatus <> FLastTrayStatus then
    begin
      FLastTrayStatus := TrayStatus;
      FTrayIcon.UpdateTooltip(TrayStatus);
    end;
  end;
  {$ENDIF}
end;

procedure TMainForm.BtnNewTaskClick(Sender: TObject);
begin
  {$IFDEF MSWINDOWS}
  // 按住 Shift 点击“新建”，打开 云任务 对话框（临时入口）
  if (GetKeyState(VK_SHIFT) < 0) then
  begin
    ShowNewCloudTaskDialog;
    Exit;
  end;
  {$ENDIF}
  if FCurrentFilter = stLocal then
    ShowNewLocalTaskDialog
  else
    ShowNewRemoteTaskDialog;
end;

procedure TMainForm.ShowNewLocalTaskDialog;
var
  Dlg: TNewLocalTaskForm;
begin
  Dlg := TNewLocalTaskForm.Create(Self);
  try
    if Dlg.ShowModal = mrOk then
    begin
      FTaskManager.AddLocalTask(Dlg.TaskData);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowNewRemoteTaskDialog;
var
  Dlg: TNewRemoteTaskForm;
  Devices: TArray<TSTDevice>;
  DeviceIDs, DeviceNames: TArray<string>;
  I: Integer;
begin
  Dlg := TNewRemoteTaskForm.Create(Self);
  try
    // 加载可用设备
    Devices := FTaskManager.GetSyncthingDevices;
    SetLength(DeviceIDs, Length(Devices));
    SetLength(DeviceNames, Length(Devices));
    for I := 0 to High(Devices) do
    begin
      DeviceIDs[I] := Devices[I].DeviceID;
      DeviceNames[I] := Devices[I].Name;
    end;
    Dlg.LoadAvailableDevices(DeviceIDs, DeviceNames);
    
    if Dlg.ShowModal = mrOk then
    begin
      FTaskManager.AddRemoteTask(Dlg.TaskData);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnClearLogClick(Sender: TObject);
begin
  if Assigned(FLogBuffer) then
    FLogBuffer.Clear;
  MemoLog.Lines.Clear;
  Log(T('Common.LogCleared'), 0);
end;

procedure TMainForm.BtnExportLogClick(Sender: TObject);
var
  SaveDlg: TSaveDialog;
  FileName: string;
  LogContent: TStringList;
begin
  if MemoLog.Lines.Count = 0 then
  begin
    Log(T('Common.LogEmpty'), 1);
    Exit;
  end;
  
  SaveDlg := TSaveDialog.Create(Self);
  try
    SaveDlg.Title := T('Common.ExportLog');
    SaveDlg.Filter := T('Common.TextFile') + ' (*.txt)|*.txt|' + T('Common.AllFiles') + ' (*.*)|*.*';
    SaveDlg.DefaultExt := 'txt';
    SaveDlg.FileName := Format('OmniSync_Log_%s.txt', [FormatDateTime('yyyymmdd_hhnnss', Now)]);
    
    if SaveDlg.Execute then
    begin
      FileName := SaveDlg.FileName;
      LogContent := TStringList.Create;
      try
        // 添加头部信息
        LogContent.Add(T('Main.Logs.ExportHeader'));
        LogContent.Add(T('Main.Logs.ExportTime') + ' ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
        LogContent.Add(T('Main.Logs.ExportSeparator'));
        LogContent.Add('');
        LogContent.AddStrings(MemoLog.Lines);
        if TAtomicWrite.SaveStringList(FileName, LogContent, TEncoding.UTF8) then
          Log(TFmt('Main.Logs.ExportSuccess', [FileName]), 0)
        else
          Log(T('Main.Logs.ExportFailed'), 2);
      finally
        LogContent.Free;
      end;
    end;
  finally
    SaveDlg.Free;
  end;
end;

procedure TMainForm.BuildStatsLines(ALines: TStrings);
var
  TotalTasks, RunningCount, PausedCount, IdleCount, CompleteCount, ErrorCount: Integer;
  LocalCount, RemoteCount: Integer;
  Card: TTaskCardFrame;
  Devices: TArray<TSTDevice>;
  OnlineDevices: Integer;
  TotalProgress: Single;
  AvgProgress: Single;
  {$IFDEF MSWINDOWS}
  FreeBytes, TotalBytes, TotalFreeBytes: Int64;
  DriveLetter: string;
  UsedPercent: Double;
  {$ENDIF}
begin
  if not Assigned(ALines) then Exit;

  TotalTasks := FTaskCards.Count;
  RunningCount := 0;
  PausedCount := 0;
  IdleCount := 0;
  CompleteCount := 0;
  ErrorCount := 0;
  LocalCount := 0;
  RemoteCount := 0;
  TotalProgress := 0;
  
  for Card in FTaskCards do
  begin
    case Card.Status of
      ssRunning: Inc(RunningCount);
      ssPaused: Inc(PausedCount);
      ssIdle: Inc(IdleCount);
      ssComplete: Inc(CompleteCount);
      ssError: Inc(ErrorCount);
    end;
    if Card.SyncType = stLocal then
      Inc(LocalCount)
    else
      Inc(RemoteCount);
    TotalProgress := TotalProgress + Card.Progress;
  end;
  
  if TotalTasks > 0 then
    AvgProgress := TotalProgress / TotalTasks
  else
    AvgProgress := 0;
  
  // 获取设备状态
  Devices := FTaskManager.GetSyncthingDevices;
  OnlineDevices := 0;
  for var I := 0 to High(Devices) do
    if Devices[I].Connected then
      Inc(OnlineDevices);
  
  // 构建统计信息
  ALines.Clear;
  ALines.Add(T('Main.Logs.Header'));
  ALines.Add('               ' + T('Main.Stats.Title'));
  ALines.Add(T('Main.Logs.Header'));
  ALines.Add('');
  ALines.Add(TFmt('Main.Stats.TotalTasks', [TotalTasks]));
  ALines.Add(TFmt('Main.Stats.LocalTasks', [LocalCount]));
  ALines.Add(TFmt('Main.Stats.RemoteTasks', [RemoteCount]));
  ALines.Add('');
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add('  ' + T('Main.Stats.TaskStatusHeader'));
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add(TFmt('Main.Stats.StatusRunning', [RunningCount]));
  ALines.Add(TFmt('Main.Stats.StatusComplete', [CompleteCount]));
  ALines.Add(TFmt('Main.Stats.StatusPaused', [PausedCount]));
  ALines.Add(TFmt('Main.Stats.StatusIdle', [IdleCount]));
  if ErrorCount > 0 then
    ALines.Add(TFmt('Main.Stats.StatusError', [ErrorCount]));
  ALines.Add('');
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add('  ' + T('Main.Stats.SyncthingHeader'));
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add(TFmt('Main.Stats.TotalDevices', [Length(Devices)]));
  ALines.Add(TFmt('Main.Stats.OnlineDevices', [OnlineDevices]));
  ALines.Add('');
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add('  ' + T('Main.Stats.ProgressHeader'));
  ALines.Add(T('Main.Logs.ExportSeparator'));
  ALines.Add(TFmt('Main.Stats.AvgProgress', [AvgProgress]));
  ALines.Add('');
  
  {$IFDEF MSWINDOWS}
  // 磁盘空间信息
  DriveLetter := System.IOUtils.TPath.GetDocumentsPath[1];
  if GetDiskFreeSpaceEx(PChar(DriveLetter + ':\'), FreeBytes, TotalBytes, @TotalFreeBytes) then
  begin
    UsedPercent := ((TotalBytes - FreeBytes) / TotalBytes) * 100;
    ALines.Add(T('Main.Logs.ExportSeparator'));
    ALines.Add(TFmt('Main.Stats.DiskSpaceHeader', [DriveLetter]));
    ALines.Add(T('Main.Logs.ExportSeparator'));
    ALines.Add(TFmt('Main.Stats.TotalCapacity', [TotalBytes / (1024*1024*1024)]));
    ALines.Add(TFmt('Main.Stats.FreeSpace', [FreeBytes / (1024*1024*1024)]));
    ALines.Add(TFmt('Main.Stats.UsagePercent', [UsedPercent]));
    ALines.Add('');
  end;
  {$ENDIF}
  
  ALines.Add(T('Main.Logs.Header'));
end;

procedure TMainForm.ShowStatsInfo;
begin
  BuildStatsLines(MemoLog.Lines);
end;

procedure TMainForm.ShowSettingsInfo;
var
  Dlg: TSettingsForm;
begin
  // 显示设置摘要
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  MemoLog.Lines.Add('               ' + T('Main.Settings.Title'));
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  ' + T('Main.Settings.DataPath'));
  MemoLog.Lines.Add('     ' + GetDataRootPath);
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  ' + T('Main.Settings.EditSettingsHint'));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  
  // 打开设置对话框
  Dlg := TSettingsForm.Create(Self);
  try
    if Dlg.ShowModal = mrOk then
      Log(T('Main.Logs.SettingsSaved'), 0)
    else
      Log(T('Main.Logs.SettingsCancelled'), 1);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.HandleDeviceAdded(Sender: TObject);
var
  NewDevice: TSTDevice;
begin
  if not Assigned(FDeviceManagerForm) then Exit;
  
  NewDevice := FDeviceManagerForm.GetNewDevice;
  try
    if FTaskManager.AddSyncthingDevice(NewDevice) then
    begin
      Log(TFmt('Main.Tasks.DeviceAddedSuccess', [NewDevice.Name]), 0);
      RefreshDeviceManagerList;
    end
    else
      Log(T('Main.Tasks.DeviceAddFailed'), 2);
  finally
    NewDevice.Free;
  end;
end;

procedure TMainForm.HandleDeviceRemoved(Sender: TObject);
var
  SelectedID: string;
begin
  if not Assigned(FDeviceManagerForm) then Exit;
  
  SelectedID := FDeviceManagerForm.GetSelectedDeviceID;
  if SelectedID <> '' then
  begin
    if FTaskManager.RemoveSyncthingDevice(SelectedID) then
    begin
      Log(TFmt('Main.Tasks.DeviceRemovedSuccess', [Copy(SelectedID, 1, 7)]), 0);
      RefreshDeviceManagerList;
    end
    else
      Log(T('Main.Tasks.DeviceRemoveFailed'), 2);
  end;
end;

procedure TMainForm.RefreshDeviceManagerList;
var
  DeviceList: TObjectList<TSTDevice>;
begin
  if not Assigned(FDeviceManagerForm) then Exit;
  
  DeviceList := FTaskManager.GetSyncthingDeviceList;
  if Assigned(DeviceList) then
    FDeviceManagerForm.LoadDevices(DeviceList);
end;

procedure TMainForm.ShowDevicesInfo;
var
  DeviceList: TObjectList<TSTDevice>;
  DevicesArr: TArray<TSTDevice>;
  I: Integer;
begin
  // 先在日志区显示摘要
  DevicesArr := FTaskManager.GetSyncthingDevices;
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  MemoLog.Lines.Add('               ' + T('Main.Devices.Title'));
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add(TFmt('Main.Devices.DevicesFound', [Length(DevicesArr)]));
  MemoLog.Lines.Add('');
  for I := 0 to High(DevicesArr) do
  begin
    if DevicesArr[I].Connected then
      MemoLog.Lines.Add(TFmt('Main.Devices.DeviceOnline', [DevicesArr[I].Name]))
    else
      MemoLog.Lines.Add(TFmt('Main.Devices.DeviceOffline', [DevicesArr[I].Name]));
  end;
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add(T('Main.Logs.Header'));
  
  // 打开设备管理对话框
  FDeviceManagerForm := TDeviceManagerForm.Create(Self);
  try
    // 获取设备列表并加载到对话框
    DeviceList := FTaskManager.GetSyncthingDeviceList;
    if Assigned(DeviceList) then
      FDeviceManagerForm.LoadDevices(DeviceList)
    else
    begin
      // 如果 API 未连接，创建空列表
      DeviceList := TObjectList<TSTDevice>.Create(True);
      FDeviceManagerForm.LoadDevices(DeviceList);
    end;
    
    // 设置事件处理器
    FDeviceManagerForm.OnDeviceAdded := HandleDeviceAdded;
    FDeviceManagerForm.OnDeviceRemoved := HandleDeviceRemoved;
    
    FDeviceManagerForm.ShowModal;
    
    // 更新日志区域显示最新状态
    DevicesArr := FTaskManager.GetSyncthingDevices;
    MemoLog.Lines.Clear;
    MemoLog.Lines.Add(T('Main.Logs.Header'));
    MemoLog.Lines.Add('               ' + T('Main.Devices.Title'));
    MemoLog.Lines.Add(T('Main.Logs.Header'));
    MemoLog.Lines.Add('');
    MemoLog.Lines.Add(TFmt('Main.Devices.DevicesFound', [Length(DevicesArr)]));
    MemoLog.Lines.Add('');
    for I := 0 to High(DevicesArr) do
    begin
      if DevicesArr[I].Connected then
        MemoLog.Lines.Add(TFmt('Main.Devices.DeviceOnline', [DevicesArr[I].Name]))
      else
        MemoLog.Lines.Add(TFmt('Main.Devices.DeviceOffline', [DevicesArr[I].Name]));
    end;
    MemoLog.Lines.Add('');
    MemoLog.Lines.Add(T('Main.Logs.Header'));
  finally
    FDeviceManagerForm.Free;
    FDeviceManagerForm := nil;
  end;
end;

procedure TMainForm.CheckSyncthingStatus;
begin
  // 静默检测 Syncthing：若未安装则尝试从内置压缩包自动解压
  if not FTaskManager.IsSyncthingInstalled then
  begin
    Log(T('Main.Tasks.SyncthingNotReady'), 1);
    Log(T('Main.Tasks.SyncthingHint'), 0);
  end
  else
  begin
    Log(T('Main.Tasks.SyncthingReady') + ' ' + FTaskManager.GetSyncthingPath, 0);
  end;
end;

procedure TMainForm.LoadWindowPosition;
begin
  {$IFDEF MSWINDOWS}
  // Restore window position using UniBase.FormState
  try
    if UBFormState.FormStateExists('MainForm') then
      UBFormState.RestoreFormState(Self);
  except
    // Ignore form state errors to avoid blocking startup
  end;
  {$ENDIF}
end;

procedure TMainForm.SaveWindowPosition;
begin
  {$IFDEF MSWINDOWS}
  // Persist window position using UniBase.FormState
  try
    // Do not save when minimized
    if Self.WindowState = TWindowState.wsMinimized then
      Exit;
    UBFormState.SaveFormState(Self);
  except
    // Ignore persistence errors on shutdown
  end;
  {$ENDIF}
end;

procedure TMainForm.UpdateEmptyState;
var
  VisibleCount: Integer;
  Card: TTaskCardFrame;
begin
  // 统计当前过滤条件下可见的任务数量
  VisibleCount := 0;
  for Card in FTaskCards do
  begin
    if Card.Visible then
      Inc(VisibleCount);
  end;
  
  // 根据可见任务数量显示/隐藏空状态
  if VisibleCount = 0 then
  begin
    ScrollBoxCards.Visible := False;
    LayoutEmptyState.Visible := True;
    
    // 根据当前过滤类型更新空状态文本（使用国际化）
    if FCurrentFilter = stLocal then
    begin
      LblEmptyTitle.Text := T('Empty.LocalTitle');
      LblEmptySubtitle.Text := T('Empty.LocalSubtitle');
    end
    else
    begin
      LblEmptyTitle.Text := T('Empty.RemoteTitle');
      LblEmptySubtitle.Text := T('Empty.RemoteSubtitle');
    end;
  end
  else
  begin
    ScrollBoxCards.Visible := True;
    LayoutEmptyState.Visible := False;
  end;
end;

procedure TMainForm.InitializeQuickShare;
var
  DataPath: string;
begin
  DataPath := GetDataRootPath;
  FQuickShareManager := TQuickShareManager.Create(DataPath);
  FQuickShareManager.OnLog := HandleQuickShareLog;
  
  FQuickShareForm := TQuickShareForm.Create(Self);
  FQuickShareForm.Parent := LayoutCards;  // 嵌入到卡片区域
  // FMX中Form无法设置Align，改为动态设置大小
  // FQuickShareForm.Align := TAlignLayout.Client;  // 填充整个区域
  FQuickShareForm.Visible := False;
  FQuickShareForm.SetManager(FQuickShareManager);
  FQuickShareForm.OnLog := HandleQuickShareLog;
  FQuickShareForm.DockMode := qsdDocked;
  FQuickShareForm.OnDockModeChanged := HandleQuickShareDockModeChanged;
end;

procedure TMainForm.ShowQuickShareInfo;
begin
  // 确保快传已初始化
  if not Assigned(FQuickShareManager) then
    InitializeQuickShare;
  
  // 隐藏任务相关UI
  ScrollBoxCards.Visible := False;
  LayoutEmptyState.Visible := False;
  
  // 根据当前 Dock 模式显示快传界面
  if FQuickShareDockMode = qsdDocked then
  begin
    if Assigned(FQuickShareForm) then
    begin
      FQuickShareForm.Parent := LayoutCards;
      // FQuickShareForm.Align := TAlignLayout.Client;  // FMX Form不支持Align
      FQuickShareForm.DockMode := qsdDocked;
      FQuickShareForm.Visible := True;
      FQuickShareForm.BringToFront;
    end;
    if Assigned(FQuickShareFloatingForm) then
      FQuickShareFloatingForm.Visible := False;
  end
  else // 浮动模式
  begin
    if not Assigned(FQuickShareFloatingForm) then
    begin
      FQuickShareFloatingForm := TQuickShareForm.Create(Self);
      FQuickShareFloatingForm.SetManager(FQuickShareManager);
      FQuickShareFloatingForm.OnLog := HandleQuickShareLog;
      FQuickShareFloatingForm.DockMode := qsdFloating;
      FQuickShareFloatingForm.OnDockModeChanged := HandleQuickShareDockModeChanged;
    end;
    FQuickShareFloatingForm.Visible := True;
    if Assigned(FQuickShareForm) then
      FQuickShareForm.Visible := False;
  end;
  
  Log(T('Nav.QuickShare') + ' - ' + T('Nav.QuickShareDesc'), 0);
  Log(TFmt('Main.QuickSharePathFmt', [FQuickShareManager.QuickSharePath]), 0);
end;

procedure TMainForm.HandleQuickShareLog(Sender: TObject; const Msg: string);
begin
  Log(TFmt('Main.Tasks.QuickSharePrefix', [Msg]), 0);
end;

procedure TMainForm.HandleQuickShareDockModeChanged(Sender: TObject; NewMode: TQuickShareDockMode);
begin
  FQuickShareDockMode := NewMode;

  case NewMode of
    qsdDocked:
      begin
        if Assigned(FQuickShareFloatingForm) then
          FQuickShareFloatingForm.Visible := False;
        if Assigned(FQuickShareForm) then
        begin
          FQuickShareForm.DockMode := qsdDocked;
          FQuickShareForm.Parent := LayoutCards;
          // FQuickShareForm.Align := TAlignLayout.Client;  // FMX Form不支持Align
          FQuickShareForm.Visible := True;
          FQuickShareForm.BringToFront;
        end;
      end;
    qsdFloating:
      begin
        if not Assigned(FQuickShareFloatingForm) then
        begin
          FQuickShareFloatingForm := TQuickShareForm.Create(Self);
          FQuickShareFloatingForm.SetManager(FQuickShareManager);
          FQuickShareFloatingForm.OnLog := HandleQuickShareLog;
          FQuickShareFloatingForm.OnDockModeChanged := HandleQuickShareDockModeChanged;
        end;
        FQuickShareFloatingForm.DockMode := qsdFloating;
        FQuickShareFloatingForm.Visible := True;
        if Assigned(FQuickShareForm) then
          FQuickShareForm.Visible := False;
      end;
  end;
end;

procedure TMainForm.AutoStartRealtimeTasks;
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
  RealtimeCount: Integer;
begin
  // 程序启动时自动启动所有启用的实时同步任务
  RealtimeCount := 0;
  Tasks := FTaskManager.GetLocalTasks;
  for Task in Tasks do
  begin
    // 检查任务是否启用且是实时同步模式 (SyncMode = 1)
    if Task.Enabled and (Task.LocalTaskData.SyncMode = 1) then
    begin
      FTaskManager.StartLocalTask(Task.ID);
      Inc(RealtimeCount);
    end;
  end;
  
  if RealtimeCount > 0 then
    Log(TFmt('Main.Tasks.AutoStartTasks', [RealtimeCount]), 0);
end;

procedure TMainForm.ShowNewCloudTaskDialog;
var
  Dlg: TNewCloudTaskForm;
  NewTask: TOmniTask;
begin
  Dlg := TNewCloudTaskForm.Create(Self);
  try
    if Dlg.ShowModal = mrOk then
    begin
      NewTask := FTaskManager.AddCloudTask(Dlg.TaskData);
      if Assigned(NewTask) then
        Log(T('Main.Tasks.CloudTaskCreated') + ': ' + Dlg.TaskData.TaskName, 0)
      else
        Log(T('Main.Tasks.CloudTaskCreateFailed'), 2);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ShowScreenShareInfo;
begin
  // 确保屏幕共享窗体已创建
  if not Assigned(FScreenShareForm) then
  begin
    FScreenShareForm := TScreenShareForm.Create(Self);
    FScreenShareForm.Parent := LayoutCards;  // 嵌入到卡片区域
    // FMX中Form无法设置Align，改为动态设置大小
    // FScreenShareForm.Align := TAlignLayout.Client;  // 填充整个区域
  end;
  
  // 隐藏任务相关UI
  ScrollBoxCards.Visible := False;
  LayoutEmptyState.Visible := False;
  
  // 传递 Syncthing API 并刷新设备列表
  FScreenShareForm.SetSyncthingAPI(FTaskManager.SyncthingAPI);
  FScreenShareForm.RefreshDeviceList(FTaskManager.GetSyncthingDeviceList);
  
  // 显示界面
  FScreenShareForm.Visible := True;
  FScreenShareForm.BringToFront;
  
  Log(T('Nav.ScreenShare') + ' - ' + T('Nav.ScreenShareDesc'), 0);
  Log(TFmt('Main.ScreenShareDefaultPortFmt', [SCREEN_SHARE_PORT]), 0);
end;

{$IFDEF MSWINDOWS}
procedure TMainForm.InitializeGlobalHotkeys;
var
  HK: TGlobalHotkeyManager;
begin
  // 初始化全局快捷键管理器
  TGlobalHotkeyManager.Initialize;
  
  HK := GlobalHotkeys;
  if Assigned(HK) then
  begin
    HK.OnHotkey := HandleGlobalHotkey;
    HK.LoadFromConfig;
    
    if HK.IsRegistered(haShowQuickShare) then
      Log(TFmt('Settings.HotkeyRegistered', ['Ctrl+Shift+V -> ' + T('Settings.HotkeyShowQuickShare')]), 0);
    if HK.IsRegistered(haShowMainWindow) then
      Log(TFmt('Settings.HotkeyRegistered', ['Ctrl+Shift+O -> ' + T('Settings.HotkeyShowMainWindow')]), 0);
  end;
end;
{$ELSE}
procedure TMainForm.InitializeGlobalHotkeys;
begin
  // Non-Windows: Global hotkeys not supported
end;
{$ENDIF}

procedure TMainForm.HandleGlobalHotkey(Action: THotkeyAction);
begin
  case Action of
    haShowQuickShare:
      ShowQuickShareWindow;
    haShowMainWindow:
      ToggleMainWindow;
    haQuickSendClipboard:
      QuickSendClipboard;
    haStartScreenShare:
      begin
        ShowScreenShareInfo;
      end;
    haToggleSync:
      begin
        if FTaskManager.GetRunningCount > 0 then
          HandleTrayPauseAllClick(nil)
        else
          HandleTrayStartAllClick(nil);
      end;
  end;
end;

procedure TMainForm.ShowQuickShareWindow;
begin
  // 确保快传已初始化
  if not Assigned(FQuickShareManager) then
    InitializeQuickShare;
  
  // 显示主窗口并切换到快传页面
  {$IFDEF MSWINDOWS}
  if Self.WindowState = TWindowState.wsMinimized then
    ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_RESTORE)
  else if not Self.Visible then
  begin
    Self.Show;
    ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_SHOW);
  end;
  {$ELSE}
  if Self.WindowState = TWindowState.wsMinimized then
    Self.WindowState := TWindowState.wsNormal
  else if not Self.Visible then
    Self.Show;
  {$ENDIF}
  
  Self.BringToFront;
  
  // 切换到快传页面
  FSidePanel.SelectedNav := navQuickShare;
  HandleNavItemClick(FSidePanel, navQuickShare);
end;

procedure TMainForm.QuickSendClipboard;
{$IFDEF MSWINDOWS}
var
  DropHandle: THandle;
  FileCount, I: Integer;
  FilePaths: TArray<string>;
  ClipText: string;
  Buf: array[0..MAX_PATH] of Char;
begin
  // 确保快传已初始化
  if not Assigned(FQuickShareManager) then
    InitializeQuickShare;

  if not OpenClipboard(0) then
  begin
    Log(T('QuickShare.ClipboardAccessFailed'), 2);
    Exit;
  end;
  try
    // 1. 检查是否有文件
    if IsClipboardFormatAvailable(CF_HDROP) then
    begin
      DropHandle := GetClipboardData(CF_HDROP);
      if DropHandle <> 0 then
      begin
        FileCount := DragQueryFile(DropHandle, $FFFFFFFF, nil, 0);
        SetLength(FilePaths, FileCount);
        for I := 0 to FileCount - 1 do
        begin
          DragQueryFile(DropHandle, I, Buf, MAX_PATH);
          FilePaths[I] := Buf;
        end;
      end;
    end
    // 2. 检查是否有文本
    else if IsClipboardFormatAvailable(CF_UNICODETEXT) then
    begin
      var DataHandle := GetClipboardData(CF_UNICODETEXT);
      if DataHandle <> 0 then
      begin
        var TextPtr := GlobalLock(DataHandle);
        if TextPtr <> nil then
        begin
          ClipText := PWideChar(TextPtr);
          GlobalUnlock(DataHandle);
        end;
      end;
    end;
  finally
    CloseClipboard;
  end;

  // 发送
  if Length(FilePaths) > 0 then
  begin
    FQuickShareManager.SendFiles(FilePaths);
    Log(TFmt('QuickShare.ClipboardFilesSentFmt', [Length(FilePaths)]), 0);
  end
  else if ClipText <> '' then
  begin
    FQuickShareManager.SendText(ClipText);
    Log(T('QuickShare.ClipboardTextSent'), 0);
  end
  else
    Log(T('QuickShare.ClipboardEmpty'), 1);
end;
{$ELSE}
begin
  Log(T('QuickShare.ClipboardNotSupported'), 1);
end;
{$ENDIF}

procedure TMainForm.ToggleMainWindow;
begin
  {$IFDEF MSWINDOWS}
  if Self.Visible and (Self.WindowState <> TWindowState.wsMinimized) then
  begin
    // 隐藏窗口
    ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_HIDE);
  end
  else
  begin
    // 显示窗口
    if Self.WindowState = TWindowState.wsMinimized then
      ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_RESTORE)
    else
    begin
      Self.Show;
      ShowWindow(FMX.Platform.Win.FormToHWND(Self), SW_SHOW);
    end;
    Self.BringToFront;
  end;
  {$ELSE}
  if Self.Visible then
    Self.Hide
  else
  begin
    Self.Show;
    Self.BringToFront;
  end;
  {$ENDIF}
end;

end.
