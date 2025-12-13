unit uQuickShareManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.JSON, System.DateUtils, System.SyncObjs, System.Types, System.StrUtils,
  UniBase.i18n,
  uSyncthingAPI, uSyncthingModels, uOmniSyncUnlock;

const
  QUICKTEXT_EXT = '.quicktext';
  QUICKSHARE_FOLDER = 'QuickShare';

type
  TQuickShareType = (qstFile, qstText);
  TQuickSharePriority = (qspNormal, qspHigh, qspUrgent);  // 优先级: 普通/高/紧急
  TQuickShareStatus = (qssQueued, qssTransferring, qssCompleted, qssFailed);

  // 传输模式预留：当前仅 Syncthing 模式，未来可扩展为 TCP 直传
  TQuickShareTransferMode = (qtmSyncthing, qtmDirect);
  
  TQuickShareItem = class
  private
    FID: string;
    FShareType: TQuickShareType;
    FFileName: string;
    FFilePath: string;
    FTextContent: string;
    FSenderDevice: string;
    FTimestamp: TDateTime;
    FFileSize: Int64;
    FIsReceived: Boolean;
    FPriority: TQuickSharePriority;
    FStatus: TQuickShareStatus;
    FQueuePosition: Integer;
  public
    property ID: string read FID write FID;
    property ShareType: TQuickShareType read FShareType write FShareType;
    property FileName: string read FFileName write FFileName;
    property FilePath: string read FFilePath write FFilePath;
    property TextContent: string read FTextContent write FTextContent;
    property SenderDevice: string read FSenderDevice write FSenderDevice;
    property Timestamp: TDateTime read FTimestamp write FTimestamp;
    property FileSize: Int64 read FFileSize write FFileSize;
    property IsReceived: Boolean read FIsReceived write FIsReceived;
    property Priority: TQuickSharePriority read FPriority write FPriority;
    property Status: TQuickShareStatus read FStatus write FStatus;
    property QueuePosition: Integer read FQueuePosition write FQueuePosition;
  end;
  
  TOnQuickShareReceived = procedure(Sender: TObject; Item: TQuickShareItem) of object;
  TOnQuickShareProgress = procedure(Sender: TObject; const FileName: string; Progress: Integer) of object;
  TOnQuickShareError = procedure(Sender: TObject; const ErrorMsg: string) of object;
  TOnQuickShareLog = procedure(Sender: TObject; const Msg: string) of object;
  
  TQuickShareManager = class
  private
    FQuickSharePath: string;
    FReceivedItems: TObjectList<TQuickShareItem>;
    FSentItems: TObjectList<TQuickShareItem>;
    FPriorityQueue: TObjectList<TQuickShareItem>;  // 优先级队列
    FWatchThread: TThread;
    FQueueThread: TThread;  // 队列处理线程
    FStopWatch: Boolean;
    FStopQueue: Boolean;
    FQueueEvent: TEvent;  // 队列信号
    FLock: TCriticalSection;
    FQueueLock: TCriticalSection;
    FOnReceived: TOnQuickShareReceived;
    FOnProgress: TOnQuickShareProgress;
    FOnError: TOnQuickShareError;
    FOnLog: TOnQuickShareLog;
    FLastScanFiles: TDictionary<string, TDateTime>;
    FTransferMode: TQuickShareTransferMode;
    
    procedure DoLog(const Msg: string);
    procedure DoError(const Msg: string);
    procedure DoReceived(Item: TQuickShareItem);
    procedure DoProgress(const FileName: string; Progress: Integer);
    function GenerateID: string;
    function ParseQuickTextFile(const FilePath: string): TQuickShareItem;
    procedure StartWatching;
    procedure StopWatching;
    procedure StartQueueProcessor;
    procedure StopQueueProcessor;
    procedure ProcessQueue;
    procedure EnqueueItem(Item: TQuickShareItem);
    function DequeueItem: TQuickShareItem;
    procedure ScanForNewFiles;
    procedure CleanupOldFiles(MaxAgeHours: Integer = 24);
    function DoSendFile(const FilePath: string; Priority: TQuickSharePriority): TQuickShareItem;
    function DoSendText(const Text, Title: string; Priority: TQuickSharePriority): TQuickShareItem;
  public
    constructor Create(const ABasePath: string; const AEnableBackgroundThreads: Boolean = True);
    destructor Destroy; override;
    
    // 普通发送（加入队列）
    function SendFile(const FilePath: string; Priority: TQuickSharePriority = qspUrgent): Boolean;
    function SendFiles(const FilePaths: TArray<string>; Priority: TQuickSharePriority = qspUrgent): Boolean;
    function SendText(const Text: string; const Title: string = ''; Priority: TQuickSharePriority = qspUrgent): Boolean;
    
    // 紧急发送（插队到最前面，立即处理）
    function SendFileUrgent(const FilePath: string): Boolean;
    function SendTextUrgent(const Text: string; const Title: string = ''): Boolean;
    
    function GetReceivedItems: TArray<TQuickShareItem>;
    function GetSentItems: TArray<TQuickShareItem>;
    function GetQueuedItems: TArray<TQuickShareItem>;
    function GetQueueCount: Integer;
    
    /// <summary>删除指定 ID 的历史记录（仅针对本地接收的记录）。</summary>
    function DeleteHistoryItem(const AID: string): Boolean;
    /// <summary>重新发送指定 ID 的历史记录（文件或文字）。</summary>
    function ResendHistoryItem(const AID: string): Boolean;
    
    procedure ClearHistory;
    procedure ClearQueue;
    procedure SaveItemToPath(Item: TQuickShareItem; const DestPath: string);
    
    property QuickSharePath: string read FQuickSharePath;
    property TransferMode: TQuickShareTransferMode read FTransferMode write FTransferMode;
    property OnReceived: TOnQuickShareReceived read FOnReceived write FOnReceived;
    property OnProgress: TOnQuickShareProgress read FOnProgress write FOnProgress;
    property OnError: TOnQuickShareError read FOnError write FOnError;
    property OnLog: TOnQuickShareLog read FOnLog write FOnLog;
  end;

