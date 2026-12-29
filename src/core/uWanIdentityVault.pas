unit uWanIdentityVault;

{*******************************************************************************
  uWanIdentityVault - Pure-RTL Device Identity, Pinned Peers & DBV3 Vault Store
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uNativeLanSyncTrack.pas:TDsNativePairingTicket。
  2. 不复用理由：WAN v3.1 需要持久化本机 ECDSA-P256 身份（DPAPI 本机绑定）、
     psPendingAck->ptsActive 双阶段钉扎对端表与 DBV3 便携口令备份导入重确认语义。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/core/uWanIdentityVault.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  DeepBase.Sync.WanTypes;

type
  TDsWanPinnedPeer = record
    PeerDeviceIdHex: string;
    PeerDisplayName: string;
    PeerStaticPub65Hex: string;
    PairIdHex: string;
    PairSecretProtectedB64: string;
    TrustState: TDbWanPeerTrustState;
    PendingSinceUtcSec: Int64;
    RevocationEpoch: Integer;
    RequiresReconfirm: Boolean;
    RelayUrl: string;
    RelaySpkiPinPrimaryHex: string;
    RelaySpkiPinBackupHex: string;
    LastCandidates: TArray<TDbWanCandidate>;
  end;

  TDsWanIdentityVault = class
  private
    FVaultDir: string;
    FIdentityPath: string;
    FPeersPath: string;
    FPub65: TBytes65;
    FDeviceId: TBytes16;
    FPrivBlobCipher: TBytes;
    FStoreMacKeyCipher: TBytes;
    FPeers: TList<TDsWanPinnedPeer>;
    procedure LoadOrCreateIdentity(const ADisplayFallbackName: string);
    procedure LoadPeers;
    procedure SavePeers;
  public
    constructor Create(const AVaultDir: string);
    destructor Destroy; override;

    function OpenPrivateKeyBuffer: IDbSecretBuffer;
    function OpenStoreMacKeyBuffer: IDbSecretBuffer;
    function LocalDeviceId16: TBytes16;
    function LocalDeviceIdHex: string;
    function LocalPublicKey65: TBytes65;

    procedure UpsertPinnedPeer(const APeer: TDsWanPinnedPeer;
      const APairSecret: IDbSecretBuffer);
    function PromotePeerActive(const APeerDeviceIdHex: string): Boolean;
    function ConfirmReimportedPeer(const APeerDeviceIdHex: string): Boolean;
    function RevokePeer(const APeerDeviceIdHex: string): Boolean;
    function TryFindPeer(const APeerDeviceIdHex: string;
      out APeer: TDsWanPinnedPeer): Boolean;
    function OpenPeerPairSecret(const APeer: TDsWanPinnedPeer): IDbSecretBuffer;
    function ListPeers: TArray<TDsWanPinnedPeer>;
    function CheckExpiredPendingAcks(AUtcNow: Int64): TArray<string>;

    function ExportPortableVaultFile(const ADestPath, APassphrase: string): Boolean;
    function ImportPortableVaultFile(const ASrcPath, APassphrase: string;
      out AErrorZh: string): Boolean;

    property VaultDir: string read FVaultDir;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.NetEncoding,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Sync.WanCodec;

{ TDsWanIdentityVault }

constructor TDsWanIdentityVault.Create(const AVaultDir: string);
begin
  inherited Create;
  FVaultDir := TPath.GetFullPath(AVaultDir);
  if not TDirectory.Exists(FVaultDir) then
    TDirectory.CreateDirectory(FVaultDir);
  FIdentityPath := TPath.Combine(FVaultDir, 'device-identity.dpapi');
  FPeersPath := TPath.Combine(FVaultDir, 'wan-peers.v3.json');
  FPeers := TList<TDsWanPinnedPeer>.Create;
  LoadOrCreateIdentity('DeepSyncPC');
  LoadPeers;
end;

destructor TDsWanIdentityVault.Destroy;
begin
  FreeAndNil(FPeers);
  inherited Destroy;
end;

procedure TDsWanIdentityVault.LoadOrCreateIdentity(const ADisplayFallbackName: string);
var
  LObj: TJSONObject;
  LPubBytes, LRnd: TBytes;
  LPair: TDbP256KeyPair;
  LMacSec: IDbSecretBuffer;
begin
  if TFile.Exists(FIdentityPath) then
  begin
    LObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(FIdentityPath, TEncoding.UTF8)) as TJSONObject;
    if LObj = nil then
      raise EDbWanCryptoException.Create('设备身份文件损坏，请使用便携备份恢复');
    try
      if not TryHexToBytes(LObj.GetValue<string>('pub65', ''), LPubBytes) or (Length(LPubBytes) <> 65) then
        raise EDbWanCryptoException.Create('设备公钥格式无效');
      Move(LPubBytes[0], FPub65[0], 65);
      FDeviceId := DeriveDeviceId16FromPub65(FPub65);
      FPrivBlobCipher := TNetEncoding.Base64.DecodeStringToBytes(LObj.GetValue<string>('privDpapi', ''));
      FStoreMacKeyCipher := TNetEncoding.Base64.DecodeStringToBytes(LObj.GetValue<string>('macKeyDpapi', ''));
      // Fail-fast check that current Windows user context can unprotect identity
      var LProbe := DpapiUnprotectIntoSecret(FPrivBlobCipher);
      LProbe.Zeroize;
      Exit;
    finally
      LObj.Free;
    end;
  end;

  LPair := GenerateEcdsaP256KeyPair;
  try
    FPub65 := LPair.PublicSec1_65;
    FDeviceId := DeriveDeviceId16FromPub65(FPub65);
    FPrivBlobCipher := DpapiProtectSecret(LPair.PrivateBlob104);
    LRnd := CryptoRandomBytes(32);
    LMacSec := CreateSecretBufferCopy(@LRnd[0], 32);
    try
      FStoreMacKeyCipher := DpapiProtectSecret(LMacSec);
    finally
      LMacSec.Zeroize;
      SecureZeroRawMemory(@LRnd[0], Length(LRnd));
    end;
  finally
    LPair.Clear;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.AddPair('v', TJSONNumber.Create(3));
    LObj.AddPair('name', ADisplayFallbackName);
    LObj.AddPair('devId', BytesToHexLower(@FDeviceId[0], 16));
    LObj.AddPair('pub65', BytesToHexLower(@FPub65[0], 65));
    LObj.AddPair('privDpapi', StringReplace(
      TNetEncoding.Base64.EncodeBytesToString(FPrivBlobCipher), #13#10, '', [rfReplaceAll]));
    LObj.AddPair('macKeyDpapi', StringReplace(
      TNetEncoding.Base64.EncodeBytesToString(FStoreMacKeyCipher), #13#10, '', [rfReplaceAll]));
    TFile.WriteAllText(FIdentityPath, LObj.ToJSON, TEncoding.UTF8);
  finally
    LObj.Free;
  end;
end;

function TDsWanIdentityVault.OpenPrivateKeyBuffer: IDbSecretBuffer;
begin
  Result := DpapiUnprotectIntoSecret(FPrivBlobCipher);
end;

function TDsWanIdentityVault.OpenStoreMacKeyBuffer: IDbSecretBuffer;
begin
  Result := DpapiUnprotectIntoSecret(FStoreMacKeyCipher);
end;

function TDsWanIdentityVault.LocalDeviceId16: TBytes16;
begin
  Result := FDeviceId;
end;

function TDsWanIdentityVault.LocalDeviceIdHex: string;
begin
  Result := BytesToHexLower(@FDeviceId[0], 16);
end;

function TDsWanIdentityVault.LocalPublicKey65: TBytes65;
begin
  Result := FPub65;
end;

procedure TDsWanIdentityVault.LoadPeers;
var
  LRoot: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  PObj: TJSONObject;
  LP: TDsWanPinnedPeer;
begin
  FPeers.Clear;
  if not TFile.Exists(FPeersPath) then Exit;
  LRoot := TJSONObject.ParseJSONValue(TFile.ReadAllText(FPeersPath, TEncoding.UTF8)) as TJSONObject;
  if LRoot = nil then Exit;
  try
    if not LRoot.TryGetValue<TJSONArray>('peers', LArr) then Exit;
    for I := 0 to LArr.Count - 1 do
    begin
      PObj := LArr.Items[I] as TJSONObject;
      if PObj = nil then Continue;
      LP := Default(TDsWanPinnedPeer);
      LP.PeerDeviceIdHex := PObj.GetValue<string>('devId', '');
      LP.PeerDisplayName := PObj.GetValue<string>('name', '');
      LP.PeerStaticPub65Hex := PObj.GetValue<string>('pub65', '');
      LP.PairIdHex := PObj.GetValue<string>('pairId', '');
      LP.PairSecretProtectedB64 := PObj.GetValue<string>('pairSecDpapi', '');
      LP.TrustState := TDbWanPeerTrustState(PObj.GetValue<Integer>('trust', 0));
      LP.PendingSinceUtcSec := PObj.GetValue<Int64>('pendingUtc', 0);
      LP.RevocationEpoch := PObj.GetValue<Integer>('epoch', 1);
      LP.RequiresReconfirm := PObj.GetValue<Boolean>('reconfirm', False);
      LP.RelayUrl := PObj.GetValue<string>('relayUrl', '');
      LP.RelaySpkiPinPrimaryHex := PObj.GetValue<string>('pin1', '');
      LP.RelaySpkiPinBackupHex := PObj.GetValue<string>('pin2', '');
      FPeers.Add(LP);
    end;
  finally
    LRoot.Free;
  end;
end;

procedure TDsWanIdentityVault.SavePeers;
var
  LRoot: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  PObj: TJSONObject;
  LP: TDsWanPinnedPeer;
begin
  LRoot := TJSONObject.Create;
  LArr := TJSONArray.Create;
  try
    LRoot.AddPair('v', TJSONNumber.Create(3));
    for I := 0 to FPeers.Count - 1 do
    begin
      LP := FPeers[I];
      PObj := TJSONObject.Create;
      PObj.AddPair('devId', LP.PeerDeviceIdHex);
      PObj.AddPair('name', LP.PeerDisplayName);
      PObj.AddPair('pub65', LP.PeerStaticPub65Hex);
      PObj.AddPair('pairId', LP.PairIdHex);
      PObj.AddPair('pairSecDpapi', LP.PairSecretProtectedB64);
      PObj.AddPair('trust', TJSONNumber.Create(Ord(LP.TrustState)));
      PObj.AddPair('pendingUtc', TJSONNumber.Create(LP.PendingSinceUtcSec));
      PObj.AddPair('epoch', TJSONNumber.Create(LP.RevocationEpoch));
      PObj.AddPair('reconfirm', TJSONBool.Create(LP.RequiresReconfirm));
      PObj.AddPair('relayUrl', LP.RelayUrl);
      PObj.AddPair('pin1', LP.RelaySpkiPinPrimaryHex);
      PObj.AddPair('pin2', LP.RelaySpkiPinBackupHex);
      LArr.AddElement(PObj);
    end;
    LRoot.AddPair('peers', LArr);
    TFile.WriteAllText(FPeersPath, LRoot.ToJSON, TEncoding.UTF8);
  finally
    LRoot.Free;
  end;
end;

procedure TDsWanIdentityVault.UpsertPinnedPeer(const APeer: TDsWanPinnedPeer;
  const APairSecret: IDbSecretBuffer);
var
  LCopy: TDsWanPinnedPeer;
  LCipher: TBytes;
  I: Integer;
begin
  LCopy := APeer;
  if APairSecret <> nil then
  begin
    LCipher := DpapiProtectSecret(APairSecret);
    LCopy.PairSecretProtectedB64 := StringReplace(
      TNetEncoding.Base64.EncodeBytesToString(LCipher), #13#10, '', [rfReplaceAll]);
  end;
  for I := 0 to FPeers.Count - 1 do
    if SameText(FPeers[I].PeerDeviceIdHex, LCopy.PeerDeviceIdHex) then
    begin
      FPeers[I] := LCopy;
      SavePeers;
      Exit;
    end;
  FPeers.Add(LCopy);
  SavePeers;
end;

function TDsWanIdentityVault.PromotePeerActive(const APeerDeviceIdHex: string): Boolean;
var
  I: Integer;
  LP: TDsWanPinnedPeer;
begin
  Result := False;
  for I := 0 to FPeers.Count - 1 do
    if SameText(FPeers[I].PeerDeviceIdHex, APeerDeviceIdHex) then
    begin
      LP := FPeers[I];
      if LP.TrustState = ptsPendingAck then
      begin
        LP.TrustState := ptsActive;
        LP.PendingSinceUtcSec := 0;
        FPeers[I] := LP;
        SavePeers;
      end;
      Exit(True);
    end;
end;

function TDsWanIdentityVault.ConfirmReimportedPeer(const APeerDeviceIdHex: string): Boolean;
var
  I: Integer;
  LP: TDsWanPinnedPeer;
begin
  Result := False;
  for I := 0 to FPeers.Count - 1 do
    if SameText(FPeers[I].PeerDeviceIdHex, APeerDeviceIdHex) then
    begin
      LP := FPeers[I];
      LP.RequiresReconfirm := False;
      FPeers[I] := LP;
      SavePeers;
      Exit(True);
    end;
end;

function TDsWanIdentityVault.RevokePeer(const APeerDeviceIdHex: string): Boolean;
var
  I: Integer;
  LP: TDsWanPinnedPeer;
begin
  Result := False;
  for I := 0 to FPeers.Count - 1 do
    if SameText(FPeers[I].PeerDeviceIdHex, APeerDeviceIdHex) then
    begin
      LP := FPeers[I];
      LP.TrustState := ptsRevoked;
      LP.PairSecretProtectedB64 := '';
      Inc(LP.RevocationEpoch);
      FPeers[I] := LP;
      SavePeers;
      Exit(True);
    end;
end;

function TDsWanIdentityVault.TryFindPeer(const APeerDeviceIdHex: string;
  out APeer: TDsWanPinnedPeer): Boolean;
var
  I: Integer;
begin
  APeer := Default(TDsWanPinnedPeer);
  for I := 0 to FPeers.Count - 1 do
    if SameText(FPeers[I].PeerDeviceIdHex, APeerDeviceIdHex) then
    begin
      APeer := FPeers[I];
      Exit(True);
    end;
  Result := False;
end;

function TDsWanIdentityVault.OpenPeerPairSecret(const APeer: TDsWanPinnedPeer): IDbSecretBuffer;
var
  LCipher: TBytes;
begin
  if APeer.PairSecretProtectedB64 = '' then Exit(nil);
  LCipher := TNetEncoding.Base64.DecodeStringToBytes(APeer.PairSecretProtectedB64);
  Result := DpapiUnprotectIntoSecret(LCipher);
end;

function TDsWanIdentityVault.ListPeers: TArray<TDsWanPinnedPeer>;
begin
  Result := FPeers.ToArray;
end;

function TDsWanIdentityVault.CheckExpiredPendingAcks(AUtcNow: Int64): TArray<string>;
var
  LOut: TList<string>;
  I: Integer;
begin
  LOut := TList<string>.Create;
  try
    for I := 0 to FPeers.Count - 1 do
      if (FPeers[I].TrustState = ptsPendingAck) and
         (AUtcNow - FPeers[I].PendingSinceUtcSec > DB_WAN_PENDING_ACK_TIMEOUT_SEC) then
        LOut.Add(FPeers[I].PeerDeviceIdHex);
    Result := LOut.ToArray;
  finally
    LOut.Free;
  end;
end;

function TDsWanIdentityVault.ExportPortableVaultFile(const ADestPath,
  APassphrase: string): Boolean;
var
  LPriv, LMac, LPacked: IDbSecretBuffer;
  LVaultBytes: TBytes;
begin
  LPriv := OpenPrivateKeyBuffer;
  LMac := OpenStoreMacKeyBuffer;
  try
    LPacked := AllocateSecretBuffer(LPriv.Size + LMac.Size);
    try
      Move(LPriv.DataPtr^, LPacked.DataPtr^, LPriv.Size);
      Move(LMac.DataPtr^, (LPacked.DataPtr + LPriv.Size)^, LMac.Size);
      LVaultBytes := ExportSecretVaultDbv3(LPacked, APassphrase, DB_WAN_DBV3_PBKDF2_ITERS);
      TFile.WriteAllBytes(ADestPath, LVaultBytes);
      Result := True;
    finally
      LPacked.Zeroize;
    end;
  finally
    LMac.Zeroize;
    LPriv.Zeroize;
  end;
end;

function TDsWanIdentityVault.ImportPortableVaultFile(const ASrcPath,
  APassphrase: string; out AErrorZh: string): Boolean;
var
  LVaultBytes: TBytes;
  LPacked, LPriv, LMac: IDbSecretBuffer;
  LObj: TJSONObject;
  I: Integer;
  LP: TDsWanPinnedPeer;
begin
  Result := False;
  AErrorZh := '';
  if not TFile.Exists(ASrcPath) then
  begin AErrorZh := '备份文件不存在。'; Exit; end;
  try
    LVaultBytes := TFile.ReadAllBytes(ASrcPath);
    LPacked := ImportSecretVaultDbv3(LVaultBytes, APassphrase);
    try
      if LPacked.Size <> 104 + 32 then
      begin AErrorZh := '备份内容长度异常。'; Exit; end;
      LPriv := CreateSecretBufferCopy(LPacked.DataPtr, 104);
      LMac := CreateSecretBufferCopy(LPacked.DataPtr + 104, 32);
      try
        FPub65 := ImportEcdsaP256PublicFromPrivate(LPriv);
        FDeviceId := DeriveDeviceId16FromPub65(FPub65);
        FPrivBlobCipher := DpapiProtectSecret(LPriv);
        FStoreMacKeyCipher := DpapiProtectSecret(LMac);
      finally
        LMac.Zeroize;
        LPriv.Zeroize;
      end;
    finally
      LPacked.Zeroize;
    end;
    LObj := TJSONObject.Create;
    try
      LObj.AddPair('v', TJSONNumber.Create(3));
      LObj.AddPair('devId', BytesToHexLower(@FDeviceId[0], 16));
      LObj.AddPair('pub65', BytesToHexLower(@FPub65[0], 65));
      LObj.AddPair('privDpapi', StringReplace(
        TNetEncoding.Base64.EncodeBytesToString(FPrivBlobCipher), #13#10, '', [rfReplaceAll]));
      LObj.AddPair('macKeyDpapi', StringReplace(
        TNetEncoding.Base64.EncodeBytesToString(FStoreMacKeyCipher), #13#10, '', [rfReplaceAll]));
      TFile.WriteAllText(FIdentityPath, LObj.ToJSON, TEncoding.UTF8);
    finally
      LObj.Free;
    end;
    // Security invariant: require explicit user re-confirmation of all peers after portable import
    for I := 0 to FPeers.Count - 1 do
    begin
      LP := FPeers[I];
      LP.RequiresReconfirm := True;
      FPeers[I] := LP;
    end;
    SavePeers;
    Result := True;
  except
    on E: Exception do
      AErrorZh := E.Message;
  end;
end;

end.
