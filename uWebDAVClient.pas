unit uWebDAVClient;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Net.HttpClient,
  System.Net.URLClient, System.NetEncoding, System.Generics.Collections,
  Xml.XMLIntf, Xml.XMLDoc, Winapi.Windows, uLogger, uExceptionHandler,
  System.Net.HttpClientComponent;

type
  /// <summary>WebDAV 文件/目录信息</summary>
  TWebDAVResource = record
    Href: string;           // 资源路径
    DisplayName: string;    // 显示名称
    IsCollection: Boolean;  // 是否为目录
    ContentLength: Int64;   // 文件大小
    LastModified: TDateTime;// 最后修改时间
    ETag: string;           // ETag (用于版本控制)
    ContentType: string;    // MIME 类型
  end;

  TWebDAVResourceArray = TArray<TWebDAVResource>;

  /// <summary>WebDAV 操作进度回调</summary>
  TWebDAVProgressEvent = reference to procedure(BytesTransferred, TotalBytes: Int64; var Cancel: Boolean);

  /// <summary>WebDAV 操作结果</summary>
  TWebDAVResult = record
    Success: Boolean;
    StatusCode: Integer;
    StatusText: string;
    ErrorMessage: string;
    class function OK: TWebDAVResult; static;
    class function Fail(const AMessage: string; AStatusCode: Integer = 0): TWebDAVResult; static;
  end;

  /// <summary>WebDAV 认证类型</summary>
  TWebDAVAuthType = (watNone, watBasic, watDigest);

  /// <summary>WebDAV 客户端配置</summary>
  TWebDAVConfig = record
    BaseURL: string;          // WebDAV 服务器基础 URL
    Username: string;         // 用户名
    Password: string;         // 密码
    AuthType: TWebDAVAuthType;// 认证类型
    TimeoutSec: Integer;      // 超时（秒）
    VerifySSL: Boolean;       // 是否验证 SSL 证书
    TLSMinVersion: Integer;   // 最低 TLS 版本 (0=默认, 10=TLS1.0, 11=TLS1.1, 12=TLS1.2, 13=TLS1.3)
    EnableResume: Boolean;    // 是否启用断点续传
    ChunkSize: Int64;         // 分块大小（默认 4MB）
    MaxResumeAge: Integer;    // 状态文件最大保留时间（秒，默认 24 小时）
    class function Default: TWebDAVConfig; static;
  end;

  /// <summary>传输状态记录（用于断点续传）</summary>
  TWebDAVTransferState = record
    LocalPath: string;        // 本地文件路径
    RemotePath: string;       // 远程文件路径
    BytesTransferred: Int64;  // 已传输字节数
    TotalSize: Int64;         // 文件总大小
    ETag: string;             // 文件 ETag（用于验证文件未修改）
    LastModified: TDateTime;  // 远程文件最后修改时间
    Timestamp: TDateTime;     // 状态保存时间
    IsUpload: Boolean;        // True=上传, False=下载
  end;

  /// <summary>WebDAV HTTP 客户端</summary>
  TWebDAVClient = class
  private
    FConfig: TWebDAVConfig;
    FHttpClient: THTTPClient;
    FOnProgress: TWebDAVProgressEvent;
    FCancelled: Boolean;

    function BuildURL(const APath: string): string;
    function CreateRequest(const AMethod, APath: string): IHTTPRequest;
    procedure SetupAuth(const ARequest: IHTTPRequest);
    procedure ConfigureSSL;
    procedure HandleValidateCertificate(const Sender: TObject;
      const ARequest: TURLRequest; const Certificate: TCertificate; var Accepted: Boolean);
    function ParseMultiStatus(const AXml: string): TWebDAVResourceArray;
    function ParseResourceFromResponse(const ANode: IXMLNode; const ABaseHref: string): TWebDAVResource;
    function DateTimeFromRFC1123(const ADateStr: string): TDateTime;
    procedure HandleProgress(const ASender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
  public
    constructor Create(const AConfig: TWebDAVConfig);
    destructor Destroy; override;

    /// <summary>测试连接</summary>
    function TestConnection: TWebDAVResult;

    /// <summary>列出目录内容 (PROPFIND)</summary>
    function ListDirectory(const APath: string; ADepth: Integer = 1): TWebDAVResourceArray;

    /// <summary>获取资源属性 (PROPFIND depth=0)</summary>
    function GetResourceInfo(const APath: string): TWebDAVResource;

    /// <summary>下载文件 (GET)</summary>
    function DownloadFile(const ARemotePath, ALocalPath: string): TWebDAVResult;

    /// <summary>下载到流 (GET)</summary>
    function DownloadToStream(const ARemotePath: string; AStream: TStream): TWebDAVResult;

    /// <summary>上传文件 (PUT)</summary>
    function UploadFile(const ALocalPath, ARemotePath: string): TWebDAVResult;

    /// <summary>从流上传 (PUT)</summary>
    function UploadFromStream(AStream: TStream; const ARemotePath: string): TWebDAVResult;

    /// <summary>创建目录 (MKCOL)</summary>
    function CreateDirectory(const APath: string): TWebDAVResult;

    /// <summary>删除资源 (DELETE)</summary>
    function Delete(const APath: string): TWebDAVResult;

    /// <summary>移动/重命名资源 (MOVE)</summary>
    function Move(const ASourcePath, ADestPath: string; AOverwrite: Boolean = True): TWebDAVResult;

    /// <summary>复制资源 (COPY)</summary>
    function Copy(const ASourcePath, ADestPath: string; AOverwrite: Boolean = True): TWebDAVResult;

    /// <summary>检查资源是否存在</summary>
    function Exists(const APath: string): Boolean;

    /// <summary>取消当前操作</summary>
    procedure Cancel;

    /// <summary>重置取消状态</summary>
    procedure Reset;

    /// <summary>下载文件（支持断点续传）</summary>
    function DownloadFileResumable(const ARemotePath, ALocalPath: string): TWebDAVResult;

    /// <summary>上传文件（支持断点续传）</summary>
    function UploadFileResumable(const ALocalPath, ARemotePath: string): TWebDAVResult;

    /// <summary>获取传输状态</summary>
    function GetTransferState(const ALocalPath, ARemotePath: string; AIsUpload: Boolean): TWebDAVTransferState;

    /// <summary>保存传输状态</summary>
    procedure SaveTransferState(const AState: TWebDAVTransferState);

    /// <summary>清理传输状态</summary>
    procedure ClearTransferState(const ALocalPath, ARemotePath: string; AIsUpload: Boolean);

    /// <summary>清理过期的传输状态文件</summary>
    procedure CleanupExpiredStates;

    property Config: TWebDAVConfig read FConfig write FConfig;
    property OnProgress: TWebDAVProgressEvent read FOnProgress write FOnProgress;
    property Cancelled: Boolean read FCancelled;
  end;

  /// <summary>WebDAV 专用异常</summary>
  EWebDAVException = class(ENetworkException)
  public
    constructor Create(const AMessage: string; AStatusCode: Integer = 0);
  end;

/// <summary>判断 URL 是否为 WebDAV 路径</summary>
function IsWebDAVPath(const APath: string): Boolean;

/// <summary>从 URL 提取服务器基础地址</summary>
function ExtractWebDAVBaseURL(const AURL: string): string;

/// <summary>从 URL 提取资源路径</summary>
function ExtractWebDAVResourcePath(const AURL: string): string;

implementation

uses
  System.DateUtils, System.RegularExpressions, System.Hash, System.JSON, System.Math;

const
  HTTP_OK = 200;
  HTTP_CREATED = 201;
  HTTP_NO_CONTENT = 204;
  HTTP_PARTIAL_CONTENT = 206;
  HTTP_MULTI_STATUS = 207;
  HTTP_UNAUTHORIZED = 401;
  HTTP_FORBIDDEN = 403;
  HTTP_NOT_FOUND = 404;
  HTTP_METHOD_NOT_ALLOWED = 405;
  HTTP_CONFLICT = 409;
  HTTP_PRECONDITION_FAILED = 412;
  HTTP_RANGE_NOT_SATISFIABLE = 416;

  TRANSFER_STATE_DIR = 'syncLocal_webdav_transfer';

{ Helper functions for transfer state }

function GetTransferStateDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, TRANSFER_STATE_DIR);
end;

