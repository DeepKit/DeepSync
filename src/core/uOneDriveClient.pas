unit uOneDriveClient;

{$REGION 'Documentation'}
/// <summary>
/// Microsoft OneDrive 客户端实�?
/// 使用 Microsoft Graph API 进行文件操作
/// 支持 OAuth 2.0 + PKCE 认证
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient, System.JSON, System.NetEncoding,
  System.StrUtils, System.IOUtils, System.DateUtils, System.Math,
  uCloudStorageInterface;

const
  ONEDRIVE_AUTH_URL = 'https://login.microsoftonline.com/common/oauth2/v2.0/authorize';
  ONEDRIVE_TOKEN_URL = 'https://login.microsoftonline.com/common/oauth2/v2.0/token';
  GRAPH_API_BASE = 'https://graph.microsoft.com/v1.0';
  
  // 分片上传阈�?(4MB)
  ONEDRIVE_UPLOAD_THRESHOLD = 4 * 1024 * 1024;
  // 分片大小 (10MB，必须是 320KB 的倍数)
  ONEDRIVE_CHUNK_SIZE = 10 * 320 * 1024;

type
  /// <summary>OneDrive 配置</summary>
  TOneDriveConfig = class(TCloudStorageConfig)
  private
    FClientId: string;
    FRedirectUri: string;
    FAccessToken: string;
    FRefreshToken: string;
    FTokenExpiresAt: TDateTime;
    FDriveId: string;  // 可选，默认使用 /me/drive
  public
    constructor Create; reintroduce;
    property ClientId: string read FClientId write FClientId;
    property RedirectUri: string read FRedirectUri write FRedirectUri;
    property AccessToken: string read FAccessToken write FAccessToken;
    property RefreshToken: string read FRefreshToken write FRefreshToken;
    property TokenExpiresAt: TDateTime read FTokenExpiresAt write FTokenExpiresAt;
    property DriveId: string read FDriveId write FDriveId;
  end;

  /// <summary>OneDrive 客户�?lt;/summary>
  TOneDriveClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  private
    FConfig: TOneDriveConfig;
    FOwnsConfig: Boolean;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    FHttp: THTTPClient;
  private
    function AuthHeaders: TNetHeaders;
    function GraphGet(const APath: string): IHTTPResponse;
    function GraphPost(const APath: string; const ABody: string): IHTTPResponse;
    function GraphPut(const APath: string; AStream: TStream; const AContentType: string = ''): IHTTPResponse;
    function GraphPutRange(const AUrl: string; AStream: TStream; AStart, AEnd, ATotal: Int64): IHTTPResponse;
    function GraphDelete(const APath: string): IHTTPResponse;
    function ParseDriveItem(AJson: TJSONObject): TCloudObject;
    function GetDrivePath: string;
    function CheckCancelled: Boolean;
    procedure ReportProgress(ACurrent, ATotal: Int64);
    function UploadLargeFile(const ABucket, AKey: string; AStream: TStream; AFileSize: Int64): TCloudUploadResult;
  public
    constructor Create(AConfig: TOneDriveConfig; AOwnsConfig: Boolean = True);
    destructor Destroy; override;

    // OAuth2 helpers
    class function BuildAuthorizeUrl(const AClientId, ARedirectUri, ACodeChallenge, AState: string;
      const AScopes: string = 'Files.ReadWrite.All offline_access'): string; static;
    function ExchangeCodeForToken(const ACode, ACodeVerifier: string): TCloudResult;
    function RefreshAccessToken: TCloudResult;

    // OneDrive specific helpers
    function ListChildren(const AItemId: string): TArray<TCloudObject>;
    function GetItemByPath(const APath: string): TCloudObject;
    function GetDelta(var ADeltaLink: string): TArray<TCloudObject>;
    function CreateFolder(const AParentId, AFolderName: string): TCloudResult;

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

    property Config: TOneDriveConfig read FConfig;
  end;

implementation

{ TOneDriveConfig }

