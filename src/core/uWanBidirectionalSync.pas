unit uWanBidirectionalSync;

{*******************************************************************************
  uWanBidirectionalSync - Pure-RTL Bidirectional WAN v3.1 Pull + Push Engine
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC.*, or Data.DB dependency.
  Strictly uses documented DBW3 frames: $10 HEAD, $11 DELTA, $12 PAGE (<=128KiB),
  $13 QUERY_CHUNKS_PRESENCE (presence bitmap or getChunk binary payload), $14 CHUNK_DATA,
  $15/$16 SMALL_FILE_PACK/ACK, $17 COMMIT_FILE_IF_MATCH (op=upsert|delete|rename),
  $18 ABORT, $19 KEEP_ALIVE, $1A CANCEL, $20 RPC_RESPONSE, $FF CLOSE_FINAL.

  Gate 0:
  1. 复用检查：现有最近邻是 DeepBase/Features/DeepBase.Sync.WanTransport.pas:ServeSyncFramesUntilClose / RunGenerationUploadSync。
  2. 不复用理由：WanTransport 仅覆盖单向推送服务端与上传回路；双向拉取、分页清单、断点续传下载、删除/重命名条件传播与双端基线收敛属 DeepSync 编排层职责，且不得修改并行任务锁定的 DeepBase 单元。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 src（src/core/uWanBidirectionalSync.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes,
  DeepBase.Sync.WanManifest,
  DeepBase.Sync.WanTransport;

type
  TDsWanBidirSyncReport = record
    FilesPulled: Integer;
    FilesPushed: Integer;
    FilesDeletedLocal: Integer;
    FilesDeletedRemote: Integer;
    FilesRenamedLocal: Integer;
    FilesRenamedRemote: Integer;
    ConflictsKeptBoth: Integer;
    ChunksResumed: Integer;
    FilesDeferredHot: Integer;
    DeferredHotRelPaths: TArray<string>;
    ConflictedRelPaths: TArray<string>;
    BytesPulled: Int64;
    BytesPushed: Int64;
  end;

procedure ServeBidirectionalWanFrames(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  AUtcNowFileTime100ns: Int64 = 0; ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS;
  ATimeoutMs: Integer = 30000);

function RunBidirectionalWanSync(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  const APairIdHex, ALocalDevHex, APeerDevHex: string; out AReport: TDsWanBidirSyncReport;
  AUtcNowFileTime100ns: Int64 = 0; ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS;
  ATimeoutMs: Integer = 30000; const AOnAfterPullChunk: TProc<string, Integer> = nil): Boolean;

implementation

uses
  System.Classes, System.IOUtils, System.JSON, System.Generics.Collections,
  System.Hash, System.NetEncoding, System.Math,
  DeepBase.Sync.WanCodec, DeepBase.Sync.Engine;

type
  TPeerBaselineState = record
    RemoteGen: UInt64;
    RemoteManifestHash: string;
    Entries: TArray<TDbSyncFileEntry>;
  end;
  TRemoteManifestItem = record
    Entry: TDbSyncFileEntry;
    IsHot: Boolean;
  end;

function RelToFullPath(const ARootDir, ARelPath: string): string;
begin Result := TPath.Combine(ARootDir, StringReplace(ARelPath, '/', PathDelim, [rfReplaceAll])); end;

function IsValidHexLen(const S: string; AMinLen, AMaxLen: Integer): Boolean;
var
  I: Integer;
  C: Char;
begin
  if (Length(S) < AMinLen) or (Length(S) > AMaxLen) then
    Exit(False);
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if not (((C >= '0') and (C <= '9')) or ((C >= 'a') and (C <= 'f')) or ((C >= 'A') and (C <= 'F'))) then
      Exit(False);
  end;
  Result := True;
end;

function ShortGuidHex(ALen: Integer): string;
begin Result := LowerCase(Copy(StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]), 2, ALen)); end;

function PeerBaselinePath(const ARootDir, APeerDevHex: string): string;
var
  LPeerHex: string;
begin
  LPeerHex := LowerCase(Trim(APeerDevHex));
  if not IsValidHexLen(LPeerHex, 16, 64) then
    raise EDbWanProtocolException.Create('Invalid PeerDeviceIdHex');
  Result := TPath.Combine(ARootDir, '.dbsync.wanpeer.' + LPeerHex + '.json');
end;

function MakeDeletedEntry(const ARelPath: string): TDbSyncFileEntry;
begin Result := Default(TDbSyncFileEntry); Result.RelPath := ARelPath; Result.Deleted := True; end;

procedure WriteTextAtomicRtl(const ATargetPath, AContent: string);
var
  LDir, LTmp: string;
  LBytes: TBytes;
  LFS: TFileStream;
begin
  LDir := TPath.GetDirectoryName(ATargetPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then TDirectory.CreateDirectory(LDir);
  LTmp := ATargetPath + '.tmp.' + ShortGuidHex(12);
  LBytes := TEncoding.UTF8.GetBytes(AContent);
  try
    LFS := TFileStream.Create(LTmp, fmCreate or fmShareExclusive);
    try if Length(LBytes) > 0 then LFS.WriteBuffer(LBytes[0], Length(LBytes)); finally LFS.Free; end;
    if TFile.Exists(ATargetPath) then TFile.Delete(ATargetPath);
    TFile.Move(LTmp, ATargetPath);
  except
    if TFile.Exists(LTmp) then try TFile.Delete(LTmp); except end;
    raise;
  end;
end;

procedure LoadPeerBaseline(const ARootDir, APeerDevHex: string; out AState: TPeerBaselineState);
var
  LPath: string;
  LObj: TJSONObject;
  LArr: TJSONArray;
begin
  AState := Default(TPeerBaselineState);
  LPath := PeerBaselinePath(ARootDir, APeerDevHex);
  if not TFile.Exists(LPath) then Exit;
  try
    LObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(LPath, TEncoding.UTF8)) as TJSONObject;
    if LObj = nil then Exit;
    try
      if LObj.GetValue<Integer>('v', 0) <> 1 then Exit;
      AState.RemoteGen := StrToUInt64Def(LObj.GetValue<string>('remoteGen', '0'), 0);
      AState.RemoteManifestHash := LObj.GetValue<string>('remoteHash', '');
      if LObj.TryGetValue<TJSONArray>('entries', LArr) then
        AState.Entries := SyncEntriesArrayFromJson(LArr);
    finally
      LObj.Free;
    end;
  except
    AState := Default(TPeerBaselineState);
  end;
end;

procedure SavePeerBaseline(const ARootDir, APeerDevHex: string; const AState: TPeerBaselineState);
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('v', TJSONNumber.Create(1)); LObj.AddPair('peerDev', LowerCase(Trim(APeerDevHex)));
    LObj.AddPair('remoteGen', UIntToStr(AState.RemoteGen)); LObj.AddPair('remoteHash', AState.RemoteManifestHash);
    LObj.AddPair('entries', SyncEntriesArrayToJson(AState.Entries));
    WriteTextAtomicRtl(PeerBaselinePath(ARootDir, APeerDevHex), LObj.ToJSON);
  finally LObj.Free; end;
end;

function Sha256BytesHex(const AData: TBytes): string;
var LHash: THashSHA2;
begin
  LHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(AData) > 0 then LHash.Update(AData[0], Length(AData));
  Result := LowerCase(LHash.HashAsString);
end;

function HashFileWholeShaRtl(const AFullPath: string): string;
var
  LFS: TFileStream; LHash: THashSHA2; LBuf: TBytes; LRead: Integer;
begin
  LHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  LFS := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(LBuf, 65536);
    repeat LRead := LFS.Read(LBuf[0], Length(LBuf)); if LRead > 0 then LHash.Update(LBuf[0], LRead); until LRead = 0;
    Result := LowerCase(LHash.HashAsString);
  finally LFS.Free; end;
end;

function ComputeManifestHash(const AEntries: TArray<TDbSyncFileEntry>): string;
var
  LKeys: TList<string>;
  LSB: TStringBuilder;
  I: Integer;
