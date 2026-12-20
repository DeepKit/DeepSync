# 工单：`Queue(QueueThread)` 死代码修复 + 任务集合统一锁保护

- **工单号**: WO-20261027-DeepSync-MASTER-009
- **提出日期**: 2026-10-27 16:46（Asia/Shanghai）
- **提出人**: 主控 AI
- **前置**: WO-20261026-DeepSync-MASTER-007（§3 立项说明 + §9 移交项）
- **性质**: 缺陷修复工单。**两步必须同单完成**，理由见 §1.2。

---

## 0. 背景

MASTER-007 报告 §3 已立项并给出三要素，主控核准其排期建议。本工单即该立项的正式派发。

**已知事实（MASTER-007 §3.1，主控未逐行复核，施工时需自行确认行号）**：
`src/core/uTaskManager.pas` 的 `StartLocalTask` worker 内共 **3 处**
`TThread.Queue(QueueThread, …)`，其中 `QueueThread := TThread.CurrentThread`（约 `:3461`）。
该 worker 从不调用 `CheckSynchronize` ⇒ 这 3 个队列过程是死代码。

| 位置 | 队列过程做什么 | 死代码后果 |
|---|---|---|
| 约 `:3556` | 实时引擎注册：`FRealtimeEngines`/`FRealtimeDatabases.AddOrSetValue`、任务置 `otsRunning` + `otrpWatchingAndScanning`、写 `FLastSync`、发 `OnTaskUpdated` | 引擎从不进字典 ⇒ `IsTaskRunning` 对刚启动的实时任务返回 False；UI 看不到"监控中"相位；`StopLocalTask`/`DeleteLocalTask` 找不到引擎可停 |
| 约 `:3624` | 初始补偿扫描完成后的完成回调（记同步结果到 UI 日志） | 扫描结果不上报 |
| 约 `:3728` | worker 异常分支收尾：任务置 `otsError`、摘除引擎/DB/取消令牌/三个 helper、`ReleaseLocalWorkerThread` | **异常路径清理整段不执行** ⇒ 异常退出时 `FRunningTaskIDs`/`FCancelTokens`/helper 残留 |

对照：`TSyncProgressHelper.HandleProgress`（约 `:383`）用 `TThread.Queue(nil, …)`，是正确的
（nil = 主线程），即 MASTER-005 D7 的修法。

---

## 1. 施工范围与顺序（硬约束）

### 1.1 第一步：统一锁保护
把以下集合的**读写**统一纳入锁保护。锁的选择由施工方定并说明理由：

- `FCancelTokens`
- 三个 helper 字典（`FProgressHelpers`/`FCompleteHelpers`/`FLogHelpers`）
- `FRealtimeDatabases`
- 已有 `FRunningStateLock` 覆盖的 `FRunningTaskIDs`/`FRealtimeEngines` 一并审视是否需调整粒度

要求：
- 锁为**叶子锁**，不在持锁期间获取其它锁，无锁序反转；
- 不得在持锁期间做 IO、IPC、`Sleep`、无界等待；
- 现有 `FRealtimeEnginesDrainingLock`、`FRealtimeStartupScanLock`、`FBulkTaskOpLock`
  （MASTER-006 新增）与新锁的边界要划清，不得出现同一集合两把锁都能进的情况。

### 1.2 第二步：改 3 处队列目标
把 §0 表中 3 处 `TThread.Queue(QueueThread, …)` 改为 `TThread.Queue(nil, …)`。

**为什么两步必须同单**：改队列目标会让原本在 worker 线程执行的字典写入**改到主线程执行**，
写入点数量与并发面都变了。**先补锁再改目标**，锁才覆盖得住；反序会在两步之间留下
"主线程写 + worker 写"并存却无锁的窗口。

### 1.3 第三步：补回归用例
新增一条用例：**实时任务启动后 `IsTaskRunning` 为真、且引擎确已注册进
`FRealtimeEngines`**。这条正是 MASTER-005 门禁全绿却放过 D1  P0 的同型缺口——
当时缺的恰是"页签是否被创建"这类存在性断言。

---

## 2. 明确不做的事

- **不改 `StartRemoteTask` / `StartCloudTask` 的 HTTP 超时**（MASTER-006 §2 已论证）。
- **不动 `docs/debt.md` B 项**（ScreenShare/relay 跨进程既存失败）。
- **不动 Scan 相关文件**（`Tests/DeepSync.Scan.dpr`、`Tests/build_scan*.bat`、
  `docs/TICKET-scan-build-output-to-bin.md`）——由另一程序负责，老板 2026-10-27 确认。
- 不做范围外的顺手优化。

---

## 3. 风险与必须核查的点

1. **队列过程改到主线程后，`StopLocalTask`/`DeleteLocalTask` 的时序会变**：
   引擎注册从"worker 里异步"变成"主线程异步"，删除可能在注册前到达。
   需确认 `DeleteLocalTask` 在引擎未注册时的行为（MASTER-007 §1.3 提到
   `DeleteLocalTask` 设计上会在引擎未 join 时拒绝删除并保留任务，约 `:3328`）。
2. **`BeginShutdown` 已在 MASTER-006 §4.1 纳入 `FRunningStateLock`**，
   本单扩锁时要确认不破坏该处（无跨锁调用）。
3. **MASTER-005 历史崩溃**：`Runtime error 216` 的根因是线程未 CoInitialize 却解析
   COM XML。本单所有新增/改动的线程若会碰 XML，必须先确认
   `uSyncthingAPI` 的 `DefaultDOMVendor := 'Omni XML'`（进程级，主控早期修复）仍然有效。
4. **锁粒度与性能**：`IsTaskRunning` 在轮询路径上被高频调用，
   加锁后不得引入明显延迟（不得在锁内做字典遍历以外的重活）。

---

## 4. 验收标准

1. §0 表中 3 处 `QueueThread` 全部改为 `nil`，`grep` 证实 `StartLocalTask` worker 内
   无 `TThread.Queue(QueueThread` 残留。
2. §1.1 所列集合的读写均在锁内；给出锁清单与各自覆盖的集合，说明为何无同一集合两把锁。
3. §1.3 新用例通过，且**能在旧代码上失败**（先验证用例有效性再修）。
4. 权威门禁 **428 found / 424+ passed / 0 failed / 0 errored**，附 CPU 负载。
5. 全量（不带分类排除）不得新增失败；既有失败须仍为 `docs/debt.md` B 项同一集合。
6. 只改 `src/` 与 `Tests/`；**不动 Scan 相关文件、不动 `src/core/uSyncthing*.pas` 的归属判定**。
7. 提审前冻结工作树并附 `git status --short` 快照；报告必须含「测试集变化」一节
   （新增/删除/净变化/passed 变化原因四要素）。

---

## 5. 交付物

- 修复报告：`docs/WO-20261027-DeepSync-MASTER-009-开发甲-修复报告.md`
- 证据统一存 `.tmp/wo009/`，报告内给绝对路径
- 门禁原始输出、DS-006 对账源、CPU 采样、锁清单、测试集变化对照表
