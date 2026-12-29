unit uWanSyncCoordinator;

{*******************************************************************************
  uWanSyncCoordinator - Pure-RTL WAN v3.1 Orchestrator, Bilateral SAS Ceremony,
  Level A-D Diagnostics & Dual-Track Folder Guard Integration
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uNativeLanSyncTrack.pas:TDsNativeLanSyncSession。
  2. 不复用理由：NativeLanSyncSession 仅覆盖 DSLAN1 私网直连；WAN 协调器整合
     DSWAN3/DSK3 双模式配对、双阶段 ConfirmFrame、时钟偏差提示、自建 DRL3 中转回退
     与 retNativeWanDirect 目录互斥，独立拆开避免主控单元膨胀。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/core/uWanSyncCoordinator.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.SyncObjs,
  DeepBase.Sync.WanTypes,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Net.DualStackTcp,
  uNativeLanSyncTrack,
  uWanIdentityVault,
  uWanRendezvousClient;

type
  TDsWanDiagnosticStatus = record
    Reachability: TDbWanReachabilityLevel;
    ClockSkewSec: Int64;
    ShowClockSkewWarning: Boolean;
    MessageZh: string;
  end;

  TDsWanCoordinator = class
  private
    FVault: TDsWanIdentityVault;
    FGuard: TDsDualTrackFolderGuard;
    FOwnsGuard: Boolean;
    FSignalingUrl: string;
    FRelayHost: string;
    FRelayPort: Word;
    FPadControl4KiB: Boolean;
    FLock: TCriticalSection;
    FPairState: TDbWanPairingState;
    FCurrentSas6: string;
    FLastDiag: TDsWanDiagnosticStatus;
    FActiveSessionId: TBytes16;
    FActiveKnockBase: IDbSecretBuffer;
    FActiveRendezvous: TDsWanRendezvousClient;
    FHostListener: TDbWanKnockListener;
    FHostSessionDone: TEvent;
    FLastHostedPeerIdHex: string;
    FLastHostedMessageZh: string;
    procedure ResetEphemeralPairingUnlocked;
    procedure StopHostListener;
    procedure StartHostListenerWithConfirm(const AHostConfirmSasFunc: TFunc<string, Boolean>;
      out AEffectivePort: Word);
    function ResolveHostedCandidates(const AExtraCandidates: TArray<TDbWanCandidate>;
      AListenerPort: Word): TArray<TDbWanCandidate>;
  public
    constructor Create(const AVaultDir: string; AGuard: TDsDualTrackFolderGuard = nil);
    destructor Destroy; override;

    function CreateDswan3Offer(const ACandidates: TArray<TDbWanCandidate>;
      out AUriText: string; out AErrorZh: string): Boolean;
    function CreateDsk3ServerOffer(const ACandidates: TArray<TDbWanCandidate>;
      out AKeyText: string; out AErrorZh: string): Boolean;
    function StartHostedDswan3Offer(const AExtraCandidates: TArray<TDbWanCandidate>;
      const AHostConfirmSasFunc: TFunc<string, Boolean>;
      out AUriText: string; out AErrorZh: string): Boolean;
    function StartHostedDsk3ServerOffer(const AExtraCandidates: TArray<TDbWanCandidate>;
      const AHostConfirmSasFunc: TFunc<string, Boolean>;
      out AKeyText: string; out AErrorZh: string): Boolean;
    function WaitHostedPairingDone(ATimeoutMs: Cardinal): Boolean;

    function PairWithDswan3Uri(const ALocalFolder, AUriText: string;
      const AConfirmSasFunc: TFunc<string, Boolean>;
      out APeerDeviceIdHex: string; out AMessageZh: string): Boolean;

    function PairWithDsk3Key(const ALocalFolder, AKeyText: string;
      const AConfirmSasFunc: TFunc<string, Boolean>;
      out APeerDeviceIdHex: string; out AMessageZh: string): Boolean;

    function EvaluateReachabilityAndClock(const ACandidates: TArray<TDbWanCandidate>;
      ALocalUtcSec, AServerUtcSec: Int64): TDsWanDiagnosticStatus;

    function ValidateFolderForWan(const AFolderPath: string;
      out ACheck: TDsTrackCheckResult): Boolean;

    function BuildLocalIdentityPair: TDbP256KeyPair;
    procedure CancelActivePairing;

    property Vault: TDsWanIdentityVault read FVault;
    property Guard: TDsDualTrackFolderGuard read FGuard;
    property SignalingUrl: string read FSignalingUrl write FSignalingUrl;
    property RelayHost: string read FRelayHost write FRelayHost;
    property RelayPort: Word read FRelayPort write FRelayPort;
    property PadControl4KiB: Boolean read FPadControl4KiB write FPadControl4KiB;
    property PairingState: TDbWanPairingState read FPairState;
    property CurrentSas6: string read FCurrentSas6;
    property LastDiagnostic: TDsWanDiagnosticStatus read FLastDiag;
    property LastHostedPeerIdHex: string read FLastHostedPeerIdHex;
    property LastHostedMessageZh: string read FLastHostedMessageZh;
  end;

implementation

uses
  System.DateUtils,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Sync.WanCodec,
  DeepBase.Sync.WanTransport;

function UtcNowSec: Int64;
begin
  Result := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True);
