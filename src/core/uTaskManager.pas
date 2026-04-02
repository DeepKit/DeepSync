unit uTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Generics.Defaults, System.IOUtils,
  System.JSON, System.SyncObjs,
  uNewLocalTaskForm, uNewRemoteTaskForm, uNewCloudTaskForm, uSyncthingModels, uSyncthingAPI,
  uSyncthingProcess, uSyncEngine, uSyncDatabase, uAtomicWrite, uCloudStorageInterface;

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
    FLastSync: TDateTime;
    FRuntimePhase: TOmniTaskRuntimePhase;
    FLocalTaskData: TLocalTaskData;
    FRemoteTaskData: TRemoteTaskData;
    FCloudTaskData: TCloudTaskData;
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
    property LastSync: TDateTime read FLastSync write FLastSync;
    property RuntimePhase: TOmniTaskRuntimePhase read FRuntimePhase write FRuntimePhase;
    property LocalTaskData: TLocalTaskData read FLocalTaskData write FLocalTaskData;
    property RemoteTaskData: TRemoteTaskData read FRemoteTaskData write FRemoteTaskData;
    property CloudTaskData: TCloudTaskData read FCloudTaskData write FCloudTaskData;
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
    FLocalTaskResumeState: TDictionary<string, Boolean>;
    FHasLocalTaskResumeState: Boolean;
    FIsDestroying: Boolean;
    FOnTaskAdded: TTaskChangeEvent;
    FOnTaskRemoved: TTaskChangeEvent;
    FOnTaskUpdated: TTaskChangeEvent;
    FOnTaskProgress: TTaskProgressEvent;
    FOnLog: TLogEvent;
    
    procedure LoadLocalTasks;                // 从 DataDB 加载（若为空则尝试从旧 JSON 迁移）
    procedure LoadLocalTasksFromJson;        // 仅用于 9.0.2 迁移兼容
    procedure MigrateLocalTasksFromJsonToDatabase(const LegacyFile: string);
    procedure SaveLocalTasks;                // 兼容旧调用，现为 no-op（任务持久化由 DataDB 负责）
    procedure LoadCloudTasks;                // 从 JSON 加载云任务
    procedure SaveCloudTasks;                // 保存云任务到 JSON
    function GenerateTaskID: string;
    procedure DoLog(const AMessage: string; ALevel: Integer = 0);
    procedure DoLogSync(const AMessage: string; ALevel: Integer);
    procedure DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
    function GetDefaultSyncthingConfigPath: string;
    procedure SeedSyncthingConfigIfNeeded(const ATargetConfigPath: string);
    function EnsureSyncthingApiReady: Boolean;
    function EnsureSyncthingConnected: Boolean;
    function EnsureSyncthingProcessReady: Boolean;
    procedure HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);
    procedure HandleSyncthingError(Sender: TObject; const AError: string);
    procedure RecordTaskMRU(Task: TOmniTask);
    procedure ReleaseLocalWorkerThread(const TaskID: string; AThread: TThread);
    procedure ReleaseSyncthingWarmupThread;
    function BuildLocalTaskSignature(const Data: TLocalTaskData): string;
    function FindDuplicateLocalTask(const Data: TLocalTaskData; const IgnoreTaskID: string = ''): TOmniTask;
    function GetLocalTaskResumeStateFilePath: string;
    procedure LoadLocalTaskResumeState;
    procedure SaveLocalTaskResumeState;
    procedure CleanupLocalTaskResumeState;
    procedure SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
    function ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
  public
    constructor Create(const ADataPath: string);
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
    procedure ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string = '');
    
    function GetLocalTasks: TArray<TOmniTask>;
    function GetRemoteTasks: TArray<TOmniTask>;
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
    property SyncthingAPI: TSyncthingAPI read FSyncthingAPI;
  end;

implementation

