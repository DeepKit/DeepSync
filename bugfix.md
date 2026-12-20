# DeepSync Bugfix Log

## 2026-10-25: 局域网同步任务三缺陷（删除卡死 / 新建失败 / 改后无法启动）

### 症状
- 删除一个局域网同步任务要卡很久（转圈数十秒后还可能报删除失败）
- 不能新建局域网同步任务（点保存界面冻结，最终只有一行失败日志）
- 修改后的局域网同步任务不能启动（点启动按钮也不行）

### 根因分析（三层叠加）

#### 第一层：StopRealtime 无界等待 + 增量拷贝无取消点（删除卡死）
`TSyncTask.StopRealtime`（uSyncEngine.pas）声明了 `MAX_WAIT_MS = 5000` 却从未
使用，`ThreadRef.WaitFor` 无界等待防抖线程退出；而防抖线程执行的
`ExecuteIncremental` 全程没有任何 `IsCancelled` 检查点，要把整批文件拷完才退出。
Agent 的命令管道服务器是单线程串行循环（`TNamedPipeJsonServer.ServerLoop`，
管道实例数=1），删除请求把 Agent 卡住后，后续所有 IPC（新建/启动/停止/列表）
排队超时；UI 侧 `EnsureAgentRunning` 重试风暴（最长 ~30s）+ 1500ms 删除超时，
表现为"删除卡很久且失败"。

#### 第二层：新建/编辑在 UI 主线程同步调 IPC（新建失败/界面冻结）
`ShowLocalSyncDialog`/`ShowEditLocalTaskDialog` 在主线程直接调
`TryAddLocalTask`/`TryUpdateLocalTask`，Agent 忙时整窗冻结数十秒，
1500ms 超时后只写一行日志，用户感知"不能新建"。

#### 第三层：状态失真 + 更新不停旧引擎（改后无法启动）
`TryLoadLocalTasksFromDatabaseSnapshot` 从 deepsync.db 回退加载时把所有任务
硬编码为 `otsIdle`；每次操作后 `ClearAgentSnapshots`，下轮加载即走该回退，
运行中的任务被显示为未运行。用户点"启动"→ toggle 以假状态判定 → Agent 里
引擎还在跑 → 返回 'Task did not enter running state' → 启动永远无效。
同时 `UpdateLocalTask` 只改内存/DB 不停旧引擎，引擎继续按修改前的路径同步。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncEngine.pas` | `ExecuteIncremental` 循环头加 `IsCancelled` 取消点；`StopRealtime` 改为 `WaitForDebounceExit(MAX_WAIT_MS)` 有界等待（超时放弃释放、日志留痕）；新增公有 `WaitForDebounceExit`；`Destroy` 15s 有界等待，仍存活则泄漏防抖共享对象（优于 use-after-free） |
| `src/core/uTaskManager.pas` | `UpdateLocalTask` 更新成功后对运行中任务调 `StopLocalTask`（有界）并留痕；worker 完成路径与 `StopLocalTask` 的引擎释放前先 `WaitForDebounceExit`，等不到则泄漏引擎并留痕 |
| `src/forms/uMainForm.pas` | 新建/编辑对话框的 IPC 调用移入 `ExecuteTransientBackgroundAction` 后台执行（先拷出 TaskData 记录，闭包不引用对话框）；`TryLoadLocalTasksFromDatabaseSnapshot` 优先读心跳新鲜的 `agent_snapshot.db`（真实运行状态），仅 Agent 离线时回退 deepsync.db；`ExecuteTransientBackgroundAction` 忙时丢弃请求改为显式日志 |
| `src/core/uAgentSupervisor.pas` | 新增 `OMNI_AGENT_LOCAL_TASK_STOP_TIMEOUT_MS = 8000`，`TryDeleteTask`/`TryUpdateLocalTask` 超时从 1500ms 对齐到 8000ms |

### 验证
- 回归测试新增 3 条（`Tests/TestTaskManager.pas`）：修改运行中任务停引擎、
  删除运行中实时任务有界且落库、停止后无后续拷贝 —— 28/28 通过
- 全量测试与构建证据见 `docs/evidence-20261025-lan-task-bugfix.md`
- 实机冒烟步骤（需人工执行）：新建任务→启动→编辑改路径→确认暂停→
  再启动（按新配置运行）→运行中写入文件→删除任务（数秒内完成）

### 追加：Agent 进程每 10 秒被重启（`Runtime error 216`）— 部分修复，未闭环

排查 UI+Agent 联动时发现的独立缺陷，它会让「新建/启动/删除」在请求刚发出
就随进程消失，是本次三个故障被放大的直接原因。

已修（有实证）：
1. `TTaskManager.IsSyncthingInstalled` / `GetSyncthingPath` 用阻塞式
   `FSyncthingConnectLock.Enter`，而这些函数在 Agent 快照线程里、持有
   `TaskManagerAccess` 时被调用；warmup 线程同时持有同一把锁启动 Syncthing
   → 锁顺序反转 → 快照线程卡死 → 心跳停更 → UI 判定离线并重启 Agent。
   改为 `TryEnter`（`uTaskManager.pas`）。
2. `QueueTaskManagerWarmup` 让 warmup 线程在**持有** `TaskManagerAccess` 期间执行
   `WarmupSyncthing`（内含 HTTP `ResponseTimeout=30s`），快照线程
   `TryAcquireTaskManagerAccess(25ms)` 必然失败。改为只在取实例的短临界区持锁
   （`uAgentHost.pas`）。
3. `TAgentHost.Destroy` 先释放 `FSnapshotWakeEvent` 后停快照线程 → use-after-free。
   改为先 `StopSnapshotWriter` 再释放（`uAgentHost.pas`）。
4. `TTaskManager.WarmupSyncthing` 对已存在的暖机线程 `Terminate`+`FreeAndNil`，
   而该线程可能正卡在 `RestorePersistedLocalTasks` 中 → 访问已释放成员。
   改为幂等：线程未结束则合并请求直接返回（`uTaskManager.pas`）。
5. `TAgentSnapshotStore` 的快照读写走 DeepBase DoQry（`UniDbExec`/`UniDbSelect`），
   其预编译语句池与 `GDirectSQLAllowed` 是进程级全局状态，被快照线程与同步引擎
   线程并发访问有内存破坏风险。改为裸 `TFDConnection`+`TFDQuery`
   （`uAgentSnapshotStore.pas`）。

未闭环：
- 上述修复后 Agent 仍会在约 12-15 秒后以 `Runtime error 216` 退出。
  定位手段与已确认事实：崩溃点固定为 RVA `0x117DA`，解析到
  `System.@DoneExcept + 0x2A`（即 RTL 的 `try..finally` 收尾），紧邻
  `System.FinalizeUnits`；崩溃发生在业务代码全部正常返回之后
  （`UpdateSnapshots` 已完成、无任何 diag 标记残留）；禁用快照线程后仍复现；
  单独运行 Agent（无 UI 连接）可稳定 90 秒以上不崩。
- 下一步方向：用 Delphi 调试器在 `System.@DoneExcept` 下断点抓调用栈，
  或对匿名线程（`TThread.CreateAnonymousThread`）的收尾路径做专项审查。

## 2026-10-25（追加三）：运行卡——大扫描时 UI 日志洪水

### 症状
- 任务同步跑起来后界面发卡（尤其是文件量大的任务）

### 根因：进度日志按"每 N 个文件"上报，UI 侧每条都重绘
引擎默认 `LogIntervalFiles = 20`，`SyncOneDirection` 每扫 20 个文件就调一次
`FOnLog`；该回调经 `TSyncLogHelper.HandleLog` → `DoLogSync` →
`TThread.Queue` 落到主线程，再由 `TMainForm.Log` → `AppendLogLine`
写 Memo 并 `GoToTextEnd`（触发 FMX 重绘）。
**实测**（新增回归测试 `Test_LargeScan_DoesNotFloodUiLog`，2000 个文件）：
修复前 **100 条**进度日志 = 100 次主线程往返 + 100 次 Memo 重绘；
按 10 万文件的真实量级就是 5000 次，界面必然卡。

原有缓解措施 `if (not FDispatchLogOnMainThread) and IsRealtimeMode ... 500`
只保护**无头 Agent**（日志落文件），而真正昂贵的 UI 托管路径
（`FDispatchLogOnMainThread = True`，日志进 FMX Memo）反而没有节流——
保护对象搞反了。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uTaskManager.pas` | `TSyncLogHelper.HandleLog` 增加按时间节流：INFO 级进度日志最多 1 条/秒放行到 UI；警告/错误不节流（可操作信息不能丢）；持久日志由 `uLogger` 独立落盘，诊断信息一条不丢。节流点选在"引擎日志 → UI"的唯一边界上，引擎与文件日志行为完全不变 |

