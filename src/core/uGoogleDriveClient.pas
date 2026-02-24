unit uGoogleDriveClient;

{$REGION 'Documentation'}
/// <summary>
/// Google Drive 客户端实现
/// 使用 Google Drive API v3 进行文件操作
/// 支持 OAuth 2.0 认证
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient, System.JSON, System.NetEncoding,
  System.StrUtils, System.IOUtils, System.DateUtils, System.Math,
  uCloudStorageInterface;

const
  GOOGLE_AUTH_URL = 'https://accounts.google.com/o/oauth2/v2/auth';
  GOOGLE_TOKEN_URL = 'https://oauth2.googleapis.com/token';
  DRIVE_API_BASE = 'https://www.googleapis.com/drive/v3';
  DRIVE_UPLOAD_BASE = 'https://www.googleapis.com/upload/drive/v3';
  
  // 分片上传阈值 (5MB)
  GOOGLE_UPLOAD_THRESHOLD = 5 * 1024 * 1024;
  // 分片大小 (5MB)
  GOOGLE_CHUNK_SIZE = 5 * 1024 * 1024;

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
    FRootFolderId: string;  // 可选，默认为 'root'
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
    function DriveUpload(const APath: string; AStream: TStream; const AContentType: string;
      const AUploadType: string = 'multipart'): IHTTPResponse;
    function ParseDriveItem(AJson: TJSONObject): TCloudObject;
    function GetRootFolderId: string;
    function CheckCancelled: Boolean;
    procedure ReportProgress(ACurrent, ATotal: Int64);
    function UploadLargeFile(const APath: string; AStream: TStream; AFileSize: Int64): TCloudUploadResult;
  public
    constructor Create(AConfig: TGoogleDriveConfig; AOwnsConfig: Boolean = True);
    destructor Destroy; override;

    // OAuth2 helpers
    class function BuildAuthorizeUrl(const AClientId, ARedirectUri, ACodeChallenge, AState: string;
      const AScopes: string = 'https://www.googleapis.com/auth/drive.file'): string; static;
    function ExchangeCodeForToken(const ACode: string): TCloudResult;
    function RefreshAccessToken: TCloudResult;

    // ICloudStorage implementation
    function ListObjects(const ABucket, APrefix: string; AMaxKeys: Integer = 100;
      const AContinuationToken: string = ''): TCloudListResult; overload;
    function ListObjects(const ABucket, APrefix: string; AMaxKeys: Integer;
      const AContinuationToken: string; out AResult: TCloudResult): TCloudListResult; overload;
    function GetObject(const ABucket, AKey: string; out AStream: TStream): TCloudResult;
    function PutObject(const ABucket, AKey: string; AStream: TStream;
      const AContentType: string = ''; const AMetadata: TDictionary<string, string> = nil): TCloudUploadResult;
    function DeleteObject(const ABucket, AKey: string): TCloudResult;
    function CopyObject(const ABucket, ASourceKey, ADestKey: string): TCloudResult;
    function GetObjectMetadata(const ABucket, AKey: string): TCloudObject;
    function CreateDirectory(const ABucket, APath: string): TCloudResult;
    function ObjectExists(const ABucket, AKey: string): Boolean;

    // Additional Google Drive specific methods
    function ListChildren(AFolderId: string): TArray<TCloudObject>;
    function CreateFolder(const AParentId, AName: string): string;
    function GetOrCreateFolder(const AParentId, AName: string): string;
    function SearchFiles(const AQuery: string): TArray<TCloudObject>;

    property Config: TGoogleDriveConfig read FConfig;
    property OnProgress: TCloudProgressEvent read FOnProgress write FOnProgress;
  end;

implementation

{ TGoogleDriveConfig }

constructor TGoogleDriveConfig.Create;
begin
  inherited;
  FRootFolderId := 'root';
end;

{ TGoogleDriveClient }

constructor TGoogleDriveClient.Create(AConfig: TGoogleDriveConfig; AOwnsConfig: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FCancelled := False;
  FHttp := THTTPClient.Create;
  FHttp.UserAgent := 'OmniSync/1.0';
end;

destructor TGoogleDriveClient.Destroy;
begin
  if FOwnsConfig then
    FConfig.Free;
  FHttp.Free;
  inherited;
end;

function TGoogleDriveClient.AuthHeaders: TNetHeaders;
begin
  Result := [
    TNetHeader.Create('Authorization', 'Bearer ' + FConfig.AccessToken)
  ];
end;

function TGoogleDriveClient.DriveGet(const APath: string; const AParams: string): IHTTPResponse;
var
  URL: string;
begin
  // Check token expiration and refresh if needed
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - 5/24/60) then
    RefreshAccessToken;

  URL := DRIVE_API_BASE + APath;
  if AParams <> '' then
    URL := URL + '?' + AParams;
    
  Result := FHttp.Get(URL, AuthHeaders);
