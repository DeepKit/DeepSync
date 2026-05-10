-- UniUpdater 初始数据
-- 使用方法: sqlite3 updater.db < seed.sql

-- 默认设置
INSERT OR REPLACE INTO settings (key, value) VALUES 
    ('check_on_startup', '1'),
    ('auto_download', '0'),
    ('auto_install', '0'),
    ('minimize_to_tray', '1'),
    ('proxy_enabled', '0'),
    ('proxy_host', ''),
    ('proxy_port', ''),
    ('download_path', ''),
    ('max_concurrent_downloads', '2'),
    ('language', 'zh-CN');

-- 预置应用: DeepSync
INSERT OR REPLACE INTO apps (
    app_id, 
    app_name, 
    description, 
    exe_name, 
    file_pattern
) VALUES (
    'DeepSync', 
    'DeepSync 同步助手', 
    '基于 Syncthing 的文件同步工�?, 
    'DeepSync.exe', 
    'DeepSync-{version}-win64.zip'
);

-- DeepSync 下载�?(Gitee 优先级更高，国内访问�?
INSERT OR REPLACE INTO sources (app_id, source_type, owner, repo, priority) VALUES 
    ('DeepSync', 'gitee', 'yourname', 'DeepSync', 20),
    ('DeepSync', 'github', 'yourname', 'DeepSync', 10);

-- 预置应用: Syncthing
INSERT OR REPLACE INTO apps (
    app_id, 
    app_name, 
    description, 
    exe_name, 
    file_pattern, 
    extract_subdir,
    current_version
) VALUES (
    'syncthing', 
    'Syncthing', 
    '分布式文件同步工�?, 
    'syncthing.exe', 
    'syncthing-windows-amd64-v{version}.zip', 
    'syncthing-windows-amd64-v{version}',
    '2.0.12'
);

-- Syncthing 下载�?INSERT OR REPLACE INTO sources (app_id, source_type, owner, repo, priority) VALUES 
    ('syncthing', 'github', 'syncthing', 'syncthing', 10);

-- 记录 Syncthing 2.0.12 版本 (已下�?
INSERT OR REPLACE INTO versions (
    app_id, 
    version, 
    download_url, 
    is_installed
) VALUES (
    'syncthing', 
    '2.0.12', 
    'https://github.com/syncthing/syncthing/releases/download/v2.0.12/syncthing-windows-amd64-v2.0.12.zip',
    1
);
