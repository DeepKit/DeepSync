unit TestAgentIPC;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture, Category('Subprocess')]
  TTestAgentIPC = class
  private
  public
    [Test, Category('Subprocess')]
    procedure AgentRespondsToPingInfoAndStop;

    [Test, Category('Subprocess')]
    procedure AgentSupportsLocalTaskWriteCommands;

    [Test, Category('Subprocess')]
    procedure AgentRealtimeLocalTaskLeavesPreparingState;

    [Test, Category('Subprocess')]
    procedure AgentSupportsCloudTaskWriteCommands;

    [Test, Category('Subprocess')]
    procedure AgentWarmupAndStartAllInOrderReturnQueuedStatus;

    [Test, Category('Subprocess')]
    procedure AgentHistoryListReturnsItemsAndCount;

    [Test, Category('Subprocess')]
    procedure AgentConflictsListStableIdAndResolveDequeues;

    [Test, Category('Subprocess')]
    procedure SpawnedProcess_EarlyExit_IsDetected;

    [Test, Category('Subprocess')]
    procedure WaitForEndpointReady_DetectsEarlyExit;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Generics.Collections,
  Winapi.Windows,
  uOmniIPC,
  uNamedPipeJsonTransport,
  uAgentSupervisor,
  uNewCloudTaskForm,
  uCloudStorageInterface;

type
  TChildProcess = record
    ProcessHandle: THandle;
    ThreadHandle: THandle;
    ProcessID: Cardinal;
    RootTxtPath: string;
    RootTxtOriginalContent: string;
    RootTxtHadOriginal: Boolean;
    ProcessRoot: string;
    CleanupProcessRoot: Boolean;
  end;

function BuildQuotedCommandLine(const AExePath: string): string;
begin
  Result := '"' + AExePath + '"';
end;

procedure RestoreChildProcessRoot(var AProcess: TChildProcess);
var
  BakPath: string;
begin
  try
    if Trim(AProcess.RootTxtPath) <> '' then
    begin
      if AProcess.RootTxtHadOriginal then
        TFile.WriteAllText(AProcess.RootTxtPath, AProcess.RootTxtOriginalContent, TEncoding.UTF8)
      else if TFile.Exists(AProcess.RootTxtPath) then
        TFile.Delete(AProcess.RootTxtPath);
      BakPath := AProcess.RootTxtPath + '.test-bak';
      if TFile.Exists(BakPath) then
        TFile.Delete(BakPath);
    end;
  except
  end;

  try
    if AProcess.CleanupProcessRoot and (Trim(AProcess.ProcessRoot) <> '') and
       TDirectory.Exists(AProcess.ProcessRoot) then
      TDirectory.Delete(AProcess.ProcessRoot, True);
  except
  end;

  AProcess.RootTxtPath := '';
  AProcess.RootTxtOriginalContent := '';
  AProcess.RootTxtHadOriginal := False;
  AProcess.ProcessRoot := '';
  AProcess.CleanupProcessRoot := False;
end;

procedure RestoreLeftoverRootTxtBackup(const AExePath: string);
var
  RootTxtPath, BakPath: string;
begin
  RootTxtPath := TPath.Combine(TPath.GetDirectoryName(AExePath), 'root.txt');
  BakPath := RootTxtPath + '.test-bak';
  if TFile.Exists(BakPath) then
  begin
    try
      TFile.Copy(BakPath, RootTxtPath, True);
      TFile.Delete(BakPath);
    except
    end;
  end;
end;

procedure ApplyChildProcessRoot(var AProcess: TChildProcess; const AExePath,
  ARootPath: string);
var
  EffectiveRoot: string;
  BakPath: string;