implementation

constructor TQuickShareManager.Create(const ABasePath: string; const AEnableBackgroundThreads: Boolean);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FQueueLock := TCriticalSection.Create;
  FQueueEvent := TEvent.Create(nil, False, False, '');
  FReceivedItems := TObjectList<TQuickShareItem>.Create(True);
  FSentItems := TObjectList<TQuickShareItem>.Create(True);
  FPriorityQueue := TObjectList<TQuickShareItem>.Create(False);  // 不拥有对象
  FLastScanFiles := TDictionary<string, TDateTime>.Create;
  FStopWatch := False;
  FStopQueue := False;
  FTransferMode := qtmSyncthing; // 默认使用 Syncthing 传输模式
  
  FQuickSharePath := TPath.Combine(ABasePath, QUICKSHARE_FOLDER);
  if not TDirectory.Exists(FQuickSharePath) then
    TDirectory.CreateDirectory(FQuickSharePath);
    
  if AEnableBackgroundThreads then
  begin
    StartWatching;
    StartQueueProcessor;
  end;

  DoLog(TFmt('QuickShare.ManagerInit', [FQuickSharePath]));
end;

destructor TQuickShareManager.Destroy;
begin
  StopQueueProcessor;
  ClearQueue; // 防止退出时队列残留导致内存泄漏
  StopWatching;
  FreeAndNil(FLastScanFiles);
  FreeAndNil(FPriorityQueue);
  FreeAndNil(FReceivedItems);
  FreeAndNil(FSentItems);
  FreeAndNil(FQueueEvent);
  FreeAndNil(FQueueLock);
  FreeAndNil(FLock);
  inherited;
end;

procedure TQuickShareManager.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    TThread.Queue(nil, procedure
    begin
      FOnLog(Self, Msg);
    end);
end;

procedure TQuickShareManager.DoError(const Msg: string);
begin
  if Assigned(FOnError) then
    TThread.Queue(nil, procedure
    begin
      FOnError(Self, Msg);
    end);
end;

procedure TQuickShareManager.DoReceived(Item: TQuickShareItem);
begin
  if Assigned(FOnReceived) then
    TThread.Queue(nil, procedure
    begin
      FOnReceived(Self, Item);
    end);
end;

procedure TQuickShareManager.DoProgress(const FileName: string; Progress: Integer);
begin
  if Assigned(FOnProgress) then
    TThread.Queue(nil, procedure
    begin
      FOnProgress(Self, FileName, Progress);
    end);
end;

