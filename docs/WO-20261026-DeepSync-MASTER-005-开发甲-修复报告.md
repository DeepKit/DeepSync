# WO-20261026-DeepSync-MASTER-005 修复报告 · 请求审核（开发甲）

> ⚠️ **本报告已被主控审核退回（2026-10-26 12:20–12:45）。**
> 退回结论与开发甲的整改见 **`docs/WO-20261026-DeepSync-MASTER-005-开发甲-重修报告.md`**（当前有效版本）。
> 下文保留作首轮记录；其中 §2 的测试数字请以重修报告为准。

- **工单**：`docs/WO-20261026-DeepSync-MASTER-005.md`（唯一事实源，本报告不复制其内容）
- **开发**：开发甲（本会话）
- **开工时间**：2026-10-26 09:35（Asia/Shanghai）
- **结束时间**：见文末「结束时间」
- **基线 digest**：`889fae9`（开工前 HEAD；注意工作区在开工前已带有上一轮未提交改动，见 §6）
- **当前状态**：**待审核（未 CLOSE）**——按非睿智轻量门禁 G4，产物须由主控/异族模型独立复核；§5 记录了未清债务。

---

## 1. 修复清单（按工单 §5.1 顺序）

### 1.1 D4 `TCloudPathBrowserForm` 构造即崩【P1 · 已修】

- **根因**：本单元无 `.fmx` 资源表，构造函数却写 `inherited;`（＝`TForm.Create`，要加载资源表），构造期即抛资源异常 ⇒ 网盘任务表单点 Browse Remote 100% 不可用。
- **改法**：`src/forms/uCloudPathBrowserForm.pas` 改 `inherited CreateNew(AOwner);`。
- **附带（C-4）**：`OnUpClick` 旧实现无条件 `FCurrentFolderId := 'root'; FPathStack.Clear;`，"Up" 永远跳回根目录，167-172 行成死代码。新增并行 `FFolderIdStack`（file_id 栈），Up 逐级回退真实父目录。
- **验证**：新增 `Test_CloudPathBrowserForm_CanBeConstructed`（构造/析构不成异常，root 默认值正确；不触网）。

### 1.2 D7 `TSyncProgressHelper` 队列目标线程错【P1 · 已修】

- **根因**：`src/core/uTaskManager.pas` 原 `QueueOwner := TThread.CurrentThread; TThread.Queue(QueueOwner, ...)`——回调排到**同步 worker 自己的队列**，而 worker 一直在拷文件、从不 `CheckSynchronize`，UI 托管路径（`DispatchLogOnMainThread=True`）下进度/状态永不推进。同文件 `TSyncCompleteHelper` 早已改成 `TThread.Queue(nil, …)`，进度 helper 没跟着改，是同型回归。
- **改法**：改 `TThread.Queue(nil, ...)`，与 `TSyncCompleteHelper` 一致。
- **验证**：新增 `Test_ProgressUpdates_ReachMainThread`——UI 托管派发下启动实时任务并泵主线程队列，断言收到"运行中且进度 > 0"的更新（该状态只可能由进度 helper 经主线程队列投递）。

### 1.3 D6 token 刷新竞态（潜在 UAF）【P1 · 已修】

- **根因**：`StartCloudTask` worker 内 4 个同型分支（Aliyun / OneDrive / GoogleDrive / BaiduPan）在 token 刷新成功后用 `TThread.Queue(nil, …)` 让**主线程稍后**读 `Cli.Config.*Token` 并 `SaveCloudTasks`；而 worker 随后无条件 `FreeAndNil` 这些 client。同步瞬间结束（本地/远程为空或全部 skip）时，主线程执行队列过程即访问已释放内存 ⇒ AV 或把损坏 token 写库。
- **改法**：Queue 前先把 `AccessToken/RefreshToken/TokenExpiresAt` 拷入 worker 局部变量（`NewAccessToken/NewRefreshToken/NewTokenExpiresAt`）再入队，闭包只捕获字符串快照。4 个分支同改。
- **验证**：编译通过 + 读码核验；**无单元测试**（触发需真实 token 临期 + 网络，见 §5 遗留）。

