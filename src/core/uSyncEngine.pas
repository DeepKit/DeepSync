unit uSyncEngine;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.SyncObjs, System.Masks, System.RegularExpressions, System.DateUtils,
  System.Threading,
  Winapi.Windows, DeepBase.Config, DeepBase.i18n, uFileSystemWatcher, uSyncDatabase, uDelayedDelete,
  uPathSecurity, uLogger, uFileScanner, uNetworkRecovery, uFailedFileRetry,
  uFileHasher, uFileCopyUtils, uStoragePaths, uScanPolicy, uI18nText;

const
  // Sync constants
  SYNC_SCAN_BATCH_SIZE = 500;           // Scanner batch size for enumeration
  SYNC_STATE_FLUSH_BATCH_SIZE = 500;    // Flush file-state updates incrementally
  SYNC_COPY_FLUSH_BATCH_SIZE = 500;     // Flush pending copy list incrementally
  SYNC_PRELOAD_FILE_STATE_LIMIT = 60000; // Avoid loading very large DB state maps into memory
  SYNC_PRELOAD_FILE_STATE_LIMIT_THROTTLED = 15000; // Lower preload cap for low-memory background scans
  SYNC_PROGRESS_ESTIMATE_FILES = 50;    // Estimated files for progress calculation
  SYNC_PROGRESS_SCAN_MAX = 99.0;        // Max progress during scan phase
  SYNC_PROGRESS_COMPLETE = 100.0;       // Complete progress value
  SYNC_TIMESTAMP_TOLERANCE_SECS = 1;    // Timestamp comparison tolerance (seconds)
  SYNC_TIMESTAMP_TOLERANCE_DAYS = 1.0 / 86400; // Timestamp tolerance in days
  
  // Retry constants
  SYNC_RETRY_COUNT = 3;                 // Default retry count for file operations
  SYNC_RETRY_DELAY_MS = 5000;           // Default retry delay in milliseconds
  SYNC_RETRY_MAX_ATTEMPTS = 5;          // Maximum retry attempts for failed files
  
  // Threading constants
  SYNC_THREAD_WAIT_MS = 5000;           // Default wait time for thread shutdown
  SYNC_DEBOUNCE_INTERVAL_MS = 500;      // Default debounce interval for file changes
  SYNC_WATCH_INTERVAL_MS = 2000;        // Default file watch scan interval

type
  TSyncProgress = record
    CurrentFile: string;
    Percent: Double;
    BytesTransferred: Int64;
    FilesProcessed: Integer;
  end;

  TSyncProgressEvent = procedure(const P: TSyncProgress) of object;
  TSyncCompleteEvent = procedure(Success: Boolean; const Msg: string) of object;
  TSyncLogEvent = procedure(const Msg: string; Level: Integer) of object;

  { ScanOnly 回调 — 单条变更 (规格 §3.3)。
    Action/FromPath 可空; deleted 时 Size=0/Mtime=0/Hash 空。
    用 reference to procedure 而非 TProc<T,...>(仅到4参), 支持6参签名。 }
  TScanCallback = reference to procedure(const AAction, AAbsPath: string;
    ASize: Int64; AMtime: TDateTime; const AHash, AFromPath: string);

  TSyncTask = class(TPersistent)
  private
    FName: string;
    FSourcePath: string;
    FTargetPath: string;
    FMode: uSyncDatabase.TSyncMode;
    FStatus: uSyncDatabase.TSyncStatus;
    FCategory: uSyncDatabase.TSyncCategory;
    FEnabled: Boolean;
    FOnProgress: TSyncProgressEvent;
    FOnComplete: TSyncCompleteEvent;
    FDatabase: TSyncDatabase;
    FTaskID: Integer;
    FConflictStrategy: uSyncDatabase.TConflictStrategy;
    FSyncDirection: uSyncDatabase.TSyncDirection;
    FFilterRules: string;
    FPresetID: Integer;
    // Realtime
    FWatcher: TFileSystemWatcher;
    FWatcher2: TFileSystemWatcher;  // 用于双向同步时监控第二个目录
    FDebounceLock: TCriticalSection;
    FPendingChange: Boolean;
    FDebounceThread: TThread;
    FDebounceOutlivedDestroy: Boolean;
    FDebounceIntervalMs: Cardinal;
    FChangeBuffer: TList<TFileChange>;
    // Realtime params
    FRealtimeIntervalMs: Cardinal;
    FRealtimeRecursive: Boolean;
    FWatchMode: uFileSystemWatcher.TWatchMode;
    // Ignore rules (comma/semicolon separated masks)
    FIgnoreRulesText: string;
    FUseDefaultExcludes: Boolean;
    FIgnoreMasks: TArray<string>;
    FIncludeMasks: TArray<string>;
    FIgnoreRegexList: TList<TRegEx>;
    // Advanced filters
    FHasSizeMin: Boolean;
    FHasSizeMax: Boolean;
    FSizeMinBytes: Int64;
    FSizeMaxBytes: Int64;
    FHasTimeAfter: Boolean;
    FHasTimeBefore: Boolean;
    FTimeAfter: TDateTime;
    FTimeBefore: TDateTime;
    // Hash comparison
    FUseHashComparison: Boolean;
    FHashOption: THashOption;
    // Parallel copy
    FUseParallelCopy: Boolean;
    FParallelCopyThreads: Integer;
    // 文件传输日志间隔
    FLogIntervalFiles: Integer;
    // UI 日志回调
    FOnLog: TSyncLogEvent;
    // Cancellation support
    FCancelEvent: TEvent;
    // Throttle for background compensating scan
    FThrottleMs: Cardinal;
    FFileStatePreloadLimitOverride: Integer;
    FStableQuietMsOverride: Cardinal;
    FStableTimeoutMsOverride: Cardinal;
    // Debounce thread safe stop
    FDebounceStopping: Boolean;
    FDebounceFinished: TEvent;
    FDebounceStopEvent: TEvent;
    procedure HandleFsChangesInternal(const Changes: TArray<TFileChange>);
    procedure HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
    procedure HandleWatcherStateMessage(Sender: TObject; const AMessage: string);
    procedure StartRealtime;
    procedure ExecuteIncremental(const Changes: TArray<TFileChange>);
    function BuildAutomaticIgnorePatterns: TArray<string>;
    function ShouldIgnore(const APath: string): Boolean;
    procedure SaveToDatabase;
    procedure LoadFromDatabase;
    procedure SyncOneDirection(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress; var FilesProcessed: Integer);
    procedure DetectAndPropagateDeletes(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string);
    procedure CleanupRecycleBins;
    function WaitUntilStable(const APath: string; QuietMs, TimeoutMs: Cardinal): Boolean;
    function CanOpenReadShared(const APath: string): Boolean;
    function SafeCopyWithRetry(const Src, Dst: string; out AErrorMessage: string): Boolean;
    procedure RetryFailedFiles;
    function IsCancelled: Boolean;
    // 辅助方法：拆分 SyncOneDirection 逻辑
    function LoadFileStateMap: TDictionary<string, TFileStateCache>;
    function DetermineNeedCopy(const Src, Dst: string; SrcSize: Int64; SrcTime: TDateTime; IsFromSource: Boolean; out DstTime: TDateTime): Boolean;
    procedure ExecuteParallelCopy(FilesToCopy: TList<TPair<string, string>>; var Success: Boolean; var ErrMsg: string);
    procedure ExecuteSequentialCopy(FilesToCopy: TList<TPair<string, string>>; var Success: Boolean; var ErrMsg: string; AReportProgress: Boolean = True);
    procedure FlushPendingCopyBatch(FilesToCopy: TList<TPair<string, string>>; var Success: Boolean; var ErrMsg: string; AReportProgress: Boolean);
    procedure BatchSaveFileStates(PendingStateUpdates: TList<TFileState>);
  public
    constructor Create; virtual;
    constructor CreateWithDatabase(ADatabase: TSyncDatabase); virtual;
    destructor Destroy; override;
    procedure FreeInstance; override;
    procedure Execute; virtual;
    procedure ExecuteThrottled(ThrottleMs: Cardinal = 5);
    procedure Start; virtual;
    procedure Stop; virtual;
    // 有界等待防抖线程退出；True=已退出（或未在运行）。
    // 释放本对象前必须等到 True：防抖线程会访问实例字段（锁/事件/变更缓冲），
    // 强行释放等于 use-after-free。见 StopRealtime/Destroy 的调用。
    function WaitForDebounceExit(AMaxWaitMs: Cardinal): Boolean;
    class function RetainedInstanceCount: Integer; static;
    procedure MarkDebounceOutlivedDestroyForTest;
    function WaitUntilStableForTest(const APath: string;
      QuietMs, TimeoutMs: Cardinal): Boolean;
    function SafeCopyWithRetryForTest(const Src, Dst: string;
      out AErrorMessage: string): Boolean;
    procedure SetStableWaitForTest(AQuietMs, ATimeoutMs: Cardinal);
    { 停止实时同步。返回 True 表示防抖线程已 join、调用方可安全释放引擎；
      返回 False 表示线程仍在运行，调用方必须继续持有引擎引用直到它退出
      （TTaskManager 把它转入党回收集合）。调用方在另一个单元，故为 public。 }
    function StopRealtime: Boolean;
    procedure Pause; virtual;
    procedure Resume; virtual;
    procedure Save;
    procedure Load;
    procedure ParseIgnoreRules;
    { ScanOnly — 只扫描不传输 (规格 deepsync-scan-cli-spec.md §4.1, 决策 B 2026-07-23)
      加载上次 file_states 快照基线 → 枚举 FSourcePath → 比对当前 size/mtime(或 hash)
      → 收集 added/modified/deleted → 写回新快照 → 经 ACallback 输出。
      绝不调用 FlushPendingCopyBatch / ExecuteParallelCopy / ExecuteSequentialCopy。
      AFullSnapshot=True 时忽略旧基线全量建基线(规格 §4.2 full-snapshot)。
      返回 True 成功; 基线缺失(无旧快照)且 AFullSnapshot=False 时 ABaselineMissing=True。 }
    procedure ScanOnly(AFullSnapshot: Boolean; ABaselineMissing: PBoolean;
      const ACallback: TScanCallback);
    property TaskID: Integer read FTaskID write FTaskID;
    property Name: string read FName write FName;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    property Mode: uSyncDatabase.TSyncMode read FMode write FMode;
    property Status: uSyncDatabase.TSyncStatus read FStatus write FStatus;
    property Category: uSyncDatabase.TSyncCategory read FCategory write FCategory;
    property Enabled: Boolean read FEnabled write FEnabled;
    property OnProgress: TSyncProgressEvent read FOnProgress write FOnProgress;
    property OnComplete: TSyncCompleteEvent read FOnComplete write FOnComplete;
    property Database: TSyncDatabase read FDatabase write FDatabase;
    property ConflictStrategy: uSyncDatabase.TConflictStrategy read FConflictStrategy write FConflictStrategy;
    property SyncDirection: uSyncDatabase.TSyncDirection read FSyncDirection write FSyncDirection;
    property FilterRules: string read FFilterRules write FFilterRules;
    property PresetID: Integer read FPresetID write FPresetID;
    property RealtimeIntervalMs: Cardinal read FRealtimeIntervalMs write FRealtimeIntervalMs;
    property RealtimeRecursive: Boolean read FRealtimeRecursive write FRealtimeRecursive;
    property WatchMode: uFileSystemWatcher.TWatchMode read FWatchMode write FWatchMode;
    property IgnoreRulesText: string read FIgnoreRulesText write FIgnoreRulesText;
    property UseDefaultExcludes: Boolean read FUseDefaultExcludes write FUseDefaultExcludes;
    property IgnoreMasks: TArray<string> read FIgnoreMasks write FIgnoreMasks;
    property IncludeMasks: TArray<string> read FIncludeMasks write FIncludeMasks;
    property UseHashComparison: Boolean read FUseHashComparison write FUseHashComparison;
    property HashOption: THashOption read FHashOption write FHashOption;
    property UseParallelCopy: Boolean read FUseParallelCopy write FUseParallelCopy;
    property ParallelCopyThreads: Integer read FParallelCopyThreads write FParallelCopyThreads;
    property LogIntervalFiles: Integer read FLogIntervalFiles write FLogIntervalFiles;
    property OnLog: TSyncLogEvent read FOnLog write FOnLog;
    property CancelEvent: TEvent read FCancelEvent write FCancelEvent;
    function GetWatcherHealthText: string;
    function GetWatcherLastEventAt: TDateTime;
  end;

  TSyncEngine = class(TComponent)
  private
    FTasks: TObjectList<TSyncTask>;
    FDatabase: TSyncDatabase;
    function GetTaskCount: Integer;
  public
    constructor Create(AOwner: TComponent); override;
    constructor CreateWithDatabase(AOwner: TComponent; ADatabase: TSyncDatabase);
    destructor Destroy; override;
    function AddTask(ATask: TSyncTask): Integer;
    procedure RemoveTask(ATask: TSyncTask);
    property Tasks: TObjectList<TSyncTask> read FTasks;
    property TaskCount: Integer read GetTaskCount;
    property Database: TSyncDatabase read FDatabase write FDatabase;
    procedure EnsurePresets;
    procedure LoadTasksFromDatabase;
    procedure SaveTasksToDatabase;
    procedure StartAllSyncTasks;
    procedure StartRealtimeTasks;
    procedure RunInitialSyncForEnabledTasks;
    procedure PauseSync;
    procedure ResumeSync;
    procedure RunPeriodicFullRescan;
end;

// Standalone handler for file system changes
procedure FileSystemChangeHandler(const Changes: TArray<TFileChange>; Task: TSyncTask);

implementation

var
  GRetainedSyncTaskCount: Integer = 0;

{ TSyncTask }

