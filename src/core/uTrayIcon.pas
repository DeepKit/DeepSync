unit uTrayIcon;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, System.Classes, System.IOUtils,
  Winapi.Windows, Winapi.Messages, Winapi.ShellAPI,
  FMX.Forms, FMX.Platform.Win,
  DeepBase.i18n;

const
  WM_TRAYICON = WM_USER + 100;
  WM_SHOW_MAINFORM = WM_USER + 200;  // 单实例激活消息
  
  // Menu item IDs
  IDM_SHOW = 1001;
  IDM_START_ALL = 1002;
  IDM_PAUSE_ALL = 1003;
  IDM_SEPARATOR = 1004;
  IDM_EXIT = 1005;

type
  TQueryTooltipEvent = procedure(Sender: TObject; var ATooltip: string) of object;
  
  TTrayIcon = class
  private
    FOwnerForm: TCommonCustomForm;
    FHandle: HWND;
    FNotifyData: TNotifyIconData;
    FIcon: HICON;
    FPopupMenu: HMENU;
    FVisible: Boolean;
    FTooltip: string;
    FOldWndProc: Pointer;
    FOnClick: TNotifyEvent;
    FOnDblClick: TNotifyEvent;
    FOnShowClick: TNotifyEvent;
    FOnExitClick: TNotifyEvent;
    FOnStartAllClick: TNotifyEvent;
    FOnPauseAllClick: TNotifyEvent;
    FOnQueryTooltip: TQueryTooltipEvent;
    function ResolveCallbackHandle: HWND;
    procedure CreateTrayMenu;
    procedure DestroyTrayMenu;
    procedure ShowTrayMenu;
    procedure EnsureBoundHandle;
    procedure RefreshTooltip;
  public
    constructor Create(AOwnerForm: TCommonCustomForm);
    destructor Destroy; override;
    
    procedure Show;
    procedure Hide;
    procedure UpdateTooltip(const AText: string);
    procedure ShowBalloon(const ATitle, AText: string; AInfoFlags: DWORD = NIIF_INFO);
    procedure RefreshTrayMenu;
    
    property Visible: Boolean read FVisible;
    property OnClick: TNotifyEvent read FOnClick write FOnClick;
    property OnDblClick: TNotifyEvent read FOnDblClick write FOnDblClick;
    property OnShowClick: TNotifyEvent read FOnShowClick write FOnShowClick;
    property OnExitClick: TNotifyEvent read FOnExitClick write FOnExitClick;
    property OnStartAllClick: TNotifyEvent read FOnStartAllClick write FOnStartAllClick;
    property OnPauseAllClick: TNotifyEvent read FOnPauseAllClick write FOnPauseAllClick;
    property OnQueryTooltip: TQueryTooltipEvent read FOnQueryTooltip write FOnQueryTooltip;
  end;

var
  TrayIconInstance: TTrayIcon = nil;

function TrayWndProc(Wnd: HWND; Msg: UINT; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}

function TrayWndProc(Wnd: HWND; Msg: UINT; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  NotifyCode: UINT;
begin
  Result := 0;
  
  if Msg = WM_TRAYICON then
  begin
    NotifyCode := LOWORD(lParam);
    case NotifyCode of
      WM_MOUSEMOVE:
        // 鼠标悬停时刷新 tooltip
        if Assigned(TrayIconInstance) then
          TrayIconInstance.RefreshTooltip;
      NIN_SELECT, NIN_KEYSELECT, WM_LBUTTONUP:
        if Assigned(TrayIconInstance) then
          TrayIconInstance.ShowTrayMenu;
      WM_LBUTTONDBLCLK:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnDblClick) then
          TrayIconInstance.FOnDblClick(TrayIconInstance);
      WM_RBUTTONUP, WM_CONTEXTMENU:
        if Assigned(TrayIconInstance) then
          TrayIconInstance.ShowTrayMenu;
    end;
    Exit;
  end
  else if Msg = WM_SHOW_MAINFORM then
  begin
    // 收到单实例激活消息，显示窗口
    if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnShowClick) then
      TrayIconInstance.FOnShowClick(TrayIconInstance);
    Result := 0;
    Exit;
  end
  else if Msg = WM_COMMAND then
  begin
    case LOWORD(wParam) of
      IDM_SHOW:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnShowClick) then
          TrayIconInstance.FOnShowClick(TrayIconInstance);
      IDM_START_ALL:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnStartAllClick) then
          TrayIconInstance.FOnStartAllClick(TrayIconInstance);
      IDM_PAUSE_ALL:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnPauseAllClick) then
          TrayIconInstance.FOnPauseAllClick(TrayIconInstance);
      IDM_EXIT:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnExitClick) then
          TrayIconInstance.FOnExitClick(TrayIconInstance);
    else
      // Only tray-menu commands should be consumed here. Let the original
      // FMX window proc handle all other WM_COMMAND messages.
      if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOldWndProc) then
        Exit(CallWindowProc(TrayIconInstance.FOldWndProc, Wnd, Msg, wParam, lParam));
    end;
    Exit;
  end;
  
  if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOldWndProc) then
    Result := CallWindowProc(TrayIconInstance.FOldWndProc, Wnd, Msg, wParam, lParam)
  else
    Result := DefWindowProc(Wnd, Msg, wParam, lParam);
