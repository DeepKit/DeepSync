# Changelog
All notable changes to DeepSync will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.1.3] - 2026-09-25

> 本条目自 2026-08-13 首版后持续追加；1.1.3 尚未发版，以下内容随首个 1.1.3 正式包一并交付。

### Fixed（2026-12-18：自动连接本机 Syncthing 并发现远端节点）
- **接管本机已在运行的 Syncthing**：`TSyncthingProcess.Start` 在 GUI 端口被占且本应用 API key 被拒时，按进程镜像路径 + 命令行 `--home` 定位在跑实例的 config.xml，验明其 API key 后接管它的 config/exe/GUI 地址（`OwnsProcess=False`，只附着不杀它），不再只报 "Another Syncthing is already serving ..."。这样 DeepSync 看到的是用户已有身份（如 `TMIJEMN-...`）的远端设备与共享文件夹
- **接管结果持久化**：`EnsureSyncthingProcessReady` 在启动/接管成功后把 `Syncthing.Path`/`Syncthing.ConfigPath` 写回配置，下次启动即使该实例尚未运行也用它启动，不再回落到托管目录生成新身份
- **暖机自动重试**：主窗体后台刷新新增 `RequestSyncthingAutoWarmup`（15s 节流），Agent 在线、Syncthing 已安装但未连接时自动重新请求 warmup，修复"首次 warmup 被合并后再也不重连"
- **设备连接态实时刷新**：`GetSyncthingDeviceSnapshot` 改为向 REST 重新取设备列表（含 `/rest/system/connections`），修复远端节点在本机 Connect 之后才握手导致快照永远 `connected=false`

### Added（2026-12-05：添加机器私网地址 + WebDAV 同步恢复）
- **添加机器向导支持填写私网设备地址**：第二步新增可选的「设备地址」输入，逗号/分号/空白分隔多项，逐项按 `TSyncthingAPI.IsAllowedDeviceAddress` 校验（仅 `dynamic` 或 tcp/quic 私网 IP 字面量），留空仍为 `dynamic`；任一项非法整体拒绝并提示，不再静默丢弃。入口 `TAddMachineWizardForm.ParseAddresses` / `Execute(... out AAddresses)`，`uMainForm.HandleMachineAddClick` 把解析结果写入 `TSTDevice.Addresses`
- **恢复 WebDAV 云同步**：恢复 `src/core/uWebDAVClient.pas`（原 v2.0 瘦身删除），新增 `src/core/uWebDAVStorage.pas` 把 WebDAV 目录式 API 适配为 `ICloudStorage`；`TCloudStorageFactory` 重新注册 `cstWebDAV` 并支持 `type=webdav` 的 JSON 配置（`baseUrl`/`username`/`password`/`verifySSL`/`timeout`/`tlsMinVersion`）
- **同步提供者泛化**：`TS3SyncProvider` 改为持有 `ICloudStorage`（S3 与 WebDAV 共用同一套扫描/计划/冲突/上传逻辑），分片上传按 `ICloudStorageResumable` 能力按需启用，WebDAV 走整文件 PUT
- **WebDAV 任务全链路接入**：`TCloudTaskData` 新增 `WebDAVUrl`/`WebDAVUsername`/`WebDAVPassword`/`HasWebDAVPassword`；持久化以 `webdavPasswordRef` 引用存密钥并纳入保留/删除清单；UI↔Agent IPC（`BuildCloudTaskPayload`/`ParseCloudTaskData`/`BuildTaskItem`/`FillTaskFromJSON`）与 `StartCloudTask` 补齐 WebDAV 分支；WebDAV 不受 `dfS3Sync` 授权拦截
- **新建/编辑云任务表单支持 WebDAV**：存储类型下拉新增 WebDAV，凭据区按类型切换（地址/用户名/密码 + 群晖端口提示），校验与「测试连接」按类型走对应后端；主界面不再拒绝编辑 WebDAV 任务，列表远程信息显示 `URL/远端路径`；表单高度随字段行数自适应，修复底部字段与按钮被裁切
- **WebDAV 时间戳本地化**：PROPFIND 的 RFC1123 GMT 时间转本地时间后再参与同步比较，避免与本地文件时间比较时区错位导致重复同步

### Added
- DeepSync.Scan.exe 增量扫描 CLI（Delphi 13.1 dcc64 Release），按 100 万级量最大化设计，归并式流式架构
- QuickShare 发送前 `EnsureQuickShareFolder` 注册 Syncthing folder（双端硬约束）+ `ScanFolder` 触发
- 主窗体与设置窗体的窗口几何跨启动持久化（DeepBase `TDeepBaseFormState`，经 `src/forms/uFormStateBinder.pas` 接入）
- 新建本地任务窗体改滚动框布局，消除坐标重叠与底部裁切

