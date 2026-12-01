# WO-20261128-DeepSync-V2-GA-M2 完工报告

| 字段 | 内容 |
|---|---|
| 工单 | `WO-20261128-DeepSync-V2-GA-MASTER` · Milestone 2 |
| 执行日期 | 2026-11-28 至 2026-12-01（Asia/Shanghai） |
| 状态 | 待主控复审（未 CLOSE；首轮四项安全契约、第二轮四项阻断与第三轮三项阻断均已独立提交，终态 GUI/Air-Gap/服务生命周期复跑按用户操作约束待批） |
| 终态索引 | 见 §7（代码提交与文档 HEAD 分开列出；第五节哈希为第二轮历史快照） |
| 证据目录 | `.tmp/wo-v2-ga/m2/` |

## 0. Gate 0 三行准入（新建文件）

### `docs/WO-20261128-DeepSync-V2-GA-M2-完工报告.md`

1. 复用检查：现有最近邻是 `docs/WO-20261128-DeepSync-V2-GA-M1-完工报告.md`。
2. 不复用理由：M1 报告是 M1 提交的唯一证据索引，不能承载 M2 的独立提交、证据与审核边界。
3. 落位：新路径是本文件 Layout 清单中的 `docs` 顶层白名单条目。

### `docs/Intranet-Relay-Deployment.md`

1. 复用检查：现有最近邻是 `docs/Security.md` 与大工单 `docs/WO-20261128-DeepSync-V2-GA-MASTER.md` 的内网章节。
2. 不复用理由：安全文档说明能力边界，大工单说明验收口径，都不是可执行的私网 discovery/relay 部署手册。
3. 落位：新路径是本文件 Layout 清单中的 `docs` 顶层白名单条目。

### `docs/Offline-License-Signing.md`

1. 复用检查：现有最近邻是 `docs/Security.md` 与 `docs/WO-20261128-DeepSync-V2-GA-M2-完工报告.md` 的 M2.2 门禁说明。
2. 不复用理由：安全文档定义通用安全边界，完工报告只索引本轮证据；离线 `.lic` 的九字段规范化载荷、SPKI 指纹与签发/验签命令需要独立、可执行且不暴露私钥的操作文档。
3. 落位：新路径是本文件 Layout 清单中的 `docs` 顶层白名单条目。

### `scripts/install-agent-service.ps1`

1. 复用检查：现有最近邻是 `scripts/create_release.ps1` 与 `scripts/package.ps1`。
2. 不复用理由：两者处理打包/发布，不具备 Windows 服务创建、权限校验、幂等启动的职责；放进去会污染发布脚本边界。
3. 落位：新路径是本文件 Layout 清单中的 `scripts` 顶层白名单条目。

### `scripts/uninstall-agent-service.ps1`

1. 复用检查：现有最近邻是 `scripts/install-agent-service.ps1`（本次新建）与 `scripts/create_release.ps1`。
2. 不复用理由：安装脚本负责创建/启动，删除服务需要独立的显式确认、状态检查与回滚边界，不能复用安装语义。
3. 落位：新路径是本文件 Layout 清单中的 `scripts` 顶层白名单条目。

本轮不新建 `.pas`/`.dpr`：QR、许可、Air-Gap、冲突 IPC 全部修改既有单元，测试追加到既有测试单元。

## 1. 改动范围

### M2.1｜Air-Gapped 零外联

- `Network.AirGappedMode` / `Network.DiscoveryServer` / `Network.RelayServer` 纳入 `TAppConfig` 与 DB1 配置读写。
- Syncthing 启动前、运行中、启动后强制落盘 Air-Gap 策略：关闭公网公告、公共中继、NAT、遥测、自动升级；仅接受显式私网 discovery/relay 字面量。
- 私网 host 先经 `InetPtonW` 解析，再按 RFC1918、链路本地、ULA 与 IPv4-mapped 数值范围判定；回环仅放行 `127.0.0.1`/`::1`，只接受精确 `localhost`，括号形式只允许 IPv6。
- Discovery endpoint 仅允许 `http`/`https`、私网 host 与端口、空路径或 `/`；拒绝 userinfo、query、fragment、FQDN、公网 IP、畸形 IP 与 zone ID。
- Syncthing 配置写入复用 `TAtomicWrite.WriteAllText`；临时写或替换失败时保留旧配置并返回失败。
- S3 在 Air-Gap 下仅接受私网 endpoint，禁用重定向，强制 path-style，并在最终请求 URL 上复核私网 host。
- Sentry 在 Air-Gap 下初始化与发送两端均禁用；授权不足时 Syncthing 启动/恢复路径 fail-closed。

