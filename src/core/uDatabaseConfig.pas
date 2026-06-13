unit uDatabaseConfig;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.IOUtils, DeepBase.i18n, DeepBase.Manager, DeepBase.Config,
  uStoragePaths;

type
  TDatabaseConfig = class
  public
    /// <summary>
    /// 获取应该使用的数据库路径
    /// 如果程序是 syncLocal.exe，返回 syncLocal.db
    /// 如果程序是 MoveC.exe 或其他，返回 MoveC.db
    /// </summary>
    class function GetDatabasePath: string;
    
    /// <summary>
    /// 判断当前程序是否为 syncLocal
    /// </summary>
    class function IsSyncLocalProgram: Boolean;
    
    /// <summary>
    /// 获取当前程序的完整路径
    /// </summary>
    class function GetProgramPath: string;
    
    /// <summary>
    /// 获取程序执行目录
    /// </summary>
    class function GetProgramDir: string;
  end;

implementation

class function TDatabaseConfig.GetProgramPath: string;
begin
  Result := ParamStr(0);
end;

class function TDatabaseConfig.GetProgramDir: string;
begin
  Result := TPath.GetDirectoryName(GetProgramPath);
end;

class function TDatabaseConfig.IsSyncLocalProgram: Boolean;
var
  ExeName: string;
begin
  ExeName := TPath.GetFileName(GetProgramPath).ToLower;
  Result := (ExeName = 'synclocal.exe');
end;

class function TDatabaseConfig.GetDatabasePath: string;
var
  UB: TDeepBaseManager;
  ExeName: string;
  ConfiguredPath: string;
begin
  ExeName := TPath.GetFileNameWithoutExtension(GetProgramPath);
  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) then
    raise Exception.Create('DeepBase manager is unavailable');
  if not UB.Initialize then
    raise Exception.Create('DeepBase init failed: ' + UB.LastError);

  ConfiguredPath := Trim(GetConfig('DB2.Path', ''));
  if ConfiguredPath = '' then
    ConfiguredPath := TPath.Combine('data', ExeName + '.db');

  if TPath.IsPathRooted(ConfiguredPath) then
    Result := ConfiguredPath
  else
    Result := TPath.Combine(GetDeepBaseRootPath(False), ConfiguredPath);
end;

end.
