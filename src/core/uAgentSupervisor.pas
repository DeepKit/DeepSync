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
  TOmniAgentKind = (oakTask, oakScreen);

  TOmniAgentSyncthingStatus = record
    Installed: Boolean;
    Path: string;
    LocalDeviceID: string;
    Detail: string;
    Connected: Boolean;
    Running: Boolean;
    Valid: Boolean;
  end;

  TOmniScreenBroadcastSettings = record
    Port: Word;
    FrameRate: Integer;
    JPEGQuality: Integer;
    AudioEnabled: Boolean;
    CursorEnabled: Boolean;
    CaptureSourceType: string;
    CaptureSourceValue: NativeInt;
  end;

  TOmniScreenBroadcastStatus = record
    Running: Boolean;
    Connected: Boolean;
    Port: Word;
    FrameRate: Integer;
    JPEGQuality: Integer;
    AudioEnabled: Boolean;
    CursorEnabled: Boolean;
    CaptureSourceType: string;
    CaptureSourceValue: NativeInt;
    CurrentFPS: Double;
    CurrentBitrate: Integer;
    Valid: Boolean;
  end;

  TOmniScreenViewerStatus = record
    Running: Boolean;
    Connected: Boolean;
    DeviceID: string;
    Port: Word;
    CurrentFPS: Double;
    CurrentBitrate: Integer;
    LastError: string;
    Valid: Boolean;
  end;

  TOmniScreenViewerCursorInfo = record
    DeviceID: string;
    Nickname: string;
    XNorm: Single;
    YNorm: Single;
  end;

  TOmniScreenViewerFrame = record
    Running: Boolean;
    Connected: Boolean;
    DeviceID: string;
    Port: Word;
    FrameSequence: Int64;
    CursorSequence: Int64;
    Width: Integer;
    Height: Integer;
    HasFrame: Boolean;
    ImageBase64: string;
    LastError: string;
    Cursors: TArray<TOmniScreenViewerCursorInfo>;
    Valid: Boolean;
  end;

  TOmniScreenAgentEvent = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: string;
  end;

  TOmniAgentEvent = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: string;
    Level: Integer;
  end;

  TOmniAgentSupervisor = class
  private
    FLastError: string;
    FEndpointReadyTick: array[TOmniAgentKind] of UInt64;
    FEndpointInfoTick: array[TOmniAgentKind] of UInt64;
    FEndpointInfoSummary: array[TOmniAgentKind] of string;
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
      out ATasks: TObjectList<TOmniTask>; AEnsureRunning: Boolean): Boolean;
    function TryGetDevicesInternal(out ADevices: TObjectList<TSTDevice>;
      AEnsureRunning: Boolean): Boolean;
    function TryGetSyncthingStatusInternal(
      out AStatus: TOmniAgentSyncthingStatus; AEnsureRunning: Boolean): Boolean;
  public
    { IPC 反序列化入口: 纯静态无副作用, 公开以便回归测试覆盖
      "DB->TaskManager->Engine->Agent IPC" 最后一段 (REQ-003) }
    class procedure FillTaskFromJSON(ATask: TOmniTask; AItem: TJSONObject); static;
    class function BuildTaskListFromPayload(APayload: TJSONObject): TObjectList<TOmniTask>; static;

    function EnsureAgentRunning: Boolean;
    function EnsureScreenAgentRunning: Boolean;
    function TryPingAgent: Boolean;
    function TryGetAgentInfo(out AInfoSummary: string): Boolean;
    function TryGetScreenAgentInfo(out AInfoSummary: string): Boolean;
    function TryGetLocalTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetLocalTasks(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetRemoteTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetRemoteTasks(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetCloudTasksIfRunning(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetCloudTasks(out ATasks: TObjectList<TOmniTask>): Boolean;
    function TryGetDevicesIfRunning(out ADevices: TObjectList<TSTDevice>): Boolean;
    function TryGetDevices(out ADevices: TObjectList<TSTDevice>): Boolean;
    function TryGetSyncthingStatusIfRunning(
      out AStatus: TOmniAgentSyncthingStatus): Boolean;
    function TryGetSyncthingStatus(out AStatus: TOmniAgentSyncthingStatus): Boolean;
    function TryWarmupSyncthing: Boolean;
    function TryPollAgentEventsIfRunning(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>): Boolean;
    function TryPollAgentEvents(ASinceSequence: Int64;
      out AEvents: TArray<TOmniAgentEvent>): Boolean;
    function TryStartScreenBroadcast(const ASettings: TOmniScreenBroadcastSettings;
      out AStatus: TOmniScreenBroadcastStatus): Boolean;
    function TryUpdateScreenBroadcastSettings(
      const ASettings: TOmniScreenBroadcastSettings;
      out AStatus: TOmniScreenBroadcastStatus): Boolean;
    function TryGetScreenBroadcastStatusIfRunning(
      out AStatus: TOmniScreenBroadcastStatus): Boolean;
    function TryGetScreenBroadcastStatus(
      out AStatus: TOmniScreenBroadcastStatus): Boolean;
    function TryStopScreenBroadcast(
      out AStatus: TOmniScreenBroadcastStatus): Boolean;
    function TryStartScreenViewer(const ADeviceID: string; APort: Word;
      out AStatus: TOmniScreenViewerStatus): Boolean;
    function TryGetScreenViewerStatusIfRunning(
      out AStatus: TOmniScreenViewerStatus; const ADeviceID: string = ''): Boolean;
    function TryGetScreenViewerStatus(
      out AStatus: TOmniScreenViewerStatus; const ADeviceID: string = ''): Boolean;
    function TryStopScreenViewer(
      out AStatus: TOmniScreenViewerStatus; const ADeviceID: string = ''): Boolean;
    function TryGetScreenViewerFrameIfRunning(const ADeviceID: string;
      ASinceFrameSequence, ASinceCursorSequence: Int64;
      out AFrame: TOmniScreenViewerFrame): Boolean;
    function TryPollScreenEventsIfRunning(ASinceSequence: Int64;
      out AEvents: TArray<TOmniScreenAgentEvent>): Boolean;
    function TryPollScreenEvents(ASinceSequence: Int64;
      out AEvents: TArray<TOmniScreenAgentEvent>): Boolean;
    function TryAddLocalTask(const AData: TLocalTaskData; out ATask: TOmniTask): Boolean;
    function TryUpdateLocalTask(const ATaskID: string; const AData: TLocalTaskData;
      out ATask: TOmniTask): Boolean;
    function TryAddRemoteTask(const AData: TRemoteTaskData; out ATask: TOmniTask): Boolean;
    function TryUpdateRemoteTask(const ATaskID: string; const AData: TRemoteTaskData;
      out ATask: TOmniTask): Boolean;
    function TryAddCloudTask(const AData: TCloudTaskData; out ATask: TOmniTask): Boolean;
    function TryUpdateCloudTask(const ATaskID: string; const AData: TCloudTaskData;
      out ATask: TOmniTask): Boolean;
    function TryStartTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask): Boolean;
    function TryStopTask(ATaskType: TOmniTaskType; const ATaskID: string;
      out ATask: TOmniTask): Boolean;
    function TryDeleteTask(ATaskType: TOmniTaskType; const ATaskID: string): Boolean;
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
  OMNI_AGENT_REMOTE_TASK_START_TIMEOUT_MS = 15000;
  OMNI_AGENT_REMOTE_TASK_STOP_TIMEOUT_MS = 8000;
  OMNI_AGENT_DEFAULT_TASK_TIMEOUT_MS = 5000;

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

function BuildCloudTaskPayload(const AData: TCloudTaskData;
  const ATaskID: string = ''): TJSONObject;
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
  Result.AddPair('accessToken', AData.AccessToken);
  Result.AddPair('refreshToken', AData.RefreshToken);
  Result.AddPair('tokenExpiresAt', TJSONNumber.Create(AData.TokenExpiresAt));
  Result.AddPair('s3AccessKey', AData.S3AccessKey);
  Result.AddPair('s3SecretKey', AData.S3SecretKey);
  Result.AddPair('s3Endpoint', AData.S3Endpoint);
  Result.AddPair('s3Region', AData.S3Region);
  Result.AddPair('oneDriveClientId', AData.OneDriveClientId);
  Result.AddPair('oneDriveRedirectUri', AData.OneDriveRedirectUri);
  Result.AddPair('googleDriveClientSecret', AData.GoogleDriveClientSecret);
  Result.AddPair('googleDriveRedirectUri', AData.GoogleDriveRedirectUri);
  Result.AddPair('baiduPanAppKey', AData.BaiduPanAppKey);
  Result.AddPair('baiduPanSecretKey', AData.BaiduPanSecretKey);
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

function BuildScreenBroadcastPayload(
  const ASettings: TOmniScreenBroadcastSettings): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('port', TJSONNumber.Create(ASettings.Port));
  Result.AddPair('frameRate', TJSONNumber.Create(ASettings.FrameRate));
  Result.AddPair('jpegQuality', TJSONNumber.Create(ASettings.JPEGQuality));
  Result.AddPair('audioEnabled', TJSONBool.Create(ASettings.AudioEnabled));
  Result.AddPair('cursorEnabled', TJSONBool.Create(ASettings.CursorEnabled));
  Result.AddPair('captureSourceType', ASettings.CaptureSourceType);
  Result.AddPair('captureSourceValue', TJSONNumber.Create(Int64(ASettings.CaptureSourceValue)));
end;

function BuildScreenViewerStartPayload(const ADeviceID: string; APort: Word): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceId', ADeviceID);
  Result.AddPair('port', TJSONNumber.Create(APort));
end;

function BuildScreenViewerTargetPayload(const ADeviceID: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceId', ADeviceID);
end;

function BuildScreenViewerFrameRequestPayload(const ADeviceID: string;
  ASinceFrameSequence, ASinceCursorSequence: Int64): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceId', ADeviceID);
  Result.AddPair('sinceFrameSequence', TJSONNumber.Create(ASinceFrameSequence));
  Result.AddPair('sinceCursorSequence', TJSONNumber.Create(ASinceCursorSequence));
end;

function BuildTaskFromPayload(APayload: TJSONObject): TOmniTask;
begin
  Result := nil;
  if not Assigned(APayload) then
    Exit;
  Result := TOmniTask.Create;
  TOmniAgentSupervisor.FillTaskFromJSON(Result, APayload);
end;

procedure FillScreenViewerStatusFromPayload(APayload: TJSONObject;
  out AStatus: TOmniScreenViewerStatus);
begin
  AStatus := Default(TOmniScreenViewerStatus);
  if not Assigned(APayload) then
    Exit;

  AStatus.Running := APayload.GetValue<Boolean>('running', False);
  AStatus.Connected := APayload.GetValue<Boolean>('connected', False);
  AStatus.DeviceID := TOmniIPC.GetString(APayload, 'deviceId', '');
  AStatus.Port := Word(APayload.GetValue<Integer>('port', 9528));
  AStatus.CurrentFPS := APayload.GetValue<Double>('currentFps', 0);
  AStatus.CurrentBitrate := APayload.GetValue<Integer>('currentBitrate', 0);
  AStatus.LastError := TOmniIPC.GetString(APayload, 'lastError', '');
  AStatus.Valid := True;
end;

procedure FillScreenViewerFrameFromPayload(APayload: TJSONObject;
  out AFrame: TOmniScreenViewerFrame);
var
  CursorItems: TJSONArray;
  CursorItem: TJSONObject;
  I: Integer;
begin
  AFrame := Default(TOmniScreenViewerFrame);
  if not Assigned(APayload) then
    Exit;

  AFrame.Running := APayload.GetValue<Boolean>('running', False);
  AFrame.Connected := APayload.GetValue<Boolean>('connected', False);
  AFrame.DeviceID := TOmniIPC.GetString(APayload, 'deviceId', '');
  AFrame.Port := Word(APayload.GetValue<Integer>('port', 9528));
  AFrame.FrameSequence := APayload.GetValue<Int64>('frameSequence', 0);
  AFrame.CursorSequence := APayload.GetValue<Int64>('cursorSequence', 0);
  AFrame.Width := APayload.GetValue<Integer>('width', 0);
  AFrame.Height := APayload.GetValue<Integer>('height', 0);
  AFrame.HasFrame := APayload.GetValue<Boolean>('hasFrame', False);
  AFrame.ImageBase64 := TOmniIPC.GetString(APayload, 'imageBase64', '');
  AFrame.LastError := TOmniIPC.GetString(APayload, 'lastError', '');

  CursorItems := APayload.GetValue<TJSONArray>('cursors');
  if Assigned(CursorItems) then
  begin
    SetLength(AFrame.Cursors, CursorItems.Count);
    for I := 0 to CursorItems.Count - 1 do
      if CursorItems.Items[I] is TJSONObject then
      begin
        CursorItem := TJSONObject(CursorItems.Items[I]);
        AFrame.Cursors[I].DeviceID := TOmniIPC.GetString(CursorItem, 'deviceId', '');
        AFrame.Cursors[I].Nickname := TOmniIPC.GetString(CursorItem, 'nickname', '');
        AFrame.Cursors[I].XNorm := CursorItem.GetValue<Double>('xNorm', 0);
        AFrame.Cursors[I].YNorm := CursorItem.GetValue<Double>('yNorm', 0);
      end;
  end
  else
    SetLength(AFrame.Cursors, 0);

  AFrame.Valid := True;
end;

function TOmniAgentSupervisor.GetCommandPipeName(AKind: TOmniAgentKind): string;
begin
  case AKind of
    oakTask:
      Result := OMNI_PIPE_AGENT_COMMAND;
    oakScreen:
      Result := OMNI_PIPE_SCREEN_COMMAND;
  else
    Result := OMNI_PIPE_AGENT_COMMAND;
  end;
end;

function TOmniAgentSupervisor.GetExeFileName(AKind: TOmniAgentKind): string;
begin
  case AKind of
    oakTask:
      Result := 'DeepSync.Agent.exe';
    oakScreen:
      Result := 'DeepSync.ScreenAgent.exe';
  else
    Result := 'DeepSync.Agent.exe';
  end;
end;

function TOmniAgentSupervisor.GetDisplayName(AKind: TOmniAgentKind): string;
begin
  case AKind of
    oakTask:
      Result := 'Agent';
    oakScreen:
      Result := 'ScreenAgent';
  else
    Result := 'Agent';
  end;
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
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Win64\Release'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Win64\Debug'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Release'));
      AddCandidateDir(TPath.Combine(BaseDir, 'bin\Debug'));

      BaseDir := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(BaseDir));
      if Trim(BaseDir) = '' then
        Break;
    end;

    CurrentDir := GetCurrentDir;
    AddCandidateDir(CurrentDir);
    AddCandidateDir(TPath.Combine(CurrentDir, 'bin\Win64\Release'));
    AddCandidateDir(TPath.Combine(CurrentDir, 'bin\Win64\Debug'));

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

function TOmniAgentSupervisor.StartProcess(AKind: TOmniAgentKind): Boolean;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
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
    ResponseJSON := TNamedPipeJsonClient.Call(GetCommandPipeName(AKind), RequestJSON, ATimeoutMs);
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

  PayloadValue := AResponse.GetValue('payload');
  if Assigned(PayloadValue) and (PayloadValue is TJSONObject) then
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

function TOmniAgentSupervisor.EnsureScreenAgentRunning: Boolean;
begin
  Result := EnsureEndpointRunning(oakScreen);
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

function TOmniAgentSupervisor.TryGetScreenAgentInfo(
  out AInfoSummary: string): Boolean;
begin
  Result := TryGetEndpointInfo(oakScreen, AInfoSummary);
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
        CloudData.OneDriveClientId := TOmniIPC.GetString(AItem, 'oneDriveClientId', '');
        CloudData.OneDriveRedirectUri := TOmniIPC.GetString(AItem, 'oneDriveRedirectUri', '');
        CloudData.GoogleDriveClientSecret := TOmniIPC.GetString(AItem, 'googleDriveClientSecret', '');
        CloudData.GoogleDriveRedirectUri := TOmniIPC.GetString(AItem, 'googleDriveRedirectUri', '');
        CloudData.BaiduPanAppKey := TOmniIPC.GetString(AItem, 'baiduPanAppKey', '');
        CloudData.BaiduPanSecretKey := TOmniIPC.GetString(AItem, 'baiduPanSecretKey', '');
        CloudData.BaiduPanRemotePath := TOmniIPC.GetString(AItem, 'baiduPanRemotePath', '');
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
  out ATasks: TObjectList<TOmniTask>; AEnsureRunning: Boolean): Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  ATasks := nil;
  Payload := nil;
  try
    if AEnsureRunning and not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, AAction, Payload, nil, 1500) then
      Exit;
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
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_LOCAL, ATasks, True);
end;

