unit TestScreenShare;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.SyncObjs, System.Math,
  System.DateUtils, System.Generics.Collections,
  IdContext, IdCustomTCPServer, IdTCPServer, IdCustomHTTPServer, IdHTTPServer,
  IdExceptionCore, IdGlobal,
  FMX.Graphics, uSyncthingRelayProtocol
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.Winsock2
  {$ENDIF};

type
  [TestFixture]
  TTestScreenShareProtocol = class
  public
    [Test, Category('SlowIntegration')]
    procedure Test_PacketBuilder_BuildKeyFrame;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketBuilder_BuildAudioPacket;

    [Test, Category('SlowIntegration')]
    procedure Test_PacketBuilder_BuildCursorPacket;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketBuilder_BuildControlPacket;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketBuilder_BuildHeartbeat;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_ParseKeyFrame;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_ParseMultiplePackets;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_HandleIncompleteData;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_ParseGarbage;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_ParseInvalidVersion;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PacketParser_ParsePacketTooLarge;
    
    [Test, Category('SlowIntegration')]
    procedure Test_Packet_SerializeDeserialize;
  end;

  [TestFixture]
  TTestScreenCapture = class
  public
    [Test, Category('SlowIntegration')]
    procedure Test_CaptureFullScreen;
    
    [Test, Category('SlowIntegration')]
    procedure Test_GetMonitors;
    
    [Test, Category('SlowIntegration')]
    procedure Test_GetWindows;
    
    [Test, Category('SlowIntegration')]
    procedure Test_CaptureToJPEG;
    
    [Test, Category('SlowIntegration')]
    procedure Test_JPEGQuality;
  end;

  [TestFixture]
  TTestPlatformCaptureSupport = class
  public
    [Test, Category('SlowIntegration')]
    procedure Test_ScreenCapture_IsSupported_OnCurrentPlatform;

    [Test, Category('SlowIntegration')]
    procedure Test_AudioCapture_IsSupported_OnCurrentPlatform;

    [Test, Category('SlowIntegration')]
    procedure Test_DirectConnection_IsSupported_OnCurrentPlatform;
  end;

  [TestFixture]
  TTestSyncthingRelay = class
  public
    [Test, Category('SlowIntegration')]
    procedure Test_ExtractIPPort_TCP;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ExtractIPPort_IPv6;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ExtractIPPort_Relay;
    
    [Test, Category('SlowIntegration')]
    procedure Test_DirectConnection_Create;

    [Test, Category('SlowIntegration')]
    procedure Test_ScreenShareBridge_Defaults;

    [Test, Category('SlowIntegration')]
    procedure Test_ScreenShareBridge_HasWebRTCSignaling_WhenConfigured;

    [Test, Category('SlowIntegration')]
    procedure Test_GetScreenShareDeviceDisplayText_RelayStates;

    [Test, Category('SlowIntegration')]
    procedure Test_GetScreenShareRelayConnectError_BySignalingState;

    [Test, Category('SlowIntegration')]
    procedure Test_DeviceLocator_GetConnectedDevices_IncludesRelayDevice_FromConfigFallback;

    [Test, Category('SlowIntegration')]
    procedure Test_DeviceLocator_GetConnectedDevices_FillsMissingAddress_FromConfigFallback;
  end;

  [TestFixture]
  TTestRelayProtocol = class
  private
    FReceivedA: TBytes;
    FReceivedB: TBytes;
    FReceivedAFlag: Boolean;
    FReceivedBFlag: Boolean;
    FInvitation: TRelaySessionInvitation;
    FInvitationFlag: Boolean;
    procedure HandleDataA(Sender: TObject; Data: TBytes);
    procedure HandleDataB(Sender: TObject; Data: TBytes);
    procedure HandleInvitation(Sender: TObject; const Invitation: TRelaySessionInvitation);
  public
    [Test, Category('SlowIntegration')]
    procedure Test_TryParseRelayURL_DefaultPortAndParams;

    [Test, Category('SlowIntegration')]
    procedure Test_TryParseRelayURL_ExplicitTLSAndInsecureFlags;

    [Test, Category('SlowIntegration')]
    procedure Test_NormalizeRelayID_StripsDisplayCheckDigits;

    [Test, Category('SlowIntegration')]
    procedure Test_IsRelayCertificateSHA256Match_UsesNormalizedRelayID;

    [Test, Category('SlowIntegration')]
    procedure Test_SessionInvitation_SerializeDeserialize;

    [Test, Category('SlowIntegration')]
    procedure Test_RelaySessionConnection_CanExchangeData_ThroughMockRelay;

    [Test, Category('SlowIntegration')]
    procedure Test_RelayControlConnection_CanNegotiateSession_ThroughMockRelay;
  end;

  [TestFixture]
  TTestRelayBridgeIntegration = class
  private
    FReceivedBroadcaster: TBytes;
    FReceivedViewer: TBytes;
    FReceivedBroadcasterFlag: Boolean;
    FReceivedViewerFlag: Boolean;
    FLogMessages: TStringList;
    procedure HandleBroadcasterData(Sender: TObject; Data: TBytes);
    procedure HandleViewerData(Sender: TObject; Data: TBytes);
    procedure HandleBridgeLog(Sender: TObject; const Msg: string);
  public
    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_CanExchangeData_ThroughMockRelayAndConnectionsAPI;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_CanDiscoverRelayListener_FromDeviceAddressesConfigFallback;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_ViewerCanDiscoverRelay_FromDeviceAddressesConfigFallback;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_CanFallbackInvitationEndpoint_FromControlConnection;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_CanResolveRelayCerts_WhenConfigPathPointsToConfigXml;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_RejectsTLSRelayWithoutRelayID;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_ViewerPrefersRelayID_FromConfigFallback_WhenConnectionAddressIncomplete;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_ListenerPrefersRelayID_FromConfigFallback_WhenConnectionAddressIncomplete;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_ReportsConcreteRelayTLSError;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails;

    [Test, Category('RelayIntegration')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenDirectTCPConnectFails;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenDirectTCPConnectFails_CrossProcess;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithLoopbackCandidatesStripped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedSignaling;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedAnswerSignaling;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstAnswerDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstOfferDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwoOffersDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwoAnswersDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithOutOfOrderDelayedFirstAnswer;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithOutOfOrderDelayedFirstOffer;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndOutOfOrderDelayedFirstAnswer;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndOutOfOrderDelayedRetriedOffer;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndDelayedRetriedOffer_AndDelayedFirstAnswer;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstFourOffersAndFirstFourAnswersDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstEightOffersAndFirstEightAnswersDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwelveOffersAndFirstTwelveAnswersDropped;

    [Test, Category('CrossProcess')]
    procedure Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped;
  end;

  [TestFixture]
  TTestSyncScreenShare = class
  private
    FLogMessages: TStringList;
    FStateChanges: TList;
    FFrameCount: Integer;
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleState(Sender: TObject; Connected: Boolean);
    procedure HandleFrame(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test, Category('FMX')]
    procedure Test_CreateBroadcaster;

    [Test, Category('FMX')]
    procedure Test_CreateViewer;

    [Test, Category('FMX')]
    procedure Test_BroadcasterProperties;

    [Test, Category('FMX')]
    procedure Test_ViewerProperties;
  end;

  // Note: TTestScreenShareServer tests depend on uScreenShareServer which has
  // FMX/VCL compatibility issues with TThread.Queue in console test apps.
  // These tests are moved to separate GUI test project.
  
  [TestFixture]
  TTestViewerPermissions = class
  public
    [Test, Category('SlowIntegration')]
    procedure Test_DefaultPermissions;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ClientCreate_HasDefaultPermissions;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ClientHasPermission;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ClientGrantPermission;
    
    [Test, Category('SlowIntegration')]
    procedure Test_ClientRevokePermission;
    
    [Test, Category('SlowIntegration')]
    procedure Test_PermissionConstants;
  end;

implementation

uses
  System.JSON, System.IOUtils, System.StrUtils,
  uScreenShareProtocol, uSyncthingRelay, uSyncScreenShare, uScreenShareServer,
  uScreenCapture, uAudioCapture, uSyncthingAPI, uSyncthingModels, uP2PConnection,
  DeepBase.i18n,
  TestScreenShareBridgeProcessHelper;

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
  Result := 23967;
end;
{$ENDIF}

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

function CreateTempTestDir(const APrefix: string): string;
var
  GuidValue: TGUID;
begin
  if CreateGUID(GuidValue) <> 0 then
    raise Exception.Create('CreateGUID failed for temp test directory');
  Result := TPath.Combine(TPath.GetTempPath,
    APrefix + '-' + StringReplace(GUIDToString(GuidValue), '{', '', [rfReplaceAll]));
  Result := StringReplace(Result, '}', '', [rfReplaceAll]);
  TDirectory.CreateDirectory(Result);
end;

function CreateTempLogFilePath(const APrefix: string): string;
var
  GuidValue: TGUID;
  FileName: string;
begin
  if CreateGUID(GuidValue) <> 0 then
    raise Exception.Create('CreateGUID failed for temp log file');
  FileName := APrefix + '-' +
    StringReplace(StringReplace(GUIDToString(GuidValue), '{', '', [rfReplaceAll]),
      '}', '', [rfReplaceAll]) + '.log';
  Result := TPath.Combine(TPath.GetTempPath, FileName);
end;

procedure WriteSyncthingConfigWithRelayAddress(const AConfigDir, ADeviceID,
  ADeviceName, ARelayAddress: string);
  function EscapeXML(const AValue: string): string;
  begin
    Result := StringReplace(AValue, '&', '&amp;', [rfReplaceAll]);
    Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
    Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
    Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  end;
begin
  TFile.WriteAllText(TPath.Combine(AConfigDir, 'config.xml'),
    '<?xml version="1.0" encoding="utf-8"?>' + sLineBreak +
    '<configuration>' + sLineBreak +
    Format('  <device id="%s" name="%s">', [EscapeXML(ADeviceID), EscapeXML(ADeviceName)]) + sLineBreak +
    Format('    <address>%s</address>', [EscapeXML(ARelayAddress)]) + sLineBreak +
    '  </device>' + sLineBreak +
    '</configuration>' + sLineBreak,
    TEncoding.UTF8);
end;

type
  TSignalCandidateRewriteMode = (
    scrmNormalizeToLoopback,
    scrmPreserve,
    scrmDropLoopback
  );

  TQueuedSignal = record
    FromID: string;
    Message: string;
    AvailableAt: TDateTime;
end;

function IsLoopbackCandidateIP(const AIP: string): Boolean;
var
  Normalized: string;
begin
  Normalized := Trim(LowerCase(AIP));
  Result := (Normalized = '127.0.0.1') or StartsText('127.', Normalized) or
    (Normalized = '::1') or (Normalized = 'localhost');
end;

function RewriteSignalCandidates(const ASignalJSON: string;
  AMode: TSignalCandidateRewriteMode): string;
var
  JSON: TJSONObject;
  Candidates: TJSONArray;
  Candidate: TJSONObject;
  CandidateValue: TJSONValue;
  CandidateIP: string;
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
      for I := Candidates.Count - 1 downto 0 do
      begin
        Candidate := Candidates.Items[I] as TJSONObject;
        if Candidate <> nil then
        begin
          CandidateIP := Candidate.GetValue<string>('ip', '');
          case AMode of
            scrmNormalizeToLoopback:
              begin
                Candidate.RemovePair('ip').Free;
                Candidate.AddPair('ip', '127.0.0.1');
              end;
            scrmDropLoopback:
              begin
                if IsLoopbackCandidateIP(CandidateIP) then
                begin
                  CandidateValue := Candidates.Remove(I);
                  CandidateValue.Free;
                end;
              end;
          end;
        end;
      end;
    end;
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
end;

function NormalizeSignalCandidatesToLoopback(const ASignalJSON: string): string;
begin
  Result := RewriteSignalCandidates(ASignalJSON, scrmNormalizeToLoopback);
end;

function GetSignalMessageType(const ASignalJSON: string): string;
var
  JSON: TJSONObject;
begin
  Result := '';
  JSON := TJSONObject.ParseJSONValue(ASignalJSON) as TJSONObject;
  if JSON = nil then
    Exit;
  try
    Result := LowerCase(JSON.GetValue<string>('type', ''));
  finally
    JSON.Free;
  end;
end;

function HasNonLoopbackHostCandidateInSignalJSON(const ASignalJSON: string): Boolean;
var
  JSON: TJSONObject;
  Candidates: TJSONArray;
  Candidate: TJSONObject;
  I: Integer;
begin
  Result := False;
  JSON := TJSONObject.ParseJSONValue(ASignalJSON) as TJSONObject;
  if JSON = nil then
    Exit;
  try
    Candidates := JSON.GetValue<TJSONArray>('candidates');
    if Candidates = nil then
      Exit;

    for I := 0 to Candidates.Count - 1 do
    begin
      Candidate := Candidates.Items[I] as TJSONObject;
      if Candidate = nil then
        Continue;
      if not SameText(Candidate.GetValue<string>('type', ''), 'host') then
        Continue;
      if not IsLoopbackCandidateIP(Candidate.GetValue<string>('ip', '')) then
        Exit(True);
    end;
  finally
    JSON.Free;
  end;
end;

function CurrentMachineHasNonLoopbackHostCandidate: Boolean;
var
  Probe: TP2PConnection;
  Offer: string;
begin
  Probe := TP2PConnection.Create('candidate-probe');
  try
    Probe.UseStun := False;
    Offer := Probe.CreateOffer;
    Result := HasNonLoopbackHostCandidateInSignalJSON(Offer);
  finally
    Probe.Free;
  end;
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

function ReadChildProcessLog(const ALogPath: string): string;
begin
  try
    if (Trim(ALogPath) <> '') and TFile.Exists(ALogPath) then
      Result := TFile.ReadAllText(ALogPath, TEncoding.UTF8)
    else
      Result := '(no helper log)';
  except
    on E: Exception do
      Result := '(helper log unavailable: ' + E.Message + ')';
  end;
end;

function DescribeChildProcess(const AProcess: TTestChildProcess): string;
var
  ExitCode: Cardinal;
begin
  if AProcess.ProcessHandle = 0 then
    Exit('not-started');
  if not GetExitCodeProcess(AProcess.ProcessHandle, ExitCode) then
    Exit('exit-code-unavailable');
  if ExitCode = STILL_ACTIVE then
    Exit('running');
  Result := 'exit-code=' + IntToStr(Integer(ExitCode));
end;

function BuildCrossProcessFailureContext(const AParentLogs, AHelperLogPath: string;
  const AProcess: TTestChildProcess): string;
begin
  Result := ' Parent logs: ' + AParentLogs + ' Helper process: ' +
    DescribeChildProcess(AProcess) + ' Helper log: ' + ReadChildProcessLog(AHelperLogPath);
end;
{$ENDIF}

type
  TSyncthingConnectionMock = record
    Address: string;
    Connected: Boolean;
    Paused: Boolean;
  end;

  TMockSyncthingConnectionsServer = class
  private
    FServer: TIdHTTPServer;
    FLock: TCriticalSection;
    FPort: Word;
    FConnections: TDictionary<string, TSyncthingConnectionMock>;
    procedure HandleCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    procedure SetConnection(const ADeviceID, AAddress: string;
      AConnected: Boolean = True; APaused: Boolean = False);
    function BaseURL: string;
  end;

  TMockSignalingServer = class
  private
    FServer: TIdHTTPServer;
    FLock: TCriticalSection;
    FPort: Word;
    FCandidateRewriteMode: TSignalCandidateRewriteMode;
    FDeliveryDelayMs: Integer;
    FOfferDeliveryDelayMs: Integer;
    FAnswerDeliveryDelayMs: Integer;
    FCandidateDeliveryDelayMs: Integer;
    FByeDeliveryDelayMs: Integer;
    FFirstOfferDeliveryDelayMs: Integer;
    FFirstAnswerDeliveryDelayMs: Integer;
    FFirstCandidateDeliveryDelayMs: Integer;
    FFirstByeDeliveryDelayMs: Integer;
    FFirstOfferDeliveryDelayConsumed: Boolean;
    FFirstAnswerDeliveryDelayConsumed: Boolean;
    FFirstCandidateDeliveryDelayConsumed: Boolean;
    FFirstByeDeliveryDelayConsumed: Boolean;
    FDropOfferCount: Integer;
    FDropAnswerCount: Integer;
    FDropCandidateCount: Integer;
    FDropByeCount: Integer;
    FRegisteredIDs: TStringList;
    FPendingMessages: TObjectDictionary<string, TList<TQueuedSignal>>;
    procedure HandleCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    function ReadRequestBody(ARequestInfo: TIdHTTPRequestInfo): string;
    function GetDeliveryDelayMsForMessage(const AMessage: string): Integer;
    function ShouldDropMessage(const AMessage: string): Boolean;
    function GetDropFirstAnswer: Boolean;
    function GetDropFirstBye: Boolean;
    function GetDropFirstCandidate: Boolean;
    function GetDropFirstOffer: Boolean;
    procedure SetDropFirstAnswer(const Value: Boolean);
    procedure SetDropFirstBye(const Value: Boolean);
    procedure SetDropFirstCandidate(const Value: Boolean);
    procedure SetDropFirstOffer(const Value: Boolean);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function BaseURL: string;
    function IsRegistered(const AClientID: string): Boolean;
    property CandidateRewriteMode: TSignalCandidateRewriteMode
      read FCandidateRewriteMode write FCandidateRewriteMode;
    property DeliveryDelayMs: Integer read FDeliveryDelayMs write FDeliveryDelayMs;
    property OfferDeliveryDelayMs: Integer read FOfferDeliveryDelayMs write FOfferDeliveryDelayMs;
    property AnswerDeliveryDelayMs: Integer read FAnswerDeliveryDelayMs write FAnswerDeliveryDelayMs;
    property CandidateDeliveryDelayMs: Integer read FCandidateDeliveryDelayMs write FCandidateDeliveryDelayMs;
    property ByeDeliveryDelayMs: Integer read FByeDeliveryDelayMs write FByeDeliveryDelayMs;
    property FirstOfferDeliveryDelayMs: Integer read FFirstOfferDeliveryDelayMs write FFirstOfferDeliveryDelayMs;
    property FirstAnswerDeliveryDelayMs: Integer read FFirstAnswerDeliveryDelayMs write FFirstAnswerDeliveryDelayMs;
    property FirstCandidateDeliveryDelayMs: Integer read FFirstCandidateDeliveryDelayMs write FFirstCandidateDeliveryDelayMs;
    property FirstByeDeliveryDelayMs: Integer read FFirstByeDeliveryDelayMs write FFirstByeDeliveryDelayMs;
    property DropOfferCount: Integer read FDropOfferCount write FDropOfferCount;
    property DropAnswerCount: Integer read FDropAnswerCount write FDropAnswerCount;
    property DropCandidateCount: Integer read FDropCandidateCount write FDropCandidateCount;
    property DropByeCount: Integer read FDropByeCount write FDropByeCount;
    property DropFirstOffer: Boolean read GetDropFirstOffer write SetDropFirstOffer;
    property DropFirstAnswer: Boolean read GetDropFirstAnswer write SetDropFirstAnswer;
    property DropFirstCandidate: Boolean read GetDropFirstCandidate write SetDropFirstCandidate;
    property DropFirstBye: Boolean read GetDropFirstBye write SetDropFirstBye;
  end;

  TRelayMockConnectionMode = (
    rmcmUnknown,
    rmcmControl,
    rmcmSession
  );

  TRelayMockSessionState = class
  public
    Mode: TRelayMockConnectionMode;
    DeviceID: string;
    SessionKey: string;
    PeerContext: TIdContext;
  end;

  TRelayMockServer = class
  private
    FServer: TIdTCPServer;
    FLock: TCriticalSection;
    FPort: Word;
    FUseDefaultInvitationAddress: Boolean;
    FInvitationAddress: string;
    FInvitationPortOverride: Integer;
    FStates: TObjectDictionary<TIdContext, TRelayMockSessionState>;
    FWaiting: TDictionary<string, TIdContext>;
    FControlClients: TDictionary<string, TIdContext>;
    function GetState(AContext: TIdContext): TRelayMockSessionState;
    procedure ServerConnect(AContext: TIdContext);
    procedure ServerDisconnect(AContext: TIdContext);
    procedure ServerExecute(AContext: TIdContext);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    procedure UseDefaultInvitationEndpoint;
    procedure SetInvitationEndpoint(const AAddress: string; APortOverride: Integer = -1);
    function HasControlClient(const ADeviceID: string): Boolean;
    property Port: Word read FPort;
  end;

constructor TMockSyncthingConnectionsServer.Create;
begin
  inherited Create;
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := HandleCommand;
  FLock := TCriticalSection.Create;
  FConnections := TDictionary<string, TSyncthingConnectionMock>.Create;
end;

destructor TMockSyncthingConnectionsServer.Destroy;
begin
  Stop;
  FreeAndNil(FConnections);
  FreeAndNil(FLock);
  FreeAndNil(FServer);
  inherited;
end;

procedure TMockSyncthingConnectionsServer.Start;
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

procedure TMockSyncthingConnectionsServer.Stop;
begin
  if FServer.Active then
    FServer.Active := False;
end;

procedure TMockSyncthingConnectionsServer.SetConnection(const ADeviceID,
  AAddress: string; AConnected, APaused: Boolean);
var
  Entry: TSyncthingConnectionMock;
begin
  Entry.Address := AAddress;
  Entry.Connected := AConnected;
  Entry.Paused := APaused;

  FLock.Enter;
  try
    FConnections.AddOrSetValue(ADeviceID, Entry);
  finally
    FLock.Leave;
  end;
end;

function TMockSyncthingConnectionsServer.BaseURL: string;
begin
  Result := Format('http://127.0.0.1:%d', [FPort]);
end;

procedure TMockSyncthingConnectionsServer.HandleCommand(AContext: TIdContext;
  ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  Root: TJSONObject;
  ConnectionsObj: TJSONObject;
  Pair: TPair<string, TSyncthingConnectionMock>;
  ConnectionObj: TJSONObject;
begin
  AResponseInfo.ContentType := 'application/json; charset=utf-8';
  AResponseInfo.ResponseNo := 200;

  if SameText(ARequestInfo.Document, '/rest/system/connections') and
     SameText(ARequestInfo.Command, 'GET') then
  begin
    Root := TJSONObject.Create;
    try
      ConnectionsObj := TJSONObject.Create;
      Root.AddPair('connections', ConnectionsObj);

      FLock.Enter;
      try
        for Pair in FConnections do
        begin
          ConnectionObj := TJSONObject.Create;
          ConnectionObj.AddPair('address', Pair.Value.Address);
          ConnectionObj.AddPair('connected', TJSONBool.Create(Pair.Value.Connected));
          ConnectionObj.AddPair('paused', TJSONBool.Create(Pair.Value.Paused));
          ConnectionsObj.AddPair(Pair.Key, ConnectionObj);
        end;
      finally
        FLock.Leave;
      end;

      AResponseInfo.ContentText := Root.ToJSON;
    finally
      Root.Free;
    end;
    Exit;
  end;

  AResponseInfo.ResponseNo := 404;
  AResponseInfo.ContentText := '{}';
end;

{ TMockSignalingServer }

constructor TMockSignalingServer.Create;
begin
  inherited Create;
  FServer := TIdHTTPServer.Create(nil);
  FServer.OnCommandGet := HandleCommand;
  FLock := TCriticalSection.Create;
  FCandidateRewriteMode := scrmNormalizeToLoopback;
  FDeliveryDelayMs := 0;
  FOfferDeliveryDelayMs := -1;
  FAnswerDeliveryDelayMs := -1;
  FCandidateDeliveryDelayMs := -1;
  FByeDeliveryDelayMs := -1;
  FFirstOfferDeliveryDelayMs := -1;
  FFirstAnswerDeliveryDelayMs := -1;
  FFirstCandidateDeliveryDelayMs := -1;
  FFirstByeDeliveryDelayMs := -1;
  FFirstOfferDeliveryDelayConsumed := False;
  FFirstAnswerDeliveryDelayConsumed := False;
  FFirstCandidateDeliveryDelayConsumed := False;
  FFirstByeDeliveryDelayConsumed := False;
  FDropOfferCount := 0;
  FDropAnswerCount := 0;
  FDropCandidateCount := 0;
  FDropByeCount := 0;
  FRegisteredIDs := TStringList.Create;
  FRegisteredIDs.Sorted := True;
  FRegisteredIDs.Duplicates := dupIgnore;
  FPendingMessages := TObjectDictionary<string, TList<TQueuedSignal>>.Create([doOwnsValues]);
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

function TMockSignalingServer.GetDeliveryDelayMsForMessage(const AMessage: string): Integer;
var
  SignalType: string;
begin
  Result := Max(FDeliveryDelayMs, 0);
  SignalType := GetSignalMessageType(AMessage);

  if SignalType = 'offer' then
  begin
    if (FFirstOfferDeliveryDelayMs >= 0) and (not FFirstOfferDeliveryDelayConsumed) then
    begin
      FFirstOfferDeliveryDelayConsumed := True;
      Result := FFirstOfferDeliveryDelayMs;
      Exit;
    end;
    if FOfferDeliveryDelayMs >= 0 then
      Result := FOfferDeliveryDelayMs;
    Exit;
  end;

  if SignalType = 'answer' then
  begin
    if (FFirstAnswerDeliveryDelayMs >= 0) and (not FFirstAnswerDeliveryDelayConsumed) then
    begin
      FFirstAnswerDeliveryDelayConsumed := True;
      Result := FFirstAnswerDeliveryDelayMs;
      Exit;
    end;
    if FAnswerDeliveryDelayMs >= 0 then
      Result := FAnswerDeliveryDelayMs;
    Exit;
  end;

  if SignalType = 'candidate' then
  begin
    if (FFirstCandidateDeliveryDelayMs >= 0) and (not FFirstCandidateDeliveryDelayConsumed) then
    begin
      FFirstCandidateDeliveryDelayConsumed := True;
      Result := FFirstCandidateDeliveryDelayMs;
      Exit;
    end;
    if FCandidateDeliveryDelayMs >= 0 then
      Result := FCandidateDeliveryDelayMs;
    Exit;
  end;

  if SignalType = 'bye' then
  begin
    if (FFirstByeDeliveryDelayMs >= 0) and (not FFirstByeDeliveryDelayConsumed) then
    begin
      FFirstByeDeliveryDelayConsumed := True;
      Result := FFirstByeDeliveryDelayMs;
      Exit;
    end;
    if FByeDeliveryDelayMs >= 0 then
      Result := FByeDeliveryDelayMs;
    Exit;
  end;
end;

function TMockSignalingServer.GetDropFirstAnswer: Boolean;
begin
  Result := FDropAnswerCount > 0;
end;

function TMockSignalingServer.GetDropFirstBye: Boolean;
begin
  Result := FDropByeCount > 0;
end;

function TMockSignalingServer.GetDropFirstCandidate: Boolean;
begin
  Result := FDropCandidateCount > 0;
end;

function TMockSignalingServer.GetDropFirstOffer: Boolean;
begin
  Result := FDropOfferCount > 0;
end;

procedure TMockSignalingServer.SetDropFirstAnswer(const Value: Boolean);
begin
  if Value then
    FDropAnswerCount := 1
  else
    FDropAnswerCount := 0;
end;

procedure TMockSignalingServer.SetDropFirstBye(const Value: Boolean);
begin
  if Value then
    FDropByeCount := 1
  else
    FDropByeCount := 0;
end;

procedure TMockSignalingServer.SetDropFirstCandidate(const Value: Boolean);
begin
  if Value then
    FDropCandidateCount := 1
  else
    FDropCandidateCount := 0;
end;

procedure TMockSignalingServer.SetDropFirstOffer(const Value: Boolean);
begin
  if Value then
    FDropOfferCount := 1
  else
    FDropOfferCount := 0;
end;

function TMockSignalingServer.ShouldDropMessage(const AMessage: string): Boolean;
var
  SignalType: string;
begin
  Result := False;
  SignalType := GetSignalMessageType(AMessage);

  if SignalType = 'offer' then
  begin
    Result := FDropOfferCount > 0;
    if Result then
      Dec(FDropOfferCount);
    Exit;
  end;

  if SignalType = 'answer' then
  begin
    Result := FDropAnswerCount > 0;
    if Result then
      Dec(FDropAnswerCount);
    Exit;
  end;

  if SignalType = 'candidate' then
  begin
    Result := FDropCandidateCount > 0;
    if Result then
      Dec(FDropCandidateCount);
    Exit;
  end;

  if SignalType = 'bye' then
  begin
    Result := FDropByeCount > 0;
    if Result then
      Dec(FDropByeCount);
    Exit;
  end;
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
  Pending: TList<TQueuedSignal>;
  Signal: TQueuedSignal;
  HasSignal: Boolean;
  I: Integer;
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
      MessageText := RewriteSignalCandidates(MessageText, FCandidateRewriteMode);
    finally
      JSON.Free;
    end;

    FLock.Enter;
    try
      if ShouldDropMessage(MessageText) then
      begin
        AResponseInfo.ContentText := '{"ok":true}';
        Exit;
      end;

      if not FPendingMessages.TryGetValue(ToID, Pending) then
      begin
        Pending := TList<TQueuedSignal>.Create;
        FPendingMessages.Add(ToID, Pending);
      end;
      Signal.FromID := FromID;
      Signal.Message := MessageText;
      Signal.AvailableAt := IncMilliSecond(Now, GetDeliveryDelayMsForMessage(MessageText));
      Pending.Add(Signal);
    finally
      FLock.Leave;
    end;

    AResponseInfo.ContentText := '{"ok":true}';
    Exit;
  end;

  if SameText(ARequestInfo.Document, '/poll') and SameText(ARequestInfo.Command, 'GET') then
  begin
    ClientID := ARequestInfo.Params.Values['id'];
    HasSignal := False;

    FLock.Enter;
    try
      if FPendingMessages.TryGetValue(ClientID, Pending) and (Pending.Count > 0) then
      begin
        for I := 0 to Pending.Count - 1 do
        begin
          Signal := Pending[I];
          if Signal.AvailableAt <= Now then
          begin
            Pending.Delete(I);
            HasSignal := True;
            Break;
          end;
        end;
      end;
    finally
      FLock.Leave;
    end;

    if not HasSignal then
    begin
      AResponseInfo.ResponseNo := 204;
      AResponseInfo.ContentText := '';
      Exit;
    end;

    AResponseInfo.ContentText := Format('{"from":"%s","message":"%s"}',
      [StringReplace(Signal.FromID, '"', '\"', [rfReplaceAll]),
       StringReplace(Signal.Message, '"', '\"', [rfReplaceAll])]);
    Exit;
  end;

  AResponseInfo.ResponseNo := 404;
  AResponseInfo.ContentText := '{"error":"not found"}';
end;

constructor TRelayMockServer.Create;
begin
  inherited Create;
  FServer := TIdTCPServer.Create(nil);
  FServer.OnConnect := ServerConnect;
  FServer.OnDisconnect := ServerDisconnect;
  FServer.OnExecute := ServerExecute;
  FLock := TCriticalSection.Create;
  FUseDefaultInvitationAddress := True;
  FInvitationAddress := '127.0.0.1';
  FInvitationPortOverride := -1;
  FStates := TObjectDictionary<TIdContext, TRelayMockSessionState>.Create([doOwnsValues]);
  FWaiting := TDictionary<string, TIdContext>.Create;
  FControlClients := TDictionary<string, TIdContext>.Create;
end;

destructor TRelayMockServer.Destroy;
begin
  Stop;
  FreeAndNil(FControlClients);
  FreeAndNil(FWaiting);
  FreeAndNil(FStates);
  FreeAndNil(FLock);
  FreeAndNil(FServer);
  inherited;
end;

procedure TRelayMockServer.Start;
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

procedure TRelayMockServer.Stop;
begin
  if FServer.Active then
    FServer.Active := False;
end;

procedure TRelayMockServer.UseDefaultInvitationEndpoint;
begin
  FUseDefaultInvitationAddress := True;
  FInvitationAddress := '127.0.0.1';
  FInvitationPortOverride := -1;
end;

procedure TRelayMockServer.SetInvitationEndpoint(const AAddress: string;
  APortOverride: Integer);
begin
  FUseDefaultInvitationAddress := False;
  FInvitationAddress := AAddress;
  FInvitationPortOverride := APortOverride;
end;

function TRelayMockServer.HasControlClient(const ADeviceID: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FControlClients.ContainsKey(LowerCase(Trim(ADeviceID)));
  finally
    FLock.Leave;
  end;
end;

function TRelayMockServer.GetState(AContext: TIdContext): TRelayMockSessionState;
begin
  FLock.Enter;
  try
    if not FStates.TryGetValue(AContext, Result) then
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

procedure TRelayMockServer.ServerConnect(AContext: TIdContext);
var
  State: TRelayMockSessionState;
begin
  State := TRelayMockSessionState.Create;
  State.Mode := rmcmUnknown;
  AContext.Connection.IOHandler.ReadTimeout := 100;
  FLock.Enter;
  try
    FStates.Add(AContext, State);
  finally
    FLock.Leave;
  end;
end;

procedure TRelayMockServer.ServerDisconnect(AContext: TIdContext);
var
  State: TRelayMockSessionState;
  Pair: TPair<string, TIdContext>;
  PeerState: TRelayMockSessionState;
  WaitingKeyToRemove: string;
  ControlKeyToRemove: string;
begin
  WaitingKeyToRemove := '';
  ControlKeyToRemove := '';
  FLock.Enter;
  try
    if FStates.TryGetValue(AContext, State) then
    begin
      for Pair in FWaiting do
      begin
        if Pair.Value = AContext then
        begin
          WaitingKeyToRemove := Pair.Key;
          Break;
        end;
      end;

      for Pair in FControlClients do
      begin
        if Pair.Value = AContext then
        begin
          ControlKeyToRemove := Pair.Key;
          Break;
        end;
      end;

      if WaitingKeyToRemove <> '' then
        FWaiting.Remove(WaitingKeyToRemove);
      if ControlKeyToRemove <> '' then
        FControlClients.Remove(ControlKeyToRemove);

      if Assigned(State.PeerContext) and FStates.TryGetValue(State.PeerContext, PeerState) then
        PeerState.PeerContext := nil;

      FStates.Remove(AContext);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TRelayMockServer.ServerExecute(AContext: TIdContext);
var
  State: TRelayMockSessionState;
  PeerState: TRelayMockSessionState;
  PeerContext: TIdContext;
  ControlContext: TIdContext;
  Header: TRelayMessageHeader;
  Payload: TBytes;
  SessionKey: string;
  DeviceID: string;
  TargetDeviceID: string;
  ResponsePayload: TBytes;
  Invitation: TRelaySessionInvitation;
  Available: Integer;
  RawBytes: TIdBytes;
  SessionGuid: TGUID;
begin
  State := GetState(AContext);
  if State = nil then
    Exit;

  if State.Mode = rmcmSession then
  begin
    try
      AContext.Connection.IOHandler.CheckForDataOnSource(10);
      Available := AContext.Connection.IOHandler.InputBuffer.Size;
      if Available <= 0 then
      begin
        Sleep(10);
        Exit;
      end;

      SetLength(RawBytes, Available);
      AContext.Connection.IOHandler.ReadBytes(RawBytes, Available, False);

      PeerContext := nil;
      FLock.Enter;
      try
        if FStates.TryGetValue(AContext, State) then
          PeerContext := State.PeerContext;
      finally
        FLock.Leave;
      end;

      if Assigned(PeerContext) and PeerContext.Connection.Connected then
        PeerContext.Connection.IOHandler.Write(RawBytes, Length(RawBytes));
    except
      on E: EIdReadTimeout do
        Exit;
      on E: Exception do
      begin
        AContext.Connection.Disconnect;
        Exit;
      end;
    end;
    Exit;
  end;

  try
    AContext.Connection.IOHandler.CheckForDataOnSource(10);
    if AContext.Connection.IOHandler.InputBuffer.Size < 12 then
      Exit;
    if not TRelayProtocol.ReadFrame(AContext.Connection.IOHandler, Header, Payload) then
      Exit;
  except
    on E: EIdReadTimeout do
      Exit;
    on E: Exception do
    begin
      AContext.Connection.Disconnect;
      Exit;
    end;
  end;

  if State.Mode = rmcmControl then
  begin
    case Header.MessageType of
      Ord(rmtPing):
        TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtPong, nil);
      Ord(rmtPong):
        ;
    else
      begin
        ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcUnexpectedMessage),
          'unexpected control message');
        TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
      end;
    end;
    Exit;
  end;

  case Header.MessageType of
    Ord(rmtJoinRelayRequest):
      begin
        if (not TRelayProtocol.TryParseJoinRelayRequest(Payload, DeviceID)) or
           (Trim(DeviceID) = '') then
        begin
          ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcUnexpectedMessage),
            'mock relay requires a device id hint');
          TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
          AContext.Connection.Disconnect;
          Exit;
        end;

        State.Mode := rmcmControl;
        State.DeviceID := Trim(DeviceID);
        ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcSuccess), 'joined relay');
        TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);

        FLock.Enter;
        try
          FControlClients.AddOrSetValue(LowerCase(State.DeviceID), AContext);
        finally
          FLock.Leave;
        end;
      end;

    Ord(rmtConnectRequest):
      begin
        if not TRelayProtocol.TryParseConnectRequest(Payload, TargetDeviceID) then
        begin
          ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcUnexpectedMessage),
            'invalid connect request payload');
          TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
          AContext.Connection.Disconnect;
          Exit;
        end;

        ControlContext := nil;
        FLock.Enter;
        try
          FControlClients.TryGetValue(LowerCase(Trim(TargetDeviceID)), ControlContext);
        finally
          FLock.Leave;
        end;

        if (not Assigned(ControlContext)) or (not ControlContext.Connection.Connected) then
        begin
          ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcNotFound), 'target device not joined');
          TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
          Exit;
        end;

        if CreateGUID(SessionGuid) <> 0 then
          raise Exception.Create('CreateGUID failed in relay mock');
        SessionKey := GUIDToString(SessionGuid);

        Invitation.FromID := Trim(TargetDeviceID);
        Invitation.SessionKey := SessionKey;
        if FUseDefaultInvitationAddress then
          Invitation.Address := '127.0.0.1'
        else
          Invitation.Address := FInvitationAddress;
        if FInvitationPortOverride >= 0 then
          Invitation.Port := Word(FInvitationPortOverride)
        else
          Invitation.Port := FPort;
        Invitation.ServerSocket := False;
        TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtSessionInvitation,
          TRelayProtocol.BuildSessionInvitation(Invitation));

        Invitation.FromID := 'mock-temporary-client';
        Invitation.ServerSocket := True;
        TRelayProtocol.WriteFrame(ControlContext.Connection.IOHandler, rmtSessionInvitation,
          TRelayProtocol.BuildSessionInvitation(Invitation));
      end;

    Ord(rmtJoinSessionRequest):
      begin
        if not TRelayProtocol.TryParseJoinSessionRequest(Payload, SessionKey) then
        begin
          ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcUnexpectedMessage),
            'invalid join session payload');
          TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
          AContext.Connection.Disconnect;
          Exit;
        end;

        State.Mode := rmcmSession;
        State.SessionKey := SessionKey;
        ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcSuccess), 'joined');
        TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);

        FLock.Enter;
        try
          if FWaiting.TryGetValue(SessionKey, PeerContext) and (PeerContext <> AContext) then
          begin
            FWaiting.Remove(SessionKey);
            State.PeerContext := PeerContext;
            if FStates.TryGetValue(PeerContext, PeerState) then
              PeerState.PeerContext := AContext;
          end
          else
            FWaiting.AddOrSetValue(SessionKey, AContext);
        finally
          FLock.Leave;
        end;
      end;

  else
    begin
      ResponsePayload := TRelayProtocol.BuildResponse(Ord(rrcUnexpectedMessage),
        'unsupported relay message');
      TRelayProtocol.WriteFrame(AContext.Connection.IOHandler, rmtResponse, ResponsePayload);
      AContext.Connection.Disconnect;
    end;
  end;
