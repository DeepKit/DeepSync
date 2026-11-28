unit uFileSystemWatcher;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections,
  System.IOUtils, System.SyncObjs, uLogger, uNativeFileWatcher, uFastFileEnumerator;

type
  TFileAction = (faAdded, faModified, faDeleted, faRenamed);
  TWatchMode = (wmPolling, wmNative);

  TFileChange = record
    Path: string;
    Action: TFileAction;
  end;

  TFileChangeEvent = procedure(Sender: TObject; const Changes: TArray<TFileChange>) of object;
  TWatcherStateMessageEvent = procedure(Sender: TObject; const AMessage: string) of object;

  // 快照项：包含哈希值和原始路径
  TSnapshotItem = record
    Hash: Int64;         // 时间戳+大小的哈希
    OriginalPath: string; // 保留原始大小写的路径
  end;

  TFileSystemWatcher = class(TComponent)
  private
    FPath: string;
    FRecursive: Boolean;
    FOnChange: TProc<TArray<TFileChange>>;
    FOnChangeEvent: TFileChangeEvent;
    FActive: Boolean;
    FThread: TThread;
    FStopEvent: TEvent;
    FSnapshot: TDictionary<string, TSnapshotItem>; // lowerKey -> item
    FLock: TCriticalSection;
    FIntervalMs: Cardinal;
    FMode: TWatchMode;
    FNativeWatcher: TNativeFileWatcher;
    FIgnorePatterns: TArray<string>;
    FEffectiveMode: TWatchMode;
    FLastEventAt: TDateTime;
    FLastError: string;
    FNativeRestartCount: Integer;
    FOnStateMessageEvent: TWatcherStateMessageEvent;
    FThreadOutlivedDestroy: Boolean;
    function TakeSnapshot: TDictionary<string, TSnapshotItem>;
    procedure DiffAndNotify(const OldSnap, NewSnap: TDictionary<string, TSnapshotItem>);
    procedure RunPolling;
    procedure RunNative;
    procedure OnNativeChange(const AChanges: TArray<TNativeFileChange>);
    procedure EmitStateMessage(const AMessage: string);
    procedure SetLastError(const AMessage: string);
    function SnapshotShouldIgnore(const APath: string): Boolean;
    procedure PreparePollingSnapshot;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure FreeInstance; override;
    class function RetainedInstanceCount: Integer; static;
    procedure MarkWatchThreadOutlivedDestroyForTest;
    procedure Start;
    procedure Stop;
    property Path: string read FPath write FPath;
    property Recursive: Boolean read FRecursive write FRecursive;
    property Active: Boolean read FActive;
    property OnChange: TProc<TArray<TFileChange>> read FOnChange write FOnChange;
    property OnChangeEvent: TFileChangeEvent read FOnChangeEvent write FOnChangeEvent;
    property OnStateMessageEvent: TWatcherStateMessageEvent read FOnStateMessageEvent write FOnStateMessageEvent;
    property IntervalMs: Cardinal read FIntervalMs write FIntervalMs;
    property IgnorePatterns: TArray<string> read FIgnorePatterns write FIgnorePatterns;
    property Mode: TWatchMode read FMode write FMode;
    property EffectiveMode: TWatchMode read FEffectiveMode;
    property LastEventAt: TDateTime read FLastEventAt;
    property LastError: string read FLastError;
    property NativeRestartCount: Integer read FNativeRestartCount;
  end;

implementation

uses
  uFileScanner;

var
  GRetainedWatcherInstanceCount: Integer = 0;

constructor TFileSystemWatcher.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRecursive := True;
  FActive := False;
  FIntervalMs := 500;
  FMode := wmPolling;
  FEffectiveMode := wmPolling;
  FLastEventAt := 0;
  FLastError := '';
  FNativeRestartCount := 0;
  FThreadOutlivedDestroy := False;
  SetLength(FIgnorePatterns, 0);
  FStopEvent := TEvent.Create(nil, True, False, '');
  FSnapshot := TDictionary<string, TSnapshotItem>.Create;
  FLock := TCriticalSection.Create;
  FNativeWatcher := TNativeFileWatcher.Create;
