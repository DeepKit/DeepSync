unit TestAgentIPC;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture, Category('Subprocess')]
  TTestAgentIPC = class
  private
    FLastScreenViewerLog: string;
    procedure HandleScreenViewerLog(Sender: TObject; const Msg: string);
  public
    [Test, Category('Subprocess')]
    procedure AgentRespondsToPingInfoAndStop;

    [Test, Category('Subprocess')]
    procedure ScreenAgentRespondsToPingInfoAndStop;

    [Test, Category('Subprocess')]
    procedure ScreenAgentSupportsBroadcastStatusAndSettingCommands;

    [Test, Category('Subprocess')]
    procedure ScreenAgentSupportsViewerStatusAndControlCommands;

    [Test, Category('Subprocess')]
    procedure ScreenAgentSupportsViewerFrameQueryWhenIdle;

    [Test, Category('Subprocess')]
    procedure ScreenAgentLazyViewerStatusQueryDoesNotAutoStartProcess;

    [Test, Category('Subprocess')]
    procedure ScreenAgentLazyViewerFrameQueryDoesNotAutoStartProcess;

    [Test, Category('Subprocess')]
    procedure ScreenAgentLazyStatusQueryDoesNotAutoStartProcess;

    [Test, Category('Subprocess')]
    procedure ScreenAgentLazyEventPollDoesNotAutoStartProcess;

    [Test, Category('Subprocess')]
    procedure ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback;

    [Test, Category('Subprocess')]
    procedure AgentSupportsLocalTaskWriteCommands;

    [Test, Category('Subprocess')]
    procedure AgentRealtimeLocalTaskLeavesPreparingState;

    [Test, Category('Subprocess')]
    procedure AgentSupportsCloudTaskWriteCommands;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  Winapi.Windows,
  uOmniIPC,
  uNamedPipeJsonTransport,
  uAgentSupervisor,
  uScreenViewerForm,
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
  APayload: TJSONObject = nil; ATimeoutMs: Cardinal = 1000): TJSONObject;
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

function WaitForEndpointReady(const APipeName: string): Boolean;
var
  Attempt: Integer;
  Response: TJSONObject;
begin
  Result := False;
  for Attempt := 1 to 40 do
  begin
    Response := nil;
    try
      try
        Response := CallPipeAndParse(APipeName, OMNI_IPC_ACTION_PING);
        if Assigned(Response) and Response.GetValue<Boolean>('success', False) then
          Exit(True);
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

function WaitForAgentReady: Boolean;
begin
  Result := WaitForEndpointReady(OMNI_PIPE_AGENT_COMMAND);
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

procedure TTestAgentIPC.HandleScreenViewerLog(Sender: TObject; const Msg: string);
begin
  FLastScreenViewerLog := Msg;
end;

procedure AssertProcessRespondsToPingInfoAndStop(const AExeName, APipeName,
  ARole: string);
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), AExeName);
  Assert.IsTrue(TFile.Exists(ExePath), AExeName + ' must exist beside DeepSyncTests.exe');

  ProcessRef := StartChildProcess(ExePath);
  try
    Assert.IsTrue(WaitForEndpointReady(APipeName), ARole + ' pipe did not become ready');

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

procedure TTestAgentIPC.ScreenAgentRespondsToPingInfoAndStop;
begin
  AssertProcessRespondsToPingInfoAndStop('DeepSync.ScreenAgent.exe',
    OMNI_PIPE_SCREEN_COMMAND, 'screen-agent');
end;

