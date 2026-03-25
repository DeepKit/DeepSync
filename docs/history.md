# OmniSync 开发历史

**版本**: v1.1.1-dev
**更新时间**: 2026-03-25

---

本文档已拆分为多个文件以便于维护：

| 文件 | 阶段 | 时间范围 |
|------|------|----------|
| [history-phase-1-6.md](history-phase-1-6.md) | Phase 1-6 | 2025-11-27 ~ 2025-12-02 |
| [history-phase-7-9.md](history-phase-7-9.md) | Phase 7-9 | 2025-12-03 ~ 2025-12-12 |
| [history-phase-10-17.md](history-phase-10-17.md) | Phase 10-17 | 2025-12-12 ~ 2025-12-24 |
| [bugfix.md](bugfix.md) | 代码审查 & Bug 修复 | 2026-02-11 ~ 2026-03-25 |
| 本文件 (下方) | Phase 18-35 | 2026-02-11 ~ 2026-03-25 |

---

## 版本摘要

| 版本 | 日期 | 主要功能 |
|------|------|----------|
| v1.0.0 | 2025-12-14 | 初始发布：同步引擎、快传、屏幕共享 |
| v1.1.0-beta.1 | 2025-12-15 | S3 云存储、20 语言支持 |
| v1.1.0-beta.2 | 2025-12-16 | UniBase 集成、百度网盘、OneDrive |
| v1.1.0-rc.1 | 2025-12-24 | 设备预览、弹性容错、健康检查、主题系统 |
| v1.1.0-rc.2 | 2026-02-12 | 文档审计、代码审查、24 个 bug 修复、功能补全、同步引擎优化 |
| v1.1.0-rc.3 | 2026-02-21 | 安全审计、代码质量改进（进行中） |
| v1.1.1-dev | 2026-03-24 | UI 编辑流程集成、Sentry 收口、中文手册重写、测试稳定性修复、Syncthing 管理收口、存储路径对齐、重复任务收口、Syncthing config.xml 回退、远程命令工作流接入、主界面快传/屏幕共享入口统一 |

---

## 统计信息