### Fixed
- 远程同步封版审计 4 项缺陷：config.xml 回退本机 ID 错位（致命）、QuickShare 假成功（致命）、Syncthing CSRF Token 缺失（重要）、`TThread.Queue(nil)` 不兼容（重要）
- DeepSync.Scan 缺陷 A-F 全链：deleted 大小写、file_state 残留、file_path 相对路径、单实例锁范围、source_path 撞库、ScanOnly 双游标流式归并
- DeepBase i18n 深度集成：托盘 lang.ini 桥残留 + zh-CN 硬编码、切语言不即时刷新、DB 8 条 zh-CN 乱码、`langs/en-US.ini` 22 处 UTF-8 乱码

### Fixed（2026-08-13 ~ 2026-09-25 追加）
- **本机同步任务整批静默停摆**（`d1251eb`）：`sync_tasks` 加列未递增 `OMNISYNC_DB_SCHEMA_VERSION`，存量库 ALTER 从未执行，任务列表全空且只在日志留一行 WARN
- **Syncthing 停不掉**（`1afd404`）：`Stop` 只杀父进程，re-exec 子进程占死端口与 `--home`
- **i18n 导入按 ANSI 写库**（`5a3933c` / `67798db`）：未声明字符集致 emoji/阿拉伯/泰文全写成 `?`，且指纹判鲜让烂数据永不自愈；19 个被破坏的语言包已恢复
- **主窗体不可缩放**（`dd07ce4`）：改为 Sizeable 并按新尺寸重排自适应控件
- **测试门禁假绿灯**（`bb1515f` / `32b6c2e`）：runner 被杀/挂死时只看退出码会误判；契约测试源码缺 UTF-8 BOM 致字面量被按 CP936 读成乱码，断言形同虚设
- **Syncthing 解析/解包目标**（`27e331e`）：固定为 `<root>\bin\syncthing`，解包不再落到不可预期的目录

### Fixed（2026-10-25 追加：局域网同步任务三缺陷）
- **删除实时同步任务卡死**：`StopRealtime` 对防抖线程无界 `WaitFor`，且 `ExecuteIncremental` 全程无取消检查点——批量拷贝期间删除会让 Agent 的单线程 IPC 服务假死（连带所有任务操作超时）。改为增量循环响应取消 + 停止有界等待（5s）+ 释放前兜底等待与泄漏留痕（`uSyncEngine`/`uTaskManager`）
- **新建/编辑任务会冻住界面**：新建与编辑对话框在 UI 主线程同步调 IPC（`TryAddLocalTask`/`TryUpdateLocalTask`），Agent 忙时整窗冻结数十秒。改走既有 `ExecuteTransientBackgroundAction` 后台模式；并发请求被丢弃时新增日志提示
- **修改后的任务无法启动**：其一，`UpdateLocalTask` 不停旧引擎，引擎继续按旧路径同步；其二，DB 快照回退加载把所有任务硬编码为 `otsIdle`，UI 状态与 Agent 实际状态分叉导致"启动"被拒。改为更新即停旧引擎（日志提示需重启生效），回退加载优先读 Agent 心跳新鲜的 `agent_snapshot.db`（真实状态），仅 Agent 离线时回退 deepsync.db（此时 idle 为真）
- 删除/更新任务的 IPC 超时 1500ms → 8000ms，与停止等待上界匹配，消除合法慢停时的误报失败

### Fixed（2026-10-27 追加九：WO-20261026-DeepSync-MASTER-007 回归用例恢复 + 测试集披露）
- **恢复 8 条被误删的回归用例**（P0 纪律）：MASTER-006 期间一次 A/B 操作的恢复步骤实际失败（备份为空）而未被校验，导致 `Tests\TestTaskManager.pas` 回退到 HEAD，8 条从未提交过的用例从工作树消失、门禁 passed 423 → 416 且未披露。已按原始意图逐条重建（3 条云端/进度回归 + 2 条删除卡顿回归 + 1 条日志洪水回归 + 2 条项目原有用例），判据与机器负载解耦；权威门禁 428 found / 424 passed / 0 failed / 0 errored
- **`BeginShutdown` 的运行登记读取纳入锁**（P2）：关闭路径上遍历 `FLocalTasks` 时对 `FRunningTaskIDs` / `FRealtimeEngines` 的读取未加锁，与 worker 收尾回调、IPC 线程的 `StartLocalTask` 并发时可能读到撕裂状态；"一次性读"不等于"安全读"。该段现已整体包进 `FRunningStateLock`
- **`TThread.Queue(QueueThread)` 死代码立项**（P1，未修）：`StartLocalTask` worker 内 3 处把实时引擎注册、补偿扫描完成回调、异常收尾排到 worker 自己的队列，而 worker 从不 `CheckSynchronize` ⇒ 三段实际是死代码。已恢复 `Test_ProgressUpdates_ReachMainThread` 守着该问题，受影响回调清单、用户可见症状与三个修复方案选项见 `docs/WO-20261026-DeepSync-MASTER-007-开发甲-修复报告.md` §3

