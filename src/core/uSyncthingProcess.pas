unit uSyncthingProcess;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.Net.HttpClient, System.Net.URLClient;

type
  TSyncthingProcessID = Cardinal;
  TSyncthingProcessHandle = NativeUInt;

  TSyncthingProcessState = (spsNotFound, spsStopped, spsStarting, spsRunning, spsError);

  TOnProcessStateChange = procedure(Sender: TObject; AState: TSyncthingProcessState) of object;
  TOnProcessOutput = procedure(Sender: TObject; const AOutput: string) of object;

  TSyncthingProcess = class
  private
    FSyncthingPath: string;
    FConfigPath: string;
    FProcessHandle: TSyncthingProcessHandle;
    FProcessID: TSyncthingProcessID;
    FOwnsProcess: Boolean;
    FState: TSyncthingProcessState;
    FAutoRestart: Boolean;
    FMonitorThread: TThread;
    FStopMonitor: Boolean;
    FLock: TCriticalSection;
    FLastError: string;
    FGUIAddress: string;

    FOnStateChange: TOnProcessStateChange;
    FOnOutput: TOnProcessOutput;

    procedure SetState(AState: TSyncthingProcessState);
    procedure MonitorProcess;
    function FindSyncthingProcess(const AExpectedExePath: string = ''): TSyncthingProcessID;
    function GetProcessImagePath(APID: TSyncthingProcessID): string;
    procedure ResolveConfigPath;
    function GetDefaultSyncthingPath: string;
    function GetEffectiveGuiAddress: string;
    function TryGracefulShutdown: Boolean;
    procedure DetachProcessHandle;
    procedure StartMonitorThread;
    procedure StopMonitorThread;
    procedure TerminateProcessTree(APID: TSyncthingProcessID);
  public
    constructor Create;
    destructor Destroy; override;

    class function IsSupported: Boolean; static;

    function Start: Boolean;
    function Stop: Boolean;
    function Restart: Boolean;
    function IsRunning: Boolean;

    function FindSyncthing: Boolean;
    function ExtractSyncthing(const AZipPath: string): Boolean;

    property SyncthingPath: string read FSyncthingPath write FSyncthingPath;
    property ConfigPath: string read FConfigPath write FConfigPath;
    property GUIAddress: string read FGUIAddress write FGUIAddress;
    property State: TSyncthingProcessState read FState;
    property AutoRestart: Boolean read FAutoRestart write FAutoRestart;
    property ProcessID: TSyncthingProcessID read FProcessID;
    property OwnsProcess: Boolean read FOwnsProcess;
    property LastError: string read FLastError;

    property OnStateChange: TOnProcessStateChange read FOnStateChange write FOnStateChange;
    property OnOutput: TOnProcessOutput read FOnOutput write FOnOutput;
  end;

implementation

uses
  uStoragePaths,
  System.Zip, System.Generics.Collections
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.TlHelp32, Winapi.PsAPI
  {$ENDIF};

function GetSyncthingExecutableName: string;
begin
  {$IFDEF MSWINDOWS}
  Result := 'syncthing.exe';
  {$ELSE}
  Result := 'syncthing';
  {$ENDIF}
end;

function GetEmbeddedSyncthingZipName: string;
begin
  {$IFDEF MSWINDOWS}
  Result := 'syncthing-windows-amd64-v2.0.12.zip';
  {$ELSE}
  Result := '';
  {$ENDIF}
end;

// 老板 2026-09-24 裁定：syncthing 只固定使用 <root>\bin\syncthing 那一份，
// 禁止每次运行解包到新的（带时间戳的）目录。取不到 DeepBase 根时退回 ExeDir\syncthing。
function GetFixedSyncthingDir: string;
var
  RootPath: string;
begin
  Result := '';
  if TryGetDeepBaseRootPath(RootPath, False) then
    Result := TPath.Combine(RootPath, 'bin\syncthing');
end;

function GetDefaultSyncthingConfigPath: string;
begin
  try
    Result := GetManagedSyncthingConfigPath;
    Exit;
  except
  end;

  {$IFDEF MSWINDOWS}
  Result := TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing');
  {$ENDIF}
  {$IFDEF LINUX}
  Result := TPath.Combine(TPath.Combine(TPath.GetHomePath, '.config'), 'syncthing');
  {$ENDIF}
  {$IFDEF MACOS}
  Result := TPath.Combine(TPath.Combine(TPath.Combine(TPath.GetHomePath, 'Library'),
    'Application Support'), 'Syncthing');
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := TPath.Combine(TPath.GetHomePath, 'syncthing');
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

