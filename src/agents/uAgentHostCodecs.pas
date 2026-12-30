unit uAgentHostCodecs;

{*******************************************************************************
  uAgentHostCodecs - Pure JSON Task/Device Serialization & Request Parsing Codecs

  Gate 0:
  1. 复用检查：现有最近邻是 src/agents/uAgentHost.pas:BuildTaskItemForSnapshot / Parse*TaskData。
  2. 不复用理由：uAgentHost.pas 已达 2118 行超过 2000 行红线，必须将纯 JSON 编解码与请求解析抽离独立单元，保持宿主专注生命周期、锁与 IPC 路由。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/agents/uAgentHostCodecs.pas）。
*******************************************************************************}

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.JSON,
  uTaskManager,
  uSyncthingModels,
  uTaskContracts,
  uCloudStorageInterface;

function TaskTypeToString(ATaskType: TOmniTaskType): string;
function TaskStatusToString(AStatus: TOmniTaskStatus): string;
function RuntimePhaseToString(APhase: TOmniTaskRuntimePhase): string;
function ConnectionStateToString(AState: TSTConnectionState): string;
function CloudStorageTypeToString(AStorageType: TCloudStorageType): string;
function CloudDirectionToString(ADirection: TCloudTaskDirection): string;
function CloudConflictStrategyToString(AConflictStrategy: TCloudConflictStrategy): string;
function TryParseTaskType(const AValue: string; out ATaskType: TOmniTaskType): Boolean;

function ParseLocalTaskData(APayload: TJSONObject; out AData: TLocalTaskData): Boolean;
function ParseRemoteTaskData(APayload: TJSONObject; out AData: TRemoteTaskData): Boolean;
function ParseCloudTaskData(APayload: TJSONObject; var AData: TCloudTaskData): Boolean;
function ParseDevice(APayload: TJSONObject; out ADevice: TSTDevice): Boolean;

// Single redaction implementation shared by IPC responses and snapshots.
function BuildTaskItemJson(ATask: TOmniTask): TJSONObject;

implementation

uses
  System.SysUtils,
  System.DateUtils,
  uOmniIPC;

function TaskTypeToString(ATaskType: TOmniTaskType): string;
begin
  case ATaskType of
    ottLocal:
      Result := 'local';
    ottRemote:
      Result := 'remote';
    ottCloud:
      Result := 'cloud';
  else
    Result := 'unknown';
  end;
end;

function TaskStatusToString(AStatus: TOmniTaskStatus): string;
begin
  case AStatus of
    otsIdle:
      Result := 'idle';
    otsRunning:
      Result := 'running';
    otsPaused:
      Result := 'paused';
    otsError:
      Result := 'error';
    otsComplete:
      Result := 'complete';
  else
    Result := 'unknown';
  end;
end;

function RuntimePhaseToString(APhase: TOmniTaskRuntimePhase): string;
begin
  case APhase of
    otrpNone:
      Result := 'none';
    otrpPreparing:
      Result := 'preparing';
    otrpWatchingAndScanning:
      Result := 'watching-and-scanning';
  else
    Result := 'unknown';
  end;
end;

function ConnectionStateToString(AState: TSTConnectionState): string;
begin
  case AState of
    csDisconnected:
      Result := 'disconnected';
    csConnecting:
      Result := 'connecting';
    csConnected:
      Result := 'connected';
    csSyncing:
      Result := 'syncing';
    csError:
      Result := 'error';
  else
    Result := 'unknown';
  end;
end;

function CloudStorageTypeToString(AStorageType: TCloudStorageType): string;
begin
  case AStorageType of
    cstS3:
      Result := 's3';
    cstAliyunDrive:
      Result := 'aliyundrive';
    cstOneDrive:
      Result := 'onedrive';
    cstBaiduPan:
      Result := 'baidupan';
    cstGoogleDrive:
      Result := 'googledrive';
    cstWebDAV:
      Result := 'webdav';
  else
    Result := 'unknown';
  end;
end;

function CloudDirectionToString(ADirection: TCloudTaskDirection): string;
begin
  case ADirection of
    ctdUpload:
      Result := 'upload';
    ctdDownload:
      Result := 'download';
    ctdTwoWay:
      Result := 'two-way';
  else
    Result := 'unknown';
  end;
end;

function CloudConflictStrategyToString(AConflictStrategy: TCloudConflictStrategy): string;
begin
  case AConflictStrategy of
    ccsLocalPriority:
      Result := 'local-priority';
    ccsRemotePriority:
      Result := 'remote-priority';
    ccsNewerWins:
      Result := 'newer-wins';
    ccsSkip:
      Result := 'skip';
    ccsManual:
      Result := 'manual';
  else
    Result := 'newer-wins';
  end;
