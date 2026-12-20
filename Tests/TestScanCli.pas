unit TestScanCli;

{
  DeepSync.Scan CLI 逻辑层单测 — 法源 docs/deepsync-scan-cli-spec.md v1.0
  覆盖 uScanCli 的纯函数: ToJsonLine / IsValid / NormalizePathToForwardSlash
  / DateTimeToISO8601UTC / EscapeJsonString。命令行解析 ParseScanCliArgs 依赖
  ParamStr(I), 进程级状态不便在 DUnitX 内 fixture 化, 改由 #6 SPW 门禁 H1
  集成层用子进程跑 EXE 覆盖 (--help/status 退出码)。
}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.DateUtils, System.RegularExpressions, System.IOUtils,
  System.Generics.Collections,
  uScanCli, uScanPolicy;

type
  [TestFixture]
  TScanCliTest = class
  public
    // ToJsonLine — 规格 §3.3 JSONL 一行格式
    [Test]
    procedure ToJsonLine_Added_HasSizeMtimeHash;
    [Test]
    procedure ToJsonLine_Deleted_OmitsSizeMtimeHash;
    [Test]
    procedure ToJsonLine_Modified_NullHashWhenEmpty;
    [Test]
    procedure ToJsonLine_Renamed_HasFromField;
    [Test]
    procedure ToJsonLine_EscapesQuotesAndBackslash;

    // IsValid — 规格 §4.2 必填校验
    [Test]
    procedure IsValid_NoneCommand_False;
    [Test]
    procedure IsValid_StatusWithoutTaskId_False;
    [Test]
    procedure IsValid_StatusWithTaskId_True;
    [Test]
    procedure IsValid_ScanWithoutRoot_False;
    [Test]
    procedure IsValid_ScanWithRootAndTaskId_True;

    // RequiresInstanceLock — 单实例锁范围 (BCW-TD20260727-scope)
    [Test]
    procedure Lock_HelpRequested_False;
    [Test]
    procedure Lock_NoneCommand_False;
    [Test]
    procedure Lock_StatusWithoutTaskId_False;
    [Test]
    procedure Lock_ScanWithoutRoot_False;
    [Test]
    procedure Lock_ScanSnapshotValid_True;
    [Test]
    procedure Lock_FullSnapshotValid_True;
    [Test]
    procedure Lock_StatusWithTaskId_True;

    // --version (R4) 与出厂规则条数 SSOT
    [Test]
    procedure Version_ParsedFromArray_NoLock;
    [Test]
    procedure DefaultExcludeCount_MatchesArrayLength;

    // 路径与时间工具
    [Test]
    procedure NormalizePath_ForwardSlashOutput;
    [Test]
    procedure DateTimeToISO_UtcZSuffix;

    // Glob 校验与出厂默认规则
    [Test]
    procedure GlobValidation_ValidPatterns_True;
    [Test]
    procedure GlobValidation_InvalidPatterns_False;
    [Test]
    procedure DefaultExcludes_CountAndContents;

    // 规格口径契约 — 文档声明值必须与代码同源 (规格 §4.5 是 SSOT 契约的对外声明)
    [Test]
    procedure Spec_DeclaredRuleCount_MatchesCode;
    [Test]
    procedure Spec_EnumeratedRules_MatchCodeSet;
    [Test]
    procedure DefaultExcludeCount_Const_MatchesArrayLength;

    // 策略 YAML 解析
    [Test]
    procedure PolicyYaml_ParseValidContent;
    [Test]
    procedure PolicyYaml_InvalidSyntax_ReturnsFalse;
    [Test]
    procedure PolicyYaml_InvalidGlob_ReturnsFalse;

    // CLI 解析
    [Test]
    procedure ParseCli_PolicyAndDataDirAndNoDefault;

    // 退出码契约 — WP-20260913-001 R9(d): 参数错误独立于 internal
    [Test]
    procedure ExitCode_Usage_IsSix_Internal_IsFive;
    [Test]
    procedure ExitCode_Enum_ContiguousFromZero;
  private
    function FindSpecPath: string;
  end;

implementation

{ ---- ToJsonLine ---- }

procedure TScanCliTest.ToJsonLine_Added_HasSizeMtimeHash;
var
  C: TScanChange;
  Line: string;