function GetTransferStateFileName(const ALocalPath, ARemotePath: string; AIsUpload: Boolean): string;
var
  Key: string;
begin
  Key := ALocalPath + '|' + ARemotePath + '|' + BoolToStr(AIsUpload, True);
  Result := THashMD5.GetHashString(Key) + '.json';
end;

{ TWebDAVResult }

class function TWebDAVResult.OK: TWebDAVResult;
begin
  Result.Success := True;
  Result.StatusCode := HTTP_OK;
  Result.StatusText := 'OK';
  Result.ErrorMessage := '';
end;

class function TWebDAVResult.Fail(const AMessage: string; AStatusCode: Integer): TWebDAVResult;
begin
  Result.Success := False;
  Result.StatusCode := AStatusCode;
  Result.StatusText := '';
  Result.ErrorMessage := AMessage;
end;

{ TWebDAVConfig }

class function TWebDAVConfig.Default: TWebDAVConfig;
begin
  Result.BaseURL := '';
  Result.Username := '';
  Result.Password := '';
  Result.AuthType := watBasic;
  Result.TimeoutSec := 30;
  Result.VerifySSL := True;
  Result.TLSMinVersion := 12;             // 默认最低 TLS 1.2
  Result.EnableResume := True;            // 默认启用断点续传
  Result.ChunkSize := 4 * 1024 * 1024;    // 默认 4MB 分块
  Result.MaxResumeAge := 24 * 60 * 60;    // 默认 24 小时
end;

{ EWebDAVException }

constructor EWebDAVException.Create(const AMessage: string; AStatusCode: Integer);
begin
  inherited Create(AMessage, AStatusCode);
end;

{ TWebDAVClient }