end;

{ TDsWanCoordinator }

constructor TDsWanCoordinator.Create(const AVaultDir: string;
  AGuard: TDsDualTrackFolderGuard);
begin
  inherited Create;
  RunWanCryptoSelfTest; // fail-closed KAT check before enabling WAN track
  FVault := TDsWanIdentityVault.Create(AVaultDir);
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
  FLock := TCriticalSection.Create;
  FHostSessionDone := TEvent.Create(nil, True, False, '');
  FPairState := wpsIdle;
  FRelayPort := 443;
end;

destructor TDsWanCoordinator.Destroy;
begin
  CancelActivePairing;
  FreeAndNil(FActiveRendezvous);
  FreeAndNil(FHostSessionDone);
  FreeAndNil(FLock);
  if FOwnsGuard then FreeAndNil(FGuard);
  FreeAndNil(FVault);
  inherited Destroy;
end;

procedure TDsWanCoordinator.StopHostListener;
var
  LLst: TDbWanKnockListener;
begin
  FLock.Acquire;
  try
    LLst := FHostListener;
    FHostListener := nil;
  finally
    FLock.Release;
  end;
  if LLst <> nil then
  begin
    LLst.Stop;
    LLst.Free;
  end;
end;

procedure TDsWanCoordinator.ResetEphemeralPairingUnlocked;
begin
  if FActiveKnockBase <> nil then
  begin
    FActiveKnockBase.Zeroize;
    FActiveKnockBase := nil;
  end;
  FillChar(FActiveSessionId, SizeOf(FActiveSessionId), 0);
  FCurrentSas6 := '';
  FPairState := wpsAbortedZeroized;
end;

procedure TDsWanCoordinator.CancelActivePairing;
begin
  StopHostListener;
  FLock.Acquire;
  try
    ResetEphemeralPairingUnlocked;
    FPairState := wpsIdle;
  finally
    FLock.Release;
  end;
end;

function TDsWanCoordinator.ResolveHostedCandidates(
  const AExtraCandidates: TArray<TDbWanCandidate>; AListenerPort: Word): TArray<TDbWanCandidate>;
var
  I: Integer;
begin
  if Length(AExtraCandidates) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := Default(TDbWanCandidate);
    Result[0].Host := '127.0.0.1';
    Result[0].Port := AListenerPort;
    Exit;
  end;
  SetLength(Result, Length(AExtraCandidates));
  for I := 0 to High(AExtraCandidates) do
  begin
    Result[I] := AExtraCandidates[I];
    if Result[I].Port = 0 then Result[I].Port := AListenerPort;
  end;
end;

procedure TDsWanCoordinator.StartHostListenerWithConfirm(
  const AHostConfirmSasFunc: TFunc<string, Boolean>; out AEffectivePort: Word);
var
  LListener: TDbWanKnockListener;
