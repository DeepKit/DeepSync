unit uStoragePaths;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections;

function NormalizeDirectoryPath(const APath: string): string;
function TryGetUniBaseRootPath(out ARootPath: string;
  const AAutoInitialize: Boolean = True): Boolean;
function GetUniBaseRootPath(const AAutoInitialize: Boolean = True): string;
function TryGetUniBaseDataPath(out ADataPath: string;
  const AAutoInitialize: Boolean = True): Boolean;
function GetUniBaseDataPath(const AAutoInitialize: Boolean = True): string;
function ResolveDataDirectory(const ABasePath: string = ''): string;
function EnsureDataDirectory(const ABasePath: string = ''): string;
function ResolveOptionalPathFromRoot(const APath: string;
  const AAutoInitialize: Boolean = True): string;
function GetManagedSyncthingConfigPath(
  const AAutoInitialize: Boolean = True): string;
function GetStandardSyncthingConfigDirs: TArray<string>;
procedure MoveFileToDataDirectory(const ASourcePath, ATargetPath: string);

implementation

uses
  UniBase.Manager;

function NormalizeDirectoryPath(const APath: string): string;
var
  Value: string;
begin
  Value := Trim(APath);
  if Value = '' then
    Exit('');

  Result := IncludeTrailingPathDelimiter(TPath.GetFullPath(Value));
end;

function TryGetUniBaseRootPath(out ARootPath: string;
  const AAutoInitialize: Boolean): Boolean;
var
  UB: TUniBaseManager;
begin
  Result := False;
  ARootPath := '';
  UB := UniBase.Manager.UniBase;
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

function GetUniBaseRootPath(const AAutoInitialize: Boolean): string;
begin
  if not TryGetUniBaseRootPath(Result, AAutoInitialize) then
    raise Exception.Create('UniBase root path is unavailable');
end;

function TryGetUniBaseDataPath(out ADataPath: string;
  const AAutoInitialize: Boolean): Boolean;
var
  RootPath: string;
begin
  Result := TryGetUniBaseRootPath(RootPath, AAutoInitialize);
  if not Result then
  begin
    ADataPath := '';
    Exit;
  end;

  ADataPath := ResolveDataDirectory(RootPath);
  Result := ADataPath <> '';
end;

function GetUniBaseDataPath(const AAutoInitialize: Boolean): string;
begin
  if not TryGetUniBaseDataPath(Result, AAutoInitialize) then
    raise Exception.Create('UniBase data path is unavailable');
end;

function ResolveDataDirectory(const ABasePath: string): string;
var
  BasePath: string;
  LastSegment: string;
begin
  BasePath := NormalizeDirectoryPath(ABasePath);
  if BasePath = '' then
    BasePath := GetUniBaseRootPath;

  LastSegment := ExtractFileName(ExcludeTrailingPathDelimiter(BasePath));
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
var
  Value: string;
begin
  Value := Trim(APath);
  if Value = '' then
    Exit('');

  if TPath.IsPathRooted(Value) then
    Result := TPath.GetFullPath(Value)
  else
    Result := TPath.Combine(GetUniBaseRootPath(AAutoInitialize), Value);
end;

function GetManagedSyncthingConfigPath(
  const AAutoInitialize: Boolean): string;
begin
  Result := TPath.Combine(GetUniBaseDataPath(AAutoInitialize), 'syncthing-config');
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
    if TryGetUniBaseDataPath(ManagedDir) then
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
