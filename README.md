# syncLocal — 本地文件同步工具

## 功能概览
- 实时文件同步，支持手动与实时两种任务模式。
- 跨会话单实例运行，避免重复启动。
- 启动时通过 `root.txt` 定位项目根目录，并在根目录下按可执行文件名寻找同名 SQLite 数据库。
- 对大文件无大小限制，具备稳定性检测与失败重试机制。
- 每 60 分钟进行一次兜底全量同步，确保最终一致性。
- 每 6 小时清理一次延迟删除（回收站）文件。

## 启动与数据库定位
- 可执行文件同目录需放置 `root.txt`，内容为“项目根目录”的路径（可绝对/相对 EXE）。
- 程序数据库位于：`<项目根目录>/<可执行文件名>.db`（例如 `syncLocal.exe` → `syncLocal.db`）。
- 若 `root.txt` 缺失/无效或数据库文件不存在，程序会报错并退出（fail-closed）。

## 单实例
- 程序在启动时创建命名互斥量：`Global\<ExeName>_SingleInstance`，若已存在则提示并退出。

## 同步机制
### 任务类型
- 手动（Manual）：需手动触发，或在程序启动时执行一次初始同步。
- 实时（Realtime）：启动后进入实时监听。

### 事件驱动 + 防抖
- 优先使用原生文件变更通知，失败时回退为轮询（默认 500ms）。
- 变更合并采用防抖策略：约 2 秒内无新变更则合并执行一次增量同步。

### 大文件策略（无大小限制）
- 拷贝前进行“稳定性检测”：
  - 等待文件大小与修改时间在 10 秒内无变化；
  - 能以共享读方式打开后再复制；
  - 等待最长 2 分钟。
- 拷贝失败（通常因文件被占用）会自动重试 3 次，间隔 10s → 30s → 60s。

### 兜底全量同步
- 每 60 分钟执行一次全量同步兜底（逐任务后台执行），补偿丢失的事件或持续失败的文件，确保最终一致性。

### 回收站清理
- 每 6 小时清理一次过期的回收站文件记录（源/目标目录）。

## 命令行参数
- `/silent`：静默启动（最小化到托盘）。
- `/config`：预留入口（配置界面）。
- `/sync`：预留入口（命令行触发同步）。

## 主要模块
- `uDatabaseConfig.pas`：读取 `root.txt` 并解析数据库路径。
- `uSyncDatabase.pas`：SQLite 数据库访问层（FireDAC/SQLite）。
- `uSyncEngine.pas`：核心同步引擎（手动/实时、增量/全量、稳态检测、重试）。
- `uFileSystemWatcher.pas` + `uNativeFileWatcher.pas`：文件系统监听（原生/轮询，原生修复为上报绝对路径）。
- `uRealtimeSyncManager.pas`：另一套实时调度器（已取消 100MB 跳过逻辑）。
- `uSyncLocalMain.pas`：主窗体、托盘、清理定时器与 60 分钟兜底全量定时器。
- `syncLocal.dpr`：应用入口（单实例、fail-closed 自检）。

## 常见问题与排查
- 启动即报错退出：检查 EXE 同目录的 `root.txt` 是否存在且内容指向有效根目录；根目录下是否存在与 EXE 同名的 `.db`。
- 提示“程序已在运行”：已有实例在运行，关闭或退出后再启动。
- 有任务但不触发同步：确认任务启用、源/目标路径存在；若是网络盘，可能回退到轮询模式。
- 大文件不同步：
  - 现已无大小限制；
  - 写入中/占用的文件会等待稳定并自动重试；
  - 最多 60 分钟内的兜底全量可补齐。

## 参数与行为调整（开发）
- 防抖时间（实时引擎）：`uSyncEngine.TSyncTask.FDebounceIntervalMs`（默认 2000ms）。
- 轮询间隔（回退）：`uSyncEngine.TSyncTask.FRealtimeIntervalMs`（默认 500ms → 传给 `TFileSystemWatcher.IntervalMs`）。
- 文件稳定性检测与重试：`uSyncEngine.pas` 中 `WaitUntilStable`、`SafeCopyWithRetry`。
- 兜底全量周期：`uSyncLocalMain.pas` 中 `FRescanTimer.Interval`（默认 60 分钟）。
- 清理周期：`uSyncLocalMain.pas` 中 `FCleanupTimer.Interval`（默认 6 小时）。
- 另一套实时管理器的防抖参数：`uRealtimeSyncManager.pas` 中 `FDebounceConfig`。

## 版本要点
- 新增：`root.txt` 根目录定位与数据库路径约定，未找到即退出。
- 新增：全局单实例（命名互斥量）。
- 修复：原生文件监控上报相对路径导致增量同步不执行的问题（改为绝对路径）。
- 变更：取消 >100MB 实时跳过限制。
- 新增：大文件稳态检测与失败重试机制。
- 新增：每 60 分钟兜底全量同步。
