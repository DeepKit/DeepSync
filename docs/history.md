# OmniSync 开发历史

**版本**: v1.1.1-dev
**更新时间**: 2026-04-14

---

本文档已拆分为多个文件以便于维护：

| 文件 | 阶段 | 时间范围 |
|------|------|----------|
| [history-phase-1-6.md](history-phase-1-6.md) | Phase 1-6 | 2025-11-27 ~ 2025-12-02 |
| [history-phase-7-9.md](history-phase-7-9.md) | Phase 7-9 | 2025-12-03 ~ 2025-12-12 |
| [history-phase-10-17.md](history-phase-10-17.md) | Phase 10-17 | 2025-12-12 ~ 2025-12-24 |
| [bugfix.md](bugfix.md) | 代码审查 & Bug 修复 | 2026-02-11 ~ 2026-03-27 |
| 本文件 (下方) | Phase 18-107 | 2026-02-11 ~ 2026-04-10 |

---

## 版本摘要

| 版本 | 日期 | 主要功能 |
|------|------|----------|
| v1.0.0 | 2025-12-14 | 初始发布：同步引擎、快传、分享屏幕 |
| v1.1.0-beta.1 | 2025-12-15 | S3 云存储、20 语言支持 |
| v1.1.0-beta.2 | 2025-12-16 | UniBase 集成、百度网盘、OneDrive |
| v1.1.0-rc.1 | 2025-12-24 | 设备预览、弹性容错、健康检查、主题系统 |
| v1.1.0-rc.2 | 2026-02-12 | 文档审计、代码审查、24 个 bug 修复、功能补全、同步引擎优化 |
| v1.1.0-rc.3 | 2026-02-21 | 安全审计、代码质量改进（进行中） |
| v1.1.1-dev | 2026-03-27 | UI 编辑流程集成、Sentry 收口、中文手册重写、测试稳定性修复、Syncthing 管理收口、存储路径对齐、重复任务收口、Syncthing config.xml 回退、远程命令工作流接入、主界面快传/分享屏幕入口统一、对话框 BuildForm 测试化、远程命令弹窗复制回补、对话框 i18n 回退与语言导入刷新、设备管理器 i18n 回退与 UIForms 扩充、Google Drive 主流程、ConnectionManager WebRTC/P2P 后端、分享屏幕 WebRTC/P2P 主路径、分享屏幕 Relay 回落策略显式化、Relay v1 控制面/邀请/session mock 回归、分享屏幕桥接 relay runtime 接线、relay TLS/客户端证书基础、relay host 发现回退、viewer relay 地址发现回退、relay TLS/OpenSSL 错误透传、invitation endpoint fallback 回归、relay 证书发现与 `TSyncthingAPI.ConfigPath=config.xml` 文件路径兼容、分享屏幕设备列表 relay 枚举回退、relay TLS relay-id 前置校验、relay TLS SNI 与证书 relay-id pinning 运行时、同 endpoint relay URL 的 query 合并优先级、非 Windows 屏幕/音频采集编译级降级、非 Windows 直连 TCP 编译级降级、分享屏幕协议/P2P/光标服务编译级清理、分享屏幕 UI 平台能力降级、任务管理/快传/Syncthing API 公共单元编译级清理、原子写入 WinAPI 清理、Syncthing 进程管理 compile-safe 降级、Syncthing 集成测试稳定性恢复与 config.xml `paused` 兼容解析、Syncthing 运行时事件监听解耦、WebRTC signaling/P2P 运行时抽象复用、跨进程 signaling/P2P helper 回归、跨平台基础收口 |

---

## 统计信息

