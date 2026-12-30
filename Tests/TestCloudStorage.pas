unit TestCloudStorage;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.Generics.Collections,
  uCloudStorageInterface, uS3Client, uS3SyncProvider, uCloudStorageFactory,
  uWebDAVStorage,
  DeepBase.Manager, DeepBase.Config;

type
  [TestFixture]
  TTestCloudStorageInterface = class
  public
    [Test]
    procedure Test_CloudStorageTypeName;
    
    [Test]
    procedure Test_ParseCloudStorageType_S3;
    
    [Test]
    procedure Test_ParseCloudStorageType_WebDAV;
    
    [Test]
    procedure Test_ParseCloudStorageType_Invalid;
    
    [Test]
    procedure Test_NormalizeCloudPath;
    
    [Test]
    procedure Test_CloudPathParent;
    
    [Test]
    procedure Test_CloudPathFileName;
    
    [Test]
    procedure Test_CloudPathCombine;
    
    [Test]
    procedure Test_TCloudResult_OK;
    
    [Test]
    procedure Test_TCloudResult_Fail;
    
    [Test]
    procedure Test_TCloudUploadResult_OK;
    
    [Test]
    procedure Test_TCloudListOptions_Default;
    
    [Test]
    procedure Test_TCloudObject_IsDirectory;
    
    [Test]
    procedure Test_TCloudObject_GetFileName;
  end;

  [TestFixture]
  TTestS3Config = class
  public
    [Test]
    procedure Test_S3Config_Create;
    
    [Test]
    procedure Test_S3Config_CreateForProvider_AWS;
    
    [Test]
    procedure Test_S3Config_CreateForProvider_AliyunOSS;
    
    [Test]
    procedure Test_S3Config_CreateForProvider_TencentCOS;
    
    [Test]
    procedure Test_S3Config_CreateForProvider_MinIO;
    
    [Test]
    procedure Test_S3Config_CreateForProvider_HuaweiOBS;
    
    [Test]
    procedure Test_S3ProviderName;
    
    [Test]
    procedure Test_S3ProviderEndpoint_AWS;
    
    [Test]
    procedure Test_S3ProviderEndpoint_AliyunOSS;
    [Test]
    procedure Test_S3_AirGapEndpointPolicy;
    [Test]
    procedure Test_S3_XmlEscaping_PreventsDeleteAndMultipartXmlInjection;
  end;

  [TestFixture]
  TTestS3SyncConfig = class
  public
    [Test]
    procedure Test_S3SyncConfig_Default;
    
    [Test]
    procedure Test_S3SyncConfig_ExcludePatterns;
  end;

  [TestFixture]
  TTestCloudStorageFactory = class
  public
    [Test]
    procedure Test_Factory_IsSupported_S3;
    
    [Test]
    procedure Test_Factory_IsSupported_WebDAV;

    
    [Test]
    procedure Test_Factory_GetSupportedTypes;
    
    [Test]
    procedure Test_Factory_CreateFromJSON_S3;

    
    [Test]
    procedure Test_Factory_CreateFromJSON_Invalid;

    [Test]
    procedure Test_Factory_CreateFromJSON_WebDAV;

    [Test]
    procedure Test_WebDAV_ExtractBasePath;
  end;

  [TestFixture]
  TTestCloudStorageExceptions = class
  public
    [Test]
    procedure Test_ECloudStorageException_Create;
    
    [Test]
    procedure Test_ECloudAuthException;
    
    [Test]
    procedure Test_ECloudObjectNotFound;
  end;

implementation

{ TTestCloudStorageInterface }

procedure TTestCloudStorageInterface.Test_CloudStorageTypeName;
begin
  Assert.AreEqual('S3', CloudStorageTypeName(cstS3));
  Assert.AreEqual('WebDAV', CloudStorageTypeName(cstWebDAV));
  Assert.AreEqual('BaiduPan', CloudStorageTypeName(cstBaiduPan));
  Assert.AreEqual('AliyunDrive', CloudStorageTypeName(cstAliyunDrive));
  Assert.AreEqual('OneDrive', CloudStorageTypeName(cstOneDrive));
  Assert.AreEqual('GoogleDrive', CloudStorageTypeName(cstGoogleDrive));
end;

