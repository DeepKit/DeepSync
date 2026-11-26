unit uSingleInstance;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.Messages, Winapi.TlHelp32, System.SysUtils;

const
  MUTEX_NAME = 'DeepSync_SingleInstance_Mutex';
  WM_SHOW_MAINFORM = WM_USER + 200;  // 与 uTrayIcon 中定义一致

type
  TSingleInstance = class
  private
    class var FMutexHandle: THandle;
    class function FindMainWindow: HWND;
    class function FindExistingProcessId: DWORD; static;
    class function QueryImagePath(AHandle: THandle; var ABuf: array of Char;
      var ASize: DWORD): Boolean; static;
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

// Winapi.Windows 在 Studio 37.0 里只声明到 QueryFullProcessImageNameA/W 的
// 部分重载组合，直接调用会 E2003，这里显式绑定 kernel32 导出。
function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD;
  lpExeName: PWideChar; var lpdwSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'QueryFullProcessImageNameW';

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

class function TSingleInstance.QueryImagePath(AHandle: THandle;
  var ABuf: array of Char; var ASize: DWORD): Boolean;
begin
  Result := QueryFullProcessImageNameW(AHandle, 0, @ABuf[0], ASize);
end;

/// <summary>
/// 按最终可执行文件路径而不是 Process32 的 szExeFile 来判定"同一程序"。
/// szExeFile 只有 15 个字符：'DeepSyncTests.exe'(16) 会被截成 'DeepSyncTests.e'，
/// 'DeepSync.ScreenAgent.exe'(23) 被截成 'DeepSync.Screen'。
/// 一旦用前缀/截断名做比较，DeepSyncTests.exe（测试宿主）就会被当成
/// 已经在跑的 DeepSync.exe，新实例直接走 BroadcastShowMessage 分支退出——
/// 用户看到的是"双击没反应"，取证时看到的是启动路径根本没跑。
/// 这里改用 QueryFullProcessImageNameW 的全路径做严格比较。
/// </summary>
class function TSingleInstance.FindExistingProcessId: DWORD;
const
  PROCESS_QUERY_LIMITED_INFORMATION = $1000;
var
  Snapshot: THandle;
  Entry: TProcessEntry32;
  CurrentPath: string;
  ProcPath: string;
  Buf: array[0..MAX_PATH - 1] of Char;
  Size: DWORD;
  H: THandle;
begin
  Result := 0;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    CurrentPath := ExpandFileName(ParamStr(0));
    Entry.dwSize := SizeOf(Entry);
    if not Process32First(Snapshot, Entry) then
      Exit;

    repeat
      if (Entry.th32ProcessID <> GetCurrentProcessId) and
         SameText(ExtractFileName(string(Entry.szExeFile)), ExtractFileName(CurrentPath)) then
      begin
        H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, Entry.th32ProcessID);
        if H <> 0 then
        begin
          try
            Size := MAX_PATH;
            if TSingleInstance.QueryImagePath(H, Buf, Size) then
            begin
              SetString(ProcPath, Buf, Size);
              if SameText(ExpandFileName(ProcPath), CurrentPath) then
                Exit(Entry.th32ProcessID);
            end;
          finally
            CloseHandle(H);
          end;
        end;
      end;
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
