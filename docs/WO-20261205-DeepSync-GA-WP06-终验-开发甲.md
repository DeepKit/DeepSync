# WO-20261205-DeepSync-GA-WP06｜DeepSync v2.0.0.0 GA 终验执行单（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261205-DeepSync-GA-WP06` |
| **签发日期** | 2026-12-05（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙） |
| **签发人** | 主控 AI |
| **前置签核** | **WP05（M3.1 `3b6d04b` / M3.2 `7cc75ad` / M3.3 `a944ef4` / 报告与固定目录改造 `9d133fc`..`ea25e82`）独立复审通过（APPROVED）** |
| **机主裁定（2026-12-05）** | **仅交付绿色便携解压版**（`dist\DeepSync-2.0.0.0-win64-portable.zip`，直接解压即用），**不需要安装包**；Part B 正式取消，不安装 Inno Setup、不编译 `setup.exe` |
| **口径事实源（SSOT）** | [`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md)（WP06）、[`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) §3 M3.3 / 终审门槛 |

---

## 0. WP05 复审锚点（锁定待验产物）

主控已独立复核全部 M3 产物与日志，确认达标：
- 版本与二进制：`bin\DeepSync.exe`（`CB842169…`）与 `bin\DeepSync.Agent.exe`（`52FA74DF…`）均为 `FileVersion=2.0.0.0 / ProductVersion=2.0.0.0`，无 PE `.debug` 节、无诊断脚手架；
- 便携包：`dist\DeepSync-2.0.0.0-win64-portable.zip`（46,648,324B，SHA-256 `232D1628494F29A40D4DCEE7077CF57D38DB2C3CFCAADA868615D91543746491`），27 项全在白名单，0 敏感文件；
- 双语与测试：`zh-CN.ini` / `en-US.ini` 1210 键完全对称且 `dups=0`；固定目录复用下双阶段全量门禁连续两轮通过（Fast `406/406` + AgentIPC `9/9`，两阶段 `av_crash_log` 对账一致）；
- 提交干净度：`3b6d04b..ea25e82` 25 个文件零禁列脏文件混入。

---

## 1. Part A｜便携版干净环境端到端终验（**立即可执行，无需等待**）

在仓库外或 `.tmp\wo-v2-ga\wp06\portable-clean\` 建全新干净目录，从 `dist\DeepSync-2.0.0.0-win64-portable.zip`（先核验 SHA-256 = `232D1628…`）解压并逐项实测，全部原始输出存档 `.tmp/wo-v2-ga/wp06/`：

1. **冷启动与初始化**：首次启动便携包 `DeepSync.exe` / `DeepSync.Agent.exe`（隔离数据目录，严禁触碰仓库内或既有用户数据与 `D:\Programs\Syncthing` 用户自建进程），确认自动建库无异常、无裸资源键外泄、版本号显示 `2.0.0.0`。
2. **核心同步链路**：创建隔离本地同步任务完成真实文件同步（源/目双端 SHA-256 核对一致）；验证 Air-Gapped 模式可开启且配置落盘合规（`globalAnnounceEnabled=false`、`autoUpgradeIntervalH=0` 等）。
3. **离线授权与导出**：验证离线试用 / 测试密钥 `.lic` 验签流程（**严禁使用真实客户许可证/密钥**）；验证配置加密导出（确认导出文件零明文密钥）与同步审计日志 UTF-8 BOM CSV 导出（可打开、含 BOM、防公式注入转义）。
4. **干净退出与零残留**：关闭便携包 GUI 与 Agent，核对本验收目录进程零残留、无崩溃日志（AV = 0）；复核解压目录内 4 个运行文件 SHA-256 未被改写。

原始日志存档：`.tmp/wo-v2-ga/wp06/portable-e2e.log`、`.tmp/wo-v2-ga/wp06/portable-postcheck.log`。

---

## 2. Part B｜安装版终验（**已按机主裁定取消**）

- 机主 2026-12-05 明确裁定：全部工具软件采用绿色解压即用形态，**不需要安装包**。
- 本轮不安装 Inno Setup 6、不编译 `setup.exe`、不改动已过审的便携包 `232D1628…`；`scripts\installer\` 保持原样不进入发布包。

---

## 3. Part C｜最终对账、回滚方案与终验报告

1. 汇总最终发布产物（`dist\DeepSync-2.0.0.0-win64-portable.zip` 及其包内 4 个运行文件）的文件名、字节数、版本号、SHA-256 至 `.tmp/wo-v2-ga/wp06/release-hashes.log`；
2. 撰写可执行的**回滚办法**（含解压目录切换回退、用户数据保留边界、如启用过 Windows 服务时的停服/卸载回退命令）；
3. 交付总终验报告 `docs/WO-20261128-DeepSync-V2-GA-M3-终验报告.md`（注明机主裁定仅发便携绿色版免安装包，按主工单 §3 终审验收标准逐项勾选并指向原始证据），回报主控进行最终签核与封版。

---

## 4. 硬性禁令

- 本单完成后**不得自行把 `WO-20261202-DeepSync-GA-CLOSEOUT.md` 改为 `CLOSED`**、**不得宣告封版**、**不得 `git push` 或对外发布**——须主控完成 WP06 签核后统一封版并按 `.tmp/` 纪律清理 `.tmp/wo-v2-ga/` 与历史过期临时目录（如 `wo013c/` 等）。
- 严禁触碰机主自建 `D:\Programs\Syncthing` 实例及工作区既有的 Scan CLI / SPW / `bugfix.md` / `docs/CHANGELOG.md` 脏文件。