begin
  RestoreLeftoverRootTxtBackup(AExePath);

  EffectiveRoot := Trim(ARootPath);
  if EffectiveRoot = '' then
  begin
    EffectiveRoot := TPath.Combine(TPath.GetTempPath,
      'DeepSync-agent-test-root-' + TOmniIPC.NewRequestID);
    AProcess.CleanupProcessRoot := True;
  end
  else
    AProcess.CleanupProcessRoot := False;

  EffectiveRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(EffectiveRoot));
  ForceDirectories(EffectiveRoot);

  AProcess.ProcessRoot := ExcludeTrailingPathDelimiter(EffectiveRoot);
  AProcess.RootTxtPath := TPath.Combine(TPath.GetDirectoryName(AExePath), 'root.txt');
  AProcess.RootTxtHadOriginal := TFile.Exists(AProcess.RootTxtPath);
  if AProcess.RootTxtHadOriginal then
  begin
    AProcess.RootTxtOriginalContent := TFile.ReadAllText(AProcess.RootTxtPath, TEncoding.UTF8);
    BakPath := AProcess.RootTxtPath + '.test-bak';
    TFile.WriteAllText(BakPath, AProcess.RootTxtOriginalContent, TEncoding.UTF8);
  end
  else
    AProcess.RootTxtOriginalContent := '';
  TFile.WriteAllText(AProcess.RootTxtPath, EffectiveRoot, TEncoding.UTF8);
end;

function StartChildProcess(const AExePath: string;
  const ARootPath: string = ''): TChildProcess;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  CommandLine: string;
  WorkDir: string;
begin
  Result.ProcessHandle := 0;
  Result.ThreadHandle := 0;
  Result.ProcessID := 0;
  Result.RootTxtPath := '';
  Result.RootTxtOriginalContent := '';
  Result.RootTxtHadOriginal := False;
  Result.ProcessRoot := '';
  Result.CleanupProcessRoot := False;

  ApplyChildProcessRoot(Result, AExePath, ARootPath);

  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
  StartupInfo.wShowWindow := SW_HIDE;
  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);

  WorkDir := TPath.GetDirectoryName(AExePath);
  CommandLine := BuildQuotedCommandLine(AExePath);
  UniqueString(CommandLine);

  if not CreateProcess(nil, PChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, PChar(WorkDir), StartupInfo, ProcessInfo) then
  begin
    RestoreChildProcessRoot(Result);
    raise Exception.CreateFmt('CreateProcess failed: %s', [SysErrorMessage(GetLastError)]);
  end;

  Result.ProcessHandle := ProcessInfo.hProcess;
  Result.ThreadHandle := ProcessInfo.hThread;
  Result.ProcessID := ProcessInfo.dwProcessId;
end;

procedure CloseChildProcess(var AProcess: TChildProcess);
begin
  if AProcess.ThreadHandle <> 0 then
  begin
    CloseHandle(AProcess.ThreadHandle);
    AProcess.ThreadHandle := 0;
  end;
  if AProcess.ProcessHandle <> 0 then
  begin
    CloseHandle(AProcess.ProcessHandle);
    AProcess.ProcessHandle := 0;
  end;
  AProcess.ProcessID := 0;
  RestoreChildProcessRoot(AProcess);
end;

function CallPipeAndParse(const APipeName, AAction: string;
  APayload: TJSONObject = nil; ATimeoutMs: Cardinal = 5000): TJSONObject;
var
  ResponseJSON: string;
begin
  ResponseJSON := TNamedPipeJsonClient.Call(APipeName,
    TOmniIPC.BuildRequest(AAction, APayload), ATimeoutMs);
  if not TOmniIPC.TryParseObject(ResponseJSON, Result) then
    raise Exception.CreateFmt('Invalid JSON response for %s: %s', [AAction, ResponseJSON]);
end;

function TryPingEndpoint(const APipeName: string; ATimeoutMs: Cardinal = 150): Boolean;
var
  Response: TJSONObject;
begin
  Result := False;
  Response := nil;
  try
    try
      Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_PING, nil, ATimeoutMs);
      Result := Assigned(Response) and Response.GetValue<Boolean>('success', False);
    except
      on Exception do
        Result := False;
    end;
  finally
    Response.Free;
  end;
end;

/// <summary>
/// 等待管道就绪。子进程早退（单实例互斥体冲突、参数错误、启动即崩）时立刻
/// 判失败并带上退出码——继续等 10 秒只会得到一句"pipe did not become ready"，
/// 把真实原因埋掉。探测复用生产侧的 TOmniAgentSupervisor.HasProcessExitedEarly。
/// </summary>
function WaitForEndpointReady(const APipeName: string;
  const AProcess: TChildProcess; out AReason: string): Boolean;
var
  Attempt: Integer;
  Response: TJSONObject;
  ExitCode: Cardinal;
