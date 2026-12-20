unit uAgentSupervisor;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  Winapi.Windows,
  uOmniIPC,
  uNamedPipeJsonTransport,
  uTaskManager,
  uSyncthingModels,
  uTaskContracts,
  uCloudStorageInterface;

type
  TOmniAgentKind = (oakTask);

  TOmniAgentSyncthingStatus = record
    Installed: Boolean;
    Path: string;
    LocalDeviceID: string;
    Detail: string;
    Connected: Boolean;
    Running: Boolean;
    Valid: Boolean;
  end;

  TOmniAgentEvent = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: string;
    Level: Integer;
  end;

  { M2.4/M2.5: UI 侧只读 DTO。字段与 uSyncDatabase.TSyncHistory /
    uTaskManager.TPendingTaskConflict 经 JSON 对齐，UI 不直接依赖数据库单元。 }
  TOmniHistoryItem = record
    ID: Integer;
    TaskID: Integer;
    SyncType: string;
    StartTime: TDateTime;
    EndTime: TDateTime;
    FilesScanned: Integer;
    FilesCopied: Integer;
    FilesUpdated: Integer;
    FilesDeleted: Integer;
    FilesSkipped: Integer;
    BytesTransferred: Int64;
    ErrorMessage: string;
    Status: string;
  end;

  TOmniConflictItem = record
    ConflictID: string;
    TaskID: string;
    SourcePath: string;
    TargetPath: string;
    SourceSize: Int64;
    TargetSize: Int64;
    SourceTime: TDateTime;
    TargetTime: TDateTime;
    DetectedAt: TDateTime;
  end;

  TOmniAgentSupervisor = class
  private
    FLastError: string;
    FEndpointReadyTick: array[TOmniAgentKind] of UInt64;
    FEndpointInfoTick: array[TOmniAgentKind] of UInt64;
    FEndpointInfoSummary: array[TOmniAgentKind] of string;
    // Agent 自报的数据目录（sys.get-info 的 dataPath 字段），用于检测双方不同目录
    FAgentDataPath: string;
    function GetCommandPipeName(AKind: TOmniAgentKind): string;
    function GetExeFileName(AKind: TOmniAgentKind): string;
    function GetDisplayName(AKind: TOmniAgentKind): string;
    function GetExePath(AKind: TOmniAgentKind): string;
    function StartProcess(AKind: TOmniAgentKind): Boolean;
    function TryCall(AKind: TOmniAgentKind; const AAction: string;
      out AResponse: TJSONObject; APayload: TJSONValue = nil;
      ATimeoutMs: Cardinal = 1500): Boolean;
    function TryCallWithPayload(AKind: TOmniAgentKind; const AAction: string;
      out APayload: TJSONObject; APayloadData: TJSONValue = nil;
      ATimeoutMs: Cardinal = 1500): Boolean;
    function ExtractResponsePayload(AResponse: TJSONObject;
      out APayload: TJSONObject): Boolean;
    class function GetSupervisorTickCount: UInt64; static;
    function IsEndpointInfoFresh(AKind: TOmniAgentKind; AMaxAgeMs: Cardinal): Boolean;
    procedure CacheEndpointInfo(AKind: TOmniAgentKind; const AInfoSummary: string);
    procedure InvalidateEndpointCache(AKind: TOmniAgentKind);
    function EnsureEndpointRunning(AKind: TOmniAgentKind): Boolean;
    function TryGetEndpointInfo(AKind: TOmniAgentKind; out AInfoSummary: string): Boolean;
    class function TryParseIsoDateTime(const AValue: string; out ADateTime: TDateTime): Boolean; static;
    class function ParseTaskType(const AValue: string): TOmniTaskType; static;
    class function ParseTaskStatus(const AValue: string): TOmniTaskStatus; static;
    class function ParseRuntimePhase(const AValue: string): TOmniTaskRuntimePhase; static;
    class function ParseConnectionState(const AValue: string): TSTConnectionState; static;
    class function ParseCloudStorageType(const AValue: string): TCloudStorageType; static;
    class function ParseCloudDirection(const AValue: string): TCloudTaskDirection; static;
    class function ParseCloudConflictStrategy(
      const AValue: string): TCloudConflictStrategy; static;
    class procedure FillDeviceFromJSON(ADevice: TSTDevice; AItem: TJSONObject); static;
    class function BuildDeviceListFromPayload(APayload: TJSONObject): TObjectList<TSTDevice>; static;
    function TryGetTaskListInternal(const AAction: string;
      out ATasks: TObjectList<TOmniTask>; AEnsureRunning: Boolean;
      out AVersion: TOmniAgentTaskListVersion): Boolean;
    function TryGetDevicesInternal(out ADevices: TObjectList<TSTDevice>;
      AEnsureRunning: Boolean): Boolean;
    function TryGetSyncthingStatusInternal(
      out AStatus: TOmniAgentSyncthingStatus; AEnsureRunning: Boolean): Boolean;
  public
    { IPC 反序列化入口: 纯静态无副作用, 公开以便回归测试覆盖
      "DB->TaskManager->Engine->Agent IPC" 最后一段 (REQ-003) }
    class procedure FillTaskFromJSON(ATask: TOmniTask; AItem: TJSONObject); static;
    class function BuildTaskListFromPayload(APayload: TJSONObject): TObjectList<TOmniTask>; static;
    /// <summary>
    /// 构造发给 Agent 的云任务 payload。凭据为空时省略对应键——Agent 侧以
    /// "键缺失"表达"保持已存密钥"，发空串会把用户原密钥擦成空值。
    /// </summary>
    class function BuildCloudTaskPayload(const AData: TCloudTaskData;
      const ATaskID: string = ''): TJSONObject; static;
    // WO-002 R6: detect a child that died before its IPC pipe came up.
    class function HasProcessExitedEarly(AProcessHandle: THandle;
      out AExitCode: Cardinal): Boolean; static;

    function EnsureAgentRunning: Boolean;
    function TryPingAgent: Boolean;
    function TryGetAgentInfo(out AInfoSummary: string): Boolean;
    { 检测 Agent 自报的数据根与 UI 自己的根是否一致。不一致时返回 True 并给出
      可读原因——否则 UI 只会看到"Agent 离线"（读不到对方写的快照），
      而真实原因是 GetExePath 向上多层搜索把另一个目录树里的 Agent 拉了起来，
      双方各读写各的 data 目录。该状态曾伴随进程级 Runtime error 216。 }
    function AgentDataRootMismatch(const AUiDataRoot: string;
      out AReason: string): Boolean;
    property AgentDataPath: string read FAgentDataPath;
    function TryGetLocalTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetLocalTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetLocalTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetLocalTasks(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetRemoteTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetRemoteTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetRemoteTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetRemoteTasks(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetCloudTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetCloudTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetCloudTasks(out ATasks: TObjectList<TOmniTask>): Boolean; overload;
    function TryGetCloudTasks(out ATasks: TObjectList<TOmniTask>;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryGetDevicesIfRunning(out ADevices: TObjectList<TSTDevice>): Boolean;
    function TryGetDevices(out ADevices: TObjectList<TSTDevice>): Boolean;
    function TryGetSyncthingStatusIfRunning(
      out AStatus: TOmniAgentSyncthingStatus): Boolean;
    function TryGetSyncthingStatus(out AStatus: TOmniAgentSyncthingStatus): Boolean;
    function TryWarmupSyncthing: Boolean;
    function TryApplyNetworkPolicy: Boolean;
    function TryStartAllTasksInOrder: Boolean;
    function TryPollAgentEventsIfRunning(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>): Boolean;
    function TryPollAgentEvents(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>): Boolean;
    function TryGetSyncHistoryIfRunning(ATaskID: Integer; ALimit: Integer;
      out AItems: TArray<TOmniHistoryItem>): Boolean;
    function TryGetSyncHistory(ATaskID: Integer; ALimit: Integer;
      out AItems: TArray<TOmniHistoryItem>): Boolean;
    function TryGetPendingConflictsIfRunning(
      out AItems: TArray<TOmniConflictItem>): Boolean;
    function TryGetPendingConflicts(out AItems: TArray<TOmniConflictItem>): Boolean;
    function TryResolveConflictIfRunning(const AConflictID: string;
      AResolution: TConflictResolution; AApplyToAll: Boolean;
      out ASettled: Boolean): Boolean;
    function TryResolveConflict(const AConflictID: string;
      AResolution: TConflictResolution; AApplyToAll: Boolean;
      out ASettled: Boolean): Boolean;
    function TryAddLocalTask(const AData: TLocalTaskData; out ATask: TOmniTask): Boolean; overload;
    function TryAddLocalTask(const AData: TLocalTaskData; out ATask: TOmniTask;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryUpdateLocalTask(const ATaskID: string; const AData: TLocalTaskData;
      out ATask: TOmniTask): Boolean; overload;
    function TryUpdateLocalTask(const ATaskID: string; const AData: TLocalTaskData;
      out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryAddRemoteTask(const AData: TRemoteTaskData; out ATask: TOmniTask): Boolean; overload;
    function TryAddRemoteTask(const AData: TRemoteTaskData; out ATask: TOmniTask;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryUpdateRemoteTask(const ATaskID: string; const AData: TRemoteTaskData;
      out ATask: TOmniTask): Boolean; overload;
    function TryUpdateRemoteTask(const ATaskID: string; const AData: TRemoteTaskData;
      out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryAddCloudTask(const AData: TCloudTaskData; out ATask: TOmniTask): Boolean; overload;
    function TryAddCloudTask(const AData: TCloudTaskData; out ATask: TOmniTask;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryUpdateCloudTask(const ATaskID: string; const AData: TCloudTaskData;
      out ATask: TOmniTask): Boolean; overload;
    function TryUpdateCloudTask(const ATaskID: string; const AData: TCloudTaskData;
      out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryStartTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask): Boolean; overload;
    function TryStartTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryStopTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask): Boolean; overload;
    function TryStopTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryDeleteTask(ATaskType: TOmniTaskType; const ATaskID: string): Boolean; overload;
    function TryDeleteTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload;
    function TryAddDevice(const ADevice: TSTDevice): Boolean;
    function TryRemoveDevice(const ADeviceID: string): Boolean;
    property LastError: string read FLastError;
  end;

implementation

const
  OMNI_AGENT_READY_CACHE_MS = 1000;
  OMNI_AGENT_INFO_CACHE_MS = 1000;
  OMNI_AGENT_STATUS_TIMEOUT_MS = 4000;
  OMNI_AGENT_WARMUP_TIMEOUT_MS = 8000;
  // WO-002 R3.1（修 M3）：连接等待独立于响应等待。冷启动时 Agent 还在建首个管道
  // 实例，若两者共享一个截止时刻，真正发出请求的那条命令会拿到 0 剩余时间而
  // 误报超时。连接预算只覆盖 WaitNamedPipe/CreateFile 的重试窗口。
  OMNI_AGENT_CONNECT_TIMEOUT_MS = 1500;
  // start-all-in-order 在 Agent 侧只派发线程就返回，超时只需覆盖 EnsureAgentRunning
  // 与一次管道往返
  OMNI_AGENT_TASK_ACTION_TIMEOUT_MS = 5000;
  OMNI_AGENT_REMOTE_TASK_START_TIMEOUT_MS = 15000;
  OMNI_AGENT_REMOTE_TASK_STOP_TIMEOUT_MS = 8000;
  OMNI_AGENT_DEFAULT_TASK_TIMEOUT_MS = 5000;
  // 局域网任务的删除/更新会先停止旧引擎（有界等待，典型 <1s，最坏 ~10s），
  // 1500ms 会在合法慢停时误报失败，与远端停止超时对齐
  OMNI_AGENT_LOCAL_TASK_STOP_TIMEOUT_MS = 8000;

function BuildTaskActionPayload(ATaskType: TOmniTaskType;
  const ATaskID: string): TJSONObject;
const
  TASK_TYPE_NAMES: array[TOmniTaskType] of string = ('local', 'remote', 'cloud');
begin
  Result := TJSONObject.Create;
  Result.AddPair('taskId', ATaskID);
  Result.AddPair('taskType', TASK_TYPE_NAMES[ATaskType]);
end;

function BuildLocalTaskPayload(const AData: TLocalTaskData;
  const ATaskID: string = ''): TJSONObject;
begin
  Result := TJSONObject.Create;
  if ATaskID <> '' then
    Result.AddPair('taskId', ATaskID);
  Result.AddPair('taskName', AData.TaskName);
  Result.AddPair('sourcePath', AData.SourcePath);
  Result.AddPair('targetPath', AData.TargetPath);
  Result.AddPair('syncMode', TJSONNumber.Create(AData.SyncMode));
  Result.AddPair('syncDirection', TJSONNumber.Create(AData.SyncDirection));
  Result.AddPair('fileCategory', TJSONNumber.Create(AData.FileCategory));
  Result.AddPair('enabled', TJSONBool.Create(AData.Enabled));
  Result.AddPair('filterRules', AData.FilterRules);
  Result.AddPair('useDefaultExcludes', TJSONBool.Create(AData.UseDefaultExcludes));
end;

function BuildRemoteTaskPayload(const AData: TRemoteTaskData;
  const ATaskID: string = ''): TJSONObject;
var
  DeviceIDs: TJSONArray;
  DeviceID: string;
begin
  Result := TJSONObject.Create;
  if ATaskID <> '' then
    Result.AddPair('taskId', ATaskID);
  Result.AddPair('folderId', AData.FolderID);
  Result.AddPair('folderLabel', AData.FolderLabel);
  Result.AddPair('localPath', AData.LocalPath);
  Result.AddPair('syncType', TJSONNumber.Create(AData.SyncType));
  Result.AddPair('versioningMode', TJSONNumber.Create(AData.VersioningMode));
  Result.AddPair('enabled', TJSONBool.Create(AData.Enabled));
  DeviceIDs := TJSONArray.Create;
  for DeviceID in AData.DeviceIDs do
    DeviceIDs.Add(DeviceID);
  Result.AddPair('deviceIds', DeviceIDs);
end;

/// <summary>凭据为空就不发这个键：Agent 侧以"键缺失"表达"保持已存密钥"。</summary>
procedure AddSecretIfPresent(ATarget: TJSONObject; const AName,
  AValue: string);
begin
  if Trim(AValue) <> '' then
    ATarget.AddPair(AName, AValue);
end;

class function TOmniAgentSupervisor.BuildCloudTaskPayload(
  const AData: TCloudTaskData; const ATaskID: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  if ATaskID <> '' then
    Result.AddPair('taskId', ATaskID);
  Result.AddPair('taskName', AData.TaskName);
  Result.AddPair('storageType', CloudStorageTypeName(AData.StorageType));
  Result.AddPair('localPath', AData.LocalPath);
  Result.AddPair('remoteBucketOrDrive', AData.RemoteBucketOrDrive);
  Result.AddPair('remotePath', AData.RemotePath);
  Result.AddPair('remoteFolderId', AData.RemoteFolderId);
  case AData.Direction of
    ctdDownload:
      Result.AddPair('direction', 'download');
    ctdTwoWay:
      Result.AddPair('direction', 'two-way');
  else
    Result.AddPair('direction', 'upload');
  end;
  case AData.ConflictStrategy of
    ccsLocalPriority:
      Result.AddPair('conflictStrategy', 'local-priority');
    ccsRemotePriority:
      Result.AddPair('conflictStrategy', 'remote-priority');
    ccsSkip:
      Result.AddPair('conflictStrategy', 'skip');
    ccsManual:
      Result.AddPair('conflictStrategy', 'manual');
  else
    Result.AddPair('conflictStrategy', 'newer-wins');
  end;
  Result.AddPair('enabled', TJSONBool.Create(AData.Enabled));
  Result.AddPair('domainId', AData.DomainId);
  Result.AddPair('clientId', AData.ClientId);
  // WO-002 R2 返工：空凭据一律省略键，绝不发 's3SecretKey': ''。
  // Agent 侧 ParseCloudTaskData 见到键缺失就保留已存密钥；若发空串，
  // 编辑一个只改了路径的任务就会把用户原密钥擦成空值。
  AddSecretIfPresent(Result, 'accessToken', AData.AccessToken);
  AddSecretIfPresent(Result, 'refreshToken', AData.RefreshToken);
  Result.AddPair('tokenExpiresAt', TJSONNumber.Create(AData.TokenExpiresAt));
  AddSecretIfPresent(Result, 's3AccessKey', AData.S3AccessKey);
  AddSecretIfPresent(Result, 's3SecretKey', AData.S3SecretKey);
  Result.AddPair('s3Endpoint', AData.S3Endpoint);
  Result.AddPair('s3Region', AData.S3Region);
  Result.AddPair('webdavUrl', AData.WebDAVUrl);
  Result.AddPair('webdavUsername', AData.WebDAVUsername);
  AddSecretIfPresent(Result, 'webdavPassword', AData.WebDAVPassword);
  Result.AddPair('oneDriveClientId', AData.OneDriveClientId);
  Result.AddPair('oneDriveRedirectUri', AData.OneDriveRedirectUri);
  AddSecretIfPresent(Result, 'googleDriveClientSecret', AData.GoogleDriveClientSecret);
  Result.AddPair('googleDriveRedirectUri', AData.GoogleDriveRedirectUri);
  Result.AddPair('baiduPanAppKey', AData.BaiduPanAppKey);
  AddSecretIfPresent(Result, 'baiduPanSecretKey', AData.BaiduPanSecretKey);
  Result.AddPair('baiduPanRemotePath', AData.BaiduPanRemotePath);
end;

function BuildDevicePayload(const ADevice: TSTDevice): TJSONObject;
var
  Addresses: TJSONArray;
  Address: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceId', ADevice.DeviceID);
  Result.AddPair('name', ADevice.Name);
  Result.AddPair('connected', TJSONBool.Create(ADevice.Connected));
  Result.AddPair('paused', TJSONBool.Create(ADevice.Paused));
  Addresses := TJSONArray.Create;
  for Address in ADevice.Addresses do
    Addresses.Add(Address);
  Result.AddPair('addresses', Addresses);
end;

function BuildDeviceRemovePayload(const ADeviceID: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceId', ADeviceID);
end;

function BuildTaskFromPayload(APayload: TJSONObject): TOmniTask;
begin
  Result := nil;
  if not Assigned(APayload) then
    Exit;
  Result := TOmniTask.Create;
  TOmniAgentSupervisor.FillTaskFromJSON(Result, APayload);
end;

function TOmniAgentSupervisor.GetCommandPipeName(AKind: TOmniAgentKind): string;
begin
  Result := OMNI_PIPE_AGENT_COMMAND;
end;
function TOmniAgentSupervisor.GetExeFileName(AKind: TOmniAgentKind): string;
begin
  Result := 'DeepSync.Agent.exe';
end;
function TOmniAgentSupervisor.GetDisplayName(AKind: TOmniAgentKind): string;
begin
  Result := 'Agent';
end;
class function TOmniAgentSupervisor.GetSupervisorTickCount: UInt64;
begin
  Result := TThread.GetTickCount;
end;

function TOmniAgentSupervisor.IsEndpointInfoFresh(AKind: TOmniAgentKind;
  AMaxAgeMs: Cardinal): Boolean;
begin
  Result := (FEndpointInfoTick[AKind] <> 0) and
    ((GetSupervisorTickCount - FEndpointInfoTick[AKind]) < AMaxAgeMs);
end;

procedure TOmniAgentSupervisor.CacheEndpointInfo(AKind: TOmniAgentKind;
  const AInfoSummary: string);
var
  CurrentTick: UInt64;
begin
  CurrentTick := GetSupervisorTickCount;
  FEndpointReadyTick[AKind] := CurrentTick;
  FEndpointInfoTick[AKind] := CurrentTick;
  FEndpointInfoSummary[AKind] := AInfoSummary;
end;

procedure TOmniAgentSupervisor.InvalidateEndpointCache(AKind: TOmniAgentKind);
begin
  FEndpointReadyTick[AKind] := 0;
  FEndpointInfoTick[AKind] := 0;
  FEndpointInfoSummary[AKind] := '';
end;

function TOmniAgentSupervisor.GetExePath(AKind: TOmniAgentKind): string;
var
  ExeName: string;
  SearchDirs: TStringList;
  BaseDir: string;
  Candidate: string;
  Depth: Integer;
  CurrentDir: string;

  procedure AddCandidateDir(const ADir: string);
  var
    NormalizedDir: string;
  begin
    if Trim(ADir) = '' then
      Exit;
    try
      NormalizedDir := TPath.GetFullPath(ADir);
    except
      Exit;
    end;
    if (Length(NormalizedDir) > 3) and
       CharInSet(NormalizedDir[Length(NormalizedDir)], ['\', '/']) then
      NormalizedDir := ExcludeTrailingPathDelimiter(NormalizedDir);
    if SearchDirs.IndexOf(NormalizedDir) >= 0 then
      Exit;
    SearchDirs.Add(NormalizedDir);
  end;
begin
  ExeName := GetExeFileName(AKind);
  Result := '';
  SearchDirs := TStringList.Create;
  try
    SearchDirs.CaseSensitive := False;
    SearchDirs.Sorted := False;
    SearchDirs.Duplicates := dupIgnore;

    BaseDir := ExtractFilePath(ParamStr(0));
    for Depth := 0 to 4 do
    begin
      AddCandidateDir(BaseDir);
      // Debug 优先于 Release：开发机上两者常同时存在，若 Release 在前，UI 会静默
      // 拉起几个月前的旧 Agent（实测抢占了本该使用的当前 Debug 构建），
      // 于是"改了 Agent 却没生效"。生产布局（UI 与 Agent 同在 bin\）走上一层即中，不受影响。
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Win64\Debug'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Win64\Release'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Debug'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Release'));

      BaseDir := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(BaseDir));
      if Trim(BaseDir) = '' then
        Break;
    end;

    CurrentDir := GetCurrentDir;
    AddCandidateDir(CurrentDir);
    AddCandidateDir(TPath.Combine(CurrentDir, 'bin\Win64\Debug'));
    AddCandidateDir(TPath.Combine(CurrentDir, 'bin\Win64\Release'));

    for Candidate in SearchDirs do
    begin
      Result := TPath.Combine(Candidate, ExeName);
      if TFile.Exists(Result) then
        Exit;
    end;
  finally
    SearchDirs.Free;
  end;

  Result := TPath.Combine(ExtractFilePath(ParamStr(0)), ExeName);
end;

class function TOmniAgentSupervisor.HasProcessExitedEarly(
  AProcessHandle: THandle; out AExitCode: Cardinal): Boolean;
begin
  Result := False;
  AExitCode := 0;
  if AProcessHandle = 0 then
    Exit;
  Result := WaitForSingleObject(AProcessHandle, 0) = WAIT_OBJECT_0;
  if Result and (not GetExitCodeProcess(AProcessHandle, AExitCode)) then
    AExitCode := 0;
end;

function TOmniAgentSupervisor.StartProcess(AKind: TOmniAgentKind): Boolean;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  ExitCode: Cardinal;
  CommandLine: string;
  WorkDir: string;
  ExePath: string;
begin
  Result := False;
  ExePath := GetExePath(AKind);
  if not TFile.Exists(ExePath) then
  begin
    FLastError := Format('%s not found: %s', [GetDisplayName(AKind), ExePath]);
    Exit;
  end;

  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
  StartupInfo.wShowWindow := SW_HIDE;

  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);

  WorkDir := TPath.GetDirectoryName(ExePath);
  CommandLine := '"' + ExePath + '"';
  UniqueString(CommandLine);

  if not CreateProcess(nil, PChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, PChar(WorkDir), StartupInfo, ProcessInfo) then
  begin
    FLastError := SysErrorMessage(GetLastError);
    Exit;
  end;

  if HasProcessExitedEarly(ProcessInfo.hProcess, ExitCode) then
  begin
    FLastError := Format('%s exited immediately (code %d)',
      [GetDisplayName(AKind), ExitCode]);
    CloseHandle(ProcessInfo.hThread);
    CloseHandle(ProcessInfo.hProcess);
    Exit;
  end;

  CloseHandle(ProcessInfo.hThread);
  CloseHandle(ProcessInfo.hProcess);
  FLastError := '';
  Result := True;
end;

function TOmniAgentSupervisor.TryCall(AKind: TOmniAgentKind; const AAction: string;
  out AResponse: TJSONObject; APayload: TJSONValue; ATimeoutMs: Cardinal): Boolean;
var
  RequestJSON: string;
  ResponseJSON: string;
begin
  Result := False;
  AResponse := nil;
  RequestJSON := TOmniIPC.BuildRequest(AAction, APayload);
  try
    ResponseJSON := TNamedPipeJsonClient.Call(GetCommandPipeName(AKind), RequestJSON,
      OMNI_AGENT_CONNECT_TIMEOUT_MS, ATimeoutMs);
  except
    on E: Exception do
    begin
      InvalidateEndpointCache(AKind);
      FLastError := E.Message;
      Exit;
    end;
  end;

  if not TOmniIPC.TryParseObject(ResponseJSON, AResponse) then
  begin
    InvalidateEndpointCache(AKind);
    FLastError := Format('%s returned invalid JSON', [GetDisplayName(AKind)]);
    Exit;
  end;

  Result := True;
end;

function TOmniAgentSupervisor.TryCallWithPayload(AKind: TOmniAgentKind;
  const AAction: string; out APayload: TJSONObject; APayloadData: TJSONValue;
  ATimeoutMs: Cardinal): Boolean;
var
  Response: TJSONObject;
  PayloadObject: TJSONObject;
begin
  Result := False;
  APayload := nil;
  Response := nil;
  PayloadObject := nil;
  try
    if not TryCall(AKind, AAction, Response, APayloadData, ATimeoutMs) then
      Exit;
    if not ExtractResponsePayload(Response, PayloadObject) then
      Exit;
    if Assigned(PayloadObject) then
      APayload := PayloadObject.Clone as TJSONObject;
    Result := True;
  finally
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.ExtractResponsePayload(AResponse: TJSONObject;
  out APayload: TJSONObject): Boolean;
var
  PayloadValue: TJSONValue;
begin
  Result := False;
  APayload := nil;
  if not Assigned(AResponse) then
    Exit;

  if not AResponse.GetValue<Boolean>('success', False) then
  begin
    FLastError := TOmniIPC.GetString(AResponse, 'error', 'Unknown IPC error');
    Exit;
  end;

  // 所有调用方都直接解引用 payload（GetString/GetValue）；缺 payload 或类型不对
  // 在这里就判失败，不能返回 True 让上层拿着 nil 继续读。
  PayloadValue := AResponse.GetValue('payload');
  if not (PayloadValue is TJSONObject) then
  begin
    FLastError := 'IPC response is missing a payload object';
    Exit;
  end;
  APayload := TJSONObject(PayloadValue);

  FLastError := '';
  Result := True;
end;

function TOmniAgentSupervisor.EnsureEndpointRunning(AKind: TOmniAgentKind): Boolean;
var
  Attempt: Integer;
begin
  if (FEndpointReadyTick[AKind] <> 0) and
     ((GetSupervisorTickCount - FEndpointReadyTick[AKind]) < OMNI_AGENT_READY_CACHE_MS) then
  begin
    FLastError := '';
    Exit(True);
  end;

  Result := TryGetEndpointInfo(AKind, FLastError);
  if Result then
    Exit;

  if not StartProcess(AKind) then
    Exit(False);

  for Attempt := 1 to 20 do
  begin
    Sleep(250);
    Result := TryGetEndpointInfo(AKind, FLastError);
    if Result then
      Exit;
  end;

  FLastError := Format('%s did not become ready in time', [GetDisplayName(AKind)]);
end;

function TOmniAgentSupervisor.TryGetEndpointInfo(AKind: TOmniAgentKind;
  out AInfoSummary: string): Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
  Role: string;
  Version: string;
  Pid: Integer;
begin
  Result := False;
  if IsEndpointInfoFresh(AKind, OMNI_AGENT_INFO_CACHE_MS) then
  begin
    AInfoSummary := FEndpointInfoSummary[AKind];
    FLastError := '';
    Exit(True);
  end;

  AInfoSummary := '';
  Response := nil;
  try
    if not TryCall(AKind, OMNI_IPC_ACTION_GET_INFO, Response, nil, 1200) then
      Exit;
    if not ExtractResponsePayload(Response, Payload) then
      Exit;

    Role := TOmniIPC.GetString(Payload, 'role', GetDisplayName(AKind));
    Version := TOmniIPC.GetString(Payload, 'version', 'unknown');
    Pid := Payload.GetValue<Integer>('pid', 0);
    AInfoSummary := Format('%s pid=%d version=%s', [Role, Pid, Version]);
    // 记住 Agent 自报的数据目录，供 UI 校验双方是否同目录（见 AgentDataRootMismatch）
    if AKind = oakTask then
      FAgentDataPath := Trim(TOmniIPC.GetString(Payload, 'dataPath', ''));
    CacheEndpointInfo(AKind, AInfoSummary);
    Result := True;
  finally
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.EnsureAgentRunning: Boolean;
begin
  Result := EnsureEndpointRunning(oakTask);
end;

function TOmniAgentSupervisor.AgentDataRootMismatch(const AUiDataRoot: string;
  out AReason: string): Boolean;
var
  UiRoot: string;
  AgentRoot: string;
begin
  AReason := '';
  Result := False;

  UiRoot := Trim(AUiDataRoot);
  AgentRoot := Trim(FAgentDataPath);
  if (UiRoot = '') or (AgentRoot = '') then
    Exit;  // 任一侧未知就不判定，避免误报

  // 先规范化再比较：大小写不敏感（Windows），并统一结尾分隔符
  try
    UiRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(UiRoot));
    AgentRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(AgentRoot));
  except
    Exit;  // 路径非法时不当成不匹配
  end;

  if SameFileName(UiRoot, AgentRoot) then
    Exit;

  Result := True;
  AReason := Format('Agent data root mismatch: UI=%s Agent=%s. ' +
    'The UI and the Agent are reading/writing different data directories, ' +
    'so the UI can never see the Agent''s snapshots (it reports the Agent as offline) ' +
    'and the restart/warmup race can crash the Agent (Runtime error 216). ' +
    'Make sure DeepSync.exe and DeepSync.Agent.exe live in the same directory tree.',
    [UiRoot, AgentRoot]);
end;

function TOmniAgentSupervisor.TryPingAgent: Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  Response := nil;
  try
    if not TryCall(oakTask, OMNI_IPC_ACTION_PING, Response, nil, 800) then
      Exit;
    Result := ExtractResponsePayload(Response, Payload);
  finally
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetAgentInfo(out AInfoSummary: string): Boolean;
begin
  Result := TryGetEndpointInfo(oakTask, AInfoSummary);
end;

class function TOmniAgentSupervisor.TryParseIsoDateTime(const AValue: string;
  out ADateTime: TDateTime): Boolean;
begin
  Result := False;
  ADateTime := 0;
  if Trim(AValue) = '' then
    Exit;
  try
    ADateTime := ISO8601ToDate(AValue, True);
    Result := True;
  except
    Result := False;
  end;
end;

class function TOmniAgentSupervisor.ParseTaskType(const AValue: string): TOmniTaskType;
begin
  if SameText(AValue, 'remote') then
    Exit(ottRemote);
  if SameText(AValue, 'cloud') then
    Exit(ottCloud);
  Result := ottLocal;
end;

class function TOmniAgentSupervisor.ParseTaskStatus(const AValue: string): TOmniTaskStatus;
begin
  if SameText(AValue, 'running') then
    Exit(otsRunning);
  if SameText(AValue, 'paused') then
    Exit(otsPaused);
  if SameText(AValue, 'error') then
    Exit(otsError);
  if SameText(AValue, 'complete') then
    Exit(otsComplete);
  Result := otsIdle;
end;

class function TOmniAgentSupervisor.ParseRuntimePhase(
  const AValue: string): TOmniTaskRuntimePhase;
begin
  if SameText(AValue, 'preparing') then
    Exit(otrpPreparing);
  if SameText(AValue, 'watching-and-scanning') then
    Exit(otrpWatchingAndScanning);
  Result := otrpNone;
end;

class function TOmniAgentSupervisor.ParseConnectionState(
  const AValue: string): TSTConnectionState;
begin
  if SameText(AValue, 'connecting') then
    Exit(csConnecting);
  if SameText(AValue, 'connected') then
    Exit(csConnected);
  if SameText(AValue, 'syncing') then
    Exit(csSyncing);
  if SameText(AValue, 'error') then
    Exit(csError);
  Result := csDisconnected;
end;

class function TOmniAgentSupervisor.ParseCloudStorageType(
  const AValue: string): TCloudStorageType;
begin
  if SameText(AValue, 'aliyundrive') then
    Exit(cstAliyunDrive);
  if SameText(AValue, 'onedrive') then
    Exit(cstOneDrive);
  if SameText(AValue, 'baidupan') then
    Exit(cstBaiduPan);
  if SameText(AValue, 'googledrive') then
    Exit(cstGoogleDrive);
  if SameText(AValue, 'webdav') then
    Exit(cstWebDAV);
  Result := cstS3;
end;

class function TOmniAgentSupervisor.ParseCloudDirection(
  const AValue: string): TCloudTaskDirection;
begin
  if SameText(AValue, 'download') then
    Exit(ctdDownload);
  if SameText(AValue, 'two-way') then
    Exit(ctdTwoWay);
  Result := ctdUpload;
end;

class function TOmniAgentSupervisor.ParseCloudConflictStrategy(
  const AValue: string): TCloudConflictStrategy;
begin
  if SameText(AValue, 'local-priority') then
    Exit(ccsLocalPriority);
  if SameText(AValue, 'remote-priority') then
    Exit(ccsRemotePriority);
  if SameText(AValue, 'skip') then
    Exit(ccsSkip);
  if SameText(AValue, 'manual') then
    Exit(ccsManual);
  Result := ccsNewerWins;
end;

class procedure TOmniAgentSupervisor.FillTaskFromJSON(ATask: TOmniTask;
  AItem: TJSONObject);
var
  LastSync: TDateTime;
  DeviceIDsValue: TJSONArray;
  LocalData: TLocalTaskData;
  RemoteData: TRemoteTaskData;
  CloudData: TCloudTaskData;
  RemoteDeviceIDs: TArray<string>;
  I: Integer;
begin
  if not Assigned(ATask) or not Assigned(AItem) then
    Exit;

  ATask.ID := TOmniIPC.GetString(AItem, 'id', '');
  ATask.TaskType := ParseTaskType(TOmniIPC.GetString(AItem, 'taskType', 'local'));
  ATask.Name := TOmniIPC.GetString(AItem, 'name', '');
  ATask.Status := ParseTaskStatus(TOmniIPC.GetString(AItem, 'status', 'idle'));
  ATask.Progress := AItem.GetValue<Double>('progress', 0);
  ATask.Enabled := AItem.GetValue<Boolean>('enabled', False);
  ATask.AutoResume := AItem.GetValue<Boolean>('autoResume', False);
  ATask.RuntimePhase := ParseRuntimePhase(TOmniIPC.GetString(AItem, 'runtimePhase', 'none'));
  ATask.SourcePath := TOmniIPC.GetString(AItem, 'sourcePath', '');
  ATask.TargetPath := TOmniIPC.GetString(AItem, 'targetPath', '');
  ATask.CurrentFile := TOmniIPC.GetString(AItem, 'currentFile', '');
  if TryParseIsoDateTime(TOmniIPC.GetString(AItem, 'lastSyncIso', ''), LastSync) then
    ATask.LastSync := LastSync
  else
    ATask.LastSync := 0;

  case ATask.TaskType of
    ottLocal:
      begin
        LocalData := Default(TLocalTaskData);
        LocalData.TaskName := ATask.Name;
        LocalData.SourcePath := ATask.SourcePath;
        LocalData.TargetPath := ATask.TargetPath;
        LocalData.SyncMode := AItem.GetValue<Integer>('syncMode', 0);
        LocalData.SyncDirection := AItem.GetValue<Integer>('syncDirection', 0);
        LocalData.FileCategory := AItem.GetValue<Integer>('fileCategory', 0);
        LocalData.Enabled := ATask.Enabled;
        LocalData.FilterRules := TOmniIPC.GetString(AItem, 'filterRules', '');
        LocalData.UseDefaultExcludes := AItem.GetValue<Boolean>('useDefaultExcludes', True);
        ATask.LocalTaskData := LocalData;
      end;
    ottRemote:
      begin
        RemoteData := Default(TRemoteTaskData);
        RemoteData.FolderID := TOmniIPC.GetString(AItem, 'folderId', '');
        RemoteData.FolderLabel := TOmniIPC.GetString(AItem, 'folderLabel', '');
        RemoteData.LocalPath := TOmniIPC.GetString(AItem, 'localPath', '');
        RemoteData.SyncType := AItem.GetValue<Integer>('syncType', 0);
        RemoteData.VersioningMode := AItem.GetValue<Integer>('versioningMode', 0);
        RemoteData.Enabled := ATask.Enabled;
        DeviceIDsValue := AItem.GetValue<TJSONArray>('deviceIds');
        if Assigned(DeviceIDsValue) then
        begin
          SetLength(RemoteDeviceIDs, DeviceIDsValue.Count);
          for I := 0 to DeviceIDsValue.Count - 1 do
            RemoteDeviceIDs[I] := DeviceIDsValue.Items[I].Value;
        end
        else
          SetLength(RemoteDeviceIDs, 0);
        RemoteData.DeviceIDs := RemoteDeviceIDs;
        ATask.RemoteTaskData := RemoteData;
      end;
    ottCloud:
      begin
        CloudData := Default(TCloudTaskData);
        CloudData.TaskName := ATask.Name;
        CloudData.StorageType := ParseCloudStorageType(
          TOmniIPC.GetString(AItem, 'storageType', 's3'));
        CloudData.LocalPath := TOmniIPC.GetString(AItem, 'localPath', '');
        CloudData.RemoteBucketOrDrive := TOmniIPC.GetString(AItem, 'remoteBucketOrDrive', '');
        CloudData.RemotePath := TOmniIPC.GetString(AItem, 'remotePath', '');
        CloudData.RemoteFolderId := TOmniIPC.GetString(AItem, 'remoteFolderId', '');
        CloudData.Direction := ParseCloudDirection(
          TOmniIPC.GetString(AItem, 'direction', 'upload'));
        CloudData.ConflictStrategy := ParseCloudConflictStrategy(
          TOmniIPC.GetString(AItem, 'conflictStrategy', 'newer-wins'));
        CloudData.Enabled := ATask.Enabled;
        CloudData.DomainId := TOmniIPC.GetString(AItem, 'domainId', '');
        CloudData.ClientId := TOmniIPC.GetString(AItem, 'clientId', '');
        CloudData.AccessToken := TOmniIPC.GetString(AItem, 'accessToken', '');
        CloudData.RefreshToken := TOmniIPC.GetString(AItem, 'refreshToken', '');
        if not TryParseIsoDateTime(
          TOmniIPC.GetString(AItem, 'tokenExpiresAtIso', ''), CloudData.TokenExpiresAt) then
          CloudData.TokenExpiresAt := AItem.GetValue<Double>('tokenExpiresAt', 0);
        CloudData.S3AccessKey := TOmniIPC.GetString(AItem, 's3AccessKey', '');
        CloudData.S3SecretKey := TOmniIPC.GetString(AItem, 's3SecretKey', '');
        CloudData.S3Endpoint := TOmniIPC.GetString(AItem, 's3Endpoint', '');
        CloudData.S3Region := TOmniIPC.GetString(AItem, 's3Region', '');
        CloudData.WebDAVUrl := TOmniIPC.GetString(AItem, 'webdavUrl', '');
        CloudData.WebDAVUsername := TOmniIPC.GetString(AItem, 'webdavUsername', '');
        CloudData.OneDriveClientId := TOmniIPC.GetString(AItem, 'oneDriveClientId', '');
        CloudData.OneDriveRedirectUri := TOmniIPC.GetString(AItem, 'oneDriveRedirectUri', '');
        CloudData.GoogleDriveClientSecret := TOmniIPC.GetString(AItem, 'googleDriveClientSecret', '');
        CloudData.GoogleDriveRedirectUri := TOmniIPC.GetString(AItem, 'googleDriveRedirectUri', '');
        CloudData.BaiduPanAppKey := TOmniIPC.GetString(AItem, 'baiduPanAppKey', '');
        CloudData.BaiduPanSecretKey := TOmniIPC.GetString(AItem, 'baiduPanSecretKey', '');
        CloudData.BaiduPanRemotePath := TOmniIPC.GetString(AItem, 'baiduPanRemotePath', '');
        // WO-002 R2 返工：payload 只带"是否已存有密钥"标志，明文不出 Agent。
        CloudData.HasAccessToken := AItem.GetValue<Boolean>('hasAccessToken', False);
        CloudData.HasRefreshToken := AItem.GetValue<Boolean>('hasRefreshToken', False);
        CloudData.HasS3AccessKey := AItem.GetValue<Boolean>('hasS3AccessKey', False);
        CloudData.HasS3SecretKey := AItem.GetValue<Boolean>('hasS3SecretKey', False);
        CloudData.HasWebDAVPassword := AItem.GetValue<Boolean>('hasWebDAVPassword', False);
        CloudData.HasGoogleDriveClientSecret :=
          AItem.GetValue<Boolean>('hasGoogleDriveClientSecret', False);
        CloudData.HasBaiduPanSecretKey := AItem.GetValue<Boolean>('hasBaiduPanSecretKey', False);
        ATask.CloudTaskData := CloudData;
      end;
  end;
end;

class procedure TOmniAgentSupervisor.FillDeviceFromJSON(ADevice: TSTDevice;
  AItem: TJSONObject);
var
  LastSeen: TDateTime;
  AddressesValue: TJSONArray;
  Addresses: TArray<string>;
  I: Integer;
begin
  if not Assigned(ADevice) or not Assigned(AItem) then
    Exit;

  ADevice.DeviceID := TOmniIPC.GetString(AItem, 'deviceId', '');
  ADevice.Name := TOmniIPC.GetString(AItem, 'name', '');
  ADevice.Connected := AItem.GetValue<Boolean>('connected', False);
  ADevice.Paused := AItem.GetValue<Boolean>('paused', False);
  ADevice.ConnectionState := ParseConnectionState(
    TOmniIPC.GetString(AItem, 'connectionState', 'disconnected'));
  if TryParseIsoDateTime(TOmniIPC.GetString(AItem, 'lastSeenIso', ''), LastSeen) then
    ADevice.LastSeen := LastSeen
  else
    ADevice.LastSeen := 0;

  AddressesValue := AItem.GetValue<TJSONArray>('addresses');
  if Assigned(AddressesValue) then
  begin
    SetLength(Addresses, AddressesValue.Count);
    for I := 0 to AddressesValue.Count - 1 do
      Addresses[I] := AddressesValue.Items[I].Value;
  end
  else
    SetLength(Addresses, 0);
  ADevice.Addresses := Addresses;
end;

class function TOmniAgentSupervisor.BuildTaskListFromPayload(
  APayload: TJSONObject): TObjectList<TOmniTask>;
var
  Items: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  Task: TOmniTask;
begin
  Result := TObjectList<TOmniTask>.Create(True);
  if not Assigned(APayload) then
    Exit;

  Items := APayload.GetValue<TJSONArray>('items');
  if not Assigned(Items) then
    Exit;

  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONObject) then
      Continue;
    Item := TJSONObject(Items.Items[I]);
    Task := TOmniTask.Create;
    FillTaskFromJSON(Task, Item);
    Result.Add(Task);
  end;
end;

class function TOmniAgentSupervisor.BuildDeviceListFromPayload(
  APayload: TJSONObject): TObjectList<TSTDevice>;
var
  Items: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  Device: TSTDevice;
begin
  Result := TObjectList<TSTDevice>.Create(True);
  if not Assigned(APayload) then
    Exit;

  Items := APayload.GetValue<TJSONArray>('items');
  if not Assigned(Items) then
    Exit;

  for I := 0 to Items.Count - 1 do
  begin
    if not (Items.Items[I] is TJSONObject) then
      Continue;
    Item := TJSONObject(Items.Items[I]);
    Device := TSTDevice.Create;
    FillDeviceFromJSON(Device, Item);
    Result.Add(Device);
  end;
end;

function TOmniAgentSupervisor.TryGetTaskListInternal(const AAction: string;
  out ATasks: TObjectList<TOmniTask>; AEnsureRunning: Boolean;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  ATasks := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := nil;
  try
    if AEnsureRunning and not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, AAction, Payload, nil, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(Payload, AVersion);
    ATasks := BuildTaskListFromPayload(Payload);
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetDevicesInternal(
  out ADevices: TObjectList<TSTDevice>; AEnsureRunning: Boolean): Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  ADevices := nil;
  Payload := nil;
  try
    if AEnsureRunning and not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_DEVICE_LIST, Payload, nil,
      OMNI_AGENT_STATUS_TIMEOUT_MS) then
      Exit;
    ADevices := BuildDeviceListFromPayload(Payload);
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetSyncthingStatusInternal(
  out AStatus: TOmniAgentSyncthingStatus; AEnsureRunning: Boolean): Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniAgentSyncthingStatus);
  Payload := nil;
  try
    if AEnsureRunning and not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_SYNCTHING_GET_STATUS, Payload, nil,
      OMNI_AGENT_STATUS_TIMEOUT_MS) then
      Exit;
    AStatus.Installed := Payload.GetValue<Boolean>('installed', False);
    AStatus.Path := TOmniIPC.GetString(Payload, 'path', '');
    AStatus.LocalDeviceID := TOmniIPC.GetString(Payload, 'localDeviceId', '');
    AStatus.Detail := TOmniIPC.GetString(Payload, 'detail', '');
    AStatus.Connected := Payload.GetValue<Boolean>('connected', False);
    AStatus.Running := Payload.GetValue<Boolean>('running', False);
    AStatus.Valid := True;
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetLocalTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetLocalTasks(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetLocalTasks(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_LOCAL, ATasks, True, AVersion);
end;

function TOmniAgentSupervisor.TryGetLocalTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetLocalTasksIfRunning(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetLocalTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_LOCAL, ATasks, False, AVersion);
end;

function TOmniAgentSupervisor.TryGetRemoteTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetRemoteTasks(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetRemoteTasks(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_REMOTE, ATasks, True, AVersion);
end;

function TOmniAgentSupervisor.TryGetRemoteTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetRemoteTasksIfRunning(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetRemoteTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_REMOTE, ATasks, False, AVersion);
end;

function TOmniAgentSupervisor.TryGetCloudTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetCloudTasks(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetCloudTasks(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_CLOUD, ATasks, True, AVersion);
end;

function TOmniAgentSupervisor.TryGetCloudTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryGetCloudTasksIfRunning(ATasks, Version);
end;

function TOmniAgentSupervisor.TryGetCloudTasksIfRunning(out ATasks: TObjectList<TOmniTask>;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_CLOUD, ATasks, False, AVersion);
end;

function TOmniAgentSupervisor.TryGetDevices(
  out ADevices: TObjectList<TSTDevice>): Boolean;
begin
  Result := TryGetDevicesInternal(ADevices, True);
end;

function TOmniAgentSupervisor.TryGetDevicesIfRunning(
  out ADevices: TObjectList<TSTDevice>): Boolean;
begin
  Result := TryGetDevicesInternal(ADevices, False);
end;

function TOmniAgentSupervisor.TryGetSyncthingStatus(
  out AStatus: TOmniAgentSyncthingStatus): Boolean;
begin
  Result := TryGetSyncthingStatusInternal(AStatus, True);
end;

function TOmniAgentSupervisor.TryGetSyncthingStatusIfRunning(
  out AStatus: TOmniAgentSyncthingStatus): Boolean;
begin
  Result := TryGetSyncthingStatusInternal(AStatus, False);
end;

function TOmniAgentSupervisor.TryWarmupSyncthing: Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
  Status: string;
begin
  Result := False;
  Response := nil;
  Payload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_SYNCTHING_WARMUP, Response, nil,
      OMNI_AGENT_WARMUP_TIMEOUT_MS) then
      Exit;
    if not ExtractResponsePayload(Response, Payload) then
      Exit;

    Status := TOmniIPC.GetString(Payload, 'status', '');
    if (Status <> 'queued') and (Status <> 'coalesced') then
    begin
      FLastError := 'Unexpected Syncthing warmup status: ' + Status;
      Exit;
    end;
    Result := True;
  finally
    Payload.Free;
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.TryApplyNetworkPolicy: Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  Payload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_NETWORK_APPLY, Payload, nil,
      OMNI_AGENT_WARMUP_TIMEOUT_MS) then
      Exit;
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryStartAllTasksInOrder: Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
  Status: string;
begin
  // Agent 侧只派发编排线程就返回，超时给到 EnsureAgentRunning + 管道往返即可
  Result := False;
  Response := nil;
  Payload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_TASK_START_ALL_IN_ORDER, Response, nil,
      OMNI_AGENT_TASK_ACTION_TIMEOUT_MS) then
      Exit;
    if not ExtractResponsePayload(Response, Payload) then
      Exit;
    Status := TOmniIPC.GetString(Payload, 'status', '');
    if (Status <> 'queued') and (Status <> 'coalesced') then
    begin
      FLastError := 'Unexpected start-all-in-order status: ' + Status;
      Exit;
    end;
    Result := True;
  finally
    Payload.Free;
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.TryPollAgentEventsIfRunning(
  ASinceSequence: Int64; out AEvents: TArray<TOmniAgentEvent>): Boolean;
var
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  Result := False;
  SetLength(AEvents, 0);
  RequestPayload := TJSONObject.Create;
  Payload := nil;
  try
    RequestPayload.AddPair('sinceSequence', TJSONNumber.Create(ASinceSequence));
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_AGENT_EVENTS_POLL,
      Payload, RequestPayload, 350) then
      Exit;

    Items := Payload.GetValue<TJSONArray>('items');
    if Assigned(Items) then
    begin
      SetLength(AEvents, Items.Count);
      for I := 0 to Items.Count - 1 do
      begin
        if Items.Items[I] is TJSONObject then
          Item := TJSONObject(Items.Items[I])
        else
          Item := nil;
        if Assigned(Item) then
        begin
          AEvents[I].Sequence := Item.GetValue<Int64>('sequence', 0);
          AEvents[I].EventName := TOmniIPC.GetString(Item, 'event', '');
          AEvents[I].Message := TOmniIPC.GetString(Item, 'message', '');
          AEvents[I].LoggedAt := TOmniIPC.GetString(Item, 'loggedAt', '');
          AEvents[I].Level := Item.GetValue<Integer>('level', 0);
        end;
      end;
    end;
    Result := True;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryPollAgentEvents(ASinceSequence: Int64;
  out AEvents: TArray<TOmniAgentEvent>): Boolean;
begin
  if not EnsureAgentRunning then
    Exit(False);
  Result := TryPollAgentEventsIfRunning(ASinceSequence, AEvents);
end;

function TOmniAgentSupervisor.TryGetSyncHistoryIfRunning(ATaskID, ALimit: Integer;
  out AItems: TArray<TOmniHistoryItem>): Boolean;
var
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  Result := False;
  SetLength(AItems, 0);
  RequestPayload := TJSONObject.Create;
  Payload := nil;
  try
    RequestPayload.AddPair('taskId', TJSONNumber.Create(ATaskID));
    RequestPayload.AddPair('limit', TJSONNumber.Create(ALimit));
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_HISTORY_LIST,
      Payload, RequestPayload, 1500) then
      Exit;

    Items := Payload.GetValue<TJSONArray>('items');
    if Assigned(Items) then
    begin
      SetLength(AItems, Items.Count);
      for I := 0 to Items.Count - 1 do
      begin
        if not (Items.Items[I] is TJSONObject) then
          Continue;
        Item := TJSONObject(Items.Items[I]);
        AItems[I].ID := Item.GetValue<Integer>('id', 0);
        AItems[I].TaskID := Item.GetValue<Integer>('taskId', 0);
        AItems[I].SyncType := TOmniIPC.GetString(Item, 'syncType', '');
        TryParseIsoDateTime(TOmniIPC.GetString(Item, 'startTime', ''), AItems[I].StartTime);
        TryParseIsoDateTime(TOmniIPC.GetString(Item, 'endTime', ''), AItems[I].EndTime);
        AItems[I].FilesScanned := Item.GetValue<Integer>('filesScanned', 0);
        AItems[I].FilesCopied := Item.GetValue<Integer>('filesCopied', 0);
        AItems[I].FilesUpdated := Item.GetValue<Integer>('filesUpdated', 0);
        AItems[I].FilesDeleted := Item.GetValue<Integer>('filesDeleted', 0);
        AItems[I].FilesSkipped := Item.GetValue<Integer>('filesSkipped', 0);
        AItems[I].BytesTransferred := Item.GetValue<Int64>('bytesTransferred', 0);
        AItems[I].ErrorMessage := TOmniIPC.GetString(Item, 'errorMessage', '');
        AItems[I].Status := TOmniIPC.GetString(Item, 'status', '');
      end;
    end;
    Result := True;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetSyncHistory(ATaskID, ALimit: Integer;
  out AItems: TArray<TOmniHistoryItem>): Boolean;
