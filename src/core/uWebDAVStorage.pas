unit uWebDAVStorage;

{$REGION 'Documentation'}
/// <summary>
/// WebDAV 存储适配器：把 TWebDAVClient 的目录式 API 包装成 ICloudStorage，
/// 供 TCloudStorageFactory 与同步提供者（TS3SyncProvider）统一调用。
/// WebDAV 没有 bucket 概念，ABucket 参数一律忽略，键即基础 URL 下的相对路径。
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  uCloudStorageInterface, uWebDAVClient;

type
  TWebDAVStorage = class(TInterfacedObject, ICloudStorage)
  private
    FClient: TWebDAVClient;
    FBasePath: string;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    // 已确认存在的目录缓存：逐文件上传时避免每层都做一次 PROPFIND/MKCOL
    FKnownDirectories: TDictionary<string, Boolean>;
    function HrefToKey(const AHref: string): string;
    procedure CollectDirectory(const ADirectoryKey, APrefix: string;
      ADepth: Integer; AVisited: TDictionary<string, Boolean>;
      AObjects: TList<TCloudObject>);
    function EnsureDirectory(const ADirectoryKey: string): TCloudResult;
    function EnsureParentDirectories(const AKey: string): TCloudResult;
    function MapFailure(const AResult: TWebDAVResult): TCloudResult;
    function BuildObject(const AKey: string; const AResource: TWebDAVResource): TCloudObject;
  public
    constructor Create(const ABaseURL, AUsername, APassword: string;
      AVerifySSL: Boolean = True; ATimeoutSec: Integer = 30;
      ATLSMinVersion: Integer = 12);
    destructor Destroy; override;

    function GetStorageType: TCloudStorageType;
    function TestConnection: TCloudResult;
    function ListObjects(const ABucket, APrefix: string;
      const AOptions: TCloudListOptions): TCloudListResult;
    function GetObjectInfo(const ABucket, AKey: string): TCloudObject;
    function ObjectExists(const ABucket, AKey: string): Boolean;
    function DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
    function DownloadToStream(const ABucket, AKey: string;
      AStream: TStream): TCloudResult;
    function UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
    function UploadFromStream(const ABucket, AKey: string;
      AStream: TStream): TCloudUploadResult;
    function DeleteObject(const ABucket, AKey: string): TCloudResult;
    function DeleteObjects(const ABucket: string;
      const AKeys: TArray<string>): TCloudResult;
    function CopyObject(const ASrcBucket, ASrcKey, ADstBucket,
      ADstKey: string): TCloudResult;
    function CreateDirectory(const ABucket, APath: string): TCloudResult;
    function ListBuckets: TArray<string>;
    procedure SetOnProgress(AEvent: TCloudProgressEvent);
    procedure Cancel;
    procedure Reset;
  end;

/// <summary>提取基础 URL 的路径部分（无尾斜杠，根路径为空串）</summary>
function ExtractWebDAVBasePath(const ABaseURL: string): string;

implementation

uses
  System.StrUtils, System.Net.URLClient, System.NetEncoding;

const
  MAX_DIRECTORY_DEPTH = 32;

function ExtractWebDAVBasePath(const ABaseURL: string): string;
var
  URI: TURI;
begin
  Result := '';
  try
    URI := TURI.Create(ABaseURL);
    Result := URI.Path;
  except
    Result := '';
  end;
  while Result.EndsWith('/') do
    Result := Result.Substring(0, Length(Result) - 1);
end;

constructor TWebDAVStorage.Create(const ABaseURL, AUsername, APassword: string;
  AVerifySSL: Boolean; ATimeoutSec: Integer; ATLSMinVersion: Integer);
var
  Config: TWebDAVConfig;
begin
  inherited Create;
  Config := TWebDAVConfig.Default;
  Config.BaseURL := Trim(ABaseURL);
  Config.Username := AUsername;
  Config.Password := APassword;
  if Config.Username = '' then
    Config.AuthType := watNone
  else
    Config.AuthType := watBasic;
  Config.VerifySSL := AVerifySSL;
  if ATimeoutSec > 0 then
    Config.TimeoutSec := ATimeoutSec;
  if ATLSMinVersion > 0 then
    Config.TLSMinVersion := ATLSMinVersion;
  FClient := TWebDAVClient.Create(Config);
  FBasePath := ExtractWebDAVBasePath(Config.BaseURL);
  FKnownDirectories := TDictionary<string, Boolean>.Create;
  FCancelled := False;
