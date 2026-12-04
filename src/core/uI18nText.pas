unit uI18nText;
{ ============================================================================
  项目内唯一的 i18n 取词门面（SSOT）。

  为什么需要这一层：
  DeepBase.i18n 的 T() 在 TranslateTo 未命中翻译时原样返回源文本，而 GTranslateCallback
  未安装时也直接返回入参。两处调用点若直接写 T() 并手工拼一个段名点号键名，就会把裸资源键
  暴露到用户可见的错误文本、历史记录与日志里（WP03-a 检出的 P0 即此）。
  DeepBase 是独立兄弟仓库，不在本仓库提交范围，且"未命中返回源文本"是其既定契约，
  不能在那里改。于是回落语义只能由本仓库统一持有，且只持有一次。

  调用约定：
  一律使用 Tr / TrFmt，并总是带上可读的中文默认文本。ADefault 不是"可选美化"，
  它是 i18n 未命中时用户实际看到的文本，必须写成人话，不得留空、不得复述键名。
============================================================================ }

interface

uses
  System.SysUtils,
  DeepBase.i18n;

/// <summary>
///   取词并回落。命中翻译返回译文；未命中（返回空串或原样返回键名）返回 ADefault。
/// </summary>
function Tr(const AKey, ADefault: string): string;

/// <summary>
///   取词、回落、再格式化。取词规则与 Tr 完全一致，Args 交给 Format。
/// </summary>
function TrFmt(const AKey, ADefault: string; const Args: array of const): string;

implementation

function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  // 三种都视为未命中：
  //   空串      —— 语言库里该键对应空值，直接显示会得到一片空白；
  //   全空白    —— 只有空格/Tab 的"译文"同样是不可读的死白；
  //   等于键名  —— TranslateTo 未命中，DeepBase 原样返回入参，即裸键外泄。
  if (Trim(Result) = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;

end.
