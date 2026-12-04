unit uSyncDatabase;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.IOUtils, System.Variants, System.JSON,
  System.DateUtils, Data.DB, System.Generics.Collections,
  System.SyncObjs, System.RegularExpressions,
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Stan.Async,
  FireDAC.DApt, FireDAC.UI.Intf,
  FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat,
  FireDAC.Stan.Param, System.Hash, DeepBase.i18n, DeepBase.DB.DoQry, DeepBase.Config, uDatabaseConfig, uPathSecurity, uLogger,
  uExceptionHandler, uFileScanner, uScanPolicy, uI18nText;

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
    UseDefaultExcludes: Boolean; // 是否启用出厂排除规则集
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

  // 供扫描阶段做增量跳过判断的轻量缓存结构
  TFileStateCache = record
    FileSize: Int64;
    ModifiedTime: TDateTime;
    IsSynced: Boolean;
    // 原始相对路径(保留大小写,与 file_states.file_path 一致)。字典 Key 已小写化用于
    // case-insensitive 去重(ViewScan 处理基线时丢失原大小写),此处保留原版以在 deleted
    // 事件中还原与 added 一致大小写的路径(规格§3.3 路径一致性)。仅 ScanOnly 读取。
    FilePath: string;
  end;

  // WO-20260922-0276: 被排除规则判死的 file_states 历史行。
  // MatchedRule 记录命中的具体规则文本, 供 dry-run 清单人工复核(不核对就无法判断
  // 清理是否误伤, 故不能只给计数)。
  TDeadFileState = record
    TaskID: Integer;
    FilePath: string;
    FileSize: Int64;
    SyncStatus: string;
    MatchedRule: string;
  end;

  // 与 TSyncTask.ParseIgnoreRules 同一口径解析出的排除规则集。
  // 单独成类型而非内联进匹配函数, 是为了让同一规则集对多行复用时不重复解析。
  TExcludeRegexRule = record
    Pattern: string; // 保留原始模式文本, 供 dry-run 清单回显命中规则
    Regex: TRegEx;
  end;

  TExcludeRuleSet = record
    Masks: TArray<string>;
    Regexes: TArray<TExcludeRegexRule>;
    HasSizeMin: Boolean;
    SizeMinBytes: Int64;
    HasSizeMax: Boolean;
    SizeMaxBytes: Int64;
    HasTimeAfter: Boolean;
    TimeAfter: TDateTime;
    HasTimeBefore: Boolean;
    TimeBefore: TDateTime;
  end;

type
  TSyncDatabase = class
  private
    FConnection: TFDConnection;
    FQuery: TFDQuery;
    FDatabasePath: string;
    FPassword: string;
    FConnected: Boolean;
    FReadOnly: Boolean;
    FDatabaseLock: TCriticalSection;
    FLastConnectError: string;

    procedure InitializeDatabase;
    procedure CreateTables;
    procedure CreateDefaultPresets;
    procedure LogDebug(const AMessage: string);
    procedure LogError(const AMessage: string);
    procedure LogInfo(const AMessage: string);
    function IsLockError(const AMessage: string): Boolean;
    procedure ExecConnectionSQLWithRetry(const ASQL: string);
    procedure ExecQueryWithRetry(AQuery: TFDQuery; AOpen: Boolean = False);
    function QuerySchemaVersion: Integer;
    function GetLastInsertedRowID: Integer;
    procedure SetSchemaVersion(AVersion: Integer);
    procedure EnsureSchemaReady;
    function CreatePresetInternal(const APreset: TSyncPreset): Integer;
    
  public
    constructor Create(const ADatabasePath: string; const APassword: string = '';
      const AReadOnly: Boolean = False);
    destructor Destroy; override;
    
    // 连接管理
    function Connect: Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function RebuildDatabase: Boolean;
    { 最近一次 Connect 失败的真实原因（Connect 的 except 只返回 False，
      调用方（如 Scan CLI）靠它把真实错误透传到 stderr，不再只报笼统文案） }
    property LastConnectError: string read FLastConnectError;
    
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
    function GetFileStateCount(const ATaskID: Integer): Integer;
    function GetFileStateMap(const ATaskID: Integer): TDictionary<string, TFileStateCache>;
    // 缺陷F: 超大仓 (>SYNC_PRELOAD_FILE_STATE_LIMIT) 不再全量预加载基线进内存,
    //   改逐文件点查 + keyset 分页扫基线判 deleted。下面两方法服务于 ScanOnly 流式路径。
    //   点查走 idx_file_states_unique_path (task_id, file_path) BINARY collation 单行 seek;
    //   AFilePath 必须传原始大小写相对路径 (与 file_states.file_path 列存原值一致)。
    function GetFileState(const ATaskID: Integer; const AFilePath: string;
      out AFileState: TFileStateCache): Boolean;
    //   分页按 file_path 严格升序 keyset 游标: WHERE task_id=:t AND file_path>:last
    //   ORDER BY file_path LIMIT :n。返回原始大小写 file_path (列存原值), 上层以最后一条
    //   作下一页 :last 的下界 → 无 off-by-one、无边界重复。空数组表末页/无该任务。
    function GetFileStatePathsPaged(const ATaskID, ALimit: Integer;
      const ALastPath: string): TArray<string>;
    function DeleteFileStates(const ATaskID: Integer): Boolean;
    function DeleteFileState(const ATaskID: Integer; const AFilePath: string): Boolean;
    // WO-20260922-0276: file_states 死数据两段式清理。
    // 第一段 PreviewExcludedFileStates 只读, 严禁发生任何 DELETE;
    // 第二段 DeleteExcludedFileStates 必须显式调用, 按 task_id 分批并在事务内执行。
    // ATaskID <= 0 表示全部任务。
    function PreviewExcludedFileStates(const ATaskID: Integer = 0): TArray<TDeadFileState>;
    function DeleteExcludedFileStates(const ATaskID: Integer = 0): Integer;
    function GetPendingFiles(const ATaskID: Integer): TArray<TFileState>;
    function GetConflictFiles(const ATaskID: Integer): TArray<TFileState>;
    
    // 获取项目根目录下的数据库路径
    class function GetProjectDatabasePath: string;
    
    // 事务管理
    procedure BeginTransaction;
    procedure CommitTransaction;
    procedure RollbackTransaction;
    function InTransaction: Boolean;
    
    // 维护操作 (Defect D5)
    function VacuumDatabase: Boolean;
    function CleanupStaleRecords(DaysOld: Integer = 30): Integer;
    
    // 属性
    property Connection: TFDConnection read FConnection;
    property DatabasePath: string read FDatabasePath;
  end;

implementation

const
  OMNISYNC_DB_BUSY_TIMEOUT_MS = 5000;
  OMNISYNC_DB_LOCK_RETRY_COUNT = 5;
  // sync_tasks 结构版本。CreateTables 里的 ALTER TABLE 只在这个版本号递增时才会
  // 在存量库上重跑，所以**每次给既有表加列都必须同时递增它**。
  // f97f0f3 加了 use_default_excludes 却忘了递增，存量库永远拿不到这一列，
  // 而 GetSyncTask/GetAllSyncTasks 的 SELECT 都引用它 —— 结果是 TTaskManager
  // .LoadLocalTasks 整批失败，本机同步任务一个都不跑，且只留下一行日志。
  OMNISYNC_DB_SCHEMA_VERSION = 2;
  OMNISYNC_DB_SCHEMA_MUTEX_TIMEOUT_MS = 15000;

function MakeSQLiteQueryContext(AConnection: TFDConnection): TUniQueryContext;
begin
  Result := UniDbMakeContext(AConnection, udbSQLite, 30, UniDbNewCorrelationId);
end;

