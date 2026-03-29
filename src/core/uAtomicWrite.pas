unit uAtomicWrite;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils;

type
  TAtomicWrite = class
  private
    class function GetTempFilePath(const OriginalPath: string): string;
    class function ReplaceTempFile(const TempPath, FilePath: string): Boolean; static;
  public
    class function WriteAllText(const FilePath, Content: string; Encoding: TEncoding = nil): Boolean;
    class function WriteAllBytes(const FilePath: string; const Content: TBytes): Boolean;
    class function SaveStringList(const FilePath: string; List: TStrings; Encoding: TEncoding = nil): Boolean;
    class procedure CleanupTempFiles(const DirectoryPath: string);
    class procedure CleanupAppTempFiles;
  end;

implementation

{$IFDEF MSWINDOWS}
const
  MOVEFILE_REPLACE_EXISTING = $00000001;

function MoveFileExW(lpExistingFileName, lpNewFileName: PWideChar; dwFlags: LongWord): LongBool; stdcall;
  external 'kernel32.dll' name 'MoveFileExW';

function MoveFileW(lpExistingFileName, lpNewFileName: PWideChar): LongBool; stdcall;
  external 'kernel32.dll' name 'MoveFileW';
{$ENDIF}

const
  TMP_EXTENSION = '.tmp';

class function TAtomicWrite.GetTempFilePath(const OriginalPath: string): string;
begin
  Result := OriginalPath + TMP_EXTENSION;
end;

class function TAtomicWrite.ReplaceTempFile(const TempPath, FilePath: string): Boolean;
begin
  {$IFDEF MSWINDOWS}
  if TFile.Exists(FilePath) then
    Result := MoveFileExW(PWideChar(TempPath), PWideChar(FilePath), MOVEFILE_REPLACE_EXISTING)
  else
    Result := MoveFileW(PWideChar(TempPath), PWideChar(FilePath));
  {$ELSE}
  Result := RenameFile(TempPath, FilePath);
  if (not Result) and TFile.Exists(FilePath) then
  begin
    TFile.Delete(FilePath);
    Result := RenameFile(TempPath, FilePath);
  end;
  {$ENDIF}
end;

class function TAtomicWrite.WriteAllText(const FilePath, Content: string; Encoding: TEncoding): Boolean;
var
  TempPath: string;
  UsedEncoding: TEncoding;
  Dir: string;
begin
  Result := False;
  TempPath := GetTempFilePath(FilePath);
  
  if Encoding = nil then
    UsedEncoding := TEncoding.UTF8
  else
    UsedEncoding := Encoding;
  
  try
    // 确保目录存在（忽略当前目录空路径）
    Dir := TPath.GetDirectoryName(FilePath);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    
    // 写入临时文件
    TFile.WriteAllText(TempPath, Content, UsedEncoding);
    
    // 原子替换
    if not ReplaceTempFile(TempPath, FilePath) then
    begin
      TFile.Delete(TempPath);
      Exit;
    end;
    
    Result := True;
  except
    on Exception do
    begin
      // 清理临时文件
      if TFile.Exists(TempPath) then
        try TFile.Delete(TempPath); except end;
    end;
  end;
end;

class function TAtomicWrite.WriteAllBytes(const FilePath: string; const Content: TBytes): Boolean;
var
  TempPath: string;
  Dir: string;
begin
  Result := False;
  TempPath := GetTempFilePath(FilePath);
  
  try
    Dir := TPath.GetDirectoryName(FilePath);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    TFile.WriteAllBytes(TempPath, Content);
    
    if not ReplaceTempFile(TempPath, FilePath) then
    begin
      TFile.Delete(TempPath);
      Exit;
    end;
    
    Result := True;
  except
    on Exception do
    begin
      if TFile.Exists(TempPath) then
        try TFile.Delete(TempPath); except end;
    end;
  end;
end;

class function TAtomicWrite.SaveStringList(const FilePath: string; List: TStrings; Encoding: TEncoding): Boolean;
var
  TempPath: string;
  UsedEncoding: TEncoding;
  Dir: string;
begin
  Result := False;
  TempPath := GetTempFilePath(FilePath);
  
  if Encoding = nil then
    UsedEncoding := TEncoding.UTF8
  else
    UsedEncoding := Encoding;
  
  try
    Dir := TPath.GetDirectoryName(FilePath);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    List.SaveToFile(TempPath, UsedEncoding);
    
    if not ReplaceTempFile(TempPath, FilePath) then
    begin
      TFile.Delete(TempPath);
      Exit;
    end;
    
    Result := True;
  except
    on Exception do
    begin
      if TFile.Exists(TempPath) then
        try TFile.Delete(TempPath); except end;
    end;
  end;
end;

class procedure TAtomicWrite.CleanupTempFiles(const DirectoryPath: string);
var
  Files: TArray<string>;
  FilePath: string;
begin
  if not TDirectory.Exists(DirectoryPath) then Exit;
  
  try
    Files := TDirectory.GetFiles(DirectoryPath, '*' + TMP_EXTENSION);
    for FilePath in Files do
    begin
      try
        TFile.Delete(FilePath);
      except
        // 忽略删除错误（文件可能正在使用）
      end;
    end;
  except
    // 忽略枚举错误
  end;
end;

class procedure TAtomicWrite.CleanupAppTempFiles;
var
  AppDataPath: string;
begin
  AppDataPath := TPath.Combine(TPath.GetDocumentsPath, 'OmniSync');
  CleanupTempFiles(AppDataPath);
end;

end.
