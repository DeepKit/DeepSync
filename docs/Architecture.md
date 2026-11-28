# DeepSync Architecture（v2.0 GA 基线）

> 本文只保留架构索引与唯一事实：进程边界、数据边界、通信边界。实现细节直接指向源码，不在本文复述。

## 1. 进程边界

DeepSync 是两个 Windows 进程协作的单一产品，构建入口是 [`build_all.bat`](../build_all.bat)，同时产出 `bin\DeepSync.exe` 与 `bin\DeepSync.Agent.exe`。

- UI 进程（`DeepSync.exe`）：FMX 界面、交互与快照展示；**不直接启动/停止 Syncthing**。
- Agent 进程（`DeepSync.Agent.exe`）：任务编排、Syncthing 启动/预热、同步历史与快照写入；拥有高权限长生命周期资源。
- 边界规则：UI 通过 IPC 请求 Agent 执行；触发动作后 UI 不阻塞等待，后台结果经 `IAsyncLifetime` 生命周期闸门回投 UI。

实现索引：

| 主题 | 源码 |
|---|---|
| UI 入口与窗口 | `src/forms/uMainForm.pas`、`src/forms/uSettingsForm.pas` |
| Agent 入口 | `DeepSync.Agent.dpr`、`src/agents/uAgentHost.pas` |
| UI 侧 IPC 客户端 | `src/core/uAgentSupervisor.pas` |
| UI 异步生命周期闸门 | `src/core/uAsyncLifetime.pas` |
| Syncthing 进程管理 | `src/core/uSyncthingProcess.pas`、`src/core/uSyncthingAPI.pas` |

## 2. 数据边界

数据分两库，UI 不直接打开 Agent 的库：

| 库 | 默认文件 | Owner | 用途 | 实现 |
|---|---|---|---|---|
| DB1 | `SyncLocal.db` | UI 进程 | 本地配置、任务定义、同步历史 | `src/core/uSyncDatabase.pas` |
| DB2 | `agent_snapshot.db` | Agent 进程 | 任务/设备/云任务/冲突的只读快照 | `src/core/uAgentSnapshotStore.pas` |

约束：

- UI 侧仅读 DB2 快照，写请求走 IPC；Agent 侧写 DB2 时用持久写连接 + `FWriteLock`，锁错误识别 `locked`/`busy` 并重试。
- DB1 配置与任务数据由 `uSyncDatabase` 统一维护；UI 层不得内联 SQL。
- 历史兼容：`TCloudStorageType` 的 6 个枚举值保留为只读契约，实际可用后端由工厂注册决定。

## 3. 通信边界

UI 与 Agent 走命名管道 JSON IPC，单元是 `src/core/uNamedPipeJsonTransport.pas` 与 `src/core/uOmniIPC.pas`。

- 4 实例并发管道池：请求 ID 路由，连接超时与响应超时分别计时。
- 控制面动作：warmup、task start-all-in-order、task 写操作、history/conflict 查询（后者属于 M2 规划）。
- 结果面：返回 JSON payload；队列化动作返回 `queued`/`coalesced`，不把后台执行结果伪装为同步完成。
- 进程级单实例互斥体按数据目录哈希派生，见 `src/core/uStoragePaths.pas` 与 `DeepSync.Agent.dpr`。

## 4. Revision 快照

Revision 是对 UI 展示层暴露的单调版本标识：

- Agent 每次成功写入 DB2 快照后更新 Revision；UI 按 Revision 刷新任务视图。
- 三类任务（local/cloud/remote）的变更各自推进 Revision，避免某一个任务类型更新后 UI 不刷新。
- 实现位置：`src/core/uAgentSnapshotStore.pas`、`src/agents/uAgentHost.pas`、`src/core/uTaskManager.pas`。

## 5. 同步引擎与共享状态

- 同步任务：`src/core/uSyncEngine.pas`，含防抖、顺序/并行复制、失败重试与延迟删除。
- 任务编排：`src/core/uTaskManager.pas`，共享字典统一由锁保护；Syncthing 事件处理在 `FBulkTaskOpLock` 下遍历/更新 `FRemoteTasks`。
- 文件监控：`src/core/uFileSystemWatcher.pas`，旧监控线程超时滞留时不覆盖线程句柄。
- UI 状态绑定：`src/forms/uFormStateBinder.pas`，绑定对象由 Owner 窗体托管释放。

## 6. 视觉层

- 主题令牌：`src/core/uAppTheme.pas`，统一使用 `DeepBase.HB.Core` / `DeepBase.HB.Palettes`，不为 UI 写死颜色。
- 对话框 / 摘要条 / 弹性布局：使用 DeepBase FMX HB 控件（`DeepBase.FMX.HB.Dialogs`、`DeepBase.FMX.HB.Controls`）。
- 历史约束：7 个纯数据 HB 空壳单元（`Dock`/`PageControl`/`NavTree`/`Tray`/`Grid`/`Waterfall`/`AI`）以及缺失的 `Inputs` 不在本产品使用范围内。

## 7. 文档索引

| 主题 | 文档 |
|---|---|
| 安全边界 | [`Security.md`](Security.md) |
| 测试与门禁 | [`Testing.md`](Testing.md) |
| HB 接入决策 | [`HB视觉优化指南-独立版.md`](HB视觉优化指南-独立版.md) |
| 技术债 | [`debt.md`](debt.md) |
| 当前 GA 工单 | [`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) |
| M1 完工报告 | [`WO-20261128-DeepSync-V2-GA-M1-完工报告.md`](WO-20261128-DeepSync-V2-GA-M1-完工报告.md) |
