unit uSyncHighPerfEngine;

{*******************************************************************************
  DeepSync High-Performance NTFS / UAC Engine (Tier-0 Default, Tier-1 Opt-In)

  DS-WP1B scope:
    - Zero-UAC default cold start: semStandardTier0
    - Read-only NTFS volume + SCM service probe (DeepSyncAgent / DeepBaseFsIndexSvc)
    - Real DeepBase.FS.IndexClient (TDbFsIndexClient) integration:
        * StreamScanTree (native ScanTree MetaAvailable fast path with
          TryStatLocalFile fallback only when not MetaAvailable, UTF-16LE B64
          decoding, PolicyDigest round-trip, catch-up Changes)
        * QueryChanges (delta events + ReconcileScopes + ResyncRequired)
        * Strict Fail-Closed on erAccessDenied / erUntrustedServer /
          erServiceTransitioning / erVersionMismatch / erProtocolError
        * Tier-0 fallback ONLY on erServiceNotInstalled / erServiceStopped
          when AllowTier0Fallback = True
    - Explicit UAC enable/disable script launcher (ShellExecuteExW 'runas')
      with injectable executor for headless testing
    - P1-05 legacy ignore rule translator targeting DeepBase.FS.Glob (TDbGlob)

  FCIS constraint: zero FireDAC.* / Data.DB / VCL.* / FMX.* imports in src/core/.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.IOUtils,
  Winapi.Windows,
  Winapi.ShellAPI,
  DeepBase.FS.Glob,
  DeepBase.FS.IndexContract,
  DeepBase.FS.IndexClient,
  DeepBase.IPC.NamedPipe,
  uLogger;

const
  DEEPSYNC_AGENT_SERVICE_NAME = 'DeepSyncAgent';
  DEEPINDEX_USN_SERVICE_NAME = DB_FS_INDEX_SERVICE_NAME;
  DEFAULT_UAC_WAIT_TIMEOUT_MS = 60000;

type
  TSyncEngineMode = (
    semStandardTier0,
    semHighPerfNtfsTier1,
    semHighPerfUnavailable
  );

  TSyncFastIndexCapabilities = record
    RootPath: string;
    FileSystemName: string;
    IsNtfsVolume: Boolean;
    AgentServiceInstalled: Boolean;
    AgentServiceRunning: Boolean;
    UsnServiceInstalled: Boolean;
    UsnServiceRunning: Boolean;
    IsNtfsUsnBackendReady: Boolean;
    EffectiveMode: TSyncEngineMode;
    DiagnosticNote: string;
  end;

  TSyncUacResult = record
    Succeeded: Boolean;
    CancelledByUser: Boolean;
    ExitCode: DWORD;
    ScriptPath: string;
    ModeAfter: TSyncEngineMode;
    MessageText: string;
  end;

  TSyncFastScanItem = record
    AbsPath: string;
    RelativePath: string;
    FileSize: Int64;
    ModifiedTime: TDateTime;
    IsDir: Boolean;
    MetaFromIndex: Boolean;
  end;

  TSyncFastScanBatchCallback = reference to function(
    const AItems: TArray<TSyncFastScanItem>): Boolean;

  TSyncFastScanResult = record
    UsedTier1: Boolean;
    FallbackToTier0: Boolean;
    FailClosed: Boolean;
    Ok: Boolean;
    SafeForReconcile: Boolean;
    ResyncRequired: Boolean;
    Cursor: TDbFsCursor;
    ScannedCount: UInt64;
    CatchUpScopes: TArray<string>;
    ErrorReason: TDbFsErrorReason;
    CompletenessReasons: TDbFsCompletenessReasons;
    ErrorMessage: string;
  end;

  TSyncFastChangesResult = record
    UsedTier1: Boolean;
    FallbackToTier0: Boolean;
    FailClosed: Boolean;
    Ok: Boolean;
    SafeForReconcile: Boolean;
    ResyncRequired: Boolean;
    RootIdentityChanged: Boolean;
    Cursor: TDbFsCursor;
    Events: TArray<TDbFsChangeEvent>;
    ReconcileScopes: TArray<string>;
    ErrorReason: TDbFsErrorReason;
    CompletenessReasons: TDbFsCompletenessReasons;
    ErrorMessage: string;
  end;

  TIndexClientFactory = reference to function: IDbFsIndexClient;

  TUacShellExecutor = reference to function(const AScriptPath, AParameters: string;
    ATimeoutMs: Cardinal; out AExitCode: DWORD; out ACancelledByUser: Boolean;
    out AErrorText: string): Boolean;

  ISyncFastIndexProvider = interface
    ['{5D764538-E1F8-4AD7-A821-7FF03153C697}']
    function GetEngineMode: TSyncEngineMode;
    function ProbeCapabilities(const ARootPath: string): TSyncFastIndexCapabilities;
    function IsAvailableForRoot(const ARootPath: string): Boolean;
    function QueryEffectiveMode(const ARootPath: string): TSyncEngineMode;
    function RequestEnableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function RequestDisableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function StreamScanTree(const ARootPath: string;
      const AExcludeGlobs: TArray<string>;
      const AOnBatch: TSyncFastScanBatchCallback;
      const APolicyDigest: string = ''): TSyncFastScanResult;
    function QueryChanges(const ARootPath: string;
      const ACursor: TDbFsCursor;
      AMaxEvents: Integer = 1024;
      const APolicyDigest: string = ''): TSyncFastChangesResult;
  end;

  TStandardTier0FallbackProvider = class(TInterfacedObject, ISyncFastIndexProvider)
  private
    FScriptsDir: string;
    FUacExecutor: TUacShellExecutor;
    function ResolveScriptPath(const AFileName: string): string;
    function ExecuteUacScript(const AFileName, AActionLabel: string;
      const ATimeoutMs: Cardinal): TSyncUacResult;
  public
    constructor Create(const AScriptsDir: string = '';
      const AUacExecutor: TUacShellExecutor = nil);
    function GetEngineMode: TSyncEngineMode;
    function ProbeCapabilities(const ARootPath: string): TSyncFastIndexCapabilities;
    function IsAvailableForRoot(const ARootPath: string): Boolean;
    function QueryEffectiveMode(const ARootPath: string): TSyncEngineMode;
    function RequestEnableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function RequestDisableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function StreamScanTree(const ARootPath: string;
      const AExcludeGlobs: TArray<string>;
      const AOnBatch: TSyncFastScanBatchCallback;
      const APolicyDigest: string = ''): TSyncFastScanResult;
    function QueryChanges(const ARootPath: string;
      const ACursor: TDbFsCursor;
      AMaxEvents: Integer = 1024;
      const APolicyDigest: string = ''): TSyncFastChangesResult;
  end;

  TDeepBaseFsIndexProvider = class(TInterfacedObject, ISyncFastIndexProvider)
  private
    FScriptsDir: string;
    FUacExecutor: TUacShellExecutor;
    FClientFactory: TIndexClientFactory;
    FAllowTier0Fallback: Boolean;
    function CreateClient: IDbFsIndexClient;
    function ResolveScriptPath(const AFileName: string): string;
    function ExecuteUacScript(const AFileName, AActionLabel: string;
      const ATimeoutMs: Cardinal): TSyncUacResult;
    function CanShortCircuitStoppedService(const ARootPath: string;
      out AErrReason: TDbFsErrorReason; out AErrMsg: string): Boolean;
  public
    constructor Create(const AScriptsDir: string = '';
      const AUacExecutor: TUacShellExecutor = nil;
      const AClientFactory: TIndexClientFactory = nil;
      AAllowTier0Fallback: Boolean = True);
    function GetEngineMode: TSyncEngineMode;
    function ProbeCapabilities(const ARootPath: string): TSyncFastIndexCapabilities;
    function IsAvailableForRoot(const ARootPath: string): Boolean;
    function QueryEffectiveMode(const ARootPath: string): TSyncEngineMode;
    function RequestEnableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function RequestDisableHighPerfModeUac(const ATimeoutMs: Cardinal = DEFAULT_UAC_WAIT_TIMEOUT_MS): TSyncUacResult;
    function StreamScanTree(const ARootPath: string;
      const AExcludeGlobs: TArray<string>;
      const AOnBatch: TSyncFastScanBatchCallback;
      const APolicyDigest: string = ''): TSyncFastScanResult;
    function QueryChanges(const ARootPath: string;
      const ACursor: TDbFsCursor;
      AMaxEvents: Integer = 1024;
      const APolicyDigest: string = ''): TSyncFastChangesResult;
  end;

function CreateDefaultHighPerfProvider(const AScriptsDir: string = ''): ISyncFastIndexProvider;
function IsTier0FallbackAllowed(AErrReason: TDbFsErrorReason;
  AAllowTier0Fallback: Boolean): Boolean;
function IsStrictFailClosedError(AErrReason: TDbFsErrorReason): Boolean;
function FileTimeUtcUInt64ToLocalDateTime(AUtcFileTime: UInt64;
  out ALocalTime: TDateTime): Boolean;
function TryStatLocalFile(const AAbsPath: string; out ASize: Int64;
  out AMtime: TDateTime): Boolean;
function TranslateLegacyIgnoreToGlobs(const APatterns: TArray<string>): TArray<string>;
function MatchesAnyTranslatedGlob(const APath: string; const AGlobs: TArray<string>;
  AIgnoreCase: Boolean = True): Boolean;
function DefaultRunElevatedScript(const AScriptPath, AParameters: string;
  ATimeoutMs: Cardinal; out AExitCode: DWORD; out ACancelledByUser: Boolean;
  out AErrorText: string): Boolean;

implementation

const
  SC_MANAGER_CONNECT_ACCESS = $0001;
  SERVICE_QUERY_STATUS_ACCESS = $0004;
  SERVICE_STOPPED_STATE = $00000001;
  SERVICE_RUNNING_STATE = $00000004;
  ENABLE_SCRIPT_NAME = 'enable-highperf-uac.cmd';
  DISABLE_SCRIPT_NAME = 'disable-highperf-uac.cmd';
  WIN32_ERROR_SERVICE_DOES_NOT_EXIST = 1060;

type
  TWinServiceStatusQuery = record
    dwServiceType: DWORD;
    dwCurrentState: DWORD;
    dwControlsAccepted: DWORD;
    dwWin32ExitCode: DWORD;
    dwServiceSpecificExitCode: DWORD;
    dwCheckPoint: DWORD;
    dwWaitHint: DWORD;
  end;

function OpenSCManagerW(lpMachineName, lpDatabaseName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall; external 'advapi32.dll' name 'OpenSCManagerW';
function OpenServiceW(hSCManager: THandle; lpServiceName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall; external 'advapi32.dll' name 'OpenServiceW';
function QueryServiceStatus(hService: THandle;
  var lpServiceStatus: TWinServiceStatusQuery): BOOL; stdcall; external 'advapi32.dll' name 'QueryServiceStatus';
function CloseServiceHandle(hSCObject: THandle): BOOL; stdcall; external 'advapi32.dll' name 'CloseServiceHandle';

procedure ProbeWindowsServiceState(const AServiceName: string;
  out AInstalled, ARunning: Boolean; out AState: DWORD; out AOpenError: DWORD);
var
  Scm, Svc: THandle;
  Status: TWinServiceStatusQuery;
begin
  AInstalled := False;
  ARunning := False;
  AState := 0;
  AOpenError := 0;
  Scm := OpenSCManagerW(nil, nil, SC_MANAGER_CONNECT_ACCESS);
  if Scm = 0 then
  begin
    AOpenError := GetLastError;
    Exit;
  end;
  try
    Svc := OpenServiceW(Scm, PWideChar(AServiceName), SERVICE_QUERY_STATUS_ACCESS);
    if Svc = 0 then
    begin
      AOpenError := GetLastError;
      Exit;
    end;
    try
      AInstalled := True;
      FillChar(Status, SizeOf(Status), 0);
      if QueryServiceStatus(Svc, Status) then
      begin
        AState := Status.dwCurrentState;
        ARunning := Status.dwCurrentState = SERVICE_RUNNING_STATE;
      end
      else
        AOpenError := GetLastError;
    finally
      CloseServiceHandle(Svc);
    end;
  finally
    CloseServiceHandle(Scm);
  end;
end;

function IsTier0FallbackAllowed(AErrReason: TDbFsErrorReason;
  AAllowTier0Fallback: Boolean): Boolean;
begin
  Result := CanFallbackToTier0(AErrReason, AAllowTier0Fallback);
end;

function IsStrictFailClosedError(AErrReason: TDbFsErrorReason): Boolean;
begin
  Result := AErrReason in [
    erAccessDenied,
    erUntrustedServer,
    erServiceTransitioning,
    erVersionMismatch,
    erProtocolError
  ];
end;

function FileTimeUtcUInt64ToLocalDateTime(AUtcFileTime: UInt64;
  out ALocalTime: TDateTime): Boolean;
var
  UtcFt, LocalFt: TFileTime;
  SysTime: TSystemTime;
begin
  Result := False;
  ALocalTime := 0;
  if AUtcFileTime = 0 then
    Exit;
  UtcFt.dwLowDateTime := DWORD(AUtcFileTime and $FFFFFFFF);
  UtcFt.dwHighDateTime := DWORD(AUtcFileTime shr 32);
  if not FileTimeToLocalFileTime(UtcFt, LocalFt) then
    Exit;
  if not FileTimeToSystemTime(LocalFt, SysTime) then
    Exit;
  Result := TryEncodeDate(SysTime.wYear, SysTime.wMonth, SysTime.wDay, ALocalTime);
  if Result then
    ALocalTime := ALocalTime + EncodeTime(SysTime.wHour, SysTime.wMinute,
      SysTime.wSecond, SysTime.wMilliseconds);
end;

function TryStatLocalFile(const AAbsPath: string; out ASize: Int64;
  out AMtime: TDateTime): Boolean;
var
  AttrData: TWin32FileAttributeData;
  LocalFt: TFileTime;
  SysTime: TSystemTime;
begin
  Result := False;
  ASize := 0;
  AMtime := 0;
  if AAbsPath = '' then
    Exit;
  FillChar(AttrData, SizeOf(AttrData), 0);
  if not GetFileAttributesExW(PWideChar(AAbsPath), GetFileExInfoStandard, @AttrData) then
    Exit;
  if (AttrData.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
    Exit;
  ASize := (Int64(AttrData.nFileSizeHigh) shl 32) or Int64(AttrData.nFileSizeLow);
  if FileTimeToLocalFileTime(AttrData.ftLastWriteTime, LocalFt) and
     FileTimeToSystemTime(LocalFt, SysTime) and
     TryEncodeDate(SysTime.wYear, SysTime.wMonth, SysTime.wDay, AMtime) then
    AMtime := AMtime + EncodeTime(SysTime.wHour, SysTime.wMinute,
      SysTime.wSecond, SysTime.wMilliseconds);
  Result := True;
end;

function NormalizeLocalRootDir(const ARootPath: string): string;
begin
  try
    Result := ExpandFileName(StringReplace(Trim(ARootPath), '/', '\', [rfReplaceAll]));
  except
    Result := StringReplace(Trim(ARootPath), '/', '\', [rfReplaceAll]);
  end;
end;

function CreateDefaultHighPerfProvider(const AScriptsDir: string): ISyncFastIndexProvider;
begin
  Result := TDeepBaseFsIndexProvider.Create(AScriptsDir);
end;

function TryDetectVolumeFileSystem(const ARootPath: string;
  out AFileSystemName: string): Boolean;
var
  Trimmed, Root: string;
  FsBuf: array[0..63] of WideChar;
  Serial, MaxCompLen, Flags: DWORD;
begin
  Result := False;
  AFileSystemName := '';
  Trimmed := Trim(ARootPath);
  if Trimmed = '' then
    Exit;

  Trimmed := StringReplace(Trimmed, '/', '\', [rfReplaceAll]);
  // UNC paths are not local NTFS USN volumes; report gracefully as non-NTFS.
  if Trimmed.StartsWith('\\') and not Trimmed.StartsWith('\\?\') then
    Exit;
  if Trimmed.StartsWith('\\?\UNC\', True) then
    Exit;

  if (Length(Trimmed) >= 2) and (Trimmed[2] = ':') then
    Root := UpperCase(Copy(Trimmed, 1, 2)) + '\'
  else if Trimmed.StartsWith('\\?\') and (Length(Trimmed) >= 6) and (Trimmed[6] = ':') then
    Root := UpperCase(Copy(Trimmed, 5, 2)) + '\'
  else
  begin
    try
      Root := IncludeTrailingPathDelimiter(ExtractFileDrive(ExpandFileName(Trimmed)));
    except
      Root := '';
    end;
  end;

  if (Length(Root) < 3) or (Root[2] <> ':') then
    Exit;

  FillChar(FsBuf[0], SizeOf(FsBuf), 0);
  Serial := 0;
  MaxCompLen := 0;
  Flags := 0;
  if GetVolumeInformationW(PWideChar(Root), nil, 0, @Serial, MaxCompLen, Flags,
       @FsBuf[0], Length(FsBuf)) then
  begin
    AFileSystemName := string(PWideChar(@FsBuf[0]));
    Result := True;
  end;
end;

function ResolveDefaultScriptsDir: string;
var
  Candidate: string;
begin
  Candidate := TPath.Combine(ExtractFilePath(ParamStr(0)), 'scripts');
  if TDirectory.Exists(Candidate) then
    Exit(Candidate);
  Candidate := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\scripts'));
  if TDirectory.Exists(Candidate) then
    Exit(Candidate);
  Result := TPath.Combine(GetCurrentDir, 'scripts');
end;

function DefaultRunElevatedScript(const AScriptPath, AParameters: string;
  ATimeoutMs: Cardinal; out AExitCode: DWORD; out ACancelledByUser: Boolean;
  out AErrorText: string): Boolean;
var
  SEI: TShellExecuteInfoW;
  CmdArgs: string;
  WaitRes: DWORD;
  LastErr: DWORD;
begin
  Result := False;
  AExitCode := DWORD(-1);
  ACancelledByUser := False;
  AErrorText := '';

  if not TFile.Exists(AScriptPath) then
  begin
    AErrorText := 'UAC script not found: ' + AScriptPath;
    Exit;
  end;

  CmdArgs := '/c ""' + AScriptPath + '" ' + Trim(AParameters) + '"';
  FillChar(SEI, SizeOf(SEI), 0);
  SEI.cbSize := SizeOf(SEI);
  SEI.fMask := SEE_MASK_NOCLOSEPROCESS;
  SEI.Wnd := 0;
  SEI.lpVerb := 'runas';
  SEI.lpFile := 'cmd.exe';
  SEI.lpParameters := PWideChar(CmdArgs);
  SEI.lpDirectory := PWideChar(ExtractFilePath(AScriptPath));
  SEI.nShow := SW_SHOWNORMAL;

  if not ShellExecuteExW(@SEI) then
  begin
    LastErr := GetLastError;
    AExitCode := LastErr;
    if LastErr = ERROR_CANCELLED then
    begin
      ACancelledByUser := True;
      AErrorText := 'User declined UAC elevation request';
    end
    else
      AErrorText := Format('ShellExecuteExW failed (win32=%d): %s',
        [LastErr, SysErrorMessage(LastErr)]);
    Exit;
  end;

  if SEI.hProcess = 0 then
  begin
    AExitCode := 0;
    Exit(True);
  end;

  try
    if ATimeoutMs = 0 then
      ATimeoutMs := DEFAULT_UAC_WAIT_TIMEOUT_MS;
    WaitRes := WaitForSingleObject(SEI.hProcess, ATimeoutMs);
    if WaitRes = WAIT_TIMEOUT then
    begin
      AExitCode := WAIT_TIMEOUT;
      AErrorText := Format('Elevated script timed out after %d ms', [ATimeoutMs]);
      Exit(False);
    end;
    if WaitRes <> WAIT_OBJECT_0 then
    begin
      LastErr := GetLastError;
      AExitCode := LastErr;
      AErrorText := Format('WaitForSingleObject failed (result=%d, win32=%d)',
        [WaitRes, LastErr]);
      Exit(False);
    end;
    if not GetExitCodeProcess(SEI.hProcess, AExitCode) then
    begin
      LastErr := GetLastError;
      AExitCode := LastErr;
      AErrorText := 'GetExitCodeProcess failed: ' + SysErrorMessage(LastErr);
      Exit(False);
    end;
    Result := AExitCode = 0;
    if not Result then
      AErrorText := Format('Elevated script exited with code %d', [AExitCode]);
  finally
    CloseHandle(SEI.hProcess);
  end;
end;

function IsNonPathFilterRule(const ARule: string): Boolean;
begin
  Result :=
    ARule.StartsWith('re:', True) or
    ARule.StartsWith('size>', True) or
    ARule.StartsWith('size<', True) or
    ARule.StartsWith('mtime>', True) or
    ARule.StartsWith('mtime<', True);
end;

function IsAnchoredGlobPath(const APat: string): Boolean;
begin
  if APat = '' then
    Exit(False);
  if APat.StartsWith('/') then
    Exit(True);
  if (Length(APat) >= 2) and
     (((APat[1] >= 'A') and (APat[1] <= 'Z')) or ((APat[1] >= 'a') and (APat[1] <= 'z'))) and
     (APat[2] = ':') then
    Exit(True);
  Result := False;
end;

function TranslateLegacyIgnoreToGlobs(const APatterns: TArray<string>): TArray<string>;
var
  List: TList<string>;
  Seen: TDictionary<string, Byte>;
  Raw, Clean, OutGlob, ErrText, Key: string;
begin
  List := TList<string>.Create;
  Seen := TDictionary<string, Byte>.Create;
  try
    for Raw in APatterns do
    begin
      Clean := Trim(Raw);
      if (Clean = '') or IsNonPathFilterRule(Clean) then
        Continue;

      Clean := StringReplace(Clean, '\', '/', [rfReplaceAll]);
      while Clean.EndsWith('/') and (Clean <> '/') do
        Delete(Clean, Length(Clean), 1);
      if Clean = '' then
        Continue;

      if Clean.StartsWith('**/') then
        Clean := Copy(Clean, 4, MaxInt);
      if Clean = '' then
        Continue;

      if Clean = '**' then
        OutGlob := '**'
      else if IsAnchoredGlobPath(Clean) then
      begin
        if Clean.EndsWith('/**') then
          OutGlob := Copy(Clean, 1, Length(Clean) - 3) + '/'
        else
          OutGlob := Clean + '/';
      end
      else if Pos('/', Clean) = 0 then
        // Trailing slash matches any contiguous path segment in TDbGlob
        // (basename or ancestor directory), mirroring TFileScanner.MatchesPattern.
        OutGlob := Clean + '/'
      else if Clean.EndsWith('/**') then
        OutGlob := Copy(Clean, 1, Length(Clean) - 3) + '/'
      else if (Pos('*', Clean) = 0) and (Pos('?', Clean) = 0) then
        OutGlob := Clean + '/'
      else
        OutGlob := '**/' + Clean;

      if not TDbGlob.IsValid(OutGlob, ErrText) then
      begin
        Logger.LogWarning('HighPerfEngine',
          Format('Skipped invalid translated glob "%s" from "%s": %s',
            [OutGlob, Raw, ErrText]));
        Continue;
      end;

      Key := LowerCase(OutGlob);
      if not Seen.ContainsKey(Key) then
      begin
        Seen.Add(Key, 1);
        List.Add(OutGlob);
      end;
    end;
    Result := List.ToArray;
  finally
    Seen.Free;
    List.Free;
  end;
end;

function MatchesAnyTranslatedGlob(const APath: string; const AGlobs: TArray<string>;
  AIgnoreCase: Boolean): Boolean;
var
  Glob: string;
begin
  Result := False;
  if (Trim(APath) = '') or (Length(AGlobs) = 0) then
    Exit;
  for Glob in AGlobs do
  begin
    if TDbGlob.MatchesPath(APath, Glob, AIgnoreCase) then
      Exit(True);
  end;
end;

function RunElevatedScriptCommon(const AExecutor: TUacShellExecutor;
  const AScriptPath, AActionLabel: string; ATimeoutMs: Cardinal;
  out AModeAfter: TSyncEngineMode): TSyncUacResult;
var
  ExitCode: DWORD;
  Cancelled: Boolean;
  ErrText: string;
  Ok: Boolean;
  SvcInstalled, SvcRunning: Boolean;
  SvcState, OpenErr: DWORD;
begin
  Result := Default(TSyncUacResult);
  Result.ScriptPath := AScriptPath;
  Result.ModeAfter := semStandardTier0;

  if Assigned(AExecutor) then
    Ok := AExecutor(AScriptPath, '--no-pause', ATimeoutMs, ExitCode, Cancelled, ErrText)
  else
    Ok := DefaultRunElevatedScript(AScriptPath, '--no-pause', ATimeoutMs, ExitCode, Cancelled, ErrText);

  Result.Succeeded := Ok;
  Result.CancelledByUser := Cancelled;
  Result.ExitCode := ExitCode;

  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME, SvcInstalled, SvcRunning, SvcState, OpenErr);
  if SvcRunning then
    Result.ModeAfter := semHighPerfNtfsTier1
  else
    Result.ModeAfter := semStandardTier0;
  AModeAfter := Result.ModeAfter;

  if Ok then
  begin
    if SvcRunning then
      Result.MessageText := AActionLabel + ' completed; DeepBaseFsIndexSvc is running (Tier-1 active)'
    else
      Result.MessageText := AActionLabel + ' completed; Tier-0 standard scanner is active';
  end
  else if Cancelled then
    Result.MessageText := AActionLabel + ' cancelled by user; safely remaining on Tier-0'
  else
    Result.MessageText := AActionLabel + ' failed: ' + ErrText + '; safely remaining on Tier-0';

  Logger.LogInfo('HighPerfEngine', Result.MessageText);
end;

{ TStandardTier0FallbackProvider }

constructor TStandardTier0FallbackProvider.Create(const AScriptsDir: string;
  const AUacExecutor: TUacShellExecutor);
begin
  inherited Create;
  if Trim(AScriptsDir) <> '' then
    FScriptsDir := AScriptsDir
  else
    FScriptsDir := ResolveDefaultScriptsDir;
  FUacExecutor := AUacExecutor;
end;

function TStandardTier0FallbackProvider.GetEngineMode: TSyncEngineMode;
begin
  Result := semStandardTier0;
end;

function TStandardTier0FallbackProvider.ProbeCapabilities(
  const ARootPath: string): TSyncFastIndexCapabilities;
var
  AgentState, AgentErr, UsnState, UsnErr: DWORD;
begin
  Result := Default(TSyncFastIndexCapabilities);
  Result.RootPath := ARootPath;
  Result.EffectiveMode := semStandardTier0;
  Result.IsNtfsUsnBackendReady := False;

  if TryDetectVolumeFileSystem(ARootPath, Result.FileSystemName) then
    Result.IsNtfsVolume := SameText(Result.FileSystemName, 'NTFS')
  else
    Result.IsNtfsVolume := False;

  ProbeWindowsServiceState(DEEPSYNC_AGENT_SERVICE_NAME,
    Result.AgentServiceInstalled, Result.AgentServiceRunning, AgentState, AgentErr);
  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME,
    Result.UsnServiceInstalled, Result.UsnServiceRunning, UsnState, UsnErr);

  if not Result.IsNtfsVolume then
    Result.DiagnosticNote := 'Non-NTFS, UNC, or inaccessible volume; staying on Tier-0 scanner'
  else
    Result.DiagnosticNote := 'Fallback provider active; staying on Tier-0 scanner';
end;

function TStandardTier0FallbackProvider.IsAvailableForRoot(const ARootPath: string): Boolean;
begin
  Result := False;
end;

function TStandardTier0FallbackProvider.QueryEffectiveMode(
  const ARootPath: string): TSyncEngineMode;
begin
  Result := semStandardTier0;
end;

function TStandardTier0FallbackProvider.ResolveScriptPath(const AFileName: string): string;
begin
  Result := TPath.Combine(FScriptsDir, AFileName);
end;

function TStandardTier0FallbackProvider.ExecuteUacScript(
  const AFileName, AActionLabel: string; const ATimeoutMs: Cardinal): TSyncUacResult;
var
  ModeAfter: TSyncEngineMode;
begin
  Result := RunElevatedScriptCommon(FUacExecutor, ResolveScriptPath(AFileName),
    AActionLabel, ATimeoutMs, ModeAfter);
  Result.ModeAfter := semStandardTier0;
end;

function TStandardTier0FallbackProvider.RequestEnableHighPerfModeUac(
  const ATimeoutMs: Cardinal): TSyncUacResult;
begin
  Result := ExecuteUacScript(ENABLE_SCRIPT_NAME, 'Enable high-performance UAC service', ATimeoutMs);
end;

function TStandardTier0FallbackProvider.RequestDisableHighPerfModeUac(
  const ATimeoutMs: Cardinal): TSyncUacResult;
begin
  Result := ExecuteUacScript(DISABLE_SCRIPT_NAME, 'Disable high-performance UAC service', ATimeoutMs);
end;

function TStandardTier0FallbackProvider.StreamScanTree(const ARootPath: string;
  const AExcludeGlobs: TArray<string>;
  const AOnBatch: TSyncFastScanBatchCallback;
  const APolicyDigest: string): TSyncFastScanResult;
begin
  Result := Default(TSyncFastScanResult);
  Result.FallbackToTier0 := True;
  Result.ErrorReason := erServiceNotInstalled;
end;

function TStandardTier0FallbackProvider.QueryChanges(const ARootPath: string;
  const ACursor: TDbFsCursor; AMaxEvents: Integer;
  const APolicyDigest: string): TSyncFastChangesResult;
begin
  Result := Default(TSyncFastChangesResult);
  Result.FallbackToTier0 := True;
  Result.ErrorReason := erServiceNotInstalled;
end;

{ TDeepBaseFsIndexProvider }

constructor TDeepBaseFsIndexProvider.Create(const AScriptsDir: string;
  const AUacExecutor: TUacShellExecutor;
  const AClientFactory: TIndexClientFactory;
  AAllowTier0Fallback: Boolean);
begin
  inherited Create;
  if Trim(AScriptsDir) <> '' then
    FScriptsDir := AScriptsDir
  else
    FScriptsDir := ResolveDefaultScriptsDir;
  FUacExecutor := AUacExecutor;
  FClientFactory := AClientFactory;
  FAllowTier0Fallback := AAllowTier0Fallback;
end;

function TDeepBaseFsIndexProvider.CreateClient: IDbFsIndexClient;
begin
  if Assigned(FClientFactory) then
    Result := FClientFactory()
  else
    // Keep AllowTier0=False inside TDbFsIndexClient so exact ErrorReason
    // propagates here for strict Fail-Closed vs Tier-0 routing.
    Result := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
end;

function TDeepBaseFsIndexProvider.GetEngineMode: TSyncEngineMode;
var
  Installed, Running: Boolean;
  State, OpenErr: DWORD;
begin
  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME, Installed, Running, State, OpenErr);
  if Running then
    Result := semHighPerfNtfsTier1
  else
    Result := semStandardTier0;
end;

function TDeepBaseFsIndexProvider.CanShortCircuitStoppedService(
  const ARootPath: string; out AErrReason: TDbFsErrorReason;
  out AErrMsg: string): Boolean;
var
  FsName: string;
  Installed, Running: Boolean;
  State, OpenErr: DWORD;
begin
  Result := False;
  AErrReason := erNone;
  AErrMsg := '';
  if Assigned(FClientFactory) then
    Exit;

  if (not TryDetectVolumeFileSystem(ARootPath, FsName)) or
     (not SameText(FsName, 'NTFS')) then
  begin
    AErrReason := erServiceNotInstalled;
    AErrMsg := 'Non-NTFS, UNC, or inaccessible volume';
    Exit(FAllowTier0Fallback);
  end;

  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME, Installed, Running, State, OpenErr);
  // NEVER short-circuit transitioning states (START_PENDING / STOP_PENDING) or
  // access-denied SCM probes: let TDbFsIndexClient fail closed!
  if (not Installed) and (OpenErr = WIN32_ERROR_SERVICE_DOES_NOT_EXIST) then
  begin
    AErrReason := erServiceNotInstalled;
    AErrMsg := 'DeepBaseFsIndexSvc is not installed';
    Result := FAllowTier0Fallback;
  end
  else if Installed and (State = SERVICE_STOPPED_STATE) then
  begin
    AErrReason := erServiceStopped;
    AErrMsg := 'DeepBaseFsIndexSvc is stopped';
    Result := FAllowTier0Fallback;
  end;
end;

function TDeepBaseFsIndexProvider.ProbeCapabilities(
  const ARootPath: string): TSyncFastIndexCapabilities;
var
  AgentState, AgentErr, UsnState, UsnErr: DWORD;
  Client: IDbFsIndexClient;
  HRes: TDbFsHelloResponse;
  DrivePrefix: string;
  I: Integer;
  VolReady, FoundVol: Boolean;
begin
  Result := Default(TSyncFastIndexCapabilities);
  Result.RootPath := ARootPath;
  Result.EffectiveMode := semStandardTier0;
  Result.IsNtfsUsnBackendReady := False;

  if TryDetectVolumeFileSystem(ARootPath, Result.FileSystemName) then
    Result.IsNtfsVolume := SameText(Result.FileSystemName, 'NTFS')
  else
    Result.IsNtfsVolume := False;

  ProbeWindowsServiceState(DEEPSYNC_AGENT_SERVICE_NAME,
    Result.AgentServiceInstalled, Result.AgentServiceRunning, AgentState, AgentErr);
  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME,
    Result.UsnServiceInstalled, Result.UsnServiceRunning, UsnState, UsnErr);

  if (not Result.IsNtfsVolume) and (not Assigned(FClientFactory)) then
  begin
    Result.DiagnosticNote := 'Non-NTFS, UNC, or inaccessible volume; staying on Tier-0 scanner';
    Exit;
  end;

  if (not Result.UsnServiceRunning) and (not Assigned(FClientFactory)) then
  begin
    if (not Result.UsnServiceInstalled) and (UsnErr = WIN32_ERROR_SERVICE_DOES_NOT_EXIST) then
      Result.DiagnosticNote := 'DeepBaseFsIndexSvc not installed; Tier-0 scanner active (zero-UAC default)'
    else if Result.UsnServiceInstalled and (UsnState = SERVICE_STOPPED_STATE) then
      Result.DiagnosticNote := 'DeepBaseFsIndexSvc stopped; Tier-0 scanner active'
    else
    begin
      Result.EffectiveMode := semHighPerfUnavailable;
      Result.DiagnosticNote := Format('DeepBaseFsIndexSvc transitioning or SCM error (state=%d, err=%d)',
        [UsnState, UsnErr]);
    end;
    Exit;
  end;

  Client := CreateClient;
  HRes := Client.Hello(TDbFsHelloRequest.Default('DeepSync'));
  if not HRes.Ok then
  begin
    if IsTier0FallbackAllowed(HRes.ErrorReason, FAllowTier0Fallback) then
    begin
      Result.EffectiveMode := semStandardTier0;
      Result.DiagnosticNote := Format('Tier-0 fallback [%s]: %s',
        [FsErrorReasonToStr(HRes.ErrorReason), HRes.ErrorMessage]);
    end
    else
    begin
      Result.EffectiveMode := semHighPerfUnavailable;
      Result.DiagnosticNote := Format('Fail-closed [%s]: %s',
        [FsErrorReasonToStr(HRes.ErrorReason), HRes.ErrorMessage]);
    end;
    Exit;
  end;

  if not ([capScanTree, capChanges] <= HRes.Capabilities) then
  begin
    Result.EffectiveMode := semStandardTier0;
    Result.DiagnosticNote := 'Index service lacks scan_tree/changes capability';
    Exit;
  end;

  VolReady := (Length(HRes.Volumes) = 0);
  FoundVol := False;
  DrivePrefix := IncludeTrailingPathDelimiter(UpperCase(ExtractFileDrive(NormalizeLocalRootDir(ARootPath))));
  for I := 0 to High(HRes.Volumes) do
  begin
    if (DrivePrefix = '\') or SameText(IncludeTrailingPathDelimiter(HRes.Volumes[I].DriveRoot), DrivePrefix) then
    begin
      FoundVol := True;
      VolReady := HRes.Volumes[I].State in [vsReady, vsDegradedPartial];
      Break;
    end;
  end;

  if FoundVol and (not VolReady) then
  begin
    Result.EffectiveMode := semStandardTier0;
    Result.DiagnosticNote := 'Indexed volume is still building or unavailable';
    Exit;
  end;

  Result.IsNtfsUsnBackendReady := True;
  Result.EffectiveMode := semHighPerfNtfsTier1;
  Result.DiagnosticNote := 'High-performance DeepBaseFsIndexSvc (Tier-1) ready';
end;

function TDeepBaseFsIndexProvider.IsAvailableForRoot(const ARootPath: string): Boolean;
begin
  Result := QueryEffectiveMode(ARootPath) = semHighPerfNtfsTier1;
end;

function TDeepBaseFsIndexProvider.QueryEffectiveMode(
  const ARootPath: string): TSyncEngineMode;
begin
  Result := ProbeCapabilities(ARootPath).EffectiveMode;
end;

function TDeepBaseFsIndexProvider.ResolveScriptPath(const AFileName: string): string;
begin
  Result := TPath.Combine(FScriptsDir, AFileName);
end;

function TDeepBaseFsIndexProvider.ExecuteUacScript(
  const AFileName, AActionLabel: string; const ATimeoutMs: Cardinal): TSyncUacResult;
var
  ModeAfter: TSyncEngineMode;
begin
  Result := RunElevatedScriptCommon(FUacExecutor, ResolveScriptPath(AFileName),
    AActionLabel, ATimeoutMs, ModeAfter);
end;

function TDeepBaseFsIndexProvider.RequestEnableHighPerfModeUac(
  const ATimeoutMs: Cardinal): TSyncUacResult;
begin
  Result := ExecuteUacScript(ENABLE_SCRIPT_NAME, 'Enable high-performance UAC service', ATimeoutMs);
end;

function TDeepBaseFsIndexProvider.RequestDisableHighPerfModeUac(
  const ATimeoutMs: Cardinal): TSyncUacResult;
begin
  Result := ExecuteUacScript(DISABLE_SCRIPT_NAME, 'Disable high-performance UAC service', ATimeoutMs);
end;

function TDeepBaseFsIndexProvider.StreamScanTree(const ARootPath: string;
  const AExcludeGlobs: TArray<string>;
  const AOnBatch: TSyncFastScanBatchCallback;
  const APolicyDigest: string): TSyncFastScanResult;
var
  LocalBase, BaseDelim: string;
  ShortErr: TDbFsErrorReason;
  ShortMsg: string;
  Client: IDbFsIndexClient;
  ScanReq: TDbFsScanTreeRequest;
  ScanRes: TDbFsScanTreeResult;
  ChReq: TDbFsChangesRequest;
  CatchUp: TDbFsChangesResult;
  DecodeFailed: Boolean;
begin
  Result := Default(TSyncFastScanResult);
  LocalBase := NormalizeLocalRootDir(ARootPath);
  BaseDelim := IncludeTrailingPathDelimiter(LocalBase);

  if CanShortCircuitStoppedService(LocalBase, ShortErr, ShortMsg) then
  begin
    Result.FallbackToTier0 := True;
    Result.ErrorReason := ShortErr;
    Result.ErrorMessage := ShortMsg;
    Exit;
  end;

  Client := CreateClient;
  ScanReq := TDbFsScanTreeRequest.Default(LocalBase);
  ScanReq.IncludeFiles := True;
  ScanReq.IncludeDirs := False;
  ScanReq.ExcludeGlobs := AExcludeGlobs;
  ScanReq.SupportsUtf16B64 := True;
  ScanReq.PolicyDigest := APolicyDigest;
  DecodeFailed := False;

  ScanRes := Client.ScanTree(ScanReq,
    function(const Items: TArray<TDbFsTreeItem>): Boolean
    var
      OutList: TList<TSyncFastScanItem>;
      I: Integer;
      RawPath, AbsP, RelP: string;
      Rec: TSyncFastScanItem;
      FSize: Int64;
      FMtime: TDateTime;
    begin
      Result := True;
      if not Assigned(AOnBatch) then
        Exit;
      OutList := TList<TSyncFastScanItem>.Create;
      try
        for I := 0 to High(Items) do
        begin
          if Items[I].IsDir then
            Continue;
          if Items[I].NameEncoding = neUtf16LeB64 then
          begin
            if not TryDecodeUtf16LeBase64(Items[I].PathUtf16B64, RawPath) then
            begin
              DecodeFailed := True;
              Continue;
            end;
          end
          else
            RawPath := Items[I].RelativePath;

          if RawPath = '' then
            Continue;

          RawPath := StringReplace(RawPath, '/', '\', [rfReplaceAll]);
          if TPath.IsPathRooted(RawPath) then
          begin
            AbsP := RawPath;
            RelP := ExtractRelativePath(BaseDelim, AbsP);
          end
          else
          begin
            RelP := RawPath;
            AbsP := TPath.Combine(LocalBase, RelP);
          end;

          Rec := Default(TSyncFastScanItem);
          Rec.AbsPath := AbsP;
          Rec.RelativePath := RelP;
          Rec.IsDir := False;
          if Items[I].MetaAvailable and
             FileTimeUtcUInt64ToLocalDateTime(Items[I].LastWriteTimeUtc, FMtime) then
          begin
            Rec.FileSize := Int64(Items[I].EndOfFile);
            Rec.ModifiedTime := FMtime;
            Rec.MetaFromIndex := True;
          end
          else if TryStatLocalFile(AbsP, FSize, FMtime) then
          begin
            Rec.FileSize := FSize;
            Rec.ModifiedTime := FMtime;
            Rec.MetaFromIndex := False;
          end
          else
            // File vanished between index snapshot and stat; catch-up Changes covers it.
            Continue;

          OutList.Add(Rec);
        end;
        if OutList.Count > 0 then
          Result := AOnBatch(OutList.ToArray);
      finally
        OutList.Free;
      end;
    end);

  if not ScanRes.Ok then
  begin
    if IsTier0FallbackAllowed(ScanRes.ErrorReason, FAllowTier0Fallback) then
    begin
      Result.FallbackToTier0 := True;
      Result.ErrorReason := ScanRes.ErrorReason;
      Result.ErrorMessage := ScanRes.ErrorMessage;
    end
    else
    begin
      Result.FailClosed := True;
      Result.ErrorReason := ScanRes.ErrorReason;
      Result.ErrorMessage := ScanRes.ErrorMessage;
    end;
    Exit;
  end;

  Result.UsedTier1 := True;
  Result.Ok := True;
  Result.SafeForReconcile := ScanRes.SafeForReconcile and (not DecodeFailed);
  Result.ResyncRequired := ScanRes.ResyncRequired;
  Result.Cursor := ScanRes.Cursor;
  Result.ScannedCount := ScanRes.ItemCount;
  Result.CompletenessReasons := ScanRes.CompletenessReasons;
  if DecodeFailed then
    Include(Result.CompletenessReasons, crNonUtf8Unsupported);

  // Catch up mutations that occurred while ScanTree streamed.
  if Result.SafeForReconcile and (not Result.ResyncRequired) and
     (not Result.Cursor.IsEmpty) then
  begin
    ChReq := TDbFsChangesRequest.Default(LocalBase, Result.Cursor);
    ChReq.MaxEvents := 1024;
    ChReq.SupportsUtf16B64 := True;
    if APolicyDigest <> '' then
      ChReq.PolicyDigest := APolicyDigest;
    CatchUp := Client.Changes(ChReq);
    if not CatchUp.Ok then
    begin
      if CatchUp.ErrorReason = erResyncRequired then
      begin
        Result.ResyncRequired := True;
        Result.SafeForReconcile := False;
      end
      else if not IsTier0FallbackAllowed(CatchUp.ErrorReason, FAllowTier0Fallback) then
      begin
        Result.FailClosed := True;
        Result.Ok := False;
        Result.SafeForReconcile := False;
        Result.ErrorReason := CatchUp.ErrorReason;
        Result.ErrorMessage := CatchUp.ErrorMessage;
      end
      else
        Result.SafeForReconcile := False;
    end
    else if CatchUp.ResyncRequired or CatchUp.RootIdentityChanged then
    begin
      Result.ResyncRequired := True;
      Result.SafeForReconcile := False;
    end
    else
    begin
      Result.SafeForReconcile := Result.SafeForReconcile and CatchUp.SafeForReconcile;
      Result.CatchUpScopes := CatchUp.ReconcileScopes;
      if Result.SafeForReconcile then
        Result.Cursor := CatchUp.Cursor;
    end;
  end;
end;

function TDeepBaseFsIndexProvider.QueryChanges(const ARootPath: string;
  const ACursor: TDbFsCursor; AMaxEvents: Integer;
  const APolicyDigest: string): TSyncFastChangesResult;
var
  LocalBase: string;
  ShortErr: TDbFsErrorReason;
  ShortMsg: string;
  Client: IDbFsIndexClient;
  ChReq: TDbFsChangesRequest;
  ChRes: TDbFsChangesResult;
begin
  Result := Default(TSyncFastChangesResult);
  LocalBase := NormalizeLocalRootDir(ARootPath);

  if CanShortCircuitStoppedService(LocalBase, ShortErr, ShortMsg) then
  begin
    Result.FallbackToTier0 := True;
    Result.ErrorReason := ShortErr;
    Result.ErrorMessage := ShortMsg;
    Exit;
  end;

  Client := CreateClient;
  ChReq := TDbFsChangesRequest.Default(LocalBase, ACursor);
  if AMaxEvents > 0 then
    ChReq.MaxEvents := AMaxEvents;
  ChReq.SupportsUtf16B64 := True;
  if APolicyDigest <> '' then
    ChReq.PolicyDigest := APolicyDigest;
  ChRes := Client.Changes(ChReq);

  if not ChRes.Ok then
  begin
    if ChRes.ErrorReason = erResyncRequired then
    begin
      Result.UsedTier1 := True;
      Result.Ok := True;
      Result.ResyncRequired := True;
      Result.SafeForReconcile := False;
      Result.ErrorReason := erResyncRequired;
    end
    else if IsTier0FallbackAllowed(ChRes.ErrorReason, FAllowTier0Fallback) then
    begin
      Result.FallbackToTier0 := True;
      Result.ErrorReason := ChRes.ErrorReason;
      Result.ErrorMessage := ChRes.ErrorMessage;
    end
    else
    begin
      Result.FailClosed := True;
      Result.ErrorReason := ChRes.ErrorReason;
      Result.ErrorMessage := ChRes.ErrorMessage;
    end;
    Exit;
  end;

  Result.UsedTier1 := True;
  Result.Ok := True;
  Result.SafeForReconcile := ChRes.SafeForReconcile;
  Result.ResyncRequired := ChRes.ResyncRequired;
  Result.RootIdentityChanged := ChRes.RootIdentityChanged;
  Result.Cursor := ChRes.Cursor;
  Result.Events := ChRes.Events;
  Result.ReconcileScopes := ChRes.ReconcileScopes;
  Result.CompletenessReasons := ChRes.CompletenessReasons;
  Result.ErrorReason := ChRes.ErrorReason;
  Result.ErrorMessage := ChRes.ErrorMessage;
end;

end.
