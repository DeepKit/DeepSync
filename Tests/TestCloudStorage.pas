unit TestCloudStorage;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  System.Generics.Collections,
  uCloudStorageInterface, uS3Client, uS3SyncProvider, uCloudStorageFactory;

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
    procedure Test_Factory_IsSupported_GoogleDrive;
    
    [Test]
    procedure Test_Factory_GetSupportedTypes;
    
    [Test]
    procedure Test_Factory_CreateFromJSON_S3;

    [Test]
    procedure Test_Factory_CreateFromJSON_GoogleDrive;
    
    [Test]
    procedure Test_Factory_CreateFromJSON_Invalid;
  end;

  [TestFixture]
  TTestS3ConfigBuilder = class
  public
    [Test]
    procedure Test_Builder_Chain;
    
    [Test]
    procedure Test_Builder_Build;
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
    Assert.IsFalse(Config.UseSSL);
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
  // WebDAV 尚未实现
  Assert.IsFalse(TCloudStorageFactory.IsSupported(cstWebDAV));
end;

procedure TTestCloudStorageFactory.Test_Factory_IsSupported_GoogleDrive;
begin
  Assert.IsTrue(TCloudStorageFactory.IsSupported(cstGoogleDrive));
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
begin
  JsonConfig := '{"type":"s3","accessKey":"test","secretKey":"test","region":"us-east-1"}';
  Storage := TCloudStorageFactory.CreateFromJSON(JsonConfig);
  Assert.IsNotNull(Storage);
  Assert.AreEqual(cstS3, Storage.GetStorageType);
end;

procedure TTestCloudStorageFactory.Test_Factory_CreateFromJSON_GoogleDrive;
var
  JsonConfig: string;
  Storage: ICloudStorage;
begin
  JsonConfig := '{"type":"googledrive","clientId":"test-client","clientSecret":"test-secret","redirectUri":"http://localhost","accessToken":"token","refreshToken":"refresh","rootFolderId":"root"}';
  Storage := TCloudStorageFactory.CreateFromJSON(JsonConfig);
  Assert.IsNotNull(Storage);
  Assert.AreEqual(cstGoogleDrive, Storage.GetStorageType);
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

{ TTestS3ConfigBuilder }

procedure TTestS3ConfigBuilder.Test_Builder_Chain;
var
  Builder: TS3ConfigBuilder;
  Config: TS3Config;
begin
  Builder := TS3ConfigBuilder.Create;
  try
    Config := Builder
      .Provider(s3pAliyunOSS)
      .AccessKey('AKID123')
      .SecretKey('SECRET456')
      .Region('cn-hangzhou')
      .Endpoint('oss-cn-hangzhou.aliyuncs.com')
      .UseSSL(True)
      .UsePathStyle(False)
      .Timeout(60)
      .DisplayName('My OSS')
      .Build;
    try
      Assert.AreEqual(s3pAliyunOSS, Config.Provider);
      Assert.AreEqual('AKID123', Config.AccessKeyId);
      Assert.AreEqual('SECRET456', Config.SecretAccessKey);
      Assert.AreEqual('cn-hangzhou', Config.Region);
      Assert.AreEqual('oss-cn-hangzhou.aliyuncs.com', Config.Endpoint);
      Assert.IsTrue(Config.UseSSL);
      Assert.IsFalse(Config.UsePathStyle);
      Assert.AreEqual(60, Config.TimeoutSec);
      Assert.AreEqual('My OSS', Config.DisplayName);
    finally
      Config.Free;
    end;
  finally
    Builder.Free;
  end;
end;

procedure TTestS3ConfigBuilder.Test_Builder_Build;
var
  Builder: TS3ConfigBuilder;
  Config1, Config2: TS3Config;
begin
  Builder := TS3ConfigBuilder.Create;
  try
    Config1 := Builder.AccessKey('Key1').Build;
    Config2 := Builder.AccessKey('Key2').Build;
    try
      Assert.AreEqual('Key1', Config1.AccessKeyId);
      Assert.AreEqual('Key2', Config2.AccessKeyId);
      Assert.AreNotEqual(Config1, Config2);
    finally
      Config1.Free;
      Config2.Free;
    end;
  finally
    Builder.Free;
  end;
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
  TDUnitX.RegisterTestFixture(TTestS3ConfigBuilder);
  TDUnitX.RegisterTestFixture(TTestCloudStorageExceptions);

end.
