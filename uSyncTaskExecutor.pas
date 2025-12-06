unit uSyncTaskExecutor;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.Threading, Winapi.Windows,
  uSyncDatabase, uSyncTaskModel, uSyncFilter, uFileCopyUtils, uFileScanner,
  uPathSecurity, uLogger, uNetworkRecovery, uFailedFileRetry, uDelayedDelete,
  uFileHasher, uCredentialManager, uExceptionHandler,
  uWebDAVClient, uWebDAVSyncProvider, uWebDAVCredentialForm;

type
  TSyncProgress = record
    CurrentFile: string;
    Percent: Double;
    BytesTransferred: Int64;
    FilesProcessed: Integer;
  end;

  TSyncProgressEvent = procedure(const P: TSyncProgress) of object;
  TSyncCompleteEvent = procedure(Success: Boolean; const Msg: string) of object;

  /// <summary>
  /// 同步任务执行器 - 负责同步执行逻辑
  /// </summary>
  TSyncTaskExecutor = class
  private
    FModel: TSyncTaskModel;
    FFilter: TSyncFilter;
    FDatabase: TSyncDatabase;
    FOnProgress: TSyncProgressEvent;
    FOnComplete: TSyncCompleteEvent;
    
    procedure SyncOneDirection(const FromPath, ToPath: string;
      var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress;
      var FilesProcessed: Integer; TotalFiles: Integer);
    procedure DetectAndPropagateDeletes(const FromPath, ToPath: string;
      var Success: Boolean; var ErrMsg: string);
    procedure CleanupRecycleBins;
    procedure RetryFailedFiles;
    function WaitUntilStable(const APath: string; QuietMs, TimeoutMs: Cardinal): Boolean;
    function CanOpenReadShared(const APath: string): Boolean;
    // WebDAV 同步相关
    function IsWebDAVTarget: Boolean;
    procedure ExecuteWebDAVSync(var Success: Boolean; var ErrMsg: string);
  public
    constructor Create(AModel: TSyncTaskModel; AFilter: TSyncFilter; ADatabase: TSyncDatabase);
    destructor Destroy; override;
    
    /// <summary>
    /// 执行完整同步
    /// </summary>
    procedure Execute;
    
    /// <summary>
    /// 安全复制文件（带重试）
    /// </summary>
    function SafeCopyWithRetry(const Src, Dst: string): Boolean;
    
    property Model: TSyncTaskModel read FModel write FModel;
    property Filter: TSyncFilter read FFilter write FFilter;
    property Database: TSyncDatabase read FDatabase write FDatabase;
    property OnProgress: TSyncProgressEvent read FOnProgress write FOnProgress;
    property OnComplete: TSyncCompleteEvent read FOnComplete write FOnComplete;
  end;

implementation

{ TSyncTaskExecutor }

constructor TSyncTaskExecutor.Create(AModel: TSyncTaskModel; AFilter: TSyncFilter;
  ADatabase: TSyncDatabase);
begin
  inherited Create;
  FModel := AModel;
  FFilter := AFilter;
  FDatabase := ADatabase;
end;

destructor TSyncTaskExecutor.Destroy;
begin
  inherited;
end;

function TSyncTaskExecutor.CanOpenReadShared(const APath: string): Boolean;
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

function TSyncTaskExecutor.WaitUntilStable(const APath: string; QuietMs, TimeoutMs: Cardinal): Boolean;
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

function TSyncTaskExecutor.SafeCopyWithRetry(const Src, Dst: string): Boolean;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
  CopyResult: TFileCopyResult;
  Task: ITask;
  AsyncResult: TFileCopyResult;
begin
  // 等待文件稳定（大文件或被占用的文件）
  WaitUntilStable(Src, 10000, 120000);
  
  // 使用分块复制器
  Opts := TFileCopyOptions.Default;
  Opts.RetryCount := 3;
  Opts.RetryDelayMs := 10000; // 10秒重试间隔
  Opts.PreserveTimestamp := True;
  Opts.CallbackOnMainThread := FModel.CallbackOnMainThread;
  
  Copier := TFileCopier.Create(Opts);
  try
    if FModel.UseAsyncCopy then
    begin
      Task := TTask.Run(
        procedure
        begin
          AsyncResult := Copier.CopyFile(Src, Dst);
        end);
      Task.Wait;
      CopyResult := AsyncResult;
    end
    else
      CopyResult := Copier.CopyFile(Src, Dst);
    Result := CopyResult.Success;
    
    if not Result then
    begin
      if Assigned(FOnComplete) then
        FOnComplete(False, 'File copy failed [' + ExtractFileName(Src) + ']: ' + CopyResult.ErrorMessage);
    end;
  finally
    Copier.Free;
  end;
