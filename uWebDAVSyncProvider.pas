unit uWebDAVSyncProvider;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils,
  System.Generics.Collections, Winapi.Windows,
  uWebDAVClient, uLogger, uExceptionHandler, uAppConfig;

type
  /// <summary>WebDAV 文件信息（用于同步比较）</summary>
  TWebDAVFileInfo = record
    RelativePath: string;    // 相对路径
    RemotePath: string;      // 完整远程路径
    IsDirectory: Boolean;
    Size: Int64;
    LastModified: TDateTime;
    ETag: string;
  end;

  TWebDAVFileArray = TArray<TWebDAVFileInfo>;

  /// <summary>同步操作类型</summary>
  TWebDAVSyncOperation = (
    wsoUpload,      // 上传到 WebDAV
    wsoDownload,    // 从 WebDAV 下载
    wsoDeleteLocal, // 删除本地文件
    wsoDeleteRemote,// 删除远程文件
    wsoMkdir        // 创建目录
  );

  /// <summary>同步操作项</summary>
  TWebDAVSyncItem = record
    Operation: TWebDAVSyncOperation;
    LocalPath: string;
    RemotePath: string;
    RelativePath: string;
    Size: Int64;
  end;

  TWebDAVSyncItemArray = TArray<TWebDAVSyncItem>;

  /// <summary>同步进度回调</summary>
  TWebDAVSyncProgressEvent = reference to procedure(
    const CurrentFile: string;
    FilesProcessed, TotalFiles: Integer;
    BytesTransferred, TotalBytes: Int64;
    var Cancel: Boolean);

  /// <summary>同步结果</summary>
  TWebDAVSyncResult = record
    Success: Boolean;
    FilesUploaded: Integer;
    FilesDownloaded: Integer;
    FilesDeleted: Integer;
    DirectoriesCreated: Integer;
    BytesTransferred: Int64;
    ErrorCount: Integer;
    ErrorMessage: string;
    ElapsedMs: Int64;
  end;

  /// <summary>WebDAV 同步提供者</summary>
  TWebDAVSyncProvider = class
  private
    FClient: TWebDAVClient;
    FConfig: TWebDAVConfig;
    FLocalBasePath: string;
    FRemoteBasePath: string;
    FOnProgress: TWebDAVSyncProgressEvent;
    FCancelled: Boolean;
    FIgnorePatterns: TArray<string>;

    function ShouldIgnore(const APath: string): Boolean;
    function GetLocalFiles(const ABasePath: string): TWebDAVFileArray;
    function GetRemoteFiles(const ABasePath: string): TWebDAVFileArray;
    function CompareFiles(const LocalFiles, RemoteFiles: TWebDAVFileArray;
      SourceToTarget: Boolean): TWebDAVSyncItemArray;
    function NeedsSync(const ALocalFile: TWebDAVFileInfo;
      const ARemoteFile: TWebDAVFileInfo): Boolean;
    procedure EnumerateLocalFiles(const APath, ABasePath: string;
      var Files: TList<TWebDAVFileInfo>);
    procedure EnumerateRemoteFiles(const APath, ABasePath: string;
      var Files: TList<TWebDAVFileInfo>);
  public
    constructor Create(const AConfig: TWebDAVConfig);
    destructor Destroy; override;

    /// <summary>测试 WebDAV 连接</summary>
    function TestConnection: Boolean;

    /// <summary>列出远程目录</summary>
    function ListRemoteDirectory(const APath: string): TWebDAVResourceArray;

    /// <summary>同步本地到远程（上传）</summary>
    function SyncLocalToRemote(const ALocalPath, ARemotePath: string): TWebDAVSyncResult;

    /// <summary>同步远程到本地（下载）</summary>
    function SyncRemoteToLocal(const ARemotePath, ALocalPath: string): TWebDAVSyncResult;

    /// <summary>双向同步</summary>
    function SyncBidirectional(const ALocalPath, ARemotePath: string): TWebDAVSyncResult;

    /// <summary>计算同步计划（不执行）</summary>
    function PlanSync(const ALocalPath, ARemotePath: string;
      SourceToTarget: Boolean): TWebDAVSyncItemArray;

    /// <summary>执行同步计划</summary>
    function ExecuteSyncPlan(const APlan: TWebDAVSyncItemArray): TWebDAVSyncResult;

    /// <summary>上传单个文件</summary>
    function UploadFile(const ALocalPath, ARemotePath: string): Boolean;

    /// <summary>下载单个文件</summary>
    function DownloadFile(const ARemotePath, ALocalPath: string): Boolean;

    /// <summary>取消同步</summary>
    procedure Cancel;

    /// <summary>重置状态</summary>
    procedure Reset;

    property Config: TWebDAVConfig read FConfig;
    property Client: TWebDAVClient read FClient;
    property OnProgress: TWebDAVSyncProgressEvent read FOnProgress write FOnProgress;
    property Cancelled: Boolean read FCancelled;
    property IgnorePatterns: TArray<string> read FIgnorePatterns write FIgnorePatterns;
  end;