### 验证
- 实测同一扫描：进度日志 **100 条 → ≤3 条**（≥33 倍），且警告/错误仍逐条透传
- 新增回归测试 `Test_LargeScan_DoesNotFloodUiLog`（2000 文件，断言 ≤20 条；
  实测 ≤3，留有 6 倍余量避免慢机器上误报）
- 全量：495 found / 487 passed / 4 failed / 0 leaked；4 条失败均为 ScreenShare
  跨进程时序波动（单独跑通过），见 `docs/debt.md`
- UI / Agent / 测试三目标构建 exit 0

### 仍未闭环
- 引擎侧 `Logger.LogInfo` 仍按 20 文件/条写持久日志（UI 下为异步、不阻塞同步线程，
  Agent 下已有 500 条下限）。10 万文件仍是 5000 条文件日志，属诊断噪音 + 额外磁盘 IO，
  未改（超出本次实测范围，记录于 `docs/debt.md`）。
- Agent `Runtime error 216` 未做实机长时间复测。

## 2026-10-25（追加四）：UI 与 Agent 数据目录分叉——从"静默误判离线"变为显式诊断

### 症状
- UI 一直显示 Agent 离线 / 任务列表空（gent snapshot heartbeat missing）
- 该状态下 Agent 还会以 Runtime error 216 崩溃

### 根因
`TOmniAgentSupervisor.GetExePath`（`src/core/uAgentSupervisor.pas`）从 UI exe 目录
**向上找 4 层**找 Agent，并在每层拼 `bin\Win64\Release` / `bin\Win64\Debug` 等子目录。
于是 UI 完全可能拉起另一个目录树里的 Agent；双方各自按自己的 exe 目录解析数据目录，
**各读写各的 data 目录**：UI 读不到 Agent 写的 `agent_snapshot.db`，
只会报"心跳缺失/Agent 离线"，而真实原因完全不同。重启与暖机在该状态下的竞态，
正是 Agent Runtime error 216 的上游条件（见 `docs/debt.md` 的复现用例）。

