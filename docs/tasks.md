# OmniSync 全能同步 - 当前任务

**创建日期**: 2025-12-05
**更新日期**: 2026-03-30
**状态**: ✅ 代码开发已结案；本地可控范围内的 Google Drive 主流程、屏幕共享 WebRTC/P2P 主路径、Relay 回落策略与 relay v1 消息/控制/session runtime、桥接接线及 TLS/客户端证书基础、基于 Syncthing device addresses/config.xml 的 relay host、viewer relay 地址与屏幕共享设备列表枚举回退、relay TLS/OpenSSL 错误透传与 invitation endpoint fallback 回归、relay 证书发现与 `TSyncthingAPI.ConfigPath=config.xml` 运行时回退对文件路径的兼容、relay TLS 端点 `?id=` 前置校验、TLS JoinRelay hint 语义收口、relay TLS `ServerName`/SNI 接线、基于证书 SHA-256 的 relay-id pinning 运行时、同 endpoint relay URL 在 connections/config 回退间的 query 合并优先级、外部公网 Relay 验收入口、relay 失败后桥接层 P2P fallback 自动回归与 `TryConnectP2P` 等待链路收口、直连 TCP 失败后桥接层 P2P fallback 自动回归、bridge 级跨进程 relay/direct failure -> P2P fallback 自动回归与 `--screen-share-bridge-helper` helper、跨进程 bridge fallback 在可配置候选改写策略、显式剥离 loopback candidate、可注入 signaling delivery delay、按信令类型延迟覆写、按信令类型丢前 N 条消息、支持乱序投递与“前两条 offer / answer 丢失、首条 delayed-answer 或 delayed-offer 乱序到达、以及 dropped-first-offer + delayed-first-answer / delayed-retried-offer / delayed-retried-offer + delayed-first-answer、前四条 offer + 前四条 answer、前八条 offer + 前八条 answer、前十二条 offer + 前十二条 answer、前十六条 offer + 前十六条 answer 连续丢失后仍可恢复”条件下的自动回归、signaling runtime 批量 drain 与 bridge 级 20 秒 P2P 等待窗收口、非 Windows 屏幕/音频/直连 TCP/协议/P2P/观看器 UI，以及任务管理/快传/Syncthing API、`uAtomicWrite`、`uSyncthingProcess` 的编译级清理已全部收口；当前剩余事项只包括外部环境验收、真实账号验证、非 Windows 实机验证与人工验收

## 当前事实

- **当前版本**: `v1.1.1-dev`
- **开发状态**: ✅ 代码开发结案；当前不再保留新的本地功能开发项，剩余事项仅依赖公网 relay、真实 Google 账号、Linux/macOS 实机/CI 或人工验收
- **编译状态**: ✅ 主程序与测试程序可编译
- **测试状态**: ✅ 最新可信全量 DUnitX 基线仍为 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`（2026-03-11）；2026-03-29 既有定向回归已验证 `TestScreenShare = 71/71`、`TestCloudStorage.TTestCloudStorageFactory = 7/7`、`TestUIForms.TTestUIForms = 32/32`、`TestTaskManager = 27/27`、`TestTCPTransfer = 37/37`、`TestAtomicWrite = 9/9`、`TestSyncthingManagement = 7/7`，且 `OmniSyncTests.exe --relay-acceptance help` 可正常输出验收入口说明；2026-03-29/30 新增 `TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithDroppedFirstOffer_AndDelayedRetriedOffer_AndDelayedFirstAnswer = 1/1`、`TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstFourOffersAndFirstFourAnswersDropped = 1/1`、`TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstEightOffersAndFirstEightAnswersDropped = 1/1`、`TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstTwelveOffersAndFirstTwelveAnswersDropped = 1/1` 与 `TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstSixteenOffersAndFirstSixteenAnswersDropped = 1/1` 已通过；2026-03-30 结案前最终本地回归再次验证 `build_tests.bat`、`TestTCPTransfer = 37/37`、`TestTaskManager = 27/27`、`TestAtomicWrite = 9/9`、`TestSyncthingManagement = 7/7`、`TestCloudStorage.TTestCloudStorageFactory = 7/7`、`TestUIForms.TTestUIForms = 32/32`、`TestScreenShare...WithFirstSixteenOffersAndFirstSixteenAnswersDropped = 1/1`，且 `OmniSyncTests.exe --relay-acceptance help` 仍可正常输出验收入口说明
- **文档状态**: ✅ `tasks.md` / `history.md` / `bugfix.md` / `CHANGELOG.md` 已按 2026-03-30 代码现状重新对齐，并持续补齐到 Phase 84 / bug `#78`~`#118`
- **历史归档**: ✅ 已完成阶段与里程碑已归档到 [history.md](history.md)
- **缺陷归档**: ✅ 已修复问题统一记录到 [bugfix.md](bugfix.md)

## 待外部验收与结案后事项

