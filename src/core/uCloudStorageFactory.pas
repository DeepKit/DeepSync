unit uCloudStorageFactory;

{$REGION 'Documentation'}
/// <summary>
/// 云存储工厂
/// 根据配置创建对应的云存储客户端
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  uCloudStorageInterface, uS3Client, uAliyunDriveClient, uOneDriveClient,
  uBaiduPanClient, uGoogleDriveClient;

type
  /// <summary>云存储工厂</summary>
  TCloudStorageFactory = class
  private
    class var FRegisteredProviders: TDictionary<TCloudStorageType, TClass>;
  public
    class constructor Create;
    class destructor Destroy;
    
    /// <summary>创建 S3 客户端</summary>
    class function CreateS3(const AConfig: TS3Config): ICloudStorage; overload;
    
    /// <summary>创建 S3 客户端 (快捷方式)</summary>
    class function CreateS3(AProvider: TS3Provider; const AAccessKey, ASecretKey: string;
      const ARegion: string = ''; const AEndpoint: string = ''): ICloudStorage; overload;
    
    /// <summary>创建阿里云 OSS 客户端</summary>
    class function CreateAliyunOSS(const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;
    
    /// <summary>创建腾讯云 COS 客户端</summary>
    class function CreateTencentCOS(const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;
    
    /// <summary>创建 MinIO 客户端</summary>
    class function CreateMinIO(const AAccessKey, ASecretKey, AEndpoint: string; 
      AUseSSL: Boolean = False): ICloudStorage;
    
    /// <summary>创建华为云 OBS 客户端</summary>
    class function CreateHuaweiOBS(const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;

    /// <summary>创建 阿里云盘 客户端</summary>
    class function CreateAliyunDrive(const AConfig: TAliyunDriveConfig): ICloudStorage; overload;
    /// <summary>创建 阿里云盘 客户端（快捷方式）</summary>
    class function CreateAliyunDrive(const ADomainId, ADriveId, AAccessToken, ARefreshToken: string): ICloudStorage; overload;
    
    /// <summary>从 JSON 配置创建客户端</summary>
    class function CreateFromJSON(const AJsonConfig: string): ICloudStorage;
    
    /// <summary>获取支持的存储类型列表</summary>
    class function GetSupportedTypes: TArray<TCloudStorageType>;
    
    /// <summary>检查存储类型是否支持</summary>
    class function IsSupported(AType: TCloudStorageType): Boolean;
  end;

  /// <summary>S3 配置构建器</summary>
  TS3ConfigBuilder = class
  private
    FConfig: TS3Config;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Provider(AProvider: TS3Provider): TS3ConfigBuilder;
    function AccessKey(const AAccessKey: string): TS3ConfigBuilder;
    function SecretKey(const ASecretKey: string): TS3ConfigBuilder;
    function Endpoint(const AEndpoint: string): TS3ConfigBuilder;
    function Region(const ARegion: string): TS3ConfigBuilder;
    function UseSSL(AUseSSL: Boolean): TS3ConfigBuilder;
    function UsePathStyle(APathStyle: Boolean): TS3ConfigBuilder;
    function Timeout(ASeconds: Integer): TS3ConfigBuilder;
    function DisplayName(const AName: string): TS3ConfigBuilder;
    
    function Build: TS3Config;
  end;

implementation

uses
  System.JSON, System.StrUtils;

{ TCloudStorageFactory }

class constructor TCloudStorageFactory.Create;
begin
  FRegisteredProviders := TDictionary<TCloudStorageType, TClass>.Create;
  // 已支持：S3、阿里云盘、OneDrive、百度网盘、Google Drive
  FRegisteredProviders.Add(cstS3, TS3Client);
  FRegisteredProviders.Add(cstAliyunDrive, TAliyunDriveClient);
  FRegisteredProviders.Add(cstOneDrive, TOneDriveClient);
  FRegisteredProviders.Add(cstBaiduPan, TBaiduPanClient);
  FRegisteredProviders.Add(cstGoogleDrive, TGoogleDriveClient);
end;

class destructor TCloudStorageFactory.Destroy;
begin
  FRegisteredProviders.Free;
end;

class function TCloudStorageFactory.CreateS3(const AConfig: TS3Config): ICloudStorage;
begin
  // 由客户端持有配置，避免内存泄漏
  Result := TS3Client.Create(AConfig, True);
end;

class function TCloudStorageFactory.CreateS3(AProvider: TS3Provider;
  const AAccessKey, ASecretKey: string;
  const ARegion: string; const AEndpoint: string): ICloudStorage;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(AProvider, ARegion);
  Config.AccessKeyId := AAccessKey;
  Config.SecretAccessKey := ASecretKey;
  if AEndpoint <> '' then
    Config.Endpoint := AEndpoint;
  Result := TS3Client.Create(Config, True);
end;

class function TCloudStorageFactory.CreateAliyunOSS(
  const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;
begin
  Result := CreateS3(s3pAliyunOSS, AAccessKey, ASecretKey, ARegion);
end;

class function TCloudStorageFactory.CreateTencentCOS(
  const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;
begin
  Result := CreateS3(s3pTencentCOS, AAccessKey, ASecretKey, ARegion);
end;

class function TCloudStorageFactory.CreateMinIO(
  const AAccessKey, ASecretKey, AEndpoint: string; AUseSSL: Boolean): ICloudStorage;
var
  Config: TS3Config;
begin
  Config := TS3Config.CreateForProvider(s3pMinIO);
  Config.AccessKeyId := AAccessKey;
  Config.SecretAccessKey := ASecretKey;
  Config.Endpoint := AEndpoint;
  Config.UseSSL := AUseSSL;
  Result := TS3Client.Create(Config, True);
end;

class function TCloudStorageFactory.CreateHuaweiOBS(
  const AAccessKey, ASecretKey, ARegion: string): ICloudStorage;
begin
  Result := CreateS3(s3pHuaweiOBS, AAccessKey, ASecretKey, ARegion);
end;

class function TCloudStorageFactory.CreateAliyunDrive(
  const AConfig: TAliyunDriveConfig): ICloudStorage;
begin
  Result := TAliyunDriveClient.Create(AConfig, True);
end;

class function TCloudStorageFactory.CreateAliyunDrive(
  const ADomainId, ADriveId, AAccessToken, ARefreshToken: string): ICloudStorage;
var
  Cfg: TAliyunDriveConfig;
begin
  Cfg := TAliyunDriveConfig.Create;
  Cfg.DomainId := ADomainId;
  Cfg.DriveId := ADriveId;
  Cfg.AccessToken := AAccessToken;
  Cfg.RefreshToken := ARefreshToken;
  Result := TAliyunDriveClient.Create(Cfg, True);
end;

class function TCloudStorageFactory.CreateFromJSON(const AJsonConfig: string): ICloudStorage;
var
  JsonObj: TJSONObject;
  StorageType: string;
  Config: TS3Config;
  ACfg: TAliyunDriveConfig;
  ODCfg: TOneDriveConfig;
  BDCfg: TBaiduPanConfig;
  GDCfg: TGoogleDriveConfig;
begin
  Result := nil;
  JsonObj := TJSONObject.ParseJSONValue(AJsonConfig) as TJSONObject;
  if not Assigned(JsonObj) then
    raise ECloudStorageException.Create('INVALID_CONFIG', 'Invalid JSON configuration');
    
  try
    StorageType := JsonObj.GetValue<string>('type', 's3');
    
    if SameText(StorageType, 's3') or SameText(StorageType, 'oss') or 
       SameText(StorageType, 'cos') or SameText(StorageType, 'minio') then
    begin
      Config := TS3Config.Create;
      Config.AccessKeyId := JsonObj.GetValue<string>('accessKey', '');
      Config.SecretAccessKey := JsonObj.GetValue<string>('secretKey', '');
      Config.Endpoint := JsonObj.GetValue<string>('endpoint', '');
      Config.Region := JsonObj.GetValue<string>('region', 'us-east-1');
      Config.UseSSL := JsonObj.GetValue<Boolean>('useSSL', True);
      Config.UsePathStyle := JsonObj.GetValue<Boolean>('usePathStyle', False);
      Config.TimeoutSec := JsonObj.GetValue<Integer>('timeout', 30);
      Config.DisplayName := JsonObj.GetValue<string>('displayName', '');
      
      // 根据类型设置 Provider
      if SameText(StorageType, 'oss') then
        Config.Provider := s3pAliyunOSS
      else if SameText(StorageType, 'cos') then
        Config.Provider := s3pTencentCOS
      else if SameText(StorageType, 'minio') then
        Config.Provider := s3pMinIO
      else
        Config.Provider := s3pAWS;
        
      Result := TS3Client.Create(Config, True);
    end
    else if SameText(StorageType, 'aliyundrive') or SameText(StorageType, 'alipan') or SameText(StorageType, 'aliyun') then
    begin
      ACfg := TAliyunDriveConfig.Create;
      ACfg.DisplayName := JsonObj.GetValue<string>('displayName', 'AliyunDrive');
      ACfg.DomainId := JsonObj.GetValue<string>('domainId', '');
      ACfg.DriveId := JsonObj.GetValue<string>('driveId', '');
      ACfg.AccessToken := JsonObj.GetValue<string>('accessToken', '');
      ACfg.RefreshToken := JsonObj.GetValue<string>('refreshToken', '');
      ACfg.TimeoutSec := JsonObj.GetValue<Integer>('timeout', 30);
      Result := TAliyunDriveClient.Create(ACfg, True);
    end
    else if SameText(StorageType, 'onedrive') then
    begin
      ODCfg := TOneDriveConfig.Create;
      ODCfg.DisplayName := JsonObj.GetValue<string>('displayName', 'OneDrive');
      ODCfg.ClientId := JsonObj.GetValue<string>('clientId', '');
      ODCfg.RedirectUri := JsonObj.GetValue<string>('redirectUri', 'http://localhost');
      ODCfg.AccessToken := JsonObj.GetValue<string>('accessToken', '');
      ODCfg.RefreshToken := JsonObj.GetValue<string>('refreshToken', '');
      ODCfg.DriveId := JsonObj.GetValue<string>('driveId', '');
      ODCfg.TimeoutSec := JsonObj.GetValue<Integer>('timeout', 30);
      Result := TOneDriveClient.Create(ODCfg, True);
    end
    else if SameText(StorageType, 'baidupan') or SameText(StorageType, 'baidu') then
    begin
      BDCfg := TBaiduPanConfig.Create;
      BDCfg.DisplayName := JsonObj.GetValue<string>('displayName', 'BaiduPan');
      BDCfg.AppKey := JsonObj.GetValue<string>('appKey', '');
      BDCfg.SecretKey := JsonObj.GetValue<string>('secretKey', '');
      BDCfg.AccessToken := JsonObj.GetValue<string>('accessToken', '');
      BDCfg.RefreshToken := JsonObj.GetValue<string>('refreshToken', '');
      BDCfg.RemotePath := JsonObj.GetValue<string>('remotePath', '/apps/OmniSync');
      BDCfg.TimeoutSec := JsonObj.GetValue<Integer>('timeout', 30);
      Result := TBaiduPanClient.Create(BDCfg, True);
    end
    else if SameText(StorageType, 'googledrive') or SameText(StorageType, 'gdrive') or
      SameText(StorageType, 'google_drive') then
    begin
      GDCfg := TGoogleDriveConfig.Create;
      GDCfg.DisplayName := JsonObj.GetValue<string>('displayName', 'GoogleDrive');
      GDCfg.ClientId := JsonObj.GetValue<string>('clientId', '');
      GDCfg.ClientSecret := JsonObj.GetValue<string>('clientSecret', '');
      GDCfg.RedirectUri := JsonObj.GetValue<string>('redirectUri', 'http://localhost');
      GDCfg.AccessToken := JsonObj.GetValue<string>('accessToken', '');
      GDCfg.RefreshToken := JsonObj.GetValue<string>('refreshToken', '');
      GDCfg.RootFolderId := JsonObj.GetValue<string>('rootFolderId', 'root');
      GDCfg.TimeoutSec := JsonObj.GetValue<Integer>('timeout', 30);
      Result := TGoogleDriveClient.Create(GDCfg, True);
    end
    else
      raise ECloudStorageException.Create('UNSUPPORTED_TYPE', 
        'Unsupported storage type: ' + StorageType);
  finally
    JsonObj.Free;
  end;
end;

class function TCloudStorageFactory.GetSupportedTypes: TArray<TCloudStorageType>;
begin
  Result := FRegisteredProviders.Keys.ToArray;
end;

class function TCloudStorageFactory.IsSupported(AType: TCloudStorageType): Boolean;
begin
  Result := FRegisteredProviders.ContainsKey(AType);
end;

{ TS3ConfigBuilder }

constructor TS3ConfigBuilder.Create;
begin
  inherited Create;
  FConfig := TS3Config.Create;
end;

destructor TS3ConfigBuilder.Destroy;
begin
  // 释放未使用的 Config (Build 后会创建新的)
  FConfig.Free;
  inherited;
end;

function TS3ConfigBuilder.Provider(AProvider: TS3Provider): TS3ConfigBuilder;
begin
  FConfig.Provider := AProvider;
  Result := Self;
end;

function TS3ConfigBuilder.AccessKey(const AAccessKey: string): TS3ConfigBuilder;
begin
  FConfig.AccessKeyId := AAccessKey;
  Result := Self;
end;

function TS3ConfigBuilder.SecretKey(const ASecretKey: string): TS3ConfigBuilder;
begin
  FConfig.SecretAccessKey := ASecretKey;
  Result := Self;
end;

function TS3ConfigBuilder.Endpoint(const AEndpoint: string): TS3ConfigBuilder;
begin
  FConfig.Endpoint := AEndpoint;
  Result := Self;
end;

function TS3ConfigBuilder.Region(const ARegion: string): TS3ConfigBuilder;
begin
  FConfig.Region := ARegion;
  Result := Self;
end;

function TS3ConfigBuilder.UseSSL(AUseSSL: Boolean): TS3ConfigBuilder;
begin
  FConfig.UseSSL := AUseSSL;
  Result := Self;
end;

function TS3ConfigBuilder.UsePathStyle(APathStyle: Boolean): TS3ConfigBuilder;
begin
  FConfig.UsePathStyle := APathStyle;
  Result := Self;
end;

function TS3ConfigBuilder.Timeout(ASeconds: Integer): TS3ConfigBuilder;
begin
  FConfig.TimeoutSec := ASeconds;
  Result := Self;
end;

function TS3ConfigBuilder.DisplayName(const AName: string): TS3ConfigBuilder;
begin
  FConfig.DisplayName := AName;
  Result := Self;
end;

function TS3ConfigBuilder.Build: TS3Config;
begin
  Result := FConfig;
  // 重新创建 FConfig 以便 Builder 可重用
  FConfig := TS3Config.Create;
end;

end.