end;

class function TFileSystemWatcher.RetainedInstanceCount: Integer;
begin
  Result := GRetainedWatcherInstanceCount;
end;

procedure TFileSystemWatcher.MarkWatchThreadOutlivedDestroyForTest;
begin
  FThreadOutlivedDestroy := True;
end;

procedure TFileSystemWatcher.FreeInstance;
begin
  if FThreadOutlivedDestroy then
  begin
    Inc(GRetainedWatcherInstanceCount);
    try
      Logger.LogError('FileSystemWatcher', Format(
        'FreeInstance: instance retained because the watch thread outlived Destroy (path %s)',
        [FPath]));
    except
    end;
    Exit;
  end;
  inherited;
end;

destructor TFileSystemWatcher.Destroy;
const
  DESTROY_JOIN_MS = 2000;
var
  ThreadRef: TThread;
begin
  Stop;
  // Stop 超时留下的 FActive=False 但 FThread<>nil 场景：再给一次有界回收，
  // 仍不退就让实例存活，避免线程继续访问 FStopEvent/FLock/FSnapshot 造成 UAF。
  ThreadRef := FThread;
  FThread := nil;
  if Assigned(ThreadRef) then
  begin
    if WaitForSingleObject(ThreadRef.Handle, DESTROY_JOIN_MS) = WAIT_OBJECT_0 then
      ThreadRef.Free
    else
    begin
      FThread := ThreadRef;
      FThreadOutlivedDestroy := True;
      try
        Logger.LogError('FileSystemWatcher', Format(
          'Destroy: watch thread for %s still alive after %d ms; retaining instance',
          [FPath, DESTROY_JOIN_MS]));
      except
      end;
    end;
  end;

  if FThreadOutlivedDestroy then
  begin
    inherited Destroy;
    Exit;
  end;

  FreeAndNil(FNativeWatcher);
  FreeAndNil(FLock);
  FreeAndNil(FSnapshot);
  FreeAndNil(FStopEvent);
  inherited Destroy;
end;

function GetUtcTicks(const DT: TDateTime): Int64;
const
  UnixStartDate: TDateTime = 25569.0; // 1970-01-01
begin
  Result := Trunc((DT - UnixStartDate) * 24 * 60 * 60 * 1000); // ms
end;

procedure TFileSystemWatcher.EmitStateMessage(const AMessage: string);
begin
  if Assigned(FOnStateMessageEvent) and (Trim(AMessage) <> '') then
    FOnStateMessageEvent(Self, AMessage);
end;

procedure TFileSystemWatcher.SetLastError(const AMessage: string);
begin
  FLastError := Trim(AMessage);
end;

function TFileSystemWatcher.SnapshotShouldIgnore(const APath: string): Boolean;
begin
  Result := TFileScanner.PathMatchesIgnorePatterns(APath, FIgnorePatterns);
end;

procedure TFileSystemWatcher.PreparePollingSnapshot;
begin
  FEffectiveMode := wmPolling;
  FLock.Enter;
  try
    FreeAndNil(FSnapshot);
    FSnapshot := TakeSnapshot;
  finally
    FLock.Leave;
  end;
end;