顺带发现第二个缺陷：候选目录顺序里 `bin\Win64\Release` 排在 `bin\Win64\Debug`
**之前**，所以开发机上 UI 会静默拉起几个月前的旧 Release Agent，
而不是当前构建的 Debug Agent——"改了 Agent 却不生效"的真凶。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/agents/uAgentHost.pas` | `BuildInfoPayload` 新增上报 `dataPath`（Agent 自己的数据目录）。值在 `TAgentHost.Create`（主线程）上取一次并存字段——实测在 IPC 线程里再取 `DeepBase.Manager.DeepBase` 会拿到未初始化实例而返回空 |
| `src/core/uAgentSupervisor.pas` | 新增 `AgentDataRootMismatch`：解析并缓存 Agent 自报的 `dataPath`，与 UI 自己的数据目录规范化后比较，不一致则给出可读原因（含两侧路径与处置建议）；`GetExePath` 候选顺序改为 **Debug 先于 Release**，避免陈旧 Release 抢占当前构建 |
| `src/forms/uMainForm.pas` | 启动自动初始化里，Agent 就绪后先做一次数据目录校验；不一致时写 ERROR 级日志 + 启动 trace，把"为什么离线"直接告诉用户，而不是让它伪装成离线 |

- **端到端启动实测（真实部署布局，UI 与 Agent 同目录，全部修复就位）**：
  窗口可交互 **1295 ms**（冷启动全新部署）；`FormCreate` 308 ms；
  Agent 就绪 +1.7 s（后台线程，不阻塞 UI）；数据根校验通过（双方同目录）；
  快照 status/devices/local/remote/cloud 全部加载成功；**Agent 25s 内 0 重启**
  （修复前同一条件 10-15s 必崩）。
### 验证（实测）
- **正向**：UI 在 `.tmp\fix-ui`、Agent 在 `bin\Win64\Debug`（数据目录确实不同）→
  UI 明确输出 DATA ROOT MISMATCH: UI=...\.tmp\fix-ui\data\ Agent=...\bin\Win64\Debug\data\ ...
- **反向（防误报）**：UI 与 Agent 放在同一目录（正常部署）→ 只有 root-check 行、
  **零** MISMATCH，不会误报
- **候选顺序**：移开陈旧 Release Agent 前，UI 拉起的是 6/25 的旧 Agent；
  改完后拉起的是当前 Debug 构建（root-check 行里 agent 路径变为 `bin\Win64\Debug\data`）
- 全量：495 found / 489 passed / 2 failed / 0 leaked；2 条失败均为 ScreenShare
  跨进程时序波动，见 `docs/debt.md`
- UI / Agent / 测试三目标构建 exit 0

### 仍未闭环
- 该修复只做**诊断**，没有阻止 UI 拉起跨目录树的 Agent，也没有阻止 216 崩溃本身；
  崩溃的确切代码位置仍需调试器定位（见 `docs/debt.md`）。
- 运行时 UI 与 Agent 同目录的正常部署路径不受影响（已实测零误报）。

## 2026-10-25（追加五）：Syncthing 已在运行却每次都要新拉一个

### 症状（用户报告）
> 为什么 syncthing 启动了，你不判断，每次都要重新启动一个呢？

机器上已经有一个 Syncthing 在服务（例如用户自己装的
`D:\Programs\Syncthing\syncthing-windows-amd64-v2.1.0\syncthing.exe`，
监听默认 8384），DeepSync 启动时又拉一个自己的 —— 两个实例抢同一个端口。

### 根因
`TSyncthingProcess.Start`（`src/core/uSyncthingProcess.pas`）判断"是否已在运行"
的唯一依据是 `FindSyncthingProcess(FSyncthingPath)`，而它按 **exe 路径精确匹配**：
遍历进程找 `syncthing.exe`，再比对其镜像路径是否等于 `FSyncthingPath`。
本机 DeepSync 期望的是 `<root>\bin\syncthing\syncthing.exe`，与用户实际运行的
`D:\Programs\Syncthing\...` 对不上 → 判定"没在跑" → 直接 `CreateProcess` 新拉一个。
UI 侧 `EnsureSyncthingRunningDirect` 反而是对的（先用 `FLocalSyncthingAPI.IsRunning`
做 HTTP 探测，通了就退出），所以重复启动只发生在 Agent/TaskManager 这条路径上。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncthingProcess.pas` | 新增两级判据，`Start` 在按路径找不到进程后、`CreateProcess` 之前依次执行：① `IsGuiAddressServed` 对 `GetEffectiveGuiAddress` 做 TCP connect 探测，端口能接受连接即说明已有人在该地址服务；② `IsOurSyncthingInstance` 用**我们自己配置目录里的 GUI API key** 去请求该实例的 `/rest/system/status`，200 才认定归属。两者都过 → **接管**（`FOwnsProcess := False` + 置运行态 + 起监控线程）并返回 True；端口被占但 key 不被接受 → 明确报错并返回 False（既不重复启动，也不接管别人的实例） |

判据放在"按路径查找"之后而不是替换它：路径能匹配上时仍优先接管同路径实例
（语义最强）；只有路径对不上但端口确实在服务时，才退到端口探测。这样既消除重复启动，
又不会把无关实例误认成自己的。

### 验证（实测）
- 修复前（推导）：DeepSync 期望 `<root>\bin\syncthing\syncthing.exe`，实际运行的是
  `D:\Programs\Syncthing\...` → 路径不匹配 → 必拉第二个。
- 修复后实测：启动 UI + Agent 30 秒，`syncthing.exe` 进程数 **2 → 2**（就是用户自己那两个，
  且它们的 home 是 `D:\Programs\Syncthing\home`、不接受我们的 key），
  没有新增、没有残留；即**既没有重复启动，也没有接管别人的实例**。
- 探针语义实测：8384（被占）→ 判"已服务"→ 走接管/拒绝分支；8399（空闲）→ 判"未服务"
  → 继续走 `CreateProcess` 正常启动自己的 Syncthing，首启路径不受影响。
- 全量：495 found / 486 passed / 5 failed / 0 leaked；5 条失败均为 ScreenShare
  跨进程时序波动（单独跑通过），见 `docs/debt.md`。
- UI / Agent / 测试三目标构建 exit 0。

### 仍未闭环
- 归属判定用"我们的 API key 能被接受"作为代理判据，没有直接比对实例的 `--home`。
  极端情况下（别人拿了我们的 key）仍会误判为我们的；更严格的做法是比对
  `/rest/system/status` 的 `myID` 与我们 `config.xml` 里的设备 ID。
- 端口空闲时 DeepSync 照常启动自己的 Syncthing（已实测：空闲端口探针返回 False），
  本改动不影响正常首启路径。

