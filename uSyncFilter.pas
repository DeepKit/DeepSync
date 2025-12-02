unit uSyncFilter;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Masks,
  System.RegularExpressions, System.DateUtils, System.Generics.Collections,
  System.Win.Registry, Winapi.Windows;

type
  /// <summary>
  /// 同步过滤器 - 处理文件忽略规则
  /// 支持通配符、正则表达式、大小过滤、时间过滤
  /// </summary>
  TSyncFilter = class
  private
    // 通配符规则
    FIgnoreMasks: TArray<string>;
    // 正则表达式规则
    FIgnoreRegexList: TList<TRegEx>;
    // 大小过滤
    FHasSizeMin: Boolean;
    FHasSizeMax: Boolean;
    FSizeMinBytes: Int64;
    FSizeMaxBytes: Int64;
    // 时间过滤
    FHasTimeAfter: Boolean;
    FHasTimeBefore: Boolean;
    FTimeAfter: TDateTime;
    FTimeBefore: TDateTime;
    // 源规则文本
    FRulesText: string;
    FIncludeGlobalRules: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    
    /// <summary>
    /// 解析忽略规则文本
    /// </summary>
    /// <param name="ARulesText">规则文本，多条规则用 ,;换行 分隔</param>
    procedure ParseRules(const ARulesText: string);
    
    /// <summary>
    /// 判断文件是否应被忽略
    /// </summary>
    function ShouldIgnore(const APath: string): Boolean;
    
    /// <summary>
    /// 清除所有规则
    /// </summary>
    procedure Clear;
    
    /// <summary>
    /// 获取通配符规则数组（供 TFileScanner 使用）
    /// </summary>
    function GetIgnorePatterns: TArray<string>;
    
    property RulesText: string read FRulesText;
    property IncludeGlobalRules: Boolean read FIncludeGlobalRules write FIncludeGlobalRules;
  end;

/// <summary>
/// 获取全局排除规则（从注册表读取）
/// </summary>
function GetGlobalExcludeRules: string;

/// <summary>
/// 解析大小字符串为字节数
/// </summary>
function ParseSizeToBytes(const Txt: string; out Value: Int64): Boolean;

implementation

function GetGlobalExcludeRules: string;
const
  RegPath = 'Software\MoveC\syncLocal';
  RegValue = 'GlobalExcludeRules';
var
  R: TRegistry;
begin
  Result := '';
  R := TRegistry.Create;
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKey(RegPath, False) then
    begin
      if R.ValueExists(RegValue) then
        Result := R.ReadString(RegValue);
      R.CloseKey;
    end;
  finally
    R.Free;
  end;
end;

function ParseSizeToBytes(const Txt: string; out Value: Int64): Boolean;
var
  N: Double;
  U: string;
  Dig: string;
  C: Char;
begin
  Result := False;
  Dig := '';
  U := '';
  for C in Txt do
  begin
    if CharInSet(C, ['0'..'9', '.']) then
      Dig := Dig + C
    else if C <> ' ' then
      U := U + C;
  end;
  if Dig = '' then Exit(False);
  N := StrToFloatDef(Dig, -1);
  if N < 0 then Exit(False);
  U := LowerCase(Trim(U));
  if (U = '') or (U = 'b') then
    Value := Trunc(N)
  else if (U = 'kb') or (U = 'k') then
    Value := Trunc(N * 1024)
  else if (U = 'mb') or (U = 'm') then
    Value := Trunc(N * 1024 * 1024)
  else if (U = 'gb') or (U = 'g') then
    Value := Trunc(N * 1024 * 1024 * 1024)
  else
    Exit(False);
  Result := True;
end;

function TryParseDate(const Txt: string; out D: TDateTime): Boolean;
begin
  // try ISO format first
  Result := TryISO8601ToDate(Txt, D) or TryStrToDate(Txt, D);
end;

{ TSyncFilter }

constructor TSyncFilter.Create;
begin
  inherited Create;
  FIgnoreRegexList := TList<TRegEx>.Create;
  FIncludeGlobalRules := True;
  Clear;
end;

destructor TSyncFilter.Destroy;
begin
  FreeAndNil(FIgnoreRegexList);
  inherited;
end;

procedure TSyncFilter.Clear;
begin
  SetLength(FIgnoreMasks, 0);
  if Assigned(FIgnoreRegexList) then
    FIgnoreRegexList.Clear;
  FHasSizeMin := False;
  FHasSizeMax := False;
  FSizeMinBytes := 0;
  FSizeMaxBytes := 0;
  FHasTimeAfter := False;
  FHasTimeBefore := False;
  FTimeAfter := 0;
  FTimeBefore := 0;
  FRulesText := '';
end;

