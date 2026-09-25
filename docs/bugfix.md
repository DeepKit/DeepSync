# DeepSync Bug 修复记录

## v1.1.1-dev 托盘最小化恢复与实时任务状态刷新可见性修正 (2026-04-14)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 172 | `src/core/uTrayIcon.pas`, `src/forms/uMainForm.pas` | 点击最小化/关闭后主窗体没有稳定回到托盘；实时局域网任务长期停在旧的“最近同步”时间时，列表又缺少当前快照刷新时间，用户无法判断是空闲监听还是界面卡住 | ✅ 已修复 |

### 修复详情

#### #172 托盘回收不稳定，实时任务又只显示旧同步时间，导致“像没在工作” (2026-04-14)
- **问题**:
  - 主窗体之前只在关闭路径里尝试 `Hide + ShowBalloon`，最小化按钮并没有统一走托盘回收
  - `TTrayIcon.Show` 也过于乐观，只做一次 `NIM_ADD` 后就把自己标成可见；若窗口句柄尚未就绪或托盘图标丢失，后续不会主动补加
  - 另一方面，实时任务列表只显示 `LastSync`，即使 agent 快照还在持续更新，用户也只会看到一个很久以前的时间
- **修复**:
  - `uMainForm.pas` 新增统一的 `MinimizeToTray`，最小化和关闭现在都走同一条托盘回收路径
  - `uTrayIcon.pas` 已补窗口句柄重绑定与托盘图标重加逻辑：`Show` 现在会先尝试 `NIM_MODIFY`，失败再回退 `NIM_ADD`
  - 本机同步列表现在额外携带 `local_tasks` 快照刷新时间；当实时任务处于监听空闲且 `LastSync` 已较久时，会补显示一个当前的“刷新 hh:nn”
- **结果**: 最小化/关闭会更稳定地回托盘；实时任务就算暂时没有新文件变化，列表也能同时看到“上次成功同步时间”和“当前状态刷新时间”，不再只剩一个旧时间点

## v1.1.1-dev 实时局域网同步 `LastSync` 停滞与监听态文案修正 (2026-04-14)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 171 | `src/core/uTaskManager.pas`, `src/forms/uMainForm.pas`, `langs/zh-CN.ini`, `langs/en-US.ini`, `tests/TestTaskManager.pas` | 实时局域网同步的增量完成只更新进度和日志，不刷新 `LastSync`；UI 因此会长期显示旧的“最近同步”时间，并把空闲监听态误读成“卡在同步中” | ✅ 已修复 |

### 修复详情

#### #171 实时增量同步成功后没有推进 `LastSync`，导致 UI 一直像是停在老时间点 (2026-04-14)
- **问题**:
  - `TSyncCompleteHelper.HandleComplete` 之前在成功分支只会清空 `CurrentFile` 并把进度拉到 `100`
  - 对实时任务来说，首次后台扫描结束时 `uTaskManager.pas` 会更新一次 `LastSync`
  - 但之后每次 watcher 触发的增量同步完成都不会再推进 `LastSync`
  - 结果就是 agent 心跳和任务快照都还在更新，UI 却一直显示旧的“最近同步 yyyy-mm-dd hh:nn”，很像任务已经卡住
- **修复**:
  - `uTaskManager.pas` 现已在本地同步成功完成时统一补上 `LastSync := Now`
  - `uMainForm.pas` 与语言包同时把实时任务空闲态文案改成“监听中，等待文件变化 / Watching, waiting for changes”
  - `tests/TestTaskManager.pas` 新增回归：实时任务启动后修改源文件，校验目标文件内容和 `LastSync` 一起前进
- **结果**: 现在可以明确区分“任务正空闲监听”与“最近一次成功同步发生在何时”；增量同步再发生时，UI 的最近同步时间会实时向前推进

## v1.1.1-dev UniBase DoQry 收口与 TaskManager 稳定性修复 (2026-04-14)

### 严重 (P0) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 167 | `src/core/uSyncDatabase.pas`, `src/core/uTaskManager.pas`, `tests/TestTaskManager.pas` | `sync_tasks` 切到 `UniBase.DB.DoQry` 后，`preset_id` 在“无预设”场景会触发参数缺失 / 类型未知，导致 `CreateSyncTask` 失败，`AddLocalTask` 返回 `nil`，连带打崩 `TestTaskManager` 多个本地任务用例 | ✅ 已修复 |
| 168 | `src/core/uSyncDatabase.pas`, `D:\_Progs\02Business\UniBase\Core\UniBase.DB.DoQry.pas`, `tests/TestTaskManager.pas`, `tests/TestTaskManagerSmoke.pas` | DoQry 的全局 prepared statement 池会在短生命周期 SQLite 连接销毁后复用失效 `TFDQuery`，后续同进程新连接执行时抛出 `Connection is not defined for []`，表现为“单测单跑通过，连跑失败” | ✅ 已修复 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 169 | `src/core/uTaskManager.pas`, `tests/TestTaskManager.pas` | `DeleteRemoteTask` 把“外部 Syncthing 删除失败”与“尚未真正落地到 Syncthing 的占位远程任务”混为一谈，导致刚创建的远程任务在未下发前也无法删除 | ✅ 已修复 |
| 170 | `tests/TestTaskManager.pas`, `tests/TestTaskManagerSmoke.pas` | TaskManager 相关测试临时目录只靠时间戳命名，隔离性不足，容易放大同进程重复建连与缓存复用问题，降低回归稳定性 | ✅ 已修复 |

### 修复详情

#### #167 DoQry 的 `preset_id` 绑定在“无预设”场景下失败，导致本地任务创建直接返回 `nil` (2026-04-14)
- **问题**:
  - `BuildSyncTaskParamsJSON` 总会生成 `preset_id`
  - 但 `CreateSyncTask` / `UpdateSyncTask` 在 `PresetID=0` 时一度改成了 `preset_id = NULL` 的 SQL 常量分支
  - 这会让 DoQry 在绑定参数时出现 `Parameter 'preset_id' not found`，或在传 `null` 时继续触发 `Parameter [PRESET_ID] data type is unknown`
- **修复**:
  - `uSyncDatabase.pas` 已把 `preset_id` 统一保留为数值参数
  - SQL 侧改为 `NULLIF(:preset_id, 0)`，由 SQLite 负责把 `0` 转成真正的 `NULL`
  - 同时 `CreateSyncTask` 的自增主键回读也改成 SQLite `last_insert_rowid()`
- **结果**: `AddLocalTask` 恢复稳定返回有效任务对象，`TestTaskManager` 的本地任务新增/更新/恢复链路重新打通

#### #168 DoQry prepared pool 复用了失效查询对象，导致第二轮 SQLite 连接执行时报“Connection is not defined” (2026-04-14)
- **问题**:
  - `UniBase.DB.DoQry` 的 prepared statement pooling 是进程级全局缓存
  - `TSyncDatabase` / `TTaskManager` 在测试与运行时会频繁创建和销毁短生命周期 SQLite 连接
  - 旧连接释放后，池里残留的 `TFDQuery` 仍可能被下一轮执行拿到，进而抛出 `Connection is not defined for []`
- **修复**:
  - `uSyncDatabase.pas` 在连接建立时显式关闭当前 OmniSync SQLite 场景的 prepared pooling
  - 并在建连前清空旧 prepared statements，避免把前一条已释放连接留下的查询对象继续复用
- **结果**: `TestTaskManager` / `TestTaskManagerSmoke` 从“单独运行通过、组合运行失败”恢复到整组稳定通过，也顺带降低了短时连接复用带来的内存噪声

#### #169 未真正落地到 Syncthing 的远程占位任务也被禁止删除 (2026-04-14)
- **问题**:
  - `DeleteRemoteTask` 之前只要 `FSyncthingAPI.RemoveFolder` 返回 `False` 就直接失败
  - 但测试场景和部分 UI 场景里，远程任务可能只是先被加入内存，还没有真正写进 Syncthing `config.xml`
- **修复**:
  - `uTaskManager.pas` 现在会补做两层判定：
    - 若 Syncthing 已无对应 folder，则视为“已删除”
    - 若连 `config.xml` 都不存在，则视为“仅本地占位任务”，允许删除本地任务对象
- **结果**: `Test_DeleteRemoteTask` 恢复通过，未落地的远程占位任务不会再被误拦截

#### #170 TaskManager 测试目录改为 GUID，避免弱隔离放大连接缓存问题 (2026-04-14)
- **问题**:
  - `TestTaskManager` / `TestTaskManagerSmoke` 原来使用时间戳拼接临时目录
  - 在高频连续执行下，目录名的唯一性和排障可读性都不够稳
- **修复**:
  - 两组测试都已改成 `TGUID.NewGuid.ToString` 生成隔离目录
- **结果**: 回归环境更稳定，也更便于定位真正的连接/状态污染问题

## v1.1.1-dev Agent 事件线程回调收口、启动等待光标收敛与托盘命令修正 (2026-04-10)

### 严重 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 164 | `src/core/uSyncthingAPI.pas`, `src/agents/uAgentHost.pas` | `TSyncthingEventListenerThread` 在 agent/headless 场景下仍强制把 Syncthing 事件和错误回调 `Queue` 回主线程；对象释放、线程停止与延迟回调交叉时，仍可能继续踩出 `Invalid pointer operation / Access violation` | ✅ 已修复 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 165 | `src/forms/uMainForm.pas`, `OmniSync.dpr` | 首屏已经秒显，但延迟语言初始化仍会在 UI 线程里做整套运行态刷新，导致窗口出现后还长期显示等待/SQL 光标，直到任务列表返回才恢复 | ✅ 已修复 |
| 166 | `src/core/uTrayIcon.pas`, `src/forms/uMainForm.pas`, `src/forms/uMainForm.fmx` | 托盘子类窗口过程把所有 `WM_COMMAND` 都误当成托盘命令吞掉，叠加主界面若干容器仍保留交互手势，导致点击主界面时出现异常窗体行为（卡顿、误触发放大/最大化感） | ✅ 已修复 |

### 修复详情

#### #164 Agent 事件线程在 headless 模式下仍延迟排队，关闭期继续留下非法指针入口 (2026-04-10)
- **问题**:
  - `TSyncthingEventListenerThread` 之前即使运行在 agent 中，也会把事件与错误回调统一 `TThread.Queue(Self, ...)`
  - agent 并没有 UI 主循环语义，回调排队只会延长对象寿命交叉窗口
  - 一旦 `TSyncthingAPI / TTaskManager / listener thread` 的销毁时序碰到排队回调，就容易继续打出 `Invalid pointer operation / Access violation`
- **修复**:
  - `uSyncthingAPI.pas` 现已把事件线程回调切成“可配置是否回主线程”
  - 在 `DispatchCallbacksOnMainThread = False` 时，事件和错误会直接在监听线程内分发，不再额外排队
  - 事件线程 `UpdateCallbacks` / `StartEventListener` / `UpdateEventListenerState` 也同步带上该分发模式
- **结果**: agent/headless 路径不再保留一串延迟回调等主线程来清算，非法指针的高风险入口继续收窄

#### #165 延迟语言初始化仍会顺手刷新整套运行态，导致首屏后继续长时间显示等待光标 (2026-04-10)
- **问题**:
  - 主窗体已经做到先显示，再后台初始化
  - 但 `InitializeLanguage` 之前仍会调用完整 `ApplyLocalizedText`，顺手刷新任务列表、设备状态和摘要
  - 这会让窗口虽然已经秒显，随后仍因主线程忙碌而长期显示等待/SQL 光标
- **修复**:
  - `uMainForm.pas` 现在把 `InitializeLanguage` 改成轻量文本刷新优先，只先执行 `ApplyLocalizedText(False)`
  - 只有语言真的发生切换时，才在稍后异步补一次当前页运行态刷新
  - 本机最新启动 trace 中，`Deferred init-language` 已从过去的 10~60 秒降到约 `1ms`
- **结果**: 首屏后不再因为延迟语言初始化而长时间占着等待光标；任务列表和设备状态继续按异步节奏刷新

#### #166 托盘窗口过程误吞普通命令，主界面交互手势又过于激进，点击窗口时容易出现异常行为 (2026-04-10)
- **问题**:
  - 托盘子类窗口过程之前拦截 `WM_COMMAND` 后无论是否属于托盘菜单都会直接 `Exit`
  - 这会干扰 FMX 自身的窗口命令流，表现为点击界面后行为异常或卡顿
  - 同时主窗体、Tab、ListBox、滚动容器仍保留默认交互手势，进一步放大误触概率
- **修复**:
  - `uTrayIcon.pas` 已改成只消费真正属于托盘菜单的命令，其余 `WM_COMMAND` 一律回交原窗口过程
  - `uMainForm.pas` 已为主窗体、主标签、同步标签、功能介绍滚动区、本地/远程任务列表、设备列表等容器显式关闭交互手势
  - 日志 memo 只保留滚动所需的 `Pan/LongTap`
- **结果**: 主窗口命令流不再被托盘逻辑误吞；主界面点击/滚动的行为也更可控，降低“点一下就异常放大/最大化”的概率

## v1.1.1-dev 重复同步抑制、设置页 Syncthing 启动补齐与关闭行为收口 (2026-04-10)

### 严重 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 161 | `src/forms/uSettingsForm.pas` | 设置页异步读取设备 ID / 异步启动 Syncthing 仍直接捕获 `Self` 和窗体字段，关闭设置窗体后后台回调可能继续访问已销毁对象，留下 `Invalid pointer operation / Access violation` 风险 | ✅ 已修复 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 162 | `src/core/uSyncEngine.pas`, `src/core/uTaskManager.pas` | watcher 一次真实修改可能被上报成多条 `faModified`，防抖批次又不压缩重复路径，导致同一文件被重复进入增量同步；任务 `CurrentFile` 还会残留到下一个事件周期，把日志继续伪装成“同一文件反复同步” | ✅ 已修复 |
| 163 | `src/forms/uMainForm.pas`, `src/forms/uSettingsForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini`, `src/core/uLanguageImporter.pas` | 设置页缺少显式“运行 Syncthing”入口，用户即便已手工指定目录，也无法直接在界面里拉起 Syncthing 获取机器 ID；主窗口关闭行为也未收口到托盘期望 | ✅ 已修复 |

### 修复详情

#### #161 设置页后台线程在窗体关闭后仍可能回写 UI，留下非法指针入口 (2026-04-10)
- **问题**:
  - `LoadMyDeviceIDAsync` 与 `BtnRunSyncthingClick` 的后台线程直接捕获了 `Self`
  - 回到主线程后还会继续读 `FEditMyDeviceID / FLblBtnRunSyncthing`
  - 只要设置页已经被关闭或释放，这条回调就可能踩到悬空窗体
- **修复**:
  - `uSettingsForm.pas` 已补上和主窗体同类的 `ISettingsFormAsyncRef`
  - 后台线程不再直接回写 `Self`，统一经由安全异步引用回到仍然存活的窗体
  - 窗体销毁时会显式 `DetachAsyncRef`
- **结果**: 设置页读取机器 ID / 启动 Syncthing 的异步路径不再把关闭期 UI 当成有效对象使用

#### #162 同一路径的修改事件在一个防抖批次内不去重，日志和复制会显得反复执行 (2026-04-10)
- **问题**:
  - 原生 watcher 和轮询 watcher 都可能为一次真实保存抛出多条 `modified`
  - 防抖线程之前只是简单累积 `FChangeBuffer`
  - 即使目标端已经在第一条事件后同步完成，后续同路径事件仍会继续进入增量处理
  - 同时 `CurrentFile` 没有在同步完成后清空，会把下一轮摘要继续显示成上一个文件名
- **修复**:
  - `uSyncEngine.pas` 新增防抖批次级别的 `CompactFileChanges`
  - 同一路径的 `added/modified/deleted` 现在会先折叠成一个净变化后再交给 `ExecuteIncremental`
  - `uTaskManager.pas` 已在同步完成后主动清空任务 `CurrentFile`
- **结果**: 同一文件的一次保存不再更容易演变成多次“同步已修改”日志；日志文件名也不会继续残留上一次的值

#### #163 设置页缺少一键启动 Syncthing，关闭行为也没有回到托盘期望 (2026-04-10)
- **问题**:
  - 仅允许填写 `Syncthing.Path` 但没有“运行”入口，外测时很难验证路径是否可用
  - 用户需要先把 Syncthing 拉起、再读取机器 ID，之前必须脱离 OmniSync 手工完成
  - 主窗口关闭行为也需要继续朝“点 X 回托盘、托盘菜单显式退出”收口
- **修复**:
  - `uSettingsForm.pas` 已补 `运行` 按钮，并在启动成功后立即刷新机器 ID
  - 设备 ID 读取会优先走用户配置的 `Syncthing.Path`
  - `uMainForm.pas` 已将窗口关闭路径改成优先隐藏并保留后台进程，托盘菜单单独承担真正退出
- **结果**: 设置页现在具备“指定目录 -> 运行 Syncthing -> 获取机器 ID”的完整闭环；关闭逻辑也已按托盘行为收口，等待继续外机视觉验收

## v1.1.1-dev 启动收口、Syncthing 挂接修复与实时扫描峰值内存收敛 (2026-04-09)

### 严重 (P0) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 155 | `src/agents/uAgentHost.pas`, `src/forms/uMainForm.pas`, `tests/TestAgentIPC.pas`, `tests/TestAgentIPC_Smoke.dpr` | `OmniSync.Agent.exe` 启动时仍会过早触发本地任务恢复与运行态读取，导致首次启动阶段更重，且关闭/重建路径下仍可能踩到 `Invalid pointer operation / Access violation` | ✅ 已修复 |
| 156 | `OmniSync.dpr`, `src/forms/uMainForm.pas` | 首次启动仍在主窗体出现前同步导语言包、刷新运行态和探测后台服务，外部机器上会表现成“程序启动后很久才看到主界面” | ✅ 已修复 |
| 157 | `src/core/uTaskManager.pas`, `src/core/uSyncthingAPI.pas`, `src/core/uSyncthingProcess.pas`, `src/forms/uSettingsForm.pas`, `tests/TestAgentIPC_Smoke.dpr` | 用户已经手工安装并运行 Syncthing，且设置了 `Syncthing.Path`/目录后，程序仍可能忽略该配置，继续按托管路径探测，并误报“没有运行 syncthing” | ✅ 已修复 |

### 高 (P1) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 158 | `src/forms/uMainForm.pas` | 同步过程中每次任务状态刷新都整块重建本地任务列表，导致 UI 闪烁、鼠标光标跟着反复闪烁 | ✅ 已修复 |
| 159 | `src/forms/uMainForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini` | 实时同步日志把具体文件名洗成 `...`，同时 `功能介绍` 页卡片过窄导致说明文字溢出，用户既看不清同步对象，也看不清功能介绍 | ✅ 已修复 |
| 160 | `src/core/uTaskManager.pas`, `src/core/uSyncEngine.pas` | 虽然实时任务已经先启 watcher，但每个任务仍会立刻并发跑一轮后台补偿全量扫描，并预载大量 `file_states`，拆成 Agent 后峰值内存依然偏高 | ✅ 已修复 |

### 修复详情

#### #155 Agent 启动阶段仍会抢先恢复任务，导致启动期/关闭期继续踩运行态生命周期边界 (2026-04-09)
- **问题**:
  - Agent 进程刚启动时，部分路径仍会提前创建 `TTaskManager`
  - 这会顺手带出本地任务恢复与运行态读取
  - 当 UI/Agent 关闭顺序、IPC 探测或重建时序叠在一起时，就容易把旧运行态拖进新生命周期，留下 `Invalid pointer operation / Access violation`
- **修复**:
  - `uAgentHost.pas` 收口为真正的“被动懒附着”模式
  - 在收到真正的 Agent 命令前，不再自动恢复本地实时任务，也不再抢先 warmup Syncthing
  - `uMainForm.pas` 也同步移除了会在首屏初始化里顺手刷新运行态的路径
- **结果**: Agent 现在更接近纯后台 authority，而不是“启动就先把旧运行态全拖起来”；`TestAgentIPC_Smoke.dpr` 已继续通过

#### #156 首屏出现前仍串了语言导入与运行态刷新，导致“第一次启动卡很久才见到窗口” (2026-04-09)
- **问题**:
  - 启动主窗体前还在同步导入语言包
  - `FormCreate` 里又会顺手触发运行态刷新、任务页刷新与 Agent/Syncthing 探测
  - 对外部分发机器尤其明显，看起来就像程序没起来
- **修复**:
  - `OmniSync.dpr` 不再在 `CreateForm` 之前执行同步 `ImportLanguageFiles`
  - `uMainForm.pas` 里的首屏本地化初始化改成“先上界面，再异步刷新后台状态”
  - 首屏阶段只保留轻量占位状态，Agent 连接与任务页刷新放到后续异步路径
- **结果**: 主界面会更早出现，后台连接与状态刷新改到首屏之后继续跑

#### #157 用户显式配置了外部 Syncthing，但运行时仍可能忽略该实例并误报未运行 (2026-04-09)
- **问题**:
  - `Syncthing.Path` / `Syncthing.ConfigPath` / `Syncthing.BaseURL` 之前没有在所有运行态入口里真正一致生效
  - 一旦机器上已有独立 Syncthing，程序仍可能继续按托管配置探测
  - 就算用户手工指定了目录，也可能因为进程路径比对过严、API key/BaseURL 未采纳而挂接失败
- **修复**:
  - `uTaskManager.pas` 在创建时就正式读取并应用三项 Syncthing 配置
  - `uSyncthingAPI.pas` 已从候选 `config.xml` 自动采纳 API key 与 GUI/BaseURL
  - `uSyncthingProcess.pas` 放宽了“已有运行实例”的回退判定
  - `uSettingsForm.pas` 读取本机设备 ID 时不再构造假的遮罩地址
- **结果**: 外部已运行的 Syncthing 现在可以按用户配置真正挂接，而不是继续被托管路径覆盖

#### #158 本地任务列表按整页重建，实时同步期间 UI 闪烁明显 (2026-04-09)
- **问题**:
  - 同步状态或进度一变，主界面就会 `Clear + rebuild` 整块本地任务列表
  - FMX 在这种高频重建下会触发布局重排与鼠标光标闪烁
- **修复**:
  - `uMainForm.pas` 改成按 `taskId` 原位更新现有任务控件
  - 只有真正新增/删除任务时才调整列表结构
- **结果**: 同步过程中列表稳定很多，鼠标闪烁问题显著下降

#### #159 日志不显示具体文件名，功能介绍卡片文字溢出 (2026-04-09)
- **问题**:
  - 实时同步日志为了统一摘要，误把具体文件名替成了 `...`
  - 功能介绍页卡片宽度偏保守，长文本会直接顶出卡片边界
- **修复**:
  - `uMainForm.pas` 恢复 `SyncEngine.RealtimeFileAdded/Modified/Deleted` 的具体文件名显示
  - 同时放宽 `功能介绍` 页卡片与文本布局宽度
- **结果**: 日志重新具备可读性，介绍卡片也不再出现明显溢出

#### #160 实时任务补偿扫描并发启动，Agent 峰值内存仍被大目录全量扫描拉高 (2026-04-09)
- **问题**:
  - 当前实时任务流程是“先启动 watcher，再跑后台补偿扫描”
  - 这条思路本身没错，但多个实时任务会同时进入 `ExecuteThrottled`
  - 每个扫描又可能预载一大批 `file_states` 到内存，导致 Agent 峰值工作集仍然偏高
- **修复**:
  - `uTaskManager.pas` 现在会把实时任务的启动补偿扫描串行化，并增加短暂延后，优先让 watcher 先接管实时变更
  - `uSyncEngine.pas` 为节流背景扫描引入更低的 `file_states` 预载上限，超过阈值时直接跳过预载，优先保内存
- **结果**: 背景补偿扫描仍然保留，但不再多任务同时把目录快照和 DB 状态图一起堆上来；这为下一步接入 `USN Journal / tombstone / overflow fallback` 继续降扫描打下了第一层基础


## v1.1.1-dev named-pipe handler 异常兜底与 viewer 错误透传收尾 (2026-04-05)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 153 | `src/core/uNamedPipeJsonTransport.pas`, `Tests/TestNamedPipeJsonTransport.pas`, `Tests/OmniSyncTests.dpr` | 共享 named-pipe server 当前虽然已补过重连窗口重试，但 request handler 一旦抛异常，server 仍可能直接断在处理线程里，client 侧看到的是空响应或后续请求失联；底层 transport 还缺正式“异常 -> JSON error response”合同 | ✅ 已修复 |
| 154 | `src/forms/uScreenViewerForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini`, `src/core/uLanguageImporter.pas`, `Tests/TestAgentIPC.pas` | viewer 已优先切到 `ScreenAgent` 托管链路，但当 agent 侧启动失败且本地没有 fallback API 时，窗体最终仍统一报成 `APINotInitialized`，把真正的 `ScreenAgent` 启动错误掩盖掉；即使存在 fallback，也缺少明确“agent 失败后已回退本地 runtime”的用户可见日志 | ✅ 已修复 |

### 修复详情

#### #153 named-pipe handler 抛异常时会留下空响应，并可能打断后续 server 循环 (2026-04-05)
- **问题**:
  - `uNamedPipeJsonTransport.pas` 之前虽然已经补了 client 侧重连窗口重试
  - 但 server 侧仍默认假设 request handler 成功返回
  - 只要 handler 内部抛异常，这条请求就会直接断在 server 线程里
  - client 侧收到的要么是空响应，要么是后续请求无法继续处理的假象
- **修复**:
  - `uNamedPipeJsonTransport.pas` 现已引入基于 `uOmniIPC` 的统一错误响应构造
  - 每条请求的 handler 调用都被包进异常保护，若抛异常则稳定返回 JSON error response
  - server loop 外层也补了额外兜底，避免单条请求异常直接把整个服务循环打穿
  - `Tests/TestNamedPipeJsonTransport.pas` 新增 round-trip 与 handler-exception 两条回归，并接入 `Tests/OmniSyncTests.dpr`
- **结果**: 共享 named-pipe transport 现在已具备正式的“异常可见化”合同；本轮重新验证 `TestNamedPipeJsonTransport = 2/2`，且组合回归 `55/55` 继续通过

#### #154 viewer 在无本地 fallback 时会把 `ScreenAgent` 原始启动错误掩盖成 `APINotInitialized` (2026-04-05)
- **问题**:
  - `uScreenViewerForm.pas` 已优先使用 `ScreenAgent` 托管的 viewer start/status/frame IPC
  - 但当 `ConnectToDeviceViaScreenAgent` 失败后，后续路径仍会落回通用“本地 API 未就绪”分支
  - 如果当前根本没有可用的本地 fallback API，用户最终看到的会是 `APINotInitialized`
  - 这样真正有价值的 `ScreenAgent` 失败原因就被掩盖了；而在存在 fallback 的情况下，用户也看不到“agent 已失败、当前已转回本地 runtime”的明确信号
- **修复**:
  - `uScreenViewerForm.pas` 新增 `PresentViewerConnectError`
  - `ConnectToDeviceViaScreenAgent` 现在会保留 `ScreenAgent` 原始失败信息到 `FAgentLastError`
  - `ConnectToDevice` 在没有本地 fallback API 时会优先展示这条 agent 错误，而不再统一改写成 `APINotInitialized`
  - 若本地 fallback API 可用，则会写入 `ScreenAgentViewerStartFailedFallbackFmt` 日志后继续回退到本地 runtime
  - `langs/en-US.ini` / `langs/zh-CN.ini` 已补对应文案，`uLanguageImporter.pas` 也把 `LANG_IMPORT_VERSION` 升到 `2.5`
- **结果**: viewer 现在能更准确地向用户暴露“到底是 `ScreenAgent` 启动失败，还是仅仅回退到了本地 runtime”；本轮重新验证 `TestAgentIPC = 12/12`、组合回归 `55/55` 与 `TestAgentIPC_Smoke.dpr = PASS`

## v1.1.1-dev 分享窗体 `TSyncthingAPI` 所有权继续收口 (2026-04-05)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 152 | `src/forms/uScreenShareForm.pas`, `Tests/TestUIForms.pas` | 分享窗体当前仍运行在主 UI 进程里，但 `SetSyncthingAPI` 直接借用主窗体传入的 `TSyncthingAPI`；如果主窗体本地 API 先重连、替换或进入关闭流程，分享窗体后续刷新设备、开始本地广播或打开 viewer 时仍可能踩到外部实例寿命边界 | ✅ 已修复 |

### 修复详情

#### #152 分享窗体直接借用主窗体 `TSyncthingAPI`，关闭顺序与重连路径下会留下悬空借用风险 (2026-04-05)
- **问题**:
  - `uScreenShareForm.pas` 的 `SetSyncthingAPI` 之前只是把外部 `TSyncthingAPI` 指针直接存进 `FSyncthingAPI`
  - 该窗体随后又会用它做 `RefreshConnectedDevices`、本地 broadcaster 创建与 viewer 打开前的 relay/address 判定
  - 只要主窗体那份本地 API 先重连、替换，或进入关闭流程，分享窗体后续路径就仍可能踩到外部实例寿命边界
- **修复**:
  - `uScreenShareForm.pas` 新增 `ReplaceSyncthingAPI` 与等价配置判定
  - `SetSyncthingAPI` 现会克隆 `BaseURL / ApiKey / ConfigPath / MaxRetries / RetryDelayMs` 到分享窗体自持的本地 `TSyncthingAPI`
  - `RefreshConnectedDevices`、`BtnStartStopClick` 与 `BtnConnectClick` 现在都会先确保这份本地 API 已连接，再继续设备探测、广播或观看建链
  - 为避免在本地 broadcaster 仍在运行时误替换 runtime 正在使用的 API，当前若已持有等价配置，或本地 broadcaster 仍活着，则不会强行替换
  - `Tests/TestUIForms.pas` 新增 `Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration`，锁定“分享窗体持有自己的配置快照，而不会跟随外部实例后续变更漂移”
- **结果**: 分享窗体现在已不再依赖主窗体传入 API 的寿命；在 broadcaster/viewer 运行时仍暂留主 UI 的过渡阶段，关闭顺序与重连路径下的悬空借用风险已继续下降。本轮重新验证 `TestUIForms = 39/39`、`TestUIForms + TestAgentIPC = 46/46`

## v1.1.1-dev viewer `TSyncthingAPI` 所有权继续收口 (2026-04-05)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 151 | `src/forms/uScreenViewerForm.pas`, `Tests/TestUIForms.pas` | viewer 当前仍运行在主 UI 进程里，但 `SetSyncthingAPI` 直接借用外部传入的 `TSyncthingAPI`；一旦主窗体/分享窗体先释放或替换该实例，viewer 后续连接或析构就会落到悬空引用或双重释放风险 | ✅ 已修复 |

### 修复详情

#### #151 viewer 直接借用外部 `TSyncthingAPI`，关闭顺序下会留下悬空引用/双重释放风险 (2026-04-05)
- **问题**:
  - `uScreenViewerForm.pas` 的 `SetSyncthingAPI` 之前只是把外部 `TSyncthingAPI` 指针直接存进 `FSyncthingAPI`
  - 当前 viewer 仍暂留在主 UI，常见调用方又正是 `uMainForm.pas` / `uScreenShareForm.pas` 这类会独立析构或切换自己 API 实例的对象
  - 这样一来，只要外部先释放或替换传入 API，viewer 后续 `ConnectToDevice`、`FormDestroy` 或新建 `TSyncScreenShare` 时，就可能命中悬空借用，甚至形成双重释放
- **修复**:
  - `uScreenViewerForm.pas` 新增 `ReplaceSyncthingAPI`
  - `SetSyncthingAPI` 现会克隆 `BaseURL / ApiKey / ConfigPath / MaxRetries / RetryDelayMs` 到 viewer 自持的本地 `TSyncthingAPI`
  - `FormDestroy` 现会释放这份本地 `FSyncthingAPI`；`ConnectToDevice` 也会先确保本地 API 已连接，再继续 viewer 建链
  - `Tests/TestUIForms.pas` 新增 `Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration`，锁定“viewer 持有自己的配置快照，而不会跟随外部实例后续变更漂移”
- **结果**: viewer 现在已不再依赖主窗体/分享窗体传入 API 的寿命；在 viewer 运行时仍暂留主 UI 的过渡阶段，关闭顺序下的悬空引用与双重释放风险已继续下降。本轮重新验证 `TestUIForms = 38/38`、`TestUIForms + TestAgentIPC = 45/45`

## v1.1.1-dev viewer 日志桥关闭期生命周期收口 (2026-04-05)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 150 | `src/forms/uScreenShareForm.pas`, `Tests/TestUIForms.pas` | viewer 窗体由 `Application` 持有、可独立于分享窗体继续存在，但 `OnExternalLog` 仍直接指向 `TScreenShareForm.HandleScreenShareLog`；如果分享窗体先析构，viewer 后续日志就可能打到已释放对象，形成关闭期悬空方法指针风险 | ✅ 已修复 |

### 修复详情

#### #150 分享窗体先关闭时，viewer 仍可能把日志回调到已释放对象 (2026-04-05)
- **问题**:
  - `uScreenShareForm.pas` 通过 `TScreenViewerForm.Create(Application)` 拉起 viewer
  - 这意味着 viewer 可以在分享窗体关闭后继续存活
  - 但创建时又会把 `ViewerForm.OnExternalLog` 直接指向 `TScreenShareForm.HandleScreenShareLog`
  - 一旦分享窗体先析构、viewer 后续再产生日志，就会留下关闭期悬空方法指针风险
- **修复**:
  - `uScreenShareForm.pas` 现已新增 viewer 跟踪表
  - 创建 viewer 时会注册 `FreeNotification`，viewer 自己关闭时自动从跟踪表移除
  - 分享窗体析构时会逐个清空这些 viewer 的 `OnExternalLog`，并拆掉对应 `FreeNotification`
  - `Tests/TestUIForms.pas` 新增 `Test_ScreenShareForm_Destroy_DetachesViewerLogBridge`，锁定这条关闭期约束
- **结果**: viewer 仍可维持当前“独立于分享窗体存在”的交互，但日志桥已经不会在分享窗体析构后继续指向失效对象；本轮重新验证 `TestUIForms = 37/37`、`TestUIForms + TestAgentIPC = 44/44`

