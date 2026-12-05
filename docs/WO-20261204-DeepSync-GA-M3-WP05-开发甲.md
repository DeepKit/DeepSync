# WO-20261204-DeepSync-GA-M3-WP05｜v2.0.0.0 GA M3 发布工程化开发单（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261204-DeepSync-GA-M3-WP05` |
| **签发日期** | 2026-12-04（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙） |
| **签发人** | 主控 AI |
| **前置签核** | **WP04 M2 独立复审通过（APPROVED）**；M2 正式关闭，解锁 M3（WP05） |
| **口径事实源（SSOT）** | [`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) §3–§4、[`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md)（已有条款不复述，以事实源为准） |

---

## 0. WP04 M2 结案锚点（r3 同批实测全过）

主控已完成 r3 冻结批次（`5ef1376`：`DeepSync.exe=B516CD71…`、`DeepSync.Agent.exe=97B57373…`、`sk4d.dll=50ED76EB…`、`syncthing.exe=CD9AEA20…`）独立复核：
- **WP01**：构建 0 Error / 0 Warning、二进制无诊断脚手架污染、双阶段 Fast `402/398/4/0/0` + AgentIPC `9/9` 对账一致；测试前后四产物哈希零漂移。
- **WP02**：`format-probe-r3` 命中（`format_probe_hit=True`）；`formal-180-r3d` 180s 抓包退出码 `0`、`NO_PUBLIC_EGRESS`、`public_destinations=0`、`sync_transfer_verified=1`（双端文件 `fe865a5c…` 盘上复核一致且落入时间窗）。
- **WP03-a**：主窗体点击「同步历史」实测弹出 `FMTSyncHistoryForm`（`716×589`），IPC 7461B / 2 分块 / 27 条 / 67.6ms，`wp03a-historyform-printwindow.png` 视觉复核确认无 `Failed to load history`。
- **WP03-b**：`DeepSyncAgentGATest` 安装 → `RUNNING`（指向冻结 `DeepSync.Agent.exe`）→ 停止 → 卸载无残留，实时核验零残留服务与进程。

**M2 正式关闭；现按分批先测后改、独立原子提交推进 WP05（M3 开发）。**

---

## 1. 分批实施清单（每批独立 commit，严禁混入历史脏文件）

