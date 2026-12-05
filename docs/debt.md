# DeepSync 技术债台账（docs/debt.md）

本文件只记录**范围外的既有缺陷**：本次任务不顺手修，只留可复现信息与定位线索。
修复中的缺陷见 `bugfix.md`。

## 2026-10-25 全量测试既有失败（4 条，与同步引擎改动无关）

来源：`.tmp/fixrun/full2.xml`（`Tests Found : 493` / `Tests Passed : 485` / `Tests Failed : 4`）。

### A. Agent IPC 4 条：`[agent pipe did not become ready]` — 已由 WO-002 R6 关闭（2026-11-27）

- `TestAgentIPC.TTestAgentIPC.AgentRespondsToPingInfoAndStop`
- `TestAgentIPC.TTestAgentIPC.AgentSupportsLocalTaskWriteCommands`
- `TestAgentIPC.TTestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState`
- `TestAgentIPC.TTestAgentIPC.AgentSupportsCloudTaskWriteCommands`

**根因（已实证）**：Agent 的进程级单实例互斥体
`DeepSync_Agent_SingleInstance_Mutex`（`DeepSync.Agent.dpr:30`）是**全局名、与路径无关**。
机器上只要残留任何一个 `DeepSync.Agent.exe`，测试新拉起的 Agent 就在
`TryAcquireSingleInstance` 处 `ERROR_ALREADY_EXISTS` → 打印
`Agent: Another instance already running, exiting` 后立即退出 →
`\\.\pipe\DeepSync.Agent.Command` 永不出现 → 测试 10s 超时。

本次实测：残留进程 PID `27716`（`bin\DeepSync.Agent.exe`，2026/10/25 07:56:28 启动，
父进程 51808 已消失 → 孤儿）。用**同一次构建的全新 Agent**手工运行仍打印
"Another instance already running"，而 `OpenMutex` 证实互斥体被持有、
管道无监听者——三者互证。停止该孤儿进程后 13/13 全部通过
（`.tmp/fixrun/ipc2.xml`）。处置记录见 `.tmp/stale_agent_stop_*.txt`。

**关闭记录（WO-002 R6）**：互斥体已改为按数据目录哈希派生的
`DeepSync_Agent_Mutex_<Hash>`（实现见 `src/core/uStoragePaths.pas:BuildAgentMutexName`
与 `DeepSync.Agent.dpr:TryAcquireSingleInstance`），残留 Agent 只阻塞同数据目录的
实例；`Tests/TestAgentIPC.pas` 的 `WaitForEndpointReady` 已补充子进程提前退出检测。
`run_tests.bat` 已把 `TestAgentIPC` 全量恢复为必跑门禁阶段。
证据见 `.tmp/wo-v2-002/rework2_run_tests_final2.log`（两轮返工后最新全绿门禁：
Fast 304 passed / AgentIPC 6 passed，`TEST_GATE_EXIT=0`）与
`docs/WO-20261125-DeepSync-V2-002-开发甲-完工报告.md`。

### B. ScreenShare 桥接用例：已随 WO-001 瘦身归档（2026-11-28）

该组用例所依赖的 ScreenShare 桥接模块已随 WO-001 瘦身删除；原失败结论
（viewer 端 offer retry 日志断言）只作历史归档，不再作为当前未清债务。

### C. 并发写共享集合 — 已由 M1.3 关闭（2026-11-28）

`TTaskManager` 的 `FRealtimeEngines` / `FRealtimeDatabases` / `FCancelTokens` /
`FRunningTaskIDs` / 三个 helper 字典现由统一锁保护，Syncthing 事件处理在
`FBulkTaskOpLock` 下遍历/更新 `FRemoteTasks`。实现见 `src/core/uTaskManager.pas`；
M1 门禁证据见 `.tmp/wo-v2-ga/m1/`。

### D. 单文件 IO 兜底路径 — UAF 已由 M1.3 关闭（2026-11-28）

`TSyncTask.Destroy` 的 15s 兜底若防抖线程仍未退出，现通过覆写 `FreeInstance`
保留实例，不再让后台线程继续解引用已释放的 `TSyncTask`。确定性回归测试见
`Tests/TestSyncIntegration.pas` 的 `Test_DebounceThreadOutlivedDestroy_SuppressesFreeMem`。
截断目标文件仍会在 `DetermineNeedCopy` 的 size/mtime 比对后重拷，不丢数据。

## 其他已定位未修

## 2026-10-27 Delphi 源文件 BOM 惯例 vs H3 门禁旧条款

- 现象：H3 `cf_utf8_source` 原断言"scan 源文件无 BOM"，但全仓 143/143 的 `.pas`
  均带 UTF-8 BOM（Delphi IDE 写入惯例，HEAD 即如此，非本次改动引入）。
