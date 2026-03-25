unit uSyncthingProcess;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.SyncObjs,
  System.Net.HttpClient, System.Net.URLClient,
  Winapi.Windows, Winapi.ShellAPI, Winapi.TlHelp32, Winapi.PsAPI;

type
  TSyncthingProcessState = (spsNotFound, spsStopped, spsStarting, spsRunning, spsError);
  
  TOnProcessStateChange = procedure(Sender: TObject; AState: TSyncthingProcessState) of object;
  TOnProcessOutput = procedure(Sender: TObject; const AOutput: string) of object;
  
  TSyncthingProcess = class
  private
    FSyncthingPath: string;
    FConfigPath: string;
    FProcessHandle: THandle;
    FProcessID: DWORD;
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
    function FindSyncthingProcess(const AExpectedExePath: string = ''): DWORD;
    function GetProcessImagePath(APID: DWORD): string;
    procedure ResolveConfigPath;
    function GetDefaultSyncthingPath: string;
    function GetEffectiveGuiAddress: string;
    function TryGracefulShutdown: Boolean;
    procedure DetachProcessHandle;
    procedure StartMonitorThread;
    procedure StopMonitorThread;
  public
    constructor Create;
    destructor Destroy; override;
    
    // 进程管理
    function Start: Boolean;
    function Stop: Boolean;
    function Restart: Boolean;
    function IsRunning: Boolean;
    
    // 查找/配置
    function FindSyncthing: Boolean;
    function ExtractSyncthing(const AZipPath: string): Boolean;
    
    // 属性
    property SyncthingPath: string read FSyncthingPath write FSyncthingPath;
    property ConfigPath: string read FConfigPath write FConfigPath;
    property GUIAddress: string read FGUIAddress write FGUIAddress;
    property State: TSyncthingProcessState read FState;
    property AutoRestart: Boolean read FAutoRestart write FAutoRestart;
    property ProcessID: DWORD read FProcessID;
    property OwnsProcess: Boolean read FOwnsProcess;
    property LastError: string read FLastError;
    
    // 事件
    property OnStateChange: TOnProcessStateChange read FOnStateChange write FOnStateChange;
    property OnOutput: TOnProcessOutput read FOnOutput write FOnOutput;
  end;

implementation

uses
  System.Zip;

{ TSyncthingProcess }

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

  // 默认路径
  FSyncthingPath := GetDefaultSyncthingPath;
  FConfigPath := TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing');
end;

destructor TSyncthingProcess.Destroy;
begin
  // 仅关闭由 OmniSync 自己启动的 syncthing，外部实例只做脱离
  Stop;
  StopMonitorThread;
  DetachProcessHandle;
  
  FreeAndNil(FLock);
  inherited;
end;

function TSyncthingProcess.GetDefaultSyncthingPath: string;
var
  ExePath: string;
begin
  // 优先在程序目录下查找
  ExePath := TPath.GetDirectoryName(ParamStr(0));
  Result := TPath.Combine(ExePath, 'syncthing\syncthing.exe');

  if not TFile.Exists(Result) then
    Result := TPath.Combine(ExePath, 'syncthing.exe');
end;

function TSyncthingProcess.GetEffectiveGuiAddress: string;
begin
  Result := Trim(FGUIAddress);
  if Result = '' then
    Result := 'http://127.0.0.1:8384';
end;

procedure TSyncthingProcess.SetState(AState: TSyncthingProcessState);
begin
  if FState <> AState then
  begin
    FState := AState;
    if Assigned(FOnStateChange) then
      TThread.Queue(nil, procedure begin FOnStateChange(Self, AState); end);
  end;
end;

procedure TSyncthingProcess.ResolveConfigPath;
var
  ExeDir, AdjacentConfig: string;
begin
  if FSyncthingPath = '' then
    Exit;

  ExeDir := TPath.GetDirectoryName(FSyncthingPath);
  AdjacentConfig := TPath.Combine(ExeDir, 'config');

  if TFile.Exists(TPath.Combine(AdjacentConfig, 'config.xml')) then
  begin
    FConfigPath := AdjacentConfig;
    Exit;
  end;

  if FConfigPath = '' then
    FConfigPath := TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing');
end;

procedure TSyncthingProcess.DetachProcessHandle;
begin
  if FProcessHandle <> 0 then
  begin
    CloseHandle(FProcessHandle);
    FProcessHandle := 0;
  end;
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
const
  EMBEDDED_ZIP_NAME = 'syncthing-windows-amd64-v2.0.12.zip';
