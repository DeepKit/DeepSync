{ ============================================================================
  uSyncConflictDualKeep - DeepSync 全能同步冲突双留护盾与三态授权/报价核

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uDeepSyncUnlock.pas（1214 行）与 uSyncEngine.pas（2763 行）。
  2. 不复用理由：避免触碰 DEBT_LOCKED 大文件，独立封装冲突五态（永久保留不自动删稿）、
     三态 verified_license.dk1 隔离、动态报价与纯工具态短路。
  3. 落位：src/core/uSyncConflictDualKeep.pas（纯 RTL，零 FMX/VCL/FireDAC）。
  ============================================================================ }

unit uSyncConflictDualKeep;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Generics.Collections,
  System.Hash,
  System.DateUtils,
  DeepBase.Portable,
  DeepBase.Crypto.Ed25519,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.Funnel.Telemetry;

const
  DS_CONTRACT_VERSION = 'dc-collect-20261126-v1';
  DS_PROD_KEY_ID = 'v1';
  DS_PROD_PUBKEY_B64URL = 'WsXXKQ9bhQtaZ326lOaHLIbn4nZjg20LQ-OoYrfRpeM';

type
  TConflictKeepState = (cksDetected, cksPreserving, cksBothKept, cksPreserveFailed, cksResolvedByUser);

  TSafeSaveState = (dsSaved, dsFailed, dsUncertain, dsRecoveryPending);

  TDsConflictRecord = record
    ConflictId: string;
    RelativePath: string;
    PrimaryFile: string;
    ConflictCopyFile: string;
    State: TConflictKeepState;
    NoteZh: string;
  end;

  TDsQuoteItem = record
    ProductId: string;
    AmountMinor: Int64;
    PriceLabel: string;
    RoiNote: string;
  end;

  TDsCatalogQuote = record
    Valid: Boolean;
    AppId: string;
    DisplayName: string;
    FreeTierSummary: string;
    ExpiryGracePromise: string;
    Items: TArray<TDsQuoteItem>;
    LoyaltyMins: TArray<Integer>;
    LoyaltyPercents: TArray<Integer>;
    LoyaltyLabels: TArray<string>;
    ErrorMessage: string;
  end;

  TDsLicenseSnapshot = record
    Activated: Boolean;
    AppId: string;
    ExpiresAtUtc: string;
    ReasonCode: string;
    RawVerifiedText: string;
  end;

  TDsLicenseGuard = class
  private
    FEffective: TDsLicenseSnapshot;
    FPubKeyOverride: string;
    class function TryDecodeB64Url(const AText: string; out ABytes: TBytes): Boolean; static;
    class function VerifyEnvelope(const AInput, APubOverride: string; out ASnap: TDsLicenseSnapshot): Boolean; static;
  public
    constructor Create(const APubKeyOverride: string = '');
    class function VerifiedLicensePath: string; static;
    class function CandidateLicensePath: string; static;
    class function WriteAtomic(const ATarget: string; const ABytes: TBytes): TSafeSaveState; static;
    procedure ReloadFromDisk;
    function ApplyCandidateCode(const ACandidateText: string; out ASaveState: TSafeSaveState;
      out AReason: string): Boolean;
    property EffectiveEntitlement: TDsLicenseSnapshot read FEffective;
  end;

  TDsCatalogQuoteLoader = class
  public
    class function DefaultQuotePath: string; static;
    class function LoadFromFile(const APath: string; out AQuote: TDsCatalogQuote): Boolean; static;
    class function LoadFromJson(const AJsonText: string; out AQuote: TDsCatalogQuote): Boolean; static;
    class function CalcDiscountedMinor(const AQuote: TDsCatalogQuote; ABaseMinor: Int64;
      APriorOwnedApps: Integer; out ARuleLabel: string): Int64; static;
  end;

  TSyncConflictDualKeep = class
  private
    FDir: string;
    FLedger: TLocalAssetLedger;
    FIsReadOnly: Boolean;
  public
    constructor Create(const ABaseDir: string = '');
    destructor Destroy; override;
    function PreserveConflictPair(const ARelPath, ALocalSrc, ARemoteIncomingSrc: string;
      const ADestDir: string; out ARec: TDsConflictRecord): Boolean;
    function ExportSanitizedConfigJson(const ATaskNames: TArray<string>; out AJsonOut: string): Boolean;
    function OwnedConflictOrLayoutCount: Integer;
    property Ledger: TLocalAssetLedger read FLedger;
    property IsReadOnly: Boolean read FIsReadOnly;
  end;