constructor TWebDAVClient.Create(const AConfig: TWebDAVConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := FConfig.TimeoutSec * 1000;
  FHttpClient.ResponseTimeout := FConfig.TimeoutSec * 1000;
  FHttpClient.HandleRedirects := True;
  FCancelled := False;
  
  // 配置 SSL/TLS
  ConfigureSSL;
end;

procedure TWebDAVClient.ConfigureSSL;
var
  Protocols: THTTPSecureProtocols;
begin
  // 配置 SSL 证书验证回调
  FHttpClient.OnValidateServerCertificate := HandleValidateCertificate;
  
  // 配置 TLS 版本
  Protocols := [];
  case FConfig.TLSMinVersion of
    0:  Protocols := [THTTPSecureProtocol.SSL3, THTTPSecureProtocol.TLS1,
                      THTTPSecureProtocol.TLS11, THTTPSecureProtocol.TLS12,
                      THTTPSecureProtocol.TLS13];
    10: Protocols := [THTTPSecureProtocol.TLS1, THTTPSecureProtocol.TLS11,
                      THTTPSecureProtocol.TLS12, THTTPSecureProtocol.TLS13];
    11: Protocols := [THTTPSecureProtocol.TLS11, THTTPSecureProtocol.TLS12,
                      THTTPSecureProtocol.TLS13];
    12: Protocols := [THTTPSecureProtocol.TLS12, THTTPSecureProtocol.TLS13];
    13: Protocols := [THTTPSecureProtocol.TLS13];
  else
    Protocols := [THTTPSecureProtocol.TLS12, THTTPSecureProtocol.TLS13];
  end;
  
  FHttpClient.SecureProtocols := Protocols;
  
  Logger.LogDebug('WebDAVClient', Format('SSL configured: VerifySSL=%s, TLSMinVersion=%d',
    [BoolToStr(FConfig.VerifySSL, True), FConfig.TLSMinVersion]));
end;

procedure TWebDAVClient.HandleValidateCertificate(const Sender: TObject;
  const ARequest: TURLRequest; const Certificate: TCertificate; var Accepted: Boolean);
begin
  if not FConfig.VerifySSL then
  begin
    // 跳过 SSL 证书验证（不安全，仅用于测试/内网）
    Accepted := True;
    Logger.LogWarning('WebDAVClient', 'SSL certificate verification skipped (insecure)');
  end
  else
  begin
    // 默认行为：依赖系统证书存储验证
    // 证书已经由 THTTPClient 验证，这里只做日志
    Accepted := True;
    if Certificate.Subject <> '' then
      Logger.LogDebug('WebDAVClient', 'SSL certificate accepted: ' + Certificate.Subject);
  end;
end;

destructor TWebDAVClient.Destroy;
begin
  FHttpClient.Free;
  inherited;
end;

function TWebDAVClient.BuildURL(const APath: string): string;
var
  BasePath, ResourcePath: string;
begin
  BasePath := FConfig.BaseURL;
  if BasePath.EndsWith('/') then
    BasePath := BasePath.Substring(0, Length(BasePath) - 1);

  ResourcePath := APath;
  if not ResourcePath.StartsWith('/') then
    ResourcePath := '/' + ResourcePath;

  Result := BasePath + TNetEncoding.URL.EncodePath(ResourcePath);
end;

function TWebDAVClient.CreateRequest(const AMethod, APath: string): IHTTPRequest;
begin
  Result := FHttpClient.GetRequest(AMethod, BuildURL(APath));
  SetupAuth(Result);
end;

procedure TWebDAVClient.SetupAuth(const ARequest: IHTTPRequest);
var
  AuthStr: string;
begin
  if (FConfig.Username <> '') and (FConfig.AuthType = watBasic) then
  begin
    AuthStr := TNetEncoding.Base64.Encode(FConfig.Username + ':' + FConfig.Password);
    ARequest.SetHeaderValue('Authorization', 'Basic ' + AuthStr);
  end;
end;

procedure TWebDAVClient.HandleProgress(const ASender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
begin
  if FCancelled then
  begin
    AAbort := True;
    Exit;
  end;

  if Assigned(FOnProgress) then
    FOnProgress(AReadCount, AContentLength, AAbort);

  if AAbort then
    FCancelled := True;
end;

function TWebDAVClient.TestConnection: TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Connection failed');
  try
    Request := CreateRequest('OPTIONS', '/');
    Response := FHttpClient.Execute(Request);

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_OK, HTTP_NO_CONTENT] then
    begin
      // 检查是否支持 WebDAV
      if Response.HeaderValue['DAV'] <> '' then
      begin
        Result.Success := True;
        Result.ErrorMessage := '';
        Logger.LogInfo('WebDAVClient', 'Connection test successful: ' + FConfig.BaseURL);
      end
      else
        Result.ErrorMessage := 'Server does not support WebDAV';
    end
    else if Response.StatusCode = HTTP_UNAUTHORIZED then
      Result.ErrorMessage := 'Authentication failed'
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.TestConnection');
    end;
  end;
end;

function TWebDAVClient.ListDirectory(const APath: string; ADepth: Integer): TWebDAVResourceArray;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
  RequestBody: TStringStream;
begin
  SetLength(Result, 0);
  RequestBody := TStringStream.Create(
    '<?xml version="1.0" encoding="utf-8"?>' +
    '<D:propfind xmlns:D="DAV:">' +
    '<D:prop>' +
    '<D:displayname/>' +
    '<D:resourcetype/>' +
    '<D:getcontentlength/>' +
    '<D:getlastmodified/>' +
    '<D:getetag/>' +
    '<D:getcontenttype/>' +
    '</D:prop>' +
    '</D:propfind>', TEncoding.UTF8);
  try
    Request := CreateRequest('PROPFIND', APath);
    Request.SetHeaderValue('Content-Type', 'application/xml; charset=utf-8');
    Request.SetHeaderValue('Depth', IntToStr(ADepth));

    Response := FHttpClient.Execute(Request, RequestBody);

    if Response.StatusCode = HTTP_MULTI_STATUS then
      Result := ParseMultiStatus(Response.ContentAsString)
    else if Response.StatusCode = HTTP_NOT_FOUND then
      Logger.LogWarning('WebDAVClient', 'Path not found: ' + APath)
    else
      Logger.LogWarning('WebDAVClient', Format('PROPFIND failed: HTTP %d', [Response.StatusCode]));
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'WebDAVClient.ListDirectory:' + APath);
  end;
  RequestBody.Free;
