unit uFileCopyUtils;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.Generics.Collections, System.Threading, Winapi.Windows,
  uLogger, uAppConfig, uExceptionHandler,
  DeepBase.i18n;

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
    
    function CopyFileChunked(const Src, Dst: string): TFileCopyResult;
    function CopyWithRetry(const Src, Dst: string): TFileCopyResult;
  public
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

// 便捷函数
function QuickCopyFile(const Src, Dst: string; 
  OnProgress: TFileCopyProgress = nil): Boolean;

function QuickCopyFiles(const Files: TArray<TPair<string, string>>;
  MaxParallel: Integer = 4; OnProgress: TFileCopyProgress = nil): TBatchCopyResult;

function QuickCopyFileAsync(const Src, Dst: string;
  OnCompleted: TProc<TFileCopyResult> = nil; CallbackOnMainThread: Boolean = True): ITask;

implementation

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
begin
  SrcTime := 0;  // 避免编译器警告
  Result.Success := False;
  Result.SourcePath := Src;
  Result.DestPath := Dst;
  Result.BytesCopied := 0;
  Result.ElapsedMs := 0;
  Result.ErrorMessage := '';
  
  StartTick := GetTickCount64;
  Cancel := False;
  
  // 检查源文件
  if not System.IOUtils.TFile.Exists(Src) then
  begin
    Result.ErrorMessage := T('FileCopy.SourceNotExist');
    Exit;
  end;
  
  // 创建目标目录
  DstDir := TPath.GetDirectoryName(Dst);
  if (DstDir <> '') and not TDirectory.Exists(DstDir) then
  begin
    try
      TDirectory.CreateDirectory(DstDir);
    except
      on E: Exception do
      begin
        Result.ErrorMessage := ExceptionHandler.GetUserMessage(E);
        ExceptionHandler.Handle(E, 'FileCopy.CreateDir:' + DstDir);
        Exit;
      end;
    end;
  end;
  
  // 检查是否覆盖
  if System.IOUtils.TFile.Exists(Dst) and not FOptions.OverwriteExisting then
  begin
    Result.ErrorMessage := T('FileCopy.DestExists');
    Exit;
  end;
  
  try
    // 打开源文件
    SrcStream := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
    try
      TotalBytes := SrcStream.Size;
      BytesCopied := 0;
      
      // 保存源文件时间戳
      if FOptions.PreserveTimestamp then
        SrcTime := System.IOUtils.TFile.GetLastWriteTime(Src);
      
      // 创建目标文件
      DstStream := TFileStream.Create(Dst, fmCreate);
      try
        SetLength(Buffer, FOptions.BufferSize);
        
        repeat
          // 检查取消
          if IsCancelled then
          begin
            Result.ErrorMessage := T('FileCopy.Cancelled');
            // 清理部分写入的目标文件
            DstStream.Free;
            DstStream := nil;
            try
              if System.IOUtils.TFile.Exists(Dst) then
                System.IOUtils.TFile.Delete(Dst);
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
                Result.ErrorMessage := T('FileCopy.Cancelled');
                // 清理部分写入的目标文件
                DstStream.Free;
                DstStream := nil;
                try
                  if System.IOUtils.TFile.Exists(Dst) then
                    System.IOUtils.TFile.Delete(Dst);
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
      if FOptions.PreserveTimestamp then
        System.IOUtils.TFile.SetLastWriteTime(Dst, SrcTime);
      
      Result.Success := True;
    finally
      SrcStream.Free;
    end;
  except
    on E: Exception do
    begin
      Result.ErrorMessage := ExceptionHandler.GetUserMessage(E);
      ExceptionHandler.Handle(E, 'FileCopy.CopyChunked:' + Src);
      // 清理失败的目标文件
      if System.IOUtils.TFile.Exists(Dst) then
      begin
        try
          System.IOUtils.TFile.Delete(Dst);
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
begin
  for I := 0 to FOptions.RetryCount - 1 do
  begin
    Result := CopyFileChunked(Src, Dst);
    
    if Result.Success or IsCancelled then
      Exit;
    
    // 最后一次不等待
    if I < FOptions.RetryCount - 1 then
    begin
      Logger.LogWarning('FileCopy', TFmt('FileCopy.RetryWarnFmt',
        [ExtractFileName(Src), FOptions.RetryDelayMs div 1000, I + 1, FOptions.RetryCount, Result.ErrorMessage]));
      TThread.Sleep(FOptions.RetryDelayMs);
    end;
  end;
  
  Logger.LogError('FileCopy', TFmt('FileCopy.RetryExhaustedFmt', [Src, Result.ErrorMessage]));
end;

function TFileCopier.CopyFile(const Src, Dst: string): TFileCopyResult;
begin
  Result := CopyWithRetry(Src, Dst);
  
  if Result.Success then
    Logger.LogDebug('FileCopy', TFmt('FileCopy.CopySuccessFmt',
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
          TThread.Queue(nil,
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
  
  Logger.LogInfo('FileCopy', TFmt('FileCopy.BatchCopyDoneFmt',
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
          TThread.Queue(nil,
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
