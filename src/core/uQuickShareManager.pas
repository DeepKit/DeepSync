unit uQuickShareManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.JSON, System.DateUtils, System.SyncObjs, System.Types, System.StrUtils,
  System.NetEncoding,
  DeepBase.i18n, DeepBase.Manager, DeepBase.MRU, DeepBase.Types,
  uSyncthingAPI, uSyncthingModels, uDeepSyncUnlock, uSoundNotification, uAppConfig,
  uQuickShareCrypto;

const
  QUICKTEXT_EXT = '.quicktext';
  QUICKTEXT_EXT_E2E = '.quicktext.e2e';  // 加密文本扩展名
  QUICKSHARE_FOLDER = 'QuickShare';
  // Syncthing 共享 folder ID(两端必须一致,硬约束,类似 to-server)
  QUICKSHARE_FOLDER_ID = 'quickshare';
  // MRU 类别常量
  MRU_CATEGORY_RECEIVED = 'QuickShare.Received';
  MRU_CATEGORY_SENT = 'QuickShare.Sent';

type
  TQuickShareType = (qstFile, qstText, qstImage);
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

  TPendingProgressEvent = record
    FileName: string;
    Progress: Integer;
  end;
  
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
    FSyncthingAPI: TSyncthingAPI;
    FQuickShareFolderID: string;
    // TThread.Queue 优化：使用批量更新避免消息队列积压
    FPendingLogMsgs: TStringList;
    FPendingErrorMsgs: TStringList;
    FPendingReceivedItems: TList<TQuickShareItem>;
    FPendingProgressEvents: TList<TPendingProgressEvent>;
    FFlushScheduled: Boolean;
    FFlushLock: TCriticalSection;
    procedure ScheduleFlushPendingCallbacks;
    procedure FlushPendingCallbacks;
    procedure InvokeLog(const Msg: string);
    procedure InvokeError(const Msg: string);
    procedure InvokeReceived(Item: TQuickShareItem);
    procedure InvokeProgress(const FileName: string; Progress: Integer);
    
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
    // MRU 持久化
    procedure SaveHistoryToMRU(Item: TQuickShareItem);
    procedure LoadHistoryFromMRU;
    function DoSendFile(const FilePath: string; Priority: TQuickSharePriority): TQuickShareItem;
    function DoSendText(const Text, Title: string; Priority: TQuickSharePriority): TQuickShareItem;
    // 确保 QuickShare 目录已注册为 Syncthing 共享 folder
    function EnsureQuickShareFolder: Boolean;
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
    /// <summary>注入 Syncthing API 客户端,使 QuickShare 能注册共享 folder 并触发扫描。</summary>
    procedure SetSyncthingAPI(AApi: TSyncthingAPI);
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
  
  // TThread.Queue 优化：初始化批量更新变量
  FPendingLogMsgs := TStringList.Create;
  FPendingErrorMsgs := TStringList.Create;
  FPendingReceivedItems := TList<TQuickShareItem>.Create;
  FPendingProgressEvents := TList<TPendingProgressEvent>.Create;
  FFlushScheduled := False;
  FFlushLock := TCriticalSection.Create;
  
  FQuickSharePath := TPath.Combine(ABasePath, QUICKSHARE_FOLDER);
  if not TDirectory.Exists(FQuickSharePath) then
    TDirectory.CreateDirectory(FQuickSharePath);
    
  // 从 MRU 加载持久化的历史记录
  LoadHistoryFromMRU;
  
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
  // TThread.Queue 优化：释放批量更新变量
  FreeAndNil(FPendingLogMsgs);
  FreeAndNil(FPendingErrorMsgs);
  FreeAndNil(FPendingReceivedItems);
  FreeAndNil(FPendingProgressEvents);
  FreeAndNil(FFlushLock);
  inherited;
end;

procedure TQuickShareManager.ScheduleFlushPendingCallbacks;
var
  NeedSchedule: Boolean;
