unit uTrayIcon;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
uses
  System.SysUtils, System.Classes,
  Winapi.Windows, Winapi.Messages, Winapi.ShellAPI,
  FMX.Forms, FMX.Platform.Win,
  UniBase.i18n;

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
    procedure CreateTrayMenu;
    procedure DestroyTrayMenu;
    procedure ShowTrayMenu;
    procedure RefreshTooltip;
  public
    constructor Create(AOwnerForm: TCommonCustomForm);
    destructor Destroy; override;
    
    procedure Show;
    procedure Hide;
    procedure UpdateTooltip(const AText: string);
    procedure ShowBalloon(const ATitle, AText: string; AInfoFlags: DWORD = NIIF_INFO);
    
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
begin
  Result := 0;
  
  if Msg = WM_TRAYICON then
  begin
    case lParam of
      WM_MOUSEMOVE:
        // 鼠标悬停时刷新 tooltip
        if Assigned(TrayIconInstance) then
          TrayIconInstance.RefreshTooltip;
      WM_LBUTTONUP:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnClick) then
          TrayIconInstance.FOnClick(TrayIconInstance);
      WM_LBUTTONDBLCLK:
        if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOnDblClick) then
          TrayIconInstance.FOnDblClick(TrayIconInstance);
      WM_RBUTTONUP:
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
    end;
    Exit;
  end;
  
  if Assigned(TrayIconInstance) and Assigned(TrayIconInstance.FOldWndProc) then
    Result := CallWindowProc(TrayIconInstance.FOldWndProc, Wnd, Msg, wParam, lParam)
  else
    Result := DefWindowProc(Wnd, Msg, wParam, lParam);
end;

constructor TTrayIcon.Create(AOwnerForm: TCommonCustomForm);
var
  FormHandle: HWND;
begin
  inherited Create;
  FVisible := False;
  FTooltip := T('App.Name');
  TrayIconInstance := Self;
  
  // Get FMX form's Windows handle
  FormHandle := FormToHWND(AOwnerForm);
  FHandle := FormHandle;
  
  // Subclass window to handle tray messages
  FOldWndProc := Pointer(GetWindowLongPtr(FHandle, GWLP_WNDPROC));
  SetLastError(0);
  if (SetWindowLongPtr(FHandle, GWLP_WNDPROC, NativeInt(@TrayWndProc)) = 0) and 
     (GetLastError <> 0) then
  begin
    FOldWndProc := nil;  // 子类化失败，不恢复
  end;
  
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
  StrPLCopy(FNotifyData.szTip, FTooltip, Length(FNotifyData.szTip) - 1);
  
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

procedure TTrayIcon.CreateTrayMenu;
begin
  FPopupMenu := Winapi.Windows.CreatePopupMenu;
  if FPopupMenu <> 0 then
  begin
    AppendMenu(FPopupMenu, MF_STRING, IDM_SHOW, PChar(T('Tray.ShowMainWindow')));
    AppendMenu(FPopupMenu, MF_SEPARATOR, IDM_SEPARATOR, nil);
    AppendMenu(FPopupMenu, MF_STRING, IDM_START_ALL, PChar(T('Tray.StartAllTasks')));
    AppendMenu(FPopupMenu, MF_STRING, IDM_PAUSE_ALL, PChar(T('Tray.PauseAllTasks')));
    AppendMenu(FPopupMenu, MF_SEPARATOR, IDM_SEPARATOR, nil);
    AppendMenu(FPopupMenu, MF_STRING, IDM_EXIT, PChar(T('Tray.Exit')));
  end;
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
begin
  if FPopupMenu = 0 then Exit;
  
  GetCursorPos(Pt);
  SetForegroundWindow(FHandle);
  TrackPopupMenu(FPopupMenu, TPM_RIGHTALIGN or TPM_BOTTOMALIGN,
    Pt.X, Pt.Y, 0, FHandle, nil);
  PostMessage(FHandle, WM_NULL, 0, 0);
end;

procedure TTrayIcon.Show;
begin
  if not FVisible then
  begin
    Shell_NotifyIcon(NIM_ADD, @FNotifyData);
    FVisible := True;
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
    Shell_NotifyIcon(NIM_MODIFY, @FNotifyData);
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
