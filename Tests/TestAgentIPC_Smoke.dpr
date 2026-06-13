program TestAgentIPC_Smoke;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  Winapi.Windows,
  DeepBase.AIErrorHandler.Bootstrap,
  uOmniIPC in '..\src\core\uOmniIPC.pas',
  uNamedPipeJsonTransport in '..\src\core\uNamedPipeJsonTransport.pas';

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

procedure RestoreChildProcessRoot(var AProcess: TChildProcess);
begin
  try
    if Trim(AProcess.RootTxtPath) <> '' then
    begin
      if AProcess.RootTxtHadOriginal then
        TFile.WriteAllText(AProcess.RootTxtPath, AProcess.RootTxtOriginalContent, TEncoding.UTF8)
      else if TFile.Exists(AProcess.RootTxtPath) then
        TFile.Delete(AProcess.RootTxtPath);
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

procedure ApplyChildProcessRoot(var AProcess: TChildProcess; const AExePath,
  ARootPath: string);
var
  EffectiveRoot: string;
begin
  EffectiveRoot := Trim(ARootPath);
  if EffectiveRoot = '' then
  begin
    EffectiveRoot := TPath.Combine(TPath.GetTempPath,
      'DeepSync-agent-smoke-root-' + TOmniIPC.NewRequestID);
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
    AProcess.RootTxtOriginalContent := TFile.ReadAllText(AProcess.RootTxtPath, TEncoding.UTF8)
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
  CommandLine := '"' + AExePath + '"';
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
  APayload: TJSONValue = nil): TJSONObject;
var
  ResponseJSON: string;
begin
  ResponseJSON := TNamedPipeJsonClient.Call(APipeName,
    TOmniIPC.BuildRequest(AAction, APayload), 1000);
  if not TOmniIPC.TryParseObject(ResponseJSON, Result) then
    raise Exception.CreateFmt('Invalid JSON response for %s: %s', [AAction, ResponseJSON]);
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

function WaitForScreenAgentReady: Boolean;
begin
  Result := WaitForEndpointReady(OMNI_PIPE_SCREEN_COMMAND);
end;