begin
  NeedSchedule := False;
  FFlushLock.Enter;
  try
    if not FFlushScheduled then
    begin
      FFlushScheduled := True;
      NeedSchedule := True;
    end;
  finally
    FFlushLock.Leave;
  end;

  if NeedSchedule then
    TThread.Queue(nil,
      procedure
      begin
        FlushPendingCallbacks;
      end);
end;

procedure TQuickShareManager.FlushPendingCallbacks;
var
  LocalLogs: TArray<string>;
  LocalErrors: TArray<string>;
  LocalReceived: TArray<TQuickShareItem>;
  LocalProgress: TArray<TPendingProgressEvent>;
  I: Integer;
begin
  // 批量刷新待处理的回调（运行在主线程）
  while True do
  begin
    FFlushLock.Enter;
    try
      if (FPendingLogMsgs.Count = 0) and
         (FPendingErrorMsgs.Count = 0) and
         (FPendingReceivedItems.Count = 0) and
         (FPendingProgressEvents.Count = 0) then
      begin
        FFlushScheduled := False;
        Exit;
      end;

      LocalLogs := FPendingLogMsgs.ToStringArray;
      FPendingLogMsgs.Clear;

      LocalErrors := FPendingErrorMsgs.ToStringArray;
      FPendingErrorMsgs.Clear;

      SetLength(LocalReceived, FPendingReceivedItems.Count);
      for I := 0 to FPendingReceivedItems.Count - 1 do
        LocalReceived[I] := FPendingReceivedItems[I];
      FPendingReceivedItems.Clear;

      SetLength(LocalProgress, FPendingProgressEvents.Count);
      for I := 0 to FPendingProgressEvents.Count - 1 do
        LocalProgress[I] := FPendingProgressEvents[I];
      FPendingProgressEvents.Clear;
    finally
      FFlushLock.Leave;
    end;

    for I := 0 to High(LocalLogs) do
      InvokeLog(LocalLogs[I]);

    for I := 0 to High(LocalErrors) do
      InvokeError(LocalErrors[I]);

    for I := 0 to High(LocalReceived) do
      InvokeReceived(LocalReceived[I]);

    for I := 0 to High(LocalProgress) do
      InvokeProgress(LocalProgress[I].FileName, LocalProgress[I].Progress);
  end;
end;


procedure TQuickShareManager.InvokeLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

procedure TQuickShareManager.InvokeError(const Msg: string);
begin
  if Assigned(FOnError) then
    FOnError(Self, Msg);
end;

procedure TQuickShareManager.InvokeReceived(Item: TQuickShareItem);
begin
  if Assigned(FOnReceived) then
    FOnReceived(Self, Item);
end;

procedure TQuickShareManager.InvokeProgress(const FileName: string; Progress: Integer);
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, FileName, Progress);
end;

procedure TQuickShareManager.DoLog(const Msg: string);
begin
  if not Assigned(FOnLog) then Exit;

  FFlushLock.Enter;
  try
    FPendingLogMsgs.Add(Msg);
  finally
    FFlushLock.Leave;
  end;

  ScheduleFlushPendingCallbacks;
end;

procedure TQuickShareManager.DoError(const Msg: string);
begin
  if not Assigned(FOnError) then Exit;

  FFlushLock.Enter;
  try
    FPendingErrorMsgs.Add(Msg);
  finally
    FFlushLock.Leave;
  end;

  ScheduleFlushPendingCallbacks;
end;

procedure TQuickShareManager.DoReceived(Item: TQuickShareItem);
begin
  // 播放声音提示（根据配置）
  if AppConfig.QuickShare.EnableSoundNotification then
    TSoundNotification.Play(sntQuickShareReceived);

  if not Assigned(FOnReceived) then Exit;

  FFlushLock.Enter;
  try
    FPendingReceivedItems.Add(Item);
  finally
    FFlushLock.Leave;
  end;

  ScheduleFlushPendingCallbacks;
end;

procedure TQuickShareManager.DoProgress(const FileName: string; Progress: Integer);
var
  ProgressEvent: TPendingProgressEvent;
begin
  if not Assigned(FOnProgress) then Exit;

  ProgressEvent.FileName := FileName;
  ProgressEvent.Progress := Progress;

  FFlushLock.Enter;
  try
    FPendingProgressEvents.Add(ProgressEvent);
  finally
    FFlushLock.Leave;
  end;

  ScheduleFlushPendingCallbacks;
