unit uScreenAgentHost;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  FMX.Graphics,
  uScreenCapture,
  uSyncthingAPI,
  uSyncScreenShare,
  uScreenViewerRuntime,
  uOmniIPC,
  uNamedPipeJsonTransport;

type
  TScreenAgentHost = class;

  TScreenBroadcastConfig = record
    Port: Word;
    FrameRate: Integer;
    JPEGQuality: Integer;
    AudioEnabled: Boolean;
    CursorEnabled: Boolean;
    CaptureSourceType: string;
    CaptureSourceValue: NativeInt;
  end;

  TScreenAgentEventItem = record
    Sequence: Int64;
    EventName: string;
    Message: string;
    LoggedAt: TDateTime;
  end;

  TScreenViewerSession = class
  private
    FOwner: TScreenAgentHost;
    FLock: TCriticalSection;
    FRuntime: TScreenViewerRuntime;
    FDeviceID: string;
    FPort: Word;
    FRunning: Boolean;
    FConnected: Boolean;
    FCurrentFPS: Double;
    FCurrentBitrate: Integer;
    FLastError: string;
    FFrameSequence: Int64;
    FCursorSequence: Int64;
    FFrameWidth: Integer;
    FFrameHeight: Integer;
    FFrameBase64: string;
    FCursors: TDictionary<string, TScreenShareCursorInfo>;
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleState(Sender: TObject; Connected: Boolean);
    procedure HandleStats(Sender: TObject; FPS: Single; Bitrate: Integer; Latency: Integer);
    procedure HandleFrame(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
    procedure HandleCursor(Sender: TObject; const Info: TScreenShareCursorInfo);
    procedure ClearVisualState;
  public
    constructor Create(AOwner: TScreenAgentHost; AAPI: TSyncthingAPI;
      const ADeviceID: string; APort: Word);
    destructor Destroy; override;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function BuildStatusPayload: TJSONObject;
    function BuildFramePayload(ASinceFrameSequence, ASinceCursorSequence: Int64): TJSONObject;
    property DeviceID: string read FDeviceID;
    property Port: Word read FPort;
  end;

  TScreenAgentHost = class
  private
    FCommandServer: TNamedPipeJsonServer;
    FStopRequested: Boolean;
    FSyncthingAPI: TSyncthingAPI;
    FBroadcast: TSyncScreenShare;
    FViewerSessions: TObjectDictionary<string, TScreenViewerSession>;
    FStateLock: TCriticalSection;
    FBroadcastConfig: TScreenBroadcastConfig;
    FBroadcastRunning: Boolean;
    FBroadcastConnected: Boolean;
    FBroadcastCurrentFPS: Double;
    FBroadcastCurrentBitrate: Integer;
    FBroadcastLastError: string;
    FEventLock: TCriticalSection;
    FEventItems: TList<TScreenAgentEventItem>;
    FNextEventSequence: Int64;
    procedure ResetBroadcastState;
    procedure AddEvent(const AEventName, AMessage: string);
    procedure AddViewerEvent(const AEventName, ADeviceID, AMessage: string);
    function EnsureLocalSyncthingAPI(out AError: string): Boolean;
    procedure ApplyBroadcastConfig(APayload: TJSONObject);
    procedure ApplyBroadcastConfigToRuntime;
    function BuildBroadcastStatusPayload: TJSONObject;
    function BuildDefaultViewerStatusPayload(const ADeviceID: string = '';
      APort: Word = 9528; const ALastError: string = ''): TJSONObject;
    function BuildViewerStatusPayload(const ADeviceID: string = ''): TJSONObject;
    function BuildViewerFramePayload(const ADeviceID: string;
      ASinceFrameSequence, ASinceCursorSequence: Int64): TJSONObject;
    function BuildEventPollPayload(ASinceSequence: Int64): TJSONObject;
    function FindViewerSession(const ADeviceID: string): TScreenViewerSession;
    function FindFirstViewerSession: TScreenViewerSession;
    function ResolveViewerSession(const ADeviceID: string): TScreenViewerSession;
    procedure StopBroadcastRuntime;
    procedure StopViewerRuntime(const ADeviceID: string = '');
    procedure HandleScreenShareLog(Sender: TObject; const Msg: string);
    procedure HandleScreenShareState(Sender: TObject; Connected: Boolean);
    procedure HandleScreenShareStats(Sender: TObject; FPS: Single; Bitrate: Integer;
      Latency: Integer);
    function HandleCommand(const ARequestJSON: string): string;
    function BuildInfoPayload: TJSONObject;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    property StopRequested: Boolean read FStopRequested;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.Classes,
  System.DateUtils,
  System.Math,
  System.NetEncoding;

function NormalizeViewerSessionKey(const ADeviceID: string): string;
begin
  Result := LowerCase(Trim(ADeviceID));
end;

constructor TScreenViewerSession.Create(AOwner: TScreenAgentHost; AAPI: TSyncthingAPI;
  const ADeviceID: string; APort: Word);
begin
  inherited Create;
  FOwner := AOwner;
  FLock := TCriticalSection.Create;
  FRuntime := TScreenViewerRuntime.Create;
  FRuntime.SetSyncthingAPI(AAPI);
  FRuntime.OnLog := HandleLog;
  FRuntime.OnState := HandleState;
  FRuntime.OnStats := HandleStats;
  FRuntime.OnFrame := HandleFrame;
  FRuntime.OnCursor := HandleCursor;
  FDeviceID := ADeviceID;
  FPort := APort;
  FRunning := False;
  FConnected := False;
  FCurrentFPS := 0;
  FCurrentBitrate := 0;
  FLastError := '';
  FFrameSequence := 0;
  FCursorSequence := 0;
  FFrameWidth := 0;
  FFrameHeight := 0;
  FFrameBase64 := '';
  FCursors := TDictionary<string, TScreenShareCursorInfo>.Create;
end;

destructor TScreenViewerSession.Destroy;
begin
  Disconnect;
  FreeAndNil(FCursors);
  FreeAndNil(FRuntime);
  FreeAndNil(FLock);
  inherited;
end;

procedure TScreenViewerSession.ClearVisualState;
begin
  FFrameWidth := 0;
  FFrameHeight := 0;
  FFrameBase64 := '';
  FCursors.Clear;
  Inc(FCursorSequence);
end;

function TScreenViewerSession.Connect(out AError: string): Boolean;
begin
  AError := '';
  Result := FRuntime.ConnectToDevice(FDeviceID, FPort, AError);

  FLock.Acquire;
  try
    FRunning := Result;
    if Result then
      FLastError := ''
    else
      FLastError := AError;
  finally
    FLock.Release;
  end;
end;

procedure TScreenViewerSession.Disconnect;
begin
  if Assigned(FRuntime) then
    FRuntime.Disconnect;

  FLock.Acquire;
  try
    FRunning := False;
    FConnected := False;
    FCurrentFPS := 0;
    FCurrentBitrate := 0;
    ClearVisualState;
  finally
    FLock.Release;
  end;
end;

procedure TScreenViewerSession.HandleLog(Sender: TObject; const Msg: string);
begin
  FLock.Acquire;
  try
    FLastError := Msg;
  finally
    FLock.Release;
  end;
  if Assigned(FOwner) then
    FOwner.AddViewerEvent('viewer.log', FDeviceID, Msg);
end;

procedure TScreenViewerSession.HandleState(Sender: TObject; Connected: Boolean);
begin
  FLock.Acquire;
  try
    FConnected := Connected;
    FRunning := Assigned(FRuntime);
    if Connected then
      FLastError := ''
    else
      ClearVisualState;
  finally
    FLock.Release;
  end;

  if Assigned(FOwner) then
    if Connected then
      FOwner.AddViewerEvent('viewer.state', FDeviceID, 'connected')
    else
      FOwner.AddViewerEvent('viewer.state', FDeviceID, 'disconnected');
end;

procedure TScreenViewerSession.HandleStats(Sender: TObject; FPS: Single;
  Bitrate: Integer; Latency: Integer);
begin
  FLock.Acquire;
  try
    FCurrentFPS := FPS;
    FCurrentBitrate := Bitrate;
  finally
    FLock.Release;
  end;
end;

procedure TScreenViewerSession.HandleFrame(Sender: TObject; ABitmap: FMX.Graphics.TBitmap);
var
  Stream: TMemoryStream;
  Bytes: TBytes;
  Encoded: string;
begin
  if not Assigned(ABitmap) then
    Exit;

  Stream := TMemoryStream.Create;
  try
    ABitmap.SaveToStream(Stream);
    SetLength(Bytes, Stream.Size);
    if Stream.Size > 0 then
      Move(PByte(Stream.Memory)^, Bytes[0], Stream.Size);
    Encoded := TNetEncoding.Base64.EncodeBytesToString(Bytes);
  finally
    Stream.Free;
  end;

  FLock.Acquire;
  try
    Inc(FFrameSequence);
    FFrameWidth := ABitmap.Width;
    FFrameHeight := ABitmap.Height;
    FFrameBase64 := Encoded;
  finally
    FLock.Release;
  end;
end;

procedure TScreenViewerSession.HandleCursor(Sender: TObject;
  const Info: TScreenShareCursorInfo);
begin
  FLock.Acquire;
  try
    FCursors.AddOrSetValue(Info.DeviceID, Info);
    Inc(FCursorSequence);
  finally
    FLock.Release;
  end;
end;

function TScreenViewerSession.BuildStatusPayload: TJSONObject;
begin
  Result := TJSONObject.Create;
  FLock.Acquire;
  try
    Result.AddPair('running', TJSONBool.Create(FRunning));
    Result.AddPair('connected', TJSONBool.Create(FConnected));
    Result.AddPair('deviceId', FDeviceID);
    Result.AddPair('port', TJSONNumber.Create(FPort));
    Result.AddPair('currentFps', TJSONNumber.Create(FCurrentFPS));
    Result.AddPair('currentBitrate', TJSONNumber.Create(FCurrentBitrate));
    Result.AddPair('lastError', FLastError);
  finally
    FLock.Release;
  end;
end;

function TScreenViewerSession.BuildFramePayload(ASinceFrameSequence,
  ASinceCursorSequence: Int64): TJSONObject;
var
  CursorItems: TJSONArray;
  CursorInfo: TScreenShareCursorInfo;
  Entry: TJSONObject;
begin
  Result := TJSONObject.Create;
  CursorItems := TJSONArray.Create;
  Result.AddPair('cursors', CursorItems);

  FLock.Acquire;
  try
    Result.AddPair('running', TJSONBool.Create(FRunning));
    Result.AddPair('connected', TJSONBool.Create(FConnected));
    Result.AddPair('deviceId', FDeviceID);
    Result.AddPair('port', TJSONNumber.Create(FPort));
    Result.AddPair('frameSequence', TJSONNumber.Create(FFrameSequence));
    Result.AddPair('cursorSequence', TJSONNumber.Create(FCursorSequence));
    Result.AddPair('width', TJSONNumber.Create(FFrameWidth));
    Result.AddPair('height', TJSONNumber.Create(FFrameHeight));
    Result.AddPair('lastError', FLastError);

    if (ASinceFrameSequence < FFrameSequence) and (FFrameBase64 <> '') then
    begin
      Result.AddPair('hasFrame', TJSONBool.Create(True));
      Result.AddPair('imageBase64', FFrameBase64);
    end
    else
    begin
      Result.AddPair('hasFrame', TJSONBool.Create(False));
      Result.AddPair('imageBase64', '');
    end;

    if ASinceCursorSequence < FCursorSequence then
      for CursorInfo in FCursors.Values do
      begin
        Entry := TJSONObject.Create;
        Entry.AddPair('deviceId', CursorInfo.DeviceID);
        Entry.AddPair('nickname', CursorInfo.Nickname);
        Entry.AddPair('xNorm', TJSONNumber.Create(CursorInfo.XNorm));
        Entry.AddPair('yNorm', TJSONNumber.Create(CursorInfo.YNorm));
        CursorItems.AddElement(Entry);
      end;
  finally
    FLock.Release;
  end;
end;

constructor TScreenAgentHost.Create;
begin
  inherited Create;
  FStopRequested := False;
  FSyncthingAPI := nil;
  FBroadcast := nil;
  FViewerSessions := TObjectDictionary<string, TScreenViewerSession>.Create([doOwnsValues]);
  FStateLock := TCriticalSection.Create;
  FEventLock := TCriticalSection.Create;
  FEventItems := TList<TScreenAgentEventItem>.Create;
  FNextEventSequence := 1;
  ResetBroadcastState;
  FBroadcastConfig.Port := 9528;
  FBroadcastConfig.FrameRate := 15;
  FBroadcastConfig.JPEGQuality := 60;
  FBroadcastConfig.AudioEnabled := False;
  FBroadcastConfig.CursorEnabled := True;
  FBroadcastConfig.CaptureSourceType := 'fullscreen';
  FBroadcastConfig.CaptureSourceValue := 0;
  FCommandServer := TNamedPipeJsonServer.Create(OMNI_PIPE_SCREEN_COMMAND, HandleCommand);
end;

destructor TScreenAgentHost.Destroy;
begin
  Stop;
  StopBroadcastRuntime;
  StopViewerRuntime;
  FreeAndNil(FSyncthingAPI);
  FreeAndNil(FViewerSessions);
  FreeAndNil(FEventItems);
  FreeAndNil(FEventLock);
  FreeAndNil(FStateLock);
  FreeAndNil(FCommandServer);
  inherited;
end;

procedure TScreenAgentHost.Start;
begin
  FStopRequested := False;
  FCommandServer.Start;
end;

procedure TScreenAgentHost.Stop;
begin
  if Assigned(FCommandServer) then
    FCommandServer.Stop;
end;

procedure TScreenAgentHost.ResetBroadcastState;
begin
  FStateLock.Acquire;
  try
    FBroadcastRunning := False;
    FBroadcastConnected := False;
    FBroadcastCurrentFPS := 0;
    FBroadcastCurrentBitrate := 0;
    FBroadcastLastError := '';
  finally
    FStateLock.Release;
  end;
end;

procedure TScreenAgentHost.AddEvent(const AEventName, AMessage: string);
var
  Item: TScreenAgentEventItem;
begin
  FEventLock.Acquire;
  try
    Item.Sequence := FNextEventSequence;
    Inc(FNextEventSequence);
    Item.EventName := AEventName;
    Item.Message := AMessage;
    Item.LoggedAt := Now;
    FEventItems.Add(Item);
    while FEventItems.Count > 200 do
      FEventItems.Delete(0);
  finally
    FEventLock.Release;
  end;
end;

procedure TScreenAgentHost.AddViewerEvent(const AEventName, ADeviceID,
  AMessage: string);
var
  EventName: string;
begin
  EventName := AEventName;
  if Trim(ADeviceID) <> '' then
    EventName := EventName + ':' + ADeviceID;
  AddEvent(EventName, AMessage);
end;

function TScreenAgentHost.EnsureLocalSyncthingAPI(out AError: string): Boolean;
begin
  Result := False;
  AError := '';

  if not Assigned(FSyncthingAPI) then
  begin
    FSyncthingAPI := TSyncthingAPI.Create;
    FSyncthingAPI.AutoStartEventListener := False;
  end;

  try
    if FSyncthingAPI.Connected and FSyncthingAPI.IsRunning then
      Exit(True);

    if FSyncthingAPI.Connected then
      FSyncthingAPI.Disconnect;

    FSyncthingAPI.LoadApiKey;
    Result := FSyncthingAPI.Connect;
    if not Result then
      AError := Trim(FSyncthingAPI.LastError);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

procedure TScreenAgentHost.ApplyBroadcastConfig(APayload: TJSONObject);
var
  SourceType: string;
  IntegerValue: Integer;
  IntValue: Int64;
begin
  if not Assigned(APayload) then
    Exit;

  if APayload.TryGetValue<Integer>('port', IntegerValue) then
    FBroadcastConfig.Port := Word(EnsureRange(IntegerValue, 1, High(Word)));
  if APayload.TryGetValue<Integer>('frameRate', IntegerValue) then
    FBroadcastConfig.FrameRate := EnsureRange(IntegerValue, 1, 60);
  if APayload.TryGetValue<Integer>('jpegQuality', IntegerValue) then
    FBroadcastConfig.JPEGQuality := EnsureRange(IntegerValue, 10, 100);

  if APayload.GetValue('audioEnabled') <> nil then
    FBroadcastConfig.AudioEnabled := APayload.GetValue<Boolean>('audioEnabled', False);
  if APayload.GetValue('cursorEnabled') <> nil then
    FBroadcastConfig.CursorEnabled := APayload.GetValue<Boolean>('cursorEnabled', True);

  SourceType := Trim(TOmniIPC.GetString(APayload, 'captureSourceType', ''));
  if SourceType <> '' then
    FBroadcastConfig.CaptureSourceType := LowerCase(SourceType);

  if APayload.TryGetValue<Int64>('captureSourceValue', IntValue) then
    FBroadcastConfig.CaptureSourceValue := NativeInt(IntValue);
end;

procedure TScreenAgentHost.ApplyBroadcastConfigToRuntime;
begin
  if not Assigned(FBroadcast) then
    Exit;

  FBroadcast.FrameRate := FBroadcastConfig.FrameRate;
  FBroadcast.JPEGQuality := FBroadcastConfig.JPEGQuality;
  FBroadcast.AudioEnabled := FBroadcastConfig.AudioEnabled;
  FBroadcast.CursorEnabled := FBroadcastConfig.CursorEnabled;

  if SameText(FBroadcastConfig.CaptureSourceType, 'monitor') then
    FBroadcast.SetCaptureSource(cstMonitor, FBroadcastConfig.CaptureSourceValue)
  else if SameText(FBroadcastConfig.CaptureSourceType, 'window') then
    FBroadcast.SetCaptureSource(cstWindow, FBroadcastConfig.CaptureSourceValue)
  else
    FBroadcast.SetCaptureSource(cstFullScreen, 0);
end;

procedure TScreenAgentHost.StopBroadcastRuntime;
begin
  if Assigned(FBroadcast) then
  begin
    try
      FBroadcast.Stop;
    except
    end;
    FreeAndNil(FBroadcast);
  end;
  ResetBroadcastState;
end;

function TScreenAgentHost.FindViewerSession(
  const ADeviceID: string): TScreenViewerSession;
begin
  Result := nil;
  if Trim(ADeviceID) = '' then
    Exit;
  FViewerSessions.TryGetValue(NormalizeViewerSessionKey(ADeviceID), Result);
end;

function TScreenAgentHost.FindFirstViewerSession: TScreenViewerSession;
begin
  Result := nil;
  if FViewerSessions.Count = 1 then
    for Result in FViewerSessions.Values do
      Exit;
end;

function TScreenAgentHost.ResolveViewerSession(
  const ADeviceID: string): TScreenViewerSession;
begin
  Result := FindViewerSession(ADeviceID);
  if not Assigned(Result) and (Trim(ADeviceID) = '') then
    Result := FindFirstViewerSession;
end;

function TScreenAgentHost.BuildDefaultViewerStatusPayload(const ADeviceID: string;
  APort: Word; const ALastError: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('running', TJSONBool.Create(False));
  Result.AddPair('connected', TJSONBool.Create(False));
  Result.AddPair('deviceId', ADeviceID);
  Result.AddPair('port', TJSONNumber.Create(APort));
  Result.AddPair('currentFps', TJSONNumber.Create(0));
  Result.AddPair('currentBitrate', TJSONNumber.Create(0));
  Result.AddPair('lastError', ALastError);
end;

function TScreenAgentHost.BuildBroadcastStatusPayload: TJSONObject;
begin
  Result := TJSONObject.Create;
  FStateLock.Acquire;
  try
    Result.AddPair('running', TJSONBool.Create(FBroadcastRunning));
    Result.AddPair('connected', TJSONBool.Create(FBroadcastConnected));
    Result.AddPair('port', TJSONNumber.Create(FBroadcastConfig.Port));
    Result.AddPair('frameRate', TJSONNumber.Create(FBroadcastConfig.FrameRate));
    Result.AddPair('jpegQuality', TJSONNumber.Create(FBroadcastConfig.JPEGQuality));
    Result.AddPair('audioEnabled', TJSONBool.Create(FBroadcastConfig.AudioEnabled));
    Result.AddPair('cursorEnabled', TJSONBool.Create(FBroadcastConfig.CursorEnabled));
    Result.AddPair('captureSourceType', FBroadcastConfig.CaptureSourceType);
    Result.AddPair('captureSourceValue',
      TJSONNumber.Create(Int64(FBroadcastConfig.CaptureSourceValue)));
    Result.AddPair('currentFps', TJSONNumber.Create(FBroadcastCurrentFPS));
    Result.AddPair('currentBitrate', TJSONNumber.Create(FBroadcastCurrentBitrate));
    Result.AddPair('lastError', FBroadcastLastError);
  finally
    FStateLock.Release;
  end;
end;

function TScreenAgentHost.BuildViewerStatusPayload(const ADeviceID: string): TJSONObject;
var
  Session: TScreenViewerSession;
begin
  Session := ResolveViewerSession(ADeviceID);
  if Assigned(Session) then
    Result := Session.BuildStatusPayload
  else
    Result := BuildDefaultViewerStatusPayload(ADeviceID);
end;

function TScreenAgentHost.BuildViewerFramePayload(const ADeviceID: string;
  ASinceFrameSequence, ASinceCursorSequence: Int64): TJSONObject;
var
  Session: TScreenViewerSession;
  CursorItems: TJSONArray;
begin
  Session := ResolveViewerSession(ADeviceID);
  if Assigned(Session) then
    Exit(Session.BuildFramePayload(ASinceFrameSequence, ASinceCursorSequence));

  Result := BuildDefaultViewerStatusPayload(ADeviceID);
  Result.AddPair('frameSequence', TJSONNumber.Create(0));
  Result.AddPair('cursorSequence', TJSONNumber.Create(0));
  Result.AddPair('width', TJSONNumber.Create(0));
  Result.AddPair('height', TJSONNumber.Create(0));
  Result.AddPair('hasFrame', TJSONBool.Create(False));
  Result.AddPair('imageBase64', '');
  CursorItems := TJSONArray.Create;
  Result.AddPair('cursors', CursorItems);
end;

function TScreenAgentHost.BuildEventPollPayload(ASinceSequence: Int64): TJSONObject;
var
  Items: TJSONArray;
  EventItem: TScreenAgentEventItem;
  Entry: TJSONObject;
begin
  Result := TJSONObject.Create;
  Items := TJSONArray.Create;
  Result.AddPair('items', Items);

  FEventLock.Acquire;
  try
    for EventItem in FEventItems do
      if EventItem.Sequence > ASinceSequence then
      begin
        Entry := TJSONObject.Create;
        Entry.AddPair('sequence', TJSONNumber.Create(EventItem.Sequence));
        Entry.AddPair('event', EventItem.EventName);
        Entry.AddPair('message', EventItem.Message);
        Entry.AddPair('loggedAt', DateToISO8601(EventItem.LoggedAt, True));
        Items.AddElement(Entry);
      end;
  finally
    FEventLock.Release;
  end;
  Result.AddPair('count', TJSONNumber.Create(Items.Count));
end;

procedure TScreenAgentHost.HandleScreenShareLog(Sender: TObject; const Msg: string);
begin
  AddEvent('log', Msg);
  FStateLock.Acquire;
  try
    FBroadcastLastError := Msg;
  finally
    FStateLock.Release;
  end;
end;

procedure TScreenAgentHost.HandleScreenShareState(Sender: TObject; Connected: Boolean);
begin
  if Connected then
    AddEvent('state', 'connected')
  else
    AddEvent('state', 'disconnected');
  FStateLock.Acquire;
  try
    FBroadcastConnected := Connected;
    FBroadcastRunning := Assigned(FBroadcast) and FBroadcast.Running;
  finally
    FStateLock.Release;
  end;
end;

procedure TScreenAgentHost.HandleScreenShareStats(Sender: TObject; FPS: Single;
  Bitrate: Integer; Latency: Integer);
begin
  FStateLock.Acquire;
  try
    FBroadcastCurrentFPS := FPS;
    FBroadcastCurrentBitrate := Bitrate;
  finally
    FStateLock.Release;
  end;
end;

procedure TScreenAgentHost.StopViewerRuntime(const ADeviceID: string);
var
  SessionKeys: TArray<string>;
  SessionKey: string;
begin
  if Trim(ADeviceID) <> '' then
  begin
    SessionKey := NormalizeViewerSessionKey(ADeviceID);
    if FViewerSessions.ContainsKey(SessionKey) then
      FViewerSessions.Remove(SessionKey);
    Exit;
  end;

  SessionKeys := FViewerSessions.Keys.ToArray;
  for SessionKey in SessionKeys do
    FViewerSessions.Remove(SessionKey);
end;

function TScreenAgentHost.BuildInfoPayload: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('role', 'screen-agent');
  Result.AddPair('version', '1.1.1-dev');
  {$IFDEF MSWINDOWS}
  Result.AddPair('pid', TJSONNumber.Create(GetCurrentProcessId));
  {$ENDIF}
  Result.AddPair('startedAt', DateToISO8601(Now, True));
  Result.AddPair('commandPipe', OMNI_PIPE_SCREEN_COMMAND);
  Result.AddPair('eventPipe', OMNI_PIPE_SCREEN_EVENTS);
end;

function TScreenAgentHost.HandleCommand(const ARequestJSON: string): string;
var
  RequestObj: TJSONObject;
  RequestID: string;
  Action: string;
  Payload: TJSONObject;
  PayloadValue: TJSONValue;
  RequestPayload: TJSONObject;
  ErrorMessage: string;
  ViewerDeviceID: string;
  ViewerPortValue: Integer;
  ViewerPort: Word;
  SinceFrameSequence: Int64;
  SinceCursorSequence: Int64;
  ViewerSession: TScreenViewerSession;
  SessionKey: string;
begin
  RequestObj := nil;
  if not TOmniIPC.TryParseObject(ARequestJSON, RequestObj) then
    Exit(TOmniIPC.BuildResponse('', False, nil, 'Invalid JSON request'));
  try
    RequestID := TOmniIPC.GetString(RequestObj, 'requestId', '');
    Action := TOmniIPC.GetString(RequestObj, 'action', '');
    PayloadValue := RequestObj.GetValue('payload');
    if PayloadValue is TJSONObject then
      RequestPayload := TJSONObject(PayloadValue)
    else
      RequestPayload := nil;

    if SameText(Action, OMNI_IPC_ACTION_PING) then
    begin
      Payload := TJSONObject.Create;
      try
        Payload.AddPair('reply', 'pong');
        Payload.AddPair('role', 'screen-agent');
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_GET_INFO) then
    begin
      Payload := BuildInfoPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_STOP) then
    begin
      AddEvent('lifecycle', 'screen-agent stop requested');
      FStopRequested := True;
      Exit(TOmniIPC.BuildResponse(RequestID, True, nil));
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_EVENTS_POLL) then
    begin
      if Assigned(RequestPayload) then
        Payload := BuildEventPollPayload(RequestPayload.GetValue<Int64>('sinceSequence', 0))
      else
        Payload := BuildEventPollPayload(0);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS) then
    begin
      Payload := BuildBroadcastStatusPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_BROADCAST_STOP) then
    begin
      AddEvent('control', 'screen broadcast stop requested');
      StopBroadcastRuntime;
      Payload := BuildBroadcastStatusPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_BROADCAST_START) then
    begin
      ApplyBroadcastConfig(RequestPayload);
      if not EnsureLocalSyncthingAPI(ErrorMessage) then
      begin
        AddEvent('error', 'Syncthing API is not ready: ' + ErrorMessage);
        FStateLock.Acquire;
        try
          FBroadcastLastError := ErrorMessage;
        finally
          FStateLock.Release;
        end;
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil,
          'Syncthing API is not ready: ' + ErrorMessage));
      end;

      if Assigned(FBroadcast) and FBroadcast.Running then
      begin
        ApplyBroadcastConfigToRuntime;
        AddEvent('control', 'screen broadcast settings applied to running runtime');
        Payload := BuildBroadcastStatusPayload;
        try
          Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
        finally
          Payload.Free;
        end;
      end;

      StopBroadcastRuntime;
      FBroadcast := TSyncScreenShare.Create(FSyncthingAPI, ssmBroadcaster);
      FBroadcast.OnLog := HandleScreenShareLog;
      FBroadcast.OnState := HandleScreenShareState;
      FBroadcast.OnStats := HandleScreenShareStats;
      ApplyBroadcastConfigToRuntime;
      AddEvent('control', Format('screen broadcast start requested on port %d',
        [FBroadcastConfig.Port]));
      if not FBroadcast.StartBroadcast(FBroadcastConfig.Port) then
      begin
        ErrorMessage := Trim(FBroadcast.LastConnectError);
        if ErrorMessage = '' then
          ErrorMessage := 'Screen broadcast start failed';
        AddEvent('error', ErrorMessage);
        FStateLock.Acquire;
        try
          FBroadcastLastError := ErrorMessage;
        finally
          FStateLock.Release;
        end;
        StopBroadcastRuntime;
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, ErrorMessage));
      end;

      FStateLock.Acquire;
      try
        FBroadcastRunning := True;
        FBroadcastConnected := FBroadcast.Connected;
      finally
        FStateLock.Release;
      end;

      Payload := BuildBroadcastStatusPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_BROADCAST_UPDATE_SETTINGS) then
    begin
      ApplyBroadcastConfig(RequestPayload);
      if Assigned(FBroadcast) and FBroadcast.Running then
        ApplyBroadcastConfigToRuntime;
      AddEvent('control', Format('screen broadcast settings updated: fps=%d quality=%d source=%s value=%d',
        [FBroadcastConfig.FrameRate, FBroadcastConfig.JPEGQuality,
         FBroadcastConfig.CaptureSourceType, Integer(FBroadcastConfig.CaptureSourceValue)]));
      Payload := BuildBroadcastStatusPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_VIEWER_GET_STATUS) then
    begin
      ViewerDeviceID := Trim(TOmniIPC.GetString(RequestPayload, 'deviceId', ''));
      Payload := BuildViewerStatusPayload(ViewerDeviceID);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_VIEWER_GET_FRAME) then
    begin
      ViewerDeviceID := Trim(TOmniIPC.GetString(RequestPayload, 'deviceId', ''));
      SinceFrameSequence := 0;
      SinceCursorSequence := 0;
      if Assigned(RequestPayload) then
      begin
        RequestPayload.TryGetValue<Int64>('sinceFrameSequence', SinceFrameSequence);
        RequestPayload.TryGetValue<Int64>('sinceCursorSequence', SinceCursorSequence);
      end;
      Payload := BuildViewerFramePayload(ViewerDeviceID, SinceFrameSequence, SinceCursorSequence);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_VIEWER_STOP) then
    begin
      ViewerDeviceID := Trim(TOmniIPC.GetString(RequestPayload, 'deviceId', ''));
      if ViewerDeviceID <> '' then
        AddViewerEvent('viewer.control', ViewerDeviceID, 'screen viewer stop requested')
      else
        AddEvent('viewer.control', 'screen viewer stop requested');
      StopViewerRuntime(ViewerDeviceID);
      Payload := BuildViewerStatusPayload(ViewerDeviceID);
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    if SameText(Action, OMNI_IPC_ACTION_SCREEN_VIEWER_START) then
    begin
      ViewerDeviceID := Trim(TOmniIPC.GetString(RequestPayload, 'deviceId', ''));
      ViewerPortValue := 9528;
      if Assigned(RequestPayload) then
        RequestPayload.TryGetValue<Integer>('port', ViewerPortValue);
      ViewerPort := Word(EnsureRange(ViewerPortValue, 1, High(Word)));

      if ViewerDeviceID = '' then
      begin
        ErrorMessage := 'screen viewer deviceId is required';
        AddViewerEvent('viewer.error', ViewerDeviceID, ErrorMessage);
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, ErrorMessage));
      end;

      if not EnsureLocalSyncthingAPI(ErrorMessage) then
      begin
        ErrorMessage := 'Syncthing API is not ready: ' + ErrorMessage;
        AddViewerEvent('viewer.error', ViewerDeviceID, ErrorMessage);
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, ErrorMessage));
      end;

      StopViewerRuntime(ViewerDeviceID);
      ViewerSession := TScreenViewerSession.Create(Self, FSyncthingAPI,
        ViewerDeviceID, ViewerPort);
      SessionKey := NormalizeViewerSessionKey(ViewerDeviceID);
      FViewerSessions.AddOrSetValue(SessionKey, ViewerSession);

      AddViewerEvent('viewer.control', ViewerDeviceID,
        Format('screen viewer start requested for %s:%d', [ViewerDeviceID, ViewerPort]));
      if not ViewerSession.Connect(ErrorMessage) then
      begin
        if Trim(ErrorMessage) = '' then
          ErrorMessage := 'Screen viewer start failed';
        AddViewerEvent('viewer.error', ViewerDeviceID, ErrorMessage);
        StopViewerRuntime(ViewerDeviceID);
        Exit(TOmniIPC.BuildResponse(RequestID, False, nil, ErrorMessage));
      end;

      Payload := ViewerSession.BuildStatusPayload;
      try
        Exit(TOmniIPC.BuildResponse(RequestID, True, Payload));
      finally
        Payload.Free;
      end;
    end;

    Result := TOmniIPC.BuildResponse(RequestID, False, nil, 'Unsupported action: ' + Action);
  finally
    RequestObj.Free;
  end;
end;

end.
