unit uScanPolicy;

{
  DeepSync.Scan 策略文件 SSOT 模块
  法源: docs/deepsync-scan-cli-spec.md v1.0
  工单: WP-20260913-001 (BCW-TD20260913-001)

  职责:
    1. 提供出厂默认忽略集 (22 条规则, 见 DEFAULT_EXCLUDE_COUNT)
    2. 解析并校验 scan-policy.yaml (SSOT 契约文件)
    3. 校验 glob 模式合法性 (fail-closed)
    4. 自动定位同目录/工作目录默认策略文件
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.Character;

const
  DEFAULT_EXCLUDE_COUNT = 22;
  DEFAULT_EXCLUDES: array[0..21] of string = (
    '.git/',
    '.svn/',
    '.hg/',
    'node_modules/',
    '__pycache__/',
    '.pytest_cache/',
    'pytest-*/',
    '__history/',
    '__recovery/',
    '.worktrees/',
    '.claude/worktrees/',
    '.claude/',
    '.idea/',
    '.vscode/',
    'build/',
    'bin/Win64/',
    'Win64/',
    '*.dcu',
    '*.exe',
    '*.dll',
    '*.identcache',
    '*.dproj.local'
  );

type
  TScanPolicy = record
    UseDefaultExcludes: Boolean;
    Includes: TArray<string>;
    Excludes: TArray<string>;
    SkipBinary: Boolean;
    MaxFileSizeBytes: Int64;
    FollowLinks: Boolean;
    SourcePath: string; // 策略来源（文件绝对路径，或 <builtin defaults>）

    procedure SetDefaults;
    function Validate(out AErrorMsg: string): Boolean;
  end;

{ 获取出厂默认排除集 }
function GetDefaultExcludePatterns: TArray<string>;

{ 校验单个 glob 模式合法性，非法模式返回 False 并给出原因 }
function ValidateGlobPattern(const APattern: string; out AErrorMsg: string): Boolean;

{ 从 YAML 字符串解析策略 }
function LoadScanPolicyFromString(const AContent, ASourceName: string;
  out APolicy: TScanPolicy; out AErrorMsg: string): Boolean;

{ 从 YAML 文件加载策略，文件不存在或解析失败均返回 False }
function LoadScanPolicyFromFile(const AFilePath: string;
  out APolicy: TScanPolicy; out AErrorMsg: string): Boolean;

{ 探测默认策略文件候选路径，返回是否存在及找到的绝对路径 }
function TryFindDefaultPolicyFile(out AFoundPath: string): Boolean;

implementation

function GetDefaultExcludePatterns: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, DEFAULT_EXCLUDE_COUNT);
  for I := 0 to DEFAULT_EXCLUDE_COUNT - 1 do
    Result[I] := DEFAULT_EXCLUDES[I];
end;

procedure TScanPolicy.SetDefaults;
begin
  UseDefaultExcludes := True;
  SetLength(Includes, 0);
  SetLength(Excludes, 0);
  SkipBinary := True;
  MaxFileSizeBytes := 0;
  FollowLinks := False;
  SourcePath := '<builtin defaults>';
end;

function ValidateGlobPattern(const APattern: string; out AErrorMsg: string): Boolean;
var
  S: string;
  I, BracketCount: Integer;
  Ch: Char;
  ColonIdx: Integer;