end;

{ TTestScreenShareProtocol }

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildKeyFrame;
var
  Builder: TPacketBuilder;
  JpegData, Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    SetLength(JpegData, 100);
    FillChar(JpegData[0], 100, $FF);
    
    Packet := Builder.BuildKeyFrame(JpegData);
    
    Assert.IsTrue(Length(Packet) > 100, 'Packet should include header + data');
    // Magic check (Big Endian)
    Assert.AreEqual(Byte($4F), Packet[0], 'Magic[0] should be 0x4F (O)');
    Assert.AreEqual(Byte($53), Packet[1], 'Magic[1] should be 0x53 (S)');
    Assert.AreEqual(Byte(Ord(ftKeyFrame)), Packet[3], 'FrameType should be KeyFrame');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildAudioPacket;
var
  Builder: TPacketBuilder;
  AudioData, Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    SetLength(AudioData, 1024);
    FillChar(AudioData[0], 1024, $AA);
    
    Packet := Builder.BuildAudioPacket(AudioData);
    
    Assert.IsTrue(Length(Packet) > 1024, 'Packet should include header + data');
    Assert.AreEqual(Byte(Ord(ftAudio)), Packet[3], 'FrameType should be Audio');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildCursorPacket;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  XNorm, YNorm: Single;
  Offset: Integer;
  DevLen, NickLen: Integer;
  DevID, Nick: string;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    Packet := Builder.BuildCursorPacket('dev-1', 'Alice', 0.25, 0.75);
    Parser.AddData(Packet);

    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse cursor packet');
    Assert.AreEqual(ftCursor, ParsedPacket.FrameType, 'FrameType should be Cursor');
    Assert.IsTrue(Length(ParsedPacket.Data) >= 6, 'Cursor packet data should have minimal length');

    // Parse payload (same format as uSyncScreenShare.ProcessPacket)
    var RawX: Word := NetworkToHost(PWord(@ParsedPacket.Data[0])^);
    XNorm := RawX / 65535.0;
    var RawY: Word := NetworkToHost(PWord(@ParsedPacket.Data[2])^);
    YNorm := RawY / 65535.0;

    Assert.AreEqual(0.25, XNorm, 0.01, 'XNorm should be close to 0.25');
    Assert.AreEqual(0.75, YNorm, 0.01, 'YNorm should be close to 0.75');

    Offset := 4;
    DevLen := ParsedPacket.Data[Offset];
    Inc(Offset);
    DevID := TEncoding.UTF8.GetString(Copy(ParsedPacket.Data, Offset, DevLen));
    Inc(Offset, DevLen);

    NickLen := ParsedPacket.Data[Offset];
    Inc(Offset);
    Nick := TEncoding.UTF8.GetString(Copy(ParsedPacket.Data, Offset, NickLen));

    Assert.AreEqual('dev-1', DevID, 'DeviceID should match');
    Assert.AreEqual('Alice', Nick, 'Nickname should match');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildControlPacket;