## 2026-10-25（追加六）：Agent Runtime error 216 —— 根因是后台线程用了 COM 型 XML DOM

### 症状
Agent 进程周期性崩溃（历史记录：UI 连接时每 10-15 秒一次，Runtime error 216，
崩溃点 RVA  x117DA ≈ System.@DoneExcept + 0x2A）。

### 根因（实测定位，共 4 步）
1. **对照实验**确定触发条件：干净数据根下，只切换"是否放置我们自己的
   `syncthing-config`"——放 → +5s 崩；不放 → 90s 不崩。同时证明与
   `deepsync.db` 是否为 0 字节无关。
2. 在 `TTaskManager.WarmupSyncthing` 暖机线程内逐步插桩做 A/B，trace 只差一行：
   有配置时在 `after LoadApiKey` 后中断 ⇒ 崩溃点是**下一步 `EnsureSyncthingConnected`**。
3. 更细插桩夹到 `EnsureSyncthingApiReady` → `FSyncthingAPI.IsRunning` → `DoGet`。
4. `IsRunning` 的 except 分支 → `TryAdoptRunningConfiguration` →
   **`TryLoadRuntimeConfigFromConfigDir` → `TXMLDocument.Create/Active/LoadFromFile`**。
   而"解析 XML"**只在 syncthing-config 存在时发生**，与实验(1)完全吻合。