### P1：WebRTC 主流程收口
- [ ] 完成 `relay://` 主路径的真实公网 Relay 实机互通与生产验收；当前已完成 relay v1 消息层、`JoinRelayRequest / ConnectRequest / SessionInvitation` 控制面、session 隧道、`TSyncthingScreenShareBridge` 的 relay runtime 接线、基于 Syncthing `cert.pem/key.pem` 的 TLS 客户端证书基础、`RequestSession` 的 TLS/OpenSSL 异常错误透传、广播端/观看端从 `/rest/system/connections` 与 `TSyncthingAPI.GetDevices/config.xml` 的 relay 地址发现回退、屏幕共享设备列表在“缺设备/缺地址”场景下对 `TSyncthingAPI.GetDevices/config.xml` 的 relay 枚举回退、TLS relay 缺少 `?id=` 时的前置拦截、`ServerName`/SNI 与基于证书 SHA-256 的 relay-id pinning 运行时、同 endpoint relay URL 在 connections/config 回退间的 query 合并优先级、`TSyncthingAPI.ConfigPath=config.xml` 文件路径下的 devices/config 回退兼容，以及 `OmniSyncTests.exe --relay-acceptance listener|requester` 的外部验收入口；剩余重点是用真实 relay 验证 TLS-device-id、SNI/pinning、invitation endpoint fallback 与错误透传
- [ ] 在现有本地 `offer / answer + hole punching + data` 回归基础上，继续补更接近 NAT 场景的自动化验证
  当前已新增基于 `OmniSyncTests.exe --p2p-helper` 的跨进程 signaling/P2P 自动回归，真实走本地 HTTP signaling + 独立子进程数据面收发；另外 `TestScreenShare` 现已新增 `--screen-share-bridge-helper` 驱动的 bridge 级跨进程自动回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”和“直连 TCP connect 失败 -> signaling/P2P fallback 成功”，且 signaling mock 现在既支持保留原始 candidate、显式剥离 loopback candidate，也支持统一 delivery delay、按 `offer / answer / candidate / bye` 类型覆写延迟、按类型丢前 N 条消息，以及绕过 FIFO 头阻塞的乱序投递；生产 bridge 则已补 viewer 侧 offer retry、listener 侧 cached answer 复用、signaling runtime 单周期批量 drain，与 20 秒 P2P 等待窗收口，现已锁定 dropped-first-offer、dropped-first-two-offers、dropped-first-two-answers、out-of-order delayed-first-answer、out-of-order delayed-first-offer、dropped-first-offer + out-of-order delayed-first-answer、dropped-first-offer + out-of-order delayed-retried-offer、dropped-first-offer + delayed-retried-offer + delayed-first-answer、first-four-offers + first-four-answers dropped、first-eight-offers + first-eight-answers dropped、first-twelve-offers + first-twelve-answers dropped，以及 first-sixteen-offers + first-sixteen-answers dropped recovery。剩余重点是更强的信令乱序、连续多次丢包后的有限重试/退避策略，以及更贴近 NAT/异机网络约束的自动化场景，而不只是同机父子进程 loopback

### P1：Linux/macOS 继续收口
- [ ] 继续拆分 Linux/macOS 剩余真实平台阻塞，补平台适配层或降级路径
  当前已完成 `uScreenCapture` / `uAudioCapture` / `uSyncScreenShare` / `uScreenShareServer` / `uSyncthingRelay` / `uScreenShareProtocol` / `uP2PScreenShare` / `uScreenShareForm` / `uScreenViewerForm` / `uTaskManager` / `uQuickShareManager` / `uSyncthingAPI` / `uAtomicWrite` 的非 Windows 编译级清理，以及 `uSyncthingProcess` 的 compile-safe stub 与显式 unsupported 错误透传；`uSyncScreenShare` 光标获取已切到 FMX 平台服务，广播控件与观看器置顶按钮也已按平台能力显式降级。当前剩余重点已收敛到真实直连 TCP / Relay 网络实现、真正的 Syncthing 进程管理、系统托盘 / 单实例 / 自启动等运行期平台能力
- [ ] 优先补 Linux/macOS 目标的编译烟测，验证屏幕共享协议、P2P 屏幕共享、查看器窗体与桥接链路在非 Windows 下至少可编译并按预期降级
- [ ] 在编译烟测稳定后，补托盘、单实例、自启动、全局热键、音频捕获、屏幕捕获等模块的运行期降级策略
- [ ] 梳理非 Windows 下的打包、默认数据目录、浏览器/文件打开、用户目录与主机信息读取验证

### P2：云存储继续验收
- [ ] 用真实 Google 账号执行 OAuth / 列表 / 下载 / 上传端到端验收，确认主流程在真实服务端可用
- [ ] 补 Google Drive 的分页、大目录、覆盖策略与异常回退自动化回归

### P2：既有人工验收
- [ ] 主窗体瞬态 UI 人工验收：状态面板、Quick Transmit Overlay、等待提示、主窗体隐藏/恢复后不残留
- [ ] 设备管理人工验收：设备列表读取、默认设备名/预览文案、设备新增/删除、远程任务暂停/恢复
- [ ] 局域网同步卡死（#51）人工回归验证，确认运行/停止切换后不再出现界面无响应
- [ ] 远程命令人工验收：首次复制、弹窗内“再次复制”按钮与 `TRemoteCommandDialog.Execute` 模态展示