end;

function TQuickShareManager.GenerateID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := Copy(GUIDToString(GUID), 2, 8);
end;

procedure TQuickShareManager.SetSyncthingAPI(AApi: TSyncthingAPI);
begin
  FSyncthingAPI := AApi;
end;

// 确保 QuickShare 目录已注册为 Syncthing 共享 folder。
// 若 Syncthing 未连接或注册失败,返回 False 由调用方决定是否继续。
function TQuickShareManager.EnsureQuickShareFolder: Boolean;
var
  Folders: TObjectList<TSTFolder>;
  Folder: TSTFolder;
  Status: TSTSystemStatus;
  LocalID: string;
  RemoteDevices: TObjectList<TSTDevice>;
  RemoteDeviceIDs: TArray<string>;
  I: Integer;
  Found: Boolean;
begin
  Result := True;
  if (FSyncthingAPI = nil) or not FSyncthingAPI.Connected then
  begin
    DoLog(T('QuickShare.NoSyncthing'));
    Exit(False);
  end;

  // 已缓存 folder ID,直接视为已注册
  if FQuickShareFolderID <> '' then
    Exit(True);

  // 先看是否已注册过 quickshare folder
  Folders := FSyncthingAPI.GetFolders;
  Found := False;
  for Folder in Folders do
    if SameText(Folder.FolderID, QUICKSHARE_FOLDER_ID) then
    begin
      Found := True;
      FQuickShareFolderID := QUICKSHARE_FOLDER_ID;
      Break;
    end;

  if Found then
    Exit(True);

  // 未注册,创建专用 folder,共享给本机 + 所有已配置远程设备。
  // 与 uTaskManager.StartRemoteTask 构造的 DeviceList 一致:[本机, 远程1, 远程2...]
  LocalID := '';
  Status := FSyncthingAPI.GetSystemStatus;
  if Status <> nil then
    LocalID := Status.MyID;

  Folder := TSTFolder.Create;
  try
    Folder.FolderID := QUICKSHARE_FOLDER_ID;
    Folder.DisplayLabel := T('QuickShare.FolderLabel');
    Folder.Path := FQuickSharePath;
    // 本机槽位(与远程任务一致);LocalID 取不到时留空由服务端补齐
    SetLength(RemoteDeviceIDs, 0);
    if LocalID <> '' then
    begin
      SetLength(RemoteDeviceIDs, 1);
      RemoteDeviceIDs[0] := LocalID;
    end;
    // 追加所有已配置设备(排除本机,避免重复)
    RemoteDevices := FSyncthingAPI.Devices;
    for I := 0 to RemoteDevices.Count - 1 do
      if (RemoteDevices[I].DeviceID <> '') and (RemoteDevices[I].DeviceID <> LocalID) then
      begin
        SetLength(RemoteDeviceIDs, Length(RemoteDeviceIDs) + 1);
        RemoteDeviceIDs[High(RemoteDeviceIDs)] := RemoteDevices[I].DeviceID;
      end;
    Folder.Devices := RemoteDeviceIDs;
    Folder.Paused := False;
    if not FSyncthingAPI.AddFolder(Folder) then
    begin
      DoLog(T('QuickShare.FolderRegisterFailed'));
      Exit(False);
    end;
    FQuickShareFolderID := QUICKSHARE_FOLDER_ID;
  finally
    Folder.Free;
  end;

  Result := True;
end;