### M2.2｜离线 `.lic` 与商业化收口

- 新增 RSA-SHA256 `.lic` 验签、字段校验、生产 SPKI 公钥内嵌、14 天离线试用与防普通系统时钟回拨水位。
- `machine_fingerprint` 必填且必须匹配 `TMachineIdentityProvider.Fingerprint`；`site_id` 仅作签名元数据，site-only 许可证 fail-closed。
- 生产验签入口始终使用真实机器指纹；测试公钥或 DEBUG 测试指纹均不能注入生产期望身份。
- `uDeepSyncUnlock` 权限矩阵对齐 Free / Pro / Enterprise；S3 新建与测试连接在 IPC/UI 边界校验授权。
- `uUpgradeForm` 增加离线 `.lic` 导入、14 天离线试用入口，补齐购买下单与支付轮询；硬编码中文字符串字面量为 0。
- 测试公钥与生产公钥隔离；私钥未入仓、未写日志、未进入报告。

### M2.3｜ISO/IEC 18004 QR Code

- 重写 `uQRCode`：UTF-8 Byte 模式、Version 1–40、GF(256) Reed–Solomon、分块交织、保留区、8 种 mask、四类 penalty、BCH format/version information。
- 新增 QR 编码/容量/格式/位图/惩罚回归；最终源码生成 PNG 经 OpenCV 14/14 字节精确解码，独立 ISO 读取器 8/8 mask 矩阵差为 0。

### M2.4｜内网运维四件套

- 新增 Windows 服务安装/卸载 PowerShell 脚本，支持幂等修正、`-WhatIf`、状态与路径校验；仅执行 WhatIf，未实际改动系统服务。
- 配置迁移复用 `TBasicProtection` 的 `UBP1|` 信封；导出零明文密钥，错口令/篡改/非法批次 fail-closed。
- 激活同步历史窗体与 CSV 审计导出：UTF-8 BOM、RFC4180 转义、公式注入中和；UI 只经 Agent IPC 读历史，不直查 `SyncLocal.db`。
- 设置页新增私网 discovery/relay 配置；新增一页部署指引与离线许可签发说明。

### M2.5｜冲突 IPC 与 UI 裁决

- 新增 `agent.history.list`、`agent.conflicts.list`、`agent.conflicts.resolve`、`agent.network.apply` 及 Supervisor 代理。
- 主窗体轮询待决冲突、去重后调起 `uConflictResolveForm`，按稳定 `ConflictID` 回传裁决并消费出队。
- 待决队列保持 1000 条上限；错误 ID/重复裁决 fail-closed；AgentIPC 与真实 TaskManager 用例通过。
- 当前闭环为“冲突裁决决策通道已接线”；`conflicts.resolve` 只出队并记录事件，文件落盘重放仍由同步引擎决策回路承担。

## 2. 门禁证据

