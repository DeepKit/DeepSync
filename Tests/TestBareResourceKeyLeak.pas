unit TestBareResourceKeyLeak;
{*******************************************************************************
  DeepSync - 裸资源键不得外泄的回归契约（WP05 / M3.1）

  背景（2026-12-03 ~ 12-04 实测）：
    开发乙在 Agent 侧执行"复制失败"场景时，历史详情里直接看到
    "SyncEngine.CopyFailedCountFmt" 这样的裸资源键，而不是
    "3 个文件复制失败"。

  根因链（M3.1 查清，记录在此防止回退）：
    1. DeepBase.i18n.T(const Text) 在 GTranslateCallback 已注入时走回调；
       回调内部 TranslateTo 查库，未命中时原样返回源文本，也就是把传进去
       的键名当译文返回。
    2. DeepSync.Agent.dpr 虽是 (APPTYPE CONSOLE) 且 uses 里没有
       DeepBase.i18n，但初始化时调用了 UB.Initialize，回调其实是装上的。
       "Agent 没初始化 i18n" 这个假设是错的。
    3. 真正的问题是 Agent 侧 i18n 库里未必有该键的中文条目（语言包版本、
       导入时机、指纹门禁），于是直接取键把裸键写进 History.ErrorMessage
       或日志，UI 再原样呈现。

  结论性的写法要求（本测试锁死）：
    凡是可能进入用户可见文本的取词，必须走门面 uI18nText 的 Tr/TrFmt ——
    带默认值，在"空串或等于键名"时回落到可读文本。直接 T('X.Y') /
    TFmt('X.Y', ...) 在回落路径上必然露出裸键。

  覆盖三层：
    A. 机制层：门面 Tr/TrFmt 的回落判定规则本身。
    B. 唯一性：全仓库只允许 uI18nText 持有 Tr/TrFmt 定义，禁止再长出私有副本。
    C. 真实层：对 11 个可能把文本送进界面的单元做源码静态扫描，禁止裸调用。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections;

type
  [TestFixture]
  TTestBareResourceKeyLeak = class
  private
    FRepoRoot: string;
    function ResolveRepoRoot: string;
    function ReadUnitSource(const ARelativePath: string): string;
    /// <summary>
    /// 收集单元里所有裸 T('Key') / TFmt('Key', ...) 调用的行号。
    /// 以 "Tr(" / "TrFmt(" 结尾的合法调用不计入。
    /// </summary>
    function FindBareKeyCalls(const ARelativePath: string): TArray<string>;
    /// <summary>
    /// 扫描 src/ 下全部 .pas，找出除 uI18nText 之外仍自行定义 Tr/TrFmt 的单元。
    /// </summary>
    function FindDuplicatedTrDefinitions: TArray<string>;
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_TrFallsBackToDefault_WhenCallbackReturnsTheKeyItself;

    [Test]
    procedure Test_TrFallsBackToDefault_WhenCallbackReturnsEmptyString;

    [Test]
    procedure Test_TrPrefersTranslation_WhenCallbackReturnsRealText;

    [Test]
    procedure Test_TrFmtFormatsTheDefault_NotTheKey;

    [Test]
    procedure Test_TrFmtFormatsRealTranslation_WhenAvailable;

    [Test]
    procedure Test_TrFmt_EmptyTranslationFallsBack_ThenFormats;

    [Test]
    procedure Test_NoUnitRedefinesTrOutsideTheFacade;

    [Test]
    procedure Test_UserVisibleUnits_HaveNoBareResourceKeyCalls;
  end;

implementation

uses
  DeepBase.i18n,
  uI18nText,
  System.RegularExpressions;

const
  FACADE_UNIT = 'uI18nText.pas';

  // 这些单元的文本会经 ErrorMessage / History / 界面控件 / 托盘菜单到达用户，
  // 一律禁止裸 T/TFmt。新增到达用户的出口时，把单元加进这张表。
  // 本轮（B1-REWORK）把范围扩到"全部含用户可见文本的单元"：不只界面层，
  // 数据库/任务管理/主题/路径安全等单元的异常消息同样会冒到 UI。
  USER_VISIBLE_UNITS: array[0..27] of string = (
    'src/core/uSyncEngine.pas',
    'src/core/uFileCopyUtils.pas',
    'src/core/uTrayIcon.pas',
    'src/core/uAppTheme.pas',
    'src/core/uDeepSyncUnlock.pas',
    'src/core/uExceptionHandler.pas',
    'src/core/uFileHasher.pas',
    'src/core/uPathSecurity.pas',
    'src/core/uSyncDatabase.pas',
    'src/core/uSyncthingAPI.pas',
    'src/core/uTaskManager.pas',
    'src/forms/uMainForm.pas',
    'src/forms/uAddMachineWizardForm.pas',
    'src/forms/uConflictResolveForm.pas',
    'src/forms/uDeviceManagerForm.pas',
    'src/forms/uFilterRulesForm.pas',
    'src/forms/uImportRemoteSyncWizardForm.pas',
    'src/forms/uNewCloudTaskForm.pas',
    'src/forms/uNewLocalTaskForm.pas',
    'src/forms/uNewRemoteTaskForm.pas',
    'src/forms/uRemoteCommandDialog.pas',
    'src/forms/uRemoteSyncModeDialog.pas',
    'src/forms/uRemoteTaskWizardForm.pas',
    'src/forms/uSettingsForm.pas',
    'src/forms/uSyncHistoryForm.pas',
    'src/forms/uUpgradeForm.pas',
    'src/frames/uFrameDeviceCard.pas',
    'src/frames/uStatusPanelFrame.pas'
  );

// 模拟 i18n 库未命中：回调把源文本原样吐回来。
function CallbackReturningKey(const Text: string): string;
begin
  Result := Text;
end;

function CallbackReturningEmpty(const Text: string): string;
begin
  Result := '';
end;

function CallbackReturningTranslation(const Text: string): string;
begin
  if SameText(Text, 'SyncEngine.CopyFailedCountFmt') then
    Result := '%d 个文件复制失败'
  else
    Result := Text;
end;

procedure RestoreNoCallback;
begin
  SetGlobalTranslateCallback(nil);
end;

{ TTestBareResourceKeyLeak }

procedure TTestBareResourceKeyLeak.Setup;
begin
  RestoreNoCallback;
  FRepoRoot := ResolveRepoRoot;
end;

function TTestBareResourceKeyLeak.ResolveRepoRoot: string;

  function HasUnit(const ADir: string): Boolean;
  begin
    Result := TFile.Exists(TPath.Combine(ADir, 'src/core/uI18nText.pas'));
  end;

var
  Dir: string;
  I: Integer;
begin
  // 测试可执行文件在 bin\ 下；往上最多找六层，容忍 out\、bin\、Win64\Debug\ 等布局变化。
  Dir := TPath.GetDirectoryName(ParamStr(0));
  for I := 1 to 6 do
  begin
    if HasUnit(Dir) then
      Exit(Dir);
    Dir := TPath.GetFullPath(TPath.Combine(Dir, '..'));
  end;
  Result := Dir;
end;

function TTestBareResourceKeyLeak.ReadUnitSource(
  const ARelativePath: string): string;
var
  FullPath: string;
begin
  FullPath := TPath.Combine(FRepoRoot, ARelativePath);
  Assert.IsTrue(TFile.Exists(FullPath),
    'source unit not found, repo root resolved to: ' + FRepoRoot);
  Result := TFile.ReadAllText(FullPath, TEncoding.UTF8);
end;

function TTestBareResourceKeyLeak.FindBareKeyCalls(
  const ARelativePath: string): TArray<string>;
const
  // 前置不是标识符字符，后接单引号键名；排除 Tr( / TrFmt( 以及 XxxT( / XxxTFmt(
  // 这类其他函数名尾巴（前面紧跟字母或数字即不计）。
  PATTERN = '(?<![A-Za-z0-9_])T(?:Fmt)?\(''';
var
  Source: string;
  Lines: TArray<string>;
  Line: Integer;
  S: string;
  M: TMatch;
  List: TStringList;
  Code: string;
begin
  List := TStringList.Create;
  try
    Source := ReadUnitSource(ARelativePath);
    Lines := Source.Split([sLineBreak]);
    for Line := 0 to High(Lines) do
    begin
      S := Lines[Line];
      Code := S.Trim;
      // 跳过整行注释。行尾注释里的示例不算违规。
      if Code.StartsWith('//') then
        Continue;
      for M in TRegEx.Matches(S, PATTERN) do
      begin
        List.Add(IntToStr(Line + 1) + ':' + Code);
        Break;
      end;
    end;
    Result := List.ToStringArray;
  finally
    List.Free;
  end;
end;

function TTestBareResourceKeyLeak.FindDuplicatedTrDefinitions: TArray<string>;
const
  // 行首（允许前置空白）的 Tr / TrFmt 声明。不锁定参数名——上一稿写死
  // "const AKey" 就漏掉了 uSettingsForm 里 (const Key, Fallback) 的副本。
  DEF_PATTERN = '^\s*function\s+Tr(?:Fmt)?\s*\(';
var
  Files: TArray<string>;
  FileName: string;
  Source: string;
  Lines: TArray<string>;
  Line: Integer;
  List: TStringList;
begin
  List := TStringList.Create;
  try
    Files := TDirectory.GetFiles(TPath.Combine(FRepoRoot, 'src'), '*.pas',
      TSearchOption.soAllDirectories);
    for FileName in Files do
    begin
      if SameText(TPath.GetFileName(FileName), FACADE_UNIT) then
        Continue;
      Source := TFile.ReadAllText(FileName, TEncoding.UTF8);
      Lines := Source.Split([sLineBreak]);
      for Line := 0 to High(Lines) do
        if TRegEx.IsMatch(Lines[Line], DEF_PATTERN) then
        begin
          List.Add(TPath.GetFileName(FileName) + ':' + IntToStr(Line + 1));
          Break;
        end;
    end;
    Result := List.ToStringArray;
  finally
    List.Free;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrFallsBackToDefault_WhenCallbackReturnsTheKeyItself;
begin
  SetGlobalTranslateCallback(CallbackReturningKey);
  try
    // 未命中：T() 把键名原样吐回来，这正是线上露出裸键的机制。
    Assert.AreEqual('SyncEngine.CopyFailedCountFmt',
      T('SyncEngine.CopyFailedCountFmt'),
      'precondition: an unmatched key must come back verbatim, that is the leak');

    // 门面必须回落。
    Assert.AreEqual('%d 个文件复制失败',
      uI18nText.Tr('SyncEngine.CopyFailedCountFmt', '%d 个文件复制失败'),
      'Tr must fall back to the caller-supplied default, never expose the key');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrFallsBackToDefault_WhenCallbackReturnsEmptyString;
begin
  SetGlobalTranslateCallback(CallbackReturningEmpty);
  try
    Assert.AreEqual('源文件不存在',
      uI18nText.Tr('FileCopy.SourceNotExist', '源文件不存在'),
      'an empty translation must not blank out user-visible text');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrPrefersTranslation_WhenCallbackReturnsRealText;
begin
  SetGlobalTranslateCallback(CallbackReturningTranslation);
  try
    Assert.AreEqual('%d 个文件复制失败',
      uI18nText.Tr('SyncEngine.CopyFailedCountFmt', '这个默认值不该被用到'),
      'a real translation must win over the default');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrFmtFormatsTheDefault_NotTheKey;
var
  Text: string;
begin
  SetGlobalTranslateCallback(CallbackReturningKey);
  try
    Text := uI18nText.TrFmt('SyncEngine.CopyFailedCountFmt', '%d 个文件复制失败', [3]);
    Assert.AreEqual('3 个文件复制失败', Text,
      'TrFmt must format the default text, so %d is really substituted');
    Assert.IsFalse(Text.Contains('CopyFailedCountFmt'),
      'the formatted result must never contain the resource key');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrFmtFormatsRealTranslation_WhenAvailable;
begin
  SetGlobalTranslateCallback(CallbackReturningTranslation);
  try
    Assert.AreEqual('7 个文件复制失败',
      uI18nText.TrFmt('SyncEngine.CopyFailedCountFmt', '默认值 %d', [7]),
      'TrFmt must format whatever the callback resolved to');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_TrFmt_EmptyTranslationFallsBack_ThenFormats;
begin
  SetGlobalTranslateCallback(CallbackReturningEmpty);
  try
    Assert.AreEqual('批量复制完成: 2 成功, 1 失败',
      uI18nText.TrFmt('SyncEngine.CopyBatchCompletedFmt', '批量复制完成: %d 成功, %d 失败',
        [2, 1]),
      'empty translation plus format args must still yield readable text');
  finally
    RestoreNoCallback;
  end;
end;

procedure TTestBareResourceKeyLeak.Test_NoUnitRedefinesTrOutsideTheFacade;
var
  Offenders: TArray<string>;
begin
  Offenders := FindDuplicatedTrDefinitions;
  Assert.AreEqual<Integer>(0, Length(Offenders),
    'Tr/TrFmt must only live in uI18nText; these units re-grew private copies: ' +
    string.Join(' | ', Offenders));
end;

procedure TTestBareResourceKeyLeak.Test_UserVisibleUnits_HaveNoBareResourceKeyCalls;
var
  UnitPath: string;
  Offenders: TArray<string>;
  AllOffenders: TStringList;
begin
  AllOffenders := TStringList.Create;
  try
    for UnitPath in USER_VISIBLE_UNITS do
    begin
      Offenders := FindBareKeyCalls(UnitPath);
      if Length(Offenders) > 0 then
        AllOffenders.Add(UnitPath + ' -> ' + string.Join(' | ', Offenders));
    end;
    Assert.AreEqual<Integer>(0, AllOffenders.Count,
      'bare T()/TFmt() calls still reach user-visible text: ' +
      string.Join(' ;; ', AllOffenders.ToStringArray));
  finally
    AllOffenders.Free;
  end;
end;

initialization
  // 没有这一行，DUnitX 不会发现本 Fixture，跑出来是 Tests Found : 0 —— 假绿。
  TDUnitX.RegisterTestFixture(TTestBareResourceKeyLeak);

end.
