unit uP2PConnection;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  System.JSON, System.DateUtils,
  IdUDPClient, IdUDPServer, IdGlobal, IdSocketHandle,
  uSTUNClient;

type
  TP2PConnectionState = (p2pDisconnected, p2pConnecting, p2pConnected, p2pFailed);
  
  // 连接质量等级
  TP2PConnectionQuality = (pqcUnknown, pqcExcellent, pqcGood, pqcFair, pqcPoor);
  
  TOnP2PStateChanged = procedure(Sender: TObject; State: TP2PConnectionState) of object;
  TOnP2PDataReceived = procedure(Sender: TObject; Data: TBytes) of object;
  TOnP2PLog = procedure(Sender: TObject; const Msg: string) of object;

  // ICE 候选信息
  TICECandidate = record
    IP: string;
    Port: Word;
    CandidateType: string;  // 'host', 'srflx', 'relay'
    Priority: Integer;
  end;

  // 信令消息类型
  TSignalingMsgType = (smtOffer, smtAnswer, smtCandidate, smtBye);

  TP2PConnection = class
  private
    FLocalID: string;
    FRemoteID: string;
    FState: TP2PConnectionState;
    FSTUNClient: TSTUNClient;
    FUDPClient: TIdUDPClient;
    FUDPServer: TIdUDPServer;
    FLock: TCriticalSection;
    FUseStun: Boolean;
    
    FLocalCandidates: TList<TICECandidate>;
    FRemoteCandidates: TList<TICECandidate>;
    FSelectedCandidate: TICECandidate;
    
    FPunchThread: TThread;
    FReceiveThread: TThread;
    FRunning: Boolean;
    FConnected: Boolean;
    FLastRecvTime: TDateTime;
    
    FOnStateChanged: TOnP2PStateChanged;
    FOnDataReceived: TOnP2PDataReceived;
    FOnLog: TOnP2PLog;
    
    procedure DoLog(const Msg: string);
    procedure DoStateChanged(State: TP2PConnectionState);
    procedure SetState(Value: TP2PConnectionState);
    procedure GatherLocalCandidates;
    function GetBoundPort: Word;
    procedure StartHolePunching;
    procedure StopHolePunching;
    procedure UDPServerRead(AThread: TIdUDPListenerThread; 
      const AData: TIdBytes; ABinding: TIdSocketHandle);
    procedure SendKeepAlive;
    function TryConnect(const IP: string; Port: Word): Boolean;
  public
    constructor Create(const ALocalID: string);
    destructor Destroy; override;
    
    // 信令消息处理
    function CreateOffer: string;
    function CreateAnswer(const OfferSDP: string): string;
    procedure ProcessAnswer(const AnswerSDP: string);
    procedure AddRemoteCandidate(const CandidateJSON: string);
    
    // 连接管理
    function Connect(const RemoteID: string): Boolean;
    procedure Disconnect;
    function Send(const Data: TBytes): Boolean;
    
    // 获取本地候选用于信令交换
    function GetLocalCandidatesJSON: string;
    
    property LocalID: string read FLocalID;
    property RemoteID: string read FRemoteID;
    property State: TP2PConnectionState read FState;
    property Connected: Boolean read FConnected;
    property UseStun: Boolean read FUseStun write FUseStun;
    
    property OnStateChanged: TOnP2PStateChanged read FOnStateChanged write FOnStateChanged;
    property OnDataReceived: TOnP2PDataReceived read FOnDataReceived write FOnDataReceived;
    property OnLog: TOnP2PLog read FOnLog write FOnLog;
  end;

  // 简单的信令客户端（通过 WebSocket 或 HTTP）
  TSignalingClient = class
  private
    FServerURL: string;
    FLocalID: string;
    FOnMessage: TProc<string, string>;  // (FromID, Message)
  public
    constructor Create(const AServerURL, ALocalID: string);
    destructor Destroy; override;
    
    procedure SendSignal(const ToID, Message: string);
    procedure RegisterPresence;
    function PollOnce: Boolean;
    procedure Poll;
    
    property OnMessage: TProc<string, string> read FOnMessage write FOnMessage;
  end;