begin
  Result := False;
  AReason := 'endpoint never answered ping within 10s';
  for Attempt := 1 to 40 do
  begin
    // 先探子进程：已退出就不必再耗满 10 秒，且把退出码写进失败原因。
    if TOmniAgentSupervisor.HasProcessExitedEarly(AProcess.ProcessHandle, ExitCode) then
    begin
      AReason := Format('child process exited early with code %d (pid %d)',
        [ExitCode, AProcess.ProcessID]);
      Exit(False);
    end;
    Response := nil;
    try
      try
        Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_PING, nil, 1000);
        if Assigned(Response) and Response.GetValue<Boolean>('success', False) then
        begin
          AReason := '';
          Exit(True);
        end;
      except
        on Exception do
        begin
        end;
      end;
    finally
      Response.Free;
    end;
    Sleep(250);
  end;
end;

function WaitForAgentReady(const AProcess: TChildProcess; out AReason: string): Boolean;
begin
  Result := WaitForEndpointReady(OMNI_PIPE_AGENT_COMMAND, AProcess, AReason);
end;

function WaitForEndpointStopped(const APipeName: string;
  ATimeoutMs: Cardinal = 4000): Boolean;
var
  Deadline: UInt64;
begin
  Deadline := GetTickCount64 + ATimeoutMs;
  repeat
    if not TryPingEndpoint(APipeName, 100) then
      Exit(True);
    Sleep(100);
  until GetTickCount64 >= Deadline;
  Result := not TryPingEndpoint(APipeName, 100);
end;


procedure AssertProcessRespondsToPingInfoAndStop(const AExeName, APipeName,
  ARole: string);
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  WaitResult: Cardinal;
  ReadyReason: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), AExeName);
  Assert.IsTrue(TFile.Exists(ExePath), AExeName + ' must exist beside DeepSyncTests.exe');

  ProcessRef := StartChildProcess(ExePath);
  try
    Assert.IsTrue(WaitForEndpointReady(APipeName, ProcessRef, ReadyReason),
      ARole + ' pipe did not become ready: ' + ReadyReason);

    Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_PING);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'Ping should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Ping payload should exist');
      Assert.AreEqual('pong', TOmniIPC.GetString(Payload, 'reply', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_GET_INFO);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'get-info should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Info payload should exist');
      Assert.AreEqual(ARole, TOmniIPC.GetString(Payload, 'role', ''));
      Assert.IsTrue(Payload.GetValue<Integer>('pid', 0) > 0, 'pid should be positive');
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, ARole + ' should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

procedure TTestAgentIPC.AgentRespondsToPingInfoAndStop;
begin
  AssertProcessRespondsToPingInfoAndStop('DeepSync.Agent.exe',
    OMNI_PIPE_AGENT_COMMAND, 'agent');
end;


