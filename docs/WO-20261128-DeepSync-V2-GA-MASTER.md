# WO-20261128-DeepSync-V2-GA-MASTER｜DeepSync v2.0.0.0 正式版收官大工单（M1 架构收口 → M2 内网商品化 → M3 GA 打包）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261128-DeepSync-V2-GA-MASTER` |
| **提出日期** | 2026-11-28（Asia/Shanghai） |
| **派单对象** | 开发甲（其他 AI 执行开发） |
| **主控 / 审核人** | 主控审阅 AI（**每个里程碑 M1 / M2 / M3 独立提交、独立审核通过后再推进下一里程碑**） |
| **基线提交** | `46e9ab5`（WO-001 瘦身 + WO-002 P0 安全/止血均已闭环提交）＋ 当前工作区已落地的 WO-003 R1/R2/R3.1/R4(半程) 改动 |
| **统筹范围** | 承接并收官未完成的 [`WO-20261125-DeepSync-V2-003`](WO-20261125-DeepSync-V2-003-ARCH-CONVERGENCE.md) 与 [`WO-20261125-DeepSync-V2-004`](WO-20261125-DeepSync-V2-004-INTRANET-PRODUCTIZATION.md)，补齐本次全仓实测检出的 GA 必清缺口，交付可商业发布的 **DeepSync v2.0.0.0（公用免费版 + 纯离线内网/专业买断版，单一二进制）** |
| **强制遵循规范** | 1) `AGENTS.md`（连续执行纪律、Gate 0、Layout 白名单、`.tmp/` 体量纪律、非睿智轻量门禁 G1–G5）<br>2) `D:\_Progs\05docs\delphi程序开发约定指南.md`（v3.2）<br>3) `D:\_Progs\02Business\DeepBase\docs\00.quickstart.AI集成总览-ai-one-file.md`（2026-11-25） |

---

## 0. 现状锚点（2026-11-28 实测，严禁重复返工已达标项）

