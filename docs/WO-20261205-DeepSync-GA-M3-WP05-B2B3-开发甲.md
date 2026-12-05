# WO-20261205-DeepSync-GA-M3-WP05-B2B3｜M3.2 测试超时治理与 M3.3 打包工程化连续执行单（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261205-DeepSync-GA-M3-WP05-B2B3` |
| **签发日期** | 2026-12-05（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙；按连续执行纪律直接完成 Batch 2 → Batch 3，无需中途停等） |
| **签发人** | 主控 AI |
| **前置签核** | **M3.1（Commit `3b6d04b`）独立复审通过（APPROVED）**；4 项 P0 全部清零 |
| **口径事实源（SSOT）** | [`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) §3–§4、[`WO-20261204-DeepSync-GA-M3-WP05-开发甲.md`](WO-20261204-DeepSync-GA-M3-WP05-开发甲.md) |

---

## 0. M3.1 复审结论（`3b6d04b`）

主控已独立复核 `3b6d04b` 与 r2/r3 证据：
- `Tests/TestBareResourceKeyLeak.pas` 红→绿实证通过（`8/8`），全 `src/` 裸 `T()`/`TFmt()` 扫描 = **0**，门面 `uI18nText.pas` 唯一；
- `scripts/i18n_audit.ps1` 覆盖 4 组调用（引用键 291 → 871），20 包 `missing=0` `empty=0` `EXITCODE=0`；
- `zh-CN.ini` 与 `en-US.ini` 均为 1210 键（差集 = 0，4 个已裁模块段 = 0），双工程编译 0 Error / 0 Warning，54 个提交文件 100% UTF-8 BOM 合规，零脏文件混入。

以下 **3 项非阻断 P2 尾账**不退回 M3.1，直接并入 Batch 2 一并清零。

---

## 1. Batch 2（M3.2）｜测试超时治理 + M3.1 P2 尾账收口 + 全量双阶段门禁

1. **测试超时治理（`docs/debt.md` 挂账清零）**：
   - 修复 `Tests/TestSyncthingManagement.pas` 中真实 syncthing REST 就绪与停机无超时等待问题，加明确测试超时边界或划归独立类别（**严禁删弱断言**）；遵守「只使用一个 syncthing 实例」约束，确保测试结束零孤儿 `syncthing.exe` 进程。
   - 审视同族集成测试等待模式，更新 [`docs/debt.md`](debt.md) 关闭 `TestSyncthingManagement` 对应挂账。
2. **顺带收口 M3.1 的 3 项非阻断 P2**：
   - 清理 `langs/en-US.ini` 残留的 5 个同段重复键（`CloudTask.ProviderOneDrive`、`CloudTask.ProviderBaiduPan`、`Main.UI.CloudTasksTitle`、`Main.UI.CloudTaskListLoading`、`Main.UI.NoCloudTasksHint`），复核 `zh-CN.ini`/`en-US.ini` 仍 100% 键对称且 `dups=0`；
   - 核验并将已对齐 `HiDeepStory→History` 的 `langs/import_i18n.sql` 纳入本次提交（避免数据库导入源长期漂在工作区未提交）；
   - 核查 M3.1 自报的 `zh-CN.ini` 中 100 处英文值：明显属于界面中文未译文案的补译为中文（专有技术名词如 `Syncthing`/`S3`/`MinIO` 保留）；
   - 更新 [`docs/WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md)：将状态表 WP01–WP04 更新为已通过（r3 批次）并修正 M3.1 条目中 5 处日志相对路径为 `../.tmp/wo-v2-ga/m3/...`。
3. **一次性全量双阶段门禁 + 独立提交**：
   - 运行完整 `run_tests.bat`（Fast + AgentIPC 双阶段，含 `TestBareResourceKeyLeak` 与治理后的 `TestSyncthingManagement`，0 Failed / 0 Errored + 两阶段 `av_crash_log` 完整性对账一致，确认无残留 syncthing 进程），原始输出存档 `.tmp/wo-v2-ga/m3/m3.2-tests.log`；
   - 运行 `scripts/i18n_audit.ps1` 存档 `.tmp/wo-v2-ga/m3/m3.2-i18n-audit.log`；
   - 核对 `git diff --cached --name-only` 后独立提交 **Commit M3.2**。

