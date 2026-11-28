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

    // WO-002 R3.1（修 M3）：一条慢命令不得堵住并发的第二条命令。
    [Test]
    procedure SlowRequestDoesNotBlockConcurrentRequest;

    [Test]
    procedure ServerSecurityDescriptorUsesExplicitCurrentUserAcl;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.JSON,
  Winapi.Windows,
  uOmniIPC,
  uNamedPipeJsonTransport;

type
  PTokenUserInfoRec = ^TOKEN_USER;

  // Delphi 13.1 RTL does not expose ACCESS_ALLOWED_ACE; this mirrors the
  // documented Win32 layout so the test can inspect the explicit pipe DACL.
  TAccessAllowedAce = packed record
    AceType: Byte;
    AceFlags: Byte;
    AceSize: Word;
    AccessMask: Cardinal;
    SidStart: Cardinal;
  end;
  PAccessAllowedAce = ^TAccessAllowedAce;

const
  // ACE 继承标志的 SDK 值。Winapi.Windows 不导出这几个名字，本用例只用来断言
  // "没有继承标志"，直接写常量比引一个额外单元更清楚。
  ACE_INHERITANCE_FLAGS = $0B;  // OBJECT_INHERIT_ACE | CONTAINER_INHERIT_ACE | INHERIT_ONLY_ACE

type
  TPipeHandlerHost = class
  private
    FRaiseOnFirstCall: Boolean;
    FSlowEntered: TEvent;
    function BuildResponse(const ARequestJSON, AReply: string): string;
  public
    constructor Create;
    destructor Destroy; override;
    function Echo(const ARequestJSON: string): string;
    function RaiseOnceThenReply(const ARequestJSON: string): string;
    function DelayEcho(const ARequestJSON: string): string;
    property RaiseOnFirstCall: Boolean read FRaiseOnFirstCall write FRaiseOnFirstCall;
    // 慢路径真正进入工作体时才置位，让用例能确定"慢命令已占住一个实例"。
    property SlowEntered: TEvent read FSlowEntered;
  end;

function AceSidText(AAce: Pointer): string;
var
  SidText: PWChar;
begin
  SidText := nil;
  if not ConvertSidToStringSid(@PAccessAllowedAce(AAce)^.SidStart, SidText) then
    RaiseLastOSError;
  try
    Result := string(SidText);
  finally
    LocalFree(HLOCAL(SidText));
  end;
end;

function BuildTestPipeName(const ASuffix: string): string;
begin
  Result := Format('\\.\pipe\DeepSync.Tests.NamedPipe.%d.%s.%d',
    [GetCurrentProcessId, ASuffix, Cardinal(GetTickCount64 mod High(Cardinal))]);
end;

function ParseResponseOrFail(const AResponseJSON, AContext: string): TJSONObject;
begin
  if not TOmniIPC.TryParseObject(AResponseJSON, Result) then
    raise Exception.CreateFmt('Invalid JSON response for %s: %s',
      [AContext, AResponseJSON]);
end;

constructor TPipeHandlerHost.Create;
begin
  inherited Create;
  FSlowEntered := TEvent.Create(nil, True, False, '');
end;

destructor TPipeHandlerHost.Destroy;
begin
  FSlowEntered.Free;
  inherited;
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

const
  SLOW_HANDLER_SLEEP_MS = 1200;

function TPipeHandlerHost.DelayEcho(const ARequestJSON: string): string;
var
  RequestObj: TJSONObject;
  Action: string;
begin
  Action := '';
  RequestObj := nil;
  if TOmniIPC.TryParseObject(ARequestJSON, RequestObj) then
  try
    Action := TOmniIPC.GetString(RequestObj, 'action', '');
  finally
    RequestObj.Free;
  end;

  // action 里带 slow 就走慢路径，模拟一次真实的慢命令占住实例。
  if Pos('slow', Action) > 0 then
  begin
    FSlowEntered.SetEvent;
    Sleep(SLOW_HANDLER_SLEEP_MS);
  end;

  Result := BuildResponse(ARequestJSON, 'ok');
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

procedure TTestNamedPipeJsonTransport.SlowRequestDoesNotBlockConcurrentRequest;
var
  PipeName: string;
  Host: TPipeHandlerHost;
  Server: TNamedPipeJsonServer;
  SlowThread: TThread;
  SlowResponse: string;
  Response: TJSONObject;
  FastStartTick: UInt64;
  FastElapsedMs: UInt64;
begin
  // 单实例管道下，慢命令会让后续请求全部卡在 ConnectNamedPipe 上；多实例后
  // 快命令应能在慢命令仍在执行时立刻拿到响应。
  PipeName := BuildTestPipeName('concurrent');
  Host := TPipeHandlerHost.Create;
  Server := TNamedPipeJsonServer.Create(PipeName, Host.DelayEcho);
  SlowThread := nil;
  try
    Server.Start;

    SlowThread := TThread.CreateAnonymousThread(
      procedure
      begin
        try
          SlowResponse := TNamedPipeJsonClient.Call(PipeName,
            TOmniIPC.BuildRequest('test.slow'), 6000);
        except
          SlowResponse := '';
        end;
      end);
    // CreateAnonymousThread 默认 FreeOnTerminate=True，线程退出即自毁；这里由
    // 用例自己 WaitFor 后再释放，否则 Free 会二次释放同一对象。
    SlowThread.FreeOnTerminate := False;
    SlowThread.Start;

    Assert.AreEqual(TWaitResult.wrSignaled,
      Host.SlowEntered.WaitFor(3000),
      'Slow handler should be reached before the fast request is issued');

    FastStartTick := GetTickCount64;
    Response := ParseResponseOrFail(
      TNamedPipeJsonClient.Call(PipeName, TOmniIPC.BuildRequest('test.fast'), 3000),
      'concurrent-fast');
    FastElapsedMs := GetTickCount64 - FastStartTick;
    try
      Assert.IsTrue(Response.GetValue<Boolean>('success', False),
        'Fast request should succeed while a slow request is still running');
      Assert.IsTrue(FastElapsedMs < SLOW_HANDLER_SLEEP_MS,
        Format('Fast request took %dms; it should not wait for the %dms slow handler',
          [FastElapsedMs, SLOW_HANDLER_SLEEP_MS]));
    finally
      Response.Free;
    end;

    SlowThread.WaitFor;
    SlowThread.Free;
    SlowThread := nil;
    Assert.IsTrue(SlowResponse <> '', 'Slow request should still complete with a response');
  finally
    SlowThread.Free;
    Server.Free;
    Host.Free;
  end;