- **代码统计**: 200+ 个源文件, 65000+ 行代码
- **测试文件**: 19 个测试单元
- **测试状态**: 全量 DUnitX 已验证通过 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`
- **功能完成度**: 已完成 Phase 18-107 的阶段归档；当前开放事项已进一步收敛到实时同步事件驱动化、外部 Syncthing 双机验收、关闭期/内存回归与新的外测分发，详见 [tasks.md](tasks.md)
- **Bug 修复**: 近期修复项已统一归档到 [bugfix.md](bugfix.md)

---

## Phase 111: 托盘回收稳定性与实时任务刷新时间可见性修正 — 2026-04-14 ✅ 已完成
- `src/forms/uMainForm.pas` 已新增统一的 `MinimizeToTray` 路径，并把窗口 `OnResize` 接到最小化托盘逻辑；点击最小化或关闭时都会确保主窗体隐藏到托盘，而不是只在关闭路径里零散处理
- `src/core/uTrayIcon.pas` 已补 owner-form 句柄重绑定与托盘图标重加逻辑；`Show` 不再假定第一次 `NIM_ADD` 必胜，而是会在图标丢失或句柄变化后重新补加
- `src/forms/uMainForm.pas` 还把 `local_tasks` 快照更新时间带进了本机同步项；实时任务若长时间没有新同步，列表会同时显示旧的 `最近同步` 与新的 `刷新 hh:nn`，帮助区分“空闲监听”与“界面没更新”

## Phase 110: 实时局域网同步 `LastSync` 状态修正与空闲监听文案校准 — 2026-04-14 ✅ 已完成
- `src/core/uTaskManager.pas` 已把本地同步完成回调的成功分支统一补上 `LastSync := Now`；这不仅覆盖手动同步，也覆盖实时任务的增量完成，修复“agent 明明还在跑增量同步，但 UI 的最近同步时间一直停在首次后台扫描完成时刻”的错觉
- `src/forms/uMainForm.pas` 与 `langs/zh-CN.ini` / `langs/en-US.ini` 已把实时任务空闲监听态文案从“正在监听文件变化”调整为更准确的“监听中，等待文件变化 / Watching, waiting for changes”，避免把空闲等待误读成持续忙碌
- `tests/TestTaskManager.pas` 新增实时任务回归：创建最小源/目标目录、启动 realtime、修改源文件并校验目标内容与 `LastSync` 一起推进，防止后续再把增量完成时间戳漏掉

## Phase 109: UniBase 标准化收口与 TaskManager 测试稳定性修复 — 2026-04-14 ✅ 已完成
- `src/forms/uMainForm.pas` 与 `OmniSync.ScreenAgent.dpr` 已停止在发布态启动链路中主动执行 `ImportLanguageFiles`；`src/core/uLanguageImporter.pas` 现仅在 `I18n.AllowRuntimeImport=1` 时才允许运行期导入，发布态语言真源正式收口到 `I18nTexts`
- `src/core/uTaskManager.pas` 已移除 `local_task_runtime.json` 的运行态读写；启动时只做一次性迁移，把旧 JSON 中的恢复意图写回 DB2 `sync_tasks.auto_resume` 后删除旧文件，`RestorePersistedLocalTasks` 现只从数据库恢复
- `src/core/uStoragePaths.pas`、`src/core/uSyncthingProcess.pas`、`src/core/uSyncthingAPI.pas`、`src/core/uSyncthingRelay.pas`、`src/core/uHealthCheck.pas` 已把 Syncthing 的 `ConfigPath` / 证书查找 / 健康检查统一收口到 UniBase 管理目录与系统标准目录；EXE 邻近目录猜测已从主运行路径移除
- `src/core/uSyncEngine.pas` 与 `src/core/uDelayedDelete.pas` 已删除 Registry 兼容读取，只保留 `Sync.GlobalExcludeRules` 与 `Recycle.RetentionDays` 的 UniBase 配置来源
- `src/core/uSyncDatabase.pas` 已把 `sync_tasks` / `cloud_tasks` 主要 CRUD 切到 `UniBase.DB.DoQry`，并补齐 SQLite `last_insert_rowid()` 回读；同时修复 `preset_id` 为空时的参数绑定问题，统一改成 `NULLIF(:preset_id, 0)`，避免 `AddLocalTask` 因 DoQry 绑定失败返回 `nil`
- `src/core/uSyncDatabase.pas` 还关闭了 OmniSync 当前 SQLite 场景下的 DoQry prepared statement pooling，并在连接建立时清空旧池，修复短生命周期连接重建后复用失效 `TFDQuery` 导致的 `Connection is not defined` 交叉污染
- `tests/TestTaskManager.pas` 与 `tests/TestTaskManagerSmoke.pas` 已改用 `TGUID.NewGuid` 生成隔离目录；`src/core/uTaskManager.pas` 的 `DeleteRemoteTask` 也已区分“真实 Syncthing folder 删除失败”和“尚未落地到 Syncthing 的占位任务删除”，避免测试与占位任务场景被误拦截
- 已重新验证：
  - `cmd /c compile_check.bat`
  - `cmd /c tests\build_tests.bat`
  - `bin\Win64\Debug\OmniSyncTests.exe --run:TestTaskManager --consolemode:verbose`
  结果：主工程可编译，`TestTaskManager = 29/29` 全部通过；完整测试套件仍存在长时间未退出用例，已转入 `tasks.md` 继续跟进

## Phase 108: Agent 回调队列收口、启动等待光标压缩与托盘命令修正 — 2026-04-10 ✅ 已完成
- `uSyncthingAPI.pas` 已把 `TSyncthingEventListenerThread` 的事件/错误回调切成可配置分发模式；在 agent/headless 场景下会直接在线程内分发，不再强制 `Queue` 回主线程，从而继续收窄 `OmniSync.Agent.exe` 的 `Invalid pointer operation / Access violation` 入口
- `uMainForm.pas` 已把延迟语言初始化改成轻量文本刷新优先，不再在首屏后立刻同步刷新整套任务/设备运行态；本机最新 startup trace 显示 `Deferred init-language` 已从此前的 10~60 秒级降到约 `1ms`
- `uTrayIcon.pas` 已修复托盘子类窗口过程误吞普通 `WM_COMMAND` 的问题，只有托盘菜单命令才会被消费；其余命令会交回原 FMX 窗口过程，避免主界面点击后的异常行为
- `uMainForm.pas` 还为主窗体、主标签、同步标签、滚动/列表容器统一关闭了多余交互手势，日志 memo 只保留滚动所需手势，继续降低“点击界面即异常放大/最大化”的风险
- `OmniSync.Agent.dpr` 又补了一层进程级兜底：运行时会写入 `data\agent-runtime.log`，并把主线程未处理异常落盘，避免 agent 再次异常退出时“没有任何线索”
- 本轮已重新编译 `OmniSync.dproj` 与 `OmniSync.Agent.dproj` 的 `Release Win64`；本机 smoke 运行时看到 `OmniSync.exe` 与 `OmniSync.Agent.exe` 工作集约 `75MB/72MB`，且 `%TEMP%\OmniSync_Agent_unhandled.log` 未出现新的未处理异常

## Phase 107: 重复同步抑制、设置页 Syncthing 启动补齐与运行态 smoke 验证 — 2026-04-10 ✅ 已完成
- `uSettingsForm.pas` 已把“读取机器 ID / 启动 Syncthing”两条后台线程改成安全异步引用，不再直接捕获 `Self` 回写 UI；同时新增设置页 `运行` 按钮，允许用户在手工指定 `Syncthing.Path` 后直接拉起 Syncthing 并回填机器 ID
- `uSyncEngine.pas` 已为防抖批次增加同路径变更压缩：一次真实文件保存引发的多条 `added/modified/deleted` 现在会先折叠成净变化后再进入 `ExecuteIncremental`，从而减少同一文件在日志中被反复显示为“同步已修改”的概率
- `uTaskManager.pas` 已在同步完成后清空任务 `CurrentFile`，避免后续运行态刷新继续沿用旧文件名，把日志误导成“还是上一文件在重复同步”
- 本机 `Release Win64` 已重新编译并 smoke 启动：`OmniSync.exe` / `OmniSync.Agent.exe` / `OmniSync.ScreenAgent.exe` 均可构建；`tests\build_tests.bat` 继续通过；最新启动跟踪显示主窗体在 `FormCreate end` 后已先出现，而 Agent/Syncthing warmup 再在后续异步路径继续推进
- `uMainForm.pas` 的关闭到托盘逻辑已保留，当前已做“发送关闭消息后主进程仍存活”的本机行为检查；剩余仍待外机人工确认的是窗口视觉隐藏/恢复、托盘菜单退出与双机场景下的重复同步体感

---

## Phase 105: Agent 启动稳定性、首屏响应与 Syncthing 现有实例挂接收口 — 2026-04-09 ✅ 已完成
- `uAgentHost.pas` 已收口为真正的被动懒附着模式：Agent 启动时不再抢先创建 `TTaskManager`，也不会在 IPC 之前自动 `RestorePersistedLocalTasks`，从而修复 `OmniSync.Agent.exe` 启动即触发本地任务恢复、退出期 `Invalid pointer operation / Access violation` 的路径；`TestAgentIPC_Smoke.exe` 已重新验证 `RESULT: PASS`
- `uMainForm.pas` 已为本机任务列表补上按 `taskId` 的原位刷新，避免每次状态变化都 `Clear + rebuild`，从而显著降低同步过程中列表闪烁、鼠标光标跟随闪烁的问题
- `uMainForm.pas` 已恢复实时同步日志中的具体文件名显示，不再把 `SyncEngine.RealtimeFileAdded/Modified/Deleted` 统一洗成 `…`；同时 `功能介绍` 页的卡片最小布局宽度与文本宽度也已放宽，修复说明文字溢出卡片的问题
- `OmniSync.dpr` 与 `uMainForm.pas` 已收口首屏启动路径：主窗体创建前不再同步导入语言包，`FormCreate` 里的本地化初始化也不再顺手触发任务/设备运行态刷新；主界面现在会先显示占位状态，再异步拉起 Agent 与设备连接，避免“第一次启动卡很久才看到窗口”
- `uTaskManager.pas`、`uSyncthingAPI.pas`、`uSyncthingProcess.pas` 与 `uSettingsForm.pas` 已补齐现有 Syncthing 实例挂接链路：`Syncthing.Path` 设置现在真正参与运行时，Agent/主程序会从对应 `config.xml` 自动采纳 API key 与 GUI 地址，并改进“手工指定路径但检测不到已运行 syncthing.exe”的判定回退
- 本轮已重新验证 `tests\build_tests.bat` 通过，`OmniSync.dproj` / `OmniSync.Agent.dproj` 的 `Release Win64` 可编译；`Debug` 主程序也已重新编过，`TestAgentIPC = 11/12` 仅剩既有 `ScreenAgentRespondsToPingInfoAndStop` 退出等待不稳定项，`TestAgentIPC_Smoke.exe` 继续 `PASS`

---

## Phase 106: 实时任务启动补偿扫描串行化与文档归档对齐 — 2026-04-09 ✅ 已完成
- `uTaskManager.pas` 已为实时任务启动后的“后台补偿扫描”增加串行闸门与短暂延后：watcher 仍然先启动并立即接管实时变化，但多个实时任务不会再同时冲进 `ExecuteThrottled`，从而减少大目录并发扫描导致的峰值内存与磁盘抖动
- `uSyncEngine.pas` 已为节流背景扫描单独收紧 `file_states` 预载上限；超过阈值时直接跳过状态图预载，优先控制 Agent 工作集，而不是继续为了 DB cache skip 把大量历史状态一次性搬进内存
- `docs/tasks.md` 已重写为“只保留未完成事项”的当前任务清单；旧的已完成事项已从待办口径移出，统一归档到 `history.md`
- `docs/bugfix.md` 已补录 2026-04-09 这轮修复，包括：
  Agent 启动期非法指针/AV、首屏阻塞、外部 Syncthing 挂接失败、本地任务列表闪烁、同步日志省略文件名、功能介绍卡片溢出，以及本轮新增的“补偿扫描并发导致 Agent 峰值内存偏高”修复项
- 当前剩余重点已进一步收敛到：
  `ReadDirectoryChangesW + USN Journal` 增量追赶、删除 tombstone 持久化、watcher overflow fallback、外部 Syncthing 双机验收，以及新的 friend-test 分发包生成

---

## Phase 91: Agent 写命令迁移与主界面常规写路径切换 — 2026-04-04 ✅ 已完成
- `uOmniIPC.pas` 新增第二批 Agent 命令常量：`agent.task.add-local / update-local / add-remote / update-remote / add-cloud / update-cloud / start / stop / delete`、`agent.device.add / remove`、`agent.syncthing.warmup`
- `uAgentHost.pas` 已正式承接上述任务/设备写命令，并补齐 `TLocalTaskData` / `TRemoteTaskData` / `TCloudTaskData` / `TSTDevice` 的 JSON 解析与返回 DTO
- `uAgentSupervisor.pas` 已新增对应结构化调用接口，主 UI 不再手写写命令 payload；现在 Agent 对 `local / remote / cloud` 三类任务都具备完整读写 authority
- `uMainForm.pas` 常规任务流已切到 Agent authority：覆盖本机同步任务创建/编辑/启停/删除、远程同步创建/导入/启停/删除、云任务写命令，以及添加机器/删除机器、启动阶段 Syncthing warmup；设备操作与服务探测在 Agent 不可用时仍可借轻量本地 `TSyncthingAPI` 保底
- `uMainForm.pas` 还补了 Agent 快照克隆与缓存失效路径，避免 UI 直接借用后台返回对象导致所有权混乱
- `uMainForm.pas` 中残留本地 `TTaskManager` 已进一步退化为未接线兼容残片：主流程不再依赖它恢复任务或持有 Syncthing API，后续只剩最终删除收尾
- `uMainForm.pas` 又进一步把屏幕共享、远程代理 runtime、设备快照、本机设备 ID 与后台设备状态探测从 `FTaskManager.SyncthingAPI` 拆出，统一改走独立 `FLocalSyncthingAPI`
- `uDeviceManagerForm.pas` 已改为内部克隆并自持设备列表，避免调用方释放快照后留下悬空对象
- 已重新执行：
  `cmd /c tests\build_tests.bat`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `OmniSyncTests.exe --run:TestUIForms.TTestUIForms.Test_DeviceManagerForm_LoadDevices_RendersListAndSelection`
- 结果：三端工程与测试工程均可编译；`TestAgentIPC = 3/3` 通过，已覆盖本地任务写命令、云任务写命令与 `agent.syncthing.warmup`

---

## Phase 66: DataDB 持久化收口与遗留 JSON 清理 — 2026-04-02 ✅ 已完成
- `uSyncDatabase.pas` 为 `sync_tasks` 增加 `auto_resume` 字段与迁移逻辑，实时本机同步任务的恢复意图现在直接持久化到数据库
- `uSyncDatabase.pas` 新增 `cloud_tasks` 表及 `Upsert/Delete/GetAll` 接口，云同步任务与凭据不再依赖 `data/cloud_tasks.json`
- `uTaskManager.pas` 已将本机实时任务恢复状态从 `data/local_task_runtime.json` 收口到 `DataDB.sync_tasks.auto_resume`
- `uTaskManager.pas` 已将 `LoadCloudTasks/SaveCloudTasks` 改为数据库读写，并删除源码中的本地/云任务 JSON 持久化与迁移分支
- 已删除当前工作区中的遗留 `data/cloud_tasks.json` 与 `data/local_task_runtime.json`
- 已重新执行 `cmd /c tests\build_tests.bat`，确认当前源码可编译

---

## Phase 67: 主界面懒加载、i18n 收口与远程同步列表对齐 — 2026-04-03 ✅ 已完成
- `uMainForm.pas` 一级页签新增 `功能介绍`，并以轻量卡片形式直接说明同步列表、机器列表、链式代理、快传、分享屏幕与分类日志的产品定位
- `uMainForm.pas` 修复机器列表页顶部按钮与日志窗口五个子标签的空白问题：懒创建控件现在创建时即赋默认文案，并继续参与 `ApplyLocalizedText`
- `uMainForm.pas` 将远程同步任务列表对齐到局域网同步任务的紧凑行样式，补上本地目录、共享标识、设备数、最近同步时间，以及本地目录打开按钮
- `uMainForm.pas` 将设备服务状态、链式代理摘要、顶部状态栏、本机状态等主界面关键 fallback 统一改为中文，减少 `zh-CN` 下残留英文
- `uLanguageImporter.pas` 将 `LANG_IMPORT_VERSION` 升级到 `2.4`，配合 `langs/zh-CN.ini` / `langs/en-US.ini` 新增键，强制重导本轮 UI 文案
- `uMainForm.pas` 继续延后机器列表、日志窗口和功能介绍页的真实挂载，并移除首屏默认占位卡片；同时补回动态状态栏，保证主窗体可编译且首屏更轻
- 已重新执行 `cmd /c tests\build_tests.bat`，确认当前源码可编译

---

## Phase 68: 三进程正式架构决策 — 2026-04-03 ✅ 已确认
- 已正式确认从单体程序切换为三进程架构，不再保留过渡期 `localhost HTTP` 兼容方案
- `OmniSync.exe` 定位为主 UI + 常规交互壳层，继续持有托盘与用户入口，但不再直接持有 `TTaskManager`、`TSyncthingAPI`、`TSyncthingProcess`
- `OmniSync.Agent.exe` 被确定为“任务与同步真相源”，独占 `TTaskManager`、Syncthing 管理、任务数据库写入、远程同步、云同步与链式代理
- `OmniSync.ScreenAgent.exe` 被确定为“屏幕共享真相源”，独占屏幕采集、广播/观看、P2P/WebRTC、Relay 与屏幕共享日志
- 进程通信正式定为“本机命名管道 + JSON 消息”
- 生命周期正式定为：
  启动 UI 时优先拉起 `OmniSync.Agent.exe`；
  `OmniSync.ScreenAgent.exe` 默认按需启动；
  托盘继续归 `OmniSync.exe`
- 后续开发顺序已固定为：
  先建共享 IPC 协议与双后台进程骨架；
  再迁 `TTaskManager + Syncthing API/Process`；
  然后迁屏幕共享 runtime；
  最后把 UI 进程收成纯壳层并重新评估启动内存

---

## Phase 64: 主界面交互与同步恢复收口 — 2026-04-02 ✅ 已完成
- `uAddMachineWizardForm.pas` 改为 `CreateNew` 代码构建路径，修复 `Resource TAddMachineWizardForm not found`
- 新增 `uImportRemoteSyncWizardForm.pas`，把“导入远程同步”收口为两步向导：粘贴命令 -> 预览 -> 导入
- `uMainForm.pas` 中机器列表点击 `同步` 后，远程同步任务现在会创建并立即启动
- 机器列表离线设备已禁用 `快传` / `同步`，避免用户在离线目标上执行无效动作
- `uScreenShareForm.pas` 已移除旧的“查看远程屏幕”下半区显示路径，目标设备列表会排除本机，并允许选择离线设备
- `uScreenShareToolbarForm.pas` 已补拖动支持；`uMainForm.pas` 日志窗口新增 `屏幕共享` 子页签，并汇总屏幕共享日志
- `uTaskManager.pas` 已补关闭期本机实时同步任务恢复意图保留，修复“上次已启动任务二次启动后又变成关闭”的主要持久化缺口
- `uMainForm.pas` 关闭流程由“先隐藏再异步 Close”收口为直接关闭，减少退出期卡住与后续 AV 风险
- 已重新执行 `cmd /c tests\build_tests.bat`，确认当前源码可编译

---

## Phase 65: 测试包发布前 i18n 与文档收口 — 2026-04-02 ✅ 已完成
- `uMainForm.pas` 顶部本机状态已增加第二行链式代理摘要，直接显示未启用 / 待就绪 / 已配置 / 运行中
- `uRemoteProxyTunnel.pas` / `uMainForm.pas` / `uImportRemoteSyncWizardForm.pas` / `uScreenShareForm.pas` 当前引用的语言键已在 `langs/en-US.ini` 与 `langs/zh-CN.ini` 对齐补齐
- 已补主界面动作失败、快传浮层、远程同步导入向导、屏幕共享权限变化、云同步生命周期日志、冲突状态与 Google Drive 新字段的中英文文案
- 已新增 [测试包外测清单.md](测试包外测清单.md)，并在 [Testing.md](Testing.md) 中建立引用，方便直接发给外部测试者
- 已再次执行 `cmd /c tests\\build_tests.bat`；同时完成代码引用语言键对照检查，当前 `en-US.ini` / `zh-CN.ini` 均为 `0 missing`

---

## Phase 18: 文档审计与代码审查 — 2026-02-11
- 交叉验证 docs/ 与源码，修复 7 项失配，更新 10 个文档，删除 9 个冗余文件
- 全量审查 55 个 .pas 文件，发现并修复 12 个 bug (4×P0 + 4×P1 + 4×P2)

## Phase 19: 功能补全 — 2026-02-11
- Unlock 模块默认全功能解锁 (uOmniSyncUnlock.pas)
- 剪贴板快捷键 haQuickSendClipboard — WinAPI 读取剪贴板自动发送
- 分享屏幕增量编码 — CaptureFrame 自动判断关键帧/增量帧，脏矩形广播
- 同步切换快捷键 haToggleSync — 一键暂停/启动所有任务
- 局域网自动同步审查，修复 5 个 bug (1×P0 + 2×P1 + 2×P2)

## Phase 20: 功能树深度审计与同步引擎优化 — 2026-02-11~12
### 20.1 全功能树深度审计
- 覆盖 10 个分支（文件操作/数据库/云存储/快传/分享屏幕/连接/任务/安全/基础设施/UI）
- 修复 3 个问题 (1×P0 + 1×P1 + 1×P2)

### 20.2 稳定性与性能优化
- 传输协议 payload size 上限防护（`MAX_TRANSFER_PAYLOAD`）
- 传输协议端序显式化（统一网络字节序 BE）
- 分享屏幕协议统一/去重（TCP 直连与 P2P 统一使用 uScreenShareProtocol）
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
- 分享屏幕入口现已对齐设备卡片 / 设备列表反馈：`OpenScreenShareForDevice` 支持携带目标设备上下文，`TScreenShareForm.SelectTargetDevice` 可预选目标设备并维持单选行为
- `uMainForm.pas` 已移除对旧 `TQuickShareForm` 的直接依赖；`langs/en-US.ini` 与 `langs/zh-CN.ini` 已补 `ScreenShareTargetFmt` / `StatusPanelOpened`；定向测试验证 `TestTaskManager + TestUIForms = 43 passed / 0 failed`
- `uMainForm.pas` 已把 `TStatusPanelForm` 接入主窗体：状态栏摘要可直接打开悬浮状态面板，任务摘要来自 `TTaskManager.GetAllTasks`，并与 Overlay 共用 `DismissTransientUI`
- 状态面板的文本 / 图片 / 文件快捷入口与拖拽已统一回落到当前 `Quick Transmit Overlay` / 快传链路，避免再次分叉出独立旧路径
- `uFrameQuickTransmit.pas` 补齐无目标设备时的本地化默认标题，避免 Overlay 空目标态反馈不清晰
- `uMainForm.pas` 新增可复用的静态映射方法，便于测试远程命令导入 / 更新数据构造逻辑
- `TestTaskManager.pas` 新增远程命令导入新建 / 更新 / 命令生成载荷回归测试，并验证 `TestTaskManager` 定向套件 `27 passed / 0 failed`

## Phase 35: 主窗体瞬态 UI 状态继续收口 — 2026-03-25 ✅ 已完成
- `uMainForm.pas` 新增 `TFlashWaitForm` 接线：`EnsureFlashWaitForm` / `ShowFlashWait` / `HideFlashWait` / `ExecuteDeferredTransientAction` 统一协调等待提示生命周期
- 设备管理、分享屏幕、远程同步入口现统一先关闭已有瞬态 UI，再显示轻量等待提示，避免主窗体路径继续分散
- 主界面顶部 / 设备卡片 / 设备列表 / 状态面板回落到快传时，现统一经由 `OpenQuickShareForDevice` 收口，确保先关闭状态面板或其它瞬态 UI，再打开 Overlay
- `HideTransmitOverlay` 增加 `not FOverlayVisible` 保护，避免旧的异步隐藏动作误关掉刚重新打开的 Overlay
- `langs/en-US.ini` / `langs/zh-CN.ini` 新增 `LoadingDevices` 文案，等待提示不再依赖回退英文
- `tests/TestUIForms.pas` 新增 `TFlashWaitForm` 文本与居中定位回归测试；定向复跑 `TestUIForms.TTestUIForms = 18 found / 18 passed / 0 failed`

## Phase 36: 对话框 BuildForm 测试化与远程命令复制回补 — 2026-03-25 ✅ 已完成
- `uRemoteCommandDialog.pas`、`uSimpleConfirmDialog.pas`、`uRemoteSyncModeDialog.pas` 现统一走无资源 `CreateNew` 构建，修复 `BuildForm` 提取后运行期 `Resource ... not found` 回归
- `TRemoteCommandDialog` 引入专用对话框窗体，新增弹窗内“再次复制”按钮与提示文本回写；首次复制失败后，用户仍可在模态窗口内显式重试
- `tests/TestUIForms.pas` 补齐远程命令复制按钮状态回归，并保留远程命令 / 简单确认 / 同步模式对话框的布局边界测试
- 定向复跑结果更新为：
  `TestUIForms = 26 found / 26 passed / 0 failed`
  `TestTaskManager + TestTaskManagerSmoke + TestUIForms = 53 found / 53 passed / 0 failed`

## Phase 37: 对话框 i18n 回退与语言导入刷新 — 2026-03-25 ✅ 已完成
- `uRemoteCommandDialog.pas` 与 `uRemoteSyncModeDialog.pas` 新增本地 `Tr/TrFmt` 回退，数据库翻译尚未刷新时不再直接显示 `RemoteCommand.*` / `Common.*` 资源键
- `tests/TestUIForms.pas` 为远程命令弹窗补充复制按钮标题断言，确保无翻译回调场景下仍显示可读文案 `Copy Again`
- `uLanguageImporter.pas` 将语言导入版本提升到 `1.9`，确保升级后会重新导入近期新增文案
- `langs/import_i18n.sql` 追加最近缺失的远程命令与主界面状态面板关键文案（`CopyButton` / `CommandCopied` / `CommandCopyFailed` / `LoadingDevices` / `ScreenShareTargetFmt` / `StatusPanelOpened`），补齐 SQL 回退路径
- 定向复跑 `TestUIForms = 26 found / 26 passed / 0 failed`

## Phase 38: 设备管理器 i18n 回退与 UIForms 扩充 — 2026-03-25 ✅ 已完成
- `uDeviceManagerForm.pas` 新增本地 `Tr/TrFmt` 回退，设备管理器标题、按钮、输入提示、预览状态、校验提示与默认设备名在翻译表未刷新时不再直接显示 `DeviceManager.*` 资源键
- `tests/TestUIForms.pas` 新增 3 个设备管理器无网络 UI 回归：设备列表加载与选择、`GetNewDevice` 默认名称/地址、点击新增后清空输入框
- 已确认 `GetNewDevice` 缺省名称重新回退为可读文案 `Device <ID前7位>`，而不是资源键 `DeviceManager.DeviceDefaultNameFmt`
- 定向复跑结果更新为：
  `TestUIForms.TTestUIForms = 29 found / 29 passed / 0 failed`
  `TestTaskManager.TTestTaskManager + TestTaskManagerSmoke.TTestTaskManagerSmoke + TestUIForms.TTestUIForms = 56 found / 56 passed / 0 failed`

## Phase 39: Google Drive 主流程、ConnectionManager WebRTC/P2P 与跨平台基础收口 — 2026-03-25 ✅ 已完成
- `uGoogleDriveClient.pas` 已按当前 `ICloudStorage` / `ICloudStorageResumable` 约定重写，补齐 OAuth、列表、信息读取、下载、上传、删除、复制、建目录与基础辅助方法
- `uCloudStorageFactory.pas`、`uNewCloudTaskForm.pas`、`uTaskManager.pas` 已把 Google Drive 正式接入云任务创建 / 保存 / 执行主流程，任务配置可加密保存 `clientSecret`，授权跳转统一改走 `TPlatformUtils.OpenURL`
- `uP2PConnection.pas` 修复 UDP 自动绑定后候选端口仍为 `0` 的问题，并补上 signaling register / timeout 容错；`uConnectionManager.pas` 现已接入基于 signaling server 的 offer / answer / poll / hole punching 后端，只会在本地 `LocalDeviceID + SignalingServerURL` 已配置时选择 `ctWebRTC`
- `uOAuthPKCE.pas`、`uPlatformUtils.pas`、`uConnectionManager.pas`、`uSTUNClient.pas` 移除了这轮核心路径中的 Windows-only 依赖，降低 Linux/macOS bring-up 的首轮阻塞
- `tests/TestCloudStorage.pas`、`tests/TestUIForms.pas`、`tests/TestTCPTransfer.pas` 已补 Google Drive / ConnectionManager 回归；已验证：
  `TestCloudStorage.TTestCloudStorageFactory = 7 found / 7 passed / 0 failed`
  `TestUIForms.TTestUIForms = 30 found / 30 passed / 0 failed`
  `TestTaskManager = 27 found / 27 passed / 0 failed`
  `TestTCPTransfer.TTestConnectionManager = 11 found / 11 passed / 0 failed`

## Phase 40: 分享屏幕 WebRTC/P2P 主路径与设置项接线 — 2026-03-26 ✅ 已完成
- `uSyncScreenShare.pas` 现会把本机设备 ID 与 `WebRTC.SignalingServerURL` 配置传入 `TSyncthingScreenShareBridge`
- `uSyncthingRelay.pas` 的 `TSyncthingScreenShareBridge` 已从“仅直连 TCP”扩展为“优先直连 TCP，失败后回退 signaling/P2P”，并在服务端支持 signaling presence / poll 监听
- `uSettingsForm.pas` 新增 WebRTC signaling server URL 设置项，配置已接入读写与 i18n 文案；`uP2PConnection.pas` 追加 `UseStun` 测试开关，并修复“打洞包从临时 UDP client 端口发出，导致连接建立后数据面仍发往错误端口”的问题
- `tests/TestScreenShare.pas` 新增桥接默认状态与 signaling 配置判定回归，`tests/TestTCPTransfer.pas` 新增本地 signaling server `register + offer/answer round-trip` 与本地 `hole punching + data` 成功回归；已验证：
  `TestScreenShare = 33 found / 33 passed / 0 failed`
  `TestCloudStorage.TTestCloudStorageFactory = 7 found / 7 passed / 0 failed`
  `TestUIForms.TTestUIForms = 30 found / 30 passed / 0 failed`
  `TestTaskManager = 27 found / 27 passed / 0 failed`
  `TestTCPTransfer = 33 found / 33 passed / 0 failed`

## Phase 41: 分享屏幕 Relay 回落策略显式化 — 2026-03-26 ✅ 已完成
- `uSyncthingRelay.pas` 新增 relay-aware 设备标签与连接失败原因：`relay://` 设备在无 signaling 配置时会直接返回明确提示；有 signaling 时会记录“正在尝试 WebRTC/P2P 回退”并在失败时返回专用原因，而不是泛化 `ConnectFailed`
- `uScreenShareForm.pas` 现会在设备列表中区分“中继，尝试 WebRTC/P2P”与“中继，需配置信令”，并在用户未配置信令时阻止创建必然失败的观看窗口
- `uScreenViewerForm.pas` 与 `uSyncScreenShare.pas` 已把桥接层的明确失败原因透传到观看端状态栏，避免 relay 场景只看到笼统的“连接失败”
- `langs/*.ini`、`langs/import_i18n.sql` 与 `uLanguageImporter.pas` 已补齐新文案并提升导入版本到 `2.1`；`tests/TestScreenShare.pas` 新增 relay 文案/失败原因回归；已验证：
  `TestScreenShare = 35 found / 35 passed / 0 failed`
  `TestUIForms.TTestUIForms = 30 found / 30 passed / 0 failed`
  `TestTCPTransfer = 33 found / 33 passed / 0 failed`