var
  SearchPaths: TArray<string>;
  Path, ExeDir, ZipPath: string;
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
      Candidate := TPath.Combine(CurrentDir, 'syncthing\syncthing.exe');
      if TFile.Exists(Candidate) then
      begin
        AFoundPath := Candidate;
        Exit(True);
      end;
      Candidate := TPath.Combine(CurrentDir, 'syncthing.exe');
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
  
  // 检查当前配置的路径
  if TFile.Exists(FSyncthingPath) then
  begin
    ResolveConfigPath;
    Result := True;
    Exit;
  end;
  
  // 搜索常见位置
  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  SearchPaths := [
    TPath.Combine(ExeDir, 'syncthing\syncthing.exe'),
    TPath.Combine(ExeDir, 'syncthing.exe'),
    TPath.Combine(TPath.GetHomePath, 'AppData\Local\Syncthing\syncthing.exe'),
    'C:\Program Files\Syncthing\syncthing.exe',
    'C:\Syncthing\syncthing.exe'
  ];
  
  for Path in SearchPaths do
  begin
    if TFile.Exists(Path) then
    begin
      FSyncthingPath := Path;
      ResolveConfigPath;
      Result := True;
      Exit;
    end;
  end;

  // 开发/调试场景：从 EXE 目录向上查找
  if TryFindInParentDirs(ExeDir, Path) then
  begin
    FSyncthingPath := Path;
    ResolveConfigPath;
    Result := True;
    Exit;
  end;
  
  // 若未找到，尝试从内置压缩包静默解压到 EXE 目录下的 syncthing\ 目录
  ZipPath := TPath.Combine(ExeDir, EMBEDDED_ZIP_NAME);
  if not TFile.Exists(ZipPath) then
  begin
    // 开发环境：zip 通常放在 dist\ 目录下
    ZipPath := TPath.Combine(TPath.Combine(ExeDir, 'dist'), EMBEDDED_ZIP_NAME);
  end;
  
  if TFile.Exists(ZipPath) then
  begin
    if ExtractSyncthing(ZipPath) and TFile.Exists(FSyncthingPath) then
    begin
      ResolveConfigPath;
      Result := True;
      Exit;
    end;
  end;
  
  SetState(spsNotFound);
end;

function TSyncthingProcess.GetProcessImagePath(APID: DWORD): string;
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

function TSyncthingProcess.FindSyncthingProcess(const AExpectedExePath: string): DWORD;
var
  Snapshot: THandle;
  ProcessEntry: TProcessEntry32;
  ExpectedPath, ProcessPath: string;
  FallbackPID: DWORD;
begin
  Result := 0;
  ExpectedPath := Trim(AExpectedExePath);
  if ExpectedPath <> '' then
    ExpectedPath := ExpandFileName(ExpectedPath);
  FallbackPID := 0;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then Exit;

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

  if (ExpectedPath = '') and (Result = 0) and (FallbackPID <> 0) then
    Result := FallbackPID;
end;

function TSyncthingProcess.Start: Boolean;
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
    // 检查是否已运行
    FProcessID := FindSyncthingProcess(FSyncthingPath);
    if FProcessID > 0 then
    begin
      ExistingProcessHandle := OpenProcess(PROCESS_QUERY_INFORMATION or SYNCHRONIZE, False, FProcessID);
      DetachProcessHandle;
      FProcessHandle := ExistingProcessHandle;
      FOwnsProcess := False;
      SetState(spsRunning);
      StartMonitorThread;
      Result := True;
      Exit;
    end;
    
    // 检查 syncthing.exe 是否存在
    if not TFile.Exists(FSyncthingPath) then
    begin
      FLastError := Format('syncthing.exe not found: %s', [FSyncthingPath]);
      SetState(spsNotFound);
      Exit;
    end;

    ResolveConfigPath;
    if (FConfigPath <> '') and not TDirectory.Exists(FConfigPath) then
      ForceDirectories(FConfigPath);
    
    SetState(spsStarting);
    
    // 创建进程
    ZeroMemory(@StartupInfo, SizeOf(StartupInfo));
    StartupInfo.cb := SizeOf(StartupInfo);
    StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
    StartupInfo.wShowWindow := SW_HIDE;  // 隐藏窗口
    
    ZeroMemory(@ProcessInfo, SizeOf(ProcessInfo));
    
    WorkDir := TPath.GetDirectoryName(FSyncthingPath);
    CmdLine := Format('"%s" serve --no-browser --no-restart --no-upgrade --gui-address=%s --home="%s"',
      [FSyncthingPath, GetEffectiveGuiAddress, FConfigPath]);
    UniqueString(CmdLine);
    
    if CreateProcess(nil, PChar(CmdLine), nil, nil, False,
                     CREATE_NO_WINDOW, nil, PChar(WorkDir), StartupInfo, ProcessInfo) then
    begin
      DetachProcessHandle;
      FProcessHandle := ProcessInfo.hProcess;
      FProcessID := ProcessInfo.dwProcessId;
      FOwnsProcess := True;
      CloseHandle(ProcessInfo.hThread);
      
      SetState(spsRunning);
      Result := True;
      
      // 启动监控线程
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