end;

destructor TWebDAVStorage.Destroy;
begin
  FKnownDirectories.Free;
  FClient.Free;
  inherited;
end;

function TWebDAVStorage.HrefToKey(const AHref: string): string;
var
  S: string;
  SlashPos: Integer;
begin
  S := AHref;
  // 部分服务器返回绝对 URL 而不是路径，统一截成路径
  if S.StartsWith('http://', True) or S.StartsWith('https://', True) then
  begin
    SlashPos := Pos('://', S) + 2;
    SlashPos := Pos('/', S, SlashPos + 1);
    if SlashPos > 0 then
      S := S.Substring(SlashPos - 1)
    else
      S := '/';
  end;
  // 去掉 query/fragment，避免把签名参数当成键的一部分
  SlashPos := Pos('?', S);
  if SlashPos > 0 then
    S := S.Substring(0, SlashPos - 1);
  SlashPos := Pos('#', S);
  if SlashPos > 0 then
    S := S.Substring(0, SlashPos - 1);

  if FBasePath <> '' then
  begin
    if S.StartsWith(FBasePath + '/', False) then
      S := S.Substring(Length(FBasePath) + 1)
    else if SameText(S, FBasePath) then
      S := '';
  end;
  while S.StartsWith('/') do
    S := S.Substring(1);
  Result := S;
end;

function TWebDAVStorage.MapFailure(const AResult: TWebDAVResult): TCloudResult;
var
  Code: string;
begin
  if AResult.Success then
    Exit(TCloudResult.OK);
  case AResult.StatusCode of
    401, 403: Code := 'ACCESS_DENIED';
    404: Code := 'NOT_FOUND';
    409: Code := 'CONFLICT';
    0: Code := 'NETWORK_ERROR';
  else
    Code := 'WEBDAV_ERROR';
  end;
  Result := TCloudResult.Fail(Code, AResult.ErrorMessage);
end;

function TWebDAVStorage.BuildObject(const AKey: string;
  const AResource: TWebDAVResource): TCloudObject;
begin
  Result := Default(TCloudObject);
  Result.Key := AKey;
  if AResource.DisplayName <> '' then
    Result.DisplayName := AResource.DisplayName
  else
    Result.DisplayName := CloudPathFileName(AKey);
  if AResource.IsCollection then
    Result.ObjectType := cotDirectory
  else
    Result.ObjectType := cotFile;
  Result.Size := AResource.ContentLength;
  Result.LastModified := AResource.LastModified;
  Result.ETag := AResource.ETag;
  Result.ContentType := AResource.ContentType;
  Result.StorageClass := '';
  Result.Metadata := nil;
end;

function TWebDAVStorage.GetStorageType: TCloudStorageType;
begin
  Result := cstWebDAV;
end;

function TWebDAVStorage.TestConnection: TCloudResult;
begin
  try
    Result := MapFailure(FClient.TestConnection);
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

procedure TWebDAVStorage.CollectDirectory(const ADirectoryKey, APrefix: string;
  ADepth: Integer; AVisited: TDictionary<string, Boolean>;
  AObjects: TList<TCloudObject>);
var
  Resources: TWebDAVResourceArray;
  Resource: TWebDAVResource;
  Key, SelfKey, RequestPath: string;
begin
  if FCancelled or (ADepth > MAX_DIRECTORY_DEPTH) then
    Exit;

  SelfKey := ADirectoryKey;
  while SelfKey.EndsWith('/') do
    SelfKey := SelfKey.Substring(0, Length(SelfKey) - 1);
  if AVisited.ContainsKey(SelfKey.ToLower) then
    Exit;
  AVisited.Add(SelfKey.ToLower, True);

  if SelfKey = '' then
    RequestPath := '/'
  else
    RequestPath := '/' + SelfKey;

  Resources := FClient.ListDirectory(RequestPath, 1);
  for Resource in Resources do
  begin
    if FCancelled then
      Exit;
    Key := HrefToKey(Resource.Href);
    if Resource.IsCollection then
    begin
      while Key.EndsWith('/') do
        Key := Key.Substring(0, Length(Key) - 1);
      if SameText(Key, SelfKey) then
        Continue;
      if Key <> '' then
        CollectDirectory(Key, APrefix, ADepth + 1, AVisited, AObjects);
    end
    else
    begin
      if Key = '' then
        Continue;
      if (APrefix <> '') and not Key.StartsWith(APrefix) then
        Continue;
      AObjects.Add(BuildObject(Key, Resource));
    end;
  end;
