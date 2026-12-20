# WO-20261026-DeepSync-MASTER-005 主控审核结论 · **有条件通过（不 CLOSE）**

- **审核人**：主控 AI
- **审核时间**：2026-10-26 16:20–17:45（Asia/Shanghai）
- **受审对象**：`docs/WO-20261026-DeepSync-MASTER-005-开发甲-重修报告.md`（结束时间 15:49:14）
- **结论**：**修复方案成立，予以通过；但工单不 CLOSE**（存在未清项，见 §4）。

---

## 1. 对退回项的逐条复核

### 1.1 主控要求 #1「定位 178 个失败」—— **成立，主控已独立复现**

开发甲论断：DSH 沙箱按 session 改写 `%TEMP%`，测试套件有 47 处 `TPath.GetTempPath`
建临时目录，`%TEMP%` 指向未授权路径时每个 fixture 的 Setup 全线 `ERROR_ACCESS_DENIED`。

**主控独立复现（同一二进制、同一参数，唯一变量是 `%TEMP%`）**：

| `%TEMP%` 取值 | `TestAtomicWrite` 结果 |
|---|---|
| 真实系统 temp（`C:\Users\fuyi.it\AppData\Local\Temp`） | **0 passed / 9 errored** |
| 仓库内 `out\testtemp` | **9 passed / 0 errored** |

⇒ **诊断正确，且是环境依赖而非代码缺陷。** 主控此前的 178 个失败由此解释，开发甲无代码回归。

### 1.2 主控要求 #3「重跑权威门禁附原始输出」—— **通过**

主控亲自执行 `run_tests.bat`（两次，均前台干净跑）：

```
Tests Found   : 427
Tests Ignored : 4
Tests Passed  : 423
Tests Failed  : 0
Tests Errored  : 0
[TEST-INTEGRITY] av_crash_log ENDS: 423 passed, 0 failed, 0 errored
[TEST-INTEGRITY] 控制台与日志对账一致 (423 passed / 0 failed)
EXIT=0
```

DS-006 完整性检查**原样未动**（`git diff` 证实 `run_tests.bat` 为 **34 行新增 / 0 行删除**，
`check_test_integrity.py` 调用与 `av_crash_log` 快照逻辑均在原行号）。

### 1.3 主控要求 #4「6 条新用例真正通过」—— **通过**

从门禁 XML 逐条取证，6 条全部 `Success`：

| 用例 | 结果 |
|---|---|
| `Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain` | Success |
| `Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration` | Success |
| `Test_ProgressUpdates_ReachMainThread` | Success |
| `Test_CloudPathBrowserForm_CanBeConstructed` | Success |
| `Test_DeleteDuringLargeFileCopy_IsBounded` | Success |
| `Test_LargeScan_DoesNotFloodUiLog` | Success |

`TestTaskManager` 整组在门禁 XML 中无失败项。

### 1.4 主控要求 #5「删除陈旧 exe」—— **通过**

全仓现存唯一 `DeepSyncTests.exe` 为 `bin\Win64\Debug\DeepSyncTests.exe`；
`Tests\DeepSyncTests.exe` 与 `Tests\bin\DeepSyncTests.exe` 已删除。

---

## 2. 修复方案的附加核验（主控主动加查）

### 2.1 `out\testtemp` 合规性 —— **通过**
- 已被 `.gitignore:25` 的 `out/` 规则覆盖（`git check-ignore -v` 实测命中）；
- `out` 在 AGENTS.md Layout 顶层白名单内；
- `git status -- out` 无输出（未被跟踪）。

