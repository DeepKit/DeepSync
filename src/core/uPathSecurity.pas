unit uPathSecurity;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.IOUtils, System.NetEncoding, Winapi.Windows,
  DeepBase.i18n, uI18nText;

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
    /// <summary>
    /// Windows 设备名判定。公开出来是为了让调用方与测试能直接断言
    /// "CON.log" / "CON .txt" / "CONIN$" 这类等价形态，而不必走完整解析。
    /// </summary>
    class function IsReservedDeviceName(const AFileName: string): Boolean;
    class function ValidatePath(const APath: string; const ARootPath: string = ''): TPathValidationResult;
    class function IsPathTraversalAttempt(const APath: string): Boolean;
    class function ContainsInvalidPathChars(const APath: string): Boolean;
    class function IsSymbolicLink(const APath: string): Boolean;
    class function NormalizePath(const APath: string): string;
    class function IsPathWithinRoot(const APath: string; const ARootPath: string): Boolean;
    // WO-002 R5: fail-closed write-boundary resolver for external file names.
    class function ResolveFileName(const ARootDir, AExternalName: string;
      out ASafePath: string): Boolean;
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
  if APath.Trim.IsEmpty then
    Exit;

  // WO-002 R5 返工：这里刻意不先用 TFile.Exists/TDirectory.Exists 过滤。
  // 悬空符号链接（目标已被删除）两个 Exists 都返回 False，但它依然是
  // 重解析点——正是"看起来不存在、写入时却落到根之外"的绕过形态。
  // GetFileAttributesW 对悬空链接仍返回 FILE_ATTRIBUTE_REPARSE_POINT；
  // 用 W 版本而不是 ANSI 版本，避免中文路径被代码页转换截断。
  FileAttr := GetFileAttributesW(PChar(APath));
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
  // 不能先用 Exists 过滤：悬空链接也要判出来（见 IsSymbolicLink 的说明）。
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
    pvrValid: Result := Tr('PathSecurity.Valid', '路径有效');
    pvrContainsTraversal: Result := Tr('PathSecurity.ContainsTraversal', '路径包含非法的目录遍历序列（../)');
    pvrAbsolutePathOutsideRoot: Result := Tr('PathSecurity.OutsideRoot', '路径超出根目录范围');
    pvrContainsInvalidChars: Result := Tr('PathSecurity.InvalidChars', '路径包含非法字符');
    pvrSymlinkDetected: Result := Tr('PathSecurity.SymlinkDetected', '检测到符号链接或重解析点');
    pvrEmpty: Result := Tr('PathSecurity.Empty', '路径为空');
    pvrInvalidEncoding: Result := Tr('PathSecurity.InvalidEncoding', '路径包含非法或无法解码的字符');
  else
    Result := Tr('PathSecurity.UnknownError', '未知错误');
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

class function TPathSecurity.IsReservedDeviceName(const AFileName: string): Boolean;
var
  BaseName: string;
  DotPos: Integer;
  I: Integer;
begin
  // Win32 在解析设备名时会忽略尾随的空格与点号，所以 "CON "、"CON." 与 "CON"
  // 是同一个设备；先归一化再比较，否则多一个空格就能绕过。
  BaseName := AFileName.TrimRight([' ', '.']);

  // IndexOf 是 0-based：第一个点落在下标 DotPos，点之前的名字部分正好是
  // 前 DotPos 个字符。原来写 Copy(BaseName, 1, DotPos - 1) 会把 "CON.log"
  // 截成 "CO"，设备名判断整体失效。
  DotPos := BaseName.IndexOf('.');
  if DotPos > 0 then
    BaseName := Copy(BaseName, 1, DotPos);
  BaseName := BaseName.TrimRight([' ', '.']);

  Result := SameText(BaseName, 'CON') or SameText(BaseName, 'PRN') or
    SameText(BaseName, 'AUX') or SameText(BaseName, 'NUL') or
    // 控制台输入/输出设备，Windows 同样按保留名处理（CONIN$ / CONOUT$）。
    SameText(BaseName, 'CONIN$') or SameText(BaseName, 'CONOUT$');
  if Result then
    Exit;

  for I := 1 to 9 do
    if SameText(BaseName, 'COM' + I.ToString) or
       SameText(BaseName, 'LPT' + I.ToString) then
      Exit(True);