begin
  LKeys := TList<string>.Create;
  LSB := TStringBuilder.Create;
  try
    for I := 0 to High(AEntries) do
      if not AEntries[I].Deleted then
        LKeys.Add(AEntries[I].RelPath + '|' + IntToStr(AEntries[I].Size) + '|' +
          LowerCase(AEntries[I].WholeSha256));
    LKeys.Sort;
    for I := 0 to LKeys.Count - 1 do LSB.Append(LKeys[I]).Append(#10);
    Result := LowerCase(THashSHA2.GetHashString(LSB.ToString, THashSHA2.TSHA2Version.SHA256));
  finally
    LSB.Free;
    LKeys.Free;
  end;
end;

procedure ScanStoreLiveManifest(AStore: TDbWanManifestStore;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer;
  out AItems: TArray<TRemoteManifestItem>; out ATotalBytes: Int64; out AManifestHash: string);
var
  LEngine: TDbSyncEngine;
  LScanned, LEntriesOnly: TArray<TDbSyncFileEntry>;
  LList: TList<TRemoteManifestItem>;
  LItem: TRemoteManifestItem;
  LNorm: string;
  I: Integer;
begin
  ATotalBytes := 0;
  LEngine := TDbSyncEngine.Create(Max(DB_SYNC_MIN_CHUNK_SIZE, AStore.GetHead.ChunkSize));
  LList := TList<TRemoteManifestItem>.Create;
  try
    LScanned := LEngine.ScanDirectory(AStore.RootDir, nil);
    for I := 0 to High(LScanned) do
    begin
      if not IsSafeWanRelativePath(LScanned[I].RelPath, LNorm) then Continue;
      LScanned[I].RelPath := LNorm;
      LItem.Entry := LScanned[I];
      LItem.IsHot := IsPathWithinHotFileCoolOff(RelToFullPath(AStore.RootDir, LNorm),
        AUtcNowFileTime100ns, ACoolOffMs);
      LList.Add(LItem);
      Inc(ATotalBytes, LItem.Entry.Size);
    end;
    AItems := LList.ToArray;
    SetLength(LEntriesOnly, Length(AItems));
    for I := 0 to High(AItems) do LEntriesOnly[I] := AItems[I].Entry;
    AManifestHash := ComputeManifestHash(LEntriesOnly);
  finally
    LList.Free;
    LEngine.Free;
  end;
end;

function MoveFileCaseSafeRtl(const ARootDir, AOldRel, ANewRel: string): Boolean;
var
  LOldFull, LNewFull, LNewDir, LTmp: string;
begin
  LOldFull := RelToFullPath(ARootDir, AOldRel);
  LNewFull := RelToFullPath(ARootDir, ANewRel);
  EnsureNoReparsePointUnderRoot(ARootDir, LOldFull);
  EnsureNoReparsePointUnderRoot(ARootDir, LNewFull);
  if not TFile.Exists(LOldFull) then Exit(False);
  LNewDir := TPath.GetDirectoryName(LNewFull);
  if (LNewDir <> '') and (not TDirectory.Exists(LNewDir)) then TDirectory.CreateDirectory(LNewDir);
  if AreWindowsPathsEquivalent(ARootDir, AOldRel, ANewRel) then
  begin
    LTmp := TPath.Combine(LNewDir, '.dbsync.mv.' + ShortGuidHex(10) + '.tmp');
    TFile.Move(LOldFull, LTmp);
    try
      TFile.Move(LTmp, LNewFull);
    except
      if TFile.Exists(LTmp) and (not TFile.Exists(LOldFull)) then TFile.Move(LTmp, LOldFull);
      raise;
    end;
  end
  else
  begin
    if TFile.Exists(LNewFull) then Exit(False);
    TFile.Move(LOldFull, LNewFull);
  end;
  Result := True;
end;

function EncodeChunkRpcResponse(const AMetaJson: string; const AChunkBytes: TBytes): TBytes;
var LMetaB: TBytes;
begin
  LMetaB := TEncoding.UTF8.GetBytes(AMetaJson);
  SetLength(Result, 5 + Length(LMetaB) + Length(AChunkBytes)); Result[0] := 1;
  WriteUInt32BE(Result, 1, Cardinal(Length(LMetaB)));
  if Length(LMetaB) > 0 then Move(LMetaB[0], Result[5], Length(LMetaB));
  if Length(AChunkBytes) > 0 then Move(AChunkBytes[0], Result[5 + Length(LMetaB)], Length(AChunkBytes));
end;

function EncodeErrorRpcResponse(const AErrJson: string): TBytes;
var LBytes: TBytes;
begin
  LBytes := TEncoding.UTF8.GetBytes(AErrJson);
  SetLength(Result, 1 + Length(LBytes)); Result[0] := 0;
  if Length(LBytes) > 0 then Move(LBytes[0], Result[1], Length(LBytes));
end;

function ParseBytes16FromHex(const AHex: string): TBytes16;
var LB: TBytes;
begin
  Result := Default(TBytes16);
  if TryHexToBytes(AHex, LB) and (Length(LB) >= 16) then Move(LB[0], Result[0], 16);
end;

function ListContainsText(AList: TList<string>; const AValue: string): Boolean;
var I: Integer;
begin
  for I := 0 to AList.Count - 1 do if SameText(AList[I], AValue) then Exit(True);
  Result := False;
end;

procedure AddUniqueStr(AList: TList<string>; const AValue: string);
begin if not ListContainsText(AList, AValue) then AList.Add(AValue); end;

procedure ServeManifestPage(ASession: TDbWanSession; AReqId: Cardinal;
  const AReqBytes: TBytes; const AItems: TArray<TRemoteManifestItem>; ATimeoutMs: Integer);
var
  LReqObj, LRspObj, LEntryObj: TJSONObject;
  LArr: TJSONArray;
  LOffset, LLimit, LIdx, LSizeEst, LEntryLen: Integer;
  LPair: TJSONPair;
begin
  LOffset := 0; LLimit := 128;
  LReqObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(AReqBytes)) as TJSONObject;
  if LReqObj <> nil then
  try
    LOffset := Max(0, LReqObj.GetValue<Integer>('offset', 0));
    LLimit := EnsureRange(LReqObj.GetValue<Integer>('limit', 128), 1, 512);
  finally
    LReqObj.Free;
  end;
  LRspObj := TJSONObject.Create;
  LArr := TJSONArray.Create;
  try
    LIdx := LOffset; LSizeEst := 128;
    while (LIdx < Length(AItems)) and (LArr.Count < LLimit) do
    begin
      LEntryObj := AItems[LIdx].Entry.ToJsonObject;
      LEntryObj.AddPair('hot', TJSONBool.Create(AItems[LIdx].IsHot));
      LEntryLen := Length(TEncoding.UTF8.GetBytes(LEntryObj.ToJSON));
      if LEntryLen > DB_WAN_MAX_MANIFEST_PAGE_BYTES - 256 then
      begin
        LPair := LEntryObj.RemovePair('chunks');
        LPair.Free;
        LEntryObj.AddPair('chunks', TJSONArray.Create);
        LEntryObj.AddPair('chunksOmitted', TJSONBool.Create(True));
        LEntryLen := Length(TEncoding.UTF8.GetBytes(LEntryObj.ToJSON));
      end;
      if (LArr.Count > 0) and (LSizeEst + LEntryLen + 2 > DB_WAN_MAX_MANIFEST_PAGE_BYTES) then
      begin LEntryObj.Free; Break; end;
      Inc(LSizeEst, LEntryLen + 2);
      LArr.AddElement(LEntryObj);
      Inc(LIdx);
    end;
    LRspObj.AddPair('offset', TJSONNumber.Create(LOffset));
    LRspObj.AddPair('nextOffset', TJSONNumber.Create(LIdx));
    LRspObj.AddPair('total', TJSONNumber.Create(Length(AItems)));
    LRspObj.AddPair('hasMore', TJSONBool.Create(LIdx < Length(AItems)));
    LRspObj.AddPair('items', LArr);
    LArr := nil;
    ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, TEncoding.UTF8.GetBytes(LRspObj.ToJSON), ATimeoutMs);
  finally
    LArr.Free;
    LRspObj.Free;
  end;
end;

procedure ServeQueryOrChunk(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  AReqId: Cardinal; const AReqBytes: TBytes;
  AUtcNowFileTime100ns: Int64; ACoolOffMs, ATimeoutMs: Integer);
var
  LReqObj, LMetaObj: TJSONObject;
  LOp, LRel, LNorm, LFull, LExpSha, LGotSha: string;
  LChunkIdx, LChunkSize, I: Integer;
  LChunkOffset: Int64;
  LChunkBytes, LBitmap: TBytes;
  LHashesArr: TJSONArray;
  LHashes: TArray<string>;
  LWhole: string;
  LChunks: TArray<TDbSyncChunkInfo>;
  LFileSize: Int64;
  LMetaEntry: TDbSyncFileEntry;
