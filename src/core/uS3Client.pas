unit uS3Client;

{$REGION 'Documentation'}
/// <summary>
/// S3 兼容存储客户端
/// 支持 AWS S3、阿里云 OSS、腾讯云 COS、MinIO、华为 OBS 等
/// 实现 AWS Signature V4 签名认证
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Net.HttpClient,
  System.Net.URLClient, System.NetEncoding, System.Generics.Collections,
  System.Hash, System.DateUtils, Xml.XMLIntf, Xml.XMLDoc, Winapi.Windows,
  uCloudStorageInterface, uLogger;

type
  /// <summary>S3 服务商类型</summary>
  TS3Provider = (
    s3pAWS,        // Amazon Web Services
    s3pAliyunOSS,  // 阿里云 OSS
    s3pTencentCOS, // 腾讯云 COS
    s3pMinIO,      // MinIO
    s3pHuaweiOBS,  // 华为云 OBS
    s3pCustom      // 自定义 S3 兼容服务
  );

  /// <summary>S3 配置</summary>
  TS3Config = class(TCloudStorageConfig)
  private
    FProvider: TS3Provider;
    FAccessKeyId: string;
    // WO-002 R2 返工：TS3Config 是纯内存配置对象，密钥只在内存里存活。
    // 之前每次 SetSecretAccessKey 都用 NewGuid 造一个新密钥名写进
    // DeepBase.Security 且从不删除，导致每次同步/OnTestClick 都往
    // DeepSync.AgentConfig.db 里永久塞一行垃圾。
    FSecretAccessKey: string;
    FEndpoint: string;
    FRegion: string;
    FUseSSL: Boolean;
    FUsePathStyle: Boolean;
    FSignatureVersion: Integer;

    function GetSecretAccessKey: string;
    procedure SetSecretAccessKey(const Value: string);
  public
    constructor Create; reintroduce;
    
    class function CreateForProvider(AProvider: TS3Provider; const ARegion: string = ''): TS3Config;
    
    property Provider: TS3Provider read FProvider write FProvider;
    property AccessKeyId: string read FAccessKeyId write FAccessKeyId;
    property SecretAccessKey: string read GetSecretAccessKey write SetSecretAccessKey;
    property Endpoint: string read FEndpoint write FEndpoint;
    property Region: string read FRegion write FRegion;
    property UseSSL: Boolean read FUseSSL write FUseSSL;
    property UsePathStyle: Boolean read FUsePathStyle write FUsePathStyle;
    property SignatureVersion: Integer read FSignatureVersion write FSignatureVersion;
  end;

  /// <summary>S3 客户端</summary>
  TS3Client = class(TInterfacedObject, ICloudStorage, ICloudStorageResumable)
  private
    FConfig: TS3Config;
    FOwnsConfig: Boolean;  // 是否拥有 Config 的所有权
    FHttpClient: THTTPClient;
    FOnProgress: TCloudProgressEvent;
    FCancelled: Boolean;
    FCancelLock: TObject;
    
    function GetCancelled: Boolean;
    procedure SetCancelled(AValue: Boolean);
    
    // AWS Signature V4
    function GetCanonicalUri(const ABucket, AKey: string): string;
    function GetHost(const ABucket: string): string;
    function BuildURL(const ABucket, AKey: string; const AQueryParams: string = ''): string;
    function SignRequest(const AMethod, ABucket, AKey: string; 
      const AHeaders: TNetHeaders; const AQueryParams: string;
      const APayloadHash: string): TNetHeaders;
    function GetSigningKey(const ADateStamp: string): TBytes;
    function HMACSHA256(const AKey: TBytes; const AData: string): TBytes;
    function SHA256Hash(const AData: string): string; overload;
    function SHA256Hash(const AData: TBytes): string; overload;
    function SHA256HashStream(AStream: TStream): string;
    function GetAmzDate: string;
    function GetDateStamp: string;
    
    // XML Parsing
    function ParseListBucketResult(const AXml: string): TCloudListResult;
    function ParseListAllMyBucketsResult(const AXml: string): TArray<string>;
    function ParseError(const AXml: string; var ACode, AMessage, ARequestId: string): Boolean;
    function ParseInitiateMultipartUploadResult(const AXml: string): string;
    function ParseCompleteMultipartUploadResult(const AXml: string; var AETag: string): Boolean;
    
    // HTTP helpers
    function DoRequest(const AMethod, ABucket, AKey: string;
      const AQueryParams: string; ARequestBody: TStream;
      AResponseBody: TStream; const AExtraHeaders: TNetHeaders): Integer;
    procedure HandleProgress(const ASender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
    
    // DateTime helpers
    function ParseISO8601(const ADateStr: string): TDateTime;
  public
    constructor Create(AConfig: TS3Config; AOwnsConfig: Boolean = False);
    destructor Destroy; override;
    
    // ICloudStorage
    function GetStorageType: TCloudStorageType;
    function TestConnection: TCloudResult;
    function ListObjects(const ABucket, APrefix: string; 
      const AOptions: TCloudListOptions): TCloudListResult;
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
    function UploadPart(const ABucket, AKey, AUploadId: string; 
      APartNumber: Integer; AStream: TStream): string;
    function CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
      const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
    function AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
    function DownloadRange(const ABucket, AKey: string; 
      AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
      
    property Config: TS3Config read FConfig;
  end;

/// <summary>获取 S3 服务商名称</summary>
function S3ProviderName(AProvider: TS3Provider): string;

/// <summary>获取 S3 服务商默认 Endpoint</summary>
function S3ProviderEndpoint(AProvider: TS3Provider; const ARegion: string): string;

/// <summary>XML 1.0 文本实体转义并拒绝非法控制字符（防 XML 注入）</summary>
function S3XmlEscapeText(const AValue: string): string;
function BuildS3DeleteObjectsXml(const AKeys: TArray<string>): string;
function BuildS3CompleteMultipartXml(const AParts: TArray<TPair<Integer, string>>): string;

implementation

uses
  System.NetConsts, System.StrUtils, System.Math, System.Generics.Defaults,
  DeepBase.Config, uSyncthingAPI;

const
  AWS_ALGORITHM = 'AWS4-HMAC-SHA256';
  AWS_SERVICE = 's3';
  AWS_REQUEST = 'aws4_request';
  EMPTY_PAYLOAD_HASH = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
  UNSIGNED_PAYLOAD = 'UNSIGNED-PAYLOAD';

{ Helper Functions }

function S3ProviderName(AProvider: TS3Provider): string;
begin
  case AProvider of
    s3pAWS:        Result := 'Amazon S3';
    s3pAliyunOSS:  Result := 'Aliyun OSS';
    s3pTencentCOS: Result := 'Tencent COS';
    s3pMinIO:      Result := 'MinIO';
    s3pHuaweiOBS:  Result := 'Huawei OBS';
    s3pCustom:     Result := 'Custom S3';
  else
    Result := 'Unknown';
  end;
end;

function S3ProviderEndpoint(AProvider: TS3Provider; const ARegion: string): string;
var
  Region: string;
begin
  Region := ARegion;
  if Region = '' then
    Region := 'us-east-1';
    
  case AProvider of
    s3pAWS:
      Result := Format('s3.%s.amazonaws.com', [Region]);
    s3pAliyunOSS:
      Result := Format('oss-%s.aliyuncs.com', [Region]);
    s3pTencentCOS:
      Result := Format('cos.%s.myqcloud.com', [Region]);
    s3pMinIO:
      Result := 'localhost:9000';
    s3pHuaweiOBS:
      Result := Format('obs.%s.myhuaweicloud.com', [Region]);
  else
    Result := '';
  end;
end;

{ TS3Config }

constructor TS3Config.Create;
begin
  inherited Create(cstS3);
  FProvider := s3pAWS;
  FAccessKeyId := '';
  FSecretAccessKey := '';
  FEndpoint := '';
  FRegion := 'us-east-1';
  FUseSSL := True;
  FUsePathStyle := False;
  FSignatureVersion := 4;
end;

class function TS3Config.CreateForProvider(AProvider: TS3Provider; const ARegion: string): TS3Config;
begin
  Result := TS3Config.Create;
  Result.Provider := AProvider;

  case AProvider of
    s3pAWS:
      begin
        Result.Region := IfThen(ARegion <> '', ARegion, 'us-east-1');
        Result.Endpoint := S3ProviderEndpoint(s3pAWS, Result.Region);
        Result.UsePathStyle := False;
      end;
    s3pAliyunOSS:
      begin
        Result.Region := IfThen(ARegion <> '', ARegion, 'cn-hangzhou');
        Result.Endpoint := S3ProviderEndpoint(s3pAliyunOSS, Result.Region);
        Result.UsePathStyle := False;
      end;
    s3pTencentCOS:
      begin
        Result.Region := IfThen(ARegion <> '', ARegion, 'ap-guangzhou');
        Result.Endpoint := S3ProviderEndpoint(s3pTencentCOS, Result.Region);
        Result.UsePathStyle := False;
      end;
    s3pMinIO:
      begin
        Result.Region := 'us-east-1';
        Result.Endpoint := 'localhost:9000';
        Result.UsePathStyle := True;
        // WO-002 R2: HTTPS is the default; HTTP needs an explicit opt-in.
        Result.UseSSL := True;
      end;
    s3pHuaweiOBS:
      begin
        Result.Region := IfThen(ARegion <> '', ARegion, 'cn-north-4');
        Result.Endpoint := S3ProviderEndpoint(s3pHuaweiOBS, Result.Region);
        Result.UsePathStyle := False;
      end;
  end;
end;

function TS3Config.GetSecretAccessKey: string;
begin
  Result := FSecretAccessKey;
end;

procedure TS3Config.SetSecretAccessKey(const Value: string);
begin
  // 不落库：本对象是内存配置，持久化由 TTaskManager 用
  // DeepSync.CloudTask.<id>.s3SecretKey 统一负责（见字段注释）。
  FSecretAccessKey := Value;
end;

{ TS3Client }

constructor TS3Client.Create(AConfig: TS3Config; AOwnsConfig: Boolean = False);
begin
  inherited Create;
  FConfig := AConfig;
  FOwnsConfig := AOwnsConfig;
  FCancelled := False;
  FCancelLock := TObject.Create;
  
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := FConfig.TimeoutSec * 1000;
  FHttpClient.ResponseTimeout := FConfig.TimeoutSec * 1000;
  FHttpClient.OnReceiveData := HandleProgress;
end;

destructor TS3Client.Destroy;
begin
  FHttpClient.Free;
  if FOwnsConfig then
    FConfig.Free;
  FCancelLock.Free;
  inherited;
end;

function TS3Client.GetStorageType: TCloudStorageType;
begin
  Result := cstS3;
end;

function TS3Client.GetHost(const ABucket: string): string;
begin
  if FConfig.UsePathStyle or (ABucket = '') or
     GetConfigBool('Network.AirGappedMode', False) then
    Result := FConfig.Endpoint
  else
    Result := ABucket + '.' + FConfig.Endpoint;
end;

function TS3Client.GetCanonicalUri(const ABucket, AKey: string): string;
begin
  if FConfig.UsePathStyle or GetConfigBool('Network.AirGappedMode', False) then
  begin
    if ABucket = '' then
      Result := '/'
    else if AKey = '' then
      Result := '/' + ABucket
    else
      Result := '/' + ABucket + '/' + TNetEncoding.URL.Encode(AKey).Replace('%2F', '/');
  end
  else
  begin
    if AKey = '' then
      Result := '/'
    else
      Result := '/' + TNetEncoding.URL.Encode(AKey).Replace('%2F', '/');
  end;
end;

function TS3Client.BuildURL(const ABucket, AKey: string; const AQueryParams: string): string;
var
  Protocol, Host, UriText: string;
  EndpointUri, RequestUri: TUri;
  AirGapped: Boolean;
  I: Integer;
begin
  if FConfig.UseSSL then
    Protocol := 'https://'
  else
    Protocol := 'http://';

  AirGapped := GetConfigBool('Network.AirGappedMode', False);
  FHttpClient.HandleRedirects := not AirGapped;
  if AirGapped then
  begin
    if Trim(FConfig.Endpoint) = '' then
      raise ECloudStorageException.Create('AIRGAP_ENDPOINT_REQUIRED',
        'Air-gapped S3 requires an explicit private endpoint');
    try
      EndpointUri := TUri.Create(Protocol + Trim(FConfig.Endpoint));
    except
      raise ECloudStorageException.Create('AIRGAP_ENDPOINT_INVALID',
        'Air-gapped S3 endpoint is invalid');
    end;
    if (EndpointUri.UserName <> '') or (EndpointUri.Password <> '') or
       (EndpointUri.Query <> '') or (EndpointUri.Fragment <> '') or
       ((EndpointUri.Path <> '') and (EndpointUri.Path <> '/')) or
       not TSyncthingAPI.IsPrivateHost(EndpointUri.Host) then
      raise ECloudStorageException.Create('AIRGAP_ENDPOINT_FORBIDDEN',
        'Air-gapped S3 only accepts private network literals or localhost');

    // 桶名为空是 ListBuckets/TestConnection 的合法形态：请求目标只有 endpoint 本身。
    if ABucket <> '' then
    begin
      if (Length(ABucket) < 3) or (Length(ABucket) > 63) or
         (Pos('..', ABucket) > 0) then
        raise ECloudStorageException.Create('AIRGAP_BUCKET_FORBIDDEN',
          'Air-gapped S3 requires a valid path-style bucket name');
      if not (((ABucket[1] >= 'a') and (ABucket[1] <= 'z')) or
              ((ABucket[1] >= '0') and (ABucket[1] <= '9'))) or
         not (((ABucket[Length(ABucket)] >= 'a') and
               (ABucket[Length(ABucket)] <= 'z')) or
              ((ABucket[Length(ABucket)] >= '0') and
               (ABucket[Length(ABucket)] <= '9'))) then
        raise ECloudStorageException.Create('AIRGAP_BUCKET_FORBIDDEN',
          'Air-gapped S3 bucket must start and end with a letter or digit');
      for I := 1 to Length(ABucket) do
        if not (((ABucket[I] >= 'a') and (ABucket[I] <= 'z')) or
                ((ABucket[I] >= '0') and (ABucket[I] <= '9')) or
                (ABucket[I] = '.') or (ABucket[I] = '-')) then
          raise ECloudStorageException.Create('AIRGAP_BUCKET_FORBIDDEN',
            'Air-gapped S3 bucket contains forbidden characters');
    end;
  end;

  Host := GetHost(ABucket);
  UriText := GetCanonicalUri(ABucket, AKey);

  Result := Protocol + Host + UriText;
  if AQueryParams <> '' then
    Result := Result + '?' + AQueryParams;

  if AirGapped then
  begin
    try
      RequestUri := TUri.Create(Result);
    except
      raise ECloudStorageException.Create('AIRGAP_ENDPOINT_INVALID',
        'Air-gapped S3 request URL is invalid');
    end;
    if not TSyncthingAPI.IsPrivateHost(RequestUri.Host) then
      raise ECloudStorageException.Create('AIRGAP_ENDPOINT_FORBIDDEN',
        'Air-gapped S3 request resolved to a non-private host');
  end;
end;

function TS3Client.GetAmzDate: string;
begin
  Result := FormatDateTime('yyyymmdd"T"hhnnss"Z"', TTimeZone.Local.ToUniversalTime(Now));
end;

function TS3Client.GetDateStamp: string;
begin
  Result := FormatDateTime('yyyymmdd', TTimeZone.Local.ToUniversalTime(Now));
end;

function TS3Client.SHA256Hash(const AData: string): string;
begin
  Result := THashSHA2.GetHashString(AData, THashSHA2.TSHA2Version.SHA256).ToLower;
end;

function TS3Client.SHA256Hash(const AData: TBytes): string;
var
  Hash: THashSHA2;
begin
  Hash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  Hash.Update(AData, Length(AData));
  Result := Hash.HashAsString.ToLower;
end;

function TS3Client.SHA256HashStream(AStream: TStream): string;
var
  Hash: THashSHA2;
  Buffer: TBytes;
  BytesRead: Integer;
  OldPos: Int64;
begin
  OldPos := AStream.Position;
  AStream.Position := 0;
  
  Hash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  SetLength(Buffer, 64 * 1024);
  
  repeat
    BytesRead := AStream.Read(Buffer, Length(Buffer));
    if BytesRead > 0 then
      Hash.Update(Buffer, BytesRead);
  until BytesRead = 0;
  
  Result := Hash.HashAsString.ToLower;
  AStream.Position := OldPos;
end;

function TS3Client.HMACSHA256(const AKey: TBytes; const AData: string): TBytes;
begin
  Result := THashSHA2.GetHMACAsBytes(TEncoding.UTF8.GetBytes(AData), AKey, THashSHA2.TSHA2Version.SHA256);
end;

function TS3Client.GetSigningKey(const ADateStamp: string): TBytes;
var
  KDate, KRegion, KService: TBytes;
begin
  KDate := HMACSHA256(TEncoding.UTF8.GetBytes('AWS4' + FConfig.SecretAccessKey), ADateStamp);
  KRegion := HMACSHA256(KDate, FConfig.Region);
  KService := HMACSHA256(KRegion, AWS_SERVICE);
  Result := HMACSHA256(KService, AWS_REQUEST);
end;

function TS3Client.SignRequest(const AMethod, ABucket, AKey: string;
  const AHeaders: TNetHeaders; const AQueryParams: string;
  const APayloadHash: string): TNetHeaders;
var
  AmzDate, DateStamp, Host, CanonicalUri: string;
  SignedHeaders, CanonicalHeaders, CanonicalRequest: string;
  CredentialScope, StringToSign, Signature, AuthHeader: string;
  SigningKey: TBytes;
  SortedHeaders: TArray<TPair<string, string>>;
  I: Integer;
  HeaderList: TList<TPair<string, string>>;
  H: TNameValuePair;
begin
  AmzDate := GetAmzDate;
  DateStamp := GetDateStamp;
  Host := GetHost(ABucket);
  CanonicalUri := GetCanonicalUri(ABucket, AKey);
  
  // 收集并排序 headers
  HeaderList := TList<TPair<string, string>>.Create;
  try
    HeaderList.Add(TPair<string, string>.Create('host', Host));
    HeaderList.Add(TPair<string, string>.Create('x-amz-content-sha256', APayloadHash));
    HeaderList.Add(TPair<string, string>.Create('x-amz-date', AmzDate));
    
    for H in AHeaders do
      if not SameText(H.Name, 'host') and 
         not SameText(H.Name, 'x-amz-content-sha256') and 
         not SameText(H.Name, 'x-amz-date') then
        HeaderList.Add(TPair<string, string>.Create(LowerCase(H.Name), Trim(H.Value)));
    
    // 排序
    HeaderList.Sort(TComparer<TPair<string, string>>.Construct(
      function(const L, R: TPair<string, string>): Integer
      begin
        Result := CompareText(L.Key, R.Key);
      end));
    
    SortedHeaders := HeaderList.ToArray;
  finally
    HeaderList.Free;
  end;
  
  // Canonical Headers
  CanonicalHeaders := '';
  SignedHeaders := '';
  for I := 0 to Length(SortedHeaders) - 1 do
  begin
    CanonicalHeaders := CanonicalHeaders + SortedHeaders[I].Key + ':' + SortedHeaders[I].Value + #10;
    if I > 0 then
      SignedHeaders := SignedHeaders + ';';
    SignedHeaders := SignedHeaders + SortedHeaders[I].Key;
  end;
  
  // Canonical Request
  CanonicalRequest := AMethod + #10 +
                      CanonicalUri + #10 +
                      AQueryParams + #10 +
                      CanonicalHeaders + #10 +
                      SignedHeaders + #10 +
                      APayloadHash;
  
  // String to Sign
  CredentialScope := DateStamp + '/' + FConfig.Region + '/' + AWS_SERVICE + '/' + AWS_REQUEST;
  StringToSign := AWS_ALGORITHM + #10 +
                  AmzDate + #10 +
                  CredentialScope + #10 +
                  SHA256Hash(CanonicalRequest);
  
  // Signature
  SigningKey := GetSigningKey(DateStamp);
  Signature := THash.DigestAsString(HMACSHA256(SigningKey, StringToSign)).ToLower;
  
  // Authorization Header
  AuthHeader := AWS_ALGORITHM + ' ' +
                'Credential=' + FConfig.AccessKeyId + '/' + CredentialScope + ', ' +
                'SignedHeaders=' + SignedHeaders + ', ' +
                'Signature=' + Signature;
  
  // 构建结果 headers
  SetLength(Result, Length(AHeaders) + 4);
  for I := 0 to Length(AHeaders) - 1 do
    Result[I] := AHeaders[I];
    
  Result[Length(AHeaders)] := TNameValuePair.Create('Host', Host);
  Result[Length(AHeaders) + 1] := TNameValuePair.Create('x-amz-date', AmzDate);
  Result[Length(AHeaders) + 2] := TNameValuePair.Create('x-amz-content-sha256', APayloadHash);
  Result[Length(AHeaders) + 3] := TNameValuePair.Create('Authorization', AuthHeader);
end;

function TS3Client.DoRequest(const AMethod, ABucket, AKey: string;
  const AQueryParams: string; ARequestBody: TStream;
  AResponseBody: TStream; const AExtraHeaders: TNetHeaders): Integer;
var
  URL, PayloadHash: string;
  Headers: TNetHeaders;
  Response: IHTTPResponse;
begin
  if GetCancelled then
    raise ECloudStorageException.Create('CANCELLED', 'Operation cancelled');
    
  URL := BuildURL(ABucket, AKey, AQueryParams);
  
  // 计算 payload hash
  if Assigned(ARequestBody) and (ARequestBody.Size > 0) then
  begin
    PayloadHash := SHA256HashStream(ARequestBody);
    // SHA256HashStream 会读取 Stream，需要重置 Position
    ARequestBody.Position := 0;
  end
  else
    PayloadHash := EMPTY_PAYLOAD_HASH;
  
  // 签名
  Headers := SignRequest(AMethod, ABucket, AKey, AExtraHeaders, AQueryParams, PayloadHash);
  
  try
    if AMethod = 'GET' then
      Response := FHttpClient.Get(URL, AResponseBody, Headers)
    else if AMethod = 'PUT' then
      Response := FHttpClient.Put(URL, ARequestBody, AResponseBody, Headers)
    else if AMethod = 'DELETE' then
      Response := FHttpClient.Delete(URL, AResponseBody, Headers)
    else if AMethod = 'HEAD' then
      Response := FHttpClient.Head(URL, Headers)
    else if AMethod = 'POST' then
      Response := FHttpClient.Post(URL, ARequestBody, AResponseBody, Headers)
    else
      raise ECloudStorageException.Create('INVALID_METHOD', 'Unsupported HTTP method: ' + AMethod);
      
    Result := Response.StatusCode;
  except
    on E: ENetHTTPClientException do
      raise ECloudNetworkException.Create('NETWORK_ERROR', E.Message);
  end;
end;

procedure TS3Client.HandleProgress(const ASender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
var
  Cancel: Boolean;
begin
  Cancel := GetCancelled;
  if Assigned(FOnProgress) then
    FOnProgress(AReadCount, AContentLength, Cancel);
  AAbort := Cancel;
  SetCancelled(Cancel);
end;

function TS3Client.GetCancelled: Boolean;
begin
  TMonitor.Enter(FCancelLock);
  try
    Result := FCancelled;
  finally
    TMonitor.Exit(FCancelLock);
  end;
end;

procedure TS3Client.SetCancelled(AValue: Boolean);
begin
  TMonitor.Enter(FCancelLock);
  try
    FCancelled := AValue;
  finally
    TMonitor.Exit(FCancelLock);
  end;
end;

function TS3Client.ParseISO8601(const ADateStr: string): TDateTime;
begin
  try
    Result := ISO8601ToDate(ADateStr, False);
  except
    Result := 0;
  end;
end;

function SafeParseXML(const AXml: string; out Doc: IXMLDocument; out ErrorMsg: string): Boolean;
const
  MAX_XML_SIZE = 10 * 1024 * 1024; // 10MB max XML size
  MAX_NODE_DEPTH = 20;
  MAX_CHILD_NODES = 10000;
begin
  Result := False;
  ErrorMsg := '';
  Doc := nil;
  
  // Size check
  if Length(AXml) > MAX_XML_SIZE then
  begin
    ErrorMsg := 'XML response exceeds maximum allowed size';
    Exit;
  end;
  
  try
    Doc := TXMLDocument.Create(nil);
    Doc.Active := True;
    Doc.LoadFromXML(AXml);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMsg := 'Failed to parse XML: ' + E.Message;
      Doc := nil;
    end;
  end;
end;

function TS3Client.ParseListBucketResult(const AXml: string): TCloudListResult;
const
  MAX_CONTENTS = 10000;
  MAX_PREFIXES = 1000;
var
  Doc: IXMLDocument;
  Root, Node, Child: IXMLNode;
  Obj: TCloudObject;
  ObjList: TList<TCloudObject>;
  PrefixList: TList<string>;
  I, J, ContentCount, PrefixCount: Integer;
  ErrorMsg: string;
begin
  Result.IsTruncated := False;
  Result.NextContinuationToken := '';
  Result.TotalCount := 0;
  
  if not SafeParseXML(AXml, Doc, ErrorMsg) then
  begin
    Logger.LogError('S3Client', 'ParseListBucketResult: ' + ErrorMsg);
    Exit;
  end;
  
  ObjList := TList<TCloudObject>.Create;
  PrefixList := TList<string>.Create;
  ContentCount := 0;
  PrefixCount := 0;
  try
    Root := Doc.DocumentElement;
    if Root = nil then Exit;
    
    // Limit iteration to prevent DoS
    for I := 0 to Min(Root.ChildNodes.Count - 1, MAX_CONTENTS + MAX_PREFIXES) do
    begin
      Node := Root.ChildNodes[I];
      
      if Node.NodeName = 'IsTruncated' then
        Result.IsTruncated := SameText(Node.Text, 'true')
      else if Node.NodeName = 'NextContinuationToken' then
        Result.NextContinuationToken := Node.Text
      else if Node.NodeName = 'KeyCount' then
        Result.TotalCount := StrToIntDef(Node.Text, 0)
      else if (Node.NodeName = 'Contents') and (ContentCount < MAX_CONTENTS) then
      begin
        Inc(ContentCount);
        Obj.Clear;
        Obj.ObjectType := cotFile;
        Obj.Metadata := nil;
        
        for J := 0 to Min(Node.ChildNodes.Count - 1, 50) do
        begin
          Child := Node.ChildNodes[J];
          if Child.NodeName = 'Key' then
            Obj.Key := Child.Text
          else if Child.NodeName = 'LastModified' then
            Obj.LastModified := ParseISO8601(Child.Text)
          else if Child.NodeName = 'ETag' then
            Obj.ETag := StringReplace(Child.Text, '"', '', [rfReplaceAll])
          else if Child.NodeName = 'Size' then
            Obj.Size := StrToInt64Def(Child.Text, 0)
          else if Child.NodeName = 'StorageClass' then
            Obj.StorageClass := Child.Text;
        end;
        
        Obj.DisplayName := CloudPathFileName(Obj.Key);
        if Obj.Key.EndsWith('/') then
          Obj.ObjectType := cotDirectory;
          
        ObjList.Add(Obj);
      end
      else if (Node.NodeName = 'CommonPrefixes') and (PrefixCount < MAX_PREFIXES) then
      begin
        for J := 0 to Min(Node.ChildNodes.Count - 1, 100) do
        begin
          Child := Node.ChildNodes[J];
          if Child.NodeName = 'Prefix' then
          begin
            PrefixList.Add(Child.Text);
            Inc(PrefixCount);
          end;
        end;
      end;
    end;
    
    Result.Objects := ObjList.ToArray;
    Result.CommonPrefixes := PrefixList.ToArray;
  finally
    ObjList.Free;
    PrefixList.Free;
  end;
end;

function TS3Client.ParseListAllMyBucketsResult(const AXml: string): TArray<string>;
const
  MAX_BUCKETS = 1000;
var
  Doc: IXMLDocument;
  Root, Buckets, Node, Child: IXMLNode;
  BucketList: TList<string>;
  I, J, K, BucketCount: Integer;
  ErrorMsg: string;
begin
  BucketList := TList<string>.Create;
  try
    if not SafeParseXML(AXml, Doc, ErrorMsg) then
    begin
      Logger.LogError('S3Client', 'ParseListAllMyBucketsResult: ' + ErrorMsg);
      Exit;
    end;
    
    Root := Doc.DocumentElement;
    if Root = nil then Exit;
    
    BucketCount := 0;
    for I := 0 to Min(Root.ChildNodes.Count - 1, 10) do
    begin
      if Root.ChildNodes[I].NodeName = 'Buckets' then
      begin
        Buckets := Root.ChildNodes[I];
        for J := 0 to Min(Buckets.ChildNodes.Count - 1, MAX_BUCKETS) do
        begin
          Node := Buckets.ChildNodes[J];
          if Node.NodeName = 'Bucket' then
          begin
            for K := 0 to Min(Node.ChildNodes.Count - 1, 10) do
            begin
              Child := Node.ChildNodes[K];
              if Child.NodeName = 'Name' then
              begin
                BucketList.Add(Child.Text);
                Inc(BucketCount);
                Break;
              end;
            end;
          end;
        end;
        Break;
      end;
    end;
    
    Result := BucketList.ToArray;
  finally
    BucketList.Free;
  end;
end;

function TS3Client.ParseError(const AXml: string; var ACode, AMessage, ARequestId: string): Boolean;
var
  Doc: IXMLDocument;
  Root, Node: IXMLNode;
  I: Integer;
  ErrorMsg: string;
begin
  Result := False;
  ACode := '';
  AMessage := '';
  ARequestId := '';
  
  if not SafeParseXML(AXml, Doc, ErrorMsg) then
  begin
    Logger.LogDebug('S3Client', 'ParseError: ' + ErrorMsg);
    Exit;
  end;
  
  Root := Doc.DocumentElement;
  if Root = nil then Exit;
  
  if Root.NodeName = 'Error' then
  begin
    Result := True;
    for I := 0 to Min(Root.ChildNodes.Count - 1, 20) do
    begin
      Node := Root.ChildNodes[I];
      if Node.NodeName = 'Code' then
        ACode := Node.Text
      else if Node.NodeName = 'Message' then
        AMessage := Node.Text
      else if Node.NodeName = 'RequestId' then
        ARequestId := Node.Text;
    end;
  end;
end;

function TS3Client.ParseInitiateMultipartUploadResult(const AXml: string): string;
var
  Doc: IXMLDocument;
  Root, Node: IXMLNode;
  I: Integer;
  ErrorMsg: string;
begin
  Result := '';
  if not SafeParseXML(AXml, Doc, ErrorMsg) then
  begin
    Logger.LogDebug('S3Client', 'ParseInitiateMultipartUploadResult: ' + ErrorMsg);
    Exit;
  end;
  
  Root := Doc.DocumentElement;
  if Root = nil then Exit;
  
  for I := 0 to Min(Root.ChildNodes.Count - 1, 10) do
  begin
    Node := Root.ChildNodes[I];
    if Node.NodeName = 'UploadId' then
    begin
      Result := Node.Text;
      Break;
    end;
  end;
end;

function TS3Client.ParseCompleteMultipartUploadResult(const AXml: string; var AETag: string): Boolean;
var
  Doc: IXMLDocument;
  Root, Node: IXMLNode;
  I: Integer;
  ErrorMsg: string;
begin
  Result := False;
  AETag := '';
  
  if not SafeParseXML(AXml, Doc, ErrorMsg) then
  begin
    Logger.LogDebug('S3Client', 'ParseCompleteMultipartUploadResult: ' + ErrorMsg);
    Exit;
  end;
  
  Root := Doc.DocumentElement;
  if Root = nil then Exit;
  
  if Root.NodeName = 'CompleteMultipartUploadResult' then
  begin
    Result := True;
    for I := 0 to Min(Root.ChildNodes.Count - 1, 10) do
    begin
      Node := Root.ChildNodes[I];
      if Node.NodeName = 'ETag' then
      begin
        AETag := StringReplace(Node.Text, '"', '', [rfReplaceAll]);
        Break;
      end;
    end;
  end;
end;

function TS3Client.TestConnection: TCloudResult;
var
  Buckets: TArray<string>;
begin
  try
    Buckets := ListBuckets;
    Result := TCloudResult.OK;
  except
    on E: ECloudStorageException do
      Result := TCloudResult.Fail(E.ErrorCode, E.Message);
    on E: Exception do
      Result := TCloudResult.Fail('UNKNOWN', E.Message);
  end;
end;

function TS3Client.ListObjects(const ABucket, APrefix: string;
  const AOptions: TCloudListOptions): TCloudListResult;
var
  QueryParams: string;
  ResponseBody: TStringStream;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
begin
  QueryParams := 'list-type=2';
  if AOptions.Prefix <> '' then
    QueryParams := QueryParams + '&prefix=' + TNetEncoding.URL.Encode(AOptions.Prefix)
  else if APrefix <> '' then
    QueryParams := QueryParams + '&prefix=' + TNetEncoding.URL.Encode(APrefix);
  if AOptions.Delimiter <> '' then
    QueryParams := QueryParams + '&delimiter=' + TNetEncoding.URL.Encode(AOptions.Delimiter);
  if AOptions.MaxKeys > 0 then
    QueryParams := QueryParams + '&max-keys=' + IntToStr(AOptions.MaxKeys);
  if AOptions.ContinuationToken <> '' then
    QueryParams := QueryParams + '&continuation-token=' + TNetEncoding.URL.Encode(AOptions.ContinuationToken);
  if AOptions.StartAfter <> '' then
    QueryParams := QueryParams + '&start-after=' + TNetEncoding.URL.Encode(AOptions.StartAfter);
  
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('GET', ABucket, '', QueryParams, nil, ResponseBody, []);
    
    if StatusCode = 200 then
      Result := ParseListBucketResult(ResponseBody.DataString)
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        raise ECloudStorageException.Create(ErrCode, ErrMsg, ReqId)
      else
        raise ECloudStorageException.Create('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.GetObjectInfo(const ABucket, AKey: string): TCloudObject;
var
  URL: string;
  Headers: TNetHeaders;
  Response: IHTTPResponse;
  PayloadHash: string;
begin
  Result.Clear;
  Result.Key := AKey;
  Result.DisplayName := CloudPathFileName(AKey);
  
  URL := BuildURL(ABucket, AKey, '');
  PayloadHash := EMPTY_PAYLOAD_HASH;
  Headers := SignRequest('HEAD', ABucket, AKey, [], '', PayloadHash);
  
  Response := FHttpClient.Head(URL, Headers);
  
  if Response.StatusCode = 200 then
  begin
    Result.Size := StrToInt64Def(Response.HeaderValue['Content-Length'], 0);
    Result.ETag := StringReplace(Response.HeaderValue['ETag'], '"', '', [rfReplaceAll]);
    Result.ContentType := Response.HeaderValue['Content-Type'];
    Result.LastModified := ParseISO8601(Response.HeaderValue['Last-Modified']);
    Result.ObjectType := cotFile;
  end
  else if Response.StatusCode = 404 then
    raise ECloudObjectNotFound.Create('NOT_FOUND', 'Object not found: ' + AKey)
  else
    raise ECloudStorageException.Create('HTTP_' + IntToStr(Response.StatusCode), 
      'HTTP Error: ' + IntToStr(Response.StatusCode));
end;

function TS3Client.ObjectExists(const ABucket, AKey: string): Boolean;
begin
  try
    GetObjectInfo(ABucket, AKey);
    Result := True;
  except
    on E: ECloudObjectNotFound do
      Result := False;
  end;
end;

function TS3Client.DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
var
  FileStream: TFileStream;
  Dir: string;
begin
  Dir := ExtractFilePath(ALocalPath);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);
    
  FileStream := TFileStream.Create(ALocalPath, fmCreate);
  try
    Result := DownloadToStream(ABucket, AKey, FileStream);
  finally
    FileStream.Free;
  end;
end;

function TS3Client.DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
var
  StatusCode: Integer;
  ErrorStream: TStringStream;
  ErrCode, ErrMsg, ReqId: string;
begin
  ErrorStream := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('GET', ABucket, AKey, '', nil, AStream, []);
    
    if StatusCode = 200 then
      Result := TCloudResult.OK
    else
    begin
      // 尝试解析错误响应
      AStream.Position := 0;
      ErrorStream.CopyFrom(AStream, AStream.Size);
      if ParseError(ErrorStream.DataString, ErrCode, ErrMsg, ReqId) then
        Result := TCloudResult.Fail(ErrCode, ErrMsg)
      else
        Result := TCloudResult.Fail('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ErrorStream.Free;
  end;
end;

function TS3Client.UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
var
  FileStream: TFileStream;
begin
  if not FileExists(ALocalPath) then
  begin
    Result := TCloudUploadResult.Fail('FILE_NOT_FOUND', 'File not found: ' + ALocalPath);
    Exit;
  end;
  
  FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
  try
    Result := UploadFromStream(ABucket, AKey, FileStream);
  finally
    FileStream.Free;
  end;
end;

function TS3Client.UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
var
  ResponseBody: TStringStream;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
  Headers: TNetHeaders;
begin
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    SetLength(Headers, 1);
    Headers[0] := TNameValuePair.Create('Content-Type', 'application/octet-stream');
    
    StatusCode := DoRequest('PUT', ABucket, AKey, '', AStream, ResponseBody, Headers);
    
    if StatusCode in [200, 201] then
    begin
      // ETag 通常在响应头中
      Result := TCloudUploadResult.OK('');
    end
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        Result := TCloudUploadResult.Fail(ErrCode, ErrMsg)
      else
        Result := TCloudUploadResult.Fail('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.DeleteObject(const ABucket, AKey: string): TCloudResult;
var
  ResponseBody: TStringStream;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
begin
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('DELETE', ABucket, AKey, '', nil, ResponseBody, []);
    
    if StatusCode in [200, 204] then
      Result := TCloudResult.OK
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        Result := TCloudResult.Fail(ErrCode, ErrMsg)
      else
        Result := TCloudResult.Fail('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ResponseBody.Free;
  end;
end;

function S3XmlEscapeText(const AValue: string): string;
var
  I: Integer;
  C: Char;
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create(Length(AValue));
  try
    for I := 1 to Length(AValue) do
    begin
      C := AValue[I];
      if (Ord(C) <= $1F) and (C <> #9) and (C <> #10) and (C <> #13) then
        raise EArgumentException.Create('S3 XML value contains invalid XML 1.0 control character');
      case C of
        '&': LSB.Append('&amp;');
        '<': LSB.Append('&lt;');
        '>': LSB.Append('&gt;');
        '"': LSB.Append('&quot;');
        '''': LSB.Append('&apos;');
      else
        LSB.Append(C);
      end;
    end;
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildS3DeleteObjectsXml(const AKeys: TArray<string>): string;
var
  I: Integer;
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    LSB.Append('<?xml version="1.0" encoding="UTF-8"?>').Append(#10);
    LSB.Append('<Delete>').Append(#10);
    LSB.Append('  <Quiet>true</Quiet>').Append(#10);
    for I := 0 to Length(AKeys) - 1 do
    begin
      LSB.Append('  <Object><Key>');
      LSB.Append(S3XmlEscapeText(AKeys[I]));
      LSB.Append('</Key></Object>').Append(#10);
    end;
    LSB.Append('</Delete>');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildS3CompleteMultipartXml(const AParts: TArray<TPair<Integer, string>>): string;
var
  I: Integer;
  LSB: TStringBuilder;
  LETag: string;
begin
  LSB := TStringBuilder.Create;
  try
    LSB.Append('<?xml version="1.0" encoding="UTF-8"?><CompleteMultipartUpload>');
    for I := 0 to Length(AParts) - 1 do
    begin
      LETag := Trim(AParts[I].Value);
      if (Length(LETag) >= 2) and (LETag[1] = '"') and (LETag[Length(LETag)] = '"') then
        LETag := Copy(LETag, 2, Length(LETag) - 2);
      LSB.Append('<Part><PartNumber>');
      LSB.Append(IntToStr(AParts[I].Key));
      LSB.Append('</PartNumber><ETag>"');
      LSB.Append(S3XmlEscapeText(LETag));
      LSB.Append('"</ETag></Part>');
    end;
    LSB.Append('</CompleteMultipartUpload>');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function TS3Client.DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
var
  XmlBody: string;
  RequestBody, ResponseBody: TStringStream;
  StatusCode: Integer;
  Headers: TNetHeaders;
  Md5: TBytes;
  Md5Base64: string;
  ErrCode, ErrMsg, ReqId: string;
begin
  if Length(AKeys) = 0 then
    Exit(TCloudResult.OK);

  // 构建批量删除 XML（对 Key 执行 XML 1.0 实体转义并拦截非法控制字符）
  XmlBody := BuildS3DeleteObjectsXml(AKeys);

  RequestBody := TStringStream.Create(XmlBody, TEncoding.UTF8);
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    // Content-MD5 (base64) per S3 requirement for DeleteObjects
    Md5 := THashMD5.GetHashBytes(XmlBody);
    Md5Base64 := TNetEncoding.Base64.EncodeBytesToString(Md5);

    SetLength(Headers, 2);
    Headers[0] := TNameValuePair.Create('Content-Type', 'application/xml');
    Headers[1] := TNameValuePair.Create('Content-MD5', Md5Base64);

    StatusCode := DoRequest('POST', ABucket, '', 'delete', RequestBody, ResponseBody, Headers);

    if StatusCode = 200 then
      Result := TCloudResult.OK
    else if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
      Result := TCloudResult.Fail(ErrCode, ErrMsg)
    else
      Result := TCloudResult.Fail('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
  finally
    RequestBody.Free;
    ResponseBody.Free;
  end;
end;

function TS3Client.CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
var
  ResponseBody: TStringStream;
  StatusCode: Integer;
  Headers: TNetHeaders;
  CopySource: string;
  ErrCode, ErrMsg, ReqId: string;
begin
  CopySource := '/' + ASrcBucket + '/' + ASrcKey;
  
  SetLength(Headers, 1);
  Headers[0] := TNameValuePair.Create('x-amz-copy-source', TNetEncoding.URL.Encode(CopySource));
  
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('PUT', ADstBucket, ADstKey, '', nil, ResponseBody, Headers);
    
    if StatusCode = 200 then
      Result := TCloudResult.OK
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        Result := TCloudResult.Fail(ErrCode, ErrMsg)
      else
        Result := TCloudResult.Fail('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.CreateDirectory(const ABucket, APath: string): TCloudResult;
var
  DirKey: string;
  EmptyStream: TStringStream;
begin
  // S3 没有真正的目录概念，创建一个以 / 结尾的空对象
  DirKey := APath;
  if not DirKey.EndsWith('/') then
    DirKey := DirKey + '/';
    
  EmptyStream := TStringStream.Create('');
  try
    Result := TCloudResult.OK;
    if UploadFromStream(ABucket, DirKey, EmptyStream).Success then
      Result := TCloudResult.OK
    else
      Result := TCloudResult.Fail('CREATE_DIR_FAILED', 'Failed to create directory');
  finally
    EmptyStream.Free;
  end;
end;

function TS3Client.ListBuckets: TArray<string>;
var
  ResponseBody: TStringStream;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
begin
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('GET', '', '', '', nil, ResponseBody, []);
    
    if StatusCode = 200 then
      Result := ParseListAllMyBucketsResult(ResponseBody.DataString)
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        raise ECloudStorageException.Create(ErrCode, ErrMsg, ReqId)
      else
        raise ECloudStorageException.Create('HTTP_' + IntToStr(StatusCode), 'HTTP Error: ' + IntToStr(StatusCode));
    end;
  finally
    ResponseBody.Free;
  end;
end;

procedure TS3Client.SetOnProgress(AEvent: TCloudProgressEvent);
begin
  FOnProgress := AEvent;
end;

procedure TS3Client.Cancel;
begin
  SetCancelled(True);
end;

procedure TS3Client.Reset;
begin
  SetCancelled(False);
end;

// ICloudStorageResumable

function TS3Client.InitiateMultipartUpload(const ABucket, AKey: string): string;
var
  ResponseBody: TStringStream;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
begin
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('POST', ABucket, AKey, 'uploads=', nil, ResponseBody, []);
    
    if StatusCode = 200 then
      Result := ParseInitiateMultipartUploadResult(ResponseBody.DataString)
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        raise ECloudStorageException.Create(ErrCode, ErrMsg, ReqId)
      else
        raise ECloudStorageException.Create('HTTP_' + IntToStr(StatusCode), 'HTTP Error');
    end;
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.UploadPart(const ABucket, AKey, AUploadId: string;
  APartNumber: Integer; AStream: TStream): string;
var
  ResponseBody: TStringStream;
  QueryParams: string;
  URL, PayloadHash: string;
  Headers: TNetHeaders;
  Response: IHTTPResponse;
begin
  QueryParams := 'partNumber=' + IntToStr(APartNumber) + '&uploadId=' + TNetEncoding.URL.Encode(AUploadId);
  
  URL := BuildURL(ABucket, AKey, QueryParams);
  PayloadHash := SHA256HashStream(AStream);
  Headers := SignRequest('PUT', ABucket, AKey, [], QueryParams, PayloadHash);
  
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    Response := FHttpClient.Put(URL, AStream, ResponseBody, Headers);
    
    if Response.StatusCode = 200 then
      Result := StringReplace(Response.HeaderValue['ETag'], '"', '', [rfReplaceAll])
    else
      raise ECloudStorageException.Create('HTTP_' + IntToStr(Response.StatusCode), 'Upload part failed');
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
  const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
var
  RequestBody, ResponseBody: TStringStream;
  QueryParams, XmlBody, ETag: string;
  StatusCode: Integer;
  ErrCode, ErrMsg, ReqId: string;
begin
  // 构建 CompleteMultipartUpload XML（对 ETag 执行 XML 1.0 实体转义并拦截非法控制字符）
  XmlBody := BuildS3CompleteMultipartXml(AParts);
  
  QueryParams := 'uploadId=' + TNetEncoding.URL.Encode(AUploadId);
  
  RequestBody := TStringStream.Create(XmlBody, TEncoding.UTF8);
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('POST', ABucket, AKey, QueryParams, RequestBody, ResponseBody, []);
    
    if StatusCode = 200 then
    begin
      if ParseCompleteMultipartUploadResult(ResponseBody.DataString, ETag) then
        Result := TCloudUploadResult.OK(ETag)
      else
        Result := TCloudUploadResult.OK('');
    end
    else
    begin
      if ParseError(ResponseBody.DataString, ErrCode, ErrMsg, ReqId) then
        Result := TCloudUploadResult.Fail(ErrCode, ErrMsg)
      else
        Result := TCloudUploadResult.Fail('HTTP_' + IntToStr(StatusCode), 'Complete multipart failed');
    end;
  finally
    RequestBody.Free;
    ResponseBody.Free;
  end;
end;

function TS3Client.AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
var
  ResponseBody: TStringStream;
  QueryParams: string;
  StatusCode: Integer;
begin
  QueryParams := 'uploadId=' + TNetEncoding.URL.Encode(AUploadId);
  
  ResponseBody := TStringStream.Create('', TEncoding.UTF8);
  try
    StatusCode := DoRequest('DELETE', ABucket, AKey, QueryParams, nil, ResponseBody, []);
    
    if StatusCode in [200, 204] then
      Result := TCloudResult.OK
    else
      Result := TCloudResult.Fail('HTTP_' + IntToStr(StatusCode), 'Abort multipart failed');
  finally
    ResponseBody.Free;
  end;
end;

function TS3Client.DownloadRange(const ABucket, AKey: string;
  AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
var
  Headers: TNetHeaders;
  ResponseBody: TMemoryStream;
  URL, PayloadHash: string;
  Response: IHTTPResponse;
begin
  SetLength(Headers, 1);
  Headers[0] := TNameValuePair.Create('Range', Format('bytes=%d-%d', [AStartByte, AEndByte]));
  
  URL := BuildURL(ABucket, AKey, '');
  PayloadHash := EMPTY_PAYLOAD_HASH;
  Headers := SignRequest('GET', ABucket, AKey, Headers, '', PayloadHash);
  
  ResponseBody := TMemoryStream.Create;
  try
    Response := FHttpClient.Get(URL, ResponseBody, Headers);
    
    if Response.StatusCode in [200, 206] then
    begin
      ResponseBody.Position := 0;
      AStream.CopyFrom(ResponseBody, ResponseBody.Size);
      Result := TCloudResult.OK;
    end
    else
      Result := TCloudResult.Fail('HTTP_' + IntToStr(Response.StatusCode), 'Range download failed');
  finally
    ResponseBody.Free;
  end;
end;

end.
