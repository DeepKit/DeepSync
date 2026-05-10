unit uAliyunDriveClient;

{$REGION 'Documentation'}
/// <summary>
/// 阿里云盘（Aliyun Drive / PDS）客户端骨架，实现 ICloudStorage 接口（占位版本）。
/// 后续将补全 OAuth2 PKCE、列目录、上传分片、秒传 等能力。
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient, System.JSON, System.NetEncoding,
  System.StrUtils, System.IOUtils,
  uCloudStorageInterface;

type
  /// <summary>阿里云盘配置</summary>
  TAliyunDriveConfig = class(TCloudStorageConfig)
  private
    FDomainId: string;
    FDriveId: string;
    FAccessToken: string;
    FRefreshToken: string;
    FTokenExpiresAt: TDateTime;
  public
    constructor Create; reintroduce;
    property DomainId: string read FDomainId write FDomainId;
    property DriveId: string read FDriveId write FDriveId;
    property AccessToken: string read FAccessToken write FAccessToken;
    property RefreshToken: string read FRefreshToken write FRefreshToken;
    property TokenExpiresAt: TDateTime read FTokenExpiresAt write FTokenExpiresAt;
  end;

  /// <summary>阿里云盘客户端（占位实现）</summary>
  TAliyunDriveClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  private
    FConfig: TAliyunDriveConfig;
    FOwnsConfig: Boolean;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    FHttp: THTTPClient;
  private
    procedure NotImplemented; inline;
    function ApiBase: string; inline;
    function AuthHeaders: TNetHeaders;
    function PostJson(const APath: string; const AJson: string): IHTTPResponse;
  public
    constructor Create(AConfig: TAliyunDriveConfig; AOwnsConfig: Boolean = True);
    destructor Destroy; override;

    // OAuth helpers (minimal)
    class function BuildAuthorizeUrl(const ADomainId, AClientId, ARedirectURI,
      ACodeChallenge, AState: string): string; static;
    function ExchangeCodeForToken(const ACode, ACodeVerifier, AClientId, ARedirectURI: string): TCloudResult;
    function RefreshAccessToken(const ARefreshToken, AClientId: string): TCloudResult;

    // File listing helpers (Aliyun-specific extension)
    function ListChildren(const ADriveId, AParentFileId: string): TArray<TCloudObject>;
    function GetDownloadUrl(const ADriveId, AFileId: string): string;
    function DownloadFileById(const ADriveId, AFileId, ALocalPath: string): TCloudResult;
    function UploadFile(const ADriveId, AParentFileId, AFileName, ALocalPath: string): TCloudUploadResult;
    function CreateFolder(const ADriveId, AParentFileId, AFolderName: string): TCloudResult;

    // ICloudStorage
    function GetStorageType: TCloudStorageType;
    function TestConnection: TCloudResult;
    function ListObjects(const ABucket, APrefix: string; const AOptions: TCloudListOptions): TCloudListResult;
    function GetObjectInfo(const ABucket, AKey: string): TCloudObject;
    function ObjectExists(const ABucket, AKey: string): Boolean;
    function DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
    function DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
    function UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
    function UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
    function DeleteObject(const ABucket, AKey: string): TCloudResult;
    function DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
    function CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
    function CreateDirectory(const ABucket, APath: string): TCloudResult;
    function ListBuckets: TArray<string>;
    procedure SetOnProgress(AEvent: TCloudProgressEvent);
    procedure Cancel;
    procedure Reset;

    // ICloudStorageResumable
    function InitiateMultipartUpload(const ABucket, AKey: string): string;
    function UploadPart(const ABucket, AKey, AUploadId: string; APartNumber: Integer; AStream: TStream): string;
    function CompleteMultipartUpload(const ABucket, AKey, AUploadId: string; const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
    function AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
    function DownloadRange(const ABucket, AKey: string; AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;

    property Config: TAliyunDriveConfig read FConfig;
  end;

implementation

{ TAliyunDriveConfig }

constructor TAliyunDriveConfig.Create;
begin
  inherited Create(cstAliyunDrive);
  // 合理的默认值
  FDomainId := '';
  FDriveId := '';
  FAccessToken := '';
  FRefreshToken := '';
  FTokenExpiresAt := 0;
end;

{ TAliyunDriveClient }

constructor TAliyunDriveClient.Create(AConfig: TAliyunDriveConfig; AOwnsConfig: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FOnProgress := nil;
  FCancelled := False;
  FHttp := THTTPClient.Create;
  FHttp.UserAgent := 'DeepSync/1.1 (+AliyunDrive)';
end;

destructor TAliyunDriveClient.Destroy;
begin
  FHttp.Free;
  if FOwnsConfig then
    FConfig.Free;
  inherited;
end;

procedure TAliyunDriveClient.NotImplemented;
begin
  raise ECloudStorageException.Create('NOT_IMPLEMENTED', 'AliyunDrive client method not implemented yet');
end;

function TAliyunDriveClient.GetStorageType: TCloudStorageType;
begin
  Result := cstAliyunDrive;
end;

function TAliyunDriveClient.TestConnection: TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
begin
  if FConfig.DomainId = '' then
    Exit(TCloudResult.Fail('CONFIG_REQUIRED', 'DomainId is empty'));
  if FConfig.AccessToken = '' then
    Exit(TCloudResult.Fail('AUTH_REQUIRED', 'AccessToken is empty'));
  try
    Resp := PostJson('/v2/drive/list_my_drives', '{}');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Exit(TCloudResult.OK)
    else if Assigned(Resp) then
      Exit(TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.StatusText))
    else
      Exit(TCloudResult.Fail('NO_RESPONSE', 'No response'));
  except
    on E: Exception do
      Exit(TCloudResult.Fail('EXCEPTION', E.Message));
  end;
end;

function TAliyunDriveClient.ListObjects(const ABucket, APrefix: string; const AOptions: TCloudListOptions): TCloudListResult;
var
  DriveId: string;
  Items: TArray<TCloudObject>;
begin
  Result.Objects := nil;
  Result.CommonPrefixes := nil;
  Result.IsTruncated := False;
  Result.NextContinuationToken := '';
  Result.TotalCount := 0;

  if FConfig.DomainId = '' then Exit;
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  if DriveId = '' then Exit;

  // 仅列 root，忽略 APrefix（最小实现）
  Items := ListChildren(DriveId, 'root');
  Result.Objects := Items;
  Result.TotalCount := Length(Items);
end;

function TAliyunDriveClient.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONObject;
  DriveId: string;
begin
  Result.Clear;
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', DriveId);
    Body.AddPair('file_id', AKey);
    Resp := PostJson('/v2/file/get', Body.ToJSON);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      J := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Assigned(J) then
        begin
          Result.Key := J.GetValue<string>('name', '');
          Result.DisplayName := Result.Key;
          Result.Size := J.GetValue<Int64>('size', 0);
          Result.ETag := J.GetValue<string>('file_id', '');
          if SameText(J.GetValue<string>('type', ''), 'folder') then
            Result.ObjectType := cotDirectory
          else
            Result.ObjectType := cotFile;
        end;
      finally
        J.Free;
      end;
    end;
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Obj: TCloudObject;
begin
  Obj := GetObjectInfo(ABucket, AKey);
  Result := Obj.Key <> '';
end;

function TAliyunDriveClient.DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
var
  DriveId: string;
begin
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  Result := DownloadFileById(DriveId, AKey, ALocalPath);
end;

function TAliyunDriveClient.DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
var
  DriveId, Url: string;
  Resp: IHTTPResponse;
begin
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  
  Url := GetDownloadUrl(DriveId, AKey);
  if Url = '' then
    Exit(TCloudResult.Fail('NO_URL', 'Failed to obtain download url'));
    
  Resp := FHttp.Get(Url, AStream);
  if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    Result := TCloudResult.OK
  else if Assigned(Resp) then
    Result := TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.StatusText)
  else
    Result := TCloudResult.Fail('NO_RESPONSE', '');
end;

function TAliyunDriveClient.UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
var
  DriveId, ParentId, FileName: string;
begin
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  
  // AKey 格式: parent_file_id/filename 或直接 filename (使用 root)
  if Pos('/', AKey) > 0 then
  begin
    ParentId := Copy(AKey, 1, Pos('/', AKey) - 1);
    FileName := Copy(AKey, Pos('/', AKey) + 1, MaxInt);
  end
  else
  begin
    ParentId := 'root';
    FileName := AKey;
  end;
  
  Result := UploadFile(DriveId, ParentId, FileName, ALocalPath);
end;

function TAliyunDriveClient.UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
var
  TempFile: string;
begin
  // 阿里云盘 API 需要文件路径，先保存到临时文件
  TempFile := TPath.GetTempFileName;
  try
    var FS := TFileStream.Create(TempFile, fmCreate);
    try
      FS.CopyFrom(AStream, 0);
    finally
      FS.Free;
    end;
    Result := UploadFromFile(ABucket, AKey, TempFile);
  finally
    if TFile.Exists(TempFile) then
      TFile.Delete(TempFile);
  end;
end;

function TAliyunDriveClient.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  DriveId: string;
begin
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', DriveId);
    Body.AddPair('file_id', AKey);
    Resp := PostJson('/v2/recyclebin/trash', Body.ToJSON);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', '');
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
var
  Key: string;
  R: TCloudResult;
begin
  Result := TCloudResult.OK;
  for Key in AKeys do
  begin
    R := DeleteObject(ABucket, Key);
    if not R.Success then
      Exit(R);
  end;
end;

function TAliyunDriveClient.CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  SrcDriveId, DstDriveId, DstParentId, NewName: string;
begin
  SrcDriveId := ASrcBucket;
  if SrcDriveId = '' then SrcDriveId := FConfig.DriveId;
  DstDriveId := ADstBucket;
  if DstDriveId = '' then DstDriveId := FConfig.DriveId;
  
  // 解析目标路径
  if Pos('/', ADstKey) > 0 then
  begin
    DstParentId := Copy(ADstKey, 1, Pos('/', ADstKey) - 1);
    NewName := Copy(ADstKey, Pos('/', ADstKey) + 1, MaxInt);
  end
  else
  begin
    DstParentId := 'root';
    NewName := ADstKey;
  end;
  
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', SrcDriveId);
    Body.AddPair('file_id', ASrcKey);
    Body.AddPair('to_drive_id', DstDriveId);
    Body.AddPair('to_parent_file_id', DstParentId);
    Body.AddPair('new_name', NewName);
    Body.AddPair('auto_rename', TJSONBool.Create(True));
    
    Resp := PostJson('/v2/file/copy', Body.ToJSON);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', '');
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  DriveId, ParentId, FolderName: string;
begin
  DriveId := ABucket;
  if DriveId = '' then DriveId := FConfig.DriveId;
  
  if Pos('/', APath) > 0 then
  begin
    ParentId := Copy(APath, 1, Pos('/', APath) - 1);
    FolderName := Copy(APath, Pos('/', APath) + 1, MaxInt);
  end
  else
  begin
    ParentId := 'root';
    FolderName := APath;
  end;
  
  Result := CreateFolder(DriveId, ParentId, FolderName);
end;

function TAliyunDriveClient.ListBuckets: TArray<string>;
var
  Resp: IHTTPResponse;
  J: TJSONValue;
  Arr: TJSONArray;
  I: Integer;
begin
  // 优先通过 API 查询；失败则回退到配置值
  try
    Resp := PostJson('/v2/drive/list_my_drives', '{}');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      J := TJSONObject.ParseJSONValue(Resp.ContentAsString);
      try
        if (J is TJSONObject) and TJSONObject(J).TryGetValue<TJSONArray>('items', Arr) then
        begin
          SetLength(Result, Arr.Count);
          for I := 0 to Arr.Count - 1 do
            Result[I] := TJSONObject(Arr.Items[I]).GetValue<string>('drive_id', '');
          Exit;
        end;
      finally
        J.Free;
      end;
    end;
  except
    // ignore and fallback
  end;

  if FConfig.DriveId <> '' then
  begin
    SetLength(Result, 1);
    Result[0] := FConfig.DriveId;
  end
  else
    SetLength(Result, 0);
end;

procedure TAliyunDriveClient.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
end;

procedure TAliyunDriveClient.Cancel;
begin
  FCancelled := True;
end;

procedure TAliyunDriveClient.Reset;
begin
  FCancelled := False;
end;

function TAliyunDriveClient.ApiBase: string;
begin
  Result := 'https://' + FConfig.DomainId + '.api.aliyunpds.com';
end;

function TAliyunDriveClient.AuthHeaders: TNetHeaders;
begin
  SetLength(Result, 2);
  Result[0].Name := 'Content-Type';
  Result[0].Value := 'application/json; charset=UTF-8';
  Result[1].Name := 'Authorization';
  Result[1].Value := 'Bearer ' + FConfig.AccessToken;
end;

function TAliyunDriveClient.PostJson(const APath: string; const AJson: string): IHTTPResponse;
var
  S: TStringStream;
  Headers: TNetHeaders;
begin
  Headers := AuthHeaders;
  S := TStringStream.Create(AJson, TEncoding.UTF8);
  try
    Result := FHttp.Post(ApiBase + APath, S, nil, Headers);
  finally
    S.Free;
  end;
end;

function TAliyunDriveClient.ListChildren(const ADriveId, AParentFileId: string): TArray<TCloudObject>;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONValue;
  Arr: TJSONArray;
  I: Integer;
  Obj: TCloudObject;
  IsFolder: Boolean;
begin
  SetLength(Result, 0);
  if (FConfig.DomainId = '') or (FConfig.AccessToken = '') then Exit;
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', ADriveId);
    Body.AddPair('parent_file_id', AParentFileId);
    Resp := PostJson('/v2/file/list', Body.ToJSON);
    if not Assigned(Resp) then Exit;
    if (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then Exit;
    J := TJSONObject.ParseJSONValue(Resp.ContentAsString);
    try
      if (J is TJSONObject) and TJSONObject(J).TryGetValue<TJSONArray>('items', Arr) then
      begin
        SetLength(Result, Arr.Count);
        for I := 0 to Arr.Count - 1 do
        begin
          Obj.Clear;
          var Itm := Arr.Items[I] as TJSONObject;
          var Name := Itm.GetValue<string>('name', '');
          var Size := Itm.GetValue<Int64>('size', 0);
          var TypeStr := Itm.GetValue<string>('type', 'file');
          var FileId := Itm.GetValue<string>('file_id', '');
          Obj.Key := Name;
          Obj.DisplayName := Name;
          Obj.Size := Size;
          Obj.ETag := FileId; // 约定：Aliyun 使用 ETag 存储 file_id
          IsFolder := SameText(TypeStr, 'folder');
          if IsFolder then
            Obj.ObjectType := cotDirectory
          else
            Obj.ObjectType := cotFile;
          Result[I] := Obj;
        end;
      end;
    finally
      J.Free;
    end;
  finally
    Body.Free;
  end;
end;

class function TAliyunDriveClient.BuildAuthorizeUrl(const ADomainId, AClientId, ARedirectURI,
  ACodeChallenge, AState: string): string;
var
  Q: string;
  Enc: TURLEncoding;
begin
  // NOTE: 端点与参数名基于 PDS OAuth2; 若发生变化，集中在此调整
  Enc := TURLEncoding.Create;
  try
    Q := Format('client_id=%s&redirect_uri=%s&response_type=code&code_challenge=%s&code_challenge_method=S256&scope=openid&state=%s',
      [Enc.Encode(AClientId), Enc.Encode(ARedirectURI),
       Enc.Encode(ACodeChallenge), Enc.Encode(AState)]);
    Result := 'https://' + ADomainId + '.api.aliyunpds.com' + '/v2/oauth/authorize?' + Q;
  finally
    Enc.Free;
  end;
end;

function TAliyunDriveClient.ExchangeCodeForToken(const ACode, ACodeVerifier, AClientId, ARedirectURI: string): TCloudResult;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONObject;
  AccessToken, RefreshToken: string;
  ExpiresIn: Integer;
  Headers: TNetHeaders;
  S: TStringStream;
begin
  if FConfig.DomainId = '' then
    Exit(TCloudResult.Fail('CONFIG_REQUIRED', 'DomainId is empty'));

  Body := TJSONObject.Create;
  try
    Body.AddPair('grant_type', 'authorization_code');
    Body.AddPair('code', ACode);
    Body.AddPair('code_verifier', ACodeVerifier);
    Body.AddPair('client_id', AClientId);
    Body.AddPair('redirect_uri', ARedirectURI);

    // token 端点不需要 Authorization: Bearer
    Headers := nil;
    S := TStringStream.Create(Body.ToJSON, TEncoding.UTF8);
    try
      SetLength(Headers, 1);
      Headers[0].Name := 'Content-Type';
      Headers[0].Value := 'application/json; charset=UTF-8';
      Resp := FHttp.Post(ApiBase + '/v2/oauth/token', S, nil, Headers);
    finally
      S.Free;
    end;

    if not Assigned(Resp) then
      Exit(TCloudResult.Fail('NO_RESPONSE', 'No response'));

    if (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.ContentAsString()));

    J := TJSONObject.ParseJSONValue(Resp.ContentAsString()) as TJSONObject;
    try
      if not Assigned(J) then
        Exit(TCloudResult.Fail('INVALID_JSON', 'Cannot parse token response'));

      AccessToken := J.GetValue<string>('access_token', '');
      RefreshToken := J.GetValue<string>('refresh_token', '');
      ExpiresIn := J.GetValue<Integer>('expires_in', 0);

      if AccessToken = '' then
        Exit(TCloudResult.Fail('NO_TOKEN', 'access_token is empty'));

      FConfig.AccessToken := AccessToken;
      if RefreshToken <> '' then
        FConfig.RefreshToken := RefreshToken;
      if ExpiresIn > 0 then
        FConfig.TokenExpiresAt := Now + (ExpiresIn / 86400);

      Result := TCloudResult.OK;
    finally
      J.Free;
    end;
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.RefreshAccessToken(const ARefreshToken, AClientId: string): TCloudResult;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONObject;
  AccessToken, NewRefresh: string;
  ExpiresIn: Integer;
  Headers: TNetHeaders;
  S: TStringStream;
begin
  Body := TJSONObject.Create;
  try
    Body.AddPair('grant_type', 'refresh_token');
    Body.AddPair('refresh_token', ARefreshToken);
    Body.AddPair('client_id', AClientId);

    Headers := nil;
    S := TStringStream.Create(Body.ToJSON, TEncoding.UTF8);
    try
      SetLength(Headers, 1);
      Headers[0].Name := 'Content-Type';
      Headers[0].Value := 'application/json; charset=UTF-8';
      Resp := FHttp.Post(ApiBase + '/v2/oauth/token', S, nil, Headers);
    finally
      S.Free;
    end;

    if (Resp = nil) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('HTTP_' + IfThen(Assigned(Resp), Resp.StatusCode.ToString, '0'),
        IfThen(Assigned(Resp), Resp.ContentAsString, 'No response')));

    J := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      if not Assigned(J) then
        Exit(TCloudResult.Fail('INVALID_JSON', 'Cannot parse token response'));
      AccessToken := J.GetValue<string>('access_token', '');
      NewRefresh := J.GetValue<string>('refresh_token', '');
      ExpiresIn := J.GetValue<Integer>('expires_in', 0);
      if AccessToken = '' then
        Exit(TCloudResult.Fail('NO_TOKEN', 'access_token is empty'));

      FConfig.AccessToken := AccessToken;
      if NewRefresh <> '' then
        FConfig.RefreshToken := NewRefresh;
      if ExpiresIn > 0 then
        FConfig.TokenExpiresAt := Now + (ExpiresIn / 86400);
      Result := TCloudResult.OK;
    finally
      J.Free;
    end;
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.GetDownloadUrl(const ADriveId, AFileId: string): string;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONObject;
begin
  Result := '';
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', ADriveId);
    Body.AddPair('file_id', AFileId);
    Resp := PostJson('/v2/file/get_download_url', Body.ToJSON);
    if not Assigned(Resp) then Exit;
    if (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then Exit;
    J := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      if Assigned(J) then
        Result := J.GetValue<string>('url', '');
    finally
      J.Free;
    end;
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.DownloadFileById(const ADriveId, AFileId, ALocalPath: string): TCloudResult;
var
  Url: string;
  FS: TFileStream;
  Resp: IHTTPResponse;
begin
  Result := TCloudResult.Fail('INIT', '');
  Url := GetDownloadUrl(ADriveId, AFileId);
  if Url = '' then
    Exit(TCloudResult.Fail('NO_URL', 'Failed to obtain download url'));
  TDirectory.CreateDirectory(ExtractFileDir(ALocalPath));
  FS := TFileStream.Create(ALocalPath, fmCreate);
  try
    Resp := FHttp.Get(Url, FS);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.StatusText)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', '');
  finally
    FS.Free;
  end;