begin
  LReqObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(AReqBytes)) as TJSONObject;
  if LReqObj = nil then
  begin
    ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId,
      EncodeErrorRpcResponse('{"ok":false,"error":"bad_json"}'), ATimeoutMs);
    Exit;
  end;
  try
    LOp := LReqObj.GetValue<string>('op', 'getChunk');
    if SameText(LOp, 'presence') then
    begin
      SetLength(LHashes, 0);
      if LReqObj.TryGetValue<TJSONArray>('hashes', LHashesArr) then
      begin
        SetLength(LHashes, Min(LHashesArr.Count, DB_WAN_MAX_QUERY_HASHES));
        for I := 0 to High(LHashes) do LHashes[I] := LHashesArr.Items[I].Value;
      end;
      LBitmap := BuildQueryChunksPresenceBitmap(LHashes, function(ASha: string): Boolean begin Result := False; end);
      ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, LBitmap, ATimeoutMs);
      Exit;
    end;
    if SameText(LOp, 'getChunksMeta') then
    begin
      LRel := LReqObj.GetValue<string>('relPath', '');
      if not IsSafeWanRelativePath(LRel, LNorm) then
      begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"path_rejected"}'), ATimeoutMs); Exit; end;
      LFull := RelToFullPath(AStore.RootDir, LNorm);
      try EnsureNoReparsePointUnderRoot(AStore.RootDir, LFull); except
        ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"path_rejected"}'), ATimeoutMs); Exit;
      end;
      if not TFile.Exists(LFull) then
      begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"missing"}'), ATimeoutMs); Exit; end;
      if IsPathWithinHotFileCoolOff(LFull, AUtcNowFileTime100ns, ACoolOffMs) then
      begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"hot":true}'), ATimeoutMs); Exit; end;
      try
        LFileSize := HashFileChunked(LFull, Max(DB_SYNC_MIN_CHUNK_SIZE, AStore.GetHead.ChunkSize), LWhole, LChunks);
      except
        ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"changed":true}'), ATimeoutMs); Exit;
      end;
      LMetaEntry := Default(TDbSyncFileEntry);
      LMetaEntry.RelPath := LNorm;
      LMetaEntry.Size := LFileSize;
      LMetaEntry.WholeSha256 := LWhole;
      LMetaEntry.Chunks := LChunks;
      LMetaObj := LMetaEntry.ToJsonObject;
      try
        LMetaObj.AddPair('ok', TJSONBool.Create(True));
        ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, TEncoding.UTF8.GetBytes(LMetaObj.ToJSON), ATimeoutMs);
      finally
        LMetaObj.Free;
      end;
      Exit;
    end;
    LRel := LReqObj.GetValue<string>('relPath', '');
    LChunkIdx := LReqObj.GetValue<Integer>('index', 0);
    LChunkOffset := LReqObj.GetValue<Int64>('offset', 0);
    LChunkSize := LReqObj.GetValue<Integer>('size', 0);
    LExpSha := LowerCase(LReqObj.GetValue<string>('expectedSha', ''));
  finally
    LReqObj.Free;
  end;
  if (not IsSafeWanRelativePath(LRel, LNorm)) or (LChunkOffset < 0) or
     (LChunkSize < 0) or (LChunkSize > DB_WAN_LARGE_CHUNK_SIZE) then
  begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"path_rejected"}'), ATimeoutMs); Exit; end;
  LFull := RelToFullPath(AStore.RootDir, LNorm);
  try EnsureNoReparsePointUnderRoot(AStore.RootDir, LFull); except
    ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"path_rejected"}'), ATimeoutMs); Exit;
  end;
  if not TFile.Exists(LFull) then
  begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"error":"missing"}'), ATimeoutMs); Exit; end;
  if IsPathWithinHotFileCoolOff(LFull, AUtcNowFileTime100ns, ACoolOffMs) then
  begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"hot":true}'), ATimeoutMs); Exit; end;
  try LChunkBytes := ReadFileChunkBytes(LFull, LChunkOffset, LChunkSize); except
    ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"changed":true}'), ATimeoutMs); Exit;
  end;
  LGotSha := Sha256BytesHex(LChunkBytes);
  if (LExpSha <> '') and (not SameText(LGotSha, LExpSha)) then
  begin ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeErrorRpcResponse('{"ok":false,"changed":true}'), ATimeoutMs); Exit; end;
  LMetaObj := TJSONObject.Create;
  try
    LMetaObj.AddPair('ok', TJSONBool.Create(True)); LMetaObj.AddPair('index', TJSONNumber.Create(LChunkIdx));
    LMetaObj.AddPair('offset', TJSONNumber.Create(LChunkOffset)); LMetaObj.AddPair('size', TJSONNumber.Create(Length(LChunkBytes)));
    LMetaObj.AddPair('sha256', LGotSha);
    ASession.SendFrame(DBW3_FT_RPC_RESPONSE, AReqId, EncodeChunkRpcResponse(LMetaObj.ToJSON, LChunkBytes), ATimeoutMs);
  finally LMetaObj.Free; end;
end;

function HandleServerDeleteOp(AStore: TDbWanManifestStore; const ARelPath, ABaseSha: string;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): TDbWanCommitResult;
var
  LNorm, LFull, LCurSha: string;
begin
  if not IsSafeWanRelativePath(ARelPath, LNorm) then Exit(wcrPathRejected);
  LFull := RelToFullPath(AStore.RootDir, LNorm);
  try EnsureNoReparsePointUnderRoot(AStore.RootDir, LFull); except Exit(wcrPathRejected); end;
  if not TFile.Exists(LFull) then
  begin AStore.AppendChange(topDelete, LNorm, MakeDeletedEntry(LNorm), ABaseSha); Exit(wcrAlreadyMatched); end;
  if IsPathWithinHotFileCoolOff(LFull, AUtcNowFileTime100ns, ACoolOffMs) then Exit(wcrTargetChanged);
  LCurSha := HashFileWholeShaRtl(LFull);
  if (ABaseSha <> '') and (not SameText(LCurSha, ABaseSha)) then Exit(wcrConflict);
  try TFile.Delete(LFull); except Exit(wcrTargetLocked); end;
  AStore.AppendChange(topDelete, LNorm, MakeDeletedEntry(LNorm), LCurSha);
  Result := wcrCommitted;
end;

function HandleServerRenameOp(AStore: TDbWanManifestStore; const AOldRel, ANewRel, ABaseSha: string;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): TDbWanCommitResult;
var
  LOldNorm, LNewNorm, LOldFull, LNewFull, LCurSha, LWhole: string;
  LNewEntry: TDbSyncFileEntry;
  LChunks: TArray<TDbSyncChunkInfo>;
begin
  if (not IsSafeWanRelativePath(AOldRel, LOldNorm)) or (not IsSafeWanRelativePath(ANewRel, LNewNorm)) then
    Exit(wcrPathRejected);
  LOldFull := RelToFullPath(AStore.RootDir, LOldNorm);
  LNewFull := RelToFullPath(AStore.RootDir, LNewNorm);
  try
    EnsureNoReparsePointUnderRoot(AStore.RootDir, LOldFull);
    EnsureNoReparsePointUnderRoot(AStore.RootDir, LNewFull);
  except Exit(wcrPathRejected); end;
  if not TFile.Exists(LOldFull) then
  begin
    if TFile.Exists(LNewFull) and (ABaseSha <> '') and SameText(HashFileWholeShaRtl(LNewFull), ABaseSha) then
      Exit(wcrAlreadyMatched);
    Exit(wcrTargetChanged);
  end;
  if IsPathWithinHotFileCoolOff(LOldFull, AUtcNowFileTime100ns, ACoolOffMs) then Exit(wcrTargetChanged);
  LCurSha := HashFileWholeShaRtl(LOldFull);
  if (ABaseSha <> '') and (not SameText(LCurSha, ABaseSha)) then Exit(wcrConflict);
  if TFile.Exists(LNewFull) and (not AreWindowsPathsEquivalent(AStore.RootDir, LOldNorm, LNewNorm)) then
    Exit(wcrConflict);
  try
    if not MoveFileCaseSafeRtl(AStore.RootDir, LOldNorm, LNewNorm) then Exit(wcrTargetChanged);
  except Exit(wcrTargetLocked); end;
  LNewEntry := Default(TDbSyncFileEntry);
  LNewEntry.RelPath := LNewNorm;
  LNewEntry.Size := HashFileChunked(LNewFull, Max(DB_SYNC_MIN_CHUNK_SIZE, AStore.GetHead.ChunkSize), LWhole, LChunks);
  LNewEntry.WholeSha256 := LWhole;
  LNewEntry.Chunks := LChunks;
  AStore.AppendChange(topRenameFrom, LOldNorm, LNewEntry, LCurSha, LNewNorm);
  AStore.AppendChange(topUpsert, LNewNorm, LNewEntry);
  Result := wcrCommitted;
end;

procedure ServeBidirectionalWanFrames(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  AUtcNowFileTime100ns: Int64; ACoolOffMs, ATimeoutMs: Integer);
const
  MAX_UPLOAD_FILE_BYTES = Int64(16) * 1024 * 1024 * 1024;
var
  LParts: TDictionary<Cardinal, string>;
  LType: Byte;
  LReqId: Cardinal;
  LPayload, LPackAck: TBytes;
  LOffset, LLiveBytes: Int64;
  LDataLen, I: Integer;
  LPartPath, LRelPath, LOldRel, LNewRel, LBaseSha, LOp, LDetail, LPackId, LPackErr, LLiveHash: string;
  LBaseGen: UInt64;
  LFS: TFileStream;
  LObj, LEntryObj, LRspObj: TJSONObject;
  LArr: TJSONArray;
  LEntry: TDbSyncFileEntry;
  LCommitRes: TDbWanCommitResult;
  LPackEntries: TArray<TDbWanSmallPackEntry>;
  LPackRes: TArray<TDbWanPackFileResult>;
  LLiveItems: TArray<TRemoteManifestItem>;
  LHead: TDbWanManifestHead;
  LDeltaRecs: TArray<TDbWanDeltaRecord>;
  LExpired: Boolean;
