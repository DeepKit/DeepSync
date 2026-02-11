unit uFileSystemWatcher;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections,
  System.IOUtils, System.SyncObjs, uNativeFileWatcher, uFastFileEnumerator;

type
  TFileAction = (faAdded, faModified, faDeleted, faRenamed);
  TWatchMode = (wmPolling, wmNative);

  TFileChange = record
    Path: string;
    Action: TFileAction;
  end;

  TFileChangeEvent = procedure(Sender: TObject; const Changes: TArray<TFileChange>) of object;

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
    function TakeSnapshot: TDictionary<string, TSnapshotItem>;
    procedure DiffAndNotify(const OldSnap, NewSnap: TDictionary<string, TSnapshotItem>);
    procedure RunPolling;
    procedure RunNative;
    procedure OnNativeChange(const AChanges: TArray<TNativeFileChange>);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    property Path: string read FPath write FPath;
    property Recursive: Boolean read FRecursive write FRecursive;
    property Active: Boolean read FActive;
    property OnChange: TProc<TArray<TFileChange>> read FOnChange write FOnChange;
    property OnChangeEvent: TFileChangeEvent read FOnChangeEvent write FOnChangeEvent;
    property IntervalMs: Cardinal read FIntervalMs write FIntervalMs;
    property Mode: TWatchMode read FMode write FMode;
  end;

implementation

constructor TFileSystemWatcher.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRecursive := True;
  FActive := False;
  FIntervalMs := 500;
  FMode := wmPolling;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FSnapshot := TDictionary<string, TSnapshotItem>.Create;
  FLock := TCriticalSection.Create;
  FNativeWatcher := TNativeFileWatcher.Create;
end;

destructor TFileSystemWatcher.Destroy;
begin
  Stop;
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

function TFileSystemWatcher.TakeSnapshot: TDictionary<string, TSnapshotItem>;
var
  Files: TArray<string>;
  F: string;
  Key: string;
  Item: TSnapshotItem;
begin
  Result := TDictionary<string, TSnapshotItem>.Create;
  if (FPath = '') or (not TDirectory.Exists(FPath)) then Exit;
  // 使用高效文件枚举
  Files := TFastFileEnumerator.GetFiles(FPath, FRecursive);
  for F in Files do
  begin
    try
      Key := F.ToLower;
      Item.Hash := GetUtcTicks(TFile.GetLastWriteTimeUtc(F)) xor TFile.GetSize(F);
      Item.OriginalPath := F;  // 保留原始路径
      Result.AddOrSetValue(Key, Item);
    except
    end;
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
begin
  if FActive then Exit;
  FActive := True;
  FStopEvent.ResetEvent;
  // take initial snapshot
  FLock.Enter;
  try
    FreeAndNil(FSnapshot);
    FSnapshot := TakeSnapshot;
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
    ThreadRef.WaitFor;
    ThreadRef.Free;
  end;
end;

procedure TFileSystemWatcher.RunPolling;
var
  OldSnap, NewSnap: TDictionary<string, TSnapshotItem>;
begin
  while FActive do
  begin
    if FStopEvent.WaitFor(FIntervalMs) = wrSignaled then
      Break;
    
    FLock.Enter;
    try
      OldSnap := TDictionary<string, TSnapshotItem>.Create;
      // 手动拷贝快照
      for var Pair in FSnapshot do
        OldSnap.AddOrSetValue(Pair.Key, Pair.Value);
      NewSnap := TakeSnapshot;
      try
        DiffAndNotify(OldSnap, NewSnap);
        FreeAndNil(FSnapshot);
        FSnapshot := NewSnap;
      finally
        OldSnap.Free;
      end;
    finally
      FLock.Leave;
    end;
  end;
end;

procedure TFileSystemWatcher.RunNative;
begin
  // 使用原生文件监控
  if Assigned(FNativeWatcher) then
  begin
    try
      FNativeWatcher.OnChange := OnNativeChange;
      if FNativeWatcher.StartWatch(FPath) then
      begin
        // 等待停止信号
        while FActive do
        begin
          if FStopEvent.WaitFor(1000) = wrSignaled then
            Break;
        end;
        FNativeWatcher.StopWatch;
      end
      else
      begin
        // 原生监控失败，回退到轮询模式
        RunPolling;
      end;
    except
      // 出错时回退到轮询模式
      RunPolling;
    end;
  end
  else
  begin
    // 原生监控器不可用，使用轮询模式
    RunPolling;
  end;
end;

procedure TFileSystemWatcher.OnNativeChange(const AChanges: TArray<TNativeFileChange>);
var
  Converted: TArray<TFileChange>;
  I: Integer;
begin
  // 转发原生监控的变更事件
  if (Assigned(FOnChange) or Assigned(FOnChangeEvent)) and FActive then
  begin
    try
      SetLength(Converted, Length(AChanges));
      for I := 0 to High(AChanges) do
      begin
        Converted[I].Path := AChanges[I].Path;
        case AChanges[I].Action of
          nfaAdded:      Converted[I].Action := faAdded;
          nfaDeleted:    Converted[I].Action := faDeleted;
          nfaModified:   Converted[I].Action := faModified;
          nfaRenamedOld: Converted[I].Action := faDeleted;  // 旧路径视为删除
          nfaRenamedNew: Converted[I].Action := faAdded;    // 新路径视为新增
        else
          Converted[I].Action := faModified;
        end;
      end;
      if Assigned(FOnChange) then
        FOnChange(Converted);
      if Assigned(FOnChangeEvent) then
        FOnChangeEvent(Self, Converted);
    except
      // 忽略回调错误
    end;
  end;
end;

end.