### Batch 1｜M2 收口台账更新 + M3.1 多语言清扫 + `SyncEngine.CopyFailedCountFmt` 修复
1. **收口台账归档**：更新 [`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md) 中 WP01–04 状态为通过并补齐 r3 实测证据索引；将未入库的 2026-12-04 派单文件（`WO-20261204-DeepSync-GA-WP03A-REWORK-开发甲.md`、`WO-20261204-DeepSync-GA-M2-LIVE-R3-开发甲.md`、本单）一并纳入规范归档。
2. **多语言对称清扫**（按总工单 §3 M3.1）：
   - 清理 `langs/zh-CN.ini` 与 `langs/en-US.ini` 中已裁模块废弃词条；
   - 译完 `langs/zh-CN.ini` 全部 14 处 `; TODO(zh-CN)`；
   - 补齐 `langs/en-US.ini` 缺失的 `[Upgrade]` 及 M2 新增词条，并**彻底修复 `langs/en-US.ini` 全文 `HiDeepStory` 拼写污染键/值**（如 `[HiDeepStory]`、`CreateSyncHiDeepStoryFailedFmt` 等，核对代码中引用点保持键值一致）。
3. **修复 WP03-a 检出的裸资源键暴露**：
   - 现象：历史详情面板 `错误信息` 直接显示 `SyncEngine.CopyFailedCountFmt`（见 `src/core/uSyncEngine.pas:1377` 与 `src/forms/uMainForm.pas:6078`）；
   - 根因定位与修复：查清 Agent 进程写入历史错误时 `TFmt` 回落原始键的根因（Agent 未初始化 i18n 或存储层与 UI 渲染契约不一致），统一修复并补回归单元测试，确保不再向用户界面暴露裸资源键。
4. **门禁证据**：运行 `scripts/i18n_audit.ps1` 与受影响单测，原始输出存档 `.tmp/wo-v2-ga/m3/m3.1-i18n-audit.log`，独立提交 **Commit M3.1**。

### Batch 2｜M3.3 测试超时治理与债务清零
1. 按总工单 §3 M3.3 修复 `Tests/TestSyncthingManagement.pas`（`docs/debt.md` 挂账）：为真实 syncthing REST 就绪与停机等待设置明确超时边界或划归独立慢测类别（**严禁删弱断言**），杜绝看门狗 300s 整轮挂死。
2. 审视同族集成测试等待模式，更新 [`docs/debt.md`](debt.md) 关闭 `TestSyncthingManagement` 对应挂账。
3. 运行完整双阶段测试（`run_tests.bat`），原始输出存档 `.tmp/wo-v2-ga/m3/m3.2-tests.log`，独立提交 **Commit M3.2**。

### Batch 3｜M3.2 版本 `2.0.0.0`、白名单便携包与企业静默安装脚本
1. **版本号与便携包脚本**（按总工单 §3 M3.2）：
   - 同步 `DeepSync.dproj`、`DeepSync.Agent.dproj` 版本信息与 `scripts/package.ps1` 默认版本至 `2.0.0.0`；
   - 移除 `scripts/package.ps1` 中过期的 `friend-test-20260409` 回退路径；
   - 保持严格白名单（仅 `DeepSync.exe`、`DeepSync.Agent.exe`、`sk4d.dll`、`syncthing\syncthing.exe`、`langs\*.ini`、服务脚本与便携说明）、强制 PE `.debug` 节缺失校验与敏感文件（`.db`/`.lic`/`root.txt`）禁夹带检查，输出 `dist\DeepSync-2.0.0.0-win64-portable.zip`。
2. **企业静默安装脚本（Inno Setup）**：
   - 新增 `scripts\installer\DeepSync-v2.iss`（完工报告必须给出 Gate 0 三行准入），支持标准向导安装、`/VERYSILENT` 企业静默部署、可选安装 Windows 服务与干净卸载；若本机已装 `ISCC.exe` 则真实编译产出安装包并存档日志，若未装则在报告中如实记录并做静态语法/路径校验（不得编造编译通过）。
3. **旧脚本与废弃资产清理**：
   - 全仓检索确认无引用后清理过时旧打包脚本；按总工单 §3 M3.2 处理 `html\assets\` 废弃屏享/快传 SVG（或在报告中明确留待官网单独立项）。
4. **Release 重建与全量门禁**：
   - 确认 `DeepSync.dpr` 干净（0 诊断脚手架），执行 `build_all.bat Release Win64`（0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`）、`run_tests.bat`（Fast + AgentIPC 双阶段 0 Failed / 0 Errored + 完整性对账一致）、`scripts/package.ps1` 与二进制无诊断污染自检；
   - 原始输出存档 `.tmp/wo-v2-ga/m3/`（`m3.3-release.log`、`m3.3-tests.log`、`m3.3-package.log`、`m3.3-hashes.log`、`m3.3-bin-audit.log`），独立提交 **Commit M3.3**。

---

## 2. 交付与边界

- **交付物**：提交完工报告 `docs/WO-20261204-DeepSync-GA-M3-WP05-开发甲-完工报告.md`（包含 Gate 0 三行准入、三批 commit hash、全部门禁原始日志路径、便携包与安装脚本产物路径及 SHA-256），回报主控进入 WP05 复审。
- **硬性禁令**：
  - 每次 `git commit` 前必须核对 `git diff --cached --name-only`，严禁混入 Scan CLI / SPW / `bugfix.md` / `docs/CHANGELOG.md` 等既有历史脏文件；
  - `.pas`/`.dpr`/`.inc`/`.ps1` 一律 UTF-8 with BOM，`.bat` 纯 ASCII 无 BOM；
  - 本单完成后不直接关闭总工单、不宣告封版、不自动对外发布；WP05 过审后再启动 **WP06 干净环境双形态 GA 终验**与最终 `.tmp/` 卫生收官。