function TOmniAgentSupervisor.TryGetLocalTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_LOCAL, ATasks, False);
end;

function TOmniAgentSupervisor.TryGetRemoteTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_REMOTE, ATasks, True);
end;

function TOmniAgentSupervisor.TryGetRemoteTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_REMOTE, ATasks, False);
end;

function TOmniAgentSupervisor.TryGetCloudTasks(
  out ATasks: TObjectList<TOmniTask>): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_CLOUD, ATasks, True);
end;

function TOmniAgentSupervisor.TryGetCloudTasksIfRunning(
  out ATasks: TObjectList<TOmniTask>): Boolean;
begin
  Result := TryGetTaskListInternal(OMNI_IPC_ACTION_TASK_LIST_CLOUD, ATasks, False);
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
begin
  Result := False;
  Response := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_SYNCTHING_WARMUP, Response, nil,
      OMNI_AGENT_WARMUP_TIMEOUT_MS) then
      Exit;
    Result := ExtractResponsePayload(Response, Payload);
  finally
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

function TOmniAgentSupervisor.TryStartScreenBroadcast(
  const ASettings: TOmniScreenBroadcastSettings;
  out AStatus: TOmniScreenBroadcastStatus): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenBroadcastStatus);
  Payload := BuildScreenBroadcastPayload(ASettings);
  ResponsePayload := nil;
  try
    if not EnsureScreenAgentRunning then
      Exit;
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_BROADCAST_START,
      ResponsePayload, Payload, 2000) then
      Exit;
    Result := TryGetScreenBroadcastStatus(AStatus);
    if not Result and Assigned(ResponsePayload) then
    begin
      AStatus.Running := ResponsePayload.GetValue<Boolean>('running', False);
      AStatus.Connected := ResponsePayload.GetValue<Boolean>('connected', False);
      AStatus.Port := ResponsePayload.GetValue<Integer>('port', 9528);
      AStatus.FrameRate := ResponsePayload.GetValue<Integer>('frameRate', 15);
      AStatus.JPEGQuality := ResponsePayload.GetValue<Integer>('jpegQuality', 60);
      AStatus.AudioEnabled := ResponsePayload.GetValue<Boolean>('audioEnabled', False);
      AStatus.CursorEnabled := ResponsePayload.GetValue<Boolean>('cursorEnabled', True);
      AStatus.CaptureSourceType := TOmniIPC.GetString(ResponsePayload, 'captureSourceType', '');
      AStatus.CaptureSourceValue := NativeInt(ResponsePayload.GetValue<Int64>('captureSourceValue', 0));
      AStatus.CurrentFPS := ResponsePayload.GetValue<Double>('currentFps', 0);
      AStatus.CurrentBitrate := ResponsePayload.GetValue<Integer>('currentBitrate', 0);
      AStatus.Valid := True;
      Result := True;
    end;
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryUpdateScreenBroadcastSettings(
  const ASettings: TOmniScreenBroadcastSettings;
  out AStatus: TOmniScreenBroadcastStatus): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenBroadcastStatus);
  Payload := BuildScreenBroadcastPayload(ASettings);
  ResponsePayload := nil;
  try
    if not EnsureScreenAgentRunning then
      Exit;
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_BROADCAST_UPDATE_SETTINGS,
      ResponsePayload, Payload, 1500) then
      Exit;
    Result := TryGetScreenBroadcastStatus(AStatus);
    if not Result and Assigned(ResponsePayload) then
    begin
      AStatus.Running := ResponsePayload.GetValue<Boolean>('running', False);
      AStatus.Connected := ResponsePayload.GetValue<Boolean>('connected', False);
      AStatus.Port := ResponsePayload.GetValue<Integer>('port', 9528);
      AStatus.FrameRate := ResponsePayload.GetValue<Integer>('frameRate', 15);
      AStatus.JPEGQuality := ResponsePayload.GetValue<Integer>('jpegQuality', 60);
      AStatus.AudioEnabled := ResponsePayload.GetValue<Boolean>('audioEnabled', False);
      AStatus.CursorEnabled := ResponsePayload.GetValue<Boolean>('cursorEnabled', True);
      AStatus.CaptureSourceType := TOmniIPC.GetString(ResponsePayload, 'captureSourceType', '');
      AStatus.CaptureSourceValue := NativeInt(ResponsePayload.GetValue<Int64>('captureSourceValue', 0));
      AStatus.CurrentFPS := ResponsePayload.GetValue<Double>('currentFps', 0);
      AStatus.CurrentBitrate := ResponsePayload.GetValue<Integer>('currentBitrate', 0);
      AStatus.Valid := True;
      Result := True;
    end;
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetScreenBroadcastStatusIfRunning(
  out AStatus: TOmniScreenBroadcastStatus): Boolean;