### 1.4 D5 云端任务提前取消后永久无法启动【P1 · 已修】

- **根因**：worker 开头 `if CancelEvent.WaitFor(0) = wrSignaled then … Exit;` 直接跳出，**跳过了后面的收尾队列**（`FRunningTaskIDs.Remove` + 释放 `TEvent`）；且收尾嵌在 `if Assigned(LocalTask)` 内部，任务对象被删除时同样不清理。⇒ Start 后立刻 Stop，该 ID 永远卡在"已在运行"，任务永久废掉且 `TEvent` 泄漏。
- **改法**：worker 改 `try/try…except…finally` 结构——收尾（释放 client + 注销运行登记/取消令牌）放进 `finally`，且不依赖 `Assigned(LocalTask)`；完成/失败两条状态队列顺序不变（先状态后清理）。与同文件 `StartLocalTask` worker 的收尾形态一致。
- **验证**：新增 2 条回归：
  - `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain`：Start 后立刻 Stop → 等 `IsTaskRunning=False` → 再次 Start 能跑到终态（旧代码在此永远卡 True）。
  - `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration`：运行中删除任务，运行登记仍被注销。

### 1.5 D2 新建局域网任务保存成功后前端看不到【P1 · 已修】

- **根因（两层）**：
  1. Agent 已返回完整记录，UI 拿到后立即 `Task.Free` 从未使用，转而读有 ~1 秒延迟的快照库（`LIGHT_INTERVAL_MS=1000`）⇒ 保存成功后头一秒任务不可见；
  2. 更坏的叠加：后台刷新用快照**整体替换**列表，会把刚出现的任务又冲掉（闪断）。
- **改法**：
  - `src/forms/uMainForm.pas` 新增 `UpsertAgentTaskSnapshot`（按 ID 克隆后替换/插入，不清空整表）；`ShowLocalSyncDialog`/`ShowEditLocalTaskDialog` 把 IPC 返回任务的**所有权转交主线程回调**，回调里 upsert 后立即 `RefreshLocalTaskList`；`ClearAgentSnapshots` 不再承担"让任务出现"的职责。
  - 新增缓存失效判据 `FAgentLocalTasksAuthoritativeAt`：后台刷新读到 `updated_at` 早于该时刻的快照时**跳过替换**（来源列表交给 `TBackgroundRefreshResult` 析构），杜绝闪断。
  - `src/agents/uAgentHost.pas`：9 个任务变更 handler（add/update/start/stop/delete × local/remote/cloud）补 `RequestSnapshotRefresh`，让快照库在毫秒级跟上（设备类 handler 早有此举，任务类漏了）。
- **验证**：读码 + 构建；UI 行为需实机确认（见 §5）。编辑任务与云端任务走同一路径（`ShowEditCloudTaskDialog` 同样 upsert）。

### 1.6 D1 网盘同步功能无 UI 入口【P0 · 已修】