constructor TSyncTask.Create;
begin
  inherited Create;
  FName := '';
  FSourcePath := '';
  FTargetPath := '';
  FMode := uSyncDatabase.smManual;
  FStatus := uSyncDatabase.ssIdle;
  FCategory := uSyncDatabase.scCustom;
  FEnabled := True;
  FConflictStrategy := uSyncDatabase.csAskUser;
  FSyncDirection := uSyncDatabase.sdSourceToTarget;
  FFilterRules := '';
  FPresetID := -1;
  FTaskID := -1;
  // Realtime
  FDebounceLock := TCriticalSection.Create;
  FDebounceOutlivedDestroy := False;
  FDebounceIntervalMs := 2000;
  FChangeBuffer := TList<TFileChange>.Create;
  FDebounceStopping := False;
  FDebounceFinished := TEvent.Create(nil, True, True, ''); // 初始为有信号（无线程运行）
  FDebounceStopEvent := TEvent.Create(nil, True, False, '');
  FRealtimeIntervalMs := 500;
  FRealtimeRecursive := True;
  FWatchMode := uFileSystemWatcher.wmNative;
  FIgnoreRulesText := '';
  FUseDefaultExcludes := True;
  SetLength(FIgnoreMasks, 0);
  FIgnoreRegexList := TList<TRegEx>.Create;
  FHasSizeMin := False;
  FHasSizeMax := False;
  FSizeMinBytes := 0;
  FSizeMaxBytes := 0;
  FHasTimeAfter := False;
  FHasTimeBefore := False;
  FTimeAfter := 0;
  FTimeBefore := 0;
  // Hash comparison
  FUseHashComparison := False;
  FHashOption := hoSampleHash;
  // Parallel copy
  FUseParallelCopy := True;  // 默认启用并行复制
  FParallelCopyThreads := 4;  // 默认4线程
  // 文件传输日志间隔
  FLogIntervalFiles := 20;  // 默认每20个文件记录一次
  // Throttle (0 = no throttle, used by ExecuteThrottled)
  FThrottleMs := 0;
  FFileStatePreloadLimitOverride := 0;
  FStableQuietMsOverride := 0;
  FStableTimeoutMsOverride := 0;
end;

constructor TSyncTask.CreateWithDatabase(ADatabase: TSyncDatabase);
begin
  Create;
  FDatabase := ADatabase;
end;

function TSyncTask.WaitForDebounceExit(AMaxWaitMs: Cardinal): Boolean;
begin
  // 以线程对象是否存在为准：StopRealtime 成功清理时会把 FDebounceThread 置 nil，
  // 此时无论事件状态如何都视为已退出（否则会误判成"仍在运行"）
  if not Assigned(FDebounceThread) then
    Exit(True);
  if not Assigned(FDebounceFinished) then
    Exit(False);
  Result := FDebounceFinished.WaitFor(AMaxWaitMs) = wrSignaled;
end;

class function TSyncTask.RetainedInstanceCount: Integer;
begin
  Result := GRetainedSyncTaskCount;
end;

procedure TSyncTask.MarkDebounceOutlivedDestroyForTest;
begin
  FDebounceOutlivedDestroy := True;
end;

function TSyncTask.WaitUntilStableForTest(const APath: string;
  QuietMs, TimeoutMs: Cardinal): Boolean;
begin
  Result := WaitUntilStable(APath, QuietMs, TimeoutMs);
end;

function TSyncTask.SafeCopyWithRetryForTest(const Src, Dst: string;
  out AErrorMessage: string): Boolean;
begin
  Result := SafeCopyWithRetry(Src, Dst, AErrorMessage);
end;

procedure TSyncTask.SetStableWaitForTest(AQuietMs, ATimeoutMs: Cardinal);
begin
  FStableQuietMsOverride := AQuietMs;
  FStableTimeoutMsOverride := ATimeoutMs;
end;

procedure TSyncTask.FreeInstance;
begin
  if FDebounceOutlivedDestroy then
  begin
    // 防抖线程仍在访问 FDebounceLock/FDebounceFinished/FChangeBuffer；
    // 仅从 Destroy 提前返回无法阻止 destructor 尾声的 FreeMem(Self)。
    Inc(GRetainedSyncTaskCount);
    try
      Logger.LogError('SyncTask', Format(
        'FreeInstance: instance retained because the debounce thread outlived Destroy (task %d)',
        [FTaskID]));
    except
    end;
    Exit;
  end;
  inherited;
end;

destructor TSyncTask.Destroy;
const
  // Destroy 是最后一道闸：停止信号已在 StopRealtime 发出、增量循环也已响应
  // 取消，这里只兜住"最后一个文件 IO 卡住"的窗口，宁可泄漏也不无限等待。
  DEBOUNCE_DESTROY_WAIT_MS = 15000;
var
  DebounceAlive: Boolean;
begin
  try
    StopRealtime;
  except
    on E: Exception do
      Logger.LogDebug('SyncTask', 'StopRealtime in Destroy: ' + E.Message);
  end;
  FreeAndNil(FWatcher);
  FreeAndNil(FWatcher2);

  // 必须先取状态再决定释放哪些字段。StopRealtime 超时会保留 FDebounceThread
  // 并提前返回，此时线程仍在访问锁/事件/缓冲，释放它们就是 use-after-free
  // （实测表现为进程级 Runtime error 216）。
  DebounceAlive := Assigned(FDebounceThread);
  if FDebounceOutlivedDestroy or
     (DebounceAlive and not WaitForDebounceExit(DEBOUNCE_DESTROY_WAIT_MS)) then
  begin
    Logger.LogError('SyncTask', Format(
      'Debounce thread still alive after %d ms in Destroy; leaking debounce objects (task %d)',
      [DEBOUNCE_DESTROY_WAIT_MS, FTaskID]));
    FDebounceOutlivedDestroy := True;
    inherited Destroy;
    Exit;
  end;

  FreeAndNil(FDebounceLock);
  FreeAndNil(FChangeBuffer);
  FreeAndNil(FDebounceFinished);
  FreeAndNil(FDebounceStopEvent);
  FreeAndNil(FIgnoreRegexList);
  inherited Destroy;
end;

function TSyncTask.IsCancelled: Boolean;
begin
  Result := Assigned(FCancelEvent) and (FCancelEvent.WaitFor(0) = wrSignaled);
end;

procedure TSyncTask.SyncOneDirection(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress; var FilesProcessed: Integer);
var
  Scanner: TFileScanner;
  Src, Dst, Rel, Dir: string;
  RelKey: string;
  SrcTime, DstTime: TDateTime;
  NeedCopy: Boolean;
  LocalSuccess: Boolean;
  LocalErrMsg: string;
  LocalFilesProcessed: Integer;
  LocalInfo: TSyncProgress;
  FilesToCopy: TList<TPair<string, string>>;
  CreatedDirs: TDictionary<string, Boolean>;
  FileStateMap: TDictionary<string, TFileStateCache>;
  PendingStateUpdates: TList<TFileState>;
  CooldownSet: TDictionary<string, Boolean>;
  StoredState: TFileStateCache;
  SrcSize: Int64;
  SkippedByDB: Integer;
  SkippedByCooldown: Integer;
  IsFromSource: Boolean;
  Cancelled: Boolean;
  HasStoredState: Boolean;
begin
  if not TDirectory.Exists(FromPath) then Exit;
  if IsCancelled then Exit;
  
  LocalSuccess := Success;
  LocalErrMsg := ErrMsg;
  LocalFilesProcessed := FilesProcessed;
  LocalInfo := Info;
  
  FilesToCopy := TList<TPair<string, string>>.Create;
  CreatedDirs := TDictionary<string, Boolean>.Create;
  PendingStateUpdates := TList<TFileState>.Create;
  CooldownSet := TDictionary<string, Boolean>.Create;
  FileStateMap := nil;
  SkippedByDB := 0;
  SkippedByCooldown := 0;
  try
    if Assigned(FDatabase) and (FTaskID > 0) then
    begin
      var CDMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
      try
        var CDPaths := CDMgr.GetCooldownSourcePaths(FTaskID);
        for var Pth in CDPaths do
          CooldownSet.AddOrSetValue(Pth.ToLower, True);
      finally
        CDMgr.Free;
      end;
    end;

    FileStateMap := LoadFileStateMap;
    IsFromSource := SameText(FromPath, FSourcePath);
    
    Scanner := TFileScanner.Create(FromPath, SYNC_SCAN_BATCH_SIZE);
    try
      Scanner.IgnorePatterns := FIgnoreMasks;
      Cancelled := False;
      
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        begin
          if IsCancelled then
          begin
            Continue := False;
            Cancelled := True;
            Exit;
          end;
          
          Src := FilePath;
          if ShouldIgnore(Src) then Exit;
          if (CooldownSet.Count > 0) and CooldownSet.ContainsKey(Src.ToLower) then
          begin
            Inc(SkippedByCooldown);
            Exit;
          end;
      
          Rel := Src.Substring(Length(FromPath));
          if (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) then
            Rel := Rel.Substring(1);
          RelKey := Rel.ToLower;
          Dst := TPath.Combine(ToPath, Rel);
          
          // 创建目标目录
          Dir := TPath.GetDirectoryName(Dst);
          if Dir <> '' then
          begin
            var DirKey := Dir.ToLower;
            if not CreatedDirs.ContainsKey(DirKey) then
            begin
              if not TDirectory.Exists(Dir) then
                TDirectory.CreateDirectory(Dir);
              CreatedDirs.Add(DirKey, True);
            end;
          end;

          // 预读源文件信息
          try
            SrcSize := TFile.GetSize(Src);
            SrcTime := TFile.GetLastWriteTime(Src);
          except
            on E: Exception do
            begin
              LocalSuccess := False;
              LocalErrMsg := E.Message;
              Logger.LogError('SyncTask', Format('File stat failed [%s]: %s', [Src, E.Message]));
              Inc(LocalFilesProcessed);
              LocalInfo.CurrentFile := Src;
              LocalInfo.FilesProcessed := LocalFilesProcessed;
              LocalInfo.Percent := (SYNC_PROGRESS_SCAN_MAX * LocalFilesProcessed) / (LocalFilesProcessed + SYNC_PROGRESS_ESTIMATE_FILES);
              if LocalInfo.Percent > SYNC_PROGRESS_SCAN_MAX then LocalInfo.Percent := SYNC_PROGRESS_SCAN_MAX;
              if Assigned(FOnProgress) then FOnProgress(LocalInfo);
              Exit;
            end;
          end;

          // DB增量跳过
          HasStoredState := Assigned(FileStateMap) and (FileStateMap.Count > 0) and
            FileStateMap.TryGetValue(RelKey, StoredState);
          if HasStoredState and StoredState.IsSynced and
             (SrcSize = StoredState.FileSize) and
             (Abs(SrcTime - StoredState.ModifiedTime) < SYNC_TIMESTAMP_TOLERANCE_DAYS) and
             TFile.Exists(Dst) then
          begin
            FileStateMap.Remove(RelKey);
            Inc(SkippedByDB);
            Inc(LocalFilesProcessed);
            LocalInfo.CurrentFile := Src;
            LocalInfo.FilesProcessed := LocalFilesProcessed;
            LocalInfo.Percent := (SYNC_PROGRESS_SCAN_MAX * LocalFilesProcessed) / (LocalFilesProcessed + SYNC_PROGRESS_ESTIMATE_FILES);
            if LocalInfo.Percent > SYNC_PROGRESS_SCAN_MAX then LocalInfo.Percent := SYNC_PROGRESS_SCAN_MAX;
            if Assigned(FOnProgress) then FOnProgress(LocalInfo);
            Exit;
          end;
          if HasStoredState then
            FileStateMap.Remove(RelKey);

          // 确定是否需要复制
          NeedCopy := False;
          try
            NeedCopy := DetermineNeedCopy(Src, Dst, SrcSize, SrcTime, IsFromSource, DstTime);
            
            if NeedCopy then
            begin
              FilesToCopy.Add(TPair<string, string>.Create(Src, Dst));
              if FilesToCopy.Count >= SYNC_COPY_FLUSH_BATCH_SIZE then
                FlushPendingCopyBatch(FilesToCopy, LocalSuccess, LocalErrMsg, False);
            end
            else if Assigned(FDatabase) and (FTaskID > 0) then
            begin
              var NewState: TFileState;
              NewState.TaskID := FTaskID;
              NewState.FilePath := Rel;
              NewState.FileHash := '';
              NewState.FileSize := SrcSize;
              NewState.ModifiedTime := SrcTime;
              NewState.LastSyncTime := Now;
              NewState.SyncStatus := 'synced';
              NewState.ExistsInSource := True;
              NewState.ExistsInTarget := True;
              PendingStateUpdates.Add(NewState);
              if PendingStateUpdates.Count >= SYNC_STATE_FLUSH_BATCH_SIZE then
              begin
                BatchSaveFileStates(PendingStateUpdates);
                PendingStateUpdates.Clear;
              end;
            end;
          except
            on E: Exception do
            begin
              LocalSuccess := False;
              LocalErrMsg := E.Message;
              Logger.LogError('SyncTask', Format('File check failed [%s]: %s', [Src, E.Message]));
            end;
          end;

          Inc(LocalFilesProcessed);
          LocalInfo.CurrentFile := Src;
          LocalInfo.FilesProcessed := LocalFilesProcessed;

          if (FLogIntervalFiles > 0) and (LocalFilesProcessed mod FLogIntervalFiles = 0) then
          begin
            var ScanMsg := Format('Scanned %d files, current: %s', [LocalFilesProcessed, ExtractFileName(Src)]);
            Logger.LogInfo('SyncTask', ScanMsg);
            if Assigned(FOnLog) then FOnLog(ScanMsg, 0);
            if FThrottleMs > 0 then Sleep(FThrottleMs);
          end;

          LocalInfo.Percent := (SYNC_PROGRESS_SCAN_MAX * LocalFilesProcessed) / (LocalFilesProcessed + SYNC_PROGRESS_ESTIMATE_FILES);
          if LocalInfo.Percent > SYNC_PROGRESS_SCAN_MAX then LocalInfo.Percent := SYNC_PROGRESS_SCAN_MAX;
          if Assigned(FOnProgress) then FOnProgress(LocalInfo);
        end);
    finally
      Scanner.Free;
    end;
    
    // 执行文件复制
    if not (Cancelled or IsCancelled) and (FilesToCopy.Count > 0) then
    begin
      FlushPendingCopyBatch(FilesToCopy, LocalSuccess, LocalErrMsg, True);
      LocalInfo.Percent := SYNC_PROGRESS_COMPLETE;
      if Assigned(FOnProgress) then FOnProgress(LocalInfo);
    end;
    
    BatchSaveFileStates(PendingStateUpdates);
    
    if SkippedByDB > 0 then
    begin
      var SkipMsg := Format('Incremental skip: %d files unchanged (DB cache hit)', [SkippedByDB]);
      Logger.LogInfo('SyncTask', SkipMsg);
      if Assigned(FOnLog) then FOnLog(SkipMsg, 0);
    end;

    if SkippedByCooldown > 0 then
    begin
      var CdMsg := Format('Cooldown skip: %d failed/cooling files skipped from sync queue', [SkippedByCooldown]);
      Logger.LogInfo('SyncTask', CdMsg);
      if Assigned(FOnLog) then FOnLog(CdMsg, 0);
    end;
  finally
    CooldownSet.Free;
    CreatedDirs.Free;
    FilesToCopy.Free;
    FileStateMap.Free;
    PendingStateUpdates.Free;
  end;
  
  Success := LocalSuccess;
  ErrMsg := LocalErrMsg;
  FilesProcessed := LocalFilesProcessed;
  Info := LocalInfo;