procedure RunScreenAgentSmoke;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  RequestPayload: TJSONObject;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.ScreenAgent.exe');
  if not TFile.Exists(ExePath) then
    raise Exception.Create('DeepSync.ScreenAgent.exe not found: ' + ExePath);

  ProcessRef := StartChildProcess(ExePath);
  try
    if not WaitForScreenAgentReady then
      raise Exception.Create('Screen agent pipe did not become ready');

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_PING);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen ping failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_PING role=', TOmniIPC.GetString(Payload, 'role', ''),
        ' reply=', TOmniIPC.GetString(Payload, 'reply', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_GET_INFO);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen get-info failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_INFO role=', TOmniIPC.GetString(Payload, 'role', ''),
        ' pid=', Payload.GetValue<Integer>('pid', 0),
        ' version=', TOmniIPC.GetString(Payload, 'version', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen broadcast get-status failed: ' +
          TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_BROADCAST_STATUS running=', Payload.GetValue<Boolean>('running', False),
        ' frameRate=', Payload.GetValue<Integer>('frameRate', 0),
        ' source=', TOmniIPC.GetString(Payload, 'captureSourceType', ''));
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
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen broadcast update-settings failed: ' +
          TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_BROADCAST_UPDATE running=', Payload.GetValue<Boolean>('running', False),
        ' frameRate=', Payload.GetValue<Integer>('frameRate', 0),
        ' jpegQuality=', Payload.GetValue<Integer>('jpegQuality', 0),
        ' source=', TOmniIPC.GetString(Payload, 'captureSourceType', ''),
        ' sourceValue=', Payload.GetValue<Int64>('captureSourceValue', -1));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_GET_STATUS);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen viewer get-status failed: ' +
          TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_VIEWER_STATUS running=', Payload.GetValue<Boolean>('running', False),
        ' connected=', Payload.GetValue<Boolean>('connected', False),
        ' deviceId=', TOmniIPC.GetString(Payload, 'deviceId', ''),
        ' port=', Payload.GetValue<Integer>('port', 0));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_GET_FRAME);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen viewer get-frame failed: ' +
          TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_VIEWER_FRAME running=', Payload.GetValue<Boolean>('running', False),
        ' connected=', Payload.GetValue<Boolean>('connected', False),
        ' hasFrame=', Payload.GetValue<Boolean>('hasFrame', False),
        ' frameSequence=', Payload.GetValue<Int64>('frameSequence', -1),
        ' cursorSequence=', Payload.GetValue<Int64>('cursorSequence', -1));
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
      if Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen viewer start with empty deviceId unexpectedly succeeded');
      Writeln('SCREEN_VIEWER_START_EMPTY success=false error=',
        TOmniIPC.GetString(Response, 'error', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND,
      OMNI_IPC_ACTION_SCREEN_VIEWER_STOP);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen viewer stop failed: ' +
          TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SCREEN_VIEWER_STOP running=', Payload.GetValue<Boolean>('running', False),
        ' connected=', Payload.GetValue<Boolean>('connected', False),
        ' deviceId=', TOmniIPC.GetString(Payload, 'deviceId', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_SCREEN_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('screen stop failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Writeln('SCREEN_STOP success=true');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    if WaitResult <> WAIT_OBJECT_0 then
      raise Exception.CreateFmt('Screen agent did not exit after stop, wait result=%d', [WaitResult]);
  finally
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

procedure Run;
var
  ExePath: string;
  ProcessRef: TChildProcess;
  Response: TJSONObject;
  Payload: TJSONObject;
  Items: TJSONArray;
  WaitResult: Cardinal;
begin
  ExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'DeepSync.Agent.exe');
  if not TFile.Exists(ExePath) then
    raise Exception.Create('DeepSync.Agent.exe not found: ' + ExePath);

  ProcessRef := StartChildProcess(ExePath);
  try
    if not WaitForAgentReady then
      raise Exception.Create('Agent pipe did not become ready');

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_PING);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('Ping failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('PING role=', TOmniIPC.GetString(Payload, 'role', ''),
        ' reply=', TOmniIPC.GetString(Payload, 'reply', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_GET_INFO);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('get-info failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('INFO role=', TOmniIPC.GetString(Payload, 'role', ''),
        ' pid=', Payload.GetValue<Integer>('pid', 0),
        ' version=', TOmniIPC.GetString(Payload, 'version', ''));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_LIST_LOCAL);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('task.list-local failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Items := Payload.GetValue<TJSONArray>('items');
      Writeln('LOCAL_TASKS count=', Payload.GetValue<Integer>('count', -1),
        ' items=', Items.Count);
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_TASK_LIST_REMOTE);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('task.list-remote failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Items := Payload.GetValue<TJSONArray>('items');
      Writeln('REMOTE_TASKS count=', Payload.GetValue<Integer>('count', -1),
        ' items=', Items.Count);
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_DEVICE_LIST);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('device.list failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Items := Payload.GetValue<TJSONArray>('items');
      Writeln('DEVICES count=', Payload.GetValue<Integer>('count', -1),
        ' items=', Items.Count);
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_SYNCTHING_GET_STATUS);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('syncthing.get-status failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Payload := Response.GetValue<TJSONObject>('payload');
      Writeln('SYNCTHING installed=', Payload.GetValue<Boolean>('installed', False),
        ' connected=', Payload.GetValue<Boolean>('connected', False),
        ' running=', Payload.GetValue<Boolean>('running', False));
    finally
      Response.Free;
    end;

    Response := CallPipeAndParse(OMNI_PIPE_AGENT_COMMAND, OMNI_IPC_ACTION_STOP);
    try
      if not Response.GetValue<Boolean>('success', False) then
        raise Exception.Create('stop failed: ' + TOmniIPC.GetString(Response, 'error', 'unknown'));
      Writeln('STOP success=true');
    finally
      Response.Free;
    end;

    WaitResult := WaitForSingleObject(ProcessRef.ProcessHandle, 5000);
    if WaitResult <> WAIT_OBJECT_0 then
      raise Exception.CreateFmt('Agent did not exit after stop, wait result=%d', [WaitResult]);

    RunScreenAgentSmoke;

    Writeln('RESULT: PASS');
  finally
    if (ProcessRef.ProcessHandle <> 0) and (WaitForSingleObject(ProcessRef.ProcessHandle, 0) <> WAIT_OBJECT_0) then
      TerminateProcess(ProcessRef.ProcessHandle, 1);
    CloseChildProcess(ProcessRef);
  end;
end;

begin
  try
    InstallAIErrorHandlerForTests;
    Run;
  except
    on E: Exception do
    begin
      Writeln('RESULT: FAIL');
      Writeln(E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
end.