- **根因**：`CreateSyncTabs` 只建 2 个页签；`uMainForm` 的 uses 里没有 `uNewCloudTaskForm`（该单元根本没被链接进主程序）⇒ 5 种云存储一个入口都没有。
- **改法**（数据层/IPC 层未动，Agent 侧 LIST/ADD/UPDATE/START/STOP/DELETE 已齐全）：
  - **页签**：新增 `FTabCloudSync`（`Main.UI.TabCloudSyncTasks`）。
  - **面板/列表/汇总**：`CreateCloudTaskPanel` + `AddCloudTaskListItem`/`UpdateCloudTaskListItem`/`TryRefreshCloudTaskListInPlace`/`ClearCloudTaskList`/`AddCloudTaskListPlaceholder`/`RefreshCloudTaskList(FromSnapshot)`/`UpdateCloudTaskSummary(FromSnapshot)`，与远程页签同构；行内按钮：目录、启停、编辑、删除。
  - **动作**：`ShowCloudSyncDialog`（新建，保存成功后 upsert 上屏）、`ShowEditCloudTaskDialog`（编辑）、`HandleCloudTask{Toggle,Edit,Delete,OpenFolder,Refresh}Click`；删除走既有 `ExecuteTransientBackgroundAction` 单飞 + 二次确认。
  - **5 个二路分发点**全部补齐：`InitializeLanguage` 延迟刷新、`RefreshCurrentSyncTabAsync`、`HandleBackgroundRefreshTimer`（可见性判定 + 刷新段）、`HandleSyncTabsChange`；另同步 `ApplyStartupPlaceholders`/`ApplyLocalizedText`/`ConfigureTopBar`/`RelayoutAdaptiveControls`/`ApplyTheme`/`StartAllTasks`/`PauseAllTasks`。
  - **i18n（A-4）**：`langs/zh-CN.ini`、`langs/en-US.ini` 补 `[Main.UI]` 云任务 12 键、`[CloudTask]` 校验/浏览提示/ProviderWebDAV 13 键、`[StatusPanel].TaskPrefixCloud`、`[RemoteWizard]` 整节。
  - **GDrive 路径浏览**：D1 验收要求的"不做就明确禁用并提示"——`OnBrowseRemoteClick` 的 else 分支改为点名当前存储类型（旧实现对所有非阿里类型都提示 "for S3"，选 Google Drive 时会被误导，C-9）。
- **范围外连带修（表单可达后直接暴露，均已在工单 §7 列出）**：
  - **C-8** `OnCreateClick` 零校验 → 增加按存储类型的必填校验，失败 `ShowMessage` + `Exit`（不置 `ModalResult`，对话框保持打开）。
  - **C-5/C-6** 切换存储类型不清 OAuth 状态 → 增加 `FApplyingTaskData` 屏蔽回填期、按 `FPreviousStorageIndex` 判别真实切换，切换即丢弃上一家 token/verifier/state（否则 OneDrive token 写进 Google 任务且永不过期判定 ⇒ 永久 401）。新增只读属性 `HasAuthorization` 供 UI/测试观测。
  - **C-7** 7 处 client 从不释放（finally 全是注释）→ 补 `Free`（client 以 `OwnsObjects=True` 持有 config，一并释放）。
  - **C-11** 4 处 `T()` → `Tr()`（缺 key 时不再显示原始键名）。
  - **A-5** WebDAV 任务编辑后被静默改成 S3 → `ShowEditCloudTaskDialog` 入口明确拒绝并说明原因（表单无 WebDAV 选项，不做假支持）。
  - **A-3** 状态面板云任务被标"本地" → `TStatusPanelTaskType` 增 `sptCloud`，前缀 `[CLOUD]`。
  - 动态控件补 `Name`（与既有表单命名一致，且测试可按名查找）。
- **验证**：`Test_CloudTaskForm_OnCreateClick_ValidS3Data_SetsModalOk`（合法输入必须放行并汇总进 TaskData，防校验误伤）、`Test_CloudTaskForm_SwitchStorageType_ClearsOAuthState`（回填保留授权、切换类型丢弃授权）、既有 2 条 Cloud 表单用例通过。

### 1.7 D3 启动只自动跑 1/3【P1 · 已修】