function TSyncthingProcess.TryGracefulShutdown: Boolean;
var
  Http: THTTPClient;
  ApiKey, ConfigFile, Line: string;
  ConfigXml: TStringList;
  I: Integer;
  Response: IHTTPResponse;
  Headers: TArray<TNameValuePair>;
begin
  Result := False;
  
  // 从 config.xml 读取 API key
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
  
  // POST /rest/system/shutdown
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
        Result := (Response.StatusCode < 400);
      finally
        EmptyStream.Free;
      end;
    except
      // REST 请求失败，将回退到 TerminateProcess
    end;
  finally
    Http.Free;
  end;
end;

function TSyncthingProcess.Stop: Boolean;
var
  WaitResult: DWORD;
  OwnedProcess: Boolean;
  ProcessHandle: THandle;
  ProcessID: DWORD;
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
      Result := True;
    end
    else
    begin
      if (ProcessHandle = 0) and (ProcessID <> 0) then
      begin
        FProcessHandle := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_TERMINATE or SYNCHRONIZE, False, ProcessID);
        ProcessHandle := FProcessHandle;
      end;

      if ProcessHandle <> 0 then
      begin
        // 先尝试通过 REST API 优雅关闭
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
          // REST API 失败或超时，强制终止仅限本进程启动的实例
          TerminateProcess(ProcessHandle, 0);
          WaitForSingleObject(ProcessHandle, 5000);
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
    end;
  finally
    FLock.Leave;
  end;

  StopMonitorThread;
end;

function TSyncthingProcess.Restart: Boolean;
begin
  Stop;
  Sleep(1000);
  Result := Start;
end;

function TSyncthingProcess.IsRunning: Boolean;
var
  ExitCode: DWORD;
begin
  Result := False;
  
  // 先检查句柄
  if FProcessHandle <> 0 then
  begin
    if GetExitCodeProcess(FProcessHandle, ExitCode) then
      Result := (ExitCode = STILL_ACTIVE);
  end;
  
  // 再检查进程列表
  if not Result then
  begin
    FProcessID := FindSyncthingProcess(FSyncthingPath);
    Result := FProcessID > 0;
  end;
end;

procedure TSyncthingProcess.MonitorProcess;
var
  ExitCode: DWORD;
  NeedRestart: Boolean;
  ProcessHandle: THandle;
  ProcessID: DWORD;
begin
  while not FStopMonitor do
  begin
    Sleep(2000);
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
      if GetExitCodeProcess(ProcessHandle, ExitCode) then
      begin
        if ExitCode <> STILL_ACTIVE then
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
            Sleep(2000);
            if not FStopMonitor then
              Start;
          end
          else
            SetState(spsStopped);
        end;
      end;
    end
    else if not FStopMonitor then
    begin
      // 检查是否有外部启动的 syncthing 进程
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

function TSyncthingProcess.ExtractSyncthing(const AZipPath: string): Boolean;
var
  DestDir, ExeDir: string;
  Zip: TZipFile;
  I: Integer;
  EntryName, FileName, ExtractedPath: string;
begin
  Result := False;
  
  if not TFile.Exists(AZipPath) then Exit;
  
  ExeDir := TPath.GetDirectoryName(ParamStr(0));
  DestDir := TPath.Combine(ExeDir, 'syncthing');
  
  try
    ForceDirectories(DestDir);
    
    Zip := TZipFile.Create;
    try
      Zip.Open(AZipPath, zmRead);
      // 解压 syncthing.exe（忽略内部目录结构，直接展开到 syncthing\ 目录）
      for I := 0 to Zip.FileCount - 1 do
      begin
        EntryName := Zip.FileNames[I];
        FileName := TPath.GetFileName(EntryName);
        if SameText(FileName, 'syncthing.exe') then
        begin
          // 先解压到临时目录，然后移动到目标位置
          Zip.Extract(I, DestDir, False);  // 第二参数是目录，第三参数不创建子目录
          // 如果解压后文件在子目录中，需要移动
          ExtractedPath := TPath.Combine(DestDir, EntryName);
          if TFile.Exists(ExtractedPath) and (ExtractedPath <> TPath.Combine(DestDir, FileName)) then
          begin
            TFile.Move(ExtractedPath, TPath.Combine(DestDir, FileName));
            // 清理可能创建的空子目录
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
    
    FSyncthingPath := TPath.Combine(DestDir, 'syncthing.exe');
    ResolveConfigPath;
    Result := TFile.Exists(FSyncthingPath);
  except
    Result := False;
  end;
end;

end.
