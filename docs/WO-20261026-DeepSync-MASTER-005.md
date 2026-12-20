# 工单：云端同步接线 + 新建任务上屏 + 启动编排（合并主工单）

- **工单号**: WO-20261026-DeepSync-MASTER-005
- **提出日期**: 2026-10-26
- **提出人**: 老板（实机使用报告 + 两项裁决）
- **审查方式**: 主控 AI 读码核验 + 3 个独立审查子代理（多模型会议）并行只读审查
- **合并前工单**: WO-20261026-DeepSync-CLOUDUI-001 / -002、STARTUP-003、REVIEW-004（本单完成后删除那四份，避免双信息源）
- **性质**: 缺陷 + 需求混合。本工单只列证据、裁决与方案，**代码由主控按 §5 顺序实施**。

---

## 0. 结论摘要

一次实机使用暴露出**三层问题**，多模型会议又挖出**3 个 P1 前置缺陷**（若不先修，一接线就踩）：

| 层 | 问题 | 严重度 |
|---|---|---|
| 功能不可达 | 网盘同步（S3/OneDrive/阿里/百度/GDrive）引擎全写完，**UI 上一个入口都没有** | P0 |
| 状态不可见 | 新建任务后前端看不到记录——Agent 返回了完整记录，UI 当场扔掉 | P1 |
| 编排缺失 | 启动只自动跑 1/3（局域网），远程/网盘任务无任何自动启动路径 | P1 |
| 前置缺陷 | `uCloudPathBrowserForm` 构造即崩；云端任务提前取消后永久废；token 刷新 UAF | P1 ×3 |

**老板两项裁决已记录（§1）**，其中"实时模式"这一条关键：它意味着自启机制**本应生效**，
所以 §3.3 的定位方向从"改自启判据"转为"查状态为什么没到 UI"。

---

## 1. 老板裁决记录（2026-10-26）

| # | 问题 | 裁决 | 对本工单的影响 |
|---|---|---|---|
| Q1 | 手动停过的任务，下次开机是否恢复自启？（`ShouldResumeLocalTask` 多要一个 `AutoResume`，与"启用+实时就应工作"语义不一致） | **1B：不恢复，维持现状** | `uTaskManager.pas:1044-1048` **不改**。§3.3 不再把"判据太严"当方向 |
| Q2 | 你新建任务时选的同步模式？ | **实时模式** | 自启机制**本应生效** ⇒ §3.3 定位方向改为「状态为什么没到 UI」，而非「为什么没自启」 |

> Q2 的推论很重要：实时模式 + 启用 ⇒ `AutoResume` 新建时为真 ⇒ `RestorePersistedLocalTasks`
> 应当启动它。**用户看不到工作状态，根因大概率在状态送达链路，不在启动判据。**
> 仍需 `data\agent-runtime.log` 里 `Restored %d local task(s)` 一行做最终定论（见 §6.1）。

---

## 2. 缺陷清单（按优先级；标注「已核」者主控亲自读过码）

### D1【P0 · 已核】网盘同步功能无 UI 入口
- **位置**: `src/forms/uMainForm.pas:1289-1312`（`CreateSyncTabs` 只建 2 个页签）；
  `src/forms/NewCloudTaskForm.pas:20`（`TNewCloudTaskForm` 全仓库只被自身单元与
  `Tests/TestUIForms.pas:580,617` 引用）
- **现象**: 主界面只有"局域网同步任务""远程同步任务"两个页签；没有任何按钮/菜单能打开
  云端任务表单。用户完全无法创建或查看云端任务。
- **根因**: 功能接线遗漏。引擎/数据/表单三层都已实现，主界面未接。
  ⚠️ **编译层面**：`uMainForm.pas:22-25` 的 uses 里**没有** `uNewCloudTaskForm`
  ⇒ 该单元**根本没被链接进主程序**。
- **影响面**: 5 种云存储全部不可达。老板说的"开发支持 GDrive"在此语境下应理解为
  "把 GDrive 接到界面上"，而非从零实现客户端（`uGoogleDriveClient.pas` 846 行已存在，
  `uTaskManager.pas:4592-4874` 的 GDrive 同步逻辑已完整：token 刷新、递归下载、建文件夹、上传）。
