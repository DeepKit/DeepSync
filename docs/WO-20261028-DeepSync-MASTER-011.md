# 工单：GUI 启动间歇性 0xC0000005 崩溃（P0 · 阻塞交付）

- **工单号**: WO-20261028-DeepSync-MASTER-011
- **提出日期**: 2026-10-28 10:26（Asia/Shanghai）
- **提出人**: 主控 AI（MASTER-010 实机验收中发现）
- **前置**: WO-20261027-DeepSync-MASTER-010（验收因此无法完成）
- **性质**: 缺陷修复。**本单不通过，MASTER 系列不得 CLOSE，软件不得交付。**

---

## 0. 发现经过

主控执行 MASTER-010 §1.1（网盘页签实机验收）时，启动 `bin\Win64\Debug\DeepSync.exe`
连续 3 次：**1 次崩溃，2 次存活**。

| run | 结果 |
|---|---|
| 1 | 存活 20s |
| 2 | **退出码 -1073741819（0xC0000005，访问冲突）** |
| 3 | 存活 20s |

对照历史：主控 10-27 09:20、12:40 两次启动均正常（取到窗口标题）。
MASTER-009 完工于 10-27 17:35。**崩溃在 MASTER-009 之后首次被观察到。**

---

## 1. 关键事实：自动化测试全绿，却抓不到这个崩溃

| 证据 | 结果 |
|---|---|
| 权威门禁（主控 17:52 亲跑） | **429 found / 425 passed / 0 failed / 0 errored** |
| 全量不带排除（主控 17:52 亲跑） | **503 found / 499 passed / 0 failed / 0 errored** |
| GUI 实机启动（主控 10-28 亲跑） | **1 / 3 崩溃** |

⇒ **门禁与全量都不覆盖 GUI 启动路径**，所以它们是绿的而软件会崩。
这与 MASTER-005 的 P0（页签漏建被全绿门禁放过）是同一类问题：
**自动化证据充分，但缺"用户真能用"这一层。**

`data\gui-runtime.log` 在崩溃前只写到 `[Bootstrap] DeepSync GUI ... version=1.1.3.0`
与 `[Sentry] DSN not configured`，**没有任何业务日志** ⇒ 崩溃极早，
大概率在 `FormCreate` 或启动自动初始化阶段。

---

## 2. 必须回答的问题

1. **崩溃点在哪？** 用 Delphi 调试器附到 `DeepSync.exe` 复现，取调用栈。
   若无法附调试器，至少在 `FormCreate`、`CreateSyncTabs`、`BuildSyncTabs`、
   `QueueStartupAutoInitialization`、`EnsureSyncthingRunningDirect` 入口/出口加 trace，
   定位到最后一条成功 trace。
2. **是否 MASTER-009 引入？** MASTER-009 改了两件事：
   - `FRunningStateLock` 覆盖面扩大（`FCancelTokens`/3 个 helper 字典/`FRealtimeDatabases`，
     `uTaskManager.pas` 26 处使用）；
   - 3 处 `TThread.Queue(QueueThread, …)` → `TThread.Queue(nil, …)`，
     **实时引擎注册从 worker 线程改到主线程执行**。
   
   **重点怀疑第 2 项**：引擎注册现在落在主线程，与 UI 自身在 `FormCreate` 里对
   `FRealtimeEngines`/`FAgentLocalTasks` 的访问可能形成新的竞态或重入。
   请用 `git stash` 把 `uTaskManager.pas` 回退到 MASTER-009 前状态后跑同样的 3 连启动
   做 A/B（**恢复后必须 `git status --short` 校验，不得只信脚本回显**——
   MASTER-007 已有此教训）。
3. **是否与已记录的偶发 AV 同源？** MASTER-007 §8.4 记录门禁内
   `Test_RemoteCommand_ImportCreateFlow_AddsTask` 偶发 0xC0000005；
   MASTER-008 R-2 记录全量 `ScreenViewerFormPreserves...` 偶发 0xC0000005。
   三者的共同点值得一并查（是否同一根因的不同表现）。
4. **为何测试抓不到？** 评估是否需要新增"GUI 启动冒烟"用例
   （至少 `TMainForm.Create` + `BuildSyncTabs` + 一次启动自动初始化）。

---

## 3. 硬约束

1. **不得通过改测试断言或放宽门禁让证据变绿。**
2. A/B 回退后必须校验 `git status --short`，且**只回退 `src/core/uTaskManager.pas` 一个文件**，
   不得整树 `checkout`（MASTER-007 事报故即因整树回退 + 恢复失败）。
3. 若崩溃无法稳定复现，**必须给出复现率统计**（≥10 连启动），不得用"没复现"结案。
4. 所有原始输出存 `.tmp/wo011/`。

---

## 4. 验收标准

1. 定位到崩溃点并给出调用栈或最后成功 trace；说明根因。
2. **10 连启动 0 崩溃**（主控复核）。
3. 若确属 MASTER-009 引入，修复后 MASTER-009 的验收项（3 处 `nil`、锁覆盖、
   新回归用例）**不得回退**，只能在此基础上修。
4. 权威门禁仍 425+ passed / 0 failed / 0 errored；全量不得新增失败。
5. 补一条 GUI 启动冒烟用例（或说明为何不可行）。
6. MASTER-010 §1.1/§1.2 的实机验收在崩溃修复后**重新执行**，必交截图与 trace。
7. 提审前冻结树并附 `git status --short` 快照；报告含「测试集变化」四要素。

---

## 5. 交付物

- 修复报告：`docs/WO-20261028-DeepSync-MASTER-011-开发甲-修复报告.md`
- 证据目录：`D:\_Progs\02Business\DeepSync\.tmp\wo011\`