### 2.2 为什么不放 `.tmp\` —— **论证成立**
开发甲指出：同步引擎的默认/用户忽略规则按**路径段**匹配，`*.tmp` 规则
（见 `TestSyncIntegration.Test_IgnoreRules`）会使引擎跳过 `.tmp` 目录下的整棵树，
用它当测试根会静默破坏该用例（14/15 → 移到 `out\` 后 15/15）。这是真实耦合，论证可信。

### 2.3 不可写时快速失败 —— **已实现**
`run_tests.bat` 在建目录与写探针两处分别 `exit /b 1` 并打印 caller TEMP，
不会再出现"一百个混淆的 ERROR"。

### 2.4 是否掩盖真实缺陷 —— **未发现掩盖**
测试仍全部走 `TPath.GetTempPath`（47 处未改），只是进程级 TEMP 指向仓库内目录，
对测试逻辑透明；DS-006 检查未动；门禁在干净环境下能稳定判绿，说明判定能力未削弱。

### 2.5 性能影响 —— **反而更快**
实测在两个位置各建 200 个小文件：
- `C:\...\Temp`：**3654 ms**
- `D:\...\out\testtemp`：**451 ms**（快 8 倍）

`out\testtemp` **无累积问题**（当前仅 3 项 / 0.3 MB）。

---

## 3. 当前门禁为红的原因 —— **环境负载，非代码**

主控后续连跑 5 次门禁出现 1/2/2/3/3 个失败，全部集中在计时阈值用例：

| 用例 | 阈值 | 干净环境实测 | 负载环境实测 |
|---|---|---|---|
| `TestStress.Test_Create100SmallFiles` | <5s | **1.16s** | 9922ms |
| `TestStress.Test_Create500SmallFiles` | <30s | **6.31s** | 45266ms |
| `TestTaskManager.Test_LargeScan_DoesNotFloodUiLog` | — | Success | 超时 |

**证据表明是机器负载，不是回归**：
1. 干净环境下这两个用例耗时（1.16s / 6.31s）与改动前基线（1.46s / 6.01s）**基本一致**，
   阈值余量本就偏紧（3.4x / 4.8x）；
2. 主控实测**无任何测试进程运行时 CPU 负载仍为 85.5% → 96.5%**，
   机器被后台负载占满（仅两个 syncthing 进程，其中一个已累积 180s CPU）；
3. 开发甲 5 次连跑全绿发生在此前负载较轻时段，主控 16:26/16:31 两次前台干净跑同样全绿。

⇒ **这是既有的、对负载敏感的门禁脆弱性，不是本次改动引入。**

---

## 4. 未清项（因此不 CLOSE）

| # | 严重度 | 内容 | 状态 |
|---|---|---|---|
| U-1 | **P1** | 开发甲披露 RUN B 一次性 `0xC0000005` 崩溃，未复现（累计 6 绿 1 崩）。主控连跑 7 次门禁 + 2 次全量，`av_crash_log` 中 `0xC0000005`/访问冲突记录数为 **0** | **未复现，须持续观察**；崩溃点代码与本次改动无关（`git diff` 可证） |
| U-2 | **P2** | 门禁计时阈值对机器负载敏感，干净环境余量仅 3-5 倍。负载一高就假红 | 建议后续把 `TestStress` 计时阈值改为相对基线（如"不慢于基线 2 倍"）或移入 `SlowIntegration` 分类 |
| U-3 | **P3** | `out\testtemp` 发现一个未清理残留目录 `DeepSyncTest_{298861A5-...}`（15:26:21），说明某次 TearDown 删除失败 | 待查是哪个用例 |
| U-4 | **P2** | 全量（不带分类排除）仍有 **8 个失败**，全部为 ScreenShare/ScreenAgent 跨进程组（既有波动项，见 `docs/debt.md` §B） | 既有债务，本轮不修 |
| U-5 | **P2** | 工单 §7 索引表中 A-1..A-6 / C-4..C-12 共 12 项"待核缺陷"的修复情况，本轮**未逐项核** | 待下一轮核 |

---

## 5. 主控自身的失误（延续上一轮披露，已修复）

上一条审核中主控误删 `bin\Win64\Debug` 下的 `DeepSync.exe` 与 `DeepSync.Agent.exe`，
已用 msbuild 重建成功（exit 0 / 0 error），当前三个 exe 齐全，不影响本结论。

---

## 5-b. 主控追加核验（2026-10-26 21:10–21:40）· **发现新 P0，结论改回「退回重修」**

对工单 §7 的 12 项待核缺陷逐项核验后，**主控发现一处开发甲与审查子代理均漏掉的 P0**：

### 【新 P0】`FTabCloudSync` 从未被创建 ⇒ D1 实际未修好，云端 UI 完全不可达

**证据**：`src/forms/uMainForm.pas` 中 `FTabCloudSync` 全部 13 处引用为——
声明(`:93`)、`:= nil`(`:834`)、6 处 `ActiveTab = FTabCloudSync` 比较
(`:1216`/`:7179`/`:7219`/`:9239`/`:10315`/`:10387`)、2 处 `if Assigned(...)` 守卫
(`:2694`/`:3733`)、1 处赋值 `ActiveTab := FTabCloudSync`(`:9107`)。
**没有任何一处 `FTabCloudSync := TTabItem.Create(Self)`**（对照 `FTabRemoteSync` 在 `:1389-1392` 有创建）。

**后果链**：
1. 页签不存在 ⇒ 用户看不到"网盘同步任务"页签，无法查看/管理云端任务；
2. `CreateCloudTaskPanel`(`:3733`) 的 `if Assigned(FTabCloudSync)` 不成立 ⇒ 回退
   `ParentControl := LayoutRoot`(`:3736`)，**面板挂错容器**；
3. 6 个分发点全部与 nil 比较 ⇒ 恒 False，云端分支**全部是死代码**；
4. `HandleHeaderCloudSyncClick`(`:9107`) 把 `ActiveTab` 赋成 **nil** ⇒ 页签条失去活动页；
5. `FBtnCloudSync`（"增加网盘同步"按钮）在 `CreateCloudTaskPanel`(`:3560-3568`) 里创建、
   父容器是 `FCloudTaskPanel`；而 `CreateCloudTaskPanel` 唯一可达调用者是
   `EnsureCloudSyncPageCreated`(`:1673`)，其唯一非死路径是 `HandleHeaderCloudSyncClick`(`:9108`)
   ——**即"按钮的 OnClick 调用创建该按钮的例程"，先有鸡还是先有蛋，整条链路不可达**。

⇒ **门禁全绿但没有任何用例覆盖"页签是否被创建"，所以这个 P0 被放过了。**

### §7 十二项核验结果（主控 + 审查子代理）

| # | 状态 | 说明 |
|---|---|---|
| A-1 | 已修（但见上新 P0） | 6 个分发点都补了云端分支，但因页签为 nil 全是死代码 |
| A-2 | **已修** | `UpdateCloudTaskSummary`/`...FromSnapshot` 独立成函数+独立标签 |
| A-3 | **已修** | 两处 `BuildStatusPanelTasks(FromSnapshot)` 均有 `ottCloud → sptCloud` |
| A-4 | **已修** | 中英文 i18n 键齐全（en-US 有两条重复，无害） |
| A-5 | 部分修 | 编辑入口已拦截 `cstWebDAV` 弹提示；但表单下拉仍 5 项、`LoadTaskData` else 仍落 S3，新调用方接入即复现静默降级 |
| A-6 | **未修** | `RectPanel.Height := 620` 固定高度 |
| C-4 | **已修** | `OnUpClick` 用 `FFolderIdStack` 逐级回退，双栈入栈 |
| C-5 | **已修**（主控亲核） | 切类型即清 OAuth 五件套，回填期间屏蔽 |
| C-6 | 部分修 | 跨家误用已防；`FAuthState` 生成后仍无校验点 |
| C-7 | **已修**（主控亲核） | Google 分支 `GoogleCli.Free` 在 finally |
| C-8 | **已修** | 按类型校验，失败 Exit 不置 ModalResult |
| C-9 | **已修** | 按 ItemIndex 生成 BrowseTypeName |
| C-11 | **已修** | 全文无裸 `T(` |
| C-12 | **未修** | `RefreshList` 仍主线程同步 `ListChildren`，网络期间 UI 冻结 |

### D3 编排线程核验（第二个审查子代理）

**做对了的**：释放顺序正确（编排线程回收早于一切集合释放）；取消失策可靠
（`IsStartAllCancelled` 先判 `FIsDestroying` 再判事件，事件仅在 ThreadDone 时释放）；
三步判据分清，未误用恒真的 `IsTaskRunning`；未直接写 `TDictionary`；新 IPC 有幂等合并。

**必须处理的风险**：
1. **`ReleaseStartAllTasksThread` 20s 超时走泄漏分支**（`:1140-1165`）：线程还活着而
   `Destroy` 继续释放 `FCancelTokens`/`FRealtimeEngines`/`FRunningTaskIDs` ⇒ **必然 UAF**。
   入口是 `StartRemoteTask` 的 HTTP 30s 响应超时不可中断。**这与开发甲披露的一次性
   `0xC0000005` 未复现崩溃特征最吻合。**
2. **暖机盲区**（`:1214`）：等待条件是 `Assigned(FSyncthingWarmupThread) and not Finished`；
   而 Agent 侧 `QueueTaskManagerWarmup` 只排队 spawn、`FSyncthingWarmupThread` 赋值在 worker 内且无锁。
   若编排线程先读到 nil，90s 等待整个跳过 ⇒ **编排与暖机并发跑
   `RestorePersistedLocalTasks`/`RefreshRemoteTasksFromSyncthing`，无锁写同一批集合**。
3. 第 1 步超时后 `Result` 仍为 True ⇒ `:1230` **误报 "local tasks ready"**；
   第 3 步 `StartCloudTasksInOrder` **无超时上界**。
4. `IsTaskRunning`(`:3739-3743`) 无锁读 `FRunningTaskIDs`/`FRealtimeEngines`；
   `RefreshRemoteTasksFromSyncthing` 从新增后台路径写 `FRemoteTasks`。
5. 新 IPC action **未按惯例调 `RequestSnapshotRefresh`** ⇒ 编排进度只能等自然刷新。

**关于 `0xC0000005` 的三个最可能触发点**（审查子代理排序，主控采纳）：
① `ReleaseStartAllTasksThread` 20s 超时泄漏 → UAF（与未复现崩溃特征最吻合）；
② 编排匿名线程未 CoInitialize 却可能走 config.xml XML 解析——
   **注：此项已被主控先前的全局修复（`DefaultDOMVendor := 'Omni XML'`）缓解**，
   因该设置为进程级、在任何线程启动前已完成；
③ 暖机盲区致并发无锁写集合。

### 新发现的小问题（记录备查）
- `uCloudPathBrowserForm.pas:161` except 里用裸 `T('CloudPathBrowser.LoadFailedFmt')`——C-11 同类问题在该单元漏改
- 编辑已授权任务时无意切走类型再切回，token 被清须重走 OAuth，缺"授权已失效"提示
- `UpdateCloudTaskSummary` 与 `...FromSnapshot`（`:6291-6315` vs `:6317-6340`）逻辑完全重复，
  与本地/远程两套同型，属既有冗余

---

## 6-b. 修订后结论

**改回「退回重修」。** 修复方案的主体（TEMP 根因、D2/D4/D5/D6/D7、6 条回归用例）成立且已核，
但**新发现的 P0（页签未创建）使 D1 的实际效果为零**，叠加 D3 编排的 5 项风险
（其中第 1 项与未复现崩溃特征吻合），工单不得 CLOSE。

**重修要求（按优先级）**：
1. **【P0】在 `CreateSyncTabs` 补上 `FTabCloudSync := TTabItem.Create(Self)` 及 Parent/Stored/Text**，
   与 `FTabRemoteSync`(`:1389-1392`) 完全同型；并补一条"云端页签存在且可切换"的回归用例——
   **这正是本次被放过的原因：门禁全绿却无用例覆盖页签存在性**。
2. **【P1】修 `ReleaseStartAllTasksThread` 的 20s 超时泄漏**：要么把 `StartRemoteTask` 的 HTTP
   超时压到 20s 以下，要么泄漏分支改为"留痕 + 延迟回收"而非让 `Destroy` 继续释放集合。
3. **【P1】补暖机盲区**：把暖机对象纳入 `FSyncthingConnectLock`，或用"暖机世代号"等待，
   消除编排与暖机并发无锁写同一批集合的窗口。
4. **【P2】第 1 步超时误报**：`WaitForLocalTasksReady` 超时后应返回 False；
   第 3 步补超时上界。
5. **【P2】新 IPC action 补 `RequestSnapshotRefresh`**，让编排进度可见。
6. **【P3】A-6 / C-12 / C-11 漏改处 / A-5 表单层残留**，按审查员建议处理。

**证据要求**：重修后除权威门禁绿跑外，必须附一条**实机截图或 trace**证明"网盘同步任务"页签
真实出现且能列出云端任务——纯单测过不了这个 P0。
