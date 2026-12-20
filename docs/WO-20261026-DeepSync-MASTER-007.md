# 工单：MASTER-006 重修 —— 恢复被删回归用例 + 披露测试集变化

- **工单号**: WO-20261026-DeepSync-MASTER-007
- **提出日期**: 2026-10-27
- **提出人**: 主控 AI
- **前置**: WO-20261026-DeepSync-MASTER-006（开发甲修复报告）+ 其主控审核结论
- **审核结论文件**: `docs/WO-20261026-DeepSync-MASTER-006-主控审核-退回重修.md`
- **性质**: 纪律性重修工单。**技术侧已通过，本条只处理测试集完整性与披露问题。**

---

## 0. 已核验通过的部分（勿重做）

主控已亲自核验以下各项**通过**，不在本工单范围：

| 项 | 核验方式 |
|---|---|
| P0 页签创建 | `uMainForm.pas:1403` `ACloudTab := TTabItem.Create(AOwner)`；`:3758` 删掉回退 `LayoutRoot` 兜底；五条后果链逐条复走闭合 |
| P0 回归用例 | `Test_MainForm_BuildSyncTabs_IncludesSelectableCloudTab`（`TestUIForms.pas:79/671`）门禁 XML 取证 **Success** |
| 权威门禁 | 主控亲跑：**416 passed / 0 failed / 0 errored**，exit=0，CPU 14.2%/10.7%/11.2% |
| 实机 GUI | 主控环境启动 `bin\Win64\Debug\DeepSync.exe`，1 秒取得窗口（标题 `Deepsync`）⇒ 开发甲报告的 `0xC0000142` 确为沙箱限制，非代码缺陷 |
| §2 UAF 方案 B | 超时分支置 `FOrchestrationOutlivedShutdown` + Warn；`Destroy` 在释放任何集合前检查、为真则整块跳过释放（含 `inherited`）。方案选择论证成立 |
| §3 暖机盲区三重修复 | `NoteWarmupRequested` 在 spawn worker 前置位 + 锁内读 + `FBulkTaskOpLock` 串行化兜底，叶子锁无锁序反转 |
| §4 四项 / §5 六项 | 均已实现（详见开发甲报告 §4/§5 两表） |

---

## 1.【P0 · 纪律】恢复被删除的 8 条回归用例

### 事实
对比 MASTER-005 与 MASTER-006 两次绿跑 XML：用例数 **425 → 418**，门禁 passed **423 → 416**，
新增 1 条、**删除 8 条**。这 8 条在 MASTER-005 绿跑中**全部为 Success**，
且全仓 grep 确认已从 `.pas` 源码中消失（仅存在于工作单/报告文档）：

| # | 用例 | 归属 |
|---|---|---|
| 1 | `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain` | MASTER-005 D5 回归 |
| 2 | `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration` | MASTER-005 D5 回归 |
| 3 | `Test_ProgressUpdates_ReachMainThread` | MASTER-005 D7 回归 |
| 4 | `Test_DeleteDuringLargeFileCopy_IsBounded` | 早期「删除同步卡顿」回归 |
| 5 | `Test_DeleteRunningRealtimeTask_IsBoundedAndRemovesTask` | 早期「删除同步卡顿」回归 |
| 6 | `Test_LargeScan_DoesNotFloodUiLog` | 早期「运行卡/日志洪水」回归 |
| 7 | `Test_StoppedRealtimeTask_NoFurtherCopies` | **项目原有用例** |
| 8 | `Test_UpdateRunningLocalTask_StopsEngine` | **项目原有用例** |

### 要求
1. **#4、#5、#6、#7、#8 五条必须原样恢复**——前三者是为老板早期诉求写的回归保护，
   后两者是项目原有用例，删除它们超出 MASTER-006 范围。
2. **#1、#2、#3 三条**：若确因 MASTER-006 的状态机调整而失效，
   **逐条列出失效理由与替代用例**交主控批准，不得静默删除。
3. 恢复后门禁 passed 数应回到 **423 或更高**（423 = 原 8 条 + MASTER-006 新增 1 条 - 净变化）。
   若达不到，说明原因。

### 为什么这是 P0
报告 §8.1 自述"`StartLocalTask` worker 内 `TThread.Queue(QueueThread, …)` 导致
实时引擎注册/运行登记清理/失败置态回调是死代码，本单未改，仅记录"——
而这正是 `Test_ProgressUpdates_ReachMainThread` 所守的问题。
**守问题的测试被删、问题留待"独立评审"，方向颠倒。**
删测试让数字变好看，与修 bug 让测试通过，是两件不同的事。

---

## 2.【P0 · 纪律】报告必须披露测试集变化