// 内部方法：实际执行文件发送
function TQuickShareManager.DoSendFile(const FilePath: string; Priority: TQuickSharePriority): TQuickShareItem;
var
  DestPath, DestBasePath: string;
  Item: TQuickShareItem;
  PriorityPrefix: string;
  UseE2E: Boolean;
  OriginalFileName: string;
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
    if DeepSyncUnlock.IsFileSizeExceeded(Size) then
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
  
  // 检查 E2E 加密配置
  UseE2E := AppConfig.QuickShare.EnableE2EEncryption and
            (AppConfig.QuickShare.E2ESharedKey <> '');
  if UseE2E and not TQuickShareCrypto.IsKeySet then
  begin
    try
      TQuickShareCrypto.SetSharedKey(AppConfig.QuickShare.E2ESharedKey);
    except
      on E: Exception do
      begin
        DoError(TFmt('QuickShare.E2EKeyError', [E.Message]));
        UseE2E := False;
      end;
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
    
    OriginalFileName := TPath.GetFileName(FilePath);
    DestBasePath := TPath.Combine(FQuickSharePath, PriorityPrefix + TPath.GetFileNameWithoutExtension(FilePath));
    
    // 如果目标已存在，添加时间戳
    if UseE2E then
      DestPath := DestBasePath + TPath.GetExtension(FilePath) + ENCRYPTED_EXT
    else
      DestPath := DestBasePath + TPath.GetExtension(FilePath);
      
    if TFile.Exists(DestPath) then
    begin
      DestBasePath := TPath.Combine(FQuickSharePath,
        PriorityPrefix + TPath.GetFileNameWithoutExtension(FilePath) + '_' +
        FormatDateTime('hhnnss', Now));
      if UseE2E then
        DestPath := DestBasePath + TPath.GetExtension(FilePath) + ENCRYPTED_EXT
      else
        DestPath := DestBasePath + TPath.GetExtension(FilePath);
    end;
    
    // 根据传输模式预留 TCP 直传扩展点（当前仍通过 Syncthing 目录拷贝）
    case FTransferMode of
      qtmSyncthing:
        begin
          DoProgress(OriginalFileName, 0);
          // 发送前确保 QuickShare 目录已注册为 Syncthing 共享 folder。
          // 未注册则文件只会落在本机,对端永远收不到 —— 这就是"假成功"。
          if not EnsureQuickShareFolder then
          begin
            DoError(T('QuickShare.NoSyncthingFolder'));
            DoProgress(OriginalFileName, 100);
            Exit(nil);
          end;
          if UseE2E then
          begin
            // E2E 加密发送
            DestPath := TQuickShareCrypto.EncryptFile(FilePath, DestBasePath + TPath.GetExtension(FilePath));
            DoLog(T('QuickShare.E2EEncrypted'));
          end
          else
            TFile.Copy(FilePath, DestPath);
          // 触发 Syncthing 扫描,让对端能拉取新文件
          if FSyncthingAPI <> nil then
            FSyncthingAPI.ScanFolder(QUICKSHARE_FOLDER_ID);
          DoProgress(OriginalFileName, 100);
        end;
      qtmDirect:
        begin
          DoLog(T('QuickShare.DirectNotImplemented'));
          DoProgress(OriginalFileName, 0);
          if UseE2E then
            DestPath := TQuickShareCrypto.EncryptFile(FilePath, DestBasePath + TPath.GetExtension(FilePath))
          else
            TFile.Copy(FilePath, DestPath);
          DoProgress(OriginalFileName, 100);
        end;
    end;
    
    Item := TQuickShareItem.Create;
    Item.ID := GenerateID;
    Item.ShareType := qstFile;
    Item.FileName := OriginalFileName; // 显示原始文件名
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
    
    // 持久化到 MRU
    SaveHistoryToMRU(Item);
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
  UseE2E: Boolean;
  JSONStr: string;
  EncryptedData: TBytes;