end;

procedure TSyncTaskExecutor.SyncOneDirection(const FromPath, ToPath: string;
  var Success: Boolean; var ErrMsg: string; var Info: TSyncProgress;
  var FilesProcessed: Integer; TotalFiles: Integer);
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
begin
  if not TDirectory.Exists(FromPath) then Exit;
  
  LocalSuccess := Success;
  LocalErrMsg := ErrMsg;
  LocalFilesProcessed := FilesProcessed;
  LocalInfo := Info;
  
  FilesToCopy := TList<TPair<string, string>>.Create;
  try
    Scanner := TFileScanner.Create(FromPath, 500);
    try
      if Assigned(FFilter) then
        Scanner.IgnorePatterns := FFilter.GetIgnorePatterns;
      
      // 阶段1：扫描并收集需要复制的文件
      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        begin
          Src := FilePath;
          if Assigned(FFilter) and FFilter.ShouldIgnore(Src) then Exit;
      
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
              end
              else
              begin
                // 大小相同，根据配置选择比较方式
                if FModel.UseHashComparison then
                begin
                  // 使用哈希比较
                  if not TFileHasher.CompareFiles(Src, Dst, FModel.HashOption) then
                  begin
                    // 哈希不同，需要复制
                    SrcTime := TFile.GetLastWriteTime(Src);
                    DstTime := TFile.GetLastWriteTime(Dst);
                    NeedCopy := (SrcTime > DstTime);  // 新的覆盖旧的
                    Logger.LogDebug('SyncTaskExecutor', Format('Hash differs [%s], src newer=%d', 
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
              LocalErrMsg := ExceptionHandler.GetUserMessage(E);
              ExceptionHandler.Handle(E, 'SyncTaskExecutor.FileCheck:' + Src);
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
    if FilesToCopy.Count > 0 then
    begin
      Logger.LogInfo('SyncTaskExecutor', Format('Copying %d files...', [Integer(FilesToCopy.Count)]));
      
      if FModel.UseParallelCopy and (FilesToCopy.Count > 1) then
      begin
        // 并行复制
        Opts := TFileCopyOptions.Default;
        Opts.MaxParallel := FModel.ParallelCopyThreads;
        Opts.RetryCount := 3;
        Opts.RetryDelayMs := 5000;
        Opts.PreserveTimestamp := True;
        
        Copier := TFileCopier.Create(Opts);
        try
          BatchResult := Copier.CopyFiles(FilesToCopy.ToArray);
          
          if BatchResult.FailedCount > 0 then
          begin
            LocalSuccess := False;
            LocalErrMsg := Format('%d file(s) copy failed', [Integer(BatchResult.FailedCount)]);
            
            // 记录失败的文件
            for I := 0 to High(BatchResult.FailedFiles) do
            begin
              FailedResult := BatchResult.FailedFiles[I];
              Logger.LogError('SyncTaskExecutor', Format('File copy failed [%s]: %s', 
                [FailedResult.SourcePath, FailedResult.ErrorMessage]));
              
              // 记录到重试表
              if Assigned(FDatabase) then
              begin
                var RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
                try
                  RetryMgr.RecordFailure(FModel.TaskID, FailedResult.SourcePath, 
                    FailedResult.DestPath, ffoCopy, FailedResult.ErrorMessage, 5);
                finally
                  RetryMgr.Free;
                end;
              end;
            end;
          end;
          
          Logger.LogInfo('SyncTaskExecutor', Format('Batch copy done: %d success, %d failed, %d ms',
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
          try
            Opts := TFileCopyOptions.Default;
            Opts.RetryCount := 3;
            Opts.RetryDelayMs := 5000;
            Opts.CallbackOnMainThread := FModel.CallbackOnMainThread;
            
            Copier := TFileCopier.Create(Opts);
            try
              var CopyResult: TFileCopyResult;
              if FModel.UseAsyncCopy then
              begin
                var Task: ITask;
                var AsyncResult: TFileCopyResult;
                Task := TTask.Run(
                  procedure
                  begin
                    AsyncResult := Copier.CopyFile(FilesToCopy[I].Key, FilesToCopy[I].Value);
                  end);
                Task.Wait;
                CopyResult := AsyncResult;
              end
              else
                CopyResult := Copier.CopyFile(FilesToCopy[I].Key, FilesToCopy[I].Value);
              if not CopyResult.Success then
              begin
                LocalSuccess := False;
                LocalErrMsg := CopyResult.ErrorMessage;
                Logger.LogError('SyncTaskExecutor', Format('File copy failed [%s]: %s', 
                  [FilesToCopy[I].Key, CopyResult.ErrorMessage]));
                
                // 记录到重试表
                if Assigned(FDatabase) then
                begin
                  var RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
                  try
                    RetryMgr.RecordFailure(FModel.TaskID, FilesToCopy[I].Key, 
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
              LocalErrMsg := ExceptionHandler.GetUserMessage(E);
              ExceptionHandler.Handle(E, 'SyncTaskExecutor.FileCopy:' + FilesToCopy[I].Key);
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

procedure TSyncTaskExecutor.DetectAndPropagateDeletes(const FromPath, ToPath: string;
  var Success: Boolean; var ErrMsg: string);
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
    if Assigned(FFilter) then
      Scanner.IgnorePatterns := FFilter.GetIgnorePatterns;
    
    Scanner.EnumerateFiles(
      procedure(const FilePath: string; var Continue: Boolean)
      begin
        F := FilePath;
        // 跳过回收站中的文件
        if TDelayedDeleteManager.IsInRecycleBin(F) then Exit;
        if Assigned(FFilter) and FFilter.ShouldIgnore(F) then Exit;
      
        // 计算相对路径
        Rel := F.Substring(Length(ToPath));
        if (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) then
          Rel := Rel.Substring(1);
        
        // 检查对应的源文件是否存在
        FromFile := TPath.Combine(FromPath, Rel);
        if not TFile.Exists(FromFile) then
        begin
          // 源文件不存在，将目标文件移动到回收站
          try
            if not TDelayedDeleteManager.MoveToRecycle(F, ToPath, FModel.TaskID, 
              FDatabase.Connection) then
            begin
              Logger.LogWarning('SyncTaskExecutor', 'Failed to move to recycle: ' + F);
            end;
          except
            on E: Exception do
            begin
              LocalSuccess := False;
              LocalErrMsg := ExceptionHandler.GetUserMessage(E);
              ExceptionHandler.Handle(E, 'SyncTaskExecutor.DeleteDetect:' + F);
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

procedure TSyncTaskExecutor.CleanupRecycleBins;
begin
  // 清理源目录和目标目录的过期回收站文件
  try
    if TDirectory.Exists(FModel.SourcePath) then
      TDelayedDeleteManager.CleanupExpired(FModel.SourcePath, FDatabase.Connection);
    if TDirectory.Exists(FModel.TargetPath) then
      TDelayedDeleteManager.CleanupExpired(FModel.TargetPath, FDatabase.Connection);
  except
    // 清理失败不影响同步
  end;
end;

procedure TSyncTaskExecutor.RetryFailedFiles;
var
  RetryMgr: TFailedFileRetryManager;
  FailedFiles: TArray<TFailedFileRecord>;
  FailedFile: TFailedFileRecord;
  CopySuccess: Boolean;
begin
  if not Assigned(FDatabase) then Exit;
  
  RetryMgr := TFailedFileRetryManager.Create(FDatabase.Connection);
  try
    FailedFiles := RetryMgr.GetPendingRetries(FModel.TaskID);
    
    if Length(FailedFiles) = 0 then
    begin
      Logger.LogInfo('SyncTaskExecutor', Format('No pending failed files to retry for task #%d', [FModel.TaskID]));
      Exit;
    end;
    
    Logger.LogInfo('SyncTaskExecutor', Format('Retrying %d failed files for task #%d', [Length(FailedFiles), FModel.TaskID]));
    
    for FailedFile in FailedFiles do
    begin
      CopySuccess := False;
      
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
              CopySuccess := True;
              Logger.LogInfo('SyncTaskExecutor', Format('Successfully retried file copy: %s', [FailedFile.SourcePath]));
            end
            else
            begin
              Logger.LogWarning('SyncTaskExecutor', Format('Source file no longer exists: %s', [FailedFile.SourcePath]));
              // 源文件不存在，标记为已解决
              CopySuccess := True;
            end;
          end;
        end;
        
        if CopySuccess then
          RetryMgr.MarkAsResolved(FailedFile.ID)
        else
          RetryMgr.IncrementRetryCount(FailedFile.ID);
          
      except
        on E: Exception do
        begin
          ExceptionHandler.Handle(E, 'SyncTaskExecutor.RetryFile:' + FailedFile.SourcePath);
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

procedure TSyncTaskExecutor.Execute;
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
  
  ValidationResult := TPathSecurity.ValidatePath(FModel.SourcePath);
  if ValidationResult <> pvrValid then
  begin
    Success := False;
    ErrMsg := 'Source path security check failed: ' + TPathSecurity.GetValidationErrorMessage(ValidationResult);
    if Assigned(FOnComplete) then
      FOnComplete(False, ErrMsg);
    OutputDebugString(PChar('Execute: ' + ErrMsg));
    Exit;
  end;
  
  // WebDAV URL 跳过本地路径安全检查
  if not IsWebDAVTarget then
  begin
    ValidationResult := TPathSecurity.ValidatePath(FModel.TargetPath);
    if ValidationResult <> pvrValid then
    begin
      Success := False;
      ErrMsg := 'Target path security check failed: ' + TPathSecurity.GetValidationErrorMessage(ValidationResult);
      if Assigned(FOnComplete) then
        FOnComplete(False, ErrMsg);
      OutputDebugString(PChar('Execute: ' + ErrMsg));
      Exit;
    end;
  end;
  
  // 检查并恢复网络路径（带凭据认证）
  if TNetworkRecoveryManager.Instance.IsNetworkPath(FModel.SourcePath) then
  begin
    Logger.LogInfo('SyncTaskExecutor', 'Checking network path availability: ' + FModel.SourcePath);
    // 尝试使用保存的凭据连接
    TCredentialManager.ConnectWithCredential(FModel.SourcePath);
    if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FModel.SourcePath).CheckAndWaitIfNeeded then
    begin
      Success := False;
      ErrMsg := 'Source network path unreachable: ' + FModel.SourcePath;
      if Assigned(FOnComplete) then
        FOnComplete(False, ErrMsg);
      Logger.LogError('SyncTaskExecutor', ErrMsg);
      Exit;
    end;
  end;
  
  // 网络路径检查（WebDAV URL 跳过）
  if not IsWebDAVTarget then
  begin
    if TNetworkRecoveryManager.Instance.IsNetworkPath(FModel.TargetPath) then
    begin
      Logger.LogInfo('SyncTaskExecutor', 'Checking network path availability: ' + FModel.TargetPath);
      // 尝试使用保存的凭据连接
      TCredentialManager.ConnectWithCredential(FModel.TargetPath);
      if not TNetworkRecoveryManager.Instance.GetOrCreateRecovery(FModel.TargetPath).CheckAndWaitIfNeeded then
      begin
        Success := False;
        ErrMsg := 'Target network path unreachable: ' + FModel.TargetPath;
        if Assigned(FOnComplete) then
          FOnComplete(False, ErrMsg);
        Logger.LogError('SyncTaskExecutor', ErrMsg);
        Exit;
      end;
    end;
  end;
  
  // 验证源路径存在
  if not TDirectory.Exists(FModel.SourcePath) then
  begin
    // 双向同步时，源路径不存在可能需要创建
    if FModel.SyncDirection = sdBidirectional then
    begin
      try
        TDirectory.CreateDirectory(FModel.SourcePath);
      except
        on E: Exception do
        begin
          Success := False;
          ErrMsg := 'Source path not found: ' + FModel.SourcePath;
        end;
      end;
    end
    else
    begin
      Success := False;
      ErrMsg := 'Source path not found: ' + FModel.SourcePath;
    end;
  end;
  
  // 验证目标路径存在（WebDAV URL 跳过）
  if Success and (not IsWebDAVTarget) and (not TDirectory.Exists(FModel.TargetPath)) then
  begin
    try
      TDirectory.CreateDirectory(FModel.TargetPath);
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
    if Assigned(FOnComplete) then FOnComplete(False, 'Task [' + FModel.Name + '] sync failed: ' + ErrMsg);
    Exit;
  end;

  FModel.Status := ssRunning;
  if Assigned(FFilter) then
    FFilter.ParseRules(FModel.FilterRules);
  FillChar(Info, SizeOf(Info), 0);
  
  // 使用迭代式扫描，不预先计算总文件数（节省内存）
  TotalFiles := 0;
  Logger.LogInfo('SyncTaskExecutor', 'Starting sync task: ' + FModel.Name);
  
  // 检查是否为 WebDAV 目标
  if IsWebDAVTarget then
  begin
    // 使用 WebDAV 同步
    ExecuteWebDAVSync(Success, ErrMsg);
  end
  else
  begin
    // 根据同步方向执行本地同步
    case FModel.SyncDirection of
      sdSourceToTarget:
        begin
          SyncOneDirection(FModel.SourcePath, FModel.TargetPath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
          // 检测删除：源中删除的文件应该从目标中移除
          DetectAndPropagateDeletes(FModel.SourcePath, FModel.TargetPath, Success, ErrMsg);
        end;
        
      sdTargetToSource:
        begin
          SyncOneDirection(FModel.TargetPath, FModel.SourcePath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
          // 检测删除：目标中删除的文件应该从源中移除
          DetectAndPropagateDeletes(FModel.TargetPath, FModel.SourcePath, Success, ErrMsg);
        end;
        
      sdBidirectional:
        begin
          // 先同步源到目标
          SyncOneDirection(FModel.SourcePath, FModel.TargetPath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
          // 再同步目标到源
          SyncOneDirection(FModel.TargetPath, FModel.SourcePath, Success, ErrMsg, Info, FilesProcessed, TotalFiles);
          // 双向同步时，两个方向都检测删除
          DetectAndPropagateDeletes(FModel.SourcePath, FModel.TargetPath, Success, ErrMsg);
          DetectAndPropagateDeletes(FModel.TargetPath, FModel.SourcePath, Success, ErrMsg);
        end;
    end;
  end;
  
  // 清理过期的回收站文件
  CleanupRecycleBins;
  
  // 重试之前失败的文件
  try
    RetryFailedFiles;
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'SyncTaskExecutor.RetryFailedFiles');
  end;

  if Success then
    FModel.Status := ssCompleted
  else
    FModel.Status := ssError;

  if Assigned(FOnComplete) then FOnComplete(Success, ErrMsg);
end;

function TSyncTaskExecutor.IsWebDAVTarget: Boolean;
begin
  Result := IsWebDAVPath(FModel.TargetPath);
end;

procedure TSyncTaskExecutor.ExecuteWebDAVSync(var Success: Boolean; var ErrMsg: string);
var
  Config: TWebDAVConfig;
  Provider: TWebDAVSyncProvider;
  SyncResult: TWebDAVSyncResult;
  UserName, Password: string;
  RemotePath: string;
  Info: TSyncProgress;
begin
  Success := True;
  ErrMsg := '';
  
  Logger.LogInfo('SyncTaskExecutor', 'Starting WebDAV sync to: ' + FModel.TargetPath);
  
  // 配置 WebDAV 客户端
  Config := TWebDAVConfig.Default;
  Config.BaseURL := ExtractWebDAVBaseURL(FModel.TargetPath);
  Config.TimeoutSec := 30;
  
  // 获取保存的凭据
  if TfrmWebDAVCredential.GetWebDAVCredential(FModel.TargetPath, UserName, Password) then
  begin
    Config.Username := UserName;
    Config.Password := Password;
  end;
  
  // 提取远程路径
  RemotePath := ExtractWebDAVResourcePath(FModel.TargetPath);
  if RemotePath = '' then
    RemotePath := '/';
  
  Provider := TWebDAVSyncProvider.Create(Config);
  try
    // 设置进度回调 (TWebDAVSyncProgressEvent 签名)
    Provider.OnProgress := procedure(const CurrentFile: string; 
      FilesProcessed, TotalFiles: Integer;
      BytesTransferred, TotalBytes: Int64; var Cancel: Boolean)
    begin
      if Assigned(FOnProgress) then
      begin
        Info.CurrentFile := CurrentFile;
        Info.FilesProcessed := FilesProcessed;
        Info.BytesTransferred := BytesTransferred;
        if TotalFiles > 0 then
          Info.Percent := (FilesProcessed / TotalFiles) * 100
        else
          Info.Percent := 0;
        FOnProgress(Info);
      end;
    end;
    
    // 设置过滤模式
    if Assigned(FFilter) then
      Provider.IgnorePatterns := FFilter.GetIgnorePatterns;
    
    // 根据同步方向执行同步
    case FModel.SyncDirection of
      sdSourceToTarget:
        SyncResult := Provider.SyncLocalToRemote(FModel.SourcePath, RemotePath);
      sdTargetToSource:
        SyncResult := Provider.SyncRemoteToLocal(RemotePath, FModel.SourcePath);
      sdBidirectional:
        SyncResult := Provider.SyncBidirectional(FModel.SourcePath, RemotePath);
    else
      SyncResult := Provider.SyncLocalToRemote(FModel.SourcePath, RemotePath);
    end;
    
    Success := SyncResult.Success;
    if not Success then
      ErrMsg := SyncResult.ErrorMessage;
    
    Logger.LogInfo('SyncTaskExecutor', Format('WebDAV sync completed: %d uploaded, %d downloaded, %d errors',
      [SyncResult.FilesUploaded, SyncResult.FilesDownloaded, SyncResult.ErrorCount]));
      
  finally
    Provider.Free;
  end;
end;

end.
