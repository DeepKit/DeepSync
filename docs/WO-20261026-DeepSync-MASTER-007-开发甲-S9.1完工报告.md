# WO-20261026-DeepSync-MASTER-007 §9.1 完工报告（开发甲）

- **报告时间**：2026-10-27 15:45（Asia/Shanghai）
- **依据**：`docs/WO-20261026-DeepSync-MASTER-007-主控审核-退回重修.md` §9 第 1 项
- **范围**：仅 §9.1【P2】加固本轮恢复的两条云任务用例；**未动任何产品代码**
- **结论**：两条用例已与机器负载解耦，**全量下不再失败**；门禁保持 424/0/0。

---

## 1. 主控指出的问题

§9.1 原文：

> `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain` 与
> `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration` 在全量高负载下偶发失败。
> 开发甲已把判据从"轮询 `IsTaskRunning`"改为"用 `StartCloudTask` 同步触发的
> `OnTaskUpdated` 判定"，但仍有残留负载敏感性。需进一步与机器负载解耦，
> 或移入 `SlowIntegration` 分类。

---

## 2. 根因分析（两条各自的负载敏感点）

### 2.1 `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration`

原实现 `StartCloudTask` 之后**当场断言** `IsTaskRunning`：

```pascal
FTaskManager.StartCloudTask(TaskID);
Assert.IsTrue(FTaskManager.IsTaskRunning(TaskID), 'Cloud task should be running before deletion');
```

这是**竞态断言**：S3 worker 拿到无效端点后会快速失败并自行清掉登记。
机器空闲时 worker 还没来得及跑，断言成立；**高负载时 worker 可能在断言前就完成失败收尾**，
`IsTaskRunning` 已为 False ⇒ 假红。与"轮询"无关，是断言时机本身错。

### 2.2 `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain`

核心判据（`OnTaskUpdated` 同步计数）已经是负载无关的。
残留敏感点是**异步收尾的等待窗口只有 5000ms**：

```pascal
Deadline := MakeBoundedDeadline(5000);   // 原值
while FTaskManager.IsTaskRunning(TaskID) and (...) do ...
```

收尾走 `TThread.Queue(nil, …)`，需要主线程 `CheckSynchronize` 泵。
高负载下 5s 内可能泵不到 ⇒ 超时后断言失败。实测本轮门禁前 CPU 采样
**50.9% / 58.5% / 98.9%**，全量时 **44.7% / 72.8% / 42.6%**，5s 确实不够。

---

## 3. 修正（两条都遵循同一原则）

> **同步可观测的事实才断言；异步收尾用宽裕的有界等待，不用固定时长。**

| 用例 | 修正 |
|---|---|
| `..._DeletedWhileRunning_...` | 把"已启动"的判据从竞态的 `IsTaskRunning` 改为**同步的 `OnTaskUpdated` 计数**（`StartCloudTask` 在 spawn worker 之前同步触发，与负载无关）；收尾等待 5000ms → `CLEANUP_TIMEOUT_MS = 30000` |
| `..._CancelBeforeWorkerRuns_...` | 保留已验证有效的 `OnTaskUpdated` 判据；两处收尾等待 5000ms → `CLEANUP_TIMEOUT_MS = 30000` |

`MakeBoundedDeadline(5000)` 硬编码残留：**0 处**（已全部替换为具名常量）。

---

## 4. 验证结果

### 4.1 fixture 单跑

`Tests\TestTaskManager.pas` 所在 fixture（33 条）：

```
Tests Found   : 33
Tests Passed  : 33
Tests Failed  : 0
Tests Errored : 0
```

原始输出：`.tmp\wo007\tm_harden.log`

### 4.2 权威门禁

```
Tests Found   : 428    Tests Ignored : 4
Tests Passed  : 424    Tests Failed  : 0
Tests Errored : 0      Tests Leaked  : 0
```

原始输出：`.tmp\wo007\gate_harden_console.log`、`.tmp\wo007\gate_harden.xml`