end;

function TWebDAVClient.GetResourceInfo(const APath: string): TWebDAVResource;
var
  Resources: TWebDAVResourceArray;
begin
  FillChar(Result, SizeOf(Result), 0);
  Resources := ListDirectory(APath, 0);
  if Length(Resources) > 0 then
    Result := Resources[0];
end;

function TWebDAVClient.ParseMultiStatus(const AXml: string): TWebDAVResourceArray;
var
  XmlDoc: IXMLDocument;
  ResponseNodes: IXMLNodeList;
  I: Integer;
  List: TList<TWebDAVResource>;
  Resource: TWebDAVResource;
begin
  SetLength(Result, 0);
  List := TList<TWebDAVResource>.Create;
  try
    XmlDoc := TXMLDocument.Create(nil);
    try
      XmlDoc.LoadFromXML(AXml);
      XmlDoc.Active := True;

      // 查找所有 response 节点
      ResponseNodes := XmlDoc.DocumentElement.ChildNodes;
      for I := 0 to ResponseNodes.Count - 1 do
      begin
        if ResponseNodes[I].LocalName = 'response' then
        begin
          Resource := ParseResourceFromResponse(ResponseNodes[I], '');
          if Resource.Href <> '' then
            List.Add(Resource);
        end;
      end;

      Result := List.ToArray;
    except
      on E: Exception do
        ExceptionHandler.Handle(E, 'WebDAVClient.ParseMultiStatus');
    end;
  finally
    List.Free;
  end;
end;

function TWebDAVClient.ParseResourceFromResponse(const ANode: IXMLNode; const ABaseHref: string): TWebDAVResource;
var
  PropNode, PropStatNode, ChildNode: IXMLNode;
  I, J: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);

  // 查找 href
  for I := 0 to ANode.ChildNodes.Count - 1 do
  begin
    ChildNode := ANode.ChildNodes[I];
    if ChildNode.LocalName = 'href' then
    begin
      Result.Href := TNetEncoding.URL.Decode(ChildNode.Text);
      Result.DisplayName := ExtractFileName(ExcludeTrailingPathDelimiter(Result.Href));
    end
    else if ChildNode.LocalName = 'propstat' then
    begin
      PropStatNode := ChildNode;
      // 查找 prop 节点
      for J := 0 to PropStatNode.ChildNodes.Count - 1 do
      begin
        if PropStatNode.ChildNodes[J].LocalName = 'prop' then
        begin
          PropNode := PropStatNode.ChildNodes[J];
          // 解析属性
          for var K := 0 to PropNode.ChildNodes.Count - 1 do
          begin
            var PropChild := PropNode.ChildNodes[K];
            if PropChild.LocalName = 'displayname' then
              Result.DisplayName := PropChild.Text
            else if PropChild.LocalName = 'resourcetype' then
              Result.IsCollection := PropChild.ChildNodes.FindNode('collection') <> nil
            else if PropChild.LocalName = 'getcontentlength' then
              Result.ContentLength := StrToInt64Def(PropChild.Text, 0)
            else if PropChild.LocalName = 'getlastmodified' then
              Result.LastModified := DateTimeFromRFC1123(PropChild.Text)
            else if PropChild.LocalName = 'getetag' then
              Result.ETag := PropChild.Text
            else if PropChild.LocalName = 'getcontenttype' then
              Result.ContentType := PropChild.Text;
          end;
        end;
      end;
    end;
  end;
end;

function TWebDAVClient.DateTimeFromRFC1123(const ADateStr: string): TDateTime;
var
  Year, Month, Day, Hour, Min, Sec: Word;
  MonthNames: array[1..12] of string;
  MonthStr: string;
  I: Integer;
  DayStr, YearStr, HourStr, MinStr, SecStr: string;
begin
  Result := 0;
  if ADateStr = '' then Exit;
  if Length(ADateStr) < 25 then Exit;

  MonthNames[1] := 'Jan'; MonthNames[2] := 'Feb'; MonthNames[3] := 'Mar';
  MonthNames[4] := 'Apr'; MonthNames[5] := 'May'; MonthNames[6] := 'Jun';
  MonthNames[7] := 'Jul'; MonthNames[8] := 'Aug'; MonthNames[9] := 'Sep';
  MonthNames[10] := 'Oct'; MonthNames[11] := 'Nov'; MonthNames[12] := 'Dec';

  try
    // RFC 1123: "Sun, 06 Nov 1994 08:49:37 GMT"
    // Parse manually - use intermediate strings
    DayStr := System.Copy(ADateStr, 6, 2);
    MonthStr := System.Copy(ADateStr, 9, 3);
    YearStr := System.Copy(ADateStr, 13, 4);
    HourStr := System.Copy(ADateStr, 18, 2);
    MinStr := System.Copy(ADateStr, 21, 2);
    SecStr := System.Copy(ADateStr, 24, 2);
    
    Day := StrToIntDef(DayStr, 1);
    Month := 1;
    for I := 1 to 12 do
      if SameText(MonthStr, MonthNames[I]) then
      begin
        Month := I;
        Break;
      end;
    Year := StrToIntDef(YearStr, 2000);
    Hour := StrToIntDef(HourStr, 0);
    Min := StrToIntDef(MinStr, 0);
    Sec := StrToIntDef(SecStr, 0);
    Result := EncodeDate(Year, Month, Day) + EncodeTime(Hour, Min, Sec, 0);
  except
    Result := 0;
  end;