constructor TOneDriveConfig.Create;
begin
  inherited Create(cstOneDrive);
  FClientId := '';
  FRedirectUri := 'http://localhost';
  FAccessToken := '';
  FRefreshToken := '';
  FTokenExpiresAt := 0;
  FDriveId := '';
end;

{ TOneDriveClient }

constructor TOneDriveClient.Create(AConfig: TOneDriveConfig; AOwnsConfig: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FOnProgress := nil;
  FCancelled := False;
  FHttp := THTTPClient.Create;
  FHttp.UserAgent := 'OmniSync/1.1 (+OneDrive)';
  FHttp.ConnectionTimeout := 30000;
  FHttp.ResponseTimeout := 60000;
end;

destructor TOneDriveClient.Destroy;
begin
  FHttp.Free;
  if FOwnsConfig then
    FConfig.Free;
  inherited;
end;

function TOneDriveClient.AuthHeaders: TNetHeaders;
begin
  SetLength(Result, 2);
  Result[0] := TNameValuePair.Create('Authorization', 'Bearer ' + FConfig.AccessToken);
  Result[1] := TNameValuePair.Create('Content-Type', 'application/json');
end;

function TOneDriveClient.GetDrivePath: string;
begin
  if FConfig.DriveId <> '' then
    Result := '/drives/' + FConfig.DriveId
  else
    Result := '/me/drive';
end;

function TOneDriveClient.CheckCancelled: Boolean;
begin
  Result := FCancelled;
end;

procedure TOneDriveClient.ReportProgress(ACurrent, ATotal: Int64);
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

function TOneDriveClient.GraphGet(const APath: string): IHTTPResponse;
var
  Url: string;
begin
  Url := GRAPH_API_BASE + APath;
  Result := FHttp.Get(Url, nil, AuthHeaders);
end;

function TOneDriveClient.GraphPost(const APath: string; const ABody: string): IHTTPResponse;
var
  Url: string;
  BodyStream: TStringStream;
begin
  Url := GRAPH_API_BASE + APath;
  BodyStream := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    Result := FHttp.Post(Url, BodyStream, nil, AuthHeaders);
  finally
    BodyStream.Free;
  end;
end;

function TOneDriveClient.GraphPut(const APath: string; AStream: TStream; const AContentType: string): IHTTPResponse;
var
  Url: string;
  Headers: TNetHeaders;
begin
  Url := GRAPH_API_BASE + APath;
  SetLength(Headers, 2);
  Headers[0] := TNameValuePair.Create('Authorization', 'Bearer ' + FConfig.AccessToken);
  if AContentType <> '' then
    Headers[1] := TNameValuePair.Create('Content-Type', AContentType)
  else
    Headers[1] := TNameValuePair.Create('Content-Type', 'application/octet-stream');
  Result := FHttp.Put(Url, AStream, nil, Headers);
end;

function TOneDriveClient.GraphPutRange(const AUrl: string; AStream: TStream; AStart, AEnd, ATotal: Int64): IHTTPResponse;
var
  Headers: TNetHeaders;
begin
  SetLength(Headers, 2);
  Headers[0] := TNameValuePair.Create('Content-Length', IntToStr(AEnd - AStart + 1));
  Headers[1] := TNameValuePair.Create('Content-Range', Format('bytes %d-%d/%d', [AStart, AEnd, ATotal]));
  Result := FHttp.Put(AUrl, AStream, nil, Headers);
end;

function TOneDriveClient.GraphDelete(const APath: string): IHTTPResponse;
var
  Url: string;
begin
  Url := GRAPH_API_BASE + APath;
  Result := FHttp.Delete(Url);
end;

function TOneDriveClient.ParseDriveItem(AJson: TJSONObject): TCloudObject;
var
  FileObj, FolderObj: TJSONObject;
  ModifiedStr: string;
begin
  Result.Clear;
  Result.Key := AJson.GetValue<string>('id', '');
  Result.DisplayName := AJson.GetValue<string>('name', '');
  Result.Size := AJson.GetValue<Int64>('size', 0);
  
  // 判断是文件还是文件夹
  if AJson.TryGetValue<TJSONObject>('folder', FolderObj) then
    Result.ObjectType := cotDirectory
  else if AJson.TryGetValue<TJSONObject>('file', FileObj) then
  begin
    Result.ObjectType := cotFile;
    Result.ETag := FileObj.GetValue<string>('hashes.quickXorHash', '');
    Result.ContentType := FileObj.GetValue<string>('mimeType', '');
  end
  else
    Result.ObjectType := cotFile;
  
  // 解析修改时间
  ModifiedStr := AJson.GetValue<string>('lastModifiedDateTime', '');
  if ModifiedStr <> '' then
    Result.LastModified := ISO8601ToDate(ModifiedStr, False);
end;

class function TOneDriveClient.BuildAuthorizeUrl(const AClientId, ARedirectUri, ACodeChallenge, AState: string;
  const AScopes: string): string;
begin
  Result := ONEDRIVE_AUTH_URL + '?' +
    'client_id=' + TNetEncoding.URL.Encode(AClientId) +
    '&response_type=code' +
    '&redirect_uri=' + TNetEncoding.URL.Encode(ARedirectUri) +
    '&scope=' + TNetEncoding.URL.Encode(AScopes) +
    '&code_challenge=' + TNetEncoding.URL.Encode(ACodeChallenge) +
    '&code_challenge_method=S256' +
    '&state=' + TNetEncoding.URL.Encode(AState);
end;

function TOneDriveClient.ExchangeCodeForToken(const ACode, ACodeVerifier: string): TCloudResult;
var
  PostData: string;
  BodyStream: TStringStream;
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ExpiresIn: Integer;
begin
  PostData := 'client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId) +
    '&grant_type=authorization_code' +
    '&code=' + TNetEncoding.URL.Encode(ACode) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(FConfig.RedirectUri) +
    '&code_verifier=' + TNetEncoding.URL.Encode(ACodeVerifier);

  BodyStream := TStringStream.Create(PostData, TEncoding.UTF8);
  try
    try
      Resp := FHttp.Post(ONEDRIVE_TOKEN_URL, BodyStream, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
      
      if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          FConfig.AccessToken := Json.GetValue<string>('access_token', '');
          FConfig.RefreshToken := Json.GetValue<string>('refresh_token', '');
          ExpiresIn := Json.GetValue<Integer>('expires_in', 3600);
          FConfig.TokenExpiresAt := Now + (ExpiresIn / 86400);
          Result := TCloudResult.OK;
        finally
          Json.Free;
        end;
      end
      else
        Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString);
    except
      on E: Exception do
        Result := TCloudResult.Fail('EXCEPTION', E.Message);
    end;
  finally
    BodyStream.Free;
  end;
end;

function TOneDriveClient.RefreshAccessToken: TCloudResult;
var
  PostData: string;
  BodyStream: TStringStream;
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ExpiresIn: Integer;
begin
  if FConfig.RefreshToken = '' then
    Exit(TCloudResult.Fail('NO_REFRESH_TOKEN', 'Refresh token is empty'));

  PostData := 'client_id=' + TNetEncoding.URL.Encode(FConfig.ClientId) +
    '&grant_type=refresh_token' +
    '&refresh_token=' + TNetEncoding.URL.Encode(FConfig.RefreshToken) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(FConfig.RedirectUri);

  BodyStream := TStringStream.Create(PostData, TEncoding.UTF8);
  try
    try
      Resp := FHttp.Post(ONEDRIVE_TOKEN_URL, BodyStream, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
      
      if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          FConfig.AccessToken := Json.GetValue<string>('access_token', '');
          if Json.GetValue<string>('refresh_token', '') <> '' then
            FConfig.RefreshToken := Json.GetValue<string>('refresh_token', '');
          ExpiresIn := Json.GetValue<Integer>('expires_in', 3600);
          FConfig.TokenExpiresAt := Now + (ExpiresIn / 86400);
          Result := TCloudResult.OK;
        finally
          Json.Free;
        end;
      end
      else
        Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString);
    except
      on E: Exception do
        Result := TCloudResult.Fail('EXCEPTION', E.Message);
    end;
  finally
    BodyStream.Free;
  end;
end;

function TOneDriveClient.GetStorageType: TCloudStorageType;
begin
  Result := cstOneDrive;
end;

function TOneDriveClient.TestConnection: TCloudResult;
var
  Resp: IHTTPResponse;
begin
  if FConfig.AccessToken = '' then
    Exit(TCloudResult.Fail('AUTH_REQUIRED', 'AccessToken is empty'));
  try
    Resp := GraphGet(GetDrivePath);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.ListChildren(const AItemId: string): TArray<TCloudObject>;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  I: Integer;
  ItemPath: string;
begin
  SetLength(Result, 0);
  
  if AItemId = '' then
    ItemPath := GetDrivePath + '/root/children'
  else if AItemId = 'root' then
    ItemPath := GetDrivePath + '/root/children'
  else
    ItemPath := GetDrivePath + '/items/' + AItemId + '/children';

  try
    Resp := GraphGet(ItemPath);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.TryGetValue<TJSONArray>('value', Items) then
        begin
          SetLength(Result, Items.Count);
          for I := 0 to Items.Count - 1 do
            Result[I] := ParseDriveItem(Items.Items[I] as TJSONObject);
        end;
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空数�?
  end;
end;

function TOneDriveClient.GetItemByPath(const APath: string): TCloudObject;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  CleanPath: string;
begin
  Result.Clear;
  
  CleanPath := NormalizeCloudPath(APath);
  if CleanPath = '' then
    CleanPath := 'root';

  try
    if CleanPath = 'root' then
      Resp := GraphGet(GetDrivePath + '/root')
    else
      Resp := GraphGet(GetDrivePath + '/root:/' + TNetEncoding.URL.Encode(CleanPath));
    
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        Result := ParseDriveItem(Json);
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空对�?
  end;
end;

function TOneDriveClient.GetDelta(var ADeltaLink: string): TArray<TCloudObject>;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  I: Integer;
  Url: string;
  ResultList: TList<TCloudObject>;
begin
  ResultList := TList<TCloudObject>.Create;
  try
    if ADeltaLink <> '' then
      Url := ADeltaLink
    else
      Url := GRAPH_API_BASE + GetDrivePath + '/root/delta';
    
    repeat
      Resp := FHttp.Get(Url, nil, AuthHeaders);
      if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
        Break;
      
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.TryGetValue<TJSONArray>('value', Items) then
        begin
          for I := 0 to Items.Count - 1 do
            ResultList.Add(ParseDriveItem(Items.Items[I] as TJSONObject));
        end;
        
        // 检查是否有更多�?
        Url := Json.GetValue<string>('@odata.nextLink', '');
        if Url = '' then
        begin
          ADeltaLink := Json.GetValue<string>('@odata.deltaLink', '');
          Break;
        end;
      finally
        Json.Free;
      end;
    until Url = '';
    
    Result := ResultList.ToArray;
  finally
    ResultList.Free;
  end;
end;

function TOneDriveClient.CreateFolder(const AParentId, AFolderName: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Body: string;
  ItemPath: string;
begin
  Body := '{"name":"' + AFolderName + '","folder":{},"@microsoft.graph.conflictBehavior":"fail"}';
  
  if (AParentId = '') or (AParentId = 'root') then
    ItemPath := GetDrivePath + '/root/children'
  else
    ItemPath := GetDrivePath + '/items/' + AParentId + '/children';
  
  try
    Resp := GraphPost(ItemPath, Body);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.ListObjects(const ABucket, APrefix: string; const AOptions: TCloudListOptions): TCloudListResult;
var
  Items: TArray<TCloudObject>;
  Item: TCloudObject;
  ItemId: string;
begin
  Result.Objects := nil;
  Result.CommonPrefixes := nil;
  Result.IsTruncated := False;
  Result.NextContinuationToken := '';
  Result.TotalCount := 0;

  // ABucket �?OneDrive 中作�?ItemId 使用
  ItemId := ABucket;
  if ItemId = '' then
    ItemId := 'root';

  // 如果有前缀，先获取该路径的�?
  if APrefix <> '' then
  begin
    Item := GetItemByPath(APrefix);
    if Item.Key <> '' then
      ItemId := Item.Key;
  end;

  Items := ListChildren(ItemId);
  Result.Objects := Items;
  Result.TotalCount := Length(Items);
end;

function TOneDriveClient.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
begin
  Result.Clear;
  
  try
    Resp := GraphGet(GetDrivePath + '/items/' + AKey);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        Result := ParseDriveItem(Json);
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空对�?
  end;
end;

function TOneDriveClient.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Resp: IHTTPResponse;
begin
  Result := False;
  try
    Resp := GraphGet(GetDrivePath + '/items/' + AKey);
    Result := Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300);
  except
    // 不存�?
  end;
end;

function TOneDriveClient.DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  DownloadUrl: string;
  FileStream: TFileStream;
  Dir: string;
begin
  try
    // 获取下载 URL
    Resp := GraphGet(GetDrivePath + '/items/' + AKey);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('GET_INFO_FAILED', 'Failed to get item info'));
    
    Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      DownloadUrl := Json.GetValue<string>('@microsoft.graph.downloadUrl', '');
      if DownloadUrl = '' then
        Exit(TCloudResult.Fail('NO_DOWNLOAD_URL', 'Download URL not found'));
    finally
      Json.Free;
    end;
    
    // 确保目录存在
    Dir := ExtractFilePath(ALocalPath);
    if (Dir <> '') and not DirectoryExists(Dir) then
      ForceDirectories(Dir);
    
    // 下载文件
    FileStream := TFileStream.Create(ALocalPath, fmCreate);
    try
      Resp := FHttp.Get(DownloadUrl, FileStream);
      if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
        Result := TCloudResult.OK
      else if Assigned(Resp) then
        Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), 'Download failed')
      else
        Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
    finally
      FileStream.Free;
    end;
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  DownloadUrl: string;
begin
  try
    // 获取下载 URL
    Resp := GraphGet(GetDrivePath + '/items/' + AKey);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('GET_INFO_FAILED', 'Failed to get item info'));
    
    Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      DownloadUrl := Json.GetValue<string>('@microsoft.graph.downloadUrl', '');
      if DownloadUrl = '' then
        Exit(TCloudResult.Fail('NO_DOWNLOAD_URL', 'Download URL not found'));
    finally
      Json.Free;
    end;
    
    // 下载到流
    Resp := FHttp.Get(DownloadUrl, AStream);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), 'Download failed')
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
var
  FileStream: TFileStream;
  FileSize: Int64;