---

## 2. Batch 3（M3.3）｜v2.0.0.0 版本与双形态打包工程化

1. **版本 `2.0.0.0` 与便携包脚本升级**：
   - 同步 `DeepSync.dproj`、`DeepSync.Agent.dproj` 版本信息（`FileVersion` / `ProductVersion`）与 `scripts/package.ps1` 默认版本至 `2.0.0.0`；
   - 移除 `scripts/package.ps1` 中过期的 `friend-test-20260409` 回退路径；
   - 保持严格白名单（仅 `DeepSync.exe`、`DeepSync.Agent.exe`、`sk4d.dll`、`syncthing\syncthing.exe`、`langs\*.ini`、服务安装/卸载脚本与便携说明）、强制 PE `.debug` 节缺失校验与敏感文件（`.db`/`.lic`/`root.txt`）禁夹带扫描，输出 `dist\DeepSync-2.0.0.0-win64-portable.zip`。
2. **企业静默安装脚本（Inno Setup）**：
   - 新增 `scripts\installer\DeepSync-v2.iss`（完工报告写明 Gate 0 三行准入）：支持标准向导安装、`/VERYSILENT` 企业静默部署、可选安装 Windows 服务及干净卸载；
   - 检测本机是否安装 `ISCC.exe`：若存在则真实编译产出安装程序并存档日志与 SHA-256；若不存在则如实记录并做静态语法/文件引用路径核验（严禁编造编译通过）。
3. **废弃脚本与资产处置**：
   - 全仓检索确认无引用后清理过时旧打包脚本（如存在）；按总工单 §3 M3.2 处置 `html\assets\` 废弃屏享/快传 SVG（或在完工报告明确留待官网单独立项）。
4. **Release 重建与全量门禁存证 + 独立提交**：
   - 确认 `DeepSync.dpr` 与 `HEAD` 一致（0 诊断脚手架），执行：
     - `build_all.bat Release Win64`（0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`）→ `.tmp/wo-v2-ga/m3/m3.3-release.log`
     - `run_tests.bat`（Fast + AgentIPC 双阶段全绿 + `av_crash_log` 对账一致）→ `.tmp/wo-v2-ga/m3/m3.3-tests.log`
     - `scripts/i18n_audit.ps1`（20 包 `OK`，`EXITCODE=0`）→ `.tmp/wo-v2-ga/m3/m3.3-i18n-audit.log`
     - `scripts/package.ps1`（PE `.debug` 缺失校验 + 白名单 + 敏感文件零命中）→ `.tmp/wo-v2-ga/m3/m3.3-package.log`
     - 二进制无诊断标记审计 → `.tmp/wo-v2-ga/m3/m3.3-bin-audit.log`
     - 四运行文件 + 便携包（及安装包若有）SHA-256 → `.tmp/wo-v2-ga/m3/m3.3-hashes.log`
   - 更新 [`docs/WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md) WP05 状态，并归档未入库的 2026-12-04/05 派单与报告文档；核对 `git diff --cached --name-only` 后独立提交 **Commit M3.3**。

---

## 3. 交付与硬性禁令

- **交付物**：提交完工报告 `docs/WO-20261204-DeepSync-GA-M3-WP05-开发甲-完工报告.md`（含 Gate 0 三行准入、M3.1/M3.2/M3.3 三个 commit hash、全部原始日志路径、便携包/安装脚本产物与 SHA-256），回报主控进入 WP05 终审。
- **硬性禁令**：
  - 每次提交严禁混入工作区历史脏文件（`Tests/DeepSync.Scan.dpr`、`Tests/uScanCli.pas`、`Tests/TestScanCli.pas`、`Tests/build_scan*.bat`、`Tests/spw_gates/*`、`bugfix.md`、`docs/CHANGELOG.md` 等）；
  - `.pas`/`.dpr`/`.inc`/`.ps1`/`langs/*.ini` 一律 UTF-8 with BOM，`.bat` 纯 ASCII 无 BOM；
  - 本单完成后**不清理 `.tmp/wo-v2-ga/`、不关闭总工单、不宣告封版、不自动对外发布**（WP05 过审后进入 WP06 干净环境双形态 GA 终验与最终卫生收官）。
