unit uNativeLanSyncTrack;

{*******************************************************************************
  uNativeLanSyncTrack - DeepSync 双轨自研局域网加密直连轨道与目录互斥守卫

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uSyncEnginePackBootstrap.pas:TSyncEnginePackBootstrap 与 src/core/uTaskManager.pas:StartRemoteTask。
  2. 不复用理由：uSyncEnginePackBootstrap 仅负责外部伴生 syncthing.exe 二进制摘要校验与安全解包，uTaskManager.pas（6063 行）属 DEBT_LOCKED 超标文件严禁堆新功能；双轨互斥目录锁、自研局域网配对票据解析与 DeepBase.Sync.* 原生加密直连会话生命周期独立，故拆为独立纯 RTL 核心单元。
  3. 落位：新路径是 DeepSync\AGENTS.md Layout 清单中的 src（src/core/uNativeLanSyncTrack.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Generics.Collections,
  System.SyncObjs,
  System.NetEncoding,
  DeepBase.Sync.Types,
  DeepBase.Sync.StateStore,
  DeepBase.Sync.Engine,
  DeepBase.Sync.LanTransport,
  uSyncConflictDualKeep;

const
  DS_LAN_TICKET_PREFIX = 'DSLAN1:';
  DS_MIN_PAIRING_SECRET_LEN = 8;

type
  TDsRemoteEngineTrack = (
    retNativeLanDirect,
    retSyncthingCompanion,
    retNativeWanDirect
  );

  TDsTrackCheckResult = record
    Allowed: Boolean;
    BlockingTrack: TDsRemoteEngineTrack;
    ReasonCode: string;
    MessageZh: string;
  end;

  TDsNativePairingTicket = record
    Host: string;
    Port: Word;
    PairingSecret: string;
    Mode: TDbSyncMode;
    function EncodeTicket: string;
    class function TryDecodeTicket(const ARaw: string;
      out ATicket: TDsNativePairingTicket; out AErrorZh: string): Boolean; static;
  end;

  TDsDualTrackFolderGuard = class
  private
    FLock: TCriticalSection;
    FActiveTracks: TDictionary<string, TDsRemoteEngineTrack>;
    class function CanonicalDir(const ADirPath: string): string; static;
    function CheckOverlapLocked(const ACanonical: string;
      ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult;
  public
    constructor Create;
    destructor Destroy; override;
    class function InspectOnDiskMarkers(const ADirPath: string;
      ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult; static;
    function InspectDirectory(const ADirPath: string;
      ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult;
    function TryAcquireTrack(const ADirPath: string; ATrack: TDsRemoteEngineTrack;
      out ACheck: TDsTrackCheckResult): Boolean;
    procedure ReleaseTrack(const ADirPath: string; ATrack: TDsRemoteEngineTrack);
    function SnapshotBindings: TArray<TPair<string, TDsRemoteEngineTrack>>;
  end;

  TDsNativeLanSyncSession = class
  private
    FGuard: TDsDualTrackFolderGuard;
    FOwnsGuard: Boolean;
    FServer: TDbSyncLanServer;
    FHostActive: Boolean;
    FBindHost: string;
    FHostPort: Word;
    FHostRootDir: string;
    FLock: TCriticalSection;
  public
    constructor Create(AGuard: TDsDualTrackFolderGuard = nil);
    destructor Destroy; override;
    function StartHost(const ABindHost: string; APort: Word;
      const APairingSecret, ALocalRootDir: string;
      out AActualPort: Word; out AErrorZh: string): Boolean;
    procedure StopHost;
    function SyncOnceWithPeer(const ALocalRootDir: string;
      const ATicket: TDsNativePairingTicket;
      out AStats: TDbSyncStats; out AMessageZh: string): Boolean;
    function ExportSanitizedBindingsJson: string;
    property Guard: TDsDualTrackFolderGuard read FGuard;
    property HostActive: Boolean read FHostActive;
    property HostPort: Word read FHostPort;
  end;

function RemoteTrackName(ATrack: TDsRemoteEngineTrack): string;

implementation

function RemoteTrackName(ATrack: TDsRemoteEngineTrack): string;
begin
  case ATrack of
    retNativeLanDirect: Result := 'native_lan_direct';
    retSyncthingCompanion: Result := 'syncthing_companion';
    retNativeWanDirect: Result := 'native_wan_direct';
  else
    Result := 'unknown';
  end;
end;

function ValidateTicketFields(const ATicket: TDsNativePairingTicket;
  out AErrorZh: string): Boolean;
begin
  AErrorZh := '';
  if not IsAllowedPrivateSyncHost(ATicket.Host) then
  begin
    AErrorZh := '仅允许局域网/本机/虚拟专网私有地址，已拒绝公网或无效地址。';
    Exit(False);
  end;
  if ATicket.Port = 0 then
  begin
    AErrorZh := '端口无效，须在 1 到 65535 之间。';
    Exit(False);
  end;
  if Length(Trim(ATicket.PairingSecret)) < DS_MIN_PAIRING_SECRET_LEN then
  begin
    AErrorZh := Format('配对密钥过短，至少需要 %d 个字符。', [DS_MIN_PAIRING_SECRET_LEN]);
    Exit(False);
  end;
  Result := True;
end;

function ParsePortStrict(const APortText: string; out APort: Word): Boolean;
var
  LP: Integer;
begin
  APort := 0;
  if Trim(APortText) = '' then Exit(False);
  if (not TryStrToInt(Trim(APortText), LP)) or (LP < 1) or (LP > 65535) then
    Exit(False);
  APort := Word(LP);
  Result := True;
end;

{ TDsNativePairingTicket }

function TDsNativePairingTicket.EncodeTicket: string;
var
  LObj: TJSONObject;
  LB64: string;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('v', TJSONNumber.Create(1));
    LObj.AddPair('host', Trim(Host));
    LObj.AddPair('port', TJSONNumber.Create(Port));
    LObj.AddPair('secret', PairingSecret);
    LObj.AddPair('mode', TJSONNumber.Create(Ord(Mode)));
    LB64 := TNetEncoding.Base64.EncodeBytesToString(
      TEncoding.UTF8.GetBytes(LObj.ToJSON));
    LB64 := StringReplace(LB64, #13, '', [rfReplaceAll]);
    LB64 := StringReplace(LB64, #10, '', [rfReplaceAll]);
    Result := DS_LAN_TICKET_PREFIX + LB64;
  finally
    LObj.Free;
  end;
end;

class function TDsNativePairingTicket.TryDecodeTicket(const ARaw: string;
  out ATicket: TDsNativePairingTicket; out AErrorZh: string): Boolean;
var
  LWork, LPayload, LHostPort, LHostPart, LPortPart: string;
  LBytes: TBytes;
  LJson: TJSONObject;
  LHashIdx, LColonIdx, LCloseBracketIdx, LModeOrd, LVer: Integer;
  LPortVal: Integer;
begin
  Result := False;
  ATicket := Default(TDsNativePairingTicket);
  ATicket.Mode := smTwoWayControlled;
  AErrorZh := '';
  LWork := Trim(ARaw);
  if LWork = '' then
  begin
    AErrorZh := '配对票据不能为空。';
    Exit;
  end;

  if SameText(Copy(LWork, 1, Length(DS_LAN_TICKET_PREFIX)), DS_LAN_TICKET_PREFIX) then
  begin
    LPayload := Copy(LWork, Length(DS_LAN_TICKET_PREFIX) + 1, MaxInt);
    if LPayload = '' then
    begin
      AErrorZh := '配对票据内容为空。';
      Exit;
    end;
    try
      LBytes := TNetEncoding.Base64.DecodeStringToBytes(LPayload);
      LJson := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LBytes)) as TJSONObject;
    except
      LJson := nil;
    end;
    if LJson = nil then
    begin
      AErrorZh := '无法解析 DSLAN1 配对票据格式。';
      Exit;
    end;
    try
      LVer := LJson.GetValue<Integer>('v', 0);
      if LVer <> 1 then
      begin
        AErrorZh := '不支持的配对票据版本。';
        Exit;
      end;
      ATicket.Host := Trim(LJson.GetValue<string>('host', ''));
      LPortVal := LJson.GetValue<Integer>('port', 0);
      if (LPortVal < 1) or (LPortVal > 65535) then
      begin
        AErrorZh := '端口无效，须在 1 到 65535 之间。';
        Exit;
      end;
      ATicket.Port := Word(LPortVal);
      ATicket.PairingSecret := LJson.GetValue<string>('secret', '');
      LModeOrd := LJson.GetValue<Integer>('mode', Ord(smTwoWayControlled));
      if (LModeOrd < Ord(Low(TDbSyncMode))) or (LModeOrd > Ord(High(TDbSyncMode))) then
        ATicket.Mode := smTwoWayControlled
      else
        ATicket.Mode := TDbSyncMode(LModeOrd);
    finally
      LJson.Free;
    end;
    Result := ValidateTicketFields(ATicket, AErrorZh);
    Exit;
  end;

  LHashIdx := Pos('#', LWork);
  if LHashIdx <= 1 then
  begin
    AErrorZh := '配对码格式应为 DSLAN1:... 或 地址:端口#配对密钥。';
    Exit;
  end;
  LHostPort := Trim(Copy(LWork, 1, LHashIdx - 1));
  ATicket.PairingSecret := Copy(LWork, LHashIdx + 1, MaxInt);
  if LHostPort.StartsWith('[') then
  begin
    LCloseBracketIdx := Pos(']', LHostPort);
    if (LCloseBracketIdx <= 2) or (Copy(LHostPort, LCloseBracketIdx + 1, 1) <> ':') then
    begin
      AErrorZh := 'IPv6 地址格式应为 [地址]:端口#配对密钥。';
      Exit;
    end;
    LHostPart := Copy(LHostPort, 2, LCloseBracketIdx - 2);
    LPortPart := Copy(LHostPort, LCloseBracketIdx + 2, MaxInt);
  end
  else
  begin
    LColonIdx := LHostPort.LastIndexOf(':');
    if LColonIdx <= 0 then
    begin
      AErrorZh := '缺少端口号，格式应为 地址:端口#配对密钥。';
      Exit;
    end;
    LHostPart := Copy(LHostPort, 1, LColonIdx);
    LPortPart := Copy(LHostPort, LColonIdx + 2, MaxInt);
  end;
  if not ParsePortStrict(LPortPart, ATicket.Port) then
  begin
    AErrorZh := '端口无效，须在 1 到 65535 之间。';
    Exit;
  end;
  ATicket.Host := Trim(LHostPart);
  Result := ValidateTicketFields(ATicket, AErrorZh);
end;

{ TDsDualTrackFolderGuard }

constructor TDsDualTrackFolderGuard.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FActiveTracks := TDictionary<string, TDsRemoteEngineTrack>.Create;
end;

destructor TDsDualTrackFolderGuard.Destroy;
begin
  FreeAndNil(FActiveTracks);
  FreeAndNil(FLock);
  inherited Destroy;
end;

class function TDsDualTrackFolderGuard.CanonicalDir(const ADirPath: string): string;
var
  LFull: string;
begin
  LFull := TPath.GetFullPath(Trim(ADirPath));
  Result := LowerCase(IncludeTrailingPathDelimiter(LFull));
end;

class function TDsDualTrackFolderGuard.InspectOnDiskMarkers(
  const ADirPath: string; ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult;
var
  LDir: string;
begin
  Result := Default(TDsTrackCheckResult);
  LDir := Trim(ADirPath);
  if LDir = '' then
  begin
    Result.Allowed := False;
    Result.ReasonCode := 'empty_directory';
    Result.MessageZh := '同步目录不能为空。';
    Exit;
  end;
  Result.Allowed := True;
  if not TDirectory.Exists(LDir) then
    Exit;

  if ADesiredTrack in [retNativeLanDirect, retNativeWanDirect] then
  begin
    if TDirectory.Exists(TPath.Combine(LDir, '.stfolder')) or
       TDirectory.Exists(TPath.Combine(LDir, '.stversions')) then
    begin
      Result.Allowed := False;
      Result.BlockingTrack := retSyncthingCompanion;
      Result.ReasonCode := 'syncthing_marker_present';
      Result.MessageZh := '该目录存在伴生同步引擎标记（.stfolder / .stversions），已阻止双引擎同时写入。';
    end;
  end
  else
  begin
    if TFile.Exists(TPath.Combine(LDir, DB_SYNC_STATE_FILENAME)) or
       TDirectory.Exists(TPath.Combine(LDir, DB_SYNC_CHUNK_DIRNAME)) or
       TFile.Exists(TPath.Combine(LDir, '.dbsync.head.v3.json')) then
    begin
      Result.Allowed := False;
      Result.BlockingTrack := retNativeLanDirect;
      Result.ReasonCode := 'native_marker_present';
      Result.MessageZh := '该目录存在自研直连同步状态标记，已阻止伴生同步引擎同时写入。';
    end;
  end;
end;

function TDsDualTrackFolderGuard.CheckOverlapLocked(const ACanonical: string;
  ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult;
var
  LPair: TPair<string, TDsRemoteEngineTrack>;
begin
  Result := Default(TDsTrackCheckResult);
  Result.Allowed := True;
  for LPair in FActiveTracks do
  begin
    if LPair.Value = ADesiredTrack then
      Continue;
    if (ACanonical = LPair.Key) or
       ACanonical.StartsWith(LPair.Key) or
       LPair.Key.StartsWith(ACanonical) then
    begin
      Result.Allowed := False;
      Result.BlockingTrack := LPair.Value;
      Result.ReasonCode := 'dual_track_overlap';
      Result.MessageZh := '该目录或其父/子目录正由另一套同步引擎使用，禁止双轨重叠写入。';
      Exit;
    end;
  end;
end;

function TDsDualTrackFolderGuard.InspectDirectory(const ADirPath: string;
  ADesiredTrack: TDsRemoteEngineTrack): TDsTrackCheckResult;
var
  LCanon: string;
begin
  Result := InspectOnDiskMarkers(ADirPath, ADesiredTrack);
  if not Result.Allowed then
    Exit;
  LCanon := CanonicalDir(ADirPath);
  FLock.Enter;
  try
    Result := CheckOverlapLocked(LCanon, ADesiredTrack);
  finally
    FLock.Leave;
  end;
end;

function TDsDualTrackFolderGuard.TryAcquireTrack(const ADirPath: string;
  ATrack: TDsRemoteEngineTrack; out ACheck: TDsTrackCheckResult): Boolean;
var
  LCanon: string;
begin
  ACheck := InspectOnDiskMarkers(ADirPath, ATrack);
  if not ACheck.Allowed then
    Exit(False);
  LCanon := CanonicalDir(ADirPath);
  FLock.Enter;
  try
    ACheck := CheckOverlapLocked(LCanon, ATrack);
    if not ACheck.Allowed then
      Exit(False);
    FActiveTracks.AddOrSetValue(LCanon, ATrack);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TDsDualTrackFolderGuard.ReleaseTrack(const ADirPath: string;
  ATrack: TDsRemoteEngineTrack);
var
  LCanon: string;
  LExisting: TDsRemoteEngineTrack;
begin
  if Trim(ADirPath) = '' then Exit;
  LCanon := CanonicalDir(ADirPath);
  FLock.Enter;
  try
    if FActiveTracks.TryGetValue(LCanon, LExisting) and (LExisting = ATrack) then
      FActiveTracks.Remove(LCanon);
  finally
    FLock.Leave;
  end;
end;

function TDsDualTrackFolderGuard.SnapshotBindings: TArray<TPair<string, TDsRemoteEngineTrack>>;
begin
  FLock.Enter;
  try
    Result := FActiveTracks.ToArray;
  finally
    FLock.Leave;
  end;
end;

{ TDsNativeLanSyncSession }

constructor TDsNativeLanSyncSession.Create(AGuard: TDsDualTrackFolderGuard);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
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
end;

destructor TDsNativeLanSyncSession.Destroy;
begin
  StopHost;
  if FOwnsGuard then
    FreeAndNil(FGuard);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TDsNativeLanSyncSession.StartHost(const ABindHost: string; APort: Word;
  const APairingSecret, ALocalRootDir: string;
  out AActualPort: Word; out AErrorZh: string): Boolean;
var
  LCheck: TDsTrackCheckResult;
  LServer: TDbSyncLanServer;
  LRootFull: string;
begin
  Result := False;
  AActualPort := 0;
  AErrorZh := '';
  if not IsAllowedPrivateSyncHost(ABindHost) then
  begin
    AErrorZh := '监听地址必须是局域网/本机/虚拟专网私有地址。';
    Exit;
  end;
  if Length(Trim(APairingSecret)) < DS_MIN_PAIRING_SECRET_LEN then
  begin
    AErrorZh := Format('配对密钥过短，至少需要 %d 个字符。', [DS_MIN_PAIRING_SECRET_LEN]);
    Exit;
  end;
  if (Trim(ALocalRootDir) = '') or (not TDirectory.Exists(ALocalRootDir)) then
  begin
    AErrorZh := '托管目录不存在。';
    Exit;
  end;
  LRootFull := IncludeTrailingPathDelimiter(TPath.GetFullPath(Trim(ALocalRootDir)));
  try
    EnsureNoReparsePointUnderRoot(LRootFull, LRootFull);
  except
    on E: Exception do
    begin
      AErrorZh := '托管目录安全校验未通过：' + E.Message;
      Exit;
    end;
  end;

  StopHost;
  if not FGuard.TryAcquireTrack(LRootFull, retNativeLanDirect, LCheck) then
  begin
    AErrorZh := LCheck.MessageZh;
    Exit;
  end;

  LServer := nil;
  try
    LServer := TDbSyncLanServer.Create(Trim(ABindHost), APort, APairingSecret, LRootFull);
    LServer.Start;
    FLock.Enter;
    try
      FServer := LServer;
      FHostActive := True;
      FBindHost := Trim(ABindHost);
      FHostPort := LServer.Port;
      FHostRootDir := LRootFull;
      AActualPort := FHostPort;
    finally
      FLock.Leave;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      if LServer <> nil then
      begin
        try LServer.Stop; except end;
        LServer.Free;
      end;
      FGuard.ReleaseTrack(LRootFull, retNativeLanDirect);
      AErrorZh := '启动自研直连监听失败：' + E.Message;
    end;
  end;
end;

procedure TDsNativeLanSyncSession.StopHost;
var
  LServer: TDbSyncLanServer;
  LRoot: string;
begin
  FLock.Enter;
  try
    LServer := FServer;
    LRoot := FHostRootDir;
    FServer := nil;
    FHostActive := False;
    FBindHost := '';
    FHostPort := 0;
    FHostRootDir := '';
  finally
    FLock.Leave;
  end;
  if LServer <> nil then
  begin
    try LServer.Stop; except end;
    LServer.Free;
  end;
  if LRoot <> '' then
    FGuard.ReleaseTrack(LRoot, retNativeLanDirect);
end;

function TDsNativeLanSyncSession.SyncOnceWithPeer(const ALocalRootDir: string;
  const ATicket: TDsNativePairingTicket;
  out AStats: TDbSyncStats; out AMessageZh: string): Boolean;
var
  LRootFull: string;
  LCheck: TDsTrackCheckResult;
  LAlreadyHosted: Boolean;
  LClient: TDbSyncLanClient;
  LTransport: IDbSyncTransport;
  LEngine: TDbSyncEngine;
begin
  Result := False;
  AStats.Reset;
  AMessageZh := '';
  if not ValidateTicketFields(ATicket, AMessageZh) then
    Exit;
  if (Trim(ALocalRootDir) = '') or (not TDirectory.Exists(ALocalRootDir)) then
  begin
    AMessageZh := '本地同步目录不存在。';
    Exit;
  end;
  LRootFull := IncludeTrailingPathDelimiter(TPath.GetFullPath(Trim(ALocalRootDir)));
  try
    EnsureNoReparsePointUnderRoot(LRootFull, LRootFull);
  except
    on E: Exception do
    begin
      AMessageZh := '本地目录安全校验未通过：' + E.Message;
      Exit;
    end;
  end;

  FLock.Enter;
  try
    LAlreadyHosted := FHostActive and
      SameText(IncludeTrailingPathDelimiter(FHostRootDir), IncludeTrailingPathDelimiter(LRootFull));
  finally
    FLock.Leave;
  end;

  if not FGuard.TryAcquireTrack(LRootFull, retNativeLanDirect, LCheck) then
  begin
    AMessageZh := LCheck.MessageZh;
    Exit;
  end;

  try
    LClient := TDbSyncLanClient.Create(ATicket.Host, ATicket.Port, ATicket.PairingSecret);
    LTransport := LClient;
    LEngine := TDbSyncEngine.Create;
    try
      LClient.Connect;
      try
        LEngine.SyncOnce(LRootFull, LTransport, ATicket.Mode, scpKeepBothConflictCopy, AStats);
      finally
        LClient.Disconnect;
      end;
      AMessageZh := Format('直连同步完成：上传 %d，下载 %d，冲突双留 %d。',
        [AStats.FilesUploaded, AStats.FilesDownloaded, AStats.ConflictsCreated]);
      Result := True;
    finally
      LEngine.Free;
      LTransport := nil;
    end;
  except
    on E: Exception do
      AMessageZh := '直连同步失败：' + E.Message;
  end;

  if not LAlreadyHosted then
    FGuard.ReleaseTrack(LRootFull, retNativeLanDirect);
end;

function TDsNativeLanSyncSession.ExportSanitizedBindingsJson: string;
var
  LRoot: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
  LSnap: TArray<TPair<string, TDsRemoteEngineTrack>>;
  LPair: TPair<string, TDsRemoteEngineTrack>;
begin
  LRoot := TJSONObject.Create;
  try
    FLock.Enter;
    try
      LRoot.AddPair('hostActive', TJSONBool.Create(FHostActive));
      LRoot.AddPair('bindHost', FBindHost);
      LRoot.AddPair('port', TJSONNumber.Create(FHostPort));
      LRoot.AddPair('hostRootDir', FHostRootDir);
    finally
      FLock.Leave;
    end;
    LArr := TJSONArray.Create;
    LSnap := FGuard.SnapshotBindings;
    for LPair in LSnap do
    begin
      LItem := TJSONObject.Create;
      LItem.AddPair('dir', LPair.Key);
      LItem.AddPair('track', RemoteTrackName(LPair.Value));
      LArr.AddElement(LItem);
    end;
    LRoot.AddPair('bindings', LArr);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

end.