begin
  StopHostListener;
  FLock.Acquire;
  try
    FLastHostedPeerIdHex := '';
    FLastHostedMessageZh := '';
    FHostSessionDone.ResetEvent;
  finally
    FLock.Release;
  end;
  LListener := TDbWanKnockListener.Create('0.0.0.0', 0,
    procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
    var
      LId: TDbP256KeyPair;
      LSess: TDbWanSession;
      LPairSec: IDbSecretBuffer;
      LPeerRec: TDsWanPinnedPeer;
    begin
      LId := BuildLocalIdentityPair;
      LSess := TDbWanSession.Create(AStream, False, 0, 0, FPadControl4KiB);
      try
        try
          FLock.Acquire;
          try FPairState := wpsTransportConnected; finally FLock.Release; end;
          LSess.PerformHandshake(LId, AMatch.PairSessionId, True, False, Default(TBytes65), 15000);
          FLock.Acquire;
          try
            FCurrentSas6 := LSess.Sas6Digits;
            FPairState := wpsSasDisplayed;
          finally
            FLock.Release;
          end;
          if (not Assigned(AHostConfirmSasFunc)) or (not AHostConfirmSasFunc(LSess.Sas6Digits)) then
          begin
            LSess.AbortAndZeroize;
            FLock.Acquire;
            try
              FPairState := wpsAbortedZeroized;
              FLastHostedMessageZh := '主机端已取消配对，未保存任何密钥。';
            finally
              FLock.Release;
            end;
            Exit;
          end;
          FLock.Acquire;
          try FPairState := wpsWaitPeerConfirm; finally FLock.Release; end;
          if not LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_JOINER, 120000) then
          begin
            LSess.AbortAndZeroize;
            FLock.Acquire;
            try
              FPairState := wpsAbortedZeroized;
              FLastHostedMessageZh := '对方未确认或中断，未保存任何密钥。';
            finally
              FLock.Release;
            end;
            Exit;
          end;
          LSess.SendPairConfirm(LId, DB_WAN_PAIR_ROLE_HOST, 15000);
          LPairSec := LSess.DeriveCommittedPairSecret;
          try
            LPeerRec := Default(TDsWanPinnedPeer);
            LPeerRec.PeerDeviceIdHex := BytesToHexLower(@LSess.PeerDeviceId[0], 16);
            LPeerRec.PeerDisplayName := AMatch.PeerEndpointDesc;
            LPeerRec.PeerStaticPub65Hex := BytesToHexLower(@LSess.PeerStaticPub65[0], 65);
            LPeerRec.PairIdHex := BytesToHexLower(@AMatch.PairSessionId[0], 16);
            LPeerRec.TrustState := ptsPendingAck;
            LPeerRec.PendingSinceUtcSec := UtcNowSec;
            LPeerRec.RevocationEpoch := 1;
            FVault.UpsertPinnedPeer(LPeerRec, LPairSec);
            if LSess.WaitPairCommitAck(10000) then
              FVault.PromotePeerActive(LPeerRec.PeerDeviceIdHex);
            LSess.SendPairCommitAck(10000);
            FLock.Acquire;
            try
              FLastHostedPeerIdHex := LPeerRec.PeerDeviceIdHex;
              FPairState := wpsCommitted;
              FLastHostedMessageZh := '双边核对通过并完成安全配对。';
            finally
              FLock.Release;
            end;
          finally
            LPairSec.Zeroize;
          end;
        except
          on E: Exception do
          begin
            LSess.AbortAndZeroize;
            FLock.Acquire;
            try
              FPairState := wpsAbortedZeroized;
              FLastHostedMessageZh := E.Message;
            finally
              FLock.Release;
            end;
          end;
        end;
      finally
        LSess.Free;
        LId.Clear;
        FHostSessionDone.SetEvent;
      end;
    end);
  LListener.Start;
  AEffectivePort := LListener.Port;
  FLock.Acquire;
  try
    FHostListener := LListener;
  finally
    FLock.Release;
  end;
end;

function TDsWanCoordinator.StartHostedDswan3Offer(
  const AExtraCandidates: TArray<TDbWanCandidate>;
  const AHostConfirmSasFunc: TFunc<string, Boolean>;
  out AUriText: string; out AErrorZh: string): Boolean;
var
  LPort: Word;
  LCands: TArray<TDbWanCandidate>;
begin
  Result := False;
  AUriText := '';
  AErrorZh := '';
  StartHostListenerWithConfirm(AHostConfirmSasFunc, LPort);
  LCands := ResolveHostedCandidates(AExtraCandidates, LPort);
  if CreateDswan3Offer(LCands, AUriText, AErrorZh) then
  begin
    FLock.Acquire;
    try
      if FHostListener <> nil then
        FHostListener.RegisterPairingKnock(
          FActiveSessionId, FActiveKnockBase, UtcNowSec + DB_WAN_DSWAN3_TTL_SEC);
    finally
      FLock.Release;
    end;
    Result := True;
  end
  else
    StopHostListener;
