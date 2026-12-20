unit uS3SyncProvider;

{$WARN SYMBOL_PLATFORM OFF}

{$REGION 'Documentation'}
/// <summary>
/// S3 同步提供者
/// 实现本地文件夹与 S3 存储桶之间的同步逻辑
/// </summary>
{$ENDREGION}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.DateUtils, System.SyncObjs, System.Threading,
  uCloudStorageInterface, uLogger;

type
  /// <summary>同步方向</summary>
  TS3SyncDirection = (
    ssdLocalToRemote,   // 本地 → 云端
    ssdRemoteToLocal,   // 云端 → 本地
    ssdBidirectional    // 双向同步
  );

  /// <summary>冲突策略</summary>
  TS3ConflictStrategy = (
    scsLocalWins,       // 本地优先
    scsRemoteWins,      // 云端优先
    scsNewerWins,       // 较新者优先
    scsSkip,            // 跳过冲突文件
    scsManual           // 手动选择
  );

  /// <summary>冲突解决结果</summary>
  TS3ConflictResolution = (
    scrUseLocal,        // 使用本地版本
    scrUseRemote,       // 使用远程版本
    scrKeepBoth,        // 保留两个（远程文件重命名）
    scrSkip             // 跳过此文件
  );

  /// <summary>冲突信息记录</summary>
  TS3ConflictInfo = record
    LocalPath: string;
    RemoteKey: string;
    LocalSize: Int64;
    RemoteSize: Int64;
    LocalModified: TDateTime;
    RemoteModified: TDateTime;
    LocalETag: string;
    RemoteETag: string;
  end;

  /// <summary>冲突解决回调</summary>
  /// <param name="AConflict">冲突信息</param>
  /// <param name="AApplyToAll">返回是否应用到所有冲突</param>
  /// <returns>冲突解决结果</returns>
  TS3ConflictResolveCallback = reference to function(
    const AConflict: TS3ConflictInfo;
    var AApplyToAll: Boolean
  ): TS3ConflictResolution;

  /// <summary>同步操作类型</summary>
  TS3SyncAction = (
    ssaUpload,          // 上传
    ssaDownload,        // 下载
    ssaDeleteLocal,     // 删除本地
    ssaDeleteRemote,    // 删除云端
    ssaSkip,            // 跳过
    ssaConflict         // 冲突待处理
  );

  /// <summary>同步项</summary>
  TS3SyncItem = record
    LocalPath: string;       // 本地路径
    RemoteKey: string;       // 远程键
    Action: TS3SyncAction;   // 操作类型
    LocalSize: Int64;        // 本地文件大小
    RemoteSize: Int64;       // 远程文件大小
    LocalModified: TDateTime;  // 本地修改时间
    RemoteModified: TDateTime; // 远程修改时间
    LocalETag: string;       // 本地文件 MD5
    RemoteETag: string;      // 远程 ETag
    ErrorMessage: string;    // 错误信息
    Processed: Boolean;      // 是否已处理
    Success: Boolean;        // 处理是否成功
  end;

  TS3SyncItemArray = TArray<TS3SyncItem>;

  /// <summary>同步结果</summary>
  TS3SyncResult = record
    Success: Boolean;
    TotalItems: Integer;
    UploadedCount: Integer;
    DownloadedCount: Integer;
    DeletedLocalCount: Integer;
    DeletedRemoteCount: Integer;
    SkippedCount: Integer;
    FailedCount: Integer;
    TotalBytesTransferred: Int64;
    ElapsedSeconds: Double;
    ErrorMessage: string;
    FailedItems: TS3SyncItemArray;
  end;

  /// <summary>同步进度回调</summary>
  TS3SyncProgressEvent = reference to procedure(
    const ACurrentItem: string;
    AItemIndex, ATotalItems: Integer;
    ABytesTransferred, ATotalBytes: Int64;
    var ACancel: Boolean
  );

  /// <summary>同步配置</summary>
  TS3SyncConfig = record
    Direction: TS3SyncDirection;
    ConflictStrategy: TS3ConflictStrategy;
    DeleteExtraFiles: Boolean;      // 删除目标端多余的文件
    IncludeHidden: Boolean;         // 包含隐藏文件
    IncludePatterns: TArray<string>; // 包含模式 (如 *.txt)
    ExcludePatterns: TArray<string>; // 排除模式 (如 *.tmp)
    MaxFileSizeBytes: Int64;        // 最大文件大小限制 (0=不限)
    UseMultipartUpload: Boolean;    // 大文件使用分片上传
    MultipartThreshold: Int64;      // 分片上传阈值 (默认 100MB)
    PartSize: Int64;                // 分片大小 (默认 10MB)
    MaxConcurrentTransfers: Integer; // 最大并发传输数
    DryRun: Boolean;                // 仅预览，不实际执行
    
    class function Default: TS3SyncConfig; static;
  end;

  /// <summary>云同步提供者（S3 兼容存储与 WebDAV 共用）</summary>
  TS3SyncProvider = class
  private
    FClient: ICloudStorage;
    FBucket: string;
    FRemotePrefix: string;
    FLocalPath: string;
    FConfig: TS3SyncConfig;
    FOnProgress: TS3SyncProgressEvent;
    FOnConflict: TS3ConflictResolveCallback;
    FCancelled: Boolean;
    FLock: TCriticalSection;
    FApplyToAllResolution: TS3ConflictResolution;
    FApplyToAllSet: Boolean;

    function IsCancelled: Boolean;
    procedure SetCancelled(AValue: Boolean);
    
    // 文件扫描
    function ScanLocalFiles: TDictionary<string, TS3SyncItem>;
    function ScanRemoteFiles: TDictionary<string, TS3SyncItem>;
    
    // 辅助方法
    function GetRelativePath(const AFullPath: string): string;
    function GetLocalFullPath(const ARelativePath: string): string;
    function GetRemoteKey(const ARelativePath: string): string;
    function MatchesPattern(const APath: string; const APatterns: TArray<string>): Boolean;
    function ShouldInclude(const APath: string): Boolean;
    function NormalizeETag(const AETag: string): string;
    
    // 同步逻辑
    function PlanSync(const ALocalFiles, ARemoteFiles: TDictionary<string, TS3SyncItem>): TS3SyncItemArray;
    function ExecuteSyncItem(var AItem: TS3SyncItem): Boolean;
    function UploadFile(const ALocalPath, ARemoteKey: string; AFileSize: Int64): Boolean;
    function DownloadFile(const ARemoteKey, ALocalPath: string): Boolean;
    function DeleteLocalFile(const ALocalPath: string): Boolean;
    function DeleteRemoteFile(const ARemoteKey: string): Boolean;
    
    // 冲突处理
    function ResolveConflict(var AItem: TS3SyncItem): TS3SyncAction;
    function GenerateConflictFileName(const APath: string): string;
    
    // 分片上传
    function UploadMultipart(const ALocalPath, ARemoteKey: string; AFileSize: Int64): Boolean;
    
    procedure ReportProgress(const ACurrentItem: string; AItemIndex, ATotalItems: Integer;
      ABytesTransferred, ATotalBytes: Int64);
  public
    constructor Create(AClient: ICloudStorage; const ABucket: string);
    destructor Destroy; override;
    
    /// <summary>执行同步</summary>
    function Sync(const ALocalPath: string; const ARemotePrefix: string = ''): TS3SyncResult;
    
    /// <summary>预览同步计划</summary>
    function Preview(const ALocalPath: string; const ARemotePrefix: string = ''): TS3SyncItemArray;
    
    /// <summary>取消同步</summary>
    procedure Cancel;
    
    property Config: TS3SyncConfig read FConfig write FConfig;
    property OnProgress: TS3SyncProgressEvent read FOnProgress write FOnProgress;
    property OnConflict: TS3ConflictResolveCallback read FOnConflict write FOnConflict;
    property Bucket: string read FBucket write FBucket;
    
    /// <summary>重置应用到所有冲突的选择</summary>
    procedure ResetApplyToAll;
  end;