var
  Builder: TPacketBuilder;
  Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildControlPacket(ccRequestKeyFrame, 0);
    
    Assert.IsTrue(Length(Packet) > 0, 'Packet should not be empty');
    Assert.AreEqual(Byte(Ord(ftControl)), Packet[3], 'FrameType should be Control');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildHeartbeat;
var
  Builder: TPacketBuilder;
  Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildHeartbeat;
    
    Assert.IsTrue(Length(Packet) >= 20, 'Heartbeat should have minimal header');
    Assert.AreEqual(Byte(Ord(ftHeartbeat)), Packet[3], 'FrameType should be Heartbeat');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseKeyFrame;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  JpegData, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(JpegData, 50);
    FillChar(JpegData[0], 50, $AB);
    
    Packet := Builder.BuildKeyFrame(JpegData);
    Parser.AddData(Packet);
    
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse packet');
    Assert.AreEqual(ftKeyFrame, ParsedPacket.FrameType, 'FrameType should be KeyFrame');
    Assert.AreEqual(50, Integer(ParsedPacket.DataSize), 'DataSize should be 50');
    Assert.AreEqual(Byte($AB), ParsedPacket.Data[0], 'Data content should match');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseMultiplePackets;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data1, Data2, Packet1, Packet2: TBytes;
  ParsedPacket: TScreenSharePacket;
  Count: Integer;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(Data1, 30);
    SetLength(Data2, 40);
    FillChar(Data1[0], 30, $11);
    FillChar(Data2[0], 40, $22);
    
    Packet1 := Builder.BuildKeyFrame(Data1);
    Packet2 := Builder.BuildAudioPacket(Data2);
    
    // 一次性添加两个包的数据
    Parser.AddData(Packet1);
    Parser.AddData(Packet2);
    
    Count := 0;
    while Parser.TryParsePacket(ParsedPacket) do
      Inc(Count);
    
    Assert.AreEqual(2, Count, 'Should parse 2 packets');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseGarbage;