end;

function TDsWanCoordinator.StartHostedDsk3ServerOffer(
  const AExtraCandidates: TArray<TDbWanCandidate>;
  const AHostConfirmSasFunc: TFunc<string, Boolean>;
  out AKeyText: string; out AErrorZh: string): Boolean;
var
  LPort: Word;
  LCands: TArray<TDbWanCandidate>;
begin
  Result := False;
  AKeyText := '';
  AErrorZh := '';
  StartHostListenerWithConfirm(AHostConfirmSasFunc, LPort);
  LCands := ResolveHostedCandidates(AExtraCandidates, LPort);
  if CreateDsk3ServerOffer(LCands, AKeyText, AErrorZh) then
  begin
    FLock.Acquire;
    try
      if FHostListener <> nil then
        FHostListener.RegisterPairingKnock(
          FActiveSessionId, FActiveKnockBase, UtcNowSec + DB_WAN_DSK3_TTL_SEC);
    finally
      FLock.Release;
    end;
    Result := True;
  end
  else
    StopHostListener;
end;

function TDsWanCoordinator.WaitHostedPairingDone(ATimeoutMs: Cardinal): Boolean;
begin
  Result := FHostSessionDone.WaitFor(ATimeoutMs) = TWaitResult.wrSignaled;
end;

function TDsWanCoordinator.BuildLocalIdentityPair: TDbP256KeyPair;
begin
  Result.PublicSec1_65 := FVault.LocalPublicKey65;
  Result.PrivateBlob104 := FVault.OpenPrivateKeyBuffer;
end;

function TDsWanCoordinator.ValidateFolderForWan(const AFolderPath: string;
  out ACheck: TDsTrackCheckResult): Boolean;
begin
  Result := FGuard.TryAcquireTrack(AFolderPath, retNativeWanDirect, ACheck);
end;

function TDsWanCoordinator.EvaluateReachabilityAndClock(
  const ACandidates: TArray<TDbWanCandidate>;
  ALocalUtcSec, AServerUtcSec: Int64): TDsWanDiagnosticStatus;
var
  LFiltered: TArray<TDbWanCandidate>;
  I: Integer;
  LHasPrivate, LHasPublic: Boolean;
begin
  Result := Default(TDsWanDiagnosticStatus);
  if (AServerUtcSec >= DB_WAN_SERVER_TIME_MIN) and (AServerUtcSec <= DB_WAN_SERVER_TIME_MAX) then
  begin
    Result.ClockSkewSec := AServerUtcSec - ALocalUtcSec;
    Result.ShowClockSkewWarning := Abs(Result.ClockSkewSec) > DB_WAN_CLOCK_WARN_SKEW_SEC;
  end;
  LFiltered := TDbWanCandidatePolicy.NormalizeAndFilter(ACandidates);
  LHasPrivate := False; LHasPublic := False;
  for I := 0 to High(LFiltered) do
    if LFiltered[I].IsPrivateOrVpn then LHasPrivate := True else LHasPublic := True;
  if LHasPrivate then
  begin
    Result.Reachability := wrlDirectPrivate;
    Result.MessageZh := '可达性 A 级：可通过局域网或虚拟专网地址直连。';
  end
  else if LHasPublic then
  begin
    Result.Reachability := wrlDirectPublic;
    Result.MessageZh := '可达性 B 级：已发现公网 IPv6 或已映射地址，尝试直连。';
  end
  else if Trim(FRelayHost) <> '' then
  begin
    Result.Reachability := wrlRelayFallback;
    Result.MessageZh := '可达性 C 级：双方无法直连时走自建加密中转（中转可见连接时间与流量大小）。';
  end
  else
  begin
    Result.Reachability := wrlUnreachable;
    Result.MessageZh := '可达性 D 级：双端均无可达直连地址且未配置中转，请启用虚拟专网或填写自建中转。';
  end;
  FLastDiag := Result;
end;

function TDsWanCoordinator.CreateDswan3Offer(
  const ACandidates: TArray<TDbWanCandidate>;
  out AUriText: string; out AErrorZh: string): Boolean;
