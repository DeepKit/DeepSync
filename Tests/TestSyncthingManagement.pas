unit TestSyncthingManagement;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.IOUtils, System.Generics.Collections, System.Variants, System.Classes,
  System.DateUtils, System.JSON, Xml.XMLIntf, Xml.XMLDoc,
  uSyncthingModels, uSyncthingAPI, uSyncthingProcess, uTaskManager,
  uNewRemoteTaskForm, uTaskContracts, uFileHasher, uLogger,
  DeepBase.Config, DeepBase.Manager
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.Winsock2
  {$ENDIF};

function FindBundledSyncthingExe: string;
function AcquireFreeTcpPort: Word;
procedure DeleteTreeWithRetry(const APath: string; AAttempts: Integer = 5);

type
  // 本 fixture 混合两类用例：配置解析类（毫秒级、不拉起进程）与真实 syncthing
  // 集成类（拉起真实 syncthing 等 REST 就绪，数十秒）。统一归入
  // SyncthingIntegration 类别，让常规门禁能按类别排除；该类别**当前不在**
  // run_tests.bat 的 Fast 排除列表里，因此仍随 Fast 阶段执行 —— 这是有意为之：
  // 例外的只有下面那组真正拉起进程的用例，它们自带独立超时窗口。
  // 所有等待均已带截止时间（见 docs/debt.md 2026-10-31 条目关闭结论）。
  [TestFixture, Category('SyncthingIntegration')]
  TTestSyncthingManagement = class
  private
    procedure ConfigureQuietLogger;
  public
    [Test]
    procedure Test_LoadApiKey_FromConfiguredConfigPath;

    [Test]
    procedure Test_LoadApiKey_FromConfigXmlFilePath;

    [Test]
    procedure Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;

    [Test]
    procedure Test_GetDevices_FallsBack_WhenConfigPathPointsToConfigXmlFile;

    [Test]
    procedure Test_SyncthingProcess_DoesNotOwnProcessByDefault;

    [Test]
    procedure Test_SyncthingProcess_IsSupported_MatchesPlatform;

    [Test]
    procedure Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath;

    [Test]
    procedure Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig;

    [Test]
    procedure Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync;

    [Test]
    procedure Test_AddDevice_RuntimeAddresses_FollowAirGapAddressPolicy;

    [Test]
    procedure Test_ExtractHomeArgument_ParsesQuotedAndInlineForms;

    [Test]
    procedure Test_SyncthingProcess_AdoptsRunningLocalInstanceAndPersistsPaths;
  end;

implementation

function GetSyncthingLiveRoot: string;
var
  StartDir, ParentDir, RepoRoot: string;
begin
  // 2026-12-05 机主指令：syncthing 测试数据不得放系统 TEMP。
  // TEMP 目录每轮带 GUID/时间戳，exe 副本路径随之变化，Windows 防火墙
  // 会把每个新路径当成新程序反复弹授权。固定落在仓库 out\syncthing-live
  // （out/ 已被 .gitignore 覆盖，不污染 git），exe 路径不随轮次变化，
  // 只需授权一次；测试结束保留目录与 config/证书/exe，供复核。
  StartDir := TPath.GetDirectoryName(ParamStr(0));
  RepoRoot := '';
  while StartDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(StartDir, 'DeepSync.dproj')) then
    begin
      RepoRoot := StartDir;
      Break;
    end;
    ParentDir := ExtractFileDir(StartDir);
    if (ParentDir = '') or SameText(ParentDir, StartDir) then
      Break;
    StartDir := ParentDir;
  end;
  if RepoRoot = '' then
    RepoRoot := TDirectory.GetCurrentDirectory;
  Result := TPath.Combine(TPath.Combine(RepoRoot, 'out'), 'syncthing-live');
  TDirectory.CreateDirectory(Result);
end;

procedure ResetSignalFile(const APath: string);
begin
  // 每轮开始只清「就绪标记 / append 日志 / 同步样本」三类信号文件：
  // 不清，上一轮残留的 ready 标记会让 while-not-exists 直接通过，
  // append 日志会让断言读到旧记录，同步样本会让文件比对假绿。
  // 目录、config.xml、cert.pem/key.pem、exe 副本一律保留。
  if TFile.Exists(APath) then
    TFile.Delete(APath);
end;

function FindBundledSyncthingExe: string;
var
  StartDir: string;
  I: Integer;
  Candidate: string;
begin
  // Mirror TSyncthingProcess.FindSyncthing: <dir>\syncthing\syncthing.exe then
  // <dir>\syncthing.exe, walking up the exe directory. The Debug build lands in
  // bin\Win64\Debug while the bundled payload stays at bin\syncthing.
  StartDir := TPath.GetDirectoryName(ParamStr(0));
  for I := 0 to 5 do
  begin
    Candidate := TPath.Combine(TPath.Combine(StartDir, 'syncthing'), 'syncthing.exe');
    if TFile.Exists(Candidate) then
      Exit(Candidate);
    Candidate := TPath.Combine(StartDir, 'syncthing.exe');
    if TFile.Exists(Candidate) then
      Exit(Candidate);
    if StartDir = '' then
      Break;
    StartDir := ExtractFileDir(StartDir);
  end;

  Candidate := TPath.Combine(TDirectory.GetCurrentDirectory, 'syncthing\syncthing.exe');
  if TFile.Exists(Candidate) then
    Exit(Candidate);
  Candidate := TPath.Combine(TDirectory.GetCurrentDirectory, 'bin\Win64\Release\syncthing\syncthing.exe');
  if TFile.Exists(Candidate) then
    Exit(Candidate);

  Result := '';
end;

function CreateIsolatedSyncthingExe(const ASourceExe, ADataPath: string): string;
var
  BinDir: string;
begin
  BinDir := TPath.Combine(ADataPath, 'syncthing-bin');
  TDirectory.CreateDirectory(BinDir);
  Result := TPath.Combine(BinDir, 'syncthing.exe');
  TFile.Copy(ASourceExe, Result, True);
end;

function AcquireFreeTcpPort: Word;
{$IFDEF MSWINDOWS}
var
  WSAData: TWSAData;
  Sock: TSocket;
  Addr: TSockAddrIn;
  AddrLen: Integer;
begin
  Result := 0;
  if WSAStartup(MAKEWORD(2, 2), WSAData) <> 0 then
    raise Exception.Create('WSAStartup failed while reserving a test port');
  try
    Sock := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if Sock = INVALID_SOCKET then
      raise Exception.Create('socket creation failed while reserving a test port');
    try
      FillChar(Addr, SizeOf(Addr), 0);
      Addr.sin_family := AF_INET;
      Addr.sin_addr.S_addr := inet_addr('127.0.0.1');
      Addr.sin_port := 0;
      if bind(Sock, TSockAddr(Addr), SizeOf(Addr)) <> 0 then
        raise Exception.Create('bind failed while reserving a test port');
      AddrLen := SizeOf(Addr);
      if getsockname(Sock, TSockAddr(Addr), AddrLen) <> 0 then
        raise Exception.Create('getsockname failed while reserving a test port');
      Result := ntohs(Addr.sin_port);
    finally
      closesocket(Sock);
    end;
  finally
    WSACleanup;
  end;
end;
{$ELSE}
begin
  Result := 8384;
end;
{$ENDIF}

function AcquireFreeTcpPorts(ACount: Integer): TArray<Word>;
var
  I, J: Integer;
  Duplicate: Boolean;
begin
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
  begin
    repeat
      Result[I] := AcquireFreeTcpPort;
      Duplicate := False;
      for J := 0 to I - 1 do
        if Result[J] = Result[I] then
        begin
          Duplicate := True;
          Break;
        end;
    until not Duplicate;
  end;
end;

function GetRecentLogText: string;
var
  Entries: TArray<TLogEntry>;
  Entry: TLogEntry;
  Parts: TStringBuilder;
begin
  Entries := Logger.GetMemoryLog;
  Parts := TStringBuilder.Create;
  try
    for Entry in Entries do
    begin
      if Parts.Length > 0 then
        Parts.Append(' | ');
      Parts.Append(Entry.Message);
    end;
    Result := Parts.ToString;
  finally
    Parts.Free;
  end;
end;

// syncthing 的父进程之外还会 re-exec 一个同命令行的子进程，两个都加载着
// DataPath\syncthing-bin\syncthing.exe。优雅关闭后句柄释放是异步的，删除
// 带重试。注意：本单元（TestSyncthingManagement）已按 2026-12-05 机主指令
// 改为固定目录并保留现场，不再调用本函数；保留实现是因为
// TestTaskManagerSmoke.pas 通过 uses 复用它清理自己的临时数据。
procedure DeleteTreeWithRetry(const APath: string; AAttempts: Integer);
var
  I: Integer;
begin
  for I := 1 to AAttempts do
  begin
    if not TDirectory.Exists(APath) then
      Exit;
    try
      TDirectory.Delete(APath, True);
      if not TDirectory.Exists(APath) then
        Exit;
    except
      // syncthing 退出是异步的，句柄释放需要一点时间
    end;
    Sleep(300);
  end;