| 门禁 | 原始证据 | 终态结果 |
|---|---|---|
| 网络/原子写红测 | `.tmp/wo-v2-ga/m2/rework_network_red_tests.log` | 干净重跑 389 found / 383 passed / 2 failed，退出码 1，未进入 AgentIPC；失败项覆盖 `*.localhost` 与非 IPv6 括号 |
| Discovery userinfo 红测 | `.tmp/wo-v2-ga/m2/rework_userinfo_red_tests.log` | 389 found / 384 passed / 1 failed，退出码 1；失败项为空 userinfo 未被拒绝 |
| 许可红测 | `.tmp/wo-v2-ga/m2/rework_license_red_tests.log` | 382 passed / 1 failed；失败项为 site-only 许可证未按机器绑定拒绝 |
| Release 构建 | `.tmp/wo-v2-ga/m2/rework_build_final3.log` | `BUILD ALL SUCCESSFUL`；GUI + Agent 均产出；DeepBase 契约检查 21/21 |
| Fast 测试 | `.tmp/wo-v2-ga/m2/rework_tests_final4.log` | 389 found / 4 ignored / 385 passed / 0 failed / 0 errored |
| AgentIPC 测试 | `.tmp/wo-v2-ga/m2/rework_tests_final4.log` | 9 found / 9 passed / 0 failed / 0 errored |
| 静态红线 | `.tmp/wo-v2-ga/m2/rework_static_gates.log` | Queue/ShowMessage/View SQL/硬编码颜色/Upgrade 中文字面量/私钥特征/HB 空壳均为 0；29 个代码文件 BOM 全合规 |
| 警告审计 | `.tmp/wo-v2-ga/m2/rework_warning_delta.log` | build 4→4、test 2→2，新增 0；W1057/W1058 为 0 |
| 产物哈希 | `.tmp/wo-v2-ga/m2/rework_artifact_hashes.log` | 终态 GUI/Agent/sk4d/Syncthing SHA-256 已存档 |
| QR 独立解码 | `.tmp/wo-v2-ga/m2/qr_decode_verify.log` | 14/14 byte-exact，`OVERALL=PASS` |
| QR ISO 对照 | `.tmp/wo-v2-ga/m2/qr_iso_decode.log` | 8/8 mask，`grid_diff_vs_iso=0`，`OVERALL=PASS` |
| QR 格式/容量 | `.tmp/wo-v2-ga/m2/qr_iso_conformance.log` | `OVERALL=PASS` |
| Air-Gap 窗口监控 | `.tmp/wo-v2-ga/m2/airgap_verify.log` | 181 秒窗口、50 次采样、TCP 77/UDP 129 观察、外联 0；**早于最终 QR 默认色重构与本次安全返工，不冒充终态证据** |
| 服务脚本 WhatIf | `.tmp/wo-v2-ga/m2/service_install_whatif.log`、`service_uninstall_whatif.log` | 安装/卸载 WhatIf 通过；未实际安装/卸载服务 |

终态二进制 SHA-256：

- `bin/DeepSync.exe`：`3bb94c33e5e5bdc41badec4df94040222582da8db3d077bd88665cbcab860ffe`
- `bin/DeepSync.Agent.exe`：`34279f8935eff251a649d243c3eca59ea5456774be65f4d29ffb5a60231168ec`

## 3. 红线与隔离

- View 裸 SQL：0；历史数据统一经 Agent IPC。
- 配置导出明文密钥：0；仅 `UBP1|` 密文。
- 7 个 FMX HB 空壳：0 改动；`TCloudStorageType` 枚举未改。
- 生产/测试私钥：未入仓、未粘贴、未记录日志；报告只包含公钥指纹与测试载荷。
- 编码：29 个 M2 代码文件全部 UTF-8 BOM；未新增 `.bat`，`run_tests.bat` 仅更新契约检查注释，门禁逻辑未改。
- 无关工作区脏文件保持未暂存、未提交，包括 `bugfix.md`、`docs/CHANGELOG.md`、扫描 CLI/SPW 文件、历史 WO 文档、`.workbuddy*`、`config/scan-policy.yaml`、`scan/` 等。

## 4. 已知残余与审核关注

1. **Air-Gap 终态复跑未执行**：现有 181 秒零外联证据来自最终 QR 默认色重构与本次安全返工之前。用户已明确要求鼠标键盘/界面测试须提前批准，故未擅自启动 GUI 或重跑进程监控；本报告不宣告该终态门禁 CLOSE。
2. **历史入口 UI smoke 未完成**：窗体与 IPC/CSV 单测通过，但主窗体历史入口的真实点击弹窗未取得可靠终态证据，保持“未实测/待批准”。
3. **冲突裁决落盘重放残余**：M2.5 已接通 IPC 列表、UI 回传与 Agent 消费出队；当前 `conflicts.resolve` 只出队并记录 `conflict.resolved`，Keep Source / Keep Target / Keep Both 的文件落盘重放仍由同步引擎决策回路承担，不能宣称端到端文件裁决已完成。该口径已写入 `docs/debt.md`。
4. **设置保存顺序另立 WP**：`SaveSettings` 先落配置再应用网络策略；若策略应用失败会返回错误，但配置已落盘。后续启动授权检查仍 fail-closed；该问题不混入本次四项安全契约返工。
5. **离线许可导入回滚（已闭环）**：`8295be8` 已使导入失败保留导入前旧证书与授权状态；该项不再作为残余，`docs/debt.md` 对应对账已更新。
6. **试用防回拨边界**：当前水位仅防普通系统时钟回拨，不宣称强防本地篡改。
7. **服务生命周期未实测**：`DeepSync.Agent.exe` 已是受支持的 SCM 宿主（`src/core/uWindowsServiceHost.pas`），安装脚本注释已同步；但真实安装/启动/停止/卸载仍需单独批准后执行，本轮无系统服务改动。