var
  LRnd: TBytes;
  LOffer: TDbWanUriOffer;
  LSalt: TBytes;
  LEmpty: array of TBytes;
begin
  Result := False; AUriText := ''; AErrorZh := '';
  LOffer := Default(TDbWanUriOffer);
  LOffer.Version := DBW3_PROTO_VERSION;
  LRnd := CryptoRandomBytes(48);
  Move(LRnd[0], LOffer.PairSessionId[0], 16);
  Move(LRnd[16], LOffer.OneTimePairSecret[0], 32);
  LOffer.HostPubFp128 := DeriveHostPubFp128(FVault.LocalPublicKey65);
  LOffer.ExpiresAtUtcSec := UtcNowSec + DB_WAN_DSWAN3_TTL_SEC;
  LOffer.Candidates := TDbWanCandidatePolicy.NormalizeAndFilter(ACandidates);
  if Length(LOffer.Candidates) = 0 then
  begin AErrorZh := '没有可用的广域网或局域网监听地址。'; SecureZeroRawMemory(@LRnd[0], Length(LRnd)); Exit; end;
  SetLength(LSalt, 16); Move(LOffer.PairSessionId[0], LSalt[0], 16);
  SetLength(LEmpty, 0);
  FLock.Acquire;
  try
    ResetEphemeralPairingUnlocked;
    FActiveSessionId := LOffer.PairSessionId;
    FActiveKnockBase := HkdfSha256IntoSecret(LSalt,
      TBytes.Create(LRnd[16], LRnd[17], LRnd[18], LRnd[19], LRnd[20], LRnd[21], LRnd[22], LRnd[23],
                    LRnd[24], LRnd[25], LRnd[26], LRnd[27], LRnd[28], LRnd[29], LRnd[30], LRnd[31],
                    LRnd[32], LRnd[33], LRnd[34], LRnd[35], LRnd[36], LRnd[37], LRnd[38], LRnd[39],
                    LRnd[40], LRnd[41], LRnd[42], LRnd[43], LRnd[44], LRnd[45], LRnd[46], LRnd[47]),
      EncodeHkdfInfo('dbsync-pair-knock-v3', LEmpty), 32);
    FPairState := wpsOfferActive;
  finally
    FLock.Release;
    SecureZeroRawMemory(@LRnd[0], Length(LRnd));
  end;
  AUriText := EncodeDswan3Uri(LOffer);
  Result := True;
end;

function TDsWanCoordinator.CreateDsk3ServerOffer(
  const ACandidates: TArray<TDbWanCandidate>;
  out AKeyText: string; out AErrorZh: string): Boolean;
begin
  Result := False; AKeyText := '';
  if Trim(FSignalingUrl) = '' then
  begin AErrorZh := '尚未配置信令服务地址。'; Exit; end;
  FreeAndNil(FActiveRendezvous);
  FActiveRendezvous := TDsWanRendezvousClient.Create(FSignalingUrl);
  FLock.Acquire;
  try
    ResetEphemeralPairingUnlocked;
    Result := FActiveRendezvous.ReserveAndPublishDsk3Offer(
      FVault.LocalPublicKey65, ACandidates, AKeyText, FActiveSessionId, FActiveKnockBase, AErrorZh);
    if Result then
      FPairState := wpsOfferActive
    else
      ResetEphemeralPairingUnlocked;
  finally
    FLock.Release;
  end;
end;

function TDsWanCoordinator.PairWithDswan3Uri(
  const ALocalFolder, AUriText: string;
  const AConfirmSasFunc: TFunc<string, Boolean>;
  out APeerDeviceIdHex: string; out AMessageZh: string): Boolean;
var
  LOffer: TDbWanUriOffer;
  LCheck: TDsTrackCheckResult;
  LBaseKey, LMacKey, LPairSec: IDbSecretBuffer;
  LSalt, LSecBytes: TBytes;
  LEmpty: array of TBytes;
  LTag: UInt64;
  LStream: IDbSyncByteStream;
  LSelected: string;
  LSess: TDbWanSession;
  LId: TDbP256KeyPair;
  LPeerRec: TDsWanPinnedPeer;
  LFp: TBytes16;
