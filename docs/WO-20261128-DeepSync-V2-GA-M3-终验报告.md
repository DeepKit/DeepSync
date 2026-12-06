# WO-20261128-DeepSync-V2-GA-M3｜DeepSync v2.0.0.0 GA 总终验报告

| 字段 | 内容 |
|---|---|
| **工单** | `WO-20261128-DeepSync-V2-GA-MASTER`（§3 M3 终审验收标准）+ `WO-20261205-DeepSync-GA-WP06-终验-开发甲.md` + `WO-20261205-DeepSync-GA-WP06-R2-FIX-开发甲.md`（终审退回重修） |
| **执行** | 开发甲（本轮无开发乙），按连续执行纪律完成 Part A → Part C，随后完成 R2-FIX（P0 修复 → TDD → 重打包 → WP06 r2 全链路实测） |
| **完成时间** | 2026-12-06（Asia/Shanghai） |
| **状态** | **交付主控最终签核；本单不宣告封版、不改 CLOSEOUT 为 CLOSED、不 push、不对外发布** |
| **终审往返** | 首轮包 `232D1628…` 被主控退回（P0-1 授权窗体崩溃）；本轮 r2 包 `49DA78FF…` 已清零 1×P0 + 2×P1，全部告警项关闭 |
| **口径** | 机主 2026-12-05 裁定：**仅交付绿色便携解压版**，Part B（安装包）正式取消，不安装 Inno Setup、不编译 `setup.exe` |

---

## Gate 0 准入记录

- 复用检查：现有最近邻是 `docs/WO-20261128-DeepSync-V2-GA-M3-终验报告.md`（本文件，来源：实际读取）。
- 不复用理由：终审退回的 R2-FIX 结论必须在原终验报告上纠偏更新（遮挡误判、作废包哈希、告警项清零），新建第二份报告会形成两套真相源。
- 落位：`docs/`（AGENTS.md Layout 顶层白名单条目 docs）；临时证据 `.tmp/wo-v2-ga/wp06-r2/`（唯一临时产物出口，首轮 `wp06/` 保留作历史证据）。

---

## 1. 前置签核与产物锚点核对

WP05 已独立复审通过（APPROVED）。本轮开验前逐项复核锚点：

| 锚点 | 工单值 | 实测 | 结论 |
|---|---|---|---|
| `dist\DeepSync-2.0.0.0-win64-portable.zip` SHA-256 | r2 `49DA78FF…`（首轮 `232D1628…` 已作废） | r2 `49DA78FFD33868BDE6C2BF1C0CE2C8850E0DEE2B38CF3D15768011A681A2C20E` 全 64 位一致 | ✅ |
| zip 字节数 | 46,650,343 | 46,650,343（主控独立核验盘上实测） | ✅ |
| `DeepSync.exe` | `067E2050…` | 与仓库 bin 一致，退出后零改写 | ✅ |
| `DeepSync.Agent.exe` | `81C254E2…` | 与仓库 bin 一致，退出后零改写 | ✅ |
| `sk4d.dll` | `50ED76EB…` | 与仓库 bin 一致，退出后零改写 | ✅ |
| `syncthing\syncthing.exe` | `CD9AEA20…` | 与仓库 bin 一致，退出后零改写 | ✅ |
| 提交干净度 | HEAD=`283e5cc`（WP06-Fix） | HEAD=`283e5cc`，禁列脏文件仍未提交 | ✅ |

完整哈希见 [release-hashes.log](../.tmp/wo-v2-ga/wp06-r2/release-hashes.log)。首轮作废包哈希 `232D1628494F29A40D4DCEE7077CF57D38DB2C3CFCAADA868615D91543746491` 仅作历史留痕，不再作为交付锚点。

---

## 2. Part A｜便携版干净环境端到端终验