procedure TTestAgentIPC.AgentSupportsLocalTaskWriteCommands;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  TaskID: string;
  TempRoot: string;
  SourceDir: string;
  TargetDir: string;
  UpdatedName: string;
  Status: string;
  WaitResult: Cardinal;
  ReadyReason: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');

  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-ipc-' + TOmniIPC.NewRequestID);
  SourceDir := TPath.Combine(TempRoot, 'source');
  TargetDir := TPath.Combine(TempRoot, 'target');
  ForceDirectories(SourceDir);
  ForceDirectories(TargetDir);

  Response := nil;
  Payload := nil;
  RequestPayload := nil;
  ProcessRef := StartChildProcess(ExePath, TempRoot);
  TaskID := '';
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskName', 'IPC Local Task');
      RequestPayload.AddPair('sourcePath', SourceDir);
      RequestPayload.AddPair('targetPath', TargetDir);
      RequestPayload.AddPair('syncMode', TJSONNumber.Create(0));
      RequestPayload.AddPair('syncDirection', TJSONNumber.Create(0));
      RequestPayload.AddPair('fileCategory', TJSONNumber.Create(0));
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));

      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_ADD_LOCAL, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'add-local should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'add-local payload should exist');
      TaskID := TOmniIPC.GetString(Payload, 'id', '');
      Assert.IsTrue(TaskID <> '', 'add-local should return a task id');
      Assert.AreEqual('local', TOmniIPC.GetString(Payload, 'taskType', ''));
      Assert.AreEqual('IPC Local Task', TOmniIPC.GetString(Payload, 'name', ''));
    finally
      Response.Free;
    end;

    UpdatedName := 'IPC Local Task Updated';
    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskName', UpdatedName);
      RequestPayload.AddPair('sourcePath', SourceDir);
      RequestPayload.AddPair('targetPath', TargetDir);
      RequestPayload.AddPair('syncMode', TJSONNumber.Create(0));
      RequestPayload.AddPair('syncDirection', TJSONNumber.Create(0));
      RequestPayload.AddPair('fileCategory', TJSONNumber.Create(0));
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));

      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_UPDATE_LOCAL, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'update-local should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'update-local payload should exist');
      Assert.AreEqual(UpdatedName, TOmniIPC.GetString(Payload, 'name', ''));
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_START, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'task.start should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'task.start payload should exist');
      Assert.AreEqual('running', TOmniIPC.GetString(Payload, 'status', ''));
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_STOP, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'task.stop should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'task.stop payload should exist');
      Assert.AreEqual('paused', TOmniIPC.GetString(Payload, 'status', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_SYNCTHING_WARMUP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'syncthing.warmup should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'warmup payload should exist');
      Status := TOmniIPC.GetString(Payload, 'status', '');
      Assert.IsTrue((Status = 'queued') or (Status = 'coalesced'),
        'warmup status should be queued/coalesced, got: ' + Status);
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_DELETE, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'task.delete should succeed');
      TaskID := '';
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;

    // Allow R3_WARMUP_SHUTDOWN_WAIT_MS (5000) + R3_WORKER_START_ACK_MS (500) + teardown.
    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 10000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if TaskID <> '' then
    begin
      try
        Response := nil;
        RequestPayload := TJSONObject.Create;
        try
          RequestPayload.AddPair('taskId', TaskID);
          RequestPayload.AddPair('taskType', 'local');
          Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_DELETE, RequestPayload);
        finally
          RequestPayload.Free;
          Response.Free;
        end;
      except
      end;
    end;
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  Items: TJSONArray;
  Item: TJSONObject;
  TaskID: string;
  TempRoot: string;
  SourceDir: string;
  TargetDir: string;
  Deadline: UInt64;
  I: Integer;
  RuntimePhase: string;
  StatusText: string;
  WaitResult: Cardinal;
  ReadyReason: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');

  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-realtime-' + TOmniIPC.NewRequestID);
  SourceDir := TPath.Combine(TempRoot, 'source');
  TargetDir := TPath.Combine(TempRoot, 'target');
  ForceDirectories(SourceDir);
  ForceDirectories(TargetDir);
  TFile.WriteAllText(TPath.Combine(SourceDir, 'seed.txt'), 'realtime-seed');

  Response := nil;
  Payload := nil;
  RequestPayload := nil;
  ProcessRef := StartChildProcess(ExePath, TempRoot);
  TaskID := '';
  RuntimePhase := '';
  StatusText := '';
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskName', 'IPC Realtime Task');
      RequestPayload.AddPair('sourcePath', SourceDir);
      RequestPayload.AddPair('targetPath', TargetDir);
      RequestPayload.AddPair('syncMode', TJSONNumber.Create(1));
      RequestPayload.AddPair('syncDirection', TJSONNumber.Create(0));
      RequestPayload.AddPair('fileCategory', TJSONNumber.Create(0));
      RequestPayload.AddPair('enabled', TJSONBool.Create(True));

      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_ADD_LOCAL, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'add-local realtime should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'add-local realtime payload should exist');
      TaskID := TOmniIPC.GetString(Payload, 'id', '');
      Assert.IsTrue(TaskID <> '', 'add-local realtime should return a task id');
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_START, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'realtime task.start should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'realtime task.start payload should exist');
      Assert.AreEqual('running', TOmniIPC.GetString(Payload, 'status', ''));
      RuntimePhase := TOmniIPC.GetString(Payload, 'runtimePhase', '');
      Assert.IsTrue(
        SameText(RuntimePhase, 'preparing') or
        SameText(RuntimePhase, 'watching-and-scanning') or
        SameText(RuntimePhase, 'none'),
        'Unexpected realtime phase right after start: ' + RuntimePhase);
    finally
      Response.Free;
    end;

    Deadline := GetTickCount64 + 5000;
    repeat
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_LIST_LOCAL);
      try
        Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'task.list-local should succeed');
        Payload := Response.GetValue<TJSONObject>('payload');
        Assert.IsNotNull(Payload, 'task.list-local payload should exist');
        Items := Payload.GetValue<TJSONArray>('items');
        Assert.IsNotNull(Items, 'task.list-local items should exist');

        RuntimePhase := '';
        StatusText := '';
        for I := 0 to Items.Count - 1 do
        begin
          Item := Items.Items[I] as TJSONObject;
          if SameText(TOmniIPC.GetString(Item, 'id', ''), TaskID) then
          begin
            RuntimePhase := TOmniIPC.GetString(Item, 'runtimePhase', '');
            StatusText := TOmniIPC.GetString(Item, 'status', '');
            Break;
          end;
        end;
      finally
        Response.Free;
      end;

      if SameText(StatusText, 'running') and (not SameText(RuntimePhase, 'preparing')) then
        Break;

      Sleep(100);
    until GetTickCount64 >= Deadline;

    Assert.AreEqual('running', StatusText,
      'Realtime task should still be running after initial startup');
    Assert.IsFalse(SameText(RuntimePhase, 'preparing'),
      'Realtime task should leave preparing state inside the agent');
    Assert.IsTrue(SameText(RuntimePhase, 'watching-and-scanning') or SameText(RuntimePhase, 'none'),
      'Realtime task should advance to watching-and-scanning or none, actual=' + RuntimePhase);

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_STOP, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'realtime task.stop should succeed');
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'local');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_DELETE, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'realtime task.delete should succeed');
      TaskID := '';
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if TaskID <> '' then
    begin
      try
        Response := nil;
        RequestPayload := TJSONObject.Create;
        try
          RequestPayload.AddPair('taskId', TaskID);
          RequestPayload.AddPair('taskType', 'local');
          Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_DELETE, RequestPayload);
        finally
          RequestPayload.Free;
          Response.Free;
        end;
      except
      end;
    end;
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.AgentSupportsCloudTaskWriteCommands;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  TaskID: string;
  TempRoot: string;
  LocalDir: string;
  UpdatedName: string;
  WaitResult: Cardinal;
  ReadyReason: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');

  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-cloud-ipc-' + TOmniIPC.NewRequestID);
  LocalDir := TPath.Combine(TempRoot, 'local');
  ForceDirectories(LocalDir);

  Response := nil;
  Payload := nil;
  RequestPayload := nil;
  ProcessRef := StartChildProcess(ExePath);
  TaskID := '';
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskName', 'Free S3 Task');
      RequestPayload.AddPair('storageType', 's3');
      RequestPayload.AddPair('localPath', LocalDir);
      RequestPayload.AddPair('remoteBucketOrDrive', 'free-bucket');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
        OMNI_IPC_ACTION_TASK_ADD_CLOUD, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'Free edition must reject S3 creation at the IPC boundary');
      Assert.IsTrue(Pos('Professional', TOmniIPC.GetString(Response, 'error', '')) > 0,
        'S3 rejection must explain the required edition');
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskName', 'IPC Cloud Task');
      RequestPayload.AddPair('storageType', 'webdav');
      RequestPayload.AddPair('localPath', LocalDir);
      RequestPayload.AddPair('remoteBucketOrDrive', 'ipc-bucket');
      RequestPayload.AddPair('remotePath', 'initial-prefix');
      RequestPayload.AddPair('remoteFolderId', '');
      RequestPayload.AddPair('direction', 'upload');
      RequestPayload.AddPair('conflictStrategy', 'newer-wins');
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));

      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_ADD_CLOUD, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'add-cloud should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'add-cloud payload should exist');
      TaskID := TOmniIPC.GetString(Payload, 'id', '');
      Assert.IsTrue(TaskID <> '', 'add-cloud should return a task id');
      Assert.AreEqual('cloud', TOmniIPC.GetString(Payload, 'taskType', ''));
      Assert.AreEqual('IPC Cloud Task', TOmniIPC.GetString(Payload, 'name', ''));
      Assert.AreEqual('webdav', TOmniIPC.GetString(Payload, 'storageType', ''));
      Assert.AreEqual('ipc-bucket', TOmniIPC.GetString(Payload, 'remoteBucketOrDrive', ''));
    finally
      Response.Free;
    end;

    UpdatedName := 'IPC Cloud Task Updated';
    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskName', UpdatedName);
      RequestPayload.AddPair('storageType', 'webdav');
      RequestPayload.AddPair('localPath', LocalDir);
      RequestPayload.AddPair('remoteBucketOrDrive', 'ipc-bucket');
      RequestPayload.AddPair('remotePath', 'updated-prefix');
      RequestPayload.AddPair('remoteFolderId', '');
      RequestPayload.AddPair('direction', 'two-way');
      RequestPayload.AddPair('conflictStrategy', 'manual');
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));

      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_UPDATE_CLOUD, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'update-cloud should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'update-cloud payload should exist');
      Assert.AreEqual(UpdatedName, TOmniIPC.GetString(Payload, 'name', ''));
      Assert.AreEqual('updated-prefix', TOmniIPC.GetString(Payload, 'remotePath', ''));
      Assert.AreEqual('two-way', TOmniIPC.GetString(Payload, 'direction', ''));
      Assert.AreEqual('manual', TOmniIPC.GetString(Payload, 'conflictStrategy', ''));
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskType', 'cloud');
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_DELETE, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'task.delete cloud should succeed');
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.AgentWarmupAndStartAllInOrderReturnQueuedStatus;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  Status: string;
  WaitResult: Cardinal;
  ReadyReason: string;
  TempRoot: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');
  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-ipc-' + TOmniIPC.NewRequestID);
  ForceDirectories(TempRoot);
  ProcessRef := StartChildProcess(ExePath, TempRoot);
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_SYNCTHING_WARMUP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'warmup should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'warmup payload should exist');
      Status := TOmniIPC.GetString(Payload, 'status', '');
      Assert.IsTrue((Status = 'queued') or (Status = 'coalesced'),
        'warmup status should be queued/coalesced, got: ' + Status);
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
      OMNI_IPC_ACTION_TASK_START_ALL_IN_ORDER);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'start-all-in-order should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'start-all-in-order payload should exist');
      Status := TOmniIPC.GetString(Payload, 'status', '');
      Assert.IsTrue((Status = 'queued') or (Status = 'coalesced'),
        'start-all-in-order status should be queued/coalesced, got: ' + Status);
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;
    // Allow R3_WARMUP_SHUTDOWN_WAIT_MS (5000) + R3_WORKER_START_ACK_MS (500) + teardown.
    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 10000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.AgentHistoryListReturnsItemsAndCount;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  RequestPayload: TJSONObject;
  WaitResult: Cardinal;
  ReadyReason: string;
  TempRoot: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');

  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-ipc-' + TOmniIPC.NewRequestID);
  ForceDirectories(TempRoot);
  ProcessRef := StartChildProcess(ExePath, TempRoot);
  Response := nil;
  RequestPayload := nil;
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    // 空库返回 items 数组与 count 数字，字段契约必须齐备；UI 据此走 IPC 而非裸 SQL。
    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TJSONNumber.Create(0));
      RequestPayload.AddPair('limit', TJSONNumber.Create(5));
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
        OMNI_IPC_ACTION_HISTORY_LIST, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'history.list should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'history.list payload should exist');
      Items := Payload.GetValue<TJSONArray>('items');
      Assert.IsNotNull(Items, 'history.list payload should carry items array');
      Assert.AreEqual<Integer>(Items.Count, Payload.GetValue<Integer>('count', -1),
        'history.list count must match items length');
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;
    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.AgentConflictsListStableIdAndResolveDequeues;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  RequestPayload: TJSONObject;
  WaitResult: Cardinal;
  ReadyReason: string;
  TempRoot: string;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.Agent.exe must exist beside DeepSyncTests.exe');

  TempRoot := TPath.Combine(TPath.GetTempPath, 'DeepSync-agent-ipc-' + TOmniIPC.NewRequestID);
  ForceDirectories(TempRoot);
  ProcessRef := StartChildProcess(ExePath, TempRoot);
  Response := nil;
  RequestPayload := nil;
  try
    Assert.IsTrue(WaitForAgentReady(ProcessRef, ReadyReason),
      'Agent pipe did not become ready: ' + ReadyReason);

    // 空队列的列表契约：items 数组 + count 数字，供 UI 按稳定 conflictId 回传裁决。
    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
      OMNI_IPC_ACTION_CONFLICTS_LIST);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'conflicts.list should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'conflicts.list payload should exist');
      Items := Payload.GetValue<TJSONArray>('items');
      Assert.IsNotNull(Items, 'conflicts.list payload should carry items array');
      Assert.AreEqual<Integer>(Items.Count, Payload.GetValue<Integer>('count', -1),
        'conflicts.list count must match items length');
    finally
      Response.Free;
    end;

    // 无 payload 的裁决必须被拒，防止 UI 误提交空决策抹掉待决项。
    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
      OMNI_IPC_ACTION_CONFLICTS_RESOLVE);
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'conflicts.resolve without payload should fail');
    finally
      Response.Free;
    end;

    // 非法稳定 ID/决议必须被拒（队列为空，任何 ID 都无法命中）。
    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('conflictId', 'missing-conflict');
      RequestPayload.AddPair('resolution', TJSONNumber.Create(0));
      RequestPayload.AddPair('applyToAll', TJSONBool.Create(False));
      Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND,
        OMNI_IPC_ACTION_CONFLICTS_RESOLVE, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'conflicts.resolve on empty queue should fail (unknown stable ID)');
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'stop should succeed');
    finally
      Response.Free;
    end;
    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult, 'Agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
    if TDirectory.Exists(TempRoot) then
      TDirectory.Delete(TempRoot, True);
  end;