## 5. 复审阻断项返工（第二轮）

四项主控阻断各自独立提交，均未 amend `4812ad3`，`837358e` 保持不变：

| 阻断项 | 提交 | 处置要点 |
|---|---|---|
| 私网发现不可用：`globalAnnounceEnabled=false` 无条件写死 | `a3a1977` | 默认关闭公网公告；仅在显式配置且通过地址契约校验的私网 discovery 服务时启用，无公共 fallback；补双客户端实证 |
| Air-Gap 未清洗已有设备地址 | `7af0aa1` | 应用 Air-Gap 时清除设备显式地址中的公网与设备级 relay 锚点，仅保留动态发现与私网字面量，全被清除时回填 `dynamic`；补冷启动与既有配置切入两类回归；新增 `scripts/airgap-egress-monitor.ps1` 供获批窗口执行 180 秒事件级 TCP/UDP 目的地址审计 |
| 服务脚本把控制台 Agent 直接注册给 SCM | `e65cdc9` | 新增 `src/core/uWindowsServiceHost.pas`（dispatcher、状态上报、停止/关机控制）；服务与控制台共用同一初始化/运行/收尾工作体；停止等待 SCM 停止事件而非 IPC `sys.stop`；父进程 `services.exe` 判定替代本机不可用的 1063 错误码 |
| 许可导入失败覆盖旧证书 | `8295be8` | 导入失败保留导入前旧证书与授权状态，运行期与重启后权限不再被降级 |

门禁（逐项原始日志）：

| 阻断项 | 门禁证据 |
|---|---|
| 私网发现 | 红测 1 failed（关闭态拒绝启用）`.tmp/wo-v2-ga/m2/private_discovery_red_tests3.log`；双客户端 1 passed `private_discovery_runtime_tests.log`；Fast 387/0/0 + AgentIPC 9/0/0 `private_discovery_full_tests.log`；Release 构建通过 `private_discovery_release_build.log` |
| Air-Gap 设备地址 | 定向 12/12 `airgap_device_addresses_tests.log`；Fast 389/0/0 + AgentIPC 9/0/0 `airgap_device_addresses_full_tests.log`；Release 构建通过 `airgap_device_addresses_release_build.log` |
| 许可导入回滚 | 红测失败（旧证书被覆盖）`license_rollback_red_tests.log`；Fast 386/0/0 + AgentIPC 9/0/0 `license_rollback_tests_final.log`；Release 构建通过 `license_rollback_build.log` |
| 服务宿主 | 定向 `TestWindowsServiceHost` 2/2；Fast 391/0/0 + AgentIPC 9/0/0 `gate-blocker3.log`；Release 构建通过 `build-release-blocker3.log` |

第二轮收尾时 `HEAD` = `e65cdc9`（历史快照，非当前终态；当前终态见 §7），二进制 SHA-256：

- `bin/DeepSync.exe`：`f4af1a9c607cdabdf940936cc45e7bb3287d2f0a0ed6f1e92e62927db42f46ad`
- `bin/DeepSync.Agent.exe`：`94169c716b4f12d2798a90c86e43158828bfa8cdf2586c57671b30ca0b645017`

## 6. 审核与下一步

- 本报告状态为“待主控复审”，不是 CLOSE；M2 审核通过前不启动 M3。
- 首轮返工覆盖主控指定的四项安全契约：地址解析、endpoint 规范、原子配置写入、许可绑定；设置保存顺序与冲突文件重放另立 WP。
- 第二轮覆盖复审四项阻断：私网发现启用契约、Air-Gap 设备地址清洗与审计脚本、Windows 服务宿主、许可导入回滚。
- 第三轮覆盖复审三项阻断：SCM 分发表空服务名、运行期 `AddDevice` 地址策略统一、抓包脚本证据充分性与出向口径；部署手册已与交付行为对齐。
- 第四轮只返工抓包脚本三项残项：真实 `pktmon` 输出的方向/目的解析自证、端口复用下的归属消歧、窗口内两端哈希一致的文件同步正证据；产品代码与 Release 产物未变。
- 仍未完成的终态门禁只有三项，均需用户批准后实测：最终二进制 180 秒 Air-Gap 事件级抓包、历史入口 UI smoke、服务安装/启动/停止/卸载。
- 主控复审重点：私网发现启用与关闭两侧契约、Air-Gap 设备地址清洗后的配置合法性、服务宿主状态机与停止事件语义、许可导入失败路径的证书与权限保持。