### Fixed（2026-10-26 追加八：WO-20261026-DeepSync-MASTER-005 云端接线 + 新建上屏 + 启动编排）
- **网盘同步功能在界面上完全不可达（P0）**：引擎/数据/表单三层齐备，但 `CreateSyncTabs` 只建 2 个页签、`uMainForm` 的 uses 里没有 `uNewCloudTaskForm`（该单元根本没被链接进主程序），5 种云存储一个入口都没有。新增"网盘同步任务"页签与整套 Cloud 列表面板/动作（新建、编辑、启停、删除、打开目录、刷新、汇总），5 个二路分发点同步补齐，删除走既有 `ExecuteTransientBackgroundAction` 单飞
- **新建局域网任务保存成功后前端看不到（P1）**：Agent 已返回完整记录，UI 拿到后立即 `Task.Free` 从未使用，转头去读有 ~1 秒延迟的快照库；更坏的是快照整体替换会把刚出现的任务又冲掉。改为用 IPC 返回值经 `UpsertAgentTaskSnapshot` 立刻上屏，并加"快照不得比权威值旧"的缓存失效判据；Agent 侧任务变更后立即 `RequestSnapshotRefresh` 补写快照（编辑任务走同一路径）
- **开机只自动跑 1/3 类任务（P1）**：暖机只恢复局域网任务，`StartRemoteTask`/`StartCloudTask` 全库唯一调用点是用户手点。新增 `TTaskManager.StartAllTasksInOrder` 三步编排（局域网 → Syncthing 远程 → 网盘），先等暖机收尾，逐步有超时上界与整体取消，进度写入日志上屏；触发点从暖机尾部上移到 UI（`TryWarmupSyncthing` 之后显式发新 IPC `agent.task.start-all-in-order`），Agent 在 mixed-runtime 阶段保持被动
- **`TCloudPathBrowserForm` 构造即抛异常（P1）**：无 `.fmx` 资源表却 `inherited`（`TForm.Create`），Browse Remote 100% 不可用。改为 `inherited CreateNew(AOwner)`；同时修掉"Up 永远跳回根目录"（补并行 file_id 栈）
- **云端任务提前取消后永久无法启动（P1）**：worker 开头的提前取消分支用 `Exit` 跳出，跳过了后面的收尾队列，`FRunningTaskIDs` 残留该 ID、`TEvent` 泄漏；收尾还嵌在 `if Assigned(LocalTask)` 里，任务被删除时同样不清理。收尾改入 `finally` 且不依赖任务对象
- **token 刷新后持久化与 client 释放竞态（P1）**：四个分支的 `TThread.Queue` 闭包里读 `Cli.Config.*Token`，而 worker 随后无条件释放 client——主线程稍后执行队列过程即 use-after-free。改为 Queue 前把 token 拷入局部变量再入队
- **`TSyncProgressHelper` 队列目标线程错了（P1）**：`TThread.Queue(TThread.CurrentThread, ...)` 把进度回调排到同步 worker 自己的队列，而它从不 `CheckSynchronize`，UI 托管路径下进度永不推进。改为 `TThread.Queue(nil, ...)`，与同文件 `TSyncCompleteHelper` 一致
- **启动初期 UI 显示"待机"（P2）**：`TryLoadLocalTasksFromDatabaseSnapshot` 不解析快照里的 `runtimePhase`，恒为 `otrpNone`，"正在建立监听/首次扫描"等真实工作状态文案永远出不来。改为复用 `TAgentSnapshotStore.ParseRuntimePhase`（该解析函数转 public，保持单一实现）
- **远程同步任务空页签无从下手**：新增 5 步 `TRemoteTaskWizardForm` 向导（说明+本机服务检测 → 本地目录 → 对端设备 → 确认创建并启动 → 首轮同步进度），设备发现复用设备管理窗体，创建/启动由回调交回主界面执行
- 云端表单可达后配套修：保存前校验（空名称/空路径/缺凭据拒绝并保持对话框打开）、切换存储类型丢弃上一家 OAuth 结果（token 串类型致永久 401）、7 处 client 从不释放、Browse Remote 提示点名当前存储类型（旧实现对所有非阿里类型都提示 S3）、4 处 `T()` 改 `Tr()`、WebDAV 任务编辑被静默改成 S3（入口明确拒绝并说明原因）、状态面板云任务不再被标成"本地"

### Fixed（2026-10-26 追加七：启动路径二次释放）
- **`TryLoadLocalTasksFromDatabaseSnapshot` 每次快照加载成功都抛 `Invalid pointer operation`**：
  `ReplaceAgentTaskSnapshot` 在其 `finally` 里接管并 `Free` 传入的 `ASource`，
  调用方传完 `Tasks` 后未置空本地引用，自己的 `finally` 又 `Tasks.Free` ⇒ 二次释放。
  其余 4 个调用点都已正确做 `X := nil`，仅此一处遗漏。修法：调用后立即 `Tasks := nil`。
  实测启动 trace 中该错误 1 → 0，快照全量加载成功。