## v1.1.1-dev ScreenAgent 失联收口与 IPC 重连补强 (2026-04-05)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 148 | `src/core/uAgentSupervisor.pas`, `src/forms/uScreenShareForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini`, `Tests/TestAgentIPC.pas` | 当 `ScreenAgent` 代理托管广播过程中异常退出时，分享屏幕窗体仍会沿旧轮询路径继续查状态/事件；结果是 UI 可能为了“继续拿状态”又把后台进程悄悄重新拉起，用户看到的是一段已经换过 runtime 的假连续广播状态 | ✅ 已修复 |
| 149 | `src/core/uNamedPipeJsonTransport.pas`, `Tests/TestAgentIPC.pas` | 命名管道 client 只 `WaitNamedPipe` 一次；server 每处理完一条请求都会销毁旧实例再建新实例，两次请求间的极短窗口会直接抛 `System Error. Code: 2`，导致组合回归与快节奏 IPC 偶发误报“系统找不到指定的文件” | ✅ 已修复 |

### 修复详情

#### #148 `ScreenAgent` 中途失联时，分享屏幕窗体可能被轮询路径悄悄重新拉起后台进程 (2026-04-05)
- **问题**:
  - `uScreenShareForm.pas` 在 agent-managed 广播中会持续轮询 `screen.events.poll` 与 `screen.broadcast.get-status`
  - 之前事件轮询走的是 `TryPollScreenEvents`
  - 而它内部会 `EnsureScreenAgentRunning`
  - 结果是一旦 `ScreenAgent` 在广播过程中异常退出，UI 后续一次“只是继续看事件/状态”的轮询就可能把后台进程重新拉起，掩盖真正的失联事实
- **修复**:
  - `uAgentSupervisor.pas` 新增 `TryPollScreenEventsIfRunning`
  - `uScreenShareForm.pas` 的事件轮询与状态定时器改为只探测仍然存活的后台实例；若广播过程中的 `ScreenAgent` 已不可用，则走 `HandleScreenAgentUnavailable`
  - `uScreenShareForm.pas` 现会清空 `FLastScreenAgentEventSequence`、退出分享态、关闭状态轮询定时器，并写入 `ScreenAgentUnavailable` / `ScreenAgentUnavailableFmt`
  - `langs/en-US.ini` / `langs/zh-CN.ini` 已补对应本地化文案
  - `Tests/TestAgentIPC.pas` 新增 `ScreenAgentLazyEventPollDoesNotAutoStartProcess`，锁定 lazy event poll 不会偷拉起后台进程
- **结果**: agent-managed 广播现在会把“后台进程真的消失了”明确暴露成一条正式状态，而不是被轮询路径悄悄掩盖；定向回归已更新为 `TestAgentIPC = 7/7`、`TestUIForms + TestAgentIPC = 43/43`

#### #149 named-pipe server 在两次请求间重建实例时，client 会误报“找不到指定的文件” (2026-04-05)
- **问题**:
  - `uNamedPipeJsonTransport.pas` 的 client 侧 `Call` 之前只执行一次 `WaitNamedPipe`
  - 但当前 server 实现是“处理一条请求 -> 关闭当前实例 -> 再创建下一实例”
  - 在这段极短的实例重建窗口里，Windows 会直接返回 `ERROR_FILE_NOT_FOUND (2)`，而不是帮忙等待到下一实例出现
  - 因而 `TestUIForms + TestAgentIPC` 这种组合回归里，会偶发把正常 IPC 链路误报成“系统找不到指定的文件”
- **修复**:
  - `uNamedPipeJsonTransport.pas` 的 client 侧 `Call` 现已改为在总超时窗口内循环重试
  - 对 `ERROR_FILE_NOT_FOUND / ERROR_PIPE_BUSY / ERROR_SEM_TIMEOUT` 采用短间隔等待，而不是第一次失败就立刻向上抛异常
  - 这样即使 server 正处于“上一实例刚关、下一实例尚未创建”的瞬间，快节奏调用也能自然跨过去
- **结果**: 共享 named-pipe IPC 现在对 server 实例短窗口切换更稳，组合回归已恢复稳定通过；本轮重新验证 `TestAgentIPC = 7/7`、`TestUIForms + TestAgentIPC = 43/43`

## v1.1.1-dev ScreenAgent 按需启动继续收口 (2026-04-05)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 147 | `src/core/uAgentSupervisor.pas`, `src/forms/uScreenShareForm.pas`, `src/forms/uMainForm.pas`, `Tests/TestAgentIPC.pas` | 虽然 `ScreenAgent` 已能接管 broadcaster，但主界面一打开分享屏幕窗体就会先查广播状态并顺手拉起 `OmniSync.ScreenAgent.exe`；这让“按需启动”实际上退化成“只要打开窗体就常驻” | ✅ 已修复 |

### 修复详情

#### #147 打开分享屏幕窗体会提前拉起 `ScreenAgent`，偏离按需启动目标 (2026-04-05)
- **问题**:
  - `uScreenShareForm.pas` 打开后会执行 `RefreshFromScreenAgentStatus`
  - 该路径原先直接调用 `TryGetScreenBroadcastStatus`
  - 而 `TryGetScreenBroadcastStatus` 内部会 `EnsureScreenAgentRunning`
  - 结果是用户只是打开分享屏幕窗体看设备列表，`OmniSync.ScreenAgent.exe` 也会被提前拉起
- **修复**:
  - `uAgentSupervisor.pas` 新增 `TryGetScreenBroadcastStatusIfRunning`
  - `uScreenShareForm.pas` 改为在初始化/刷新时只探测“已运行实例”的广播状态，不再为了读状态自动启动后台进程
  - `uMainForm.pas` 打开分享屏幕窗体时也不再先调用 `EnsureScreenAgentServiceReady`，而只初始化 supervisor；真正开始广播时仍沿用现有 `screen.broadcast.start` 懒启动路径
  - `Tests/TestAgentIPC.pas` 新增 `ScreenAgentLazyStatusQueryDoesNotAutoStartProcess`，锁定这个 lazy 行为
- **结果**: `ScreenAgent` 更接近真正的“开始分享时才启动”；如果后台实例已经存在，分享屏幕窗体仍会恢复它的广播状态。定向回归已更新为 `TestAgentIPC = 6/6`、`TestUIForms + TestAgentIPC = 42/42`

## v1.1.1-dev `TestUIForms` 本地化断言稳定化 (2026-04-05)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 146 | `Tests/TestUIForms.pas` | `uMainForm` 新增的 `ui-mock` 回归把按钮标题与任务概览片段写死成英文；当前主界面实际已走语言包/中文 fallback，导致测试把正常的本地化输出误判成功能回退 | ✅ 已修复 |

### 修复详情

#### #146 `TestUIForms` 把本地化输出误判成主界面回归 (2026-04-05)
- **问题**:
  - `Test_MainForm_LocalTaskListItem_BuildsFiveButtons`
  - `Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption`
  - `Test_MainForm_BuildLocalTaskOverviewText_PrefersActiveRealtimeTask`
  - 以上 3 个 `uMainForm` `ui-mock` 用例直接断言 `Source / Target / Start / Pause / Total 2 / Running 1`
  - 但产品代码已经统一走语言包或中文 fallback，因此在当前测试环境下会得到本地化字符串，测试随即误报失败
- **修复**:
  - `Tests/TestUIForms.pas` 新增语言包读取 helper，直接从 `langs/en-US.ini` / `langs/zh-CN.ini` 加载已知键值
  - 相关断言改为“匹配任一已知本地化结果”，并对格式化摘要文本使用语言包模板而不是测试源码中的硬编码文案
  - 同时避免在测试单元里继续嵌入非 ASCII fallback 文本，绕开单元文件编码差异导致的额外误判
- **结果**: `TestUIForms` 对 `uMainForm` 这组 `ui-mock` 断言已恢复为语言无关约束；`TestUIForms = 36/36`、`TestUIForms + TestAgentIPC = 41/41` 通过，后续同类 UI 回归可继续沿用这一模式

## v1.1.1-dev ScreenAgent 状态同步与 viewer 日志聚合继续收口 (2026-04-05)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 145 | `src/forms/uScreenShareForm.pas`, `src/forms/uScreenViewerForm.pas`, `Tests/TestUIForms.pas` | 前一轮虽然已把 broadcaster 交给 `ScreenAgent` 托管，但分享屏幕窗体仍没有真正消费 `screen.events.poll` / 最新广播状态；同时 viewer 侧日志仍停在本地空处理，主界面 `屏幕共享` 分类页只能看到 broadcaster 一侧链路，导致“日志聚合已接通”仍差最后一截 | ✅ 已修复 |

### 修复详情

#### #145 ScreenAgent 状态没有真正回灌到 UI，viewer 日志也没有回流到主界面 (2026-04-05)
- **问题**:
  - `uScreenShareForm.pas` 里上一轮已经声明了 `PollScreenAgentEvents / ApplyScreenAgentStatusToControls / RefreshFromScreenAgentStatus`
  - 但这些方法还没有正式落地，导致 `ScreenAgent` 虽然能维护广播状态和事件，分享屏幕窗体却不会真正消费它们
  - 同时 `uScreenViewerForm.pas` 的 `HandleLog` 仍是空实现；用户从分享窗体打开 viewer 后，观看端 `TSyncScreenShare` 的日志不会再回到 `ScreenShareForm -> MainForm` 聚合链
- **修复**:
  - `uScreenShareForm.pas` 已补齐 `screen.broadcast.get-status` 与 `screen.events.poll` 的轮询消费，并把广播端 FPS/码率、捕获源、音频/光标开关重新回填到本地窗体和浮动工具条
  - 新增 `FApplyingScreenAgentState` 作为静默回填护栏，避免在 UI 应用远端状态时又触发 `ComboSource`、帧率/画质滑杆、工具栏光标开关反向重复发 IPC
  - `uScreenViewerForm.pas` 已新增对外日志回调；`uScreenShareForm.pas` 创建 viewer 时会把这条日志回调重新接回 `HandleScreenShareLog`
  - `Tests/TestUIForms.pas` 新增 `Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog`，锁定 viewer 最小日志回流约束
- **结果**: `ScreenAgent` 的广播状态与事件现在不再只是“后台进程内部维护”；分享屏幕窗体已经会正式消费它们，viewer 侧日志也开始重新进入主界面 `屏幕共享` 聚合链。剩余重点已更集中到 viewer runtime 真正外移与真实双机验收，而不是“日志还回不来”

## v1.1.1-dev Agent / ScreenAgent authority 继续收口 (2026-04-04)

### 高 (P1) — 7 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 138 | `src/forms/uMainForm.pas`, `src/core/uOmniIPC.pas`, `src/core/uAgentSupervisor.pas`, `src/agents/uAgentHost.pas` | 主界面虽已有 Agent 读链路，但本机/远程任务 CRUD、启停、导入、设备增删与 Syncthing warmup 仍大面积直接写本地 `TTaskManager`，三进程迁移继续卡在“只能读不能写” | ✅ 已修复 |
| 139 | `src/agents/uAgentHost.pas` | 第二批 Agent 写命令初版漏引 `TLocalTaskData` / `TRemoteTaskData` 所在单元，且 JSON 解析函数没有把 `Result` 置回 `True`；测试工程又不会编到 Agent Host，导致问题被隐藏 | ✅ 已修复 |
| 140 | `src/forms/uDeviceManagerForm.pas`, `Tests/TestUIForms.pas` | 设备管理窗体直接借用外部 `TObjectList<TSTDevice>`；调用方释放快照后，窗体继续读取会留下悬空设备对象风险 | ✅ 已修复 |
| 141 | `src/forms/uMainForm.pas`, `src/core/uOmniIPC.pas`, `src/core/uAgentSupervisor.pas`, `src/agents/uAgentHost.pas`, `tests/TestAgentIPC.pas` | 三进程迁移后 Agent 虽已覆盖本机/远程任务写命令，但云任务仍只有只读快照，没有正式 `add/update` 写路径，导致 “Agent 独占全部任务 authority” 仍差一段 | ✅ 已修复 |
| 142 | `src/forms/uMainForm.pas` | 主界面剩余设备/屏幕共享/代理路径仍借 `FTaskManager.SyncthingAPI`，UI 进程职责没有真正继续收窄 | ✅ 已修复 |
| 143 | `src/forms/uMainForm.pas` | Agent authority 已切稳后，主窗体里仍残留一批未接线的 `TTaskManager` 字段/初始化/事件处理器与本地日志兼容代码；这些死代码会持续制造“UI 里还有第二份 runtime”的错觉，也让资源释放路径更难收口 | ✅ 已修复 |
| 144 | `src/forms/uScreenShareForm.pas`, `src/core/uOmniIPC.pas`, `src/core/uAgentSupervisor.pas`, `src/agents/uScreenAgentHost.pas`, `tests/TestAgentIPC.pas`, `tests/TestAgentIPC_Smoke.dpr` | `ScreenAgent` 虽然已经能被拉起并响应 `sys.ping / sys.get-info / sys.stop`，但真正的“分享屏幕”广播 runtime 仍完整跑在 UI 进程里；结果是第三进程还只是占位骨架，屏幕采集/编码/桥接重负载并未真正迁走 | ✅ 已修复 |

### 修复详情

#### #138 主界面常规任务/设备流仍直接写本地 `TTaskManager`，Agent 只能读不能写 (2026-04-04)
- **问题**:
  - `uMainForm.pas` 前一轮虽然能通过 Agent 读快照
  - 但本机同步任务创建/编辑/启停/删除、远程同步创建/导入/启停/删除、设备增删与启动期 warmup 仍主要直接写本地 runtime
  - 这让“三进程里 Agent 独占任务/设备写入”无法真正成立
- **修复**:
  - `uOmniIPC.pas` 新增 `agent.task.add-local / update-local / add-remote / update-remote / start / stop / delete`、`agent.device.add / remove`、`agent.syncthing.warmup`
  - `uAgentHost.pas` / `uAgentSupervisor.pas` 接上对应命令与结构化调用
  - `uMainForm.pas` 把常规任务/设备写路径统一改为“优先 Agent，失败时才回退本地 runtime”，并在写成功后失效 Agent 快照缓存
- **结果**: 主界面常规同步/设备交互现已具备正式 Agent 写路径；后续收尾已从“补写命令”转向“删主窗体残片 + 收最后一段 ScreenAgent runtime”

#### #138 补充：屏幕共享/代理拉起本地 runtime 时，会顺手恢复持久化本机任务 (2026-04-04)
- **问题**:
  - 在 `uMainForm.pas` 里，只要为了屏幕共享或代理调用 `InitializeTaskManager`
  - 就会无条件执行 `RestorePersistedLocalTasks`
  - 这意味着主 UI 明明只是想拿一个本地 `TSyncthingAPI`，却会顺手重新变回“本机任务执行者”
- **修复**:
  - `EnsureTaskManagerReady` 改为区分“轻量 runtime”与“任务 fallback runtime”
  - 主进程为了屏幕共享/代理创建本地 `TTaskManager` 时，不再自动恢复本机任务
  - 只有 Agent 真不可用且 UI 明确需要回退到本地任务流时，才会显式恢复持久化任务
- **结果**: 主进程残留的本地 runtime 现在更接近“兼容层”而不是第二个任务真相源；常规 UI 状态与任务流也不会因为打开屏幕共享又退回旧架构

#### #139 Agent Host 第二批写命令未真正编译过，且 payload 解析永远失败 (2026-04-04)
- **问题**:
  - `uAgentHost.pas` 新增 `ParseLocalTaskData / ParseRemoteTaskData` 时漏引 `uNewLocalTaskForm` / `uNewRemoteTaskForm`
  - 三个解析函数也没有在成功路径返回 `True`
  - 由于 `tests\build_tests.bat` 不会编到 `OmniSync.Agent.dpr`，该问题最初没有暴露
- **修复**:
  - 补齐 DTO 所在单元引用
  - 解析函数改为 `Default(...)` 初始化并在成功路径显式 `Result := True`
  - 用 `dcc64 OmniSync.Agent.dpr` 与 `TestAgentIPC` 补回真实编译/运行验证
- **结果**: Agent 第二批写命令现已真正可编译、可执行，不再停留在“测试工程没编到所以看不见错误”的状态

#### #140 设备管理窗体借用外部快照列表，存在悬空设备对象风险 (2026-04-04)
- **问题**:
  - `TDeviceManagerForm.LoadDevices` 直接把外部 `TObjectList<TSTDevice>` 赋给 `FDevices`
  - 新的 Agent 读链路下，调用方常常会在传入后立即释放快照
  - 窗体继续访问列表时会落到已释放对象
- **修复**:
  - `uDeviceManagerForm.pas` 新增内部克隆函数与析构释放逻辑
  - `LoadDevices` 现在会克隆传入设备并自持 `FDevices`
  - `Tests/TestUIForms.pas` 的设备列表渲染测试改为在 `LoadDevices` 后立即释放来源列表，锁定这个所有权约束
- **结果**: 设备管理窗体不再依赖外部快照寿命；Agent 快照读取与 UI 弹窗之间的对象边界更稳定

#### #141 云任务仍缺正式 Agent 写路径，任务 authority 没有完全收口到 Agent (2026-04-04)
- **问题**:
  - Agent 前一轮已经能提供 `agent.task.list-cloud`
  - 但还没有 `agent.task.add-cloud / update-cloud`
  - 这意味着三类任务里只有 `local / remote` 真正完成了写命令迁移，`cloud` 仍存在 authority 缺口
- **修复**:
  - `uOmniIPC.pas` 新增 `agent.task.add-cloud / update-cloud`
  - `uAgentHost.pas` / `uAgentSupervisor.pas` 补齐 `TCloudTaskData` 的 payload build/parse、回包 DTO 与结构化调用
  - `Tests/TestAgentIPC.pas` 新增 `AgentSupportsCloudTaskWriteCommands`，覆盖 `add-cloud -> update-cloud -> delete cloud task`
- **结果**: Agent 现在已经对 `local / remote / cloud` 三类任务都具备完整读写 authority；后续即使主界面重新露出云任务入口，也不会再被迫回退到本地 `TTaskManager`

#### #142 主界面剩余设备/屏幕共享/代理路径仍借 `FTaskManager.SyncthingAPI`，UI 进程职责没有真正继续收窄 (2026-04-04)
- **问题**:
  - 即使常规任务与设备写路径已经迁到 Agent
  - `uMainForm.pas` 里屏幕共享入口、远程代理 runtime、设备快照、本机设备 ID、后台设备状态刷新等路径
  - 仍在直接借 `FTaskManager.SyncthingAPI` / `GetSyncthingDeviceSnapshot`
  - 这会让 UI 进程为了非任务场景继续握住一份“半个本地任务 runtime”
- **修复**:
  - `uMainForm.pas` 新增独立 `FLocalSyncthingAPI: TSyncthingAPI`
  - 将本地设备列表、设备增删 fallback、本机设备 ID、屏幕共享 `SetSyncthingAPI`、远程代理 runtime 与后台状态探测
    统一改到 `EnsureLocalSyncthingAPIReady / GetLocalSyncthingDeviceSnapshot / TryAddLocalSyncthingDevice / TryRemoveLocalSyncthingDevice`
  - `UpdateSelfStatus / UpdateStatusBar / CheckSyncthingStatus` 也改为在没有 `FTaskManager` 时仍可用本地轻量 API 更新服务与设备状态
- **结果**: 主 UI 现在已不再为了屏幕共享、代理和设备状态去依赖 `FTaskManager.SyncthingAPI`；这也把主窗体里最后一批 `TTaskManager` 残片彻底推向了可删除状态

#### #143 主窗体残留 `TTaskManager` 死代码未删，继续拖慢三进程收口与释放路径 (2026-04-04)
- **问题**:
  - 在 Agent authority 已经接住常规任务/设备写入后，`uMainForm.pas` 里仍残留 `FTaskManager`、任务恢复标志、初始化/事件处理器，以及本地任务日志去重辅助函数等未接线代码
  - 它们虽然已不再驱动主流程，但会继续制造“UI 里还有第二份任务真相源”的理解噪声
  - `RefreshDeviceCards` 里一处 `Devices.Free` 还被旧条件卡住，混合路径下存在列表泄漏风险
- **修复**:
  - `uMainForm.pas` 已正式删除 `FTaskManager`、`FTaskManagerTasksRestored`、`InitializeTaskManager`、`EnsureTaskManagerReady`、`HandleTaskAdded / Removed / Updated / Log`
  - 同时移除本地任务日志 dedupe 残片：`FLocalTaskLogState`、`ShouldRefreshForTaskLog`、`BuildLocalTaskLogSignature`、`MaybeLogLocalTaskSummary`
  - `RefreshDeviceCards` 的设备快照释放改为无条件 `Devices.Free`
- **结果**: 主窗体中最后一批 `TTaskManager` 兼容残片现已删除；UI 进程职责继续收窄，资源释放路径也不再被旧条件分支拖住

#### #144 `ScreenAgent` 仍只是最小壳层，屏幕共享广播重负载没有真正迁走 (2026-04-04)
- **问题**:
  - 前一轮 `OmniSync.ScreenAgent.exe` 已能被拉起并响应 `sys.ping / sys.get-info / sys.stop`
  - 但 `uScreenShareForm.pas` 点击“开始分享”时，真正的 broadcaster `TSyncScreenShare` 仍完整在主 UI 进程里创建、采集、编码和建链
  - 这让第三进程虽然存在，却还没有开始承接屏幕共享真正的 runtime 负载
- **修复**:
  - `uOmniIPC.pas` / `uAgentSupervisor.pas` / `uScreenAgentHost.pas` 新增
    `screen.broadcast.start / stop / get-status / update-settings`
  - `uScreenAgentHost.pas` 现在已经能在后台进程中持有本地 `TSyncthingAPI` 与 broadcaster `TSyncScreenShare`，并维护广播状态、设置更新与 FPS/码率摘要
  - `uScreenShareForm.pas` 开始分享时会优先把 broadcaster 交给 `ScreenAgent` 托管，同时保留本地 fallback 与 viewer 窗体，方便继续联调收尾
  - `uMainForm.pas` 释放顺序也已调整为先 free `FScreenShareForm` 再 free `FAgentSupervisor`，避免屏幕共享窗体析构期回调悬空 supervisor
  - `Tests/TestAgentIPC.pas` 与 `Tests/TestAgentIPC_Smoke.dpr` 已补 `screen.broadcast.get-status / update-settings` 契约覆盖
- **结果**: `ScreenAgent` 已开始正式接管“分享屏幕”的广播 runtime，而不再只是第三个占位进程；后续剩余重点已收敛到 viewer/runtime/log 聚合的最后一段迁移与真实双机验收

## v1.1.1-dev Agent 快照 DTO 与主界面读链路收口 (2026-04-03)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 136 | `src/core/uAgentSupervisor.pas` | Agent 监督器初版虽然能拿到 JSON 响应，但直接把 `payload` 借用为 response 内部对象；response 释放后，主界面继续解析时存在悬空 JSON 指针风险 | ✅ 已修复 |
| 137 | `src/forms/uMainForm.pas`, `src/core/uOmniIPC.pas`, `src/agents/uAgentHost.pas`, `src/core/uAgentSupervisor.pas` | 主界面仍只会从本地 `TTaskManager` 读取任务/设备/状态，三进程拆分后没有正式的 Agent 读路径，导致下一步无法安全去掉主进程 runtime | ✅ 已修复 |

### 修复详情

#### #136 Agent 监督器返回借用 payload，存在悬空 JSON 指针风险 (2026-04-03)
- **问题**:
  - `uAgentSupervisor.pas` 初版 `TryCallWithPayload` 直接返回 response 内部的 `payload`
  - 调用栈退出后 response 被释放，后续快照解析等价于在读悬空对象
- **修复**:
  - `TryCallWithPayload` 改为对 `payload` 做显式 `Clone`
  - 调用方统一持有独立 `TJSONObject` 生命周期
- **结果**: Agent 快照解析路径不再依赖 response 内部对象寿命，为主界面长期缓存任务/设备/服务快照提供了安全前提

#### #137 主界面没有正式 Agent 读路径，三进程拆分无法继续推进 (2026-04-03)
- **问题**:
  - 虽然 Agent 已能返回任务/设备/Syncthing 状态 JSON
  - 但 `uMainForm.pas` 仍只会直接读本地 `TTaskManager`
  - 这让三进程迁移停在“后台能回 JSON，但 UI 不会正式消费”
- **修复**:
  - `uOmniIPC.pas` / `uAgentHost.pas` 补 `agent.task.list-cloud`
  - `uAgentSupervisor.pas` 增加 `LocalTasks / RemoteTasks / CloudTasks / Devices / SyncthingStatus` 结构化快照接口
  - `uMainForm.pas` 增加 Agent 缓存，并把任务列表、机器列表、状态栏、状态面板、后台刷新等主读取点接到“优先本地 runtime，否则回退 Agent 快照”的双路径
- **结果**: 主界面现在已经具备正式的 Agent 读链路，下一步可以直接迁写命令并清理主进程内的旧 runtime

## v1.1.1-dev 三进程 Agent 底座与被动只读快照收口 (2026-04-03)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 134 | `src/core/uNamedPipeJsonTransport.pas`, `src/agents/uAgentHost.pas`, `src/agents/uScreenAgentHost.pas`, `OmniSync.Agent.dpr`, `OmniSync.ScreenAgent.dpr` | 三进程底座初版里，命名管道可见但兄弟进程接入被拒绝；同时 `sys.stop` 只回成功，后台进程不真正退出 | ✅ 已修复 |
| 135 | `src/agents/uAgentHost.pas` | 在主 UI 仍保留旧 `TTaskManager` 的阶段，如果 Agent 启动就自动恢复任务/预热 Syncthing，会形成双 runtime，带来双拉起与状态竞争风险 | ✅ 已修复 |

### 修复详情

#### #134 Agent IPC 管道可见但兄弟进程拒绝接入，且 `sys.stop` 不真正退出 (2026-04-03)
- **问题**:
  - `OmniSync.Agent.exe` 初版能创建命名管道，但同机兄弟进程 `CreateFile` 接入时报 `Access denied`
  - 同时 `sys.stop` 只返回成功，主循环并不会真正退出
- **修复**:
  - `uNamedPipeJsonTransport.pas` 改为显式线程类承载 server loop
  - 为 named pipe 显式设置本机宽松安全描述符，允许兄弟进程接入
  - `uAgentHost.pas` / `uScreenAgentHost.pas` 增加 `StopRequested`
  - `OmniSync.Agent.dpr` / `OmniSync.ScreenAgent.dpr` 主循环改为真正响应 `sys.stop`
- **结果**: `tests/TestAgentIPC_Smoke.dpr` 已能稳定完成 `sys.ping -> sys.get-info -> sys.stop -> 进程退出` 全链路验证，三进程底座不再停留在“仅可编译”

#### #135 混合阶段 Agent 与主 UI 同时持有任务 runtime，存在双拉起 Syncthing 风险 (2026-04-03)
- **问题**:
  - 在主 UI 仍直接持有 `TTaskManager` 的阶段，如果 Agent 一启动就自动 `RestorePersistedLocalTasks + WarmupSyncthing`
  - 会形成双 runtime，后续很容易演化成“双进程同时恢复任务 / 同时持有 Syncthing 生命周期”
- **修复**:
  - `uAgentHost.pas` 中 Agent 的 `TTaskManager` 改为“按请求懒创建、被动只读”
  - 当前只为 `agent.task.list-local`、`agent.task.list-remote`、`agent.device.list`、`agent.syncthing.get-status` 提供快照读取
  - 不再在启动期自动恢复任务或主动 warmup Syncthing
- **结果**: 三进程迁移可以先安全切主界面读取链路，再迁写命令与 runtime 所有权，不会在过渡阶段先引入更隐蔽的双持有问题

## v1.1.1-dev 主界面页签懒加载、i18n 与远程同步列表对齐收口 (2026-04-03)

### 高 (P1) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 130 | `src/forms/uMainForm.pas` | 机器列表顶部两个按钮与日志窗口 5 个子标签采用懒创建，但创建后没有立即赋文案，导致用户看到空白按钮和空白标签 | ✅ 已修复 |
| 131 | `src/forms/uMainForm.pas`, `src/core/uLanguageImporter.pas`, `langs/zh-CN.ini`, `langs/en-US.ini` | 主界面设备服务状态、链式代理摘要与状态栏仍残留英文 fallback，且语言导入版本没有推进，旧空值无法被新语言包覆盖 | ✅ 已修复 |
| 132 | `src/forms/uMainForm.pas` | 远程同步任务列表的行高、信息层级和按钮尺寸与局域网同步任务明显不一致，用户很难快速扫读 | ✅ 已修复 |
| 133 | `src/forms/uMainForm.pas` | 主界面缺少统一“功能介绍”入口，且机器列表/日志窗口在首屏即挂载，既不利于自解释，也增加了非当前页的启动开销 | ✅ 已修复 |

### 修复详情

#### #130 机器列表按钮与日志子标签在懒创建后保持空白 (2026-04-03)
- **问题**:
  - `CreateMachineActionBar` 与 `CreateLogTabs` 都是延迟执行
  - 但控件创建完成后没有立刻设置 `Text`
  - 用户切到对应页后会直接看到空白按钮和空白 tab
- **修复**:
  - 在创建时直接写入 `添加机器 / 导入远程同步 / 全部 / 同步 / 机器 / 屏幕共享 / 错误` 的默认文案
  - 创建后的控件继续由 `ApplyLocalizedText` 统一刷新
- **结果**: 机器列表与日志窗口不再出现空白按钮/标签；`cmd /c tests\\build_tests.bat` 已通过

#### #131 主界面关键状态仍有英文 fallback，旧语言库无法自动覆盖 (2026-04-03)
- **问题**:
  - 顶部本机状态、设备服务状态、链式代理摘要、状态栏等仍有多处英文 fallback
  - 同时语言导入版本未推进，数据库里既有空值不会被这轮语言包自动覆盖
- **修复**:
  - `uMainForm.pas` 将上述关键 fallback 改为中文
  - `langs/zh-CN.ini` / `langs/en-US.ini` 新增本轮 UI 需要的键
  - `uLanguageImporter.pas` 将 `LANG_IMPORT_VERSION` 升级到 `2.4`
- **结果**: `zh-CN` 下主界面关键状态不再残留明显英文；语言库会在下次启动时重导；`cmd /c tests\\build_tests.bat` 已通过

#### #132 远程同步任务列表与局域网同步任务列表视觉割裂 (2026-04-03)
- **问题**:
  - 远程同步列表原先使用更高的行高、更少的信息行和更大的按钮
  - 与局域网同步列表放在同一二级页签下时，整体明显不对齐
- **修复**:
  - 远程同步任务行改为与局域网任务一致的紧凑三段结构
  - 对齐了行高、字体层级、状态区、按钮尺寸
  - 同时新增本地目录打开按钮，并补上共享标识与设备数信息
- **结果**: 同步列表的两种任务在视觉和操作密度上已基本一致；`cmd /c tests\\build_tests.bat` 已通过

#### #133 主界面缺少产品自解释页，且非当前页过早挂载 (2026-04-03)
- **问题**:
  - 用户进入主界面后，看不到产品独特能力的集中介绍
  - 机器列表和日志窗口内容在首屏就参与挂载，也增加了不必要的启动负担
- **修复**:
  - 新增一级页签 `功能介绍`
  - 机器列表、日志窗口、功能介绍页继续按需挂载；首屏默认占位卡片也从启动路径移除
  - 同时补回动态状态栏，保证主窗体可编译并维持状态摘要
- **结果**: 产品自解释能力增强，且启动路径进一步收轻；`cmd /c tests\\build_tests.bat` 已通过

## v1.1.1-dev DataDB 持久化收口与遗留 JSON 清理 (2026-04-02)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 128 | `src/core/uTaskManager.pas`, `src/core/uSyncDatabase.pas` | 本机实时同步任务恢复状态仍依赖 `data/local_task_runtime.json`，导致重启后的恢复逻辑与数据库任务配置脱节 | ✅ 已修复 |
| 129 | `src/core/uTaskManager.pas`, `src/core/uSyncDatabase.pas` | 云同步任务和凭据仍写入 `data/cloud_tasks.json`，造成“任务参数在数据库、云任务却还在 JSON 文件” 的持久化分裂 | ✅ 已修复 |

### 修复详情

#### #128 本机实时同步任务恢复状态仍依赖运行态 JSON，二次启动时容易丢失恢复意图 (2026-04-02)
- **问题**:
  - 本机同步任务主体已经进入 `DataDB.sync_tasks`
  - 但“程序退出后下次是否自动恢复”这件事仍走 `data/local_task_runtime.json`
  - 一旦这个临时 JSON 没有被正确更新，用户就会看到“上次明明是开着的，这次又关了”
- **修复**:
  - `uSyncDatabase.pas` 为 `sync_tasks` 新增 `auto_resume`
  - `uTaskManager.pas` 将 `SetLocalTaskResumeState/ShouldResumeLocalTask` 收口到数据库字段
  - `uTaskManager.pas` 中旧的运行态 JSON 路径已从源码删除
- **结果**: 本机实时同步任务的恢复意图与任务主体配置现在统一存入同一个数据库模型；`cmd /c tests\\build_tests.bat` 已通过

#### #129 云同步任务与凭据仍写入 JSON 文件，持久化模型不一致 (2026-04-02)
- **问题**:
  - 本地同步任务已经走数据库
  - 但云同步任务、Token、远端路径等仍写到 `data/cloud_tasks.json`
  - 这会导致持久化入口分裂，也不利于后续状态收口和问题排查
- **修复**:
  - `uSyncDatabase.pas` 新增 `cloud_tasks` 表及读写接口
  - `uTaskManager.pas` 将 `LoadCloudTasks/SaveCloudTasks` 改为数据库读写
  - `uTaskManager.pas` 中云任务 JSON 持久化与迁移分支已从源码删除
  - 当前工作区中的遗留 `data/cloud_tasks.json` 已删除
- **结果**: 云同步任务与凭据现已统一进入 `DataDB.cloud_tasks`；运行态不再写 `cloud_tasks.json`；`cmd /c tests\\build_tests.bat` 已通过

