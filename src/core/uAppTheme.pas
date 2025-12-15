unit uAppTheme;

interface

uses
  System.UITypes, FMX.Graphics;

type
  TAppTheme = class
  public const
    // 主色调
    Primary       = $FF0EA5E9;    // 天蓝色 #0ea5e9
    PrimaryLight  = $FFE0F2FE;    // 浅蓝背景
    PrimaryDark   = $FF0284C7;    // 深蓝

    // 状态颜色
    StatusRunning  = $FF22C55E;   // 绿色 - 运行中
    StatusPaused   = $FFF59E0B;   // 橙色 - 暂停
    StatusComplete = $FF0EA5E9;   // 蓝色 - 完成
    StatusIdle     = $FF94A3B8;   // 灰色 - 待机
    StatusError    = $FFEF4444;   // 红色 - 错误
    
    // 语义颜色
    Success        = $FF22C55E;   // 成功/绿色
    Warning        = $FFF59E0B;   // 警告/橙色
    Error          = $FFEF4444;   // 错误/红色
    Info           = $FF0EA5E9;   // 信息/蓝色

    // 背景颜色
    BgMain        = $FFF8FAFC;    // 主区域背景 #f8fafc
    BgSidebar     = $FFFFFFFF;    // 侧边栏白色
    BgCard        = $FFFFFFFF;    // 卡片白色
    BgLog         = $FF0F172A;    // 日志区深色 #0f172a
    BgInput       = $FFF1F5F9;    // 输入框背景

    // 文字颜色
    TextPrimary   = $FF0F172A;    // 主文字 #0f172a
    TextSecondary = $FF64748B;    // 次要文字 #64748b
    TextMuted     = $FF94A3B8;    // 淡化文字 #94a3b8
    TextOnPrimary = $FFFFFFFF;    // 主色上的文字
    TextLog       = $FF22C55E;    // 日志文字（绿色）

    // 边框
    Border        = $FFE2E8F0;    // 边框颜色 #e2e8f0
    BorderLight   = $FFF1F5F9;    // 浅边框

    // 尺寸常量
    SidebarWidth  = 220;
    CardRadius    = 12;
    ButtonRadius  = 8;
    InputRadius   = 17;
    CardPadding   = 20;
    StatusBarHeight = 5;

    // 字体
    FontFamily    = 'Segoe UI';
    FontFamilyLog = 'Consolas';
    FontSizeTitle = 22;
    FontSizeNormal = 14;
    FontSizeSmall = 12;
    FontSizeTiny  = 11;

  public
    class function GetStatusColor(AStatus: Integer): TAlphaColor;
    class function GetStatusText(AStatus: Integer): string;
  end;

  // 同步状态枚举
  TSyncStatus = (ssIdle, ssRunning, ssPaused, ssComplete, ssError);
  
  // 同步类型枚举
  TSyncType = (stLocal, stRemote, stCloud);  // 局域网同步 / 远程同步(Syncthing) / 云同步

implementation

uses
  UniBase.i18n;

class function TAppTheme.GetStatusColor(AStatus: Integer): TAlphaColor;
begin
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

end.