begin
  Result := nil;
  if Text.Trim.IsEmpty then
  begin
    DoError(T('QuickShare.TextEmpty'));
    Exit;
  end;
  
  // 检查 E2E 加密配置
  UseE2E := AppConfig.QuickShare.EnableE2EEncryption and
            (AppConfig.QuickShare.E2ESharedKey <> '');
  if UseE2E and not TQuickShareCrypto.IsKeySet then
  begin
    try
      TQuickShareCrypto.SetSharedKey(AppConfig.QuickShare.E2ESharedKey);
    except
      on E: Exception do
      begin
        DoError(TFmt('QuickShare.E2EKeyError', [E.Message]));
        UseE2E := False;
      end;
    end;
  end;
  
  try
    // 根据优先级添加前缀
    case Priority of
      qspUrgent: PriorityPrefix := '000_URGENT_';
      qspHigh:   PriorityPrefix := '001_HIGH_';
    else
      PriorityPrefix := '';
    end;
    
    // 根据是否加密选择扩展名
    if UseE2E then
      FileName := PriorityPrefix + 'text_' + FormatDateTime('yyyymmdd_hhnnss', Now) + QUICKTEXT_EXT_E2E
    else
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
      
      JSONStr := JSON.ToJSON;
      
      if UseE2E then
      begin
        // E2E 加密文本
        EncryptedData := TQuickShareCrypto.EncryptString(JSONStr);
        // 写入加密数据（Base64 编码）
        TFile.WriteAllText(FilePath, TNetEncoding.Base64.EncodeBytesToString(EncryptedData), TEncoding.UTF8);
        DoLog(T('QuickShare.E2ETextEncrypted'));
      end
      else
        TFile.WriteAllText(FilePath, JSONStr, TEncoding.UTF8);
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
    
    // 持久化到 MRU
    SaveHistoryToMRU(Item);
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
const
  MAX_WAIT_MS = 8000;
var
  ThreadRef: TThread;
begin
  FStopQueue := True;
  FQueueEvent.SetEvent;  // 唤醒线程

  ThreadRef := FQueueThread;
  FQueueThread := nil;

  if Assigned(ThreadRef) then
  begin
    // 等待线程自行退出（优雅关闭，不强制终止）
    ThreadRef.WaitFor;
    ThreadRef.Free;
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
  IsE2E: Boolean;
  EncryptedData, DecryptedData: TBytes;
begin
  Result := nil;
  try
    // 检查是否是加密文本文件
    IsE2E := FilePath.ToLower.EndsWith(QUICKTEXT_EXT_E2E);
    
    Content := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    
    if IsE2E then
    begin
      // 解密文本
      if not TQuickShareCrypto.IsKeySet then
      begin
        if AppConfig.QuickShare.E2ESharedKey <> '' then
          TQuickShareCrypto.SetSharedKey(AppConfig.QuickShare.E2ESharedKey)
        else
        begin
          DoLog(T('QuickShare.E2EKeyNotSet'));
          Exit;
        end;
      end;
      
      try
        EncryptedData := TNetEncoding.Base64.DecodeStringToBytes(Content);
        Content := TQuickShareCrypto.DecryptString(EncryptedData);
        DoLog(T('QuickShare.E2ETextDecrypted'));
      except
        on E: Exception do
        begin
          DoError(TFmt('QuickShare.E2EDecryptFailed', [E.Message]));
          Exit;
        end;
      end;
    end;
    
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
        TThread.Sleep(2000);  // 每2秒扫描一次
      end;
    end);
  FWatchThread.FreeOnTerminate := False;
  FWatchThread.Start;
end;

procedure TQuickShareManager.StopWatching;
const
  MAX_WAIT_MS = 8000;
var
  ThreadRef: TThread;
begin
  FStopWatch := True;

  ThreadRef := FWatchThread;
  FWatchThread := nil;

  if Assigned(ThreadRef) then
  begin
    // 等待线程自行退出（优雅关闭，不强制终止）
    ThreadRef.WaitFor;
    ThreadRef.Free;
  end;
end;

procedure TQuickShareManager.ScanForNewFiles;
var
  Files: TStringDynArray;
  FilePath, FileName, DecryptedPath, FileExt: string;
  FileTime: TDateTime;
  Item: TQuickShareItem;
  IsNew, IsE2EFile, IsE2EText: Boolean;