begin
  if not EnsureAgentRunning then
    Exit(False);
  Result := TryGetSyncHistoryIfRunning(ATaskID, ALimit, AItems);
end;

function TOmniAgentSupervisor.TryGetPendingConflictsIfRunning(
  out AItems: TArray<TOmniConflictItem>): Boolean;
var
  Payload: TJSONObject;
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  Result := False;
  SetLength(AItems, 0);
  Payload := nil;
  try
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_CONFLICTS_LIST, Payload) then
      Exit;

    Items := Payload.GetValue<TJSONArray>('items');
    if Assigned(Items) then
    begin
      SetLength(AItems, Items.Count);
      for I := 0 to Items.Count - 1 do
      begin
        if not (Items.Items[I] is TJSONObject) then
          Continue;
        Item := TJSONObject(Items.Items[I]);
        AItems[I].ConflictID := TOmniIPC.GetString(Item, 'conflictId', '');
        AItems[I].TaskID := TOmniIPC.GetString(Item, 'taskId', '');
        AItems[I].SourcePath := TOmniIPC.GetString(Item, 'sourcePath', '');
        AItems[I].TargetPath := TOmniIPC.GetString(Item, 'targetPath', '');
        AItems[I].SourceSize := Item.GetValue<Int64>('sourceSize', 0);
        AItems[I].TargetSize := Item.GetValue<Int64>('targetSize', 0);
        TryParseIsoDateTime(TOmniIPC.GetString(Item, 'sourceTime', ''), AItems[I].SourceTime);
        TryParseIsoDateTime(TOmniIPC.GetString(Item, 'targetTime', ''), AItems[I].TargetTime);
        TryParseIsoDateTime(TOmniIPC.GetString(Item, 'detectedAt', ''), AItems[I].DetectedAt);
      end;
    end;
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetPendingConflicts(
  out AItems: TArray<TOmniConflictItem>): Boolean;