begin
  if not FileExists(ALocalPath) then
    Exit(TCloudUploadResult.Fail('FILE_NOT_FOUND', 'Local file not found: ' + ALocalPath));
  
  FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
  try
    FileSize := FileStream.Size;
    
    if FileSize <= ONEDRIVE_UPLOAD_THRESHOLD then
    begin
      // 小文件直接上�?
      Result := UploadFromStream(ABucket, AKey, FileStream);
    end
    else
    begin
      // 大文件使用分片上�?
      Result := UploadLargeFile(ABucket, AKey, FileStream, FileSize);
    end;
  finally
    FileStream.Free;
  end;
end;

function TOneDriveClient.UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ItemPath: string;
  ParentId, FileName: string;
begin
  // ABucket 是父目录 ID，AKey 是文件名
  ParentId := ABucket;
  FileName := AKey;
  
  if (ParentId = '') or (ParentId = 'root') then
    ItemPath := GetDrivePath + '/root:/' + TNetEncoding.URL.Encode(FileName) + ':/content'
  else
    ItemPath := GetDrivePath + '/items/' + ParentId + ':/' + TNetEncoding.URL.Encode(FileName) + ':/content';
  
  try
    AStream.Position := 0;
    Resp := GraphPut(ItemPath, AStream);
    
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        Result := TCloudUploadResult.OK(Json.GetValue<string>('id', ''));
      finally
        Json.Free;
      end;
    end
    else if Assigned(Resp) then
      Result := TCloudUploadResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudUploadResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudUploadResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.UploadLargeFile(const ABucket, AKey: string; AStream: TStream; AFileSize: Int64): TCloudUploadResult;
