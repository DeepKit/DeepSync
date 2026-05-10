# UniUpdater - 通用程序更新工具 开发文�?
> 版本: 1.0  
> 日期: 2024-12-09  
> 技术栈: Delphi 12 + VCL + SQLite3

---

## 一、项目结�?
```
UniUpdater/
├── UniUpdater.dpr              # 主项目文�?├── UniUpdater.dproj            # 项目配置
�?├── src/
�?  ├── base/                   # DeepBase 基础�?�?  �?  ├── uLogger.pas         # 日志模块
�?  �?  ├── uConfig.pas         # 配置管理
�?  �?  ├── uHttpClient.pas     # HTTP 客户�?�?  �?  ├── uCrypto.pas         # 哈希/签名
�?  �?  └── uSQLiteDB.pas       # SQLite 封装
�?  �?�?  ├── core/                   # 核心业务�?�?  �?  ├── uUpdateManager.pas  # 更新管理�?�?  �?  ├── uVersionChecker.pas # 版本检测器
�?  �?  ├── uDownloader.pas     # 多源下载�?�?  �?  ├── uPackageInstaller.pas # 安装/解压
�?  �?  └── uAppRegistry.pas    # 应用注册�?�?  �?�?  └── forms/                  # UI 界面�?�?      ├── uMainForm.pas/.dfm  # 主界�?�?      ├── uDownloadForm.pas   # 下载进度
�?      └── uSettingsForm.pas   # 设置界面
�?├── data/
�?  ├── schema.sql              # 数据库建表脚�?�?  └── seed.sql                # 初始数据
�?├── config/
�?  ├── apps.json               # 应用配置模板
�?  └── settings.json           # 程序设置
�?├── res/                        # 资源文件
├── bin/                        # 编译输出
└── tests/                      # 测试
```

---

## 二、数据库设计 (SQLite)

### 2.1 建表脚本 `schema.sql`

```sql
-- 应用注册�?CREATE TABLE IF NOT EXISTS apps (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT UNIQUE NOT NULL,          -- 'DeepSync', 'syncthing'
    app_name TEXT NOT NULL,               -- '同步助手'
    description TEXT,
    current_version TEXT,                  -- '1.0.0'
    install_path TEXT,                     -- 安装路径
    exe_name TEXT,                         -- 'DeepSync.exe'
    auto_update INTEGER DEFAULT 0,
    check_interval INTEGER DEFAULT 86400,
    last_check_time INTEGER,
    file_pattern TEXT,                     -- 'DeepSync-{version}-win64.zip'
    extract_subdir TEXT,                   -- 压缩包内子目�?    created_at INTEGER DEFAULT (strftime('%s', 'now')),
    updated_at INTEGER DEFAULT (strftime('%s', 'now'))
);

-- 下载�?CREATE TABLE IF NOT EXISTS sources (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    source_type TEXT NOT NULL,             -- 'github', 'gitee', 'oss', 'http'
    owner TEXT,
    repo TEXT,
    base_url TEXT,
    priority INTEGER DEFAULT 0,
    enabled INTEGER DEFAULT 1,
    fail_count INTEGER DEFAULT 0,
    FOREIGN KEY (app_id) REFERENCES apps(app_id) ON DELETE CASCADE
);

-- 版本记录
CREATE TABLE IF NOT EXISTS versions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    version TEXT NOT NULL,
    release_date INTEGER,
    download_url TEXT,
    file_size INTEGER,
    sha256 TEXT,
    changelog TEXT,
    is_installed INTEGER DEFAULT 0,
    UNIQUE(app_id, version)
);

-- 下载任务
CREATE TABLE IF NOT EXISTS downloads (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    version TEXT NOT NULL,
    url TEXT NOT NULL,
    local_path TEXT,
    total_size INTEGER,
    downloaded_size INTEGER DEFAULT 0,
    status TEXT DEFAULT 'pending',         -- pending/downloading/paused/completed/failed
    error_msg TEXT,
    started_at INTEGER,
    completed_at INTEGER
);

-- 设置
CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY,
    value TEXT,
    updated_at INTEGER DEFAULT (strftime('%s', 'now'))
);

-- 索引
CREATE INDEX IF NOT EXISTS idx_sources_app ON sources(app_id);
CREATE INDEX IF NOT EXISTS idx_versions_app ON versions(app_id);
```

### 2.2 初始数据 `seed.sql`