function BuildSyncTaskParamsJSON(const ATask: TSyncTask; AIncludeID: Boolean): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    if AIncludeID then
      Root.AddPair('id', TJSONNumber.Create(ATask.TaskID));
    Root.AddPair('name', ATask.Name);
    Root.AddPair('source_path', ATask.SourcePath);
    Root.AddPair('target_path', ATask.TargetPath);
    Root.AddPair('sync_mode', TJSONNumber.Create(Integer(ATask.SyncMode)));
    Root.AddPair('sync_direction', TJSONNumber.Create(Integer(ATask.SyncDirection)));
    Root.AddPair('conflict_strategy', TJSONNumber.Create(Integer(ATask.ConflictStrategy)));
    Root.AddPair('is_enabled', TJSONBool.Create(ATask.IsEnabled));
    Root.AddPair('auto_resume', TJSONBool.Create(ATask.AutoResume));
    Root.AddPair('filter_rules', ATask.FilterRules);
    Root.AddPair('use_default_excludes', TJSONBool.Create(ATask.UseDefaultExcludes));
    Root.AddPair('preset_id', TJSONNumber.Create(ATask.PresetID));
    Root.AddPair('file_type', TJSONNumber.Create(Integer(ATask.FileType)));
    Root.AddPair('use_hash_comparison', TJSONBool.Create(ATask.UseHashComparison));
    Root.AddPair('hash_option', TJSONNumber.Create(ATask.HashOption));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildCloudTaskParamsJSON(const ATask: TCloudTaskRecord): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', ATask.TaskID);
    Root.AddPair('name', ATask.Name);
    Root.AddPair('local_path', ATask.LocalPath);
    Root.AddPair('remote_path', ATask.RemotePath);
    Root.AddPair('is_enabled', TJSONBool.Create(ATask.IsEnabled));
    Root.AddPair('payload_json', ATask.PayloadJSON);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildIntegerParamJSON(const AName: string; AValue: Integer): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair(AName, TJSONNumber.Create(AValue));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildAutoResumeParamsJSON(const ATaskID: Integer; AAutoResume: Boolean): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('id', TJSONNumber.Create(ATaskID));
    Root.AddPair('auto_resume', TJSONBool.Create(AAutoResume));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildStringParamJSON(const AName, AValue: string): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair(AName, AValue);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildPresetParamsJSON(const APreset: TSyncPreset; AIncludeID: Boolean): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    if AIncludeID then
      Root.AddPair('id', TJSONNumber.Create(APreset.ID));
    Root.AddPair('name', APreset.Name);
    Root.AddPair('description', APreset.Description);
    Root.AddPair('filter_rules', APreset.FilterRules);
    Root.AddPair('conflict_strategy', TJSONNumber.Create(Integer(APreset.ConflictStrategy)));
    Root.AddPair('is_system', TJSONBool.Create(APreset.IsSystem));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildSyncHistoryParamsJSON(const AHistory: TSyncHistory): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(AHistory.TaskID));
    Root.AddPair('sync_type', AHistory.SyncType);
    Root.AddPair('start_time', FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.StartTime));
    Root.AddPair('end_time', FormatDateTime('yyyy-mm-dd hh:nn:ss', AHistory.EndTime));
    Root.AddPair('files_scanned', TJSONNumber.Create(AHistory.FilesScanned));
    Root.AddPair('files_copied', TJSONNumber.Create(AHistory.FilesCopied));
    Root.AddPair('files_updated', TJSONNumber.Create(AHistory.FilesUpdated));
    Root.AddPair('files_deleted', TJSONNumber.Create(AHistory.FilesDeleted));
    Root.AddPair('files_skipped', TJSONNumber.Create(AHistory.FilesSkipped));
    Root.AddPair('bytes_transferred', TJSONNumber.Create(AHistory.BytesTransferred));
    Root.AddPair('error_message', AHistory.ErrorMessage);
    Root.AddPair('status', AHistory.Status);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildFileStateParamsJSON(const AFileState: TFileState): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(AFileState.TaskID));
    Root.AddPair('file_path', AFileState.FilePath);
    Root.AddPair('file_hash', AFileState.FileHash);
    Root.AddPair('file_size', TJSONNumber.Create(AFileState.FileSize));
    Root.AddPair('modified_time', FormatDateTime('yyyy-mm-dd hh:nn:ss', AFileState.ModifiedTime));
    Root.AddPair('last_sync_time', FormatDateTime('yyyy-mm-dd hh:nn:ss', AFileState.LastSyncTime));
    Root.AddPair('sync_status', AFileState.SyncStatus);
    Root.AddPair('exists_in_source', TJSONBool.Create(AFileState.ExistsInSource));
    Root.AddPair('exists_in_target', TJSONBool.Create(AFileState.ExistsInTarget));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function BuildTaskIdLimitParamsJSON(const ATaskID, ALimit: Integer): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    Root.AddPair('limit', TJSONNumber.Create(ALimit));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

procedure LoadSyncTaskFromDataSet(ADataSet: TDataSet; out ATask: TSyncTask);
begin
  ATask.TaskID := ADataSet.FieldByName('id').AsInteger;
  ATask.Name := ADataSet.FieldByName('name').AsString;
  ATask.SourcePath := ADataSet.FieldByName('source_path').AsString;
  ATask.TargetPath := ADataSet.FieldByName('target_path').AsString;
  ATask.SyncMode := TSyncMode(ADataSet.FieldByName('sync_mode').AsInteger);
  ATask.SyncDirection := TSyncDirection(ADataSet.FieldByName('sync_direction').AsInteger);
  ATask.ConflictStrategy := TConflictStrategy(ADataSet.FieldByName('conflict_strategy').AsInteger);
  ATask.IsEnabled := ADataSet.FieldByName('is_enabled').AsBoolean;
  if not ADataSet.FieldByName('auto_resume').IsNull then
    ATask.AutoResume := ADataSet.FieldByName('auto_resume').AsBoolean
  else
    ATask.AutoResume := False;
  ATask.FilterRules := ADataSet.FieldByName('filter_rules').AsString;
  // use_default_excludes 声明为 BOOLEAN → FireDAC 映射为 ftBoolean，AsInteger 会抛
  // "Cannot access field ... as type Integer"（ftBoolean 不支持 AsInteger）
  ATask.UseDefaultExcludes := ADataSet.FieldByName('use_default_excludes').AsBoolean;
  if not ADataSet.FieldByName('preset_id').IsNull then
    ATask.PresetID := ADataSet.FieldByName('preset_id').AsInteger
  else
    ATask.PresetID := 0;
  ATask.FileType := TFileCategory(ADataSet.FieldByName('file_type').AsInteger);
  if not ADataSet.FieldByName('use_hash_comparison').IsNull then
    ATask.UseHashComparison := ADataSet.FieldByName('use_hash_comparison').AsBoolean
  else
    ATask.UseHashComparison := False;
  if not ADataSet.FieldByName('hash_option').IsNull then
    ATask.HashOption := ADataSet.FieldByName('hash_option').AsInteger
  else
    ATask.HashOption := 1;
  ATask.CreatedAt := ADataSet.FieldByName('created_at').AsDateTime;
  ATask.UpdatedAt := ADataSet.FieldByName('updated_at').AsDateTime;
end;

procedure LoadCloudTaskFromDataSet(ADataSet: TDataSet; out ATask: TCloudTaskRecord);
begin
  ATask.TaskID := ADataSet.FieldByName('task_id').AsString;
  ATask.Name := ADataSet.FieldByName('name').AsString;
  ATask.LocalPath := ADataSet.FieldByName('local_path').AsString;
  ATask.RemotePath := ADataSet.FieldByName('remote_path').AsString;
  ATask.IsEnabled := ADataSet.FieldByName('is_enabled').AsBoolean;
  ATask.PayloadJSON := ADataSet.FieldByName('payload_json').AsString;
  ATask.CreatedAt := ADataSet.FieldByName('created_at').AsDateTime;
  ATask.UpdatedAt := ADataSet.FieldByName('updated_at').AsDateTime;
end;

procedure LoadPresetFromDataSet(ADataSet: TDataSet; out APreset: TSyncPreset);
begin
  APreset.ID := ADataSet.FieldByName('id').AsInteger;
  APreset.Name := ADataSet.FieldByName('name').AsString;
  APreset.Description := ADataSet.FieldByName('description').AsString;
  APreset.FilterRules := ADataSet.FieldByName('filter_rules').AsString;
  APreset.ConflictStrategy := TConflictStrategy(ADataSet.FieldByName('conflict_strategy').AsInteger);
  APreset.IsSystem := ADataSet.FieldByName('is_system').AsBoolean;
  APreset.CreatedAt := ADataSet.FieldByName('created_at').AsDateTime;
end;

procedure LoadSyncHistoryFromDataSet(ADataSet: TDataSet; out AHistory: TSyncHistory);
begin
  AHistory.ID := ADataSet.FieldByName('id').AsInteger;
  AHistory.TaskID := ADataSet.FieldByName('task_id').AsInteger;
  AHistory.SyncType := ADataSet.FieldByName('sync_type').AsString;
  AHistory.StartTime := ADataSet.FieldByName('start_time').AsDateTime;
  AHistory.EndTime := ADataSet.FieldByName('end_time').AsDateTime;
  AHistory.FilesScanned := ADataSet.FieldByName('files_scanned').AsInteger;
  AHistory.FilesCopied := ADataSet.FieldByName('files_copied').AsInteger;
  AHistory.FilesUpdated := ADataSet.FieldByName('files_updated').AsInteger;
  AHistory.FilesDeleted := ADataSet.FieldByName('files_deleted').AsInteger;
  AHistory.FilesSkipped := ADataSet.FieldByName('files_skipped').AsInteger;
  AHistory.BytesTransferred := ADataSet.FieldByName('bytes_transferred').AsLargeInt;
  AHistory.ErrorMessage := ADataSet.FieldByName('error_message').AsString;
  AHistory.Status := ADataSet.FieldByName('status').AsString;
end;

procedure LoadFileStateFromDataSet(ADataSet: TDataSet; out AFileState: TFileState);
begin
  AFileState.ID := ADataSet.FieldByName('id').AsInteger;
  AFileState.TaskID := ADataSet.FieldByName('task_id').AsInteger;
  AFileState.FilePath := ADataSet.FieldByName('file_path').AsString;
  AFileState.FileHash := ADataSet.FieldByName('file_hash').AsString;
  AFileState.FileSize := ADataSet.FieldByName('file_size').AsLargeInt;
  AFileState.ModifiedTime := ADataSet.FieldByName('modified_time').AsDateTime;
  AFileState.LastSyncTime := ADataSet.FieldByName('last_sync_time').AsDateTime;
  AFileState.SyncStatus := ADataSet.FieldByName('sync_status').AsString;
  AFileState.ExistsInSource := ADataSet.FieldByName('exists_in_source').AsBoolean;
  AFileState.ExistsInTarget := ADataSet.FieldByName('exists_in_target').AsBoolean;
