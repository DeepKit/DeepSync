program DeepSync_Scan;

{
  DeepSync.Scan.exe — 增量资产扫描 CLI (只扫描不传输)
  法源: docs/deepsync-scan-cli-spec.md v1.0 (expert-review 定稿)
  决策: 2026-07-23 多模型会议 B/B/B — 放 tests/、ScanOnly 方法、name 前缀 scan::

  供 BetterCiv asset_tree.py 子进程调用。绝不触发文件复制。
  console exe (APPTYPE CONSOLE), 单实例 mutex, 一次性执行 Halt。
  裸 WriteLn 经 NEG-DELPHI-GUI-001 豁免 (console exe)。
}

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.Manager,
  DeepBase.Persistence.Manager.FireDAC,
  DeepBase.AIErrorHandler.Bootstrap,
  uLogger in '..\src\core\uLogger.pas',
  uStoragePaths in '..\src\core\uStoragePaths.pas',
  uSyncDatabase in '..\src\core\uSyncDatabase.pas',
  uFileScanner in '..\src\core\uFileScanner.pas',
  uFileHasher in '..\src\core\uFileHasher.pas',
  uSyncEngine in '..\src\core\uSyncEngine.pas',
  uScanPolicy in '..\src\core\uScanPolicy.pas',
  uScanCli in 'uScanCli.pas';

{ R4: 构建注入的版本信息 — scan\build_scan.bat / scan\build_scan_release.bat
  在编译前生成 scan\bin\ScanVersion.inc（-I 指向该目录）。文件缺失即编译失败，
  属于"唯一构建入口"的预期约束，勿在 IDE 里直接构建。 }
{$I ScanVersion.inc}

{ ---- 单实例 mutex (仿 DeepSync.Agent.dpr) ---- }
var
  InstanceMutex: THandle = 0;

function TryAcquireSingleInstance: Boolean;
begin
  InstanceMutex := CreateMutex(nil, True, 'DeepSync_Scan_SingleInstance_Mutex');
  Result := (InstanceMutex <> 0) and (GetLastError <> ERROR_ALREADY_EXISTS);
  if not Result and (InstanceMutex <> 0) then
  begin
    CloseHandle(InstanceMutex);
    InstanceMutex := 0;
  end;
end;

procedure ReleaseSingleInstance;
begin
  if InstanceMutex <> 0 then
  begin
    ReleaseMutex(InstanceMutex);
    CloseHandle(InstanceMutex);
    InstanceMutex := 0;
  end;
end;

{ ---- 帮助 ---- }
procedure PrintUsage;
var
  P: string;
begin
  WriteLn('DeepSync.Scan.exe — incremental asset scanner (scan-only, no transfer)');
  WriteLn('');
  WriteLn('Usage:');
  WriteLn('  DeepSync.Scan.exe scan-snapshot --root <dir> --task-id <name> [options]');
  WriteLn('  DeepSync.Scan.exe full-snapshot --root <dir> --task-id <name> [options]');
  WriteLn('  DeepSync.Scan.exe status --task-id <name> [options]');
  WriteLn('');
  WriteLn('Options:');
  WriteLn('  --mode mtime|hash      mtime: size+mtime(秒级,快); hash: 内容hash(准)');
  WriteLn('                         note: mtime mode may miss same-second same-size');
  WriteLn('                         content changes; use hash for content-level truth');
  WriteLn('  --output <file>       write JSONL to file instead of stdout');
  WriteLn('  --include <glob>      include pattern (repeatable)');
  WriteLn('  --exclude <glob>      exclude pattern (repeatable)');
  WriteLn('  --policy <file>       scan policy YAML file (SSOT; default: config/scan-policy.yaml)');
  WriteLn('  --data-dir <dir>      directory for deepsync.db and logs (default: DeepBase');
  WriteLn('                         global root data dir — shared with DeepSync.Agent;');
  WriteLn('                         pass --data-dir explicitly to isolate test runs)');
  WriteLn('  --no-default-excludes disable built-in default exclude rules');
  WriteLn('  --exit-code on-changes exit 1 if changes found, 0 if none');
  WriteLn('  --no-sync              scan only, never trigger copy (default, forced)');
  WriteLn('  --version             print build version/config/path and exit');
  WriteLn('');
  WriteLn(Format('Built-in default excludes (%d rules):', [DEFAULT_EXCLUDE_COUNT]));
  for P in GetDefaultExcludePatterns do
    WriteLn('  ' + P);
  WriteLn('');
  WriteLn('Note on --task-id:');
  WriteLn('  Each root directory binds uniquely to a baseline task in the DB.');
  WriteLn('  --task-id serves as a logical label; reusing an existing root reuses its task.');
  WriteLn('');
  WriteLn('Exit codes: 0=ok/no-change  1=has-changes  2=baseline-missing  3=task-not-found  4=root-invalid  5=internal  6=bad-usage');