var
  UploadUrl: string;
  Offset: Int64;
  ChunkSize, BytesToRead: Int64;
  ChunkStream: TMemoryStream;
  Buffer: TBytes;
  Resp: IHTTPResponse;
  Json: TJSONObject;
begin
  // 创建上传会话
  UploadUrl := InitiateMultipartUpload(ABucket, AKey);
  if UploadUrl = '' then
    Exit(TCloudUploadResult.Fail('CREATE_SESSION_FAILED', 'Failed to create upload session'));
  
  ChunkStream := TMemoryStream.Create;
  try
    SetLength(Buffer, ONEDRIVE_CHUNK_SIZE);
    Offset := 0;
    
    while Offset < AFileSize do
    begin
      if CheckCancelled then
      begin
        AbortMultipartUpload('', '', UploadUrl);
        Exit(TCloudUploadResult.Fail('CANCELLED', 'Upload cancelled'));
      end;
      
      ChunkSize := Min(ONEDRIVE_CHUNK_SIZE, AFileSize - Offset);
      BytesToRead := AStream.Read(Buffer[0], ChunkSize);
      
      ChunkStream.Clear;
      ChunkStream.Write(Buffer[0], BytesToRead);
      ChunkStream.Position := 0;
      
      Resp := GraphPutRange(UploadUrl, ChunkStream, Offset, Offset + BytesToRead - 1, AFileSize);
      
      if not Assigned(Resp) or ((Resp.StatusCode < 200) and (Resp.StatusCode >= 300) and (Resp.StatusCode <> 202)) then
      begin
        AbortMultipartUpload('', '', UploadUrl);
        if Assigned(Resp) then
          Exit(TCloudUploadResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString))
        else
          Exit(TCloudUploadResult.Fail('NO_RESPONSE', 'No response'));
      end;
      
      Offset := Offset + BytesToRead;
      ReportProgress(Offset, AFileSize);
      
      // 检查是否完�?
      if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) and (Resp.StatusCode <> 202) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          Result := TCloudUploadResult.OK(Json.GetValue<string>('id', ''));
        finally
          Json.Free;
        end;
        Exit;
      end;
    end;
    
    Result := TCloudUploadResult.OK;
  finally
    ChunkStream.Free;
  end;
