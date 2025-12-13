unit uSyncEngine;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.SyncObjs, System.Masks, System.RegularExpressions, System.DateUtils,
  System.Threading,
  Winapi.Windows, UniBase.Config, UniBase.i18n, uFileSystemWatcher, uSyncDatabase, uDelayedDelete,
  uPathSecurity, uLogger, uFileScanner, uNetworkRecovery, uFailedFileRetry,
  uFileHasher, uFileCopyUtils;

type
  TSyncProgress = record
    CurrentFile: string;
    Percent: Double;
    BytesTransferred: Int64;
    FilesProcessed: Integer;
  end;

  TSyncProgressEvent = procedure(const P: TSyncProgress) of object;
  TSyncCompleteEvent = procedure(Success: Boolean; const Msg: string) of object;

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
    FDebounceIntervalMs: Cardinal;
    FChangeBuffer: TList<TFileChange>;
    // Realtime params
    FRealtimeIntervalMs: Cardinal;
    FRealtimeRecursive: Boolean;
    FWatchMode: uFileSystemWatcher.TWatchMode;
    // Ignore rules (comma/semicolon separated masks)
    FIgnoreRulesText: string;
    FIgnoreMasks: TArray<string>;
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
    // Cancellation support
    FCancelEvent: TEvent;
    procedure HandleFsChangesInternal(const Changes: TArray<TFileChange>);
    procedure HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
    procedure StartRealtime;
    procedure StopRealtime;
    procedure ExecuteIncremental(const Changes: TArray<TFileChange>);
    function ShouldIgnore(const APath: string): Boolean;
    procedure ParseIgnoreRules;
    procedure SaveToDatabase;
    procedure LoadFromDatabase;
    procedure SyncOneDirection(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress; var FilesProcessed: Integer; TotalFiles: Integer);
    procedure DetectAndPropagateDeletes(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string);
    procedure CleanupRecycleBins;
    function WaitUntilStable(const APath: string; QuietMs, TimeoutMs: Cardinal): Boolean;
    function CanOpenReadShared(const APath: string): Boolean;
    function SafeCopyWithRetry(const Src, Dst: string): Boolean;
    procedure RetryFailedFiles;
    function IsCancelled: Boolean;
  public
    constructor Create; virtual;
    constructor CreateWithDatabase(ADatabase: TSyncDatabase); virtual;
    destructor Destroy; override;
    procedure Execute; virtual;
    procedure Start; virtual;
    procedure Stop; virtual;
    procedure Pause; virtual;
    procedure Resume; virtual;
    procedure Save;
    procedure Load;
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
    property UseHashComparison: Boolean read FUseHashComparison write FUseHashComparison;
    property HashOption: THashOption read FHashOption write FHashOption;
    property UseParallelCopy: Boolean read FUseParallelCopy write FUseParallelCopy;
    property ParallelCopyThreads: Integer read FParallelCopyThreads write FParallelCopyThreads;
    property CancelEvent: TEvent read FCancelEvent write FCancelEvent;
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
  FDebounceIntervalMs := 2000;
  FChangeBuffer := TList<TFileChange>.Create;
  FRealtimeIntervalMs := 500;
  FRealtimeRecursive := True;
  FWatchMode := uFileSystemWatcher.wmNative;
  FIgnoreRulesText := '';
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
end;

constructor TSyncTask.CreateWithDatabase(ADatabase: TSyncDatabase);
begin
  Create;
  FDatabase := ADatabase;
end;

destructor TSyncTask.Destroy;
begin
  try
    StopRealtime;
  except end;
  FreeAndNil(FWatcher);
  FreeAndNil(FWatcher2);
  FreeAndNil(FDebounceLock);
  FreeAndNil(FChangeBuffer);
  FreeAndNil(FIgnoreRegexList);
  inherited Destroy;
end;

function TSyncTask.IsCancelled: Boolean;
begin
  Result := Assigned(FCancelEvent) and (FCancelEvent.WaitFor(0) = wrSignaled);