end;

procedure TSyncTask.Execute;
var
  Info: TSyncProgress;
  Success: Boolean;
  ErrMsg: string;
  FilesProcessed: Integer;
  ValidationResult: TPathValidationResult;
  StartTime: TDateTime;
  History: TSyncHistory;
begin
  Success := True;
  ErrMsg := '';
  FilesProcessed := 0;
  StartTime := Now;
  
  ValidationResult := TPathSecurity.ValidatePath(FSourcePath);
  if ValidationResult <> pvrValid then
  begin
    Success := False;
    ErrMsg := TrFmt('SyncEngine.SourcePathSecurityCheckFailedFmt',
      '源路径安全检查失败: %s',
      [TPathSecurity.GetValidationErrorMessage(ValidationResult)]);
    if Assigned(FOnComplete) then
      FOnComplete(False, ErrMsg);
    Logger.LogError('SyncTask', 'Execute: ' + ErrMsg);
    Exit;
  end;
  
  ValidationResult := TPathSecurity.ValidatePath(FTargetPath);
  if ValidationResult <> pvrValid then
  begin
    Success := False;
    ErrMsg := TrFmt('SyncEngine.TargetPathSecurityCheckFailedFmt',
      '目标路径安全检查失败: %s',
      [TPathSecurity.GetValidationErrorMessage(ValidationResult)]);
    if Assigned(FOnComplete) then
      FOnComplete(False, ErrMsg);
    Logger.LogError('SyncTask', 'Execute: ' + ErrMsg);
    Exit;
  end;
  
  // 检查并恢复网络路径
  if TNetworkRecoveryManager.Instance.IsNetworkPath(FSourcePath) then
  begin
    Logger.LogInfo('SyncTask', 'Checking network path availability: ' + FSourcePath);
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FSourcePath).CheckAndWaitIfNeeded(FCancelEvent) then
    begin
      Success := False;
      ErrMsg := TrFmt('SyncEngine.SourceNetworkPathUnreachableFmt',
        '源路径网络不可达，已尝试自动恢复但失败: %s', [FSourcePath]);
      if Assigned(FOnComplete) then
        FOnComplete(False, ErrMsg);
      Logger.LogError('SyncTask', ErrMsg);
      Exit;
    end;
  end;
  
  if TNetworkRecoveryManager.Instance.IsNetworkPath(FTargetPath) then
  begin
    Logger.LogInfo('SyncTask', 'Checking network path availability: ' + FTargetPath);
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FTargetPath).CheckAndWaitIfNeeded(FCancelEvent) then
    begin
      Success := False;
      ErrMsg := TrFmt('SyncEngine.TargetNetworkPathUnreachableFmt',
        '目标路径网络不可达，已尝试自动恢复但失败: %s', [FTargetPath]);
      if Assigned(FOnComplete) then
        FOnComplete(False, ErrMsg);
      Logger.LogError('SyncTask', ErrMsg);
      Exit;
    end;
  end;
  
  // 验证源路径存在
  if not TDirectory.Exists(FSourcePath) then
  begin
    // 双向同步时，源路径不存在可能需要创建
    if FSyncDirection = uSyncDatabase.sdBidirectional then
    begin
      try
        TDirectory.CreateDirectory(FSourcePath);
      except
        on E: Exception do
        begin
          Success := False;
          ErrMsg := TrFmt('SyncEngine.CreateSourcePathFailedFmt',
            '创建源路径失败: %s (%s)', [FSourcePath, E.Message]);
        end;
      end;
    end
    else
    begin
      Success := False;
      ErrMsg := TrFmt('SyncEngine.SourcePathNotFoundFmt',
        '源路径不存在: %s', [FSourcePath]);
    end;
  end;
  
  // 验证目标路径存在
  if Success and (not TDirectory.Exists(FTargetPath)) then
  begin
    try
      TDirectory.CreateDirectory(FTargetPath);
    except
      on E: Exception do
      begin
        Success := False;
        ErrMsg := TrFmt('SyncEngine.CreateTargetPathFailedFmt',
          '创建目标路径失败: %s (%s)', [FTargetPath, E.Message]);
      end;
    end;
  end;

  if not Success then
  begin
    if Assigned(FOnComplete) then
      FOnComplete(False, TrFmt('SyncEngine.TaskSyncFailedFmt',
        '任务[%s] 同步失败：%s', [FName, ErrMsg]));
    Exit;
  end;

  FStatus := uSyncDatabase.ssRunning;
  ParseIgnoreRules;
  FillChar(Info, SizeOf(Info), 0);
  
  Logger.LogInfo('SyncTask', TrFmt('SyncEngine.StartingTaskFmt',
    '开始同步任务: %s', [FName]));
  
  // 根据同步方向执行同步
  case FSyncDirection of
    uSyncDatabase.sdSourceToTarget:
      begin
        SyncOneDirection(FSourcePath, FTargetPath, Success, ErrMsg, Info, FilesProcessed);
        // 检测删除：源中删除的文件应该从目标中移除
        DetectAndPropagateDeletes(FSourcePath, FTargetPath, Success, ErrMsg);
      end;
      
    uSyncDatabase.sdTargetToSource:
      begin
        SyncOneDirection(FTargetPath, FSourcePath, Success, ErrMsg, Info, FilesProcessed);
        // 检测删除：目标中删除的文件应该从源中移除
        DetectAndPropagateDeletes(FTargetPath, FSourcePath, Success, ErrMsg);
      end;
      
    uSyncDatabase.sdBidirectional:
      begin
        // 先同步源到目标
        SyncOneDirection(FSourcePath, FTargetPath, Success, ErrMsg, Info, FilesProcessed);
        // 再同步目标到源
        SyncOneDirection(FTargetPath, FSourcePath, Success, ErrMsg, Info, FilesProcessed);
        // 双向同步时，两个方向都检测删除
        DetectAndPropagateDeletes(FSourcePath, FTargetPath, Success, ErrMsg);
        DetectAndPropagateDeletes(FTargetPath, FSourcePath, Success, ErrMsg);
      end;
  end;
  
  // 清理过期的回收站文件
  CleanupRecycleBins;
  
  // 重试之前失败的文件
  try
    RetryFailedFiles;
  except
    on E: Exception do
      Logger.LogWarning('SyncTask', 'Failed file retry encountered error: ' + E.Message);
  end;

  if Success then
    FStatus := uSyncDatabase.ssCompleted
  else
    FStatus := uSyncDatabase.ssError;

  // 记录同步历史
  if Assigned(FDatabase) and (FTaskID > 0) then
  begin
    try
      FillChar(History, SizeOf(History), 0);
      History.TaskID := FTaskID;
      if FMode = uSyncDatabase.smRealtime then
        History.SyncType := 'realtime'
      else
        History.SyncType := 'manual';
      History.StartTime := StartTime;
      History.EndTime := Now;
      History.FilesScanned := FilesProcessed;
      if Success then
        History.Status := 'success'
      else
        History.Status := 'error';
      History.ErrorMessage := ErrMsg;
      FDatabase.CreateSyncHistory(History);
    except
      on E: Exception do
        Logger.LogWarning('SyncTask', 'Failed to record sync history: ' + E.Message);
    end;
  end;

  if Assigned(FOnComplete) then FOnComplete(Success, ErrMsg);
end;

procedure TSyncTask.ExecuteThrottled(ThrottleMs: Cardinal = 5);
var
  PrevLimitOverride: Integer;
begin
  Logger.LogInfo('SyncTask', TrFmt('SyncEngine.BackgroundScanStarted',
    '后台补偿扫描开始: %s', [FName]));
  if Assigned(FOnLog) then
    FOnLog(TrFmt('SyncEngine.BackgroundScanStarted',
      '后台补偿扫描开始: %s', [FName]), 0);

  FThrottleMs := ThrottleMs;
  PrevLimitOverride := FFileStatePreloadLimitOverride;
  FFileStatePreloadLimitOverride := SYNC_PRELOAD_FILE_STATE_LIMIT_THROTTLED;
  try
    Execute;
  finally
    FThrottleMs := 0;
    FFileStatePreloadLimitOverride := PrevLimitOverride;
  end;

  Logger.LogInfo('SyncTask', TrFmt('SyncEngine.BackgroundScanCompleted',
    '后台补偿扫描完成: %s', [FName]));
  if Assigned(FOnLog) then
    FOnLog(TrFmt('SyncEngine.BackgroundScanCompleted',
      '后台补偿扫描完成: %s', [FName]), 0);
end;

function TSyncTask.LoadFileStateMap: TDictionary<string, TFileStateCache>;
var
  FileStateCount: Integer;
  EffectiveLimit: Integer;
begin
  Result := nil;
  if not Assigned(FDatabase) or (FTaskID <= 0) then Exit;
  
  try
    if FFileStatePreloadLimitOverride > 0 then
      EffectiveLimit := FFileStatePreloadLimitOverride
    else
      EffectiveLimit := SYNC_PRELOAD_FILE_STATE_LIMIT;

    FileStateCount := FDatabase.GetFileStateCount(FTaskID);
    if FileStateCount > EffectiveLimit then
    begin
      Logger.LogInfo('SyncTask', Format(
        'Skipped preloading %d file states for task %d (limit=%d) to reduce memory usage',
        [FileStateCount, FTaskID, EffectiveLimit]));
      Exit;
    end;

    Result := FDatabase.GetFileStateMap(FTaskID);
    if Assigned(Result) and (Result.Count > 0) then
      Logger.LogInfo('SyncTask', Format('Loaded %d file states for incremental skip', [Result.Count]));
  except
    on E: Exception do
    begin
      Logger.LogWarning('SyncTask', 'Failed to load file states: ' + E.Message);
      FreeAndNil(Result);
    end;
  end;
end;

procedure TSyncTask.ScanOnly(AFullSnapshot: Boolean; ABaselineMissing: PBoolean;
  const ACallback: TScanCallback);
{ 只扫描不传输。回调签名: (action, absPath, size, mtime, hash, fromPath)
  action ∈ added/modified/deleted; hash 空=mtime 模式; fromPath 空除非 renamed(本版未做 rename 配对)
  规格法源: docs/deepsync-scan-cli-spec.md §3.3/§4.1。绝不触发复制路径。

  缺陷F 流式归并比对 (2026-07-25 落地): 基线不再全量 load 成 TDictionary (O(n) 内存,
  百万级文件夹会崩), 改双游标归并:
    - 磁盘侧: TFileScanner.EnumerateFiles 现已产全局字典序 (uFileScanner 改动1),
      回调逐文件 (O(1) 持单文件)。
    - 基线侧: GetFileStatePathsPaged keyset 分页拉 file_path (原大小写, ORDER BY
      file_path = SQLite BINARY/字节序), 每页有界 (PAGE_LIMIT=1000)。
  两侧同序 (二进制序, 与 SQLite BINARY 对齐; 磁盘绝对路径与相对路径共享同前缀,
  字典序一致), 归并:
    base < disk → deleted (基线有、磁盘无) → 推进 base
    base = disk → modified/unchanged (点查 GetFileState 比大小/mtime) → 推进两侧
    base > disk → added (磁盘有、基线无) → 推进 disk
  内存: O(PAGE_LIMIT) 基线 + O(FLUSH_BATCH) 写回缓冲, 与文件夹大小无关 (老板功能目标)。 }
const
  PAGE_LIMIT = 1000;
  FLUSH_BATCH = 5000;   // NewStates 写回缓冲上限 (流式落盘, 避免 O(n) 崩)
var
  NewStates: TList<TFileState>;
  DelList: TList<string>;           // 增量模式: deleted 文件的原 file_path (保原大小写), 写回后从 file_states 清除
  Scanner: TFileScanner;
  AbsPath, RelPath, DiskKey: string;
  LocalBase: string;                // FSourcePath 规范为 OS 原生(反斜杠)绝对路径, 与 scanner AbsPath 分隔符一致
  LocalDelPath: string;
  BasePaths: TArray<string>;        // 当前基线页 (原大小写 file_path, BINARY 升序)
  BaseIdx: Integer;                 // 当前页内游标
  BaseExhausted: Boolean;           // 基线全量已读完 (无更多页)
  BaseLastPath: string;             // keyset 分页游标 (上一页末 file_path)
  Cached: TFileStateCache;
  HasCached: Boolean;
  State: TFileState;
  DoCont: Boolean;
  CacheHits, CacheMisses, ModifiedCnt, AddedCnt, DeletedCnt: Integer;