### Fixed（2026-10-25 再追加六：Agent 周期性 Runtime error 216）
- **后台线程用了 COM 型 XML DOM 却未 CoInitialize**：暖机线程（`TThread.CreateAnonymousThread`）经 `IsRunning` 异常分支 → `TryAdoptRunningConfiguration` → `TXMLDocument` 解析 `config.xml`；Windows 默认 DOM vendor 是基于 COM 的 MSXML，要求调用线程先 `CoInitialize`，否则 AV，在 RTL 异常展开阶段表现为进程级 `Runtime error 216`。表现为"有 syncthing-config 就崩、没有就不崩"。修法：`DefaultDOMVendor` 改为纯 Pascal 的 `'Omni XML'`，彻底消除线程 COM 依赖。实测隔离复现条件由 +5s 崩溃转为 120s 存活；原始环境由 10-15s 必崩转为 90s 存活、重启 0 次

### Fixed（2026-10-25 再追加五：Syncthing 已在运行却每次新拉一个）
- **`TSyncthingProcess.Start` 只按 exe 路径判断"是否已在运行"**：`FindSyncthingProcess` 精确比对镜像路径，用户自己装的 Syncthing（如 `D:\Programs\Syncthing\...`）与 DeepSync 期望的 `<root>\bin\syncthing\syncthing.exe` 对不上，就判定没在跑并 `CreateProcess` 再拉一个，两个实例抢同一端口。改为两级判据：`IsGuiAddressServed` 端口探测 + `IsOurSyncthingInstance` 用我们自己配置目录里的 API key 请求 `/rest/system/status` 验明归属；两者都过才接管（不占有、起监控线程），端口被占但 key 不被接受则明确报错——既不重复启动，也不把文件夹操作写进别人的配置。实测进程数 2→2 无新增、无残留；空闲端口探针返回 False，首启路径不受影响

