unit uNamedPipeJsonTransport;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs
  {$IFDEF MSWINDOWS}
  , Winapi.Windows
  {$ENDIF};

type
  TPipeRequestHandler = function(const ARequestJSON: string): string of object;

  TNamedPipeJsonServer = class
  private
    FPipeName: string;
    FOnRequest: TPipeRequestHandler;
    FThreads: TObjectList<TThread>;
    FStopRequested: Integer;
    function IsStopping: Boolean;
    procedure ServerLoop;
  public
    constructor Create(const APipeName: string; AOnRequest: TPipeRequestHandler);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    {$IFDEF MSWINDOWS}
    // WO-002 R1: build / release the explicit DACL attached to CreateNamedPipe.
    // Both methods fail closed; a NULL DACL is never returned.
    class function CreatePipeSecurityDescriptor: PSECURITY_DESCRIPTOR; static;
    class procedure DestroyPipeSecurityDescriptor(
      ASecurityDescriptor: PSECURITY_DESCRIPTOR); static;
    {$ENDIF}
    property PipeName: string read FPipeName;
  end;

  TNamedPipeJsonClient = class
  public
    // 单预算重载：连接与响应各给 ATimeoutMs，便于旧调用点（探活/停服 poke）不改。
    class function Call(const APipeName, ARequestJSON: string;
      ATimeoutMs: Cardinal = 2000): string; overload; static;
    // WO-002 R3.1（修 M3）：连接等待与响应等待拆成独立预算。冷启动时 Agent 还在
    // 建首个实例，连接阶段会持续吃满预算；共享一个截止时刻会让真正发出请求的
    // 那条命令拿到 0 剩余时间而误报超时。
    class function Call(const APipeName, ARequestJSON: string;
      AConnectTimeoutMs, AResponseTimeoutMs: Cardinal): string; overload; static;
  end;

implementation

uses
  System.JSON,
  Winapi.AccCtrl,
  Winapi.AclAPI,
  uLogger,
  uOmniIPC;

const
  // WO-002 R3.1（修 M3）：监听线程数就是并发上限。单实例时一条慢命令会把心跳与
  // 查询全堵在 ConnectNamedPipe 后面；多开 N 个实例让慢命令最多占住一个。
  PIPE_SERVER_INSTANCE_COUNT = 4;
  PIPE_STOP_POKE_TIMEOUT_MS = 250;

{$IFNDEF MSWINDOWS}

constructor TNamedPipeJsonServer.Create(const APipeName: string; AOnRequest: TPipeRequestHandler);
begin
  inherited Create;
  FPipeName := APipeName;
  FOnRequest := AOnRequest;
  FThreads := TObjectList<TThread>.Create(True);
end;

destructor TNamedPipeJsonServer.Destroy;
begin
  Stop;
  FreeAndNil(FThreads);
  inherited;
end;

function TNamedPipeJsonServer.IsStopping: Boolean;
begin
  Result := True;
end;

procedure TNamedPipeJsonServer.ServerLoop;
begin
end;

procedure TNamedPipeJsonServer.Start;
begin
  raise Exception.Create('Named pipes are only supported on Windows in this build');
end;

procedure TNamedPipeJsonServer.Stop;
begin
end;

class function TNamedPipeJsonClient.Call(const APipeName, ARequestJSON: string;
  ATimeoutMs: Cardinal): string;
begin
  raise Exception.Create('Named pipes are only supported on Windows in this build');
end;

class function TNamedPipeJsonClient.Call(const APipeName, ARequestJSON: string;
  AConnectTimeoutMs, AResponseTimeoutMs: Cardinal): string;
begin
  raise Exception.Create('Named pipes are only supported on Windows in this build');
end;

{$ELSE}

type
  PTokenUserRec = ^TOKEN_USER;

function AllocateWellKnownSid(const ASidText: string): PSID;
begin
  Result := nil;
  if not ConvertStringSidToSidW(PWideChar(ASidText), Result) then
    RaiseLastOSError;
end;

class function TNamedPipeJsonServer.CreatePipeSecurityDescriptor: PSECURITY_DESCRIPTOR;
var
  Token: THandle;
  Needed: Cardinal;
  TokenUserBuf: Pointer;
  SystemSid: PSID;
  AdminSid: PSID;
  Entries: array[0..2] of EXPLICIT_ACCESS_W;
  NewAcl: PACL;
  Status: DWORD;
  DaclPresent: BOOL;
  DaclDefaulted: BOOL;
  Dacl: PACL;