begin
  DeletedCnt := 0;
  if Assigned(ABaselineMissing) then
    ABaselineMissing^ := False;

  if not Assigned(FDatabase) or (FTaskID <= 0) or (FSourcePath = '') then
    Exit;

  // 缺陷C母体: FSourcePath 可能含正斜杠, scanner AbsPath 是 OS 原生反斜杠;
  // ExtractRelativePath 对 base/path 分隔符不一致会输出残废相对路径。先手工
  // 正斜杠转反斜杠再 ExpandFileName 走 OS GetFullPathNameW 绝对化, 保证
  // LocalBase = D:\...\docs OS 原生。回调出口仍由 dpr NormalizePathToForwardSlash 统一。
  try
    LocalBase := ExpandFileName(StringReplace(FSourcePath, '/', '\', [rfReplaceAll]));
  except
    LocalBase := StringReplace(FSourcePath, '/', '\', [rfReplaceAll]);
  end;
  DelList := TList<string>.Create;

  NewStates := TList<TFileState>.Create;
  Scanner := nil;
  BasePaths := nil;
  BaseIdx := 0;
  BaseExhausted := False;
  BaseLastPath := '';
  CacheHits := 0; CacheMisses := 0; ModifiedCnt := 0; AddedCnt := 0;
  try
    try
      // 增量模式: 预取基线第一页。空页 = 基线缺失 → 提示先 full-snapshot (规格§6)。
      if (not AFullSnapshot) then
      begin
        // 预取基线第一页 (内联, 不用嵌套过程 — 闭包不可捕获)
        BasePaths := FDatabase.GetFileStatePathsPaged(FTaskID, PAGE_LIMIT, BaseLastPath);
        if Length(BasePaths) = 0 then
        begin
          BaseExhausted := True;
          BaseIdx := 0;
        end
        else
        begin
          BaseIdx := 0;
          BaseLastPath := BasePaths[High(BasePaths)];
        end;
        if BaseExhausted then
        begin
          if Assigned(ABaselineMissing) then
            ABaselineMissing^ := True;
          Exit;
        end;
      end;

      if Length(FIgnoreMasks) = 0 then
        ParseIgnoreRules;
      // 缺陷C母体: Scanner 必须用 LocalBase(OS 原生反斜杠绝对), 不可用 FSourcePath(正斜杠)。
      Scanner := TFileScanner.Create(LocalBase, 1000);
      try
        var CombinedIgnores := TList<string>.Create;
        try
          for var P in FIgnoreMasks do
            if CombinedIgnores.IndexOf(P) < 0 then CombinedIgnores.Add(P);
          for var P in BuildAutomaticIgnorePatterns do
            if CombinedIgnores.IndexOf(P) < 0 then CombinedIgnores.Add(P);
          Scanner.IgnorePatterns := CombinedIgnores.ToArray;
        finally
          CombinedIgnores.Free;
        end;
        Scanner.IncludePatterns := FIncludeMasks;
      except
        // 规则配置失败不阻断扫描
      end;

      DoCont := True;
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        var
          Ig: Boolean;
          CurSize: Int64;
          CurTime: TDateTime;
          HashVal: string;
          Cmp: Integer;
        begin
          if not DoCont then
          begin
            Continue := False;
            Exit;
          end;
          AbsPath := FilePath;
          // 忽略规则与包含规则
          try
            Ig := ShouldIgnore(AbsPath) or
                  ((Length(FIncludeMasks) > 0) and not TFileScanner.PathMatchesIncludePatterns(AbsPath, FIncludeMasks));
          except
            Ig := False;
          end;
          if Ig then Exit;

          // 绝对→相对 base 的 key。缺陷C母体(深): ExtractRelativePath 要求 base
          // 带 IncludeTrailingPathDelimiter 尾, 否则尾段视为"文件名"逐级错位。
          RelPath := ExtractRelativePath(IncludeTrailingPathDelimiter(LocalBase), AbsPath);
          // 流式归并键 = 原大小写 RelPath (二进制序), 对齐 SQLite BINARY ORDER BY file_path。
          // 不再 LowerCase (dict 版用小写做不敏感去重, 流式版走精确大小写点查 + BINARY 序归并)。
          DiskKey := RelPath;

          // 读取当前文件 size/mtime (walk 中途不可读 → 跳过该文件, 规格§6 不整盘失败)
          try
            if not TFile.Exists(AbsPath) then Exit;  // 竞态: 枚举后已删
            CurSize := TFile.GetSize(AbsPath);
            CurTime := TFile.GetLastWriteTime(AbsPath);
          except
            Exit;
          end;

          HashVal := '';
          if FUseHashComparison then
          begin
            try
              HashVal := TFileHasher.ComputeSHA256(AbsPath, FHashOption);
            except
              HashVal := '';
            end;
          end;

          // === 归并: 推进基线游标, 发出所有 < DiskKey 的 deleted ===
          // 基线侧 file_path 升序; base < disk 即基线有而磁盘无 → deleted。
          if not AFullSnapshot then
          begin
            while (not BaseExhausted) and (BaseIdx < Length(BasePaths)) do
            begin
              Cmp := CompareStr(BasePaths[BaseIdx], DiskKey);
              if Cmp < 0 then
              begin
                // base < disk → 检查是否被规则排除
                AbsPath := TPath.Combine(LocalBase, BasePaths[BaseIdx]);
                if ShouldIgnore(AbsPath) or
                   ((Length(FIncludeMasks) > 0) and not TFileScanner.PathMatchesIncludePatterns(AbsPath, FIncludeMasks)) then
                begin
                  // 属被过滤文件，不报 deleted，但从基线清理
                  DelList.Add(BasePaths[BaseIdx]);
                  Inc(BaseIdx);
                end
                else
                begin
                  if Assigned(ACallback) then
                    ACallback('deleted', AbsPath, 0, 0, '', '');
                  Inc(DeletedCnt);
                  DelList.Add(BasePaths[BaseIdx]);
                  Inc(BaseIdx);
                end;
              end
              else
              begin
                // base >= disk → 停止推进 (相等或已超过, 留给下方 == / added 判定)
                Break;
              end;
            end;
            // 当前页已耗尽但基线未必全完: 拉下一页继续推进 (循环直到遇到 base>=disk 或基线耗尽)
            while (not BaseExhausted) and (BaseIdx >= Length(BasePaths)) do
            begin
              BasePaths := FDatabase.GetFileStatePathsPaged(FTaskID, PAGE_LIMIT, BaseLastPath);
              if Length(BasePaths) = 0 then
              begin
                BaseExhausted := True;
                BaseIdx := 0;
              end
              else
              begin
                BaseIdx := 0;
                BaseLastPath := BasePaths[High(BasePaths)];
                // 立即评估新页首条 vs DiskKey: 仍 < 则继续 deleted, 否则停
                while (BaseIdx < Length(BasePaths)) do
                begin
                  Cmp := CompareStr(BasePaths[BaseIdx], DiskKey);
                  if Cmp < 0 then
                  begin
                    AbsPath := TPath.Combine(LocalBase, BasePaths[BaseIdx]);
                    if ShouldIgnore(AbsPath) or
                       ((Length(FIncludeMasks) > 0) and not TFileScanner.PathMatchesIncludePatterns(AbsPath, FIncludeMasks)) then
                    begin
                      DelList.Add(BasePaths[BaseIdx]);
                      Inc(BaseIdx);
                    end
                    else
                    begin
                      if Assigned(ACallback) then
                        ACallback('deleted', AbsPath, 0, 0, '', '');
                      Inc(DeletedCnt);
                      DelList.Add(BasePaths[BaseIdx]);
                      Inc(BaseIdx);
                    end;
                  end
                  else
                    Break;
                end;
              end;
            end;
          end;

          // === 当前 DiskKey 的归类 ===
          if (not AFullSnapshot) and (not BaseExhausted) and (BaseIdx < Length(BasePaths))
             and (CompareStr(BasePaths[BaseIdx], DiskKey) = 0) then
          begin
            // base == disk → 命中基线, 点查比对 size/mtime
            Inc(CacheHits);
            HasCached := FDatabase.GetFileState(FTaskID, DiskKey, Cached);
            if HasCached then
            begin
              // mtime 比对按基线存储精度(秒)进行 (BCW-TD20260724-001):
              // file_states.modified_time 截断到秒存入, 读回秒级; CurTime 带 NTFS
              // 亚秒(100ns)精度。用 DateTimeToUnix 把两侧规约到 Unix 秒后比较,
              // 消除亚秒假阳性; size 仍严格不等判定 (size 变 → 必 modified)。
              if (Cached.FileSize <> CurSize) or
                 (DateTimeToUnix(Cached.ModifiedTime) <> DateTimeToUnix(CurTime)) then
              begin
                Inc(ModifiedCnt);
                if Assigned(ACallback) then
                  ACallback('modified', AbsPath, CurSize, CurTime, HashVal, '');
              end;
              // else 无变化, 不输出
            end
            else
            begin
              // 基线页有 key 但点查 miss (大小写被跨会话改过) → 视 added, 不报 modified
              Inc(CacheMisses);
              Inc(AddedCnt);
              if Assigned(ACallback) then
                ACallback('added', AbsPath, CurSize, CurTime, HashVal, '');
            end;
            Inc(BaseIdx);  // 消费此基线条目
          end
          else
          begin
            // 基线耗尽 / base > disk / 全量模式 → added
            Inc(CacheMisses);
            Inc(AddedCnt);
            if Assigned(ACallback) then
              ACallback('added', AbsPath, CurSize, CurTime, HashVal, '');
          end;

          // 收集新快照状态供写回
          State := Default(TFileState);
          State.TaskID := FTaskID;
          State.FilePath := RelPath;
          State.FileHash := HashVal;
          State.FileSize := CurSize;
          State.ModifiedTime := CurTime;
          State.LastSyncTime := Now;
          State.SyncStatus := 'synced';
          State.ExistsInSource := True;
          State.ExistsInTarget := True;
          NewStates.Add(State);
          // 流式写回: NewStates 达 FLUSH_BATCH 即落盘清空, 否则百万级文件夹
          // NewStates 单列表无限长 → O(n) 内存崩溃 (缺陷F 流式目标)。BatchUpdateFileStates
          // 走 INSERT OR REPLACE 幂等 upsert, 分批不丢不错。
          if NewStates.Count >= FLUSH_BATCH then
          begin
            BatchSaveFileStates(NewStates);
            NewStates.Clear;
          end;
        end);

      // 磁盘遍历结束: 基线剩余条目 (当前页余 + 后续所有页) 全是 deleted (仅增量模式)
      if (not AFullSnapshot) and (not BaseExhausted) then
      begin
        while not BaseExhausted do
        begin
          if BaseIdx >= Length(BasePaths) then
          begin
            // 内联拉下一页
            BasePaths := FDatabase.GetFileStatePathsPaged(FTaskID, PAGE_LIMIT, BaseLastPath);
            if Length(BasePaths) = 0 then
            begin
              BaseExhausted := True;
              BaseIdx := 0;
            end
            else
            begin
              BaseIdx := 0;
              BaseLastPath := BasePaths[High(BasePaths)];
            end;
            if BaseExhausted then Break;
            Continue;
          end;
          // 内联 EmitDeleted
          AbsPath := TPath.Combine(LocalBase, BasePaths[BaseIdx]);
          if ShouldIgnore(AbsPath) or
             ((Length(FIncludeMasks) > 0) and not TFileScanner.PathMatchesIncludePatterns(AbsPath, FIncludeMasks)) then
          begin
            DelList.Add(BasePaths[BaseIdx]);
            Inc(BaseIdx);
          end
          else
          begin
            if Assigned(ACallback) then
              ACallback('deleted', AbsPath, 0, 0, '', '');
            Inc(DeletedCnt);
            DelList.Add(BasePaths[BaseIdx]);
            Inc(BaseIdx);
          end;
        end;
      end;

      // 写回新快照基线 (复用 BatchSaveFileStates; 全量模式先清旧)
      if AFullSnapshot and Assigned(FDatabase) then
      begin
        try
          FDatabase.DeleteFileStates(FTaskID);
        except
        end;
      end;
      BatchSaveFileStates(NewStates);

      // 增量模式: 物理已删文件须从 file_states 清除, 否则旧行永久残留致"幽灵 deleted"
      // 每次扫描恒报 deleted 永不收敛 (语义违反规格§6 基线稳定)。便于幂等: 仅当 DelList
      // 非空时逐条删, 失败仅留痕 (UI/会话级异常不影响本次扫描结果正确性)。
      if (not AFullSnapshot) and Assigned(FDatabase) and (DelList.Count > 0) then
      begin
        try
          for LocalDelPath in DelList do
          try
            FDatabase.DeleteFileState(FTaskID, LocalDelPath);
          except
            on E: Exception do
              Logger.LogWarning('SyncTask',
                'DeleteFileState failed (path=' + LocalDelPath + '): ' + E.Message);
          end;
        except
          on E: Exception do
            Logger.LogWarning('SyncTask', 'DeleteFileState loop failed: ' + E.Message);
        end;
      end;

      // 命中率汇总: 诊断增量扫描基线对齐 (BCW-TD20260724-001)
      if not AFullSnapshot then
        Logger.LogInfo('SyncTask', Format(
          'ScanOnly incremental (streaming merge): scanned=%d cacheHit=%d cacheMiss=%d modified=%d added=%d deleted=%d',
          [NewStates.Count, CacheHits, CacheMisses, ModifiedCnt, AddedCnt, DeletedCnt]))
      else
        Logger.LogInfo('SyncTask', Format(
          'ScanOnly full-snapshot: scanned=%d added=%d',
          [NewStates.Count, AddedCnt]));
    except
      on E: Exception do
        Logger.LogError('SyncTask', 'ScanOnly failed: ' + E.Message);
    end;
  finally
    NewStates.Free;
    Scanner.Free;
    DelList.Free;
  end;
end;

function TSyncTask.DetermineNeedCopy(const Src, Dst: string; SrcSize: Int64; SrcTime: TDateTime; IsFromSource: Boolean; out DstTime: TDateTime): Boolean;
begin
  Result := False;
  DstTime := 0;
  
  if not TFile.Exists(Dst) then
  begin
    Result := True;  // 目标不存在，复制
    Exit;
  end;
  
  // 检查文件大小
  if SrcSize <> TFile.GetSize(Dst) then
  begin
    DstTime := TFile.GetLastWriteTime(Dst);
    Result := (SrcTime > DstTime);
    
    // 双向同步冲突策略
    if FSyncDirection = uSyncDatabase.sdBidirectional then
    begin
      case FConflictStrategy of
        uSyncDatabase.csSourcePriority:
          Result := IsFromSource;
        uSyncDatabase.csTargetPriority:
          Result := not IsFromSource;
      end;
    end;
    Exit;
  end;
  
  // 大小相同，根据配置选择比较方式
  DstTime := TFile.GetLastWriteTime(Dst);
  
  if FUseHashComparison then
  begin
    if not TFileHasher.CompareFiles(Src, Dst, FHashOption) then
    begin
      Result := (SrcTime > DstTime);
      
      if FSyncDirection = uSyncDatabase.sdBidirectional then
      begin
        case FConflictStrategy of
          uSyncDatabase.csSourcePriority:
            Result := IsFromSource;
          uSyncDatabase.csTargetPriority:
            Result := not IsFromSource;
        end;
      end;
      
      Logger.LogDebug('SyncTask', Format('Hash differs [%s], src newer=%d', 
        [ExtractFileName(Src), Ord(SrcTime > DstTime)]));
    end;
  end
  else
  begin
    Result := (SrcTime > DstTime);
  end;
end;

procedure TSyncTask.ExecuteParallelCopy(FilesToCopy: TList<TPair<string, string>>; var Success: Boolean; var ErrMsg: string);
var
  Opts: TFileCopyOptions;
  Copier: TFileCopier;
  BatchResult: TBatchCopyResult;
  RetryMgr: TFailedFileRetryManager;
  I: Integer;
  FailedResult: TFileCopyResult;
begin
  Opts := TFileCopyOptions.Default;
  Opts.MaxParallel := FParallelCopyThreads;
  Opts.RetryCount := SYNC_RETRY_COUNT;
  Opts.RetryDelayMs := SYNC_RETRY_DELAY_MS;
  Opts.PreserveTimestamp := True;
  
  Copier := TFileCopier.Create(Opts);
  try
    BatchResult := Copier.CopyFiles(FilesToCopy.ToArray);
    
    if BatchResult.FailedCount > 0 then
    begin
      Success := False;
      ErrMsg := TrFmt('SyncEngine.CopyFailedCountFmt',
        '%d 个文件复制失败', [Integer(BatchResult.FailedCount)]);
      
      RetryMgr := nil;
      if Assigned(FDatabase) then
        RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
      try
        for I := 0 to High(BatchResult.FailedFiles) do
        begin
          FailedResult := BatchResult.FailedFiles[I];
          Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
            [FailedResult.SourcePath, FailedResult.ErrorMessage]));
          
          if Assigned(RetryMgr) then
            RetryMgr.RecordOrRetryFailure(FTaskID, FailedResult.SourcePath, 
              FailedResult.DestPath, ffoCopy, FailedResult.ErrorMessage, SYNC_RETRY_MAX_ATTEMPTS,
              FailedResult.IsPermanentFailure);
        end;
      finally
        RetryMgr.Free;
      end;
    end;
    
    var BatchMsg := TrFmt('SyncEngine.CopyBatchCompletedFmt',
      '批量复制完成: %d 成功, %d 失败, 耗时 %d ms',
      [BatchResult.SuccessCount, BatchResult.FailedCount, BatchResult.ElapsedMs]);
    Logger.LogInfo('SyncTask', BatchMsg);
    if Assigned(FOnLog) then FOnLog(BatchMsg, 0);
  finally
    Copier.Free;
  end;