var
  Parser: TPacketParser;
  Garbage, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Builder: TPacketBuilder;
begin
  Parser := TPacketParser.Create;
  Builder := TPacketBuilder.Create;
  try
    SetLength(Garbage, 10);
    FillChar(Garbage[0], 10, $FF); // Invalid magic
    
    Parser.AddData(Garbage);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse garbage');
    
    // Add valid packet after garbage
    SetLength(Packet, 10);
    Packet := Builder.BuildHeartbeat;
    Parser.AddData(Packet);
    
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should recover and parse valid packet');
    Assert.AreEqual(ftHeartbeat, ParsedPacket.FrameType, 'Should match valid packet');
  finally
    Builder.Free;
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseInvalidVersion;
var
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Builder: TPacketBuilder;
begin
  Parser := TPacketParser.Create;
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildHeartbeat;
    Packet[2] := 99; // Invalid version
    
    Parser.AddData(Packet);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse invalid version');
  finally
    Builder.Free;
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParsePacketTooLarge;
var
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Header: array[0..19] of Byte;
begin
  Parser := TPacketParser.Create;
  try
    // Manually construct header with huge size
    Header[0] := $4F; Header[1] := $53; // Magic
    Header[2] := 1; // Version
    Header[3] := Ord(ftKeyFrame);
    // DataSize = MAX_PACKET_SIZE + 1 (Big Endian)
    // MAX_PACKET_SIZE = 1MB (1048576) = 0x100000
    // 0x100001 = 00 10 00 01
    Header[16] := $00;
    Header[17] := $10;
    Header[18] := $00;
    Header[19] := $01;
    
    SetLength(Packet, 20);
    Move(Header[0], Packet[0], 20);
    
    Parser.AddData(Packet);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should reject oversized packet');
  finally
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_HandleIncompleteData;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(Data, 100);
    Packet := Builder.BuildKeyFrame(Data);
    
    // 只添加一半数据
    var HalfPacket: TBytes;
    SetLength(HalfPacket, Length(Packet) div 2);
    Move(Packet[0], HalfPacket[0], Length(HalfPacket));
    
    Parser.AddData(HalfPacket);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse incomplete data');
    
    // 添加剩余数据
    var RestPacket: TBytes;
    SetLength(RestPacket, Length(Packet) - Length(HalfPacket));
    Move(Packet[Length(HalfPacket)], RestPacket[0], Length(RestPacket));
    
    Parser.AddData(RestPacket);
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse after complete data');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_Packet_SerializeDeserialize;
var
  Original, Parsed: TScreenSharePacket;
  Serialized: TBytes;
begin
  Original.FrameType := ftKeyFrame;
  Original.Timestamp := 12345678;
  Original.SequenceNum := 99;
  SetLength(Original.Data, 64);
  FillChar(Original.Data[0], 64, $CD);
  Original.DataSize := 64;
  
  Serialized := Original.Serialize;
  
  Assert.IsTrue(TScreenSharePacket.Deserialize(Serialized, Parsed), 'Should deserialize');
  Assert.AreEqual(Original.FrameType, Parsed.FrameType, 'FrameType should match');
  Assert.AreEqual(Original.Timestamp, Parsed.Timestamp, 'Timestamp should match');
  Assert.AreEqual(Original.SequenceNum, Parsed.SequenceNum, 'SequenceNum should match');
  Assert.AreEqual(Original.DataSize, Parsed.DataSize, 'DataSize should match');
end;

{ TTestScreenCapture }

procedure TTestScreenCapture.Test_CaptureFullScreen;
var
  Capture: TScreenCapture;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Assert.AreEqual(cstFullScreen, Capture.SourceType, 'SourceType should be FullScreen');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_GetMonitors;
var
  Capture: TScreenCapture;
  Monitors: TArray<TMonitorInfo>;
begin
  Capture := TScreenCapture.Create;
  try
    Monitors := Capture.GetMonitors;
    Assert.IsTrue(Length(Monitors) >= 1, 'Should have at least 1 monitor');
    Assert.IsTrue(Monitors[0].Bounds.Width > 0, 'Monitor width should be > 0');
    Assert.IsTrue(Monitors[0].Bounds.Height > 0, 'Monitor height should be > 0');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_GetWindows;
var
  Capture: TScreenCapture;
  Windows: TArray<TWindowInfo>;
begin
  Capture := TScreenCapture.Create;
  try
    Windows := Capture.GetWindows;
    // 可能没有可捕获的窗口，但调用不应崩溃
    Assert.Pass('GetWindows completed without error');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_CaptureToJPEG;
var
  Capture: TScreenCapture;
  Stream: TMemoryStream;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Capture.JPEGQuality := 50;
    
    Stream := Capture.CaptureToJPEG;
    try
      Assert.IsNotNull(Stream, 'Stream should not be nil');
      Assert.IsTrue(Stream.Size > 0, 'Stream should have data');
      
      // 检查 JPEG 魔数
      Stream.Position := 0;
      var Magic: Word;
      Stream.ReadBuffer(Magic, 2);
      Assert.AreEqual(Word($D8FF), Magic, 'Should be valid JPEG (FFD8)');
    finally
      Stream.Free;
    end;
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_JPEGQuality;
var
  Capture: TScreenCapture;
  StreamLow, StreamHigh: TMemoryStream;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    
    // 低质量
    Capture.JPEGQuality := 20;
    StreamLow := Capture.CaptureToJPEG;
    
    // 高质量
    Capture.JPEGQuality := 90;
    StreamHigh := Capture.CaptureToJPEG;
    
    try
      Assert.IsTrue(StreamHigh.Size > StreamLow.Size, 
        'High quality should produce larger file');
    finally
      StreamLow.Free;
      StreamHigh.Free;
    end;
  finally
    Capture.Free;
  end;
end;

{ TTestPlatformCaptureSupport }

procedure TTestPlatformCaptureSupport.Test_ScreenCapture_IsSupported_OnCurrentPlatform;
begin
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TScreenCapture.IsSupported,
    'Windows build should report screen capture support');
  {$ELSE}
  Assert.IsFalse(TScreenCapture.IsSupported,
    'Non-Windows build should currently report screen capture as unsupported');
  {$ENDIF}
end;

procedure TTestPlatformCaptureSupport.Test_AudioCapture_IsSupported_OnCurrentPlatform;
begin
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TAudioCapture.IsSupported,
    'Windows build should report audio capture support');
  Assert.IsTrue(TAudioPlayer.IsSupported,
    'Windows build should report audio playback support');
  {$ELSE}
  Assert.IsFalse(TAudioCapture.IsSupported,
    'Non-Windows build should currently report audio capture as unsupported');
  Assert.IsFalse(TAudioPlayer.IsSupported,
    'Non-Windows build should currently report audio playback as unsupported');
  {$ENDIF}
end;

procedure TTestPlatformCaptureSupport.Test_DirectConnection_IsSupported_OnCurrentPlatform;
begin
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TDirectConnection.IsSupported,
    'Windows build should report direct TCP support');
  {$ELSE}
  Assert.IsFalse(TDirectConnection.IsSupported,
    'Non-Windows build should currently report direct TCP as unsupported');
  {$ENDIF}
end;

{ TTestSyncthingRelay }

procedure TTestSyncthingRelay.Test_ExtractIPPort_TCP;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsTrue(Locator.ExtractIPPort('tcp://192.168.1.100:22000', IP, Port),
      'Should extract TCP address');
    Assert.AreEqual('192.168.1.100', IP, 'IP should match');
    Assert.AreEqual(Word(22000), Port, 'Port should match');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ExtractIPPort_IPv6;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsTrue(Locator.ExtractIPPort('tcp://[::1]:22000', IP, Port),
      'Should extract IPv6 address');
    Assert.AreEqual('::1', IP, 'IP should match');
    Assert.AreEqual(Word(22000), Port, 'Port should match');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ExtractIPPort_Relay;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsFalse(Locator.ExtractIPPort('relay://relay.syncthing.net:443', IP, Port),
      'Should not extract Relay address (not supported for direct connection)');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_DirectConnection_Create;
var
  Conn: TDirectConnection;
begin
  Conn := TDirectConnection.Create;
  try
    Assert.IsFalse(Conn.Connected, 'Should not be connected initially');
    Assert.AreEqual('', Conn.RemoteIP, 'RemoteIP should be empty');
    Assert.AreEqual(Word(0), Conn.RemotePort, 'RemotePort should be 0');
  finally
    Conn.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ScreenShareBridge_Defaults;
var
  Bridge: TSyncthingScreenShareBridge;
begin
  Bridge := TSyncthingScreenShareBridge.Create(nil);
  try
    Assert.IsFalse(Bridge.Connected, 'Bridge should not be connected initially');
    Assert.IsFalse(Bridge.HasWebRTCSignaling, 'Bridge should not have signaling by default');
    Assert.AreEqual(sstNone, Bridge.ActiveTransport, 'Default transport should be none');
  finally
    Bridge.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ScreenShareBridge_HasWebRTCSignaling_WhenConfigured;
var
  Bridge: TSyncthingScreenShareBridge;
begin
  Bridge := TSyncthingScreenShareBridge.Create(nil);
  try
    Bridge.LocalDeviceID := 'device-a';
    Assert.IsFalse(Bridge.HasWebRTCSignaling, 'Missing signaling URL should keep signaling disabled');

    Bridge.SignalingServerURL := 'http://127.0.0.1:8080';
    Assert.IsTrue(Bridge.HasWebRTCSignaling, 'Configured device id and signaling URL should enable WebRTC signaling');
  finally
    Bridge.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_GetScreenShareDeviceDisplayText_RelayStates;
var
  Info: TDeviceConnectionInfo;
begin
  Info.DeviceID := '';
  Info.DeviceName := 'Peer Device';
  Info.Address := '';
  Info.Connected := False;
  Info.IsRelay := True;
  Info.Paused := False;

  Assert.AreEqual(TFmt('ScreenShare.DeviceRelayNeedsSignaling', [Info.DeviceName]),
    GetScreenShareDeviceDisplayText(Info, False),
    'Relay device should show signaling-required label when signaling is missing');
  Assert.AreEqual(TFmt('ScreenShare.DeviceRelayWithP2P', [Info.DeviceName]),
    GetScreenShareDeviceDisplayText(Info, True),
    'Relay device should show P2P fallback label when signaling is configured');

  Info.IsRelay := False;
  Assert.AreEqual(TFmt('ScreenShare.DeviceDirect', [Info.DeviceName]),
    GetScreenShareDeviceDisplayText(Info, False),
    'Direct device should keep direct label');
end;