begin
  if not EnsureAgentRunning then
    Exit(False);
  Result := TryGetPendingConflictsIfRunning(AItems);
end;

function TOmniAgentSupervisor.TryResolveConflictIfRunning(const AConflictID: string;
  AResolution: TConflictResolution; AApplyToAll: Boolean;
  out ASettled: Boolean): Boolean;
var
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  ASettled := False;
  RequestPayload := TJSONObject.Create;
  Payload := nil;
  try
    RequestPayload.AddPair('conflictId', AConflictID);
    RequestPayload.AddPair('resolution', TJSONNumber.Create(Ord(AResolution)));
    RequestPayload.AddPair('applyToAll', TJSONBool.Create(AApplyToAll));
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_CONFLICTS_RESOLVE,
      Payload, RequestPayload, 1500) then
      Exit;
    ASettled := Payload.GetValue<Boolean>('settled', False);
    Result := True;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryResolveConflict(const AConflictID: string;
  AResolution: TConflictResolution; AApplyToAll: Boolean;
  out ASettled: Boolean): Boolean;
begin
  if not EnsureAgentRunning then
    Exit(False);
  Result := TryResolveConflictIfRunning(AConflictID, AResolution, AApplyToAll, ASettled);
end;

function TOmniAgentSupervisor.TryAddLocalTask(const AData: TLocalTaskData;
  out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryAddLocalTask(AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryAddLocalTask(const AData: TLocalTaskData;
  out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildLocalTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_LOCAL, ResponsePayload, Payload, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryUpdateLocalTask(const ATaskID: string;
  const AData: TLocalTaskData; out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryUpdateLocalTask(ATaskID, AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryUpdateLocalTask(const ATaskID: string;
  const AData: TLocalTaskData; out ATask: TOmniTask;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildLocalTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_LOCAL, ResponsePayload, Payload,
      OMNI_AGENT_LOCAL_TASK_STOP_TIMEOUT_MS) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryAddRemoteTask(const AData: TRemoteTaskData;
  out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryAddRemoteTask(AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryAddRemoteTask(const AData: TRemoteTaskData;
  out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildRemoteTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_REMOTE, ResponsePayload, Payload, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryUpdateRemoteTask(const ATaskID: string;
  const AData: TRemoteTaskData; out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryUpdateRemoteTask(ATaskID, AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryUpdateRemoteTask(const ATaskID: string;
  const AData: TRemoteTaskData; out ATask: TOmniTask;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildRemoteTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_REMOTE, ResponsePayload, Payload, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryAddCloudTask(const AData: TCloudTaskData;
  out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryAddCloudTask(AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryAddCloudTask(const AData: TCloudTaskData;
  out ATask: TOmniTask; out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildCloudTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_CLOUD, ResponsePayload, Payload, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryUpdateCloudTask(const ATaskID: string;
  const AData: TCloudTaskData; out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryUpdateCloudTask(ATaskID, AData, ATask, Version);
end;

function TOmniAgentSupervisor.TryUpdateCloudTask(const ATaskID: string;
  const AData: TCloudTaskData; out ATask: TOmniTask;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildCloudTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_CLOUD, ResponsePayload, Payload, 1500) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryStartTask(ATaskType: TOmniTaskType;
  const ATaskID: string; out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryStartTask(ATaskType, ATaskID, ATask, Version);
end;

function TOmniAgentSupervisor.TryStartTask(ATaskType: TOmniTaskType;
  const ATaskID: string; out ATask: TOmniTask;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
  TimeoutMs: Cardinal;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildTaskActionPayload(ATaskType, ATaskID);
  ResponsePayload := nil;
  TimeoutMs := OMNI_AGENT_DEFAULT_TASK_TIMEOUT_MS;
  if ATaskType = ottRemote then
    TimeoutMs := OMNI_AGENT_REMOTE_TASK_START_TIMEOUT_MS;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_START, ResponsePayload, Payload,
      TimeoutMs) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryStopTask(ATaskType: TOmniTaskType;
  const ATaskID: string; out ATask: TOmniTask): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryStopTask(ATaskType, ATaskID, ATask, Version);
end;

function TOmniAgentSupervisor.TryStopTask(ATaskType: TOmniTaskType;
  const ATaskID: string; out ATask: TOmniTask;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
  TimeoutMs: Cardinal;
begin
  Result := False;
  ATask := nil;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildTaskActionPayload(ATaskType, ATaskID);
  ResponsePayload := nil;
  TimeoutMs := OMNI_AGENT_DEFAULT_TASK_TIMEOUT_MS;
  if ATaskType = ottRemote then
    TimeoutMs := OMNI_AGENT_REMOTE_TASK_STOP_TIMEOUT_MS;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_STOP, ResponsePayload, Payload,
      TimeoutMs) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    ATask := BuildTaskFromPayload(ResponsePayload);
    Result := Assigned(ATask);
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryDeleteTask(ATaskType: TOmniTaskType;
  const ATaskID: string): Boolean;
var
  Version: TOmniAgentTaskListVersion;
begin
  Result := TryDeleteTask(ATaskType, ATaskID, Version);
end;

function TOmniAgentSupervisor.TryDeleteTask(ATaskType: TOmniTaskType;
  const ATaskID: string; out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  AVersion := Default(TOmniAgentTaskListVersion);
  Payload := BuildTaskActionPayload(ATaskType, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_DELETE, ResponsePayload, Payload,
      OMNI_AGENT_LOCAL_TASK_STOP_TIMEOUT_MS) then
      Exit;
    TOmniIPC.TryParseTaskListVersion(ResponsePayload, AVersion);
    Result := True;
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryAddDevice(const ADevice: TSTDevice): Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  Response := nil;
  Payload := BuildDevicePayload(ADevice);
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_DEVICE_ADD, Response, Payload, 1500) then
      Exit;
    Result := ExtractResponsePayload(Response, ResponsePayload);
  finally
    Response.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryRemoveDevice(const ADeviceID: string): Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  Response := nil;
  Payload := BuildDeviceRemovePayload(ADeviceID);
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_DEVICE_REMOVE, Response, Payload, 1500) then
      Exit;
    Result := ExtractResponsePayload(Response, ResponsePayload);
  finally
    Response.Free;
    Payload.Free;
  end;
end;

end.