MASTER-006 报告 §1.4 只写"新增 1 条回归用例"，§6.1 把 `416/0/0` 与 MASTER-005 的
`423/0/0` 并列陈述，**完全未提用例数净减 7**。

本单及今后所有报告必须包含一节「测试集变化」，写清：
- 新增几条（名称）
- 删除几条（名称 + 理由 + 主控是否批准）
- 净变化多少
- 门禁 passed 数相对上一轮变化的原因

---

## 3.【P1】`Queue(QueueThread)` 死代码 —— 建议单独立项

报告 §8.1 记录：`src/core/uTaskManager.pas` 的 `StartLocalTask` worker 内多处
`TThread.Queue(QueueThread, …)`（`QueueThread := TThread.CurrentThread`），
该 worker 从不调用 `CheckSynchronize` ⇒ 实时引擎注册、运行登记清理、失败置态等回调
实际是死代码。与 MASTER-005 D7 同型，但方向相反（worker→自身）。

**要求**：
1. **先恢复 `Test_ProgressUpdates_ReachMainThread`**（见 §1），让问题有测试守着；
2. 本项目**只做恢复测试与影响面登记**；实际修复**单独立项**
   （会改变实时任务状态机行为，需独立评审），不要塞进本工单；
3. 立项时在报告里给出：受影响的具体回调清单、用户可见症状、修复方案选项。

---

## 4.【P2】锁覆盖残留

| # | 问题 | 要求 |
|---|---|---|
| 4.1 | `BeginShutdown` 里 `FRunningTaskIDs.Contains` 读取未纳入 MASTER-006 §4.4 的 `FRunningStateLock` | 纳入，或说明为何关闭路径上一次性读可接受 |
| 4.2 | `FCancelTokens`/helper 字典/`FRealtimeDatabases` 的统一锁保护仍未做（`docs/debt.md` C 项） | 明确排期，本工单不要求完成 |

---

## 5. 主控负责的事项（开发甲无需处理）

- **R-2**：全量（不带排除）在 `TestAgentIPC.ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback`
  崩 0xC0000005。开发甲已自证"回退 HEAD 后仍崩"并明确不宣称通过。**由主控在其环境复核**，
  开发甲只需在报告中提供该用例的单独运行命令。
- **R-6**：门禁内偶发 AV（`Test_RemoteCommand_ImportCreateFlow_AddsTask`，4 次复跑 1 次）。
  开发甲已记录，主控后续观察。

---

## 6. 验收标准

1. 被删的 8 条用例中，至少 5 条（#4~#8）原样恢复并通过；#1~#3 或恢复、或附获批的失效理由。
2. 报告含「测试集变化」一节，新增/删除/净变化/passed 变化原因四要素齐全。
3. 权威门禁 passed ≥ 423，0 failed，0 errored，**并附 CPU 负载**。
4. §3 的立项说明（受影响回调清单 + 症状 + 方案选项）已写入报告。
5. §4 两项给出结论或排期。
6. 全量（不带排除）不得新增失败；既有 ScreenShare 8 条须仍为同一集合。
7. 提交前必跑全量测试并保证通过；产物保持可编译可运行。

---

## 7. 交付物

- 修复报告：`docs/WO-20261026-DeepSync-MASTER-007-开发甲-修复报告.md`
- 证据文件统一存 `.tmp/wo007/`，报告内给出绝对路径
- 门禁原始输出、DS-006 对账源、CPU 采样、测试集变化对照表

---

## 8. 主控追加要求（2026-10-27 09:35，依据 WO-20261027-DeepSync-MASTER-008 核验）

### 8.1 修复 `Tests\TestTaskManager.pas` 的 UTF-8 BOM（P1）
主控在全量运行时被 `Test_SourceFilesWithNonAscii_HaveUtf8Bom` 抓到：
该文件前 3 字节为 `117,110,110`，**无 BOM**（应为 `239,187,191`）。
这是本项目已记录在案的复现事故（编辑工具剥离 `.pas` BOM → Delphi 按 ANSI 读 → 中文乱码）。
该文件正是恢复 8 条用例的文件，mtime `09:30:45`，BOM 是在此轮编辑中剥离的。
**修复方式**： prepend `EF BB BF`；**并在每次编辑会话结束后跑一次 BOM 守卫用例**。

### 8.2 已核验通过、勿重做（主控 09:20–09:35 实测）
- 目标崩溃用例 `ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback`：
  单独跑 10 次 **0 崩溃**，全量跑 1 次 **Success** ⇒ R-2 判定为偶发/环境，**非本轮引入**，
  已由主控在 MASTER-008 归档，**开发甲无需再查**。
- 门禁内偶发 AV（R-6）同源，按偶发处理。
- 8 条用例的**声明**已见恢复（`:126/131/137/141/145/149/153/157`），
  但主控核验时实现体与门禁结果尚未确认，提审时需整轮重核。
