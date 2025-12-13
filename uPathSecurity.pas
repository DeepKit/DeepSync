unit uPathSecurity;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.IOUtils, Winapi.Windows,
  UniBase.i18n;

type
  TPathValidationResult = (
    pvrValid,
    pvrContainsTraversal,
    pvrAbsolutePathOutsideRoot,
    pvrContainsInvalidChars,
    pvrSymlinkDetected,
    pvrEmpty
  );

  TPathSecurity = class
  public
    class function ValidatePath(const APath: string; const ARootPath: string = ''): TPathValidationResult;
    class function IsPathTraversalAttempt(const APath: string): Boolean;
    class function ContainsInvalidPathChars(const APath: string): Boolean;
    class function IsSymbolicLink(const APath: string): Boolean;
    class function NormalizePath(const APath: string): string;
    class function IsPathWithinRoot(const APath: string; const ARootPath: string): Boolean;
    class function GetValidationErrorMessage(AResult: TPathValidationResult): string;
  end;

implementation

class function TPathSecurity.IsPathTraversalAttempt(const APath: string): Boolean;
var
  NormalizedPath: string;
begin
  Result := False;
  if APath.IsEmpty then Exit;
  
  NormalizedPath := APath.Replace('/', '\');
  
  if NormalizedPath.Contains('..\') or 
     NormalizedPath.Contains('\..\') or
     NormalizedPath.EndsWith('\..') or
     (NormalizedPath = '..') then
    Result := True;
end;

class function TPathSecurity.ContainsInvalidPathChars(const APath: string): Boolean;
const
  InvalidChars: array[0..8] of Char = ('<', '>', '"', '|', #0, #1, #2, #3, #4);
var
  C: Char;
  I: Integer;
begin
  Result := False;
  for C in InvalidChars do
    if APath.Contains(C) then
      Exit(True);
  
  for I := 5 to 31 do
    if APath.Contains(Chr(I)) then
      Exit(True);
end;

class function TPathSecurity.IsSymbolicLink(const APath: string): Boolean;
var
  FileAttr: DWORD;
begin
  Result := False;
  if not TFile.Exists(APath) and not TDirectory.Exists(APath) then
    Exit;
  
  FileAttr := GetFileAttributes(PChar(APath));
  if FileAttr <> INVALID_FILE_ATTRIBUTES then
    Result := (FileAttr and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
end;

class function TPathSecurity.NormalizePath(const APath: string): string;
begin
  Result := TPath.GetFullPath(APath);
  Result := IncludeTrailingPathDelimiter(Result);
  Result := Result.ToUpper;
end;

class function TPathSecurity.IsPathWithinRoot(const APath: string; const ARootPath: string): Boolean;
var
  NormalizedPath: string;
  NormalizedRoot: string;
begin
  Result := False;
  if APath.IsEmpty or ARootPath.IsEmpty then Exit;
  
  try
    NormalizedPath := NormalizePath(APath);
    NormalizedRoot := NormalizePath(ARootPath);
    
    Result := NormalizedPath.StartsWith(NormalizedRoot);
  except
    Result := False;
  end;
end;

class function TPathSecurity.ValidatePath(const APath: string; const ARootPath: string = ''): TPathValidationResult;
var
  S: string;
begin
  // 统一在此处做 Trim，避免出现纯空白路径被当作有效路径
  S := APath.Trim;
  if S.IsEmpty then
    Exit(pvrEmpty);
  
  if IsPathTraversalAttempt(S) then
    Exit(pvrContainsTraversal);
  
  if ContainsInvalidPathChars(S) then
    Exit(pvrContainsInvalidChars);
  
  if TFile.Exists(S) or TDirectory.Exists(S) then
    if IsSymbolicLink(S) then
      Exit(pvrSymlinkDetected);
  
  if not ARootPath.IsEmpty then
    if not IsPathWithinRoot(S, ARootPath) then
      Exit(pvrAbsolutePathOutsideRoot);
  
  Result := pvrValid;
end;

class function TPathSecurity.GetValidationErrorMessage(AResult: TPathValidationResult): string;
begin
  case AResult of
    pvrValid: Result := T('PathSecurity.Valid');
    pvrContainsTraversal: Result := T('PathSecurity.ContainsTraversal');
    pvrAbsolutePathOutsideRoot: Result := T('PathSecurity.OutsideRoot');
    pvrContainsInvalidChars: Result := T('PathSecurity.InvalidChars');
    pvrSymlinkDetected: Result := T('PathSecurity.SymlinkDetected');
    pvrEmpty: Result := T('PathSecurity.Empty');
  else
    Result := T('PathSecurity.UnknownError');
  end;
end;

end.