### Fixed（2026-10-25 再追加四：UI 与 Agent 数据目录分叉被静默误判成"Agent 离线"）
- **UI 会拉起另一个目录树里的 Agent，双方各读写各的 data 目录**：`GetExePath` 从 UI exe 目录向上找 4 层寻找 Agent，UI 与 Agent 因此可能解析出不同的数据目录——UI 读不到 Agent 写的 `agent_snapshot.db`，只报"心跳缺失/Agent 离线"，而真实原因完全不是离线；该状态下的重启/暖机竞态正是 Agent `Runtime error 216` 的上游条件。修法：Agent 在 `sys.get-info` 里上报自己的 `dataPath`，UI 校验双方一致，不一致时给出含两侧路径与处置建议的 ERROR 日志（实测正向/反向均符合预期，正常部署零误报）
- **陈旧 Release Agent 抢占当前构建**：`GetExePath` 候选顺序里 `bin\Win64\Release` 排在 `bin\Win64\Debug` 之前，开发机上 UI 会静默拉起几个月前的旧 Agent，导致"改了 Agent 却不生效"。改为 Debug 优先（生产布局 UI 与 Agent 同在 `bin\`，不受影响）

### Fixed（2026-10-25 再追加三：运行卡——大扫描时 UI 日志洪水）
- **同步引擎进度日志按"每 20 个文件"上报，UI 侧每条都经主线程重绘日志 Memo**：`SyncOneDirection` → `FOnLog` → `TSyncLogHelper.HandleLog` → `TThread.Queue` → 主线程 `AppendLogLine` + `GoToTextEnd`。实测 2000 个文件产生 100 条进度日志（=100 次主线程往返 + Memo 重绘），10 万文件量级即 5000 次，界面明显卡顿。原有"实时模式提高到 500 条下限"的缓解只作用于无头 Agent（日志落文件），真正昂贵的 UI 托管路径反而没节流。修法：在"引擎日志 → UI"的唯一边界 `TSyncLogHelper.HandleLog` 上按时间节流（INFO 级最多 1 条/秒），警告/错误不节流；持久日志仍由 `uLogger` 独立落盘，诊断信息一条不丢。实测 100 条 → ≤3 条

### Fixed（2026-10-25 再追加二：启动慢 + 启动后任务不能立即同步）
- **启动时 UI 线程固定空等 5 秒**：`FormCreate` → `QueueStartupAutoInitialization` 在 UI 线程上同步调 `EnsureSyncthingRunningDirect`，其在拉起 Syncthing 后是无条件 `Sleep(5000)`——不管 200ms 就好了还是 30s 都好不了都一律卡满 5 秒，窗口无响应。改为把整段移入既有后台线程，并把固定睡眠换成 250ms 有界轮询（就绪即返回，上界 15s）；该函数内的日志改经 `IMainFormAsyncRef` 派送回主线程。实测 UI 线程阻塞 5048ms → 0ms，`FormCreate` 408ms
- **启动扫描槽位被空等占用**：实时任务原来"先抢槽位、再在槽位内睡启动延迟"，而并发上限默认 1，导致第 N 个任务要等 (N-1) 个「延迟+整轮扫描」才能开始扫，表现为"任务在跑但迟迟不同步"。改为先延迟后抢槽位；`Sync.RealtimeStartupScanDelayMs` 默认 1500 → 200，`Sync.RealtimeStartupScanMaxConcurrent` 默认 1 → 2

### Added（源码完整性守卫）
- `Test_SourceFilesWithNonAscii_HaveUtf8Bom`：`src`/`langs`/`Tests` 下所有含非 ASCII 的 `.pas/.ini/.dpr/.dfm` 必须带 UTF-8 BOM。Delphi 对无 BOM 源文件按 ANSI(CP936) 解读，中文字面量会静默变成乱码而编译与运行均不报错——本项目已因此吃过一次亏，且编辑工具改写文件时会静默丢 BOM。守卫上线即抓出 2 个存量违规文件（`uTaskContracts.pas`、`TestSyncSchemaUpgrade.pas`），已补 BOM

### Fixed（2026-10-25 再追加：删除/停止仍卡 + 引擎泄漏与假成功）
- **单文件拷贝链路无取消点**（上一轮只给增量循环头加了取消检查，循环体里真正耗时的是单次 IO）：`WaitUntilStable` 最长阻塞 30s、`SafeCopyWithRetry` 的重试间隔 3×10s，两者都不看任务取消事件；而 `TFileCopier` 本就具备完整取消机制却从未被接上。导致停止有界等待必然超时 → 引擎被泄漏 → 删除仍返回 `True`（假成功）→ 防抖线程在已摘除引用的引擎/数据库上继续跑（Agent `Runtime error 216` 的触发路径）。修法：`SafeCopyWithRetry` 经 `OnProgress` 把任务取消事件接到 copier 取消标志（每缓冲块/每次重试前生效），`WaitUntilStable` 轮询头响应取消，`CopyWithRetry` 的重试延迟改为分片睡眠并响应取消
- **"等不到退出就泄漏"改为可回收**：新增回收集合 `FRealtimeEnginesDraining`，引擎、数据库连接、取消令牌、三个回调 helper **成组**保留，`ReclaimDrainedRealtimeEngines` 探测到防抖线程退出即整组释放；`StopRealtime` 改为返回是否已 join，`StopLocalTask`/`Destroy`/worker 完成路径随之统一为"join 或整组转回收集合"；`DeleteLocalTask` 在未真正停止时**拒绝删除并留痕**，不再假装成功
- **取消令牌/回调 helper 提前释放的 UAF**：引擎未 join 时也曾释放取消事件与 helper，而防抖线程退出前仍会读取消事件并触发 `OnProgress/OnComplete/OnLog`。现随引擎整组保留
- **`TFileSystemWatcher.Stop` 的无界 join**：`ReadDirectoryChangesW` 对挂死的网络共享（SMB/WebDAV）可能永不返回，会把 Agent 的单线程 IPC 服务一起拖死。改为 2s 有界等待，超时只放弃 join 不释放线程对象
- **启动去重漏判回收集合**：上次停止的防抖线程未退出时再次启动会产生新旧双引擎，且新 helper 会覆盖释放旧 helper。启动前增加回收集合检查
- **两处不实注释**：`StopRealtime` 超时日志声称"留给线程自释放"（线程 `FreeOnTerminate=False` 且无自释放代码）、`StopLocalTask` 声称由 `HandleFsChangesInternal` 收尾（监控器已停，永不触发）——均改为如实描述
- Agent `TASK_DELETE` 本地任务失败时区分"仍在停止，请重试"与"删除失败"，与既有 `TASK_STOP` 的拒绝语义对齐

### Changed
- 托盘菜单直读 DeepBase `T()`，删 lang.ini 桥；主窗体/设置窗体订阅 `SubscribeLanguageChange` 切语言即时刷新 UI
- 任务数据契约下沉至 `src/core/uTaskContracts.pas`；`file_states` 死数据清理改为只读预览 + 双键幂等删除两段式
- 构建链自包含：`scripts/env/delphi-13.1.bat` 收入库，`build.bat`/`run_tests.bat` 位置无关并 fail-fast，全新克隆可构建可测
- DeepBase 依赖显式契约化（`scripts/deepbase-contract.json`），不再 vendored / 不 submodule
- DeepSyncConfig.db 修复 8 条 zh-CN 基础按钮文案

## [1.1.1] - 2026-05-11

### ?? Delphi 13.1 Migration
- Migrated from Delphi 12.3 to 13.1
- Upgraded 3 dproj files (DeepSync / Agent / ScreenAgent)
- Search Path: added `../DeepBase/TestResults/dcu64/dcp64` and `../DeepBase/Features`; removed `Studio\23.0` hardcoded paths
- FastReport BPL reference updated to version 370
- Applied ternary operator + inline var refactoring to `uStoragePaths.pas`
- Win64 Release Build: 90,535 lines / 5.33s ↙ `bin\Win64\Release\DeepSync.exe` (26 MB)

### ?? Changed
- Main UI machine flow now uses a dedicated two-step add-machine wizard instead of routing users back through the legacy device-manager window
- Realtime log page now includes secondary tabs for `All | Sync | Machines | Errors`
- Main header local-machine summary now renders a second line for proxy-chain status so testers can directly see `disabled / configured / pending / running`
- English and Simplified Chinese language packs were aligned with all currently referenced runtime keys, including remote-sync import wizard, proxy-chain summary, screen-share permission logs, cloud-task logs, and conflict-state text
- Added a remote proxy tunnel MVP so the consumer host can expose a local TCP port and forward selected traffic through the proxy host's existing local proxy endpoint
- Settings now expose remote proxy sharing / remote proxy usage fields, and the main form now hot-reloads the runtime tunnel manager after settings changes
- Project status is now documented as code-complete pending external validation; remaining open items are limited to public relay acceptance, real Google account verification, Linux/macOS real-machine validation, and manual acceptance
- Google Drive is now wired into cloud-task create/auth/test/execute flow (`uGoogleDriveClient`, factory, form, task manager)
- `TConnectionManager` now includes signaling-based WebRTC/P2P backend polling and fallback gating instead of a placeholder `ctWebRTC` branch
- `TSyncScreenShare` / `TSyncthingScreenShareBridge` now route detach-screen traffic through direct TCP first and WebRTC/P2P fallback when `WebRTC.SignalingServerURL` is configured
- Screen-share Relay devices now expose signaling-aware labels and explicit failure reasons instead of falling back to a generic `ConnectFailed`
- `uScreenCapture` / `uAudioCapture` now expose platform capability checks and non-Windows compile-safe fallback stubs instead of hard failing on Windows-only types
- `uSyncthingRelay.TDirectConnection` now exposes platform capability checks and non-Windows compile-safe direct-TCP degradation instead of hard failing on Winsock-only symbols
- Settings now expose a WebRTC signaling server URL field for screen-share/P2P configuration
- Core platform helpers (`uOAuthPKCE`, `uPlatformUtils`, `uConnectionManager`, `uSTUNClient`) removed a first round of Windows-only dependencies from the bring-up path
- Task card edit flow integrated in main UI (double-click and context menu share unified edit handling)
- Local and remote task edit dialogs now support data backfill and save workflow
- Cloud task edit flow added (load existing config, edit, save through `UpdateCloudTask`)
- Remote task edit dialog now restores selected devices from existing `DeviceIDs`
- QuickShare callback dispatch refactored from per-event `TThread.Queue` to batched UI callback flushing
- `TTaskManager.Create` now normalizes all DataDB paths into `data\\DeepSync.db`, even when DeepBase is not initialized
- `root.txt` and runtime storage paths are now canonicalized through `uStoragePaths`; first run auto-creates `root.txt` and `data\\`
- Local task persistence now deduplicates existing `sync_tasks` rows and blocks duplicate task creation/update in code
- Syncthing management now uses an API-first strategy with `config.xml` fallback when the embedded GUI/API is not yet reachable
- Remote task start/stop can now update Syncthing folder config through `config.xml` and restart the process to apply changes
- Syncthing startup command line is now aligned with Syncthing 2.x `serve` mode and disables self-restart/auto-upgrade under DeepSync management
- `TTaskManager.Destroy` hardened for test/non-DeepBase environments (safe logger fallback in exception paths)
- `AddLocalTask` / `UpdateLocalTask` now normalize enum-like integer inputs before DB/model use
- GitHub Actions test job now compiles and runs `tests\DeepSyncTests.dpr` (replacing stale `tests\TestRunner.exe` path)
- `TTaskManager` now tracks local task worker threads and removes their queued main-thread callbacks before shutdown, preventing exit-phase hangs in combined suites

### ?? Fixed
- Fixed the Quick Share overlay runtime error `BgRectangle.Fill.Color: Invalid property value`
- Fixed intermittent `FrameDeviceCard already exists` errors during machine-list background refresh

### ?? Testing
- Revalidated build after the add-machine wizard, log sub-tabs, and UI runtime-fix pass on 2026-04-02:
  `build_tests.bat`
- Revalidated i18n-complete packaging pass on 2026-04-02:
  `build_tests.bat`
  language-key diff `0 missing / 0 missing` for `en-US.ini` and `zh-CN.ini`
- Added targeted remote-proxy tunnel regression coverage on 2026-04-01:
  `TestRemoteProxyTunnel = 2/2`
  `build_tests.bat`
  `DeepSync.dproj Debug Win64 build`
- Added final local closure regression pass on 2026-03-30:
  `build_tests.bat`
  `TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped = 1/1`
  `TestTCPTransfer = 37/37`
  `TestTaskManager = 27/27`
  `TestAtomicWrite = 9/9`
  `TestSyncthingManagement = 7/7`
  `TestCloudStorage.TTestCloudStorageFactory = 7/7`
  `TestUIForms.TTestUIForms = 32/32`
  `DeepSyncTests.exe --relay-acceptance help`
- Rebuilt and reran DUnitX test suite on 2026-03-10
- Added targeted Google Drive / ConnectionManager regression coverage on 2026-03-25:
  `TestCloudStorage.TTestCloudStorageFactory = 7/7`
  `TestUIForms.TTestUIForms = 30/30`
  `TestTaskManager = 27/27`
  `TestTCPTransfer.TTestConnectionManager = 11/11`
- Added targeted screen-share bridge regression coverage on 2026-03-26:
  `TestScreenShare = 38/38`
- Added local signaling-server round-trip regression coverage on 2026-03-26:
  `TestTCPTransfer.TTestSignalingClient = 2/2`
- Added local hole-punching and data-path regression coverage on 2026-03-26:
  `TestTCPTransfer.TTestP2PConnection = 1/1`
  `TestTCPTransfer = 33/33`
- Restored full `TestTaskManager` suite (removed historical `Ignore` markers) and extended `TestTaskManagerSmoke` concurrency coverage
- Added UI edit-flow integration regression test for task-card edit pipeline (event -> form backfill -> save -> card refresh)
- Added `TestStoragePaths` and duplicate-local-task regressions
- Expanded `TestSyncthingManagement` to cover remote-task `config.xml` write/pause regression
- Current baseline: 322 found, 319 passed, 3 ignored, 0 failed, 0 errored

### ?? Documentation
- Updated `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, `bugfix.md`, and `CHANGELOG.md` for the add-machine wizard, log sub-tabs, and UI runtime-fix pass
- Added `聆彸婦俋聆??md` for friend/external testers and linked it from `Testing.md`
- Reopened `tasks.md` / `hiDeepDeepDeepDeepDeepStory.md` / `CHANGELOG.md` for the new remote-proxy tunnel workstream and documented that this MVP is TCP tunnel forwarding, not a system VPN
- Updated `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, and `CHANGELOG.md` to reflect code-development closure while leaving external/public-environment validation explicitly pending
- Aligned `README.md`, `tasks.md`, `hiDeepDeepDeepDeepDeepStory.md`, `Testing.md`, and `API_Reference.md` with current implementation status
- Updated status of QuickShare `TThread.Queue` optimization (#34) to completed
- Updated TaskManager AV issue (#39) to resolved with latest regression coverage
- Clarified current scope boundaries after Google Drive main-flow integration and screen-share WebRTC main-path landing; Syncthing relay protocol, cross-process/NAT-like signaling hole-punching validation, Aliyun resumable APIs, and full non-Windows support remain open
- Documented that `relay://` screen-share devices now stop early when signaling is missing and surface explicit WebRTC/P2P fallback failure reasons when relay tunneling is still unavailable
- Documented that non-Windows screen/audio capture is now a compile-safe degraded path with explicit unsupported logs, not a completed runtime implementation
- Documented that non-Windows direct TCP in `uSyncthingRelay` is now a compile-safe degraded path with explicit unsupported logs, not a completed runtime implementation

