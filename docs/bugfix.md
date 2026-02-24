# OmniSync Bug 修复记录

---

## v1.1.1 UI 修复 (2026-02-22)

子窗体中的 Unicode emoji 字符导致显示乱码，发现并修复以下问题。

### 中 (P2) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 35 | uNewLocalTaskForm.fmx/pas | 标题包含 emoji 字符 🏠，FMX 渲染乱码 | ✅ 已修复 |
| 36 | uNewRemoteTaskForm.fmx/pas | 标题包含 emoji 字符 🌐，FMX 渲染乱码 | ✅ 已修复 |
| 37 | uSettingsForm.fmx, uQuickShareForm.fmx, uDeviceManagerForm.fmx, uSidePanelFrame.fmx | 多处导航标签和标题包含 emoji 字符，FMX 渲染乱码 | ✅ 已修复 |
| 38 | uTaskCardFrame.fmx/pas | 任务卡片尺寸过大 (310x155)，双击无编辑功能 | ✅ 已修复 |

### 修复详情

#### #35-37 Emoji 乱码问题 (2026-02-22)
- **问题**: FMX .fmx 文件中的 Unicode emoji 字符 (如 🏠🌐⚡🖥️) 在运行时显示为乱码
- **修复**: 移除所有窗体标题和导航标签中的 emoji 字符，改用纯英文/拼音标识
- **文件**: uNewLocalTaskForm, uNewRemoteTaskForm, uSettingsForm, uQuickShareForm, uDeviceManagerForm, uSidePanelFrame

#### #38 任务卡片优化 (2026-02-22)
- **问题**: 任务卡片尺寸过大 (310x155)，且双击无响应
- **修复**: 
  - 尺寸调整为 250x110 (高度-30%, 宽度-20%)
  - 添加 OnDblClick 事件处理器，双击卡片弹出编辑界面
- **文件**: uTaskCardFrame.fmx, uTaskCardFrame.pas

---

## v1.1.0-rc.3 安全审计 (2026-02-21)

全面代码审查核心模块（uSyncEngine、uSyncDatabase、uS3Client、uQuickShareManager、uLogger、uPathSecurity、uOAuthPKCE），发现 7 个新问题。

### 严重 (P0) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 24 | uOAuthPKCE.pas:30-32 | `Random()` 生成 OAuth PKCE verifier 非加密安全随机数；`Randomize` 多次调用重置种子 | ✅ 已修复 |
| 25 | uSyncEngine.pas:1389, uQuickShareManager.pas:576 | `TerminateThread` 强制终止线程，可能导致死锁、资源泄漏、UAF | ✅ 已修复 |
| 26 | uS3Client.pas:256-262 | DPAPI 加密凭据绑定 Windows 用户/机器，无法跨机器迁移 | ✅ 已修复 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 27 | uPathSecurity.pas:44-48 | 路径遍历检测未处理 URL 编码攻击（`%2e%2e%5c` 等） | ✅ 已修复 |
| 28 | uSyncDatabase.pas:1319-1347 | SQL 事务回滚后未重新抛出异常，调用者无法感知失败 | ✅ 已修复 |
| 29 | uS3Client.pas:578-653 | XML 解析无深度/节点数限制，恶意响应可致 DoS | ✅ 已修复 |
| 30 | 多处 | 空 `except end` 块吞噬异常，隐藏错误，调试困难 | ✅ 已修复 |

### 中 (P2) — 4 个（代码风格）

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 31 | uSyncEngine.pas:251-693 | `SyncOneDirection` 函数超过 400 行，应拆分 | ✅ 已修复 |
| 32 | uSyncEngine.pas 多处 | 魔法数字未定义为常量（`Sleep(2000)`、重试次数等） | ✅ 已修复 |
| 33 | uSyncEngine.pas:812 | `TotalFiles := 0` 从未实际使用 | ✅ 已修复 |
| 34 | uQuickShareManager.pas | 过度使用 `TThread.Queue`，高频场景可能积压 UI 消息队列 | 待修复 |

### 修复详情