end;

function TryParseTaskType(const AValue: string; out ATaskType: TOmniTaskType): Boolean;
begin
  Result := True;
  if SameText(AValue, 'local') then
    ATaskType := ottLocal
  else if SameText(AValue, 'remote') then
    ATaskType := ottRemote
  else if SameText(AValue, 'cloud') then
    ATaskType := ottCloud
  else
  begin
    ATaskType := ottLocal;
    Result := False;
  end;
end;

function ParseLocalTaskData(APayload: TJSONObject; out AData: TLocalTaskData): Boolean;
begin
  AData := Default(TLocalTaskData);
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.TaskName := TOmniIPC.GetString(APayload, 'taskName',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.SourcePath := TOmniIPC.GetString(APayload, 'sourcePath', '');
  AData.TargetPath := TOmniIPC.GetString(APayload, 'targetPath', '');
  AData.SyncMode := APayload.GetValue<Integer>('syncMode', 0);
  AData.SyncDirection := APayload.GetValue<Integer>('syncDirection', 0);
  AData.FileCategory := APayload.GetValue<Integer>('fileCategory', 0);
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);
  AData.FilterRules := TOmniIPC.GetString(APayload, 'filterRules', '');
  AData.UseDefaultExcludes := APayload.GetValue<Boolean>('useDefaultExcludes', True);
end;

function ParseRemoteTaskData(APayload: TJSONObject; out AData: TRemoteTaskData): Boolean;
var
  DeviceIDsValue: TJSONArray;
  I: Integer;
begin
  AData := Default(TRemoteTaskData);
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.FolderID := TOmniIPC.GetString(APayload, 'folderId', '');
  AData.FolderLabel := TOmniIPC.GetString(APayload, 'folderLabel',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.LocalPath := TOmniIPC.GetString(APayload, 'localPath',
    TOmniIPC.GetString(APayload, 'sourcePath', ''));
  AData.SyncType := APayload.GetValue<Integer>('syncType', 0);
  AData.VersioningMode := APayload.GetValue<Integer>('versioningMode', 0);
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);

  DeviceIDsValue := APayload.GetValue<TJSONArray>('deviceIds');
  if Assigned(DeviceIDsValue) then
  begin
    SetLength(AData.DeviceIDs, DeviceIDsValue.Count);
    for I := 0 to DeviceIDsValue.Count - 1 do
      AData.DeviceIDs[I] := DeviceIDsValue.Items[I].Value;
  end
  else
    SetLength(AData.DeviceIDs, 0);
end;

function ParseCloudTaskData(APayload: TJSONObject; var AData: TCloudTaskData): Boolean;
var
  DirectionValue: string;
  ConflictValue: string;
