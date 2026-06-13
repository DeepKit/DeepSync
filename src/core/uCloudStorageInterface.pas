unit uCloudStorageInterface;

{$REGION 'Documentation'}
/// <summary>
/// 云存储统一接口定义
/// 为 S3、WebDAV、百度网盘、阿里云盘、OneDrive 等提供统一的操作接口
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

type
  /// <summary>云存储类型</summary>
  TCloudStorageType = (
    cstS3,           // AWS S3 及兼容存储 (阿里云OSS, 腾讯COS, MinIO, 华为OBS)
    cstWebDAV,       // WebDAV (群晖, 威联通, 坚果云, NextCloud)
    cstBaiduPan,     // 百度网盘
    cstAliyunDrive,  // 阿里云盘
    cstOneDrive,     // Microsoft OneDrive
    cstGoogleDrive   // Google Drive
  );

  /// <summary>云存储对象类型</summary>
  TCloudObjectType = (
    cotFile,         // 文件
    cotDirectory,    // 目录/前缀
    cotSymlink       // 符号链接 (部分云存储支持)
  );

  /// <summary>云存储对象信息</summary>
  TCloudObject = record
    Key: string;              // 对象键/路径
    DisplayName: string;      // 显示名称
    ObjectType: TCloudObjectType;
    Size: Int64;              // 文件大小 (字节)
    LastModified: TDateTime;  // 最后修改时间 (UTC)
    ETag: string;             // ETag/MD5 (用于增量同步)
    ContentType: string;      // MIME 类型
    StorageClass: string;     // 存储类型 (Standard, IA, Archive 等)
    Metadata: TDictionary<string, string>;  // 自定义元数据
    
    procedure Clear;
    function IsDirectory: Boolean;
    function GetFileName: string;
    function GetParentPath: string;
  end;
  
  TCloudObjectArray = TArray<TCloudObject>;

  /// <summary>列表结果 (支持分页)</summary>
  TCloudListResult = record
    Objects: TCloudObjectArray;
    CommonPrefixes: TArray<string>;  // 目录前缀 (用于分层列表)
    IsTruncated: Boolean;            // 是否还有更多结果
    NextContinuationToken: string;   // 下一页令牌
    TotalCount: Integer;             // 总数 (如果可用)
  end;

  /// <summary>操作结果</summary>
  TCloudResult = record
    Success: Boolean;
    ErrorCode: string;
    ErrorMessage: string;
    RequestId: string;      // 请求ID (用于问题追踪)
    
    class function OK: TCloudResult; static;
    class function Fail(const ACode, AMessage: string): TCloudResult; static;
  end;

  /// <summary>上传结果</summary>
  TCloudUploadResult = record
    Success: Boolean;
    ErrorCode: string;
    ErrorMessage: string;
    ETag: string;           // 上传后的 ETag
    VersionId: string;      // 版本ID (如果启用版本控制)
    
    class function OK(const AETag: string = ''): TCloudUploadResult; static;
    class function Fail(const ACode, AMessage: string): TCloudUploadResult; static;
  end;

  /// <summary>进度回调</summary>
  TCloudProgressEvent = reference to procedure(
    BytesTransferred, TotalBytes: Int64; 
    var Cancel: Boolean
  );

  /// <summary>列表过滤选项</summary>
  TCloudListOptions = record
    Prefix: string;          // 前缀过滤
    Delimiter: string;       // 分隔符 (通常为 '/')
    MaxKeys: Integer;        // 最大返回数量
    ContinuationToken: string; // 分页令牌
    StartAfter: string;      // 起始键 (用于分页)
    
    class function Default: TCloudListOptions; static;
  end;

  /// <summary>云存储配置基类</summary>
  TCloudStorageConfig = class
  private
    FStorageType: TCloudStorageType;
    FDisplayName: string;
    FTimeoutSec: Integer;
    FRetryCount: Integer;
    FRetryDelayMs: Integer;
  public
    constructor Create(AType: TCloudStorageType); virtual;
    
    property StorageType: TCloudStorageType read FStorageType;
    property DisplayName: string read FDisplayName write FDisplayName;
    property TimeoutSec: Integer read FTimeoutSec write FTimeoutSec;
    property RetryCount: Integer read FRetryCount write FRetryCount;
    property RetryDelayMs: Integer read FRetryDelayMs write FRetryDelayMs;
  end;

  /// <summary>云存储统一接口</summary>
  ICloudStorage = interface
    ['{A1B2C3D4-E5F6-4A5B-8C9D-0E1F2A3B4C5D}']
    
    /// <summary>获取存储类型</summary>
    function GetStorageType: TCloudStorageType;
    
    /// <summary>测试连接</summary>
    function TestConnection: TCloudResult;
    
    /// <summary>列出对象</summary>
    function ListObjects(const ABucket, APrefix: string; 
      const AOptions: TCloudListOptions): TCloudListResult;
    
    /// <summary>获取对象信息</summary>
    function GetObjectInfo(const ABucket, AKey: string): TCloudObject;
    
    /// <summary>检查对象是否存在</summary>
    function ObjectExists(const ABucket, AKey: string): Boolean;
    
    /// <summary>下载对象到文件</summary>
    function DownloadToFile(const ABucket, AKey, ALocalPath: string): TCloudResult;
    
    /// <summary>下载对象到流</summary>
    function DownloadToStream(const ABucket, AKey: string; AStream: TStream): TCloudResult;
    
    /// <summary>上传文件</summary>
    function UploadFromFile(const ABucket, AKey, ALocalPath: string): TCloudUploadResult;
    
    /// <summary>上传流</summary>
    function UploadFromStream(const ABucket, AKey: string; AStream: TStream): TCloudUploadResult;
    
    /// <summary>删除对象</summary>
    function DeleteObject(const ABucket, AKey: string): TCloudResult;
    
    /// <summary>批量删除对象</summary>
    function DeleteObjects(const ABucket: string; const AKeys: TArray<string>): TCloudResult;
    
    /// <summary>复制对象</summary>
    function CopyObject(const ASrcBucket, ASrcKey, ADstBucket, ADstKey: string): TCloudResult;
    
    /// <summary>创建目录 (对于支持目录概念的存储)</summary>
    function CreateDirectory(const ABucket, APath: string): TCloudResult;
    
    /// <summary>列出桶/容器</summary>
    function ListBuckets: TArray<string>;
    
    /// <summary>设置进度回调</summary>
    procedure SetOnProgress(AEvent: TCloudProgressEvent);
    
    /// <summary>取消当前操作</summary>
    procedure Cancel;
    
    /// <summary>重置取消状态</summary>
    procedure Reset;
  end;

  /// <summary>支持断点续传的云存储扩展接口</summary>
  ICloudStorageResumable = interface(ICloudStorage)
    ['{B2C3D4E5-F6A7-5B6C-9D0E-1F2A3B4C5D6E}']
    
    /// <summary>分片上传 - 初始化</summary>
    function InitiateMultipartUpload(const ABucket, AKey: string): string; // 返回 UploadId
    
    /// <summary>分片上传 - 上传分片</summary>
    function UploadPart(const ABucket, AKey, AUploadId: string; 
      APartNumber: Integer; AStream: TStream): string; // 返回 ETag
    
    /// <summary>分片上传 - 完成</summary>
    function CompleteMultipartUpload(const ABucket, AKey, AUploadId: string;
      const AParts: TArray<TPair<Integer, string>>): TCloudUploadResult;
    
    /// <summary>分片上传 - 取消</summary>
    function AbortMultipartUpload(const ABucket, AKey, AUploadId: string): TCloudResult;
    
    /// <summary>支持 Range 下载</summary>
    function DownloadRange(const ABucket, AKey: string; 
      AStartByte, AEndByte: Int64; AStream: TStream): TCloudResult;
  end;

  /// <summary>云存储异常基类</summary>
  ECloudStorageException = class(Exception)
  private
    FErrorCode: string;
    FRequestId: string;
  public
    constructor Create(const ACode, AMessage: string; const ARequestId: string = '');
    
    property ErrorCode: string read FErrorCode;
    property RequestId: string read FRequestId;
  end;

  /// <summary>认证异常</summary>
  ECloudAuthException = class(ECloudStorageException);
  
  /// <summary>对象不存在异常</summary>
  ECloudObjectNotFound = class(ECloudStorageException);
  
  /// <summary>桶不存在异常</summary>
  ECloudBucketNotFound = class(ECloudStorageException);
  
  /// <summary>权限异常</summary>
  ECloudAccessDenied = class(ECloudStorageException);
  
  /// <summary>网络异常</summary>
  ECloudNetworkException = class(ECloudStorageException);