begin
  Result := False; APeerDeviceIdHex := '';
  if not TryDecodeDswan3Uri(AUriText, LOffer, AMessageZh) then Exit;
  if UtcNowSec > LOffer.ExpiresAtUtcSec then
  begin AMessageZh := '配对串已过期，请在对方重新生成。'; Exit; end;
  if not ValidateFolderForWan(ALocalFolder, LCheck) then
  begin AMessageZh := LCheck.MessageZh; Exit; end;
  try
    SetLength(LSalt, 16); Move(LOffer.PairSessionId[0], LSalt[0], 16);
    SetLength(LSecBytes, 32); Move(LOffer.OneTimePairSecret[0], LSecBytes[0], 32);
    SetLength(LEmpty, 0);
    LBaseKey := HkdfSha256IntoSecret(LSalt, LSecBytes, EncodeHkdfInfo('dbsync-pair-knock-v3', LEmpty), 32);
    SecureZeroRawMemory(@LSecBytes[0], Length(LSecBytes));
    try
      if not DerivePairingKnockMaterial(LOffer.PairSessionId, LBaseKey, LTag, LMacKey) then
      begin AMessageZh := '派生临时敲门密钥失败。'; Exit; end;
      try
        LStream := ConnectHappyEyeballsWithKnock(LOffer.Candidates, LTag, LMacKey, LSelected);
      finally
        LMacKey.Zeroize;
      end;
      LId := BuildLocalIdentityPair;
      LSess := TDbWanSession.Create(LStream, True, 0, 0, FPadControl4KiB);
      try
        FPairState := wpsTransportConnected;
        LSess.PerformHandshake(LId, LOffer.PairSessionId, True, False, Default(TBytes65), 15000);
        LFp := DeriveHostPubFp128(LSess.PeerStaticPub65);
        if not ConstantTimeEqualPtr(@LFp[0], @LOffer.HostPubFp128[0], 16) then
        begin LSess.AbortAndZeroize; AMessageZh := '对方身份指纹不匹配，疑似中间人拦截！'; Exit; end;
        FPairState := wpsSasDisplayed;
        FCurrentSas6 := LSess.Sas6Digits;
        if (not Assigned(AConfirmSasFunc)) or (not AConfirmSasFunc(FCurrentSas6)) then
        begin LSess.AbortAndZeroize; FPairState := wpsAbortedZeroized; AMessageZh := '已取消配对，未保存任何密钥。'; Exit; end;
        FPairState := wpsWaitPeerConfirm;
        LSess.SendPairConfirm(LId, DB_WAN_PAIR_ROLE_JOINER, 15000);
        if not LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_HOST, 120000) then
        begin LSess.AbortAndZeroize; FPairState := wpsAbortedZeroized; AMessageZh := '对方未确认或会话中断，未保存任何密钥。'; Exit; end;
        LPairSec := LSess.DeriveCommittedPairSecret;
        try
          LPeerRec := Default(TDsWanPinnedPeer);
          LPeerRec.PeerDeviceIdHex := BytesToHexLower(@LSess.PeerDeviceId[0], 16);
          LPeerRec.PeerDisplayName := LSelected;
          LPeerRec.PeerStaticPub65Hex := BytesToHexLower(@LSess.PeerStaticPub65[0], 65);
          LPeerRec.PairIdHex := BytesToHexLower(@LOffer.PairSessionId[0], 16);
          LPeerRec.TrustState := ptsPendingAck;
          LPeerRec.PendingSinceUtcSec := UtcNowSec;
          LPeerRec.RevocationEpoch := 1;
          LPeerRec.LastCandidates := LOffer.Candidates;
          FVault.UpsertPinnedPeer(LPeerRec, LPairSec);
          LSess.SendPairCommitAck(10000);
          if LSess.WaitPairCommitAck(10000) then
            FVault.PromotePeerActive(LPeerRec.PeerDeviceIdHex);
          APeerDeviceIdHex := LPeerRec.PeerDeviceIdHex;
          FPairState := wpsCommitted;
          AMessageZh := '双边核对通过并完成安全配对。';
          Result := True;
        finally
          LPairSec.Zeroize;
        end;
      finally
        LSess.Free;
        LId.Clear;
      end;
    finally
      LBaseKey.Zeroize;
    end;
  finally
    FGuard.ReleaseTrack(ALocalFolder, retNativeWanDirect);
  end;
