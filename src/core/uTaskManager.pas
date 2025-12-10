unit uTaskManager;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.JSON, System.SyncObjs,
  uNewLocalTaskForm, uNewRemoteTaskForm, uSyncthingModels, uSyncthingAPI,
  uSyncthingProcess, uSyncEngine, uSyncDatabase, uAtomicWrite;

type
  TOmniTaskType = (ottLocal, ottRemote);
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
  end;
  
  TTaskChangeEvent = procedure(Sender: TObject; Task: TOmniTask) of object;
  TTaskProgressEvent = procedure(Sender: TObject; Task: TOmniTask; Progress: Single; const CurrentFile: string) of object;
  TLogEvent = procedure(Sender: TObject; const Message: string; Level: Integer) of object;
  
  TTaskManager = class
  private
    FLocalTasks: TObjectList<TOmniTask>;
    FRemoteTasks: TObjectList<TOmniTask>;
    FSyncEngine: TSyncEngine;
    FSyncDatabase: TSyncDatabase;
    FSyncthingProcess: TSyncthingProcess;
    FSyncthingAPI: TSyncthingAPI;
    FDataPath: string;
    FRunningTaskIDs: TList<string>;
    FCancelTokens: TDictionary<string, TEvent>;  // 取消令牌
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
    
    function GetSyncthingDevices: TArray<TSTDevice>;
    function AddSyncthingDevice(const ADevice: TSTDevice): Boolean;
    function RemoveSyncthingDevice(const ADeviceID: string): Boolean;
    function GetSyncthingDeviceList: TObjectList<TSTDevice>;
    
    function GetLocalTasks: TArray<TOmniTask>;
    function GetRemoteTasks: TArray<TOmniTask>;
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
  UniBase.Config;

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
  FRunningTaskIDs := TList<string>.Create;
  FCancelTokens := TDictionary<string, TEvent>.Create;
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
end;

destructor TTaskManager.Destroy;
var
  CancelEvent: TEvent;
begin
  FIsDestroying := True;
  // 清理所有取消令牌
  for CancelEvent in FCancelTokens.Values do
    CancelEvent.Free;
  FreeAndNil(FCancelTokens);
  
  SaveLocalTasks;
  FreeAndNil(FRunningTaskIDs);
  FreeAndNil(FSyncthingAPI);
  FreeAndNil(FSyncthingProcess);
  FreeAndNil(FSyncEngine);
  FreeAndNil(FSyncDatabase);
  FreeAndNil(FLocalTasks);
  FreeAndNil(FRemoteTasks);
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
  // Forward to UI
  if Assigned(FOnLog) then
    FOnLog(Self, AMessage, ALevel);
  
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
  TThread.Synchronize(nil,
    procedure
    begin
      if Assigned(FOnTaskUpdated) then
        FOnTaskUpdated(Self, Task);
    end);
end;

procedure TTaskManager.DoTaskProgressSync(Task: TOmniTask; Progress: Single; const CurrentFile: string);
begin
  TThread.Synchronize(nil,
    procedure
    begin
      if Assigned(FOnTaskProgress) then
        FOnTaskProgress(Self, Task, Progress, CurrentFile);
    end);
end;

