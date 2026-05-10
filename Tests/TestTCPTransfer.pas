unit TestTCPTransfer;

{*******************************************************************************
  DeepSync - TCP Transfer Unit Tests
  
  测试 TCP 分块传输协议�?
  - 协议定义 (uTransferProtocol)
  - 分块传输 (uTCPTransfer)
  - 连接管理 (uConnectionManager)
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.SyncObjs, System.Generics.Collections, System.JSON, System.DateUtils,
  IdContext, IdCustomHTTPServer, IdHTTPServer
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.Winsock2
  {$ENDIF},
  uTransferProtocol, uTCPTransfer, uConnectionManager, uP2PConnection,
  uP2PSignalingRuntime, TestP2PProcessHelper;

type
  [TestFixture]
  TTestTransferProtocol = class
  public
    [Test]
    procedure Test_CRC32_EmptyData;
    
    [Test]
    procedure Test_CRC32_SimpleData;
    
    [Test]
    procedure Test_CRC32_Consistency;
    
    [Test]
    procedure Test_GenerateTransferID;
    
    [Test]
    procedure Test_TransferIDConversion;
    
    [Test]
    procedure Test_IsCompressibleFile_Text;
    
    [Test]
    procedure Test_IsCompressibleFile_Image;
    
    [Test]
    procedure Test_IsCompressibleFile_Archive;
    
    [Test]
    procedure Test_TransferStateToString;
    
    [Test]
    procedure Test_PacketTypeToString;
  end;

  [TestFixture]
  TTestTransferTask = class
  public
    [Test]
    procedure Test_CreateTask;
    
    [Test]
    procedure Test_TaskDefaults;
    
    [Test]
    procedure Test_TaskProperties;
  end;

  [TestFixture]
  TTestConnectionManager = class
  private
    FManager: TConnectionManager;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CreateManager;
    
    [Test]
    procedure Test_RegisterDevice;
    
    [Test]
    procedure Test_GetDevice_NotFound;
    
    [Test]
    procedure Test_UpdateDeviceAddress;
    
    [Test]
    procedure Test_RemoveDevice;
    
    [Test]
    procedure Test_GetAllDevices;
    
    [Test]
    procedure Test_ConnectionTypeToString;
    
    [Test]
    procedure Test_IsPrivateIP;

    [Test]
    procedure Test_HasWebRTCSignaling;

    [Test]
    procedure Test_FindBestConnection_WebRTCRequiresSignaling;

    [Test]
    procedure Test_Connect_FallsBackToSyncthing_WhenWebRTCNotConfigured;
  end;

  TMockSignalingServer = class
  private
    FServer: TIdHTTPServer;
    FLock: TCriticalSection;
    FPort: Word;
    FRegisteredIDs: TStringList;
    FPendingMessages: TObjectDictionary<string, TStringList>;
    procedure HandleCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    function ReadRequestBody(ARequestInfo: TIdHTTPRequestInfo): string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function BaseURL: string;
    function IsRegistered(const AClientID: string): Boolean;
  end;

  [TestFixture]
  TTestSignalingClient = class
  private
    FServer: TMockSignalingServer;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_RegisterPresence_StoresClientID;

    [Test]
    procedure Test_OfferAnswer_RoundTrip_ThroughLocalServer;
  end;

  [TestFixture]
  TTestP2PSignalingRuntime = class
  private
    FServer: TMockSignalingServer;
    FLastFromID: string;
    FLastMessage: string;
    FReceivedFlag: Boolean;
    procedure HandleMessage(const AFromID, AMessage: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_NormalizeSignalMessage_SupportsJSONAndLegacyFormat;

    [Test]
    procedure Test_StartPolling_DispatchesQueuedSignal;

    [Test]
    procedure Test_Configure_RecreatesClientIdentity;
  end;

  [TestFixture]
  TTestP2PConnection = class
  private
    FReceivedData: TBytes;
    FReceivedFlag: Boolean;
    procedure HandleData(Sender: TObject; Data: TBytes);
  public
    [Test]
    procedure Test_LocalHostCandidates_CanEstablishAndTransferData;
  end;

  [TestFixture]
  TTestP2PCrossProcess = class
  private
    FServer: TMockSignalingServer;
    FReceivedData: TBytes;
    FReceivedFlag: Boolean;
    procedure HandleData(Sender: TObject; Data: TBytes);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_HelperProcess_CanEstablishAndExchangeData_ThroughSignaling;
  end;

  [TestFixture]
  TTestChunking = class
  public
    [Test]
    procedure Test_ChunkSize_Default;
    
    [Test]
    procedure Test_ChunkCount_SmallFile;
    
    [Test]
    procedure Test_ChunkCount_ExactChunk;
    
    [Test]
    procedure Test_ChunkCount_LargeFile;
    
    [Test]
    procedure Test_PacketHeader_Size;
    
    [Test]
    procedure Test_FileChunkHeader_Size;
  end;

implementation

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
  Result := 8385;
end;
{$ENDIF}

type
  TQueuedSignal = record
    FromID: string;
    Message: string;
  end;

function SignalToLine(const ASignal: TQueuedSignal): string;
begin
  Result := ASignal.FromID + #9 + ASignal.Message;
end;

function LineToSignal(const ALine: string): TQueuedSignal;
var
  SepPos: Integer;
begin
  Result.FromID := '';
  Result.Message := '';
  SepPos := Pos(#9, ALine);
  if SepPos <= 0 then
  begin
    Result.Message := ALine;
    Exit;
  end;

  Result.FromID := Copy(ALine, 1, SepPos - 1);
  Result.Message := Copy(ALine, SepPos + 1, MaxInt);
end;

function NormalizeSignalCandidatesToLoopback(const ASignalJSON: string): string;
var
  JSON: TJSONObject;
  Candidates: TJSONArray;
  Candidate: TJSONObject;
  I: Integer;
begin
  Result := ASignalJSON;
  JSON := TJSONObject.ParseJSONValue(ASignalJSON) as TJSONObject;
  if JSON = nil then
    Exit;
  try
    Candidates := JSON.GetValue<TJSONArray>('candidates');
    if Candidates <> nil then
    begin
      for I := 0 to Candidates.Count - 1 do
      begin
        Candidate := Candidates.Items[I] as TJSONObject;
        if Candidate <> nil then
        begin
          Candidate.RemovePair('ip').Free;
          Candidate.AddPair('ip', '127.0.0.1');
        end;
      end;
    end;
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
end;

function WaitForP2PConnected(AConn1, AConn2: TP2PConnection; ATimeoutMS: Integer): Boolean;
var
  StartTime: TDateTime;
begin
  StartTime := Now;
  repeat
    CheckSynchronize(10);
    if Assigned(AConn1) and Assigned(AConn2) and AConn1.Connected and AConn2.Connected then
      Exit(True);
    Sleep(10);
  until MilliSecondsBetween(Now, StartTime) >= ATimeoutMS;
  Result := False;
end;

function WaitForFlag(var AFlag: Boolean; ATimeoutMS: Integer): Boolean;
var
  StartTime: TDateTime;
begin
  StartTime := Now;
  repeat
    CheckSynchronize(10);
    if AFlag then
      Exit(True);
    Sleep(10);
  until MilliSecondsBetween(Now, StartTime) >= ATimeoutMS;
  Result := AFlag;
end;

function WaitForCondition(const ACondition: TFunc<Boolean>; ATimeoutMS: Integer): Boolean;
var
  StartTime: TDateTime;
begin
  StartTime := Now;
  repeat
    CheckSynchronize(10);
    if ACondition() then
      Exit(True);
    Sleep(10);
  until MilliSecondsBetween(Now, StartTime) >= ATimeoutMS;
  Result := ACondition();
end;

{$IFDEF MSWINDOWS}
type
  TTestChildProcess = record
    ProcessHandle: THandle;
    ThreadHandle: THandle;
    ProcessID: Cardinal;
    LogPath: string;
  end;

function BuildQuotedCommandLine(const AExePath: string; const AArgs: array of string): string;
var
  Arg: string;
begin
  Result := '"' + AExePath + '"';
  for Arg in AArgs do
    Result := Result + ' "' + StringReplace(Arg, '"', '\"', [rfReplaceAll]) + '"';
end;

function StartChildProcess(const AArgs: array of string; const ALogPath: string): TTestChildProcess;
var
  StartupInfo: TStartupInfo;
  ProcessInfo: TProcessInformation;
  CommandLine: string;
  ExePath: string;
  WorkDir: string;
begin
  Result.ProcessHandle := 0;
  Result.ThreadHandle := 0;
  Result.ProcessID := 0;
  Result.LogPath := ALogPath;

  ExePath := ParamStr(0);
  WorkDir := TPath.GetDirectoryName(ExePath);
  CommandLine := BuildQuotedCommandLine(ExePath, AArgs);

  ZeroMemory(@StartupInfo, SizeOf(StartupInfo));
  StartupInfo.cb := SizeOf(StartupInfo);
  ZeroMemory(@ProcessInfo, SizeOf(ProcessInfo));

  if not CreateProcess(nil, PChar(CommandLine), nil, nil, False, CREATE_NO_WINDOW, nil,
    PChar(WorkDir), StartupInfo, ProcessInfo) then
    raise Exception.CreateFmt('CreateProcess failed with %d', [GetLastError]);

  Result.ProcessHandle := ProcessInfo.hProcess;
  Result.ThreadHandle := ProcessInfo.hThread;
  Result.ProcessID := ProcessInfo.dwProcessId;
end;

function WaitForChildProcess(const AProcess: TTestChildProcess; ATimeoutMS: Cardinal;
  out AExitCode: Cardinal): Boolean;
begin
  Result := False;
  AExitCode := Cardinal(-1);

  if AProcess.ProcessHandle = 0 then
    Exit;

  Result := WaitForSingleObject(AProcess.ProcessHandle, ATimeoutMS) = WAIT_OBJECT_0;
  if Result then
    GetExitCodeProcess(AProcess.ProcessHandle, AExitCode);
end;

procedure CloseChildProcess(var AProcess: TTestChildProcess; AKillIfRunning: Boolean);
var
  ExitCode: Cardinal;
begin
  if AProcess.ProcessHandle <> 0 then
  begin
    ExitCode := STILL_ACTIVE;
    GetExitCodeProcess(AProcess.ProcessHandle, ExitCode);
    if AKillIfRunning and (ExitCode = STILL_ACTIVE) then
      TerminateProcess(AProcess.ProcessHandle, 1);
    CloseHandle(AProcess.ProcessHandle);
    AProcess.ProcessHandle := 0;
  end;

  if AProcess.ThreadHandle <> 0 then
  begin
    CloseHandle(AProcess.ThreadHandle);
    AProcess.ThreadHandle := 0;
  end;
end;
{$ENDIF}

{ TMockSignalingServer }

constructor TMockSignalingServer.Create;
begin
  inherited Create;
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := HandleCommand;
  FLock := TCriticalSection.Create;
  FRegisteredIDs := TStringList.Create;
  FRegisteredIDs.Sorted := True;
  FRegisteredIDs.Duplicates := dupIgnore;
  FPendingMessages := TObjectDictionary<string, TStringList>.Create([doOwnsValues]);
end;

destructor TMockSignalingServer.Destroy;
begin
  Stop;
  FreeAndNil(FPendingMessages);
  FreeAndNil(FRegisteredIDs);
  FreeAndNil(FLock);
  FreeAndNil(FServer);
  inherited;
end;

procedure TMockSignalingServer.Start;
begin
  if FServer.Active then
    Exit;

  FPort := AcquireFreeTcpPort;
  FServer.Bindings.Clear;
  with FServer.Bindings.Add do
  begin
    IP := '127.0.0.1';
    Port := FPort;
  end;
  FServer.Active := True;
end;

procedure TMockSignalingServer.Stop;
begin
  if FServer.Active then
    FServer.Active := False;
end;

function TMockSignalingServer.BaseURL: string;
begin
  Result := Format('http://127.0.0.1:%d', [FPort]);
end;

function TMockSignalingServer.IsRegistered(const AClientID: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FRegisteredIDs.IndexOf(AClientID) >= 0;
  finally
    FLock.Leave;
  end;
end;

function TMockSignalingServer.ReadRequestBody(ARequestInfo: TIdHTTPRequestInfo): string;
var
  Bytes: TBytes;
begin
  Result := '';
  if not Assigned(ARequestInfo.PostStream) then
    Exit;

  ARequestInfo.PostStream.Position := 0;
  SetLength(Bytes, ARequestInfo.PostStream.Size);
  if Length(Bytes) = 0 then
    Exit;

  ARequestInfo.PostStream.ReadBuffer(Bytes[0], Length(Bytes));
  Result := TEncoding.UTF8.GetString(Bytes);
end;

procedure TMockSignalingServer.HandleCommand(AContext: TIdContext;
  ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  Body: string;
  JSON: TJSONObject;
  ClientID: string;
  FromID: string;
  ToID: string;
  MessageText: string;
  Pending: TStringList;
  Signal: TQueuedSignal;
begin
  AResponseInfo.ContentType := 'application/json; charset=utf-8';
  AResponseInfo.ResponseNo := 200;

  if SameText(ARequestInfo.Document, '/register') and SameText(ARequestInfo.Command, 'POST') then
  begin
    Body := ReadRequestBody(ARequestInfo);
    JSON := TJSONObject.ParseJSONValue(Body) as TJSONObject;
    if JSON = nil then
      raise Exception.Create('Invalid register payload in mock signaling server');
    try
      ClientID := JSON.GetValue<string>('id', '');
    finally
      JSON.Free;
    end;

    FLock.Enter;
    try
      FRegisteredIDs.Add(ClientID);
    finally
      FLock.Leave;
    end;

    AResponseInfo.ContentText := '{"ok":true}';
    Exit;
  end;

  if SameText(ARequestInfo.Document, '/signal') and SameText(ARequestInfo.Command, 'POST') then
  begin
    Body := ReadRequestBody(ARequestInfo);
    JSON := TJSONObject.ParseJSONValue(Body) as TJSONObject;
    if JSON = nil then
      raise Exception.Create('Invalid signal payload in mock signaling server');
    try
      FromID := JSON.GetValue<string>('from', '');
      ToID := JSON.GetValue<string>('to', '');
      MessageText := JSON.GetValue<string>('message', '');
    finally
      JSON.Free;
    end;

    FLock.Enter;
    try
      if not FPendingMessages.TryGetValue(ToID, Pending) then
      begin
        Pending := TStringList.Create;
        FPendingMessages.Add(ToID, Pending);
      end;
      Signal.FromID := FromID;
      Signal.Message := MessageText;
      Pending.Add(SignalToLine(Signal));
    finally
      FLock.Leave;
    end;

    AResponseInfo.ContentText := '{"ok":true}';
    Exit;
  end;

  if SameText(ARequestInfo.Document, '/poll') and SameText(ARequestInfo.Command, 'GET') then
  begin
    ClientID := ARequestInfo.Params.Values['id'];
    Body := '';

    FLock.Enter;
    try
      if FPendingMessages.TryGetValue(ClientID, Pending) and (Pending.Count > 0) then
      begin
        Body := Pending[0];
        Pending.Delete(0);
      end;
    finally
      FLock.Leave;
    end;

    if Body = '' then
    begin
      AResponseInfo.ResponseNo := 204;
      AResponseInfo.ContentText := '';
      Exit;
    end;

    Signal := LineToSignal(Body);
    AResponseInfo.ContentText := Format('{"from":"%s","message":"%s"}',
      [StringReplace(Signal.FromID, '"', '\"', [rfReplaceAll]),
       StringReplace(Signal.Message, '"', '\"', [rfReplaceAll])]);
    Exit;
  end;

  AResponseInfo.ResponseNo := 404;
  AResponseInfo.ContentText := '{"error":"not found"}';
end;

{ TTestTransferProtocol }

procedure TTestTransferProtocol.Test_CRC32_EmptyData;
var
  Data: TBytes;
begin
  SetLength(Data, 0);
  Assert.AreEqual(UInt32(0), CalcCRC32(Data), 'Empty data CRC should be 0');
end;

procedure TTestTransferProtocol.Test_CRC32_SimpleData;
var
  Data: TBytes;
  CRC: UInt32;
begin
  Data := TEncoding.UTF8.GetBytes('Hello, World!');
  CRC := CalcCRC32(Data);
  Assert.IsTrue(CRC <> 0, 'CRC should not be 0 for non-empty data');
end;

procedure TTestTransferProtocol.Test_CRC32_Consistency;
var
  Data: TBytes;
  CRC1, CRC2: UInt32;
begin
  Data := TEncoding.UTF8.GetBytes('Test data for CRC consistency');
  CRC1 := CalcCRC32(Data);
  CRC2 := CalcCRC32(Data);
  Assert.AreEqual(CRC1, CRC2, 'Same data should produce same CRC');
end;

procedure TTestTransferProtocol.Test_GenerateTransferID;
var
  ID1, ID2: TGUID;
begin
  ID1 := GenerateTransferID;
  ID2 := GenerateTransferID;
  Assert.AreNotEqual(GUIDToString(ID1), GUIDToString(ID2), 
    'Generated IDs should be unique');
end;

procedure TTestTransferProtocol.Test_TransferIDConversion;
var
  Original: TGUID;
  Bytes: TBytes;
  Converted: TGUID;
begin
  Original := GenerateTransferID;
  Bytes := GUIDToTransferID(Original);
  Assert.AreEqual(Integer(16), Integer(Length(Bytes)), 'Transfer ID should be 16 bytes');
  
  Converted := TransferIDToGUID(Bytes);
  Assert.AreEqual(GUIDToString(Original), GUIDToString(Converted), 
    'Conversion should be reversible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Text;
begin
  Assert.IsTrue(IsCompressibleFile('test.txt'), '.txt should be compressible');
  Assert.IsTrue(IsCompressibleFile('log.log'), '.log should be compressible');
  Assert.IsTrue(IsCompressibleFile('data.json'), '.json should be compressible');
  Assert.IsTrue(IsCompressibleFile('code.pas'), '.pas should be compressible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Image;
begin
  Assert.IsFalse(IsCompressibleFile('photo.jpg'), '.jpg should not be compressible');
  Assert.IsFalse(IsCompressibleFile('image.png'), '.png should not be compressible');
  Assert.IsFalse(IsCompressibleFile('picture.gif'), '.gif should not be compressible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Archive;
begin
  Assert.IsFalse(IsCompressibleFile('archive.zip'), '.zip should not be compressible');
  Assert.IsFalse(IsCompressibleFile('backup.rar'), '.rar should not be compressible');
  Assert.IsFalse(IsCompressibleFile('package.7z'), '.7z should not be compressible');
end;

procedure TTestTransferProtocol.Test_TransferStateToString;
begin
  Assert.AreEqual('Idle', TransferStateToString(tsIdle));
  Assert.AreEqual('Connecting', TransferStateToString(tsConnecting));
  Assert.AreEqual('Transferring', TransferStateToString(tsTransferring));
  Assert.AreEqual('Completed', TransferStateToString(tsCompleted));
  Assert.AreEqual('Error', TransferStateToString(tsError));
end;

procedure TTestTransferProtocol.Test_PacketTypeToString;
begin
  Assert.AreEqual('Handshake', PacketTypeToString(tptHandshake));
  Assert.AreEqual('FileHeader', PacketTypeToString(tptFileHeader));
  Assert.AreEqual('FileChunk', PacketTypeToString(tptFileChunk));
  Assert.AreEqual('FileComplete', PacketTypeToString(tptFileComplete));
  Assert.AreEqual('Error', PacketTypeToString(tptError));
end;

{ TTestTransferTask }

procedure TTestTransferTask.Test_CreateTask;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Assert.IsNotNull(Task, 'Task should be created');
    Assert.IsNotNull(Task.Lock, 'Task lock should be created');
  finally
    Task.Free;
  end;
end;

procedure TTestTransferTask.Test_TaskDefaults;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Assert.AreEqual(UInt32(DEFAULT_CHUNK_SIZE), Task.ChunkSize, 
      'Default chunk size should be 64KB');
    Assert.AreEqual(Ord(tsIdle), Ord(Task.State), 
      'Default state should be Idle');
    Assert.AreEqual(Int64(0), Task.BytesTransferred, 
      'Initial bytes transferred should be 0');
  finally
    Task.Free;
  end;
end;

procedure TTestTransferTask.Test_TaskProperties;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Task.FileName := 'test.txt';
    Task.FileSize := 1024000;
    Task.UseCompression := True;
    
    Assert.AreEqual('test.txt', Task.FileName);
    Assert.AreEqual(Int64(1024000), Task.FileSize);
    Assert.IsTrue(Task.UseCompression);
  finally
    Task.Free;
  end;
end;

{ TTestConnectionManager }

procedure TTestConnectionManager.Setup;
begin
  FManager := TConnectionManager.Create;
end;

procedure TTestConnectionManager.TearDown;
begin
  FreeAndNil(FManager);
end;

procedure TTestConnectionManager.Test_CreateManager;
begin
  Assert.IsNotNull(FManager, 'Manager should be created');
  Assert.AreEqual(CONNECT_TIMEOUT_MS, FManager.TCPTimeout, 
    'Default TCP timeout should match');
end;

procedure TTestConnectionManager.Test_RegisterDevice;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'test-device-001';
  Device.DeviceName := 'Test Device';
  Device.IPAddress := '192.168.1.100';
  Device.TCPPort := 8080;
  Device.LastSeen := Now;
  
  FManager.RegisterDevice(Device);
  
  Retrieved := FManager.GetDevice('test-device-001');
  Assert.AreEqual('test-device-001', Retrieved.DeviceID);
  Assert.AreEqual('Test Device', Retrieved.DeviceName);
  Assert.AreEqual('192.168.1.100', Retrieved.IPAddress);
  Assert.AreEqual(Word(8080), Retrieved.TCPPort);
end;

procedure TTestConnectionManager.Test_GetDevice_NotFound;
var
  Device: TDeviceInfo;
begin
  Device := FManager.GetDevice('non-existent-device');
  Assert.AreEqual('', Device.DeviceID, 'Non-existent device should return empty');
end;

procedure TTestConnectionManager.Test_UpdateDeviceAddress;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'update-test';
  Device.DeviceName := 'Update Test';
  Device.IPAddress := '10.0.0.1';
  Device.TCPPort := 9000;
  FManager.RegisterDevice(Device);
  
  FManager.UpdateDeviceAddress('update-test', '10.0.0.2', 9001);
  
  Retrieved := FManager.GetDevice('update-test');
  Assert.AreEqual('10.0.0.2', Retrieved.IPAddress, 'IP should be updated');
  Assert.AreEqual(Word(9001), Retrieved.TCPPort, 'Port should be updated');
end;

procedure TTestConnectionManager.Test_RemoveDevice;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'remove-test';
  Device.DeviceName := 'Remove Test';
  FManager.RegisterDevice(Device);
  
  FManager.RemoveDevice('remove-test');
  
  Retrieved := FManager.GetDevice('remove-test');
  Assert.AreEqual('', Retrieved.DeviceID, 'Removed device should not be found');
end;

procedure TTestConnectionManager.Test_GetAllDevices;
var
  Device1, Device2: TDeviceInfo;
  AllDevices: TArray<TDeviceInfo>;
begin
  Device1.DeviceID := 'device-1';
  Device1.DeviceName := 'Device One';
  Device2.DeviceID := 'device-2';
  Device2.DeviceName := 'Device Two';
  
  FManager.RegisterDevice(Device1);
  FManager.RegisterDevice(Device2);
  
  AllDevices := FManager.GetAllDevices;
  Assert.AreEqual(Integer(2), Integer(Length(AllDevices)), 'Should have 2 devices');
end;

procedure TTestConnectionManager.Test_ConnectionTypeToString;
begin
  Assert.AreEqual('None', uConnectionManager.ConnectionTypeToString(ctNone));
  Assert.AreEqual('TCP Direct', uConnectionManager.ConnectionTypeToString(ctTCPDirect));
  Assert.AreEqual('WebRTC', uConnectionManager.ConnectionTypeToString(ctWebRTC));
  Assert.AreEqual('Syncthing', uConnectionManager.ConnectionTypeToString(ctSyncthing));
end;

procedure TTestConnectionManager.Test_IsPrivateIP;
begin
  Assert.IsTrue(IsPrivateIP('10.0.0.1'), '10.x.x.x is private');
  Assert.IsTrue(IsPrivateIP('10.255.255.255'), '10.x.x.x is private');
  Assert.IsTrue(IsPrivateIP('172.16.0.1'), '172.16.x.x is private');
  Assert.IsTrue(IsPrivateIP('172.31.255.255'), '172.31.x.x is private');
  Assert.IsTrue(IsPrivateIP('192.168.0.1'), '192.168.x.x is private');
  Assert.IsTrue(IsPrivateIP('192.168.255.255'), '192.168.x.x is private');
  Assert.IsTrue(IsPrivateIP('127.0.0.1'), 'Localhost is private');
  
  Assert.IsFalse(IsPrivateIP('8.8.8.8'), 'Google DNS is not private');
  Assert.IsFalse(IsPrivateIP('172.32.0.1'), '172.32.x.x is not private');
end;

procedure TTestConnectionManager.Test_HasWebRTCSignaling;
begin
  Assert.IsFalse(FManager.HasWebRTCSignaling, 'Manager should not report signaling before configuration');

  FManager.LocalDeviceID := 'LOCAL-DEVICE';
  Assert.IsFalse(FManager.HasWebRTCSignaling, 'Missing signaling URL should keep WebRTC disabled');

  FManager.SignalingServerURL := 'http://127.0.0.1:8080';
  Assert.IsTrue(FManager.HasWebRTCSignaling, 'Local device ID + signaling URL should enable WebRTC signaling');
end;

procedure TTestConnectionManager.Test_FindBestConnection_WebRTCRequiresSignaling;
var
  Device: TDeviceInfo;
begin
  Device.DeviceID := 'webrtc-device';
  Device.DeviceName := 'WebRTC Device';
  Device.WebRTCAvailable := True;
  Device.SyncthingAvailable := False;
  Device.LastSeen := Now;
  FManager.RegisterDevice(Device);

  Assert.AreEqual(Ord(ctNone), Ord(FManager.FindBestConnection(Device.DeviceID)),
    'Without signaling config, WebRTC-only device should not be selected');

  FManager.LocalDeviceID := 'LOCAL-DEVICE';
  FManager.SignalingServerURL := 'http://127.0.0.1:8080';

  Assert.AreEqual(Ord(ctWebRTC), Ord(FManager.FindBestConnection(Device.DeviceID)),
    'With signaling config, WebRTC should become selectable');
end;

procedure TTestConnectionManager.Test_Connect_FallsBackToSyncthing_WhenWebRTCNotConfigured;
var
  Device: TDeviceInfo;
  ConnectResult: TConnectionResult;
begin
  Device.DeviceID := 'fallback-device';
  Device.DeviceName := 'Fallback Device';
  Device.WebRTCAvailable := True;
  Device.SyncthingAvailable := True;
  Device.LastSeen := Now;
  FManager.RegisterDevice(Device);

  ConnectResult := FManager.Connect(Device.DeviceID);

  Assert.IsTrue(ConnectResult.Success, 'Syncthing should still be used as fallback');
  Assert.AreEqual(Ord(ctSyncthing), Ord(ConnectResult.ConnectionType),
    'Unconfigured WebRTC should not block Syncthing fallback');
end;

{ TTestSignalingClient }

procedure TTestSignalingClient.Setup;
begin
  FServer := TMockSignalingServer.Create;
  FServer.Start;
end;

procedure TTestSignalingClient.TearDown;
begin
  FreeAndNil(FServer);
end;

procedure TTestSignalingClient.Test_RegisterPresence_StoresClientID;
var
  Client: TSignalingClient;
begin
  Client := TSignalingClient.Create(FServer.BaseURL, 'device-register');
  try
    Client.RegisterPresence;
    Assert.IsTrue(FServer.IsRegistered('device-register'),
      'Client should be visible in local signaling server after register');
  finally
    Client.Free;
  end;
end;

procedure TTestSignalingClient.Test_OfferAnswer_RoundTrip_ThroughLocalServer;
var
  Caller: TSignalingClient;
  Callee: TSignalingClient;
  CallerFrom: string;
  CallerMessage: string;
  CalleeFrom: string;
  CalleeMessage: string;
begin
  Caller := TSignalingClient.Create(FServer.BaseURL, 'caller-1');
  Callee := TSignalingClient.Create(FServer.BaseURL, 'callee-1');
  try
    Caller.OnMessage :=
      procedure(AFromID, AMessage: string)
      begin
        CallerFrom := AFromID;
        CallerMessage := AMessage;
      end;
    Callee.OnMessage :=
      procedure(AFromID, AMessage: string)
      begin
        CalleeFrom := AFromID;
        CalleeMessage := AMessage;
      end;

    Caller.RegisterPresence;
    Callee.RegisterPresence;

    Caller.SendSignal('callee-1', '{"type":"offer","sdp":"offer-data"}');
    Callee.Poll;
    Assert.AreEqual('caller-1', CalleeFrom, 'Callee should receive offer sender');
    Assert.AreEqual('{"type":"offer","sdp":"offer-data"}', CalleeMessage,
      'Callee should receive original offer payload');

    Callee.SendSignal('caller-1', '{"type":"answer","sdp":"answer-data"}');
    Caller.Poll;
    Assert.AreEqual('callee-1', CallerFrom, 'Caller should receive answer sender');
    Assert.AreEqual('{"type":"answer","sdp":"answer-data"}', CallerMessage,
      'Caller should receive original answer payload');
  finally
    Callee.Free;
    Caller.Free;
  end;
end;

{ TTestP2PSignalingRuntime }

procedure TTestP2PSignalingRuntime.HandleMessage(const AFromID, AMessage: string);
begin
  FLastFromID := AFromID;
  FLastMessage := AMessage;
  FReceivedFlag := True;
end;

procedure TTestP2PSignalingRuntime.Setup;
begin
  FServer := TMockSignalingServer.Create;
  FServer.Start;
  FLastFromID := '';
  FLastMessage := '';
  FReceivedFlag := False;
end;

procedure TTestP2PSignalingRuntime.TearDown;
begin
  FreeAndNil(FServer);
end;

procedure TTestP2PSignalingRuntime.Test_NormalizeSignalMessage_SupportsJSONAndLegacyFormat;
var
  SignalType: string;
  Payload: string;
begin
  Assert.IsTrue(TP2PSignalingRuntime.NormalizeSignalMessage(
    '{"type":"offer","sdp":"offer-data"}', SignalType, Payload),
    'JSON offer should be recognized');
  Assert.AreEqual('offer', SignalType, 'JSON signal type should be parsed');
  Assert.AreEqual('{"type":"offer","sdp":"offer-data"}', Payload,
    'JSON payload should be preserved');

  Assert.IsTrue(TP2PSignalingRuntime.NormalizeSignalMessage(
    'candidate:{"ip":"127.0.0.1"}', SignalType, Payload),
    'Legacy candidate message should be recognized');
  Assert.AreEqual('candidate', SignalType, 'Legacy signal type should be parsed');
  Assert.AreEqual('{"ip":"127.0.0.1"}', Payload,
    'Legacy payload should keep the suffix');
end;

procedure TTestP2PSignalingRuntime.Test_StartPolling_DispatchesQueuedSignal;
var
  Runtime: TP2PSignalingRuntime;
  Sender: TSignalingClient;
begin
  Runtime := TP2PSignalingRuntime.Create;
  Sender := TSignalingClient.Create(FServer.BaseURL, 'runtime-caller');
  try
    Runtime.OnMessage :=
      procedure(AFromID, AMessage: string)
      begin
        HandleMessage(AFromID, AMessage);
      end;
    Runtime.Configure('runtime-callee', FServer.BaseURL);
    Runtime.StartPolling;

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := FServer.IsRegistered('runtime-callee');
      end, 2000), 'Runtime should register itself before polling');

    Sender.RegisterPresence;
    Sender.SendSignal('runtime-callee', '{"type":"offer","sdp":"runtime-offer"}');

    Assert.IsTrue(WaitForFlag(FReceivedFlag, 2000),
      'Polling runtime should dispatch queued signaling messages');
    Assert.AreEqual('runtime-caller', FLastFromID, 'Runtime should keep sender id');
    Assert.AreEqual('{"type":"offer","sdp":"runtime-offer"}', FLastMessage,
      'Runtime should keep original payload');
  finally
    Sender.Free;
    Runtime.Free;
  end;
end;

procedure TTestP2PSignalingRuntime.Test_Configure_RecreatesClientIdentity;
var
  Runtime: TP2PSignalingRuntime;
  Sender: TSignalingClient;
begin
  Runtime := TP2PSignalingRuntime.Create;
  Sender := TSignalingClient.Create(FServer.BaseURL, 'runtime-reconfig-caller');
  try
    Runtime.OnMessage :=
      procedure(AFromID, AMessage: string)
      begin
        HandleMessage(AFromID, AMessage);
      end;
    Runtime.Configure('runtime-old-id', FServer.BaseURL);
    Runtime.StartPolling;

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := FServer.IsRegistered('runtime-old-id');
      end, 2000), 'Initial runtime identity should register');

    Runtime.Configure('runtime-new-id', FServer.BaseURL);
    Runtime.StartPolling;

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := FServer.IsRegistered('runtime-new-id');
      end, 2000), 'Reconfigured runtime identity should register');

    FLastFromID := '';
    FLastMessage := '';
    FReceivedFlag := False;

    Sender.RegisterPresence;
    Sender.SendSignal('runtime-new-id', '{"type":"answer","sdp":"runtime-answer"}');

    Assert.IsTrue(WaitForFlag(FReceivedFlag, 2000),
      'Reconfigured runtime should poll with the latest local id');
    Assert.AreEqual('runtime-reconfig-caller', FLastFromID,
      'Reconfigured runtime should still report the new sender');
    Assert.AreEqual('{"type":"answer","sdp":"runtime-answer"}', FLastMessage,
      'Reconfigured runtime should receive messages sent to the new id');
  finally
    Sender.Free;
    Runtime.Free;
  end;
end;

{ TTestP2PConnection }

procedure TTestP2PConnection.HandleData(Sender: TObject; Data: TBytes);
begin
  FReceivedData := Copy(Data, 0, Length(Data));
  FReceivedFlag := True;
end;

procedure TTestP2PConnection.Test_LocalHostCandidates_CanEstablishAndTransferData;
var
  Caller: TP2PConnection;
  Callee: TP2PConnection;
  Offer: string;
  Answer: string;
  Payload: TBytes;
begin
  Caller := TP2PConnection.Create('caller-local');
  Callee := TP2PConnection.Create('callee-local');
  try
    FReceivedFlag := False;
    SetLength(FReceivedData, 0);
    Caller.UseStun := False;
    Callee.UseStun := False;
    Callee.OnDataReceived := HandleData;

    Caller.Connect('callee-local');
    Callee.Connect('caller-local');

    Offer := NormalizeSignalCandidatesToLoopback(Caller.CreateOffer);
    Answer := NormalizeSignalCandidatesToLoopback(Callee.CreateAnswer(Offer));
    Caller.ProcessAnswer(Answer);

    Assert.IsTrue(WaitForP2PConnected(Caller, Callee, 5000),
      'Two local P2P endpoints should establish connection through host candidates');
    Assert.AreEqual(Ord(p2pConnected), Ord(Caller.State), 'Caller state should be connected');
    Assert.AreEqual(Ord(p2pConnected), Ord(Callee.State), 'Callee state should be connected');

    Payload := TEncoding.UTF8.GetBytes('hello-local-p2p');
    Assert.IsTrue(Caller.Send(Payload), 'Caller should send payload after local P2P connection established');
    Assert.IsTrue(WaitForFlag(FReceivedFlag, 2000), 'Callee should receive payload from caller');
    Assert.AreEqual('hello-local-p2p', TEncoding.UTF8.GetString(FReceivedData),
      'Received P2P payload should match sent payload');
  finally
    Callee.Free;
    Caller.Free;
  end;
end;

{ TTestP2PCrossProcess }

procedure TTestP2PCrossProcess.HandleData(Sender: TObject; Data: TBytes);
begin
  FReceivedData := Copy(Data, 0, Length(Data));
  FReceivedFlag := True;
end;

procedure TTestP2PCrossProcess.Setup;
begin
  FServer := TMockSignalingServer.Create;
  FServer.Start;
  FReceivedFlag := False;
  SetLength(FReceivedData, 0);
end;

procedure TTestP2PCrossProcess.TearDown;
begin
  FreeAndNil(FServer);
end;

procedure TTestP2PCrossProcess.Test_HelperProcess_CanEstablishAndExchangeData_ThroughSignaling;
{$IFDEF MSWINDOWS}
var
  Caller: TP2PConnection;
  CallerClient: TSignalingClient;
  HelperProcess: TTestChildProcess;
  Offer: string;
  StartTime: TDateTime;
  HelperExitCode: Cardinal;
  HelperLogPath: string;
  CallerPayload: string;
  AckPayload: string;
  CallerFromID: string;
  HelperLog: string;
begin
  Caller := TP2PConnection.Create('caller-process');
  CallerClient := TSignalingClient.Create(FServer.BaseURL, 'caller-process');
  HelperLogPath := TPath.Combine(TPath.GetTempPath,
    'DeepSync_P2P_Helper_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '.log');
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := HelperLogPath;
  CallerPayload := 'hello-cross-process';
  AckPayload := 'ack-cross-process';
  CallerFromID := '';
  try
    Caller.UseStun := False;
    Caller.OnDataReceived := HandleData;

    CallerClient.OnMessage :=
      procedure(AFromID, AMessage: string)
      var
        SignalType: string;
        Payload: string;
      begin
        CallerFromID := AFromID;
        if not TP2PSignalingRuntime.NormalizeSignalMessage(AMessage, SignalType, Payload) then
          Exit;

        if SignalType = 'answer' then
          Caller.ProcessAnswer(NormalizeSignalCandidatesToLoopback(Payload))
        else if SignalType = 'candidate' then
          Caller.AddRemoteCandidate(Payload)
        else if SignalType = 'bye' then
          Caller.Disconnect;
      end;

    HelperProcess := StartChildProcess([
      P2P_HELPER_MODE,
      FServer.BaseURL,
      'callee-process',
      'caller-process',
      CallerPayload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := FServer.IsRegistered('callee-process');
      end, 3000), 'Helper process should register itself before offer');

    CallerClient.RegisterPresence;
    Caller.Connect('callee-process');
    Offer := NormalizeSignalCandidatesToLoopback(Caller.CreateOffer);
    CallerClient.SendSignal('callee-process', Offer);

    StartTime := Now;
    repeat
      CheckSynchronize(10);
      CallerClient.Poll;
      if Caller.Connected then
        Break;
      Sleep(20);
    until MilliSecondsBetween(Now, StartTime) >= 5000;

    if not Caller.Connected then
    begin
      if TFile.Exists(HelperLogPath) then
        HelperLog := TFile.ReadAllText(HelperLogPath, TEncoding.UTF8)
      else
        HelperLog := '(no helper log)';
      Assert.Fail('Cross-process caller failed to establish P2P connection. Helper log: ' + HelperLog);
    end;

    Assert.AreEqual('callee-process', CallerFromID, 'Caller should receive answer from helper identity');
    Assert.IsTrue(Caller.Send(TEncoding.UTF8.GetBytes(CallerPayload)),
      'Caller should send payload to helper after connection established');
    Assert.IsTrue(WaitForFlag(FReceivedFlag, 3000),
      'Caller should receive ack payload from helper over cross-process P2P');
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedData),
      'Helper should echo expected ack payload over cross-process P2P');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 3000, HelperExitCode),
      'Helper process should exit after successful payload exchange');
    Assert.AreEqual(Cardinal(0), HelperExitCode, 'Helper process should exit successfully');
  finally
    Caller.Free;
    CallerClient.Free;
    CloseChildProcess(HelperProcess, True);
    if TFile.Exists(HelperLogPath) then
      TFile.Delete(HelperLogPath);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process signaling regression is only executed on Windows test runs');
