unit uSyncDatabase;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.IOUtils, System.Variants, Data.DB, System.Generics.Collections,
  System.SyncObjs,
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Stan.Async,
  FireDAC.DApt, FireDAC.UI.Intf,
  FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat,
  FireDAC.Stan.Param, System.Hash, UniBase.i18n, uBasicProtection, uAntiTamperPackage, uDatabaseConfig, uPathSecurity, uLogger,
  uExceptionHandler;

type
  // 同步模式枚举
  TSyncMode = (smManual, smRealtime);
  
  // 同步方向枚举
  TSyncDirection = (
    sdSourceToTarget,   // 单向: 源 → 目标
    sdTargetToSource,   // 单向: 目标 → 源
    sdBidirectional     // 双向同步
  );
  
  // 同步状态枚举
  TSyncStatus = (ssIdle, ssRunning, ssPaused, ssError, ssCompleted);
  
  // 同步分类枚举
  TSyncCategory = (scDocuments, scCode, scMedia, scBackup, scCustom);
  
  // 冲突解决策略枚举
  TConflictStrategy = (csSourcePriority, csTargetPriority, csNewerPriority, csAskUser);
  
  // 文件类型枚举
  TFileCategory = (fcCustom, fcImage, fcMusic, fcVideo, fcDocument, fcDeveloper);
  
  // 同步任务记录
  TSyncTask = record
    TaskID: Integer;
    Name: string;
    SourcePath: string;
    TargetPath: string;
    SyncMode: TSyncMode;
    SyncDirection: TSyncDirection; // 同步方向
    ConflictStrategy: TConflictStrategy;
    IsEnabled: Boolean;
    FilterRules: string; // JSON格式的过滤规则
    PresetID: Integer;
    FileType: TFileCategory; // 文件类型分类
    UseHashComparison: Boolean; // 是否使用哈希比较
    HashOption: Integer; // 哈希选项：0=全量，1=抽样，2=快速
    AutoResume: Boolean; // 程序重启后是否自动恢复实时同步
    CreatedAt: TDateTime;
    UpdatedAt: TDateTime;
  end;

  TCloudTaskRecord = record
    TaskID: string;
    Name: string;
    LocalPath: string;
    RemotePath: string;
    IsEnabled: Boolean;
    PayloadJSON: string;
    CreatedAt: TDateTime;
    UpdatedAt: TDateTime;
  end;
  
  // 预设模板记录
  TSyncPreset = record
    ID: Integer;
    Name: string;
    Description: string;
    FilterRules: string; // JSON格式的过滤规则
    ConflictStrategy: TConflictStrategy;
    IsSystem: Boolean; // 是否为系统预设
    CreatedAt: TDateTime;
  end;
  
  // 同步历史记录
  TSyncHistory = record
    ID: Integer;
    TaskID: Integer;
    SyncType: string; // 'manual' 或 'realtime'
    StartTime: TDateTime;
    EndTime: TDateTime;
    FilesScanned: Integer;
    FilesCopied: Integer;
    FilesUpdated: Integer;
    FilesDeleted: Integer;
    FilesSkipped: Integer;
    BytesTransferred: Int64;
    ErrorMessage: string;
    Status: string; // 'success', 'error', 'cancelled'
  end;
  
  // 文件状态记录
  TFileState = record
    ID: Integer;
    TaskID: Integer;
    FilePath: string; // 相对路径
    FileHash: string;
    FileSize: Int64;
    ModifiedTime: TDateTime;
    LastSyncTime: TDateTime;
    SyncStatus: string; // 'synced', 'pending', 'conflict', 'error'
    ExistsInSource: Boolean;
    ExistsInTarget: Boolean;
  end;

type
  TSyncDatabase = class
  private
    FConnection: TFDConnection;
    FQuery: TFDQuery;
    FDatabasePath: string;
    FPassword: string;
    FConnected: Boolean;
    FDatabaseLock: TCriticalSection;
    
    procedure InitializeDatabase;
    procedure CreateTables;
    procedure CreateDefaultPresets;
    procedure LogDebug(const AMessage: string);
    procedure LogError(const AMessage: string);
    procedure LogInfo(const AMessage: string);
    
  public
    constructor Create(const ADatabasePath: string; const APassword: string = '');
    destructor Destroy; override;
    
    // 连接管理
    function Connect: Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function RebuildDatabase: Boolean;
    
    // 同步任务管理
    function CreateSyncTask(const ATask: TSyncTask): Integer;
    function UpdateSyncTask(const ATask: TSyncTask): Boolean;
    function DeleteSyncTask(const ATaskID: Integer): Boolean;
    function GetSyncTask(const ATaskID: Integer): TSyncTask;
    function GetAllSyncTasks: TArray<TSyncTask>;
    function GetEnabledSyncTasks: TArray<TSyncTask>;
    function UpdateSyncTaskAutoResume(const ATaskID: Integer; AAutoResume: Boolean): Boolean;

    // 云任务管理
    function UpsertCloudTask(const ATask: TCloudTaskRecord): Boolean;
    function DeleteCloudTask(const ATaskID: string): Boolean;
    function GetAllCloudTasks: TArray<TCloudTaskRecord>;
    
    // 预设模板管理
    function CreatePreset(const APreset: TSyncPreset): Integer;
    function UpdatePreset(const APreset: TSyncPreset): Boolean;
    function DeletePreset(const APresetID: Integer): Boolean;
    function GetPreset(const APresetID: Integer): TSyncPreset;
    function GetAllPresets: TArray<TSyncPreset>;
    function GetSystemPresets: TArray<TSyncPreset>;
    
    // 同步历史管理
    function CreateSyncHistory(const AHistory: TSyncHistory): Integer;
    function GetSyncHistory(const ATaskID: Integer; const ALimit: Integer = 100): TArray<TSyncHistory>;
    function DeleteSyncHistory(const ATaskID: Integer): Boolean;
    
    // 文件状态管理
    function UpdateFileState(const AFileState: TFileState): Boolean;
    function BatchUpdateFileStates(const AStates: TArray<TFileState>): Boolean;
    function GetFileStates(const ATaskID: Integer): TArray<TFileState>;
    function GetFileStateMap(const ATaskID: Integer): TDictionary<string, TFileState>;
    function DeleteFileStates(const ATaskID: Integer): Boolean;
    function GetPendingFiles(const ATaskID: Integer): TArray<TFileState>;
    function GetConflictFiles(const ATaskID: Integer): TArray<TFileState>;
    
    // 获取项目根目录下的数据库路径
    class function GetProjectDatabasePath: string;
    
    // 事务管理
    procedure BeginTransaction;
    procedure CommitTransaction;
    procedure RollbackTransaction;
    function InTransaction: Boolean;
    
    // 属性
    property Connection: TFDConnection read FConnection;
    property DatabasePath: string read FDatabasePath;
  end;

implementation

{ TSyncDatabase }

constructor TSyncDatabase.Create(const ADatabasePath: string; const APassword: string = '');
begin
  inherited Create;
  FDatabasePath := ADatabasePath;
  FPassword := APassword;
  FConnection := TFDConnection.Create(nil);
  FQuery := TFDQuery.Create(nil);
  FConnected := False;
  FDatabaseLock := TCriticalSection.Create;
end;

destructor TSyncDatabase.Destroy;
begin
  try
    Disconnect;
  except
  end;
  try
    FreeAndNil(FQuery);
  except
  end;
  try
    FreeAndNil(FConnection);
  except
  end;
  try
    FreeAndNil(FDatabaseLock);
  except
  end;
  inherited Destroy;
end;

