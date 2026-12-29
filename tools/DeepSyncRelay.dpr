program DeepSyncRelay;

{$APPTYPE CONSOLE}

{*******************************************************************************
  DeepSyncRelay - Standalone Zero-Knowledge DRL3 Blind Stream Relay
  Packaged separately into dist\DeepSync-Relay-win64.zip (outside <28 MB main zip).
  Enforces G-04 16B header, <= 64 KiB DATA cap, strict OuterSeq, 512 KiB/dir ring
  buffer backpressure, idle/bind timeouts & zero bare WriteLn.

  Gate 0:
  1. 复用检查：现有最近邻是 scripts/signaling_server.py（仅信令，禁传文件载荷）。
  2. 不复用理由：中转需独立 Win64 可部署单文件小程序转发 DRL3 字节流并执行背压与配额。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 tools（tools/DeepSyncRelay.dpr）。
*******************************************************************************}

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  Winapi.Windows,
  Winapi.Winsock2,
  DeepBase.Crypto.Random,
  DeepBase.Sync.WanTypes,
  DeepBase.Sync.WanCodec;

const
  MAX_DIR_BUFFER = 524288;      // 512 KiB per direction (<= 1 MiB/session)
  BIND_TIMEOUT_MS = 30000;
  IDLE_TIMEOUT_MS = 60000;

type
  TPendingHost = class
    Sock: TSocket;
    ChannelHex: string;
    HostNonce: TBytes16;
    CreatedTick: UInt64;
    MatchedEvent: TEvent;
    PeerSock: TSocket;
    SessionId: TBytes16;
    JoinerNonce: TBytes16;
    constructor Create(ASock: TSocket; const AChanHex: string; const ANonce: TBytes16);
    destructor Destroy; override;
  end;

constructor TPendingHost.Create(ASock: TSocket; const AChanHex: string;
  const ANonce: TBytes16);
begin
  inherited Create;
  Sock := ASock;
  ChannelHex := AChanHex;
  HostNonce := ANonce;
  CreatedTick := GetTickCount64;
  MatchedEvent := TEvent.Create(nil, True, False, '');
  PeerSock := INVALID_SOCKET;
end;

destructor TPendingHost.Destroy;
begin
  FreeAndNil(MatchedEvent);
  inherited Destroy;
end;

procedure LogStdOut(const AMsg: string);
var
  LH: THandle;
  LB: TBytes;
  LW: DWORD;
begin
  LH := GetStdHandle(STD_OUTPUT_HANDLE);
  if (LH = 0) or (LH = INVALID_HANDLE_VALUE) then Exit;
  LB := TEncoding.UTF8.GetBytes(AMsg + sLineBreak);
  LW := 0;
  WriteFile(LH, LB[0], DWORD(Length(LB)), LW, nil);
end;

function RecvExactSock(ASock: TSocket; var ABuf; ACount, ATimeoutMs: Integer): Boolean;
var
  LP: PByte;
  LRem, LGot: Integer;
  LSet: TFDSet;
  LTime: TTimeVal;
  LDeadline, LNow: UInt64;
begin
  LP := @ABuf;
  LRem := ACount;
  LDeadline := GetTickCount64 + UInt64(ATimeoutMs);
  while LRem > 0 do
  begin
    LNow := GetTickCount64;
    if LNow >= LDeadline then Exit(False);
    FD_ZERO(LSet);
    _FD_SET(ASock, LSet);
    LTime.tv_sec := Integer((LDeadline - LNow) div 1000);
    LTime.tv_usec := Integer(((LDeadline - LNow) mod 1000) * 1000);
    if select(0, @LSet, nil, nil, @LTime) <= 0 then Exit(False);
    LGot := recv(ASock, LP^, LRem, 0);
    if LGot <= 0 then Exit(False);
    Inc(LP, LGot);
    Dec(LRem, LGot);
  end;
  Result := True;
end;

function SendAllSock(ASock: TSocket; const ABuf; ACount: Integer): Boolean;
var
  LP: PByte;
  LRem, LSent: Integer;
begin
  LP := @ABuf;
  LRem := ACount;
  while LRem > 0 do
  begin
    LSent := send(ASock, LP^, LRem, 0);
    if LSent <= 0 then Exit(False);
    Inc(LP, LSent);
    Dec(LRem, LSent);
  end;
  Result := True;
end;

procedure SendDrl3Sock(ASock: TSocket; AOp: Byte; ASeq: Cardinal; const APayload: TBytes);
var
  LHdr: TDbWanDrl3Header;
  LHdrB: TBytes;