end;

function TGoogleDriveClient.DrivePost(const APath: string; const ABody: string): IHTTPResponse;
var
  Content: TStringStream;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - 5/24/60) then
    RefreshAccessToken;

  Content := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    Content.Position := 0;
    Result := FHttp.Post(DRIVE_API_BASE + APath, Content, AuthHeaders);
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.DrivePatch(const APath: string; const ABody: string): IHTTPResponse;
var
  Content: TStringStream;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - 5/24/60) then
    RefreshAccessToken;

  Content := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    Content.Position := 0;
    Result := FHttp.Patch(DRIVE_API_BASE + APath, Content, AuthHeaders);
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.DriveDelete(const APath: string): IHTTPResponse;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - 5/24/60) then
    RefreshAccessToken;

  Result := FHttp.Delete(DRIVE_API_BASE + APath, AuthHeaders);
end;

function TGoogleDriveClient.DriveUpload(const APath: string; AStream: TStream;
  const AContentType: string; const AUploadType: string): IHTTPResponse;
var
  Headers: TNetHeaders;
begin
  if (FConfig.TokenExpiresAt > 0) and (Now >= FConfig.TokenExpiresAt - 5/24/60) then
    RefreshAccessToken;

  Headers := AuthHeaders;
  Headers := Headers + [
    TNetHeader.Create('Content-Type', AContentType),
    TNetHeader.Create('Upload-Type', AUploadType)
  ];
  
  Result := FHttp.Post(DRIVE_UPLOAD_BASE + APath, AStream, Headers);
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
  
  // Handle modification time
  if AJson.Contains('modifiedTime') then
    Result.LastModified := ISO8601ToDateTime(AJson.GetValue<string>('modifiedTime', ''));
    
  Result.ETag := AJson.GetValue<string>('md5Checksum', AJson.GetValue<string>('etag', ''));
  Result.ContentType := MimeType;
end;

function TGoogleDriveClient.GetRootFolderId: string;
begin
  if FConfig.RootFolderId <> '' then
    Result := FConfig.RootFolderId
  else
    Result := 'root';
end;

function TGoogleDriveClient.CheckCancelled: Boolean;
begin
  Result := FCancelled;
end;

procedure TGoogleDriveClient.ReportProgress(ACurrent, ATotal: Int64);
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, ACurrent, ATotal);
end;

function TGoogleDriveClient.UploadLargeFile(const APath: string; AStream: TStream;
  AFileSize: Int64): TCloudUploadResult;
var
  UploadURL: string;
  SessionStream: TStringStream;
  SessionJson: TJSONObject;
  SessionId: string;
  Chunk: TBytesStream;
  BytesRead, TotalUploaded: Int64;
begin
  Result := Default(TCloudUploadResult);
  
  // Create upload session
  SessionStream := TStringStream.Create('{"name": "' + ExtractFileName(APath) + '", "parents": ["' + GetRootFolderId + '"]}', TEncoding.UTF8);
  try
    SessionStream.Position := 0;
    UploadURL := DRIVE_UPLOAD_BASE + '/files?uploadType=resumable';
    
    // Get session URL from Location header
    FHttp.CustomRequest('POST', UploadURL, SessionStream, nil, AuthHeaders + [
      TNetHeader.Create('Content-Type', 'application/json')
    ]);
  finally
    SessionStream.Free;
  end;
  
  Result.Success := False;
  Result.ErrorMessage := 'Large file upload not fully implemented';
end;

class function TGoogleDriveClient.BuildAuthorizeUrl(const AClientId, ARedirectUri,
  ACodeChallenge, AState: string; const AScopes: string): string;
begin
  Result := GOOGLE_AUTH_URL + '?' +
    'client_id=' + TNetEncoding.URL.Encode(AClientId) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(ARedirectUri) +
    '&response_type=code' +
    '&scope=' + TNetEncoding.URL.Encode(AScopes) +
    '&code_challenge=' + ACodeChallenge +
    '&code_challenge_method=S256' +
    '&state=' + TNetEncoding.URL.Encode(AState) +
    '&access_type=offline';
end;