procedure TTestSyncthingRelay.Test_GetScreenShareRelayConnectError_BySignalingState;
begin
  Assert.AreEqual(T('ScreenShare.RelayConnectNeedsSignaling'),
    GetScreenShareRelayConnectError(False),
    'Missing signaling should return the setup guidance');
  Assert.AreEqual(T('ScreenShare.RelayP2PConnectFailed'),
    GetScreenShareRelayConnectError(True),
    'Configured signaling should return the fallback failure reason');
end;

procedure TTestSyncthingRelay.Test_DeviceLocator_GetConnectedDevices_IncludesRelayDevice_FromConfigFallback;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  API: TSyncthingAPI;
  Locator: TSyncthingDeviceLocator;
  Devices: TArray<TDeviceConnectionInfo>;
  ConfigDir: string;
  RelayAddress: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  API := nil;
  Locator := nil;
  ConfigDir := '';
  RelayAddress := 'relay://127.0.0.1:23067/?insecure=1';
  try
    ConnectionsServer.Start;

    ConfigDir := CreateTempTestDir('DeepSync-device-list-fallback');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-relay', 'Relay Device', RelayAddress);

    API := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    API.ConfigPath := ConfigDir;
    Locator := TSyncthingDeviceLocator.Create(API);

    Devices := Locator.GetConnectedDevices;
    Assert.AreEqual<Integer>(1, Length(Devices),
      'Config-only relay device should still be enumerated for screen-share selection');
    Assert.AreEqual('device-relay', Devices[0].DeviceID,
      'Device id should come from config fallback');
    Assert.AreEqual('Relay Device', Devices[0].DeviceName,
      'Device name should come from config fallback');
    Assert.AreEqual(RelayAddress, Devices[0].Address,
      'Relay address should come from config fallback');
    Assert.IsFalse(Devices[0].Connected,
      'Config-only fallback device should not pretend to be actively connected');
    Assert.IsTrue(Devices[0].IsRelay,
      'Config-only fallback entry should keep relay semantics');
  finally
    Locator.Free;
    API.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

procedure TTestSyncthingRelay.Test_DeviceLocator_GetConnectedDevices_FillsMissingAddress_FromConfigFallback;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  API: TSyncthingAPI;
  Locator: TSyncthingDeviceLocator;
  Devices: TArray<TDeviceConnectionInfo>;
  ConfigDir: string;
  RelayAddress: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  API := nil;
  Locator := nil;
  ConfigDir := '';
  RelayAddress := 'relay://127.0.0.1:23068/?insecure=1';
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-relay', '', True, False);

    ConfigDir := CreateTempTestDir('DeepSync-device-address-fallback');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-relay', 'Relay Device', RelayAddress);

    API := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    API.ConfigPath := ConfigDir;
    Locator := TSyncthingDeviceLocator.Create(API);

    Devices := Locator.GetConnectedDevices;
    Assert.AreEqual<Integer>(1, Length(Devices),
      'Connected device with missing address should still appear once after fallback merge');
    Assert.AreEqual('device-relay', Devices[0].DeviceID,
      'Merged connection should keep the original device id');
    Assert.AreEqual('Relay Device', Devices[0].DeviceName,
      'Merged connection should pick up the config device name');
    Assert.AreEqual(RelayAddress, Devices[0].Address,
      'Merged connection should backfill the missing address from config');
    Assert.IsTrue(Devices[0].Connected,
      'Merged entry should preserve the active connection state');
    Assert.IsTrue(Devices[0].IsRelay,
      'Merged entry should preserve relay semantics after address backfill');
  finally
    Locator.Free;
    API.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

{ TTestRelayProtocol }

procedure TTestRelayProtocol.HandleDataA(Sender: TObject; Data: TBytes);
begin
  FReceivedA := Copy(Data, 0, Length(Data));
  FReceivedAFlag := True;
end;

procedure TTestRelayProtocol.HandleDataB(Sender: TObject; Data: TBytes);
begin
  FReceivedB := Copy(Data, 0, Length(Data));
  FReceivedBFlag := True;
end;

procedure TTestRelayProtocol.HandleInvitation(Sender: TObject;
  const Invitation: TRelaySessionInvitation);
begin
  FInvitation := Invitation;
  FInvitationFlag := True;
end;

procedure TTestRelayProtocol.Test_TryParseRelayURL_DefaultPortAndParams;
var
  Info: TRelayURLInfo;
begin
  Assert.IsTrue(TRelayProtocol.TryParseRelayURL(
    'relay://relay.example.com/?id=ABC123&token=token-value', Info),
    'Relay URL with id/token should parse');
  Assert.AreEqual('relay.example.com', Info.Host, 'Host should match relay URL');
  Assert.AreEqual(Word(DEFAULT_RELAY_PORT), Info.Port, 'Default relay port should be applied');
  Assert.AreEqual('ABC123', Info.RelayID, 'Relay id should be parsed from query');
  Assert.AreEqual('token-value', Info.Token, 'Relay token should be parsed from query');
  Assert.IsTrue(Info.UseTLS, 'Non-loopback relay URLs should default to TLS');
end;

procedure TTestRelayProtocol.Test_TryParseRelayURL_ExplicitTLSAndInsecureFlags;
var
  Info: TRelayURLInfo;
begin
  Assert.IsTrue(TRelayProtocol.TryParseRelayURL(
    'relay://127.0.0.1:23000/?insecure=1', Info),
    'Loopback relay URL with insecure=1 should parse');
  Assert.IsFalse(Info.UseTLS,
    'Explicit insecure=1 should keep loopback relay on plain TCP');

  Assert.IsTrue(TRelayProtocol.TryParseRelayURL(
    'relay://127.0.0.1:23000/?tls=1', Info),
    'Loopback relay URL with tls=1 should parse');
  Assert.IsTrue(Info.UseTLS,
    'Explicit tls=1 should force TLS even on loopback relay');

  Assert.IsTrue(TRelayProtocol.TryParseRelayURL(
    'relay://relay.example.com:443/?insecure=true', Info),
    'Non-loopback relay URL with insecure=true should parse');
  Assert.IsFalse(Info.UseTLS,
    'Explicit insecure=true should override non-loopback default TLS');
end;

procedure TTestRelayProtocol.Test_NormalizeRelayID_StripsDisplayCheckDigits;
const
  RelayIDBody = 'AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQTCQKRMFYYDENBWHA5DYPQ';
  RelayIDDisplay = 'AAAQEAY-EAUDAOA-CAJBIFQ-YDIOB4A-IBCEQTC-QKRMFYA-YDENBWH-A5DYPQA';
begin
  Assert.AreEqual(RelayIDBody, TRelayProtocol.NormalizeRelayID(RelayIDDisplay),
    'Display-form relay id should normalize back to its 52-char body');
  Assert.AreEqual(RelayIDBody, TRelayProtocol.NormalizeRelayID(LowerCase(RelayIDDisplay)),
    'Normalization should be case-insensitive');
end;

procedure TTestRelayProtocol.Test_IsRelayCertificateSHA256Match_UsesNormalizedRelayID;
const
  RelayIDBody = 'AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQTCQKRMFYYDENBWHA5DYPQ';
  RelayIDDisplay = 'AAAQEAY-EAUDAOA-CAJBIFQ-YDIOB4A-IBCEQTC-QKRMFYA-YDENBWH-A5DYPQA';
var
  Digest: TBytes;
  I: Integer;
begin
  SetLength(Digest, 32);
  for I := 0 to High(Digest) do
    Digest[I] := Byte(I);

  Assert.AreEqual(RelayIDBody, TRelayProtocol.BuildRelayIDBodyFromSHA256(Digest),
    'Known SHA-256 vector should encode to the expected relay id body');
  Assert.IsTrue(TRelayProtocol.IsRelayCertificateSHA256Match(Digest, RelayIDBody),
    'Raw 52-char relay id should match the same certificate digest');
  Assert.IsTrue(TRelayProtocol.IsRelayCertificateSHA256Match(Digest, RelayIDDisplay),
    '56-char display relay id should match after normalization');

  Digest[31] := 99;
  Assert.IsFalse(TRelayProtocol.IsRelayCertificateSHA256Match(Digest, RelayIDDisplay),
    'Different certificate digest should fail relay id pinning');
end;

procedure TTestRelayProtocol.Test_SessionInvitation_SerializeDeserialize;
var
  Invitation: TRelaySessionInvitation;
  Parsed: TRelaySessionInvitation;
  Frame: TBytes;
  Header: TRelayMessageHeader;
  Payload: TBytes;
begin
  Invitation.FromID := 'CALLER-DEVICE';
  Invitation.SessionKey := 'session-key-123';
  Invitation.Address := '127.0.0.1';
  Invitation.Port := 23001;
  Invitation.ServerSocket := True;

  Frame := TRelayProtocol.BuildFrame(rmtSessionInvitation,
    TRelayProtocol.BuildSessionInvitation(Invitation));
  Assert.IsTrue(TRelayProtocol.TryParseFrame(Frame, Header, Payload),
    'Session invitation frame should parse');
  Assert.AreEqual(Ord(rmtSessionInvitation), Header.MessageType,
    'Frame type should be SessionInvitation');
  Assert.IsTrue(TRelayProtocol.TryParseSessionInvitation(Payload, Parsed),
    'Session invitation payload should parse');
  Assert.AreEqual(Invitation.FromID, Parsed.FromID, 'FromID should round-trip');
  Assert.AreEqual(Invitation.SessionKey, Parsed.SessionKey, 'Session key should round-trip');
  Assert.AreEqual(Invitation.Address, Parsed.Address, 'Address should round-trip');
  Assert.AreEqual(Invitation.Port, Parsed.Port, 'Port should round-trip');
  Assert.AreEqual(Invitation.ServerSocket, Parsed.ServerSocket, 'ServerSocket should round-trip');
end;

procedure TTestRelayProtocol.Test_RelaySessionConnection_CanExchangeData_ThroughMockRelay;
var
  Server: TRelayMockServer;
  ClientA: TRelaySessionConnection;
  ClientB: TRelaySessionConnection;
  PayloadA: string;
  PayloadB: string;
  Options: TRelayConnectionOptions;
begin
  Server := TRelayMockServer.Create;
  ClientA := TRelaySessionConnection.Create;
  ClientB := TRelaySessionConnection.Create;
  try
    Server.Start;

    FReceivedAFlag := False;
    FReceivedBFlag := False;
    SetLength(FReceivedA, 0);
    SetLength(FReceivedB, 0);

    ClientA.OnDataReceived := HandleDataA;
    ClientB.OnDataReceived := HandleDataB;
    Options := Default(TRelayConnectionOptions);
    Options.UseTLS := False;
    ClientA.ConnectionOptions := Options;
    ClientB.ConnectionOptions := Options;

    Assert.IsTrue(ClientA.Connect('127.0.0.1', Server.Port, 'session-alpha'),
      'First client should join relay session');
    Assert.IsTrue(ClientB.Connect('127.0.0.1', Server.Port, 'session-alpha'),
      'Second client should join relay session');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := ClientA.Connected and ClientB.Connected;
      end, 2000), 'Both relay session clients should report connected');

    PayloadA := 'relay-payload-a';
    PayloadB := 'relay-payload-b';

    Assert.IsTrue(ClientA.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'ClientA should send bytes through relay session');
    Assert.IsTrue(WaitForFlag(FReceivedBFlag, 2000),
      'ClientB should receive bytes relayed from ClientA');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedB),
      'ClientB should receive exact payload from ClientA');

    Assert.IsTrue(ClientB.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'ClientB should send bytes through relay session');
    Assert.IsTrue(WaitForFlag(FReceivedAFlag, 2000),
      'ClientA should receive bytes relayed from ClientB');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedA),
      'ClientA should receive exact payload from ClientB');
  finally
    ClientB.Free;
    ClientA.Free;
    Server.Free;
  end;
end;

procedure TTestRelayProtocol.Test_RelayControlConnection_CanNegotiateSession_ThroughMockRelay;
var
  Server: TRelayMockServer;
  Control: TRelayControlConnection;
  ListenerSession: TRelaySessionConnection;
  ViewerSession: TRelaySessionConnection;
  Invitation: TRelaySessionInvitation;
  ErrorMessage: string;
  PayloadA: string;
  PayloadB: string;
  Options: TRelayConnectionOptions;
begin
  Server := TRelayMockServer.Create;
  Control := TRelayControlConnection.Create;
  ListenerSession := TRelaySessionConnection.Create;
  ViewerSession := TRelaySessionConnection.Create;
  try
    Server.Start;

    FInvitationFlag := False;
    FReceivedAFlag := False;
    FReceivedBFlag := False;
    SetLength(FReceivedA, 0);
    SetLength(FReceivedB, 0);

    Control.OnInvitation := HandleInvitation;
    ListenerSession.OnDataReceived := HandleDataA;
    ViewerSession.OnDataReceived := HandleDataB;
    Options := Default(TRelayConnectionOptions);
    Options.UseTLS := False;
    Control.ConnectionOptions := Options;
    ListenerSession.ConnectionOptions := Options;
    ViewerSession.ConnectionOptions := Options;

    Assert.IsTrue(Control.JoinRelay('127.0.0.1', Server.Port, 'device-listener'),
      'Permanent relay control connection should join successfully');

    ErrorMessage := '';
    Assert.IsTrue(TRelayControlConnection.RequestSession('127.0.0.1', Server.Port,
      'device-listener', Options, Invitation, ErrorMessage),
      'Temporary relay connect request should return a session invitation: ' + ErrorMessage);

    Assert.IsTrue(WaitForFlag(FInvitationFlag, 2000),
      'Permanent relay client should receive the mirrored session invitation');
    Assert.AreEqual(Invitation.SessionKey, FInvitation.SessionKey,
      'Both invitations should point to the same session');

    Assert.IsTrue(ViewerSession.Connect('127.0.0.1', Server.Port, Invitation.SessionKey),
      'Viewer-side relay session should connect');
    Assert.IsTrue(ListenerSession.Connect('127.0.0.1', Server.Port, FInvitation.SessionKey),
      'Listener-side relay session should connect');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := ViewerSession.Connected and ListenerSession.Connected;
      end, 2000), 'Both relay session peers should report connected');

    PayloadA := 'viewer-over-relay';
    PayloadB := 'listener-over-relay';

    Assert.IsTrue(ViewerSession.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer session should send data');
    Assert.IsTrue(WaitForFlag(FReceivedAFlag, 2000),
      'Listener session should receive relayed viewer payload');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedA),
      'Listener should receive the exact viewer payload');

    Assert.IsTrue(ListenerSession.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Listener session should send data');
    Assert.IsTrue(WaitForFlag(FReceivedBFlag, 2000),
      'Viewer session should receive relayed listener payload');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedB),
      'Viewer should receive the exact listener payload');
  finally
    ViewerSession.Free;
    ListenerSession.Free;
    Control.Free;
    Server.Free;
  end;
