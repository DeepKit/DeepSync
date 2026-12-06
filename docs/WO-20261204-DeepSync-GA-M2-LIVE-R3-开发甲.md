# WO-20261204-DeepSync-GA-M2-LIVE-R3｜M2 r3 冻结候选三项实测执行单（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261204-DeepSync-GA-M2-LIVE-R3` |
| **签发日期** | 2026-12-04（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙；须在 **elevated 管理员会话** 中执行） |
| **签发人** | 主控 AI |
| **前置签核** | `5ef1376` 与 **WP01 r3 候选基线复审通过（APPROVED）**；`E3049855…`/`A9CCBE4B…` 批次已作废 |
| **执行门槛（Human Gate）** | **必须获得机主明确批准的管理员离屏时段（约 10 分钟，北京时区）与三项实测授权后方可启动**；未获授权前严禁操作桌面、抓包或变更服务 |
| **口径事实源（SSOT）** | [`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md)、[`GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md`](GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md)（执行步骤与退出码口径不复述，以事实源为准） |

---

## 1. 锁定候选基线（r3，唯一允许使用批次）

开跑前必须逐项核对 `D:\_Progs\02Business\DeepSync\bin` 与 `.tmp/wo-v2-ga/m2/closeout-hashes.log` 完全一致；任一不符立即中止并回报，严禁重建或覆盖：

- `DeepSync.exe` = `B516CD71DB3FA7D2A4CD4C9E6078955C2D95C0D33AE1A4CC71528EB00BF306F5`
- `DeepSync.Agent.exe` = `97B573732B3BA712900194B48A8A94D49148CA2425FB8C8C81B2239BC1A4C4C4`
- `sk4d.dll` = `50ED76EBE31F07047EA2E03EEA66927CF870C7A8B6DE2B3CF215200E3F8453BE`
- `syncthing.exe` = `CD9AEA20AFDA2B9BDBA5AFF2E6AC964ED5C2E741ED4CEB48AD9E1BE096CA7891`

---

## 2. r3 批次增量要求（叠加于交接提示词）

1. **证据目录独立隔离（防旧批次串批）**：本轮所有原始输出统一归档到 `.tmp/wo-v2-ga/m2/live-r3/`（子目录 `airgap/`、`history-ui/`、`service/` 及 `00-preflight.log`、`SUMMARY.md`），不得覆写 2026-12-03 旧批次 `.tmp/wo-v2-ga/m2/live/`。
2. **WP02（Air-Gap）**：按 [`GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md`](GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md) 步骤 1 完成 30s 格式预检（`format_probe_hit=True`）+ 180s 正式抓包（退出码 `0`、`NO_PUBLIC_EGRESS`、同窗真实文件同步双端哈希证明 `sync-proof.json`）；测试配置强制 `autoUpgradeIntervalH=0`，防止 `syncthing.exe` 自升级改写候选哈希。
3. **WP03-a（主窗体历史 UI，重点验证 r3 修复）**：从冻结 `DeepSync.exe` 主窗体真实点击「同步历史」，必须确认不再出现 `Failed to load history`、真实弹出历史窗体并展示可见测试记录（>=27 条或超过 4096B 的响应场景最佳），留存截图、控件/结果日志及 `agent-runtime.log` 片段到 `live-r3/history-ui/`。
4. **WP03-b（独立服务全生命周期）**：使用独立服务名 `DeepSyncAgentGATest` 与冻结 `DeepSync.Agent.exe` 完成安装 → `Running`（记录 PID 与可执行路径）→ 停止 → 卸载 → `Get-Service` 与 `sc query` 双验无残留，留存快照到 `live-r3/service/`；严禁触碰既有 `DeepSyncAgent`。
5. **收尾复核哈希**：三项结束后再做一次四产物 SHA-256 只读复核写入 `live-r3/04-postcheck-hashes.log`，证明验收窗内未被自升级或外部动作改写。

---

## 3. 交付与边界

- **交付物**：`.tmp/wo-v2-ga/m2/live-r3/SUMMARY.md`（逐项退出码、关键判定、证据文件绝对路径、四产物前后哈希校验、权限核验、任何未清问题）并回报主控进入 **WP04 M2 复审**。
- **硬性禁令**：不改代码、不改脚本、不重建产物、不 `git commit`、不修改总工单状态、不代签关闭 M2、不启动 M3、不封版。
- **附注**：历史派单文件 `docs/WO-20261204-DeepSync-GA-WP03A-REWORK-开发甲.md` 与本单暂不提交，统一待 WP04 复审定案时随 M2 收口文档归档。
