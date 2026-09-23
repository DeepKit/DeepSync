unit uTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Generics.Defaults, System.IOUtils,
  System.JSON, System.SyncObjs,
  uNewLocalTaskForm, uNewRemoteTaskForm, uNewCloudTaskForm, uSyncthingModels, uSyncthingAPI,
  uSyncthingProcess, uSyncEngine, uSyncDatabase, uCloudStorageInterface;

type
  TOmniTaskType = (ottLocal, ottRemote, ottCloud);
  TOmniTaskStatus = (otsIdle, otsRunning, otsPaused, otsError, otsComplete);
  TOmniTaskRuntimePhase = (otrpNone, otrpPreparing, otrpWatchingAndScanning);
  
  TOmniTask = class
  private
    FID: string;
    FTaskType: TOmniTaskType;
    FName: string;
    FSourcePath: string;
    FTargetPath: string;
    FStatus: TOmniTaskStatus;
    FProgress: Single;
    FCurrentFile: string;
    FEnabled: Boolean;
    FAutoResume: Boolean;
    FLastSync: TDateTime;
    FRuntimePhase: TOmniTaskRuntimePhase;
    FLocalTaskData: TLocalTaskData;
    FRemoteTaskData: TRemoteTaskData;
    FCloudTaskData: TCloudTaskData;
    FWatcherHealthText: string;
  public
    property ID: string read FID write FID;
    property TaskType: TOmniTaskType read FTaskType write FTaskType;
    property Name: string read FName write FName;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    property Status: TOmniTaskStatus read FStatus write FStatus;
    property Progress: Single read FProgress write FProgress;
    property CurrentFile: string read FCurrentFile write FCurrentFile;
    property Enabled: Boolean read FEnabled write FEnabled;
    property AutoResume: Boolean read FAutoResume write FAutoResume;
    property LastSync: TDateTime read FLastSync write FLastSync;
    property RuntimePhase: TOmniTaskRuntimePhase read FRuntimePhase write FRuntimePhase;
    property LocalTaskData: TLocalTaskData read FLocalTaskData write FLocalTaskData;
    property RemoteTaskData: TRemoteTaskData read FRemoteTaskData write FRemoteTaskData;
    property CloudTaskData: TCloudTaskData read FCloudTaskData write FCloudTaskData;
    property WatcherHealthText: string read FWatcherHealthText write FWatcherHealthText;
  end;
  
  TTaskChangeEvent = procedure(Sender: TObject; Task: TOmniTask) of object;
  TTaskProgressEvent = procedure(Sender: TObject; Task: TOmniTask; Progress: Single; const CurrentFile: string) of object;
  TLogEvent = procedure(Sender: TObject; const Message: string; Level: Integer) of object;
  
  // 进度回调辅助类 - 用于将匿名过程包装为 TSyncProgressEvent
  TSyncProgressHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskID: string;
    FLastUpdateTime: Cardinal;  // 上次更新时间
    FLastPercent: Single;       // 上次进度百分比
    procedure HandleProgress(const P: uSyncEngine.TSyncProgress);
  public
    constructor Create(ATaskManager: TObject; const ATaskID: string);
  end;
  
  // 完成回调辅助类 - 用于将同步完成事件转发到 UI 日志
  TSyncCompleteHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskID: string;
    FTaskName: string;
    procedure HandleComplete(Success: Boolean; const Msg: string);
  public
    constructor Create(ATaskManager: TObject; const ATaskID, ATaskName: string);
  end;
  
  // 日志回调辅助类 - 用于将同步引擎文件级日志转发到 UI
  TSyncLogHelper = class
  private
    FTaskManager: TObject;  // TTaskManager
    FTaskName: string;
    procedure HandleLog(const Msg: string; Level: Integer);
  public
    constructor Create(ATaskManager: TObject; const ATaskName: string);
  end;
  
  TTaskManager = class
  private
    FLocalTasks: TObjectList<TOmniTask>;
    FRemoteTasks: TObjectList<TOmniTask>;
    FCloudTasks: TObjectList<TOmniTask>;
    FSyncEngine: TSyncEngine;
    FSyncDatabase: TSyncDatabase;
    FSyncthingProcess: TSyncthingProcess;
    FSyncthingAPI: TSyncthingAPI;
    FSyncthingWarmupThread: TThread;
    FSyncthingConnectLock: TCriticalSection;
    FDataPath: string;
    FRunningTaskIDs: TList<string>;
    FCancelTokens: TDictionary<string, TEvent>;  // 取消令牌
    FLocalWorkerThreads: TDictionary<string, TThread>;  // 本地任务后台线程
    FRealtimeEngines: TDictionary<string, uSyncEngine.TSyncTask>;  // 实时同步引擎
    FRealtimeDatabases: TDictionary<string, TSyncDatabase>;  // 实时同步数据库连接
    FProgressHelpers: TObjectDictionary<string, TSyncProgressHelper>;  // 进度回调辅助类
    FCompleteHelpers: TObjectDictionary<string, TSyncCompleteHelper>;  // 完成回调辅助类
    FLogHelpers: TObjectDictionary<string, TSyncLogHelper>;  // 日志回调辅助类
    FDispatchLogOnMainThread: Boolean;
    FIsDestroying: Boolean;
    FRealtimeStartupScanLock: TCriticalSection;
    FRealtimeStartupScanActive: Integer;
    FMaxConcurrentRealtimeStartupScans: Integer;
    FRealtimeStartupScanDelayMs: Cardinal;
    FLastSyncthingDeviceListError: string;
    FLastSyncthingDeviceListErrorTick: UInt64;
    FOnTaskAdded: TTaskChangeEvent;
    FOnTaskRemoved: TTaskChangeEvent;
    FOnTaskUpdated: TTaskChangeEvent;
    FOnTaskProgress: TTaskProgressEvent;
    FOnLog: TLogEvent;
    
    procedure LoadLocalTasks;                // 从 DataDB 加载
    procedure SaveLocalTasks;                // 兼容旧调用，现为 no-op（任务持久化由 DataDB 负责）
    procedure LoadRemoteTasks;               // 从 Syncthing 配置/API 还原
    procedure LoadCloudTasks;                // 从 DataDB 加载
    procedure SaveCloudTasks;                // 持久化到 DataDB
    function BuildCloudTaskPayloadJSON(const ATask: TOmniTask): string;
    function TryApplyCloudTaskPayloadJSON(ATask: TOmniTask; const APayloadJSON: string): Boolean;
    function BuildCloudTaskRecord(const ATask: TOmniTask): uSyncDatabase.TCloudTaskRecord;
    function GenerateTaskID: string;
    procedure DoLog(const AMessage: string; ALevel: Integer = 0);
    procedure DoLogSync(const AMessage: string; ALevel: Integer);
    procedure DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
    function GetDefaultSyncthingConfigPath: string;
    procedure SeedSyncthingConfigIfNeeded(const ATargetConfigPath: string);
    function EnsureSyncthingApiReady: Boolean;
    function EnsureSyncthingConnected: Boolean;
    function EnsureSyncthingProcessReady: Boolean;
    function LoadSyncthingDevicesFromConfig: TObjectList<TSTDevice>;
    function GetConfigSyncthingLocalDeviceID: string;
    procedure HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);
    procedure HandleSyncthingError(Sender: TObject; const AError: string);
    procedure RecordTaskMRU(Task: TOmniTask);
    procedure ReleaseLocalWorkerThread(const TaskID: string; AThread: TThread);
    procedure ReleaseSyncthingWarmupThread;
    procedure RefreshRemoteTasksFromSyncthing;
    function WaitForRealtimeStartupScanSlot(const ACancelEvent: TEvent): Boolean;
    procedure ReleaseRealtimeStartupScanSlot;
    function WaitForCancelableDelay(const ACancelEvent: TEvent; ADelayMs: Cardinal): Boolean;
    procedure LogSyncthingDeviceListErrorThrottled(const ADetail: string);
    function GetLegacyLocalTaskRuntimeStatePath: string;
    procedure MigrateLegacyLocalTaskRuntimeState;
    function BuildLocalTaskSignature(const Data: TLocalTaskData): string;
    function FindDuplicateLocalTask(const Data: TLocalTaskData; const IgnoreTaskID: string = ''): TOmniTask;
    procedure SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
    function ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
  public
    constructor Create(const ADataPath: string;
      ADeferSyncthingBootstrap: Boolean = False);
    destructor Destroy; override;
    procedure BeginShutdown;                 // 快速关闭：仅发送取消信号
    procedure WarmupSyncthing;
    procedure RestorePersistedLocalTasks;
    
    function AddLocalTask(const Data: TLocalTaskData): TOmniTask;
    function UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
    function DeleteLocalTask(const TaskID: string): Boolean;
    procedure StartLocalTask(const TaskID: string);
    procedure StopLocalTask(const TaskID: string);
    
    function AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
    function UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
    function DeleteRemoteTask(const TaskID: string): Boolean;
    procedure StartRemoteTask(const TaskID: string);
    procedure StopRemoteTask(const TaskID: string);
    
    function AddCloudTask(const Data: TCloudTaskData): TOmniTask;
    function UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
    function DeleteCloudTask(const TaskID: string): Boolean;
    procedure StartCloudTask(const TaskID: string);
    procedure StopCloudTask(const TaskID: string);
    
    function GetSyncthingDevices: TArray<TSTDevice>;
    function AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
    function RemoveSyncthingDevice(const ADeviceID: string): Boolean;
    function GetSyncthingDeviceList: TObjectList<TSTDevice>;
    function GetSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
    function GetSyncthingLocalDeviceID: string;
    function IsSyncthingProcessRunning: Boolean;
    procedure ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string = '');
    
    function GetLocalTasks: TArray<TOmniTask>;
    function GetRemoteTasks: TArray<TOmniTask>;
    function GetRemoteTasksSnapshot: TArray<TOmniTask>;
    function GetCloudTasks: TArray<TOmniTask>;
    function GetAllTasks: TArray<TOmniTask>;
    function GetTaskByID(const TaskID: string): TOmniTask;
    
    function GetRunningCount: Integer;
    function GetPausedCount: Integer;
    function GetTotalTaskCount: Integer;
    function IsTaskRunning(const TaskID: string): Boolean;
    procedure CancelTask(const TaskID: string);
    function IsSyncthingInstalled: Boolean;
    function GetSyncthingPath: string;
    function GetSyncthingStatusDetail: string;

    property OnTaskAdded: TTaskChangeEvent read FOnTaskAdded write FOnTaskAdded;
    property OnTaskRemoved: TTaskChangeEvent read FOnTaskRemoved write FOnTaskRemoved;
    property OnTaskUpdated: TTaskChangeEvent read FOnTaskUpdated write FOnTaskUpdated;
    property OnTaskProgress: TTaskProgressEvent read FOnTaskProgress write FOnTaskProgress;
    property OnLog: TLogEvent read FOnLog write FOnLog;
    property DispatchLogOnMainThread: Boolean read FDispatchLogOnMainThread write FDispatchLogOnMainThread;
    property SyncthingAPI: TSyncthingAPI read FSyncthingAPI;
  end;

implementation

uses
  System.DateUtils,
  System.Math,
  System.Hash,
  System.NetEncoding,
  System.RegularExpressions,
  System.Variants,
  Xml.XMLDoc,
  Xml.XMLIntf,
  DeepBase.Manager,
  DeepBase.Config,
  DeepBase.i18n,
  DeepBase.Security,
  DeepBase.MRU,
  uAppConfig,
  uAliyunDriveClient,
  uOneDriveClient,
  uBaiduPanClient,
  uGoogleDriveClient,
  uCloudStorageFactory,
  uS3Client,
  uS3SyncProvider,
  uConflictResolveForm,
  uStoragePaths;


const
  DATA_SUBDIR = 'data';

function GetTaskManagerTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function GetSyncthingFailureDetails(const AProcess: TSyncthingProcess;
  const AApi: TSyncthingAPI): string;
begin
  Result := '';
  if Assigned(AProcess) and (Trim(AProcess.LastError) <> '') then
    Exit(Trim(AProcess.LastError));
  if Assigned(AApi) and (Trim(AApi.LastError) <> '') then
    Exit(Trim(AApi.LastError));
end;

{ TSyncProgressHelper }