const
  P2P_MAGIC = $50325043;  // 'P2PC'
  P2P_CMD_DATA = 1;
  P2P_CMD_PUNCH = 2;
  P2P_CMD_KEEPALIVE = 3;
  P2P_CMD_ACK = 4;
  
  PUNCH_INTERVAL_MS = 100;
  PUNCH_TIMEOUT_MS = 10000;
  KEEPALIVE_INTERVAL_MS = 5000;

implementation

uses
  System.Net.HttpClient, IdException, DeepBase.i18n;

const
  SIGNALING_HTTP_TIMEOUT_MS = 3000;

{ TP2PConnection }

constructor TP2PConnection.Create(const ALocalID: string);
begin
  inherited Create;
  FLocalID := ALocalID;
  FState := p2pDisconnected;
  FRunning := False;
  FConnected := False;
  FUseStun := True;
  
  FLock := TCriticalSection.Create;
  FLocalCandidates := TList<TICECandidate>.Create;
  FRemoteCandidates := TList<TICECandidate>.Create;
  
  FSTUNClient := TSTUNClient.Create;
  
  FUDPClient := TIdUDPClient.Create(nil);
  FUDPClient.ReceiveTimeout := 1000;
  
  FUDPServer := TIdUDPServer.Create(nil);
  FUDPServer.OnUDPRead := UDPServerRead;
end;

destructor TP2PConnection.Destroy;
begin
  Disconnect;
  FreeAndNil(FUDPServer);
  FreeAndNil(FUDPClient);
  FreeAndNil(FSTUNClient);
  FreeAndNil(FRemoteCandidates);
  FreeAndNil(FLocalCandidates);
  FreeAndNil(FLock);
  inherited;
end;

procedure TP2PConnection.DoLog(const Msg: string);
begin
  if Assigned(FOnLog) then
    TThread.Queue(nil, procedure
    begin
      FOnLog(Self, Msg);
    end);
end;

procedure TP2PConnection.DoStateChanged(State: TP2PConnectionState);
begin
  if Assigned(FOnStateChanged) then
    TThread.Queue(nil, procedure
    begin
      FOnStateChanged(Self, State);
    end);
end;

procedure TP2PConnection.SetState(Value: TP2PConnectionState);
begin
  if FState <> Value then
  begin
    FState := Value;
    DoStateChanged(Value);
  end;
end;

procedure TP2PConnection.GatherLocalCandidates;
var
  STUNResult: TSTUNResult;
  Candidate: TICECandidate;
  BoundPort: Word;
begin
  FLocalCandidates.Clear;
  BoundPort := GetBoundPort;
  
  // 1. Host 候选（本地地址）
  Candidate.IP := TSTUNClient.GetLocalIP;
  Candidate.Port := BoundPort;
  Candidate.CandidateType := 'host';
  Candidate.Priority := 100;
  FLocalCandidates.Add(Candidate);
  DoLog(TFmt('P2P.HostCandidateFmt', [Candidate.IP, Candidate.Port]));
  
  // 2. Server Reflexive 候选（通过 STUN 获取公网地址）
  if FUseStun then
  begin
    STUNResult := FSTUNClient.GetPublicAddress;
    if STUNResult.Success then
    begin
      Candidate.IP := STUNResult.PublicIP;
      Candidate.Port := STUNResult.PublicPort;
      Candidate.CandidateType := 'srflx';
      Candidate.Priority := 50;
      FLocalCandidates.Add(Candidate);
      DoLog(TFmt('P2P.SrflxCandidateFmt', [Candidate.IP, Candidate.Port]));
    end
    else
      DoLog(TFmt('P2P.STUNQueryFailedFmt', [STUNResult.ErrorMsg]));
  end;
end;