begin
  if not TDirectory.Exists(FQuickSharePath) then Exit;
  
  try
    Files := TDirectory.GetFiles(FQuickSharePath);
    for FilePath in Files do
    begin
      FileName := TPath.GetFileName(FilePath);
      FileTime := TFile.GetLastWriteTime(FilePath);
      FileExt := TPath.GetExtension(FilePath).ToLower;
      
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
        // 检查文件类型
        IsE2EText := FilePath.ToLower.EndsWith(QUICKTEXT_EXT_E2E);
        IsE2EFile := (FileExt = ENCRYPTED_EXT) and not IsE2EText;
        
        // 检查是否是快传文字文件（包括加密和未加密）
        if (FileExt = QUICKTEXT_EXT) or IsE2EText then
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
            // 持久化到 MRU
            SaveHistoryToMRU(Item);
            DoReceived(Item);
          end;
        end
        else if IsE2EFile then
        begin
          // E2E 加密文件 - 解密后处理
          if not TQuickShareCrypto.IsKeySet then
          begin
            if AppConfig.QuickShare.E2ESharedKey <> '' then
              TQuickShareCrypto.SetSharedKey(AppConfig.QuickShare.E2ESharedKey)
            else
            begin
              DoLog(T('QuickShare.E2EKeyNotSet'));
              Continue;
            end;
          end;
          
          try
            DecryptedPath := TQuickShareCrypto.DecryptFile(FilePath, FQuickSharePath);
            DoLog(TFmt('QuickShare.E2EFileDecrypted', [TPath.GetFileName(DecryptedPath)]));
            
            // 删除加密文件
            TFile.Delete(FilePath);
            
            // 创建历史项
            Item := TQuickShareItem.Create;
            Item.ID := GenerateID;
            Item.ShareType := qstFile;
            Item.FileName := TPath.GetFileName(DecryptedPath);
            Item.FilePath := DecryptedPath;
            Item.FileSize := TFile.GetSize(DecryptedPath);
            Item.Timestamp := Now;
            Item.IsReceived := True;
            
            FLock.Enter;
            try
              FReceivedItems.Add(Item);
              // 更新扫描记录（用解密后的文件名）
              FLastScanFiles.AddOrSetValue(Item.FileName, TFile.GetLastWriteTime(DecryptedPath));
            finally
              FLock.Leave;
            end;
            SaveHistoryToMRU(Item);
            DoReceived(Item);
          except
            on E: Exception do
              DoError(TFmt('QuickShare.E2EDecryptFailed', [E.Message]));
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
          // 持久化到 MRU
          SaveHistoryToMRU(Item);
          DoReceived(Item);
        end;
      end;
    end;
  except
    on E: Exception do
      DoError(TFmt('QuickShare.ScanFolderError', [E.Message]));
  end;
end;

function TQuickShareManager.GetReceivedItems: TArray<TQuickShareItem>;
var
  I, Limit, Count: Integer;
begin
  FLock.Enter;
  try
    // 根据解锁状态限制返回的历史记录数量
    Limit := DeepSyncUnlock.GetHistoryLimit;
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
  MRU: TDeepBaseMRU;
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

  // 从 MRU 中删除
  if Result then
  begin
    try
      MRU := DeepBase.Manager.DeepBase().MRU;
      if MRU <> nil then
        MRU.RemoveMRU(MRU_CATEGORY_RECEIVED, AID);
    except
      // 忽略 MRU 删除失败
    end;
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
var
  MRU: TDeepBaseMRU;
begin
  // Drain pending callbacks first to prevent use-after-free
  FFlushLock.Enter;
  try
    FPendingReceivedItems.Clear;
    FPendingProgressEvents.Clear;
  finally
    FFlushLock.Leave;
  end;

  FLock.Enter;
  try
    FReceivedItems.Clear;
    FSentItems.Clear;
    FLastScanFiles.Clear;
  finally
    FLock.Leave;
  end;
  
  // 清空 MRU 中的历史记录
  try
    MRU := DeepBase.Manager.DeepBase().MRU;
    if MRU <> nil then
    begin
      MRU.ClearMRU(MRU_CATEGORY_RECEIVED);
      MRU.ClearMRU(MRU_CATEGORY_SENT);
    end;
  except
    // 忽略 MRU 清空失败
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

procedure TQuickShareManager.SaveHistoryToMRU(Item: TQuickShareItem);
var
  MRU: TDeepBaseMRU;
  Category: string;
  ItemKey, DisplayName: string;
  JSON: TJSONObject;