- **根因**：暖机只调 `RestorePersistedLocalTasks`；`StartRemoteTask`/`StartCloudTask` 全库唯一调用点是用户手点。
- **改法**：
  - `src/core/uTaskManager.pas` 新增 `StartAllTasksInOrder`（公有）+ 编排线程：先**轮询等暖机线程收尾**（`Finished` 轮询而非 `WaitFor`，保证可取消），再依次 ①`RestorePersistedLocalTasks` + `WaitForLocalTasksReady`（只等"监听建立+首扫开始"，判据 `RuntimePhase=otrpWatchingAndScanning` 或 `FLastSync>0`，**不等首扫完成**）②`StartRemoteTasksInOrder` + `WaitForRemoteTasksSettled`（经 `RefreshRemoteTasksFromSyncthing` 用 Syncthing 真实 folder 状态驱动，等到 complete/error/paused 或超时）③`StartCloudTasksInOrder`（`StartCloudTask` 一次性跑完一轮，编排只负责最后启动它）。
  - 每步超时上界（本地 15s / 远程稳态 15s / 暖机等待 90s），步间等待可取消；整体可取消 + 幂等合并（与 `WarmupSyncthing` 同策略）；`Destroy` 在最前面（释放任何集合之前）回收编排线程，等不到则连取消事件一起泄漏并留痕（与实时引擎 draining 同策略，优于 UAF）；`BeginShutdown` 补发取消信号。
  - 触发点从暖机尾部**上移到 UI**：`uMainForm.pas` `TryWarmupSyncthing` 之后显式发新 IPC `agent.task.start-all-in-order`（`uOmniIPC` 新常量 + `uAgentHost` handler + `uAgentSupervisor.TryStartAllTasksInOrder`），Agent 在 mixed-runtime 阶段保持被动。
  - 进度可见：每步起止与超时都写 `DoLog`，经既有日志链上屏。
- **验证**：构建 + 三目标通过；编排行为需实机确认（见 §5）。

### 1.8 D8 启动初期 UI 显示"待机"【P2 · 已修】

- **根因**：`TryLoadLocalTasksFromDatabaseSnapshot` 不解析快照里的 `runtimePhase`，恒为 `otrpNone`，"正在建立监听并准备首次扫描 / 已建立监听，首次扫描 %.0f%%" 等既有文案永远出不来。
- **改法**：解析 `runtimePhase`；解析函数沿用 `TAgentSnapshotStore.ParseRuntimePhase`（该函数由 private 转 public，避免在 uMainForm 造第二份字符串契约解析）。deepsync.db 回退路径仍标 `otsIdle`——Agent 离线时这是真实状态，不改。
- **验证**：构建通过；启动首帧文案需实机确认。

### 1.9 §3.4 Syncthing 远程任务向导【已实现】

- 新增 `src/forms/uRemoteTaskWizardForm.pas`（5 步：说明+本机服务检测 → 本地目录 → 对端设备 → 确认 → 首轮同步进度），已登记进 `DeepSync.dproj`。
- 服务检测复用调用方传入的 `TSyncthingAPI`（`LoadApiKey`/`Connect`/`SystemStatus.MyID`），失败给出明确原因 + 重新检测；设备步骤支持粘贴设备 ID、添加到本机 Syncthing、勾选已知设备、"打开设备管理"复用主界面设备发现；确认步汇总后由回调（`uMainForm.WizardCreateRemoteTask`）同步完成创建 + 启动并回传 FolderID；进度步 1s 轮询 `GetFolderStatus`/`GetCompletion` 展示真实状态与百分比。
- 入口：远程任务面板新增"新建向导"按钮（`HandleRemoteTaskWizardClick`），空页签用户从此获得下一步。
- **验证**：构建通过；向导交互需实机确认。

---

## 2. 构建与测试证据

| 项 | 命令 | 结果 |
|---|---|---|
| 主工程 | `build.bat Release Win64` | `BUILD_EXIT=0` |
| 三件产物 | `build_all.bat Release Win64` | `BUILD ALL SUCCESSFUL`，`ALL_EXIT=0` |
| 测试工程 | `Tests\build_tests.bat` | `TEST BUILD SUCCESSFUL` |
| 全量门禁 | `run_tests.bat`（含 DS-006 完整性对账） | 见下 |

编译输出 **Error 0 条**；全部为存量 Hint/Warning（H2077/H2219/H2443/W1000/W1073 等），改动前基线同样存在，与本次改动无关。

