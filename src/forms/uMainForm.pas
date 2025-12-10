unit uMainForm;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Variants,
  System.Generics.Collections, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.Objects,
  FMX.Layouts, FMX.StdCtrls, FMX.Controls.Presentation, FMX.ScrollBox, FMX.Memo,
  FMX.Effects, FMX.Memo.Types,
  uAppTheme, uSidePanelFrame, uTaskCardFrame, uTaskManager,
  uNewLocalTaskForm, uNewRemoteTaskForm, uDeviceManagerForm, uSettingsForm,
  uQuickShareForm, uQuickShareManager,
  uScreenShareForm, uSyncthingRelay
  {$IFDEF MSWINDOWS}
  , uTrayIcon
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
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnNewTaskClick(Sender: TObject);
    procedure BtnClearLogClick(Sender: TObject);
    procedure BtnExportLogClick(Sender: TObject);
  private
    FSidePanel: TSidePanelFrame;
    FTaskCards: TObjectList<TTaskCardFrame>;
    FCurrentFilter: TSyncType;
    FShowAllTasks: Boolean;
    FTaskManager: TTaskManager;
    FDeviceManagerForm: TDeviceManagerForm;
    FQuickShareManager: TQuickShareManager;
    FQuickShareForm: TQuickShareForm;
    FScreenShareForm: TScreenShareForm;
    FForceClose: Boolean;
    {$IFDEF MSWINDOWS}
    FTrayIcon: TTrayIcon;
    procedure InitializeTrayIcon;
    procedure HandleTrayClick(Sender: TObject);
    procedure HandleTrayDblClick(Sender: TObject);
    procedure HandleTrayShowClick(Sender: TObject);
    procedure HandleTrayExitClick(Sender: TObject);
    procedure HandleTrayStartAllClick(Sender: TObject);
    procedure HandleTrayPauseAllClick(Sender: TObject);
    {$ENDIF}
    procedure InitializeSidePanel;
    procedure InitializeTaskManager;
    procedure InitializeUI;
    procedure ApplyTheme;
    procedure HandleNavItemClick(Sender: TObject; NavItem: TNavItemType);
    procedure HandleTaskStartClick(Sender: TObject);
    procedure HandleTaskPauseClick(Sender: TObject);
    procedure HandleTaskDeleteClick(Sender: TObject);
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
    procedure ShowSettingsInfo;
    procedure ShowDevicesInfo;
    procedure ShowQuickShareInfo;
    procedure ShowScreenShareInfo;
    procedure InitializeQuickShare;
    procedure HandleQuickShareLog(Sender: TObject; const Msg: string);
    procedure RefreshDeviceManagerList;
    procedure CheckSyncthingStatus;
    procedure LoadWindowPosition;
    procedure SaveWindowPosition;
    procedure UpdateEmptyState;
  public
    procedure UpdateStatusBar;
  end;

var
  MainForm: TMainForm;

implementation

{$R *.fmx}

uses
  System.DateUtils, System.IniFiles, uSyncthingModels, uAtomicWrite,
  FMX.DialogService
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.ShellAPI
  {$ENDIF};

procedure TMainForm.FormCreate(Sender: TObject);
var
  StartMinimized: Boolean;
  I: Integer;
begin
  FTaskCards := TObjectList<TTaskCardFrame>.Create(False);
  FCurrentFilter := stLocal;
  FShowAllTasks := False;
  FForceClose := False;
  
  // 清理残留的临时文件
  TAtomicWrite.CleanupAppTempFiles;
  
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
  
  Log('OmniSync 全能同步已启动', 0);
  Log('版本 1.0.0 - FMX 跨平台版本', 0);
  
  // 检测 Syncthing 安装状态
  CheckSyncthingStatus;
  
  // 如果是最小化启动，隐藏窗口
  if StartMinimized then
  begin
    Self.Hide;
    Log('已以最小化模式启动', 0);
  end;
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  SaveWindowPosition;
  {$IFDEF MSWINDOWS}
  FreeAndNil(FTrayIcon);
  {$ENDIF}
  FreeAndNil(FScreenShareForm);
  FreeAndNil(FQuickShareForm);
  FreeAndNil(FQuickShareManager);
  FreeAndNil(FTaskManager);
  FTaskCards.Free;
