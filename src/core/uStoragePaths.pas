unit uStoragePaths;

interface

uses
  System.SysUtils,
  System.IOUtils;

function NormalizeDirectoryPath(const APath: string): string;
function ResolveRootPath(const ARootValue, ABaseDir: string): string;
function GetExeDirectoryPath: string;
function GetRootTxtPath(const ABaseDir: string = ''): string;
function ReadOrCreateRootPath(const ABaseDir: string = ''): string;
function ResolveDataDirectory(const ABasePath: string): string;
function EnsureDataDirectory(const ABasePath: string): string;
procedure MoveFileToDataDirectory(const ASourcePath, ATargetPath: string);

implementation

function NormalizeDirectoryPath(const APath: string): string;
var
  Value: string;
begin
  Value := Trim(APath);
  if Value = '' then
    Exit('');

  Result := IncludeTrailingPathDelimiter(TPath.GetFullPath(Value));
end;

function ResolveRootPath(const ARootValue, ABaseDir: string): string;
var
  BaseDir: string;
  RootValue: string;
begin
  BaseDir := NormalizeDirectoryPath(ABaseDir);
  if BaseDir = '' then
    BaseDir := GetExeDirectoryPath;

  RootValue := Trim(ARootValue);
  if RootValue = '' then
    Exit(BaseDir);

  if not TPath.IsPathRooted(RootValue) then
    RootValue := TPath.Combine(BaseDir, RootValue);

  Result := NormalizeDirectoryPath(RootValue);
end;

function GetExeDirectoryPath: string;
begin
  Result := NormalizeDirectoryPath(ExtractFilePath(ParamStr(0)));
end;

function GetRootTxtPath(const ABaseDir: string): string;
var
  BaseDir: string;
begin
  BaseDir := NormalizeDirectoryPath(ABaseDir);
  if BaseDir = '' then
    BaseDir := GetExeDirectoryPath;

  Result := TPath.Combine(ExcludeTrailingPathDelimiter(BaseDir), 'root.txt');
end;

function ReadOrCreateRootPath(const ABaseDir: string): string;
var
  BaseDir: string;
  RootTxtPath: string;
  StoredValue: string;
  CanonicalValue: string;
begin
  BaseDir := NormalizeDirectoryPath(ABaseDir);
  if BaseDir = '' then
    BaseDir := GetExeDirectoryPath;

  RootTxtPath := GetRootTxtPath(BaseDir);
  if TFile.Exists(RootTxtPath) then
    StoredValue := TFile.ReadAllText(RootTxtPath, TEncoding.UTF8)
  else
    StoredValue := '';

  CanonicalValue := ResolveRootPath(StoredValue, BaseDir);
  if CanonicalValue = '' then
    CanonicalValue := BaseDir;

  if not TDirectory.Exists(CanonicalValue) then
    TDirectory.CreateDirectory(CanonicalValue);

  if (not TFile.Exists(RootTxtPath)) or (Trim(StoredValue) <> CanonicalValue) then
    TFile.WriteAllText(RootTxtPath, CanonicalValue, TEncoding.UTF8);

  Result := CanonicalValue;
end;

function ResolveDataDirectory(const ABasePath: string): string;
var
  BasePath: string;
  LastSegment: string;
begin
  BasePath := NormalizeDirectoryPath(ABasePath);
  if BasePath = '' then
    BasePath := ReadOrCreateRootPath;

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