procedure TTestAgentIPC.ScreenAgentSupportsBroadcastStatusAndSettingCommands;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.ScreenAgent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.ScreenAgent.exe must exist beside DeepSyncTests.exe');

  Response := nil;
  Payload := nil;
  RequestPayload := nil;
  ProcessRef := StartChildProcess(ExePath);
  try
    Assert.IsTrue(WaitForEndpointReady(OMNI_PIPE_SCREEN_COMMAND),
      'screen-agent pipe did not become ready');

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.broadcast.get-status should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.broadcast.get-status payload should exist');
      Assert.IsFalse(Payload.GetValue<Boolean>('running', True),
        'screen broadcast should be idle initially');
      Assert.AreEqual('fullscreen',
        TOmniIPC.GetString(Payload, 'captureSourceType', ''));
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('port', TJSONNumber.Create(9528));
      RequestPayload.AddPair('frameRate', TJSONNumber.Create(24));
      RequestPayload.AddPair('jpegQuality', TJSONNumber.Create(72));
      RequestPayload.AddPair('audioEnabled', TJSONBool.Create(False));
      RequestPayload.AddPair('cursorEnabled', TJSONBool.Create(False));
      RequestPayload.AddPair('captureSourceType', 'monitor');
      RequestPayload.AddPair('captureSourceValue', TJSONNumber.Create(1));
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
        OMNI_IPC_ACTION_SCREEN_BROADCAST_UPDATE_SETTINGS, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.broadcast.update-settings should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.broadcast.update-settings payload should exist');
      Assert.AreEqual(24, Payload.GetValue<Integer>('frameRate', 0));
      Assert.AreEqual(72, Payload.GetValue<Integer>('jpegQuality', 0));
      Assert.IsFalse(Payload.GetValue<Boolean>('audioEnabled', True));
      Assert.IsFalse(Payload.GetValue<Boolean>('cursorEnabled', True));
      Assert.AreEqual('monitor', TOmniIPC.GetString(Payload, 'captureSourceType', ''));
      Assert.AreEqual<Int64>(1, Payload.GetValue<Int64>('captureSourceValue', -1));
      Assert.IsFalse(Payload.GetValue<Boolean>('running', True),
        'screen broadcast should remain idle after settings update');
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.broadcast.get-status after update should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.broadcast.get-status payload after update should exist');
      Assert.AreEqual(24, Payload.GetValue<Integer>('frameRate', 0));
      Assert.AreEqual(72, Payload.GetValue<Integer>('jpegQuality', 0));
      Assert.AreEqual('monitor', TOmniIPC.GetString(Payload, 'captureSourceType', ''));
      Assert.AreEqual<Int64>(1, Payload.GetValue<Int64>('captureSourceValue', -1));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'screen sys.stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult,
      'screen-agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

procedure TTestAgentIPC.ScreenAgentSupportsViewerStatusAndControlCommands;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.ScreenAgent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.ScreenAgent.exe must exist beside DeepSyncTests.exe');

  Response := nil;
  Payload := nil;
  RequestPayload := nil;
  ProcessRef := StartChildProcess(ExePath);
  try
    Assert.IsTrue(WaitForEndpointReady(OMNI_PIPE_SCREEN_COMMAND),
      'screen-agent pipe did not become ready');

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_GET_STATUS);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.viewer.get-status should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.viewer.get-status payload should exist');
      Assert.IsFalse(Payload.GetValue<Boolean>('running', True),
        'screen viewer should be idle initially');
      Assert.IsFalse(Payload.GetValue<Boolean>('connected', True),
        'screen viewer should not be connected initially');
      Assert.AreEqual('', TOmniIPC.GetString(Payload, 'deviceId', ''));
      Assert.AreEqual(9528, Payload.GetValue<Integer>('port', 0));
    finally
      Response.Free;
    end;

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('deviceId', '');
      RequestPayload.AddPair('port', TJSONNumber.Create(9528));
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
        OMNI_IPC_ACTION_SCREEN_VIEWER_START, RequestPayload);
    finally
      RequestPayload.Free;
    end;
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'screen.viewer.start with empty deviceId should fail');
      Assert.AreEqual('screen viewer deviceId is required',
        TOmniIPC.GetString(Response, 'error', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.viewer.stop should succeed');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.viewer.stop payload should exist');
      Assert.IsFalse(Payload.GetValue<Boolean>('running', True),
        'screen viewer should remain idle after stop');
      Assert.IsFalse(Payload.GetValue<Boolean>('connected', True),
        'screen viewer should remain disconnected after stop');
      Assert.AreEqual('', TOmniIPC.GetString(Payload, 'deviceId', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'screen sys.stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult,
      'screen-agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

procedure TTestAgentIPC.ScreenAgentSupportsViewerFrameQueryWhenIdle;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.ScreenAgent.exe');
  Assert.IsTrue(TFile.Exists(ExePath), 'DeepSync.ScreenAgent.exe must exist beside DeepSyncTests.exe');

  Response := nil;
  Payload := nil;
  ProcessRef := StartChildProcess(ExePath);
  try
    Assert.IsTrue(WaitForEndpointReady(OMNI_PIPE_SCREEN_COMMAND),
      'screen-agent pipe did not become ready');

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_GET_FRAME);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'screen.viewer.get-frame should succeed while idle');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'screen.viewer.get-frame payload should exist');
      Assert.IsFalse(Payload.GetValue<Boolean>('running', True),
        'idle viewer frame query should report not running');
      Assert.IsFalse(Payload.GetValue<Boolean>('connected', True),
        'idle viewer frame query should report not connected');
      Assert.IsFalse(Payload.GetValue<Boolean>('hasFrame', True),
        'idle viewer frame query should not expose a frame');
      Assert.AreEqual<Int64>(0, Payload.GetValue<Int64>('frameSequence', -1));
      Assert.AreEqual<Int64>(0, Payload.GetValue<Int64>('cursorSequence', -1));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False), 'screen sys.stop should succeed');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    Assert.AreEqual<Cardinal>(WAIT_OBJECT_0, WaitResult,
      'screen-agent should exit after sys.stop');
  finally
    if (ProcessRef.ProcessHandle <> 0) and
       (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

procedure TTestAgentIPC.ScreenAgentLazyViewerStatusQueryDoesNotAutoStartProcess;
var
  Response: TJSONObject;
  Supervisor: TOmniAgentSupervisor;
  Status: TOmniScreenViewerStatus;
begin
  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 200);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped before lazy viewer status-query regression test');
  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'screen-agent pipe should be offline before lazy viewer status query');

  Supervisor := TOmniAgentSupervisor.Create;
  try
    Status := Default(TOmniScreenViewerStatus);
    Assert.IsFalse(Supervisor.TryGetScreenViewerStatusIfRunning(Status),
      'lazy screen viewer status query should not auto-start screen-agent');
    Assert.IsFalse(Status.Valid,
      'viewer status should remain invalid when screen-agent is not already running');
  finally
    Supervisor.Free;
  end;

  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'lazy screen viewer status query should not bring screen-agent online');
