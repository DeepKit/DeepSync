program syncLocal;

uses
  Vcl.Forms,
  Winapi.Windows,
  System.SysUtils,
  System.IOUtils,
  uSyncLocalMain in 'uSyncLocalMain.pas' {frmSyncLocalMain},
  uSyncDatabase in 'uSyncDatabase.pas',
  uSyncEngine in 'uSyncEngine.pas',
  uFileSystemWatcher in 'uFileSystemWatcher.pas',
  uNativeFileWatcher in 'uNativeFileWatcher.pas',
  uRealtimeSyncManager in 'uRealtimeSyncManager.pas',
  uSyncExecutorSimple in 'uSyncExecutorSimple.pas',
  uFileSyncComparerSimple in 'uFileSyncComparerSimple.pas',
  uConflictResolver in 'uConflictResolver.pas',
  uNetworkPathManager in 'uNetworkPathManager.pas',
  uSyncPresets in 'uSyncPresets.pas',
  uDatabaseMigration in 'uDatabaseMigration.pas',
  uDatabaseConfig in 'uDatabaseConfig.pas',
  uSyncLocalTrayIcon in 'uSyncLocalTrayIcon.pas',
  uLogger in 'uLogger.pas',
  uSyncTaskModel in 'uSyncTaskModel.pas',
  uSyncFilter in 'uSyncFilter.pas',
  uSyncTaskRepository in 'uSyncTaskRepository.pas',
  uSyncTaskExecutor in 'uSyncTaskExecutor.pas',
  uSyncTaskMonitor in 'uSyncTaskMonitor.pas',
  uAppConfig in 'uAppConfig.pas',
  uPerformanceMonitor in 'uPerformanceMonitor.pas',
  uFastFileEnumerator in 'uFastFileEnumerator.pas',
  uCredentialManager in 'uCredentialManager.pas',
  uNetworkCredentialForm in 'uNetworkCredentialForm.pas' {frmNetworkCredential},
  uExceptionHandler in 'uExceptionHandler.pas',
  uWebDAVClient in 'uWebDAVClient.pas',
  uWebDAVSyncProvider in 'uWebDAVSyncProvider.pas',
  uWebDAVCredentialForm in 'uWebDAVCredentialForm.pas' {frmWebDAVCredential},
  uSyncProgressForm in 'uSyncProgressForm.pas' {frmSyncProgress},
  uSecureString in 'uSecureString.pas',
  uI18N in 'uI18N.pas',
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Phys.SQLite, Data.DB;

{$R *.res}

var
  DbPath: string;
  CmdLineParams: string;
  IsSilent: Boolean;
  ShowConfig: Boolean;
  ExecuteSync: Boolean;
  hSingleInstanceMutex: THandle;

procedure ParseCommandLine;
var
  I: Integer;
  Param: string;
begin
  IsSilent := False;
  ShowConfig := False;
  ExecuteSync := False;
  
  for I := 1 to ParamCount do
  begin
    Param := ParamStr(I).ToLower;
    if Param = '/silent' then
      IsSilent := True
    else if Param = '/config' then
      ShowConfig := True
    else if Param = '/sync' then
      ExecuteSync := True;
  end;
end;

begin
  // 加载应用程序配置
  AppConfig.LoadFromFile;
  
  // 初始化日志系统
  Logger.Targets := [ltDebugOutput, ltFile];
  Logger.MinLevel := llInfo;
  Logger.SetLogFile(TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'logs\syncLocal.log'));
  Logger.LogInfo('Application', 'Application starting...');
  Logger.LogInfo('Application', 'Config loaded from: ' + AppConfig.ConfigPath);
  
  // 初始化国际化系统
  I18N.Initialize;
  Logger.LogInfo('Application', 'Language: ' + I18N.CurrentLanguage);
  
  // 单实例校验
  var MutexName: string;
  MutexName := 'Global\' + ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_SingleInstance';
  hSingleInstanceMutex := CreateMutex(nil, True, PChar(MutexName));
  if (hSingleInstanceMutex = 0) or (GetLastError = ERROR_ALREADY_EXISTS) then
  begin
    if hSingleInstanceMutex <> 0 then
      CloseHandle(hSingleInstanceMutex);
    Logger.LogWarning('Application', 'Another instance is already running');
    MessageBox(0,
      PChar('程序已在运行，不能同时启动多个实例。'),
      PChar('提示'),
      MB_OK or MB_ICONINFORMATION or MB_TOPMOST);
    Halt(0);
  end;

  try
    // 解析命令行参数
    ParseCommandLine;
    
    Application.Initialize;
    Application.MainFormOnTaskbar := True;
    Application.ShowMainForm := not IsSilent;

    // 入口前置关键资源自检（fail-closed）
    try
      DbPath := TDatabaseConfig.GetDatabasePath;
      Logger.LogInfo('Application', 'Database path: ' + DbPath);
      // 如果数据库不存在，则报错并退出（严格依赖 root.txt 指定的项目根目录）
      if not TFile.Exists(DbPath) then
        raise Exception.Create('未找到数据库文件: ' + DbPath + sLineBreak +
          '请确认与程序同目录的 root.txt 指向的项目根目录正确，且该目录下存在与程序同名的 .db 文件。');
    except
      on E: Exception do
      begin
        MessageBox(0, 
          PChar('错误：' + E.Message), 
          '初始化失败', 
          MB_OK or MB_ICONERROR or MB_TOPMOST);
        Halt(1);
      end;
    end;

    // 无界面一次性同步模式：/sync
    if ExecuteSync then
    begin
      try
        var DB := TSyncDatabase.Create(DbPath);
        try
          if not DB.Connect then
            raise Exception.Create('数据库连接失败: ' + DbPath);
          Logger.LogInfo('Application', 'Executing one-off sync for enabled tasks');
          var Engine := TSyncEngine.CreateWithDatabase(nil, DB);
          try
            Engine.LoadTasksFromDatabase;
            for var I := 0 to Engine.Tasks.Count - 1 do
            begin
              if Engine.Tasks[I].Enabled then
              begin
                try
                  Engine.Tasks[I].Execute; // 同步执行，顺序处理
                except
                  on E: Exception do
                    Logger.LogError('Application', 'Task execute failed: ' + E.Message);
                end;
              end;
            end;
          finally
            Engine.Free;
          end;
        finally
          DB.Disconnect;
          DB.Free;
        end;
      except
        on E: Exception do
        begin
          Logger.LogError('Application', 'One-off sync failed: ' + E.Message);
          Halt(2);
        end;
      end;
      Logger.LogInfo('Application', 'One-off sync completed');
      Halt(0);
    end;

    // 创建主窗体
    Application.CreateForm(TfrmSyncLocalMain, frmSyncLocalMain);

    // 启动后自动打开设置窗口：/config
    if ShowConfig then
      frmSyncLocalMain.miSettingsClick(nil);

    // 根据命令行参数决定窗体显示
    if not IsSilent then
      frmSyncLocalMain.Show;

    // 进入消息循环
    Application.Run;
  finally
    // 释放单实例互斥量
    if hSingleInstanceMutex <> 0 then
      CloseHandle(hSingleInstanceMutex);
    
    Logger.LogInfo('Application', 'Application terminated');
    Logger.CloseLogFile;
  end;
end.
