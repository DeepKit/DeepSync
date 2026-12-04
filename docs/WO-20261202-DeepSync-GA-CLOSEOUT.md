# WO-20261202-DeepSync-GA-CLOSEOUT｜Windows 正式版收口执行单

状态：OPEN。基线 `ba9e669` 包含历史列表构造期修复。目标是交付可复核的 v2.0.0.0 安装版与便携版。产品范围、包白名单和验收标准见[GA 主工单](WO-20261128-DeepSync-V2-GA-MASTER.md) §2–4；历史实现与自动化证据见[M2 索引](WO-20261128-DeepSync-V2-GA-M2-完工报告.md)。不重复开发已通过的返工项。

契约摘要：`ba9e669/M2-candidate+live/M3-package+acceptance`。开发方实施并保留原始输出，主控独立复审，机主授权系统级与离屏操作。不改 Scan CLI/SPW 等无关工作，不使用真实客户许可证、支付信息、密钥或审计数据。冲突裁决仅验收决策回传与出队，不承诺文件重放。

| WP | 依赖及退出条件 | 状态 |
|---|---|---|
| 01 候选基线 | 构建 Release Win64 GUI/Agent，冻结四个运行文件的 SHA-256。Fast、AgentIPC 的计数和退出码独立对账，不抢占在用 IPC 管道。 | 2026-12-04 修复后已重建重冻结，四项哈希与构建/测试日志已本地对账；待机主独立复核 |
| 02 Air-Gap | 机主授权、确认无在用抓包会话或过滤器后，30 秒格式预检命中，再完成 180 秒事件级抓包。必存被测进程路径、范围内外流量、时间窗和同窗真实传输的双端哈希。证据不足不得记零外联。 | 待窗口 |
| 03 历史与服务 | 同一候选从主窗体点击历史、展示隔离记录；独立测试目录和服务名完成安装、RUNNING、停止、卸载，确认无残留。不得覆盖既有服务或终止他人会话。 | 发现历史管道读取缺陷（见 2026-12-04 条）；已修复并重冻结，待用新产物重测 |
| 04 M2 复审 | 核对 01–03 的原始输出、候选哈希、未清债务。代码或产物变动后重新建立相应证据；通过后才解锁 M3。 | 待前置 |
| 05 M3 开发 | 按主工单 M3.1–3.3 分批实施：双语词条对称、测试超时治理、版本与包白名单、敏感文件及调试节检查、便携包与静默安装包。每批先测试、再实现、独立提交。 | M3.1 重修完成（4 项 P0 清零，门槛全达；见 2026-12-04 M3.1 条），待主控复审；M3.2/M3.3 未启动 |
| 06 GA 终验 | 干净目录验证安装与便携两种形态：冷启动、同步、离线授权、导出、卸载与残留。核对包版本和哈希、记录回滚办法，主控签核后才可 CLOSE；不自动对外发布。 | 未启动 |

本轮证据位于 `.tmp/wo-v2-ga/m2/closeout-*`；M3 使用主工单约定位置。保留失败记录至复审完毕。临时证据不进入发布包。

2026-12-02 WP01：[Release 构建](../.tmp/wo-v2-ga/m2/closeout-release.log)、[四个产物哈希](../.tmp/wo-v2-ga/m2/closeout-hashes.log)、[双阶段原始输出](../.tmp/wo-v2-ga/m2/closeout-tests.log)。构建和测试均退出 0；Fast 399 发现、395 通过、4 忽略，AgentIPC 9/9，两阶段均无失败或错误。该结果不代替主窗体点击或服务实测。

2026-12-02 机主裁决——冻结候选与封版分离：

