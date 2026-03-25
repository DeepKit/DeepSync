unit uRemoteSyncCommand;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.JSON, System.NetEncoding, System.DateUtils;

type
  TRemoteSyncCommand = record
    Version: Integer;
    FolderID: string;
    FolderLabel: string;
    LocalPath: string;
    OwnerDeviceID: string;
    TargetDeviceID: string;
    OwnerSyncType: Integer;
    VersioningMode: Integer;
    CreatedAtUtc: TDateTime;
    function ToCommandString: string;
    class function TryParse(const ACommand: string; out ACmd: TRemoteSyncCommand): Boolean; static;
    class function TryParseFromText(const AText: string; out ACmd: TRemoteSyncCommand): Boolean; static;
  end;

const
  REMOTE_SYNC_COMMAND_PREFIX = 'OMNISYNC://RS1/';

implementation

function TRemoteSyncCommand.ToCommandString: string;
var
  Json: TJSONObject;
  Encoded: string;
  CreatedText: string;
begin
  Json := TJSONObject.Create;
  try
    Json.AddPair('ver', TJSONNumber.Create(1));
    Json.AddPair('folderId', FolderID);
    Json.AddPair('label', FolderLabel);
    Json.AddPair('path', LocalPath);
    Json.AddPair('owner', OwnerDeviceID);
    Json.AddPair('target', TargetDeviceID);
    Json.AddPair('syncType', TJSONNumber.Create(OwnerSyncType));
    Json.AddPair('versioning', TJSONNumber.Create(VersioningMode));
    if CreatedAtUtc > 0 then
    begin
      CreatedText := DateToISO8601(CreatedAtUtc, False);
      Json.AddPair('createdAt', CreatedText);
    end;

    Encoded := TNetEncoding.Base64.EncodeBytesToString(
      TEncoding.UTF8.GetBytes(Json.ToJSON));
    Encoded := StringReplace(Encoded, #13, '', [rfReplaceAll]);
    Encoded := StringReplace(Encoded, #10, '', [rfReplaceAll]);
    Result := REMOTE_SYNC_COMMAND_PREFIX + Encoded;
  finally
    Json.Free;
  end;
end;

class function TRemoteSyncCommand.TryParse(const ACommand: string;
  out ACmd: TRemoteSyncCommand): Boolean;
var
  Raw: string;
  Payload: string;
  Bytes: TBytes;
  Json: TJSONObject;
begin
  Result := False;
  FillChar(ACmd, SizeOf(ACmd), 0);
  Raw := Trim(ACommand);
  if Raw = '' then
    Exit;
  if not SameText(Copy(Raw, 1, Length(REMOTE_SYNC_COMMAND_PREFIX)), REMOTE_SYNC_COMMAND_PREFIX) then
    Exit;

  Payload := Copy(Raw, Length(REMOTE_SYNC_COMMAND_PREFIX) + 1, MaxInt);
  if Payload = '' then
    Exit;

  try
    Bytes := TNetEncoding.Base64.DecodeStringToBytes(Payload);
    Json := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(Bytes)) as TJSONObject;
    try
      if Json = nil then
        Exit;

      ACmd.Version := Json.GetValue<Integer>('ver', 0);
      if ACmd.Version <> 1 then
        Exit;

      ACmd.FolderID := Json.GetValue<string>('folderId', '');
      ACmd.FolderLabel := Json.GetValue<string>('label', '');
      ACmd.LocalPath := Json.GetValue<string>('path', '');
      ACmd.OwnerDeviceID := Json.GetValue<string>('owner', '');
      ACmd.TargetDeviceID := Json.GetValue<string>('target', '');
      ACmd.OwnerSyncType := Json.GetValue<Integer>('syncType', 0);
      ACmd.VersioningMode := Json.GetValue<Integer>('versioning', 0);

      Result := (ACmd.FolderID <> '') and (ACmd.OwnerDeviceID <> '') and
        (ACmd.TargetDeviceID <> '') and (ACmd.LocalPath <> '');
    finally
      Json.Free;
    end;
  except
    Result := False;
  end;
end;

class function TRemoteSyncCommand.TryParseFromText(const AText: string;
  out ACmd: TRemoteSyncCommand): Boolean;
var
  Parts: TArray<string>;
  Part: string;
  PrefixUpper: string;
  PartUpper: string;
  StartPos: Integer;
  Candidate: string;
begin
  Result := False;
  FillChar(ACmd, SizeOf(ACmd), 0);

  if Trim(AText) = '' then
    Exit;

  Parts := AText.Split([#13, #10, ' ', #9], TStringSplitOptions.ExcludeEmpty);
  PrefixUpper := UpperCase(REMOTE_SYNC_COMMAND_PREFIX);
  for Part in Parts do
  begin
    PartUpper := UpperCase(Part);
    StartPos := Pos(PrefixUpper, PartUpper);
    if StartPos > 0 then
    begin
      Candidate := Copy(Part, StartPos, MaxInt);
      if TryParse(Candidate, ACmd) then
        Exit(True);
    end;
  end;
end;

end.