## v1.1.1-dev 测试包前 i18n 与主界面链式代理状态收口 (2026-04-02)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 126 | `src/forms/uMainForm.pas`, `src/core/uRemoteProxyTunnel.pas` | 链式代理虽已接入设置与运行时，但主界面本机信息区没有直接显示状态，外测用户无法判断当前是未启用、待就绪还是已运行 | ✅ 已修复 |
| 127 | `langs/en-US.ini`, `langs/zh-CN.ini`, `src/forms/*.pas`, `src/core/*.pas` | 测试包前仍有一批当前代码正在引用的语言键未落入中英文语言包，运行时会回退为默认文案甚至直接露出 key | ✅ 已修复 |

### 修复详情

#### #126 主界面缺少链式代理状态摘要，用户无法判断代理共享链路是否已工作 (2026-04-02)
- **问题**:
  - 链式代理配置已经存在于设置页和运行时
  - 但主界面顶部只显示机器名、任务数、在线数和设备服务状态
  - 外测用户无法快速判断链式代理到底是未启用、只是已配置、还在等待 Syncthing 就绪，还是已经真正运行
- **修复**:
  - `uMainForm.pas` 新增 `BuildProxyChainStatusText`
  - 顶部本机状态标签改为两行显示，第二行专门展示链式代理摘要
- **结果**: 用户打开软件即可直接看到链式代理状态，不需要先翻设置页或盯日志判断

#### #127 当前代码引用的语言键未完全进语言包，测试包会出现回退文案或裸 key (2026-04-02)
- **问题**:
  - 远程同步导入向导、链式代理日志、屏幕共享权限变更、Google Drive 新字段、云同步日志、冲突状态等新能力已接代码
  - 但 `langs/en-US.ini` 与 `langs/zh-CN.ini` 还缺部分当前代码真实引用的键
- **修复**:
  - 对 `en-US.ini` / `zh-CN.ini` 做了代码引用键对照补齐
  - 同时整理了错放的 section，并修正 `uMainForm.pas` 一处远程任务更新提示使用了错误 section key 的问题
- **结果**: 当前代码引用语言键已完成对齐；静态对照结果为 `en-US = 0 missing`、`zh-CN = 0 missing`；`cmd /c tests\\build_tests.bat` 已通过

## v1.1.1-dev 主界面向导、同步恢复与屏幕共享交互收口 (2026-04-02)

### 高 (P1) — 5 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 121 | `src/forms/uAddMachineWizardForm.pas` | 点击 `Add Machine` 会报 `Resource TAddMachineWizardForm not found`，因为代码构建窗体仍错误走资源加载路径 | ✅ 已修复 |
| 122 | `src/forms/uMainForm.pas`, `src/forms/uImportRemoteSyncWizardForm.pas` | `Import Remote Sync` 直接从剪贴板生硬解析，失败时只抛原始错误，用户不知道入口和步骤 | ✅ 已修复 |
| 123 | `src/core/uTaskManager.pas` | 已启动的本机实时同步任务关闭应用后会在下次启动丢失恢复意图，表现为“明明上次开着，这次又是关的” | ✅ 已修复 |
| 124 | `src/forms/uMainForm.pas`, `src/forms/uScreenShareForm.pas`, `src/forms/uScreenShareToolbarForm.pas` | 屏幕共享目标列表混入本机、旧观看区域仍显示、主窗体缺少屏幕共享日志分类、浮动工具条不能拖动 | ✅ 已修复 |
| 125 | `src/forms/uMainForm.pas` | 关闭主窗体时先隐藏再异步二次 `Close`，容易造成“隐藏后无法真正退出”，并放大退出期 AV 风险 | ✅ 已修复 |

### 修复详情

#### #121 “添加机器”向导仍按资源窗体实例化，运行时直接报资源缺失 (2026-04-02)
- **问题**:
  - `uAddMachineWizardForm.pas` 是纯代码构建窗体，但构造仍走 `inherited Create(AOwner)`
  - FMX 会尝试装载不存在的 `.fmx` 资源，点击 `Add Machine` 立即报 `Resource TAddMachineWizardForm not found`
- **修复**:
  - 改为 `CreateNew` 路径，避免资源查找
- **结果**: `Add Machine` 已恢复可打开状态；`cmd /c tests\build_tests.bat` 已通过

#### #122 远程同步导入入口缺少向导，失败反馈过于生硬 (2026-04-02)
- **问题**:
  - 机器列表里的 `Import Remote Sync` 之前直接读取剪贴板并立即解析
  - 只要命令不完整或剪贴板不是目标内容，用户拿到的就是原始错误或空白失败
- **修复**:
  - 新增 `uImportRemoteSyncWizardForm.pas`
  - 导入流程改为两步：先粘贴/确认命令，再预览 folder / source / target / path，最后再导入
- **结果**: 用户现在可以明确看到入口和步骤；`cmd /c tests\build_tests.bat` 已通过

#### #123 本机实时同步任务在关闭应用后丢失恢复状态 (2026-04-02)
- **问题**:
  - 关闭应用时，实时同步线程收到取消信号后会走“已取消”分支，并把 resume-state 清掉
  - 下次启动时 `RestorePersistedLocalTasks` 就认为这些任务不该恢复
- **修复**:
  - `BeginShutdown` 先保留运行中实时任务的恢复意图
  - 关闭期回调若只是因应用销毁而取消，不再把 realtime task 的 resume-state 清掉
- **结果**: 已启动的本机实时同步任务不会再普遍在重启后掉回关闭态；`cmd /c tests\build_tests.bat` 已通过

#### #124 屏幕共享交互仍保留旧 UI 残留，且主窗体缺少专门日志分类 (2026-04-02)
- **问题**:
  - 目标设备列表会混入本机
  - 下半区旧的“查看远程屏幕”入口仍显示
  - 屏幕共享日志只留在子窗体内部，主窗体没有独立日志分类
  - 开始共享后弹出的浮动工具条不能拖动
- **修复**:
  - 目标设备列表排除本机，保留离线设备为可选目标
  - 旧观看区域隐藏，不再占用界面
  - 主窗体日志新增 `屏幕共享` 子页签，并接入屏幕共享窗体日志转发
  - 浮动工具条补齐鼠标拖动逻辑
- **结果**: 屏幕共享主流程更聚焦，也更接近用户要求的“先选机器再共享”；`cmd /c tests\build_tests.bat` 已通过

#### #125 主窗体关闭流程“先隐藏再异步 Close”会让程序像是关不掉 (2026-04-02)
- **问题**:
  - 旧逻辑在 `FormClose` 里先 `Hide`、再后台延时触发二次 `Close`
  - 这会让用户直观看到“窗口没了但进程还在”，也更容易和销毁期队列回调打架
- **修复**:
  - 关闭流程收口为直接 `caFree`
  - 关闭前只保留必要的 `BeginShutdown` 与瞬态 UI 清理
- **结果**: 关闭行为更符合“真正退出”的预期，并减少退出期卡住与后续 AV 风险；`cmd /c tests\build_tests.bat` 已通过

## v1.1.1-dev 主界面重构阶段 UI 运行时异常收口 (2026-04-02)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 119 | `src/frames/uFrameQuickTransmit.fmx`, `src/frames/uFrameQuickTransmit.pas` | 点击 `快传` 时会抛出 `Error reading BgRectangle.Fill.Color: Invalid property value`，导致快速传输覆盖层无法正常打开 | ✅ 已修复 |
| 120 | `src/frames/uFrameDeviceCard.pas` | 后台刷新机器列表时偶发 `A component named FrameDeviceCard already exists`，导致日志持续刷错并影响设备列表稳定刷新 | ✅ 已修复 |

### 修复详情

#### #119 `快传` 覆盖层的 FMX 颜色值格式不兼容，运行时直接抛属性读取异常 (2026-04-02)
- **问题**:
  - `uFrameQuickTransmit.fmx` 中 `BgRectangle.Fill.Color` 使用的颜色字面量在当前 FMX 运行时会触发 `Invalid property value`
  - 用户一点击 `快传` 就会在主界面日志与弹窗里直接看到异常，实际覆盖层打不开
- **修复**:
  - 将 `src/frames/uFrameQuickTransmit.fmx` 的背景色字面量改为兼容格式
  - `src/frames/uFrameQuickTransmit.pas` 额外补上匿名实例名，避免后续重复创建 frame 时再引入命名冲突
- **结果**: `快传` 覆盖层恢复可打开状态；`cmd /c tests\build_tests.bat` 已通过

#### #120 设备卡片 frame 保留默认组件名，重复创建时会污染后台刷新 (2026-04-02)
- **问题**:
  - 主界面后台刷新机器列表时会重复创建 `TFrameDeviceCard`
  - 某些 FMX 生命周期下，frame 默认组件名 `FrameDeviceCard` 会参与命名冲突检查，最终在日志里持续报出 `A component named FrameDeviceCard already exists`
- **修复**:
  - `src/frames/uFrameDeviceCard.pas` 在构造后立即清空实例名，确保运行时创建的机器卡片不再占用同一个组件名
- **结果**: 机器列表后台刷新不再因重复组件名抛错；`cmd /c tests\build_tests.bat` 已通过

## v1.1.1-dev bridge repeated-offer-loss recovery 等待窗过短的收口 (2026-03-29)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 118 | `src/core/uSyncthingRelay.pas`, `src/core/uP2PConnection.pas`, `src/core/uP2PSignalingRuntime.pas`, `Tests/TestScreenShare.pas` | bridge 的 relay/direct failure -> P2P fallback 虽然已经具备 offer retry 与 cached answer 复用，但在“前两条 `offer` 都丢失”的重复丢包场景下，10 秒等待窗仍可能先于真正建链完成而耗尽；结果是 fallback 对轻度重复丢包仍不够稳，无法覆盖更接近真实网络的恢复路径 | ✅ 已修复 |

### 修复详情

#### #118 bridge fallback 在前两条 offer 丢失时等待窗过短，重复丢包恢复仍会超时 (2026-03-29)
- **问题**:
  - `#117` 已经补上 viewer 侧 offer retry 与 listener 侧 cached answer 复用，但 bridge 的 `TryConnectP2P` 仍只有 10 秒总等待窗
  - 新增的 `drop-first-two-offers` bridge 跨进程回归可以稳定复现：viewer 会持续记录 `WebRTC signaling offer retry`，但在 listener 真正完成处理并准备建链之前，bridge 已经先走到 `ScreenShare.ConnectFailedFmt`
  - 这不是纯测试层问题。只要真实网络里出现轻度重复丢包或较慢的 signaling/polling 交互，现有 fallback 就仍可能在自恢复前提前宣告失败
- **修复**:
  - `src/core/uP2PConnection.pas` 新增 `TSignalingClient.PollOnce`
  - `src/core/uP2PSignalingRuntime.pas` 改为在单个 polling 周期内批量 drain 已积压的 signaling 消息，避免同一轮恢复里 500ms 只吃一条消息
  - `src/core/uSyncthingRelay.pas` 现已把 bridge 级 P2P 等待窗从 10 秒统一放宽到 20 秒
  - `Tests/TestScreenShare.pas` 的 signaling mock 现已支持按类型丢前 N 条消息，并新增 dropped-first-two-offers bridge 跨进程回归锁定这条恢复路径
- **结果**: bridge P2P fallback 现在已经能从“前两条 offer 丢失”里自动恢复；`cmd /c tests\build_tests.bat`、`TestScreenShare = 66/66`、`TestTCPTransfer = 37/37` 已通过，后续可以继续推进更强乱序、连续多次丢包、有限重试/退避与真实公网 relay 验收

## v1.1.1-dev bridge signaling 首条 offer 丢失后无法自恢复的收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 117 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | bridge 的 relay/direct failure -> P2P fallback 虽然已有跨进程自动回归，但 signaling 一旦丢掉首条 `offer`，viewer 侧不会再发第二次，listener 也就永远收不到建链请求；结果是 fallback 对“单次消息丢失”过于脆弱，离真实网络场景还有明显缺口 | ✅ 已修复 |

### 修复详情

#### #117 bridge fallback 在首条 offer 丢失时没有 signaling retry，自恢复能力不足 (2026-03-28)
- **问题**:
  - `TSyncthingScreenShareBridge.TryConnectP2P` 之前只会发送一次 offer；只要这条 signaling 消息在链路上被吃掉，viewer 就只能原地等待直到超时
  - 这不是纯测试层缺口。新增的 `drop-first-offer` bridge 跨进程回归已经能稳定复现：relay connect 失败后，P2P fallback 因收不到 listener 侧响应而直接失败
  - 更糟的是，如果简单粗暴地连续重发 offer，listener 侧会对每条重复 offer 都重新 `CreateAnswer`，重复跑 STUN / answer 构造，反而把跨进程回归拖慢并制造新的假阴性
- **修复**:
  - `src/core/uSyncthingRelay.pas` 现已在 `TryConnectP2P` 的等待窗口内周期性重发 offer，并记录 retry 日志
  - listener 侧新增 cached answer 复用；对同一 peer 的重复 offer，不再每次重跑完整 `CreateAnswer`，而是优先回发已生成的 answer
  - `Tests/TestScreenShare.pas` 的 signaling mock 现已支持按信令类型“只丢首条消息”，并新增 dropped-first-offer bridge 跨进程回归，明确锁住这条恢复路径
- **结果**: bridge P2P fallback 现在已经能从“首条 offer 丢失”里自动恢复；`cmd /c tests\build_tests.bat`、`TestScreenShare = 65/65`、`TestTCPTransfer = 37/37` 已通过，后续可以继续推进重复丢包、退避重试与乱序约束

## v1.1.1-dev bridge helper 日志并发写入 sharing violation 收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 116 | `Tests/TestScreenShareBridgeProcessHelper.pas` | bridge 跨进程 helper 虽然已经改成 GUID 日志路径，避免了“多个 helper 撞同一文件”，但 helper 主循环和 `OnLog` 回调仍会在同一进程内并发追加同一份日志；在 delayed signaling 这类慢链路场景下，仍可能触发 sharing violation，把本来已成功的数据链路误报成 helper 失败 | ✅ 已修复 |

### 修复详情

#### #116 bridge helper 同一日志文件被多线程追加时仍可能 sharing violation (2026-03-28)
- **问题**:
  - `Tests/TestScreenShareBridgeProcessHelper.pas` 的 `AppendLog` 之前只是假定“每个 helper 有独立 log path”，但没有处理同一 helper 进程里多线程并发写同一文件的情况
  - 一旦 bridge 主循环正准备记录 payload/ack 状态，而 `OnLog` 回调线程几乎同时写入同一份日志，`TFile.AppendAllText` 仍可能在 Windows 上抛出“另一个程序正在使用此文件”
  - 结果是跨进程 fallback 回归会出现“P2P 其实已经建成并收到了 payload，但 helper 因日志写入异常退出”的假阴性
- **修复**:
  - `Tests/TestScreenShareBridgeProcessHelper.pas` 现已为 helper 进程内的日志写入增加全局锁，所有 `AppendLog` 都会先串行化再写盘
  - 这次修复不改变 helper 的业务流程，只收口日志基础设施，确保 bridge 主循环、`HandleData` 与 `HandleBridgeLog` 可以安全共享同一份日志文件
  - 修复后，原先偶发暴露 sharing violation 的 delayed signaling 全量回归已恢复稳定
- **结果**: bridge helper 不再因为同进程并发追加日志而误报失败；`cmd /c tests\build_tests.bat`、`TestScreenShare = 63/63`、`TestTCPTransfer = 37/37` 已通过，后续可以继续补信令乱序、丢失和重试约束

## v1.1.1-dev bridge NAT-like 候选策略仍不够严格的收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 115 | `Tests/TestScreenShare.pas` | NAT-like bridge 回归虽然已经支持“保留原始 host candidate”，但 signaling mock 的候选处理仍只有粗粒度开关，无法显式剥离 loopback candidate；结果是测试很难证明“不是靠 127.0.0.1 这条回环捷径也能完成 fallback” | ✅ 已修复 |

### 修复详情

#### #115 bridge NAT-like 回归只能选择“改成 loopback”或“原样放行”，还不能显式禁止 loopback candidate (2026-03-28)
- **问题**:
  - `Tests/TestScreenShare.pas` 的 signaling mock 之前只有“改写到 `127.0.0.1`”和“不要改写”这两种粗粒度行为
  - 即便保留原始 host candidate，测试仍无法明确证明“loopback candidate 已经被禁止，bridge fallback 还是能成功”
  - 结果是 NAT-like 自动化虽然更接近真实网络了，但在候选约束这一步仍少了一条更严格的锁定路径
- **修复**:
  - signaling mock 现已升级为显式的 `candidate rewrite mode`，支持 `normalize-to-loopback`、`preserve` 与 `drop-loopback`
  - `Tests/TestScreenShare.pas` 新增严格 bridge 跨进程回归：viewer 仍先经历 relay connect 失败，再 fallback 到 signaling/P2P，但这次 signaling mock 会显式剥离 loopback candidate
  - 该回归会先探测当前机器是否具备非 loopback host candidate；若当前环境没有这一能力，测试会用明确说明结束，避免把测试机网络能力限制误记为 bridge 缺陷
- **结果**: bridge NAT-like 自动化现在不只支持“保留原始 candidate”，还可以显式禁止 loopback candidate；`cmd /c tests\build_tests.bat`、`TestScreenShare = 61/61`、`TestTCPTransfer = 37/37` 已通过，后续可以继续沿候选筛选、延迟、丢失和异机网络约束推进

## v1.1.1-dev bridge 跨进程 fallback 仍依赖 loopback candidate 改写的收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 114 | `Tests/TestScreenShare.pas` | 虽然 bridge 级跨进程 fallback 自动回归已经落地，但本地 signaling mock 会无条件把 offer/answer 里的 candidates 改成 `127.0.0.1`；这样虽然能稳定跑通同机测试，却让“保留原始 host candidate 时是否仍能成功 fallback”这个更接近异机/NAT-like 的路径一直没被覆盖 | ✅ 已修复 |

### 修复详情

#### #114 bridge 跨进程 fallback 自动回归默认强制 loopback candidate，环境逼真度仍然不够 (2026-03-28)
- **问题**:
  - `Tests/TestScreenShare.pas` 的 `TMockSignalingServer` 之前会无条件调用 `NormalizeSignalCandidatesToLoopback`
  - 这意味着即使回归已经拆成父进程 viewer + 子进程 broadcaster bridge，P2P 候选仍被强制压成 `127.0.0.1`
  - 结果是自动化虽然覆盖了“跨进程”维度，但在网络候选层仍偏向同机回环，离“更接近异机/NAT 约束”的目标还有一层缺口
- **修复**:
  - `TMockSignalingServer` 现在已支持按场景配置是否把 candidates 改写到 loopback
  - `Tests/TestScreenShare.pas` 新增一条 bridge 级跨进程回归：viewer 仍先走 relay 失败，再 fallback 到 signaling/P2P，但这次 signaling mock 保留原始 host candidate，不再强制改写成 `127.0.0.1`
  - 这样在当前环境能拿到真实本地地址时，回归会真实走更接近异机的 host candidate 路径；即使拿不到，行为也会自然退回原有 loopback 语义，而不会破坏稳定性
- **结果**: bridge 级跨进程 fallback 自动化不再只锁在“loopback candidate 重写”这一种简化路径上；`cmd /c tests\build_tests.bat`、`TestScreenShare = 61/61`、`TestTCPTransfer = 37/37` 已通过，后续 NAT-like 自动化可以继续朝更严格的候选/网络约束推进

## v1.1.1-dev bridge 级跨进程 fallback helper 收口 (2026-03-28)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 112 | `Tests/TestScreenShareBridgeProcessHelper.pas` | 新增的跨进程 bridge helper 最初只给了 15 秒总超时，但实际链路会先经历 relay/direct 失败、再做 signaling/P2P 握手；结果是 helper 可能在 payload 已经到达后，仍因为剩余时间不足而误报超时，造成 bridge 级跨进程回归假阴性 | ✅ 已修复 |
| 113 | `Tests/TestScreenShare.pas`, `Tests/TestScreenShareBridgeProcessHelper.pas` | bridge helper 的临时日志文件名只依赖时间戳，近同时启动多个 helper 时可能撞到同一文件并触发 sharing violation；同时 helper 异常只写 stdout，不进日志，父测试很难定位子进程失败原因 | ✅ 已修复 |

### 修复详情

#### #112 bridge 跨进程 helper 在 fallback 链路较慢时会于 payload 到达后误报超时 (2026-03-28)
- **问题**:
  - `--screen-share-bridge-helper` 首版只给了 15 秒总超时，但 bridge fallback 场景里，观看端往往要先经历 relay/direct connect 失败，再进入 signaling/P2P 建链
  - 实际联调时，子进程 helper 已经收到 viewer 发来的 payload，却因为离总超时只剩不到 1 秒，来不及等到 send-ready/ack 回包窗口就直接以失败退出
  - 结果是跨进程 bridge 回归会出现“数据其实到了，但测试仍判失败”的假阴性
- **修复**:
  - `Tests/TestScreenShareBridgeProcessHelper.pas` 现已把 helper 总超时提升到 45 秒
  - helper 在收到 payload 后不再立刻硬性要求 `Connected=True` 且一次回包成功，而是等待 bridge transport/connected/send-ready 条件稳定后再发 ack
  - helper 日志现会记录 payload 长度、transport/connected 状态与 ack retry 过程，便于之后继续排查慢链路时序
- **结果**: bridge 级跨进程 fallback 回归不再因为 helper 自身窗口过短而误报失败；`cmd /c tests\build_tests.bat`、`TestScreenShare = 60/60`、`TestTCPTransfer = 37/37` 已通过

#### #113 bridge helper 临时日志文件可能撞名，且子进程异常不落日志 (2026-03-28)
- **问题**:
  - `Tests/TestScreenShare.pas` 最初用时间戳拼 helper log 路径；在近同时启动多个 helper 或并行跑定向回归时，两个子进程可能命中同一个日志文件
  - 一旦撞文件，helper 会在 `AppendAllText` 时报 sharing violation，父测试看到的只是“P2P fallback 失败”，而真正原因埋在子进程 stdout 里
  - 由于 helper 异常默认不回写日志，父进程即使读取 log path，也拿不到最后一条失败原因
- **修复**:
  - `Tests/TestScreenShare.pas` 现已改为用 GUID 生成独立的 helper log 路径，避免并行/近同时启动时文件冲突
  - `Tests/TestScreenShareBridgeProcessHelper.pas` 现会在顶层异常处理里把失败信息追加到同一份日志文件，而不再只写 stdout
  - 父测试断言失败时会把 helper 进程状态与日志内容一起带回，缩短跨进程问题定位路径
- **结果**: helper log 不再因时间戳撞名而互相踩文件，跨进程 fallback 回归失败时也能稳定拿到子进程错误上下文；`cmd /c tests\build_tests.bat`、`TestScreenShare = 60/60`、`TestTCPTransfer = 37/37` 已通过

## v1.1.1-dev 直连 TCP 失败后 bridge P2P fallback 自动回归收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 111 | `Tests/TestScreenShare.pas` | bridge 之前已经有“直接 TCP 连接失败后继续尝试 WebRTC/P2P fallback”的实现路径，但工程里没有一条 bridge 级自动回归锁定这个分支；只要后续有人改动 direct connect 或 fallback 次序，这条主路径就可能悄悄退化而不被发现 | ✅ 已修复 |

### 修复详情

#### #111 直连 TCP 失败后的 bridge fallback 只有代码路径，没有自动回归锁定 (2026-03-28)
- **问题**:
  - `TSyncthingScreenShareBridge.ConnectToDevice` 在 direct 地址可用但 `FConnection.Connect` 失败时，理论上会继续进入 `TryConnectP2P`
  - 但此前 `TestScreenShare` 里并没有一条 bridge 集成回归，去稳定验证“拿到 `tcp://` 地址 -> direct connect 失败 -> signaling/P2P 成功”这条链路
  - 结果是这条 fallback 路径虽然存在于代码里，却没有被自动测试真正锁住
- **修复**:
  - `Tests/TestScreenShare.pas` 新增 bridge 级回归：广播端正常启动，观看端拿到有效 `tcp://` 地址但故意连接一个不可达的 screen-share 端口，随后验证双方通过 signaling/P2P 成功建链并继续双向收发
  - 该回归同时锁定关键日志点，确认运行时先暴露 `Direct TCP connect failed, trying WebRTC/P2P fallback`，再落到 `WebRTC/P2P connection established`
- **结果**: bridge 层的 `direct TCP failure -> P2P success` 主路径现在已被自动回归覆盖；`cmd /c tests\build_tests.bat`、`TestScreenShare = 58/58`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到更接近异机/NAT 的自动化约束与真实公网 relay 生产验收

## v1.1.1-dev Relay 失败后 bridge 未稳定切到 P2P 的收口 (2026-03-28)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 110 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | bridge 虽然已经支持 relay 失败后回退到 signaling/P2P，但在本地联调中出现“日志里 P2P 已打洞并建链，`ConnectToDevice` 仍返回失败”的时序问题；同时工程里也缺一条 bridge 级自动回归去锁定 `relay failure -> P2P success` 这条主路径 | ✅ 已修复 |

### 修复详情

#### #110 Relay 失败后桥接层可能已经完成 P2P 建链，但 `ConnectToDevice` 仍误判失败 (2026-03-28)
- **问题**:
  - `TSyncthingScreenShareBridge.TryConnectP2P` 之前的等待循环只盯 `FP2PConnection.Connected`
  - 但 bridge 侧真正切到 `sstP2P` 还依赖 `HandleP2PStateChanged` 的 queued 状态回调；在某些本地 signaling/回退时序下，会出现日志已经显示 `P2P.ConnectionEstablished...`，`ConnectToDevice` 却仍超时返回失败
  - 与此同时，`TestScreenShare` 里此前还没有一条 bridge 级集成回归，去稳定覆盖“relay connect 失败 -> signaling/P2P fallback 成功”这条路径
- **修复**:
  - `uSyncthingRelay.pas` 的 `TryConnectP2P` 现在会在等待期内主动 `CheckSynchronize`，并把 `FP2PConnection.State = p2pConnected` 以及 bridge 已切到 `sstP2P` 也视为成功条件，而不再只依赖单一 `Connected` 标志
  - `Tests/TestScreenShare.pas` 新增本地 signaling mock，并补了一条 bridge 集成回归，验证 viewer 在 relay `Socket Error #10061` 后，能够继续通过 signaling/P2P 与 broadcaster 双向收发数据
- **结果**: relay failure -> P2P fallback 这条桥接主路径现在已被自动回归锁定，且 `ConnectToDevice` 不再错过已建立的 P2P 连接；`cmd /c tests\build_tests.bat`、`TestScreenShare = 57/57`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到更接近异机/NAT 的自动化约束与真实公网 relay 生产验收

## v1.1.1-dev 外部 Relay 验收入口收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 109 | `Tests/OmniSyncTests.dpr`, `Tests/TestRelayAcceptanceHelper.pas` | relay runtime、TLS/SNI/pinning 与桥接层本地自动回归已经补齐，但工程里没有一个可复用、可带环境变量、且不污染默认 DUnitX 的真实公网 relay 验收入口；每次想做生产 relay 联调都只能临时改测试代码或手工拼接脚本，导致公网互通验收迟迟无法稳定落地 | ✅ 已修复 |

### 修复详情

#### #109 已有 relay 运行时闭环，但缺少独立的真实公网 relay 验收入口 (2026-03-27)
- **问题**:
  - 当前 `TestScreenShare` 里的 relay 覆盖主要还是 mock relay / 本地工程回归，虽然已经能验证控制面、session、bridge 集成和 TLS/device-id 前置逻辑，但并不适合直接拿去跑真实公网 relay 验收
  - `OmniSyncTests.exe` 之前只有 `--p2p-helper` 这类专门 helper 模式，没有对应的 `relay://` 联调入口
  - 结果是公网 relay 的生产验收缺少一个稳定、可重复执行、可输出关键日志点的标准入口，开发阶段很难真正闭环“真实服务端”验证
- **修复**:
  - 新增 `Tests/TestRelayAcceptanceHelper.pas`，提供 `OmniSyncTests.exe --relay-acceptance listener|requester` 模式，不纳入默认 DUnitX
  - 该 helper 支持从环境变量读取 relay URL、目标 device id、显式 `cert.pem/key.pem`、`config.xml`/配置目录、timeout、payload/ack 与日志路径，并固定输出 URL 解析、证书发现、TLS/SNI/relay-id pinning、ConnectRequest、invitation fallback、session join 和收发结果
  - `Tests/OmniSyncTests.dpr` 启动顺序已更新，先处理 `--p2p-helper` / `--relay-acceptance` 这类 helper 模式，再进入 DUnitX runner
- **结果**: 工程现在已经具备一个不污染默认回归、可直接拿去跑真实公网 relay 的验收入口；`cmd /c tests\build_tests.bat`、`OmniSyncTests.exe --relay-acceptance help`、`TestScreenShare = 56/56`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到真实公网 relay 实机互通与 NAT-like 自动化验证本身，而不再是“没有验收入口”

## v1.1.1-dev SyncthingAPI `ConfigPath=config.xml` 运行时回退收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 108 | `src/core/uSyncthingAPI.pas`, `Tests/TestSyncthingManagement.pas` | 前面虽然已经让 relay 证书查找兼容了 `ConfigPath` 直接指向 `config.xml` 文件，但 `TSyncthingAPI` 自身的 `GetConfigFilePath` / `LoadApiKey` / `GetDevices` 配置回退仍默认把 `ConfigPath` 当目录处理；一旦传入 file-path，运行时会落到错误的 `config.xml\\config.xml` 路径，导致 API key 与设备元数据回退失效 | ✅ 已修复 |

### 修复详情

#### #108 `ConfigPath=config.xml` 只在证书查找层可用，但 `TSyncthingAPI` 运行时回退仍把它当目录 (2026-03-27)
- **问题**:
  - `TSyncthingAPI.GetConfigFilePath` 之前始终返回 `TPath.Combine(FConfigPath, 'config.xml')`
  - 这会让 `ConfigPath` 一旦直接传入 `...\config.xml` 文件路径时，API key 装载、`LoadConfigXml`、`GetDevices/GetFolders` 的配置回退都指向错误路径
  - 结果是前面已经补好的 relay/file-path 兼容，只停留在证书发现层，真正依赖 `TSyncthingAPI` 配置回退的运行时仍然掉链子
- **修复**:
  - `uSyncthingAPI.pas` 新增 `config.xml` file-path 识别；`GetConfigFilePath`、`TryLoadApiKeyFromConfigDir`、`LoadApiKey`、`LoadConfigXml` 与 `SaveConfigXml` 现都兼容 `ConfigPath` 为目录或 `config.xml` 文件路径
  - `SaveConfigXml` 也改为按实际 config 文件所在目录建目录，避免 file-path 模式下对文件路径本身执行 `ForceDirectories`
  - `Tests/TestSyncthingManagement.pas` 新增两条回归，分别锁定 `LoadApiKey` 和 `GetDevices` 在 `ConfigPath` 直接指向 `config.xml` 时的行为
- **结果**: `TSyncthingAPI` 的配置回退现在和 relay 证书发现一样，真正兼容 `ConfigPath=config.xml` 文件路径；`TestSyncthingManagement = 7/7`、`TestScreenShare = 56/56`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到真实公网 relay 实机互通、更完整的生产证书验收与 NAT-like 自动化验证

## v1.1.1-dev Relay URL query 合并优先级收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 107 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | 同一个 relay endpoint 如果在 `/rest/system/connections` 中先出现“缺少 `?id=` 或 query 不完整”的 URL，而 `TSyncthingAPI.GetDevices/config.xml` 里其实存在同 host/port 的完整 relay URL，现有代码按 `host:port` 去重或优先信当前连接地址，会让残缺 URL 抢占优先级，导致 viewer 仍提前报“缺少 `?id=`”，或 broadcaster 直接跳过 relay listener | ✅ 已修复 |

### 修复详情

#### #107 connections/config 给出同一 relay 的不同 URL 版本时，残缺地址会吞掉完整 query (2026-03-27)
- **问题**:
  - `TSyncthingDeviceLocator.GetDeviceAddressEx` 之前只在活动连接地址为空时才回退到 `TSyncthingAPI.GetDevices/config.xml`
  - `TSyncthingScreenShareBridge.StartRelayListeners` 虽然会同时扫描活动连接和 device addresses，但对同一 relay 只按 `host:port` 去重，不会合并 query 信息
  - 结果是 `/rest/system/connections` 里一条同 endpoint 但缺少 `id=` 的 relay URL，可能比 config 里的完整 URL 更早被选中，最终把 viewer/broadcaster 都拖回“缺少 `?id=`”这类前置错误
- **修复**:
  - `uSyncthingRelay.pas` 新增 relay candidate 评分与合并逻辑，对同一 `host:port` 的多个 relay URL 会优先保留带 `id=` / `token` / TLS 语义更完整的版本
  - `TrySelectSyncthingDeviceAddress`、`GetConnectedDevices`、`GetDeviceAddressEx` 与 `StartRelayListeners` 现在统一接入这套逻辑，viewer connect 和 broadcaster listener 两条路径都会消费更完整的 relay URL
  - `Tests/TestScreenShare.pas` 新增两条桥接回归，分别锁定“viewer connect”与“listener start”在 connections 地址不完整、config 地址完整时的行为
  - 同时修正测试夹具写 `config.xml` 时对 `&` 的 XML 转义，避免带 query 的 relay URL 被无效 XML 吃掉
- **结果**: 同一 relay endpoint 的多来源地址现在会优先合并到更完整的 URL，而不会再让残缺 query 抢占路径；`TestScreenShare = 56/56`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到真实公网 relay 实机互通、更完整的生产证书验收与 NAT-like 自动化验证

## v1.1.1-dev Relay TLS SNI 与证书 relay-id pinning 收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 106 | `src/core/uSyncthingRelayProtocol.pas`, `Tests/TestScreenShare.pas` | relay TLS 路径虽然已经把 `ServerName` / `ExpectedRelayID` / `VerifyPeer` 放进连接选项，但 runtime 仍只按 `AClient.Host` 建立 TLS，上层传下来的 `ServerName` 没有真正进入 SNI；同时 `?id=` 也只做了前置存在性检查，并未在证书握手阶段和对端证书 device-id 做 pinning 比对，导致 invitation endpoint 变化或错误 relay 证书时仍可能落到泛化 TLS 错误 | ✅ 已修复 |