- **冻结**：源码基线 `ba9e669` 不变；四产物哈希以 [closeout-hashes.log](../.tmp/wo-v2-ga/m2/closeout-hashes.log) 为准。冻结仅锁定候选，不代表 M2 关闭。
- **2026-12-02 重冻结**：原 `closeout-*` 证据目录被清空，旧哈希（`f0083db1…` / `7c45cdff…` / `50ed76eb…` / `c0358d2d…`）对应的产物已不可复得。Delphi 构建含 PE 时间戳、非确定性，源码重建无法字节级还原旧产物。经机主授权，从 `ba9e669` 重新构建并以新哈希重冻结基线：`DCB6D516…`（DeepSync.exe）、`E460F888…`（DeepSync.Agent.exe）、`50ED76EB…`（sk4d.dll）、`C0358D2D…`（syncthing.exe）。同批产物已重跑 Fast + AgentIPC 两阶段，计数与退出码见 [closeout-tests.log](../.tmp/wo-v2-ga/m2/closeout-tests.log)；构建退出 0 见 [closeout-release.log](../.tmp/wo-v2-ga/m2/closeout-release.log)。三份证据均为本次重建原始输出，非旧日志原件。
- **2026-12-03 重冻结（syncthing 自升级后）**：机主授权按盘上现态重冻结。`DeepSync.exe` / `DeepSync.Agent.exe` / `sk4d.dll` 哈希不变；`syncthing.exe` 由实测窗口内自升级覆盖为 v2.1.7，新冻结哈希 `CD9AEA20…`（见 [closeout-hashes.log](../.tmp/wo-v2-ga/m2/closeout-hashes.log)；旧值备份 `closeout-hashes.log.pre-refreeze-20261203.bak`）。后续 WP02–03 必须以该批哈希为准；抓包窗口内测试配置仍写 `autoUpgradeIntervalH=0`，避免验收窗内再次改写候选字节。
- **2026-12-04 重冻结（WP03-a 历史管道缺陷修复后）**：机主授权修复并重冻结。WP03-a 实测中点击历史只弹 `Failed to load history`；诊断证据见 [history-ui](../.tmp/wo-v2-ga/m2/live/history-ui/)：handler 注入正常（`HANDLER-SET|assigned=True`、`FORMSCREATED-FIRED`）、IPC 本身可达（Python 直连 2–97ms），但 supervisor 侧 `LastError=Agent returned invalid JSON`。抓取坏响应原文确认：`agent.history.list` 完整响应 7472 字节；Delphi 侧只读到 3397 字节的中间段（缺头部、尾部完整）。根因在 `src/core/uNamedPipeJsonTransport.pas` 的 `ReadPipeMessage`：消息超过 4096 字节缓冲区时，第 1 次 `ReadFile` 返回 `FALSE + BytesRead=4096 + ERROR_MORE_DATA(234)`，原实现只在 `ReadFile=TRUE` 分支拼接，**丢弃了 4096 字节首块**，只保留尾段，导致 JSON 缺头、解析失败。历史有 27 条记录恰好触发，小响应（sys.get-info 等）不受影响，故此前 Fast/AgentIPC 全绿但未覆盖此路径。（早先版本声称「成功时 `LastError := ERROR_SUCCESS` 覆盖标志」是错误表述，已按主控 Win32 实测纠偏。）此批次修复被主控判为 REJECTED，见下方 2026-12-04 r3 条。修复后新哈希：`E3049855…`（DeepSync.exe）、`A9CCBE4B…`（DeepSync.Agent.exe），`sk4d.dll`/`syncthing.exe` 未变；旧值备份 `closeout-hashes.log.pre-refreeze-20261204-wp03a`。构建退出 0、Fast 395 通过 4 忽略 0 失败、AgentIPC 9/9、两阶段完整性校验一致，见 [closeout-tests-r2.log](../.tmp/wo-v2-ga/m2/closeout-tests-r2.log)。**注意**：代码与两个产物已变动，WP01–03 必须以新哈希批次重新建立证据；此前 WP01 复核与 WP02/WP03-b 的实测证据归属旧哈希批次，不得直接沿用到新批次。
- **2026-12-04 r3 重修（主控 REJECTED 后）**：按 [WO-20261204-DeepSync-GA-WP03A-REWORK-开发甲.md](WO-20261204-DeepSync-GA-WP03A-REWORK-开发甲.md) 清零 3 项 P0 / 2 项 P1。① TDD 先补三组 >4096B 分块单测到 `Tests/TestNamedPipeJsonTransport.pas`，未修代码先跑出红灯（2 errored：234 / 233），原始输出 [wp03a-r3-tdd-red.log](../.tmp/wo-v2-ga/m2/wp03a-r3-tdd-red.log)；② 按主控实测 Win32 `PIPE_READMODE_MESSAGE` 语义重写 `ReadPipeMessage`：`ReadOk=FALSE + ERROR_MORE_DATA` 时保留首块并续读，`ReadOk=TRUE` 直接结束且不读残留 `GetLastError`，`ERROR_BROKEN_PIPE` 按已读字节数 fail-closed，`Integer(BytesRead)` 消除 W1024，转绿见 [wp03a-r3-tdd-green.log](../.tmp/wo-v2-ga/m2/wp03a-r3-tdd-green.log)；③ `DeepSync.dpr` 的 193 行既有诊断脚手架备份至 [preexisting-DeepSync.dpr.patch](../.tmp/wo-v2-ga/m2/preexisting-DeepSync.dpr.patch) 并恢复 HEAD，干净重建见 [closeout-release-r3.log](../.tmp/wo-v2-ga/m2/closeout-release-r3.log)（退出 0、0 Error、0 Warning），二进制八项诊断标记全部未命中见 [closeout-bin-audit-r3.log](../.tmp/wo-v2-ga/m2/closeout-bin-audit-r3.log)；④ 双阶段全量 [closeout-tests-r3.log](../.tmp/wo-v2-ga/m2/closeout-tests-r3.log)：Fast 402 发现 / 398 通过 / 4 忽略 / 0 失败 / 0 错误，AgentIPC 9/9，两阶段完整性对账一致。r3 冻结哈希：`B516CD71…`（DeepSync.exe）、`97B57373…`（DeepSync.Agent.exe），`50ED76EB…`（sk4d.dll）、`CD9AEA20…`（syncthing.exe）未变；旧值备份 `closeout-hashes.log.pre-refreeze-20261204-r3`。**`E3049855…`/`A9CCBE4B…` 批次作废**；WP01–03 实测证据全部归属更早哈希批次，不得沿用。主控裁决：r3 经主控复审通过前不安排管理员离屏窗口，M2 不关闭、M3 不启动。
- **2026-12-04 M3.1 重修（B1 REJECTED 后）**：按 [WO-20261204-DeepSync-GA-M3-WP05-B1-REWORK-开发甲.md](WO-20261204-DeepSync-GA-M3-WP05-B1-REWORK-开发甲.md) 清零 4 项 P0。
  - **P0-1 假绿清零**：`Tests/TestBareResourceKeyLeak.pas` 补 `initialization TDUnitX.RegisterTestFixture(...)`——缺这一行时 DUnitX 静默报 `Tests Found : 0`，之前 8 条用例从未真正执行。`DEF_PATTERN` 从写死 `const AKey` 收严为 `^\s*function\s+Tr(?:Fmt)?\s*\(`，`USER_VISIBLE_UNITS` 由 11 扩到 28。全 `src/` 裸 `T(`/`TFmt(` 清零（`uMainForm` 15、`uTrayIcon` 1、`uSettingsForm` 103，另 16 单元 276+140）。
  - **红态实证**（非"看起来绿"）：临时注入 `FTooltip := T('App.Name');` 后精确转红 `Found 8 / Passed 7 / Failed 1`，报文指名 `src/core/uTrayIcon.pas -> 152`，见 [RED-proof](m3.1-barekey-RED-proof-r3.log)；还原后 8/8 全绿，见 [绿态](m3.1-barekey-run-r3.log)。
  - **P0-2 审计盲区**：`scripts/i18n_audit.ps1` 正则由 2 组扩到 4 组（`TFmt`/`T`/`TrFmt`/`Tr`），取值改 `for ($g = 1; $g -le 4; $g++)`；`Get-SourceFiles` 改 BFS + 显式目录排除，消除 `out\symtest\linkj` 悬空路径报错。盲区实测：引用键 **291 → 871**，即迁移后近 2/3 的键此前从未被审计覆盖。
  - **P0-3 门面唯一**：删除 `uSettingsForm.pas` 私有 `Tr` 副本，全 `src/` 仅 `uI18nText.pas` 保留定义；`Tr` 判空改为 `(Trim(Result) = '') or SameText(Result, AKey)`，按裁决删 `{$DEFINE I18NTEXT_WINDOWS}`。
  - **P0-4 词条对称**：清理 `QuickShare`/`ScreenShare`/`AntiTamper`/`RemoteProxy` 4 个源码零引用段（`Viewer` 本就不存在）；`zh-CN` 补 70 键、`en-US` 补 122 键后，再删除两侧单边死键（zh 26 / en 140，均实测零引用），达成 **两侧各 1210 键、差集 = 0**。18 个派生包按裁决 1 用 en-US 英文兜底各补 408 键。
  - **门槛证据**：审计 20 包全 `OK`（`missing=0` `empty=0`）`EXITCODE=0`，见 [审计](m3.1-i18n-audit-r2.log)；`build_all.bat Release Win64` 双工程成功、**0 Error / 0 Warning / 267 Hint（全既有）**，见 [构建](m3.1-build-r3.log)；测试工程编译退出 0，见 [测试构建](m3.1-testbuild-r3.log)。
  - **自查上报（非本轮 P0，未擅自扩改）**：批量替换过程中 23 处 `Tr('Xxx.Title', ...)` 的兜底值被统一误填为「选择远端文件夹」（涉及 `uUpgradeForm` 11、`uSettingsForm` 5、`uSyncHistoryForm` 4 等处），已按 zh-CN 真实值逐处修正并清零。另核出 160 处「默认值与 zh-CN 值不一致」，其中 100 处是语言包自身存英文值、60 处为中文措辞差异，均属历史遗留，本轮未改动，记入债务待 Batch 2 处置。
  - **未做**：不关闭总工单、不宣告封版、不改 DeepBase；`TestSyncthingManagement` 全量门禁仍留待 Batch 2。
- **M2 关闭时点**：最早在下一次获批的管理员离屏窗口结束、WP04 复审通过后。窗口内用同一批已记录哈希产物完成三项实测（WP02 180 秒 Air-Gap 抓包且含同窗真实文件同步双端哈希、WP03 主窗体打开历史显示测试记录 + 独立测试服务安装至卸载无残留），预留约 10 分钟；该窗口是实测窗口，不是封版倒计时。权限不足或证据不完整则 M2 继续未关闭。- **GA 封版时点**：最早在 M3 双包终验通过后。M2 通过后才启动 M3（WP05：中英文资源、发布打包、测试收尾），安装版与便携版经 WP06 干净环境验收双通过、最终哈希归档并获独立签核，方为封版点。M3 未启动，不承诺发布日期。
- 先定 M2 验收时段，不先定发布日期。当前非管理员会话不具备实测条件；未获管理员离屏时段与三项实测明确授权前，不操作桌面、不抓包、不变更服务。
