# DeepSync Bugfix Log

## v1.1.3 — 2026-07-08: SQLite 多进程锁 + DoQry 直通修复

### 症状
- UI 启动后任务列表为空，看不到同步任务
- 机器代码（Syncthing Device ID）不显示
- 日志反复报 `database is locked` → 修复后变为 `disk I/O error` → 再修复后变为 `Query definition not found`

### 根因分析（三层嵌套）

#### 第一层：FireDAC SQLite 默认 `LockingMode=Exclusive`
FireDAC SQLite 驱动在 `FireDAC.Phys.SQLite.pas:1526` 默认执行 `PRAGMA locking_mode = EXCLUSIVE`。
此模式下，一旦 Agent 进程以写模式打开数据库，所有其他进程（包括 UI 的只读连接）都被完全锁在外面，
即使数据库处于 WAL 模式也无法读取。

**修复**：在 `FConnection.Params` 中设置 `LockingMode=Normal`，让 FireDAC 的 `SetPragma` 使用我们的值而非默认值。
涉及文件：
- `src/core/uSyncDatabase.pas` — `Connect` 方法
- `src/core/uAgentSnapshotStore.pas` — `CreateConnection` 方法
- `src/forms/uMainForm.pas` — `TryLoadLocalTasksFromDatabaseSnapshot` 方法

#### 第二层：FireDAC SQLite 默认 `JournalMode=Delete` 覆盖 WAL
FireDAC 在 `FireDAC.Phys.SQLite.pas:1529` 默认执行 `PRAGMA journal_mode = DELETE`。
即使 `InitializeDatabase` 后续设置了 `PRAGMA journal_mode = WAL`，在多进程场景下，
Agent 先以 DELETE 模式打开数据库，UI 后续的 WAL PRAGMA 会失败或产生 `disk I/O error`。

**修复**：在 `FConnection.Params` 中设置 `JournalMode=WAL` + `Synchronous=Normal`，
让 FireDAC 在连接建立时就使用正确的模式，而非事后覆盖。

#### 第三层：DeepBase DoQry `GDirectSQLAllowed=False`
DeepBase DoQry 框架在 `DeepBase.DB.DoQry.pas:287` 默认 `GDirectSQLAllowed = False`，
要求所有 SQL 语句必须在数据库的 `Queries` 表中注册白名单。
DeepSync 从未创建 `Queries` 表，导致所有 `UniDbSelect`/`UniDbExec` 调用报
`Query definition not found: <SQL>`。

此问题之前未暴露，可能是 DeepBase 在某次安全加固（DATA2-028）中将默认值从 True 改为 False。

**修复**：在 `TSyncDatabase.Connect` 和 `TAgentSnapshotStore.CreateConnection` 中
调用 `UniDbSetDirectSQLAllowed(True)` 启用直通模式。

### 附加修复：`TryLoadLocalTasksFromDatabaseSnapshot` 绕过 DoQry
UI 的数据库快照回退路径原来通过 `TSyncDatabase.GetAllSyncTasks` → `UniDbSelect` 读取，
但只读连接不执行 `EnsureSchemaReady`（不创建 `Queries` 表），导致 DoQry 失败。
改为直接使用 `TFDConnection` + `TFDQuery` 执行 SQL，完全绕过 DoQry 框架。

### 修改文件清单

| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncDatabase.pas` | 连接参数加 `LockingMode/Normal` + `JournalMode/WAL` + `Synchronous/Normal` + `BusyTimeout/10000`；调用 `UniDbSetDirectSQLAllowed(True)` |
| `src/core/uAgentSnapshotStore.pas` | `CreateConnection` 同上连接参数 + `UniDbSetDirectSQLAllowed(True)`；移除 `PRAGMA busy_timeout/journal_mode/synchronous` 的 ExecSQL 调用（改由 Params 驱动） |
| `src/forms/uMainForm.pas` | `TryLoadLocalTasksFromDatabaseSnapshot` 改用 `TFDConnection` + `TFDQuery` 直接读取；uses 加 `FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef` |
| `DeepSync.Agent.dproj` | 输出路径统一为 `.\bin\` |

### 验证结果
- ✅ Agent 启动后写入 `agent_snapshot.db` 成功
- ✅ UI 读取快照成功，任务列表显示"代码同步"等 5 条任务
- ✅ Syncthing Device ID 正常显示
- ✅ TaskManager 恢复 1 个本地任务并启动文件监听
- ✅ 日志零 `database is locked` / `disk I/O error` / `Query definition not found` 错误