end;

procedure TSyncTask.ExecuteSequentialCopy(FilesToCopy: TList<TPair<string, string>>; var Success: Boolean; var ErrMsg: string; AReportProgress: Boolean = True);
var
  Opts: TFileCopyOptions;
  Copier: TFileCopier;
  RetryMgr: TFailedFileRetryManager;
  I: Integer;
  CopyResult: TFileCopyResult;
  LocalInfo: TSyncProgress;
begin
  Opts := TFileCopyOptions.Default;
  Opts.RetryCount := SYNC_RETRY_COUNT;
  Opts.RetryDelayMs := SYNC_RETRY_DELAY_MS;
  
  Copier := TFileCopier.Create(Opts);
  RetryMgr := nil;
  if Assigned(FDatabase) then
    RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
  try
    for I := 0 to FilesToCopy.Count - 1 do
    begin
      if IsCancelled then
      begin
        Logger.LogInfo('SyncTask', Tr('SyncEngine.CopyStoppedCancelled',
          '任务已取消，停止复制'));
        Break;
      end;
      
      try
        CopyResult := Copier.CopyFile(FilesToCopy[I].Key, FilesToCopy[I].Value);
        if not CopyResult.Success then
        begin
          Success := False;
          ErrMsg := CopyResult.ErrorMessage;
          Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
            [FilesToCopy[I].Key, CopyResult.ErrorMessage]));
          
          if Assigned(RetryMgr) then
            RetryMgr.RecordOrRetryFailure(FTaskID, FilesToCopy[I].Key, 
              FilesToCopy[I].Value, ffoCopy, CopyResult.ErrorMessage, SYNC_RETRY_MAX_ATTEMPTS,
              CopyResult.IsPermanentFailure);
        end;
      except
        on E: Exception do
        begin
          Success := False;
          ErrMsg := E.Message;
          Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
            [FilesToCopy[I].Key, E.Message]));
          if Assigned(RetryMgr) then
            RetryMgr.RecordOrRetryFailure(FTaskID, FilesToCopy[I].Key,
              FilesToCopy[I].Value, ffoCopy, E.Message, SYNC_RETRY_MAX_ATTEMPTS,
              IsPermanentCopyException(E));
        end;
      end;
      
      // 日志进度
      if (FLogIntervalFiles > 0) and ((I + 1) mod FLogIntervalFiles = 0) then
      begin
        var CopyMsg := Format('Copied %d/%d files, current: %s',
          [I + 1, FilesToCopy.Count, ExtractFileName(FilesToCopy[I].Key)]);
        Logger.LogInfo('SyncTask', CopyMsg);
        if Assigned(FOnLog) then FOnLog(CopyMsg, 0);
        
        if FThrottleMs > 0 then
          Sleep(FThrottleMs);
      end;
      
      if AReportProgress then
      begin
        LocalInfo.CurrentFile := FilesToCopy[I].Key;
        if FilesToCopy.Count > 0 then
          LocalInfo.Percent := SYNC_PROGRESS_SCAN_MAX + ((I + 1) / FilesToCopy.Count) * (SYNC_PROGRESS_COMPLETE - SYNC_PROGRESS_SCAN_MAX)
        else
          LocalInfo.Percent := SYNC_PROGRESS_COMPLETE;
        if Assigned(FOnProgress) then FOnProgress(LocalInfo);
      end;
    end;
  finally
    RetryMgr.Free;
    Copier.Free;
  end;
end;

procedure TSyncTask.FlushPendingCopyBatch(FilesToCopy: TList<TPair<string, string>>;
  var Success: Boolean; var ErrMsg: string; AReportProgress: Boolean);
begin
  if (FilesToCopy.Count = 0) or IsCancelled then
    Exit;

  var StartCopyMsg := TrFmt('SyncEngine.StartCopyFilesFmt',
    '开始复制 %d 个文件...', [Integer(FilesToCopy.Count)]);
  Logger.LogInfo('SyncTask', StartCopyMsg);
  if Assigned(FOnLog) then
    FOnLog(StartCopyMsg, 0);

  if FLogIntervalFiles > 0 then
  begin
    var FirstFileMsg := Format('First file to copy: %s', [ExtractFileName(FilesToCopy[0].Key)]);
    Logger.LogInfo('SyncTask', FirstFileMsg);
    if Assigned(FOnLog) then
      FOnLog(FirstFileMsg, 0);
  end;

  if FUseParallelCopy and (FilesToCopy.Count > 1) then
    ExecuteParallelCopy(FilesToCopy, Success, ErrMsg)
  else
    ExecuteSequentialCopy(FilesToCopy, Success, ErrMsg, AReportProgress);

  FilesToCopy.Clear;
end;

procedure TSyncTask.BatchSaveFileStates(PendingStateUpdates: TList<TFileState>);
begin
  if (PendingStateUpdates.Count = 0) or not Assigned(FDatabase) or (FTaskID <= 0) then Exit;
  
  try
    FDatabase.BatchUpdateFileStates(PendingStateUpdates.ToArray);
  except
    on E: Exception do
      Logger.LogWarning('SyncTask', 'Failed to batch update file states: ' + E.Message);
  end;
end;

procedure TSyncTask.DetectAndPropagateDeletes(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string);
var
  Scanner: TFileScanner;
  F, Rel, FromFile: string;
  LocalSuccess: Boolean;
  LocalErrMsg: string;
begin
  // 检测 ToPath 中存在但 FromPath 中不存在的文件（意味着已从 FromPath 删除）
  if not TDirectory.Exists(ToPath) then Exit;
  if not TDirectory.Exists(FromPath) then Exit;
  
  LocalSuccess := Success;
  LocalErrMsg := ErrMsg;
  
  Scanner := TFileScanner.Create(ToPath, 500);
  try
    Scanner.IgnorePatterns := FIgnoreMasks;
    
    Scanner.EnumerateFiles(
      procedure(const FilePath: string; var Continue: Boolean)
      begin
        F := FilePath;
        // 跳过回收站中的文件
        if TDelayedDeleteManager.IsInRecycleBin(F) then Exit;
        if ShouldIgnore(F) then Exit;
      
        // 计算相对路径
        Rel := F.Substring(Length(ToPath));
        if (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) then
          Rel := Rel.Substring(1);
        
        // 检查对应的源文件是否存在
        FromFile := TPath.Combine(FromPath, Rel);
        if not TFile.Exists(FromFile) then
        begin
          // 源文件不存在，将目标文件移动到回收站
          // 传递TaskID和数据库连接以记录到数据库
          try
            if not TDelayedDeleteManager.MoveToRecycle(F, ToPath, FTaskID, 
              FDatabase.Connection) then
            begin
              // 移动失败不中断整体同步
              Logger.LogWarning('SyncTask', 'Failed to move to recycle: ' + F);
            end;
          except
            on E: Exception do
            begin
              LocalSuccess := False;
              LocalErrMsg := 'Delete detection failed: ' + E.Message;
              Continue := False;
            end;
          end;
        end;
      end);
  finally
    Scanner.Free;
  end;
  
  Success := LocalSuccess;
  ErrMsg := LocalErrMsg;
end;

procedure TSyncTask.CleanupRecycleBins;
begin
  // 清理源目录和目标目录的过期回收站文件
  try
    if TDirectory.Exists(FSourcePath) then
      TDelayedDeleteManager.CleanupExpired(FSourcePath, FDatabase.Connection);
    if TDirectory.Exists(FTargetPath) then
      TDelayedDeleteManager.CleanupExpired(FTargetPath, FDatabase.Connection);
  except
    // 清理失败不影响同步
  end;
end;

procedure TSyncTask.RetryFailedFiles;
var
  RetryMgr: TFailedFileRetryManager;
  FailedFiles: TArray<TFailedFileRecord>;
  FailedFile: TFailedFileRecord;
  Success: Boolean;
  DroppedIgnoredCount: Integer;
  MissingSourceResolvedCount: Integer;
  DetailedRetryWarningCount: Integer;
  SuppressedRetryWarningCount: Integer;
const
  MAX_DETAILED_RETRY_WARNINGS = 5;
begin
  if not Assigned(FDatabase) then Exit;
  
  RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
  try
    FailedFiles := RetryMgr.GetPendingRetries(FTaskID);
    
    if Length(FailedFiles) = 0 then
    begin
      Logger.LogInfo('SyncTask', Format('No pending failed files to retry for task #%d', [FTaskID]));
      Exit;
    end;
    
    Logger.LogInfo('SyncTask', Format('Retrying %d failed files for task #%d', [Length(FailedFiles), FTaskID]));
    DroppedIgnoredCount := 0;
    MissingSourceResolvedCount := 0;
    DetailedRetryWarningCount := 0;
    SuppressedRetryWarningCount := 0;
    
    for FailedFile in FailedFiles do
    begin
      Success := False;

      if ShouldIgnore(FailedFile.SourcePath) or
         ShouldIgnore(FailedFile.TargetPath) or
         TFileScanner.IsReservedDevicePath(FailedFile.SourcePath) or
         TFileScanner.IsReservedDevicePath(FailedFile.TargetPath) then
      begin
        RetryMgr.MarkAsResolved(FailedFile.ID);
        Inc(DroppedIgnoredCount);
        Continue;
      end;
      
      try
        case FailedFile.Operation of
          ffoCopy, ffoSync:
          begin
            // 重试文件复制
            if TFile.Exists(FailedFile.SourcePath) then
            begin
              var Copier := TFileCopier.Create(TFileCopyOptions.Default);
              try
                var CopyRes := Copier.CopyFile(FailedFile.SourcePath, FailedFile.TargetPath);
                if CopyRes.Success then
                begin
                  Success := True;
                  Logger.LogInfo('SyncTask', Format('Successfully retried file copy: %s', [FailedFile.SourcePath]));
                end
                else
                begin
                  Success := False;
                  if CopyRes.IsPermanentFailure then
                  begin
                    Logger.LogWarning('SyncTask', Format('Retry encountered permanent failure for [%s]: %s (archiving)',
                      [FailedFile.SourcePath, CopyRes.ErrorMessage]));
                    RetryMgr.RecordOrRetryFailure(FTaskID, FailedFile.SourcePath, FailedFile.TargetPath, FailedFile.Operation, CopyRes.ErrorMessage, SYNC_RETRY_MAX_ATTEMPTS, True);
                  end;
                end;
              finally
                Copier.Free;
              end;
            end
            else
            begin
              // 源文件不存在，标记为已解决
              Success := True;
              Inc(MissingSourceResolvedCount);
            end;
          end;
        end;
        
        if Success then
          RetryMgr.MarkAsResolved(FailedFile.ID)
        else if not (FailedFile.IsPermanent or FailedFile.IsArchived) then
          RetryMgr.IncrementRetryCount(FailedFile.ID);
          
      except
        on E: Exception do
        begin
          if DetailedRetryWarningCount < MAX_DETAILED_RETRY_WARNINGS then
          begin
            Logger.LogWarning('SyncTask', Format('Retry failed for [%s]: %s',
              [FailedFile.SourcePath, E.Message]));
            Inc(DetailedRetryWarningCount);
          end
          else
            Inc(SuppressedRetryWarningCount);

          if IsPermanentCopyException(E) then
            RetryMgr.RecordOrRetryFailure(FTaskID, FailedFile.SourcePath, FailedFile.TargetPath, FailedFile.Operation, E.Message, SYNC_RETRY_MAX_ATTEMPTS, True)
          else
            RetryMgr.IncrementRetryCount(FailedFile.ID);
        end;
      end;
    end;

    if DroppedIgnoredCount > 0 then
      Logger.LogInfo('SyncTask', Format(
        'Resolved %d stale failed-file retries that now match ignore rules',
        [DroppedIgnoredCount]));
    if MissingSourceResolvedCount > 0 then
      Logger.LogInfo('SyncTask', Format(
        'Resolved %d failed-file retries because the source file no longer exists',
        [MissingSourceResolvedCount]));
    if SuppressedRetryWarningCount > 0 then
      Logger.LogWarning('SyncTask', Format(
        'Suppressed %d repetitive failed-file retry warnings for task #%d',
        [SuppressedRetryWarningCount, FTaskID]));
    
    // 清理已解决的记录与归档超期记录
    RetryMgr.CleanupResolved(7);
    RetryMgr.CleanupExceededRetries;
    RetryMgr.ArchiveExpiredRetries(24);
    
  finally
    RetryMgr.Free;
  end;