begin
  AErrorMsg := '';
  S := Trim(APattern);
  if S = '' then
  begin
    AErrorMsg := 'Glob pattern cannot be empty';
    Exit(False);
  end;

  // 检查括号配对
  BracketCount := 0;
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if Ch = '[' then
      Inc(BracketCount)
    else if Ch = ']' then
    begin
      Dec(BracketCount);
      if BracketCount < 0 then
      begin
        AErrorMsg := 'Unmatched closing bracket '']'' in pattern: ' + S;
        Exit(False);
      end;
    end
    else if (Ch = '<') or (Ch = '>') or (Ch = '"') or (Ch = '|') or (Ch = #0) then
    begin
      AErrorMsg := Format('Illegal character ''%s'' in pattern: %s', [Ch, S]);
      Exit(False);
    end;
  end;

  if BracketCount <> 0 then
  begin
    AErrorMsg := 'Unclosed bracket ''['' in pattern: ' + S;
    Exit(False);
  end;

  // 冒号检查：仅允许第2字符为驱动器冒号（如 C:\），其余位置冒号非法
  ColonIdx := Pos(':', S);
  if ColonIdx > 0 then
  begin
    if (ColonIdx <> 2) or (Length(S) < 2) or not S[1].IsLetter then
    begin
      AErrorMsg := 'Illegal colon in pattern (only valid as drive specifier): ' + S;
      Exit(False);
    end;
  end;

  Result := True;
end;

function TScanPolicy.Validate(out AErrorMsg: string): Boolean;
var
  P: string;
begin
  AErrorMsg := '';
  if MaxFileSizeBytes < 0 then
  begin
    AErrorMsg := 'max_file_size_bytes cannot be negative';
    Exit(False);
  end;

  for P in Includes do
  begin
    if not ValidateGlobPattern(P, AErrorMsg) then
      Exit(False);
  end;

  for P in Excludes do
  begin
    if not ValidateGlobPattern(P, AErrorMsg) then
      Exit(False);
  end;

  Result := True;
end;

{ 剥离行内注释（不包含在引号内的 #） }
function StripYamlComment(const ALine: string): string;
var
  I: Integer;
  InQuote: Boolean;
  QuoteChar: Char;
begin
  InQuote := False;
  QuoteChar := #0;
  for I := 1 to Length(ALine) do
  begin
    if InQuote then
    begin
      if ALine[I] = QuoteChar then
        InQuote := False;
    end
    else
    begin
      if (ALine[I] = '"') or (ALine[I] = '''') then
      begin
        InQuote := True;
        QuoteChar := ALine[I];
      end
      else if ALine[I] = '#' then
      begin
        Result := Copy(ALine, 1, I - 1);
        Exit;
      end;
    end;
  end;
  Result := ALine;
end;

{ 去除字符串外层单双引号 }
function StripQuotes(const S: string): string;
var
  T: string;
begin
  T := Trim(S);
  if (Length(T) >= 2) and
     (((T[1] = '"') and (T[Length(T)] = '"')) or
      ((T[1] = '''') and (T[Length(T)] = ''''))) then
    Result := Copy(T, 2, Length(T) - 2)
  else
    Result := T;
end;

{ 解析行内列表 [ "a", "b" ] }
function ParseInlineList(const S: string; out AItems: TArray<string>): Boolean;
var
  Content: string;
  Parts: TArray<string>;
  I: Integer;
  Item: string;
  List: TList<string>;
begin
  Result := False;
  Content := Trim(S);
  if not (Content.StartsWith('[') and Content.EndsWith(']')) then
    Exit;

  Content := Trim(Copy(Content, 2, Length(Content) - 2));
  if Content = '' then
  begin
    SetLength(AItems, 0);
    Exit(True);
  end;

  List := TList<string>.Create;
  try
    Parts := Content.Split([',']);
    for I := 0 to High(Parts) do
    begin
      Item := StripQuotes(Trim(Parts[I]));
      if Item <> '' then
        List.Add(Item);
    end;
    AItems := List.ToArray;
    Result := True;
  finally
    List.Free;
  end;
end;

function LoadScanPolicyFromString(const AContent, ASourceName: string;
  out APolicy: TScanPolicy; out AErrorMsg: string): Boolean;
var
  Lines: TArray<string>;
  LineIdx: Integer;
  RawLine, CleanLine, Key, Val: string;
  ColonPos: Integer;
  CurrentListKey: string; // 'include' 或 'exclude'
  IncList, ExcList: TList<string>;
  InlineItems: TArray<string>;
  Item: string;
  ValLower: string;
  IntVal: Int64;
begin
  Result := False;
  AErrorMsg := '';
  APolicy.SetDefaults;
  APolicy.SourcePath := ASourceName;

  IncList := TList<string>.Create;
  ExcList := TList<string>.Create;
  try
    Lines := AContent.Split([#10, #13]);
    CurrentListKey := '';

    for LineIdx := 0 to High(Lines) do
    begin
      RawLine := Lines[LineIdx];
      CleanLine := StripYamlComment(RawLine);
      if Trim(CleanLine) = '' then
        Continue;

      // 检查是否为多行列表项: 以 '-' 开头
      if Trim(CleanLine).StartsWith('-') then
      begin
        if CurrentListKey = '' then
        begin
          AErrorMsg := Format('Unexpected list item without parent key at line %d: %s',
            [LineIdx + 1, Trim(CleanLine)]);
          Exit;
        end;

        Item := Trim(CleanLine);
        Item := Trim(Copy(Item, 2, MaxInt)); // 去掉 '-'
        Item := StripQuotes(Item);
        if Item <> '' then
        begin
          if CurrentListKey = 'include' then
            IncList.Add(Item)
          else if CurrentListKey = 'exclude' then
            ExcList.Add(Item);
        end;
        Continue;
      end;

      // 普通键值行 key: val
      ColonPos := Pos(':', CleanLine);
      if ColonPos <= 0 then
      begin
        AErrorMsg := Format('Invalid syntax (missing '':'' ) at line %d: %s',
          [LineIdx + 1, Trim(CleanLine)]);
        Exit;
      end;

      Key := LowerCase(Trim(Copy(CleanLine, 1, ColonPos - 1)));
      Val := Trim(Copy(CleanLine, ColonPos + 1, MaxInt));

      if Key = 'use_default_excludes' then
      begin
        CurrentListKey := '';
        ValLower := LowerCase(StripQuotes(Val));
        if (ValLower = 'true') or (ValLower = 'yes') or (ValLower = '1') then
          APolicy.UseDefaultExcludes := True
        else if (ValLower = 'false') or (ValLower = 'no') or (ValLower = '0') then
          APolicy.UseDefaultExcludes := False
        else
        begin
          AErrorMsg := Format('Invalid boolean for use_default_excludes at line %d: %s',
            [LineIdx + 1, Val]);
          Exit;
        end;
      end
      else if Key = 'skip_binary' then
      begin
        CurrentListKey := '';
        ValLower := LowerCase(StripQuotes(Val));
        if (ValLower = 'true') or (ValLower = 'yes') or (ValLower = '1') then
          APolicy.SkipBinary := True
        else if (ValLower = 'false') or (ValLower = 'no') or (ValLower = '0') then
          APolicy.SkipBinary := False
        else
        begin
          AErrorMsg := Format('Invalid boolean for skip_binary at line %d: %s',
            [LineIdx + 1, Val]);
          Exit;
        end;
      end
      else if Key = 'follow_links' then
      begin
        CurrentListKey := '';
        ValLower := LowerCase(StripQuotes(Val));
        if (ValLower = 'true') or (ValLower = 'yes') or (ValLower = '1') then
          APolicy.FollowLinks := True
        else if (ValLower = 'false') or (ValLower = 'no') or (ValLower = '0') then
          APolicy.FollowLinks := False
        else
        begin
          AErrorMsg := Format('Invalid boolean for follow_links at line %d: %s',
            [LineIdx + 1, Val]);
          Exit;
        end;
      end
      else if Key = 'max_file_size_bytes' then
      begin
        CurrentListKey := '';
        if not TryStrToInt64(StripQuotes(Val), IntVal) or (IntVal < 0) then
        begin
          AErrorMsg := Format('Invalid non-negative integer for max_file_size_bytes at line %d: %s',
            [LineIdx + 1, Val]);
          Exit;
        end;
        APolicy.MaxFileSizeBytes := IntVal;
      end
      else if (Key = 'include') or (Key = 'exclude') then
      begin
        if Val = '' then
        begin
          // 后续多行列表
          CurrentListKey := Key;
        end
        else if Val.StartsWith('[') then
        begin
          CurrentListKey := '';
          if not ParseInlineList(Val, InlineItems) then
          begin
            AErrorMsg := Format('Invalid inline list syntax at line %d: %s', [LineIdx + 1, Val]);
            Exit;
          end;
          for Item in InlineItems do
          begin
            if Key = 'include' then
              IncList.Add(Item)
            else
              ExcList.Add(Item);
          end;
        end
        else
        begin
          AErrorMsg := Format('Expected list format for %s at line %d: %s', [Key, LineIdx + 1, Val]);
          Exit;
        end;
      end
      else
      begin
        // 未知键直接 fail-closed
        AErrorMsg := Format('Unknown policy key ''%s'' at line %d', [Key, LineIdx + 1]);
        Exit;
      end;
    end;

    APolicy.Includes := IncList.ToArray;
    APolicy.Excludes := ExcList.ToArray;

    // 校验模式合法性
    if not APolicy.Validate(AErrorMsg) then
      Exit;

    Result := True;
  finally
    IncList.Free;
    ExcList.Free;
  end;
end;

function LoadScanPolicyFromFile(const AFilePath: string;
  out APolicy: TScanPolicy; out AErrorMsg: string): Boolean;
var
  FullFilePath: string;
  Content: string;
begin
  Result := False;
  AErrorMsg := '';
  APolicy.SetDefaults;

  try
    FullFilePath := TPath.GetFullPath(AFilePath);
  except
    on E: Exception do
    begin
      AErrorMsg := 'Invalid policy file path: ' + AFilePath;
      Exit;
    end;
  end;

  if not TFile.Exists(FullFilePath) then
  begin
    AErrorMsg := 'Policy file not found: ' + FullFilePath;
    Exit;
  end;

  try
    Content := TFile.ReadAllText(FullFilePath, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      AErrorMsg := 'Failed to read policy file: ' + E.Message;
      Exit;
    end;
  end;

  Result := LoadScanPolicyFromString(Content, FullFilePath, APolicy, AErrorMsg);
end;

function TryFindDefaultPolicyFile(out AFoundPath: string): Boolean;
var
  ExeDir: string;
  Candidates: array[0..3] of string;
  Candidate: string;
begin
  Result := False;
  AFoundPath := '';
  ExeDir := ExtractFilePath(ParamStr(0));

  Candidates[0] := TPath.Combine(ExeDir, 'config\scan-policy.yaml');
  Candidates[1] := TPath.Combine(ExeDir, '..\config\scan-policy.yaml');
  Candidates[2] := TPath.Combine(GetCurrentDir, 'config\scan-policy.yaml');
  Candidates[3] := TPath.Combine(ExeDir, 'scan-policy.yaml');

  for Candidate in Candidates do
  begin
    try
      var Full := TPath.GetFullPath(Candidate);
      if TFile.Exists(Full) then
      begin
        AFoundPath := Full;
        Exit(True);
      end;
    except
    end;
  end;
end;

end.