```sql
-- 默认设置
INSERT OR REPLACE INTO settings (key, value) VALUES 
    ('check_on_startup', '1'),
    ('auto_download', '0'),
    ('minimize_to_tray', '1'),
    ('language', 'zh-CN');

-- DeepSync
INSERT OR REPLACE INTO apps (app_id, app_name, description, exe_name, file_pattern) 
VALUES ('DeepSync', 'DeepSync 同步助手', '基于 Syncthing 的文件同步工�?, 
        'DeepSync.exe', 'DeepSync-{version}-win64.zip');

INSERT OR REPLACE INTO sources (app_id, source_type, owner, repo, priority) VALUES 
    ('DeepSync', 'gitee', 'yourname', 'DeepSync', 20),
    ('DeepSync', 'github', 'yourname', 'DeepSync', 10);

-- Syncthing
INSERT OR REPLACE INTO apps (app_id, app_name, description, exe_name, file_pattern, extract_subdir) 
VALUES ('syncthing', 'Syncthing', '分布式文件同步工�?, 'syncthing.exe', 
        'syncthing-windows-amd64-v{version}.zip', 'syncthing-windows-amd64-v{version}');

INSERT OR REPLACE INTO sources (app_id, source_type, owner, repo, priority) 
VALUES ('syncthing', 'github', 'syncthing', 'syncthing', 10);
```

---

## 三、核心类设计

### 3.1 TVersionChecker - 版本检测器

```pascal
unit uVersionChecker;

interface

type
  TReleaseAsset = record
    Name: string;
    Size: Int64;
    DownloadURL: string;
  end;
  
  TReleaseInfo = record
    Version: string;        // '1.0.0'
    TagName: string;        // 'v1.0.0'
    Name: string;
    Body: string;           // 更新日志
    PublishedAt: TDateTime;
    IsPrerelease: Boolean;
    Assets: TArray<TReleaseAsset>;
    function FindAsset(const Pattern: string): TReleaseAsset;
  end;

  TVersionChecker = class
  public
    // GitHub API
    function GetGitHubLatestRelease(const Owner, Repo: string): TReleaseInfo;
    function GetGitHubReleases(const Owner, Repo: string): TArray<TReleaseInfo>;
    
    // Gitee API  
    function GetGiteeLatestRelease(const Owner, Repo: string): TReleaseInfo;
    
    // 版本比较
    class function CompareVersion(const V1, V2: string): Integer;
    class function IsNewerVersion(const Current, Latest: string): Boolean;
  end;
```

### 3.2 TMultiSourceDownloader - 多源下载�?
```pascal
unit uDownloader;

interface

type
  TDownloadStatus = (dsIdle, dsDownloading, dsPaused, dsCompleted, dsFailed);
  
  TDownloadSource = record
    URL: string;
    Priority: Integer;
    FailCount: Integer;
  end;
  
  TDownloadInfo = record
    TotalSize: Int64;
    DownloadedSize: Int64;
    Speed: Int64;           // bytes/s
    Progress: Integer;      // 0-100
    Status: TDownloadStatus;
  end;
  
  TProgressEvent = procedure(Sender: TObject; const Info: TDownloadInfo) of object;
  TCompleteEvent = procedure(Sender: TObject; Success: Boolean; const Error: string) of object;

  TMultiSourceDownloader = class
  public
    procedure AddSource(const URL: string; Priority: Integer = 0);
    procedure ClearSources;
    
    function Start(const LocalPath: string): Boolean;
    procedure Pause;
    procedure Resume;
    procedure Cancel;
    
    property Status: TDownloadStatus read FStatus;
    property OnProgress: TProgressEvent read FOnProgress write FOnProgress;
    property OnComplete: TCompleteEvent read FOnComplete write FOnComplete;
  end;
```

**功能要点:**
- 按优先级排序下载�?- 自动切换失败�?- 支持断点续传 (HTTP Range)
- 速度计算和预估剩余时�?
### 3.3 TUpdateManager - 更新管理�?
```pascal
unit uUpdateManager;

interface

type
  TAppInfo = record
    AppID: string;
    AppName: string;
    CurrentVersion: string;
    InstallPath: string;
    AutoUpdate: Boolean;
  end;
  
  TUpdateInfo = record
    AppID: string;
    CurrentVersion: string;
    LatestVersion: string;
    HasUpdate: Boolean;
    DownloadURL: string;
    FileSize: Int64;
    Changelog: string;
  end;

  TUpdateManager = class
  public
    constructor Create(const DBPath: string);
    
    // 应用管理
    procedure RegisterApp(const Info: TAppInfo);
    procedure UnregisterApp(const AppID: string);
    function GetAllApps: TArray<TAppInfo>;
    
    // 版本检�?    function CheckUpdate(const AppID: string): TUpdateInfo;
    function CheckAllUpdates: TArray<TUpdateInfo>;
    
    // 下载更新
    function DownloadUpdate(const AppID, Version: string): Boolean;
    
    // 安装更新
    function InstallUpdate(const AppID, ZipPath: string): Boolean;
    
    // 一键更�?    function DownloadAndInstall(const AppID: string): Boolean;
  end;
```

---

## 四、配置文�?
### 4.1 `config/apps.json`

