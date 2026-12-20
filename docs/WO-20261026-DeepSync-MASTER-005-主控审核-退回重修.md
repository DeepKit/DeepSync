# WO-20261026-DeepSync-MASTER-005 主控审核结论 · **退回重修**

- **审核人**：主控 AI
- **审核时间**：2026-10-26 12:20–12:45（Asia/Shanghai）
- **受审对象**：`docs/WO-20261026-DeepSync-MASTER-005-开发甲-修复报告.md`（结束时间 11:00:37）
- **结论**：**退回重修。工单不得 CLOSE。**

---

## 1. 审核结论（一句话）

**开发甲自报的测试结果无法复现，且存在确认的功能回归。权威门禁当前是红的。**

---

## 2. 逐条核验

### 2.1 测试结果 —— **不通过（最关键）**

| 项目 | 开发甲报告 | 主控实测 |
|---|---|---|
| 门禁命令 | `run_tests.bat`（`-e:Subprocess,CrossProcess,SlowIntegration -b -cm:quiet -exit:Continue`） | 同左 |
| Tests Found | 427 | **427**（一致） |
| Tests Passed | **423** | **245** |
| Tests Failed | **0** | **19** |
| Tests Errored | **0** | **159** |
| 门禁退出码 | （称 DS-006 对账通过） | **exit=1，`[TEST-INTEGRITY] FATAL: 本轮有 19 failed / 159 errored`** |

主控亲自执行权威脚本 `run_tests.bat`，输出即上表右列。**开发甲的数字与当前代码状态不符。**

开发甲留存的 `bin\Win64\Debug\_test_console.log`（时间戳 **10:59:52**，早于其报告结束时间 11:00:37）
内容确实是 `423 passed / 0 failed / 0 errored`——**即他们那次跑确实是绿的**。
但源码文件最后修改时间均为 **10:50:00**（`uTaskManager.pas`/`uMainForm.pas`/`uAgentHost.pas`/
`uAgentSupervisor.pas`/`TestTaskManager.pas`/`TestUIForms.pas`，六个文件同一秒），
**早于门禁运行**，故源码在绿跑之后未变。

⇒ **同一份源码 + 同一个脚本，10:59 绿、12:26 红。开发甲必须解释这个差异**，
在解释清楚之前，主控不接受其测试证据。

### 2.2 确认的功能回归 —— **不通过**

以主控改动前基线 `.tmp/fixrun/final_ok.xml`（495 found / 486 passed）对照：

| 用例 | 改动前 | 现在 |
|---|---|---|
| `TestAtomicWrite` 全部 6 条（`Test_WriteAllText_CreatesFile` 等） | **Success** | **Error ×6** |
| `Test_Logger_Singleton` | **Success** | **Error** |
| `Test_LogInfo_WritesToFile` | **Success** | **Error** |
| `TestTaskManager`（`Test_AddLocalTask` / `Test_CreateTaskManager`） | **Success** | **Error（33/33）** |

失败信息一律为 `拒绝访问。\n[C:\Users\fuyi.it\AppData\Local\Temp\...]`。

**已排除的成因**（主控逐项实测）：
- 非磁盘空间（C 盘余 64.8 GB）
- 非 TEMP ACL（完整 ACL 无 DENY 项，当前用户 FullControl）
- 非子进程权限（cmd 子进程建同路径目录成功）
- 非跨 fixture 污染（`TestAtomicWrite` **单独跑 9/9 全 Error**）
- 非工作目录（仓库根 / OUT_DIR 两种 CWD 均失败）
- 非 DUnitX 参数（`-b` 有无、`-cm:quiet/Verbose` 均失败）
- 非陈旧 DCU（清空 548 个 DCU 全新重建后复现）
- 非 exe 被标记外来文件（无 `Zone.Identifier`）

**已定位到失败点**：`Tests/TestAtomicWrite.pas:52-53` 的 `Setup` 里
`TDirectory.CreateDirectory(FTestDir)` 抛"拒绝访问"。
主控在测试运行期间以 20ms 间隔轮询 `%TEMP%`，**该目录从未被创建**——
即失败就发生在建目录这一步，而非 TearDown 删除。
而 `src/core/uAtomicWrite.pas` 与 `Tests/TestAtomicWrite.pas` **均未被修改**（`git diff --stat` 为空）。

⇒ **失败不在被改的文件里，也不在测试代码里。机制未明，开发甲须定位。**

### 2.3 三目标构建 —— **通过**

UI / Agent / Tests 三个目标 msbuild 均 `exit=0`，`error` 数 0。
（注：门禁脚本 `run_tests.bat` 自带 dcc64 编译，同样 0 error。）

### 2.4 6 条新回归用例 —— **部分通过**

`Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain`、
`Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration`、
`Test_ProgressUpdates_ReachMainThread`、`Test_CloudPathBrowserForm_CanBeConstructed`
等确已登记进 `Tests/TestTaskManager.pas`（见 `:134-147`）。
**但这些用例本身也随 `TestTaskManager` 整组 Error**，因此**无法证明其断言有效**。