/// <summary>获取云存储类型名称</summary>
function CloudStorageTypeName(AType: TCloudStorageType): string;

/// <summary>解析云存储类型</summary>
function ParseCloudStorageType(const AName: string): TCloudStorageType;

/// <summary>规范化云存储路径</summary>
function NormalizeCloudPath(const APath: string): string;

/// <summary>提取路径的父目录</summary>
function CloudPathParent(const APath: string): string;

/// <summary>提取路径的文件名部分</summary>
function CloudPathFileName(const APath: string): string;

/// <summary>合并云存储路径</summary>
function CloudPathCombine(const ABase, ARelative: string): string;

implementation

uses
  System.StrUtils;

{ TCloudObject }

procedure TCloudObject.Clear;
begin
  Key := '';
  DisplayName := '';
  ObjectType := cotFile;
  Size := 0;
  LastModified := 0;
  ETag := '';
  ContentType := '';
  StorageClass := '';
  if Assigned(Metadata) then
    Metadata.Clear;
end;

function TCloudObject.IsDirectory: Boolean;
begin
  Result := (ObjectType = cotDirectory) or Key.EndsWith('/');
end;

function TCloudObject.GetFileName: string;
var
  S: string;
begin
  S := Key;
  if S.EndsWith('/') then
    S := S.Substring(0, S.Length - 1);
  Result := ExtractFileName(S.Replace('/', '\'));
end;

function TCloudObject.GetParentPath: string;
var
  S: string;
  Idx: Integer;
begin
  S := Key;
  if S.EndsWith('/') then
    S := S.Substring(0, S.Length - 1);
  Idx := S.LastIndexOf('/');
  if Idx > 0 then
    Result := S.Substring(0, Idx + 1)
  else
    Result := '';
end;

{ TCloudResult }

class function TCloudResult.OK: TCloudResult;
begin
  Result.Success := True;
  Result.ErrorCode := '';
  Result.ErrorMessage := '';
  Result.RequestId := '';
end;

class function TCloudResult.Fail(const ACode, AMessage: string): TCloudResult;
begin
  Result.Success := False;
  Result.ErrorCode := ACode;
  Result.ErrorMessage := AMessage;
  Result.RequestId := '';
end;

{ TCloudUploadResult }

class function TCloudUploadResult.OK(const AETag: string): TCloudUploadResult;
begin
  Result.Success := True;
  Result.ErrorCode := '';
  Result.ErrorMessage := '';
  Result.ETag := AETag;
  Result.VersionId := '';
end;

class function TCloudUploadResult.Fail(const ACode, AMessage: string): TCloudUploadResult;
begin
  Result.Success := False;
  Result.ErrorCode := ACode;
  Result.ErrorMessage := AMessage;
  Result.ETag := '';
  Result.VersionId := '';
end;

{ TCloudListOptions }

class function TCloudListOptions.Default: TCloudListOptions;
begin
  Result.Prefix := '';
  Result.Delimiter := '/';
  Result.MaxKeys := 1000;
  Result.ContinuationToken := '';
  Result.StartAfter := '';
end;

{ TCloudStorageConfig }

constructor TCloudStorageConfig.Create(AType: TCloudStorageType);
begin
  inherited Create;
  FStorageType := AType;
  FDisplayName := '';
  FTimeoutSec := 30;
  FRetryCount := 3;
  FRetryDelayMs := 1000;
end;

{ ECloudStorageException }

constructor ECloudStorageException.Create(const ACode, AMessage: string; const ARequestId: string);
begin
  inherited Create(AMessage);
  FErrorCode := ACode;
  FRequestId := ARequestId;
end;

{ Helper Functions }

function CloudStorageTypeName(AType: TCloudStorageType): string;
begin
  case AType of
    cstS3:          Result := 'S3';
    cstWebDAV:      Result := 'WebDAV';
    cstBaiduPan:    Result := 'BaiduPan';
    cstAliyunDrive: Result := 'AliyunDrive';
    cstOneDrive:    Result := 'OneDrive';
    cstGoogleDrive: Result := 'GoogleDrive';
  else
    Result := 'Unknown';
  end;
end;

function ParseCloudStorageType(const AName: string): TCloudStorageType;
var
  S: string;
begin
  S := LowerCase(Trim(AName));
  if (S = 's3') or (S = 'aws') or (S = 'oss') or (S = 'cos') or (S = 'minio') then
    Result := cstS3
  else if (S = 'webdav') then
    Result := cstWebDAV
  else if (S = 'baidupan') or (S = 'baidu') then
    Result := cstBaiduPan
  else if (S = 'aliyundrive') or (S = 'aliyun') or (S = 'alipan') then
    Result := cstAliyunDrive
  else if (S = 'onedrive') or (S = 'microsoft') then
    Result := cstOneDrive
  else if (S = 'googledrive') or (S = 'google') or (S = 'gdrive') then
    Result := cstGoogleDrive
  else
    raise ECloudStorageException.Create('INVALID_TYPE', 'Unknown cloud storage type: ' + AName);
end;

function NormalizeCloudPath(const APath: string): string;
begin
  Result := APath.Replace('\', '/');
  // 移除开头的斜杠
  while Result.StartsWith('/') do
    Result := Result.Substring(1);
  // 移除重复的斜杠
  while Pos('//', Result) > 0 do
    Result := StringReplace(Result, '//', '/', [rfReplaceAll]);
end;

function CloudPathParent(const APath: string): string;
var
  S: string;
  Idx: Integer;
begin
  S := NormalizeCloudPath(APath);
  if S.EndsWith('/') then
    S := S.Substring(0, S.Length - 1);
  Idx := S.LastIndexOf('/');
  if Idx > 0 then
    Result := S.Substring(0, Idx + 1)
  else
    Result := '';
end;

function CloudPathFileName(const APath: string): string;
var
  S: string;
  Idx: Integer;
begin
  S := NormalizeCloudPath(APath);
  if S.EndsWith('/') then
    S := S.Substring(0, S.Length - 1);
  Idx := S.LastIndexOf('/');
  if Idx >= 0 then
    Result := S.Substring(Idx + 1)
  else
    Result := S;
end;

function CloudPathCombine(const ABase, ARelative: string): string;
var
  Base, Rel: string;
begin
  Base := NormalizeCloudPath(ABase);
  Rel := NormalizeCloudPath(ARelative);
  
  if Base = '' then
    Exit(Rel);
  if Rel = '' then
    Exit(Base);
    
  if not Base.EndsWith('/') then
    Base := Base + '/';
    
  Result := Base + Rel;
end;

end.