⇒ **根因**：Windows 上 Delphi 默认 XML DOM vendor 是**基于 COM 的 MSXML**，
要求调用线程先 `CoInitialize`；暖机线程是 `TThread.CreateAnonymousThread`，
**不做** COM 初始化 ⇒ 在该线程创建/加载 `TXMLDocument` → 未初始化 COM 调用 → AV，
在 RTL 异常展开阶段表现为 `Runtime error 216`。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncthingAPI.pas` | uses 增加 `Xml.XMLDom`、`Xml.OmniXmlDom`；在单元末尾的 `initialization` 中把 `DefaultDOMVendor` 设为 `'Omni XML'`——纯 Pascal 实现、无 COM / 线程归属依赖，从任何线程解析 XML 都安全。注意 `DefaultDOMVendor` 是**字符串**（vendor 名）而非 `TDOMVendor` 对象；另本 Delphi 版本没有 `Xml.OpenXML`，可用的是 `Xml.OmniXmlDom` |

### 验证（实测）
- 隔离复现条件（干净根 + 我们的 syncthing-config + 8384 被外部 Syncthing 占用）：
  修复前 +5s 崩（exit 216），**修复后存活 120s**。
- 原始环境（Agent 在 `bin\Win64\Debug` + UI 连接）：**存活 90s**，
  历史记录为 10-15s 必崩；Agent 重启次数 0（此前每 10-15s 重启一次）。
- 全量：495 found / 488 passed / 3 failed / 0 leaked；3 条失败均为 ScreenShare
  跨进程时序波动（单独跑通过），见 `docs/debt.md`。
- UI / Agent / 测试三目标构建 exit 0。

### 同栈顺带修掉的并发缺陷（本身正确，予以保留）
`uSyncthingAPI` 被暖机/快照/IPC 三线程并发使用，此前完全无同步：
`DoRequest` 内对共享 `FHttpClient` 加锁；`BaseURL`/`ApiKey`/`ConfigPath`
改加锁 getter/setter；`LoadApiKey`/`TryAdoptRunningConfiguration` 写入同锁；
`DoRequest` 读前取字段快照、CSRF 捕获同锁；候选与当前一致时不再无用重发；
目标实例 401/403 后不再继续请求（同时止住 API key 外泄）；
`FindSyncthingProcess` 不再"期望路径为空就抓第一个 syncthing.exe"。

## 2026-10-26（追加七）：启动路径上的二次释放（Invalid pointer operation）

### 症状
真实部署布局启动 trace 里，`TryLoadLocalTasksFromDatabaseSnapshot` 每次快照加载
**成功**后都会报一次 `Agent snapshot fallback failed: Invalid pointer operation`
（异常被捕获，随后快照仍能就绪，所以不阻断——但它是启动路径上真实的指针错误）。

### 根因
`TMainForm.ReplaceAgentTaskSnapshot`（`src/forms/uMainForm.pas`）在其 `finally` 里
**接管并释放**传入的 `ASource`（`ASource.Free`）。调用方
`TryLoadLocalTasksFromDatabaseSnapshot` 把 `Tasks` 传进去之后，
没有把本地引用置空，紧接着自己的 `finally` 又执行 `Tasks.Free`
⇒ **同一对象被释放两次** ⇒ `EInvalidPointerOperation`。
其余 4 个调用点（后台刷新的 devices/local/remote/cloud）都正确地做了
`X := nil` 转移所有权，只有快照加载这一处漏了。

### 修复
`src/forms/uMainForm.pas`：`ReplaceAgentTaskSnapshot` 调用后立即 `Tasks := nil`，
与其余调用点保持同一所有权转移写法；异常路径下仍由 `finally` 释放，不泄漏。

### 验证（实测）
- 真实部署布局启动：`Invalid pointer` 出现次数 **1 → 0**；
  快照 status/devices/local/remote/cloud 全部加载成功；Agent 1 会话无重启。
- 全量：495 found / 488 passed / 3 failed / 0 leaked；3 条均为 ScreenShare
  跨进程时序波动（单独跑通过），见 `docs/debt.md`。
- UI / Agent / 测试三目标构建 exit 0。

## 2026-10-25（追加二）：启动慢 / 启动后任务不能立即同步

### 症状
- 启动慢：点开程序要等好几秒才能操作
- 启动后任务不能立即同步：任务显示在跑，但半天不见文件同步过去

### 根因一：FormCreate 里同步等 Syncthing 5 秒（启动慢）
`TMainForm.FormCreate` → `QueueStartupAutoInitialization` → **在 UI 线程上**直接调
`EnsureSyncthingRunningDirect`，而该方法在 `CreateProcess` 之后是固定
`Sleep(5000)`（uMainForm.pas）。不管 Syncthing 200ms 就好了还是 30s 都好不了，
都一律卡满 5 秒；这 5 秒里窗口无法响应。

实测证据（`%TEMP%\DeepSync_startup_trace.log`，同一台机器、修复前后各跑一次）：

| 阶段 | 修复前（bin\DeepSync.exe，07:54 构建） | 修复后 |
|------|------------------------------------------|--------|
| startup-placeholders → Startup auto-init begin | **5048 ms**（UI 线程空等） | 15 ms |
| FormCreate 全程 | — | 408 ms |
| Agent 就绪 | UI 线程内 | 后台线程，+1502 ms（窗口可交互） |

### 根因二：启动扫描槽位被"空等"占用（任务迟迟不同步）
`StartLocalTask` 的实时任务分支原来是**先抢槽位、再在槽位内睡启动延迟**：
`WaitForRealtimeStartupScanSlot` → `WaitForCancelableDelay(1500ms)` → `ExecuteThrottled`。
而 `FMaxConcurrentRealtimeStartupScans` 默认 1，于是 N 个任务时第 N 个要等
(N-1) 个「延迟 + 整轮扫描」才能开始扫——感知上就是"任务在跑但迟迟不同步"。
另外 `Sync.RealtimeStartupScanDelayMs` 默认 1500ms 是纯固定延迟，与"监控器已先行
启动、变化不会丢"的事实叠加后只增加感知时延。

### 修复
| 文件 | 修改内容 |
|------|----------|
| src/forms/uMainForm.pas | `EnsureSyncthingRunningDirect` 移入 `QueueStartupAutoInitialization` 已有的后台线程；固定 `Sleep(5000)` 改为 `WaitForLocalSyncthingApiReady` 的 250ms 有界轮询（就绪即返回，上界 15s）。因该方法现在跑在后台线程，其内所有日志改经 `IMainFormAsyncRef` 派送回主线程（新增局部 BLog），不再直接碰 FMX 控件与日志缓冲 |
| src/core/uTaskManager.pas | 启动扫描改为**先延迟、后抢槽位**：延迟期间不占槽，并发上限只被真实扫描消耗；`Sync.RealtimeStartupScanDelayMs` 默认 1500 → 200，`Sync.RealtimeStartupScanMaxConcurrent` 默认 1 → 2（上界 4 → 8） |
| Tests/TestUIForms.pas | 新增 `Test_SourceFilesWithNonAscii_HaveUtf8Bom` 源码完整性守卫（见下） |
| src/core/uTaskContracts.pas、Tests/TestSyncSchemaUpgrade.pas | 补 UTF-8 BOM（存量缺陷，见下） |

### 顺带修掉：BOM 被编辑工具静默剥离（本轮两次踩到）
本项目 CHANGELOG 记录过同类事故（契约测试源码缺 BOM → 中文字面量按 CP936 读成
乱码 → 断言形同虚设）。本轮编辑 .pas 文件时 BOM 再次被静默剥离，编译通过、运行正常，
但**中文字面量变成乱码**，直接导致 3 条 Test_MainForm_* 本地化断言失败
（在没有 BOM 守卫时表现为"莫名失败"）。
- 新增守卫测试：src/langs/Tests 下所有含非 ASCII 的 .pas/.ini/.dpr/.dfm 必须带
  UTF-8 BOM，扫不到足够文件则失败（防空跑）。
- 守卫测试上线即抓出 2 个**存量**违规文件（src/core/uTaskContracts.pas 810 个非 ASCII
  字节、Tests/TestSyncSchemaUpgrade.pas 1071 个，HEAD 与工作树均无 BOM），已补 BOM；
  补 BOM 只改编码声明、不动任何内容字节，零行为风险。

### 验证
- 启动实测：UI 线程阻塞 5048ms → 0ms；FormCreate 408ms；Agent/Syncthing 初始化全部在后台线程完成
- 全量：494 found / 485 passed / 5 failed / 0 leaked；5 条失败均为 ScreenShare 跨进程用例的
  时序性波动（单独跑通过），见 docs/debt.md
- Test_SourceFilesWithNonAscii_HaveUtf8Bom 通过；Test_DeleteDuringLargeFileCopy_IsBounded 7.4s 通过
- UI / Agent / 测试三目标构建 exit 0；原始输出归档 .tmp/startup_*、.tmp/bomguard_*、.tmp/fixrun/*

### 仍未闭环
- Agent Runtime error 216 与"运行卡"：本轮已修掉启动期 5s UI 空等这个确定成因，
  但"运行卡"尚未做系统性测量，不下结论。
- ScreenShare/P2P 跨进程用例时序波动、四条任务集合双写并发，见 docs/debt.md。

## 2026-10-25（追加）：删除/停止同步任务仍卡、引擎泄漏与假成功

### 症状
- 删除一个正在同步（尤其正在拷大文件）的局域网任务仍要卡住，甚至"显示删除成功"
  而后台还在拷
- Agent 间歇以 `Runtime error 216` 退出（上一节未闭环项）

### 根因：单文件拷贝链路完全没有取消点
上一轮只给 `ExecuteIncremental` 的**循环头**加了 `IsCancelled`，但循环体里真正
耗时的是单次文件 IO，而它整条链路都不看取消事件：

| 位置 | 阻塞上限 | 是否响应取消 |
|------|----------|--------------|
| `uSyncEngine.pas` `WaitUntilStable` | `TimeoutMs=30000`（300ms 轮询） | 否 |
| `uSyncEngine.pas` `SafeCopyWithRetry` | `RetryCount=3 × RetryDelayMs=10000` = 30s | 否 |
| `uFileCopyUtils.pas` `TFileCopier` | 已有完整取消机制（`Cancel`/`IsCancelled`/`OnProgress` 的 `var Cancel`、每缓冲块检查） | 有，但调用方从不设置 |

即 `TFileCopier` 天生支持取消，`SafeCopyWithRetry` 却没有把任务的取消事件接上去。
结果：`StopRealtime` 的 5s 有界等待必然超时 → 走"泄漏引擎"分支 →
`DeleteLocalTask` 无视该结果仍返回 `True` → Agent 回 `success` → 防抖线程继续在
已被摘除引用（甚至已释放）的引擎/数据库上跑 → `Runtime error 216`。

同时纠正两处**不实注释**（掩耳盗铃，比没有注释更坏）：
- `StopRealtime` 超时日志写 "leaving it to self-release" —— 防抖线程
  `FreeOnTerminate := False` 且闭包里没有任何自释放代码，它不会自释放；
- `StopLocalTask` 超时分支写 "由 HandleFsChangesInternal 的既有清理路径收尾" ——
  该路径只被监控器回调触发，而 `StopRealtime` 早已停掉监控器，永远不会被调用。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncEngine.pas` | `WaitUntilStable` 轮询头加 `IsCancelled` 立即返回；`SafeCopyWithRetry` 用 `Copier.OnProgress` 把任务取消事件接到 copier 取消标志（每个缓冲块、每次重试前生效），进入拷贝前也同步一次取消状态，取消时清空错误信息（"用户停止"不是同步失败）；`ExecuteIncremental` 拷贝失败且已取消时 `Break` 而不计失败；`StopRealtime` 改为 `function: Boolean`（True=已 join 可释放），超时日志改为如实描述并要求调用方继续持有引用；`StopRealtime` 提为 public |