function GetPlatformDisplayName: string;
begin
  {$IFDEF MSWINDOWS}
  Result := 'Windows';
  {$ENDIF}
  {$IFDEF LINUX}
  Result := 'Linux';
  {$ENDIF}
  {$IFDEF MACOS}
  Result := 'macOS';
  {$ENDIF}
  {$IFNDEF MSWINDOWS}
  {$IFNDEF LINUX}
  {$IFNDEF MACOS}
  Result := 'this platform';
  {$ENDIF}
  {$ENDIF}
  {$ENDIF}
end;

function GetUnsupportedProcessMessage: string;
begin
  Result := Format(
    'Syncthing process management is not supported on %s yet; start Syncthing manually and point DeepSync to the running service.',
    [GetPlatformDisplayName]);
end;

{ TSyncthingProcess }

class function TSyncthingProcess.IsSupported: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

constructor TSyncthingProcess.Create;
begin
  inherited;
  FProcessHandle := 0;
  FProcessID := 0;
  FOwnsProcess := False;
  FState := spsStopped;
  FAutoRestart := True;
  FStopMonitor := True;
  FLock := TCriticalSection.Create;
  FLastError := '';
  FGUIAddress := 'http://127.0.0.1:8384';

  FSyncthingPath := GetDefaultSyncthingPath;
  FConfigPath := GetDefaultSyncthingConfigPath;
end;

destructor TSyncthingProcess.Destroy;
begin
  FOnStateChange := nil;
  Stop;
  StopMonitorThread;
  DetachProcessHandle;

  FreeAndNil(FLock);
  inherited;
end;

function TSyncthingProcess.GetDefaultSyncthingPath: string;
var
  ExePath: string;
  ExeName: string;
begin
  ExePath := TPath.GetDirectoryName(ParamStr(0));
  ExeName := GetSyncthingExecutableName;
  Result := TPath.Combine(TPath.Combine(ExePath, 'syncthing'), ExeName);

  if not TFile.Exists(Result) then
    Result := TPath.Combine(ExePath, ExeName);
end;

function TSyncthingProcess.GetEffectiveGuiAddress: string;
begin
  Result := Trim(FGUIAddress);
  if Result = '' then
    Result := 'http://127.0.0.1:8384';
end;

procedure TSyncthingProcess.SetState(AState: TSyncthingProcessState);
var
  Callback: TOnProcessStateChange;
begin
  if FState <> AState then
  begin
    FState := AState;
    Callback := FOnStateChange;
    if Assigned(Callback) then
      Callback(Self, AState);
  end;
end;

procedure TSyncthingProcess.ResolveConfigPath;
begin
  if FConfigPath = '' then
    FConfigPath := GetDefaultSyncthingConfigPath;
  if SameText(ExtractFileName(Trim(FConfigPath)), 'config.xml') then
    FConfigPath := ExtractFileDir(FConfigPath);
end;

procedure TSyncthingProcess.DetachProcessHandle;
begin
  {$IFDEF MSWINDOWS}
  if FProcessHandle <> 0 then
    CloseHandle(FProcessHandle);
  {$ENDIF}
  FProcessHandle := 0;
  FProcessID := 0;
  FOwnsProcess := False;
end;

procedure TSyncthingProcess.StartMonitorThread;
begin
  if Assigned(FMonitorThread) then
    Exit;

  FStopMonitor := False;
  FMonitorThread := TThread.CreateAnonymousThread(MonitorProcess);
  FMonitorThread.FreeOnTerminate := False;
  FMonitorThread.Start;
end;

procedure TSyncthingProcess.StopMonitorThread;
begin
  FStopMonitor := True;
  if Assigned(FMonitorThread) then
  begin
    FMonitorThread.Terminate;
    FMonitorThread.WaitFor;
    FreeAndNil(FMonitorThread);
  end;
end;

