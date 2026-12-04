unit uFileCopyUtils;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.Generics.Collections, System.Threading, Winapi.Windows,
  uLogger, uAppConfig, uExceptionHandler,
  DeepBase.i18n, uI18nText;

type
  // 复制进度回调
  TFileCopyProgress = reference to procedure(const FileName: string;
    BytesCopied, TotalBytes: Int64; var Cancel: Boolean);

  // 复制结果
  TFileCopyResult = record
    Success: Boolean;
    SourcePath: string;
    DestPath: string;
    BytesCopied: Int64;
    ElapsedMs: Int64;
    ErrorMessage: string;
    IsPermanentFailure: Boolean;
    ErrorCode: Cardinal;
  end;

  // 批量复制结果
  TBatchCopyResult = record
    TotalFiles: Integer;
    SuccessCount: Integer;
    FailedCount: Integer;
    TotalBytes: Int64;
    ElapsedMs: Int64;
    FailedFiles: TArray<TFileCopyResult>;
  end;

  // 复制选项
  TFileCopyOptions = record
    BufferSize: Integer;       // 缓冲区大小（默认 1MB）
    MaxParallel: Integer;      // 最大并行数（默认 4）
    RetryCount: Integer;       // 重试次数（默认 3）
    RetryDelayMs: Integer;     // 重试延迟（默认 1000ms）
    PreserveTimestamp: Boolean; // 保留时间戳（默认 True）
    OverwriteExisting: Boolean; // 覆盖已存在文件（默认 True）
    AsyncEnabled: Boolean;      // 是否启用异步复制（默认 False）
    CallbackOnMainThread: Boolean; // 回调是否在主线程触发（默认 True）
    SpeedLimitKBps: Integer;   // 速度限制 KB/s（0 = 无限制）
    class function Default: TFileCopyOptions; static;
  end;

  // 高性能文件复制器
  TFileCopier = class
  private
    FOptions: TFileCopyOptions;
    FOnProgress: TFileCopyProgress;
    FLock: TCriticalSection;
    FCancelled: Boolean;
    
    function CopyWithRetry(const Src, Dst: string): TFileCopyResult;
  public
    // Exposed so tests can exercise the chunked copy path directly; no behavior change.
    function CopyFileChunked(const Src, Dst: string): TFileCopyResult;
    constructor Create; overload;
    constructor Create(const AOptions: TFileCopyOptions); overload;
    destructor Destroy; override;
    
    // 单文件复制
    function CopyFile(const Src, Dst: string): TFileCopyResult;

    // 单文件复制（异步）
    function CopyFileAsync(const Src, Dst: string;
      const OnCompleted: TProc<TFileCopyResult> = nil): ITask;
    
    // 批量复制（并行）
    function CopyFiles(const Files: TArray<TPair<string, string>>): TBatchCopyResult;
    
    // 取消复制
    procedure Cancel;
    function IsCancelled: Boolean;
    procedure Reset;
    
    property Options: TFileCopyOptions read FOptions write FOptions;
    property OnProgress: TFileCopyProgress read FOnProgress write FOnProgress;
  end;

const
  MAX_EXTENDED_PATH_LENGTH = 32767;
  ERR_PATH_TOO_LONG = 'ERR_PATH_TOO_LONG';

// 长路径与错误分类公共函数 (WO-20260921-0274 D1/D2)
function ToLongPath(const APath: string): string;
function EnsureDirectoryExists(const ADirPath: string): Boolean;
function IsPermanentWin32Error(ErrorCode: Cardinal): Boolean;
function IsPermanentCopyException(E: Exception): Boolean;

// 便捷函数
function QuickCopyFile(const Src, Dst: string; 
  OnProgress: TFileCopyProgress = nil): Boolean;

function QuickCopyFiles(const Files: TArray<TPair<string, string>>;
  MaxParallel: Integer = 4; OnProgress: TFileCopyProgress = nil): TBatchCopyResult;