end;

procedure TSyncTask.SyncOneDirection(const FromPath, ToPath: string; var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress; var FilesProcessed: Integer; TotalFiles: Integer);
var
  Scanner: TFileScanner;
  Src, Dst, Rel: string;
  Dir: string;
  SrcTime, DstTime: TDateTime;
  NeedCopy: Boolean;
  LocalSuccess: Boolean;
  LocalErrMsg: string;
  LocalFilesProcessed: Integer;
  LocalInfo: TSyncProgress;
  // 并行复制相关
  FilesToCopy: TList<TPair<string, string>>;
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  BatchResult: TBatchCopyResult;
  I: Integer;
  FailedResult: TFileCopyResult;
  IsFromSource: Boolean;
  Cancelled: Boolean;
begin
  if not TDirectory.Exists(FromPath) then Exit;
  if IsCancelled then Exit;
  
  LocalSuccess := Success;
  LocalErrMsg := ErrMsg;
  LocalFilesProcessed := FilesProcessed;
  LocalInfo := Info;
  
  FilesToCopy := TList<TPair<string, string>>.Create;
  try
    // 判断本次方向是否为 源->目标，用于冲突策略
    IsFromSource := SameText(FromPath, FSourcePath);
    Scanner := TFileScanner.Create(FromPath, 500);
    try
      Scanner.IgnorePatterns := FIgnoreMasks;
      
      // 阶段1：扫描并收集需要复制的文件
      Cancelled := False;
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        begin
          // 检查取消
          if IsCancelled then
          begin
            Continue := False;
            Cancelled := True;
            Exit;
          end;
          
          Src := FilePath;
          if ShouldIgnore(Src) then Exit;
      
          Rel := Src.Substring(Length(FromPath));
          if (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) then
            Rel := Rel.Substring(1);
          Dst := TPath.Combine(ToPath, Rel);
          Dir := TPath.GetDirectoryName(Dst);
          if (Dir <> '') and (not TDirectory.Exists(Dir)) then
            TDirectory.CreateDirectory(Dir);

          // 确定是否需要复制
          NeedCopy := False;
          try
            if not TFile.Exists(Dst) then
              NeedCopy := True  // 目标不存在，复制
            else
            begin
              // 首先检查文件大小
              if TFile.GetSize(Src) <> TFile.GetSize(Dst) then
              begin
                // 大小不同，需要复制
                SrcTime := TFile.GetLastWriteTime(Src);
                DstTime := TFile.GetLastWriteTime(Dst);
                NeedCopy := (SrcTime > DstTime);  // 新的覆盖旧的
                // 双向同步下按冲突策略强制方向（当文件确实不同）
                if FSyncDirection = uSyncDatabase.sdBidirectional then
                begin
                  case FConflictStrategy of
                    uSyncDatabase.csSourcePriority:
                      begin
                        // 源优先：仅在 源->目标 方向强制复制
                        if IsFromSource then
                          NeedCopy := True
                        else
                          NeedCopy := False;
                      end;
                    uSyncDatabase.csTargetPriority:
                      begin
                        // 目标优先：仅在 目标->源 方向强制复制
                        if not IsFromSource then
                          NeedCopy := True
                        else
                          NeedCopy := False;
                      end;
                    // csNewerPriority 维持默认按时间戳
                  end;
                end;
              end
              else
              begin
                // 大小相同，根据配置选择比较方式
                if FUseHashComparison then
                begin
                  // 使用哈希比较
                  if not TFileHasher.CompareFiles(Src, Dst, FHashOption) then
                  begin
                    // 哈希不同，需要复制
                    SrcTime := TFile.GetLastWriteTime(Src);
                    DstTime := TFile.GetLastWriteTime(Dst);
                    NeedCopy := (SrcTime > DstTime);  // 新的覆盖旧的
                    // 双向同步下按冲突策略强制方向
                    if FSyncDirection = uSyncDatabase.sdBidirectional then
                    begin
                      case FConflictStrategy of
                        uSyncDatabase.csSourcePriority:
                          begin
                            if IsFromSource then
                              NeedCopy := True
                            else
                              NeedCopy := False;
                          end;
                        uSyncDatabase.csTargetPriority:
                          begin
                            if not IsFromSource then
                              NeedCopy := True
                            else
                              NeedCopy := False;
                          end;
                        // csNewerPriority 维持默认按时间戳
                      end;
                    end;
                    Logger.LogDebug('SyncTask', Format('Hash differs [%s], src newer=%d', 
                      [ExtractFileName(Src), Ord(SrcTime > DstTime)]));
                  end;
                end
                else
                begin
                  // 使用时间戳比较
                  SrcTime := TFile.GetLastWriteTime(Src);
                  DstTime := TFile.GetLastWriteTime(Dst);
                  if SrcTime > DstTime then
                    NeedCopy := True;  // 源更新
                end;
              end;
            end;
            
            if NeedCopy then
              FilesToCopy.Add(TPair<string, string>.Create(Src, Dst));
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
          if Assigned(FOnProgress) then FOnProgress(LocalInfo);
        end);
    finally
      Scanner.Free;
    end;
    
    // 阶段2：执行文件复制
    if Cancelled or IsCancelled then
    begin
      Logger.LogInfo('SyncTask', T('SyncEngine.CopySkippedCancelled'));
    end
    else if FilesToCopy.Count > 0 then
    begin
      Logger.LogInfo('SyncTask', TFmt('SyncEngine.StartCopyFilesFmt', [Integer(FilesToCopy.Count)]));
      
      if FUseParallelCopy and (FilesToCopy.Count > 1) then
      begin
        // 并行复制
        Opts := TFileCopyOptions.Default;
        Opts.MaxParallel := FParallelCopyThreads;
        Opts.RetryCount := 3;
        Opts.RetryDelayMs := 5000;
        Opts.PreserveTimestamp := True;
        
        Copier := TFileCopier.Create(Opts);
        try
          BatchResult := Copier.CopyFiles(FilesToCopy.ToArray);
          
          if BatchResult.FailedCount > 0 then
          begin
            LocalSuccess := False;
            LocalErrMsg := TFmt('SyncEngine.CopyFailedCountFmt', [Integer(BatchResult.FailedCount)]);
            
            // 记录失败的文件
            for I := 0 to High(BatchResult.FailedFiles) do
            begin
              FailedResult := BatchResult.FailedFiles[I];
              Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
                [FailedResult.SourcePath, FailedResult.ErrorMessage]));
              
              // 记录到重试表
              if Assigned(FDatabase) then
              begin
                var RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
                try
                  RetryMgr.RecordFailure(FTaskID, FailedResult.SourcePath, 
                    FailedResult.DestPath, ffoCopy, FailedResult.ErrorMessage, 5);
                finally
                  RetryMgr.Free;
                end;
              end;
            end;
          end;
          
          Logger.LogInfo('SyncTask', TFmt('SyncEngine.CopyBatchCompletedFmt',
            [BatchResult.SuccessCount, BatchResult.FailedCount, BatchResult.ElapsedMs]));
        finally
          Copier.Free;
        end;
      end
      else
      begin
        // 顺序复制（单文件或禁用并行）
        for I := 0 to FilesToCopy.Count - 1 do
        begin
          // 检查取消
          if IsCancelled then
          begin
            Logger.LogInfo('SyncTask', T('SyncEngine.CopyStoppedCancelled'));
            Break;
          end;
          try
            Opts := TFileCopyOptions.Default;
            Opts.RetryCount := 3;
            Opts.RetryDelayMs := 5000;
            
            Copier := TFileCopier.Create(Opts);
            try
              var CopyResult := Copier.CopyFile(FilesToCopy[I].Key, FilesToCopy[I].Value);
              if not CopyResult.Success then
              begin
                LocalSuccess := False;
                LocalErrMsg := CopyResult.ErrorMessage;
                Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
                  [FilesToCopy[I].Key, CopyResult.ErrorMessage]));
                
                // 记录到重试表
                if Assigned(FDatabase) then
                begin
                  var RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
                  try
                    RetryMgr.RecordFailure(FTaskID, FilesToCopy[I].Key, 
                      FilesToCopy[I].Value, ffoCopy, CopyResult.ErrorMessage, 5);
                  finally
                    RetryMgr.Free;
                  end;
                end;
              end;
            finally
              Copier.Free;
            end;
          except
            on E: Exception do
            begin
              LocalSuccess := False;
              LocalErrMsg := E.Message;
              Logger.LogError('SyncTask', Format('File copy failed [%s]: %s', 
                [FilesToCopy[I].Key, E.Message]));
            end;
          end;
          
          // 更新进度
          LocalInfo.CurrentFile := FilesToCopy[I].Key;
          if Assigned(FOnProgress) then FOnProgress(LocalInfo);
        end;
      end;
    end;
  finally
    FilesToCopy.Free;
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
  FilesProcessed, TotalFiles: Integer;
  ValidationResult: TPathValidationResult;
