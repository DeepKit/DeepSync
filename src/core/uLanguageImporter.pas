{ ============================================================================
  uLanguageImporter - Language Pack Importer

  Version: 2.0
  Description: Imports language assets into DeepBase I18nTexts.
               Called once at startup; the import is gated by a content
               fingerprint of the langs\ directory, so an unchanged language
               pack costs one metadata scan and zero DB writes.

  Usage:
    ImportLanguageFiles()   - startup path, fingerprint-gated.
    ForceImportLanguageFiles() - maintenance tooling, always re-imports.
  ============================================================================ }

unit uLanguageImporter;

interface

uses
  System.SysUtils, System.Classes, System.Types, System.IOUtils,
  FireDAC.Stan.Param,
  FireDAC.Comp.Client;

/// <summary>
/// Import language assets into DeepBase I18nTexts if the langs\ content
/// fingerprint differs from the one recorded in ConfigDB.
/// </summary>
procedure ImportLanguageFiles;

/// <summary>
/// Force re-import of all language files (ignores version flag).
/// </summary>
procedure ForceImportLanguageFiles;

/// <summary>
/// Import a single language .ini file.
/// </summary>
/// <param name="AIniPath">Full path to the .ini file</param>
/// <param name="ALangCode">Language code (e.g., 'zh-CN', 'en-US')</param>
/// <returns>Number of entries imported</returns>
function ImportLanguageFile(const AIniPath, ALangCode: string): Integer; overload;

/// <summary>
/// Import a single language .ini file into an explicit connection (test seam).
/// </summary>
function ImportLanguageFile(AConn: TFDConnection; const AIniPath,
  ALangCode: string): Integer; overload;

implementation

uses
  Data.DB,
  System.Hash,
  DeepBase.Manager,
  DeepBase.Config,
  uStoragePaths,
  uLogger;

const
  // langs\ 目录内容指纹（文件名 + 大小 + UTC 修改时间）落盘后，只有语言包真的变了才重导。
  CONFIG_KEY_LANGS_HASH = 'i18n.LangsHash';
  // 无 ini 语言包时退回 import_i18n.sql 种子，用 SQL 文件自身指纹做幂等。
  CONFIG_KEY_SQL_HASH = 'i18n.ImportSqlHash';
  CONFIG_KEY_ALLOW_RUNTIME_IMPORT = 'I18n.AllowRuntimeImport';

function AllowRuntimeImport: Boolean;
begin
  try
    Result := not SameText(Trim(GetConfig(CONFIG_KEY_ALLOW_RUNTIME_IMPORT, '1')), '0');
  except
    Result := True;
  end;
end;

function GetI18nSqlPath: string;
var
  ExeDir: string;
  UB: TDeepBaseManager;
  Candidate: string;
begin
  Result := '';
  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  Candidate := TPath.Combine(ExeDir, 'import_i18n.sql');
  if FileExists(Candidate) then
    Exit(Candidate);

  Candidate := TPath.Combine(ExeDir, 'langs\import_i18n.sql');
  if FileExists(Candidate) then
    Exit(Candidate);

  UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized then
  begin
    Candidate := TPath.Combine(UB.RootPath, 'import_i18n.sql');
    if FileExists(Candidate) then
      Exit(Candidate);
    Candidate := TPath.Combine(UB.RootPath, 'langs\import_i18n.sql');
    if FileExists(Candidate) then
      Exit(Candidate);
  end;
end;

function ImportLanguageSql(const ASqlPath: string): Integer;
var
  Lines: TStringList;
  Line: string;
  Query: TFDQuery;
  UB: TDeepBaseManager;
  Conn: TFDConnection;
  TotalImported: Integer;
begin
  Result := 0;
  if not FileExists(ASqlPath) then
    Exit;

  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) or not UB.IsInitialized then
    Exit;

  Conn := TFDConnection(UB.ConfigDB);
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(ASqlPath, TEncoding.UTF8);
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := Conn;
      TotalImported := 0;
      Conn.StartTransaction;
      try
        for var I := 0 to Lines.Count - 1 do
        begin
          Line := Trim(Lines[I]);
          if (Line = '') or (Copy(Line, 1, 2) = '--') then
            Continue;
          if Line.EndsWith(';') then
            Line := Copy(Line, 1, Length(Line) - 1);
          if Line = '' then
            Continue;
          Query.SQL.Text := Line;
          Query.ExecSQL;
          Inc(TotalImported);
        end;
        Conn.Commit;
      except
        Conn.Rollback;
        TotalImported := 0;
      end;
      Result := TotalImported;
    finally
      Query.Free;
    end;
  finally
    Lines.Free;
  end;
end;

procedure LogI18nImport(const ASource: string; const ACount: Integer);
begin
  try
    Logger.LogInfo('DeepSync.I18n', Format('I18n imported from %s: %d entries', [ASource, ACount]));
  except
    // ignore logging failures
  end;
end;

procedure FinalizeI18nSql(const ASqlPath: string);
var
  DataDir: string;
  TargetPath: string;