var
  Payload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenBroadcastStatus);
  Payload := nil;
  try
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS,
      Payload, nil, 350) then
      Exit;
    AStatus.Running := Payload.GetValue<Boolean>('running', False);
    AStatus.Connected := Payload.GetValue<Boolean>('connected', False);
    AStatus.Port := Payload.GetValue<Integer>('port', 9528);
    AStatus.FrameRate := Payload.GetValue<Integer>('frameRate', 15);
    AStatus.JPEGQuality := Payload.GetValue<Integer>('jpegQuality', 60);
    AStatus.AudioEnabled := Payload.GetValue<Boolean>('audioEnabled', False);
    AStatus.CursorEnabled := Payload.GetValue<Boolean>('cursorEnabled', True);
    AStatus.CaptureSourceType := TOmniIPC.GetString(Payload, 'captureSourceType', '');
    AStatus.CaptureSourceValue := NativeInt(Payload.GetValue<Int64>('captureSourceValue', 0));
    AStatus.CurrentFPS := Payload.GetValue<Double>('currentFps', 0);
    AStatus.CurrentBitrate := Payload.GetValue<Integer>('currentBitrate', 0);
    AStatus.Valid := True;
    Result := True;
  finally
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetScreenBroadcastStatus(
  out AStatus: TOmniScreenBroadcastStatus): Boolean;