---

## [1.1.0-rc.2] - 2025-12-28

### ?? Security Improvements
- **Machine Fingerprint Key**: Replaced hardcoded default password with machine-specific key derived from ComputerName + VolumeSerial + Salt (SHA-256)
- **Enhanced E2E Extension Protection**: Changed file extension encryption from XOR to AES-256-CBC
- **GetDynamicKey Cleanup**: Now returns machine fingerprint key instead of empty string

### ??New Features
- **Transfer Speed Limiting**: Added `SpeedLimitKBps` option to `TFileCopyOptions` for bandwidth control
- **Conflict Manager**: New `uConflictManager.pas` with conflict detection, recording, and batch resolution
- **Aliyun Drive Client**: Complete ICloudStorage implementation (GetObjectInfo, Download, Upload, Delete, Copy, CreateDirectory)

### ?? Bug Fixes
- Fixed `Test_AppTheme_Colors` test failure by adding `TAppTheme.Initialize` call
- Fixed encrypt/decrypt key inconsistency in `uBasicProtection.pas`
- Fixed memory leak in `uNetworkResilience.pas` ExecuteWithRetry

### ?? Testing
- Added `TestIntegration.pas` with integration tests for:
  - Network resilience (circuit breaker, retry policy)
  - Large file transfer (copy, progress, cancellation)
  - Conflict management
  - Speed limiting