/// <summary>创建 WebDAV 配置</summary>
function CreateWebDAVConfig(const AURL, AUsername, APassword: string): TWebDAVConfig;

implementation

uses
  System.Masks;

{ Helper }

function CreateWebDAVConfig(const AURL, AUsername, APassword: string): TWebDAVConfig;
begin
  Result := TWebDAVConfig.Default;
  Result.BaseURL := ExtractWebDAVBaseURL(AURL);
  Result.Username := AUsername;
  Result.Password := APassword;
end;

{ TWebDAVSyncProvider }

constructor TWebDAVSyncProvider.Create(const AConfig: TWebDAVConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FClient := TWebDAVClient.Create(AConfig);
  FCancelled := False;
  SetLength(FIgnorePatterns, 0);
end;

destructor TWebDAVSyncProvider.Destroy;
begin
  FClient.Free;
  inherited;
end;

function TWebDAVSyncProvider.ShouldIgnore(const APath: string): Boolean;
var
  Pattern: string;
  FileName: string;
begin
  Result := False;
  if Length(FIgnorePatterns) = 0 then Exit;

  FileName := ExtractFileName(APath);
  for Pattern in FIgnorePatterns do
  begin
    if MatchesMask(FileName, Pattern) then
      Exit(True);
  end;
end;

function TWebDAVSyncProvider.TestConnection: Boolean;
var
  ConnResult: TWebDAVResult;
begin
  ConnResult := FClient.TestConnection;
  Result := ConnResult.Success;
  if Result then
    Logger.LogInfo('WebDAVSyncProvider', 'Connection test successful')
  else
    Logger.LogWarning('WebDAVSyncProvider', 'Connection test failed: ' + ConnResult.ErrorMessage);
end;

function TWebDAVSyncProvider.ListRemoteDirectory(const APath: string): TWebDAVResourceArray;
begin
  Result := FClient.ListDirectory(APath);
end;

function TWebDAVSyncProvider.GetLocalFiles(const ABasePath: string): TWebDAVFileArray;
var
  Files: TList<TWebDAVFileInfo>;
begin
  Files := TList<TWebDAVFileInfo>.Create;
  try
    EnumerateLocalFiles(ABasePath, ABasePath, Files);
    Result := Files.ToArray;
  finally
    Files.Free;
  end;
end;

procedure TWebDAVSyncProvider.EnumerateLocalFiles(const APath, ABasePath: string;
  var Files: TList<TWebDAVFileInfo>);
var
  SearchRec: TSearchRec;
  FullPath, RelPath: string;
  FileInfo: TWebDAVFileInfo;
begin
  if FCancelled then Exit;
  if not DirectoryExists(APath) then Exit;

  if FindFirst(TPath.Combine(APath, '*'), faAnyFile, SearchRec) = 0 then
  begin
    try
      repeat
        if (SearchRec.Name = '.') or (SearchRec.Name = '..') then Continue;

        FullPath := TPath.Combine(APath, SearchRec.Name);

        // 计算相对路径
        RelPath := FullPath;
        if RelPath.StartsWith(ABasePath, True) then
        begin
          RelPath := RelPath.Substring(Length(ABasePath));
          if (Length(RelPath) > 0) and ((RelPath[1] = '\') or (RelPath[1] = '/')) then
            RelPath := RelPath.Substring(1);
        end;

        // 跳过忽略的文件
        if ShouldIgnore(RelPath) then Continue;

        // 跳过回收站目录
        if RelPath.Contains('.syncLocal_recycle') then Continue;

        if (SearchRec.Attr and faDirectory) <> 0 then
        begin
          // 目录
          FileInfo.RelativePath := RelPath;
          FileInfo.RemotePath := '';
          FileInfo.IsDirectory := True;
          FileInfo.Size := 0;
          FileInfo.LastModified := SearchRec.TimeStamp;
          FileInfo.ETag := '';
          Files.Add(FileInfo);

          // 递归
          EnumerateLocalFiles(FullPath, ABasePath, Files);
        end
        else
        begin
          // 文件
          FileInfo.RelativePath := RelPath;
          FileInfo.RemotePath := '';
          FileInfo.IsDirectory := False;
          FileInfo.Size := SearchRec.Size;
          FileInfo.LastModified := SearchRec.TimeStamp;
          FileInfo.ETag := '';
          Files.Add(FileInfo);
        end;
      until FindNext(SearchRec) <> 0;
    finally
      System.SysUtils.FindClose(SearchRec);
    end;
  end;
end;

function TWebDAVSyncProvider.GetRemoteFiles(const ABasePath: string): TWebDAVFileArray;
var
  Files: TList<TWebDAVFileInfo>;
begin
  Files := TList<TWebDAVFileInfo>.Create;
  try
    EnumerateRemoteFiles(ABasePath, ABasePath, Files);
    Result := Files.ToArray;
  finally
    Files.Free;
  end;
end;

procedure TWebDAVSyncProvider.EnumerateRemoteFiles(const APath, ABasePath: string;
  var Files: TList<TWebDAVFileInfo>);
var
  Resources: TWebDAVResourceArray;
  Resource: TWebDAVResource;
  RelPath: string;
  FileInfo: TWebDAVFileInfo;
begin
  if FCancelled then Exit;

  Resources := FClient.ListDirectory(APath, 1);
  for Resource in Resources do
  begin
    // 跳过根目录自身
    if Resource.Href = APath then Continue;
    if Resource.Href = APath + '/' then Continue;

    // 计算相对路径
    RelPath := Resource.Href;
    if RelPath.StartsWith(ABasePath, True) then
    begin
      RelPath := RelPath.Substring(Length(ABasePath));
      if (Length(RelPath) > 0) and ((RelPath[1] = '\') or (RelPath[1] = '/')) then
        RelPath := RelPath.Substring(1);
    end;
    RelPath := ExcludeTrailingPathDelimiter(RelPath);

    // 跳过忽略的文件
    if ShouldIgnore(RelPath) then Continue;

    FileInfo.RelativePath := RelPath;
    FileInfo.RemotePath := Resource.Href;
    FileInfo.IsDirectory := Resource.IsCollection;
    FileInfo.Size := Resource.ContentLength;
    FileInfo.LastModified := Resource.LastModified;
    FileInfo.ETag := Resource.ETag;
    Files.Add(FileInfo);

    // 递归枚举子目录
    if Resource.IsCollection then
      EnumerateRemoteFiles(Resource.Href, ABasePath, Files);
  end;
end;

function TWebDAVSyncProvider.NeedsSync(const ALocalFile, ARemoteFile: TWebDAVFileInfo): Boolean;
begin
  // 目录不需要比较内容
  if ALocalFile.IsDirectory or ARemoteFile.IsDirectory then
    Exit(False);

  // 大小不同
  if ALocalFile.Size <> ARemoteFile.Size then
    Exit(True);

  // 时间戳比较（允许 2 秒误差）
  Result := Abs(SecondsBetween(ALocalFile.LastModified, ARemoteFile.LastModified)) > 2;
end;

function TWebDAVSyncProvider.CompareFiles(const LocalFiles, RemoteFiles: TWebDAVFileArray;
  SourceToTarget: Boolean): TWebDAVSyncItemArray;
var
  LocalDict, RemoteDict: TDictionary<string, TWebDAVFileInfo>;
  LocalFile, RemoteFile: TWebDAVFileInfo;
  Items: TList<TWebDAVSyncItem>;
  Item: TWebDAVSyncItem;
  RelPath: string;
begin
  Items := TList<TWebDAVSyncItem>.Create;
  LocalDict := TDictionary<string, TWebDAVFileInfo>.Create;
  RemoteDict := TDictionary<string, TWebDAVFileInfo>.Create;
  try
    // 建立索引
    for LocalFile in LocalFiles do
      LocalDict.AddOrSetValue(LocalFile.RelativePath.ToLower, LocalFile);
    for RemoteFile in RemoteFiles do
      RemoteDict.AddOrSetValue(RemoteFile.RelativePath.ToLower, RemoteFile);

    if SourceToTarget then
    begin
      // 本地 → 远程
      // 1. 本地有，远程没有 → 上传
      // 2. 本地有，远程有但不同 → 上传
      // 3. 本地没有，远程有 → 删除远程
      for LocalFile in LocalFiles do
      begin
        RelPath := LocalFile.RelativePath.ToLower;
        if LocalFile.IsDirectory then
        begin
          if not RemoteDict.ContainsKey(RelPath) then
          begin
            Item.Operation := wsoMkdir;
            Item.LocalPath := '';
            Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
            Item.RelativePath := LocalFile.RelativePath;
            Item.Size := 0;
            Items.Add(Item);
          end;
        end
        else
        begin
          if not RemoteDict.TryGetValue(RelPath, RemoteFile) then
          begin
            // 上传新文件
            Item.Operation := wsoUpload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
            Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
            Item.RelativePath := LocalFile.RelativePath;
            Item.Size := LocalFile.Size;
            Items.Add(Item);
          end
          else if NeedsSync(LocalFile, RemoteFile) and (LocalFile.LastModified > RemoteFile.LastModified) then
          begin
            // 更新文件
            Item.Operation := wsoUpload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
            Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
            Item.RelativePath := LocalFile.RelativePath;
            Item.Size := LocalFile.Size;
            Items.Add(Item);
          end;
        end;
      end;

      // 远程有但本地没有 → 删除远程
      for RemoteFile in RemoteFiles do
      begin
        RelPath := RemoteFile.RelativePath.ToLower;
        if not LocalDict.ContainsKey(RelPath) then
        begin
          Item.Operation := wsoDeleteRemote;
          Item.LocalPath := '';
          Item.RemotePath := RemoteFile.RemotePath;
          Item.RelativePath := RemoteFile.RelativePath;
          Item.Size := 0;
          Items.Add(Item);
        end;
      end;
    end
    else
    begin
      // 远程 → 本地
      // 1. 远程有，本地没有 → 下载
      // 2. 远程有，本地有但不同 → 下载
      // 3. 远程没有，本地有 → 删除本地
      for RemoteFile in RemoteFiles do
      begin
        RelPath := RemoteFile.RelativePath.ToLower;
        if RemoteFile.IsDirectory then
        begin
          if not LocalDict.ContainsKey(RelPath) then
          begin
            Item.Operation := wsoMkdir;
            Item.LocalPath := TPath.Combine(FLocalBasePath, RemoteFile.RelativePath);
            Item.RemotePath := '';
            Item.RelativePath := RemoteFile.RelativePath;
            Item.Size := 0;
            Items.Add(Item);
          end;
        end
        else
        begin
          if not LocalDict.TryGetValue(RelPath, LocalFile) then
          begin
            // 下载新文件
            Item.Operation := wsoDownload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, RemoteFile.RelativePath);
            Item.RemotePath := RemoteFile.RemotePath;
            Item.RelativePath := RemoteFile.RelativePath;
            Item.Size := RemoteFile.Size;
            Items.Add(Item);
          end
          else if NeedsSync(LocalFile, RemoteFile) and (RemoteFile.LastModified > LocalFile.LastModified) then
          begin
            // 更新文件
            Item.Operation := wsoDownload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, RemoteFile.RelativePath);
            Item.RemotePath := RemoteFile.RemotePath;
            Item.RelativePath := RemoteFile.RelativePath;
            Item.Size := RemoteFile.Size;
            Items.Add(Item);
          end;
        end;
      end;

      // 本地有但远程没有 → 删除本地
      for LocalFile in LocalFiles do
      begin
        RelPath := LocalFile.RelativePath.ToLower;
        if not RemoteDict.ContainsKey(RelPath) then
        begin
          Item.Operation := wsoDeleteLocal;
          Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
          Item.RemotePath := '';
          Item.RelativePath := LocalFile.RelativePath;
          Item.Size := 0;
          Items.Add(Item);
        end;
      end;
    end;

    Result := Items.ToArray;
  finally
    Items.Free;
    LocalDict.Free;
    RemoteDict.Free;
  end;
end;

function TWebDAVSyncProvider.PlanSync(const ALocalPath, ARemotePath: string;
  SourceToTarget: Boolean): TWebDAVSyncItemArray;
var
  LocalFiles, RemoteFiles: TWebDAVFileArray;
begin
  FLocalBasePath := ExcludeTrailingPathDelimiter(ALocalPath);
  FRemoteBasePath := ExcludeTrailingPathDelimiter(ARemotePath);

  Logger.LogInfo('WebDAVSyncProvider', Format('Planning sync: %s <-> %s', [ALocalPath, ARemotePath]));

  LocalFiles := GetLocalFiles(ALocalPath);
  RemoteFiles := GetRemoteFiles(ARemotePath);

  Logger.LogInfo('WebDAVSyncProvider', Format('Found %d local files, %d remote files',
    [Length(LocalFiles), Length(RemoteFiles)]));

  Result := CompareFiles(LocalFiles, RemoteFiles, SourceToTarget);

  Logger.LogInfo('WebDAVSyncProvider', Format('Planned %d sync operations', [Length(Result)]));
end;

function TWebDAVSyncProvider.ExecuteSyncPlan(const APlan: TWebDAVSyncItemArray): TWebDAVSyncResult;
var
  Item: TWebDAVSyncItem;
  I: Integer;
  Cancel: Boolean;
  StartTick: UInt64;
  OpResult: TWebDAVResult;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Success := True;
  Cancel := False;
  StartTick := GetTickCount64;

  Logger.LogInfo('WebDAVSyncProvider', Format('Executing sync plan with %d operations', [Length(APlan)]));

  for I := 0 to High(APlan) do
  begin
    if FCancelled then
    begin
      Result.ErrorMessage := 'Cancelled';
      Result.Success := False;
      Break;
    end;

    Item := APlan[I];

    // 进度回调
    if Assigned(FOnProgress) then
    begin
      FOnProgress(Item.RelativePath, I + 1, Length(APlan),
        Result.BytesTransferred, Result.BytesTransferred + Item.Size, Cancel);
      if Cancel then
      begin
        FCancelled := True;
        Result.ErrorMessage := 'Cancelled';
        Result.Success := False;
        Break;
      end;
    end;

    try
      case Item.Operation of
        wsoUpload:
        begin
          // 使用可恢复的上传方法
          if FConfig.EnableResume then
            OpResult := FClient.UploadFileResumable(Item.LocalPath, Item.RemotePath)
          else
            OpResult := FClient.UploadFile(Item.LocalPath, Item.RemotePath);
          if OpResult.Success then
          begin
            Inc(Result.FilesUploaded);
            Inc(Result.BytesTransferred, Item.Size);
          end
          else
          begin
            Inc(Result.ErrorCount);
            Logger.LogWarning('WebDAVSyncProvider', 'Upload failed: ' + Item.RelativePath);
          end;
        end;

        wsoDownload:
        begin
          // 使用可恢复的下载方法
          if FConfig.EnableResume then
            OpResult := FClient.DownloadFileResumable(Item.RemotePath, Item.LocalPath)
          else
            OpResult := FClient.DownloadFile(Item.RemotePath, Item.LocalPath);
          if OpResult.Success then
          begin
            Inc(Result.FilesDownloaded);
            Inc(Result.BytesTransferred, Item.Size);
          end
          else
          begin
            Inc(Result.ErrorCount);
            Logger.LogWarning('WebDAVSyncProvider', 'Download failed: ' + Item.RelativePath);
          end;
        end;

        wsoDeleteLocal:
        begin
          if FileExists(Item.LocalPath) then
            System.SysUtils.DeleteFile(Item.LocalPath)
          else if DirectoryExists(Item.LocalPath) then
            RemoveDir(Item.LocalPath);
          Inc(Result.FilesDeleted);
        end;

        wsoDeleteRemote:
        begin
          OpResult := FClient.Delete(Item.RemotePath);
          if OpResult.Success then
            Inc(Result.FilesDeleted)
          else
            Inc(Result.ErrorCount);
        end;

        wsoMkdir:
        begin
          if Item.LocalPath <> '' then
          begin
            if not DirectoryExists(Item.LocalPath) then
              ForceDirectories(Item.LocalPath);
          end
          else if Item.RemotePath <> '' then
          begin
            OpResult := FClient.CreateDirectory(Item.RemotePath);
            if not OpResult.Success then
              Inc(Result.ErrorCount);
          end;
          Inc(Result.DirectoriesCreated);
        end;
      end;
    except
      on E: Exception do
      begin
        Inc(Result.ErrorCount);
        ExceptionHandler.Handle(E, 'WebDAVSyncProvider.ExecuteSyncPlan:' + Item.RelativePath);
      end;
    end;
  end;

  Result.ElapsedMs := GetTickCount64 - StartTick;

  if Result.ErrorCount > 0 then
    Result.Success := False;

  Logger.LogInfo('WebDAVSyncProvider', Format(
    'Sync completed: %d uploaded, %d downloaded, %d deleted, %d errors, %d ms',
    [Result.FilesUploaded, Result.FilesDownloaded, Result.FilesDeleted,
     Result.ErrorCount, Result.ElapsedMs]));
end;

function TWebDAVSyncProvider.SyncLocalToRemote(const ALocalPath, ARemotePath: string): TWebDAVSyncResult;
var
  Plan: TWebDAVSyncItemArray;
begin
  Plan := PlanSync(ALocalPath, ARemotePath, True);
  Result := ExecuteSyncPlan(Plan);
end;

function TWebDAVSyncProvider.SyncRemoteToLocal(const ARemotePath, ALocalPath: string): TWebDAVSyncResult;
var
  Plan: TWebDAVSyncItemArray;
begin
  Plan := PlanSync(ALocalPath, ARemotePath, False);
  Result := ExecuteSyncPlan(Plan);
end;

function TWebDAVSyncProvider.SyncBidirectional(const ALocalPath, ARemotePath: string): TWebDAVSyncResult;
var
  LocalFiles, RemoteFiles: TWebDAVFileArray;
  LocalDict, RemoteDict: TDictionary<string, TWebDAVFileInfo>;
  LocalFile, RemoteFile: TWebDAVFileInfo;
  Items: TList<TWebDAVSyncItem>;
  Item: TWebDAVSyncItem;
  RelPath: string;
  Plan: TWebDAVSyncItemArray;
begin
  FLocalBasePath := ExcludeTrailingPathDelimiter(ALocalPath);
  FRemoteBasePath := ExcludeTrailingPathDelimiter(ARemotePath);

  Logger.LogInfo('WebDAVSyncProvider', Format('Bidirectional sync: %s <-> %s', [ALocalPath, ARemotePath]));

  LocalFiles := GetLocalFiles(ALocalPath);
  RemoteFiles := GetRemoteFiles(ARemotePath);

  Items := TList<TWebDAVSyncItem>.Create;
  LocalDict := TDictionary<string, TWebDAVFileInfo>.Create;
  RemoteDict := TDictionary<string, TWebDAVFileInfo>.Create;
  try
    // 建立索引
    for LocalFile in LocalFiles do
      LocalDict.AddOrSetValue(LocalFile.RelativePath.ToLower, LocalFile);
    for RemoteFile in RemoteFiles do
      RemoteDict.AddOrSetValue(RemoteFile.RelativePath.ToLower, RemoteFile);

    // 处理本地文件
    for LocalFile in LocalFiles do
    begin
      RelPath := LocalFile.RelativePath.ToLower;
      if LocalFile.IsDirectory then
      begin
        if not RemoteDict.ContainsKey(RelPath) then
        begin
          Item.Operation := wsoMkdir;
          Item.LocalPath := '';
          Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
          Item.RelativePath := LocalFile.RelativePath;
          Item.Size := 0;
          Items.Add(Item);
        end;
      end
      else
      begin
        if not RemoteDict.TryGetValue(RelPath, RemoteFile) then
        begin
          // 本地有远程没有 → 上传
          Item.Operation := wsoUpload;
          Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
          Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
          Item.RelativePath := LocalFile.RelativePath;
          Item.Size := LocalFile.Size;
          Items.Add(Item);
        end
        else if NeedsSync(LocalFile, RemoteFile) then
        begin
          // 双向同步：较新的覆盖较旧的
          if LocalFile.LastModified > RemoteFile.LastModified then
          begin
            Item.Operation := wsoUpload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
            Item.RemotePath := FRemoteBasePath + '/' + LocalFile.RelativePath;
          end
          else
          begin
            Item.Operation := wsoDownload;
            Item.LocalPath := TPath.Combine(FLocalBasePath, LocalFile.RelativePath);
            Item.RemotePath := RemoteFile.RemotePath;
          end;
          Item.RelativePath := LocalFile.RelativePath;
          Item.Size := LocalFile.Size;
          Items.Add(Item);
        end;
      end;
    end;

    // 处理远程文件（只处理本地没有的）
    for RemoteFile in RemoteFiles do
    begin
      RelPath := RemoteFile.RelativePath.ToLower;
      if not LocalDict.ContainsKey(RelPath) then
      begin
        if RemoteFile.IsDirectory then
        begin
          Item.Operation := wsoMkdir;
          Item.LocalPath := TPath.Combine(FLocalBasePath, RemoteFile.RelativePath);
          Item.RemotePath := '';
        end
        else
        begin
          // 远程有本地没有 → 下载
          Item.Operation := wsoDownload;
          Item.LocalPath := TPath.Combine(FLocalBasePath, RemoteFile.RelativePath);
          Item.RemotePath := RemoteFile.RemotePath;
        end;
        Item.RelativePath := RemoteFile.RelativePath;
        Item.Size := RemoteFile.Size;
        Items.Add(Item);
      end;
    end;

    Plan := Items.ToArray;
  finally
    Items.Free;
    LocalDict.Free;
    RemoteDict.Free;
  end;

  Result := ExecuteSyncPlan(Plan);
end;

function TWebDAVSyncProvider.UploadFile(const ALocalPath, ARemotePath: string): Boolean;
var
  OpResult: TWebDAVResult;
begin
  OpResult := FClient.UploadFile(ALocalPath, ARemotePath);
  Result := OpResult.Success;
end;

function TWebDAVSyncProvider.DownloadFile(const ARemotePath, ALocalPath: string): Boolean;
var
  OpResult: TWebDAVResult;
begin
  OpResult := FClient.DownloadFile(ARemotePath, ALocalPath);
  Result := OpResult.Success;
end;

procedure TWebDAVSyncProvider.Cancel;
begin
  FCancelled := True;
  FClient.Cancel;
end;

procedure TWebDAVSyncProvider.Reset;
begin
  FCancelled := False;
  FClient.Reset;
end;

end.