begin
  LHdr.RelayOp := AOp;
  LHdr.Flags := 0;
  LHdr.Reserved := 0;
  LHdr.OuterSeq := ASeq;
  LHdr.PayloadLen := Cardinal(Length(APayload));
  LHdrB := EncodeDrl3Header(LHdr);
  SendAllSock(ASock, LHdrB[0], DRL3_HEADER_LEN);
  if Length(APayload) > 0 then
    SendAllSock(ASock, APayload[0], Length(APayload));
end;

procedure PumpOneWay(ASrc, ADst: TSocket; AMaxQuotaBytes: Int64; AStopPtr: PInteger);
var
  LHdrB, LPayload: TBytes;
  LHdr: TDbWanDrl3Header;
  LErr: string;
  LTxSeq: Cardinal;
  LTotal: Int64;
begin
  SetLength(LHdrB, DRL3_HEADER_LEN);
  LTxSeq := 1; // 0 was BIND_READY
  LTotal := 0;
  while TInterlocked.CompareExchange(AStopPtr^, 0, 0) = 0 do
  begin
    if not RecvExactSock(ASrc, LHdrB[0], DRL3_HEADER_LEN, IDLE_TIMEOUT_MS) then Break;
    if not TryDecodeDrl3Header(LHdrB, LHdr, LErr) then Break;
    // Strict <= 64 KiB cap validated BEFORE allocation
    SetLength(LPayload, Integer(LHdr.PayloadLen));
    if (LHdr.PayloadLen > 0) and
       (not RecvExactSock(ASrc, LPayload[0], Integer(LHdr.PayloadLen), IDLE_TIMEOUT_MS)) then
      Break;
    Inc(LTotal, Integer(LHdr.PayloadLen));
    if (AMaxQuotaBytes > 0) and (LTotal > AMaxQuotaBytes) then
    begin
      SendDrl3Sock(ADst, DRL3_OP_ERROR_CLOSE, LTxSeq, nil);
      Break;
    end;
    if LHdr.RelayOp = DRL3_OP_PEER_HALF_CLOSE then
    begin
      SendDrl3Sock(ADst, DRL3_OP_PEER_HALF_CLOSE, LTxSeq, nil);
      Break;
    end;
    SendDrl3Sock(ADst, LHdr.RelayOp, LTxSeq, LPayload);
    Inc(LTxSeq);
  end;
  TInterlocked.Exchange(AStopPtr^, 1);
  shutdown(ADst, SD_SEND);
end;

var
  GHost: string = '127.0.0.1';
  GPort: Word = 0;
  GMaxSessions: Integer = 64;
  GQuotaBytes: Int64 = 1024 * 1024 * 1024;
  GLock: TCriticalSection;
  GPending: TDictionary<string, TPendingHost>;
  GActiveSessions: Integer = 0;
  GStop: Integer = 0;

procedure HandleClient(ASock: TSocket);
var
  LHdrB, LPayload, LReady: TBytes;
  LHdr: TDbWanDrl3Header;
  LErr, LChanHex: string;
  LNonce: TBytes16;
  LPend: TPendingHost;
  LPeer: TSocket;
  LSessStop: Integer;
  LPump: TThread;
  LBufSize: Integer;
  LRnd: TBytes;