### 修复详情

#### #106 Relay TLS 连接选项已传下去，但 SNI 与证书 relay-id pinning 运行时未真正生效 (2026-03-27)
- **问题**:
  - `TSyncthingScreenShareBridge.BuildRelayConnectionOptions` 已经把 `ServerName`、`ExpectedRelayID` 和 `VerifyPeer` 准备好
  - 但 `uSyncthingRelayProtocol.pas` 的 `ConfigureTCPClientSecurity` 之前仍只把 `SSLHandler.Host` 设成 `AClient.Host`
  - 这意味着 control/session 连接即使是经 invitation address 连接，也不会保留原始 relay host 的 SNI/hostname 语义；同时 `?id=` 也只是在 URL 层做了“是否存在”的前置校验，并没有在握手时真正校验对端证书身份
- **修复**:
  - `uSyncthingRelayProtocol.pas` 新增 relay 专用 TLS verifier 与 IOHandler 封装，`ConfigureTCPClientSecurity` 现在会真正把 `TRelayConnectionOptions.ServerName` 接到 TLS `Host`
  - 新增 relay-id 归一化与 `SHA-256 -> base32` 编码逻辑；TLS verifier 会把对端证书 SHA-256 指纹映射成 relay-id 主体，并和 `ExpectedRelayID` 做 pinning 比对
  - 当 pinning 失败时，连接错误现在会优先暴露具体 verifier 信息，而不是只给出泛化 OpenSSL/网络异常
  - `Tests/TestScreenShare.pas` 新增两条纯逻辑回归，锁定 relay-id display 形式归一化和固定 SHA-256 向量的 pinning 匹配判定
- **结果**: relay TLS 路径现在不仅要求 `?id=` 存在，而且会在握手阶段真正消费 `ServerName`/`ExpectedRelayID`；`TestScreenShare = 54/54`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到真实公网 relay 实机互通、更完整的生产证书验收与 NAT-like 自动化验证

## v1.1.1-dev Relay TLS relay-id 前置校验收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 105 | `src/core/uSyncthingRelay.pas`, `src/core/uSyncthingRelayProtocol.pas`, `Tests/TestScreenShare.pas` | relay TLS 路径虽然已经能解析 `id=`、装载客户端证书并进入控制面请求，但如果 `relay://` URL 根本没有 `?id=`，viewer 仍会继续尝试连接并最终落到网络/TLS 泛化错误；同时 `JoinRelayRequest` 在 TLS 模式下仍继续发送只给 mock/insecure relay 用的 device-id hint，和注释里的生产语义不一致 | ✅ 已修复 |

### 修复详情

#### #105 Relay TLS 缺少 `?id=` 时仍继续尝试连接，且 TLS JoinRelay 还在发送 mock-only hint (2026-03-27)
- **问题**:
  - `TRelayProtocol.TryParseRelayURL` 早就能解析 `id=`，但桥接层在构建 TLS relay 连接选项时并不会强制要求它存在
  - 这导致 viewer 遇到缺少 `?id=` 的 TLS relay 地址时，仍会继续走证书查找、握手或网络连接，最终只暴露较晚的泛化错误，不利于逼近生产验收
  - 同时 `TRelayControlConnection.JoinRelay` 在 TLS 模式下仍继续发送 `deviceID` hint，而现有注释已经明确这份 payload 只是为了 insecure/mock relay 回归保留
- **修复**:
  - `uSyncthingRelay.pas` 的 `BuildRelayConnectionOptions` 现在会把 `host` / `relay id` 收进连接选项，并在 TLS relay 缺少 `?id=` 时直接返回明确错误
  - `uSyncthingRelayProtocol.pas` 的 `TRelayControlConnection.JoinRelay` 现已按传输语义区分：insecure/mock relay 继续带 device-id hint，TLS relay 则发送空的 `JoinRelayRequest` payload
  - `Tests/TestScreenShare.pas` 新增 viewer 回归，验证“有 cert.pem/key.pem，但 TLS relay URL 缺少 `?id=`”时会提前失败并记录明确日志
- **结果**: relay TLS 路径现在会更早暴露缺失的 relay-id 前提，且 JoinRelay 语义和 mock/生产分支更一致；`TestScreenShare = 52/52`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通、更完整的 TLS/device-id 验收与 NAT-like 自动化验证

## v1.1.1-dev 屏幕共享设备列表 relay 枚举回退收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 104 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | viewer 侧虽然已能按 `deviceID` 从 `TSyncthingAPI.GetDevices/config.xml` 回退解析 relay 地址，但 `TSyncthingDeviceLocator.GetConnectedDevices` 仍只按 `/rest/system/connections` 枚举设备；当 relay 目标只存在于 device addresses/config 回退里，或连接项 `connected=true` 但 `address` 为空时，屏幕共享 UI 列表仍看不到或看不全目标设备 | ✅ 已修复 |

### 修复详情

#### #104 屏幕共享设备列表仍缺 relay 枚举回退，locator 与 viewer 解析能力脱节 (2026-03-27)
- **问题**:
  - `TSyncthingDeviceLocator.GetDeviceAddressEx` 已能在目标地址缺失时回退到 `TSyncthingAPI.GetDevices/config.xml`
  - 但 `TSyncthingDeviceLocator.GetConnectedDevices` 之前仍只信 `/rest/system/connections`，屏幕共享窗体的设备列表因此只能展示“connections API 当前给出的设备”
  - 结果是程序内部按 `deviceID` 已经能连上的 relay 目标，UI 仍可能完全不显示；另一类边界是连接项明明 `connected=true`，却因为 `address=''` 导致列表信息不完整
- **修复**:
  - `uSyncthingRelay.pas` 的 `GetConnectedDevices` 现已合并活动连接与 `TSyncthingAPI.GetDevices` 元数据，在连接地址缺失时自动回填 `device addresses/config.xml` 里的可用地址
  - 对于只存在于配置回退中的设备，当前仅把显式 `relay://` 目标补进屏幕共享设备列表，并保留 `Connected=False`，避免把普通离线直连设备误展示成在线
  - 同时补齐 `DeviceName` / `Paused` 元数据合并，保持 UI 标签与后续桥接逻辑一致
  - `Tests/TestScreenShare.pas` 新增两条 locator 回归，分别验证“connections API 缺设备”和“连接项地址为空”时的列表 fallback
- **结果**: 屏幕共享设备列表现在已和 viewer 侧 relay 地址回退能力对齐；`TestScreenShare = 51/51`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通、更完整的 TLS/device-id 验收与 NAT-like 自动化验证

## v1.1.1-dev Relay 证书发现路径继续收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 103 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | relay TLS 证书发现虽然已经支持从 `ConfigPath` 查找 `cert.pem/key.pem`，但默认假定 `ConfigPath` 一定是目录；若实际传入的是 `config.xml` 文件路径，桥接层仍会误判“找不到 cert.pem/key.pem”。同时 Linux/macOS 常见 Syncthing 目录也未纳入候选 | ✅ 已修复 |

### 修复详情

#### #103 Relay 证书发现仍把 `ConfigPath=config.xml` 当目录处理，且缺少非 Windows 常见目录 (2026-03-27)
- **问题**:
  - `TryResolveRelayClientCertFiles` 之前会直接把 `ConfigPath` 当目录拼接 `cert.pem/key.pem`
  - 如果 `ConfigPath` 实际指向 `config.xml` 文件，就会查到错误路径并误报“找不到 cert.pem/key.pem”
  - 此外，候选目录也基本偏 Windows，本地工程层面对 Linux/macOS 常见 Syncthing 配置目录的兼容还不够
- **修复**:
  - `uSyncthingRelay.pas` 的 `TryResolveRelayClientCertFiles` 现在会先识别 `ConfigPath` 是否为 `config.xml` 文件路径，必要时自动回退到其所在目录
  - 新增候选目录去重，并补入 `%LOCALAPPDATA%\\Syncthing`、`%APPDATA%\\Syncthing`、`~/.config/syncthing`、`~/.local/state/syncthing`、`~/Library/Application Support/Syncthing`
  - `Tests/TestScreenShare.pas` 新增回归，验证 `ConfigPath` 直接指向 `config.xml` 文件时，不会再误报缺少 `cert.pem/key.pem`
- **结果**: relay 证书发现对 `config.xml` 文件路径和 Linux/macOS 常见 Syncthing 目录的兼容已补齐；`TestScreenShare = 49/49`、`TestScreenShare.TTestRelayBridgeIntegration = 6/6`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通与更完整的 TLS/device-id 验收

## v1.1.1-dev Viewer relay 地址发现回退继续收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 102 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | 虽然广播端已能从 `TSyncthingAPI.GetDevices/config.xml` 回退发现 relay host 并提前 join relay，但 viewer 侧 `GetDeviceAddressEx` 仍只看 `/rest/system/connections`；目标地址如果只存在于设备地址或 `config.xml` 回退里，观看端仍然无法发起 relay 建链 | ✅ 已修复 |

### 修复详情

#### #102 Viewer 侧仍缺 device addresses/config 回退，relay 发现链路只补了一半 (2026-03-27)
- **问题**:
  - `TSyncthingDeviceLocator.GetDeviceAddressEx` 之前只查询 `/rest/system/connections`
  - 若目标设备地址只存在于 `TSyncthingAPI.GetDevices` 或更底层的 `config.xml` 回退里，viewer 侧即使已经知道目标 `deviceID`，仍会误报“设备地址不可用”
  - 这导致 relay host 发现虽然在广播端收口了，但观看端地址解析仍可能卡在同一类配置回退场景
- **修复**:
  - `uSyncthingRelay.pas` 的 `GetDeviceAddressEx` 现已在活动连接地址缺失时回退到 `TSyncthingAPI.GetDevices`
  - 回退选择会跳过 `dynamic` 和空地址，并优先选择 `relay://` 地址，再回退到其它可用地址
  - `Tests/TestScreenShare.pas` 新增桥接集成回归，验证“viewer 的 `/rest/system/connections` 没有目标地址，但 `config.xml` 的 device addresses 中有 relay”时仍可完成建链和双向收发
- **结果**: relay 地址发现现在已从“广播端回退”扩到“广播端 + viewer 双侧回退”；`TestScreenShare = 48/48`、`TestScreenShare.TTestRelayBridgeIntegration = 5/5`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通与更完整的 TLS/device-id 验收

## v1.1.1-dev Relay TLS 错误透传与 invitation fallback 回归 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 101 | `src/core/uSyncthingRelayProtocol.pas`, `Tests/TestScreenShare.pas` | relay TLS 路径里，`TRelayControlConnection.RequestSession` 会把 Indy/OpenSSL 初始化或握手异常直接向上抛，viewer 侧拿不到稳定的 `LastConnectError`；同时 invitation `address/port` 回退和 `tls=/insecure=` 语义也还缺少自动回归保护 | ✅ 已修复 |

### 修复详情

#### #101 Relay TLS 异常未统一透传，关键 fallback/TLS 语义仍缺自动回归 (2026-03-27)
- **问题**:
  - `TRelayControlConnection.RequestSession` 之前没有包住 `ConfigureTCPClientSecurity` / `Client.Connect` 这段 TLS 路径
  - 一旦 OpenSSL 缺失或 TLS 初始化失败，异常会直接抛到桥接层外，viewer 无法稳定拿到 `LastConnectError`
  - 此外，`TRelayProtocol.TryParseRelayURL` 的显式 `tls=` / `insecure=` 规则，以及 `SessionInvitation` 缺省 `address/port` 时对 control connection host/port 的回退，之前也没有专门的自动化保护
- **修复**:
  - `uSyncthingRelayProtocol.pas` 的 `TRelayControlConnection.RequestSession` 现已捕获 TLS/OpenSSL/连接异常，并统一回写 `AErrorMessage`
  - `Tests/TestScreenShare.pas` 新增 `TryParseRelayURL` 的 `tls=1` / `insecure=1` 断言，锁定显式 TLS 语义
  - mock relay 新增可控 invitation endpoint，新增桥接集成回归覆盖“invitation endpoint 为空 -> 回退 control connection host/port”路径
  - 新增 viewer 侧 TLS relay 错误回归，验证 TLS 失败时 `ConnectToDevice` 会返回失败并携带非空 `LastConnectError`，而不是直接抛异常
- **结果**: relay TLS 路径现在会稳定向 viewer 暴露错误，而关键 TLS/fallback 边界已纳入自动回归；`TestScreenShare = 47/47`、`TestScreenShare.TTestRelayBridgeIntegration = 4/4`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通与更完整的 TLS/device-id 验收

## v1.1.1-dev Relay host 发现回退继续收口 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 100 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | 屏幕共享桥接虽然已能在 `/rest/system/connections` 提供 relay 地址时加入 relay 控制通道，但实际运行中 relay host 也可能只存在于 Syncthing 设备地址或 `config.xml` 回退里；此时广播端不会预先加入 relay，观看端即使知道 `relay://` 地址也会因为目标端未 join relay 而失败 | ✅ 已修复 |

### 修复详情

#### #100 Relay listener 仍只看当前连接列表，遗漏设备地址/config 回退中的 relay host (2026-03-27)
- **问题**:
  - `TSyncthingScreenShareBridge.StartRelayListeners` 之前只遍历 `/rest/system/connections` 里的已连接 relay 地址
  - 若 relay host 仅存在于 `TSyncthingAPI.GetDevices` 的设备地址，或进一步只在 `config.xml` 回退里可见，广播端就不会提前加入 relay 控制通道
  - 结果是观看端虽然能从 Syncthing 侧拿到 `relay://` 地址并发起 `ConnectRequest`，目标端却还没 join relay，导致协商前置条件缺失
- **修复**:
  - `uSyncthingRelay.pas` 的 `StartRelayListeners` 现会合并两类候选：当前连接中的 relay 地址，以及 `TSyncthingAPI.GetDevices` 返回的设备地址
  - 由于 `TSyncthingAPI.GetDevices` 已具备 `config.xml` 回退，这条发现链路现在可以在 REST config 不可用时继续找到 relay host
  - relay 候选按 `host:port` 去重，避免同一 relay 同时出现在当前连接与设备地址时重复建立控制连接
  - `Tests/TestScreenShare.pas` 新增桥接集成回归，验证“当前连接列表无 relay，但 `config.xml` 设备地址里有 relay”时，广播端仍可加入 relay 并与观看端完成双向收发
- **结果**: relay host 发现已从“只看当前连接”扩到“当前连接 + 设备地址/config.xml 回退”；`TestScreenShare = 44/44`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通与更完整的 TLS/device-id 验收

## v1.1.1-dev Relay TLS 与客户端证书基础 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 99 | `src/core/uSyncthingRelayProtocol.pas`, `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | relay runtime 与桥接层虽已能在 mock 明文 relay 中联通，但 `relay://` 在生产语义上应默认走 TLS，并依赖 Syncthing 设备证书提供身份；当前实现没有任何 TLS/证书入口，后续接公网 relay 时会直接卡在握手与 device-id 身份前提上 | ✅ 已修复 |

### 修复详情

#### #99 Relay 生产语义仍缺 TLS 与客户端证书基础 (2026-03-27)
- **问题**:
  - 当前 relay message/control/session runtime 已可在 mock 环境回归，但所有连接都默认按明文 TCP 处理
  - 对真实 `relay://` 来说，这会缺失 TLS 握手与 Syncthing 设备证书身份前提，无法继续逼近公网 relay 互通
  - 同时测试侧又仍需要保留明文 mock relay，否则现有本地自动化回归会被 TLS 依赖拖住
- **修复**:
  - `uSyncthingRelayProtocol.pas` 新增 `TRelayConnectionOptions`，为 relay control/session 连接补齐可选 TLS、客户端证书与私钥配置
  - `TryParseRelayURL` 新增 `tls=` / `insecure=` 解析；非 loopback `relay://` 默认按 TLS 处理，测试侧 loopback/mock relay 显式改为 `?insecure=1`
  - `uSyncthingRelay.pas` 新增 Syncthing 证书发现逻辑：当 relay 目标要求 TLS 时，会优先从 `ConfigPath` 及常见配置目录查找 `cert.pem/key.pem`
  - `Tests/TestScreenShare.pas` 同步调整 mock relay 用例与桥接集成回归，确保“生产默认 TLS 语义 + 本地 insecure mock”可以同时成立
- **结果**: relay 链路已具备 TLS/客户端证书基础，而现有本地 mock 回归保持稳定；`TestScreenShare = 43/43`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 实机互通验证与真实 relay host 发现/接入

## v1.1.1-dev 屏幕共享桥接 relay runtime 接线 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 98 | `src/core/uSyncthingRelay.pas`, `Tests/TestScreenShare.pas` | 虽然 relay v1 消息层、控制面和 session mock 已存在，但 `TSyncthingScreenShareBridge` 生产链路仍完全没接这套 runtime；实际屏幕共享遇到 `relay://` 地址时仍只会提示或回退 P2P，桥接层本身没有任何 relay session 建链能力 | ✅ 已修复 |

### 修复详情

#### #98 屏幕共享桥接仍未接入已实现的 relay runtime (2026-03-27)
- **问题**:
  - `uSyncthingRelayProtocol.pas` 已有 `TRelayControlConnection`、`TRelaySessionConnection` 与 invitation/session mock 回归
  - 但 `uSyncthingRelay.pas` 里的 `TSyncthingScreenShareBridge` 仍只维护直连 TCP 和 P2P 两套传输
  - 结果是 relay runtime 停留在“协议层已写好、桥接层没用起来”，产品路径仍把 `relay://` 设备视为只能提示后回退的分支
- **修复**:
  - `uSyncthingRelay.pas` 新增 relay transport、relay 数据/状态回调、服务端 relay listener 管理，以及观看端 `TryConnectRelay`
  - 服务端启动时会根据当前 Syncthing `/rest/system/connections` 中的 relay 地址加入对应 relay 控制通道；收到 `SessionInvitation` 后会自动加入 relay session
  - 观看端遇到 `relay://` 地址时会优先尝试 `ConnectRequest -> SessionInvitation -> JoinSession`，成功后 `Send`/接收派发都走 relay session；失败后再保留既有 P2P 回退
  - `Tests/TestScreenShare.pas` 新增桥接层集成回归，使用 mock Syncthing 连接 API + mock relay 验证桥接层经 relay session 双向收发
- **结果**: relay runtime 已从“协议/测试层”推进到“屏幕共享桥接生产链路已接线”；`TestScreenShare = 43/43`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 所需 TLS/device-id 与真实 relay host 发现/接入

## v1.1.1-dev Relay 控制面与 mock invitation/session 闭环 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 97 | `src/core/uSyncthingRelayProtocol.pas`, `Tests/TestScreenShare.pas` | Relay 消息类型、`SessionInvitation` 序列化和“已知 session key 后的裸数据中继”虽已具备，但 `JoinRelayRequest / ConnectRequest / SessionInvitation` 控制面并不存在；自动回归无法覆盖真实邀请协商，只能验证 session 阶段的半条链路 | ✅ 已修复 |

### 修复详情

#### #97 Relay 自动回归缺少控制面邀请协商 (2026-03-27)
- **问题**:
  - 之前的 `uSyncthingRelayProtocol.pas` 已有 frame 编解码、`SessionInvitation` 序列化和 `TRelaySessionConnection`
  - 但真正的 relay 邀请协商还缺少 `JoinRelayRequest`、临时 `ConnectRequest` 和长期控制连接接收 `SessionInvitation` 的运行时
  - `Tests/TestScreenShare.pas` 的 mock relay 也只能验证“双方已拿到 session key 后能不能传数据”，无法覆盖控制面
- **修复**:
  - `uSyncthingRelayProtocol.pas` 新增 `Build/TryParseJoinRelayRequest` 与 `TRelayControlConnection`，补齐长期控制连接、临时 `RequestSession`、邀请接收与 `Ping/Pong` 处理
  - `Tests/TestScreenShare.pas` 的 `TRelayMockServer` 扩展为控制面 + session 面组合 mock，可模拟 `JoinRelay`、`ConnectRequest`、`SessionInvitation` 与后续 `JoinSession`
  - 新增 invitation/session 端到端回归，验证“永久控制连接收邀请 -> 临时连接申请 session -> 双方加入 session -> 原始数据双向收发”的完整闭环
- **结果**: Relay 自动回归已从“只测 session 裸隧道”推进到“控制面邀请协商 + session 隧道”闭环；`TestScreenShare = 42/42`、`TestTCPTransfer = 37/37` 已通过，当前剩余开放项明确收敛到公网 relay 所需 TLS/device-id 与生产桥接接线

## v1.1.1-dev 跨进程 signaling/P2P helper 回归 (2026-03-27)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 96 | `Tests/OmniSyncTests.dpr`, `Tests/TestP2PProcessHelper.pas`, `Tests/TestTCPTransfer.pas` | WebRTC/P2P 自动回归仍停留在单进程内对象互调；虽然本地 signaling、offer/answer 和 data path 都已有覆盖，但进程边界、独立生命周期和真实子进程 polling 时序没有进入回归，后续继续推进 NAT/Relay 前，测试基线仍缺一层更接近真实联调的防线 | ✅ 已修复 |

### 修复详情

#### #96 WebRTC/P2P 回归仍停留在单进程内互调 (2026-03-27)
- **问题**:
  - 现有 `TestTCPTransfer.pas` 已覆盖本地 signaling server、offer/answer、hole punching 和数据收发，但双方都运行在同一测试进程里
  - 这意味着真正的子进程生命周期、独立 polling 时序、进程边界下的建连/回包还没有进入自动回归
  - 在继续推进 `relay://` 真协议或更接近 NAT 的约束场景前，这一层缺口会让“单进程能通、独立进程组合后掉链子”的问题更晚暴露
- **修复**:
  - `Tests/OmniSyncTests.dpr` 新增 `--p2p-helper` helper 模式，让同一个 `OmniSyncTests.exe` 可以切到独立子进程身份参与 P2P 联调
  - 新增 `Tests/TestP2PProcessHelper.pas`，helper 进程中真实创建 `TSignalingClient + TP2PConnection`，完成 presence 注册、offer 处理、answer 回传和 P2P 数据回包
  - `Tests/TestTCPTransfer.pas` 新增跨进程回归：父进程起 mock signaling server，再拉起 `OmniSyncTests.exe --p2p-helper` 子进程，验证真实 HTTP signaling + 独立进程数据面的往返
- **结果**: WebRTC/P2P 自动回归已从“单进程对象互调”推进到“跨进程真实 signaling 联调”；`TestTCPTransfer = 37/37`、`TestScreenShare = 38/38` 已通过，当前剩余开放项明确收敛到 NAT-like 约束场景与 `relay://` 真协议

---

## v1.1.1-dev WebRTC signaling/P2P 运行时抽象复用 (2026-03-26)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 95 | `src/core/uP2PSignalingRuntime.pas`, `src/core/uConnectionManager.pas`, `src/core/uSyncthingRelay.pas`, `Tests/TestTCPTransfer.pas` | `TConnectionManager` 与 `TSyncthingScreenShareBridge` 各自维护一套 signaling client / presence / poll / 消息归一化逻辑，配置重建与错误处理已开始分叉；`HandleSignalingMessage` 在 poll 回调里还直接裸调 `SendSignal`，继续推进 Relay/WebRTC 时很容易一侧修了另一侧继续漂移，甚至在后台回调里直接抛异常 | ✅ 已修复 |

### 修复详情

#### #95 WebRTC signaling/P2P 状态机重复实现并已开始分叉 (2026-03-26)
- **问题**:
  - `uConnectionManager.pas` 与 `uSyncthingRelay.pas` 都各自实现了 signaling client 创建、presence 注册、poll 线程、消息标准化和 offer/answer 回传，代码结构高度相似但生命周期控制并不统一
  - 一处继续静默吞掉后台异常，另一处则在 poll 回调里直接 `SendSignal`；随着 Relay/WebRTC 主流程继续推进，后续行为很容易继续分叉
  - signaling 配置变更后，旧 client / 旧 P2P 回调的释放策略也没有统一入口，增加悬空回调和状态漂移风险
- **修复**:
  - 新增 `uP2PSignalingRuntime.pas`，统一承接 signaling client 创建、presence 注册、poll 线程与 `NormalizeSignalMessage`
  - `uConnectionManager.pas` 与 `uSyncthingRelay.pas` 已改为共用该运行时；配置变更时统一重建 signaling client，释放 P2P 连接前先解绑回调，避免清理路径继续分叉
  - 两条链路的 `HandleSignalingMessage` / 发起连接流程现都改走共用 `SendSignal` 包装，不再在后台 poll 回调里裸调 `SendSignal`
  - `Tests/TestTCPTransfer.pas` 新增共用运行时回归，覆盖消息标准化、polling 分发与 reconfigure 后 identity 切换
- **结果**: WebRTC signaling/P2P 共用状态机已真正落地；定向回归 `TestTCPTransfer = 36/36`、`TestScreenShare = 38/38` 均已通过，后续继续推进 `relay://` 真协议与真实 signaling 联调时不再需要同时维护两套易漂移实现

---

## v1.1.1-dev Syncthing 运行时事件监听解耦 (2026-03-26)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 94 | `src/core/uSyncthingAPI.pas`, `Tests/TestSyncthingManagement.pas` | 即使 Phase 48 已用测试侧关闭自动事件监听恢复了集成基线，`TSyncthingAPI` 的自动事件监听线程仍直接绑定 API 对象生命周期；重新开启监听后，`Disconnect` 仍可能卡住，且回调订阅与线程生命周期也没有真正解耦 | ✅ 已修复 |

### 修复详情

#### #94 Syncthing 自动事件监听仍会拖住运行时 `Disconnect` (2026-03-26)
- **问题**:
  - 之前的修复主要恢复了测试路径，但自动事件监听本身仍由 `TSyncthingAPI` 直接持有匿名线程，线程关闭时会继续与 API 对象生命周期耦合
  - 在重新启用自动监听的真实路径下，`Disconnect` 仍可能被事件监听线程拖住
  - `OnEvent` / `OnError` / `AutoStartEventListener` 也没有驱动线程的真实启停，只是字段级开关
- **修复**:
  - `uSyncthingAPI.pas` 将事件监听重构为独立的 `TSyncthingEventListenerThread`，线程内部只保存 baseURL/apiKey、活动请求与回调副本，不再直接把 `TSyncthingAPI` 生命周期绑在线程上
  - `StopEventListener` 现会先请求停止、取消活动请求并移除已排队回调，再做有限时等待；若请求层仍未返回，则线程转为 `FreeOnTerminate` 自清理，不再阻塞 `Disconnect` / `Destroy`
  - `OnEvent` / `OnError` / `AutoStartEventListener` 新增动态生命周期控制：连接后新增订阅者会自动启动监听，移除订阅或关闭自动启动会自动停止监听
  - `Tests/TestSyncthingManagement.pas` 已移除 `AutoStartEventListener := False` 的测试绕行，完整集成夹具改回自动事件监听开启状态验证
- **结果**: `TestSyncthingManagement = 5/5` 现已在自动事件监听开启状态下稳定通过；Syncthing 事件监听的运行时关闭链路不再是当前开放阻塞项

---

## v1.1.1-dev Syncthing 集成测试稳定性与 config.xml 解析收口 (2026-03-26)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 92 | `src/core/uSyncthingAPI.pas`, `Tests/TestSyncthingManagement.pas` | `TSyncthingAPI` 在销毁时会等待事件监听线程退出，但事件线程可能卡在长轮询 `/rest/events`；完整 Syncthing 集成夹具因此长期停在 `Manager.Free`，无法作为可信回归基线 | ✅ 已修复 |
| 93 | `src/core/uSyncthingAPI.pas`, `Tests/TestSyncthingManagement.pas` | Syncthing 2.x `config.xml` 会把 folder/device 的暂停状态写成子节点 `<paused>true</paused>`，但当前解析只读节点属性 `paused`；远程任务暂停后的状态重载与测试断言都会被误判为未暂停 | ✅ 已修复 |

### 修复详情

#### #92 Syncthing 事件监听线程会拖住集成测试退出 (2026-03-26)
- **问题**:
  - `TSyncthingAPI.StopEventListener` 虽然会 `Terminate + WaitFor`，但事件线程实际卡在长轮询 `DoEventGet('/rest/events?...')`
  - `TTaskManager.Destroy -> TSyncthingAPI.Destroy` 因此会停在 `WaitFor`，完整 `TestSyncthingManagement` 一直无法结束
  - 之前只能把两个轻量用例作为可信回归，完整集成夹具不稳定
- **修复**:
  - `uSyncthingAPI.pas` 现在会保留当前事件轮询使用的 `IHTTPRequest` 句柄，并在 `StopEventListener` 中先尝试 `Cancel`
  - 增加 `AutoStartEventListener` 开关，允许对集成测试使用受控生命周期，避免把事件监听退出不稳定继续混入远程任务配置回归
  - `Tests/TestSyncthingManagement.pas` 的完整集成夹具现在显式关闭自动事件监听，恢复对“启动远程任务 -> 写入 config.xml -> 暂停远程任务 -> 销毁管理器”主链路的稳定验证
- **结果**: `TestSyncthingManagement = 5/5` 已恢复通过；当前仍待后续继续收口的是“运行时自动事件监听无损关闭”，不是测试基线仍然卡死

#### #93 Syncthing `config.xml` 的 `paused` 状态被错误读成未暂停 (2026-03-26)
- **问题**:
  - 当前 `GetNodeAttr` 与测试辅助函数都只读取 `folder` 节点属性 `paused`
  - 但 Syncthing 2.x 实际会把暂停状态写成子节点 `<paused>true</paused>`
  - 结果是远程任务暂停虽然已写入配置文件，配置重载与测试断言却仍会误判成 `Paused=False`
- **修复**:
  - `uSyncthingAPI.pas` 的 `GetNodeAttr` 现在会在属性缺失时回退读取同名子节点文本
  - `Tests/TestSyncthingManagement.pas` 的 `TryReadFolderFromConfig` 同步兼容 `<paused>` 子节点格式
- **结果**: Syncthing config 回退路径现能正确识别 `paused` 状态；完整 `TestSyncthingManagement` 不再因为解析偏差误报暂停失败

---

## v1.1.1-dev Google Drive / WebRTC / 跨平台基础收口 (2026-03-25 ~ 2026-03-26)

### 高 (P1) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 78 | `src/core/uGoogleDriveClient.pas`, `src/core/uCloudStorageFactory.pas`, `src/forms/uNewCloudTaskForm.pas`, `src/core/uTaskManager.pas`, `tests/TestCloudStorage.pas`, `tests/TestUIForms.pas` | Google Drive 客户端单元虽已存在，但未接入云任务创建 / 保存 / 执行主流程；用户无法在 UI 中真正创建、授权、测试和执行 Google Drive 云任务 | ✅ 已修复 |
| 79 | `src/core/uConnectionManager.pas`, `tests/TestTCPTransfer.pas` | `ctWebRTC` 在 `TConnectionManager` 中只有枚举和选择分支，没有真实 signaling / P2P 连接逻辑；`FindBestConnection` 还会在未配置 signaling 时错误宣称可用 | ✅ 已修复 |