function TQuickShareManager.GenerateID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := Copy(GUIDToString(GUID), 2, 8);
end;

// 内部方法：实际执行文件发送
function TQuickShareManager.DoSendFile(const FilePath: string; Priority: TQuickSharePriority): TQuickShareItem;
var
  DestPath: string;
  Item: TQuickShareItem;
  PriorityPrefix: string;
begin
  Result := nil;
  if not TFile.Exists(FilePath) then
  begin
    DoError(TFmt('QuickShare.FileNotExist', [FilePath]));
    Exit;
  end;
  
  // 文件大小检测：根据解锁状态判断是否超限
  try
    var Size := TFile.GetSize(FilePath);
    if OmniSyncUnlock.IsFileSizeExceeded(Size) then
    begin
      DoError(TFmt('QuickShare.FileTooLarge', [Size / (1024 * 1024)]));
      Exit;
    end;
  except
    on E: Exception do
    begin
      DoError(TFmt('QuickShare.CannotGetFileSize', [E.Message]));
      Exit;
    end;
  end;
  
  try
    // 根据优先级添加前缀，确保紧急文件排在最前面
    case Priority of
      qspUrgent: PriorityPrefix := '000_URGENT_';
      qspHigh:   PriorityPrefix := '001_HIGH_';
    else
      PriorityPrefix := '';
    end;
    
    DestPath := TPath.Combine(FQuickSharePath, PriorityPrefix + TPath.GetFileName(FilePath));
    
    // 如果目标已存在，添加时间戳
    if TFile.Exists(DestPath) then
    begin
      DestPath := TPath.Combine(FQuickSharePath,
        PriorityPrefix + TPath.GetFileNameWithoutExtension(FilePath) + '_' +
        FormatDateTime('hhnnss', Now) +
        TPath.GetExtension(FilePath));
    end;
    
    // 根据传输模式预留 TCP 直传扩展点（当前仍通过 Syncthing 目录拷贝）
    case FTransferMode of
      qtmSyncthing:
        begin
          DoProgress(TPath.GetFileName(FilePath), 0);
          TFile.Copy(FilePath, DestPath);
          DoProgress(TPath.GetFileName(FilePath), 100);
        end;
      qtmDirect:
        begin
          DoLog(T('QuickShare.DirectNotImplemented'));
          DoProgress(TPath.GetFileName(FilePath), 0);
          TFile.Copy(FilePath, DestPath);
          DoProgress(TPath.GetFileName(FilePath), 100);
        end;
    end;
    
    Item := TQuickShareItem.Create;
    Item.ID := GenerateID;
    Item.ShareType := qstFile;
    Item.FileName := TPath.GetFileName(DestPath);
    Item.FilePath := DestPath;
    Item.FileSize := TFile.GetSize(DestPath);
    Item.Timestamp := Now;
    Item.IsReceived := False;
    Item.Priority := Priority;
    Item.Status := qssCompleted;
    
    FLock.Enter;
    try
      FSentItems.Add(Item);
    finally
      FLock.Leave;
    end;
    
    case Priority of
      qspUrgent: DoLog(TFmt('QuickShare.FileSentUrgent', [Item.FileName]));
      qspHigh:   DoLog(TFmt('QuickShare.FileSentHigh', [Item.FileName]));
    else
      DoLog(TFmt('QuickShare.FileSent', [Item.FileName]));
    end;
    Result := Item;
  except
    on E: Exception do
      DoError(TFmt('QuickShare.SendFileFailed', [E.Message]));
  end;
end;

// 内部方法：实际执行文字发送
function TQuickShareManager.DoSendText(const Text, Title: string; Priority: TQuickSharePriority): TQuickShareItem;
var
  FileName, FilePath: string;
  JSON: TJSONObject;
  Item: TQuickShareItem;
  PriorityPrefix: string;
