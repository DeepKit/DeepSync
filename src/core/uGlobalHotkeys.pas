{ ============================================================================
  uGlobalHotkeys - Global Hotkey Manager for DeepSync
  
  Description: Provides global hotkey registration using Windows API,
               integrated with DeepBase.Hotkeys for configuration storage.
  ============================================================================ }

unit uGlobalHotkeys;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Vcl.Menus,
  FMX.Forms;

type
  /// <summary>快捷键动作类型</summary>
  THotkeyAction = (
    haShowQuickShare,      // 显示/隐藏快传窗口
    haShowMainWindow,      // 显示/隐藏主窗口
    haQuickSendClipboard,  // 快速发送剪贴板内容
    haStartScreenShare,    // 开始屏幕共享
    haToggleSync           // 切换同步状态
  );
  
  /// <summary>快捷键回调</summary>
  THotkeyCallback = procedure(Action: THotkeyAction) of object;
  
  /// <summary>快捷键信息</summary>
  THotkeyInfo = record
    ID: Integer;
    Action: THotkeyAction;
    Modifiers: UINT;
    VKey: UINT;
    ActionName: string;
    Description: string;
    Enabled: Boolean;
  end;
  
  /// <summary>全局快捷键管理器</summary>
  TGlobalHotkeyManager = class
  private
    FHotkeys: TList<THotkeyInfo>;
    FHandle: HWND;
    FNextID: Integer;
    FOnHotkey: THotkeyCallback;
    FInitialized: Boolean;
    
    class var FInstance: TGlobalHotkeyManager;
    
    function FindHotkeyByID(ID: Integer): Integer;
    function FindHotkeyByAction(Action: THotkeyAction): Integer;
    function GenerateID: Integer;
    procedure CreateMessageWindow;
    procedure DestroyMessageWindow;
    
  public
    constructor Create;
    destructor Destroy; override;
    
    class function Instance: TGlobalHotkeyManager;
    class procedure Initialize;
    class procedure Finalize;
    
    /// <summary>注册快捷键</summary>
    function RegisterHotkey(Action: THotkeyAction; Modifiers, VKey: UINT;
      const AActionName, ADescription: string): Boolean;
      
    /// <summary>通过快捷键字符串注册 (如 'Ctrl+Shift+V')</summary>
    function RegisterHotkeyByString(Action: THotkeyAction; const Shortcut: string;
      const AActionName, ADescription: string): Boolean;
      
    /// <summary>注销快捷键</summary>
    function UnregisterHotkey(Action: THotkeyAction): Boolean;
    
    /// <summary>注销所有快捷键</summary>
    procedure UnregisterAll;
    
    /// <summary>注册默认快捷键</summary>
    procedure RegisterDefaults;
    
    /// <summary>从 DeepBase 配置加载快捷键</summary>
    procedure LoadFromConfig;
    
    /// <summary>保存快捷键到 DeepBase 配置</summary>
    procedure SaveToConfig;
    
    /// <summary>获取快捷键信息</summary>
    function GetHotkeyInfo(Action: THotkeyAction): THotkeyInfo;
    
    /// <summary>获取所有快捷键</summary>
    function GetAllHotkeys: TArray<THotkeyInfo>;
    
    /// <summary>是否已注册</summary>
    function IsRegistered(Action: THotkeyAction): Boolean;
    
    /// <summary>快捷键转字符串</summary>
    class function HotkeyToString(Modifiers, VKey: UINT): string;
    
    /// <summary>字符串转快捷键</summary>
    class function StringToHotkey(const Shortcut: string; out Modifiers, VKey: UINT): Boolean;
    
    /// <summary>动作名称转动作类型</summary>
    class function ActionNameToAction(const ActionName: string): THotkeyAction;
    
    /// <summary>动作类型转动作名称</summary>
    class function ActionToActionName(Action: THotkeyAction): string;
    
    property OnHotkey: THotkeyCallback read FOnHotkey write FOnHotkey;
    property Initialized: Boolean read FInitialized;
  end;
  
/// <summary>获取全局热键管理器实例</summary>
function GlobalHotkeys: TGlobalHotkeyManager;

implementation

uses
  DeepBase.Manager, DeepBase.Types, DeepBase.i18n;

