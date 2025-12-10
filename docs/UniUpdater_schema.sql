-- UniUpdater 数据库架构
-- SQLite 3
-- 使用方法: sqlite3 updater.db < schema.sql

PRAGMA foreign_keys = ON;

-- 应用注册表
CREATE TABLE IF NOT EXISTS apps (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT UNIQUE NOT NULL,          -- 唯一标识: 'omnisync', 'syncthing'
    app_name TEXT NOT NULL,               -- 显示名称: 'OmniSync 同步助手'
    description TEXT,                      -- 描述
    current_version TEXT,                  -- 当前安装版本: '1.0.0'
    install_path TEXT,                     -- 安装路径: 'D:\Apps\OmniSync'
    exe_name TEXT,                         -- 可执行文件名: 'OmniSync.exe'
    icon_path TEXT,                        -- 图标路径
    auto_update INTEGER DEFAULT 0,         -- 是否自动更新: 0/1
    check_interval INTEGER DEFAULT 86400,  -- 检查间隔(秒), 默认24小时
    last_check_time INTEGER,               -- 上次检查时间(Unix timestamp)
    last_update_time INTEGER,              -- 上次更新时间
    file_pattern TEXT,                     -- 下载文件名模式: 'OmniSync-{version}-win64.zip'
    extract_subdir TEXT,                   -- 压缩包内子目录(可选)
    created_at INTEGER DEFAULT (strftime('%s', 'now')),
    updated_at INTEGER DEFAULT (strftime('%s', 'now'))
);

-- 下载源配置
CREATE TABLE IF NOT EXISTS sources (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,                  -- 关联应用
    source_type TEXT NOT NULL,             -- 类型: 'github', 'gitee', 'oss', 'http'
    owner TEXT,                            -- 仓库所有者 (GitHub/Gitee)
    repo TEXT,                             -- 仓库名称
    base_url TEXT,                         -- 基础URL (自定义源)
    api_url TEXT,                          -- API地址 (版本检测)
    priority INTEGER DEFAULT 0,            -- 优先级 (越大越优先)
    enabled INTEGER DEFAULT 1,             -- 是否启用
    last_speed INTEGER,                    -- 上次下载速度 (bytes/s)
    fail_count INTEGER DEFAULT 0,          -- 连续失败次数
    created_at INTEGER DEFAULT (strftime('%s', 'now')),
    FOREIGN KEY (app_id) REFERENCES apps(app_id) ON DELETE CASCADE
);

-- 版本记录
CREATE TABLE IF NOT EXISTS versions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    version TEXT NOT NULL,                 -- 版本号: '1.0.0'
    release_date INTEGER,                  -- 发布日期
    download_url TEXT,                     -- 下载地址
    file_name TEXT,                        -- 文件名
    file_size INTEGER,                     -- 文件大小 (bytes)
    sha256 TEXT,                           -- SHA256 校验
    changelog TEXT,                        -- 更新日志
    is_prerelease INTEGER DEFAULT 0,       -- 是否预发布版
    is_installed INTEGER DEFAULT 0,        -- 是否已安装
    discovered_at INTEGER DEFAULT (strftime('%s', 'now')),
    FOREIGN KEY (app_id) REFERENCES apps(app_id) ON DELETE CASCADE,
    UNIQUE(app_id, version)
);

-- 下载任务
CREATE TABLE IF NOT EXISTS downloads (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    version TEXT NOT NULL,
    source_id INTEGER,                     -- 使用的下载源
    url TEXT NOT NULL,                     -- 下载URL
    local_path TEXT,                       -- 本地保存路径
    file_name TEXT,                        -- 文件名
    total_size INTEGER,                    -- 总大小
    downloaded_size INTEGER DEFAULT 0,     -- 已下载大小
    status TEXT DEFAULT 'pending',         -- 状态: pending/downloading/paused/completed/failed/installing
    progress INTEGER DEFAULT 0,            -- 进度 0-100
    speed INTEGER,                         -- 当前速度 (bytes/s)
    error_msg TEXT,                        -- 错误信息
    retry_count INTEGER DEFAULT 0,         -- 重试次数
    started_at INTEGER,                    -- 开始时间
    completed_at INTEGER,                  -- 完成时间
    FOREIGN KEY (app_id) REFERENCES apps(app_id) ON DELETE CASCADE,
    FOREIGN KEY (source_id) REFERENCES sources(id)
);

-- 更新日志
CREATE TABLE IF NOT EXISTS update_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    app_id TEXT NOT NULL,
    from_version TEXT,                     -- 原版本
    to_version TEXT,                       -- 新版本
    action TEXT,                           -- 操作: 'install', 'update', 'rollback'
    status TEXT,                           -- 结果: 'success', 'failed'
    error_msg TEXT,
    backup_path TEXT,                      -- 备份路径
    created_at INTEGER DEFAULT (strftime('%s', 'now')),
    FOREIGN KEY (app_id) REFERENCES apps(app_id) ON DELETE CASCADE
);

-- 程序设置
CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY,
    value TEXT,
    updated_at INTEGER DEFAULT (strftime('%s', 'now'))
);

-- 索引
CREATE INDEX IF NOT EXISTS idx_sources_app ON sources(app_id);
CREATE INDEX IF NOT EXISTS idx_versions_app ON versions(app_id);
CREATE INDEX IF NOT EXISTS idx_downloads_status ON downloads(status);
CREATE INDEX IF NOT EXISTS idx_logs_app ON update_logs(app_id);

-- 触发器: 自动更新 updated_at
CREATE TRIGGER IF NOT EXISTS apps_updated_at 
AFTER UPDATE ON apps
BEGIN
    UPDATE apps SET updated_at = strftime('%s', 'now') WHERE id = NEW.id;
END;
