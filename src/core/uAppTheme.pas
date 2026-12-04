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
    class var InfoSoft: TAlphaColor;
    class var DangerSoft: TAlphaColor;
    class var Overlay: TAlphaColor;
    class var Shadow: TAlphaColor;
    class var Transparent: TAlphaColor;
  public const
    SidebarWidth  = 220;
    StatusBarHeight = 5;
  public
    class var CardRadius: Single;
    class var ButtonRadius: Single;
    class var InputRadius: Single;
    class var CardPadding: Single;
    class var FontFamily: string;
    class var FontFamilyLog: string;
    class var FontSizeTitle: Single;
    class var FontSizeNormal: Single;
    class var FontSizeSmall: Single;
    class var FontSizeTiny: Single;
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
  DeepBase.i18n, DeepBase.Config, DeepBase.HB.Core, DeepBase.HB.Palettes, uI18nText;

class procedure TAppTheme.Initialize;
var
  ModeStr: string;
begin
  if FInitialized then Exit;
  FInitialized := True;
  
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
var
  Tokens: THbTokens;
begin
  if FIsDark then
    THbTheme.ApplyTheme('admin-graphite')
  else
    THbTheme.ApplyTheme('deeparw-indigo');

  Tokens := THbTheme.Tokens;
  Primary := Tokens.Primary;
  PrimaryLight := Tokens.InfoSoft;
  PrimaryDark := Tokens.PrimaryPressed;
  StatusRunning := Tokens.Success;
  StatusPaused := Tokens.Warning;
  StatusComplete := Tokens.Primary;
  StatusIdle := Tokens.InkMuted;
  StatusError := Tokens.Danger;
  Success := Tokens.Success;
  Warning := Tokens.Warning;
  Error := Tokens.Danger;
  Info := Tokens.Info;

  BgMain := Tokens.Surface;
  BgSidebar := Tokens.Surface;
  BgCard := Tokens.SurfaceAlt;
  BgLog := Tokens.Sunken;
  BgInput := Tokens.Sunken;
  TextPrimary := Tokens.Ink;
  TextSecondary := Tokens.InkMuted;
  TextMuted := Tokens.InkMuted;
  TextOnPrimary := Tokens.OnPrimary;
  TextLog := Tokens.Success;
  Border := Tokens.Border;
  BorderLight := Tokens.Soft;
  InfoSoft := Tokens.InfoSoft;
  DangerSoft := Tokens.DangerSoft;
  Overlay := Tokens.Elevation3;
  Shadow := Tokens.Elevation1;
  Transparent := TAlphaColors.Null;

  CardRadius := Round(Tokens.RadiusM);
  ButtonRadius := Round(Tokens.RadiusS);
  InputRadius := Round(Tokens.RadiusL);
  CardPadding := Round(Tokens.SpaceL);
  FontFamily := Tokens.FontFamily;
  FontFamilyLog := Tokens.FontFamily;
  FontSizeTitle := Round(Tokens.SizeXL);
  FontSizeNormal := Round(Tokens.SizeM);
  FontSizeSmall := Round(Tokens.SizeS);
  FontSizeTiny := Round(Tokens.SizeXS);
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
    ssRunning:  Result := Tr('Common.StatusRunning', '运行中');
    ssPaused:   Result := Tr('Common.StatusPaused', '已暂停');
    ssComplete: Result := Tr('Common.StatusComplete', '已完成');
    ssError:    Result := Tr('Common.Error', '错误');
  else
    Result := Tr('Common.StatusIdle', '待机');
  end;
end;

initialization
  TAppTheme.FInitialized := False;
  TAppTheme.FMode := tmSystem;
  TAppTheme.FIsDark := False;
  TAppTheme.FOnThemeChanged := nil;
  
end.