procedure TSyncFilter.ParseRules(const ARulesText: string);
var
  Parts: TArray<string>;
  S: string;
  L: TList<string>;
  Pattern: string;
  GlobalRules: string;
  Trimmed: string;
  ValTxt: string;
  Bytes: Int64;
  D: TDateTime;
begin
  Clear;
  FRulesText := ARulesText;
  
  // 合并任务级别和全局级别的排除规则
  S := ARulesText;
  if FIncludeGlobalRules then
  begin
    GlobalRules := GetGlobalExcludeRules;
    if GlobalRules <> '' then
    begin
      if S <> '' then
        S := S + #10 + GlobalRules
      else
        S := GlobalRules;
    end;
  end;
  
  Parts := S.Split([',', ';', #10, #13], TStringSplitOptions.ExcludeEmpty);
  L := TList<string>.Create;
  try
    for S in Parts do
    begin
      Trimmed := Trim(S);
      if Trimmed = '' then
        Continue;
        
      // advanced: size filters
      if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size>') then
      begin
        ValTxt := Trim(Copy(Trimmed, 6, MaxInt));
        if ParseSizeToBytes(ValTxt, Bytes) then
        begin
          FHasSizeMin := True;
          FSizeMinBytes := Bytes;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 5) and SameText(Copy(Trimmed, 1, 5), 'size<') then
      begin
        ValTxt := Trim(Copy(Trimmed, 6, MaxInt));
        if ParseSizeToBytes(ValTxt, Bytes) then
        begin
          FHasSizeMax := True;
          FSizeMaxBytes := Bytes;
          Continue;
        end;
      end
      // time filters
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime>') then
      begin
        ValTxt := Trim(Copy(Trimmed, 7, MaxInt));
        if TryParseDate(ValTxt, D) then
        begin
          FHasTimeAfter := True;
          FTimeAfter := D;
          Continue;
        end;
      end
      else if (Length(Trimmed) > 6) and SameText(Copy(Trimmed, 1, 6), 'mtime<') then
      begin
        ValTxt := Trim(Copy(Trimmed, 7, MaxInt));
        if TryParseDate(ValTxt, D) then
        begin
          FHasTimeBefore := True;
          FTimeBefore := D;
          Continue;
        end;
      end;
      
      // regex rule with prefix re:
      if (Length(Trimmed) >= 3) and SameText(Copy(Trimmed, 1, 3), 're:') then
      begin
        Pattern := Trim(Copy(Trimmed, 4, MaxInt));
        if Pattern <> '' then
        begin
          try
            FIgnoreRegexList.Add(TRegEx.Create(Pattern, [roIgnoreCase]));
          except
            // ignore invalid regex and treat as mask fallback
            L.Add(Trimmed);
          end;
        end;
      end
      else
      begin
        L.Add(Trimmed);
      end;
    end;
    FIgnoreMasks := L.ToArray;
  finally
    L.Free;
  end;
end;

function TSyncFilter.ShouldIgnore(const APath: string): Boolean;
var
  M: string;
  FileNameOnly: string;
  R: TRegEx;
  Sz: Int64;
  MT: TDateTime;
begin
  Result := False;
  FileNameOnly := ExtractFileName(APath);
  
  // Check wildcard masks
  if Length(FIgnoreMasks) > 0 then
  begin
    for M in FIgnoreMasks do
    begin
      if (M <> '') and (MatchesMask(FileNameOnly, M) or MatchesMask(APath, M)) then
        Exit(True);
    end;
  end;
  
  // Check regex rules
  if Assigned(FIgnoreRegexList) and (FIgnoreRegexList.Count > 0) then
  begin
    for R in FIgnoreRegexList do
    begin
      if R.IsMatch(APath) or R.IsMatch(FileNameOnly) then
        Exit(True);
    end;
  end;
  
  // Advanced size/time filters (exclude files not meeting constraints)
  if TFile.Exists(APath) then
  begin
    if FHasSizeMin or FHasSizeMax then
    begin
      try
        Sz := TFile.GetSize(APath);
        if FHasSizeMin and (Sz < FSizeMinBytes) then Exit(True);
        if FHasSizeMax and (Sz > FSizeMaxBytes) then Exit(True);
      except
      end;
    end;
    if FHasTimeAfter or FHasTimeBefore then
    begin
      try
        MT := TFile.GetLastWriteTime(APath);
        if FHasTimeAfter and (MT < FTimeAfter) then Exit(True);
        if FHasTimeBefore and (MT > FTimeBefore) then Exit(True);
      except
      end;
    end;
  end;
end;

function TSyncFilter.GetIgnorePatterns: TArray<string>;
begin
  Result := FIgnoreMasks;
end;

end.