## 7. 复审阻断项返工（第三轮）

三项复审阻断各自独立提交，均未 amend 既有提交：

| 阻断项 | 提交 | 处置要点 |
|---|---|---|
| SCM 分发表 `lpServiceName` 为 NULL | `d42deed` | 自进程服务改用非 NULL 空串表项（注册名仍经 argv[0] 传入）；分发表构造提为 `BuildServiceDispatchTable` 并补空串/终止项回归 |
| 运行期 `AddDevice` 绕过 Air-Gap 地址策略 | `57fe1eb` | 抽出 `IsAllowedDeviceAddress` / `SanitizeDeviceAddressList` 作为唯一策略，配置清洗与运行期写入共用；Air-Gap 开启时 `AddDevice` 过滤后写入且不改调用方入参 |
| 抓包脚本空抓包/解析失败也判零外联 | `c0156e8` | 按 Tx/Rx 分开统计；空抓包、解析失败、无法归属的出向流量、无可识别内网同步流量均判 `INSUFFICIENT_EVIDENCE`（退出码 3），仅充分证据且零公网出向才 `NO_PUBLIC_EGRESS` |

门禁（逐项原始日志，证据目录 `.tmp/wo-v2-ga/m2/`）：

| 阻断项 | 门禁证据 |
|---|---|
| SCM 分发表 | 定向 `TestWindowsServiceHost.DispatchTable_UsesEmptyNonNullServiceName` 1/1 `round3-targeted-scm.log`；全量门禁 Fast 398 found / 394 passed / 4 ignored / 0 failed、AgentIPC 9/9 `gate-fast-run-2026-12-01.log` |
| 运行期地址策略 | 定向 `Test_AllowedDeviceAddressPolicy_KeepsDynamicAndPrivateOnly` 1/1 `round3-targeted-airgap-policy.log`；定向 `Test_AddDevice_RuntimeAddresses_FollowAirGapAddressPolicy` 1/1 `round3-targeted-adddevice.log`；双客户端私网发现实证 1/1 `round3-targeted-private-discovery.log` |
| 抓包脚本 | 五类夹具判定路径 A `PUBLIC_EGRESS_FOUND` / B `NO_PUBLIC_EGRESS` / C `INSUFFICIENT_EVIDENCE` / D `INSUFFICIENT_EVIDENCE` / E `INSUFFICIENT_EVIDENCE`，verdict 原文见 `egress-selftest/*/egress-verdict.txt`；脚本语法检查 `PARSE_OK` |
| Release 构建 | `BUILD ALL SUCCESSFUL`（GUI + Agent）`build-release-round3.log`；产物哈希 `round3_artifact_hashes.log` |

第三轮终态索引（历史，当前终态见 §9）：

| 项 | 值 |
|---|---|
| 代码提交（按序） | `d42deed`、`57fe1eb`、`c0156e8`（终态代码提交 = `c0156e8`） |
| 文档 `HEAD` | 本报告与部署手册所在提交（`git log -1 --format=%H -- docs/`） |
| `bin/DeepSync.exe` | `2a57f1a0be43f1fc60cf4e011a9795e7f3bc7d195d7c1bd727ecd2cdc4113cb8` |
| `bin/DeepSync.Agent.exe` | `ff772bf41204cfc1b6adc60a9fe0c10bf70291f118ebc23c4a9f86737dc0cf5c` |
| 产物构建时间 | 2026-12-01 10:28–10:29（Asia/Shanghai） |

## 8. 部署手册对齐（第三轮）

`docs/Intranet-Relay-Deployment.md` 按交付行为更新：`globalAnnounceEnabled` 改为按私有发现是否合法配置的条件值，`localAnnounceEnabled` 明确始终 `false`；新增 §1.1 说明关闭局域网广播后的两条连接路径（私网发现服务器 / 显式私网设备地址）与运行期写入和配置清洗共用同一地址策略；§5 第 4/5 项改为出向口径与 `NO_PUBLIC_EGRESS` 判定要求。