procedure TTestCloudStorageInterface.Test_ParseCloudStorageType_S3;
begin
  Assert.AreEqual(cstS3, ParseCloudStorageType('s3'));
  Assert.AreEqual(cstS3, ParseCloudStorageType('S3'));
  Assert.AreEqual(cstS3, ParseCloudStorageType('aws'));
  Assert.AreEqual(cstS3, ParseCloudStorageType('oss'));
  Assert.AreEqual(cstS3, ParseCloudStorageType('cos'));
  Assert.AreEqual(cstS3, ParseCloudStorageType('minio'));
end;

procedure TTestCloudStorageInterface.Test_ParseCloudStorageType_WebDAV;
begin
  Assert.AreEqual(cstWebDAV, ParseCloudStorageType('webdav'));
  Assert.AreEqual(cstWebDAV, ParseCloudStorageType('WebDAV'));
end;

procedure TTestCloudStorageInterface.Test_ParseCloudStorageType_Invalid;
begin
  Assert.WillRaise(
    procedure
    begin
      ParseCloudStorageType('invalid_type');
    end,
    ECloudStorageException
  );
end;

procedure TTestCloudStorageInterface.Test_NormalizeCloudPath;
begin
  Assert.AreEqual('folder/file.txt', NormalizeCloudPath('folder/file.txt'));
  Assert.AreEqual('folder/file.txt', NormalizeCloudPath('/folder/file.txt'));
  Assert.AreEqual('folder/file.txt', NormalizeCloudPath('folder\file.txt'));
  Assert.AreEqual('folder/file.txt', NormalizeCloudPath('folder//file.txt'));
  Assert.AreEqual('', NormalizeCloudPath(''));
end;

procedure TTestCloudStorageInterface.Test_CloudPathParent;
begin
  Assert.AreEqual('folder/', CloudPathParent('folder/file.txt'));
  Assert.AreEqual('a/b/', CloudPathParent('a/b/c.txt'));
  Assert.AreEqual('', CloudPathParent('file.txt'));
  Assert.AreEqual('folder/', CloudPathParent('folder/subfolder/'));
end;

procedure TTestCloudStorageInterface.Test_CloudPathFileName;
begin
  Assert.AreEqual('file.txt', CloudPathFileName('folder/file.txt'));
  Assert.AreEqual('file.txt', CloudPathFileName('file.txt'));
  Assert.AreEqual('subfolder', CloudPathFileName('folder/subfolder/'));
end;

procedure TTestCloudStorageInterface.Test_CloudPathCombine;
begin
  Assert.AreEqual('folder/file.txt', CloudPathCombine('folder', 'file.txt'));
  Assert.AreEqual('folder/file.txt', CloudPathCombine('folder/', 'file.txt'));
  Assert.AreEqual('a/b/c.txt', CloudPathCombine('a/b', 'c.txt'));
  Assert.AreEqual('file.txt', CloudPathCombine('', 'file.txt'));
  Assert.AreEqual('folder', CloudPathCombine('folder', ''));
end;

procedure TTestCloudStorageInterface.Test_TCloudResult_OK;
var
  R: TCloudResult;
begin
  R := TCloudResult.OK;
  Assert.IsTrue(R.Success);
  Assert.AreEqual('', R.ErrorCode);
  Assert.AreEqual('', R.ErrorMessage);
end;

procedure TTestCloudStorageInterface.Test_TCloudResult_Fail;
var
  R: TCloudResult;
begin
  R := TCloudResult.Fail('NOT_FOUND', 'Object not found');
  Assert.IsFalse(R.Success);
  Assert.AreEqual('NOT_FOUND', R.ErrorCode);
  Assert.AreEqual('Object not found', R.ErrorMessage);
end;

procedure TTestCloudStorageInterface.Test_TCloudUploadResult_OK;
var
  R: TCloudUploadResult;
begin
  R := TCloudUploadResult.OK('abc123');
  Assert.IsTrue(R.Success);
  Assert.AreEqual('abc123', R.ETag);
  Assert.AreEqual('', R.ErrorCode);
end;

procedure TTestCloudStorageInterface.Test_TCloudListOptions_Default;
var
  Opts: TCloudListOptions;