end;

procedure TTestAgentIPC.ScreenAgentLazyViewerFrameQueryDoesNotAutoStartProcess;
var
  Response: TJSONObject;
  Supervisor: TOmniAgentSupervisor;
  Frame: TOmniScreenViewerFrame;
begin
  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 200);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped before lazy viewer frame-query regression test');
  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'screen-agent pipe should be offline before lazy viewer frame query');

  Supervisor := TOmniAgentSupervisor.Create;
  try
    Frame := Default(TOmniScreenViewerFrame);
    Assert.IsFalse(Supervisor.TryGetScreenViewerFrameIfRunning('', 0, 0, Frame),
      'lazy screen viewer frame query should not auto-start screen-agent');
    Assert.IsFalse(Frame.Valid,
      'viewer frame should remain invalid when screen-agent is not already running');
  finally
    Supervisor.Free;
  end;

  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'lazy screen viewer frame query should not bring screen-agent online');
end;

procedure TTestAgentIPC.ScreenAgentLazyStatusQueryDoesNotAutoStartProcess;
var
  Response: TJSONObject;
  Supervisor: TOmniAgentSupervisor;
  Status: TOmniScreenBroadcastStatus;
begin
  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 200);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped before lazy status-query regression test');
  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'screen-agent pipe should be offline before lazy status query');

  Supervisor := TOmniAgentSupervisor.Create;
  try
    Status := Default(TOmniScreenBroadcastStatus);
    Assert.IsFalse(Supervisor.TryGetScreenBroadcastStatusIfRunning(Status),
      'lazy screen status query should not auto-start screen-agent');
    Assert.IsFalse(Status.Valid,
      'status should remain invalid when screen-agent is not already running');
  finally
    Supervisor.Free;
  end;

  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'lazy screen status query should not bring screen-agent online');
end;

procedure TTestAgentIPC.ScreenAgentLazyEventPollDoesNotAutoStartProcess;
var
  Response: TJSONObject;
  Supervisor: TOmniAgentSupervisor;
  Events: TArray<TOmniScreenAgentEvent>;
begin
  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 200);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped before lazy event-poll regression test');
  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'screen-agent pipe should be offline before lazy event poll');

  Supervisor := TOmniAgentSupervisor.Create;
  try
    SetLength(Events, 0);
    Assert.IsFalse(Supervisor.TryPollScreenEventsIfRunning(0, Events),
      'lazy screen event poll should not auto-start screen-agent');
    Assert.AreEqual(0, Integer(Length(Events)),
      'lazy screen event poll should return no events when screen-agent is offline');
  finally
    Supervisor.Free;
  end;

  Assert.IsFalse(TryPingEndpoint(OMNI_PIPE_SCREEN_COMMAND, 100),
    'lazy screen event poll should not bring screen-agent online');