begin
  C := Default(TScanChange);
  C.Path := '/data/a.txt';
  C.Action := 'added';
  C.Size := 1024;
  C.MtimeUTC := '2026-07-23T01:00:00Z';
  C.Hash := 'abc123';

  Line := C.ToJsonLine;

  // JSON 一行, 顺序: path/action/size/mtime/hash
  Assert.Contains(Line, '"path":"/data/a.txt"');
  Assert.Contains(Line, '"action":"added"');
  Assert.Contains(Line, '"size":1024');
  Assert.Contains(Line, '"mtime":"2026-07-23T01:00:00Z"');
  Assert.Contains(Line, '"hash":"abc123"');
  Assert.EndsWith('}', Line);
end;

procedure TScanCliTest.ToJsonLine_Deleted_OmitsSizeMtimeHash;
var
  C: TScanChange;
  Line: string;
begin
  C := Default(TScanChange);
  C.Path := '/data/old.txt';
  C.Action := 'deleted';
  C.Size := 0;
  C.MtimeUTC := '';
  C.Hash := '';

  Line := C.ToJsonLine;

  Assert.Contains(Line, '"action":"deleted"');
  // 规格 §3.3: deleted 省略 size/mtime/hash
  Assert.IsFalse(Pos('"size"', Line) > 0, 'deleted must omit size');
  Assert.IsFalse(Pos('"mtime"', Line) > 0, 'deleted must omit mtime');
  Assert.IsFalse(Pos('"hash"', Line) > 0, 'deleted must omit hash');
end;

procedure TScanCliTest.ToJsonLine_Modified_NullHashWhenEmpty;
var
  C: TScanChange;
  Line: string;
begin
  C := Default(TScanChange);
  C.Path := '/data/b.txt';
  C.Action := 'modified';
  C.Size := 512;
  C.MtimeUTC := '2026-07-23T02:00:00Z';
  C.Hash := '';   // mtime 模式无 hash

  Line := C.ToJsonLine;

  Assert.Contains(Line, '"size":512');
  Assert.Contains(Line, '"mtime":"2026-07-23T02:00:00Z"');
  Assert.Contains(Line, '"hash":null');
end;

procedure TScanCliTest.ToJsonLine_Renamed_HasFromField;
var
  C: TScanChange;
  Line: string;
begin
  C := Default(TScanChange);
  C.Path := '/data/new.txt';
  C.Action := 'renamed';
  C.Size := 100;
  C.MtimeUTC := '2026-07-23T03:00:00Z';
  C.Hash := 'h';
  C.FromPath := '/data/old.txt';

  Line := C.ToJsonLine;

  Assert.Contains(Line, '"action":"renamed"');
  Assert.Contains(Line, '"from":"/data/old.txt"');
end;

procedure TScanCliTest.ToJsonLine_EscapesQuotesAndBackslash;
var
  C: TScanChange;
  Line: string;
begin
  C := Default(TScanChange);
  C.Path := '/data/a"b\c.txt';   // 含双引号与反斜杠
  C.Action := 'added';
  C.Size := 1;
  C.MtimeUTC := '2026-07-23T04:00:00Z';
  C.Hash := '';

  Line := C.ToJsonLine;

  // 双引号 → \", 反斜杠路径成分不应破坏 JSON 合法性
  Assert.Contains(Line, '\"');
  Assert.IsTrue(Pos('"path":"', Line) > 0, 'path key intact');
  // 整体应为合法 JSON: 用一个宽松校验 — 以 { 开头 } 结尾
  Assert.StartsWith('{', Line);
end;

{ ---- IsValid ---- }

procedure TScanCliTest.IsValid_NoneCommand_False;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scNone;
  Assert.IsFalse(A.IsValid, 'scNone must be invalid');
end;

procedure TScanCliTest.IsValid_StatusWithoutTaskId_False;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scStatus;
  A.TaskID := '';
  Assert.IsFalse(A.IsValid, 'status without task-id invalid');
end;

procedure TScanCliTest.IsValid_StatusWithTaskId_True;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scStatus;
  A.TaskID := 'mytask';
  Assert.IsTrue(A.IsValid, 'status with task-id valid');
end;

procedure TScanCliTest.IsValid_ScanWithoutRoot_False;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scScanSnapshot;
  A.TaskID := 'mytask';
  A.Root := '';
  Assert.IsFalse(A.IsValid, 'scan without root invalid');
end;

procedure TScanCliTest.IsValid_ScanWithRootAndTaskId_True;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scFullSnapshot;
  A.Root := 'C:\data';
  A.TaskID := 'mytask';
  Assert.IsTrue(A.IsValid, 'full-snapshot with root+task valid');
end;