end;

function FindPythonExe: string;
var
  Candidate: string;
begin
  Candidate := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'py\python.exe');
  if TFile.Exists(Candidate) then
    Result := '"' + Candidate + '"'
  else
    Result := 'python';
end;

function StartHiddenProcess(const ACommandLine, AWorkDir: string;
  out AProcessId: Cardinal): THandle;
{$IFDEF MSWINDOWS}
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  CommandLine: string;
begin
  Result := 0;
  AProcessId := 0;
  FillChar(StartupInfo, SizeOf(StartupInfo), 0);
  StartupInfo.cb := SizeOf(StartupInfo);
  StartupInfo.dwFlags := STARTF_USESHOWWINDOW;
  StartupInfo.wShowWindow := SW_HIDE;
  FillChar(ProcessInfo, SizeOf(ProcessInfo), 0);
  CommandLine := ACommandLine;
  UniqueString(CommandLine);
  if not CreateProcess(nil, PChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW,
    nil, PChar(AWorkDir), StartupInfo, ProcessInfo) then
    raise Exception.CreateFmt('CreateProcess failed with error %d: %s',
      [GetLastError, ACommandLine]);
  Result := ProcessInfo.hProcess;
  AProcessId := ProcessInfo.dwProcessId;
  CloseHandle(ProcessInfo.hThread);
end;
{$ELSE}
begin
  Result := 0;
  AProcessId := 0;
  raise Exception.Create('Hidden subprocesses are only supported on Windows');
end;
{$ENDIF}

procedure WriteDiscoveryTestConfig(const AConfigDir, AListenAddress,
  AApiKey: string; AGuiPort: Word);
var
  FileName: string;
  Doc: IXMLDocument;
  Root, Options, Gui: IXMLNode;
  procedure SetOption(const AName, AValue: string);
  var
    Node: IXMLNode;
  begin
    Node := Options.ChildNodes.FindNode(AName);
    if not Assigned(Node) then
      Node := Options.AddChild(AName);
    Node.Text := AValue;
  end;
  procedure SetGuiValue(const AName, AValue: string);
  var
    Node: IXMLNode;
  begin
    Node := Gui.ChildNodes.FindNode(AName);
    if not Assigned(Node) then
      Node := Gui.AddChild(AName);
    Node.Text := AValue;
  end;
begin
  FileName := TPath.Combine(AConfigDir, 'config.xml');
  Doc := TXMLDocument.Create(nil);
  Doc.Active := True;
  Root := Doc.DocumentElement;
  if not Assigned(Root) then
    Root := Doc.AddChild('configuration');
  Root.Attributes['version'] := '37';

  Options := Root.ChildNodes.FindNode('options');
  if not Assigned(Options) then
    Options := Root.AddChild('options');
  SetOption('listenAddress', AListenAddress);
  SetOption('globalAnnounceEnabled', 'false');
  SetOption('globalAnnounceServer', '');
  SetOption('localAnnounceEnabled', 'false');
  SetOption('natEnabled', 'false');
  SetOption('relaysEnabled', 'false');
  SetOption('urAccepted', '-1');
  SetOption('autoUpgradeIntervalH', '0');
  SetOption('crashReportingEnabled', 'false');
  SetOption('releasesURL', '');
  SetOption('stunServer', '');

  Gui := Root.ChildNodes.FindNode('gui');
  if not Assigned(Gui) then
    Gui := Root.AddChild('gui');
  Gui.Attributes['enabled'] := 'true';
  Gui.Attributes['tls'] := 'false';
  SetGuiValue('address', Format('127.0.0.1:%d', [AGuiPort]));
  SetGuiValue('apikey', AApiKey);
  SetGuiValue('user', 'discovery-test');
  SetGuiValue('password', 'discovery-test');
  Doc.SaveToFile(FileName);
end;

procedure PatchDiscoveryTestListenAddress(const AConfigDir, AListenAddress: string);
var
  FileName: string;
  Doc: IXMLDocument;
  Root, Options: IXMLNode;
  I: Integer;
begin
  FileName := TPath.Combine(AConfigDir, 'config.xml');
  Doc := TXMLDocument.Create(nil);
  Doc.Active := True;
  Doc.LoadFromFile(FileName);
  Root := Doc.DocumentElement;
  Options := Root.ChildNodes.FindNode('options');
  for I := Options.ChildNodes.Count - 1 downto 0 do
    if SameText(Options.ChildNodes[I].NodeName, 'listenAddress') then
      Options.ChildNodes.Delete(I);
  Options.AddChild('listenAddress').Text := AListenAddress;
  Doc.SaveToFile(FileName);
end;

function WaitForDiscoveryTestClient(const AApi: TSyncthingAPI; const ABaseURL,
  AConfigDir, AApiKey: string; ADeadline: UInt64): string;
var
  Status: TSTSystemStatus;
begin
  Result := '';
  AApi.BaseURL := ABaseURL;
  AApi.ApiKey := AApiKey;
  AApi.ConfigPath := AConfigDir;
  AApi.AutoStartEventListener := False;
  AApi.MaxRetries := 0;
  while GetTickCount64 < ADeadline do
  begin
    try
      Status := AApi.GetSystemStatus;
      if Status.MyID <> '' then
        Exit(Status.MyID);
    except
    end;
    Sleep(200);
  end;
  raise Exception.CreateFmt('Syncthing did not become ready at %s. LastError=%s',
    [ABaseURL, AApi.LastError]);
end;

function GetPrivateDiscoveryServerScript: string;
begin
  Result :=
    'import base64, hashlib, http.server, json, ssl, sys, threading, traceback, urllib.parse' + sLineBreak +
    'cert_path, key_path, port, ready_path, log_path, ca_path = sys.argv[1:7]' + sLineBreak +
    'records = {}' + sLineBreak +
    'lock = threading.Lock()' + sLineBreak +
    'alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"' + sLineBreak +
    'def luhn32(value):' + sLineBreak +
    '    factor, total = 1, 0' + sLineBreak +
    '    for char in value:' + sLineBreak +
    '        code = alphabet.index(char)' + sLineBreak +
    '        addend = factor * code' + sLineBreak +
    '        factor = 1 if factor == 2 else 2' + sLineBreak +
    '        total += addend // 32 + addend % 32' + sLineBreak +
    '    return alphabet[(32 - total % 32) % 32]' + sLineBreak +
    'def device_id(cert_der):' + sLineBreak +
    '    raw = base64.b32encode(hashlib.sha256(cert_der).digest()).decode().rstrip("=")' + sLineBreak +
    '    checked = "".join(raw[i:i+13] + luhn32(raw[i:i+13]) for i in range(0, 52, 13))' + sLineBreak +
    '    return "-".join(checked[i:i+7] for i in range(0, 56, 7))' + sLineBreak +
    'def log(line):' + sLineBreak +
    '    with open(log_path, "a", encoding="utf-8") as handle:' + sLineBreak +
    '        handle.write(line + "\\n")' + sLineBreak +
    '        handle.flush()' + sLineBreak +
    'class Handler(http.server.BaseHTTPRequestHandler):' + sLineBreak +
    '    def log_message(self, fmt, *args):' + sLineBreak +
    '        pass' + sLineBreak +
    '    def do_POST(self):' + sLineBreak +
    '        cert_der = self.connection.getpeercert(binary_form=True)' + sLineBreak +
    '        if not cert_der:' + sLineBreak +
    '            self.send_error(403)' + sLineBreak +
    '            return' + sLineBreak +
    '        length = int(self.headers.get("Content-Length", "0"))' + sLineBreak +
    '        payload = json.loads(self.rfile.read(length) or b"{}")' + sLineBreak +
    '        ident = device_id(cert_der)' + sLineBreak +
    '        addresses = payload.get("addresses", [])' + sLineBreak +
    '        with lock:' + sLineBreak +
    '            records[ident] = addresses' + sLineBreak +
    '        log("ANNOUNCE " + ident + " " + json.dumps(addresses))' + sLineBreak +
    '        self.send_response(200)' + sLineBreak +
    '        self.send_header("Content-Length", "0")' + sLineBreak +
    '        self.end_headers()' + sLineBreak +
    '    def do_GET(self):' + sLineBreak +
    '        query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)' + sLineBreak +
    '        ident = query.get("device", [""])[0]' + sLineBreak +
    '        with lock:' + sLineBreak +
    '            addresses = list(records.get(ident, []))' + sLineBreak +
    '        body = json.dumps({"addresses": addresses}, separators=(",", ":")).encode()' + sLineBreak +
    '        log("LOOKUP " + ident + " " + json.dumps(addresses))' + sLineBreak +
    '        self.send_response(200)' + sLineBreak +
    '        self.send_header("Content-Type", "application/json")' + sLineBreak +
    '        self.send_header("Content-Length", str(len(body)))' + sLineBreak +
    '        self.end_headers()' + sLineBreak +
    '        self.wfile.write(body)' + sLineBreak +
    'class Server(http.server.ThreadingHTTPServer):' + sLineBreak +
    '    def get_request(self):' + sLineBreak +
    '        try:' + sLineBreak +
    '            return super().get_request()' + sLineBreak +
    '        except Exception as exc:' + sLineBreak +
    '            log("TLS_ERROR " + repr(exc))' + sLineBreak +
    '            raise' + sLineBreak +
    '    def handle_error(self, request, client_address):' + sLineBreak +
    '        log("ERROR " + traceback.format_exc())' + sLineBreak +
    'server = Server(("127.0.0.1", int(port)), Handler)' + sLineBreak +
    'context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)' + sLineBreak +
    'context.minimum_version = ssl.TLSVersion.TLSv1_2' + sLineBreak +
    'context.load_cert_chain(cert_path, key_path)' + sLineBreak +
    'context.load_verify_locations(cafile=ca_path)' + sLineBreak +
    'context.verify_mode = ssl.CERT_OPTIONAL' + sLineBreak +
    'context.verify_flags |= ssl.VERIFY_X509_PARTIAL_CHAIN' + sLineBreak +
    'server.socket = context.wrap_socket(server.socket, server_side=True)' + sLineBreak +
    'with open(ready_path, "w", encoding="utf-8") as handle:' + sLineBreak +
    '    handle.write("ready")' + sLineBreak +
    'log("READY " + device_id(ssl.PEM_cert_to_DER_cert(open(cert_path).read())))' + sLineBreak +
    'server.serve_forever()';
