unit uAutoStart;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, System.Win.Registry, Winapi.Windows;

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
  APP_NAME = 'OmniSync';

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
  Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(REGISTRY_RUN_KEY) then
    begin
      Result := Reg.ValueExists(GetRegistryKey);
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
end;

class procedure TAutoStart.Enable;
var
  Reg: TRegistry;
  AppPath: string;
begin
  AppPath := GetAppPath;
  Reg := TRegistry.Create(KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey(REGISTRY_RUN_KEY, True) then
    begin
      // Add --minimized flag to start minimized to tray
      Reg.WriteString(GetRegistryKey, '"' + AppPath + '" --minimized');
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
end;

class procedure TAutoStart.Disable;
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create(KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey(REGISTRY_RUN_KEY, False) then
    begin
      if Reg.ValueExists(GetRegistryKey) then
        Reg.DeleteValue(GetRegistryKey);
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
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