end;

function TWebDAVClient.DownloadFile(const ARemotePath, ALocalPath: string): TWebDAVResult;
var
  FileStream: TFileStream;
  Dir: string;
begin
  Result := TWebDAVResult.Fail('Download failed');

  // 创建目录
  Dir := ExtractFilePath(ALocalPath);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);

  try
    FileStream := TFileStream.Create(ALocalPath, fmCreate);
    try
      Result := DownloadToStream(ARemotePath, FileStream);
    finally
      FileStream.Free;
    end;

    if not Result.Success then
    begin
      // 清理失败的文件
      if FileExists(ALocalPath) then
        System.SysUtils.DeleteFile(ALocalPath);
    end;
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.DownloadFile:' + ARemotePath);
    end;
  end;
end;

function TWebDAVClient.DownloadToStream(const ARemotePath: string; AStream: TStream): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Download failed');
  try
    Request := CreateRequest('GET', ARemotePath);

    FHttpClient.OnReceiveData := HandleProgress;
    try
      Response := FHttpClient.Get(BuildURL(ARemotePath), AStream);
    finally
      FHttpClient.OnReceiveData := nil;
    end;

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode = HTTP_OK then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', Format('Downloaded %d bytes: %s', [AStream.Size, ARemotePath]));
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.DownloadToStream:' + ARemotePath);
    end;
  end;
end;

function TWebDAVClient.UploadFile(const ALocalPath, ARemotePath: string): TWebDAVResult;
var
  FileStream: TFileStream;
begin
  Result := TWebDAVResult.Fail('Upload failed');

  if not FileExists(ALocalPath) then
  begin
    Result.ErrorMessage := 'Local file not found: ' + ALocalPath;
    Exit;
  end;

  try
    FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyNone);
    try
      Result := UploadFromStream(FileStream, ARemotePath);
    finally
      FileStream.Free;
    end;
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.UploadFile:' + ALocalPath);
    end;
  end;
end;

function TWebDAVClient.UploadFromStream(AStream: TStream; const ARemotePath: string): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Upload failed');
  try
    Request := CreateRequest('PUT', ARemotePath);
    Request.SetHeaderValue('Content-Type', 'application/octet-stream');

    FHttpClient.OnSendData := HandleProgress;
    try
      Response := FHttpClient.Execute(Request, AStream);
    finally
      FHttpClient.OnSendData := nil;
    end;

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_OK, HTTP_CREATED, HTTP_NO_CONTENT] then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', Format('Uploaded %d bytes: %s', [AStream.Size, ARemotePath]));
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.UploadFromStream:' + ARemotePath);
    end;
  end;
end;

function TWebDAVClient.CreateDirectory(const APath: string): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Create directory failed');
  try
    Request := CreateRequest('MKCOL', APath);
    Response := FHttpClient.Execute(Request);

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_CREATED, HTTP_OK] then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', 'Created directory: ' + APath);
    end
    else if Response.StatusCode = HTTP_METHOD_NOT_ALLOWED then
    begin
      // 目录可能已存在
      Result.Success := True;
      Result.ErrorMessage := '';
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.CreateDirectory:' + APath);
    end;
  end;
end;

function TWebDAVClient.Delete(const APath: string): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Delete failed');
  try
    Request := CreateRequest('DELETE', APath);
    Response := FHttpClient.Execute(Request);

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_OK, HTTP_NO_CONTENT] then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', 'Deleted: ' + APath);
    end
    else if Response.StatusCode = HTTP_NOT_FOUND then
    begin
      // 资源不存在，视为删除成功
      Result.Success := True;
      Result.ErrorMessage := '';
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.Delete:' + APath);
    end;
  end;
end;

function TWebDAVClient.Move(const ASourcePath, ADestPath: string; AOverwrite: Boolean): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Move failed');
  try
    Request := CreateRequest('MOVE', ASourcePath);
    Request.SetHeaderValue('Destination', BuildURL(ADestPath));
    if AOverwrite then
      Request.SetHeaderValue('Overwrite', 'T')
    else
      Request.SetHeaderValue('Overwrite', 'F');

    Response := FHttpClient.Execute(Request);

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_OK, HTTP_CREATED, HTTP_NO_CONTENT] then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', Format('Moved: %s -> %s', [ASourcePath, ADestPath]));
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.Move:' + ASourcePath);
    end;
  end;
end;

function TWebDAVClient.Copy(const ASourcePath, ADestPath: string; AOverwrite: Boolean): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
begin
  Result := TWebDAVResult.Fail('Copy failed');
  try
    Request := CreateRequest('COPY', ASourcePath);
    Request.SetHeaderValue('Destination', BuildURL(ADestPath));
    if AOverwrite then
      Request.SetHeaderValue('Overwrite', 'T')
    else
      Request.SetHeaderValue('Overwrite', 'F');

    Response := FHttpClient.Execute(Request);

    Result.StatusCode := Response.StatusCode;
    Result.StatusText := Response.StatusText;

    if Response.StatusCode in [HTTP_OK, HTTP_CREATED, HTTP_NO_CONTENT] then
    begin
      Result.Success := True;
      Result.ErrorMessage := '';
      Logger.LogDebug('WebDAVClient', Format('Copied: %s -> %s', [ASourcePath, ADestPath]));
    end
    else
      Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.Copy:' + ASourcePath);
    end;
  end;
end;

function TWebDAVClient.Exists(const APath: string): Boolean;
var
  Resource: TWebDAVResource;