- **附带缺口**: `src/forms/uCloudPathBrowserForm.pas` 全文无 `cstGoogleDrive` 分支
  ⇒ 选 GDrive 时无法浏览 Drive 目录，只能手填 Folder ID。

### D2【P1 · 已核】新建局域网任务，前端看不到成功记录
- **位置**: `src/forms/uMainForm.pas:7127-7161`（`ShowLocalSyncDialog`）
- **证据链**:
  1. Agent 确实返回完整记录：`src/core/uAgentSupervisor.pas:1703`
     `ATask := BuildTaskFromPayload(ResponsePayload);` / `:1704 Result := Assigned(ATask);`
  2. UI 拿到后立刻释放、从未使用：`uMainForm.pas:7137 Task.Free;`
  3. 改走快照读取，而快照有 1 秒延迟：`:7146 ClearAgentSnapshots`（把 `FAgentLocalTasksTick` 清 0）
     → `:7148 RefreshLocalTaskList` → `:5754` → `:2249 EnsureAgentLocalTasksLoaded`（缓存刚清，返回 False）
     → `:1940 TryLoadLocalTasksFromDatabaseSnapshot` 同步读 `agent_snapshot.db`。
     而 Agent 侧快照是定时轮询：`src/agents/uAgentHost.pas:331` 起 `StartSnapshotWriter`，
     `LIGHT_INTERVAL_MS = 1000`（约 1 秒一轮）⇒ 新建完不足 1 秒去读，**新任务不在里面**。
  4. 更坏的叠加：`TryLoadLocalTasksFromDatabaseSnapshot` 的路径是
     `TPath.Combine(GetDataRootPath, 'agent_snapshot.db')`（`:1990`）。
     若 UI 与 Agent 解析出不同数据根（该缺陷已定位，见 `docs/debt.md`），
     UI 读的是 Agent 从不写入的库 ⇒ **永不出现且不报错**。
- **修法**: 用返回值立即上屏（§4.1）。

### D3【P1 · 已核】启动只自动跑 1/3，远程/网盘任务无自动启动路径
- **位置**: `src/core/uTaskManager.pas:2027-2037`（暖机线程顺序）
- **证据**: 暖机线程 = `EnsureSyncthingProcessReady`(2030) → `LoadApiKey`(2032)
  → `EnsureSyncthingConnected`(2033) → `RefreshRemoteTasksFromSyncthing`(2034)
  → `RestorePersistedLocalTasks`(2036)。
  - `RestorePersistedLocalTasks:1092-1122` 只调 `StartLocalTask`(1109)；
  - `StartRemoteTask:3602` / `StartCloudTask:3879` **全库唯一调用点是
    `src/agents/uAgentHost.pas:1380-1382` 的 `agent.task.start` IPC（＝用户手点）**，暖机从不调用；
  - `RefreshRemoteTasksFromSyncthing:1395` 只把 folder 同步成任务对象并推状态(1469-1497)，**不启动**。
- ⇒ **第 2、3 步当前完全没有自动启动路径。**

### D4【P1 · 已核】`uCloudPathBrowserForm` 构造即抛异常，Browse Remote 100% 不可用
- **位置**: `src/forms/uCloudPathBrowserForm.pas:54-60`
- **证据**: `:56` 用 `inherited;`（即 `TForm.Create`，要加载 .fmx 资源表）；
  但全仓 9 个带 .fmx 的表单里**没有** `uCloudPathBrowserForm.fmx`，本单元也无 `{$R *.fmx}`；
  同为无 .fmx 表单的 `uNewCloudTaskForm.pas:89` 就正确写了 `inherited CreateNew(AOwner);`
- **触发**: 网盘任务表单点 Browse Remote（`uNewCloudTaskForm.pas:732` 打开它）→ 构造即抛资源异常。
- **修法**: 改 `inherited CreateNew(AOwner);`