function TFileSystemWatcher.TakeSnapshot: TDictionary<string, TSnapshotItem>;
var
  PendingDirs: TList<string>;
  SearchRec: TSearchRec;
  CurrentDir: string;
  FullPath: string;
  SearchPath: string;
  Key: string;
  Item: TSnapshotItem;

  function StopRequested: Boolean;
  begin
    Result := (not FActive) or (Assigned(FStopEvent) and (FStopEvent.WaitFor(0) = wrSignaled));
  end;

  function BuildSearchPath(const Dir: string): string;
  begin
    if (Dir <> '') and not Dir.EndsWith('\') then
      Result := Dir + '\*'
    else
      Result := Dir + '*';
  end;

  function CombinePath(const Dir, Name: string): string;
  begin
    if Dir.EndsWith('\') then
      Result := Dir + Name
    else
      Result := Dir + '\' + Name;
  end;

begin
  Result := TDictionary<string, TSnapshotItem>.Create;
  if (FPath = '') or (not TDirectory.Exists(FPath)) then Exit;

  PendingDirs := TList<string>.Create;
  try
    PendingDirs.Add(FPath);

    while PendingDirs.Count > 0 do
    begin
      if StopRequested then Exit;

      // FIFO/栈都可，这里用栈减少 Delete(0) 的移动开销
      CurrentDir := PendingDirs[PendingDirs.Count - 1];
      PendingDirs.Delete(PendingDirs.Count - 1);

      SearchPath := BuildSearchPath(CurrentDir);
      if FindFirst(SearchPath, faAnyFile, SearchRec) = 0 then
      begin
        try
          repeat
            if StopRequested then Break;

            if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
            begin
              FullPath := CombinePath(CurrentDir, SearchRec.Name);
              if SnapshotShouldIgnore(FullPath) then
                Continue;

              if (SearchRec.Attr and faDirectory) <> 0 then
              begin
                if FRecursive then
                  PendingDirs.Add(FullPath);
              end
              else
              begin
                try
                  Key := FullPath.ToLower;
                  Item.Hash := GetUtcTicks(TFile.GetLastWriteTimeUtc(FullPath)) xor TFile.GetSize(FullPath);
                  Item.OriginalPath := FullPath;  // 保留原始路径
                  Result.AddOrSetValue(Key, Item);
                except
                end;
              end;
            end;
          until FindNext(SearchRec) <> 0;
        finally
          System.SysUtils.FindClose(SearchRec);
        end;
      end;
    end;
  finally
    PendingDirs.Free;
  end;
end;

procedure TFileSystemWatcher.DiffAndNotify(const OldSnap, NewSnap: TDictionary<string, TSnapshotItem>);
var
  Changes: TList<TFileChange>;
  K: string;
  OldItem, NewItem: TSnapshotItem;
  Change: TFileChange;
begin
  Changes := TList<TFileChange>.Create;
  try
    // deletions and modifications
    for K in OldSnap.Keys do
    begin
      OldItem := OldSnap[K];
      if NewSnap.TryGetValue(K, NewItem) then
      begin
        if OldItem.Hash <> NewItem.Hash then
        begin
          Change.Path := NewItem.OriginalPath;  // 使用新的原始路径
          Change.Action := faModified;
          Changes.Add(Change);
        end;
      end
      else
      begin
        Change.Path := OldItem.OriginalPath;  // 使用原始路径
        Change.Action := faDeleted;
        Changes.Add(Change);
      end;
    end;
    // additions
    for K in NewSnap.Keys do
      if not OldSnap.ContainsKey(K) then
      begin
        NewItem := NewSnap[K];
        Change.Path := NewItem.OriginalPath;  // 使用原始路径
        Change.Action := faAdded;
        Changes.Add(Change);
      end;

    if Changes.Count > 0 then
    begin
      if Assigned(FOnChange) then
        FOnChange(Changes.ToArray);
      if Assigned(FOnChangeEvent) then
        FOnChangeEvent(Self, Changes.ToArray);
    end;
  finally
    Changes.Free;
  end;
end;

procedure TFileSystemWatcher.Start;
const
  // 与 Stop 的有界 join 对齐：上一轮超时滞留的线程可能仍在 RunNative 里，
  // 直接覆盖 FThread 会把线程对象与它正引用的监控状态一起丢掉。
  RECLAIM_WAIT_MS = 2000;
var
  ReclaimResult: Cardinal;
begin
  if FActive then Exit;

  if Assigned(FThread) then
  begin
    ReclaimResult := WaitForSingleObject(FThread.Handle, RECLAIM_WAIT_MS);
    if ReclaimResult = WAIT_OBJECT_0 then
    begin
      FThread.Free;
      FThread := nil;
    end
    else
    begin
      Logger.LogWarning('FileSystemWatcher', Format(
        'Previous watch thread for %s is still running; Start suppressed to avoid overwriting it',
        [FPath]));
      Exit;
    end;
  end;

  FActive := True;
  FLastError := '';
  FLastEventAt := 0;
  FNativeRestartCount := 0;
  FEffectiveMode := FMode;
  FStopEvent.ResetEvent;

  FLock.Enter;
  try
    FreeAndNil(FSnapshot);
    if FMode = wmPolling then
      FSnapshot := TakeSnapshot
    else
      FSnapshot := TDictionary<string, TSnapshotItem>.Create;
  finally
    FLock.Leave;
  end;

  // start thread
  FThread := TThread.CreateAnonymousThread(
    procedure
    begin
      if FMode = wmPolling then
        RunPolling
      else
        RunNative;
    end);
  FThread.FreeOnTerminate := False;  // 手动管理线程生命周期
  FThread.Start;
end;

procedure TFileSystemWatcher.Stop;
const
  // 有界 join：ReadDirectoryChangesW 对挂死的网络共享（SMB/WebDAV）可能永不返回，
  // 无界 WaitFor 会把 Agent 的单线程 IPC 服务一起拖死，停止/删除任务随之卡住。
  JOIN_TIMEOUT_MS = 2000;
var
  ThreadRef: TThread;
begin
  if not FActive then Exit;
  FActive := False;
  if Assigned(FStopEvent) then
    FStopEvent.SetEvent;

  // 先获取线程引用再等待和释放
  ThreadRef := FThread;
  FThread := nil;
  if Assigned(ThreadRef) then
  begin
    // 用 Win32 有界等待：TThread.WaitFor 没有带超时的重载
    if WaitForSingleObject(ThreadRef.Handle, JOIN_TIMEOUT_MS) = WAIT_OBJECT_0 then
    begin
      ThreadRef.Free;
    end
    else
    begin
      // 超时只放弃 join，不释放线程对象：它退出后会由下一次 Start/Stop 或
      // 宿主析构回收。FStopEvent 已置位，轮询/原生循环都会在下一个检查点退出。
      Logger.LogWarning('FileSystemWatcher', Format(
        'Watch thread for %s did not exit within %d ms; leaving it to exit on its own',
        [FPath, JOIN_TIMEOUT_MS]));
      FThread := ThreadRef;
    end;
  end;
end;

procedure TFileSystemWatcher.RunPolling;
var
  OldSnap, NewSnap: TDictionary<string, TSnapshotItem>;
  StopNow: Boolean;
begin
  FEffectiveMode := wmPolling;
  while FActive do
  begin
    if Assigned(FStopEvent) and (FStopEvent.WaitFor(FIntervalMs) = wrSignaled) then
      Break;

    // 先复制旧快照（短锁）
    OldSnap := TDictionary<string, TSnapshotItem>.Create;
    try
      FLock.Enter;
      try
        for var Pair in FSnapshot do
          OldSnap.AddOrSetValue(Pair.Key, Pair.Value);
      finally
        FLock.Leave;
      end;

      // 如果收到停止信号，不再进行差分/回调
      StopNow := (not FActive) or (Assigned(FStopEvent) and (FStopEvent.WaitFor(0) = wrSignaled));
      if StopNow then
        Break;

      // 生成新快照（可能耗时，避免持锁）
      NewSnap := TakeSnapshot;
      try
        StopNow := (not FActive) or (Assigned(FStopEvent) and (FStopEvent.WaitFor(0) = wrSignaled));
        if StopNow then
          Break;

        DiffAndNotify(OldSnap, NewSnap);

        // 写回快照（短锁）
        FLock.Enter;
        try
          FreeAndNil(FSnapshot);
          FSnapshot := NewSnap;
          NewSnap := nil;
        finally
          FLock.Leave;
        end;
      finally
        NewSnap.Free;
      end;
    finally
      OldSnap.Free;
    end;
  end;
end;

procedure TFileSystemWatcher.RunNative;
const
  MAX_NATIVE_RESTARTS = 3;
var
  UnexpectedStop: Boolean;
  ReasonText: string;
begin
  if not Assigned(FNativeWatcher) then
  begin
    SetLastError('native watcher unavailable');
    EmitStateMessage('原生监听不可用，已回退轮询');
    PreparePollingSnapshot;
    RunPolling;
    Exit;
  end;

  FNativeWatcher.OnChange := OnNativeChange;
  while FActive do
  begin
    try
      FEffectiveMode := wmNative;
      UnexpectedStop := False;
      if FNativeWatcher.StartWatch(FPath) then
      begin
        if FNativeRestartCount = 0 then
          EmitStateMessage('已启用原生文件监听');

        while FActive do
        begin
          if FStopEvent.WaitFor(1000) = wrSignaled then
            Break;

          if not FNativeWatcher.IsWatching then
          begin
            UnexpectedStop := True;
            ReasonText := Trim(FNativeWatcher.LastError);
            if ReasonText = '' then
              ReasonText := 'native watcher stopped unexpectedly';
            SetLastError(ReasonText);
            Break;
          end;
        end;

        FNativeWatcher.StopWatch;

        if not FActive then
          Exit;

        if not UnexpectedStop then
          Break;

        Inc(FNativeRestartCount);
        if FNativeRestartCount <= MAX_NATIVE_RESTARTS then
        begin
          EmitStateMessage(Format('原生监听异常，正在自动重启(%d/%d)',
            [FNativeRestartCount, MAX_NATIVE_RESTARTS]));
          Continue;
        end;
      end
      else
      begin
        Inc(FNativeRestartCount);
        ReasonText := Trim(FNativeWatcher.LastError);
        if ReasonText = '' then
          ReasonText := 'failed to start native watcher';
        SetLastError(ReasonText);
        if FNativeRestartCount <= MAX_NATIVE_RESTARTS then
        begin
          EmitStateMessage(Format('原生监听启动失败，正在重试(%d/%d)',
            [FNativeRestartCount, MAX_NATIVE_RESTARTS]));
          Sleep(200);
          Continue;
        end;
      end;
    except
      on E: Exception do
      begin
        Inc(FNativeRestartCount);
        SetLastError(E.Message);
        if FNativeRestartCount <= MAX_NATIVE_RESTARTS then
        begin
          EmitStateMessage(Format('原生监听异常，正在重启(%d/%d)',
            [FNativeRestartCount, MAX_NATIVE_RESTARTS]));
          Sleep(200);
          Continue;
        end;
      end;
    end;

    if FActive then
    begin
      EmitStateMessage('原生监听连续失败，已自动回退为轮询');
      PreparePollingSnapshot;
      RunPolling;
    end;
    Break;
  end;
end;

procedure TFileSystemWatcher.OnNativeChange(const AChanges: TArray<TNativeFileChange>);
var
  Converted: TList<TFileChange>;
  ChangeItem: TFileChange;
  I: Integer;
begin
  // 转发原生监控的变更事件
  if (Assigned(FOnChange) or Assigned(FOnChangeEvent)) and FActive then
  begin
    Converted := TList<TFileChange>.Create;
    try
      try
        for I := 0 to High(AChanges) do
        begin
          if SnapshotShouldIgnore(AChanges[I].Path) then
            Continue;

          ChangeItem.Path := AChanges[I].Path;
          case AChanges[I].Action of
            nfaAdded:      ChangeItem.Action := faAdded;
            nfaDeleted:    ChangeItem.Action := faDeleted;
            nfaModified:   ChangeItem.Action := faModified;
            nfaRenamedOld: ChangeItem.Action := faDeleted;  // 旧路径视为删除
            nfaRenamedNew: ChangeItem.Action := faAdded;    // 新路径视为新增
          else
            ChangeItem.Action := faModified;
          end;
          Converted.Add(ChangeItem);
        end;
        if Converted.Count > 0 then
        begin
          FLastEventAt := Now;
          if Assigned(FOnChange) then
            FOnChange(Converted.ToArray);
          if Assigned(FOnChangeEvent) then
            FOnChangeEvent(Self, Converted.ToArray);
        end;
      except
        // 忽略回调错误
      end;
    finally
      Converted.Free;
    end;
  end;
end;

end.