function QuickCopyFileAsync(const Src, Dst: string;
  OnCompleted: TProc<TFileCopyResult> = nil; CallbackOnMainThread: Boolean = True): ITask;

implementation

function ToLongPath(const APath: string): string;
var
  Normalized: string;
begin
  if APath = '' then
    Exit('');

  Normalized := Trim(APath);
  Normalized := StringReplace(Normalized, '/', '\', [rfReplaceAll]);

  // 已有 extended-length 前缀 (\\?\ 或 \\.\)
  if (Length(Normalized) >= 4) and
     (Normalized[1] = '\') and (Normalized[2] = '\') and
     ((Normalized[3] = '?') or (Normalized[3] = '.')) and
     (Normalized[4] = '\') then
  begin
    if Length(Normalized) > MAX_EXTENDED_PATH_LENGTH then
      raise EPathTooLongException.Create(ERR_PATH_TOO_LONG + ': ' + APath);
    Exit(Normalized);
  end;

  // 展开相对路径与 . / .. 节点 (Win32 \\?\ 前缀下会禁用点号折叠语义，必须先规范化)
  Normalized := ExpandFileName(Normalized);

  // UNC 路径：\\server\share -> \\?\UNC\server\share
  if (Length(Normalized) >= 2) and (Normalized[1] = '\') and (Normalized[2] = '\') then
    Normalized := '\\?\UNC\' + Copy(Normalized, 3, Length(Normalized) - 2)
  // 本地盘符：C:\path -> \\?\C:\path
  else if (Length(Normalized) >= 2) and (Normalized[2] = ':') then
    Normalized := '\\?\' + Normalized;

  if Length(Normalized) > MAX_EXTENDED_PATH_LENGTH then
    raise EPathTooLongException.Create(ERR_PATH_TOO_LONG + ': ' + APath);

  Result := Normalized;
end;

function EnsureDirectoryExists(const ADirPath: string): Boolean;
var
  LongDir: string;
begin
  if Trim(ADirPath) = '' then
    Exit(True);

  try
    LongDir := ToLongPath(ADirPath);
    if DirectoryExists(LongDir) then
      Exit(True);
    Result := ForceDirectories(LongDir);
  except
    Result := False;
  end;
end;

function IsPermanentWin32Error(ErrorCode: Cardinal): Boolean;
begin
  case ErrorCode of
    ERROR_FILE_NOT_FOUND,       // 2: 源文件不存在
    ERROR_PATH_NOT_FOUND,       // 3: 路径不存在且无法创建
    ERROR_ACCESS_DENIED,        // 5: 权限拒绝 (只读目标、目录占用)
    ERROR_INVALID_NAME,         // 123: 路径包含非法字符
    ERROR_DIR_NOT_EMPTY,        // 145: 无法覆盖目录
    ERROR_BAD_PATHNAME,         // 161: 格式不合法
    ERROR_FILENAME_EXCED_RANGE, // 206: 超出 MAX_PATH 且无法解析
    ERROR_DIRECTORY,            // 267: 目录名称无效
    ERROR_DISK_FULL,            // 112: 磁盘已满
    ERROR_HANDLE_DISK_FULL,     // 39: 磁盘空间已耗尽
    ERROR_NOT_SUPPORTED,        // 50: 文件系统不支持
    ERROR_INVALID_PARAMETER:    // 87: 无效参数
      Result := True;
  else
    Result := False;
  end;
end;

function IsPermanentCopyException(E: Exception): Boolean;
var
  Msg: string;
  LastErr: Cardinal;
begin
  if (E is EPathTooLongException) then
    Exit(True);

  if (E is EOSError) then
  begin
    if IsPermanentWin32Error(EOSError(E).ErrorCode) then
      Exit(True);
  end;

  if (E is EInOutError) then
  begin
    if IsPermanentWin32Error(EInOutError(E).ErrorCode) then
      Exit(True);
  end;

  Msg := E.Message;
  if Pos(ERR_PATH_TOO_LONG, Msg) > 0 then
    Exit(True);

  LastErr := GetLastError;
  if (LastErr <> 0) and IsPermanentWin32Error(LastErr) then
    Exit(True);

  if (E is EFCreateError) or (E is EFOpenError) then
  begin
    if (Pos('Cannot create file', Msg) > 0) or (Pos('无法创建文件', Msg) > 0) then
    begin
      if (LastErr = ERROR_DISK_FULL) or (LastErr = ERROR_HANDLE_DISK_FULL) or
         (LastErr = ERROR_INVALID_NAME) or (LastErr = ERROR_FILENAME_EXCED_RANGE) or
         (LastErr = ERROR_PATH_NOT_FOUND) or (LastErr = ERROR_DIRECTORY) or
         (LastErr = ERROR_ACCESS_DENIED) then
        Exit(True);
    end;
  end;

  Result := False;
end;

{ TFileCopyOptions }

class function TFileCopyOptions.Default: TFileCopyOptions;
begin
  // Read default values from AppConfig
  Result.BufferSize := AppConfig.FileCopy.BufferSize;
  Result.MaxParallel := AppConfig.FileCopy.MaxParallel;
  Result.RetryCount := AppConfig.FileCopy.RetryCount;
  Result.RetryDelayMs := AppConfig.FileCopy.RetryDelayMs;
  Result.PreserveTimestamp := True;
  Result.OverwriteExisting := True;
  Result.AsyncEnabled := False;
  Result.CallbackOnMainThread := True;
  Result.SpeedLimitKBps := 0; // 默认无限制
end;

{ TFileCopier }

constructor TFileCopier.Create;
begin
  Create(TFileCopyOptions.Default);
end;

constructor TFileCopier.Create(const AOptions: TFileCopyOptions);
begin
  inherited Create;
  FOptions := AOptions;
  FLock := TCriticalSection.Create;
  FCancelled := False;
end;

destructor TFileCopier.Destroy;
begin
  FreeAndNil(FLock);
  inherited;
end;

procedure TFileCopier.Cancel;
begin
  FLock.Enter;
  try
    FCancelled := True;
  finally
    FLock.Leave;
  end;
end;

function TFileCopier.IsCancelled: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

procedure TFileCopier.Reset;
begin
  FLock.Enter;
  try
    FCancelled := False;
  finally
    FLock.Leave;
  end;
end;

function TFileCopier.CopyFileChunked(const Src, Dst: string): TFileCopyResult;
var
  SrcStream, DstStream: TFileStream;
  Buffer: TBytes;
  BytesRead: Integer;
  TotalBytes, BytesCopied: Int64;
  DstDir: string;
  SrcTime: TDateTime;
  Cancel: Boolean;
  StartTick: UInt64;
  LongSrc, LongDst: string;
begin
  SrcTime := 0;  // 避免编译器警告
  Result.Success := False;
  Result.SourcePath := Src;
  Result.DestPath := Dst;
  Result.BytesCopied := 0;
  Result.ElapsedMs := 0;
  Result.ErrorMessage := '';
  Result.IsPermanentFailure := False;
  Result.ErrorCode := 0;
  
  StartTick := GetTickCount64;
  Cancel := False;
  
  // 转换长路径并校验（WO-20260921-0274 D1）
  try
    LongSrc := ToLongPath(Src);
    LongDst := ToLongPath(Dst);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := ExceptionHandler.GetUserMessage(E);
      Result.IsPermanentFailure := True;
      Result.ElapsedMs := GetTickCount64 - StartTick;
      Exit;
    end;
  end;

  // 检查源文件是否存在
  if not FileExists(LongSrc) then
  begin
    // 调用点自带默认值：Agent 侧 i18n 未命中时必须回落到可读文本，
    // 不得把 FileCopy.SourceNotExist 这类裸资源键写进 history.error_message。
    Result.ErrorMessage := Tr('FileCopy.SourceNotExist', '源文件不存在');
    Result.IsPermanentFailure := True; // 源文件缺失不可通过重试自愈
    Result.ElapsedMs := GetTickCount64 - StartTick;
    Exit;
  end;
  
  // 创建目标目录
  DstDir := ExtractFilePath(Dst);
  if (DstDir <> '') and not EnsureDirectoryExists(DstDir) then
  begin
    var LastErr := GetLastError;
    Result.ErrorCode := LastErr;
    Result.ErrorMessage := SysErrorMessage(LastErr);
    Result.IsPermanentFailure := IsPermanentWin32Error(LastErr);
    ExceptionHandler.Handle(Exception.Create(Result.ErrorMessage), 'FileCopy.CreateDir:' + DstDir);
    Result.ElapsedMs := GetTickCount64 - StartTick;
    Exit;
  end;
  
  // 检查是否覆盖
  if FileExists(LongDst) and not FOptions.OverwriteExisting then
  begin
    Result.ErrorMessage := Tr('FileCopy.DestExists', '目标文件已存在');
    Result.IsPermanentFailure := True;
    Result.ElapsedMs := GetTickCount64 - StartTick;
    Exit;
  end;
  
  try
    // 打开源文件
    SrcStream := TFileStream.Create(LongSrc, fmOpenRead or fmShareDenyNone);
    try
      TotalBytes := SrcStream.Size;
      BytesCopied := 0;
      
      // 保存源文件时间戳
      if FOptions.PreserveTimestamp then
      begin
        try
          SrcTime := System.IOUtils.TFile.GetLastWriteTime(LongSrc);
        except
          SrcTime := 0;
        end;
      end;
      
      // 创建目标文件（使用长路径前缀绕过 MAX_PATH 限制）
      DstStream := TFileStream.Create(LongDst, fmCreate);
      try
        SetLength(Buffer, FOptions.BufferSize);
        
        repeat
          // 检查取消
          if IsCancelled then
          begin
            Result.ErrorMessage := Tr('FileCopy.Cancelled', '用户取消');
            // 清理部分写入的目标文件
            DstStream.Free;
            DstStream := nil;
            try
              if FileExists(LongDst) then
                DeleteFile(PChar(LongDst));
            except
            end;
            Exit;
          end;
          
          // 读取数据块
          BytesRead := SrcStream.Read(Buffer[0], FOptions.BufferSize);
          if BytesRead > 0 then
          begin
            // 写入数据块
            DstStream.Write(Buffer[0], BytesRead);
            Inc(BytesCopied, BytesRead);
            
            // 限速处理
            if FOptions.SpeedLimitKBps > 0 then
            begin
              var ExpectedMs: Int64 := (BytesCopied * 1000) div (FOptions.SpeedLimitKBps * 1024);
              var ElapsedMs: Int64 := GetTickCount64 - StartTick;
              if ExpectedMs > ElapsedMs then
                Sleep(ExpectedMs - ElapsedMs);
            end;
            
            // 进度回调
            if Assigned(FOnProgress) then
            begin
              FOnProgress(Src, BytesCopied, TotalBytes, Cancel);
              if Cancel then
              begin
                Result.ErrorMessage := Tr('FileCopy.Cancelled', '用户取消');
                // 清理部分写入的目标文件
                DstStream.Free;
                DstStream := nil;
                try
                  if FileExists(LongDst) then
                    DeleteFile(PChar(LongDst));
                except
                end;
                Exit;
              end;
            end;
          end;
        until BytesRead = 0;
        
        Result.BytesCopied := BytesCopied;
      finally
        DstStream.Free;
      end;
      
      // 恢复时间戳
      if FOptions.PreserveTimestamp and (SrcTime > 0) then
      begin
        try
          System.IOUtils.TFile.SetLastWriteTime(LongDst, SrcTime);
        except
        end;
      end;
      
      Result.Success := True;
    finally
      SrcStream.Free;
    end;
  except
    on E: Exception do
    begin
      Result.ErrorCode := GetLastError;
      Result.ErrorMessage := ExceptionHandler.GetUserMessage(E);
      Result.IsPermanentFailure := IsPermanentCopyException(E);
      ExceptionHandler.Handle(E, 'FileCopy.CopyChunked:' + Src);
      // 清理失败的目标文件
      if FileExists(LongDst) then
      begin
        try
          DeleteFile(PChar(LongDst));
        except
          on E2: Exception do
            ExceptionHandler.Handle(E2, 'FileCopy.CleanupFailed:' + Dst);
        end;
      end;
    end;
  end;
  
  Result.ElapsedMs := GetTickCount64 - StartTick;
end;

function TFileCopier.CopyWithRetry(const Src, Dst: string): TFileCopyResult;
var
  I: Integer;
  Waited: Integer;
begin
  for I := 0 to FOptions.RetryCount - 1 do
  begin
    Result := CopyFileChunked(Src, Dst);

    // 熔断守卫：成功、已取消、或判定为永久性错误时立即终止重试 (WO-20260921-0274 D2)
    if Result.Success or IsCancelled or Result.IsPermanentFailure then
      Break;

    // 瞬态错误延迟重试（最后一次不等待）
    if I < FOptions.RetryCount - 1 then
    begin
      Logger.LogWarning('FileCopy', TrFmt('FileCopy.RetryWarnFmt',
        '复制失败 [%s]，%d 秒后重试 (%d/%d): %s',
        [ExtractFileName(Src), FOptions.RetryDelayMs div 1000, I + 1, FOptions.RetryCount, Result.ErrorMessage]));
      // 分片睡眠：同步引擎在取消任务时只做有界等待，整段 Sleep 会让它等到超时，
      // 进而把"停止/删除任务"拖成数秒级的卡顿
      Waited := 0;
      while (Waited < FOptions.RetryDelayMs) and not IsCancelled do
      begin
        TThread.Sleep(100);
        Inc(Waited, 100);
      end;
      if IsCancelled then
        Break;
    end;
  end;
  
  if not Result.Success and not IsCancelled then
  begin
    if Result.IsPermanentFailure then
      Logger.LogError('FileCopy', Format('Permanent failure copying [%s] -> [%s]: %s (no retry)',
        [ExtractFileName(Src), ExtractFileName(Dst), Result.ErrorMessage]))
    else
      Logger.LogError('FileCopy', TrFmt('FileCopy.RetryExhaustedFmt',
        '复制失败，已耗尽重试次数 [%s]: %s', [Src, Result.ErrorMessage]));
  end;
end;

function TFileCopier.CopyFile(const Src, Dst: string): TFileCopyResult;
begin
  Result := CopyWithRetry(Src, Dst);
  
  if Result.Success then
    Logger.LogDebug('FileCopy', TrFmt('FileCopy.CopySuccessFmt',
      '复制成功 [%s] -> [%s]，%d 字节，耗时 %d ms',
      [ExtractFileName(Src), ExtractFileName(Dst), Result.BytesCopied, Result.ElapsedMs]));
end;

function TFileCopier.CopyFileAsync(const Src, Dst: string;
  const OnCompleted: TProc<TFileCopyResult>): ITask;
begin
  Result := TTask.Run(
    procedure
    var
      R: TFileCopyResult;
    begin
      R := CopyWithRetry(Src, Dst);
      if Assigned(OnCompleted) then
      begin
        if FOptions.CallbackOnMainThread then
          TThread.ForceQueue(nil,
            procedure
            begin
              OnCompleted(R);
            end)
        else
          OnCompleted(R);
      end;
    end);
end;

function TFileCopier.CopyFiles(const Files: TArray<TPair<string, string>>): TBatchCopyResult;
var
  StartTick: UInt64;
  FailedList: TList<TFileCopyResult>;
  Lock: TCriticalSection;
  SuccessCount, FailedCount: Integer;
  TotalBytesCopied: Int64;
begin
  StartTick := GetTickCount64;
  Result.TotalFiles := Length(Files);
  Result.SuccessCount := 0;
  Result.FailedCount := 0;
  Result.TotalBytes := 0;
  
  if Length(Files) = 0 then
  begin
    Result.ElapsedMs := 0;
    SetLength(Result.FailedFiles, 0);
    Exit;
  end;
  
  FailedList := TList<TFileCopyResult>.Create;
  Lock := TCriticalSection.Create;
  try
    SuccessCount := 0;
    FailedCount := 0;
    TotalBytesCopied := 0;
    
    // 使用并行循环（通过 TThreadPool 限制最大并行数）
    var Pool := TThreadPool.Create;
    try
      Pool.SetMaxWorkerThreads(FOptions.MaxParallel);
      
      TParallel.For(0, High(Files),
        procedure(Index: Integer)
        var
          CopyResult: TFileCopyResult;
          LocalCopier: TFileCopier;
        begin
          if IsCancelled then Exit;
          
          // 每个线程创建自己的 copier 实例（避免共享状态）
          LocalCopier := TFileCopier.Create(FOptions);
          try
            LocalCopier.FOnProgress := nil; // 并行时不回调进度
            CopyResult := LocalCopier.CopyWithRetry(Files[Index].Key, Files[Index].Value);
          finally
            LocalCopier.Free;
          end;
          
          Lock.Enter;
          try
            if CopyResult.Success then
            begin
              Inc(SuccessCount);
              Inc(TotalBytesCopied, CopyResult.BytesCopied);
            end
            else
            begin
              Inc(FailedCount);
              FailedList.Add(CopyResult);
            end;
          finally
            Lock.Leave;
          end;
        end, Pool);
    finally
      Pool.Free;
    end;
    
    Result.SuccessCount := SuccessCount;
    Result.FailedCount := FailedCount;
    Result.TotalBytes := TotalBytesCopied;
    Result.FailedFiles := FailedList.ToArray;
  finally
    Lock.Free;
    FailedList.Free;
  end;
  
  Result.ElapsedMs := GetTickCount64 - StartTick;
  
  Logger.LogInfo('FileCopy', TrFmt('FileCopy.BatchCopyDoneFmt',
    '批量复制完成：成功 %d，失败 %d，总计 %d 字节，耗时 %d ms',
    [Result.SuccessCount, Result.FailedCount, Result.TotalBytes, Result.ElapsedMs]));
end;

{ 便捷函数 }

function QuickCopyFile(const Src, Dst: string;
  OnProgress: TFileCopyProgress): Boolean;
var
  Copier: TFileCopier;
  R: TFileCopyResult;
begin
  Copier := TFileCopier.Create;
  try
    Copier.OnProgress := OnProgress;
    R := Copier.CopyFile(Src, Dst);
    Result := R.Success;
  finally
    Copier.Free;
  end;
end;

function QuickCopyFiles(const Files: TArray<TPair<string, string>>;
  MaxParallel: Integer; OnProgress: TFileCopyProgress): TBatchCopyResult;
var
  Copier: TFileCopier;
  Opts: TFileCopyOptions;
begin
  Opts := TFileCopyOptions.Default;
  Opts.MaxParallel := MaxParallel;
  
  Copier := TFileCopier.Create(Opts);
  try
    Copier.OnProgress := OnProgress;
    Result := Copier.CopyFiles(Files);
  finally
    Copier.Free;
  end;
end;

function QuickCopyFileAsync(const Src, Dst: string;
  OnCompleted: TProc<TFileCopyResult>; CallbackOnMainThread: Boolean): ITask;
begin
  Result := TTask.Run(
    procedure
    var
      Copier: TFileCopier;
      Opts: TFileCopyOptions;
      R: TFileCopyResult;
    begin
      Opts := TFileCopyOptions.Default;
      Opts.CallbackOnMainThread := CallbackOnMainThread;
      Copier := TFileCopier.Create(Opts);
      try
        R := Copier.CopyWithRetry(Src, Dst);
      finally
        Copier.Free;
      end;
      if Assigned(OnCompleted) then
      begin
        if Opts.CallbackOnMainThread then
          TThread.ForceQueue(nil,
            procedure
            begin
              OnCompleted(R);
            end)
        else
          OnCompleted(R);
      end;
    end);
end;

end.
