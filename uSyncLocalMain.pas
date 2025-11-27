unit uSyncLocalMain;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  Vcl.Menus, System.IOUtils, System.Win.Registry,
  uSyncEngine, uSyncDatabase, uSyncLocalTrayIcon, uDatabaseConfig, 
  uSyncSettingsForm, uSyncTaskEditForm, uDelayedDelete, uRecycleManagerForm;

type
  TfrmSyncLocalMain = class(TForm)
    pnlMain: TPanel;
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblStatus: TLabel;
    pnlStatus: TPanel;
    memoStatus: TMemo;
    pnlBottom: TPanel;
    btnAddTask: TButton;
    btnEditTask: TButton;
    btnDeleteTask: TButton;
    btnSyncNow: TButton;
    btnSettings: TButton;
    btnExit: TButton;
    StatusBar1: TStatusBar;
    MainMenu1: TMainMenu;
    miFile: TMenuItem;
    miFileExit: TMenuItem;
    miTools: TMenuItem;
    miSettings: TMenuItem;
    miHelp: TMenuItem;
    miAbout: TMenuItem;
    Splitter1: TSplitter;
    lvTasks: TListView;

    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);

    procedure btnAddTaskClick(Sender: TObject);
    procedure btnEditTaskClick(Sender: TObject);
    procedure btnDeleteTaskClick(Sender: TObject);
    procedure btnSyncNowClick(Sender: TObject);
    procedure btnSettingsClick(Sender: TObject);
    procedure btnExitClick(Sender: TObject);
    procedure miFileExitClick(Sender: TObject);
    procedure miSettingsClick(Sender: TObject);
    procedure miRecycleManagerClick(Sender: TObject);
    procedure miRebuildDbClick(Sender: TObject);
    procedure miAboutClick(Sender: TObject);
    procedure WMQueryEndSession(var Message: TWMQueryEndSession); message WM_QUERYENDSESSION;
    procedure WMSize(var Message: TWMSize); message WM_SIZE;

  private
    FTrayIcon: TSyncLocalTrayIcon;
    FDatabase: TSyncDatabase;
    FSyncEngine: TSyncEngine;
    FTaskList: TList;
    FAutoStartEnabled: Boolean;
    FCleanupTimer: TTimer;
    FRescanTimer: TTimer;

    procedure InitializeTrayIcon;
    procedure LoadTasks;
    procedure UpdateUI;
    procedure LogMessage(const AMessage: string);
    procedure SetupAutoStart(AEnable: Boolean);
    function IsAutoStartEnabled: Boolean;
    procedure CleanupTimerProc(Sender: TObject);
    procedure PerformRecycleCleanup;
    procedure HandleSyncProgress(const P: uSyncEngine.TSyncProgress);
    procedure RescanTimerProc(Sender: TObject);

  public
    procedure MinimizeToTray;
    procedure RestoreFromTray;
  end;

var
  frmSyncLocalMain: TfrmSyncLocalMain;

implementation

{$R *.dfm}

{ TfrmSyncLocalMain }

procedure TfrmSyncLocalMain.RescanTimerProc(Sender: TObject);
begin
  if Assigned(FSyncEngine) then
    FSyncEngine.RunPeriodicFullRescan;
end;

procedure TfrmSyncLocalMain.FormCreate(Sender: TObject);
var
  DbPath: string;