begin
  Result := False;
  AStatus := Default(TOmniScreenBroadcastStatus);
  if not EnsureScreenAgentRunning then
    Exit;
  if not TryGetScreenBroadcastStatusIfRunning(AStatus) then
    Exit;
  Result := True;
end;

function TOmniAgentSupervisor.TryStopScreenBroadcast(
  out AStatus: TOmniScreenBroadcastStatus): Boolean;
var
  Response: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenBroadcastStatus);
  Response := nil;
  try
    if not EnsureScreenAgentRunning then
      Exit;
    if not TryCall(oakScreen, OMNI_IPC_ACTION_SCREEN_BROADCAST_STOP, Response, nil, 1500) then
      Exit;
    if not ExtractResponsePayload(Response, Payload) then
      Exit;
    Result := TryGetScreenBroadcastStatus(AStatus);
    if not Result then
    begin
      AStatus.Running := False;
      AStatus.Valid := True;
      Result := True;
    end;
  finally
    Response.Free;
  end;
end;

function TOmniAgentSupervisor.TryStartScreenViewer(const ADeviceID: string;
  APort: Word; out AStatus: TOmniScreenViewerStatus): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenViewerStatus);
  Payload := BuildScreenViewerStartPayload(ADeviceID, APort);
  ResponsePayload := nil;
  try
    if not EnsureScreenAgentRunning then
      Exit;
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_VIEWER_START,
      ResponsePayload, Payload, 2000) then
      Exit;
    Result := TryGetScreenViewerStatus(AStatus);
    if not Result and Assigned(ResponsePayload) then
    begin
      FillScreenViewerStatusFromPayload(ResponsePayload, AStatus);
      Result := AStatus.Valid;
    end;
  finally
    ResponsePayload.Free;
    Payload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetScreenViewerStatusIfRunning(
  out AStatus: TOmniScreenViewerStatus; const ADeviceID: string): Boolean;