end;
{$ENDIF}

{ TTestChunking }

procedure TTestChunking.Test_ChunkSize_Default;
begin
  Assert.AreEqual(64 * 1024, DEFAULT_CHUNK_SIZE, 'Default chunk size should be 64KB');
end;

procedure TTestChunking.Test_ChunkCount_SmallFile;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := 1000;  // 1KB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1), ChunkCount, 'Small file should need 1 chunk');
end;

procedure TTestChunking.Test_ChunkCount_ExactChunk;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := DEFAULT_CHUNK_SIZE;  // Exactly 64KB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1), ChunkCount, 'Exact chunk size should need 1 chunk');
end;

procedure TTestChunking.Test_ChunkCount_LargeFile;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := 100 * 1024 * 1024;  // 100MB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1600), ChunkCount, '100MB should need 1600 chunks');
end;

procedure TTestChunking.Test_PacketHeader_Size;
begin
  Assert.AreEqual(16, SizeOf(TTransferPacketHeader), 
    'Packet header should be 16 bytes');
end;

procedure TTestChunking.Test_FileChunkHeader_Size;
begin
  Assert.AreEqual(40, SizeOf(TFileChunkHeader), 
    'File chunk header should be 40 bytes');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTransferProtocol);
  TDUnitX.RegisterTestFixture(TTestTransferTask);
  TDUnitX.RegisterTestFixture(TTestConnectionManager);
  TDUnitX.RegisterTestFixture(TTestSignalingClient);
  TDUnitX.RegisterTestFixture(TTestP2PSignalingRuntime);
  TDUnitX.RegisterTestFixture(TTestP2PConnection);
  TDUnitX.RegisterTestFixture(TTestP2PCrossProcess);
  TDUnitX.RegisterTestFixture(TTestChunking);

end.