end;

function GetMockGuiConfigServerScript: string;
begin
  Result :=
    'import http.server, sys' + sLineBreak +
    'port, ready_path, log_path = sys.argv[1:4]' + sLineBreak +
    'class Handler(http.server.BaseHTTPRequestHandler):' + sLineBreak +
    '    def log_message(self, fmt, *args):' + sLineBreak +
    '        pass' + sLineBreak +
    '    def do_POST(self):' + sLineBreak +
    '        length = int(self.headers.get("Content-Length", "0"))' + sLineBreak +
    '        body = self.rfile.read(length).decode("utf-8", "replace")' + sLineBreak +
    '        with open(log_path, "a", encoding="utf-8") as handle:' + sLineBreak +
    '            handle.write(self.path + " " + body + "\\n")' + sLineBreak +
    '            handle.flush()' + sLineBreak +
    '        self.send_response(200)' + sLineBreak +
    '        self.send_header("Content-Length", "0")' + sLineBreak +
    '        self.end_headers()' + sLineBreak +
    'server = http.server.ThreadingHTTPServer(("127.0.0.1", int(port)), Handler)' + sLineBreak +
    'with open(ready_path, "w", encoding="utf-8") as handle:' + sLineBreak +
    '    handle.write("ready")' + sLineBreak +
    'server.serve_forever()';
end;

function TryReadFolderFromConfig(const AConfigPath, AFolderID: string;
  out APaused: Boolean; out AFolderPath: string): Boolean;
var
  Doc: IXMLDocument;
  Root, Node, PausedNode: IXMLNode;
  PausedValue: string;
  I: Integer;
begin
  Result := False;
  APaused := False;
  AFolderPath := '';

  if not TFile.Exists(TPath.Combine(AConfigPath, 'config.xml')) then
    Exit(False);

  Doc := TXMLDocument.Create(nil);
  Doc.Active := True;
  Doc.LoadFromFile(TPath.Combine(AConfigPath, 'config.xml'));
  Root := Doc.DocumentElement;
  if not Assigned(Root) then
    Exit(False);

  for I := 0 to Root.ChildNodes.Count - 1 do
  begin
    Node := Root.ChildNodes[I];
    if SameText(Node.NodeName, 'folder') and SameText(VarToStr(Node.Attributes['id']), AFolderID) then
    begin
      AFolderPath := VarToStr(Node.Attributes['path']);
      PausedValue := VarToStr(Node.Attributes['paused']);
      if PausedValue = '' then
      begin
        PausedNode := Node.ChildNodes.FindNode('paused');
        if Assigned(PausedNode) then
          PausedValue := Trim(PausedNode.Text);
      end;
      APaused := SameText(PausedValue, 'true');
      Exit(True);
    end;
  end;
end;

procedure TTestSyncthingManagement.ConfigureQuietLogger;
var
  L: TLogger;
begin
  L := Logger;
  L.CloseLogFile;
  L.Targets := [ltMemory];
  L.AsyncEnabled := False;
  L.ClearMemoryLog;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_FromConfiguredConfigPath;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(GetSyncthingLiveRoot, 'api-configdir');
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui><ApiKey> test-key-123 </ApiKey></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := TempDir;
      Api.ApiKey := '';

      Assert.IsTrue(Api.LoadApiKey, 'LoadApiKey should succeed when config.xml exists');
      Assert.AreEqual('test-key-123', Api.ApiKey, 'ApiKey should be trimmed and loaded from config.xml');
    finally
      Api.Free;
    end;
  finally
    // 2026-12-05 机主指令：测试结束保留现场（config.xml 供复核），不删目录。
    Assert.IsTrue(TDirectory.Exists(TempDir),
      'test data dir must be retained for review: ' + TempDir);
  end;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_FromConfigXmlFilePath;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(GetSyncthingLiveRoot, 'api-configfile');
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui><ApiKey> file-key-456 </ApiKey></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := ConfigFile;
      Api.ApiKey := '';

      Assert.IsTrue(Api.LoadApiKey,
        'LoadApiKey should succeed when ConfigPath points directly to config.xml');
      Assert.AreEqual('file-key-456', Api.ApiKey,
        'ApiKey should be trimmed and loaded from the config.xml file path');
    finally
      Api.Free;
    end;
  finally
    // 2026-12-05 机主指令：测试结束保留现场（config.xml 供复核），不删目录。
    Assert.IsTrue(TDirectory.Exists(TempDir),
      'test data dir must be retained for review: ' + TempDir);
  end;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(GetSyncthingLiveRoot, 'api-configmissing');
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := TempDir;
      Api.ApiKey := '';

      Assert.IsFalse(Api.LoadApiKey, 'LoadApiKey should fail when config.xml has no api key');
      Assert.AreEqual('', Api.ApiKey, 'ApiKey should remain empty when api key is missing');
    finally
      Api.Free;
    end;
  finally
    // 2026-12-05 机主指令：测试结束保留现场（config.xml 供复核），不删目录。
    Assert.IsTrue(TDirectory.Exists(TempDir),
      'test data dir must be retained for review: ' + TempDir);
  end;
end;

procedure TTestSyncthingManagement.Test_GetDevices_FallsBack_WhenConfigPathPointsToConfigXmlFile;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
  Devices: TObjectList<TSTDevice>;
begin
  TempDir := TPath.Combine(GetSyncthingLiveRoot, 'api-devicesfile');
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<?xml version="1.0" encoding="utf-8"?>' + sLineBreak +
      '<configuration>' + sLineBreak +
      '  <device id="device-file" name="Config Device">' + sLineBreak +
      '    <address>relay://127.0.0.1:23067/?insecure=1</address>' + sLineBreak +
      '  </device>' + sLineBreak +
      '</configuration>' + sLineBreak,
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create('http://127.0.0.1:1', 'test-key');
    try
      Api.ConfigPath := ConfigFile;
      Devices := Api.GetDevices;

      Assert.AreEqual<Integer>(1, Devices.Count,
        'GetDevices should fall back to config.xml when ConfigPath points to the file itself');
      Assert.AreEqual('device-file', Devices[0].DeviceID,
        'Device id should come from config.xml file fallback');
      Assert.AreEqual('Config Device', Devices[0].Name,
        'Device name should come from config.xml file fallback');
      Assert.AreEqual('relay://127.0.0.1:23067/?insecure=1', Devices[0].Addresses[0],
        'Device address should come from config.xml file fallback');
    finally
      Api.Free;
    end;
  finally
    // 2026-12-05 机主指令：测试结束保留现场（config.xml 供复核），不删目录。
    Assert.IsTrue(TDirectory.Exists(TempDir),
      'test data dir must be retained for review: ' + TempDir);
  end;
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_DoesNotOwnProcessByDefault;
var
  Proc: TSyncthingProcess;
begin
  Proc := TSyncthingProcess.Create;
  try
    Assert.IsFalse(Proc.OwnsProcess, 'Fresh process manager should not claim ownership before Start');
  finally
    Proc.Free;
  end;
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_IsSupported_MatchesPlatform;
begin
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TSyncthingProcess.IsSupported, 'Windows build should expose Syncthing process management');
  {$ELSE}
  Assert.IsFalse(TSyncthingProcess.IsSupported,
    'Non-Windows build should expose explicit degraded Syncthing process management');
  {$ENDIF}
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath;
var
  TempDir: string;
  SyncthingExe: string;
  IsolatedSyncthingExe: string;
  Proc: TSyncthingProcess;