end;

procedure TTestAgentIPC.ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback;
var
  Response: TJSONObject;
  Supervisor: TOmniAgentSupervisor;
  ViewerForm: TScreenViewerForm;
begin
  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 200);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped before viewer form error propagation test');

  FLastScreenViewerLog := '';
  Supervisor := TOmniAgentSupervisor.Create;
  ViewerForm := TScreenViewerForm.Create(nil);
  try
    ViewerForm.SetAgentSupervisor(Supervisor);
    ViewerForm.OnExternalLog := HandleScreenViewerLog;
    ViewerForm.ConnectToDevice('', 9528);

    Assert.AreEqual('screen viewer deviceId is required',
      ViewerForm.LblConnectionStatus.Text,
      'Viewer form should preserve the ScreenAgent start error when no local fallback is configured');
    Assert.AreEqual('screen viewer deviceId is required', FLastScreenViewerLog,
      'Viewer form should forward the ScreenAgent start error to the external log callback');
  finally
    ViewerForm.Free;
    Supervisor.Free;
  end;

  Response := nil;
  try
    try
      Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP, nil, 500);
    except
      on Exception do
      begin
      end;
    end;
  finally
    Response.Free;
  end;

  Assert.IsTrue(WaitForEndpointStopped(OMNI_PIPE_SCREEN_COMMAND),
    'screen-agent should be stopped after viewer form error propagation test');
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
  WaitResult: Cardinal;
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
    Assert.IsTrue(WaitForAgentReady, 'Agent pipe did not become ready');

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
    Assert.IsTrue(WaitForAgentReady, 'Agent pipe did not become ready');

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
    Assert.IsTrue(WaitForAgentReady, 'Agent pipe did not become ready');

    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskName', 'IPC Cloud Task');
      RequestPayload.AddPair('storageType', 's3');
      RequestPayload.AddPair('localPath', LocalDir);
      RequestPayload.AddPair('remoteBucketOrDrive', 'ipc-bucket');
      RequestPayload.AddPair('remotePath', 'initial-prefix');
      RequestPayload.AddPair('remoteFolderId', '');
      RequestPayload.AddPair('direction', 'upload');
      RequestPayload.AddPair('conflictStrategy', 'newer-wins');
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));
      RequestPayload.AddPair('s3AccessKey', 'ipc-ak');
      RequestPayload.AddPair('s3SecretKey', 'ipc-sk');
      RequestPayload.AddPair('s3Endpoint', 'https://s3.example.test');
      RequestPayload.AddPair('s3Region', 'us-east-1');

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
      Assert.AreEqual('s3', TOmniIPC.GetString(Payload, 'storageType', ''));
      Assert.AreEqual('ipc-bucket', TOmniIPC.GetString(Payload, 'remoteBucketOrDrive', ''));
    finally
      Response.Free;
    end;

    UpdatedName := 'IPC Cloud Task Updated';
    RequestPayload := TJSONObject.Create;
    try
      RequestPayload.AddPair('taskId', TaskID);
      RequestPayload.AddPair('taskName', UpdatedName);
      RequestPayload.AddPair('storageType', 's3');
      RequestPayload.AddPair('localPath', LocalDir);
      RequestPayload.AddPair('remoteBucketOrDrive', 'ipc-bucket');
      RequestPayload.AddPair('remotePath', 'updated-prefix');
      RequestPayload.AddPair('remoteFolderId', '');
      RequestPayload.AddPair('direction', 'two-way');
      RequestPayload.AddPair('conflictStrategy', 'manual');
      RequestPayload.AddPair('enabled', TJSONBool.Create(False));
      RequestPayload.AddPair('s3AccessKey', 'ipc-ak');
      RequestPayload.AddPair('s3SecretKey', 'ipc-sk');
      RequestPayload.AddPair('s3Endpoint', 'https://s3.example.test');
      RequestPayload.AddPair('s3Region', 'ap-southeast-1');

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

initialization
  TDUnitX.RegisterTestFixture(TTestAgentIPC);

end.