begin
  if ASqlPath = '' then
    Exit;
  DataDir := GetDeepBaseDataPath;
  TargetPath := TPath.Combine(DataDir, TPath.GetFileName(ASqlPath));
  try
    MoveFileToDataDirectory(ASqlPath, TargetPath);
  except
    // ignore move errors
  end;
end;

function IsValidLangsDir(const ADir: string): Boolean;
var
  Files: TStringDynArray;
begin
  Result := False;
  if (ADir = '') or (not TDirectory.Exists(ADir)) then
    Exit;
  Files := TDirectory.GetFiles(ADir, '*.ini');
  Result := Length(Files) > 0;
end;

function FindLangsDirUpwards(const StartDir: string; MaxDepth: Integer = 6): string;
var
  Dir: string;
  I: Integer;
  Candidate: string;
begin
  Result := '';
  Dir := ExcludeTrailingPathDelimiter(StartDir);
  if Dir = '' then Exit;

  for I := 0 to MaxDepth do
  begin
    Candidate := TPath.Combine(Dir, 'langs');
    if IsValidLangsDir(Candidate) then
      Exit(Candidate);

    // Move to parent
    if Dir = ExtractFileDrive(Dir) + PathDelim then
      Break;
    Dir := ExtractFileDir(Dir);
    if Dir = '' then
      Break;
  end;
end;

