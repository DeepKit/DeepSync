# OmniSync 全能同步 - 当前任务

**创建日期**: 2025-12-05
**更新日期**: 2026-04-03
**状态**: 🔄 代码开发继续推进中。本轮新增完成“主界面懒加载继续收口 + 远程同步列表样式对齐 + 机器列表/日志页空白文案修复 + 一级页签‘功能介绍’ + 主界面状态 fallback 中文化与 i18n 导入版本升级”。当前未结事项继续收敛到真实双机验收、关闭期 AV 的实机回归、以及代理共享能力联调

## 当前事实

- **当前版本**: `v1.1.1-dev`
- **开发状态**: ✅ `远程代理出口 / 代理共享隧道` MVP 已完成代码落地；当前新的本地开发主项已经从“无新增功能”调整为“继续验证并决定是否向系统级 VPN 演进”
- **编译状态**: ✅ 2026-04-03 已再次验证主程序与测试程序可编译
- **测试状态**: ✅ 在保留既有 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored` 历史可信基线之外，2026-04-01 新增 `TestRemoteProxyTunnel = 2/2`，覆盖远程代理隧道 frame parser 拆包重组，以及 loopback mock 下“消费机本地监听 -> OmniSync 隧道 -> 代理机本地代理出口 -> 回包”的端到端链路；同日 `build_tests.bat` 与主程序 Debug Win64 编译均已通过
- **文档状态**: ✅ `tasks.md` / `history.md` / `bugfix.md` 已按 2026-04-03 的主界面懒加载、远程同步列表对齐、功能介绍页与 i18n 收口现状再次对齐；外测清单见 [测试包外测清单.md](测试包外测清单.md)
- **历史归档**: ✅ 已完成阶段与里程碑已归档到 [history.md](history.md)
- **缺陷归档**: ✅ 已修复问题统一记录到 [bugfix.md](bugfix.md)

## 当前开发焦点

### P0：三进程架构拆分方案（已确认）
- [x] 将当前单体程序拆为 3 个可独立升级的进程：
  `OmniSync.exe` = 主 UI + 常规交互；
  `OmniSync.Agent.exe` = `TTaskManager + Syncthing API/Process + 云同步/远程同步/链式代理`；
  `OmniSync.ScreenAgent.exe` = 屏幕共享 / 观看 / P2P / Relay / 编解码
- [x] 主 UI 进程只保留页面、向导、日志查看、设置编辑、状态展示、托盘与用户动作入口；不再直接持有 `TTaskManager`、`TSyncthingAPI`、`TSyncthingProcess`
- [x] `OmniSync.Agent.exe` 成为唯一“任务与同步真相源”：
  统一持有 DataDB、同步任务状态、Syncthing 生命周期、设备快照、远程同步、链式代理、云同步执行
- [x] `OmniSync.ScreenAgent.exe` 成为唯一“屏幕共享真相源”：
  统一持有屏幕采集、广播、观看、P2P/WebRTC、Relay、屏幕共享日志与状态
- [x] 进程通信采用本机命名管道，消息体用 JSON；不再保留 `localhost HTTP + JSON RPC` 过渡方案
- [x] 数据所有权建议如下：
  `OmniSync.Agent.exe` 独占任务数据库写入；
  `OmniSync.ScreenAgent.exe` 不直接写主任务数据库；
  `OmniSync.exe` 默认不直接写运行态，只通过 IPC 发命令，避免三进程并发写库
- [x] 日志建议改为“各进程本地采集 + UI 聚合展示”：
  UI 订阅 Agent / ScreenAgent 的日志流并按 `全部 | 同步 | 机器 | 屏幕共享 | 错误` 分类
- [x] 生命周期建议如下：
  启动主 UI 时优先拉起 `OmniSync.Agent.exe`；
  `OmniSync.ScreenAgent.exe` 按需启动；
  UI 退出时可配置为“仅隐藏到托盘”或“通知 Agent/ScreenAgent 一并退出”
- [x] 首批拆分顺序建议：
  Phase A：直接建立三进程骨架与命名管道协议，不做单进程兼容层
  Phase B：把 `TTaskManager + TSyncthingAPI + TSyncthingProcess` 一次性迁入 `OmniSync.Agent.exe`
  Phase C：把屏幕共享相关窗体与 runtime 一次性迁入 `OmniSync.ScreenAgent.exe`
  Phase D：`OmniSync.exe` 全量切到 IPC 调用，移除对任务管理与屏幕共享 runtime 的直接引用
  Phase E：清理 UI 进程中的重模块引用，重新评估启动内存
- [x] 预期收益：
  主 UI 工作集明显下降；
  UI 与后台任务解耦，减少锁竞争和关闭期 AV；
  屏幕共享崩溃或卡顿不再直接拖死主界面
- [x] 当前关键风险：
  三进程状态一致性、日志聚合、关闭顺序、自动拉起与异常恢复需要统一协议；
  现有代码中 `uMainForm` 对 `TTaskManager` 的直接调用很多，第一阶段会有一批接口搬迁工作
- [x] 三项正式决策已确认：
  1. 不做过渡方案，直接上命名管道 + JSON 的正式三进程架构
  2. 托盘继续归 `OmniSync.exe`
  3. `ScreenAgent` 默认按需启动，不常驻
- [ ] 下一步进入正式开发：
  1. 定义共享 IPC 协议单元、命令模型与事件模型
  2. 新建 `OmniSync.Agent.exe` / `OmniSync.ScreenAgent.exe` 工程骨架
  3. 首先迁移 `TTaskManager + Syncthing API/Process`

### P1：远程代理出口 / 代理共享隧道
- [x] 明确当前需求先做“消费机借代理机的代理出口”，而不是直接跳到 Tailscale/WireGuard 类系统 VPN
- [x] 新增 `uRemoteProxyTunnel.pas`，基于既有 Syncthing direct/relay bridge 实现 TCP 多路复用隧道
- [x] 代理机端支持共享本机已有代理入口（默认 `127.0.0.1:7890`）
- [x] 消费机端支持暴露本地监听端口（默认 `127.0.0.1:17890`），供第三方分流代理软件作为上游使用
- [x] 设置页已新增代理共享/使用配置，并接入主窗体运行时重载
- [x] 新增 `TestRemoteProxyTunnel` mock 回归，验证 frame parser 与 loopback 端到端链路
- [ ] 用真实双机验证 direct/relay 两条链路下的 SOCKS/HTTP 上游代理互通
- [ ] 验证典型分流场景：国内直连、国外走代理机、指定 IP/CIDR 强制走代理机
- [ ] 决定下一阶段是否继续做 UDP 转发、虚拟网卡、路由注入、DNS 与整机 VPN

### 当前范围边界
- [x] v1 只转发 TCP 字节流，不负责系统路由、虚拟网卡、虚拟 IP、整机 DNS 或全局代理接管
- [x] v1 面向“消费机上已有分流代理软件”的使用模式；分流规则本身仍由用户的代理软件维护
- [x] WebRTC/P2P 仍不是远程代理隧道 v1 的目标路径；当前实现明确复用更稳的 direct/relay 桥接

### P1：主界面信息架构重构
- [x] 主界面已切换为一级页签：`同步列表 | 机器列表 | 日志窗口`
- [x] `同步列表` 已增加二级页签：`局域网同步任务 | 远程同步任务`
- [x] 顶栏已收口到 `分享屏幕 | 复制本机ID | 设置`
- [x] 机器列表已接管“添加机器 / 导入远程同步 / 复制设备ID / 删除机器”主入口
- [x] 进入一级/二级页签时已增加异步刷新提示条，避免无提示地直接刷新
- [x] “添加机器”已从旧设备管理窗收口为两步轻向导：输入设备 ID -> 可选命名 -> 完成并测试连接
- [x] 日志窗口已拆成分类子页签：`全部 | 同步 | 机器/连接 | 错误`
- [x] 已修复 `快传` 打开时报错 `BgRectangle.Fill.Color: Invalid property value`
- [x] 已修复后台刷新时偶发 `A component named FrameDeviceCard already exists`
- [x] 已修复“添加机器”点击时报错 `Resource TAddMachineWizardForm not found`
- [x] “导入远程同步”已改为两步向导：粘贴/确认命令 -> 预览设备与目录 -> 导入
- [x] 从机器列表点击 `同步` 创建远程同步后，任务会立即启动，不再只是被动写入配置
- [x] 机器列表中离线机器已禁用 `快传` 与 `同步`
- [x] 日志窗口已新增 `屏幕共享` 子页签，主窗体可汇总分享屏幕日志
- [x] 屏幕共享目标列表已排除本机，并允许保留离线设备作为可选目标
- [x] 屏幕共享浮动工具条已支持拖动
- [x] 本机实时同步任务关闭应用后会保留自动恢复意图，二次启动不再普遍丢失运行态
- [x] 本机实时同步任务自动恢复状态已从 `data/local_task_runtime.json` 收口到 `DataDB.sync_tasks.auto_resume`，源码中的运行态 JSON 路径已移除
- [x] 云同步任务与凭据已从 `data/cloud_tasks.json` 收口到 `DataDB.cloud_tasks`，源码中的云任务 JSON 持久化/迁移路径已移除
- [x] 主界面本机信息已增加第二行链式代理状态摘要，便于用户直接看到未启用/待就绪/已配置/运行中
- [x] `en-US` / `zh-CN` 语言包已补齐当前代码引用的全部语言键，避免这轮测试包出现明显的 key 回退或硬编码漏翻
- [x] 已新增对外测试清单，便于朋友按同一口径做启动、同步、分享屏幕与链式代理验收
- [x] 一级页签已新增 `功能介绍`，用于直接说明局域网同步、远程同步、机器列表、链式代理、快传、分享屏幕与分类日志的产品能力
- [x] 机器列表页顶部两个按钮与日志窗口五个子标签已修复“懒创建后为空白”的问题，创建时即赋默认文案并参与后续 i18n 刷新
- [x] 远程同步任务列表已对齐局域网同步任务的行高、字体层级与小按钮布局，并补上本地目录/共享标识/设备数信息
- [x] 主界面设备服务状态、链式代理摘要、顶部/状态栏主要 fallback 已统一改为中文，同时将 `LANG_IMPORT_VERSION` 升级到 `2.4` 以强制重导语言包
- [x] 启动阶段已继续延后机器列表、日志窗口与功能介绍页的真实挂载，并移除首屏默认占位卡片，减少非当前页的启动开销
- [ ] 继续做主界面人工验收，确认新页签布局、机器向导与日志分类在真实使用流下无二次交互阻塞
- [ ] 实测确认内存占用是否继续下降，并决定是否要进一步把 `ScrollBoxDeviceFlow / LayoutLog` 从 `.fmx` 静态组件改为纯代码按需创建
- [ ] 实机回归关闭流程，确认退出期 `EAccessViolation` 已消失，且不再出现“隐藏后无法真正退出”
- [ ] 继续验证屏幕共享中“离线目标上线后加入观看”的产品闭环；当前已允许选离线机器并保留在允许列表，但仍需补真实通知/连接确认策略

## 待外部验收与结案后事项

### P1：WebRTC 主流程收口
- [ ] 完成 `relay://` 主路径的真实公网 Relay 实机互通与生产验收；当前已完成 relay v1 消息层、`JoinRelayRequest / ConnectRequest / SessionInvitation` 控制面、session 隧道、`TSyncthingScreenShareBridge` 的 relay runtime 接线、基于 Syncthing `cert.pem/key.pem` 的 TLS 客户端证书基础、`RequestSession` 的 TLS/OpenSSL 异常错误透传、广播端/观看端从 `/rest/system/connections` 与 `TSyncthingAPI.GetDevices/config.xml` 的 relay 地址发现回退、分享屏幕设备列表在“缺设备/缺地址”场景下对 `TSyncthingAPI.GetDevices/config.xml` 的 relay 枚举回退、TLS relay 缺少 `?id=` 时的前置拦截、`ServerName`/SNI 与基于证书 SHA-256 的 relay-id pinning 运行时、同 endpoint relay URL 在 connections/config 回退间的 query 合并优先级、`TSyncthingAPI.ConfigPath=config.xml` 文件路径下的 devices/config 回退兼容，以及 `OmniSyncTests.exe --relay-acceptance listener|requester` 的外部验收入口；剩余重点是用真实 relay 验证 TLS-device-id、SNI/pinning、invitation endpoint fallback 与错误透传
- [ ] 在现有本地 `offer / answer + hole punching + data` 回归基础上，继续补更接近 NAT 场景的自动化验证
  当前已新增基于 `OmniSyncTests.exe --p2p-helper` 的跨进程 signaling/P2P 自动回归，真实走本地 HTTP signaling + 独立子进程数据面收发；另外 `TestScreenShare` 现已新增 `--screen-share-bridge-helper` 驱动的 bridge 级跨进程自动回归，覆盖“relay connect 失败 -> signaling/P2P fallback 成功”和“直连 TCP connect 失败 -> signaling/P2P fallback 成功”，且 signaling mock 现在既支持保留原始 candidate、显式剥离 loopback candidate，也支持统一 delivery delay、按 `offer / answer / candidate / bye` 类型覆写延迟、按类型丢前 N 条消息，以及绕过 FIFO 头阻塞的乱序投递；生产 bridge 则已补 viewer 侧 offer retry、listener 侧 cached answer 复用、signaling runtime 单周期批量 drain，与 20 秒 P2P 等待窗收口，现已锁定 dropped-first-offer、dropped-first-two-offers、dropped-first-two-answers、out-of-order delayed-first-answer、out-of-order delayed-first-offer、dropped-first-offer + out-of-order delayed-first-answer、dropped-first-offer + out-of-order delayed-retried-offer、dropped-first-offer + delayed-retried-offer + delayed-first-answer、first-four-offers + first-four-answers dropped、first-eight-offers + first-eight-answers dropped、first-twelve-offers + first-twelve-answers dropped，以及 first-sixteen-offers + first-sixteen-answers dropped recovery。剩余重点是更强的信令乱序、连续多次丢包后的有限重试/退避策略，以及更贴近 NAT/异机网络约束的自动化场景，而不只是同机父子进程 loopback

### P1：Linux/macOS 继续收口
- [ ] 继续拆分 Linux/macOS 剩余真实平台阻塞，补平台适配层或降级路径
  当前已完成 `uScreenCapture` / `uAudioCapture` / `uSyncScreenShare` / `uScreenShareServer` / `uSyncthingRelay` / `uScreenShareProtocol` / `uP2PScreenShare` / `uScreenShareForm` / `uScreenViewerForm` / `uTaskManager` / `uQuickShareManager` / `uSyncthingAPI` / `uAtomicWrite` 的非 Windows 编译级清理，以及 `uSyncthingProcess` 的 compile-safe stub 与显式 unsupported 错误透传；`uSyncScreenShare` 光标获取已切到 FMX 平台服务，广播控件与观看器置顶按钮也已按平台能力显式降级。当前剩余重点已收敛到真实直连 TCP / Relay 网络实现、真正的 Syncthing 进程管理、系统托盘 / 单实例 / 自启动等运行期平台能力
- [ ] 优先补 Linux/macOS 目标的编译烟测，验证分享屏幕协议、P2P 分享屏幕、查看器窗体与桥接链路在非 Windows 下至少可编译并按预期降级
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