## Phase 42: 非 Windows 屏幕/音频采集编译级降级 — 2026-03-26 ✅ 已完成
- `uScreenCapture.pas` 现已把 `HWND` 暴露面收敛到 `TCaptureWindowHandle`，并为非 Windows 提供可编译的 stub 实现与 `IsSupported=False` 能力判定，不再因为 `Winapi`/`Vcl.Graphics` 直接卡死目标平台编译
- `uAudioCapture.pas` 为采集与播放两侧新增 `IsSupported`，并在非 Windows 上提供显式 unsupported 降级，而不是依赖 `MMSystem` 直接失败
- `uSyncScreenShare.pas` 与 `uScreenShareServer.pas` 现会在启动广播/音频路径时检查平台能力；非 Windows 下会给出明确日志并早停或关闭音频分支，而不是进入不确定状态
- `langs/*.ini`、`langs/import_i18n.sql` 与 `uLanguageImporter.pas` 已补齐平台降级文案并提升导入版本到 `2.2`；`tests/TestScreenShare.pas` 新增平台能力判定回归；已验证：
  `TestScreenShare = 37 found / 37 passed / 0 failed`
  `TestUIForms.TTestUIForms = 30 found / 30 passed / 0 failed`
  `TestTCPTransfer = 33 found / 33 passed / 0 failed`

## Phase 43: 非 Windows 直连 TCP 编译级降级 — 2026-03-26 ✅ 已完成
- `uSyncthingRelay.pas` 的 `TDirectConnection` 现已将 socket 句柄抽象为 `TDirectSocketHandle`，并增加 `IsSupported`；非 Windows 下不再因为 `Winapi.Winsock2` / `INVALID_SOCKET` / `recv/send` 直接卡死编译
- 直连 TCP 在非 Windows 下当前会显式记录 `DirectTCPUnsupported`，并返回明确降级结果；分享屏幕桥接层因此可以继续保留 P2P/signaling 路径，而不是被直连实现拖垮整个单元
- `langs/*.ini`、`langs/import_i18n.sql` 与 `uLanguageImporter.pas` 已补齐直连 TCP 降级文案并提升导入版本到 `2.3`；`tests/TestScreenShare.pas` 新增 `TDirectConnection.IsSupported` 平台判定回归；已验证：
  `TestScreenShare = 38 found / 38 passed / 0 failed`
  `TestTCPTransfer = 33 found / 33 passed / 0 failed`

## Phase 44: 分享屏幕残余 WinAPI 绑定继续清理 — 2026-03-26 ✅ 已完成
- `uScreenShareProtocol.pas` 已移除对 `Winapi.Windows` 的依赖，协议层时间戳改走跨平台 tick helper；纯协议单元不再因为 `GetTickCount64` 绑定 Windows
- `uSyncScreenShare.pas` 已把主播端光标位置获取从 `GetCursorPos` 切到 FMX `IFMXMouseService.GetMousePos`，并将轮询睡眠统一改为 `TThread.Sleep`
- `uScreenShareServer.pas` 已把对外窗口句柄参数统一收敛到 `TCaptureWindowHandle`，同时移除剩余 `Winapi.Windows` 依赖
- `uP2PScreenShare.pas` 已补平台能力检查；非 Windows 下屏幕采集、音频采集、音频播放会明确记录 unsupported，而不是继续走假可用路径
- 本阶段结果仍是“更多单元可编译 + 更明确降级”，不是已完成的 Linux/macOS 运行期实现；已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 38 found / 38 passed / 0 failed`
  `TestTCPTransfer = 33 found / 33 passed / 0 failed`

## Phase 45: 分享屏幕 UI 平台能力降级继续收口 — 2026-03-26 ✅ 已完成
- `uScreenShareForm.pas` 现会按平台能力禁用广播相关控件；非 Windows 下不会再把开始广播、采集源刷新、帧率/质量调整、音频采集开关伪装成可用
- `uScreenShareForm.pas` 在非 Windows 下刷新采集源时会显式显示 `ScreenCaptureUnsupported`，而不是给出空列表或继续暗示可广播
- `uScreenViewerForm.pas` 现已把“置顶”按钮限制为 Windows 可见，避免非 Windows 下点击后没有任何真实效果
- `Tests/TestUIForms.pas` 已补平台能力 UI 回归，验证广播控件与观看器置顶按钮会跟随当前平台能力变化；已验证：
  `cmd /c tests\build_tests.bat`
  `TestUIForms.TTestUIForms = 32 found / 32 passed / 0 failed`
  `TestScreenShare = 38 found / 38 passed / 0 failed`

## Phase 46: 任务管理与后台轮询公共单元继续清理 — 2026-03-26 ✅ 已完成
- `uTaskManager.pas` 已移除对 `Winapi.Windows` 的依赖；原先仅用于销毁日志、Syncthing 就绪等待的 `GetTickCount64/Sleep` 现统一改走跨平台 tick helper 与 `TThread.Sleep`
- `uQuickShareManager.pas` 的后台扫描线程已不再依赖 `Winapi.Windows.Sleep`
- `uSyncthingAPI.pas` 的事件监听轮询退避已改为 `TThread.Sleep`，不再为了短轮询而引入 Windows-only 依赖
- 本阶段仍然只是“公共单元 compile-safe 清理”，不是 Syncthing 进程管理或系统托盘等平台能力已经移植完成；已验证：
  `cmd /c tests\build_tests.bat`
  `TestTaskManager = 27 found / 27 passed / 0 failed`
  `TestUIForms.TTestUIForms = 32 found / 32 passed / 0 failed`

## Phase 47: 原子写入与 Syncthing 进程管理继续收口 — 2026-03-26 ✅ 已完成
- `uAtomicWrite.pas` 已抽出统一的 `ReplaceTempFile` 辅助函数，移除对 `Winapi.Windows` 单元的直接依赖；Windows 仍保留 `MoveFileExW/MoveFileW` 替换语义，非 Windows 改走 rename-based 替换路径
- `uSyncthingProcess.pas` 的公开接口已改为跨平台类型；Windows 保留既有进程发现 / 启动 / 停止逻辑，非 Windows 下新增 compile-safe stub、常见安装路径探测与明确 unsupported 错误文案，不再因为 `Winapi.*` / ToolHelp / PsAPI 直接把主程序公共路径卡死
- `uTaskManager.pas` 现在会优先检查 Syncthing API 是否已经在运行，并在进程管理不可用时透传 `TSyncthingProcess.LastError`；非 Windows 下不再一律误报“未找到 syncthing.exe”
- `Tests/TestSyncthingManagement.pas` 新增平台能力判定回归；已验证：
  `cmd /c tests\build_tests.bat`
  `TestAtomicWrite = 9 found / 9 passed / 0 failed`
  `TestSyncthingManagement.TTestSyncthingManagement.Test_SyncthingProcess_IsSupported_MatchesPlatform = 1 found / 1 passed / 0 failed`
  `TestSyncthingManagement.TTestSyncthingManagement.Test_SyncthingProcess_DoesNotOwnProcessByDefault = 1 found / 1 passed / 0 failed`
- 当前仍未完成的是非 Windows 的真实 Syncthing 进程管理与完整集成夹具释放路径；`TestSyncthingManagement` 的完整集成用例在当前环境仍会停在 `Manager.Free`，尚未作为通过基线

## Phase 48: Syncthing 集成测试稳定性与 config.xml 解析继续收口 — 2026-03-26 ✅ 已完成
- `uSyncthingAPI.pas` 的事件轮询请求现会保留活动中的 `IHTTPRequest` 句柄，`StopEventListener` 在等待线程退出前会先尝试取消当前长轮询请求，减少退出期纯粹依赖 HTTP 超时返回
- `uSyncthingAPI.pas` 新增 `AutoStartEventListener` 开关；`Tests/TestSyncthingManagement.pas` 的完整集成夹具现通过受控地关闭自动事件监听恢复为稳定回归，不再在 `Manager.Free` 阶段卡死
- `uSyncthingAPI.pas` 的 `GetNodeAttr` 现会在属性缺失时回退读取同名子节点文本，补齐 Syncthing 2.x `config.xml` 中 `<paused>true</paused>` 这类实际格式的兼容解析；`Tests/TestSyncthingManagement.pas` 的配置读取辅助函数同步修正
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestSyncthingManagement = 5 found / 5 passed / 0 failed`
  `TestAtomicWrite = 9 found / 9 passed / 0 failed`
- 当前仍待继续收口的是运行时自动事件监听的无损关闭路径；本阶段恢复的是“受控测试路径下的稳定基线”，不是宣称事件监听退出问题已经彻底解决

## Phase 49: Syncthing 运行时事件监听解耦 — 2026-03-26 ✅ 已完成
- `uSyncthingAPI.pas` 现已把事件监听线程改为独立的 `TSyncthingEventListenerThread`：线程内部只持有 baseURL/apiKey、活动请求与回调副本，不再直接把 `TSyncthingAPI` 对象生命周期绑在长轮询线程上
- `StopEventListener` 现会先请求线程停止、移除已排队回调，再做有限时等待；若请求层仍未及时返回，则线程转为 `FreeOnTerminate` 自清理，不再拖住 `Disconnect` / `Destroy`
- `OnEvent` / `OnError` / `AutoStartEventListener` 现已接入动态生命周期控制：连接后新增订阅者会自动启动监听，移除订阅或关闭自动启动会自动停止监听，减少 `Connect` 后固定常驻线程的耦合
- `Tests/TestSyncthingManagement.pas` 已移除 `AutoStartEventListener := False` 的测试侧绕行，完整集成夹具在自动事件监听开启状态下恢复稳定通过；已验证：
  `cmd /c tests\build_tests.bat`
  `TestSyncthingManagement = 5 found / 5 passed / 0 failed`
  `TestAtomicWrite = 9 found / 9 passed / 0 failed`

## Phase 50: WebRTC signaling/P2P 运行时抽象复用 — 2026-03-26 ✅ 已完成
- 新增 `uP2PSignalingRuntime.pas`，把 signaling client 创建、presence 注册、poll 线程、信令消息标准化等重复逻辑抽成共用运行时，避免 `TConnectionManager` 与 `TSyncthingScreenShareBridge` 继续各自维护一套相近状态机
- `uConnectionManager.pas` 与 `uSyncthingRelay.pas` 现已统一接入该运行时；`LocalDeviceID` / signaling URL 配置变更时会重建 signaling 客户端状态，P2P 连接释放链路也补上回调解绑，降低配置切换后的悬空回调与状态漂移风险
- 两条链路的 `HandleSignalingMessage` 现不再直接在后台 poll 回调里裸调 `SendSignal`；应答发送失败会转为可控错误处理，避免一侧 silent ignore、另一侧直接抛异常的继续分叉
- `Tests/TestTCPTransfer.pas` 新增共用运行时回归，覆盖 `NormalizeSignalMessage`、polling 分发与 reconfigure 后 identity 切换；已验证：
  `cmd /c tests\build_tests.bat`
  `TestTCPTransfer = 36 found / 36 passed / 0 failed`
  `TestScreenShare = 38 found / 38 passed / 0 failed`

## Phase 51: 跨进程 signaling/P2P helper 回归 — 2026-03-27 ✅ 已完成
- `Tests/OmniSyncTests.dpr` 新增 `--p2p-helper` helper 模式；同一个测试可执行文件现在可以在 DUnitX 之外切到独立子进程身份，参与 signaling/P2P 联调
- 新增 `Tests/TestP2PProcessHelper.pas`，在 helper 进程内真实创建 `TSignalingClient + TP2PConnection`，完成 presence 注册、offer->answer 处理、P2P 建连与数据回包
- `Tests/TestTCPTransfer.pas` 新增跨进程自动回归：父进程起本地 mock signaling server，再拉起 `OmniSyncTests.exe --p2p-helper` 子进程，验证“本地 HTTP signaling + 独立子进程 P2P 数据面”的真实往返，不再局限于单进程内的对象互调
- 本阶段完成的是“跨进程 + 真实 signaling 回归”收口，不是宣称 NAT/公网/真正 `relay://` 协议已经完成；已验证：
  `cmd /c tests\build_tests.bat`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
  `TestScreenShare = 38 found / 38 passed / 0 failed`