implementation

uses
  System.Hash, System.Masks, System.Math, System.Types, Winapi.Windows;

const
  DEFAULT_MULTIPART_THRESHOLD = 100 * 1024 * 1024;  // 100MB
  DEFAULT_PART_SIZE = 10 * 1024 * 1024;             // 10MB

{ TS3SyncConfig }

class function TS3SyncConfig.Default: TS3SyncConfig;
begin
  Result.Direction := ssdLocalToRemote;
  Result.ConflictStrategy := scsNewerWins;
  Result.DeleteExtraFiles := False;
  Result.IncludeHidden := False;
  Result.IncludePatterns := [];
  Result.ExcludePatterns := ['*.tmp', '*.bak', '~*', '.DS_Store', 'Thumbs.db'];
  Result.MaxFileSizeBytes := 0;
  Result.UseMultipartUpload := True;
  Result.MultipartThreshold := DEFAULT_MULTIPART_THRESHOLD;
  Result.PartSize := DEFAULT_PART_SIZE;
  Result.MaxConcurrentTransfers := 4;
  Result.DryRun := False;
end;

{ TS3SyncProvider }

constructor TS3SyncProvider.Create(AClient: ICloudStorage; const ABucket: string);
begin
  inherited Create;
  FClient := AClient;
  FBucket := ABucket;
  FRemotePrefix := '';
  FLocalPath := '';
  FConfig := TS3SyncConfig.Default;
  FCancelled := False;
  FLock := TCriticalSection.Create;
  FApplyToAllSet := False;
  FApplyToAllResolution := scrSkip;
