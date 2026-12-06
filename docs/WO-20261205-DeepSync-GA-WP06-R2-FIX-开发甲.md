# WO-20261205-DeepSync-GA-WP06-R2-FIX｜WP06 终审退回：修复授权窗体 P0 崩溃并重打终验便携包（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261205-DeepSync-GA-WP06-R2-FIX` |
| **签发日期** | 2026-12-05（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙；按连续执行纪律直接修完重打复验并回报终审） |
| **签发人** | 主控 AI |
| **终审结论** | **退回重修（REJECTED，阻断封版）**；`232D1628…` 便携包作废，清零以下 1 项 P0 + 2 项 P1 后重打便携包并完成 WP06 r2 端到端终验 |
| **关联工单** | [`WO-20261205-DeepSync-GA-WP06-终验-开发甲.md`](WO-20261205-DeepSync-GA-WP06-终验-开发甲.md)、[`WO-20261128-DeepSync-V2-GA-M3-终验报告.md`](WO-20261128-DeepSync-V2-GA-M3-终验报告.md) |

---

## 1. 主控深度复审检出缺陷（阻断封版）

### P0-1（致命）：`src/forms/uUpgradeForm.fmx:6` 缺单引号，致授权/14 天试用弹窗 100% 崩溃无法打开
- **证据（源码 + 已编译二进制字节级实证）**：
  - `src/forms/uUpgradeForm.fmx:6` 为 `Caption = Upgrade`（缺少单引号，系 M2 提交 `4812ad3d` 改英文时误漏）。
  - 主控扫描 `bin\DeepSync.exe` 偏移 `38752088` 处嵌入的 `TPF0 TUpgradeForm` 资源字节：`b'...\x07Caption\x07\x07Upgrade...'` —— `Caption` 值类型被编为 `\x07`（`vaIdent`），而非字符串。
  - 运行时任何用户点击主窗体「免费版」（`LblSelfStatus`）调用 `TUpgradeForm.Create(nil)`，`TReader` 读取 `Caption` 必抛 **`EReadError: Invalid property value`**，被 `uMainForm.pas:8121` `HandleSelfStatusClick` 静默捕获弹 Toast，导致商业授权、离线 `.lic` 导入与 14 天离线试用窗体**对真实人类用户 100% 不可打开**。
- **纠偏**：`gui-main.png` 与 `uMainForm.fmx` 均证实 `LblSelfStatus` 是 `HeaderRect` 的子控件且视觉完全无遮挡；前轮报告所称「被 `HeaderRect`/`LayoutTopBar` 遮挡导致打不中」系误判，真实根因是上述 `.fmx` 资源语法错误导致窗体构造崩溃。

### P1-1：`src/forms/uUpgradeForm.pas` 两处 M2/M3 漏网尾病
1. `src/forms/uUpgradeForm.pas:546, 551`：`T(FeatureKeys[Feature])` 动态变量传参绕过静态正则，须改为 `Tr(FeatureKeys[Feature], FeatureDefaults[Feature])`（配清晰中文兜底数组，严禁裸键外泄）。
2. `src/forms/uUpgradeForm.pas:416, 572` 及 `langs/*.ini`（`[Upgrade]` `UnlockHint`）+ `langs/import_i18n.sql`：仍残留主工单 M2.2 明确要求移除的「关注微信公众号获取解锁码」旧文案，须统一改为中性授权引导文案（如中文「输入授权解锁码，或导入离线许可证文件（.lic）」、英文 `Enter your unlock code or import an offline license file (.lic)`；**保留** `PaymentHint` 扫码支付文案不动）。

### P1-2：正式版运行时版本号残留 `1.1.1-dev`
- `src/agents/uAgentHost.pas:891`：`Result.AddPair('version', '1.1.1-dev');` → 统一改为 `'2.0.0.0'`（或读可执行文件版本）；
- `src/core/uSentryClient.pas:550`：`Config.Release := '1.1.1-dev';` → 统一改为 `'2.0.0.0'`（回退值与 v2.0.0.0 对齐，消除 `sys.get-info` 在 2.0.0.0 正式版回报 `1.1.1-dev` 的不一致）。

---

## 2. 执行步骤（先测后修 → 重打便携包 → WP06 r2 全链路实测）

### 步骤 1：TDD 补构造回归单测并修复 P0-1 + P1-1 + P1-2
1. 先新增回归单测（可落入既有测试单元如 `Tests/TestCompatibility.pas` 或合适测试单元，避免无必要新文件）：
   - 构造 `TUpgradeForm.Create(nil)` 并断言不抛 `EReadError`、关键控件已创建且无裸键泄漏（**先红后绿**：修 `.fmx` 前应先复现 `EReadError`，原始输出存档 `.tmp/wo-v2-ga/wp06-r2/tdd-red.log`）；
   - 静态扫描 `src/**/*.fmx` 校验 `Caption`/`Text`/`Hint` 不存在未加引号标识符（防同类 `.fmx` 损坏复发）。