### D5【P1 · 已核】云端任务提前取消后永久无法再启动
- **位置**: `src/core/uTaskManager.pas:3959-3963` 与 `:5142-5147`
- **证据**: worker 开头 `if CancelEvent.WaitFor(0) = wrSignaled then ... Exit;` 直接跳出，
  **跳过了 5120 的收尾队列**；而收尾里的 `FRunningTaskIDs.Remove(TaskID)`、`Evt.Free`
  又嵌在 `if Assigned(LocalTask)` 内部——任务对象不在时同样不清理。
- **触发**: Start 后立刻 Stop（`StopCloudTask` 立即 SetEvent），worker 尚未被调度就看到 signaled
  ⇒ `FRunningTaskIDs` 仍含该 ID，之后每次启动都在"已在运行"处退出，**该任务永久无法启动**，
  且 `TEvent` 泄漏。
- **修法**: 收尾放进 `finally`，且不依赖 `Assigned(LocalTask)`。

### D6【P1 · 已核】token 刷新后持久化与 client 释放竞态（潜在 UAF）
- **位置**: `src/core/uTaskManager.pas:3986-3999`（及 4369-4382 / 4618-4631 / 4909-4922 四个同型分支）
- **证据**: 刷新成功后用 `TThread.Queue(nil, ...)` 让主线程读 `Cli/ODCli/GDCli/BDCli.Config.*Token`
  并 `SaveCloudTasks`；而 worker 随后**无条件** `FreeAndNil` 这些对象，两者无同步。
- **触发**: token 即将过期、且同步瞬间结束（本地/远程为空或全部 skip）⇒ 主线程稍后执行队列过程时
  访问已释放内存，可能 AV，或把损坏 token 写库。
- **修法**: Queue 前先把 token 字符串拷入局部变量再入队。

### D7【P1 · 已核】`TSyncProgressHelper` 队列目标线程错了（进度永不推进）
- **位置**: `src/core/uTaskManager.pas:339-340`
- **证据**: `QueueOwner := TThread.CurrentThread; TThread.Queue(QueueOwner, ...)`
  ⇒ 回调排到 **worker 自己的队列**，而它一直在拷文件、从不调 `CheckSynchronize`
  ⇒ **UI 托管路径下进度回调永远不执行**。
  对照：同文件 `TSyncCompleteHelper:386` 已正确改成 `TThread.Queue(nil, …)`（nil = 主线程）。
  ⇒ **进度 helper 没跟着改，是同型回归。**
- **影响面**: `FDispatchLogOnMainThread = True`（UI 自建 TaskManager）时进度/状态推进不到 UI；
  Agent 路径不受影响（`DispatchLogOnMainThread := False`，走 326-336 直连分支）。
- **修法**: 改 `TThread.Queue(nil, ...)`，与 `TSyncCompleteHelper` 一致。

### D8【P2 · 待核】启动初期 UI 显示"待机"
- **位置**: `src/forms/uMainForm.pas:2028-2068`（`TryLoadLocalTasksFromDatabaseSnapshot` 不解析
  `runtimePhase`）；`:2001-2004`（心跳过期）；`:2147`（回退 `deepsync.db` 一律标 `otsIdle`）；
  `:3263`/`:5675-5683`/`:5766`（启动初期正走这条）
- **现象**: 即使自启真的发生了，启动头几百毫秒列表仍可能显示"待机"。
- **状态**: 子代理 B 提出，主控未复核。

### D9~D15【P2/P3 · 待核】子代理 A/C 报告的其余缺陷
详见 §7 索引表。**均未主控复核，不得直接据此开工。**

---

## 3. 需求（老板原话 → 可执行规格）

### 3.1 启动后自动开始同步，不需要手动
- 实时模式 + 启用的任务，开机后自动进入工作状态。
- 结合裁决 1B：`ShouldResumeLocalTask` 判据**不改**（手动停过的任务仍不恢复）。