end;

function TAliyunDriveClient.UploadFile(const ADriveId, AParentFileId, AFileName, ALocalPath: string): TCloudUploadResult;
var
  Body: TJSONObject;
  PartInfo: TJSONObject;
  PartInfoList: TJSONArray;
  Resp: IHTTPResponse;
  J: TJSONObject;
  UploadUrl, FileId, UploadId: string;
  FS: TFileStream;
  FileSize: Int64;
  Headers: TNetHeaders;
begin
  Result.Success := False;
  Result.ETag := '';
  Result.VersionId := '';
  Result.ErrorCode := '';
  Result.ErrorMessage := '';

  if not TFile.Exists(ALocalPath) then
  begin
    Result.ErrorCode := 'FILE_NOT_FOUND';
    Result.ErrorMessage := 'Local file not found: ' + ALocalPath;
    Exit;
  end;

  FileSize := TFile.GetSize(ALocalPath);

  // Step 1: Create file (get upload_url)
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', ADriveId);
    Body.AddPair('parent_file_id', AParentFileId);
    Body.AddPair('name', AFileName);
    Body.AddPair('type', 'file');
    Body.AddPair('check_name_mode', 'auto_rename');  // 同名自动重命名
    Body.AddPair('size', TJSONNumber.Create(FileSize));

    // 对于小文件，使用单分片上传
    PartInfoList := TJSONArray.Create;
    PartInfo := TJSONObject.Create;
    PartInfo.AddPair('part_number', TJSONNumber.Create(1));
    PartInfoList.AddElement(PartInfo);
    Body.AddPair('part_info_list', PartInfoList);

    Resp := PostJson('/v2/file/create', Body.ToJSON);
    if not Assigned(Resp) then
    begin
      Result.ErrorCode := 'NO_RESPONSE';
      Result.ErrorMessage := 'No response from create file API';
      Exit;
    end;

    if (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
    begin
      Result.ErrorCode := 'HTTP_' + Resp.StatusCode.ToString;
      Result.ErrorMessage := Resp.ContentAsString;
      Exit;
    end;

    J := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    if not Assigned(J) then
    begin
      Result.ErrorCode := 'INVALID_JSON';
      Result.ErrorMessage := 'Cannot parse create response';
      Exit;
    end;
    try
      FileId := J.GetValue<string>('file_id', '');
      UploadId := J.GetValue<string>('upload_id', '');

      // 获取 part_info_list[0].upload_url
      var PartArr: TJSONArray;
      if J.TryGetValue<TJSONArray>('part_info_list', PartArr) and (PartArr.Count > 0) then
        UploadUrl := TJSONObject(PartArr.Items[0]).GetValue<string>('upload_url', '')
      else
        UploadUrl := '';

      if (FileId = '') or (UploadUrl = '') then
      begin
        Result.ErrorCode := 'NO_UPLOAD_URL';
        Result.ErrorMessage := 'Missing file_id or upload_url';
        Exit;
      end;
    finally
      J.Free;
    end;
  finally
    Body.Free;
  end;

  // Step 2: Upload file content to upload_url
  FS := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Headers, 0);  // upload_url 是预签名 URL，不需要 Authorization
    Resp := FHttp.Put(UploadUrl, FS, nil, Headers);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
    begin
      Result.ErrorCode := 'UPLOAD_FAILED';
      Result.ErrorMessage := IfThen(Assigned(Resp), 'HTTP ' + Resp.StatusCode.ToString + ': ' + Resp.ContentAsString, 'No response');
      Exit;
    end;
  finally
    FS.Free;
  end;

  // Step 3: Complete upload
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', ADriveId);
    Body.AddPair('file_id', FileId);
    Body.AddPair('upload_id', UploadId);

    Resp := PostJson('/v2/file/complete', Body.ToJSON);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Result.Success := True;
      Result.ETag := FileId;
    end
    else
    begin
      Result.ErrorCode := 'COMPLETE_FAILED';
      Result.ErrorMessage := IfThen(Assigned(Resp), Resp.ContentAsString, 'No response');
    end;
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.CreateFolder(const ADriveId, AParentFileId, AFolderName: string): TCloudResult;
var
  Body: TJSONObject;
  Resp: IHTTPResponse;
  J: TJSONObject;
  FileId: string;
