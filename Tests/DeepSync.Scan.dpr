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
  uScanCli in 'uScanCli.pas';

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
begin
  WriteLn('DeepSync.Scan.exe — incremental asset scanner (scan-only, no transfer)');
  WriteLn('');
  WriteLn('Usage:');
  WriteLn('  DeepSync.Scan.exe scan-snapshot --root <dir> --task-id <name> [options]');
  WriteLn('  DeepSync.Scan.exe full-snapshot --root <dir> --task-id <name> [options]');
  WriteLn('  DeepSync.Scan.exe status --task-id <name>');
  WriteLn('');
  WriteLn('Options:');
  WriteLn('  --mode mtime|hash      mtime: size+mtime(秒级,快); hash: 内容hash(准)');
  WriteLn('                         note: mtime mode may miss same-second same-size');
  WriteLn('                         content changes; use hash for content-level truth');
  WriteLn('  --output <file>       write JSONL to file instead of stdout');
  WriteLn('  --include <glob>      include pattern (repeatable)');
  WriteLn('  --exclude <glob>      exclude pattern (repeatable)');
  WriteLn('  --exit-code on-changes exit 1 if changes found, 0 if none');
  WriteLn('  --no-sync              scan only, never trigger copy (default, forced)');
  WriteLn('');
  WriteLn('Exit codes: 0=ok/no-change  1=has-changes  2=baseline-missing  3=task-not-found  4=root-invalid  5=internal');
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

{ ---- 主 ---- }
var
  Args: TScanCliArgs;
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

  // status 命令缺 task-id: 锁前 Halt (status 有效仍需锁, 因 FindOrCreateScanTask
  // 可能建任务行写 sync_tasks)
  if (Args.Command = scStatus) and (Args.TaskID = '') then
  begin
    PrintUsage;
    ExitCode := Ord(ecTaskNotFound);
    Halt(ExitCode);
  end;

  // 未知命令(scNone) 或 写库命令缺必填参数(IsValid=False): 锁前 Halt usage
  if (Args.Command = scNone) or ((Args.Command <> scStatus) and not Args.IsValid) then
  begin
    PrintUsage;
    ExitCode := Ord(ecTaskNotFound);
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

    RootPathDir := GetDeepBaseRootPath(False);
    EnsureDataDirectory(RootPathDir);

    try
      Logger.Targets := [ltFile];
      Logger.AsyncEnabled := False;
      Logger.SetLogFile(TPath.Combine(EnsureDataDirectory(RootPathDir), 'scan-cli.log'));
    except
    end;

    { DB 实例 (仿 uTaskManager:700: Create(DBPath) → Connect) }
    DB := TSyncDatabase.Create(TPath.Combine(EnsureDataDirectory(RootPathDir), 'deepsync.db'));
    try
      try
        if not DB.Connect then
        begin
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

      { root 规范化: 相对路径→绝对+正斜杠, 再进 DB source_path 与安全校验/UNIQUE 一致
        法源: docs/deepsync-scan-cli-spec.md §4.1
        根因修复: 此前 Args.Root 原样进 DB, 相对路径被 TPathSecurity 拒绝
        (SourcePathUnsafeFmt) 且与旧 task 撞 idx_sync_tasks_unique_local;
        引擎扫描根(绝对)与 DB存SourcePath(相对)不一致又致删除事件路径双前缀. }
      if (Args.Command <> scStatus) and (Args.Root <> '') then
        Args.Root := NormalizePathToForwardSlash(Args.Root);

      { root 校验 }
      if (Args.Command <> scStatus) and (Args.Root <> '') and not TDirectory.Exists(Args.Root) then
      begin
        WriteStderr(ERR_ROOT_INVALID + ' ' + Args.Root);
        ExitCode := Ord(ecRootInvalid);
        Halt(ExitCode);
      end;

      { 找/建 task }
      if not FindOrCreateScanTask(DB, Args.TaskID, Args.Root, (Args.Mode = smHash), TaskIDNum) then
      begin
        WriteStderr(ERR_TASK_NOT_FOUND + ' ' + Args.TaskID);
        ExitCode := Ord(ecTaskNotFound);
        Halt(ExitCode);
      end;

      { status 分支: 报告基线条目数 }
      if Args.Command = scStatus then
      begin
        WriteLn(Format('task=%s id=%d file_states=%d', [Args.TaskID, TaskIDNum, DB.GetFileStateCount(TaskIDNum)]));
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
        // Include/Exclude glob 可后续挂到 IgnoreRulesText; 本版先用任务级默认忽略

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

  Halt(ExitCode);
end.