end;

{ ---- 找/建 scan 任务拿数值 task-id ---- }
function FindOrCreateScanTask(DB: TSyncDatabase; const AName, ASourcePath: string;
  AUseHash: Boolean; out ATaskID: Integer): Boolean;
var
  All: TArray<uSyncDatabase.TSyncTask>;
  T: uSyncDatabase.TSyncTask;       // DB 层 DTO (record), 非 uSyncEngine.TSyncTask
  NewTask: uSyncDatabase.TSyncTask;
  ScanName: string;
begin
  Result := False;
  ATaskID := 0;
  ScanName := 'scan::' + AName;
  try
    All := DB.GetAllSyncTasks;
    for T in All do
    begin
      if SameText(T.Name, ScanName) then
      begin
        ATaskID := T.TaskID;
        Result := True;
        Exit;
      end;
    end;

    // 缺陷E修复(BCW-TD20260725-defectE): 同本地目录只能绑一个 sync_task
    // (idx_sync_tasks_unique_local 按 source_path 唯一)。此前 name 不匹配即
    // 盲插新行 → source_path 撞 unique → except 吞 → 返 False → 上层 rc=3
    // ERR_TASK_NOT_FOUND, 表现为"换 --task-id 重跑同 root 必挂"(老板体感
    // "大目录不行": 大目录调试反复跑/换 id 最易触此撞库)。
    // 修复: name 未命中后, 按 source_path 找已有行复用其 task_id (符合
    // DeepBase "一目录一 task" 设计), 给 WARN_TASK_REUSE 告知用户实际
    // 复用了哪个底层 task, --task-id 降级为 name 标签而非定位主键。
    for T in All do
    begin
      if (T.SourcePath <> '') and SameText(T.SourcePath, ASourcePath) then
      begin
        ATaskID := T.TaskID;
        Result := True;
        WriteStderr(WARN_TASK_REUSE + ' root already bound to task id=' + IntToStr(T.TaskID) +
          ' (name=''' + T.Name + '''); reusing it, --task-id ''' + AName + ''' used as label only.');
        Exit;
      end;
    end;

    // 若 source path 为空（如 status 命令仅传 task-id 且未注册），不创建空记录
    if ASourcePath = '' then
    begin
      Result := False;
      Exit;
    end;

    // 新建: is_enabled=False 防同步引擎误拉起 (决策 D2-B 实现约束)
    // TSyncTask 此处为 DB record, 无 Create/Free, 直接填字段
    NewTask := Default(uSyncDatabase.TSyncTask);
    NewTask.Name := ScanName;
    NewTask.SourcePath := ASourcePath;
    NewTask.TargetPath := ASourcePath;  // scan 无目标, 占位同源
    NewTask.IsEnabled := False;         // 防 GetEnabledSyncTasks 拉起
    NewTask.UseHashComparison := AUseHash;
    ATaskID := DB.CreateSyncTask(NewTask);
    Result := ATaskID > 0;
  except
    on E: Exception do
    begin
      WriteStderr(ERR_INTERNAL + ' FindOrCreateScanTask: ' + E.Message);
      Result := False;
    end;
  end;
end;

function FormatGlobList(AList: TList<string>): string;
var
  I: Integer;
  SB: TStringBuilder;
begin
  if (AList = nil) or (AList.Count = 0) then
    Exit('[]');
  SB := TStringBuilder.Create;
  try
    SB.Append('[');
    for I := 0 to AList.Count - 1 do
    begin
      if I > 0 then
        SB.Append(', ');
      SB.Append(AList[I]);
    end;
    SB.Append(']');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

{ ---- 主 ---- }
var
  Args: TScanCliArgs;
  Policy: TScanPolicy;
  PolicyErr: string;
  FoundPolicyPath: string;
  EffectiveExcludes: TList<string>;
  EffectiveIncludes: TList<string>;
  ActualDataDir: string;
  P: string;
  UB: TDeepBaseManager;
  RootPathDir: string;
  DB: TSyncDatabase;
  Task: uSyncEngine.TSyncTask;   // 引擎层 class (含 ScanOnly); 非 uSyncDatabase record
  TaskIDNum: Integer;
  BaselineMissing: Boolean;
  ChangeCount: Integer;
  OutWriter: TStreamWriter;

begin
  ChangeCount := 0;
  OutWriter := nil;
  UB := nil;
  ExitCode := Ord(ecSuccess);

  { BCW-TD20260727-scope: 解析提前到锁之前, 让只读/无效命令走"不触锁"快通道
    修复前 line 139 无条件上 mutex -> --help/status缺参/bogus-cmd 撞前次残留
    僵尸实例持锁 -> rc=5 "another Scan instance running". 现只 RequiresInstanceLock
    (有效写库命令) 才上锁, Halt 路径不再碰 mutex. }

  Args := ParseScanCliArgs;

  // --help/-h/? : 打 usage 后干净退出 0 (CLI 惯例, 非错误) — 锁前, 不撞僵尸
  if Args.HelpRequested then
  begin
    PrintUsage;
    ExitCode := Ord(ecSuccess);
    Halt(ExitCode);
  end;

  // --version : 打构建版本信息后退出 0 (R4) — 锁前, 不撞僵尸
  if Args.VersionRequested then
  begin
    WriteLn('DeepSync.Scan.exe version=' + SCAN_VERSION_SEMVER +
      ' config=' + SCAN_VERSION_CONFIG + ' built=' + SCAN_VERSION_BUILT);
    WriteLn('path=' + TPath.GetFullPath(ParamStr(0)));
    ExitCode := Ord(ecSuccess);
    Halt(ExitCode);
  end;

  // --policy 校验与加载 (锁前 fail-closed, 不撞僵尸实例)
  if Args.PolicyFile <> '' then
  begin
    FoundPolicyPath := TPath.GetFullPath(Args.PolicyFile);
    if not TFile.Exists(FoundPolicyPath) then
    begin
      WriteStderr(ERR_USAGE + ' Policy file not found: ' + Args.PolicyFile);
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
    if not LoadScanPolicyFromFile(FoundPolicyPath, Policy, PolicyErr) then
    begin
      WriteStderr(ERR_USAGE + ' ' + PolicyErr);
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
  end
  else if TryFindDefaultPolicyFile(FoundPolicyPath) then
  begin
    if not LoadScanPolicyFromFile(FoundPolicyPath, Policy, PolicyErr) then
    begin
      WriteStderr(ERR_USAGE + ' ' + PolicyErr);
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
  end
  else
  begin
    FoundPolicyPath := '<builtin defaults>';
    Policy.SetDefaults;
  end;

  // 命令行 glob 模式校验 (锁前 fail-closed)
  for P in Args.IncludeGlobs do
  begin
    if not ValidateGlobPattern(P, PolicyErr) then
    begin
      WriteStderr(ERR_USAGE + ' Invalid --include pattern: ' + PolicyErr);
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
  end;
  for P in Args.ExcludeGlobs do
  begin
    if not ValidateGlobPattern(P, PolicyErr) then
    begin
      WriteStderr(ERR_USAGE + ' Invalid --exclude pattern: ' + PolicyErr);
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
  end;

  { R9(c)/T18: --data-dir 与 --root 相交 → fail-closed 拒绝.
    否则基线库自身会被当资产收进快照 (自产自扫), 且增量轮会把 db 写入
    误判为业务变更. 锁前拦, 不碰 mutex 不碰生产库. }
  if (Args.DataDir <> '') and (Args.Root <> '') then
  begin
    ActualDataDir := TPath.GetFullPath(Args.DataDir);
    RootPathDir := TPath.GetFullPath(Args.Root);
    if SameText(ActualDataDir, RootPathDir) or
       ActualDataDir.StartsWith(RootPathDir + TPath.DirectorySeparatorChar, True) or
       RootPathDir.StartsWith(ActualDataDir + TPath.DirectorySeparatorChar, True) then
    begin
      WriteStderr(ERR_USAGE + ' --data-dir and --root must not overlap (baseline db would scan itself)');
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;
  end;

  { root 规范化 + 校验前移到锁与 DB 连接之前 (P1 修复):
     此前根校验在 DB.Connect 之后, 环境异常(如建库失败)时任何入参错误都
     退化成 rc=5 的 "DB connect failed" 文案, 误导排查。现在非法 root 直接
     走规格既有退出码 4 (ecRootInvalid), 不碰 mutex 不碰库。 }
  if (Args.Command <> scStatus) and (Args.Root <> '') then
    Args.Root := NormalizePathToForwardSlash(Args.Root);

  if (Args.Command <> scStatus) and (Args.Root <> '') and not TDirectory.Exists(Args.Root) then
  begin
    WriteStderr(ERR_ROOT_INVALID + ' ' + Args.Root);
    ExitCode := Ord(ecRootInvalid);
    Halt(ExitCode);
  end;

  // 汇总有效过滤规则 (优先级: 出厂默认 -> 策略文件 -> 命令行叠加)
  EffectiveExcludes := TList<string>.Create;
  EffectiveIncludes := TList<string>.Create;
  try
    if Policy.UseDefaultExcludes and (not Args.NoDefaultExcludes) then
    begin
      for P in GetDefaultExcludePatterns do
        EffectiveExcludes.Add(P);
    end;
    for P in Policy.Excludes do
      if EffectiveExcludes.IndexOf(P) < 0 then
        EffectiveExcludes.Add(P);
    for P in Policy.Includes do
      if EffectiveIncludes.IndexOf(P) < 0 then
        EffectiveIncludes.Add(P);
    for P in Args.ExcludeGlobs do
      if EffectiveExcludes.IndexOf(P) < 0 then
        EffectiveExcludes.Add(P);
    for P in Args.IncludeGlobs do
      if EffectiveIncludes.IndexOf(P) < 0 then
        EffectiveIncludes.Add(P);

    // status 命令缺 task-id: 锁前 Halt (status 有效仍需锁, 因 FindOrCreateScanTask
    // 可能建任务行写 sync_tasks)
    if (Args.Command = scStatus) and (Args.TaskID = '') then
    begin
      PrintUsage;
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;

    // 未知命令(scNone) 或 写库命令缺必填参数(IsValid=False): 锁前 Halt usage
    if (Args.Command = scNone) or ((Args.Command <> scStatus) and not Args.IsValid) then
    begin
      PrintUsage;
      ExitCode := Ord(ecUsage);
      Halt(ExitCode);
    end;

    { 到此只剩 RequiresInstanceLock=True 的有效写库命令 (scan-snapshot/full-snapshot/
      status-with-taskid): 此时才上单实例锁串行化 DB 写. }
    if not TryAcquireSingleInstance then
    begin
      WriteStderr(ERR_INTERNAL + ' another Scan instance running');
      ExitCode := Ord(ecInternal);
      Halt(ExitCode);
    end;

    try
      { DeepBase 初始化 (仿 DeepSync.Agent.dpr) }
      UB := DeepBase.Manager.DeepBase;
      if not Assigned(UB) then
      begin
        WriteStderr(ERR_INTERNAL + ' DeepBase manager unavailable');
        ExitCode := Ord(ecInternal);
        Halt(ExitCode);
      end;
      if not UB.Initialize then
      begin
        WriteStderr(ERR_INTERNAL + ' DeepBase init failed: ' + UB.LastError);
        ExitCode := Ord(ecInternal);
        Halt(ExitCode);
      end;

      if Args.DataDir <> '' then
      begin
        ActualDataDir := TPath.GetFullPath(Args.DataDir);
        TDirectory.CreateDirectory(ActualDataDir);
      end
      else
      begin
        RootPathDir := GetDeepBaseRootPath(False);
        ActualDataDir := EnsureDataDirectory(RootPathDir);
      end;

      try
        Logger.Targets := [ltFile];
        Logger.AsyncEnabled := False;
        Logger.MinLevel := llDebug;
        Logger.SetLogFile(TPath.Combine(ActualDataDir, 'scan-cli.log'));
      except
      end;

      { DB 实例 (仿 uTaskManager:700: Create(DBPath) → Connect) }
      DB := TSyncDatabase.Create(TPath.Combine(ActualDataDir, 'deepsync.db'));
    try
      try
        if not DB.Connect then
        begin
          { P0 修复: Connect 内部 except 只返回 False, 真实原因在 LastConnectError
             (同时已写入 scan-cli.log)。此前只打笼统文案, 把"缺 DLL"/"入参错误"
             等一切问题都误导成同一句话。 }
          if DB.LastConnectError <> '' then
            WriteStderr(ERR_INTERNAL + ' DB connect failed: ' + DB.LastConnectError +
              ' [details: ' + TPath.Combine(ActualDataDir, 'scan-cli.log') + ']')
          else
            WriteStderr(ERR_INTERNAL + ' DB connect failed');
          ExitCode := Ord(ecInternal);
          Halt(ExitCode);
        end;
        // Connect 内部已 InitializeDatabase/CreateTables, 无需显式调 private 方法
      except
        on E: Exception do
        begin
          WriteStderr(ERR_INTERNAL + ' DB connect: ' + E.Message);
          ExitCode := Ord(ecInternal);
          Halt(ExitCode);
        end;
      end;

      { root 规范化/校验的完整 rationale 见主流程前段（锁前）的 P1 修复注释 }
      { root 规范化与 root 校验已前移到单实例锁与 DB 连接之前 (P1 修复) —
         非法 root 现在直接 rc=4，不再退化成 rc=5 的 DB connect failed 文案 }

      { 找/建 task }
      if not FindOrCreateScanTask(DB, Args.TaskID, Args.Root, (Args.Mode = smHash), TaskIDNum) then
      begin
        WriteStderr(ERR_TASK_NOT_FOUND + ' ' + Args.TaskID);
        ExitCode := Ord(ecTaskNotFound);
        Halt(ExitCode);
      end;

      { status 分支: 报告基线条目数与生效策略 }
      if Args.Command = scStatus then
      begin
        WriteLn(Format('task=%s id=%d file_states=%d', [Args.TaskID, TaskIDNum, DB.GetFileStateCount(TaskIDNum)]));
        WriteLn('db=' + TPath.GetFullPath(TPath.Combine(ActualDataDir, 'deepsync.db')));
        WriteLn('policy_source=' + FoundPolicyPath);
        if Policy.UseDefaultExcludes and (not Args.NoDefaultExcludes) then
          WriteLn('default_excludes=true')
        else
          WriteLn('default_excludes=false');
        WriteLn('default_exclude_rules=' + IntToStr(DEFAULT_EXCLUDE_COUNT));
        WriteLn('effective_excludes=' + FormatGlobList(EffectiveExcludes));
        WriteLn('effective_includes=' + FormatGlobList(EffectiveIncludes));
        Flush(Output);
        ExitCode := Ord(ecSuccess);
        Halt(ExitCode);
      end;

      { 装载完整 task 对象并配置扫描参数 (engine class, CreateWithDatabase+Load 按 TaskID 载) }
      Task := uSyncEngine.TSyncTask.CreateWithDatabase(DB);
      Task.TaskID := TaskIDNum;
      Task.Load;   // public: FTaskID>0 且 FDatabase assigned → LoadFromDatabase 填 SourcePath 等
      if (Task.SourcePath = '') then
      begin
        WriteStderr(ERR_TASK_NOT_FOUND + ' ' + Args.TaskID);
        ExitCode := Ord(ecTaskNotFound);
        Halt(ExitCode);
      end;
      try
        Task.Database := DB;          // 引擎内部访问
        Task.UseHashComparison := (Args.Mode = smHash);
        Task.IgnoreMasks := EffectiveExcludes.ToArray;
        Task.IncludeMasks := EffectiveIncludes.ToArray;

        { 输出 sink }
        if Args.OutputFile <> '' then
        begin
          OutWriter := TStreamWriter.Create(Args.OutputFile, False, TEncoding.UTF8);
          OutWriter.AutoFlush := True;
        end;

        BaselineMissing := False;
        Task.ScanOnly(
          Args.Command = scFullSnapshot,
          @BaselineMissing,
          procedure(const AAction, AAbsPath: string; ASize: Int64;
            AMtime: TDateTime; const AHash, AFromPath: string)
          var
            Ch: TScanChange;
          begin
            Ch.Path := NormalizePathToForwardSlash(AAbsPath);
            Ch.Action := AAction;
            Ch.Size := ASize;
            if (AAction <> 'deleted') and (AMtime <> 0) then
              Ch.MtimeUTC := DateTimeToISO8601UTC(AMtime)
            else
              Ch.MtimeUTC := '';
            Ch.Hash := AHash;
            Ch.FromPath := AFromPath;
            if not WriteChange(Ch, OutWriter) then
              WriteStderr(WARN_SKIP + ' ' + AAbsPath + ': write failed');
            Inc(ChangeCount);
          end);

        if BaselineMissing then
        begin
          WriteStderr(ERR_BASELINE_MISSING + ' run full-snapshot first for task ' + Args.TaskID);
          ExitCode := Ord(ecBaselineMissing);
        end
        else if Args.ExitCodeOnChanges and (ChangeCount > 0) then
          ExitCode := Ord(ecHasChanges)
        else
          ExitCode := Ord(ecSuccess);
      finally
        Task.Free;
      end;
    finally
      OutWriter.Free;
      DB.Free;
    end;
  except
    on E: Exception do
    begin
      WriteStderr(ERR_INTERNAL + ' ' + E.ClassName + ': ' + E.Message);
      ExitCode := Ord(ecInternal);
    end;
  end;

  try
    TLogger.ReleaseInstance;
  except
  end;
  try
    UB.Finalize;
  except
  end;
  ReleaseSingleInstance;
finally
  EffectiveExcludes.Free;
  EffectiveIncludes.Free;
end;

  Halt(ExitCode);
end.