begin
  Result := nil;
  if Text.Trim.IsEmpty then
  begin
    DoError(T('QuickShare.TextEmpty'));
    Exit;
  end;
  
  try
    // 根据优先级添加前缀
    case Priority of
      qspUrgent: PriorityPrefix := '000_URGENT_';
      qspHigh:   PriorityPrefix := '001_HIGH_';
    else
      PriorityPrefix := '';
    end;
    
    FileName := PriorityPrefix + 'text_' + FormatDateTime('yyyymmdd_hhnnss', Now) + QUICKTEXT_EXT;
    FilePath := TPath.Combine(FQuickSharePath, FileName);
    
    JSON := TJSONObject.Create;
    try
      JSON.AddPair('type', 'quicktext');
      JSON.AddPair('title', Title);
      JSON.AddPair('content', Text);
      JSON.AddPair('timestamp', DateTimeToStr(Now));
      JSON.AddPair('sender', 'local');
      JSON.AddPair('priority', Integer(Priority));
      
      TFile.WriteAllText(FilePath, JSON.ToJSON, TEncoding.UTF8);
    finally
      JSON.Free;
    end;
    
    Item := TQuickShareItem.Create;
    Item.ID := GenerateID;
    Item.ShareType := qstText;
    Item.FileName := FileName;
    Item.FilePath := FilePath;
    Item.TextContent := Text;
    Item.Timestamp := Now;
    Item.IsReceived := False;
    Item.Priority := Priority;
    Item.Status := qssCompleted;
    
    FLock.Enter;
    try
      FSentItems.Add(Item);
    finally
      FLock.Leave;
    end;
    
    var PreviewText := Copy(Text, 1, 50) + IfThen(Length(Text) > 50, '...', '');
    case Priority of
      qspUrgent: DoLog(TFmt('QuickShare.TextSentUrgent', [PreviewText]));
      qspHigh:   DoLog(TFmt('QuickShare.TextSentHigh', [PreviewText]));
    else
      DoLog(TFmt('QuickShare.TextSentFmt', [PreviewText]));
    end;
    Result := Item;
  except
    on E: Exception do
      DoError(TFmt('QuickShare.SendTextFailed', [E.Message]));
  end;
end;

// 优先级队列入队（根据优先级插入到正确位置）
procedure TQuickShareManager.EnqueueItem(Item: TQuickShareItem);
var
  I, InsertPos: Integer;
begin
  FQueueLock.Enter;
  try
    InsertPos := FPriorityQueue.Count;  // 默认插入到末尾
    
    // 根据优先级找到插入位置（高优先级排在前面）
    for I := 0 to FPriorityQueue.Count - 1 do
    begin
      if Item.Priority > FPriorityQueue[I].Priority then
      begin
        InsertPos := I;
        Break;
      end;
    end;
    
    FPriorityQueue.Insert(InsertPos, Item);
    Item.QueuePosition := InsertPos;
    Item.Status := qssQueued;
    
    // 更新后续项的位置
    for I := InsertPos + 1 to FPriorityQueue.Count - 1 do
      FPriorityQueue[I].QueuePosition := I;
      
  finally
    FQueueLock.Leave;
  end;
  
  // 通知队列处理线程
  FQueueEvent.SetEvent;
end;

// 从队列取出最高优先级的项
function TQuickShareManager.DequeueItem: TQuickShareItem;
var
  I: Integer;
begin
  Result := nil;
  FQueueLock.Enter;
  try
    if FPriorityQueue.Count > 0 then
    begin
      Result := FPriorityQueue[0];
      FPriorityQueue.Delete(0);
      Result.Status := qssTransferring;
      
      // 更新剩余项的位置
      for I := 0 to FPriorityQueue.Count - 1 do
        FPriorityQueue[I].QueuePosition := I;
    end;
  finally
    FQueueLock.Leave;
  end;
end;

// 队列处理线程
procedure TQuickShareManager.StartQueueProcessor;
begin
  FStopQueue := False;
  FQueueThread := TThread.CreateAnonymousThread(
    procedure
    begin
      ProcessQueue;
    end);
  FQueueThread.FreeOnTerminate := False;
  FQueueThread.Start;
end;

procedure TQuickShareManager.StopQueueProcessor;
begin
  FStopQueue := True;
  FQueueEvent.SetEvent;  // 唤醒线程
  if Assigned(FQueueThread) then
  begin
    FQueueThread.WaitFor;
    FreeAndNil(FQueueThread);
  end;
end;

procedure TQuickShareManager.ProcessQueue;
var
  Item: TQuickShareItem;
