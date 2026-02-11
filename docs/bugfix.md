# OmniSync Bug 修复记录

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

全功能树深度审计，覆盖文件操作、数据库、云存储、快传、屏幕共享、连接管理、任务管理、安全、应用基础设施、UI 共 10 个分支，发现并修复 3 个 bug。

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