begin
  Opts := TCloudListOptions.Default;
  Assert.AreEqual('', Opts.Prefix);
  Assert.AreEqual('/', Opts.Delimiter);
  Assert.AreEqual(1000, Opts.MaxKeys);
  Assert.AreEqual('', Opts.ContinuationToken);
end;

procedure TTestCloudStorageInterface.Test_TCloudObject_IsDirectory;
var
  Obj: TCloudObject;
begin
  Obj.Clear;
  Obj.Key := 'folder/';
  Assert.IsTrue(Obj.IsDirectory);
  
  Obj.Key := 'file.txt';
  Obj.ObjectType := cotFile;
  Assert.IsFalse(Obj.IsDirectory);
  
  Obj.ObjectType := cotDirectory;
  Assert.IsTrue(Obj.IsDirectory);
end;

procedure TTestCloudStorageInterface.Test_TCloudObject_GetFileName;
var
  Obj: TCloudObject;
begin
  Obj.Clear;
  Obj.Key := 'folder/subfolder/file.txt';
  Assert.AreEqual('file.txt', Obj.GetFileName);
  
  Obj.Key := 'folder/subfolder/';
  Assert.AreEqual('subfolder', Obj.GetFileName);
end;

{ TTestS3Config }

procedure TTestS3Config.Test_S3Config_Create;
var
  Config: TS3Config;
begin
  Config := TS3Config.Create;
  try
    Assert.AreEqual(s3pAWS, Config.Provider);
    Assert.AreEqual('us-east-1', Config.Region);
    Assert.IsTrue(Config.UseSSL);
    Assert.IsFalse(Config.UsePathStyle);
    Assert.AreEqual(4, Config.SignatureVersion);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3Config_CreateForProvider_AWS;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pAWS, 'eu-west-1');
  try
    Assert.AreEqual(s3pAWS, Config.Provider);
    Assert.AreEqual('eu-west-1', Config.Region);
    Assert.AreEqual('s3.eu-west-1.amazonaws.com', Config.Endpoint);
    Assert.IsFalse(Config.UsePathStyle);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3Config_CreateForProvider_AliyunOSS;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pAliyunOSS, 'cn-shanghai');
  try
    Assert.AreEqual(s3pAliyunOSS, Config.Provider);
    Assert.AreEqual('cn-shanghai', Config.Region);
    Assert.AreEqual('oss-cn-shanghai.aliyuncs.com', Config.Endpoint);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3Config_CreateForProvider_TencentCOS;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pTencentCOS, 'ap-beijing');
  try
    Assert.AreEqual(s3pTencentCOS, Config.Provider);
    Assert.AreEqual('ap-beijing', Config.Region);
    Assert.AreEqual('cos.ap-beijing.myqcloud.com', Config.Endpoint);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3Config_CreateForProvider_MinIO;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pMinIO);
  try
    Assert.AreEqual(s3pMinIO, Config.Provider);
    Assert.AreEqual('localhost:9000', Config.Endpoint);
    Assert.IsTrue(Config.UsePathStyle);
    // WO-002 R2: HTTPS is mandatory by default; HTTP requires an explicit opt-in.
    Assert.IsTrue(Config.UseSSL);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3Config_CreateForProvider_HuaweiOBS;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pHuaweiOBS, 'cn-north-4');
  try
    Assert.AreEqual(s3pHuaweiOBS, Config.Provider);
    Assert.AreEqual('cn-north-4', Config.Region);
    Assert.AreEqual('obs.cn-north-4.myhuaweicloud.com', Config.Endpoint);
  finally
    Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3ProviderName;
begin
  Assert.AreEqual('Amazon S3', S3ProviderName(s3pAWS));
  Assert.AreEqual('Aliyun OSS', S3ProviderName(s3pAliyunOSS));
  Assert.AreEqual('Tencent COS', S3ProviderName(s3pTencentCOS));
  Assert.AreEqual('MinIO', S3ProviderName(s3pMinIO));
  Assert.AreEqual('Huawei OBS', S3ProviderName(s3pHuaweiOBS));
  Assert.AreEqual('Custom S3', S3ProviderName(s3pCustom));
end;