var
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenViewerStatus);
  RequestPayload := nil;
  Payload := nil;
  try
    if Trim(ADeviceID) <> '' then
      RequestPayload := BuildScreenViewerTargetPayload(ADeviceID);
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_VIEWER_GET_STATUS,
      Payload, RequestPayload, 350) then
      Exit;
    FillScreenViewerStatusFromPayload(Payload, AStatus);
    Result := AStatus.Valid;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetScreenViewerStatus(
  out AStatus: TOmniScreenViewerStatus; const ADeviceID: string): Boolean;
begin
  Result := False;
  AStatus := Default(TOmniScreenViewerStatus);
  if not EnsureScreenAgentRunning then
    Exit;
  if not TryGetScreenViewerStatusIfRunning(AStatus, ADeviceID) then
    Exit;
  Result := True;
end;

function TOmniAgentSupervisor.TryStopScreenViewer(
  out AStatus: TOmniScreenViewerStatus; const ADeviceID: string): Boolean;
var
  Response: TJSONObject;
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  AStatus := Default(TOmniScreenViewerStatus);
  Response := nil;
  RequestPayload := nil;
  try
    if not EnsureScreenAgentRunning then
      Exit;
    if Trim(ADeviceID) <> '' then
      RequestPayload := BuildScreenViewerTargetPayload(ADeviceID);
    if not TryCall(oakScreen, OMNI_IPC_ACTION_SCREEN_VIEWER_STOP, Response, RequestPayload, 1500) then
      Exit;
    if not ExtractResponsePayload(Response, Payload) then
      Exit;
    Result := TryGetScreenViewerStatus(AStatus, ADeviceID);
    if not Result then
    begin
      FillScreenViewerStatusFromPayload(Payload, AStatus);
      if not AStatus.Valid then
      begin
        AStatus.Running := False;
        AStatus.Valid := True;
      end;
      Result := True;
    end;
  finally
    Response.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryGetScreenViewerFrameIfRunning(
  const ADeviceID: string; ASinceFrameSequence, ASinceCursorSequence: Int64;
  out AFrame: TOmniScreenViewerFrame): Boolean;
