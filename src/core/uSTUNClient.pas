unit uSTUNClient;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs,
  IdUDPClient, IdGlobal, IdSocketHandle,
  Winapi.WinSock;

type
  TSTUNResult = record
    Success: Boolean;
    PublicIP: string;
    PublicPort: Word;
    LocalIP: string;
    LocalPort: Word;
    NATType: string;
    ErrorMsg: string;
  end;

  TNATType = (natUnknown, natOpen, natFullCone, natRestrictedCone, 
              natPortRestricted, natSymmetric, natBlocked);

  TSTUNClient = class
  private
    FUDPClient: TIdUDPClient;
    FSTUNServer: string;
    FSTUNPort: Word;
    FTimeout: Integer;
    function ParseSTUNResponse(const AData: TIdBytes; out MappedIP: string; out MappedPort: Word): Boolean;
    function BuildSTUNRequest: TIdBytes;
  public
    constructor Create;
    destructor Destroy; override;

    function GetPublicAddress: TSTUNResult;
    function GetNATType: TNATType;
    
    class function GetLocalIP: string;

    property STUNServer: string read FSTUNServer write FSTUNServer;
    property STUNPort: Word read FSTUNPort write FSTUNPort;
    property Timeout: Integer read FTimeout write FTimeout;
  end;

const
  // 公共 STUN 服务器列表
  STUN_SERVERS: array[0..4] of string = (
    'stun.l.google.com',
    'stun1.l.google.com',
    'stun.stunprotocol.org',
    'stun.voip.blackberry.com',
    'stun.sipgate.net'
  );
  DEFAULT_STUN_PORT = 19302;

  // STUN 消息类型
  STUN_BINDING_REQUEST = $0001;
  STUN_BINDING_RESPONSE = $0101;
  
  // STUN 属性类型
  STUN_ATTR_MAPPED_ADDRESS = $0001;
  STUN_ATTR_XOR_MAPPED_ADDRESS = $0020;

  // STUN Magic Cookie
  STUN_MAGIC_COOKIE = $2112A442;

implementation

uses
  IdStack, UniBase.i18n;

constructor TSTUNClient.Create;
begin
  inherited Create;
  FUDPClient := TIdUDPClient.Create(nil);
  FSTUNServer := STUN_SERVERS[0];
  FSTUNPort := DEFAULT_STUN_PORT;
  FTimeout := 3000;
end;

destructor TSTUNClient.Destroy;
begin
  FreeAndNil(FUDPClient);
  inherited;
end;

function TSTUNClient.BuildSTUNRequest: TIdBytes;
var
  TransactionID: array[0..11] of Byte;
  I: Integer;
begin
  SetLength(Result, 20);
  
  // Message Type: Binding Request (0x0001)
  Result[0] := Hi(STUN_BINDING_REQUEST);
  Result[1] := Lo(STUN_BINDING_REQUEST);
  
  // Message Length: 0 (no attributes)
  Result[2] := 0;
  Result[3] := 0;
  
  // Magic Cookie
  Result[4] := (STUN_MAGIC_COOKIE shr 24) and $FF;
  Result[5] := (STUN_MAGIC_COOKIE shr 16) and $FF;
  Result[6] := (STUN_MAGIC_COOKIE shr 8) and $FF;
  Result[7] := STUN_MAGIC_COOKIE and $FF;
  
  // Transaction ID (96 bits = 12 bytes random)
  Randomize;
  for I := 0 to 11 do
    TransactionID[I] := Random(256);
  
  Move(TransactionID[0], Result[8], 12);
end;

function TSTUNClient.ParseSTUNResponse(const AData: TIdBytes; 
  out MappedIP: string; out MappedPort: Word): Boolean;
var
  MsgType, MsgLen: Word;
  AttrType, AttrLen: Word;
  Offset: Integer;
  Family: Byte;
  Port: Word;
  IP: Cardinal;
  XorPort: Word;
  XorIP: Cardinal;