begin
  while not FStopQueue do
  begin
    // 等待队列信号或超时
    FQueueEvent.WaitFor(500);
    
    if FStopQueue then Break;
    
    // 处理队列中的所有项
    repeat
      Item := DequeueItem;
      if Item <> nil then
      begin
        try
          try
            if Item.ShareType = qstFile then
              DoSendFile(Item.FilePath, Item.Priority)
            else
              DoSendText(Item.TextContent, '', Item.Priority);
          except
            on E: Exception do
            begin
              Item.Status := qssFailed;
              DoError(TFmt('QuickShare.QueueProcessFailed', [E.Message]));
            end;
          end;
        finally
          // 释放从队列中取出的 Item 对象，避免内存泄漏
          Item.Free;
        end;
      end;
    until (Item = nil) or FStopQueue;
  end;
end;

// 公开方法：发送文件（默认紧急优先级，立即处理）
function TQuickShareManager.SendFile(const FilePath: string; Priority: TQuickSharePriority): Boolean;
begin
  // 快传默认为紧急任务，直接执行不入队
  if Priority = qspUrgent then
    Result := DoSendFile(FilePath, Priority) <> nil
  else
  begin
    // 非紧急任务加入队列
    var Item := TQuickShareItem.Create;
    Item.ID := GenerateID;
    Item.ShareType := qstFile;
    Item.FilePath := FilePath;
    Item.FileName := TPath.GetFileName(FilePath);
    Item.Priority := Priority;
    Item.Timestamp := Now;
    EnqueueItem(Item);
    DoLog(TFmt('QuickShare.FileQueued', [Item.QueuePosition + 1, Item.FileName]));
    Result := True;
  end;
end;

function TQuickShareManager.SendFiles(const FilePaths: TArray<string>; Priority: TQuickSharePriority): Boolean;
var
  FilePath: string;
  SuccessCount: Integer;
begin
  SuccessCount := 0;
  for FilePath in FilePaths do
  begin
    if SendFile(FilePath, Priority) then
      Inc(SuccessCount);
  end;
  Result := SuccessCount = Length(FilePaths);
  DoLog(TFmt('QuickShare.BatchComplete', [SuccessCount, Length(FilePaths), Integer(Priority)]));
end;

function TQuickShareManager.SendText(const Text: string; const Title: string; Priority: TQuickSharePriority): Boolean;
begin
  // 快传默认为紧急任务，直接执行不入队
  if Priority = qspUrgent then
    Result := DoSendText(Text, Title, Priority) <> nil
  else
  begin
    // 非紧急任务加入队列
    var Item := TQuickShareItem.Create;
    Item.ID := GenerateID;
    Item.ShareType := qstText;
    Item.TextContent := Text;
    Item.FileName := 'text_' + FormatDateTime('hhnnss', Now);
    Item.Priority := Priority;
    Item.Timestamp := Now;
    EnqueueItem(Item);
    DoLog(TFmt('QuickShare.TextQueued', [Item.QueuePosition + 1]));
    Result := True;
  end;
end;

// 紧急发送：插队到最前面，立即处理
function TQuickShareManager.SendFileUrgent(const FilePath: string): Boolean;
begin
  DoLog(TFmt('QuickShare.UrgentFileTransfer', [TPath.GetFileName(FilePath)]));
  Result := DoSendFile(FilePath, qspUrgent) <> nil;
end;

function TQuickShareManager.SendTextUrgent(const Text: string; const Title: string): Boolean;
begin
  DoLog(T('QuickShare.UrgentTextTransfer'));
  Result := DoSendText(Text, Title, qspUrgent) <> nil;
end;

function TQuickShareManager.GetQueuedItems: TArray<TQuickShareItem>;
var
  I: Integer;
begin
  FQueueLock.Enter;
  try
    SetLength(Result, FPriorityQueue.Count);
    for I := 0 to FPriorityQueue.Count - 1 do
      Result[I] := FPriorityQueue[I];
  finally
    FQueueLock.Leave;
  end;
end;

function TQuickShareManager.GetQueueCount: Integer;
begin
  FQueueLock.Enter;
  try
    Result := FPriorityQueue.Count;
  finally
    FQueueLock.Leave;
  end;
end;

procedure TQuickShareManager.ClearQueue;
var
  I: Integer;
begin
  FQueueLock.Enter;
  try
    // FPriorityQueue 不拥有对象，需手动释放，避免退出时泄漏
    for I := FPriorityQueue.Count - 1 downto 0 do
      FPriorityQueue[I].Free;
    FPriorityQueue.Clear;
  finally
    FQueueLock.Leave;
  end;
  DoLog(T('QuickShare.QueueCleared'));
