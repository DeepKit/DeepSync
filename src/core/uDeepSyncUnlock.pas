unit uDeepSyncUnlock;

interface

uses
  System.SysUtils, System.Generics.Collections,
  DeepBase.Unlock,
  DeepBase.Licensing;

const
  DeepSync_PRODUCT_CODE = 'OS';
  LICENSING_UNLIMITED = -1;

type
  TDeepSyncEdition = (deFree, dePro, deEnterprise);

  TDeepSyncFeature = (
    dfS3Sync,
    dfAirGappedMode,
    dfConfigTransfer,
    dfServiceInstall,
    dfAuditExport,
    dfPrivateRelay,
    dfUnlimitedSync
  );

  TDeepSyncLicenseInfo = record
    Edition: TDeepSyncEdition;
    MaxDevices: Integer;
    MachineFingerprint: string;
    SiteID: string;
    IssuedAt: TDateTime;
    ExpiresAt: TDateTime;
    Features: TArray<string>;
  end;

  TDeepSyncOfflineLicense = class
  private
    class function AdvanceWatermark(const ASecret: string): TDateTime; static;
    class procedure PersistWatermark(const ASecret: string; AOnlyIfExists: Boolean); static;
    class function ValidateFeatureSet(AEdition: TDeepSyncEdition;
      const AFeatures: TArray<string>; out AError: string): Boolean; static;
    class function VerifyInternal(const ALicenseJson: string;
      out AInfo: TDeepSyncLicenseInfo; out AError: string;
      const APublicKeyPEM, AExpectedMachineFingerprint: string): Boolean; static;
    class function ImportFileInternal(const APublicKeyPEM,
      AExpectedMachineFingerprint, AFileName: string;
      out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean; static;
    class function LoadStoredInternal(const APublicKeyPEM,
      AExpectedMachineFingerprint: string;
      out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean; static;
  public
    const TRIAL_DAYS = 14;
    const TRIAL_START_SECRET = 'deepsync.offline.trial.started';
    const TRIAL_WATERMARK_SECRET = 'deepsync.offline.trial.watermark';
    const LICENSE_SECRET = 'deepsync.offline.license';
    const LICENSE_WATERMARK_SECRET = 'deepsync.offline.license.watermark';

    class function ProductionPublicKeyPEM: string; static;
    class function BuildPayload(const AAppID, AEdition: string;
      AMaxDevices: Integer; const AMachineFingerprint, ASiteID,
      AIssuedAt, AExpiresAt: string; const AFeatures: TArray<string>): string; overload; static;
    class function BuildPayload(const AAppID: string; AEdition: TDeepSyncEdition;
      AMaxDevices: Integer; const AMachineFingerprint, ASiteID: string;
      AIssuedAt, AExpiresAt: TDateTime; const AFeatures: TArray<string>): string; overload; static;
    class function Verify(const ALicenseJson: string; out AInfo: TDeepSyncLicenseInfo;
      out AError: string; const APublicKeyPEM: string = ''): Boolean; static;
    {$IFDEF DEBUG}
    class function VerifyForTest(const ALicenseJson: string;
      out AInfo: TDeepSyncLicenseInfo; out AError: string;
      const APublicKeyPEM, AExpectedMachineFingerprint: string): Boolean; static;
    {$ENDIF}
    class function ImportFile(const AFileName: string; out AInfo: TDeepSyncLicenseInfo;
      out AError: string): Boolean; static;
    class function LoadStored(out AInfo: TDeepSyncLicenseInfo;
      out AError: string): Boolean; static;
    {$IFDEF DEBUG}
    class function ImportFileForTest(const AFileName, APublicKeyPEM,
      AExpectedMachineFingerprint: string; out AInfo: TDeepSyncLicenseInfo;
      out AError: string): Boolean; static;
    class function LoadStoredForTest(const APublicKeyPEM,
      AExpectedMachineFingerprint: string; out AInfo: TDeepSyncLicenseInfo;
      out AError: string): Boolean; static;
    {$ENDIF}
    class function StartTrial(out AError: string): Boolean; static;
    // 授权链后半段失败（Air-Gap 策略落盘失败）时整笔撤销，见 TDeepSyncUnlock 调用点。
    class procedure AbortTrial; static;
    class function TrialStart(out AStart: TDateTime): Boolean; static;
    class function TrialActiveAt(const AStart, ANow: TDateTime): Boolean; static;
    class function TrialDaysRemainingAt(const AStart, ANow: TDateTime): Integer; static;
    class function IsTrialActive: Boolean; static;
    class function TrialDaysRemaining: Integer; static;
    class function LicenseNow: TDateTime; static;
    class procedure PersistWatermarks;
  end;

  TDeepSyncUnlock = class
  private
    FLicensing: TDeepLicensing;
    FOfflineLicenseValid: Boolean;
    FOfflineLicenseInfo: TDeepSyncLicenseInfo;
    FAirGappedMode: Boolean;
    class var FInstance: TDeepSyncUnlock;
    class destructor Destroy;
    constructor Create; overload;
    {$IFDEF DEBUG}
    constructor Create(const APublicKeyPEM, AMachineFingerprint: string); overload;
    {$ENDIF}
    procedure Initialize(const APublicKeyPEM, AMachineFingerprint: string);
    function ActivateAirGappedMode(out AError: string): Boolean;
    function ImportOfflineLicenseFileInternal(const AFileName, APublicKeyPEM,
      AMachineFingerprint: string; out ErrorMsg: string): Boolean;
    function IsPro: Boolean;
    function HasOfflineFeature(AFeature: TDeepSyncFeature): Boolean;
  public
    destructor Destroy; override;

    class function Instance: TDeepSyncUnlock;
    {$IFDEF DEBUG}
    class function CreateForTest(const APublicKeyPEM,
      AMachineFingerprint: string): TDeepSyncUnlock; static;
    {$ENDIF}

    function GetUnlockLevel: TUnlockLevel;
    function IsUnlocked: Boolean;
    function IsFullyUnlocked: Boolean;
    function ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
    function ValidateCode(const Code: string; out Info: TUnlockInfo): TUnlockValidationStatus;
    function ImportOfflineLicenseFile(const AFileName: string; out ErrorMsg: string): Boolean;
    {$IFDEF DEBUG}
    function ImportOfflineLicenseFileForTest(const AFileName, APublicKeyPEM,
      AMachineFingerprint: string; out ErrorMsg: string): Boolean;
    {$ENDIF}
    function StartOfflineTrial(out ErrorMsg: string): Boolean;
    function IsOfflineLicenseActive: Boolean;
    function IsOfflineTrialActive: Boolean;
    function TrialDaysRemaining: Integer;
    function HasFeature(AFeature: TDeepSyncFeature): Boolean;
    function GetQuota(const AQuotaCode: string): Integer;
    function GetStatusText: string;

    property AirGappedMode: Boolean read FAirGappedMode;
    property Licensing: TDeepLicensing read FLicensing;
  end;

function DeepSyncUnlock: TDeepSyncUnlock; inline;
function DeepSyncLicensingConfig: TDeepLicensingProductConfig;

implementation

uses
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  System.JSON,
  System.Math,
  DeepBase.Config,
  DeepBase.Crypto.RSA,
  DeepBase.i18n,
  DeepBase.Manager,
  DeepBase.Security,
  DeepBase.Security.MachineIdentity,
  DeepBase.TimeSource,
  uAppConfig, uI18nText;

const
  LICENSE_PUBLIC_KEY_PEM =
    '-----BEGIN PUBLIC KEY-----' + sLineBreak +
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA6oatqYpo6FOFnVGHZv55' + sLineBreak +
    'vvh1eUGMJeWDGMSemBjqGM6tTr7j39y0pC16HZ8NSDlK/TPk+USqhE7mZyey7D42' + sLineBreak +
    'bfGYnVxq1o3jwTfQX4gBZmi06UGDS2QVufZm4VwxI7EZ/lBUE24nveaLWPSao6ob' + sLineBreak +
    'lDA/swAkhE2BPz6s86LvHQuN1kfdh5TxaqoX2DAqwR3C2uUrodGS2wCWqCEaGUHX' + sLineBreak +
    'aw0LNe8hPZsWTlO72VYApFoqp5Xwc4JLHqKsFDrCK8TAbn7KCyC60RKl2V28Z077' + sLineBreak +
    'kcRksdgayBRqEoFb0z1ATpTputnudr0BTLjb0p34PXJx1YZJ6tVGeVjmsqD6aONs' + sLineBreak +
    'YwIDAQAB' + sLineBreak +
    '-----END PUBLIC KEY-----';

  FEATURE_NAMES: array[TDeepSyncFeature] of string = (
    's3_sync',
    'airgap',
    'config_transfer',
    'service_install',
    'audit_export',
    'private_discovery',
    'unlimited_sync'
  );

function DeepSyncUnlock: TDeepSyncUnlock;
begin
  Result := TDeepSyncUnlock.Instance;
end;

function DeepSyncLicensingConfig: TDeepLicensingProductConfig;
begin
  Result := Default(TDeepLicensingProductConfig);
  Result.AppID := 'deepsync';
  Result.ProductCode := DeepSync_PRODUCT_CODE;
  Result.ServerBaseURL := 'https://deepkit.top';
  Result.FeatureDefs := [
    TLicensingFeatureDef.IntVal('sync_local_count', 3, LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal('sync_lan_count', 3, LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal('remote_devices', 4, LICENSING_UNLIMITED),
    TLicensingFeatureDef.IntVal('concurrent_tasks', 2, LICENSING_UNLIMITED),
    TLicensingFeatureDef.BoolVal('scheduled_sync', True, True)
  ];
end;

function SecurityReady: Boolean;
var
  UB: TDeepBaseManager;
begin
  UB := DeepBase.Manager.DeepBase;
  Result := Assigned(UB) and UB.IsInitialized and Assigned(UB.Security);
end;

function EncodeUtc(const AValue: TDateTime): string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(AValue), True);
end;

function TryDecodeUtc(const AText: string; out AValue: TDateTime): Boolean;
begin
  Result := TryISO8601ToDate(AText, AValue);
  if Result then
    AValue := TTimeZone.Local.ToLocalTime(AValue);
end;

function TryReadJSONString(AObject: TJSONObject; const AName: string;
  out AValue: string): Boolean;
var
  LValue: TJSONValue;
begin
  AValue := '';
  Result := False;
  LValue := AObject.GetValue(AName);
  if not (LValue is TJSONString) then
    Exit;
  AValue := TJSONString(LValue).Value;
  Result := True;
end;

function TryReadJSONInteger(AObject: TJSONObject; const AName: string;
  out AValue: Integer): Boolean;
var
  LValue: TJSONValue;
begin
  AValue := 0;
  Result := False;
  LValue := AObject.GetValue(AName);
  if not (LValue is TJSONNumber) then
    Exit;
  AValue := TJSONNumber(LValue).AsInt;
  Result := True;
end;

function TryReadJSONFeatures(AObject: TJSONObject; out AFeatures: TArray<string>): Boolean;
var
  LValue: TJSONValue;
  LArray: TJSONArray;
  I: Integer;
begin
  AFeatures := nil;
  Result := False;
  LValue := AObject.GetValue('features');
  if not (LValue is TJSONArray) then
    Exit;
  LArray := TJSONArray(LValue);
  SetLength(AFeatures, LArray.Count);
  for I := 0 to LArray.Count - 1 do
  begin
    if not (LArray.Items[I] is TJSONString) then
      Exit;
    AFeatures[I] := TJSONString(LArray.Items[I]).Value;
  end;
  Result := True;
end;

function ContainsFeature(const AFeatures: TArray<string>; const AName: string): Boolean;
var
  LFeature: string;
begin
  Result := False;
  for LFeature in AFeatures do
    if SameText(LFeature, AName) then
      Exit(True);
end;

function IsAllowedJSONName(const AName: string): Boolean;
begin
  Result := (AName = 'app_id') or (AName = 'edition') or
    (AName = 'max_devices') or (AName = 'machine_fingerprint') or
    (AName = 'site_id') or (AName = 'issued_at') or
    (AName = 'expires_at') or (AName = 'features') or
    (AName = 'signature');
end;

function EditionFromText(const AText: string; out AEdition: TDeepSyncEdition): Boolean;
begin
  AEdition := deFree;
  if SameText(AText, 'pro') then
    AEdition := dePro
  else if SameText(AText, 'enterprise') then
    AEdition := deEnterprise
  else
    Exit(False);
  Result := True;
end;

function EditionToText(AEdition: TDeepSyncEdition): string;
begin
  case AEdition of
    dePro: Result := 'pro';
    deEnterprise: Result := 'enterprise';
  else
    Result := 'free';
  end;
end;

function IsHexFingerprint(const AValue: string): Boolean;
var
  I: Integer;
begin
  Result := Length(AValue) = 64;
  if not Result then
    Exit;
  for I := 1 to Length(AValue) do
    if not CharInSet(AValue[I], ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
end;

class function TDeepSyncOfflineLicense.AdvanceWatermark(
  const ASecret: string): TDateTime;
var
  LStoredText: string;
  LStoredAt: TDateTime;
begin
  LStoredText := '';
  if SecurityReady then
  begin
    LStoredText := DeepBase.Security.LoadSecret(ASecret);
    if TryDecodeUtc(LStoredText, LStoredAt) then
      TDeepBaseTimeSource.Shared.SeedWatermark(LStoredAt);
  end;
  Result := TDeepBaseTimeSource.Shared.Now;
  PersistWatermark(ASecret, False);
end;

class procedure TDeepSyncOfflineLicense.PersistWatermark(
  const ASecret: string; AOnlyIfExists: Boolean);
var
  LStoredText: string;
  LStoredAt, LNow: TDateTime;
begin
  if not SecurityReady then
    Exit;
  if AOnlyIfExists and not DeepBase.Security.SecretExists(ASecret) then
    Exit;
  LStoredText := DeepBase.Security.LoadSecret(ASecret);
  LNow := TDeepBaseTimeSource.Shared.LastSeen;
  if (LNow <= 0) or
     (TryDecodeUtc(LStoredText, LStoredAt) and (LNow <= LStoredAt)) then
    Exit;
  DeepBase.Security.SaveSecret(ASecret, EncodeUtc(LNow),
    'DeepSync offline entitlement monotonic watermark');
end;

class function TDeepSyncOfflineLicense.LicenseNow: TDateTime;
begin
  Result := AdvanceWatermark(LICENSE_WATERMARK_SECRET);
end;

class procedure TDeepSyncOfflineLicense.PersistWatermarks;
begin
  PersistWatermark(TRIAL_WATERMARK_SECRET, True);
  PersistWatermark(LICENSE_WATERMARK_SECRET, True);
end;

class function TDeepSyncOfflineLicense.ProductionPublicKeyPEM: string;
begin
  Result := LICENSE_PUBLIC_KEY_PEM;
end;

class function TDeepSyncOfflineLicense.BuildPayload(const AAppID, AEdition: string;
  AMaxDevices: Integer; const AMachineFingerprint, ASiteID,
  AIssuedAt, AExpiresAt: string; const AFeatures: TArray<string>): string;
var
  LObject: TJSONObject;
  LFeatures: TJSONArray;
  LFeature: string;
begin
  LObject := TJSONObject.Create;
  try
    LObject.AddPair('app_id', TJSONString.Create(AAppID));
    LObject.AddPair('edition', TJSONString.Create(AEdition));
    LObject.AddPair('max_devices', TJSONNumber.Create(AMaxDevices));
    LObject.AddPair('machine_fingerprint', TJSONString.Create(AMachineFingerprint));
    LObject.AddPair('site_id', TJSONString.Create(ASiteID));
    LObject.AddPair('issued_at', TJSONString.Create(AIssuedAt));
    LObject.AddPair('expires_at', TJSONString.Create(AExpiresAt));
    LFeatures := TJSONArray.Create;
    for LFeature in AFeatures do
      LFeatures.AddElement(TJSONString.Create(LFeature));
    LObject.AddPair('features', LFeatures);
    Result := LObject.ToJSON;
  finally
    LObject.Free;
  end;
end;

class function TDeepSyncOfflineLicense.BuildPayload(const AAppID: string;
  AEdition: TDeepSyncEdition; AMaxDevices: Integer;
  const AMachineFingerprint, ASiteID: string;
  AIssuedAt, AExpiresAt: TDateTime; const AFeatures: TArray<string>): string;
var
  LExpiresAt: string;
begin
  if AExpiresAt <= 0 then
    LExpiresAt := ''
  else
    LExpiresAt := EncodeUtc(AExpiresAt);
  Result := BuildPayload(AAppID, EditionToText(AEdition), AMaxDevices,
    AMachineFingerprint, ASiteID, EncodeUtc(AIssuedAt), LExpiresAt, AFeatures);
end;

class function TDeepSyncOfflineLicense.ValidateFeatureSet(
  AEdition: TDeepSyncEdition; const AFeatures: TArray<string>;
  out AError: string): Boolean;
var
  LFeature: TDeepSyncFeature;
  LName: string;
  LFound: Boolean;
begin
  AError := '';
  for LName in AFeatures do
  begin
    LFound := False;
    for LFeature := Low(TDeepSyncFeature) to High(TDeepSyncFeature) do
      if SameText(LName, FEATURE_NAMES[LFeature]) then
      begin
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      AError := 'Unknown license feature: ' + LName;
      Exit(False);
    end;
  end;

  if AEdition = dePro then
  begin
    if not ContainsFeature(AFeatures, 's3_sync') or
       not ContainsFeature(AFeatures, 'airgap') or
       not ContainsFeature(AFeatures, 'config_transfer') then
    begin
      AError := 'Professional license is missing required features';
      Exit(False);
    end;
    if ContainsFeature(AFeatures, 'service_install') or
       ContainsFeature(AFeatures, 'audit_export') or
       ContainsFeature(AFeatures, 'private_discovery') then
    begin
      AError := 'Professional license contains enterprise-only features';
      Exit(False);
    end;
  end
  else if AEdition = deEnterprise then
  begin
    for LFeature := Low(TDeepSyncFeature) to High(TDeepSyncFeature) do
      if not ContainsFeature(AFeatures, FEATURE_NAMES[LFeature]) then
      begin
        AError := 'Enterprise license is missing feature: ' + FEATURE_NAMES[LFeature];
        Exit(False);
      end;
  end;
  Result := True;
end;

class function TDeepSyncOfflineLicense.Verify(const ALicenseJson: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string;
  const APublicKeyPEM: string): Boolean;
begin
  Result := VerifyInternal(ALicenseJson, AInfo, AError, APublicKeyPEM, '');
end;

{$IFDEF DEBUG}
class function TDeepSyncOfflineLicense.VerifyForTest(const ALicenseJson: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string;
  const APublicKeyPEM, AExpectedMachineFingerprint: string): Boolean;
begin
  Result := VerifyInternal(ALicenseJson, AInfo, AError, APublicKeyPEM,
    AExpectedMachineFingerprint);
end;
{$ENDIF}

class function TDeepSyncOfflineLicense.VerifyInternal(const ALicenseJson: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string;
  const APublicKeyPEM, AExpectedMachineFingerprint: string): Boolean;
var
  LObject: TJSONObject;
  LVerifier: TRSAVerifier;
  LPair: TJSONPair;
  LAppID, LEditionText, LMachine, LSite, LIssuedText, LExpiresText, LSignature: string;
  LFeatures: TArray<string>;
  LMaxDevices: Integer;
  LCanonical, LPublicKey, LExpectedMachine: string;
  LEditionValue: TDeepSyncEdition;
  LIssuedAt, LExpiresAt, LNow: TDateTime;
  I: Integer;
begin
  AInfo := Default(TDeepSyncLicenseInfo);
  AError := '';
  Result := False;
  LObject := nil;
  LVerifier := nil;
  try
    try
      LObject := TJSONObject.ParseJSONValue(ALicenseJson) as TJSONObject;
    if LObject = nil then
    begin
      AError := 'License must be a JSON object';
      Exit;
    end;
    if LObject.Count <> 9 then
    begin
      AError := 'License field count is invalid';
      Exit;
    end;
    for I := 0 to LObject.Count - 1 do
    begin
      LPair := LObject.Pairs[I];
      if not IsAllowedJSONName(LPair.JsonString.Value) then
      begin
        AError := 'Unknown license field: ' + LPair.JsonString.Value;
        Exit;
      end;
    end;

    if not TryReadJSONString(LObject, 'app_id', LAppID) or
       not TryReadJSONString(LObject, 'edition', LEditionText) or
       not TryReadJSONInteger(LObject, 'max_devices', LMaxDevices) or
       not TryReadJSONString(LObject, 'machine_fingerprint', LMachine) or
       not TryReadJSONString(LObject, 'site_id', LSite) or
       not TryReadJSONString(LObject, 'issued_at', LIssuedText) or
       not TryReadJSONString(LObject, 'expires_at', LExpiresText) or
       not TryReadJSONString(LObject, 'signature', LSignature) or
       not TryReadJSONFeatures(LObject, LFeatures) then
    begin
      AError := 'License field type is invalid';
      Exit;
    end;

    LCanonical := BuildPayload(LAppID, LEditionText, LMaxDevices, LMachine, LSite,
      LIssuedText, LExpiresText, LFeatures);
    LPublicKey := APublicKeyPEM;
    if LPublicKey = '' then
      LPublicKey := LICENSE_PUBLIC_KEY_PEM;
    LVerifier := TRSAVerifier.Create;
    if not LVerifier.LoadPublicKeyPEM(LPublicKey) then
    begin
      AError := 'Unable to load license public key';
      Exit;
    end;
    if not LVerifier.VerifySignature(LCanonical, LSignature) then
    begin
      AError := 'License signature is invalid';
      Exit;
    end;

    if LAppID <> 'deepsync' then
    begin
      AError := 'License app_id is invalid';
      Exit;
    end;
    if not EditionFromText(LEditionText, LEditionValue) then
    begin
      AError := 'License edition is invalid';
      Exit;
    end;
    if LMaxDevices <= 0 then
    begin
      AError := 'License max_devices is invalid';
      Exit;
    end;
    if not TryDecodeUtc(LIssuedText, LIssuedAt) or (LIssuedAt <= 0) then
    begin
      AError := 'License issued_at is invalid';
      Exit;
    end;
    if LExpiresText = '' then
      LExpiresAt := 0
    else if not TryDecodeUtc(LExpiresText, LExpiresAt) or
            (LExpiresAt <= LIssuedAt) then
    begin
      AError := 'License expires_at is invalid';
      Exit;
    end;

    LNow := AdvanceWatermark(LICENSE_WATERMARK_SECRET);
    if LIssuedAt > LNow + 5 / 1440 then
    begin
      AError := 'License issued_at is in the future';
      Exit;
    end;
    if (LExpiresAt > 0) and (LNow >= LExpiresAt) then
    begin
      AError := 'License has expired';
      Exit;
    end;

    if not IsHexFingerprint(LMachine) then
    begin
      AError := 'License requires a valid machine_fingerprint';
      Exit;
    end;
    try
      LExpectedMachine := AExpectedMachineFingerprint;
      if LExpectedMachine = '' then
        LExpectedMachine := TMachineIdentityProvider.Fingerprint;
      if not SameText(LMachine, LExpectedMachine) then
      begin
        AError := 'License machine fingerprint does not match';
        Exit;
      end;
    except
      on E: Exception do
      begin
        AError := 'Machine identity is unavailable: ' + E.Message;
        Exit;
      end;
    end;
    if Length(LSite) > 128 then
    begin
      AError := 'License site_id is too long';
      Exit;
    end;
    if not ValidateFeatureSet(LEditionValue, LFeatures, AError) then
      Exit;

    AInfo.Edition := LEditionValue;
    AInfo.MaxDevices := LMaxDevices;
    AInfo.MachineFingerprint := LMachine;
    AInfo.SiteID := LSite;
    AInfo.IssuedAt := LIssuedAt;
    AInfo.ExpiresAt := LExpiresAt;
    AInfo.Features := Copy(LFeatures, 0, Length(LFeatures));
    Result := True;
  finally
    LVerifier.Free;
    LObject.Free;
  end;
except
  on E: Exception do
    AError := E.Message;
end;
end;

class function TDeepSyncOfflineLicense.ImportFileInternal(
  const APublicKeyPEM, AExpectedMachineFingerprint, AFileName: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean;
var
  LJson: string;
begin
  AInfo := Default(TDeepSyncLicenseInfo);
  AError := '';
  Result := False;
  if not SecurityReady then
  begin
    AError := 'DeepBase security is unavailable';
    Exit;
  end;
  try
    LJson := TFile.ReadAllText(AFileName, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      AError := 'Unable to read license file: ' + E.Message;
      Exit;
    end;
  end;
  if APublicKeyPEM = '' then
    Result := Verify(LJson, AInfo, AError)
  else
  begin
    {$IFDEF DEBUG}
    Result := VerifyForTest(LJson, AInfo, AError, APublicKeyPEM,
      AExpectedMachineFingerprint);
    {$ELSE}
    AError := 'Test license verification is unavailable';
    Exit;
    {$ENDIF}
  end;
  if not Result then
    Exit;
  DeepBase.Security.SaveSecret(LICENSE_SECRET, LJson, 'DeepSync offline license');
  Result := True;
end;

class function TDeepSyncOfflineLicense.ImportFile(const AFileName: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean;
begin
  Result := ImportFileInternal('', '', AFileName, AInfo, AError);
end;

{$IFDEF DEBUG}
class function TDeepSyncOfflineLicense.ImportFileForTest(const AFileName,
  APublicKeyPEM, AExpectedMachineFingerprint: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean;
begin
  Result := ImportFileInternal(APublicKeyPEM, AExpectedMachineFingerprint,
    AFileName, AInfo, AError);
end;
{$ENDIF}

class function TDeepSyncOfflineLicense.LoadStoredInternal(
  const APublicKeyPEM, AExpectedMachineFingerprint: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean;
var
  LJson: string;
begin
  AInfo := Default(TDeepSyncLicenseInfo);
  AError := '';
  Result := False;
  if not SecurityReady or not DeepBase.Security.SecretExists(LICENSE_SECRET) then
    Exit;
  LJson := DeepBase.Security.LoadSecret(LICENSE_SECRET);
  if LJson = '' then
  begin
    AError := 'Stored license is empty';
    Exit;
  end;
  if APublicKeyPEM = '' then
    Result := Verify(LJson, AInfo, AError)
  else
  begin
    {$IFDEF DEBUG}
    Result := VerifyForTest(LJson, AInfo, AError, APublicKeyPEM,
      AExpectedMachineFingerprint);
    {$ELSE}
    AError := 'Test license verification is unavailable';
    Exit;
    {$ENDIF}
  end;
end;

class function TDeepSyncOfflineLicense.LoadStored(out AInfo: TDeepSyncLicenseInfo;
  out AError: string): Boolean;
begin
  Result := LoadStoredInternal('', '', AInfo, AError);
end;

{$IFDEF DEBUG}
class function TDeepSyncOfflineLicense.LoadStoredForTest(const APublicKeyPEM,
  AExpectedMachineFingerprint: string; out AInfo: TDeepSyncLicenseInfo;
  out AError: string): Boolean;
begin
  Result := LoadStoredInternal(APublicKeyPEM, AExpectedMachineFingerprint,
    AInfo, AError);
end;
{$ENDIF}

class function TDeepSyncOfflineLicense.StartTrial(out AError: string): Boolean;
var
  LStartText: string;
  LNow: TDateTime;
begin
  AError := '';
  Result := False;
  if not SecurityReady then
  begin
    AError := 'DeepBase security is unavailable';
    Exit;
  end;
  if DeepBase.Security.SecretExists(TRIAL_START_SECRET) then
  begin
    Result := IsTrialActive;
    if not Result then
      AError := 'Offline trial is unavailable or expired';
    Exit;
  end;
  LNow := TDeepBaseTimeSource.Shared.Now;
  LStartText := EncodeUtc(LNow);
  DeepBase.Security.SaveSecret(TRIAL_START_SECRET, LStartText,
    'DeepSync offline trial start');
  DeepBase.Security.SaveSecret(TRIAL_WATERMARK_SECRET, LStartText,
    'DeepSync offline trial monotonic watermark');
  TDeepBaseTimeSource.Shared.SeedWatermark(LNow);
  Result := True;
end;

class procedure TDeepSyncOfflineLicense.AbortTrial;
begin
  if not SecurityReady then
    Exit;
  // 钉住的 DeepBase.Security 只导出 LoadSecret/SaveSecret/SecretExists，没有 DeleteSecret；
  // 删除等价物是把开始时间写成"不可解析"，TrialStart 解析失败即视为无试用。
  DeepBase.Security.SaveSecret(TRIAL_START_SECRET, '',
    'DeepSync offline trial aborted');
  DeepBase.Security.SaveSecret(TRIAL_WATERMARK_SECRET, '',
    'DeepSync offline trial aborted');
end;

class function TDeepSyncOfflineLicense.TrialStart(out AStart: TDateTime): Boolean;
var
  LStartText, LWatermarkText: string;
  LWatermark: TDateTime;
begin
  AStart := 0;
  Result := False;
  if not SecurityReady or not DeepBase.Security.SecretExists(TRIAL_START_SECRET) then
    Exit;
  LStartText := DeepBase.Security.LoadSecret(TRIAL_START_SECRET);
  if not TryDecodeUtc(LStartText, AStart) then
    Exit;
  LWatermarkText := DeepBase.Security.LoadSecret(TRIAL_WATERMARK_SECRET);
  if TryDecodeUtc(LWatermarkText, LWatermark) then
    TDeepBaseTimeSource.Shared.SeedWatermark(Max(AStart, LWatermark));
  Result := True;
end;

class function TDeepSyncOfflineLicense.TrialActiveAt(const AStart,
  ANow: TDateTime): Boolean;
begin
  Result := (AStart > 0) and (ANow >= AStart - 1 / 1440) and
    (ANow < AStart + TRIAL_DAYS);
end;

class function TDeepSyncOfflineLicense.TrialDaysRemainingAt(const AStart,
  ANow: TDateTime): Integer;
var
  LRemaining: Double;
begin
  if not TrialActiveAt(AStart, ANow) then
    Exit(0);
  LRemaining := Ceil(AStart + TRIAL_DAYS - ANow);
  Result := Max(1, Trunc(LRemaining));
end;

class function TDeepSyncOfflineLicense.IsTrialActive: Boolean;
var
  LStart: TDateTime;
begin
  Result := False;
  try
    Result := TrialStart(LStart) and
      TrialActiveAt(LStart, AdvanceWatermark(TRIAL_WATERMARK_SECRET));
  except
    Result := False;
  end;
end;

class function TDeepSyncOfflineLicense.TrialDaysRemaining: Integer;
var
  LStart: TDateTime;
begin
  Result := 0;
  try
    if TrialStart(LStart) then
      Result := TrialDaysRemainingAt(LStart,
        AdvanceWatermark(TRIAL_WATERMARK_SECRET));
  except
    Result := 0;
  end;
end;

class destructor TDeepSyncUnlock.Destroy;
begin
  FreeAndNil(FInstance);
end;

constructor TDeepSyncUnlock.Create;
begin
  inherited Create;
  Initialize('', '');
end;

{$IFDEF DEBUG}
constructor TDeepSyncUnlock.Create(const APublicKeyPEM,
  AMachineFingerprint: string);
begin
  inherited Create;
  Initialize(APublicKeyPEM, AMachineFingerprint);
end;

class function TDeepSyncUnlock.CreateForTest(const APublicKeyPEM,
  AMachineFingerprint: string): TDeepSyncUnlock;
begin
  Result := TDeepSyncUnlock.Create(APublicKeyPEM, AMachineFingerprint);
end;
{$ENDIF}

procedure TDeepSyncUnlock.Initialize(const APublicKeyPEM,
  AMachineFingerprint: string);
var
  LError: string;
begin
  FLicensing := TDeepLicensing.Create(DeepSyncLicensingConfig);
  try
    if APublicKeyPEM = '' then
      FOfflineLicenseValid := TDeepSyncOfflineLicense.LoadStored(
        FOfflineLicenseInfo, LError)
    else
    begin
      {$IFDEF DEBUG}
      FOfflineLicenseValid := TDeepSyncOfflineLicense.LoadStoredForTest(
        APublicKeyPEM, AMachineFingerprint, FOfflineLicenseInfo, LError);
      {$ELSE}
      FOfflineLicenseValid := False;
      {$ENDIF}
    end;
  except
    FOfflineLicenseValid := False;
  end;
  FAirGappedMode := FOfflineLicenseValid or
    TDeepSyncOfflineLicense.IsTrialActive or
    DeepBase.Config.GetConfigBool('Network.AirGappedMode', False);
  if not FAirGappedMode then
  begin
    FLicensing.Initialize;
    FLicensing.StartTrial;
  end;
end;

destructor TDeepSyncUnlock.Destroy;
begin
  try
    TDeepSyncOfflineLicense.PersistWatermarks;
  except
  end;
  FreeAndNil(FLicensing);
  inherited;
end;

class function TDeepSyncUnlock.Instance: TDeepSyncUnlock;
begin
  if FInstance = nil then
    FInstance := TDeepSyncUnlock.Create;
  Result := FInstance;
end;

function TDeepSyncUnlock.IsPro: Boolean;
begin
  if IsOfflineLicenseActive then
    Result := FOfflineLicenseInfo.Edition in [dePro, deEnterprise]
  else if TDeepSyncOfflineLicense.IsTrialActive then
    Result := True
  else if FAirGappedMode then
    Result := False
  else
    Result := FLicensing.GetTier = ltPro;
end;

function TDeepSyncUnlock.GetUnlockLevel: TUnlockLevel;
begin
  if IsPro then
    Result := ulShare
  else
    Result := ulFree;
end;

function TDeepSyncUnlock.IsUnlocked: Boolean;
begin
  Result := IsFullyUnlocked;
end;

function TDeepSyncUnlock.IsFullyUnlocked: Boolean;
begin
  Result := IsPro;
end;

function TDeepSyncUnlock.ApplyUnlockCode(const Code: string; out ErrorMsg: string): Boolean;
begin
  if FAirGappedMode then
  begin
    ErrorMsg := Tr('Upgrade.OfflineLicenseRequired', '此功能需要离线许可证');
    Exit(False);
  end;
  Result := FLicensing.ApplyUnlockCode(Code, ErrorMsg);
end;

function TDeepSyncUnlock.ValidateCode(const Code: string;
  out Info: TUnlockInfo): TUnlockValidationStatus;
begin
  if FAirGappedMode then
  begin
    Info := Default(TUnlockInfo);
    Exit(uvsInvalidFormat);
  end;
  Result := FLicensing.ValidateUnlockCode(Code, Info);
end;

function TDeepSyncUnlock.ActivateAirGappedMode(out AError: string): Boolean;
begin
  AError := '';
  if not HasFeature(dfAirGappedMode) then
  begin
    AError := Tr('Upgrade.FeatureUnavailable', '当前版本不可用此功能');
    Exit(False);
  end;
  try
    DeepBase.Config.SetConfigBool('Network.AirGappedMode', True);
    AppConfig.SetValue('Network', 'AirGappedMode', True);
    FAirGappedMode := True;
    Result := True;
  except
    on E: Exception do
    begin
      AError := 'Unable to persist air-gapped network policy: ' + E.Message;
      Result := False;
    end;
  end;
end;

function TDeepSyncUnlock.ImportOfflineLicenseFileInternal(const AFileName,
  APublicKeyPEM, AMachineFingerprint: string; out ErrorMsg: string): Boolean;
var
  OldSecretExists: Boolean;
  OldSecret, RollbackErrors: string;
  OldOfflineLicenseValid: Boolean;
  OldOfflineLicenseInfo: TDeepSyncLicenseInfo;
  OldAirGappedMode: Boolean;
  OldPersistedAirGappedMode: Boolean;
  OldAppAirGappedMode: Variant;
  NewInfo: TDeepSyncLicenseInfo;
  Imported: Boolean;
begin
  Result := False;
  ErrorMsg := '';
  OldSecretExists := SecurityReady and
    DeepBase.Security.SecretExists(TDeepSyncOfflineLicense.LICENSE_SECRET);
  if OldSecretExists then
    OldSecret := DeepBase.Security.LoadSecret(TDeepSyncOfflineLicense.LICENSE_SECRET)
  else
    OldSecret := '';
  OldOfflineLicenseValid := FOfflineLicenseValid;
  OldOfflineLicenseInfo := FOfflineLicenseInfo;
  OldAirGappedMode := FAirGappedMode;
  OldPersistedAirGappedMode := DeepBase.Config.GetConfigBool(
    'Network.AirGappedMode', False);
  OldAppAirGappedMode := AppConfig.GetValue('Network', 'AirGappedMode', False);

  try
    {$IFDEF DEBUG}
    if APublicKeyPEM <> '' then
      Imported := TDeepSyncOfflineLicense.ImportFileForTest(AFileName,
        APublicKeyPEM, AMachineFingerprint, NewInfo, ErrorMsg)
    else
    {$ENDIF}
      Imported := TDeepSyncOfflineLicense.ImportFile(AFileName, NewInfo, ErrorMsg);
    if not Imported then
      Exit;
    FOfflineLicenseInfo := NewInfo;
    FOfflineLicenseValid := True;
    if not ActivateAirGappedMode(ErrorMsg) then
      raise Exception.Create(ErrorMsg);
  except
    on E: Exception do
    begin
      FOfflineLicenseValid := OldOfflineLicenseValid;
      FOfflineLicenseInfo := OldOfflineLicenseInfo;
      FAirGappedMode := OldAirGappedMode;
      RollbackErrors := '';
      if SecurityReady then
      begin
        try
          DeepBase.Security.SaveSecret(TDeepSyncOfflineLicense.LICENSE_SECRET,
            OldSecret, 'DeepSync offline license rollback');
        except
          on E: Exception do
            RollbackErrors := RollbackErrors + 'secret: ' + E.Message + '; ';
        end;
      end;
      try
        DeepBase.Config.SetConfigBool('Network.AirGappedMode',
          OldPersistedAirGappedMode);
      except
        on E: Exception do
          RollbackErrors := RollbackErrors + 'persisted policy: ' + E.Message + '; ';
      end;
      try
        AppConfig.SetValue('Network', 'AirGappedMode', OldAppAirGappedMode);
      except
        on E: Exception do
          RollbackErrors := RollbackErrors + 'runtime policy: ' + E.Message + '; ';
      end;
      if RollbackErrors = '' then
        ErrorMsg := 'Offline license import failed; previous state restored: ' + E.Message
      else
        ErrorMsg := 'Offline license import failed; rollback incomplete: ' +
          E.Message + '; ' + RollbackErrors;
      Exit;
    end;
  end;
  Result := True;
end;

function TDeepSyncUnlock.ImportOfflineLicenseFile(const AFileName: string;
  out ErrorMsg: string): Boolean;
begin
  Result := ImportOfflineLicenseFileInternal(AFileName, '', '', ErrorMsg);
end;

{$IFDEF DEBUG}
function TDeepSyncUnlock.ImportOfflineLicenseFileForTest(const AFileName,
  APublicKeyPEM, AMachineFingerprint: string; out ErrorMsg: string): Boolean;
begin
  Result := ImportOfflineLicenseFileInternal(AFileName, APublicKeyPEM,
    AMachineFingerprint, ErrorMsg);
end;
{$ENDIF}

function TDeepSyncUnlock.StartOfflineTrial(out ErrorMsg: string): Boolean;
begin
  if not TDeepSyncOfflineLicense.StartTrial(ErrorMsg) then
    Exit(False);
  if not ActivateAirGappedMode(ErrorMsg) then
  begin
    // 试用起点一旦落盘就会把 14 天算在用户头上，授权失败必须整笔撤销。
    TDeepSyncOfflineLicense.AbortTrial;
    Exit(False);
  end;
  Result := True;
end;

function TDeepSyncUnlock.IsOfflineLicenseActive: Boolean;
begin
  Result := False;
  try
    Result := FOfflineLicenseValid and
      ((FOfflineLicenseInfo.ExpiresAt = 0) or
       (TDeepSyncOfflineLicense.LicenseNow <
        FOfflineLicenseInfo.ExpiresAt));
  except
    Result := False;
  end;
end;

function TDeepSyncUnlock.IsOfflineTrialActive: Boolean;
begin
  Result := TDeepSyncOfflineLicense.IsTrialActive;
end;

function TDeepSyncUnlock.TrialDaysRemaining: Integer;
begin
  Result := TDeepSyncOfflineLicense.TrialDaysRemaining;
end;

function TDeepSyncUnlock.HasOfflineFeature(AFeature: TDeepSyncFeature): Boolean;
var
  LName: string;
begin
  LName := FEATURE_NAMES[AFeature];
  Result := ContainsFeature(FOfflineLicenseInfo.Features, LName);
end;

function TDeepSyncUnlock.HasFeature(AFeature: TDeepSyncFeature): Boolean;
begin
  if TDeepSyncOfflineLicense.IsTrialActive then
    Exit(True);
  if IsOfflineLicenseActive then
    Exit(HasOfflineFeature(AFeature));
  if FAirGappedMode then
    Exit(False);
  case AFeature of
    dfS3Sync, dfAirGappedMode, dfConfigTransfer, dfUnlimitedSync:
      Result := FLicensing.GetTier = ltPro;
  else
    Result := False;
  end;
end;

function TDeepSyncUnlock.GetQuota(const AQuotaCode: string): Integer;
var
  LDef: TLicensingFeatureDef;
begin
  if TDeepSyncOfflineLicense.IsTrialActive then
    Exit(LICENSING_UNLIMITED);
  if IsOfflineLicenseActive then
  begin
    if SameText(AQuotaCode, 'remote_devices') then
      Result := FOfflineLicenseInfo.MaxDevices
    else
      Result := LICENSING_UNLIMITED;
    Exit;
  end;
  if FAirGappedMode then
  begin
    Result := 0;
    for LDef in DeepSyncLicensingConfig.FeatureDefs do
      if SameText(LDef.Code, AQuotaCode) then
        Exit(LDef.FreeInt);
    Exit;
  end;
  Result := FLicensing.GetQuota(AQuotaCode);
end;

function TDeepSyncUnlock.GetStatusText: string;
begin
  if IsOfflineLicenseActive then
  begin
    if FOfflineLicenseInfo.Edition = deEnterprise then
      Result := Tr('Unlock.Enterprise', '企业版')
    else
      Result := Tr('Unlock.Pro', '专业版');
  end
  else if IsOfflineTrialActive then
    Result := Tr('Unlock.Trial', '试用版')
  else if not FAirGappedMode and (FLicensing.GetTier = ltPro) then
    Result := Tr('Unlock.Pro', '专业版')
  else
    Result := Tr('Unlock.Free', '免费版');
end;

end.
