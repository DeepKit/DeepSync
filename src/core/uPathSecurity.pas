unit uPathSecurity;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.IOUtils, System.NetEncoding, Winapi.Windows,
  DeepBase.i18n;

type
  TPathValidationResult = (
    pvrValid,
    pvrContainsTraversal,
    pvrAbsolutePathOutsideRoot,
    pvrContainsInvalidChars,
    pvrSymlinkDetected,
    pvrEmpty,
    pvrInvalidEncoding
  );

  TPathSecurity = class
  private
    class function DecodeUrlEncoding(const APath: string): string;
    class function HasUrlEncodedTraversal(const APath: string): Boolean;
  public
    class function ValidatePath(const APath: string; const ARootPath: string = ''): TPathValidationResult;
    class function IsPathTraversalAttempt(const APath: string): Boolean;
    class function ContainsInvalidPathChars(const APath: string): Boolean;
    class function IsSymbolicLink(const APath: string): Boolean;
    class function NormalizePath(const APath: string): string;
    class function IsPathWithinRoot(const APath: string; const ARootPath: string): Boolean;
    class function GetValidationErrorMessage(AResult: TPathValidationResult): string;
    class function SanitizePath(const APath: string): string;
  end;

implementation

class function TPathSecurity.DecodeUrlEncoding(const APath: string): string;
begin
  try
    Result := TNetEncoding.URL.Decode(APath);
  except
    Result := APath;
  end;
end;

class function TPathSecurity.HasUrlEncodedTraversal(const APath: string): Boolean;
var
  DecodedPath: string;
  UpperPath: string;
begin
  Result := False;
  UpperPath := APath.ToUpper;
  
  // Check for URL-encoded traversal patterns
  // %2e = '.', %2E = '.', %5c = '\', %5C = '\', %2f = '/', %2F = '/'
  if UpperPath.Contains('%2E') or UpperPath.Contains('%5C') or UpperPath.Contains('%2F') then
  begin
    DecodedPath := DecodeUrlEncoding(APath);
    if IsPathTraversalAttempt(DecodedPath) then
      Result := True;
  end;
end;

class function TPathSecurity.IsPathTraversalAttempt(const APath: string): Boolean;
var
  NormalizedPath: string;
begin
  Result := False;
  if APath.IsEmpty then Exit;
  
  NormalizedPath := APath.Replace('/', '\');
  
  // Standard traversal patterns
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
  S, DecodedPath: string;
begin
  // Trim whitespace
  S := APath.Trim;
  if S.IsEmpty then
    Exit(pvrEmpty);
  
  // Check for URL-encoded traversal attacks
  if HasUrlEncodedTraversal(S) then
    Exit(pvrContainsTraversal);
  
  // Decode URL encoding for further checks
  DecodedPath := DecodeUrlEncoding(S);
  
  // Check for standard traversal patterns
  if IsPathTraversalAttempt(DecodedPath) then
    Exit(pvrContainsTraversal);
  
  // Check for invalid characters in decoded path
  if ContainsInvalidPathChars(DecodedPath) then
    Exit(pvrContainsInvalidChars);
  
  // Check for symbolic links
  if TFile.Exists(DecodedPath) or TDirectory.Exists(DecodedPath) then
    if IsSymbolicLink(DecodedPath) then
      Exit(pvrSymlinkDetected);
  
  // Check if within root
  if not ARootPath.IsEmpty then
    if not IsPathWithinRoot(DecodedPath, ARootPath) then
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
    pvrInvalidEncoding: Result := T('PathSecurity.InvalidEncoding');
  else
    Result := T('PathSecurity.UnknownError');
  end;
end;

class function TPathSecurity.SanitizePath(const APath: string): string;
begin
  Result := APath.Trim;
  // Remove any null bytes
  Result := Result.Replace(#0, '');
  // Decode URL encoding
  Result := DecodeUrlEncoding(Result);
  // Normalize path separators
  Result := Result.Replace('/', '\');
  // Remove leading/trailing path separators for relative paths
  while Result.StartsWith('\') do
    Result := Result.Remove(0, 1);
end;

end.