end;

function TQuickShareManager.ParseQuickTextFile(const FilePath: string): TQuickShareItem;
var
  JSON: TJSONObject;
  Content: string;
begin
  Result := nil;
  try
    Content := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JSON := TJSONObject.ParseJSONValue(Content) as TJSONObject;
    if JSON = nil then Exit;
    
    try
      Result := TQuickShareItem.Create;
      Result.ID := GenerateID;
      Result.ShareType := qstText;
      Result.FileName := TPath.GetFileName(FilePath);
      Result.FilePath := FilePath;
      Result.TextContent := JSON.GetValue<string>('content', '');
      Result.SenderDevice := JSON.GetValue<string>('sender', 'unknown');
      Result.Timestamp := Now;
      Result.IsReceived := True;
    finally
      JSON.Free;
    end;
  except
    FreeAndNil(Result);
  end;
end;

procedure TQuickShareManager.StartWatching;
begin
  FStopWatch := False;
  FWatchThread := TThread.CreateAnonymousThread(
    procedure
    begin
      while not FStopWatch do
      begin
        ScanForNewFiles;
        Sleep(2000);  // 每2秒扫描一次
      end;
    end);
  FWatchThread.FreeOnTerminate := False;
  FWatchThread.Start;
end;

procedure TQuickShareManager.StopWatching;
begin
  FStopWatch := True;
  if Assigned(FWatchThread) then
  begin
    FWatchThread.WaitFor;
    FreeAndNil(FWatchThread);
  end;
end;

procedure TQuickShareManager.ScanForNewFiles;
var
  Files: TStringDynArray;
  FilePath, FileName: string;
  FileTime: TDateTime;
  Item: TQuickShareItem;
  IsNew: Boolean;
begin
  if not TDirectory.Exists(FQuickSharePath) then Exit;
  
  try
    Files := TDirectory.GetFiles(FQuickSharePath);
    for FilePath in Files do
    begin
      FileName := TPath.GetFileName(FilePath);
      FileTime := TFile.GetLastWriteTime(FilePath);
      
      FLock.Enter;
      try
        IsNew := not FLastScanFiles.ContainsKey(FileName);
        if not IsNew then
          IsNew := FLastScanFiles[FileName] <> FileTime;
          
        if IsNew then
          FLastScanFiles.AddOrSetValue(FileName, FileTime);
      finally
        FLock.Leave;
      end;
      
      if IsNew then
      begin
        // 检查是否是快传文字文件
        if TPath.GetExtension(FilePath).ToLower = QUICKTEXT_EXT then
        begin
          Item := ParseQuickTextFile(FilePath);
          if Item <> nil then
          begin
            FLock.Enter;
            try
              FReceivedItems.Add(Item);
            finally
              FLock.Leave;
            end;
            DoReceived(Item);
          end;
        end
        else
        begin
          // 普通文件
          Item := TQuickShareItem.Create;
          Item.ID := GenerateID;
          Item.ShareType := qstFile;
          Item.FileName := FileName;
          Item.FilePath := FilePath;
          Item.FileSize := TFile.GetSize(FilePath);
          Item.Timestamp := FileTime;
          Item.IsReceived := True;
          
          FLock.Enter;
          try
            FReceivedItems.Add(Item);
          finally
            FLock.Leave;
          end;
          DoReceived(Item);
        end;
      end;
    end;
  except
    on E: Exception do
      DoError(TFmt('QuickShare.ScanFolderError', [E.Message]));
  end;
end;

procedure TQuickShareManager.CleanupOldFiles(MaxAgeHours: Integer);
var
  Files: TStringDynArray;
  FilePath: string;
  FileTime: TDateTime;
begin
  if not TDirectory.Exists(FQuickSharePath) then Exit;
  
  try
    Files := TDirectory.GetFiles(FQuickSharePath);
    for FilePath in Files do
    begin
      FileTime := TFile.GetLastWriteTime(FilePath);
      if HoursBetween(Now, FileTime) > MaxAgeHours then
        TFile.Delete(FilePath);
    end;
    DoLog(TFmt('QuickShare.CleanupComplete', [MaxAgeHours]));
  except
    on E: Exception do
      DoError(TFmt('QuickShare.CleanupError', [E.Message]));
  end;