begin
  // 初始化托盘图标（最先初始化，确保托盘可显示）
  InitializeTrayIcon;
  
  FTaskList := TList.Create;
  FAutoStartEnabled := IsAutoStartEnabled;
  
  // 尝试连接数据库
  DbPath := TDatabaseConfig.GetDatabasePath;
  try
    FDatabase := TSyncDatabase.Create(DbPath);
    
    if FDatabase.Connect then
    begin
      LogMessage('数据库已连接: ' + DbPath);
      // 加载同步任务
      LoadTasks;
      // 启动实时同步任务（仅启动模式为实时且已启用的任务）
      if Assigned(FSyncEngine) then
      begin
        FSyncEngine.Database := FDatabase;
        FSyncEngine.LoadTasksFromDatabase;
        for var I := 0 to FSyncEngine.Tasks.Count - 1 do
          FSyncEngine.Tasks[I].OnProgress := HandleSyncProgress;
        StatusBar1.SimpleText := '状态：首次同步中...';
        // 启动实时任务，并为启用的手动任务执行一次初始同步
        FSyncEngine.StartRealtimeTasks;
        FSyncEngine.RunInitialSyncForEnabledTasks;
        LogMessage('已启动实时同步任务');
      end;
    end
    else
    begin
      LogMessage('警告：数据库连接失败 - ' + DbPath);
    end;
  except
    on E: Exception do
      LogMessage('错误：数据库初始化异常 - ' + E.Message);
  end;
  
  // 初始化定时清理器（每6小时清理一次过期回收站文件）
  FCleanupTimer := TTimer.Create(Self);
  FCleanupTimer.Interval := 6 * 60 * 60 * 1000; // 6小时
  FCleanupTimer.OnTimer := CleanupTimerProc;
  FCleanupTimer.Enabled := True;

  FRescanTimer := TTimer.Create(Self);
  FRescanTimer.Interval := 60 * 60 * 1000;
  FRescanTimer.OnTimer := RescanTimerProc;
  FRescanTimer.Enabled := True;
  
  // 启动时立即执行一次清理
  PerformRecycleCleanup;
  
  // 更新界面
  UpdateUI;
  
  // 支持 /silent 参数：开机自启时隐藏窗口到托盘
  for var I := 1 to ParamCount do
  begin
    if SameText(ParamStr(I), '/silent') or SameText(ParamStr(I), '-silent') then
    begin
      MinimizeToTray;
      Break;
    end;
  end;
end;

procedure TfrmSyncLocalMain.FormDestroy(Sender: TObject);
begin
  if Assigned(FCleanupTimer) then
  begin
    FCleanupTimer.Enabled := False;
    FreeAndNil(FCleanupTimer);
  end;
  if Assigned(FRescanTimer) then
  begin
    FRescanTimer.Enabled := False;
    FreeAndNil(FRescanTimer);
  end;
  
  if Assigned(FTrayIcon) then
    FreeAndNil(FTrayIcon);
  
  if Assigned(FSyncEngine) then
    FreeAndNil(FSyncEngine);
  
  if Assigned(FDatabase) then
  begin
    FDatabase.Disconnect;
    FreeAndNil(FDatabase);
  end;
  
  FreeAndNil(FTaskList);
end;

procedure TfrmSyncLocalMain.FormShow(Sender: TObject);
begin
  LogMessage('syncLocal v1.0.0 已启动');
end;

procedure TfrmSyncLocalMain.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  // 最小化到托盘而不是关闭
  if not (csDestroying in ComponentState) then
  begin
    Action := caNone;
    MinimizeToTray;
  end;
end;

procedure TfrmSyncLocalMain.WMSize(var Message: TWMSize);
begin
  inherited;
  if Message.SizeType = SIZE_MINIMIZED then
    MinimizeToTray;
end;

procedure TfrmSyncLocalMain.WMQueryEndSession(var Message: TWMQueryEndSession);
begin
  // 系统关闭时保存状态
  LogMessage('系统关闭事件');
  Message.Result := 1; // 允许系统关闭
end;

procedure TfrmSyncLocalMain.InitializeTrayIcon;
begin
  FTrayIcon := TSyncLocalTrayIcon.Create(Self);
  FSyncEngine := TSyncEngine.Create(Self);
  FTrayIcon.Initialize(Self, FDatabase, FSyncEngine);
  FTrayIcon.MinimizeToTray := True;
  FTrayIcon.ShowNotifications := True;
end;

procedure TfrmSyncLocalMain.LoadTasks;
var
  Tasks: TArray<uSyncDatabase.TSyncTask>;
  I: Integer;
  Item: TListItem;
begin
  if not Assigned(FDatabase) then
    Exit;
  
  lvTasks.Clear;
  Tasks := FDatabase.GetAllSyncTasks;
  
  LogMessage(Format('已加载 %d 个同步任务', [Length(Tasks)]));
  
  for I := 0 to High(Tasks) do
  begin
    Item := lvTasks.Items.Add;
    Item.Caption := Tasks[I].Name;
    Item.SubItems.Add(Tasks[I].SourcePath);
    Item.SubItems.Add(Tasks[I].TargetPath);
    if Tasks[I].IsEnabled then
      Item.SubItems.Add('已启用')
    else
      Item.SubItems.Add('已禁用');
    Item.Data := Pointer(Tasks[I].TaskID); // 存储任务 ID
  end;