uses
  System.DateUtils,
  System.Math,
  System.Hash,
  System.NetEncoding,
  System.RegularExpressions,
  UniBase.Manager,
  UniBase.Config,
  UniBase.i18n,
  UniBase.Security,
  UniBase.MRU,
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
  
  TThread.Queue(nil,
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
begin
  Mgr := TTaskManager(FTaskManager);
  if Mgr.FIsDestroying then Exit;
  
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

constructor TTaskManager.Create(const ADataPath: string);
var
  DBPath: string;
  RelDbPath: string;
  NormalizedRelDbPath: string;
  OldDBPath: string;
  DataDir: string;
  DefaultSyncthingConfigPath: string;
  UB: TUniBaseManager;
  InitStage: string;
  TaskComparer: IComparer<TOmniTask>;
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
    FLocalTaskResumeState := TDictionary<string, Boolean>.Create;
    FHasLocalTaskResumeState := False;
    FIsDestroying := False;
    FSyncthingWarmupThread := nil;

    InitStage := 'resolve-db-path';
    // 优先走 UniBase 配置；若 UniBase 未初始化，则回退到 ADataPath（便于测试与独立运行）
    UB := UniBase.Manager.UniBase;
    if Assigned(UB) then
    begin
      if UB.IsInitialized then
      begin
        RelDbPath := GetConfig('DB2.Path', '');
        if RelDbPath = '' then
          NormalizedRelDbPath := 'data' + PathDelim + 'omnisync.db'
        else if TPath.IsRelativePath(RelDbPath) then
        begin
          if SameText(ExtractFileName(ExcludeTrailingPathDelimiter(TPath.GetDirectoryName(RelDbPath))), 'data') then
            NormalizedRelDbPath := RelDbPath
          else
            NormalizedRelDbPath := TPath.Combine('data', TPath.GetFileName(RelDbPath));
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
          DBPath := TPath.Combine(DataDir, 'omnisync.db');
        end
        else
        begin
          DataDir := EnsureDataDirectory(TPath.GetTempPath);
          DBPath := TPath.Combine(DataDir, 'omnisync.db');
        end;
      end;
    end
    else
    begin
      if ADataPath <> '' then
      begin
        DataDir := EnsureDataDirectory(ADataPath);
        DBPath := TPath.Combine(DataDir, 'omnisync.db');
      end
      else
      begin
        DataDir := EnsureDataDirectory(TPath.GetTempPath);
        DBPath := TPath.Combine(DataDir, 'omnisync.db');
      end;
    end;

    InitStage := 'prepare-data-dir';
    FDataPath := TPath.GetDirectoryName(DBPath);
    if (FDataPath <> '') and not TDirectory.Exists(FDataPath) then
      TDirectory.CreateDirectory(FDataPath);

    InitStage := 'open-database';
    FSyncDatabase := TSyncDatabase.Create(DBPath);
    FSyncDatabase.Connect;
    FSyncEngine := TSyncEngine.CreateWithDatabase(nil, FSyncDatabase);

    InitStage := 'init-syncthing';
    // 初始化 Syncthing 进程管理和 API
    FSyncthingConnectLock := TCriticalSection.Create;
    DefaultSyncthingConfigPath := GetDefaultSyncthingConfigPath;
    SeedSyncthingConfigIfNeeded(DefaultSyncthingConfigPath);
    FSyncthingProcess := TSyncthingProcess.Create;
    FSyncthingProcess.ConfigPath := DefaultSyncthingConfigPath;
    FSyncthingAPI := TSyncthingAPI.Create;
    FSyncthingAPI.BaseURL := FSyncthingProcess.GUIAddress;
    FSyncthingAPI.ConfigPath := DefaultSyncthingConfigPath;
    FSyncthingAPI.OnEvent := HandleSyncthingEvent;
    FSyncthingAPI.OnError := HandleSyncthingError;

    InitStage := 'load-tasks';
    LoadLocalTasks;
    LoadLocalTaskResumeState;
    CleanupLocalTaskResumeState;
    LoadCloudTasks;
  except
    on E: Exception do
      raise Exception.CreateFmt('TTaskManager.Create failed at [%s]: %s: %s',
        [InitStage, E.ClassName, E.Message]);
  end;
end;

function TTaskManager.GetDefaultSyncthingConfigPath: string;
begin
  Result := TPath.Combine(FDataPath, 'syncthing-config');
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

  CandidateDirs := [
    TPath.Combine(TPath.Combine(TPath.GetHomePath, 'AppData\Roaming'), 'AppData\Local\Syncthing'),
    TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing')
  ];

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
    // 快速退出：不等待线程结束，避免卡住 UI
    FSyncthingWarmupThread := nil;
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

function TTaskManager.GetLocalTaskResumeStateFilePath: string;
begin
  Result := TPath.Combine(FDataPath, 'local_task_runtime.json');
end;

procedure TTaskManager.LoadLocalTaskResumeState;
var
  FilePath: string;
  JsonText: string;
  RootObj: TJSONObject;
  ResumeArr: TJSONArray;
  I: Integer;
  TaskID: string;
begin
  if not Assigned(FLocalTaskResumeState) then
    Exit;

  FLocalTaskResumeState.Clear;
  FHasLocalTaskResumeState := False;
  FilePath := GetLocalTaskResumeStateFilePath;
  if not TFile.Exists(FilePath) then
    Exit;

  try
    JsonText := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    RootObj := TJSONObject.ParseJSONValue(JsonText) as TJSONObject;
    if not Assigned(RootObj) then
      Exit;
    try
      ResumeArr := RootObj.GetValue<TJSONArray>('resumeTasks');
      if Assigned(ResumeArr) then
      begin
        for I := 0 to ResumeArr.Count - 1 do
        begin
          TaskID := Trim(ResumeArr.Items[I].Value);
          if TaskID <> '' then
            FLocalTaskResumeState.AddOrSetValue(TaskID, True);
        end;
      end;
      FHasLocalTaskResumeState := True;
    finally
      RootObj.Free;
    end;
  except
    on E: Exception do
      DoLog('Failed to load local task runtime state: ' + E.Message, 1);
  end;
end;

procedure TTaskManager.SaveLocalTaskResumeState;
var
  FilePath: string;
  RootObj: TJSONObject;
  ResumeArr: TJSONArray;
  Pair: TPair<string, Boolean>;
begin
  if not Assigned(FLocalTaskResumeState) then
    Exit;

  FilePath := GetLocalTaskResumeStateFilePath;
  RootObj := TJSONObject.Create;
  try
    ResumeArr := TJSONArray.Create;
    for Pair in FLocalTaskResumeState do
      if Pair.Value and (Trim(Pair.Key) <> '') then
        ResumeArr.Add(Pair.Key);
    RootObj.AddPair('resumeTasks', ResumeArr);
    TFile.WriteAllText(FilePath, RootObj.ToJSON, TEncoding.UTF8);
    FHasLocalTaskResumeState := True;
  finally
    RootObj.Free;
  end;
end;

procedure TTaskManager.CleanupLocalTaskResumeState;
var
  ExistingTaskIDs: TDictionary<string, Boolean>;
  Task: TOmniTask;
  Pair: TPair<string, Boolean>;
  RemoveKeys: TList<string>;
  Key: string;
begin
  if not Assigned(FLocalTaskResumeState) then
    Exit;

  ExistingTaskIDs := TDictionary<string, Boolean>.Create;
  RemoveKeys := TList<string>.Create;
  try
    for Task in FLocalTasks do
      ExistingTaskIDs.AddOrSetValue(Task.ID, True);

    for Pair in FLocalTaskResumeState do
      if not ExistingTaskIDs.ContainsKey(Pair.Key) then
        RemoveKeys.Add(Pair.Key);

    for Key in RemoveKeys do
      FLocalTaskResumeState.Remove(Key);

    if RemoveKeys.Count > 0 then
      SaveLocalTaskResumeState;
  finally
    RemoveKeys.Free;
    ExistingTaskIDs.Free;
  end;
end;

procedure TTaskManager.SetLocalTaskResumeState(const TaskID: string; AShouldResume: Boolean);
var
  Changed: Boolean;
begin
  if not Assigned(FLocalTaskResumeState) or (Trim(TaskID) = '') then
    Exit;

  Changed := False;
  if AShouldResume then
  begin
    if (not FLocalTaskResumeState.ContainsKey(TaskID)) or (not FLocalTaskResumeState[TaskID]) then
    begin
      FLocalTaskResumeState.AddOrSetValue(TaskID, True);
      Changed := True;
    end;
  end
  else if FLocalTaskResumeState.ContainsKey(TaskID) then
  begin
    FLocalTaskResumeState.Remove(TaskID);
    Changed := True;
  end;

  if Changed then
  begin
    try
      SaveLocalTaskResumeState;
    except
      on E: Exception do
        DoLog('Failed to save local task runtime state: ' + E.Message, 1);
    end;
  end;
end;

function TTaskManager.ShouldResumeLocalTask(ATask: TOmniTask): Boolean;
begin
  Result := False;
  if not Assigned(ATask) or not ATask.Enabled then
    Exit;

  if FHasLocalTaskResumeState then
    Exit(Assigned(FLocalTaskResumeState) and FLocalTaskResumeState.ContainsKey(ATask.ID));

  // Backward compatibility: if no runtime-state file exists yet, resume enabled realtime tasks.
  Result := ATask.LocalTaskData.SyncMode = 1;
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
         IfThen(Assigned(FCancelTokens), FCancelTokens.Count, 0)]), 'OmniSync.TaskManager');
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
          UBLogger.Debug('CancelTokens signaling error: ' + E.Message, 'OmniSync.TaskManager');
        except
        end;
    end;
    DestroyStage := 'log-cancel-signaled';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens signaled (%dms)', [GetTaskManagerTickCount - T0]), 'OmniSync.TaskManager');
    except
      on E: Exception do
        try
          UBLogger.Debug('Log error: ' + E.Message, 'OmniSync.TaskManager');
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
          UBLogger.Info('Destroy step: stopping realtime engine ' + LName, 'OmniSync.TaskManager');
        except
        end;
        try
          RealtimeEngine.Stop;
          RealtimeEngine.Free;
        except
          on E: Exception do
            try
              UBLogger.Debug('RealtimeEngine cleanup error: ' + E.Message, 'OmniSync.TaskManager');
            except
            end;
        end;
      end;
      FreeAndNil(FRealtimeEngines);
    end;
    DestroyStage := 'log-realtime-engines-freed';
    try
      UBLogger.Info(Format('Destroy step: RealtimeEngines freed (%dms)', [GetTaskManagerTickCount - T0]), 'OmniSync.TaskManager');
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
              UBLogger.Debug('RealtimeDb cleanup error: ' + E.Message, 'OmniSync.TaskManager');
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
          UBLogger.Debug('CancelTokens cleanup error: ' + E.Message, 'OmniSync.TaskManager');
        except
        end;
    end;
    FreeAndNil(FCancelTokens);
    DestroyStage := 'log-cancel-freed';
    try
      UBLogger.Info(Format('Destroy step: CancelTokens freed (%dms)', [GetTaskManagerTickCount - T0]), 'OmniSync.TaskManager');
    except
    end;

    DestroyStage := 'log-realtime-resources-freed';
    try
      UBLogger.Info(Format('Destroy step: Realtime resources freed (%dms)', [GetTaskManagerTickCount - T0]), 'OmniSync.TaskManager');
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
    DestroyStage := 'free-local-task-resume-state';
    FreeAndNil(FLocalTaskResumeState);

    DestroyStage := 'log-end';
    try
      UBLogger.Info(Format('Destroy end (%dms)', [GetTaskManagerTickCount - T0]), 'OmniSync.TaskManager');
    except
    end;
  except
    on E: Exception do
      try
        UBLogger.Error(Format('TTaskManager.Destroy failed at [%s]: %s: %s',
          [DestroyStage, E.ClassName, E.Message]), 'OmniSync.TaskManager');
      except
      end;
  end;

  inherited;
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

  // Forward to UI (always marshal to main thread)
  if Assigned(FOnLog) then
    TThread.Queue(nil,
      procedure
      begin
        if FIsDestroying then Exit;
        if Assigned(FOnLog) then
          FOnLog(Self, AMessage, ALevel);
      end);

  // Also forward to UniBase logger for persistent logging
  try
    case ALevel of
      0: UBLogger.Info(AMessage, 'OmniSync.TaskManager');
      1: UBLogger.Warn(AMessage, 'OmniSync.TaskManager');
      2: UBLogger.Error(AMessage, 'OmniSync.TaskManager');
    else
      UBLogger.Debug(AMessage, 'OmniSync.TaskManager');
    end;
  except
    // Never raise from logging
  end;