end;

procedure TMainForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if not FForceClose then
  begin
    // 最小化到托盘而不是关闭
    Action := TCloseAction.caNone;
    Self.Hide;
    {$IFDEF MSWINDOWS}
    if Assigned(FTrayIcon) then
      FTrayIcon.ShowBalloon('OmniSync', '程序已最小化到托盘，双击图标打开主窗口');
    {$ENDIF}
    Log('已最小化到系统托盘', 0);
  end
  else
    Action := TCloseAction.caFree;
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
  FTrayIcon.UpdateTooltip('OmniSync 全能同步');
  FTrayIcon.Show;
end;

procedure TMainForm.HandleTrayClick(Sender: TObject);
begin
  // 单击显示窗口
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayDblClick(Sender: TObject);
begin
  // 双击显示窗口
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayShowClick(Sender: TObject);
begin
  Self.Show;
  Self.BringToFront;
end;

procedure TMainForm.HandleTrayExitClick(Sender: TObject);
var
  RunningCount: Integer;
  Card: TTaskCardFrame;
begin
  // 检查是否有运行中的任务
  RunningCount := 0;
  for Card in FTaskCards do
    if Card.Status = ssRunning then
      Inc(RunningCount);
  
  if RunningCount > 0 then
  begin
    // 显示确认对话框
    TDialogService.MessageDialog(
      Format('当前有 %d 个任务正在运行中，确定要退出吗？', [RunningCount]),
      TMsgDlgType.mtConfirmation,
      [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
      TMsgDlgBtn.mbNo,
      0,
      procedure(const AResult: TModalResult)
      begin
        if AResult = mrYes then
        begin
          FForceClose := True;
          Log('用户退出程序', 0);
          Application.Terminate;
        end;
      end);
  end
  else
  begin
    FForceClose := True;
    Log('用户退出程序', 0);
    Application.Terminate;
  end;
end;

procedure TMainForm.HandleTrayStartAllClick(Sender: TObject);
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  Tasks := FTaskManager.GetAllTasks;
  for Task in Tasks do
  begin
    if Task.TaskType = ottLocal then
      FTaskManager.StartLocalTask(Task.ID)
    else
      FTaskManager.StartRemoteTask(Task.ID);
  end;
  Log('已启动所有任务', 0);
  if Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon('OmniSync', '已启动所有同步任务');
end;

procedure TMainForm.HandleTrayPauseAllClick(Sender: TObject);
var
  Tasks: TArray<TOmniTask>;
  Task: TOmniTask;
begin
  Tasks := FTaskManager.GetAllTasks;
  for Task in Tasks do
  begin
    if Task.TaskType = ottLocal then
      FTaskManager.StopLocalTask(Task.ID)
    else
      FTaskManager.StopRemoteTask(Task.ID);
  end;
  Log('已暂停所有任务', 0);
  if Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon('OmniSync', '已暂停所有同步任务');
end;
{$ENDIF}

procedure TMainForm.InitializeTaskManager;
var
  DataPath: string;
begin
  DataPath := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'OmniSync');
  FTaskManager := TTaskManager.Create(DataPath);
  FTaskManager.OnTaskAdded := HandleTaskAdded;
  FTaskManager.OnTaskRemoved := HandleTaskRemoved;
  FTaskManager.OnTaskUpdated := HandleTaskUpdated;
  FTaskManager.OnLog := HandleTaskLog;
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
  Caption := 'OmniSync 全能同步';
  LblPageTitle.Text := '🏠 局域网同步';
  LblPageSubtitle.Text := '本地文件夹同步任务';
  LblSearchPlaceholder.Text := '🔍 搜索任务...';
  LblBtnNewTask.Text := '+ 新建局域网任务';
  LblLogTitle.Text := '📝 实时日志';
  LblBtnClearLog.Text := '清空';
  LblBtnExportLog.Text := '导出';
end;