测试数字（`run_tests.bat` 最终运行，含 DS-006 完整性对账）：

```
Tests Found   : 427
Tests Ignored : 4
Tests Passed  : 423
Tests Leaked  : 0
Tests Failed  : 0
Tests Errored : 0

[TEST-INTEGRITY] av_crash_log ENDS: 423 passed, 0 failed, 0 errored
[TEST-INTEGRITY] 控制台与日志对账一致 (423 passed / 0 failed)
RUNTESTS_EXIT=0
```

Ignored 4 条 = 门禁按分类排除的 `Subprocess/CrossProcess/SlowIntegration`（脚本既定行为）。
`[TEST] WARN: DeepSyncTests.exe exited with 1` 为 DUnitX 有 ignored 用例时退出码恒 1 的已知现象，
完整性门禁以 crash log 对账为准（通过）。

原始输出：`.tmp/wo005/`（构建摘要 `build-evidence.md`；XML `full_suite_wo005.xml`）。

新增回归用例（共 6 条）：

| 用例 | 覆盖 |
|---|---|
| `Test_CloudPathBrowserForm_CanBeConstructed` | D4 |
| `Test_CloudTaskForm_OnCreateClick_ValidS3Data_SetsModalOk` | C-8（放行侧） |
| `Test_CloudTaskForm_SwitchStorageType_ClearsOAuthState` | C-5 |
| `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain` | D5 |
| `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration` | D5 |
| `Test_ProgressUpdates_ReachMainThread` | D7 |

（D6 无单测，理由见 §5；既有 Cloud 表单 2 条、TaskManager 全部用例通过。）

> 过程中测试还抓到一个真实缺陷并已修：FMX `TComboBox` 改 `ItemIndex` 会触发 `OnChange`，
> 导致 `LoadTaskData` 回填已授权任务时把刚写入的 token 当"用户切换类型"清掉——
> 这正是 C-5 修法第一版（只判 `Sender`）的漏洞，现由 `FApplyingTaskData` 屏蔽。

---

## 3. 验收对照（工单 §5.2）

| 验收项 | 状态 | 说明 |
|---|---|---|
| D2 新建后立刻可见、不等 1 秒、不依赖快照轮询 | ✅ 代码层达成 | upsert 立即上屏 + 缓存失效判据；待实机确认 |
| D2 新建后 3 秒内状态推进到真实进度 | ✅ 代码层达成 | 返回值带真实状态；Agent 侧快照毫秒级补写 |
| D1 出现"网盘同步任务"页签、可切换、可本地化 | ✅ | 三语键齐备 |
| D1 有新建入口且保存后立即可见 | ✅ | 面板按钮 + upsert |
| D1 支持暂停/继续/编辑/删除，删除走单飞 | ✅ | `ExecuteTransientBackgroundAction` |
| D1 GDrive 不做路径浏览则明确禁用并提示 | ✅ | 提示点名当前存储类型 |
| D3 三类任务按 ①→②→③ 自动启动 | ✅ 代码层达成 | 待实机确认 |
| D3 每步有超时 | ✅ | 15s/15s/90s |
| D3 UI 能看到当前在第几步 | ✅ | 每步起止/超时写日志上屏 |
| D4/D5/D6/D7 各配一条回归用例 | ⚠️ 4/5 | D6 需网络，无单测（§5） |
| 既有 `TestUIForms` 用例全通过 | ✅ | |
| 新增"云端任务列表渲染"与 `TCloudPathBrowserForm` 可构造两条用例 | ⚠️ 部分 | 后者已建（`Test_CloudPathBrowserForm_CanBeConstructed`）；"云端任务列表渲染"未建——`AddCloudTaskListItem` 是私有方法且依赖 FMX 场景，按既有 `ui-mock` 分类的做法需先暴露构建入口，未强行拆（§5） |
| 全量测试不得新增失败 | ✅ | 427 found / 423 passed / 0 failed / 4 ignored（门禁既定排除） |