end;

{ TTestRelayBridgeIntegration }

procedure TTestRelayBridgeIntegration.HandleBroadcasterData(Sender: TObject; Data: TBytes);
begin
  FReceivedBroadcaster := Copy(Data, 0, Length(Data));
  FReceivedBroadcasterFlag := True;
end;

procedure TTestRelayBridgeIntegration.HandleViewerData(Sender: TObject; Data: TBytes);
begin
  FReceivedViewer := Copy(Data, 0, Length(Data));
  FReceivedViewerFlag := True;
end;

procedure TTestRelayBridgeIntegration.HandleBridgeLog(Sender: TObject; const Msg: string);
begin
  if Assigned(FLogMessages) then
    FLogMessages.Add(Msg);
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_CanExchangeData_ThroughMockRelayAndConnectionsAPI;
var
  RelayServer: TRelayMockServer;
  ConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  RelayAddress: string;
  ListenPort: Word;
  PayloadA: string;
  PayloadB: string;
begin
  RelayServer := TRelayMockServer.Create;
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  try
    RelayServer.Start;
    ConnectionsServer.Start;

    RelayAddress := Format('relay://127.0.0.1:%d/?id=relay-screen-share&insecure=1', [RelayServer.Port]);
    ConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    BroadcasterAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Viewer.LocalDeviceID := 'device-viewer';
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Broadcaster bridge should start and prepare relay listeners');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := RelayServer.HasControlClient('device-listener');
      end, 2000), 'Broadcaster bridge should join the relay control channel');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer bridge should connect through relay control/session runtime');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected;
      end, 3000), 'Both bridges should report a connected relay session');

    PayloadA := 'viewer-to-broadcaster';
    PayloadB := 'broadcaster-to-viewer';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer bridge should send bytes over relay session');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 2000),
      'Broadcaster bridge should receive viewer bytes');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster bridge should receive exact viewer payload');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster bridge should send bytes over relay session');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 2000),
      'Viewer bridge should receive broadcaster bytes');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer bridge should receive exact broadcaster payload');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ConnectionsServer.Free;
    RelayServer.Free;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_CanDiscoverRelayListener_FromDeviceAddressesConfigFallback;
var
  RelayServer: TRelayMockServer;
  BroadcasterConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  RelayAddress: string;
  ListenPort: Word;
  ConfigDir: string;
  PayloadA: string;
  PayloadB: string;
begin
  RelayServer := TRelayMockServer.Create;
  BroadcasterConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  ConfigDir := '';
  try
    RelayServer.Start;
    BroadcasterConnectionsServer.Start;
    ViewerConnectionsServer.Start;

    RelayAddress := Format('relay://127.0.0.1:%d/?insecure=1', [RelayServer.Port]);
    ConfigDir := CreateTempTestDir('DeepSync-relay-config');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-viewer', 'Viewer', RelayAddress);
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    BroadcasterAPI := TSyncthingAPI.Create(BroadcasterConnectionsServer.BaseURL, 'test-key');
    BroadcasterAPI.ConfigPath := ConfigDir;
    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Viewer.LocalDeviceID := 'device-viewer';
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Broadcaster bridge should discover relay from device addresses/config fallback');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := RelayServer.HasControlClient('device-listener');
      end, 2000), 'Broadcaster bridge should join relay discovered from config fallback');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer bridge should still connect through relay runtime');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected;
      end, 3000), 'Both bridges should report a connected relay session');

    PayloadA := 'viewer-to-config-discovered-relay';
    PayloadB := 'config-discovered-relay-to-viewer';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer bridge should send bytes over config-discovered relay session');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 2000),
      'Broadcaster bridge should receive viewer bytes over config-discovered relay session');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster bridge should receive the exact viewer payload over config-discovered relay session');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster bridge should send bytes back over config-discovered relay session');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 2000),
      'Viewer bridge should receive broadcaster bytes over config-discovered relay session');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer bridge should receive the exact broadcaster payload over config-discovered relay session');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ViewerConnectionsServer.Free;
    BroadcasterConnectionsServer.Free;
    RelayServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_ViewerCanDiscoverRelay_FromDeviceAddressesConfigFallback;
var
  RelayServer: TRelayMockServer;
  BroadcasterConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  RelayAddress: string;
  ListenPort: Word;
  ConfigDir: string;
  PayloadA: string;
  PayloadB: string;
begin
  RelayServer := TRelayMockServer.Create;
  BroadcasterConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  ConfigDir := '';
  try
    RelayServer.Start;
    BroadcasterConnectionsServer.Start;
    ViewerConnectionsServer.Start;

    RelayAddress := Format('relay://127.0.0.1:%d/?insecure=1', [RelayServer.Port]);
    BroadcasterConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);
    ConfigDir := CreateTempTestDir('DeepSync-viewer-relay-config');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-listener', 'Listener', RelayAddress);

    BroadcasterAPI := TSyncthingAPI.Create(BroadcasterConnectionsServer.BaseURL, 'test-key');
    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    ViewerAPI.ConfigPath := ConfigDir;

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Viewer.LocalDeviceID := 'device-viewer';
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Broadcaster bridge should start with relay listener discovered from active connection');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := RelayServer.HasControlClient('device-listener');
      end, 2000), 'Broadcaster bridge should join the relay control channel');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer bridge should discover relay address from device addresses/config fallback');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected;
      end, 3000), 'Both bridges should report a connected relay session');

    PayloadA := 'viewer-config-fallback-to-broadcaster';
    PayloadB := 'broadcaster-to-viewer-config-fallback';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer bridge should send bytes over config-fallback relay session');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 2000),
      'Broadcaster bridge should receive viewer bytes over config-fallback relay session');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster bridge should receive exact viewer payload over config-fallback relay session');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster bridge should send bytes back over config-fallback relay session');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 2000),
      'Viewer bridge should receive broadcaster bytes over config-fallback relay session');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer bridge should receive exact broadcaster payload over config-fallback relay session');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ViewerConnectionsServer.Free;
    BroadcasterConnectionsServer.Free;
    RelayServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_CanFallbackInvitationEndpoint_FromControlConnection;
var
  RelayServer: TRelayMockServer;
  ConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  RelayAddress: string;
  ListenPort: Word;
  PayloadA: string;
  PayloadB: string;
