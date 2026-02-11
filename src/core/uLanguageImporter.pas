{ ============================================================================
  uLanguageImporter - Language Pack Importer
  
  Version: 1.0
  Description: Imports language .ini files into UniBase I18nTexts table.
               Provides automatic migration from file-based i18n to database-based.
  
  Usage:
    Call ImportLanguageFiles() once during application startup after UniBase init.
    The importer checks a version flag to avoid re-importing on every start.
  ============================================================================ }

unit uLanguageImporter;

interface

uses
  System.SysUtils, System.Classes, System.Types, System.IOUtils;

/// <summary>
/// Import all language .ini files from the langs/ directory into UniBase I18nTexts table.
/// Only imports if not already imported (checks version flag in Settings).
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
function ImportLanguageFile(const AIniPath, ALangCode: string): Integer;

implementation

uses
  FireDAC.Comp.Client,
  UniBase.Manager,
  UniBase.Config;

const
  LANG_IMPORT_VERSION = '1.4';  // Incremented to force re-import
  CONFIG_KEY_LANG_VERSION = 'i18n.ImportVersion';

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

function GetLangsDirectory: string;
var
  ExeDir: string;
  Candidate: string;
  UB: TUniBaseManager;
begin
  // 1) Prefer EXE-relative langs folder (release mode)
  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  Candidate := TPath.Combine(ExeDir, 'langs');
  if IsValidLangsDir(Candidate) then
    Exit(Candidate);

  // 2) Try UniBase RootPath (if available)
  UB := UniBase.Manager.UniBase;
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
  Lines: TStringList;
  Line: string;
  Section: string;
  Key: string;
  SourceText: string;
  TranslatedText: string;
  P: Integer;
  Query: TFDQuery;
  UB: TUniBaseManager;
  NowStr: string;
begin
  Result := 0;

  if not FileExists(AIniPath) then
    Exit;

  UB := UniBase.Manager.UniBase;
  if not Assigned(UB) or not UB.IsInitialized then
    Exit;

  NowStr := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now);

  // NOTE: Do NOT use TIniFile on Windows for UTF-8 ini; parse as UTF-8 text directly.
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(AIniPath, TEncoding.UTF8);

    Query := TFDQuery.Create(nil);
    try
      Query.Connection := UB.ConfigDB;
      Query.SQL.Text :=
        'INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText, LastUsedAt) ' +
        'VALUES (:SourceText, :LangCode, :TranslatedText, :LastUsedAt)';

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

        Query.ParamByName('SourceText').AsString := SourceText;
        Query.ParamByName('LangCode').AsString := ALangCode;
        Query.ParamByName('TranslatedText').AsString := TranslatedText;
        Query.ParamByName('LastUsedAt').AsString := NowStr;
        Query.ExecSQL;

        Inc(Result);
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
  FilePath, FileName, LangCode: string;
  TotalImported: Integer;
  CurrentVersion: string;
  I: Integer;
begin
  // Check if already imported (unless forced)
  if not AForce then
  begin
    CurrentVersion := GetConfig(CONFIG_KEY_LANG_VERSION, '');
    if CurrentVersion = LANG_IMPORT_VERSION then
      Exit;  // Already imported this version
  end;
  
  LangsDir := GetLangsDirectory;
  if not TDirectory.Exists(LangsDir) then
    Exit;
    
  // Find all .ini files
  Files := TDirectory.GetFiles(LangsDir, '*.ini');
  if Length(Files) = 0 then
    Exit;
    
  TotalImported := 0;
  
  for I := 0 to High(Files) do
  begin
    FilePath := Files[I];
    FileName := TPath.GetFileNameWithoutExtension(FilePath);
    
    // FileName should be the language code (e.g., "zh-CN", "en-US")
    LangCode := FileName;
    
    // Import this language file
    TotalImported := TotalImported + ImportLanguageFile(FilePath, LangCode);
  end;
  
  // Record import version to avoid re-importing
  if TotalImported > 0 then
    SetConfig(CONFIG_KEY_LANG_VERSION, LANG_IMPORT_VERSION);
end;

procedure ImportLanguageFiles;
begin
  DoImportLanguageFiles(False);
end;

procedure ForceImportLanguageFiles;
begin
  DoImportLanguageFiles(True);
end;

end.