function CreateSafeDsFunnel(APureToolMode: Boolean): TFunnelTelemetryClient;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.NetEncoding;

function Sha256HexDs(const S: string): string;
begin
  Result := LowerCase(THashSHA2.GetHashString(S, THashSHA2.TSHA2Version.SHA256));
end;

function Sha256HexBytesDs(const ABytes: TBytes): string;
var
  BS: TBytesStream;
begin
  BS := TBytesStream.Create(ABytes);
  try
    Result := LowerCase(THashSHA2.GetHashString(BS, THashSHA2.TSHA2Version.SHA256));
  finally
    BS.Free;
  end;
end;

function TryStrictInt64Ds(AObj: TJSONObject; const AKey: string; out AVal: Int64): Boolean;
var
  JV: TJSONValue;
  Raw: string;
begin
  Result := False; AVal := 0;
  JV := AObj.GetValue(AKey);
  if not (JV is TJSONNumber) then Exit;
  Raw := Trim(TJSONNumber(JV).Value);
  if (Raw = '') or (Pos('.', Raw) > 0) or (Pos('e', LowerCase(Raw)) > 0) then Exit;
  Result := TryStrToInt64(Raw, AVal);
end;

{ TDsLicenseGuard }

class function TDsLicenseGuard.TryDecodeB64Url(const AText: string; out ABytes: TBytes): Boolean;
var
  S: string;
begin
  Result := False; ABytes := nil;
  S := StringReplace(StringReplace(Trim(AText), '-', '+', [rfReplaceAll]), '_', '/', [rfReplaceAll]);
  while (Length(S) mod 4) <> 0 do S := S + '=';
  try ABytes := TNetEncoding.Base64.DecodeStringToBytes(S); Result := Length(ABytes) > 0; except Result := False; end;
end;

class function TDsLicenseGuard.VerifiedLicensePath: string;
begin
  Result := TPath.Combine(ResolveDeepKitAppDataDir('deepsync'), 'verified_license.dk1');
end;

class function TDsLicenseGuard.CandidateLicensePath: string;
begin
  Result := TPath.Combine(ResolveDeepKitAppDataDir('deepsync'), 'license_dk1.txt');
end;

class function TDsLicenseGuard.WriteAtomic(const ATarget: string; const ABytes: TBytes): TSafeSaveState;
var
  Dir, Tmp: string;
  FS: TFileStream;
