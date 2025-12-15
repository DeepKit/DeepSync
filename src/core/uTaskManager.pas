unit uTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.JSON, System.SyncObjs,
  uNewLocalTaskForm, uNewRemoteTaskForm, uNewCloudTaskForm, uSyncthingModels, uSyncthingAPI,
  uSyncthingProcess, uSyncEngine, uSyncDatabase, uAtomicWrite, uCloudStorageInterface;

type
  TOmniTaskType = (ottLocal, ottRemote, ottCloud);
  TOmniTaskStatus = (otsIdle, otsRunning, otsPaused, otsError, otsComplete);
  
  TOmniTask = class
  private
    FID: string;
    FTaskType: TOmniTaskType;
    FName: string;
    FSourcePath: string;
    FTargetPath: string;
    FStatus: TOmniTaskStatus;
    FProgress: Single;
    FEnabled: Boolean;
    FLastSync: TDateTime;
    FLocalTaskData: TLocalTaskData;
    FRemoteTaskData: TRemoteTaskData;
    FCloudTaskData: TCloudTaskData;
  public
    property ID: string read FID write FID;
    property TaskType: TOmniTaskType read FTaskType write FTaskType;
    property Name: string read FName write FName;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    property Status: TOmniTaskStatus read FStatus write FStatus;
    property Progress: Single read FProgress write FProgress;
    property Enabled: Boolean read FEnabled write FEnabled;
    property LastSync: TDateTime read FLastSync write FLastSync;
    property LocalTaskData: TLocalTaskData read FLocalTaskData write FLocalTaskData;
    property RemoteTaskData: TRemoteTaskData read FRemoteTaskData write FRemoteTaskData;
    property CloudTaskData: TCloudTaskData read FCloudTaskData write FCloudTaskData;
  end;
  
  TTaskChangeEvent = procedure(Sender: TObject; Task: TOmniTask) of object;
  TTaskProgressEvent = procedure(Sender: TObject; Task: TOmniTask; Progress: Single; const CurrentFile: string) of object;
  TLogEvent = procedure(Sender: TObject; const Message: string; Level: Integer) of object;
  
  TTaskManager = class
  private
    FLocalTasks: TObjectList<TOmniTask>;
    FRemoteTasks: TObjectList<TOmniTask>;
    FCloudTasks: TObjectList<TOmniTask>;
    FSyncEngine: TSyncEngine;
    FSyncDatabase: TSyncDatabase;
    FSyncthingProcess: TSyncthingProcess;
    FSyncthingAPI: TSyncthingAPI;
    FDataPath: string;
    FRunningTaskIDs: TList<string>;
    FCancelTokens: TDictionary<string, TEvent>;  // 取消令牌
    FRealtimeEngines: TDictionary<string, uSyncEngine.TSyncTask>;  // 实时同步引擎
    FRealtimeDatabases: TDictionary<string, TSyncDatabase>;  // 实时同步数据库连接
    FIsDestroying: Boolean;
    FOnTaskAdded: TTaskChangeEvent;
    FOnTaskRemoved: TTaskChangeEvent;
    FOnTaskUpdated: TTaskChangeEvent;
    FOnTaskProgress: TTaskProgressEvent;
    FOnLog: TLogEvent;
    
    procedure LoadLocalTasks;                // 从 DataDB 加载（若为空则尝试从旧 JSON 迁移）
    procedure LoadLocalTasksFromJson;        // 仅用于 9.0.2 迁移兼容
    procedure MigrateLocalTasksFromJsonToDatabase(const LegacyFile: string);
    procedure SaveLocalTasks;                // 兼容旧调用，现为 no-op（任务持久化由 DataDB 负责）
    procedure LoadCloudTasks;                // 从 JSON 加载云任务
    procedure SaveCloudTasks;                // 保存云任务到 JSON
    function GenerateTaskID: string;
    procedure DoLog(const AMessage: string; ALevel: Integer = 0);
    procedure DoTaskUpdatedSync(Task: TOmniTask);
    procedure DoTaskProgressSync(Task: TOmniTask; Progress: Single; const CurrentFile: string);
    procedure DoLogSync(const AMessage: string; ALevel: Integer);
    function EnsureSyncthingConnected: Boolean;
    procedure HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);
    procedure HandleSyncthingError(Sender: TObject; const AError: string);
  public
    constructor Create(const ADataPath: string);
    destructor Destroy; override;
    
    function AddLocalTask(const Data: TLocalTaskData): TOmniTask;
    function UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
    function DeleteLocalTask(const TaskID: string): Boolean;
    procedure StartLocalTask(const TaskID: string);
    procedure StopLocalTask(const TaskID: string);
    
    function AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
    function UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
    function DeleteRemoteTask(const TaskID: string): Boolean;
    procedure StartRemoteTask(const TaskID: string);
    procedure StopRemoteTask(const TaskID: string);
    
    function AddCloudTask(const Data: TCloudTaskData): TOmniTask;
    function UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
    function DeleteCloudTask(const TaskID: string): Boolean;
    procedure StartCloudTask(const TaskID: string);
    procedure StopCloudTask(const TaskID: string);
    
    function GetSyncthingDevices: TArray<TSTDevice>;
    function AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
    function RemoveSyncthingDevice(const ADeviceID: string): Boolean;
    function GetSyncthingDeviceList: TObjectList<TSTDevice>;
    
    function GetLocalTasks: TArray<TOmniTask>;
    function GetRemoteTasks: TArray<TOmniTask>;
    function GetCloudTasks: TArray<TOmniTask>;
    function GetAllTasks: TArray<TOmniTask>;
    function GetTaskByID(const TaskID: string): TOmniTask;
    
    function GetRunningCount: Integer;
    function GetPausedCount: Integer;
    function GetTotalTaskCount: Integer;
    function IsTaskRunning(const TaskID: string): Boolean;
    procedure CancelTask(const TaskID: string);
    function IsSyncthingInstalled: Boolean;
    function GetSyncthingPath: string;
    
    property OnTaskAdded: TTaskChangeEvent read FOnTaskAdded write FOnTaskAdded;
    property OnTaskRemoved: TTaskChangeEvent read FOnTaskRemoved write FOnTaskRemoved;
    property OnTaskUpdated: TTaskChangeEvent read FOnTaskUpdated write FOnTaskUpdated;
    property OnTaskProgress: TTaskProgressEvent read FOnTaskProgress write FOnTaskProgress;
    property OnLog: TLogEvent read FOnLog write FOnLog;
    property SyncthingAPI: TSyncthingAPI read FSyncthingAPI;
  end;

implementation

uses
  System.DateUtils,
  UniBase.Manager,
  UniBase.Config,
  UniBase.i18n,
  uAliyunDriveClient,
  uCloudStorageFactory;

function IsPathNested(const Path1, Path2: string): Boolean;
var
  P1, P2: string;
begin
  P1 := IncludeTrailingPathDelimiter(LowerCase(Path1));
  P2 := IncludeTrailingPathDelimiter(LowerCase(Path2));
  Result := (P1 = P2) or P1.StartsWith(P2) or P2.StartsWith(P1);
end;

// 根据文件类型生成过滤规则（包含模式，以分号分隔）
function GetFileCategoryFilter(FileCategory: Integer): string;
begin
  case FileCategory of
    1: // 图片文件
      Result := '*.jpg;*.jpeg;*.png;*.gif;*.bmp;*.tiff;*.webp;*.svg;*.ico;*.raw;*.psd';
    2: // 音乐文件
      Result := '*.mp3;*.wav;*.flac;*.aac;*.ogg;*.wma;*.m4a;*.aiff';
    3: // 视频文件
      Result := '*.mp4;*.avi;*.mkv;*.mov;*.wmv;*.flv;*.webm;*.m4v;*.mpeg';
    4: // 文档文件
      Result := '*.doc;*.docx;*.xls;*.xlsx;*.ppt;*.pptx;*.pdf;*.txt;*.rtf;*.odt;*.ods;*.odp';
    5: // 代码项目 (IncludeAll, 排除常见编译产物)
      Result := '';
  else
    Result := '';  // 自定义/所有文件
  end;
end;

// 根据文件类型生成忽略规则（排除模式）
function GetFileCategoryIgnore(FileCategory: Integer): string;
begin
  case FileCategory of
    5: // 代码项目 - 排除编译产物和常见缓存
      Result := '*.exe;*.dll;*.obj;*.o;*.pdb;*.dcu;*.res;__pycache__;node_modules;.git;.svn;*.pyc;*.class;bin;obj;Debug;Release';
  else
    Result := '';
  end;