procedure TMainForm.HandleNavItemClick(Sender: TObject; NavItem: TNavItemType);
var
  ShowTaskUI: Boolean;
begin
  ShowTaskUI := NavItem in [navLocalTasks, navRemoteTasks];
  
  // 显示/隐藏任务相关 UI
  BtnNewTask.Visible := ShowTaskUI;
  SearchBox.Visible := ShowTaskUI;
  ScrollBoxCards.Visible := ShowTaskUI;
  
  // 隐藏快传界面（如果不在快传页）
  if (NavItem <> navQuickShare) and Assigned(FQuickShareForm) then
    FQuickShareForm.Visible := False;
  
  // 隐藏屏幕共享界面（如果不在屏幕共享页）
  if (NavItem <> navScreenShare) and Assigned(FScreenShareForm) then
    FScreenShareForm.Visible := False;
  
  case NavItem of
    navLocalTasks:
      begin
        LblPageTitle.Text := '🏠 局域网同步';
        LblPageSubtitle.Text := '本地文件夹同步任务';
        LblBtnNewTask.Text := '+ 新建局域网任务';
        FilterTasksByType(stLocal);
      end;
    navRemoteTasks:
      begin
        LblPageTitle.Text := '🌐 远程同步';
        LblPageSubtitle.Text := 'Syncthing 多设备同步任务';
        LblBtnNewTask.Text := '+ 新建远程任务';
        FilterTasksByType(stRemote);
      end;
    navQuickShare:
      begin
        LblPageTitle.Text := '⚡ 快传';
        LblPageSubtitle.Text := '文件快传 / 文字快传';
        ShowQuickShareInfo;
      end;
    navScreenShare:
      begin
        LblPageTitle.Text := '🖥 屏幕共享';
        LblPageSubtitle.Text := '向其他设备广播屏幕画面';
        ShowScreenShareInfo;
      end;
    navStats:
      begin
        LblPageTitle.Text := '📊 统计信息';
        LblPageSubtitle.Text := '查看同步统计数据';
        ShowStatsInfo;
      end;
    navLogs:
      begin
        LblPageTitle.Text := '📝 同步日志';
        LblPageSubtitle.Text := '查看详细的同步日志';
      end;
    navSettings:
      begin
        LblPageTitle.Text := '⚙️ 设置';
        LblPageSubtitle.Text := '配置应用程序选项';
        ShowSettingsInfo;
      end;
    navDevices:
      begin
        LblPageTitle.Text := '📱 设备管理';
        LblPageSubtitle.Text := '管理 Syncthing 设备';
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
begin
  // 清空现有卡片
  while FTaskCards.Count > 0 do
  begin
    FTaskCards[0].Free;
    FTaskCards.Delete(0);
  end;
  
  // 加载局域网任务
  Tasks := FTaskManager.GetLocalTasks;
  for Task in Tasks do
    CreateTaskCard(Task);
  
  // 加载远程任务
  Tasks := FTaskManager.GetRemoteTasks;
  for Task in Tasks do
    CreateTaskCard(Task);
    
  // 如果没有任务，显示示例
  if FTaskCards.Count = 0 then
  begin
    Log('暂无同步任务，点击"新建任务"开始', 0);
  end;
end;

procedure TMainForm.CreateTaskCard(Task: TOmniTask);
var
  Card: TTaskCardFrame;
  CardStatus: TSyncStatus;
begin
  Card := TTaskCardFrame.Create(Self);
  Card.Name := '';  // 清除名称避免冲突
  Card.Parent := FlowLayoutCards;
  Card.Width := 310;
  Card.Height := 155;
  Card.Margins.Right := 20;
  Card.Margins.Bottom := 15;
  
  // 设置任务类型
  if Task.TaskType = ottLocal then
    Card.SyncType := stLocal
  else
    Card.SyncType := stRemote;
  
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
  Card.OnClick := HandleTaskCardClick;
  
  FTaskCards.Add(Card);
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
    if Card.SyncType = stLocal then
      FTaskManager.StartLocalTask(Card.TaskID)
    else
      FTaskManager.StartRemoteTask(Card.TaskID);
  end;
end;