procedure TTestS3Config.Test_S3ProviderEndpoint_AWS;
begin
  Assert.AreEqual('s3.us-east-1.amazonaws.com', S3ProviderEndpoint(s3pAWS, 'us-east-1'));
  Assert.AreEqual('s3.eu-west-1.amazonaws.com', S3ProviderEndpoint(s3pAWS, 'eu-west-1'));
end;

procedure TTestS3Config.Test_S3ProviderEndpoint_AliyunOSS;
begin
  Assert.AreEqual('oss-cn-hangzhou.aliyuncs.com', S3ProviderEndpoint(s3pAliyunOSS, 'cn-hangzhou'));
  Assert.AreEqual('oss-cn-shanghai.aliyuncs.com', S3ProviderEndpoint(s3pAliyunOSS, 'cn-shanghai'));
end;

procedure TTestS3Config.Test_S3_AirGapEndpointPolicy;
var
  UB: TDeepBaseManager;
  OriginalAirGap: Boolean;
  Config: TS3Config;
  Client: TS3Client;
  Result: TCloudResult;
  Endpoints: TArray<string>;
  Endpoint, Bucket: string;
  Raised: Boolean;
begin
  UB := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(UB);
  if not UB.IsInitialized then
    Assert.IsTrue(UB.Initialize, 'DeepBase must initialize: ' + UB.LastError);
  OriginalAirGap := GetConfigBool('Network.AirGappedMode', False);
  Config := TS3Config.Create;
  try
    Config.TimeoutSec := 1;
    Client := TS3Client.Create(Config, False);
    try
      SetConfigBool('Network.AirGappedMode', True);
      Config.Endpoint := '';
      Result := Client.TestConnection;
      Assert.IsFalse(Result.Success);
      Assert.AreEqual('AIRGAP_ENDPOINT_REQUIRED', Result.ErrorCode);

      Endpoints := [
        '8.8.8.8:9000',
        'storage.example.com:9000',
        'user:pass@127.0.0.1:9000',
        '127.0.0.1:9000/path',
        '127.0.0.1:9000?query=1',
        '127.0.0.1:9000#fragment',
        '[2001:4860:4860::8888]:9000'];
      for Endpoint in Endpoints do
      begin
        Config.Endpoint := Endpoint;
        Result := Client.TestConnection;
        Assert.IsFalse(Result.Success, Endpoint + ' must be rejected');
        Assert.AreEqual('AIRGAP_ENDPOINT_FORBIDDEN', Result.ErrorCode,
          Endpoint + ' must fail before any network request');
      end;

      Config.Endpoint := '127.0.0.1:1';
      Config.UsePathStyle := False;
      // ListBuckets 不携带 bucket，端口 1 无监听：只有真的把请求发到 loopback
      // 才会得到 NETWORK_ERROR。AIRGAP_* 说明策略层把合法 endpoint 也拦了。
      Result := Client.TestConnection;
      Assert.IsFalse(Result.Success);
      Assert.IsFalse(Pos('AIRGAP_', Result.ErrorCode) = 1,
        'a loopback literal must pass policy validation, got ' + Result.ErrorCode);

      // 空桶名不算非法桶：它是 ListBuckets/TestConnection 的合法形态（目标只有 endpoint），
      // 已在上面的 TestConnection 断言里覆盖。
      for Bucket in [
        'example.com/', 'a/b', 'a\b', 'a?b', 'a#b', 'a@b', 'a:b',
        'a b', '../escape', '.hidden', 'hidden.', 'a..b'] do
      begin
        Raised := False;
        try
          Client.ListObjects(Bucket, '', TCloudListOptions.Default);
        except
          on E: ECloudStorageException do
          begin
            Raised := True;
            Assert.AreEqual('AIRGAP_BUCKET_FORBIDDEN', E.ErrorCode,
              Bucket + ' must fail before any network request');
          end;
        end;
        Assert.IsTrue(Raised, Bucket + ' must be rejected in Air-Gapped mode');
      end;

      Raised := False;
      try
        Client.ListObjects('valid-bucket', '', TCloudListOptions.Default);
      except
        on E: ECloudStorageException do
        begin
          Raised := True;
          Assert.AreEqual('NETWORK_ERROR', E.ErrorCode,
            'A valid bucket must use the private path-style endpoint');
        end;
      end;
      Assert.IsTrue(Raised,
        'A valid Air-Gapped bucket must reach only the loopback socket');
    finally
      SetConfigBool('Network.AirGappedMode', OriginalAirGap);
    end;
  finally
    if Config <> nil then
      Config.Free;
  end;
