# M2 离屏实测交接提示词（交给另一 AI 执行）

用途：在**管理员会话**中，用冻结候选产物完成收口工单 WP02–03 三项实测，为 WP04 复审提供原始证据。
事实源：`docs/WO-20261202-DeepSync-GA-CLOSEOUT.md`（口径）、`docs/WO-20261128-DeepSync-V2-GA-M2-完工报告.md` §6/§9（脚本与证据规格）。本文件只是一份交接提示词，不复制口径；有冲突以工单为准。

---

## 复制以下全部内容作为提示词

```
你现在在 DeepSync 仓库 D:\_Progs\02Business\DeepSync 执行 M2 正式版收口的三项实测。严格遵守以下约束，不得自行发挥、不得改代码、不得改冻结产物、不得代签人工结论。

【最高优先级边界】
1. 本会话必须是管理员（elevated）。第一步核验 IsElevated；若为 False，立即停止并报告，不得抓包/装服务/操作 GUI，也不要尝试提权绕过。核验方式：
   $id=[Security.Principal.WindowsIdentity]::GetCurrent(); $p=New-Object Security.Principal.WindowsPrincipal($id); $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
   并以 `net session` 交叉验证（管理员成功、非管理员拒绝访问）。
2. 只用 D:\_Progs\02Business\DeepSync\bin 下这批冻结产物，不得重新构建、不得覆盖、不得用旧产物。四产物 SHA-256 必须与 .tmp/wo-v2-ga/m2/closeout-hashes.log 逐一匹配，先校验再动手：
   DeepSync.exe = B516CD71DB3FA7D2A4CD4C9E6078955C2D95C0D33AE1A4CC71528EB00BF306F5
   DeepSync.Agent.exe = 97B573732B3BA712900194B48A8A94D49148CA2425FB8C8C81B2239BC1A4C4C4
   sk4d.dll = 50ED76EBE31F07047EA2E03EEA66927CF870C7A8B6DE2B3CF215200E3F8453BE
   syncthing.exe = CD9AEA20AFDA2B9BDBA5AFF2E6AC964ED5C2E741ED4CEB48AD9E1BE096CA7891
   任一不符 → 停止报告，不得继续。
3. 不覆盖既有服务、不终止他人会话、不碰真实客户许可证/支付/密钥/审计数据。测试服务必须用独立名字 DeepSyncAgentGATest，独立于默认 DeepSyncAgent。
4. 不改任何源码、脚本、配置；不 git commit；不关闭 M2、不启动 M3、不封版——这些是机主/主控的决定。
5. 原始输出（stdout/stderr、退出码、判定摘要、证明 JSON）必须逐项存档到 .tmp/wo-v2-ga/m2/live/ 下，禁止只自报 PASS。证据不足就如实写 INSUFFICIENT，不得把空抓包/私网单次发包/无同步证明当成零外联。
6. 全部命令经 PowerShell 执行；不要从 Bash 调 cmd.exe（会被安全策略拦截）。

【执行顺序与验收标准】

■ 步骤 0 前置只读核查（全部通过才继续，任一失败即停）
- IsElevated=True 且 net session 成功。
- 无在用抓包会话/过滤器：netsh trace show capture / pktmon 相关会话为空，无 Wireshark/dumpcap/tshark 进程在跑。
- 无同名服务：Get-Service -Name DeepSyncAgentGATest 为空；确认不会覆盖 DeepSyncAgent。
- 四产物哈希匹配（见边界 2）。
- 把每项结果写入 .tmp/wo-v2-ga/m2/live/00-preflight.log。

■ 步骤 1（WP02）Air-Gap 格式预检 + 180 秒抓包
脚本：scripts/airgap-egress-monitor.ps1。完整参数说明见脚本头部注释，先读它再跑。
1) 30 秒格式预检（-FormatProbe）：用真实 ETL 做双向不变式校验，确认解析器方向/目的地址解析正确。预检必须命中（format_probe_hit=True）；未命中判 INSUFFICIENT_EVIDENCE，不得继续正式抓包。
2) 180 秒正式抓包（-DurationSeconds 180）：抓包窗口内必须有一次真实文件同步，并产出同步证明 JSON（-SyncEvidence），字段：source_path、target_path、source_sha256、target_sha256、size_bytes、started_at、completed_at（ISO 8601）。两端文件在分析时会被重新计算 SHA-256 复核、且传输时间必须落在窗口内，否则判 INSUFFICIENT_EVIDENCE。
3) ScopeRoot 给被测产品运行根 D:\_Progs\02Business\DeepSync\bin，让判定只覆盖该目录下进程的外联，其余流量按归属记入 out_of_scope 文件而非丢弃。
4) 退出码语义：0=NO_PUBLIC_EGRESS 且证据充分；1=参数/工具错误；2=PUBLIC_EGRESS_FOUND；3=INSUFFICIENT_EVIDENCE。只有 0 才算通过；2 或 3 都算不通过并保留证据。
5) 被测进程路径、时间窗、范围内外流量、同窗双端哈希全部归档到 .tmp/wo-v2-ga/m2/live/airgap/。禁止在证据不足时记零外联。

■ 步骤 2（WP03-a）主窗体打开历史并显示测试记录
- 用这批冻结的 DeepSync.exe 从主窗体真实点击「历史」入口，确认弹出历史窗体并展示至少一条可见测试记录（若库内无记录，先按产品正常方式制造一条隔离测试数据，不要用真实客户数据）。
- 截图或录屏 + 关键控件文本作为证据，归档 .tmp/wo-v2-ga/m2/live/history-ui/。UI 只经 Agent IPC 读历史，不直查 SyncLocal.db。
- 打不开、无记录、报错都如实记录为未通过。

■ 步骤 3（WP03-b）独立测试服务安装→RUNNING→停止→卸载，确认无残留
- 安装：powershell -File scripts\install-agent-service.ps1 -ServiceName DeepSyncAgentGATest -AgentPath 'D:\_Progs\02Business\DeepSync\bin\DeepSync.Agent.exe' -StartAfterInstall -TimeoutSec 45
- 校验 Get-Service DeepSyncAgentGATest 状态为 Running，记录 PID 与可执行路径指向上述 AgentPath。
- 停止：powershell -File scripts\uninstall-agent-service.ps1 -ServiceName DeepSyncAgentGATest -Force（脚本会先停再删）。
- 卸载后校验：Get-Service -Name DeepSyncAgentGATest 为空；sc query DeepSyncAgentGATest 报未找到；确认无服务残留。若脚本要求 -WhatIf 先观测，可先跑 -WhatIf 再实跑。
- 每步 stdout/stderr、退出码、服务状态快照归档 .tmp/wo-v2-ga/m2/live/service/。不得覆盖或停止 DeepSyncAgent 或任何既有服务。

■ 步骤 4 汇总（不代签结论）
生成 .tmp/wo-v2-ga/m2/live/SUMMARY.md：逐项列出步骤 1–3 的退出码、关键判定、证据文件路径、通过/未通过。明确写「本结果为机器可执行实测原始输出，M2 是否关闭、是否封版由主控/机主裁定，执行方不代签」。若有任一项未通过，写明具体失败原因，不要自行修复后重跑掩盖首轮结果（可在保留首轮证据后另附复跑）。

【交付】
回复主控：三项各自 PASS/FAIL、四产物哈希校验结果、权限核验结果、证据目录绝对路径、任何未清问题。不要修改工单状态，不要提交 git。
```

---

## 主控注意事项（不复制进提示词）

- 该 AI 必须在 elevated 的 WorkBuddy/终端会话中运行；标准权限会话即使收到此提示词，步骤 0 也会停下。
- 三项实测通过后，才由主控执行 WP04 复审；复审通过才解锁 M3。AI 的自报结果不替代主控独立复核。
- 步骤 1 依赖真实文件同步制造窗口内证明，若该 AI 环境无法产生双端同步，应如实判 INSUFFICIENT_EVIDENCE，不得用夹具代替。
- 证据目录 `.tmp/wo-v2-ga/m2/live/` 属临时产物，M2 定案并归档到正式位置后按 `.tmp` 纪律清理。