var
  _HotkeyManager: TGlobalHotkeyManager = nil;
  _WndClass: TWndClass;
  _ClassRegistered: Boolean = False;

const
  WND_CLASS_NAME = 'DeepSyncHotkeyWnd';
  
  // 默认快捷键配置
  DEFAULT_HOTKEYS: array[0..4] of record
    Action: THotkeyAction;
    ActionName: string;
    Shortcut: string;
    Description: string;
  end = (
    (Action: haShowQuickShare; ActionName: 'QuickShare.Show'; Shortcut: 'Ctrl+Shift+V'; Description: 'Show QuickShare Window'),
    (Action: haShowMainWindow; ActionName: 'MainWindow.Show'; Shortcut: 'Ctrl+Shift+O'; Description: 'Show Main Window'),
    (Action: haQuickSendClipboard; ActionName: 'QuickShare.SendClipboard'; Shortcut: ''; Description: 'Send Clipboard Content'),
    (Action: haStartScreenShare; ActionName: 'ScreenShare.Start'; Shortcut: ''; Description: 'Start Screen Share'),
    (Action: haToggleSync; ActionName: 'Sync.Toggle'; Shortcut: ''; Description: 'Toggle Sync Status')
  );

function GlobalHotkeys: TGlobalHotkeyManager;
begin
  Result := TGlobalHotkeyManager.Instance;
end;

