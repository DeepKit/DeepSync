unit uGoogleDriveClient;

{$REGION 'Documentation'}
/// <summary>
/// Google Drive 客户端实现
/// 使用 Google Drive API v3 进行文件操作
/// 支持 OAuth 2.0 + PKCE 认证
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient, System.JSON, System.NetEncoding,
  System.StrUtils, System.IOUtils, System.DateUtils,
  uCloudStorageInterface;

const
  GOOGLE_AUTH_URL = 'https://accounts.google.com/o/oauth2/v2/auth';
  GOOGLE_TOKEN_URL = 'https://oauth2.googleapis.com/token';
  DRIVE_API_BASE = 'https://www.googleapis.com/drive/v3';
  DRIVE_UPLOAD_BASE = 'https://www.googleapis.com/upload/drive/v3';

type
  /// <summary>Google Drive 配置</summary>
  TGoogleDriveConfig = class(TCloudStorageConfig)
  private
    FClientId: string;
    FClientSecret: string;
    FRedirectUri: string;
    FAccessToken: string;
    FRefreshToken: string;
    FTokenExpiresAt: TDateTime;
    FRootFolderId: string;
  public
    constructor Create; reintroduce;
    property ClientId: string read FClientId write FClientId;
    property ClientSecret: string read FClientSecret write FClientSecret;
    property RedirectUri: string read FRedirectUri write FRedirectUri;
    property AccessToken: string read FAccessToken write FAccessToken;
    property RefreshToken: string read FRefreshToken write FRefreshToken;
    property TokenExpiresAt: TDateTime read FTokenExpiresAt write FTokenExpiresAt;
    property RootFolderId: string read FRootFolderId write FRootFolderId;
  end;

  /// <summary>Google Drive 客户端</summary>
  TGoogleDriveClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  private
    FConfig: TGoogleDriveConfig;
    FOwnsConfig: Boolean;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    FHttp: THTTPClient;
  private
    function AuthHeaders: TNetHeaders;
    function DriveGet(const APath: string; const AParams: string = ''): IHTTPResponse;
    function DrivePost(const APath: string; const ABody: string = ''): IHTTPResponse;
    function DrivePatch(const APath: string; const ABody: string = ''): IHTTPResponse;
    function DriveDelete(const APath: string): IHTTPResponse;
    function ParseDriveItem(AJson: TJSONObject): TCloudObject;
    function GetRootFolderId: string;
    function CheckCancelled: Boolean;
    procedure ReportProgress(ACurrent, ATotal: Int64);
    function UploadMultipart(const AParentId, AFileName: string; AStream: TStream;
      const AContentType: string): IHTTPResponse;
  public
    constructor Create(AConfig: TGoogleDriveConfig; AOwnsConfig: Boolean = True);
    destructor Destroy; override;

    // OAuth2 helpers
    class function BuildAuthorizeUrl(const AClientId, ARedirectUri, ACodeChallenge, AState: string;
      const AScopes: string = 'https://www.googleapis.com/auth/drive.file'): string; static;
    function ExchangeCodeForToken(const ACode, ACodeVerifier: string): TCloudResult;
    function RefreshAccessToken: TCloudResult;

    // Google Drive specific helpers
    function ListChildren(AFolderId: string): TArray<TCloudObject>;
    function CreateFolder(const AParentId, AName: string): string;
    function GetOrCreateFolder(const AParentId, AName: string): string;
    function SearchFiles(const AQuery: string): TArray<TCloudObject>;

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
    function CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
      const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
    function AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
    function DownloadRange(const ABucket, AKey: string; AStartByte, AEndByte: Int64;
      AStream: TStream): TCloudResult;

    property Config: TGoogleDriveConfig read FConfig;
  end;

implementation

{ TGoogleDriveConfig }

constructor TGoogleDriveConfig.Create;
begin
  inherited Create(cstGoogleDrive);
  FClientId := '';
  FClientSecret := '';
  FRedirectUri := 'http://localhost';
  FAccessToken := '';
  FRefreshToken := '';
  FTokenExpiresAt := 0;
  FRootFolderId := 'root';
end;

{ TGoogleDriveClient }