end;

constructor TTaskManager.Create(const ADataPath: string);
var
  DBPath: string;
  RelDbPath: string;
begin
  inherited Create;
  FLocalTasks := TObjectList<TOmniTask>.Create(True);
  FRemoteTasks := TObjectList<TOmniTask>.Create(True);
  FCloudTasks := TObjectList<TOmniTask>.Create(True);
  FRunningTaskIDs := TList<string>.Create;
  FCancelTokens := TDictionary<string, TEvent>.Create;
  FRealtimeEngines := TDictionary<string, uSyncEngine.TSyncTask>.Create;
  FRealtimeDatabases := TDictionary<string, TSyncDatabase>.Create;
  FIsDestroying := False;
  
  // 使用 UniBase.Config 管理 DB2 路径，默认 data\omnisync.db（相对 RootPath）
  RelDbPath := GetConfig('DB2.Path', '');
  if RelDbPath = '' then
  begin
    RelDbPath := 'data' + PathDelim + 'omnisync.db';
    SetConfig('DB2.Path', RelDbPath);
  end;
  
  if TPath.IsRelativePath(RelDbPath) then
    DBPath := TPath.Combine(UniBase.Manager.UniBase().RootPath, RelDbPath)
  else
    DBPath := RelDbPath;
  
  FDataPath := TPath.GetDirectoryName(DBPath);
  if (FDataPath <> '') and not TDirectory.Exists(FDataPath) then
    TDirectory.CreateDirectory(FDataPath);
  
  FSyncDatabase := TSyncDatabase.Create(DBPath);
  FSyncDatabase.Connect;
  FSyncEngine := TSyncEngine.CreateWithDatabase(nil, FSyncDatabase);
  
  // 初始化 Syncthing 进程管理和 API
  FSyncthingProcess := TSyncthingProcess.Create;
  FSyncthingAPI := TSyncthingAPI.Create;
  FSyncthingAPI.OnEvent := HandleSyncthingEvent;
  FSyncthingAPI.OnError := HandleSyncthingError;
  
  LoadLocalTasks;
  LoadCloudTasks;
end;

destructor TTaskManager.Destroy;
var
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
begin
  FIsDestroying := True;
  
  // 清理所有取消令牌
  for CancelEvent in FCancelTokens.Values do
    CancelEvent.Free;
  FreeAndNil(FCancelTokens);
  
  // 清理所有实时同步引擎
  for RealtimeEngine in FRealtimeEngines.Values do
  begin
    try
      RealtimeEngine.Stop;
      RealtimeEngine.Free;
    except
    end;
  end;
  FreeAndNil(FRealtimeEngines);
  
  // 清理所有实时同步数据库连接
  for RealtimeDb in FRealtimeDatabases.Values do
  begin
    try
      RealtimeDb.Free;
    except
    end;
  end;
  FreeAndNil(FRealtimeDatabases);
  
  SaveLocalTasks;
  SaveCloudTasks;
  FreeAndNil(FRunningTaskIDs);
  FreeAndNil(FSyncthingAPI);
  FreeAndNil(FSyncthingProcess);
  FreeAndNil(FSyncEngine);
  FreeAndNil(FSyncDatabase);
  FreeAndNil(FLocalTasks);
  FreeAndNil(FRemoteTasks);
  FreeAndNil(FCloudTasks);
  inherited;
end;

function TTaskManager.GenerateTaskID: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := LowerCase(StringReplace(GUIDToString(GUID), '-', '', [rfReplaceAll]));
  Result := Copy(Result, 2, 16);
end;

procedure TTaskManager.DoLog(const AMessage: string; ALevel: Integer);
begin
  if FIsDestroying then
    Exit;

  // Forward to UI (always marshal to main thread)
  if Assigned(FOnLog) then
    TThread.Queue(nil,
      procedure
      begin
        if FIsDestroying then Exit;
        if Assigned(FOnLog) then
          FOnLog(Self, AMessage, ALevel);
      end);

  // Also forward to UniBase logger for persistent logging
  try
    case ALevel of
      0: UBLogger.Info(AMessage, 'OmniSync.TaskManager');
      1: UBLogger.Warn(AMessage, 'OmniSync.TaskManager');
      2: UBLogger.Error(AMessage, 'OmniSync.TaskManager');
    else
      UBLogger.Debug(AMessage, 'OmniSync.TaskManager');
    end;
  except
    // Never raise from logging
  end;
end;

procedure TTaskManager.DoTaskUpdatedSync(Task: TOmniTask);
begin
  TThread.Queue(nil,
    procedure
    begin
      if FIsDestroying then Exit;
      if Assigned(FOnTaskUpdated) then
        FOnTaskUpdated(Self, Task);
    end);
end;

procedure TTaskManager.DoTaskProgressSync(Task: TOmniTask; Progress: Single; const CurrentFile: string);
begin
  TThread.Queue(nil,
    procedure
    begin
      if FIsDestroying then Exit;
      if Assigned(FOnTaskProgress) then
        FOnTaskProgress(Self, Task, Progress, CurrentFile);
    end);
end;

procedure TTaskManager.DoLogSync(const AMessage: string; ALevel: Integer);
begin
  TThread.Queue(nil,
    procedure
    begin
      if FIsDestroying then Exit;
      DoLog(AMessage, ALevel);
    end);
end;

function TTaskManager.EnsureSyncthingConnected: Boolean;
begin
  Result := False;
  
  // 已连接则直接返回
  if FSyncthingAPI.Connected then
    Exit(True);
  
  // 加载 API Key
  if FSyncthingAPI.ApiKey = '' then
  begin
    if not FSyncthingAPI.LoadApiKey then
    begin
      DoLog(T('TaskManager.Core.SyncthingApiKeyFailed'), 2);
      Exit;
    end;
  end;
  
  // 检查 Syncthing 是否在运行
  if not FSyncthingAPI.IsRunning then
  begin
    // 尝试启动
    if FSyncthingProcess.FindSyncthing then
    begin
      DoLog(T('TaskManager.Core.SyncthingStarting'), 0);
      if not FSyncthingProcess.Start then
      begin
        DoLog(T('TaskManager.Core.SyncthingStartFailed'), 2);
        Exit;
      end;
      Sleep(2000);  // 等待启动
    end
    else
    begin
      DoLog(T('TaskManager.Core.SyncthingNotFound'), 2);
      Exit;
    end;
  end;
  
  // 连接 API
  Result := FSyncthingAPI.Connect;
  if Result then
    DoLog(TFmt('TaskManager.Core.SyncthingConnected', [Copy(FSyncthingAPI.SystemStatus.MyID, 1, 7)]), 0)
  else
    DoLog(T('TaskManager.Core.SyncthingConnectionFailed'), 2);
end;

procedure TTaskManager.HandleSyncthingEvent(Sender: TObject; const AEvent: TSTEvent);
var
  Task: TOmniTask;
  FolderID, DeviceID, DeviceName, FileName, FromState, ToState: string;
  Completion: Double;
  NeedBytes, GlobalBytes: Int64;