function HotkeyWndProc(hWnd: HWND; Msg: UINT; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  ID, Idx: Integer;
begin
  if Msg = WM_HOTKEY then
  begin
    if Assigned(_HotkeyManager) then
    begin
      ID := wParam;
      Idx := _HotkeyManager.FindHotkeyByID(ID);
      if (Idx >= 0) and Assigned(_HotkeyManager.OnHotkey) then
        _HotkeyManager.OnHotkey(_HotkeyManager.FHotkeys[Idx].Action);
    end;
    Result := 0;
  end
  else
    Result := DefWindowProc(hWnd, Msg, wParam, lParam);
end;

{ TGlobalHotkeyManager }

constructor TGlobalHotkeyManager.Create;
begin
  inherited Create;
  FHotkeys := TList<THotkeyInfo>.Create;
  FHandle := 0;
  FNextID := 1;
  FOnHotkey := nil;
  FInitialized := False;
end;

destructor TGlobalHotkeyManager.Destroy;
begin
  UnregisterAll;
  DestroyMessageWindow;
  FHotkeys.Free;
  inherited;
end;

class function TGlobalHotkeyManager.Instance: TGlobalHotkeyManager;
begin
  Result := FInstance;
end;

class procedure TGlobalHotkeyManager.Initialize;
begin
  if FInstance = nil then
  begin
    FInstance := TGlobalHotkeyManager.Create;
    FInstance.CreateMessageWindow;
    _HotkeyManager := FInstance;
  end;
end;

class procedure TGlobalHotkeyManager.Finalize;
begin
  FreeAndNil(FInstance);
  _HotkeyManager := nil;
end;

procedure TGlobalHotkeyManager.CreateMessageWindow;
begin
  if FHandle <> 0 then Exit;
  
  if not _ClassRegistered then
  begin
    ZeroMemory(@_WndClass, SizeOf(_WndClass));
    _WndClass.lpfnWndProc := @HotkeyWndProc;
    _WndClass.hInstance := HInstance;
    _WndClass.lpszClassName := WND_CLASS_NAME;
    
    if Winapi.Windows.RegisterClass(_WndClass) <> 0 then
      _ClassRegistered := True;
  end;
  
  if _ClassRegistered then
  begin
    FHandle := CreateWindowEx(0, WND_CLASS_NAME, '', 0, 0, 0, 0, 0, HWND_MESSAGE, 0, HInstance, nil);
    FInitialized := (FHandle <> 0);
  end;
end;

procedure TGlobalHotkeyManager.DestroyMessageWindow;
begin
  if FHandle <> 0 then
  begin
    DestroyWindow(FHandle);
    FHandle := 0;
  end;
end;

function TGlobalHotkeyManager.FindHotkeyByID(ID: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FHotkeys.Count - 1 do
  begin
    if FHotkeys[I].ID = ID then
    begin
      Result := I;
      Break;
    end;
  end;
end;

function TGlobalHotkeyManager.FindHotkeyByAction(Action: THotkeyAction): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FHotkeys.Count - 1 do
  begin
    if FHotkeys[I].Action = Action then
    begin
      Result := I;
      Break;
    end;
  end;
end;

function TGlobalHotkeyManager.GenerateID: Integer;
begin
  Result := FNextID;
  Inc(FNextID);
end;

function TGlobalHotkeyManager.RegisterHotkey(Action: THotkeyAction; Modifiers, VKey: UINT;
  const AActionName, ADescription: string): Boolean;
var
  Info: THotkeyInfo;
begin
  Result := False;
  
  if (FHandle = 0) or (VKey = 0) then Exit;
  
  // 先注销已存在的
  UnregisterHotkey(Action);
  
  Info.ID := GenerateID;
  Info.Action := Action;
  Info.Modifiers := Modifiers;
  Info.VKey := VKey;
  Info.ActionName := AActionName;
  Info.Description := ADescription;
  Info.Enabled := False;
  
  // 注册到 Windows
  if Winapi.Windows.RegisterHotKey(FHandle, Info.ID, Modifiers, VKey) then
  begin
    Info.Enabled := True;
    FHotkeys.Add(Info);
    Result := True;
  end;
end;

function TGlobalHotkeyManager.RegisterHotkeyByString(Action: THotkeyAction;
  const Shortcut: string; const AActionName, ADescription: string): Boolean;
var
  Modifiers, VKey: UINT;
begin
  Result := False;
  if Shortcut = '' then Exit;
  
  if StringToHotkey(Shortcut, Modifiers, VKey) then
    Result := RegisterHotkey(Action, Modifiers, VKey, AActionName, ADescription);
end;

function TGlobalHotkeyManager.UnregisterHotkey(Action: THotkeyAction): Boolean;
var
  Idx: Integer;
  Info: THotkeyInfo;
begin
  Result := False;
  
  Idx := FindHotkeyByAction(Action);
  if Idx >= 0 then
  begin
    Info := FHotkeys[Idx];
    if Info.Enabled and (FHandle <> 0) then
      Winapi.Windows.UnregisterHotKey(FHandle, Info.ID);
    FHotkeys.Delete(Idx);
    Result := True;
  end;
end;

procedure TGlobalHotkeyManager.UnregisterAll;
var
  I: Integer;
begin
  for I := 0 to FHotkeys.Count - 1 do
  begin
    if FHotkeys[I].Enabled and (FHandle <> 0) then
      Winapi.Windows.UnregisterHotKey(FHandle, FHotkeys[I].ID);
  end;
  FHotkeys.Clear;
end;

procedure TGlobalHotkeyManager.RegisterDefaults;
var
  I: Integer;
begin
  for I := Low(DEFAULT_HOTKEYS) to High(DEFAULT_HOTKEYS) do
  begin
    if DEFAULT_HOTKEYS[I].Shortcut <> '' then
      RegisterHotkeyByString(DEFAULT_HOTKEYS[I].Action,
        DEFAULT_HOTKEYS[I].Shortcut,
        DEFAULT_HOTKEYS[I].ActionName,
        DEFAULT_HOTKEYS[I].Description);
  end;
end;

procedure TGlobalHotkeyManager.LoadFromConfig;
var
  I: Integer;
  Shortcut: string;
  UB: TDeepBaseManager;
begin
  try
    UB := DeepBase.Manager.DeepBase;
    if (UB = nil) or (UB.Hotkeys = nil) then
    begin
      RegisterDefaults;
      Exit;
    end;
    
    // 注册默认配置到 DeepBase (只在不存在时插入)
    var Defaults: TArray<THotkeyDefault>;
    SetLength(Defaults, Length(DEFAULT_HOTKEYS));
    for I := Low(DEFAULT_HOTKEYS) to High(DEFAULT_HOTKEYS) do
    begin
      Defaults[I].ActionName := DEFAULT_HOTKEYS[I].ActionName;
      Defaults[I].Shortcut := DEFAULT_HOTKEYS[I].Shortcut;
      Defaults[I].Description := DEFAULT_HOTKEYS[I].Description;
      Defaults[I].Category := 'DeepSync';
    end;
    UB.Hotkeys.RegisterDefaultHotkeys(Defaults);
    
    // 从配置加载并注册
    for I := Low(DEFAULT_HOTKEYS) to High(DEFAULT_HOTKEYS) do
    begin
      Shortcut := ShortCutToText(UB.Hotkeys.GetHotkey(DEFAULT_HOTKEYS[I].ActionName));
      if Shortcut <> '' then
        RegisterHotkeyByString(DEFAULT_HOTKEYS[I].Action, Shortcut,
          DEFAULT_HOTKEYS[I].ActionName, DEFAULT_HOTKEYS[I].Description);
    end;
  except
    // 配置加载失败，使用默认值
    RegisterDefaults;
  end;
end;

procedure TGlobalHotkeyManager.SaveToConfig;
var
  I: Integer;
  UB: TDeepBaseManager;
  Shortcut: TShortCut;
begin
  try
    UB := DeepBase.Manager.DeepBase;
    if (UB = nil) or (UB.Hotkeys = nil) then Exit;
    
    for I := 0 to FHotkeys.Count - 1 do
    begin
      // 将 Modifiers + VKey 转换为 TShortCut
      Shortcut := TextToShortCut(HotkeyToString(FHotkeys[I].Modifiers, FHotkeys[I].VKey));
      UB.Hotkeys.SetHotkey(FHotkeys[I].ActionName, Shortcut);
    end;
  except
    // 忽略保存错误
  end;
end;

function TGlobalHotkeyManager.GetHotkeyInfo(Action: THotkeyAction): THotkeyInfo;
var
  Idx: Integer;
begin
  Result := Default(THotkeyInfo);
  Result.Action := Action;
  
  Idx := FindHotkeyByAction(Action);
  if Idx >= 0 then
    Result := FHotkeys[Idx];
end;

function TGlobalHotkeyManager.GetAllHotkeys: TArray<THotkeyInfo>;
begin
  Result := FHotkeys.ToArray;
end;

function TGlobalHotkeyManager.IsRegistered(Action: THotkeyAction): Boolean;
var
  Idx: Integer;
begin
  Idx := FindHotkeyByAction(Action);
  Result := (Idx >= 0) and FHotkeys[Idx].Enabled;
end;

class function TGlobalHotkeyManager.HotkeyToString(Modifiers, VKey: UINT): string;
begin
  Result := '';
  
  if (Modifiers and MOD_CONTROL) <> 0 then
    Result := Result + 'Ctrl+';
  if (Modifiers and MOD_ALT) <> 0 then
    Result := Result + 'Alt+';
  if (Modifiers and MOD_SHIFT) <> 0 then
    Result := Result + 'Shift+';
  if (Modifiers and MOD_WIN) <> 0 then
    Result := Result + 'Win+';
    
  case VKey of
    VK_F1..VK_F24:
      Result := Result + 'F' + IntToStr(VKey - VK_F1 + 1);
    VK_NUMPAD0..VK_NUMPAD9:
      Result := Result + 'Num' + IntToStr(VKey - VK_NUMPAD0);
    VK_SPACE: Result := Result + 'Space';
    VK_TAB: Result := Result + 'Tab';
    VK_RETURN: Result := Result + 'Enter';
    VK_ESCAPE: Result := Result + 'Esc';
    VK_BACK: Result := Result + 'Backspace';
    VK_DELETE: Result := Result + 'Del';
    VK_INSERT: Result := Result + 'Ins';
    VK_HOME: Result := Result + 'Home';
    VK_END: Result := Result + 'End';
    VK_PRIOR: Result := Result + 'PgUp';
    VK_NEXT: Result := Result + 'PgDn';
    VK_LEFT: Result := Result + 'Left';
    VK_RIGHT: Result := Result + 'Right';
    VK_UP: Result := Result + 'Up';
    VK_DOWN: Result := Result + 'Down';
    Ord('0')..Ord('9'), Ord('A')..Ord('Z'):
      Result := Result + Chr(VKey);
  else
    Result := Result + Chr(VKey);
  end;
end;

class function TGlobalHotkeyManager.StringToHotkey(const Shortcut: string;
  out Modifiers, VKey: UINT): Boolean;
var
  S, Part: string;
  P: Integer;
begin
  Result := False;
  Modifiers := 0;
  VKey := 0;
  
  S := UpperCase(Trim(Shortcut));
  if S = '' then Exit;
  
  // 解析修饰键
  while True do
  begin
    if S.StartsWith('CTRL+') then
    begin
      Modifiers := Modifiers or MOD_CONTROL;
      Delete(S, 1, 5);
    end
    else if S.StartsWith('ALT+') then
    begin
      Modifiers := Modifiers or MOD_ALT;
      Delete(S, 1, 4);
    end
    else if S.StartsWith('SHIFT+') then
    begin
      Modifiers := Modifiers or MOD_SHIFT;
      Delete(S, 1, 6);
    end
    else if S.StartsWith('WIN+') then
    begin
      Modifiers := Modifiers or MOD_WIN;
      Delete(S, 1, 4);
    end
    else
      Break;
  end;
  
  // 解析按键
  S := Trim(S);
  if S = '' then Exit;
  
  if Length(S) = 1 then
  begin
    // 单字符
    VKey := Ord(S[1]);
    Result := True;
  end
  else if S.StartsWith('F') and (Length(S) <= 3) then
  begin
    // F1-F24
    P := StrToIntDef(Copy(S, 2, Length(S) - 1), 0);
    if (P >= 1) and (P <= 24) then
    begin
      VKey := VK_F1 + P - 1;
      Result := True;
    end;
  end
  else if S = 'SPACE' then
  begin
    VKey := VK_SPACE;
    Result := True;
  end
  else if S = 'TAB' then
  begin
    VKey := VK_TAB;
    Result := True;
  end
  else if (S = 'ENTER') or (S = 'RETURN') then
  begin
    VKey := VK_RETURN;
    Result := True;
  end
  else if (S = 'ESC') or (S = 'ESCAPE') then
  begin
    VKey := VK_ESCAPE;
    Result := True;
  end
  else if (S = 'BACKSPACE') or (S = 'BACK') then
  begin
    VKey := VK_BACK;
    Result := True;
  end
  else if (S = 'DEL') or (S = 'DELETE') then
  begin
    VKey := VK_DELETE;
    Result := True;
  end
  else if (S = 'INS') or (S = 'INSERT') then
  begin
    VKey := VK_INSERT;
    Result := True;
  end
  else if S = 'HOME' then
  begin
    VKey := VK_HOME;
    Result := True;
  end
  else if S = 'END' then
  begin
    VKey := VK_END;
    Result := True;
  end
  else if (S = 'PGUP') or (S = 'PAGEUP') then
  begin
    VKey := VK_PRIOR;
    Result := True;
  end
  else if (S = 'PGDN') or (S = 'PAGEDOWN') then
  begin
    VKey := VK_NEXT;
    Result := True;
  end
  else if S = 'LEFT' then
  begin
    VKey := VK_LEFT;
    Result := True;
  end
  else if S = 'RIGHT' then
  begin
    VKey := VK_RIGHT;
    Result := True;
  end
  else if S = 'UP' then
  begin
    VKey := VK_UP;
    Result := True;
  end
  else if S = 'DOWN' then
  begin
    VKey := VK_DOWN;
    Result := True;
  end;
end;

class function TGlobalHotkeyManager.ActionNameToAction(const ActionName: string): THotkeyAction;
var
  I: Integer;
begin
  Result := haShowQuickShare;
  for I := Low(DEFAULT_HOTKEYS) to High(DEFAULT_HOTKEYS) do
  begin
    if SameText(DEFAULT_HOTKEYS[I].ActionName, ActionName) then
    begin
      Result := DEFAULT_HOTKEYS[I].Action;
      Break;
    end;
  end;
end;

class function TGlobalHotkeyManager.ActionToActionName(Action: THotkeyAction): string;
var
  I: Integer;
begin
  Result := '';
  for I := Low(DEFAULT_HOTKEYS) to High(DEFAULT_HOTKEYS) do
  begin
    if DEFAULT_HOTKEYS[I].Action = Action then
    begin
      Result := DEFAULT_HOTKEYS[I].ActionName;
      Break;
    end;
  end;
end;

initialization

finalization
  TGlobalHotkeyManager.Finalize;
  
end.
