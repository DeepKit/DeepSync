unit TestRemoteProxyTunnel;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.Classes,
  IdContext, IdTCPServer, IdTCPClient, IdGlobal, IdIOHandler,
  uRemoteProxyTunnel;

type
  [TestFixture]
  TTestRemoteProxyTunnel = class
  private
    FEchoServer: TIdTCPServer;
    FEchoPort: Word;
    FServerTransport: TLoopbackRemoteTunnelTransport;
    FClientTransport: TLoopbackRemoteTunnelTransport;
    FHostService: TRemoteProxyHostService;
    FClientService: TRemoteProxyClientService;
    function ToIdBytes(const AText: string): TIdBytes;
    procedure EchoExecute(AContext: TIdContext);
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_FrameParser_ReassemblesSplitFrames;

    [Test]
    procedure Test_EndToEnd_LoopbackTunnel_ForwardsData;
  end;

implementation

function TTestRemoteProxyTunnel.ToIdBytes(const AText: string): TIdBytes;
var
  Bytes: TBytes;
begin
  Bytes := TEncoding.UTF8.GetBytes(AText);
  SetLength(Result, Length(Bytes));
  if Length(Bytes) > 0 then
    Move(Bytes[0], Result[0], Length(Bytes));
end;

procedure TTestRemoteProxyTunnel.EchoExecute(AContext: TIdContext);
var
  IO: TIdIOHandler;
  Available: Integer;
  Data: TIdBytes;
begin
  IO := AContext.Connection.IOHandler;
  if not Assigned(IO) then
    Exit;

  IO.CheckForDataOnSource(10);
  Available := Integer(IO.InputBuffer.Size);
  if Available <= 0 then
  begin
    TThread.Sleep(5);
    Exit;
  end;

  SetLength(Data, Available);
  IO.InputBuffer.ExtractToBytes(Data, Available, False);
  IO.Write(Data);
end;

procedure TTestRemoteProxyTunnel.Setup;
begin
  FEchoServer := TIdTCPServer.Create(nil);
  FEchoServer.DefaultPort := 0;
  FEchoServer.Bindings.Clear;
  with FEchoServer.Bindings.Add do
  begin
    IP := '127.0.0.1';
    Port := 0;
  end;
  FEchoServer.OnExecute := EchoExecute;
  FEchoServer.Active := True;
  FEchoPort := FEchoServer.Bindings[0].Port;

  FServerTransport := TLoopbackRemoteTunnelTransport.Create;
  FClientTransport := TLoopbackRemoteTunnelTransport.Create;
  FServerTransport.AttachPeer(FClientTransport);
  FClientTransport.AttachPeer(FServerTransport);

  FHostService := TRemoteProxyHostService.Create(nil, FServerTransport);
  Assert.IsTrue(FHostService.Start('127.0.0.1', FEchoPort, 9539));

  FClientService := TRemoteProxyClientService.Create(nil, FClientTransport);
  Assert.IsTrue(FClientService.Start('device-a', '127.0.0.1', 0, 9539));
end;

procedure TTestRemoteProxyTunnel.TearDown;
begin
  FreeAndNil(FClientService);
  FreeAndNil(FHostService);
  FreeAndNil(FClientTransport);
  FreeAndNil(FServerTransport);

  if Assigned(FEchoServer) then
  begin
    FEchoServer.Active := False;
    FreeAndNil(FEchoServer);
  end;
end;

procedure TTestRemoteProxyTunnel.Test_FrameParser_ReassemblesSplitFrames;
var
  Frame: TRemoteProxyFrame;
  Parsed: TRemoteProxyFrame;
  Parser: TRemoteProxyFrameParser;
  Bytes: TBytes;
  LeftPart: TBytes;
  RightPart: TBytes;
begin
  Parser := TRemoteProxyFrameParser.Create;
  try
    Frame.FrameType := rpftData;
    Frame.ChannelID := 42;
    Frame.Payload := TEncoding.UTF8.GetBytes('hello-remote-proxy');
    Bytes := Frame.Serialize;

    SetLength(LeftPart, 5);
    Move(Bytes[0], LeftPart[0], 5);
    SetLength(RightPart, Length(Bytes) - 5);
    Move(Bytes[5], RightPart[0], Length(RightPart));

    Parser.AddData(LeftPart);
    Assert.IsFalse(Parser.TryParseFrame(Parsed));

    Parser.AddData(RightPart);
    Assert.IsTrue(Parser.TryParseFrame(Parsed));
    Assert.AreEqual(Integer(rpftData), Integer(Parsed.FrameType));
    Assert.AreEqual(UInt32(42), Parsed.ChannelID);
    Assert.AreEqual('hello-remote-proxy', TEncoding.UTF8.GetString(Parsed.Payload));
  finally
    Parser.Free;
  end;
end;

procedure TTestRemoteProxyTunnel.Test_EndToEnd_LoopbackTunnel_ForwardsData;
var
  Client: TIdTCPClient;
  Payload: string;
  Received: TIdBytes;
begin
  Client := TIdTCPClient.Create(nil);
  try
    Client.Host := '127.0.0.1';
    Client.Port := FClientService.EffectiveListenPort;
    Client.ConnectTimeout := 2000;
    Client.ReadTimeout := 5000;
    Client.Connect;

    Payload := 'hello via DeepSync proxy tunnel';
    Client.IOHandler.Write(ToIdBytes(Payload));
    Client.IOHandler.ReadBytes(Received, Length(Payload), False);

    Assert.AreEqual(Payload, IndyTextEncoding_UTF8.GetString(Received));
  finally
    if Client.Connected then
      Client.Disconnect;
    Client.Free;
  end;
end;

end.