## Phase 52: Relay 控制面与 mock invitation/session 闭环 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelayProtocol.pas` 新增 `TRelayControlConnection`，补齐 `JoinRelayRequest`、临时 `ConnectRequest -> SessionInvitation` 请求、控制连接后台接收线程，以及 `Ping/Pong`/邀请消息处理
- `TRelayProtocol` 新增 `Build/TryParseJoinRelayRequest`；当前为 mock/insecure relay 测试保留可选 device-id hint，便于在尚未接入公网 relay 所需 TLS/device-id 前先验证控制面与 session 面闭环
- `Tests/TestScreenShare.pas` 的 `TRelayMockServer` 已从“只认 `JoinSessionRequest` 的裸中继”扩展为“控制面 + session 面”组合 mock relay，可模拟 `JoinRelay`、`ConnectRequest`、`SessionInvitation` 与 `JoinSession` 全链路
- `Tests/TestScreenShare.pas` 新增 invitation/session 端到端回归，验证“永久 relay 控制连接收邀请 -> 临时连接申请 session -> 双方进入 session 隧道 -> 原始数据双向收发”的完整闭环；已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 42 found / 42 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是 relay v1 的消息层、控制面与 session 面 mock 基础，不是宣称公网 `relay://` 已可直接使用；剩余开放项明确收敛到 TLS/device-id 接入与生产桥接链路

## Phase 53: 分享屏幕桥接 relay runtime 接线 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 现已把 `TRelayControlConnection + TRelaySessionConnection` 真正接入 `TSyncthingScreenShareBridge`：服务端启动时会按当前 Syncthing 连接里已知的 relay 地址加入对应 relay 控制通道，观看端遇到 `relay://` 地址时会优先尝试控制面 `ConnectRequest -> SessionInvitation -> JoinSession`
- `TSyncthingScreenShareBridge` 新增 relay transport 状态、relay 数据/状态回调与 relay invitation 处理；当 relay session 建立成功后，桥接层的 `Connected` / `Send` / 接收派发都会走真实 relay session，而不再只把 relay 当成“提示后回退 P2P”的死分支
- `Tests/TestScreenShare.pas` 新增桥接层集成回归：使用 mock Syncthing `/rest/system/connections` + mock relay，直接验证“桥接服务端加入 relay 控制通道 -> 观看端对 `relay://` 设备发起连接 -> 双方桥接层经 relay session 双向收发数据”的完整闭环；已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 43 found / 43 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“桥接层已接线到当前 relay runtime”，不是宣称公网 relay 已完成；剩余开放项仍然明确收敛到 TLS/device-id 与真实生产 relay host 发现/接入

## Phase 54: Relay TLS 与客户端证书基础 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelayProtocol.pas` 新增 `TRelayConnectionOptions`，`TRelayControlConnection` / `TRelaySessionConnection` 现已支持可选 TLS、客户端证书与私钥配置
- `TRelayProtocol.TryParseRelayURL` 现会解析 `tls=` / `insecure=` 参数；非 loopback `relay://` 默认按 TLS 处理，测试侧 loopback/mock relay 显式使用 `?insecure=1` 保持明文回归不变
- `src/core/uSyncthingRelay.pas` 新增证书发现逻辑：当 relay 目标要求 TLS 时，桥接层会优先从 Syncthing `configPath` 及常见配置目录查找 `cert.pem/key.pem`，为后续公网 relay device-id 身份接入打基础
- 当前阶段完成的是“TLS/客户端证书基础与本地回归兼容”，不是宣称已经对公网 relay 做过互通验收；已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 43 found / 43 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`

## Phase 55: Relay host 发现回退继续收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 的 `StartRelayListeners` 不再只依赖 `/rest/system/connections`；现在会合并当前在线 relay 地址与 `TSyncthingAPI.GetDevices` 的设备地址，因而在 REST config 不可用时也能通过 `config.xml` 回退发现 relay host
- relay listener 候选现按 `host:port` 去重，避免同一 relay 同时出现在当前连接和设备地址中时重复建立控制连接
- `Tests/TestScreenShare.pas` 新增桥接集成回归，验证“广播端当前连接列表没有 relay，但 `config.xml` 设备地址里有 relay -> 仍可先加入 relay 控制通道 -> 观看端继续经 relay session 双向收发”的完整闭环；已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 44 found / 44 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“真实 relay host 发现前的本地工程回退层收口”，不是宣称公网 relay 已完成互通验收；剩余重点仍是公网 relay 实机互通与更完整的 TLS/device-id 验收

## Phase 56: Relay TLS 错误透传与 invitation fallback 回归 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelayProtocol.pas` 的 `TRelayControlConnection.RequestSession` 现会捕获 TLS/OpenSSL 初始化与连接异常，并统一经 `AErrorMessage` 返回；viewer 路径不再因为 Indy/OpenSSL 异常直接中断，而是能稳定落到 `LastConnectError`
- `Tests/TestScreenShare.pas` 为 `TRelayProtocol.TryParseRelayURL` 补了显式 `tls=1` / `insecure=1` 语义回归，锁定 loopback 与非 loopback 场景下的 TLS 选择规则
- `Tests/TestScreenShare.pas` 的 mock relay 现支持可控 `SessionInvitation` endpoint；新增桥接集成回归覆盖“invitation address/port 为空时回退 control connection host/port”与“TLS relay 失败时 viewer 会拿到非空错误信息”
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 47 found / 47 passed / 0 failed`
  `TestScreenShare.TTestRelayBridgeIntegration = 4 found / 4 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“TLS 错误透传与 fallback 边界自动回归”，不是宣称公网 relay 已完成互通；剩余重点仍然是公网 relay 实机联调与 TLS/device-id 生产验收

## Phase 57: Viewer relay 地址发现回退继续收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 的 `TSyncthingDeviceLocator.GetDeviceAddressEx` 现已在活动连接地址缺失时回退到 `TSyncthingAPI.GetDevices`；viewer 侧会从 device addresses / `config.xml` 中继续选择可用地址，并跳过 `dynamic` 之类无法直用的占位地址
- viewer 地址回退当前会优先选择 `relay://` 地址，再回退到其它可用地址，避免已有 relay 可用时仍被无效占位地址拖偏
- `Tests/TestScreenShare.pas` 新增桥接集成回归，验证“广播端通过活动连接知道 relay，观看端 `/rest/system/connections` 没有目标地址，但 `config.xml` 的 device addresses 里有 relay”时，观看端仍可经 relay session 成功建链并双向收发
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 48 found / 48 passed / 0 failed`
  `TestScreenShare.TTestRelayBridgeIntegration = 5 found / 5 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“viewer 侧 relay 地址发现回退收口”，不是宣称公网 relay 已完成互通；剩余重点仍然是公网 relay 实机互通与 TLS/device-id 生产验收

## Phase 58: Relay 证书发现路径继续收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 的 `TryResolveRelayClientCertFiles` 现已兼容 `ConfigPath` 直接指向 `config.xml` 文件的情况，会自动回退到其所在目录查找 `cert.pem/key.pem`
- 证书发现候选目录已扩展到更接近真实平台的 Syncthing 常见目录，包括 `%LOCALAPPDATA%\\Syncthing`、`%APPDATA%\\Syncthing`、`~/.config/syncthing`、`~/.local/state/syncthing` 和 `~/Library/Application Support/Syncthing`
- `Tests/TestScreenShare.pas` 新增回归，验证 `ConfigPath=config.xml` 文件路径时，viewer 不会再误报“找不到 cert.pem/key.pem”，而会继续进入后续 TLS 失败路径
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 49 found / 49 passed / 0 failed`
  `TestScreenShare.TTestRelayBridgeIntegration = 6 found / 6 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“证书发现路径兼容收口”，不是宣称公网 relay 或 Linux/macOS 真实网络实现已完成；剩余重点仍然是公网 relay 实机互通与 TLS/device-id 生产验收

## Phase 59: 分享屏幕设备列表 relay 枚举回退收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 的 `TSyncthingDeviceLocator.GetConnectedDevices` 现已合并 `/rest/system/connections` 与 `TSyncthingAPI.GetDevices/config.xml` 两类来源：活动连接项缺地址时会自动回填，而仅存在于 device addresses/config 回退中的 relay 设备也会继续进入分享屏幕设备列表
- 该回退仅对 config-only 的 `relay://` 设备补枚举，保留 `Connected=False` 语义，避免把普通离线直连设备误标成在线；同时已补齐 `DeviceName` / `Paused` 元数据合并
- `Tests/TestScreenShare.pas` 新增两条 locator 回归，分别覆盖“connections API 缺设备”与“连接项存在但地址为空”两种场景，锁定后续 UI 列表和桥接层都能稳定拿到 relay 目标
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 51 found / 51 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“screen-share 设备列表对 relay 配置回退的工程收口”，不是宣称公网 relay 已完成互通或 TLS/device-id 验收；剩余重点仍然是公网 relay 实机互通、更完整的 TLS/device-id 生产验收与 NAT-like 自动化验证

## Phase 60: Relay TLS relay-id 前置校验收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 的 `BuildRelayConnectionOptions` 现在会把 TLS relay 的 `host` / `id` 明确收进连接选项，并在 `relay://` URL 缺少 `?id=` 时提前失败，避免 viewer 落到后续网络/TLS 异常才给出模糊错误
- `src/core/uSyncthingRelayProtocol.pas` 的 `TRelayControlConnection.JoinRelay` 现已把 `JoinRelayRequest` 的 device-id hint 限制在 insecure/mock relay 场景；TLS 路径不再继续携带这个仅供 mock 使用的 hint，和现有注释语义保持一致
- `Tests/TestScreenShare.pas` 新增 viewer 回归，验证“TLS relay 有客户端证书但 URL 缺少 `?id=`”时，会在桥接层提前失败并产生日志，而不是继续掉到证书/网络错误
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 52 found / 52 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“relay TLS/device-id 前置约束的本地工程收口”，不是宣称已经完成真实证书 device-id 校验或公网 relay 互通；剩余重点仍然是公网 relay 实机互通、更完整的 TLS/device-id 生产验收与 NAT-like 自动化验证

## Phase 61: Relay TLS SNI 与证书 relay-id pinning 收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelayProtocol.pas` 新增 relay TLS verifier 与专用 SSL handler；`ConfigureTCPClientSecurity` 现在会真正把 `TRelayConnectionOptions.ServerName` 接到 TLS `Host`，让 control/session 连接在 invitation endpoint 变化时仍使用原始 relay host 做 SNI/hostname 上下文
- `TRelayProtocol` 新增 relay-id 归一化与 `SHA-256 -> base32` 编码逻辑；TLS 路径现在会基于对端证书 SHA-256 指纹生成 relay-id 主体，并与 `relay://...?id=` 做 pinning 比对，而不再只是前置检查 URL 里“有没有 id”
- TLS pinning 失败时，连接异常现在会优先透出更具体的 verifier 错误，便于 viewer 侧区分“证书 relay-id 不匹配”和普通网络/OpenSSL 初始化异常
- `Tests/TestScreenShare.pas` 新增两条纯逻辑回归，覆盖 56 位 display relay-id 去 check-digit 归一化，以及固定 SHA-256 向量和 relay-id 的匹配判定
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 54 found / 54 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“relay TLS 客户端侧 SNI 与证书 relay-id pinning 运行时收口”，不是宣称已经完成真实公网 relay 实机互通；剩余重点仍然是公网 relay 实机验证、更完整的生产证书验收与 NAT-like 自动化验证

## Phase 62: Relay URL query 合并优先级收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingRelay.pas` 新增 relay candidate 评分/合并逻辑；当 `/rest/system/connections` 与 `TSyncthingAPI.GetDevices/config.xml` 给出同一 `host:port` 的多个 relay URL 版本时，桥接层现在会优先保留带 `id=` / `token` / TLS 语义更完整的那条，而不是先到先得
- `TSyncthingDeviceLocator.GetConnectedDevices`、`GetDeviceAddressEx` 与 `TSyncthingScreenShareBridge.StartRelayListeners` 现在都已接入同一套合并逻辑，避免“connections API 给了残缺 relay URL，但 config 里其实有完整 query”时，viewer 仍提前报缺少 `?id=`，或 broadcaster 直接跳过 relay listener
- `Tests/TestScreenShare.pas` 新增两条桥接回归，分别覆盖 viewer connect 和 broadcaster listener 两条路径；同时测试夹具写入 `config.xml` 时已补 XML 转义，确保带 `&` 的 relay URL 能真实进入配置回退链路
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestScreenShare = 56 found / 56 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“同 endpoint relay URL 在多来源之间的 query 合并收口”，不是宣称已经完成公网 relay 实机互通；剩余重点仍然是公网 relay 实机验证、更完整的生产证书验收与 NAT-like 自动化验证

## Phase 63: SyncthingAPI `ConfigPath=config.xml` 运行时回退收口 — 2026-03-27 ✅ 已完成
- `src/core/uSyncthingAPI.pas` 现在把 `ConfigPath` 同时视作“目录或 `config.xml` 文件路径”；`GetConfigFilePath`、`LoadApiKey`、`LoadConfigXml`、`SaveConfigXml` 与 API key 装载都已兼容 file-path 模式，而不是继续无脑拼 `config.xml\config.xml`
- 这次收口把前面只在 relay 证书发现层支持的 `ConfigPath=config.xml`，扩展到了 `TSyncthingAPI.GetDevices` 等运行时配置回退链路，避免 relay/device 元数据在 file-path 场景下继续失效
- `Tests/TestSyncthingManagement.pas` 新增两条回归，分别覆盖 `LoadApiKey` 与 `GetDevices` 在 `ConfigPath` 直接指向 `config.xml` 文件时的行为
- 已验证：
  `cmd /c tests\build_tests.bat`
  `TestSyncthingManagement = 7 found / 7 passed / 0 failed`
  `TestScreenShare = 56 found / 56 passed / 0 failed`
  `TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“Syncthing 配置 file-path 运行时回退收口”，不是宣称已经完成公网 relay 实机互通；剩余重点仍然是公网 relay 实机验证、更完整的生产证书验收与 NAT-like 自动化验证

## Phase 64: 外部 Relay 验收入口收口 — 2026-03-27 ✅ 已完成
- `Tests/TestRelayAcceptanceHelper.pas` 新增 `--relay-acceptance listener|requester` helper mode，不纳入默认 DUnitX；现在可以通过环境变量传入 `relay://` URL、客户端证书路径或 `config.xml`/配置目录、目标 device id、payload/ack 与日志路径，直接跑真实公网 relay 验收
- 验收入口固定输出关键日志点：relay URL 解析、证书发现候选、TLS/SNI/relay-id pinning 配置、control join / ConnectRequest、invitation endpoint fallback、session join 与 payload/ack 收发结果
- `Tests/OmniSyncTests.dpr` 现已在 DUnitX 启动前接入 `TryRunRelayAcceptanceMode`，和现有 `--p2p-helper` 一样走独立 helper 路径，不会污染默认回归套
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --relay-acceptance help`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 56 found / 56 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“真实公网 relay 的独立验收入口”，不是宣称已经完成公网 relay 实机互通；剩余重点仍然是拿真实 relay/真实设备证书完成生产验收，以及继续补 NAT-like 自动化验证

## Phase 65: Relay 失败后桥接层 P2P fallback 自动回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增本地 HTTP signaling mock，并补了一条 bridge 级集成回归，覆盖“viewer 先按 `relay://` 地址走 relay control/session，连接失败后自动回退到 signaling/P2P，并在 broadcaster/viewer 双侧切到 `sstP2P` 后继续双向收发”的完整链路
- 该回归不只是测试层补洞；在联调中暴露出 `TSyncthingScreenShareBridge.TryConnectP2P` 的等待循环只盯 `FP2PConnection.Connected`，没把 queued 状态切换/transport activation 纳入成功判定，导致日志里已经出现 P2P 建链，`ConnectToDevice` 仍可能错误返回失败
- `src/core/uSyncthingRelay.pas` 现已在 `TryConnectP2P` 的等待期内主动 `CheckSynchronize`，并把 `p2pConnected` / `sstP2P` 也视为成功信号，避免 bridge 在本地 signaling/回退场景下错过已经建立的 P2P 连接
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 57 found / 57 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“relay 失败 -> P2P fallback”的 bridge 自动化与等待链路收口，不是宣称已经覆盖所有 NAT-like 约束；剩余重点仍然是更接近异机/NAT 的自动化场景，以及真实公网 relay 生产验收

