# WO-20261128-DeepSync-V2-GA-M1 完工报告

| 字段 | 内容 |
|---|---|
| 工单 | `WO-20261128-DeepSync-V2-GA-MASTER` · Milestone 1（架构收敛收官） |
| 执行日期 | 2026-11-28（Asia/Shanghai） |
| 状态 | M1 完成，等待主控审核；M2 未启动 |
| 证据目录 | `.tmp/wo-v2-ga/m1/` |
| 构建 | `build_all.bat Release Win64`：0 Error / 0 新增 W / 0 W1057-W1058 |
| 测试 | `run_tests.bat`：Fast 324 found / 320 passed、AgentIPC 7 found / 7 passed，0 Failed / 0 Errored |

## 0. Gate 0 三行准入（新建文件）

### `src/core/uAsyncLifetime.pas`

1. 复用检查：现有最近邻是 `src/core/uTaskManager.pas` 中的局部 `TThread.Queue` 回调，以及 `src/core/uSyncthingAPI.pas` 中的线程销毁/事件载荷释放逻辑。
2. 不复用理由：这些实现分散在调用点，无法为 UI/后台共享对象提供统一的“关闸 + 载荷确定性释放”生命周期；在调用点修修补补会形成多套实现。
3. 落位：新路径是本文件 Layout 清单中的 `src` 顶层白名单条目（`src/core/`），与既有 core 单元同层。

### `Tests/TestAsyncLifetime.pas`

1. 复用检查：现有最近邻是 `Tests/TestTaskManagerSmoke.pas` 与 `Tests/TestSyncIntegration.pas` 中的异步/快照相关用例。
2. 不复用理由：这些测试文件按业务模块组织，无法单独承载 `IAsyncLifetime` 的闸门、载荷释放与销毁竞态契约；混入业务用例会模糊测试边界。
3. 落位：新路径是本文件 Layout 清单中的 `Tests` 顶层白名单条目。

### `src/forms/uRemoteTaskWizardForm.pas`

1. 复用检查：现有最近邻是 `src/forms/uAddMachineWizardForm.pas`、`src/forms/uImportRemoteSyncWizardForm.pas` 的向导窗体按钮栏实现。
2. 不复用理由：该文件已被 `DeepSync.dproj` 引用但此前处于 untracked；它不是新建替代实现，而是必须纳入 M1 提交的既有产品源码。
3. 落位：路径在本文件 Layout 清单的 `src/forms/` 下，无新增顶层目录。

## 1. 改动范围

### M1.1 R1/R2 残留清零