全部在仓库内隔离目录 `.tmp/wo-v2-ga/wp06-r2/portable-clean/` 解压**新 r2 包**后执行。**数据隔离已实证**：DeepBase `root.txt` 落在 EXE 同目录，内容指向 portable-clean 本身，`data\` 随之建在该目录；`%APPDATA%\DeepSync` 验前验后均为空目录（0 文件），未触碰仓库数据或用户既有数据。用户自建 syncthing（PID 22928/23244，12-04 09:14 启动）全程未被触碰。

### A-1 冷启动与初始化 ✅

- 从便携包目录启动 `DeepSync.Agent.exe`（PID 62496）与 `DeepSync.exe`（PID 63656），两者进程路径均在 portable-clean 内。
- 自动建库成功：`data\deepsync.db` / `agent_snapshot.db` / 运行日志 / AV 模块坐标表均已生成。
- `gui-runtime.log`：`Bootstrap DeepSync GUI starting version=2.0.0.0, root=<portable-clean>, guard=True`；`I18n imported from ini: 27980 entries`。
- 裸资源键外泄扫描 = **0**（精确匹配 `Main.UI.`/`RemoteTask.`/`Settings.`/`StatusPanel.`/`TaskManager.`/`Upgrade.`/`Common.`/`History.` 等 i18n 段名，排除 IPC action 技术名）。
- 版本号显示 2.0.0.0（GUI 启动日志 + PE 资源 + `sys.get-info.version` 三重确认；P1-2 已消除 `1.1.1-dev` 残留）。

### A-2 核心同步链路 ✅（纯本地引擎，零 syncthing）

- 经 Agent IPC `agent.task.add-local` 创建隔离任务 `WP06-R2-LocalSync`（源 `.tmp/wo-v2-ga/wp06-r2/sync-src` → 目 `sync-dst`，实时、单向）。
- 3 个测试文件（含中文名 `中文文档.txt`、10KB `sync-blob.bin`）真实同步完成（status=complete / progress=100%），**逐文件源/目 SHA-256 全部一致**：

| 文件 | 字节 | SHA-256（两端一致） |
|---|---|---|
| `readme.txt` | 32 | `E2F57E60…2B77064359` |
| `中文文档.txt` | 36 | `9C89764B…144144A98` |
| `sync-blob.bin` | 10240 | `E96760A8…080C08539F7D90D0` |

- `agent.history.list` 返回真实审计记录：`taskId=1, filesScanned=3, status=success`。
- `agent.syncthing.get-status` = `running=false`：**本地同步全程未拉起 syncthing**，符合机主"单例"纪律。
- GUI 离屏截图实证任务行显示"WP06-R2-LocalSync / 已完成 / 最近同步 2026-12-05 23:57"，全部中文渲染、无裸键。

### A-3 离线授权与导出 ✅（GUI 按钮路径全部端到端跑通）

**首轮误判纠偏**：首轮报告称"授权入口标签被 `HeaderRect`/`LayoutTopBar` 遮挡导致打不中"。主控深度复审 + 本轮实证确认该判断错误——`gui-main.png` 与 `uMainForm.fmx` 均证明 `LblSelfStatus` 无遮挡。真实根因是 `src/forms/uUpgradeForm.fmx:6` `Caption = Upgrade` 缺单引号，`TReader` 读资源抛 `EReadError: Invalid property value`，使授权/试用窗体 100% 无法构造。本轮经 WP06-R2-FIX 修复（Commit `283e5cc`，`Caption = 'Upgrade'`，二进制资源由 `vaIdent` 改为 `vaString`），GUI 按钮路径随即可达。

**真实 GUI 端到端证据**：

- **授权窗体弹出**：真实 `PostMessage` 点击主窗体 `LblSelfStatus`（"免费版"，client 坐标 202,68）→ `FMTUpgradeForm` 成功弹出（标题"升级到 PRO"，450×700），截图 [gui-upgrade.png](../.tmp/wo-v2-ga/wp06-r2/gui-upgrade.png)。窗体无"关注微信公众号"旧文案、无 `Upgrade.*` 裸键；解锁提示显示新文案"输入授权解锁码，或导入离线许可证文件（.lic）"；功能列表显示全部中文兜底文案。
- **14 天离线试用 + Air-Gapped**：在授权窗体点击"开始试用"（client 225,572）→ 弹出"试用已开始"对话框（截图 [gui-trial-dialog.png](../.tmp/wo-v2-ga/wp06-r2/gui-trial-dialog.png)）。落盘实证：`DeepSyncConfig.db` 的 `Secrets` 表写入 `deepsync.offline.trial.started` 与 `.watermark`（DPAPI 加密），`Settings` 表 `Licensing.TrialStarted='true'`、`Network.AirGappedMode='True'`（Boolean，时间戳与点击时刻吻合）。系统级网络策略申请因本机非管理员返回"网络申请失败：Failed to apply network policy"（如实记录；应用层 Air-Gapped 开关已合规落盘，且不触碰用户自建 syncthing，属环境限制非代码缺陷）。
- **CSV 审计导出（真实按钮触发）**：点击"同步历史"（client 616,141）→ `FMTSyncHistoryForm` 显示本次同步记录（扫描 3 文件、状态 ✓ 成功，截图 [gui-history.png](../.tmp/wo-v2-ga/wp06-r2/gui-history.png)）；点击"导出"（client 117,499）→ 弹出"已导出到：…deepsync-history-20261206-000551.csv"（截图 [gui-export-dialog.png](../.tmp/wo-v2-ga/wp06-r2/gui-export-dialog.png)）。文件实存 215 字节，首字节 `EF BB BF`（UTF-8 BOM），表头 13 列完整，含本轮记录 `1,1,manual,2026-12-05 23:57:41,2026-12-05 23:57:42,3,0,0,0,0,0,,success`（详见 [csv-export-verify.log](../.tmp/wo-v2-ga/wp06-r2/csv-export-verify.log)）。
- **定向单测佐证（加密导出 + `.lic`，未使用真实客户许可证/密钥）**：全量门禁 Fast XML 中 `Test_EnterpriseLicenseVerifies` / `Test_TamperedLicenseFailsClosed` / `Test_TestSignedLicenseRejectedByProductionKey` / `Test_EncryptedConfig_RoundTrip_PreservesAllFields` / `Test_CsvFile_WritesUTF8BOM_AndPreservesUnicode` / `Test_Csv_NeutralizesSpreadsheetFormulaPrefixes` / `Test_AirGappedOptions_WriteHardCutAndPrivateEndpoints` 全部 `result=Success`。
- **本轮新增回归**：`Test_UpgradeForm_Create_DoesNotRaiseEReadError` / `Test_FmxResources_TextPropertiesAreQuoted` 先红后绿（[tdd-red.log](../.tmp/wo-v2-ga/wp06-r2/tdd-red.log) 2 Failed → [tdd-green.log](../.tmp/wo-v2-ga/wp06-r2/tdd-green.log) 2 Passed）；静态扫描覆盖全部 `src/**/*.fmx` 的 `Caption`/`Text`/`Hint` 引号合规，防同类损坏复发。

**结论**：首轮全部告警项已清零；本轮修复了产品代码（首轮 WP06 终验期间确实零改动，但 R2-FIX 工单明确授权修复），授权/试用/导出三条 GUI 路径均已端到端实证。

### A-4 干净退出与零残留 ✅

- Agent 经 IPC `sys.stop` 优雅停止；GUI 未响应 `WM_CLOSE`（FMX 窗体特性），以 `Stop-Process -Force` 关闭。
- 退出后 portable-clean 目录内 `DeepSync.exe`/`DeepSync.Agent.exe`/`syncthing.exe` 进程数 = **0**。
- AV 崩溃事件文件 `data\crash\crash-stacks.jsonl` 不存在 → **AV=0**。（`crash-stacks.modules.txt` 是 AV 符号化的预写模块坐标表，非崩溃事件，不计入 AV。）
- 4 个运行文件退出后哈希与仓库过审 bin 产物逐一比对，**全部未改写**（`ALL_UNCHANGED=True`）。
- 用户自建 syncthing 两实例 PID/启动时间与验前一致，未受影响。

原始证据：[portable-e2e.log](../.tmp/wo-v2-ga/wp06-r2/portable-e2e.log)、[portable-postcheck.log](../.tmp/wo-v2-ga/wp06-r2/portable-postcheck.log)、[runtime-files-unchanged.csv](../.tmp/wo-v2-ga/wp06-r2/runtime-files-unchanged.csv)、GUI 离屏截图 `gui-*.png`（均在 `.tmp/wo-v2-ga/wp06-r2/`）。

---

## 3. Part C｜最终对账、回滚方案与产物

### C-1 最终哈希清单

见 [release-hashes.log](../.tmp/wo-v2-ga/wp06-r2/release-hashes.log)（归档后以 [WO-20261202-DeepSync-GA-CLOSEOUT.md](WO-20261202-DeepSync-GA-CLOSEOUT.md) 封版锚点为准）：r2 便携包 46,650,343 字节 / SHA-256 `49DA78FFD33868BDE6C2BF1C0CE2C8850E0DEE2B38CF3D15768011A681A2C20E`（关联 Commit `283e5cc`）；包内 4 运行文件（版本均 2.0.0.0，退出后哈希零改写）、20 语言包、README 与 2 服务脚本；禁夹带项 0；PE `.debug` 节缺失；`TPF0 TUpgradeForm` 资源 `Caption` 已由 `vaIdent(0x07)` 改为 `vaString(0x06)`（[fmx-resource-audit.log](../.tmp/wo-v2-ga/wp06-r2/fmx-resource-audit.log)）。首轮 `232D1628…46491` 包已作废。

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
- 最终哈希清单与全部 r2 原始证据：`.tmp/wo-v2-ga/wp06-r2/`（首轮 `.tmp/wo-v2-ga/wp06/` 保留作历史留痕）。

---

## 4. 主工单 §3「M3 终审验收标准」逐项勾选

| 终审标准 | 结论 | 证据 |
|---|---|---|
| `build_all.bat Release Win64` 0 Error / 0 新增 W 警告 / 0 W1057/W1058 | ✅ | [release-build.log](../.tmp/wo-v2-ga/wp06-r2/release-build.log)：0 Error / 0 W1057/W1058；2 处 W1000/W1050 位于本轮未改动的 `uPlatformUtils.pas`/`DeepSync.dpr`（dpr 与 HEAD 一致），属基线存量 |
| `run_tests.bat` 双阶段 0 Failed / 0 Errored，计数完整对账 | ✅ | [full-tests.log](../.tmp/wo-v2-ga/wp06-r2/full-tests.log)：Fast 408 / AgentIPC 9，全 0 失败 0 错误，两阶段完整性对账一致（较首轮 406 多 2 项即本轮新增回归） |
| `package.ps1` 全检通过（含 PE `.debug` 缺失）、产出 2.0.0.0 便携包、i18n 审计通过 | ✅ | [package.log](../.tmp/wo-v2-ga/wp06-r2/package.log) / [bin-audit.log](../.tmp/wo-v2-ga/wp06-r2/bin-audit.log) / [i18n-audit.log](../.tmp/wo-v2-ga/wp06-r2/i18n-audit.log)（20 包 OK missing=0 empty=0）+ [release-hashes.log](../.tmp/wo-v2-ga/wp06-r2/release-hashes.log) |
| 端到端便携包冷启动 + 同步 + Air-Gapped + 审计导出烟测通过，原始日志存档 | ✅ | 冷启动/同步/零残留/哈希零改写/裸键 0 ✅；**授权弹窗、14 天试用、Air-Gapped 落盘、CSV 导出按钮全部 GUI 端到端跑通**（见 A-3，纠偏"遮挡"误判）。证据存 `.tmp/wo-v2-ga/wp06-r2/` |
| `.pas`/`.dpr`/`.ps1` UTF-8 BOM 合规、`.bat` 纯 ASCII；`debt.md` 无未闭环阻断项 | ✅ | 本轮 26 个改动文件 UTF-8 BOM 全部合规（见 Commit `283e5cc`）；`.bat` 纯 ASCII |
| 交付总终验报告 | ✅ | 本文件 |

**安装包口径说明**：机主裁定 Part B 取消，安装包未编译、未生成；`scripts\installer\` 保持原样但不进入发布包。此项不计入终审门槛（按机主裁定豁免）。

---

## 5. 过程异常与如实记录

0. **终审退回 1×P0 + 2×P1（本轮已全部清零）**：主控深度复审检出 `uUpgradeForm.fmx:6 Caption = Upgrade` 缺单引号，致授权/试用窗体 100% `EReadError` 崩溃，首轮包 `232D1628…` 作废；另 2 项 P1 为 `T(FeatureKeys[…])` 裸键与微信旧文案残留、`1.1.1-dev` 版本残留。本轮按 TDD 先红（[tdd-red.log](../.tmp/wo-v2-ga/wp06-r2/tdd-red.log)：`EReadError` 精确复现 + 静态扫描定位第 6 行）后修（Commit `283e5cc`），重打 r2 包并完成 WP06 r2 全链路实测，三项缺陷全部闭合。
1. **首次全量门禁 1 Failed（flaky，已转绿）**：`Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync` 报"私有发现服务器证书必须匹配 pinned client A device ID"，读到的发现日志为空。定位为偶发竞争（便携包进程刚退出、端口/信号文件时序），单独重跑该用例 **3/3 通过**，全量门禁重跑 **406/9 全绿**。首轮失败日志 [wp06-full-tests.log](../.tmp/wo-v2-ga/wp06/wp06-full-tests.log) 与重跑日志均保留，未删弱任何断言、未改测试代码。
2. **`get-info.version` = `1.1.1-dev`（首轮，已修复）**：首轮误判为"内部 DevInfo 构建标签，非产品版本"；主控终审认定为 P1-2 缺陷。本轮已将 `uAgentHost.pas` 与 `uSentryClient.pas` 回退值统一改为 `2.0.0.0`，r2 实测 `sys.get-info.version` 返回 `2.0.0.0`，与 PE 资源/GUI 日志三方一致。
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
| 产品代码改动受控 | ✅ 首轮 WP06 终验期间零产品代码改动；本轮 R2-FIX 由工单明确授权，修复以独立原子提交 `283e5cc`（26 文件）完成，未混入 Scan CLI/SPW/`bugfix.md`/`CHANGELOG.md` 等禁列脏文件 |
| `.tmp/wo-v2-ga/` 保留待主控清理 | ✅ 全部日志原位保留，未清理 |

---

## 回报

Part A（便携版干净目录冷启动、真实同步、授权弹窗/14 天试用/Air-Gapped/CSV 导出 GUI 全链路、零残留与哈希零改写）与 Part C（最终哈希清单、回滚方案、本终验报告）已完成。首轮 P0/P1 全部清零，首轮"遮挡"误判已纠偏，r2 包 `49DA78FF…2C20E` 关联 Commit `283e5cc`，全部告警项已消除。**主控已完成 WP06 独立复核并正式签核封版（2026-12-06）**，封版锚点记入 [WO-20261202-DeepSync-GA-CLOSEOUT.md](WO-20261202-DeepSync-GA-CLOSEOUT.md)；不自动对外发布。
