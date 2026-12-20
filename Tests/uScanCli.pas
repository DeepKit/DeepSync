unit uScanCli;

{
  DeepSync.Scan.exe CLI 逻辑层
  法源: docs/deepsync-scan-cli-spec.md v1.0 (expert-review 会议定稿)
  决策: 2026-07-23 多模型会议 (B/B/B) — 放 tests/、ScanOnly 方法、name 前缀 scan::

  纯逻辑 unit，不依赖 TSyncTask/TSyncDatabase，便于 DUnitX 测试。
  引擎交互由 DeepSync.Scan.dpr 在外层组装。
}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.DateUtils;

type
  { 子命令 }
  TScanCommand = (scNone, scScanSnapshot, scFullSnapshot, scStatus);

  { 比对模式 — 透传 sync_tasks.use_hash_comparison }
  TScanMode = (smMtime, smHash);

  { 单条变更记录 — 对应规格 §3.3 JSONL 一行 }
  TScanChange = record
    Path: string;        // 绝对路径，正斜杠规范化
    Action: string;      // added / modified / deleted / renamed
    Size: Int64;         // 变更后大小；deleted 时 = 0
    MtimeUTC: string;    // ISO-8601 UTC Z 结尾；deleted/空
    Hash: string;        // 仅 hash 模式非空；mtime 模式空串
    FromPath: string;    // 仅 renamed 有；其余空
    function ToJsonLine: string;
  end;

  { 解析后的命令行参数 }
  TScanCliArgs = record
    Command: TScanCommand;
    Root: string;
    TaskID: string;             // 规格用 source_id 作 task-id；此处字符串保留灵活性
    Mode: TScanMode;
    OutputFile: string;         // 空 = stdout
    IncludeGlobs: TArray<string>;
    ExcludeGlobs: TArray<string>;
    PolicyFile: string;         // --policy <file>
    DataDir: string;            // --data-dir <dir>
    NoDefaultExcludes: Boolean; // --no-default-excludes
    ExitCodeOnChanges: Boolean;  // --exit-code on-changes
    NoSync: Boolean;            // 默认 True（规格 §4.1 硬约束：扫描不触发复制）
    HelpRequested: Boolean;     // --help/-h/? -> dpr 打 usage 并退出 0 (CLI 惯例)
    VersionRequested: Boolean;  // --version -> dpr 打构建版本信息并退出 0 (R4)
    function IsValid: Boolean;
    { 是否需要单实例 mutex — 仅"有效写库命令"上锁 (BCW-TD20260727-scope)
      HelpRequested/scNone/IsValid=False 一律不上锁，提前 Halt 不撞僵尸实例 rc=5 }
    function RequiresInstanceLock: Boolean;
  end;

  { 退出码 — 规格 §4.4; ecUsage 见 WP-20260913-001 R9(d) }
  TScanExitCode = (
    ecSuccess = 0,          // 无变化或任务成功
    ecHasChanges = 1,       // 仅 --exit-code on-changes 模式
    ecBaselineMissing = 2, // 基线缺失 → 提示先跑 full-snapshot
    ecTaskNotFound = 3,     // task-id 未注册/无效
    ecRootInvalid = 4,      // --root 不存在或不可读
    ecInternal = 5,         // 内部错误
    ecUsage = 6             // 调用方参数错误（策略文件缺失/非法glob/未知命令/缺必填）
  );

  { stderr 机器可解析前缀 — 规格 §6 }
const
  ERR_TASK_NOT_FOUND   = '[ERR_TASK_NOT_FOUND]';
  ERR_ROOT_INVALID     = '[ERR_ROOT_INVALID]';
  ERR_BASELINE_MISSING = '[ERR_BASELINE_MISSING]';
  ERR_INTERNAL         = '[ERR_INTERNAL]';
  ERR_USAGE            = '[ERR_USAGE]';
  WARN_SKIP            = 'WARN skip';
  WARN_TASK_REUSE      = 'WARN reuse';

  { 解析命令行, ParamBase=1 跳过 ParamStr(0) }
function ParseScanCliArgs(ParamBase: Integer = 1): TScanCliArgs;
function ParseScanCliArgsFromArray(const Args: TArray<string>): TScanCliArgs;

  { 把 Windows 反斜杠路径规范化为正斜杠绝对路径 — 规格 §3.3 path 约定 }
function NormalizePathToForwardSlash(const APath: string): string;

  { TDateTime → ISO-8601 UTC Z 结尾字符串 }