begin
  Result := dsFailed;
  Dir := ExtractFileDir(ATarget);
  if (Dir <> '') and (not TDirectory.Exists(Dir)) then
    try ForceDirectories(Dir); except Exit; end;
  Tmp := ATarget + '.tmp.' + IntToStr(TThread.GetTickCount64) + '.' + Copy(Sha256HexDs(TGUID.NewGuid.ToString), 1, 8);
  try
    FS := TFileStream.Create(Tmp, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) > 0 then
        if FS.Write(ABytes[0], Length(ABytes)) <> Length(ABytes) then
        begin FreeAndNil(FS); try TFile.Delete(Tmp); except end; Exit; end;
      {$IFDEF MSWINDOWS}
      if not FlushFileBuffers(FS.Handle) then
      begin FreeAndNil(FS); try TFile.Delete(Tmp); except end; Exit; end;
      {$ENDIF}
    finally
      if FS <> nil then FS.Free;
    end;
    {$IFDEF MSWINDOWS}
    if MoveFileExW(PChar(Tmp), PChar(ATarget), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      Result := dsSaved
    else
    begin
      try TFile.Delete(Tmp); except end;
      if Copy(Trim(ATarget), 1, 2) = '\\' then Result := dsUncertain;
    end;
    {$ELSE}
    if TFile.Exists(ATarget) then TFile.Delete(ATarget);
    TFile.Move(Tmp, ATarget);
    Result := dsSaved;
    {$ENDIF}
  except
    if TFile.Exists(Tmp) then try TFile.Delete(Tmp); except end;
    Result := dsFailed;
  end;
end;

class function TDsLicenseGuard.VerifyEnvelope(const AInput, APubOverride: string;
  out ASnap: TDsLicenseSnapshot): Boolean;
var
  TrimS, EnvJson, RawPayload, SigB64, PubB64, ExpStr: string;
  EnvBytes, PubBytes, SigBytes, PayBytes: TBytes;
  VEnv, VPay: TJSONValue;
  OEnv, OPay: TJSONObject;
  EntArr: TJSONArray;
  I: Integer;
  HasActive: Boolean;
begin
  Result := False; ASnap := Default(TDsLicenseSnapshot); ASnap.ReasonCode := 'invalid_format';
  TrimS := Trim(AInput);
  if TrimS = '' then Exit;
  if Copy(TrimS, 1, 1) = '{' then EnvJson := TrimS
  else if Copy(TrimS, 1, 4) = 'DK1.' then
  begin
    if not TryDecodeB64Url(Copy(TrimS, 5, MaxInt), EnvBytes) then Exit;
    try
      EnvJson := TEncoding.UTF8.GetString(EnvBytes);
    except
      Exit;
    end;
  end
  else Exit;
  PubB64 := Trim(APubOverride);
  if PubB64 = '' then PubB64 := DS_PROD_PUBKEY_B64URL;
  if (not TryDecodeB64Url(PubB64, PubBytes)) or (Length(PubBytes) <> 32) then Exit;
  VEnv := TJSONObject.ParseJSONValue(EnvJson);
  if not (VEnv is TJSONObject) then begin VEnv.Free; Exit; end;
  OEnv := TJSONObject(VEnv);
  try
    if (OEnv.GetValue<string>('algorithm', '') <> 'Ed25519') or
       (OEnv.GetValue<string>('contract_version', '') <> DS_CONTRACT_VERSION) or
       (OEnv.GetValue<string>('key_id', '') <> DS_PROD_KEY_ID) or
       (OEnv.GetValue<string>('app_id', '') <> 'deepsync') then Exit;
    RawPayload := OEnv.GetValue<string>('payload', '');
    SigB64 := OEnv.GetValue<string>('signature', '');
    if (RawPayload = '') or (not TryDecodeB64Url(SigB64, SigBytes)) or (Length(SigBytes) <> 64) then Exit;
    PayBytes := TEncoding.UTF8.GetBytes(RawPayload);
    if not TEd25519Verifier.Verify(PayBytes, SigBytes, PubBytes) then begin ASnap.ReasonCode := 'invalid_signature'; Exit; end;
    VPay := TJSONObject.ParseJSONValue(RawPayload);
    if not (VPay is TJSONObject) then begin VPay.Free; Exit; end;
    OPay := TJSONObject(VPay);
    try
      if OPay.GetValue<string>('contract_version', '') <> DS_CONTRACT_VERSION then
      begin ASnap.ReasonCode := 'contract_mismatch'; Exit; end;
      if OPay.GetValue<string>('app_id', '') <> 'deepsync' then
      begin ASnap.ReasonCode := 'app_mismatch'; Exit; end;
      if not SameText(OPay.GetValue<string>('status', ''), 'active') then
      begin ASnap.ReasonCode := 'payload_not_active'; Exit; end;
      ExpStr := OPay.GetValue<string>('expires_at', '');
      var NowUtc := TTimeZone.Local.ToUniversalTime(Now);
      var ExpUtc: TDateTime;
      if (ExpStr = '') or (not TryISO8601ToDate(ExpStr, ExpUtc, True)) or (ExpUtc <= NowUtc) then
      begin ASnap.ReasonCode := 'license_expired'; Exit; end;
      if not OPay.TryGetValue<TJSONArray>('entitlements', EntArr) then Exit;
      HasActive := False;
      for I := 0 to EntArr.Count - 1 do
        if EntArr.Items[I] is TJSONObject then
        begin
          var EntObj := TJSONObject(EntArr.Items[I]);
          var VuStr := EntObj.GetValue<string>('valid_until', '');
          var VuUtc: TDateTime;
          var EntValidTime := (VuStr = '') or (TryISO8601ToDate(VuStr, VuUtc, True) and (VuUtc > NowUtc));
          if (EntObj.GetValue<string>('app_id', '') = 'deepsync') and
             SameText(EntObj.GetValue<string>('status', ''), 'active') and EntValidTime then
            HasActive := True;
        end;
      if not HasActive then begin ASnap.ReasonCode := 'no_active_entitlement'; Exit; end;
      ASnap.Activated := True; ASnap.AppId := 'deepsync'; ASnap.ExpiresAtUtc := ExpStr;
      ASnap.ReasonCode := 'ok'; ASnap.RawVerifiedText := TrimS;
      Result := True;
    finally VPay.Free; end;
  finally VEnv.Free; end;
end;

constructor TDsLicenseGuard.Create(const APubKeyOverride: string);
begin
  inherited Create;
  FPubKeyOverride := APubKeyOverride;
  ReloadFromDisk;
end;

procedure TDsLicenseGuard.ReloadFromDisk;
var
  P: string;
  Snap: TDsLicenseSnapshot;
begin
  FEffective := Default(TDsLicenseSnapshot); FEffective.ReasonCode := 'not_activated';
  P := VerifiedLicensePath;
  if not TFile.Exists(P) then Exit;
  try
    if VerifyEnvelope(TFile.ReadAllText(P, TEncoding.UTF8), FPubKeyOverride, Snap) then FEffective := Snap
    else FEffective.ReasonCode := Snap.ReasonCode;
  except FEffective.ReasonCode := 'verify_exception'; end;
end;

function TDsLicenseGuard.ApplyCandidateCode(const ACandidateText: string; out ASaveState: TSafeSaveState;
  out AReason: string): Boolean;
var
  CandSnap: TDsLicenseSnapshot;
  CandFile: string;
begin
  Result := False; ASaveState := dsFailed;
  if not VerifyEnvelope(ACandidateText, FPubKeyOverride, CandSnap) then
  begin
    AReason := CandSnap.ReasonCode;
    CandFile := CandidateLicensePath;
    if TFile.Exists(CandFile) then try TFile.Delete(CandFile); except end;
    Exit;
  end;
  ASaveState := WriteAtomic(VerifiedLicensePath, TEncoding.UTF8.GetBytes(CandSnap.RawVerifiedText));
  CandFile := CandidateLicensePath;
  if TFile.Exists(CandFile) then try TFile.Delete(CandFile); except end;
  if ASaveState = dsSaved then begin FEffective := CandSnap; AReason := 'ok'; Result := True; end
  else AReason := 'persist_failed_kept_previous';
end;

{ TDsCatalogQuoteLoader }

class function TDsCatalogQuoteLoader.DefaultQuotePath: string;
var
  ExeDir, P: string;
begin
  ExeDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  P := TPath.Combine(TPath.Combine(ExeDir, 'data'), 'catalog_quote.json');
  if TFile.Exists(P) then Exit(P);
  Result := TPath.Combine(TPath.Combine(ExtractFileDir(ExeDir), 'data'), 'catalog_quote.json');
end;

class function TDsCatalogQuoteLoader.LoadFromFile(const APath: string; out AQuote: TDsCatalogQuote): Boolean;
begin
  Result := False; AQuote := Default(TDsCatalogQuote);
  if (Trim(APath) = '') or (not TFile.Exists(APath)) then
  begin AQuote.ErrorMessage := '暂时无法获取报价，继续保持免费版可用'; Exit; end;
  try Result := LoadFromJson(TFile.ReadAllText(APath, TEncoding.UTF8), AQuote);
  except AQuote.ErrorMessage := '暂时无法获取报价，继续保持免费版可用'; Result := False; end;
end;

class function TDsCatalogQuoteLoader.LoadFromJson(const AJsonText: string; out AQuote: TDsCatalogQuote): Boolean;
var
  V: TJSONValue;
  Root, SObj, RObj: TJSONObject;
  Skus, Rules: TJSONArray;
  I: Integer;
  Amt, MinA, Pct: Int64;
  It: TDsQuoteItem;
begin
  Result := False; AQuote := Default(TDsCatalogQuote);
  V := TJSONObject.ParseJSONValue(AJsonText);
  if not (V is TJSONObject) then begin V.Free; Exit; end;
  try
    Root := TJSONObject(V);
    if (UpperCase(Trim(Root.GetValue<string>('currency', ''))) <> 'CNY') or
       (Root.GetValue<string>('app_id', '') <> 'deepsync') then Exit;
    AQuote.AppId := 'deepsync';
    AQuote.DisplayName := Root.GetValue<string>('display_name', '');
    AQuote.FreeTierSummary := Root.GetValue<string>('free_tier_summary', '');
    AQuote.ExpiryGracePromise := Root.GetValue<string>('expiry_grace_promise', '');
    if (not Root.TryGetValue<TJSONArray>('sku_quotes', Skus)) or (Skus.Count = 0) then Exit;
    for I := 0 to Skus.Count - 1 do
    begin
      if not (Skus.Items[I] is TJSONObject) then Exit;
      SObj := TJSONObject(Skus.Items[I]);
      if (not TryStrictInt64Ds(SObj, 'amount_minor', Amt)) or (Amt <= 0) then Exit;
      It.ProductId := SObj.GetValue<string>('product_id', '');
      It.AmountMinor := Amt; It.PriceLabel := SObj.GetValue<string>('price_label', '');
      It.RoiNote := SObj.GetValue<string>('roi_note', '');
      if It.ProductId = '' then Exit;
      AQuote.Items := AQuote.Items + [It];
    end;
    if Root.TryGetValue<TJSONArray>('loyalty_discounts_percent', Rules) then
      for I := 0 to Rules.Count - 1 do
      begin
        if not (Rules.Items[I] is TJSONObject) then Exit;
        RObj := TJSONObject(Rules.Items[I]);
        if (not TryStrictInt64Ds(RObj, 'owned_apps_min', MinA)) or (MinA < 1) or (MinA > 1000) then Exit;
        if (not TryStrictInt64Ds(RObj, 'discount_percent', Pct)) or (Pct < 40) or (Pct > 100) then Exit;
        AQuote.LoyaltyMins := AQuote.LoyaltyMins + [Integer(MinA)];
        AQuote.LoyaltyPercents := AQuote.LoyaltyPercents + [Integer(Pct)];
        AQuote.LoyaltyLabels := AQuote.LoyaltyLabels + [RObj.GetValue<string>('label', '')];
      end;
    AQuote.Valid := True; Result := True;
  finally V.Free; end;
end;

class function TDsCatalogQuoteLoader.CalcDiscountedMinor(const AQuote: TDsCatalogQuote; ABaseMinor: Int64;
  APriorOwnedApps: Integer; out ARuleLabel: string): Int64;
var
  I, BestPct, BestMin: Integer;
begin
  Result := ABaseMinor; ARuleLabel := '首款原价'; BestPct := 100; BestMin := 0;
  if (not AQuote.Valid) or (ABaseMinor <= 0) then Exit;
  if APriorOwnedApps > 0 then
    for I := 0 to High(AQuote.LoyaltyPercents) do
      if (APriorOwnedApps + 1 >= AQuote.LoyaltyMins[I]) and (AQuote.LoyaltyMins[I] >= BestMin) then
      begin BestMin := AQuote.LoyaltyMins[I]; BestPct := AQuote.LoyaltyPercents[I]; ARuleLabel := AQuote.LoyaltyLabels[I]; end;
  Result := (ABaseMinor * BestPct + 50) div 100;
end;

{ TSyncConflictDualKeep }

constructor TSyncConflictDualKeep.Create(const ABaseDir: string);
var
  Root: string;
begin
  inherited Create;
  if Trim(ABaseDir) <> '' then Root := ExcludeTrailingPathDelimiter(ABaseDir)
  else
  try
    Root := ResolveDeepKitAppDataDir('deepsync');
    ForceDirectories(Root);
  except
    FIsReadOnly := True;
    Root := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  end;
  FDir := TPath.Combine(Root, 'conflict_vault');
  if not FIsReadOnly then
  try
    ForceDirectories(FDir);
    FLedger := TLocalAssetLedger.Create(TPath.Combine(Root, 'vault_deepsync'));
  except
    FIsReadOnly := True;
    FreeAndNil(FLedger);
  end;
end;

destructor TSyncConflictDualKeep.Destroy;
begin
  FLedger.Free;
  inherited Destroy;
end;

function TSyncConflictDualKeep.PreserveConflictPair(const ARelPath, ALocalSrc, ARemoteIncomingSrc: string;
  const ADestDir: string; out ARec: TDsConflictRecord): Boolean;
var
  Stamp, Suffix, RelNorm, RelDir, FileLeaf, BaseName, Ext, CopyName, TargetDir: string;
  LocalBytes, RemoteBytes, PrevPrimaryBytes: TBytes;
  HadPrimary: Boolean;
  S1, S2: TSafeSaveState;
  Entry: TVaultAssetEntry;
begin
  // 绝不静默覆盖已识别冲突稿，保留相对子目录结构且永久保留副本（不做 30 天自动删除）
  Result := False;
  ARec := Default(TDsConflictRecord);
  ARec.RelativePath := ARelPath;
  ARec.State := cksDetected;
  Stamp := FormatDateTime('yyyymmdd_hhnnss_zzz', Now);
  Suffix := Copy(Sha256HexDs(ARelPath + TGUID.NewGuid.ToString), 1, 6);
  ARec.ConflictId := 'cnf_' + Stamp + '_' + Suffix;
  RelNorm := StringReplace(Trim(ARelPath), '/', '\', [rfReplaceAll]);
  if (RelNorm = '') or (Pos('..', RelNorm) > 0) or (Pos(':', RelNorm) > 0) or
     (Pos(#0, RelNorm) > 0) or (Copy(RelNorm, 1, 1) = '\') then
  begin
    ARec.State := cksPreserveFailed;
    ARec.NoteZh := '相对路径包含非法字符或越界片段，已拒绝写入。';
    Exit;
  end;
  if (not TFile.Exists(ALocalSrc)) or (not TFile.Exists(ARemoteIncomingSrc)) then
  begin
    ARec.State := cksPreserveFailed;
    ARec.NoteZh := '未能读取待对比文件，未做任何覆盖处理。';
    Exit;
  end;
  try
    ARec.State := cksPreserving;
    LocalBytes := TFile.ReadAllBytes(ALocalSrc);
    RemoteBytes := TFile.ReadAllBytes(ARemoteIncomingSrc);
    RelDir := ExtractFileDir(RelNorm);
    FileLeaf := ExtractFileName(RelNorm);
    if RelDir <> '' then TargetDir := TPath.Combine(ADestDir, RelDir)
    else TargetDir := ADestDir;
    ForceDirectories(TargetDir);
    BaseName := ChangeFileExt(FileLeaf, '');
    Ext := ExtractFileExt(FileLeaf);
    CopyName := Format('%s.conflict-%s-%s%s', [BaseName, Stamp, Suffix, Ext]);
    ARec.PrimaryFile := TPath.Combine(TargetDir, FileLeaf);
    ARec.ConflictCopyFile := TPath.Combine(TargetDir, CopyName);
    HadPrimary := TFile.Exists(ARec.PrimaryFile);
    if HadPrimary then PrevPrimaryBytes := TFile.ReadAllBytes(ARec.PrimaryFile)
    else PrevPrimaryBytes := nil;
    S1 := TDsLicenseGuard.WriteAtomic(ARec.PrimaryFile, LocalBytes);
    if S1 <> dsSaved then
    begin
      ARec.State := cksPreserveFailed;
      ARec.NoteZh := '主文件写入失败，未做覆盖处理。';
      Exit;
    end;
    S2 := TDsLicenseGuard.WriteAtomic(ARec.ConflictCopyFile, RemoteBytes);
    if S2 = dsSaved then
    begin
      ARec.State := cksBothKept;
      ARec.NoteZh := '双方已保留，绝不静默盖稿（永久保留，不会自动删除）。';
      if FLedger <> nil then
      begin
        Entry := Default(TVaultAssetEntry);
        Entry.AssetId := ARec.ConflictId;
        Entry.ObjectKey := 'deepsync/conflict/' + ARec.ConflictId;
        Entry.Kind := akConflictCopy;
        Entry.Title := FileLeaf;
        Entry.AppId := 'deepsync';
        Entry.LocalFilePath := ARec.ConflictCopyFile;
        Entry.ContentSha256 := Sha256HexBytesDs(RemoteBytes);
        Entry.SizeBytes := Length(RemoteBytes);
        Entry.IsSeed := False;
        Entry.SyncState := assLocalOnly;
        Entry.UpdatedUtc := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
        FLedger.UpsertAsset(Entry);
      end;
      Result := True;
    end
    else
    begin
      // 回滚主文件避免单侧覆盖无副本
      if HadPrimary then TDsLicenseGuard.WriteAtomic(ARec.PrimaryFile, PrevPrimaryBytes)
      else if TFile.Exists(ARec.PrimaryFile) then try TFile.Delete(ARec.PrimaryFile); except end;
      ARec.State := cksPreserveFailed;
      ARec.NoteZh := '保留副本未完全落盘，已回滚主文件，请检查磁盘空间后重试。';
    end;
  except
    on E: Exception do
    begin
      ARec.State := cksPreserveFailed;
      ARec.NoteZh := '保留冲突副本失败：' + E.Message;
    end;
  end;
end;

function TSyncConflictDualKeep.ExportSanitizedConfigJson(const ATaskNames: TArray<string>;
  out AJsonOut: string): Boolean;
var
  Root: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
begin
  // 独立构造可读脱敏配置，绝不复制内部密钥/设备证书/API Token
  Root := TJSONObject.Create;
  try
    Root.AddPair('schema', 'deepsync-plaintext-export/v1');
    Root.AddPair('warning_zh', '仅含任务名称与安全说明，已剔除设备私钥与访问令牌，可随时人工备份');
    Arr := TJSONArray.Create;
    for I := 0 to High(ATaskNames) do
      if Trim(ATaskNames[I]) <> '' then Arr.Add(Trim(ATaskNames[I]));
    Root.AddPair('task_names', Arr);
    AJsonOut := Root.ToJSON;
    Result := True;
  finally
    Root.Free;
  end;
end;

function TSyncConflictDualKeep.OwnedConflictOrLayoutCount: Integer;
var
  E: TVaultAssetEntry;
begin
  Result := 0;
  if FLedger = nil then Exit;
  for E in FLedger.AllAssets do
    if not E.IsSeed then Inc(Result);
end;

function CreateSafeDsFunnel(APureToolMode: Boolean): TFunnelTelemetryClient;
var
  Cfg: TFunnelTelemetryConfig;
begin
  Cfg := Default(TFunnelTelemetryConfig);
  Cfg.AppId := 'deepsync';
  Cfg.AppEdition := 'portable';
  Cfg.EndpointUrl := '';
  Cfg.PureToolMode := APureToolMode;
  Cfg.TelemetryEnabled := False;
  Cfg.IsOnline := False;
  Result := TFunnelTelemetryClient.Create(Cfg);
end;

end.