- All 266 tests passing (252 passed, 14 ignored, 0 failed)

### ?? Documentation
- Added Cloud Storage Clients section to API_Reference.md
- Created tasks.md for tracking improvement tasks

---

## [1.1.0-rc.1] - 2025-12-24

### ?? Highlights
- **Device Preview**: Preview device info before adding
- **Network Resilience**: Exponential backoff retry + circuit breaker pattern
- **Health Check**: System health monitoring (disk space, network, Syncthing)
- **Theme System**: Light/Dark/System theme switching

### ??New Features
- ?? Device preview panel showing ID (masked), name, address, and status
- ?? `TSimpleCircuitBreaker` - Circuit breaker for network fault tolerance
- ?? `TNetworkResilience.ExecuteWithRetry` - Exponential backoff retry
- ?? `THealthChecker` - System health monitoring with disk/network/Syncthing checks
- ?? Dynamic theme system with Light/Dark/System modes
- ?? Global hotkeys: Ctrl+Shift+V (QuickShare), Ctrl+Shift+O (Main window)
- ?? E2E encryption for QuickShare (AES-256-CBC)
- ?? QR code device pairing
- ?? Sound notification for received items
- ?? QuickShare context menu (Copy/Open, Open folder, Resend, Delete)
- ????Drag-and-drop auto-send for QuickShare