- 处置：门禁条款修正为真正可执行的契约——合法 UTF-8 严格解码（防 ANSI 漂移），
  BOM 不再判失败。
- 未剥 BOM 的原因：dcc64 对 BOM 版 UTF-8 编译一直正常；强剥 143 个文件的 BOM
  有编译器 ANSI 回退误读中文字面量的风险，收益不抵风险。
- 后续若要做"全仓无 BOM"，应作为独立 WP 连同 Delphi IDE 编码设置一并处理。

## 2026-10-29 accounts.x.ai 浏览器"拒绝连接"（环境/网络，非代码；暂不修）

**现象**：办公室 PC（Windows，Clash Verge Rev + mihomo v1.19.32，TUN 模式）用浏览器
访问 `accounts.x.ai` 报"拒绝连接"；同机 curl 无论经代理还是裸请求均正常。**仅该站点**，
其余境外站点（google / gemini / grok / github）不受影响。

**环境**：节点 `CF-Fronted-US`（us.betterciv.com:443，CF Tunnel → 192.3.86.141）与
`RN-CN-Relay-443WS`（经 124.221.136.137 中转）两条链路现象一致；系统代理
`127.0.0.1:7897`，TUN 网卡 `Meta` Up。

**已排除（均实测，勿重做）**：

| 检查 | 结果 |
|---|---|
| TUN 是否接管 | 裸请求（不带 `-x`）出口 IP = `192.3.86.141`，接管正常 |
| 代理到 accounts.x.ai（TCP） | 经 7897 与裸请求均 `307 → /sign-in?redirect=account`，`Server: cloudflare`、`CF-RAY: …-SJC` |
| x.ai 全链 | `x.ai` 200 / `grok.com` 200 / `api.x.ai` 421 / `docs.x.ai` 308 / `status.x.ai` 200 / `auth.*` 404（后几项为根路径正常响应） |
| UDP 中转 | C 上起 UDP 回显（19999），本机经 TUN 收到 `PONG` |
| 系统代理设置 | `ProxyServer=127.0.0.1:7897`，端口在监听 |
| QUIC 抑制 | profile 已加 `AND,((NETWORK,udp),(DST-PORT,443)),REJECT`，运行时规则 `#31` 确认加载，**现象不变** |
| 进程/端口规则 | `DST-PORT 3389/5938`、`PROCESS-NAME mstsc/msrdc` 均已加载（`#9`–`#12`） |

**误判澄清**：在 C 上直接 `curl https://accounts.x.ai/` 返回 `403`（`server: cloudflare`，
带 `__cf_bm` cookie），WARP 出口（socks5 40000）同样 403——这是 **Cloudflare 对 curl 的
TLS 指纹做的机器人拦截，不是封锁服务器 IP**；经隧道时用的是 xray 的 Go TLS 指纹，
因此返回正常 307。勿据此判断"IP 被墙"。

**未验证的假设（下次从这里接手）**：
1. QUIC/HTTP3：本机与 C 均无可用 QUIC 客户端（C 的 OpenSSL 3.0.13 不带 `-quic`），
   未能直接验证；但 UDP 443 全局 REJECT 生效后现象不变，说明**可能不是 QUIC**，
   或浏览器的请求未落入该规则（例如扩展自建代理、DoH 直连）。
2. 浏览器侧状态：未验证无痕窗口、换浏览器（Firefox 默认不启用 HTTP/3）、清 HTTPS
   记录缓存/HSTS、禁用扩展。
3. 浏览器请求是否真的经过 TUN：需用 mihomo 管道 API `GET /connections` 观察浏览器
   连接的实际规则命中与出口。
4. Cloudflare 针对该站点的 WAF/地域规则（需真实浏览器 TLS 指纹才能复现）。

**最小验证步骤（下次）**：
1. `GET /connections` 抓浏览器请求：**若无记录 = 浏览器根本没走代理**，问题在浏览器侧，
   与代理无关，直接查扩展/DoH/QUIC。
2. 同机换 Firefox 复现一次，区分浏览器内核差异。

**影响面**：仅 `accounts.x.ai` 的浏览器访问。同日已生效并保留的配置改动：
`AND,((NETWORK,udp),(DST-PORT,443)),REJECT`、RDP 直连规则（3389/5938/进程）。

## 2026-10-31 CRASH-013 结案遗留：治理门禁阻断 `DeepSync.dproj` 改序 commit（**已解除，2026-10-31 主控处置**）

来源：`docs/WO-20261028-DeepSync-CRASH-013-开发甲-第四轮报告.md` §5、`docs/WO-20261028-DeepSync-CRASH-013-主控审核-第四轮-结案.md` §2.6。
dproj 搜索路径改序 hunk 已验证并暂存（`git diff --cached` 仅 1 hunk，取证 `.tmp/wo013c/evidence/dproj_reorder_only.diff`），commit 曾被治理门禁阻断，两因均已处置：