2. 修复：
   - `src/forms/uUpgradeForm.fmx:6`：`Caption = Upgrade` → `Caption = 'Upgrade'`（确认 UTF-8 with BOM）；
   - `src/forms/uUpgradeForm.pas`：按 P1-1 改用 `Tr` 并移除「关注微信公众号」旧文案，同步更新 `langs/*.ini` 与 `langs/import_i18n.sql`；
   - `src/agents/uAgentHost.pas:891` 与 `src/core/uSentryClient.pas:550`：按 P1-2 升级为 `'2.0.0.0'`。
3. 核验 `src/forms/uUpgradeForm.pas` + `.fmx` 成对、全部改动文件 UTF-8 with BOM 合规，独立原子提交 **Commit WP06-Fix**（严禁混入 Scan CLI / SPW / `bugfix.md` / `docs/CHANGELOG.md`）。

### 步骤 2：重建 Release Win64 + 全量门禁 + 重新打包便携包
1. 执行 `build_all.bat Release Win64`（确认 `DeepSync.dpr` 与 `HEAD` 一致、0 Error / 0 新增 `W*` 警告 / 0 `W1057`/`W1058`）→ `.tmp/wo-v2-ga/wp06-r2/release-build.log`。
2. 执行 `run_tests.bat`（Fast + AgentIPC 双阶段 0 Failed / 0 Errored + 两阶段 `av_crash_log` 对账一致）→ `.tmp/wo-v2-ga/wp06-r2/full-tests.log`。
3. 执行 `scripts/i18n_audit.ps1`（20 包 `OK missing=0 empty=0`，`EXITCODE=0`）→ `.tmp/wo-v2-ga/wp06-r2/i18n-audit.log`。
4. 执行 `scripts/package.ps1`（PE `.debug` 缺失、白名单 7 项 + 20 语言包、0 敏感文件、版本号 `2.0.0.0`）产出新便携包 `dist\DeepSync-2.0.0.0-win64-portable.zip` → `.tmp/wo-v2-ga/wp06-r2/package.log`；核验二进制无诊断污染且 `TPF0 TUpgradeForm` 中 `Caption` 已为字符串（非 `vaIdent`）→ `.tmp/wo-v2-ga/wp06-r2/bin-audit.log`。

### 步骤 3：新便携包干净目录 WP06 r2 全链路实测（**必须真实跑通 GUI 试用 + Air-Gap + CSV 导出**）
在新隔离目录 `.tmp/wo-v2-ga/wp06-r2/portable-clean/` 解压新便携包，完整复跑并存档至 `.tmp/wo-v2-ga/wp06-r2/`：
1. 冷启动与数据隔离（版本 `2.0.0.0`，`sys.get-info.version` 亦为 `2.0.0.0`，0 裸键，0 AV，未触碰 `%APPDATA%` 与用户自建 syncthing）；
2. 真实本地同步（多文件双端 SHA-256 一致，历史窗体可见记录）；
3. **重点闭环（消除前轮全部 ⚠️）**：
   - 在主窗体真实点击 `LblSelfStatus`（「免费版」）→ **真实弹出 `TUpgradeForm`**（`PrintWindow` 截图存档 `gui-upgrade.png`，确认无微信旧文案、无裸键）；
   - 在 `TUpgradeForm` 点击「开启 14 天纯离线内网试用」→ 验证试用生效且 Air-Gapped 模式可开启、配置落盘合规；
   - 在历史窗体真实触发「导出」生成 UTF-8 BOM CSV 文件（确认 BOM `EF BB BF`、包含本次同步记录、磁盘文件实存）；
   - （配置加密导出 + `.lic` 验签/篡改 fail-closed 保留定向单测或同窗实测佐证，严禁使用真实客户许可证/密钥）；
4. 干净退出：本目录零残留进程、AV = 0、4 个运行文件前后 SHA-256 零改写、用户自建 syncthing 未动；
5. 更新 `.tmp/wo-v2-ga/wp06-r2/release-hashes.log` 与 [`docs/WO-20261128-DeepSync-V2-GA-M3-终验报告.md`](WO-20261128-DeepSync-V2-GA-M3-终验报告.md)（纠偏“遮挡”误判、替换为新包哈希与 `wp06-r2/` 全绿证据，所有项不再有 ⚠️），独立提交文档更新并回报主控进行最终签核封版。

---

## 3. 硬性禁令

- 本轮**无需重跑**管理员 180s Air-Gap 抓包（代码改动不涉及网络/Syncthing/管道/服务），不得触碰用户自建 `D:\Programs\Syncthing` 实例。
- 不得自行关闭 `WO-20261202-DeepSync-GA-CLOSEOUT.md`、不得宣告封版、不得 `git push`、不得清理 `.tmp/wo-v2-ga/`、不得混入 Scan CLI / SPW / `bugfix.md` / `docs/CHANGELOG.md` 等既有脏文件。