begin
  Success := True;
  ErrMsg := '';
  FilesProcessed := 0;
  
  ValidationResult := TPathSecurity.ValidatePath(FSourcePath);
  if ValidationResult <> pvrValid then
  begin
    Success := False;
    ErrMsg := TFmt('SyncEngine.SourcePathSecurityCheckFailedFmt',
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
    ErrMsg := TFmt('SyncEngine.TargetPathSecurityCheckFailedFmt',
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
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FSourcePath).CheckAndWaitIfNeeded then
    begin
      Success := False;
      ErrMsg := TFmt('SyncEngine.SourceNetworkPathUnreachableFmt', [FSourcePath]);
      if Assigned(FOnComplete) then
        FOnComplete(False, ErrMsg);
      Logger.LogError('SyncTask', ErrMsg);
      Exit;
    end;
  end;
  
  if TNetworkRecoveryManager.Instance.IsNetworkPath(FTargetPath) then
  begin
    Logger.LogInfo('SyncTask', 'Checking network path availability: ' + FTargetPath);
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FTargetPath).CheckAndWaitIfNeeded then
    begin
      Success := False;
      ErrMsg := TFmt('SyncEngine.TargetNetworkPathUnreachableFmt', [FTargetPath]);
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
          ErrMsg := TFmt('SyncEngine.CreateSourcePathFailedFmt', [FSourcePath, E.Message]);
        end;
      end;
    end
    else
    begin
      Success := False;
      ErrMsg := TFmt('SyncEngine.SourcePathNotFoundFmt', [FSourcePath]);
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
        ErrMsg := TFmt('SyncEngine.CreateTargetPathFailedFmt', [FTargetPath, E.Message]);
      end;
    end;
  end;

  if not Success then
  begin
    if Assigned(FOnComplete) then
      FOnComplete(False, TFmt('SyncEngine.TaskSyncFailedFmt', [FName, ErrMsg]));
    Exit;
  end;

  FStatus := uSyncDatabase.ssRunning;
  ParseIgnoreRules;
  FillChar(Info, SizeOf(Info), 0);
  
  // 使用迭代式扫描，不预先计算总文件数（节省内存）
  TotalFiles := 0;
  Logger.LogInfo('SyncTask', TFmt('SyncEngine.StartingTaskFmt', [FName]));
  
  // 根据同步方向执行同步
  case FSyncDirection of
    uSyncDatabase.sdSourceToTarget:
      begin
        SyncOneDirection(FSourcePath, FTargetPath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
        // 检测删除：源中删除的文件应该从目标中移除
        DetectAndPropagateDeletes(FSourcePath, FTargetPath, Success, ErrMsg);
      end;
      
    uSyncDatabase.sdTargetToSource:
      begin
        SyncOneDirection(FTargetPath, FSourcePath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
        // 检测删除：目标中删除的文件应该从源中移除
        DetectAndPropagateDeletes(FTargetPath, FSourcePath, Success, ErrMsg);
      end;
      
    uSyncDatabase.sdBidirectional:
      begin
        // 先同步源到目标
        SyncOneDirection(FSourcePath, FTargetPath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
        // 再同步目标到源
        SyncOneDirection(FTargetPath, FSourcePath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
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

  if Assigned(FOnComplete) then FOnComplete(Success, ErrMsg);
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
    
    for FailedFile in FailedFiles do
    begin
      Success := False;
      
      try
        case FailedFile.Operation of
          ffoCopy, ffoSync:
          begin
            // 重试文件复制
            if TFile.Exists(FailedFile.SourcePath) then
            begin
              var Dir := TPath.GetDirectoryName(FailedFile.TargetPath);
              if (Dir <> '') and (not TDirectory.Exists(Dir)) then
                TDirectory.CreateDirectory(Dir);
              
              TFile.Copy(FailedFile.SourcePath, FailedFile.TargetPath, True);
              Success := True;
              Logger.LogInfo('SyncTask', Format('Successfully retried file copy: %s', [FailedFile.SourcePath]));
            end
            else
            begin
              Logger.LogWarning('SyncTask', Format('Source file no longer exists: %s', [FailedFile.SourcePath]));
              // 源文件不存在，标记为已解决
              Success := True;
            end;
          end;
        end;
        
        if Success then
          RetryMgr.MarkAsResolved(FailedFile.ID)
        else
          RetryMgr.IncrementRetryCount(FailedFile.ID);
          
      except
        on E: Exception do
        begin
          Logger.LogWarning('SyncTask', Format('Retry failed for [%s]: %s', [FailedFile.SourcePath, E.Message]));
          RetryMgr.IncrementRetryCount(FailedFile.ID);
        end;
      end;
    end;
    
    // 清理已解决的记录
    RetryMgr.CleanupResolved(7);
    RetryMgr.CleanupExceededRetries;
    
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
end;

procedure TSyncTask.Resume;
begin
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
    FPresetID := DBTask.PresetID;
    FUseHashComparison := DBTask.UseHashComparison;
    FHashOption := THashOption(DBTask.HashOption);
  end;
end;

procedure TSyncTask.HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
begin
  HandleFsChangesInternal(Changes);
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
    if not Assigned(FDebounceThread) then
    begin
      FDebounceThread := TThread.CreateAnonymousThread(
        procedure
        var
          LocalPending: Boolean;
          LocalChanges: TArray<TFileChange>;
        begin
          while True do
          begin
            // 等待一段时间，若期间无新变更，则触发一次完整同步
            TThread.Sleep(FDebounceIntervalMs);
            FDebounceLock.Enter;
            try
              LocalPending := FPendingChange;
              FPendingChange := False;
              if FChangeBuffer.Count > 0 then
              begin
                SetLength(LocalChanges, FChangeBuffer.Count);
                for var I := 0 to FChangeBuffer.Count - 1 do
                  LocalChanges[I] := FChangeBuffer[I];
                FChangeBuffer.Clear;
              end
              else
                SetLength(LocalChanges, 0);
            finally
              FDebounceLock.Leave;
            end;
            if not LocalPending then
            begin
              // 没有新增事件，应用增量同步并退出线程
              if Length(LocalChanges) > 0 then
                ExecuteIncremental(LocalChanges)
              else
                Execute; // 容错：极少数情况下无变化集则执行一次
              Break;
            end;
          end;
          // 退出时将线程句柄清空
          FDebounceLock.Enter;
          try
            FDebounceThread := nil;
          finally
            FDebounceLock.Leave;
          end;
        end);
      FDebounceThread.FreeOnTerminate := True;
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
    FWatcher.OnChangeEvent := HandleFsChangesEvent;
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
    FWatcher2.OnChangeEvent := HandleFsChangesEvent;
    FWatcher2.Start;
  end;
  
  FStatus := uSyncDatabase.ssRunning;
end;

procedure TSyncTask.StopRealtime;
begin
  // 停止第一个监控器
  if Assigned(FWatcher) and FWatcher.Active then
    FWatcher.Stop;
  // 停止第二个监控器（双向同步时使用）
  if Assigned(FWatcher2) and FWatcher2.Active then
    FWatcher2.Stop;
    
  FStatus := uSyncDatabase.ssIdle;
  
  // 若仍有防抖线程在等待，设置标志让其尽快退出
  // 注意：FDebounceThread 是 FreeOnTerminate=True，不能调用 WaitFor
  // 否则可能导致访问已释放内存
  FDebounceLock.Enter;
  try
    FPendingChange := False;  // 促使线程尽快退出
    FChangeBuffer.Clear;      // 清空缓冲区
  finally
    FDebounceLock.Leave;
  end;
end;

procedure TSyncTask.ExecuteIncremental(const Changes: TArray<TFileChange>);
var
  PathLower, WatchRootLower, Rel, SrcPath, DstPath, Dir: string;
  C: TFileChange;
  WatchPath, SyncToPath: string;
begin
  if (FSourcePath = '') or (FTargetPath = '') then Exit;
  ParseIgnoreRules;
  
  // 根据同步方向确定监控路径和同步目标路径
  case FSyncDirection of
    uSyncDatabase.sdSourceToTarget:
      begin
        WatchPath := FSourcePath;
        SyncToPath := FTargetPath;
      end;
    uSyncDatabase.sdTargetToSource:
      begin
        WatchPath := FTargetPath;
        SyncToPath := FSourcePath;
      end;
    uSyncDatabase.sdBidirectional:
      begin
        // 双向同步：需要判断变化来自哪个目录
        // 如果变化来自源目录，同步到目标目录
        // 如果变化来自目标目录，同步到源目录
        WatchPath := '';
        SyncToPath := '';
      end;
  else
    WatchPath := FSourcePath;
    SyncToPath := FTargetPath;
  end;
  
  for C in Changes do
  begin
    // 跳过回收站中的文件
    if TDelayedDeleteManager.IsInRecycleBin(C.Path) then
      Continue;
      
    PathLower := C.Path.ToLower;
    
    // 双向同步：动态判断变化来自哪个目录
    if FSyncDirection = uSyncDatabase.sdBidirectional then
    begin
      if PathLower.StartsWith(FSourcePath.ToLower) then
      begin
        WatchPath := FSourcePath;
        SyncToPath := FTargetPath;
      end
      else if PathLower.StartsWith(FTargetPath.ToLower) then
      begin
        WatchPath := FTargetPath;
        SyncToPath := FSourcePath;
      end
      else
        Continue;  // 路径不属于任何监控目录
    end;
    
    WatchRootLower := WatchPath.ToLower;
    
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
            SafeCopyWithRetry(SrcPath, DstPath);
          end;
        end;
        faDeleted:
        begin
          try
            // 删除时移动到回收站而不是直接删除
            if TFile.Exists(DstPath) then
              TDelayedDeleteManager.MoveToRecycle(DstPath, SyncToPath, FTaskID, FDatabase.Connection);
          except
          end;
        end;
      else
        // faRenamed 已由新增/删除体现
      end;
    end;
  end;
  // 简化回调：增量完成后给一次完成事件
  if Assigned(FOnComplete) then
    FOnComplete(True, TFmt('SyncEngine.TaskIncrementalCompleteFmt', [FName]));
end;

function TSyncTask.ShouldIgnore(const APath: string): Boolean;
var
  M: string;
  FileNameOnly: string;
  R: TRegEx;
  Sz: Int64;
  MT: TDateTime;
begin
  Result := False;
  
  // 始终忽略回收站中的文件
  if TDelayedDeleteManager.IsInRecycleBin(APath) then
    Exit(True);
    
  FileNameOnly := ExtractFileName(APath);
  // Check wildcard masks
  if Length(FIgnoreMasks) > 0 then
  begin
    for M in FIgnoreMasks do
    begin
      if (M <> '') and (MatchesMask(FileNameOnly, M) or MatchesMask(APath, M)) then
        Exit(True);
    end;
  end;
  // Check regex rules (prefix re: parsed as TRegEx)
  if Assigned(FIgnoreRegexList) and (FIgnoreRegexList.Count > 0) then
  begin
    for R in FIgnoreRegexList do
    begin
      if R.IsMatch(APath) or R.IsMatch(FileNameOnly) then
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

function TryReadLegacyRegistryString(const SubKey, ValueName: string; out Value: string): Boolean;
var
  Key: HKEY;
  DataType: DWORD;
  DataSize: DWORD;
begin
  Result := False;
  Value := '';

  if RegOpenKeyEx(HKEY_CURRENT_USER, PChar(SubKey), 0, KEY_READ, Key) <> ERROR_SUCCESS then
    Exit;
  try
    DataType := 0;
    DataSize := 0;

    if RegQueryValueEx(Key, PChar(ValueName), nil, @DataType, nil, @DataSize) <> ERROR_SUCCESS then
      Exit;

    if (DataType <> REG_SZ) and (DataType <> REG_EXPAND_SZ) then
      Exit;

    // DataSize includes null terminator (bytes)
    if DataSize <= SizeOf(Char) then
    begin
      Value := '';
      Result := True;
      Exit;
    end;

    SetLength(Value, (DataSize div SizeOf(Char)) - 1);
    Result := RegQueryValueEx(Key, PChar(ValueName), nil, @DataType, PByte(PChar(Value)), @DataSize) = ERROR_SUCCESS;
    if not Result then
      Value := '';
  finally
    RegCloseKey(Key);
  end;
end;

function GetGlobalExcludeRules: string;
const
  LegacyRegPath = 'Software\\MoveC\\syncLocal';
  LegacyRegValue = 'GlobalExcludeRules';
  MissingMarker = '__MISSING__';
var
  Legacy: string;
begin
  // Prefer UniBase.Config
  try
    Result := GetConfig('Sync.GlobalExcludeRules', MissingMarker);
  except
    Result := MissingMarker;
  end;

  // One-time migration from legacy registry (only if config not set)
  if Result = MissingMarker then
  begin
    Legacy := '';
    if TryReadLegacyRegistryString(LegacyRegPath, LegacyRegValue, Legacy) then
      Result := Legacy
    else
      Result := '';

    try
      SetConfig('Sync.GlobalExcludeRules', Result);
    except
      // Ignore config write errors
    end;
  end;
end;

procedure TSyncTask.ParseIgnoreRules;
var
  Parts: TArray<string>;
  S: string;
  L: TList<string>;
  Pattern: string;
  GlobalRules: string;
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
        TThread.Queue(nil,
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

function TSyncTask.SafeCopyWithRetry(const Src, Dst: string): Boolean;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  CopyResult: TFileCopyResult;
begin
  // 等待文件稳定（大文件或被占用的文件）
  WaitUntilStable(Src, 10000, 120000);
  
  // 使用新的分块复制器
  Opts := TFileCopyOptions.Default;
  Opts.RetryCount := 3;
  Opts.RetryDelayMs := 10000; // 10秒重试间隔
  Opts.PreserveTimestamp := True;
  
  Copier := TFileCopier.Create(Opts);
  try
    CopyResult := Copier.CopyFile(Src, Dst);
    Result := CopyResult.Success;
    
    if not Result then
    begin
      if Assigned(FOnComplete) then
        FOnComplete(False, TFmt('SyncEngine.CopyFileFailedFmt', [ExtractFileName(Src), CopyResult.ErrorMessage]));
    end;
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

end.