begin
  if Item = nil then Exit;
  
  try
    MRU := DeepBase.Manager.DeepBase().MRU;
    if MRU = nil then Exit;
    
    // 确定类别
    if Item.IsReceived then
      Category := MRU_CATEGORY_RECEIVED
    else
      Category := MRU_CATEGORY_SENT;
    
    // ItemKey 使用 ID
    ItemKey := Item.ID;
    
    // DisplayName 存储 JSON 序列化的完整信息
    JSON := TJSONObject.Create;
    try
      JSON.AddPair('id', Item.ID);
      JSON.AddPair('type', Integer(Item.ShareType));
      JSON.AddPair('fileName', Item.FileName);
      JSON.AddPair('filePath', Item.FilePath);
      JSON.AddPair('textContent', Item.TextContent);
      JSON.AddPair('senderDevice', Item.SenderDevice);
      JSON.AddPair('timestamp', DateTimeToStr(Item.Timestamp));
      JSON.AddPair('fileSize', Item.FileSize);
      JSON.AddPair('isReceived', Item.IsReceived);
      JSON.AddPair('priority', Integer(Item.Priority));
      JSON.AddPair('status', Integer(Item.Status));
      DisplayName := JSON.ToJSON;
    finally
      JSON.Free;
    end;
    
    MRU.AddMRU(Category, ItemKey, DisplayName);
  except
    // 忽略 MRU 保存失败，不影响主功能
  end;
end;

procedure TQuickShareManager.LoadHistoryFromMRU;

  function GetJSONStr(AJSON: TJSONObject; const AKey, ADefault: string): string;
  var
    V: TJSONValue;
  begin
    V := AJSON.GetValue(AKey);
    if V <> nil then
      Result := V.Value
    else
      Result := ADefault;
  end;
  
  function GetJSONInt(AJSON: TJSONObject; const AKey: string; ADefault: Integer): Integer;
  var
    V: TJSONValue;
  begin
    V := AJSON.GetValue(AKey);
    if V <> nil then
      Result := StrToIntDef(V.Value, ADefault)
    else
      Result := ADefault;
  end;
  
  function GetJSONInt64(AJSON: TJSONObject; const AKey: string; ADefault: Int64): Int64;
  var
    V: TJSONValue;
  begin
    V := AJSON.GetValue(AKey);
    if V <> nil then
      Result := StrToInt64Def(V.Value, ADefault)
    else
      Result := ADefault;
  end;
  
  function GetJSONBool(AJSON: TJSONObject; const AKey: string; ADefault: Boolean): Boolean;
  var
    V: TJSONValue;
  begin
    V := AJSON.GetValue(AKey);
    if V <> nil then
    begin
      if V is TJSONTrue then
        Result := True
      else if V is TJSONFalse then
        Result := False
      else
        Result := SameText(V.Value, 'true') or (V.Value = '1');
    end
    else
      Result := ADefault;
  end;

var
  MRU: TDeepBaseMRU;
  MRUItems: TMRUItemArray;
  LMRUItem: TMRUItem;
  LJSON: TJSONObject;
  LItem: TQuickShareItem;
  I, Limit: Integer;
  LJSONValue: TJSONValue;
