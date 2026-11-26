unit uStoragePaths;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections;

function NormalizeDirectoryPath(const APath: string): string;
function TryGetDeepBaseRootPath(out ARootPath: string;
  const AAutoInitialize: Boolean = True): Boolean;
function GetDeepBaseRootPath(const AAutoInitialize: Boolean = True): string;
function TryGetDeepBaseDataPath(out ADataPath: string;
  const AAutoInitialize: Boolean = True): Boolean;
function GetDeepBaseDataPath(const AAutoInitialize: Boolean = True): string;
function ResolveDataDirectory(const ABasePath: string = ''): string;
function EnsureDataDirectory(const ABasePath: string = ''): string;
function ResolveOptionalPathFromRoot(const APath: string;
  const AAutoInitialize: Boolean = True): string;
function GetManagedSyncthingConfigPath(
  const AAutoInitialize: Boolean = True): string;
function GetStandardSyncthingConfigDirs: TArray<string>;
// WO-002 R6: the agent single-instance mutex must be scoped to one data root.
function BuildAgentMutexName(const ADataRoot: string): string;

procedure MoveFileToDataDirectory(const ASourcePath, ATargetPath: string);

implementation

uses
  DeepBase.Manager,
  DeepBase.Crypto.Hash;

function NormalizeDirectoryPath(const APath: string): string;
begin
  var Value := Trim(APath);
  if Value = '' then
    Exit('');

  Result := IncludeTrailingPathDelimiter(TPath.GetFullPath(Value));
end;

function BuildAgentMutexName(const ADataRoot: string): string;
var
  NormalizedRoot: string;
  Hash: string;
begin
  // Trim 放在 GetFullPath 之前：调用方常把配置里的路径原样传进来，前后带空格
  // 会派生出一个"看起来一样、实际不同"的 Mutex，等于单实例保护失效。
  if Trim(ADataRoot) = '' then
    raise Exception.Create('Agent mutex data root is empty');

  try
    NormalizedRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(Trim(ADataRoot)));
  except
    on E: Exception do
      raise Exception.CreateFmt('Cannot normalize agent mutex data root: %s',
        [E.Message]);
  end;

  // 尾部斜杠归一化：C:\Root 与 C:\Root\ 必须派生同一个 Mutex，否则同一个数据
  // 目录能被拉起两个 Agent。盘符根（C:\）本身保留，ExcludeTrailingPathDelimiter
  // 会把 "C:\" 削成 "C:"，那是另一个语义。
  if Length(NormalizedRoot) > 3 then
    NormalizedRoot := ExcludeTrailingPathDelimiter(NormalizedRoot);
  NormalizedRoot := NormalizedRoot.ToLowerInvariant;

  if NormalizedRoot = '' then
    raise Exception.Create('Agent mutex data root normalized to empty');

  Hash := THashUtils.SHA256(NormalizedRoot);
  if Length(Hash) < 16 then
    raise Exception.Create('Agent mutex hash is too short');
  Result := 'DeepSync_Agent_Mutex_' + Copy(Hash, 1, 16);
end;

function TryGetDeepBaseRootPath(out ARootPath: string;
  const AAutoInitialize: Boolean): Boolean;
begin
  Result := False;
  ARootPath := '';
  var UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) then
    Exit;

  if (not UB.IsInitialized) and AAutoInitialize then
  begin
    if not UB.Initialize then
      Exit;
  end;

  if UB.IsInitialized and (Trim(UB.RootPath) <> '') then
  begin
    ARootPath := NormalizeDirectoryPath(UB.RootPath);
    Result := ARootPath <> '';
  end;
end;

function GetDeepBaseRootPath(const AAutoInitialize: Boolean): string;
begin
  if not TryGetDeepBaseRootPath(Result, AAutoInitialize) then
    raise Exception.Create('DeepBase root path is unavailable');
end;

function TryGetDeepBaseDataPath(out ADataPath: string;
  const AAutoInitialize: Boolean): Boolean;
var
  RootPath: string;