function TGoogleDriveClient.ExchangeCodeForToken(const ACode: string): TCloudResult;
var
  Content: TStringStream;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  Result := Default(TCloudResult);
  
  Content := TStringStream.Create(
    'code=' + TNetEncoding.URL.Encode(ACode) +
    '&client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId) +
    '&client_secret=' + TNetEncoding.URL.Encode(FConfig.ClientSecret) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(FConfig.RedirectUri) +
    '&grant_type=authorization_code',
    TEncoding.UTF8
  );
  try
    Content.Position := 0;
    Response := FHttp.Post(GOOGLE_TOKEN_URL, Content);
    
    if Response.StatusCode = 200 then
    begin
      ResponseJson := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      try
        FConfig.AccessToken := ResponseJson.GetValue<string>('access_token', '');
        FConfig.RefreshToken := ResponseJson.GetValue<string>('refresh_token', '');
        if ResponseJson.Contains('expires_in') then
          FConfig.TokenExpiresAt := Now + ResponseJson.GetValue<Integer>('expires_in') / 24 / 60 / 60;
        Result.Success := True;
      finally
        ResponseJson.Free;
      end;
    end
    else
    begin
      Result.Success := False;
      Result.ErrorCode := IntToStr(Response.StatusCode);
      Result.ErrorMessage := Response.ContentAsString;
    end;
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.RefreshAccessToken: TCloudResult;
var
  Content: TStringStream;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  Result := Default(TCloudResult);
  
  if FConfig.RefreshToken = '' then
  begin
    Result.ErrorMessage := 'No refresh token available';
    Exit;
  end;
  
  Content := TStringStream.Create(
    'client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId) +
    '&client_secret=' + TNetEncoding.URL.Encode(FConfig.ClientSecret) +
    '&refresh_token=' + TNetEncoding.URL.Encode(FConfig.RefreshToken) +
    '&grant_type=refresh_token',
    TEncoding.UTF8
  );
  try
    Content.Position := 0;
    Response := FHttp.Post(GOOGLE_TOKEN_URL, Content);
    
    if Response.StatusCode = 200 then
    begin
      ResponseJson := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
      try
        FConfig.AccessToken := ResponseJson.GetValue<string>('access_token', '');
        if ResponseJson.Contains('expires_in') then
          FConfig.TokenExpiresAt := Now + ResponseJson.GetValue<Integer>('expires_in') / 24 / 60 / 60;
        Result.Success := True;
      finally
        ResponseJson.Free;
      end;
    end
    else
    begin
      Result.Success := False;
      Result.ErrorCode := IntToStr(Response.StatusCode);
      Result.ErrorMessage := Response.ContentAsString;
    end;
  finally
    Content.Free;
  end;
end;

function TGoogleDriveClient.ListObjects(const ABucket, APrefix: string;
  AMaxKeys: Integer; const AContinuationToken: string): TCloudListResult;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
  FilesArr: TJSONArray;
  I: Integer;