- `uSettingsForm.pas` 的 `BtnRunSyncthingClick` 统一走 Agent IPC 预热/启动，UI 不直接启动 Syncthing；UI 回投使用 `TAsyncLifetime.Queue`；`LoadMyDeviceIDAsync` 匿名线程回投使用 `AsyncRef` 闸门，阻断窗口销毁期 UAF。
- 僵尸 WebRTC 信令控件已移除。
- `uRemoteTaskWizardForm.pas` 完整编译并纳入 M1 提交，BOM 合规。
- `src\` 全量 `TThread.Queue(` = 0。

### M1.2 快照连接复用与 `CleanupStaleRecords`

- `src/core/uAgentSnapshotStore.pas`：写路径在 `FWriteLock` 下复用持久 `TFDConnection`；`IsLockError` 同时识别 `locked`/`busy` 并重试；`GetWriteConnection` 检测并重连续开连接，非锁异常复位持久连接；`GetWriteConnection`/`IsLockError` 对测试可见。
- `src/core/uSyncDatabase.pas`：`CleanupStaleRecords` 使用真实列 `sync_history.start_time`，并补父任务行规避 FK 的回归用例。
- 回归测试：`Tests/TestTaskManagerSmoke.pas` 的锁错误分类与断连重建用例、`Tests/TestSyncIntegration.pas`。

### M1.3 共享集合并发锁与 UAF

- `src/core/uTaskManager.pas`：共享字典统一加锁；`HandleSyncthingEvent` 在 `FBulkTaskOpLock` 下遍历/更新 `FRemoteTasks`；`FCancelTokens` 三处操作纳入 `FRunningStateLock`；`StopLocalTask` 锁内只摘状态，阻塞型 `StopRealtime`/对象释放移到锁外；`StartLocalTask` 在插入 `FRunningTaskIDs` 前原子检查 draining，消除 TaskID 泄漏。
- `src/core/uSyncEngine.pas`：`TSyncTask.Destroy` 15s 超时路径通过覆写 `FreeInstance` 保留实例，防止后台防抖线程 UAF；`uSyncEngine` 暴露稳定等待/复制测试钩子，支撑 M7 真实回归。
- 回归测试：`Tests/TestSyncIntegration.pas` 的 `Test_DebounceThreadOutlivedDestroy_SuppressesFreeMem`。

### M1.4 M2/M4/M5/M6/M7/M9/M10/R7

| 项 | 实现 | 回归覆盖 |
|---|---|---|
| M2 | `uSyncthingProcess.pas`：`OpenProcess` 失败返回 False 且不置 running | 现有 Syncthing 管理用例 |
| M4 | `uAgentHost.pas` / `uAgentSupervisor.pas`：warmup/start-all-in-order 返回 `queued`/`coalesced`，supervisor 校验 payload | `Tests/TestAgentIPC.pas::AgentWarmupAndStartAllInOrderReturnQueuedStatus` |
| M5 | `uFileSystemWatcher.pas`：旧线程超时滞留时不覆盖 `FThread`；`Destroy` 有界二次回收，仍超时则经 `FreeInstance` 保留实例 | `Tests/TestSyncIntegration.pas::Test_FileSystemWatcherOutlivedDestroy_SuppressesFreeMem` |
| M6 | `uFastFileEnumerator.pas`：移除失效的 `TProc<string,Boolean>` 重载，统一 `TFunc<string,Boolean>` | `Tests/TestSyncIntegration.pas` |
| M7 | `uSyncEngine.pas`：`WaitUntilStable` 失败时不复制半成品并记入重试 | `Tests/TestSyncIntegration.pas::Test_UnstableSource_IsNotCopied` |
| M9 | `uDelayedDelete.pas`：毫秒级 + 碰撞后缀回收站名 | `Tests/TestSyncIntegration.pas::Test_MoveToRecycle_SameNameCollisions_KeepBothFiles` |
| M10 | `uFrameDeviceCard.pas`：`FrameMouseLeave` 不覆盖传输/错误态 | `Tests/TestUIForms.pas::Test_DeviceCard_MouseLeave_PreservesTransferAndErrorState` |
| R7 | `uFormStateBinder.pas`：工厂创建绑定，Owner 生命周期托管 | `Tests/TestUIForms.pas` |

### M1.5 HB 收尾与文档对齐

- `scripts/deepbase-contract.json`：`FMX` 纳入 `unit_path_dirs`，pinned commit 对齐 `70749393`；构建时 18/18 必需单元齐备、pin 一致。
- 留存窗体中剩余 `ShowMessage(` 全部替换为 `THbDialog.ShowInfo`；最终 `src\` 与 `src/forms|frames\` 均为 0。
- `uConflictResolveForm.pas` 接入 `THbSummaryBar`；三个向导窗体按钮栏改用 `THbFlexPanel`。
- `docs/HB视觉优化指南-独立版.md` §6 回填 M1 决策与门禁结果。
- `docs/Architecture.md` 重写为 SSOT 索引：双进程、DB1/DB2、4 实例命名管道、Revision 快照。
- `docs/debt.md` 关闭 C/D 项，归档已随 WO-001 删除的 B 项 ScreenShare 债务。

## 2. 门禁证据

| 门禁 | 原始证据 | 结果 |
|---|---|---|
| Release 构建 | `.tmp/wo-v2-ga/m1/build_release.log` | `BUILD ALL SUCCESSFUL`；0 Error；0 W1057/W1058；4 条 W 均为既有基线/外部 DeepBase 弃用项 |
| Fast + AgentIPC | `.tmp/wo-v2-ga/m1/run_tests.log` | Fast 324 found / 320 passed / 0 failed / 0 errored；AgentIPC 7 found / 7 passed / 0 failed / 0 errored；`Both gate phases passed` |
| 静态门禁 | `.tmp/wo-v2-ga/m1/static_gate.log` | `TThread.Queue(`=0；`ShowMessage(`=0；裸 SQL=0；硬编码色值=0；HB 空壳 0 碰；改动 `.pas/.dpr/.ps1` BOM 0 违规 |
| DeepBase 契约 | 见 `build_release.log` | `[DEEPBASE] OK: 18/18`、`head=70749393 (pinned=70749393)` |

`run_tests.bat` 在编译测试前将 `bin\DeepSync.Agent.exe` 同步到 `bin\Win64\Debug\`，避免 AgentIPC 子进程误用过期 Agent 产生假失败；`.tmp/wo-v2-ga/m1/run_tests.log` 为固化同步后重跑终态。

编码检查：所有新增/修改的 `.pas/.dpr/.inc/.ps1` 均为 UTF-8 with BOM；`run_tests.bat` / `Tests/build_tests.bat` 为纯 ASCII 无 BOM。7 个 FMX HB 纯数据空壳单元及缺失的 `Inputs` 未被触碰。

## 3. 红线与隔离

- `TCloudStorageType` 6 个枚举值保留为历史兼容契约，未删枚举。
- 7 个 FMX HB 纯数据空壳单元（`Dock`/`PageControl`/`NavTree`/`Tray`/`Grid`/`Waterfall`/`AI`）及 `Inputs` 未触碰。
- 未纳入 M1 提交的历史无关脏文件：`bugfix.md`、`docs/CHANGELOG.md`、`scan/`、`config/scan-policy.yaml`、`Tests/DeepSync.Scan.dpr`、`TestScanCli`、`uScanCli`、`Tests/spw_gates/*` 等。

## 4. 审核与下一步

M1 独立 Commit 完成后交主控审核。**只有审核通过后才允许启动 M2**；本轮不启动 M2，不合并 M1/M2/M3 提交。