end;

procedure TS3SyncProvider.ResetApplyToAll;
begin
  FApplyToAllSet := False;
  FApplyToAllResolution := scrSkip;
end;

destructor TS3SyncProvider.Destroy;
begin
  FLock.Free;
  inherited;
end;

function TS3SyncProvider.IsCancelled: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

procedure TS3SyncProvider.SetCancelled(AValue: Boolean);
begin
  FLock.Enter;
  try
    FCancelled := AValue;
  finally
    FLock.Leave;
  end;
end;

function TS3SyncProvider.GetRelativePath(const AFullPath: string): string;
begin
  Result := AFullPath;
  if Result.StartsWith(FLocalPath, True) then
  begin
    Result := Result.Substring(Length(FLocalPath));
    while Result.StartsWith('\') or Result.StartsWith('/') do
      Result := Result.Substring(1);
  end;
  Result := Result.Replace('\', '/');
end;

function TS3SyncProvider.GetLocalFullPath(const ARelativePath: string): string;
begin
  Result := TPath.Combine(FLocalPath, ARelativePath.Replace('/', '\'));
end;

function TS3SyncProvider.GetRemoteKey(const ARelativePath: string): string;
begin
  if FRemotePrefix = '' then
    Result := ARelativePath
  else
    Result := CloudPathCombine(FRemotePrefix, ARelativePath);
end;

function TS3SyncProvider.MatchesPattern(const APath: string; const APatterns: TArray<string>): Boolean;
var
  Pattern, FileName: string;
begin
  Result := False;
  if Length(APatterns) = 0 then
    Exit;
    
  FileName := ExtractFileName(APath);
  for Pattern in APatterns do
  begin
    if MatchesMask(FileName, Pattern) then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

function TS3SyncProvider.ShouldInclude(const APath: string): Boolean;
var
  FileName: string;
  FileAttr: Integer;
begin
  Result := True;
  FileName := ExtractFileName(APath);
  
  // 检查隐藏文件
  if not FConfig.IncludeHidden then
  begin
    if FileExists(APath) then
    begin
      FileAttr := FileGetAttr(APath);
      if (FileAttr and faHidden) <> 0 then
      begin
        Result := False;
        Exit;
      end;
    end;
    // 以点开头的文件也视为隐藏
    if FileName.StartsWith('.') then
    begin
      Result := False;
      Exit;
    end;
  end;
  
  // 检查排除模式
  if MatchesPattern(APath, FConfig.ExcludePatterns) then
  begin
    Result := False;
    Exit;
  end;
  
  // 检查包含模式（如果指定了）
  if Length(FConfig.IncludePatterns) > 0 then
    Result := MatchesPattern(APath, FConfig.IncludePatterns);
end;

function TS3SyncProvider.NormalizeETag(const AETag: string): string;
begin
  Result := AETag;
  // 移除引号
  Result := StringReplace(Result, '"', '', [rfReplaceAll]);
  Result := Result.ToLower;
  // 分片上传的 ETag 包含 "-"，虽然不能直接与 MD5 比较，但仍需保留供参考
  // if Pos('-', Result) > 0 then
  //   Result := '';  // 无法比较
end;

function TS3SyncProvider.ScanLocalFiles: TDictionary<string, TS3SyncItem>;
var
  Files: TStringDynArray;
  FilePath, RelPath: string;
  Item: TS3SyncItem;
begin
  Result := TDictionary<string, TS3SyncItem>.Create;
  
  if not DirectoryExists(FLocalPath) then
    Exit;
    
  Files := TDirectory.GetFiles(FLocalPath, '*', TSearchOption.soAllDirectories);
  
  for FilePath in Files do
  begin
    if IsCancelled then
      Break;
      
    if not ShouldInclude(FilePath) then
      Continue;
      
    // 检查文件大小限制
    if (FConfig.MaxFileSizeBytes > 0) and (TFile.GetSize(FilePath) > FConfig.MaxFileSizeBytes) then
      Continue;
      
    RelPath := GetRelativePath(FilePath);
    
    Item := Default(TS3SyncItem);
    Item.LocalPath := FilePath;
    Item.RemoteKey := GetRemoteKey(RelPath);
    Item.LocalSize := TFile.GetSize(FilePath);
    Item.LocalModified := TFile.GetLastWriteTime(FilePath);
    Item.Action := ssaSkip;
    Item.Processed := False;
    Item.Success := False;
    
    Result.Add(RelPath.ToLower, Item);
  end;
end;

function TS3SyncProvider.ScanRemoteFiles: TDictionary<string, TS3SyncItem>;
var
  ListResult: TCloudListResult;
  Options: TCloudListOptions;
  Obj: TCloudObject;
  Item: TS3SyncItem;
  RelPath: string;
  PrefixLen: Integer;
begin
  Result := TDictionary<string, TS3SyncItem>.Create;
  
  Options := TCloudListOptions.Default;
  Options.Prefix := FRemotePrefix;
  Options.MaxKeys := 1000;
  
  PrefixLen := Length(FRemotePrefix);
  if (PrefixLen > 0) and not FRemotePrefix.EndsWith('/') then
    Inc(PrefixLen);
  
  repeat
    if IsCancelled then
      Break;
      
    ListResult := FClient.ListObjects(FBucket, '', Options);
    
    for Obj in ListResult.Objects do
    begin
      // 跳过目录
      if Obj.IsDirectory then
        Continue;
        
      // 计算相对路径
      RelPath := Obj.Key;
      if PrefixLen > 0 then
        RelPath := RelPath.Substring(PrefixLen);
        
      if not ShouldInclude(RelPath) then
        Continue;
        
      Item := Default(TS3SyncItem);
      Item.RemoteKey := Obj.Key;
      Item.LocalPath := GetLocalFullPath(RelPath);
      Item.RemoteSize := Obj.Size;
      Item.RemoteModified := Obj.LastModified;
      Item.RemoteETag := NormalizeETag(Obj.ETag);
      Item.Action := ssaSkip;
      Item.Processed := False;
      Item.Success := False;
      
      Result.AddOrSetValue(RelPath.ToLower, Item);
    end;
    
    Options.ContinuationToken := ListResult.NextContinuationToken;
  until not ListResult.IsTruncated;
end;

function TS3SyncProvider.PlanSync(const ALocalFiles, ARemoteFiles: TDictionary<string, TS3SyncItem>): TS3SyncItemArray;
var
  ResultList: TList<TS3SyncItem>;
  LocalItem, RemoteItem, MergedItem: TS3SyncItem;
  Key: string;
  AllKeys: TDictionary<string, Boolean>;
  LocalExists, RemoteExists: Boolean;
begin
  ResultList := TList<TS3SyncItem>.Create;
  AllKeys := TDictionary<string, Boolean>.Create;
  try
    // 收集所有键
    for Key in ALocalFiles.Keys do
      AllKeys.TryAdd(Key, True);
    for Key in ARemoteFiles.Keys do
      AllKeys.TryAdd(Key, True);
    
    for Key in AllKeys.Keys do
    begin
      LocalExists := ALocalFiles.TryGetValue(Key, LocalItem);
      RemoteExists := ARemoteFiles.TryGetValue(Key, RemoteItem);
      
      MergedItem := Default(TS3SyncItem);
      
      if LocalExists then
      begin
        MergedItem.LocalPath := LocalItem.LocalPath;
        MergedItem.LocalSize := LocalItem.LocalSize;
        MergedItem.LocalModified := LocalItem.LocalModified;
      end
      else
        MergedItem.LocalPath := GetLocalFullPath(Key);
        
      if RemoteExists then
      begin
        MergedItem.RemoteKey := RemoteItem.RemoteKey;
        MergedItem.RemoteSize := RemoteItem.RemoteSize;
        MergedItem.RemoteModified := RemoteItem.RemoteModified;
        MergedItem.RemoteETag := RemoteItem.RemoteETag;
      end
      else
        MergedItem.RemoteKey := GetRemoteKey(Key);
      
      // 决定操作
      case FConfig.Direction of
        ssdLocalToRemote:
          begin
            if LocalExists and not RemoteExists then
              MergedItem.Action := ssaUpload
            else if LocalExists and RemoteExists then
            begin
              // 检查是否需要更新
              if (MergedItem.LocalSize <> MergedItem.RemoteSize) or
                 (MergedItem.LocalModified > MergedItem.RemoteModified + (1/86400)) then // 1秒容差
                MergedItem.Action := ssaUpload
              else
                MergedItem.Action := ssaSkip;
            end
            else if not LocalExists and RemoteExists and FConfig.DeleteExtraFiles then
              MergedItem.Action := ssaDeleteRemote
            else
              MergedItem.Action := ssaSkip;
          end;
          
        ssdRemoteToLocal:
          begin
            if RemoteExists and not LocalExists then
              MergedItem.Action := ssaDownload
            else if RemoteExists and LocalExists then
            begin
              if (MergedItem.LocalSize <> MergedItem.RemoteSize) or
                 (MergedItem.RemoteModified > MergedItem.LocalModified + (1/86400)) then
                MergedItem.Action := ssaDownload
              else
                MergedItem.Action := ssaSkip;
            end
            else if LocalExists and not RemoteExists and FConfig.DeleteExtraFiles then
              MergedItem.Action := ssaDeleteLocal
            else
              MergedItem.Action := ssaSkip;
          end;
          
        ssdBidirectional:
          begin
            if LocalExists and not RemoteExists then
              MergedItem.Action := ssaUpload
            else if RemoteExists and not LocalExists then
              MergedItem.Action := ssaDownload
            else if LocalExists and RemoteExists then
            begin
              // 双向同步的冲突检测
              if (MergedItem.LocalSize = MergedItem.RemoteSize) and
                 (Abs(MergedItem.LocalModified - MergedItem.RemoteModified) < 1/86400) then
                MergedItem.Action := ssaSkip
              else
              begin
                // 根据冲突策略决定
                case FConfig.ConflictStrategy of
                  scsLocalWins:
                    MergedItem.Action := ssaUpload;
                  scsRemoteWins:
                    MergedItem.Action := ssaDownload;
                  scsNewerWins:
                    if MergedItem.LocalModified > MergedItem.RemoteModified then
                      MergedItem.Action := ssaUpload
                    else
                      MergedItem.Action := ssaDownload;
                  scsSkip:
                    MergedItem.Action := ssaSkip;  // 策略设为跳过时直接跳过
                  scsManual:
                    MergedItem.Action := ssaConflict;  // 手动模式标记为冲突待处理
                end;
              end;
            end
            else
              MergedItem.Action := ssaSkip;
          end;
      end;
      
      if MergedItem.Action <> ssaSkip then
        ResultList.Add(MergedItem);
    end;
    
    Result := ResultList.ToArray;
  finally
    ResultList.Free;
    AllKeys.Free;
  end;
end;

function TS3SyncProvider.GenerateConflictFileName(const APath: string): string;
var
  Dir, Name, Ext, NewName: string;
  Counter: Integer;
begin
  Dir := ExtractFilePath(APath);
  Name := TPath.GetFileNameWithoutExtension(APath);
  Ext := ExtractFileExt(APath);
  
  // 生成带时间戳的文件名: filename_conflict_20251216_123456.ext
  NewName := Format('%s_conflict_%s%s', [
    Name,
    FormatDateTime('yyyymmdd_hhnnss', Now),
    Ext
  ]);
  Result := TPath.Combine(Dir, NewName);
  
  // 如果仍然冲突，添加计数器
  Counter := 1;
  while FileExists(Result) do
  begin
    NewName := Format('%s_conflict_%s_%d%s', [
      Name,
      FormatDateTime('yyyymmdd_hhnnss', Now),
      Counter,
      Ext
    ]);
    Result := TPath.Combine(Dir, NewName);
    Inc(Counter);
  end;
end;

function TS3SyncProvider.ResolveConflict(var AItem: TS3SyncItem): TS3SyncAction;
var
  ConflictInfo: TS3ConflictInfo;
  Resolution: TS3ConflictResolution;
  ApplyToAll: Boolean;
begin
  Result := ssaSkip;
  
  // 如果已经设置了"应用到所有"，直接使用之前的选择
  if FApplyToAllSet then
  begin
    case FApplyToAllResolution of
      scrUseLocal:
        Result := ssaUpload;
      scrUseRemote:
        Result := ssaDownload;
      scrKeepBoth:
        begin
          // 保留两个：先下载远程文件（重命名），再上传本地文件
          // 这里返回特殊处理标记
          Result := ssaDownload;
          // 修改本地路径为冲突文件名
          AItem.LocalPath := GenerateConflictFileName(AItem.LocalPath);
        end;
      scrSkip:
        Result := ssaSkip;
    end;
    Exit;
  end;
  
  // 如果没有设置回调，使用默认策略（跳过）
  if not Assigned(FOnConflict) then
    Exit;
  
  // 构建冲突信息
  ConflictInfo.LocalPath := AItem.LocalPath;
  ConflictInfo.RemoteKey := AItem.RemoteKey;
  ConflictInfo.LocalSize := AItem.LocalSize;
  ConflictInfo.RemoteSize := AItem.RemoteSize;
  ConflictInfo.LocalModified := AItem.LocalModified;
  ConflictInfo.RemoteModified := AItem.RemoteModified;
  ConflictInfo.LocalETag := AItem.LocalETag;
  ConflictInfo.RemoteETag := AItem.RemoteETag;
  
  // 调用回调获取用户选择
  ApplyToAll := False;
  Resolution := FOnConflict(ConflictInfo, ApplyToAll);
  
  // 记住"应用到所有"的选择
  if ApplyToAll then
  begin
    FApplyToAllSet := True;
    FApplyToAllResolution := Resolution;
  end;
  
  // 转换为同步操作
  case Resolution of
    scrUseLocal:
      Result := ssaUpload;
    scrUseRemote:
      Result := ssaDownload;
    scrKeepBoth:
      begin
        // 保留两个：下载远程文件到重命名的路径
        Result := ssaDownload;
        AItem.LocalPath := GenerateConflictFileName(AItem.LocalPath);
      end;
    scrSkip:
      Result := ssaSkip;
  end;
end;

function TS3SyncProvider.ExecuteSyncItem(var AItem: TS3SyncItem): Boolean;
var
  ResolvedAction: TS3SyncAction;
  OriginalLocalPath: string;
begin
  Result := False;
  AItem.Processed := True;
  
  if FConfig.DryRun then
  begin
    AItem.Success := True;
    Exit(True);
  end;
  
  try
    // 处理冲突项
    if AItem.Action = ssaConflict then
    begin
      OriginalLocalPath := AItem.LocalPath;
      ResolvedAction := ResolveConflict(AItem);
      
      // 如果是"保留两个"，需要特殊处理
      if (ResolvedAction = ssaDownload) and (AItem.LocalPath <> OriginalLocalPath) then
      begin
        // 先下载远程文件到新路径
        Result := DownloadFile(AItem.RemoteKey, AItem.LocalPath);
        if Result then
        begin
          // 恢复原路径，再上传本地文件
          AItem.LocalPath := OriginalLocalPath;
          Result := UploadFile(OriginalLocalPath, AItem.RemoteKey, AItem.LocalSize);
        end;
        AItem.Success := Result;
        Exit;
      end
      else
        AItem.Action := ResolvedAction;
    end;
    
    case AItem.Action of
      ssaUpload:
        Result := UploadFile(AItem.LocalPath, AItem.RemoteKey, AItem.LocalSize);
      ssaDownload:
        Result := DownloadFile(AItem.RemoteKey, AItem.LocalPath);
      ssaDeleteLocal:
        Result := DeleteLocalFile(AItem.LocalPath);
      ssaDeleteRemote:
        Result := DeleteRemoteFile(AItem.RemoteKey);
      ssaSkip:
        Result := True;
    end;
    AItem.Success := Result;
  except
    on E: Exception do
    begin
      AItem.ErrorMessage := E.Message;
      AItem.Success := False;
      Result := False;
    end;
  end;
end;

function TS3SyncProvider.UploadFile(const ALocalPath, ARemoteKey: string; AFileSize: Int64): Boolean;
var
  UploadResult: TCloudUploadResult;
  Resumable: ICloudStorageResumable;
begin
  // 分片上传只对实现了 ICloudStorageResumable 的后端启用；WebDAV 走整文件 PUT。
  if FConfig.UseMultipartUpload and (AFileSize >= FConfig.MultipartThreshold) and
     Supports(FClient, ICloudStorageResumable, Resumable) then
    Result := UploadMultipart(ALocalPath, ARemoteKey, AFileSize)
  else
  begin
    UploadResult := FClient.UploadFromFile(FBucket, ARemoteKey, ALocalPath);
    Result := UploadResult.Success;
  end;
end;

function TS3SyncProvider.UploadMultipart(const ALocalPath, ARemoteKey: string; AFileSize: Int64): Boolean;
var
  Resumable: ICloudStorageResumable;
  UploadId: string;
  FileStream: TFileStream;
  PartStream: TMemoryStream;
  PartNumber: Integer;
  Offset, BytesToRead: Int64;
  Buffer: TBytes;
  ETag: string;
  Parts: TList<TPair<Integer, string>>;
  UploadResult: TCloudUploadResult;
  UploadAborted: Boolean;
begin
  Result := False;
  if not Supports(FClient, ICloudStorageResumable, Resumable) then
    Exit;
  UploadAborted := False;
  UploadId := Resumable.InitiateMultipartUpload(FBucket, ARemoteKey);
  if UploadId = '' then
    Exit;
    
  Parts := TList<TPair<Integer, string>>.Create;
  FileStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
  PartStream := TMemoryStream.Create;
  try
    try
      PartNumber := 1;
      Offset := 0;
      SetLength(Buffer, FConfig.PartSize);
      
      while Offset < AFileSize do
      begin
        if IsCancelled then
        begin
          Resumable.AbortMultipartUpload(FBucket, ARemoteKey, UploadId);
          UploadAborted := True;
          Exit;
        end;
        
        BytesToRead := Min(FConfig.PartSize, AFileSize - Offset);
        FileStream.Position := Offset;
        
        PartStream.Clear;
        PartStream.CopyFrom(FileStream, BytesToRead);
        PartStream.Position := 0;
        
        ETag := Resumable.UploadPart(FBucket, ARemoteKey, UploadId, PartNumber, PartStream);
        Parts.Add(TPair<Integer, string>.Create(PartNumber, ETag));
        
        Inc(PartNumber);
        Inc(Offset, BytesToRead);
      end;
      
      UploadResult := Resumable.CompleteMultipartUpload(FBucket, ARemoteKey, UploadId, Parts.ToArray);
      Result := UploadResult.Success;
    except
      // 异常时清理未完成的分片上传，避免孤兒分片占用存储
      if not UploadAborted then
      begin
        try
          Resumable.AbortMultipartUpload(FBucket, ARemoteKey, UploadId);
        except
          // 忽略 Abort 失败
        end;
      end;
      raise;
    end;
  finally
    Parts.Free;
    FileStream.Free;
    PartStream.Free;
  end;
end;

function TS3SyncProvider.DownloadFile(const ARemoteKey, ALocalPath: string): Boolean;
var
  Dir: string;
  DownloadResult: TCloudResult;
begin
  Dir := ExtractFilePath(ALocalPath);
  if (Dir <> '') and not DirectoryExists(Dir) then
    ForceDirectories(Dir);
    
  DownloadResult := FClient.DownloadToFile(FBucket, ARemoteKey, ALocalPath);
  Result := DownloadResult.Success;
end;

function TS3SyncProvider.DeleteLocalFile(const ALocalPath: string): Boolean;
begin
  Result := False;
  if FileExists(ALocalPath) then
  begin
    Result := System.SysUtils.DeleteFile(ALocalPath);
  end;
end;

function TS3SyncProvider.DeleteRemoteFile(const ARemoteKey: string): Boolean;
var
  DeleteResult: TCloudResult;
begin
  DeleteResult := FClient.DeleteObject(FBucket, ARemoteKey);
  Result := DeleteResult.Success;
end;

procedure TS3SyncProvider.ReportProgress(const ACurrentItem: string;
  AItemIndex, ATotalItems: Integer; ABytesTransferred, ATotalBytes: Int64);
var
  Cancel: Boolean;
begin
  Cancel := False;
  if Assigned(FOnProgress) then
    FOnProgress(ACurrentItem, AItemIndex, ATotalItems, ABytesTransferred, ATotalBytes, Cancel);
  if Cancel then
    SetCancelled(True);
end;

function TS3SyncProvider.Sync(const ALocalPath: string; const ARemotePrefix: string): TS3SyncResult;
var
  LocalFiles, RemoteFiles: TDictionary<string, TS3SyncItem>;
  SyncPlan: TS3SyncItemArray;
  Item: TS3SyncItem;
  I: Integer;
  StartTime: TDateTime;
  FailedList: TList<TS3SyncItem>;
begin
  Result := Default(TS3SyncResult);
  SetCancelled(False);
  FLocalPath := IncludeTrailingPathDelimiter(ALocalPath);
  FRemotePrefix := ARemotePrefix;
  
  StartTime := Now;
  FailedList := TList<TS3SyncItem>.Create;
  try
    // 扫描文件
    LocalFiles := ScanLocalFiles;
    try
      RemoteFiles := ScanRemoteFiles;
      try
        // 制定同步计划
        SyncPlan := PlanSync(LocalFiles, RemoteFiles);
        Result.TotalItems := Length(SyncPlan);
        
        // 执行同步
        for I := 0 to Length(SyncPlan) - 1 do
        begin
          if IsCancelled then
            Break;
            
          Item := SyncPlan[I];
          ReportProgress(Item.LocalPath, I + 1, Result.TotalItems, 0, 0);
          // 回调里取消（关闭窗口/吊销授权）必须在动这一项之前生效。
          if IsCancelled then
            Break;

          if ExecuteSyncItem(Item) then
          begin
            case Item.Action of
              ssaUpload:
                begin
                  Inc(Result.UploadedCount);
                  Inc(Result.TotalBytesTransferred, Item.LocalSize);
                end;
              ssaDownload:
                begin
                  Inc(Result.DownloadedCount);
                  Inc(Result.TotalBytesTransferred, Item.RemoteSize);
                end;
              ssaDeleteLocal:
                Inc(Result.DeletedLocalCount);
              ssaDeleteRemote:
                Inc(Result.DeletedRemoteCount);
              ssaSkip, ssaConflict:
                Inc(Result.SkippedCount);
            end;
          end
          else
          begin
            Inc(Result.FailedCount);
            FailedList.Add(Item);
          end;
          
          SyncPlan[I] := Item;
        end;
        
        Result.FailedItems := FailedList.ToArray;
        Result.Success := (Result.FailedCount = 0) and not IsCancelled;
        if IsCancelled then
          Result.ErrorMessage := 'Sync cancelled by user';
      finally
        RemoteFiles.Free;
      end;
    finally
      LocalFiles.Free;
    end;
  finally
    FailedList.Free;
    Result.ElapsedSeconds := (Now - StartTime) * 86400;
  end;
end;

function TS3SyncProvider.Preview(const ALocalPath: string; const ARemotePrefix: string): TS3SyncItemArray;
var
  LocalFiles, RemoteFiles: TDictionary<string, TS3SyncItem>;
begin
  SetCancelled(False);
  FLocalPath := IncludeTrailingPathDelimiter(ALocalPath);
  FRemotePrefix := ARemotePrefix;
  
  LocalFiles := ScanLocalFiles;
  try
    RemoteFiles := ScanRemoteFiles;
    try
      Result := PlanSync(LocalFiles, RemoteFiles);
    finally
      RemoteFiles.Free;
    end;
  finally
    LocalFiles.Free;
  end;
end;

procedure TS3SyncProvider.Cancel;
begin
  FLock.Enter;
  try
    FCancelled := True;
    FClient.Cancel;
  finally
    FLock.Leave;
  end;
end;

end.
