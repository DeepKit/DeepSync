unit uBaiduPanClient;

/// <summary>
/// 百度网盘客户端实现
/// 使用百度网盘 Open API 进行文件操作
/// 支持 OAuth 2.0 认证
/// </summary>

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Net.HttpClient, System.Net.URLClient, System.Net.Mime, System.JSON, System.NetEncoding,
  System.StrUtils, System.IOUtils, System.DateUtils, System.Math, System.Hash,
  uCloudStorageInterface;

const
  BAIDU_AUTH_URL = 'https://openapi.baidu.com/oauth/2.0/authorize';
  BAIDU_TOKEN_URL = 'https://openapi.baidu.com/oauth/2.0/token';
  BAIDU_PAN_API = 'https://pan.baidu.com/rest/2.0/xpan';
  BAIDU_PCS_API = 'https://d.pcs.baidu.com/rest/2.0/pcs';
  
  // 分片上传阈值 (4MB)
  BAIDU_UPLOAD_THRESHOLD = 4 * 1024 * 1024;
  // 分片大小 (4MB，百度网盘要求)
  BAIDU_CHUNK_SIZE = 4 * 1024 * 1024;

type
  /// <summary>百度网盘配置</summary>
  TBaiduPanConfig = class(TCloudStorageConfig)
  private
    FAppKey: string;
    FSecretKey: string;
    FAccessToken: string;
    FRefreshToken: string;
    FTokenExpiresAt: TDateTime;
    FRemotePath: string;  // 默认远程路径，如 /apps/DeepSync
  public
    constructor Create; reintroduce;
    property AppKey: string read FAppKey write FAppKey;
    property SecretKey: string read FSecretKey write FSecretKey;
    property AccessToken: string read FAccessToken write FAccessToken;
    property RefreshToken: string read FRefreshToken write FRefreshToken;
    property TokenExpiresAt: TDateTime read FTokenExpiresAt write FTokenExpiresAt;
    property RemotePath: string read FRemotePath write FRemotePath;
  end;

  /// <summary>百度网盘客户端</summary>
  TBaiduPanClient = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  private
    FConfig: TBaiduPanConfig;
    FOwnsConfig: Boolean;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    FHttp: THTTPClient;
  private
    function ApiGet(const APath: string; const AParams: string = ''): IHTTPResponse;
    function ApiPost(const APath: string; const AParams: string): IHTTPResponse;
    function ApiPostMultipart(const AUrl, AFieldName, AFileName: string; AData: TStream): IHTTPResponse;
    function ParseFileItem(AJson: TJSONObject): TCloudObject;
    function CheckCancelled: Boolean;
    procedure ReportProgress(ACurrent, ATotal: Int64);
    function ComputeMD5(const AFilePath: string): string;
    function ComputeSliceMD5(const AFilePath: string): string;
    function UploadLargeFile(const ARemotePath, ALocalPath: string): TCloudUploadResult;
  public
    constructor Create(AConfig: TBaiduPanConfig; AOwnsConfig: Boolean = True);
    destructor Destroy; override;

    // OAuth2 helpers
    class function BuildAuthorizeUrl(const AAppKey, ARedirectUri: string;
      const AScope: string = 'basic,netdisk'): string; static;
    function ExchangeCodeForToken(const ACode: string): TCloudResult;
    function RefreshAccessToken: TCloudResult;

    // BaiduPan specific helpers
    function GetUserInfo: TJSONObject;
    function GetQuota: TJSONObject;
    function ListFiles(const APath: string; AStart: Integer = 0; ALimit: Integer = 1000): TArray<TCloudObject>;
    function GetFileMetaByPath(const APath: string): TCloudObject;
    function CreateRemoteFolder(const APath: string): TCloudResult;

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

    property Config: TBaiduPanConfig read FConfig;
  end;

implementation

{ TBaiduPanConfig }

constructor TBaiduPanConfig.Create;
begin
  inherited Create(cstBaiduPan);
  FAppKey := '';
  FSecretKey := '';
  FAccessToken := '';
  FRefreshToken := '';
  FTokenExpiresAt := 0;
  FRemotePath := '/apps/DeepSync';
end;

{ TBaiduPanClient }