begin
  try
    MRU := DeepBase.Manager.DeepBase().MRU;
    if MRU = nil then Exit;
    
    // 根据解锁状态限制加载的历史记录数量
    Limit := DeepSyncUnlock.GetHistoryLimit;
    
    // 加载接收的历史
    MRUItems := MRU.GetMRUItems(MRU_CATEGORY_RECEIVED, Limit);
    if Length(MRUItems) > 0 then
    begin
      for I := 0 to High(MRUItems) do
      begin
        LMRUItem := MRUItems[I];
        if LMRUItem.DisplayName = '' then Continue;
        
        try
          LJSONValue := TJSONObject.ParseJSONValue(LMRUItem.DisplayName);
          if (LJSONValue = nil) or (not (LJSONValue is TJSONObject)) then
          begin
            LJSONValue.Free;
            Continue;
          end;
          LJSON := TJSONObject(LJSONValue);
          try
            LItem := TQuickShareItem.Create;
            LItem.ID := GetJSONStr(LJSON, 'id', LMRUItem.ItemKey);
            LItem.ShareType := TQuickShareType(GetJSONInt(LJSON, 'type', 0));
            LItem.FileName := GetJSONStr(LJSON, 'fileName', '');
            LItem.FilePath := GetJSONStr(LJSON, 'filePath', '');
            LItem.TextContent := GetJSONStr(LJSON, 'textContent', '');
            LItem.SenderDevice := GetJSONStr(LJSON, 'senderDevice', '');
            LItem.Timestamp := StrToDateTimeDef(GetJSONStr(LJSON, 'timestamp', ''), Now);
            LItem.FileSize := GetJSONInt64(LJSON, 'fileSize', 0);
            LItem.IsReceived := GetJSONBool(LJSON, 'isReceived', True);
            LItem.Priority := TQuickSharePriority(GetJSONInt(LJSON, 'priority', 0));
            LItem.Status := TQuickShareStatus(GetJSONInt(LJSON, 'status', 2));
            
            // 验证文件是否仍然存在（对于文件类型）
            if (LItem.ShareType = qstFile) and (not TFile.Exists(LItem.FilePath)) then
            begin
              LItem.Free;
              // 从 MRU 中移除无效项
              MRU.RemoveMRU(MRU_CATEGORY_RECEIVED, LMRUItem.ItemKey);
              Continue;  // LJSON 由 finally 释放
            end;
            
            FLock.Enter;
            try
              FReceivedItems.Add(LItem);
              // 记录文件名以避免重复扫描
              if LItem.FileName <> '' then
                FLastScanFiles.AddOrSetValue(LItem.FileName, LItem.Timestamp);
            finally
              FLock.Leave;
            end;
          finally
            LJSON.Free;
          end;
        except
        end;
      end;
    end;
    
    // 加载发送的历史
    MRUItems := MRU.GetMRUItems(MRU_CATEGORY_SENT, Limit);
    if Length(MRUItems) > 0 then
    begin
      for I := 0 to High(MRUItems) do
      begin
        LMRUItem := MRUItems[I];
        if LMRUItem.DisplayName = '' then Continue;
        
        try
          LJSONValue := TJSONObject.ParseJSONValue(LMRUItem.DisplayName);
          if (LJSONValue = nil) or (not (LJSONValue is TJSONObject)) then
          begin
            LJSONValue.Free;
            Continue;
          end;
          LJSON := TJSONObject(LJSONValue);
          try
            LItem := TQuickShareItem.Create;
            LItem.ID := GetJSONStr(LJSON, 'id', LMRUItem.ItemKey);
            LItem.ShareType := TQuickShareType(GetJSONInt(LJSON, 'type', 0));
            LItem.FileName := GetJSONStr(LJSON, 'fileName', '');
            LItem.FilePath := GetJSONStr(LJSON, 'filePath', '');
            LItem.TextContent := GetJSONStr(LJSON, 'textContent', '');
            LItem.SenderDevice := GetJSONStr(LJSON, 'senderDevice', '');
            LItem.Timestamp := StrToDateTimeDef(GetJSONStr(LJSON, 'timestamp', ''), Now);
            LItem.FileSize := GetJSONInt64(LJSON, 'fileSize', 0);
            LItem.IsReceived := GetJSONBool(LJSON, 'isReceived', False);
            LItem.Priority := TQuickSharePriority(GetJSONInt(LJSON, 'priority', 0));
            LItem.Status := TQuickShareStatus(GetJSONInt(LJSON, 'status', 2));
            
            FLock.Enter;
            try
              FSentItems.Add(LItem);
            finally
              FLock.Leave;
            end;
          finally
            LJSON.Free;
          end;
        except
          // 忽略解析失败的项
        end;
      end;
    end;
    
    DoLog(TFmt('QuickShare.HistoryLoaded', [FReceivedItems.Count, FSentItems.Count]));
  except
    on E: Exception do
      DoLog('QuickShare: Failed to load history from MRU: ' + E.Message);
  end;
end;

end.