end;

procedure TfrmSyncLocalMain.UpdateUI;
var
  S: string;
begin
  S := StatusBar1.SimpleText;
  if (Pos('状态：同步中', S) = 0) and (Pos('状态：首次同步中', S) = 0) and (Pos('状态：正在同步', S) = 0) then
    StatusBar1.SimpleText := '状态：空闲 | ' + FormatDateTime('HH:mm:ss', Now);
  
  if lvTasks.Items.Count = 0 then
    lblStatus.Caption := '未配置任何同步任务'
  else
    lblStatus.Caption := Format('已配置 %d 个同步任务', [lvTasks.Items.Count]);
end;

procedure TfrmSyncLocalMain.LogMessage(const AMessage: string);
begin
  memoStatus.Lines.Add('[' + FormatDateTime('HH:mm:ss', Now) + '] ' + AMessage);
  
  // 自动滚动到最底部
  if memoStatus.Lines.Count > 0 then
    memoStatus.Perform(EM_LINESCROLL, 0, memoStatus.Lines.Count);
end;

procedure TfrmSyncLocalMain.HandleSyncProgress(const P: uSyncEngine.TSyncProgress);
begin
  TThread.Queue(nil,
    procedure
    begin
      StatusBar1.SimpleText := Format('状态：同步中 %.0f%% | %s', [P.Percent, P.CurrentFile]);
    end);
end;

procedure TfrmSyncLocalMain.SetupAutoStart(AEnable: Boolean);
const
  RegPath = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RegKey = 'syncLocal';
begin
  var
    Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, True) then
    begin
      if AEnable then
      begin
        // 添加开机自启
        Registry.WriteString(RegKey, '"' + ParamStr(0) + '" /silent');
        LogMessage('已启用开机自启动');
      end
      else
      begin
        // 删除开机自启
        Registry.DeleteValue(RegKey);
        LogMessage('已禁用开机自启动');
      end;
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;

function TfrmSyncLocalMain.IsAutoStartEnabled: Boolean;
const
  RegPath = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RegKey = 'syncLocal';
begin
  var
    Registry := TRegistry.Create;
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKey(RegPath, False) then
    begin
      Result := Registry.ValueExists(RegKey);
      Registry.CloseKey;
    end
    else
      Result := False;
  finally
    Registry.Free;
  end;
end;

procedure TfrmSyncLocalMain.MinimizeToTray;
begin
  ShowWindow(Handle, SW_HIDE);
  WindowState := wsMinimized;
end;

procedure TfrmSyncLocalMain.RestoreFromTray;
begin
  ShowWindow(Handle, SW_SHOW);
  WindowState := wsNormal;
  BringToFront;
end;

procedure TfrmSyncLocalMain.btnAddTaskClick(Sender: TObject);
var
  TaskForm: TfrmSyncTaskEdit;
begin
  if not Assigned(FDatabase) or not FDatabase.IsConnected then
  begin
    ShowMessage('数据库未连接，无法添加任务');
    Exit;
  end;
  
  TaskForm := TfrmSyncTaskEdit.Create(Application);
  try
    TaskForm.Initialize(FDatabase, 0); // 0 = 新任务
    if TaskForm.ShowModal = mrOk then
    begin
      LoadTasks;
      UpdateUI;
      LogMessage('新任务已添加');
      if Assigned(FSyncEngine) then
      begin
        FSyncEngine.Database := FDatabase;
        FSyncEngine.LoadTasksFromDatabase;
        for var I := 0 to FSyncEngine.Tasks.Count - 1 do
          FSyncEngine.Tasks[I].OnProgress := HandleSyncProgress;
        StatusBar1.SimpleText := '状态：首次同步中...';
        FSyncEngine.StartRealtimeTasks;
        FSyncEngine.RunInitialSyncForEnabledTasks;
        LogMessage('实时任务已更新并启动');
      end;
    end;
  finally
    TaskForm.Free;
  end;
end;

procedure TfrmSyncLocalMain.btnEditTaskClick(Sender: TObject);
var
  TaskForm: TfrmSyncTaskEdit;
  TaskID: Integer;
