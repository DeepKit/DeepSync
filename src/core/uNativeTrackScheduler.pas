unit uNativeTrackScheduler;

{*******************************************************************************
  uNativeTrackScheduler - Persistent Pure-RTL LAN & WAN Background Sync Scheduler
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC.*, or Data.DB dependency.
  Protects LAN pairing secrets at rest with DPAPI (via DeepBase.Crypto.SecureBuffer)
  matching uWanIdentityVault.pas conventions — zero plaintext secret on disk.

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uNativeLanSyncTrack.pas:TDsNativeLanSyncSession 与 src/core/uWanSyncCoordinator.pas:TDsWanCoordinator。
  2. 不复用理由：两者仅提供单次会话执行，缺乏跨重启持久化任务表、DPAPI 凭据加密、后台定时调度与热文件延后自动重试机制；独立单元保持纯 RTL 且不膨胀协调器。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/core/uNativeTrackScheduler.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Sync.WanTypes,
  uNativeLanSyncTrack,
  uWanSyncCoordinator;

const
  DS_NATIVE_TASKS_FILENAME = 'native-track-tasks.json';
  DS_DEFAULT_TASK_INTERVAL_SEC = 60;
  DS_DEFAULT_HOT_RETRY_MS = 1000;

type
  TDsNativeSyncTaskDef = record
    TaskId: string;
    Name: string;
    Track: TDsRemoteEngineTrack;
    LocalFolder: string;
    PeerDeviceIdHex: string;
    LanHost: string;
    LanPort: Word;
    ProtectedSecretB64: string;
    Candidates: TArray<TDbWanCandidate>;
    IntervalSec: Integer;
    Enabled: Boolean;
    HostListenEnabled: Boolean;
    LastSyncIso: string;
    LastSummaryZh: string;
    LastCommittedCount: Integer;
    LastPulledCount: Integer;
    LastDeferredHotCount: Integer;
    LastConflictCount: Integer;
  end;

  TDsNativeTrackScheduler = class
  private
    type
      TTaskRuntime = record
        Def: TDsNativeSyncTaskDef;
        NextRunTick: UInt64;
        InFlight: Boolean;
      end;
  private
    FDataDir: string;
    FTasksPath: string;
    FGuard: TDsDualTrackFolderGuard;
    FOwnsGuard: Boolean;
    FWanCoord: TDsWanCoordinator;
    FOwnsWanCoord: Boolean;
    FLanSession: TDsNativeLanSyncSession;
    FOwnsLanSession: Boolean;
    FLock: TCriticalSection;
    FTasks: TList<TTaskRuntime>;
    FStopRequested: Integer;
    FWakeEvent: TEvent;
    FWorkerDone: TEvent;
    FWorkerThread: TThread;
    FHotRetryDelayMs: Cardinal;
    FWanCoolOffMs: Integer;
    procedure LoadTasks;
    procedure SaveTasksLocked;
    function FindTaskIndexLocked(const ATaskId: string): Integer;
    function CheckTaskOverlapLocked(const ADef: TDsNativeSyncTaskDef;
      out AErrorZh: string): Boolean;
    function ExecuteTaskByDef(const ADef: TDsNativeSyncTaskDef;
      out AMessageZh: string;
      out ACommitted, APulled, ADeferredHot, AConflicts: Integer;
      AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
    procedure WorkerLoop;
    function IsStopping: Boolean;
    class function CurrentUtcIso: string; static;
  public
    constructor Create(const ADataDir: string;
      AGuard: TDsDualTrackFolderGuard = nil;
      AWanCoordinator: TDsWanCoordinator = nil;
      ALanSession: TDsNativeLanSyncSession = nil);
    destructor Destroy; override;

    class function ProtectLanSecret(const APlainSecret: string): string; static;
    class function UnprotectLanSecret(const AProtectedB64: string): string; static;

    function AddOrUpdateTask(const ATask: TDsNativeSyncTaskDef;
      out AErrorZh: string; const APlainLanSecret: string = ''): Boolean;
    function RemoveTask(const ATaskId: string): Boolean;
    function SetTaskEnabled(const ATaskId: string; AEnabled: Boolean;
      out AErrorZh: string): Boolean;
    function SnapshotTasks: TArray<TDsNativeSyncTaskDef>;
    function GetTaskById(const ATaskId: string; out ATask: TDsNativeSyncTaskDef): Boolean;

    function RunTaskNow(const ATaskId: string; out AMessageZh: string;
      AUtcNowFileTime100ns: Int64 = 0;
      ACoolOffMs: Integer = -1): Boolean;

    procedure StartScheduler;
    procedure StopScheduler;

    property DataDir: string read FDataDir;
    property Guard: TDsDualTrackFolderGuard read FGuard;
    property WanCoordinator: TDsWanCoordinator read FWanCoord;
    property LanSession: TDsNativeLanSyncSession read FLanSession;
    property HotRetryDelayMs: Cardinal read FHotRetryDelayMs write FHotRetryDelayMs;
    property WanCoolOffMs: Integer read FWanCoolOffMs write FWanCoolOffMs;
  end;

implementation

uses
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.NetEncoding,
  System.Math,
  DeepBase.Sync.Types,
  DeepBase.Crypto.SecureBuffer,
  uWanBidirectionalSync;

function WriteFileAtomicRtl(const ATargetPath, AContent: string): Boolean;
var
  LDir, LTmp: string;
  LBytes: TBytes;
  LFS: TFileStream;
begin
  Result := False;
  LDir := TPath.GetDirectoryName(ATargetPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
  LTmp := ATargetPath + '.tmp.' + LowerCase(Copy(
    StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, 12));
  LBytes := TEncoding.UTF8.GetBytes(AContent);
  try
    LFS := TFileStream.Create(LTmp, fmCreate or fmShareExclusive);
    try
      if Length(LBytes) > 0 then
        LFS.WriteBuffer(LBytes[0], Length(LBytes));
    finally
      LFS.Free;
    end;
    if TFile.Exists(ATargetPath) then
      TFile.Delete(ATargetPath);
    TFile.Move(LTmp, ATargetPath);
    Result := True;
  except
    if TFile.Exists(LTmp) then
      try TFile.Delete(LTmp); except end;
    raise;
  end;
end;

function CanonicalFolderKey(const ADirPath: string): string;
begin
  Result := LowerCase(IncludeTrailingPathDelimiter(TPath.GetFullPath(Trim(ADirPath))));
end;

function FoldersOverlap(const APathA, APathB: string): Boolean;
var
  LA, LB: string;
begin
  LA := CanonicalFolderKey(APathA);
  LB := CanonicalFolderKey(APathB);
  Result := (LA = LB) or LA.StartsWith(LB) or LB.StartsWith(LA);
end;

{ TDsNativeTrackScheduler }

constructor TDsNativeTrackScheduler.Create(const ADataDir: string;
  AGuard: TDsDualTrackFolderGuard;
  AWanCoordinator: TDsWanCoordinator;
  ALanSession: TDsNativeLanSyncSession);
begin
  inherited Create;
  FDataDir := TPath.GetFullPath(Trim(ADataDir));
  if not TDirectory.Exists(FDataDir) then
    TDirectory.CreateDirectory(FDataDir);
  FTasksPath := TPath.Combine(FDataDir, DS_NATIVE_TASKS_FILENAME);
  if AGuard <> nil then
  begin
    FGuard := AGuard;
    FOwnsGuard := False;
  end
  else
  begin
    FGuard := TDsDualTrackFolderGuard.Create;
    FOwnsGuard := True;
  end;
  if AWanCoordinator <> nil then
  begin
    FWanCoord := AWanCoordinator;
    FOwnsWanCoord := False;
  end
  else
  begin
    FWanCoord := TDsWanCoordinator.Create(TPath.Combine(FDataDir, 'wan-vault'), FGuard);
    FOwnsWanCoord := True;
  end;
  if ALanSession <> nil then
  begin
    FLanSession := ALanSession;
    FOwnsLanSession := False;
  end
  else
  begin
    FLanSession := TDsNativeLanSyncSession.Create(FGuard);
    FOwnsLanSession := True;
  end;
  FLock := TCriticalSection.Create;
  FTasks := TList<TTaskRuntime>.Create;
  FWakeEvent := TEvent.Create(nil, False, False, '');
  FWorkerDone := TEvent.Create(nil, True, True, '');
  FStopRequested := 0;
  FHotRetryDelayMs := DS_DEFAULT_HOT_RETRY_MS;
  FWanCoolOffMs := DB_WAN_HOT_FILE_COOLOFF_MS;
  LoadTasks;
end;

destructor TDsNativeTrackScheduler.Destroy;
begin
  StopScheduler;
  FreeAndNil(FWorkerDone);
  FreeAndNil(FWakeEvent);
  FreeAndNil(FTasks);
  FreeAndNil(FLock);
  if FOwnsLanSession then FreeAndNil(FLanSession);
  if FOwnsWanCoord then FreeAndNil(FWanCoord);
  if FOwnsGuard then FreeAndNil(FGuard);
  inherited Destroy;
end;

class function TDsNativeTrackScheduler.CurrentUtcIso: string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
end;

class function TDsNativeTrackScheduler.ProtectLanSecret(const APlainSecret: string): string;
var
  LRaw, LCipher: TBytes;
  LSec: IDbSecretBuffer;
begin
  if APlainSecret = '' then
    Exit('');
  LRaw := TEncoding.UTF8.GetBytes(APlainSecret);
  try
    LSec := CreateSecretBufferCopy(@LRaw[0], Length(LRaw));
    try
      LCipher := DpapiProtectSecret(LSec);
      Result := StringReplace(TNetEncoding.Base64.EncodeBytesToString(LCipher), #13#10, '', [rfReplaceAll]);
    finally
      LSec.Zeroize;
    end;
  finally
    if Length(LRaw) > 0 then
      SecureZeroRawMemory(@LRaw[0], Length(LRaw));
  end;
end;

class function TDsNativeTrackScheduler.UnprotectLanSecret(const AProtectedB64: string): string;
var
  LCipher: TBytes;
  LSec: IDbSecretBuffer;
  LPlain: TBytes;
begin
  if Trim(AProtectedB64) = '' then
    Exit('');
  LCipher := TNetEncoding.Base64.DecodeStringToBytes(Trim(AProtectedB64));
  LSec := DpapiUnprotectIntoSecret(LCipher);
  try
    SetLength(LPlain, LSec.Size);
    if LSec.Size > 0 then
      Move(LSec.DataPtr^, LPlain[0], LSec.Size);
    try
      Result := TEncoding.UTF8.GetString(LPlain);
    finally
      if Length(LPlain) > 0 then
        SecureZeroRawMemory(@LPlain[0], Length(LPlain));
    end;
  finally
    LSec.Zeroize;
  end;
end;

function TDsNativeTrackScheduler.IsStopping: Boolean;
begin
  Result := TInterlocked.CompareExchange(FStopRequested, 0, 0) <> 0;
end;

function TDsNativeTrackScheduler.FindTaskIndexLocked(const ATaskId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FTasks.Count - 1 do
    if SameText(FTasks[I].Def.TaskId, ATaskId) then
      Exit(I);
  Result := -1;
end;

procedure TDsNativeTrackScheduler.LoadTasks;
var
  LRoot, LItem, LCandObj: TJSONObject;
  LArr, LCandsArr: TJSONArray;
  I, J: Integer;
  LRT: TTaskRuntime;
begin
  FLock.Acquire;
  try
    FTasks.Clear;
    if not TFile.Exists(FTasksPath) then
      Exit;
    try
      LRoot := TJSONObject.ParseJSONValue(TFile.ReadAllText(FTasksPath, TEncoding.UTF8)) as TJSONObject;
      if LRoot = nil then
        Exit;
      try
        if not LRoot.TryGetValue<TJSONArray>('tasks', LArr) then
          Exit;
        for I := 0 to LArr.Count - 1 do
        begin
          LItem := LArr.Items[I] as TJSONObject;
          if LItem = nil then Continue;
          LRT := Default(TTaskRuntime);
          LRT.Def.TaskId := LItem.GetValue<string>('taskId', '');
          LRT.Def.Name := LItem.GetValue<string>('name', '');
          LRT.Def.Track := TDsRemoteEngineTrack(LItem.GetValue<Integer>('track', 0));
          LRT.Def.LocalFolder := LItem.GetValue<string>('localFolder', '');
          LRT.Def.PeerDeviceIdHex := LItem.GetValue<string>('peerDeviceIdHex', '');
          LRT.Def.LanHost := LItem.GetValue<string>('lanHost', '');
          LRT.Def.LanPort := Word(EnsureRange(LItem.GetValue<Integer>('lanPort', 0), 0, 65535));
          LRT.Def.ProtectedSecretB64 := LItem.GetValue<string>('protectedSecretB64', '');
          LRT.Def.IntervalSec := Max(1, LItem.GetValue<Integer>('intervalSec', DS_DEFAULT_TASK_INTERVAL_SEC));
          LRT.Def.Enabled := LItem.GetValue<Boolean>('enabled', False);
          LRT.Def.HostListenEnabled := LItem.GetValue<Boolean>('hostListenEnabled', False);
          LRT.Def.LastSyncIso := LItem.GetValue<string>('lastSyncIso', '');
          LRT.Def.LastSummaryZh := LItem.GetValue<string>('lastSummaryZh', '');
          LRT.Def.LastCommittedCount := LItem.GetValue<Integer>('lastCommittedCount', 0);
          LRT.Def.LastPulledCount := LItem.GetValue<Integer>('lastPulledCount', 0);
          LRT.Def.LastDeferredHotCount := LItem.GetValue<Integer>('lastDeferredHotCount', 0);
          LRT.Def.LastConflictCount := LItem.GetValue<Integer>('lastConflictCount', 0);
          if LItem.TryGetValue<TJSONArray>('candidates', LCandsArr) then
          begin
            SetLength(LRT.Def.Candidates, LCandsArr.Count);
            for J := 0 to LCandsArr.Count - 1 do
            begin
              LCandObj := LCandsArr.Items[J] as TJSONObject;
              if LCandObj = nil then Continue;
              LRT.Def.Candidates[J].Host := LCandObj.GetValue<string>('host', '');
              LRT.Def.Candidates[J].Port := Word(EnsureRange(LCandObj.GetValue<Integer>('port', 0), 0, 65535));
              LRT.Def.Candidates[J].IsIPv6 := LCandObj.GetValue<Boolean>('isIPv6', False);
              LRT.Def.Candidates[J].IsPrivateOrVpn := LCandObj.GetValue<Boolean>('isPrivate', False);
              LRT.Def.Candidates[J].Priority := LCandObj.GetValue<Integer>('priority', 50);
            end;
          end;
          if LRT.Def.TaskId <> '' then
            FTasks.Add(LRT);
        end;
      finally
        LRoot.Free;
      end;
    except
      FTasks.Clear;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TDsNativeTrackScheduler.SaveTasksLocked;
var
  LRoot, LItem, LCandObj: TJSONObject;
  LArr, LCandsArr: TJSONArray;
  I, J: Integer;
  LD: TDsNativeSyncTaskDef;
begin
  LRoot := TJSONObject.Create;
  LArr := TJSONArray.Create;
  try
    LRoot.AddPair('v', TJSONNumber.Create(1));
    for I := 0 to FTasks.Count - 1 do
    begin
      LD := FTasks[I].Def;
      LItem := TJSONObject.Create;
      LItem.AddPair('taskId', LD.TaskId);
      LItem.AddPair('name', LD.Name);
      LItem.AddPair('track', TJSONNumber.Create(Ord(LD.Track)));
      LItem.AddPair('localFolder', LD.LocalFolder);
      LItem.AddPair('peerDeviceIdHex', LD.PeerDeviceIdHex);
      LItem.AddPair('lanHost', LD.LanHost);
      LItem.AddPair('lanPort', TJSONNumber.Create(LD.LanPort));
      LItem.AddPair('protectedSecretB64', LD.ProtectedSecretB64);
      LItem.AddPair('intervalSec', TJSONNumber.Create(LD.IntervalSec));
      LItem.AddPair('enabled', TJSONBool.Create(LD.Enabled));
      LItem.AddPair('hostListenEnabled', TJSONBool.Create(LD.HostListenEnabled));
      LItem.AddPair('lastSyncIso', LD.LastSyncIso);
      LItem.AddPair('lastSummaryZh', LD.LastSummaryZh);
      LItem.AddPair('lastCommittedCount', TJSONNumber.Create(LD.LastCommittedCount));
      LItem.AddPair('lastPulledCount', TJSONNumber.Create(LD.LastPulledCount));
      LItem.AddPair('lastDeferredHotCount', TJSONNumber.Create(LD.LastDeferredHotCount));
      LItem.AddPair('lastConflictCount', TJSONNumber.Create(LD.LastConflictCount));
      LCandsArr := TJSONArray.Create;
      for J := 0 to High(LD.Candidates) do
      begin
        LCandObj := TJSONObject.Create;
        LCandObj.AddPair('host', LD.Candidates[J].Host);
        LCandObj.AddPair('port', TJSONNumber.Create(LD.Candidates[J].Port));
        LCandObj.AddPair('isIPv6', TJSONBool.Create(LD.Candidates[J].IsIPv6));
        LCandObj.AddPair('isPrivate', TJSONBool.Create(LD.Candidates[J].IsPrivateOrVpn));
        LCandObj.AddPair('priority', TJSONNumber.Create(LD.Candidates[J].Priority));
        LCandsArr.AddElement(LCandObj);
      end;
      LItem.AddPair('candidates', LCandsArr);
      LArr.AddElement(LItem);
    end;
    LRoot.AddPair('tasks', LArr);
    LArr := nil;
    WriteFileAtomicRtl(FTasksPath, LRoot.ToJSON);
  finally
    LArr.Free;
    LRoot.Free;
  end;
end;

function TDsNativeTrackScheduler.CheckTaskOverlapLocked(
  const ADef: TDsNativeSyncTaskDef; out AErrorZh: string): Boolean;
var
  LCheck: TDsTrackCheckResult;
  I: Integer;
begin
  AErrorZh := '';
  if Trim(ADef.LocalFolder) = '' then
  begin
    AErrorZh := '同步目录不能为空。';
    Exit(False);
  end;
  LCheck := FGuard.InspectDirectory(ADef.LocalFolder, ADef.Track);
  if not LCheck.Allowed then
  begin
    AErrorZh := LCheck.MessageZh;
    Exit(False);
  end;
  for I := 0 to FTasks.Count - 1 do
  begin
    if SameText(FTasks[I].Def.TaskId, ADef.TaskId) then
      Continue;
    if FTasks[I].Def.Track = ADef.Track then
      Continue;
    if FoldersOverlap(FTasks[I].Def.LocalFolder, ADef.LocalFolder) then
    begin
      AErrorZh := '该目录或其父/子目录已被另一轨道的任务占用，禁止双轨重叠写入。';
      Exit(False);
    end;
  end;
  Result := True;
end;

function TDsNativeTrackScheduler.AddOrUpdateTask(const ATask: TDsNativeSyncTaskDef;
  out AErrorZh: string; const APlainLanSecret: string): Boolean;
var
  LRT: TTaskRuntime;
  LIdx: Integer;
begin
  Result := False;
  AErrorZh := '';
  LRT := Default(TTaskRuntime);
  LRT.Def := ATask;
  if Trim(LRT.Def.TaskId) = '' then
    LRT.Def.TaskId := LowerCase(Copy(
      StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, 16));
  if LRT.Def.IntervalSec <= 0 then
    LRT.Def.IntervalSec := DS_DEFAULT_TASK_INTERVAL_SEC;
  if APlainLanSecret <> '' then
    LRT.Def.ProtectedSecretB64 := ProtectLanSecret(APlainLanSecret);

  FLock.Acquire;
  try
    if not CheckTaskOverlapLocked(LRT.Def, AErrorZh) then
      Exit(False);
    LIdx := FindTaskIndexLocked(LRT.Def.TaskId);
    LRT.NextRunTick := 0;
    LRT.InFlight := False;
    if LIdx >= 0 then
    begin
      if (LRT.Def.ProtectedSecretB64 = '') and (APlainLanSecret = '') then
        LRT.Def.ProtectedSecretB64 := FTasks[LIdx].Def.ProtectedSecretB64;
      LRT.InFlight := FTasks[LIdx].InFlight;
      FTasks[LIdx] := LRT;
    end
    else
      FTasks.Add(LRT);
    SaveTasksLocked;
    Result := True;
  finally
    FLock.Release;
  end;
  if Result then
    FWakeEvent.SetEvent;
end;

function TDsNativeTrackScheduler.RemoveTask(const ATaskId: string): Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  FLock.Acquire;
  try
    LIdx := FindTaskIndexLocked(ATaskId);
    if LIdx >= 0 then
    begin
      FTasks.Delete(LIdx);
      SaveTasksLocked;
      Result := True;
    end;
  finally
    FLock.Release;
  end;
end;

function TDsNativeTrackScheduler.SetTaskEnabled(const ATaskId: string;
  AEnabled: Boolean; out AErrorZh: string): Boolean;
var
  LIdx: Integer;
  LRT: TTaskRuntime;
begin
  Result := False;
  AErrorZh := '';
  FLock.Acquire;
  try
    LIdx := FindTaskIndexLocked(ATaskId);
    if LIdx < 0 then
    begin
      AErrorZh := '未找到指定同步任务。';
      Exit(False);
    end;
    LRT := FTasks[LIdx];
    if AEnabled and (not CheckTaskOverlapLocked(LRT.Def, AErrorZh)) then
      Exit(False);
    LRT.Def.Enabled := AEnabled;
    if AEnabled then
      LRT.NextRunTick := 0;
    FTasks[LIdx] := LRT;
    SaveTasksLocked;
    Result := True;
  finally
    FLock.Release;
  end;
  if Result and AEnabled then
    FWakeEvent.SetEvent;
end;

function TDsNativeTrackScheduler.SnapshotTasks: TArray<TDsNativeSyncTaskDef>;
var
  I: Integer;
begin
  FLock.Acquire;
  try
    SetLength(Result, FTasks.Count);
    for I := 0 to FTasks.Count - 1 do
      Result[I] := FTasks[I].Def;
  finally
    FLock.Release;
  end;
end;

function TDsNativeTrackScheduler.GetTaskById(const ATaskId: string;
  out ATask: TDsNativeSyncTaskDef): Boolean;
var
  LIdx: Integer;
begin
  ATask := Default(TDsNativeSyncTaskDef);
  FLock.Acquire;
  try
    LIdx := FindTaskIndexLocked(ATaskId);
    Result := LIdx >= 0;
    if Result then
      ATask := FTasks[LIdx].Def;
  finally
    FLock.Release;
  end;
end;

function TDsNativeTrackScheduler.ExecuteTaskByDef(
  const ADef: TDsNativeSyncTaskDef; out AMessageZh: string;
  out ACommitted, APulled, ADeferredHot, AConflicts: Integer;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
var
  LTicket: TDsNativePairingTicket;
  LStats: TDbSyncStats;
  LReport: TDsWanBidirSyncReport;
  LEffCoolOff: Integer;
begin
  Result := False;
  AMessageZh := '';
  ACommitted := 0;
  APulled := 0;
  ADeferredHot := 0;
  AConflicts := 0;
  if ACoolOffMs < 0 then
    LEffCoolOff := FWanCoolOffMs
  else
    LEffCoolOff := ACoolOffMs;

  case ADef.Track of
    retNativeLanDirect:
      begin
        LTicket := Default(TDsNativePairingTicket);
        LTicket.Host := ADef.LanHost;
        LTicket.Port := ADef.LanPort;
        LTicket.Mode := smTwoWayControlled;
        try
          LTicket.PairingSecret := UnprotectLanSecret(ADef.ProtectedSecretB64);
          Result := FLanSession.SyncOnceWithPeer(ADef.LocalFolder, LTicket, LStats, AMessageZh);
        finally
          LTicket.PairingSecret := '';
        end;
        ACommitted := LStats.FilesUploaded;
        APulled := LStats.FilesDownloaded;
        AConflicts := LStats.ConflictsCreated;
      end;

    retNativeWanDirect:
      begin
        Result := FWanCoord.SyncFolderBidirectionalWithPinnedPeer(
          ADef.LocalFolder, ADef.PeerDeviceIdHex, ADef.Candidates,
          LReport, AMessageZh, AUtcNowFileTime100ns, LEffCoolOff);
        ACommitted := LReport.FilesPushed;
        APulled := LReport.FilesPulled;
        ADeferredHot := LReport.FilesDeferredHot;
        AConflicts := Length(LReport.ConflictedRelPaths);
      end;
  else
    AMessageZh := '伴生同步引擎任务由后台代理托管，不在此调度器内执行。';
  end;
end;

function TDsNativeTrackScheduler.RunTaskNow(const ATaskId: string;
  out AMessageZh: string; AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
var
  LIdx: Integer;
  LDef: TDsNativeSyncTaskDef;
  LRT: TTaskRuntime;
  LCommitted, LPulled, LDeferredHot, LConflicts: Integer;
  LDelayMs: UInt64;
begin
  Result := False;
  AMessageZh := '';
  FLock.Acquire;
  try
    LIdx := FindTaskIndexLocked(ATaskId);
    if LIdx < 0 then
    begin
      AMessageZh := '未找到指定同步任务。';
      Exit(False);
    end;
    LRT := FTasks[LIdx];
    if LRT.InFlight then
    begin
      AMessageZh := '任务正在执行中。';
      Exit(False);
    end;
    LRT.InFlight := True;
    FTasks[LIdx] := LRT;
    LDef := LRT.Def;
  finally
    FLock.Release;
  end;

  LCommitted := 0;
  LPulled := 0;
  LDeferredHot := 0;
  LConflicts := 0;
  try
    Result := ExecuteTaskByDef(LDef, AMessageZh,
      LCommitted, LPulled, LDeferredHot, LConflicts, AUtcNowFileTime100ns, ACoolOffMs);
  except
    on E: Exception do
    begin
      Result := False;
      AMessageZh := E.Message;
    end;
  end;

  FLock.Acquire;
  try
    LIdx := FindTaskIndexLocked(ATaskId);
    if LIdx >= 0 then
    begin
      LRT := FTasks[LIdx];
      LRT.InFlight := False;
      LRT.Def.LastSyncIso := CurrentUtcIso;
      LRT.Def.LastSummaryZh := AMessageZh;
      LRT.Def.LastCommittedCount := LCommitted;
      LRT.Def.LastPulledCount := LPulled;
      LRT.Def.LastDeferredHotCount := LDeferredHot;
      LRT.Def.LastConflictCount := LConflicts;
      if LDeferredHot > 0 then
        LDelayMs := Min(UInt64(Max(1, LRT.Def.IntervalSec)) * 1000, UInt64(FHotRetryDelayMs))
      else
        LDelayMs := UInt64(Max(1, LRT.Def.IntervalSec)) * 1000;
      LRT.NextRunTick := TThread.GetTickCount64 + LDelayMs;
      FTasks[LIdx] := LRT;
      SaveTasksLocked;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TDsNativeTrackScheduler.WorkerLoop;
var
  LNowTick: UInt64;
  LNextTaskId, LMsg: string;
  I: Integer;
begin
  try
    while not IsStopping do
    begin
      LNextTaskId := '';
      LNowTick := TThread.GetTickCount64;
      FLock.Acquire;
      try
        for I := 0 to FTasks.Count - 1 do
          if FTasks[I].Def.Enabled and (not FTasks[I].InFlight) and
             (FTasks[I].NextRunTick <= LNowTick) then
          begin
            LNextTaskId := FTasks[I].Def.TaskId;
            Break;
          end;
      finally
        FLock.Release;
      end;

      if LNextTaskId <> '' then
      begin
        if not IsStopping then
          RunTaskNow(LNextTaskId, LMsg);
        Continue;
      end;

      FWakeEvent.WaitFor(150);
    end;
  finally
    FWorkerDone.SetEvent;
  end;
end;

procedure TDsNativeTrackScheduler.StartScheduler;
begin
  if FWorkerThread <> nil then
    Exit;
  TInterlocked.Exchange(FStopRequested, 0);
  FWorkerDone.ResetEvent;
  FWakeEvent.ResetEvent;
  FWorkerThread := TThread.CreateAnonymousThread(WorkerLoop);
  FWorkerThread.FreeOnTerminate := False;
  FWorkerThread.Start;
end;

procedure TDsNativeTrackScheduler.StopScheduler;
var
  LThread: TThread;
begin
  TInterlocked.Exchange(FStopRequested, 1);
  if Assigned(FWakeEvent) then
    FWakeEvent.SetEvent;
  LThread := FWorkerThread;
  if LThread = nil then
    Exit;
  if Assigned(FWorkerDone) then
    FWorkerDone.WaitFor(INFINITE);
  LThread.WaitFor;
  FreeAndNil(FWorkerThread);
end;

end.