end;

{ TSyncDatabase }

constructor TSyncDatabase.Create(const ADatabasePath: string; const APassword: string = '';
  const AReadOnly: Boolean = False);
begin
  inherited Create;
  FDatabasePath := ADatabasePath;
  FPassword := APassword;
  FReadOnly := AReadOnly;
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
  FLastConnectError := '';
  // DeepBase DoQry defaults to GDirectSQLAllowed=False, requiring all SQL
  // to be whitelisted in a Queries table. DeepSync uses inline SQL throughout
  // and does not maintain a Queries table, so enable direct SQL mode.
  UniDbSetDirectSQLAllowed(True);
  FDatabaseLock.Enter;
  try
    try
      if FConnected then
      begin
        Result := True;
        Exit;
      end;
      
      FConnection.DriverName := 'SQLite';
      FConnection.Params.Values['Database'] := FDatabasePath;

      // FireDAC SQLite defaults:
      //   LockingMode = Exclusive  → blocks all other processes
      //   JournalMode = Delete     → incompatible with multi-process WAL
      //   Synchronous = Off        → unsafe for WAL
      // Override ALL of these at the connection-param level so FireDAC's
      // internal SetPragma() calls use our values instead of its defaults.
      FConnection.Params.Values['LockingMode'] := 'Normal';
      FConnection.Params.Values['JournalMode'] := 'WAL';
      FConnection.Params.Values['Synchronous'] := 'Normal';
      FConnection.Params.Values['BusyTimeout'] := '10000';

      if FReadOnly then
        FConnection.Params.Values['OpenMode'] := 'ReadOnly'
      else if FPassword <> '' then
        FConnection.Params.Values['Password'] := FPassword;
      
      FConnection.LoginPrompt := False;
      FConnection.Connected := True;
      
      // DeepSync creates short-lived SQLite connections in tests and worker flows.
      // When those connections are destroyed, DoQry's global prepared-statement
      // cache may reference stale freed-connection handles.
      // However, TSyncDatabase uses a SINGLE long-lived connection (FConnection),
      // so stale handles are not a concern here.
      // IMPORTANT: Do NOT call UniDbSetPreparedStatementPooling(False) or
      // UniDbClearPreparedStatements here — both are process-wide global
      // operations that would break uAgentSnapshotStore running in the same
      // agent process.

      FQuery.Connection := FConnection;

      if not FReadOnly then
      begin
        InitializeDatabase;
        EnsureSchemaReady;
      end;
      
      FConnected := True;
      Result := True;
      
      LogInfo(Tr('Database.Connected', '数据库连接成功'));
    except
      on E: Exception do
      begin
        FConnected := False;
        FLastConnectError := E.Message;
        try
          if Assigned(FQuery) then
            FQuery.Close;
        except
        end;
        try
          if Assigned(FConnection) and FConnection.Connected then
            FConnection.Connected := False;
        except
        end;
        ExceptionHandler.Handle(E, 'SyncDatabase.Connect');
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

procedure TSyncDatabase.Disconnect;
begin
  FDatabaseLock.Enter;
  try
    if FConnected and Assigned(FConnection) then
    begin
      try
        if Assigned(FQuery) then
          FQuery.Close;
      except
      end;
      try
        FConnection.Connected := False;
      except
      end;
      FConnected := False;
      try
        LogInfo(Tr('Database.Disconnected', '数据库已断开连接'));
      except
      end;
    end;
  finally
    FDatabaseLock.Leave;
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
  ExecConnectionSQLWithRetry(Format('PRAGMA busy_timeout = %d',
    [OMNISYNC_DB_BUSY_TIMEOUT_MS]));
  ExecConnectionSQLWithRetry('PRAGMA foreign_keys = ON');
  ExecConnectionSQLWithRetry('PRAGMA journal_mode = WAL');
  ExecConnectionSQLWithRetry('PRAGMA synchronous = NORMAL');
  ExecConnectionSQLWithRetry('PRAGMA cache_size = 10000');
  ExecConnectionSQLWithRetry('PRAGMA temp_store = memory');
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
      '  use_default_excludes BOOLEAN NOT NULL DEFAULT 1,' +
      '  preset_id INTEGER,' +
      '  file_type INTEGER NOT NULL DEFAULT 0,' + // 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=开发
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  FOREIGN KEY (preset_id) REFERENCES sync_presets(id)' +
      ')';
    ExecQueryWithRetry(FQuery);
    LogDebug('CreateTables: sync_tasks table created successfully');
    
    // 检查并添加 file_type 字段（用于升级旧数据库）
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN file_type INTEGER NOT NULL DEFAULT 0';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: file_type column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 sync_direction 字段（用于升级旧数据库）
    // 0=源→目标, 1=目标→源, 2=双向
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN sync_direction INTEGER NOT NULL DEFAULT 0';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: sync_direction column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 use_hash_comparison 字段
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN use_hash_comparison BOOLEAN NOT NULL DEFAULT 0';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: use_hash_comparison column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    
    // 检查并添加 hash_option 字段（0=全量, 1=抽样, 2=快速）
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN hash_option INTEGER NOT NULL DEFAULT 1';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: hash_option column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;

    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN auto_resume BOOLEAN';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: auto_resume column added to sync_tasks');
    except
      // 字段已存在，忽略错误
    end;
    try
      FQuery.SQL.Text :=
        'UPDATE sync_tasks ' +
        'SET auto_resume = CASE WHEN sync_mode = 1 AND is_enabled = 1 THEN 1 ELSE 0 END ' +
        'WHERE auto_resume IS NULL';
      ExecQueryWithRetry(FQuery);
    except
      // 升级旧库失败时保持继续启动
    end;

    // 检查并添加 use_default_excludes 字段（是否启用出厂排除规则集）
    // 默认 1：存量任务在工厂默认开启状态下运行，升级后行为不漂移
    try
      FQuery.SQL.Text := 'ALTER TABLE sync_tasks ADD COLUMN use_default_excludes BOOLEAN NOT NULL DEFAULT 1';
      ExecQueryWithRetry(FQuery);
      LogDebug('CreateTables: use_default_excludes column added to sync_tasks');
    except
      // 字段已存在，忽略错误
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
    ExecQueryWithRetry(FQuery);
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
    ExecQueryWithRetry(FQuery);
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
    ExecQueryWithRetry(FQuery);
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
    ExecQueryWithRetry(FQuery);
    LogDebug('CreateTables: file_states table created successfully');
    
    // NOTE: DB2 不再创建 app_settings（配置统一使用 DeepBase.Config / DeepBase.Settings）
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
    ExecQueryWithRetry(FQuery);
    LogDebug('CreateTables: recycle_items table created successfully');
    
    // 创建索引
    LogDebug('CreateTables: Creating indexes...');
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_name ON sync_tasks(name)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_enabled ON sync_tasks(is_enabled)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_tasks_auto_resume ON sync_tasks(auto_resume)';
    ExecQueryWithRetry(FQuery);
    try
      FQuery.SQL.Text := 'DELETE FROM sync_tasks WHERE id NOT IN (' +
        'SELECT MAX(id) FROM sync_tasks GROUP BY ' +
        'lower(trim(source_path, ''\/'')), lower(trim(target_path, ''\/'')), ' +
        'sync_mode, sync_direction, file_type)';
      ExecQueryWithRetry(FQuery);
      FQuery.SQL.Text := 'CREATE UNIQUE INDEX IF NOT EXISTS idx_sync_tasks_unique_local ON sync_tasks(' +
        'lower(trim(source_path, ''\/'')), lower(trim(target_path, ''\/'')), ' +
        'sync_mode, sync_direction, file_type)';
      ExecQueryWithRetry(FQuery);
    except
      // 升级旧库时允许重复清理失败后继续启动，业务层仍会阻止新重复任务写入
    end;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_sync_history_task_id ON sync_history(task_id)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_file_states_task_id ON file_states(task_id)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_file_states_path ON file_states(task_id, file_path)';
    ExecQueryWithRetry(FQuery);
    // 清理可能的重复记录并添加唯一约束（修复 INSERT OR REPLACE 需要唯一索引）
    try
      FQuery.SQL.Text := 'DELETE FROM file_states WHERE id NOT IN ' +
        '(SELECT MAX(id) FROM file_states GROUP BY task_id, file_path)';
      ExecQueryWithRetry(FQuery);
      FQuery.SQL.Text := 'CREATE UNIQUE INDEX IF NOT EXISTS idx_file_states_unique_path ON file_states(task_id, file_path)';
      ExecQueryWithRetry(FQuery);
    except
      // 首次创建数据库时无需清理
    end;
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_recycle_items_task_id ON recycle_items(task_id)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_recycle_items_purged ON recycle_items(is_purged, scheduled_purge)';
    ExecQueryWithRetry(FQuery);
    FQuery.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_cloud_tasks_enabled ON cloud_tasks(is_enabled)';
    ExecQueryWithRetry(FQuery);
    LogDebug('CreateTables: Indexes created successfully');
    
    // 验证表是否创建成功
    LogDebug('CreateTables: Verifying table creation...');
    FQuery.SQL.Text := 'SELECT name FROM sqlite_master WHERE type="table" AND name="sync_tasks"';
    ExecQueryWithRetry(FQuery, True);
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
      LogError(TrFmt('Database.CreateTablesFailedFmt', '创建数据库表失败: %s', [E.Message]));
      raise;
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
  ValidationResult: TPathValidationResult;
  Context: TUniQueryContext;
  ParamsJSON: string;