end;

function TDsWanCoordinator.PairWithDsk3Key(
  const ALocalFolder, AKeyText: string;
  const AConfirmSasFunc: TFunc<string, Boolean>;
  out APeerDeviceIdHex: string; out AMessageZh: string): Boolean;
var
  LCli: TDsWanRendezvousClient;
  LClaimed: TDsWanClaimedOffer;
  LBaseKey, LMacKey, LPairSec: IDbSecretBuffer;
  LCheck: TDsTrackCheckResult;
  LTag: UInt64;
  LStream: IDbSyncByteStream;
  LSelected: string;
  LSess: TDbWanSession;
  LId: TDbP256KeyPair;
  LPeerRec: TDsWanPinnedPeer;
begin
  Result := False; APeerDeviceIdHex := '';
  if Trim(FSignalingUrl) = '' then
  begin AMessageZh := '尚未配置信令服务地址。'; Exit; end;
  if not ValidateFolderForWan(ALocalFolder, LCheck) then
  begin AMessageZh := LCheck.MessageZh; Exit; end;
  LCli := TDsWanRendezvousClient.Create(FSignalingUrl);
  try
    if not LCli.ClaimDsk3Offer(AKeyText, LClaimed, LBaseKey, AMessageZh) then Exit;
    EvaluateReachabilityAndClock(LClaimed.Candidates, UtcNowSec, LClaimed.ServerUtcSec);
    try
      if not DerivePairingKnockMaterial(LClaimed.PairSessionId, LBaseKey, LTag, LMacKey) then
      begin AMessageZh := '派生敲门密钥失败。'; Exit; end;
      try
        LStream := ConnectHappyEyeballsWithKnock(LClaimed.Candidates, LTag, LMacKey, LSelected);
      finally
        LMacKey.Zeroize;
      end;
      LId := BuildLocalIdentityPair;
      LSess := TDbWanSession.Create(LStream, True, 0, 0, FPadControl4KiB);
      try
        LSess.PerformHandshake(LId, LClaimed.PairSessionId, True, True, LClaimed.HostPub65, 15000);
        FCurrentSas6 := LSess.Sas6Digits;
        if (not Assigned(AConfirmSasFunc)) or (not AConfirmSasFunc(FCurrentSas6)) then
        begin LSess.AbortAndZeroize; AMessageZh := '已取消配对，未保存任何密钥。'; Exit; end;
        LSess.SendPairConfirm(LId, DB_WAN_PAIR_ROLE_JOINER, 15000);
        if not LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_HOST, 120000) then
        begin LSess.AbortAndZeroize; AMessageZh := '对方未确认或中断，未保存任何密钥。'; Exit; end;
        LPairSec := LSess.DeriveCommittedPairSecret;
        try
          LPeerRec := Default(TDsWanPinnedPeer);
          LPeerRec.PeerDeviceIdHex := BytesToHexLower(@LSess.PeerDeviceId[0], 16);
          LPeerRec.PeerDisplayName := LSelected;
          LPeerRec.PeerStaticPub65Hex := BytesToHexLower(@LSess.PeerStaticPub65[0], 65);
          LPeerRec.PairIdHex := BytesToHexLower(@LClaimed.PairSessionId[0], 16);
          LPeerRec.TrustState := ptsPendingAck;
          LPeerRec.PendingSinceUtcSec := UtcNowSec;
          LPeerRec.RevocationEpoch := 1;
          LPeerRec.LastCandidates := LClaimed.Candidates;
          FVault.UpsertPinnedPeer(LPeerRec, LPairSec);
          LSess.SendPairCommitAck(10000);
          FVault.PromotePeerActive(LPeerRec.PeerDeviceIdHex);
          APeerDeviceIdHex := LPeerRec.PeerDeviceIdHex;
          FPairState := wpsCommitted;
          AMessageZh := '通过盲化信令完成双边安全配对。';
          Result := True;
        finally
          LPairSec.Zeroize;
        end;
      finally
        LSess.Free;
        LId.Clear;
      end;
    finally
      LBaseKey.Zeroize;
    end;
  finally
    LCli.Free;
    FGuard.ReleaseTrack(ALocalFolder, retNativeWanDirect);
  end;
end;

end.
