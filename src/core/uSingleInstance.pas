unit uSingleInstance;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.Messages, System.SysUtils;

const
  MUTEX_NAME = 'OmniSync_SingleInstance_Mutex';
  OMNISYNC_WINDOW_CLASS = 'TMainForm';  // FMX 主窗口类名
  WM_SHOW_MAINFORM = WM_USER + 200;  // 与 uTrayIcon 中定义一致

type
  TSingleInstance = class
  private
    class var FMutexHandle: THandle;
    class function FindMainWindow: HWND;
  public
    class function TryLock: Boolean;
    class procedure Unlock;
    class procedure BroadcastShowMessage;
  end;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}

var
  GFoundMainWindow: HWND = 0;

function EnumFindMainWindowProc(Wnd: HWND; lParam: LPARAM): BOOL; stdcall;
var
  ClassName: array[0..255] of Char;
begin
  Result := True;

  if GetClassName(Wnd, ClassName, Length(ClassName)) > 0 then
  begin
    // FMX window ClassName typically includes the form class name, so match by it
    if Pos(OMNISYNC_WINDOW_CLASS, string(ClassName)) > 0 then
    begin
      GFoundMainWindow := Wnd;
      Result := False; // stop enumeration
    end;
  end;
end;

class function TSingleInstance.TryLock: Boolean;
begin
  FMutexHandle := CreateMutex(nil, True, MUTEX_NAME);
  Result := (FMutexHandle <> 0) and (GetLastError <> ERROR_ALREADY_EXISTS);
  
  if not Result and (FMutexHandle <> 0) then
  begin
    CloseHandle(FMutexHandle);
    FMutexHandle := 0;
  end;
end;

class procedure TSingleInstance.Unlock;
begin
  if FMutexHandle <> 0 then
  begin
    ReleaseMutex(FMutexHandle);
    CloseHandle(FMutexHandle);
    FMutexHandle := 0;
  end;
end;

class function TSingleInstance.FindMainWindow: HWND;
begin
  // Do not rely on window caption (it can be localized). Enumerate windows by class name.
  GFoundMainWindow := 0;
  EnumWindows(@EnumFindMainWindowProc, 0);
  Result := GFoundMainWindow;
end;

class procedure TSingleInstance.BroadcastShowMessage;
var
  TargetWnd: HWND;
begin
  // 使用 FindWindow 查找特定窗口，避免广播消息的安全风险
  TargetWnd := FindMainWindow;
  if TargetWnd <> 0 then
    PostMessage(TargetWnd, WM_SHOW_MAINFORM, 0, 0);
end;

{$ENDIF}

end.