end;

function TOneDriveClient.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Resp: IHTTPResponse;
begin
  try
    Resp := GraphDelete(GetDrivePath + '/items/' + AKey);
    if Assigned(Resp) and ((Resp.StatusCode >= 200) and (Resp.StatusCode < 300) or (Resp.StatusCode = 204)) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
var
  Key: string;
  R: TCloudResult;
begin
  Result := TCloudResult.OK;
  for Key in AKeys do
  begin
    R := DeleteObject(ABucket, Key);
    if not R.Success then
      Result := R;  // 返回最后一个失�?
  end;
end;

function TOneDriveClient.CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Body: string;
  ParentRef: string;
begin
  // 构建目标父目录引�?
  if (ADstBucket = '') or (ADstBucket = 'root') then
    ParentRef := '"parentReference":{"path":"' + GetDrivePath + '/root"}'
  else
    ParentRef := '"parentReference":{"id":"' + ADstBucket + '"}';
  
  Body := '{' + ParentRef + ',"name":"' + ADstKey + '"}';
  
  try
    Resp := GraphPost(GetDrivePath + '/items/' + ASrcKey + '/copy', Body);
    // Copy 返回 202 Accepted
    if Assigned(Resp) and ((Resp.StatusCode >= 200) and (Resp.StatusCode < 300) or (Resp.StatusCode = 202)) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  ParentId, FolderName: string;
  Idx: Integer;