function TP2PConnection.GetBoundPort: Word;
begin
  Result := 0;
  if not Assigned(FUDPServer) then
    Exit;

  if FUDPServer.Active and (FUDPServer.Bindings.Count > 0) then
    Result := FUDPServer.Bindings[0].Port
  else
    Result := FUDPServer.DefaultPort;
end;

function TP2PConnection.CreateOffer: string;
var
  JSON: TJSONObject;
  CandidatesArray: TJSONArray;
  Candidate: TICECandidate;
  CandObj: TJSONObject;
  BoundPort: Word;
begin
  // 启动 UDP 服务器
  if not FUDPServer.Active then
  begin
    FUDPServer.DefaultPort := 0;  // 让系统分配端口
    FUDPServer.Active := True;
  end;
  BoundPort := GetBoundPort;
  DoLog(TFmt('P2P.UDPServerStartedFmt', [BoundPort]));
  
  // 收集候选
  GatherLocalCandidates;
  
  // 构建 Offer
  JSON := TJSONObject.Create;
  try
    JSON.AddPair('type', 'offer');
    JSON.AddPair('from', FLocalID);
    JSON.AddPair('port', TJSONNumber.Create(BoundPort));
    
    CandidatesArray := TJSONArray.Create;
    for Candidate in FLocalCandidates do
    begin
      CandObj := TJSONObject.Create;
      CandObj.AddPair('ip', Candidate.IP);
      CandObj.AddPair('port', TJSONNumber.Create(Candidate.Port));
      CandObj.AddPair('type', Candidate.CandidateType);
      CandObj.AddPair('priority', TJSONNumber.Create(Candidate.Priority));
      CandidatesArray.AddElement(CandObj);
    end;
    JSON.AddPair('candidates', CandidatesArray);
    
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
end;

function TP2PConnection.CreateAnswer(const OfferSDP: string): string;
var
  OfferJSON, JSON: TJSONObject;
  CandidatesArray, RespCandidates: TJSONArray;
  CandObj: TJSONObject;
  Candidate: TICECandidate;
  I: Integer;
  BoundPort: Word;
begin
  // 解析 Offer
  OfferJSON := TJSONObject.ParseJSONValue(OfferSDP) as TJSONObject;
  if OfferJSON = nil then
  begin
    Result := '';
    Exit;
  end;
  
  try
    FRemoteID := OfferJSON.GetValue<string>('from', '');
    
    // 提取远端候选
    FRemoteCandidates.Clear;
    CandidatesArray := OfferJSON.GetValue<TJSONArray>('candidates');
    if CandidatesArray <> nil then
    begin
      for I := 0 to CandidatesArray.Count - 1 do
      begin
        CandObj := CandidatesArray.Items[I] as TJSONObject;
        Candidate.IP := CandObj.GetValue<string>('ip', '');
        Candidate.Port := CandObj.GetValue<Integer>('port', 0);
        Candidate.CandidateType := CandObj.GetValue<string>('type', '');
        Candidate.Priority := CandObj.GetValue<Integer>('priority', 0);
        FRemoteCandidates.Add(Candidate);
        DoLog(TFmt('P2P.RemoteCandidateFmt', [Candidate.IP, Candidate.Port, Candidate.CandidateType]));
      end;
    end;
  finally
    OfferJSON.Free;
  end;
  
  // 启动 UDP 服务器
  if not FUDPServer.Active then
  begin
    FUDPServer.DefaultPort := 0;
    FUDPServer.Active := True;
  end;
  BoundPort := GetBoundPort;
  DoLog(TFmt('P2P.UDPServerStartedFmt', [BoundPort]));
  
  // 收集本地候选
  GatherLocalCandidates;
  
  // 构建 Answer
  JSON := TJSONObject.Create;
  try
    JSON.AddPair('type', 'answer');
    JSON.AddPair('from', FLocalID);
    JSON.AddPair('port', TJSONNumber.Create(BoundPort));
    
    RespCandidates := TJSONArray.Create;
    for Candidate in FLocalCandidates do
    begin
      CandObj := TJSONObject.Create;
      CandObj.AddPair('ip', Candidate.IP);
      CandObj.AddPair('port', TJSONNumber.Create(Candidate.Port));
      CandObj.AddPair('type', Candidate.CandidateType);
      CandObj.AddPair('priority', TJSONNumber.Create(Candidate.Priority));
      RespCandidates.AddElement(CandObj);
    end;
    JSON.AddPair('candidates', RespCandidates);
    
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
  
  // 开始打洞
  SetState(p2pConnecting);
  StartHolePunching;