end;

class function TPathSecurity.ResolveFileName(const ARootDir, AExternalName: string;
  out ASafePath: string): Boolean;
var
  RootFull: string;
  FileName: string;
  Candidate: string;
  RelativePath: string;
  Current: string;
  Parent: string;
  Parts: TArray<string>;
  I: Integer;
begin
  Result := False;
  ASafePath := '';

  if ARootDir.Trim.IsEmpty or AExternalName.Trim.IsEmpty then
    Exit;
  if IsPathTraversalAttempt(AExternalName) or
     HasUrlEncodedTraversal(AExternalName) then
    Exit;
  if ContainsInvalidPathChars(AExternalName) then
    Exit;

  // 只有"."或". "这种名字会被 TPath.Combine 当成"根目录本身"，写下去等于覆盖
  // 目录；而 Win32 又会静默去掉尾随空格与点号，使 "evil.dll " 与 "evil.dll"
  // 命中同一个文件。两种形态都必须拒绝。
  if (AExternalName.TrimRight([' ', '.']) <> AExternalName) or
     (AExternalName.TrimRight([' ', '.']) = '') then
    Exit;

  // Only a bare file name is accepted: no separators, dot-dot, ADS, wildcard
  // or query-like characters from external/untrusted input.
  if AExternalName.Contains('..') or AExternalName.Contains(':') or
     AExternalName.Contains('*') or AExternalName.Contains('?') or
     AExternalName.Contains('\') or AExternalName.Contains('/') then
    Exit;

  FileName := ExtractFileName(AExternalName);
  if FileName <> AExternalName then
    Exit;
  if IsReservedDeviceName(FileName) then
    Exit;

  try
    RootFull := TPath.GetFullPath(ARootDir);
    Candidate := TPath.GetFullPath(TPath.Combine(RootFull, FileName));
  except
    Exit;
  end;

  if RootFull.IsEmpty or (not IsPathWithinRoot(Candidate, RootFull)) then
    Exit;
  // 解析结果等于根目录本身：无论文件名写成 "." 还是被 Win32 归一化成了目录，
  // 都不能把"根目录"当成一个可写文件交给调用方。
  if SameText(ExcludeTrailingPathDelimiter(Candidate),
              ExcludeTrailingPathDelimiter(RootFull)) then
    Exit;
  if IsSymbolicLink(Candidate) then
    Exit;

  // 根目录及其祖先都可能是联结点/符号链接：链路上任何一环是重解析点，
  // 最终路径就可能落在真实根之外，一律拒绝（fail-closed）。
  Current := ExcludeTrailingPathDelimiter(RootFull);
  while Current <> '' do
  begin
    if IsSymbolicLink(Current) then
      Exit;
    Parent := ExtractFileDir(Current);
    if (Parent = '') or SameText(Parent, Current) then
      Break;
    Current := Parent;
  end;

  // Walk every existing ancestor below the root: a reparse point anywhere in
  // the chain would let the final path escape the root after this check.
  RelativePath := Copy(Candidate,
    Length(IncludeTrailingPathDelimiter(RootFull)) + 1, MaxInt);
  Parts := RelativePath.Split([PathDelim]);
  Current := RootFull;
  for I := 0 to High(Parts) do
  begin
    if IsSymbolicLink(Current) then
      Exit;
    Current := TPath.Combine(Current, Parts[I]);
  end;
  if IsSymbolicLink(Current) then
    Exit;

  ASafePath := Candidate;
  Result := True;
end;

end.
