unit uSyncTaskMonitor;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.Generics.Collections, Winapi.Windows,
  uFileSystemWatcher, uSyncTaskModel, uSyncFilter, uSyncTaskExecutor,
  uSyncDatabase;

type
  /// <summary>
  /// 同步任务监控器 - 负责实时文件监控和增量同步
  /// </summary>
  TSyncTaskMonitor = class
  private
    FModel: TSyncTaskModel;
    FFilter: TSyncFilter;
    FExecutor: TSyncTaskExecutor;
    FDatabase: TSyncDatabase;
    // 文件监控
    FWatcher: TFileSystemWatcher;
    FDebounceLock: TCriticalSection;
    FPendingChange: Boolean;
    FDebounceThread: TThread;
    FChangeBuffer: TList<TFileChange>;
    FActive: Boolean;
    
    procedure HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
    procedure HandleFsChangesInternal(const Changes: TArray<TFileChange>);
    procedure ExecuteIncremental(const Changes: TArray<TFileChange>);
  public
    constructor Create(AModel: TSyncTaskModel; AFilter: TSyncFilter;
      AExecutor: TSyncTaskExecutor; ADatabase: TSyncDatabase);
    destructor Destroy; override;
    
    /// <summary>
    /// 启动实时监控
    /// </summary>
    procedure Start;
    
    /// <summary>
    /// 停止实时监控
    /// </summary>
    procedure Stop;
    
    /// <summary>
    /// 监控是否活跃
    /// </summary>
    property Active: Boolean read FActive;
    
    property Model: TSyncTaskModel read FModel write FModel;
    property Filter: TSyncFilter read FFilter write FFilter;
    property Executor: TSyncTaskExecutor read FExecutor write FExecutor;
    property Database: TSyncDatabase read FDatabase write FDatabase;
  end;

implementation

{ TSyncTaskMonitor }

constructor TSyncTaskMonitor.Create(AModel: TSyncTaskModel; AFilter: TSyncFilter;
  AExecutor: TSyncTaskExecutor; ADatabase: TSyncDatabase);
begin
  inherited Create;
  FModel := AModel;
  FFilter := AFilter;
  FExecutor := AExecutor;
  FDatabase := ADatabase;
  FDebounceLock := TCriticalSection.Create;
  FChangeBuffer := TList<TFileChange>.Create;
  FActive := False;
end;

destructor TSyncTaskMonitor.Destroy;
begin
  try
    Stop;
  except end;
  FreeAndNil(FWatcher);
  FreeAndNil(FDebounceLock);
  FreeAndNil(FChangeBuffer);
  inherited;
end;

procedure TSyncTaskMonitor.Start;
begin
  if FActive then Exit;
  if not TDirectory.Exists(FModel.SourcePath) then Exit;
  
  if not Assigned(FWatcher) then
    FWatcher := TFileSystemWatcher.Create(nil);
  
  FWatcher.Path := FModel.SourcePath;
  FWatcher.Recursive := FModel.RealtimeRecursive;
  FWatcher.IntervalMs := FModel.RealtimeIntervalMs;
  FWatcher.Mode := FModel.WatchMode;
  FWatcher.OnChangeEvent := HandleFsChangesEvent;
  FWatcher.Start;
  FActive := True;
  FModel.Status := ssRunning;
end;

procedure TSyncTaskMonitor.Stop;
var
  T: TThread;
begin
  if not FActive then Exit;
  
  if Assigned(FWatcher) and FWatcher.Active then
    FWatcher.Stop;
  
  FActive := False;
  FModel.Status := ssIdle;
  
  // 若仍有防抖线程在等待，直接让其退出
  FDebounceLock.Enter;
  try
    T := FDebounceThread;
    FDebounceThread := nil;
  finally
    FDebounceLock.Leave;
  end;
  
  if Assigned(T) then
  begin
    FPendingChange := False;
    // 等待线程自然结束
    try
      T.WaitFor;
    except
    end;
  end;
end;

procedure TSyncTaskMonitor.HandleFsChangesEvent(Sender: TObject; const Changes: TArray<TFileChange>);
begin
  HandleFsChangesInternal(Changes);
end;

procedure TSyncTaskMonitor.HandleFsChangesInternal(const Changes: TArray<TFileChange>);
var
  C: TFileChange;
begin
  // 标记有新变更，交给防抖线程合并处理
  FDebounceLock.Enter;
  try
    // 缓存变化集
    for C in Changes do
      FChangeBuffer.Add(C);
    FPendingChange := True;
    
    if not Assigned(FDebounceThread) then
    begin
      FDebounceThread := TThread.CreateAnonymousThread(
        procedure
        var
          LocalPending: Boolean;
          LocalChanges: TArray<TFileChange>;
          I: Integer;
        begin
          while True do
          begin
            // 等待一段时间，若期间无新变更，则触发一次完整同步
            TThread.Sleep(FModel.DebounceIntervalMs);
            
            FDebounceLock.Enter;
            try
              LocalPending := FPendingChange;
              FPendingChange := False;
              if FChangeBuffer.Count > 0 then
              begin
                SetLength(LocalChanges, FChangeBuffer.Count);
                for I := 0 to FChangeBuffer.Count - 1 do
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
              else if Assigned(FExecutor) then
                FExecutor.Execute; // 容错：极少数情况下无变化集则执行一次完整同步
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

procedure TSyncTaskMonitor.ExecuteIncremental(const Changes: TArray<TFileChange>);
var
  SrcLower, SrcRootLower, Rel, Src, Dst, Dir: string;
  C: TFileChange;
begin
  if (FModel.SourcePath = '') or (FModel.TargetPath = '') then Exit;
  if not Assigned(FExecutor) then Exit;
  
  SrcRootLower := FModel.SourcePath.ToLower;
  
  if Assigned(FFilter) then
    FFilter.ParseRules(FModel.FilterRules);
  
  for C in Changes do
  begin
    SrcLower := C.Path.ToLower;
    // 计算相对路径（基于小写比较）
    if SrcLower.StartsWith(SrcRootLower) then
    begin
      Rel := Copy(SrcLower, Length(SrcRootLower) + 1, MaxInt);
      while (Length(Rel) > 0) and ((Rel[1] = '\') or (Rel[1] = '/')) do
        Rel := Copy(Rel, 2, MaxInt);
      // 尽力还原实际大小写路径
      Src := C.Path;
      Dst := TPath.Combine(FModel.TargetPath, Rel);
      
      if (C.Action <> faDeleted) and Assigned(FFilter) and FFilter.ShouldIgnore(Src) then
        Continue;
        
      case C.Action of
        faAdded, faModified:
        begin
          Dir := TPath.GetDirectoryName(Dst);
          if (Dir <> '') and (not TDirectory.Exists(Dir)) then
            TDirectory.CreateDirectory(Dir);
          if TFile.Exists(Src) then
            FExecutor.SafeCopyWithRetry(Src, Dst);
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
  
  // 增量完成回调
  if Assigned(FExecutor.OnComplete) then
    FExecutor.OnComplete(True, 'Task [' + FModel.Name + '] incremental sync done');
end;

end.