begin
  if lvTasks.Selected = nil then
  begin
    ShowMessage('请先选择要编辑的任务');
    Exit;
  end;
  
  if not Assigned(FDatabase) or not FDatabase.IsConnected then
  begin
    ShowMessage('数据库未连接，无法编辑任务');
    Exit;
  end;
  
  TaskID := Integer(lvTasks.Selected.Data);
  
  TaskForm := TfrmSyncTaskEdit.Create(Application);
  try
    TaskForm.Initialize(FDatabase, TaskID);
    if TaskForm.ShowModal = mrOk then
    begin
      LoadTasks;
      UpdateUI;
      LogMessage('任务已更新');
      if Assigned(FSyncEngine) then
      begin
        FSyncEngine.Database := FDatabase;
        FSyncEngine.LoadTasksFromDatabase;
        FSyncEngine.StartRealtimeTasks;
        LogMessage('实时任务已更新并启动');
      end;
    end;
  finally
    TaskForm.Free;
  end;
end;

procedure TfrmSyncLocalMain.btnDeleteTaskClick(Sender: TObject);
var
  TaskID: Integer;
  TaskName: string;
begin
  if lvTasks.Selected = nil then
  begin
    ShowMessage('请先选择要删除的任务');
    Exit;
  end;
  
  if not Assigned(FDatabase) or not FDatabase.IsConnected then
  begin
    ShowMessage('数据库未连接，无法删除任务');
    Exit;
  end;
  
  TaskID := Integer(lvTasks.Selected.Data);
  TaskName := lvTasks.Selected.Caption;
  
  if MessageDlg('确定要删除任务 "' + TaskName + '" 吗？', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
  begin
    if FDatabase.DeleteSyncTask(TaskID) then
    begin
      LoadTasks;
      UpdateUI;
      LogMessage('任务 "' + TaskName + '" 已删除');
    end
    else
      ShowMessage('删除任务失败');
  end;
end;

procedure TfrmSyncLocalMain.btnSyncNowClick(Sender: TObject);
var
  TaskID: Integer;
  TaskName: string;
  DBTask: uSyncDatabase.TSyncTask;
  SyncTask: uSyncEngine.TSyncTask;
begin
  if lvTasks.Selected = nil then
  begin
    ShowMessage('请先选择要同步的任务');
    Exit;
  end;
  
  if not Assigned(FDatabase) or not FDatabase.IsConnected then
  begin
    ShowMessage('数据库未连接，无法执行同步');
    Exit;
  end;
  
  TaskID := Integer(lvTasks.Selected.Data);
  TaskName := lvTasks.Selected.Caption;
  
  // 从数据库获取任务信息
  DBTask := FDatabase.GetSyncTask(TaskID);
  if DBTask.TaskID <= 0 then
  begin
    ShowMessage('无法获取任务信息');
    Exit;
  end;
  
  // 检查任务是否启用
  if not DBTask.IsEnabled then
  begin
    if MessageDlg('任务 "' + TaskName + '" 已禁用，是否仍要执行同步？', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  end;
  
  // 创建同步任务并执行
  LogMessage('开始同步任务: ' + TaskName);
  LogMessage('  源: ' + DBTask.SourcePath);
  LogMessage('  目标: ' + DBTask.TargetPath);
  StatusBar1.SimpleText := '状态：正在同步 "' + TaskName + '"...';
  Application.ProcessMessages;
  
  SyncTask := uSyncEngine.TSyncTask.CreateWithDatabase(FDatabase);
  SyncTask.TaskID := DBTask.TaskID;
  SyncTask.Name := DBTask.Name;
  SyncTask.SourcePath := DBTask.SourcePath;
  SyncTask.TargetPath := DBTask.TargetPath;
  SyncTask.Mode := DBTask.SyncMode;
  SyncTask.ConflictStrategy := DBTask.ConflictStrategy;
  SyncTask.Enabled := DBTask.IsEnabled;
  SyncTask.FilterRules := DBTask.FilterRules;
  SyncTask.OnProgress := HandleSyncProgress;

  TThread.CreateAnonymousThread(
    procedure
    var
      TaskRef: uSyncEngine.TSyncTask;
    begin
      TaskRef := SyncTask;
      try
        TaskRef.Execute;
        TThread.Queue(nil,
          procedure
          begin
            LogMessage('同步完成: ' + TaskName);
            StatusBar1.SimpleText := '状态：空闲 | ' + FormatDateTime('HH:mm:ss', Now);
            ShowMessage('同步完成!');
          end);
      except
        on E: Exception do
        begin
          TThread.Queue(nil,
            procedure
            begin
              LogMessage('同步失败: ' + TaskName + ' - ' + E.Message);
              StatusBar1.SimpleText := '状态：空闲 | ' + FormatDateTime('HH:mm:ss', Now);
              ShowMessage('同步失败: ' + E.Message);
            end);
        end;
      end;
      TaskRef.Free;
    end).Start;
end;

procedure TfrmSyncLocalMain.btnSettingsClick(Sender: TObject);
begin
  miSettingsClick(Sender);
end;

procedure TfrmSyncLocalMain.btnExitClick(Sender: TObject);
begin
  // 最小化到托盘而不是退出
  MinimizeToTray;
end;

procedure TfrmSyncLocalMain.miFileExitClick(Sender: TObject);
begin
  btnExitClick(Sender);
end;

procedure TfrmSyncLocalMain.miSettingsClick(Sender: TObject);
var
  SettingsForm: TfrmSyncSettings;
begin
  SettingsForm := TfrmSyncSettings.Create(Application);
  try
    SettingsForm.Initialize(FDatabase);
    SettingsForm.ShowModal;
  finally
    SettingsForm.Free;
  end;
end;

procedure TfrmSyncLocalMain.miRecycleManagerClick(Sender: TObject);
var
  RecycleForm: TfrmRecycleManager;
begin
  if not Assigned(FDatabase) or not FDatabase.IsConnected then
  begin
    ShowMessage('Database is not connected. Please connect before opening the recycle manager.');
    Exit;
  end;

  RecycleForm := TfrmRecycleManager.Create(Self);
  try
    RecycleForm.Initialize(FDatabase);
    RecycleForm.ShowModal;
  finally
    RecycleForm.Free;
  end;
end;

procedure TfrmSyncLocalMain.miRebuildDbClick(Sender: TObject);
begin
  if not Assigned(FDatabase) then
  begin
    ShowMessage('数据库未初始化。');
    Exit;
  end;

  if MessageDlg('将删除并重建当前目录下的 SyncLocal.db，继续吗？', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;

  try
    if FDatabase.RebuildDatabase then
    begin
      LogMessage('数据库已重建: ' + TDatabaseConfig.GetDatabasePath);
      LoadTasks;
      UpdateUI;
      ShowMessage('数据库重建完成。');
    end
    else
      ShowMessage('数据库重建失败。');
  except
    on E: Exception do
      ShowMessage('数据库重建失败: ' + E.Message);
  end;
end;

procedure TfrmSyncLocalMain.miAboutClick(Sender: TObject);
begin
  ShowMessage(
    'syncLocal v1.0.0' + sLineBreak +
    '本地文件同步服务' + sLineBreak + sLineBreak +
    '© 2025 Augment Code' + sLineBreak +
    'https://github.com/yourusername/syncLocal'
  );
end;

procedure TfrmSyncLocalMain.CleanupTimerProc(Sender: TObject);
begin
  // 定时器触发时执行清理
  PerformRecycleCleanup;
end;

procedure TfrmSyncLocalMain.PerformRecycleCleanup;
var
  Tasks: TArray<TSyncTask>;
  Task: TSyncTask;
  TotalCleaned: Integer;
  CleanedCount: Integer;
begin
  if not Assigned(FDatabase) then Exit;
  
  TotalCleaned := 0;
  try
    // 获取所有启用的同步任务
    Tasks := FDatabase.GetAllSyncTasks;
    
    for Task in Tasks do
    begin
      if not Task.IsEnabled then Continue;
      
      // 清理源目录的过期回收站文件
      if TDirectory.Exists(Task.SourcePath) then
      begin
        CleanedCount := TDelayedDeleteManager.CleanupExpired(
          Task.SourcePath, FDatabase.Connection);
        Inc(TotalCleaned, CleanedCount);
      end;
      
      // 清理目标目录的过期回收站文件
      if TDirectory.Exists(Task.TargetPath) then
      begin
        CleanedCount := TDelayedDeleteManager.CleanupExpired(
          Task.TargetPath, FDatabase.Connection);
        Inc(TotalCleaned, CleanedCount);
      end;
    end;
    
    if TotalCleaned > 0 then
      LogMessage(Format('已清理 %d 个过期文件', [TotalCleaned]));
  except
    on E: Exception do
      LogMessage('清理过期文件时出错: ' + E.Message);
  end;
end;

end.