function TSyncthingProcess.FindSyncthing: Boolean;
var
  ExeDir: string;
  Path: string;
  ZipPath: string;
  LFixedDir: string;
  function TryAcceptPath(const ACandidate: string): Boolean;
  begin
    Result := (ACandidate <> '') and TFile.Exists(ACandidate);
    if Result then
    begin
      FSyncthingPath := ACandidate;
      ResolveConfigPath;
    end;
  end;
  function TryAcceptConfiguredPath(const ACandidate: string): Boolean;
  var
    NormalizedCandidate: string;
  begin
    Result := False;
    NormalizedCandidate := Trim(ACandidate);
    if NormalizedCandidate = '' then
      Exit(False);

    if TryAcceptPath(NormalizedCandidate) then
      Exit(True);

    if TDirectory.Exists(NormalizedCandidate) then
    begin
      if TryAcceptPath(TPath.Combine(NormalizedCandidate, GetSyncthingExecutableName)) then
        Exit(True);
      if TryAcceptPath(TPath.Combine(TPath.Combine(NormalizedCandidate, 'syncthing'),
        GetSyncthingExecutableName)) then
        Exit(True);
    end;
  end;
  function TryFindInParentDirs(const AStartDir: string; out AFoundPath: string): Boolean;
  var
    CurrentDir: string;
    I: Integer;
    Candidate: string;
  begin
    Result := False;
    AFoundPath := '';
    CurrentDir := ExcludeTrailingPathDelimiter(AStartDir);
    for I := 0 to 5 do
    begin
      Candidate := TPath.Combine(TPath.Combine(CurrentDir, 'syncthing'), GetSyncthingExecutableName);
      if TFile.Exists(Candidate) then
      begin
        AFoundPath := Candidate;
        Exit(True);
      end;
      Candidate := TPath.Combine(CurrentDir, GetSyncthingExecutableName);
      if TFile.Exists(Candidate) then
      begin
        AFoundPath := Candidate;
        Exit(True);
      end;
      CurrentDir := ExtractFileDir(CurrentDir);
      if CurrentDir = '' then
        Break;
    end;
  end;
begin
  Result := False;
  FLastError := '';

  // 固定目录优先（老板 2026-09-24）：始终用 <root>\bin\syncthing 那一份，
  // 不让 ExeDir 变化（调试目录/打包目录）或系统里其它 syncthing 副本抢到解析。
  LFixedDir := GetFixedSyncthingDir;
  if (LFixedDir <> '') and
     TryAcceptPath(TPath.Combine(LFixedDir, GetSyncthingExecutableName)) then
    Exit(True);

  if TryAcceptConfiguredPath(FSyncthingPath) then
    Exit(True);

  ExeDir := TPath.GetDirectoryName(ParamStr(0));

  if TryAcceptPath(TPath.Combine(TPath.Combine(ExeDir, 'syncthing'), GetSyncthingExecutableName)) then
    Exit(True);
  if TryAcceptPath(TPath.Combine(ExeDir, GetSyncthingExecutableName)) then
    Exit(True);

  {$IFDEF MSWINDOWS}
  if TryAcceptPath(TPath.Combine(TPath.Combine(TPath.Combine(TPath.GetHomePath, 'AppData'),
    'Local'), 'Syncthing\syncthing.exe')) then
    Exit(True);
  if TryAcceptPath('C:\Program Files\Syncthing\syncthing.exe') then
    Exit(True);
  if TryAcceptPath('C:\Syncthing\syncthing.exe') then
    Exit(True);
  {$ENDIF}
  {$IFDEF LINUX}
  if TryAcceptPath('/usr/bin/syncthing') then
    Exit(True);
  if TryAcceptPath('/usr/local/bin/syncthing') then
    Exit(True);
  if TryAcceptPath(TPath.Combine(TPath.Combine(TPath.Combine(TPath.GetHomePath, '.local'),
    'bin'), 'syncthing')) then
    Exit(True);
  {$ENDIF}
  {$IFDEF MACOS}
  if TryAcceptPath('/opt/homebrew/bin/syncthing') then
    Exit(True);
  if TryAcceptPath('/usr/local/bin/syncthing') then
    Exit(True);
  if TryAcceptPath('/Applications/Syncthing.app/Contents/MacOS/syncthing') then
    Exit(True);
  {$ENDIF}

  if TryFindInParentDirs(ExeDir, Path) then
  begin
    FSyncthingPath := Path;
    ResolveConfigPath;
    Exit(True);
  end;

  ZipPath := GetEmbeddedSyncthingZipName;
  if ZipPath <> '' then
  begin
    ZipPath := TPath.Combine(ExeDir, ZipPath);
    if not TFile.Exists(ZipPath) then
      ZipPath := TPath.Combine(TPath.Combine(ExeDir, 'dist'), GetEmbeddedSyncthingZipName);

    if TFile.Exists(ZipPath) and ExtractSyncthing(ZipPath) and TFile.Exists(FSyncthingPath) then
    begin
      ResolveConfigPath;
      Exit(True);
    end;
  end;

  if not IsSupported then
    FLastError := GetUnsupportedProcessMessage
  else
    FLastError := Format('%s not found: %s', [GetSyncthingExecutableName, FSyncthingPath]);
  SetState(spsNotFound);