begin
  Result := Assigned(APayload);
  if not Result then
    Exit;

  AData.TaskName := TOmniIPC.GetString(APayload, 'taskName',
    TOmniIPC.GetString(APayload, 'name', ''));
  AData.StorageType := ParseCloudStorageType(
    TOmniIPC.GetString(APayload, 'storageType', 's3'));
  AData.LocalPath := TOmniIPC.GetString(APayload, 'localPath',
    TOmniIPC.GetString(APayload, 'sourcePath', ''));
  AData.RemoteBucketOrDrive := TOmniIPC.GetString(APayload, 'remoteBucketOrDrive', '');
  AData.RemotePath := TOmniIPC.GetString(APayload, 'remotePath', '');
  AData.RemoteFolderId := TOmniIPC.GetString(APayload, 'remoteFolderId', '');
  DirectionValue := TOmniIPC.GetString(APayload, 'direction', 'upload');
  if SameText(DirectionValue, 'download') then
    AData.Direction := ctdDownload
  else if SameText(DirectionValue, 'two-way') then
    AData.Direction := ctdTwoWay
  else
    AData.Direction := ctdUpload;
  ConflictValue := TOmniIPC.GetString(APayload, 'conflictStrategy', 'newer-wins');
  if SameText(ConflictValue, 'local-priority') then
    AData.ConflictStrategy := ccsLocalPriority
  else if SameText(ConflictValue, 'remote-priority') then
    AData.ConflictStrategy := ccsRemotePriority
  else if SameText(ConflictValue, 'skip') then
    AData.ConflictStrategy := ccsSkip
  else if SameText(ConflictValue, 'manual') then
    AData.ConflictStrategy := ccsManual
  else
    AData.ConflictStrategy := ccsNewerWins;
  AData.Enabled := APayload.GetValue<Boolean>('enabled', True);

  AData.DomainId := TOmniIPC.GetString(APayload, 'domainId', '');
  AData.ClientId := TOmniIPC.GetString(APayload, 'clientId', '');
  // Secrets are only accepted when the client explicitly submits them;
  // omitted keys preserve stored values during update operations.
  if APayload.GetValue('accessToken') <> nil then
    AData.AccessToken := TOmniIPC.GetString(APayload, 'accessToken', '');
  if APayload.GetValue('refreshToken') <> nil then
    AData.RefreshToken := TOmniIPC.GetString(APayload, 'refreshToken', '');
  if (APayload.GetValue('tokenExpiresAtIso') <> nil) or
     (APayload.GetValue('tokenExpiresAt') <> nil) then
    if not TryISO8601ToDate(TOmniIPC.GetString(APayload, 'tokenExpiresAtIso', ''), AData.TokenExpiresAt, True) then
      AData.TokenExpiresAt := APayload.GetValue<Double>('tokenExpiresAt', 0);

  if APayload.GetValue('s3AccessKey') <> nil then
    AData.S3AccessKey := TOmniIPC.GetString(APayload, 's3AccessKey', '');
  if APayload.GetValue('s3SecretKey') <> nil then
    AData.S3SecretKey := TOmniIPC.GetString(APayload, 's3SecretKey', '');
  AData.S3Endpoint := TOmniIPC.GetString(APayload, 's3Endpoint', '');
  AData.S3Region := TOmniIPC.GetString(APayload, 's3Region', '');
  AData.WebDAVUrl := TOmniIPC.GetString(APayload, 'webdavUrl', '');
  AData.WebDAVUsername := TOmniIPC.GetString(APayload, 'webdavUsername', '');
  if APayload.GetValue('webdavPassword') <> nil then
    AData.WebDAVPassword := TOmniIPC.GetString(APayload, 'webdavPassword', '');

  AData.OneDriveClientId := TOmniIPC.GetString(APayload, 'oneDriveClientId', '');
  AData.OneDriveRedirectUri := TOmniIPC.GetString(APayload, 'oneDriveRedirectUri', '');
  if APayload.GetValue('googleDriveClientSecret') <> nil then
    AData.GoogleDriveClientSecret := TOmniIPC.GetString(APayload, 'googleDriveClientSecret', '');
  AData.GoogleDriveRedirectUri := TOmniIPC.GetString(APayload, 'googleDriveRedirectUri', '');
  AData.BaiduPanAppKey := TOmniIPC.GetString(APayload, 'baiduPanAppKey', '');
  if APayload.GetValue('baiduPanSecretKey') <> nil then
    AData.BaiduPanSecretKey := TOmniIPC.GetString(APayload, 'baiduPanSecretKey', '');
  AData.BaiduPanRemotePath := TOmniIPC.GetString(APayload, 'baiduPanRemotePath', '');
end;

function ParseDevice(APayload: TJSONObject; out ADevice: TSTDevice): Boolean;
var
  AddressesValue: TJSONArray;
  Addresses: TArray<string>;
  I: Integer;
begin
  ADevice := nil;
  Result := Assigned(APayload);
  if not Result then
    Exit;

  ADevice := TSTDevice.Create;
  ADevice.DeviceID := TOmniIPC.GetString(APayload, 'deviceId', '');
  ADevice.Name := TOmniIPC.GetString(APayload, 'name', '');
  ADevice.Connected := APayload.GetValue<Boolean>('connected', False);
  ADevice.Paused := APayload.GetValue<Boolean>('paused', False);

  AddressesValue := APayload.GetValue<TJSONArray>('addresses');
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