#### #24 OAuth PKCE 随机数安全 (2026-02-21)
- **问题**: 使用 `Random()` + `Randomize` 生成 OAuth PKCE code_verifier，非加密安全
- **修复**: 改用 Windows CryptoAPI 的 `CryptGenRandom` 生成加密安全随机数
- **文件**: `uOAuthPKCE.pas`

#### #25 TerminateThread 危险 (2026-02-21)
- **问题**: `StopRealtime`、`StopQueueProcessor`、`StopWatching` 使用 `TerminateThread` 强制终止线程
- **修复**: 改用 `TThread.WaitFor` 优雅等待线程退出，超时时记录警告日志但不强制终止
- **文件**: `uSyncEngine.pas`, `uQuickShareManager.pas`

#### #26 DPAPI 不可移植 (2026-02-21)
- **问题**: S3 凭据使用 DPAPI 加密，绑定 Windows 用户/机器，无法跨机器迁移
- **修复**: 新增 `UsePortableEncryption` 属性，支持 AES-256-CBC 加密（使用 UniBase.Crypto.TAESCrypto），可跨机器迁移
- **文件**: `uS3Client.pas`

#### #27 路径遍历检测不完整 (2026-02-21)
- **问题**: 未检测 URL 编码的路径遍历攻击（`%2e%2e%5c`、`%2E%5C` 等）
- **修复**: 新增 `HasUrlEncodedTraversal` 和 `DecodeUrlEncoding` 方法，检测前先解码 URL 编码；新增 `SanitizePath` 方法
- **文件**: `uPathSecurity.pas`

#### #28 SQL 事务异常处理 (2026-02-21)
- **问题**: `BatchUpdateFileStates` 事务回滚后未重新抛出异常，调用者不知道失败
- **修复**: 回滚后重新抛出 `EDatabaseException`，记录详细错误信息
- **文件**: `uSyncDatabase.pas`

#### #29 XML 解析 DoS 防护 (2026-02-21)
- **问题**: 解析 S3 响应 XML 无深度/节点数限制，恶意响应可致 DoS
- **修复**: 新增 `SafeParseXML` 辅助函数，限制 XML 大小 (10MB)、节点深度 (20)、子节点数 (10000)；所有 XML 解析函数添加限制
- **文件**: `uS3Client.pas`

#### #30 异常吞噬问题 (2026-02-21)
- **问题**: 多处空 `except end` 块隐藏错误
- **修复**: 为关键位置的空 except 块添加日志记录（uSyncEngine、uTaskManager）
- **文件**: `uSyncEngine.pas`, `uTaskManager.pas`

#### #32 魔法数字 (2026-02-21)
- **问题**: 代码中大量硬编码数字（重试次数、时间阈值、进度百分比等）
- **修复**: 提取为命名常量（`SYNC_SCAN_BATCH_SIZE`、`SYNC_RETRY_COUNT`、`SYNC_PROGRESS_SCAN_MAX` 等）
- **文件**: `uSyncEngine.pas`

#### #33 未使用变量 (2026-02-21)
- **问题**: `Execute` 方法中 `TotalFiles := 0` 从未实际使用
- **修复**: 移除 `TotalFiles` 变量声明及赋值，更新 `SyncOneDirection` 方法签名
- **文件**: `uSyncEngine.pas`

#### #31 超长函数拆分 (2026-02-21)
- **问题**: `SyncOneDirection` 函数约 440 行，包含扫描、复制、状态更新等复杂逻辑
- **修复**: 拆分为多个辅助方法：
  - `LoadFileStateMap`: 加载文件状态映射
  - `DetermineNeedCopy`: 判断是否需要复制文件（含冲突策略）
  - `ExecuteParallelCopy`: 执行并行复制
  - `ExecuteSequentialCopy`: 执行顺序复制
  - `BatchSaveFileStates`: 批量保存文件状态
- **文件**: `uSyncEngine.pas`

---

## v1.1.0-rc.2 代码审查 (2026-02-11)

全量代码审查，覆盖 `src/core/`、`src/forms/`、`src/frames/` 共 55 个 .pas 文件，发现并修复 12 个 bug。