### ?? Bug Fixes
- Fixed SyncthingAPI retry logic to use circuit breaker protection
- Fixed DeepBase.Resilience generic compilation issues (replaced with simplified implementation)

### ?? Improvements
- Integrated DeepBase.FormState for ScreenViewerForm window state persistence
- Integrated DeepBase.MRU for QuickShare hiDeepDeepDeepDeepDeepStory persistence
- Integrated DeepBase.Config for theme settings persistence
- Health check thresholds: 80% warning, 95% critical, 1GB minimum free space

### ?? Documentation
- Streamlined README with Roadmap and FAQ sections
- Added CHANGELOG.md with standardized format

---

## [1.1.0-beta.2] - 2025-12-16

### ?? Highlights
- **DeepBase Integration**: i18n, logging, and config system unified
- **BaiduPan & OneDrive**: Full cloud storage API support
- **S3 Conflict Resolution**: Manual conflict selection UI

### ??New Features
- ?? System language auto-detection on startup
- ?? Language settings UI with "Follow System" option
- ?? OneDrive API client with OAuth2 + PKCE
- ?? BaiduPan API client with chunked upload (4MB)
- ?? S3 manual conflict resolution with "Apply to all" option

### ?? Bug Fixes
- Fixed S3 `FOwnsConfig` ownership management
- Fixed S3 `AbortMultipartUpload` on exception
- Fixed S3 XML document parsing `Active` state check
- Fixed S3 stream position reset for retry

### ?? Improvements
- Logs routed to DeepBase.Logging
- Config unified to DeepBase.Config
- FormState for MainForm using DeepBase.FormState

---

## [1.1.0-beta.1] - 2025-12-15

### ?? Highlights
- **Cloud Storage**: S3/AliyunDrive/OneDrive integration
- **i18n Expansion**: 20 languages supported

### ??New Features
- ?? S3-compatible storage support (AWS/OSS/COS/MinIO/OBS)
- ?? AliyunDrive API with OAuth2 PKCE
- ?? 18 new language packs (ar-SA, de-DE, es-ES, fr-FR, hi-IN, id-ID, it-IT, ja-JP, ko-KR, nl-NL, pl-PL, pt-BR, ru-RU, sv-SE, th-TH, tr-TR, vi-VN, zh-TW)
- ?? Language pack generation and translation scripts

### ?? Improvements
- S3 incremental sync with ETag/MD5 comparison
- S3 multipart upload for files >100MB
- Cloud storage unified abstraction layer (`ICloudStorage`)

---

## [1.0.0] - 2025-12-14

### ?? Highlights
- **Initial Release**: Core sync engine, QuickShare, Share Screen
- **Syncthing Integration**: P2P encrypted sync
- **Multi-platform**: Windows primary, macOS/Android planned

### ??New Features
- ?? Local folder sync with bidirectional support
- ?? Syncthing integration for remote sync
- ?? WebDAV sync for NAS/cloud storage
- ??QuickShare: Text/file/image quick transfer
- ????Share Screen: Multi-cursor collaborative viewing
- ????Delayed delete with recycle bin management
- ?? Sync hiDeepDeepDeepDeepDeepStory and statistics
- ?? System tray with notifications

### ?? Improvements
- Atomic file writing to prevent corruption
- Single instance enforcement
- Auto-start on Windows login
- Window position memory

---

## Version HiDeepDeepDeepDeepDeepStory Summary

| Version | Date | Highlights |
|---------|------|------------|
| 1.1.0-rc.2 | 2025-12-28 | Machine Fingerprint Key, Conflict Manager, Speed Limiting |
| 1.1.0-rc.1 | 2025-12-24 | Device Preview, Resilience, Health Check, Themes |
| 1.1.0-beta.2 | 2025-12-16 | DeepBase Integration, BaiduPan, OneDrive |
| 1.1.0-beta.1 | 2025-12-15 | S3 Cloud Storage, i18n 20 Languages |
| 1.0.0 | 2025-12-14 | Initial Release |

---

[1.1.0-rc.2]: https://github.com/user/DeepSync/compare/v1.1.0-rc.1...v1.1.0-rc.2
[1.1.1] - 2026-05-11: https://github.com/user/DeepSync/compare/v1.1.0-rc.2...HEAD
[1.1.0-rc.1]: https://github.com/user/DeepSync/compare/v1.1.0-beta.2...v1.1.0-rc.1
[1.1.0-beta.2]: https://github.com/user/DeepSync/compare/v1.1.0-beta.1...v1.1.0-beta.2
[1.1.0-beta.1]: https://github.com/user/DeepSync/compare/v1.0.0...v1.1.0-beta.1
[1.0.0]: https://github.com/user/DeepSync/releases/tag/v1.0.0