end;

procedure TP2PConnection.ProcessAnswer(const AnswerSDP: string);
var
  AnswerJSON: TJSONObject;
  CandidatesArray: TJSONArray;
  CandObj: TJSONObject;
  Candidate: TICECandidate;
  I: Integer;
begin
  AnswerJSON := TJSONObject.ParseJSONValue(AnswerSDP) as TJSONObject;
  if AnswerJSON = nil then Exit;
  
  try
    FRemoteID := AnswerJSON.GetValue<string>('from', '');
    
    // 提取远端候选
    FRemoteCandidates.Clear;
    CandidatesArray := AnswerJSON.GetValue<TJSONArray>('candidates');
    if CandidatesArray <> nil then
    begin
      for I := 0 to CandidatesArray.Count - 1 do
      begin
        CandObj := CandidatesArray.Items[I] as TJSONObject;
        Candidate.IP := CandObj.GetValue<string>('ip', '');
        Candidate.Port := CandObj.GetValue<Integer>('port', 0);
        Candidate.CandidateType := CandObj.GetValue<string>('type', '');
        Candidate.Priority := CandObj.GetValue<Integer>('priority', 0);
        FRemoteCandidates.Add(Candidate);
        DoLog(TFmt('P2P.RemoteCandidateFmt', [Candidate.IP, Candidate.Port, Candidate.CandidateType]));
      end;
    end;
  finally
    AnswerJSON.Free;
  end;
  
  // 开始打洞
  SetState(p2pConnecting);
  StartHolePunching;
end;

procedure TP2PConnection.AddRemoteCandidate(const CandidateJSON: string);
var
  JSON: TJSONObject;
  Candidate: TICECandidate;
begin
  JSON := TJSONObject.ParseJSONValue(CandidateJSON) as TJSONObject;
  if JSON = nil then Exit;
  
  try
    Candidate.IP := JSON.GetValue<string>('ip', '');
    Candidate.Port := JSON.GetValue<Integer>('port', 0);
    Candidate.CandidateType := JSON.GetValue<string>('type', '');
    Candidate.Priority := JSON.GetValue<Integer>('priority', 0);
    
    FLock.Enter;
    try
      FRemoteCandidates.Add(Candidate);
    finally
      FLock.Leave;
    end;
    
    DoLog(TFmt('P2P.AddRemoteCandidateFmt', [Candidate.IP, Candidate.Port]));
  finally
    JSON.Free;
  end;
end;

function TP2PConnection.GetLocalCandidatesJSON: string;
var
  JSON: TJSONArray;
  CandObj: TJSONObject;
  Candidate: TICECandidate;
begin
  JSON := TJSONArray.Create;
  try
    for Candidate in FLocalCandidates do
    begin
      CandObj := TJSONObject.Create;
      CandObj.AddPair('ip', Candidate.IP);
      CandObj.AddPair('port', TJSONNumber.Create(Candidate.Port));
      CandObj.AddPair('type', Candidate.CandidateType);
      CandObj.AddPair('priority', TJSONNumber.Create(Candidate.Priority));
      JSON.AddElement(CandObj);
    end;
    Result := JSON.ToJSON;
  finally
    JSON.Free;
  end;
end;