end;

constructor TTrayIcon.Create(AOwnerForm: TCommonCustomForm);
begin
  inherited Create;
  FOwnerForm := AOwnerForm;
  FHandle := 0;
  FVisible := False;
  FTooltip := T('App.Name');
  TrayIconInstance := Self;
  FOldWndProc := nil;

  // Load icon from exe
  FIcon := LoadIcon(HInstance, 'MAINICON');
  if FIcon = 0 then
    FIcon := LoadIcon(0, IDI_APPLICATION);
  
  // Initialize notify data
  FillChar(FNotifyData, SizeOf(FNotifyData), 0);
  FNotifyData.cbSize := SizeOf(TNotifyIconData);
  FNotifyData.Wnd := FHandle;
  FNotifyData.uID := 1;
  FNotifyData.uFlags := NIF_ICON or NIF_MESSAGE or NIF_TIP;
  FNotifyData.uCallbackMessage := WM_TRAYICON;
  FNotifyData.hIcon := FIcon;
  FNotifyData.uVersion := NOTIFYICON_VERSION_4;
  StrPLCopy(FNotifyData.szTip, FTooltip, Length(FNotifyData.szTip) - 1);

  EnsureBoundHandle;
  CreateTrayMenu;
end;

destructor TTrayIcon.Destroy;
begin
  Hide;
  DestroyTrayMenu;
  
  // Restore original window procedure
  if (FHandle <> 0) and Assigned(FOldWndProc) then
    SetWindowLongPtr(FHandle, GWLP_WNDPROC, NativeInt(FOldWndProc));
  
  TrayIconInstance := nil;
  inherited;
end;

procedure TTrayIcon.RefreshTrayMenu;
begin
  // Rebuild the menu so all string captions reflect the current i18n language.
  DestroyTrayMenu;
  CreateTrayMenu;
end;

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

// Read the cached language code written by MainForm.ApplyLocalizedText.
// This is a tiny INI file at <ExeDir>\lang.ini that is updated whenever
// the UI language changes. The tray menu reads it instead of relying on
// the DeepBase i18n callback (which may not be initialized yet when the
// tray icon is first shown).
function ReadTrayLanguageCode: string;
var
  Path: string;
  Lines: TStringList;
begin
  Result := '';
  try
    Path := TPath.Combine(ExtractFilePath(ParamStr(0)), 'lang.ini');
    if TFile.Exists(Path) then
    begin
      Lines := TStringList.Create;
      try
        Lines.LoadFromFile(Path, TEncoding.UTF8);
        Result := Trim(Lines.Values['Lang']);
      finally
        Lines.Free;
      end;
    end;
  except
    Result := '';
  end;
end;

// Fallback translations for tray menu when DeepBase T() is not yet available.
function TrayMenuText(const AKey, AFallbackEn: string): string;
var
  Lang: string;
  TResult: string;
begin
  // First, prefer lang.ini which is always up-to-date when ApplyLocalizedText ran.
  Lang := ReadTrayLanguageCode;
  if SameText(Lang, 'zh-CN') then
  begin
    if SameText(AKey, 'Tray.ShowMainWindow') then Exit('显示主窗口');
    if SameText(AKey, 'Tray.StartAllTasks')  then Exit('启动所有任务');
    if SameText(AKey, 'Tray.PauseAllTasks')  then Exit('暂停所有任务');
    if SameText(AKey, 'Tray.Exit')           then Exit('退出');
  end;

  // Then try DeepBase T() — if it returns a real translation, use it.
  TResult := T(AKey);
  if (TResult <> '') and not SameText(TResult, AKey) then
    Exit(TResult);

  // Otherwise fallback to English.
  Result := AFallbackEn;
end;

procedure TTrayIcon.CreateTrayMenu;
var
  ShowText: string;
  StartText: string;
  PauseText: string;
  ExitText: string;
begin
  FPopupMenu := Winapi.Windows.CreatePopupMenu;
  if FPopupMenu <> 0 then
  begin
    ShowText  := TrayMenuText('Tray.ShowMainWindow', 'Show Main Window');
    StartText := TrayMenuText('Tray.StartAllTasks', 'Start All Tasks');
    PauseText := TrayMenuText('Tray.PauseAllTasks', 'Pause All Tasks');
    ExitText  := TrayMenuText('Tray.Exit', 'Exit');
    AppendMenu(FPopupMenu, MF_STRING, IDM_SHOW, PChar(ShowText));
    AppendMenu(FPopupMenu, MF_SEPARATOR, IDM_SEPARATOR, nil);
    AppendMenu(FPopupMenu, MF_STRING, IDM_START_ALL, PChar(StartText));
    AppendMenu(FPopupMenu, MF_STRING, IDM_PAUSE_ALL, PChar(PauseText));
    AppendMenu(FPopupMenu, MF_SEPARATOR, IDM_SEPARATOR, nil);
    AppendMenu(FPopupMenu, MF_STRING, IDM_EXIT, PChar(ExitText));
  end;