begin
  Result := -1;
  FDatabaseLock.Enter;
  try
    try
      if not Assigned(FConnection) then
      begin
        LogError(Tr('Database.ConnectionNotInitialized', '数据库连接未建立'));
        Exit;
      end;
      
      if not FConnection.Connected then
      begin
        LogError(Tr('Database.ConnectionDisconnected', '数据库连接已断开'));
        Exit;
      end;
      
      ValidationResult := TPathSecurity.ValidatePath(ATask.SourcePath);
      if ValidationResult <> pvrValid then
      begin
        var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
        LogError(TrFmt('Database.SourcePathValidationFailedFmt', '源路径安全验证失败: %s', [ValidationMsg]));
        raise Exception.Create(TrFmt('Database.SourcePathUnsafeFmt', '源路径不安全: %s', [ValidationMsg]));
      end;
      
      // WebDAV URL 跳过本地路径验证
      if not ((Copy(ATask.TargetPath, 1, 7) = 'http://') or (Copy(ATask.TargetPath, 1, 8) = 'https://')) then
      begin
        ValidationResult := TPathSecurity.ValidatePath(ATask.TargetPath);
        if ValidationResult <> pvrValid then
        begin
          var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
          LogError(TrFmt('Database.TargetPathValidationFailedFmt', '目标路径安全验证失败: %s', [ValidationMsg]));
          raise Exception.Create(TrFmt('Database.TargetPathUnsafeFmt', '目标路径不安全: %s', [ValidationMsg]));
        end;
      end;
      
      Context := MakeSQLiteQueryContext(FConnection);
      ParamsJSON := BuildSyncTaskParamsJSON(ATask, False);
      UniDbExec(
        'INSERT INTO sync_tasks (name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, use_default_excludes, preset_id, file_type, use_hash_comparison, hash_option) ' +
        'VALUES (:name, :source_path, :target_path, :sync_mode, :sync_direction, ' +
        ':conflict_strategy, :is_enabled, :auto_resume, :filter_rules, :use_default_excludes, NULLIF(:preset_id, 0), :file_type, :use_hash_comparison, :hash_option)',
        ParamsJSON, Context);
      
      LogDebug('CreateSyncTask: Getting generated ID');
      Result := GetLastInsertedRowID;
      LogDebug('CreateSyncTask: Generated ID: ' + IntToStr(Result));
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.CreateSyncTaskFailedFmt', '创建同步任务失败: %s', [E.Message]));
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
  Context: TUniQueryContext;
  ParamsJSON: string;
begin
  FDatabaseLock.Enter;
  try
    try
      ValidationResult := TPathSecurity.ValidatePath(ATask.SourcePath);
      if ValidationResult <> pvrValid then
      begin
        var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
        LogError(TrFmt('Database.SourcePathValidationFailedFmt', '源路径安全验证失败: %s', [ValidationMsg]));
        raise Exception.Create(TrFmt('Database.SourcePathUnsafeFmt', '源路径不安全: %s', [ValidationMsg]));
      end;
      
      // WebDAV URL 跳过本地路径验证
      if not ((Copy(ATask.TargetPath, 1, 7) = 'http://') or (Copy(ATask.TargetPath, 1, 8) = 'https://')) then
      begin
        ValidationResult := TPathSecurity.ValidatePath(ATask.TargetPath);
        if ValidationResult <> pvrValid then
        begin
          var ValidationMsg := TPathSecurity.GetValidationErrorMessage(ValidationResult);
          LogError(TrFmt('Database.TargetPathValidationFailedFmt', '目标路径安全验证失败: %s', [ValidationMsg]));
          raise Exception.Create(TrFmt('Database.TargetPathUnsafeFmt', '目标路径不安全: %s', [ValidationMsg]));
        end;
      end;
      
      Context := MakeSQLiteQueryContext(FConnection);
      ParamsJSON := BuildSyncTaskParamsJSON(ATask, True);
      UniDbExec(
        'UPDATE sync_tasks SET name = :name, source_path = :source_path, ' +
        'target_path = :target_path, sync_mode = :sync_mode, sync_direction = :sync_direction, ' +
        'conflict_strategy = :conflict_strategy, is_enabled = :is_enabled, auto_resume = :auto_resume, ' +
        'filter_rules = :filter_rules, use_default_excludes = :use_default_excludes, preset_id = NULLIF(:preset_id, 0), ' +
        'file_type = :file_type, use_hash_comparison = :use_hash_comparison, ' +
        'hash_option = :hash_option, updated_at = CURRENT_TIMESTAMP WHERE id = :id',
        ParamsJSON, Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.UpdateSyncTaskFailedFmt', '更新同步任务失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.DeleteSyncTask(const ATaskID: Integer): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      if not Assigned(FConnection) then
    begin
      LogError(Tr('Database.DeleteTaskFailedNoConnection', '删除任务失败: 数据库连接未建立'));
      Exit;
    end;
    
    if not FConnection.Connected then
    begin
      LogError(Tr('Database.DeleteTaskFailedDisconnected', '删除任务失败: 数据库连接已断开'));
      Exit;
    end;
    
    LogDebug('DeleteSyncTask: Deleting task ID: ' + IntToStr(ATaskID));
    Context := MakeSQLiteQueryContext(FConnection);
    UniDbExec('DELETE FROM sync_tasks WHERE id = :id',
      BuildIntegerParamJSON('id', ATaskID), Context);
    
      LogDebug('DeleteSyncTask: Task deleted successfully, ID: ' + IntToStr(ATaskID));
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.DeleteSyncTaskFailedFmt', '删除同步任务失败: %s', [E.Message]));
        LogDebug('DeleteSyncTask: Exception: ' + E.Message);
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetSyncTask(const ATaskID: Integer): TSyncTask;
var
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  Result.TaskID := -1;
  Result.FileType := fcCustom;
  Result.SyncDirection := sdSourceToTarget;
  Result.UseHashComparison := False;
  Result.HashOption := 1;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, use_default_excludes, created_at, updated_at FROM sync_tasks WHERE id = :id',
        BuildIntegerParamJSON('id', ATaskID), Data, Context);

      if Assigned(Data) and not Data.IsEmpty then
      begin
        Data.First;
        LoadSyncTaskFromDataSet(Data, Result);
      end;
    except
      on E: Exception do
        LogError(TrFmt('Database.GetSyncTaskFailedFmt', '获取同步任务失败: %s', [E.Message]));
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
  end;
end;

function TSyncDatabase.GetAllSyncTasks: TArray<TSyncTask>;
var
  List: TList<TSyncTask>;
  Task: TSyncTask;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TSyncTask>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, use_default_excludes, created_at, updated_at FROM sync_tasks ORDER BY name',
        '', Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadSyncTaskFromDataSet(Data, Task);
          List.Add(Task);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetAllSyncTasksFailedFmt', '获取所有同步任务失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.GetEnabledSyncTasks: TArray<TSyncTask>;
var
  List: TList<TSyncTask>;
  Task: TSyncTask;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TSyncTask>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, source_path, target_path, sync_mode, sync_direction, ' +
        'conflict_strategy, is_enabled, auto_resume, filter_rules, preset_id, ' +
        'file_type, use_hash_comparison, hash_option, use_default_excludes, created_at, updated_at FROM sync_tasks WHERE is_enabled = 1 ORDER BY name',
        '', Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadSyncTaskFromDataSet(Data, Task);
          List.Add(Task);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetEnabledSyncTasksFailedFmt', '获取启用的同步任务失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.UpdateSyncTaskAutoResume(const ATaskID: Integer;
  AAutoResume: Boolean): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec(
        'UPDATE sync_tasks SET auto_resume = :auto_resume, updated_at = CURRENT_TIMESTAMP WHERE id = :id',
        BuildAutoResumeParamsJSON(ATaskID, AAutoResume), Context);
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
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec(
        'INSERT INTO cloud_tasks (task_id, name, local_path, remote_path, is_enabled, payload_json, updated_at) ' +
        'VALUES (:task_id, :name, :local_path, :remote_path, :is_enabled, :payload_json, CURRENT_TIMESTAMP) ' +
        'ON CONFLICT(task_id) DO UPDATE SET ' +
        'name = excluded.name, ' +
        'local_path = excluded.local_path, ' +
        'remote_path = excluded.remote_path, ' +
        'is_enabled = excluded.is_enabled, ' +
        'payload_json = excluded.payload_json, ' +
        'updated_at = CURRENT_TIMESTAMP',
        BuildCloudTaskParamsJSON(ATask), Context);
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
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec('DELETE FROM cloud_tasks WHERE task_id = :task_id',
        BuildStringParamJSON('task_id', ATaskID), Context);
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
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TCloudTaskRecord>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT task_id, name, local_path, remote_path, is_enabled, payload_json, created_at, updated_at ' +
        'FROM cloud_tasks ORDER BY name',
        '', Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadCloudTaskFromDataSet(Data, Task);
          List.Add(Task);
          Data.Next;
        end;
      end;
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
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.IsLockError(const AMessage: string): Boolean;
var
  Normalized: string;
begin
  Normalized := LowerCase(Trim(AMessage));
  Result := (Pos('locked', Normalized) > 0) or
    (Pos('busy', Normalized) > 0);