## Phase 66: 直连 TCP 失败后桥接层 P2P fallback 自动回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增一条 bridge 级集成回归，覆盖“viewer 能拿到正常 `tcp://` 设备地址，但连接的 screen-share 端口不可达，随后自动回退到 signaling/P2P，并在 broadcaster/viewer 双侧切到 `sstP2P` 后继续双向收发”的完整链路
- 这条回归复用了本地 HTTP signaling mock 与前一阶段收口过的 `TryConnectP2P` 等待逻辑，当前已把 bridge 层两条最关键的 fallback 主路径都锁住：`relay failure -> P2P` 与 `direct TCP failure -> P2P`
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 58 found / 58 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“直连失败 -> P2P fallback”的 bridge 自动化锁定，不是宣称已经完成更严格的异机/NAT 约束模拟；剩余重点仍然是更接近 NAT 的自动化场景与真实公网 relay 生产验收

## Phase 67: bridge 级跨进程 fallback 自动回归收口 — 2026-03-28 ✅ 已完成
- 新增 `Tests/TestScreenShareBridgeProcessHelper.pas` 与 `OmniSyncTests.exe --screen-share-bridge-helper` helper mode；同一个测试可执行文件现在可以在 DUnitX 之外切到独立 broadcaster bridge 子进程，真实启动 `TSyncthingScreenShareBridge.StartServer`
- `Tests/TestScreenShare.pas` 新增两条 bridge 级跨进程回归：父进程保留 viewer + 本地 mock signaling/connections server，子进程承担 broadcaster bridge，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”和“direct TCP connect 失败 -> signaling/P2P fallback 成功”两条主路径
- 这轮收口顺带修了测试基础设施的两个真问题：bridge helper 原先总超时窗口过短，会在 payload 已经到达后因 fallback 链路较慢而误报失败；临时 helper log 路径只靠时间戳，近同时启动时会撞文件并触发 sharing violation。现在 helper 已改为更长超时、失败写回同一份日志，父测试侧也改为 GUID 日志路径
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 60 found / 60 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge 级跨进程 fallback 自动化”的工程收口，比此前单进程 loopback 更接近 NAT-like 约束，但仍不是公网/NAT/异机网络的最终替代；剩余重点仍然是更逼真的网络约束模拟与真实公网 relay 生产验收

## Phase 68: 保留 host candidate 的 bridge 跨进程 fallback 回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 的本地 signaling mock 不再只有“无脑把候选改成 `127.0.0.1`”这一种模式；现在已支持按测试场景切换是否保留原始 host candidate
- 新增 bridge 级跨进程回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”且 signaling mock 保留原始 host candidate，不再依赖强制 loopback candidate 改写；这让同机父子进程场景下只要能拿到真实本地地址，就会真实走更接近异机的 host candidate 路径
- 这次收口没有改生产 bridge 逻辑，重点是把 NAT-like 自动化从“跨进程 + loopback 重写”再往前推一步，缩小测试约束与真实网络之间的差距
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 61 found / 61 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge 跨进程 fallback 在 preserved host candidate 条件下的自动回归”收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是更严格的候选/网络约束模拟与真实公网 relay 生产验收

## Phase 69: 剥离 loopback candidate 的严格 bridge fallback 回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 signaling mock 现已从简单布尔开关升级为明确的 candidate rewrite mode：可继续把 candidates 改到 `127.0.0.1`，也可保留原值，或显式剥离 loopback candidate
- 新增 bridge 级跨进程严格回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”且 signaling mock 显式去掉 loopback candidate；这让回归不再只是“允许原始 host candidate”，而是能在当前机器暴露非 loopback host candidate 时明确禁止回环捷径
- 为避免把环境能力问题误判成产品缺陷，该严格回归会先探测当前机器是否具备非 loopback host candidate；若没有，则测试会用显式说明结束，而不是把当前环境的网络能力短板伪装成 bridge 失败
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 61 found / 61 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“显式剥离 loopback candidate 的 bridge NAT-like 自动回归”收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是更严格的候选/网络约束模拟与真实公网 relay 生产验收

## Phase 70: signaling 延迟注入的 bridge fallback 回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 `TMockSignalingServer` 现已给 queued signal 带上最早可投递时间，并新增 `DeliveryDelayMs`；`/poll` 在消息未到时前会稳定返回 `204`，不再只能做“立即送达”的理想信令
- 新增 bridge 级跨进程回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”且 signaling mock 注入 `500ms` 级 delivery delay；这让 NAT-like 自动化从 candidate 约束继续推进到时延约束
- 这轮没有改生产 bridge/P2P 逻辑，重点是先把 mock 能力和延迟场景回归锁住；当前 `1000ms` 级别仍会明显逼近现有 `SCREEN_SHARE_WEBRTC_TIMEOUT_MS = 10000` 等待窗，因此下一阶段更适合继续做乱序、选择性延迟与丢失/重试，而不是先继续抬高统一延迟
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedSignaling`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 62 found / 62 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“signaling 延迟注入 + delayed fallback 自动回归”的工程收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是更差网络约束模拟与真实公网 relay 生产验收

## Phase 71: 按信令类型延迟覆写的 bridge fallback 回归收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 `TMockSignalingServer` 现已从“统一 delivery delay”进一步扩展到“按信令类型覆写延迟”；除了全局 `DeliveryDelayMs` 之外，还可单独配置 `offer / answer / candidate / bye` 的投递延迟
- 新增 bridge 级跨进程回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”且 signaling mock 只延迟 `answer`；当前已锁定 `1000ms` 级 delayed-answer 场景，证明 bridge 回退不只扛得住对称慢信令，也能扛住更贴近真实网络的单向慢返回
- 这轮联调顺带暴露出 `Tests/TestScreenShareBridgeProcessHelper.pas` 的新问题：helper 主循环和 bridge log 回调会并发写同一份日志文件，长一点的 delayed signaling 场景下可能触发 sharing violation。现在 helper 已补进程内日志写入串行化，跨进程回归重新恢复稳定
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDelayedAnswerSignaling`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 63 found / 63 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“按信令类型延迟覆写 + delayed-answer fallback 自动回归”的工程收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是信令乱序、选择性丢失/重试与真实公网 relay 生产验收

## Phase 72: dropped-first-offer 恢复与 signaling retry 收口 — 2026-03-28 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 signaling mock 现已支持按信令类型“只丢首条消息”；本轮先补了 dropped-first-answer 与 dropped-first-offer 两条 bridge 级跨进程回归，其中真正暴露生产缺口的是“首条 offer 丢失”
- `src/core/uSyncthingRelay.pas` 的 `TSyncthingScreenShareBridge.TryConnectP2P` 现已在等待窗口内周期性重发 offer；同时 listener 侧新增 cached answer 复用，重复 offer 不再每次都重新 `CreateAnswer` 触发一整轮 STUN / answer 构造
- 这轮还把跨进程 helper 成功后的退出等待窗统一放宽，避免在 retry 场景下把 poll 线程收尾误判成 bridge 回归失败；收口后 dropped-first-offer、delayed signaling、delayed-answer、strict candidate 等跨进程回归已重新稳定
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 65 found / 65 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“首条 offer 丢失后的 bridge recovery + signaling retry”工程收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是更强的乱序、重复丢包/退避重试与真实公网 relay 生产验收

## Phase 73: repeated-offer-loss recovery 与等待窗调优收口 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 signaling mock 现已从“按类型只丢首条消息”继续扩展到“按 `offer / answer / candidate / bye` 类型丢前 N 条消息”；在此基础上新增 `drop-first-two-offers` bridge 级跨进程回归，直接覆盖 `relay connect fail -> P2P fallback success` 的重复丢包恢复路径
- 新回归暴露出另一条真实生产缺口：虽然 viewer 已经会 retry offer，listener 也会复用 cached answer，但 bridge 侧原本只有 10 秒 P2P 等待窗；在“前两条 offer 都丢失”的场景下，本地 signaling/P2P 仍可能因为等待窗过短而在真正建链前先超时失败
- `src/core/uP2PConnection.pas` 现已补 `TSignalingClient.PollOnce`，`src/core/uP2PSignalingRuntime.pas` 现已在单个 polling 周期内批量 drain 已积压的 signaling 消息；`src/core/uSyncthingRelay.pas` 同时把 bridge 级 P2P 等待窗统一放宽到 20 秒，使 repeated-offer-loss recovery 在跨进程 fallback 下重新稳定
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwoOffersDropped`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 66 found / 66 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“重复 offer 丢失后的 bridge recovery + polling drain + 等待窗调优”工程收口，仍不是公网/NAT/异机网络的最终替代；剩余重点依然是更强的乱序、连续多次丢包下的有限重试/退避策略与真实公网 relay 生产验收

## Phase 74: repeated-answer-loss bridge 自动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `drop-first-two-answers` 的 bridge 级跨进程回归，直接覆盖 “relay connect fail -> P2P fallback success” 下连续两条 `answer` signaling 被吃掉后的恢复路径
- 这轮没有再暴露新的生产缺口：viewer 侧现有的 offer retry、listener 侧 cached answer 复用、signaling runtime 单周期批量 drain，以及已经放宽到 20 秒的 bridge P2P 等待窗，已经足以覆盖 repeated-answer-loss recovery
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 67 found / 67 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“重复 answer 丢失自动回归补齐”，说明当前 bridge fallback 对轻度 repeated-offer / repeated-answer loss 已具备自恢复能力；剩余重点依然是更强的信令乱序、更多轮连续丢包与有限重试/退避策略

## Phase 75: out-of-order delayed-answer bridge 自动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 的 `TMockSignalingServer` 现已继续扩展：除了统一/按类型延迟和按类型丢前 N 条消息之外，还支持“首条某类型消息额外延迟”，并且 `/poll` 不再被 FIFO 队头阻塞，而是会优先取第一条已到时消息；这让 mock 终于可以真实制造 out-of-order signaling，而不只是“有延迟但仍严格顺序”
- 在此基础上新增 `out-of-order delayed-first-answer` 的 bridge 级跨进程回归，覆盖“首条 answer 被故意延迟到第二轮 offer retry 之后才到达，第二条 answer 先到并建立连接，旧 answer 随后乱序补到”的恢复路径
- 这轮没有再暴露新的生产缺口：现有的 offer retry、cached answer、signaling runtime 批量 drain 与 20 秒等待窗已经足以覆盖 delayed-first-answer out-of-order recovery，说明当前 bridge fallback 对轻度乱序 signaling 也具备自恢复能力
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 68 found / 68 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 delayed-first-answer out-of-order 条件下的自动回归补齐”；剩余重点依然是更强的乱序组合、更多轮连续丢包与有限重试/退避策略

## Phase 76: out-of-order delayed-offer bridge 自动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `out-of-order delayed-first-offer` 的 bridge 级跨进程回归，覆盖“首条 offer 被故意延迟到第二轮 retry 之后才到达，第二条 offer 先到并建立连接，旧 offer 随后乱序补到”的恢复路径
- 这轮验证的是 listener 侧 cached answer 复用的另一半：不仅 delayed-first-answer 的乱序补到不会打坏已建好的 P2P 链路，delayed-first-offer 的乱序补到同样不会把 bridge 从已建立连接拉回失败或不稳定状态
- 这轮依然没有再暴露新的生产缺口：现有的 offer retry、listener cached answer、signaling runtime 批量 drain与 20 秒等待窗已经足以覆盖 delayed-first-offer out-of-order recovery
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 69 found / 69 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 delayed-first-offer out-of-order 条件下的自动回归补齐”；剩余重点依然是更强的乱序组合、更多轮连续丢包与有限重试/退避策略

## Phase 77: drop + delayed-answer out-of-order 组合扰动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `dropped-first-offer + out-of-order delayed-first-answer` 的 bridge 级跨进程回归，覆盖“首条 offer 丢失后 viewer 触发 retry；第二轮 answer 被故意延迟，第三轮 cached answer 先到建立连接，旧 answer 随后乱序补到”的复合场景
- 这轮验证的不再只是单一扰动，而是 offer 丢失、offer retry、listener cached answer、delayed-first-answer 与 out-of-order delivery 的组合路径；它把当前 bridge fallback 最核心的几条自恢复机制放进了同一条自动回归里
- 这轮仍然没有再暴露新的生产缺口：现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗已经足以覆盖这条复合扰动恢复路径
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 70 found / 70 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 drop + delayed-answer out-of-order 组合扰动下的自动回归补齐”；剩余重点依然是更强的乱序组合、更多轮连续丢包与有限重试/退避策略

## Phase 78: drop + delayed-retried-offer out-of-order 组合扰动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `dropped-first-offer + out-of-order delayed-retried-offer` 的 bridge 级跨进程回归，覆盖“首条 offer 丢失后 viewer 触发 retry；第二轮 offer 被故意延迟，第三轮 offer 先到建链，旧 offer 随后乱序补到”的复合场景
- 这轮把 listener 侧 cached answer 复用再往前推一层：不仅 delayed-first-offer 的单独乱序补到不会打坏连接，在“先丢第一条，再让下一条 retry offer 延迟乱序补到”的复合场景下，bridge 也仍能稳定保持已建好的 P2P 链路
- 这轮依然没有再暴露新的生产缺口：现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗已经足以覆盖这条复合 offer-side 扰动恢复路径
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  结果：`TestScreenShare = 71 found / 71 passed / 0 failed`、`TestTCPTransfer = 37 found / 37 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 drop + delayed-retried-offer out-of-order 组合扰动下的自动回归补齐”；剩余重点依然是更强的乱序组合、更多轮连续丢包与有限重试/退避策略

## Phase 79: drop + delayed-retried-offer + delayed-first-answer 三重扰动回归补齐 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `dropped-first-offer + delayed-retried-offer + delayed-first-answer` 的 bridge 级跨进程回归，覆盖“首条 offer 丢失后 viewer 触发至少两轮 retry；首个未丢的 retried offer 被延迟，首个 answer 也被延迟，连接先由后续重试轮次建立，旧 offer / answer 再晚到”的三重扰动场景
- 这轮验证的是 offer-loss、multi-retry、listener cached answer、delayed-retried-offer、delayed-first-answer 与乱序补到同时叠加时，bridge fallback 是否还会被旧消息回灌打坏；结果表明当前的 offer retry、cached answer 与 signaling runtime 批量 drain 组合仍然足以稳定托住该路径
- 这轮依然没有再暴露新的生产缺口，因此 `bugfix.md` 无新增条目；当前更值得继续推进的是“前 3~4 条 offer / answer 连续丢失后，在 20 秒等待窗内最多还能恢复到什么程度”，以及是否需要把有限重试 / backoff 策略进一步产品化
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndDelayedRetriedOffer_AndDelayedFirstAnswer`
  结果：`1 found / 1 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 drop + delayed-retried-offer + delayed-first-answer 三重扰动下的自动回归补齐”；剩余重点继续收敛到更长连续丢包、有限重试/退避边界，以及更贴近 NAT/异机网络约束的自动化验证

## Phase 80: repeated-offer-loss + repeated-answer-loss 边界回归继续推进 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `first-four-offers + first-four-answers dropped` 的 bridge 级跨进程回归，覆盖“前 4 条 offer 全部丢失；首个成功到达的 offer 之后，前 4 条 answer 继续全部丢失；viewer 依靠后续连续 retry 与 listener cached answer 最终完成建链”的更强 repeated-loss 场景
- 这轮验证把连续 offer-loss 与连续 answer-loss 放进同一条自动回归里，不再只是单边 2 次丢包。按当前 `500ms` resend 间隔计算，这条路径要求 bridge 至少稳定撑到第 8 次 `offer retry` 才能恢复；结果表明现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗仍然足以托住该级别的恢复
- 这轮依然没有再暴露新的生产缺口，因此 `bugfix.md` 仍无新增条目；下一步最有价值的是继续把 repeated-loss 边界往前推到“前 6~8 条 offer / answer 丢失”乃至接近 20 秒等待窗上限，借此决定当前无限等间隔 retry 是否需要显式 max-retry / backoff 策略
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstFourOffersAndFirstFourAnswersDropped`
  结果：`1 found / 1 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 repeated-offer-loss + repeated-answer-loss 复合边界下的自动回归补齐”；剩余重点继续收敛到 20 秒等待窗内更高丢包阶数的恢复上限，以及有限重试/退避策略的产品化决策

