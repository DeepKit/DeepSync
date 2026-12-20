# WO-20261125-DeepSync-V2-003｜架构收敛：消裂脑、统一异步生命期、并发加固与轻接入 HB

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261125-DeepSync-V2-003` |
| **提出日期** | 2026-11-25（Asia/Shanghai） |
| **派单对象** | 开发甲（其他 AI 执行开发） |
| **主控 / 审核人** | 主控审阅 AI |
| **前置依赖** | **`WO-20261125-DeepSync-V2-002` 经主控审核通过** |
| **目标** | 消除 UI↔Agent 裂脑与 View 层裸 SQL，升格统一异步存活令牌并全面切换 `TThread.ForceQueue`，解决管道单实例阻塞与快照连接抖动，修清 M2–M10 真实时序债，按低维护边界局部轻接入 HB 视觉令牌与弹窗，并更新失实的 `docs/Architecture.md` |
| **遵循规范** | `AGENTS.md`（Gate 0、G1–G5）、`delphi程序开发约定指南.md`（v3.2 §13/§15/§18/§22）、`DeepBase\docs\00.quickstart.AI集成总览-ai-one-file.md`（§9 FMX HB 实测边界） |

---

## 1. 实施任务清单

### R1｜消除 UI ↔ Agent 裂脑与 View 层裸 SQL（架构去重核心）
1. **Syncthing 单一归口 Agent**：
   - 移除 `src\forms\uMainForm.pas:3268-3375`（`EnsureSyncthingRunningDirect`）及 UI 进程直起 `syncthing.exe` 与独立 `FLocalSyncthingAPI` 的裂脑逻辑；
   - Syncthing 进程启停、健康探测、设备/目录查询统一归口 `DeepSync.Agent.exe`（`uTaskManager` / `uAgentHost`）。
2. **拔除 View 层裸 SQL（遵守指南 §22 DB001）**：
   - 移除 `src\forms\uMainForm.pas:2061-2250`（`TryLoadLocalTasksFromDatabaseSnapshot`）中的直接 `TFDConnection`/`TFDQuery` 查询，统一走 Agent 快照/IPC 接口。
3. **补齐快照防旧覆盖**：
   - 将 `uMainForm.pas:7376-7402` 的 `FAgentLocalTasksAuthoritativeAt` 机制对称覆盖至 `FAgentRemoteTasks` 与 `FAgentCloudTasks`（或统一采用单调递增快照 `Revision` 序号替代时间戳补丁）。

### R2｜统一异步存活令牌 + 全面切换 `TThread.ForceQueue`（遵守 Gate 0）
- **复用既有而非另起炉灶**：将 `src\forms\uMainForm.pas:42-48, 528-537` 已验证的 `IMainFormAsyncRef` / `TMainFormAsyncRef` 抽象为单一通用存活令牌接口 `IAsyncLifetime`（或泛型 `IAsyncOwnerRef<T>`，写明 Gate 0 三行准入后落位 `src\core\`）；
- **全面替换**：将留存 `src\` 中所有 `TThread.Queue(...)` 调用点统一替换为 **`TThread.ForceQueue(nil, ...)` + `IAsyncLifetime.TryAcquire`**（严禁裸捕获 `Self`，严禁再使用 `TThread.Queue`，遵守指南 v3.2 §13 与 DeepBase `28.ui` 军规）；
- 同步核查 `uSyncthingAPI.pas` 后台线程 XML 解析，确保全局已设定 `DefaultDOMVendor := 'Omni XML'`（`Xml.OmniXmlDom`），杜绝 MSXML 线程 `Runtime Error 216`。

### R3｜IPC 并发、快照性能、共享字典锁与 M2–M10 收口
1. **命名管道多实例并发 + 独立超时预算（修 M3）**：
   - `src\core\uNamedPipeJsonTransport.pas:218`：解除 `nMaxInstances = 1` 单实例串行阻塞，改多实例（如 `PIPE_UNLIMITED_INSTANCES` + 有界工作线程池），防止慢命令拖死心跳/查询；
   - `uNamedPipeJsonTransport.pas:302, 360-375`：将“连接等待超时”与“请求响应等待超时”拆为独立预算，避免冷启动连接吃光响应超时。
2. **快照连接复用 + WAL `busy` 重试口径统一**：
   - `src\core\uAgentSnapshotStore.pas:256, 272-292`：写路径复用持久连接（加互斥保护，不再每秒反复 `TFDConnection.Create` + `EnsureSchema`），并统一 `WriteSnapshotJSON` 使用 `IsLockError` 同时重试 `'locked'` 与 `'busy'`。
3. **`TTaskManager` 共享状态锁补齐（关闭 `docs/debt.md` C 项）**：
   - 为 `FRealtimeEngines`、`FRealtimeDatabases`、`FCancelTokens`、`FRunningTaskIDs` 及进度/完成 helper 字典统一加锁保护；同时将 `TSyncthingAPI` 的长耗时 HTTP 调用与轻量状态读取解耦。
4. **收口 M2 / M4 / M5 / M6 / M7 / M9 / M10 / R7 真实缺陷**：
   - **M2**（`uSyncthingProcess.pas:661-667`）：检查 `OpenProcess` 返回 `0`，失败返回 `False` 不置 `spsRunning`；
   - **M4**（`uAgentHost.pas:1537-1553`）：异步入队接口改返回明确 `queued` 状态并通过事件/快照回传真实执行失败原因；
   - **M5**（`uFileSystemWatcher.pas:282-349`）：超时线程回收或改用 `DeepBase.ManagedWorker.TManagedWorker`，禁止 `Start` 直接覆盖泄漏旧 `TThread`；
   - **M6**（`uFastFileEnumerator.pas:119-175`）：修复或废弃失效的按值传参 `TProc<string,Boolean>` 重载，统一走可中断的 `TFunc<string,Boolean>`；
   - **M7**（`uSyncEngine.pas:2924`）：检查 `WaitUntilStable` 返回值，超时未稳定时跳过本轮复制并记入重试队列，禁止复制半成品；
   - **M9**（`uDelayedDelete.pas:146-155`）：回收站目标路径精确到毫秒/防碰撞递增后缀，消除同秒二次删除失败；
   - **M10**（`uFrameDeviceCard.pas:145-158, 259-264`）：`FrameMouseLeave` 仅在拖拽态复原，不覆盖运行/错误态样式；
   - **R7**（`uFormStateBinder.pas:32-64`）：修复 `TFormStateBinding` 实例泄漏（由 Owner 组件生命周期托管释放）。

### R4｜按实测成熟度边界「局部轻接入 HB 视觉体系」（严禁全量重做外壳）
> **前置评估**：先核验将 `scripts\deepbase-contract.json` `pinned_commit` 从 `a3e3f38` 升级至含 `FMX.HB` 对齐与 `ForceQueue` 修复的 `DeepBase HEAD` 是否 0 破坏（并将 `FMX` 加入 `unit_path_dirs`）。如升级触发额外回归，须先汇报主控裁决，不强行跳过。
- **仅接入 FMX 端已完整绘制的 3 块高 ROI 能力**（参见 `DeepBase\docs\00.quickstart` §9 实测表）：
  1. 用 `DeepBase.HB.Core` + `DeepBase.HB.Palettes`（`admin-graphite`）+ `DeepBase.FMX.HB.Theme` 替代自造 `src\core\uAppTheme.pas`（315 行），清零留存窗体中的硬编码色值（`$AARRGGBB` / `cla*`）；
  2. 用已实装的 `THbDialog` + `THbToast` 替换留存窗体中零散的 `ShowMessage` / `MessageDlg` 与 `uSimpleConfirmDialog.pas`；
  3. 用已实装的 `THbSummaryBar` 改造 `uConflictResolveForm.pas`（同步冲突双向对比），用 `THbFlexPanel` 修复 3 个写死像素坐标、不支持缩放的向导窗体。
- **严禁接入**：`FMX.HB` 的 7 个纯数据空壳单元（`Dock`/`PageControl`/`NavTree`/`Tray`/`Grid`/`Waterfall`/`AI`）及缺失的 `Inputs`——继续沿用原生 Win32 `uTrayIcon.pas` 与原生 FMX 表单输入控件。
- 完成后回填 `docs\HB视觉优化指南-独立版.md` 第 6 节决策记录。

### R5｜更新架构文档（SSOT 索引化）
- 重写严重失实的 `docs\Architecture.md`（原停留在 2025-12-28 且含乱码替换）：准确记录双进程架构（`DeepSync.exe` ↔ `DeepSync.Agent.exe` + 嵌入式 `syncthing.exe`）、DB1/DB2 分层与 Named Pipe + Snapshot 通信流，遵守“指向代码而非复述代码”的文档原则。

---

## 2. 硬约束

1. **禁止大拆大改超出范围**：`uMainForm.pas` 仅拆出上述 Syncthing 直起与裸 SQL 逻辑，不在本单做全量重写；大文件其余瘦身按需记录到 `docs/debt.md`。
2. **禁止 `TThread.Queue` 残留**：完成 R2 后全仓 `src\` 搜索 `TThread.Queue` 命中数必须为 **0**。
3. **HB 门禁（如启用 R4）**：100%/125%/150%/200% DPI 抽检无截断重叠，留存源码零硬编码色值。

---

## 3. 验收标准（主控逐条审核）

- [ ] `build_all.bat Release Win64` 0 Error / 0 新增 Warning / 0 W1057-W1058。
- [ ] `run_tests.bat`（Fast + AgentIPC 全量）0 Failed / 0 Errored，新增 M2–M10、多实例并发管道与 `IAsyncLifetime` 析构安全回归测试全部通过。
- [ ] 静态校验存档 `.tmp/wo-v2-003/static_audit.log`：
  - `src\` 中 `TThread.Queue` 命中数 = 0；
  - `src\forms\`、`src\frames\` 中 `TFDConnection|TFDQuery|SQL\.Text\s*:=` 命中数 = 0；
  - `uMainForm.pas` 无 `CreateProcess` 拉起 `syncthing.exe`。
- [ ] `docs/debt.md` 关闭 C 项并如实更新剩余债务；`docs/Architecture.md` 更新完毕。

---

## 4. 交付物

- 完工报告：`docs/WO-20261125-DeepSync-V2-003-开发甲-完工报告.md`
- 证据目录：`.tmp/wo-v2-003/`