- **已在工作区落地（M1 直接承接验证并提交，勿推倒重来）**：
  - `uMainForm.pas` 已清零 `EnsureSyncthingRunningDirect`、`FLocalSyncthingAPI`、View 裸 SQL，补齐三类任务单调 `Revision`，隐藏顶栏空 `BtnAddDevice`；`uSettingsForm.pas` `FLayoutRemote.Height` 已收紧为 `246`；
  - `src\core\uAsyncLifetime.pas` + `Tests\TestAsyncLifetime.pas` 已落地，全仓 `src\` `TThread.Queue(` = **0**，`DefaultDOMVendor := 'Omni XML'` 已配置；
  - `uNamedPipeJsonTransport.pas` 已升为 4 实例并发管道池（保留 WO-002 R1 显式 SID DACL）+ M3 独立连接/响应超时预算；
  - `uAppTheme.pas` 已切 HB Core/Palettes，全 UI 硬编码色值 = **0**，`uSimpleConfirmDialog`/`uMainForm`/`uConflictResolveForm` 已局部接入 `THbDialog`/`THbToast`/`THbFlexPanel`（0 碰 7 个 FMX 空壳）。
- **主控既定裁决（不可擅改）**：
  - **`TCloudStorageType` 6 个枚举值保留为历史只读兼容契约**（工厂仅注册 `cstS3` + `UNSUPPORTED_TYPE`，不在本单删枚举）；
  - **严禁触碰 FMX HB 7 个纯数据空壳**（`Dock`/`PageControl`/`NavTree`/`Tray`/`Grid`/`Waterfall`/`AI`）及缺失的 `Inputs`；
  - **严格隔离历史无关脏文件**（`bugfix.md`、`docs/CHANGELOG.md`、`Tests/DeepSync.Scan.dpr`、`TestScanCli`、`uScanCli`、`scan/`、`config/scan-policy.yaml`、`Tests/spw_gates/*` 等），不得混入本大工单提交。

---

## 1. Milestone 1（M1）｜架构收敛收官（补齐 WO-003 剩余 45% + 高危内存/SQL 尾病）

> **目标**：把当前半程工作区彻底收口成独立可编译、全量门禁绿灯的稳定基线（**Commit M1**）。

### M1.1｜R1/R2 残留小口清零
1. `src\forms\uSettingsForm.pas:926-951`：移除 `BtnRunSyncthingClick` 直接调用 `TSyncthingProcess.Start` 的裂脑残留（统一走 Agent IPC）；将 `LoadMyDeviceIDAsync`（`L896`）与 `BtnRunSyncthingClick`（`L951`）中捕获 `Self` 的 `QueueUI` 改走 `TAsyncLifetime.Queue`；顺手删除残留的僵尸控件 `FLblWebRTCSignalingURL` / `FEditWebRTCSignalingURL`（`L526-543`）。
2. `src\forms\uRemoteTaskWizardForm.pas`（已在 `DeepSync.dproj:343` 引用但处于 untracked）：核实完整编译与 UTF-8 BOM，纳入 M1 提交。
3. 完工报告开头补齐新建文件 `src\core\uAsyncLifetime.pas` 与 `Tests\TestAsyncLifetime.pas` 的 **Gate 0 三行准入**。

### M1.2｜快照连接复用 + `busy` 重试 + `uSyncDatabase` 现成列名 Bug
1. `src\core\uAgentSnapshotStore.pas:248-298`：写路径在锁保护下复用持久 `TFDConnection`（不再每次写 `CreateConnection(True)` + `EnsureSchema`）；`L279` 替换内联 `Pos('locked', ...)`，统一调用 `IsLockError(E)` 同时重试 `'locked'` 与 `'busy'`；补单测。
2. `src\core\uSyncDatabase.pas:2850`：修复 `CleanupStaleRecords` 中查询不存在列名 `started_at` 的现成 Bug（实际列名为 `start_time`，参见 `L861`），避免被 `try..except` 静默吞错；补单测。

### M1.3｜共享集合并发锁 + M8 + `TSyncTask.Destroy` 防 15s 超时 UAF
1. `src\core\uTaskManager.pas`：
   - 补齐 `FRealtimeEngines`、`FRealtimeDatabases`、`FCancelTokens`、`FRunningTaskIDs`、`FProgressHelpers`、`FCompleteHelpers`、`FLogHelpers` 剩余全部无锁读写点（`L1171`, `L1908`, `L1977-2073`, `L2633-2640`, `L3888`, `L4037-4244`, `L5255` 等），彻底关闭 `docs/debt.md` C 项；
   - **M8**（`L2965-3050` `HandleSyncthingEvent`）：遍历与更新 `FRemoteTasks` 加 `FBulkTaskOpLock`。
2. `src\core\uSyncEngine.pas:317-345`（关闭 `docs/debt.md` D 项 UAF 隐患）：
   - 修复 `TSyncTask.Destroy` 15 秒超时仅跳过部分字段释放却仍调用 `inherited Destroy` 导致 `FreeMem(Self)` 引发后台防抖线程 UAF 的同型缺陷（采用与 `uAgentHost`/`uTaskManager` 一致的共享引用计数状态或覆写 `FreeInstance` 保护）。

### M1.4｜逐项清零 M2 / M4 / M5 / M6 / M7 / M9 / M10 / R7（每项配回归测试）
- **M2**（`uSyncthingProcess.pas:661-667`）：检查 `OpenProcess` 返回 `0`，失败返回 `False` 且不置 `spsRunning`。
- **M4**（`uAgentHost.pas:1904-1915`）：`warmup` / `start-all-in-order` 返回明确 `queued` 状态，后台失败通过事件与快照状态向调用方暴露。
- **M5**（`uFileSystemWatcher.pas:304,346`）：基于 `.tmp/wo-v2-003/preexisting_uFileSystemWatcher.diff` 增量修复，禁止 `Start` 直接覆盖超时滞留的旧 `FThread`（先回收或迁移至 `DeepBase.ManagedWorker.TManagedWorker`）。
- **M6**（`uFastFileEnumerator.pas:119-175`）：移除或废弃按值传 `Boolean` 失效的 `TProc<string,Boolean>` 重载，统一走可中断的 `TFunc<string,Boolean>`。
- **M7**（`uSyncEngine.pas:2907`）：检查 `WaitUntilStable(Src, 2000, 30000)` 返回值，未稳定时跳过本轮复制并记入重试，禁止复制半成品。
- **M9**（`uDelayedDelete.pas:146-155`）：回收站目标名升级为毫秒级 + 同名碰撞递增后缀，消除同秒二次删除失败。
- **M10**（`uFrameDeviceCard.pas:203-208`）：`FrameMouseLeave` 仅在拖拽态复原，不覆盖 `dcsTransferring`/`dcsError`。
- **R7**（`uFormStateBinder.pas:60`）：`TFormStateBinding` 交由 Owner 窗体生命周期托管释放，消除永久泄漏。

### M1.5｜R4 轻接入 HB 收尾 + R5 文档对齐
1. 核对并更新 `scripts\deepbase-contract.json`（将 `"FMX"` 加入 `unit_path_dirs`，核实并更新 `pinned_commit` 至当前兼容基线，验证 `python scripts/check-deepbase.py` 0 Error）。
2. 清零留存窗体中剩余 **31 处 `ShowMessage(`**（改走 `THbDialog`/`THbToast`）；`uConflictResolveForm.pas` 接入已实装的 `THbSummaryBar`；用 `THbFlexPanel` 修复 3 个固定像素坐标向导窗体（`uAddMachineWizardForm`、`uImportRemoteSyncWizardForm`、`uRemoteTaskWizardForm`）；回填 `docs\HB视觉优化指南-独立版.md` §6 决策记录。
3. 重写严重失实的 `docs\Architecture.md`（SSOT 索引化，准确反映双进程架构 + DB1/DB2 + 4 实例命名管道 + Revision 快照）；更新 `docs\debt.md`（关闭 C 项、D 项 UAF，归档已随 WO-001 删除的 B 项 ScreenShare 债务）。

### M1 门禁验收（提交 Commit M1，审核通过后启动 M2）
- [ ] `build_all.bat Release Win64`：0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`。
- [ ] `run_tests.bat`：Fast + AgentIPC 双阶段 100% 绿灯（含 M2–M10 / R7 / 多实例并发管道 / 快照复用与 `busy` 重试 / `uSyncDatabase` 修复新用例）。
- [ ] 静态校验：`src\` `TThread.Queue(` = 0；`src\forms|frames\` 裸 SQL = 0；`src\forms|frames\` `ShowMessage(` = 0；硬编码色值 = 0；0 碰 7 个 FMX HB 空壳；全改动文件 BOM/ASCII 0 违规。
- [ ] 原始证据存档 `.tmp/wo-v2-ga/m1/`，提交独立报告 `docs/WO-20261128-DeepSync-V2-GA-M1-完工报告.md`。

---

## 2. Milestone 2（M2）｜公用免费版 + 纯离线内网/专业版核心商品化（原 WO-004 增强版）

> **前置**：M1 经主控审核通过。
> **目标**：单一二进制通过纯离线 RSA `.lic` 区分三档版本，实现**零外联可抓包验收、零公网中继带宽、零人工发卡**，并打通待决冲突 IPC 闭环（**Commit M2**）。

### 2.1 三档版本矩阵（单一代码库，零分叉）

| 能力项 | 公用免费版（个人非商用） | 专业版（买断） | 内网企业版（买断） |
|---|---|---|---|
| 本地/SMB/USB 实时&定时同步 + 延迟删除防误删 | ✅ 开放 | ✅ 开放 | ✅ 开放 |
| Syncthing 局域网 / P2P 同步（含单向只读） | ✅ 开放（基础任务额度） | ✅ 无限制 | ✅ 无限制 |
| S3 / MinIO 兼容对象存储同步 | 🔒 引导升级 | ✅ 开放 | ✅ 开放 |
| **纯离线零外联锁死模式（Air-Gapped）** | 🔒 支持一键离线试用 14 天 | ✅ 开放 | ✅ **默认锁死开启** |
| 配置加密导出 / 一键批量导入 | 🔒 | ✅ 开放 | ✅ 开放 |
| Windows 服务无人值守 / 静默安装 | 🔒 | 🔒 | ✅ 开放 |
| 同步审计日志导出（UTF-8 BOM CSV） | 🔒 | 🔒 | ✅ 开放 |
| 内网私有发现/中继配置（`stdiscosrv`/`strelaysrv`） | 🔒 | 🔒 | ✅ 开放 |

### M2.1｜全链路纯离线零外联锁死模式（Air-Gapped Mode）
1. 在 DB1 配置与授权层新增 `Network.AirGappedMode`（内网企业版授权激活或开启 14 天内网试用时生效）：
   - **Syncthing 层**（`uSyncthingProcess.pas` / `uSyncthingAPI.pas`）：启动前及运行中强制将 `<options>` 落盘为 `globalAnnounceEnabled=false`、`relaysEnabled` 仅在显式配置合法私网中继时为 `true`（否则 `false`）、`natEnabled=false`、`urAccepted=-1`、`autoUpgradeIntervalH=0`、`localAnnounceEnabled=true`（仅放行用户显式配置的内网 `stdiscosrv`/`strelaysrv` 地址）；
   - **客户端全外联硬截断**：Air-Gapped 开启时，硬拦截以下全部出站 HTTP：
     1. `deepkit.top`（`uDeepSyncUnlock` / `DeepBase.Licensing` 登录、列表、购买、在线刷新）；
     2. `uSentryClient.pas:443-456`（即使配置了 `Sentry.DSN` 也禁止上报）；
     3. `DeepBase.TimeGuard.Verify`（禁止发在线 `HEAD` 校时，改为纯本地 `DeepBase.TimeSource.Shared` 单调水位检测防回拨）。
2. **验收**：单元测试 + 3 分钟真实进程连接监控/抓包证据（发往非回环/非局域网地址的 TCP/UDP 外联数 = **0**）。

### M2.2｜纯离线 RSA `.lic` 授权 + 14 天离线试用 + 商业化收口
1. **离线 `.lic` 验签（复用 DeepBase 现成加密，严禁自制算法）**：
   - 复用 `DeepBase.Crypto.RSA.TRSAVerifier`（SPKI 公钥只读内嵌，**签发私钥严禁入仓**）+ `DeepBase.TimeSource` + `DeepBase.Security` 实现 `.lic` 文件导入、RSA-SHA256 验签与字段校验（`app_id='deepsync'`、`edition`、`max_devices`、强制绑定本机的 `machine_fingerprint`、`issued_at`、`features`；`site_id` 仅为签名元数据，不能替代机器绑定）；
   - 实现“一键开启 14 天内网模式离线试用”（起点存 `DeepBase.Security` + `DeepBase.TimeSource` 水位防改系统时间重刷）。
   - 提供独立只读说明或测试辅助签发用例（仅在测试中使用临时测试密钥对，生产公钥与测试公钥隔离）。
2. **校准 `uDeepSyncUnlock.pas` 与 `uUpgradeForm.pas`**：
   - 更新 `uDeepSyncUnlock.pas` 权限矩阵对齐上表 3 档版本（清除 `L29-31` 废弃注释），确保以服务端 `FeatureDefs`（在线态）或离线 `.lic` 签名声明（离线态）为 SSOT；
   - `uUpgradeForm.pas`：清零全部 24 处硬编码中文（统一 `DeepBase.i18n.T`），移除旧“关注微信公众号”文案，增加“导入离线授权文件（`.lic`）”与“开启 14 天纯离线内网试用”入口，补齐 `StartPurchase`（`L567-568`）`ConfirmPurchase` 支付轮询。

### M2.3｜彻底修复 `src\core\uQRCode.pas`（可真机扫码）
- 替换当前无 RS 纠错、UTF-16 截断、对齐图形被覆盖、掩码恒 0 的残缺实现为标准 ISO/IEC 18004 QR Code：
  - UTF-8 Byte 模式编码；
  - 完整 Reed-Solomon 纠错码生成与分块交织（支持常用 Version 1–15+，L/M 级）；
  - 正确的保留区判定（Finder + Timing + Dark Module + Alignment Patterns + Format/Version Info）；
  - 8 种掩码惩罚评分择优。
- **验收**：补齐单元测试校验 UTF-8 中文、URL、Syncthing DeviceID 的编码/RS 校验码字/格式信息与版本容量，并附真实二维码解码验证（Python `cv2`/`pyzbar`/`PIL` 或标准解码脚本对渲染 PNG 100% 解出原文，证据存档 `.tmp/wo-v2-ga/m2/`）。

### M2.4｜内网运维高客单四件套（低代码、零后续服务端维护）
1. **Windows 服务无人值守脚本**：新增 `scripts\install-agent-service.ps1` 与 `scripts\uninstall-agent-service.ps1`（UTF-8 BOM，封装 `DeepSync.Agent.exe` 开机无桌面自启与干净卸载，含权限/路径/状态校验与文档）。
2. **配置加密导出与一键批量导入**：复用 `DeepBase.Protection.TBasicProtection.EncryptSensitiveData / DecryptSensitiveData`（PBKDF2-HMAC-SHA256 100k + AES-256-GCM，`UBP1|`），由用户输入导出/导入保护口令加密任务配置与 S3 密钥（**导出文件零明文密钥**），导入后自动落盘至目标机 `DeepBase.Security`；补加解密与错口令 fail-closed 测试。
3. **同步审计日志导出（UTF-8 BOM CSV）+ 激活 `uSyncHistoryForm.pas`**：
   - 在 `uOmniIPC` / `uAgentHost` / `uAgentSupervisor` 新增只读查询动作 `agent.history.list`（**严禁 UI 直查 `SyncLocal.db`**，遵守指南 §22 DB001）；
   - 接线激活 `uSyncHistoryForm.pas`（主窗体加入口）并新增“导出审计日志 CSV（UTF-8 with BOM + RFC4180 转义防公式注入）”功能；补单测。
4. **内网私有发现/中继配置页 + 部署指引**：在 `uSettingsForm.pas` 高级网络区提供内网 `stdiscosrv` / `strelaysrv` 地址配置项（写入 Syncthing `<options>`），并落盘一页极简部署文档 `docs\Intranet-Relay-Deployment.md`（直接引用官方开源二进制，零自研服务端维护）。

### M2.5｜打通待决冲突 IPC 与 UI 裁决（清 `docs/debt.md` R4 挂账）
- 在 `uOmniIPC` / `uAgentHost` / `uAgentSupervisor` 补齐 `agent.conflicts.list` 与 `agent.conflicts.resolve`，在 `uMainForm` 展示待决冲突提示并调起 `uConflictResolveForm`（带 `THbSummaryBar`）将用户裁决回传 Agent 消费出队；补 IPC 端到端测试并关闭 `docs/debt.md` 对应挂账。

### M2 门禁验收（提交 Commit M2，审核通过后启动 M3）
- [ ] `build_all.bat Release Win64` 0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`。
- [ ] `run_tests.bat`（Fast + AgentIPC + 新增 Air-Gapped / 离线 `.lic` 篡改与防回拨 / QR 码解码 / 加密导入导出 / CSV 审计 / 冲突 IPC 全部新用例）100% 绿灯。
- [ ] Air-Gapped 实测抓包/连接外联 = 0（存档 `.tmp/wo-v2-ga/m2/airgap_verify.log`）；QR 渲染 PNG 独立解码 100% 还原原文（存档 `.tmp/wo-v2-ga/m2/qr_decode_verify.log`）；`uUpgradeForm.pas` 硬编码中文 = 0。
- [ ] 原始证据存档 `.tmp/wo-v2-ga/m2/`，提交独立报告 `docs/WO-20261128-DeepSync-V2-GA-M2-完工报告.md`。

---

## 3. Milestone 3（M3）｜v2.0.0.0 GA 发布工程化、多语言清扫与全仓收官

> **前置**：M2 经主控审核通过。
> **目标**：完成 v2.0.0.0 正式版发版前的最后一公里（多语言零残缺、安装包与便携包自动化、测试稳态、全仓卫生清零），交付可对外发布的 Release 产物（**Commit M3**）。

### M3.1｜多语言 `langs/*.ini` 全面清扫与对齐
1. 清理 `langs\zh-CN.ini`（约 98 处）与 `langs\en-US.ini`（约 118 处）中已裁模块（`ScreenShare`/`QuickShare`/`RemoteProxy`/`Viewer`/`AntiTamper`/4 个消费云盘）的废弃词条。
2. 补全 `langs\en-US.ini` 缺失的 24 条 `[Upgrade]` 词条及 M2 新增的 Air-Gapped / 离线授权 / 审计导出 / 配置迁移中英双语词条；译完 `langs\zh-CN.ini:1524-1557` 残留的 `; TODO(zh-CN)`；修正 `langs\en-US.ini:1526-1527` 乱码键名 `CreateSyncHiDeepStoryFailedFmt` / `DeleteSyncHiDeepStoryFailedFmt`。
3. 跑通 `scripts\i18n_audit.ps1`，确保中英键集合对称无缺失。

### M3.2｜发布打包升级与双形态分发（安装版 + 绿色便携版）
1. 升级 `scripts\package.ps1`：
   - 版本号更新至 `2.0.0.0`（同步检查 `.dproj` 版本信息）；移除过期的 `friend-test-20260409` 回退路径；
   - 保持严格白名单（仅 `DeepSync.exe`、`DeepSync.Agent.exe`、`sk4d.dll`、`syncthing\syncthing.exe`、`langs\*.ini`、服务安装脚本与便携 `root.txt` 说明）、强制 **PE `.debug` 节缺失校验**与敏感文件扫描（禁夹带 `.db`/`.lic`/`root.txt`）；
   - 产出绿色便携包 `dist\DeepSync-2.0.0.0-win64-portable.zip`。
2. 新增企业静默安装脚本（Inno Setup `scripts\installer\DeepSync-v2.iss`，写明 Gate 0 准入）：支持标准向导安装、`/VERYSILENT` 企业静默部署、可选安装 Windows 服务及干净卸载；清理或归档根目录已过时的 `package_release.ps1`、`package_friend_test.ps1`、`create_release.ps1`（先核查全仓引用确认无脚本依赖后再删）。
3. 清理 `html\assets\` 中废弃的屏享/快传宣传 SVG（`feat-screen.svg`/`feat-drop.svg`/`ui-screen.svg`/`ui-transfer.svg`），或在报告明确 `html/` 留待官网单独立项（本单不写大段营销文案）。

### M3.3｜测试稳态与全仓 `.tmp/` 卫生收官
1. 修复 `Tests\TestSyncthingManagement.pas`（`docs/debt.md` 挂账）：为 `EnsureSyncthingConnected` / 停机等待设置合理测试边界超时或纳入独立 `SlowIntegration` 类别（严禁删断言），彻底消除跑满 300s 触发 `HangWatchdogLoop` 的风险，并在 `docs\debt.md` 关闭对应挂账。
2. 清理 `.tmp/` 中全部历史遗留垃圾（含 `wo013c/` 等 103 MB 2026-10 月过期临时目录及 `.tmp/` 根部杂散脚本 `w_low.exe` 等），确认 `git worktree list` 仅主工作树；M3 审核通过后即清空 `.tmp/wo-v2-ga/`（严格落实 `AGENTS.md` 2026-10-30 纪律）。
3. 核查打包产物端到端冷启动烟测（在全新临时目录解压便携包 → 启动 → 创建本地/S3 同步任务 → 开启 Air-Gapped 模式验零外联 → 导出配置与 CSV 审计日志 → 干净退出零残留进程/零 AV），原始输出存档 `.tmp/wo-v2-ga/m3/`。

### M3 终审验收标准（v2.0.0.0 GA 放行门槛）
- [ ] `build_all.bat Release Win64` 0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`。
- [ ] `run_tests.bat`（Fast + AgentIPC 双阶段）0 Failed / 0 Errored，全量测试数与通过数完整对账。
- [ ] `scripts\package.ps1` 全检通过（含 PE `.debug` 缺失校验），成功产出 `2.0.0.0` 便携包及 `.iss` 静默安装脚本验证日志；`scripts\i18n_audit.ps1` 通过。
- [ ] 端到端便携包冷启动 + 同步 + Air-Gapped + 审计导出烟测通过，原始日志存档 `.tmp/wo-v2-ga/m3/`。
- [ ] 全仓 `.pas`/`.dpr`/`.ps1` UTF-8 BOM 合规，`.bat` 纯 ASCII 无 BOM；`docs\debt.md` 仅保留真实未清长期债务（大文件渐进拆解等），无任何未闭环阻断项。
- [ ] 交付总验收报告 `docs/WO-20261128-DeepSync-V2-GA-M3-终验报告.md`。

---

## 4. 贯穿 M1–M3 的铁律（违反任一条审核直接退回）

1. **分里程碑独立提交与审核**：完成 **M1** 立即提交并交主控审核，**审核通过后再开 M2**；完成 **M2** 提交并审核通过后再开 **M3**（严禁把三个里程碑揉成一个无法审查的巨型提交）。
2. **Gate 0 三行准入**：凡新增 `.pas`/`.ps1`/`.iss`/`.md` 文件，完工报告开头必须写明“复用检查 / 不复用理由 / Layout 落位”。
3. **证据门禁（G1–G5）**：所有构建、测试、静态 grep、抓包、二维码解码、打包校验均须保存原始输出到 `.tmp/wo-v2-ga/m{1,2,3}/`，严禁口头自报 PASS，严禁删弱既有测试断言。
4. **禁止混入无关历史脏文件**：每次 `git commit` 前逐一核对 `git diff --cached --name-only`，继续原样隔离工作区既有无关脏文件。
5. **编码与成对铁律**：`.pas`/`.dpr`/`.inc`/`.ps1` 一律 UTF-8 with BOM；`.bat` 一律纯 ASCII 无 BOM；耦合的 `.pas` 与 `.fmx` 必须成对提交。
