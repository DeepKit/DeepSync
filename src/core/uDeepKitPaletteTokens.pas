{ ============================================================================
  uDeepKitPaletteTokens - DeepSync 全能同步 13 套主题纯颜色常量表

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uAppTheme.pas（引用 FMX 类型）。
  2. 不复用理由：保持纯 RTL 零 FMX/VCL/DB 依赖、零设备指纹、零注册表与零路径。
  3. 落位：src/core/uDeepKitPaletteTokens.pas（纯色值常量表）。
  ============================================================================ }

unit uDeepKitPaletteTokens;

interface

type
  TDeepKitThemeToken = record
    ThemeId: string;
    DisplayName: string;
    IsDark: Boolean;
    BgRgb: Cardinal;
    SurfaceRgb: Cardinal;
    InkRgb: Cardinal;
    MutedRgb: Cardinal;
    AccentRgb: Cardinal;
  end;

const
  DEEPKIT_THEME_COUNT = 13;
  DEEPKIT_THEMES: array[0..DEEPKIT_THEME_COUNT - 1] of TDeepKitThemeToken = (
    (ThemeId: 'apple-light';    DisplayName: '亮白极简'; IsDark: False; BgRgb: $F5F5F7; SurfaceRgb: $FFFFFF; InkRgb: $1D1D1F; MutedRgb: $6E6E73; AccentRgb: $0071E3),
    (ThemeId: 'obsidian-dark';  DisplayName: '曜石深黑'; IsDark: True;  BgRgb: $141416; SurfaceRgb: $1E1E22; InkRgb: $F5F5F7; MutedRgb: $98989D; AccentRgb: $0A84FF),
    (ThemeId: 'huanjin-gold';   DisplayName: '暖金晴日'; IsDark: False; BgRgb: $FBF8F1; SurfaceRgb: $FFFFFF; InkRgb: $2B2418; MutedRgb: $7A6E58; AccentRgb: $C68B2C),
    (ThemeId: 'huanjin-night';  DisplayName: '暖金夜色'; IsDark: True;  BgRgb: $1B1712; SurfaceRgb: $262018; InkRgb: $F7F1E3; MutedRgb: $B0A184; AccentRgb: $E0A84B),
    (ThemeId: 'ocean-deep';     DisplayName: '深海蓝调'; IsDark: True;  BgRgb: $0F1923; SurfaceRgb: $172533; InkRgb: $EAF2F8; MutedRgb: $8DA4B8; AccentRgb: $38BDF8),
    (ThemeId: 'forest-mist';    DisplayName: '晨雾松绿'; IsDark: False; BgRgb: $F2F7F4; SurfaceRgb: $FFFFFF; InkRgb: $162B20; MutedRgb: $5A7566; AccentRgb: $2E8B57),
    (ThemeId: 'paper-warm';     DisplayName: '暖纸护眼'; IsDark: False; BgRgb: $F7F2E8; SurfaceRgb: $FFFDF9; InkRgb: $2C2620; MutedRgb: $7D7368; AccentRgb: $8C6239),
    (ThemeId: 'slate-pro';      DisplayName: '板岩工作'; IsDark: True;  BgRgb: $181D24; SurfaceRgb: $222933; InkRgb: $ECEFF4; MutedRgb: $9AA5B1; AccentRgb: $5E81AC),
    (ThemeId: 'indigo-zen';     DisplayName: '靛青静思'; IsDark: False; BgRgb: $F3F4FA; SurfaceRgb: $FFFFFF; InkRgb: $1E2240; MutedRgb: $646B91; AccentRgb: $4F46E5),
    (ThemeId: 'sakura-soft';    DisplayName: '浅樱柔粉'; IsDark: False; BgRgb: $FCF5F7; SurfaceRgb: $FFFFFF; InkRgb: $301F25; MutedRgb: $856974; AccentRgb: $D96B8C),
    (ThemeId: 'graphite-ink';   DisplayName: '石墨沉稳'; IsDark: True;  BgRgb: $19191B; SurfaceRgb: $242428; InkRgb: $EFEFF1; MutedRgb: $94949E; AccentRgb: $7E8CE0),
    (ThemeId: 'teal-breeze';    DisplayName: '青岚微风'; IsDark: False; BgRgb: $F0F8F8; SurfaceRgb: $FFFFFF; InkRgb: $133030; MutedRgb: $567878; AccentRgb: $0D9488),
    (ThemeId: 'carbon-amber';   DisplayName: '炭黑琥珀'; IsDark: True;  BgRgb: $121212; SurfaceRgb: $1D1D1D; InkRgb: $F2F2F2; MutedRgb: $A0A0A0; AccentRgb: $F59E0B)
  );

function FindDeepKitTheme(const AThemeId: string): TDeepKitThemeToken;

implementation

uses
  System.SysUtils;

function FindDeepKitTheme(const AThemeId: string): TDeepKitThemeToken;
var
  I: Integer;
begin
  Result := DEEPKIT_THEMES[0];
  for I := 0 to High(DEEPKIT_THEMES) do
    if SameText(DEEPKIT_THEMES[I].ThemeId, Trim(AThemeId)) then
    begin
      Result := DEEPKIT_THEMES[I];
      Break;
    end;
end;

end.