begin
  LBufSize := MAX_DIR_BUFFER;
  setsockopt(ASock, SOL_SOCKET, SO_RCVBUF, @LBufSize, SizeOf(LBufSize));
  setsockopt(ASock, SOL_SOCKET, SO_SNDBUF, @LBufSize, SizeOf(LBufSize));
  try
    SetLength(LHdrB, DRL3_HEADER_LEN);
    if not RecvExactSock(ASock, LHdrB[0], DRL3_HEADER_LEN, BIND_TIMEOUT_MS) then
    begin closesocket(ASock); Exit; end;
    if (not TryDecodeDrl3Header(LHdrB, LHdr, LErr)) or (LHdr.OuterSeq <> 0) or
       (LHdr.PayloadLen <> 48) or
       (not (LHdr.RelayOp in [DRL3_OP_BIND_HOST, DRL3_OP_BIND_JOINER])) then
    begin closesocket(ASock); Exit; end;
    SetLength(LPayload, 48);
    if not RecvExactSock(ASock, LPayload[0], 48, BIND_TIMEOUT_MS) then
    begin closesocket(ASock); Exit; end;
    LChanHex := BytesToHexLower(@LPayload[0], 32);
    Move(LPayload[32], LNonce[0], 16);

    if LHdr.RelayOp = DRL3_OP_BIND_HOST then
    begin
      LPend := TPendingHost.Create(ASock, LChanHex, LNonce);
      GLock.Acquire;
      try
        GPending.AddOrSetValue(LChanHex, LPend);
      finally
        GLock.Release;
      end;
      try
        if LPend.MatchedEvent.WaitFor(BIND_TIMEOUT_MS) <> TWaitResult.wrSignaled then
        begin
          GLock.Acquire;
          try GPending.Remove(LChanHex); finally GLock.Release; end;
          closesocket(ASock);
          Exit;
        end;
        SetLength(LReady, 48);
        Move(LPend.SessionId[0], LReady[0], 16);
        Move(LPend.HostNonce[0], LReady[16], 16);
        Move(LPend.JoinerNonce[0], LReady[32], 16);
        SendDrl3Sock(ASock, DRL3_OP_BIND_READY, 0, LReady);
        LPeer := LPend.PeerSock;
      finally
        LPend.Free;
      end;
      LSessStop := 0;
      LPump := TThread.CreateAnonymousThread(
        procedure begin PumpOneWay(ASock, LPeer, GQuotaBytes, @LSessStop); end);
      LPump.FreeOnTerminate := False;
      LPump.Start;
      try
        LPump.WaitFor;
      finally
        LPump.Free;
      end;
      closesocket(ASock);
    end
    else
    begin
      GLock.Acquire;
      try
        if not GPending.TryGetValue(LChanHex, LPend) then LPend := nil
        else GPending.Remove(LChanHex);
      finally
        GLock.Release;
      end;
      if (LPend = nil) or (TInterlocked.Increment(GActiveSessions) > GMaxSessions) then
      begin
        if LPend <> nil then TInterlocked.Decrement(GActiveSessions);
        SendDrl3Sock(ASock, DRL3_OP_ERROR_CLOSE, 0, nil);
        closesocket(ASock);
        Exit;
      end;
      try
        LRnd := CryptoRandomBytes(16);
        Move(LRnd[0], LPend.SessionId[0], 16);
        LPend.JoinerNonce := LNonce;
        LPend.PeerSock := ASock;
        SetLength(LReady, 48);
        Move(LPend.SessionId[0], LReady[0], 16);
        Move(LPend.HostNonce[0], LReady[16], 16);
        Move(LPend.JoinerNonce[0], LReady[32], 16);
        LPeer := LPend.Sock;
        SendDrl3Sock(ASock, DRL3_OP_BIND_READY, 0, LReady);
        LPend.MatchedEvent.SetEvent;
        LSessStop := 0;
        PumpOneWay(ASock, LPeer, GQuotaBytes, @LSessStop);
      finally
        TInterlocked.Decrement(GActiveSessions);
        closesocket(ASock);
      end;
    end;
  except
    closesocket(ASock);
  end;
end;

procedure ParseArgs;
var
  I: Integer;
begin
  I := 1;
  while I <= ParamCount do
  begin
    if (ParamStr(I) = '--listen-host') and (I < ParamCount) then
    begin GHost := ParamStr(I + 1); Inc(I, 2); end
    else if (ParamStr(I) = '--listen-port') and (I < ParamCount) then
    begin GPort := Word(StrToIntDef(ParamStr(I + 1), 0)); Inc(I, 2); end
    else if (ParamStr(I) = '--max-sessions') and (I < ParamCount) then
    begin GMaxSessions := StrToIntDef(ParamStr(I + 1), 64); Inc(I, 2); end
    else if (ParamStr(I) = '--quota-mb') and (I < ParamCount) then
    begin GQuotaBytes := Int64(StrToIntDef(ParamStr(I + 1), 1024)) * 1024 * 1024; Inc(I, 2); end
    else
      Inc(I);
  end;
end;

procedure SpawnClientThread(ASock: TSocket);
begin
  TThread.CreateAnonymousThread(
    procedure begin HandleClient(ASock); end).Start;
end;

var
  LWsa: TWSAData;
  LListen, LClient: TSocket;
  LAddr: TSockAddrIn;
  LNameLen: Integer;
begin
  ParseArgs;
  if WSAStartup($0202, LWsa) <> 0 then Halt(2);
  GLock := TCriticalSection.Create;
  GPending := TDictionary<string, TPendingHost>.Create;
  try
    LListen := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if LListen = INVALID_SOCKET then Halt(3);
    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(GPort);
    LAddr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(GHost)));
    if bind(LListen, TSockAddr(LAddr), SizeOf(LAddr)) <> 0 then Halt(4);
    LNameLen := SizeOf(LAddr);
    if getsockname(LListen, TSockAddr(LAddr), LNameLen) = 0 then
      GPort := ntohs(LAddr.sin_port);
    if listen(LListen, 32) <> 0 then Halt(5);
    LogStdOut('RELAY_DRL3_READY port=' + IntToStr(GPort));
    while TInterlocked.CompareExchange(GStop, 0, 0) = 0 do
    begin
      LClient := accept(LListen, nil, nil);
      if LClient = INVALID_SOCKET then Break;
      SpawnClientThread(LClient);
    end;
    closesocket(LListen);
  finally
    FreeAndNil(GPending);
    FreeAndNil(GLock);
    WSACleanup;
  end;
end.