begin
  Resource := GetResourceInfo(APath);
  Result := Resource.Href <> '';
end;

procedure TWebDAVClient.Cancel;
begin
  FCancelled := True;
end;

procedure TWebDAVClient.Reset;
begin
  FCancelled := False;
end;

function TWebDAVClient.GetTransferState(const ALocalPath, ARemotePath: string; AIsUpload: Boolean): TWebDAVTransferState;
var
  StateDir, StateFile, JsonStr: string;
  JsonObj: TJSONObject;
  FileStream: TFileStream;
  Bytes: TBytes;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.LocalPath := ALocalPath;
  Result.RemotePath := ARemotePath;
  Result.IsUpload := AIsUpload;
  
  StateDir := GetTransferStateDir;
  StateFile := TPath.Combine(StateDir, GetTransferStateFileName(ALocalPath, ARemotePath, AIsUpload));
  
  if not FileExists(StateFile) then Exit;
  
  try
    FileStream := TFileStream.Create(StateFile, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Bytes, FileStream.Size);
      FileStream.ReadBuffer(Bytes[0], FileStream.Size);
      JsonStr := TEncoding.UTF8.GetString(Bytes);
    finally
      FileStream.Free;
    end;
    
    JsonObj := TJSONObject.ParseJSONValue(JsonStr) as TJSONObject;
    if Assigned(JsonObj) then
    begin
      try
        Result.BytesTransferred := JsonObj.GetValue<Int64>('bytesTransferred', 0);
        Result.TotalSize := JsonObj.GetValue<Int64>('totalSize', 0);
        Result.ETag := JsonObj.GetValue<string>('etag', '');
        Result.LastModified := JsonObj.GetValue<Double>('lastModified', 0);
        Result.Timestamp := JsonObj.GetValue<Double>('timestamp', 0);
      finally
        JsonObj.Free;
      end;
    end;
  except
    on E: Exception do
      Logger.LogWarning('WebDAVClient', 'Failed to load transfer state: ' + E.Message);
  end;
end;

procedure TWebDAVClient.SaveTransferState(const AState: TWebDAVTransferState);
var
  StateDir, StateFile: string;
  JsonObj: TJSONObject;
  JsonStr: string;
  FileStream: TFileStream;
  Bytes: TBytes;
begin
  StateDir := GetTransferStateDir;
  
  // 创建目录
  if not DirectoryExists(StateDir) then
    ForceDirectories(StateDir);
  
  StateFile := TPath.Combine(StateDir, GetTransferStateFileName(AState.LocalPath, AState.RemotePath, AState.IsUpload));
  
  JsonObj := TJSONObject.Create;
  try
    JsonObj.AddPair('localPath', AState.LocalPath);
    JsonObj.AddPair('remotePath', AState.RemotePath);
    JsonObj.AddPair('bytesTransferred', TJSONNumber.Create(AState.BytesTransferred));
    JsonObj.AddPair('totalSize', TJSONNumber.Create(AState.TotalSize));
    JsonObj.AddPair('etag', AState.ETag);
    JsonObj.AddPair('lastModified', TJSONNumber.Create(AState.LastModified));
    JsonObj.AddPair('timestamp', TJSONNumber.Create(Now));
    JsonObj.AddPair('isUpload', TJSONBool.Create(AState.IsUpload));
    
    JsonStr := JsonObj.ToJSON;
    Bytes := TEncoding.UTF8.GetBytes(JsonStr);
    
    FileStream := TFileStream.Create(StateFile, fmCreate);
    try
      FileStream.WriteBuffer(Bytes[0], Length(Bytes));
    finally
      FileStream.Free;
    end;
  finally
    JsonObj.Free;
  end;
end;

procedure TWebDAVClient.ClearTransferState(const ALocalPath, ARemotePath: string; AIsUpload: Boolean);
var
  StateDir, StateFile: string;
begin
  StateDir := GetTransferStateDir;
  StateFile := TPath.Combine(StateDir, GetTransferStateFileName(ALocalPath, ARemotePath, AIsUpload));
  
  if FileExists(StateFile) then
    System.SysUtils.DeleteFile(StateFile);
end;

procedure TWebDAVClient.CleanupExpiredStates;
var
  StateDir: string;
  SearchRec: TSearchRec;
  StateFile: string;
  FileAge: TDateTime;
  MaxAge: TDateTime;
begin
  StateDir := GetTransferStateDir;
  if not DirectoryExists(StateDir) then Exit;
  
  MaxAge := Now - (FConfig.MaxResumeAge / 86400.0); // 转换为天
  
  if FindFirst(TPath.Combine(StateDir, '*.json'), faAnyFile, SearchRec) = 0 then
  begin
    try
      repeat
        if (SearchRec.Name = '.') or (SearchRec.Name = '..') then Continue;
        
        StateFile := TPath.Combine(StateDir, SearchRec.Name);
        FileAge := SearchRec.TimeStamp;
        
        if FileAge < MaxAge then
        begin
          System.SysUtils.DeleteFile(StateFile);
          Logger.LogDebug('WebDAVClient', 'Cleaned up expired transfer state: ' + SearchRec.Name);
        end;
      until FindNext(SearchRec) <> 0;
    finally
      System.SysUtils.FindClose(SearchRec);
    end;
  end;
end;

function TWebDAVClient.DownloadFileResumable(const ARemotePath, ALocalPath: string): TWebDAVResult;
var
  Response: IHTTPResponse;
  FileStream: TFileStream;
  TempPath: string;
  Dir: string;
  State: TWebDAVTransferState;
  RemoteInfo: TWebDAVResource;
  ResumePos: Int64;
  FileMode: Word;