begin
  {$IFNDEF MSWINDOWS}
  Assert.IsFalse(TSyncthingProcess.IsSupported,
    'Non-Windows build keeps Syncthing path resolution compile-safe via explicit degraded behavior');
  Exit;
  {$ENDIF}

  SyncthingExe := FindBundledSyncthingExe;
  Assert.IsTrue(TFile.Exists(SyncthingExe),
    'bundled syncthing.exe should be discoverable for directory-path resolution test');

  TempDir := TPath.Combine(GetSyncthingLiveRoot, 'dirpath');
  TDirectory.CreateDirectory(TempDir);
  try
    IsolatedSyncthingExe := CreateIsolatedSyncthingExe(SyncthingExe, TempDir);

    Proc := TSyncthingProcess.Create;
    try
      Proc.SyncthingPath := TPath.GetDirectoryName(IsolatedSyncthingExe);
      Assert.IsTrue(Proc.FindSyncthing,
        'FindSyncthing should accept a directory path and resolve syncthing.exe inside it');
      Assert.AreEqual(IsolatedSyncthingExe, Proc.SyncthingPath,
        'Resolved SyncthingPath should point at syncthing.exe inside the configured directory');
    finally
      Proc.Free;
    end;
  finally
    // 2026-12-05 机主指令：测试结束保留现场（config.xml 供复核），不删目录。
    Assert.IsTrue(TDirectory.Exists(TempDir),
      'test data dir must be retained for review: ' + TempDir);
  end;
end;

procedure TTestSyncthingManagement.Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig;
var
  DataPath: string;
  SyncPath: string;
  SyncthingExe: string;
  IsolatedSyncthingExe: string;
  ConfigPath: string;
  BaseURL: string;
  GuiPort: Word;
  StageFile: string;
  Manager: TTaskManager;
  RemoteData: TRemoteTaskData;
  Task: TOmniTask;
  Deadline: UInt64;
  Found: Boolean;
  Paused: Boolean;
  FolderPath: string;
  procedure MarkStage(const AStage: string);
  begin
    if StageFile <> '' then
      TFile.WriteAllText(StageFile, AStage, TEncoding.UTF8);
  end;
begin
  if not TSyncthingProcess.IsSupported then
  begin
    Assert.IsFalse(TSyncthingProcess.IsSupported,
      'Non-Windows build keeps Syncthing integration test compile-safe via explicit degraded behavior');
    Exit;
  end;

  ConfigureQuietLogger;
  DataPath := TPath.Combine(GetSyncthingLiveRoot, 'remote-task');
  // config.db / stage.txt 是每轮重写的信号文件，先清掉避免残留干扰。
  // syncthing 自己的 config.xml / cert.pem 保留，路径固定便于防火墙复用。
  ResetSignalFile(TPath.Combine(DataPath, 'stage.txt'));
  SyncPath := TPath.Combine(DataPath, 'sync-root');
  ConfigPath := TPath.Combine(DataPath, 'syncthing-config');
  StageFile := TPath.Combine(DataPath, 'stage.txt');
  SyncthingExe := FindBundledSyncthingExe;

  Assert.IsTrue(TFile.Exists(SyncthingExe), 'bundled syncthing.exe should be discoverable for integration test');

  TDirectory.CreateDirectory(SyncPath);
  TDirectory.CreateDirectory(ConfigPath);
  IsolatedSyncthingExe := CreateIsolatedSyncthingExe(SyncthingExe, DataPath);
  GuiPort := AcquireFreeTcpPort;
  BaseURL := Format('http://127.0.0.1:%d', [GuiPort]);

  Manager := nil;
  try
    MarkStage('manager-create');
    Manager := TTaskManager.Create(DataPath);
    Manager.ConfigureSyncthingPaths(IsolatedSyncthingExe, ConfigPath, BaseURL);

    FillChar(RemoteData, SizeOf(RemoteData), 0);
    RemoteData.FolderID := 'remote-test-' + FormatDateTime('hhnnsszzz', Now);
    RemoteData.FolderLabel := 'Remote Smoke Test';
    RemoteData.LocalPath := SyncPath;
    RemoteData.Enabled := True;
    SetLength(RemoteData.DeviceIDs, 1);
    RemoteData.DeviceIDs[0] := 'DUMMY-DEVICE-ID-FOR-TEST';

    Task := Manager.AddRemoteTask(RemoteData);
    Assert.IsNotNull(Task, 'Remote task should be created');

    MarkStage('start-remote-task');
    Manager.StartRemoteTask(Task.ID);
    MarkStage('started-remote-task');
    Assert.AreEqual(Ord(otsRunning), Ord(Task.Status),
      'Remote task should enter running state after start. BaseURL=' + BaseURL +
      ' ConfigPath=' + ConfigPath +
      ' ApiError=' + Manager.SyncthingAPI.LastError +
      ' Logs: ' + GetRecentLogText);

    Deadline := GetTickCount64 + 15000;
    Found := False;
    while GetTickCount64 < Deadline do
    begin
      if TryReadFolderFromConfig(ConfigPath, RemoteData.FolderID, Paused, FolderPath) then
      begin
        Found := True;
        Break;
      end;
      Sleep(250);
    end;

    Assert.IsTrue(Found, 'Remote folder should be written to Syncthing config.xml' +
      ' | BaseURL=' + BaseURL +
      ' | api.BaseURL=' + Manager.SyncthingAPI.BaseURL +
      ' | api.ConfigPath=' + Manager.SyncthingAPI.ConfigPath +
      ' | ApiError=' + Manager.SyncthingAPI.LastError +
      ' | Logs: ' + GetRecentLogText);
    Assert.IsFalse(Paused, 'Folder should be active after StartRemoteTask');
    Assert.AreEqual(SyncPath, FolderPath, 'Folder path should match remote task local path');

    MarkStage('stop-remote-task');
    Manager.StopRemoteTask(Task.ID);
    MarkStage('stopped-remote-task');
    Assert.AreEqual(Ord(otsPaused), Ord(Task.Status), 'Remote task should enter paused state after stop');

    Assert.IsTrue(TryReadFolderFromConfig(ConfigPath, RemoteData.FolderID, Paused, FolderPath),
      'Remote folder should remain present after pause');
    Assert.IsTrue(Paused, 'Folder should be paused after StopRemoteTask' +
      ' | ApiError=' + Manager.SyncthingAPI.LastError +
      ' | Logs: ' + GetRecentLogText);

    MarkStage('disconnect-api');
    Manager.SyncthingAPI.OnEvent := nil;
    Manager.SyncthingAPI.OnError := nil;
    Manager.SyncthingAPI.Disconnect;
    MarkStage('disconnected-api');
  finally
    MarkStage('before-manager-free');
    Manager.Free;
    MarkStage('after-manager-free');
    ConfigureQuietLogger;
    // 2026-12-05 机主指令：目录与 syncthing config/证书/exe 保留不删，
    // 路径固定后防火墙只授权一次，现场可直接打开复核。
    Assert.IsTrue(TDirectory.Exists(DataPath),
      'test data dir must be retained for review: ' + DataPath + ' Stage=' + StageFile);
  end;
end;

procedure TTestSyncthingManagement.Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync;
var
  DataPath, RootA, RootB, ConfigA, ConfigB, SyncA, SyncB: string;
  SourceExe, ExeA, ExeB, BaseA, BaseB, KeyA, KeyB: string;
  IdA, IdB, DiscoveryUrl, FolderID, SourceFile, TargetFile, Payload: string;
  ScriptPath, ReadyPath, DiscoveryLogPath, CaBundlePath, EvidenceDir, Xml, DiscoveryLog: string;
  Ports: TArray<Word>;
  ProcA, ProcB: TSyncthingProcess;
  ApiA, ApiB: TSyncthingAPI;
  PythonHandle: THandle;
  PythonProcessId: Cardinal;
  UB: TDeepBaseManager;
  OriginalDiscovery, OriginalRelay: string;
  OriginalAirGap: Boolean;
  InitializedHere, ConfigCaptured: Boolean;
  Device: TSTDevice;
  Folder: TSTFolder;
  PeerAddresses, FolderDevices: TArray<string>;
  Connection: TJSONObject;
  ConnectedA, ConnectedB, Synced: Boolean;
  SourceHash, TargetHash, ProofOut: string;
  SyncStartedAt, SyncCompletedAt: TDateTime;
  ProofData: TJSONObject;
  ProofSize: Integer;
  Deadline: UInt64;
  function IsoUtc(const AValue: TDateTime): string;
  begin
    Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz"Z"',
      TTimeZone.Local.ToUniversalTime(AValue), TFormatSettings.Invariant);
  end;
  function ReadDiscoveryLog: string;
  begin
    Result := '';
    if TFile.Exists(DiscoveryLogPath) then
      try
        Result := TFile.ReadAllText(DiscoveryLogPath);
      except
      end;
  end;