end;

procedure TSyncDatabase.ExecConnectionSQLWithRetry(const ASQL: string);
var
  Attempt: Integer;
begin
  for Attempt := 1 to OMNISYNC_DB_LOCK_RETRY_COUNT do
  begin
    try
      FConnection.ExecSQL(ASQL);
      Exit;
    except
      on E: Exception do
      begin
        if (Attempt >= OMNISYNC_DB_LOCK_RETRY_COUNT) or
           (not IsLockError(E.Message)) then
          raise;
        TThread.Sleep(40 * Attempt);
      end;
    end;
  end;
end;

procedure TSyncDatabase.ExecQueryWithRetry(AQuery: TFDQuery; AOpen: Boolean = False);
var
  Attempt: Integer;
begin
  if not Assigned(AQuery) then
    Exit;

  for Attempt := 1 to OMNISYNC_DB_LOCK_RETRY_COUNT do
  begin
    try
      if AOpen then
        AQuery.Open
      else
        AQuery.ExecSQL;
      Exit;
    except
      on E: Exception do
      begin
        if AQuery.Active then
          AQuery.Close;
        if (Attempt >= OMNISYNC_DB_LOCK_RETRY_COUNT) or
           (not IsLockError(E.Message)) then
          raise;
        TThread.Sleep(40 * Attempt);
      end;
    end;
  end;
end;

function TSyncDatabase.QuerySchemaVersion: Integer;
var
  Query: TFDQuery;
begin
  Result := 0;
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'PRAGMA user_version';
    ExecQueryWithRetry(Query, True);
    if not Query.Eof and (Query.Fields.Count > 0) then
      Result := Query.Fields[0].AsInteger;
  finally
    Query.Free;
  end;
end;

function TSyncDatabase.GetLastInsertedRowID: Integer;
var
  Query: TFDQuery;
begin
  Result := -1;
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT last_insert_rowid()';
    ExecQueryWithRetry(Query, True);
    if not Query.Eof and (Query.Fields.Count > 0) then
      Result := Query.Fields[0].AsInteger;
  finally
    Query.Free;
  end;
end;

procedure TSyncDatabase.SetSchemaVersion(AVersion: Integer);
begin
  ExecConnectionSQLWithRetry(Format('PRAGMA user_version = %d', [AVersion]));
end;

procedure TSyncDatabase.EnsureSchemaReady;
var
  MutexHandle: THandle;
  WaitResult: DWORD;
  MutexName: string;
  HasMutex: Boolean;
begin
  MutexName := 'Local\DeepSync.DbSchema.' +
    THashMD5.GetHashString(LowerCase(ExpandFileName(FDatabasePath)));
  MutexHandle := CreateMutex(nil, False, PChar(MutexName));
  if MutexHandle = 0 then
    RaiseLastOSError;

  HasMutex := False;
  try
    WaitResult := WaitForSingleObject(MutexHandle, OMNISYNC_DB_SCHEMA_MUTEX_TIMEOUT_MS);
    case WaitResult of
      WAIT_OBJECT_0, WAIT_ABANDONED:
        HasMutex := True;
      WAIT_TIMEOUT:
        raise Exception.CreateFmt('Timed out waiting for database schema lock: %s',
          [ExtractFileName(FDatabasePath)]);
    else
      RaiseLastOSError;
    end;

    if QuerySchemaVersion < OMNISYNC_DB_SCHEMA_VERSION then
    begin
      CreateTables;
      SetSchemaVersion(OMNISYNC_DB_SCHEMA_VERSION);
    end;
  finally
    if HasMutex then
      ReleaseMutex(MutexHandle);
    CloseHandle(MutexHandle);
  end;
end;

// 预设模板相关方法实现
function TSyncDatabase.CreatePresetInternal(const APreset: TSyncPreset): Integer;
var
  Context: TUniQueryContext;
begin
  Result := -1;
  try
    Context := MakeSQLiteQueryContext(FConnection);
    Result := UniDbInsertReturningId(
      'INSERT INTO sync_presets (name, description, filter_rules, ' +
      'conflict_strategy, is_system) ' +
      'VALUES (:name, :description, :filter_rules, :conflict_strategy, :is_system)',
      BuildPresetParamsJSON(APreset, False), Context);
  except
    on E: Exception do
    begin
      LogError(TrFmt('Database.CreatePresetFailedFmt', '创建预设模板失败: %s', [E.Message]));
      Result := -1;
    end;
  end;
end;

function TSyncDatabase.CreatePreset(const APreset: TSyncPreset): Integer;
begin
  Result := -1;
  FDatabaseLock.Enter;
  try
    Result := CreatePresetInternal(APreset);
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.UpdatePreset(const APreset: TSyncPreset): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec(
        'UPDATE sync_presets SET name = :name, description = :description, ' +
        'filter_rules = :filter_rules, conflict_strategy = :conflict_strategy ' +
        'WHERE id = :id',
        BuildPresetParamsJSON(APreset, True), Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.UpdatePresetFailedFmt', '更新预设模板失败: %s', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.DeletePreset(const APresetID: Integer): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec('DELETE FROM sync_presets WHERE id = :id AND is_system = 0',
        BuildIntegerParamJSON('id', APresetID), Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.DeletePresetFailedFmt', '删除预设模板失败: %s', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetPreset(const APresetID: Integer): TSyncPreset;
var
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  Result.ID := -1;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, description, filter_rules, conflict_strategy, ' +
        'is_system, created_at FROM sync_presets WHERE id = :id',
        BuildIntegerParamJSON('id', APresetID), Data, Context);
      if Assigned(Data) and not Data.IsEmpty then
      begin
        Data.First;
        LoadPresetFromDataSet(Data, Result);
      end;
    except
      on E: Exception do
        LogError(TrFmt('Database.GetPresetFailedFmt', '获取预设模板失败: %s', [E.Message]));
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
  end;
end;

function TSyncDatabase.GetAllPresets: TArray<TSyncPreset>;
var
  List: TList<TSyncPreset>;
  Preset: TSyncPreset;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TSyncPreset>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, description, filter_rules, conflict_strategy, ' +
        'is_system, created_at FROM sync_presets ORDER BY is_system DESC, name',
        '', Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadPresetFromDataSet(Data, Preset);
          List.Add(Preset);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetAllPresetsFailedFmt', '获取所有预设模板失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.GetSystemPresets: TArray<TSyncPreset>;
var
  List: TList<TSyncPreset>;
  Preset: TSyncPreset;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TSyncPreset>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, name, description, filter_rules, conflict_strategy, ' +
        'is_system, created_at FROM sync_presets WHERE is_system = 1 ORDER BY name',
        '', Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadPresetFromDataSet(Data, Preset);
          List.Add(Preset);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetSystemPresetsFailedFmt', '获取系统预设模板失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

// 同步历史相关方法实现
function TSyncDatabase.CreateSyncHistory(const AHistory: TSyncHistory): Integer;
var
  Context: TUniQueryContext;
begin
  Result := -1;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      Result := UniDbInsertReturningId(
        'INSERT INTO sync_history (task_id, sync_type, start_time, end_time, ' +
        'files_scanned, files_copied, files_updated, files_deleted, ' +
        'files_skipped, bytes_transferred, error_message, status) ' +
        'VALUES (:task_id, :sync_type, :start_time, :end_time, ' +
        ':files_scanned, :files_copied, :files_updated, :files_deleted, ' +
        ':files_skipped, :bytes_transferred, :error_message, :status)',
        BuildSyncHistoryParamsJSON(AHistory), Context);
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.CreateSyncHistoryFailedFmt', '创建同步历史失败: %s', [E.Message]));
        Result := -1;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetSyncHistory(const ATaskID: Integer; const ALimit: Integer = 100): TArray<TSyncHistory>;
var
  List: TList<TSyncHistory>;
  History: TSyncHistory;
  Context: TUniQueryContext;
  Data: TFDMemTable;
  Query, Params: string;
  LimitRoot: TJSONObject;