begin
  Result := TWebDAVResult.Fail('Download failed');
  
  // 创建目标目录
  Dir := ExtractFilePath(ALocalPath);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);
  
  // 临时文件路径
  TempPath := ALocalPath + '.webdav_partial';
  
  try
    // 获取远程文件信息
    RemoteInfo := GetResourceInfo(ARemotePath);
    if RemoteInfo.Href = '' then
    begin
      Result.ErrorMessage := 'Remote file not found: ' + ARemotePath;
      Result.StatusCode := HTTP_NOT_FOUND;
      Exit;
    end;
    
    ResumePos := 0;
    FileMode := fmCreate;
    
    // 检查是否可以续传
    if FConfig.EnableResume then
    begin
      State := GetTransferState(ALocalPath, ARemotePath, False);
      
      // 检查临时文件是否存在且 ETag 匹配
      if (State.BytesTransferred > 0) and FileExists(TempPath) then
      begin
        if (State.ETag <> '') and (State.ETag = RemoteInfo.ETag) then
        begin
          // 可以续传
          ResumePos := State.BytesTransferred;
          FileMode := fmOpenReadWrite;
          Logger.LogInfo('WebDAVClient', Format('Resuming download from %d bytes: %s', [ResumePos, ARemotePath]));
        end
        else
        begin
          // ETag 不匹配，文件已修改，从头开始
          Logger.LogInfo('WebDAVClient', 'Remote file changed, restarting download: ' + ARemotePath);
          ClearTransferState(ALocalPath, ARemotePath, False);
          if FileExists(TempPath) then
            System.SysUtils.DeleteFile(TempPath);
        end;
      end;
    end;
    
    // 打开文件流
    FileStream := TFileStream.Create(TempPath, FileMode);
    try
      if ResumePos > 0 then
        FileStream.Seek(0, soEnd); // 定位到文件末尾
      
      // 设置进度回调
      FHttpClient.OnReceiveData := HandleProgress;
      try
        // 使用带 Range 头的 GET 请求
        if ResumePos > 0 then
        begin
          // 创建带 Range 头的请求，使用自定义头的 Get
          FHttpClient.CustomHeaders['Range'] := Format('bytes=%d-', [ResumePos]);
          if RemoteInfo.ETag <> '' then
            FHttpClient.CustomHeaders['If-Match'] := RemoteInfo.ETag;
          try
            Response := FHttpClient.Get(BuildURL(ARemotePath), FileStream);
          finally
            FHttpClient.CustomHeaders['Range'] := '';
            FHttpClient.CustomHeaders['If-Match'] := '';
          end;
        end
        else
        begin
          // 从头开始下载
          Response := FHttpClient.Get(BuildURL(ARemotePath), FileStream);
        end;
      finally
        FHttpClient.OnReceiveData := nil;
      end;
      
      Result.StatusCode := Response.StatusCode;
      Result.StatusText := Response.StatusText;
      
      if Response.StatusCode in [HTTP_OK, HTTP_PARTIAL_CONTENT] then
      begin
        Result.Success := True;
        Result.ErrorMessage := '';
        
        // 下载成功，重命名临时文件
        var DownloadedSize := FileStream.Size;
        FileStream.Free;
        FileStream := nil;
        
        if FileExists(ALocalPath) then
          System.SysUtils.DeleteFile(ALocalPath);
        RenameFile(TempPath, ALocalPath);
        
        // 清理状态文件
        ClearTransferState(ALocalPath, ARemotePath, False);
        
        Logger.LogDebug('WebDAVClient', Format('Downloaded %d bytes (resumed from %d): %s', 
          [DownloadedSize, ResumePos, ARemotePath]));
      end
      else if Response.StatusCode = HTTP_RANGE_NOT_SATISFIABLE then
      begin
        // Range 不满足，可能文件已完成或已更改
        Logger.LogInfo('WebDAVClient', 'Range not satisfiable, restarting download: ' + ARemotePath);
        ClearTransferState(ALocalPath, ARemotePath, False);
        FileStream.Free;
        FileStream := nil;
        if FileExists(TempPath) then
          System.SysUtils.DeleteFile(TempPath);
        // 重新尝试完整下载
        Result := DownloadFile(ARemotePath, ALocalPath);
      end
      else
        Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
    finally
      if Assigned(FileStream) then
        FileStream.Free;
    end;
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.DownloadFileResumable:' + ARemotePath);
    end;
  end;
end;

function TWebDAVClient.UploadFileResumable(const ALocalPath, ARemotePath: string): TWebDAVResult;
var
  Response: IHTTPResponse;
  Request: IHTTPRequest;
  FileStream: TFileStream;
  ChunkStream: TMemoryStream;
  State: TWebDAVTransferState;
  RemoteInfo: TWebDAVResource;
  FileSize, ResumePos, ChunkSize, BytesToSend, BytesSent: Int64;
  Buffer: TBytes;