end;

procedure TSyncTask.Start;
begin
  if not FEnabled then Exit;
  if FMode = uSyncDatabase.smRealtime then
    StartRealtime
  else
    Execute;
end;

procedure TSyncTask.Stop;
begin
  if FMode = uSyncDatabase.smRealtime then
    StopRealtime;
end;

procedure TSyncTask.Pause;
begin
  if FMode = uSyncDatabase.smRealtime then
  begin
    // 暂停文件监控器（不销毁，保留实例以便恢复）
    if Assigned(FWatcher) and FWatcher.Active then
      FWatcher.Stop;
    if Assigned(FWatcher2) and FWatcher2.Active then
      FWatcher2.Stop;
    FStatus := uSyncDatabase.ssPaused;
    Logger.LogInfo('SyncTask', 'Task paused: ' + FName);
  end;
end;

procedure TSyncTask.Resume;
begin
  if (FMode = uSyncDatabase.smRealtime) and (FStatus = uSyncDatabase.ssPaused) then
  begin
    // 重新启动文件监控器
    if Assigned(FWatcher) and (FWatcher.Path <> '') then
      FWatcher.Start;
    if Assigned(FWatcher2) and (FWatcher2.Path <> '') then
      FWatcher2.Start;
    FStatus := uSyncDatabase.ssRunning;
    Logger.LogInfo('SyncTask', 'Task resumed: ' + FName);
  end;
end;

procedure TSyncTask.Save;
begin
  if Assigned(FDatabase) then
    SaveToDatabase;
end;

procedure TSyncTask.Load;
begin
  if Assigned(FDatabase) and (FTaskID > 0) then
    LoadFromDatabase;
end;

procedure TSyncTask.SaveToDatabase;
var
  DBTask: uSyncDatabase.TSyncTask;
  NewID: Integer;
begin
  if not Assigned(FDatabase) then 
  begin
    Logger.LogWarning('SyncTask', 'SaveToDatabase: Database not assigned');
    Exit;
  end;
  
  try
    Logger.LogDebug('SyncTask', 'SaveToDatabase: Preparing task data: ' + FName);
    
    DBTask.TaskID := FTaskID;
    DBTask.Name := FName;
    DBTask.SourcePath := FSourcePath;
    DBTask.TargetPath := FTargetPath;
    DBTask.SyncMode := FMode;
    DBTask.ConflictStrategy := FConflictStrategy;
    DBTask.SyncDirection := FSyncDirection;
    DBTask.IsEnabled := FEnabled;
    if FIgnoreRulesText <> '' then
      DBTask.FilterRules := FIgnoreRulesText
    else
      DBTask.FilterRules := FFilterRules;
    DBTask.PresetID := FPresetID;
    DBTask.UseHashComparison := FUseHashComparison;
    DBTask.HashOption := Integer(FHashOption);
    
    Logger.LogDebug('SyncTask', 'SaveToDatabase: Task data prepared, TaskID: ' + IntToStr(FTaskID));
    
    if FTaskID > 0 then
    begin
      Logger.LogDebug('SyncTask', 'SaveToDatabase: Updating task ' + IntToStr(FTaskID));
      if not FDatabase.UpdateSyncTask(DBTask) then
      begin
        Logger.LogError('SyncTask', 'SaveToDatabase: Update failed');
        Exit;
      end;
      Logger.LogDebug('SyncTask', 'SaveToDatabase: Task updated successfully');
    end
    else
    begin
      Logger.LogDebug('SyncTask', 'SaveToDatabase: Creating new task: ' + FName);
      NewID := FDatabase.CreateSyncTask(DBTask);
      Logger.LogDebug('SyncTask', 'SaveToDatabase: CreateSyncTask returned: ' + IntToStr(NewID));
      
      if NewID > 0 then
      begin
        FTaskID := NewID;
        Logger.LogDebug('SyncTask', 'SaveToDatabase: Task created with ID ' + IntToStr(NewID));
      end
      else
      begin
        Logger.LogError('SyncTask', 'SaveToDatabase: Failed to create task - returned -1');
      end;
    end;
  except
    on E: Exception do
    begin
      Logger.LogError('SyncTask', 'SaveToDatabase: Exception: ' + E.Message);
    end;
  end;
end;

procedure TSyncTask.LoadFromDatabase;
var
  DBTask: uSyncDatabase.TSyncTask;
begin
  if not Assigned(FDatabase) or (FTaskID <= 0) then Exit;
  
  DBTask := FDatabase.GetSyncTask(FTaskID);
  if DBTask.TaskID > 0 then
  begin
    FName := DBTask.Name;
    FSourcePath := DBTask.SourcePath;
    FTargetPath := DBTask.TargetPath;
    FMode := DBTask.SyncMode;
    FConflictStrategy := DBTask.ConflictStrategy;
    FSyncDirection := DBTask.SyncDirection;
    FEnabled := DBTask.IsEnabled;
    FFilterRules := DBTask.FilterRules;
    FIgnoreRulesText := FFilterRules;
    FUseDefaultExcludes := DBTask.UseDefaultExcludes;
    FPresetID := DBTask.PresetID;
    FUseHashComparison := DBTask.UseHashComparison;
    FHashOption := THashOption(DBTask.HashOption);
  end;
end;

procedure TSyncTask.HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
begin
  HandleFsChangesInternal(Changes);
end;

procedure TSyncTask.HandleWatcherStateMessage(Sender: TObject; const AMessage: string);
begin
  if Trim(AMessage) = '' then
    Exit;

  Logger.LogWarning('SyncTask', Format('[%s] %s', [FName, AMessage]));
  if Assigned(FOnLog) then
    FOnLog(AMessage, 1);
end;

function CompactFileChanges(const Changes: TArray<TFileChange>): TArray<TFileChange>;
var
  Order: TList<string>;
  Latest: TDictionary<string, TFileChange>;
  Change: TFileChange;
  Existing: TFileChange;
  Key: string;
  ResultList: TList<TFileChange>;
begin
  Order := TList<string>.Create;
  Latest := TDictionary<string, TFileChange>.Create;
  ResultList := TList<TFileChange>.Create;
  try
    for Change in Changes do
    begin
      Key := Trim(Change.Path).ToLower;
      if Key = '' then
        Continue;

      if not Latest.TryGetValue(Key, Existing) then
      begin
        Latest.Add(Key, Change);
        Order.Add(Key);
        Continue;
      end;

      case Change.Action of
        faAdded:
          begin
            if Existing.Action = faDeleted then
              Existing.Action := faModified
            else if Existing.Action <> faAdded then
              Existing.Action := faAdded;
          end;
        faModified:
          begin
            if Existing.Action = faAdded then
            begin
              // Keep "added" to describe a newly created file more accurately.
            end
            else
              Existing.Action := faModified;
          end;
        faDeleted:
          begin
            if Existing.Action = faAdded then
            begin
              Existing.Path := '';
              Existing.Action := faModified;
            end
            else
              Existing.Action := faDeleted;
          end;
        faRenamed:
          Existing.Action := faModified;
      end;

      if Existing.Path <> '' then
        Existing.Path := Change.Path;
      Latest.AddOrSetValue(Key, Existing);
    end;

    for Key in Order do
      if Latest.TryGetValue(Key, Change) and (Trim(Change.Path) <> '') then
        ResultList.Add(Change);

    Result := ResultList.ToArray;
  finally
    ResultList.Free;
    Latest.Free;
    Order.Free;
  end;
end;

procedure TSyncTask.HandleFsChangesInternal(const Changes: TArray<TFileChange>);
begin
  // 标记有新变更，交给防抖线程合并处理
  FDebounceLock.Enter;
  try
    // 缓存变化集
    for var C in Changes do
      FChangeBuffer.Add(C);
    FPendingChange := True;

    // 若上一轮防抖线程已结束（FreeOnTerminate=False），这里释放线程对象，避免资源累积
    if Assigned(FDebounceThread) and Assigned(FDebounceFinished) and (FDebounceFinished.WaitFor(0) = wrSignaled) then
    begin
      try
        FDebounceThread.Free;
      except
      end;
      FDebounceThread := nil;
    end;

    if not Assigned(FDebounceThread) then
    begin
      FDebounceStopping := False;
      if Assigned(FDebounceFinished) then
        FDebounceFinished.ResetEvent;
      if Assigned(FDebounceStopEvent) then
        FDebounceStopEvent.ResetEvent;

      FDebounceThread := TThread.CreateAnonymousThread(
        procedure
        var
          LocalPending: Boolean;
          LocalStopping: Boolean;
          AccumulatedChanges: TList<TFileChange>;
          FinalChanges: TArray<TFileChange>;
        begin
          AccumulatedChanges := TList<TFileChange>.Create;
          try
            while True do
            begin
              // 等待一段时间，若期间无新变更，则触发一次完整同步；StopRealtime 可通过事件立即打断
              if Assigned(FDebounceStopEvent) and (FDebounceStopEvent.WaitFor(FDebounceIntervalMs) = wrSignaled) then
                Break;

              FDebounceLock.Enter;
              try
                LocalStopping := FDebounceStopping;
                LocalPending := FPendingChange;
                FPendingChange := False;
                // 累加缓冲区中的变更到累积列表（而非覆盖）
                if FChangeBuffer.Count > 0 then
                begin
                  for var I := 0 to FChangeBuffer.Count - 1 do
                    AccumulatedChanges.Add(FChangeBuffer[I]);
                  FChangeBuffer.Clear;
                end;
              finally
                FDebounceLock.Leave;
              end;

              // 收到停止信号时立即退出，不执行同步
              if LocalStopping then
                Break;

              if not LocalPending then
              begin
                // 没有新增事件，应用累积的所有变更并退出线程
                if AccumulatedChanges.Count > 0 then
                begin
                  FinalChanges := CompactFileChanges(AccumulatedChanges.ToArray);
                  ExecuteIncremental(FinalChanges);
                end
                else
                  Execute; // 容错：极少数情况下无变化集则执行一次
                Break;
              end;
            end;
          finally
            AccumulatedChanges.Free;
          end;

          if Assigned(FDebounceFinished) then
            FDebounceFinished.SetEvent;
        end);
      FDebounceThread.FreeOnTerminate := False; // 由 StopRealtime / 下一次触发释放
      FDebounceThread.Start;
    end;
  finally
    FDebounceLock.Leave;
  end;
end;

procedure TSyncTask.StartRealtime;
var
  WatchPath1, WatchPath2: string;
begin
  if Assigned(FWatcher) and FWatcher.Active then Exit;
  ParseIgnoreRules;
  
  // 根据同步方向确定要监控的目录
  case FSyncDirection of
    uSyncDatabase.sdSourceToTarget:
      begin
        WatchPath1 := FSourcePath;
        WatchPath2 := '';
      end;
    uSyncDatabase.sdTargetToSource:
      begin
        WatchPath1 := FTargetPath;
        WatchPath2 := '';
      end;
    uSyncDatabase.sdBidirectional:
      begin
        WatchPath1 := FSourcePath;
        WatchPath2 := FTargetPath;
      end;
  else
    WatchPath1 := FSourcePath;
    WatchPath2 := '';
  end;
  
  // 监控第一个目录
  if (WatchPath1 <> '') and TDirectory.Exists(WatchPath1) then
  begin
    if not Assigned(FWatcher) then
      FWatcher := TFileSystemWatcher.Create(nil);
    FWatcher.Path := WatchPath1;
    FWatcher.Recursive := FRealtimeRecursive;
    FWatcher.IntervalMs := FRealtimeIntervalMs;
    FWatcher.Mode := FWatchMode;
    FWatcher.IgnorePatterns := System.Copy(FIgnoreMasks, 0, Length(FIgnoreMasks));
    FWatcher.OnChangeEvent := HandleFsChangesEvent;
    FWatcher.OnStateMessageEvent := HandleWatcherStateMessage;
    FWatcher.Start;
  end;
  
  // 双向同步时监控第二个目录
  if (WatchPath2 <> '') and TDirectory.Exists(WatchPath2) then
  begin
    if not Assigned(FWatcher2) then
      FWatcher2 := TFileSystemWatcher.Create(nil);
    FWatcher2.Path := WatchPath2;
    FWatcher2.Recursive := FRealtimeRecursive;
    FWatcher2.IntervalMs := FRealtimeIntervalMs;
    FWatcher2.Mode := FWatchMode;
    FWatcher2.IgnorePatterns := System.Copy(FIgnoreMasks, 0, Length(FIgnoreMasks));
    FWatcher2.OnChangeEvent := HandleFsChangesEvent;
    FWatcher2.OnStateMessageEvent := HandleWatcherStateMessage;
    FWatcher2.Start;
  end;
  
  FStatus := uSyncDatabase.ssRunning;
end;

{ 停止实时同步。返回 True 表示防抖线程已 join 且线程对象已释放，
  调用方可以安全释放引擎；返回 False 表示线程仍在运行，调用方必须继续
  持有引擎引用（见 TTaskManager.StopLocalTask 的回收集合）。 }