end;

function TQuickShareManager.GetReceivedItems: TArray<TQuickShareItem>;
var
  I, Limit, Count: Integer;
begin
  FLock.Enter;
  try
    // 根据解锁状态限制返回的历史记录数量
    Limit := OmniSyncUnlock.GetHistoryLimit;
    Count := FReceivedItems.Count;
    if Count > Limit then
      Count := Limit;
    
    SetLength(Result, Count);
    // 返回最新的记录（从末尾开始取）
    for I := 0 to Count - 1 do
      Result[I] := FReceivedItems[FReceivedItems.Count - Count + I];
  finally
    FLock.Leave;
  end;
end;

function TQuickShareManager.GetSentItems: TArray<TQuickShareItem>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FSentItems.Count);
    for I := 0 to FSentItems.Count - 1 do
      Result[I] := FSentItems[I];
  finally
    FLock.Leave;
  end;
end;

function TQuickShareManager.DeleteHistoryItem(const AID: string): Boolean;
var
  I: Integer;
  FilePath, FileName: string;
begin
  Result := False;
  if AID = '' then
    Exit;

  FilePath := '';
  FileName := '';

  FLock.Enter;
  try
    for I := FReceivedItems.Count - 1 downto 0 do
    begin
      if SameText(FReceivedItems[I].ID, AID) then
      begin
        FilePath := FReceivedItems[I].FilePath;
        FileName := ExtractFileName(FilePath);
        FReceivedItems.Delete(I);
        Result := True;
        Break;
      end;
    end;

    if Result and (FileName <> '') then
      FLastScanFiles.Remove(FileName);
  finally
    FLock.Leave;
  end;

  if Result and (FilePath <> '') and TFile.Exists(FilePath) then
  begin
    try
      TFile.Delete(FilePath);
    except
      // 忽略删除失败
    end;
  end;
end;

function TQuickShareManager.ResendHistoryItem(const AID: string): Boolean;
var
  I: Integer;
  ShareType: TQuickShareType;
  FilePath, TextContent: string;
begin
  Result := False;
  if AID = '' then
    Exit;

  ShareType := qstFile;
  FilePath := '';
  TextContent := '';

  // 复制必要字段后再调用发送，避免长时间持有锁
  FLock.Enter;
  try
    for I := 0 to FReceivedItems.Count - 1 do
    begin
      if SameText(FReceivedItems[I].ID, AID) then
      begin
        ShareType := FReceivedItems[I].ShareType;
        FilePath := FReceivedItems[I].FilePath;
        TextContent := FReceivedItems[I].TextContent;
        Break;
      end;
    end;
  finally
    FLock.Leave;
  end;

  case ShareType of
    qstFile:
      if FilePath <> '' then
        Result := SendFile(FilePath)
      else
        Result := False;
    qstText:
      if TextContent <> '' then
        Result := SendText(TextContent)
      else
        Result := False;
  else
    Result := False;
  end;

  if Result then
    DoLog(T('QuickShare.HistoryResent'));
end;

procedure TQuickShareManager.ClearHistory;
begin
  FLock.Enter;
  try
    FReceivedItems.Clear;
    FSentItems.Clear;
    FLastScanFiles.Clear;
  finally
    FLock.Leave;
  end;
  DoLog(T('QuickShare.HistoryCleared'));
end;

procedure TQuickShareManager.SaveItemToPath(Item: TQuickShareItem; const DestPath: string);
var
  DestFile: string;
begin
  if Item = nil then Exit;
  
  try
    if Item.ShareType = qstFile then
    begin
      DestFile := TPath.Combine(DestPath, Item.FileName);
      if TFile.Exists(Item.FilePath) then
        TFile.Copy(Item.FilePath, DestFile, True);
      DoLog(TFmt('QuickShare.FileSavedTo', [DestFile]));
    end
    else
    begin
      DestFile := TPath.Combine(DestPath, 'quicktext_' + Item.ID + '.txt');
      TFile.WriteAllText(DestFile, Item.TextContent, TEncoding.UTF8);
      DoLog(TFmt('QuickShare.TextSavedTo', [DestFile]));
    end;
  except
    on E: Exception do
      DoError(TFmt('QuickShare.SaveFailed', [E.Message]));
  end;
end;

end.
