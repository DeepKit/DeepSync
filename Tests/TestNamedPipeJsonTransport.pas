unit TestNamedPipeJsonTransport;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestNamedPipeJsonTransport = class
  public
    [Test]
    procedure ServerRoundTripReturnsHandlerResponse;

    [Test]
    procedure HandlerExceptionReturnsJsonErrorAndServerContinuesServing;
  end;

implementation

uses
  System.SysUtils,
  System.JSON,
  Winapi.Windows,
  uOmniIPC,
  uNamedPipeJsonTransport;

type
  TPipeHandlerHost = class
  private
    FRaiseOnFirstCall: Boolean;
    function BuildResponse(const ARequestJSON, AReply: string): string;
  public
    function Echo(const ARequestJSON: string): string;
    function RaiseOnceThenReply(const ARequestJSON: string): string;
    property RaiseOnFirstCall: Boolean read FRaiseOnFirstCall write FRaiseOnFirstCall;
  end;

function BuildTestPipeName(const ASuffix: string): string;
begin
  Result := Format('\\.\pipe\OmniSync.Tests.NamedPipe.%d.%s.%d',
    [GetCurrentProcessId, ASuffix, Cardinal(GetTickCount64 mod High(Cardinal))]);
end;

function ParseResponseOrFail(const AResponseJSON, AContext: string): TJSONObject;
begin
  if not TOmniIPC.TryParseObject(AResponseJSON, Result) then
    raise Exception.CreateFmt('Invalid JSON response for %s: %s',
      [AContext, AResponseJSON]);
end;

function TPipeHandlerHost.BuildResponse(const ARequestJSON, AReply: string): string;
var
  RequestObj: TJSONObject;
  Payload: TJSONObject;
begin
  RequestObj := nil;
  if not TOmniIPC.TryParseObject(ARequestJSON, RequestObj) then
    Exit(TOmniIPC.BuildResponse('', False, nil, 'Invalid JSON request'));
  try
    Payload := TJSONObject.Create;
    try
      Payload.AddPair('reply', AReply);
      Result := TOmniIPC.BuildResponse(
        TOmniIPC.GetString(RequestObj, 'requestId', ''), True, Payload);
    finally
      Payload.Free;
    end;
  finally
    RequestObj.Free;
  end;
end;

function TPipeHandlerHost.Echo(const ARequestJSON: string): string;
begin
  Result := BuildResponse(ARequestJSON, 'ok');
end;

function TPipeHandlerHost.RaiseOnceThenReply(const ARequestJSON: string): string;
begin
  if FRaiseOnFirstCall then
  begin
    FRaiseOnFirstCall := False;
    raise Exception.Create('pipe handler boom');
  end;
  Result := BuildResponse(ARequestJSON, 'after-exception');
end;

procedure TTestNamedPipeJsonTransport.ServerRoundTripReturnsHandlerResponse;
var
  PipeName: string;
  Host: TPipeHandlerHost;
  Server: TNamedPipeJsonServer;
  Response: TJSONObject;
  Payload: TJSONObject;
begin
  PipeName := BuildTestPipeName('roundtrip');
  Host := TPipeHandlerHost.Create;
  Server := TNamedPipeJsonServer.Create(PipeName, Host.Echo);
  try
    Server.Start;

    Response := ParseResponseOrFail(
      TNamedPipeJsonClient.Call(PipeName, TOmniIPC.BuildRequest('test.echo'), 1500),
      'roundtrip');
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Named-pipe server should return a successful response');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Named-pipe response payload should exist');
      Assert.AreEqual('ok', TOmniIPC.GetString(Payload, 'reply', ''),
        'Named-pipe server should preserve the handler response payload');
    finally
      Response.Free;
    end;
  finally
    Server.Free;
    Host.Free;
  end;
end;

procedure TTestNamedPipeJsonTransport.HandlerExceptionReturnsJsonErrorAndServerContinuesServing;
var
  PipeName: string;
  Host: TPipeHandlerHost;
  Server: TNamedPipeJsonServer;
  Response: TJSONObject;
  Payload: TJSONObject;
begin
  PipeName := BuildTestPipeName('exception');
  Host := TPipeHandlerHost.Create;
  Host.RaiseOnFirstCall := True;
  Server := TNamedPipeJsonServer.Create(PipeName, Host.RaiseOnceThenReply);
  try
    Server.Start;

    Response := ParseResponseOrFail(
      TNamedPipeJsonClient.Call(PipeName, TOmniIPC.BuildRequest('test.raise-once'), 1500),
      'handler-exception-first');
    try
      Assert.IsFalse(Response.GetValue<Boolean>('success', True),
        'Handler exceptions should be surfaced as JSON failures instead of empty responses');
      Assert.AreEqual('pipe handler boom', TOmniIPC.GetString(Response, 'error', ''),
        'Transport should preserve the handler exception message');
    finally
      Response.Free;
    end;

    Response := ParseResponseOrFail(
      TNamedPipeJsonClient.Call(PipeName, TOmniIPC.BuildRequest('test.raise-once'), 1500),
      'handler-exception-second');
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Server should continue serving requests after a handler exception');
      Payload := Response.GetValue<TJSONObject>('payload');
      Assert.IsNotNull(Payload, 'Follow-up payload should exist after handler exception');
      Assert.AreEqual('after-exception', TOmniIPC.GetString(Payload, 'reply', ''),
        'Follow-up request should still reach the original handler');
    finally
      Response.Free;
    end;
  finally
    Server.Free;
    Host.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestNamedPipeJsonTransport);

end.
