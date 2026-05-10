unit uAppTheme;

{*******************************************************************************
  DeepSync - Application Theme Module
  
  支持深色/浅色主题切换，可跟随系统主题。
  使用 DeepBase.Config 持久化主题设置。
*******************************************************************************}

interface

uses
  System.SysUtils, System.UITypes, FMX.Graphics;

type
  // 主题模式
  TThemeMode = (tmLight, tmDark, tmSystem);
  
  // 主题变更事件
  TThemeChangedEvent = procedure(Sender: TObject; IsDark: Boolean) of object;

  TAppTheme = class
  private
    class var FMode: TThemeMode;
    class var FIsDark: Boolean;
    class var FOnThemeChanged: TThemeChangedEvent;
    class var FInitialized: Boolean;
    class procedure DetectSystemTheme;
    class procedure ApplyThemeColors;
  public
    // 主色调 (不随主题变化)
    class var Primary: TAlphaColor;
    class var PrimaryLight: TAlphaColor;
    class var PrimaryDark: TAlphaColor;
    
    // 状态颜色 (不随主题变化)
    class var StatusRunning: TAlphaColor;
    class var StatusPaused: TAlphaColor;
    class var StatusComplete: TAlphaColor;
    class var StatusIdle: TAlphaColor;
    class var StatusError: TAlphaColor;
    
    // 语义颜色 (不随主题变化)
    class var Success: TAlphaColor;
    class var Warning: TAlphaColor;
    class var Error: TAlphaColor;
    class var Info: TAlphaColor;
    
    // 背景颜色 (随主题变化)
    class var BgMain: TAlphaColor;
    class var BgSidebar: TAlphaColor;
    class var BgCard: TAlphaColor;
    class var BgLog: TAlphaColor;
    class var BgInput: TAlphaColor;
    
    // 文字颜色 (随主题变化)
    class var TextPrimary: TAlphaColor;
    class var TextSecondary: TAlphaColor;
    class var TextMuted: TAlphaColor;
    class var TextOnPrimary: TAlphaColor;
    class var TextLog: TAlphaColor;
    
    // 边框 (随主题变化)
    class var Border: TAlphaColor;
    class var BorderLight: TAlphaColor;
  public const
    // 尺寸常量 (不随主题变化)
    SidebarWidth  = 220;
    CardRadius    = 12;
    ButtonRadius  = 8;
    InputRadius   = 17;
    CardPadding   = 20;
    StatusBarHeight = 5;
    
    // 字体
    FontFamily    = 'Segoe UI';
    // Log area needs to display CJK reliably; keep it consistent with UI font.
    FontFamilyLog = 'Segoe UI';
    FontSizeTitle = 22;
    FontSizeNormal = 14;
    FontSizeSmall = 12;
    FontSizeTiny  = 11;
  public
    // 初始化主题系统
    class procedure Initialize;
    
    // 设置主题模式
    class procedure SetThemeMode(AMode: TThemeMode);
    
    // 获取当前主题模式
    class function GetThemeMode: TThemeMode;
    
    // 获取当前是否为深色主题
    class function IsDarkTheme: Boolean;
    
    // 状态颜色辅助方法
    class function GetStatusColor(AStatus: Integer): TAlphaColor;
    class function GetStatusText(AStatus: Integer): string;
    
    // 主题变更事件
    class property OnThemeChanged: TThemeChangedEvent read FOnThemeChanged write FOnThemeChanged;
    class property Mode: TThemeMode read FMode;
  end;

  // 同步状态枚举
  TSyncStatus = (ssIdle, ssRunning, ssPaused, ssComplete, ssError);
  
  // 同步类型枚举
  TSyncType = (stLocal, stRemote, stCloud);  // 局域网同步 / 远程同步(Syncthing) / 云同步

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows, System.Win.Registry,
  {$ENDIF}
  DeepBase.i18n, DeepBase.Config;

class procedure TAppTheme.Initialize;
var
  ModeStr: string;
begin
  if FInitialized then Exit;
  FInitialized := True;
  
  // 设置不随主题变化的颜色
  Primary := $FF0EA5E9;        // 天蓝色 #0ea5e9
  PrimaryLight := $FFE0F2FE;   // 浅蓝背景
  PrimaryDark := $FF0284C7;    // 深蓝
  
  StatusRunning := $FF22C55E;  // 绿色 - 运行中
  StatusPaused := $FFF59E0B;   // 橙色 - 暂停
  StatusComplete := $FF0EA5E9; // 蓝色 - 完成
  StatusIdle := $FF94A3B8;     // 灰色 - 待机
  StatusError := $FFEF4444;    // 红色 - 错误
  
  Success := $FF22C55E;
  Warning := $FFF59E0B;
  Error := $FFEF4444;
  Info := $FF0EA5E9;
  
  // 从配置加载主题模式
  ModeStr := GetConfig('Theme.Mode', 'System');
  if SameText(ModeStr, 'Dark') then
    FMode := tmDark
  else if SameText(ModeStr, 'Light') then
    FMode := tmLight
  else
    FMode := tmSystem;
  
  // 应用主题
  if FMode = tmSystem then
    DetectSystemTheme
  else
    FIsDark := (FMode = tmDark);
  
  ApplyThemeColors;