**CPU 负载**（各 3 采样点，本次特意在高负载下验证加固有效性）：
- 门禁前：**50.9% / 58.5% / 98.9%**
- 门禁后：**44.7% / 72.8% / 42.6%**

⇒ **在 CPU 峰值 98.9% 的条件下门禁仍 424/0/0**，两条用例未再假红。

### 4.3 全量（不带分类排除）—— **两条用例已不在失败列表**

```
Tests Found   : 502    Tests Ignored : 4
Tests Passed  : 494    Tests Failed  : 4
Tests Errored : 0      Tests Leaked  : 0
```

4 条失败**全部是 `docs/debt.md` B 项已记录的既有族**，与本轮改动无关：

| 用例 | 归属 |
|---|---|
| `TestScreenShare...WithFirstEightOffersAndFirstEightAnswersDropped` | debt.md B 项 RelayBridge viewer 日志断言 |
| `TestScreenShare...WithFirstTwelveOffersAndFirstTwelveAnswersDropped` | 同上 |
| `TestScreenShare...WithFirstSixteenOffersAndFirstSixteenAnswersDropped` | 同上 |
| `TestTCPTransfer.TTestP2PCrossProcess.Test_HelperProcess_CanEstablishAndExchangeData_ThroughSignaling` | debt.md B 项同批次记录的跨进程族 |

**`Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain` 与
`Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration` 均通过** —— §9.1 目标达成。

原始输出：`.tmp\wo007/nocat_harden_console.log`

---

## 5. 树已重新冻结

- **冻结时点**：2026-10-27 15:39:24（Asia/Shanghai）
- **快照**：`D:\_Progs\02Business\DeepSync\.tmp\wo007\frozen_git_status.txt`（已覆盖更新）
- 冻结后只做了构建、跑门禁/全量、写本报告，未再改源码

---

## 6. 状态核验

| 项 | 结果 |
|---|---|
| 8 条恢复用例在位 | ✅ 8/8 |
| `TestTaskManager.pas` BOM | ✅ `239,187,191` |
| 全仓 BOM 缺失 | ✅ **0** |
| `uSyncDatabase.pas` 净零（第三方探针已清除） | ✅ 不在 `git status` 中 |
| 权威门禁 | ✅ 424/0/0（CPU 峰值 98.9% 下仍绿） |
| 全量中我的两条用例 | ✅ 均通过 |
| 产品代码改动 | ✅ **无**（只改测试文件） |

---

## 7. §9 其余项的归属（不在本报告范围）

| §9 项 | 状态 |
|---|---|
| 2.【P1】`Queue(QueueThread)` 死代码 + 统一锁保护 | 主控明示"合并为同一张后续工单"，顺序"先补锁 → 再改 3 处队列目标 → 补回归用例"。**无新工单号，未动工** |
| 3.【P2】`docs/debt.md` C 项 | 随上项一并，未动工 |
| 4.【流程】并发施工管制 | 人管事项，非开发范围 |
| 5. `docs/TICKET-scan-build-output-to-bin.md` | 老板确认由另一程序负责，不在 MASTER 系列 |

---

## 8. 证据文件（绝对路径）

| 内容 | 路径 |
|---|---|
| **树冻结快照（15:39:24）** | `D:\_Progs\02Business\DeepSync\.tmp\wo007\frozen_git_status.txt` |
| 加固后 fixture 单跑（33/33） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\tm_harden.log` |
| 加固后权威门禁（424/0/0） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\gate_harden_console.log` |
| 加固后权威门禁 XML | `D:\_Progs\02Business\DeepSync\.tmp\wo007\gate_harden.xml` |
| 加固后全量（494/4） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\nocat_harden_console.log` |
| 测试工程构建日志 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\testbuild_harden.log` |
| 最终核验脚本 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\final_verify_harden.ps1` |
| CPU 采样脚本 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\cpu_probe.ps1` |

---

## 9. 结束时间

**2026-10-27 15:45:00（Asia/Shanghai）**
