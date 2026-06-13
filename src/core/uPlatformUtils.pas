unit uPlatformUtils;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils;

type
  /// <summary>
  /// 平台类型
  /// </summary>
  TPlatform = (
    platUnknown,
    platWindows,
    platLinux,
    platMacOS,
    platAndroid,
    platiOS
  );

  /// <summary>
  /// 平台工具 - 提供跨平台抽象
  /// </summary>
  TPlatformUtils = class
  public
    /// <summary>
    /// 获取当前平台
    /// </summary>
    class function GetCurrentPlatform: TPlatform;

    /// <summary>
    /// 是否为 Windows 平台
    /// </summary>
    class function IsWindows: Boolean;

    /// <summary>
    /// 是否为 Linux 平台
    /// </summary>
    class function IsLinux: Boolean;

    /// <summary>
    /// 是否为 macOS 平台
    /// </summary>
    class function IsMacOS: Boolean;

    /// <summary>
    /// 获取用户配置目录
    /// </summary>
    class function GetConfigDir: string; deprecated 'Use uStoragePaths.GetDeepBaseRootPath';

    /// <summary>
    /// 获取用户数据目录
    /// </summary>
    class function GetDataDir: string; deprecated 'Use uStoragePaths.GetDeepBaseDataPath';

    /// <summary>
    /// 获取临时文件目录
    /// </summary>
    class function GetTempDir: string; deprecated 'Use System.IOUtils.TPath.GetTempPath';

    /// <summary>
    /// 获取应用程序日志目录
    /// </summary>
    class function GetLogDir: string; deprecated 'Use uStoragePaths.GetDeepBaseDataPath + logs subdirectory';

    /// <summary>
    /// 获取用户主目录
    /// </summary>
    class function GetHomeDir: string; deprecated 'Use System.IOUtils.TPath.GetHomePath';

    /// <summary>
    /// 获取应用程序缓存目录
    /// </summary>
    class function GetCacheDir: string; deprecated 'Use DeepBase paths';

    /// <summary>
    /// 获取平台特定的路径分隔符
    /// </summary>
    class function GetPathSeparator: string;

    /// <summary>
    /// 获取行结束符
    /// </summary>
    class function GetLineEnding: string;

    /// <summary>
    /// 是否支持系统托盘
    /// </summary>
    class function SupportsSystemTray: Boolean;

    /// <summary>
    /// 是否支持全局快捷键
    /// </summary>
    class function SupportsGlobalHotkeys: Boolean;

    /// <summary>
    /// 是否支持文件监控 (FSEvents / inotify)
    /// </summary>
    class function SupportsFileWatching: Boolean;

    /// <summary>
    /// 是否支持音频捕获
    /// </summary>
    class function SupportsAudioCapture: Boolean;

    /// <summary>
    /// 是否支持屏幕捕获
    /// </summary>
    class function SupportsScreenCapture: Boolean;

    /// <summary>
    /// 获取平台名称
    /// </summary>
    class function GetPlatformName: string;

    /// <summary>
    /// 打开系统默认浏览器
    /// </summary>
    class procedure OpenURL(const AURL: string);

    /// <summary>
    /// 打开文件或文件夹
    /// </summary>
    class procedure OpenFile(const APath: string);

    /// <summary>
    /// 显示系统通知
    /// </summary>
    class procedure ShowNotification(const ATitle, AMessage: string);

    /// <summary>
    /// 获取本机主机名
    /// </summary>
    class function GetHostName: string;

    /// <summary>
    /// 获取本机用户名
    /// </summary>
    class function GetUserName: string;
  end;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.ShellAPI;
{$ENDIF}
{$IFDEF MACOS}
uses
  Posix.Stdlib, Posix.Unistd;
{$ENDIF}
{$IFDEF LINUX}
uses
  Posix.Stdlib, Posix.Unistd;
{$ENDIF}

{ TPlatformUtils }

class function TPlatformUtils.GetCurrentPlatform: TPlatform;
begin
  Result := platUnknown;
  {$IFDEF MSWINDOWS}
  Result := platWindows;
  {$ENDIF}
  {$IFDEF LINUX}
  Result := platLinux;
  {$ENDIF}
  {$IFDEF MACOS}
  Result := platMacOS;
  {$ENDIF}
  {$IFDEF ANDROID}
  Result := platAndroid;
  {$ENDIF}
  {$IFDEF IOS}
  Result := platiOS;
  {$ENDIF}
end;

class function TPlatformUtils.IsWindows: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.IsLinux: Boolean;
begin
  {$IFDEF LINUX}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.IsMacOS: Boolean;
begin
  {$IFDEF MACOS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.GetConfigDir: string;
var
  HomePath: string;
begin
  HomePath := TPath.GetHomePath;
  {$IFDEF MSWINDOWS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, 'AppData'), 'Roaming'), 'DeepSync');
  {$ENDIF}
  {$IFDEF LINUX}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, '.config'), 'deepsync'), '');
  {$ENDIF}
  {$IFDEF MACOS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, 'Library'), 'Application Support'), 'DeepSync');
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := TPath.Combine(HomePath, '.deepsync');
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

class function TPlatformUtils.GetDataDir: string;
var
  HomePath: string;