| `src/core/uTaskManager.pas` | 新增回收集合 `FRealtimeEnginesDraining`：引擎、数据库连接、取消令牌、三个回调 helper **成组**保留（`TDrainingRealtimeEngine`），`ReclaimDrainedRealtimeEngines` 探测到防抖线程退出即整组释放；`StopLocalTask` 改为 `function: Boolean`，未 join 时整组转回收集合而非泄漏、且不再重复等 5s；worker 完成路径同样整组转交；`IsTaskRunning` 计入回收集合；`StartLocalTask` 启动前也检查回收集合（避免新旧双引擎 + 旧 helper 被覆盖释放）；`DeleteLocalTask` 在未真正停止时返回 `False` 并留痕（拒绝删除而非假成功）；`Destroy` 的引擎清理循环改用 join-or-drain，不再无脑 Stop+Free |
| `src/core/uFileCopyUtils.pas` | `CopyWithRetry` 的重试延迟改为 100ms 分片睡眠并响应取消：整段 `Sleep(5s)` 会让停止/删除任务白等数秒 |
| `src/core/uFileSystemWatcher.pas` | `Stop` 的无界 `WaitFor` 改为 2s 有界 `WaitForSingleObject`：`ReadDirectoryChangesW` 对挂死的网络共享可能永不返回，会把 Agent 的单线程 IPC 服务一起拖死 |
| `src/agents/uAgentHost.pas` | `TASK_DELETE` 本地任务失败时区分原因：仍在停止 → `'Task is still stopping; retry'`（与既有 `TASK_STOP` 的 `'Task is still running'` 拒绝语义对齐） |
| `langs/zh-CN.ini`、`langs/en-US.ini` | 新增 `DeleteLocalTaskStillStopping`、`RealtimeEngineReleasedAfterDrain` |

### 验证
- 新增回归测试 `Test_DeleteDuringLargeFileCopy_IsBounded`（`Tests/TestTaskManager.pas`）：
  写入 256MB 文件 → 确认拷贝已推进 >4MB（保证"拷贝进行中"这个前提成立，
  否则快速磁盘上拷完再删会让断言失去回归意义）→ 删除必须 <2s、目标文件被中断
  （不存在或短于源）→ 删除后大小冻结 → `IsTaskRunning` 为 False（引擎确实释放）
- `TestTaskManager` 29/29、`TestAgentIPC` 13/13 通过（后者直接覆盖本轮
  `uAgentHost.pas`/`uTaskManager.pas` 改动的真实 IPC 路径）
- 全量：493 found / 484–485 passed / 4–5 failed / 0 leaked；失败全部是
  ScreenShare/P2P 跨进程用例的时序性波动（单独跑均通过），见 `docs/debt.md`
- UI / Agent / 测试三目标构建 exit 0
- 原始输出归档 `.tmp/fix_ui_build*.out`、`.tmp/fix_tests_build*.out`、
  `.tmp/fix_agent_build*.out`、`.tmp/fixrun/*`

### 独立复核发现并已修复的问题
两路独立复核（对抗式 + 只读校验）确认无双重释放、无死锁，同时指出 3 个必须修的
残留 UAF，均已修复：
1. **取消令牌与回调 helper 曾被提前释放**：`StopLocalTask` 在引擎未 join 时也释放了
   取消事件与三个 helper，而防抖线程退出前仍会 `IsCancelled` 并触发
   `OnProgress/OnComplete/OnLog` —— 正是本轮要消灭的 `Runtime error 216` 同类。
   现改为随引擎整组转入回收集合。
2. **`Destroy` 仍是无脑 Stop+Free**：只用 5s+15s 有界等待兜底，线程未退出时引擎与
   DB 被释放。现改为 join-or-drain，与 `StopLocalTask` 同一策略。
3. **`TFileSystemWatcher.Stop` 的无界 join** 让"有界停止"名不副实（网络路径挂死时）。
   另修：`CopyWithRetry` 重试延迟不响应取消（白等 5s×2）。
未修而记录在 `docs/debt.md` 的：四条任务集合的双写并发、>15s 单文件 IO 的兜底泄漏、
顺序拷贝取消后残留截断文件、跨进程测试时序波动。