function TSyncTask.StopRealtime: Boolean;
const
  MAX_WAIT_MS = 5000;
var
  ThreadRef: TThread;
begin
  // 停止第一个监控器
  if Assigned(FWatcher) and FWatcher.Active then
    FWatcher.Stop;
  // 停止第二个监控器（双向同步时使用）
  if Assigned(FWatcher2) and FWatcher2.Active then
    FWatcher2.Stop;

  FStatus := uSyncDatabase.ssIdle;

  // 通知防抖线程停止
  FDebounceLock.Enter;
  try
    FDebounceStopping := True;
    FPendingChange := False;
    FChangeBuffer.Clear;
    if Assigned(FDebounceStopEvent) then
      FDebounceStopEvent.SetEvent;
    ThreadRef := FDebounceThread;
  finally
    FDebounceLock.Leave;
  end;

  // 等待防抖线程退出（有界：增量拷贝已响应取消，正常应在数百毫秒内返回；
  // 超时说明线程卡在单个大文件 IO 上，此时绝不 WaitFor/Free——悬挂线程会让
  // Agent 的单线程 IPC 服务假死，并把 Destroy 拖成无界等待）
  if Assigned(ThreadRef) then
  begin
    if not WaitForDebounceExit(MAX_WAIT_MS) then
    begin
      // 注意：防抖线程 FreeOnTerminate=False 且不会自释放，超时后 FDebounceThread
      // 仍指向它。此时引擎既不能 Free（线程还在跑），也不能丢引用（否则没人再等它）。
      // 调用方必须把引擎继续留在可追踪集合里，由后续轮次回收。
      Logger.LogWarning('SyncTask', Format(
        'Debounce thread did not exit within %d ms; engine must stay referenced until it exits',
        [MAX_WAIT_MS]));
      Exit(False);
    end;

    Logger.LogDebug('SyncTask', 'Debounce thread exited');

    FDebounceLock.Enter;
    try
      if FDebounceThread = ThreadRef then
        FDebounceThread := nil;
    finally
      FDebounceLock.Leave;
    end;

    try
      ThreadRef.Free;
    except
    end;
  end;

  if Assigned(FDebounceFinished) then
    FDebounceFinished.SetEvent;
  Result := True;
end;

procedure TSyncTask.ExecuteIncremental(const Changes: TArray<TFileChange>);
const
  MAX_INCREMENTAL_LOG_SAMPLES = 3;
var
  PathLower, WatchRootLower, Rel, SrcPath, DstPath, Dir: string;
  C: TFileChange;
  WatchPath, SyncToPath: string;
  SourcePathLower, TargetPathLower: string;
  SrcSize: Int64;
  SrcTime, DstTime: TDateTime;
  NeedCopy: Boolean;
  IsFromSource: Boolean;
  AddedCount: Integer;
  ModifiedCount: Integer;
  DeletedCount: Integer;
  FailedCount: Integer;
  CopyError: string;
  FailureMessage: string;
  SampleItems: TStringList;
  SummaryMessage: string;

  procedure AddSample(const AItem: string);
  begin
    if (AItem <> '') and (SampleItems.Count < MAX_INCREMENTAL_LOG_SAMPLES) then
      SampleItems.Add(AItem);
  end;

  function JoinSamples: string;
  var
    I: Integer;
  begin
    Result := '';
    for I := 0 to SampleItems.Count - 1 do
    begin
      if Result <> '' then
        Result := Result + ', ';
      Result := Result + SampleItems[I];
    end;
  end;
begin
  if (FSourcePath = '') or (FTargetPath = '') then Exit;
  ParseIgnoreRules;
  AddedCount := 0;
  ModifiedCount := 0;
  DeletedCount := 0;
  FailedCount := 0;
  FailureMessage := '';
  SampleItems := TStringList.Create;
  try
  
    // 缓存 ToLower 结果，避免循环内重复计算
    SourcePathLower := FSourcePath.ToLower;
    TargetPathLower := FTargetPath.ToLower;
  
    // 根据同步方向确定监控路径和同步目标路径
    case FSyncDirection of
      uSyncDatabase.sdSourceToTarget:
        begin
          WatchPath := FSourcePath;
          SyncToPath := FTargetPath;
          WatchRootLower := SourcePathLower;
        end;
      uSyncDatabase.sdTargetToSource:
        begin
          WatchPath := FTargetPath;
          SyncToPath := FSourcePath;
          WatchRootLower := TargetPathLower;
        end;
      uSyncDatabase.sdBidirectional:
        begin
          WatchPath := '';
          SyncToPath := '';
          WatchRootLower := '';
        end;
    else
      WatchPath := FSourcePath;
      SyncToPath := FTargetPath;
      WatchRootLower := SourcePathLower;
    end;
  
    for C in Changes do
    begin
      // 停止/删除任务后立即放弃剩余变更：否则防抖线程要把整批文件拷完才退出，
      // StopRealtime 的有界等待必然超时，Agent 的单线程 IPC 服务也会被拖死
      if IsCancelled then
        Break;

      // 跳过回收站中的文件
      if TDelayedDeleteManager.IsInRecycleBin(C.Path) then
        Continue;
      
      PathLower := C.Path.ToLower;
    
      // 双向同步：动态判断变化来自哪个目录（使用缓存的 ToLower 值）
      if FSyncDirection = uSyncDatabase.sdBidirectional then
      begin
        if PathLower.StartsWith(SourcePathLower) then
        begin
          WatchPath := FSourcePath;
          SyncToPath := FTargetPath;
          WatchRootLower := SourcePathLower;
        end
        else if PathLower.StartsWith(TargetPathLower) then
        begin
          WatchPath := FTargetPath;
          SyncToPath := FSourcePath;
          WatchRootLower := TargetPathLower;
        end
        else
          Continue;
      end;
    
      // 计算相对路径（保留原始大小写）
      if PathLower.StartsWith(WatchRootLower) then
      begin
        // 使用原始路径计算相对路径，保留文件名大小写
        Rel := Copy(C.Path, Length(WatchPath) + 1, MaxInt);
        while (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) do
          Rel := Copy(Rel, 2, MaxInt);
      
        SrcPath := C.Path;
        DstPath := TPath.Combine(SyncToPath, Rel);
      
        if (C.Action <> faDeleted) and ShouldIgnore(SrcPath) then
          Continue;
         
        case C.Action of
          faAdded, faModified:
          begin
            Dir := TPath.GetDirectoryName(DstPath);
            if (Dir <> '') and (not TDirectory.Exists(Dir)) then
              TDirectory.CreateDirectory(Dir);
            if TFile.Exists(SrcPath) then
            begin
              try
                SrcSize := TFile.GetSize(SrcPath);
                SrcTime := TFile.GetLastWriteTime(SrcPath);
                IsFromSource := SameText(WatchPath, FSourcePath);
                NeedCopy := DetermineNeedCopy(SrcPath, DstPath, SrcSize, SrcTime,
                  IsFromSource, DstTime);
              except
                NeedCopy := True;
              end;

              if not NeedCopy then
                Continue;

              // 双向同步时防止循环：如果目标文件存在且大小和时间戳完全相同则跳过
              if (FSyncDirection = uSyncDatabase.sdBidirectional) and TFile.Exists(DstPath) then
              begin
                try
                  if (TFile.GetSize(SrcPath) = TFile.GetSize(DstPath)) and
                     (Abs(TFile.GetLastWriteTime(SrcPath) - TFile.GetLastWriteTime(DstPath)) < (1 / 86400)) then
                    Continue;  // 文件相同，跳过以防止循环同步
                except
                end;
              end;
              if SafeCopyWithRetry(SrcPath, DstPath, CopyError) then
              begin
                if C.Action = faAdded then
                begin
                  Inc(AddedCount);
                  AddSample(TrFmt('SyncEngine.IncrementalSampleAddedFmt',
                    '新增 %s', [Rel]));
                end
                else
                begin
                  Inc(ModifiedCount);
                  AddSample(TrFmt('SyncEngine.IncrementalSampleModifiedFmt',
                    '修改 %s', [Rel]));
                end;
              end
              else
              begin
                // 取消时拷贝器已中止并清理半成品：直接退出，不计失败、不报错
                if IsCancelled then
                  Break;

                Inc(FailedCount);
                if FailureMessage = '' then
                  FailureMessage := CopyError;
              end;
            end;
          end;
          faDeleted:
          begin
            try
              // 删除时移动到回收站而不是直接删除
              if TFile.Exists(DstPath) then
              begin
                TDelayedDeleteManager.MoveToRecycle(DstPath, SyncToPath, FTaskID, FDatabase.Connection);
                Inc(DeletedCount);
                AddSample(TrFmt('SyncEngine.IncrementalSampleDeletedFmt',
                  '删除 %s', [Rel]));
              end;
            except
              on E: Exception do
              begin
                Inc(FailedCount);
                if FailureMessage = '' then
                  FailureMessage := TrFmt('SyncEngine.RealtimeFileDeleteFailedFmt',
                    '删除失败 [%s]: %s', [Rel, E.Message]);
              end;
            end;
          end;
        else
          // faRenamed 已由新增/删除体现
        end;
      end;
    end;

    if Assigned(FOnComplete) and
       ((FailedCount > 0) or (AddedCount > 0) or (ModifiedCount > 0) or (DeletedCount > 0)) then
    begin
      if FailedCount > 0 then
        SummaryMessage := TrFmt('SyncEngine.IncrementalSummaryFailedFmt',
          '增量同步失败: 新增 %d, 修改 %d, 删除 %d, 失败 %d; %s',
          [AddedCount, ModifiedCount, DeletedCount, FailedCount, FailureMessage])
      else if SampleItems.Count > 0 then
        SummaryMessage := TrFmt('SyncEngine.IncrementalSummaryWithSamplesFmt',
          '增量同步: 新增 %d, 修改 %d, 删除 %d; 示例: %s',
          [AddedCount, ModifiedCount, DeletedCount, JoinSamples])
      else
        SummaryMessage := TrFmt('SyncEngine.IncrementalSummaryFmt',
          '增量同步: 新增 %d, 修改 %d, 删除 %d',
          [AddedCount, ModifiedCount, DeletedCount]);

      FOnComplete(FailedCount = 0, SummaryMessage);
    end;
  finally
    SampleItems.Free;
  end;
end;

function TSyncTask.ShouldIgnore(const APath: string): Boolean;
var
  R: TRegEx;
  Sz: Int64;
  MT: TDateTime;
begin
  Result := False;
  
  // 始终忽略回收站中的文件
  if TDelayedDeleteManager.IsInRecycleBin(APath) then
    Exit(True);
    
  // Check wildcard masks
  if TFileScanner.PathMatchesIgnorePatterns(APath, FIgnoreMasks) then
    Exit(True);
  // Check regex rules (prefix re: parsed as TRegEx)
  if Assigned(FIgnoreRegexList) and (FIgnoreRegexList.Count > 0) then
  begin
    for R in FIgnoreRegexList do
    begin
      if R.IsMatch(APath) or R.IsMatch(ExtractFileName(APath)) then
        Exit(True);
    end;
  end;
  // Advanced size/time filters (exclude files not meeting constraints)
  if TFile.Exists(APath) then
  begin
    if FHasSizeMin or FHasSizeMax then
    begin
      try
        Sz := TFile.GetSize(APath);
        if FHasSizeMin and (Sz < FSizeMinBytes) then Exit(True);
        if FHasSizeMax and (Sz > FSizeMaxBytes) then Exit(True);
      except
      end;
    end;
    if FHasTimeAfter or FHasTimeBefore then
    begin
      try
        MT := TFile.GetLastWriteTime(APath);
        if FHasTimeAfter and (MT < FTimeAfter) then Exit(True);
        if FHasTimeBefore and (MT > FTimeBefore) then Exit(True);
      except
      end;
    end;
  end;
end;

function TSyncTask.BuildAutomaticIgnorePatterns: TArray<string>;
var
  Paths: TList<string>;
  DataPath: string;
  procedure AddPath(const APath: string);
  var
    NormalizedPath: string;
  begin
    NormalizedPath := Trim(APath);
    if NormalizedPath = '' then
      Exit;
    try
      NormalizedPath := ExcludeTrailingPathDelimiter(TPath.GetFullPath(NormalizedPath));
    except
      Exit;
    end;
    if Paths.IndexOf(NormalizedPath) < 0 then
      Paths.Add(NormalizedPath);
  end;
begin
  Paths := TList<string>.Create;
  try
    if TryGetDeepBaseDataPath(DataPath, False) then
    begin
      AddPath(DataPath);
      AddPath(TPath.Combine(DataPath, 'syncthing-config'));
      AddPath(TPath.Combine(DataPath, 'logs'));
    end;
    Result := Paths.ToArray;
  finally
    Paths.Free;
  end;
end;

function GetGlobalExcludeRules: string;
begin
  try
    Result := GetConfig('Sync.GlobalExcludeRules', '');
  except
    Result := '';
  end;
end;

procedure TSyncTask.ParseIgnoreRules;
var
  Parts: TArray<string>;
  S: string;
  L: TList<string>;
  Pattern: string;
  GlobalRules: string;
  AutomaticPatterns: TArray<string>;
  function ContainsPattern(const APattern: string): Boolean;
  var
    PatternIndex: Integer;
  begin
    for PatternIndex := 0 to L.Count - 1 do
      if SameText(L[PatternIndex], APattern) then
        Exit(True);
    Result := False;
  end;
  function ParseSizeToBytes(const Txt: string; out Value: Int64): Boolean;
  var
    N: Double;
    U: string;
    Dig: string;
  begin
    Result := False;
    Dig := '';
    U := '';
    for var C in Txt do
    begin
      if CharInSet(C, ['0'..'9','.']) then
        Dig := Dig + C
      else if not (C = ' ') then
        U := U + C;
    end;
    if Dig = '' then Exit(False);
    N := StrToFloatDef(Dig, -1);
    if N < 0 then Exit(False);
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
    // try ISO format first
    Result := TryISO8601ToDate(Txt, D) or TryStrToDate(Txt, D);
  end;
