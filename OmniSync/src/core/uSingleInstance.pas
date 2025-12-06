unit uSingleInstance;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.Messages, System.SysUtils;

const
  MUTEX_NAME = 'OmniSync_SingleInstance_Mutex';
  WM_SHOW_MAINFORM = WM_USER + 200;  // 涓?uTrayIcon 涓畾涔変竴鑷?

type
  TSingleInstance = class
  private
    class var FMutexHandle: THandle;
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

class procedure TSingleInstance.BroadcastShowMessage;
begin
  // Broadcast message to all top-level windows to show main form
  PostMessage(HWND_BROADCAST, WM_SHOW_MAINFORM, 0, 0);
end;

{$ENDIF}

end.