### 3.2 启动后应表现工作状态
- 任务行/状态面板需能表达"正在同步文件 / 正在检查变动"。
- **注意**：该能力 UI 其实**已有**——`uMainForm.pas:4705-4714` 有完整文案
  （`otrpPreparing`→"正在建立监听并准备首次扫描"；
  `otrpWatchingAndScanning`+有进度→"已建立监听，首次扫描 %.0f%%"；
  无进度→"已建立监听，后台仍在首次扫描"）。
  主控初判"UI 缺文案"**是错的，已自我纠正**。
  ⇒ 看不到工作状态，根因在上游（D2/D7/D8），**不要重复造文案**。

### 3.3 后台分三步依次启动（上一步完成才下一步）
1. 先启动局域网同步任务
2. 完成后再启动 Syncthing 远程同步任务
3. 完成后再启动各类网盘同步任务

**完成判据（子代理 B 给出，主控采纳）：**
- **第 1 步（局域网）**：**不要**用 `IsTaskRunning` 轮询——实时任务它**恒真**
  （`uTaskManager.pas:3401-3406`，引擎常驻）。用
  `FRealtimeEngines.ContainsKey(TaskID)`(`:3045`/`:3121`) 且
  `RuntimePhase = otrpWatchingAndScanning`(`:3051`)，或 `FLastSync > 0`(`:3053`)。
  ⚠️ **只等"监听建立 + 首扫开始"，不要等首扫完成**——实测某任务预载
  185776 条 file_states，等完成会把启动拖到几分钟。
- **第 2 步（Syncthing 远程）**：`GetFolderStatus(FolderID).State`
  （`uSyncthingAPI.pas:1833-1851`，`/rest/db/status`）→ 映射已实现在
  `RefreshRemoteTasksFromSyncthing:1474-1497`：
  `'idle'`=otsComplete+100%+LastSync(`:1484-1488`)、`'scanning'/'syncing'`=otsRunning+真实百分比、
  `'error'`=otsError。
  ⚠️ `StartRemoteTask` 自身只置 `otsRunning`(`:3718`) **永不自走完成**；
  `DeviceIDs` 为空直接 `otsError`(`:3619-3626`)，编排应按"终止"而非"等待"处理。
- **第 3 步（网盘）**：`StartCloudTask:3879` 一次性跑完一轮，结束后在
  `TThread.Queue(nil,…)` `:5120-5152` 置 `otsComplete`/100%/LastSync(`:5135-5137`)
  并 `FRunningTaskIDs.Remove`(`:5142`)。⇒ 完成 = `IsTaskRunning` 变 False 或
  `Status ∈ {otsComplete, otsError}`。

**硬约束：**
- 每步都要有**超时上界**，任一步卡住不得阻塞后面所有任务（用户要"自动"，不是"互相等到死"）；
- 每步进度要在 UI 可见；
- 关闭/删除任务时可整体取消（复用既有 `FCancelTokens`/`CancelEvent`）。

### 3.4 Syncthing 远程任务向导
用户面对"远程同步任务"空页签无从下手。向导建议覆盖：
1. 说明这是什么（通过 Syncthing 与其它机器同步文件夹）；
2. 检测本机 Syncthing 是否在跑、是否已配置（复用 `EnsureSyncthingProcessReady` /
   `IsOurSyncthingInstance` 判定，失败要给明确原因）；
3. 选择要同步的本地文件夹；
4. 发现/添加其它设备（设备 ID 输入 + 向导化，复用 `uDeviceManagerForm` 的设备发现）；
5. 确认后创建远程任务并启动；
6. 首轮同步进度展示。
建议 4-6 步 `TForm` 向导，复用 `TNewRemoteTaskForm` 字段。

---

## 4. 施工方案

### 4.1 D2 修法：用 IPC 返回值立即上屏
`ShowLocalSyncDialog` 成功回调里不再丢弃 `Task`：
- 把 `Task` 所有权从后台线程转交到主线程回调（当前 `Task.Free` 在后台线程 `finally`；
  需改到 `AsyncRef.Queue` 的主线程回调里 `Free`，与 `ReplaceAgentTaskSnapshot` 的
  所有权约定一致——它接管并释放传入 list）；
- `CloneTaskForUI` 克隆后替换/插入 `FAgentLocalTasks` 中同 ID 项，再 `RefreshLocalTaskList`；
- `ClearAgentSnapshots` + `RequestBackgroundSnapshotRefresh` 保留用于补状态，
  但不再承担"让任务出现"的职责。