begin
  Result := TWebDAVResult.Fail('Upload failed');
  
  if not FileExists(ALocalPath) then
  begin
    Result.ErrorMessage := 'Local file not found: ' + ALocalPath;
    Exit;
  end;
  
  try
    FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyNone);
    try
      FileSize := FileStream.Size;
      ResumePos := 0;
      ChunkSize := FConfig.ChunkSize;
      if ChunkSize <= 0 then
        ChunkSize := 4 * 1024 * 1024; // 默认 4MB
      
      // 检查是否可以续传
      if FConfig.EnableResume then
      begin
        State := GetTransferState(ALocalPath, ARemotePath, True);
        
        if State.BytesTransferred > 0 then
        begin
          // 检查远程文件状态
          RemoteInfo := GetResourceInfo(ARemotePath);
          
          if (RemoteInfo.Href <> '') and (RemoteInfo.ContentLength = State.BytesTransferred) then
          begin
            // 可以续传
            ResumePos := State.BytesTransferred;
            Logger.LogInfo('WebDAVClient', Format('Resuming upload from %d bytes: %s', [ResumePos, ALocalPath]));
          end
          else if RemoteInfo.ContentLength >= FileSize then
          begin
            // 文件已完整上传
            Logger.LogInfo('WebDAVClient', 'File already fully uploaded: ' + ARemotePath);
            ClearTransferState(ALocalPath, ARemotePath, True);
            Result := TWebDAVResult.OK;
            Exit;
          end
          else
          begin
            // 状态不一致，从头开始
            Logger.LogInfo('WebDAVClient', 'Upload state mismatch, restarting: ' + ALocalPath);
            ClearTransferState(ALocalPath, ARemotePath, True);
          end;
        end;
      end;
      
      // 小文件或不支持续传时，直接上传
      if (FileSize <= ChunkSize) or not FConfig.EnableResume then
      begin
        Result := UploadFile(ALocalPath, ARemotePath);
        if Result.Success then
          ClearTransferState(ALocalPath, ARemotePath, True);
        Exit;
      end;
      
      // 分块上传
      FileStream.Seek(ResumePos, soBeginning);
      BytesSent := ResumePos;
      
      SetLength(Buffer, ChunkSize);
      ChunkStream := TMemoryStream.Create;
      try
        while BytesSent < FileSize do
        begin
          if FCancelled then
          begin
            Result.ErrorMessage := 'Cancelled';
            Exit;
          end;
          
          BytesToSend := Min(ChunkSize, FileSize - BytesSent);
          FileStream.ReadBuffer(Buffer[0], BytesToSend);
          
          ChunkStream.Clear;
          ChunkStream.WriteBuffer(Buffer[0], BytesToSend);
          ChunkStream.Position := 0;
          
          Request := CreateRequest('PUT', ARemotePath);
          Request.SetHeaderValue('Content-Type', 'application/octet-stream');
          Request.SetHeaderValue('Content-Range', Format('bytes %d-%d/%d', 
            [BytesSent, BytesSent + BytesToSend - 1, FileSize]));
          
          FHttpClient.OnSendData := HandleProgress;
          try
            Response := FHttpClient.Execute(Request, ChunkStream);
          finally
            FHttpClient.OnSendData := nil;
          end;
          
          if not (Response.StatusCode in [HTTP_OK, HTTP_CREATED, HTTP_NO_CONTENT, HTTP_PARTIAL_CONTENT]) then
          begin
            Result.StatusCode := Response.StatusCode;
            Result.StatusText := Response.StatusText;
            Result.ErrorMessage := Format('HTTP %d: %s', [Response.StatusCode, Response.StatusText]);
            Exit;
          end;
          
          BytesSent := BytesSent + BytesToSend;
          
          // 保存状态
          State.LocalPath := ALocalPath;
          State.RemotePath := ARemotePath;
          State.BytesTransferred := BytesSent;
          State.TotalSize := FileSize;
          State.IsUpload := True;
          SaveTransferState(State);
          
          // 进度回调
          if Assigned(FOnProgress) then
          begin
            var Cancel := False;
            FOnProgress(BytesSent, FileSize, Cancel);
            if Cancel then
            begin
              FCancelled := True;
              Result.ErrorMessage := 'Cancelled';
              Exit;
            end;
          end;
          
          Logger.LogDebug('WebDAVClient', Format('Uploaded chunk: %d/%d bytes', [BytesSent, FileSize]));
        end;
      finally
        ChunkStream.Free;
      end;
      
      // 上传成功
      Result.Success := True;
      Result.StatusCode := HTTP_OK;
      Result.ErrorMessage := '';
      ClearTransferState(ALocalPath, ARemotePath, True);
      
      Logger.LogDebug('WebDAVClient', Format('Upload completed: %d bytes, %s', [FileSize, ARemotePath]));
    finally
      FileStream.Free;
    end;
  except
    on E: Exception do
    begin
      Result.ErrorMessage := E.Message;
      ExceptionHandler.Handle(E, 'WebDAVClient.UploadFileResumable:' + ALocalPath);
    end;
  end;
end;

{ Helper functions }

function IsWebDAVPath(const APath: string): Boolean;
begin
  Result := APath.ToLower.StartsWith('http://') or
            APath.ToLower.StartsWith('https://') or
            APath.ToLower.StartsWith('webdav://') or
            APath.ToLower.StartsWith('webdavs://');
end;

function ExtractWebDAVBaseURL(const AURL: string): string;
var
  URI: TURI;
begin
  Result := '';
  try
    URI := TURI.Create(AURL);
    Result := URI.Scheme + '://' + URI.Host;
    if URI.Port > 0 then
      Result := Result + ':' + IntToStr(URI.Port);
  except
  end;
end;

function ExtractWebDAVResourcePath(const AURL: string): string;
var
  URI: TURI;
begin
  Result := '/';
  try
    URI := TURI.Create(AURL);
    Result := URI.Path;
    if Result = '' then
      Result := '/';
  except
  end;
end;

end.