begin
  // 合并任务级别和全局级别的排除规则
  S := FIgnoreRulesText;
  if S = '' then
    S := FFilterRules;
  GlobalRules := GetGlobalExcludeRules;
  if GlobalRules <> '' then
  begin
    if S <> '' then
      S := S + #10 + GlobalRules
    else
      S := GlobalRules;
  end;
  Parts := S.Split([',',';',#10,#13], TStringSplitOptions.ExcludeEmpty);
  L := TList<string>.Create;
  try
    if Assigned(FIgnoreRegexList) then
      FIgnoreRegexList.Clear;
    // reset advanced filters
    FHasSizeMin := False;
    FHasSizeMax := False;
    FSizeMinBytes := 0;
    FSizeMaxBytes := 0;
    FHasTimeAfter := False;
    FHasTimeBefore := False;
    FTimeAfter := 0;
    FTimeBefore := 0;
    for S in Parts do
    begin
      var Trimmed := Trim(S);
      if Trimmed = '' then
        Continue;
      // advanced: size and time filters
      if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size>') then
      begin
        var ValTxt := Trim(Copy(Trimmed, 6, MaxInt));
        var Bytes: Int64;
        if ParseSizeToBytes(ValTxt, Bytes) then
        begin
          FHasSizeMin := True;
          FSizeMinBytes := Bytes;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size<') then
      begin
        var ValTxt := Trim(Copy(Trimmed, 6, MaxInt));
        var Bytes: Int64;
        if ParseSizeToBytes(ValTxt, Bytes) then
        begin
          FHasSizeMax := True;
          FSizeMaxBytes := Bytes;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime>') then
      begin
        var ValTxt := Trim(Copy(Trimmed, 7, MaxInt));
        var D: TDateTime;
        if TryParseDate(ValTxt, D) then
        begin
          FHasTimeAfter := True;
          FTimeAfter := D;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime<') then
      begin
        var ValTxt := Trim(Copy(Trimmed, 7, MaxInt));
        var D: TDateTime;
        if TryParseDate(ValTxt, D) then
        begin
          FHasTimeBefore := True;
          FTimeBefore := D;
          Continue;
        end;
      end;
      // regex rule with prefix re:
      if (Length(Trimmed) >= 3) and SameText(Copy(Trimmed, 1, 3), 're:') then
      begin
        Pattern := Trim(Copy(Trimmed, 4, MaxInt));
        if Pattern <> '' then
        begin
          try
            FIgnoreRegexList.Add(TRegEx.Create(Pattern, [roIgnoreCase]));
          except
            // ignore invalid regex and treat as mask fallback
            L.Add(Trimmed);
          end;
        end;
      end
      else
      begin
        L.Add(Trimmed);
      end;
    end;
    if FUseDefaultExcludes then
    begin
      var DefaultPatterns := uScanPolicy.GetDefaultExcludePatterns;
      for Pattern in DefaultPatterns do
        if (Trim(Pattern) <> '') and (not ContainsPattern(Pattern)) then
          L.Add(Pattern);
    end;
    AutomaticPatterns := BuildAutomaticIgnorePatterns;
    for Pattern in AutomaticPatterns do
      if (Trim(Pattern) <> '') and (not ContainsPattern(Pattern)) then
        L.Add(Pattern);
    FIgnoreMasks := L.ToArray;
  finally
    L.Free;
  end;
end;

{ TSyncEngine }

constructor TSyncEngine.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTasks := TObjectList<TSyncTask>.Create(True);
end;

constructor TSyncEngine.CreateWithDatabase(AOwner: TComponent; ADatabase: TSyncDatabase);
begin
  Create(AOwner);
  FDatabase := ADatabase;
end;

destructor TSyncEngine.Destroy;
begin
  FTasks.Free;
  inherited Destroy;
end;

function TSyncEngine.AddTask(ATask: TSyncTask): Integer;
begin
  Result := FTasks.Add(ATask);
end;

procedure TSyncEngine.RemoveTask(ATask: TSyncTask);
begin
  FTasks.Remove(ATask);
end;

function TSyncEngine.GetTaskCount: Integer;
begin
  Result := FTasks.Count;
end;

procedure TSyncEngine.EnsurePresets;
begin
  // 移除mock数据，仅从数据库加载任务
  // 这个方法现在为空，所有任务都通过数据库持久化
end;

procedure TSyncEngine.LoadTasksFromDatabase;
var
  DBTasks: TArray<uSyncDatabase.TSyncTask>;
  DBTask: uSyncDatabase.TSyncTask;
  Task: TSyncTask;
begin
  if not Assigned(FDatabase) then 
  begin
    Logger.LogWarning('SyncEngine', 'LoadTasksFromDatabase: Database not assigned');
    Exit;
  end;
  
  Logger.LogDebug('SyncEngine', 'LoadTasksFromDatabase: Clearing existing tasks');
  FTasks.Clear;
  
  Logger.LogDebug('SyncEngine', 'LoadTasksFromDatabase: Loading from database');
  DBTasks := FDatabase.GetAllSyncTasks;
  
  Logger.LogDebug('SyncEngine', 'LoadTasksFromDatabase: Found ' + IntToStr(Length(DBTasks)) + ' tasks in database');
  
  for DBTask in DBTasks do
  begin
    Task := TSyncTask.CreateWithDatabase(FDatabase);
    Task.FTaskID := DBTask.TaskID;
    Task.LoadFromDatabase;
    FTasks.Add(Task);
    Logger.LogDebug('SyncEngine', 'LoadTasksFromDatabase: Loaded task ' + IntToStr(DBTask.TaskID) + ': ' + Task.Name);
  end;
  
  Logger.LogDebug('SyncEngine', 'LoadTasksFromDatabase: Total loaded tasks: ' + IntToStr(FTasks.Count));
end;

procedure TSyncEngine.SaveTasksToDatabase;
var
  Task: TSyncTask;
begin
  if not Assigned(FDatabase) then Exit;
  
  for Task in FTasks do
  begin
    Task.Save;
  end;
end;

procedure TSyncEngine.StartAllSyncTasks;
var
  Task: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  
  for Task in FTasks do
  begin
    if Task.Enabled then
      Task.Start;
  end;
end;

procedure TSyncEngine.StartRealtimeTasks;

  procedure StartTaskInThread(ATask: TSyncTask; ATaskID: Integer; ATasks: TObjectList<TSyncTask>);
  begin
    TThread.CreateAnonymousThread(
      procedure
      begin
        try
          ATask.Execute;
        except
        end;
        TThread.Synchronize(nil,
          procedure
          var
            FoundTask: TSyncTask;
            Idx: Integer;
          begin
            FoundTask := nil;
            for Idx := 0 to ATasks.Count - 1 do
              if ATasks[Idx].TaskID = ATaskID then
              begin
                FoundTask := ATasks[Idx];
                Break;
              end;
            if Assigned(FoundTask) then
              FoundTask.Start;
          end);
      end).Start;
  end;

var
  Task: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled and (Task.Mode = uSyncDatabase.smRealtime) then
      StartTaskInThread(Task, Task.TaskID, FTasks);
  end;
end;

procedure TSyncEngine.RunInitialSyncForEnabledTasks;

  procedure RunTaskInThread(ATask: TSyncTask);
  begin
    TThread.CreateAnonymousThread(
      procedure
      begin
        try
          ATask.Execute;
        except
        end;
      end).Start;
  end;

var
  Task: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled and (Task.Mode = uSyncDatabase.smManual) then
      RunTaskInThread(Task);
  end;
end;

procedure TSyncEngine.RunPeriodicFullRescan;

  procedure RunTaskInThread(ATask: TSyncTask);
  begin
    TThread.CreateAnonymousThread(
      procedure
      begin
        try
          ATask.Execute;
        except
        end;
      end).Start;
  end;

var
  Task: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled then
      RunTaskInThread(Task);
  end;
end;

procedure TSyncEngine.PauseSync;
var
  Task: TSyncTask;
begin
  for Task in FTasks do
  begin
    if Task.Status = uSyncDatabase.ssRunning then
      Task.Pause;
  end;
end;

procedure TSyncEngine.ResumeSync;
var
  Task: TSyncTask;
begin
  for Task in FTasks do
  begin
    if Task.Status = uSyncDatabase.ssPaused then
      Task.Resume;
  end;
end;

function TSyncTask.CanOpenReadShared(const APath: string): Boolean;
var
  FS: TFileStream;
begin
  Result := False;
  try
    FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      Result := True;
    finally
      FS.Free;
    end;
  except
    Result := False;
  end;
end;

function TSyncTask.WaitUntilStable(const APath: string; QuietMs, TimeoutMs: Cardinal): Boolean;
var
  StartTick, StableStart: UInt64;
  LastSize, CurSize: Int64;
  LastTime, CurTime: TDateTime;
  NowTick: UInt64;
begin
  Result := False;
  if not TFile.Exists(APath) then Exit;
  StartTick := GetTickCount64;
  StableStart := 0;
  LastSize := -1;
  LastTime := 0;
  while (GetTickCount64 - StartTick) < TimeoutMs do
  begin
    // 停止/删除任务必须立即打断稳定性等待：这一段最长可占满 TimeoutMs，
    // 而 StopRealtime 只做有界等待，等不到就必然走到"泄漏引擎 + 删除假成功"
    if IsCancelled then
      Exit(False);

    if not TFile.Exists(APath) then Exit(False);
    try
      CurSize := TFile.GetSize(APath);
      CurTime := TFile.GetLastWriteTime(APath);
    except
      CurSize := -1;
      CurTime := 0;
    end;

    if (CurSize <> LastSize) or (CurTime <> LastTime) then
    begin
      LastSize := CurSize;
      LastTime := CurTime;
      StableStart := 0;
    end
    else
    begin
      if StableStart = 0 then
        StableStart := GetTickCount64
      else
      begin
        NowTick := GetTickCount64;
        if (NowTick - StableStart >= QuietMs) and CanOpenReadShared(APath) then
          Exit(True);
      end;
    end;
    TThread.Sleep(300);
  end;
end;

function TSyncTask.SafeCopyWithRetry(const Src, Dst: string; out AErrorMessage: string): Boolean;
var
  StableOK: Boolean;
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  CopyResult: TFileCopyResult;
  RetryMgr: TFailedFileRetryManager;
begin
  AErrorMessage := '';
  if IsCancelled then
    Exit(False);

  // 未稳定的文件不得复制：写端尚未关闭时读到的内容可能只是半个缓冲块，
  // 复制到目标后源端后续写入不会被识别为修改，误删风险由此产生。
  if FStableTimeoutMsOverride > 0 then
    StableOK := WaitUntilStable(Src, FStableQuietMsOverride, FStableTimeoutMsOverride)
  else
    StableOK := WaitUntilStable(Src, 2000, 30000);
  if not StableOK then
  begin
    if IsCancelled then
      Exit(False);
    AErrorMessage := TrFmt('SyncEngine.FileNotStableFmt',
      '文件在等待时间内未稳定，跳过本轮复制 [%s]', [ExtractFileName(Src)]);
    if Assigned(FDatabase) then
    begin
      RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
      try
        RetryMgr.RecordOrRetryFailure(FTaskID, Src, Dst, ffoCopy,
          AErrorMessage, SYNC_RETRY_MAX_ATTEMPTS, False);
      finally
        RetryMgr.Free;
      end;
    end;
    Exit(False);
  end;

  // 使用新的分块复制器
  Opts := TFileCopyOptions.Default;
  Opts.RetryCount := SYNC_RETRY_COUNT;
  Opts.RetryDelayMs := SYNC_RETRY_DELAY_MS;
  Opts.PreserveTimestamp := True;

  Copier := TFileCopier.Create(Opts);
  try
    // 取消已发生时不必再开拷贝：否则仍会写出并删除一个完整缓冲块
    if IsCancelled then
      Exit(False);

    // 单个大文件的拷贝可能持续数十秒，而 StopRealtime 只做有界等待。这里把任务的
    // 取消事件接到 copier 的取消标志上，让 CopyFileChunked/CopyWithRetry 在每个
    // 缓冲块、每次重试前中止；否则取消只能等整个文件拷完，停止/删除必然超时，
    // 引擎只能被泄漏、删除只能返回假成功，防抖线程还会在已释放的对象上继续跑
    Copier.OnProgress :=
      procedure(const ProgressSrc: string; BytesCopied, TotalBytes: Int64; var Cancel: Boolean)
      begin
        Cancel := IsCancelled;
        if Cancel then
          Copier.Cancel;
      end;

    // 进度回调只在写出第一个缓冲块之后才触发；进入拷贝前先同步一次取消状态，
    // 保证"拷贝刚开始就收到取消"时一个字节都不落盘
    if IsCancelled then
      Copier.Cancel;

    CopyResult := Copier.CopyFile(Src, Dst);
    Result := CopyResult.Success and not IsCancelled;

    // 取消不是拷贝失败：留空错误信息，避免把"用户停止"记成同步错误
    if not Result and (not IsCancelled) then
      AErrorMessage := TrFmt('SyncEngine.CopyFileFailedFmt',
        '文件拷贝失败 [%s]: %s', [ExtractFileName(Src), CopyResult.ErrorMessage]);
  finally
    Copier.Free;
  end;
end;

// Standalone handler for file system changes
procedure FileSystemChangeHandler(const Changes: TArray<TFileChange>; Task: TSyncTask);
begin
  if Assigned(Task) then
    Task.HandleFsChangesInternal(Changes);
end;

function TSyncTask.GetWatcherHealthText: string;
begin
  Result := '';
  if not Assigned(FWatcher) then
    Exit;

  if not FWatcher.Active then
    Result := 'inactive'
  else if (FWatcher.EffectiveMode = wmPolling) and (FWatchMode = wmNative) then
    Result := 'polling-fallback'
  else
    Result := 'monitoring';

  if FWatcher.LastError <> '' then
    Result := Result + ':' + Copy(FWatcher.LastError, 1, 80);
end;

function TSyncTask.GetWatcherLastEventAt: TDateTime;
begin
  if Assigned(FWatcher) then
    Result := FWatcher.LastEventAt
  else
    Result := 0;
end;

end.