end;

function TSyncthingProcess.GetProcessImagePath(APID: TSyncthingProcessID): string;
{$IFDEF MSWINDOWS}
var
  ProcHandle: THandle;
  Buf: array[0..MAX_PATH * 4 - 1] of Char;
  Len: DWORD;
begin
  Result := '';
  ProcHandle := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_VM_READ, False, APID);
  if ProcHandle = 0 then
    Exit;
  try
    Len := GetModuleFileNameEx(ProcHandle, 0, Buf, Length(Buf));
    if Len > 0 then
      Result := Buf;
  finally
    CloseHandle(ProcHandle);
  end;
end;
{$ELSE}
begin
  Result := '';
end;
{$ENDIF}

function TSyncthingProcess.FindSyncthingProcess(const AExpectedExePath: string): TSyncthingProcessID;
{$IFDEF MSWINDOWS}
var
  Snapshot: THandle;
  ProcessEntry: TProcessEntry32;
  ExpectedPath: string;
  ProcessPath: string;
  FallbackPID: TSyncthingProcessID;
begin
  Result := 0;
  ExpectedPath := Trim(AExpectedExePath);
  if ExpectedPath <> '' then
    ExpectedPath := ExpandFileName(ExpectedPath);
  FallbackPID := 0;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;

  try
    ProcessEntry.dwSize := SizeOf(ProcessEntry);
    if Process32First(Snapshot, ProcessEntry) then
    begin
      repeat
        if SameText(ProcessEntry.szExeFile, 'syncthing.exe') then
        begin
          if ExpectedPath = '' then
          begin
            Result := ProcessEntry.th32ProcessID;
            Break;
          end;

          ProcessPath := GetProcessImagePath(ProcessEntry.th32ProcessID);
          if (ProcessPath <> '') and SameText(ExpandFileName(ProcessPath), ExpectedPath) then
          begin
            Result := ProcessEntry.th32ProcessID;
            Break;
          end;

          if (ProcessPath = '') and (FallbackPID = 0) then
            FallbackPID := ProcessEntry.th32ProcessID;
        end;
      until not Process32Next(Snapshot, ProcessEntry);
    end;
  finally
    CloseHandle(Snapshot);
  end;

  if (Result = 0) and (FallbackPID <> 0) then
    Result := FallbackPID;
end;
{$ELSE}
begin
  Result := 0;
end;
{$ENDIF}

function TSyncthingProcess.Start: Boolean;
{$IFDEF MSWINDOWS}
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  CmdLine: string;
  WorkDir: string;
  ExistingProcessHandle: THandle;