begin
  if (ASession = nil) or (AStore = nil) then raise EDbWanProtocolException.Create('Session and Store cannot be nil');
  SetLength(LLiveItems, 0); LLiveBytes := 0; LLiveHash := '';
  LParts := TDictionary<Cardinal, string>.Create;
  try
    while True do
    begin
      if not ASession.RecvFrame(LType, LReqId, LPayload, ATimeoutMs) then
        raise EDbWanTruncatedStreamError.Create('Peer closed without DBW3 CloseFinal');
      case LType of
        DBW3_FT_GET_MANIFEST_HEAD:
          begin
            ScanStoreLiveManifest(AStore, AUtcNowFileTime100ns, ACoolOffMs, LLiveItems, LLiveBytes, LLiveHash);
            LHead := AStore.GetHead;
            LRspObj := TJSONObject.Create;
            try
              LRspObj.AddPair('gen', UIntToStr(LHead.GenerationId)); LRspObj.AddPair('minGen', UIntToStr(LHead.MinRetainedGen));
              LRspObj.AddPair('count', TJSONNumber.Create(Length(LLiveItems))); LRspObj.AddPair('totalBytes', TJSONNumber.Create(LLiveBytes));
              LRspObj.AddPair('chunkSize', TJSONNumber.Create(LHead.ChunkSize)); LRspObj.AddPair('manifestHash', LLiveHash);
              ASession.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TEncoding.UTF8.GetBytes(LRspObj.ToJSON), ATimeoutMs);
            finally LRspObj.Free; end;
          end;
        DBW3_FT_GET_MANIFEST_DELTA:
          begin
            LBaseGen := 0; LDataLen := DB_WAN_MAX_MANIFEST_PAGE_BYTES;
            LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPayload)) as TJSONObject;
            if LObj <> nil then try
              LBaseGen := StrToUInt64Def(LObj.GetValue<string>('baseGen', '0'), 0);
              LDataLen := EnsureRange(LObj.GetValue<Integer>('maxBytes', DB_WAN_MAX_MANIFEST_PAGE_BYTES),
                4096, DB_WAN_MAX_MANIFEST_PAGE_BYTES);
            finally LObj.Free; end;
            LDeltaRecs := AStore.QueryDelta(LBaseGen, LDataLen, LExpired);
            LRspObj := TJSONObject.Create; LArr := TJSONArray.Create;
            try
              for I := 0 to High(LDeltaRecs) do
              begin
                LEntryObj := TJSONObject.Create;
                LEntryObj.AddPair('gen', UIntToStr(LDeltaRecs[I].GenId));
                LEntryObj.AddPair('op', TJSONNumber.Create(Ord(LDeltaRecs[I].Op)));
                LEntryObj.AddPair('path', LDeltaRecs[I].RelPath);
                if LDeltaRecs[I].RenamedToPath <> '' then LEntryObj.AddPair('to', LDeltaRecs[I].RenamedToPath);
                if LDeltaRecs[I].DeletedFromWholeSha256 <> '' then LEntryObj.AddPair('delSha', LDeltaRecs[I].DeletedFromWholeSha256);
                LEntryObj.AddPair('sha', LDeltaRecs[I].Entry.WholeSha256);
                LEntryObj.AddPair('size', TJSONNumber.Create(LDeltaRecs[I].Entry.Size));
                LArr.AddElement(LEntryObj);
              end;
              LRspObj.AddPair('expired', TJSONBool.Create(LExpired));
              LRspObj.AddPair('deltas', LArr); LArr := nil;
              ASession.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TEncoding.UTF8.GetBytes(LRspObj.ToJSON), ATimeoutMs);
            finally LArr.Free; LRspObj.Free; end;
          end;
        DBW3_FT_GET_MANIFEST_PAGE:
          begin
            if LLiveHash = '' then
              ScanStoreLiveManifest(AStore, AUtcNowFileTime100ns, ACoolOffMs, LLiveItems, LLiveBytes, LLiveHash);
            ServeManifestPage(ASession, LReqId, LPayload, LLiveItems, ATimeoutMs);
          end;
        DBW3_FT_QUERY_CHUNKS_PRESENCE:
          ServeQueryOrChunk(ASession, AStore, LReqId, LPayload, AUtcNowFileTime100ns, ACoolOffMs, ATimeoutMs);
        DBW3_FT_CHUNK_DATA:
          begin
            if Length(LPayload) < 12 then begin ASession.AbortAndZeroize; raise EDbWanProtocolException.Create('Truncated CHUNK_DATA'); end;
            LOffset := ReadInt64BE(LPayload, 4); LDataLen := Length(LPayload) - 12;
            if (LOffset < 0) or (LDataLen < 0) or (LOffset > MAX_UPLOAD_FILE_BYTES - LDataLen) then
            begin ASession.AbortAndZeroize; raise EDbWanProtocolException.Create('Invalid CHUNK_DATA bounds'); end;
            if not LParts.TryGetValue(LReqId, LPartPath) then
            begin
              LPartPath := TPath.Combine(AStore.RootDir, '.dbsync.rx.' + ShortGuidHex(8) + '.' + IntToStr(LReqId) + '.part');
              LParts.Add(LReqId, LPartPath);
            end;
            EnsureNoReparsePointUnderRoot(AStore.RootDir, LPartPath);
            if not TFile.Exists(LPartPath) then LFS := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive)
            else LFS := TFileStream.Create(LPartPath, fmOpenReadWrite or fmShareExclusive);
            try
              LFS.Seek(LOffset, soBeginning);
              if LDataLen > 0 then LFS.WriteBuffer(LPayload[12], LDataLen);
            finally LFS.Free; end;
          end;
        DBW3_FT_ABORT_FILE_UPLOAD:
          begin
            if LParts.TryGetValue(LReqId, LPartPath) then
            begin
              if TFile.Exists(LPartPath) then try TFile.Delete(LPartPath); except end;
              LParts.Remove(LReqId);
            end;
            ASession.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(0), ATimeoutMs);
          end;
        DBW3_FT_COMMIT_FILE_IF_MATCH:
          begin
            LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPayload)) as TJSONObject;
            if LObj = nil then begin ASession.AbortAndZeroize; raise EDbWanProtocolException.Create('Invalid COMMIT JSON'); end;
            try
              LOp := LowerCase(Trim(LObj.GetValue<string>('op', 'upsert')));
              LRelPath := LObj.GetValue<string>('relPath', '');
              LOldRel := LObj.GetValue<string>('oldRelPath', '');
              LNewRel := LObj.GetValue<string>('newRelPath', '');
              LBaseSha := LObj.GetValue<string>('baseSha', '');
              LBaseGen := StrToUInt64Def(LObj.GetValue<string>('baseGen', '0'), 0);
              LEntryObj := LObj.GetValue('entry') as TJSONObject;
              if LOp = 'upsert' then
              begin
                if LEntryObj = nil then begin ASession.AbortAndZeroize; raise EDbWanProtocolException.Create('Missing entry'); end;
                LEntry := TDbSyncFileEntry.FromJsonObject(LEntryObj);
              end;
            finally LObj.Free; end;
            if LOp = 'delete' then
              LCommitRes := HandleServerDeleteOp(AStore, LRelPath, LBaseSha, AUtcNowFileTime100ns, ACoolOffMs)
            else if LOp = 'rename' then
              LCommitRes := HandleServerRenameOp(AStore, LOldRel, LNewRel, LBaseSha, AUtcNowFileTime100ns, ACoolOffMs)
            else
            begin
              if not LParts.TryGetValue(LReqId, LPartPath) then
              begin
                LPartPath := TPath.Combine(AStore.RootDir, '.dbsync.rx.' + ShortGuidHex(8) + '.' + IntToStr(LReqId) + '.part');
                EnsureNoReparsePointUnderRoot(AStore.RootDir, LPartPath);
                LFS := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive); LFS.Free;
                LParts.Add(LReqId, LPartPath);
              end;
              LCommitRes := AStore.CommitFileIfMatch(LPartPath, LRelPath, LBaseSha, LEntry, LBaseGen, LDetail);
              if TFile.Exists(LPartPath) then try TFile.Delete(LPartPath); except end;
              LParts.Remove(LReqId);
            end;
            LLiveHash := '';
            ASession.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(Byte(Ord(LCommitRes))), ATimeoutMs);
          end;
        DBW3_FT_SMALL_FILE_PACK:
          begin
            if not TryDecodeSmallFilePackBytes(LPayload, LPackId, LPackEntries, LPackErr) then
            begin ASession.AbortAndZeroize; raise EDbWanProtocolException.Create('Bad small file pack: ' + LPackErr); end;
            LPackRes := AStore.ApplySmallFilePack(LPackId, 0, LPackEntries);
            SetLength(LPackAck, 2 + Length(LPackRes));
            WriteUInt16BE(LPackAck, 0, Word(Length(LPackRes)));
            for I := 0 to High(LPackRes) do LPackAck[2 + I] := Byte(Ord(LPackRes[I].Status));
            LLiveHash := '';
            ASession.SendFrame(DBW3_FT_PACK_ACK, LReqId, LPackAck, ATimeoutMs);
          end;
        DBW3_FT_KEEP_ALIVE, DBW3_FT_CANCEL:
          ASession.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(0), ATimeoutMs);
        DBW3_FT_CLOSE_FINAL:
          begin ASession.SendCloseFinal(DBW3_CLOSE_NORMAL); Break; end;
      else
        begin ASession.AbortAndZeroize; raise EDbWanProtocolException.CreateFmt('Unexpected DBW3 frame: %d', [LType]); end;
      end;
    end;
  finally
    for LPartPath in LParts.Values do
      if TFile.Exists(LPartPath) then try TFile.Delete(LPartPath); except end;
    LParts.Free;
  end;
end;

function RpcJson(ASession: TDbWanSession; AFrameType: Byte;
  const AReqJson: string; ATimeoutMs: Integer): TJSONObject;
var
  LReqId, LRspReqId: Cardinal;
  LRspType: Byte;
  LBytes: TBytes;
begin
  LReqId := ASession.NextReqId;
  ASession.SendFrame(AFrameType, LReqId, TEncoding.UTF8.GetBytes(AReqJson), ATimeoutMs);
  if (not ASession.RecvFrame(LRspType, LRspReqId, LBytes, ATimeoutMs)) or
     (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) then
    raise EDbWanProtocolException.Create('Invalid DBW3 RPC response');
  Result := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LBytes)) as TJSONObject;
  if Result = nil then raise EDbWanProtocolException.Create('Malformed DBW3 RPC JSON');
