unit uSingleInstance;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.Messages, TlHelp32, System.SysUtils;

const
  MUTEX_NAME = 'OmniSync_SingleInstance_Mutex';
  WM_SHOW_MAINFORM = WM_USER + 200;  // 与 uTrayIcon 中定义一致

type
  TSingleInstance = class
  private
    class var FMutexHandle: THandle;
    class function FindMainWindow: HWND;
    class function FindExistingProcessId: DWORD; static;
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
  ProcessID: DWORD;
  TitleLen: Integer;
  Style: NativeUInt;
begin
  Result := True;

  GetWindowThreadProcessId(Wnd, ProcessID);
  if (ProcessID <> 0) and (ProcessID = DWORD(lParam)) then
  begin
    TitleLen := GetWindowTextLength(Wnd);
    Style := GetWindowLongPtr(Wnd, GWL_STYLE);
    // Prefer windows that look like real forms: has a non-empty title and
    // the WS_OVERLAPPEDWINDOW style typical of FMX main forms.
    if (TitleLen > 0) and ((Style and WS_OVERLAPPEDWINDOW) = WS_OVERLAPPEDWINDOW) then
    begin
      GFoundMainWindow := Wnd;
      Result := False; // stop enumeration
    end;
  end;
end;

class function TSingleInstance.FindExistingProcessId: DWORD;
var
  Snapshot: THandle;
  Entry: TProcessEntry32;
  CurrentExeName: string;
begin
  Result := 0;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    CurrentExeName := ExtractFileName(ParamStr(0));
    Entry.dwSize := SizeOf(Entry);
    if not Process32First(Snapshot, Entry) then
      Exit;

    repeat
      if (Entry.th32ProcessID <> GetCurrentProcessId) and
         SameText(Entry.szExeFile, CurrentExeName) then
        Exit(Entry.th32ProcessID);
    until not Process32Next(Snapshot, Entry);
  finally
    CloseHandle(Snapshot);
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
var
  ExistingProcessId: DWORD;
begin
  ExistingProcessId := FindExistingProcessId;
  if ExistingProcessId = 0 then
    Exit(0);

  GFoundMainWindow := 0;
  EnumWindows(@EnumFindMainWindowProc, LPARAM(ExistingProcessId));
  Result := GFoundMainWindow;
end;

class procedure TSingleInstance.BroadcastShowMessage;
var
  TargetWnd: HWND;
begin
  // 直接恢复既有实例的顶层窗口，避免依赖托盘子类化消息链是否正常。
  TargetWnd := FindMainWindow;
  if TargetWnd <> 0 then
  begin
    ShowWindow(TargetWnd, SW_RESTORE);
    ShowWindow(TargetWnd, SW_SHOW);
    SetForegroundWindow(TargetWnd);
    PostMessage(TargetWnd, WM_SHOW_MAINFORM, 0, 0);
  end;
end;

{$ENDIF}

end.