begin
  Result := Default(TCloudListResult);
  
  // For Google Drive, we use 'files' endpoint with q parameter for filtering
  Response := DriveGet('/files', 
    'q=''' + GetRootFolderId + ''' in parents and trashed=false' +
    '&pageSize=' + IntToStr(AMaxKeys) +
    '&fields=nextPageToken,files(id,name,mimeType,size,modifiedTime,md5Checksum)' +
    '&orderBy=folder,name');
    
  if Response.StatusCode = 200 then
  begin
    Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
    try
      if Json.Contains('nextPageToken') then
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
end;

function TGoogleDriveClient.ListObjects(const ABucket, APrefix: string;
  AMaxKeys: Integer; const AContinuationToken: string;
  out AResult: TCloudResult): TCloudListResult;
begin
  Result := ListObjects(ABucket, APrefix, AMaxKeys, AContinuationToken);
  AResult.Success := True;
end;

function TGoogleDriveClient.GetObject(const ABucket, AKey: string;
  out AStream: TStream): TCloudResult;
var
  Response: IHTTPResponse;
begin
  Result := Default(TCloudResult);
  AStream := nil;
  
  // Download file content
  Response := DriveGet('/files/' + AKey, 'alt=media');
  
  if Response.StatusCode = 200 then
  begin
    AStream := TMemoryStream.Create;
    AStream.WriteBuffer(Response.ContentAsBytes[0], Length(Response.ContentAsBytes));
    AStream.Position := 0;
    Result.Success := True;
  end
  else
  begin
    Result.Success := False;
    Result.ErrorCode := IntToStr(Response.StatusCode);
    Result.ErrorMessage := Response.ContentAsString;
  end;
end;

function TGoogleDriveClient.PutObject(const ABucket, AKey: string;
  AStream: TStream; const AContentType: string;
  const AMetadata: TDictionary<string, string>): TCloudUploadResult;
var
  MetadataJson: TJSONObject;
  Response: IHTTPResponse;
begin
  Result := Default(TCloudUploadResult);
  
  if AStream.Size > GOOGLE_UPLOAD_THRESHOLD then
  begin
    Result := UploadLargeFile(AKey, AStream, AStream.Size);
    Exit;
  end;
  
  // Simple upload for small files
  MetadataJson := TJSONObject.Create;
  try
    MetadataJson.AddPair('name', ExtractFileName(AKey));
    MetadataJson.AddPair('parents', TJSONArray.Create(GetRootFolderId));
    
    // Use multipart upload
    Response := DriveUpload('/files?uploadType=multipart', AStream, 
      'multipart/related; boundary="boundary"');
  finally
    MetadataJson.Free;
  end;
  
  if Response.StatusCode = 200 then
  begin
    Result.Success := True;
  end
  else
  begin
    Result.Success := False;
    Result.ErrorMessage := Response.ContentAsString;
  end;
end;

function TGoogleDriveClient.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Response: IHTTPResponse;
begin
  Result := Default(TCloudResult);
  
  Response := DriveDelete('/files/' + AKey);
  Result.Success := (Response.StatusCode = 204);  // 204 No Content for successful delete
end;

function TGoogleDriveClient.CopyObject(const ABucket, ASourceKey, ADestKey: string): TCloudResult;
var
  Json: TJSONObject;
  Response: IHTTPResponse;
begin
  Result := Default(TCloudResult);
  
  Json := TJSONObject.Create;
  try
    Json.AddPair('name', ADestKey);
    Json.AddPair('parents', TJSONArray.Create(GetRootFolderId));
    
    Response := DrivePost('/files/' + ASourceKey + '/copy', Json.ToJSON);
    Result.Success := (Response.StatusCode = 200);
    if not Result.Success then
      Result.ErrorMessage := Response.ContentAsString;
  finally
    Json.Free;
  end;
end;

function TGoogleDriveClient.GetObjectMetadata(const ABucket, AKey: string): TCloudObject;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
begin
  Result := Default(TCloudObject);
  
  Response := DriveGet('/files/' + AKey, 'fields=id,name,mimeType,size,modifiedTime,md5Checksum');
  
  if Response.StatusCode = 200 then
  begin
    Json := TJSONObject.ParseJSONValue(Response.ContentAsString) as TJSONObject;
    try
      Result := ParseDriveItem(Json);
    finally
      Json.Free;
    end;
  end;
end;

function TGoogleDriveClient.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  FolderId: string;
begin
  Result := Default(TCloudResult);
  
  FolderId := CreateFolder(GetRootFolderId, APath);
  Result.Success := FolderId <> '';
  if not Result.Success then
    Result.ErrorMessage := 'Failed to create folder';
end;

function TGoogleDriveClient.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Response: IHTTPResponse;
begin
  Response := DriveGet('/files/' + AKey);
  Result := (Response.StatusCode = 200);
end;

function TGoogleDriveClient.ListChildren(AFolderId: string): TArray<TCloudObject>;
var
  Response: IHTTPResponse;
  Json: TJSONObject;
  FilesArr: TJSONArray;
  I: Integer;
begin
  SetLength(Result, 0);
  
  if AFolderId = '' then
    AFolderId := GetRootFolderId;
    
  Response := DriveGet('/files', 
    'q=''' + AFolderId + ''' in parents and trashed=false' +
    '&fields=files(id,name,mimeType,size,modifiedTime)');
    
  if Response.StatusCode = 200 then
  begin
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
end;

function TGoogleDriveClient.CreateFolder(const AParentId, AName: string): string;
var
  Json: TJSONObject;
  Response: IHTTPResponse;
  ResponseJson: TJSONObject;
begin
  Result := '';
  
  Json := TJSONObject.Create;
  try
    Json.AddPair('name', AName);
    Json.AddPair('mimeType', 'application/vnd.google-apps.folder');
    if AParentId <> '' then
      Json.AddPair('parents', TJSONArray.Create(AParentId));
    
    Response := DrivePost('/files', Json.ToJSON);
    
    if Response.StatusCode = 200 then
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
  
  // Check if folder already exists
  Children := ListChildren(AParentId);
  for Child in Children do
  begin
    if (Child.ObjectType = cotDirectory) and (Child.DisplayName = AName) then
    begin
      Result := Child.Key;
      Exit;
    end;
  end;
  
  // Create new folder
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
    '&fields=files(id,name,mimeType,size,modifiedTime)');
    
  if Response.StatusCode = 200 then
  begin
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
end;

end.
