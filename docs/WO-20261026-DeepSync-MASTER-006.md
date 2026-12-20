# 工单：MASTER-005 重修 —— 网盘页签未创建（P0）+ 编排线程竞态（P1）

- **工单号**: WO-20261026-DeepSync-MASTER-006
- **提出日期**: 2026-10-26
- **提出人**: 主控 AI（依据 WO-20261026-DeepSync-MASTER-005 审核结论）
- **前置工单**: WO-20261026-DeepSync-MASTER-005（含开发甲修复报告与主控两份审核）
- **性质**: 缺陷重修工单。**上一轮主体修复成立，本轮只修新发现问题，不做范围外改动。**

---

## 0. 背景与通过项（勿重做）

MASTER-005 的以下部分已经主控核验通过，**不在本工单范围**：
- TEMP 根因诊断与 `run_tests.bat` 修复（纯追加 34 行，DS-006 未动）
- D2 新建任务立即上屏、D4 `CreateNew`、D5 提前取消收尾、D6 token 快照、D7 进度 helper
- A-2 / A-3 / A-4 / C-4 / C-5 / C-7 / C-8 / C-9 / C-11
- 6 条新回归用例（门禁 XML 逐条取证均 Success）

**已知环境事实**：门禁在机器负载高时会因计时阈值假红（`Test_Create100SmallFiles`
<5s、`Test_Create500SmallFiles` <30s，干净环境实测 1.16s / 6.31s）。
主控实测无测试进程时 CPU 仍 96%。**报门禁结果时请附当时 CPU 负载**，避免把环境红当代码红。

---

## 1.【P0】`FTabCloudSync` 从未被创建 —— 云端 UI 完全不可达

### 证据
`src/forms/uMainForm.pas` 中 `FTabCloudSync` 全部 13 处引用：
声明 `:93`、`:= nil` `:834`、6 处 `ActiveTab = FTabCloudSync` 比较
（`:1216`/`:7179`/`:7219`/`:9239`/`:10315`/`:10387`）、
2 处 `if Assigned(...)` 守卫（`:2694`/`:3733`）、1 处赋值 `:9107`。
**没有任何一处 `FTabCloudSync := TTabItem.Create(Self)`**
（对照 `FTabRemoteSync` 在 `:1389-1392` 有创建，`FTabLocalSync` 在 `:1385-1387`）。

### 后果链（请逐条验证后修复）
1. 页签不存在 ⇒ 用户看不到"网盘同步任务"页签，无法查看/管理云端任务；
2. `CreateCloudTaskPanel`(`:3733`) 的 `if Assigned(FTabCloudSync)` 不成立 ⇒ 回退
   `ParentControl := LayoutRoot`(`:3736`)，**面板挂错容器**；
3. 6 个分发点全部与 nil 比较 ⇒ 恒 False，云端分支**全是死代码**；
4. `HandleHeaderCloudSyncClick`(`:9107`) 把 `ActiveTab` 赋成 **nil** ⇒ 页签条失去活动页；
5. `FBtnCloudSync`（"增加网盘同步"）在 `CreateCloudTaskPanel`(`:3560-3568`) 内创建、
   父容器是 `FCloudTaskPanel`；而 `CreateCloudTaskPanel` 唯一可达调用者是
   `EnsureCloudSyncPageCreated`(`:1673`)，其唯一非死路径是 `HandleHeaderCloudSyncClick`(`:9108`)
   ——**"按钮的 OnClick 调用创建该按钮的例程"，链路不可达**。

### 修法
1. 在 `CreateSyncTabs` 中补 `FTabCloudSync := TTabItem.Create(Self)` + `Parent` + `Stored` + `Text`，
   与 `FTabRemoteSync`(`:1389-1392`) 完全同型；
2. 修完后**逐条走查上述 5 条后果链**，确认面板父容器、分发点、`ActiveTab` 赋值、
   按钮创建与可达性全部正常；
3. **补回归用例**：断言云端页签存在、可切换、切换后 `IsCloudSyncVisible` 为真。
   **上一轮门禁全绿却放过这个 P0，根因就是没有用例覆盖"页签是否被创建"。**

---

## 2.【P1】`ReleaseStartAllTasksThread` 20s 超时泄漏 ⇒ 必然 UAF

### 证据
`src/core/uTaskManager.pas`：`Destroy` 中 `FIsDestroying := True`(`:1478`)
→ `ReleaseStartAllTasksThread`(`:1483`) → 暖机回收(`:1486`) → CancelTokens 信号(`:1490`)
→ `FRealtimeEngines` 释放(`:1585`) → `FCancelTokens` 释放(`:1654`) → `FRunningTaskIDs` 释放(`:1672`)。
`ReleaseStartAllTasksThread` 20s 超时后走泄漏分支(`:1140-1165`)：
**线程仍活着，而 `Destroy` 继续释放上述集合 ⇒ UAF**，且线程对象与取消事件一并泄漏无人回收
（`FreeOnTerminate := False`）。

**入口**：`StartRemoteTask` 可走 config.xml 回退(`:3990-4001`) 且含 HTTP 30s 响应超时，
步内阻塞不可中断（步间等待是 200ms 切片可取消，步内不行）。

> 此项与开发甲在 MASTER-005 报告中披露的**一次性 `0xC0000005` 未复现崩溃特征最吻合**。