var
  RequestPayload: TJSONObject;
  Payload: TJSONObject;
begin
  Result := False;
  AFrame := Default(TOmniScreenViewerFrame);
  RequestPayload := BuildScreenViewerFrameRequestPayload(ADeviceID,
    ASinceFrameSequence, ASinceCursorSequence);
  Payload := nil;
  try
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_VIEWER_GET_FRAME,
      Payload, RequestPayload, 350) then
      Exit;
    FillScreenViewerFrameFromPayload(Payload, AFrame);
    Result := AFrame.Valid;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryPollScreenEventsIfRunning(ASinceSequence: Int64;
  out AEvents: TArray<TOmniScreenAgentEvent>): Boolean;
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
    if not TryCallWithPayload(oakScreen, OMNI_IPC_ACTION_SCREEN_EVENTS_POLL,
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
        end;
      end;
    end;
    Result := True;
  finally
    Payload.Free;
    RequestPayload.Free;
  end;
end;

function TOmniAgentSupervisor.TryPollScreenEvents(ASinceSequence: Int64;
  out AEvents: TArray<TOmniScreenAgentEvent>): Boolean;
begin
  if not EnsureScreenAgentRunning then
    Exit(False);
  Result := TryPollScreenEventsIfRunning(ASinceSequence, AEvents);
end;

function TOmniAgentSupervisor.TryAddLocalTask(const AData: TLocalTaskData;
  out ATask: TOmniTask): Boolean;
var
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildLocalTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_LOCAL, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildLocalTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_LOCAL, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildRemoteTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_REMOTE, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildRemoteTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_REMOTE, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildCloudTaskPayload(AData);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_ADD_CLOUD, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  ATask := nil;
  Payload := BuildCloudTaskPayload(AData, ATaskID);
  ResponsePayload := nil;
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCallWithPayload(oakTask, OMNI_IPC_ACTION_TASK_UPDATE_CLOUD, ResponsePayload, Payload, 1500) then
      Exit;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
  TimeoutMs: Cardinal;
begin
  Result := False;
  ATask := nil;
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
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
  TimeoutMs: Cardinal;
begin
  Result := False;
  ATask := nil;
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
  Response: TJSONObject;
  Payload: TJSONObject;
  ResponsePayload: TJSONObject;
begin
  Result := False;
  Response := nil;
  Payload := BuildTaskActionPayload(ATaskType, ATaskID);
  try
    if not EnsureAgentRunning then
      Exit;
    if not TryCall(oakTask, OMNI_IPC_ACTION_TASK_DELETE, Response, Payload, 1500) then
      Exit;
    Result := ExtractResponsePayload(Response, ResponsePayload);
  finally
    Response.Free;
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