## Phase 81: repeated-loss 边界继续推进到 8+8 丢包 — 2026-03-29 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `first-eight-offers + first-eight-answers dropped` 的 bridge 级跨进程回归，覆盖“前 8 条 offer 全部丢失；首个成功到达的 offer 之后，前 8 条 answer 继续全部丢失；viewer 依靠后续连续 retry 与 listener cached answer 最终完成建链”的更重 repeated-loss 场景
- 这轮把 repeated-loss 边界继续往 20 秒等待窗上限推进。按当前 `500ms` resend 间隔计算，这条路径要求 bridge 至少稳定撑到第 16 次 `offer retry` 才能恢复；结果表明现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗仍然足以覆盖该级别的恢复
- 这轮依然没有再暴露新的生产缺口，因此 `bugfix.md` 仍无新增条目；当前最值得继续推进的是再往上试探 `10~12` 级别的 repeated-loss，逼近当前 20 秒窗口内的真实恢复上限，再决定是否要引入显式 max-retry / backoff 策略
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstEightOffersAndFirstEightAnswersDropped`
  结果：`1 found / 1 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 8+8 repeated-offer-loss / repeated-answer-loss 复合边界下的自动回归补齐”；剩余重点继续收敛到更接近 20 秒等待窗上限的 repeated-loss 边界，以及有限重试/退避策略的产品化决策

## Phase 82: repeated-loss 边界继续推进到 12+12 丢包 — 2026-03-30 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `first-twelve-offers + first-twelve-answers dropped` 的 bridge 级跨进程回归，覆盖“前 12 条 offer 全部丢失；首个成功到达的 offer 之后，前 12 条 answer 继续全部丢失；viewer 依靠后续连续 retry 与 listener cached answer 最终完成建链”的更高 repeated-loss 场景
- 这轮把 repeated-loss 边界继续推向 20 秒等待窗的后段。按当前 `500ms` resend 间隔计算，这条路径要求 bridge 至少稳定撑到第 24 次 `offer retry` 才能恢复；结果表明现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗仍然足以覆盖该级别的恢复
- 这轮依然没有再暴露新的生产缺口，因此 `bugfix.md` 仍无新增条目；当前最值得继续推进的是进一步试探 `14~16` 级别 repeated-loss，开始逼近 20 秒窗口的真实恢复上限，再决定是否要引入显式 max-retry / backoff 策略
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwelveOffersAndFirstTwelveAnswersDropped`
  结果：`1 found / 1 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 12+12 repeated-offer-loss / repeated-answer-loss 复合边界下的自动回归补齐”；剩余重点继续收敛到更接近 20 秒等待窗上限的 repeated-loss 边界，以及有限重试/退避策略的产品化决策

## Phase 83: repeated-loss 边界继续推进到 16+16 丢包 — 2026-03-30 ✅ 已完成
- `Tests/TestScreenShare.pas` 新增 `first-sixteen-offers + first-sixteen-answers dropped` 的 bridge 级跨进程回归，覆盖“前 16 条 offer 全部丢失；首个成功到达的 offer 之后，前 16 条 answer 继续全部丢失；viewer 依靠后续连续 retry 与 listener cached answer 最终完成建链”的更高 repeated-loss 场景
- 这轮已经非常接近当前 20 秒等待窗的后段。按当前 `500ms` resend 间隔计算，这条路径要求 bridge 至少稳定撑到第 32 次 `offer retry` 才能恢复；结果表明现有的 offer retry、listener cached answer、signaling runtime 批量 drain 与 20 秒等待窗仍然足以覆盖该级别的恢复
- 这轮依然没有再暴露新的生产缺口，因此 `bugfix.md` 仍无新增条目；当前最值得继续推进的是直接试探 `18~20` 级别 repeated-loss，开始逼近甚至触碰当前 20 秒窗口的真实恢复上限，再决定是否要引入显式 max-retry / backoff 策略
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped`
  结果：`1 found / 1 passed / 0 failed`
- 本阶段完成的是“bridge fallback 在 16+16 repeated-offer-loss / repeated-answer-loss 复合边界下的自动回归补齐”；剩余重点继续收敛到更接近 20 秒等待窗极限的 repeated-loss 边界，以及有限重试/退避策略的产品化决策

## Phase 84: 代码开发结案文档与最终本地回归收口 — 2026-03-30 ✅ 已完成
- 本阶段按“代码开发结案、外部验收待执行”的口径收口：`docs/tasks.md` 已不再保留新的本地开发项，而是把剩余事项明确收敛为公网 relay、真实 Google 账号、Linux/macOS 实机/CI 与人工验收
- `docs/history.md`、`docs/tasks.md`、`docs/CHANGELOG.md` 已同步更新到结案状态；`docs/bugfix.md` 本轮无新增条目，说明 repeated-loss 边界继续上探到 `16+16` 后仍未打出新的生产缺口
- 结案前最后一轮本地可控回归已再次确认：编译仍通过，桥接层最新 `16+16` repeated-loss 极限回归稳定通过，任务管理、原子写、Syncthing 管理、Google Drive factory、UIForms 与 TCPTransfer 关键定向套件全部通过，`--relay-acceptance help` 入口说明可正常输出
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTCPTransfer`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestTaskManager`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestAtomicWrite`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestSyncthingManagement`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestCloudStorage.TTestCloudStorageFactory`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestUIForms.TTestUIForms`
  `bin\Win64\Debug\OmniSyncTests.exe --relay-acceptance help`
  结果：`build_tests.bat` 通过；`TestScreenShare...WithFirstSixteenOffersAndFirstSixteenAnswersDropped = 1/1`、`TestTCPTransfer = 37/37`、`TestTaskManager = 27/27`、`TestAtomicWrite = 9/9`、`TestSyncthingManagement = 7/7`、`TestCloudStorage.TTestCloudStorageFactory = 7/7`、`TestUIForms.TTestUIForms = 32/32` 全部通过
- 本阶段完成的是“代码开发结案文档与最终本地回归收口”；项目后续剩余工作已明确收敛到外部环境验收与人工验收，而不再是新的本地代码开发

## Phase 85: 远程代理出口 / 代理共享隧道 MVP — 2026-04-01 ✅ 已完成
- 本阶段按真实需求重新开启开发：不直接跳到系统级 VPN，而是先补“消费机借代理机的代理出口”这条更贴近用户场景的能力
- 新增 `src/core/uRemoteProxyTunnel.pas`，在既有 Syncthing direct/relay bridge 之上实现 TCP 多路复用隧道；代理机端负责把隧道流量转发到本机已有代理入口，消费机端负责暴露本地监听端口给分流代理软件使用
- 代理隧道 v1 明确限定为 TCP 字节流转发，不引入虚拟网卡、系统路由注入、DNS 接管、虚拟 IP 或整机 VPN 语义；WebRTC/P2P 也未作为 v1 数据面目标
- `src/forms/uSettingsForm.pas` 已新增代理共享 / 使用配置项；`src/forms/uMainForm.pas` 已接入运行时 `TRemoteProxyRuntimeManager`，设置保存后可自动重载
- 新增 `Tests/TestRemoteProxyTunnel.pas`，用 loopback transport 模拟代理机/消费机两端，覆盖 frame parser 拆包重组，以及“消费机本地监听 -> OmniSync 隧道 -> 代理机本地代理出口 -> 回包”的端到端 mock 回归
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -b -cm:quiet -exit:continue -r:TestRemoteProxyTunnel`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  结果：`TestRemoteProxyTunnel = 2/2` 通过，主程序 Debug Win64 编译通过
- 本阶段完成的是“远程代理出口 / 代理共享隧道 MVP + 设置页接线 + mock 回归”；后续剩余重点已收敛到真实双机 direct/relay 联调、分流规则实机验收，以及是否继续向系统级 VPN 演进

## Phase 86: 主界面页签化与机器列表收口 — 2026-04-02 ✅ 已完成
- 主界面已从堆叠面板收口为一级页签：`同步列表 | 机器列表 | 日志窗口`
- `同步列表` 内已新增二级页签：`局域网同步任务 | 远程同步任务`，远程任务不再继续混在本机同步区
- 顶栏已收口到 `分享屏幕 | 复制本机ID | 设置`，原 `其它电脑` / `粘贴命令` 顶栏入口已移出
- 机器列表已强制切到全宽列表模式，并补上 `复制设备ID` / `删除` 等常驻按钮；“添加机器 / 导入远程同步”已移入机器列表页内
- 一级/二级页签切换时已先显示“正在刷新中...”提示条，再触发对应区域刷新，避免无提示刷新

## Phase 87: 添加机器轻向导、日志分类子页与两处 UI 运行时异常收口 — 2026-04-02 ✅ 已完成
- `src/forms/uAddMachineWizardForm.pas` 新增独立浮动轻向导，机器列表内的“添加机器”已不再绕回旧 `uDeviceManagerForm`；当前流程收口为 `输入设备 ID -> 可选命名 -> 完成并测试连接`
- `src/forms/uMainForm.pas` 已接入向导结果写入 Syncthing 设备配置，并在完成后异步刷新机器列表、记录“已加入 / 已在线 / 等待对端接受”三类测试结果
- 日志窗口已增加二级子页签：`全部 | 同步 | 机器/连接 | 错误`，UI 日志现已按消息类型做基础分流，便于从噪声里直接定位同步问题或机器连接问题
- `src/frames/uFrameQuickTransmit.fmx` 已修复 `BgRectangle.Fill.Color: Invalid property value` 运行时报错；`快传` 覆盖层相关 frame 也补上匿名实例名，减少重复创建时的命名冲突
- `src/frames/uFrameDeviceCard.pas` 已补 `Name := ''`，收口后台刷新时偶发 `A component named FrameDeviceCard already exists`
- 已验证：
  `cmd /c tests\build_tests.bat`
  结果：编译通过

## Phase 88: 三进程底座第一段落地与 Agent IPC smoke — 2026-04-03 ✅ 已完成
- 正式新增三进程共享底座：
  `src/core/uOmniIPC.pas` 定义 JSON request/response/event 协议；
  `src/core/uNamedPipeJsonTransport.pas` 提供 Windows named pipe server/client；
  `src/agents/uAgentHost.pas` / `src/agents/uScreenAgentHost.pas` 提供 `sys.ping / sys.get-info / sys.stop` 最小宿主命令
- 新增两个独立后台工程：
  `OmniSync.Agent.dpr/.dproj` 与 `OmniSync.ScreenAgent.dpr/.dproj`；
  现在 IDE 可以直接分别编译主 UI、任务代理、屏幕代理三份程序
- `src/forms/uMainForm.pas` 已接入 `src/core/uAgentSupervisor.pas`：
  主 UI 启动阶段会先尝试探测命名管道，不通时自动拉起 `OmniSync.Agent.exe`，并记录最小 `get-info` 状态；本轮仍未迁业务，`TTaskManager` 还保留在主进程，当前目标是先把三进程底座跑通
- 运行态补充修复：
  `sys.stop` 现在不再只是返回成功，而会真正驱动 `Agent.exe` / `ScreenAgent.exe` 主循环退出；
  命名管道 server 已从匿名线程改为显式线程类，并补本机宽松安全描述符，解决“管道创建成功但兄弟进程 `CreateFile` 打开被拒绝”的实际连通问题
- 为避免只停留在“能编译”，本轮新增了本地 smoke：
  `tests/TestAgentIPC_Smoke.dpr` 会启动 `OmniSync.Agent.exe`，依次验证 `sys.ping`、`sys.get-info`、`sys.stop` 与进程退出
- 已验证：
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：三份工程与测试工程均可编译，`TestAgentIPC_Smoke.exe` 输出 `PING role=agent reply=pong`、`INFO role=agent ...`、`STOP success=true`、`RESULT: PASS`
- 本阶段完成的是“三进程正式方案从文档确认推进到代码底座可编译、主 UI 可最小拉起、Agent IPC 可运行”；下一步应直接进入 `TTaskManager + Syncthing API/Process` 的正式迁移

## Phase 89: Agent 接入被动只读 TaskManager 快照接口 — 2026-04-03 ✅ 已完成
- `src/agents/uAgentHost.pas` 已从“空宿主”推进到“可按请求懒创建真实 `TTaskManager` 的只读宿主”
- 当前已支持四个只读命令：
  `agent.task.list-local`
  `agent.task.list-remote`
  `agent.device.list`
  `agent.syncthing.get-status`
  返回体统一为 JSON，可直接作为主界面下一步切 IPC 读取的基础契约
- 为避免混合阶段引入双 runtime，本轮刻意没有让 Agent 在启动期自动 `RestorePersistedLocalTasks` 或 `WarmupSyncthing`
  也就是说，当前 Agent 只提供被动快照，不主动接管旧主进程里的任务恢复与 Syncthing 生命周期
- `tests/TestAgentIPC_Smoke.dpr` 已扩展校验范围，现已覆盖：
  `sys.ping`
  `sys.get-info`
  `agent.task.list-local`
  `agent.task.list-remote`
  `agent.device.list`
  `agent.syncthing.get-status`
  `sys.stop`
- 已验证：
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal'`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：Agent/ScreenAgent/测试工程均可编译；smoke 输出 `LOCAL_TASKS count=3`、`REMOTE_TASKS count=0`、`DEVICES count=0`、`SYNCTHING installed=TRUE connected=FALSE running=TRUE`、`RESULT: PASS`
- 本阶段完成的是“Agent 已能提供被动只读任务/设备/状态快照”；下一步应开始把主界面的读取链路切到这些 IPC 接口

## Phase 90: 主界面读取链路接入 Agent 快照 DTO — 2026-04-03 ✅ 已完成
- `src/core/uOmniIPC.pas` 补充 `agent.task.list-cloud`，使 Agent 端任务快照覆盖 `local / remote / cloud`
- `src/agents/uAgentHost.pas` 已接入云任务列表只读命令，后台进程现在可以统一输出三类任务、设备与 Syncthing 状态
- `src/core/uAgentSupervisor.pas` 新增结构化快照解析：
  直接把 Agent JSON 反序列化为 `TOmniTask`、`TSTDevice` 与 `TOmniAgentSyncthingStatus`
  主 UI 不再需要自己散落地读 JSON 字段
- `src/forms/uMainForm.pas` 已加入 Agent 侧缓存：
  `FAgentLocalTasks / FAgentRemoteTasks / FAgentCloudTasks / FAgentDevices / FAgentSyncthingStatus`
  并把 `RefreshLocalTaskList / RefreshRemoteTaskList / RefreshDeviceCards / UpdateTaskSummary / UpdateRemoteTaskSummary / UpdateSelfStatus / UpdateStatusBar / BuildStatusPanelTasks / HandleBackgroundRefreshTimer`
  接到“优先本地 runtime，否则回退 Agent 快照”的双路径读模式
- 这意味着主界面现在已经具备正式的 Agent 读链路，为下一步迁移写命令与移除主进程 `TTaskManager` 直接持有打好了接口层
- 已验证：
  `cmd /c compile_check.bat`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：主程序、测试工程、Agent、ScreenAgent 全部可编译；smoke 继续输出 `RESULT: PASS`
- 本阶段完成的是“Agent 快照从可读 JSON 推进为主界面已可消费的正式读链路”；下一步应直接迁写命令，随后移除主进程内的旧 runtime

## Phase 91: 主窗体残留 TaskManager 死代码删除与 ScreenAgent 最小生命周期接线 — 2026-04-04 ✅ 已完成
- `src/forms/uMainForm.pas` 已正式删除最后一批未接线的 `TTaskManager` 兼容残片：
  `FTaskManager`、`FTaskManagerTasksRestored`、`InitializeTaskManager`、`EnsureTaskManagerReady`、旧任务事件处理器，以及本地任务日志去重辅助函数现已全部移除
