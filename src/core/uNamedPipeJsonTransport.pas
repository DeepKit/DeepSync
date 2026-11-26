unit uNamedPipeJsonTransport;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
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
    FThread: TThread;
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
    class function Call(const APipeName, ARequestJSON: string;
      ATimeoutMs: Cardinal = 2000): string; static;
  end;

implementation

uses
  System.JSON,
  Winapi.AccCtrl,
  Winapi.AclAPI,
  uLogger,
  uOmniIPC;

{$IFNDEF MSWINDOWS}

constructor TNamedPipeJsonServer.Create(const APipeName: string; AOnRequest: TPipeRequestHandler);
begin
  inherited Create;
  FPipeName := APipeName;
  FOnRequest := AOnRequest;
end;

destructor TNamedPipeJsonServer.Destroy;
begin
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
  LastError: Cardinal;
begin
  Result := '';
  SetLength(Buffer, 0);

  repeat
    SetLength(Chunk, 4096);
    if ReadFile(APipe, Chunk[0], Length(Chunk), BytesRead, nil) then
    begin
      if BytesRead = 0 then
        Break;
      SetLength(Buffer, Length(Buffer) + BytesRead);
      Move(Chunk[0], Buffer[Length(Buffer) - BytesRead], BytesRead);
      LastError := ERROR_SUCCESS;
    end
    else
      LastError := GetLastError;
  until LastError <> ERROR_MORE_DATA;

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
  FThread := nil;
  FStopRequested := 0;
end;

destructor TNamedPipeJsonServer.Destroy;
begin
  Stop;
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
          1,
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
begin
  if Assigned(FThread) then
    Exit;

  TInterlocked.Exchange(FStopRequested, 0);
  FThread := TPipeServerThread.Create(Self);
  FThread.Start;
end;

procedure TNamedPipeJsonServer.Stop;
begin
  if not Assigned(FThread) then
    Exit;

  TInterlocked.Exchange(FStopRequested, 1);
  try
    TNamedPipeJsonClient.Call(FPipeName, '{}', 250);
  except
  end;
  FThread.WaitFor;
  FreeAndNil(FThread);
end;

class function TNamedPipeJsonClient.Call(const APipeName, ARequestJSON: string;
  ATimeoutMs: Cardinal): string;
var
  PipeHandle: THandle;
  Mode: Cardinal;
  DeadlineTick: UInt64;
  RemainingMs: Cardinal;
  WaitMs: Cardinal;
  LastErrorCode: Cardinal;
  TotalBytesAvail: Cardinal;
begin
  Result := '';
  PipeHandle := INVALID_HANDLE_VALUE;
  LastErrorCode := ERROR_SUCCESS;
  DeadlineTick := GetTickCount64 + ATimeoutMs;

  while PipeHandle = INVALID_HANDLE_VALUE do
  begin
    if GetTickCount64 >= DeadlineTick then
    begin
      if LastErrorCode = ERROR_SUCCESS then
        LastErrorCode := ERROR_SEM_TIMEOUT;
      RaiseLastOSError(LastErrorCode);
    end;

    RemainingMs := Cardinal(DeadlineTick - GetTickCount64);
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

      if GetTickCount64 >= DeadlineTick then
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