end;

procedure TTestAgentIPC.SpawnedProcess_EarlyExit_IsDetected;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  CommandLine: string;
  ExitCode: Cardinal;
begin
  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);
  CommandLine := 'cmd.exe /c exit /b 7';
  UniqueString(CommandLine);
  Assert.IsTrue(CreateProcess(nil, PChar(CommandLine), nil, nil, False,
    CREATE_NO_WINDOW, nil, nil, StartupInfo, ProcessInfo),
    'Child process should start');
  try
    Assert.IsTrue(WaitForSingleObject(ProcessInfo.hProcess, 5000) = WAIT_OBJECT_0,
      'Child process should exit');
    Assert.IsTrue(TOmniAgentSupervisor.HasProcessExitedEarly(
      ProcessInfo.hProcess, ExitCode), 'Early exit must be detected');
    Assert.AreEqual(7, Integer(ExitCode), 'Exit code should be propagated');
  finally
    CloseHandle(ProcessInfo.hThread);
    CloseHandle(ProcessInfo.hProcess);
  end;
end;

procedure TTestAgentIPC.WaitForEndpointReady_DetectsEarlyExit;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  Child: TChildProcess;
  CommandLine: string;
  ReadyReason: string;
  StartedAt: UInt64;
  ElapsedMs: UInt64;