1. ~~**pre-commit 门禁要求的修复工具自身损坏**~~ **已修**：`.ai-policy\projects.json` 残留 5 个指向已删除目录的生成目标
   （`_mc-x06-r9-*` ×3、`DeepShine-R10-clean`、`DeepSpec`），写模式必然撞死路径。已清理清单，
   失效策略源 `projects\*.md` 移入 `.ai-policy\backup\`。`sync-agents.ps1` 本身无缺陷（-Check 与写模式在 pwsh 7 下均正常）。
2. ~~**顶层目录 `09_工程脚本` 不在 Layout 白名单**~~ **已删**：该目录仅含空目录 `bcw\.fallback_queue`（BCW 工具残留队列，
   git 零跟踪），非项目内容，未白名单化。`scan` 目录此前已人工加入 AGENTS.md 但未回写策略源（SSOT 违例），
   本次回写 `.ai-policy\projects\DeepSync.md` 并重新生成 AGENTS.md。
   三道门禁检查（sync -Check / check-layout / skills register）2026-10-31 全部通过。
   **潜在复发点**：BCW 工具仍可能向本仓库倾倒队列目录——若复现，修 BCW 的路径配置而不是加白名单。

## 2026-10-31 CTF Compatibility spike：未证实（WO-20261031-DeepSync-AUTOFIX-DIFF R2 时限收工）

- **结论**：`HKCU/HKLM\Software\Microsoft\CTF\Compatibility\<exe>` 与 AppCompatFlags
  `~ DISABLETSF` shim 两条线均**未证实可行**——不是「试了无效」，而是**载体当天下午失去
  可复现性**，矩阵全部不可判读。
- **载体失效证据**：极简 VCL 宿主（`.tmp/wo013e/MiniVCL.dpr`，10-31 07:03 实测窗内 6/6 崩）
  在 14:14 同一列表形态下 18 连 0 崩、模块表无 `jpTSF.ime`（msctf 已载）——注册表成员资格
  不再触发 TIP 激活。`jpTSF.ime` 文件未变（size=3122288，mtime=10-21 16:43）。
- **已试旗标（均不可判读，非「无效」）**：`CTF\Compatibility\<exe>` 下
  `DisableTSF=1`、`EnableTIP=0`、`DisableTIP=1`、`DisableIMT=1`、`CTFDisableTIP=1`、
  `AppCompatFlags\Layers\<全路径>` = `~ DISABLETSF`。证据
  `.tmp/wo013e/evidence/ctf_spike_matrix.csv`、`ctf_spike_console.txt`。
- **下次从这里接手**：先回答「为什么列表成员不再触发激活」——候选：CTF 服务状态传播
  （add/remove 多次循环后 ctfmon 需要注销/重启重新传播）、默认 profile 状态、
  10-31 上午与下午之间主控审计会话的某些操作。恢复可复现性后矩阵才有意义；
  且达标线含「微软拼音仍可输入中文」（②），任何整进程 TSF 禁用旗标天然不满足②。
- **顺带记录**：`TRegistry.GetValueNames`（Delphi 13.1，本机实测）枚举长值名（≥69 字符的
  `0804:{CLSID}{CLSID}`）会静默漏项，同键 .NET/reg query 可见全部值——读该键必须走
  WinAPI 直接枚举（`uImeGuard.pas` 已是此写法）。

## 2026-11-30 M2 阻断已关闭：离线许可导入回滚

`TDeepSyncUnlock.ImportOfflineLicenseFileInternal` 在导入前快照旧许可证密文、运行时授权与两层 Air-Gap 配置，激活失败时整笔恢复；失败注入与冷启动权限一致性回归见 `Tests/TestCompatibility.pas` 的 `Test_ImportFailureRestoresCertificateAndRuntimeState`，原始证据见 `.tmp/wo-v2-ga/m2/license_rollback_tests4.log`。

## 2026-11-27 待决冲突队列：决策通道已接线（WO-002 R4 → WO-20261128-DeepSync-V2-GA-M2.5 关闭）

`TTaskManager.FPendingConflicts` 的 1000 条硬上限（超限淘汰最旧并记 Warning，见
`uTaskManager.pas` 的 `HandleCloudConflict` / `MAX_PENDING_CONFLICTS`）保留。原先
"队列只进不出"的挂账已由 M2.5 关闭：

- IPC 协议补齐 `agent.conflicts.list` / `agent.conflicts.resolve`（`uOmniIPC.pas`），
  Agent 侧列表/出队统一走 `FPendingConflictsLock`（`uAgentHost.pas` +
  `uTaskManager.ResolvePendingConflict`），UI 侧由 `TOmniAgentSupervisor` 只读代理，
  不直连业务库。
- 主控在后台心跳轮询待决冲突，调起 `uConflictResolveForm` 让用户裁决，裁决经
  `agent.conflicts.resolve` 回传 Agent 出队；同一条冲突不会重复提示。
- 端到端 IPC 用例见 `Tests/TestTaskManagerSmoke.pas`。

**残余口径（非阻断）**：当前裁决仅将冲突从待决队列移除并记 `conflict.resolved` 事件，
真正的落盘重放由同步引擎的决策回路承担；`uTaskManager` 仍由内部同步流程调用
`HandleCloudConflict` 入队。

## 2026-10-31 `TestSyncthingManagement` 集成测试等待无超时（**2026-12-05 已关闭**）

来源：`docs/WO-20261031-DeepSync-IME-GUARD-开发甲-请求审核报告.md` §6.5。该测试拉起真实
syncthing 等 REST API 就绪，等待**无超时兜底**；环境异常时无限挂起，看门狗按设计终止 runner
（无 TESTING ENDS → 完整性检查正确拒绝放行），表现为全量门禁偶发整轮挂死（10-31 当日 4 轮中 2 挂 2 过，
清孤儿 syncthing 后复绿）。与本日两工单改动零接触。

**关闭结论（WO-20261205-DeepSync-GA-M3-WP05-B2B3，Batch 2）**：

挂死根因不在测试侧等待，而在被测代码的两处**无界等待**：

1. `TSyncthingProcess.StopMonitorThread` 用无参 `FMonitorThread.WaitFor`（Delphi 的
   `TThread.WaitFor` 不接受超时参数）。监控线程每轮 `Sleep(2000)`，且 `Stop` 分支会再次进入
   `Start`（`CreateProcess`），任一处卡住即把 `Stop`/`Destroy` 连同上层任务管理器一起拖死。
   已改为**有界轮询** `ThreadRef.Finished`，上限 `MONITOR_STOP_TIMEOUT_MS = 8000`；超时后
   放开 `FreeOnTerminate` 让线程自释放，`Stop` 立即返回，不再二次阻塞。
2. 同族需要审视的 `IsGuiAddressServed` 阻塞 `connect`：**经隔离实验证明无需改动**。
   该探测目标恒为 `127.0.0.1:<gui-port>`，回环地址上对已关闭端口 `connect` 会立即收到
   RST 并返回失败（实测毫秒级），不存在远端不可达场景下的 SYN 重试（约 21 秒）。
   曾尝试改为 `FIONBIO` + `select` + `SO_ERROR` 有界探测，**回退对照实验显示该改动会稳定
   破坏 `Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync`（3/3 失败，耗时打满 60s
   超时窗口）**，且引入非阻塞 socket 状态机复杂度，收益为零。故**撤销**，保留原阻塞实现。

审计确认以下等待**均已带超时**，无需改动：`Stop`（`WaitForSingleObject` 8000/5000ms）、
`TryGracefulShutdown`（`ConnectionTimeout=3000`/`ResponseTimeout=5000`）、
`IsOurSyncthingInstance`（3000/5000）、`EnsureSyncthingProcessReady`（10 秒 `Deadline`）、
测试侧 `WaitForDiscoveryTestClient`（`ADeadline` 参数 + `Sleep(200)`）、python 就绪等待
（10 秒 `Deadline` + `WaitForSingleObject(PythonHandle, 0)` 提前退出检测）。

验证：`-i:SyncthingIntegration` 连续 3 轮 **10/10 通过、0 Failed / 0 Errored**，
测试结束零孤儿 `syncthing.exe`（本机仅存用户自装实例，非测试残留），
日志 `.tmp/wo-v2-ga/m3/final-r1..r3.log`。

**关于分类口径的更正**：`TestSyncthingManagement` 标注了 `Category('SyncthingIntegration')`，
但 `run_tests.bat` 的 Fast 阶段排除列表是 `-e:Subprocess,CrossProcess,SlowIntegration`，
**不含该类别**，因此本 fixture 实际仍随 Fast 阶段执行。这一点已核实并按实情写入
`Tests/TestSyncthingManagement.pas` 的 fixture 注释；本批不擅自扩充门禁排除列表
（属门禁策略变更，应由主控裁决）。测试侧等待与产品侧等待均已带截止时间，故不排除也不挂死。

顺带修复同批检出的 M3.1 遗留缺陷：`uTaskManager.pas` `StartRemoteTask` 的
`TrFmt('TaskManager.Core.RemoteSyncPreparingFmt', ...)` 中文模板含 3 个占位符
（`%s`/`%s`/`%d`）而参数数组只传 `[Task.Name]`，运行期必抛
`No argument for format`（`Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig`
即因此 Errored）。已补齐 `Task.RemoteTaskData.LocalPath` 与 `RemoteDeviceCount`。