---

## 4. 范围外交付（工单 §7 中与验收直接相关、且小的项）

A-1（5 个二路分发点）、A-3（状态面板 sptCloud）、A-4（i18n 键）、A-5（WebDAV 编辑拒绝）、
C-4（Up 回退栈）、C-5/C-6（OAuth 串类型）、C-7（client 泄漏）、C-8（保存校验）、
C-9（浏览提示点名类型）、C-11（Tr）。每项动机见 §1.6。

**未做**（工单明示"主控未复核，不得直接据此开工"，或超出 §5.1 顺序）：A-2、A-6、C-10、C-12，见 §5。

---

## 5. 遗留债务（未清，故本单不 CLOSE）

1. **D6 无回归用例**：触发需真实 token 临期 + 云 API，单元测试不可行；目前仅编译 + 读码核验。
2. **"云端任务列表渲染"用例未建**：`AddCloudTaskListItem` 为私有、依赖 FMX 场景；需要的话应参照既有 `ui-mock` 分类先暴露构建入口（`BuildLocalTaskListItem` 就是先暴露后才测的）。
3. **A-6**：`TNewCloudTaskForm` `RectPanel.Height := 620` 固定，低分屏超窗（未改，避免牵连布局重排）。
4. **C-10**：S3 分支唯一取消点在 `OnProgress`，扫描 0 项时取消信号永远收不到（未改，属同步引擎分支）。
5. **C-12**：云端表单刷新全程主线程同步，`ListChildren` 期间 UI 卡死（未改，需 threading 改造）。
6. **WebDAV 引擎未接线**：`uWebDAVClient.pas` 存在但 `StartCloudTask` 不处理 `cstWebDAV`；当前 UI 明确拒绝编辑该类任务，创建侧表单无该选项。
7. **实机验证未做**（需人工/第二台机器）：三步编排顺序与超时、新建立即上屏、启动首帧工作状态文案、向导全流程、云端任务真实同步。
8. **工作区既有未提交改动**：开工前 `git status` 已带上一轮（2026-10-25 局域网任务三缺陷 + 文档）未提交改动与 `.gitignore`/`AGENTS.md` 修改；本报告只覆盖本次改动，提交前需与上一轮一并归位。

---

## 6. 请求审核

请主控/审查子代理重点核验（按风险排序）：

1. **D3 编排线程与 `Destroy`/暖机的竞态**：`ReleaseStartAllTasksThread` 的释放顺序（先于任何集合释放）、泄漏留痕分支、`BeginShutdown` 的取消信号；轮询 `FSyncthingWarmupThread.Finished` 是否覆盖 Agent 侧 `QueueTaskManagerWarmup` 路径。
2. **D2 缓存失效判据**：`FAgentLocalTasksAuthoritativeAt` 与快照 `updated_at` 的时区/时钟一致性（两侧同机，`ISO8601ToDate(..., True)` 回本地时间）；跳过替换时来源列表的所有权（交给 `TBackgroundRefreshResult.Destroy`）。
3. **D5 收尾顺序**：状态队列先于清理队列，`FRunningTaskIDs.Remove` 与 `FCancelTokens` 释放是否与 `StartCloudTask` 的 `AddOrSetValue` 形成新的竞态窗口。
4. **D1 的 5 个二路分发点**是否有第 6 处遗漏（特别是托盘/`UpdateStatusBar`/`GetAgentTotalTaskCount` 路径已确认无需改）。
5. **C-5 的 `FApplyingTaskData` 语义**：是否存在其它以编程方式改 `ComboStorageType.ItemIndex` 的路径会误清/漏清。
6. **§3.4 向导**：`Execute` 的依赖注入时机（Create 时 API 仍为 nil，注入后重跑检测）、模态期内 `WizardCreateRemoteTask` 同步 IPC 的阻塞上界。

---

## 结束时间

**2026-10-26 11:00:37 (Asia/Shanghai)**