function DateTimeToISO8601UTC(AValue: TDateTime): string;

  { 输出一条变更：stdout 或 --output 文件。每次 Flush（规格 §5 约束#2）。
    AOut 为 nil 时写 stdout。返回是否成功 }
function WriteChange(const AChange: TScanChange; AOut: TStreamWriter): Boolean;

  { 输出 stderr 一行并 Flush }
procedure WriteStderr(const ALine: string);

implementation

{ ---- TScanChange.ToJsonLine ---- }

function EscapeJsonString(const S: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    case Ch of
      '"':  Result := Result + '\"';
      '\':  Result := Result + '\\';
      #8:   Result := Result + '\b';
      #9:   Result := Result + '\t';
      #10:  Result := Result + '\n';
      #13:  Result := Result + '\r';
      #12:  Result := Result + '\f';
    else
      if (Ord(Ch) < 32) then
        Result := Result + '\u' + IntToHex(Ord(Ch), 4)
      else
        Result := Result + Ch;
    end;
  end;
end;

function TScanChange.ToJsonLine: string;
var
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create(256);
  try
    SB.Append('{"path":"').Append(EscapeJsonString(Path)).Append('"');
    SB.Append(',"action":"').Append(Action).Append('"');
    if Action <> 'deleted' then
    begin
      SB.Append(',"size":').Append(Size);
      if MtimeUTC <> '' then
        SB.Append(',"mtime":"').Append(MtimeUTC).Append('"')
      else
        SB.Append(',"mtime":null');
      if Hash <> '' then
        SB.Append(',"hash":"').Append(EscapeJsonString(Hash)).Append('"')
      else
        SB.Append(',"hash":null');
    end;
    if (Action = 'renamed') and (FromPath <> '') then
      SB.Append(',"from":"').Append(EscapeJsonString(FromPath)).Append('"');
    SB.Append('}');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

{ ---- 路径与时间工具 ---- }

function NormalizePathToForwardSlash(const APath: string): string;
var
  Full: string;
begin
  Full := TPath.GetFullPath(APath);   // resolve ..  与相对→绝对
  Result := StringReplace(Full, '\', '/', [rfReplaceAll]);
end;

function DateTimeToISO8601UTC(AValue: TDateTime): string;
{ 转换为 UTC ISO-8601，Z 结尾，如 2026-07-22T14:30:00Z }
var
  Year, Month, Day, Hour, Min, Sec, MSec: Word;
  LocalOffsetMins: Integer;
  UT: TDateTime;
begin
  LocalOffsetMins := -TTimeZone.Local.UtcOffset.Minutes; // 本地→UTC 分钟偏移
  UT := AValue - (LocalOffsetMins / MinsPerDay);
  DecodeDateTime(UT, Year, Month, Day, Hour, Min, Sec, MSec);
  Result := Format('%.4d-%.2d-%.2dT%.2d:%.2d:%.2dZ', [Year, Month, Day, Hour, Min, Sec]);
end;

{ ---- 参数解析 ---- }

function NextParam(var Idx: Integer; const Args: TArray<string>): string;
begin
  Inc(Idx);
  if Idx <= High(Args) then
    Result := Args[Idx]
  else
    Result := '';
end;

function ParseScanCliArgsFromArray(const Args: TArray<string>): TScanCliArgs;
var
  I: Integer;
  Total: Integer;
  Key, Val: string;
  Includes, Excludes: TList<string>;
begin
  Result.Command := scNone;
  Result.Root := '';
  Result.TaskID := '';
  Result.Mode := smMtime;
  Result.OutputFile := '';
  SetLength(Result.IncludeGlobs, 0);
  SetLength(Result.ExcludeGlobs, 0);
  Result.PolicyFile := '';
  Result.DataDir := '';
  Result.NoDefaultExcludes := False;
  Result.ExitCodeOnChanges := False;
  Result.NoSync := True;  // 规格 §4.1：默认开，扫描只出清单不触发复制
  Result.HelpRequested := False;
  Result.VersionRequested := False;

  Total := High(Args);
  if Total < 0 then Exit;

  Includes := TList<string>.Create;
  Excludes := TList<string>.Create;
  try
    I := 0;
    while I <= Total do
    begin
      Key := Args[I];
      if (Key = 'scan-snapshot') and (Result.Command = scNone) then
        Result.Command := scScanSnapshot
      else if (Key = 'full-snapshot') and (Result.Command = scNone) then
        Result.Command := scFullSnapshot
      else if (Key = 'status') and (Result.Command = scNone) then
        Result.Command := scStatus
      else if Key = '--root' then
        Result.Root := NextParam(I, Args)
      else if Key = '--task-id' then
        Result.TaskID := NextParam(I, Args)
      else if Key = '--mode' then
      begin
        Val := NextParam(I, Args);
        if SameText(Val, 'hash') then Result.Mode := smHash
        else Result.Mode := smMtime;
      end
      else if Key = '--output' then
        Result.OutputFile := NextParam(I, Args)
      else if Key = '--include' then
        Includes.Add(NextParam(I, Args))
      else if Key = '--exclude' then
        Excludes.Add(NextParam(I, Args))
      else if Key = '--policy' then
        Result.PolicyFile := NextParam(I, Args)
      else if Key = '--data-dir' then
        Result.DataDir := NextParam(I, Args)
      else if Key = '--no-default-excludes' then
        Result.NoDefaultExcludes := True
      else if Key = '--exit-code' then
      begin
        Val := NextParam(I, Args);
        Result.ExitCodeOnChanges := SameText(Val, 'on-changes');
      end
      else if Key = '--no-sync' then
        Result.NoSync := True   // 显式确认；默认已 True，规格不允许关
      else if (Key = '--help') or (Key = '-h') or (Key = '/?') then
      begin
        Result.Command := scNone;  // 留给 dpr 打 usage
        Result.HelpRequested := True;
      end
      else if Key = '--version' then
      begin
        Result.Command := scNone;  // 留给 dpr 打版本信息
        Result.VersionRequested := True;
      end;
      Inc(I);
    end;

    Result.IncludeGlobs := Includes.ToArray;
    Result.ExcludeGlobs := Excludes.ToArray;
  finally
    Includes.Free;
    Excludes.Free;
  end;
end;

function ParseScanCliArgs(ParamBase: Integer): TScanCliArgs;
var
  Args: TArray<string>;
  I: Integer;
begin
  if ParamCount < ParamBase then
  begin
    Result.Command := scNone;
    Result.Root := '';
    Result.TaskID := '';
    Result.Mode := smMtime;
    Result.OutputFile := '';
    SetLength(Result.IncludeGlobs, 0);
    SetLength(Result.ExcludeGlobs, 0);
    Result.PolicyFile := '';
    Result.DataDir := '';
    Result.NoDefaultExcludes := False;
    Result.ExitCodeOnChanges := False;
    Result.NoSync := True;
    Result.HelpRequested := False;
    Result.VersionRequested := False;
    Exit;
  end;

  SetLength(Args, ParamCount - ParamBase + 1);
  for I := ParamBase to ParamCount do
    Args[I - ParamBase] := ParamStr(I);

  Result := ParseScanCliArgsFromArray(Args);
end;

function TScanCliArgs.IsValid: Boolean;
begin
  // status 只需 task-id；其余需 root+task-id+已识别命令
  if Command = scNone then Exit(False);
  if Command = scStatus then Exit(TaskID <> '');
  Result := (Root <> '') and (TaskID <> '');
end;

function TScanCliArgs.RequiresInstanceLock: Boolean;
begin
  // 仅"会写 sync_tasks/file_states 的有效命令"才上单实例锁 (BCW-TD20260727-scope)
  // 修复前: dpr line 139 无条件上锁 -> --help/status缺参/bogus-cmd 撞前次残留
  //   僵尸实例持锁 -> rc=5 误报 "another Scan instance running"
  // 修复后: HelpRequested/scNone/IsValid=False 走"锁前 Halt"快通道, 不碰 mutex
  //   只剩 scan-snapshot/full-snapshot/status(有效) 这三条写库路径才上锁
  Result := IsValid and (Command in [scScanSnapshot, scFullSnapshot, scStatus]);
end;

{ ---- 输出 ---- }

function WriteChange(const AChange: TScanChange; AOut: TStreamWriter): Boolean;
var
  Line: string;
  S: TStreamWriter;
begin
  Result := False;
  Line := AChange.ToJsonLine;
  try
    if Assigned(AOut) then
      S := AOut
    else
      S := nil;
    if Assigned(S) then
    begin
      S.WriteLine(Line);
      S.Flush;
    end
    else
    begin
      WriteLn(Line);
      Flush(Output);   // 规格 §5 约束#2：stdout 必须可被外部进程捕获
    end;
    Result := True;
  except
    Result := False;
  end;
end;

procedure WriteStderr(const ALine: string);
begin
  Writeln(ErrOutput, ALine);
  Flush(ErrOutput);
end;

end.