{ ---- RequiresInstanceLock — 单实例锁范围 (BCW-TD20260727-scope) ---- }

procedure TScanCliTest.Lock_HelpRequested_False;
var
  A: TScanCliArgs;
begin
  // --help 设 HelpRequested 并把 Command 留 scNone; 不触锁
  A := Default(TScanCliArgs);
  A.HelpRequested := True;
  A.Command := scNone;
  Assert.IsFalse(A.RequiresInstanceLock, '--help must not acquire instance lock');
end;

procedure TScanCliTest.Version_ParsedFromArray_NoLock;
var
  A: TScanCliArgs;
begin
  // R4: --version 设 VersionRequested 并把 Command 留 scNone; 不触锁不连库
  A := ParseScanCliArgsFromArray(['--version']);
  Assert.IsTrue(A.VersionRequested, '--version must set VersionRequested');
  Assert.IsFalse(A.HelpRequested, '--version must not set HelpRequested');
  Assert.IsFalse(A.RequiresInstanceLock, '--version must not acquire instance lock');
end;

procedure TScanCliTest.DefaultExcludeCount_MatchesArrayLength;
begin
  // usage 文案与 status 审计输出都取 DEFAULT_EXCLUDE_COUNT, 必须与数组一致
  Assert.AreEqual<Integer>(DEFAULT_EXCLUDE_COUNT, Length(GetDefaultExcludePatterns),
    'DEFAULT_EXCLUDE_COUNT must stay in sync with DEFAULT_EXCLUDES array');
end;

procedure TScanCliTest.Lock_NoneCommand_False;
var
  A: TScanCliArgs;
begin
  // bogus-cmd -> scNone; 不触锁
  A := Default(TScanCliArgs);
  A.Command := scNone;
  Assert.IsFalse(A.RequiresInstanceLock, 'unknown command must not acquire lock');
end;

procedure TScanCliTest.Lock_StatusWithoutTaskId_False;
var
  A: TScanCliArgs;
begin
  // status 缺 task-id 是无效 -> 不触锁, 锁前 Halt=3 (修复 --help/status 撞僵尸)
  A := Default(TScanCliArgs);
  A.Command := scStatus;
  A.TaskID := '';
  Assert.IsFalse(A.RequiresInstanceLock, 'status without task-id must not acquire lock');
end;

procedure TScanCliTest.Lock_ScanWithoutRoot_False;
var
  A: TScanCliArgs;
begin
  // scan-snapshot 缺 --root 无效 -> 不触锁, 锁前 Halt=3
  A := Default(TScanCliArgs);
  A.Command := scScanSnapshot;
  A.TaskID := 'mytask';
  A.Root := '';
  Assert.IsFalse(A.RequiresInstanceLock, 'scan without root must not acquire lock');
end;

procedure TScanCliTest.Lock_ScanSnapshotValid_True;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scScanSnapshot;
  A.Root := 'C:\data';
  A.TaskID := 'mytask';
  Assert.IsTrue(A.RequiresInstanceLock, 'valid scan-snapshot must acquire lock (writes file_states)');
end;

procedure TScanCliTest.Lock_FullSnapshotValid_True;
var
  A: TScanCliArgs;
begin
  A := Default(TScanCliArgs);
  A.Command := scFullSnapshot;
  A.Root := 'C:\data';
  A.TaskID := 'mytask';
  Assert.IsTrue(A.RequiresInstanceLock, 'valid full-snapshot must acquire lock (writes baseline)');
end;

procedure TScanCliTest.Lock_StatusWithTaskId_True;
var
  A: TScanCliArgs;
begin
  // status 有效 -> 触锁 (FindOrCreateScanTask 可能建 sync_tasks 行)
  A := Default(TScanCliArgs);
  A.Command := scStatus;
  A.TaskID := 'mytask';
  Assert.IsTrue(A.RequiresInstanceLock, 'valid status must acquire lock (FindOrCreateScanTask writes)');
end;

{ ---- 路径与时间工具 ---- }

procedure TScanCliTest.NormalizePath_ForwardSlashOutput;
var
  OutPath: string;
