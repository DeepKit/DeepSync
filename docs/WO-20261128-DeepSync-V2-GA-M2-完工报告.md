# WO-20261128-DeepSync-V2-GA-M2 完工报告

| 字段 | 内容 |
|---|---|
| 工单 | `WO-20261128-DeepSync-V2-GA-MASTER` · Milestone 2 |
| 执行日期 | 2026-11-28 至 2026-11-30（Asia/Shanghai） |
| 状态 | 待主控审核（未 CLOSE；终态 GUI/Air-Gap 复跑按用户操作约束待批） |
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
- S3 在 Air-Gap 下仅接受私网 endpoint，禁用重定向，强制 path-style，并在最终请求 URL 上复核私网 host。
- Sentry 在 Air-Gap 下初始化与发送两端均禁用；授权不足时 Syncthing 启动/恢复路径 fail-closed。

### M2.2｜离线 `.lic` 与商业化收口

- 新增 RSA-SHA256 `.lic` 验签、字段校验、生产 SPKI 公钥内嵌、14 天离线试用与防回拨水位。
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

## 2. 门禁证据

| 门禁 | 原始证据 | 终态结果 |
|---|---|---|
| Release 构建 | `.tmp/wo-v2-ga/m2/build_final.log` | `BUILD ALL SUCCESSFUL`；GUI + Agent 均产出 |
| Fast 测试 | `.tmp/wo-v2-ga/m2/tests_final.log` | 382 found / 4 ignored / 378 passed / 0 failed / 0 errored |
| AgentIPC 测试 | `.tmp/wo-v2-ga/m2/tests_final.log` | 9 found / 9 passed / 0 failed / 0 errored |
| 静态红线 | `.tmp/wo-v2-ga/m2/static_gates.log` | Queue/ShowMessage/View SQL/硬编码颜色/Upgrade 中文字面量/私钥特征/HB 空壳均为 0；29 个代码文件 BOM 全合规 |
| 警告审计 | `.tmp/wo-v2-ga/m2/warning_delta.log` | 基线 4 条 W*，终态 4 条 W*，新增 0；W1057/W1058 为 0 |
| 产物哈希 | `.tmp/wo-v2-ga/m2/artifact_hashes.log` | 终态 GUI/Agent/sk4d/Syncthing SHA-256 已存档 |
| QR 独立解码 | `.tmp/wo-v2-ga/m2/qr_decode_verify.log` | 14/14 byte-exact，`OVERALL=PASS` |
| QR ISO 对照 | `.tmp/wo-v2-ga/m2/qr_iso_decode.log` | 8/8 mask，`grid_diff_vs_iso=0`，`OVERALL=PASS` |
| QR 格式/容量 | `.tmp/wo-v2-ga/m2/qr_iso_conformance.log` | `OVERALL=PASS` |
| Air-Gap 窗口监控 | `.tmp/wo-v2-ga/m2/airgap_verify.log` | 181 秒窗口、50 次采样、TCP 77/UDP 129 观察、外联 0；**早于最终 QR 默认色重构，不冒充终态证据** |
| 服务脚本 WhatIf | `.tmp/wo-v2-ga/m2/service_install_whatif.log`、`service_uninstall_whatif.log` | 安装/卸载 WhatIf 通过；未实际安装/卸载服务 |

终态二进制 SHA-256：

- `bin/DeepSync.exe`：`0a0323f08d4c8b2dc82d8a84e002bb25d260804ac691f51fa909cef9e6d4b898`
- `bin/DeepSync.Agent.exe`：`561ba899882554c4560e8457884be22af829a3302c1c21599870fb2d74338819`

## 3. 红线与隔离

- View 裸 SQL：0；历史数据统一经 Agent IPC。
- 配置导出明文密钥：0；仅 `UBP1|` 密文。
- 7 个 FMX HB 空壳：0 改动；`TCloudStorageType` 枚举未改。
- 生产/测试私钥：未入仓、未粘贴、未记录日志；报告只包含公钥指纹与测试载荷。
- 编码：29 个 M2 代码文件全部 UTF-8 BOM；未新增/修改 `.bat`。
- 无关工作区脏文件保持未暂存、未提交，包括 `bugfix.md`、`docs/CHANGELOG.md`、扫描 CLI/SPW 文件、历史 WO 文档、`.workbuddy*`、`config/scan-policy.yaml`、`scan/` 等。

## 4. 已知残余与审核关注

1. **Air-Gap 终态复跑未执行**：现有 181 秒零外联证据来自最终 QR 默认色重构之前。用户已明确要求鼠标键盘/界面测试须提前批准，故未擅自启动 GUI 或重跑进程监控；本报告不宣告该终态门禁 CLOSE。
2. **历史入口 UI smoke 未完成**：窗体与 IPC/CSV 单测通过，但主窗体历史入口的真实点击弹窗未取得可靠终态证据，保持“未实测/待批准”。
3. **冲突裁决落盘重放残余**：M2.5 已按工单完成 IPC 列表、UI 回传与 Agent 消费出队；当前 `conflicts.resolve` 只出队并记录 `conflict.resolved`，Keep Source / Keep Target / Keep Both 的文件落盘重放仍由同步引擎决策回路承担，不能宣称端到端文件裁决已完成。该口径已写入 `docs/debt.md`。
4. **设置保存顺序**：`SaveSettings` 先落配置再应用网络策略；若策略应用失败会返回错误，但配置已落盘。后续启动授权检查仍 fail-closed，审核时可关注是否需要在后续 WP 收敛为原子保存。
5. **服务脚本仅 WhatIf**：未实际安装/卸载 Windows 服务；真实系统级操作需单独批准后执行。

## 5. 审核与下一步

- 本报告状态为“待主控审核”，不是 CLOSE。
- M2 独立 Commit 仅包含本报告列出的 M2 文件；提交前核对 `git diff --cached --name-only`。
- 主控审核重点：Air-Gap 授权/传输边界、离线许可 fail-closed、QR 独立解码证据、配置导出零明文、冲突 IPC 出队语义与上述残余口径。
- M2 审核通过前不启动 M3。