begin
  Result := TryGetDeepBaseRootPath(RootPath, AAutoInitialize);
  if not Result then
  begin
    ADataPath := '';
    Exit;
  end;

  ADataPath := ResolveDataDirectory(RootPath);
  Result := ADataPath <> '';
end;

function GetDeepBaseDataPath(const AAutoInitialize: Boolean): string;
begin
  if not TryGetDeepBaseDataPath(Result, AAutoInitialize) then
    raise Exception.Create('DeepBase data path is unavailable');
end;

function ResolveDataDirectory(const ABasePath: string): string;
begin
  var BasePath := NormalizeDirectoryPath(ABasePath);
  if BasePath = '' then
    BasePath := GetDeepBaseRootPath;

  var LastSegment := ExtractFileName(ExcludeTrailingPathDelimiter(BasePath));
  if SameText(LastSegment, 'data') then
    Result := BasePath
  else
    Result := NormalizeDirectoryPath(TPath.Combine(BasePath, 'data'));
end;

function EnsureDataDirectory(const ABasePath: string): string;
begin
  Result := ResolveDataDirectory(ABasePath);
  if not TDirectory.Exists(Result) then
    TDirectory.CreateDirectory(Result);
end;

function ResolveOptionalPathFromRoot(const APath: string;
  const AAutoInitialize: Boolean): string;
begin
  var Value := Trim(APath);
  if Value = '' then
    Exit('');

  if TPath.IsPathRooted(Value) then
    Result := TPath.GetFullPath(Value)
  else
    Result := TPath.Combine(GetDeepBaseRootPath(AAutoInitialize), Value);
end;

function GetManagedSyncthingConfigPath(
  const AAutoInitialize: Boolean): string;
begin
  Result := TPath.Combine(GetDeepBaseDataPath(AAutoInitialize), 'syncthing-config');
end;

function GetStandardSyncthingConfigDirs: TArray<string>;
var
  Dirs: TList<string>;
  HomePath: string;
  ManagedDir: string;
  procedure AddDir(const ADir: string);
  var
    ExistingDir: string;
    NormalizedDir: string;
  begin
    NormalizedDir := Trim(ADir);
    if NormalizedDir = '' then
      Exit;
    for ExistingDir in Dirs do
      if SameText(ExistingDir, NormalizedDir) then
        Exit;
    Dirs.Add(NormalizedDir);
  end;
begin
  Dirs := TList<string>.Create;
  try
    if TryGetDeepBaseDataPath(ManagedDir) then
      AddDir(TPath.Combine(ManagedDir, 'syncthing-config'));
    HomePath := TPath.GetHomePath;
    {$IFDEF MSWINDOWS}
    AddDir(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'Syncthing'));
    AddDir(TPath.Combine(GetEnvironmentVariable('APPDATA'), 'Syncthing'));
    AddDir(TPath.Combine(TPath.Combine(HomePath, 'AppData\Local'), 'Syncthing'));
    AddDir(TPath.Combine(TPath.Combine(HomePath, 'AppData\Roaming'), 'Syncthing'));
    {$ENDIF}
    {$IFDEF LINUX}
    AddDir(TPath.Combine(HomePath, '.config\syncthing'));
    AddDir(TPath.Combine(HomePath, '.local\state\syncthing'));
    {$ENDIF}
    {$IFDEF MACOS}
    AddDir(TPath.Combine(HomePath, 'Library\Application Support\Syncthing'));
    {$ENDIF}
    Result := Dirs.ToArray;
  finally
    Dirs.Free;
  end;
end;

procedure MoveFileToDataDirectory(const ASourcePath, ATargetPath: string);
begin
  if SameText(TPath.GetFullPath(ASourcePath), TPath.GetFullPath(ATargetPath)) then
    Exit;

  if not TFile.Exists(ASourcePath) then
    Exit;

  if TFile.Exists(ATargetPath) then
    Exit;

  if not TDirectory.Exists(TPath.GetDirectoryName(ATargetPath)) then
    TDirectory.CreateDirectory(TPath.GetDirectoryName(ATargetPath));

  TFile.Copy(ASourcePath, ATargetPath);
  TFile.Delete(ASourcePath);
end;

end.