begin
  // 根据事件类型更新任务状态
  if AEvent.EventType = TSTEventTypes.FolderCompletion then
  begin
    // 文件夹同步进度
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    Completion := AEvent.Data.GetValue<Double>('completion', 0);
    NeedBytes := AEvent.Data.GetValue<Int64>('needBytes', 0);
    GlobalBytes := AEvent.Data.GetValue<Int64>('globalBytes', 0);
    
    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        Task.FProgress := Completion;
        if Completion >= 100 then
        begin
          Task.FStatus := otsComplete;
          DoLog(TFmt('TaskManager.Core.SyncthingRemoteSyncCompleted', [Task.Name]), 0);
        end
        else if Completion > 0 then
        begin
          Task.FStatus := otsRunning;
          // 显示进度信息
          if (GlobalBytes > 0) and (NeedBytes > 0) then
            DoLog(TFmt('TaskManager.Core.SyncthingRemoteSyncProgress', 
              [Task.Name, Completion, NeedBytes / (1024 * 1024)]), 0);
        end;
        
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
        Break;
      end;
    end;
  end
  else if AEvent.EventType = TSTEventTypes.FolderSummary then
  begin
    // 文件夹摘要更新
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        // 触发 UI 更新
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
        Break;
      end;
    end;
  end
  else if AEvent.EventType = TSTEventTypes.DeviceConnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DeviceName := AEvent.Data.GetValue<string>('deviceName', DeviceID);
    DoLog(TFmt('TaskManager.Core.SyncthingDeviceConnected', [DeviceName]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.DeviceDisconnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DoLog(TFmt('TaskManager.Core.SyncthingDeviceDisconnected', [Copy(DeviceID, 1, 7)]), 1);
  end
  else if AEvent.EventType = TSTEventTypes.ItemFinished then
  begin
    // 文件同步完成
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FileName := AEvent.Data.GetValue<string>('item', '');
    if FileName <> '' then
      DoLog(TFmt('TaskManager.Core.SyncthingFileSynced', [ExtractFileName(FileName)]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.StateChanged then
  begin
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FromState := AEvent.Data.GetValue<string>('from', '');
    ToState := AEvent.Data.GetValue<string>('to', '');
    
    for Task in FRemoteTasks do
    begin
      if Task.RemoteTaskData.FolderID = FolderID then
      begin
        // 根据状态更新任务
        if ToState = 'syncing' then
        begin
          Task.FStatus := otsRunning;
          DoLog(TFmt('TaskManager.Core.SyncthingSyncing', [Task.Name]), 0);
        end
        else if ToState = 'idle' then
        begin
          if Task.FProgress >= 100 then
            Task.FStatus := otsComplete
          else
            Task.FStatus := otsIdle;
        end
        else if ToState = 'scanning' then
          DoLog(TFmt('TaskManager.Core.SyncthingScanning', [Task.Name]), 0)
        else if ToState = 'error' then
        begin
          Task.FStatus := otsError;
          DoLog(TFmt('TaskManager.Core.SyncthingError', [Task.Name]), 2);
        end;
        
        if Assigned(FOnTaskUpdated) then
          FOnTaskUpdated(Self, Task);
        Break;
      end;
    end;
  end;
end;

procedure TTaskManager.HandleSyncthingError(Sender: TObject; const AError: string);
begin
  DoLog(TFmt('TaskManager.Core.SyncthingError2', [AError]), 2);
end;

procedure TTaskManager.LoadLocalTasks;
var
  DbTasks: TArray<uSyncDatabase.TSyncTask>;
  DbTask: uSyncDatabase.TSyncTask;
  Task: TOmniTask;
  LegacyFile: string;
begin
  // 先尝试从 DataDB 加载
  FLocalTasks.Clear;
  try
    DbTasks := FSyncDatabase.GetAllSyncTasks;
    for DbTask in DbTasks do
    begin
      Task := TOmniTask.Create;
      Task.FID := IntToStr(DbTask.TaskID);
      Task.FTaskType := ottLocal;
      Task.FName := DbTask.Name;
      Task.FSourcePath := DbTask.SourcePath;
      Task.FTargetPath := DbTask.TargetPath;
      Task.FEnabled := DbTask.IsEnabled;
      Task.FStatus := otsIdle;
      
      Task.FLocalTaskData.TaskName := Task.FName;
      Task.FLocalTaskData.SourcePath := Task.FSourcePath;
      Task.FLocalTaskData.TargetPath := Task.FTargetPath;
      Task.FLocalTaskData.SyncMode := Integer(DbTask.SyncMode);
      Task.FLocalTaskData.SyncDirection := Integer(DbTask.SyncDirection);
      Task.FLocalTaskData.FileCategory := Integer(DbTask.FileType);
      Task.FLocalTaskData.Enabled := Task.FEnabled;
      
      FLocalTasks.Add(Task);
    end;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadingDbFailed', [E.Message]), 2);
  end;

  if FLocalTasks.Count > 0 then
  begin
    DoLog(TFmt('TaskManager.Core.LoadingFromDb', [FLocalTasks.Count]), 0);
    Exit;
  end;

  // 如果数据库为空，尝试从旧 JSON 迁移（9.0.2）
  LegacyFile := TPath.Combine(FDataPath, 'local_tasks.json');
  if TFile.Exists(LegacyFile) then
  begin
    LoadLocalTasksFromJson;
    if FLocalTasks.Count > 0 then
      MigrateLocalTasksFromJsonToDatabase(LegacyFile);
  end;
end;

procedure TTaskManager.LoadLocalTasksFromJson;
var
  FilePath, JSONStr: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  I: Integer;
begin
  FilePath := TPath.Combine(FDataPath, 'local_tasks.json');
  if not TFile.Exists(FilePath) then Exit;
  
  try
    JSONStr := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JSONArr := TJSONObject.ParseJSONValue(JSONStr) as TJSONArray;
    if not Assigned(JSONArr) then Exit;
    
    try
      for I := 0 to JSONArr.Count - 1 do
      begin
        JSONObj := JSONArr.Items[I] as TJSONObject;
        Task := TOmniTask.Create;
        Task.FID := JSONObj.GetValue<string>('id', '');
        Task.FTaskType := ottLocal;
        Task.FName := JSONObj.GetValue<string>('name', '');
        Task.FSourcePath := JSONObj.GetValue<string>('source', '');
        Task.FTargetPath := JSONObj.GetValue<string>('target', '');
        Task.FEnabled := JSONObj.GetValue<Boolean>('enabled', True);
        Task.FStatus := otsIdle;
        
        Task.FLocalTaskData.TaskName := Task.FName;
        Task.FLocalTaskData.SourcePath := Task.FSourcePath;
        Task.FLocalTaskData.TargetPath := Task.FTargetPath;
        Task.FLocalTaskData.SyncMode := JSONObj.GetValue<Integer>('syncMode', 0);
        // 旧 JSON 中未保存 SyncDirection，保留默认值 0（源→目标）
        Task.FLocalTaskData.FileCategory := JSONObj.GetValue<Integer>('fileCategory', 0);
        Task.FLocalTaskData.Enabled := Task.FEnabled;
        
        FLocalTasks.Add(Task);
      end;
    finally
      JSONArr.Free;
    end;
    
    DoLog(TFmt('TaskManager.Core.LoadingFromJson', [FLocalTasks.Count]), 0);
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadingOldVersionFailed', [E.Message]), 2);
  end;
end;

procedure TTaskManager.MigrateLocalTasksFromJsonToDatabase(const LegacyFile: string);
var
  Task: TOmniTask;
  DbTask: uSyncDatabase.TSyncTask;
  NewID: Integer;
begin
  if not Assigned(FSyncDatabase) then Exit;
  
  for Task in FLocalTasks do
  begin
    if Task.TaskType <> ottLocal then
      Continue;
    FillChar(DbTask, SizeOf(DbTask), 0);
    DbTask.TaskID := 0;
    DbTask.Name := Task.Name;
    DbTask.SourcePath := Task.SourcePath;
    DbTask.TargetPath := Task.TargetPath;
    DbTask.SyncMode := uSyncDatabase.TSyncMode(Task.LocalTaskData.SyncMode);
    DbTask.SyncDirection := uSyncDatabase.sdSourceToTarget; // 旧版未保存方向，统一按源→目标处理
    DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
    DbTask.IsEnabled := Task.Enabled;
    DbTask.FilterRules := '';
    DbTask.PresetID := 0;
    DbTask.FileType := uSyncDatabase.TFileCategory(Task.LocalTaskData.FileCategory);
    DbTask.UseHashComparison := False;
    DbTask.HashOption := 1;
    
    try
      NewID := FSyncDatabase.CreateSyncTask(DbTask);
    except
      on E: Exception do
      begin
        DoLog(TFmt('TaskManager.Core.MigrateTaskError', [Task.Name, E.Message]), 2);
        Continue;
      end;
    end;
    
    if NewID > 0 then
      Task.FID := IntToStr(NewID)
    else
      DoLog(TFmt('TaskManager.Core.MigrateTaskNoId', [Task.Name]), 2);
  end;

  // 迁移完成后删除旧 JSON，避免重复迁移
  try
    if TFile.Exists(LegacyFile) then
      TFile.Delete(LegacyFile);
  except
    // 删除失败不影响后续运行
  end;
  
  DoLog(T('TaskManager.Core.MigratedLocalTasks'), 0);
end;

procedure TTaskManager.SaveLocalTasks;
begin
  // 9.0.2 起，局域网任务改由 DataDB (TSyncDatabase.sync_tasks) 持久化，
  // 此方法仅为兼容旧调用，不再写入 local_tasks.json。
end;

procedure TTaskManager.LoadCloudTasks;
var
  FilePath, JSONStr: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  I, DirInt: Integer;
  TypeStr: string;
begin
  FCloudTasks.Clear;
  FilePath := TPath.Combine(FDataPath, 'cloud_tasks.json');
  if not TFile.Exists(FilePath) then Exit;

  try
    JSONStr := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JSONArr := TJSONObject.ParseJSONValue(JSONStr) as TJSONArray;
    if not Assigned(JSONArr) then Exit;

    try
      for I := 0 to JSONArr.Count - 1 do
      begin
        JSONObj := JSONArr.Items[I] as TJSONObject;
        Task := TOmniTask.Create;
        Task.FID := JSONObj.GetValue<string>('id', '');
        Task.FTaskType := ottCloud;
        Task.FName := JSONObj.GetValue<string>('name', '');
        Task.FSourcePath := JSONObj.GetValue<string>('localPath', '');
        Task.FTargetPath := JSONObj.GetValue<string>('remotePath', '');
        Task.FEnabled := JSONObj.GetValue<Boolean>('enabled', True);
        Task.FStatus := otsIdle;

        Task.FCloudTaskData.TaskName := Task.FName;
        Task.FCloudTaskData.LocalPath := Task.FSourcePath;
        Task.FCloudTaskData.RemotePath := JSONObj.GetValue<string>('remotePath', '');
        Task.FCloudTaskData.RemoteFolderId := JSONObj.GetValue<string>('remoteFolderId', '');
        Task.FCloudTaskData.RemoteBucketOrDrive := JSONObj.GetValue<string>('driveId', '');
        Task.FCloudTaskData.Enabled := Task.FEnabled;

        TypeStr := JSONObj.GetValue<string>('storageType', 'aliyundrive');
        if SameText(TypeStr, 's3') then
          Task.FCloudTaskData.StorageType := cstS3
        else
          Task.FCloudTaskData.StorageType := cstAliyunDrive;

        DirInt := JSONObj.GetValue<Integer>('direction', 1);
        case DirInt of
          0: Task.FCloudTaskData.Direction := ctdUpload;
          1: Task.FCloudTaskData.Direction := ctdDownload;
        else Task.FCloudTaskData.Direction := ctdTwoWay;
        end;

        // Auth
        Task.FCloudTaskData.DomainId := JSONObj.GetValue<string>('domainId', '');
        Task.FCloudTaskData.ClientId := JSONObj.GetValue<string>('clientId', '');
        Task.FCloudTaskData.AccessToken := JSONObj.GetValue<string>('accessToken', '');
        Task.FCloudTaskData.RefreshToken := JSONObj.GetValue<string>('refreshToken', '');
        Task.FCloudTaskData.TokenExpiresAt := JSONObj.GetValue<Double>('tokenExpiresAt', 0);

        FCloudTasks.Add(Task);
      end;
    finally
      JSONArr.Free;
    end;

    if FCloudTasks.Count > 0 then
      DoLog(TFmt('TaskManager.Core.LoadedCloudTasks', [FCloudTasks.Count]), 0);
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.LoadCloudTasksFailed', [E.Message]), 2);
  end;
end;

procedure TTaskManager.SaveCloudTasks;
var
  FilePath: string;
  JSONArr: TJSONArray;
  JSONObj: TJSONObject;
  Task: TOmniTask;
  DirInt: Integer;
begin
  FilePath := TPath.Combine(FDataPath, 'cloud_tasks.json');

  JSONArr := TJSONArray.Create;
  try
    for Task in FCloudTasks do
    begin
      JSONObj := TJSONObject.Create;
      JSONObj.AddPair('id', Task.ID);
      JSONObj.AddPair('name', Task.Name);
      JSONObj.AddPair('localPath', Task.CloudTaskData.LocalPath);
      JSONObj.AddPair('remotePath', Task.CloudTaskData.RemotePath);
      JSONObj.AddPair('remoteFolderId', Task.CloudTaskData.RemoteFolderId);
      JSONObj.AddPair('driveId', Task.CloudTaskData.RemoteBucketOrDrive);
      JSONObj.AddPair('enabled', Task.Enabled);

      if Task.CloudTaskData.StorageType = cstS3 then
        JSONObj.AddPair('storageType', 's3')
      else
        JSONObj.AddPair('storageType', 'aliyundrive');

      case Task.CloudTaskData.Direction of
        ctdUpload: DirInt := 0;
        ctdDownload: DirInt := 1;
      else DirInt := 2;
      end;
      JSONObj.AddPair('direction', TJSONNumber.Create(DirInt));

      // Auth
      JSONObj.AddPair('domainId', Task.CloudTaskData.DomainId);
      JSONObj.AddPair('clientId', Task.CloudTaskData.ClientId);
      JSONObj.AddPair('accessToken', Task.CloudTaskData.AccessToken);
      JSONObj.AddPair('refreshToken', Task.CloudTaskData.RefreshToken);
      JSONObj.AddPair('tokenExpiresAt', TJSONNumber.Create(Task.CloudTaskData.TokenExpiresAt));

      JSONArr.AddElement(JSONObj);
    end;

    try
      TFile.WriteAllText(FilePath, JSONArr.ToJSON, TEncoding.UTF8);
    except
      on E: Exception do
        DoLog(TFmt('TaskManager.Core.SaveCloudTasksFailed', [E.Message]), 2);
    end;
  finally
    JSONArr.Free;
  end;
end;

function TTaskManager.AddLocalTask(const Data: TLocalTaskData): TOmniTask;
var
  DbTask: uSyncDatabase.TSyncTask;
  NewID: Integer;
begin
  Result := nil;
  // 检查路径嵌套
  if IsPathNested(Data.SourcePath, Data.TargetPath) then
  begin
    DoLog(T('TaskManager.Core.CreateTaskFailed'), 2);
    Exit;
  end;

  // 先写入 DataDB
  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := 0;
  DbTask.Name := Data.TaskName;
  DbTask.SourcePath := Data.SourcePath;
  DbTask.TargetPath := Data.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(Data.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(Data.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := Data.Enabled;
  DbTask.FilterRules := '';
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(Data.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    NewID := FSyncDatabase.CreateSyncTask(DbTask);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.CreateLocalTaskDbError', [E.Message]), 2);
      Exit;
    end;
  end;

  if NewID <= 0 then
  begin
    DoLog(T('TaskManager.Core.CreateLocalTaskNoDb'), 2);
    Exit;
  end;

  // 建立内存对象
  Result := TOmniTask.Create;
  Result.FID := IntToStr(NewID);
  Result.FTaskType := ottLocal;
  Result.FName := Data.TaskName;
  Result.FSourcePath := Data.SourcePath;
  Result.FTargetPath := Data.TargetPath;
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FLocalTaskData := Data;
  
  FLocalTasks.Add(Result);
  DoLog(TFmt('TaskManager.Core.CreatedLocalTask', [Data.TaskName]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
  
  // 任务创建后自动启动同步
  if Result.Enabled then
  begin
    DoLog(TFmt('TaskManager.Core.AutoStartTask', [Data.TaskName]), 0);
    StartLocalTask(Result.ID);
  end;
end;

function TTaskManager.UpdateLocalTask(const TaskID: string; const Data: TLocalTaskData): Boolean;
var
  Task: TOmniTask;
  DbTask: uSyncDatabase.TSyncTask;
  DbID: Integer;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 检查路径嵌套
  if IsPathNested(Data.SourcePath, Data.TargetPath) then
  begin
    DoLog(T('TaskManager.Core.UpdateTaskFailed'), 2);
    Exit;
  end;
  
  // 更新内存对象
  Task.FName := Data.TaskName;
  Task.FSourcePath := Data.SourcePath;
  Task.FTargetPath := Data.TargetPath;
  Task.FEnabled := Data.Enabled;
  Task.FLocalTaskData := Data;

  // 更新 DataDB
  if not TryStrToInt(Task.ID, DbID) then
  begin
    DoLog(TFmt('TaskManager.Core.UpdateLocalTaskInvalidIdFmt', [Task.ID]), 2);
    Exit;
  end;

  FillChar(DbTask, SizeOf(DbTask), 0);
  DbTask.TaskID := DbID;
  DbTask.Name := Data.TaskName;
  DbTask.SourcePath := Data.SourcePath;
  DbTask.TargetPath := Data.TargetPath;
  DbTask.SyncMode := uSyncDatabase.TSyncMode(Data.SyncMode);
  DbTask.SyncDirection := uSyncDatabase.TSyncDirection(Data.SyncDirection);
  DbTask.ConflictStrategy := uSyncDatabase.csSourcePriority;
  DbTask.IsEnabled := Data.Enabled;
  DbTask.FilterRules := '';
  DbTask.PresetID := 0;
  DbTask.FileType := uSyncDatabase.TFileCategory(Data.FileCategory);
  DbTask.UseHashComparison := False;
  DbTask.HashOption := 1;

  try
    if not FSyncDatabase.UpdateSyncTask(DbTask) then
    begin
      DoLog(T('TaskManager.Core.UpdateLocalTaskDbFailed'), 2);
      Exit;
    end;
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.UpdateLocalTaskDbError', [E.Message]), 2);
      Exit;
    end;
  end;
  
  Result := True;
  DoLog(TFmt('TaskManager.Core.UpdatedLocalTask', [Data.TaskName]), 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteLocalTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
  DbID: Integer;
begin
  Result := False;
  for I := FLocalTasks.Count - 1 downto 0 do
  begin
    if FLocalTasks[I].ID = TaskID then
    begin
      Task := FLocalTasks[I];
      
      // 先尝试删除数据库记录
      if TryStrToInt(Task.ID, DbID) then
      begin
        try
          if not FSyncDatabase.DeleteSyncTask(DbID) then
            DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbWarning', [Task.Name]), 1);
        except
          on E: Exception do
            DoLog(TFmt('TaskManager.Core.DeleteLocalTaskDbError', [E.Message]), 2);
        end;
      end;
      
      DoLog(TFmt('TaskManager.Core.DeletedLocalTask', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FLocalTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskSource, TaskTarget: string;
  LocalDatabase: TSyncDatabase;
  DBPath: string;
  CancelEvent: TEvent;
  IsRealtimeMode: Boolean;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 检查是否已在运行
  if FRunningTaskIDs.Contains(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.TaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;
  
  // 检查是否已有实时同步引擎在运行
  if FRealtimeEngines.ContainsKey(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.RealtimeTaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;
  
  // 记录运行中的任务
  FRunningTaskIDs.Add(TaskID);
  
  // 创建取消令牌
  CancelEvent := TEvent.Create(nil, True, False, '');
  FCancelTokens.AddOrSetValue(TaskID, CancelEvent);
  
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(TFmt('TaskManager.Core.StartedLocalTask', [Task.Name]), 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 复制任务参数用于线程
  TaskName := Task.Name;
  TaskSource := Task.SourcePath;
  TaskTarget := Task.TargetPath;
  DBPath := FSyncDatabase.DatabasePath;
  var TaskFileCategory := Task.LocalTaskData.FileCategory;
  var TaskIntID := StrToIntDef(Task.ID, 0);
  var TaskSyncDirection := Task.LocalTaskData.SyncDirection;
  var TaskSyncMode := Task.LocalTaskData.SyncMode;
  IsRealtimeMode := (TaskSyncMode = 1);
  
  // 异步执行同步任务
  TThread.CreateAnonymousThread(
    procedure
    var
      EngineTask: uSyncEngine.TSyncTask;
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
      KeepAlive: Boolean;
    begin
      LocalDatabase := nil;
      EngineTask := nil;
      WasCancelled := False;
      KeepAlive := False;
      try
        // 检查是否在开始前已取消
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
          Exit;
        end;
        
        // 创建独立的数据库连接
        LocalDatabase := TSyncDatabase.Create(DBPath);
        LocalDatabase.Connect;
        
        EngineTask := uSyncEngine.TSyncTask.CreateWithDatabase(LocalDatabase);
        try
          EngineTask.TaskID := TaskIntID;
          EngineTask.Name := TaskName;
          EngineTask.SourcePath := TaskSource;
          EngineTask.TargetPath := TaskTarget;
          // 设置同步模式：0=手动, 1=实时
          if IsRealtimeMode then
            EngineTask.Mode := uSyncDatabase.smRealtime
          else
            EngineTask.Mode := uSyncDatabase.smManual;
          // 设置同步方向：0=源→目标, 1=目标→源, 2=双向
          case TaskSyncDirection of
            0: EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
            1: EngineTask.SyncDirection := uSyncDatabase.sdTargetToSource;
            2: EngineTask.SyncDirection := uSyncDatabase.sdBidirectional;
          else
            EngineTask.SyncDirection := uSyncDatabase.sdSourceToTarget;
          end;
          EngineTask.Enabled := True;
          
          // 设置文件类型过滤规则
          var IgnoreRules := GetFileCategoryIgnore(TaskFileCategory);
          if IgnoreRules <> '' then
            EngineTask.IgnoreRulesText := IgnoreRules;
          
          // 设置取消令牌供引擎检查
          EngineTask.CancelEvent := CancelEvent;
          
          // 先执行一次完整同步
          EngineTask.Execute;
          
          // 检查是否被取消
          if CancelEvent.WaitFor(0) = wrSignaled then
            WasCancelled := True;
          
          // 如果是实时同步模式且未取消，启动文件监控
          if IsRealtimeMode and (not WasCancelled) then
          begin
            // 实时模式：保持 EngineTask/LocalDatabase 存活，并启动文件监控
            KeepAlive := not FIsDestroying;
            if KeepAlive then
            begin
              EngineTask.Start;  // Start 会调用 StartRealtime

              // Register engine/db on main thread (no Synchronize)
              TThread.Queue(nil,
                procedure
                begin
                  if FIsDestroying then Exit;
                  FRealtimeEngines.AddOrSetValue(TaskID, EngineTask);
                  FRealtimeDatabases.AddOrSetValue(TaskID, LocalDatabase);
                  DoLog(TFmt('TaskManager.Core.StartingRealtimeMonitor', [TaskName]), 0);
                end);
            end;
          end;
          
          // 同步完成（禁止 Synchronize）
          TThread.Queue(nil,
            procedure
            var
              Evt: TEvent;
            begin
              if FIsDestroying then Exit;
              
              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                if WasCancelled then
                begin
                  LocalTask.FStatus := otsPaused;
                  DoLog(TFmt('TaskManager.Core.CancelledLocalTask', [TaskName]), 1);
                  FRunningTaskIDs.Remove(TaskID);
                  // 释放取消令牌
                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                  begin
                    FCancelTokens.Remove(TaskID);
                    Evt.Free;
                  end;
                end
                else if IsRealtimeMode and KeepAlive then
                begin
                  // 实时模式：保持运行状态
                  LocalTask.FStatus := otsRunning;
                  LocalTask.FLastSync := Now;
                  DoLog(TFmt('TaskManager.Core.StartedRealtimeSync', [TaskName]), 0);
                  // 不移除 FRunningTaskIDs，不释放取消令牌
                end
                else
                begin
                  // 手动模式：完成后清理
                  LocalTask.FStatus := otsComplete;
                  LocalTask.FProgress := 100;
                  LocalTask.FLastSync := Now;
                  DoLog(TFmt('TaskManager.Core.CompletedLocalTask', [TaskName]), 0);
                  FRunningTaskIDs.Remove(TaskID);
                  // 释放取消令牌
                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                  begin
                    FCancelTokens.Remove(TaskID);
                    Evt.Free;
                  end;
                end;
                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;
            end);
        except
          on E: Exception do
          begin
            TThread.Queue(nil,
              procedure
              var
                Evt: TEvent;
              begin
                if FIsDestroying then Exit;
                
                LocalTask := GetTaskByID(TaskID);
                if Assigned(LocalTask) then
                begin
                  LocalTask.FStatus := otsError;
                  FRunningTaskIDs.Remove(TaskID);
                  // 释放取消令符
                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                  begin
                    FCancelTokens.Remove(TaskID);
                    Evt.Free;
                  end;
                  DoLog(TFmt('TaskManager.Core.FailedLocalTask', [TaskName, E.Message]), 2);
                  if Assigned(FOnTaskUpdated) then
                    FOnTaskUpdated(Self, LocalTask);
                end;
              end);
          end;
        end;
        // 如果不是实时模式或未保持存活，释放资源
        if (EngineTask <> nil) and (not KeepAlive) then
          EngineTask.Free;
      finally
        // 如果不是实时模式或未保持存活，释放数据库连接
        if not KeepAlive then
          FreeAndNil(LocalDatabase);
      end;
    end).Start;
end;

procedure TTaskManager.StopLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
  RealtimeEngine: uSyncEngine.TSyncTask;
  RealtimeDb: TSyncDatabase;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 检查是否有实时同步引擎在运行
  if FRealtimeEngines.TryGetValue(TaskID, RealtimeEngine) then
  begin
    DoLog(TFmt('TaskManager.Core.StoppedRealtimeSync', [Task.Name]), 1);
    try
      RealtimeEngine.Stop;
      RealtimeEngine.Free;
    except
    end;
    FRealtimeEngines.Remove(TaskID);
    
    // 释放对应的数据库连接
    if FRealtimeDatabases.TryGetValue(TaskID, RealtimeDb) then
    begin
      try
        RealtimeDb.Free;
      except
      end;
      FRealtimeDatabases.Remove(TaskID);
    end;
    
    // 释放取消令牌
    if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
    begin
      FCancelTokens.Remove(TaskID);
      CancelEvent.Free;
    end;
    
    FRunningTaskIDs.Remove(TaskID);
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.StoppedRealtimeSync', [Task.Name]), 0);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end
  // 发送取消信号（用于普通同步任务）
  else if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
  begin
    CancelEvent.SetEvent;
    DoLog(TFmt('TaskManager.Core.SendingCancelSignal', [Task.Name]), 1);
  end
  else
  begin
    // 任务未在运行，直接更新状态
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.PausedLocalTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsTaskRunning(const TaskID: string): Boolean;
begin
  Result := FRunningTaskIDs.Contains(TaskID) or FRealtimeEngines.ContainsKey(TaskID);
end;

procedure TTaskManager.CancelTask(const TaskID: string);
var
  Task: TOmniTask;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) then Exit;
  
  if FRunningTaskIDs.Contains(TaskID) then
  begin
    FRunningTaskIDs.Remove(TaskID);
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.CancelledTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsSyncthingInstalled: Boolean;
begin
  Result := FSyncthingProcess.FindSyncthing;
end;

function TTaskManager.GetSyncthingPath: string;
begin
  Result := FSyncthingProcess.SyncthingPath;
end;

function TTaskManager.AddRemoteTask(const Data: TRemoteTaskData): TOmniTask;
begin
  Result := TOmniTask.Create;
  Result.FID := Data.FolderID;
  Result.FTaskType := ottRemote;
  Result.FName := Data.FolderLabel;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := T('TaskManager.Core.RemoteTargetPath');
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FRemoteTaskData := Data;
  
  FRemoteTasks.Add(Result);
  DoLog(TFmt('TaskManager.Core.CreatedRemoteTask', [Data.FolderLabel]), 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.UpdateRemoteTask(const TaskID: string; const Data: TRemoteTaskData): Boolean;
var
  Task: TOmniTask;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  Task.FName := Data.FolderLabel;
  Task.FSourcePath := Data.LocalPath;
  Task.FEnabled := Data.Enabled;
  Task.FRemoteTaskData := Data;
  
  Result := True;
  DoLog(TFmt('TaskManager.Core.UpdatedRemoteTask', [Data.FolderLabel]), 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteRemoteTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
begin
  Result := False;
  for I := FRemoteTasks.Count - 1 downto 0 do
  begin
    if FRemoteTasks[I].ID = TaskID then
    begin
      Task := FRemoteTasks[I];
      DoLog(TFmt('TaskManager.Core.DeletedRemoteTask', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FRemoteTasks.Delete(I);
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
  Folder: TSTFolder;
  DeviceList: TArray<string>;
  I: Integer;
  ErrorMsg: string;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  // 更新状态为正在连接
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(T('TaskManager.Core.RemoteSyncConnecting'), 0);
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 尝试通过 Syncthing API 启动文件夹同步
  try
    if EnsureSyncthingConnected then
    begin
      DoLog(T('TaskManager.Core.RemoteSyncConfiguring'), 0);
      
      // 创建或更新 Syncthing 文件夹
      Folder := TSTFolder.Create;
      try
        Folder.FolderID := Task.RemoteTaskData.FolderID;
        Folder.DisplayLabel := Task.RemoteTaskData.FolderLabel;
        Folder.Path := Task.RemoteTaskData.LocalPath;
        Folder.Paused := False;
        
        // 设置共享设备
        SetLength(DeviceList, Length(Task.RemoteTaskData.DeviceIDs) + 1);
        DeviceList[0] := FSyncthingAPI.SystemStatus.MyID;  // 包含本机
        for I := 0 to High(Task.RemoteTaskData.DeviceIDs) do
          DeviceList[I + 1] := Task.RemoteTaskData.DeviceIDs[I];
        Folder.Devices := DeviceList;
        
        // 添加或更新文件夹
        if FSyncthingAPI.AddFolder(Folder) then
        begin
          Task.FStatus := otsRunning;
          Task.FEnabled := True;
          DoLog(TFmt('TaskManager.Core.RemoteSyncStarted', [Task.Name]), 0);
          
          // 触发扫描
          DoLog(T('TaskManager.Core.RemoteSyncScanning'), 0);
          FSyncthingAPI.ScanFolder(Folder.FolderID);
        end
        else
        begin
          Task.FStatus := otsError;
          ErrorMsg := T('TaskManager.Core.RemoteSyncAddFolderFailed');
          if FSyncthingAPI.LastError <> '' then
            ErrorMsg := ErrorMsg + ': ' + FSyncthingAPI.LastError;
          DoLog(TFmt('TaskManager.Core.RemoteSyncStartFailed', [ErrorMsg]), 2);
        end;
      finally
        Folder.Free;
      end;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := T('TaskManager.Core.RemoteSyncConnectionFailed');
      if FSyncthingAPI.LastError <> '' then
        ErrorMsg := ErrorMsg + ': ' + FSyncthingAPI.LastError;
      DoLog(ErrorMsg, 2);
      DoLog(T('TaskManager.Core.RemoteSyncNotConnectedHint'), 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsError;
      DoLog(TFmt('TaskManager.Core.RemoteSyncStartException', [E.Message]), 2);
      DoLog(T('TaskManager.Core.RemoteSyncRetryHint'), 1);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

procedure TTaskManager.StopRemoteTask(const TaskID: string);
var
  Task: TOmniTask;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottRemote) then Exit;
  
  // 通过 Syncthing API 暂停文件夹
  try
    if EnsureSyncthingConnected then
    begin
      if FSyncthingAPI.PauseFolder(Task.RemoteTaskData.FolderID) then
      begin
        Task.FStatus := otsPaused;
        DoLog(TFmt('TaskManager.Core.RemoteSyncPaused', [Task.Name]), 1);
      end
      else
      begin
        Task.FStatus := otsPaused;  // 即使 API 失败也标记为暂停
        DoLog(TFmt('TaskManager.Core.RemoteSyncPausedApiError', [Task.Name]), 1);
      end;
    end
    else
    begin
      Task.FStatus := otsPaused;
      DoLog(T('TaskManager.Core.RemoteSyncPausedNotConnected'), 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsPaused;
      DoLog(TFmt('TaskManager.Core.RemoteSyncPauseException', [E.Message]), 2);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

{ Cloud Tasks }

function TTaskManager.AddCloudTask(const Data: TCloudTaskData): TOmniTask;
begin
  Result := TOmniTask.Create;
  Result.FID := 'cloud_' + GenerateTaskID;
  Result.FTaskType := ottCloud;
  Result.FName := Data.TaskName;
  Result.FSourcePath := Data.LocalPath;
  Result.FTargetPath := Data.RemoteBucketOrDrive + '/' + Data.RemotePath;
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FCloudTaskData := Data;

  FCloudTasks.Add(Result);
  SaveCloudTasks;  // 持久化
  DoLog(TFmt('TaskManager.Core.CreatedCloudTask', [Data.TaskName]), 0);

  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
end;

function TTaskManager.UpdateCloudTask(const TaskID: string; const Data: TCloudTaskData): Boolean;
var
  Task: TOmniTask;
begin
  Result := False;
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  Task.FName := Data.TaskName;
  Task.FSourcePath := Data.LocalPath;
  Task.FTargetPath := Data.RemoteBucketOrDrive + '/' + Data.RemotePath;
  Task.FEnabled := Data.Enabled;
  Task.FCloudTaskData := Data;

  Result := True;
  SaveCloudTasks;  // 持久化
  DoLog(TFmt('TaskManager.Core.UpdatedCloudTask', [Data.TaskName]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
end;

function TTaskManager.DeleteCloudTask(const TaskID: string): Boolean;
var
  I: Integer;
  Task: TOmniTask;
begin
  Result := False;
  for I := FCloudTasks.Count - 1 downto 0 do
  begin
    if FCloudTasks[I].ID = TaskID then
    begin
      Task := FCloudTasks[I];
      DoLog(TFmt('TaskManager.Core.DeletedCloudTask', [Task.Name]), 0);
      if Assigned(FOnTaskRemoved) then
        FOnTaskRemoved(Self, Task);
      FCloudTasks.Delete(I);
      SaveCloudTasks;  // 持久化
      Result := True;
      Break;
    end;
  end;
end;

procedure TTaskManager.StartCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  TaskName, TaskLocal, TaskRemotePath, TaskDriveId, TaskRemoteFolderId: string;
  TaskDomainId, TaskAccessToken, TaskRefreshToken, TaskClientId: string;
  TaskTokenExpiresAt: TDateTime;
  TaskDirection: TCloudTaskDirection;
  TaskStorageType: TCloudStorageType;
  CancelEvent: TEvent;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  if FRunningTaskIDs.Contains(TaskID) then
  begin
    DoLog(TFmt('TaskManager.Core.TaskAlreadyRunning', [Task.Name]), 1);
    Exit;
  end;

  FRunningTaskIDs.Add(TaskID);

  CancelEvent := TEvent.Create(nil, True, False, '');
  FCancelTokens.AddOrSetValue(TaskID, CancelEvent);

  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog(TFmt('TaskManager.Core.StartedCloudTask', [Task.Name]), 0);

  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);

  // Copy task params
  TaskName := Task.Name;
  TaskLocal := Task.CloudTaskData.LocalPath;
  TaskRemotePath := Task.CloudTaskData.RemotePath;
  TaskRemoteFolderId := Task.CloudTaskData.RemoteFolderId;
  TaskDriveId := Task.CloudTaskData.RemoteBucketOrDrive;
  TaskDirection := Task.CloudTaskData.Direction;
  TaskStorageType := Task.CloudTaskData.StorageType;
  // Auth info
  TaskDomainId := Task.CloudTaskData.DomainId;
  TaskClientId := Task.CloudTaskData.ClientId;
  TaskAccessToken := Task.CloudTaskData.AccessToken;
  TaskRefreshToken := Task.CloudTaskData.RefreshToken;
  TaskTokenExpiresAt := Task.CloudTaskData.TokenExpiresAt;

  TThread.CreateAnonymousThread(
    procedure
    var
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
      Evt: TEvent;
      Cli: TAliyunDriveClient;
      Cfg: TAliyunDriveConfig;
      Items: TArray<TCloudObject>;
      Item: TCloudObject;
      LocalFile: string;
      R: TCloudResult;
      DownloadedCount, TotalCount: Integer;
      ParentFileId: string;
      TokenRefreshed: Boolean;
    begin
      WasCancelled := False;
      Cli := nil;
      TokenRefreshed := False;
      try
        if CancelEvent.WaitFor(0) = wrSignaled then
        begin
          WasCancelled := True;
          Exit;
        end;

        // Only Aliyun Drive is currently supported for cloud download
        if TaskStorageType = cstAliyunDrive then
        begin
          Cfg := TAliyunDriveConfig.Create;
          Cfg.DomainId := TaskDomainId;
          Cfg.DriveId := TaskDriveId;
          Cfg.AccessToken := TaskAccessToken;
          Cfg.RefreshToken := TaskRefreshToken;
          Cfg.TokenExpiresAt := TaskTokenExpiresAt;
          Cli := TAliyunDriveClient.Create(Cfg, True);

          // Check if token is expired or about to expire (within 5 minutes)
          if (TaskTokenExpiresAt > 0) and (TaskTokenExpiresAt < Now + (5 / 1440)) then
          begin
            DoLogSync('Cloud: Token expired or expiring soon, refreshing...', 0);
            R := Cli.RefreshAccessToken(TaskRefreshToken, TaskClientId);
            if R.Success then
            begin
              DoLogSync('Cloud: Token refreshed successfully', 0);
              TokenRefreshed := True;
              // Update task data with new tokens (on main thread)
              TThread.Queue(nil,
                procedure
                var LT: TOmniTask;
                begin
                  if FIsDestroying then Exit;
                  LT := GetTaskByID(TaskID);
                  if Assigned(LT) then
                  begin
                    LT.FCloudTaskData.AccessToken := Cli.Config.AccessToken;
                    LT.FCloudTaskData.RefreshToken := Cli.Config.RefreshToken;
                    LT.FCloudTaskData.TokenExpiresAt := Cli.Config.TokenExpiresAt;
                    SaveCloudTasks;  // 持久化新 Token
                  end;
                end);
            end
            else
            begin
              DoLogSync('Cloud: Token refresh failed - ' + R.ErrorMessage, 2);
              // Continue anyway, maybe the old token still works
            end;
          end;

          if TaskDirection in [ctdDownload, ctdTwoWay] then
          begin
            // 使用 RemoteFolderId（如果有），否则使用 RemotePath，否则默认 'root'
            ParentFileId := TaskRemoteFolderId;
            if ParentFileId = '' then ParentFileId := TaskRemotePath;
            if ParentFileId = '' then ParentFileId := 'root';
            DoLogSync('Cloud: listing remote folder ' + ParentFileId + '...', 0);
            Items := Cli.ListChildren(TaskDriveId, ParentFileId);
            TotalCount := Length(Items);
            DownloadedCount := 0;

            for Item in Items do
            begin
              if CancelEvent.WaitFor(0) = wrSignaled then
              begin
                WasCancelled := True;
                Break;
              end;

              if Item.ObjectType = cotFile then
              begin
                LocalFile := TPath.Combine(TaskLocal, Item.Key);
                DoLogSync('Cloud: downloading ' + Item.Key, 0);
                R := Cli.DownloadFileById(TaskDriveId, Item.ETag, LocalFile);
                if R.Success then
                begin
                  Inc(DownloadedCount);
                  TThread.Queue(nil,
                    procedure
                    var LT: TOmniTask;
                    begin
                      if FIsDestroying then Exit;
                      LT := GetTaskByID(TaskID);
                      if Assigned(LT) then
                      begin
                        if TotalCount > 0 then
                          LT.FProgress := (DownloadedCount / TotalCount) * 100;
                        if Assigned(FOnTaskProgress) then
                          FOnTaskProgress(Self, LT, LT.FProgress, Item.Key);
                      end;
                    end);
                end
                else
                  DoLogSync('Cloud: download failed - ' + R.ErrorMessage, 2);
              end;
            end;
          end;

          // 上传功能
          if TaskDirection in [ctdUpload, ctdTwoWay] then
          begin
            ParentFileId := TaskRemoteFolderId;
            if ParentFileId = '' then ParentFileId := TaskRemotePath;
            if ParentFileId = '' then ParentFileId := 'root';
            DoLogSync('Cloud: scanning local folder for upload...', 0);

            // 扫描本地文件
            var LocalFiles: TArray<string>;
            if TDirectory.Exists(TaskLocal) then
              LocalFiles := TDirectory.GetFiles(TaskLocal, '*', TSearchOption.soTopDirectoryOnly)
            else
              SetLength(LocalFiles, 0);

            TotalCount := Length(LocalFiles);
            var UploadedCount: Integer := 0;

            for var LF in LocalFiles do
            begin
              if CancelEvent.WaitFor(0) = wrSignaled then
              begin
                WasCancelled := True;
                Break;
              end;

              var FileName := TPath.GetFileName(LF);
              DoLogSync('Cloud: uploading ' + FileName, 0);
              var UploadResult := Cli.UploadFile(TaskDriveId, ParentFileId, FileName, LF);
              if UploadResult.Success then
              begin
                Inc(UploadedCount);
                TThread.Queue(nil,
                  procedure
                  var LT: TOmniTask;
                  begin
                    if FIsDestroying then Exit;
                    LT := GetTaskByID(TaskID);
                    if Assigned(LT) then
                    begin
                      if TotalCount > 0 then
                        LT.FProgress := (UploadedCount / TotalCount) * 100;
                      if Assigned(FOnTaskProgress) then
                        FOnTaskProgress(Self, LT, LT.FProgress, FileName);
                    end;
                  end);
              end
              else
                DoLogSync('Cloud: upload failed - ' + UploadResult.ErrorMessage, 2);
            end;
          end;
        end
        else
        begin
          DoLogSync('Cloud: S3 sync not implemented yet', 1);
        end;

        // Completed
        TThread.Queue(nil,
          procedure
          begin
            if FIsDestroying then Exit;

            LocalTask := GetTaskByID(TaskID);
            if Assigned(LocalTask) then
            begin
              if WasCancelled then
              begin
                LocalTask.FStatus := otsPaused;
                DoLog(TFmt('TaskManager.Core.CancelledCloudTask', [TaskName]), 1);
              end
              else
              begin
                LocalTask.FStatus := otsComplete;
                LocalTask.FProgress := 100;
                LocalTask.FLastSync := Now;
                DoLog(TFmt('TaskManager.Core.CompletedCloudTask', [TaskName]), 0);
              end;

              FRunningTaskIDs.Remove(TaskID);
              if FCancelTokens.TryGetValue(TaskID, Evt) then
              begin
                FCancelTokens.Remove(TaskID);
                Evt.Free;
              end;

              if Assigned(FOnTaskUpdated) then
                FOnTaskUpdated(Self, LocalTask);
            end;
          end);
      except
        on E: Exception do
        begin
          TThread.Queue(nil,
            procedure
            begin
              if FIsDestroying then Exit;

              LocalTask := GetTaskByID(TaskID);
              if Assigned(LocalTask) then
              begin
                LocalTask.FStatus := otsError;
                FRunningTaskIDs.Remove(TaskID);
                if FCancelTokens.TryGetValue(TaskID, Evt) then
                begin
                  FCancelTokens.Remove(TaskID);
                  Evt.Free;
                end;
                DoLog(TFmt('TaskManager.Core.FailedCloudTask', [TaskName, E.Message]), 2);
                if Assigned(FOnTaskUpdated) then
                  FOnTaskUpdated(Self, LocalTask);
              end;
            end);
        end;
      end;
      // Cli owns Cfg
      FreeAndNil(Cli);
    end).Start;
end;

procedure TTaskManager.StopCloudTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottCloud) then Exit;

  if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
  begin
    CancelEvent.SetEvent;
    DoLog(TFmt('TaskManager.Core.SendingCancelSignalCloud', [Task.Name]), 1);
  end
  else
  begin
    Task.FStatus := otsPaused;
    DoLog(TFmt('TaskManager.Core.PausedCloudTask', [Task.Name]), 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.GetSyncthingDevices: TArray<TSTDevice>;
var
  Devices: TObjectList<TSTDevice>;
  I: Integer;
begin
  SetLength(Result, 0);
  
  // 尝试连接并获取设备列表
  try
    // 确保 API 已加载 Key
    if FSyncthingAPI.ApiKey = '' then
    begin
      if not FSyncthingAPI.LoadApiKey then
        Exit;  // 无法加载 API Key
    end;
    
    // 检查 Syncthing 是否运行
    if not FSyncthingAPI.IsRunning then
    begin
      // 尝试启动 Syncthing
      if FSyncthingProcess.FindSyncthing then
        FSyncthingProcess.Start
      else
        Exit;  // 找不到 Syncthing
    end;
    
    // 连接并获取设备
    if FSyncthingAPI.Connect then
    begin
      Devices := FSyncthingAPI.GetDevices;
      SetLength(Result, Devices.Count);
      for I := 0 to Devices.Count - 1 do
      begin
        Result[I].DeviceID := Devices[I].DeviceID;
        Result[I].Name := Devices[I].Name;
        Result[I].Connected := Devices[I].Connected;
        Result[I].Addresses := Devices[I].Addresses;
      end;
    end;
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceGetFailed', [E.Message]), 2);
      SetLength(Result, 0);
    end;
  end;
end;

function TTaskManager.AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Result := FSyncthingAPI.AddDevice(ADevice);
      if Result then
        DoLog(TFmt('TaskManager.Core.AddDeviceSuccess', [ADevice.Name]), 0)
      else
        DoLog(TFmt('TaskManager.Core.AddDeviceFailed', [ADevice.Name]), 2);
    end
    else
      DoLog(T('TaskManager.Core.AddDeviceNotConnected'), 2);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.AddDeviceException', [E.Message]), 2);
      Result := False;
    end;
  end;
end;

function TTaskManager.RemoveSyncthingDevice(const ADeviceID: string): Boolean;
begin
  Result := False;
  try
    if EnsureSyncthingConnected then
    begin
      Result := FSyncthingAPI.RemoveDevice(ADeviceID);
      if Result then
        DoLog(TFmt('TaskManager.Core.RemoveDeviceSuccess', [Copy(ADeviceID, 1, 7)]), 0)
      else
        DoLog(T('TaskManager.Core.RemoveDeviceFailed'), 2);
    end
    else
      DoLog(T('TaskManager.Core.RemoveDeviceNotConnected'), 2);
  except
    on E: Exception do
    begin
      DoLog(TFmt('TaskManager.Core.RemoveDeviceException', [E.Message]), 2);
      Result := False;
    end;
  end;
 end;

function TTaskManager.GetSyncthingDeviceList: TObjectList<TSTDevice>;
begin
  Result := nil;
  try
    if EnsureSyncthingConnected then
      Result := FSyncthingAPI.Devices;
  except
    on E: Exception do
      DoLog(TFmt('TaskManager.Core.SyncthingDeviceListGetFailed', [E.Message]), 2);
  end;
end;

function TTaskManager.GetLocalTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FLocalTasks.Count);
  for I := 0 to FLocalTasks.Count - 1 do
    Result[I] := FLocalTasks[I];
end;

function TTaskManager.GetRemoteTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FRemoteTasks.Count);
  for I := 0 to FRemoteTasks.Count - 1 do
    Result[I] := FRemoteTasks[I];
end;

function TTaskManager.GetCloudTasks: TArray<TOmniTask>;
var
  I: Integer;
begin
  SetLength(Result, FCloudTasks.Count);
  for I := 0 to FCloudTasks.Count - 1 do
    Result[I] := FCloudTasks[I];
end;

function TTaskManager.GetAllTasks: TArray<TOmniTask>;
var
  LocalArr, RemoteArr, CloudArr: TArray<TOmniTask>;
  I, Offset: Integer;
begin
  LocalArr := GetLocalTasks;
  RemoteArr := GetRemoteTasks;
  CloudArr := GetCloudTasks;
  SetLength(Result, Length(LocalArr) + Length(RemoteArr) + Length(CloudArr));
  Offset := 0;
  for I := 0 to High(LocalArr) do
    Result[Offset + I] := LocalArr[I];
  Inc(Offset, Length(LocalArr));
  for I := 0 to High(RemoteArr) do
    Result[Offset + I] := RemoteArr[I];
  Inc(Offset, Length(RemoteArr));
  for I := 0 to High(CloudArr) do
    Result[Offset + I] := CloudArr[I];
end;

function TTaskManager.GetTaskByID(const TaskID: string): TOmniTask;
var
  Task: TOmniTask;
begin
  Result := nil;
  for Task in FLocalTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FRemoteTasks do
    if Task.ID = TaskID then Exit(Task);
  for Task in FCloudTasks do
    if Task.ID = TaskID then Exit(Task);
end;

function TTaskManager.GetRunningCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsRunning then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsRunning then Inc(Result);
end;

function TTaskManager.GetPausedCount: Integer;
var
  Task: TOmniTask;
begin
  Result := 0;
  for Task in FLocalTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FRemoteTasks do
    if Task.Status = otsPaused then Inc(Result);
  for Task in FCloudTasks do
    if Task.Status = otsPaused then Inc(Result);
end;

function TTaskManager.GetTotalTaskCount: Integer;
begin
  Result := FLocalTasks.Count + FRemoteTasks.Count + FCloudTasks.Count;
end;

end.
