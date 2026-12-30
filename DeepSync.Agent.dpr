program DeepSync_Agent;

{$APPTYPE CONSOLE}

{$R DeepSync.Agent.res}

uses
  DeepBase.AutoFix,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  FireDAC.Phys.SQLiteWrapper.Stat,
  DeepBase.Manager,
  DeepBase.Persistence.Manager.FireDAC,
  DeepBase.AIErrorHandler.Bootstrap,
  uLogger in 'src\core\uLogger.pas',
  uWindowsServiceHost in 'src\core\uWindowsServiceHost.pas',
  uAgentHostCodecs in 'src\agents\uAgentHostCodecs.pas',
  uAgentHost in 'src\agents\uAgentHost.pas',
  uOmniIPC in 'src\core\uOmniIPC.pas',
  uNamedPipeJsonTransport in 'src\core\uNamedPipeJsonTransport.pas',
  uStoragePaths in 'src\core\uStoragePaths.pas';

var
  Host: TAgentHost;
  RootPathDir: string;
  UB: TDeepBaseManager = nil;
  InstanceMutex: THandle = 0;

procedure Trace(const AMessage: string);
begin
  // 服务进程由 SCM 启动，没有控制台，WriteLn 会触发 EInOutError；
  // 服务态的可观测性由 agent-runtime.log 承担。
  if IsServiceContext then
    Exit;
  try
    WriteLn(AMessage);
  except
  end;
end;

function TryAcquireSingleInstance(const ADataRoot: string): Boolean;
var
  MutexName: string;
begin
  MutexName := BuildAgentMutexName(ADataRoot);
  InstanceMutex := CreateMutex(nil, True, PChar(MutexName));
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

procedure LogUnhandledAgentException(E: Exception; const AContext: string);
var
  LogPath: string;
  Line: string;
begin
  try
    Logger.LogError('AgentUnhandled', AContext + ': ' + E.ClassName + ': ' + E.Message);
  except
  end;

  try
    LogPath := TPath.Combine(TPath.GetTempPath, 'DeepSync_Agent_unhandled.log');
    Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' [' + AContext + '] ' +
      E.ClassName + ': ' + E.Message + sLineBreak;
    TFile.AppendAllText(LogPath, Line, TEncoding.UTF8);
  except
  end;
end;

procedure AppendAgentRuntimeTrace(const AMessage: string);
var
  LogPath: string;
  Line: string;
begin
  try
    LogPath := TPath.Combine(EnsureDataDirectory(RootPathDir), 'agent-runtime.log');
    Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' [TRACE] ' +
      AMessage + sLineBreak;
    TFile.AppendAllText(LogPath, Line, TEncoding.UTF8);
  except
  end;
end;

procedure PumpQueuedCallbacks(const AContext: string);
begin
  try
    CheckSynchronize(0);
  except
    on E: Exception do
      LogUnhandledAgentException(E, AContext);
  end;
end;

/// <summary>
/// 初始化 DeepBase、单实例互斥体、日志与 IPC 宿主。
/// 返回 False 表示同数据根已有实例在跑，调用方应静默结束进程。
/// </summary>
function InitializeAgent: Boolean;
begin
  Result := False;
  Trace('Agent: Program started');
  Trace('Agent: Current dir = ' + GetCurrentDir);
  Trace('Agent: Exe path = ' + ParamStr(0));

  InstallAIErrorHandler;
  Trace('Agent: AIErrorHandler installed');

  AutoFix.Install;
  Trace('Agent: AutoFix installed');

  AutoFix.RegisterScenario('smoke',
    procedure
    begin
      // smoke: verify AutoFix infrastructure is alive
    end);

  Trace('Agent: Initializing DeepBase...');
  UB := DeepBase.Manager.DeepBase;
  if not Assigned(UB) then
  begin
    Trace('Agent: DeepBase manager is unavailable');
    raise Exception.Create('DeepBase manager is unavailable');
  end;
  Trace('Agent: DeepBase manager obtained');

  if not UB.Initialize then
  begin
    Trace('Agent: DeepBase init failed: ' + UB.LastError);
    raise Exception.Create('DeepBase init failed: ' + UB.LastError);
  end;
  Trace('Agent: DeepBase initialized');

  RootPathDir := GetDeepBaseRootPath(False);
  Trace('Agent: Root path = ' + RootPathDir);
  EnsureDataDirectory(RootPathDir);
  Trace('Agent: Data directory ensured');

  Trace('Agent: Checking single instance for this data root...');
  if not TryAcquireSingleInstance(RootPathDir) then
  begin
    Trace('Agent: Another instance for this data root is already running, exiting');
    Exit;
  end;
  Trace('Agent: Data-root-scoped instance mutex acquired');

  try
    // Headless agent keeps logging simple and synchronous to avoid
    // UBLogger/main-thread interactions during IPC handling.
    Logger.Targets := [ltFile];
    Logger.AsyncEnabled := False;
    Logger.SetLogFile(TPath.Combine(EnsureDataDirectory(RootPathDir), 'agent-runtime.log'));
    Logger.LogInfo('AgentRuntime', 'Agent process starting');
  except
  end;

  AppendAgentRuntimeTrace('Before Host.Create');
  Host := TAgentHost.Create;
  try
    AppendAgentRuntimeTrace('Before Host.Start');
    Host.Start;
    AppendAgentRuntimeTrace('After Host.Start');
    PumpQueuedCallbacks('After Host.Start');
  except
    on E: Exception do
    begin
      LogUnhandledAgentException(E, 'Host.Start');
      raise;
    end;
  end;
  Result := True;
end;

/// <summary>
/// 主循环。AStopEvent 为 0 时只轮询 Host.StopRequested（控制台态语义）；
/// 非 0 时额外等待 SCM 停止/关机信号，服务停止不必依赖 IPC 的 sys.stop。
/// </summary>
procedure RunAgentLoop(const AStopEvent: THandle);
begin
  while not Host.StopRequested do
  begin
    PumpQueuedCallbacks('MainLoop.CheckSynchronize');
    if (AStopEvent <> 0) and
       (WaitForSingleObject(AStopEvent, 25) = WAIT_OBJECT_0) then
      Break;
    try
      Sleep(25);
    except
      on E: Exception do
        LogUnhandledAgentException(E, 'Sleep');
    end;
  end;
  AppendAgentRuntimeTrace('Loop exit: stop requested or service stop signalled');
  PumpQueuedCallbacks('Before Host.Free');
end;

procedure ShutdownAgent;
begin
  try
    Logger.LogInfo('AgentRuntime', 'Agent process stopping');
  except
  end;
  try
    if Assigned(Host) then
      Host.Free;
    Host := nil;
  except
    on E: Exception do
      LogUnhandledAgentException(E, 'Host.Free');
  end;
  try
    TLogger.ReleaseInstance;
  except
  end;
  try
    if Assigned(UB) then
      UB.Finalize;
  except
  end;
  ReleaseSingleInstance;
end;

procedure RunAgentWork(const AStopEvent: THandle; const AOnReady: TProc);
begin
  try
    if InitializeAgent then
    begin
      if Assigned(AOnReady) then
        AOnReady;
      RunAgentLoop(AStopEvent);
    end;
  finally
    ShutdownAgent;
  end;
end;

begin
  try
    if TryRunAsWindowsService(RunAgentWork) then
    begin
      // 服务宿主返回时所有工作体已收尾，直接退出即可。
      Halt(0);
    end;
    RunAgentWork(0, nil);
  except
    on E: Exception do
    begin
      LogUnhandledAgentException(E, 'Program');
      Halt(1);
    end;
  end;
end.
