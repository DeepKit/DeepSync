unit uWanRendezvousClient;

{*******************************************************************************
  uWanRendezvousClient - Pure-RTL Blind v3 Signaling & Alternating Mailbox Client
  Uses standard RTL System.Net.HttpClient directly (no unverified DeepBase.Net.Transport dep).
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.

  Gate 0:
  1. 复用检查：现有最近邻是 scripts/signaling_server.py（旧明文 WebRTC 原型，已升级为 v3）。
  2. 不复用理由：客户端需以标准 RTL THTTPClient 对接两阶段 DSK3 预留/发布/领取与
     G-03 严格 3 桶奇偶交替轮换信箱，并提取 serverUtcSec 发现提示。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/core/uWanRendezvousClient.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  DeepBase.Sync.WanTypes;

type
  TDsWanClaimedOffer = record
    OfferId: TBytes16;
    PairSessionId: TBytes16;
    HostPub65: TBytes65;
    ExpiresAtUtcSec: Int64;
    Candidates: TArray<TDbWanCandidate>;
    ServerUtcSec: Int64;
  end;

  TDsWanMailboxRecord = record
    BucketW: Int64;
    RecordSeq: UInt64;
    Candidates: TArray<TDbWanCandidate>;
  end;

  TDsWanRendezvousClient = class
  private
    FBaseUrl: string;
    FLastServerUtcSec: Int64;
    FPollCycle: Integer;
    function HttpJson(const AMethod, APath: string; const ABodyJson: string;
      out AStatusCode: Integer; out ARespJson: string): Boolean;
    procedure CaptureServerTime(ARespObj: TObject);
  public
    constructor Create(const ABaseUrl: string);

    function ReserveAndPublishDsk3Offer(
      const AHostPub65: TBytes65;
      const ACandidates: TArray<TDbWanCandidate>;
      out AKeyText: string;
      out APairSessionId: TBytes16;
      out APairKnockBaseKey: IDbSecretBuffer;
      out AErrorZh: string): Boolean;

    function ClaimDsk3Offer(
      const AKeyText: string;
      out AClaimed: TDsWanClaimedOffer;
      out APairKnockBaseKey: IDbSecretBuffer;
      out AErrorZh: string): Boolean;

    function PublishRotatingMailbox(
      const APairId, APublisherDevId: TBytes16;
      const APairSecret: IDbSecretBuffer;
      AUtcLocal: Int64;
      ARecordSeq: UInt64;
      const ACandidates: TArray<TDbWanCandidate>): Boolean;

    function PollPeerMailboxAlternating(
      const APairId, APeerDevId: TBytes16;
      const APairSecret: IDbSecretBuffer;
      AUtcLocal: Int64;
      AHighestSeenSeq: UInt64;
      out AOutRecord: TDsWanMailboxRecord): Boolean;

    property BaseUrl: string read FBaseUrl;
    property LastServerUtcSec: Int64 read FLastServerUtcSec;
  end;

procedure DeriveDsk3Secrets(const AKey: TDbWanDsk3Key;
  out AClaimAuthToken32: TBytes;
  out AOfferEncKey: IDbSecretBuffer;
  out APairKnockBaseKey: IDbSecretBuffer);

implementation

uses
  System.Classes,
  System.JSON,
  System.Net.HttpClient,
  System.Net.URLClient,
  System.NetEncoding,
  System.DateUtils,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Sync.WanCodec;

procedure DeriveDsk3Secrets(const AKey: TDbWanDsk3Key;
  out AClaimAuthToken32: TBytes;
  out AOfferEncKey: IDbSecretBuffer;
  out APairKnockBaseKey: IDbSecretBuffer);
var
  LSalt, LIkm: TBytes;
  LPrk: IDbSecretBuffer;
  LEmpty: array of TBytes;
begin
  SetLength(LSalt, 16);
  Move(AKey.OfferId[0], LSalt[0], 16);
  SetLength(LIkm, 16);
  Move(AKey.ClaimSecret[0], LIkm[0], 16);
  SetLength(LEmpty, 0);
  LPrk := HkdfExtractSha256IntoSecret(@LSalt[0], 16, @LIkm[0], 16);
  try
    AClaimAuthToken32 := HkdfExpandSha256Bytes(LPrk,
      EncodeHkdfInfo('dbsync-claim-auth-v3', LEmpty), 32);
    AOfferEncKey := HkdfExpandSha256IntoSecret(LPrk,
      EncodeHkdfInfo('dbsync-offer-enc-v3', LEmpty), 32);
    APairKnockBaseKey := HkdfExpandSha256IntoSecret(LPrk,
      EncodeHkdfInfo('dbsync-pair-knock-v3', LEmpty), 32);
  finally
    LPrk.Zeroize;
    SecureZeroRawMemory(@LIkm[0], Length(LIkm));
  end;
end;

function BuildOfferPlainJson(const AHostPub65: TBytes65; AExpiresUtcSec: Int64;
  const ACandidates: TArray<TDbWanCandidate>): TBytes;
var
  LObj, LC: TJSONObject;
  LArr: TJSONArray;
  LFiltered: TArray<TDbWanCandidate>;
  I: Integer;
begin
  LFiltered := TDbWanCandidatePolicy.NormalizeAndFilter(ACandidates, DB_WAN_MAX_CANDIDATES);
  LObj := TJSONObject.Create;
  LArr := TJSONArray.Create;
  try
    LObj.AddPair('pub65', BytesToHexLower(@AHostPub65[0], 65));
    LObj.AddPair('exp', TJSONNumber.Create(AExpiresUtcSec));
    for I := 0 to High(LFiltered) do
    begin
      LC := TJSONObject.Create;
      LC.AddPair('h', LFiltered[I].Host);
      LC.AddPair('p', TJSONNumber.Create(LFiltered[I].Port));
      LArr.AddElement(LC);
    end;
    LObj.AddPair('cands', LArr);
    Result := TEncoding.UTF8.GetBytes(LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

function BuildOfferAad(const AOfferId, APairSid: TBytes16): TBytes;
var
  LPfx: TBytes;
begin
  LPfx := TEncoding.ASCII.GetBytes('DBSYNC-OFFER-V3');
  SetLength(Result, Length(LPfx) + 32);
  Move(LPfx[0], Result[0], Length(LPfx));
  Move(AOfferId[0], Result[Length(LPfx)], 16);
  Move(APairSid[0], Result[Length(LPfx) + 16], 16);
end;

{ TDsWanRendezvousClient }

constructor TDsWanRendezvousClient.Create(const ABaseUrl: string);
begin
  inherited Create;
  FBaseUrl := ExcludeTrailingPathDelimiter(Trim(ABaseUrl));
  while FBaseUrl.EndsWith('/') do
    Delete(FBaseUrl, Length(FBaseUrl), 1);
  FLastServerUtcSec := 0;
  FPollCycle := 0;
end;

procedure TDsWanRendezvousClient.CaptureServerTime(ARespObj: TObject);
var
  LSec: Int64;
begin
  if not (ARespObj is TJSONObject) then Exit;
  LSec := TJSONObject(ARespObj).GetValue<Int64>('serverUtcSec', 0);
  if (LSec >= DB_WAN_SERVER_TIME_MIN) and (LSec <= DB_WAN_SERVER_TIME_MAX) then
    FLastServerUtcSec := LSec;
end;

function TDsWanRendezvousClient.HttpJson(const AMethod, APath, ABodyJson: string;
  out AStatusCode: Integer; out ARespJson: string): Boolean;
var
  LClient: THTTPClient;
  LStream: TStringStream;
  LResp: IHTTPResponse;
  LUrl: string;
begin
  Result := False;
  AStatusCode := 0;
  ARespJson := '';
  LUrl := FBaseUrl + APath;
  LClient := THTTPClient.Create;
  try
    LClient.ConnectionTimeout := 5000;
    LClient.ResponseTimeout := 8000;
    LClient.ContentType := 'application/json';
    LStream := TStringStream.Create(ABodyJson, TEncoding.UTF8);
    try
      try
        if AMethod = 'POST' then
          LResp := LClient.Post(LUrl, LStream)
        else if AMethod = 'PUT' then
          LResp := LClient.Put(LUrl, LStream)
        else
          LResp := LClient.Get(LUrl);
        AStatusCode := LResp.StatusCode;
        ARespJson := LResp.ContentAsString(TEncoding.UTF8);
        Result := True;
      except
        Result := False;
      end;
    finally
      LStream.Free;
    end;
  finally
    LClient.Free;
  end;
end;

function TDsWanRendezvousClient.ReserveAndPublishDsk3Offer(
  const AHostPub65: TBytes65;
  const ACandidates: TArray<TDbWanCandidate>;
  out AKeyText: string; out APairSessionId: TBytes16;
  out APairKnockBaseKey: IDbSecretBuffer; out AErrorZh: string): Boolean;
var
  LCode: Integer;
  LRespStr, LOfferIdHex, LReserveTok: string;
  LRespObj, LPubObj: TJSONObject;
  LOfferIdB, LRnd, LClaimAuth, LNonce, LAad, LPlain, LBlob: TBytes;
  LKey: TDbWanDsk3Key;
  LOfferEncKey: IDbSecretBuffer;
  LExp: Int64;
begin
  Result := False; AKeyText := ''; APairKnockBaseKey := nil; AErrorZh := '';
  if not HttpJson('POST', '/v3/pair/offers/reserve', '{}', LCode, LRespStr) or (LCode <> 201) then
  begin AErrorZh := '信令服务预留槽位失败。'; Exit; end;
  LRespObj := TJSONObject.ParseJSONValue(LRespStr) as TJSONObject;
  if LRespObj = nil then begin AErrorZh := '信令服务响应无法解析。'; Exit; end;
  try
    CaptureServerTime(LRespObj);
    LOfferIdHex := LRespObj.GetValue<string>('offerId', '');
    LReserveTok := LRespObj.GetValue<string>('reserveToken', '');
  finally
    LRespObj.Free;
  end;
  if (not TryHexToBytes(LOfferIdHex, LOfferIdB)) or (Length(LOfferIdB) <> 16) then
  begin AErrorZh := '信令服务返回无效 OfferId。'; Exit; end;

  Move(LOfferIdB[0], LKey.OfferId[0], 16);
  LRnd := CryptoRandomBytes(32);
  Move(LRnd[0], LKey.ClaimSecret[0], 16);
  Move(LRnd[16], APairSessionId[0], 16);
  SecureZeroRawMemory(@LRnd[0], Length(LRnd));

  DeriveDsk3Secrets(LKey, LClaimAuth, LOfferEncKey, APairKnockBaseKey);
  try
    LExp := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + DB_WAN_DSK3_TTL_SEC;
    LPlain := BuildOfferPlainJson(AHostPub65, LExp, ACandidates);
    LNonce := CryptoRandomBytes(12);
    LAad := BuildOfferAad(LKey.OfferId, APairSessionId);
    LBlob := CngAes256GcmSealWithSecret(LOfferEncKey, LNonce, LAad, LPlain);
  finally
    LOfferEncKey.Zeroize;
  end;

  LPubObj := TJSONObject.Create;
  try
    LPubObj.AddPair('reserveToken', LReserveTok);
    LPubObj.AddPair('pairSessionId', BytesToHexLower(@APairSessionId[0], 16));
    LPubObj.AddPair('claimAuthToken', BytesToHexLower(LClaimAuth));
    LPubObj.AddPair('nonceHex', BytesToHexLower(LNonce));
    LPubObj.AddPair('offerBlobB64', StringReplace(
      TNetEncoding.Base64.EncodeBytesToString(LBlob), #13#10, '', [rfReplaceAll]));
    if not HttpJson('PUT', '/v3/pair/offers/' + LOfferIdHex, LPubObj.ToJSON, LCode, LRespStr) or
       (LCode <> 200) then
    begin
      APairKnockBaseKey.Zeroize;
      APairKnockBaseKey := nil;
      AErrorZh := '信令服务发布配对信息失败。';
      Exit;
    end;
  finally
    LPubObj.Free;
    SecureZeroRawMemory(@LClaimAuth[0], Length(LClaimAuth));
  end;
  AKeyText := EncodeDsk3PairingKey(LKey);
  Result := True;
end;

function TDsWanRendezvousClient.ClaimDsk3Offer(
  const AKeyText: string;
  out AClaimed: TDsWanClaimedOffer;
  out APairKnockBaseKey: IDbSecretBuffer;
  out AErrorZh: string): Boolean;
var
  LKey: TDbWanDsk3Key;
  LClaimAuth, LNonce, LBlob, LAad, LPlain, LPubB, LJoinNonce: TBytes;
  LOfferEncKey: IDbSecretBuffer;
  LReqObj, LRespObj, LOfferObj: TJSONObject;
  LCode, I: Integer;
  LRespStr, LOfferIdHex, LPsidHex: string;
  LPsidB: TBytes;
  LArr: TJSONArray;
  LCandObj: TJSONObject;
begin
  Result := False;
  AClaimed := Default(TDsWanClaimedOffer);
  APairKnockBaseKey := nil;
  if not TryDecodeDsk3PairingKey(AKeyText, LKey, AErrorZh) then Exit;
  LOfferIdHex := BytesToHexLower(@LKey.OfferId[0], 16);
  DeriveDsk3Secrets(LKey, LClaimAuth, LOfferEncKey, APairKnockBaseKey);
  try
    LJoinNonce := CryptoRandomBytes(16);
    LReqObj := TJSONObject.Create;
    try
      LReqObj.AddPair('claimAuthToken', BytesToHexLower(LClaimAuth));
      LReqObj.AddPair('joinerClaimNonce', BytesToHexLower(LJoinNonce));
      if not HttpJson('POST', '/v3/pair/offers/' + LOfferIdHex + '/claim',
        LReqObj.ToJSON, LCode, LRespStr) or (LCode <> 200) then
      begin
        AErrorZh := Format('领取配对信息失败（状态码 %d，可能已过期或已被他人领取）。', [LCode]);
        APairKnockBaseKey.Zeroize; APairKnockBaseKey := nil;
        Exit;
      end;
    finally
      LReqObj.Free;
      SecureZeroRawMemory(@LClaimAuth[0], Length(LClaimAuth));
    end;
    LRespObj := TJSONObject.ParseJSONValue(LRespStr) as TJSONObject;
    if LRespObj = nil then
    begin AErrorZh := '信令响应解析失败。'; APairKnockBaseKey.Zeroize; APairKnockBaseKey := nil; Exit; end;
    try
      CaptureServerTime(LRespObj);
      AClaimed.ServerUtcSec := FLastServerUtcSec;
      LPsidHex := LRespObj.GetValue<string>('pairSessionId', '');
      if (not TryHexToBytes(LPsidHex, LPsidB)) or (Length(LPsidB) <> 16) then
      begin AErrorZh := '无效配对会话编号。'; APairKnockBaseKey.Zeroize; APairKnockBaseKey := nil; Exit; end;
      Move(LPsidB[0], AClaimed.PairSessionId[0], 16);
      AClaimed.OfferId := LKey.OfferId;
      TryHexToBytes(LRespObj.GetValue<string>('nonceHex', ''), LNonce);
      LBlob := TNetEncoding.Base64.DecodeStringToBytes(LRespObj.GetValue<string>('offerBlobB64', ''));
    finally
      LRespObj.Free;
    end;
    LAad := BuildOfferAad(LKey.OfferId, AClaimed.PairSessionId);
    LPlain := CngAes256GcmOpenWithSecret(LOfferEncKey, LNonce, LAad, LBlob);
    LOfferObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPlain)) as TJSONObject;
    if LOfferObj = nil then
    begin AErrorZh := '配对载荷解密后无效。'; APairKnockBaseKey.Zeroize; APairKnockBaseKey := nil; Exit; end;
    try
      if not TryHexToBytes(LOfferObj.GetValue<string>('pub65', ''), LPubB) or (Length(LPubB) <> 65) then
      begin AErrorZh := '对方公钥格式无效。'; APairKnockBaseKey.Zeroize; APairKnockBaseKey := nil; Exit; end;
      Move(LPubB[0], AClaimed.HostPub65[0], 65);
      AClaimed.ExpiresAtUtcSec := LOfferObj.GetValue<Int64>('exp', 0);
      if LOfferObj.TryGetValue<TJSONArray>('cands', LArr) then
      begin
        SetLength(AClaimed.Candidates, LArr.Count);
        for I := 0 to LArr.Count - 1 do
        begin
          LCandObj := LArr.Items[I] as TJSONObject;
          AClaimed.Candidates[I].Host := LCandObj.GetValue<string>('h', '');
          AClaimed.Candidates[I].Port := Word(LCandObj.GetValue<Integer>('p', 0));
        end;
        AClaimed.Candidates := TDbWanCandidatePolicy.NormalizeAndFilter(AClaimed.Candidates);
      end;
    finally
      LOfferObj.Free;
    end;
    Result := True;
  finally
    LOfferEncKey.Zeroize;
  end;
end;

function DeriveRvEncKey(const APairSecret: IDbSecretBuffer;
  const APublisherDevId: TBytes16; ABucketW: Int64): IDbSecretBuffer;
var
  LSalt: TBytes;
  LEmpty: array of TBytes;
  LPrk: IDbSecretBuffer;
begin
  SetLength(LSalt, 24);
  WriteInt64BE(LSalt, 0, ABucketW);
  Move(APublisherDevId[0], LSalt[8], 16);
  SetLength(LEmpty, 0);
  LPrk := HkdfExtractSha256IntoSecret(@LSalt[0], 24, APairSecret.DataPtr, APairSecret.Size);
  try
    Result := HkdfExpandSha256IntoSecret(LPrk, EncodeHkdfInfo('dbsync-rv-enc-v3', LEmpty), 32);
  finally
    LPrk.Zeroize;
  end;
end;

function TDsWanRendezvousClient.PublishRotatingMailbox(
  const APairId, APublisherDevId: TBytes16;
  const APairSecret: IDbSecretBuffer;
  AUtcLocal: Int64; ARecordSeq: UInt64;
  const ACandidates: TArray<TDbWanCandidate>): Boolean;
var
  LWLocal, LWHint: Int64;
  LBuckets: array[0..1] of Int64;
  LCount, I, J, LCode: Integer;
  LSlotIn, LAad, LPlain, LNonce, LBlob: TBytes;
  LSlotMac: TBytes32;
  LMailboxId, LRespStr: string;
  LEncKey: IDbSecretBuffer;
  LObj, LBody, LC: TJSONObject;
  LArr: TJSONArray;
  LFiltered: TArray<TDbWanCandidate>;
begin
  Result := False;
  LFiltered := TDbWanCandidatePolicy.NormalizeAndFilter(ACandidates, 6);
  LWLocal := ComputeMailboxBucket(AUtcLocal);
  LBuckets[0] := LWLocal;
  LCount := 1;
  if (FLastServerUtcSec >= DB_WAN_SERVER_TIME_MIN) and (FLastServerUtcSec <= DB_WAN_SERVER_TIME_MAX) then
  begin
    LWHint := ComputeMailboxBucket(FLastServerUtcSec);
    if LWHint <> LWLocal then
    begin LBuckets[1] := LWHint; LCount := 2; end;
  end;
  for I := 0 to LCount - 1 do
  begin
    LSlotIn := EncodeMailboxSlotInput(APublisherDevId, LBuckets[I]);
    LSlotMac := CngHmacSha256(APairSecret.DataPtr, APairSecret.Size, @LSlotIn[0], Length(LSlotIn));
    LMailboxId := BytesToHexLower(@LSlotMac[0], 32);
    LAad := EncodeMailboxAad(APairId, APublisherDevId, LBuckets[I]);
    LObj := TJSONObject.Create;
    LArr := TJSONArray.Create;
    try
      LObj.AddPair('w', TJSONNumber.Create(LBuckets[I]));
      LObj.AddPair('seq', UIntToStr(ARecordSeq));
      LObj.AddPair('pairId', BytesToHexLower(@APairId[0], 16));
      for J := 0 to High(LFiltered) do
      begin
        LC := TJSONObject.Create;
        LC.AddPair('h', LFiltered[J].Host);
        LC.AddPair('p', TJSONNumber.Create(LFiltered[J].Port));
        LArr.AddElement(LC);
      end;
      LObj.AddPair('cands', LArr);
      LPlain := TEncoding.UTF8.GetBytes(LObj.ToJSON);
    finally
      LObj.Free;
    end;
    LEncKey := DeriveRvEncKey(APairSecret, APublisherDevId, LBuckets[I]);
    try
      LNonce := CryptoRandomBytes(12);
      LBlob := CngAes256GcmSealWithSecret(LEncKey, LNonce, LAad, LPlain);
    finally
      LEncKey.Zeroize;
    end;
    LBody := TJSONObject.Create;
    try
      LBody.AddPair('blobB64', StringReplace(
        TNetEncoding.Base64.EncodeBytesToString(Concat(LNonce, LBlob)), #13#10, '', [rfReplaceAll]));
      if HttpJson('PUT', '/v3/rv/mailbox/' + LMailboxId, LBody.ToJSON, LCode, LRespStr) and
         (LCode = 200) then
      begin
        var LRO := TJSONObject.ParseJSONValue(LRespStr) as TJSONObject;
        if LRO <> nil then
        try CaptureServerTime(LRO); finally LRO.Free; end;
        Result := True;
      end;
    finally
      LBody.Free;
    end;
  end;
end;

function TDsWanRendezvousClient.PollPeerMailboxAlternating(
  const APairId, APeerDevId: TBytes16;
  const APairSecret: IDbSecretBuffer;
  AUtcLocal: Int64; AHighestSeenSeq: UInt64;
  out AOutRecord: TDsWanMailboxRecord): Boolean;
var
  LBuckets: TArray<Int64>;
  LIds: array[0..2] of string;
  LSlotIn, LAad, LRaw, LNonce, LCipher, LPlain: TBytes;
  LSlotMac: TBytes32;
  LReq, LResp, LRecObj, LInner, LCandObj: TJSONObject;
  LRecArr, LCArr: TJSONArray;
  I, J, K, LCode: Integer;
  LRespStr, LMid: string;
  LEncKey: IDbSecretBuffer;
  LSeq: UInt64;
  LBW: Int64;
begin
  Result := False;
  AOutRecord := Default(TDsWanMailboxRecord);
  // G-03 strict 3-bucket even/odd alternation between W_hint and W_local
  LBuckets := ComputeAlternatingPollBuckets(AUtcLocal, FLastServerUtcSec, FPollCycle);
  Inc(FPollCycle);
  LReq := TJSONObject.Create;
  var LIdArr := TJSONArray.Create;
  try
    for I := 0 to High(LBuckets) do
    begin
      LSlotIn := EncodeMailboxSlotInput(APeerDevId, LBuckets[I]);
      LSlotMac := CngHmacSha256(APairSecret.DataPtr, APairSecret.Size, @LSlotIn[0], Length(LSlotIn));
      LIds[I] := BytesToHexLower(@LSlotMac[0], 32);
      LIdArr.Add(LIds[I]);
    end;
    LReq.AddPair('mailboxIds', LIdArr);
    if not HttpJson('POST', '/v3/rv/mailbox/query', LReq.ToJSON, LCode, LRespStr) or (LCode <> 200) then
      Exit;
  finally
    LReq.Free;
  end;
  LResp := TJSONObject.ParseJSONValue(LRespStr) as TJSONObject;
  if LResp = nil then Exit;
  try
    CaptureServerTime(LResp);
    if not LResp.TryGetValue<TJSONArray>('records', LRecArr) then Exit;
    for I := 0 to LRecArr.Count - 1 do
    begin
      LRecObj := LRecArr.Items[I] as TJSONObject;
      if LRecObj = nil then Continue;
      LMid := LRecObj.GetValue<string>('mailboxId', '');
      LBW := 0;
      for J := 0 to 2 do
        if SameText(LIds[J], LMid) then begin LBW := LBuckets[J]; Break; end;
      if LBW = 0 then Continue;
      LRaw := TNetEncoding.Base64.DecodeStringToBytes(LRecObj.GetValue<string>('blobB64', ''));
      if Length(LRaw) < 28 then Continue;
      LNonce := Copy(LRaw, 0, 12);
      LCipher := Copy(LRaw, 12, Length(LRaw) - 12);
      LAad := EncodeMailboxAad(APairId, APeerDevId, LBW);
      LEncKey := DeriveRvEncKey(APairSecret, APeerDevId, LBW);
      try
        try
          LPlain := CngAes256GcmOpenWithSecret(LEncKey, LNonce, LAad, LCipher);
        except
          Continue;
        end;
      finally
        LEncKey.Zeroize;
      end;
      LInner := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPlain)) as TJSONObject;
      if LInner = nil then Continue;
      try
        if LInner.GetValue<Int64>('w', -1) <> LBW then Continue;
        if not SameText(LInner.GetValue<string>('pairId', ''), BytesToHexLower(@APairId[0], 16)) then Continue;
        LSeq := StrToUInt64Def(LInner.GetValue<string>('seq', '0'), 0);
        if LSeq < AHighestSeenSeq then Continue;
        AOutRecord.BucketW := LBW;
        AOutRecord.RecordSeq := LSeq;
        if LInner.TryGetValue<TJSONArray>('cands', LCArr) then
        begin
          SetLength(AOutRecord.Candidates, LCArr.Count);
          for K := 0 to LCArr.Count - 1 do
          begin
            LCandObj := LCArr.Items[K] as TJSONObject;
            AOutRecord.Candidates[K].Host := LCandObj.GetValue<string>('h', '');
            AOutRecord.Candidates[K].Port := Word(LCandObj.GetValue<Integer>('p', 0));
          end;
          AOutRecord.Candidates := TDbWanCandidatePolicy.NormalizeAndFilter(AOutRecord.Candidates, 6);
        end;
        Exit(True);
      finally
        LInner.Free;
      end;
    end;
  finally
    LResp.Free;
  end;
end;

end.