begin
  HomePath := TPath.GetHomePath;
  {$IFDEF MSWINDOWS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, 'AppData'), 'Local'), 'DeepSync');
  {$ENDIF}
  {$IFDEF LINUX}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, '.local'), 'share'), 'deepsync');
  {$ENDIF}
  {$IFDEF MACOS}
  Result := GetConfigDir;
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := TPath.Combine(TPath.Combine(HomePath, '.deepsync'), 'data');
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

class function TPlatformUtils.GetTempDir: string;
begin
  Result := System.IOUtils.TPath.GetTempPath;
end;

class function TPlatformUtils.GetLogDir: string;
begin
  Result := TPath.Combine(GetDataDir, 'logs');
end;

class function TPlatformUtils.GetHomeDir: string;
begin
  Result := TPath.GetHomePath;
end;

class function TPlatformUtils.GetCacheDir: string;
var
  HomePath: string;
begin
  HomePath := TPath.GetHomePath;
  {$IFDEF MSWINDOWS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(TPath.Combine(HomePath, 'AppData'), 'Local'), 'DeepSync'), 'cache');
  {$ENDIF}
  {$IFDEF LINUX}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, '.cache'), 'deepsync'), '');
  {$ENDIF}
  {$IFDEF MACOS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(HomePath, 'Library'), 'Caches'), 'DeepSync');
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := TPath.Combine(GetDataDir, 'cache');
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

class function TPlatformUtils.GetPathSeparator: string;
begin
  {$IFDEF MSWINDOWS}
  Result := '\';
  {$ENDIF}
  {$IFDEF LINUX}
  Result := '/';
  {$ENDIF}
  {$IFDEF MACOS}
  Result := '/';
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := '/';
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

class function TPlatformUtils.GetLineEnding: string;
begin
  Result := sLineBreak;
end;

class function TPlatformUtils.SupportsSystemTray: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.SupportsGlobalHotkeys: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.SupportsFileWatching: Boolean;
begin
  Result := True;
end;

class function TPlatformUtils.SupportsAudioCapture: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.SupportsScreenCapture: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

class function TPlatformUtils.GetPlatformName: string;
begin
  case GetCurrentPlatform of
    platWindows: Result := 'Windows';
    platLinux: Result := 'Linux';
    platMacOS: Result := 'macOS';
    platAndroid: Result := 'Android';
    platiOS: Result := 'iOS';
  else
    Result := 'Unknown';
  end;
end;

class procedure TPlatformUtils.OpenURL(const AURL: string);
begin
  {$IFDEF MSWINDOWS}
  ShellExecute(0, 'open', PChar(AURL), nil, nil, SW_SHOWNORMAL);
  {$ENDIF}
  {$IFDEF MACOS}
  _system(PAnsiChar(AnsiString('open "' + AURL + '" >/dev/null 2>&1 &')));
  {$ENDIF}
  {$IFDEF LINUX}
  _system(PAnsiChar(AnsiString('xdg-open "' + AURL + '" >/dev/null 2>&1 &')));
  {$ENDIF}
end;

class procedure TPlatformUtils.OpenFile(const APath: string);
begin
  {$IFDEF MSWINDOWS}
  ShellExecute(0, 'open', PChar(APath), nil, nil, SW_SHOWNORMAL);
  {$ENDIF}
  {$IFDEF MACOS}
  _system(PAnsiChar(AnsiString('open "' + APath + '" >/dev/null 2>&1 &')));
  {$ENDIF}
  {$IFDEF LINUX}
  _system(PAnsiChar(AnsiString('xdg-open "' + APath + '" >/dev/null 2>&1 &')));
  {$ENDIF}
end;

class procedure TPlatformUtils.ShowNotification(const ATitle, AMessage: string);
begin
  // Platform-specific notification - placeholder
end;

class function TPlatformUtils.GetHostName: string;
begin
  Result := 'unknown';
  {$IFDEF MSWINDOWS}
  try
    var Buffer: array[0..255] of Char;
    var BufferSize: Cardinal := Length(Buffer);
    if Winapi.Windows.GetComputerName(Buffer, BufferSize) then
      Result := Buffer;
  except
  end;
  {$ENDIF}
  {$IFDEF MACOS}
  try
    var Buffer: array[0..255] of AnsiChar;
    if gethostname(Buffer, SizeOf(Buffer)) = 0 then
      Result := string(AnsiString(Buffer));
  except
  end;
  {$ENDIF}
  {$IFDEF LINUX}
  try
    var Buffer: array[0..255] of AnsiChar;
    if gethostname(Buffer, SizeOf(Buffer)) = 0 then
      Result := string(AnsiString(Buffer));
  except
  end;
  {$ENDIF}
end;

class function TPlatformUtils.GetUserName: string;
begin
  Result := 'unknown';
  {$IFDEF MSWINDOWS}
  try
    var Buffer: array[0..255] of Char;
    var BufferSize: Cardinal := Length(Buffer);
    if Winapi.Windows.GetUserName(Buffer, BufferSize) then
      Result := Buffer;
  except
  end;
  {$ENDIF}
  {$IFDEF MACOS}
  try
    var UserPtr := getenv('USER');
    if UserPtr <> nil then
      Result := string(AnsiString(UserPtr));
  except
  end;
  {$ENDIF}
  {$IFDEF LINUX}
  try
    var UserPtr := getenv('USER');
    if UserPtr <> nil then
      Result := string(AnsiString(UserPtr));
  except
  end;
  {$ENDIF}
end;

end.