function TSyncDatabase.Connect: Boolean;
begin
  Result := False;
  try
    if FConnected then
    begin
      Result := True;
      Exit;
    end;
    
    FConnection.DriverName := 'SQLite';
    FConnection.Params.Values['Database'] := FDatabasePath;
    
    if FPassword <> '' then
      FConnection.Params.Values['Password'] := FPassword;
    
    FConnection.LoginPrompt := False;
    FConnection.Connected := True;
    
    FQuery.Connection := FConnection;
    
    InitializeDatabase;
    CreateTables;
    
    FConnected := True;
    Result := True;
    
    LogInfo(T('Database.Connected'));
  except
    on E: Exception do
    begin
      ExceptionHandler.Handle(E, 'SyncDatabase.Connect');
      Result := False;
    end;
  end;
end;

procedure TSyncDatabase.Disconnect;
begin
  if FConnected and Assigned(FConnection) then
  begin
    try
      FConnection.Connected := False;
    except
    end;
    FConnected := False;
    try
      LogInfo(T('Database.Disconnected'));
    except
    end;
  end;
end;

function TSyncDatabase.IsConnected: Boolean;
begin
  Result := FConnected and FConnection.Connected;
end;

function TSyncDatabase.RebuildDatabase: Boolean;
var
  WalPath, ShmPath: string;
begin
  Result := False;
  try
    Disconnect;
    WalPath := FDatabasePath + '-wal';
    ShmPath := FDatabasePath + '-shm';
    if TFile.Exists(FDatabasePath) then
      TFile.Delete(FDatabasePath);
    if TFile.Exists(WalPath) then
      TFile.Delete(WalPath);
    if TFile.Exists(ShmPath) then
      TFile.Delete(ShmPath);
    FConnected := False;
    Result := Connect;
  except
    on E: Exception do
    begin
      ExceptionHandler.Handle(E, 'SyncDatabase.RebuildDatabase');
      raise;
    end;
  end;
end;

procedure TSyncDatabase.InitializeDatabase;
begin
  // 设置数据库参数
  FConnection.ExecSQL('PRAGMA foreign_keys = ON');
  FConnection.ExecSQL('PRAGMA journal_mode = WAL');
  FConnection.ExecSQL('PRAGMA synchronous = NORMAL');
  FConnection.ExecSQL('PRAGMA cache_size = 10000');
  FConnection.ExecSQL('PRAGMA temp_store = memory');
end;

