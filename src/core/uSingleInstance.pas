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
var
  Wnd: HWND;
  ClassName: array[0..255] of Char;
begin
  Result := 0;
  Wnd := FindWindow(nil, 'OmniSync');
  while Wnd <> 0 do
  begin
    // 验证窗口类名确保是我们的主窗口
    if GetClassName(Wnd, ClassName, Length(ClassName)) > 0 then
    begin
      if Pos('TMainForm', string(ClassName)) > 0 then
      begin
        Result := Wnd;
        Break;
      end;
    end;
    Wnd := FindWindowEx(0, Wnd, nil, 'OmniSync');
  end;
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