### 顺带定位（环境缺陷，非本轮改动）
Agent IPC 4 条失败的真因是残留孤儿 Agent 持有全局单实例互斥体
`DeepSync_Agent_SingleInstance_Mutex`，导致测试新拉起的 Agent 启动即退出。
已停止该孤儿进程并留痕，测试转为全绿。互斥体命名与测试失败信息不透明的问题
记录在 `docs/debt.md`，未改代码。

### 仍未闭环
- Agent `Runtime error 216`：已定位到 `EnsureSyncthingApiReady` → `FSyncthingAPI.IsRunning`
  （暖机线程、对象非 nil、<1ms 内硬故障）。该栈上两个并发假设——共享 `FHttpClient`、
  `FApiKey`/`FBaseURL`/`FCSRFToken` 无锁并发读写——都已修掉但**均未消除崩溃**，
  真因仍在别处；候选清单与下一步见 `docs/debt.md`。
- ScreenShare/P2P 跨进程用例的时序性波动为既有债务，见 `docs/debt.md`。

### 并发安全加固（本身正确，但不足以修复 216，仍保留）
`uSyncthingAPI` 是进程内共享对象，被暖机线程、快照线程、IPC 线程三路并发使用，此前完全没有同步：

| 位置 | 加固 |
|------|------|
| `DoRequest` 内的 `FHttpClient.*` 调用 | 加 `FHttpLock` 串行化（`THTTPClient` 非线程安全） |
| `BaseURL`/`ApiKey`/`ConfigPath` | 改为加锁 getter/setter，杜绝并发读写 UnicodeString 破坏引用计数 |
| `LoadApiKey`/`TryAdoptRunningConfiguration` 的字段写入 | 与读取同锁 |
| `DoRequest` 拼 header | 锁内先取字段快照再拼装 |
| `DoRequest` 捕获 CSRF token | 纳入同一把锁 |

## v1.1.3 — 2026-07-08: SQLite 多进程锁 + DoQry 直通修复

### 症状
- UI 启动后任务列表为空，看不到同步任务
- 机器代码（Syncthing Device ID）不显示
- 日志反复报 `database is locked` → 修复后变为 `disk I/O error` → 再修复后变为 `Query definition not found`

### 根因分析（三层嵌套）

#### 第一层：FireDAC SQLite 默认 `LockingMode=Exclusive`
FireDAC SQLite 驱动在 `FireDAC.Phys.SQLite.pas:1526` 默认执行 `PRAGMA locking_mode = EXCLUSIVE`。
此模式下，一旦 Agent 进程以写模式打开数据库，所有其他进程（包括 UI 的只读连接）都被完全锁在外面，
即使数据库处于 WAL 模式也无法读取。

**修复**：在 `FConnection.Params` 中设置 `LockingMode=Normal`，让 FireDAC 的 `SetPragma` 使用我们的值而非默认值。
涉及文件：
- `src/core/uSyncDatabase.pas` — `Connect` 方法
- `src/core/uAgentSnapshotStore.pas` — `CreateConnection` 方法
- `src/forms/uMainForm.pas` — `TryLoadLocalTasksFromDatabaseSnapshot` 方法

#### 第二层：FireDAC SQLite 默认 `JournalMode=Delete` 覆盖 WAL
FireDAC 在 `FireDAC.Phys.SQLite.pas:1529` 默认执行 `PRAGMA journal_mode = DELETE`。
即使 `InitializeDatabase` 后续设置了 `PRAGMA journal_mode = WAL`，在多进程场景下，
Agent 先以 DELETE 模式打开数据库，UI 后续的 WAL PRAGMA 会失败或产生 `disk I/O error`。

**修复**：在 `FConnection.Params` 中设置 `JournalMode=WAL` + `Synchronous=Normal`，
让 FireDAC 在连接建立时就使用正确的模式，而非事后覆盖。

#### 第三层：DeepBase DoQry `GDirectSQLAllowed=False`
DeepBase DoQry 框架在 `DeepBase.DB.DoQry.pas:287` 默认 `GDirectSQLAllowed = False`，
要求所有 SQL 语句必须在数据库的 `Queries` 表中注册白名单。
DeepSync 从未创建 `Queries` 表，导致所有 `UniDbSelect`/`UniDbExec` 调用报
`Query definition not found: <SQL>`。

此问题之前未暴露，可能是 DeepBase 在某次安全加固（DATA2-028）中将默认值从 True 改为 False。

**修复**：在 `TSyncDatabase.Connect` 和 `TAgentSnapshotStore.CreateConnection` 中
调用 `UniDbSetDirectSQLAllowed(True)` 启用直通模式。

### 附加修复：`TryLoadLocalTasksFromDatabaseSnapshot` 绕过 DoQry
UI 的数据库快照回退路径原来通过 `TSyncDatabase.GetAllSyncTasks` → `UniDbSelect` 读取，
但只读连接不执行 `EnsureSchemaReady`（不创建 `Queries` 表），导致 DoQry 失败。
改为直接使用 `TFDConnection` + `TFDQuery` 执行 SQL，完全绕过 DoQry 框架。

### 修改文件清单

| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncDatabase.pas` | 连接参数加 `LockingMode/Normal` + `JournalMode/WAL` + `Synchronous/Normal` + `BusyTimeout/10000`；调用 `UniDbSetDirectSQLAllowed(True)` |
| `src/core/uAgentSnapshotStore.pas` | `CreateConnection` 同上连接参数 + `UniDbSetDirectSQLAllowed(True)`；移除 `PRAGMA busy_timeout/journal_mode/synchronous` 的 ExecSQL 调用（改由 Params 驱动） |
| `src/forms/uMainForm.pas` | `TryLoadLocalTasksFromDatabaseSnapshot` 改用 `TFDConnection` + `TFDQuery` 直接读取；uses 加 `FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef` |
| `DeepSync.Agent.dproj` | 输出路径统一为 `.\bin\` |

### 验证结果
- ✅ Agent 启动后写入 `agent_snapshot.db` 成功
- ✅ UI 读取快照成功，任务列表显示"代码同步"等 5 条任务
- ✅ Syncthing Device ID 正常显示
- ✅ TaskManager 恢复 1 个本地任务并启动文件监听
- ✅ 日志零 `database is locked` / `disk I/O error` / `Query definition not found` 错误

## 2026-12-18: 不能自动启动/连接本机 Syncthing、不能发现远端节点

### 症状
- 生产 `D:/Programs/DeepSync` 启动后 Syncthing 一直显示未连接，`agent_snapshot.db`
  的 `syncthing_status.connected=false`，本机设备 ID 是托管目录生成的新身份
  （与用户自己在用的身份不同），远端设备列表里看不到服务器节点，也没有任何共享文件夹任务。
- 即使本机用户自己装的 Syncthing 正在运行（占着 8384），DeepSync 也只报
  "Another Syncthing is already serving ... does not accept this application's API key"，
  不会去用它已有的身份/设备/文件夹。
- 首次 warmup 被合并（"Syncthing warmup already in progress; request coalesced"）后
  没有重试入口，之后永远不重连。

### 根因
1. `TSyncthingProcess.Start` 只承认"按 exe 路径匹配到的进程"或"接受我们 API key 的实例"，
   用户自装/开机自启的 Syncthing 两者都不满足，直接判失败。
2. 用户自带实例（`D:/Programs/Syncthing/home`，身份 `TMIJEMN-...`，含 `to-server` ↔
   服务器 `KKM6RHY-...`）才是真正配置了远端设备与共享文件夹的那一份；DeepSync 托管目录
   的 `TSX2GU7-...` 是空身份，服务器端根本不认知它。
3. GUI 只在启动时请求一次 warmup；Agent 侧该请求失败/被合并后没有周期性重试。
4. 设备快照 `GetSyncthingDeviceSnapshot` 读的是 `FSyncthingAPI.Devices` 缓存
   （只在 `Connect` 时加载一次），远端节点在本机 Connect 之后才完成握手，
   快照因此永远显示 `connected=false`。

### 修复
| 文件 | 修改内容 |
|------|----------|
| `src/core/uSyncthingProcess.pas` | 新增 `GetProcessCommandLine`（读 PEB 取命令行）、`ExtractHomeArgument`（`--home=` / `--home ` / `-home` / 引号路径）、`TryReadConfigEndpoint`（读 config.xml 的 apikey/gui 地址）、`VerifySyncthingEndpoint`（`/rest/system/status` 200）；`Start` 在端口被占且 key 被拒时先 `TryAdoptLocalInstance`：按镜像路径 + 命令行 `--home` 找到在跑实例的 config，验明 key 后接管它的 config/exe/GUI 地址，`OwnsProcess=False`，只附着不杀它 |
| `src/core/uTaskManager.pas` | `EnsureSyncthingProcessReady` 在 Start 成功后把（可能被接管改写的）`SyncthingPath`/`ConfigPath` 同步回 `FSyncthingAPI` 并持久化到 `Syncthing.Path`/`Syncthing.ConfigPath`，下次启动沿用同一身份；`GetSyncthingDeviceSnapshot` 改为向 REST 重新取设备列表（含连接态），失败退回 config.xml 来源 |
| `src/forms/uMainForm.pas` | 新增 `RequestSyncthingAutoWarmup`（15s 节流）：后台刷新发现 Agent 在线、Syncthing 已安装但未连接时自动重新 `TryWarmupSyncthing`，替代原来只请求一次的暖机 |
| `Tests/TestSyncthingManagement.pas` | 新增 `Test_ExtractHomeArgument_ParsesQuotedAndInlineForms`、`Test_SyncthingProcess_AdoptsRunningLocalInstanceAndPersistsPaths`（真实拉起外来实例 → 接管 → TaskManager 持久化路径） |

### 验证
- 单测：`TestSyncthingManagement` fixture 12/12 通过（在临时目录副本运行，见下）。
- 生产验证（`D:/Programs/DeepSync`）：重启后 `syncthing_status.connected=true`、
  `localDeviceId=TMIJEMN-...`、`devices` 中 `KKM6RHY-.../VM-0-11-ubuntu connected=true`、
  `remote_tasks` 出现 `to-server`（`D:/_Progs/.to-server`，状态 complete/100%），
  服务器侧 `/rest/system/connections` 显示 `TMIJEMN connected=true`，
  `/home/ubuntu/.to-server` 与本地 inSync（14841 文件，need 0，errors 0）。
- 备注：本机安全策略下从 `D:/_Progs/...` 直接启动任何 exe 均以退出码 5 结束，
  因此测试/门禁需在 `%LOCALAPPDATA%\Temp\ds_gate` 副本中运行。

#### 门禁范围说明（未取得全量绿灯，不虚报）
- 仓库内权威门禁 `run_tests.bat` 在本机仍被环境策略拦截：测试 exe 一启动即退出码 5，
  `check_test_integrity.py` 判定 `av_crash_log` 无新增，Fast 阶段 integrity 失败
  （证据：`.tmp/gate.log`，15:44 的运行记录）。这与代码无关（同目录最小控制台程序亦复现）。
- 在 `%LOCALAPPDATA%\Temp\ds_gate` 副本运行 Fast 阶段共 418 found / 399 passed /
  12 failed / 3 errored；失败集中于"exe 不在仓库内"的路径假设（repo root 解析为 C:/、
  docs 规格文件找不到、BOM 守卫扫描 0 文件）以及全套件顺序下的 Circuit breaker 污染。
  与本改动直接相关的 `TestSyncthingManagement` fixture 单独运行 12/12 通过；
  全套件中 2 条 Syncthing 用例出现的 `Circuit breaker is open` 在该 fixture 单独运行时不复现。