begin
  // 解析路径
  ParentId := ABucket;
  FolderName := APath;
  
  Idx := FolderName.LastIndexOf('/');
  if Idx > 0 then
    FolderName := FolderName.Substring(Idx + 1);
  
  if (ParentId = '') then
    ParentId := 'root';
  
  Result := CreateFolder(ParentId, FolderName);
end;

function TOneDriveClient.ListBuckets: TArray<string>;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Drives: TJSONArray;
  I: Integer;
begin
  SetLength(Result, 0);
  
  try
    Resp := GraphGet('/me/drives');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.TryGetValue<TJSONArray>('value', Drives) then
        begin
          SetLength(Result, Drives.Count);
          for I := 0 to Drives.Count - 1 do
            Result[I] := (Drives.Items[I] as TJSONObject).GetValue<string>('id', '');
        end;
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空数�?
  end;
end;

procedure TOneDriveClient.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
end;

procedure TOneDriveClient.Cancel;
begin
  FCancelled := True;
end;

procedure TOneDriveClient.Reset;
begin
  FCancelled := False;
end;

// ICloudStorageResumable

function TOneDriveClient.InitiateMultipartUpload(const ABucket, AKey: string): string;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ItemPath: string;
  ParentId, FileName: string;
begin
  Result := '';
  ParentId := ABucket;
  FileName := AKey;
  
  if (ParentId = '') or (ParentId = 'root') then
    ItemPath := GetDrivePath + '/root:/' + TNetEncoding.URL.Encode(FileName) + ':/createUploadSession'
  else
    ItemPath := GetDrivePath + '/items/' + ParentId + ':/' + TNetEncoding.URL.Encode(FileName) + ':/createUploadSession';
  
  try
    Resp := GraphPost(ItemPath, '{"item":{"@microsoft.graph.conflictBehavior":"replace"}}');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        Result := Json.GetValue<string>('uploadUrl', '');
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空字符串
  end;