constructor TGoogleDriveClient.Create(AConfig: TGoogleDriveConfig; AOwnsConfig: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FOnProgress := nil;
  FCancelled := False;
  FHttp := THTTPClient.Create;
  FHttp.UserAgent := 'OmniSync/1.1 (+GoogleDrive)';
  FHttp.ConnectionTimeout := 30000;
  FHttp.ResponseTimeout := 120000;
end;

destructor TGoogleDriveClient.Destroy;
begin
  FHttp.Free;
  if FOwnsConfig then
    FConfig.Free;
  inherited;
end;

function TGoogleDriveClient.AuthHeaders: TNetHeaders;
begin
  SetLength(Result, 1);
  Result[0] := TNameValuePair.Create('Authorization', 'Bearer ' + FConfig.AccessToken);
end;

function TGoogleDriveClient.GetStorageType: TCloudStorageType;
begin
  Result := cstGoogleDrive;
end;

function TGoogleDriveClient.GetRootFolderId: string;
begin
  if Trim(FConfig.RootFolderId) <> '' then
    Result := Trim(FConfig.RootFolderId)
  else
    Result := 'root';
end;

function TGoogleDriveClient.CheckCancelled: Boolean;
begin
  Result := FCancelled;
end;

procedure TGoogleDriveClient.ReportProgress(ACurrent, ATotal: Int64);
var
  Cancel: Boolean;
begin
  if Assigned(FOnProgress) then
  begin
    Cancel := False;
    FOnProgress(ACurrent, ATotal, Cancel);
    if Cancel then
      FCancelled := True;
  end;
end;

function TGoogleDriveClient.DriveGet(const APath: string; const AParams: string): IHTTPResponse;
var
  URL: string;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;

  URL := DRIVE_API_BASE + APath;
  if AParams <> '' then
    URL := URL + '?' + AParams;
  Result := FHttp.Get(URL, nil, AuthHeaders);
end;

function TGoogleDriveClient.DrivePost(const APath: string; const ABody: string): IHTTPResponse;
var
  Content: TStringStream;
  Headers: TNetHeaders;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;

  Content := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    Content.Position := 0;
    Headers := AuthHeaders + [TNameValuePair.Create('Content-Type', 'application/json; charset=UTF-8')];
    Result := FHttp.Post(DRIVE_API_BASE + APath, Content, nil, Headers);
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.DrivePatch(const APath: string; const ABody: string): IHTTPResponse;
var
  Content: TStringStream;
  Headers: TNetHeaders;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;

  Content := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    Content.Position := 0;
    Headers := AuthHeaders + [TNameValuePair.Create('Content-Type', 'application/json; charset=UTF-8')];
    Result := FHttp.Patch(DRIVE_API_BASE + APath, Content, nil, Headers);
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.DriveDelete(const APath: string): IHTTPResponse;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;
  Result := FHttp.Delete(DRIVE_API_BASE + APath, nil, AuthHeaders);
end;

function TGoogleDriveClient.ParseDriveItem(AJson: TJSONObject): TCloudObject;
var
  MimeType: string;
begin
  Result := Default(TCloudObject);
  Result.Metadata := TDictionary<string, string>.Create;
  Result.Key := AJson.GetValue<string>('id', '');
  Result.DisplayName := AJson.GetValue<string>('name', '');
  MimeType := AJson.GetValue<string>('mimeType', '');

  if MimeType = 'application/vnd.google-apps.folder' then
  begin
    Result.ObjectType := cotDirectory;
    Result.Size := 0;
  end
  else
  begin
    Result.ObjectType := cotFile;
    Result.Size := AJson.GetValue<Int64>('size', 0);
  end;

  if AJson.GetValue('modifiedTime') <> nil then
    Result.LastModified := ISO8601ToDate(AJson.GetValue<string>('modifiedTime', ''), False);

  Result.ETag := AJson.GetValue<string>('md5Checksum', '');
  Result.ContentType := MimeType;
end;

function TGoogleDriveClient.UploadMultipart(const AParentId, AFileName: string; AStream: TStream;
  const AContentType: string): IHTTPResponse;
const
  Boundary = 'omnisync_google_drive_boundary';
var
  Body: TMemoryStream;
  Json: TJSONObject;
  Parents: TJSONArray;
  Prefix: UTF8String;
  Suffix: UTF8String;
  Headers: TNetHeaders;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;

  Json := TJSONObject.Create;
  Body := TMemoryStream.Create;
  try
    Json.AddPair('name', AFileName);
    if Trim(AParentId) <> '' then
    begin
      Parents := TJSONArray.Create;
      Parents.Add(AParentId);
      Json.AddPair('parents', Parents);
    end;

    Prefix := UTF8String(
      '--' + Boundary + #13#10 +
      'Content-Type: application/json; charset=UTF-8' + #13#10#13#10 +
      Json.ToJSON + #13#10 +
      '--' + Boundary + #13#10 +
      'Content-Type: ' + IfThen(AContentType <> '', AContentType, 'application/octet-stream') +
      #13#10#13#10
    );
    Body.WriteBuffer(Pointer(Prefix)^, Length(Prefix));

    AStream.Position := 0;
    Body.CopyFrom(AStream, AStream.Size);

    Suffix := UTF8String(#13#10 + '--' + Boundary + '--' + #13#10);
    Body.WriteBuffer(Pointer(Suffix)^, Length(Suffix));
    Body.Position := 0;

    Headers := AuthHeaders + [
      TNameValuePair.Create('Content-Type', 'multipart/related; boundary=' + Boundary)
    ];
    Result := FHttp.Post(DRIVE_UPLOAD_BASE + '/files?uploadType=multipart', Body, nil, Headers);
  finally
    Json.Free;
    Body.Free;
  end;
end;

class function TGoogleDriveClient.BuildAuthorizeUrl(const AClientId, ARedirectUri,
  ACodeChallenge, AState: string; const AScopes: string): string;
begin
  Result := GOOGLE_AUTH_URL + '?' +
    'client_id=' + TNetEncoding.URL.Encode(AClientId) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(ARedirectUri) +
    '&response_type=code' +
    '&scope=' + TNetEncoding.URL.Encode(AScopes) +
    '&code_challenge=' + TNetEncoding.URL.Encode(ACodeChallenge) +
    '&code_challenge_method=S256' +
    '&state=' + TNetEncoding.URL.Encode(AState) +
    '&access_type=offline' +
    '&prompt=consent';
end;

function TGoogleDriveClient.ExchangeCodeForToken(const ACode, ACodeVerifier: string): TCloudResult;
var
  Params: TStringList;
  Content: TStringStream;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  Result := Default(TCloudResult);

  Params := TStringList.Create;
  try
    Params.Add('code=' + TNetEncoding.URL.Encode(ACode));
    Params.Add('client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId));
    if Trim(FConfig.ClientSecret) <> '' then
      Params.Add('client_secret=' + TNetEncoding.URL.Encode(FConfig.ClientSecret));
    Params.Add('redirect_uri=' + TNetEncoding.URL.Encode(FConfig.RedirectUri));
    Params.Add('grant_type=authorization_code');
    Params.Add('code_verifier=' + TNetEncoding.URL.Encode(ACodeVerifier));

    Content := TStringStream.Create(StringReplace(Params.Text, sLineBreak, '&', [rfReplaceAll]),
      TEncoding.UTF8);
    try
      Content.Position := 0;
      Response := FHttp.Post(GOOGLE_TOKEN_URL, Content, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
    finally
      Content.Free;
    end;

    if Response.StatusCode = 200 then
    begin
      ResponseJson := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      try
        FConfig.AccessToken := ResponseJson.GetValue<string>('access_token', '');
        FConfig.RefreshToken := ResponseJson.GetValue<string>('refresh_token', FConfig.RefreshToken);
        if ResponseJson.GetValue('expires_in') <> nil then
          FConfig.TokenExpiresAt := Now + ResponseJson.GetValue<Integer>('expires_in', 0) / 86400;
        Result := TCloudResult.OK;
      finally
        ResponseJson.Free;
      end;
    end
    else
      Result := TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
  finally
    Params.Free;
  end;
end;

function TGoogleDriveClient.RefreshAccessToken: TCloudResult;
var
  Params: TStringList;
  Content: TStringStream;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  if FConfig.RefreshToken = '' then
    Exit(TCloudResult.Fail('AUTH_REQUIRED', 'No refresh token available'));

  Params := TStringList.Create;
  try
    Params.Add('client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId));
    if Trim(FConfig.ClientSecret) <> '' then
      Params.Add('client_secret=' + TNetEncoding.URL.Encode(FConfig.ClientSecret));
    Params.Add('refresh_token=' + TNetEncoding.URL.Encode(FConfig.RefreshToken));
    Params.Add('grant_type=refresh_token');

    Content := TStringStream.Create(StringReplace(Params.Text, sLineBreak, '&', [rfReplaceAll]),
      TEncoding.UTF8);
    try
      Content.Position := 0;
      Response := FHttp.Post(GOOGLE_TOKEN_URL, Content, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
    finally
      Content.Free;
    end;

    if Response.StatusCode = 200 then
    begin
      ResponseJson := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      try
        FConfig.AccessToken := ResponseJson.GetValue<string>('access_token', '');
        if ResponseJson.GetValue('expires_in') <> nil then
          FConfig.TokenExpiresAt := Now + ResponseJson.GetValue<Integer>('expires_in', 0) / 86400;
        Result := TCloudResult.OK;
      finally
        ResponseJson.Free;
      end;
    end
    else
      Result := TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
  finally
    Params.Free;
  end;
end;

function TGoogleDriveClient.TestConnection: TCloudResult;
var
  Response: IHTTPResponse;
begin
  if Trim(FConfig.AccessToken) = '' then
    Exit(TCloudResult.Fail('AUTH_REQUIRED', 'Access token is empty'));

  try
    Response := DriveGet('/files/root', 'fields=id,name');
    if (Response.StatusCode >= 200) and (Response.StatusCode < 300) then
      Result := TCloudResult.OK
    else
      Result := TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TGoogleDriveClient.ListObjects(const ABucket, APrefix: string;
  const AOptions: TCloudListOptions): TCloudListResult;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
  FilesArr: TJSONArray;
  FolderId, Params: string;
  I: Integer;
begin
  Result := Default(TCloudListResult);

  FolderId := Trim(ABucket);
  if FolderId = '' then
    FolderId := GetRootFolderId;

  Params := 'q=' + TNetEncoding.URL.Encode('''' + FolderId + ''' in parents and trashed=false') +
    '&pageSize=' + IntToStr(AOptions.MaxKeys) +
    '&fields=nextPageToken,files(id,name,mimeType,size,modifiedTime,md5Checksum)' +
    '&orderBy=folder,name';
  if AOptions.ContinuationToken <> '' then
    Params := Params + '&pageToken=' + TNetEncoding.URL.Encode(AOptions.ContinuationToken);

  Response := DriveGet('/files', Params);
  if Response.StatusCode <> 200 then
    Exit;

  Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
  try
    if Json.GetValue('nextPageToken') <> nil then
    begin
      Result.IsTruncated := True;
      Result.NextContinuationToken := Json.GetValue<string>('nextPageToken', '');
    end;

    FilesArr := Json.GetValue<TJSONArray>('files');
    if FilesArr <> nil then
    begin
      SetLength(Result.Objects, FilesArr.Count);
      for I := 0 to FilesArr.Count - 1 do
        Result.Objects[I] := ParseDriveItem(FilesArr.Items[I] as TJSONObject);
      Result.TotalCount := FilesArr.Count;
    end;
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
begin
  Result := Default(TCloudObject);
  Response := DriveGet('/files/' + TNetEncoding.URL.Encode(AKey),
    'fields=id,name,mimeType,size,modifiedTime,md5Checksum');
  if Response.StatusCode <> 200 then
    Exit;

  Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
  try
    Result := ParseDriveItem(Json);
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Response: IHTTPResponse;
begin
  Response := DriveGet('/files/' + TNetEncoding.URL.Encode(AKey), 'fields=id');
  Result := Response.StatusCode = 200;
end;

function TGoogleDriveClient.DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
var
  Stream: TFileStream;
begin
  ForceDirectories(ExtractFilePath(ALocalPath));
  Stream := TFileStream.Create(ALocalPath, fmCreate);
  try
    Result := DownloadToStream(ABucket, AKey, Stream);
  finally
    Stream.Free;
  end;
end;

function TGoogleDriveClient.DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
var
  Response: IHTTPResponse;
begin
  Result := Default(TCloudResult);
  if CheckCancelled then
    Exit(TCloudResult.Fail('CANCELLED', 'Operation cancelled'));

  Response := DriveGet('/files/' + TNetEncoding.URL.Encode(AKey), 'alt=media');
  if Response.StatusCode <> 200 then
    Exit(TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString));

  if Assigned(Response.ContentStream) then
  begin
    Response.ContentStream.Position := 0;
    AStream.CopyFrom(Response.ContentStream, 0);
  end;
  AStream.Position := 0;
  ReportProgress(AStream.Size, AStream.Size);
  Result := TCloudResult.OK;
end;

function TGoogleDriveClient.UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
  try
    Result := UploadFromStream(ABucket, AKey, Stream);
  finally
    Stream.Free;
  end;
end;

function TGoogleDriveClient.UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
var
  Response: IHTTPResponse;
  ParentId, FileName: string;
begin
  if CheckCancelled then
    Exit(TCloudUploadResult.Fail('CANCELLED', 'Operation cancelled'));

  ParentId := Trim(ABucket);
  if ParentId = '' then
    ParentId := GetRootFolderId;
  FileName := ExtractFileName(AKey);
  if FileName = '' then
    FileName := AKey;

  Response := UploadMultipart(ParentId, FileName, AStream, 'application/octet-stream');
  if (Response.StatusCode = 200) or (Response.StatusCode = 201) then
  begin
    ReportProgress(AStream.Size, AStream.Size);
    Result := TCloudUploadResult.OK;
  end
  else
    Result := TCloudUploadResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
end;

function TGoogleDriveClient.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Response: IHTTPResponse;
begin
  Response := DriveDelete('/files/' + TNetEncoding.URL.Encode(AKey));
  if Response.StatusCode = 204 then
    Result := TCloudResult.OK
  else
    Result := TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
end;

function TGoogleDriveClient.DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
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

function TGoogleDriveClient.CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
var
  Json: TJSONObject;
  Response: IHTTPResponse;
  ParentId: string;
  Parents: TJSONArray;
begin
  ParentId := Trim(ADstBucket);
  if ParentId = '' then
    ParentId := GetRootFolderId;

  Json := TJSONObject.Create;
  try
    Json.AddPair('name', ExtractFileName(ADstKey));
    Parents := TJSONArray.Create;
    Parents.Add(ParentId);
    Json.AddPair('parents', Parents);
    Response := DrivePost('/files/' + TNetEncoding.URL.Encode(ASrcKey) + '/copy', Json.ToJSON);
    if (Response.StatusCode = 200) or (Response.StatusCode = 201) then
      Result := TCloudResult.OK
    else
      Result := TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString);
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  FolderId: string;
  ParentId: string;
begin
  ParentId := Trim(ABucket);
  if ParentId = '' then
    ParentId := GetRootFolderId;
  FolderId := CreateFolder(ParentId, APath);
  if FolderId <> '' then
    Result := TCloudResult.OK
  else
    Result := TCloudResult.Fail('CREATE_FAILED', 'Failed to create folder');
end;

function TGoogleDriveClient.ListBuckets: TArray<string>;
begin
  SetLength(Result, 1);
  Result[0] := GetRootFolderId;
end;

procedure TGoogleDriveClient.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
end;

procedure TGoogleDriveClient.Cancel;
begin
  FCancelled := True;
end;

procedure TGoogleDriveClient.Reset;
begin
  FCancelled := False;
end;

function TGoogleDriveClient.InitiateMultipartUpload(const ABucket, AKey: string): string;
begin
  Result := '';
end;

function TGoogleDriveClient.UploadPart(const ABucket, AKey, AUploadId: string;
  APartNumber: Integer; AStream: TStream): string;
begin
  Result := '';
end;

function TGoogleDriveClient.CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
  const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
begin
  Result := TCloudUploadResult.Fail('NOT_IMPLEMENTED', 'Google Drive multipart session upload is not implemented');
end;

function TGoogleDriveClient.AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
begin
  Result := TCloudResult.Fail('NOT_IMPLEMENTED', 'Google Drive multipart session upload is not implemented');
end;

function TGoogleDriveClient.DownloadRange(const ABucket, AKey: string; AStartByte,
  AEndByte: Int64; AStream: TStream): TCloudResult;
var
  Headers: TNetHeaders;
  Response: IHTTPResponse;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - (5 / 1440)) then
    RefreshAccessToken;

  Headers := AuthHeaders + [
    TNameValuePair.Create('Range', Format('bytes=%d-%d', [AStartByte, AEndByte]))
  ];
  Response := FHttp.Get(DRIVE_API_BASE + '/files/' + TNetEncoding.URL.Encode(AKey) + '?alt=media',
    nil, Headers);
  if (Response.StatusCode <> 206) and (Response.StatusCode <> 200) then
    Exit(TCloudResult.Fail(IntToStr(Response.StatusCode), Response.ContentAsString));

  if Assigned(Response.ContentStream) then
  begin
    Response.ContentStream.Position := 0;
    AStream.CopyFrom(Response.ContentStream, 0);
  end;
  Result := TCloudResult.OK;
end;

function TGoogleDriveClient.ListChildren(AFolderId: string): TArray<TCloudObject>;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
  FilesArr: TJSONArray;
  Params: string;
  I: Integer;
begin
  SetLength(Result, 0);
  if Trim(AFolderId) = '' then
    AFolderId := GetRootFolderId;

  Params := 'q=' + TNetEncoding.URL.Encode('''' + AFolderId + ''' in parents and trashed=false') +
    '&fields=files(id,name,mimeType,size,modifiedTime,md5Checksum)' +
    '&orderBy=folder,name';
  Response := DriveGet('/files', Params);
  if Response.StatusCode <> 200 then
    Exit;

  Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
  try
    FilesArr := Json.GetValue<TJSONArray>('files');
    if FilesArr <> nil then
    begin
      SetLength(Result, FilesArr.Count);
      for I := 0 to FilesArr.Count - 1 do
        Result[I] := ParseDriveItem(FilesArr.Items[I] as TJSONObject);
    end;
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.CreateFolder(const AParentId, AName: string): string;
var
  Json: TJSONObject;
  Parents: TJSONArray;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  Result := '';
  Json := TJSONObject.Create;
  try
    Json.AddPair('name', AName);
    Json.AddPair('mimeType', 'application/vnd.google-apps.folder');
    if Trim(AParentId) <> '' then
    begin
      Parents := TJSONArray.Create;
      Parents.Add(AParentId);
      Json.AddPair('parents', Parents);
    end;

    Response := DrivePost('/files', Json.ToJSON);
    if (Response.StatusCode = 200) or (Response.StatusCode = 201) then
    begin
      ResponseJson := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      try
        Result := ResponseJson.GetValue<string>('id', '');
      finally
        ResponseJson.Free;
      end;
    end;
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.GetOrCreateFolder(const AParentId, AName: string): string;
var
  Children: TArray<TCloudObject>;
  Child: TCloudObject;
begin
  Result := '';
  Children := ListChildren(AParentId);
  for Child in Children do
    if (Child.ObjectType = cotDirectory) and SameText(Child.DisplayName, AName) then
      Exit(Child.Key);
  Result := CreateFolder(AParentId, AName);
end;

function TGoogleDriveClient.SearchFiles(const AQuery: string): TArray<TCloudObject>;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
  FilesArr: TJSONArray;
  I: Integer;
begin
  SetLength(Result, 0);
  Response := DriveGet('/files',
    'q=' + TNetEncoding.URL.Encode(AQuery) +
    '&fields=files(id,name,mimeType,size,modifiedTime,md5Checksum)');
  if Response.StatusCode <> 200 then
    Exit;

  Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
  try
    FilesArr := Json.GetValue<TJSONArray>('files');
    if FilesArr <> nil then
    begin
      SetLength(Result, FilesArr.Count);
      for I := 0 to FilesArr.Count - 1 do
        Result[I] := ParseDriveItem(FilesArr.Items[I] as TJSONObject);
    end;
  finally
    Json.Free;
  end;
end;

end.