end;

procedure TTestNamedPipeJsonTransport.ServerSecurityDescriptorUsesExplicitCurrentUserAcl;
var
  SecurityDescriptor: PSECURITY_DESCRIPTOR;
  DaclPresent: BOOL;
  DaclDefaulted: BOOL;
  Dacl: PACL;
  Token: THandle;
  Needed: Cardinal;
  TokenUserInfo: PTokenUserInfoRec;
  SidString: PWChar;
  CurrentUserSid: string;
  Ace: Pointer;
  AceSid: string;
  AceCount: Integer;
  FoundCurrentUser: Boolean;
  FoundSystem: Boolean;
  FoundAdministrators: Boolean;
  I: Integer;
begin
  // WO-002 R1: a NULL DACL grants Everyone full control. The pipe server must
  // build an explicit DACL restricted to the current user (plus SY / BA).
  SecurityDescriptor := TNamedPipeJsonServer.CreatePipeSecurityDescriptor;
  try
    Assert.IsNotNull(SecurityDescriptor,
      'Pipe security descriptor should be created');
    Assert.IsTrue(IsValidSecurityDescriptor(SecurityDescriptor),
      'Pipe security descriptor should be structurally valid');

    DaclPresent := False;
    DaclDefaulted := False;
    Dacl := nil;
    Assert.IsTrue(GetSecurityDescriptorDacl(SecurityDescriptor, DaclPresent,
      Dacl, DaclDefaulted), 'Pipe DACL should be readable');
    Assert.IsTrue(DaclPresent, 'Pipe DACL must be present');
    Assert.IsNotNull(Dacl, 'Pipe DACL must be explicit (NULL DACL is forbidden)');

    Assert.IsTrue(OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, Token),
      'Current process token should be queryable');
    try
      Needed := 0;
      GetTokenInformation(Token, TokenUser, nil, 0, Needed);
      Assert.IsTrue(Needed > 0, 'Token user information size should be positive');
      GetMem(TokenUserInfo, Needed);
      try
        Assert.IsTrue(GetTokenInformation(Token, TokenUser, TokenUserInfo, Needed, Needed),
          'Current user SID should be readable');
        SidString := nil;
        Assert.IsTrue(ConvertSidToStringSid(TokenUserInfo^.User.Sid, SidString),
          'Current user SID should be convertible to text');
        try
          CurrentUserSid := string(SidString);
        finally
          LocalFree(HLOCAL(SidString));
        end;
      finally
        FreeMem(TokenUserInfo);
      end;
    finally
      CloseHandle(Token);
    end;

    AceCount := 0;
    FoundCurrentUser := False;
    FoundSystem := False;
    FoundAdministrators := False;
    for I := 0 to 15 do
    begin
      Ace := nil;
      if not GetAce(Dacl, I, Ace) then
        Break;
      Assert.AreEqual(0, Integer(PAccessAllowedAce(Ace)^.AceType),
        'Pipe DACL should only contain ACCESS_ALLOWED ACEs');
      AceSid := AceSidText(Ace);
      // WO-002 R1 返工：只有"受托人是当前用户"不够，掩码也得对。掩码为 0 的
      // ACE 同样能通过受托人检查，却等于没授权；这里逐条钉住 GENERIC_ALL。
      Assert.AreEqual(DWORD(GENERIC_ALL), PAccessAllowedAce(Ace)^.AccessMask,
        'Pipe DACL must grant GENERIC_ALL to ' + AceSid);
      Assert.AreEqual(0, Integer(PAccessAllowedAce(Ace)^.AceFlags and
        ACE_INHERITANCE_FLAGS),
        'Pipe DACL ACEs must not carry inheritance flags: ' + AceSid);
      if AceSid = CurrentUserSid then
        FoundCurrentUser := True
      else if AceSid = 'S-1-5-18' then
        FoundSystem := True
      else if AceSid = 'S-1-5-32-544' then
        FoundAdministrators := True
      else
        raise Exception.Create('Unexpected pipe DACL trustee: ' + AceSid);
      Inc(AceCount);
    end;

    Assert.AreEqual(3, AceCount,
      'Pipe DACL should contain exactly current-user/SY/BA grants');
    Assert.IsTrue(FoundCurrentUser,
      'Pipe DACL should grant access to the current user SID: ' + CurrentUserSid);
    Assert.IsTrue(FoundSystem, 'Pipe DACL should include SY for service mode');
    Assert.IsTrue(FoundAdministrators,
      'Pipe DACL should include BA for service mode');
  finally
    TNamedPipeJsonServer.DestroyPipeSecurityDescriptor(SecurityDescriptor);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestNamedPipeJsonTransport);

end.