begin
  Result := False;
  ExistingProcessHandle := 0;

  FLock.Enter;
  try
    FLastError := '';
    FProcessID := FindSyncthingProcess(FSyncthingPath);
    if FProcessID > 0 then
    begin
      ExistingProcessHandle := OpenProcess(PROCESS_QUERY_INFORMATION or SYNCHRONIZE, False, FProcessID);
      DetachProcessHandle;
      FProcessHandle := ExistingProcessHandle;
      FOwnsProcess := False;
      SetState(spsRunning);
      StartMonitorThread;
      Exit(True);
    end;

    if not TFile.Exists(FSyncthingPath) then
    begin
      FLastError := Format('%s not found: %s', [GetSyncthingExecutableName, FSyncthingPath]);
      SetState(spsNotFound);
      Exit(False);
    end;

    ResolveConfigPath;
    if (FConfigPath <> '') and not TDirectory.Exists(FConfigPath) then
      ForceDirectories(FConfigPath);

    SetState(spsStarting);

    FillChar(StartupInfo, SizeOf(StartupInfo), 0);
    StartupInfo.cb := SizeOf(StartupInfo);
    StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
    StartupInfo.wShowWindow := SW_HIDE;

    FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);

    WorkDir := TPath.GetDirectoryName(FSyncthingPath);
    CmdLine := Format('"%s" serve --no-browser --no-restart --no-upgrade --gui-address=%s --home="%s"',
      [FSyncthingPath, GetEffectiveGuiAddress, FConfigPath]);
    UniqueString(CmdLine);

    if CreateProcess(nil, PChar(CmdLine), nil, nil, False, CREATE_NO_WINDOW, nil,
      PChar(WorkDir), StartupInfo, ProcessInfo) then
    begin
      DetachProcessHandle;
      FProcessHandle := ProcessInfo.hProcess;
      FProcessID := ProcessInfo.dwProcessId;
      FOwnsProcess := True;
      CloseHandle(ProcessInfo.hThread);

      SetState(spsRunning);
      Result := True;
      StartMonitorThread;
    end
    else
    begin
      FLastError := SysErrorMessage(GetLastError);
      SetState(spsError);
    end;
  finally
    FLock.Leave;
  end;
end;
{$ELSE}
begin
  Result := False;
  FLock.Enter;
  try
    FLastError := GetUnsupportedProcessMessage;
    SetState(spsError);
  finally
    FLock.Leave;
  end;
end;
{$ENDIF}

function TSyncthingProcess.TryGracefulShutdown: Boolean;
var
  Http: THTTPClient;
  ApiKey: string;
  ConfigFile: string;
  Line: string;
  ConfigXml: TStringList;
  I: Integer;
  Response: IHTTPResponse;
  Headers: TArray<TNameValuePair>;
begin
  Result := False;

  ConfigFile := TPath.Combine(FConfigPath, 'config.xml');
  if not TFile.Exists(ConfigFile) then
    Exit;

  ApiKey := '';
  ConfigXml := TStringList.Create;
  try
    ConfigXml.LoadFromFile(ConfigFile);
    for I := 0 to ConfigXml.Count - 1 do
    begin
      Line := ConfigXml[I];
      if Pos('<apikey>', Line) > 0 then
      begin
        ApiKey := Copy(Line, Pos('<apikey>', Line) + 8,
          Pos('</apikey>', Line) - Pos('<apikey>', Line) - 8);
        Break;
      end;
    end;
  finally
    ConfigXml.Free;
  end;

  if ApiKey = '' then
    Exit;

  Http := THTTPClient.Create;
  try
    Http.ConnectionTimeout := 3000;
    Http.ResponseTimeout := 5000;

    SetLength(Headers, 1);
    Headers[0] := TNameValuePair.Create('X-API-Key', ApiKey);

    try
      var EmptyStream := TStringStream.Create('');
      try
        Response := Http.Post(GetEffectiveGuiAddress + '/rest/system/shutdown', EmptyStream, nil, Headers);
        Result := Response.StatusCode < 400;
      finally
        EmptyStream.Free;
      end;
    except
      // REST 请求失败，将回退到强制终止
    end;
  finally
    Http.Free;
  end;
end;

// syncthing.exe 起来后会 re-exec 一个同命令行的子进程，真正 listen GUI 端口的是那个
// 子进程，CreateProcess 返回给我们的只是父进程。只杀父进程的话子进程会继续占着
// --home 和端口活下去，下一次 FindSyncthingProcess 又会把它认成"已有的实例"挂上去，
// 于是 FOwnsProcess 永远为 False，Stop 从此变成空操作 —— 用户再也停不掉 syncthing。
procedure TSyncthingProcess.TerminateProcessTree(APID: TSyncthingProcessID);
{$IFDEF MSWINDOWS}
var
  Descendants: TList<TSyncthingProcessID>;
  Snap: THandle;
  Entry: TProcessEntry32W;
  I: Integer;
  H: THandle;
  Pid: TSyncthingProcessID;