```json
{
  "apps": [
    {
      "id": "DeepSync",
      "name": "DeepSync 同步助手",
      "exe": "DeepSync.exe",
      "filePattern": "DeepSync-{version}-win64.zip",
      "sources": [
        { "type": "gitee", "owner": "yourname", "repo": "DeepSync", "priority": 20 },
        { "type": "github", "owner": "yourname", "repo": "DeepSync", "priority": 10 }
      ]
    },
    {
      "id": "syncthing",
      "name": "Syncthing",
      "exe": "syncthing.exe",
      "filePattern": "syncthing-windows-amd64-v{version}.zip",
      "extractPath": "syncthing-windows-amd64-v{version}",
      "sources": [
        { "type": "github", "owner": "syncthing", "repo": "syncthing", "priority": 10 }
      ]
    }
  ]
}
```

### 4.2 `config/settings.json`

```json
{
  "general": {
    "language": "zh-CN",
    "checkOnStartup": true,
    "minimizeToTray": true
  },
  "download": {
    "path": "",
    "maxRetries": 3
  },
  "update": {
    "autoDownload": false,
    "autoInstall": false,
    "checkInterval": 86400
  }
}
```

---

## 五、界面设�?
### 5.1 主界�?
```
┌─────────────────────────────────────────────────────────�?�? UniUpdater - 程序更新管理                       [_][X] �?├─────────────────────────────────────────────────────────�?�? ┌───────────────────────────────────────────────────�? �?�? �?[图标] DeepSync 同步助手                          �? �?�? �?       当前: 1.0.0  �? 最�? 1.1.0  🟢 有更�?    �? �?�? �?       [检查更新] [下载] [安装目录]               �? �?�? └───────────────────────────────────────────────────�? �?�? ┌───────────────────────────────────────────────────�? �?�? �?[图标] Syncthing                                  �? �?�? �?       当前: 2.0.12  �?已是最�?                  �? �?�? �?       [检查更新] [重新下载] [安装目录]           �? �?�? └───────────────────────────────────────────────────�? �?├─────────────────────────────────────────────────────────�?�? [+ 添加]  [全部检查]                        [设置]     �?└─────────────────────────────────────────────────────────�?```

### 5.2 下载进度

```
┌─────────────────────────────────────────────────────────�?�? 正在下载                                               �?├─────────────────────────────────────────────────────────�?�? DeepSync-1.1.0-win64.zip                              �?�? ████████████████░░░░░░░░  68%                         �?�? 已下�? 15.2 MB / 22.4 MB    速度: 2.3 MB/s           �?�? 下载�? Gitee                                          �?�?                   [暂停]  [取消]                        �?└─────────────────────────────────────────────────────────�?```

---

## 六、API 参�?
### GitHub Releases API
```
GET https://api.github.com/repos/{owner}/{repo}/releases/latest
GET https://api.github.com/repos/{owner}/{repo}/releases
```

响应示例:
```json
{
  "tag_name": "v1.0.0",
  "name": "Release 1.0.0",
  "body": "更新日志...",
  "prerelease": false,
  "published_at": "2024-12-09T00:00:00Z",
  "assets": [
    {
      "name": "DeepSync-1.0.0-win64.zip",
      "size": 23456789,
      "browser_download_url": "https://github.com/.../DeepSync-1.0.0-win64.zip"
    }
  ]
}
```

### Gitee Releases API
```
GET https://gitee.com/api/v5/repos/{owner}/{repo}/releases/latest
```

---

## 七、开发计�?
| 阶段 | 任务 | 预计工时 |
|------|------|----------|
| P1 | 项目框架 + SQLite 数据�?| 2h |
| P2 | TDownloader 多源下载�?| 3h |
| P3 | TVersionChecker GitHub/Gitee API | 2h |
| P4 | TUpdateManager 核心逻辑 | 2h |
| P5 | VCL 主界�?| 2h |
| P6 | 下载进度界面 | 1h |
| P7 | 设置界面 + 托盘 | 1h |
| P8 | 测试打包 | 1h |
| **合计** | | **14h** |

---

## 八、已有资�?
| 资源 | 路径 |
|------|------|
| Syncthing v2.0.12 | `D:\_Progs\02Business\DeepSync\dist\syncthing-windows-amd64-v2.0.12.zip` |
| 规范文档 | `C:\Users\Administrator\.factory\specs\2025-12-09-uniupdater.md` |

---

## 九、与 DeepSync 集成

```pascal
uses uUpdateManager;

procedure TMainForm.CheckSyncthingUpdate;
var
  Manager: TUpdateManager;
  Info: TUpdateInfo;
begin
  Manager := TUpdateManager.Create('updater.db');
  try
    Info := Manager.CheckUpdate('syncthing');
    if Info.HasUpdate then
    begin
      if MessageDlg(Format('Syncthing 有新版本 %s，是否更新？', [Info.LatestVersion]),
                    mtConfirmation, [mbYes, mbNo], 0) = mrYes then
        Manager.DownloadAndInstall('syncthing');
    end;
  finally
    Manager.Free;
  end;
end;
```

---

*文档结束*