- 同轮补掉了一个真实资源问题：`RefreshDeviceCards` 里从 Agent/本地 API 克隆出来的设备列表，之前仍被旧判定条件卡住，导致 `Devices.Free` 不是所有路径都会执行；现在已改为无条件释放
- `src/core/uAgentSupervisor.pas` 新增 `TryGetScreenAgentInfo`，`src/forms/uMainForm.pas` 的屏幕共享入口则会在打开本地窗体前先按需拉起 `OmniSync.ScreenAgent.exe`
- `tests/TestAgentIPC.pas` / `tests/TestAgentIPC_Smoke.dpr` 已补 `ScreenAgent` 的 `sys.ping / sys.get-info / sys.stop` 生命周期覆盖，确保第三进程不再只是“工程骨架可编译”
- 已验证：
  `cmd /c tests\build_tests.bat`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：主窗体残片删除后仍可编译，`TestAgentIPC` 与 smoke 均继续通过
- 本阶段完成的是“UI 主窗体里的旧任务 runtime 残片删除 + ScreenAgent 最小生命周期接线”；下一步应开始把屏幕共享真正的广播 runtime 交给 `ScreenAgent`

## Phase 92: ScreenAgent 广播 runtime IPC 收口 — 2026-04-04 ✅ 已完成
- `src/core/uOmniIPC.pas`、`src/agents/uScreenAgentHost.pas`、`src/core/uAgentSupervisor.pas` 已新增：
  `screen.broadcast.start`
  `screen.broadcast.stop`
  `screen.broadcast.get-status`
  `screen.broadcast.update-settings`
- `uScreenAgentHost.pas` 不再只是最小壳层，而是已经可以在后台进程里持有本地 `TSyncthingAPI` 与 broadcaster `TSyncScreenShare`，并维护广播状态、帧率/码率统计与设置更新
- `uScreenShareForm.pas` 点击“开始分享”时已优先走 `ScreenAgent` IPC，广播端 `TSyncScreenShare` 会尽量交给 `OmniSync.ScreenAgent.exe` 托管；主 UI 当前仍保留本地 viewer 窗体与 broadcaster fallback，方便继续收尾联调
- 同轮还顺手修了一个退出期顺序风险：`uMainForm.pas` 现在会先释放 `FScreenShareForm` 再释放 `FAgentSupervisor`，避免屏幕共享窗体析构期再回调已释放的 supervisor
- `tests/TestAgentIPC.pas` 新增 `ScreenAgentSupportsBroadcastStatusAndSettingCommands`，`tests/TestAgentIPC_Smoke.dpr` 也已补 `SCREEN_BROADCAST_STATUS / SCREEN_BROADCAST_UPDATE` 输出，先把新的 screen-broadcast IPC 契约锁住
- 已验证：
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_BroadcastControls_RespectPlatformSupport --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_TopMostButton_Visibility_MatchesPlatform --consolemode:quiet`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX -ED:\_Progs\02Business\OmniSync\bin\Win64\Debug -N0D:\_Progs\02Business\OmniSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\OmniSync\tests\TestAgentIPC_Smoke.dpr"`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：三份工程与测试工程继续可编译；`TestAgentIPC = 5/5`、定向 `TestUIForms = 3/3` 通过；smoke 已输出 `SCREEN_BROADCAST_STATUS running=FALSE frameRate=15 source=fullscreen` 与 `SCREEN_BROADCAST_UPDATE running=FALSE frameRate=24 jpegQuality=72 source=monitor sourceValue=1`
- 本阶段完成的是“ScreenAgent 已开始正式接管广播 runtime，而不再只是占位进程”；下一步重点继续收敛到 viewer/runtime/log 聚合的最后一段迁移，以及真实双机验收

## Phase 93: ScreenAgent 状态轮询与 viewer 日志聚合继续收口 — 2026-04-05 ✅ 已完成
- `src/forms/uScreenShareForm.pas` 已把上一轮只声明未落地的 `ScreenAgent` 同步尾段补齐：
  当前会定时轮询 `screen.broadcast.get-status` 与 `screen.events.poll`
  并把广播端 FPS/码率、捕获源、光标开关与运行日志回填到分享屏幕窗体和浮动工具条
- 同轮补了一个真实交互护栏：
  `uScreenShareForm.pas` 新增 `FApplyingScreenAgentState`
  用于在 UI 回灌状态时静默 `ComboSource`、帧率/画质滑杆与工具栏光标开关，避免“状态同步 -> 再次触发设置变更 -> 重复发 IPC”的回流噪声
- `src/forms/uScreenViewerForm.pas` 已新增对外日志回调；
  `src/forms/uScreenShareForm.pas` 创建 viewer 时会把观看端 `TSyncScreenShare` 日志重新回流到 `ScreenShareForm -> MainForm` 聚合链，主界面 `屏幕共享` 分类页现在不再只看得到 broadcaster 一侧日志
- `Tests/TestUIForms.pas` 已新增 `Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog`
  锁定“viewer 在 API 未初始化时，状态栏报错与外部日志回调保持一致”这条最小日志聚合约束
- 已验证：
  `cmd /c tests\build_tests.bat`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\OmniSync\src\agents;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX -ED:\_Progs\02Business\OmniSync\bin\Win64\Debug -N0D:\_Progs\02Business\OmniSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\OmniSync\OmniSync.Agent.dpr'`
  `cmd /c 'call "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" && dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\OmniSync\src\agents;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX -ED:\_Progs\02Business\OmniSync\bin\Win64\Debug -N0D:\_Progs\02Business\OmniSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\OmniSync\OmniSync.ScreenAgent.dpr'`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC,Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection,Test_ScreenShareForm_BroadcastControls_RespectPlatformSupport,Test_ScreenViewerForm_TopMostButton_Visibility_MatchesPlatform,Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog --consolemode:quiet`
  结果：主程序、Agent、ScreenAgent 与测试工程继续可编译；smoke 继续 `RESULT: PASS`，定向 `TestAgentIPC + TestUIForms = 5/5` 通过
- 本阶段完成的是“ScreenAgent 广播状态/日志同步与 viewer 日志回流继续收口”；下一步剩余重点更集中到 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 94: `TestUIForms` 本地化断言稳定化 — 2026-04-05 ✅ 已完成
- `Tests/TestUIForms.pas` 中 3 个 `uMainForm` `ui-mock` 用例原先把按钮标题与任务概览文本写死成英文：
  `Test_MainForm_LocalTaskListItem_BuildsFiveButtons`
  `Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption`
  `Test_MainForm_BuildLocalTaskOverviewText_PrefersActiveRealtimeTask`
- 由于当前主界面已经以语言包/中文 fallback 为准，这些用例会把正常的本地化输出误判成回归；本轮已把断言改成“从 `langs/en-US.ini` / `langs/zh-CN.ini` 读取已知值并兼容匹配”，避免再依赖测试单元源码里的非 ASCII fallback 文本
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestUIForms = 36/36`、`TestUIForms + TestAgentIPC = 41/41` 全部通过
- 本阶段完成的是“把遗留英文断言改成语言包兼容约束”；后续若继续扩 `ui-mock` 用例，应默认沿用同一模式，避免再次把本地化差异误记成产品回退

## Phase 95: ScreenAgent lazy status query 与按需启动继续收口 — 2026-04-05 ✅ 已完成
- `src/core/uAgentSupervisor.pas` 已新增 `TryGetScreenBroadcastStatusIfRunning`，让主 UI 可以只探测“后台实例是否已存在、当前是否在广播”，而不会为了读状态先把 `OmniSync.ScreenAgent.exe` 拉起来
- `src/forms/uScreenShareForm.pas` 的 `RefreshFromScreenAgentStatus` 已切到这个 lazy 查询；因此打开分享屏幕窗体、刷新捕获源时，只有在 `ScreenAgent` 本来就在跑的情况下才会恢复广播状态
- `src/forms/uMainForm.pas` 打开分享屏幕窗体时也不再先调用 `EnsureScreenAgentServiceReady`，而只初始化 `uAgentSupervisor`；真正点击“开始分享”时，`screen.broadcast.start` 仍会按原逻辑懒启动后台进程
- `Tests/TestAgentIPC.pas` 已新增 `ScreenAgentLazyStatusQueryDoesNotAutoStartProcess`，锁定“lazy query 不会偷拉起 ScreenAgent”这条约束
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestAgentIPC = 6/6`、`TestUIForms = 36/36`、`TestUIForms + TestAgentIPC = 42/42` 全部通过
- 本阶段完成的是“把 ScreenAgent 从‘打开窗体即拉起’收回到更接近真正按需启动”；下一步仍集中在 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 96: ScreenAgent 失联收口与 named-pipe 重连补强 — 2026-04-05 ✅ 已完成
- `src/core/uAgentSupervisor.pas` 已新增 `TryPollScreenEventsIfRunning`；原有 `TryPollScreenEvents` 仍保留“显式确保 `ScreenAgent` 已运行”的语义，给真正需要拉起后台进程的调用方继续使用
- `src/forms/uScreenShareForm.pas` 的 `PollScreenAgentEvents` 与 `HandleAgentStatusTimer` 已切到只探测现有 `ScreenAgent` 实例：
  如果 agent-managed 广播过程中后台进程消失，现在会走 `HandleScreenAgentUnavailable`
  清空 `FLastScreenAgentEventSequence`
  退出分享态、关闭状态轮询定时器并写入本地化 `ScreenAgentUnavailable` 日志，而不会为了“继续看状态/事件”又把后台进程偷偷拉起来
- `langs/en-US.ini` / `langs/zh-CN.ini` 已补 `ScreenAgentUnavailable` 与 `ScreenAgentUnavailableFmt`，把这条失联路径转成正式可见的用户反馈
- `Tests/TestAgentIPC.pas` 已新增 `ScreenAgentLazyEventPollDoesNotAutoStartProcess`，锁定“lazy event poll 也不会偷拉起 ScreenAgent”这条补充约束
- 同轮还补掉了一个组合回归里暴露出的底层 IPC 竞态：
  `src/core/uNamedPipeJsonTransport.pas` 的 client 侧 `Call`
  现在会在超时窗口内重试 `ERROR_FILE_NOT_FOUND / ERROR_PIPE_BUSY`
  避免 server 在两次请求之间销毁旧 pipe 实例、重建新实例的瞬间，把快节奏调用误报成“系统找不到指定的文件”
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestAgentIPC = 7/7`、`TestUIForms + TestAgentIPC = 43/43` 全部通过
- 本阶段完成的是“把 ScreenAgent 从‘更像按需启动’继续收口到‘失联时也不会被轮询链路误拉起’，并顺手把共享 named-pipe IPC 的短窗口竞态补稳”；下一步仍集中在 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 97: viewer 日志桥关闭期生命周期收口 — 2026-04-05 ✅ 已完成
- `src/forms/uScreenShareForm.pas` 现在会跟踪自己拉起的 `TScreenViewerForm`：
  创建 viewer 时会注册 `FreeNotification`
  viewer 自己关闭时会自动从跟踪表移除
  分享窗体析构时则会逐个清空这些 viewer 的 `OnExternalLog` 并拆掉 free-notification
- 这轮修的是一条真实关闭期风险：
  之前 viewer 由 `Application` 持有、可独立于分享窗体继续存在
  但它的 `OnExternalLog` 仍直接指向 `TScreenShareForm.HandleScreenShareLog`
  如果用户先关掉分享窗体、viewer 后续又产生日志，就可能命中已释放对象的方法指针
- `Tests/TestUIForms.pas` 已新增 `Test_ScreenShareForm_Destroy_DetachesViewerLogBridge`
  锁定“分享窗体析构时会拆掉 viewer 外部日志桥”这条关闭期约束
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestUIForms = 37/37`、`TestUIForms + TestAgentIPC = 44/44` 全部通过
- 本阶段完成的是“viewer 仍暂留主 UI 前提下的关闭期生命周期补强”；下一步仍集中在 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 98: viewer `TSyncthingAPI` 所有权继续收口 — 2026-04-05 ✅ 已完成
- `src/forms/uScreenViewerForm.pas` 的 `SetSyncthingAPI` 已从“直接借用外部实例”改为“克隆配置后本地自持”：
  当前会通过 `ReplaceSyncthingAPI` 新建 viewer 自己的 `TSyncthingAPI`
  同步复制 `BaseURL / ApiKey / ConfigPath / MaxRetries / RetryDelayMs`
  并显式关闭自动事件监听，避免 viewer 继续借用主窗体或分享窗体传入对象的生命周期
- `src/forms/uScreenViewerForm.pas` 析构时现会释放这份本地 `FSyncthingAPI`；
  `ConnectToDevice` 也会在 viewer 侧先确保 `FSyncthingAPI.Connected`
  因而即使外部调用方已经释放或替换自己的 API 实例，viewer 后续连接与关闭流程也不会继续踩到悬空借用
- `Tests/TestUIForms.pas` 已新增 `Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration`
  锁定“viewer 会保留原始 API 配置快照，而不会跟随外部实例后续变更漂移”这条所有权约束
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_Destroy_DetachesViewerLogBridge --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestUIForms = 38/38`、定向 viewer/share 回归 `3/3`、`TestUIForms + TestAgentIPC = 45/45` 全部通过
- 本阶段完成的是“viewer 在仍暂留主 UI 的前提下，继续从外部主窗体/分享窗体生命周期解耦”；下一步仍集中在 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 99: 分享窗体 `TSyncthingAPI` 所有权继续收口 — 2026-04-05 ✅ 已完成
- `src/forms/uScreenShareForm.pas` 的 `SetSyncthingAPI` 已从“直接借用主窗体传入实例”改为“按配置克隆后窗体自持”：
  当前会复制 `BaseURL / ApiKey / ConfigPath / MaxRetries / RetryDelayMs`
  并将自动事件监听保持关闭，避免分享窗体继续依赖主窗体那份本地 `TSyncthingAPI` 的生命周期
- `src/forms/uScreenShareForm.pas` 同时新增了按需重连护栏：
  `RefreshConnectedDevices`
  本地广播 `BtnStartStopClick`
  与观看端入口 `BtnConnectClick`
  现在都会先确保这份本地 API 已连接，再继续做设备连接探测、广播或观看建链
- 为了避免在“本地 broadcaster 仍在运行”时误替换 runtime 正在使用的 API，`uScreenShareForm.pas` 对重复注入做了等价配置判定；
  若当前分享窗体已持有等价配置，或本地 broadcaster 仍在运行，则不会为了再次打开同一窗体而强行替换底层 API 实例