begin
  Body := TJSONObject.Create;
  try
    Body.AddPair('drive_id', ADriveId);
    Body.AddPair('parent_file_id', AParentFileId);
    Body.AddPair('name', AFolderName);
    Body.AddPair('type', 'folder');
    Body.AddPair('check_name_mode', 'refuse');  // 同名拒绝创建

    Resp := PostJson('/v2/file/create', Body.ToJSON);
    if not Assigned(Resp) then
      Exit(TCloudResult.Fail('NO_RESPONSE', 'No response'));

    if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      J := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Assigned(J) then
          FileId := J.GetValue<string>('file_id', '');
        Result := TCloudResult.OK;
        Result.ErrorMessage := FileId;  // 返回 folder file_id
      finally
        J.Free;
      end;
    end
    else if Resp.StatusCode = 409 then
      Result := TCloudResult.OK  // 文件夹已存在，视为成功
    else
      Result := TCloudResult.Fail('HTTP_' + Resp.StatusCode.ToString, Resp.ContentAsString);
  finally
    Body.Free;
  end;
end;

function TAliyunDriveClient.InitiateMultipartUpload(const ABucket, AKey: string): string;
begin
  NotImplemented;
end;

function TAliyunDriveClient.UploadPart(const ABucket, AKey, AUploadId: string; APartNumber: Integer; AStream: TStream): string;
begin
  NotImplemented;
end;

function TAliyunDriveClient.CompleteMultipartUpload(const ABucket, AKey, AUploadId: string; const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
begin
  NotImplemented;
end;

function TAliyunDriveClient.AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
begin
  NotImplemented;
end;

function TAliyunDriveClient.DownloadRange(const ABucket, AKey: string; AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
begin
  NotImplemented;
end;

end.
