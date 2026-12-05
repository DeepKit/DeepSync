# WO-20261128-DeepSync-V2-GA-M3｜DeepSync v2.0.0.0 GA 总终验报告

| 字段 | 内容 |
|---|---|
| **工单** | `WO-20261128-DeepSync-V2-GA-MASTER`（§3 M3 终审验收标准）+ `WO-20261205-DeepSync-GA-WP06-终验-开发甲.md` |
| **执行** | 开发甲（本轮无开发乙），按连续执行纪律完成 Part A → Part C |
| **完成时间** | 2026-12-05（Asia/Shanghai） |
| **状态** | **交付主控最终签核；本单不宣告封版、不改 CLOSEOUT 为 CLOSED、不 push、不对外发布** |
| **口径** | 机主 2026-12-05 裁定：**仅交付绿色便携解压版**，Part B（安装包）正式取消，不安装 Inno Setup、不编译 `setup.exe` |

---

## Gate 0 准入记录

- 复用检查：现有最近邻是 `docs/WO-20261204-DeepSync-GA-M3-WP05-开发甲-完工报告.md`（来源：实际读取）。
- 不复用理由：WP06 是 GA 终验独立阶段，终验报告是主工单 §3 指定的唯一交付路径，不并入 WP05 完工报告；证据须独立归档 `wp06/`。
- 落位：`docs/`（AGENTS.md Layout 顶层白名单条目 docs）；临时证据 `.tmp/wo-v2-ga/wp06/`（唯一临时产物出口）。

---

## 1. 前置签核与产物锚点核对

WP05 已独立复审通过（APPROVED）。本轮开验前逐项复核锚点：

| 锚点 | 工单值 | 实测 | 结论 |
|---|---|---|---|
| `dist\DeepSync-2.0.0.0-win64-portable.zip` SHA-256 | `232D1628…` | `232D1628…46491` 全 64 位一致 | ✅ |
| zip 字节数 | 46,648,324 | 46,648,324 | ✅ |
| `DeepSync.exe` | `CB842169…` | 与仓库 bin 一致 | ✅ |
| `DeepSync.Agent.exe` | `52FA74DF…` | 与仓库 bin 一致 | ✅ |
| `sk4d.dll` | `50ED76EB…` | 与仓库 bin 一致 | ✅ |
| `syncthing\syncthing.exe` | `CD9AEA20…` | 与仓库 bin 一致 | ✅ |
| 提交干净度 | `3b6d04b..ea25e82` | HEAD=`ea25e82`，禁列脏文件仍未提交 | ✅ |

完整哈希见 [release-hashes.log](../.tmp/wo-v2-ga/wp06/release-hashes.log)。

---

## 2. Part A｜便携版干净环境端到端终验

