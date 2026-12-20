# WO-20261031-DeepSync-AUTOFIX-DIFF · 开发甲

| 项 | 内容 |
|---|---|
| 派单对象 | **开发甲**（本项目唯一开发 AI；与 `WO-20261031-DeepSync-IME-GUARD-开发甲.md` 同属你，**执行顺序：先完成 IME-GUARD，再开本单**） |
| 背景 | WO-20261028-CRASH-013 已结案（`docs/WO-20261028-DeepSync-CRASH-013-主控审核-第四轮-结案.md`）：根因为第三方 `jpTSF.ime` DllMain 缺陷，我方零责任。DeepBase 仓库遗留你四轮诊断用的 815 行未提交 diff（含测试共 878 行），以及结案审核授权的一项时限 spike |
| 目标 | R1 清偿 diff 债务（裁剪→测试→提交）；R2 时限 spike 验证 CTF Compatibility 按进程禁用 TIP 的可行性 |
| 纪律 | 非睿智轻量门禁 G1–G5；证据落盘；未闭合不得宣告 CLOSE |

---

## R1｜DeepBase 815 行 diff 处置（主任务）

以 `docs/WO-20261028-DeepSync-CRASH-013-开发甲-修复设计.md` §2 三条硬约束（异常上下文安全 / 兜底永在 / VEH 最小化）为审阅基准，**逐 hunk 分类**：

1. **保留并提交**：一级故障现场栈捕获（`crash-stacks.jsonl` 的 first_chance + dispatch_stack——本轮定性它的决定性证据，价值已实证）、构建/取证护栏、诊断驱动类工具代码。
2. **评估删除**：UEF 链——本轮实证嵌套致命异常下进程 UEF 永不被调用（A 组 10 次 first_chance、0 次 unhandled）。
   若无其它异常类别的存在理由，删除；保留则注释写明实证边界。
3. **评估裁剪**：处理器体内的重活（分配/写盘/格式化）——§10.5 口径已否定其对本崩溃的必要性；
   按「最小诊断」原则收敛到预分配缓冲 + 延迟写盘；设计文档 §2 的三条硬约束此时作为实现要求生效。
4. **完成判据**：DeepBase 工作树干净（diff 全部进 commit 或被还原）；受影响单元单测 + DeepBase 全量测试全绿；
   `--verify` 三单元 E1030 + 路径审计 OK；commit 信息含本工单号。
   若 DeepBase 仓库亦有治理门禁且损坏，如实记录阻断点，不越权绕过。

## R2｜CTF Compatibility spike（时限：一个会话，禁止恋战）

结案审核已授权（§9 选项 3）。目标：验证半文档化机制 `HKCU\Software\Microsoft\CTF\Compatibility\<exe名>`（及 HKLM 同路径）
能否让 DeepSync.exe 在 TIP 于用户列表时**不激活** `jpTSF.ime`。

- 实验载体：`.tmp\wo013e\` 极简 VCL 宿主（勿用 DeepSync 本体反复试错）；
- 窗口开关：`.tmp\wo013_master\ime_add_jp.ps1` 开 / `ime_restore.ps1` 关（**用毕必恢复**，恢复后跑 `ime_gate_probe2.ps1 -Count 2` sanity）；
- **达标线（三条同时成立才报告「可行」）**：① TIP 在列表时宿主存活（probe v2 判 CRASH=0）；② 该进程内微软拼音仍可输入中文（键击注入实测，方法自定，证据落盘）；③ 旗标值名与取值有可复现的确定写法；
- 超时未达 → 归档 `docs/debt.md`（含已试旗标矩阵），报告「不可行/未证实」即收工；
- 不改任何产品代码。

## R3｜报告

证据绝对路径 + 时间戳、R1 逐 hunk 分类表（保留/删除/裁剪 + 理由）、R2 结论（可行/不可行 + 旗标矩阵）、
工作树自证（DeepBase 与 DeepSync 两仓）、未掩盖的失败。