end;

procedure TTaskManager.DoLogSync(const AMessage: string; ALevel: Integer);
begin
  TThread.Queue(nil,
    procedure
    begin
      if FIsDestroying then Exit;
      DoLog(AMessage, ALevel);
    end);
end;

procedure TTaskManager.DoCloudProgress(const ATaskID: string; ACurrent, ATotal: Integer; const AItemName: string);
var
  LTaskID: string;
  LCurrent, LTotal: Integer;
  LItemName: string;
begin
  // Copy to local vars for closure capture
  LTaskID := ATaskID;
  LCurrent := ACurrent;
  LTotal := ATotal;
  LItemName := AItemName;
  
  TThread.Queue(nil,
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
begin
  if FIsDestroying then
    Exit;

  if Assigned(FSyncthingWarmupThread) then
    Exit;

  FSyncthingWarmupThread := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        if not FIsDestroying then
          EnsureSyncthingConnected;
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
        
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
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
        // 触发 UI 更新
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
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
        
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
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
  UB: TUniBaseManager;
  Category, ItemKey, DisplayName: string;
begin
  if not Assigned(Task) then Exit;
  
  UB := UniBase.Manager.UniBase;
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
  LegacyFile: string;
begin
  // 先尝试从 DataDB 加载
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
      Task.FStatus := otsIdle;
      
      Task.FLocalTaskData.TaskName := Task.FName;
      Task.FLocalTaskData.SourcePath := Task.FSourcePath;
      Task.FLocalTaskData.TargetPath := Task.FTargetPath;
      Task.FLocalTaskData.SyncMode := Integer(DbTask.SyncMode);
      Task.FLocalTaskData.SyncDirection := Integer(DbTask.SyncDirection);
      Task.FLocalTaskData.FileCategory := Integer(DbTask.FileType);
      Task.FLocalTaskData.Enabled := Task.FEnabled;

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
  begin
    DoLog(TFmt('TaskManager.Core.LoadingFromDb', [FLocalTasks.Count]), 0);
    Exit;
  end;

  // 如果数据库为空，尝试从旧 JSON 迁移（9.0.2）
  LegacyFile := TPath.Combine(FDataPath, 'local_tasks.json');
  if TFile.Exists(LegacyFile) then
  begin
    LoadLocalTasksFromJson;
    if FLocalTasks.Count > 0 then
      MigrateLocalTasksFromJsonToDatabase(LegacyFile);
  end;
end;

procedure TTaskManager.LoadLocalTasksFromJson;
var
  FilePath, JSONStr: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  I: Integer;
begin
  FilePath := TPath.Combine(FDataPath, 'local_tasks.json');
  if not TFile.Exists(FilePath) then Exit;
  
  try
    JSONStr := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JSONArr := TJSONObject.ParseJSONValue(JSONStr) as TJSONArray;
    if not Assigned(JSONArr) then Exit;
    
    try
      for I := 0 to JSONArr.Count - 1 do
      begin
        JSONObj := JSONArr.Items[I] as TJSONObject;
        Task := TOmniTask.Create;
        Task.FID := JSONObj.GetValue<string>('id', '');
        Task.FTaskType := ottLocal;
        Task.FName := JSONObj.GetValue<string>('name', '');
        Task.FSourcePath := JSONObj.GetValue<string>('source', '');
        Task.FTargetPath := JSONObj.GetValue<string>('target', '');
        Task.FEnabled := JSONObj.GetValue<Boolean>('enabled', True);
        Task.FStatus := otsIdle;
        
        Task.FLocalTaskData.TaskName := Task.FName;
        Task.FLocalTaskData.SourcePath := Task.FSourcePath;
        Task.FLocalTaskData.TargetPath := Task.FTargetPath;
        Task.FLocalTaskData.SyncMode := JSONObj.GetValue<Integer>('syncMode', 0);
        // 旧 JSON 中未保存 SyncDirection，保留默认值 0（源→目标）
        Task.FLocalTaskData.FileCategory := JSONObj.GetValue<Integer>('fileCategory', 0);
        Task.FLocalTaskData.Enabled := Task.FEnabled;

        if Assigned(FindDuplicateLocalTask(Task.LocalTaskData)) then
          Task.Free
        else
          FLocalTasks.Add(Task);
      end;
    finally
      JSONArr.Free;
    end;
    
    DoLog(TFmt('TaskManager.Core.LoadingFromJson', [FLocalTasks.Count]), 0);
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadingOldVersionFailed', [E.Message]), 2);
  end;
end;

procedure TTaskManager.MigrateLocalTasksFromJsonToDatabase(const LegacyFile: string);
var
  Task: TOmniTask;
  DbTask: uSyncDatabase.TSyncTask;
  NewID: Integer;
begin
  if not Assigned(FSyncDatabase) then Exit;
  
  for Task in FLocalTasks do
  begin
    if Task.TaskType <> ottLocal then
      Continue;
    FillChar(DbTask, SizeOf(DbTask), 0);
    DbTask.TaskID := 0;
    DbTask.Name := Task.Name;
    DbTask.SourcePath := Task.SourcePath;
    DbTask.TargetPath := Task.TargetPath;
    DbTask.SyncMode := uSyncDatabase.TSyncMode(Task.LocalTaskData.SyncMode);
    DbTask.SyncDirection := uSyncDatabase.sdSourceToTarget; // 旧版未保存方向，统一按源→目标处理
    DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
    DbTask.IsEnabled := Task.Enabled;
    DbTask.FilterRules := '';
    DbTask.PresetID := 0;
    DbTask.FileType := uSyncDatabase.TFileCategory(Task.LocalTaskData.FileCategory);
    DbTask.UseHashComparison := False;
    DbTask.HashOption := 1;
    
    try
      NewID := FSyncDatabase.CreateSyncTask(DbTask);
    except
      on E: Exception do
      begin
        DoLog(TFmt('TaskManager.Core.MigrateTaskError', [Task.Name, E.Message]), 2);
        Continue;
      end;
    end;
    
    if NewID > 0 then
      Task.FID := IntToStr(NewID)
    else
      DoLog(TFmt('TaskManager.Core.MigrateTaskNoId', [Task.Name]), 2);
  end;

  // 迁移完成后删除旧 JSON，避免重复迁移
  try
    if TFile.Exists(LegacyFile) then
      TFile.Delete(LegacyFile);
  except
    // 删除失败不影响后续运行
  end;
  
  DoLog(T('TaskManager.Core.MigratedLocalTasks'), 0);
end;

procedure TTaskManager.SaveLocalTasks;
begin
  // 9.0.2 起，局域网任务改由 DataDB (TSyncDatabase.sync_tasks) 持久化，
  // 此方法仅为兼容旧调用，不再写入 local_tasks.json。
end;

procedure TTaskManager.LoadCloudTasks;
var
  FilePath, JSONStr: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  I, DirInt: Integer;
  TypeStr: string;
begin
  FCloudTasks.Clear;
  FilePath := TPath.Combine(FDataPath, 'cloud_tasks.json');
  if not TFile.Exists(FilePath) then Exit;

  try
    JSONStr := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JSONArr := TJSONObject.ParseJSONValue(JSONStr) as TJSONArray;
    if not Assigned(JSONArr) then Exit;

    try
      for I := 0 to JSONArr.Count - 1 do
      begin
        JSONObj := JSONArr.Items[I] as TJSONObject;
        Task := TOmniTask.Create;
        Task.FID := JSONObj.GetValue<string>('id', '');
        Task.FTaskType := ottCloud;
        Task.FName := JSONObj.GetValue<string>('name', '');
        Task.FSourcePath := JSONObj.GetValue<string>('localPath', '');
        Task.FTargetPath := JSONObj.GetValue<string>('remotePath', '');
        Task.FEnabled := JSONObj.GetValue<Boolean>('enabled', True);
        Task.FStatus := otsIdle;

        Task.FCloudTaskData.TaskName := Task.FName;
        Task.FCloudTaskData.LocalPath := Task.FSourcePath;
        Task.FCloudTaskData.RemotePath := JSONObj.GetValue<string>('remotePath', '');
        Task.FCloudTaskData.RemoteFolderId := JSONObj.GetValue<string>('remoteFolderId', '');
        Task.FCloudTaskData.RemoteBucketOrDrive := JSONObj.GetValue<string>('driveId', '');
        Task.FCloudTaskData.Enabled := Task.FEnabled;

        TypeStr := JSONObj.GetValue<string>('storageType', 'aliyundrive');
        if SameText(TypeStr, 's3') then
          Task.FCloudTaskData.StorageType := cstS3
        else if SameText(TypeStr, 'onedrive') then
          Task.FCloudTaskData.StorageType := cstOneDrive
        else if SameText(TypeStr, 'googledrive') or SameText(TypeStr, 'gdrive') then
          Task.FCloudTaskData.StorageType := cstGoogleDrive
        else if SameText(TypeStr, 'baidupan') or SameText(TypeStr, 'baidu') then
          Task.FCloudTaskData.StorageType := cstBaiduPan
        else
          Task.FCloudTaskData.StorageType := cstAliyunDrive;

        DirInt := JSONObj.GetValue<Integer>('direction', 1);
        case DirInt of
          0: Task.FCloudTaskData.Direction := ctdUpload;
          1: Task.FCloudTaskData.Direction := ctdDownload;
        else Task.FCloudTaskData.Direction := ctdTwoWay;
        end;

        // 检查是否为加密格式（向后兼容旧版明文存储）
        var IsEncrypted := JSONObj.GetValue<Boolean>('credentialsEncrypted', False);
        
        // Auth (Aliyun)
        Task.FCloudTaskData.DomainId := JSONObj.GetValue<string>('domainId', '');
        Task.FCloudTaskData.ClientId := JSONObj.GetValue<string>('clientId', '');
        if IsEncrypted then
        begin
          Task.FCloudTaskData.AccessToken := DecryptCredential(JSONObj.GetValue<string>('accessToken', ''));
          Task.FCloudTaskData.RefreshToken := DecryptCredential(JSONObj.GetValue<string>('refreshToken', ''));
        end
        else
        begin
          Task.FCloudTaskData.AccessToken := JSONObj.GetValue<string>('accessToken', '');
          Task.FCloudTaskData.RefreshToken := JSONObj.GetValue<string>('refreshToken', '');
        end;
        Task.FCloudTaskData.TokenExpiresAt := JSONObj.GetValue<Double>('tokenExpiresAt', 0);
        // Auth (S3)
        Task.FCloudTaskData.S3AccessKey := JSONObj.GetValue<string>('s3AccessKey', '');
        if IsEncrypted then
          Task.FCloudTaskData.S3SecretKey := DecryptCredential(JSONObj.GetValue<string>('s3SecretKey', ''))
        else
          Task.FCloudTaskData.S3SecretKey := JSONObj.GetValue<string>('s3SecretKey', '');
        Task.FCloudTaskData.S3Endpoint := JSONObj.GetValue<string>('s3Endpoint', '');
        Task.FCloudTaskData.S3Region := JSONObj.GetValue<string>('s3Region', 'us-east-1');
        // Auth (OneDrive)
        Task.FCloudTaskData.OneDriveClientId := JSONObj.GetValue<string>('oneDriveClientId', '');
        Task.FCloudTaskData.OneDriveRedirectUri := JSONObj.GetValue<string>('oneDriveRedirectUri', 'http://localhost');
        if IsEncrypted then
          Task.FCloudTaskData.GoogleDriveClientSecret := DecryptCredential(JSONObj.GetValue<string>('clientSecret', ''))
        else
          Task.FCloudTaskData.GoogleDriveClientSecret := JSONObj.GetValue<string>('clientSecret', '');
        Task.FCloudTaskData.GoogleDriveRedirectUri := JSONObj.GetValue<string>('googleDriveRedirectUri', 'http://localhost');
        // Conflict strategy
        case JSONObj.GetValue<Integer>('conflictStrategy', 2) of
          0: Task.FCloudTaskData.ConflictStrategy := ccsLocalPriority;
          1: Task.FCloudTaskData.ConflictStrategy := ccsRemotePriority;
          2: Task.FCloudTaskData.ConflictStrategy := ccsNewerWins;
          3: Task.FCloudTaskData.ConflictStrategy := ccsSkip;
          4: Task.FCloudTaskData.ConflictStrategy := ccsManual;
        else Task.FCloudTaskData.ConflictStrategy := ccsNewerWins;
        end;

        FCloudTasks.Add(Task);
      end;
    finally
      JSONArr.Free;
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
  FilePath: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  DirInt: Integer;
begin
  FilePath := TPath.Combine(FDataPath, 'cloud_tasks.json');

  JSONArr := TJSONArray.Create;
  try
    for Task in FCloudTasks do
    begin
      JSONObj := TJSONObject.Create;
      JSONObj.AddPair('id', Task.ID);
      JSONObj.AddPair('name', Task.Name);
      JSONObj.AddPair('localPath', Task.CloudTaskData.LocalPath);
      JSONObj.AddPair('remotePath', Task.CloudTaskData.RemotePath);
      JSONObj.AddPair('remoteFolderId', Task.CloudTaskData.RemoteFolderId);
      JSONObj.AddPair('driveId', Task.CloudTaskData.RemoteBucketOrDrive);
      JSONObj.AddPair('enabled', Task.Enabled);

      case Task.CloudTaskData.StorageType of
        cstS3: JSONObj.AddPair('storageType', 's3');
        cstOneDrive: JSONObj.AddPair('storageType', 'onedrive');
        cstGoogleDrive: JSONObj.AddPair('storageType', 'googledrive');
        cstBaiduPan: JSONObj.AddPair('storageType', 'baidupan');
      else
        JSONObj.AddPair('storageType', 'aliyundrive');
      end;

      case Task.CloudTaskData.Direction of
        ctdUpload: DirInt := 0;
        ctdDownload: DirInt := 1;
      else DirInt := 2;
      end;
      JSONObj.AddPair('direction', TJSONNumber.Create(DirInt));

      // Auth (Aliyun) - 加密敏感凭据
      JSONObj.AddPair('domainId', Task.CloudTaskData.DomainId);
      JSONObj.AddPair('clientId', Task.CloudTaskData.ClientId);
      JSONObj.AddPair('accessToken', EncryptCredential(Task.CloudTaskData.AccessToken));
      JSONObj.AddPair('refreshToken', EncryptCredential(Task.CloudTaskData.RefreshToken));
      JSONObj.AddPair('tokenExpiresAt', TJSONNumber.Create(Task.CloudTaskData.TokenExpiresAt));
      // Auth (S3) - 加密 SecretKey
      JSONObj.AddPair('s3AccessKey', Task.CloudTaskData.S3AccessKey);
      JSONObj.AddPair('s3SecretKey', EncryptCredential(Task.CloudTaskData.S3SecretKey));
      JSONObj.AddPair('s3Endpoint', Task.CloudTaskData.S3Endpoint);
      JSONObj.AddPair('s3Region', Task.CloudTaskData.S3Region);
      // Auth (OneDrive)
      JSONObj.AddPair('oneDriveClientId', Task.CloudTaskData.OneDriveClientId);
      JSONObj.AddPair('oneDriveRedirectUri', Task.CloudTaskData.OneDriveRedirectUri);
      JSONObj.AddPair('clientSecret', EncryptCredential(Task.CloudTaskData.GoogleDriveClientSecret));
      JSONObj.AddPair('googleDriveRedirectUri', Task.CloudTaskData.GoogleDriveRedirectUri);
      // 版本标记用于识别加密格式
      JSONObj.AddPair('credentialsEncrypted', TJSONBool.Create(True));
      // Conflict strategy
      case Task.CloudTaskData.ConflictStrategy of
        ccsLocalPriority: JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(0));
        ccsRemotePriority: JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(1));
        ccsNewerWins: JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(2));
        ccsSkip: JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(3));
        ccsManual: JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(4));
      else JSONObj.AddPair('conflictStrategy', TJSONNumber.Create(2));  // 默认较新优先
      end;

      JSONArr.AddElement(JSONObj);
    end;

    try
      TFile.WriteAllText(FilePath, JSONArr.ToJSON, TEncoding.UTF8);
    except
      on E: Exception do
        DoLog(TFmt('TaskManager.Core.SaveCloudTasksFailed', [E.Message]), 2);
    end;
  finally
    JSONArr.Free;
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
  DbTask.FilterRules := '';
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
  DbTask.FilterRules := '';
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
      
      // 先尝试删除数据库记录
      if TryStrToInt(Task.ID, DbID) then
      begin
        try
          if not FSyncDatabase.DeleteSyncTask(DbID) then
            DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbWarning', [Task.Name]), 1);
        except
          on E: Exception do
            DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbError', [E.Message]), 2);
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
    begin
      LocalDatabase := nil;
      EngineTask := nil;
      WasCancelled := False;
      KeepAlive := False;
      QueueThread := nil;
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
          EngineTask.LogIntervalFiles := Defaults.LogIntervalFiles;
          EngineTask.RealtimeIntervalMs := Defaults.RealtimeIntervalMs;
          
          // 设置文件类型过滤规则
          var IgnoreRules := GetFileCategoryIgnore(TaskFileCategory);
          if IgnoreRules <> '' then
            EngineTask.IgnoreRulesText := IgnoreRules;
          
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
                    var IsNew := not FRealtimeEngines.ContainsKey(TaskID);
                    FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                    FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                    LocalTask := GetTaskByID(TaskID);
                    if Assigned(LocalTask) then
                    begin
                      LocalTask.FStatus := otsRunning;
                      LocalTask.FRuntimePhase := otrpWatchingAndScanning;
                      LocalTask.FLastSync := Now;
                      if Assigned(FOnTaskUpdated) then
                        FOnTaskUpdated(Self, LocalTask);
                    end;
                    if IsNew then
                      DoLog(TFmt('TaskManager.Core.StartingRealtimeMonitor', [TaskName]), 0);
                  end);

                // 后台节流补偿扫描（降低磁盘 IO 压力）
                EngineTask.ExecuteThrottled;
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
                  LocalTask.FLastSync := Now;
                  SetLocalTaskResumeState(TaskID, True);
                  DoLog(TFmt('TaskManager.Core.StartedRealtimeSync', [TaskName]), 0);
                end
                else if IsRealtimeMode then
                begin
                  // 实时任务已被停止/删除（避免队列回调把状态改回 Running）
                  LocalTask.FStatus := otsPaused;
                  LocalTask.FRuntimePhase := otrpNone;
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
                  SetLocalTaskResumeState(TaskID, False);
                  DoLog(TFmt('TaskManager.Core.FailedLocalTask', [TaskName, E.Message]), 2);
                  if Assigned(FOnTaskUpdated) then
                    FOnTaskUpdated(Self, LocalTask);
                end;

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
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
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
      RealtimeEngine.Free;
    except
    end;
    FRealtimeEngines.Remove(TaskID);
    
    // 释放对应的数据库连接
    if FRealtimeDatabases.TryGetValue(TaskID, RealtimeDb) then
    begin
      try
        RealtimeDb.Free;
      except
      end;
      FRealtimeDatabases.Remove(TaskID);
    end;
    
    // 释放取消令牌
    if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
    begin
      FCancelTokens.Remove(TaskID);
      CancelEvent.Free;
    end;

    // 清理 helper（字典拥有对象）
    FProgressHelpers.Remove(TaskID);
    FCompleteHelpers.Remove(TaskID);
    FLogHelpers.Remove(TaskID);
    
    FRunningTaskIDs.Remove(TaskID);
    Task.FStatus := otsPaused;
    Task.FRuntimePhase := otrpNone;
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
begin
  Result := False;
  for I := FRemoteTasks.Count - 1 downto 0 do
  begin
    if FRemoteTasks[I].ID = TaskID then
    begin
      Task := FRemoteTasks[I];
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
  ExistingDevices: TObjectList<TSTDevice>;
  DeviceList: TArray<string>;
  I: Integer;
  ErrorMsg: string;
  FolderUpdated: Boolean;
  UseConfigFallback: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  // 更新状态为正在连接
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(T('TaskManager.Core.RemoteSyncConnecting'), 0);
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

      ExistingDevices := FSyncthingAPI.GetDevices;
      if (ExistingDevices <> nil) and (ExistingDevices.Count > 0) then
        DeviceList[0] := ExistingDevices[0].DeviceID;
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
            // 从 Task 保存的字段推断：使用 RemoteBucketOrDrive 作为根路径（若为空则 /apps/OmniSync）
            BDCfg.AppKey := Task.CloudTaskData.BaiduPanAppKey;
            BDCfg.SecretKey := Task.CloudTaskData.BaiduPanSecretKey;
            BDCfg.AccessToken := TaskAccessToken;
            BDCfg.RefreshToken := TaskRefreshToken;
            if Task.CloudTaskData.BaiduPanRemotePath <> '' then
              BDCfg.RemotePath := Task.CloudTaskData.BaiduPanRemotePath
            else
              BDCfg.RemotePath := '/apps/OmniSync';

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
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceListGetFailed', [E.Message]), 2);
  end;