### 中 (P2) — 12 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 80 | `src/core/uP2PConnection.pas` | P2P 连接创建 Offer / Answer 时直接复用 `FUDPServer.DefaultPort`；在系统自动分配 UDP 端口的情况下，候选里可能仍写入 `0`，导致 hole punching 实际不可用 | ✅ 已修复 |
| 81 | `src/core/uOAuthPKCE.pas`, `src/core/uPlatformUtils.pas`, `src/core/uConnectionManager.pas`, `src/core/uSTUNClient.pas` | OAuth PKCE 随机数、浏览器/文件打开、本机 IP 与主机/用户名读取仍依赖 Windows 专有实现，阻碍 Linux/macOS 首轮 bring-up | ✅ 已修复 |
| 82 | `src/core/uSyncScreenShare.pas`, `src/core/uSyncthingRelay.pas`, `src/forms/uSettingsForm.pas`, `tests/TestScreenShare.pas` | 屏幕共享主流程虽已有 WebRTC/P2P 后端基础，但 `TSyncScreenShare`/`TSyncthingScreenShareBridge` 未接入 signaling 配置与回退逻辑，设置页也没有可配置入口，导致用户路径仍只能走旧 TCP 直连 | ✅ 已修复 |
| 83 | `src/core/uP2PConnection.pas`, `tests/TestTCPTransfer.pas` | P2P 打洞阶段使用 `FUDPClient` 临时端口发包，但数据面发送走 `FUDPServer`；连接状态可能显示已建立，后续数据却发往错误端口，形成“能连上、不能传数据”的假连接 | ✅ 已修复 |
| 84 | `src/core/uSyncthingRelay.pas`, `src/core/uSyncScreenShare.pas`, `src/forms/uScreenShareForm.pas`, `src/forms/uScreenViewerForm.pas`, `src/core/uLanguageImporter.pas`, `langs/*.ini`, `langs/import_i18n.sql`, `tests/TestScreenShare.pas` | `relay://` 设备在屏幕共享 UI 中仍只显示通用“中继/连接失败”；未配置信令时会照常打开必然失败的观看窗口，配置后 WebRTC/P2P 回退失败也没有明确原因，导致用户无法区分“未配置信令”和“Relay 协议未实现” | ✅ 已修复 |
| 85 | `src/core/uScreenCapture.pas`, `src/core/uAudioCapture.pas`, `src/core/uSyncScreenShare.pas`, `src/core/uScreenShareServer.pas`, `src/core/uLanguageImporter.pas`, `langs/*.ini`, `langs/import_i18n.sql`, `tests/TestScreenShare.pas` | 屏幕/音频采集链路的公开接口仍直接暴露 `HWND`、`MMSystem`、`Vcl.Graphics` 等 Windows-only 依赖；即使业务暂未完整移植，Linux/macOS 目标也会先在这些单元上编译失败，且运行期没有明确降级提示 | ✅ 已修复 |
| 86 | `src/core/uSyncthingRelay.pas`, `src/core/uLanguageImporter.pas`, `langs/*.ini`, `langs/import_i18n.sql`, `tests/TestScreenShare.pas` | `uSyncthingRelay.pas` 的 `TDirectConnection` 仍直接依赖 `Winapi.Winsock2`、`INVALID_SOCKET` 与 `recv/send`；即使屏幕/音频采集已能在非 Windows 上编译降级，直连 TCP 这一层仍会单独把 Linux/macOS 构建卡死 | ✅ 已修复 |
| 87 | `src/core/uScreenShareProtocol.pas`, `src/core/uSyncScreenShare.pas`, `src/core/uScreenShareServer.pas`, `src/core/uP2PScreenShare.pas` | 屏幕共享链路在完成采集与直连 TCP 降级后，协议层、P2P 屏幕共享与光标获取路径仍残留 `Winapi.Windows` / `GetCursorPos` / `HWND` 绑定；Linux/macOS bring-up 继续向下推进时，这些剩余依赖仍会形成新的编译阻塞或假可用分支 | ✅ 已修复 |
| 88 | `src/forms/uScreenShareForm.pas`, `src/forms/uScreenViewerForm.pas`, `Tests/TestUIForms.pas` | 即使底层已对非 Windows 做了 compile-safe 降级，屏幕共享 UI 仍继续把开始广播、采集源、音频开关和观看器置顶按钮展示为可交互；Linux/macOS 用户会看到“按钮可点但没有真实能力”的假可用界面 | ✅ 已修复 |
| 89 | `src/core/uTaskManager.pas`, `src/core/uQuickShareManager.pas`, `src/core/uSyncthingAPI.pas` | 任务管理、快传后台轮询与 Syncthing 事件监听这批公共单元仍为了 `GetTickCount64/Sleep` 继续引入 `Winapi.Windows`；即使业务逻辑本身不依赖 Windows API，Linux/macOS 构建也会先在这些核心单元上被无谓卡住 | ✅ 已修复 |
| 90 | `src/core/uAtomicWrite.pas`, `tests/TestAtomicWrite.pas` | `uAtomicWrite.pas` 虽然已经通过 `{$IFDEF}` 避开了直接炸编译，但实现仍显式依赖 `Winapi.Windows` 且把 `MoveFileExW/MoveFileW` 逻辑重复了三遍；公共写盘单元继续背着 Windows-only 引入点，也增加后续 Linux/macOS 维护成本 | ✅ 已修复 |
| 91 | `src/core/uSyncthingProcess.pas`, `src/core/uTaskManager.pas`, `Tests/TestSyncthingManagement.pas` | `uSyncthingProcess.pas` 公开接口仍直接暴露 `DWORD/THandle` 并无条件依赖 `Winapi.Windows` / `TlHelp32` / `PsAPI`；主程序又会无条件引用该单元，导致 Linux/macOS 主程序 bring-up 仍会在 Syncthing 进程管理处卡死，且任务管理失败时只会误报“未找到 syncthing.exe” | ✅ 已修复 |

### 修复详情

#### #78 Google Drive 仅有客户端单元，未真正进入云任务主流程 (2026-03-25)
- **问题**:
  - `uGoogleDriveClient.pas` 已存在，但没有对齐当前 `ICloudStorage` / `ICloudStorageResumable` 契约
  - 工厂、任务表单、任务持久化与执行路径都未识别 `Google Drive`
  - 结果是代码仓里“有 Google Drive 文件”，但用户无法在产品中真正使用它
- **修复**:
  - 重写 `uGoogleDriveClient.pas`，补齐 OAuth、列表、下载、上传、删除、复制、建目录与辅助方法
  - `uCloudStorageFactory.pas` 新增 `cstGoogleDrive` 注册与 JSON 创建分支
  - `uNewCloudTaskForm.pas` 新增 Google Drive Provider、授权 / 粘贴 Code / 测试连接流程
  - `uTaskManager.pas` 新增 Google Drive 任务配置的读写、加密保存与执行分支
  - 新增 `Test_Factory_IsSupported_GoogleDrive`、`Test_Factory_CreateFromJSON_GoogleDrive`、`Test_CloudTaskForm_LoadTaskData_GoogleDrive`
- **结果**: Google Drive 已正式接入云任务主流程；定向回归 `TestCloudStorage = 7/7`、`TestUIForms = 30/30`、`TestTaskManager = 27/27`

#### #79 ConnectionManager 的 WebRTC 路径只是占位 (2026-03-25)
- **问题**:
  - `Connect` 在 TCP 失败后只把 `ConnectionType` 临时标成 `ctWebRTC`，并没有真实 signaling / offer / answer / 打洞过程
  - `FindBestConnection` 只要看到 `WebRTCAvailable=True` 就会返回 `ctWebRTC`，即使本地根本没有 signaling 配置
  - 文档与代码都保留了 WebRTC 入口，但实际后端不可用
- **修复**:
  - `uConnectionManager.pas` 新增 `LocalDeviceID`、`SignalingServerURL`、`SignalPollInterval` 与后台 poll 线程
  - 接入 `TSignalingClient` 与 `TP2PConnection`，完成 offer / answer / poll / hole punching 基础闭环
  - `FindBestConnection` 改为只有在 signaling 已配置时才返回 `ctWebRTC`
  - `tests/TestTCPTransfer.pas` 新增 `HasWebRTCSignaling`、`WebRTCRequiresSignaling` 与 `Syncthing fallback` 回归
- **结果**: `TConnectionManager` 的 WebRTC 后端不再是伪状态；`TestTCPTransfer.TTestConnectionManager = 11 found / 11 passed / 0 failed`

#### #80 P2P 候选端口可能被错误写成 `0` (2026-03-25)
- **问题**:
  - `TP2PConnection.CreateOffer/CreateAnswer` 在 `DefaultPort := 0` 后直接读取 `FUDPServer.DefaultPort`
  - 当系统自动分配真实端口时，候选中仍可能保留 `0`
  - 远端拿到错误候选后即使 signaling 成功也无法正确打洞
- **修复**:
  - 新增真实绑定端口读取逻辑，优先从 `FUDPServer.Bindings[0].Port` 获取 auto-bind 后端口
  - 本地 host candidate 与 Offer / Answer 的 `port` 字段统一改用真实 bound port
  - signaling client 补上 register、URL 规范化与短超时设置
- **结果**: P2P signaling 载荷中的端口不再停留在 `0`，打洞前提条件恢复正确

#### #81 核心 bring-up 路径仍被 Windows-only 依赖卡住 (2026-03-25)
- **问题**:
  - PKCE 随机数、本机 IP、浏览器/文件打开、主机名 / 用户名读取等基础路径仍绑定 Windows 专有 API
  - 即使业务层还没完全移植，Linux/macOS 也会先在这些基础工具上卡死
- **修复**:
  - `uOAuthPKCE.pas` 改为使用 `UniBase.Crypto.TRandomGenerator`
  - `uPlatformUtils.pas` 增加 macOS/Linux 的 `OpenURL`、`OpenFile`、`GetHostName`、`GetUserName` 分支
  - `uConnectionManager.pas`、`uSTUNClient.pas` 统一改走 `IdStack.GStack.LocalAddress`
- **结果**: Linux/macOS 的首轮 bring-up 不再先被这些基础工具阻塞；剩余平台工作已移交到 `tasks.md`

#### #82 屏幕共享主流程未真正进入 WebRTC/P2P 用户路径 (2026-03-26)
- **问题**:
  - `TConnectionManager` 已具备 signaling/P2P 后端，但 `TSyncScreenShare` 初始化桥接时没有传入 signaling 配置
  - `TSyncthingScreenShareBridge` 仍偏向旧的直连 TCP 逻辑，TCP 失败后不会继续尝试 P2P
  - 设置页缺少 signaling server URL 输入入口，用户无法从产品中启用这条链路
- **修复**:
  - `uSyncScreenShare.pas` 在创建桥接时传入 `LocalDeviceID` 与 `WebRTC.SignalingServerURL`
  - `uSyncthingRelay.pas` 为 `TSyncthingScreenShareBridge` 增加 signaling client、P2P transport、poll 线程、presence 注册与 TCP -> WebRTC/P2P 回退逻辑
  - `uSettingsForm.pas` 新增 WebRTC signaling URL 控件及配置读写；`tests/TestScreenShare.pas` 新增桥接默认状态 / signaling 判定回归
- **结果**: 屏幕共享正式用户路径已具备“直连 TCP 优先，失败回退 WebRTC/P2P”的基础闭环；定向回归 `TestScreenShare = 33/33`

#### #83 P2P 已显示连接成功，但数据面仍发往错误端口 (2026-03-26)
- **问题**:
  - hole punching 阶段通过 `FUDPClient` 发送探测包，其源端口与 `FUDPServer` 监听端口并不一致
  - 对端收到探测包后会把 `ABinding.PeerPort` 记录为已选候选端口，后续数据面却由 `FUDPServer.SendBuffer` 发往这个临时 client 端口
  - 结果是 `Connected=True`，但真实业务数据并不能抵达对端
- **修复**:
  - `uP2PConnection.pas` 改为使用已监听的 `FUDPServer` socket 发送 hole punching 数据包，确保打洞端口与数据面端口一致
  - 增加 `UseStun` 开关，允许测试稳定跳过外网 STUN 依赖
  - `tests/TestTCPTransfer.pas` 新增本地 `hole punching + data` 成功回归，验证 `offer -> answer -> connected -> send/receive` 完整闭环
- **结果**: 本地 P2P 不再出现“连接成功但无法传数据”的假连接；定向回归 `TestTCPTransfer = 33/33`

#### #84 Relay 设备仍回落到通用“连接失败”，用户无法判断下一步 (2026-03-26)
- **问题**:
  - `TSyncthingScreenShareBridge.ConnectToDevice` 已能识别 `relay://` 地址，但最终失败时仍统一回落到 `ScreenShare.ConnectFailed`
  - `uScreenShareForm.pas` 的设备列表只区分“直连/中继”，没有告诉用户当前中继设备是否具备 signaling/P2P 回退条件
  - 未配置信令时，点击中继设备仍会创建观看窗口并进入必然失败的连接路径；已配置信令但回退失败时，观看端也只显示通用失败
- **修复**:
  - `uSyncthingRelay.pas` 新增 relay-aware 设备标签辅助函数与 `LastConnectError`，无 signaling 时直接返回“需配置信令”，有 signaling 时记录“尝试 WebRTC/P2P 回退”并在失败时返回专用原因
  - `uScreenShareForm.pas` 在设备列表中区分“中继，尝试 WebRTC/P2P”与“中继，需配置信令”，并在未配置信令时阻止创建观看窗口
  - `uScreenViewerForm.pas` / `uSyncScreenShare.pas` 改为透传桥接层的明确失败原因，避免 Relay 场景只看到笼统失败
  - `langs/*.ini`、`langs/import_i18n.sql` 补齐新增文案，`uLanguageImporter.pas` 提升到 `2.1` 强制刷新，`tests/TestScreenShare.pas` 新增 relay 标签 / 失败原因回归
- **结果**: 屏幕共享在 Relay 场景下已具备明确回落策略与可见失败原因；定向回归 `TestScreenShare = 35/35`、`TestUIForms = 30/30`、`TestTCPTransfer = 33/33`

#### #85 非 Windows 目标会先在屏幕/音频采集单元上编译失败 (2026-03-26)
- **问题**:
  - `uScreenCapture.pas` 在接口层直接暴露 `HWND`、`Winapi.*` 与 `Vcl.Graphics`，`uAudioCapture.pas` 直接依赖 `MMSystem`
  - `uSyncScreenShare.pas` / `uScreenShareServer.pas` 默认假定屏幕捕获、音频采集、音频播放都可用，没有平台能力判断
  - 结果是 Linux/macOS bring-up 还没进入业务逻辑前，就会先被这些单元的编译/运行期假设卡住
- **修复**:
  - `uScreenCapture.pas` 新增 `TCaptureWindowHandle` 与 `IsSupported`，并为非 Windows 提供可编译 stub，实现“先编过、再显式降级”
  - `uAudioCapture.pas` 为 `TAudioCapture` / `TAudioPlayer` 增加 `IsSupported`，非 Windows 下返回明确 unsupported
  - `uSyncScreenShare.pas` / `uScreenShareServer.pas` 启动广播、音频采集、音频播放前先检查能力，非 Windows 下记录明确提示并停止进入不支持路径
  - `langs/*.ini`、`langs/import_i18n.sql` 补齐平台降级文案，`uLanguageImporter.pas` 提升到 `2.2`，`tests/TestScreenShare.pas` 新增平台能力判定回归
- **结果**: 非 Windows 目标不再先被屏幕/音频采集单元卡死在编译层；当前状态已推进到“可编译 + 明确降级”，真实跨平台实现仍留待后续阶段

#### #86 非 Windows 构建仍会被 `uSyncthingRelay` 的直连 TCP 实现卡死 (2026-03-26)
- **问题**:
  - `TDirectConnection` 在接口和实现两侧都直接绑定 `Winapi.Winsock2`
  - 即使上层已接受“非 Windows 下先降级”的策略，`INVALID_SOCKET`、`recv`、`send`、`accept` 这些符号仍会单独阻止 Linux/macOS 编译
  - 结果是屏幕共享链路已经拆掉了屏幕/音频采集阻塞点，但网络直连层仍是新的单点阻塞
- **修复**:
  - `uSyncthingRelay.pas` 将 socket 句柄抽象为 `TDirectSocketHandle`，并为 `TDirectConnection` 增加 `IsSupported`
  - Windows 下继续使用现有 Winsock 实现；非 Windows 下改为显式记录 `ScreenShare.DirectTCPUnsupported` 并返回明确降级结果
  - 原先依赖 `Winapi.Windows.Sleep` 的轮询点统一切换为 `TThread.Sleep`，避免继续引入 Windows-only API
  - `langs/*.ini`、`langs/import_i18n.sql` 补齐文案，`uLanguageImporter.pas` 提升到 `2.3`，`tests/TestScreenShare.pas` 新增 `TDirectConnection.IsSupported` 回归
- **结果**: `uSyncthingRelay` 不再作为 Linux/macOS 的单独编译阻塞点；当前直连 TCP 仍是“可编译 + 明确 unsupported”，不是已完成的跨平台实现

#### #87 屏幕共享协议/P2P 路径仍残留 WinAPI 绑定与假可用分支 (2026-03-26)
- **问题**:
  - `uScreenShareProtocol.pas` 虽是纯协议单元，但仍通过 `Winapi.Windows.GetTickCount64` 生成时间戳
  - `uSyncScreenShare.pas` 的主播端光标广播仍直接依赖 `GetCursorPos`，`uScreenShareServer.pas` 对外接口仍暴露 `HWND`
  - `uP2PScreenShare.pas` 在非 Windows 下连接成功后仍可能继续尝试屏幕采集/音频播放，形成“编译过了但路径假可用”的残余问题
- **修复**:
  - `uScreenShareProtocol.pas` 改为跨平台 tick helper，去掉 `Winapi.Windows` 依赖
  - `uSyncScreenShare.pas` 改用 FMX `IFMXMouseService.GetMousePos` 获取光标位置，并统一使用 `TThread.Sleep`
  - `uScreenShareServer.pas` 对外窗口句柄参数改为 `TCaptureWindowHandle`，移除剩余 Windows-only 绑定
  - `uP2PScreenShare.pas` 补屏幕/音频能力检查，非 Windows 下明确记录 unsupported，而不是继续进入采集/播放路径
- **结果**: 屏幕共享链路又清掉一批残余 Windows 编译绑定；当前 Linux/macOS 状态仍是“更多单元可编译 + 更明确降级”，不是 WebRTC/P2P/Relay 运行期已完成

#### #88 屏幕共享 UI 仍把 unsupported 功能显示成可点击 (2026-03-26)
- **问题**:
  - `uScreenShareForm.pas` 在非 Windows 下仍默认展示可用的广播按钮、采集源刷新、帧率/质量调节和音频开关
  - `uScreenViewerForm.pas` 的“置顶”按钮在非 Windows 下依然可见，但点击后没有任何真实平台行为
  - 结果是底层虽然已经显式降级，UI 层却继续制造“功能似乎可用”的错误预期
- **修复**:
  - `uScreenShareForm.pas` 按 `TScreenCapture.IsSupported` / `TAudioCapture.IsSupported` 禁用广播相关控件，并在非 Windows 下显式显示 `ScreenCaptureUnsupported`
  - `uScreenViewerForm.pas` 将“置顶”按钮限制为仅 Windows 可见
  - `Tests/TestUIForms.pas` 新增平台能力 UI 回归，验证广播控件和置顶按钮会跟随平台能力变化
- **结果**: 屏幕共享 UI 与底层降级语义已对齐；当前 Linux/macOS 仍是“显式 unsupported + compile-safe”，不是功能已完成

#### #89 任务管理/快传/Syncthing API 公共单元仍残留无谓 WinAPI 绑定 (2026-03-26)
- **问题**:
  - `uTaskManager.pas` 的销毁日志和 Syncthing 就绪等待仍使用 `GetTickCount64/Sleep`
  - `uQuickShareManager.pas` 与 `uSyncthingAPI.pas` 的后台轮询只为了 `Sleep` 继续依赖 `Winapi.Windows`
  - 这些单元都在主程序公共路径里，即使核心业务本身未使用 Windows 专有能力，也会先形成 Linux/macOS 编译阻塞
- **修复**:
  - `uTaskManager.pas` 新增跨平台 tick helper，并将等待逻辑统一切到 `TThread.Sleep`
  - `uQuickShareManager.pas` 与 `uSyncthingAPI.pas` 统一改用 `TThread.Sleep`
  - 三个单元均移除了对 `Winapi.Windows` 的直接依赖
- **结果**: 主程序公共路径又清掉一批无谓的 Windows-only 绑定；当前仍未完成的是 `uSyncthingProcess`、系统托盘等真正的平台能力，不是这些模块已经 fully cross-platform

#### #90 `uAtomicWrite` 仍保留 WinAPI 单元依赖与重复替换逻辑 (2026-03-26)
- **问题**:
  - `uAtomicWrite.pas` 仍通过 `uses Winapi.Windows` 引入 `MoveFileExW/MoveFileW`
  - 同一段“临时文件替换正式文件”的逻辑在 `WriteAllText` / `WriteAllBytes` / `SaveStringList` 中重复了三次
  - 这虽然不是新的主编译阻塞，但会让公共写盘单元继续背着 Windows-only 引入点，也让后续非 Windows bring-up 难以继续收口
- **修复**:
  - 为 `uAtomicWrite.pas` 新增统一的 `ReplaceTempFile` 辅助函数，收拢三处重复替换逻辑
  - Windows 下改为直接声明 `MoveFileExW/MoveFileW` 外部符号，移除对 `Winapi.Windows` 单元的直接依赖
  - 非 Windows 下改走 rename-based 替换路径，并在失败时做最小 fallback 清理
- **结果**: `uAtomicWrite` 不再额外把 `Winapi.Windows` 带进公共路径；`TestAtomicWrite = 9/9`

#### #91 `uSyncthingProcess` 仍会把非 Windows 主程序卡死，并误报“未找到 syncthing.exe” (2026-03-26)
- **问题**:
  - `uSyncthingProcess.pas` 的接口层仍直接暴露 `DWORD/THandle`，实现层无条件依赖 `Winapi.Windows` / `TlHelp32` / `PsAPI`
  - `OmniSync.dpr` 与 `uTaskManager.pas` 会无条件引用该单元，导致 Linux/macOS bring-up 继续在 Syncthing 进程管理这里卡死
  - `uTaskManager.pas` 在 `FindSyncthing=False` 时只会记录 `SyncthingNotFound`，即使真实原因是“当前平台还不支持进程管理”，用户也看不到明确提示
- **修复**:
  - `uSyncthingProcess.pas` 引入跨平台的 `TSyncthingProcessID` / `TSyncthingProcessHandle`，把 Windows 进程发现 / 启动 / 停止逻辑收进 `{$IFDEF MSWINDOWS}` 分支
  - 为非 Windows 新增 compile-safe stub、常见安装路径探测与明确 unsupported 错误文案；当前策略是“允许编译、允许连接已运行 API，但不假装已经移植了进程管理”
  - `uTaskManager.pas` 现在会优先检查 Syncthing API 是否已运行，并透传 `TSyncthingProcess.LastError`；失败时不再一律误报“未找到 syncthing.exe”
  - `Tests/TestSyncthingManagement.pas` 新增 `IsSupported` 平台能力回归；同时把完整集成用例在非 Windows 下改为显式降级，不再把 compile-safe 目标跑成假失败
- **结果**: `uSyncthingProcess` 不再作为 Linux/macOS 主程序 bring-up 的直接编译阻塞点；当前仍未完成的是非 Windows 的真实进程管理和完整集成释放链路，不是 Syncthing 已 fully cross-platform

---

## v1.1.1-dev 设备管理器 i18n 回退与 UIForms 扩充 (2026-03-25)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 77 | `src/forms/uDeviceManagerForm.pas`, `tests/TestUIForms.pas` | 设备管理器默认设备名、预览和校验提示仍直接调用 `T(...)` / `TFmt(...)`；当翻译表未及时刷新时，新增设备会显示 `DeviceManager.DeviceDefaultNameFmt` 等资源键，新增 UIForms 用例也无法稳定通过 | ✅ 已修复 |

### 修复详情

#### #77 设备管理器缺省文案在升级后可能显示资源键 (2026-03-25)
- **问题**:
  - `uDeviceManagerForm.pas` 在标题、按钮、输入提示、预览状态、校验提示和默认设备名生成上仍直接调用 `T(...)` / `TFmt(...)`
  - 升级后如果数据库翻译尚未刷新，设备管理器会直接显示 `DeviceManager.*` 资源键
  - `GetNewDevice` 的默认设备名会退化成 `DeviceManager.DeviceDefaultNameFmt`，`TestUIForms` 新增设备管理器用例因此失败
- **修复**:
  - 设备管理器单元新增本地 `Tr/TrFmt` 回退，缺翻译时统一回退到可读英文
  - 将默认设备名、预览标签、状态文案、输入提示、错误提示与删除确认全部切换到回退安全路径
  - `tests/TestUIForms.pas` 新增 3 个设备管理器无网络 UI 回归，覆盖列表加载、默认名称/地址和新增后清空输入框
- **结果**: 设备管理器在“翻译表未刷新”的升级场景下不再暴露资源键；定向回归更新为 `TestUIForms.TTestUIForms = 29 found / 29 passed / 0 failed`，组合回归为 `56 found / 56 passed / 0 failed`

---

## v1.1.1-dev 对话框 i18n 回退与语言导入刷新 (2026-03-25)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 76 | `src/forms/uRemoteCommandDialog.pas`, `src/forms/uRemoteSyncModeDialog.pas`, `src/core/uLanguageImporter.pas`, `langs/import_i18n.sql`, `tests/TestUIForms.pas` | 近期新增的对话框按钮/提示文案依赖数据库翻译，但对话框内部直接调用 `T(...)` 且语言导入版本未提升；升级后在翻译表未刷新时，弹窗可能直接显示 `RemoteCommand.CopyButton` 等资源键 | ✅ 已修复 |

### 修复详情

#### #76 对话框新增文案在升级后可能显示资源键 (2026-03-25)
- **问题**:
  - `TRemoteCommandDialog` / `TRemoteSyncModeDialog` 使用裸 `T(...)` 读取文案，翻译表若尚未刷新会直接回显资源键
  - `uLanguageImporter.pas` 的 `LANG_IMPORT_VERSION` 仍停留在旧值，近期新增文案不会自动触发重新导入
  - `langs/import_i18n.sql` 也缺少这轮新增的远程命令与主界面关键文案
- **修复**:
  - 对话框单元新增本地 `Tr/TrFmt` 回退，缺翻译时回退到可读英文
  - `LANG_IMPORT_VERSION` 提升到 `1.9`
  - `langs/import_i18n.sql` 追加 `RemoteCommand.CopyButton`、`RemoteCommand.CommandCopied`、`RemoteCommand.CommandCopyFailed`、`Main.UI.LoadingDevices`、`Main.UI.ScreenShareTargetFmt`、`Main.UI.StatusPanelOpened`
  - `tests/TestUIForms.pas` 新增复制按钮标题断言，验证无翻译回调时仍有可读文本
- **结果**: 对话框新增文案在“数据库翻译未及时刷新”的升级场景下不再回退成资源键；`TestUIForms = 26 found / 26 passed / 0 failed`

---

## v1.1.1-dev 对话框 BuildForm 回归与远程命令复制回补 (2026-03-25)

### 中 (P2) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 74 | `src/forms/uRemoteCommandDialog.pas`, `src/forms/uSimpleConfirmDialog.pas`, `src/forms/uRemoteSyncModeDialog.pas`, `tests/TestUIForms.pas` | 最近提取 `BuildForm` 后仍沿用 `Create` 创建无 `.fmx` 资源的窗体，运行时会触发 `Resource TForm / TRemoteCommandDialogForm not found`，新补的 UI 回归无法执行 | ✅ 已修复 |
| 75 | `src/forms/uRemoteCommandDialog.pas`, `langs/en-US.ini`, `langs/zh-CN.ini`, `tests/TestUIForms.pas` | 远程命令弹窗只有被动展示；若首次复制到剪贴板失败，用户在模态窗口内没有显式重试入口，复制路径仍不完整 | ✅ 已修复 |

### 修复详情

#### #74 BuildForm 提取后触发无资源窗体回归 (2026-03-25)
- **问题**:
  - `TRemoteCommandDialog.BuildForm`、`TSimpleConfirmDialog.BuildForm`、`TRemoteSyncModeDialog.BuildForm` 在提取后仍使用 `Create`
  - 这些窗体没有独立 `.fmx` 资源，定向测试与运行时都会报 `Resource ... not found`
- **修复**:
  - 三类对话框统一改为 `CreateNew`
  - 保持原有布局构建逻辑不变，同时让 `BuildForm` 可被 `TestUIForms` 直接实例化
- **结果**: 对话框 `BuildForm` 路径现可稳定用于自动化回归，`TestUIForms` 中相关 8 个对话框测试恢复可执行

#### #75 远程命令弹窗缺少再次复制入口 (2026-03-25)
- **问题**:
  - 远程命令生成后只在弹窗前尝试一次复制
  - 当首次复制失败或用户想在模态窗口里再次复制时，没有明确的按钮入口
- **修复**:
  - `TRemoteCommandDialog` 改为专用窗体类，新增 `CopyButton`
  - 剪贴板复制成功/失败后会直接回写提示文本，反馈不再停留在首次生成阶段
  - `tests/TestUIForms.pas` 新增复制按钮启用状态回归
- **结果**: 远程命令的复制链路在模态弹窗内闭环；定向回归更新为 `26 found / 26 passed / 0 failed`，`TestTaskManager + TestTaskManagerSmoke + TestUIForms = 53 found / 53 passed / 0 failed`

---

## v1.1.1-dev 主窗体瞬态 UI 状态继续收口 (2026-03-25)

### 中 (P2) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 72 | `src/forms/uMainForm.pas`, `src/forms/uFlashWaitForm.pas`, `tests/TestUIForms.pas` | 设备管理 / 屏幕共享 / 远程同步入口仍缺少统一等待提示接线，`#61` 的修复结论已在文档中存在，但代码路径并未真正落地 | ✅ 已修复 |
| 73 | `src/forms/uMainForm.pas`, `langs/en-US.ini`, `langs/zh-CN.ini` | 主界面快传入口虽已统一到 Overlay，但顶部 / 卡片 / 列表 / 状态面板在打开前仍未完全经同一协调入口收口，旧的异步隐藏动作还有机会误关掉刚重新打开的 Overlay | ✅ 已修复 |

### 修复详情

#### #72 等待提示接线未真正落地 (2026-03-25)
- **问题**:
  - `bugfix.md` 的 `#61` 已记录“等待提示已接入”，但代码里 `TFlashWaitForm` 实际没有调用点，文档领先于实现
  - 设备管理、屏幕共享、远程同步入口在设备读取前仍可能表现为“无响应”
- **修复**:
  - `uMainForm.pas` 新增 `EnsureFlashWaitForm` / `ShowFlashWait` / `HideFlashWait` / `ExecuteDeferredTransientAction`
  - 设备管理、屏幕共享、远程同步入口统一先显示轻量等待提示，再进入各自核心流程
  - `tests/TestUIForms.pas` 新增等待提示文本与居中定位回归测试
- **结果**: `#61` 现已与代码真实状态一致，关键入口具备统一等待反馈；定向测试 `TestUIForms.TTestUIForms = 18 found / 18 passed / 0 failed`

#### #73 Overlay 打开/关闭路径仍有残余分叉 (2026-03-25)
- **问题**:
  - 虽然主界面快传入口已统一到 `Quick Transmit Overlay`，但顶部按钮、设备卡片、设备列表、状态面板回落路径仍各自直连 `ShowTransmitOverlay`
  - 旧的延迟隐藏逻辑在 Overlay 重新打开后仍可能把新窗口一起隐藏
- **修复**:
  - 新增 `OpenQuickShareForDevice` 作为快传入口统一协调方法，先执行 `DismissTransientUI` 再打开 Overlay
  - 将顶部、卡片、列表、状态面板与拖拽入口统一改走 `OpenQuickShareForDevice`
  - `HideTransmitOverlay` 在异步隐藏前增加 `not FOverlayVisible` 判断，避免误关闭重新打开的 Overlay
  - 新增 `LoadingDevices` 本地化文案，补齐这轮等待反馈使用的语言键
- **结果**: 主窗体瞬态 UI 的打开/关闭路径进一步统一，Overlay 重入时不再受旧隐藏动作干扰

---

## v1.1.1-dev 主界面共享入口统一 (2026-03-24)

### 中 (P2) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 69 | `src/forms/uMainForm.pas`, `src/frames/uFrameQuickTransmit.pas` | 主界面设备卡片已走 Overlay，但设备列表与顶部“Quick Share”仍走旧 `TQuickShareForm`，导致快传入口行为分裂且空目标态标题不清晰 | ✅ 已修复 |
| 70 | `src/forms/uMainForm.pas`, `src/forms/uScreenShareForm.pas`, `tests/TestUIForms.pas` | 屏幕共享从设备卡片/列表进入时未携带目标设备上下文，导致打开后仍需重新勾选目标，入口反馈与远程同步/快传不一致 | ✅ 已修复 |
| 71 | `src/forms/uMainForm.pas`, `src/forms/uStatusPanelForm.pas`, `src/frames/uStatusPanelFrame.pas` | 悬浮状态面板虽已存在，但未真正接入主窗体生命周期；状态摘要无法直接展开，且与快传 Overlay 关闭路径分裂 | ✅ 已修复 |

### 修复详情

#### #69 主界面快传入口行为分裂 (2026-03-24)
- **问题**:
  - 设备卡片“快传”已走 `ShowTransmitOverlay(...)`
  - 设备列表与顶部“Quick Share”仍走旧 `TQuickShareForm`
  - 无目标设备时 Overlay 标题缺少默认文案，交互反馈不一致
- **修复**:
  - 设备列表与顶部入口统一改走 `Quick Transmit Overlay`
  - `TFrameQuickTransmit.InitForDevice` 在无目标设备时显示默认标题 `Quick Share`
- **结果**: 主界面快传入口已统一到同一套 Overlay 交互，主界面中对旧快传窗体的直接依赖已移除
- **补充**: 远程命令创建后的“命令生成载荷”已补自动化回归；剪贴板复制与弹窗展示因依赖平台服务 / 模态 UI，保留人工验收

#### #70 屏幕共享入口缺少目标设备上下文 (2026-03-24)
- **问题**:
  - 设备卡片/设备列表点击“屏幕共享”仅能打开窗口，不能预选目标设备
  - 用户进入后仍需手动勾选目标设备，且日志反馈只显示通用“屏幕共享窗口已打开”
- **修复**:
  - `TMainForm.OpenScreenShareForDevice` 改为接收 `ADeviceID/ADeviceName`，卡片与列表入口统一传入设备上下文
  - `TScreenShareForm` 新增 `SelectTargetDevice`，进入后自动预选目标设备并保持单选
  - 新增 `ScreenShareTargetFmt` 文案，打开屏幕共享时可直接反馈目标设备；连接日志改为优先显示设备名
  - 补充 `Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection` 回归测试
- **结果**: 屏幕共享入口已与远程同步/快传保持一致，目标设备反馈更明确；定向测试 `43 found / 43 passed / 0 failed`

#### #71 悬浮状态面板未接入主窗体生命周期 (2026-03-24)
- **问题**:
  - `TStatusPanelForm` / `TStatusPanelFrame` 已存在，但主窗体状态摘要没有入口，用户无法从当前状态直接展开面板
  - Overlay / 状态面板 / 快传拖拽关闭路径分裂，切换页面时瞬态 UI 生命周期不统一
- **修复**:
  - `uMainForm.pas` 新增 `EnsureStatusPanelForm` / `ShowStatusPanel` / `HideStatusPanel` / `RefreshStatusPanel`
  - `LblStatusInfo` 改为可点击入口，点击后打开悬浮状态面板，并通过 `TTaskManager.GetAllTasks` 构建任务摘要
  - `DismissTransientUI` 统一收口为同时关闭状态面板与 `Quick Transmit Overlay`
  - 状态面板快捷按钮与拖拽统一接入当前快传链路：文本优先发送剪贴板文本，图片优先发送剪贴板位图，文件/拖拽回落到 `ShowTransmitOverlay`
  - 补充 `StatusPanelOpened` 本地化文案，并复跑 `TestUIForms + TestTaskManager`
- **结果**: 主窗体状态摘要、悬浮状态面板与快传 Overlay 已纳入同一套瞬态 UI 生命周期；定向测试保持 `43 found / 43 passed / 0 failed`

---

## v1.1.1-dev Syncthing 路径与快传浮动保护 (2026-03-16)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 63 | `src/forms/uSettingsForm.pas`, `src/forms/uMainForm.pas` | 已安装 Syncthing 但路径不在默认位置时提示“未找到 syncthing.exe”，远程同步无法启动 | ✅ 已修复 |