procedure TP2PConnection.StartHolePunching;
begin
  if FRunning then Exit;
  FRunning := True;
  
  FPunchThread := TThread.CreateAnonymousThread(
    procedure
    var
      Candidate: TICECandidate;
      StartTime: TDateTime;
      PunchData: TIdBytes;
      I: Integer;
    begin
      DoLog(T('P2P.HolePunchingStarted'));
      StartTime := Now;
      
      // 构建打洞包
      SetLength(PunchData, 8);
      PunchData[0] := (P2P_MAGIC shr 24) and $FF;
      PunchData[1] := (P2P_MAGIC shr 16) and $FF;
      PunchData[2] := (P2P_MAGIC shr 8) and $FF;
      PunchData[3] := P2P_MAGIC and $FF;
      PunchData[4] := P2P_CMD_PUNCH;
      PunchData[5] := 0;
      PunchData[6] := 0;
      PunchData[7] := 0;
      
      while FRunning and not FConnected and 
            (MilliSecondsBetween(Now, StartTime) < PUNCH_TIMEOUT_MS) do
      begin
        FLock.Enter;
        try
          // 向所有远端候选发送打洞包
          for I := 0 to FRemoteCandidates.Count - 1 do
          begin
            Candidate := FRemoteCandidates[I];
            try
              FUDPServer.SendBuffer(Candidate.IP, Candidate.Port, PunchData);
            except
            end;
          end;
        finally
          FLock.Leave;
        end;
        
        Sleep(PUNCH_INTERVAL_MS);
      end;
      
      if not FConnected then
      begin
        DoLog(T('P2P.HolePunchingTimeout'));
        TThread.Queue(nil, procedure
        begin
          SetState(p2pFailed);
        end);
      end;
    end);
  FPunchThread.FreeOnTerminate := False;
  FPunchThread.Start;
end;

procedure TP2PConnection.StopHolePunching;
begin
  FRunning := False;
  
  if Assigned(FPunchThread) then
  begin
    FPunchThread.Terminate;
    FPunchThread.WaitFor;
    FreeAndNil(FPunchThread);
  end;
end;

procedure TP2PConnection.UDPServerRead(AThread: TIdUDPListenerThread;
  const AData: TIdBytes; ABinding: TIdSocketHandle);
var
  Magic: Cardinal;
  Cmd: Byte;
  AckData: TIdBytes;
  DataBytes: TBytes;
begin
  if Length(AData) < 5 then Exit;
  
  // 检查 Magic
  Magic := (Cardinal(AData[0]) shl 24) or (Cardinal(AData[1]) shl 16) or
           (Cardinal(AData[2]) shl 8) or Cardinal(AData[3]);
  if Magic <> P2P_MAGIC then Exit;
  
  Cmd := AData[4];
  
  case Cmd of
    P2P_CMD_PUNCH:
    begin
      DoLog(TFmt('P2P.ReceivedHolePunchPacketFmt', [ABinding.PeerIP, ABinding.PeerPort]));
      
      // 回复 ACK
      SetLength(AckData, 8);
      AckData[0] := (P2P_MAGIC shr 24) and $FF;
      AckData[1] := (P2P_MAGIC shr 16) and $FF;
      AckData[2] := (P2P_MAGIC shr 8) and $FF;
      AckData[3] := P2P_MAGIC and $FF;
      AckData[4] := P2P_CMD_ACK;
      AckData[5] := 0;
      AckData[6] := 0;
      AckData[7] := 0;
      
      FUDPServer.SendBuffer(ABinding.PeerIP, ABinding.PeerPort, AckData);
      
      // 记录成功的候选（加锁保护）
      FLock.Enter;
      try
        if not FConnected then
        begin
          FSelectedCandidate.IP := ABinding.PeerIP;
          FSelectedCandidate.Port := ABinding.PeerPort;
          FConnected := True;
          FLastRecvTime := Now;
          DoLog(TFmt('P2P.ConnectionEstablishedPeerFmt', [ABinding.PeerIP, ABinding.PeerPort]));
          SetState(p2pConnected);
        end;
      finally
        FLock.Leave;
      end;
    end;
    
    P2P_CMD_ACK:
    begin
      FLock.Enter;
      try
        if not FConnected then
        begin
          FSelectedCandidate.IP := ABinding.PeerIP;
          FSelectedCandidate.Port := ABinding.PeerPort;
          FConnected := True;
          FLastRecvTime := Now;
          DoLog(TFmt('P2P.ConnectionEstablishedAckPeerFmt', [ABinding.PeerIP, ABinding.PeerPort]));
          SetState(p2pConnected);
        end;
      finally
        FLock.Leave;
      end;
    end;
    
    P2P_CMD_KEEPALIVE:
    begin
      FLastRecvTime := Now;
    end;
    
    P2P_CMD_DATA:
    begin
      FLastRecvTime := Now;
      if Length(AData) > 8 then
      begin
        SetLength(DataBytes, Length(AData) - 8);
        Move(AData[8], DataBytes[0], Length(DataBytes));
        
        if Assigned(FOnDataReceived) then
          TThread.Queue(nil, procedure
          begin
            FOnDataReceived(Self, DataBytes);
          end);
      end;
    end;
  end;