end;

function TTaskManager.GetSyncthingDeviceSnapshot: TObjectList<TSTDevice>;
var
  SourceDevices: TObjectList<TSTDevice>;
  SourceDevice: TSTDevice;
  CopyDevice: TSTDevice;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  try
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Enter;
    try
      SourceDevices := nil;
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
        SourceDevices := FSyncthingAPI.Devices;

      if not Assigned(SourceDevices) then
        Exit;

      for SourceDevice in SourceDevices do
      begin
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
      if Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
    begin
      Result.Free;
      Result := nil;
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceListGetFailed', [E.Message]), 2);
    end;
  end;
end;

function TTaskManager.GetSyncthingLocalDeviceID: string;
begin
  Result := '';
  try
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Enter;
    try
      if Assigned(FSyncthingAPI) and FSyncthingAPI.Connected then
        Result := Trim(FSyncthingAPI.SystemStatus.MyID);
    finally
      if Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceListGetFailed', [E.Message]), 2);
  end;
end;

procedure TTaskManager.ConfigureSyncthingPaths(const ASyncthingPath, AConfigPath: string; const ABaseURL: string);
begin
  if ASyncthingPath <> '' then
    FSyncthingProcess.SyncthingPath := ASyncthingPath;

  if AConfigPath <> '' then
  begin
    FSyncthingProcess.ConfigPath := AConfigPath;
    FSyncthingAPI.ConfigPath := AConfigPath;
  end;

  if ABaseURL <> '' then
  begin
    FSyncthingProcess.GUIAddress := ABaseURL;
    FSyncthingAPI.BaseURL := ABaseURL;
  end;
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
begin
  Result := '';
  try
    if Assigned(FSyncthingConnectLock) then
      FSyncthingConnectLock.Enter;
    try
      Result := Trim(GetSyncthingFailureDetails(FSyncthingProcess, FSyncthingAPI));
      if Result <> '' then
        Exit;

      if not Assigned(FSyncthingProcess) then
        Exit('');

      if not FSyncthingProcess.FindSyncthing then
        Exit(Trim(FSyncthingProcess.LastError));

      if Assigned(FSyncthingAPI) and not FSyncthingAPI.Connected and FSyncthingAPI.IsRunning and
         (Trim(FSyncthingAPI.LastError) <> '') then
        Exit(Trim(FSyncthingAPI.LastError));
    finally
      if Assigned(FSyncthingConnectLock) then
        FSyncthingConnectLock.Leave;
    end;
  except
    on E: Exception do
      Result := E.Message;
  end;
end;

end.