### 4.2 D1 修法：照 `FTabRemoteSync` 平行复制（6 组约 18 处，数据层/IPC 层不动）
| 组 | 现有模板（行号） | 要补 |
|---|---|---|
| 页签 | `uMainForm.pas:1289-1312` 建、`:88-89` 字段、`:787-788` 销毁、`:2569-2570` 本地化 | `FTabCloudSync` 同套四件 |
| 面板 | `CreateRemoteTaskPanel` `:3451-3515`、`EnsureRemoteSyncPageCreated` `:1574-1584` | 云端面板 + Ensure |
| 列表 | `AddRemoteTaskListItem` `:5260-5423`、`UpdateRemoteTaskListItem` `:5425+`、`TryRefreshRemoteTaskListInPlace` `:5227-5258`、`ClearRemoteTaskList` `:4636-4640`、`AddRemoteTaskListPlaceholder` `:4667-4693`、`RefreshRemoteTaskListFromSnapshot` `:5714-5752`、`RefreshRemoteTaskList` `:5830-5869`、`UpdateRemoteTaskSummary(FromSnapshot)` `:5523-5547`/`:5596-5619` | 同套 9 个 Cloud 版本 |
| 动作 | 新建 `ShowLocalSyncDialog` `:7097-7165`；编辑 `ShowEditLocalTaskDialog` `:7167-7220`；启停 `HandleRemoteTaskToggleClick` `:8432-8511`；删除 `HandleRemoteTaskDeleteClick` `:8513-8574`；刷新 `HandleRemoteTaskRefreshClick` `:8194-8200` | 同套 5 个处理器 |
| 外壳 | `CreateLocalSyncButton` `:3358-3372`、`ConfigureTopBar` `:2691-2696`、`RelayoutAdaptiveControls` `:1058-1064`、`ApplyTheme` `:2784-2788`、`ApplyLocalizedText` `:2583-2589`、`FormCreate` `:869-870`、`FormDestroy` `:827-830` | 同步补齐 |
| uses | `uMainForm.pas:22-25` **当前没有** `uNewCloudTaskForm` | **必须补** |

**`TNewCloudTaskForm` 可直接复用**：`:70` `TaskData` 只读属性；`:417-483` `OnCreateClick`
只填 `FTaskData`、`:419` 注释明写"不落库，交由调用方处理"、无任何 IPC/DB 调用；
`:482` `ModalResult := mrOk`；`:100-173` `LoadTaskData` 是编辑回填入口；
OAuth 全内闭环（`:750-840` 开浏览器、`:842-988` 自行换 token）。
⚠️ 因只读，**不能** `Dlg.TaskData := Data` 预填，必须走 `LoadTaskData`。

**Agent/Supervisor 侧 IPC 已齐全，无需补**：`uAgentHost.pas` LIST_CLOUD `:1254-1263`、
ADD_CLOUD `:1335-1349`、UPDATE_CLOUD `:1351-1368`、START（ottCloud `:1382`）、
STOP（`:1410`）、DELETE（`:1450-1452`）；`uAgentSupervisor.pas` `TryGetCloudTasks(IfRunning)`
`:1251-1261`、`TryAddCloudTask` `:1781-1802`、`TryUpdateCloudTask` `:1804-1825`，
`TryStart/Stop/DeleteTask` 已按 `ATaskType` 通用分发。

**5 个二路分发点必须同步改**（漏改会让云页签掉进 else 走本地刷新/不刷新）：
`uMainForm.pas:6360-6367`、`:6397-6398`+`:6569-6576`、`:8168-8176`、`:1145-1157`、`:1142-1149`。

**已确认无需改动**：`StartAllTasks` `:8916-8935`、`PauseAllTasks` `:8985-9027`、
`UpdateStatusBar` `:8867-8879`（`GetAgentTotalTaskCount` `:2398-2407` 已含 cloud）、托盘 `:9099-9107`。

