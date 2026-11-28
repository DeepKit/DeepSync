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
  uAgentHost in 'src\agents\uAgentHost.pas',
  uOmniIPC in 'src\core\uOmniIPC.pas',
  uNamedPipeJsonTransport in 'src\core\uNamedPipeJsonTransport.pas',
  uStoragePaths in 'src\core\uStoragePaths.pas';

var
  Host: TAgentHost;
  RootPathDir: string;
  UB: TDeepBaseManager = nil;
  InstanceMutex: THandle = 0;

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

begin
  // Debug: Write to console immediately
  WriteLn('Agent: Program started');
  WriteLn('Agent: Current dir = ' + GetCurrentDir);
  WriteLn('Agent: Exe path = ' + ParamStr(0));

  InstallAIErrorHandler;
  WriteLn('Agent: AIErrorHandler installed');

  AutoFix.Install;
  WriteLn('Agent: AutoFix installed');

  AutoFix.RegisterScenario('smoke',
    procedure
    begin
      // smoke: verify AutoFix infrastructure is alive
    end);
  try
    try
      WriteLn('Agent: Initializing DeepBase...');
      UB := DeepBase.Manager.DeepBase;
      if not Assigned(UB) then
      begin
        WriteLn('Agent: DeepBase manager is unavailable');
        raise Exception.Create('DeepBase manager is unavailable');
      end;
      WriteLn('Agent: DeepBase manager obtained');

      if not UB.Initialize then
      begin
        WriteLn('Agent: DeepBase init failed: ' + UB.LastError);
        raise Exception.Create('DeepBase init failed: ' + UB.LastError);
      end;
      WriteLn('Agent: DeepBase initialized');

      RootPathDir := GetDeepBaseRootPath(False);
      WriteLn('Agent: Root path = ' + RootPathDir);
      EnsureDataDirectory(RootPathDir);
      WriteLn('Agent: Data directory ensured');

      WriteLn('Agent: Checking single instance for this data root...');
      if not TryAcquireSingleInstance(RootPathDir) then
      begin
        WriteLn('Agent: Another instance for this data root is already running, exiting');
        Exit;
      end;
      WriteLn('Agent: Data-root-scoped instance mutex acquired');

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

        while not Host.StopRequested do
        begin
          PumpQueuedCallbacks('MainLoop.CheckSynchronize');
          try
            Sleep(25);
          except
            on E: Exception do
              LogUnhandledAgentException(E, 'Sleep');
          end;
        end;

        AppendAgentRuntimeTrace('Loop exit: Host.StopRequested=True');
        PumpQueuedCallbacks('Before Host.Free');
      finally
        try
          Logger.LogInfo('AgentRuntime', 'Agent process stopping');
        except
        end;
        try
          Host.Free;
        except
          on E: Exception do
            LogUnhandledAgentException(E, 'Host.Free');
        end;
      end;
    finally
      try
        TLogger.ReleaseInstance;
      except
      end;
      try
        UB.Finalize;
      except
      end;
      ReleaseSingleInstance;
    end;
  except
    on E: Exception do
    begin
      LogUnhandledAgentException(E, 'Program');
      Halt(1);
    end;
  end;
end.
