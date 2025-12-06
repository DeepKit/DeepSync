unit uSyncEngine;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.SyncObjs, System.Masks, System.RegularExpressions, System.DateUtils,
  System.Win.Registry, System.Threading,
  Winapi.Windows, uFileSystemWatcher, uSyncDatabase, uDelayedDelete,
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
      Logger.LogInfo('SyncTask', '任务已取消，跳过文件复制');
    end
    else if FilesToCopy.Count > 0 then
    begin
      Logger.LogInfo('SyncTask', Format('开始复制 %d 个文件...', [Integer(FilesToCopy.Count)]));
      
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
            LocalErrMsg := Format('%d 个文件复制失败', [Integer(BatchResult.FailedCount)]);
            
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
          
          Logger.LogInfo('SyncTask', Format('批量复制完成: %d 成功, %d 失败, 耗时 %d ms',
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
            Logger.LogInfo('SyncTask', '任务已取消，停止复制');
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
    ErrMsg := '源路径安全检查失败: ' + TPathSecurity.GetValidationErrorMessage(ValidationResult);
    if Assigned(FOnComplete) then
      FOnComplete(False, ErrMsg);
    OutputDebugString(PChar('Execute: ' + ErrMsg));
    Exit;
  end;
  
  ValidationResult := TPathSecurity.ValidatePath(FTargetPath);
  if ValidationResult <> pvrValid then
  begin
    Success := False;
    ErrMsg := '目标路径安全检查失败: ' + TPathSecurity.GetValidationErrorMessage(ValidationResult);
    if Assigned(FOnComplete) then
      FOnComplete(False, ErrMsg);
    OutputDebugString(PChar('Execute: ' + ErrMsg));
    Exit;
  end;
  
  // 检查并恢复网络路径
  if TNetworkRecoveryManager.Instance.IsNetworkPath(FSourcePath) then
  begin
    Logger.LogInfo('SyncTask', 'Checking network path availability: ' + FSourcePath);
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FSourcePath).CheckAndWaitIfNeeded then
    begin
      Success := False;
      ErrMsg := '源路径网络不可达，已尝试自动恢复但失败: ' + FSourcePath;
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
      ErrMsg := '目标路径网络不可达，已尝试自动恢复但失败: ' + FTargetPath;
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
          ErrMsg := 'Source path not found: ' + FSourcePath;
        end;
      end;
    end
    else
    begin
      Success := False;
      ErrMsg := 'Source path not found: ' + FSourcePath;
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
        ErrMsg := 'Failed to create target path: ' + E.Message;
      end;
    end;
  end;

  if not Success then
  begin
    if Assigned(FOnComplete) then FOnComplete(False, '任务[' + FName + '] 同步失败：' + ErrMsg);
    Exit;
  end;

  FStatus := uSyncDatabase.ssRunning;
  ParseIgnoreRules;
  FillChar(Info, SizeOf(Info), 0);
  
  // 使用迭代式扫描，不预先计算总文件数（节省内存）
  TotalFiles := 0;
  Logger.LogInfo('SyncTask', 'Starting sync task: ' + FName);
  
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
    OutputDebugString('SaveToDatabase: Database not assigned');
    Exit;
  end;
  
  try
    OutputDebugString(PChar('SaveToDatabase: Preparing task data: ' + FName));
    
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
    
    OutputDebugString(PChar('SaveToDatabase: Task data prepared, TaskID: ' + IntToStr(FTaskID)));
    
    if FTaskID > 0 then
    begin
      OutputDebugString(PChar('SaveToDatabase: Updating task ' + IntToStr(FTaskID)));
      if not FDatabase.UpdateSyncTask(DBTask) then
      begin
        OutputDebugString('SaveToDatabase: Update failed');
        Exit;
      end;
      OutputDebugString(PChar('SaveToDatabase: Task updated successfully'));
    end
    else
    begin
      OutputDebugString(PChar('SaveToDatabase: Creating new task: ' + FName));
      NewID := FDatabase.CreateSyncTask(DBTask);
      OutputDebugString(PChar('SaveToDatabase: CreateSyncTask returned: ' + IntToStr(NewID)));
      
      if NewID > 0 then
      begin
        FTaskID := NewID;
        OutputDebugString(PChar('SaveToDatabase: Task created with ID ' + IntToStr(NewID)));
      end
      else
      begin
        OutputDebugString('SaveToDatabase: Failed to create task - returned -1');
      end;
    end;
  except
    on E: Exception do
    begin
      OutputDebugString(PChar('SaveToDatabase: Exception: ' + E.Message));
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
begin
  if Assigned(FWatcher) and FWatcher.Active then Exit;
  if not TDirectory.Exists(FSourcePath) then Exit;
  if not Assigned(FWatcher) then
  begin
    FWatcher := TFileSystemWatcher.Create(nil);
  end;
  FWatcher.Path := FSourcePath;
  FWatcher.Recursive := FRealtimeRecursive;
  FWatcher.IntervalMs := FRealtimeIntervalMs;
  FWatcher.Mode := FWatchMode;
  FWatcher.OnChangeEvent := HandleFsChangesEvent;
  FWatcher.Start;
  FStatus := uSyncDatabase.ssRunning;
end;

procedure TSyncTask.StopRealtime;
var
  T: TThread;
begin
  if Assigned(FWatcher) and FWatcher.Active then
    FWatcher.Stop;
  FStatus := uSyncDatabase.ssIdle;
  // 若仍有防抖线程在等待，直接让其退出（不会再触发 Execute）
  FDebounceLock.Enter;
  try
    T := FDebounceThread;
    FDebounceThread := nil;
  finally
    FDebounceLock.Leave;
  end;
  if Assigned(T) then
  begin
    // 无直接终止API，等待自然结束；缩短等待：重置Pending以促使其尽快退出而不执行
    FPendingChange := False;
    T.WaitFor;
  end;
end;

procedure TSyncTask.ExecuteIncremental(const Changes: TArray<TFileChange>);
var
  SrcLower, SrcRootLower, Rel, Src, Dst, Dir: string;
  C: TFileChange;
begin
  if (FSourcePath = '') or (FTargetPath = '') then Exit;
  SrcRootLower := FSourcePath.ToLower;
  ParseIgnoreRules;
  for C in Changes do
  begin
    SrcLower := C.Path.ToLower;
    // 计算相对路径（基于小写比较）
    if SrcLower.StartsWith(SrcRootLower) then
    begin
      Rel := Copy(SrcLower, Length(SrcRootLower) + 1, MaxInt);
      while (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) do
        Rel := Copy(Rel, 2, MaxInt);
      // 尽力还原实际大小写路径：用原始C.Path作为源，目标按相对路径组合
      Src := C.Path; // 可能是小写，但文件系统不区分大小写
      Dst := TPath.Combine(FTargetPath, Rel);
      if (C.Action <> faDeleted) and ShouldIgnore(Src) then
        Continue;
      case C.Action of
        faAdded, faModified:
        begin
          Dir := TPath.GetDirectoryName(Dst);
          if (Dir <> '') and (not TDirectory.Exists(Dir)) then
            TDirectory.CreateDirectory(Dir);
          if TFile.Exists(Src) then
            SafeCopyWithRetry(Src, Dst);
        end;
        faDeleted:
        begin
          try
            if TFile.Exists(Dst) then
              TFile.Delete(Dst);
          except
          end;
        end;
      else
        // faRenamed 已由新增/删除体现
      end;
    end;
  end;
  // 简化回调：增量完成后给一次完成事件
  if Assigned(FOnComplete) then FOnComplete(True, '任务[' + FName + '] 增量同步完成');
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

function GetGlobalExcludeRules: string;
const
  RegPath = 'Software\MoveC\syncLocal';
  RegValue = 'GlobalExcludeRules';
var
  R: TRegistry;
begin
  Result := '';
  R := TRegistry.Create;
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKey(RegPath, False) then
    begin
      if R.ValueExists(RegValue) then
        Result := R.ReadString(RegValue);
      R.CloseKey;
    end;
  finally
    R.Free;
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
    OutputDebugString('LoadTasksFromDatabase: Database not assigned');
    Exit;
  end;
  
  OutputDebugString('LoadTasksFromDatabase: Clearing existing tasks');
  FTasks.Clear;
  
  OutputDebugString('LoadTasksFromDatabase: Loading from database');
  DBTasks := FDatabase.GetAllSyncTasks;
  
  OutputDebugString(PChar('LoadTasksFromDatabase: Found ' + IntToStr(Length(DBTasks)) + ' tasks in database'));
  
  for DBTask in DBTasks do
  begin
    Task := TSyncTask.CreateWithDatabase(FDatabase);
    Task.FTaskID := DBTask.TaskID;
    Task.LoadFromDatabase;
    FTasks.Add(Task);
    OutputDebugString(PChar('LoadTasksFromDatabase: Loaded task ' + IntToStr(DBTask.TaskID) + ': ' + Task.Name));
  end;
  
  OutputDebugString(PChar('LoadTasksFromDatabase: Total loaded tasks: ' + IntToStr(FTasks.Count)));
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
var
  Task: TSyncTask;
  TaskID: Integer;
  TaskRef: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled and (Task.Mode = uSyncDatabase.smRealtime) then
    begin
      TaskID := Task.TaskID;
      TaskRef := Task;
      TThread.CreateAnonymousThread(
        procedure
        var
          LocalTask: TSyncTask;
        begin
          LocalTask := TaskRef;
          try
            LocalTask.Execute;
          except
          end;
          TThread.Queue(nil,
            procedure
            var
              FoundTask: TSyncTask;
              Idx: Integer;
            begin
              FoundTask := nil;
              for Idx := 0 to FTasks.Count - 1 do
                if FTasks[Idx].TaskID = TaskID then
                begin
                  FoundTask := FTasks[Idx];
                  Break;
                end;
              if Assigned(FoundTask) then
                FoundTask.Start;
            end);
        end).Start;
    end;
  end;
end;

procedure TSyncEngine.RunInitialSyncForEnabledTasks;
var
  Task: TSyncTask;
  TaskRef: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled and (Task.Mode = uSyncDatabase.smManual) then
    begin
      TaskRef := Task;
      TThread.CreateAnonymousThread(
        procedure
        var
          LocalTask: TSyncTask;
        begin
          LocalTask := TaskRef;
          try
            LocalTask.Execute;
          except
          end;
        end).Start;
    end;
  end;
end;

procedure TSyncEngine.RunPeriodicFullRescan;
var
  Task: TSyncTask;
  TaskRef: TSyncTask;
begin
  if FTasks.Count = 0 then Exit;
  for Task in FTasks do
  begin
    if Task.Enabled then
    begin
      TaskRef := Task;
      TThread.CreateAnonymousThread(
        procedure
        var
          LocalTask: TSyncTask;
        begin
          LocalTask := TaskRef;
          try
            LocalTask.Execute;
          except
          end;
        end).Start;
    end;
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
        FOnComplete(False, '文件拷贝失败 [' + ExtractFileName(Src) + ']: ' + CopyResult.ErrorMessage);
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