begin
  if not TSyncthingProcess.IsSupported then
  begin
    Assert.IsFalse(TSyncthingProcess.IsSupported,
      'Non-Windows build keeps private-discovery integration compile-safe via explicit degraded behavior');
    Exit;
  end;

  ConfigureQuietLogger;
  // 2026-12-05 机主指令：不放系统 TEMP，固定在仓库 out\syncthing-live 下；
  // 两个客户端各用 a / b 两个不同目录，exe 副本路径固定 → 防火墙只授权一次。
  DataPath := TPath.Combine(GetSyncthingLiveRoot, 'private-discovery');
  RootA := TPath.Combine(DataPath, 'a');
  RootB := TPath.Combine(DataPath, 'b');
  ConfigA := TPath.Combine(RootA, 'config');
  ConfigB := TPath.Combine(RootB, 'config');
  SyncA := TPath.Combine(RootA, 'sync');
  SyncB := TPath.Combine(RootB, 'sync');
  ScriptPath := TPath.Combine(DataPath, 'private_discosrv.py');
  ReadyPath := TPath.Combine(DataPath, 'discovery-ready');
  DiscoveryLogPath := TPath.Combine(DataPath, 'discovery.log');
  CaBundlePath := TPath.Combine(DataPath, 'client-certs.pem');
  KeyA := 'private-discovery-key-a';
  KeyB := 'private-discovery-key-b';
  PythonHandle := 0;
  PythonProcessId := 0;
  ProcA := nil;
  ProcB := nil;
  ApiA := nil;
  ApiB := nil;
  InitializedHere := False;
  ConfigCaptured := False;
  OriginalDiscovery := '';
  OriginalRelay := '';
  OriginalAirGap := False;
  UB := nil;
  try
    TDirectory.CreateDirectory(DataPath);
    // 固定目录会跨轮次复用，先清本轮信号文件，否则：
    // ready 残留 → while-not-exists 直接通过；append 日志残留 → 断言读到旧
    // ANNOUNCE/LOOKUP；上一轮的 discovered.txt 残留 → 文件同步比对假绿。
    ResetSignalFile(ReadyPath);
    ResetSignalFile(DiscoveryLogPath);
    ResetSignalFile(TPath.Combine(SyncA, 'discovered.txt'));
    ResetSignalFile(TPath.Combine(SyncB, 'discovered.txt'));
    UB := DeepBase.Manager.DeepBase;
    Assert.IsNotNull(UB, 'DeepBase manager should be available');
    if not UB.IsInitialized then
    begin
      Assert.IsTrue(UB.InitializeWithDB(TPath.Combine(DataPath, 'config.db')),
        'DeepBase must initialize for private discovery test: ' + UB.LastError);
      InitializedHere := True;
    end;
    OriginalAirGap := GetConfigBool('Network.AirGappedMode', False);
    OriginalDiscovery := GetConfig('Network.DiscoveryServer', '');
    OriginalRelay := GetConfig('Network.RelayServer', '');
    ConfigCaptured := True;
    SetConfigBool('Network.AirGappedMode', True);
    SetConfig('Network.DiscoveryServer', '');
    SetConfig('Network.RelayServer', '');

    SourceExe := FindBundledSyncthingExe;
    Assert.IsTrue(TFile.Exists(SourceExe),
      'bundled syncthing.exe should be discoverable for private discovery test');
    TDirectory.CreateDirectory(SyncA);
    TDirectory.CreateDirectory(SyncB);
    TDirectory.CreateDirectory(ConfigA);
    TDirectory.CreateDirectory(ConfigB);
    ExeA := CreateIsolatedSyncthingExe(SourceExe, RootA);
    ExeB := CreateIsolatedSyncthingExe(SourceExe, RootB);
    Ports := AcquireFreeTcpPorts(5);
    BaseA := Format('http://127.0.0.1:%d', [Ports[2]]);
    BaseB := Format('http://127.0.0.1:%d', [Ports[3]]);
    WriteDiscoveryTestConfig(ConfigA, Format('tcp://127.0.0.1:%d', [Ports[0]]),
      KeyA, Ports[2]);
    WriteDiscoveryTestConfig(ConfigB, Format('tcp://127.0.0.1:%d', [Ports[1]]),
      KeyB, Ports[3]);

    ProcA := TSyncthingProcess.Create;
    ProcA.SyncthingPath := ExeA;
    ProcA.ConfigPath := ConfigA;
    ProcA.GUIAddress := BaseA;
    ProcA.AutoRestart := False;
    ProcB := TSyncthingProcess.Create;
    ProcB.SyncthingPath := ExeB;
    ProcB.ConfigPath := ConfigB;
    ProcB.GUIAddress := BaseB;
    ProcB.AutoRestart := False;
    Assert.IsTrue(ProcA.Start, 'first private-discovery client failed to start: ' + ProcA.LastError);
    Assert.IsTrue(ProcB.Start, 'second private-discovery client failed to start: ' + ProcB.LastError);

    ApiA := TSyncthingAPI.Create(BaseA, KeyA);
    ApiB := TSyncthingAPI.Create(BaseB, KeyB);
    IdA := WaitForDiscoveryTestClient(ApiA, BaseA, ConfigA, KeyA, GetTickCount64 + 20000);
    IdB := WaitForDiscoveryTestClient(ApiB, BaseB, ConfigB, KeyB, GetTickCount64 + 20000);
    Assert.AreNotEqual(IdA, IdB, 'Private discovery clients must have distinct device IDs');
    Assert.IsTrue(ProcA.Stop, 'first private-discovery client failed to stop cleanly');
    Assert.IsTrue(ProcB.Stop, 'second private-discovery client failed to stop cleanly');
    Assert.IsTrue(TFile.Exists(TPath.Combine(ConfigA, 'cert.pem')),
      'Syncthing should generate the device certificate used by the private discovery service');
    Assert.IsTrue(TFile.Exists(TPath.Combine(ConfigA, 'key.pem')),
      'Syncthing should generate the device key used by the private discovery service');

    TFile.WriteAllText(ScriptPath, GetPrivateDiscoveryServerScript, TEncoding.UTF8);
    TFile.WriteAllText(CaBundlePath,
      TFile.ReadAllText(TPath.Combine(ConfigA, 'cert.pem')) + sLineBreak +
      TFile.ReadAllText(TPath.Combine(ConfigB, 'cert.pem')), TEncoding.ASCII);
    PythonHandle := StartHiddenProcess(Format(
      '%s -u "%s" "%s" "%s" %d "%s" "%s" "%s"',
      [FindPythonExe, ScriptPath, TPath.Combine(ConfigA, 'cert.pem'),
       TPath.Combine(ConfigA, 'key.pem'), Ports[4], ReadyPath, DiscoveryLogPath,
       CaBundlePath]),
      DataPath, PythonProcessId);
    Deadline := GetTickCount64 + 10000;
    while not TFile.Exists(ReadyPath) do
    begin
      if WaitForSingleObject(PythonHandle, 0) = WAIT_OBJECT_0 then
        raise Exception.Create('Private discovery server exited before readiness: ' + ReadDiscoveryLog);
      if GetTickCount64 >= Deadline then
        raise Exception.Create('Private discovery server did not become ready: ' + ReadDiscoveryLog);
      Sleep(100);
    end;
    Assert.IsTrue(ReadDiscoveryLog.Contains('READY ' + IdA),
      'Private discovery server certificate must match the pinned client A device ID: ' +
      ReadDiscoveryLog);

    DiscoveryUrl := Format('https://127.0.0.1:%d/?id=%s', [Ports[4], IdA]);
    SetConfig('Network.DiscoveryServer', DiscoveryUrl);
    SetConfig('Network.RelayServer', '');
    Assert.IsTrue(ApiA.EnsureAirGappedOptions,
      'Air-Gapped options must accept the explicit pinned private discovery service');
    Assert.IsTrue(ApiB.EnsureAirGappedOptions,
      'Air-Gapped options must accept the explicit pinned private discovery service');
    Xml := TFile.ReadAllText(TPath.Combine(ConfigA, 'config.xml'));
    Assert.IsTrue(Xml.Contains('<globalAnnounceEnabled>true</globalAnnounceEnabled>'),
      'Production Air-Gap writer must enable the explicit private discovery service');
    Assert.IsTrue(Xml.Contains('<globalAnnounceServer>' + DiscoveryUrl + '</globalAnnounceServer>'),
      'Production Air-Gap writer must preserve the validated certificate pin');
    Assert.IsTrue(Xml.Contains('<localAnnounceEnabled>false</localAnnounceEnabled>'),
      'Production Air-Gap writer must keep LAN discovery disabled');
    Xml := TFile.ReadAllText(TPath.Combine(ConfigB, 'config.xml'));
    Assert.IsTrue(Xml.Contains('<globalAnnounceEnabled>true</globalAnnounceEnabled>'),
      'Production Air-Gap writer must enable the explicit private discovery service');
    Assert.IsTrue(Xml.Contains('<globalAnnounceServer>' + DiscoveryUrl + '</globalAnnounceServer>'),
      'Production Air-Gap writer must preserve the validated certificate pin');
    Assert.IsTrue(Xml.Contains('<localAnnounceEnabled>false</localAnnounceEnabled>'),
      'Production Air-Gap writer must keep LAN discovery disabled');

    PatchDiscoveryTestListenAddress(ConfigA, Format('tcp://127.0.0.1:%d', [Ports[0]]));
    PatchDiscoveryTestListenAddress(ConfigB, Format('tcp://127.0.0.1:%d', [Ports[1]]));

    Assert.IsTrue(ProcA.Start, 'first private-discovery client failed to restart: ' + ProcA.LastError);
    Assert.IsTrue(ProcB.Start, 'second private-discovery client failed to restart: ' + ProcB.LastError);
    WaitForDiscoveryTestClient(ApiA, BaseA, ConfigA, KeyA, GetTickCount64 + 20000);
    WaitForDiscoveryTestClient(ApiB, BaseB, ConfigB, KeyB, GetTickCount64 + 20000);

    Device := TSTDevice.Create;
    try
      Device.DeviceID := IdB;
      Device.Name := 'Private Discovery B';
      Device.Compression := 'metadata';
      SetLength(PeerAddresses, 1);
      PeerAddresses[0] := 'dynamic';
      Device.Addresses := PeerAddresses;
      Assert.IsTrue(ApiA.AddDevice(Device),
        'Client A must register client B without a static address: ' + ApiA.LastError);
    finally
      Device.Free;
    end;
    Device := TSTDevice.Create;
    try
      Device.DeviceID := IdA;
      Device.Name := 'Private Discovery A';
      Device.Compression := 'metadata';
      SetLength(PeerAddresses, 1);
      PeerAddresses[0] := 'dynamic';
      Device.Addresses := PeerAddresses;
      Assert.IsTrue(ApiB.AddDevice(Device),
        'Client B must register client A without a static address: ' + ApiB.LastError);
    finally
      Device.Free;
    end;

    FolderID := 'private-discovery';
    Folder := TSTFolder.Create;
    try
      Folder.FolderID := FolderID;
      Folder.DisplayLabel := 'Private Discovery';
      Folder.Path := SyncA;
      SetLength(FolderDevices, 2);
      FolderDevices[0] := IdA;
      FolderDevices[1] := IdB;
      Folder.Devices := FolderDevices;
      Assert.IsTrue(ApiA.AddFolder(Folder),
        'Client A must create the shared folder: ' + ApiA.LastError);
    finally
      Folder.Free;
    end;
    Folder := TSTFolder.Create;
    try
      Folder.FolderID := FolderID;
      Folder.DisplayLabel := 'Private Discovery';
      Folder.Path := SyncB;
      SetLength(FolderDevices, 2);
      FolderDevices[0] := IdA;
      FolderDevices[1] := IdB;
      Folder.Devices := FolderDevices;
      Assert.IsTrue(ApiB.AddFolder(Folder),
        'Client B must create the shared folder: ' + ApiB.LastError);
    finally
      Folder.Free;
    end;

    Deadline := GetTickCount64 + 30000;
    while GetTickCount64 < Deadline do
    begin
      DiscoveryLog := ReadDiscoveryLog;
      if DiscoveryLog.Contains('ANNOUNCE ' + IdA) and
         DiscoveryLog.Contains('ANNOUNCE ' + IdB) and
         DiscoveryLog.Contains('LOOKUP ') then
        Break;
      Sleep(250);
    end;

    Deadline := GetTickCount64 + 45000;
    ConnectedA := False;
    ConnectedB := False;
    while GetTickCount64 < Deadline do
    begin
      try
        Connection := ApiA.GetConnectionStatus(IdB);
        try
          ConnectedA := Connection.GetValue<Boolean>('connected', False);
        finally
          Connection.Free;
        end;
        Connection := ApiB.GetConnectionStatus(IdA);
        try
          ConnectedB := Connection.GetValue<Boolean>('connected', False);
        finally
          Connection.Free;
        end;
      except
      end;
      if ConnectedA and ConnectedB then
        Break;
      Sleep(500);
    end;
    DiscoveryLog := ReadDiscoveryLog;
    Assert.IsTrue(ConnectedA and ConnectedB,
      'Both clients must connect through private discovery. Logs: ' + DiscoveryLog +
      ' | A: ' + ApiA.LastError + ' | B: ' + ApiB.LastError);
    Assert.IsTrue(DiscoveryLog.Contains('ANNOUNCE ' + IdA),
      'Client A must announce to the private discovery service: ' + DiscoveryLog);
    Assert.IsTrue(DiscoveryLog.Contains('ANNOUNCE ' + IdB),
      'Client B must announce to the private discovery service: ' + DiscoveryLog);
    Assert.IsTrue(DiscoveryLog.Contains('LOOKUP '),
      'At least one client must resolve a dynamic peer through the private service: ' + DiscoveryLog);
    Assert.IsTrue(
      DiscoveryLog.Contains('LOOKUP ' + IdA + ' ["' + Format('tcp://127.0.0.1:%d', [Ports[0]]) + '"]') or
      DiscoveryLog.Contains('LOOKUP ' + IdB + ' ["' + Format('tcp://127.0.0.1:%d', [Ports[1]]) + '"]'),
      'A lookup must return a peer listener discovered through the private service: ' + DiscoveryLog);

    SourceFile := TPath.Combine(SyncA, 'discovered.txt');
    TargetFile := TPath.Combine(SyncB, 'discovered.txt');
    Payload := 'private discovery synchronized payload';
    SyncStartedAt := Now;
    TFile.WriteAllText(SourceFile, Payload, TEncoding.UTF8);
    Assert.IsTrue(ApiA.ScanFolder(FolderID), 'Client A must rescan the shared folder');
    Deadline := GetTickCount64 + 30000;
    Synced := False;
    while GetTickCount64 < Deadline do
    begin
      try
        if TFile.Exists(TargetFile) and
           (TFile.ReadAllText(TargetFile, TEncoding.UTF8) = Payload) then
        begin
          Synced := True;
          Break;
        end;
      except
      end;
      Sleep(250);
    end;
    Assert.IsTrue(Synced,
      'A file created after discovery must synchronize to client B. Logs: ' + ReadDiscoveryLog);

    SyncCompletedAt := Now;
    SourceHash := TFileHasher.ComputeSHA256(SourceFile);
    TargetHash := TFileHasher.ComputeSHA256(TargetFile);
    Assert.IsTrue(SourceHash <> '', 'Source file must produce a SHA-256 digest');
    Assert.AreEqual(SourceHash, TargetHash,
      'Both ends of the synchronized file must hash identically');

    ProofOut := GetEnvironmentVariable('DEEPSYNC_SYNC_PROOF_OUT');
    if ProofOut <> '' then
    begin
      ProofData := TJSONObject.Create;
      try
        ProofSize := Length(TFile.ReadAllBytes(SourceFile));
        ProofData.AddPair('source_path', SourceFile);
        ProofData.AddPair('target_path', TargetFile);
        ProofData.AddPair('source_sha256', SourceHash);
        ProofData.AddPair('target_sha256', TargetHash);
        ProofData.AddPair('size_bytes', TJSONNumber.Create(ProofSize));
        ProofData.AddPair('started_at', IsoUtc(SyncStartedAt));
        ProofData.AddPair('completed_at', IsoUtc(SyncCompletedAt));
        TDirectory.CreateDirectory(TPath.GetDirectoryName(ProofOut));
        TFile.WriteAllText(ProofOut, ProofData.ToJSON, TEncoding.UTF8);
      finally
        ProofData.Free;
      end;
    end;
  finally
    FreeAndNil(ApiB);
    FreeAndNil(ApiA);
    FreeAndNil(ProcB);
    FreeAndNil(ProcA);
    if PythonHandle <> 0 then
    begin
      if WaitForSingleObject(PythonHandle, 0) <> WAIT_OBJECT_0 then
      begin
        TerminateProcess(PythonHandle, 0);
        WaitForSingleObject(PythonHandle, 5000);
      end;
      CloseHandle(PythonHandle);
    end;
    try
      EvidenceDir := GetEnvironmentVariable('DEEPSYNC_TEST_EVIDENCE_DIR');
      if EvidenceDir <> '' then
      begin
        TDirectory.CreateDirectory(EvidenceDir);
        if TFile.Exists(DiscoveryLogPath) then
          TFile.Copy(DiscoveryLogPath, TPath.Combine(EvidenceDir, 'private_discovery_server.log'), True);
        if TFile.Exists(TPath.Combine(ConfigA, 'config.xml')) then
          TFile.Copy(TPath.Combine(ConfigA, 'config.xml'),
            TPath.Combine(EvidenceDir, 'private_discovery_client_a.xml'), True);
        if TFile.Exists(TPath.Combine(ConfigB, 'config.xml')) then
          TFile.Copy(TPath.Combine(ConfigB, 'config.xml'),
            TPath.Combine(EvidenceDir, 'private_discovery_client_b.xml'), True);
      end;
    except
    end;
    try
      if ConfigCaptured then
      begin
        SetConfigBool('Network.AirGappedMode', OriginalAirGap);
        SetConfig('Network.DiscoveryServer', OriginalDiscovery);
        SetConfig('Network.RelayServer', OriginalRelay);
      end;
      if InitializedHere then
        UB.Finalize;
    finally
      ConfigureQuietLogger;
      // 2026-12-05 机主指令：a/b 两个目录与其中的 config/证书/exe 全部保留，
      // 供复核与防火墙授权复用；不再因「目录被删掉」间接判断有无孤儿进程。
      Assert.IsTrue(TDirectory.Exists(RootA) and TDirectory.Exists(RootB),
        'both private discovery client dirs must be retained for review: ' + DataPath);
    end;
  end;