begin
  if APID = 0 then
    Exit;

  // 必须先收子孙快照再杀父进程：父进程一退出，子进程的 th32ParentProcessID 仍是父的，
  // 但此时已无法通过"父还活着"推导出这条关系。
  Descendants := TList<TSyncthingProcessID>.Create;
  try
    for I := 1 to 2 do // 一层 re-exec，两轮足够覆盖孙进程
    begin
      Snap := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
      if Snap = INVALID_HANDLE_VALUE then
        Break;
      try
        Entry.dwSize := SizeOf(Entry);
        if Process32FirstW(Snap, Entry) then
        begin
          repeat
            Pid := Entry.th32ProcessID;
            if (Pid <> APID) and (Descendants.IndexOf(Pid) < 0) and
               ((Entry.th32ParentProcessID = APID) or (Descendants.IndexOf(Entry.th32ParentProcessID) >= 0)) then
              Descendants.Add(Pid);
          until not Process32NextW(Snap, Entry);
        end;
      finally
        CloseHandle(Snap);
      end;
      if Descendants.Count = 0 then
        Break;
    end;

    for Pid in Descendants do
    begin
      H := OpenProcess(PROCESS_TERMINATE or SYNCHRONIZE, False, Pid);
      if H <> 0 then
      try
        TerminateProcess(H, 0);
        WaitForSingleObject(H, 5000);
      finally
        CloseHandle(H);
      end;
    end;
  finally
    Descendants.Free;
  end;
end;
{$ELSE}
begin
  // 非 Windows 没有进程树可清
end;
{$ENDIF}

function TSyncthingProcess.Stop: Boolean;
{$IFDEF MSWINDOWS}
var
  WaitResult: DWORD;
  OwnedProcess: Boolean;
  ProcessHandle: THandle;
  ProcessID: TSyncthingProcessID;
begin
  Result := False;

  FLock.Enter;
  try
    FStopMonitor := True;

    OwnedProcess := FOwnsProcess;
    ProcessHandle := FProcessHandle;
    ProcessID := FProcessID;

    if not OwnedProcess then
    begin
      DetachProcessHandle;
      SetState(spsStopped);
      Exit(True);
    end;

    if (ProcessHandle = 0) and (ProcessID <> 0) then
    begin
      FProcessHandle := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_TERMINATE or SYNCHRONIZE,
        False, ProcessID);
      ProcessHandle := FProcessHandle;
    end;

    if ProcessHandle <> 0 then
    begin
      if TryGracefulShutdown then
      begin
        WaitResult := WaitForSingleObject(ProcessHandle, 8000);
        if WaitResult = WAIT_OBJECT_0 then
        begin
          DetachProcessHandle;
          SetState(spsStopped);
          Result := True;
        end;
      end;

      if not Result then
      begin
        // 父进程一退，re-exec 出来的子进程仍持有 GUI 端口和 --home；必须连它一起收掉，
        // 否则下次 FindSyncthingProcess 会把它认成已有实例（FOwnsProcess=False），
        // Stop 从此变成空操作。TryGracefulShutdown 走 REST，已实测会同时收掉父子两个。
        TerminateProcess(ProcessHandle, 0);
        WaitForSingleObject(ProcessHandle, 5000);
        TerminateProcessTree(ProcessID);
        DetachProcessHandle;
        SetState(spsStopped);
        Result := True;
      end;
    end;

    if not Result then
    begin
      DetachProcessHandle;
      SetState(spsStopped);
      Result := True;
    end;
  finally
    FLock.Leave;
  end;

  StopMonitorThread;
end;
{$ELSE}
begin
  FLock.Enter;
  try
    FStopMonitor := True;
    if (FProcessHandle = 0) and (FProcessID = 0) then
    begin
      FLastError := '';
      SetState(spsStopped);
      Result := True;
    end
    else
    begin
      FLastError := GetUnsupportedProcessMessage;
      SetState(spsError);
      Result := False;
    end;
    DetachProcessHandle;
  finally
    FLock.Leave;
  end;

  StopMonitorThread;
end;
{$ENDIF}

function TSyncthingProcess.Restart: Boolean;
begin
  Stop;
  TThread.Sleep(1000);
  Result := Start;
end;

function TSyncthingProcess.IsRunning: Boolean;
{$IFDEF MSWINDOWS}
var
  ExitCode: DWORD;
begin
  Result := False;

  if FProcessHandle <> 0 then
  begin
    if GetExitCodeProcess(FProcessHandle, ExitCode) then
      Result := ExitCode = STILL_ACTIVE;
  end;

  if not Result then
  begin
    FProcessID := FindSyncthingProcess(FSyncthingPath);
    Result := FProcessID > 0;
  end;
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

