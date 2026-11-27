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

### B. ScreenShare 桥接用例：并非"批次争用"，独立批次同样失败（未修）

把跨进程用例单独成批跑（`--run:TestScreenShare.TTestRelayBridgeIntegration,TestTCPTransfer.TTestP2PCrossProcess`，
30 条）仍失败 4 条，所以**不是**全量 495 条一起跑的时序争用，而是本环境下稳定复现的失败：

- `..._WithFirstTwoAnswersDropped`：Viewer log should expose the second offer retry that recovered from the dropped first two answers
- `..._WithFirstSixteen...`：... at least the sixteenth offer retry ...
- `..._WithFirstTwelve...`：... at least the twenty-fourth offer retry ...
- `..._WithFirstSixteenOffersAndFirstSixteenAnswersDropped`：... at least the thirty-second offer retry ...

全部是 **viewer 端日志断言失败**（预期出现第 N 次 offer retry，实际没有）。
`TestTCPTransfer.TTestP2PCrossProcess` 在同一批次里是通过的，所以问题集中在
RelayBridge 的 viewer 日志采集/重试计数上，与本次同步引擎改动无关（改动前基线即失败）。

**待办**：查 viewer 进程的日志转发链路（是否因跨进程 stdout 缓冲/落盘时机导致断言读不到），
以及重试计数是否符合预期；属 ScreenShare 子系统，未在本次范围内修。

### C. 并发写共享集合（本次修复中新发现，未修）

`TTaskManager` 的 `FRealtimeEngines` / `FRealtimeDatabases` / `FCancelTokens` /
`FRunningTaskIDs` / 三个 helper 字典会被两条路径并发写：Agent 的 IPC 服务线程
（`StopLocalTask`/`DeleteLocalTask`/`StartLocalTask`）与主线程的 `TThread.Queue`
完成回调（注册/摘除引擎与 DB）。`TDictionary` 非线程安全。UI 托管配置下这是真实的
数据竞争/AV 风险；无头 Agent 下两条路径通常落在同一线程所以尚未爆。
本轮只给新增的 `FRealtimeEnginesDraining` 加了锁（`FRealtimeEnginesDrainingLock`）。
**待办**：用一把锁统一保护上述集合的两侧写入口。

### D. 单文件 IO 兜底路径仍可能泄漏（设计取舍，未消除）

`TSyncTask.Destroy` 的 15s 兜底：防抖线程仍卡在单个 IO 时，按设计泄漏引擎 +
锁/事件/缓冲 + 线程对象并打 Error 日志。此时 `inherited Destroy` 会释放
`TSyncTask` 实例本身，而线程可能仍在其中执行 `ExecuteIncremental`
（访问 `FSourcePath`/`FTargetPath`/`FDatabase`/`FOnComplete`）。
>15s 的单文件 IO 仍是崩溃窗口，代码注释已声明该取舍。
`ExecuteSequentialCopy`/`ExecuteParallelCopy` 取消时也会留下截断的目标文件
（`CopyWithRetry` 中途 abort，不像 `CopyFileChunked` 的取消分支会删半成品）；
后续 `DetermineNeedCopy` 以 size/mtime 比对会重拷，不丢数据。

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

## 2026-11-27 待决冲突队列：容量已有界，但决策通道仍未接线（WO-002 R4 登记）

`TTaskManager.FPendingConflicts` 现在有 1000 条硬上限（超限淘汰最旧并记 Warning，
见 `uTaskManager.pas` 的 `HandleCloudConflict` / `MAX_PENDING_CONFLICTS`），内存不再
无界增长。但**队列只进不出**：

- 无头 Agent 把冲突记进队列并跳过该项，注释里写的是"UI 进程通过 IPC 读取
  `GetPendingConflicts` 并把用户决定回传"，而 IPC 协议里**没有**读取待决冲突的
  action，也没有提交决定的 action；UI 侧同样没有对应的面板。
- 结果是：配置为 `ccsManual` 的任务在无头 Agent 上遇到冲突会一直跳过，用户看不到
  也处理不了；队列满 1000 条后开始静默丢最旧（有 Warning 日志，但无人消费）。

**待办（独立工单）**：补 `conflict.list` / `conflict.resolve` 两个 IPC action，
UI 侧加待决冲突面板，并把"跳过"与"待用户决策"两种状态在任务详情里区分开。
在此之前不要对外宣称"支持人工冲突处理"。

## 2026-10-31 `TestSyncthingManagement` 集成测试等待无超时（范围外，未修）

来源：`docs/WO-20261031-DeepSync-IME-GUARD-开发甲-请求审核报告.md` §6.5。该测试拉起真实
syncthing 等 REST API 就绪，等待**无超时兜底**；环境异常时无限挂起，看门狗按设计终止 runner
（无 TESTING ENDS → 完整性检查正确拒绝放行），表现为全量门禁偶发整轮挂死（10-31 当日 4 轮中 2 挂 2 过，
清孤儿 syncthing 后复绿）。与本日两工单改动零接触。**待办**：为该等待补超时（一个独立小改动，
顺带审视同族集成测试的等待模式）。