end;

procedure TTestSyncthingManagement.Test_AddDevice_RuntimeAddresses_FollowAirGapAddressPolicy;
const
  PrivateAddress = 'tcp://10.0.0.5:22000';
  PublicAddress = 'tcp://8.8.8.8:22000';
var
  DataPath, ScriptPath, ReadyPath, LogPath, LogLine: string;
  Port: Word;
  PythonHandle: THandle;
  PythonProcessId: Cardinal;
  UB: TDeepBaseManager;
  OriginalAirGap: Boolean;
  InitializedHere, ConfigCaptured: Boolean;
  Api: TSyncthingAPI;
  Device: TSTDevice;
  Addresses, CallerAddresses, LogLines: TArray<string>;
  Deadline: UInt64;

  function LastLoggedBody: string;
  var
    Lines: TArray<string>;
  begin
    Result := '';
    if not TFile.Exists(LogPath) then
      Exit;
    Lines := TFile.ReadAllLines(LogPath, TEncoding.UTF8);
    if Length(Lines) > 0 then
      Result := Lines[High(Lines)];
  end;

  function AirGappedDevice(const AAddresses: TArray<string>): TSTDevice;
  begin
    Result := TSTDevice.Create;
    Result.DeviceID := 'MOCK-DEVICE-RUNTIME-ADDRESS';
    Result.Name := 'Runtime Address Policy';
    Result.Compression := 'metadata';
    Result.Addresses := AAddresses;
  end;
