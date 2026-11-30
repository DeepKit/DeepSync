unit uOmniIPC;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.DateUtils;

const
  OMNI_PIPE_AGENT_COMMAND = '\\.\pipe\DeepSync.Agent.Command';
  OMNI_PIPE_AGENT_EVENTS = '\\.\pipe\DeepSync.Agent.Events';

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
  // 开机三步编排：局域网 → Syncthing 远程 → 网盘（由 UI 在暖机请求后显式发起）
  OMNI_IPC_ACTION_TASK_START_ALL_IN_ORDER = 'agent.task.start-all-in-order';
  OMNI_IPC_ACTION_AGENT_EVENTS_POLL = 'agent.events.poll';
  OMNI_IPC_ACTION_DEVICE_LIST = 'agent.device.list';
  OMNI_IPC_ACTION_DEVICE_ADD = 'agent.device.add';
  OMNI_IPC_ACTION_DEVICE_REMOVE = 'agent.device.remove';
  OMNI_IPC_ACTION_SYNCTHING_GET_STATUS = 'agent.syncthing.get-status';
  OMNI_IPC_ACTION_SYNCTHING_WARMUP = 'agent.syncthing.warmup';
  OMNI_IPC_ACTION_NETWORK_APPLY = 'agent.network.apply';
  // 只读历史与人工冲突处理：UI 不直连 SyncLocal.db，全部经 Agent 代理
  OMNI_IPC_ACTION_HISTORY_LIST = 'agent.history.list';
  OMNI_IPC_ACTION_CONFLICTS_LIST = 'agent.conflicts.list';
  OMNI_IPC_ACTION_CONFLICTS_RESOLVE = 'agent.conflicts.resolve';

type
  TOmniAgentTaskListVersion = record
    AgentInstanceID: string;
    AgentStartedAt: TDateTime;
    Revision: Int64;
  end;

  TOmniIPC = class
  public
    class function NewRequestID: string; static;
    class procedure AddTaskListVersion(APayload: TJSONObject;
      const AVersion: TOmniAgentTaskListVersion); static;
    class function TryParseTaskListVersion(AObject: TJSONObject;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload; static;
    class function TryParseTaskListVersion(const AJson: string;
      out AVersion: TOmniAgentTaskListVersion): Boolean; overload; static;
    class function IsSameAgentInstance(const ALeft, ARight: TOmniAgentTaskListVersion): Boolean; static;
    class function CompareTaskListVersions(const ALeft, ARight: TOmniAgentTaskListVersion): Integer; static;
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

class procedure TOmniIPC.AddTaskListVersion(APayload: TJSONObject;
  const AVersion: TOmniAgentTaskListVersion);
begin
  if not Assigned(APayload) then
    Exit;
  APayload.AddPair('revision', TJSONNumber.Create(AVersion.Revision));
  APayload.AddPair('agentInstanceId', AVersion.AgentInstanceID);
  if AVersion.AgentStartedAt > 0 then
    APayload.AddPair('agentStartedAt', DateToISO8601(AVersion.AgentStartedAt, True));
end;

class function TOmniIPC.TryParseTaskListVersion(AObject: TJSONObject;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  Value: TJSONValue;
  Revision: Int64;
  StartedAt: TDateTime;
begin
  AVersion := Default(TOmniAgentTaskListVersion);
  Result := Assigned(AObject);
  if not Result then
    Exit;

  Value := AObject.GetValue('revision');
  if Assigned(Value) then
  begin
    Revision := 0;
    if not (Value is TJSONNumber) then
      Exit(False);
    try
      Revision := TJSONNumber(Value).AsInt64;
    except
      Exit(False);
    end;
    if Revision < 0 then
      Exit(False);
    AVersion.Revision := Revision;
  end;

  AVersion.AgentInstanceID := GetString(AObject, 'agentInstanceId', '');
  Value := AObject.GetValue('agentStartedAt');
  if Assigned(Value) then
  begin
    StartedAt := 0;
    if not TryISO8601ToDate(Value.Value, StartedAt, True) then
      Exit(False);
    AVersion.AgentStartedAt := StartedAt;
  end;
end;

class function TOmniIPC.TryParseTaskListVersion(const AJson: string;
  out AVersion: TOmniAgentTaskListVersion): Boolean;
var
  ObjectValue: TJSONObject;
begin
  Result := TryParseObject(AJson, ObjectValue);
  if not Result then
    Exit;
  try
    Result := TryParseTaskListVersion(ObjectValue, AVersion);
  finally
    ObjectValue.Free;
  end;
end;

class function TOmniIPC.IsSameAgentInstance(const ALeft,
  ARight: TOmniAgentTaskListVersion): Boolean;
begin
  Result := ALeft.AgentInstanceID = ARight.AgentInstanceID;
end;

class function TOmniIPC.CompareTaskListVersions(const ALeft,
  ARight: TOmniAgentTaskListVersion): Integer;
begin
  // 不同实例的重启序号不可比较；调用方必须先依据心跳切换实例基线。
  if not IsSameAgentInstance(ALeft, ARight) then
    Exit(0);
  if ALeft.Revision > ARight.Revision then
    Exit(1);
  if ALeft.Revision < ARight.Revision then
    Exit(-1);
  Result := 0;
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