end;

function TWebDAVStorage.ListObjects(const ABucket, APrefix: string;
  const AOptions: TCloudListOptions): TCloudListResult;
var
  Objects: TList<TCloudObject>;
  Visited: TDictionary<string, Boolean>;
  Prefix, StartDir, FilterPrefix: string;
  Info: TWebDAVResource;
  Resource: TWebDAVResource;
begin
  Result := Default(TCloudListResult);
  Objects := TList<TCloudObject>.Create;
  Visited := TDictionary<string, Boolean>.Create;
  try
    Prefix := NormalizeCloudPath(APrefix);
    while Prefix.EndsWith('/') do
      Prefix := Prefix.Substring(0, Length(Prefix) - 1);

    if Prefix = '' then
    begin
      StartDir := '';
      FilterPrefix := '';
      CollectDirectory(StartDir, FilterPrefix, 0, Visited, Objects);
    end
    else
    begin
      Info := FClient.GetResourceInfo('/' + Prefix);
      if Info.Href <> '' then
      begin
        if Info.IsCollection then
        begin
          StartDir := Prefix;
          FilterPrefix := Prefix + '/';
          CollectDirectory(StartDir, FilterPrefix, 0, Visited, Objects);
        end
        else
        begin
          Resource := Info;
          Objects.Add(BuildObject(Prefix, Resource));
        end;
      end
      else
      begin
        // 前缀可能只是文件名的一部分：列父目录后按前缀过滤
        StartDir := CloudPathParent(Prefix);
        while StartDir.EndsWith('/') do
          StartDir := StartDir.Substring(0, Length(StartDir) - 1);
        FilterPrefix := Prefix;
        CollectDirectory(StartDir, FilterPrefix, 0, Visited, Objects);
      end;
    end;

    Result.Objects := Objects.ToArray;
    Result.IsTruncated := False;
    Result.NextContinuationToken := '';
    Result.TotalCount := Length(Result.Objects);
  finally
    Visited.Free;
    Objects.Free;
  end;
end;

function TWebDAVStorage.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  Key: string;
  Resource: TWebDAVResource;
begin
  Result := Default(TCloudObject);
  Key := NormalizeCloudPath(AKey);
  while Key.EndsWith('/') do
    Key := Key.Substring(0, Length(Key) - 1);
  if Key = '' then
    Exit;
  Resource := FClient.GetResourceInfo('/' + Key);
  if Resource.Href = '' then
    Exit;
  Result := BuildObject(Key, Resource);
end;

function TWebDAVStorage.ObjectExists(const ABucket, AKey: string): Boolean;
var
  Key: string;
begin
  Key := NormalizeCloudPath(AKey);
  if Key = '' then
    Exit(False);
  try
    Result := FClient.Exists('/' + Key);
  except
    Result := False;
  end;
end;

function TWebDAVStorage.DownloadToFile(const ABucket, AKey,
  ALocalPath: string): TCloudResult;
var
  Key: string;
begin
  Key := NormalizeCloudPath(AKey);
  try
    Result := MapFailure(FClient.DownloadFile('/' + Key, ALocalPath));
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.DownloadToStream(const ABucket, AKey: string;
  AStream: TStream): TCloudResult;
var
  Key: string;
begin
  Key := NormalizeCloudPath(AKey);
  try
    Result := MapFailure(FClient.DownloadToStream('/' + Key, AStream));
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.EnsureDirectory(const ADirectoryKey: string): TCloudResult;
var
  Segments: TArray<string>;
  Current: string;
  I: Integer;
  R: TWebDAVResult;
begin
  Result := TCloudResult.OK;
  if ADirectoryKey = '' then
    Exit;
  if FKnownDirectories.ContainsKey(ADirectoryKey.ToLower) then
    Exit;

  Segments := ADirectoryKey.Split(['/']);
  Current := '';
  for I := 0 to High(Segments) do
  begin
    if Segments[I] = '' then
      Continue;
    if Current = '' then
      Current := Segments[I]
    else
      Current := Current + '/' + Segments[I];
    if FKnownDirectories.ContainsKey(Current.ToLower) then
      Continue;
    if not FClient.Exists('/' + Current) then
    begin
      R := FClient.CreateDirectory('/' + Current);
      if not R.Success and not FClient.Exists('/' + Current) then
        Exit(MapFailure(R));
    end;
    FKnownDirectories.AddOrSetValue(Current.ToLower, True);
  end;