begin
  PythonHandle := 0;
  PythonProcessId := 0;
  InitializedHere := False;
  ConfigCaptured := False;
  OriginalAirGap := False;
  Api := nil;
  UB := nil;
  DataPath := TPath.Combine(GetSyncthingLiveRoot, 'add-device-policy');
  ScriptPath := TPath.Combine(DataPath, 'mock_gui_config.py');
  ReadyPath := TPath.Combine(DataPath, 'gui-ready');
  LogPath := TPath.Combine(DataPath, 'gui-post.log');
  try
    TDirectory.CreateDirectory(DataPath);
    // 清本轮信号：ready 残留会让等待直接通过，append 日志残留会让
    // LastLoggedBody 读到上一轮的请求，造成断言假绿。
    ResetSignalFile(ReadyPath);
    ResetSignalFile(LogPath);
    UB := DeepBase.Manager.DeepBase;
    Assert.IsNotNull(UB, 'DeepBase manager should be available');
    if not UB.IsInitialized then
    begin
      Assert.IsTrue(UB.InitializeWithDB(TPath.Combine(DataPath, 'config.db')),
        'DeepBase must initialize for the runtime address policy test: ' + UB.LastError);
      InitializedHere := True;
    end;
    OriginalAirGap := GetConfigBool('Network.AirGappedMode', False);
    ConfigCaptured := True;
    SetConfigBool('Network.AirGappedMode', True);

    Port := AcquireFreeTcpPort;
    TFile.WriteAllText(ScriptPath, GetMockGuiConfigServerScript, TEncoding.UTF8);
    PythonHandle := StartHiddenProcess(Format('%s -u "%s" %d "%s" "%s"',
      [FindPythonExe, ScriptPath, Port, ReadyPath, LogPath]), DataPath, PythonProcessId);
    Deadline := GetTickCount64 + 10000;
    while not TFile.Exists(ReadyPath) do
    begin
      if WaitForSingleObject(PythonHandle, 0) = WAIT_OBJECT_0 then
        raise Exception.Create('Mock Syncthing GUI server exited before readiness');
      if GetTickCount64 >= Deadline then
        raise Exception.Create('Mock Syncthing GUI server did not become ready');
      Sleep(50);
    end;

    Api := TSyncthingAPI.Create(Format('http://127.0.0.1:%d', [Port]), 'mock-key');

    SetLength(Addresses, 4);
    Addresses[0] := 'dynamic';
    Addresses[1] := PrivateAddress;
    Addresses[2] := 'relay://10.0.0.9:22067/?id=' + StringOfChar('A', 56);
    Addresses[3] := PublicAddress;
    Device := AirGappedDevice(Addresses);
    try
      Assert.IsTrue(Api.AddDevice(Device),
        'AddDevice must post to the running Syncthing config: ' + Api.LastError);
      CallerAddresses := Device.Addresses;
      Assert.AreEqual(Length(Addresses), Length(CallerAddresses),
        'AddDevice must not mutate the caller''s device addresses');
    finally
      Device.Free;
    end;
    LogLine := LastLoggedBody;
    Assert.IsTrue(LogLine.StartsWith('/rest/config/devices '),
      'AddDevice must post a single device: ' + LogLine);
    Assert.IsTrue(LogLine.Contains('"dynamic"') and LogLine.Contains(PrivateAddress),
      'Air-Gap must keep dynamic discovery and private literals: ' + LogLine);
    Assert.IsFalse(LogLine.Contains('relay://'),
      'Air-Gap must drop device-level relay anchors at runtime: ' + LogLine);
    Assert.IsFalse(LogLine.Contains('8.8.8.8'),
      'Air-Gap must drop public literals at runtime: ' + LogLine);

    SetLength(Addresses, 1);
    Addresses[0] := PublicAddress;
    Device := AirGappedDevice(Addresses);
    try
      Assert.IsTrue(Api.AddDevice(Device), 'Fallback write must still succeed: ' + Api.LastError);
    finally
      Device.Free;
    end;
    LogLine := LastLoggedBody;
    Assert.IsTrue(LogLine.StartsWith('/rest/config/devices ') and
      LogLine.Contains('"addresses":["dynamic"]') and not LogLine.Contains('8.8.8.8'),
      'A device left without compliant addresses must fall back to dynamic discovery: ' + LogLine);

    SetConfigBool('Network.AirGappedMode', False);
    Device := AirGappedDevice(Addresses);
    try
      Assert.IsTrue(Api.AddDevice(Device),
        'AddDevice outside Air-Gap must still post addresses: ' + Api.LastError);
    finally
      Device.Free;
    end;
    LogLines := TFile.ReadAllLines(LogPath, TEncoding.UTF8);
    Assert.IsTrue(LogLines[High(LogLines)].Contains(PublicAddress),
      'Outside Air-Gap mode AddDevice must not rewrite caller addresses: ' + LogLines[High(LogLines)]);
  finally
    FreeAndNil(Api);
    if PythonHandle <> 0 then
    begin
      if WaitForSingleObject(PythonHandle, 0) <> WAIT_OBJECT_0 then
      begin
        TerminateProcess(PythonHandle, 0);
        WaitForSingleObject(PythonHandle, 5000);
      end;
      CloseHandle(PythonHandle);
    end;
    try
      if ConfigCaptured then
        SetConfigBool('Network.AirGappedMode', OriginalAirGap);
      if InitializedHere then
        UB.Finalize;
    finally
      ConfigureQuietLogger;
      // 2026-12-05 机主指令：目录保留不删，日志与配置供复核。
      Assert.IsTrue(TDirectory.Exists(DataPath),
        'test data dir must be retained for review: ' + DataPath);
    end;
  end;
end;

procedure TTestSyncthingManagement.Test_ExtractHomeArgument_ParsesQuotedAndInlineForms;
begin
  Assert.AreEqual('D:\Programs\Syncthing\home',
    TSyncthingProcess.ExtractHomeArgument(
      '"D:\Programs\Syncthing\syncthing-windows-amd64-v2.1.0\syncthing.exe" serve ' +
      '--no-browser --no-restart --gui-address=http://127.0.0.1:8384 ' +
      '--home="D:\Programs\Syncthing\home"'),
    'quoted --home= value must be extracted');
  Assert.AreEqual('D:\a b\home',
    TSyncthingProcess.ExtractHomeArgument('syncthing.exe serve --home "D:\a b\home"'),
    'space-separated --home value with quotes must be extracted');
  Assert.AreEqual('C:\h',
    TSyncthingProcess.ExtractHomeArgument('syncthing.exe -home C:\h'),
    'single-dash -home value must be extracted');
  Assert.AreEqual('',
    TSyncthingProcess.ExtractHomeArgument('syncthing.exe serve --no-browser'),
    'command line without --home must yield an empty string');
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_AdoptsRunningLocalInstanceAndPersistsPaths;
var
  DataPath, Stamp, ForeignHome, ManagedConfig, ForeignExe, ManagedExe: string;
  ForeignKey, ManagedKey, BaseURL, DeviceID: string;
  Ports: TArray<Word>;
  ForeignProc, Adopter: TSyncthingProcess;
  Api: TSyncthingAPI;
  Manager: TTaskManager;
  UB: TDeepBaseManager;
  InitializedHere: Boolean;
  OriginalPath, OriginalConfigPath: string;
  OriginalAirGap: Boolean;
  OriginalDiscovery, OriginalRelay: string;
  ManagerDataPath, SourceExe: string;