end;

function TTrayIcon.ResolveCallbackHandle: HWND;
begin
  Result := ApplicationHWND;
  if (Result = 0) and Assigned(FOwnerForm) then
    Result := FormToHWND(FOwnerForm);
end;

procedure TTrayIcon.EnsureBoundHandle;
var
  HostHandle: HWND;
begin
  HostHandle := ResolveCallbackHandle;
  if HostHandle = 0 then
    Exit;

  if (FHandle = HostHandle) and Assigned(FOldWndProc) then
  begin
    FNotifyData.Wnd := FHandle;
    Exit;
  end;

  if (FHandle <> 0) and Assigned(FOldWndProc) and (FHandle <> HostHandle) then
    SetWindowLongPtr(FHandle, GWLP_WNDPROC, NativeInt(FOldWndProc));

  FHandle := HostHandle;
  FNotifyData.Wnd := FHandle;

  FOldWndProc := Pointer(GetWindowLongPtr(FHandle, GWLP_WNDPROC));
  SetLastError(0);
  if (SetWindowLongPtr(FHandle, GWLP_WNDPROC, NativeInt(@TrayWndProc)) = 0) and
     (GetLastError <> 0) then
    FOldWndProc := nil;
end;

procedure TTrayIcon.DestroyTrayMenu;
begin
  if FPopupMenu <> 0 then
  begin
    DestroyMenu(FPopupMenu);
    FPopupMenu := 0;
  end;
end;

procedure TTrayIcon.ShowTrayMenu;
var
  Pt: TPoint;
  Cmd: Integer;
begin
  DestroyTrayMenu;
  CreateTrayMenu;
  if FPopupMenu = 0 then Exit;

  GetCursorPos(Pt);
  SetForegroundWindow(FHandle);
  // TPM_RETURNCMD makes TrackPopupMenu return the command ID directly
  // instead of posting WM_COMMAND.  We dispatch it ourselves because
  // FMX's window proc can swallow the automatic WM_COMMAND.
  Cmd := Integer(TrackPopupMenu(FPopupMenu,
    TPM_RIGHTALIGN or TPM_BOTTOMALIGN or TPM_NONOTIFY or TPM_RETURNCMD,
    Pt.X, Pt.Y, 0, FHandle, nil));
  PostMessage(FHandle, WM_NULL, 0, 0);

  if Cmd <> 0 then
    SendMessage(FHandle, WM_COMMAND, MakeWParam(Cmd, 0), 0);
end;

procedure TTrayIcon.Show;
var
  NotifyResult: BOOL;
begin
  EnsureBoundHandle;
  if FHandle = 0 then
    Exit;

  if FVisible then
  begin
    NotifyResult := Shell_NotifyIcon(NIM_MODIFY, @FNotifyData);
    if NotifyResult then
      Exit;
    FVisible := False;
  end;

  NotifyResult := Shell_NotifyIcon(NIM_ADD, @FNotifyData);
  FVisible := NotifyResult;
  if FVisible then
  begin
    Shell_NotifyIcon(NIM_SETVERSION, @FNotifyData);
    RefreshTooltip;
  end;
end;

procedure TTrayIcon.Hide;
begin
  if FVisible then
  begin
    Shell_NotifyIcon(NIM_DELETE, @FNotifyData);
    FVisible := False;
  end;
end;

procedure TTrayIcon.UpdateTooltip(const AText: string);
begin
  if FTooltip = AText then Exit;  // 无变化时不更新
  FTooltip := AText;
  StrPLCopy(FNotifyData.szTip, FTooltip, Length(FNotifyData.szTip) - 1);
  if FVisible then
    if not Shell_NotifyIcon(NIM_MODIFY, @FNotifyData) then
    begin
      FVisible := False;
      Show;
    end;
end;

procedure TTrayIcon.RefreshTooltip;
var
  NewTooltip: string;
begin
  if not Assigned(FOnQueryTooltip) then Exit;
  
  NewTooltip := FTooltip;
  FOnQueryTooltip(Self, NewTooltip);
  UpdateTooltip(NewTooltip);
end;

procedure TTrayIcon.ShowBalloon(const ATitle, AText: string; AInfoFlags: DWORD);
var
  NotifyData: TNotifyIconData;
begin
  Show;
  if not FVisible then Exit;
  
  FillChar(NotifyData, SizeOf(NotifyData), 0);
  NotifyData.cbSize := SizeOf(TNotifyIconData);
  NotifyData.Wnd := FHandle;
  NotifyData.uID := 1;
  NotifyData.uFlags := NIF_INFO;
  NotifyData.dwInfoFlags := AInfoFlags;
  StrPLCopy(NotifyData.szInfoTitle, ATitle, Length(NotifyData.szInfoTitle) - 1);
  StrPLCopy(NotifyData.szInfo, AText, Length(NotifyData.szInfo) - 1);
  NotifyData.uTimeout := 3000;
  
  Shell_NotifyIcon(NIM_MODIFY, @NotifyData);
end;

{$ENDIF}

end.