begin
  TokenUserBuf := nil;
  SystemSid := nil;
  AdminSid := nil;
  NewAcl := nil;
  Result := nil;
  try
    // Fail closed: if the current user SID or the explicit ACL cannot be
    // built, raise instead of handing CreateNamedPipe a NULL DACL.
    if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, Token) then
      RaiseLastOSError;
    try
      Needed := 0;
      GetTokenInformation(Token, TokenUser, nil, 0, Needed);
      if Needed = 0 then
        RaiseLastOSError;
      GetMem(TokenUserBuf, Needed);
      if not GetTokenInformation(Token, TokenUser, TokenUserBuf, Needed, Needed) then
        RaiseLastOSError;
    finally
      CloseHandle(Token);
    end;

    // SY / BA are future service-mode compatibility only. WD (Everyone) and
    // the Users group are deliberately absent.
    SystemSid := AllocateWellKnownSid('S-1-5-18');
    AdminSid := AllocateWellKnownSid('S-1-5-32-544');

    FillChar(Entries, SizeOf(Entries), 0);
    Entries[0].grfAccessPermissions := GENERIC_ALL;
    Entries[0].grfAccessMode := GRANT_ACCESS;
    Entries[0].grfInheritance := NO_INHERITANCE;
    Entries[0].Trustee.TrusteeForm := TRUSTEE_IS_SID;
    Entries[0].Trustee.TrusteeType := TRUSTEE_IS_USER;
    Entries[0].Trustee.ptstrName := PWChar(PTokenUserRec(TokenUserBuf)^.User.Sid);

    Entries[1].grfAccessPermissions := GENERIC_ALL;
    Entries[1].grfAccessMode := GRANT_ACCESS;
    Entries[1].grfInheritance := NO_INHERITANCE;
    Entries[1].Trustee.TrusteeForm := TRUSTEE_IS_SID;
    Entries[1].Trustee.TrusteeType := TRUSTEE_IS_WELL_KNOWN_GROUP;
    Entries[1].Trustee.ptstrName := PWChar(SystemSid);

    Entries[2].grfAccessPermissions := GENERIC_ALL;
    Entries[2].grfAccessMode := GRANT_ACCESS;
    Entries[2].grfInheritance := NO_INHERITANCE;
    Entries[2].Trustee.TrusteeForm := TRUSTEE_IS_SID;
    Entries[2].Trustee.TrusteeType := TRUSTEE_IS_WELL_KNOWN_GROUP;
    Entries[2].Trustee.ptstrName := PWChar(AdminSid);

    Status := SetEntriesInAclW(Length(Entries), @Entries[0], nil, NewAcl);
    if (Status <> ERROR_SUCCESS) or (NewAcl = nil) then
      raise Exception.CreateFmt('SetEntriesInAclW failed with %d', [Status]);

    Result := PSECURITY_DESCRIPTOR(LocalAlloc(LMEM_FIXED, SizeOf(SECURITY_DESCRIPTOR)));
    if Result = nil then
      RaiseLastOSError;
    FillChar(Result^, SizeOf(SECURITY_DESCRIPTOR), 0);
    if not InitializeSecurityDescriptor(Result, SECURITY_DESCRIPTOR_REVISION) then
      RaiseLastOSError;
    if not SetSecurityDescriptorDacl(Result, True, NewAcl, False) then
      RaiseLastOSError;
    NewAcl := nil; // the descriptor owns the ACL from here on

    DaclPresent := False;
    DaclDefaulted := False;
    Dacl := nil;
    if (not GetSecurityDescriptorDacl(Result, DaclPresent, Dacl, DaclDefaulted))
      or (not DaclPresent) or (not Assigned(Dacl)) then
      raise Exception.Create('Pipe security descriptor has no explicit DACL');
  except
    on E: Exception do
    begin
      Logger.LogError('NamedPipeSecurity',
        'Failed to build explicit pipe DACL (fail-closed): ' + E.Message);
      if Result <> nil then
      begin
        DaclPresent := False;
        DaclDefaulted := False;
        Dacl := nil;
        if GetSecurityDescriptorDacl(Result, DaclPresent, Dacl, DaclDefaulted)
          and Assigned(Dacl) then
          LocalFree(HLOCAL(Dacl));
        LocalFree(HLOCAL(Result));
      end;
      if NewAcl <> nil then
        LocalFree(HLOCAL(NewAcl));
      if SystemSid <> nil then
        LocalFree(HLOCAL(SystemSid));
      if AdminSid <> nil then
        LocalFree(HLOCAL(AdminSid));
      if TokenUserBuf <> nil then
        FreeMem(TokenUserBuf);
      raise;
    end;
  end;

  if SystemSid <> nil then
    LocalFree(HLOCAL(SystemSid));
  if AdminSid <> nil then
    LocalFree(HLOCAL(AdminSid));
  if TokenUserBuf <> nil then
    FreeMem(TokenUserBuf);
