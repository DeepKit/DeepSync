unit uTaskContracts;

{
  任务数据契约层 (WO-20260922-0276)

  职责:
    1. 承载三个任务数据契约: 本地/远程/云
    2. 供 forms 层表单、core 层 TaskManager/SyncEngine、agents 层 IPC 共用
    3. 使 core/agent 单元无需 uses FMX 表单单元即可引用契约类型

  约束 (契约 RZC-20260923-0276):
    - 本单元只依赖 RTL 与 core 契约单元, 禁止依赖任何 FMX 表单单元
    - 字段名与类型必须与下沉前完全一致, 保证 DB/JSON 序列化兼容
}

interface

uses
  System.SysUtils,
  uCloudStorageInterface;

type
  // WO-002 R4: conflict descriptors live in the core contract layer so that
  // uTaskManager / headless Agent no longer need to use any FMX form unit.
  TConflictResolution = (crKeepSource, crKeepTarget, crKeepBoth, crSkip);

  TConflictInfo = record
    SourcePath: string;
    TargetPath: string;
    SourceSize: Int64;
    TargetSize: Int64;
    SourceTime: TDateTime;
    TargetTime: TDateTime;
  end;

  TLocalTaskData = record
    TaskName: string;
    SourcePath: string;
    TargetPath: string;
    SyncMode: Integer;      // 0=手动, 1=实时
    SyncDirection: Integer; // 0=单向备份, 1=单向反向, 2=双向同步
    FileCategory: Integer;  // 0=自定义, 1=图片, 2=音乐, 3=视频, 4=文档, 5=代码
    Enabled: Boolean;
    FilterRules: string;      // 用户自定义排除规则 (分号/换行分隔)
    UseDefaultExcludes: Boolean; // 是否启用出厂排除规则集 (默认 True)
  end;

  TRemoteTaskData = record
    FolderID: string;
    FolderLabel: string;
    LocalPath: string;
    SyncType: Integer;        // 0=发送与接收, 1=仅发送, 2=仅接收
    VersioningMode: Integer;  // 0=无, 1=简单, 2=带时间戳
    DeviceIDs: TArray<string>;
    Enabled: Boolean;
  end;

  TCloudTaskDirection = (ctdUpload, ctdDownload, ctdTwoWay);

  /// <summary>双向同步冲突策略</summary>
  TCloudConflictStrategy = (
    ccsLocalPriority,    // 本地优先：冲突时保留本地文件
    ccsRemotePriority,   // 远程优先：冲突时保留远程文件
    ccsNewerWins,        // 新版本优先：保留修改时间较新的文件
    ccsSkip,             // 跳过：不处理冲突文件
    ccsManual            // 手动选择：弹窗让用户选择
  );

  TCloudTaskData = record
    TaskName: string;
    StorageType: TCloudStorageType; // cstS3 / cstAliyunDrive 先期支持两类
    LocalPath: string;
    RemoteBucketOrDrive: string;    // S3: Bucket；AliyunDrive: DriveId
    RemotePath: string;             // 远程路径/前缀
    RemoteFolderId: string;         // AliyunDrive: file_id of remote folder
    Direction: TCloudTaskDirection;
    ConflictStrategy: TCloudConflictStrategy;  // 双向同步冲突策略
    Enabled: Boolean;
    // Authentication (AliyunDrive)
    DomainId: string;
    ClientId: string;
    AccessToken: string;
    RefreshToken: string;
    TokenExpiresAt: TDateTime;
    // Authentication (S3)
    S3AccessKey: string;
    S3SecretKey: string;
    S3Endpoint: string;
    S3Region: string;
    // Authentication (WebDAV)
    WebDAVUrl: string;              // 服务器基础地址，如 http://192.168.1.10:5005/dav
    WebDAVUsername: string;
    WebDAVPassword: string;
    // Authentication (OneDrive)
    OneDriveClientId: string;
    OneDriveRedirectUri: string;
    // Authentication (Google Drive)
    GoogleDriveClientSecret: string;
    GoogleDriveRedirectUri: string;
    // Authentication (BaiduPan)
    BaiduPanAppKey: string;
    BaiduPanSecretKey: string;
    BaiduPanRemotePath: string;
    // WO-002 R2 返工：IPC/快照不再传明文密钥，改用"是否已存有密钥"标志。
    // 编辑已有任务时 UI 据此允许密钥框留空（= 保持原密钥），提交时省略该键，
    // Agent 侧 ParseCloudTaskData 见到键缺失就保留已存值，绝不用空串覆盖。
    HasAccessToken: Boolean;
    HasRefreshToken: Boolean;
    HasS3AccessKey: Boolean;
    HasS3SecretKey: Boolean;
    HasWebDAVPassword: Boolean;
    HasGoogleDriveClientSecret: Boolean;
    HasBaiduPanSecretKey: Boolean;
  end;

implementation

end.
