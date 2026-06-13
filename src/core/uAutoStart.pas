unit uAutoStart;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, Winapi.Windows;

type
  TAutoStart = class
  private
    class function GetAppPath: string;
    class function GetRegistryKey: string;
  public
    class function IsEnabled: Boolean;
    class procedure Enable;
    class procedure Disable;
    class procedure SetEnabled(AEnabled: Boolean);
  end;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}

const
  REGISTRY_RUN_KEY = 'Software\Microsoft\Windows\CurrentVersion\Run';
  APP_NAME = 'DeepSync';

class function TAutoStart.GetAppPath: string;
begin
  Result := ParamStr(0);
end;

class function TAutoStart.GetRegistryKey: string;
begin
  Result := APP_NAME;
end;

class function TAutoStart.IsEnabled: Boolean;
var
  Key: HKEY;
  DataType: DWORD;
  DataSize: DWORD;
begin
  Result := False;

  if RegOpenKeyEx(HKEY_CURRENT_USER, PChar(REGISTRY_RUN_KEY), 0, KEY_READ, Key) <> ERROR_SUCCESS then
    Exit;
  try
    DataType := 0;
    DataSize := 0;
    Result := RegQueryValueEx(Key, PChar(GetRegistryKey), nil, @DataType, nil, @DataSize) = ERROR_SUCCESS;
  finally
    RegCloseKey(Key);
  end;
end;

class procedure TAutoStart.Enable;
var
  Key: HKEY;
  Disposition: DWORD;
  AppPath: string;
  Value: string;
  DataSize: DWORD;
begin
  AppPath := GetAppPath;
  Value := '"' + AppPath + '" --minimized';

  if RegCreateKeyEx(HKEY_CURRENT_USER, PChar(REGISTRY_RUN_KEY), 0, nil, 0, KEY_SET_VALUE, nil, Key, @Disposition) <> ERROR_SUCCESS then
    Exit;
  try
    DataSize := (Length(Value) + 1) * SizeOf(Char);
    RegSetValueEx(Key, PChar(GetRegistryKey), 0, REG_SZ, PByte(PChar(Value)), DataSize);
  finally
    RegCloseKey(Key);
  end;
end;

class procedure TAutoStart.Disable;
var
  Key: HKEY;
begin
  if RegOpenKeyEx(HKEY_CURRENT_USER, PChar(REGISTRY_RUN_KEY), 0, KEY_SET_VALUE, Key) <> ERROR_SUCCESS then
    Exit;
  try
    RegDeleteValue(Key, PChar(GetRegistryKey));
  finally
    RegCloseKey(Key);
  end;
end;

class procedure TAutoStart.SetEnabled(AEnabled: Boolean);
begin
  if AEnabled then
    Enable
  else
    Disable;
end;

{$ENDIF}

end.