end;

function PullRemoteFileResumable(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  const APairIdHex, ALocalDevHex, APeerDevHex: string; ARemoteGen: UInt64;
  var ARemoteEntry: TDbSyncFileEntry; out APartPath: string; out AIsHot: Boolean;
  var AReport: TDsWanBidirSyncReport; ATimeoutMs: Integer;
  const AOnAfterPullChunk: TProc<string, Integer>): Boolean;
var
  LChunkListHash, LRootGuid, LReqJson: string;
  LCkpt: TDbWanCheckpointV3;
  LBitmap, LRspBytes, LChunkBytes, LDiskBuf: TBytes;
  LBitCount, I, LMetaLen, LChunkSize: Integer;
  LFS: TFileStream;
  LReqId, LRspReqId, LMetaLenU: Cardinal;
  LRspType: Byte;
  LObj: TJSONObject;
  LChunk: TDbSyncChunkInfo;
  LMetaEntry: TDbSyncFileEntry;
begin
  Result := False; AIsHot := False;
  if (ARemoteEntry.Size < 0) or (not IsValidHexLen(ARemoteEntry.WholeSha256, 64, 64)) then
    raise EDbWanProtocolException.Create('Invalid remote WholeSha256 or Size for ' + ARemoteEntry.RelPath);
  APartPath := TPath.Combine(AStore.RootDir, '.dbsync.pull.' + Copy(LowerCase(ARemoteEntry.WholeSha256), 1, 16) + '.part');
  EnsureNoReparsePointUnderRoot(AStore.RootDir, APartPath);
  if ARemoteEntry.Size = 0 then
  begin
    if not SameText(Sha256BytesHex(TBytes(nil)), ARemoteEntry.WholeSha256) then
      raise EDbWanProtocolException.Create('Empty remote file SHA-256 mismatch for ' + ARemoteEntry.RelPath);
    EnsureNoReparsePointUnderRoot(AStore.RootDir, APartPath);
    LFS := TFileStream.Create(APartPath, fmCreate or fmShareExclusive);
    LFS.Free;
    Exit(True);
  end;
  if Length(ARemoteEntry.Chunks) = 0 then
  begin
    LObj := TJSONObject.Create;
    try
      LObj.AddPair('op', 'getChunksMeta');
      LObj.AddPair('relPath', ARemoteEntry.RelPath);
      LReqJson := LObj.ToJSON;
    finally LObj.Free; end;
    LReqId := ASession.NextReqId;
    ASession.SendFrame(DBW3_FT_QUERY_CHUNKS_PRESENCE, LReqId, TEncoding.UTF8.GetBytes(LReqJson), ATimeoutMs);
    if (not ASession.RecvFrame(LRspType, LRspReqId, LRspBytes, ATimeoutMs)) or
       (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) or (Length(LRspBytes) < 1) then
      raise EDbWanProtocolException.Create('Invalid chunk metadata response for ' + ARemoteEntry.RelPath);
    if LRspBytes[0] = 0 then
    begin
      LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LRspBytes, 1, Length(LRspBytes) - 1)) as TJSONObject;
      try AIsHot := (LObj <> nil) and LObj.GetValue<Boolean>('hot', False); finally LObj.Free; end;
      Exit(False);
    end;
    LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LRspBytes)) as TJSONObject;
    if LObj = nil then
      raise EDbWanProtocolException.Create('Malformed chunk metadata JSON for ' + ARemoteEntry.RelPath);
    try
      if not LObj.GetValue<Boolean>('ok', False) then
        Exit(False);
      LMetaEntry := TDbSyncFileEntry.FromJsonObject(LObj);
    finally LObj.Free; end;
    if (LMetaEntry.Size <> ARemoteEntry.Size) or
       (not SameText(LMetaEntry.WholeSha256, ARemoteEntry.WholeSha256)) or
       (Length(LMetaEntry.Chunks) = 0) then
      Exit(False);
    ARemoteEntry.Chunks := LMetaEntry.Chunks;
  end;

  LChunkListHash := ComputeChunkListHash(ARemoteEntry.Chunks);
  LRootGuid := Copy(LowerCase(ALocalDevHex), 1, 16);
  LChunkSize := Max(DB_SYNC_MIN_CHUNK_SIZE, AStore.GetHead.ChunkSize);
  LBitCount := (Length(ARemoteEntry.Chunks) + 7) div 8;
  SetLength(LBitmap, LBitCount); FillChar(LBitmap[0], LBitCount, 0);

  if AStore.TryLoadCheckpointV3(APairIdHex, LRootGuid, ARemoteGen, LChunkSize, LChunkListHash, LCkpt) and
     SameText(LCkpt.TargetWholeSha256, ARemoteEntry.WholeSha256) and TFile.Exists(APartPath) then
  begin
    try
      LDiskBuf := TNetEncoding.Base64.DecodeStringToBytes(LCkpt.VerifiedBitmapBase64);
      if Length(LDiskBuf) = LBitCount then LBitmap := LDiskBuf;
    except FillChar(LBitmap[0], LBitCount, 0); end;
  end
  else
  begin
    LCkpt := Default(TDbWanCheckpointV3);
    LCkpt.PairIdHex := APairIdHex; LCkpt.LocalDeviceIdHex := ALocalDevHex;
    LCkpt.PeerDeviceIdHex := APeerDevHex; LCkpt.RootInstanceGuid := LRootGuid;
    LCkpt.RemoteGeneration := ARemoteGen; LCkpt.RelPath := ARemoteEntry.RelPath;
    LCkpt.TargetWholeSha256 := LowerCase(ARemoteEntry.WholeSha256);
    LCkpt.TargetSize := ARemoteEntry.Size; LCkpt.ChunkSize := LChunkSize;
    LCkpt.ChunkListHash := LChunkListHash; LCkpt.CommitState := 'pulling';
  end;

  EnsureNoReparsePointUnderRoot(AStore.RootDir, APartPath);
  if not TFile.Exists(APartPath) then LFS := TFileStream.Create(APartPath, fmCreate or fmShareExclusive)
  else LFS := TFileStream.Create(APartPath, fmOpenReadWrite or fmShareExclusive);
  try
    for I := 0 to High(ARemoteEntry.Chunks) do
    begin
      LChunk := ARemoteEntry.Chunks[I];
      if (LChunk.Offset < 0) or (LChunk.Size < 0) or
         (LChunk.Size > DB_WAN_LARGE_CHUNK_SIZE) or
         (LChunk.Offset > ARemoteEntry.Size - LChunk.Size) or
         (not IsValidHexLen(LChunk.Sha256Hex, 64, 64)) then
        raise EDbWanProtocolException.CreateFmt('Invalid chunk bounds or hash at %d for %s', [I, ARemoteEntry.RelPath]);
      if IsHashPresentInBitmap(LBitmap, I) then
      begin
        if LFS.Size >= LChunk.Offset + LChunk.Size then
        begin
          LFS.Position := LChunk.Offset; SetLength(LDiskBuf, LChunk.Size);
          if ((LChunk.Size = 0) or (LFS.Read(LDiskBuf[0], LChunk.Size) = LChunk.Size)) and
             SameText(Sha256BytesHex(LDiskBuf), LChunk.Sha256Hex) then
          begin Inc(AReport.ChunksResumed); Continue; end;
        end;
        LBitmap[I shr 3] := LBitmap[I shr 3] and (not Byte(1 shl (I and 7)));
      end;
      LObj := TJSONObject.Create;
      try
        LObj.AddPair('op', 'getChunk');
        LObj.AddPair('relPath', ARemoteEntry.RelPath);
        LObj.AddPair('index', TJSONNumber.Create(LChunk.Index));
        LObj.AddPair('offset', TJSONNumber.Create(LChunk.Offset));
        LObj.AddPair('size', TJSONNumber.Create(LChunk.Size));
        LObj.AddPair('expectedSha', LowerCase(LChunk.Sha256Hex));
        LReqJson := LObj.ToJSON;
      finally LObj.Free; end;
      LReqId := ASession.NextReqId;
      ASession.SendFrame(DBW3_FT_QUERY_CHUNKS_PRESENCE, LReqId, TEncoding.UTF8.GetBytes(LReqJson), ATimeoutMs);
      if (not ASession.RecvFrame(LRspType, LRspReqId, LRspBytes, ATimeoutMs)) or
         (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) or (Length(LRspBytes) < 1) then
        raise EDbWanProtocolException.Create('Invalid chunk pull response');
      if LRspBytes[0] = 0 then
      begin
        LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LRspBytes, 1, Length(LRspBytes) - 1)) as TJSONObject;
        try AIsHot := (LObj <> nil) and LObj.GetValue<Boolean>('hot', False); finally LObj.Free; end;
        Exit(False);
      end;
      if Length(LRspBytes) < 5 then raise EDbWanProtocolException.Create('Truncated chunk header');
      LMetaLenU := ReadUInt32BE(LRspBytes, 1);
      if Int64(5) + Int64(LMetaLenU) > Int64(Length(LRspBytes)) then
        raise EDbWanProtocolException.Create('Truncated chunk meta');
      LMetaLen := Integer(LMetaLenU);
      SetLength(LChunkBytes, Length(LRspBytes) - (5 + LMetaLen));
      if Length(LChunkBytes) > 0 then Move(LRspBytes[5 + LMetaLen], LChunkBytes[0], Length(LChunkBytes));
      if (Length(LChunkBytes) <> LChunk.Size) or (not SameText(Sha256BytesHex(LChunkBytes), LChunk.Sha256Hex)) then
        raise EDbWanProtocolException.CreateFmt('Chunk %d verification failed for %s', [LChunk.Index, ARemoteEntry.RelPath]);
      LFS.Position := LChunk.Offset;
      if Length(LChunkBytes) > 0 then LFS.WriteBuffer(LChunkBytes[0], Length(LChunkBytes));
      LBitmap[I shr 3] := LBitmap[I shr 3] or Byte(1 shl (I and 7));
      LCkpt.VerifiedBitmapBase64 := StringReplace(TNetEncoding.Base64.EncodeBytesToString(LBitmap), #13#10, '', [rfReplaceAll]);
      Inc(LCkpt.CkptSeq);
      AStore.SaveCheckpointV3(LCkpt);
      Inc(AReport.BytesPulled, Length(LChunkBytes));
      if Assigned(AOnAfterPullChunk) then
      begin
        // Close handle before fault hook so simulated drops leave part + checkpoint cleanly readable.
        FreeAndNil(LFS);
        AOnAfterPullChunk(ARemoteEntry.RelPath, I);
        EnsureNoReparsePointUnderRoot(AStore.RootDir, APartPath);
        LFS := TFileStream.Create(APartPath, fmOpenReadWrite or fmShareExclusive);
      end;
    end;
    if LFS.Size <> ARemoteEntry.Size then LFS.Size := ARemoteEntry.Size;
  finally
    LFS.Free;
  end;
  if not SameText(HashFileWholeShaRtl(APartPath), ARemoteEntry.WholeSha256) then
    raise EDbWanProtocolException.Create('Whole-file SHA-256 mismatch: ' + ARemoteEntry.RelPath);
  Result := True;
end;

function SendRemoteControlCommit(ASession: TDbWanSession; AObj: TJSONObject;
  ATimeoutMs: Integer): TDbWanCommitResult;
var
  LReqId, LRspReqId: Cardinal;
  LRspType: Byte;
  LRspBytes: TBytes;
begin
  LReqId := ASession.NextReqId;
  ASession.SendFrame(DBW3_FT_COMMIT_FILE_IF_MATCH, LReqId, TEncoding.UTF8.GetBytes(AObj.ToJSON), ATimeoutMs);
  if (not ASession.RecvFrame(LRspType, LRspReqId, LRspBytes, ATimeoutMs)) or
     (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) or
     (Length(LRspBytes) < 1) or (LRspBytes[0] > Byte(Ord(High(TDbWanCommitResult)))) then
    raise EDbWanProtocolException.Create('Invalid remote control commit response');
  Result := TDbWanCommitResult(LRspBytes[0]);
end;

procedure DetectRenames(ABaseMap, ACurMap: TDictionary<string, TDbSyncFileEntry>;
  AExcludeKeys: TDictionary<string, TDbSyncFileEntry>; AExcludeHot: TDictionary<string, Byte>;
  AOutRenames: TDictionary<string, string>);
var
  LClaimed: TDictionary<string, Byte>;
  LBP, LCP: TPair<string, TDbSyncFileEntry>;
begin
  LClaimed := TDictionary<string, Byte>.Create;
  try
    for LBP in ABaseMap do
      if (not ACurMap.ContainsKey(LBP.Key)) and (LBP.Value.WholeSha256 <> '') then
        for LCP in ACurMap do
          if (not ABaseMap.ContainsKey(LCP.Key)) and (not LClaimed.ContainsKey(LCP.Key)) and
             ((AExcludeKeys = nil) or (not AExcludeKeys.ContainsKey(LCP.Key))) and
             ((AExcludeHot = nil) or (not AExcludeHot.ContainsKey(LCP.Key))) and
             SameText(LCP.Value.WholeSha256, LBP.Value.WholeSha256) then
          begin
            AOutRenames.AddOrSetValue(LBP.Key, LCP.Key);
            LClaimed.AddOrSetValue(LCP.Key, 1);
            Break;
          end;
  finally
    LClaimed.Free;
  end;
end;

function RunBidirectionalWanSync(ASession: TDbWanSession; AStore: TDbWanManifestStore;
  const APairIdHex, ALocalDevHex, APeerDevHex: string; out AReport: TDsWanBidirSyncReport;
  AUtcNowFileTime100ns: Int64; ACoolOffMs, ATimeoutMs: Integer;
  const AOnAfterPullChunk: TProc<string, Integer>): Boolean;
var
  LBaseState: TPeerBaselineState;
  LBaseMap, LLocalMap, LRemoteMap, LRemoteHot: TDictionary<string, TDbSyncFileEntry>;
  LRemoteRen, LLocalRen: TDictionary<string, string>;
  LHotLocal: TDictionary<string, Byte>;
  LDeferredHot, LConflicts: TList<string>;
  LNewConflicts: TList<TDbSyncFileEntry>;
  LEngine: TDbSyncEngine;
  LScanned, LUploadBase: TArray<TDbSyncFileEntry>;
  LHeadObj, LDeltaObj, LPageObj, LItemObj, LReqObj: TJSONObject;
  LItemsArr: TJSONArray;
  LRemoteGen, LFinalGen: UInt64;
  LRemoteHash, LFinalHash, LKey, LNewKey, LBaseSha, LPartPath, LDetail, LRel, LSafeRel, LCopyFull: string;
  LHasMore, LExpired, LIsHot, LLocalChg, LRemoteChg, LUploadOk: Boolean;
  LOffset, I, LChunkSize: Integer;
  LEntry, LBaseE, LLocalE, LRemoteE, LConflictE: TDbSyncFileEntry;
  LWinDev, LLoseDev, LLocalDev16, LPeerDev16: TBytes16;
  LWinSha, LLoseSha, LConflictId: string;
  LCommitRes: TDbWanCommitResult;
  LAbortReason: TDbWanUploadAbortReason;
  LUploadRep: TDbWanUploadSyncReport;
  LPair: TPair<string, TDbSyncFileEntry>;
  LRenPair: TPair<string, string>;
  LPushedSize: Int64;
begin
  Result := False;
  AReport := Default(TDsWanBidirSyncReport);
  if (ASession = nil) or (AStore = nil) then raise EDbWanProtocolException.Create('Session and Store cannot be nil');
  LLocalDev16 := ParseBytes16FromHex(ALocalDevHex);
  LPeerDev16 := ParseBytes16FromHex(APeerDevHex);
  LChunkSize := Max(DB_SYNC_MIN_CHUNK_SIZE, AStore.GetHead.ChunkSize);

  LBaseMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LLocalMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LRemoteMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LRemoteHot := TDictionary<string, TDbSyncFileEntry>.Create;
  LRemoteRen := TDictionary<string, string>.Create;
  LLocalRen := TDictionary<string, string>.Create;
  LHotLocal := TDictionary<string, Byte>.Create;
  LDeferredHot := TList<string>.Create;
  LConflicts := TList<string>.Create;
  LNewConflicts := TList<TDbSyncFileEntry>.Create;
  try
    LoadPeerBaseline(AStore.RootDir, APeerDevHex, LBaseState);
    for I := 0 to High(LBaseState.Entries) do
      if not LBaseState.Entries[I].Deleted then
        LBaseMap.AddOrSetValue(BuildWindowsCollisionKey(AStore.RootDir, LBaseState.Entries[I].RelPath), LBaseState.Entries[I]);

    LEngine := TDbSyncEngine.Create(LChunkSize);
    try LScanned := LEngine.ScanDirectory(AStore.RootDir, LBaseState.Entries); finally LEngine.Free; end;
    for I := 0 to High(LScanned) do
      if IsSafeWanRelativePath(LScanned[I].RelPath, LRel) then
      begin
        LScanned[I].RelPath := LRel;
        LKey := BuildWindowsCollisionKey(AStore.RootDir, LRel);
        LLocalMap.AddOrSetValue(LKey, LScanned[I]);
        if IsPathWithinHotFileCoolOff(RelToFullPath(AStore.RootDir, LRel), AUtcNowFileTime100ns, ACoolOffMs) then
          LHotLocal.AddOrSetValue(LKey, 1);
      end;

    LHeadObj := RpcJson(ASession, DBW3_FT_GET_MANIFEST_HEAD, '{}', ATimeoutMs);
    try
      LRemoteGen := StrToUInt64Def(LHeadObj.GetValue<string>('gen', '0'), 0);
      LRemoteHash := LHeadObj.GetValue<string>('manifestHash', '');
    finally LHeadObj.Free; end;

    LReqObj := TJSONObject.Create;
    try
      LReqObj.AddPair('baseGen', UIntToStr(LBaseState.RemoteGen));
      LReqObj.AddPair('maxBytes', TJSONNumber.Create(DB_WAN_MAX_MANIFEST_PAGE_BYTES));
      LDeltaObj := RpcJson(ASession, DBW3_FT_GET_MANIFEST_DELTA, LReqObj.ToJSON, ATimeoutMs);
    finally LReqObj.Free; end;
    try LExpired := LDeltaObj.GetValue<Boolean>('expired', True); finally LDeltaObj.Free; end;

    if LExpired or (LBaseState.RemoteGen = 0) or (LRemoteHash <> LBaseState.RemoteManifestHash) then
    begin
      LOffset := 0;
      repeat
        LReqObj := TJSONObject.Create;
        try
          LReqObj.AddPair('offset', TJSONNumber.Create(LOffset));
          LReqObj.AddPair('limit', TJSONNumber.Create(128));
          LPageObj := RpcJson(ASession, DBW3_FT_GET_MANIFEST_PAGE, LReqObj.ToJSON, ATimeoutMs);
        finally LReqObj.Free; end;
        try
          LHasMore := LPageObj.GetValue<Boolean>('hasMore', False);
          LOffset := LPageObj.GetValue<Integer>('nextOffset', LOffset);
          if LPageObj.TryGetValue<TJSONArray>('items', LItemsArr) then
            for I := 0 to LItemsArr.Count - 1 do
            begin
              LItemObj := LItemsArr.Items[I] as TJSONObject;
              if LItemObj = nil then Continue;
              LEntry := TDbSyncFileEntry.FromJsonObject(LItemObj);
              if not IsSafeWanRelativePath(LEntry.RelPath, LRel) then Continue;
              LEntry.RelPath := LRel;
              LKey := BuildWindowsCollisionKey(AStore.RootDir, LRel);
              LRemoteMap.AddOrSetValue(LKey, LEntry);
              if LItemObj.GetValue<Boolean>('hot', False) then LRemoteHot.AddOrSetValue(LKey, LEntry);
            end;
        finally LPageObj.Free; end;
      until not LHasMore;
    end
    else
      for LPair in LBaseMap do LRemoteMap.AddOrSetValue(LPair.Key, LPair.Value);

    DetectRenames(LBaseMap, LRemoteMap, LRemoteHot, nil, LRemoteRen);
    DetectRenames(LBaseMap, LLocalMap, nil, LHotLocal, LLocalRen);

    // Pull phase (a): remote renames onto untouched local files.
    for LRenPair in LRemoteRen do
    begin
      LKey := LRenPair.Key; LNewKey := LRenPair.Value;
      LBaseE := LBaseMap[LKey]; LRemoteE := LRemoteMap[LNewKey];
      if LLocalMap.TryGetValue(LKey, LLocalE) and SameText(LLocalE.WholeSha256, LBaseE.WholeSha256) and
         (not LLocalMap.ContainsKey(LNewKey)) then
      begin
        if LHotLocal.ContainsKey(LKey) then
        begin
          AddUniqueStr(LDeferredHot, LLocalE.RelPath);
          Continue;
        end;
        if MoveFileCaseSafeRtl(AStore.RootDir, LLocalE.RelPath, LRemoteE.RelPath) then
        begin
          LLocalE.RelPath := LRemoteE.RelPath;
          LLocalMap.Remove(LKey); LLocalMap.AddOrSetValue(LNewKey, LLocalE);
          LBaseMap.Remove(LKey); LBaseMap.AddOrSetValue(LNewKey, LRemoteE);
          AStore.AppendChange(topRenameFrom, LBaseE.RelPath, LRemoteE, LBaseE.WholeSha256, LRemoteE.RelPath);
          AStore.AppendChange(topUpsert, LRemoteE.RelPath, LRemoteE);
          Inc(AReport.FilesRenamedLocal);
        end;
      end;
    end;

    // Pull phase (b): remote deletes (preserve locally modified files for push).
    for LKey in LBaseMap.Keys.ToArray do
    begin
      if LRemoteMap.ContainsKey(LKey) or LRemoteRen.ContainsKey(LKey) then Continue;
      LBaseE := LBaseMap[LKey];
      if not LLocalMap.TryGetValue(LKey, LLocalE) then begin LBaseMap.Remove(LKey); Continue; end;
      if LHotLocal.ContainsKey(LKey) then
      begin
        AddUniqueStr(LDeferredHot, LLocalE.RelPath);
        Continue;
      end;
      if LLocalRen.ContainsKey(LKey) then Continue;
      if SameText(LLocalE.WholeSha256, LBaseE.WholeSha256) then
      begin
        EnsureNoReparsePointUnderRoot(AStore.RootDir, RelToFullPath(AStore.RootDir, LLocalE.RelPath));
        if TFile.Exists(RelToFullPath(AStore.RootDir, LLocalE.RelPath)) then
          TFile.Delete(RelToFullPath(AStore.RootDir, LLocalE.RelPath));
        AStore.AppendChange(topDelete, LLocalE.RelPath, MakeDeletedEntry(LLocalE.RelPath), LLocalE.WholeSha256);
        LLocalMap.Remove(LKey); LBaseMap.Remove(LKey);
        Inc(AReport.FilesDeletedLocal);
      end
      else
        LBaseMap.Remove(LKey);
    end;

    // Pull phase (c): remote adds/updates & deterministic symmetric dual-keep conflict convergence.
    for LKey in LRemoteMap.Keys.ToArray do
    begin
      LRemoteE := LRemoteMap[LKey];
      if LLocalMap.TryGetValue(LKey, LLocalE) then
      begin
        if SameText(LLocalE.WholeSha256, LRemoteE.WholeSha256) and SameStr(LLocalE.RelPath, LRemoteE.RelPath) then
        begin LBaseMap.AddOrSetValue(LKey, LRemoteE); Continue; end;
        if LRemoteHot.ContainsKey(LKey) or LHotLocal.ContainsKey(LKey) then
        begin AddUniqueStr(LDeferredHot, LRemoteE.RelPath); Continue; end;
        if LBaseMap.TryGetValue(LKey, LBaseE) then
        begin
          LLocalChg := not SameText(LLocalE.WholeSha256, LBaseE.WholeSha256);
          LRemoteChg := not SameText(LRemoteE.WholeSha256, LBaseE.WholeSha256);
          LBaseSha := LBaseE.WholeSha256;
        end
        else begin LLocalChg := True; LRemoteChg := True; LBaseSha := ''; end;
        if LLocalChg and (not LRemoteChg) then Continue;
        if not PullRemoteFileResumable(ASession, AStore, APairIdHex, ALocalDevHex, APeerDevHex,
          LRemoteGen, LRemoteE, LPartPath, LIsHot, AReport, ATimeoutMs, AOnAfterPullChunk) then
        begin if LIsHot then AddUniqueStr(LDeferredHot, LRemoteE.RelPath); Continue; end;
        if (not LLocalChg) and LRemoteChg then
        begin
          LCommitRes := AStore.CommitFileIfMatch(LPartPath, LRemoteE.RelPath, LLocalE.WholeSha256, LRemoteE, LRemoteGen, LDetail);
          if LCommitRes in [wcrCommitted, wcrAlreadyMatched] then
          begin AStore.ClearCheckpointV3; LLocalMap.AddOrSetValue(LKey, LRemoteE); LBaseMap.AddOrSetValue(LKey, LRemoteE); Inc(AReport.FilesPulled); end
          else if TFile.Exists(LPartPath) then try TFile.Delete(LPartPath); except end;
          Continue;
        end;
        // Both sides changed: dual-keep conflict copy with deterministic author-hashed name.
        SelectSymmetricConflictWinner(LLocalDev16, LLocalE.WholeSha256, LPeerDev16, LRemoteE.WholeSha256,
          LWinDev, LLoseDev, LWinSha, LLoseSha);
        LConflictId := ComputeWanConflictId10(LRemoteE.RelPath, LBaseSha, LLoseDev, LWinDev, LLoseSha, LWinSha);
        LRel := BuildWanConflictCopyPath(LRemoteE.RelPath, LLoseDev, LConflictId);
        if not IsSafeWanRelativePath(LRel, LSafeRel) then
          raise EDbWanProtocolException.Create('Invalid conflict copy path');
        LRel := LSafeRel;
        LCopyFull := RelToFullPath(AStore.RootDir, LRel);
        EnsureNoReparsePointUnderRoot(AStore.RootDir, RelToFullPath(AStore.RootDir, LLocalE.RelPath));
        EnsureNoReparsePointUnderRoot(AStore.RootDir, LCopyFull);
        if not TDirectory.Exists(TPath.GetDirectoryName(LCopyFull)) then TDirectory.CreateDirectory(TPath.GetDirectoryName(LCopyFull));
        EnsureNoReparsePointUnderRoot(AStore.RootDir, LCopyFull);
        if SameText(LWinSha, LRemoteE.WholeSha256) then
        begin
          TFile.Copy(RelToFullPath(AStore.RootDir, LLocalE.RelPath), LCopyFull, True);
          if AStore.CommitFileIfMatch(LPartPath, LRemoteE.RelPath, LLocalE.WholeSha256, LRemoteE, LRemoteGen, LDetail)
             in [wcrCommitted, wcrAlreadyMatched] then
          begin
            AStore.ClearCheckpointV3;
            LConflictE := LLocalE; LConflictE.RelPath := LRel;
            LLocalMap.AddOrSetValue(BuildWindowsCollisionKey(AStore.RootDir, LRel), LConflictE);
            LNewConflicts.Add(LConflictE);
            LLocalMap.AddOrSetValue(LKey, LRemoteE); LBaseMap.AddOrSetValue(LKey, LRemoteE);
            Inc(AReport.FilesPulled); Inc(AReport.ConflictsKeptBoth); AddUniqueStr(LConflicts, LRemoteE.RelPath);
          end;
        end
        else
        begin
          if TFile.Exists(LCopyFull) then TFile.Delete(LCopyFull);
          TFile.Move(LPartPath, LCopyFull);
          AStore.ClearCheckpointV3;
          LConflictE := LRemoteE; LConflictE.RelPath := LRel;
          LLocalMap.AddOrSetValue(BuildWindowsCollisionKey(AStore.RootDir, LRel), LConflictE);
          LNewConflicts.Add(LConflictE);
          AStore.AppendChange(topUpsert, LRel, LConflictE);
          Inc(AReport.ConflictsKeptBoth); AddUniqueStr(LConflicts, LRemoteE.RelPath);
        end;
      end
      else
      begin
        if LRemoteHot.ContainsKey(LKey) or LHotLocal.ContainsKey(LKey) or
           IsPathWithinHotFileCoolOff(RelToFullPath(AStore.RootDir, LRemoteE.RelPath), AUtcNowFileTime100ns, ACoolOffMs) then
        begin AddUniqueStr(LDeferredHot, LRemoteE.RelPath); Continue; end;
        if LBaseMap.TryGetValue(LKey, LBaseE) and SameText(LRemoteE.WholeSha256, LBaseE.WholeSha256) then Continue;
        if not PullRemoteFileResumable(ASession, AStore, APairIdHex, ALocalDevHex, APeerDevHex,
          LRemoteGen, LRemoteE, LPartPath, LIsHot, AReport, ATimeoutMs, AOnAfterPullChunk) then
        begin if LIsHot then AddUniqueStr(LDeferredHot, LRemoteE.RelPath); Continue; end;
        if AStore.CommitFileIfMatch(LPartPath, LRemoteE.RelPath, '', LRemoteE, LRemoteGen, LDetail)
           in [wcrCommitted, wcrAlreadyMatched] then
        begin AStore.ClearCheckpointV3; LLocalMap.AddOrSetValue(LKey, LRemoteE); LBaseMap.AddOrSetValue(LKey, LRemoteE); Inc(AReport.FilesPulled); end
        else if TFile.Exists(LPartPath) then try TFile.Delete(LPartPath); except end;
      end;
    end;

    // Push phase (a): local renames via COMMIT_FILE_IF_MATCH op='rename'.
    for LRenPair in LLocalRen do
    begin
      LKey := LRenPair.Key; LNewKey := LRenPair.Value;
      if (not LBaseMap.ContainsKey(LKey)) or (not LRemoteMap.ContainsKey(LKey)) or LRemoteMap.ContainsKey(LNewKey) then Continue;
      LBaseE := LBaseMap[LKey]; LLocalE := LLocalMap[LNewKey];
      LReqObj := TJSONObject.Create;
      try
        LReqObj.AddPair('op', 'rename'); LReqObj.AddPair('oldRelPath', LBaseE.RelPath);
        LReqObj.AddPair('newRelPath', LLocalE.RelPath); LReqObj.AddPair('baseSha', LBaseE.WholeSha256);
        LReqObj.AddPair('baseGen', UIntToStr(LRemoteGen));
        LCommitRes := SendRemoteControlCommit(ASession, LReqObj, ATimeoutMs);
      finally LReqObj.Free; end;
      if LCommitRes in [wcrCommitted, wcrAlreadyMatched] then
      begin
        LRemoteMap.Remove(LKey); LRemoteMap.AddOrSetValue(LNewKey, LLocalE);
        LBaseMap.Remove(LKey); LBaseMap.AddOrSetValue(LNewKey, LLocalE);
        Inc(AReport.FilesRenamedRemote);
      end;
    end;

    // Push phase (b): local deletes via COMMIT_FILE_IF_MATCH op='delete'.
    for LKey in LBaseMap.Keys.ToArray do
    begin
      if LLocalMap.ContainsKey(LKey) or LLocalRen.ContainsKey(LKey) or
         LHotLocal.ContainsKey(LKey) or (not LRemoteMap.ContainsKey(LKey)) then Continue;
      LBaseE := LBaseMap[LKey]; LRemoteE := LRemoteMap[LKey];
      if not SameText(LRemoteE.WholeSha256, LBaseE.WholeSha256) then Continue;
      LReqObj := TJSONObject.Create;
      try
        LReqObj.AddPair('op', 'delete'); LReqObj.AddPair('relPath', LRemoteE.RelPath);
        LReqObj.AddPair('baseSha', LBaseE.WholeSha256); LReqObj.AddPair('baseGen', UIntToStr(LRemoteGen));
        LCommitRes := SendRemoteControlCommit(ASession, LReqObj, ATimeoutMs);
      finally LReqObj.Free; end;
      if LCommitRes in [wcrCommitted, wcrAlreadyMatched] then
      begin
        LRemoteMap.Remove(LKey); LBaseMap.Remove(LKey);
        AStore.AppendChange(topDelete, LRemoteE.RelPath, MakeDeletedEntry(LRemoteE.RelPath), LBaseE.WholeSha256);
        Inc(AReport.FilesDeletedRemote);
      end;
    end;

    // Push phase (c): push newly generated immutable conflict copies bypassing external hot cool-off.
    LPushedSize := 0;
    for I := 0 to LNewConflicts.Count - 1 do
    begin
      LConflictE := LNewConflicts[I];
      LConflictE.ChangeTime100ns := 0;
      LKey := BuildWindowsCollisionKey(AStore.RootDir, LConflictE.RelPath);
      if ASession.UploadFileInFlightVerified(AStore.RootDir, LConflictE, '', LRemoteGen,
        LCommitRes, LAbortReason, AUtcNowFileTime100ns, 0, ATimeoutMs) then
      begin
        LRemoteMap.AddOrSetValue(LKey, LConflictE);
        LBaseMap.AddOrSetValue(LKey, LConflictE);
        Inc(AReport.FilesPushed);
        Inc(LPushedSize, LConflictE.Size);
      end;
    end;
    // Upload remaining local changes while shielding deferred hot remote files.
    for LKey in LRemoteHot.Keys do
      if LLocalMap.TryGetValue(LKey, LLocalE) then LRemoteMap.AddOrSetValue(LKey, LLocalE);
    LUploadBase := LRemoteMap.Values.ToArray;
    LUploadOk := ASession.RunGenerationUploadSync(
      AStore, LUploadBase, LUploadRep, AUtcNowFileTime100ns, ACoolOffMs, ATimeoutMs);
    Inc(AReport.FilesPushed, LUploadRep.FilesCommitted);
    for I := 0 to High(LUploadRep.DeferredHotRelPaths) do AddUniqueStr(LDeferredHot, LUploadRep.DeferredHotRelPaths[I]);
    for I := 0 to High(LUploadRep.ConflictedRelPaths) do AddUniqueStr(LConflicts, LUploadRep.ConflictedRelPaths[I]);

    LEngine := TDbSyncEngine.Create(LChunkSize);
    try LScanned := LEngine.ScanDirectory(AStore.RootDir, LUploadBase); finally LEngine.Free; end;
    for I := 0 to High(LScanned) do
      if IsSafeWanRelativePath(LScanned[I].RelPath, LRel) then
      begin
        LScanned[I].RelPath := LRel;
        LKey := BuildWindowsCollisionKey(AStore.RootDir, LRel);
        if ((not LRemoteMap.TryGetValue(LKey, LRemoteE)) or (not SameText(LRemoteE.WholeSha256, LScanned[I].WholeSha256))) and
           (not ListContainsText(LDeferredHot, LRel)) and (not LRemoteHot.ContainsKey(LKey)) then
          Inc(LPushedSize, LScanned[I].Size);
        if (not ListContainsText(LDeferredHot, LRel)) and
           ((not LRemoteHot.ContainsKey(LKey)) or
            (LRemoteMap.TryGetValue(LKey, LRemoteE) and SameText(LRemoteE.WholeSha256, LScanned[I].WholeSha256))) then
          LBaseMap.AddOrSetValue(LKey, LScanned[I]);
      end;
    if AReport.FilesPushed > 0 then AReport.BytesPushed := LPushedSize;

    LHeadObj := RpcJson(ASession, DBW3_FT_GET_MANIFEST_HEAD, '{}', ATimeoutMs);
    try
      LFinalGen := StrToUInt64Def(LHeadObj.GetValue<string>('gen', '0'), LRemoteGen);
      LFinalHash := LHeadObj.GetValue<string>('manifestHash', '');
    finally LHeadObj.Free; end;
    if LDeferredHot.Count > 0 then LFinalHash := '';
    LBaseState.RemoteGen := LFinalGen;
    LBaseState.RemoteManifestHash := LFinalHash;
    LBaseState.Entries := LBaseMap.Values.ToArray;
    SavePeerBaseline(AStore.RootDir, APeerDevHex, LBaseState);

    AReport.DeferredHotRelPaths := LDeferredHot.ToArray;
    AReport.FilesDeferredHot := Length(AReport.DeferredHotRelPaths);
    AReport.ConflictedRelPaths := LConflicts.ToArray;
    Result := LUploadOk;
  finally
    LNewConflicts.Free; LConflicts.Free; LDeferredHot.Free; LHotLocal.Free; LLocalRen.Free;
    LRemoteRen.Free; LRemoteHot.Free; LRemoteMap.Free; LLocalMap.Free; LBaseMap.Free;
  end;
end;

end.