### 中 (P2) — 5 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 64 | `src/forms/uMainForm.pas` | 非快传页面触发“悬浮”会先创建浮动窗再回收，仍可能遮挡后续页面 | ✅ 已修复 |
| 65 | `src/forms/uMainForm.pas` | 点击“远程同步”未先校验 Syncthing 路径，保存路径后同步检查阻塞 UI | ✅ 已修复 |
| 66 | `src/forms/uQuickShareForm.fmx` | 图片快传 Tab 脱离 TabControl，出现左上角图标且点击无效 | ✅ 已修复 |
| 67 | `src/forms/uMainForm.pas` | 运行中缺少明显状态摘要与快捷操作入口，错误原因不直观 | ✅ 已修复 |
| 68 | `src/core/uSyncthingProcess.pas`, `src/core/uTaskManager.pas` | Syncthing 启动失败缺少失败原因，难以定位问题 | ✅ 已修复 |

### 修复详情

#### #63 Syncthing 路径可配置 (2026-03-16)
- **问题**: Syncthing 安装在自定义位置时，默认搜索路径无法找到 `syncthing.exe`，导致远程同步不可用
- **修复**:
  - 设置页新增 Syncthing 路径输入与浏览按钮
  - 保存路径到配置，主窗体初始化与保存设置后立即应用并重新检测/预热
- **结果**: 用户可显式指定 `syncthing.exe` 路径，远程同步可恢复

#### #64 快传浮动误弹 (2026-03-16)
- **问题**: 在非快传页面切换“悬浮”时仍会先创建浮动窗，造成闪现或遮挡
- **修复**: Dock 切换前置拦截，非快传页面直接回退到停靠并退出
- **结果**: 快传浮动仅在快传页面生效，不再影响其它导航页面

#### #65 远程同步入口路径校验 + 保存阻塞 (2026-03-16)
- **问题**:
  - 进入“远程同步”未校验 `syncthing.exe` 路径，导致用户在不可用状态仍进入流程
  - 设置页保存后同步检查在 UI 线程执行，存在卡顿/假死风险
- **修复**:
  - 进入远程同步前先检查路径有效性，无效则询问是否立即配置
  - 保存设置仅更新路径配置，不在 UI 线程做同步检查
- **结果**: 远程同步入口行为一致，保存路径不再引发卡顿

#### #66 图片快传 Tab 点击无效 (2026-03-16)
- **问题**: 图片快传 Tab 脱离 TabControl，表现为左上角独立图标，点击无反应
- **修复**: 重排 `uQuickShareForm.fmx`，将 TabImage 与历史面板正确挂入 LayoutContent/TabControl
- **结果**: 图片快传 Tab 正常显示与切换

#### #67 顶部状态面板与快捷操作 (2026-03-16)
- **问题**: 局域网同步/远程同步异常只在日志中可见，用户不清楚当前状态与操作入口
- **修复**: 顶部新增状态摘要面板，显示最新错误/警告或任务摘要，并提供“日志/同步/配置”快捷操作
- **结果**: 状态可见性增强，出错时能快速定位与处理

#### #68 Syncthing 启动失败原因缺失 (2026-03-16)
- **问题**: 启动失败只显示“启动失败”，不包含系统错误信息
- **修复**: Syncthing 进程记录 `LastError`，TaskManager 日志输出带原因的失败信息
- **结果**: 日志可直接看到失败原因（找不到文件、权限问题等）

## v1.1.1-dev 悬浮面板关闭回归 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 60 | `src/frames/uStatusPanelFrame.pas`, `src/forms/uMainForm.pas` | 悬浮面板 X 点击关闭容易被拖拽逻辑抢占，关闭后应用激活时主窗体会被意外拉起 | ✅ 已修复 |

### 修复详情

#### #60 悬浮面板关闭被抢占/主窗体意外显示 (2026-03-14)
- **问题**:
  - 关闭按钮区域点击可能被拖拽逻辑抢占，导致“点击 X 无法关闭”
  - 主窗体在关闭隐藏后未标记为用户隐藏，应用激活时可能被重新显示，表现为“点击 X 弹出主窗体”
- **修复**:
  - 在拖拽起始检测前过滤关闭按钮区域，避免拖拽占用点击
  - 主窗体关闭进入隐藏流程时设置 `FMainHiddenByUser := True`，避免被激活时意外显示
- **结果**: 点击 X 可稳定关闭悬浮面板，不再意外拉起主窗体

---

## v1.1.1-dev 等待提示与远程设备检查反馈 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 61 | `src/forms/uMainForm.pas`, `src/forms/uFlashWaitForm.pas` | 进入设备/屏幕共享页面与新建远程任务时缺少等待反馈，网络检查过程显得“卡死” | ✅ 已修复 |

### 修复详情

#### #61 导航/新建远程任务缺少等待提示 (2026-03-14)
- **问题**: 点击“新建远程任务”与进入“设备/屏幕共享”页面时，设备检查存在延迟但 UI 无等待提示，用户感知为卡死或无响应
- **修复**:
  - 新增独立 `Flash` 等待窗体（轻量提示）
  - 设备检查与刷新前先显示等待窗体，完成后自动隐藏
- **结果**: 关键网络检查路径可见反馈，交互更清晰

---

## v1.1.1-dev 快传浮动窗口误触发 (2026-03-14)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 62 | `src/forms/uMainForm.pas` | 点击“快传”时仍弹出悬浮窗，且悬浮窗遮挡后续导航页面 | ✅ 已修复 |

### 修复详情

#### #62 快传浮动窗口误触发 (2026-03-14)
- **问题**:
  - 主导航进入快传时仍会弹出悬浮窗
  - 悬浮窗未在离开快传时隐藏，导致后续页面被遮挡
- **修复**:
  - 进入快传页面时强制使用停靠模式，浮动仅由用户点击“悬浮”触发
  - 离开快传页面时隐藏浮动窗体，避免遮挡其它页面
- **结果**: 快传默认停靠主窗体，浮动窗仅在用户显式操作后出现，导航页面不再被遮挡

---

## v1.1.1-dev 远程任务创建与导航显示 (2026-03-14)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 57 | `src/forms/uMainForm.pas` | 导航切换后内容层级异常，右侧区域出现空白 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 58 | `src/forms/uMainForm.pas` | 新建远程任务会阻塞 UI，且“无设备”提示后仍弹出创建对话框 | ✅ 已修复 |

### 修复详情

#### #57 导航切换内容显示异常 (2026-03-14)
- **问题**: 导航切换到统计/日志/设置/设备等页面时，内容区域层级不稳定，右侧可能出现空白
- **修复**: 明确在导航切换时将目标内容控件置顶（任务卡片/空状态/中心 Memo），并确保其他嵌入窗体正确隐藏
- **结果**: 导航切换后内容区域稳定显示，不再出现空白页

#### #58 新建远程任务阻塞与对话框串联 (2026-03-14)
- **问题**: 点击“新建远程任务”时同步检测设备导致 UI 阻塞；设备为空时提示后仍可能弹出创建对话框
- **修复**: 增加创建流程互斥与后台检测，设备检查完成后再在主线程显示对应对话框，并在流程期间禁用按钮
- **结果**: 交互不再卡死，设备为空时仅提示并引导管理设备，不会再误弹创建对话框

---

## v1.1.1-dev 关闭进程残留兜底 (2026-03-14)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 59 | `src/forms/uMainForm.pas` | 关闭主窗体后进程仍残留，无法退出 | ✅ 已修复 |

### 修复详情

#### #59 退出兜底强制终止 (2026-03-14)
- **问题**: 关闭主窗体后，应用有概率卡在退出流程，进程残留在后台
- **修复**: 在 `ScheduleTerminate` 启动退出看门狗，若 3 秒内未结束则调用 `ExitProcess(0)` 强制退出
- **结果**: 关闭后不再残留进程，极端卡死场景下可自动兜底退出

---

## v1.1.1-dev FireDAC 等待光标注册 (2026-03-12)

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 54 | `src/forms/uMainForm.pas` | 启动时可能抛出 “Object factory ... TFDGUIxWaitCursor missing” 异常 | ✅ 已修复 |

### 修复详情

#### #54 FireDAC 等待光标未注册 (2026-03-12)
- **问题**: 未创建 `TFDGUIxWaitCursor` 组件时，FireDAC FMX UI 无法注册等待光标，运行期会抛出对象工厂缺失异常
- **修复**: 在主窗体 `FormCreate` 中创建 `TFDGUIxWaitCursor` 组件并由主窗体持有
- **结果**: 不再出现等待光标对象工厂缺失异常

---

## v1.1.1-dev 悬浮面板与快传标签修复 (2026-03-12)

### 中 (P2) — 2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 55 | `src/forms/uStatusPanelForm.pas`, `src/frames/uStatusPanelFrame.pas`, `src/forms/uMainForm.pas` | 悬浮面板拖拽异常、无法离开主窗体范围、关闭无效，且点击会拉起主窗体 | ✅ 已修复 |
| 56 | `src/forms/uQuickShareForm.fmx` | 快传三个入口打开后的标签/按钮文字存在乱码或表意不清 | ✅ 已修复 |

### 修复详情

#### #55 悬浮面板拖拽/关闭/激活问题 (2026-03-12)
- **问题**:
  - 拖拽逻辑未做按下阈值与松开兜底，导致“未按下也能拖动”的体验
  - 悬浮面板与主窗体关联过强，拖拽被约束到主窗体区域，点击也可能触发主窗体显示
  - 关闭后仍易被重新显示
- **修复**:
  - 增加拖拽阈值与鼠标离开兜底，避免误拖
  - 悬浮面板改为独立窗口实例，取消对主窗体的强关联
  - 收口拖拽区域与尺寸，并保持关闭后不再自动出现
- **结果**: 悬浮面板可正常拖动、可关闭且不再自动拉起主窗体

#### #56 快传标签乱码 (2026-03-12)
- **问题**: 快传界面中部分标签/按钮仍含 emoji 或非统一编码字符串，导致显示异常或乱码
- **修复**: 将文本统一改为兼容的编码形式，避免乱码
- **结果**: 快传三个入口打开后的界面文本正常显示

---

## v1.1.1-dev 退出卡死与远程任务设备入口 (2026-03-11)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 52 | `src/forms/uMainForm.pas`, `src/core/uTaskManager.pas` | 点击退出/关闭时 UI 卡死，窗口无法及时隐藏或退出 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 53 | `src/forms/uNewRemoteTaskForm.pas`, `src/forms/uNewRemoteTaskForm.fmx`, `src/forms/uMainForm.pas` | 新建远程任务缺少设备管理入口，用户无法补充远程机器列表 | ✅ 已修复 |

### 修复详情

#### #52 退出/关闭卡死 (2026-03-11)
- **问题**: 退出流程在 UI 线程做大量同步清理（任务管理器、队列线程等待等），导致点击关闭后长时间无响应
- **修复**:
  - 新增快速退出路径：`PrepareForShutdown` 先隐藏并停止回调，触发 `BeginShutdown` 发送取消信号
  - 退出时跳过重型析构（`TTaskManager`、`TQuickShareManager`），避免 `WaitFor` 阻塞
  - `ScheduleTerminate` 改为无条件排队 `Application.Terminate`，确保退出链路继续推进
- **结果**: 关闭/退出应立即隐藏主窗体并继续退出；仍需用户侧验证实际卡死是否消失

#### #53 远程任务缺少设备入口 (2026-03-11)
- **问题**: 新建/编辑远程任务仅展示设备列表，缺少直达设备管理入口，导致无法在流程内添加远程机器
- **修复**:
  - 远程任务表单新增“设备管理”按钮，打开设备管理对话框并刷新设备列表
  - 保留已勾选设备后再刷新，避免用户选择丢失
  - 表单布局重排，避免说明文字遮挡设备列表
- **结果**: 可在新建/编辑远程任务时直接管理远程设备并完成选择

---

## v1.1.1-dev 局域网同步卡死 (2026-03-11)

### 高 (P0) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 51 | `src/core/uTaskManager.pas`, `src/core/uNetworkRecovery.pas`, `src/core/uSyncEngine.pas` | 局域网同步任务在运行/停止时偶发“程序卡死”，用户无法继续操作 | ✅ 已修复 |

### 修复详情

#### #51 局域网同步卡死 (2026-03-11)
- **问题**:
  - 本地任务完成/进度/日志回调被派发到 `TThread.Queue(TThread.CurrentThread, ...)`，队列永远不会被主线程消费，导致状态与清理逻辑卡住
  - 网络路径不可达时 `CheckAndWaitIfNeeded` 使用 `Sleep` 阻塞且不响应取消，用户点击停止也无法打断
- **修复**:
  - 统一将本地任务回调派发到主线程（`TThread.Queue(nil, ...)`）
  - `TNetworkRecovery.CheckAndWaitIfNeeded` 支持可选 `CancelEvent`，等待期改为可中断的 `WaitFor`
  - `uSyncEngine` 将 `FCancelEvent` 传入网络恢复，保证停止可及时生效
- **结果**: LAN 同步任务的停止/切换不再卡住，UI 可恢复响应；仍需人工验收确认

---

## v1.1.1-dev Syncthing config.xml 回退管理 (2026-03-11)

### 高 (P1) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 50 | `src/core/uSyncthingProcess.pas`, `src/core/uSyncthingAPI.pas`, `src/core/uTaskManager.pas`, `tests/TestSyncthingManagement.pas` | 内置 Syncthing 进程在当前环境下可生成 `config.xml` 但 GUI/API 端口并不稳定可达，导致远程任务仅依赖 REST API 时直接落入 `otsError`，无法保证远程同步管理可用 | ✅ 已修复 |

### 修复详情

#### #50 Syncthing GUI/API 不可用时远程管理失败 (2026-03-11)
- **问题**: 远程任务启动与暂停原先强依赖 REST API；当 Syncthing 进程已启动但 GUI/API 未就绪时，`StartRemoteTask` 会直接失败，发布前无法认为远程同步管理已收口
- **修复**:
  - `uSyncthingProcess.pas` 改为按 Syncthing 2.x 官方 `serve` 子命令方式启动，并显式关闭自重启/自动升级
  - `uSyncthingAPI.pas` 增加 `config.xml` 回退读写：读取 device/folder 列表、写入 folder、新增/更新/删除/暂停 folder
  - `uTaskManager.pas` 新增 `EnsureSyncthingProcessReady`，在 API 不可用时走“停进程 -> 改 `config.xml` -> 重启进程”的管理路径
  - `TestSyncthingManagement.pas` 新增远程任务配置落盘回归，直接验证 `config.xml` 中 folder 的启用/暂停状态
- **结果**: Syncthing 管理现改为“API 优先，`config.xml` 回退兜底”；全量测试基线更新为 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`

---

## v1.1.1-dev 存储路径与重复数据收口 (2026-03-10)

### 高 (P1) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 46 | `OmniSync.dpr`, `src/forms/uMainForm.pas`, `src/core/uDatabaseConfig.pas`, `src/core/uTaskManager.pas` | `root.txt`、DataDB 与云任务 JSON 的定位策略不一致；首次启动缺少 `root.txt` 时只有主程序入口兜底，其他路径仍可能回退到非 `data` 目录 | ✅ 已修复 |
| 47 | `D:\_Progs\02Business\UniBase\Core\UniBase.Manager.pas` | UniBase ConfigDB 仍默认落在 RootPath 根目录，违反“所有数据库必须在 /data”要求，且旧版根目录配置库不会自动迁移 | ✅ 已修复 |
| 48 | `src/core/uTaskManager.pas`, `src/core/uSyncDatabase.pas` | 本地任务允许按相同业务键重复写入 `sync_tasks`，历史重复数据不会自动清理，导致任务列表与数据库都可能出现重复项 | ✅ 已修复 |
| 49 | `src/forms/uMainForm.pas`, `src/core/uTaskManager.pas` | 应用启动后只检测 Syncthing 安装状态，不做后台预热；首次进入远程同步/设备管理时仍需额外等待服务启动与连接准备 | ✅ 已修复 |

### 修复详情

#### #46 `root.txt` / DataDB 路径不一致 (2026-03-10)
- **问题**: 主程序只在入口处创建一次 `root.txt`，而 `uMainForm`、`uDatabaseConfig`、`TTaskManager` 对根目录和 `data\` 的解释并不一致，导致不同运行路径下数据库、JSON、UI 展示目录可能分散
- **修复**:
  - 新增 `src/core/uStoragePaths.pas`
  - 统一 `root.txt` 读取、绝对路径规范化、首次缺失自动创建
  - 统一 `data\` 目录解析与自动创建
  - `uTaskManager` 在非 UniBase 环境也统一落 `data\omnisync.db`
- **结果**: OmniSync 运行期的 DataDB、云任务 JSON 与目录显示逻辑已收口到同一套 `RootPath\data\` 规则

#### #47 UniBase ConfigDB 未落入 `data\` (2026-03-10)
- **问题**: `TUniBaseManager.DoLocateConfigDB` 原先优先使用 `RootPath\{AppName}Config.db`，导致 `OmniSyncConfig.db` 落在根目录，不符合当前发行要求
- **修复**:
  - `DoLocateConfigDB` 改为优先使用 `RootPath\data\{AppName}Config.db`
  - 自动创建 `RootPath\data\`
  - 若发现旧的根目录配置库，则启动时自动迁移到 `data\`
  - 若仅 `%APPDATA%` 目录存在旧配置库，则复制到 `data\`
- **结果**: ConfigDB 与 DataDB 现已统一落在 `data\`，旧版配置也会自动迁移

#### #48 本地任务重复数据未收口 (2026-03-10)
- **问题**: `AddLocalTask` / `UpdateLocalTask` 不检查业务重复，`sync_tasks` 表也缺少针对任务业务键的唯一约束；已有重复任务不会在升级时清理
- **修复**:
  - 在 `uTaskManager.pas` 中新增路径归一化与重复业务键判定
  - 新增/编辑本地任务时，重复任务不再写入数据库
  - 在 `uSyncDatabase.pas` 中为 `sync_tasks` 增加重复清理 SQL 与唯一索引
  - 新增 `TestStoragePaths` 与 `TestTaskManager` 重复任务回归测试
- **结果**: 现有重复 `sync_tasks` 会在建表阶段清理，新重复任务无法再写入；后续全量测试基线已继续更新到 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`

#### #49 应用启动后未预热 Syncthing (2026-03-10)
- **问题**: 主程序启动时只记录“Syncthing 已安装”，并不会主动进入连接准备流程；用户若直接打开远程同步功能，首次等待成本仍暴露在交互路径上
- **修复**:
  - `TTaskManager` 新增后台预热线程，启动后异步执行 `EnsureSyncthingConnected`
  - `TMainForm.CheckSyncthingStatus` 在检测到已安装后立即触发该预热
  - 为预热线程增加析构回收，并让连接准备轮询在 `FIsDestroying=True` 时及时退出
- **结果**: 发布目录启动后已可自动拉起 `syncthing.exe`，远程同步功能进入前的准备时间明显前移到启动阶段

---

## v1.1.1-dev 测试稳定性与 Syncthing 管理收口 (2026-03-10)

### 高 (P1) — 7 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 39 | `tests/TestAsyncLogger.pas`, `tests/TestTaskManager.pas`, `tests/TestTaskManagerSmoke.pas` | DUnitX 退出期出现 AV/挂起，根因是 `TestAsyncLogger` 使用 PPL 线程池叠加全局 Logger 状态污染，导致大前缀回归不稳定 | ✅ 已修复 |
| 40 | `src/core/uTaskManager.pas` | 本地任务自动启动后，`TTaskManager.Destroy` 未等待工作线程退出，也无法清理其遗留的主线程队列回调，导致组合测试卡住或退出期异常 | ✅ 已修复 |
| 41 | `src/core/uSyncthingProcess.pas` | OmniSync 附着到外部已运行 Syncthing 后，`Stop/Destroy` 仍会关闭该外部实例，存在误停风险 | ✅ 已修复 |
| 42 | `src/core/uTaskManager.pas` | 首次启动时先读 API key、后启动 Syncthing，`config.xml` 尚未生成时远程管理直接失败 | ✅ 已修复 |
| 43 | `src/core/uSyncthingAPI.pas` | 事件监听停止路径仍使用 `TerminateThread`，并将回调排到 `nil` 队列，退出阶段存在 UAF/资源泄漏风险 | ✅ 已修复 |
| 44 | `src/core/uTaskManager.pas`, `src/core/uSyncthingAPI.pas` | 远程任务启动一律 `AddFolder`，已有 folder 无法恢复/更新；暂停时若缓存未刷新会找不到目标 folder | ✅ 已修复 |
| 45 | `package_release.ps1` | 发布包缺少 `sk4d.dll`，且未携带 Syncthing 回退 zip；生成的发布包存在“可编译但无法稳定分发”的风险 | ✅ 已修复 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 34 | `uQuickShareManager.pas` | 高频场景逐条 `TThread.Queue` 导致 UI 消息队列积压，日志/进度/接收事件抖动明显 | ✅ 已修复 |

### 修复详情

#### #39 测试退出期 AV / 挂起 (2026-03-10)
- **问题**: `TestAsyncLogger.Test_ConcurrentLogging` 使用 `TTask.Run` / 默认线程池；与其他夹具共享全局 `Logger` 后，测试进程在退出或大前缀组合时出现不稳定 AV/挂起
- **修复**:
  - `TestAsyncLogger` 改为显式 `TThread.CreateAnonymousThread`
  - 线程统一 `WaitFor` 后再 `Free`
  - 测试前后显式切换为文件 + 内存日志目标，并清理内存缓冲
  - `TestTaskManager` / `TestTaskManagerSmoke` 增加 quiet logger 配置，避免夹具间互相污染全局日志器状态
- **结果**: 定向回归已连续验证到 `111 passed`，测试退出期 AV 明显收敛

#### #40 `TTaskManager` 工作线程生命周期未收口 (2026-03-10)
- **问题**: 本地任务自动启动后，后台线程继续执行；`TTaskManager.Destroy` 仅发取消信号但不跟踪/等待线程退出，相关 `TThread.Queue` 回调会在后续 `WaitFor` 或队列泵阶段暴露为卡住/异常
- **修复**:
  - 新增本地任务工作线程跟踪字典
  - 主线程回调改为与当前工作线程关联，允许按线程精确 `RemoveQueuedEvents`
  - `TTaskManager.Destroy` 在释放实时资源前先回收本地任务工作线程
- **结果**:
  - `TestTaskManagerSmoke + TestThumbnailGenerator`、扩大前缀组合以及全量 `OmniSyncTests.exe` 均恢复通过
  - 在加入 `TestSyncthingManagement` 并完成 Syncthing 管理修复后，最新基线为 `316 found / 313 passed / 3 ignored / 0 failed / 0 errored`

#### #41 Syncthing 外部实例误停 (2026-03-10)
- **问题**: `TSyncthingProcess.Start` 允许附着到已运行的 `syncthing.exe`，但 `Stop` / `Destroy` 不区分“OmniSync 启动”与“外部已运行”，会把外部实例一并关停
- **修复**:
  - 新增进程归属标记 `OwnsProcess`
  - 仅对 OmniSync 自己启动的 Syncthing 执行优雅关闭或强制终止
  - 对外部实例只做句柄脱离，不再按进程列表兜底杀进程
- **结果**: OmniSync 现可安全接管外部已运行 Syncthing 的状态读取与管理，不会在退出时误杀用户现有实例

#### #42 首次启动 API key 装载顺序错误 (2026-03-10)
- **问题**: `EnsureSyncthingConnected` / `GetSyncthingDevices` 先调用 `LoadApiKey`，再尝试启动 Syncthing；首次运行时 `config.xml` 尚未落盘，导致设备管理与远程任务初始化失败
- **修复**:
  - 新增 `EnsureSyncthingApiReady`
  - 顺序改为：查找 Syncthing -> 启动进程 -> 等待 `/rest/system/ping` 可用 -> 轮询 `config.xml` / API key
  - `GetSyncthingDevices` 与连接逻辑统一复用该准备流程
- **结果**: 首次启动与冷启动路径不再依赖“预先存在的 config.xml”，Syncthing 设备读取与远程任务配置恢复正常

#### #43 Syncthing 事件线程强杀退出 (2026-03-10)
- **问题**: `TSyncthingAPI.StopEventListener` 仍使用 `TerminateThread`；同时事件/错误回调通过 `TThread.Queue(nil, ...)` 派发，导致停止阶段无法按线程清理排队回调
- **修复**:
  - 新增短超时专用事件 GET 请求，避免长轮询退出过慢
  - 停止时改为 `Terminate` + `WaitFor` + `TThread.RemoveQueuedEvents`
  - 事件与错误回调改为绑定到事件线程对象而非 `nil` 队列
- **结果**: Syncthing 事件监听线程现在可预测退出，不再依赖危险的线程强杀

#### #44 远程任务无法恢复已有 folder (2026-03-10)
- **问题**: `StartRemoteTask` 总是直接 `AddFolder`，当 Syncthing 中已存在同 ID folder 时会报错；`StopRemoteTask` 若本地缓存未刷新则可能找不到目标 folder
- **修复**:
  - 启动前先刷新 `GetFolders`
  - 已存在 folder 改为更新路径、标签、设备列表并清除 `paused`
  - 新建成功或更新成功后统一触发 `ScanFolder`
  - `PauseFolder` / `ResumeFolder` 在必要时会主动刷新 folder 列表
- **结果**: 远程任务的“暂停后恢复 / 重开应用后继续管理”路径恢复可用，Syncthing 配置不会再因重复新增而失败

#### #45 发布包缺少运行/回退依赖 (2026-03-10)
- **问题**: `package_release.ps1` 只复制 `OmniSync.exe` 与 `syncthing.exe`；发布 zip 缺少 FMX 运行所需的 `sk4d.dll`，也缺少 Syncthing 的回退压缩包，导致发布包分发稳定性不足
- **修复**:
  - 打包脚本新增必需文件解析与校验
  - 发布包加入 `sk4d.dll`
  - 发布包加入 `syncthing-windows-amd64-v2.0.12.zip`
  - 重新生成 `dist/OmniSync-1.1.1-win64.zip` 并校验 zip 内 `OmniSync.exe` 与当前 Release 可执行文件哈希一致
- **结果**: 当前发布包已补齐启动依赖与 Syncthing 回退资产，启动级冒烟通过

#### #34 `TThread.Queue` 积压 (2026-02-26 / 2026-03-10 收口确认)
- **问题**: `uQuickShareManager` 中日志、错误、接收、进度事件均逐条 `TThread.Queue` 派发，高频场景下 UI 消息泵积压
- **修复**:
  - 新增 `FPendingLogMsgs`、`FPendingErrorMsgs` 等批量缓存
  - 通过 `ScheduleFlushPendingCallbacks` + `FlushPendingCallbacks` 合并派发
  - `DoLog` / `DoError` / `DoReceived` / `DoProgress` 改为批量刷新
- **结果**: 队列风暴问题已关闭，不再作为待办遗留

---

## v1.1.1 UI 修复 (2026-02-22)

子窗体中的 Unicode emoji 字符导致显示乱码，发现并修复以下问题。

### 中 (P2) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 35 | uNewLocalTaskForm.fmx/pas | 标题包含 emoji 字符 🏠，FMX 渲染乱码 | ✅ 已修复 |
| 36 | uNewRemoteTaskForm.fmx/pas | 标题包含 emoji 字符 🌐，FMX 渲染乱码 | ✅ 已修复 |
| 37 | uSettingsForm.fmx, uQuickShareForm.fmx, uDeviceManagerForm.fmx, uSidePanelFrame.fmx | 多处导航标签和标题包含 emoji 字符，FMX 渲染乱码 | ✅ 已修复 |
| 38 | uTaskCardFrame.fmx/pas | 任务卡片尺寸过大 (310x155)，双击无编辑功能 | ✅ 已修复 |

### 修复详情

#### #35-37 Emoji 乱码问题 (2026-02-22)
- **问题**: FMX .fmx 文件中的 Unicode emoji 字符 (如 🏠🌐⚡🖥️) 在运行时显示为乱码
- **修复**: 移除所有窗体标题和导航标签中的 emoji 字符，改用纯英文/拼音标识
- **文件**: uNewLocalTaskForm, uNewRemoteTaskForm, uSettingsForm, uQuickShareForm, uDeviceManagerForm, uSidePanelFrame

#### #38 任务卡片优化 (2026-02-22)
- **问题**: 任务卡片尺寸过大 (310x155)，且双击无响应
- **修复**: 
  - 尺寸调整为 250x110 (高度-30%, 宽度-20%)
  - 添加 OnDblClick 事件处理器，双击卡片弹出编辑界面
- **文件**: uTaskCardFrame.fmx, uTaskCardFrame.pas

---

## v1.1.0-rc.3 安全审计 (2026-02-21)

全面代码审查核心模块（uSyncEngine、uSyncDatabase、uS3Client、uQuickShareManager、uLogger、uPathSecurity、uOAuthPKCE），发现 7 个新问题。

### 严重 (P0) — 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 24 | uOAuthPKCE.pas:30-32 | `Random()` 生成 OAuth PKCE verifier 非加密安全随机数；`Randomize` 多次调用重置种子 | ✅ 已修复 |
| 25 | uSyncEngine.pas:1389, uQuickShareManager.pas:576 | `TerminateThread` 强制终止线程，可能导致死锁、资源泄漏、UAF | ✅ 已修复 |
| 26 | uS3Client.pas:256-262 | DPAPI 加密凭据绑定 Windows 用户/机器，无法跨机器迁移 | ✅ 已修复 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 27 | uPathSecurity.pas:44-48 | 路径遍历检测未处理 URL 编码攻击（`%2e%2e%5c` 等） | ✅ 已修复 |
| 28 | uSyncDatabase.pas:1319-1347 | SQL 事务回滚后未重新抛出异常，调用者无法感知失败 | ✅ 已修复 |
| 29 | uS3Client.pas:578-653 | XML 解析无深度/节点数限制，恶意响应可致 DoS | ✅ 已修复 |
| 30 | 多处 | 空 `except end` 块吞噬异常，隐藏错误，调试困难 | ✅ 已修复 |

### 中 (P2) — 4 个（代码风格）

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 31 | uSyncEngine.pas:251-693 | `SyncOneDirection` 函数超过 400 行，应拆分 | ✅ 已修复 |
| 32 | uSyncEngine.pas 多处 | 魔法数字未定义为常量（`Sleep(2000)`、重试次数等） | ✅ 已修复 |
| 33 | uSyncEngine.pas:812 | `TotalFiles := 0` 从未实际使用 | ✅ 已修复 |
| 34 | uQuickShareManager.pas | 过度使用 `TThread.Queue`，高频场景可能积压 UI 消息队列 | ✅ 已修复 |

### 修复详情

#### #24 OAuth PKCE 随机数安全 (2026-02-21)
- **问题**: 使用 `Random()` + `Randomize` 生成 OAuth PKCE code_verifier，非加密安全
- **修复**: 改用 Windows CryptoAPI 的 `CryptGenRandom` 生成加密安全随机数
- **文件**: `uOAuthPKCE.pas`

#### #25 TerminateThread 危险 (2026-02-21)
- **问题**: `StopRealtime`、`StopQueueProcessor`、`StopWatching` 使用 `TerminateThread` 强制终止线程
- **修复**: 改用 `TThread.WaitFor` 优雅等待线程退出，超时时记录警告日志但不强制终止
- **文件**: `uSyncEngine.pas`, `uQuickShareManager.pas`

#### #26 DPAPI 不可移植 (2026-02-21)
- **问题**: S3 凭据使用 DPAPI 加密，绑定 Windows 用户/机器，无法跨机器迁移
- **修复**: 新增 `UsePortableEncryption` 属性，支持 AES-256-CBC 加密（使用 UniBase.Crypto.TAESCrypto），可跨机器迁移
- **文件**: `uS3Client.pas`

#### #27 路径遍历检测不完整 (2026-02-21)
- **问题**: 未检测 URL 编码的路径遍历攻击（`%2e%2e%5c`、`%2E%5C` 等）
- **修复**: 新增 `HasUrlEncodedTraversal` 和 `DecodeUrlEncoding` 方法，检测前先解码 URL 编码；新增 `SanitizePath` 方法
- **文件**: `uPathSecurity.pas`

#### #28 SQL 事务异常处理 (2026-02-21)
- **问题**: `BatchUpdateFileStates` 事务回滚后未重新抛出异常，调用者不知道失败
- **修复**: 回滚后重新抛出 `EDatabaseException`，记录详细错误信息
- **文件**: `uSyncDatabase.pas`

#### #29 XML 解析 DoS 防护 (2026-02-21)
- **问题**: 解析 S3 响应 XML 无深度/节点数限制，恶意响应可致 DoS
- **修复**: 新增 `SafeParseXML` 辅助函数，限制 XML 大小 (10MB)、节点深度 (20)、子节点数 (10000)；所有 XML 解析函数添加限制
- **文件**: `uS3Client.pas`

#### #30 异常吞噬问题 (2026-02-21)
- **问题**: 多处空 `except end` 块隐藏错误
- **修复**: 为关键位置的空 except 块添加日志记录（uSyncEngine、uTaskManager）
- **文件**: `uSyncEngine.pas`, `uTaskManager.pas`

#### #32 魔法数字 (2026-02-21)
- **问题**: 代码中大量硬编码数字（重试次数、时间阈值、进度百分比等）
- **修复**: 提取为命名常量（`SYNC_SCAN_BATCH_SIZE`、`SYNC_RETRY_COUNT`、`SYNC_PROGRESS_SCAN_MAX` 等）
- **文件**: `uSyncEngine.pas`

#### #33 未使用变量 (2026-02-21)
- **问题**: `Execute` 方法中 `TotalFiles := 0` 从未实际使用
- **修复**: 移除 `TotalFiles` 变量声明及赋值，更新 `SyncOneDirection` 方法签名
- **文件**: `uSyncEngine.pas`

#### #31 超长函数拆分 (2026-02-21)
- **问题**: `SyncOneDirection` 函数约 440 行，包含扫描、复制、状态更新等复杂逻辑
- **修复**: 拆分为多个辅助方法：
  - `LoadFileStateMap`: 加载文件状态映射
  - `DetermineNeedCopy`: 判断是否需要复制文件（含冲突策略）
  - `ExecuteParallelCopy`: 执行并行复制
  - `ExecuteSequentialCopy`: 执行顺序复制
  - `BatchSaveFileStates`: 批量保存文件状态