procedure TSyncthingProcess.MonitorProcess;
{$IFDEF MSWINDOWS}
var
  ExitCode: DWORD;
  NeedRestart: Boolean;
  ProcessHandle: THandle;
  ProcessID: TSyncthingProcessID;
begin
  while not FStopMonitor do
  begin
    TThread.Sleep(2000);
    if FStopMonitor then
      Break;

    FLock.Enter;
    try
      ProcessHandle := FProcessHandle;
    finally
      FLock.Leave;
    end;

    if ProcessHandle <> 0 then
    begin
      if GetExitCodeProcess(ProcessHandle, ExitCode) and (ExitCode <> STILL_ACTIVE) then
      begin
        NeedRestart := False;
        FLock.Enter;
        try
          if FProcessHandle = ProcessHandle then
          begin
            NeedRestart := FOwnsProcess and FAutoRestart and not FStopMonitor;
            DetachProcessHandle;
          end;
        finally
          FLock.Leave;
        end;

        if NeedRestart then
        begin
          SetState(spsStarting);
          TThread.Sleep(2000);
          if not FStopMonitor then
            Start;
        end
        else
          SetState(spsStopped);
      end;
    end
    else if not FStopMonitor then
    begin
      ProcessID := FindSyncthingProcess(FSyncthingPath);
      if ProcessID > 0 then
      begin
        ProcessHandle := OpenProcess(PROCESS_QUERY_INFORMATION or SYNCHRONIZE, False, ProcessID);
        FLock.Enter;
        try
          if not FStopMonitor and (FProcessHandle = 0) then
          begin
            FProcessHandle := ProcessHandle;
            FProcessID := ProcessID;
            FOwnsProcess := False;
            ProcessHandle := 0;
            SetState(spsRunning);
          end;
        finally
          FLock.Leave;
        end;

        if ProcessHandle <> 0 then
          CloseHandle(ProcessHandle);
      end;
    end;
  end;
end;
{$ELSE}
begin
  // 非 Windows 目前没有进程监控实现；保持 compile-safe stub。
end;
{$ENDIF}

function TSyncthingProcess.ExtractSyncthing(const AZipPath: string): Boolean;
{$IFDEF MSWINDOWS}
var
  DestDir: string;
  ExeDir: string;
  LFixedDir: string;
  Zip: TZipFile;
  I: Integer;
  EntryName: string;
  FileName: string;
  ExtractedPath: string;
  ExeName: string;
begin
  Result := False;

  if not TFile.Exists(AZipPath) then
    Exit;

  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  // 老板 2026-09-24：解包目标永远是固定目录（<root>\bin\syncthing），
  // 不允许拼时间戳/每次新建目录；固定目录不可用时才退回 ExeDir\syncthing。
  LFixedDir := GetFixedSyncthingDir;
  if LFixedDir <> '' then
    DestDir := LFixedDir
  else
    DestDir := TPath.Combine(ExeDir, 'syncthing');
  ExeName := GetSyncthingExecutableName;

  try
    ForceDirectories(DestDir);

    Zip := TZipFile.Create;
    try
      Zip.Open(AZipPath, zmRead);
      for I := 0 to Zip.FileCount - 1 do
      begin
        EntryName := Zip.FileNames[I];
        FileName := TPath.GetFileName(EntryName);
        if SameText(FileName, ExeName) then
        begin
          Zip.Extract(I, DestDir, False);
          ExtractedPath := TPath.Combine(DestDir, EntryName);
          if TFile.Exists(ExtractedPath) and
             not SameText(ExtractedPath, TPath.Combine(DestDir, FileName)) then
          begin
            TFile.Move(ExtractedPath, TPath.Combine(DestDir, FileName));
            try
              TDirectory.Delete(TPath.GetDirectoryName(ExtractedPath));
            except
            end;
          end;
          Break;
        end;
      end;
    finally
      Zip.Free;
    end;

    FSyncthingPath := TPath.Combine(DestDir, ExeName);
    ResolveConfigPath;
    Result := TFile.Exists(FSyncthingPath);
  except
    Result := False;
  end;
end;
{$ELSE}
begin
  Result := False;
  FLastError := GetUnsupportedProcessMessage;
end;
{$ENDIF}

end.