constructor TSyncProgressHelper.Create(ATaskManager: TObject; const ATaskID: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskID := ATaskID;
  FLastUpdateTime := 0;
  FLastPercent := -1;
end;

procedure TSyncProgressHelper.HandleProgress(const P: uSyncEngine.TSyncProgress);
var
  Mgr: TTaskManager;
  ProgressTask: TOmniTask;
  CurrentTime: Cardinal;
  ShouldUpdate: Boolean;
  QueueOwner: TThread;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;
  
  // 节流：每 200ms 或进度变化超过 2% 才更新 UI
  CurrentTime := TThread.GetTickCount;
  ShouldUpdate := (CurrentTime - FLastUpdateTime >= 200) or  // 时间间隔
                  (Abs(P.Percent - FLastPercent) >= 2) or    // 进度变化
                  (P.Percent >= 100);                        // 完成时必须更新
  
  if not ShouldUpdate then Exit;
  
  FLastUpdateTime := CurrentTime;
  FLastPercent := P.Percent;

  if not Mgr.FDispatchLogOnMainThread then
  begin
    ProgressTask := Mgr.GetTaskByID(FTaskID);
    if Assigned(ProgressTask) then
    begin
      ProgressTask.FProgress := P.Percent;
      ProgressTask.FCurrentFile := P.CurrentFile;
      if Assigned(Mgr.FOnTaskUpdated) then
        Mgr.FOnTaskUpdated(Mgr, ProgressTask);
    end;
    Exit;
  end;

  QueueOwner := TThread.CurrentThread;
  TThread.Queue(QueueOwner,
    procedure
    begin
      if Mgr.FIsDestroying then Exit;
      ProgressTask := Mgr.GetTaskByID(FTaskID);
      if Assigned(ProgressTask) then
      begin
        ProgressTask.FProgress := P.Percent;
        ProgressTask.FCurrentFile := P.CurrentFile;
        if Assigned(Mgr.FOnTaskUpdated) then
          Mgr.FOnTaskUpdated(Mgr, ProgressTask);
      end;
    end);
end;

{ TSyncCompleteHelper }

constructor TSyncCompleteHelper.Create(ATaskManager: TObject; const ATaskID, ATaskName: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskID := ATaskID;
  FTaskName := ATaskName;
end;

procedure TSyncCompleteHelper.HandleComplete(Success: Boolean; const Msg: string);
var
  Mgr: TTaskManager;
  LogLevel: Integer;
  ProgressTask: TOmniTask;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;

  ProgressTask := Mgr.GetTaskByID(FTaskID);
  if Assigned(ProgressTask) then
  begin
    ProgressTask.FCurrentFile := '';
    if Success then
    begin
      ProgressTask.FProgress := 100;
      ProgressTask.FLastSync := Now;
    end;
    if Assigned(Mgr.FOnTaskUpdated) then
    begin
      if Mgr.FDispatchLogOnMainThread then
        TThread.Queue(nil,
          procedure
          begin
            if not Mgr.FIsDestroying and Assigned(Mgr.FOnTaskUpdated) then
              Mgr.FOnTaskUpdated(Mgr, ProgressTask);
          end)
      else
        Mgr.FOnTaskUpdated(Mgr, ProgressTask);
    end;
  end;

  if Success then
    LogLevel := 0
  else
    LogLevel := 2;

  // 记录同步结果到 UI 日志
  if Msg <> '' then
    Mgr.DoLog(Format('[%s] %s', [FTaskName, Msg]), LogLevel)
  else if Success then
    Mgr.DoLog(TFmt('TaskManager.Core.SyncCompleted', [FTaskName]), 0)
  else
    Mgr.DoLog(TFmt('TaskManager.Core.SyncFailed', [FTaskName]), 2);
end;

{ TSyncLogHelper }

constructor TSyncLogHelper.Create(ATaskManager: TObject; const ATaskName: string);
begin
  inherited Create;
  FTaskManager := ATaskManager;
  FTaskName := ATaskName;
end;

procedure TSyncLogHelper.HandleLog(const Msg: string; Level: Integer);
var
  Mgr: TTaskManager;
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;
  // OnLog 从后台线程调用，需要转发到主线程
  Mgr.DoLogSync(Format('[%s] %s', [FTaskName, Msg]), Level);
end;

function IsPathNested(const Path1, Path2: string): Boolean;
var
  P1, P2: string;
begin
  P1 := IncludeTrailingPathDelimiter(LowerCase(Path1));
  P2 := IncludeTrailingPathDelimiter(LowerCase(Path2));
  Result := (P1 = P2) or P1.StartsWith(P2) or P2.StartsWith(P1);
end;

function NormalizeTaskPath(const APath: string): string;
begin
  Result := Trim(APath);
  if Result = '' then
    Exit('');

  Result := StringReplace(Result, '/', PathDelim, [rfReplaceAll]);
  Result := ExcludeTrailingPathDelimiter(TPath.GetFullPath(Result));
  Result := AnsiLowerCase(Result);
end;

// 加密字符串并返回 Base64 编码
function EncryptCredential(const APlainText: string): string;
var
  EncBytes: TBytes;
begin
  if APlainText = '' then
    Exit('');
  try
    EncBytes := ProtectStringDpapi(APlainText);
    Result := TNetEncoding.Base64.EncodeBytesToString(EncBytes);
  except
    Result := APlainText;  // 加密失败则保留原文
  end;
end;

// 解密 Base64 编码的字符串
function DecryptCredential(const AEncrypted: string): string;
var
  EncBytes: TBytes;
begin
  if AEncrypted = '' then
    Exit('');
  try
    // 尝试 Base64 解码
    EncBytes := TNetEncoding.Base64.DecodeStringToBytes(AEncrypted);
    if Length(EncBytes) > 0 then
      Result := UnprotectStringDpapi(EncBytes)
    else
      Result := AEncrypted;  // 不是有效 Base64，可能是旧版明文
  except
    // 解密失败或不是 DPAPI 格式，假定为旧版明文存储
    Result := AEncrypted;
  end;
end;

// 检查字符串是否是加密格式（Base64 编码的 DPAPI 数据）
function IsEncryptedCredential(const AValue: string): Boolean;
begin
  // DPAPI 加密后的 Base64 通常以特定模式开头，但最可靠的是尝试解密
  // 简单检查：如果符合 Base64 格式且较长，可能是加密的
  Result := (Length(AValue) > 100) and TRegEx.IsMatch(AValue, '^[A-Za-z0-9+/=]+$');
end;

// 计算文件 MD5 哈希（用于与 S3 ETag 比对）
function ComputeFileMD5(const AFilePath: string): string;
var
  FileStream: TFileStream;
  Hash: THashMD5;
  Buffer: TBytes;
  BytesRead: Integer;
begin
  Result := '';
  if not TFile.Exists(AFilePath) then Exit;
  try
    FileStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
    try
      Hash := THashMD5.Create;
      SetLength(Buffer, 65536);  // 64KB 缓冲区
      repeat
        BytesRead := FileStream.Read(Buffer[0], Length(Buffer));
        if BytesRead > 0 then
          Hash.Update(Buffer, BytesRead);
      until BytesRead = 0;
      Result := Hash.HashAsString.ToLower;
    finally
      FileStream.Free;
    end;
  except
    Result := '';
  end;
end;

// 比较本地文件 MD5 与 S3 ETag 是否一致
// S3 ETag 格式为 "d41d8cd9..."（带引号）或 d41d8cd9...（不带引号）
function IsFileMatchingETag(const AFilePath, AETag: string): Boolean;
var
  LocalMD5, CleanETag: string;
begin
  Result := False;
  if not TFile.Exists(AFilePath) then Exit;
  
  // 移除 ETag 中的引号
  CleanETag := AETag;
  if CleanETag.StartsWith('"') then CleanETag := CleanETag.Substring(1);
  if CleanETag.EndsWith('"') then CleanETag := CleanETag.Substring(0, CleanETag.Length - 1);
  
  // 分片上传的文件 ETag 包含 "-N"，无法比对
  if CleanETag.Contains('-') then Exit;
  
  LocalMD5 := ComputeFileMD5(AFilePath);
  Result := SameText(LocalMD5, CleanETag);
end;

// 根据文件类型生成过滤规则（包含模式，以分号分隔）
function GetFileCategoryFilter(FileCategory: Integer): string;
begin
  case FileCategory of
    1: // 图片文件
      Result := '*.jpg;*.jpeg;*.png;*.gif;*.bmp;*.tiff;*.webp;*.svg;*.ico;*.raw;*.psd';
    2: // 音乐文件
      Result := '*.mp3;*.wav;*.flac;*.aac;*.ogg;*.wma;*.m4a;*.aiff';
    3: // 视频文件
      Result := '*.mp4;*.avi;*.mkv;*.mov;*.wmv;*.flv;*.webm;*.m4v;*.mpeg';
    4: // 文档文件
      Result := '*.doc;*.docx;*.xls;*.xlsx;*.ppt;*.pptx;*.pdf;*.txt;*.rtf;*.odt;*.ods;*.odp';
    5: // 代码项目 (IncludeAll, 排除常见编译产物)
      Result := '';
  else
    Result := '';  // 自定义/所有文件
  end;
end;

// 根据文件类型生成忽略规则（排除模式）
function GetFileCategoryIgnore(FileCategory: Integer): string;
begin
  case FileCategory of
    5: // 代码项目 - 排除编译产物和常见缓存
      Result := '*.exe;*.dll;*.obj;*.o;*.pdb;*.dcu;*.res;__pycache__;node_modules;.git;.svn;*.pyc;*.class;bin;obj;Debug;Release';
  else
    Result := '';
  end;
end;

function CompareOmniTaskRefs(const Left, Right: TOmniTask): Integer;
var
  L, R: NativeInt;
begin
  L := NativeInt(Left);
  R := NativeInt(Right);
  if L < R then
    Exit(-1);
  if L > R then
    Exit(1);
  Result := 0;
end;

constructor TTaskManager.Create(const ADataPath: string;
  ADeferSyncthingBootstrap: Boolean);
const
  TASKMANAGER_DB_CONNECT_RETRY_COUNT = 8;
  TASKMANAGER_DB_CONNECT_RETRY_DELAY_MS = 200;
var
  DBPath: string;
  RelDbPath: string;
  NormalizedRelDbPath: string;
  OldDBPath: string;
  DataDir: string;
  NormalizedExplicitDataDir: string;
  NormalizedDeepBaseDataDir: string;
  DefaultSyncthingConfigPath: string;
  ConfiguredSyncthingPath: string;
  ConfiguredSyncthingConfigPath: string;
  ConfiguredSyncthingBaseURL: string;
  UseManagedSyncthingConfig: Boolean;
  UB: TDeepBaseManager;
  InitStage: string;
  TaskComparer: IComparer<TOmniTask>;
  ConnectAttempt: Integer;
  Connected: Boolean;
  UseExplicitDataPath: Boolean;
  ShouldBootstrapSyncthing: Boolean;
begin
  inherited Create;
  InitStage := 'collections';
  try
    // Use explicit comparer to avoid relying on generic default comparer bootstrap timing.
    TaskComparer := TComparer<TOmniTask>.Construct(CompareOmniTaskRefs);
    FLocalTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FRemoteTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FCloudTasks := TObjectList<TOmniTask>.Create(TaskComparer, True);
    FRunningTaskIDs := TList<string>.Create;
    FCancelTokens := TDictionary<string, TEvent>.Create;
    FLocalWorkerThreads := TDictionary<string, TThread>.Create;
    FRealtimeEngines := TDictionary<string, uSyncEngine.TSyncTask>.Create;
    FRealtimeDatabases := TDictionary<string, TSyncDatabase>.Create;
    FProgressHelpers := TObjectDictionary<string, TSyncProgressHelper>.Create([doOwnsValues]);
    FCompleteHelpers := TObjectDictionary<string, TSyncCompleteHelper>.Create([doOwnsValues]);
    FLogHelpers := TObjectDictionary<string, TSyncLogHelper>.Create([doOwnsValues]);
    FDispatchLogOnMainThread := True;
    FIsDestroying := False;
    FRealtimeStartupScanLock := TCriticalSection.Create;
    FRealtimeStartupScanActive := 0;
    FMaxConcurrentRealtimeStartupScans := EnsureRange(
      GetConfigInt('Sync.RealtimeStartupScanMaxConcurrent', 1), 1, 4);
    FRealtimeStartupScanDelayMs := Cardinal(Max(
      0, GetConfigInt('Sync.RealtimeStartupScanDelayMs', 1500)));
    FLastSyncthingDeviceListError := '';
    FLastSyncthingDeviceListErrorTick := 0;
    FSyncthingWarmupThread := nil;

    InitStage := 'resolve-db-path';
    // 优先走 DeepBase 配置；若 DeepBase 未初始化，则回退到 ADataPath（便于测试与独立运行）
    UB := DeepBase.Manager.DeepBase;
    NormalizedExplicitDataDir := NormalizeDirectoryPath(ADataPath);
    NormalizedDeepBaseDataDir := '';
    if Assigned(UB) and UB.IsInitialized then
      NormalizedDeepBaseDataDir := NormalizeDirectoryPath(ResolveDataDirectory(UB.RootPath));
    UseExplicitDataPath := (NormalizedExplicitDataDir <> '') and
      ((NormalizedDeepBaseDataDir = '') or
       (not SameText(NormalizedExplicitDataDir, NormalizedDeepBaseDataDir)));

    if UseExplicitDataPath then
    begin
      DataDir := EnsureDataDirectory(ADataPath);
      DBPath := TPath.Combine(DataDir, 'deepsync.db');
    end
    else if Assigned(UB) then
    begin
      if UB.IsInitialized then
      begin
        RelDbPath := GetConfig('DB2.Path', '');
        if RelDbPath = '' then
          NormalizedRelDbPath := DATA_SUBDIR + PathDelim + 'deepsync.db'
        else if TPath.IsRelativePath(RelDbPath) then
        begin
          if SameText(ExtractFileName(ExcludeTrailingPathDelimiter(TPath.GetDirectoryName(RelDbPath))), 'data') then
            NormalizedRelDbPath := RelDbPath
          else
            NormalizedRelDbPath := TPath.Combine(DATA_SUBDIR, TPath.GetFileName(RelDbPath));
        end
        else
          NormalizedRelDbPath := TPath.Combine('data', TPath.GetFileName(RelDbPath));

        if not SameText(NormalizedRelDbPath, RelDbPath) then
          SetConfig('DB2.Path', NormalizedRelDbPath);

        if RelDbPath = '' then
          OldDBPath := ''
        else if TPath.IsRelativePath(RelDbPath) then
          OldDBPath := TPath.Combine(UB.RootPath, RelDbPath)
        else
          OldDBPath := RelDbPath;

        DataDir := EnsureDataDirectory(UB.RootPath);
        DBPath := TPath.Combine(DataDir, TPath.GetFileName(NormalizedRelDbPath));
        if OldDBPath <> '' then
          MoveFileToDataDirectory(OldDBPath, DBPath);
      end
      else
      begin
        if ADataPath <> '' then
        begin
          DataDir := EnsureDataDirectory(ADataPath);
          DBPath := TPath.Combine(DataDir, 'deepsync.db');
        end
        else
        begin
          DataDir := EnsureDataDirectory(TPath.GetTempPath);
          DBPath := TPath.Combine(DataDir, 'deepsync.db');
        end;
      end;
    end
    else
    begin
      if ADataPath <> '' then
      begin
        DataDir := EnsureDataDirectory(ADataPath);
        DBPath := TPath.Combine(DataDir, 'deepsync.db');
      end
      else
      begin
        DataDir := EnsureDataDirectory(TPath.GetTempPath);
        DBPath := TPath.Combine(DataDir, 'deepsync.db');
      end;
    end;

    InitStage := 'prepare-data-dir';
    FDataPath := TPath.GetDirectoryName(DBPath);
    if (FDataPath <> '') and not TDirectory.Exists(FDataPath) then
      TDirectory.CreateDirectory(FDataPath);

    InitStage := 'open-database';
    Connected := False;
    for ConnectAttempt := 1 to TASKMANAGER_DB_CONNECT_RETRY_COUNT do
    begin
      FreeAndNil(FSyncDatabase);
      FSyncDatabase := TSyncDatabase.Create(DBPath);
      if FSyncDatabase.Connect then
      begin
        Connected := True;
        Break;
      end;

      if ConnectAttempt < TASKMANAGER_DB_CONNECT_RETRY_COUNT then
      begin
        InitStage := Format('open-database-retry-%d', [ConnectAttempt]);
        Sleep(TASKMANAGER_DB_CONNECT_RETRY_DELAY_MS * ConnectAttempt);
      end;
    end;
    if not Connected then
      raise Exception.CreateFmt('Unable to connect sync database: %s', [DBPath]);
    FSyncEngine := TSyncEngine.CreateWithDatabase(nil, FSyncDatabase);

    InitStage := 'init-syncthing';
    // 初始化 Syncthing 进程管理和 API
    FSyncthingConnectLock := TCriticalSection.Create;
    FSyncthingProcess := TSyncthingProcess.Create;
    FSyncthingAPI := TSyncthingAPI.Create;

    ShouldBootstrapSyncthing := (not ADeferSyncthingBootstrap) and (not UseExplicitDataPath);
    if UseExplicitDataPath then
    begin
      ConfiguredSyncthingPath := '';
      ConfiguredSyncthingConfigPath := '';
      ConfiguredSyncthingBaseURL := '';
    end
    else
    begin
      ConfiguredSyncthingPath := ResolveOptionalPathFromRoot(GetConfig('Syncthing.Path', ''));
      ConfiguredSyncthingConfigPath := ResolveOptionalPathFromRoot(
        GetConfig('Syncthing.ConfigPath', ''));
      ConfiguredSyncthingBaseURL := Trim(GetConfig('Syncthing.BaseURL', ''));
    end;

    if ConfiguredSyncthingPath <> '' then
      FSyncthingProcess.SyncthingPath := ConfiguredSyncthingPath;
    if ConfiguredSyncthingConfigPath <> '' then
      FSyncthingProcess.ConfigPath := ConfiguredSyncthingConfigPath;
    if ConfiguredSyncthingBaseURL <> '' then
      FSyncthingProcess.GUIAddress := ConfiguredSyncthingBaseURL;

    if ShouldBootstrapSyncthing and
       ((ConfiguredSyncthingPath <> '') or (ConfiguredSyncthingConfigPath <> '')) then
      FSyncthingProcess.FindSyncthing;

    DefaultSyncthingConfigPath := GetDefaultSyncthingConfigPath;
    UseManagedSyncthingConfig := (ConfiguredSyncthingPath = '') and
      (ConfiguredSyncthingConfigPath = '');
    if UseManagedSyncthingConfig then
    begin
      if ShouldBootstrapSyncthing then
        SeedSyncthingConfigIfNeeded(DefaultSyncthingConfigPath);
      FSyncthingProcess.ConfigPath := DefaultSyncthingConfigPath;
    end;

    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
    FSyncthingAPI.OnEvent := HandleSyncthingEvent;
    FSyncthingAPI.OnError := HandleSyncthingError;

    InitStage := 'load-local-tasks';
    LoadLocalTasks;
    InitStage := 'migrate-legacy-runtime-state';
    MigrateLegacyLocalTaskRuntimeState;
    InitStage := 'load-remote-tasks';
    if ShouldBootstrapSyncthing then
      LoadRemoteTasks
    else
      FRemoteTasks.Clear;
    InitStage := 'load-cloud-tasks';
    LoadCloudTasks;
  except
    on E: Exception do
      raise Exception.CreateFmt('TTaskManager.Create failed at [%s]: %s: %s',
        [InitStage, E.ClassName, E.Message]);
  end;
end;

function TTaskManager.GetDefaultSyncthingConfigPath: string;
begin
  if Trim(FDataPath) <> '' then
    Result := TPath.Combine(FDataPath, 'syncthing-config')
  else
    Result := GetManagedSyncthingConfigPath;
end;

procedure TTaskManager.SeedSyncthingConfigIfNeeded(const ATargetConfigPath: string);
const
  FILE_NAMES: array[0..4] of string = (
    'config.xml',
    'cert.pem',
    'key.pem',
    'https-cert.pem',
    'https-key.pem'
  );
var
  CandidateDirs: TArray<string>;
  CandidateDir: string;
  FileName: string;
  SourcePath: string;
  TargetPath: string;
begin
  if ATargetConfigPath = '' then
    Exit;

  TDirectory.CreateDirectory(ATargetConfigPath);
  if TFile.Exists(TPath.Combine(ATargetConfigPath, 'config.xml')) then
    Exit;

  CandidateDirs := GetStandardSyncthingConfigDirs;

  for CandidateDir in CandidateDirs do
  begin
    if not TFile.Exists(TPath.Combine(CandidateDir, 'config.xml')) then
      Continue;

    for FileName in FILE_NAMES do
    begin
      SourcePath := TPath.Combine(CandidateDir, FileName);
      TargetPath := TPath.Combine(ATargetConfigPath, FileName);
      if TFile.Exists(SourcePath) and not TFile.Exists(TargetPath) then
        TFile.Copy(SourcePath, TargetPath);
    end;
    Break;
  end;
end;

procedure TTaskManager.BeginShutdown;
var
  CancelEvent: TEvent;
  Task: TOmniTask;
begin
  if FIsDestroying then
    Exit;
  FIsDestroying := True;
  if Assigned(FLocalTasks) then
    for Task in FLocalTasks do
      if Assigned(Task) and (Task.TaskType = ottLocal) and Task.Enabled and
         (Task.LocalTaskData.SyncMode = 1) and
         ((Task.Status = otsRunning) or FRunningTaskIDs.Contains(Task.ID) or
          FRealtimeEngines.ContainsKey(Task.ID)) then
        SetLocalTaskResumeState(Task.ID, True);
  if Assigned(FSyncthingWarmupThread) then
  begin
    try
      FSyncthingWarmupThread.Terminate;
    except
    end;
    try
      TThread.RemoveQueuedEvents(FSyncthingWarmupThread);
    except
    end;
    // 保留线程对象所有权到析构阶段，避免后台暖机线程仍访问 Self 时，
    // 线程引用已经丢失导致释放顺序失控。
  end;
  try
    if Assigned(FCancelTokens) then
      for CancelEvent in FCancelTokens.Values do
        CancelEvent.SetEvent;
  except
  end;
end;

function TTaskManager.BuildLocalTaskSignature(const Data: TLocalTaskData): string;
var
  SyncModeValue: Integer;
  SyncDirectionValue: Integer;
  FileCategoryValue: Integer;
begin
  SyncModeValue := EnsureRange(Data.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  SyncDirectionValue := EnsureRange(Data.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  FileCategoryValue := EnsureRange(Data.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));

  Result := Format('%s|%s|%d|%d|%d', [
    NormalizeTaskPath(Data.SourcePath),
    NormalizeTaskPath(Data.TargetPath),
    SyncModeValue,
    SyncDirectionValue,
    FileCategoryValue
  ]);
end;

function TTaskManager.FindDuplicateLocalTask(const Data: TLocalTaskData; const IgnoreTaskID: string): TOmniTask;
var
  Task: TOmniTask;
  Signature: string;
begin
  Result := nil;
  Signature := BuildLocalTaskSignature(Data);
  for Task in FLocalTasks do
  begin
    if Task.TaskType <> ottLocal then
      Continue;
    if (IgnoreTaskID <> '') and SameText(Task.ID, IgnoreTaskID) then
      Continue;
    if SameText(BuildLocalTaskSignature(Task.LocalTaskData), Signature) then
      Exit(Task);
  end;
end;

function TTaskManager.GetLegacyLocalTaskRuntimeStatePath: string;
begin
  if Trim(FDataPath) = '' then
    Exit('');
  Result := TPath.Combine(FDataPath, 'local_task_runtime.json');
end;

procedure TTaskManager.MigrateLegacyLocalTaskRuntimeState;
var
  RuntimeStatePath: string;
  RuntimeStateJSON: string;
  Root: TJSONObject;
  ResumeTasks: TJSONArray;
  TaskID: string;
  DbID: Integer;
  Task: TOmniTask;
  I: Integer;
begin
  RuntimeStatePath := GetLegacyLocalTaskRuntimeStatePath;
  if (RuntimeStatePath = '') or not TFile.Exists(RuntimeStatePath) then
    Exit;

  Root := nil;
  try
    try
      RuntimeStateJSON := TFile.ReadAllText(RuntimeStatePath, TEncoding.UTF8);
      Root := TJSONObject.ParseJSONValue(RuntimeStateJSON) as TJSONObject;
      if not Assigned(Root) then
        Exit;

      ResumeTasks := Root.GetValue<TJSONArray>('resumeTasks');
      if not Assigned(ResumeTasks) then
        Exit;

      for I := 0 to ResumeTasks.Count - 1 do
      begin
        TaskID := Trim(ResumeTasks.Items[I].Value);
        if TaskID = '' then
          Continue;

        Task := GetTaskByID(TaskID);
        if Assigned(Task) and (Task.TaskType = ottLocal) then
          Task.AutoResume := True;

        if TryStrToInt(TaskID, DbID) and Assigned(FSyncDatabase) then
          FSyncDatabase.UpdateSyncTaskAutoResume(DbID, True);
      end;
    except
      on E: Exception do
        DoLog(Format('Legacy runtime state migration skipped: %s', [E.Message]), 1);
    end;
  finally
    Root.Free;
    try
      TFile.Delete(RuntimeStatePath);
    except
    end;
  end;
end;

procedure TTaskManager.SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
var
  Task: TOmniTask;
  DbID: Integer;
  RuntimeStatePath: string;
begin
  if Trim(TaskID) = '' then
    Exit;

  Task := GetTaskByID(TaskID);
  if Assigned(Task) then
    Task.AutoResume := AShouldResume;

  RuntimeStatePath := GetLegacyLocalTaskRuntimeStatePath;
  if (RuntimeStatePath <> '') and TFile.Exists(RuntimeStatePath) then
    try
      TFile.Delete(RuntimeStatePath);
    except
    end;

  if TryStrToInt(TaskID, DbID) then
  begin
    try
      if Assigned(FSyncDatabase) then
        FSyncDatabase.UpdateSyncTaskAutoResume(DbID, AShouldResume);
    except
      on E: Exception do
        DoLog('Failed to persist local task auto-resume state: ' + E.Message, 1);
    end;
  end;
end;

function TTaskManager.ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
begin
  Result := Assigned(ATask) and ATask.Enabled and
    (ATask.LocalTaskData.SyncMode = 1) and ATask.AutoResume;
end;

procedure TTaskManager.LogSyncthingDeviceListErrorThrottled(const ADetail: string);
const
  DEVICE_ERROR_COOLDOWN_MS = 15000;
var
  MessageText: string;
  NowTick: UInt64;
begin
  MessageText := TFmt('TaskManager.Core.SyncthingDeviceListGetFailed', [ADetail]);
  NowTick := GetTaskManagerTickCount;
  if SameText(FLastSyncthingDeviceListError, MessageText) and
     (FLastSyncthingDeviceListErrorTick <> 0) and
     ((NowTick - FLastSyncthingDeviceListErrorTick) < DEVICE_ERROR_COOLDOWN_MS) then
    Exit;

  FLastSyncthingDeviceListError := MessageText;
  FLastSyncthingDeviceListErrorTick := NowTick;
  DoLog(MessageText, 2);
end;

procedure TTaskManager.ReleaseSyncthingWarmupThread;
begin
  if not Assigned(FSyncthingWarmupThread) then
    Exit;

  try
    FSyncthingWarmupThread.Terminate;
  except
  end;

  try
    TThread.RemoveQueuedEvents(FSyncthingWarmupThread);
  except
  end;

  try
    FSyncthingWarmupThread.WaitFor;
  except
  end;

  FreeAndNil(FSyncthingWarmupThread);
end;

procedure TTaskManager.RestorePersistedLocalTasks;
var
  Task: TOmniTask;
  RestoredCount: Integer;
begin
  if FIsDestroying then
    Exit;

  RestoredCount := 0;
  for Task in FLocalTasks do
  begin
    if not ShouldResumeLocalTask(Task) then
      Continue;
    if IsTaskRunning(Task.ID) then
      Continue;

    try
      StartLocalTask(Task.ID);
      Inc(RestoredCount);
    except
      on E: Exception do
      begin
        SetLocalTaskResumeState(Task.ID, False);
        DoLog(Format('Failed to restore local task "%s": %s', [Task.Name, E.Message]), 2);
      end;
    end;
  end;

  if RestoredCount > 0 then
    DoLog(Format('Restored %d local task(s) from previous session', [RestoredCount]), 0);
end;

destructor TTaskManager.Destroy;
var
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
  DestroyStage: string;
  T0: UInt64;
begin
  DestroyStage := 'begin';
  try
    T0 := GetTaskManagerTickCount;
    DestroyStage := 'log-begin';
    try
      UBLogger.Info(Format('Destroy begin: Running=%d RealtimeEngines=%d CancelTokens=%d',
        [IfThen(Assigned(FRunningTaskIDs), FRunningTaskIDs.Count, 0),
         IfThen(Assigned(FRealtimeEngines), FRealtimeEngines.Count, 0),
         IfThen(Assigned(FCancelTokens), FCancelTokens.Count, 0)]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'mark-destroying';
    FIsDestroying := True;

    DestroyStage := 'wait-syncthing-warmup';
    ReleaseSyncthingWarmupThread;

    // 先发出取消信号，确保正在执行的同步/防抖线程尽快退出
    DestroyStage := 'signal-cancel';
    try
      if Assigned(FCancelTokens) then
        for CancelEvent in FCancelTokens.Values do
          CancelEvent.SetEvent;
    except
      on E: Exception do
        try
          UBLogger.Debug('CancelTokens signaling error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;
    DestroyStage := 'log-cancel-signaled';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens signaled (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
      on E: Exception do
        try
          UBLogger.Debug('Log error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;

    DestroyStage := 'wait-local-workers';
    if Assigned(FLocalWorkerThreads) then
    begin
      var WorkerPairs := FLocalWorkerThreads.ToArray;
      for var WorkerPair in WorkerPairs do
        ReleaseLocalWorkerThread(WorkerPair.Key, WorkerPair.Value);
      FreeAndNil(FLocalWorkerThreads);
    end;

    DestroyStage := 'flush-queued-events';
    try
      CheckSynchronize(50);
      CheckSynchronize(50);
      CheckSynchronize(50);
    except
    end;

    // 清理所有实时同步引擎（先 Stop，再 Free）
    DestroyStage := 'free-realtime-engines';
    if Assigned(FRealtimeEngines) then
    begin
      for RealtimeEngine in FRealtimeEngines.Values do
      begin
        var LName := '';
        try
          LName := RealtimeEngine.Name;
        except
          on E: Exception do
            LName := '(error)';
        end;
        try
          UBLogger.Info('Destroy step: stopping realtime engine ' + LName, 'DeepSync.TaskManager');
        except
        end;
        try
          RealtimeEngine.Stop;
          RealtimeEngine.Free;
        except
          on E: Exception do
            try
              UBLogger.Debug('RealtimeEngine cleanup error: ' + E.Message, 'DeepSync.TaskManager');
            except
            end;
        end;
      end;
      FreeAndNil(FRealtimeEngines);
    end;
    DestroyStage := 'log-realtime-engines-freed';
    try
      UBLogger.Info(Format('Destroy step: RealtimeEngines freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    // 清理所有实时同步数据库连接
    DestroyStage := 'free-realtime-databases';
    if Assigned(FRealtimeDatabases) then
    begin
      for RealtimeDb in FRealtimeDatabases.Values do
      begin
        try
          RealtimeDb.Free;
        except
          on E: Exception do
            try
              UBLogger.Debug('RealtimeDb cleanup error: ' + E.Message, 'DeepSync.TaskManager');
            except
            end;
        end;
      end;
      FreeAndNil(FRealtimeDatabases);
    end;

    // 运行中任务可能仍在退出过程中回调 helper（特别是后台线程尚未完全退出时）。
    // 这里先释放实时引擎相关资源，最后再释放取消令牌与 helper，降低 UAF/卡死风险。
    DestroyStage := 'free-helpers';
    FreeAndNil(FProgressHelpers);
    FreeAndNil(FCompleteHelpers);
    FreeAndNil(FLogHelpers);

    // 最后清理取消令牌（已在前面 SetEvent）
    DestroyStage := 'free-cancel-tokens';
    try
      if Assigned(FCancelTokens) then
        for CancelEvent in FCancelTokens.Values do
          CancelEvent.Free;
    except
      on E: Exception do
        try
          UBLogger.Debug('CancelTokens cleanup error: ' + E.Message, 'DeepSync.TaskManager');
        except
        end;
    end;
    FreeAndNil(FCancelTokens);
    DestroyStage := 'log-cancel-freed';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'log-realtime-resources-freed';
    try
      UBLogger.Info(Format('Destroy step: Realtime resources freed (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;

    DestroyStage := 'save-local-tasks';
    SaveLocalTasks;
    DestroyStage := 'save-cloud-tasks';
    SaveCloudTasks;
    DestroyStage := 'free-running-ids';
    FreeAndNil(FRunningTaskIDs);
    DestroyStage := 'free-syncthing-api';
    FreeAndNil(FSyncthingAPI);
    DestroyStage := 'free-syncthing-process';
    FreeAndNil(FSyncthingProcess);
    DestroyStage := 'free-syncthing-connect-lock';
    FreeAndNil(FSyncthingConnectLock);
    DestroyStage := 'free-realtime-startup-scan-lock';
    FreeAndNil(FRealtimeStartupScanLock);
    DestroyStage := 'free-sync-engine';
    FreeAndNil(FSyncEngine);
    DestroyStage := 'free-sync-database';
    FreeAndNil(FSyncDatabase);
    DestroyStage := 'free-local-tasks';
    FreeAndNil(FLocalTasks);
    DestroyStage := 'free-remote-tasks';
    FreeAndNil(FRemoteTasks);
    DestroyStage := 'free-cloud-tasks';
    FreeAndNil(FCloudTasks);

    DestroyStage := 'log-end';
    try
      UBLogger.Info(Format('Destroy end (%dms)', [GetTaskManagerTickCount - T0]), 'DeepSync.TaskManager');
    except
    end;
  except
    on E: Exception do
      try
        UBLogger.Error(Format('TTaskManager.Destroy failed at [%s]: %s: %s',
          [DestroyStage, E.ClassName, E.Message]), 'DeepSync.TaskManager');
      except
      end;
  end;

  inherited;
end;

function TTaskManager.WaitForCancelableDelay(const ACancelEvent: TEvent;
  ADelayMs: Cardinal): Boolean;
const
  WAIT_SLICE_MS = 200;
var
  RemainingMs: Cardinal;
  SliceMs: Cardinal;
begin
  Result := True;
  RemainingMs := ADelayMs;
  while RemainingMs > 0 do
  begin
    if FIsDestroying then
      Exit(False);
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(0) = wrSignaled) then
      Exit(False);

    SliceMs := Min(RemainingMs, WAIT_SLICE_MS);
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(SliceMs) = wrSignaled) then
      Exit(False);
    Dec(RemainingMs, SliceMs);
  end;
end;

procedure TTaskManager.RefreshRemoteTasksFromSyncthing;
var
  Folders: TObjectList<TSTFolder>;
  Folder: TSTFolder;
  Task: TOmniTask;
  LocalDeviceID: string;
  DeviceID: string;
  RemoteDeviceIDs: TArray<string>;
  FolderStatus: TSTFolderStatus;
  I: Integer;
  FolderFound: Boolean;
begin
  Folders := nil;
  try
    LocalDeviceID := Trim(GetSyncthingLocalDeviceID);
    Folders := FSyncthingAPI.GetFolders;
    if not Assigned(Folders) then
      Exit;

    for Folder in Folders do
    begin
      if not Assigned(Folder) then
        Continue;

      Task := nil;
      for I := 0 to FRemoteTasks.Count - 1 do
        if SameText(FRemoteTasks[I].ID, Folder.FolderID) then
        begin
          Task := FRemoteTasks[I];
          Break;
        end;

      SetLength(RemoteDeviceIDs, 0);
      for DeviceID in Folder.Devices do
      begin
        if Trim(DeviceID) = '' then
          Continue;
        if (LocalDeviceID <> '') and SameText(DeviceID, LocalDeviceID) then
          Continue;
        SetLength(RemoteDeviceIDs, Length(RemoteDeviceIDs) + 1);
        RemoteDeviceIDs[High(RemoteDeviceIDs)] := DeviceID;
      end;

      if (Task = nil) and (Length(RemoteDeviceIDs) = 0) then
        Continue;

      if not Assigned(Task) then
      begin
        Task := TOmniTask.Create;
        Task.FID := Folder.FolderID;
        Task.FTaskType := ottRemote;
        Task.FTargetPath := T('TaskManager.Core.RemoteTargetPath');
        FRemoteTasks.Add(Task);
      end;

      Task.FName := Folder.DisplayLabel;
      if Trim(Task.FName) = '' then
        Task.FName := Folder.FolderID;
      Task.FSourcePath := Folder.Path;
      Task.FEnabled := not Folder.Paused;
      Task.FRemoteTaskData.FolderID := Folder.FolderID;
      Task.FRemoteTaskData.FolderLabel := Task.FName;
      Task.FRemoteTaskData.LocalPath := Folder.Path;
      Task.FRemoteTaskData.DeviceIDs := Copy(RemoteDeviceIDs);
      Task.FRemoteTaskData.Enabled := Task.FEnabled;

      if Folder.Paused then
      begin
        Task.FStatus := otsPaused;
        Continue;
      end;

      // 状态与实际对齐：轮询刷新时用 Syncthing 真实 folder 状态驱动进度/最近同步，
      // 而不是把所有非暂停任务一律显示成“运行中 0% | 尚未完成同步”。
      Task.FStatus := otsRunning;
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
      begin
        FolderStatus := nil;
        try
          FolderStatus := FSyncthingAPI.GetFolderStatus(Folder.FolderID);
          if Assigned(FolderStatus) then
          begin
            if SameText(FolderStatus.State, 'error') then
              Task.FStatus := otsError
            else if SameText(FolderStatus.State, 'idle') then
            begin
              // idle = 已同步完成；写真实完成进度与最近同步时间
              if (Task.FStatus <> otsError) then
              begin
                Task.FStatus := otsComplete;
                Task.FProgress := 100;
                if Task.FLastSync <= 0 then
                  Task.FLastSync := Now;
              end;
            end
            else
            begin
              // scanning / syncing：用 db/completion 接口取真实百分比（0-100）
              Task.FStatus := otsRunning;
              if Length(RemoteDeviceIDs) > 0 then
                Task.FProgress := FSyncthingAPI.GetCompletion(
                  RemoteDeviceIDs[0], Folder.FolderID);
            end;
          end;
        finally
          FolderStatus.Free;
        end;
      end;
    end;

    // 列表与实际对齐：把 Syncthing 中已不存在对应 folder 的远程任务标记为失效。
    // 这类任务在 Syncthing 侧已被删除（例如上一轮删除任务流程把 folder 移除了），
    // 但 FRemoteTasks 仍残留旧条目并显示陈旧状态，造成“列表显示与实际不一致”。
    // 这里不删除条目（用户需要看到它以便手动清理），而是置为错误态让其诚实可见。
    for I := 0 to FRemoteTasks.Count - 1 do
    begin
      Task := FRemoteTasks[I];
      if not Assigned(Task) or (Task.TaskType <> ottRemote) then
        Continue;
      if (Task.ID = '') or SameText(Task.ID, '') then
        Continue;
      FolderFound := False;
      for Folder in Folders do
        if Assigned(Folder) and SameText(Folder.FolderID, Task.ID) then
        begin
          FolderFound := True;
          Break;
        end;
      if not FolderFound and (Task.FStatus <> otsError) then
        Task.FStatus := otsError;
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadRemoteTasksFailed', [E.Message]), 2);
  end;
end;

function TTaskManager.WaitForRealtimeStartupScanSlot(
  const ACancelEvent: TEvent): Boolean;
const
  WAIT_SLICE_MS = 200;
begin
  Result := False;
  while not FIsDestroying do
  begin
    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(0) = wrSignaled) then
      Exit(False);

    FRealtimeStartupScanLock.Enter;
    try
      if FRealtimeStartupScanActive < FMaxConcurrentRealtimeStartupScans then
      begin
        Inc(FRealtimeStartupScanActive);
        Exit(True);
      end;
    finally
      FRealtimeStartupScanLock.Leave;
    end;

    if Assigned(ACancelEvent) and (ACancelEvent.WaitFor(WAIT_SLICE_MS) = wrSignaled) then
      Exit(False);
  end;
end;

procedure TTaskManager.ReleaseRealtimeStartupScanSlot;
begin
  if not Assigned(FRealtimeStartupScanLock) then
    Exit;

  FRealtimeStartupScanLock.Enter;
  try
    if FRealtimeStartupScanActive > 0 then
      Dec(FRealtimeStartupScanActive);
  finally
    FRealtimeStartupScanLock.Leave;
  end;
end;

function TTaskManager.GenerateTaskID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := LowerCase(StringReplace(GUIDToString(GUID), '-', '', [rfReplaceAll]));
  Result := Copy(Result, 2, 16);
end;

procedure TTaskManager.DoLog(const AMessage: string; ALevel: Integer);
begin
  if FIsDestroying then
    Exit;

  // UI-hosted task managers still marshal through the main thread. Headless agents
  // can dispatch directly to avoid queue backlogs during large scans.
  if Assigned(FOnLog) then
  begin
    if FDispatchLogOnMainThread then
      TThread.Queue(TThread.CurrentThread,
        procedure
        begin
          if FIsDestroying then Exit;
          if Assigned(FOnLog) then
            FOnLog(Self, AMessage, ALevel);
        end)
    else
      FOnLog(Self, AMessage, ALevel);
  end;

  // Also forward to DeepBase logger for persistent logging
  try
    case ALevel of
      0: UBLogger.Info(AMessage, 'DeepSync.TaskManager');
      1: UBLogger.Warn(AMessage, 'DeepSync.TaskManager');
      2: UBLogger.Error(AMessage, 'DeepSync.TaskManager');
    else
      UBLogger.Debug(AMessage, 'DeepSync.TaskManager');
    end;
  except
    // Never raise from logging
  end;
end;

procedure TTaskManager.DoLogSync(const AMessage: string; ALevel: Integer);
begin
  if FDispatchLogOnMainThread then
    TThread.Queue(TThread.CurrentThread,
      procedure
      begin
        if FIsDestroying then Exit;
        DoLog(AMessage, ALevel);
      end)
  else
    DoLog(AMessage, ALevel);
end;

procedure TTaskManager.DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
var
  LTaskID: string;
  LCurrent, LTotal: Integer;
  LItemName: string;
  LT: TOmniTask;
begin
  // Copy to local vars for closure capture
  LTaskID := ATaskID;
  LCurrent := ACurrent;
  LTotal := ATotal;
  LItemName := AItemName;

  if not FDispatchLogOnMainThread then
  begin
    LT := GetTaskByID(LTaskID);
    if Assigned(LT) and (LTotal > 0) then
    begin
      LT.FProgress := (LCurrent / LTotal) * 100;
      if Assigned(FOnTaskProgress) then
        FOnTaskProgress(Self, LT, LT.FProgress, LItemName);
    end;
    Exit;
  end;

  TThread.Queue(TThread.CurrentThread,
    procedure
    var LT: TOmniTask;
    begin
      if FIsDestroying then Exit;
      LT := GetTaskByID(LTaskID);
      if Assigned(LT) and (LTotal > 0) then
      begin
        LT.FProgress := (LCurrent / LTotal) * 100;
        if Assigned(FOnTaskProgress) then
          FOnTaskProgress(Self, LT, LT.FProgress, LItemName);
      end;
    end);
end;

procedure TTaskManager.ReleaseLocalWorkerThread(const TaskID: string; AThread: TThread);
var
  StoredThread: TThread;
  OwnsThread: Boolean;
begin
  if AThread = nil then
    Exit;

  OwnsThread := Assigned(FLocalWorkerThreads) and
    FLocalWorkerThreads.TryGetValue(TaskID, StoredThread) and
    (StoredThread = AThread);

  if not OwnsThread then
    Exit;

  FLocalWorkerThreads.Remove(TaskID);

  try
    TThread.RemoveQueuedEvents(AThread);
  except
  end;

  try
    AThread.WaitFor;
  except
  end;

  AThread.Free;
end;

function TTaskManager.EnsureSyncthingApiReady: Boolean;
var
  Deadline: UInt64;
  ErrorDetails: string;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;

  if not FSyncthingAPI.IsRunning then
  begin
    if not FSyncthingProcess.FindSyncthing then
    begin
      ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      if ErrorDetails <> '' then
        DoLog(TFmt('TaskManager.Core.SyncthingStartFailedFmt', [ErrorDetails]), 2)
      else
        DoLog(T('TaskManager.Core.SyncthingNotFound'), 2);
      Exit(False);
    end;

    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
    DoLog(T('TaskManager.Core.SyncthingStarting'), 0);
    if not FSyncthingProcess.Start then
    begin
      ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      if ErrorDetails <> '' then
        DoLog(TFmt('TaskManager.Core.SyncthingStartFailedFmt', [ErrorDetails]), 2)
      else
        DoLog(T('TaskManager.Core.SyncthingStartFailed'), 2);
      Exit(False);
    end;

    Deadline := GetTaskManagerTickCount + 10000;
    while (GetTaskManagerTickCount < Deadline) and not FSyncthingAPI.IsRunning do
    begin
      if FIsDestroying then
        Exit(False);
      TThread.Sleep(200);
    end;

    if not FSyncthingAPI.IsRunning then
    begin
      ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      if ErrorDetails <> '' then
        DoLog(TFmt('TaskManager.Core.SyncthingStartFailedFmt', [ErrorDetails]), 2)
      else
        DoLog(T('TaskManager.Core.SyncthingStartFailed'), 2);
      Exit(False);
    end;
  end;

  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  FSyncthingAPI.ApiKey := '';

  Deadline := GetTaskManagerTickCount + 10000;
  while GetTaskManagerTickCount < Deadline do
  begin
    if FIsDestroying then
      Exit(False);
    if FSyncthingAPI.LoadApiKey then
      Exit(True);
    TThread.Sleep(200);
  end;

  if FSyncthingAPI.LoadApiKey then
    Exit(True);

  DoLog(T('TaskManager.Core.SyncthingApiKeyFailed'), 2);
end;

function TTaskManager.EnsureSyncthingConnected: Boolean;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  if Assigned(FSyncthingConnectLock) then
    FSyncthingConnectLock.Enter;
  try
    if FSyncthingAPI.Connected and FSyncthingAPI.IsRunning then
      Exit(True);

    if FSyncthingAPI.Connected then
      FSyncthingAPI.Disconnect;

    if not EnsureSyncthingApiReady then
      Exit(False);

    Result := FSyncthingAPI.Connect;
    if Result then
      DoLog(TFmt('TaskManager.Core.SyncthingConnected', [Copy(FSyncthingAPI.SystemStatus.MyID, 1, 7)]), 0)
    else
      DoLog(T('TaskManager.Core.SyncthingConnectionFailed'), 2);
  finally
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Leave;
  end;
end;

function TTaskManager.EnsureSyncthingProcessReady: Boolean;
var
  Deadline: UInt64;
  ErrorDetails: string;
begin
  Result := False;

  if FIsDestroying then
    Exit(False);

  if not FSyncthingProcess.FindSyncthing then
  begin
    ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
    if ErrorDetails <> '' then
      DoLog(TFmt('TaskManager.Core.SyncthingStartFailedFmt', [ErrorDetails]), 2)
    else
      DoLog(T('TaskManager.Core.SyncthingNotFound'), 2);
    Exit(False);
  end;

  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;

  if not FSyncthingProcess.IsRunning then
  begin
    DoLog(T('TaskManager.Core.SyncthingStarting'), 0);
    if not FSyncthingProcess.Start then
    begin
      ErrorDetails := GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      if ErrorDetails <> '' then
        DoLog(TFmt('TaskManager.Core.SyncthingStartFailedFmt', [ErrorDetails]), 2)
      else
        DoLog(T('TaskManager.Core.SyncthingStartFailed'), 2);
      Exit(False);
    end;
  end;

  Deadline := GetTaskManagerTickCount + 10000;
  while (GetTaskManagerTickCount < Deadline) and not TFile.Exists(TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml')) do
  begin
    if FIsDestroying then
      Exit(False);
    TThread.Sleep(200);
  end;

  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  Result := FSyncthingProcess.IsRunning and
            TFile.Exists(TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml'));
end;

procedure TTaskManager.WarmupSyncthing;
var
  ConfiguredSyncthingPath: string;
  ConfiguredSyncthingConfigPath: string;
  ConfiguredSyncthingBaseURL: string;
begin
  if FIsDestroying then
    Exit;

  if Assigned(FSyncthingWarmupThread) then
    ReleaseSyncthingWarmupThread;

  ConfiguredSyncthingPath := ResolveOptionalPathFromRoot(GetConfig('Syncthing.Path', ''));
  ConfiguredSyncthingConfigPath := ResolveOptionalPathFromRoot(
    GetConfig('Syncthing.ConfigPath', ''));
  ConfiguredSyncthingBaseURL := Trim(GetConfig('Syncthing.BaseURL', ''));

  if ConfiguredSyncthingPath <> '' then
    FSyncthingProcess.SyncthingPath := ConfiguredSyncthingPath;
  if ConfiguredSyncthingConfigPath <> '' then
    FSyncthingProcess.ConfigPath := ConfiguredSyncthingConfigPath;
  if ConfiguredSyncthingBaseURL <> '' then
    FSyncthingProcess.GUIAddress := ConfiguredSyncthingBaseURL;

  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;

  FSyncthingWarmupThread := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        if not FIsDestroying then
        begin
          EnsureSyncthingProcessReady;
          if Assigned(FSyncthingAPI) then
            FSyncthingAPI.LoadApiKey;
          if not FIsDestroying and EnsureSyncthingConnected then
            RefreshRemoteTasksFromSyncthing;
          if not FIsDestroying then
            RestorePersistedLocalTasks;
        end;
      except
        on E: Exception do
        begin
          if not FIsDestroying then
            DoLog(Format('Syncthing warmup failed: %s', [E.Message]), 1);
        end;
      end;
    end);
  FSyncthingWarmupThread.FreeOnTerminate := False;
  FSyncthingWarmupThread.Start;
end;

procedure TTaskManager.HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);

  procedure NotifyTaskUpdated(ATask: TOmniTask);
  begin
    if not Assigned(FOnTaskUpdated) then Exit;
    if FDispatchLogOnMainThread then
      TThread.Queue(nil,
        procedure
        begin
          if not FIsDestroying and Assigned(FOnTaskUpdated) then
            FOnTaskUpdated(Self, ATask);
        end)
    else
      FOnTaskUpdated(Self, ATask);
  end;

var
  Task: TOmniTask;
  FolderID, DeviceID, DeviceName, FileName, FromState, ToState: string;
  Completion: Double;
  NeedBytes, GlobalBytes: Int64;
begin
  // 根据事件类型更新任务状态
  if AEvent.EventType = TSTEventTypes.FolderCompletion then
  begin
    // 文件夹同步进度
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    Completion := AEvent.Data.GetValue<Double>('completion', 0);
    NeedBytes := AEvent.Data.GetValue<Int64>('needBytes', 0);
    GlobalBytes := AEvent.Data.GetValue<Int64>('globalBytes', 0);

    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        Task.FProgress := Completion;
        if Completion >= 100 then
        begin
          Task.FStatus := otsComplete;
          DoLog(TFmt('TaskManager.Core.SyncthingRemoteSyncCompleted', [Task.Name]), 0);
        end
        else if Completion > 0 then
        begin
          Task.FStatus := otsRunning;
          // 显示进度信息
          if (GlobalBytes > 0) and (NeedBytes > 0) then
            DoLog(TFmt('TaskManager.Core.SyncthingRemoteSyncProgress',
              [Task.Name, Completion, NeedBytes / (1024 * 1024)]), 0);
        end;

        NotifyTaskUpdated(Task);
        Break;
      end;
    end;
  end
  else if AEvent.EventType = TSTEventTypes.FolderSummary then
  begin
    // 文件夹摘要更新
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        NotifyTaskUpdated(Task);
        Break;
      end;
    end;
  end
  else if AEvent.EventType = TSTEventTypes.DeviceConnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DeviceName := AEvent.Data.GetValue<string>('deviceName', DeviceID);
    DoLog(TFmt('TaskManager.Core.SyncthingDeviceConnected', [DeviceName]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.DeviceDisconnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DoLog(TFmt('TaskManager.Core.SyncthingDeviceDisconnected', [Copy(DeviceID, 1, 7)]), 1);
  end
  else if AEvent.EventType = TSTEventTypes.ItemFinished then
  begin
    // 文件同步完成
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FileName := AEvent.Data.GetValue<string>('item', '');
    if FileName <> '' then
      DoLog(TFmt('TaskManager.Core.SyncthingFileSynced', [ExtractFileName(FileName)]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.StateChanged then
  begin
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FromState := AEvent.Data.GetValue<string>('from', '');
    ToState := AEvent.Data.GetValue<string>('to', '');
    
    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        // 根据状态更新任务
        if ToState = 'syncing' then
        begin
          Task.FStatus := otsRunning;
          DoLog(TFmt('TaskManager.Core.SyncthingSyncing', [Task.Name]), 0);
        end
        else if ToState = 'idle' then
        begin
          if Task.FProgress >= 100 then
            Task.FStatus := otsComplete
          else
            Task.FStatus := otsIdle;
        end
        else if ToState = 'scanning' then
          DoLog(TFmt('TaskManager.Core.SyncthingScanning', [Task.Name]), 0)
        else if ToState = 'error' then
        begin
          Task.FStatus := otsError;
          DoLog(TFmt('TaskManager.Core.SyncthingError', [Task.Name]), 2);
        end;
        
        NotifyTaskUpdated(Task);
        Break;
      end;
    end;
  end;
end;

procedure TTaskManager.HandleSyncthingError(Sender: TObject; const AError: string);
begin
  DoLog(TFmt('TaskManager.Core.SyncthingError2', [AError]), 2);
end;

procedure TTaskManager.RecordTaskMRU(Task: TOmniTask);
var
  UB: TDeepBaseManager;
  Category, ItemKey, DisplayName: string;
begin
  if not Assigned(Task) then Exit;
  
  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) or not UB.IsInitialized then Exit;
  
  try
    // Determine category based on task type
    case Task.TaskType of
      ottLocal: Category := 'SyncTask.Local';
      ottRemote: Category := 'SyncTask.Remote';
      ottCloud: Category := 'SyncTask.Cloud';
    else
      Category := 'SyncTask.Other';
    end;
    
    // Use task ID as unique key
    ItemKey := Task.ID;
    
    // Display name shows task name and paths
    DisplayName := Format('%s (%s -> %s)', [Task.Name, Task.SourcePath, Task.TargetPath]);
    
    // Record to MRU (accessed/completed task)
    UB.MRU.AddMRU(Category, ItemKey, DisplayName, 0);
  except
    // MRU recording is non-critical, silently ignore errors
  end;
end;

procedure TTaskManager.LoadLocalTasks;
var
  DbTasks: TArray<uSyncDatabase.TSyncTask>;
  DbTask: uSyncDatabase.TSyncTask;
  Task: TOmniTask;
begin
  FLocalTasks.Clear;
  try
    DbTasks := FSyncDatabase.GetAllSyncTasks;
    for DbTask in DbTasks do
    begin
      Task := TOmniTask.Create;
      Task.FID := IntToStr(DbTask.TaskID);
      Task.FTaskType := ottLocal;
      Task.FName := DbTask.Name;
      Task.FSourcePath := DbTask.SourcePath;
      Task.FTargetPath := DbTask.TargetPath;
      Task.FEnabled := DbTask.IsEnabled;
      Task.FAutoResume := DbTask.AutoResume;
      Task.FStatus := otsIdle;
      
      Task.FLocalTaskData.TaskName := Task.FName;
      Task.FLocalTaskData.SourcePath := Task.FSourcePath;
      Task.FLocalTaskData.TargetPath := Task.FTargetPath;
      Task.FLocalTaskData.SyncMode := Integer(DbTask.SyncMode);
      Task.FLocalTaskData.SyncDirection := Integer(DbTask.SyncDirection);
      Task.FLocalTaskData.FileCategory := Integer(DbTask.FileType);
      Task.FLocalTaskData.Enabled := Task.FEnabled;
      Task.FLocalTaskData.FilterRules := DbTask.FilterRules;
      Task.FLocalTaskData.UseDefaultExcludes := DbTask.UseDefaultExcludes;

      if Assigned(FindDuplicateLocalTask(Task.LocalTaskData)) then
        Task.Free
      else
        FLocalTasks.Add(Task);
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadingDbFailed', [E.Message]), 2);
  end;

  if FLocalTasks.Count > 0 then
    DoLog(TFmt('TaskManager.Core.LoadingFromDb', [FLocalTasks.Count]), 0);
end;

procedure TTaskManager.LoadRemoteTasks;
var
  Folders: TObjectList<TSTFolder>;
  Folder: TSTFolder;
  Task: TOmniTask;
  LocalDeviceID: string;
  DeviceID: string;
  RemoteDeviceIDs: TArray<string>;
  RemoteCount: Integer;
begin
  FRemoteTasks.Clear;
  Folders := nil;
  try
    LocalDeviceID := Trim(GetSyncthingLocalDeviceID);
    Folders := FSyncthingAPI.GetFolders;
    if not Assigned(Folders) then
      Exit;

    for Folder in Folders do
    begin
      if not Assigned(Folder) then
        Continue;

      SetLength(RemoteDeviceIDs, 0);
      for DeviceID in Folder.Devices do
      begin
        if Trim(DeviceID) = '' then
          Continue;
        if (LocalDeviceID <> '') and SameText(DeviceID, LocalDeviceID) then
          Continue;
        SetLength(RemoteDeviceIDs, Length(RemoteDeviceIDs) + 1);
        RemoteDeviceIDs[High(RemoteDeviceIDs)] := DeviceID;
      end;

      if Length(RemoteDeviceIDs) = 0 then
        Continue;

      Task := TOmniTask.Create;
      Task.FID := Folder.FolderID;
      Task.FTaskType := ottRemote;
      Task.FName := Folder.DisplayLabel;
      if Trim(Task.FName) = '' then
        Task.FName := Folder.FolderID;
      Task.FSourcePath := Folder.Path;
      Task.FTargetPath := T('TaskManager.Core.RemoteTargetPath');
      Task.FEnabled := not Folder.Paused;
      if Folder.Paused then
        Task.FStatus := otsPaused
      else
        Task.FStatus := otsRunning;
      Task.FRemoteTaskData.FolderID := Folder.FolderID;
      Task.FRemoteTaskData.FolderLabel := Task.FName;
      Task.FRemoteTaskData.LocalPath := Folder.Path;
      Task.FRemoteTaskData.DeviceIDs := Copy(RemoteDeviceIDs);
      Task.FRemoteTaskData.Enabled := Task.FEnabled;
      FRemoteTasks.Add(Task);
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadRemoteTasksFailed', [E.Message]), 2);
  end;

  RemoteCount := FRemoteTasks.Count;
  if RemoteCount > 0 then
    DoLog(TFmt('TaskManager.Core.LoadedRemoteTasks', [RemoteCount]), 0);
end;

procedure TTaskManager.SaveLocalTasks;
begin
  // 兼容旧调用；局域网任务持久化由 DataDB (TSyncDatabase.sync_tasks) 负责。
end;

function TTaskManager.BuildCloudTaskPayloadJSON(const ATask: TOmniTask): string;
var
  JSONObj: TJSONObject;
  DirInt: Integer;
  ConflictInt: Integer;
begin
  Result := '';
  if not Assigned(ATask) then
    Exit;

  JSONObj := TJSONObject.Create;
  try
    JSONObj.AddPair('id', ATask.ID);
    JSONObj.AddPair('name', ATask.Name);
    JSONObj.AddPair('localPath', ATask.CloudTaskData.LocalPath);
    JSONObj.AddPair('remotePath', ATask.CloudTaskData.RemotePath);
    JSONObj.AddPair('remoteFolderId', ATask.CloudTaskData.RemoteFolderId);
    JSONObj.AddPair('driveId', ATask.CloudTaskData.RemoteBucketOrDrive);
    JSONObj.AddPair('remoteBucketOrDrive', ATask.CloudTaskData.RemoteBucketOrDrive);
    JSONObj.AddPair('enabled', TJSONBool.Create(ATask.Enabled));
    JSONObj.AddPair('storageType', CloudStorageTypeName(ATask.CloudTaskData.StorageType));

    case ATask.CloudTaskData.Direction of
      ctdUpload: DirInt := 0;
      ctdDownload: DirInt := 1;
    else
      DirInt := 2;
    end;
    JSONObj.AddPair('direction', TJSONNumber.Create(DirInt));

    case ATask.CloudTaskData.ConflictStrategy of
      ccsLocalPriority: ConflictInt := 0;
      ccsRemotePriority: ConflictInt := 1;
      ccsNewerWins: ConflictInt := 2;
      ccsSkip: ConflictInt := 3;
      ccsManual: ConflictInt := 4;
    else
      ConflictInt := 2;
    end;
    JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(ConflictInt));

    JSONObj.AddPair('domainId', ATask.CloudTaskData.DomainId);
    JSONObj.AddPair('clientId', ATask.CloudTaskData.ClientId);
    JSONObj.AddPair('accessToken', EncryptCredential(ATask.CloudTaskData.AccessToken));
    JSONObj.AddPair('refreshToken', EncryptCredential(ATask.CloudTaskData.RefreshToken));
    JSONObj.AddPair('tokenExpiresAt', TJSONNumber.Create(ATask.CloudTaskData.TokenExpiresAt));

    JSONObj.AddPair('s3AccessKey', ATask.CloudTaskData.S3AccessKey);
    JSONObj.AddPair('s3SecretKey', EncryptCredential(ATask.CloudTaskData.S3SecretKey));
    JSONObj.AddPair('s3Endpoint', ATask.CloudTaskData.S3Endpoint);
    JSONObj.AddPair('s3Region', ATask.CloudTaskData.S3Region);

    JSONObj.AddPair('oneDriveClientId', ATask.CloudTaskData.OneDriveClientId);
    JSONObj.AddPair('oneDriveRedirectUri', ATask.CloudTaskData.OneDriveRedirectUri);

    JSONObj.AddPair('clientSecret', EncryptCredential(ATask.CloudTaskData.GoogleDriveClientSecret));
    JSONObj.AddPair('googleDriveClientSecret', EncryptCredential(ATask.CloudTaskData.GoogleDriveClientSecret));
    JSONObj.AddPair('googleDriveRedirectUri', ATask.CloudTaskData.GoogleDriveRedirectUri);

    JSONObj.AddPair('baiduPanAppKey', ATask.CloudTaskData.BaiduPanAppKey);
    JSONObj.AddPair('baiduPanSecretKey', EncryptCredential(ATask.CloudTaskData.BaiduPanSecretKey));
    JSONObj.AddPair('baiduPanRemotePath', ATask.CloudTaskData.BaiduPanRemotePath);

    JSONObj.AddPair('credentialsEncrypted', TJSONBool.Create(True));
    Result := JSONObj.ToJSON;
  finally
    JSONObj.Free;
  end;
end;

function TTaskManager.TryApplyCloudTaskPayloadJSON(ATask: TOmniTask;
  const APayloadJSON: string): Boolean;
var
  JSONObj: TJSONObject;
  TypeStr: string;
  DirInt: Integer;
  ConflictInt: Integer;
  IsEncrypted: Boolean;
  RemoteRoot: string;
begin
  Result := False;
  if not Assigned(ATask) then
    Exit;
  if Trim(APayloadJSON) = '' then
    Exit;

  JSONObj := TJSONObject.ParseJSONValue(APayloadJSON) as TJSONObject;
  if not Assigned(JSONObj) then
    Exit;

  try
    if ATask.FID = '' then
      ATask.FID := JSONObj.GetValue<string>('id', '');
    ATask.FTaskType := ottCloud;
    ATask.FName := JSONObj.GetValue<string>('name', ATask.FName);
    ATask.FSourcePath := JSONObj.GetValue<string>('localPath', ATask.FSourcePath);
    ATask.FEnabled := JSONObj.GetValue<Boolean>('enabled', ATask.FEnabled);
    ATask.FStatus := otsIdle;

    ATask.FCloudTaskData.TaskName := ATask.FName;
    ATask.FCloudTaskData.LocalPath := ATask.FSourcePath;
    ATask.FCloudTaskData.RemotePath := JSONObj.GetValue<string>('remotePath', ATask.FCloudTaskData.RemotePath);
    ATask.FCloudTaskData.RemoteFolderId := JSONObj.GetValue<string>('remoteFolderId', ATask.FCloudTaskData.RemoteFolderId);
    RemoteRoot := JSONObj.GetValue<string>('remoteBucketOrDrive',
      JSONObj.GetValue<string>('driveId', ATask.FCloudTaskData.RemoteBucketOrDrive));
    ATask.FCloudTaskData.RemoteBucketOrDrive := RemoteRoot;
    ATask.FCloudTaskData.Enabled := ATask.FEnabled;

    TypeStr := JSONObj.GetValue<string>('storageType', 'AliyunDrive');
    try
      ATask.FCloudTaskData.StorageType := ParseCloudStorageType(TypeStr);
    except
      ATask.FCloudTaskData.StorageType := cstAliyunDrive;
    end;

    DirInt := JSONObj.GetValue<Integer>('direction', 1);
    case DirInt of
      0: ATask.FCloudTaskData.Direction := ctdUpload;
      1: ATask.FCloudTaskData.Direction := ctdDownload;
    else
      ATask.FCloudTaskData.Direction := ctdTwoWay;
    end;

    ConflictInt := JSONObj.GetValue<Integer>('conflictStrategy', 2);
    case ConflictInt of
      0: ATask.FCloudTaskData.ConflictStrategy := ccsLocalPriority;
      1: ATask.FCloudTaskData.ConflictStrategy := ccsRemotePriority;
      2: ATask.FCloudTaskData.ConflictStrategy := ccsNewerWins;
      3: ATask.FCloudTaskData.ConflictStrategy := ccsSkip;
      4: ATask.FCloudTaskData.ConflictStrategy := ccsManual;
    else
      ATask.FCloudTaskData.ConflictStrategy := ccsNewerWins;
    end;

    IsEncrypted := JSONObj.GetValue<Boolean>('credentialsEncrypted', False);

    ATask.FCloudTaskData.DomainId := JSONObj.GetValue<string>('domainId', '');
    ATask.FCloudTaskData.ClientId := JSONObj.GetValue<string>('clientId', '');
    if IsEncrypted then
    begin
      ATask.FCloudTaskData.AccessToken := DecryptCredential(JSONObj.GetValue<string>('accessToken', ''));
      ATask.FCloudTaskData.RefreshToken := DecryptCredential(JSONObj.GetValue<string>('refreshToken', ''));
    end
    else
    begin
      ATask.FCloudTaskData.AccessToken := JSONObj.GetValue<string>('accessToken', '');
      ATask.FCloudTaskData.RefreshToken := JSONObj.GetValue<string>('refreshToken', '');
    end;
    ATask.FCloudTaskData.TokenExpiresAt := JSONObj.GetValue<Double>('tokenExpiresAt', 0);

    ATask.FCloudTaskData.S3AccessKey := JSONObj.GetValue<string>('s3AccessKey', '');
    if IsEncrypted then
      ATask.FCloudTaskData.S3SecretKey := DecryptCredential(JSONObj.GetValue<string>('s3SecretKey', ''))
    else
      ATask.FCloudTaskData.S3SecretKey := JSONObj.GetValue<string>('s3SecretKey', '');
    ATask.FCloudTaskData.S3Endpoint := JSONObj.GetValue<string>('s3Endpoint', '');
    ATask.FCloudTaskData.S3Region := JSONObj.GetValue<string>('s3Region', 'us-east-1');

    ATask.FCloudTaskData.OneDriveClientId := JSONObj.GetValue<string>('oneDriveClientId', '');
    ATask.FCloudTaskData.OneDriveRedirectUri := JSONObj.GetValue<string>('oneDriveRedirectUri', 'http://localhost');

    if IsEncrypted then
      ATask.FCloudTaskData.GoogleDriveClientSecret := DecryptCredential(
        JSONObj.GetValue<string>('googleDriveClientSecret',
          JSONObj.GetValue<string>('clientSecret', '')))
    else
      ATask.FCloudTaskData.GoogleDriveClientSecret := JSONObj.GetValue<string>(
        'googleDriveClientSecret', JSONObj.GetValue<string>('clientSecret', ''));
    ATask.FCloudTaskData.GoogleDriveRedirectUri := JSONObj.GetValue<string>('googleDriveRedirectUri', 'http://localhost');

    ATask.FCloudTaskData.BaiduPanAppKey := JSONObj.GetValue<string>('baiduPanAppKey', '');
    if IsEncrypted then
      ATask.FCloudTaskData.BaiduPanSecretKey := DecryptCredential(JSONObj.GetValue<string>('baiduPanSecretKey', ''))
    else
      ATask.FCloudTaskData.BaiduPanSecretKey := JSONObj.GetValue<string>('baiduPanSecretKey', '');
    ATask.FCloudTaskData.BaiduPanRemotePath := JSONObj.GetValue<string>('baiduPanRemotePath', '');

    if RemoteRoot <> '' then
      ATask.FTargetPath := RemoteRoot + '/' + ATask.FCloudTaskData.RemotePath
    else
      ATask.FTargetPath := ATask.FCloudTaskData.RemotePath;

    Result := True;
  finally
    JSONObj.Free;
  end;
end;

function TTaskManager.BuildCloudTaskRecord(
  const ATask: TOmniTask): uSyncDatabase.TCloudTaskRecord;
begin
  FillChar(Result, SizeOf(Result), 0);
  if not Assigned(ATask) then
    Exit;

  Result.TaskID := ATask.ID;
  Result.Name := ATask.Name;
  if ATask.CloudTaskData.LocalPath <> '' then
    Result.LocalPath := ATask.CloudTaskData.LocalPath
  else
    Result.LocalPath := ATask.SourcePath;

  if ATask.TargetPath <> '' then
    Result.RemotePath := ATask.TargetPath
  else if ATask.CloudTaskData.RemoteBucketOrDrive <> '' then
    Result.RemotePath := ATask.CloudTaskData.RemoteBucketOrDrive + '/' + ATask.CloudTaskData.RemotePath
  else
    Result.RemotePath := ATask.CloudTaskData.RemotePath;

  Result.IsEnabled := ATask.Enabled;
  Result.PayloadJSON := BuildCloudTaskPayloadJSON(ATask);
end;

procedure TTaskManager.LoadCloudTasks;
var
  DbTasks: TArray<uSyncDatabase.TCloudTaskRecord>;
  DbTask: uSyncDatabase.TCloudTaskRecord;
  Task: TOmniTask;
begin
  FCloudTasks.Clear;

  try
    DbTasks := FSyncDatabase.GetAllCloudTasks;
    for DbTask in DbTasks do
    begin
      Task := TOmniTask.Create;
      Task.FID := DbTask.TaskID;
      Task.FTaskType := ottCloud;
      Task.FName := DbTask.Name;
      Task.FSourcePath := DbTask.LocalPath;
      Task.FTargetPath := DbTask.RemotePath;
      Task.FEnabled := DbTask.IsEnabled;
      Task.FStatus := otsIdle;
      if not TryApplyCloudTaskPayloadJSON(Task, DbTask.PayloadJSON) then
      begin
        Task.FCloudTaskData.TaskName := Task.FName;
        Task.FCloudTaskData.LocalPath := Task.FSourcePath;
        Task.FCloudTaskData.RemotePath := DbTask.RemotePath;
        Task.FCloudTaskData.Enabled := Task.FEnabled;
      end;
      FCloudTasks.Add(Task);
    end;

    if FCloudTasks.Count > 0 then
      DoLog(TFmt('TaskManager.Core.LoadedCloudTasks', [FCloudTasks.Count]), 0);
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadCloudTasksFailed', [E.Message]), 2);
  end;
end;

procedure TTaskManager.SaveCloudTasks;
var
  Task: TOmniTask;
  RecordItem: uSyncDatabase.TCloudTaskRecord;
begin
  try
    for Task in FCloudTasks do
    begin
      RecordItem := BuildCloudTaskRecord(Task);
      FSyncDatabase.UpsertCloudTask(RecordItem);
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.SaveCloudTasksFailed', [E.Message]), 2);
  end;
end;

function TTaskManager.AddLocalTask(const Data: TLocalTaskData): TOmniTask;
var
  DbTask: uSyncDatabase.TSyncTask;
  ExistingTask: TOmniTask;
  NewID: Integer;
  NormData: TLocalTaskData;
  SyncModeValue: Integer;
  SyncDirectionValue: Integer;
  FileCategoryValue: Integer;
begin
  Result := nil;
  NormData := Data;

  // Normalize incoming integer fields to valid enum ranges.
  SyncModeValue := EnsureRange(NormData.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  SyncDirectionValue := EnsureRange(NormData.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  FileCategoryValue := EnsureRange(NormData.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));
  NormData.SyncMode := SyncModeValue;
  NormData.SyncDirection := SyncDirectionValue;
  NormData.FileCategory := FileCategoryValue;

  // 检查路径嵌套
  if IsPathNested(NormData.SourcePath, NormData.TargetPath) then
  begin
    DoLog(T('TaskManager.Core.CreateTaskFailed'), 2);
    Exit;
  end;

  ExistingTask := FindDuplicateLocalTask(NormData);
  if Assigned(ExistingTask) then
  begin
    DoLog(Format('Duplicate local task ignored: %s', [NormData.TaskName]), 1);
    Exit(ExistingTask);
  end;

  // 先写入 DataDB
  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := 0;
  DbTask.Name := NormData.TaskName;
  DbTask.SourcePath := NormData.SourcePath;
  DbTask.TargetPath := NormData.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(NormData.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(NormData.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := NormData.Enabled;
  DbTask.AutoResume := NormData.Enabled and (NormData.SyncMode = 1);
  DbTask.FilterRules := NormData.FilterRules;
  DbTask.UseDefaultExcludes := NormData.UseDefaultExcludes;
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(NormData.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    NewID := FSyncDatabase.CreateSyncTask(DbTask);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.CreateLocalTaskDbError', [E.Message]), 2);
      Exit;
    end;
  end;

  if NewID <= 0 then
  begin
    DoLog(T('TaskManager.Core.CreateLocalTaskNoDb'), 2);
    Exit;
  end;

  // 建立内存对象
  Result := TOmniTask.Create;
  Result.FID := IntToStr(NewID);
  Result.FTaskType := ottLocal;
  Result.FName := NormData.TaskName;
  Result.FSourcePath := NormData.SourcePath;
  Result.FTargetPath := NormData.TargetPath;
  Result.FEnabled := NormData.Enabled;
  Result.FStatus := otsIdle;
  Result.FLocalTaskData := NormData;
  
  FLocalTasks.Add(Result);
  DoLog(TFmt('TaskManager.Core.CreatedLocalTask', [NormData.TaskName]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
  
  // 任务创建后自动启动同步
  if Result.Enabled then
  begin
    DoLog(TFmt('TaskManager.Core.AutoStartTask', [NormData.TaskName]), 0);
    StartLocalTask(Result.ID);
  end;
end;

function TTaskManager.UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
var
  Task: TOmniTask;
  DbTask: uSyncDatabase.TSyncTask;
  DbID: Integer;
  ExistingTask: TOmniTask;
  NormData: TLocalTaskData;
begin
  Result := False;
  NormData := Data;
  NormData.SyncMode := EnsureRange(NormData.SyncMode, Ord(Low(uSyncDatabase.TSyncMode)), Ord(High(uSyncDatabase.TSyncMode)));
  NormData.SyncDirection := EnsureRange(NormData.SyncDirection, Ord(Low(uSyncDatabase.TSyncDirection)), Ord(High(uSyncDatabase.TSyncDirection)));
  NormData.FileCategory := EnsureRange(NormData.FileCategory, Ord(Low(uSyncDatabase.TFileCategory)), Ord(High(uSyncDatabase.TFileCategory)));

  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;

  // 调用方未携带排除规则时沿用存量值：DB 只走这条更新路径，空串写库等于清空用户配置
  if NormData.FilterRules = '' then
    NormData.FilterRules := Task.FLocalTaskData.FilterRules;

  // 检查路径嵌套
  if IsPathNested(NormData.SourcePath, NormData.TargetPath) then
  begin
    DoLog(T('TaskManager.Core.UpdateTaskFailed'), 2);
    Exit;
  end;

  ExistingTask := FindDuplicateLocalTask(NormData, TaskID);
  if Assigned(ExistingTask) then
  begin
    DoLog(Format('Duplicate local task update ignored: %s', [NormData.TaskName]), 1);
    Exit;
  end;
  
  // 更新内存对象
  Task.FName := NormData.TaskName;
  Task.FSourcePath := NormData.SourcePath;
  Task.FTargetPath := NormData.TargetPath;
  Task.FEnabled := NormData.Enabled;
  Task.FLocalTaskData := NormData;

  // 更新 DataDB
  if not TryStrToInt(Task.ID, DbID) then
  begin
    DoLog(TFmt('TaskManager.Core.UpdateLocalTaskInvalidIdFmt', [Task.ID]), 2);
    Exit;
  end;

  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := DbID;
  DbTask.Name := NormData.TaskName;
  DbTask.SourcePath := NormData.SourcePath;
  DbTask.TargetPath := NormData.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(NormData.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(NormData.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := NormData.Enabled;
  DbTask.AutoResume := Task.AutoResume;
  DbTask.FilterRules := NormData.FilterRules;
  DbTask.UseDefaultExcludes := NormData.UseDefaultExcludes;
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(NormData.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    if not FSyncDatabase.UpdateSyncTask(DbTask) then
    begin
      DoLog(T('TaskManager.Core.UpdateLocalTaskDbFailed'), 2);
      Exit;
    end;
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.UpdateLocalTaskDbError', [E.Message]), 2);
      Exit;
    end;
  end;
  
  Result := True;
  DoLog(TFmt('TaskManager.Core.UpdatedLocalTask', [Data.TaskName]), 0);
  if not NormData.Enabled then
    SetLocalTaskResumeState(TaskID, False);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteLocalTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
  DbID: Integer;
  DbDeleted: Boolean;
begin
  Result := False;
  for I := FLocalTasks.Count - 1 downto 0 do
  begin
    if FLocalTasks[I].ID = TaskID then
    begin
      Task := FLocalTasks[I];

      // 删除前先停止任务（尤其是实时同步），避免后台引擎继续运行
      try
        StopLocalTask(Task.ID);
      except
      end;
      SetLocalTaskResumeState(Task.ID, False);
      
      DbDeleted := False;
      if not TryStrToInt(Task.ID, DbID) then
      begin
        DoLog(TFmt('TaskManager.Core.UpdateLocalTaskInvalidIdFmt', [Task.ID]), 2);
        Exit(False);
      end;

      try
        DbDeleted := Assigned(FSyncDatabase) and FSyncDatabase.DeleteSyncTask(DbID);
        if not DbDeleted then
        begin
          DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbWarning', [Task.Name]), 1);
          Exit(False);
        end;
      except
        on E: Exception do
        begin
          DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbError', [E.Message]), 2);
          Exit(False);
        end;
      end;
      
      DoLog(TFmt('TaskManager.Core.DeletedLocalTask', [Task.Name]), 0);
      
      // 触发 UI 事件
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
        
      FLocalTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskSource, TaskTarget: string;
  LocalDatabase: TSyncDatabase;
  DBPath: string;
  CancelEvent: TEvent;
  IsRealtimeMode: Boolean;
  WorkerThread: TThread;
  EffectiveLogInterval: Integer;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 检查是否已在运行
  if FRunningTaskIDs.Contains(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.TaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;
  
  // 检查是否已有实时同步引擎在运行
  if FRealtimeEngines.ContainsKey(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.RealtimeTaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;
  
  // 记录运行中的任务
  FRunningTaskIDs.Add(TaskID);
  
  // 创建取消令牌
  CancelEvent := TEvent.Create(nil, True, False, '');
  FCancelTokens.AddOrSetValue(TaskID, CancelEvent);
  
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  SetLocalTaskResumeState(TaskID, True);
  DoLog(TFmt('TaskManager.Core.StartedLocalTask', [Task.Name]), 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 复制任务参数用于线程
  TaskName := Task.Name;
  TaskSource := Task.SourcePath;
  TaskTarget := Task.TargetPath;
  DBPath := FSyncDatabase.DatabasePath;
  var TaskFileCategory := Task.LocalTaskData.FileCategory;
  var TaskIntID := StrToIntDef(Task.ID, 0);
  var TaskSyncDirection := Task.LocalTaskData.SyncDirection;
  var TaskSyncMode := Task.LocalTaskData.SyncMode;
  IsRealtimeMode := (TaskSyncMode = 1);
  if IsRealtimeMode then
    Task.FRuntimePhase := otrpPreparing
  else
    Task.FRuntimePhase := otrpNone;
  
  // 异步执行同步任务
  WorkerThread := TThread.CreateAnonymousThread(
    procedure
    var
      EngineTask: uSyncEngine.TSyncTask;
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
      KeepAlive: Boolean;
      QueueThread: TThread;
      FailureMessage: string;
    begin
      LocalDatabase := nil;
      EngineTask := nil;
      WasCancelled := False;
      KeepAlive := False;
      QueueThread := TThread.CurrentThread;
      FailureMessage := '';
      try
        // 检查是否在开始前已取消
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
          Exit;
        end;
        
        // 创建独立的数据库连接
        LocalDatabase := TSyncDatabase.Create(DBPath);
        LocalDatabase.Connect;
        
        EngineTask := uSyncEngine.TSyncTask.CreateWithDatabase(LocalDatabase);
        try
          EngineTask.TaskID := TaskIntID;
          EngineTask.Name := TaskName;
          EngineTask.SourcePath := TaskSource;
          EngineTask.TargetPath := TaskTarget;
          // 设置同步模式：0=手动, 1=实时
          if IsRealtimeMode then
            EngineTask.Mode := uSyncDatabase.smRealtime
          else
            EngineTask.Mode := uSyncDatabase.smManual;
          // 设置同步方向：0=源→目标, 1=目标→源, 2=双向
          case TaskSyncDirection of
            0: EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
            1: EngineTask.SyncDirection := uSyncDatabase.sdTargetToSource;
            2: EngineTask.SyncDirection := uSyncDatabase.sdBidirectional;
          else
            EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
          end;
          EngineTask.Enabled := True;
          
          // 应用全局同步默认参数（来自设置）
          var Defaults := AppConfig.SyncTaskDefaults;
          EngineTask.UseParallelCopy := Defaults.UseParallelCopy;
          EngineTask.ParallelCopyThreads := Defaults.ParallelCopyThreads;
          EngineTask.UseHashComparison := Defaults.UseHashComparison;
          EffectiveLogInterval := Defaults.LogIntervalFiles;
          if (not FDispatchLogOnMainThread) and IsRealtimeMode and
             (EffectiveLogInterval > 0) and (EffectiveLogInterval < 500) then
            EffectiveLogInterval := 500;
          EngineTask.LogIntervalFiles := EffectiveLogInterval;
          EngineTask.RealtimeIntervalMs := Defaults.RealtimeIntervalMs;
          
          // 用户自定义排除规则 + 文件类型内置规则, 缺一不可
          // (否则 UI 配的 filter_rules 只落库不生效 — 缺陷C/D/E/WO-0274-D4 闭环)
          EngineTask.IgnoreRulesText := Task.LocalTaskData.FilterRules;
          var CategoryIgnore := GetFileCategoryIgnore(TaskFileCategory);
          if CategoryIgnore <> '' then
          begin
            if EngineTask.IgnoreRulesText <> '' then
              EngineTask.IgnoreRulesText := EngineTask.IgnoreRulesText + #10 + CategoryIgnore
            else
              EngineTask.IgnoreRulesText := CategoryIgnore;
          end;
          EngineTask.UseDefaultExcludes := Task.LocalTaskData.UseDefaultExcludes;

          // 设置取消令牌供引擎检查
          EngineTask.CancelEvent := CancelEvent;
          
          // 设置进度回调
          var ProgressHelper := TSyncProgressHelper.Create(Self, TaskID);
          FProgressHelpers.AddOrSetValue(TaskID, ProgressHelper);
          EngineTask.OnProgress := ProgressHelper.HandleProgress;
          
          // 设置完成回调（用于记录同步结果到 UI 日志）
          var CompleteHelper := TSyncCompleteHelper.Create(Self, TaskID, TaskName);
          FCompleteHelpers.AddOrSetValue(TaskID, CompleteHelper);
          EngineTask.OnComplete := CompleteHelper.HandleComplete;
          
          // 设置日志回调（用于转发文件级日志到 UI）
          var LogHelper := TSyncLogHelper.Create(Self, TaskName);
          FLogHelpers.AddOrSetValue(TaskID, LogHelper);
          EngineTask.OnLog := LogHelper.HandleLog;

          // 实时模式：先启动 Watcher 立即捕获新变化，再后台节流补偿扫描
          // 手动模式：保持原有全速扫描行为
          if IsRealtimeMode then
          begin
            // 检查是否被取消
            if CancelEvent.WaitFor(0) = wrSignaled then
              WasCancelled := True;

            if not WasCancelled then
            begin
              // 实时模式：保持 EngineTask/LocalDatabase 存活，并启动文件监控
              KeepAlive := not FIsDestroying;
              if KeepAlive then
              begin
                EngineTask.Start;  // 先启动 Watcher，立即捕获新变化

                // Register engine/db on main thread (no Synchronize)
                TThread.Queue(QueueThread,
                  procedure
                  begin
                    if FIsDestroying then Exit;
                    if CancelEvent.WaitFor(0) = wrSignaled then
                      Exit;
                    var IsNew := not FRealtimeEngines.ContainsKey(TaskID);
                    FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                    FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                    LocalTask := GetTaskByID(TaskID);
                    if Assigned(LocalTask) then
                    begin
                      LocalTask.FStatus := otsRunning;
                      LocalTask.FRuntimePhase := otrpWatchingAndScanning;
                      LocalTask.FWatcherHealthText := EngineTask.GetWatcherHealthText;
                      LocalTask.FLastSync := Now;
                      if Assigned(FOnTaskUpdated) then
                        FOnTaskUpdated(Self, LocalTask);
                    end;
                    if IsNew then
                      DoLog(TFmt('TaskManager.Core.StartingRealtimeMonitor', [TaskName]), 0);
                  end);

                // 后台节流补偿扫描（降低磁盘 IO / 峰值内存压力）
                if WaitForRealtimeStartupScanSlot(CancelEvent) then
                begin
                  try
                    if WaitForCancelableDelay(CancelEvent, FRealtimeStartupScanDelayMs) then
                      EngineTask.ExecuteThrottled
                    else
                    begin
                      WasCancelled := True;
                      KeepAlive := False;
                    end;
                  finally
                    ReleaseRealtimeStartupScanSlot;
                  end;
                end
                else
                begin
                  WasCancelled := True;
                  KeepAlive := False;
                end;

                if CancelEvent.WaitFor(0) = wrSignaled then
                begin
                  WasCancelled := True;
                  KeepAlive := False;
                end;
              end;
            end;
          end
          else
          begin
            // 手动模式：全速执行一次完整同步
            EngineTask.Execute;

            // 检查是否被取消
            if CancelEvent.WaitFor(0) = wrSignaled then
              WasCancelled := True;
          end;
          
          // 同步完成（禁止 Synchronize）
          TThread.Queue(QueueThread,
            procedure
            var
              Evt: TEvent;
              IsActiveRealtime: Boolean;
            begin
              // NOTE: 这里不要在 FIsDestroying 时直接 Exit；
              // 否则删除任务/退出应用时容易留下 CancelToken/RunningIDs，导致状态卡死。

              // NOTE: 由于 TThread.Queue 的执行顺序在复杂 UI 场景下可能被其它队列任务打断，
              // 这里不依赖“提前注册”的队列回调；在完成回调里做一次兜底注册，避免实时任务被误判为单次同步。
              if IsRealtimeMode and KeepAlive and (not WasCancelled) and (not FIsDestroying) then
              begin
                if not FRealtimeEngines.ContainsKey(TaskID) then
                begin
                  FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                  FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                  DoLog(TFmt('TaskManager.Core.StartingRealtimeMonitor', [TaskName]), 0);
                end;
              end;

              IsActiveRealtime := IsRealtimeMode and KeepAlive and (not WasCancelled) and FRealtimeEngines.ContainsKey(TaskID);

              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                if WasCancelled then
                begin
                  LocalTask.FStatus := otsPaused;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  if FIsDestroying and IsRealtimeMode then
                    SetLocalTaskResumeState(TaskID, True)
                  else
                    SetLocalTaskResumeState(TaskID, False);
                  DoLog(TFmt('TaskManager.Core.CancelledLocalTask', [TaskName]), 1);
                end
                else if IsActiveRealtime then
                begin
                  // 实时模式：保持运行状态（仅当仍处于实时运行）
                  LocalTask.FStatus := otsRunning;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  LocalTask.FLastSync := Now;
                  SetLocalTaskResumeState(TaskID, True);
                  DoLog(TFmt('TaskManager.Core.StartedRealtimeSync', [TaskName]), 0);
                end
                else if IsRealtimeMode then
                begin
                  // 实时任务已被停止/删除（避免队列回调把状态改回 Running）
                  LocalTask.FStatus := otsPaused;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  if FIsDestroying then
                    SetLocalTaskResumeState(TaskID, True)
                  else
                    SetLocalTaskResumeState(TaskID, False);
                end
                else
                begin
                  // 手动模式：完成后清理
                  LocalTask.FStatus := otsComplete;
                  LocalTask.FProgress := 100;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  LocalTask.FLastSync := Now;
                  SetLocalTaskResumeState(TaskID, False);
                  DoLog(TFmt('TaskManager.Core.CompletedLocalTask', [TaskName]), 0);
                  RecordTaskMRU(LocalTask);  // Record to MRU history
                end;

                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;

              // 非实时保活（或已取消/停止/删除）：清理运行标记与令牌
              if WasCancelled or (not IsActiveRealtime) then
              begin
                if Assigned(FRealtimeEngines) and FRealtimeEngines.ContainsKey(TaskID) then
                  FRealtimeEngines.Remove(TaskID);

                if Assigned(FRealtimeDatabases) and FRealtimeDatabases.ContainsKey(TaskID) then
                  FRealtimeDatabases.Remove(TaskID);

                FRunningTaskIDs.Remove(TaskID);

                if FCancelTokens.TryGetValue(TaskID, Evt) then
                begin
                  FCancelTokens.Remove(TaskID);
                  Evt.Free;
                end;

                // 清理 helper（字典拥有对象）
                FProgressHelpers.Remove(TaskID);
                FCompleteHelpers.Remove(TaskID);
                FLogHelpers.Remove(TaskID);
              end;

              ReleaseLocalWorkerThread(TaskID, WorkerThread);
            end);
        except
          on E: Exception do
          begin
            FailureMessage := E.Message;
            TThread.Queue(QueueThread,
              procedure
              var
                Evt: TEvent;
              begin
                // 同上：不要因为 FIsDestroying 直接 Exit，至少做清理

                LocalTask := GetTaskByID(TaskID);
                if Assigned(LocalTask) then
                begin
                  LocalTask.FStatus := otsError;
                  LocalTask.FRuntimePhase := otrpNone;
                  LocalTask.FWatcherHealthText := '';
                  SetLocalTaskResumeState(TaskID, False);
                  DoLog(TFmt('TaskManager.Core.FailedLocalTask', [TaskName, FailureMessage]), 2);
                  if Assigned(FOnTaskUpdated) then
                    FOnTaskUpdated(Self, LocalTask);
                end;

                if Assigned(FRealtimeEngines) and FRealtimeEngines.ContainsKey(TaskID) then
                  FRealtimeEngines.Remove(TaskID);

                if Assigned(FRealtimeDatabases) and FRealtimeDatabases.ContainsKey(TaskID) then
                  FRealtimeDatabases.Remove(TaskID);

                FRunningTaskIDs.Remove(TaskID);

                if FCancelTokens.TryGetValue(TaskID, Evt) then
                begin
                  FCancelTokens.Remove(TaskID);
                  Evt.Free;
                end;

                FProgressHelpers.Remove(TaskID);
                FCompleteHelpers.Remove(TaskID);
                FLogHelpers.Remove(TaskID);

                ReleaseLocalWorkerThread(TaskID, WorkerThread);
              end);
          end;
        end;
        // 如果不是实时模式或未保持存活，释放资源
        if (EngineTask <> nil) and (not KeepAlive) then
          EngineTask.Free;
      finally
        // 如果不是实时模式或未保持存活，释放数据库连接
        if not KeepAlive then
          FreeAndNil(LocalDatabase);
      end;
    end);
  WorkerThread.FreeOnTerminate := False;
  FLocalWorkerThreads.AddOrSetValue(TaskID, WorkerThread);
  WorkerThread.Start;
end;

procedure TTaskManager.StopLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
  WorkerThread: TThread;
  WorkerStillRunning: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;

  WorkerStillRunning := Assigned(FLocalWorkerThreads) and
    FLocalWorkerThreads.TryGetValue(TaskID, WorkerThread) and Assigned(WorkerThread);
  
  // 检查是否有实时同步引擎在运行
  if FRealtimeEngines.TryGetValue(TaskID, RealtimeEngine) then
  begin
    DoLog(TFmt('TaskManager.Core.StoppedRealtimeSync', [Task.Name]), 1);
    SetLocalTaskResumeState(TaskID, False);

    // 先发出取消信号，避免实时任务正在执行 Execute/ExecuteIncremental 时停不下来
    if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
      CancelEvent.SetEvent;

    try
      RealtimeEngine.Stop;
    except
    end;
    FRealtimeEngines.Remove(TaskID);
    
    // 释放对应的数据库连接
    if FRealtimeDatabases.TryGetValue(TaskID, RealtimeDb) then
    begin
      if not WorkerStillRunning then
      begin
        try
          RealtimeDb.Free;
        except
        end;
      end;
      FRealtimeDatabases.Remove(TaskID);
    end;
    
    if not WorkerStillRunning then
    begin
      // 只有在没有初始补偿扫描线程运行时，才能立即释放这些对象
      if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
      begin
        FCancelTokens.Remove(TaskID);
        CancelEvent.Free;
      end;

      FProgressHelpers.Remove(TaskID);
      FCompleteHelpers.Remove(TaskID);
      FLogHelpers.Remove(TaskID);
      FRunningTaskIDs.Remove(TaskID);
      RealtimeEngine.Free;
    end;

    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TFmt('TaskManager.Core.StoppedRealtimeSync', [Task.Name]), 0);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  // 发送取消信号（用于普通同步任务）
  else if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
  begin
    SetLocalTaskResumeState(TaskID, False);
    CancelEvent.SetEvent;
    // 立即更新状态为暂停，不等待线程响应
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TFmt('TaskManager.Core.SendingCancelSignal', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  else
  begin
    // 任务未在运行，直接更新状态
    SetLocalTaskResumeState(TaskID, False);
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
    Task.FWatcherHealthText := '';
    DoLog(TFmt('TaskManager.Core.PausedLocalTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsTaskRunning(const TaskID: string): Boolean;
begin
  Result := FRunningTaskIDs.Contains(TaskID) or FRealtimeEngines.ContainsKey(TaskID);
end;

procedure TTaskManager.CancelTask(const TaskID: string);
var
  Task: TOmniTask;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) then Exit;
  
  if FRunningTaskIDs.Contains(TaskID) then
  begin
    FRunningTaskIDs.Remove(TaskID);
    SetLocalTaskResumeState(TaskID, False);
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.CancelledTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsSyncthingInstalled: Boolean;
begin
  Result := False;
  try
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Enter;
    try
      Result := Assigned(FSyncthingProcess) and FSyncthingProcess.FindSyncthing;
    finally
      if Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
  end;
end;

function TTaskManager.GetSyncthingPath: string;
begin
  Result := '';
  try
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Enter;
    try
      if Assigned(FSyncthingProcess) then
        Result := FSyncthingProcess.SyncthingPath;
    finally
      if Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
  end;
end;

function TTaskManager.AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
var
  Existing: TOmniTask;
begin
  Result := nil;
  for Existing in FRemoteTasks do
  begin
    if SameText(Existing.RemoteTaskData.FolderID, Data.FolderID) then
    begin
      DoLog(TFmt('TaskManager.Core.DuplicateRemoteTask', [Data.FolderLabel]), 1);
      Exit(Existing);
    end;
  end;

  Result := TOmniTask.Create;
  Result.FID := Data.FolderID;
  Result.FTaskType := ottRemote;
  Result.FName := Data.FolderLabel;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := T('TaskManager.Core.RemoteTargetPath');
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FRemoteTaskData := Data;
  
  FRemoteTasks.Add(Result);
  DoLog(TFmt('TaskManager.Core.CreatedRemoteTask', [Data.FolderLabel]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
var
  Task: TOmniTask;
  UpdatedData: TRemoteTaskData;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;

  UpdatedData := Data;
  UpdatedData.FolderID := Task.ID;

  Task.FName := UpdatedData.FolderLabel;
  Task.FSourcePath := UpdatedData.LocalPath;
  Task.FEnabled := UpdatedData.Enabled;
  Task.FRemoteTaskData := UpdatedData;

  Result := True;
  DoLog(TFmt('TaskManager.Core.UpdatedRemoteTask', [UpdatedData.FolderLabel]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteRemoteTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
  FolderRemoved: Boolean;
  ExistingFolders: TObjectList<TSTFolder>;
  FolderExists: Boolean;
  Folder: TSTFolder;
  ConfigFile: string;
begin
  Result := False;
  for I := FRemoteTasks.Count - 1 downto 0 do
  begin
    if FRemoteTasks[I].ID = TaskID then
    begin
      Task := FRemoteTasks[I];
      FolderRemoved := False;
      try
        if Assigned(FSyncthingProcess) then
        begin
          FSyncthingProcess.FindSyncthing;
          if Assigned(FSyncthingAPI) then
          begin
            FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
            FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
          end;
        end;
        FolderRemoved := FSyncthingAPI.RemoveFolder(Task.RemoteTaskData.FolderID);
      except
        FolderRemoved := False;
      end;
      if not FolderRemoved then
      begin
        ExistingFolders := nil;
        FolderExists := False;
        try
          ExistingFolders := FSyncthingAPI.GetFolders;
          for Folder in ExistingFolders do
            if SameText(Folder.FolderID, Task.RemoteTaskData.FolderID) then
            begin
              FolderExists := True;
              Break;
            end;
        except
          FolderExists := True;
        end;
        FreeAndNil(ExistingFolders);

        if not FolderExists then
          FolderRemoved := True
        else
        begin
          ConfigFile := '';
          if Assigned(FSyncthingProcess) and (Trim(FSyncthingProcess.ConfigPath) <> '') then
            ConfigFile := TPath.Combine(FSyncthingProcess.ConfigPath, 'config.xml');
          if (ConfigFile = '') or not TFile.Exists(ConfigFile) then
            FolderRemoved := True;
        end;
      end;
      if not FolderRemoved then
      begin
        DoLog(TFmt('TaskManager.Core.DeleteRemoteTaskFolderWarning', [Task.Name]), 1);
        Exit(False);
      end;
      DoLog(TFmt('TaskManager.Core.DeletedRemoteTask', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FRemoteTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
  Folder: TSTFolder;
  ExistingFolder: TSTFolder;
  ExistingFolders: TObjectList<TSTFolder>;
  DeviceList: TArray<string>;
  RemoteDeviceCount: Integer;
  I: Integer;
  ErrorMsg: string;
  FolderUpdated: Boolean;
  UseConfigFallback: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;

  RemoteDeviceCount := Length(Task.RemoteTaskData.DeviceIDs);
  if RemoteDeviceCount = 0 then
  begin
    Task.FStatus := otsError;
    DoLog(T('TaskManager.Core.RemoteSyncMissingDevices'), 2);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
    Exit;
  end;

  // 更新状态为正在连接
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(T('TaskManager.Core.RemoteSyncConnecting'), 0);
  DoLog(TFmt('TaskManager.Core.RemoteSyncPreparingFmt',
    [Task.RemoteTaskData.FolderLabel, Task.RemoteTaskData.LocalPath, RemoteDeviceCount]), 0);
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 尝试通过 Syncthing API 启动文件夹同步
  try
    FolderUpdated := False;
    UseConfigFallback := False;

    SetLength(DeviceList, Length(Task.RemoteTaskData.DeviceIDs) + 1);
    DeviceList[0] := '';
    for I := 0 to High(Task.RemoteTaskData.DeviceIDs) do
      DeviceList[I + 1] := Task.RemoteTaskData.DeviceIDs[I];

    if EnsureSyncthingConnected then
    begin
      DoLog(T('TaskManager.Core.RemoteSyncConfiguring'), 0);
      DeviceList[0] := FSyncthingAPI.SystemStatus.MyID;
    end
    else if EnsureSyncthingProcessReady then
    begin
      UseConfigFallback := True;
      DoLog('Syncthing GUI/API unavailable, switching to config.xml fallback', 1);

      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;

      // 回退路径：从本机 device ID（config.xml 解析或 SystemStatus）取本机槽位，
      // 绝不能用 ExistingDevices[0] —— config.xml 中 device[0] 可能是远程设备
      // （实测本机配置里远程 KKM6RHY 排在第一位），会导致文件夹设备列表错位。
      DeviceList[0] := GetSyncthingLocalDeviceID;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := T('TaskManager.Core.RemoteSyncConnectionFailed');
      if GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI) <> '' then
        ErrorMsg := ErrorMsg + ': ' + GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      DoLog(ErrorMsg, 2);
      DoLog(T('TaskManager.Core.RemoteSyncNotConnectedHint'), 1);
      Exit;
    end;

    // GetFolders 返回的是 TSyncthingAPI 内部的 FFolders 列表，所有权归 API，不能释放。
    ExistingFolders := FSyncthingAPI.GetFolders;
    ExistingFolder := nil;
    for Folder in ExistingFolders do
    begin
      if SameText(Folder.FolderID, Task.RemoteTaskData.FolderID) then
      begin
        ExistingFolder := Folder;
        Break;
      end;
    end;

    if Assigned(ExistingFolder) then
    begin
      ExistingFolder.DisplayLabel := Task.RemoteTaskData.FolderLabel;
      ExistingFolder.Path := Task.RemoteTaskData.LocalPath;
      ExistingFolder.Devices := DeviceList;
      ExistingFolder.Paused := False;
      FolderUpdated := FSyncthingAPI.UpdateFolder(ExistingFolder);
      if FolderUpdated and (not UseConfigFallback) then
        FSyncthingAPI.ResumeFolder(Task.RemoteTaskData.FolderID);
    end
    else
    begin
      Folder := TSTFolder.Create;
      try
        Folder.FolderID := Task.RemoteTaskData.FolderID;
        Folder.DisplayLabel := Task.RemoteTaskData.FolderLabel;
        Folder.Path := Task.RemoteTaskData.LocalPath;
        Folder.Paused := False;
        Folder.Devices := DeviceList;
        FolderUpdated := FSyncthingAPI.AddFolder(Folder);
      finally
        Folder.Free;
      end;
    end;

    if FolderUpdated and UseConfigFallback then
      FolderUpdated := FSyncthingProcess.Start;

    if FolderUpdated then
    begin
      Task.FStatus := otsRunning;
      Task.FEnabled := True;
      DoLog(TFmt('TaskManager.Core.RemoteSyncStarted', [Task.Name]), 0);

      if not UseConfigFallback then
      begin
        DoLog(T('TaskManager.Core.RemoteSyncScanning'), 0);
        FSyncthingAPI.ScanFolder(Task.RemoteTaskData.FolderID);
      end;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := T('TaskManager.Core.RemoteSyncAddFolderFailed');
      if GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI) <> '' then
        ErrorMsg := ErrorMsg + ': ' + GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI);
      DoLog(TFmt('TaskManager.Core.RemoteSyncStartFailed', [ErrorMsg]), 2);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsError;
      DoLog(TFmt('TaskManager.Core.RemoteSyncStartException', [E.Message]), 2);
      DoLog(T('TaskManager.Core.RemoteSyncRetryHint'), 1);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

procedure TTaskManager.StopRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
  PausedOk: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  // 通过 Syncthing API 暂停文件夹
  try
    if EnsureSyncthingConnected then
    begin
      FSyncthingAPI.GetFolders;
      PausedOk := FSyncthingAPI.PauseFolder(Task.RemoteTaskData.FolderID);
      if PausedOk then
      begin
        Task.FStatus := otsPaused;
        DoLog(TFmt('TaskManager.Core.RemoteSyncPaused', [Task.Name]), 1);
      end
      else
      begin
        Task.FStatus := otsPaused;  // 即使 API 失败也标记为暂停
        DoLog(TFmt('TaskManager.Core.RemoteSyncPausedApiError', [Task.Name]), 1);
      end;
    end
    else if EnsureSyncthingProcessReady then
    begin
      if FSyncthingProcess.IsRunning then
        FSyncthingProcess.Stop;

      FSyncthingAPI.GetFolders;
      PausedOk := FSyncthingAPI.PauseFolder(Task.RemoteTaskData.FolderID);
      if PausedOk then
        FSyncthingProcess.Start;

      Task.FStatus := otsPaused;
      if PausedOk then
        DoLog(TFmt('TaskManager.Core.RemoteSyncPaused', [Task.Name]), 1)
      else
        DoLog(TFmt('TaskManager.Core.RemoteSyncPausedApiError', [Task.Name]), 1);
    end
    else
    begin
      Task.FStatus := otsPaused;
      DoLog(T('TaskManager.Core.RemoteSyncPausedNotConnected'), 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsPaused;
      DoLog(TFmt('TaskManager.Core.RemoteSyncPauseException', [E.Message]), 2);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

{ Cloud Tasks }

function TTaskManager.AddCloudTask(const Data: TCloudTaskData): TOmniTask;
begin
  Result := TOmniTask.Create;
  Result.FID := 'cloud_' + GenerateTaskID;
  Result.FTaskType := ottCloud;
  Result.FName := Data.TaskName;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := Data.RemoteBucketOrDrive + '/' + Data.RemotePath;
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FCloudTaskData := Data;

  FCloudTasks.Add(Result);
  SaveCloudTasks;  // 持久化
  DoLog(TFmt('TaskManager.Core.CreatedCloudTask', [Data.TaskName]), 0);

  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
var
  Task: TOmniTask;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  Task.FName := Data.TaskName;
  Task.FSourcePath := Data.LocalPath;
  Task.FTargetPath := Data.RemoteBucketOrDrive + '/' + Data.RemotePath;
  Task.FEnabled := Data.Enabled;
  Task.FCloudTaskData := Data;

  Result := True;
  SaveCloudTasks;  // 持久化
  DoLog(TFmt('TaskManager.Core.UpdatedCloudTask', [Data.TaskName]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteCloudTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
begin
  Result := False;
  for I := FCloudTasks.Count - 1 downto 0 do
  begin
    if FCloudTasks[I].ID = TaskID then
    begin
      Task := FCloudTasks[I];
      try
        FSyncDatabase.DeleteCloudTask(TaskID);
      except
        on E: Exception do
          DoLog(TFmt('TaskManager.Core.SaveCloudTasksFailed', [E.Message]), 2);
      end;
      DoLog(TFmt('TaskManager.Core.DeletedCloudTask', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FCloudTasks.Delete(I);
      SaveCloudTasks;  // 持久化
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskLocal, TaskRemotePath, TaskDriveId, TaskRemoteFolderId: string;
  TaskDomainId, TaskAccessToken, TaskRefreshToken, TaskClientId: string;
  TaskClientSecret, TaskGoogleDriveRedirectUri: string;
  TaskTokenExpiresAt: TDateTime;
  TaskDirection: TCloudTaskDirection;
  TaskStorageType: TCloudStorageType;
  CancelEvent: TEvent;
  // S3 params
  TaskS3AccessKey, TaskS3SecretKey, TaskS3Endpoint, TaskS3Region: string;
  TaskConflictStrategy: TCloudConflictStrategy;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  if FRunningTaskIDs.Contains(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.TaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;

  FRunningTaskIDs.Add(TaskID);

  CancelEvent := TEvent.Create(nil, True, False, '');
  FCancelTokens.AddOrSetValue(TaskID, CancelEvent);

  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(TFmt('TaskManager.Core.StartedCloudTask', [Task.Name]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);

  // Copy task params
  TaskName := Task.Name;
  TaskLocal := Task.CloudTaskData.LocalPath;
  TaskRemotePath := Task.CloudTaskData.RemotePath;
  TaskRemoteFolderId := Task.CloudTaskData.RemoteFolderId;
  TaskDriveId := Task.CloudTaskData.RemoteBucketOrDrive;  // S3: Bucket
  TaskDirection := Task.CloudTaskData.Direction;
  TaskStorageType := Task.CloudTaskData.StorageType;
  // Auth info (Aliyun)
  TaskDomainId := Task.CloudTaskData.DomainId;
  TaskClientId := Task.CloudTaskData.ClientId;
  TaskClientSecret := Task.CloudTaskData.GoogleDriveClientSecret;
  TaskGoogleDriveRedirectUri := Task.CloudTaskData.GoogleDriveRedirectUri;
  TaskAccessToken := Task.CloudTaskData.AccessToken;
  TaskRefreshToken := Task.CloudTaskData.RefreshToken;
  TaskTokenExpiresAt := Task.CloudTaskData.TokenExpiresAt;
  // Auth info (S3)
  TaskS3AccessKey := Task.CloudTaskData.S3AccessKey;
  TaskS3SecretKey := Task.CloudTaskData.S3SecretKey;
  TaskS3Endpoint := Task.CloudTaskData.S3Endpoint;
  TaskS3Region := Task.CloudTaskData.S3Region;
  // Conflict strategy
  TaskConflictStrategy := Task.CloudTaskData.ConflictStrategy;

  TThread.CreateAnonymousThread(
    procedure
    var
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
      Evt: TEvent;
      Cli: TAliyunDriveClient;
      Cfg: TAliyunDriveConfig;
      Items: TArray<TCloudObject>;
      Item: TCloudObject;
      LocalFile: string;
      R: TCloudResult;
      DownloadedCount, TotalCount: Integer;
      ParentFileId: string;
      TokenRefreshed: Boolean;
    begin
      WasCancelled := False;
      Cli := nil;
      TokenRefreshed := False;
      try
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
          Exit;
        end;

        // Only Aliyun Drive is currently supported for cloud download
        if TaskStorageType = cstAliyunDrive then
        begin
          Cfg := TAliyunDriveConfig.Create;
          Cfg.DomainId := TaskDomainId;
          Cfg.DriveId := TaskDriveId;
          Cfg.AccessToken := TaskAccessToken;
          Cfg.RefreshToken := TaskRefreshToken;
          Cfg.TokenExpiresAt := TaskTokenExpiresAt;
          Cli := TAliyunDriveClient.Create(Cfg, True);

          // Check if token is expired or about to expire (within 5 minutes)
          if (TaskTokenExpiresAt > 0) and (TaskTokenExpiresAt < Now + (5 / 1440)) then
          begin
            DoLogSync('Cloud: Token expired or expiring soon, refreshing...', 0);
            R := Cli.RefreshAccessToken(TaskRefreshToken, TaskClientId);
            if R.Success then
            begin
              DoLogSync('Cloud: Token refreshed successfully', 0);
              TokenRefreshed := True;
              // Update task data with new tokens (on main thread)
              TThread.Queue(nil,
                procedure
                var LT: TOmniTask;
                begin
                  if FIsDestroying then Exit;
                  LT := GetTaskByID(TaskID);
                  if Assigned(LT) then
                  begin
                    LT.FCloudTaskData.AccessToken := Cli.Config.AccessToken;
                    LT.FCloudTaskData.RefreshToken := Cli.Config.RefreshToken;
                    LT.FCloudTaskData.TokenExpiresAt := Cli.Config.TokenExpiresAt;
                    SaveCloudTasks;  // 持久化新 Token
                  end;
                end);
            end
            else
            begin
              DoLogSync('Cloud: Token refresh failed - ' + R.ErrorMessage, 2);
              // Continue anyway, maybe the old token still works
            end;
          end;

          // 下载功能 - 支持递归子目录
          if TaskDirection in [ctdDownload, ctdTwoWay] then
          begin
            ParentFileId := TaskRemoteFolderId;
            if ParentFileId = '' then ParentFileId := TaskRemotePath;
            if ParentFileId = '' then ParentFileId := 'root';
            DoLogSync('Cloud: listing remote folder recursively ' + ParentFileId + '...', 0);

            // BFS to collect all files with relative paths and metadata
            // Store: FileId, RelPath, Size, LastModified using parallel lists
            var DlFileIds: TList<string> := TList<string>.Create;
            var DlRelPaths: TList<string> := TList<string>.Create;
            var DlSizes: TList<Int64> := TList<Int64>.Create;
            var DlTimes: TList<TDateTime> := TList<TDateTime>.Create;
            try
              var BFSQueue: TQueue<TPair<string, string>> := TQueue<TPair<string, string>>.Create;  // <FolderId, RelPath>
              try
                BFSQueue.Enqueue(TPair<string, string>.Create(ParentFileId, ''));

                while BFSQueue.Count > 0 do
                begin
                  if CancelEvent.WaitFor(0) = wrSignaled then
                  begin
                    WasCancelled := True;
                    Break;
                  end;

                  var Current := BFSQueue.Dequeue;
                  Items := Cli.ListChildren(TaskDriveId, Current.Key);
                  for Item in Items do
                  begin
                    var ItemRelPath: string;
                    if Current.Value = '' then
                      ItemRelPath := Item.Key
                    else
                      ItemRelPath := Current.Value + PathDelim + Item.Key;

                    if Item.ObjectType = cotDirectory then
                      BFSQueue.Enqueue(TPair<string, string>.Create(Item.ETag, ItemRelPath))  // ETag = file_id
                    else if Item.ObjectType = cotFile then
                    begin
                      DlFileIds.Add(Item.ETag);  // file_id stored in ETag
                      DlRelPaths.Add(ItemRelPath);
                      DlSizes.Add(Item.Size);
                      DlTimes.Add(Item.LastModified);
                    end;
                  end;
                end;
              finally
                BFSQueue.Free;
              end;

              if not WasCancelled then
              begin
                TotalCount := DlFileIds.Count;
                DownloadedCount := 0;
                var SkippedCount := 0;

                for var I := 0 to DlFileIds.Count - 1 do
                begin
                  if CancelEvent.WaitFor(0) = wrSignaled then
                  begin
                    WasCancelled := True;
                    Break;
                  end;

                  var DlRelPath := DlRelPaths[I];
                  LocalFile := TPath.Combine(TaskLocal, DlRelPath);
                  var LocalDir := ExtractFilePath(LocalFile);
                  if (LocalDir <> '') and not TDirectory.Exists(LocalDir) then
                    TDirectory.CreateDirectory(LocalDir);

                  // Incremental sync: check if local file matches remote
                  var NeedDownload := True;
                  if TFile.Exists(LocalFile) then
                  begin
                    var LocalSize := TFile.GetSize(LocalFile);
                    var LocalModified := TFile.GetLastWriteTimeUtc(LocalFile);
                    // Skip if size matches and local is newer or same time
                    if (LocalSize = DlSizes[I]) and (LocalModified >= DlTimes[I] - (1/86400)) then  // 1 second tolerance
                    begin
                      NeedDownload := False;
                      Inc(SkippedCount);
                    end;
                  end;

                  if NeedDownload then
                  begin
                    DoLogSync('Cloud: downloading ' + DlRelPath, 0);
                    R := Cli.DownloadFileById(TaskDriveId, DlFileIds[I], LocalFile);
                    if R.Success then
                      Inc(DownloadedCount)
                    else
                      DoLogSync('Cloud: download failed - ' + R.ErrorMessage, 2);
                  end;

                  DoCloudProgress(TaskID, DownloadedCount + SkippedCount, TotalCount, DlRelPath);
                end;

                if SkippedCount > 0 then
                  DoLogSync('Cloud: skipped ' + IntToStr(SkippedCount) + ' unchanged files', 0);
              end;
            finally
              DlFileIds.Free;
              DlRelPaths.Free;
              DlSizes.Free;
              DlTimes.Free;
            end;
          end;

          // 上传功能 - 支持递归目录
          if TaskDirection in [ctdUpload, ctdTwoWay] then
          begin
            ParentFileId := TaskRemoteFolderId;
            if ParentFileId = '' then ParentFileId := TaskRemotePath;
            if ParentFileId = '' then ParentFileId := 'root';
            DoLogSync('Cloud: scanning local folder (recursive) for upload...', 0);

            // 递归扫描本地文件
            var LocalFiles: TArray<string>;
            if TDirectory.Exists(TaskLocal) then
              LocalFiles := TDirectory.GetFiles(TaskLocal, '*', TSearchOption.soAllDirectories)
            else
              SetLength(LocalFiles, 0);

            TotalCount := Length(LocalFiles);
            var UploadedCount: Integer := 0;
            
            // 缓存已创建的远程文件夹: RelativePath -> FileId
            var FolderCache: TDictionary<string, string> := TDictionary<string, string>.Create;
            try
              FolderCache.Add('', ParentFileId);  // 根目录
              
              for var LF in LocalFiles do
              begin
                if CancelEvent.WaitFor(0) = wrSignaled then
                begin
                  WasCancelled := True;
                  Break;
                end;

                var FileName := TPath.GetFileName(LF);
                var RelPath := LF.Substring(Length(TaskLocal)).TrimLeft(['\', '/']);
                var RelDir := ExtractFilePath(RelPath).TrimRight(['\', '/']);
                
                // 确保远程目录存在
                var TargetFolderId := ParentFileId;
                if RelDir <> '' then
                begin
                  if not FolderCache.TryGetValue(RelDir, TargetFolderId) then
                  begin
                    // 递归创建目录结构
                    var Parts := RelDir.Split(['\', '/']);
                    var CurrentPath := '';
                    var CurrentParentId := ParentFileId;
                    for var Part in Parts do
                    begin
                      if Part = '' then Continue;
                      if CurrentPath <> '' then
                        CurrentPath := CurrentPath + '/';
                      CurrentPath := CurrentPath + Part;
                      
                      if not FolderCache.TryGetValue(CurrentPath, TargetFolderId) then
                      begin
                        // 创建此目录
                        DoLogSync('Cloud: creating folder ' + CurrentPath, 0);
                        R := Cli.CreateFolder(TaskDriveId, CurrentParentId, Part);
                        if R.Success then
                        begin
                          // 重新列出以获取新建目录的 file_id
                          var SubItems := Cli.ListChildren(TaskDriveId, CurrentParentId);
                          for var SubItem in SubItems do
                          begin
                            if (SubItem.ObjectType = cotDirectory) and SameText(SubItem.Key, Part) then
                            begin
                              TargetFolderId := SubItem.ETag;  // file_id stored in ETag
                              Break;
                            end;
                          end;
                          FolderCache.Add(CurrentPath, TargetFolderId);
                        end
                        else
                        begin
                          DoLogSync('Cloud: failed to create folder ' + CurrentPath + ' - ' + R.ErrorMessage, 2);
                          TargetFolderId := CurrentParentId;  // fallback
                        end;
                      end;
                      CurrentParentId := TargetFolderId;
                    end;
                  end;
                end;
                
                DoLogSync('Cloud: uploading ' + RelPath, 0);
                var UploadResult := Cli.UploadFile(TaskDriveId, TargetFolderId, FileName, LF);
                if UploadResult.Success then
                begin
                  Inc(UploadedCount);
                  DoCloudProgress(TaskID, UploadedCount, TotalCount, RelPath);
                end
                else
                  DoLogSync('Cloud: upload failed - ' + UploadResult.ErrorMessage, 2);
              end;
            finally
              FolderCache.Free;
            end;
          end;
        end
        else if TaskStorageType = cstS3 then
        begin
          // S3 同步实现 - 使用 TS3SyncProvider
          var S3Cfg: TS3Config := TS3Config.Create;
          var S3Cli: TS3Client := nil;
          var S3Provider: TS3SyncProvider := nil;
          try
            S3Cfg.AccessKeyId := TaskS3AccessKey;
            S3Cfg.SecretAccessKey := TaskS3SecretKey;
            S3Cfg.Endpoint := TaskS3Endpoint;
            S3Cfg.Region := TaskS3Region;
            if TaskS3Region = '' then S3Cfg.Region := 'us-east-1';
            S3Cli := TS3Client.Create(S3Cfg, True);
            S3Provider := TS3SyncProvider.Create(S3Cli, TaskDriveId);

            // 配置同步方向
            var SyncCfg := TS3SyncConfig.Default;
            case TaskDirection of
              ctdUpload: SyncCfg.Direction := ssdLocalToRemote;
              ctdDownload: SyncCfg.Direction := ssdRemoteToLocal;
              ctdTwoWay: SyncCfg.Direction := ssdBidirectional;
            end;

            // 配置冲突策略
            case TaskConflictStrategy of
              ccsLocalPriority: SyncCfg.ConflictStrategy := scsLocalWins;
              ccsRemotePriority: SyncCfg.ConflictStrategy := scsRemoteWins;
              ccsNewerWins: SyncCfg.ConflictStrategy := scsNewerWins;
              ccsSkip: SyncCfg.ConflictStrategy := scsSkip;
              ccsManual: SyncCfg.ConflictStrategy := scsManual;
            end;
            S3Provider.Config := SyncCfg;

            // 设置进度回调
            S3Provider.OnProgress := procedure(
              const ACurrentItem: string;
              AItemIndex, ATotalItems: Integer;
              ABytesTransferred, ATotalBytes: Int64;
              var ACancel: Boolean)
            var
              LProgressItem: string;
              LItemIndex, LTotalItems: Integer;
            begin
              // 检查取消信号
              if CancelEvent.WaitFor(0) = wrSignaled then
              begin
                ACancel := True;
                WasCancelled := True;
                Exit;
              end;

              // 捕获变量用于 TThread.Queue
              LProgressItem := ACurrentItem;
              LItemIndex := AItemIndex;
              LTotalItems := ATotalItems;

              TThread.Queue(nil,
                procedure
                var LT: TOmniTask;
                begin
                  if FIsDestroying then Exit;
                  LT := GetTaskByID(TaskID);
                  if Assigned(LT) then
                  begin
                    if LTotalItems > 0 then
                      LT.FProgress := (LItemIndex / LTotalItems) * 100;
                    if Assigned(FOnTaskProgress) then
                      FOnTaskProgress(Self, LT, LT.FProgress, LProgressItem);
                  end;
                end);
            end;

            // 设置冲突解决回调（仅当策略为手动时有效）
            if TaskConflictStrategy = ccsManual then
            begin
              S3Provider.OnConflict := function(
                const AConflict: TS3ConflictInfo;
                var AApplyToAll: Boolean): TS3ConflictResolution
              var
                ConflictInfo: TConflictInfo;
                Resolution: TConflictResolution;
                UserApplyToAll: Boolean;
                DialogResult: Boolean;
              begin
                Result := scrSkip;
                UserApplyToAll := False;

                // 构建 UI 冲突信息
                ConflictInfo.SourcePath := AConflict.LocalPath;
                ConflictInfo.TargetPath := AConflict.RemoteKey;
                ConflictInfo.SourceSize := AConflict.LocalSize;
                ConflictInfo.TargetSize := AConflict.RemoteSize;
                ConflictInfo.SourceTime := AConflict.LocalModified;
                ConflictInfo.TargetTime := AConflict.RemoteModified;

                // 同步到主线程显示对话框
                TThread.Synchronize(nil,
                  procedure
                  begin
                    DialogResult := ShowConflictResolveDialog(ConflictInfo, Resolution, UserApplyToAll);
                  end);

                if DialogResult then
                begin
                  AApplyToAll := UserApplyToAll;
                  case Resolution of
                    crKeepSource: Result := scrUseLocal;
                    crKeepTarget: Result := scrUseRemote;
                    crKeepBoth: Result := scrKeepBoth;
                    crSkip: Result := scrSkip;
                  end;
                end;
              end;
            end;

            // 执行同步
            DoLogSync('S3: starting sync with provider...', 0);
            var SyncResult := S3Provider.Sync(TaskLocal, TaskRemotePath);

            // 报告结果
            DoLogSync(Format('S3: sync completed - uploaded: %d, downloaded: %d, skipped: %d, failed: %d',
              [SyncResult.UploadedCount, SyncResult.DownloadedCount,
               SyncResult.SkippedCount, SyncResult.FailedCount]), 0);

            if not SyncResult.Success and (SyncResult.ErrorMessage <> '') then
              DoLogSync('S3: ' + SyncResult.ErrorMessage, 2);

          finally
            FreeAndNil(S3Provider);
            FreeAndNil(S3Cli);
          end;
        end
        else if TaskStorageType = cstOneDrive then
        begin
          // OneDrive 同步实现
          var ODCfg: TOneDriveConfig := TOneDriveConfig.Create;
          var ODCli: TOneDriveClient := nil;
          try
            ODCfg.ClientId := TaskClientId;
            ODCfg.RedirectUri := 'http://localhost';
            ODCfg.AccessToken := TaskAccessToken;
            ODCfg.RefreshToken := TaskRefreshToken;
            ODCfg.TokenExpiresAt := TaskTokenExpiresAt;
            ODCfg.DriveId := TaskDriveId;  // 可留空，使用默认 drive
            ODCli := TOneDriveClient.Create(ODCfg, True);

            // 检查 token 是否过期
            if (TaskTokenExpiresAt > 0) and (TaskTokenExpiresAt < Now + (5 / 1440)) then
            begin
              DoLogSync('OneDrive: Token expired or expiring soon, refreshing...', 0);
              R := ODCli.RefreshAccessToken;
              if R.Success then
              begin
                DoLogSync('OneDrive: Token refreshed successfully', 0);
                TThread.Queue(nil,
                  procedure
                  var LT: TOmniTask;
                  begin
                    if FIsDestroying then Exit;
                    LT := GetTaskByID(TaskID);
                    if Assigned(LT) then
                    begin
                      LT.FCloudTaskData.AccessToken := ODCli.Config.AccessToken;
                      LT.FCloudTaskData.RefreshToken := ODCli.Config.RefreshToken;
                      LT.FCloudTaskData.TokenExpiresAt := ODCli.Config.TokenExpiresAt;
                      SaveCloudTasks;
                    end;
                  end);
              end
              else
                DoLogSync('OneDrive: Token refresh failed - ' + R.ErrorMessage, 2);
            end;

            // 下载功能 - 支持递归子目录和增量同步
            if TaskDirection in [ctdDownload, ctdTwoWay] then
            begin
              DoLogSync('OneDrive: listing remote folder recursively...', 0);
              // Parallel lists for file metadata
              var ODFileIds: TList<string> := TList<string>.Create;
              var ODRelPaths: TList<string> := TList<string>.Create;
              var ODSizes: TList<Int64> := TList<Int64>.Create;
              var ODTimes: TList<TDateTime> := TList<TDateTime>.Create;
              try
                // BFS to collect all files
                var BFSQueue: TQueue<TPair<string, string>> := TQueue<TPair<string, string>>.Create;  // <ItemId, RelPath>
                try
                  var StartItemId: string := TaskRemoteFolderId;
                  if StartItemId = '' then StartItemId := 'root';
                  BFSQueue.Enqueue(TPair<string, string>.Create(StartItemId, ''));

                  while BFSQueue.Count > 0 do
                  begin
                    if CancelEvent.WaitFor(0) = wrSignaled then
                    begin
                      WasCancelled := True;
                      Break;
                    end;

                    var Current := BFSQueue.Dequeue;
                    var ODItems := ODCli.ListChildren(Current.Key);
                    for var It in ODItems do
                    begin
                      var ItemRelPath: string;
                      if Current.Value = '' then
                        ItemRelPath := It.DisplayName
                      else
                        ItemRelPath := Current.Value + PathDelim + It.DisplayName;

                      if It.ObjectType = cotDirectory then
                        BFSQueue.Enqueue(TPair<string, string>.Create(It.Key, ItemRelPath))
                      else if It.ObjectType = cotFile then
                      begin
                        ODFileIds.Add(It.Key);
                        ODRelPaths.Add(ItemRelPath);
                        ODSizes.Add(It.Size);
                        ODTimes.Add(It.LastModified);
                      end;
                    end;
                  end;
                finally
                  BFSQueue.Free;
                end;

                if not WasCancelled then
                begin
                  TotalCount := ODFileIds.Count;
                  DownloadedCount := 0;
                  var SkippedCount := 0;

                  for var I := 0 to ODFileIds.Count - 1 do
                  begin
                    if CancelEvent.WaitFor(0) = wrSignaled then
                    begin
                      WasCancelled := True;
                      Break;
                    end;

                    var ODRelPath := ODRelPaths[I];
                    LocalFile := TPath.Combine(TaskLocal, ODRelPath);
                    var LocalDir := ExtractFilePath(LocalFile);
                    if (LocalDir <> '') and not TDirectory.Exists(LocalDir) then
                      TDirectory.CreateDirectory(LocalDir);

                    // Incremental sync: check if local file matches remote
                    var NeedDownload := True;
                    if TFile.Exists(LocalFile) then
                    begin
                      var LocalSize := TFile.GetSize(LocalFile);
                      var LocalModified := TFile.GetLastWriteTimeUtc(LocalFile);
                      if (LocalSize = ODSizes[I]) and (LocalModified >= ODTimes[I] - (1/86400)) then
                      begin
                        NeedDownload := False;
                        Inc(SkippedCount);
                      end;
                    end;

                    if NeedDownload then
                    begin
                      DoLogSync('OneDrive: downloading ' + ODRelPath, 0);
                      R := ODCli.DownloadToFile('', ODFileIds[I], LocalFile);
                      if R.Success then
                        Inc(DownloadedCount)
                      else
                        DoLogSync('OneDrive: download failed - ' + R.ErrorMessage, 2);
                    end;

                    DoCloudProgress(TaskID, DownloadedCount + SkippedCount, TotalCount, ODRelPath);
                  end;

                  if SkippedCount > 0 then
                    DoLogSync('OneDrive: skipped ' + IntToStr(SkippedCount) + ' unchanged files', 0);
                end;
              finally
                ODFileIds.Free;
                ODRelPaths.Free;
                ODSizes.Free;
                ODTimes.Free;
              end;
            end;

            // 上传功能 - 支持递归子目录
            if TaskDirection in [ctdUpload, ctdTwoWay] then
            begin
              DoLogSync('OneDrive: scanning local folder recursively for upload...', 0);
              var LocalFiles: TArray<string>;
              if TDirectory.Exists(TaskLocal) then
                LocalFiles := TDirectory.GetFiles(TaskLocal, '*', TSearchOption.soAllDirectories)
              else
                SetLength(LocalFiles, 0);

              TotalCount := Length(LocalFiles);
              var UploadedCount: Integer := 0;

              // 获取远程根文件夹 ID
              var RootItemId: string := TaskRemoteFolderId;
              if RootItemId = '' then RootItemId := 'root';

              // Cache for created folder IDs: RelPath -> ItemId
              var FolderCache: TDictionary<string, string> := TDictionary<string, string>.Create;
              try
                FolderCache.Add('', RootItemId);

                for var LF in LocalFiles do
                begin
                  if CancelEvent.WaitFor(0) = wrSignaled then
                  begin
                    WasCancelled := True;
                    Break;
                  end;

                  // Calculate relative path
                  var RelPath := LF;
                  if RelPath.StartsWith(TaskLocal, True) then
                    RelPath := RelPath.Substring(Length(TaskLocal));
                  if RelPath.StartsWith(PathDelim) then
                    RelPath := RelPath.Substring(1);

                  var FileName := TPath.GetFileName(LF);
                  var RelDir := ExtractFilePath(RelPath);
                  if RelDir.EndsWith(PathDelim) then
                    RelDir := RelDir.Substring(0, Length(RelDir) - 1);

                  // Ensure parent folder exists
                  var ParentItemId: string := RootItemId;
                  if RelDir <> '' then
                  begin
                    if not FolderCache.TryGetValue(RelDir, ParentItemId) then
                    begin
                      // Create folder hierarchy
                      var Parts := RelDir.Split([PathDelim]);
                      var CurrentPath := '';
                      var CurrentParent := RootItemId;

                      for var Part in Parts do
                      begin
                        if CurrentPath = '' then
                          CurrentPath := Part
                        else
                          CurrentPath := CurrentPath + PathDelim + Part;

                        if not FolderCache.TryGetValue(CurrentPath, ParentItemId) then
                        begin
                          R := ODCli.CreateFolder(CurrentParent, Part);
                          if R.Success and (R.RequestId <> '') then
                          begin
                            ParentItemId := R.RequestId;
                            FolderCache.Add(CurrentPath, ParentItemId);
                          end
                          else
                          begin
                            DoLogSync('OneDrive: failed to create folder ' + Part + ' - ' + R.ErrorMessage, 2);
                            ParentItemId := CurrentParent;
                          end;
                        end;
                        CurrentParent := ParentItemId;
                      end;
                    end;
                  end;

                  DoLogSync('OneDrive: uploading ' + RelPath, 0);
                  var UploadResult := ODCli.UploadFromFile(ParentItemId, FileName, LF);
                  if UploadResult.Success then
                  begin
                    Inc(UploadedCount);
                    DoCloudProgress(TaskID, UploadedCount, TotalCount, RelPath);
                  end
                  else
                    DoLogSync('OneDrive: upload failed - ' + UploadResult.ErrorMessage, 2);
                end;
              finally
                FolderCache.Free;
              end;
            end;
          finally
            FreeAndNil(ODCli);
          end;
        end
        else if TaskStorageType = cstGoogleDrive then
        begin
          var GDCfg: TGoogleDriveConfig := TGoogleDriveConfig.Create;
          var GDCli: TGoogleDriveClient := nil;
          try
            GDCfg.ClientId := TaskClientId;
            GDCfg.ClientSecret := TaskClientSecret;
            if TaskGoogleDriveRedirectUri <> '' then
              GDCfg.RedirectUri := TaskGoogleDriveRedirectUri
            else
              GDCfg.RedirectUri := 'http://localhost';
            GDCfg.AccessToken := TaskAccessToken;
            GDCfg.RefreshToken := TaskRefreshToken;
            if TaskDriveId <> '' then
              GDCfg.RootFolderId := TaskDriveId
            else
              GDCfg.RootFolderId := 'root';
            GDCli := TGoogleDriveClient.Create(GDCfg, True);

            if (TaskTokenExpiresAt > 0) and (TaskTokenExpiresAt < Now + (5 / 1440)) then
            begin
              DoLogSync('GoogleDrive: Token expired or expiring soon, refreshing...', 0);
              R := GDCli.RefreshAccessToken;
              if R.Success then
              begin
                DoLogSync('GoogleDrive: Token refreshed successfully', 0);
                TThread.Queue(nil,
                  procedure
                  var LT: TOmniTask;
                  begin
                    if FIsDestroying then Exit;
                    LT := GetTaskByID(TaskID);
                    if Assigned(LT) then
                    begin
                      LT.FCloudTaskData.AccessToken := GDCli.Config.AccessToken;
                      LT.FCloudTaskData.RefreshToken := GDCli.Config.RefreshToken;
                      LT.FCloudTaskData.TokenExpiresAt := GDCli.Config.TokenExpiresAt;
                      SaveCloudTasks;
                    end;
                  end);
              end
              else
                DoLogSync('GoogleDrive: Token refresh failed - ' + R.ErrorMessage, 2);
            end;

            if TaskDirection in [ctdDownload, ctdTwoWay] then
            begin
              var StartFolderId: string := TaskRemoteFolderId;
              var PathFound: Boolean := True;
              if StartFolderId = '' then
                StartFolderId := GDCli.Config.RootFolderId;
              if StartFolderId = '' then
                StartFolderId := 'root';

              if (TaskRemoteFolderId = '') and (NormalizeCloudPath(TaskRemotePath) <> '') then
              begin
                var CurrentFolderId := StartFolderId;
                var PathParts := NormalizeCloudPath(TaskRemotePath).Split(['/']);
                for var Part in PathParts do
                begin
                  if Part = '' then
                    Continue;
                  var NextFolderId := '';
                  var GDPathItems := GDCli.ListChildren(CurrentFolderId);
                  for var GDPathItem in GDPathItems do
                  begin
                    if (GDPathItem.ObjectType = cotDirectory) and SameText(GDPathItem.DisplayName, Part) then
                    begin
                      NextFolderId := GDPathItem.Key;
                      Break;
                    end;
                  end;
                  if NextFolderId = '' then
                  begin
                    PathFound := False;
                    Break;
                  end;
                  CurrentFolderId := NextFolderId;
                end;
                if PathFound then
                  StartFolderId := CurrentFolderId
                else
                  DoLogSync('GoogleDrive: remote folder path not found - ' + TaskRemotePath, 2);
              end;

              if PathFound then
              begin
                DoLogSync('GoogleDrive: listing remote folder recursively...', 0);
                var GDFileIds: TList<string> := TList<string>.Create;
                var GDRelPaths: TList<string> := TList<string>.Create;
                var GDSizes: TList<Int64> := TList<Int64>.Create;
                var GDTimes: TList<TDateTime> := TList<TDateTime>.Create;
                try
                  var BFSQueue: TQueue<TPair<string, string>> := TQueue<TPair<string, string>>.Create;
                  try
                    BFSQueue.Enqueue(TPair<string, string>.Create(StartFolderId, ''));

                    while BFSQueue.Count > 0 do
                    begin
                      if CancelEvent.WaitFor(0) = wrSignaled then
                      begin
                        WasCancelled := True;
                        Break;
                      end;

                      var Current := BFSQueue.Dequeue;
                      var GDItems := GDCli.ListChildren(Current.Key);
                      for var It in GDItems do
                      begin
                        var ItemRelPath: string;
                        if Current.Value = '' then
                          ItemRelPath := It.DisplayName
                        else
                          ItemRelPath := Current.Value + PathDelim + It.DisplayName;

                        if It.ObjectType = cotDirectory then
                          BFSQueue.Enqueue(TPair<string, string>.Create(It.Key, ItemRelPath))
                        else if It.ObjectType = cotFile then
                        begin
                          GDFileIds.Add(It.Key);
                          GDRelPaths.Add(ItemRelPath);
                          GDSizes.Add(It.Size);
                          GDTimes.Add(It.LastModified);
                        end;
                      end;
                    end;
                  finally
                    BFSQueue.Free;
                  end;

                  if not WasCancelled then
                  begin
                    TotalCount := GDFileIds.Count;
                    DownloadedCount := 0;
                    var SkippedCount := 0;

                    for var I := 0 to GDFileIds.Count - 1 do
                    begin
                      if CancelEvent.WaitFor(0) = wrSignaled then
                      begin
                        WasCancelled := True;
                        Break;
                      end;

                      var GDRelPath := GDRelPaths[I];
                      LocalFile := TPath.Combine(TaskLocal, GDRelPath);
                      var LocalDir := ExtractFilePath(LocalFile);
                      if (LocalDir <> '') and not TDirectory.Exists(LocalDir) then
                        TDirectory.CreateDirectory(LocalDir);

                      var NeedDownload := True;
                      if TFile.Exists(LocalFile) then
                      begin
                        var LocalSize := TFile.GetSize(LocalFile);
                        var LocalModified := TFile.GetLastWriteTimeUtc(LocalFile);
                        if (LocalSize = GDSizes[I]) and (LocalModified >= GDTimes[I] - (1/86400)) then
                        begin
                          NeedDownload := False;
                          Inc(SkippedCount);
                        end;
                      end;

                      if NeedDownload then
                      begin
                        DoLogSync('GoogleDrive: downloading ' + GDRelPath, 0);
                        R := GDCli.DownloadToFile('', GDFileIds[I], LocalFile);
                        if R.Success then
                          Inc(DownloadedCount)
                        else
                          DoLogSync('GoogleDrive: download failed - ' + R.ErrorMessage, 2);
                      end;

                      DoCloudProgress(TaskID, DownloadedCount + SkippedCount, TotalCount, GDRelPath);
                    end;

                    if SkippedCount > 0 then
                      DoLogSync('GoogleDrive: skipped ' + IntToStr(SkippedCount) + ' unchanged files', 0);
                  end;
                finally
                  GDFileIds.Free;
                  GDRelPaths.Free;
                  GDSizes.Free;
                  GDTimes.Free;
                end;
              end;
            end;

            if TaskDirection in [ctdUpload, ctdTwoWay] then
            begin
              DoLogSync('GoogleDrive: scanning local folder recursively for upload...', 0);
              var LocalFiles: TArray<string>;
              if TDirectory.Exists(TaskLocal) then
                LocalFiles := TDirectory.GetFiles(TaskLocal, '*', TSearchOption.soAllDirectories)
              else
                SetLength(LocalFiles, 0);

              TotalCount := Length(LocalFiles);
              var UploadedCount: Integer := 0;
              var BaseFolderId: string := TaskRemoteFolderId;
              if BaseFolderId = '' then
                BaseFolderId := GDCli.Config.RootFolderId;
              if BaseFolderId = '' then
                BaseFolderId := 'root';

              if (TaskRemoteFolderId = '') and (NormalizeCloudPath(TaskRemotePath) <> '') then
              begin
                var BaseParts := NormalizeCloudPath(TaskRemotePath).Split(['/']);
                for var Part in BaseParts do
                begin
                  if Part = '' then
                    Continue;
                  var NextFolderId := GDCli.GetOrCreateFolder(BaseFolderId, Part);
                  if NextFolderId = '' then
                  begin
                    DoLogSync('GoogleDrive: failed to ensure base folder ' + Part, 2);
                    Break;
                  end;
                  BaseFolderId := NextFolderId;
                end;
              end;

              var FolderCache: TDictionary<string, string> := TDictionary<string, string>.Create;
              try
                FolderCache.Add('', BaseFolderId);

                for var LF in LocalFiles do
                begin
                  if CancelEvent.WaitFor(0) = wrSignaled then
                  begin
                    WasCancelled := True;
                    Break;
                  end;

                  var RelPath := LF;
                  if RelPath.StartsWith(TaskLocal, True) then
                    RelPath := RelPath.Substring(Length(TaskLocal));
                  if RelPath.StartsWith(PathDelim) then
                    RelPath := RelPath.Substring(1);

                  var FileName := TPath.GetFileName(LF);
                  var RelDir := ExtractFilePath(RelPath).TrimRight(['\', '/']);
                  var ParentFolderId := BaseFolderId;

                  if RelDir <> '' then
                  begin
                    if not FolderCache.TryGetValue(RelDir.Replace('\', '/'), ParentFolderId) then
                    begin
                      var Parts := RelDir.Replace('\', '/').Split(['/']);
                      var CurrentPath := '';
                      var CurrentParentId := BaseFolderId;
                      for var Part in Parts do
                      begin
                        if Part = '' then
                          Continue;
                        if CurrentPath <> '' then
                          CurrentPath := CurrentPath + '/';
                        CurrentPath := CurrentPath + Part;

                        if not FolderCache.TryGetValue(CurrentPath, ParentFolderId) then
                        begin
                          ParentFolderId := GDCli.GetOrCreateFolder(CurrentParentId, Part);
                          if ParentFolderId = '' then
                          begin
                            DoLogSync('GoogleDrive: failed to create folder ' + CurrentPath, 2);
                            ParentFolderId := CurrentParentId;
                          end
                          else
                            FolderCache.Add(CurrentPath, ParentFolderId);
                        end;
                        CurrentParentId := ParentFolderId;
                      end;
                    end;
                  end;

                  DoLogSync('GoogleDrive: uploading ' + RelPath, 0);
                  var UploadResult := GDCli.UploadFromFile(ParentFolderId, FileName, LF);
                  if UploadResult.Success then
                  begin
                    Inc(UploadedCount);
                    DoCloudProgress(TaskID, UploadedCount, TotalCount, RelPath);
                  end
                  else
                    DoLogSync('GoogleDrive: upload failed - ' + UploadResult.ErrorMessage, 2);
                end;
              finally
                FolderCache.Free;
              end;
            end;
          finally
            FreeAndNil(GDCli);
          end;
        end
        else if TaskStorageType = cstBaiduPan then
        begin
          // Baidu Pan 同步实现（基础版：按文件列表下载/上传单层目录）
          var BDCfg: TBaiduPanConfig := TBaiduPanConfig.Create;
          var BDCli: TBaiduPanClient := nil;
          try
            // 从 Task 保存的字段推断：使用 RemoteBucketOrDrive 作为根路径（若为空则 /apps/DeepSync）
            BDCfg.AppKey := Task.CloudTaskData.BaiduPanAppKey;
            BDCfg.SecretKey := Task.CloudTaskData.BaiduPanSecretKey;
            BDCfg.AccessToken := TaskAccessToken;
            BDCfg.RefreshToken := TaskRefreshToken;
            if Task.CloudTaskData.BaiduPanRemotePath <> '' then
              BDCfg.RemotePath := Task.CloudTaskData.BaiduPanRemotePath
            else
              BDCfg.RemotePath := '/apps/DeepSync';

            BDCli := TBaiduPanClient.Create(BDCfg, True);

            // 简单 token 过期刷新
            if (TaskTokenExpiresAt > 0) and (TaskTokenExpiresAt < Now + (5 / 1440)) then
            begin
              DoLogSync('BaiduPan: Token expiring soon, refreshing...', 0);
              R := BDCli.RefreshAccessToken;
              if R.Success then
              begin
                TThread.Queue(nil,
                  procedure
                  var LT: TOmniTask;
                  begin
                    if FIsDestroying then Exit;
                    LT := GetTaskByID(TaskID);
                    if Assigned(LT) then
                    begin
                      LT.FCloudTaskData.AccessToken := BDCli.Config.AccessToken;
                      LT.FCloudTaskData.RefreshToken := BDCli.Config.RefreshToken;
                      LT.FCloudTaskData.TokenExpiresAt := BDCli.Config.TokenExpiresAt;
                      SaveCloudTasks;
                    end;
                  end);
              end
              else
                DoLogSync('BaiduPan: Token refresh failed - ' + R.ErrorMessage, 2);
            end;

            // 下载 - 支持递归子目录和增量同步
            if TaskDirection in [ctdDownload, ctdTwoWay] then
            begin
              DoLogSync('BaiduPan: listing remote folder recursively...', 0);
              // Parallel lists for file metadata
              var BDRemotePaths: TList<string> := TList<string>.Create;
              var BDRelPaths: TList<string> := TList<string>.Create;
              var BDSizes: TList<Int64> := TList<Int64>.Create;
              var BDTimes: TList<TDateTime> := TList<TDateTime>.Create;
              try
                // BFS to collect all files
                var BFSQueue: TQueue<TPair<string, string>> := TQueue<TPair<string, string>>.Create;  // <RemotePath, RelPath>
                try
                  BFSQueue.Enqueue(TPair<string, string>.Create(BDCfg.RemotePath, ''));

                  while BFSQueue.Count > 0 do
                  begin
                    if CancelEvent.WaitFor(0) = wrSignaled then
                    begin
                      WasCancelled := True;
                      Break;
                    end;

                    var Current := BFSQueue.Dequeue;
                    var BDItems := BDCli.ListFiles(Current.Key);
                    for var It in BDItems do
                    begin
                      var ItemRelPath: string;
                      if Current.Value = '' then
                        ItemRelPath := It.DisplayName
                      else
                        ItemRelPath := Current.Value + PathDelim + It.DisplayName;

                      if It.ObjectType = cotDirectory then
                        BFSQueue.Enqueue(TPair<string, string>.Create(It.Key, ItemRelPath))
                      else if It.ObjectType = cotFile then
                      begin
                        BDRemotePaths.Add(It.Key);
                        BDRelPaths.Add(ItemRelPath);
                        BDSizes.Add(It.Size);
                        BDTimes.Add(It.LastModified);
                      end;
                    end;
                  end;
                finally
                  BFSQueue.Free;
                end;

                if not WasCancelled then
                begin
                  TotalCount := BDRemotePaths.Count;
                  DownloadedCount := 0;
                  var SkippedCount := 0;

                  for var I := 0 to BDRemotePaths.Count - 1 do
                  begin
                    if CancelEvent.WaitFor(0) = wrSignaled then
                    begin
                      WasCancelled := True;
                      Break;
                    end;

                    var BDRelPath := BDRelPaths[I];
                    LocalFile := TPath.Combine(TaskLocal, BDRelPath);
                    var LocalDir := ExtractFilePath(LocalFile);
                    if (LocalDir <> '') and not TDirectory.Exists(LocalDir) then
                      TDirectory.CreateDirectory(LocalDir);

                    // Incremental sync: check if local file matches remote
                    var NeedDownload := True;
                    if TFile.Exists(LocalFile) then
                    begin
                      var LocalSize := TFile.GetSize(LocalFile);
                      var LocalModified := TFile.GetLastWriteTimeUtc(LocalFile);
                      if (LocalSize = BDSizes[I]) and (LocalModified >= BDTimes[I] - (1/86400)) then
                      begin
                        NeedDownload := False;
                        Inc(SkippedCount);
                      end;
                    end;

                    if NeedDownload then
                    begin
                      DoLogSync('BaiduPan: downloading ' + BDRelPath, 0);
                      R := BDCli.DownloadToFile('', BDRemotePaths[I], LocalFile);
                      if R.Success then
                        Inc(DownloadedCount)
                      else
                        DoLogSync('BaiduPan: download failed - ' + R.ErrorMessage, 2);
                    end;

                    DoCloudProgress(TaskID, DownloadedCount + SkippedCount, TotalCount, BDRelPath);
                  end;

                  if SkippedCount > 0 then
                    DoLogSync('BaiduPan: skipped ' + IntToStr(SkippedCount) + ' unchanged files', 0);
                end;
              finally
                BDRemotePaths.Free;
                BDRelPaths.Free;
                BDSizes.Free;
                BDTimes.Free;
              end;
            end;

            // 上传 - 支持递归子目录
            if TaskDirection in [ctdUpload, ctdTwoWay] then
            begin
              DoLogSync('BaiduPan: scanning local folder recursively for upload...', 0);
              var LocalFiles: TArray<string> := nil;
              if TDirectory.Exists(TaskLocal) then
                LocalFiles := TDirectory.GetFiles(TaskLocal, '*', TSearchOption.soAllDirectories);

              TotalCount := Length(LocalFiles);
              var UploadedCount: Integer := 0;

              // Cache for created folders
              var FolderCache: TDictionary<string, Boolean> := TDictionary<string, Boolean>.Create;
              try
                for var LF in LocalFiles do
                begin
                  if CancelEvent.WaitFor(0) = wrSignaled then
                  begin
                    WasCancelled := True;
                    Break;
                  end;

                  // Calculate relative path
                  var RelPath := LF;
                  if RelPath.StartsWith(TaskLocal, True) then
                    RelPath := RelPath.Substring(Length(TaskLocal));
                  if RelPath.StartsWith(PathDelim) then
                    RelPath := RelPath.Substring(1);

                  var FileName := TPath.GetFileName(LF);
                  var RelDir := ExtractFilePath(RelPath);
                  if RelDir.EndsWith(PathDelim) then
                    RelDir := RelDir.Substring(0, Length(RelDir) - 1);

                  // Build remote path for the file's folder
                  var RemoteDir := BDCfg.RemotePath;
                  if RelDir <> '' then
                  begin
                    // Convert Windows path to Unix style for BaiduPan
                    var RemoteRelDir := RelDir.Replace(PathDelim, '/');
                    RemoteDir := BDCfg.RemotePath + '/' + RemoteRelDir;

                    // Create folder if not already created
                    if not FolderCache.ContainsKey(RemoteDir) then
                    begin
                      // Create each level of the path
                      var Parts := RemoteRelDir.Split(['/']);
                      var CurrentPath := BDCfg.RemotePath;
                      for var Part in Parts do
                      begin
                        CurrentPath := CurrentPath + '/' + Part;
                        if not FolderCache.ContainsKey(CurrentPath) then
                        begin
                          R := BDCli.CreateRemoteFolder(CurrentPath);
                          if R.Success then
                            FolderCache.Add(CurrentPath, True)
                          else
                            DoLogSync('BaiduPan: failed to create folder ' + CurrentPath + ' - ' + R.ErrorMessage, 1);
                        end;
                      end;
                    end;
                  end;

                  DoLogSync('BaiduPan: uploading ' + RelPath, 0);
                  var UploadResult := BDCli.UploadFromFile(RemoteDir, FileName, LF);
                  if UploadResult.Success then
                  begin
                    Inc(UploadedCount);
                    DoCloudProgress(TaskID, UploadedCount, TotalCount, RelPath);
                  end
                  else
                    DoLogSync('BaiduPan: upload failed - ' + UploadResult.ErrorMessage, 2);
                end;
              finally
                FolderCache.Free;
              end;
            end;
          finally
            FreeAndNil(BDCli);
          end;
        end
        else
        begin
          DoLogSync('Cloud: unsupported storage type', 2);
        end;

        // Completed
        TThread.Queue(nil,
          procedure
          begin
            if FIsDestroying then Exit;

            LocalTask := GetTaskByID(TaskID);
            if Assigned(LocalTask) then
            begin
              if WasCancelled then
              begin
                LocalTask.FStatus := otsPaused;
                DoLog(TFmt('TaskManager.Core.CancelledCloudTask', [TaskName]), 1);
              end
              else
              begin
                LocalTask.FStatus := otsComplete;
                LocalTask.FProgress := 100;
                LocalTask.FLastSync := Now;
                DoLog(TFmt('TaskManager.Core.CompletedCloudTask', [TaskName]), 0);
                RecordTaskMRU(LocalTask);  // Record to MRU history
              end;

              FRunningTaskIDs.Remove(TaskID);
              if FCancelTokens.TryGetValue(TaskID, Evt) then
              begin
                FCancelTokens.Remove(TaskID);
                Evt.Free;
              end;

              if Assigned(FOnTaskUpdated) then
                FOnTaskUpdated(Self, LocalTask);
            end;
          end);
      except
        on E: Exception do
        begin
          TThread.Queue(nil,
            procedure
            begin
              if FIsDestroying then Exit;

              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                LocalTask.FStatus := otsError;
                FRunningTaskIDs.Remove(TaskID);
                if FCancelTokens.TryGetValue(TaskID, Evt) then
                begin
                  FCancelTokens.Remove(TaskID);
                  Evt.Free;
                end;
                DoLog(TFmt('TaskManager.Core.FailedCloudTask', [TaskName, E.Message]), 2);
                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;
            end);
        end;
      end;
      // Cli owns Cfg
      FreeAndNil(Cli);
    end).Start;
end;

procedure TTaskManager.StopCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
  begin
    CancelEvent.SetEvent;
    // 立即更新状态为暂停，不等待线程响应
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.SendingCancelSignalCloud', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  else
  begin
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.PausedCloudTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.GetSyncthingDevices: TArray<TSTDevice>;
var
  Devices: TObjectList<TSTDevice>;
  I: Integer;
begin
  SetLength(Result, 0);
  
  // 尝试连接并获取设备列表
  try
    if not EnsureSyncthingApiReady then
      Exit;
    
    // 连接并获取设备
    if FSyncthingAPI.Connect then
    begin
      Devices := FSyncthingAPI.GetDevices;
      SetLength(Result, Devices.Count);
      for I := 0 to Devices.Count - 1 do
      begin
        Result[I].DeviceID := Devices[I].DeviceID;
        Result[I].Name := Devices[I].Name;
        Result[I].Connected := Devices[I].Connected;
        Result[I].Addresses := Devices[I].Addresses;
      end;
    end;
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceGetFailed', [E.Message]), 2);
      SetLength(Result, 0);
    end;
  end;
end;

function TTaskManager.AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Result := FSyncthingAPI.AddDevice(ADevice);
      if Result then
        DoLog(TFmt('TaskManager.Core.AddDeviceSuccess', [ADevice.Name]), 0)
      else
        DoLog(TFmt('TaskManager.Core.AddDeviceFailed', [ADevice.Name]), 2);
    end
    else
      DoLog(T('TaskManager.Core.AddDeviceNotConnected'), 2);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.AddDeviceException', [E.Message]), 2);
      Result := False;
    end;
  end;
end;

function TTaskManager.RemoveSyncthingDevice(const ADeviceID: string): Boolean;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Result := FSyncthingAPI.RemoveDevice(ADeviceID);
      if Result then
        DoLog(TFmt('TaskManager.Core.RemoveDeviceSuccess', [Copy(ADeviceID, 1, 7)]), 0)
      else
        DoLog(T('TaskManager.Core.RemoveDeviceFailed'), 2);
    end
    else
      DoLog(T('TaskManager.Core.RemoveDeviceNotConnected'), 2);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.RemoveDeviceException', [E.Message]), 2);
      Result := False;
    end;
  end;
 end;

function TTaskManager.GetSyncthingDeviceList: TObjectList<TSTDevice>;
begin
  Result := nil;
  try
    // UI polling should only read the current cache; startup warmup owns the
    // actual connection flow to avoid concurrent connect races.
    if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
      Result := FSyncthingAPI.Devices;
  except
    on E: Exception do
      LogSyncthingDeviceListErrorThrottled(E.Message);
  end;
end;

function TTaskManager.LoadSyncthingDevicesFromConfig: TObjectList<TSTDevice>;
var
  Doc: IXMLDocument;
  Root, DeviceNode, AddrNode: IXMLNode;
  I, J: Integer;
  Device: TSTDevice;
  Addresses: TArray<string>;
  ConfigFile: string;
  function SafeNodeAttr(const ANode: IXMLNode; const AAttrName, ADefault: string): string;
  begin
    Result := ADefault;
    if not Assigned(ANode) then
      Exit;
    try
      if ANode.HasAttribute(AAttrName) then
        Result := VarToStrDef(ANode.Attributes[AAttrName], ADefault);
    except
      Result := ADefault;
    end;
  end;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  try
    if not Assigned(FSyncthingAPI) then
      Exit;

    ConfigFile := FSyncthingAPI.ConfigPath;
    if ConfigFile = '' then
      Exit;
    if not SameText(ExtractFileName(ConfigFile), 'config.xml') then
      ConfigFile := TPath.Combine(ConfigFile, 'config.xml');
    if not TFile.Exists(ConfigFile) then
      Exit;

    Doc := TXMLDocument.Create(nil);
    Doc.Active := True;
    Doc.LoadFromFile(ConfigFile);
    Root := Doc.DocumentElement;
    if not Assigned(Root) then
      Exit;

    for I := 0 to Root.ChildNodes.Count - 1 do
    begin
      DeviceNode := Root.ChildNodes[I];
      if not Assigned(DeviceNode) then
        Continue;
      if not SameText(DeviceNode.NodeName, 'device') then
        Continue;
      if SafeNodeAttr(DeviceNode, 'id', '') = '' then
        Continue;

      Device := TSTDevice.Create;
      Device.DeviceID := SafeNodeAttr(DeviceNode, 'id', '');
      Device.Name := SafeNodeAttr(DeviceNode, 'name', '');
      Device.Paused := SameText(SafeNodeAttr(DeviceNode, 'paused', 'false'), 'true');

      SetLength(Addresses, 0);
      for J := 0 to DeviceNode.ChildNodes.Count - 1 do
      begin
        AddrNode := DeviceNode.ChildNodes[J];
        if not Assigned(AddrNode) then
          Continue;
        if SameText(AddrNode.NodeName, 'address') then
        begin
          SetLength(Addresses, Length(Addresses) + 1);
          try
            Addresses[High(Addresses)] := AddrNode.Text;
          except
            Addresses[High(Addresses)] := '';
          end;
        end;
      end;
      Device.Addresses := Addresses;
      Result.Add(Device);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TTaskManager.GetConfigSyncthingLocalDeviceID: string;
var
  Devices: TObjectList<TSTDevice>;
  I: Integer;
begin
  Result := '';
  Devices := nil;
  try
    Devices := LoadSyncthingDevicesFromConfig;
    if Assigned(Devices) and (Devices.Count > 0) then
    begin
      // 本机 device 在 config.xml 中通常有 name 属性（如 Fy3700），
      // 远程配对设备往往无 name 或 name 为本机自定义。
      // 绝不能直接取 Devices[0] —— 实测远程设备可能排在第一位，会把远程 ID 写进本机槽位。
      for I := 0 to Devices.Count - 1 do
      begin
        if Trim(Devices[I].Name) <> '' then
        begin
          Result := Trim(Devices[I].DeviceID);
          Break;
        end;
      end;
      // 全部无 name 时回退到第一个 device（单机/无配对配置下即本机）
      if Result = '' then
        Result := Trim(Devices[0].DeviceID);
    end;
  finally
    Devices.Free;
  end;
end;

function TTaskManager.GetSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
var
  SourceDevices: TObjectList<TSTDevice>;
  SourceDevice: TSTDevice;
  CopyDevice: TSTDevice;
  LockAcquired: Boolean;
  ConfigDevices: TObjectList<TSTDevice>;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  ConfigDevices := nil;
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit;
    try
      SourceDevices := nil;
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
        SourceDevices := FSyncthingAPI.Devices;
      if SourceDevices = nil then
      begin
        ConfigDevices := LoadSyncthingDevicesFromConfig;
        SourceDevices := ConfigDevices;
      end;

      if not Assigned(SourceDevices) then
        Exit;

      for SourceDevice in SourceDevices do
      begin
        if not Assigned(SourceDevice) then
          Continue;

        CopyDevice := TSTDevice.Create;
        CopyDevice.DeviceID := SourceDevice.DeviceID;
        CopyDevice.Name := SourceDevice.Name;
        CopyDevice.Addresses := Copy(SourceDevice.Addresses);
        CopyDevice.Connected := SourceDevice.Connected;
        CopyDevice.Paused := SourceDevice.Paused;
        CopyDevice.LastSeen := SourceDevice.LastSeen;
        CopyDevice.ConnectionState := SourceDevice.ConnectionState;
        Result.Add(CopyDevice);
      end;
    finally
      ConfigDevices.Free;
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
    begin
      Result.Clear;
      LogSyncthingDeviceListErrorThrottled(E.Message);
    end;
  end;
end;

function TTaskManager.GetSyncthingLocalDeviceID: string;
var
  LockAcquired: Boolean;
begin
  Result := '';
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit('');
    try
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
        Result := Trim(FSyncthingAPI.SystemStatus.MyID);
      if Result = '' then
        Result := GetConfigSyncthingLocalDeviceID;
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      LogSyncthingDeviceListErrorThrottled(E.Message);
  end;
end;

function TTaskManager.IsSyncthingProcessRunning: Boolean;
var
  LockAcquired: Boolean;
begin
  Result := False;
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit(False);
    try
      Result := Assigned(FSyncthingProcess) and FSyncthingProcess.IsRunning;
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    Result := False;
  end;
end;

procedure TTaskManager.ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string);
begin
  if ASyncthingPath <> '' then
    FSyncthingProcess.SyncthingPath := ResolveOptionalPathFromRoot(ASyncthingPath);

  if Assigned(FSyncthingProcess) and
     ((ASyncthingPath <> '') or ((AConfigPath = '') and (ABaseURL = ''))) then
    FSyncthingProcess.FindSyncthing;

  if AConfigPath <> '' then
    FSyncthingProcess.ConfigPath := ResolveOptionalPathFromRoot(AConfigPath);

  if ABaseURL <> '' then
    FSyncthingProcess.GUIAddress := ABaseURL;

  FSyncthingAPI.ConfigPath := FSyncthingProcess.ConfigPath;
  FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
end;

function TTaskManager.GetLocalTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FLocalTasks.Count);
  for I := 0 to FLocalTasks.Count - 1 do
    Result[I] := FLocalTasks[I];
end;

function TTaskManager.GetRemoteTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  RefreshRemoteTasksFromSyncthing;
  SetLength(Result, FRemoteTasks.Count);
  for I := 0 to FRemoteTasks.Count - 1 do
    Result[I] := FRemoteTasks[I];
end;

function TTaskManager.GetRemoteTasksSnapshot: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FRemoteTasks.Count);
  for I := 0 to FRemoteTasks.Count - 1 do
    Result[I] := FRemoteTasks[I];
end;

function TTaskManager.GetCloudTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FCloudTasks.Count);
  for I := 0 to FCloudTasks.Count - 1 do
    Result[I] := FCloudTasks[I];
end;

function TTaskManager.GetAllTasks: TArray<TOmniTask>;
var
  LocalArr, RemoteArr, CloudArr: TArray<TOmniTask>;
  I, Offset: Integer;
begin
  LocalArr := GetLocalTasks;
  RemoteArr := GetRemoteTasks;
  CloudArr := GetCloudTasks;
  SetLength(Result, Length(LocalArr) + Length(RemoteArr) + Length(CloudArr));
  Offset := 0;
  for I := 0 to High(LocalArr) do
    Result[Offset + I] := LocalArr[I];
  Inc(Offset, Length(LocalArr));
  for I := 0 to High(RemoteArr) do
    Result[Offset + I] := RemoteArr[I];
  Inc(Offset, Length(RemoteArr));
  for I := 0 to High(CloudArr) do
    Result[Offset + I] := CloudArr[I];
end;

function TTaskManager.GetTaskByID(const TaskID: string): TOmniTask;
var
  Task: TOmniTask;
begin
  Result := nil;
  for Task in FLocalTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FRemoteTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FCloudTasks do
    if Task.ID = TaskID then Exit(Task);
end;

function TTaskManager.GetRunningCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsRunning then Inc(Result);
end;

function TTaskManager.GetPausedCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsPaused then Inc(Result);
end;

function TTaskManager.GetTotalTaskCount: Integer;
begin
  Result := FLocalTasks.Count + FRemoteTasks.Count + FCloudTasks.Count;
end;

function TTaskManager.GetSyncthingStatusDetail: string;
var
  LockAcquired: Boolean;
begin
  Result := '';
  try
    LockAcquired := not Assigned(FSyncthingConnectLock);
    if Assigned(FSyncthingConnectLock) then
      LockAcquired := FSyncthingConnectLock.TryEnter;
    if not LockAcquired then
      Exit('');
    try
      Result := Trim(GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI));
      if Result <> '' then
        Exit;

      if not Assigned(FSyncthingProcess) then
        Exit('');

      if not FSyncthingProcess.FindSyncthing then
        Exit(Trim(FSyncthingProcess.LastError));

      if Assigned(FSyncthingAPI) and not FSyncthingAPI.Connected and
         Assigned(FSyncthingProcess) and FSyncthingProcess.IsRunning and
         (Trim(FSyncthingAPI.LastError) <> '') then
        Exit(Trim(FSyncthingAPI.LastError));
    finally
      if LockAcquired and Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      Result := E.Message;
  end;
end;

end.

