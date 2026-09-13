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
  Assert.AreEqual<Integer>(15, Length(Defaults), 'must have 15 default exclude rules');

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