**已知注意点**：`EnsureAgentCloudTasksLoaded`(`:2285-2297`) **无 DB 快照兜底**
（本地 `:2264` 有，远程也没有）⇒ 冷启动首帧必空，UI 必须容忍"先占位后加载"。

### 4.3 D3 修法：`TTaskManager.StartAllTasksInOrder`
- 复用暖机线程现成形态（`uTaskManager.pas:2018-2047` 匿名线程 + `FreeOnTerminate := False`
  + `FIsDestroying` 检查 + `:1993-2001` 幂等合并），**不新造调度器**；
- 顺序调 `RestorePersistedLocalTasks`(`:1092`) → `StartRemoteTask`(`:3602`) → `StartCloudTask`(`:3879`)；
- 步间等待可取消 + 带超时；
- 触发点从暖机尾部**上移到 UI**：`uMainForm.pas:3235` `TryWarmupSyncthing` 之后显式发新 IPC。
  **不要**放 Agent `EnsureTaskManager`——`uAgentHost.pas:561-563` 明确要求
  mixed-runtime 阶段保持被动。

**风险（必须写进实现）：**
1. 暖机线程与 Destroy 的竞态有 216 崩溃史（`:1989-1992`、`:1147-1148`），新编排线程必须沿用同一收尾；
2. `docs/debt.md:56-62`：`FRealtimeEngines`/`FCancelTokens`/`FRunningTaskIDs` 被 IPC 线程与
   队列回调并发写（`TDictionary` 非线程安全）⇒ **编排线程只通过既有公有方法间接操作，不直接碰集合**；
3. 串行会让启动总时长为三者之和 ⇒ 必须超时/取消。

---

## 5. 施工顺序与验收

### 5.1 顺序（先修地基，再接线，再编排）
1. **D4 + D5 + D6 + D7**（四个 P1 前置，都是小而准的修正）
2. **D2**（新建立即上屏——D1 的验收第 2 条直接依赖它）
3. **D1**（网盘接线，含 5 个二路分发点、i18n、汇总函数）
4. **D3**（三步编排 + 工作状态）+ **D8**（启动初期待机）
5. **§3.4 Syncthing 向导**

### 5.2 验收标准
**D2**：新建局域网任务保存成功后**立刻**在列表可见（不等 1 秒、不依赖快照轮询）；
新建后 3 秒内状态推进到真实进度。
**D1**：出现"网盘同步任务"页签可切换可本地化；有新建入口且保存后立即可见；
支持暂停/继续/编辑/删除（删除走 `ExecuteTransientBackgroundAction` 单飞）；
GDrive 若不做路径浏览，必须在表单上明确禁用并提示，不能留点了没反应的按钮。
**D3**：开机后三类任务按 ①→②→③ 顺序自动启动；每步有超时；UI 能看到当前在第几步。
**D4/D5/D6/D7**：各配一条回归用例。
**回归**：`Tests/TestUIForms.pas` 既有用例全通过；新增"云端任务列表渲染"
与 `TCloudPathBrowserForm` 可构造两条用例；全量测试不得新增失败。

---

## 6. 需要老板配合的一件事

### 6.1 一条日志定论 D3 的根因方向
请打开 `D:\_Progs\02Business\DeepSync\data\agent-runtime.log`，搜索：
```
Restored %d local task(s) from previous session
```
- 有且 > 0 ⇒ 自启机制正常，问题在状态送达（D2/D7/D8），按 §5.1 顺序修即可；
- 没有或为 0 ⇒ 暖机/恢复链路断，请把该文件最后 50 行给主控。

> 主控已实测 `data\agent_snapshot.db`（200 KB）：`status` = running 7 / idle 3 / complete 1，
> `runtimePhase` 全为 none，`syncMode=1` 8 条、`enabled=true` 11 条。
> ⇒ **不支持"该恢复而未恢复"的说法**（7 条确实在 running），但 phase 全 none 需带时间戳采样定论。
> 在定论前，§3.3 的编排改造按"机制已在、补第 2/3 步"推进，不重构第 1 步。

---

## 7. 待核缺陷索引（子代理报告，**主控未复核，不得直接据此开工**）