end;

class procedure TNamedPipeJsonServer.DestroyPipeSecurityDescriptor(
  ASecurityDescriptor: PSECURITY_DESCRIPTOR);
var
  DaclPresent: BOOL;
  DaclDefaulted: BOOL;
  Dacl: PACL;
begin
  if ASecurityDescriptor = nil then
    Exit;
  DaclPresent := False;
  DaclDefaulted := False;
  Dacl := nil;
  if GetSecurityDescriptorDacl(ASecurityDescriptor, DaclPresent, Dacl,
    DaclDefaulted) and Assigned(Dacl) then
    LocalFree(HLOCAL(Dacl));
  LocalFree(HLOCAL(ASecurityDescriptor));
end;

type
  TPipeServerThread = class(TThread)
  private
    FOwner: TNamedPipeJsonServer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TNamedPipeJsonServer);
  end;

constructor TPipeServerThread.Create(AOwner: TNamedPipeJsonServer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
end;

procedure TPipeServerThread.Execute;
begin
  if not Assigned(FOwner) then
    Exit;
  FOwner.ServerLoop;
end;

function ReadPipeMessage(APipe: THandle): string;
var
  Buffer: TBytes;
  BytesRead: Cardinal;
  Chunk: TBytes;
  OldLen: Integer;
  MoreData: Boolean;
  ReadOk: BOOL;
  LastErr: Cardinal;
begin
  Result := '';
  SetLength(Buffer, 0);
  SetLength(Chunk, 4096);

  // WO-20261204 REWORK: 按 Win32 消息管道的真实读语义处理。
  // 消息大于缓冲区时，第 1 次 ReadFile 返回 FALSE + BytesRead=4096 +
  // GetLastError=ERROR_MORE_DATA，这个首块必须拼进 Buffer；第 2 次返回 TRUE
  // + 余下字节，但 GetLastError 仍残留 234，因此只在 ReadFile=FALSE 分支读
  // 错误码，ReadOk=TRUE 分支直接判定消息读完。
  repeat
    FillChar(Chunk[0], Length(Chunk), 0);
    ReadOk := ReadFile(APipe, Chunk[0], Length(Chunk), BytesRead, nil);
    if ReadOk then
      MoreData := False
    else
    begin
      LastErr := GetLastError;
      if LastErr = ERROR_MORE_DATA then
        MoreData := True
      else if (LastErr = ERROR_BROKEN_PIPE) and (Length(Buffer) = 0) and
              (BytesRead = 0) then
        Exit('')
      else
        RaiseLastOSError(LastErr);
    end;

    if BytesRead > 0 then
    begin
      OldLen := Length(Buffer);
      SetLength(Buffer, OldLen + Integer(BytesRead));
      Move(Chunk[0], Buffer[OldLen], BytesRead);
    end;
  until not MoreData;

  if Length(Buffer) > 0 then
    Result := TEncoding.UTF8.GetString(Buffer);
end;

procedure WritePipeMessage(APipe: THandle; const AMessage: string);
var
  Bytes: TBytes;
  BytesWritten: Cardinal;
begin
  Bytes := TEncoding.UTF8.GetBytes(AMessage);
  if Length(Bytes) = 0 then
    Exit;
  if not WriteFile(APipe, Bytes[0], Length(Bytes), BytesWritten, nil) then
    RaiseLastOSError;
end;

function ExtractRequestID(const ARequestJSON: string): string;
var
  RequestObj: TJSONObject;
begin
  Result := '';
  RequestObj := nil;
  if not TOmniIPC.TryParseObject(ARequestJSON, RequestObj) then
    Exit;
  try
    Result := TOmniIPC.GetString(RequestObj, 'requestId', '');
  finally
    RequestObj.Free;
  end;
end;

function BuildPipeErrorResponse(const ARequestJSON, AErrorMessage: string): string;
begin
  Result := TOmniIPC.BuildResponse(ExtractRequestID(ARequestJSON), False, nil,
    AErrorMessage);
end;

constructor TNamedPipeJsonServer.Create(const APipeName: string; AOnRequest: TPipeRequestHandler);
begin
  inherited Create;
  FPipeName := APipeName;
  FOnRequest := AOnRequest;
  FThreads := TObjectList<TThread>.Create(True);
  FStopRequested := 0;
end;

destructor TNamedPipeJsonServer.Destroy;
begin
  Stop;
  FreeAndNil(FThreads);
  inherited;
end;

function TNamedPipeJsonServer.IsStopping: Boolean;
begin
  Result := TInterlocked.CompareExchange(FStopRequested, 0, 0) <> 0;
end;

procedure TNamedPipeJsonServer.ServerLoop;
var
  PipeHandle: THandle;
  Connected: Boolean;
  RequestJSON: string;
  ResponseJSON: string;
  SecurityDescriptor: PSECURITY_DESCRIPTOR;
  SecurityAttributes: SECURITY_ATTRIBUTES;
begin
  while not IsStopping do
  begin
    try
      SecurityDescriptor := TNamedPipeJsonServer.CreatePipeSecurityDescriptor;
      try
        FillChar(SecurityAttributes, SizeOf(SecurityAttributes), 0);
        SecurityAttributes.nLength := SizeOf(SecurityAttributes);
        SecurityAttributes.lpSecurityDescriptor := SecurityDescriptor;
        SecurityAttributes.bInheritHandle := False;

        PipeHandle := CreateNamedPipe(
          PChar(FPipeName),
          PIPE_ACCESS_DUPLEX,
          PIPE_TYPE_MESSAGE or PIPE_READMODE_MESSAGE or PIPE_WAIT,
          PIPE_SERVER_INSTANCE_COUNT,
          64 * 1024,
          64 * 1024,
          500,
          @SecurityAttributes);

        if PipeHandle = INVALID_HANDLE_VALUE then
          RaiseLastOSError;
      finally
        // CreateNamedPipe copies the descriptor; it is safe to release now.
        TNamedPipeJsonServer.DestroyPipeSecurityDescriptor(SecurityDescriptor);
      end;

      try
        Connected := ConnectNamedPipe(PipeHandle, nil) or (GetLastError = ERROR_PIPE_CONNECTED);
        if not Connected then
          Continue;

        // Stop() 靠反复连接来放行阻塞在 ConnectNamedPipe 的监听线程；这类 poke
        // 不该真的进业务处理器。
        if IsStopping then
          Continue;

        RequestJSON := ReadPipeMessage(PipeHandle);
        if RequestJSON <> '' then
        begin
          try
            if Assigned(FOnRequest) then
              ResponseJSON := FOnRequest(RequestJSON)
            else
              ResponseJSON := BuildPipeErrorResponse(RequestJSON, 'No handler');
          except
            on E: Exception do
              ResponseJSON := BuildPipeErrorResponse(RequestJSON, E.Message);
          end;

          if ResponseJSON <> '' then
            WritePipeMessage(PipeHandle, ResponseJSON);
        end;
      finally
        FlushFileBuffers(PipeHandle);
        DisconnectNamedPipe(PipeHandle);
        CloseHandle(PipeHandle);
      end;
    except
      on E: Exception do
      begin
        if not IsStopping then
          Logger.LogError('NamedPipeJsonTransport', E.Message);
        if IsStopping then
          Break;
        Sleep(25);
      end;
    end;
  end;
end;

procedure TNamedPipeJsonServer.Start;
var
  I: Integer;
  Thread: TThread;
begin
  if FThreads.Count > 0 then
    Exit;

  TInterlocked.Exchange(FStopRequested, 0);
  for I := 0 to PIPE_SERVER_INSTANCE_COUNT - 1 do
  begin
    Thread := TPipeServerThread.Create(Self);
    FThreads.Add(Thread);
    Thread.Start;
  end;
end;

procedure TNamedPipeJsonServer.Stop;
var
  I: Integer;
  AllFinished: Boolean;
  PokeBudget: Integer;
begin
  if FThreads.Count = 0 then
    Exit;

  TInterlocked.Exchange(FStopRequested, 1);
  // ConnectNamedPipe 没有超时参数，每个监听线程都阻塞在那里，而一次客户端连接
  // 只能放行一个（它随即看到 IsStopping 并退出），所以必须按实例数逐条 poke。
  // 正在执行处理器的线程不阻塞在 ConnectNamedPipe，它们会在处理器返回后自行
  // 退出，由末尾的 WaitFor 收尾。
  PokeBudget := FThreads.Count * 2 + 2;
  while PokeBudget > 0 do
  begin
    AllFinished := True;
    for I := 0 to FThreads.Count - 1 do
      if not FThreads[I].Finished then
        AllFinished := False;
    if AllFinished then
      Break;

    try
      TNamedPipeJsonClient.Call(FPipeName, '{}', PIPE_STOP_POKE_TIMEOUT_MS,
        PIPE_STOP_POKE_TIMEOUT_MS);
    except
    end;
    Dec(PokeBudget);
  end;

  for I := 0 to FThreads.Count - 1 do
    FThreads[I].WaitFor;
  FThreads.Clear;
end;

class function TNamedPipeJsonClient.Call(const APipeName, ARequestJSON: string;
  ATimeoutMs: Cardinal): string;
begin
  Result := Call(APipeName, ARequestJSON, ATimeoutMs, ATimeoutMs);
end;

class function TNamedPipeJsonClient.Call(const APipeName, ARequestJSON: string;
  AConnectTimeoutMs, AResponseTimeoutMs: Cardinal): string;
var
  PipeHandle: THandle;
  Mode: Cardinal;
  ConnectDeadlineTick: UInt64;
  ResponseDeadlineTick: UInt64;
  RemainingMs: Cardinal;
  WaitMs: Cardinal;
  LastErrorCode: Cardinal;
  TotalBytesAvail: Cardinal;
begin
  Result := '';
  PipeHandle := INVALID_HANDLE_VALUE;
  LastErrorCode := ERROR_SUCCESS;
  ConnectDeadlineTick := GetTickCount64 + AConnectTimeoutMs;

  while PipeHandle = INVALID_HANDLE_VALUE do
  begin
    if GetTickCount64 >= ConnectDeadlineTick then
    begin
      if LastErrorCode = ERROR_SUCCESS then
        LastErrorCode := ERROR_SEM_TIMEOUT;
      RaiseLastOSError(LastErrorCode);
    end;

    RemainingMs := Cardinal(ConnectDeadlineTick - GetTickCount64);
    if RemainingMs > 50 then
      WaitMs := 50
    else if RemainingMs = 0 then
      WaitMs := 1
    else
      WaitMs := RemainingMs;

    if WaitNamedPipe(PChar(APipeName), WaitMs) then
    begin
      PipeHandle := CreateFile(
        PChar(APipeName),
        GENERIC_READ or GENERIC_WRITE,
        0,
        nil,
        OPEN_EXISTING,
        0,
        0);
      if PipeHandle <> INVALID_HANDLE_VALUE then
        Break;

      LastErrorCode := GetLastError;
      if (LastErrorCode <> ERROR_FILE_NOT_FOUND) and
         (LastErrorCode <> ERROR_PIPE_BUSY) then
        RaiseLastOSError(LastErrorCode);
    end
    else
    begin
      LastErrorCode := GetLastError;
      if (LastErrorCode <> ERROR_FILE_NOT_FOUND) and
         (LastErrorCode <> ERROR_SEM_TIMEOUT) and
         (LastErrorCode <> ERROR_PIPE_BUSY) then
        RaiseLastOSError(LastErrorCode);
    end;

    Sleep(10);
  end;

  try
    Mode := PIPE_READMODE_MESSAGE;
    if not SetNamedPipeHandleState(PipeHandle, Mode, nil, nil) then
      RaiseLastOSError;

    WritePipeMessage(PipeHandle, ARequestJSON);

    // 响应预算从连接成功那一刻起算：连接阶段已经花掉的时间不再从这里扣。
    ResponseDeadlineTick := GetTickCount64 + AResponseTimeoutMs;

    // Avoid blocking forever when the server accepted the request but the
    // handler stalls before writing a response.
    while True do
    begin
      if PeekNamedPipe(PipeHandle, nil, 0, nil, @TotalBytesAvail, nil) then
      begin
        if TotalBytesAvail > 0 then
          Break;
      end
      else
      begin
        LastErrorCode := GetLastError;
        if LastErrorCode <> ERROR_MORE_DATA then
          RaiseLastOSError(LastErrorCode);
      end;

      if GetTickCount64 >= ResponseDeadlineTick then
        RaiseLastOSError(ERROR_SEM_TIMEOUT);

      Sleep(10);
    end;

    Result := ReadPipeMessage(PipeHandle);
  finally
    CloseHandle(PipeHandle);
  end;
end;

{$ENDIF}

end.