end;

class procedure TAppTheme.DetectSystemTheme;
{$IFDEF MSWINDOWS}
var
  Reg: TRegistry;
begin
  FIsDark := False; // 默认浅色
  
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') then
    begin
      try
        // AppsUseLightTheme: 0 = 深色, 1 = 浅色
        if Reg.ValueExists('AppsUseLightTheme') then
          FIsDark := (Reg.ReadInteger('AppsUseLightTheme') = 0);
      except
        FIsDark := False;
      end;
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;
end;
{$ELSE}
begin
  FIsDark := False; // 非 Windows 平台默认浅色
end;
{$ENDIF}

class procedure TAppTheme.ApplyThemeColors;
begin
  if FIsDark then
  begin
    // 深色主题
    BgMain := $FF1E293B;        // slate-800
    BgSidebar := $FF0F172A;     // slate-900
    BgCard := $FF334155;        // slate-700
    BgLog := $FF020617;         // slate-950
    BgInput := $FF1E293B;       // slate-800
    
    TextPrimary := $FFF1F5F9;   // slate-100
    TextSecondary := $FF94A3B8; // slate-400
    TextMuted := $FF64748B;     // slate-500
    TextOnPrimary := $FFFFFFFF;
    TextLog := $FF4ADE80;       // green-400
    
    Border := $FF475569;        // slate-600
    BorderLight := $FF334155;   // slate-700
  end
  else
  begin
    // 浅色主题
    BgMain := $FFF8FAFC;        // slate-50
    BgSidebar := $FFFFFFFF;     // white
    BgCard := $FFFFFFFF;        // white
    BgLog := $FF0F172A;         // slate-900
    BgInput := $FFF1F5F9;       // slate-100
    
    TextPrimary := $FF0F172A;   // slate-900
    TextSecondary := $FF64748B; // slate-500
    TextMuted := $FF94A3B8;     // slate-400
    TextOnPrimary := $FFFFFFFF;
    TextLog := $FF22C55E;       // green-500
    
    Border := $FFE2E8F0;        // slate-200
    BorderLight := $FFF1F5F9;   // slate-100
  end;
end;

class procedure TAppTheme.SetThemeMode(AMode: TThemeMode);
var
  OldIsDark: Boolean;
  ModeStr: string;
begin
  if not FInitialized then
    Initialize;
    
  if FMode = AMode then Exit;
  
  OldIsDark := FIsDark;
  FMode := AMode;
  
  // 保存到配置
  case AMode of
    tmLight: ModeStr := 'Light';
    tmDark: ModeStr := 'Dark';
  else
    ModeStr := 'System';
  end;
  SetConfig('Theme.Mode', ModeStr);
  
  // 检测系统主题或直接设置
  if AMode = tmSystem then
    DetectSystemTheme
  else
    FIsDark := (AMode = tmDark);
  
  // 应用颜色
  ApplyThemeColors;
  
  // 触发事件
  if (OldIsDark <> FIsDark) and Assigned(FOnThemeChanged) then
    FOnThemeChanged(nil, FIsDark);
end;

class function TAppTheme.GetThemeMode: TThemeMode;
begin
  if not FInitialized then
    Initialize;
  Result := FMode;
end;

class function TAppTheme.IsDarkTheme: Boolean;
begin
  if not FInitialized then
    Initialize;
  Result := FIsDark;
end;

class function TAppTheme.GetStatusColor(AStatus: Integer): TAlphaColor;
begin
  if not FInitialized then
    Initialize;
    
  case TSyncStatus(AStatus) of
    ssRunning:  Result := StatusRunning;
    ssPaused:   Result := StatusPaused;
    ssComplete: Result := StatusComplete;
    ssError:    Result := StatusError;
  else
    Result := StatusIdle;
  end;
end;

class function TAppTheme.GetStatusText(AStatus: Integer): string;
begin
  case TSyncStatus(AStatus) of
    ssRunning:  Result := T('Common.StatusRunning');
    ssPaused:   Result := T('Common.StatusPaused');
    ssComplete: Result := T('Common.StatusComplete');
    ssError:    Result := T('Common.Error');
  else
    Result := T('Common.StatusIdle');
  end;
end;

initialization
  TAppTheme.FInitialized := False;
  TAppTheme.FMode := tmSystem;
  TAppTheme.FIsDark := False;
  TAppTheme.FOnThemeChanged := nil;
  
end.