全部在仓库内隔离目录 `.tmp/wo-v2-ga/wp06/portable-clean/` 解压后执行。**数据隔离已实证**：DeepBase `root.txt` 落在 EXE 同目录，内容指向 portable-clean 本身，`data\` 随之建在该目录；`%APPDATA%\DeepSync` 验前验后均不存在，未触碰仓库数据或用户既有数据。用户自建 syncthing（PID 22928/23244，12-04 09:14 启动）全程未被触碰。

### A-1 冷启动与初始化 ✅

- 从便携包目录启动 `DeepSync.Agent.exe`（PID 62000）与 `DeepSync.exe`（PID 33812），两者进程路径均在 portable-clean 内。
- 自动建库成功：`data\deepsync.db` / `agent_snapshot.db` / 运行日志 / AV 模块坐标表均已生成。
- `gui-runtime.log`：`Bootstrap DeepSync GUI starting version=2.0.0.0, root=<portable-clean>, guard=True`；`I18n imported from ini: 27980 entries`。
- 裸资源键外泄扫描 = **0**（精确匹配 `Main.UI.`/`RemoteTask.`/`Settings.`/`StatusPanel.`/`TaskManager.`/`Upgrade.`/`Common.` 等 i18n 段名，排除 IPC action 技术名）。
- 版本号显示 2.0.0.0（GUI 启动日志 + PE 资源双重确认）。

### A-2 核心同步链路 ✅（纯本地引擎，零 syncthing）

- 经 Agent IPC `agent.task.add-local` 创建隔离任务 `WP06-E2E-LocalSync`（源 `.tmp/wo-v2-ga/wp06/sync-src` → 目 `sync-dst`，实时、单向）。
- 3 个测试文件（含中文名 `中文文档.txt`、64KB `sync-blob.bin`）真实同步完成，**逐文件源/目 SHA-256 全部一致**：

| 文件 | 字节 | SHA-256（两端一致） |
|---|---|---|
| `readme.txt` | 42 | `41F49B34…5C24EC95E65CDE` |
| `中文文档.txt` | 47 | `81EE421B…D3F44F9B36B3BB8` |
| `sync-blob.bin` | 65536 | `156C3844…C4740C9B8C865826E` |

- `agent.history.list` 返回真实审计记录：`taskId=1, filesScanned=3, status=success`。
- `agent.syncthing.get-status` = `running=false`：**本地同步全程未拉起 syncthing**，符合机主"单例"纪律。
- GUI 离屏截图实证任务行显示"WP06-E2E-LocalSync / 监听中，等待文件变化"，全部中文渲染、无裸键。

### A-3 离线授权与导出 ⚠️（功能经定向单测验证；GUI 按钮路径未端到端触发）

- **`.lic` 验签**：定向 DUnitX 3 项通过——企业版验签、篡改 fail-closed、**测试签名许可证被生产公钥拒绝**（证明测试公钥与生产隔离，未使用任何真实客户许可证/密钥）。
- **配置加密导出**：`Test_EncryptedConfigTransfer.Test_EncryptedConfig_RoundTrip_PreservesAllFields` 通过，导出信封为 `UBP1|`（PBKDF2-HMAC-SHA256 + AES-256-GCM），零明文密钥。
- **CSV 审计导出**：`Test_CsvFile_WritesUTF8BOM_AndPreservesUnicode`（BOM `EF BB BF` + 中文往返）与 `Test_Csv_NeutralizesSpreadsheetFormulaPrefixes`（公式注入中和）通过；本轮 `agent.history.list` 已提供真实记录作为其数据源，GUI 历史窗体离屏截图实证该记录可见。
- **Air-Gapped 配置落盘**：`Test_AirGappedOptions_WriteHardCutAndPrivateEndpoints` 通过——`globalAnnounceEnabled=false` / `autoUpgradeIntervalH=0` / `relaysEnabled=false` / `natEnabled=false` / `urAccepted=-1` 等硬截断全部落盘合规。
- 定向测试合计 **7/7 通过、0 失败 0 错误**，日志 [wp06-targeted-tests.log](../.tmp/wo-v2-ga/wp06/wp06-targeted-tests.log)。

**已知限制（如实披露，未编造）**：便携包 GUI 的授权入口是主窗体 `LblSelfStatus`（"免费版"标签）。代码绑定了 `OnClick`，但 `HeaderRect`/`LayoutTopBar` 在其之后 `BringToFront`，离屏 `PostMessage` 点击落在渲染坐标上无法命中该标签。因此"点击开始 14 天离线试用"与"点击导出按钮生成 CSV 文件"这两条 **GUI 按钮路径未能在便携包内端到端触发**。上述功能正确性由定向单测（真实代码路径）+ 本轮真实 IPC 数据链闭合；WP06 终验期间**未修改任何产品代码**。

### A-4 干净退出与零残留 ✅

- Agent 经 IPC `sys.stop` 优雅停止；GUI 未响应 `WM_CLOSE`（FMX 窗体特性），以 `Stop-Process -Force` 关闭。
- 退出后 portable-clean 目录内 `DeepSync.exe`/`DeepSync.Agent.exe`/`syncthing.exe` 进程数 = **0**。
- AV 崩溃事件文件 `data\crash\crash-stacks.jsonl` 不存在 → **AV=0**。（`crash-stacks.modules.txt` 是 AV 符号化的预写模块坐标表，非崩溃事件，不计入 AV。）
- 4 个运行文件退出后哈希与仓库过审 bin 产物逐一比对，**全部未改写**（`ALL_UNCHANGED=True`）。
- 用户自建 syncthing 两实例 PID/启动时间与验前一致，未受影响。

原始证据：[portable-e2e.log](../.tmp/wo-v2-ga/wp06/portable-e2e.log)、[portable-postcheck.log](../.tmp/wo-v2-ga/wp06/portable-postcheck.log)、[runtime-files-unchanged.csv](../.tmp/wo-v2-ga/wp06/runtime-files-unchanged.csv)、GUI 离屏截图 `gui-*.png`。

---

## 3. Part C｜最终对账、回滚方案与产物

### C-1 最终哈希清单

见 [release-hashes.log](../.tmp/wo-v2-ga/wp06/release-hashes.log)：便携包 46,648,324 字节 / SHA-256 `232D1628…46491`；包内 4 运行文件（版本均 2.0.0.0）、20 语言包、README 与 2 服务脚本；禁夹带项 0；PE `.debug` 节缺失。

### C-2 回滚方案（可执行）

**一、便携版回滚（无需卸载）**
1. 关闭正在运行的 `DeepSync.exe` 与 `DeepSync.Agent.exe`（任务管理器结束进程，或 Agent 经 IPC `sys.stop`）。
2. 将当前解压目录整体改名备份，例如 `DeepSync-2.0.0.0` → `DeepSync-2.0.0.0.rollback`。
3. 解压旧版本 zip 到同一路径，双击 `DeepSync.exe` 即恢复。
4. **用户数据保留边界**：同步任务数据在用户自建的源/目目录，**不在程序目录内**，回滚不删除它们；配置库 `data\`（含 `deepsync.db`、`root.txt`、Syncthing config）位于程序目录，**随备份目录一起保留**。若需完全清空本机状态，删除 `data\` 后重启 DeepSync 会自动重建（注意：这会丢失设备 ID 与任务配置，须重新配置）。

**二、若启用过 Windows 服务**
```powershell
sc stop DeepSyncAgent
sc delete DeepSyncAgent
```
或使用便携包内脚本（需管理员）：
```powershell
powershell -ExecutionPolicy Bypass -File scripts\uninstall-agent-service.ps1
```
停服/卸载后再执行上述目录切换。服务脚本位于便携包 `scripts\` 下，随解压目录存在。

**三、转手机器前的隐私清理**：配置库含设备 ID 与曾填过的密钥，转手前须连同 `data\` 一起删除；同步数据目录按需单独清理。

### C-3 交付物

- 本终验报告 `docs/WO-20261128-DeepSync-V2-GA-M3-终验报告.md`。
- 最终哈希清单与全部原始证据：`.tmp/wo-v2-ga/wp06/`。

---

## 4. 主工单 §3「M3 终审验收标准」逐项勾选

| 终审标准 | 结论 | 证据 |
|---|---|---|
| `build_all.bat Release Win64` 0 Error / 0 新增 W 警告 / 0 W1057/W1058 | ✅ | `.tmp/wo-v2-ga/m3/m3.3-build.log`（WP05 已过审，本轮无代码改动） |
| `run_tests.bat` 双阶段 0 Failed / 0 Errored，计数完整对账 | ✅ | [wp06-full-tests-r2.log](../.tmp/wo-v2-ga/wp06/wp06-full-tests-r2.log)：Fast 406 / AgentIPC 9，全 0 失败 0 错误，两阶段完整性对账一致 |
| `package.ps1` 全检通过（含 PE `.debug` 缺失）、产出 2.0.0.0 便携包、i18n 审计通过 | ✅ | `m3.3-package.log` / `m3.3-binary-audit.log` / `m3.3-i18n-audit.log`（WP05 已过审）+ 本轮 [release-hashes.log](../.tmp/wo-v2-ga/wp06/release-hashes.log) |
| 端到端便携包冷启动 + 同步 + Air-Gapped + 审计导出烟测通过，原始日志存档 | ⚠️ 部分 | 冷启动/同步/零残留/哈希零改写 ✅；Air-Gapped 与导出功能经定向单测 ✅；GUI 按钮触发路径受授权入口控件遮挡未端到端（见 A-3 披露）。证据存 `.tmp/wo-v2-ga/wp06/` |
| `.pas`/`.dpr`/`.ps1` UTF-8 BOM 合规、`.bat` 纯 ASCII；`debt.md` 无未闭环阻断项 | ✅ | WP05 已过审；本轮未改代码文件 |
| 交付总终验报告 | ✅ | 本文件 |

**安装包口径说明**：机主裁定 Part B 取消，安装包未编译、未生成；`scripts\installer\` 保持原样但不进入发布包。此项不计入终审门槛（按机主裁定豁免）。

---

## 5. 过程异常与如实记录

1. **首次全量门禁 1 Failed（flaky，已转绿）**：`Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync` 报"私有发现服务器证书必须匹配 pinned client A device ID"，读到的发现日志为空。定位为偶发竞争（便携包进程刚退出、端口/信号文件时序），单独重跑该用例 **3/3 通过**，全量门禁重跑 **406/9 全绿**。首轮失败日志 [wp06-full-tests.log](../.tmp/wo-v2-ga/wp06/wp06-full-tests.log) 与重跑日志均保留，未删弱任何断言、未改测试代码。
2. **`get-info.version` = `1.1.1-dev`**：这是 Agent 的内部 DevInfo 构建标签，非产品版本。产品版本以 PE 资源与 GUI 启动日志的 `2.0.0.0` 为准，报告中已明确区分，避免误读。
3. **运行日志中文乱码**：`agent-runtime.log`/`gui-runtime.log` 中部分中文以 GBK 字节写入，UTF-8 读取显示乱码；属日志编码表现，关键 ASCII 字段（version/root/I18n entries/hostname）完整可读，不影响判据。
4. **哈希基线手抄错误**：初次比对 `DeepSync.exe` 误手抄基线（漏 `AFE` 三字符）导致一次 False 告警；改用与仓库 bin 过审产物自动逐字节比对后 `ALL_UNCHANGED=True`。错误已纠正，未据此下任何结论。

---

## 6. 硬性禁令遵守情况

| 禁令 | 结果 |
|---|---|
| 不自行把 CLOSEOUT 改为 CLOSED | ✅ 仍为 OPEN，未改动 |
| 不宣告封版 | ✅ 本报告仅交付主控签核 |
| 不 push / 不对外发布 | ✅ 未执行 |
| 不触碰用户自建 syncthing 与既有脏文件 | ✅ 两实例 PID/启动时间不变；Scan CLI/SPW/bugfix.md/CHANGELOG.md 等保持未提交 |
| 产品代码零改动 | ✅ WP06 全程仅新增 `.tmp/wo-v2-ga/wp06/` 证据与本终验报告，未改任何产品源码 |
| `.tmp/wo-v2-ga/` 保留待主控清理 | ✅ 全部日志原位保留，未清理 |

---

## 回报

Part A（便携版干净目录冷启动、真实同步、零残留与哈希零改写）与 Part C（最终哈希清单、回滚方案、本终验报告）已完成；Air-Gapped 与导出功能经定向单测闭合，GUI 按钮路径限制已在 A-3 如实披露。**请主控进行 WP06 最终签核**；签核后由主控统一封版、按 `.tmp/` 纪律清理临时证据。本单未自行封版、未发布。
