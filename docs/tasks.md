# DeepSync 当前任务

**版本**: `v1.1.1`
**更新日期**: `2026-05-04`
**说明**: 当前所有初始化均汇聚为"DeepBase 标准化入口"。`root.txt` 由 `DeepBase.Manager` 统一管理（发行阶段与 exe 同目录；开发阶段人工填写项目根路径），用于定位数据库文件和 assets 目录；其余路径、数据库访问统一走 DeepBase。
## 当前状??
- 本轮 DeepBase 收口已完成的核心项已归档??`hiDeepDeepDeepDeepDeepStory.md` / `bugfix.md`，包括：
  - 运行??i18n 自动导入退出发布态启动链??  - `local_task_runtime.json` 迁移??DB2 `sync_tasks.auto_resume`
  - Syncthing 配置路径 / 证书路径 / 健康检查统一改走 DeepBase 路径规则
  - `sync_tasks` / `cloud_tasks` 主要 CRUD 已切??`DeepBase.DB.DoQry`
  - `TestTaskManager` / `TestTaskManagerSmoke` 稳定性问题已修复
  - 实时局域网同步的增量完成现在会刷新 `LastSync`，UI 空闲监听态文案也已改??  - 最小化/关闭已统一走托盘回收；实时任务列表会补显示当前快照刷新时间
  - realtime watcher 已补目录树剪枝、Windows 保留设备路径过滤、原生监听异常自动重??回退轮询
- 当前主线??  - 5位专家代码审阅已完成，修复了 16 个关??高优先级问题（线程安全、use-after-free、静默异常吞噬、测试质量）
  - Watcher 健康 i18n key 已对齐，运行??JSON 状态文件已审计完毕
  - **待做**：本??GUI smoke + 双机 Syncthing smoke

## P0 当前迭代