begin
  Result := False;
  MappedIP := '';
  MappedPort := 0;
  
  if Length(AData) < 20 then Exit;
  
  // 检查消息类型
  MsgType := (AData[0] shl 8) or AData[1];
  if MsgType <> STUN_BINDING_RESPONSE then Exit;
  
  MsgLen := (AData[2] shl 8) or AData[3];
  
  // 解析属性
  Offset := 20;
  while Offset < 20 + MsgLen do
  begin
    if Offset + 4 > Length(AData) then Break;
    
    AttrType := (AData[Offset] shl 8) or AData[Offset + 1];
    AttrLen := (AData[Offset + 2] shl 8) or AData[Offset + 3];
    Inc(Offset, 4);
    
    if Offset + AttrLen > Length(AData) then Break;
    
    case AttrType of
      STUN_ATTR_XOR_MAPPED_ADDRESS:
      begin
        if AttrLen >= 8 then
        begin
          Family := AData[Offset + 1];
          if Family = 1 then  // IPv4
          begin
            // XOR with magic cookie
            XorPort := ((AData[Offset + 2] shl 8) or AData[Offset + 3]);
            MappedPort := XorPort xor ((STUN_MAGIC_COOKIE shr 16) and $FFFF);
            
            XorIP := (AData[Offset + 4] shl 24) or (AData[Offset + 5] shl 16) or
                     (AData[Offset + 6] shl 8) or AData[Offset + 7];
            IP := XorIP xor STUN_MAGIC_COOKIE;
            
            MappedIP := Format('%d.%d.%d.%d', [
              (IP shr 24) and $FF,
              (IP shr 16) and $FF,
              (IP shr 8) and $FF,
              IP and $FF
            ]);
            Result := True;
            Exit;
          end;
        end;
      end;
      
      STUN_ATTR_MAPPED_ADDRESS:
      begin
        if AttrLen >= 8 then
        begin
          Family := AData[Offset + 1];
          if Family = 1 then  // IPv4
          begin
            Port := (AData[Offset + 2] shl 8) or AData[Offset + 3];
            MappedPort := Port;
            
            MappedIP := Format('%d.%d.%d.%d', [
              AData[Offset + 4],
              AData[Offset + 5],
              AData[Offset + 6],
              AData[Offset + 7]
            ]);
            Result := True;
            Exit;
          end;
        end;
      end;
    end;
    
    // 移动到下一个属性（4字节对齐）
    Inc(Offset, AttrLen);
    if AttrLen mod 4 <> 0 then
      Inc(Offset, 4 - (AttrLen mod 4));
  end;
end;

function TSTUNClient.GetPublicAddress: TSTUNResult;
var
  Request, Response: TIdBytes;
  I, BytesReceived: Integer;
begin
  Result.Success := False;
  Result.PublicIP := '';
  Result.PublicPort := 0;
  Result.LocalIP := GetLocalIP;
  Result.LocalPort := 0;
  Result.NATType := 'Unknown';
  Result.ErrorMsg := '';
  
  try
    FUDPClient.Host := FSTUNServer;
    FUDPClient.Port := FSTUNPort;
    FUDPClient.ReceiveTimeout := FTimeout;
    
    // 绑定本地端口
    FUDPClient.BoundPort := 0;  // 让系统分配
    
    Request := BuildSTUNRequest;
    
    // 尝试多次发送（UDP 可能丢包）
    for I := 1 to 3 do
    begin
      try
        FUDPClient.SendBuffer(Request);
        SetLength(Response, 1024);
        
        BytesReceived := FUDPClient.ReceiveBuffer(Response, FTimeout);
        
        if BytesReceived > 0 then
        begin
          // 截断到实际接收的字节数
          SetLength(Response, BytesReceived);
          if ParseSTUNResponse(Response, Result.PublicIP, Result.PublicPort) then
          begin
            Result.Success := True;
            Result.LocalPort := FUDPClient.BoundPort;
            
            // 判断 NAT 类型
            if Result.PublicIP = Result.LocalIP then
              Result.NATType := 'Open Internet'
            else
              Result.NATType := 'NAT';
            
            Exit;
          end;
        end;
      except
        on E: Exception do
        begin
          Result.ErrorMsg := E.Message;
          if I = 3 then Exit;
        end;
      end;
    end;
    
    if not Result.Success then
      Result.ErrorMsg := T('P2P.STUNNoResponse');
  except
    on E: Exception do
    begin
      Result.ErrorMsg := E.Message;
    end;
  end;
end;

function TSTUNClient.GetNATType: TNATType;
begin
  // 简化的 NAT 类型检测
  Result := natUnknown;
end;

class function TSTUNClient.GetLocalIP: string;
var
  HostName: array[0..255] of AnsiChar;
  HostEnt: PHostEnt;
  InAddr: TInAddr;
begin
  Result := '127.0.0.1';
  
  if Winapi.WinSock.gethostname(HostName, SizeOf(HostName)) = 0 then
  begin
    HostEnt := Winapi.WinSock.gethostbyname(HostName);
    if HostEnt <> nil then
    begin
      InAddr := PInAddr(HostEnt^.h_addr_list^)^;
      Result := string(Winapi.WinSock.inet_ntoa(InAddr));
    end;
  end;
end;

end.