- `Tests/TestUIForms.pas` 已新增 `Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration`
  锁定“分享窗体会保留自己的 API 配置快照，而不会跟随外部实例后续变更漂移”这条所有权约束
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_Destroy_DetachesViewerLogBridge --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestUIForms = 39/39`、定向分享/观看回归 `4/4`、`TestUIForms + TestAgentIPC = 46/46` 全部通过
- 本阶段完成的是“分享窗体在仍暂留主 UI 的前提下，继续从主窗体本地 API 生命周期解耦”；下一步仍集中在 viewer runtime 真正外移、真实双机验收与关闭期/内存回归

## Phase 100: viewer runtime seam 抽离 — 2026-04-05 ✅ 已完成
- 新增 `src/core/uScreenViewerRuntime.pas`，把 viewer 侧真正的 transport/runtime 职责先从窗体里拆了出来：
  当前由这个新单元统一持有 viewer 自己的 `TSyncthingAPI` 克隆、
  `TSyncScreenShare` runtime、
  以及 `ConnectToDevice / Disconnect` 与 frame/log/state/stats/cursor 回调接线
- `src/forms/uScreenViewerForm.pas` 现在已从“同时负责窗体 + runtime”收口为更轻的 UI 壳层：
  窗体只保留窗口位置、全屏/置顶、状态栏文本与 `TScreenCursorOverlay`
  viewer runtime 则委托给 `TScreenViewerRuntime`
  这也让后续如果要把 viewer 真正迁到 `ScreenAgent`，可以先迁 runtime seam，再决定窗体宿主或图像桥方案
- 这轮还顺手给新 seam 补了专门测试：
  `Tests/TestScreenViewerRuntime.pas` 已新增 `RuntimeConnectWithoutAPIReportsError` 与 `RuntimeSetSyncthingAPIClonesConfiguration`
  用来直接锁定 viewer runtime 自己的 API 准备失败与配置克隆行为，而不只依赖 FMX 窗体侧间接覆盖
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestScreenViewerRuntime --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_TopMostButton_Visibility_MatchesPlatform --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_Destroy_DetachesViewerLogBridge --run:TestUIForms.TTestUIForms.Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration --run:TestUIForms.TTestUIForms.Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestUIForms --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestScreenViewerRuntime,TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：`TestScreenViewerRuntime = 2/2`、viewer 相关定向回归 `5/5`、`TestUIForms = 39/39`、`TestScreenViewerRuntime + TestUIForms + TestAgentIPC = 48/48` 全部通过
- 本阶段完成的是“先把 viewer runtime 从 FMX 窗体里拆出来”；下一步若继续推进 `ScreenAgent` 接管 viewer，关键设计点已收敛到 `OmniSync.ScreenAgent.exe` 的宿主形态选择，而不再是 `TScreenViewerForm` 内部职责混杂

## Phase 101: ScreenAgent viewer headless IPC 起步 — 2026-04-05 ✅ 已完成
- `src/agents/uScreenAgentHost.pas` 已为 viewer 补上第一版 headless session/status 托管：
  当前 `ScreenAgent` 现在也会持有自己的 `TScreenViewerRuntime`
  并新增 `screen.viewer.get-status / screen.viewer.start / screen.viewer.stop`
  其中 `screen.viewer.start` 会先做 payload 校验，空 `deviceId` 会稳定返回 `screen viewer deviceId is required`
  `screen.viewer.get-status` 与 `screen.viewer.stop` 则在 idle 态下也始终可安全调用
- `src/core/uAgentSupervisor.pas` 已补 viewer 侧结构化入口：
  新增 `TOmniScreenViewerStatus`
  以及 `TryStartScreenViewer`、`TryGetScreenViewerStatusIfRunning`、`TryGetScreenViewerStatus`、`TryStopScreenViewer`
  这样下一步无论 UI 最终切到 FMX viewer host 还是图像桥，都已有统一的 ScreenAgent viewer IPC 抽象可复用
- `tests/TestAgentIPC.pas` 已新增 `ScreenAgentSupportsViewerStatusAndControlCommands`
  用来锁定三条最小 viewer IPC 契约：
  idle 时 `screen.viewer.get-status` 成功、
  空 `deviceId` 的 `screen.viewer.start` 确定性失败、
  idle 时 `screen.viewer.stop` 仍成功并保持 idle
- 已验证：
  `cmd /c tests\build_tests.bat`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC.TTestAgentIPC.ScreenAgentSupportsViewerStatusAndControlCommands --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestScreenViewerRuntime,TestUIForms,TestAgentIPC --consolemode:quiet`
  结果：viewer IPC 定向 `1/1`、`TestAgentIPC = 8/8`、`TestScreenViewerRuntime + TestUIForms + TestAgentIPC = 49/49` 全部通过
- 本阶段完成的是“先把 viewer runtime seam 真正接到 ScreenAgent 的 headless IPC 上”；下一步仍是把主 UI 观看端真正切到这层新契约，并在“FMX viewer 宿主”与“无窗体 runtime + 图像桥”之间做最终路径选择

## Phase 102: viewer lazy-query 与 smoke 对齐 — 2026-04-05 ✅ 已完成
- `tests/TestAgentIPC.pas` 已新增 `ScreenAgentLazyViewerStatusQueryDoesNotAutoStartProcess`
  用来锁定 `TOmniAgentSupervisor.TryGetScreenViewerStatusIfRunning`
  在 `ScreenAgent` 尚未运行时不会为了“只看一眼 viewer 状态”而偷偷拉起后台进程
- `tests/TestAgentIPC_Smoke.dpr` 也已把 viewer IPC 冒烟输出补齐：
  当前会额外打印
  `SCREEN_VIEWER_STATUS`
  `SCREEN_VIEWER_START_EMPTY`
  `SCREEN_VIEWER_STOP`
  这样手工 smoke 也能覆盖 viewer 的 idle 状态、空 `deviceId` 校验和 stop-idle 合同
- 已验证：
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC.TTestAgentIPC.ScreenAgentLazyViewerStatusQueryDoesNotAutoStartProcess --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestScreenViewerRuntime,TestUIForms,TestAgentIPC --consolemode:quiet`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX -ED:\_Progs\02Business\OmniSync\bin\Win64\Debug -N0D:\_Progs\02Business\OmniSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\OmniSync\tests\TestAgentIPC_Smoke.dpr"`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：viewer lazy-query 定向 `1/1`、`TestAgentIPC = 9/9`、`TestScreenViewerRuntime + TestUIForms + TestAgentIPC = 50/50` 全部通过；smoke 已新增输出 `SCREEN_VIEWER_STATUS running=FALSE connected=FALSE deviceId= port=9528`、`SCREEN_VIEWER_START_EMPTY success=false error=screen viewer deviceId is required` 与 `SCREEN_VIEWER_STOP running=FALSE connected=FALSE deviceId=`
- 本阶段完成的是“把 viewer headless IPC 的 no-autostart 约束和 smoke 输出一起补齐”；下一步仍是把主 UI 观看端真正切到这层新契约，而不只是让契约单独可测

## Phase 103: viewer frame bridge 与主 UI 接线 — 2026-04-05 ✅ 已完成
- 已正式确定 viewer 迁移路径采用“headless runtime + 图像桥”，而不是在 `ScreenAgent` 内继续尝试 FMX viewer 宿主：
  `src/core/uOmniIPC.pas` 新增 `screen.viewer.get-frame`
  `src/core/uAgentSupervisor.pas` 已补 `TOmniScreenViewerCursorInfo`、`TOmniScreenViewerFrame`、viewer start/target/frame payload helper、`FillScreenViewerFrameFromPayload`
  并新增 `TryGetScreenViewerFrameIfRunning`
- `src/agents/uScreenAgentHost.pas` 现已按 `deviceId` 托管多路 headless viewer session：
  每个 session 都持有自己的 `TScreenViewerRuntime`
  `screen.viewer.get-frame` 会回传 base64 帧图像、帧序号、光标序号与 cursor overlay 增量
  同时本轮还顺手补掉了两个真实收口点：
  一是把 `TScreenViewerSession` 的完整声明移回接口区，修复 `OmniSync.ScreenAgent.dproj` 的编译断点；
  二是把 `HandleCommand` 的 payload 读取改成安全 `TJSONValue -> TJSONObject` 判定，修复 idle `screen.viewer.get-status / get-frame / stop` 在无 payload 请求下会掉成空响应的问题
- `src/forms/uScreenViewerForm.pas` 已把 UI 观看端真正接到这层新契约：
  当前会优先走 supervisor 管理的 viewer status/frame 轮询并渲染 `ImageScreen.Bitmap`
  光标 overlay 也会消费 `ScreenAgent` 回传的 cursor 增量
  若 agent-managed viewer 路径不可用，窗体仍保留本地 `TScreenViewerRuntime` fallback，避免把现有 UI 直接锁死
- `src/forms/uScreenShareForm.pas` 的 viewer connect 路径也已继续收口：
  只要 `FAgentSupervisor` 存在就允许打开 viewer
  会把 supervisor 注入 `TScreenViewerForm`
  若本地 `TSyncthingAPI` 可用则继续作为 fallback 注入
  并避免同一设备被重复打开多个 viewer 窗口
- `tests/TestAgentIPC.pas` 已新增
  `ScreenAgentSupportsViewerFrameQueryWhenIdle`
  `ScreenAgentLazyViewerFrameQueryDoesNotAutoStartProcess`
  用来锁定 viewer frame bridge 的 idle 合同与 no-autostart 行为；
  `tests/TestAgentIPC_Smoke.dpr` 也已新增 `SCREEN_VIEWER_FRAME`
- 已重新执行：
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestScreenViewerRuntime,TestUIForms,TestAgentIPC --consolemode:quiet`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX;System.Net -UD:\_Progs\02Business\OmniSync;D:\_Progs\02Business\OmniSync\src\core;D:\_Progs\02Business\OmniSync\src\frames;D:\_Progs\02Business\OmniSync\src\forms;D:\_Progs\02Business\UniBase\Core;D:\_Progs\02Business\UniBase\FMX -ED:\_Progs\02Business\OmniSync\bin\Win64\Debug -N0D:\_Progs\02Business\OmniSync\bin\Win64\Debug\dcu -DDEBUG D:\_Progs\02Business\OmniSync\tests\TestAgentIPC_Smoke.dpr"`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：`TestAgentIPC = 11/11`、`TestScreenViewerRuntime + TestUIForms + TestAgentIPC = 52/52` 全部通过；smoke 已确认输出 `SCREEN_VIEWER_STATUS`、`SCREEN_VIEWER_FRAME`、`SCREEN_VIEWER_START_EMPTY`、`SCREEN_VIEWER_STOP`
- 本阶段完成的是“把 viewer 从 status-only IPC 推进到真正可供 UI 消费的 frame bridge，并在保留本地 fallback 的同时把主观看链路切到 ScreenAgent”；下一步重点已收敛到真实双机验收、关闭期/内存回归，以及在验收稳定后评估是否继续下收本地 fallback

## Phase 104: named-pipe handler 异常加固与 viewer 错误透传收尾 — 2026-04-05 ✅ 已完成
- `src/core/uNamedPipeJsonTransport.pas` 已继续补强共享 named-pipe transport：
  当前会把 per-request handler 抛出的异常转换成正式 JSON error response，而不是让 client 收到空响应或直接打断 server 线程；
  同时在 server loop 外层也补了兜底，避免单次异常导致整个服务循环意外中断
- `tests/TestNamedPipeJsonTransport.pas` 已新增独立回归：
  一条用例锁定基本 round-trip response；
  另一条用例锁定“handler 抛异常后仍返回 JSON error，且 server 后续请求继续可用”
  `Tests/OmniSyncTests.dpr` 也已把该单元接入测试工程
- `src/forms/uScreenViewerForm.pas` 已把 viewer 连接失败路径继续收口：
  `ConnectToDeviceViaScreenAgent` 现在会保留 `ScreenAgent` 原始失败原因到 `FAgentLastError`
  `ConnectToDevice` 在没有本地 fallback API 时会直接展示这条原始 agent 错误，而不再统一掩盖成 `APINotInitialized`
  若当前存在本地 fallback API，则会先记录 `ScreenAgentViewerStartFailedFallbackFmt` 日志，再明确回退到本地 runtime
- `langs/en-US.ini` / `langs/zh-CN.ini` 已新增 `ScreenAgentViewerStartFailedFallbackFmt`
  `src/core/uLanguageImporter.pas` 也已将 `LANG_IMPORT_VERSION` 从 `2.4` 升级到 `2.5`，确保本轮 viewer fallback / 错误透传文案被强制重导
- 已重新执行：
  `cmd /c tests\build_tests.bat`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.ScreenAgent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestNamedPipeJsonTransport --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestNamedPipeJsonTransport,TestScreenViewerRuntime,TestUIForms,TestAgentIPC --consolemode:quiet`
  `bin\Win64\Debug\TestAgentIPC_Smoke.exe`
  结果：`TestNamedPipeJsonTransport = 2/2`、`TestAgentIPC = 12/12`、组合回归 `55/55` 全部通过；smoke 继续输出 `SCREEN_VIEWER_STATUS / SCREEN_VIEWER_FRAME / SCREEN_VIEWER_START_EMPTY`，最终 `RESULT: PASS`
- 本阶段完成的是“把共享 IPC transport 的异常面补稳，并把 viewer agent-path 失败时的真实错误保留下来”；到这一轮为止，本地代码可完成的重构收尾已基本闭环，剩余重点主要转为真实双机验收、关闭期/内存回归与代理共享外测联调

## Phase 105: agent headless queued-callback 泵修复 — 2026-04-13 ✅ 已完成
- `OmniSync.Agent.dpr` 已补上 headless 主循环的 `CheckSynchronize(0)`：
  `Host.Start` 后立即泵一次；
  主循环每轮在 `Sleep(25)` 前泵一次；
  退出 `Host.Free` 前再泵一次；
  这样拆分后的 agent 也能像原 GUI 主进程一样消费 `TThread.Queue` 收尾回调，不再把实时本机同步长期卡在 `preparing`
- `tests/TestAgentIPC.pas` 已新增：
  `AgentRealtimeLocalTaskLeavesPreparingState`
  用来锁定“经 agent 启动的 realtime local task 必须离开 `preparing`，推进到 `watching-and-scanning` 或 `none`”这一合同
- 已重新执行：
  `cmd /c "call ""D:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat"" && msbuild OmniSync.Agent.dproj /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal"`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe -cm:Verbose --exitbehavior:Continue --run:TestAgentIPC.TTestAgentIPC.AgentSupportsLocalTaskWriteCommands`
  `bin\Win64\Debug\OmniSyncTests.exe -cm:Verbose --exitbehavior:Continue --run:TestTaskManagerSmoke.TTestTaskManagerSmoke`
  `bin\Win64\Debug\OmniSyncTests.exe -cm:Verbose --exitbehavior:Continue --run:TestAgentIPC.TTestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState`
  结果：`AgentSupportsLocalTaskWriteCommands = 1/1`、`TestTaskManagerSmoke = 5/5`、`AgentRealtimeLocalTaskLeavesPreparingState = 1/1` 全部通过
- 本阶段完成的是“把拆分后的 agent 恢复到原先 GUI 宿主具备的 queued callback 消费能力，并为 realtime local task 的状态推进补上自动回归”；下一步重点继续收敛到真实双机外测、非法指针余项与重复同步日志收敛

## Phase 106: realtime watcher 忽略树剪枝与异常自愈 — 2026-04-15 ✅ 已完成
- `src/core/uFileScanner.pas` 已把忽略规则从“仅文件名匹配”升级为“路径段匹配 + 子树剪枝”：
  现在 `.git/bin/obj/node_modules/__pycache__/Debug/Release` 这类目录名会真正命中任意层级路径段；
  扫描阶段一旦命中就直接不再递归进入该目录；
  同时新增 Windows 保留设备路径识别，`nul/con/prn/aux/com1..9/lpt1..9` 会被直接跳过
- `src/core/uFileSystemWatcher.pas` 已把同一套忽略规则接到 watcher 层：
  polling snapshot 不再枚举已排除子树；
  native change 回调也会先过滤已排除路径，减少无意义 debounce 与 UI/日志噪声；
  另外补上 `OnStateMessageEvent`、`EffectiveMode`、`LastError`、`NativeRestartCount` 等运行态信息，为后续 UI 区分“监听中/监听异常/已回退轮询”打底
- `src/core/uNativeFileWatcher.pas` 已继续加固原生监听线程：
  增加 `LastError`；
  `ReadDirectoryChangesW` / `GetOverlappedResult` / 通知解析失败时都会记住具体错误；
  通知缓冲区解析加入边界保护，空文件名直接跳过，避免畸形通知导致线程直接崩掉；
  快速变更统计也修正为基于上一条变更时间，而不是总是把当前变更误判成同一秒内累加
- `src/core/uSyncEngine.pas` 已把 watcher 状态消息接到任务日志，并把忽略规则真正传入 realtime watcher：
  realtime 任务启动前先 `ParseIgnoreRules`
  watcher 使用同一份 `IgnorePatterns`
  `ShouldIgnore` 改为复用 `TFileScanner.PathMatchesIgnorePatterns`
  这样首次全量扫描、增量同步、polling fallback 三条路径的过滤语义终于统一
- `tests/TestSyncIntegration.pas` 已新增：
  `Test_FileScanner_IgnorePatternPrunesDirectorySubtree`
  `Test_FileScanner_ReservedDevicePathIgnored`
  用来锁定这轮目录剪枝和保留设备名过滤行为
- 已重新执行：
  `cmd /c compile_check.bat`
  `cmd /c tests\build_tests.bat`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestTaskManager --consolemode:verbose`
  `bin\Win64\Debug\OmniSyncTests.exe --run:TestTaskManagerSmoke --consolemode:verbose`
  结果：主程序与测试工程均重新编译通过；`TestTaskManager = 30/30`、`TestTaskManagerSmoke = 5/5` 全部通过
- 本阶段完成的是“把实时局域网同步从假排除、假运行、异常后静默失联，推进到真正能剪掉重目录并在 native watcher 异常时自动自愈/回退”；下一步重点转到真实外机复测、UI 上显式展示 watcher 健康状态，以及继续收敛 agent 非法指针余项