- **文件**: `uSyncEngine.pas`

---

## v1.1.0-rc.2 代码审查 (2026-02-11)

#### #53 Agent IPC 管道可见但兄弟进程拒绝接入，且 `sys.stop` 不真正退出 (2026-04-03)
- **问题**: 三进程底座初版里，`OmniSync.Agent.exe` 能创建命名管道，但同机兄弟进程通过 `CreateFile` 连接时被 `Access denied` 拒绝；同时 `sys.stop` 只返回成功，实际上不会驱动后台进程退出
- **修复**: `uNamedPipeJsonTransport.pas` 改为显式线程类承载 server loop，并为 named pipe 显式设置本机宽松安全描述符；`uAgentHost.pas` / `uScreenAgentHost.pas` 增加 `StopRequested`，`OmniSync.Agent.dpr` / `OmniSync.ScreenAgent.dpr` 主循环改为真正响应 `sys.stop`
- **文件**: `src/core/uNamedPipeJsonTransport.pas`, `src/agents/uAgentHost.pas`, `src/agents/uScreenAgentHost.pas`, `OmniSync.Agent.dpr`, `OmniSync.ScreenAgent.dpr`
- **结果**: `tests/TestAgentIPC_Smoke.dpr` 已能稳定完成 `sys.ping -> sys.get-info -> sys.stop -> 进程退出` 全链路验证，三进程底座不再停留在“仅可编译”

全量代码审查，覆盖 `src/core/`、`src/forms/`、`src/frames/` 共 55 个 .pas 文件，发现并修复 12 个 bug。

### 严重 (P0) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 1 | uConnectionManager.pas:231,327 | `FillChar` 清零含 `string` 的 record (`TDeviceInfo`/`TConnectionResult`)，破坏引用计数导致内存损坏 | 改为 `Default(T)` |
| 2 | uGlobalHotkeys.pas:433 | `ZeroMemory` 清零含 `string` 的 `THotkeyInfo`，同上 | 改为 `Default(THotkeyInfo)` |
| 3 | uQuickShareManager.pas:1276 | `LoadHistoryFromMRU` 中 `Continue` 前手动 `LJSON.Free`，`finally` 再次 Free 造成 double-free | 移除手动 Free，统一由 finally 处理 |
| 4 | uQuickShareCrypto.pas:232-270 | `EncryptFile` 中扩展名和文件内容复用同一 AES-CBC IV，违反 CBC 安全要求 | 文件内容加密前生成独立 `ContentIV` 并写入，`DecryptFile` 对称读取 |

### 高 (P1) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 5 | uSyncthingRelay.pas:748-758 | `StartServer` 匿名线程 `FreeOnTerminate=True` 且捕获 Self，`Stop` 只 `Sleep(150)` 无法安全退出 | 保存线程引用到 `FAcceptThread`，`FreeOnTerminate:=False`，Stop 中 `WaitFor` |
| 6 | uSyncthingAPI.pas:662-692 | `PauseFolder`/`ResumeFolder` 迭代 `FFolders` 未加锁，与其他线程竞争 | 加 `FLock.Enter/Leave`，`UpdateFolder` 移到锁外调用 |
| 7 | uConnectionManager.pas:418-432 | `Disconnect` 在 `FLock` 内触发 `FOnConnectionStateChange` 回调，回调若再获锁则死锁 | 先在锁内取值，锁外触发回调 |
| 8 | uSyncthingAPI.pas:713 | 事件监听线程错误处理 `TThread.Queue` 捕获 `Self`，`StopEventListener` 超时后引用悬空 (UAF) | 捕获 `FOnError`/`E.Message` 到局部变量 |

### 中 (P2) — 4 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 9 | uConnectionManager.pas:268+ | `Cardinal` + `GetTickCount` 在系统运行 49.7 天后 32 位溢出 | 改为 `UInt64` + `GetTickCount64` |
| 10 | uSyncScreenShare.pas | `FFrameCount` 同时用于关键帧间隔和 FPS 统计，`UpdateStats` 重置导致关键帧间隔错误 | 拆分为 `FFrameCount` (关键帧) + `FStatFrameCount` (统计) |
| 11 | uScreenShareProtocol.pas:397 | `AddData` 中 `Move(AData[0]...)` 当 `AData` 为空时数组越界 | 添加 `if Length(AData) = 0 then Exit` 守卫 |
| 12 | uSyncthingProcess.pas:277-278 | `Stop` 注释"优雅关闭"实则直接 `TerminateProcess`，可致 Syncthing 数据库损坏 | 新增 `TryGracefulShutdown` 先 POST `/rest/system/shutdown`，超时再 fallback |

---

## v1.1.0-rc.2 局域网自动同步审查 (2026-02-11)

审查局域网自动同步全链路：`TTaskManager` → `TSyncTask` → `TFileSystemWatcher` → `TNativeFileWatcher`，发现并修复 5 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 13 | uNativeFileWatcher.pas:274-349 | `WatchThreadProc` 中 `WAIT_TIMEOUT` 后直接 `Continue` 重新调用 `ReadDirectoryChangesW`，但前一次异步 I/O 仍未完成，两个重叠操作共用同一 `FBuffer` 导致内存损坏和通知丢失 | 引入 `PendingIO` 标志，超时后继续等待同一异步操作而非重新发起；退出循环时 `CancelIo` 清理挂起操作 |

### 高 (P1) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 14 | uSyncEngine.pas:974-1048 | 防抖线程每个周期将 `FChangeBuffer` 覆盖到 `LocalChanges`，前一周期收集但未执行的变更被丢弃 | 改用 `AccumulatedChanges: TList<TFileChange>` 累积所有周期的变更，静默期结束后一次性传入 `ExecuteIncremental` |
| 15 | uFileSystemWatcher.pas:285-289 | `OnNativeChange` 将 `nfaRenamedOld`/`nfaRenamedNew` 均映射为 `faModified`，导致重命名后目标端旧文件残留为孤立文件 | `nfaRenamedOld` → `faDeleted`，`nfaRenamedNew` → `faAdded`，正确传播重命名语义 |

### 中 (P2) — 2 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 16 | uSyncEngine.pas:1107-1128 | `StopRealtime` 不等待防抖线程完成，若立即销毁 `TSyncTask` 可能 use-after-free | 新增 `FDebounceStopping` 标志和 `FDebounceFinished: TEvent`，防抖线程检测停止标志后快速退出并发信号，`StopRealtime` 等待事件完成 |
| 17 | uSyncEngine.pas:865-871 | `Pause`/`Resume` 方法为空实现，`TSyncEngine.PauseSync`/`ResumeSync` 调用无效 | `Pause` 停止监控器但保留实例和状态，`Resume` 重新启动监控器，正确更新 `FStatus` |

---

## v1.1.0-rc.2 功能树深度审计 (2026-02-11)

全功能树深度审计，覆盖文件操作、数据库、云存储、快传、屏幕共享、连接管理、任务管理，安全、应用基础设施、UI 共 10 个分支，发现并修复 3 个 bug。

### 严重 (P0) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 18 | uScreenShareClient.pas:278 | 客户端 `ReceiveLoop` 的 `case Cmd` 只处理 `CMD_FRAME`(=2)，服务器还会发送 `CMD_DELTA_FRAME`(=4) 和 `CMD_AUDIO`(=3)。未处理的命令字节导致后续字节流完全失步，屏幕共享在增量帧模式(`FEnableDeltaFrame=True`，默认值)下无法工作。另外，服务器 `BroadcastFrameData` 以原生字节序(LE)写入 TMemoryStream，但客户端 Indy 默认以大端序(BE)读取，字节序不匹配 | 客户端新增 `CMD_DELTA_FRAME` 和 `CMD_AUDIO` 常量和处理分支。增量帧以原生字节序(`ReadBytes`+手动LE解码)读取 `RectCount`/`DataLen`，`Discard` 跳过数据保持协议同步。音频以大端序 `ReadUInt32` 读取后 `Discard` |

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 19 | uFileCopyUtils.pas:406 | `CopyFiles` 中 `TParallel.For` 使用默认 PPL 线程池，完全忽略 `FOptions.MaxParallel` 设置，并发复制数量可能远超用户配置，过载磁盘 I/O | 创建 `TThreadPool` 并调用 `SetMaxWorkerThreads(FOptions.MaxParallel)`，将 Pool 传入 `TParallel.For` 的重载版本 |

### 中 (P2) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 20 | uFileScanner.pas:140 | `EnumerateDirectoryBatch` 递归调用时，子目录中 Callback 设置的 `Continue=False` 无法传播到父级（各层使用独立的局部变量），取消操作只在当前递归深度生效，父级仍继续扫描其他子目录 | 将 `procedure` 改为 `function: Boolean`，返回 `False` 表示中止。递归调用后检查返回值，确保取消信号正确传播到所有父级 |

---

## v1.1.0-rc.2 核心同步引擎优化 (2026-02-11)

核心同步引擎深度优化过程中发现并修复 1 个数据库 bug。

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 21 | uSyncDatabase.pas:387-435 | `file_states` 表缺少 `(task_id, file_path)` 的 UNIQUE 约束，导致 `UpdateFileState` 中的 `INSERT OR REPLACE` 每次都插入新行而非更新已有记录，随运行时间增长表无限膨胀 | 添加 `CREATE UNIQUE INDEX idx_file_states_unique_path ON file_states(task_id, file_path)`；升级时先执行重复数据清理 `DELETE FROM file_states WHERE id NOT IN (SELECT MAX(id) ... GROUP BY task_id, file_path)` |

---

## v1.1.0-rc.2 Agent headless 实时任务状态推进修复 (2026-04-13)

拆分出 `OmniSync.Agent.exe` 后，agent 主循环不再像 GUI 主程序那样天然消费 `TThread.Queue` 回调，导致实时本机同步任务经常长期停在 `preparing`，UI 看起来像“同步一直没有完成”。

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 22 | OmniSync.Agent.dpr / tests\\TestAgentIPC.pas | headless agent 主循环只 `Sleep(25)`，没有 `CheckSynchronize`；本机实时任务启动后的注册/完成收尾依赖 `TThread.Queue`，导致任务状态可能长期卡在 `preparing`，而同步引擎实际上已经开始工作 | 在 `OmniSync.Agent.dpr` 主循环、启动后和退出前补充 `CheckSynchronize(0)` 泵，恢复 headless 进程对 queued callback 的消费；同时新增 `AgentRealtimeLocalTaskLeavesPreparingState` 回归，锁定“实时任务必须离开 preparing”这一行为 |

### 高 (P1) — 1 个

| # | 文件 | Bug | 修复 |
|---|------|-----|------|
| 23 | uFileScanner.pas / uFileSystemWatcher.pas / uNativeFileWatcher.pas / uSyncEngine.pas | 实时局域网同步虽然配置了 `.git/bin/obj/node_modules` 等排除项，但旧逻辑只按“文件名精确匹配”生效，实际上仍会递归扫描整个目录树，导致 `.git\\objects` 被大量扫入，出现 30 多万文件扫描、拒绝访问、`nul` 保留设备路径异常，以及原生 watcher 异常退出后任务仍显示为运行 | 将忽略规则升级为“路径段匹配 + 子树剪枝”，扫描阶段直接跳过被排除目录；新增 Windows 保留设备路径过滤；原生 watcher 补上通知解析保护、连续失败自动重启、失败阈值后自动回退轮询，并把状态变更回传到同步日志 |

## v1.1.1-dev Licensing 迁移代码审阅修复（2026-06-16）

### 严重（P0）2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 173 | `src/core/uDeepSyncUnlock.pas` | `IsUnlocked` 第二分支 `GetUnlockLevel >= ulFollow` 永远为假（`GetUnlockLevel` 只返回 `ulFree` 或 `ulShare`），函数退化为 `IsFullyUnlocked` 别名 | 已修复 |
| 174 | `src/core/uScreenCursorOverlay.pas` | 构造时一次性读 `GetCursorLimit` 到 `FMaxCursors`，PRO 升级后光标上限不刷新，需重启 app 才生效 | 已修复 |

### 中等（P1）3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 175 | `src/core/uDeepSyncUnlock.pas` | `GetStatusText` 包含不可达的 `ulFollow` 分支，`T('Unlock.Follow')` 成为死代码 | 已修复 |
| 176 | `src/core/uDeepSyncUnlock.pas` | `GetCursorLimit` 用 `GetFeatureInt` 走服务器值，与其他 limit 函数的本地常量风格不一致；`SCREENSHARE_*_CURSOR_LIMIT` 常量定义却未使用 | 已修复 |
| 177 | `src/core/uDeepSyncUnlock.pas` | `GetFileSizeLimit` 对 Pro 返回 `0` 表示"无限制"，调用方若当 `Int64` 上限做减法或展示会出错 | 已修复 |

### 修复详情

#### #173 IsUnlocked 逻辑冗余 (2026-06-16)
- **问题**: `IsUnlocked` 实现为 `(FLicensing.GetTier = ltPro) or (GetUnlockLevel >= ulFollow)`，但 `GetUnlockLevel` 只返回 `ulShare`（PRO）或 `ulFree`，永远不会返回 `ulFollow`。因此第二分支只在 `ulShare` 时为 True，已被第一分支覆盖。
- **修复**: `IsUnlocked` 简化为直接调用 `IsFullyUnlocked`，并在注释中标注"若后续引入中间等级需在此补充"。

#### #174 光标上限不随 tier 刷新 (2026-06-16)
- **问题**: `TScreenCursorOverlay.Create` 中 `FMaxCursors := DeepSyncUnlock.GetCursorLimit` 只在构造时读一次。用户付费升级为 PRO 后，必须重启 app 才能使用新的光标上限（5 个），违反"PRO 功能立即生效"的产品承诺。
- **修复**: 将 `FMaxCursors` 字段改为 `FMaxCursorsOverride`（0=无覆盖），`MaxCursors` 改为计算属性，getter 每次实时查询 `DeepSyncUnlock.GetCursorLimit`。setter 保留用于测试/mock 覆盖。

#### #175 GetStatusText 死分支 (2026-06-16)
- **问题**: `GetStatusText` 中 `else if GetUnlockLevel = ulFollow` 分支永远不会执行（根因同 #173）。
- **修复**: 移除 `ulFollow` 分支，仅保留 `ltPro → Unlock.Share` 和 `else → Unlock.Free`。

#### #176 GetCursorLimit 风格不一致 (2026-06-16)
- **问题**: `GetCursorLimit` 用 `FLicensing.GetFeatureInt('screen_share_cursors')` 走服务器下发值，但 `GetHistoryLimit`、`GetFileSizeLimit` 都用本地常量分支。`SCREENSHARE_FREE_CURSOR_LIMIT` / `SCREENSHARE_UNLOCKED_CURSOR_LIMIT` 常量定义了却从未使用。
- **修复**: 统一改为本地常量分支，与其他 limit 函数风格一致。

#### #177 GetFileSizeLimit API 陷阱 (2026-06-16)
- **问题**: `QUICKSHARE_UNLOCKED_FILESIZE_LIMIT = 0`，注释写"0 = 无限"。但调用方如果直接将返回值当 `Int64` 上限使用（做减法、比较、展示），`0` 会被误判为"不允许任何文件大小"。
- **修复**: `QUICKSHARE_UNLOCKED_FILESIZE_LIMIT` 改为 `High(Int64)`，doc 注释更新为"High(Int64) = 无限制"。


## v1.1.3-dev 任务数据契约下沉与 file_states 死数据清理（WO-20260922-0276, 2026-09-23）

### 高（P1）— 3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 178 | `src/forms/uNewLocalTaskForm.pas`, `src/forms/uNewRemoteTaskForm.pas`, `src/forms/uNewCloudTaskForm.pas`, `src/core/uTaskManager.pas`, `src/core/uAgentSupervisor.pas`, `src/core/uAgentSnapshotStore.pas`, `src/agents/uAgentHost.pas` | `TLocalTaskData` / `TRemoteTaskData` / `TCloudTaskData` 三个任务数据契约定义在 FMX 表单单元内，导致 `src/core` 与 `src/agents` 为了引用契约类型被迫 `uses` 表单单元 —— 数据契约被 UI 层绑架，core/agent 无法脱离 FMX 独立编译与测试 | ✅ 已修复 |
| 179 | `src/core/uSyncDatabase.pas` | `file_states` 中"已被排除规则判死"的历史行（如 `*.dcu`、`node_modules/`、`build/` 等规则新增后遗留的旧基线）没有任何清理入口，只能靠 `CleanupStaleRecords` 按 30 天时间一刀切，规则变更造成的死数据会无限期残留并拖慢 keyset 分页扫基线 | ✅ 已修复 |
| 180 | `src/core/uSyncDatabase.pas` | 死数据清理若直接 DELETE 无法人工复核就动手，误删后 `file_states` 是增量同步的唯一基线，丢了就要全仓重扫；而只做预览又不能落地，缺"先预览后删除"的两段式与按任务分批的事务保护 | ✅ 已修复 |

### 修复详情

#### #178 任务数据契约定义在 FMX 表单单元内，core/agent 被迫依赖 UI 层 (2026-09-23)
- **问题**:
  - `TLocalTaskData`（含 `FilterRules` / `UseDefaultExcludes`）定义在 `uNewLocalTaskForm.pas`
  - `TRemoteTaskData` 定义在 `uNewRemoteTaskForm.pas`，`TCloudTaskData` 与 `TCloudTaskDirection` / `TCloudConflictStrategy` 定义在 `uNewCloudTaskForm.pas`
  - `src/core/uTaskManager.pas`、`uAgentSupervisor.pas`、`uAgentSnapshotStore.pas` 与 `src/agents/uAgentHost.pas` 因此全部 `uses` 这三个表单单元
  - 后果：改一个契约字段要连带编译整个 FMX 表单层；headless agent 想只用 core 单元也拖不进 FMX；`Tests/` 下引用契约的夹具也只能通过表单单元间接拿到类型
- **修复**:
  - 新增 `src/core/uTaskContracts.pas` 承载三个契约与两个云方向/冲突策略枚举，字段名与类型逐字保持不变（保证 DB / JSON 序列化兼容），`uses` 只依赖 `System.SysUtils` 与 `uCloudStorageInterface`
  - 三个表单单元删除契约定义，改为 `uses uTaskContracts`
  - 四个 core/agent 单元的表单单元依赖替换为 `uTaskContracts`
  - `uMainForm.pas` 仍保留表单单元（它确实要用表单类），同时显式 `uses uTaskContracts`
  - 为覆盖 "DB→TaskManager→Engine→Agent IPC" 最后一段，将 `TOmniAgentSupervisor.FillTaskFromJSON` 与 `BuildTaskListFromPayload` 从 `private` 提到 `public`（两者均为纯静态无副作用函数，且 `TAgentSnapshotStore` 里有一份逐字重复的实现，公开后可交叉互证）
- **结果**: `rg -n 'uNew(Local|Remote|Cloud)TaskForm' src/core src/agents` 零命中；契约字段全链路 round-trip 由 `Tests/TestTaskContracts.pas` 的 10 个用例锁定

#### #179 file_states 被排除规则判死的历史数据无清理入口 (2026-09-23)
- **问题**:
  - 用户先同步过 `*.dcu`，之后在过滤规则里新增 `*.dcu`（或调整 `use_default_excludes`）
  - 规则新增前扫进来的 `file_states` 基线行不会消失，之后每次扫基线都会被重新读到再逐条判忽略
  - 既有 `CleanupStaleRecords(DaysOld=30)` 只按时间淘汰 `recycle_items` / `sync_history` / `failed_file_retries`，不覆盖 `file_states`
- **修复**:
  - `uSyncDatabase.pas` 新增 `BuildExcludeRuleSet`：按与 `TSyncTask.ParseIgnoreRules` 完全相同的口径装配规则集（任务级 `filter_rules` → 全局 `Sync.GlobalExcludeRules` → 出厂默认集 `uScanPolicy.GetDefaultExcludePatterns`），并同样支持 `size>` / `size<` / `mtime>` / `mtime<` 与 `re:` 正则
  - 新增 `IsFileStateRowExcluded`：路径匹配复用引擎同一函数 `TFileScanner.MatchesPattern`，不另写一套 glob 语义
  - 新增 `PreviewExcludedFileStates(TaskID=0)`：逐任务装配规则集后读该任务 `file_states`，返回 `TArray<TDeadFileState>`（含 `MatchedRule`，便于人工复核到底命中哪条规则）
  - 与引擎的唯一有意差异：引擎的 size/mtime 过滤器读磁盘实时值，而此处读 `file_states` 行内快照值 —— 死数据的文件往往已不存在，读盘一律失败会让过滤器静默失效，口径反而漂移更远
- **结果**: 规则变更造成的死数据现在可被精确识别并与命中规则一起列出，不再只能等 30 天

#### #180 缺"先预览后删除"两段式与分批事务保护 (2026-09-23)
- **问题**:
  - `file_states` 是增量同步的唯一基线，误删即触发全仓重扫，代价极高
  - 若清理实现成单条 SQL 一次删全表，既无法人工确认，也没有失败回滚粒度
- **修复**:
  - 两段式 API：`PreviewExcludedFileStates`（只读，严禁任何 DELETE）与 `DeleteExcludedFileStates`（必须显式调用）
  - `DeleteExcludedFileStates` 按 `task_id` 分批，每个任务一个事务；失败只回滚该任务批次并停止，删除键是 `(task_id, file_path)` 双键精确匹配，中断后重跑幂等，不留半清状态
  - dry-run 语义由 `Test_Preview_DoesNotDelete_AnyRow` 硬断言：预览两次、行数一列不减、第二次预览结果不变
- **结果**: 删除前可预览、可按任务分批提交、失败可回滚、重跑幂等

### 测试

- `Tests/TestTaskContracts.pas`（新增，10 例，自动被 `run_tests.bat` 拾取）:
  - REQ-003：`FilterRules` / `UseDefaultExcludes` 经 DB 段与 Agent IPC 段 round-trip 不丢失；载荷缺 `useDefaultExcludes` 键时回退 `True`
  - REQ-004：只标记被排除路径；规则集逐任务解析（同一路径在 A 任务是死数据、B 任务不是）；`use_default_excludes=False` 时不误杀出厂默认集匹配
  - REQ-005 / AC-004：dry-run 不删任何行、可重复预览结果不变
  - REQ-006：显式删除只删判死行、活行保留、二次调用返回 0
- 全量套件：406 passed / 0 failed / 0 errored（基线 396）
- Release Win64 全量编译 0 error

## v1.1.3-dev 远程同步封版审计修复（2026-08-13）

### 致命（P0）2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 178 | `src/core/uTaskManager.pas` | config.xml 回退路径取 `ExistingDevices[0]` 当本机 ID，把远程设备 ID 写进本机 ID 槽位，文件夹设备列表错位 | 已修复 |
| 179 | `src/core/uQuickShareManager.pas` | QuickShare 发送只拷本地目录、从不注册 Syncthing 文件夹，却弹"发送成功"，对端收不到 | 已修复 |

### 重要（P1）2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 180 | `src/core/uSyncthingAPI.pas` | Syncthing POST/PUT/DELETE 缺 X-CSRF-Token，写操作静默失败（实测踩到 CSRF Error） | 已修复 |
| 181 | `src/core/uTaskManager.pas` | `TThread.Queue(nil)` Delphi 11 语法不兼容，编译失败 | 已修复 |

### 修复详情

#### #178 config.xml 回退本机 ID 错位 (2026-08-13)
- **问题**: 回退路径用 `ExistingDevices[0]` 取本机设备 ID，双端连过之后首项是远程设备，本机 ID 槽位被远程 ID 顶替。
- **修复**: 回退改为显式本机 ID，不再依赖列表首项。

#### #179 QuickShare 假成功 (2026-08-13)
- **问题**: 发送流程从不调用 `AddFolder` 注册 Syncthing 文件夹，本地复制完成即弹"发送成功"，对端根本收不到。
- **修复**: 新增 `EnsureQuickShareFolder` 注册 `quickshare` folder（双端硬约束），发送前校验 + 触发 `ScanFolder`，失败即报错不再假成功。

#### #180 Syncthing CSRF Token 缺失 (2026-08-13)
- **问题**: 写方法不带 X-CSRF-Token，服务端返回 CSRF Error，删除/创建 folder 静默失败。
- **修复**: 从 GET 响应 Set-Cookie 捕获 CSRF token，POST/PUT/DELETE 自动附带。

#### #181 TThread.Queue(nil) 不兼容 (2026-08-13)
- **问题**: `TThread.Queue(nil, ...)` 在 Delphi 11 无此重载，编译不过。
- **修复**: 改为 `TThread.ForceQueue`。

### 语言修复（同日）

- `langs/en-US.ini` — 22 处 UTF-8 乱码（`乱码字符`）修复为正确符号。


## v1.1.3-dev DeepSync.Scan CLI 缺陷全链修复（2026-07-24 ~ 2026-08-10）

### 致命（P0）3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 182 | `src/scan/uScanEngine.pas` | 缺陷 C：file_path 残废相对路径（母体修复），扫描结果路径不可用 | 已修复 |
| 183 | `src/scan/uScanStore.pas` | 缺陷 A：deleted 路径大小写不一致，同路径大小写变体判为不同文件 | 已修复 |
| 184 | `src/scan/uScanEngine.pas` | 缺陷 F：ScanOnly 双游标单边归并，巨大文件夹内存峰值失控 | 已修复 |

### 重要（P1）3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 185 | `src/scan/uScanStore.pas` | 缺陷 B：file_state 不清除，历史状态残留污染增量扫描 | 已修复 |
| 186 | `src/scan/uScanCLI.pas` | 缺陷 D：单实例锁误锁只读命令 | 已修复 |
| 187 | `src/scan/uScanStore.pas` | 缺陷 E：FindOrCreateScanTask source_path 撞库，同 root 重复绑 task | 已修复 |

### 修复详情

#### #182 缺陷 C file_path 残废相对路径 (2026-07-31)
- **问题**: 扫描生成相对路径与 root 拼接时丢失前缀，产出残废路径。
- **修复**: 母体修复路径归一化，`--root` 正斜杠统一处理。

#### #184 缺陷 F 双游标流式归并 (2026-08-10)
- **问题**: ScanOnly 归并时双边缓冲全量载入，巨大文件夹峰值内存失控。
- **修复**: 改为双游标流式归并，实测 51237 文件 peak WS 138MB 有界。


## v1.1.3-dev DeepBase i18n 深度集成（2026-08-13）

### 中等（P1）3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 188 | `src/core/uTrayIcon.pas`, `src/forms/uMainForm.pas` | 托盘菜单走 lang.ini 桥 + zh-CN 硬编码，切语言不即时生效，且残留 ini 文件 | 已修复 |
| 189 | `src/forms/uSettingsForm.pas` | 切语言时设置页文案不同步刷新 | 已修复 |
| 190 | `DeepSyncConfig.db` | 8 条 zh-CN 翻译乱码（OK/Cancel/Save/Close/Error/Warning/Information/Confirm） | 已修复 |

### 修复详情

#### #188 托盘菜单 lang.ini 桥残留 (2026-08-13)
- **问题**: 托盘菜单通过 `lang.ini` 桥接语言，且硬编码 zh-CN 文案，与 DeepBase i18n 双轨并存。
- **修复**: 删 lang.ini 桥 + 硬编码，托盘菜单直读 DeepBase `T()`。

#### #190 zh-CN 乱码 (2026-08-13)
- **问题**: DB 中 8 条基础按钮文案为 UTF-8 双重编码乱码（`锟斤拷`）。
- **修复**: 停 Agent 后 SQL 直改，`UPDATE I18nTexts SET TranslatedText=? WHERE SourceText=? AND LangCode='zh-CN'`。

## v1.1.3-dev DeepSync.Scan 扫描策略 SSOT 与过滤器生效（2026-09-13）

> 工单：`WP-20260913-001` / 缺陷单 `BCW-TD20260913-001`（severity=high）
> 契约与证据：`docs/WP-20260913-001-scan-policy-契约.md`、`docs/evidence-WP20260913-001.md`
> 部署哈希：`6D9A85EA4B6C22975FE1865B734ADD91947D2C31172316EC82B4DF0AD5F039B5`

### 致命（P0）3 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 191 | `Tests/uScanCli.pas`, `Tests/DeepSync.Scan.dpr` | 缺陷 D1：`--include` / `--exclude` 解析进 `TScanCliArgs` 后从未挂到引擎，全仓无读取点，过滤 flag 静默失效。沙盘 4 文件传 `--exclude '*.log'` 仍输出 4 行 | ✅ 已根治 |
| 192 | `src/core/uFileScanner.pas` | 缺陷 D2：出厂 `SetLength(FIgnorePatterns, 0)`，零默认忽略集。`.git` / `__history__` / `node_modules` 全量进扫描结果，下游 L1 观测 12.7 万物理条目混入噪声 | ✅ 已根治 |
| 193 | `src/core/uScanPolicy.pas` | 缺陷 D4：排除策略无 SSOT，同一件事三处各写一份（`asset_tree.py` Walker config / 引擎默认 / 人肉命令行），必然漂移。曾因漏排除 18 棵 git worktree 副本（24.8 万文件），4.58 秒的事做成 14 分 35 秒 | ✅ 已根治 |

### 重要（P1）2 个

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 194 | `Tests/DeepSync.Scan.dpr` | 缺陷 D3：`--task-id` 实际绑 root 不绑名字，与规格 §5「per-source task-id = cross-source fault isolation」口径不符；换 `--task-id` 重跑同 root 触发 `ERR_TASK_NOT_FOUND`，大目录调试必撞 | ✅ 已根治 |
| 195 | `Tests/DeepSync.Scan.dpr` | 缺陷 D5：基线库写在 exe 同目录 `data/`，不在被扫 root 下。拿部署 exe 试跑沙盘即静默改动生产基线库 `asset_tree/bin/data/deepsync.db`（273 MB）+ `scan-cli.log` | ✅ 已根治 |

### 修复详情

#### #191 缺陷 D1 `--include` / `--exclude` 静默失效 (2026-09-13)
- **问题**:
  - `Tests/uScanCli.pas` 已把两个 flag 解析进 `TScanCliArgs.IncludeGlobs` / `ExcludeGlobs`，但 `Tests/DeepSync.Scan.dpr` 只有一行注释「可后续挂到 IgnoreRulesText; 本版先用任务级默认忽略」，从未接线
  - 全仓 `IncludeGlobs` / `ExcludeGlobs` 无任何读取点
  - 现网复现：沙盘 `a.txt` `b.log` `sub/c.txt` `sub/d.log`，传 `--exclude '*.log'` 仍输出 4 行，`b.log` / `d.log` 未被排除
  - 性质：过滤 flag 静默失效 = 用户以为排除了其实没排，属明令禁止的「显示与真相不符」（对照先例 BCW-TD20260730-003：未知参数必须 fail-closed）
- **修复**:
  - `src/core/uFileScanner.pas` 新增 `FIncludePatterns` / `PathMatchesIncludePatterns`，与 `IgnorePatterns` 并列参与收录判定
  - `Tests/DeepSync.Scan.dpr` 建立 `EffectiveExcludes` / `EffectiveIncludes` 汇总，按「出厂默认 → 策略文件 → 命令行叠加」优先级合并，`Args.ExcludeGlobs` / `Args.IncludeGlobs` 真正进引擎
  - 实现以 `/` 结尾模式的**目录级剪枝**，命中即不递归
- **结果**: 过滤从"哑的"变真过滤，含目录级剪枝；验收 A1-A4 复验通过。

#### #192 缺陷 D2 零默认忽略集 (2026-09-13)
- **问题**: `src/core/uFileScanner.pas` 出厂不忽略任何东西，`.git`、`__history__`、`node_modules`、`.pytest_cache` 等全部进结果。`asset_tree.py` 调用时未传任何 `--exclude`，L1 观测的 12.7 万条目混着 VCS 内部与编辑器历史。
- **修复**: 新建 `src/core/uScanPolicy.pas` 作为策略 SSOT 模块，内置 `DEFAULT_EXCLUDES` 出厂默认排除集（当次 15 条，后扩充至 **22 条**：`.git/` `.svn/` `.hg/` `node_modules/` `__pycache__/` `.pytest_cache/` `pytest-*/` `__history/` `__recovery/` `.worktrees/` `.claude/worktrees/` `.claude/` `.idea/` `.vscode/` `build/` `bin/Win64/` `Win64/` `*.dcu` `*.exe` `*.dll` `*.identcache` `*.dproj.local`）。
- **结果**: 默认即降噪；`--no-default-excludes` 可显式关闭。

#### #193 缺陷 D4 排除策略无 SSOT (2026-09-13)
- **问题**: 同一件事三处各写一份——`asset_tree.py` Walker config（只覆盖 Python 全盘走查）、`uFileScanner.pas` 引擎默认（为空）、人肉命令行（每次重复）。事实佐证：一次全盘检索因漏排除 18 棵 git worktree 整仓副本（24.8 万文件）+ 忘记含隐藏目录，4.58 秒的事做成 14 分 35 秒。根因不是工具能力，是策略散落在人肉命令行里。
- **修复**:
  - `src/core/uScanPolicy.pas` 成为唯一策略源：YAML 轻量解析 + fail-closed glob 校验 + 自动发现探测
  - 新增 `config/scan-policy.example.yaml` 跨工具策略契约模板，下游 Python / ripgrep 统一引用同一份
  - 引擎不再自带一份隐式规则，只读策略模块输出
- **结果**: 策略单点维护；本单明确**不修改** `asset_tree.py`（BCW 侧文件），只交付策略文件契约与 `status` 回显，由 BCW 侧自行适配——避免把内部治理需求塞进产品线造成架构分叉。