function FileFingerprint(const AFilePath: string): string;
begin
  Result := Format('%s|%d|%s', [
    TPath.GetFileName(AFilePath),
    TFile.GetSize(AFilePath),
    FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', TFile.GetLastWriteTimeUtc(AFilePath))]);
end;

/// <summary>
/// langs\ 目录内容指纹：目录下所有 .ini 的文件名/大小/UTC 修改时间排序后求 SHA256。
/// 语言包无变化时返回恒定值，让启动期导入变成零写操作。
/// </summary>
function ComputeLangsFingerprint(const ALangsDir: string): string;
var
  Entries: TStringList;
  Files: TStringDynArray;
  I: Integer;
begin
  Result := '';
  if (ALangsDir = '') or (not TDirectory.Exists(ALangsDir)) then
    Exit;

  Files := TDirectory.GetFiles(ALangsDir, '*.ini');
  if Length(Files) = 0 then
    Exit;

  Entries := TStringList.Create;
  try
    // Sorted 保证跨盘/跨进程的目录枚举顺序不影响指纹。
    Entries.Sorted := True;
    for I := 0 to High(Files) do
      Entries.Add(FileFingerprint(Files[I]));
    Result := THashSHA2.GetHashString(Entries.Text, THashSHA2.TSHA2Version.SHA256);
  finally
    Entries.Free;
  end;
end;

function GetLangsDirectory: string;
var
  ExeDir: string;
  Candidate: string;
  UB: TDeepBaseManager;
begin
  // 1) Prefer EXE-relative langs folder (release mode)
  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  Candidate := TPath.Combine(ExeDir, 'langs');
  if IsValidLangsDir(Candidate) then
    Exit(Candidate);

  // 2) Try DeepBase RootPath (if available)
  UB := DeepBase.Manager.DeepBase;
  if Assigned(UB) and UB.IsInitialized then
  begin
    Candidate := TPath.Combine(UB.RootPath, 'langs');
    if IsValidLangsDir(Candidate) then
      Exit(Candidate);

    Candidate := FindLangsDirUpwards(UB.RootPath);
    if Candidate <> '' then
      Exit(Candidate);
  end;

  // 3) Dev fallback: search upwards from EXE dir (bin\Win64\Debug -> project root)
  Candidate := FindLangsDirUpwards(ExeDir);
  if Candidate <> '' then
    Exit(Candidate);

  Result := '';
end;

function ImportLanguageFile(const AIniPath, ALangCode: string): Integer;
var
  UB: TDeepBaseManager;
begin
  UB := DeepBase.Manager.DeepBase;
  if (not Assigned(UB)) or (not UB.IsInitialized) then
    Exit(0);
  Result := ImportLanguageFile(TFDConnection(UB.ConfigDB), AIniPath, ALangCode);
end;

function ImportLanguageFile(AConn: TFDConnection; const AIniPath,
  ALangCode: string): Integer;
var
  Lines: TStringList;
  Line: string;
  Section: string;
  Key: string;
  SourceText: string;
  TranslatedText: string;
  P: Integer;
  Query: TFDQuery;
  Conn: TFDConnection;
  OwnTx: Boolean;
  NowStr: string;
begin
  Result := 0;

  if (not Assigned(AConn)) or (not FileExists(AIniPath)) then
    Exit;

  NowStr := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now);

  // NOTE: Do NOT use TIniFile on Windows for UTF-8 ini; parse as UTF-8 text directly.
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(AIniPath, TEncoding.UTF8);

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := AConn;
      Query.SQL.Text :=
        'INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText, LastUsedAt) ' +
        'VALUES (:SourceText, :LangCode, :TranslatedText, :LastUsedAt)';

      // 整文件单事务：SQLite 逐行自动提交会让几百个文案的导入退化成几百次 fsync。
      Conn := AConn;
      OwnTx := not Conn.InTransaction;
      if OwnTx then
        Conn.StartTransaction;
      try
        Section := '';
        for var I := 0 to Lines.Count - 1 do
        begin
          Line := Trim(Lines[I]);
          if Line = '' then
            Continue;

          // Comments
          if (Line[1] = ';') or (Line[1] = '#') then
            Continue;

          // Section header
          if (Line[1] = '[') and Line.EndsWith(']') then
          begin
            Section := Trim(Copy(Line, 2, Length(Line) - 2));
            Continue;
          end;

          if Section = '' then
            Continue;

          // Key=Value
          P := Line.IndexOf('=');
          if P < 0 then
            Continue;

          Key := Trim(Copy(Line, 1, P));
          TranslatedText := Copy(Line, P + 2, MaxInt); // keep value as-is (no TrimLeft)

          // Remove surrounding quotes (optional)
          if (Length(TranslatedText) >= 2) and (TranslatedText[1] = '"') and (TranslatedText[Length(TranslatedText)] = '"') then
            TranslatedText := Copy(TranslatedText, 2, Length(TranslatedText) - 2);

          if (Key = '') or (TranslatedText = '') then
            Continue;

          SourceText := Section + '.' + Key;

          // FireDAC 对未声明类型的命名参数会推断成 ftString（ANSI），TFDParam.SetAsString
          // 会走一遍本机代码页转换：中文在 CP936 里所以活着，emoji / 阿拉伯 / 泰文 /
          // 越南语声调 / 葡萄牙语 ç 全都变成 '?'，界面上就成了一片 "??"。
          // 必须显式声明 ftWideString，实测 (probe) 用它可以原样往返。
          Query.ParamByName('TranslatedText').DataType := ftWideString;
          Query.ParamByName('SourceText').AsString := SourceText;
          Query.ParamByName('LangCode').AsString := ALangCode;
          Query.ParamByName('TranslatedText').AsWideString := TranslatedText;
          Query.ParamByName('LastUsedAt').AsString := NowStr;
          Query.ExecSQL;

          Inc(Result);
        end;
        if OwnTx then
          Conn.Commit;
      except
        if OwnTx and Conn.InTransaction then
          Conn.Rollback;
        raise;
      end;
    finally
      Query.Free;
    end;
  finally
    Lines.Free;
  end;
end;

procedure DoImportLanguageFiles(AForce: Boolean);
var
  LangsDir: string;
  Files: TStringDynArray;
  FilePath, LangCode: string;
  TotalImported: Integer;
  Fingerprint: string;
  I: Integer;
  SqlPath, SqlHash: string;
begin
  LangsDir := GetLangsDirectory;
  if not TDirectory.Exists(LangsDir) then
    LangsDir := '';

  if LangsDir = '' then
  begin
    // 没有 ini 语言包：退回 SQL 种子，按 SQL 文件自身指纹幂等，避免每次启动重复执行。
    SqlPath := GetI18nSqlPath;
    if SqlPath = '' then
      Exit;
    SqlHash := FileFingerprint(SqlPath);
    if (not AForce) and (SqlHash = GetConfig(CONFIG_KEY_SQL_HASH, '')) then
      Exit;
    TotalImported := ImportLanguageSql(SqlPath);
    if TotalImported > 0 then
    begin
      SetConfig(CONFIG_KEY_SQL_HASH, SqlHash);
      LogI18nImport('sql', TotalImported);
      FinalizeI18nSql(SqlPath);
    end;
    Exit;
  end;
  Files := TDirectory.GetFiles(LangsDir, '*.ini');
  if Length(Files) = 0 then
    Exit;

  Fingerprint := ComputeLangsFingerprint(LangsDir);
  if (not AForce) and (Fingerprint <> '') and
     (Fingerprint = GetConfig(CONFIG_KEY_LANGS_HASH, '')) then
    Exit;  // 语言包内容未变化，跳过导入

  TotalImported := 0;

  for I := 0 to High(Files) do
  begin
    FilePath := Files[I];
    // 文件名即语言代码（如 "zh-CN" / "en-US"）
    LangCode := TPath.GetFileNameWithoutExtension(FilePath);
    TotalImported := TotalImported + ImportLanguageFile(FilePath, LangCode);
  end;

  // 记录指纹，下次启动内容未变即可零写跳过
  if TotalImported > 0 then
  begin
    SetConfig(CONFIG_KEY_LANGS_HASH, Fingerprint);
    LogI18nImport('ini', TotalImported);
  end;
end;

/// <summary>
/// 启动期入口：语言包内容有变才导入，无变时只做一次元数据扫描。
/// ConfigDB 被占用/锁定时只记日志，绝不影响启动。
/// </summary>
procedure ImportLanguageFiles;
begin
  if not AllowRuntimeImport then
    Exit;
  try
    DoImportLanguageFiles(False);
  except
    on E: Exception do
      try
        Logger.LogWarning('DeepSync.I18n', 'Language import skipped: ' + E.Message);
      except
        // ignore logging failures
      end;
  end;
end;

procedure ForceImportLanguageFiles;
begin
  DoImportLanguageFiles(True);
end;

end.