procedure TMainForm.HandleTaskPauseClick(Sender: TObject);
var
  Card: TTaskCardFrame;
begin
  if Sender is TTaskCardFrame then
  begin
    Card := TTaskCardFrame(Sender);
    if Card.SyncType = stLocal then
      FTaskManager.StopLocalTask(Card.TaskID)
    else
      FTaskManager.StopRemoteTask(Card.TaskID);
  end;
end;

procedure TMainForm.HandleTaskDeleteClick(Sender: TObject);
var
  Card: TTaskCardFrame;
  TaskID: string;
  IsLocal: Boolean;
begin
  if Sender is TTaskCardFrame then
  begin
    Card := TTaskCardFrame(Sender);
    TaskID := Card.TaskID;
    IsLocal := Card.SyncType = stLocal;
    
    // 二次确认删除
    TDialogService.MessageDialog(
      Format('确定要删除任务 "%s" 吗？', [Card.TaskName]),
      TMsgDlgType.mtConfirmation,
      [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
      TMsgDlgBtn.mbNo,
      0,
      procedure(const AResult: TModalResult)
      begin
        if AResult = mrYes then
        begin
          if IsLocal then
            FTaskManager.DeleteLocalTask(TaskID)
          else
            FTaskManager.DeleteRemoteTask(TaskID);
        end;
      end);
  end;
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
    
    if Card.SyncType = stLocal then
    begin
      // 编辑局域网任务
      LocalDlg := TNewLocalTaskForm.Create(Self);
      try
        LocalData := Task.LocalTaskData;
        LocalDlg.LoadTaskData(LocalData);
        
        if LocalDlg.ShowModal = mrOk then
        begin
          FTaskManager.UpdateLocalTask(Task.ID, LocalDlg.TaskData);
          Log(Format('任务已更新: %s', [LocalDlg.TaskData.TaskName]), 0);
        end;
      finally
        LocalDlg.Free;
      end;
    end
    else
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
          Log(Format('远程任务已更新: %s', [RemoteDlg.TaskData.FolderLabel]), 0);
        end;
      finally
        RemoteDlg.Free;
      end;
    end;
  end;
end;

procedure TMainForm.HandleTaskAdded(Sender: TObject; Task: TOmniTask);
begin
  CreateTaskCard(Task);
  FilterTasksByType(FCurrentFilter);
  UpdateStatusBar;
  UpdateEmptyState;
end;

procedure TMainForm.HandleTaskRemoved(Sender: TObject; Task: TOmniTask);
var
  Card: TTaskCardFrame;
  I: Integer;
begin
  for I := FTaskCards.Count - 1 downto 0 do
  begin
    if FTaskCards[I].TaskID = Task.ID then
    begin
      Card := FTaskCards[I];
      FTaskCards.Delete(I);
      Card.Free;
      Break;
    end;
  end;
  UpdateStatusBar;
  UpdateEmptyState;
end;

procedure TMainForm.HandleTaskUpdated(Sender: TObject; Task: TOmniTask);
var
  Card: TTaskCardFrame;
  CardStatus: TSyncStatus;
  OldStatus: TSyncStatus;
begin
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
    FTrayIcon.ShowBalloon('同步完成', Format('任务 "%s" 已完成', [Task.Name]));
  if (CardStatus = ssError) and (OldStatus = ssRunning) and Assigned(FTrayIcon) then
    FTrayIcon.ShowBalloon('同步出错', Format('任务 "%s" 发生错误', [Task.Name]), NIIF_ERROR);
  {$ENDIF}
  
  UpdateStatusBar;
end;

procedure TMainForm.HandleTaskLog(Sender: TObject; const Message: string; Level: Integer);
begin
  Log(Message, Level);
end;

procedure TMainForm.Log(const AMessage: string; AType: Integer);
const
  MAX_LOG_LINES = 2000;
var
  TimeStr: string;
  Prefix: string;
begin
  TimeStr := FormatDateTime('hh:nn:ss', Now);
  
  case AType of
    0: Prefix := '✓';
    1: Prefix := '⚠';
    2: Prefix := '✗';
  else
    Prefix := '•';
  end;
  
  // 限制日志行数防止内存溢出
  if MemoLog.Lines.Count >= MAX_LOG_LINES then
  begin
    MemoLog.Lines.BeginUpdate;
    try
      // 一次性删除多行以减少UI刷新（例如删除最旧的100行）
      while MemoLog.Lines.Count > (MAX_LOG_LINES - 100) do
        MemoLog.Lines.Delete(0);
    finally
      MemoLog.Lines.EndUpdate;
    end;
  end;
  
  MemoLog.Lines.Add(Format('[%s] %s %s', [TimeStr, Prefix, AMessage]));
  MemoLog.GoToTextEnd;
end;

procedure TMainForm.UpdateStatusBar;
var
  RunningCount, PausedCount, ErrorCount: Integer;
  Card: TTaskCardFrame;
  TrayStatus: string;
begin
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
  
  LblStatusInfo.Text := Format('🟢 运行中 | 总任务: %d | 运行中: %d | %d 设备在线',
    [FTaskCards.Count, RunningCount, 1]);
  
  {$IFDEF MSWINDOWS}
  // 更新托盘图标状态提示
  if Assigned(FTrayIcon) then
  begin
    if ErrorCount > 0 then
      TrayStatus := Format('OmniSync - %d 个任务出错', [ErrorCount])
    else if RunningCount > 0 then
      TrayStatus := Format('OmniSync - 同步中 (%d)', [RunningCount])
    else if PausedCount > 0 then
      TrayStatus := Format('OmniSync - %d 个任务已暂停', [PausedCount])
    else if FTaskCards.Count > 0 then
      TrayStatus := Format('OmniSync - %d 个任务就绪', [FTaskCards.Count])
    else
      TrayStatus := 'OmniSync 全能同步';
    FTrayIcon.UpdateTooltip(TrayStatus);
  end;
  {$ENDIF}
end;

procedure TMainForm.BtnNewTaskClick(Sender: TObject);
begin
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
  MemoLog.Lines.Clear;
  Log('日志已清空', 0);
end;

procedure TMainForm.BtnExportLogClick(Sender: TObject);
var
  SaveDlg: TSaveDialog;
  FileName: string;
  LogContent: TStringList;
begin
  if MemoLog.Lines.Count = 0 then
  begin
    Log('日志为空，无需导出', 1);
    Exit;
  end;
  
  SaveDlg := TSaveDialog.Create(Self);
  try
    SaveDlg.Title := '导出日志';
    SaveDlg.Filter := '文本文件 (*.txt)|*.txt|所有文件 (*.*)|*.*';
    SaveDlg.DefaultExt := 'txt';
    SaveDlg.FileName := Format('OmniSync_Log_%s.txt', [FormatDateTime('yyyymmdd_hhnnss', Now)]);
    
    if SaveDlg.Execute then
    begin
      FileName := SaveDlg.FileName;
      LogContent := TStringList.Create;
      try
        // 添加头部信息
        LogContent.Add('OmniSync 全能同步 - 日志导出');
        LogContent.Add('导出时间: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
        LogContent.Add('────────────────────────────────────────');
        LogContent.Add('');
        LogContent.AddStrings(MemoLog.Lines);
        if TAtomicWrite.SaveStringList(FileName, LogContent, TEncoding.UTF8) then
          Log(Format('日志已导出: %s', [FileName]), 0)
        else
          Log('日志导出失败', 2);
      finally
        LogContent.Free;
      end;
    end;
  finally
    SaveDlg.Free;
  end;
end;

procedure TMainForm.ShowStatsInfo;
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
  
  // 在日志区域显示统计信息
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('               📊 同步统计信息');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add(Format('  📁 总任务数:     %d', [TotalTasks]));
  MemoLog.Lines.Add(Format('  🏠 局域网任务:   %d', [LocalCount]));
  MemoLog.Lines.Add(Format('  🌐 远程任务:     %d', [RemoteCount]));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add('  任务状态分布:');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add(Format('  🟢 运行中:       %d', [RunningCount]));
  MemoLog.Lines.Add(Format('  ✅ 已完成:       %d', [CompleteCount]));
  MemoLog.Lines.Add(Format('  🟡 已暂停:       %d', [PausedCount]));
  MemoLog.Lines.Add(Format('  ⚪ 空闲:         %d', [IdleCount]));
  if ErrorCount > 0 then
    MemoLog.Lines.Add(Format('  ❌ 错误:         %d', [ErrorCount]));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add('  Syncthing 设备:');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add(Format('  📱 总设备数:     %d', [Length(Devices)]));
  MemoLog.Lines.Add(Format('  🟢 在线设备:     %d', [OnlineDevices]));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add('  同步进度:');
  MemoLog.Lines.Add('───────────────────────────────────────');
  MemoLog.Lines.Add(Format('  📊 平均进度:     %.1f%%', [AvgProgress]));
  MemoLog.Lines.Add('');
  
  {$IFDEF MSWINDOWS}
  // 磁盘空间信息
  DriveLetter := System.IOUtils.TPath.GetDocumentsPath[1];
  if GetDiskFreeSpaceEx(PChar(DriveLetter + ':\'), FreeBytes, TotalBytes, @TotalFreeBytes) then
  begin
    UsedPercent := ((TotalBytes - FreeBytes) / TotalBytes) * 100;
    MemoLog.Lines.Add('───────────────────────────────────────');
    MemoLog.Lines.Add(Format('  💾 磁盘空间 (%s:):', [DriveLetter]));
    MemoLog.Lines.Add('───────────────────────────────────────');
    MemoLog.Lines.Add(Format('  总容量:         %.1f GB', [TotalBytes / (1024*1024*1024)]));
    MemoLog.Lines.Add(Format('  可用空间:       %.1f GB', [FreeBytes / (1024*1024*1024)]));
    MemoLog.Lines.Add(Format('  使用率:         %.1f%%', [UsedPercent]));
    MemoLog.Lines.Add('');
  end;
  {$ENDIF}
  
  MemoLog.Lines.Add('═══════════════════════════════════════');
end;

procedure TMainForm.ShowSettingsInfo;
var
  Dlg: TSettingsForm;
begin
  // 显示设置摘要
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('               ⚙️ 应用设置');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  📂 数据存储位置:');
  MemoLog.Lines.Add('     ' + System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'OmniSync'));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  点击"编辑设置"打开设置对话框...');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  
  // 打开设置对话框
  Dlg := TSettingsForm.Create(Self);
  try
    if Dlg.ShowModal = mrOk then
      Log('设置已保存', 0)
    else
      Log('设置未保存', 1);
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
      Log(Format('添加设备成功: %s', [NewDevice.Name]), 0);
      RefreshDeviceManagerList;
    end
    else
      Log('添加设备失败', 2);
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
      Log(Format('移除设备成功: %s...', [Copy(SelectedID, 1, 7)]), 0);
      RefreshDeviceManagerList;
    end
    else
      Log('移除设备失败', 2);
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
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('               📱 设备管理');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add(Format('  已发现 %d 个设备', [Length(DevicesArr)]));
  MemoLog.Lines.Add('');
  for I := 0 to High(DevicesArr) do
  begin
    if DevicesArr[I].Connected then
      MemoLog.Lines.Add(Format('  🟢 %s', [DevicesArr[I].Name]))
    else
      MemoLog.Lines.Add(Format('  ⚪ %s', [DevicesArr[I].Name]));
  end;
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  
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
    MemoLog.Lines.Add('═══════════════════════════════════════');
    MemoLog.Lines.Add('               📱 设备管理');
    MemoLog.Lines.Add('═══════════════════════════════════════');
    MemoLog.Lines.Add('');
    MemoLog.Lines.Add(Format('  已发现 %d 个设备', [Length(DevicesArr)]));
    MemoLog.Lines.Add('');
    for I := 0 to High(DevicesArr) do
    begin
      if DevicesArr[I].Connected then
        MemoLog.Lines.Add(Format('  🟢 %s', [DevicesArr[I].Name]))
      else
        MemoLog.Lines.Add(Format('  ⚪ %s', [DevicesArr[I].Name]));
    end;
    MemoLog.Lines.Add('');
    MemoLog.Lines.Add('═══════════════════════════════════════');
  finally
    FDeviceManagerForm.Free;
    FDeviceManagerForm := nil;
  end;
end;

procedure TMainForm.CheckSyncthingStatus;
begin
  // 检测 Syncthing 是否安装
  if not FTaskManager.IsSyncthingInstalled then
  begin
    Log('⚠ Syncthing 未安装 - 远程同步功能不可用', 1);
    Log('提示: 局域网同步功能可正常使用', 0);
    Log('下载 Syncthing: https://syncthing.net/downloads/', 0);
    
    // 延迟显示提示对话框
    TThread.CreateAnonymousThread(
      procedure
      begin
        Sleep(500);
        TThread.Synchronize(nil,
          procedure
          begin
            TDialogService.MessageDialog(
              'Syncthing 未安装' + #13#10 + #13#10 +
              '远程同步功能需要 Syncthing。' + #13#10 +
              '局域网同步功能可正常使用。' + #13#10 + #13#10 +
              '是否前往官网下载 Syncthing？' + #13#10 +
              '(下载后请将 syncthing.exe 放入程序目录)',
              TMsgDlgType.mtInformation,
              [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
              TMsgDlgBtn.mbYes,
              0,
              procedure(const AResult: TModalResult)
              begin
                if AResult = mrYes then
                begin
                  ShellExecute(0, 'open', 'https://syncthing.net/downloads/', nil, nil, SW_SHOWNORMAL);
                end;
              end);
          end);
      end).Start;
  end
  else
  begin
    Log('✓ Syncthing 已安装: ' + FTaskManager.GetSyncthingPath, 0);
  end;
end;

procedure TMainForm.LoadWindowPosition;
var
  IniFile: TIniFile;
  IniPath: string;
  L, T, W, H: Integer;
  CenterPoint: TPointF;
  IsOnScreen: Boolean;
  I: Integer;
begin
  IniPath := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'OmniSync');
  if not System.IOUtils.TDirectory.Exists(IniPath) then
    System.IOUtils.TDirectory.CreateDirectory(IniPath);
  IniPath := System.IOUtils.TPath.Combine(IniPath, 'window.ini');
  
  if not System.IOUtils.TFile.Exists(IniPath) then Exit;
  
  IniFile := TIniFile.Create(IniPath);
  try
    L := IniFile.ReadInteger('Window', 'Left', -1);
    T := IniFile.ReadInteger('Window', 'Top', -1);
    W := IniFile.ReadInteger('Window', 'Width', -1);
    H := IniFile.ReadInteger('Window', 'Height', -1);
    
    // 验证窗口尺寸合法性
    if (W < 200) or (H < 200) then Exit;
    
    // 计算窗口中心点
    CenterPoint := PointF(L + W / 2, T + H / 2);
    
    // 检查中心点是否在任何有效屏幕内
    IsOnScreen := False;
    for I := 0 to Screen.DisplayCount - 1 do
    begin
      if Screen.Displays[I].Bounds.Contains(CenterPoint) then
      begin
        IsOnScreen := True;
        Break;
      end;
    end;
    
    if IsOnScreen then
    begin
      // 位置有效，直接恢复
      Self.Left := L;
      Self.Top := T;
      Self.Width := W;
      Self.Height := H;
    end
    else
    begin
      // 位置无效（可能断开了显示器），重置到主屏幕中心
      Self.Width := W;
      Self.Height := H;
      if Self.Width > Screen.Width then Self.Width := Round(Screen.Width * 0.8);
      if Self.Height > Screen.Height then Self.Height := Round(Screen.Height * 0.8);
      
      Self.Left := Round((Screen.Width - Self.Width) / 2);
      Self.Top := Round((Screen.Height - Self.Height) / 2);
      
      Log('检测到窗口位置在屏幕外，已重置到主屏幕', 1);
    end;
  finally
    IniFile.Free;
  end;
end;

procedure TMainForm.SaveWindowPosition;
var
  IniFile: TIniFile;
  IniPath: string;
begin
  // 不保存最小化状态的位置
  if Self.WindowState = TWindowState.wsMinimized then Exit;
  
  IniPath := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'OmniSync');
  if not System.IOUtils.TDirectory.Exists(IniPath) then
    System.IOUtils.TDirectory.CreateDirectory(IniPath);
  IniPath := System.IOUtils.TPath.Combine(IniPath, 'window.ini');
  
  IniFile := TIniFile.Create(IniPath);
  try
    IniFile.WriteInteger('Window', 'Left', Round(Self.Left));
    IniFile.WriteInteger('Window', 'Top', Round(Self.Top));
    IniFile.WriteInteger('Window', 'Width', Round(Self.Width));
    IniFile.WriteInteger('Window', 'Height', Round(Self.Height));
  finally
    IniFile.Free;
  end;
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
    
    // 根据当前过滤类型更新空状态文本
    if FCurrentFilter = stLocal then
    begin
      LblEmptyTitle.Text := '还没有局域网同步任务';
      LblEmptySubtitle.Text := '点击下方按钮创建您的第一个局域网同步任务';
    end
    else
    begin
      LblEmptyTitle.Text := '还没有远程同步任务';
      LblEmptySubtitle.Text := '点击下方按钮创建您的第一个远程同步任务';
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
  DataPath := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetDocumentsPath, 'OmniSync');
  FQuickShareManager := TQuickShareManager.Create(DataPath);
  FQuickShareManager.OnLog := HandleQuickShareLog;
  
  FQuickShareForm := TQuickShareForm.Create(Self);
  FQuickShareForm.Parent := LayoutContent;
  FQuickShareForm.Visible := False;
  FQuickShareForm.SetManager(FQuickShareManager);
  FQuickShareForm.OnLog := HandleQuickShareLog;
end;

procedure TMainForm.ShowQuickShareInfo;
begin
  // 确保快传已初始化
  if not Assigned(FQuickShareManager) then
    InitializeQuickShare;
  
  // 显示快传界面
  if Assigned(FQuickShareForm) then
  begin
    FQuickShareForm.Visible := True;
    FQuickShareForm.BringToFront;
  end;
  
  // 隐藏任务相关UI
  ScrollBoxCards.Visible := False;
  LayoutEmptyState.Visible := False;
  
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('               ⚡ 快传');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  📁 文件快传 - 快速发送文件到远程设备');
  MemoLog.Lines.Add('  📝 文字快传 - 快速发送文字/剪贴板内容');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  快传目录: ' + FQuickShareManager.QuickSharePath);
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('═══════════════════════════════════════');
end;

procedure TMainForm.HandleQuickShareLog(Sender: TObject; const Msg: string);
begin
  Log('[快传] ' + Msg, 0);
end;

procedure TMainForm.ShowScreenShareInfo;
begin
  // 确保屏幕共享窗体已创建
  if not Assigned(FScreenShareForm) then
  begin
    FScreenShareForm := TScreenShareForm.Create(Self);
    FScreenShareForm.Parent := LayoutContent;
  end;
  
  // 传递 Syncthing API 并刷新设备列表
  FScreenShareForm.SetSyncthingAPI(FTaskManager.SyncthingAPI);
  FScreenShareForm.RefreshDeviceList(FTaskManager.GetSyncthingDeviceList);
  
  // 显示界面
  FScreenShareForm.Visible := True;
  FScreenShareForm.BringToFront;
  
  // 隐藏任务相关UI
  ScrollBoxCards.Visible := False;
  LayoutEmptyState.Visible := False;
  
  MemoLog.Lines.Clear;
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('               🖥 屏幕共享');
  MemoLog.Lines.Add('═══════════════════════════════════════');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  📺 广播屏幕 - 选择设备后开始共享');
  MemoLog.Lines.Add('  👁 观看屏幕 - 输入 IP 连接观看');
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('  默认端口: ' + IntToStr(SCREEN_SHARE_PORT));
  MemoLog.Lines.Add('');
  MemoLog.Lines.Add('═══════════════════════════════════════');
end;

end.
