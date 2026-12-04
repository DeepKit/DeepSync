# WO-20261204-DeepSync-GA-M3-WP05-B1-REWORK｜M3.1（Batch 1）审核退回重修与三项裁决（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261204-DeepSync-GA-M3-WP05-B1-REWORK` |
| **签发日期** | 2026-12-04（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙） |
| **签发人** | 主控 AI |
| **审核结论** | **退回重修（REJECTED）**；暂不批准 Commit M3.1，清零以下 4 项 P0 后复审 |
| **关联工单** | [`WO-20261204-DeepSync-GA-M3-WP05-开发甲.md`](WO-20261204-DeepSync-GA-M3-WP05-开发甲.md)、[`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) §3 |

---

## 1. 主控审核检出缺陷（4 项 P0，必须全部清零）

### P0-1：回归测试 `TestBareResourceKeyLeak` 未注册 Fixture，实际执行了 0 条用例（假绿）
- **证据**：`.tmp/wo-v2-ga/m3/barekey-run.log` L11–16 为 `Tests Found : 0 / Tests Passed : 0`；`Tests/TestBareResourceKeyLeak.pas` 末尾缺少 `initialization TDUnitX.RegisterTestFixture(TTestBareResourceKeyLeak);`。
- **实际隐藏失败**：`src/forms/uMainForm.pas` 仍有 15 处、`src/core/uTrayIcon.pas` 仍有 1 处裸 `T('...')` / `TFmt('...')`，两者均在 `USER_VISIBLE_UNITS` 中；一旦真正执行 `Test_UserVisibleUnits_HaveNoBareResourceKeyCalls` 必红。

### P0-2：`scripts/i18n_audit.ps1` 未扫描 `Tr(` / `TrFmt(`，迁移后产生审计盲区
- **证据**：`scripts/i18n_audit.ps1:149` 仅匹配 `TFmt\('...'` 与 `T\('...'`，不匹配 `Tr\('...'` / `TrFmt\('...'`。所有改走门面的键均已脱离审计脚本覆盖，导致 20 包 `missing=0` 存在盲区。

### P0-3：门面未彻底唯一——`src/forms/uSettingsForm.pas:257` 留有漏网私有 `Tr` 副本
- **证据**：`src/forms/uSettingsForm.pas:257-262` 定义了 `function Tr(const Key, Fallback: string): string;`；`TestBareResourceKeyLeak.pas:214` 的 `DEF_PATTERN` 写死 `const AKey` 导致漏检。

### P0-4：已裁模块废弃词条未清理，中英键集仍未对称
- **证据**：`langs/zh-CN.ini`（1461 键）与 `langs/en-US.ini`（1524 键）仍完整保留 `[QuickShare]`、`[ScreenShare]`、`[AntiTamper]`、`[RemoteProxy]` 等已裁模块词条（与总工单 §3 M3.1 #1 及 WP05 Batch 1 #2 明确要求相反），且中英键集差 63 键未对称。

---

## 2. 主控对开发甲三项请示的裁决

1. **18 个派生包补齐的 54 键使用英文兜底**：**批准**作为 v2.0.0.0 GA M3.1 基线（GA 保障中英双语零残缺、全部 20 包 `missing=0` 且无裸键；后续非中英真实本地化单独立项）。
2. **`src/core/uI18nText.pas` 项目内门面定位**：**批准**，不改兄弟仓库 `DeepBase`；但须补三处收口：① 判空改为 `(Trim(Result) = '') or SameText(Result, AKey)`；② 删除 L17–19 无用 `{$DEFINE I18NTEXT_WINDOWS}`；③ 删除 `uSettingsForm.pas:257` 私有副本并统一改用 `uI18nText`。
3. **`scripts/i18n_audit.ps1` 排除 `out\symtest\linkj` 报错噪音**：**提前至本轮 M3.1 一并修复**（连同 P0-2 扩展扫描 `Tr(`/`TrFmt(`），不要拖到 Batch 3。

---

## 3. 重修执行要求（逐项闭环）

1. **修复测试注册与真实红→绿**：
   - 在 `Tests/TestBareResourceKeyLeak.pas` 末尾补 `initialization TDUnitX.RegisterTestFixture(TTestBareResourceKeyLeak);`；
   - 将 `DEF_PATTERN` 收严为 `^\s*function\s+Tr(?:Fmt)?\s*\(`（任意参数名均命中）；
   - 将 `src/forms/uSettingsForm.pas` 加入 `USER_VISIBLE_UNITS` 或按范围收口 `uMainForm.pas`（15 处）与 `uTrayIcon.pas`（1 处）剩余裸 `T`/`TFmt` 调用，消除全部告警；
   - 真实执行 `DeepSyncTests.exe` 跑通 `TTestBareResourceKeyLeak`，确认 **`Tests Found : 8 / Tests Passed : 8 / 0 Failed / 0 Errored`**（严禁再交 `0 found`），原始输出存档 `.tmp/wo-v2-ga/m3/m3.1-barekey-run-r2.log`。
2. **修复 `uI18nText.pas` 与 `uSettingsForm.pas`**：
   - 按 §2 裁决 2 更新 `uI18nText.pas` 并删去 `uSettingsForm.pas:257-262` 私有 `Tr` 副本改走 `uI18nText`；
   - 确认 `build_all.bat Release Win64` 同时成功编译 **`DeepSync.dproj` 与 `DeepSync.Agent.dproj`**（0 Error / 0 新增 `W*` 警告），原始输出存档 `.tmp/wo-v2-ga/m3/m3.1-build-r2.log`；测试工程编译存档 `.tmp/wo-v2-ga/m3/m3.1-testbuild-r2.log`。
3. **升级 `scripts/i18n_audit.ps1` 并真正清扫已裁模块与中英对称**：
   - 扩展 `scripts/i18n_audit.ps1:149` 同时提取 `T(` / `TFmt(` / `Tr(` / `TrFmt(` 键；`Get-SourceFiles` 排除 `out\`、`.tmp\` 并防御悬空路径；
   - 清理 `langs/zh-CN.ini` 与 `langs/en-US.ini` 中已裁模块（`ScreenShare`/`QuickShare`/`RemoteProxy`/`Viewer`/`AntiTamper`/4 个消费云盘）且源码零引用的废弃段/键，顺手清掉 `en-US.ini` 5 个同段重复键，同步保持 `zh-CN.ini` 与 `en-US.ini` 键集合对称（差集 = 0）；
   - 重跑 `scripts/i18n_audit.ps1`（0 路径报错、20 包全部 `missing=0` `empty=0`、`EXITCODE=0`），原始输出存档 `.tmp/wo-v2-ga/m3/m3.1-i18n-audit-r2.log`。
4. **补齐 Batch 1 台账收尾与受控提交**：
   - 更新 [`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md) 中 WP01–04 通过状态与 r3 证据索引；
   - 全改动 `.pas`/`.dpr`/`.ps1`/`langs/*.ini` 校验 UTF-8 BOM 合规；
   - **全部自验绿灯后**：按 `AGENTS.md` 连续执行纪律，仅暂存 M3.1 受控文件（`src/`、`Tests/TestBareResourceKeyLeak.pas`、`Tests/DeepSyncTests.dpr`、`scripts/i18n_audit.ps1`、`langs/`、`docs/WO-20261202-DeepSync-GA-CLOSEOUT.md` 及 2026-12-04 派单/报告文档）执行独立原子提交 **Commit M3.1**（严禁混入 Scan CLI / SPW / `bugfix.md` / `docs/CHANGELOG.md` 等脏文件），随后**不要等停、可直接推进或回报主控复审 M3.1**（若需先经主控复审再开 M3.2，提交后即回报 commit hash 与 r2 证据路径）。

---

## 4. 硬性禁令

- 本轮仍不关闭总工单、不宣告封版、不改 DeepBase 仓库、不混入任何历史脏文件。
- `TestSyncthingManagement` 全量门禁仍按原计划留待 **Batch 2（M3.2）** 治理完超时后一次性执行 `run_tests.bat`。
