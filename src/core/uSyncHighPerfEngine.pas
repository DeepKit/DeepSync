unit uSyncHighPerfEngine;

{*******************************************************************************
  DeepSync High-Performance NTFS / UAC Shell (Tier-0 Default, Tier-1 Opt-In)

  DS-WP1A scope:
    - Zero-UAC default cold start: semStandardTier0
    - Read-only NTFS volume + SCM service probe (DeepSyncAgent / DeepIndexSvc)
    - Explicit UAC enable/disable script launcher (ShellExecuteExW 'runas')
      with injectable executor for headless testing
    - P1-05 legacy ignore rule translator targeting DeepBase.FS.Glob (TDbGlob)
    - Honest DS-WP1A disclosure: NTFS USN backend (DeepIndexSvc.exe) activates
      in DS-WP1B / Gate-H5; until then QueryEffectiveMode stays semStandardTier0.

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
  uLogger;

const
  DEEPSYNC_AGENT_SERVICE_NAME = 'DeepSyncAgent';
  DEEPINDEX_USN_SERVICE_NAME = 'DeepIndexSvc';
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
  end;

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
  SERVICE_RUNNING_STATE = $00000004;
  ENABLE_SCRIPT_NAME = 'enable-highperf-uac.cmd';
  DISABLE_SCRIPT_NAME = 'disable-highperf-uac.cmd';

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
  out AInstalled, ARunning: Boolean);
var
  Scm, Svc: THandle;
  Status: TWinServiceStatusQuery;
begin
  AInstalled := False;
  ARunning := False;
  Scm := OpenSCManagerW(nil, nil, SC_MANAGER_CONNECT_ACCESS);
  if Scm = 0 then
    Exit;
  try
    Svc := OpenServiceW(Scm, PWideChar(AServiceName), SERVICE_QUERY_STATUS_ACCESS);
    if Svc = 0 then
      Exit;
    try
      AInstalled := True;
      FillChar(Status, SizeOf(Status), 0);
      if QueryServiceStatus(Svc, Status) then
        ARunning := Status.dwCurrentState = SERVICE_RUNNING_STATE;
    finally
      CloseServiceHandle(Svc);
    end;
  finally
    CloseServiceHandle(Scm);
  end;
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
    Result.AgentServiceInstalled, Result.AgentServiceRunning);
  ProbeWindowsServiceState(DEEPINDEX_USN_SERVICE_NAME,
    Result.UsnServiceInstalled, Result.UsnServiceRunning);

  if not Result.IsNtfsVolume then
    Result.DiagnosticNote := 'Non-NTFS, UNC, or inaccessible volume; staying on Tier-0 scanner'
  else if not Result.IsNtfsUsnBackendReady then
    Result.DiagnosticNote := 'NTFS USN backend (DeepIndexSvc) activates in DS-WP1B/Gate-H5; staying on Tier-0 scanner'
  else
    Result.DiagnosticNote := 'High-performance NTFS USN backend available';
end;

function TStandardTier0FallbackProvider.IsAvailableForRoot(const ARootPath: string): Boolean;
begin
  Result := QueryEffectiveMode(ARootPath) = semHighPerfNtfsTier1;
end;

function TStandardTier0FallbackProvider.QueryEffectiveMode(
  const ARootPath: string): TSyncEngineMode;
var
  Caps: TSyncFastIndexCapabilities;
begin
  Caps := ProbeCapabilities(ARootPath);
  if Caps.IsNtfsVolume and Caps.IsNtfsUsnBackendReady and Caps.UsnServiceRunning then
    Result := semHighPerfNtfsTier1
  else
    Result := semStandardTier0;
end;

function TStandardTier0FallbackProvider.ResolveScriptPath(const AFileName: string): string;
begin
  Result := TPath.Combine(FScriptsDir, AFileName);
end;

function TStandardTier0FallbackProvider.ExecuteUacScript(
  const AFileName, AActionLabel: string; const ATimeoutMs: Cardinal): TSyncUacResult;
var
  ExitCode: DWORD;
  Cancelled: Boolean;
  ErrText: string;
  Ok: Boolean;
begin
  Result := Default(TSyncUacResult);
  Result.ScriptPath := ResolveScriptPath(AFileName);
  Result.ModeAfter := semStandardTier0;

  if Assigned(FUacExecutor) then
    Ok := FUacExecutor(Result.ScriptPath, '--no-pause', ATimeoutMs, ExitCode, Cancelled, ErrText)
  else
    Ok := DefaultRunElevatedScript(Result.ScriptPath, '--no-pause', ATimeoutMs, ExitCode, Cancelled, ErrText);

  Result.Succeeded := Ok;
  Result.CancelledByUser := Cancelled;
  Result.ExitCode := ExitCode;

  if Ok then
    Result.MessageText := AActionLabel + ' completed; Tier-0 remains active until DS-WP1B/Gate-H5 enables DeepIndexSvc'
  else if Cancelled then
    Result.MessageText := AActionLabel + ' cancelled by user; safely remaining on Tier-0'
  else
    Result.MessageText := AActionLabel + ' failed: ' + ErrText + '; safely remaining on Tier-0';

  Logger.LogInfo('HighPerfEngine', Result.MessageText);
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

end.