### 修法（二选一，需说明取舍）
- **方案 A**：把 `StartRemoteTask` 的 HTTP 响应超时压到 20s 以下，保证步内调用可在
  `ReleaseStartAllTasksThread` 的超时窗口内返回；
- **方案 B**：泄漏分支改为"留痕 + 延迟回收"（例如把集合释放推迟到线程确认真亡后），
  绝不让 `Destroy` 在编排线程存活时释放它要用的集合。

---

## 3.【P1】暖机盲区 ⇒ 编排与暖机并发无锁写同一批集合

### 证据
`StartAllTasksInOrderWorker`(`:1214`) 的等待条件为
`Assigned(FSyncthingWarmupThread) and (not FSyncthingWarmupThread.Finished)`。
而 Agent 侧 `QueueTaskManagerWarmup`（`src/agents/uAgentHost.pas:275-336`）只排队 spawn，
`FSyncthingWarmupThread` 的赋值发生在 worker 内(`:2356`)**且无锁**。
若编排线程先读到 nil（或暖机从未被触发），**90s 等待整个跳过** ⇒
编排与暖机并发跑 `RestorePersistedLocalTasks` / `RefreshRemoteTasksFromSyncthing`，
无锁写 `FLocalTasks`/`FRemoteTasks`/`FRealtimeEngines`/`FCancelTokens`/`FRunningTaskIDs`。

### 修法
把暖机对象纳入 `FSyncthingConnectLock`，或用"暖机世代号"等待，
确保"暖机未启动"与"暖机已结束"两种状态都能被正确等待。

---

## 4.【P2】编排可观测性与判据失真

| # | 问题 | 位置 | 修法 |
|---|---|---|---|
| 4.1 | 第 1 步超时后 `Result` 仍为 True，`:1230` **误报 "local tasks ready"** | `WaitForLocalTasksReady` `:1259-1300` | 超时返回 False |
| 4.2 | 第 3 步 `StartCloudTasksInOrder` **无超时上界** | `:1396-1423` | 补上界 |
| 4.3 | 新 IPC action 未按惯例调 `RequestSnapshotRefresh`，编排进度只能等自然刷新 | `uAgentHost.pas:1526-1533`（对照 `:1491`/`:1513` 惯例） | 补调用 |
| 4.4 | `IsTaskRunning`(`:3739-3743`) 无锁读 `FRunningTaskIDs`/`FRealtimeEngines` | — | 加锁或改为经公有方法 |

---

## 5.【P2/P3】MASTER-005 §7 中未修/部分修的残留

| # | 严重度 | 位置 | 问题 | 修法 |
|---|---|---|---|---|
| 5.1 | P2 | `uNewCloudTaskForm.pas:286-290`、`:142-150` | 表单下拉仍 5 项无 WebDAV，`LoadTaskData` 的 case else 仍静默落 S3。当前仅靠调用方(`uMainForm.pas:8215-8220`)前置拦截，**任何新调用方接入即复现静默降级** | 表单内显式拒绝或补项 |
| 5.2 | P2 | `uNewCloudTaskForm.pas:883/920/950` | `FAuthState` 生成后全程无校验点。手工粘码流程下可降级接受，但须注释明示"state 不校验是设计取舍" | 补注释 |
| 5.3 | P3 | `uNewCloudTaskForm.pas:264` | `RectPanel.Height := 620` 固定高度，低分屏超窗 | 自适应 |
| 5.4 | P3 | `uCloudPathBrowserForm.pas:141-163` | `RefreshList` 仍主线程同步 `FClient.ListChildren`，网络期间整个 UI（含父对话框）冻结 | 仿 `uMainForm` 匿名线程 + `TThread.Queue` 移出主线程 |
| 5.5 | P3 | `uCloudPathBrowserForm.pas:161` | except 里用裸 `T('CloudPathBrowser.LoadFailedFmt')`——C-11 同类问题在该单元漏改，缺 key 显示原始键名 | 改 `Tr(key, default)` |
| 5.6 | P3 | `uNewCloudTaskForm.pas:586-595` | 编辑已授权任务时无意切走类型再切回，token 被清须重走 OAuth，缺"授权已失效"提示 | 切回时提示 |

---

## 6. 验收标准

1. **【P0 必须有实机证据】**：除权威门禁绿跑外，附**实机截图或 startup trace**，
   证明"网盘同步任务"页签真实出现、可切换、且能列出云端任务。
   **纯单测过不了这个 P0——上一轮正是这样被放过的。**
2. 新增"云端页签存在且可切换"回归用例并通过。
3. `ReleaseStartAllTasksThread` 超时路径不再有 UAF 窗口（说明选了方案 A 还是 B 及理由）。
4. 暖机盲区已消除（说明机制）。
5. §4 四项、§5 六项逐条给出"已修/不修+理由"。
6. 权威门禁绿跑，**并附当时 CPU 负载**（避免环境红被当代码红）。
7. 全量（不带分类排除）不得新增失败；既有 8 个 ScreenShare/ScreenAgent 跨进程失败
   须仍为同一集合（见 `docs/debt.md`）。

---

## 7. 交付物

- 修复报告：`docs/WO-20261026-DeepSync-MASTER-006-开发甲-修复报告.md`
- 报告须含：门禁原始输出证据文件路径、CPU 负载、P0 实机证据、§4/§5 逐条结论
- **提交前必跑全量测试并保证通过**；产物保持可编译可运行