begin
  if not TSyncthingProcess.IsSupported then
  begin
    Assert.IsFalse(TSyncthingProcess.IsSupported,
      'Non-Windows build keeps instance adoption test compile-safe via explicit degraded behavior');
    Exit;
  end;

  ConfigureQuietLogger;
  DataPath := TPath.Combine(GetSyncthingLiveRoot, 'adopt-instance');
  // exe 副本路径必须固定（Windows 防火墙按路径授权）；每次只换 home / config 目录，
  // 避免上一轮异常残留的进程持有 syncthing.lock 把本轮启动挡住。
  Stamp := FormatDateTime('yyyymmddhhnnsszzz', Now);
  ForeignHome := TPath.Combine(DataPath, 'foreign-home-' + Stamp);
  ManagedConfig := TPath.Combine(DataPath, 'managed-config-' + Stamp);
  ManagerDataPath := TPath.Combine(DataPath, 'manager-' + Stamp);
  ForeignExe := TPath.Combine(TPath.Combine(DataPath, 'foreign-bin'), 'syncthing.exe');
  ManagedExe := TPath.Combine(TPath.Combine(DataPath, 'managed-bin'), 'syncthing.exe');

  SourceExe := FindBundledSyncthingExe;
  Assert.IsTrue(TFile.Exists(SourceExe),
    'bundled syncthing.exe should be discoverable for the adoption test');
  ForceDirectories(ExtractFileDir(ForeignExe));
  ForceDirectories(ExtractFileDir(ManagedExe));
  if not TFile.Exists(ForeignExe) then
    TFile.Copy(SourceExe, ForeignExe);
  if not TFile.Exists(ManagedExe) then
    TFile.Copy(SourceExe, ManagedExe);

  ForceDirectories(ForeignHome);
  ForceDirectories(ManagedConfig);
  ForceDirectories(ManagerDataPath);
  Ports := AcquireFreeTcpPorts(3);
  ForeignKey := 'adopt-foreign-key';
  ManagedKey := 'adopt-managed-key';
  BaseURL := Format('http://127.0.0.1:%d', [Ports[1]]);
  // 两个配置目录都声称 GUI 在同一个端口（与生产现场一致：托管配置写的也是 8384），
  // 区别只在 API key 与身份 —— 只有真正在跑的那个实例的 key 能通过校验。
  WriteDiscoveryTestConfig(ForeignHome, Format('tcp://127.0.0.1:%d', [Ports[0]]),
    ForeignKey, Ports[1]);
  WriteDiscoveryTestConfig(ManagedConfig, Format('tcp://127.0.0.1:%d', [Ports[2]]),
    ManagedKey, Ports[1]);

  ForeignProc := TSyncthingProcess.Create;
  Adopter := nil;
  Api := nil;
  Manager := nil;
  UB := nil;
  InitializedHere := False;
  OriginalPath := '';
  OriginalConfigPath := '';
  OriginalAirGap := False;
  OriginalDiscovery := '';
  OriginalRelay := '';
  try
    ForeignProc.AutoRestart := False;
    ForeignProc.SyncthingPath := ForeignExe;
    ForeignProc.ConfigPath := ForeignHome;
    ForeignProc.GUIAddress := BaseURL;
    Assert.IsTrue(ForeignProc.Start,
      'foreign local instance failed to start: ' + ForeignProc.LastError);

    Api := TSyncthingAPI.Create(BaseURL, ForeignKey);
    DeviceID := WaitForDiscoveryTestClient(Api, BaseURL, ForeignHome, ForeignKey,
      GetTickCount64 + 20000);
    Assert.AreNotEqual('', DeviceID, 'foreign instance should expose its device id');

    // 模拟 DeepSync 自己的配置（另一套 key / 身份）去连接同一 GUI 端口：
    // 端口已被占、我们的 key 被拒，此时必须识别出在跑的本机实例并接管它的配置。
    Adopter := TSyncthingProcess.Create;
    Adopter.AutoRestart := False;
    Adopter.SyncthingPath := ManagedExe;
    Adopter.ConfigPath := ManagedConfig;
    Adopter.GUIAddress := BaseURL;
    Assert.IsTrue(Adopter.Start,
      'adopter should adopt the running local instance: ' + Adopter.LastError);
    Assert.IsFalse(Adopter.OwnsProcess, 'adopted instance must not be claimed as owned');
    Assert.AreEqual(Ord(spsRunning), Ord(Adopter.State), 'adopted instance should report running');
    Assert.IsTrue(SameText(ForeignHome, Adopter.ConfigPath),
      'adopted ConfigPath should be the running instance home, got: ' + Adopter.ConfigPath);
    // 进程镜像路径以系统报告为准（目录联接/重定向下可能与启动参数写法不同），
    // 因此按文件名 + 所在目录名校验，而不是逐字符比对完整路径。
    Assert.IsTrue(TFile.Exists(Adopter.SyncthingPath),
      'adopted SyncthingPath should point at an existing exe, got: ' + Adopter.SyncthingPath);
    Assert.IsTrue(SameText('syncthing.exe', ExtractFileName(Adopter.SyncthingPath)) and
      SameText('foreign-bin', ExtractFileName(ExtractFileDir(Adopter.SyncthingPath))),
      'adopted SyncthingPath should be the running foreign instance exe, got: ' +
      Adopter.SyncthingPath);

    // TaskManager 侧：接管后必须把 exe 与 home 持久化，下次启动才沿用同一身份。
    UB := DeepBase.Manager.DeepBase;
    Assert.IsNotNull(UB, 'DeepBase manager should be available');
    if not UB.IsInitialized then
    begin
      Assert.IsTrue(UB.InitializeWithDB(TPath.Combine(DataPath, 'config-' + Stamp + '.db')),
        'DeepBase must initialize for adoption persistence test: ' + UB.LastError);
      InitializedHere := True;
    end;
    OriginalPath := GetConfig('Syncthing.Path', '');
    OriginalConfigPath := GetConfig('Syncthing.ConfigPath', '');
    // 同进程内其它用例会改写全局配置（例如网络策略）；未授权时 AirGap 会直接拒绝启动，
    // 与本用例目标无关，这里显式归一为默认网络策略并在 finally 还原。
    OriginalAirGap := GetConfigBool('Network.AirGappedMode', False);
    OriginalDiscovery := GetConfig('Network.DiscoveryServer', '');
    OriginalRelay := GetConfig('Network.RelayServer', '');
    SetConfigBool('Network.AirGappedMode', False);
    SetConfig('Network.DiscoveryServer', '');
    SetConfig('Network.RelayServer', '');
    SetConfig('Syncthing.Path', '');
    SetConfig('Syncthing.ConfigPath', '');

    Manager := TTaskManager.Create(ManagerDataPath);
    Manager.ConfigureSyncthingPaths(ManagedExe, ManagedConfig, BaseURL);
    Assert.IsTrue(Manager.EnsureSyncthingProcessReady,
      'EnsureSyncthingProcessReady should adopt the running local instance: ' +
      Manager.SyncthingAPI.LastError +
      ' | path=' + Manager.GetSyncthingPath +
      ' | detail=' + Manager.GetSyncthingStatusDetail +
      ' | api.BaseURL=' + Manager.SyncthingAPI.BaseURL +
      ' | api.ConfigPath=' + Manager.SyncthingAPI.ConfigPath +
      ' | Logs: ' + GetRecentLogText);
    Assert.IsTrue(SameText(ForeignHome, Trim(GetConfig('Syncthing.ConfigPath', ''))),
      'adopted home must be persisted to Syncthing.ConfigPath, got: ' +
      GetConfig('Syncthing.ConfigPath', ''));
    Assert.IsTrue(SameText(Adopter.SyncthingPath, Trim(GetConfig('Syncthing.Path', ''))),
      'adopted exe must be persisted to Syncthing.Path, got: ' +
      GetConfig('Syncthing.Path', '') + ' expected: ' + Adopter.SyncthingPath);
  finally
    FreeAndNil(Manager);
    FreeAndNil(Adopter);
    FreeAndNil(Api);
    ForeignProc.Free;
    try
      if UB <> nil then
      begin
        // 全局配置被其它用例共享时恢复原值，避免污染同进程内的后续用例。
        SetConfig('Syncthing.Path', OriginalPath);
        SetConfig('Syncthing.ConfigPath', OriginalConfigPath);
        SetConfigBool('Network.AirGappedMode', OriginalAirGap);
        SetConfig('Network.DiscoveryServer', OriginalDiscovery);
        SetConfig('Network.RelayServer', OriginalRelay);
        if InitializedHere then
          UB.Finalize;
      end;
    finally
      ConfigureQuietLogger;
      Assert.IsTrue(TDirectory.Exists(ForeignHome),
        'adoption test home must be retained for review: ' + ForeignHome);
    end;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncthingManagement);

end.