constructor TBaiduPanClient.Create(AConfig: TBaiduPanConfig; AOwnsConfig: Boolean);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FOnProgress := nil;
  FCancelled := False;
  FHttp := THTTPClient.Create;
  FHttp.UserAgent := 'pan.baidu.com';
  FHttp.ConnectionTimeout := 30000;
  FHttp.ResponseTimeout := 120000;
end;

destructor TBaiduPanClient.Destroy;
begin
  FHttp.Free;
  if FOwnsConfig then
    FConfig.Free;
  inherited;
end;

function TBaiduPanClient.CheckCancelled: Boolean;
begin
  Result := FCancelled;
end;

procedure TBaiduPanClient.ReportProgress(ACurrent, ATotal: Int64);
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

function TBaiduPanClient.ApiGet(const APath: string; const AParams: string): IHTTPResponse;
var
  Url: string;
begin
  Url := BAIDU_PAN_API + APath + '?access_token=' + TNetEncoding.URL.Encode(FConfig.AccessToken);
  if AParams <> '' then
    Url := Url + '&' + AParams;
  Result := FHttp.Get(Url);
end;

function TBaiduPanClient.ApiPost(const APath: string; const AParams: string): IHTTPResponse;
var
  Url: string;
  BodyStream: TStringStream;
begin
  Url := BAIDU_PAN_API + APath + '?access_token=' + TNetEncoding.URL.Encode(FConfig.AccessToken);
  BodyStream := TStringStream.Create(AParams, TEncoding.UTF8);
  try
    Result := FHttp.Post(Url, BodyStream, nil,
      [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
  finally
    BodyStream.Free;
  end;
end;

function TBaiduPanClient.ApiPostMultipart(const AUrl, AFieldName, AFileName: string; AData: TStream): IHTTPResponse;
var
  Boundary: string;
  ContentType: string;
  Body: TMemoryStream;
  Header, Footer: string;
  Bytes: TBytes;
begin
  // Build a minimal multipart/form-data body manually to avoid version-specific API differences
  Boundary := '---------------------------' + Copy(StringReplace(GUIDToString(TGUID.NewGuid), '-', '', [rfReplaceAll]), 2, 32);
  ContentType := 'multipart/form-data; boundary=' + Boundary;

  Body := TMemoryStream.Create;
  try
    Header := '--' + Boundary + #13#10 +
              Format('Content-Disposition: form-data; name="%s"; filename="%s"', [AFieldName, AFileName]) + #13#10 +
              'Content-Type: application/octet-stream' + #13#10#13#10;
    Bytes := TEncoding.ASCII.GetBytes(Header);
    Body.WriteBuffer(Bytes, Length(Bytes));

    AData.Position := 0;
    Body.CopyFrom(AData, AData.Size);

    Footer := #13#10 + '--' + Boundary + '--' + #13#10;
    Bytes := TEncoding.ASCII.GetBytes(Footer);
    Body.WriteBuffer(Bytes, Length(Bytes));

    Body.Position := 0;
    Result := FHttp.Post(AUrl, Body, nil, [TNameValuePair.Create('Content-Type', ContentType)]);
  finally
    Body.Free;
  end;
end;

function TBaiduPanClient.ParseFileItem(AJson: TJSONObject): TCloudObject;
var
  IsDir: Integer;
  ServerMTime: Int64;
begin
  Result.Clear;
  Result.Key := AJson.GetValue<string>('path', '');
  Result.DisplayName := AJson.GetValue<string>('server_filename', '');
  if Result.DisplayName = '' then
    Result.DisplayName := ExtractFileName(Result.Key);
  Result.Size := AJson.GetValue<Int64>('size', 0);
  Result.ETag := AJson.GetValue<string>('md5', '');
  
  IsDir := AJson.GetValue<Integer>('isdir', 0);
  if IsDir = 1 then
    Result.ObjectType := cotDirectory
  else
    Result.ObjectType := cotFile;
  
  ServerMTime := AJson.GetValue<Int64>('server_mtime', 0);
  if ServerMTime > 0 then
    Result.LastModified := UnixToDateTime(ServerMTime, False);
end;

function TBaiduPanClient.ComputeMD5(const AFilePath: string): string;
var
  FileStream: TFileStream;
  Hash: THashMD5;
  Buffer: TBytes;
  BytesRead: Integer;
begin
  Result := '';
  if not FileExists(AFilePath) then Exit;
  try
    FileStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
    try
      Hash := THashMD5.Create;
      SetLength(Buffer, 65536);
      repeat
        BytesRead := FileStream.Read(Buffer[0], Length(Buffer));
        if BytesRead > 0 then
          Hash.Update(Buffer, BytesRead);
      until BytesRead = 0;
      Result := Hash.HashAsString.ToLower;
    finally
      FileStream.Free;
    end;
  except
    Result := '';
  end;
end;

function TBaiduPanClient.ComputeSliceMD5(const AFilePath: string): string;
var
  FileStream: TFileStream;
  Hash: THashMD5;
  Buffer: TBytes;
  BytesToRead: Integer;
begin
  // 百度网盘的 slice-md5 是前 256KB 的 MD5
  Result := '';
  if not FileExists(AFilePath) then Exit;
  try
    FileStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
    try
      Hash := THashMD5.Create;
      BytesToRead := Min(256 * 1024, FileStream.Size);
      SetLength(Buffer, BytesToRead);
      FileStream.Read(Buffer[0], BytesToRead);
      Hash.Update(Buffer, BytesToRead);
      Result := Hash.HashAsString.ToLower;
    finally
      FileStream.Free;
    end;
  except
    Result := '';
  end;
end;

class function TBaiduPanClient.BuildAuthorizeUrl(const AAppKey, ARedirectUri: string;
  const AScope: string): string;
begin
  Result := BAIDU_AUTH_URL + '?' +
    'response_type=code' +
    '&client_id=' + TNetEncoding.URL.Encode(AAppKey) +
    '&redirect_uri=' + TNetEncoding.URL.Encode(ARedirectUri) +
    '&scope=' + TNetEncoding.URL.Encode(AScope) +
    '&display=popup';
end;

function TBaiduPanClient.ExchangeCodeForToken(const ACode: string): TCloudResult;
var
  PostData: string;
  BodyStream: TStringStream;
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ExpiresIn: Integer;
begin
  PostData := 'grant_type=authorization_code' +
    '&code=' + TNetEncoding.URL.Encode(ACode) +
    '&client_id=' + TNetEncoding.URL.Encode(FConfig.AppKey) +
    '&client_secret=' + TNetEncoding.URL.Encode(FConfig.SecretKey) +
    '&redirect_uri=oob';

  BodyStream := TStringStream.Create(PostData, TEncoding.UTF8);
  try
    try
      Resp := FHttp.Post(BAIDU_TOKEN_URL, BodyStream, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
      
      if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          if Json.GetValue<string>('error', '') <> '' then
            Exit(TCloudResult.Fail(Json.GetValue<string>('error', ''), 
                 Json.GetValue<string>('error_description', '')));
          
          FConfig.AccessToken := Json.GetValue<string>('access_token', '');
          FConfig.RefreshToken := Json.GetValue<string>('refresh_token', '');
          ExpiresIn := Json.GetValue<Integer>('expires_in', 2592000);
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

function TBaiduPanClient.RefreshAccessToken: TCloudResult;
var
  PostData: string;
  BodyStream: TStringStream;
  Resp: IHTTPResponse;
  Json: TJSONObject;
  ExpiresIn: Integer;
begin
  if FConfig.RefreshToken = '' then
    Exit(TCloudResult.Fail('NO_REFRESH_TOKEN', 'Refresh token is empty'));

  PostData := 'grant_type=refresh_token' +
    '&refresh_token=' + TNetEncoding.URL.Encode(FConfig.RefreshToken) +
    '&client_id=' + TNetEncoding.URL.Encode(FConfig.AppKey) +
    '&client_secret=' + TNetEncoding.URL.Encode(FConfig.SecretKey);

  BodyStream := TStringStream.Create(PostData, TEncoding.UTF8);
  try
    try
      Resp := FHttp.Post(BAIDU_TOKEN_URL, BodyStream, nil,
        [TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded')]);
      
      if (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          if Json.GetValue<string>('error', '') <> '' then
            Exit(TCloudResult.Fail(Json.GetValue<string>('error', ''), 
                 Json.GetValue<string>('error_description', '')));
          
          FConfig.AccessToken := Json.GetValue<string>('access_token', '');
          if Json.GetValue<string>('refresh_token', '') <> '' then
            FConfig.RefreshToken := Json.GetValue<string>('refresh_token', '');
          ExpiresIn := Json.GetValue<Integer>('expires_in', 2592000);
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

function TBaiduPanClient.GetStorageType: TCloudStorageType;
begin
  Result := cstBaiduPan;
end;

function TBaiduPanClient.GetUserInfo: TJSONObject;
var
  Resp: IHTTPResponse;
begin
  Result := nil;
  try
    Resp := ApiGet('/nas', 'method=uinfo');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
  except
    Result := nil;
  end;
end;

function TBaiduPanClient.GetQuota: TJSONObject;
var
  Resp: IHTTPResponse;
begin
  Result := nil;
  try
    Resp := ApiGet('/nas', 'method=uinfo');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      Result := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
  except
    Result := nil;
  end;
end;

function TBaiduPanClient.TestConnection: TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
begin
  if FConfig.AccessToken = '' then
    Exit(TCloudResult.Fail('AUTH_REQUIRED', 'AccessToken is empty'));
  try
    Resp := ApiGet('/nas', 'method=uinfo');
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) = 0 then
          Result := TCloudResult.OK
        else
          Result := TCloudResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Unknown error'));
      finally
        Json.Free;
      end;
    end
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TBaiduPanClient.ListFiles(const APath: string; AStart: Integer; ALimit: Integer): TArray<TCloudObject>;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  I: Integer;
  Params: string;
begin
  SetLength(Result, 0);
  
  Params := 'method=list' +
    '&dir=' + TNetEncoding.URL.Encode(APath) +
    '&start=' + IntToStr(AStart) +
    '&limit=' + IntToStr(ALimit) +
    '&order=name' +
    '&desc=0';
  
  try
    Resp := ApiGet('/file', Params);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) = 0 then
        begin
          if Json.TryGetValue<TJSONArray>('list', Items) then
          begin
            SetLength(Result, Items.Count);
            for I := 0 to Items.Count - 1 do
              Result[I] := ParseFileItem(Items.Items[I] as TJSONObject);
          end;
        end;
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空数组
  end;
end;

function TBaiduPanClient.GetFileMetaByPath(const APath: string): TCloudObject;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  Params: string;
begin
  Result.Clear;
  
  // 使用 filemetas 接口获取文件信息
  Params := 'method=filemetas' +
    '&dlink=1' +
    '&path=' + TNetEncoding.URL.Encode(APath);
  
  try
    Resp := ApiGet('/multimedia', Params);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) = 0 then
        begin
          if Json.TryGetValue<TJSONArray>('list', Items) and (Items.Count > 0) then
            Result := ParseFileItem(Items.Items[0] as TJSONObject);
        end;
      finally
        Json.Free;
      end;
    end;
  except
    // 返回空对象
  end;
end;

function TBaiduPanClient.CreateRemoteFolder(const APath: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Params: string;
begin
  Params := 'method=create' +
    '&path=' + TNetEncoding.URL.Encode(APath) +
    '&isdir=1' +
    '&rtype=0';  // 0=不覆盖，1=覆盖
  
  try
    Resp := ApiPost('/file', Params);
    if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
    begin
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) = 0 then
          Result := TCloudResult.OK
        else
          Result := TCloudResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Create folder failed'));
      finally
        Json.Free;
      end;
    end
    else if Assigned(Resp) then
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
    else
      Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
  except
    on E: Exception do
      Result := TCloudResult.Fail('EXCEPTION', E.Message);
  end;
end;

function TBaiduPanClient.ListObjects(const ABucket, APrefix: string; const AOptions: TCloudListOptions): TCloudListResult;
var
  Path: string;
  Items: TArray<TCloudObject>;
begin
  Result.Objects := nil;
  Result.CommonPrefixes := nil;
  Result.IsTruncated := False;
  Result.NextContinuationToken := '';
  Result.TotalCount := 0;

  Path := ABucket;
  if Path = '' then
    Path := FConfig.RemotePath;
  if Path = '' then
    Path := '/';

  Items := ListFiles(Path);
  Result.Objects := Items;
  Result.TotalCount := Length(Items);
end;

function TBaiduPanClient.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  Path: string;
begin
  Path := ABucket;
  if Path = '' then
    Path := FConfig.RemotePath;
  if not Path.EndsWith('/') then
    Path := Path + '/';
  Path := Path + AKey;
  
  Result := GetFileMetaByPath(Path);
end;

function TBaiduPanClient.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Obj: TCloudObject;
begin
  Obj := GetObjectInfo(ABucket, AKey);
  Result := Obj.Key <> '';
end;

function TBaiduPanClient.DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  DLink: string;
  FileStream: TFileStream;
  Dir: string;
  Path, Params: string;
begin
  Path := ABucket;
  if Path = '' then
    Path := FConfig.RemotePath;
  if not Path.EndsWith('/') then
    Path := Path + '/';
  Path := Path + AKey;
  
  // 获取下载链接
  Params := 'method=filemetas' +
    '&dlink=1' +
    '&path=' + TNetEncoding.URL.Encode(Path);
  
  try
    Resp := ApiGet('/multimedia', Params);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('GET_DLINK_FAILED', 'Failed to get download link'));
    
    Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      if Json.GetValue<Integer>('errno', -1) <> 0 then
        Exit(TCloudResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Get dlink failed')));
      
      if not Json.TryGetValue<TJSONArray>('list', Items) or (Items.Count = 0) then
        Exit(TCloudResult.Fail('FILE_NOT_FOUND', 'File not found'));
      
      DLink := (Items.Items[0] as TJSONObject).GetValue<string>('dlink', '');
      if DLink = '' then
        Exit(TCloudResult.Fail('NO_DLINK', 'Download link not available'));
    finally
      Json.Free;
    end;
    
    // 添加 access_token 到下载链接
    DLink := DLink + '&access_token=' + TNetEncoding.URL.Encode(FConfig.AccessToken);
    
    // 确保目录存在
    Dir := ExtractFilePath(ALocalPath);
    if (Dir <> '') and not DirectoryExists(Dir) then
      ForceDirectories(Dir);
    
    // 下载文件
    FileStream := TFileStream.Create(ALocalPath, fmCreate);
    try
      Resp := FHttp.Get(DLink, FileStream);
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

function TBaiduPanClient.DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
var
  TempFile: string;
begin
  TempFile := TPath.GetTempFileName;
  try
    Result := DownloadToFile(ABucket, AKey, TempFile);
    if Result.Success then
    begin
      var FS := TFileStream.Create(TempFile, fmOpenRead);
      try
        AStream.CopyFrom(FS, FS.Size);
      finally
        FS.Free;
      end;
    end;
  finally
    if FileExists(TempFile) then
      DeleteFile(TempFile);
  end;
end;

function TBaiduPanClient.UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
var
  FileSize: Int64;
  RemotePath: string;
begin
  if not FileExists(ALocalPath) then
    Exit(TCloudUploadResult.Fail('FILE_NOT_FOUND', 'Local file not found: ' + ALocalPath));
  
  RemotePath := ABucket;
  if RemotePath = '' then
    RemotePath := FConfig.RemotePath;
  if not RemotePath.EndsWith('/') then
    RemotePath := RemotePath + '/';
  RemotePath := RemotePath + AKey;
  
  FileSize := TFile.GetSize(ALocalPath);
  
  if FileSize <= BAIDU_UPLOAD_THRESHOLD then
  begin
    // 小文件直接上传（使用 precreate + upload + create）
    Result := UploadLargeFile(RemotePath, ALocalPath);
  end
  else
  begin
    // 大文件使用分片上传
    Result := UploadLargeFile(RemotePath, ALocalPath);
  end;
end;

function TBaiduPanClient.UploadLargeFile(const ARemotePath, ALocalPath: string): TCloudUploadResult;
var
  FileStream: TFileStream;
  FileSize: Int64;
  FileMD5, SliceMD5: string;
  BlockList: TJSONArray;
  ChunkMD5List: TList<string>;
  ChunkStream: TMemoryStream;
  Buffer: TBytes;
  Offset, ChunkSize, BytesRead: Int64;
  UploadId: string;
  PartSeq: Integer;
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Params, UploadUrl: string;
  // FormData removed; using manual multipart
begin
  FileSize := TFile.GetSize(ALocalPath);
  FileMD5 := ComputeMD5(ALocalPath);
  SliceMD5 := ComputeSliceMD5(ALocalPath);
  
  ChunkMD5List := TList<string>.Create;
  ChunkStream := TMemoryStream.Create;
  try
    // 计算每个分片的 MD5
    FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(Buffer, BAIDU_CHUNK_SIZE);
      Offset := 0;
      while Offset < FileSize do
      begin
        ChunkSize := Min(BAIDU_CHUNK_SIZE, FileSize - Offset);
        BytesRead := FileStream.Read(Buffer[0], ChunkSize);
        
        var Hash := THashMD5.Create;
        Hash.Update(Buffer, BytesRead);
        ChunkMD5List.Add(Hash.HashAsString.ToLower);
        
        Offset := Offset + BytesRead;
      end;
    finally
      FileStream.Free;
    end;
    
    // 构建 block_list JSON
    BlockList := TJSONArray.Create;
    for var MD5 in ChunkMD5List do
      BlockList.Add(MD5);
    
    // Step 1: precreate (预创建文件)
    Params := 'method=precreate' +
      '&path=' + TNetEncoding.URL.Encode(ARemotePath) +
      '&size=' + IntToStr(FileSize) +
      '&isdir=0' +
      '&autoinit=1' +
      '&rtype=3' +  // 3=覆盖
      '&block_list=' + TNetEncoding.URL.Encode(BlockList.ToJSON);
    
    try
      Resp := ApiPost('/file', Params);
      if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      begin
        BlockList.Free;
        Exit(TCloudUploadResult.Fail('PRECREATE_FAILED', 'Precreate failed'));
      end;
      
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) <> 0 then
        begin
          BlockList.Free;
          Exit(TCloudUploadResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Precreate failed')));
        end;
        
        // 检查是否秒传成功
        if Json.GetValue<Integer>('return_type', 0) = 2 then
        begin
          BlockList.Free;
          Exit(TCloudUploadResult.OK(Json.GetValue<string>('fs_id', '')));
        end;
        
        UploadId := Json.GetValue<string>('uploadid', '');
      finally
        Json.Free;
      end;
      
      // Step 2: 上传分片
      FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
      try
        Offset := 0;
        PartSeq := 0;
        
        while Offset < FileSize do
        begin
          if CheckCancelled then
          begin
            BlockList.Free;
            Exit(TCloudUploadResult.Fail('CANCELLED', 'Upload cancelled'));
          end;
          
          ChunkSize := Min(BAIDU_CHUNK_SIZE, FileSize - Offset);
          
          ChunkStream.Clear;
          ChunkStream.CopyFrom(FileStream, ChunkSize);
          ChunkStream.Position := 0;
          
          // 构建上传 URL
          UploadUrl := 'https://d.pcs.baidu.com/rest/2.0/pcs/superfile2?' +
            'method=upload' +
            '&access_token=' + TNetEncoding.URL.Encode(FConfig.AccessToken) +
            '&type=tmpfile' +
            '&path=' + TNetEncoding.URL.Encode(ARemotePath) +
            '&uploadid=' + TNetEncoding.URL.Encode(UploadId) +
            '&partseq=' + IntToStr(PartSeq);
          
          // 使用 multipart/form-data 上传（手动构建 body）
          Resp := ApiPostMultipart(UploadUrl, 'file', 'chunk' + IntToStr(PartSeq), ChunkStream);
          if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
          begin
            BlockList.Free;
            Exit(TCloudUploadResult.Fail('UPLOAD_PART_FAILED', 'Upload part ' + IntToStr(PartSeq) + ' failed'));
          end;
          
          Offset := Offset + ChunkSize;
          Inc(PartSeq);
          ReportProgress(Offset, FileSize);
        end;
      finally
        FileStream.Free;
      end;
      
      // Step 3: create (合并文件)
      Params := 'method=create' +
        '&path=' + TNetEncoding.URL.Encode(ARemotePath) +
        '&size=' + IntToStr(FileSize) +
        '&isdir=0' +
        '&rtype=3' +
        '&uploadid=' + TNetEncoding.URL.Encode(UploadId) +
        '&block_list=' + TNetEncoding.URL.Encode(BlockList.ToJSON);
      
      Resp := ApiPost('/file', Params);
      if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      begin
        BlockList.Free;
        Exit(TCloudUploadResult.Fail('CREATE_FAILED', 'Create file failed'));
      end;
      
      Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
      try
        if Json.GetValue<Integer>('errno', -1) = 0 then
          Result := TCloudUploadResult.OK(Json.GetValue<string>('fs_id', ''))
        else
          Result := TCloudUploadResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Create failed'));
      finally
        Json.Free;
      end;
      
      BlockList.Free;
    except
      on E: Exception do
      begin
        BlockList.Free;
        Result := TCloudUploadResult.Fail('EXCEPTION', E.Message);
      end;
    end;
  finally
    ChunkMD5List.Free;
    ChunkStream.Free;
  end;
end;

function TBaiduPanClient.UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
var
  TempFile: string;
  FS: TFileStream;
begin
  TempFile := TPath.GetTempFileName;
  try
    FS := TFileStream.Create(TempFile, fmCreate);
    try
      FS.CopyFrom(AStream, AStream.Size);
    finally
      FS.Free;
    end;
    Result := UploadFromFile(ABucket, AKey, TempFile);
  finally
    if FileExists(TempFile) then
      DeleteFile(TempFile);
  end;
end;

function TBaiduPanClient.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Path, Params: string;
  FileList: TJSONArray;
begin
  Path := ABucket;
  if Path = '' then
    Path := FConfig.RemotePath;
  if not Path.EndsWith('/') then
    Path := Path + '/';
  Path := Path + AKey;
  
  FileList := TJSONArray.Create;
  try
    FileList.Add(Path);
    
    Params := 'method=filemanager' +
      '&opera=delete' +
      '&async=0' +
      '&filelist=' + TNetEncoding.URL.Encode(FileList.ToJSON);
    
    try
      Resp := ApiPost('/file', Params);
      if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          if Json.GetValue<Integer>('errno', -1) = 0 then
            Result := TCloudResult.OK
          else
            Result := TCloudResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Delete failed'));
        finally
          Json.Free;
        end;
      end
      else if Assigned(Resp) then
        Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
      else
        Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
    except
      on E: Exception do
        Result := TCloudResult.Fail('EXCEPTION', E.Message);
    end;
  finally
    FileList.Free;
  end;
end;

function TBaiduPanClient.DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
var
  Key: string;
  R: TCloudResult;
begin
  Result := TCloudResult.OK;
  for Key in AKeys do
  begin
    R := DeleteObject(ABucket, Key);
    if not R.Success then
      Result := R;
  end;
end;

function TBaiduPanClient.CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  SrcPath, DstPath, Params: string;
  FileList: TJSONArray;
  FileItem: TJSONObject;
begin
  SrcPath := ASrcBucket;
  if SrcPath = '' then
    SrcPath := FConfig.RemotePath;
  if not SrcPath.EndsWith('/') then
    SrcPath := SrcPath + '/';
  SrcPath := SrcPath + ASrcKey;
  
  DstPath := ADstBucket;
  if DstPath = '' then
    DstPath := FConfig.RemotePath;
  if not DstPath.EndsWith('/') then
    DstPath := DstPath + '/';
  DstPath := DstPath + ADstKey;
  
  FileList := TJSONArray.Create;
  FileItem := TJSONObject.Create;
  try
    FileItem.AddPair('path', SrcPath);
    FileItem.AddPair('dest', ExtractFilePath(DstPath).TrimRight(['/']));
    FileItem.AddPair('newname', ExtractFileName(DstPath));
    FileItem.AddPair('ondup', 'overwrite');
    FileList.AddElement(FileItem);
    
    Params := 'method=filemanager' +
      '&opera=copy' +
      '&async=0' +
      '&filelist=' + TNetEncoding.URL.Encode(FileList.ToJSON);
    
    try
      Resp := ApiPost('/file', Params);
      if Assigned(Resp) and (Resp.StatusCode >= 200) and (Resp.StatusCode < 300) then
      begin
        Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
        try
          if Json.GetValue<Integer>('errno', -1) = 0 then
            Result := TCloudResult.OK
          else
            Result := TCloudResult.Fail('API_ERROR', Json.GetValue<string>('errmsg', 'Copy failed'));
        finally
          Json.Free;
        end;
      end
      else if Assigned(Resp) then
        Result := TCloudResult.Fail('HTTP_' + IntToStr(Resp.StatusCode), Resp.ContentAsString)
      else
        Result := TCloudResult.Fail('NO_RESPONSE', 'No response');
    except
      on E: Exception do
        Result := TCloudResult.Fail('EXCEPTION', E.Message);
    end;
  finally
    FileList.Free;
  end;
end;

function TBaiduPanClient.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  FullPath: string;
begin
  FullPath := ABucket;
  if FullPath = '' then
    FullPath := FConfig.RemotePath;
  if not FullPath.EndsWith('/') then
    FullPath := FullPath + '/';
  FullPath := FullPath + APath;
  
  Result := CreateRemoteFolder(FullPath);
end;

function TBaiduPanClient.ListBuckets: TArray<string>;
begin
  // 百度网盘没有 bucket 概念，返回默认路径
  SetLength(Result, 1);
  Result[0] := FConfig.RemotePath;
end;

procedure TBaiduPanClient.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
end;

procedure TBaiduPanClient.Cancel;
begin
  FCancelled := True;
end;

procedure TBaiduPanClient.Reset;
begin
  FCancelled := False;
end;

// ICloudStorageResumable

function TBaiduPanClient.InitiateMultipartUpload(const ABucket, AKey: string): string;
begin
  // 百度网盘使用 precreate 获取 uploadid，在 UploadLargeFile 中处理
  Result := '';
end;

function TBaiduPanClient.UploadPart(const ABucket, AKey, AUploadId: string; APartNumber: Integer; AStream: TStream): string;
begin
  // 百度网盘的分片上传在 UploadLargeFile 中统一处理
  Result := '';
end;

function TBaiduPanClient.CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
  const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
begin
  // 百度网盘在 UploadLargeFile 中处理
  Result := TCloudUploadResult.OK;
end;

function TBaiduPanClient.AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
begin
  // 百度网盘不支持显式取消，上传会自动过期
  Result := TCloudResult.OK;
end;

function TBaiduPanClient.DownloadRange(const ABucket, AKey: string; AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
var
  Resp: IHTTPResponse;
  Json: TJSONObject;
  Items: TJSONArray;
  DLink: string;
  Headers: TNetHeaders;
  Path, Params: string;
begin
  Path := ABucket;
  if Path = '' then
    Path := FConfig.RemotePath;
  if not Path.EndsWith('/') then
    Path := Path + '/';
  Path := Path + AKey;
  
  // 获取下载链接
  Params := 'method=filemetas' +
    '&dlink=1' +
    '&path=' + TNetEncoding.URL.Encode(Path);
  
  try
    Resp := ApiGet('/multimedia', Params);
    if not Assigned(Resp) or (Resp.StatusCode < 200) or (Resp.StatusCode >= 300) then
      Exit(TCloudResult.Fail('GET_DLINK_FAILED', 'Failed to get download link'));
    
    Json := TJSONObject.ParseJSONValue(Resp.ContentAsString) as TJSONObject;
    try
      if not Json.TryGetValue<TJSONArray>('list', Items) or (Items.Count = 0) then
        Exit(TCloudResult.Fail('FILE_NOT_FOUND', 'File not found'));
      
      DLink := (Items.Items[0] as TJSONObject).GetValue<string>('dlink', '');
      if DLink = '' then
        Exit(TCloudResult.Fail('NO_DLINK', 'Download link not available'));
    finally
      Json.Free;
    end;
    
    DLink := DLink + '&access_token=' + TNetEncoding.URL.Encode(FConfig.AccessToken);
    
    // Range 请求
    SetLength(Headers, 1);
    Headers[0] := TNameValuePair.Create('Range', Format('bytes=%d-%d', [AStartByte, AEndByte]));
    
    Resp := FHttp.Get(DLink, AStream, Headers);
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
