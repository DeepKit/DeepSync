unit uQuickShareManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.JSON, System.DateUtils, System.SyncObjs, System.Types, System.StrUtils,
  uSyncthingAPI, uSyncthingModels;

type
  TQuickShareType = (qstFile, qstText);
  TQuickSharePriority = (qspNormal, qspHigh, qspUrgent);  // 优先级: 普通/高/紧急
  TQuickShareStatus = (qssQueued, qssTransferring, qssCompleted, qssFailed);
  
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
    constructor Create(const ABasePath: string);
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
    procedure ClearHistory;
    procedure ClearQueue;
    procedure SaveItemToPath(Item: TQuickShareItem; const DestPath: string);
    
    property QuickSharePath: string read FQuickSharePath;
    property OnReceived: TOnQuickShareReceived read FOnReceived write FOnReceived;
    property OnProgress: TOnQuickShareProgress read FOnProgress write FOnProgress;
    property OnError: TOnQuickShareError read FOnError write FOnError;
    property OnLog: TOnQuickShareLog read FOnLog write FOnLog;
  end;

implementation

const
  QUICKTEXT_EXT = '.quicktext';
  QUICKSHARE_FOLDER = 'QuickShare';

constructor TQuickShareManager.Create(const ABasePath: string);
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
  
  FQuickSharePath := TPath.Combine(ABasePath, QUICKSHARE_FOLDER);
  if not TDirectory.Exists(FQuickSharePath) then
    TDirectory.CreateDirectory(FQuickSharePath);
    
  StartWatching;
  StartQueueProcessor;
  DoLog('快传管理器已初始化 (优先级队列模式): ' + FQuickSharePath);
end;

destructor TQuickShareManager.Destroy;
begin
  StopQueueProcessor;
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
    DoError('文件不存在: ' + FilePath);
    Exit;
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
    
    DoProgress(TPath.GetFileName(FilePath), 0);
    TFile.Copy(FilePath, DestPath);
    DoProgress(TPath.GetFileName(FilePath), 100);
    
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
      qspUrgent: DoLog('[紧急] 文件已发送: ' + Item.FileName);
      qspHigh:   DoLog('[优先] 文件已发送: ' + Item.FileName);
    else
      DoLog('文件已发送: ' + Item.FileName);
    end;
    Result := Item;
  except
    on E: Exception do
      DoError('发送文件失败: ' + E.Message);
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
    DoError('文字内容不能为空');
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
    
    case Priority of
      qspUrgent: DoLog('[紧急] 文字已发送: ' + Copy(Text, 1, 30) + IfThen(Length(Text) > 30, '...', ''));
      qspHigh:   DoLog('[优先] 文字已发送: ' + Copy(Text, 1, 30) + IfThen(Length(Text) > 30, '...', ''));
    else
      DoLog('文字已发送: ' + Copy(Text, 1, 50) + IfThen(Length(Text) > 50, '...', ''));
    end;
    Result := Item;
  except
    on E: Exception do
      DoError('发送文字失败: ' + E.Message);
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
          if Item.ShareType = qstFile then
            DoSendFile(Item.FilePath, Item.Priority)
          else
            DoSendText(Item.TextContent, '', Item.Priority);
        except
          on E: Exception do
          begin
            Item.Status := qssFailed;
            DoError('队列处理失败: ' + E.Message);
          end;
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
    DoLog(Format('文件已加入队列 (位置: %d): %s', [Item.QueuePosition + 1, Item.FileName]));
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
  DoLog(Format('批量发送完成: %d/%d (优先级: %d)', [SuccessCount, Length(FilePaths), Integer(Priority)]));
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
    DoLog(Format('文字已加入队列 (位置: %d)', [Item.QueuePosition + 1]));
    Result := True;
  end;
end;

// 紧急发送：插队到最前面，立即处理
function TQuickShareManager.SendFileUrgent(const FilePath: string): Boolean;
begin
  DoLog('[插队] 紧急文件传输: ' + TPath.GetFileName(FilePath));
  Result := DoSendFile(FilePath, qspUrgent) <> nil;
end;

function TQuickShareManager.SendTextUrgent(const Text: string; const Title: string): Boolean;
begin
  DoLog('[插队] 紧急文字传输');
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
begin
  FQueueLock.Enter;
  try
    FPriorityQueue.Clear;
  finally
    FQueueLock.Leave;
  end;
  DoLog('传输队列已清空');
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
      DoError('扫描文件夹出错: ' + E.Message);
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
    DoLog(Format('已清理超过%d小时的文件', [MaxAgeHours]));
  except
    on E: Exception do
      DoError('清理文件出错: ' + E.Message);
  end;
end;

function TQuickShareManager.GetReceivedItems: TArray<TQuickShareItem>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FReceivedItems.Count);
    for I := 0 to FReceivedItems.Count - 1 do
      Result[I] := FReceivedItems[I];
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
  DoLog('历史记录已清空');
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
      DoLog('文件已保存到: ' + DestFile);
    end
    else
    begin
      DestFile := TPath.Combine(DestPath, 'quicktext_' + Item.ID + '.txt');
      TFile.WriteAllText(DestFile, Item.TextContent, TEncoding.UTF8);
      DoLog('文字已保存到: ' + DestFile);
    end;
  except
    on E: Exception do
      DoError('保存失败: ' + E.Message);
  end;
end;

end.
