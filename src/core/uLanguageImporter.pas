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
  System.SysUtils, System.Classes, System.Types, System.IniFiles, System.IOUtils;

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
  LANG_IMPORT_VERSION = '1.0';  // Increment this to force re-import after schema changes
  CONFIG_KEY_LANG_VERSION = 'i18n.ImportVersion';

function GetLangsDirectory: string;
begin
  // langs/ directory is relative to EXE path
  Result := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'langs');
end;

function ImportLanguageFile(const AIniPath, ALangCode: string): Integer;
var
  Ini: TIniFile;
  Sections: TStringList;
  Keys: TStringList;
  I, J: Integer;
  Section, Key, SourceText, TranslatedText: string;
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
  
  Ini := TIniFile.Create(AIniPath);
  Sections := TStringList.Create;
  Keys := TStringList.Create;
  try
    // Read all sections
    Ini.ReadSections(Sections);
    
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := UB.ConfigDB;
      
      // Prepare INSERT OR REPLACE statement
      Query.SQL.Text := 
        'INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText, LastUsedAt) ' +
        'VALUES (:SourceText, :LangCode, :TranslatedText, :LastUsedAt)';
      
      for I := 0 to Sections.Count - 1 do
      begin
        Section := Sections[I];
        Keys.Clear;
        Ini.ReadSection(Section, Keys);
        
        for J := 0 to Keys.Count - 1 do
        begin
          Key := Keys[J];
          // SourceText format: Section.Key (e.g., "App.Name", "Nav.LocalTasks")
          SourceText := Section + '.' + Key;
          TranslatedText := Ini.ReadString(Section, Key, '');
          
          // Skip empty values
          if TranslatedText = '' then
            Continue;
            
          Query.ParamByName('SourceText').AsString := SourceText;
          Query.ParamByName('LangCode').AsString := ALangCode;
          Query.ParamByName('TranslatedText').AsString := TranslatedText;
          Query.ParamByName('LastUsedAt').AsString := NowStr;
          Query.ExecSQL;
          
          Inc(Result);
        end;
      end;
    finally
      Query.Free;
    end;
  finally
    Keys.Free;
    Sections.Free;
    Ini.Free;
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