begin
  // 绝对路径输入, 期望全正斜杠
  OutPath := NormalizePathToForwardSlash('C:\Users\test\data');
  Assert.IsFalse(Pos('\', OutPath) > 0, 'no backslash in normalized path');
  Assert.Contains(OutPath, 'C:/Users/test/data');
end;

procedure TScanCliTest.DateTimeToISO_UtcZSuffix;
var
  DT: TDateTime;
  S: string;
begin
  DT := EncodeDateTime(2026, 7, 23, 12, 0, 0, 0);  // 本地时间
  S := DateTimeToISO8601UTC(DT);

  // 格式 YYYY-MM-DDTHH:MM:SSZ
  Assert.IsTrue(TRegEx.IsMatch(S,
    '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'),
    'ISO-8601 UTC Z format: got ' + S);
  Assert.EndsWith('Z', S);
end;

{ ---- Glob 校验与出厂默认规则 ---- }

procedure TScanCliTest.GlobValidation_ValidPatterns_True;
var
  Err: string;
begin
  Assert.IsTrue(ValidateGlobPattern('*.txt', Err), 'valid pattern *.txt');
  Assert.IsTrue(ValidateGlobPattern('node_modules/', Err), 'valid pattern node_modules/');
  Assert.IsTrue(ValidateGlobPattern('**/*.log', Err), 'valid pattern **/*.log');
  Assert.IsTrue(ValidateGlobPattern('sub/c.txt', Err), 'valid pattern sub/c.txt');
  Assert.IsTrue(ValidateGlobPattern('[a-z]*.dat', Err), 'valid pattern [a-z]*.dat');
end;

procedure TScanCliTest.GlobValidation_InvalidPatterns_False;
var
  Err: string;
begin
  Assert.IsFalse(ValidateGlobPattern('[abc', Err), 'unclosed bracket must fail');
  Assert.Contains(Err, 'Unclosed bracket');
  Assert.IsFalse(ValidateGlobPattern('foo:bar', Err), 'colon must fail');
  Assert.Contains(Err, 'Illegal colon');
end;

procedure TScanCliTest.DefaultExcludes_CountAndContents;
var
  Defaults: TArray<string>;
  FoundGit, FoundNodeModules, FoundWin64, FoundDcu: Boolean;
  P: string;
begin
  Defaults := GetDefaultExcludePatterns;
  Assert.AreEqual<Integer>(22, Length(Defaults), 'must have 22 default exclude rules');

  FoundGit := False;
  FoundNodeModules := False;
  FoundWin64 := False;
  FoundDcu := False;
  for P in Defaults do
  begin
    if P = '.git/' then FoundGit := True;
    if P = 'node_modules/' then FoundNodeModules := True;
    if P = 'Win64/' then FoundWin64 := True;
    if P = '*.dcu' then FoundDcu := True;
  end;
  Assert.IsTrue(FoundGit, 'default must include .git/');
  Assert.IsTrue(FoundNodeModules, 'default must include node_modules/');
  Assert.IsTrue(FoundWin64, 'default must include Win64/');
  Assert.IsTrue(FoundDcu, 'default must include *.dcu');
end;

{ ---- 规格口径契约 ---- }

function TScanCliTest.FindSpecPath: string;
var
  Dir: string;
begin
  // 测试 exe 可能跑在 Tests/ 或 bin/Win64/Debug/，向上找到含 docs/ 的仓库根。
  // 找不到就返回空串让用例明确失败，不静默跳过 —— 契约测试跳过等于没签。
  Result := '';
  Dir := TPath.GetDirectoryName(ParamStr(0));
  while (Dir <> '') and (Result = '') do
  begin
    if TFile.Exists(TPath.Combine(Dir, 'docs\deepsync-scan-cli-spec.md')) then
      Result := TPath.Combine(Dir, 'docs\deepsync-scan-cli-spec.md')
    else
      Dir := TPath.GetDirectoryName(Dir);
  end;
end;

// 规格正文里每处"N 条默认排除规则"必须自相一致，且等于 DEFAULT_EXCLUDES 实长。
// 只扫正文：变更记录是历史陈述， legitimately 会写"当次 15 条，后扩充至 22 条"。
procedure TScanCliTest.Spec_DeclaredRuleCount_MatchesCode;
var
  SpecPath: string;
  Lines: TArray<string>;
  I, BodyEnd, Declared, Actual: Integer;
  M: TMatch;
begin
  SpecPath := FindSpecPath;
  Assert.IsTrue(SpecPath <> '', 'docs/deepsync-scan-cli-spec.md must be locatable from the test exe');

  Lines := TFile.ReadAllLines(SpecPath, TEncoding.UTF8);

  BodyEnd := High(Lines);
  for I := 0 to High(Lines) do
    if Lines[I].TrimLeft.StartsWith('## 变更记录') then
    begin
      BodyEnd := I;
      Break;
    end;

  Actual := Length(GetDefaultExcludePatterns);
  Declared := -1;
  for I := 0 to BodyEnd do
  begin
    // (?<!目) 排除"127163 条目"这类无关数字
    M := TRegEx.Match(Lines[I], '(\d+)\s*条(?![目件个])');
    if not M.Success then
      Continue;
    if not Lines[I].Contains('默认排除') then
      Continue;
    if Declared < 0 then
      Declared := StrToInt(M.Groups[1].Value)
    else
      Assert.AreEqual(Declared, StrToInt(M.Groups[1].Value),
        Format('spec line %d states a different rule count', [I + 1]));
  end;

  Assert.IsTrue(Declared > 0, 'spec body must declare the default exclude rule count');
  Assert.AreEqual(Actual, Declared,
    'spec declared rule count must match uScanPolicy.DEFAULT_EXCLUDES');
end;

// 规格 §4.5 枚举的规则集合必须与 DEFAULT_EXCLUDES 完全一致（集合比，不比顺序：
// 文档按语义分组排列，代码按数组下标排列，两边顺序本无约束关系）。
procedure TScanCliTest.Spec_EnumeratedRules_MatchCodeSet;
var
  SpecPath, Rule: string;
  Lines: TArray<string>;
  I, Start: Integer;
  SpecRules, CodeRules: TList<string>;
  M: TMatch;
begin
  SpecPath := FindSpecPath;
  Assert.IsTrue(SpecPath <> '', 'docs/deepsync-scan-cli-spec.md must be locatable from the test exe');

  Lines := TFile.ReadAllLines(SpecPath, TEncoding.UTF8);

  Start := -1;
  for I := 0 to High(Lines) do
    if TRegEx.IsMatch(Lines[I], '出厂内置\s*\d+\s*条默认排除规则') then
    begin
      Start := I;
      Break;
    end;
  Assert.IsTrue(Start >= 0, 'spec §4.5 must enumerate the default exclude rules');

  SpecRules := TList<string>.Create;
  try
    // 从标记行的下一行开始收 bullet；标记行自身含 `uScanPolicy.pas` 之类非规则反引号
    I := Start + 1;
    while (I <= High(Lines)) and Lines[I].TrimLeft.StartsWith('-') do
    begin
      for M in TRegEx.Matches(Lines[I], '`([^`]+)`') do
        SpecRules.Add(M.Groups[1].Value);
      Inc(I);
    end;

    CodeRules := TList<string>.Create;
    try
      for Rule in GetDefaultExcludePatterns do
        CodeRules.Add(Rule);

      Assert.AreEqual(CodeRules.Count, SpecRules.Count,
        'spec enumerated rule count must match DEFAULT_EXCLUDES');

      for Rule in CodeRules do
        Assert.IsTrue(SpecRules.Contains(Rule),
          Format('rule "%s" is in DEFAULT_EXCLUDES but missing from spec §4.5', [Rule]));
      for Rule in SpecRules do
        Assert.IsTrue(CodeRules.Contains(Rule),
          Format('rule "%s" is documented in spec §4.5 but absent from DEFAULT_EXCLUDES', [Rule]));
    finally
      CodeRules.Free;
    end;
  finally
    SpecRules.Free;
  end;
end;

// DEFAULT_EXCLUDE_COUNT 与数组实长是两个独立声明，改数组忘了改常量就会静默分叉。
procedure TScanCliTest.DefaultExcludeCount_Const_MatchesArrayLength;
begin
  Assert.AreEqual<Integer>(Length(DEFAULT_EXCLUDES), DEFAULT_EXCLUDE_COUNT,
    'DEFAULT_EXCLUDE_COUNT must equal Length(DEFAULT_EXCLUDES)');
end;

{ ---- 策略 YAML 解析 ---- }

procedure TScanCliTest.PolicyYaml_ParseValidContent;
var
  Yaml: string;
  P: TScanPolicy;
  Err: string;
begin
  Yaml :=
    'use_default_excludes: false' + sLineBreak +
    'include:' + sLineBreak +
    '  - "*.txt"' + sLineBreak +
    '  - "sub/*.doc"' + sLineBreak +
    'exclude:' + sLineBreak +
    '  - "*.log"' + sLineBreak +
    'skip_binary: false' + sLineBreak +
    'max_file_size_bytes: 1048576' + sLineBreak +
    'follow_links: true';

  Assert.IsTrue(LoadScanPolicyFromString(Yaml, 'test.yaml', P, Err), 'valid yaml must parse');
  Assert.IsFalse(P.UseDefaultExcludes, 'use_default_excludes parsed');
  Assert.AreEqual<Integer>(2, Length(P.Includes), 'includes count');
  Assert.AreEqual('*.txt', P.Includes[0]);
  Assert.AreEqual('sub/*.doc', P.Includes[1]);
  Assert.AreEqual<Integer>(1, Length(P.Excludes), 'excludes count');
  Assert.AreEqual('*.log', P.Excludes[0]);
  Assert.IsFalse(P.SkipBinary, 'skip_binary parsed');
  Assert.AreEqual(Int64(1048576), P.MaxFileSizeBytes, 'max_file_size_bytes parsed');
  Assert.IsTrue(P.FollowLinks, 'follow_links parsed');
end;

procedure TScanCliTest.PolicyYaml_InvalidSyntax_ReturnsFalse;
var
  Yaml: string;
  P: TScanPolicy;
  Err: string;
begin
  Yaml := 'bad_line_without_colon';
  Assert.IsFalse(LoadScanPolicyFromString(Yaml, 'bad.yaml', P, Err), 'syntax error must fail');
  Assert.IsTrue(Length(Err) > 0, 'error message must be present');
end;

procedure TScanCliTest.PolicyYaml_InvalidGlob_ReturnsFalse;
var
  Yaml: string;
  P: TScanPolicy;
  Err: string;
begin
  Yaml := 'exclude: ["[unclosed"]';
  Assert.IsFalse(LoadScanPolicyFromString(Yaml, 'bad_glob.yaml', P, Err), 'invalid glob must fail');
  Assert.Contains(Err, 'Unclosed bracket');
end;

{ ---- CLI 解析 ---- }

procedure TScanCliTest.ParseCli_PolicyAndDataDirAndNoDefault;
var
  Raw: TArray<string>;
  Args: TScanCliArgs;
begin
  Raw := [
    'full-snapshot',
    '--root', 'D:\repo',
    '--task-id', 'task_abc',
    '--policy', 'config\scan-policy.yaml',
    '--data-dir', 'D:\data\isolated',
    '--no-default-excludes',
    '--include', '*.txt',
    '--exclude', '*.tmp'
  ];
  Args := ParseScanCliArgsFromArray(Raw);

  Assert.AreEqual<Integer>(Ord(scFullSnapshot), Ord(Args.Command), 'command full-snapshot');
  Assert.AreEqual('D:\repo', Args.Root, 'root');
  Assert.AreEqual('task_abc', Args.TaskID, 'task-id');
  Assert.AreEqual('config\scan-policy.yaml', Args.PolicyFile, 'policy file');
  Assert.AreEqual('D:\data\isolated', Args.DataDir, 'data dir');
  Assert.IsTrue(Args.NoDefaultExcludes, 'no-default-excludes flag');
  Assert.AreEqual<Integer>(1, Length(Args.IncludeGlobs), 'includes count');
  Assert.AreEqual('*.txt', Args.IncludeGlobs[0]);
  Assert.AreEqual<Integer>(1, Length(Args.ExcludeGlobs), 'excludes count');
  Assert.AreEqual('*.tmp', Args.ExcludeGlobs[0]);
  Assert.IsTrue(Args.IsValid, 'IsValid must be true');
end;

{ ---- 退出码契约 (WP-20260913-001 R9(d)) ---- }

procedure TScanCliTest.ExitCode_Usage_IsSix_Internal_IsFive;
begin
  Assert.AreEqual<Integer>(6, Ord(ecUsage), 'ecUsage must be exit code 6');
  Assert.AreEqual<Integer>(5, Ord(ecInternal), 'ecInternal must remain 5');
end;

procedure TScanCliTest.ExitCode_Enum_ContiguousFromZero;
begin
  // 0..6 无空洞 — 运维按区间分流: 5=程序bug, 6=调用方改参数
  Assert.AreEqual<Integer>(7, Ord(ecUsage) + 1, 'enum must end at ecUsage');
  Assert.IsTrue((Ord(ecSuccess) = 0) and (Ord(ecHasChanges) = 1) and
    (Ord(ecBaselineMissing) = 2) and (Ord(ecTaskNotFound) = 3) and
    (Ord(ecRootInvalid) = 4), 'existing codes 0..4 must not shift');
end;

initialization
  TDUnitX.RegisterTestFixture(TScanCliTest);

end.