end;

procedure TTestS3Config.Test_S3_XmlEscaping_PreventsDeleteAndMultipartXmlInjection;

  function CountOccurrences(const AText, ASub: string): Integer;
  var
    LRem: string;
    LPos: Integer;
  begin
    Result := 0;
    LRem := AText;
    LPos := Pos(ASub, LRem);
    while LPos > 0 do
    begin
      Inc(Result);
      Delete(LRem, 1, LPos + Length(ASub) - 1);
      LPos := Pos(ASub, LRem);
    end;
  end;

var
  LXml: string;
  LRaised: Boolean;
begin
  LXml := BuildS3DeleteObjectsXml([
    'innocent.txt</Key></Object><Object><Key>admin/secret.db',
    'a&b<c>"''d'
  ]);
  Assert.AreEqual(2, CountOccurrences(LXml, '<Object><Key>'));
  Assert.AreEqual(2, CountOccurrences(LXml, '</Key></Object>'));
  Assert.AreEqual(0, Pos('</Key></Object><Object><Key>admin/secret.db', LXml));
  Assert.IsTrue(Pos('innocent.txt&lt;/Key&gt;&lt;/Object&gt;&lt;Object&gt;&lt;Key&gt;admin/secret.db', LXml) > 0);
  Assert.IsTrue(Pos('a&amp;b&lt;c&gt;&quot;&apos;d', LXml) > 0);

  LXml := BuildS3CompleteMultipartXml([
    TPair<Integer, string>.Create(1, '"etag1"</ETag></Part><Part><PartNumber>2</PartNumber><ETag>"evil"')
  ]);
  Assert.AreEqual(1, CountOccurrences(LXml, '<Part>'));
  Assert.AreEqual(1, CountOccurrences(LXml, '</Part>'));
  Assert.AreEqual(0, Pos('</ETag></Part><Part><PartNumber>2', LXml));

  LXml := BuildS3CompleteMultipartXml([
    TPair<Integer, string>.Create(1, '"deadbeef"')
  ]);
  Assert.IsTrue(Pos('<ETag>"deadbeef"</ETag>', LXml) > 0);

  LRaised := False;
  try
    BuildS3DeleteObjectsXml(['bad' + #0 + 'key']);
  except
    on E: EArgumentException do
      LRaised := True;
  end;
  Assert.IsTrue(LRaised, 'Control character (#0) must raise EArgumentException');
end;

{ TTestS3SyncConfig }

procedure TTestS3SyncConfig.Test_S3SyncConfig_Default;
var
  Config: TS3SyncConfig;
begin
  Config := TS3SyncConfig.Default;
  Assert.AreEqual(ssdLocalToRemote, Config.Direction);
  Assert.AreEqual(scsNewerWins, Config.ConflictStrategy);
  Assert.IsFalse(Config.DeleteExtraFiles);
  Assert.IsFalse(Config.IncludeHidden);
  Assert.IsTrue(Config.UseMultipartUpload);
  Assert.AreEqual(Int64(100 * 1024 * 1024), Config.MultipartThreshold);
  Assert.AreEqual(Int64(10 * 1024 * 1024), Config.PartSize);
  Assert.AreEqual(4, Config.MaxConcurrentTransfers);
  Assert.IsFalse(Config.DryRun);
end;

procedure TTestS3SyncConfig.Test_S3SyncConfig_ExcludePatterns;
var
  Config: TS3SyncConfig;
begin
  Config := TS3SyncConfig.Default;
  Assert.AreEqual(5, Integer(Length(Config.ExcludePatterns)));
  Assert.AreEqual('*.tmp', Config.ExcludePatterns[0]);
  Assert.AreEqual('*.bak', Config.ExcludePatterns[1]);
end;

{ TTestCloudStorageFactory }

procedure TTestCloudStorageFactory.Test_Factory_IsSupported_S3;
begin
  Assert.IsTrue(TCloudStorageFactory.IsSupported(cstS3));
end;

procedure TTestCloudStorageFactory.Test_Factory_IsSupported_WebDAV;
begin
  Assert.IsTrue(TCloudStorageFactory.IsSupported(cstWebDAV));
end;


procedure TTestCloudStorageFactory.Test_Factory_GetSupportedTypes;
var
  Types: TArray<TCloudStorageType>;
begin
  Types := TCloudStorageFactory.GetSupportedTypes;
  Assert.IsTrue(Length(Types) >= 1);
end;

procedure TTestCloudStorageFactory.Test_Factory_CreateFromJSON_S3;
var
  JsonConfig: string;
  Storage: ICloudStorage;
  UB: TDeepBaseManager;
begin
  // R2 fail-closed: the S3 secret must be encrypted through DeepBase.Security,
  // so the fixture has to provide an initialized manager itself.
  UB := DeepBase.Manager.DeepBase;
  Assert.IsNotNull(UB, 'DeepBase manager should be available');
  if not UB.IsInitialized then
    Assert.IsTrue(UB.Initialize,
      'DeepBase must initialize for S3 secret storage: ' + UB.LastError);
  JsonConfig := '{"type":"s3","accessKey":"test","secretKey":"test","region":"us-east-1"}';
  Storage := TCloudStorageFactory.CreateFromJSON(JsonConfig);
  Assert.IsNotNull(Storage);
  Assert.AreEqual(cstS3, Storage.GetStorageType);
end;


procedure TTestCloudStorageFactory.Test_Factory_CreateFromJSON_Invalid;
begin
  Assert.WillRaise(
    procedure
    begin
      TCloudStorageFactory.CreateFromJSON('invalid json');
    end
  );
end;

procedure TTestCloudStorageFactory.Test_Factory_CreateFromJSON_WebDAV;
var
  Storage: ICloudStorage;
begin
  Storage := TCloudStorageFactory.CreateFromJSON(
    '{"type":"webdav","baseUrl":"http://192.168.1.10:5005/dav","username":"u","password":"p"}');
  Assert.IsNotNull(Storage);
  Assert.AreEqual(cstWebDAV, Storage.GetStorageType);
  Assert.AreEqual(0, Integer(Length(Storage.ListBuckets)));
end;

procedure TTestCloudStorageFactory.Test_WebDAV_ExtractBasePath;
begin
  Assert.AreEqual('/dav', ExtractWebDAVBasePath('http://192.168.1.10:5005/dav'));
  Assert.AreEqual('/dav', ExtractWebDAVBasePath('http://192.168.1.10:5005/dav/'));
  Assert.AreEqual('', ExtractWebDAVBasePath('http://192.168.1.10:5005/'));
  Assert.AreEqual('', ExtractWebDAVBasePath('http://192.168.1.10:5005'));
end;
{ TTestCloudStorageExceptions }

procedure TTestCloudStorageExceptions.Test_ECloudStorageException_Create;
var
  E: ECloudStorageException;
begin
  E := ECloudStorageException.Create('TEST_CODE', 'Test message', 'req-123');
  try
    Assert.AreEqual('TEST_CODE', E.ErrorCode);
    Assert.AreEqual('Test message', E.Message);
    Assert.AreEqual('req-123', E.RequestId);
  finally
    E.Free;
  end;
end;

procedure TTestCloudStorageExceptions.Test_ECloudAuthException;
var
  E: ECloudAuthException;
begin
  E := ECloudAuthException.Create('AUTH_FAILED', 'Invalid credentials');
  try
    Assert.AreEqual('AUTH_FAILED', E.ErrorCode);
    Assert.IsTrue(E is ECloudStorageException);
  finally
    E.Free;
  end;
end;

procedure TTestCloudStorageExceptions.Test_ECloudObjectNotFound;
var
  E: ECloudObjectNotFound;
begin
  E := ECloudObjectNotFound.Create('NOT_FOUND', 'Object does not exist');
  try
    Assert.AreEqual('NOT_FOUND', E.ErrorCode);
    Assert.IsTrue(E is ECloudStorageException);
  finally
    E.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCloudStorageInterface);
  TDUnitX.RegisterTestFixture(TTestS3Config);
  TDUnitX.RegisterTestFixture(TTestS3SyncConfig);
  TDUnitX.RegisterTestFixture(TTestCloudStorageFactory);
  TDUnitX.RegisterTestFixture(TTestCloudStorageExceptions);

end.