### 1. Root / Config 标准??
- [x] 审计所??`data\` 路径派生点，统一??`DeepBase.RootPath` / `DB2.Path` 计算
- [x] uHealthCheck 路径已改??DeepBase（QuickShare 文件??+ 磁盘空间检查）
- [x] uAtomicWrite.CleanupAppTempFiles 已改??DeepBase 数据目录
- [x] uTCPTransfer 默认保存目录已改??DeepBase 数据目录
- [x] uTaskManager `'data'` 字面量已提取??`DATA_SUBDIR` 常量
- [x] uPlatformUtils 路径方法已标??deprecated（仅 OpenURL/OpenFile 有外部调用）
- [x] 清理源码、文档和测试中对"自定??root.txt 规范??/ 自动重写"的旧描述

### 2. DB2 / 数据访问标准??
- [x] 继续??`TSyncDatabase` 中剩??`sync_presets` / `sync_hiDeepDeepDeepDeepDeepStory` / `file_states` 等路径迁移到 `DeepBase.DB.DoQry`
- [x] ??`uDelayedDelete` / `uAgentSnapshotStore` 从原??FireDAC 迁移??`DeepBase.DB.DoQry`
- [x] ??`uFailedFileRetry` 从原??FireDAC 迁移??`DeepBase.DB.DoQry`
- [x] 连接池评估完成：`DeepBase.DB.ConnectionPool` / `DeepBase.DB.Pool` 不适用??DeepSync SQLite 单写模型，N/A
- [ ] uAntiTamperPackage 暂不迁移（BLOB / TFDTable / UI 绑定复杂度）
- [ ] uSyncDatabase 内部 PRAGMA / GetLastInsertedRowID 保留原生（SQLite 连接内省??
### 3. 运行时状态收??
- [x] 审计并清理运行时 JSON 状态文件：WebDAV 传输状态（temp + 自动清理）、QuickShare 内容文件（用户数据）、Agent 快照（已??SQLite）、local_task_runtime.json（已迁移并删除）
- [x] ??state/cache 文件补命名和生命周期说明（见下表??- [x] 为实时局域网同步补底??watcher 健康信号、自愈重启与轮询回退
- [x] Watcher 健康状态已透出到主 UI，区??空闲监听 / 监听已失??/ 已回退轮询"，i18n key 已对齐到 `Main.UI.Watcher*`

**运行时状态文件清??*??
| 文件 | 类型 | 生命周期 |
|------|------|----------|
| `%TEMP%\syncLocal_webdav_transfer\*.json` | cache（断点续传） | 自动??MaxResumeAge 清理 |
| `<QuickSharePath>\*.quicktext` | 用户数据 | ??QuickShare 生命周期 |
| `<LocalFile>.osresum` | cache（并行续传位图） | 传输完成后删??|
| `agent_snapshots.db` | state（Agent IPC??| 持久??SQLite |

### 4. i18n 标准??
- [x] `I18nTexts` 已成为发布态唯一语言真源；运行期 100% ??`DeepBase.i18n.T()` / `TFmt()` ??ConfigDB
- [x] `uLanguageImporter` 仅在版本变更时导??`.ini` ??ConfigDB，运行期不读 `.ini`
- [x] Watcher 健康 i18n key 已从 `[MachineWizard]` 修正??`[Main.UI]`
- [ ] 对开??/ 维护用语言导入工具补单独说明与 smoke 验证

### 5. Syncthing 配置收口

- [ ] ??外部已运??Syncthing"做一次双??smoke：启动、读取机??ID、刷新机器列表、创??删除局域网任务
- [ ] 验证远程任务删除 / 启停状态在第二次进入后的保持行??
### 6. 遗留兼容路径清理

- [x] 审计并删除剩??Registry 兼容读取（仅??OS 级主题检测和自启动管理）
- [x] 清理历史遗留 `SyncLocal.db` / 根目??DB / 旧路径迁移代??
## P1 验证与发??
- [x] 重新编译 `DeepSync.dproj`（Release Win64??- [x] 重新编译 `tests\DeepSyncTests.dpr`（Debug Win64??- [x] 定向回归 `TestTaskManager = 30/30`
- [x] 定向回归 `TestTaskManagerSmoke = 5/5`
- [x] 核心测试套件回归??94 passed / 4 ignored / 0 failed / 0 errored
- [x] 修复 3 个已知测试失败（QueueStress 条件 / 远程任务状??/ ShareForm BaseURL 克隆??- [x] 5 位专家代码审阅：修复线程安全 / use-after-free / 静默异常 / 测试质量??16 ??- [ ] 做一次本??GUI smoke：启动、设置页、Syncthing、局域网任务、关闭到托盘、确??watcher 异常时可自动回退
- [x] 生成新的外测压缩包，并在说明中明??配置只认 `root.txt` + DeepBase ConfigDB"

## 测试分类说明

测试已按 Category 分类，常??`run_tests.bat` 只跑核心 fixture??- **Subprocess** ??TestAgentIPC 全部 13 个测试（需要启??DeepSync.Agent/ScreenAgent 子进程）
- **CrossProcess** ??TTestRelayBridgeIntegration ??17 个跨进程屏幕共享桥接测试
- **RelayIntegration** ??TTestRelayBridgeIntegration ??11 个进程内 Relay 集成测试
- **FMX** ??TTestSyncScreenShare ??4 ??FMX 依赖测试（控制台模式下可能卡住）
- **SlowIntegration** ??TestScreenShare 其余 fixture 的屏幕共享相关测??
单独运行分类测试??```bat
DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
```

## 构建注意事项

- `DeepBase.DB.DoQry.pas` ??`DeepBase\Core\` ??`DeepBase\Persistence\` 各有一份；Core 版本有类型不兼容错误，需??Persistence 版本覆盖
- `DeepBase.Unlock.pas` ??`DeepBase\Core\` ??`DeepBase\Features\` 均有，两份一??

## P2 解锁模块优化（Licensing 迁移后）

> 来源：`uDeepSyncUnlock.pas` 代码审阅（2026-06-16）。从 `TDeepBaseUnlock` 迁移到 `TDeepLicensing` 后发现的问题。

### [严重] 逻辑缺陷

- [x] **#1 IsUnlocked 第二分支永远为假** — `IsUnlocked` 里 `GetUnlockLevel >= ulFollow` 永远只在 `ulShare` 时为 True，已被 `ltPro` 分支覆盖。函数退化为 `IsFullyUnlocked`。需先确认是否存在中间等级（ulFollow），若没有则清理死代码。
- [x] **#2 GetStatusText 死代码分支** — `else if GetUnlockLevel = ulFollow` 分支永远不会执行，`T('Unlock.Follow')` 成为死代码。根因同 #1。

### [中等] 行为/设计问题

- [x] **#3 光标上限不随 tier 变化刷新** — `uScreenCursorOverlay` 在构造时一次性读 `GetCursorLimit` 到 `FMaxCursors`，PRO 升级后需重启 app 才生效。应改为实时查询或订阅 tier 变化通知。
- [x] **#4 GetCursorLimit 与其他 limit 函数风格不一致** — 用 `GetFeatureInt` 走服务器值，但 `GetHistoryLimit`/`GetFileSizeLimit` 用本地常量分支。`SCREENSHARE_*_CURSOR_LIMIT` 常量定义了却从未使用。建议统一风格。
- [x] **#5 GetFileSizeLimit 对 Pro 返回 0 作为无限制是 API 陷阱** — 调用方若当 `Int64` 上限做减法或展示会出错。建议用 `High(Int64)` 表示无限制，或在 doc 注释明确约定。

### [轻微] 优化

- [x] **#6 GetTier 重复查询** — 多个函数连续调用 `FLicensing.GetTier = ltPro`。建议缓存或统一用 `IsFullyUnlocked` 判定。
- [x] **#7 IsCursorLimitExceeded 重复计算** — 内部又调一次 `GetCursorLimit`，且 overlay 同时调了 `GetCursorLimit`（缓存）和 `IsCursorLimitExceeded`，等于判定两次同一件事。
- [x] **#8 -1 与 0 两个无限制魔法数字并存** — `DeepSyncLicensingConfig` 用 `-1` 表示无限制，`QUICKSHARE_UNLOCKED_FILESIZE_LIMIT` 用 `0`。建议统一定义常量。