end;

function TP2PConnection.Connect(const RemoteID: string): Boolean;
begin
  FRemoteID := RemoteID;
  Result := True;
end;

procedure TP2PConnection.Disconnect;
begin
  StopHolePunching;
  
  if FUDPServer.Active then
    FUDPServer.Active := False;
  
  FConnected := False;
  SetState(p2pDisconnected);
end;

function TP2PConnection.Send(const Data: TBytes): Boolean;
var
  Packet: TIdBytes;
begin
  Result := False;
  if not FConnected then Exit;
  
  SetLength(Packet, 8 + Length(Data));
  Packet[0] := (P2P_MAGIC shr 24) and $FF;
  Packet[1] := (P2P_MAGIC shr 16) and $FF;
  Packet[2] := (P2P_MAGIC shr 8) and $FF;
  Packet[3] := P2P_MAGIC and $FF;
  Packet[4] := P2P_CMD_DATA;
  Packet[5] := (Length(Data) shr 16) and $FF;
  Packet[6] := (Length(Data) shr 8) and $FF;
  Packet[7] := Length(Data) and $FF;
  
  if Length(Data) > 0 then
    Move(Data[0], Packet[8], Length(Data));
  
  try
    FUDPServer.SendBuffer(FSelectedCandidate.IP, FSelectedCandidate.Port, Packet);
    Result := True;
  except
    Result := False;
  end;
end;

procedure TP2PConnection.SendKeepAlive;
var
  Packet: TIdBytes;
begin
  if not FConnected then Exit;
  
  SetLength(Packet, 8);
  Packet[0] := (P2P_MAGIC shr 24) and $FF;
  Packet[1] := (P2P_MAGIC shr 16) and $FF;
  Packet[2] := (P2P_MAGIC shr 8) and $FF;
  Packet[3] := P2P_MAGIC and $FF;
  Packet[4] := P2P_CMD_KEEPALIVE;
  Packet[5] := 0;
  Packet[6] := 0;
  Packet[7] := 0;
  
  try
    FUDPServer.SendBuffer(FSelectedCandidate.IP, FSelectedCandidate.Port, Packet);
  except
  end;
end;

function TP2PConnection.TryConnect(const IP: string; Port: Word): Boolean;
var
  PunchData: TIdBytes;
  StartTime: TDateTime;
begin
  Result := False;
  if (IP = '') or (Port = 0) then Exit;
  
  // 构建打洞包
  SetLength(PunchData, 8);
  PunchData[0] := (P2P_MAGIC shr 24) and $FF;
  PunchData[1] := (P2P_MAGIC shr 16) and $FF;
  PunchData[2] := (P2P_MAGIC shr 8) and $FF;
  PunchData[3] := P2P_MAGIC and $FF;
  PunchData[4] := P2P_CMD_PUNCH;
  PunchData[5] := 0;
  PunchData[6] := 0;
  PunchData[7] := 0;
  
  StartTime := Now;
  
  // 尝试连接，最多等待 2 秒
  while not FConnected and (MilliSecondsBetween(Now, StartTime) < 2000) do
  begin
    try
      FUDPServer.SendBuffer(IP, Port, PunchData);
    except
      // 忽略发送错误
    end;
    Sleep(100);
  end;
  
  FLock.Enter;
  try
    Result := FConnected;
  finally
    FLock.Leave;
  end;