## 9. 复审阻断项返工（第四轮 · Air-Gap 抓包证据口径）

第三轮复审判定 SCM 分发表与运行期 `AddDevice` 两项已通过，仅抓包脚本三项不放行。本轮只改抓包脚本与其同步证明来源，独立提交，未 amend 既有提交。

| 阻断项 | 提交 | 处置要点 |
|---|---|---|
| 未证明能解析目标 Windows 上 `pktmon etl2txt` 的真实输出 | `f1a2dc2` | 解析器按真实结构改写：`Tx/Rx` 只出现在每条采样的头部行，包行（`src.port > dst.port`、`UDP, length N`、`IP6`）按快照序号与头部行关联并去重；新增 `-FormatProbe`，在抓包窗口内自建 127.0.0.1 TCP 连接，事后要求证据中出现指向该端口的 `Tx` 事件，用真实抓包反向校验方向与目的地址解析 |
| 端口复用时按首次采样认错进程 | `f1a2dc2` | 采样改为 `PROTO:LocalPort -> 进程名 -> 远端地址集合`；多进程同名或端口复用时按远端地址唯一匹配消歧，仍无法唯一确定记 `(ambiguous)` 并计入不可归属，不再用「先到者」冒充归属 |
| 单次私网发包不能证明发生文件同步 | `f1a2dc2` + `b737d0b` | 脚本强制 `-SyncEvidence`：两端 SHA-256 一致、非空、传输起止时间落在窗口内，缺证明/哈希不一致/窗口外均判 `INSUFFICIENT_EVIDENCE`；双客户端私网发现测试同步成功后用 `TFileHasher.ComputeSHA256` 计算两端哈希、断言一致，并按 `DEEPSYNC_SYNC_PROOF_OUT` 落证明 JSON |

门禁与证据（原始日志，目录 `.tmp/wo-v2-ga/m2/`）：

| 项 | 结果 | 证据 |
|---|---|---|
| 全量门禁（测试单元变更后复跑） | Fast 398 found / 394 passed / 4 ignored / 0 failed / 0 errored；AgentIPC 9/9；两阶段通过 | `capture-rework/gate-r4.log` |
| 同步正证据生成 | 双客户端真实同步 1/1 passed；proof 两端哈希 `3ab26f67…` 一致、41 字节、`03:16:54.641Z → 03:16:55.703Z` | `capture-rework/round4-targeted-sync-proof.log`、`capture-rework/sync-proof.json` |
| 真实 proof 回灌判定 | `sync_transfer_verified=1`，verdict `NO_PUBLIC_EGRESS` | `capture-rework/proof-check/egress-verdict.txt` |
| 离线判定矩阵（11 例） | 干净 0 / 公网 2 / 归属歧义 3（`ambiguous_outbound=1`）/ 远端消歧 0 / 空抓包 3 / 畸形行 3 / 无证明 3 / 哈希不一致 3 / 窗口外 3 / 探针命中 3（`format_probe_hit=True`，该夹具无同步流量）/ 探针未命中 3 | `capture-rework/matrix-r4.log`、`egress-selftest/real/out/*/egress-verdict.txt` |

离线矩阵只是夹具自测；真实 Windows 上的解析正确性由 `-FormatProbe` 在正式抓包窗口内自证。`AnalyzeOnly` 仅用于离线夹具复算，正式验收必须使用 capture 模式的实测窗口时间。

第四轮终态索引（唯一）：

| 项 | 值 |
|---|---|
| 代码提交（按序） | `f1a2dc2`（抓包脚本）、`b737d0b`（测试同步证明） |
| 文档 `HEAD` | 本报告与部署手册所在提交（`git log -1 --format=%H -- docs/`） |
| `bin/DeepSync.exe` | `2a57f1a0be43f1fc60cf4e011a9795e7f3bc7d195d7c1bd727ecd2cdc4113cb8`（本轮未改动产品代码，沿用 `c0156e8` 构建） |
| `bin/DeepSync.Agent.exe` | `ff772bf41204cfc1b6adc60a9fe0c10bf70291f118ebc23c4a9f86737dc0cf5c`（同上） |

部署手册 §5 同步改为：第 4 项解析格式预检（`-FormatProbe` 必须命中）、第 5 项 180 秒零外联并附窗口内 `-SyncEvidence`、第 6 项证据充分性含 `(ambiguous)` 归属口径、第 7 项卸载干净。