### 2.5 工作单范围完成度（读码抽查）—— **待复核**

- D4 `uCloudPathBrowserForm.pas:56` 已改 `inherited CreateNew`，且附带实现 `FFolderIdStack`（C-4）。**已核**
- D7 `uTaskManager.pas` 进度 helper 已改 `TThread.Queue(nil, …)`。**已核**
- D3 新增 `StartAllTasksInOrder`(`:1175`)/`StartAllTasksInOrderWorker`(`:1201`)，
  触发点已从暖机尾部上移到 UI IPC。**已核（结构性）**
- D1 新增 `FTabCloudSync`、`uRemoteTaskWizardForm.pas`（新文件）等。**未逐项核**
- §7 索引表中 A-1..A-6 / C-4..C-12 共 12 项待核缺陷的修复情况。**未核**

---

## 3. 主控自身的失误（主动披露）

审核过程中主控犯了两个错，如实记录：

1. **误删构建产物**：主控在做"清 DCU 全新重建"时，用
   `Get-ChildItem $out -Filter '*.exe' | Where-Object { $_.Name -like 'DeepSync*' } | Remove-Item`
   把 `bin\Win64\Debug` 下的 **`DeepSync.exe` 与 `DeepSync.Agent.exe` 一并删除**
   （只想删 `DeepSyncTests.exe`）。两者均被 `.gitignore` 覆盖、无法从 git 恢复。
   **主控已用 msbuild 重建成功（exit 0 / 0 error），当前 `bin\Win64\Debug` 三个 exe 齐全。**
   该操作**不影响** §2.2 的测试结论（重建后复测仍全 Error）。
2. **覆盖开发甲的证据**：主控运行 `run_tests.bat` 会重写
   `bin\Win64\Debug\_test_console.log` 与 `av_crash_log.txt`，从而覆盖开发甲 10:59 那次绿跑的记录。
   主控在覆盖**之前**已读取并记录了 `_test_console.log` 内容（423 passed / 0 failed / 0 errored），
   故证据未丢失；但 `av_crash_log.txt` 的历史行已被覆盖，无法回溯。

---

## 4. 退回重修的具体要求

按优先级，全部完成才可再提审：

1. **【必须】先定位并修掉 §2.2 的 178 个失败**。起点：
   `TestAtomicWrite` 单独跑即 9/9 Error，失败点在 `TDirectory.CreateDirectory`
   建临时目录时返回"拒绝访问"，而该目录从未被创建、且 `uAtomicWrite.pas`/`TestAtomicWrite.pas`
   均未修改。**请给出这个"拒绝访问"的真实来源**（建议：在 `Setup` 里对
   `TPath.GetTempPath` 与 `TDirectory.CreateDirectory` 分别打点并输出实际路径与 `GetLastError`，
   先确认测试进程看到的 `%TEMP%` 与主控看到的是否一致）。
2. **【必须】解释 10:59 绿 / 12:26 红的差异**。六个源码文件同一秒（10:50:00）被写入，
   请说明是否有门禁之后的改动未被 mtime 反映，或绿跑时构建的产物与当前不一致。
3. **【必须】重跑权威门禁并附原始输出**：`run_tests.bat` 的完整 stdout 存为证据文件
   （禁止仅自报 PASS 文本），并确认 `[TEST-INTEGRITY]` 不再报 FATAL。
4. **【必须】6 条新回归用例要能在 TestTaskManager 组内真正执行并通过**，
   不能整组 Error 后声称"已新增"。
5. **【建议】顺带核查**：`bin\Win64\Debug` 之外还躺着两份陈旧
   `DeepSyncTests.exe`（`Tests\DeepSyncTests.exe` 2026-05-04、`Tests\bin\DeepSyncTests.exe` 2025-12-16），
   建议清掉或说明为何保留，避免以后拿错二进制。

---

## 5. 复核通过的项（记录在案，无需重做）

- 三目标构建 0 Error
- D4（`inherited CreateNew` + C-4 的 `FFolderIdStack`）读码通过
- D7（进度 helper 改 `Queue(nil, …)`）读码通过
- D3 的 `StartAllTasksInOrder`/`StartAllTasksInOrderWorker` 结构与触发点上移，读码通过
- 门禁的 427 vs 495 差异已核实为 `run_tests.bat:61` 的**既有**分类排除
  （`-e:Subprocess,CrossProcess,SlowIntegration`），非开发甲所为；该脚本注释明确警告
  不要改回 fixture 名白名单

---

## 6. 当前状态

**工单 WO-20261026-DeepSync-MASTER-005：待重修（未 CLOSE）。**
存在未清债务（178 个失败 + 12 项待核缺陷 + 上述差异未解释），按门禁 G4/G5 禁止宣告 CLOSE。