#### #194 缺陷 D3 `--task-id` 绑 root 不绑名字 (2026-09-13)
- **问题**: 实际行为是 root 唯一绑定任务，`--task-id` 只当 name 标签。WARN 原文：`reuse root already bound to task id=63 (name='scan::amy_probe_a'); reusing it, --task-id 'amy_probe_b' used as label only.` 与规格 §5 的 per-source task-id 故障隔离口径不符，会导致基线串味却无人察觉。
- **修复**: name 未命中后按 `source_path` 找已有行复用其 `task_id`（符合 DeepBase「一目录一 task」设计），并给 `WARN_TASK_REUSE` 明确告知复用了哪个底层 task、`--task-id` 已降级为标签；规格 §5 同步对齐「root 唯一绑定」口径，消除声明与行为的矛盾。
- **结果**: 换 `--task-id` 重跑同 root 不再触发 `ERR_TASK_NOT_FOUND`，且复用行为可见。

#### #195 缺陷 D5 基线库位置不可隔离 (2026-09-13)
- **问题**: 基线库写在 exe 同目录的 `data/`，不在被扫 root 下。只用沙盘目录跑 `full-snapshot`，改动的却是部署副本的 `asset_tree/bin/data/deepsync.db`（273 MB）+ `scan-cli.log`。任何一次"拿部署 exe 试跑一下"都会静默污染生产基线。
- **修复**: `Tests/uScanCli.pas` 新增 `--data-dir <dir>` 参数；`Tests/DeepSync.Scan.dpr` 在**锁前**做 fail-closed 校验——`--data-dir` 与 `--root` 相同或互为父子目录时直接 `ERR_USAGE` 退出（否则基线库会扫到自己）。
- **结果**: 单测、CI、沙盘验证可显式隔离存储，不再触碰生产基线。

---

## v1.1.3-dev 构建链自包含与 CI 修复（WO-20260922-0276 收尾, 2026-09-23）

### 缺陷清单

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 196 | `build.bat` / `run_tests.bat` | 构建入口引用**仓库外**的 env 脚本 `%~dp0..\scripts\env\delphi-13.1.bat`（解析为 `D:/_Progs/02Business/scripts/env/...`）。全新克隆无此文件 → 全新克隆**根本无法构建**，仓库不自包含 | ✅ 已根治 |
| 197 | `run_tests.bat` | 绝对路径写死 `D:\_Progs\02Business\DeepSync` / `D:\_Progs\02Business\DeepBase`，换任何 checkout 路径即编译失败 | ✅ 已根治 |
| 198 | `.github/workflows/build.yml` | CI 完全不可用：① `DELPHI_VERSION: '12 Athens'` / `BDS_VERSION: '12.0'`（真相源是 13.1 Florence / BDS 37.0）；② `call "%BDS%\bin\rsvars.bat"` 而 **BDS 从未被赋值**，实际执行 `call "\bin\rsvars.bat"`，rsvars 静默失败后 msbuild 从 PATH 抓编译器 → **假阳性构建**；③ test job 手搓 `dcc64.exe` 且 `UNIT_PATHS` 漏 `Persistence`/`CloudServices`/`Libs`/`include`；④ 发布 job 的 `artifacts/**/*.exe` 会把测试 runner `DeepSyncTests.exe` 一起打进 release | ✅ 已根治 |
| 199 | `run_tests.bat`（CI 化引入） | 给测试 runner 传 `-xmlfile:` 生成 NUnit XML。DUnitX 实际只接受 `--xmlfile:` 或 `-xml:`，单横线 `-xmlfile:` **被静默忽略、不报错、不产出文件**，CI 上传 artifacts 步骤随后失败。曾误判为 `--exitbehavior:Continue` 写法错误（该写法经 `--help` 核验是合法的），真实缺口在 XML flag | ✅ 已根治 |
| 200 | 仓库（结构性） | `DeepBase` 是独立私有仓（`DeepKit/DeepBase` @ `upgrade/delphi-13`），**既未收进入库也无 submodule**（`git ls-files | grep -ci deepbase` = 0，`.gitmodules` 不存在）。CI 与全新克隆编译必然失败，且此前无任何 fail-fast 提示 | ✅ 已裁定（2026-09-24）：保持单一下载 + 依赖契约显式化，见下一节 |

### 修复详情

#### #196/#197 构建入口自包含（2026-09-23）
- **问题**: `%~dp0..\scripts\env\delphi-13.1.bat` 逃逸出仓库；`run_tests.bat` 另有一批 `D:\_Progs\...` 绝对路径。
- **修复**:
  - 将 env 脚本收进入库至 `scripts/env/delphi-13.1.bat`，加来源注释说明父级共享副本保持不动（DeepBase 等项目仍依赖它）
  - 两个入口改为 `%~dp0scripts\env\delphi-13.1.bat`
  - `run_tests.bat` 全部改为 `%~dp0` 相对路径，并新增 DeepBase 存在性 fail-fast 守卫
  - `build.bat` 增加 `cd /d "%~dp0"`，从任意 CWD（含双击）均可构建
  - env 脚本支持以预设 `%BDS%` / `%DEEPBASE_ROOT%` 覆盖默认值，供 CI 与非默认安装路径使用
- **验证**: 从 `C:\Windows` 调用 `build.bat Release Win64` → exit 0 / BUILD SUCCESSFUL；`run_tests.bat` → 406 passed / 0 failed / 0 errored / 4 ignored。

#### #198 CI 重写（2026-09-23）
- **修复**:
  - 版本常量改为 `13.1 Florence` / `37.0`，删除 Athens 12.0 残留
  - 新增 "Resolve BDS root" 步骤：探测两个已知安装根，找不到即 `::error::` + `exit /b 1`，并把 `BDS` 写入 `GITHUB_ENV`，杜绝 rsvars 静默失败导致的假阳性
  - build/test 两个 job **委托** `build.bat` / `run_tests.bat`，删掉手搓 `dcc64.exe`，使 CI 与本地共用同一份 unit-path 与守卫逻辑（此前两份必然漂移）
  - 新增 DeepBase `actions/checkout` 步骤（`path: ../DeepBase`，PAT 走 `secrets.DEEPBASE_PAT`）+ 存在性校验
  - 发布 job 文件 glob 收窄为 `artifacts/DeepSync-*/DeepSync.exe`，测试 runner 不再进入 release assets
- **验证**: YAML 解析通过，3 job / 步骤清单与预期一致。

#### #199 DUnitX flag 实证校正（2026-09-23）
- **问题**: `-xmlfile:` 不产出文件。以 `DeepSyncTests.exe --help` 取证，合法形式仅 `--xmlfile:value` / `-xml:value`。
- **修复**: `run_tests.bat` 改用 `-xml:%~f1`（`%~f1` 在 `cd` 之前展开，故相对路径按调用方 CWD 解析）；`.github/README.md` 增加 flag 名备忘，防止再犯。
- **验证**: `run_tests.bat "%CD%\Tests\dunitx-results-ci.xml"` → 生成 81 KB XML，406/0/0 全绿。

#### #200 DeepBase 依赖显式化（2026-09-23）
- **问题**: 私有依赖仓既不 vendored 也无 submodule，全新克隆 / CI 编译必败且无提示。
- **修复**: CI 增加显式校验与错误指引；`.github/README.md` 写明 `DEEPBASE_PAT` 需求；`run_tests.bat` 支持 `DEEPBASE_ROOT` 覆盖并 fail-fast。
- **未决**: 是否将 DeepBase 以 submodule/vendored 形式纳入本仓属跨仓动作，需老板裁定（见优化工单）。

## v1.1.3-dev DeepBase 依赖契约化与 CI 产物路径修正（2026-09-24）

> 背景: 优化工单 WO-20260923-RUIZI-OPT-001 §5 把「DeepBase 是否纳入本仓」列为待老板裁定项。
> 老板 2026-09-24 授权处置。结论: **不 vendored、不 submodule** — 实证 DeepBase 被
> `02Business/` 下 **30+ 兄弟项目**引用（DeepAxis/DeepDsh/DeepRKey/DeepForgeLite/DeepSVG/
> DeepMoveC/DeepConfig/ArtifactOS/AsWish/DeepFrames/DeepSpec…），是共享平台库而非 DeepSync
> 私有依赖; 收进入库等于为每个消费者 fork 一份 496 单元的库并立刻分叉。改为把契约显式化。

### 缺陷清单

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 201 | `build.bat` | 成功时打印 `Output: bin\%PLATFORM%\%CONFIG%\DeepSync.exe`，但 `DeepSync.dproj` 的 `DCC_ExeOutput` 是 `.\bin`，实际产物在 `bin\DeepSync.exe`。打印的路径**不存在**，误导排障 | ✅ 已根治 |
| 202 | `.github/workflows/build.yml` | `build` job **从未检出 DeepBase**，却直接跑 `build.bat`。msbuild 编译 DeepBase 源码，缺依赖时只会吐一串 E2003，读起来像 DeepSync 自己的 bug | ✅ 已根治：build job 补 checkout + 契约校验 |
| 203 | `.github/workflows/build.yml` | `DEEPBASE_BRANCH: 'upgrade/delphi-13'` **只是本地分支**，DeepBase 远端只有 `origin/main` 与 `origin/master`。checkout 失败后被 `continue-on-error: true` 静默吞掉，最终在 Verify 步才以「DeepBase not found」报错——把分支名写错伪装成了依赖缺失 | ✅ 已根治：改为 `master`（本地检出与远端一致的分支） |
| 204 | `run_tests.bat` | `UNIT_PATHS` 列了 8 个 DeepBase 子目录，其中 `Services`、`CloudServices`、`FMX`、`Libs`、`include` **在 DeepBase 并不存在或当前无被引用单元**（悬空路径）。悬空路径让 dcc 静默跳过，掩盖真实依赖漂移 | ✅ 已根治：收窄为 `Core`/`Features`/`Persistence`，全量 406/0/0 复验无回归 |
| 205 | `build.bat` / `run_tests.bat` / CI | DeepBase 守卫只问「`Core\` 目录存在吗」。一个**陈旧/残缺/错分支**的 DeepBase 能轻易满足该条件，然后在编译阶段才失败 | ✅ 已根治：见下方契约机制 |

### 根治机制: 依赖契约 + fail-fast

- **`scripts/deepbase-contract.json`** — 声明 18 个 DeepSync 真实编译依赖的单元（跨
  `Core` 13 / `Features` 3 / `Persistence` 2）、3 个必需目录、基线提交 `a3e3f38`，
  以及每个单元的消费者数与关键性。`DeepBase.i18n` 有 **54 个消费者**，是最关键的单点。
- **`scripts/check-deepbase.py`** — 按契约校验任意检出: 缺目录/缺单元 → 硬失败并
  **按严重度+消费者数排序**列出; HEAD 偏离基线 → 只告警不阻断（DeepBase 无发布版本、
  CHANGELOG 仍是 `[Unreleased] - 2026-05-15`、master 持续在动，硬阻断只会无谓卡构建）;
  非 git 检出 → 告警。
- `build.bat` / `run_tests.bat` 在交给 dcc64/msbuild **之前**调用; CI 两个 job 在
  checkout DeepBase 后也调用。

**验证**:
- 正常路径: `run_tests.bat` → 406 passed / 0 failed / 0 errored / 4 ignored;
  `build.bat Release Win64` → BUILD SUCCESSFUL, 产物 `bin\DeepSync.exe`。
- 失败路径: 以「只含 2/18 单元」的假 DeepBase 喂给 `run_tests.bat` → 契约校验报
  `FATAL: DeepBase 契约违反 (16 项)`，`[TEST] FATAL ... refusing to build tests`，
  **在编译前退出**，未进入 dcc64。

### 顺带处置: 凭据卫生

`DeepSync` 与 `DeepBase` 两个仓库的 `.git/config` origin URL 均内嵌**明文 GitHub PAT**
（`https://<token>@github.com/...`）。已剥离为干净 URL，凭据改由系统级
Git Credential Manager（2.9.0）托管; 清理后全 `.git` 目录复扫无 token 残留。
⚠️ 该 PAT 曾以明文存在，**仍应轮换**。

## v1.1.3-dev 封版前实机冒烟：Agent 重启循环 / 日志可诊断性 / 日志编码（2026-09-25）

> 背景: 优化工单收尾阶段对 `dist\DeepSync-1.1.3.0-win64.zip` 做解压实机冒烟
> （干净目录 `E:\temp\deepsync-smoke`，首次启动）。冒烟暴露 3 个问题，其中一个
> 是**开发环境长期掩盖的真实缺陷**。三个均未修复，已登记等工单。

### 缺陷清单

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 206 | `DeepSync.Agent.dpr`, `src/agents/uAgentHost.pas`, `src/core/uSyncthingProcess.pas` | Agent 在被 GUI 托管时以 **10 秒固定周期**硬故障自尽并以 **exit code 216**（Delphi RTL 一般保护错退出码）退出，随后被托管方重新拉起，形成无限重启循环。全程**无 Delphi 异常、无 WER 事件、无 unhandled 日志**，生产现场表现为 agent 反复重启 | 🔍 根因链已定位，待修 |
| 207 | `DeepSync.Agent.dpr` | `AppendAgentRuntimeTrace` 绕过 uLogger、用 `TFile.AppendAllText` 直写同一个 `agent-runtime.log`，异常被裸 `except end` 吞掉 → dpr 里 4 条 TRACE（`Before Host.Create` / `Before Host.Start` / `After Host.Start` / `Loop exit`）**100% 丢失**，日志里一行都看不到 | 🔍 已定位，待修 |
| 208 | `src/core/uLogger.pas` | 日志文件按 ANSI/CP936 落盘且不带 BOM，非 ASCII 内容码页相关；本产品发货 20 个语言包，非中文语言的日志在别处不可读 | 🔍 已定位，待修 |

### 206 Agent 被托管时 10 秒硬故障重启循环（致命）

**现象**: 干净解压目录首次启动 GUI 后，`DeepSync.Agent` 每 ~10 秒死一次并被拉起，
PID 每次不同；前 ~5 分钟持续，之后停止。

**证据链**:

1. **退出码 216（0xD8）**。对每次重启的 agent 进程挂 `EnableRaisingEvents` + `Exited`
   事件，连续 4 次全部为 `code=216`，无一例外。216 是 Delphi RTL 的
   **general protection fault** 退出码 —— 意味着故障点**没能被转成可捕获的
   Delphi 异常**。
2. **父进程 = GUI**。`Win32_Process.ParentProcessId` 确认 agent 的父进程就是 GUI
   本身，没有第三方注入或服务托挂。
3. **只有 GUI 托管时才犯**。把打包产物里的 `DeepSync.Agent.exe` 单独拉起、不做任何
   IPC 交互，连续采样 47.2 秒**存活**，一次都没死。→ 不是 agent 自身自爆。
4. **日志侧完全静默**。agent 全量日志中 WARN/ERROR 行数为 **0**；只有两种动作
   `sys.get-info`(76) 与 `agent.syncthing.warmup`(76)；`%TEMP%\
   DeepSync_Agent_unhandled.log` 从未生成。
5. **终结方式 = RTL 直退**。日志中出现 `Log Session Ended`（由
   `TLogger.Destroy → CloseLogFile`，`uLogger.pas:197` 写），但 dpr 的
   `Agent process stopping` **从未出现**。两者差一条栈回溯的代价：终结化段跑了、
   栈没有展开 → 正好是 `Halt`/RTL 硬退的特征，也解释了为什么没有 WER 事件
   （SEH 在到达 WER 之前就被 RTL 接管。

**根因链（已闭环）**:

```
GUI 每 ~3.5s 轮询 → agent.syncthing.warmup
   → agent 启动 syncthing（连 --home 指向本机 data\syncthing-config）
      → syncthing 起不来：ERR listen tcp 127.0.0.1:8384: bind: Only one usage ...
      → 1 秒后 Exiting
         → agent 随后 exit 216（GPF）
```

`data\syncthing-config\syncthing.log` 记录了同一 10 秒节拍的失败尝试
（`21:38:13` / `21:38:23`，与 agent 重启时刻一一对应）。8384 之所以被占用，
是因为**开发机上的 dev syncthing 自 2026/09/18 起一直持有**
（`--home=D:\_Progs\02Business\DeepSync\data\syncthing-config`）。

**为什么开发环境从未暴露**: agent 的 syncthing 预热逻辑按端口识别"已有实例"
（`FOwnsProcess=False`），dev syncthing 正好占着 8384，于是预热走"已存在"分支
直接成功 —— **客户机上 8384 空闲、syncthing 真起不来时才会踩到的路径，
在开发机上永远是通的**。这类"开发环境掩盖"的缺陷，只有解压实机冒烟才照得出来。

**为什么查不出故障点**: 见 207。agent 崩在 syncthing 预热/监管路径上，而唯一能
指出崩在哪的 TRACE 全被吞了；GPF 又不产生异常对象，所以三种日志渠道
（runtime log / unhandled log / WER）**同时为空**。

**排除项（均有证据，非猜测）**:
- agent 自身自爆 —— 单独跑 47.2s 存活（见上 3）。
- GUI 硬杀 —— `TerminateProcess` 全仓只出现在 `uSyncthingProcess.pas:699/765`，
  且锁的是 syncthing 句柄，不碰 agent。
- `DeepBase.AutoFix.SelfTerminator` 自杀 —— agent 从未调用
  `ConfirmSelfTermination`，`FTerminationSource=''` 时 `HandleFatal` 直接返回，
  不会 `Halt(2)`。
- 未处理 Delphi 异常 —— 无 `DeepSync_Agent_unhandled.log`，且整个日志 0 条 ERROR。
- 本次会话引入 —— agent 侧改动只有 2 行版本号
  （`git diff --stat DeepSync.Agent.dpr` = `2 ++`），属**存量缺陷**。

**修复方向**（工单化，不在本次修复）: warmup 失败必须是可降级的非致命路径 ——
先把 syncthing 启动失败当作正常状态上报而不是让 agent 陪葬；同时给
`FindSyncthingProcess` 的端口识别加 home 目录交叉校验，避免认错实例。

### 207 agent TRACE 全量丢失（可诊断性）

`AppendAgentRuntimeTrace`（`DeepSync.Agent.dpr:68-79`）绕开 uLogger，用
`TFile.AppendAllText` 直写**正被 uLogger 以 `AssignFile`/`Append` 持有的同一个
`agent-runtime.log`**，外层是裸 `except end`。

**影响**: 4 条 TRACE 在任何日志里都找不到。这直接导致 206 无法从日志定位故障点 ——
属"缺陷掩盖缺陷"。同一文件两路句柄并发写还存在内容交错风险。

**修复方向**: TRACE 一律走 `Logger.LogDebug/LogInfo`，删掉
`AppendAgentRuntimeTrace`；若确需崩溃前直写，改写到独立文件
（`agent-trace.log`）且**必须把异常显式上报**，不允许静默吞。

### 208 日志按 ANSI 落盘且无 BOM（编码）

`gui-runtime.log` / `agent-runtime.log` 均为 ANSI/CP936、无 BOM：
`utf-8` 解码在第 114 字节 `0xc6` 处失败，`cp936` 解码成功。GUI 的启动横幅
（`DeepSync GUI 正在启动 version=1.1.3.0`）在非中文语言的现场、或任何以 UTF-8
读取日志的工具里都是乱码。产品发货 20 个语言包，日志编码却只有一种码页能读。

**修复方向**: uLogger 文件目标统一 UTF-8 带 BOM（与 `langs\*.ini` 一致，参见
《i18n 语言包 ANSI 破坏事故》的处理结论）。

## v1.1.3-dev 封版前架构核查：ScreenAgent 启动即死 / 测试门禁自身假绿（2026-09-26）

> 背景: 对 `dist\DeepSync-1.1.3.0-win64.zip` 做**发布前架构核查**（非冒烟），
> 逐件验证三件产物能否真正启动。发现两个 **P0**：一个让整块功能在发货包里
> 直接不可用，一个让测试门禁在过去 36 小时里根本没跑过任何测试。
> 二者都被同一个设计选择掩护：门禁只跑「非环境依赖」分类，而唯一能在本机
> 抓到 ScreenAgent 启动失败的测试恰好被排除在外。
>
> 同日复跑门禁后的附带核查又发现 **#211（runner 退出码谎报）** 与
> **#212（打包器不校验构建配置）**。三者的共同形状：**校验器查的是它以为的
> 那个不变量，不是真正会杀死你的那个**。#211 的根治尝试已失败，按实测机制留档。

### 缺陷清单

| # | 文件 | Bug | 状态 |
|---|------|-----|------|
| 209 | `DeepSync.ScreenAgent.dpr` | exe 的 uses 链够不到 FireDAC SQLite 驱动单元，链接器把驱动整体裁掉，运行时 `TFDConnection` 按驱动 GUID 找 object factory 失败 → `DeepBase init failed: DB protection failed ... Object factory for class {3E9B315B-F456-4175-A864-B2573C4A2101} is missing`，进程在 `UB.Initialize` 处退出，exit code 1，**命令管道从未创建**。发货包里的 `DeepSync.ScreenAgent.exe` 与 `bin\Win64\Release\` 下逐字节相同（SHA256 均为 `c9cc013b…`），**屏幕共享在 1.1.3 包里完全不可用** | ✅ 已根治 |
| 210 | `run_tests.bat` | 中文 REM 注释里夹带 **ASCII 双引号**，cmd.exe 的引号解析器把后续行整段吞掉，注释碎片被当命令执行（`'ING' 不是内部或外部命令`、`'上一轮的' 不是内部或外部命令`），批处理在调用 `DeepSyncTests.exe` **之前**就中止。测试零输出、`av_crash_log.txt` 无 `TESTING ENDS`、退出码 0 | ✅ 已根治 |
| 211 | `Tests/DeepSyncTests.dpr` | `AllPassed` 把 ignored 与 failed 混为一谈，全绿跑完退出码恒 1；退出码实际由 DUnitX 在**单元 finalization 阶段**覆写，dpr 层三次根治尝试全部失败 | 📄 机制留档，无 live 影响 |
| 212 | `scripts/package.ps1` | 打包器不校验构建配置。Debug 构建可同时满足 FileVersion 与 mtime 新鲜度检查，`build_all.bat` Debug 的产物又直接写进白名单消费的 `bin\` 根 → 重打包会静默发货体积翻倍的 Debug exe | ✅ 已根治（加 PE `.debug` 节检测） |

### 209 ScreenAgent 启动即死（致命，整块功能不可用）

**现象**: 直接运行 `bin\Win64\Release\DeepSync.ScreenAgent.exe` → exit code 1，
stdout 空，stderr 一行：

```
Exception Exception in module DeepSync.ScreenAgent.exe at 0000000000DCDA0F.
DeepBase init failed: Database connection error: DB protection failed for
…\DeepSync.ScreenAgentConfig.db: Open failed: Object factory for class
{3E9B315B-F456-4175-A864-B2573C4A2101} is missing. To register it, you can
drop component [TFDPhysXXXDriverLink] into your project
```

**为什么端口/管道没出现**: 进程死在 `UB.Initialize`，还没走到
`uScreenAgentHost.Start`，所以 `\.\pipe\DeepSync.ScreenAgent.Command`
（`uOmniIPC.pas:16`）从来没被创建。

**为什么只有 ScreenAgent 中招**（三件 dpr 逐件对照 uses 链）:

| exe | 如何拿到 FireDAC SQLite 驱动 | 结果 |
|-----|------|------|
| `DeepSync.exe` (GUI) | `uMainForm.pas:30` 直接 uses `FireDAC.Phys.SQLite` | ✅ 能起 |
| `DeepSync.Agent.exe` | `uAgentHost` → `uAgentSnapshotStore.pas:18-21` uses `FireDAC.Phys.SQLite` | ✅ 能起 |
| `DeepSync.ScreenAgent.exe` | **无任何可达路径** | ❌ 启动即死 |

`DeepBase\Core\` 下没有任何单元引用 `FireDAC.Phys.SQLite`
（`grep FireDAC.Phys.SQLite DeepBase\Core` = 0 命中）——驱动链接职责被
留给了最终应用。而 GUI 与 Agent 都是**通过业务单元偶然**拿到驱动的，
只有 ScreenAgent 的 uses 链上没有一个业务单元碰数据库。

**这不是新问题，是已知 bug 类**: `DeepBase\bugfix-archive.md:1938` 记过一模一样的
`Object factory for class … is missing`，当时修的是 `DeepBaseIntegrationTests.dpr`。
同一个坑第三次踩到，说明**靠"某个业务单元恰好 uses 了驱动"不是可靠机制**
——已登记 DeepBase 侧缺陷。

**连带影响**: `TestAgentIPC` 的 Subprocess 分类 13 个用例里 5 个失败
（`ScreenAgentRespondsToPingInfoAndStop` / `SupportsBroadcastStatusAndSettingCommands` /
`SupportsViewerStatusAndControlCommands` / `SupportsViewerFrameQueryWhenIdle` /
`ScreenViewerFormPreserves…`），失败原因全部是 `screen-agent pipe did not become ready`。
**这些失败是真实缺陷的忠实信号，不是环境噪声。**

**根治**: `DeepSync.ScreenAgent.dpr` uses 补
`FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat`
（与 `uSyncDatabase.pas:14-15`、`uAgentSnapshotStore.pas:18-21` 同一配方）。
修后 `Host.Start` 正常走到，进程持续存活。

### 210 run_tests.bat 门禁自身假绿（致命，测试根本没跑）

**现象**: `./run_tests.bat` 退出码 0，输出停在调用测试之前：

```
'ING' 不是内部或外部命令，也不是可运行的程序或批处理文件。
或批处理文件。
'上一轮的' 不是内部或外部命令，也不是可运行的程序或批处理文件。
```

没有 `Tests Found` / `Tests Passed`，没有 `Integrity check` 段，
`av_crash_log.txt` 无 `TESTING ENDS`。

**根因（逐字节定位，不是"中文不行"）**: `run_tests.bat` 是 UTF-8 无 BOM，
cmd.exe 按 CP936 读中文注释。单独一条中文 REM 行**无害**（做过对照实验：
单行中文 REM，UTF-8 与 CP936 两种编码都能正常打印到行尾）。
致命的是 REM 行里夹带的 **ASCII 双引号**——cmd 的引号解析器遇 `"` 进入配对状态，
把它后续的字符当引号串处理，中文注释的边界因此错位，注释碎片落进命令位置：

```
L65: ascii_dquote=2  …证明不了"这一轮跑完了"…
L67: ascii_dquote=2  …的 "=== TESTING ENDS:"。…
L66, L68: ascii_dquote=0
```

**引入提交**: `bb1515f`（2026-09-24 19:20）——**那个专门为了"堵住假绿灯"而写的
DS-006 硬校验提交，自己制造了一个更大的假绿灯**：从那一刻起直到本次修复，
`run_tests.bat` 一次测试都没跑过。期间所有基于它得出的"全量 406/0/0"均不成立。

**为什么 `scripts\check_test_integrity.py` 没兜住**: 该脚本校验的是"日志里有没有
`TESTING ENDS` 且与console 对账一致"，它假设自己被调用了。而批处理在调它之前
就死了——**守卫的成立前提是它自己能跑到**。

**根治**: 6 行中文 REM 全部改为纯 ASCII 英文，去掉双引号。文件内其它 REM
（第 4-5、18-26、33-36、53-58、62 行）本来就是英文，此前的处理是对的，
`bb1515f` 是唯一一次破例。改后全文件 0 个非 ASCII 字节。
**规则: `.bat` 必须保持纯 ASCII**——它比 `.ps1`/`.pas` 更脆弱，不能靠 BOM 救
（BOM 会让 cmd 把首行当命令）。

### 顺带: 门禁分类排除让 209 得以发货

`run_tests.bat` 用 `-e:Subprocess,CrossProcess,SlowIntegration` 排除三个分类。
DUnitX 的 `-e:` 是 **exclude**（`-i:` 才是 include，见 `-h` 输出）。
这个排除是 `4e3a1af` 有意为之（"everything except the environment-dependent
categories"），echo 文案也是诚实的。

但后果是：**唯一能在本机抓到 ScreenAgent 启动失败的测试，恰好落在被排除的
Subprocess 分类里。** 门禁绿着，功能死着。

**根治方向**（本次仅记录，未改策略）: 把 Subprocess 分类拆回去——其中
DeepSync.Agent 的 8 个用例本机稳定通过，只有 ScreenAgent 的 5 个失败。
按"能不能在本机跑"而不是"是不是子进程"来分类，失败的用例应当**显式失败**，
而不是靠排除整个分类来获得绿灯。

### 211 测试 runner 退出码谎报（门禁信号被弱化）

**现象**: 全绿跑完（0 failed / 0 errored）时 `DeepSyncTests.exe` 退出码恒为 1，
`run_tests.bat` 每次都打一条 `[TEST] WARN: DeepSyncTests.exe exited with 1`。
退出码本应是"有没有失败"的唯一机器可读信号，恒 1 等于**把它废掉**。

**根因（已实证，非推测）**: `Tests/DeepSyncTests.dpr` 用 `if not results.AllPassed`
判失败，而 DUnitX 的 `AllPassed` 在**有任一用例被 ignore/skip 时即为 false**，
与真实失败无关。判定链:

| 运行 | Found | Ignored | Failed | 退出码 |
|---|---|---|---|---|
| `-r:TestUIForms` | 41 | 1 | 0 | **1** |
| `-i:Subprocess` | 13 | 0 | 0 | 0 |
| `-r:TestScanCli` | 31 | 0 | 0 | 0 |
| gated 分类 | 415 | 4 | 0 | **1** |

`IRunResults` 同时暴露 `FailureCount` / `ErrorCount` / `IgnoredCount`
（在 `DUnitX.RunResults.dcu` / `DUnitX.TestFramework.dcu` 符号表中可查），
说明"失败"与"跳过"本就是两个维度，`AllPassed` 把二者混为一谈。

本套件有 4 个 ignored 用例（`Test_Create100MBFile` / `Test_Create500MBFile` /
`Test_Create1000SmallFiles` / `Test_SettingsForm_CreateAndDestroy_WithPendingAsyncLoad`，
取自 NUnit XML 的 `result="Ignored"`），所以**每一次绿灯都是退出码红灯**。

**根治尝试失败（实证）**: 把判据改成 `(FailureCount > 0) or (ErrorCount > 0)`
之后**退出码仍是 1**。进一步在 `runner.Execute` 之后打印 `System.ExitCode`
得到 **0**、`IgnoredCount` 得到 **4**——即程序体里给出的判据是对的，退出码
却仍被写坏。再把 `System.ExitCode := 0` 放到 `Tests/DeepSyncTests.dpr` 的
**最后一条语句**，进程退出码**依然是 1**。

结论: 退出码由 **DUnitX 在单元 finalization 阶段覆写**（`DUnitX.TestFramework.dcu`
符号表里就有 `ExitCode`，且写在 initialization/finalization 路径上），
application 的 `begin..end` 体跑完时它还没写。**dpr 层无解**，只能靠
在 finalization 之后抢写（需额外单元）或直接用 DUnitX 的 `-exit:` 参数。
attempt 已 `git checkout --` 回退，未留 workaround。

**实际影响: 零**。CI 调的是 `run_tests.bat`，它按 `av_crash_log` 的
`=== TESTING ENDS:` 做完整性校验、不依赖退出码，所以门禁最终返回 0。
但任何**直接调 exe 看退出码**的人/脚本仍会被骗（包括 `-exit:Continue` 下
拿 `%ERRORLEVEL%` 判绿的场景），这条坑必须留档。

**连带（未改）**: `DeepSync0274Tests.dpr` / `DeepSyncFileStateTests.dpr` /
`DeepSyncScanMergeTests.dpr` / `DeepSyncScanTests.dpr` 四处同样用 `AllPassed`，
未进门禁路径，暂按同模式修——若日后接入 CI 会踩同一个坑。

### 212 打包器不校验构建配置 — Debug 产物可同时通过版本与新鲜度检查后被当 Release 发货（P1）

**现象（2026-09-26 复跑门禁后的附带核查）**：对已发货的
`dist\DeepSync-1.1.3.0-win64.zip` 做"逐件产物 vs 磁盘构建"比对，发现打包器
消费的两个路径已被 Debug 构建覆盖：

| 产物 | 包内（已发货） | 磁盘当前 | 结论 |
|---|---|---|---|
| DeepSync.exe | 43,752,960 B | 92,359,343 B (05:36) | 不一致，磁盘版是 Debug |
| DeepSync.Agent.exe | 24,263,680 B | 60,312,547 B (05:36) | 不一致，磁盘版是 Debug |
| DeepSync.ScreenAgent.exe | 23,109,632 B | 23,109,632 B (01:14) | 一致 |

**根因**：`scripts/package.ps1` 有 4 类校验——进程锁、白名单、FileVersion、
mtime 新鲜度（相对 HEAD）——没有一类校验构建配置。而一个 Debug 构建可以
**同时**满足后两项：版本资源照样写 `1.1.3.0`，mtime 照样晚于 HEAD。唯一的
缺口是"配置"这个维度，而它恰好没人管。

覆盖路径的机制：`build_all.bat` 不带参数（或带 Debug）时把产物直接写进
`bin\` 根，而白名单第 1、2 项取的正是 `bin\DeepSync.exe` 与
`bin\DeepSync.Agent.exe`。ScreenAgent 的 Debug 落到 `bin\Win64\Debug\`，
所以只有它幸免。

**判据（可机器判定，不靠猜）**：Release 链接器不生成 `.debug` PE 节，Debug
链接器会。直接读 COFF 节表即可区分，不依赖文件大小 heuristic。实测：包内
三件全部无 `.debug` 节；磁盘两件有。

**危害**：若此刻重打包，会发出体积翻倍、带调试信息、且可能在行为上不同的
两个 exe，而 `package.ps1` 会逐项报 `[ OK ]` 直至 `PACKAGED`。这与 #210 完全
同构——**校验器查的是它以为的那个不变量，不是真正会杀死你的那个**。

**修复（已实施）**：`scripts/package.ps1` 在版本校验与新鲜度校验之间插入
2b 节，对三件 exe 读 PE 节表，检出 `.debug` 即 Fail 并指向
`build_all.bat Release Win64`。实测判据：包内三件 `Release -> accept`，
磁盘两件 `DEBUG -> REJECT`。

**当前发货包不受影响**（已实证：`e5630e2b…` 内三件均为 Release，FileVersion
三件 `1.1.3.0`，SHA256 与文档一致）。但磁盘上的 Release GUI/Agent 已被覆盖，
下次打包前必须先用 `build_all.bat Release Win64` 重建。