procedure TSyncDatabase.CreateTables;
begin
  try
    LogDebug('CreateTables: Creating database tables...');
    
    // 创建同步任务表
    LogDebug('CreateTables: Creating sync_tasks table...');
    FQuery.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS sync_tasks (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  name TEXT NOT NULL,' +
      '  source_path TEXT NOT NULL,' +
      '  target_path TEXT NOT NULL,' +
      '  sync_mode INTEGER NOT NULL DEFAULT 0,' + // 0=manual, 1=realtime
      '  conflict_strategy INTEGER NOT NULL DEFAULT 0,' + // 0=source, 1=target, 2=newer, 3=ask
      '  is_enabled BOOLEAN NOT NULL DEFAULT 1,' +
      '  auto_resume BOOLEAN,' +
      '  filter_rules TEXT,' + // JSON格式
      '  preset_id INTEGER,' +
      '  file_type INTEGER NOT NULL DEFAULT 0,' + // 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=开发
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  FOREIGN KEY (preset_id) REFERENCES sync_presets(id)' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: sync_tasks table created successfully');
    
    // 检查并添加 file_type 字段（用于升级旧数据库）
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN file_type INTEGER NOT NULL DEFAULT 0';
      FQuery.ExecSQL;
      LogDebug('CreateTables: file_type column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 sync_direction 字段（用于升级旧数据库）
    // 0=源→目标, 1=目标→源, 2=双向
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN sync_direction INTEGER NOT NULL DEFAULT 0';
      FQuery.ExecSQL;
      LogDebug('CreateTables: sync_direction column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 use_hash_comparison 字段
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN use_hash_comparison BOOLEAN NOT NULL DEFAULT 0';
      FQuery.ExecSQL;
      LogDebug('CreateTables: use_hash_comparison column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 hash_option 字段（0=全量, 1=抽样, 2=快速）
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN hash_option INTEGER NOT NULL DEFAULT 1';
      FQuery.ExecSQL;
      LogDebug('CreateTables: hash_option column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;

    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN auto_resume BOOLEAN';
      FQuery.ExecSQL;
      LogDebug('CreateTables: auto_resume column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    try
      FQuery.SQL.Text :=
        'UPDATE sync_tasks ' +
        'SET auto_resume = CASE WHEN sync_mode = 1 AND is_enabled = 1 THEN 1 ELSE 0 END ' +
        'WHERE auto_resume IS NULL';
      FQuery.ExecSQL;
    except
      // 升级旧库失败时保持继续启动
    end;

    LogDebug('CreateTables: Creating cloud_tasks table...');
    FQuery.SQL.Text :=
      'CREATE TABLE IF NOT EXISTS cloud_tasks (' +
      '  task_id TEXT PRIMARY KEY,' +
      '  name TEXT NOT NULL,' +
      '  local_path TEXT NOT NULL,' +
      '  remote_path TEXT,' +
      '  is_enabled BOOLEAN NOT NULL DEFAULT 1,' +
      '  payload_json TEXT NOT NULL,' +
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: cloud_tasks table created successfully');
    
    // 创建预设模板表
    LogDebug('CreateTables: Creating sync_presets table...');
    FQuery.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS sync_presets (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  name TEXT NOT NULL UNIQUE,' +
      '  description TEXT,' +
      '  filter_rules TEXT,' + // JSON格式
      '  conflict_strategy INTEGER NOT NULL DEFAULT 0,' +
      '  is_system BOOLEAN NOT NULL DEFAULT 0,' +
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: sync_presets table created successfully');
    
    // 创建同步历史表
    LogDebug('CreateTables: Creating sync_history table...');
    FQuery.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS sync_history (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  task_id INTEGER NOT NULL,' +
      '  sync_type TEXT NOT NULL,' + // 'manual' 或 'realtime'
      '  start_time DATETIME NOT NULL,' +
      '  end_time DATETIME,' +
      '  files_scanned INTEGER DEFAULT 0,' +
      '  files_copied INTEGER DEFAULT 0,' +
      '  files_updated INTEGER DEFAULT 0,' +
      '  files_deleted INTEGER DEFAULT 0,' +
      '  files_skipped INTEGER DEFAULT 0,' +
      '  bytes_transferred INTEGER DEFAULT 0,' +
      '  error_message TEXT,' +
      '  status TEXT NOT NULL DEFAULT ''running'',' + // 'running', 'success', 'error', 'cancelled'
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  FOREIGN KEY (task_id) REFERENCES sync_tasks(id) ON DELETE CASCADE' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: sync_history table created successfully');
    
    // 创建文件状态表
    LogDebug('CreateTables: Creating file_states table...');
    FQuery.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS file_states (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  task_id INTEGER NOT NULL,' +
      '  file_path TEXT NOT NULL,' + // 相对路径
      '  file_hash TEXT,' +
      '  file_size INTEGER DEFAULT 0,' +
      '  modified_time DATETIME,' +
      '  last_sync_time DATETIME,' +
      '  sync_status TEXT NOT NULL DEFAULT ''pending'',' + // 'synced', 'pending', 'conflict', 'error'
      '  exists_in_source BOOLEAN NOT NULL DEFAULT 0,' +
      '  exists_in_target BOOLEAN NOT NULL DEFAULT 0,' +
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  FOREIGN KEY (task_id) REFERENCES sync_tasks(id) ON DELETE CASCADE' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: file_states table created successfully');
    
    // NOTE: DB2 不再创建 app_settings（配置统一使用 UniBase.Config / UniBase.Settings）
    // 创建回收站记录表
    LogDebug('CreateTables: Creating recycle_items table...');
    FQuery.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS recycle_items (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  task_id INTEGER NOT NULL,' +
      '  original_path TEXT NOT NULL,' +
      '  recycle_path TEXT NOT NULL,' +
      '  deleted_at DATETIME NOT NULL,' +
      '  scheduled_purge DATETIME NOT NULL,' +
      '  file_hash TEXT,' +
      '  file_size INTEGER DEFAULT 0,' +
      '  is_purged BOOLEAN DEFAULT 0,' +
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  FOREIGN KEY (task_id) REFERENCES sync_tasks(id) ON DELETE CASCADE' +
      ')';
    FQuery.ExecSQL;
    LogDebug('CreateTables: recycle_items table created successfully');
    
    // 创建索引
    LogDebug('CreateTables: Creating indexes...');
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_name ON sync_tasks(name)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_enabled ON sync_tasks(is_enabled)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_auto_resume ON sync_tasks(auto_resume)';
    FQuery.ExecSQL;
    try
      FQuery.SQL.Text := 'DELETE FROM sync_tasks WHERE id NOT IN (' +
        'SELECT MAX(id) FROM sync_tasks GROUP BY ' +
        'lower(trim(source_path, ''\/'')), lower(trim(target_path, ''\/'')), ' +
        'sync_mode, sync_direction, file_type)';
      FQuery.ExecSQL;
      FQuery.SQL.Text := 'CREATE UNIQUE INDEX IF NOT EXISTS idx_sync_tasks_unique_local ON sync_tasks(' +
        'lower(trim(source_path, ''\/'')), lower(trim(target_path, ''\/'')), ' +
        'sync_mode, sync_direction, file_type)';
      FQuery.ExecSQL;
    except
      // 升级旧库时允许重复清理失败后继续启动，业务层仍会阻止新重复任务写入
    end;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_history_task_id ON sync_history(task_id)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_file_states_task_id ON file_states(task_id)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_file_states_path ON file_states(task_id, file_path)';
    FQuery.ExecSQL;
    // 清理可能的重复记录并添加唯一约束（修复 INSERT OR REPLACE 需要唯一索引）
    try
      FQuery.SQL.Text := 'DELETE FROM file_states WHERE id NOT IN ' +
        '(SELECT MAX(id) FROM file_states GROUP BY task_id, file_path)';
      FQuery.ExecSQL;
      FQuery.SQL.Text := 'CREATE UNIQUE INDEX IF NOT EXISTS idx_file_states_unique_path ON file_states(task_id, file_path)';
      FQuery.ExecSQL;
    except
      // 首次创建数据库时无需清理
    end;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_recycle_items_task_id ON recycle_items(task_id)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_recycle_items_purged ON recycle_items(is_purged, scheduled_purge)';
    FQuery.ExecSQL;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_cloud_tasks_enabled ON cloud_tasks(is_enabled)';
    FQuery.ExecSQL;
    LogDebug('CreateTables: Indexes created successfully');
    
    // 验证表是否创建成功
    LogDebug('CreateTables: Verifying table creation...');
    FQuery.SQL.Text := 'SELECT name FROM sqlite_master WHERE type="table" AND name="sync_tasks"';
    FQuery.Open;
    if FQuery.RecordCount > 0 then
    begin
      LogDebug('CreateTables: sync_tasks table exists');
    end
    else
    begin
      LogDebug('CreateTables: sync_tasks table NOT found');
    end;
    FQuery.Close;
    
    // 创建默认预设模板
    CreateDefaultPresets;
    LogDebug('CreateTables: Database tables creation completed');
    
  except
    on E: Exception do
    begin
      LogDebug('CreateTables: Exception: ' + E.Message);
      LogError(TFmt('Database.CreateTablesFailedFmt', [E.Message]));
    end;
  end;
end;

procedure TSyncDatabase.LogDebug(const AMessage: string);
begin
  Logger.LogDebug('Database', AMessage);
end;

procedure TSyncDatabase.LogError(const AMessage: string);
begin
  Logger.LogError('Database', AMessage);
end;

procedure TSyncDatabase.LogInfo(const AMessage: string);
begin
  Logger.LogInfo('Database', AMessage);
end;

function TSyncDatabase.CreateSyncTask(const ATask: TSyncTask): Integer;
var
  PresetParam: TFDParam;
  ValidationResult: TPathValidationResult;
begin
  Result := -1;
  FDatabaseLock.Enter;
  try
    try
      if not Assigned(FConnection) then
      begin
        LogError(T('Database.ConnectionNotInitialized'));
        Exit;
      end;
      
      if not FConnection.Connected then
      begin
        LogError(T('Database.ConnectionDisconnected'));
        Exit;
      end;
      
      ValidationResult := TPathSecurity.ValidatePath(ATask.SourcePath);
      if ValidationResult <> pvrValid then
      begin
        var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
        LogError(TFmt('Database.SourcePathValidationFailedFmt', [ValidationMsg]));
        raise Exception.Create(TFmt('Database.SourcePathUnsafeFmt', [ValidationMsg]));
      end;
      
      // WebDAV URL 跳过本地路径验证
      if not ((Copy(ATask.TargetPath, 1, 7) = 'http://') or (Copy(ATask.TargetPath, 1, 8) = 'https://')) then
      begin
        ValidationResult := TPathSecurity.ValidatePath(ATask.TargetPath);
        if ValidationResult <> pvrValid then
        begin
          var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
          LogError(TFmt('Database.TargetPathValidationFailedFmt', [ValidationMsg]));
          raise Exception.Create(TFmt('Database.TargetPathUnsafeFmt', [ValidationMsg]));
        end;
      end;
      
      LogDebug('CreateSyncTask: Preparing SQL statement');
      FQuery.Params.Clear;
      if ATask.PresetID > 0 then
        FQuery.SQL.Text :=
          'INSERT INTO sync_tasks (name, source_path, target_path, sync_mode, sync_direction, ' +
          'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, file_type, use_hash_comparison, hash_option) ' +
          'VALUES (:name, :source_path, :target_path, :sync_mode, :sync_direction, ' +
          ':conflict_strategy, :is_enabled, :auto_resume, :filter_rules, :preset_id, :file_type, :use_hash_comparison, :hash_option)'
      else
        FQuery.SQL.Text :=
          'INSERT INTO sync_tasks (name, source_path, target_path, sync_mode, sync_direction, ' +
          'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, file_type, use_hash_comparison, hash_option) ' +
          'VALUES (:name, :source_path, :target_path, :sync_mode, :sync_direction, ' +
          ':conflict_strategy, :is_enabled, :auto_resume, :filter_rules, NULL, :file_type, :use_hash_comparison, :hash_option)';
      
      LogDebug('CreateSyncTask: Setting parameters for task: ' + ATask.Name);
      FQuery.ParamByName('name').AsString := ATask.Name;
      FQuery.ParamByName('source_path').AsString := ATask.SourcePath;
      FQuery.ParamByName('target_path').AsString := ATask.TargetPath;
      FQuery.ParamByName('sync_mode').AsInteger := Integer(ATask.SyncMode);
      FQuery.ParamByName('sync_direction').AsInteger := Integer(ATask.SyncDirection);
      FQuery.ParamByName('conflict_strategy').AsInteger := Integer(ATask.ConflictStrategy);
      FQuery.ParamByName('is_enabled').AsBoolean := ATask.IsEnabled;
      FQuery.ParamByName('auto_resume').AsBoolean := ATask.AutoResume;
      FQuery.ParamByName('filter_rules').AsString := ATask.FilterRules;
      if ATask.PresetID > 0 then
      begin
        PresetParam := FQuery.ParamByName('preset_id');
        PresetParam.ParamType := ptInput;
        PresetParam.DataType := ftInteger;
        PresetParam.AsInteger := ATask.PresetID;
      end;
      FQuery.ParamByName('file_type').AsInteger := Integer(ATask.FileType);
      FQuery.ParamByName('use_hash_comparison').AsBoolean := ATask.UseHashComparison;
      FQuery.ParamByName('hash_option').AsInteger := ATask.HashOption;
      
      LogDebug('CreateSyncTask: Executing SQL');
      FQuery.ExecSQL;
      
      LogDebug('CreateSyncTask: Getting generated ID');
      Result := FConnection.GetLastAutoGenValue('sync_tasks');
      LogDebug('CreateSyncTask: Generated ID: ' + IntToStr(Result));
    except
      on E: Exception do
      begin
        LogError(TFmt('Database.CreateSyncTaskFailedFmt', [E.Message]));
        LogDebug('CreateSyncTask: Exception: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.UpdateSyncTask(const ATask: TSyncTask): Boolean;
var
  ValidationResult: TPathValidationResult;
begin
  FDatabaseLock.Enter;
  try
    try
      ValidationResult := TPathSecurity.ValidatePath(ATask.SourcePath);
      if ValidationResult <> pvrValid then
      begin
        var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
        LogError(TFmt('Database.SourcePathValidationFailedFmt', [ValidationMsg]));
        raise Exception.Create(TFmt('Database.SourcePathUnsafeFmt', [ValidationMsg]));
      end;
      
      // WebDAV URL 跳过本地路径验证
      if not ((Copy(ATask.TargetPath, 1, 7) = 'http://') or (Copy(ATask.TargetPath, 1, 8) = 'https://')) then
      begin
        ValidationResult := TPathSecurity.ValidatePath(ATask.TargetPath);
        if ValidationResult <> pvrValid then
        begin
          var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
          LogError(TFmt('Database.TargetPathValidationFailedFmt', [ValidationMsg]));
          raise Exception.Create(TFmt('Database.TargetPathUnsafeFmt', [ValidationMsg]));
        end;
      end;
      
      // 重建 SQL，避免在无预设时绑定 NULL 参数
      FQuery.Params.Clear;
    if ATask.PresetID > 0 then
      FQuery.SQL.Text :=
        'UPDATE sync_tasks SET name = :name, source_path = :source_path, ' +
        'target_path = :target_path, sync_mode = :sync_mode, sync_direction = :sync_direction, ' +
        'conflict_strategy = :conflict_strategy, is_enabled = :is_enabled, auto_resume = :auto_resume, ' +
        'filter_rules = :filter_rules, preset_id = :preset_id, ' +
        'file_type = :file_type, use_hash_comparison = :use_hash_comparison, ' +
        'hash_option = :hash_option, updated_at = CURRENT_TIMESTAMP WHERE id = :id'
    else
      FQuery.SQL.Text :=
        'UPDATE sync_tasks SET name = :name, source_path = :source_path, ' +
        'target_path = :target_path, sync_mode = :sync_mode, sync_direction = :sync_direction, ' +
        'conflict_strategy = :conflict_strategy, is_enabled = :is_enabled, auto_resume = :auto_resume, ' +
        'filter_rules = :filter_rules, preset_id = NULL, ' +
        'file_type = :file_type, use_hash_comparison = :use_hash_comparison, ' +
        'hash_option = :hash_option, updated_at = CURRENT_TIMESTAMP WHERE id = :id';

    // 绑定公共参数
    FQuery.ParamByName('id').AsInteger := ATask.TaskID;
    FQuery.ParamByName('name').AsString := ATask.Name;
    FQuery.ParamByName('source_path').AsString := ATask.SourcePath;
    FQuery.ParamByName('target_path').AsString := ATask.TargetPath;
    FQuery.ParamByName('sync_mode').AsInteger := Integer(ATask.SyncMode);
    FQuery.ParamByName('sync_direction').AsInteger := Integer(ATask.SyncDirection);
    FQuery.ParamByName('conflict_strategy').AsInteger := Integer(ATask.ConflictStrategy);
    FQuery.ParamByName('is_enabled').AsBoolean := ATask.IsEnabled;
    FQuery.ParamByName('auto_resume').AsBoolean := ATask.AutoResume;
    FQuery.ParamByName('filter_rules').AsString := ATask.FilterRules;
    if ATask.PresetID > 0 then
      FQuery.ParamByName('preset_id').AsInteger := ATask.PresetID;
    FQuery.ParamByName('file_type').AsInteger := Integer(ATask.FileType);
    FQuery.ParamByName('use_hash_comparison').AsBoolean := ATask.UseHashComparison;
    FQuery.ParamByName('hash_option').AsInteger := ATask.HashOption;

      FQuery.ExecSQL;
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TFmt('Database.UpdateSyncTaskFailedFmt', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.DeleteSyncTask(const ATaskID: Integer): Boolean;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      if not Assigned(FConnection) then
    begin
      LogError(T('Database.DeleteTaskFailedNoConnection'));
      Exit;
    end;
    
    if not FConnection.Connected then
    begin
      LogError(T('Database.DeleteTaskFailedDisconnected'));
      Exit;
    end;
    
    LogDebug('DeleteSyncTask: Deleting task ID: ' + IntToStr(ATaskID));
    
    FQuery.SQL.Text := 'DELETE FROM sync_tasks WHERE id = :id';
    FQuery.ParamByName('id').AsInteger := ATaskID;
    
    LogDebug('DeleteSyncTask: Executing DELETE SQL');
    FQuery.ExecSQL;
    
      LogDebug('DeleteSyncTask: Task deleted successfully, ID: ' + IntToStr(ATaskID));
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TFmt('Database.DeleteSyncTaskFailedFmt', [E.Message]));
        LogDebug('DeleteSyncTask: Exception: ' + E.Message);
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetSyncTask(const ATaskID: Integer): TSyncTask;
begin
  Result.TaskID := -1;
  Result.FileType := fcCustom;
  Result.SyncDirection := sdSourceToTarget;
  Result.UseHashComparison := False;
  Result.HashOption := 1;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text := 
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, created_at, updated_at FROM sync_tasks WHERE id = :id';
      
      FQuery.ParamByName('id').AsInteger := ATaskID;
      FQuery.Open;
      
      if not FQuery.Eof then
      begin
        Result.TaskID := FQuery.FieldByName('id').AsInteger;
        Result.Name := FQuery.FieldByName('name').AsString;
        Result.SourcePath := FQuery.FieldByName('source_path').AsString;
        Result.TargetPath := FQuery.FieldByName('target_path').AsString;
        Result.SyncMode := TSyncMode(FQuery.FieldByName('sync_mode').AsInteger);
        Result.SyncDirection := TSyncDirection(FQuery.FieldByName('sync_direction').AsInteger);
        Result.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
        Result.IsEnabled := FQuery.FieldByName('is_enabled').AsBoolean;
        if not FQuery.FieldByName('auto_resume').IsNull then
          Result.AutoResume := FQuery.FieldByName('auto_resume').AsBoolean
        else
          Result.AutoResume := False;
        Result.FilterRules := FQuery.FieldByName('filter_rules').AsString;
        Result.PresetID := FQuery.FieldByName('preset_id').AsInteger;
        Result.FileType := TFileCategory(FQuery.FieldByName('file_type').AsInteger);
        if not FQuery.FieldByName('use_hash_comparison').IsNull then
          Result.UseHashComparison := FQuery.FieldByName('use_hash_comparison').AsBoolean;
        if not FQuery.FieldByName('hash_option').IsNull then
          Result.HashOption := FQuery.FieldByName('hash_option').AsInteger;
        Result.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
        Result.UpdatedAt := FQuery.FieldByName('updated_at').AsDateTime;
      end;
      
      FQuery.Close;
    except
      on E: Exception do
        LogError(TFmt('Database.GetSyncTaskFailedFmt', [E.Message]));
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetAllSyncTasks: TArray<TSyncTask>;
var
  List: TList<TSyncTask>;
  Task: TSyncTask;
begin
  List := TList<TSyncTask>.Create;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text := 
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, created_at, updated_at FROM sync_tasks ORDER BY name';
      
      FQuery.Open;
      while not FQuery.Eof do
      begin
        Task.TaskID := FQuery.FieldByName('id').AsInteger;
        Task.Name := FQuery.FieldByName('name').AsString;
        Task.SourcePath := FQuery.FieldByName('source_path').AsString;
        Task.TargetPath := FQuery.FieldByName('target_path').AsString;
        Task.SyncMode := TSyncMode(FQuery.FieldByName('sync_mode').AsInteger);
        Task.SyncDirection := TSyncDirection(FQuery.FieldByName('sync_direction').AsInteger);
        Task.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
        Task.IsEnabled := FQuery.FieldByName('is_enabled').AsBoolean;
        if not FQuery.FieldByName('auto_resume').IsNull then
          Task.AutoResume := FQuery.FieldByName('auto_resume').AsBoolean
        else
          Task.AutoResume := False;
        Task.FilterRules := FQuery.FieldByName('filter_rules').AsString;
        Task.PresetID := FQuery.FieldByName('preset_id').AsInteger;
        Task.FileType := TFileCategory(FQuery.FieldByName('file_type').AsInteger);
        if not FQuery.FieldByName('use_hash_comparison').IsNull then
          Task.UseHashComparison := FQuery.FieldByName('use_hash_comparison').AsBoolean
        else
          Task.UseHashComparison := False;
        if not FQuery.FieldByName('hash_option').IsNull then
          Task.HashOption := FQuery.FieldByName('hash_option').AsInteger
        else
          Task.HashOption := 1;
        Task.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
        Task.UpdatedAt := FQuery.FieldByName('updated_at').AsDateTime;
        
        List.Add(Task);
        FQuery.Next;
      end;
      FQuery.Close;
      
      Result := List.ToArray;
    except
      on E: Exception do
        LogError(TFmt('Database.GetAllSyncTasksFailedFmt', [E.Message]));
    end;
  finally
    FDatabaseLock.Leave;
    List.Free;
  end;
end;

function TSyncDatabase.GetEnabledSyncTasks: TArray<TSyncTask>;
var
  List: TList<TSyncTask>;
  Task: TSyncTask;
begin
  List := TList<TSyncTask>.Create;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text := 
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, created_at, updated_at FROM sync_tasks WHERE is_enabled = 1 ORDER BY name';
      
      FQuery.Open;
      while not FQuery.Eof do
      begin
        Task.TaskID := FQuery.FieldByName('id').AsInteger;
        Task.Name := FQuery.FieldByName('name').AsString;
        Task.SourcePath := FQuery.FieldByName('source_path').AsString;
        Task.TargetPath := FQuery.FieldByName('target_path').AsString;
        Task.SyncMode := TSyncMode(FQuery.FieldByName('sync_mode').AsInteger);
        Task.SyncDirection := TSyncDirection(FQuery.FieldByName('sync_direction').AsInteger);
        Task.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
        Task.IsEnabled := FQuery.FieldByName('is_enabled').AsBoolean;
        if not FQuery.FieldByName('auto_resume').IsNull then
          Task.AutoResume := FQuery.FieldByName('auto_resume').AsBoolean
        else
          Task.AutoResume := False;
        Task.FilterRules := FQuery.FieldByName('filter_rules').AsString;
        Task.PresetID := FQuery.FieldByName('preset_id').AsInteger;
        Task.FileType := TFileCategory(FQuery.FieldByName('file_type').AsInteger);
        if not FQuery.FieldByName('use_hash_comparison').IsNull then
          Task.UseHashComparison := FQuery.FieldByName('use_hash_comparison').AsBoolean
        else
          Task.UseHashComparison := False;
        if not FQuery.FieldByName('hash_option').IsNull then
          Task.HashOption := FQuery.FieldByName('hash_option').AsInteger
        else
          Task.HashOption := 1;
        Task.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
        Task.UpdatedAt := FQuery.FieldByName('updated_at').AsDateTime;
        
        List.Add(Task);
        FQuery.Next;
      end;
      FQuery.Close;
      
      Result := List.ToArray;
    except
      on E: Exception do
        LogError(TFmt('Database.GetEnabledSyncTasksFailedFmt', [E.Message]));
    end;
  finally
    FDatabaseLock.Leave;
    List.Free;
  end;
end;

function TSyncDatabase.UpdateSyncTaskAutoResume(const ATaskID: Integer;
  AAutoResume: Boolean): Boolean;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text :=
        'UPDATE sync_tasks SET auto_resume = :auto_resume, updated_at = CURRENT_TIMESTAMP WHERE id = :id';
      FQuery.ParamByName('id').AsInteger := ATaskID;
      FQuery.ParamByName('auto_resume').AsBoolean := AAutoResume;
      FQuery.ExecSQL;
      Result := True;
    except
      on E: Exception do
      begin
        LogError('UpdateSyncTaskAutoResume failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.UpsertCloudTask(const ATask: TCloudTaskRecord): Boolean;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text :=
        'INSERT INTO cloud_tasks (task_id, name, local_path, remote_path, is_enabled, payload_json, updated_at) ' +
        'VALUES (:task_id, :name, :local_path, :remote_path, :is_enabled, :payload_json, CURRENT_TIMESTAMP) ' +
        'ON CONFLICT(task_id) DO UPDATE SET ' +
        'name = excluded.name, ' +
        'local_path = excluded.local_path, ' +
        'remote_path = excluded.remote_path, ' +
        'is_enabled = excluded.is_enabled, ' +
        'payload_json = excluded.payload_json, ' +
        'updated_at = CURRENT_TIMESTAMP';
      FQuery.ParamByName('task_id').AsString := ATask.TaskID;
      FQuery.ParamByName('name').AsString := ATask.Name;
      FQuery.ParamByName('local_path').AsString := ATask.LocalPath;
      FQuery.ParamByName('remote_path').AsString := ATask.RemotePath;
      FQuery.ParamByName('is_enabled').AsBoolean := ATask.IsEnabled;
      FQuery.ParamByName('payload_json').AsString := ATask.PayloadJSON;
      FQuery.ExecSQL;
      Result := True;
    except
      on E: Exception do
      begin
        LogError('UpsertCloudTask failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.DeleteCloudTask(const ATaskID: string): Boolean;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text := 'DELETE FROM cloud_tasks WHERE task_id = :task_id';
      FQuery.ParamByName('task_id').AsString := ATaskID;
      FQuery.ExecSQL;
      Result := True;
    except
      on E: Exception do
      begin
        LogError('DeleteCloudTask failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetAllCloudTasks: TArray<TCloudTaskRecord>;
var
  List: TList<TCloudTaskRecord>;
  Task: TCloudTaskRecord;
begin
  List := TList<TCloudTaskRecord>.Create;
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text :=
        'SELECT task_id, name, local_path, remote_path, is_enabled, payload_json, created_at, updated_at ' +
        'FROM cloud_tasks ORDER BY name';
      FQuery.Open;
      while not FQuery.Eof do
      begin
        Task.TaskID := FQuery.FieldByName('task_id').AsString;
        Task.Name := FQuery.FieldByName('name').AsString;
        Task.LocalPath := FQuery.FieldByName('local_path').AsString;
        Task.RemotePath := FQuery.FieldByName('remote_path').AsString;
        Task.IsEnabled := FQuery.FieldByName('is_enabled').AsBoolean;
        Task.PayloadJSON := FQuery.FieldByName('payload_json').AsString;
        Task.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
        Task.UpdatedAt := FQuery.FieldByName('updated_at').AsDateTime;
        List.Add(Task);
        FQuery.Next;
      end;
      FQuery.Close;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError('GetAllCloudTasks failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    List.Free;
  end;
end;

// 预设模板相关方法实现
function TSyncDatabase.CreatePreset(const APreset: TSyncPreset): Integer;
begin
  try
    FQuery.SQL.Text := 
      'INSERT INTO sync_presets (name, description, filter_rules, ' +
      'conflict_strategy, is_system) ' +
      'VALUES (:name, :description, :filter_rules, :conflict_strategy, :is_system)';
    
    FQuery.ParamByName('name').AsString := APreset.Name;
    FQuery.ParamByName('description').AsString := APreset.Description;
    FQuery.ParamByName('filter_rules').AsString := APreset.FilterRules;
    FQuery.ParamByName('conflict_strategy').AsInteger := Integer(APreset.ConflictStrategy);
    FQuery.ParamByName('is_system').AsBoolean := APreset.IsSystem;
    
    FQuery.ExecSQL;
    Result := FConnection.GetLastAutoGenValue('sync_presets');
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.CreatePresetFailedFmt', [E.Message]));
      Result := -1;
    end;
  end;
end;

function TSyncDatabase.UpdatePreset(const APreset: TSyncPreset): Boolean;
begin
  try
    FQuery.SQL.Text := 
      'UPDATE sync_presets SET name = :name, description = :description, ' +
      'filter_rules = :filter_rules, conflict_strategy = :conflict_strategy ' +
      'WHERE id = :id';
    
    FQuery.ParamByName('id').AsInteger := APreset.ID;
    FQuery.ParamByName('name').AsString := APreset.Name;
    FQuery.ParamByName('description').AsString := APreset.Description;
    FQuery.ParamByName('filter_rules').AsString := APreset.FilterRules;
    FQuery.ParamByName('conflict_strategy').AsInteger := Integer(APreset.ConflictStrategy);
    
    FQuery.ExecSQL;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.UpdatePresetFailedFmt', [E.Message]));
      Result := False;
    end;
  end;
end;

function TSyncDatabase.DeletePreset(const APresetID: Integer): Boolean;
begin
  try
    FQuery.SQL.Text := 'DELETE FROM sync_presets WHERE id = :id AND is_system = 0';
    FQuery.ParamByName('id').AsInteger := APresetID;
    FQuery.ExecSQL;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.DeletePresetFailedFmt', [E.Message]));
      Result := False;
    end;
  end;
end;

function TSyncDatabase.GetPreset(const APresetID: Integer): TSyncPreset;
begin
  Result.ID := -1;
  try
    FQuery.SQL.Text := 
      'SELECT id, name, description, filter_rules, conflict_strategy, ' +
      'is_system, created_at FROM sync_presets WHERE id = :id';
    
    FQuery.ParamByName('id').AsInteger := APresetID;
    FQuery.Open;
    
    if not FQuery.Eof then
    begin
      Result.ID := FQuery.FieldByName('id').AsInteger;
      Result.Name := FQuery.FieldByName('name').AsString;
      Result.Description := FQuery.FieldByName('description').AsString;
      Result.FilterRules := FQuery.FieldByName('filter_rules').AsString;
      Result.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
      Result.IsSystem := FQuery.FieldByName('is_system').AsBoolean;
      Result.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
    end;
    
    FQuery.Close;
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.GetPresetFailedFmt', [E.Message]));
    end;
  end;
end;

function TSyncDatabase.GetAllPresets: TArray<TSyncPreset>;
var
  List: TList<TSyncPreset>;
begin
  List := TList<TSyncPreset>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, name, description, filter_rules, conflict_strategy, ' +
      'is_system, created_at FROM sync_presets ORDER BY is_system DESC, name';
    
    FQuery.Open;
    while not FQuery.Eof do
    begin
      var Preset: TSyncPreset;
      Preset.ID := FQuery.FieldByName('id').AsInteger;
      Preset.Name := FQuery.FieldByName('name').AsString;
      Preset.Description := FQuery.FieldByName('description').AsString;
      Preset.FilterRules := FQuery.FieldByName('filter_rules').AsString;
      Preset.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
      Preset.IsSystem := FQuery.FieldByName('is_system').AsBoolean;
      Preset.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
      
      List.Add(Preset);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncDatabase.GetSystemPresets: TArray<TSyncPreset>;
var
  List: TList<TSyncPreset>;
begin
  List := TList<TSyncPreset>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, name, description, filter_rules, conflict_strategy, ' +
      'is_system, created_at FROM sync_presets WHERE is_system = 1 ORDER BY name';
    
    FQuery.Open;
    while not FQuery.Eof do
    begin
      var Preset: TSyncPreset;
      Preset.ID := FQuery.FieldByName('id').AsInteger;
      Preset.Name := FQuery.FieldByName('name').AsString;
      Preset.Description := FQuery.FieldByName('description').AsString;
      Preset.FilterRules := FQuery.FieldByName('filter_rules').AsString;
      Preset.ConflictStrategy := TConflictStrategy(FQuery.FieldByName('conflict_strategy').AsInteger);
      Preset.IsSystem := FQuery.FieldByName('is_system').AsBoolean;
      Preset.CreatedAt := FQuery.FieldByName('created_at').AsDateTime;
      
      List.Add(Preset);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

// 同步历史相关方法实现
function TSyncDatabase.CreateSyncHistory(const AHistory: TSyncHistory): Integer;
begin
  try
    FQuery.SQL.Text := 
      'INSERT INTO sync_history (task_id, sync_type, start_time, end_time, ' +
      'files_scanned, files_copied, files_updated, files_deleted, ' +
      'files_skipped, bytes_transferred, error_message, status) ' +
      'VALUES (:task_id, :sync_type, :start_time, :end_time, ' +
      ':files_scanned, :files_copied, :files_updated, :files_deleted, ' +
      ':files_skipped, :bytes_transferred, :error_message, :status)';
    
    FQuery.ParamByName('task_id').AsInteger := AHistory.TaskID;
    FQuery.ParamByName('sync_type').AsString := AHistory.SyncType;
    FQuery.ParamByName('start_time').AsDateTime := AHistory.StartTime;
    FQuery.ParamByName('end_time').AsDateTime := AHistory.EndTime;
    FQuery.ParamByName('files_scanned').AsInteger := AHistory.FilesScanned;
    FQuery.ParamByName('files_copied').AsInteger := AHistory.FilesCopied;
    FQuery.ParamByName('files_updated').AsInteger := AHistory.FilesUpdated;
    FQuery.ParamByName('files_deleted').AsInteger := AHistory.FilesDeleted;
    FQuery.ParamByName('files_skipped').AsInteger := AHistory.FilesSkipped;
    FQuery.ParamByName('bytes_transferred').AsLargeInt := AHistory.BytesTransferred;
    FQuery.ParamByName('error_message').AsString := AHistory.ErrorMessage;
    FQuery.ParamByName('status').AsString := AHistory.Status;
    
    FQuery.ExecSQL;
    Result := FConnection.GetLastAutoGenValue('sync_history');
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.CreateSyncHistoryFailedFmt', [E.Message]));
      Result := -1;
    end;
  end;
end;

function TSyncDatabase.GetSyncHistory(const ATaskID: Integer; const ALimit: Integer = 100): TArray<TSyncHistory>;
var
  List: TList<TSyncHistory>;
begin
  List := TList<TSyncHistory>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, task_id, sync_type, start_time, end_time, ' +
      'files_scanned, files_copied, files_updated, files_deleted, ' +
      'files_skipped, bytes_transferred, error_message, status ' +
      'FROM sync_history WHERE task_id = :task_id ' +
      'ORDER BY start_time DESC LIMIT :limit';
    
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.ParamByName('limit').AsInteger := ALimit;
    FQuery.Open;
    
    while not FQuery.Eof do
    begin
      var History: TSyncHistory;
      History.ID := FQuery.FieldByName('id').AsInteger;
      History.TaskID := FQuery.FieldByName('task_id').AsInteger;
      History.SyncType := FQuery.FieldByName('sync_type').AsString;
      History.StartTime := FQuery.FieldByName('start_time').AsDateTime;
      History.EndTime := FQuery.FieldByName('end_time').AsDateTime;
      History.FilesScanned := FQuery.FieldByName('files_scanned').AsInteger;
      History.FilesCopied := FQuery.FieldByName('files_copied').AsInteger;
      History.FilesUpdated := FQuery.FieldByName('files_updated').AsInteger;
      History.FilesDeleted := FQuery.FieldByName('files_deleted').AsInteger;
      History.FilesSkipped := FQuery.FieldByName('files_skipped').AsInteger;
      History.BytesTransferred := FQuery.FieldByName('bytes_transferred').AsLargeInt;
      History.ErrorMessage := FQuery.FieldByName('error_message').AsString;
      History.Status := FQuery.FieldByName('status').AsString;
      
      List.Add(History);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncDatabase.DeleteSyncHistory(const ATaskID: Integer): Boolean;
begin
  try
    FQuery.SQL.Text := 'DELETE FROM sync_history WHERE task_id = :task_id';
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.ExecSQL;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.DeleteSyncHistoryFailedFmt', [E.Message]));
      Result := False;
    end;
  end;
end;

// 文件状态相关方法实现
function TSyncDatabase.UpdateFileState(const AFileState: TFileState): Boolean;
begin
  FDatabaseLock.Enter;
  try
    try
      FQuery.SQL.Text := 
        'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, ' +
        'file_size, modified_time, last_sync_time, sync_status, ' +
        'exists_in_source, exists_in_target) ' +
        'VALUES (:task_id, :file_path, :file_hash, :file_size, ' +
        ':modified_time, :last_sync_time, :sync_status, ' +
        ':exists_in_source, :exists_in_target)';
      
      FQuery.ParamByName('task_id').AsInteger := AFileState.TaskID;
      FQuery.ParamByName('file_path').AsString := AFileState.FilePath;
      FQuery.ParamByName('file_hash').AsString := AFileState.FileHash;
      FQuery.ParamByName('file_size').AsLargeInt := AFileState.FileSize;
      FQuery.ParamByName('modified_time').AsDateTime := AFileState.ModifiedTime;
      FQuery.ParamByName('last_sync_time').AsDateTime := AFileState.LastSyncTime;
      FQuery.ParamByName('sync_status').AsString := AFileState.SyncStatus;
      FQuery.ParamByName('exists_in_source').AsBoolean := AFileState.ExistsInSource;
      FQuery.ParamByName('exists_in_target').AsBoolean := AFileState.ExistsInTarget;
      
      FQuery.ExecSQL;
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TFmt('Database.UpdateFileStateFailedFmt', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetFileStates(const ATaskID: Integer): TArray<TFileState>;
var
  List: TList<TFileState>;
begin
  List := TList<TFileState>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, task_id, file_path, file_hash, file_size, ' +
      'modified_time, last_sync_time, sync_status, ' +
      'exists_in_source, exists_in_target ' +
      'FROM file_states WHERE task_id = :task_id ORDER BY file_path';
    
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.Open;
    
    while not FQuery.Eof do
    begin
      var FileState: TFileState;
      FileState.ID := FQuery.FieldByName('id').AsInteger;
      FileState.TaskID := FQuery.FieldByName('task_id').AsInteger;
      FileState.FilePath := FQuery.FieldByName('file_path').AsString;
      FileState.FileHash := FQuery.FieldByName('file_hash').AsString;
      FileState.FileSize := FQuery.FieldByName('file_size').AsLargeInt;
      FileState.ModifiedTime := FQuery.FieldByName('modified_time').AsDateTime;
      FileState.LastSyncTime := FQuery.FieldByName('last_sync_time').AsDateTime;
      FileState.SyncStatus := FQuery.FieldByName('sync_status').AsString;
      FileState.ExistsInSource := FQuery.FieldByName('exists_in_source').AsBoolean;
      FileState.ExistsInTarget := FQuery.FieldByName('exists_in_target').AsBoolean;
      
      List.Add(FileState);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncDatabase.DeleteFileStates(const ATaskID: Integer): Boolean;
begin
  try
    FQuery.SQL.Text := 'DELETE FROM file_states WHERE task_id = :task_id';
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.ExecSQL;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(TFmt('Database.DeleteFileStatesFailedFmt', [E.Message]));
      Result := False;
    end;
  end;
end;

function TSyncDatabase.GetPendingFiles(const ATaskID: Integer): TArray<TFileState>;
var
  List: TList<TFileState>;
begin
  List := TList<TFileState>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, task_id, file_path, file_hash, file_size, ' +
      'modified_time, last_sync_time, sync_status, ' +
      'exists_in_source, exists_in_target ' +
      'FROM file_states WHERE task_id = :task_id AND sync_status = ''pending'' ' +
      'ORDER BY file_path';
    
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.Open;
    
    while not FQuery.Eof do
    begin
      var FileState: TFileState;
      FileState.ID := FQuery.FieldByName('id').AsInteger;
      FileState.TaskID := FQuery.FieldByName('task_id').AsInteger;
      FileState.FilePath := FQuery.FieldByName('file_path').AsString;
      FileState.FileHash := FQuery.FieldByName('file_hash').AsString;
      FileState.FileSize := FQuery.FieldByName('file_size').AsLargeInt;
      FileState.ModifiedTime := FQuery.FieldByName('modified_time').AsDateTime;
      FileState.LastSyncTime := FQuery.FieldByName('last_sync_time').AsDateTime;
      FileState.SyncStatus := FQuery.FieldByName('sync_status').AsString;
      FileState.ExistsInSource := FQuery.FieldByName('exists_in_source').AsBoolean;
      FileState.ExistsInTarget := FQuery.FieldByName('exists_in_target').AsBoolean;
      
      List.Add(FileState);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncDatabase.GetConflictFiles(const ATaskID: Integer): TArray<TFileState>;
var
  List: TList<TFileState>;
begin
  List := TList<TFileState>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, task_id, file_path, file_hash, file_size, ' +
      'modified_time, last_sync_time, sync_status, ' +
      'exists_in_source, exists_in_target ' +
      'FROM file_states WHERE task_id = :task_id AND sync_status = ''conflict'' ' +
      'ORDER BY file_path';
    
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.Open;
    
    while not FQuery.Eof do
    begin
      var FileState: TFileState;
      FileState.ID := FQuery.FieldByName('id').AsInteger;
      FileState.TaskID := FQuery.FieldByName('task_id').AsInteger;
      FileState.FilePath := FQuery.FieldByName('file_path').AsString;
      FileState.FileHash := FQuery.FieldByName('file_hash').AsString;
      FileState.FileSize := FQuery.FieldByName('file_size').AsLargeInt;
      FileState.ModifiedTime := FQuery.FieldByName('modified_time').AsDateTime;
      FileState.LastSyncTime := FQuery.FieldByName('last_sync_time').AsDateTime;
      FileState.SyncStatus := FQuery.FieldByName('sync_status').AsString;
      FileState.ExistsInSource := FQuery.FieldByName('exists_in_source').AsBoolean;
      FileState.ExistsInTarget := FQuery.FieldByName('exists_in_target').AsBoolean;
      
      List.Add(FileState);
      FQuery.Next;
    end;
    FQuery.Close;
    
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TSyncDatabase.BatchUpdateFileStates(const AStates: TArray<TFileState>): Boolean;
var
  I: Integer;
  Q: TFDQuery;
  ErrorMsg: string;
begin
  Result := False;
  if Length(AStates) = 0 then Exit(True);
  
  FDatabaseLock.Enter;
  try
    Q := TFDQuery.Create(nil);
    try
      Q.Connection := FConnection;
      FConnection.StartTransaction;
      try
        Q.SQL.Text :=
          'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, ' +
          'file_size, modified_time, last_sync_time, sync_status, ' +
          'exists_in_source, exists_in_target, updated_at) ' +
          'VALUES (:task_id, :file_path, :file_hash, :file_size, ' +
          ':modified_time, :last_sync_time, :sync_status, ' +
          ':exists_in_source, :exists_in_target, CURRENT_TIMESTAMP)';
        Q.Prepare;
        
        for I := 0 to High(AStates) do
        begin
          Q.ParamByName('task_id').AsInteger := AStates[I].TaskID;
          Q.ParamByName('file_path').AsString := AStates[I].FilePath;
          Q.ParamByName('file_hash').AsString := AStates[I].FileHash;
          Q.ParamByName('file_size').AsLargeInt := AStates[I].FileSize;
          Q.ParamByName('modified_time').AsDateTime := AStates[I].ModifiedTime;
          Q.ParamByName('last_sync_time').AsDateTime := AStates[I].LastSyncTime;
          Q.ParamByName('sync_status').AsString := AStates[I].SyncStatus;
          Q.ParamByName('exists_in_source').AsBoolean := AStates[I].ExistsInSource;
          Q.ParamByName('exists_in_target').AsBoolean := AStates[I].ExistsInTarget;
          Q.ExecSQL;
        end;
        
        FConnection.Commit;
        Result := True;
        LogInfo(Format('BatchUpdateFileStates: Updated %d records', [Length(AStates)]));
      except
        on E: Exception do
        begin
          ErrorMsg := E.Message;
          if FConnection.InTransaction then
            FConnection.Rollback;
          LogError('BatchUpdateFileStates failed: ' + ErrorMsg);
          raise EDatabaseException.Create('BatchUpdateFileStates failed: ' + ErrorMsg);
        end;
      end;
    finally
      Q.Free;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetFileStateMap(const ATaskID: Integer): TDictionary<string, TFileState>;
var
  FileState: TFileState;
begin
  Result := TDictionary<string, TFileState>.Create;
  try
    FQuery.SQL.Text := 
      'SELECT id, task_id, file_path, file_hash, file_size, ' +
      'modified_time, last_sync_time, sync_status, ' +
      'exists_in_source, exists_in_target ' +
      'FROM file_states WHERE task_id = :task_id';
    
    FQuery.ParamByName('task_id').AsInteger := ATaskID;
    FQuery.Open;
    
    while not FQuery.Eof do
    begin
      FileState.ID := FQuery.FieldByName('id').AsInteger;
      FileState.TaskID := FQuery.FieldByName('task_id').AsInteger;
      FileState.FilePath := FQuery.FieldByName('file_path').AsString;
      FileState.FileHash := FQuery.FieldByName('file_hash').AsString;
      FileState.FileSize := FQuery.FieldByName('file_size').AsLargeInt;
      FileState.ModifiedTime := FQuery.FieldByName('modified_time').AsDateTime;
      FileState.LastSyncTime := FQuery.FieldByName('last_sync_time').AsDateTime;
      FileState.SyncStatus := FQuery.FieldByName('sync_status').AsString;
      FileState.ExistsInSource := FQuery.FieldByName('exists_in_source').AsBoolean;
      FileState.ExistsInTarget := FQuery.FieldByName('exists_in_target').AsBoolean;
      
      Result.AddOrSetValue(FileState.FilePath.ToLower, FileState);
      FQuery.Next;
    end;
    FQuery.Close;
  except
    on E: Exception do
    begin
      LogError('GetFileStateMap failed: ' + E.Message);
      FreeAndNil(Result);
      Result := TDictionary<string, TFileState>.Create;
    end;
  end;
end;

class function TSyncDatabase.GetProjectDatabasePath: string;
begin
  // 根据程序身份选择不同的数据库
  // syncLocal.exe 使用 syncLocal.db
  // MoveC.exe 使用 MoveC.db
  Result := TDatabaseConfig.GetDatabasePath;
end;

procedure TSyncDatabase.CreateDefaultPresets;
var
  Preset: TSyncPreset;
begin
  try
    LogDebug('CreateDefaultPresets: Creating default presets...');
    
    // 检查是否已有预设
    FQuery.SQL.Text := 'SELECT COUNT(*) FROM sync_presets WHERE is_system = 1';
    FQuery.Open;
    if FQuery.Fields[0].AsInteger > 0 then
    begin
      LogDebug('CreateDefaultPresets: System presets already exist');
      FQuery.Close;
      Exit;
    end;
    FQuery.Close;
    
    // 创建基础同步预设
    Preset.Name := T('Presets.BasicSyncName');
    Preset.Description := T('Presets.BasicSyncDesc');
    Preset.FilterRules := '{"include":["*"],"exclude":[]}';
    Preset.ConflictStrategy := csSourcePriority;
    Preset.IsSystem := True;
    
    if CreatePreset(Preset) > 0 then
    begin
      LogDebug('CreateDefaultPresets: Created basic sync preset');
    end;
    
    // 创建图片同步预设
    Preset.Name := T('Presets.ImageSyncName');
    Preset.Description := T('Presets.ImageSyncDesc');
    Preset.FilterRules := '{"include":["*.jpg","*.jpeg","*.png","*.gif","*.bmp","*.tiff"],"exclude":[]}';
    Preset.ConflictStrategy := csNewerPriority;
    Preset.IsSystem := True;
    
    if CreatePreset(Preset) > 0 then
    begin
      LogDebug('CreateDefaultPresets: Created image sync preset');
    end;
    
    // 创建文档同步预设
    Preset.Name := T('Presets.DocumentSyncName');
    Preset.Description := T('Presets.DocumentSyncDesc');
    Preset.FilterRules := '{"include":["*.doc","*.docx","*.pdf","*.txt","*.rtf"],"exclude":["*.tmp","*.temp","~$*"]}';
    Preset.ConflictStrategy := csNewerPriority;
    Preset.IsSystem := True;
    
    if CreatePreset(Preset) > 0 then
    begin
      LogDebug('CreateDefaultPresets: Created document sync preset');
    end;
    
    LogDebug('CreateDefaultPresets: Default presets creation completed');
    
  except
    on E: Exception do
    begin
      LogDebug('CreateDefaultPresets: Exception: ' + E.Message);
      LogError(TFmt('Database.CreateDefaultPresetsFailedFmt', [E.Message]));
    end;
  end;
end;

procedure TSyncDatabase.BeginTransaction;
begin
  FDatabaseLock.Enter;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      raise Exception.Create(T('Database.NotConnected'));
    
    if not FConnection.InTransaction then
      FConnection.StartTransaction;
  except
    FDatabaseLock.Leave;
    raise;
  end;
end;

procedure TSyncDatabase.CommitTransaction;
begin
  try
    if Assigned(FConnection) and FConnection.InTransaction then
      FConnection.Commit;
  finally
    FDatabaseLock.Leave;
  end;
end;

procedure TSyncDatabase.RollbackTransaction;
begin
  try
    if Assigned(FConnection) and FConnection.InTransaction then
      FConnection.Rollback;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.InTransaction: Boolean;
begin
  Result := Assigned(FConnection) and FConnection.InTransaction;
end;

end.