procedure TTaskManager.DoLogSync(const AMessage: string; ALevel: Integer);
begin
  TThread.Synchronize(nil,
    procedure
    begin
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
      DoLog('Syncthing: 无法加载 API Key，请检查配置', 2);
      Exit;
    end;
  end;
  
  // 检查 Syncthing 是否在运行
  if not FSyncthingAPI.IsRunning then
  begin
    // 尝试启动
    if FSyncthingProcess.FindSyncthing then
    begin
      DoLog('Syncthing: 正在启动服务...', 0);
      if not FSyncthingProcess.Start then
      begin
        DoLog('Syncthing: 启动失败', 2);
        Exit;
      end;
      Sleep(2000);  // 等待启动
    end
    else
    begin
      DoLog('Syncthing: 未找到 syncthing.exe', 2);
      Exit;
    end;
  end;
  
  // 连接 API
  Result := FSyncthingAPI.Connect;
  if Result then
    DoLog('Syncthing: 已连接 (ID: ' + Copy(FSyncthingAPI.SystemStatus.MyID, 1, 7) + '...)', 0)
  else
    DoLog('Syncthing: 连接 API 失败', 2);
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
          DoLog(Format('远程同步完成: %s', [Task.Name]), 0);
        end
        else if Completion > 0 then
        begin
          Task.FStatus := otsRunning;
          // 显示进度信息
          if (GlobalBytes > 0) and (NeedBytes > 0) then
            DoLog(Format('%s: %.1f%% (剩余 %.2f MB)', 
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
    DoLog(Format('🟢 设备已连接: %s', [DeviceName]), 0);
  end
  else if AEvent.EventType = TSTEventTypes.DeviceDisconnected then
  begin
    DeviceID := AEvent.Data.GetValue<string>('id', '');
    DoLog(Format('🔴 设备已断开: %s', [Copy(DeviceID, 1, 7) + '...']), 1);
  end
  else if AEvent.EventType = TSTEventTypes.ItemFinished then
  begin
    // 文件同步完成
    FolderID := AEvent.Data.GetValue<string>('folder', '');
    FileName := AEvent.Data.GetValue<string>('item', '');
    if FileName <> '' then
      DoLog(Format('✓ 文件同步: %s', [ExtractFileName(FileName)]), 0);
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
          DoLog(Format('🔄 正在同步: %s', [Task.Name]), 0);
        end
        else if ToState = 'idle' then
        begin
          if Task.FProgress >= 100 then
            Task.FStatus := otsComplete
          else
            Task.FStatus := otsIdle;
        end
        else if ToState = 'scanning' then
          DoLog(Format('🔍 正在扫描: %s', [Task.Name]), 0)
        else if ToState = 'error' then
        begin
          Task.FStatus := otsError;
          DoLog(Format('❌ 同步错误: %s', [Task.Name]), 2);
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
  DoLog('Syncthing 错误: ' + AError, 2);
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
      DoLog('从数据库加载局域网任务失败: ' + E.Message, 2);
  end;

  if FLocalTasks.Count > 0 then
  begin
    DoLog(Format('已从数据库加载 %d 个局域网同步任务', [FLocalTasks.Count]), 0);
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
    
    DoLog(Format('已从 local_tasks.json 加载 %d 个局域网同步任务（待迁移到 DataDB）', [FLocalTasks.Count]), 0);
  except
    on E: Exception do
      DoLog('加载旧版局域网任务失败: ' + E.Message, 2);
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
        DoLog('迁移任务到数据库失败: ' + Task.Name + ' - ' + E.Message, 2);
        Continue;
      end;
    end;
    
    if NewID > 0 then
      Task.FID := IntToStr(NewID)
    else
      DoLog('迁移任务到数据库失败: ' + Task.Name + '（CreateSyncTask 返回非正值）', 2);
  end;

  // 迁移完成后删除旧 JSON，避免重复迁移
  try
    if TFile.Exists(LegacyFile) then
      TFile.Delete(LegacyFile);
  except
    // 删除失败不影响后续运行
  end;
  
  DoLog('已将局域网任务从 local_tasks.json 迁移到 DataDB（sync_tasks 表）', 0);
end;

procedure TTaskManager.SaveLocalTasks;
begin
  // 9.0.2 起，局域网任务改由 DataDB (TSyncDatabase.sync_tasks) 持久化，
  // 此方法仅为兼容旧调用，不再写入 local_tasks.json。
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
    DoLog('创建任务失败: 源目录和目标目录不能相同或相互包含', 2);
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
      DoLog('创建局域网任务失败（数据库错误）: ' + E.Message, 2);
      Exit;
    end;
  end;

  if NewID <= 0 then
  begin
    DoLog('创建局域网任务失败: 无法写入数据库', 2);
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
  DoLog('创建局域网任务: ' + Data.TaskName, 0);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self, Result);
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
    DoLog('更新任务失败: 源目录和目标目录不能相同或相互包含', 2);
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
    DoLog('更新局域网任务失败: 无效的任务 ID（非数字）: ' + Task.ID, 2);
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
      DoLog('更新局域网任务失败: 数据库更新失败', 2);
      Exit;
    end;
  except
    on E: Exception do
    begin
      DoLog('更新局域网任务失败（数据库错误）: ' + E.Message, 2);
      Exit;
    end;
  end;
  
  Result := True;
  DoLog('更新局域网任务: ' + Data.TaskName, 0);
  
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
            DoLog('删除局域网任务数据库记录失败: ' + Task.Name, 1);
        except
          on E: Exception do
            DoLog('删除局域网任务数据库记录异常: ' + E.Message, 2);
        end;
      end;
      
      DoLog('删除局域网任务: ' + Task.Name, 0);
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
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 检查是否已在运行
  if FRunningTaskIDs.Contains(TaskID) then
  begin
    DoLog('任务已在运行中: ' + Task.Name, 1);
    Exit;
  end;
  
  // 记录运行中的任务
  FRunningTaskIDs.Add(TaskID);
  
  // 创建取消令牌
  CancelEvent := TEvent.Create(nil, True, False, '');
  FCancelTokens.AddOrSetValue(TaskID, CancelEvent);
  
  Task.FStatus := otsRunning;
  Task.FProgress := 0;
  DoLog('启动局域网任务: ' + Task.Name, 0);
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 复制任务参数用于线程
  TaskName := Task.Name;
  TaskSource := Task.SourcePath;
  TaskTarget := Task.TargetPath;
  DBPath := FSyncDatabase.DatabasePath;
  var TaskFileCategory := Task.LocalTaskData.FileCategory;
  var TaskIntID := StrToIntDef(Task.ID, 0);
  
  // 异步执行同步任务
  TThread.CreateAnonymousThread(
    procedure
    var
      EngineTask: uSyncEngine.TSyncTask;
      LocalTask: TOmniTask;
      WasCancelled: Boolean;
    begin
      LocalDatabase := nil;
      WasCancelled := False;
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
          EngineTask.Mode := uSyncDatabase.smManual;
          EngineTask.Enabled := True;
          
          // 设置文件类型过滤规则
          var IgnoreRules := GetFileCategoryIgnore(TaskFileCategory);
          if IgnoreRules <> '' then
            EngineTask.IgnoreRulesText := IgnoreRules;
          
          // 设置取消令牌供引擎检查
          EngineTask.CancelEvent := CancelEvent;
          
          EngineTask.Execute;
          
          // 检查是否被取消
          if CancelEvent.WaitFor(0) = wrSignaled then
            WasCancelled := True;
          
          // 同步完成
          TThread.Synchronize(nil,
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
                  DoLog('局域网任务已取消: ' + TaskName, 1);
                end
                else
                begin
                  LocalTask.FStatus := otsComplete;
                  LocalTask.FProgress := 100;
                  LocalTask.FLastSync := Now;
                  DoLog('局域网任务完成: ' + TaskName, 0);
                end;
                FRunningTaskIDs.Remove(TaskID);
                // 统一释放取消令牌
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
            TThread.Synchronize(nil,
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
                  // 统一释放取消令牌
                  if FCancelTokens.TryGetValue(TaskID, Evt) then
                  begin
                    FCancelTokens.Remove(TaskID);
                    Evt.Free;
                  end;
                  DoLog('局域网任务失败: ' + TaskName + ' - ' + E.Message, 2);
                  if Assigned(FOnTaskUpdated) then
                    FOnTaskUpdated(Self, LocalTask);
                end;
              end);
          end;
        end;
        EngineTask.Free;
      finally
        FreeAndNil(LocalDatabase);
      end;
    end).Start;
end;

procedure TTaskManager.StopLocalTask(const TaskID: string);
var
  Task: TOmniTask;
  CancelEvent: TEvent;
begin
  Task := GetTaskByID(TaskID);
  if not Assigned(Task) or (Task.TaskType <> ottLocal) then Exit;
  
  // 发送取消信号
  if FCancelTokens.TryGetValue(TaskID, CancelEvent) then
  begin
    CancelEvent.SetEvent;
    DoLog('发送取消信号: ' + Task.Name, 1);
  end
  else
  begin
    // 任务未在运行，直接更新状态
    Task.FStatus := otsPaused;
    DoLog('暂停局域网任务: ' + Task.Name, 1);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self, Task);
  end;
end;

function TTaskManager.IsTaskRunning(const TaskID: string): Boolean;
begin
  Result := FRunningTaskIDs.Contains(TaskID);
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
    DoLog('取消任务: ' + Task.Name, 1);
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
  Result.FTargetPath := 'Syncthing 多设备同步';
  Result.FEnabled := Data.Enabled;
  Result.FStatus := otsIdle;
  Result.FRemoteTaskData := Data;
  
  FRemoteTasks.Add(Result);
  DoLog('创建远程任务: ' + Data.FolderLabel, 0);
  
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
  DoLog('更新远程任务: ' + Data.FolderLabel, 0);
  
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
      DoLog('删除远程任务: ' + Task.Name, 0);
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
  DoLog('正在连接 Syncthing...', 0);
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
  
  // 尝试通过 Syncthing API 启动文件夹同步
  try
    if EnsureSyncthingConnected then
    begin
      DoLog('Syncthing 已连接，正在配置文件夹...', 0);
      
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
          DoLog('启动远程任务成功: ' + Task.Name, 0);
          
          // 触发扫描
          DoLog('正在扫描文件夹...', 0);
          FSyncthingAPI.ScanFolder(Folder.FolderID);
        end
        else
        begin
          Task.FStatus := otsError;
          ErrorMsg := '添加文件夹失败';
          if FSyncthingAPI.LastError <> '' then
            ErrorMsg := ErrorMsg + ': ' + FSyncthingAPI.LastError;
          DoLog('启动远程任务失败: ' + ErrorMsg, 2);
        end;
      finally
        Folder.Free;
      end;
    end
    else
    begin
      Task.FStatus := otsError;
      ErrorMsg := 'Syncthing 未连接';
      if FSyncthingAPI.LastError <> '' then
        ErrorMsg := ErrorMsg + ': ' + FSyncthingAPI.LastError;
      DoLog(ErrorMsg, 2);
      DoLog('提示: 请确保 Syncthing 已安装并正在运行', 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsError;
      DoLog('启动远程任务异常: ' + E.Message, 2);
      if Pos('重试', E.Message) > 0 then
        DoLog('提示: Syncthing 服务可能未启动或网络不可用', 1);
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
        DoLog('暂停远程任务: ' + Task.Name, 1);
      end
      else
      begin
        Task.FStatus := otsPaused;  // 即使 API 失败也标记为暂停
        DoLog('暂停远程任务 (API 响应异常): ' + Task.Name, 1);
      end;
    end
    else
    begin
      Task.FStatus := otsPaused;
      DoLog('Syncthing 未连接，任务已标记为暂停', 1);
    end;
  except
    on E: Exception do
    begin
      Task.FStatus := otsPaused;
      DoLog('暂停远程任务异常: ' + E.Message, 2);
    end;
  end;
  
  if Assigned(FOnTaskUpdated) then
    FOnTaskUpdated(Self, Task);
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
      DoLog('Syncthing 设备获取失败: ' + E.Message, 2);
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
        DoLog('添加设备成功: ' + ADevice.Name, 0)
      else
        DoLog('添加设备失败: ' + ADevice.Name, 2);
    end
    else
      DoLog('Syncthing 未连接，无法添加设备', 2);
  except
    on E: Exception do
    begin
      DoLog('添加设备异常: ' + E.Message, 2);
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
        DoLog('移除设备成功: ' + Copy(ADeviceID, 1, 7) + '...', 0)
      else
        DoLog('移除设备失败', 2);
    end
    else
      DoLog('Syncthing 未连接，无法移除设备', 2);
  except
    on E: Exception do
    begin
      DoLog('移除设备异常: ' + E.Message, 2);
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
      DoLog('Syncthing 设备列表获取失败: ' + E.Message, 2);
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

function TTaskManager.GetAllTasks: TArray<TOmniTask>;
var
  LocalArr, RemoteArr: TArray<TOmniTask>;
  I: Integer;
begin
  LocalArr := GetLocalTasks;
  RemoteArr := GetRemoteTasks;
  SetLength(Result, Length(LocalArr) + Length(RemoteArr));
  for I := 0 to High(LocalArr) do
    Result[I] := LocalArr[I];
  for I := 0 to High(RemoteArr) do
    Result[Length(LocalArr) + I] := RemoteArr[I];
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
end;

function TTaskManager.GetTotalTaskCount: Integer;
begin
  Result := FLocalTasks.Count + FRemoteTasks.Count;
end;

end.
