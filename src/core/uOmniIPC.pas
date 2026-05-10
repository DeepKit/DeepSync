unit uOmniIPC;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON;

const
  OMNI_PIPE_AGENT_COMMAND = '\\.\pipe\DeepSync.Agent.Command';
  OMNI_PIPE_AGENT_EVENTS = '\\.\pipe\DeepSync.Agent.Events';
  OMNI_PIPE_SCREEN_COMMAND = '\\.\pipe\DeepSync.ScreenAgent.Command';
  OMNI_PIPE_SCREEN_EVENTS = '\\.\pipe\DeepSync.ScreenAgent.Events';

  OMNI_IPC_TYPE_REQUEST = 'request';
  OMNI_IPC_TYPE_RESPONSE = 'response';
  OMNI_IPC_TYPE_EVENT = 'event';

  OMNI_IPC_ACTION_PING = 'sys.ping';
  OMNI_IPC_ACTION_GET_INFO = 'sys.get-info';
  OMNI_IPC_ACTION_STOP = 'sys.stop';

  OMNI_IPC_ACTION_TASK_LIST_LOCAL = 'agent.task.list-local';
  OMNI_IPC_ACTION_TASK_LIST_REMOTE = 'agent.task.list-remote';
  OMNI_IPC_ACTION_TASK_LIST_CLOUD = 'agent.task.list-cloud';
  OMNI_IPC_ACTION_TASK_ADD_LOCAL = 'agent.task.add-local';
  OMNI_IPC_ACTION_TASK_UPDATE_LOCAL = 'agent.task.update-local';
  OMNI_IPC_ACTION_TASK_ADD_REMOTE = 'agent.task.add-remote';
  OMNI_IPC_ACTION_TASK_UPDATE_REMOTE = 'agent.task.update-remote';
  OMNI_IPC_ACTION_TASK_ADD_CLOUD = 'agent.task.add-cloud';
  OMNI_IPC_ACTION_TASK_UPDATE_CLOUD = 'agent.task.update-cloud';
  OMNI_IPC_ACTION_TASK_START = 'agent.task.start';
  OMNI_IPC_ACTION_TASK_STOP = 'agent.task.stop';
  OMNI_IPC_ACTION_TASK_DELETE = 'agent.task.delete';
  OMNI_IPC_ACTION_AGENT_EVENTS_POLL = 'agent.events.poll';
  OMNI_IPC_ACTION_DEVICE_LIST = 'agent.device.list';
  OMNI_IPC_ACTION_DEVICE_ADD = 'agent.device.add';
  OMNI_IPC_ACTION_DEVICE_REMOVE = 'agent.device.remove';
  OMNI_IPC_ACTION_SYNCTHING_GET_STATUS = 'agent.syncthing.get-status';
  OMNI_IPC_ACTION_SYNCTHING_WARMUP = 'agent.syncthing.warmup';

  OMNI_IPC_ACTION_SCREEN_BROADCAST_START = 'screen.broadcast.start';
  OMNI_IPC_ACTION_SCREEN_BROADCAST_STOP = 'screen.broadcast.stop';
  OMNI_IPC_ACTION_SCREEN_BROADCAST_GET_STATUS = 'screen.broadcast.get-status';
  OMNI_IPC_ACTION_SCREEN_BROADCAST_UPDATE_SETTINGS = 'screen.broadcast.update-settings';
  OMNI_IPC_ACTION_SCREEN_VIEWER_START = 'screen.viewer.start';
  OMNI_IPC_ACTION_SCREEN_VIEWER_STOP = 'screen.viewer.stop';
  OMNI_IPC_ACTION_SCREEN_VIEWER_GET_STATUS = 'screen.viewer.get-status';
  OMNI_IPC_ACTION_SCREEN_VIEWER_GET_FRAME = 'screen.viewer.get-frame';
  OMNI_IPC_ACTION_SCREEN_EVENTS_POLL = 'screen.events.poll';

type
  TOmniIPC = class
  public
    class function NewRequestID: string; static;
    class function BuildRequest(const AAction: string; APayload: TJSONValue = nil;
      const ARequestID: string = ''): string; static;
    class function BuildResponse(const ARequestID: string; ASuccess: Boolean;
      APayload: TJSONValue = nil; const AErrorMessage: string = ''): string; static;
    class function BuildEvent(const AEventName: string; APayload: TJSONValue = nil): string; static;
    class function TryParseObject(const AJson: string; out AObject: TJSONObject): Boolean; static;
    class function GetString(AObject: TJSONObject; const AName, ADefault: string): string; static;
  end;

implementation

class function TOmniIPC.NewRequestID: string;
var
  Value: string;
begin
  Value := TGUID.NewGuid.ToString;
  Value := StringReplace(Value, '{', '', [rfReplaceAll]);
  Value := StringReplace(Value, '}', '', [rfReplaceAll]);
  Value := StringReplace(Value, '-', '', [rfReplaceAll]);
  Result := LowerCase(Value);
end;

class function TOmniIPC.BuildRequest(const AAction: string; APayload: TJSONValue;
  const ARequestID: string): string;
var
  Root: TJSONObject;
  RequestID: string;
begin
  Root := TJSONObject.Create;
  try
    RequestID := ARequestID;
    if RequestID = '' then
      RequestID := NewRequestID;

    Root.AddPair('type', OMNI_IPC_TYPE_REQUEST);
    Root.AddPair('requestId', RequestID);
    Root.AddPair('action', AAction);
    if Assigned(APayload) then
      Root.AddPair('payload', APayload.Clone as TJSONValue);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

class function TOmniIPC.BuildResponse(const ARequestID: string; ASuccess: Boolean;
  APayload: TJSONValue; const AErrorMessage: string): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('type', OMNI_IPC_TYPE_RESPONSE);
    Root.AddPair('requestId', ARequestID);
    Root.AddPair('success', TJSONBool.Create(ASuccess));
    if Assigned(APayload) then
      Root.AddPair('payload', APayload.Clone as TJSONValue);
    if AErrorMessage <> '' then
      Root.AddPair('error', AErrorMessage);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

class function TOmniIPC.BuildEvent(const AEventName: string; APayload: TJSONValue): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('type', OMNI_IPC_TYPE_EVENT);
    Root.AddPair('event', AEventName);
    if Assigned(APayload) then
      Root.AddPair('payload', APayload.Clone as TJSONValue);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

class function TOmniIPC.TryParseObject(const AJson: string; out AObject: TJSONObject): Boolean;
var
  Value: TJSONValue;
begin
  Result := False;
  AObject := nil;
  Value := nil;
  try
    Value := TJSONObject.ParseJSONValue(AJson);
    if not (Value is TJSONObject) then
      Exit(False);
    AObject := TJSONObject(Value);
    Value := nil;
    Result := True;
  finally
    Value.Free;
  end;
end;

class function TOmniIPC.GetString(AObject: TJSONObject; const AName, ADefault: string): string;
var
  Value: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AObject) then
    Exit;

  Value := AObject.GetValue(AName);
  if Assigned(Value) then
    Result := Value.Value;
end;

end.