end;

{ TSignalingClient }

constructor TSignalingClient.Create(const AServerURL, ALocalID: string);
begin
  inherited Create;
  FServerURL := Trim(AServerURL);
  while (FServerURL <> '') and (FServerURL[Length(FServerURL)] = '/') do
    Delete(FServerURL, Length(FServerURL), 1);
  FLocalID := ALocalID;
end;

destructor TSignalingClient.Destroy;
begin
  inherited;
end;

procedure TSignalingClient.SendSignal(const ToID, Message: string);
var
  HTTP: THTTPClient;
  Content: TStringStream;
  JSON: TJSONObject;
begin
  HTTP := THTTPClient.Create;
  try
    HTTP.ConnectionTimeout := SIGNALING_HTTP_TIMEOUT_MS;
    HTTP.ResponseTimeout := SIGNALING_HTTP_TIMEOUT_MS;
    JSON := TJSONObject.Create;
    try
      JSON.AddPair('from', FLocalID);
      JSON.AddPair('to', ToID);
      JSON.AddPair('message', Message);
      
      Content := TStringStream.Create(JSON.ToJSON, TEncoding.UTF8);
      try
        HTTP.ContentType := 'application/json';
        HTTP.Post(FServerURL + '/signal', Content);
      finally
        Content.Free;
      end;
    finally
      JSON.Free;
    end;
  finally
    HTTP.Free;
  end;
end;

procedure TSignalingClient.RegisterPresence;
var
  HTTP: THTTPClient;
  Content: TStringStream;
  JSON: TJSONObject;
  Info: TJSONObject;
begin
  HTTP := THTTPClient.Create;
  try
    HTTP.ConnectionTimeout := SIGNALING_HTTP_TIMEOUT_MS;
    HTTP.ResponseTimeout := SIGNALING_HTTP_TIMEOUT_MS;

    JSON := TJSONObject.Create;
    try
      JSON.AddPair('id', FLocalID);
      Info := TJSONObject.Create;
      Info.AddPair('client', 'DeepSync');
      JSON.AddPair('info', Info);

      Content := TStringStream.Create(JSON.ToJSON, TEncoding.UTF8);
      try
        HTTP.ContentType := 'application/json';
        HTTP.Post(FServerURL + '/register', Content);
      finally
        Content.Free;
      end;
    finally
      JSON.Free;
    end;
  finally
    HTTP.Free;
  end;
end;

function TSignalingClient.PollOnce: Boolean;
var
  HTTP: THTTPClient;
  Response: IHTTPResponse;
  JSON: TJSONObject;
  FromID, Msg: string;
begin
  Result := False;
  HTTP := THTTPClient.Create;
  try
    HTTP.ConnectionTimeout := SIGNALING_HTTP_TIMEOUT_MS;
    HTTP.ResponseTimeout := SIGNALING_HTTP_TIMEOUT_MS;
    Response := HTTP.Get(FServerURL + '/poll?id=' + FLocalID);
    if Response.StatusCode = 200 then
    begin
      Result := True;
      JSON := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      if JSON <> nil then
      try
        FromID := JSON.GetValue<string>('from', '');
        Msg := JSON.GetValue<string>('message', '');
        if (FromID <> '') and Assigned(FOnMessage) then
          FOnMessage(FromID, Msg);
      finally
        JSON.Free;
      end;
    end;
  finally
    HTTP.Free;
  end;
end;

procedure TSignalingClient.Poll;
begin
  PollOnce;
end;

end.