function BuildTaskItemJson(ATask: TOmniTask): TJSONObject;
var
  DeviceIDs: TJSONArray;
  DeviceID: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', ATask.ID);
  Result.AddPair('taskType', TaskTypeToString(ATask.TaskType));
  Result.AddPair('name', ATask.Name);
  Result.AddPair('status', TaskStatusToString(ATask.Status));
  Result.AddPair('progress', TJSONNumber.Create(ATask.Progress));
  Result.AddPair('enabled', TJSONBool.Create(ATask.Enabled));
  Result.AddPair('autoResume', TJSONBool.Create(ATask.AutoResume));
  Result.AddPair('runtimePhase', RuntimePhaseToString(ATask.RuntimePhase));
  Result.AddPair('sourcePath', ATask.SourcePath);
  Result.AddPair('targetPath', ATask.TargetPath);
  Result.AddPair('currentFile', ATask.CurrentFile);
  Result.AddPair('lastSyncIso', DateToISO8601(ATask.LastSync, True));

  case ATask.TaskType of
    ottLocal:
      begin
        Result.AddPair('syncMode', TJSONNumber.Create(ATask.LocalTaskData.SyncMode));
        Result.AddPair('syncDirection', TJSONNumber.Create(ATask.LocalTaskData.SyncDirection));
        Result.AddPair('fileCategory', TJSONNumber.Create(ATask.LocalTaskData.FileCategory));
        Result.AddPair('filterRules', ATask.LocalTaskData.FilterRules);
        Result.AddPair('useDefaultExcludes',
          TJSONBool.Create(ATask.LocalTaskData.UseDefaultExcludes));
      end;
    ottRemote:
      begin
        Result.AddPair('folderId', ATask.RemoteTaskData.FolderID);
        Result.AddPair('folderLabel', ATask.RemoteTaskData.FolderLabel);
        Result.AddPair('localPath', ATask.RemoteTaskData.LocalPath);
        Result.AddPair('syncType', TJSONNumber.Create(ATask.RemoteTaskData.SyncType));
        Result.AddPair('versioningMode', TJSONNumber.Create(ATask.RemoteTaskData.VersioningMode));
        DeviceIDs := TJSONArray.Create;
        for DeviceID in ATask.RemoteTaskData.DeviceIDs do
          DeviceIDs.Add(DeviceID);
        Result.AddPair('deviceIds', DeviceIDs);
      end;
    ottCloud:
      begin
        Result.AddPair('storageType', CloudStorageTypeToString(ATask.CloudTaskData.StorageType));
        Result.AddPair('localPath', ATask.CloudTaskData.LocalPath);
        Result.AddPair('remoteBucketOrDrive', ATask.CloudTaskData.RemoteBucketOrDrive);
        Result.AddPair('remotePath', ATask.CloudTaskData.RemotePath);
        Result.AddPair('remoteFolderId', ATask.CloudTaskData.RemoteFolderId);
        Result.AddPair('direction', CloudDirectionToString(ATask.CloudTaskData.Direction));
        Result.AddPair('conflictStrategy',
          CloudConflictStrategyToString(ATask.CloudTaskData.ConflictStrategy));
        Result.AddPair('clientId', ATask.CloudTaskData.ClientId);
        Result.AddPair('hasAccessToken',
          TJSONBool.Create(ATask.CloudTaskData.AccessToken <> ''));
        Result.AddPair('hasRefreshToken',
          TJSONBool.Create(ATask.CloudTaskData.RefreshToken <> ''));
        Result.AddPair('tokenExpiresAtIso',
          DateToISO8601(ATask.CloudTaskData.TokenExpiresAt, True));
        Result.AddPair('domainId', ATask.CloudTaskData.DomainId);
        Result.AddPair('hasS3AccessKey',
          TJSONBool.Create(ATask.CloudTaskData.S3AccessKey <> ''));
        Result.AddPair('hasS3SecretKey',
          TJSONBool.Create(ATask.CloudTaskData.S3SecretKey <> ''));
        Result.AddPair('s3Endpoint', ATask.CloudTaskData.S3Endpoint);
        Result.AddPair('s3Region', ATask.CloudTaskData.S3Region);
        Result.AddPair('webdavUrl', ATask.CloudTaskData.WebDAVUrl);
        Result.AddPair('webdavUsername', ATask.CloudTaskData.WebDAVUsername);
        Result.AddPair('hasWebDAVPassword',
          TJSONBool.Create(ATask.CloudTaskData.WebDAVPassword <> ''));
        Result.AddPair('oneDriveClientId', ATask.CloudTaskData.OneDriveClientId);
        Result.AddPair('oneDriveRedirectUri', ATask.CloudTaskData.OneDriveRedirectUri);
        Result.AddPair('hasGoogleDriveClientSecret',
          TJSONBool.Create(ATask.CloudTaskData.GoogleDriveClientSecret <> ''));
        Result.AddPair('googleDriveRedirectUri', ATask.CloudTaskData.GoogleDriveRedirectUri);
        Result.AddPair('baiduPanAppKey', ATask.CloudTaskData.BaiduPanAppKey);
        Result.AddPair('hasBaiduPanSecretKey',
          TJSONBool.Create(ATask.CloudTaskData.BaiduPanSecretKey <> ''));
        Result.AddPair('baiduPanRemotePath', ATask.CloudTaskData.BaiduPanRemotePath);
      end;
  end;
end;

end.