- **代码统计**: 200+ 个源文件, 65000+ 行代码
- **测试文件**: 18 个测试单元
- **测试状态**: 全量 DUnitX 已验证通过 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`
- **功能完成度**: 已完成 Phase 18-35 的阶段归档；当前开放事项见 [tasks.md](tasks.md)
- **Bug 修复**: 近期修复项已统一归档到 [bugfix.md](bugfix.md)

---

## Phase 18: 文档审计与代码审查 — 2026-02-11
- 交叉验证 docs/ 与源码，修复 7 项失配，更新 10 个文档，删除 9 个冗余文件
- 全量审查 55 个 .pas 文件，发现并修复 12 个 bug (4×P0 + 4×P1 + 4×P2)

## Phase 19: 功能补全 — 2026-02-11
- Unlock 模块默认全功能解锁 (uOmniSyncUnlock.pas)
- 剪贴板快捷键 haQuickSendClipboard — WinAPI 读取剪贴板自动发送
- 屏幕共享增量编码 — CaptureFrame 自动判断关键帧/增量帧，脏矩形广播
- 同步切换快捷键 haToggleSync — 一键暂停/启动所有任务
- 局域网自动同步审查，修复 5 个 bug (1×P0 + 2×P1 + 2×P2)

## Phase 20: 功能树深度审计与同步引擎优化 — 2026-02-11~12
### 20.1 全功能树深度审计
- 覆盖 10 个分支（文件操作/数据库/云存储/快传/屏幕共享/连接/任务/安全/基础设施/UI）
- 修复 3 个问题 (1×P0 + 1×P1 + 1×P2)

### 20.2 稳定性与性能优化
- 传输协议 payload size 上限防护（`MAX_TRANSFER_PAYLOAD`）
- 传输协议端序显式化（统一网络字节序 BE）
- 屏幕共享协议统一/去重（TCP 直连与 P2P 统一使用 uScreenShareProtocol）
- 传输层异常包/超时测试用例补齐

### 20.3 核心同步引擎优化
- DB 增量跳过（file_states 表记录已同步文件状态，下次扫描跳过未变化文件）
- 源文件信息预读（减少每个文件 2-4 次磁盘 I/O）
- BatchUpdateFileStates 事务批量更新
- 同步历史记录（Execute 调用 CreateSyncHistory 记录时间/状态/统计）
- ExecuteIncremental ToLower 缓存
- SafeCopyWithRetry 等待时间优化 (10s/120s → 2s/30s)
- 修复 file_states UNIQUE 约束 (bug #21)

### 20.4 同步日志与 Bug 修复
- 新增可配置文件传输日志间隔 `LogIntervalFiles`（默认 20，扫描+复制阶段均支持）
- 修复注册表路径双反斜杠 bug：uDelayedDelete.pas + uSyncEngine.pas (#22 P1, #23 P1)
- 修复 SyncOneDirection / MoveToRecycle 路径拼接 bug (#24 P0)
- 修复 FireDAC VCL 弹窗导致控制台测试卡死
- 新增 16 个同步集成测试（TestSyncIntegration），全部通过

## Phase 21: 安全审计与代码质量改进 — 2026-02-21 ✅ 已完成
### 21.0 全面代码审查
- 覆盖核心模块：uSyncEngine、uSyncDatabase、uS3Client、uQuickShareManager、uLogger、uPathSecurity、uOAuthPKCE
- 发现 7 个新问题 (3×P0 + 4×P1)

### 21.1 安全修复 (P0) ✅ 已完成
- **#24 OAuth PKCE 随机数安全**: 改用 CryptoAPI `CryptGenRandom` 生成加密安全随机数
- **#25 TerminateThread 危险**: 改用 `TThread.WaitFor` 优雅等待线程退出，超时记录警告
- **#26 DPAPI 不可移植**: 新增 `UsePortableEncryption` 属性，支持 AES-256-CBC 便携式加密

### 21.2 代码质量修复 (P1) ✅ 已完成
- **#27 路径遍历检测**: 新增 URL 编码检测，添加 `SanitizePath` 方法
- **#28 SQL 事务异常**: 回滚后重新抛出 `EDatabaseException`
- **#29 XML 解析 DoS**: 新增 `SafeParseXML`，限制大小(10MB)/深度(20)/节点数(10000)
- **#30 异常吞噬**: 为关键空 except 块添加日志记录

### 21.3 代码风格改进 (P2) ✅ 已完成
- **#31 超长函数拆分**: `SyncOneDirection` 拆分为 5 个辅助方法（`LoadFileStateMap`、`DetermineNeedCopy`、`ExecuteParallelCopy`、`ExecuteSequentialCopy`、`BatchSaveFileStates`）
- **#32 魔法数字**: 提取为命名常量（`SYNC_SCAN_BATCH_SIZE`、`SYNC_RETRY_COUNT` 等）
- **#33 未使用变量**: 移除 `TotalFiles` 变量
- 待办：统一命名风格（`TThread.Queue` 优化已在 Phase 25 完成）

## Phase 22: 用户行为测试 — 2026-02-21 ✅ 已完成
### 22.1 测试框架创建
- 新增 `TestUserBehavior.pas` 用户行为 Mock 测试文件
- 实现 `TMockUIController` 模拟 UI 控制器（记录点击、输入、导航等操作）
- 实现 `TMockTaskManager` 模拟任务管理器（任务 CRUD、状态变更）
- 实现 `TMockFormValidator` 表单验证器（名称、路径校验）

### 22.2 测试场景覆盖
- 导航测试：切换到本地任务/快传/设置等页面
- 任务创建：有效输入、空名称、无效路径、相同源目标
- 任务操作：启动、暂停、删除、批量操作
- 表单交互：填写顺序、取消、编辑现有任务
- 快传功能：发送文件、发送文本
- 错误处理：错误显示、重试机制
- 端到端：完整任务工作流（创建→启动→暂停→删除）

## Phase 23: UI 修复 — 2026-02-22 ✅ 已完成
### 23.1 Emoji 乱码修复
- 移除 FMX .fmx 文件中的 Unicode emoji 字符（🏠🌐⚡🖥️等）
- 修复窗体：uNewLocalTaskForm, uNewRemoteTaskForm, uSettingsForm, uQuickShareForm, uDeviceManagerForm, uSidePanelFrame

### 23.2 任务卡片优化
- 尺寸调整：310x155 → 250x110 (高-30%, 宽-20%)
- 添加双击编辑功能：OnDblClick 事件处理器

### 23.3 编译问题修复
- 修复 uScreenCursorOverlay.pas 编码问题
- 编译验证通过：57793 行代码，0 错误

## Phase 24: 任务卡片编辑流程集成 — 2026-02-26 ✅ 已完成
### 24.1 已完成
- 主界面任务卡片已连接编辑事件（OnEditClick）
- 本地任务与远程任务支持“加载现有数据 -> 修改 -> 保存”
- 双击卡片与右键菜单编辑入口共用统一处理逻辑
- 云任务支持编辑弹窗回填与保存（`UpdateCloudTask`）
- 远程任务编辑支持按既有 DeviceIDs 回填勾选设备列表

### 24.2 测试闭环
- 已补自动化集成测试，覆盖“卡片编辑事件 -> 编辑表单回填 -> 保存 -> 卡片刷新”链路

## Phase 25: QuickShare UI 队列优化 — 2026-02-26 ✅ 已完成
- 修复 `uQuickShareManager` 中批量回调框架未接入问题
- 新增 `ScheduleFlushPendingCallbacks`，将多条日志/错误/接收/进度合并为批次刷新
- `DoLog` / `DoError` / `DoReceived` / `DoProgress` 由逐条 `TThread.Queue` 调整为批量派发

## Phase 26: TaskManager 测试稳定性修复 — 2026-02-26 ✅ 已完成
- 新增 `TestTaskManagerSmoke` 冒烟测试并接入 `OmniSyncTests.dpr`
- 修复 `TTaskManager.Destroy` 在测试环境下的日志异常二次 AV（析构日志改为安全调用）
- 为 `AddLocalTask/UpdateLocalTask` 增加枚举参数归一化，避免未初始化字段导致不稳定行为
- 恢复 `TestTaskManager` 全部用例执行，替换为稳定输入（关闭自动启动线程副作用）
- 补充自动化 UI 编辑闭环测试：卡片编辑事件 -> 编辑表单回填 -> 保存 -> 卡片刷新
- 补充自动启动并发回归测试：`Enabled=True` 下“立即销毁/停止后销毁”无 AV
- 全量测试基线更新：`309 found / 306 passed / 3 ignored / 0 failed / 0 errored`

## Phase 27: 基线收口与文档对齐 — 2026-03-10 ✅ 已完成
- 修复 Sentry 发布版本号来源：`uSentryClient.pas` 现优先读取 EXE 版本资源，缺失时回退 `1.1.1-dev`
- 在 `OmniSync.dpr` 接入 `Application.OnException`，统一将未处理异常上报到 `uExceptionHandler` / Sentry
- 重写并对齐中文用户手册，移除对当前尚未落地能力的超前描述
- 为状态面板补充自动化 UI 测试，覆盖当前已存在交互
- 修复 `TestAsyncLogger` 的线程池退出期不稳定问题：由 `TTask.Run` 改为显式线程创建/等待/释放
- 为 `TestTaskManager` / `TestTaskManagerSmoke` 加入 quiet logger 配置，消除全局日志状态对夹具的干扰
- 重新建立可复用的定向稳定性检查链路，已验证前缀结果依次达到 `13 / 28 / 37 / 41 / 53 / 84 / 111 passed`
- 修正历史文档中的超前表述，将“全量基线仍待收口”明确移交给 Phase 28

## Phase 28: 全量测试基线恢复 — 2026-03-10 ✅ 已完成
- 复现并定位 `TestTaskManager*` 与 `TestThumbnailGenerator` 组合卡住问题，确认触发点是本地任务自动启动后的后台线程/主线程回调残留
- 为 `uTaskManager` 增加本地任务工作线程跟踪与回收逻辑，销毁时先移除该线程已排队的主线程回调，再等待线程退出
- 将 `TSyncProgressHelper` 与 `DoLogSync` 的主线程派发改为与当前工作线程关联，便于精确清理残留回调
- 重新验证关键边界：
  `21 passed`（`TestTaskManagerSmoke + TestThumbnailGenerator`）
  `55 passed`（`TestTaskManager + TestTaskManagerSmoke + TestAtomicWrite + TestAsyncLogger + TestThumbnailGenerator`）
  `129 passed`（扩展到 `TestTCPTransfer + TestThumbnailGenerator`）
- 重新执行全量 `OmniSyncTests.exe`，确认基线恢复为：
  `312 found / 309 passed / 3 ignored / 0 failed / 0 errored`

## Phase 29: 基线后续收口 — 2026-03-10 ✅ 已完成
- 将 `README.md`、`docs/Testing.md`、`docs/CHANGELOG.md` 中的测试基线同步到最新可信结果
- 明确结果文件约定：`dunitx-results*.xml` 为标准输出，`tests\_*.log` / `*.out.log` / `*.err.log` 为临时诊断日志
- 更新 `.gitignore`，避免临时诊断日志继续污染工作区
- 补充 `TestTaskManagerSmoke` 多任务工作线程销毁回归用例，覆盖同一 `TaskManager` 下多个本地任务启动后立即销毁的路径
- 重新执行 `TestTaskManagerSmoke` 与全量 `OmniSyncTests.exe`，确认最新基线为：
  `313 found / 310 passed / 3 ignored / 0 failed / 0 errored`

## Phase 30: Syncthing 管理收口 — 2026-03-10 ✅ 已完成
- 修复 `TSyncthingProcess` 进程归属管理：附着到外部已运行 `syncthing.exe` 时仅建立连接，不再在 `Stop` / `Destroy` 中误停外部实例
- 调整 `TTaskManager` 的 Syncthing 就绪流程：先查找/启动进程，再等待服务响应与 `config.xml` / API key 生成，消除首次启动连接失败
- 重写 `TSyncthingAPI` 事件监听退出路径：去除 `TerminateThread`，改为短轮询、`WaitFor` 以及按线程移除已排队回调
- 修复远程任务的 Syncthing folder 管理：已有 folder 改走“刷新配置 -> 更新/恢复 -> 扫描”，暂停前会先刷新当前 folder 列表
- 新增 `TestSyncthingManagement` 测试夹具，覆盖 API key 装载与进程归属默认状态
- 修复发布打包脚本：补齐 `sk4d.dll` 与 `syncthing-windows-amd64-v2.0.12.zip`，并重新生成 `dist/OmniSync-1.1.1-win64.zip`
- 验证发布目录启动级冒烟：发布版 `OmniSync.exe` 可正常启动，不会因缺失 FMX 依赖立即退出
- 重新执行定向与全量测试，确认最新基线为：
  `316 found / 313 passed / 3 ignored / 0 failed / 0 errored`

## Phase 31: 存储路径与重复数据收口 — 2026-03-10 ✅ 已完成
- 新增 `uStoragePaths.pas`，统一 `root.txt` 规范化、`data\` 定位、首次启动自动建档与旧路径迁移逻辑
- `OmniSync.dpr`、`uMainForm.pas`、`uDatabaseConfig.pas`、`uTaskManager.pas` 现统一将运行时数据库与 JSON 数据落到 `RootPath\data\`
- `..\UniBase\Core\UniBase.Manager.pas` 已同步调整：`OmniSyncConfig.db` 改为优先使用 `RootPath\data\OmniSyncConfig.db`，并迁移旧的根目录配置库
- `uSyncDatabase.pas` 增加 `sync_tasks` 重复清理与唯一索引；`uTaskManager.pas` 增加本地任务新增/编辑重复拦截
- `package_release.ps1` 更新为始终在发行包中保留 `data\` 与 `data\QuickShare\` 占位文件，避免空目录在 zip 中丢失
- 新增 `TestStoragePaths`，并扩充 `TestTaskManager` 重复任务回归测试；重新执行全量 `OmniSyncTests.exe`，确认最新基线为：
  `321 found / 318 passed / 3 ignored / 0 failed / 0 errored`

## Phase 32: 启动期 Syncthing 预热 — 2026-03-10 ✅ 已完成
- `uTaskManager.pas` 新增后台预热线程，应用启动后会异步执行 `EnsureSyncthingConnected`
- `uMainForm.pas` 在确认 Syncthing 已安装后立即触发后台预热，避免用户进入远程同步功能时仍需等待首次拉起
- 预热线程已纳入 `TTaskManager.Destroy` 回收，并为连接准备循环补充 `FIsDestroying` 退出检查，避免退出期重新引入线程残留
- 已验证发布目录启动后会自动拉起 `syncthing.exe`；进程树显示为 OmniSync 启动首个进程后，由 Syncthing 自身派生第二个子进程，未观察到 OmniSync 重复调用启动

## Phase 33: Syncthing config.xml 回退管理 — 2026-03-11 ✅ 已完成
- `uSyncthingProcess.pas` 的启动参数已对齐 Syncthing 2.x `serve` 子命令，显式关闭自重启与自动升级，并固定 GUI 地址
- `uSyncthingAPI.pas` 新增 `config.xml` 读写回退：GUI/API 不可用时，folder/device 读取可直接从配置文件装载，folder 的新增/更新/删除可直接落盘
- `uTaskManager.pas` 远程任务启动/暂停新增“进程可用但 API 不可用”分支：先停进程、写 `config.xml`、再重启进程应用配置
- `TestSyncthingManagement.pas` 扩展到 4 个用例，远程任务回归改为验证 `config.xml` 中的 folder 写入与暂停状态
- 重新执行全量 `OmniSyncTests.exe`，确认基线更新为：
  `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`

## Phase 34: 远程命令工作流收口与主界面共享入口统一 — 2026-03-24 ✅ 已完成
- `uMainForm.pas` 中远程同步命令工作流已正式归档：从远程任务生成 `TRemoteSyncCommand`、主界面粘贴导入、模式选择、表单回填、最终落到 `AddRemoteTask` / `UpdateRemoteTask`
- 主界面设备列表与顶部 `Quick Share` 入口已统一改走 `Quick Transmit Overlay`，不再与设备卡片分裂为两套快传交互
- 屏幕共享入口现已对齐设备卡片 / 设备列表反馈：`OpenScreenShareForDevice` 支持携带目标设备上下文，`TScreenShareForm.SelectTargetDevice` 可预选目标设备并维持单选行为
- `uMainForm.pas` 已移除对旧 `TQuickShareForm` 的直接依赖；`langs/en-US.ini` 与 `langs/zh-CN.ini` 已补 `ScreenShareTargetFmt` / `StatusPanelOpened`；定向测试验证 `TestTaskManager + TestUIForms = 43 passed / 0 failed`
- `uMainForm.pas` 已把 `TStatusPanelForm` 接入主窗体：状态栏摘要可直接打开悬浮状态面板，任务摘要来自 `TTaskManager.GetAllTasks`，并与 Overlay 共用 `DismissTransientUI`
- 状态面板的文本 / 图片 / 文件快捷入口与拖拽已统一回落到当前 `Quick Transmit Overlay` / 快传链路，避免再次分叉出独立旧路径
- `uFrameQuickTransmit.pas` 补齐无目标设备时的本地化默认标题，避免 Overlay 空目标态反馈不清晰
- `uMainForm.pas` 新增可复用的静态映射方法，便于测试远程命令导入 / 更新数据构造逻辑
- `TestTaskManager.pas` 新增远程命令导入新建 / 更新 / 命令生成载荷回归测试，并验证 `TestTaskManager` 定向套件 `27 passed / 0 failed`

## Phase 35: 主窗体瞬态 UI 状态继续收口 — 2026-03-25 ✅ 已完成
- `uMainForm.pas` 新增 `TFlashWaitForm` 接线：`EnsureFlashWaitForm` / `ShowFlashWait` / `HideFlashWait` / `ExecuteDeferredTransientAction` 统一协调等待提示生命周期
- 设备管理、屏幕共享、远程同步入口现统一先关闭已有瞬态 UI，再显示轻量等待提示，避免主窗体路径继续分散
- 主界面顶部 / 设备卡片 / 设备列表 / 状态面板回落到快传时，现统一经由 `OpenQuickShareForDevice` 收口，确保先关闭状态面板或其它瞬态 UI，再打开 Overlay
- `HideTransmitOverlay` 增加 `not FOverlayVisible` 保护，避免旧的异步隐藏动作误关掉刚重新打开的 Overlay
- `langs/en-US.ini` / `langs/zh-CN.ini` 新增 `LoadingDevices` 文案，等待提示不再依赖回退英文
- `tests/TestUIForms.pas` 新增 `TFlashWaitForm` 文本与居中定位回归测试；定向复跑 `TestUIForms.TTestUIForms = 18 found / 18 passed / 0 failed`