begin
  RelayServer := TRelayMockServer.Create;
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  try
    RelayServer.Start;
    RelayServer.SetInvitationEndpoint('', 0);
    ConnectionsServer.Start;

    RelayAddress := Format('relay://127.0.0.1:%d/?id=relay-screen-share&insecure=1', [RelayServer.Port]);
    ConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    BroadcasterAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Viewer.LocalDeviceID := 'device-viewer';
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Broadcaster bridge should start with relay listeners even when invitations omit endpoint');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := RelayServer.HasControlClient('device-listener');
      end, 2000), 'Broadcaster bridge should join the relay control channel');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer bridge should connect when SessionInvitation endpoint falls back to control connection');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected;
      end, 3000), 'Both bridges should report a connected relay session');

    PayloadA := 'viewer-to-fallback-endpoint';
    PayloadB := 'fallback-endpoint-to-viewer';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer bridge should send bytes over fallback relay session');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 2000),
      'Broadcaster bridge should receive viewer bytes over fallback relay session');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster bridge should receive exact viewer payload over fallback relay session');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster bridge should send bytes back over fallback relay session');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 2000),
      'Viewer bridge should receive broadcaster bytes over fallback relay session');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer bridge should receive exact broadcaster payload over fallback relay session');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ConnectionsServer.Free;
    RelayServer.Free;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_CanResolveRelayCerts_WhenConfigPathPointsToConfigXml;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  ConfigDir: string;
  ConfigFile: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  ConfigDir := '';
  ConfigFile := '';
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-listener',
      'relay://127.0.0.1:1/?tls=1&id=relay-prod', True, False);

    ConfigDir := CreateTempTestDir('DeepSync-relay-config-file');
    ConfigFile := TPath.Combine(ConfigDir, 'config.xml');
    TFile.WriteAllText(ConfigFile, '<configuration />', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'cert.pem'), 'dummy-cert', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'key.pem'), 'dummy-key', TEncoding.UTF8);

    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI.ConfigPath := ConfigFile;
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';

    Assert.IsFalse(Viewer.ConnectToDevice('device-listener', AcquireFreeTcpPort),
      'TLS relay with config.xml path should still fail without a real relay server');
    Assert.IsTrue(Trim(Viewer.LastConnectError) <> '',
      'Viewer should expose a concrete TLS relay error');
    Assert.IsFalse(Pos('cert.pem/key.pem', Viewer.LastConnectError) > 0,
      'ConfigPath that points to config.xml should still resolve cert.pem/key.pem from the same directory');
  finally
    Viewer.Free;
    ViewerAPI.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_RejectsTLSRelayWithoutRelayID;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  ConfigDir: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  ConfigDir := '';
  FLogMessages := TStringList.Create;
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-listener',
      'relay://relay.example.com:443/', True, False);

    ConfigDir := CreateTempTestDir('DeepSync-relay-missing-id');
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'cert.pem'), 'dummy-cert', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'key.pem'), 'dummy-key', TEncoding.UTF8);

    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI.ConfigPath := ConfigDir;
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.OnLog := HandleBridgeLog;

    Assert.IsFalse(Viewer.ConnectToDevice('device-listener', AcquireFreeTcpPort),
      'TLS relay without ?id= should fail before trying to negotiate the session');
    Assert.IsTrue(Trim(Viewer.LastConnectError) <> '',
      'Viewer should expose a non-empty relay failure reason');
    Assert.IsTrue(Pos('?id=', FLogMessages.Text) > 0,
      'Bridge log should expose a concrete missing-relay-id error');
    Assert.IsFalse(Pos('cert.pem/key.pem', Viewer.LastConnectError) > 0,
      'Missing relay id should be reported before any cert lookup failure');
  finally
    Viewer.Free;
    ViewerAPI.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_ViewerPrefersRelayID_FromConfigFallback_WhenConnectionAddressIncomplete;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  ConfigDir: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  ConfigDir := '';
  FLogMessages := TStringList.Create;
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-listener',
      'relay://127.0.0.1:1/?tls=1', True, False);

    ConfigDir := CreateTempTestDir('DeepSync-relay-viewer-merge');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-listener', 'Listener',
      'relay://127.0.0.1:1/?tls=1&id=relay-prod');
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'cert.pem'), 'dummy-cert', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'key.pem'), 'dummy-key', TEncoding.UTF8);

    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI.ConfigPath := ConfigDir;
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.OnLog := HandleBridgeLog;

    Assert.IsFalse(Viewer.ConnectToDevice('device-listener', AcquireFreeTcpPort),
      'Merged relay address should still fail here because there is no real TLS relay server');
    Assert.IsTrue(Trim(Viewer.LastConnectError) <> '',
      'Viewer should expose a concrete relay failure reason');
    Assert.IsFalse(Pos('missing ?id= relay device id', LowerCase(Viewer.LastConnectError)) > 0,
      'Viewer should prefer the richer config relay URL instead of failing on the incomplete connection address');
    Assert.IsFalse(Pos('cert.pem/key.pem', Viewer.LastConnectError) > 0,
      'Merged relay-id fallback should still resolve cert.pem/key.pem before connect');
  finally
    Viewer.Free;
    ViewerAPI.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_ListenerPrefersRelayID_FromConfigFallback_WhenConnectionAddressIncomplete;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  ConfigDir: string;
  ListenPort: Word;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  Broadcaster := nil;
  ConfigDir := '';
  FLogMessages := TStringList.Create;
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-viewer',
      'relay://127.0.0.1:1/?tls=1', True, False);

    ConfigDir := CreateTempTestDir('DeepSync-relay-listener-merge');
    WriteSyncthingConfigWithRelayAddress(ConfigDir, 'device-viewer', 'Viewer',
      'relay://127.0.0.1:1/?tls=1&id=relay-prod');
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'cert.pem'), 'dummy-cert', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(ConfigDir, 'key.pem'), 'dummy-key', TEncoding.UTF8);

    BroadcasterAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    BroadcasterAPI.ConfigPath := ConfigDir;
    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Broadcaster.LocalDeviceID := 'device-listener';
    Broadcaster.OnLog := HandleBridgeLog;

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Direct listener should still start while relay candidate selection runs in the background');
    Assert.IsFalse(Pos('relay listener skipped: syncthing relay tls endpoint is missing ?id= relay device id',
      LowerCase(FLogMessages.Text)) > 0,
      'Listener should merge the richer config relay URL instead of skipping the relay outright');
    Assert.IsTrue(Pos('relay control connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Listener should proceed past relay-id validation and attempt the relay control connect');
  finally
    Broadcaster.Free;
    BroadcasterAPI.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_ReportsConcreteRelayTLSError;
var
  ConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  ConfigDir: string;
begin
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  ConfigDir := '';
  try
    ConnectionsServer.Start;
    ConnectionsServer.SetConnection('device-listener',
      'relay://relay.example.com:443/?id=relay-prod', True, False);

    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ConfigDir := CreateTempTestDir('DeepSync-relay-no-cert');
    ViewerAPI.ConfigPath := ConfigDir;
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';

    Assert.IsFalse(Viewer.ConnectToDevice('device-listener', AcquireFreeTcpPort),
      'TLS relay without cert.pem/key.pem should fail before trying to connect');
    Assert.IsTrue(Trim(Viewer.LastConnectError) <> '',
      'Viewer should expose a concrete TLS relay error');
  finally
    Viewer.Free;
    ViewerAPI.Free;
    ConnectionsServer.Free;
    if (ConfigDir <> '') and TDirectory.Exists(ConfigDir) then
    begin
      try
        TDirectory.Delete(ConfigDir, True);
      except
      end;
    end;
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails;
var
  SignalingServer: TMockSignalingServer;
  BroadcasterConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  RelayAddress: string;
  ListenPort: Word;
  PayloadA: string;
  PayloadB: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  BroadcasterConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  FLogMessages := TStringList.Create;
  try
    SignalingServer.Start;
    BroadcasterConnectionsServer.Start;
    ViewerConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    BroadcasterAPI := TSyncthingAPI.Create(BroadcasterConnectionsServer.BaseURL, 'test-key');
    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Broadcaster.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;
    Broadcaster.OnLog := HandleBridgeLog;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ListenPort),
      'Broadcaster should start because signaling can still serve as the fallback transport');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should fall back to WebRTC/P2P when relay connect fails. Logs: ' + FLogMessages.Text);
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected and
          (Broadcaster.ActiveTransport = sstP2P) and
          (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Relay failure should still lead to an active P2P transport on both bridges');

    PayloadA := 'viewer-to-broadcaster-via-p2p-fallback';
    PayloadB := 'broadcaster-to-viewer-via-p2p-fallback';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer should send bytes after switching from relay failure to P2P');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 3000),
      'Broadcaster should receive viewer bytes over P2P fallback');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster should receive the exact viewer payload over P2P fallback');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster should send bytes back over P2P fallback');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive broadcaster bytes over P2P fallback');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact broadcaster payload over P2P fallback');

    Assert.IsTrue(Pos('relay control/session connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding relay failure before the P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Bridge log should confirm that the fallback transport eventually became P2P');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ViewerConnectionsServer.Free;
    BroadcasterConnectionsServer.Free;
    SignalingServer.Free;
    FreeAndNil(FLogMessages);
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenDirectTCPConnectFails;
var
  SignalingServer: TMockSignalingServer;
  ConnectionsServer: TMockSyncthingConnectionsServer;
  BroadcasterAPI: TSyncthingAPI;
  ViewerAPI: TSyncthingAPI;
  Broadcaster: TSyncthingScreenShareBridge;
  Viewer: TSyncthingScreenShareBridge;
  DirectAddress: string;
  ActualListenPort: Word;
  FailedDirectPort: Word;
  PayloadA: string;
  PayloadB: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ConnectionsServer := TMockSyncthingConnectionsServer.Create;
  BroadcasterAPI := nil;
  ViewerAPI := nil;
  Broadcaster := nil;
  Viewer := nil;
  FLogMessages := TStringList.Create;
  try
    SignalingServer.Start;
    ConnectionsServer.Start;

    DirectAddress := 'tcp://127.0.0.1:22000';
    ConnectionsServer.SetConnection('device-listener', DirectAddress, True, False);

    BroadcasterAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');
    ViewerAPI := TSyncthingAPI.Create(ConnectionsServer.BaseURL, 'test-key');

    Broadcaster := TSyncthingScreenShareBridge.Create(BroadcasterAPI);
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);

    Broadcaster.LocalDeviceID := 'device-listener';
    Broadcaster.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Broadcaster.OnDataReceived := HandleBroadcasterData;
    Viewer.OnDataReceived := HandleViewerData;
    Broadcaster.OnLog := HandleBridgeLog;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedBroadcasterFlag := False;
    FReceivedViewerFlag := False;
    SetLength(FReceivedBroadcaster, 0);
    SetLength(FReceivedViewer, 0);

    ActualListenPort := AcquireFreeTcpPort;
    Assert.IsTrue(Broadcaster.StartServer(ActualListenPort),
      'Broadcaster should start with both direct listener and signaling fallback available');
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster should register its signaling presence before viewer fallback starts');

    FailedDirectPort := AcquireFreeTcpPort;
    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', FailedDirectPort),
      'Viewer should fall back to WebRTC/P2P when direct TCP connect fails. Logs: ' + FLogMessages.Text);
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Broadcaster.Connected and Viewer.Connected and
          (Broadcaster.ActiveTransport = sstP2P) and
          (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Direct TCP failure should still lead to an active P2P transport on both bridges');

    PayloadA := 'viewer-to-broadcaster-via-direct-fallback-p2p';
    PayloadB := 'broadcaster-to-viewer-via-direct-fallback-p2p';

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(PayloadA)),
      'Viewer should send bytes after switching from direct TCP failure to P2P');
    Assert.IsTrue(WaitForFlag(FReceivedBroadcasterFlag, 3000),
      'Broadcaster should receive viewer bytes over P2P fallback');
    Assert.AreEqual(PayloadA, TEncoding.UTF8.GetString(FReceivedBroadcaster),
      'Broadcaster should receive the exact viewer payload over P2P fallback');

    Assert.IsTrue(Broadcaster.Send(TEncoding.UTF8.GetBytes(PayloadB)),
      'Broadcaster should send bytes back over P2P fallback');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive broadcaster bytes over P2P fallback');
    Assert.AreEqual(PayloadB, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact broadcaster payload over P2P fallback');

    Assert.IsTrue(Pos('direct tcp connect failed, trying webrtc/p2p fallback', LowerCase(FLogMessages.Text)) > 0,
      'Bridge log should expose the direct TCP failure before the P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Bridge log should confirm that the fallback transport eventually became P2P');
  finally
    Viewer.Free;
    Broadcaster.Free;
    ViewerAPI.Free;
    BroadcasterAPI.Free;
    ConnectionsServer.Free;
    SignalingServer.Free;
    FreeAndNil(FLogMessages);
  end;
end;

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-cross-process';
    AckPayload := 'helper-to-viewer-relay-fallback-cross-process';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should fall back to WebRTC/P2P when relay connect fails.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after relay failure.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after switching from relay failure to P2P');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload over cross-process P2P fallback');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('relay control/session connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding relay failure before the P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenDirectTCPConnectFails_CrossProcess;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  HelperLogPath: string;
  ActualListenPort: Word;
  FailedDirectPort: Word;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    ViewerConnectionsServer.SetConnection('device-listener', 'tcp://127.0.0.1:22000', True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-direct-fallback-cross-process';
    AckPayload := 'helper-to-viewer-direct-fallback-cross-process';
    ActualListenPort := AcquireFreeTcpPort;
    FailedDirectPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ActualListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', FailedDirectPort),
      'Viewer should fall back to WebRTC/P2P when direct TCP connect fails.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after direct TCP failure.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after switching from direct TCP failure to P2P');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload over cross-process P2P fallback');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('direct tcp connect failed, trying webrtc/p2p fallback', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding direct TCP failure before the P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithLoopbackCandidatesStripped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    if not CurrentMachineHasNonLoopbackHostCandidate then
      Assert.Pass('Current machine does not expose a non-loopback host candidate; strict candidate filtering regression skipped');

    SignalingServer.CandidateRewriteMode := scrmDropLoopback;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-real-host-candidate';
    AckPayload := 'helper-to-viewer-relay-fallback-real-host-candidate';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should fall back to WebRTC/P2P when relay connect fails with loopback candidates stripped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after relay failure with loopback candidates stripped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after switching from relay failure to P2P');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback with loopback candidates stripped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload over cross-process P2P fallback');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('relay control/session connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding relay failure before the P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedSignaling;
{$IFDEF MSWINDOWS}
const
  SIGNALING_DELAY_MS = 500;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DeliveryDelayMs := SIGNALING_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-delayed-signaling';
    AckPayload := 'helper-to-viewer-relay-fallback-delayed-signaling';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should fall back to WebRTC/P2P when relay connect fails even with %dms signaling delay.',
        [SIGNALING_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after relay failure under delayed signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after switching from relay failure to P2P under delayed signaling');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback with delayed signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload over cross-process P2P fallback');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange under delayed signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully under delayed signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('relay control/session connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding relay failure before the delayed P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the delayed fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedAnswerSignaling;
{$IFDEF MSWINDOWS}
const
  ANSWER_DELAY_MS = 1000;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.AnswerDeliveryDelayMs := ANSWER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-delayed-answer';
    AckPayload := 'helper-to-viewer-relay-fallback-delayed-answer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should fall back to WebRTC/P2P when relay connect fails even with delayed answer signaling (%dms).',
        [ANSWER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after relay failure under delayed answer signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after switching from relay failure to P2P under delayed answer signaling');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback with delayed answer signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload over cross-process P2P fallback');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange under delayed answer signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully under delayed answer signaling.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('relay control/session connect failed:', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the preceding relay failure before the delayed-answer P2P fallback succeeds');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the delayed-answer fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstAnswerDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropFirstAnswer := True;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-answer';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-answer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first answer signal is dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after the first answer signal is dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after recovering from the dropped first answer signal');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after dropped first answer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after dropped first answer recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with dropped first answer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after dropped first answer recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstOfferDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropFirstOffer := True;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-offer';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-offer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first offer signal is dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 5000), 'Viewer should reach P2P transport after the first offer signal is dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after recovering from the dropped first offer signal');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after dropped first offer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after dropped first offer recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with dropped first offer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after dropped first offer recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the offer retry that recovered from the dropped first offer');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwoOffersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 2;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-two-offers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-two-offers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first two offer signals are dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport after the first two offer signals are dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after recovering from the dropped first two offer signals');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after dropped first two offers.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after dropped first two offers recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with dropped first two offers.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after dropped first two offers recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (2)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the second offer retry that recovered from the dropped first two offers');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwoAnswersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropAnswerCount := 2;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-two-answers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-two-answers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first two answer signals are dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport after the first two answer signals are dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should send payload after recovering from the dropped first two answer signals');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after dropped first two answers.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after dropped first two answers recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with dropped first two answers.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after dropped first two answers recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (2)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose the second offer retry that recovered from the dropped first two answers');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithOutOfOrderDelayedFirstAnswer;
{$IFDEF MSWINDOWS}
const
  FIRST_ANSWER_DELAY_MS = 1800;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.FirstAnswerDeliveryDelayMs := FIRST_ANSWER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-out-of-order-delayed-first-answer';
    AckPayload := 'helper-to-viewer-relay-fallback-out-of-order-delayed-first-answer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should still reach WebRTC/P2P when the first answer is delayed by %dms and arrives out of order.',
        [FIRST_ANSWER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport before the delayed first answer arrives.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose offer retry before the delayed first answer arrives out of order');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, FIRST_ANSWER_DELAY_MS + 1500), 'Viewer should remain on P2P even after the delayed first answer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after the delayed first answer arrives out of order');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after out-of-order delayed first answer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after out-of-order delayed first answer recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with out-of-order delayed first answer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after out-of-order delayed first answer recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithOutOfOrderDelayedFirstOffer;
{$IFDEF MSWINDOWS}
const
  FIRST_OFFER_DELAY_MS = 1800;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.FirstOfferDeliveryDelayMs := FIRST_OFFER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-out-of-order-delayed-first-offer';
    AckPayload := 'helper-to-viewer-relay-fallback-out-of-order-delayed-first-offer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should still reach WebRTC/P2P when the first offer is delayed by %dms and arrives out of order.',
        [FIRST_OFFER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport before the delayed first offer arrives.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose offer retry before the delayed first offer arrives out of order');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, FIRST_OFFER_DELAY_MS + 1500), 'Viewer should remain on P2P even after the delayed first offer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after the delayed first offer arrives out of order');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after out-of-order delayed first offer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after out-of-order delayed first offer recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with out-of-order delayed first offer.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after out-of-order delayed first offer recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndOutOfOrderDelayedFirstAnswer;
{$IFDEF MSWINDOWS}
const
  FIRST_ANSWER_DELAY_MS = 1800;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 1;
    SignalingServer.FirstAnswerDeliveryDelayMs := FIRST_ANSWER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-offer-out-of-order-delayed-first-answer';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-offer-out-of-order-delayed-first-answer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should still reach WebRTC/P2P when the first offer is dropped and the first answer is delayed by %dms before arriving out of order.',
        [FIRST_ANSWER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport before the delayed first answer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose offer retry under the combined offer-loss and delayed-answer out-of-order scenario');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, FIRST_ANSWER_DELAY_MS + 1500), 'Viewer should remain on P2P after the delayed first answer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after the delayed first answer arrives out of order');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after combined offer-loss and delayed-answer reordering.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after combined offer-loss and delayed-answer reordering recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with combined offer-loss and delayed-answer reordering.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after combined offer-loss and delayed-answer reordering recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndOutOfOrderDelayedRetriedOffer;
{$IFDEF MSWINDOWS}
const
  FIRST_RETRIED_OFFER_DELAY_MS = 1800;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 1;
    SignalingServer.FirstOfferDeliveryDelayMs := FIRST_RETRIED_OFFER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-offer-out-of-order-delayed-retried-offer';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-offer-out-of-order-delayed-retried-offer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should still reach WebRTC/P2P when the first offer is dropped and the first retried offer is delayed by %dms before arriving out of order.',
        [FIRST_RETRIED_OFFER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport before the delayed retried offer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose offer retry under the combined offer-loss and delayed-retried-offer out-of-order scenario');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, FIRST_RETRIED_OFFER_DELAY_MS + 1500), 'Viewer should remain on P2P after the delayed retried offer arrives out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after the delayed retried offer arrives out of order');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after combined offer-loss and delayed-retried-offer reordering.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after combined offer-loss and delayed-retried-offer reordering recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with combined offer-loss and delayed-retried-offer reordering.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after combined offer-loss and delayed-retried-offer reordering recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndDelayedRetriedOffer_AndDelayedFirstAnswer;
{$IFDEF MSWINDOWS}
const
  FIRST_RETRIED_OFFER_DELAY_MS = 1200;
  FIRST_ANSWER_DELAY_MS = 2500;
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 1;
    SignalingServer.FirstOfferDeliveryDelayMs := FIRST_RETRIED_OFFER_DELAY_MS;
    SignalingServer.FirstAnswerDeliveryDelayMs := FIRST_ANSWER_DELAY_MS;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-offer-delayed-retried-offer-delayed-first-answer';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-offer-delayed-retried-offer-delayed-first-answer';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      Format('Viewer should still reach WebRTC/P2P when the first offer is dropped, the first retried offer is delayed by %dms, and the first answer is delayed by %dms before both late messages arrive out of order.',
        [FIRST_RETRIED_OFFER_DELAY_MS, FIRST_ANSWER_DELAY_MS]) + BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 6000), 'Viewer should reach P2P transport under the combined offer-loss, delayed-retried-offer, and delayed-answer scenario.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (2)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose at least a second offer retry under the combined offer-loss and dual delayed-message scenario');

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, FIRST_ANSWER_DELAY_MS + 1500), 'Viewer should remain on P2P after the delayed retried offer and delayed first answer arrive out of order.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after the delayed retried offer and delayed first answer arrive out of order');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after combined offer-loss and dual delayed-message recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after combined offer-loss and dual delayed-message recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with combined offer-loss and dual delayed-message recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after combined offer-loss and dual delayed-message recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstFourOffersAndFirstFourAnswersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 4;
    SignalingServer.DropAnswerCount := 4;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-four-offers-and-four-answers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-four-offers-and-four-answers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first four offers and first four answers are both dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 9000), 'Viewer should reach P2P transport after repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after recovering from repeated offer and answer loss');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after repeated offer and answer loss recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after repeated offer and answer loss recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (8)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose at least the eighth offer retry under repeated offer and answer loss');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstEightOffersAndFirstEightAnswersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 8;
    SignalingServer.DropAnswerCount := 8;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-eight-offers-and-eight-answers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-eight-offers-and-eight-answers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first eight offers and first eight answers are both dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 13000), 'Viewer should reach P2P transport after heavier repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after recovering from heavier repeated offer and answer loss');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after heavier repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after heavier repeated offer and answer loss recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with heavier repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after heavier repeated offer and answer loss recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (16)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose at least the sixteenth offer retry under heavier repeated offer and answer loss');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwelveOffersAndFirstTwelveAnswersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 12;
    SignalingServer.DropAnswerCount := 12;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-twelve-offers-and-twelve-answers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-twelve-offers-and-twelve-answers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first twelve offers and first twelve answers are both dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 17000), 'Viewer should reach P2P transport after heavier repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after recovering from twelve-step repeated offer and answer loss');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after twelve-step repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after twelve-step repeated offer and answer loss recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with twelve-step repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after twelve-step repeated offer and answer loss recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (24)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose at least the twenty-fourth offer retry under twelve-step repeated offer and answer loss');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