begin
  // WO-002 R6 返工：只测 HasProcessExitedEarly 这个纯函数不够——必须证明
  // WaitForEndpointReady 真的调了它。否则子进程早退时仍然干等 10 秒，
  // 报出来的还是那句无信息的 "pipe did not become ready"。
  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
  StartupInfo.wShowWindow := SW_HIDE;
  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);
  CommandLine := 'cmd.exe /c exit /b 7';
  UniqueString(CommandLine);
  Assert.IsTrue(CreateProcess(nil, PChar(CommandLine), nil, nil, False,
    CREATE_NO_WINDOW, nil, nil, StartupInfo, ProcessInfo),
    'Child process should start');

  // 手工装一个 TChildProcess：这条用例只关心等待逻辑，不需要 root.txt 重定向。
  Child.ProcessHandle := ProcessInfo.hProcess;
  Child.ThreadHandle := ProcessInfo.hThread;
  Child.ProcessID := ProcessInfo.dwProcessId;
  Child.RootTxtPath := '';
  Child.RootTxtOriginalContent := '';
  Child.RootTxtHadOriginal := False;
  Child.ProcessRoot := '';
  Child.CleanupProcessRoot := False;
  try
    StartedAt := GetTickCount64;
    Assert.IsFalse(
      WaitForEndpointReady('\\.\pipe\DeepSyncTests.NoSuchEndpoint', Child, ReadyReason),
      'An endpoint whose child process already exited must not be reported ready');
    ElapsedMs := GetTickCount64 - StartedAt;
    Assert.IsTrue(ElapsedMs < 5000,
      Format('Early exit must be detected without burning the full 10s window, ' +
        'took %d ms', [ElapsedMs]));
    Assert.IsTrue(Pos('exited early', ReadyReason) > 0,
      'Failure reason must name the early exit, got: ' + ReadyReason);
  finally
    CloseChildProcess(Child);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestAgentIPC);
end.