### 严重 (P0) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 1 | uConnectionManager.pas:231,327 | `FillChar` 清零含 `string` 的 record (`TDeviceInfo`/`TConnectionResult`)，破坏引用计数导致内存损坏 | 改为 `Default(T)` |
| 2 | uGlobalHotkeys.pas:433 | `ZeroMemory` 清零含 `string` 的 `THotkeyInfo`，同上 | 改为 `Default(THotkeyInfo)` |
| 3 | uQuickShareManager.pas:1276 | `LoadHistoryFromMRU` 中 `Continue` 前手动 `LJSON.Free`，`finally` 再次 Free 造成 double-free | 移除手动 Free，统一由 finally 处理 |
| 4 | uQuickShareCrypto.pas:232-270 | `EncryptFile` 中扩展名和文件内容复用同一 AES-CBC IV，违反 CBC 安全要求 | 文件内容加密前生成独立 `ContentIV` 并写入，`DecryptFile` 对称读取 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 5 | uSyncthingRelay.pas:748-758 | `StartServer` 匿名线程 `FreeOnTerminate=True` 且捕获 Self，`Stop` 只 `Sleep(150)` 无法安全退出 | 保存线程引用到 `FAcceptThread`，`FreeOnTerminate:=False`，Stop 中 `WaitFor` |
| 6 | uSyncthingAPI.pas:662-692 | `PauseFolder`/`ResumeFolder` 迭代 `FFolders` 未加锁，与其他线程竞争 | 加 `FLock.Enter/Leave`，`UpdateFolder` 移到锁外调用 |
| 7 | uConnectionManager.pas:418-432 | `Disconnect` 在 `FLock` 内触发 `FOnConnectionStateChange` 回调，回调若再获锁则死锁 | 先在锁内取值，锁外触发回调 |
| 8 | uSyncthingAPI.pas:713 | 事件监听线程错误处理 `TThread.Queue` 捕获 `Self`，`StopEventListener` 超时后引用悬空 (UAF) | 捕获 `FOnError`/`E.Message` 到局部变量 |

### 中 (P2) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 9 | uConnectionManager.pas:268+ | `Cardinal` + `GetTickCount` 在系统运行 49.7 天后 32 位溢出 | 改为 `UInt64` + `GetTickCount64` |
| 10 | uSyncScreenShare.pas | `FFrameCount` 同时用于关键帧间隔和 FPS 统计，`UpdateStats` 重置导致关键帧间隔错误 | 拆分为 `FFrameCount` (关键帧) + `FStatFrameCount` (统计) |
| 11 | uScreenShareProtocol.pas:397 | `AddData` 中 `Move(AData[0]...)` 当 `AData` 为空时数组越界 | 添加 `if Length(AData) = 0 then Exit` 守卫 |
| 12 | uSyncthingProcess.pas:277-278 | `Stop` 注释"优雅关闭"实则直接 `TerminateProcess`，可致 Syncthing 数据库损坏 | 新增 `TryGracefulShutdown` 先 POST `/rest/system/shutdown`，超时再 fallback |

---

## v1.1.0-rc.2 局域网自动同步审查 (2026-02-11)

审查局域网自动同步全链路：`TTaskManager` → `TSyncTask` → `TFileSystemWatcher` → `TNativeFileWatcher`，发现并修复 5 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 13 | uNativeFileWatcher.pas:274-349 | `WatchThreadProc` 中 `WAIT_TIMEOUT` 后直接 `Continue` 重新调用 `ReadDirectoryChangesW`，但前一次异步 I/O 仍未完成，两个重叠操作共用同一 `FBuffer` 导致内存损坏和通知丢失 | 引入 `PendingIO` 标志，超时后继续等待同一异步操作而非重新发起；退出循环时 `CancelIo` 清理挂起操作 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 14 | uSyncEngine.pas:974-1048 | 防抖线程每个周期将 `FChangeBuffer` 覆盖到 `LocalChanges`，前一周期收集但未执行的变更被丢弃 | 改用 `AccumulatedChanges: TList<TFileChange>` 累积所有周期的变更，静默期结束后一次性传入 `ExecuteIncremental` |
| 15 | uFileSystemWatcher.pas:285-289 | `OnNativeChange` 将 `nfaRenamedOld`/`nfaRenamedNew` 均映射为 `faModified`，导致重命名后目标端旧文件残留为孤立文件 | `nfaRenamedOld` → `faDeleted`，`nfaRenamedNew` → `faAdded`，正确传播重命名语义 |