procedure TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped;
{$IFDEF MSWINDOWS}
var
  SignalingServer: TMockSignalingServer;
  ViewerConnectionsServer: TMockSyncthingConnectionsServer;
  HelperConnectionsServer: TMockSyncthingConnectionsServer;
  ViewerAPI: TSyncthingAPI;
  Viewer: TSyncthingScreenShareBridge;
  HelperProcess: TTestChildProcess;
  RelayAddress: string;
  ListenPort: Word;
  HelperLogPath: string;
  HelperExitCode: Cardinal;
  Payload: string;
  AckPayload: string;
begin
  SignalingServer := TMockSignalingServer.Create;
  ViewerConnectionsServer := TMockSyncthingConnectionsServer.Create;
  HelperConnectionsServer := TMockSyncthingConnectionsServer.Create;
  ViewerAPI := nil;
  Viewer := nil;
  HelperProcess.ProcessHandle := 0;
  HelperProcess.ThreadHandle := 0;
  HelperProcess.ProcessID := 0;
  HelperProcess.LogPath := '';
  FLogMessages := TStringList.Create;
  HelperLogPath := CreateTempLogFilePath('DeepSync_ScreenShare_Helper');
  try
    SignalingServer.DropOfferCount := 16;
    SignalingServer.DropAnswerCount := 16;
    SignalingServer.Start;
    ViewerConnectionsServer.Start;
    HelperConnectionsServer.Start;

    RelayAddress := 'relay://127.0.0.1:1/?id=relay-screen-share&insecure=1';
    ViewerConnectionsServer.SetConnection('device-listener', RelayAddress, True, False);

    ViewerAPI := TSyncthingAPI.Create(ViewerConnectionsServer.BaseURL, 'test-key');
    Viewer := TSyncthingScreenShareBridge.Create(ViewerAPI);
    Viewer.LocalDeviceID := 'device-viewer';
    Viewer.SignalingServerURL := SignalingServer.BaseURL;
    Viewer.OnDataReceived := HandleViewerData;
    Viewer.OnLog := HandleBridgeLog;

    FReceivedViewerFlag := False;
    SetLength(FReceivedViewer, 0);

    Payload := 'viewer-to-helper-relay-fallback-drop-first-sixteen-offers-and-sixteen-answers';
    AckPayload := 'helper-to-viewer-relay-fallback-drop-first-sixteen-offers-and-sixteen-answers';
    ListenPort := AcquireFreeTcpPort;

    HelperProcess := StartChildProcess([
      SCREEN_SHARE_BRIDGE_HELPER_MODE,
      HelperConnectionsServer.BaseURL,
      SignalingServer.BaseURL,
      'device-listener',
      IntToStr(ListenPort),
      Payload,
      AckPayload,
      HelperLogPath
    ], HelperLogPath);

    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := SignalingServer.IsRegistered('device-listener');
      end, 3000), 'Broadcaster helper should register its signaling presence before viewer fallback starts');

    Assert.IsTrue(Viewer.ConnectToDevice('device-listener', ListenPort),
      'Viewer should still reach WebRTC/P2P when the first sixteen offers and first sixteen answers are both dropped.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.IsTrue(WaitForCondition(
      function: Boolean
      begin
        Result := Viewer.Connected and (Viewer.ActiveTransport = sstP2P);
      end, 19500), 'Viewer should reach P2P transport after sixteen-step repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Viewer.Send(TEncoding.UTF8.GetBytes(Payload)),
      'Viewer should still send payload after recovering from sixteen-step repeated offer and answer loss');
    Assert.IsTrue(WaitForFlag(FReceivedViewerFlag, 3000),
      'Viewer should receive helper ack over cross-process P2P fallback after sixteen-step repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(AckPayload, TEncoding.UTF8.GetString(FReceivedViewer),
      'Viewer should receive the exact helper ack payload after sixteen-step repeated offer and answer loss recovery');

    Assert.IsTrue(WaitForChildProcess(HelperProcess, 12000, HelperExitCode),
      'Broadcaster helper should exit after successful payload exchange with sixteen-step repeated offer and answer loss.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));
    Assert.AreEqual(Cardinal(0), HelperExitCode,
      'Broadcaster helper should exit successfully after sixteen-step repeated offer and answer loss recovery.' +
      BuildCrossProcessFailureContext(FLogMessages.Text, HelperLogPath, HelperProcess));

    Assert.IsTrue(Pos('webrtc signaling offer retry (32)', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should expose at least the thirty-second offer retry under sixteen-step repeated offer and answer loss');
    Assert.IsTrue(Pos('webrtc/p2p connection established', LowerCase(FLogMessages.Text)) > 0,
      'Viewer log should confirm that the fallback transport eventually became P2P');
  finally
    CloseChildProcess(HelperProcess, True);
    Viewer.Free;
    ViewerAPI.Free;
    HelperConnectionsServer.Free;
    ViewerConnectionsServer.Free;
    SignalingServer.Free;
    if TFile.Exists(HelperLogPath) then
    begin
      try
        TFile.Delete(HelperLogPath);
      except
      end;
    end;
    FreeAndNil(FLogMessages);
  end;
end;
{$ELSE}
begin
  Assert.Pass('Cross-process bridge fallback regression is only executed on Windows test runs');
end;
{$ENDIF}

{ TTestSyncScreenShare }

procedure TTestSyncScreenShare.Setup;
begin
  FLogMessages := TStringList.Create;
  FStateChanges := TList.Create;
  FFrameCount := 0;
end;

procedure TTestSyncScreenShare.TearDown;
begin
  FreeAndNil(FStateChanges);
  FreeAndNil(FLogMessages);
end;

procedure TTestSyncScreenShare.HandleLog(Sender: TObject; const Msg: string);
begin
  FLogMessages.Add(Msg);
end;

procedure TTestSyncScreenShare.HandleState(Sender: TObject; Connected: Boolean);
begin
  FStateChanges.Add(Pointer(NativeInt(Ord(Connected))));
end;

procedure TTestSyncScreenShare.HandleFrame(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
begin
  Inc(FFrameCount);
end;

procedure TTestSyncScreenShare.Test_CreateBroadcaster;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    Assert.AreEqual(ssmBroadcaster, Share.Mode, 'Mode should be Broadcaster');
    Assert.IsFalse(Share.Running, 'Should not be running initially');
    Assert.IsFalse(Share.Connected, 'Should not be connected initially');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_CreateViewer;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmViewer);
  try
    Assert.AreEqual(ssmViewer, Share.Mode, 'Mode should be Viewer');
    Assert.IsFalse(Share.Running, 'Should not be running initially');
    Assert.IsFalse(Share.Connected, 'Should not be connected initially');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_BroadcasterProperties;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    // 测试默认值
    Assert.AreEqual(15, Share.FrameRate, 'Default FrameRate should be 15');
    Assert.AreEqual(60, Share.JPEGQuality, 'Default JPEGQuality should be 60');
    Assert.IsFalse(Share.AudioEnabled, 'AudioEnabled should be false by default');
    
    // 测试设置
    Share.FrameRate := 30;
    Share.JPEGQuality := 80;
    Share.AudioEnabled := True;
    
    Assert.AreEqual(30, Share.FrameRate, 'FrameRate should be 30');
    Assert.AreEqual(80, Share.JPEGQuality, 'JPEGQuality should be 80');
    Assert.IsTrue(Share.AudioEnabled, 'AudioEnabled should be true');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_ViewerProperties;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmViewer);
  try
    Share.OnLog := HandleLog;
    Share.OnState := HandleState;
    Share.OnFrame := HandleFrame;
    
    // 验证事件可以设置
    Assert.Pass('Events can be assigned');
  finally
    Share.Free;
  end;
end;

{ TTestViewerPermissions }

procedure TTestViewerPermissions.Test_DefaultPermissions;
begin
  // DEFAULT_VIEWER_PERMISSIONS should include View, CursorVisible, Audio
  Assert.IsTrue(vpView in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpView');
  Assert.IsTrue(vpCursorVisible in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpCursorVisible');
  Assert.IsTrue(vpAudio in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpAudio');
  Assert.IsFalse(vpRemoteControl in DEFAULT_VIEWER_PERMISSIONS, 'Default should NOT include vpRemoteControl');
end;

procedure TTestViewerPermissions.Test_ClientCreate_HasDefaultPermissions;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.AreEqual(DEFAULT_VIEWER_PERMISSIONS, Client.Permissions, 'New client should have default permissions');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientHasPermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsTrue(Client.HasPermission(vpView), 'Client should have vpView');
    Assert.IsTrue(Client.HasPermission(vpCursorVisible), 'Client should have vpCursorVisible');
    Assert.IsTrue(Client.HasPermission(vpAudio), 'Client should have vpAudio');
    Assert.IsFalse(Client.HasPermission(vpRemoteControl), 'Client should NOT have vpRemoteControl');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientGrantPermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsFalse(Client.HasPermission(vpRemoteControl), 'Initially should NOT have vpRemoteControl');
    
    Client.GrantPermission(vpRemoteControl);
    
    Assert.IsTrue(Client.HasPermission(vpRemoteControl), 'After grant should have vpRemoteControl');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientRevokePermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsTrue(Client.HasPermission(vpAudio), 'Initially should have vpAudio');
    
    Client.RevokePermission(vpAudio);
    
    Assert.IsFalse(Client.HasPermission(vpAudio), 'After revoke should NOT have vpAudio');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_PermissionConstants;
begin
  // Test FULL_VIEWER_PERMISSIONS
  Assert.IsTrue(vpView in FULL_VIEWER_PERMISSIONS, 'Full should include vpView');
  Assert.IsTrue(vpCursorVisible in FULL_VIEWER_PERMISSIONS, 'Full should include vpCursorVisible');
  Assert.IsTrue(vpRemoteControl in FULL_VIEWER_PERMISSIONS, 'Full should include vpRemoteControl');
  Assert.IsTrue(vpAudio in FULL_VIEWER_PERMISSIONS, 'Full should include vpAudio');
  
  // Test MINIMAL_VIEWER_PERMISSIONS
  Assert.IsTrue(vpView in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should include vpView');
  Assert.IsFalse(vpCursorVisible in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpCursorVisible');
  Assert.IsFalse(vpRemoteControl in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpRemoteControl');
  Assert.IsFalse(vpAudio in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpAudio');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScreenShareProtocol);
  TDUnitX.RegisterTestFixture(TTestScreenCapture);
  TDUnitX.RegisterTestFixture(TTestPlatformCaptureSupport);
  TDUnitX.RegisterTestFixture(TTestSyncthingRelay);
  TDUnitX.RegisterTestFixture(TTestRelayProtocol);
  TDUnitX.RegisterTestFixture(TTestRelayBridgeIntegration);
  TDUnitX.RegisterTestFixture(TTestSyncScreenShare);
  TDUnitX.RegisterTestFixture(TTestViewerPermissions);

end.
