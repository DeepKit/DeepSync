# OmniSync 当前任务

**版本**: `v1.1.1-dev`
**更新日期**: `2026-05-04`
**说明**: 当前任务已切换为"UniBase 标准化整改"。目标是：程序只保留 `root.txt` 作为参数文件，所有配置、语言、数据库路径与数据库访问统一走 UniBase。

## 当前状态

- 本轮 UniBase 收口已完成的核心项已归档到 `history.md` / `bugfix.md`，包括：
  - 运行期 i18n 自动导入退出发布态启动链路
  - `local_task_runtime.json` 迁移到 DB2 `sync_tasks.auto_resume`
  - Syncthing 配置路径 / 证书路径 / 健康检查统一改走 UniBase 路径规则
  - `sync_tasks` / `cloud_tasks` 主要 CRUD 已切到 `UniBase.DB.DoQry`
  - `TestTaskManager` / `TestTaskManagerSmoke` 稳定性问题已修复
  - 实时局域网同步的增量完成现在会刷新 `LastSync`，UI 空闲监听态文案也已改准
  - 最小化/关闭已统一走托盘回收；实时任务列表会补显示当前快照刷新时间
  - realtime watcher 已补目录树剪枝、Windows 保留设备路径过滤、原生监听异常自动重启/回退轮询
- 当前主线：
  - 5位专家代码审阅已完成，修复了 16 个关键/高优先级问题（线程安全、use-after-free、静默异常吞噬、测试质量）
  - Watcher 健康 i18n key 已对齐，运行时 JSON 状态文件已审计完毕
  - **待做**：本机 GUI smoke + 双机 Syncthing smoke

## P0 当前迭代

### 1. Root / Config 标准化

- [x] 审计所有 `data\` 路径派生点，统一以 `UniBase.RootPath` / `DB2.Path` 计算
- [x] uHealthCheck 路径已改走 UniBase（QuickShare 文件夹 + 磁盘空间检查）
- [x] uAtomicWrite.CleanupAppTempFiles 已改走 UniBase 数据目录
- [x] uTCPTransfer 默认保存目录已改走 UniBase 数据目录
- [x] uTaskManager `'data'` 字面量已提取为 `DATA_SUBDIR` 常量
- [x] uPlatformUtils 路径方法已标记 deprecated（仅 OpenURL/OpenFile 有外部调用）
- [ ] 清理源码、文档和测试中对"自定义 root.txt 规范化 / 自动重写"的旧描述

### 2. DB2 / 数据访问标准化

- [x] 继续将 `TSyncDatabase` 中剩余 `sync_presets` / `sync_history` / `file_states` 等路径迁移到 `UniBase.DB.DoQry`
- [x] 将 `uDelayedDelete` / `uAgentSnapshotStore` 从原生 FireDAC 迁移到 `UniBase.DB.DoQry`
- [x] 将 `uFailedFileRetry` 从原生 FireDAC 迁移到 `UniBase.DB.DoQry`
- [x] 连接池评估完成：`UniBase.DB.ConnectionPool` / `UniBase.DB.Pool` 不适用于 OmniSync SQLite 单写模型，N/A
- [ ] uAntiTamperPackage 暂不迁移（BLOB / TFDTable / UI 绑定复杂度）
- [ ] uSyncDatabase 内部 PRAGMA / GetLastInsertedRowID 保留原生（SQLite 连接内省）

### 3. 运行时状态收口

- [x] 审计并清理运行时 JSON 状态文件：WebDAV 传输状态（temp + 自动清理）、QuickShare 内容文件（用户数据）、Agent 快照（已入 SQLite）、local_task_runtime.json（已迁移并删除）
- [x] 为 state/cache 文件补命名和生命周期说明（见下表）
- [x] 为实时局域网同步补底层 watcher 健康信号、自愈重启与轮询回退
- [x] Watcher 健康状态已透出到主 UI，区分"空闲监听 / 监听已失联 / 已回退轮询"，i18n key 已对齐到 `Main.UI.Watcher*`

**运行时状态文件清单**：

| 文件 | 类型 | 生命周期 |
|------|------|----------|
| `%TEMP%\syncLocal_webdav_transfer\*.json` | cache（断点续传） | 自动按 MaxResumeAge 清理 |
| `<QuickSharePath>\*.quicktext` | 用户数据 | 随 QuickShare 生命周期 |
| `<LocalFile>.osresum` | cache（并行续传位图） | 传输完成后删除 |
| `agent_snapshots.db` | state（Agent IPC） | 持久化 SQLite |

### 4. i18n 标准化

- [x] `I18nTexts` 已成为发布态唯一语言真源；运行期 100% 走 `UniBase.i18n.T()` / `TFmt()` 读 ConfigDB
- [x] `uLanguageImporter` 仅在版本变更时导入 `.ini` 到 ConfigDB，运行期不读 `.ini`
- [x] Watcher 健康 i18n key 已从 `[MachineWizard]` 修正到 `[Main.UI]`
- [ ] 对开发 / 维护用语言导入工具补单独说明与 smoke 验证

### 5. Syncthing 配置收口

- [ ] 用"外部已运行 Syncthing"做一次双机 smoke：启动、读取机器 ID、刷新机器列表、创建/删除局域网任务
- [ ] 验证远程任务删除 / 启停状态在第二次进入后的保持行为

### 6. 遗留兼容路径清理

- [x] 审计并删除剩余 Registry 兼容读取（仅剩 OS 级主题检测和自启动管理）
- [x] 清理历史遗留 `SyncLocal.db` / 根目录 DB / 旧路径迁移代码

## P1 验证与发布

- [x] 重新编译 `OmniSync.dproj`（Release Win64）
- [x] 重新编译 `tests\OmniSyncTests.dpr`（Debug Win64）
- [x] 定向回归 `TestTaskManager = 30/30`
- [x] 定向回归 `TestTaskManagerSmoke = 5/5`
- [x] 核心测试套件回归：294 passed / 4 ignored / 0 failed / 0 errored
- [x] 修复 3 个已知测试失败（QueueStress 条件 / 远程任务状态 / ShareForm BaseURL 克隆）
- [x] 5 位专家代码审阅：修复线程安全 / use-after-free / 静默异常 / 测试质量共 16 项
- [ ] 做一次本机 GUI smoke：启动、设置页、Syncthing、局域网任务、关闭到托盘、确认 watcher 异常时可自动回退
- [ ] 生成新的外测压缩包，并在说明中明确"配置只认 `root.txt` + UniBase ConfigDB"

## 测试分类说明

测试已按 Category 分类，常规 `run_tests.bat` 只跑核心 fixture：
- **Subprocess** — TestAgentIPC 全部 13 个测试（需要启动 OmniSync.Agent/ScreenAgent 子进程）
- **CrossProcess** — TTestRelayBridgeIntegration 的 17 个跨进程屏幕共享桥接测试
- **RelayIntegration** — TTestRelayBridgeIntegration 的 11 个进程内 Relay 集成测试
- **FMX** — TTestSyncScreenShare 的 4 个 FMX 依赖测试（控制台模式下可能卡住）
- **SlowIntegration** — TestScreenShare 其余 fixture 的屏幕共享相关测试

单独运行分类测试：
```bat
OmniSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
OmniSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
```

## 构建注意事项

- `UniBase.DB.DoQry.pas` 在 `UniBase\Core\` 和 `UniBase\Persistence\` 各有一份；Core 版本有类型不兼容错误，需用 Persistence 版本覆盖
- `UniBase.Unlock.pas` 在 `UniBase\Core\` 和 `UniBase\Features\` 均有，两份一致