### 中 (P2) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 16 | uSyncEngine.pas:1107-1128 | `StopRealtime` 不等待防抖线程完成，若立即销毁 `TSyncTask` 可能 use-after-free | 新增 `FDebounceStopping` 标志和 `FDebounceFinished: TEvent`，防抖线程检测停止标志后快速退出并发信号，`StopRealtime` 等待事件完成 |
| 17 | uSyncEngine.pas:865-871 | `Pause`/`Resume` 方法为空实现，`TSyncEngine.PauseSync`/`ResumeSync` 调用无效 | `Pause` 停止监控器但保留实例和状态，`Resume` 重新启动监控器，正确更新 `FStatus` |

---

## v1.1.0-rc.2 功能树深度审计 (2026-02-11)

全功能树深度审计，覆盖文件操作、数据库、云存储、快传、屏幕共享、连接管理、任务管理，安全、应用基础设施、UI 共 10 个分支，发现并修复 3 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 18 | uScreenShareClient.pas:278 | 客户端 `ReceiveLoop` 的 `case Cmd` 只处理 `CMD_FRAME`(=2)，服务器还会发送 `CMD_DELTA_FRAME`(=4) 和 `CMD_AUDIO`(=3)。未处理的命令字节导致后续字节流完全失步，屏幕共享在增量帧模式(`FEnableDeltaFrame=True`，默认值)下无法工作。另外，服务器 `BroadcastFrameData` 以原生字节序(LE)写入 TMemoryStream，但客户端 Indy 默认以大端序(BE)读取，字节序不匹配 | 客户端新增 `CMD_DELTA_FRAME` 和 `CMD_AUDIO` 常量和处理分支。增量帧以原生字节序(`ReadBytes`+手动LE解码)读取 `RectCount`/`DataLen`，`Discard` 跳过数据保持协议同步。音频以大端序 `ReadUInt32` 读取后 `Discard` |

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 19 | uFileCopyUtils.pas:406 | `CopyFiles` 中 `TParallel.For` 使用默认 PPL 线程池，完全忽略 `FOptions.MaxParallel` 设置，并发复制数量可能远超用户配置，过载磁盘 I/O | 创建 `TThreadPool` 并调用 `SetMaxWorkerThreads(FOptions.MaxParallel)`，将 Pool 传入 `TParallel.For` 的重载版本 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 20 | uFileScanner.pas:140 | `EnumerateDirectoryBatch` 递归调用时，子目录中 Callback 设置的 `Continue=False` 无法传播到父级（各层使用独立的局部变量），取消操作只在当前递归深度生效，父级仍继续扫描其他子目录 | 将 `procedure` 改为 `function: Boolean`，返回 `False` 表示中止。递归调用后检查返回值，确保取消信号正确传播到所有父级 |

---

## v1.1.0-rc.2 核心同步引擎优化 (2026-02-11)

核心同步引擎深度优化过程中发现并修复 1 个数据库 bug。

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 21 | uSyncDatabase.pas:387-435 | `file_states` 表缺少 `(task_id, file_path)` 的 UNIQUE 约束，导致 `UpdateFileState` 中的 `INSERT OR REPLACE` 每次都插入新行而非更新已有记录，随运行时间增长表无限膨胀 | 添加 `CREATE UNIQUE INDEX idx_file_states_unique_path ON file_states(task_id, file_path)`；升级时先执行重复数据清理 `DELETE FROM file_states WHERE id NOT IN (SELECT MAX(id) ... GROUP BY task_id, file_path)` |