end;

function TWebDAVStorage.EnsureParentDirectories(const AKey: string): TCloudResult;
var
  Dir: string;
begin
  Dir := CloudPathParent(AKey);
  while Dir.EndsWith('/') do
    Dir := Dir.Substring(0, Length(Dir) - 1);
  Result := EnsureDirectory(Dir);
end;

function TWebDAVStorage.UploadFromFile(const ABucket, AKey,
  ALocalPath: string): TCloudUploadResult;
var
  Key: string;
  DirResult: TCloudResult;
  R: TWebDAVResult;
begin
  Key := NormalizeCloudPath(AKey);
  DirResult := EnsureParentDirectories(Key);
  if not DirResult.Success then
    Exit(TCloudUploadResult.Fail(DirResult.ErrorCode, DirResult.ErrorMessage));
  try
    R := FClient.UploadFile(ALocalPath, '/' + Key);
    if R.Success then
      Result := TCloudUploadResult.OK('')
    else
      Result := TCloudUploadResult.Fail(MapFailure(R).ErrorCode, R.ErrorMessage);
  except
    on E: Exception do
      Result := TCloudUploadResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.UploadFromStream(const ABucket, AKey: string;
  AStream: TStream): TCloudUploadResult;
var
  Key: string;
  DirResult: TCloudResult;
  R: TWebDAVResult;
begin
  Key := NormalizeCloudPath(AKey);
  DirResult := EnsureParentDirectories(Key);
  if not DirResult.Success then
    Exit(TCloudUploadResult.Fail(DirResult.ErrorCode, DirResult.ErrorMessage));
  try
    R := FClient.UploadFromStream(AStream, '/' + Key);
    if R.Success then
      Result := TCloudUploadResult.OK('')
    else
      Result := TCloudUploadResult.Fail(MapFailure(R).ErrorCode, R.ErrorMessage);
  except
    on E: Exception do
      Result := TCloudUploadResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  Key: string;
begin
  Key := NormalizeCloudPath(AKey);
  try
    Result := MapFailure(FClient.Delete('/' + Key));
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.DeleteObjects(const ABucket: string;
  const AKeys: TArray<string>): TCloudResult;
var
  Key: string;
  ItemResult: TCloudResult;
begin
  Result := TCloudResult.OK;
  for Key in AKeys do
  begin
    ItemResult := DeleteObject(ABucket, Key);
    if not ItemResult.Success then
      Result := ItemResult;
  end;
end;

function TWebDAVStorage.CopyObject(const ASrcBucket, ASrcKey, ADstBucket,
  ADstKey: string): TCloudResult;
var
  SrcKey, DstKey: string;
  DirResult: TCloudResult;
begin
  SrcKey := NormalizeCloudPath(ASrcKey);
  DstKey := NormalizeCloudPath(ADstKey);
  DirResult := EnsureParentDirectories(DstKey);
  if not DirResult.Success then
    Exit(DirResult);
  try
    Result := MapFailure(FClient.Copy('/' + SrcKey, '/' + DstKey));
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  Key: string;
begin
  Key := NormalizeCloudPath(APath);
  while Key.EndsWith('/') do
    Key := Key.Substring(0, Length(Key) - 1);
  try
    Result := EnsureDirectory(Key);
  except
    on E: Exception do
      Result := TCloudResult.Fail('NETWORK_ERROR', E.Message);
  end;
end;

function TWebDAVStorage.ListBuckets: TArray<string>;
begin
  SetLength(Result, 0);
end;

procedure TWebDAVStorage.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
  if Assigned(FOnProgress) then
    FClient.OnProgress :=
      procedure(ABytesTransferred, ATotalBytes: Int64; var ACancel: Boolean)
      begin
        if Assigned(FOnProgress) then
          FOnProgress(ABytesTransferred, ATotalBytes, ACancel);
      end
  else
    FClient.OnProgress := nil;
end;

procedure TWebDAVStorage.Cancel;
begin
  FCancelled := True;
  FClient.Cancel;
end;

procedure TWebDAVStorage.Reset;
begin
  FCancelled := False;
  FClient.Reset;
  FKnownDirectories.Clear;
end;

end.