| # | 严重度 | 位置 | 问题 |
|---|---|---|---|
| A-1 | P1 | `uMainForm.pas:6360-6367`/`:6397-6398`+`:6569-6576`/`:8168-8176`/`:1145-1157`/`:1142-1149` | 5 个二路分发点漏改 |
| A-2 | P2 | `uMainForm.pas:5501-5521`/`:5575-5594` | `UpdateTaskSummary` 只读本地任务，需 Cloud 汇总 |
| A-3 | P2 | `BuildStatusPanelTasks` `:6868-6871`/`:6914-6917` | 状态面板 `if ottRemote then sptRemote else sptLocal` ⇒ 云任务被标"本地" |
| A-4 | P2 | `langs/en-US.ini:893`、`langs/zh-CN.ini:1305` | 无 `TabCloudSyncTasks` 等 key |
| A-5 | P2 | `uCloudStorageInterface.pas:17-24` vs `uNewCloudTaskForm.pas:259-263`/`:122-130` | 枚举有 `cstWebDAV` 但表单没有 ⇒ **WebDAV 任务编辑后被静默改成 S3**（既有数据缺陷） |
| A-6 | P3 | `uNewCloudTaskForm.pas:237` | `RectPanel.Height := 620` 固定，低分屏超窗 |
| C-4 | P2 | `uCloudPathBrowserForm.pas:163-176` | "Up" 永远跳回 root（173 行无条件置 'root' 且 174 行清空栈）⇒ 167-172 成死代码 |
| C-5 | P2 | `uNewCloudTaskForm.pas:496-562`+`:442-445` | 切存储类型不清 OAuth 状态却无条件写进 TaskData ⇒ OneDrive token 污染 Google 任务且被判未过期不刷新，永久 401 |
| C-6 | P2 | `uNewCloudTaskForm.pas:768,805,835` vs `:842-988` | `FAuthState` 从不校验、`FCodeVerifier` 不校验 provider ⇒ 可用 A 家 verifier 换 B 家 token |
| C-7 | P2 | `uNewCloudTaskForm.pas:594,626,662,879,909,940,969` | 8 处 client 从不释放（声明为类变量无引用计数，finally 全是注释） |
| C-8 | P2 | `uNewCloudTaskForm.pas:417-483` | `OnCreateClick` 零校验且无条件 `ModalResult := mrOk` |
| C-9 | P2 | `uNewCloudTaskForm.pas:718,744-747` | Browse Remote 对非阿里类型统一提示"…for **S3** is not implemented" |
| C-10 | P2 | `uTaskManager.pas:4215-4345` | S3 分支唯一取消点在 OnProgress；扫描 0 项则回调不触发 ⇒ 取消信号永远收不到 |
| C-11 | P3 | `uNewCloudTaskForm.pas:508,514,541,542` | 用 `T()` 而非 `Tr()` ⇒ 缺 key 时显示原始键名 |
| C-12 | P3 | `uNewCloudTaskForm.pas` | 刷新全程主线程同步 ⇒ `ListChildren` 期间 UI 卡死 |

> 子代理 C 同时确认**无问题**：四个分支 client 均有内层 try/finally 兜底；
> `TS3SyncProvider.Destroy` 只释放 `FLock` 不释放 `FClient`，故 4343-4344 两次 Free 非双重释放；
> `TS3Client.TestConnection` 自带 try/except。

---

## 8. 不在本工单内的既有债务
见 `docs/debt.md`：ScreenShare 桥接 4 条稳定失败（独立批次亦失败）、
四条任务集合并发写无同步、`TSyncTask.Destroy` 15s 兜底泄漏窗口、
启动期其余同步等待未测量、`IsOurSyncthingInstance` 归属代理判据。

## 9. 上一轮已修（勿重复开单）
启动 UI 线程 5 秒空等、大扫描 UI 日志洪水、启动扫描槽位被空等占用、
删除/停止同步卡（单文件拷贝无取消点）、Syncthing 重复启动、
Agent `Runtime error 216`（COM XML DOM 未 CoInitialize）、
启动路径二次释放（`ReplaceAgentTaskSnapshot`）、两个存量 UTF-8 BOM 缺失。