begin
  SetLength(Result, 0);
  List := TList<TSyncHistory>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      Query :=
        'SELECT id, task_id, sync_type, start_time, end_time, ' +
        'files_scanned, files_copied, files_updated, files_deleted, ' +
        'files_skipped, bytes_transferred, error_message, status ' +
        'FROM sync_history ';
      if ATaskID > 0 then
      begin
        Query := Query + 'WHERE task_id = :task_id ' +
          'ORDER BY start_time DESC, id DESC LIMIT :limit';
        Params := BuildTaskIdLimitParamsJSON(ATaskID, ALimit);
      end
      else
      begin
        Query := Query + 'ORDER BY start_time DESC, id DESC LIMIT :limit';
        LimitRoot := TJSONObject.Create;
        try
          LimitRoot.AddPair('limit', TJSONNumber.Create(ALimit));
          Params := LimitRoot.ToJSON;
        finally
          LimitRoot.Free;
        end;
      end;
      UniDbSelect(Query, Params, Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadSyncHistoryFromDataSet(Data, History);
          List.Add(History);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetSyncHistoryFailedFmt', '获取同步历史失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.DeleteSyncHistory(const ATaskID: Integer): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec('DELETE FROM sync_history WHERE task_id = :task_id',
        BuildIntegerParamJSON('task_id', ATaskID), Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.DeleteSyncHistoryFailedFmt', '删除同步历史失败: %s', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

// 文件状态相关方法实现
function TSyncDatabase.UpdateFileState(const AFileState: TFileState): Boolean;
var
  Context: TUniQueryContext;
begin
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec(
        'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, ' +
        'file_size, modified_time, last_sync_time, sync_status, ' +
        'exists_in_source, exists_in_target) ' +
        'VALUES (:task_id, :file_path, :file_hash, :file_size, ' +
        ':modified_time, :last_sync_time, :sync_status, ' +
        ':exists_in_source, :exists_in_target)',
        BuildFileStateParamsJSON(AFileState), Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.UpdateFileStateFailedFmt', '更新文件状态失败: %s', [E.Message]));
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
  FileState: TFileState;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TFileState>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, task_id, file_path, file_hash, file_size, ' +
        'modified_time, last_sync_time, sync_status, ' +
        'exists_in_source, exists_in_target ' +
        'FROM file_states WHERE task_id = :task_id ORDER BY file_path',
        BuildIntegerParamJSON('task_id', ATaskID), Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadFileStateFromDataSet(Data, FileState);
          List.Add(FileState);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.GetFileStatesFailedFmt', '获取文件状态失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.DeleteFileStates(const ATaskID: Integer): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbExec('DELETE FROM file_states WHERE task_id = :task_id',
        BuildIntegerParamJSON('task_id', ATaskID), Context);
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.DeleteFileStatesFailedFmt', '删除文件状态失败: %s', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.DeleteFileState(const ATaskID: Integer; const AFilePath: string): Boolean;
var
  Context: TUniQueryContext;
  Root: TJSONObject;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      Root := TJSONObject.Create;
      try
        Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
        Root.AddPair('file_path', AFilePath);
        UniDbExec('DELETE FROM file_states WHERE task_id = :task_id AND file_path = :file_path',
          Root.ToJSON, Context);
      finally
        Root.Free;
      end;
      Result := True;
    except
      on E: Exception do
      begin
        LogError(TrFmt('Database.DeleteFileStateFailedFmt', '删除文件状态失败: %s', [E.Message]));
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function BuildExcludeRuleSet(const AFilterRules: string;
  const AUseDefaultExcludes: Boolean): TExcludeRuleSet;
var
  Parts: TArray<string>;
  S, GlobalRules, Trimmed, Pattern: string;
  Regexes: TList<TExcludeRegexRule>;
  Masks: TList<string>;

  function ParseSizeToBytes(const Txt: string; out Value: Int64): Boolean;
  var
    N: Double;
    U, Dig: string;
  begin
    Result := False;
    Dig := '';
    U := '';
    for var C in Txt do
    begin
      if CharInSet(C, ['0'..'9', '.']) then
        Dig := Dig + C
      else if not (C = ' ') then
        U := U + C;
    end;
    if Dig = '' then
      Exit(False);
    N := StrToFloatDef(Dig, -1);
    if N < 0 then
      Exit(False);
    U := LowerCase(Trim(U));
    if (U = '') or (U = 'b') then
      Value := Trunc(N)
    else if (U = 'kb') or (U = 'k') then
      Value := Trunc(N * 1024)
    else if (U = 'mb') or (U = 'm') then
      Value := Trunc(N * 1024 * 1024)
    else if (U = 'gb') or (U = 'g') then
      Value := Trunc(N * 1024 * 1024 * 1024)
    else
      Exit(False);
    Result := True;
  end;

  function TryParseDate(const Txt: string; out D: TDateTime): Boolean;
  begin
    Result := TryISO8601ToDate(Txt, D) or TryStrToDate(Txt, D);
  end;

begin
  // 记录含 TArray 管理字段, 逐字段显式初始化, 不用 FillChar 抹引用计数
  SetLength(Result.Masks, 0);
  SetLength(Result.Regexes, 0);
  Result.HasSizeMin := False;
  Result.SizeMinBytes := 0;
  Result.HasSizeMax := False;
  Result.SizeMaxBytes := 0;
  Result.HasTimeAfter := False;
  Result.TimeAfter := 0;
  Result.HasTimeBefore := False;
  Result.TimeBefore := 0;

  // 与 TSyncTask.ParseIgnoreRules 同一合并顺序: 任务级规则 -> 全局规则 -> 出厂默认集
  S := AFilterRules;
  try
    GlobalRules := GetConfig('Sync.GlobalExcludeRules', '');
  except
    GlobalRules := '';
  end;
  if GlobalRules <> '' then
  begin
    if S <> '' then
      S := S + #10 + GlobalRules
    else
      S := GlobalRules;
  end;

  Masks := TList<string>.Create;
  Regexes := TList<TExcludeRegexRule>.Create;
  try
    Parts := S.Split([',', ';', #10, #13], TStringSplitOptions.ExcludeEmpty);
    for S in Parts do
    begin
      Trimmed := Trim(S);
      if Trimmed = '' then
        Continue;

      if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size>') then
      begin
        var Bytes: Int64;
        if ParseSizeToBytes(Trim(Copy(Trimmed, 6, MaxInt)), Bytes) then
        begin
          Result.HasSizeMin := True;
          Result.SizeMinBytes := Bytes;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size<') then
      begin
        var Bytes2: Int64;
        if ParseSizeToBytes(Trim(Copy(Trimmed, 6, MaxInt)), Bytes2) then
        begin
          Result.HasSizeMax := True;
          Result.SizeMaxBytes := Bytes2;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime>') then
      begin
        var D: TDateTime;
        if TryParseDate(Trim(Copy(Trimmed, 7, MaxInt)), D) then
        begin
          Result.HasTimeAfter := True;
          Result.TimeAfter := D;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime<') then
      begin
        var D2: TDateTime;
        if TryParseDate(Trim(Copy(Trimmed, 7, MaxInt)), D2) then
        begin
          Result.HasTimeBefore := True;
          Result.TimeBefore := D2;
          Continue;
        end;
      end
      else if (Length(Trimmed) >= 3) and SameText(Copy(Trimmed, 1, 3), 're:') then
      begin
        Pattern := Trim(Copy(Trimmed, 4, MaxInt));
        if Pattern <> '' then
        begin
          var Rule: TExcludeRegexRule;
          Rule.Pattern := Trimmed;
          try
            Rule.Regex := TRegEx.Create(Pattern, [roIgnoreCase]);
            Regexes.Add(Rule);
          except
            // 非法正则退回掩码语义, 与引擎一致
            Masks.Add(Trimmed);
          end;
        end;
        Continue;
      end;
      Masks.Add(Trimmed);
    end;

    if AUseDefaultExcludes then
      for Pattern in uScanPolicy.GetDefaultExcludePatterns do
        if (Trim(Pattern) <> '') and (Masks.IndexOf(Pattern) < 0) then
          Masks.Add(Pattern);

    Result.Masks := Masks.ToArray;
    Result.Regexes := Regexes.ToArray;
  finally
    Regexes.Free;
    Masks.Free;
  end;
end;

{ 单行 file_states 判死: 与 TSyncTask.ShouldIgnore 同一口径。
  差异点(有意为之): 引擎的 size/mtime 过滤器读磁盘实时值, 而这里只能读
  file_states 行内快照值 —— 文件可能早已不存在(这正是它成为死数据的原因),
  读盘一律失败会导致过滤器静默失效, 口径反而更漂移。 }
function IsFileStateRowExcluded(const ARules: TExcludeRuleSet;
  const AFilePath: string; const AFileSize: Int64;
  const AModifiedTime: TDateTime; out AMatchedRule: string): Boolean;
var
  Rule: TExcludeRegexRule;
  Mask: string;
begin
  AMatchedRule := '';

  for Mask in ARules.Masks do
  begin
    if TFileScanner.MatchesPattern(AFilePath, Mask) then
    begin
      AMatchedRule := Mask;
      Exit(True);
    end;
  end;

  for Rule in ARules.Regexes do
  begin
    if Rule.Regex.IsMatch(AFilePath) or
       Rule.Regex.IsMatch(ExtractFileName(AFilePath)) then
    begin
      AMatchedRule := Rule.Pattern;
      Exit(True);
    end;
  end;

  if ARules.HasSizeMin and (AFileSize < ARules.SizeMinBytes) then
  begin
    AMatchedRule := Format('size>%d', [ARules.SizeMinBytes]);
    Exit(True);
  end;
  if ARules.HasSizeMax and (AFileSize > ARules.SizeMaxBytes) then
  begin
    AMatchedRule := Format('size<%d', [ARules.SizeMaxBytes]);
    Exit(True);
  end;
  if ARules.HasTimeAfter and (AModifiedTime < ARules.TimeAfter) then
  begin
    AMatchedRule := Format('mtime>%s', [FormatDateTime('yyyy-mm-dd', ARules.TimeAfter)]);
    Exit(True);
  end;
  if ARules.HasTimeBefore and (AModifiedTime > ARules.TimeBefore) then
  begin
    AMatchedRule := Format('mtime<%s', [FormatDateTime('yyyy-mm-dd', ARules.TimeBefore)]);
    Exit(True);
  end;

  Result := False;
end;

function TSyncDatabase.PreviewExcludedFileStates(const ATaskID: Integer): TArray<TDeadFileState>;
var
  List: TList<TDeadFileState>;
  Dead: TDeadFileState;
  Context: TUniQueryContext;
  Data: TFDMemTable;
  TaskData: TFDMemTable;
  Rules: TExcludeRuleSet;
  FilterRules: string;
  UseDefaults: Boolean;
  MatchedRule: string;
  TaskId: Integer;
  RowPath: string;
begin
  SetLength(Result, 0);
  List := TList<TDeadFileState>.Create;
  Data := nil;
  TaskData := nil;
  FDatabaseLock.Enter;
  try
    try
      if not Assigned(FConnection) or not FConnection.Connected then
        Exit;

      Context := MakeSQLiteQueryContext(FConnection);

      // 逐任务取规则集: 不同任务的 filter_rules/use_default_excludes 不同,
      // 不能用一个全局规则集套所有行 —— 同一条路径在 A 任务是死数据, 在 B 任务不是。
      if ATaskID > 0 then
        UniDbSelect(
          'SELECT id, filter_rules, use_default_excludes FROM sync_tasks WHERE id = :id',
          BuildIntegerParamJSON('id', ATaskID), TaskData, Context)
      else
        UniDbSelect(
          'SELECT id, filter_rules, use_default_excludes FROM sync_tasks ORDER BY id',
          '{}', TaskData, Context);

      if Assigned(TaskData) then
      begin
        TaskData.First;
        while not TaskData.Eof do
        begin
          TaskId := TaskData.FieldByName('id').AsInteger;
          FilterRules := TaskData.FieldByName('filter_rules').AsString;
          UseDefaults := True;
          if not TaskData.FieldByName('use_default_excludes').IsNull then
            UseDefaults := TaskData.FieldByName('use_default_excludes').AsBoolean;

          Rules := BuildExcludeRuleSet(FilterRules, UseDefaults);
          try
            UniDbSelect(
              'SELECT file_path, file_size, modified_time, sync_status ' +
              'FROM file_states WHERE task_id = :task_id ORDER BY file_path',
              BuildIntegerParamJSON('task_id', TaskId), Data, Context);

            if Assigned(Data) then
            begin
              Data.First;
              while not Data.Eof do
              begin
                RowPath := Data.FieldByName('file_path').AsString;
                if IsFileStateRowExcluded(Rules, RowPath,
                  Data.FieldByName('file_size').AsLargeInt,
                  Data.FieldByName('modified_time').AsDateTime, MatchedRule) then
                begin
                  Dead.TaskID := TaskId;
                  Dead.FilePath := RowPath;
                  Dead.FileSize := Data.FieldByName('file_size').AsLargeInt;
                  Dead.SyncStatus := Data.FieldByName('sync_status').AsString;
                  Dead.MatchedRule := MatchedRule;
                  List.Add(Dead);
                end;
                Data.Next;
              end;
            end;
          finally
            FreeAndNil(Data);
          end;

          TaskData.Next;
        end;
      end;

      Result := List.ToArray;
    except
      on E: Exception do
      begin
        SetLength(Result, 0);
        LogError(TrFmt('Database.PreviewExcludedFileStatesFailedFmt', '预览排除文件状态失败: %s', [E.Message]));
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    TaskData.Free;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.DeleteExcludedFileStates(const ATaskID: Integer): Integer;
var
  Dead: TArray<TDeadFileState>;
  Context: TUniQueryContext;
  Root: TJSONObject;
  Deleted: Integer;
  BatchCount: Integer;
  I: Integer;
begin
  Result := 0;
  // 第一段: 只读预览, 拿到判死清单后才可能发生任何 DELETE
  Dead := PreviewExcludedFileStates(ATaskID);
  if Length(Dead) = 0 then
    Exit;

  // REQ-006: 按 task_id 分批, 每个 task_id 一个事务。失败只回滚该任务批次,
  // 已提交的前序任务不回滚; 删除键是 (task_id, file_path) 双键精确匹配,
  // 因此中断后重跑是幂等的, 不会留半清状态。
  const BATCH_SIZE = 200;
  Deleted := 0;

  FDatabaseLock.Enter;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      Exit;
    if FConnection.InTransaction then
      Exit;

    try
      Context := MakeSQLiteQueryContext(FConnection);
      I := 0;
      while I < Length(Dead) do
      begin
        var BatchTaskId := Dead[I].TaskID;
        BatchCount := 0;
        FConnection.StartTransaction;
        try
          while (I < Length(Dead)) and (Dead[I].TaskID = BatchTaskId) do
          begin
            Root := TJSONObject.Create;
            try
              Root.AddPair('task_id', TJSONNumber.Create(Dead[I].TaskID));
              Root.AddPair('file_path', Dead[I].FilePath);
              UniDbExec(
                'DELETE FROM file_states WHERE task_id = :task_id AND file_path = :file_path',
                Root.ToJSON, Context);
            finally
              Root.Free;
            end;
            Inc(I);
            Inc(BatchCount);
            Inc(Deleted);

            if BatchCount >= BATCH_SIZE then
              Break;
          end;
          FConnection.Commit;
        except
          on E: Exception do
          begin
            if FConnection.InTransaction then
              FConnection.Rollback;
            LogError(TrFmt('Database.DeleteExcludedFileStatesFailedFmt', '删除排除文件状态失败: %s', [E.Message]));
            // 回滚本任务批次后停止: 后续任务依赖同一清单, 不停下会反复撞同一错误
            Deleted := Deleted - BatchCount;
            Break;
          end;
        end;
      end;
    except
      on E: Exception do
      begin
        if FConnection.InTransaction then
          FConnection.Rollback;
        LogError(TrFmt('Database.DeleteExcludedFileStatesFailedFmt', '删除排除文件状态失败: %s', [E.Message]));
        Deleted := 0;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;

  Result := Deleted;
  if Result > 0 then
    LogInfo(Format('DeleteExcludedFileStates: removed %d excluded file_states rows', [Result]));
end;

function TSyncDatabase.GetPendingFiles(const ATaskID: Integer): TArray<TFileState>;
var
  List: TList<TFileState>;
  FileState: TFileState;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TFileState>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, task_id, file_path, file_hash, file_size, ' +
        'modified_time, last_sync_time, sync_status, ' +
        'exists_in_source, exists_in_target ' +
        'FROM file_states WHERE task_id = :task_id AND sync_status = ''pending'' ' +
        'ORDER BY file_path',
        BuildIntegerParamJSON('task_id', ATaskID), Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadFileStateFromDataSet(Data, FileState);
          List.Add(FileState);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError('GetPendingFiles failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.GetConflictFiles(const ATaskID: Integer): TArray<TFileState>;
var
  List: TList<TFileState>;
  FileState: TFileState;
  Context: TUniQueryContext;
  Data: TFDMemTable;
begin
  SetLength(Result, 0);
  List := TList<TFileState>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT id, task_id, file_path, file_hash, file_size, ' +
        'modified_time, last_sync_time, sync_status, ' +
        'exists_in_source, exists_in_target ' +
        'FROM file_states WHERE task_id = :task_id AND sync_status = ''conflict'' ' +
        'ORDER BY file_path',
        BuildIntegerParamJSON('task_id', ATaskID), Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          LoadFileStateFromDataSet(Data, FileState);
          List.Add(FileState);
          Data.Next;
        end;
      end;
      Result := List.ToArray;
    except
      on E: Exception do
      begin
        LogError('GetConflictFiles failed: ' + E.Message);
        raise;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
    List.Free;
  end;
end;

function TSyncDatabase.BatchUpdateFileStates(const AStates: TArray<TFileState>): Boolean;
var
  Context: TUniQueryContext;
begin
  Result := False;
  if Length(AStates) = 0 then Exit(True);

  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbRunInTx(Context,
        procedure
        var
          I: Integer;
        begin
          for I := 0 to High(AStates) do
            UniDbExec(
              'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, ' +
              'file_size, modified_time, last_sync_time, sync_status, ' +
              'exists_in_source, exists_in_target, updated_at) ' +
              'VALUES (:task_id, :file_path, :file_hash, :file_size, ' +
              ':modified_time, :last_sync_time, :sync_status, ' +
              ':exists_in_source, :exists_in_target, CURRENT_TIMESTAMP)',
              BuildFileStateParamsJSON(AStates[I]), Context);
        end);
      Result := True;
      LogInfo(Format('BatchUpdateFileStates: Updated %d records', [Length(AStates)]));
    except
      on E: Exception do
      begin
        LogError('BatchUpdateFileStates failed: ' + E.Message);
        raise EDatabaseException.Create('BatchUpdateFileStates failed: ' + E.Message);
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetFileStateCount(const ATaskID: Integer): Integer;
var
  Context: TUniQueryContext;
  V: Variant;
begin
  Result := 0;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      V := UniDbScalar(
        'SELECT COUNT(*) FROM file_states WHERE task_id = :task_id',
        BuildIntegerParamJSON('task_id', ATaskID), Context);
      if not VarIsNull(V) then
        Result := V;
    except
      on E: Exception do
      begin
        LogError('GetFileStateCount failed: ' + E.Message);
        Result := 0;
      end;
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.GetFileStateMap(
  const ATaskID: Integer): TDictionary<string, TFileStateCache>;
var
  Context: TUniQueryContext;
  Data: TFDMemTable;
  FileState: TFileStateCache;
  FilePath: string;
begin
  Result := TDictionary<string, TFileStateCache>.Create;
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      UniDbSelect(
        'SELECT file_path, file_size, modified_time, sync_status ' +
        'FROM file_states WHERE task_id = :task_id',
        BuildIntegerParamJSON('task_id', ATaskID), Data, Context);
      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          FilePath := Data.FieldByName('file_path').AsString;
          FileState.FileSize := Data.FieldByName('file_size').AsLargeInt;
          FileState.ModifiedTime := Data.FieldByName('modified_time').AsDateTime;
          FileState.IsSynced := SameText(Data.FieldByName('sync_status').AsString, 'synced');
          // 保留原大小写 path 供 deleted 事件还原 (dictionary Key 已 ToLower, 否则丢失大小写)
          FileState.FilePath := FilePath;
          Result.AddOrSetValue(FilePath.ToLower, FileState);
          Data.Next;
        end;
      end;
    except
      on E: Exception do
      begin
        LogError('GetFileStateMap failed: ' + E.Message);
        FreeAndNil(Result);
        Result := TDictionary<string, TFileStateCache>.Create;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
  end;
end;

function TSyncDatabase.GetFileState(const ATaskID: Integer; const AFilePath: string;
  out AFileState: TFileStateCache): Boolean;
var
  Context: TUniQueryContext;
  Root: TJSONObject;
  Data: TFDMemTable;
  FilePath: string;
begin
  // 缺陷F 流式点查: ScanOnly 在基线超量不预加载时, 每个 walked 文件查单条走唯一索引。
  //   锁仅持于本次单行查询 (毫秒级), 不跨整个 walk → 不堵并发 DB 访问。
  //   大小写: file_states.file_path 列存原大小写, 索引 BINARY → AFilePath 必须原大小写
  //   精确匹配。Windows 大小写被改过的跨会话情形可能 miss (见 ScanOnly 缺陷F 注释)。
  Result := False;
  AFileState := Default(TFileStateCache);
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      Root := TJSONObject.Create;
      try
        Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
        Root.AddPair('file_path', AFilePath);
        UniDbSelect(
          'SELECT file_path, file_size, modified_time, sync_status ' +
          'FROM file_states WHERE task_id = :task_id AND file_path = :file_path',
          Root.ToJSON, Data, Context);
      finally
        Root.Free;
      end;
      if Assigned(Data) and (not Data.Eof) then
      begin
        FilePath := Data.FieldByName('file_path').AsString;
        AFileState.FilePath := FilePath;   // 保留原大小写 (与 GetFileStateMap 同约定)
        AFileState.FileSize := Data.FieldByName('file_size').AsLargeInt;
        AFileState.ModifiedTime := Data.FieldByName('modified_time').AsDateTime;
        AFileState.IsSynced := SameText(Data.FieldByName('sync_status').AsString, 'synced');
        Result := True;
      end;
    except
      on E: Exception do
      begin
        LogError('GetFileState failed: ' + E.Message);
        Result := False;
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
  end;
end;

function TSyncDatabase.GetFileStatePathsPaged(const ATaskID, ALimit: Integer;
  const ALastPath: string): TArray<string>;
var
  Context: TUniQueryContext;
  Root: TJSONObject;
  Data: TFDMemTable;
  Count: Integer;
begin
  // 缺陷F deleted 流式检测: file_states 表按 file_path 严格升序 keyset 分页拉原始大小写
  //   file_path 列 (覆盖索引 idx_file_states_path (task_id, file_path) 无额外 IO)。锁仅
  //   持于本次取页 → 上层 ScanOnly 在页间可释放, 不长持锁堵 DB。空数组 = 末页/无该任务。
  SetLength(Result, 0);
  Data := nil;
  FDatabaseLock.Enter;
  try
    try
      Context := MakeSQLiteQueryContext(FConnection);
      Root := TJSONObject.Create;
      try
        Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
        Root.AddPair('last_path', ALastPath);          // 严格 > 下界 (空串 = 首页从头)
        Root.AddPair('limit', TJSONNumber.Create(ALimit));
        UniDbSelect(
          'SELECT file_path FROM file_states ' +
          'WHERE task_id = :task_id AND file_path > :last_path ' +
          'ORDER BY file_path LIMIT :limit',
          Root.ToJSON, Data, Context);
      finally
        Root.Free;
      end;
      if Assigned(Data) then
      begin
        Data.First;
        Count := 0;
        while not Data.Eof do
        begin
          SetLength(Result, Count + 1);
          Result[Count] := Data.FieldByName('file_path').AsString;
          Inc(Count);
          Data.Next;
        end;
      end;
    except
      on E: Exception do
      begin
        LogError('GetFileStatePathsPaged failed: ' + E.Message);
        SetLength(Result, 0);
      end;
    end;
  finally
    FDatabaseLock.Leave;
    Data.Free;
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
  Context: TUniQueryContext;
  V: Variant;
  Count: Integer;
begin
  try
    LogDebug('CreateDefaultPresets: Creating default presets...');

    Context := MakeSQLiteQueryContext(FConnection);
    V := UniDbScalar(
      'SELECT COUNT(*) FROM sync_presets WHERE is_system = 1',
      '', Context);
    if not VarIsNull(V) then
      Count := V
    else
      Count := 0;

    if Count > 0 then
    begin
      LogDebug('CreateDefaultPresets: System presets already exist');
      Exit;
    end;

    // 创建基础同步预设
    Preset.Name := Tr('Presets.BasicSyncName', '基础文件同步');
    Preset.Description := Tr('Presets.BasicSyncDesc', '基本的文件同步设置，适用于大多数场景');
    Preset.FilterRules := '{"include":["*"],"exclude":[]}';
    Preset.ConflictStrategy := csSourcePriority;
    Preset.IsSystem := True;

    if CreatePresetInternal(Preset) > 0 then
      LogDebug('CreateDefaultPresets: Created basic sync preset');

    // 创建图片同步预设
    Preset.Name := Tr('Presets.ImageSyncName', '图片同步');
    Preset.Description := Tr('Presets.ImageSyncDesc', '专门用于图片文件同步的设置');
    Preset.FilterRules := '{"include":["*.jpg","*.jpeg","*.png","*.gif","*.bmp","*.tiff"],"exclude":[]}';
    Preset.ConflictStrategy := csNewerPriority;
    Preset.IsSystem := True;

    if CreatePresetInternal(Preset) > 0 then
      LogDebug('CreateDefaultPresets: Created image sync preset');

    // 创建文档同步预设
    Preset.Name := Tr('Presets.DocumentSyncName', '文档同步');
    Preset.Description := Tr('Presets.DocumentSyncDesc', '文档文件同步设置，排除临时文件');
    Preset.FilterRules := '{"include":["*.doc","*.docx","*.pdf","*.txt","*.rtf"],"exclude":["*.tmp","*.temp","~$*"]}';
    Preset.ConflictStrategy := csNewerPriority;
    Preset.IsSystem := True;

    if CreatePresetInternal(Preset) > 0 then
      LogDebug('CreateDefaultPresets: Created document sync preset');

    LogDebug('CreateDefaultPresets: Default presets creation completed');

  except
    on E: Exception do
    begin
      LogDebug('CreateDefaultPresets: Exception: ' + E.Message);
      LogError(TrFmt('Database.CreateDefaultPresetsFailedFmt', '创建默认预设失败: %s', [E.Message]));
    end;
  end;
end;

procedure TSyncDatabase.BeginTransaction;
begin
  FDatabaseLock.Enter;
  try
    if not Assigned(FConnection) or not FConnection.Connected then
      raise Exception.Create(Tr('Database.NotConnected', '数据库未连接'));
    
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

function TSyncDatabase.VacuumDatabase: Boolean;
begin
  Result := False;
  FDatabaseLock.Enter;
  try
    if not Assigned(FConnection) or not FConnection.Connected then Exit;
    if FConnection.InTransaction then Exit;
    try
      FConnection.ExecSQL('VACUUM');
      Result := True;
      LogInfo('VacuumDatabase: SQLite vacuum completed successfully');
    except
      on E: Exception do
        LogError('VacuumDatabase failed: ' + E.Message);
    end;
  finally
    FDatabaseLock.Leave;
  end;
end;

function TSyncDatabase.CleanupStaleRecords(DaysOld: Integer = 30): Integer;
var
  CutoffDate: string;
  CntRecycle, CntHistory, CntRetries: Integer;
begin
  Result := 0;
  FDatabaseLock.Enter;
  try
    if not Assigned(FConnection) or not FConnection.Connected then Exit;
    CutoffDate := FormatDateTime('yyyy-mm-dd hh:nn:ss', IncDay(Now, -DaysOld));
    try
      CntRecycle := FConnection.ExecSQL(
        'DELETE FROM recycle_items WHERE is_purged = 1 AND scheduled_purge < :cutoff',
        [CutoffDate]);
      Inc(Result, CntRecycle);
    except
    end;
    try
      CntHistory := FConnection.ExecSQL(
        'DELETE FROM sync_history WHERE start_time < :cutoff',
        [CutoffDate]);
      Inc(Result, CntHistory);
    except
    end;
    try
      CntRetries := FConnection.ExecSQL(
        'DELETE FROM failed_file_retries WHERE (is_resolved = 1 OR is_archived = 1) AND updated_at < :cutoff',
        [CutoffDate]);
      Inc(Result, CntRetries);
    except
    end;
    LogInfo(Format('CleanupStaleRecords: Purged %d stale records older than %d days', [Result, DaysOld]));
  finally
    FDatabaseLock.Leave;
  end;
end;

end.