end;

function TOneDriveClient.UploadPart(const ABucket, AKey, AUploadId: string; APartNumber: Integer; AStream: TStream): string;
begin
  // OneDrive 不使用传统的分片上传方式，使�?UploadLargeFile 方法
  Result := '';
end;

function TOneDriveClient.CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
  const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
begin
  // OneDrive 在最后一�?PUT 请求时自动完�?
  Result := TCloudUploadResult.OK;
end;

function TOneDriveClient.AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
var
  Resp: IHTTPResponse;
begin
  // AUploadId 实际上是 uploadUrl
  if AUploadId = '' then
    Exit(TCloudResult.OK);
  
  try
    Resp := FHttp.Delete(AUploadId);
    Result := TCloudResult.OK;
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TOneDriveClient.DownloadRange(const ABucket, AKey: string; AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  DownloadUrl: string;
  Headers: TNetHeaders;
begin
  try
    // 获取下载 URL
    Resp := GraphGet(GetDrivePath + '/items/' + AKey);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('GET_INFO_FAILED', 'Failed to get item info'));
    
    Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      DownloadUrl := Json.GetValue<string>('@microsoft.graph.downloadUrl', '');
      if DownloadUrl = '' then
        Exit(TCloudResult.Fail('NO_DOWNLOAD_URL', 'Download URL not found'));
    finally
      Json.Free;
    end;
    
    // Range 请求
    SetLength(Headers, 1);
    Headers[0] := TNameValuePair.Create('Range', Format('bytes=%d-%d', [AStartByte, AEndByte]));
    
    Resp := FHttp.Get(DownloadUrl, AStream, Headers);
    if Assigned(Resp) and ((Resp.StatusCode = 206) or (Resp.StatusCode = 200)) then
      Result := TCloudResult.OK
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), 'Range download failed')
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

end.

