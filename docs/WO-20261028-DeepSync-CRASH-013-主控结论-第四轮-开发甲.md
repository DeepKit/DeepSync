# WO-20261028-DeepSync-CRASH-013 主控工单（第四轮）· 开发甲

| 项 | 内容 |
|---|---|
| 派单对象 | **开发甲**（本轮不涉及开发乙） |
| 前序审核 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013-主控审核-第三轮.md`（有条件通过） |
| 前序报告 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013-开发甲-第三轮报告.md` |
| 工作口径 | 第三轮报告 §10.5，经主控采纳：触发 = 用户级选中极品输入法（`jpTSF.ime` 载入进程）；致命 = 我方处理器异常上下文中分配/写盘且不回落 |
| 目标 | 闭合 P4 三判据（构建侧已达成），提请 CLOSE |
| 纪律 | 沿用工单既有纪律：证据必须落盘存档（禁止仅自报 PASS）；P1 载入门为一切崩溃率数字的前置；未闭合不得宣告 CLOSE |

---

## 0. 人工门 H-013-1 —— **已由主控代执行完毕（2026-10-31 00:47–00:54），结果达标**

老板已把此步委托主控执行。**结果：载入窗内 20 次启动，崩 20（100%），故障模块全部 `jpTSF.ime`，退出码 0xC0000005。** 与预期完全一致，P4 判据 2 的正向前提成立。

- 正式证据（20 连）：`D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ime_on_gate.csv` +
  控制台存档 `ime_on_gate_console.txt` + 崩溃采集器尾部 `ime_on_crash_stacks_tail.jsonl`（同目录）；
- 列表成员资格单独复现（无默认覆盖，2/2 崩）：`ime_listonly_gate.csv` —— **触发变量就是「TIP 在用户列表」**，与 §10.1 口径一致；
- WER 按 PID 十六进制匹配的逐对事件（jpTSF.ime 首异常 + ntdll 致命成对出现）见 Application 日志 00:22–01:05 段。

### 探针 v1 有三个已实证的缺陷，后续一律用 v2（`.tmp\wo013d\ime_gate_probe2.ps1`）

| # | v1 缺陷 | 后果 | v2 修正 |
|---|---|---|---|
| 1 | 进程 3 秒存活即判 PASS | 崩溃进程要在崩溃处理器里走 2–5 秒才致命，v1 全部误报 PASS | 等待退出（轮询至 15s）再判 |
| 2 | 解析本地化 WER Message 取 PID | Message 可为空，且 PID 字段是十六进制 | 按事件 `Properties[0]`（应用名）+ `Properties[8]`（PID hex）匹配 |
| 3 | 取单条事件归因 | 同一 PID 有**两条**事件（jpTSF.ime 首异常在前、致命在后），v1 常取到后者 | 扫全部事件，任一 faultmod=jpTSF.ime 即归入载入窗 |

（v2 为 ASCII 纯英文脚本，规避 .ps1 无 BOM 被 ANSI 误读的坑；主控执行期间共触发约 70 次崩溃，机器无恙。）

### 窗口现状（开发甲直接用，无需再申请）

- **当前机器处于实验态**：极品输入法 TIP 在用户列表中（默认输入法仍是微软拼音，未设覆盖）——此状态下每次启动 DeepSync 必崩，P2/P3 现在就能跑；
- R4-2 / R4-3 的「等 H-013-1 回传」前置已解除，**立即执行**；外层预检改用 `ime_gate_probe2.ps1 -Count 2`；
- **全部实验（含 R4-5 修复验收）结束后**，由最后收尾的一方运行 `D:\_Progs\02Business\DeepSync\.tmp\wo013_master\ime_restore.ps1` 恢复输入法配置（精确字节回滚备援：同目录 `user_profile_backup.reg`、`ctf_sortorder_backup.reg` + 注销）；
- 期间注意事项：控制台窗口（conhost）也可能被极品输入法打死（历史 52 次），属第三方 IME 自身缺陷，与 DeepSync 无关。

## 1. 任务清单

### R4-1｜处理器加固设计（立即做，不等窗口）

产出 `docs/WO-20261028-DeepSync-CRASH-013-开发甲-修复设计.md`，先交主控评审，**通过后才动代码**。设计硬约束：

1. **异常上下文安全**：处理器体内禁堆分配、禁 `TStreamWriter`/`Format`/字符串拼装、禁任何可能再抛异常或加锁的调用；现场采集只写预分配缓冲（含栈溢出安全路径）。
2. **兜底永在**：首轮异常处理必须终止于回落——`ChainedExceptProc`/旧 `ExceptProc` 为空时必须回到 RTL `ShowException`（或等价 RTL 兜底），恢复第三轮报告 §4.2 所述基线行为。
3. **VEH 最小化**：first-chance 路径只做最小现场记录（预分配内存），写盘延后到安全点；写盘职责收敛到单一路径。
4. **安装时点显式化**：V-B（dpr 首位 + `Install` 前置）与 V-C（`initialization` 自安装）是否保留，逐条给出理由；与第 1、2 条冲突时以安全为先。
5. **验收方案**：设计须自带「载入窗内 20 连 0 崩（护栏全开）」的验证计划，以及受影响单元的单测计划（单测触到下一层依赖，更深才 mock）。

### R4-2｜P2：载入窗内 A vs D 交替配对（等 H-013-1 回传）

沿用 `ab_interleave.py` 结构，arms = A（现状）vs D（护栏全关），每循环 5 连、≥4 循环；外层先跑
`ime_gate_probe.ps1 -Count 2` 确认载入，未载入不开始。所有结果必须标注「载入窗内 N 次」。

### R4-3｜P3：N0/N1 基线对照（与 R4-2 同一窗口会话，先于 R4-4 实现）

- `n0_baseline.py`：AutoFix 四文件整退 `git show HEAD:`，单变量退 AutoFix 体；
- `n1_dpr.py`：只退 `.dpr`（uses 顺序 + `Install` 位置），单变量退安装时点。
- **顺序红线**：N0/N1 必须在修复代码落地前跑完——修复合入后基线窗口即失真。
- 两个驱动须补 `kill_stray()`（同 `ab_interleave.py`，防 F2039）。

### R4-4｜修复实现（按已批设计）

- 落地在 **DeepBase 仓库**（现有 815 行未提交 diff 之上迭代，不整体重写）；
- 完成后：全量测试门禁（`run_tests.bat`）+ 构建双护栏（路径审计 `OK` + `--verify` 三单元 `E1030`）；
- `.dproj` 改序已获主控授权**单独 commit**，与其余改动分开提交。

### R4-5｜修复验收实测

修复后二进制（护栏全开，AutoFix 完整生效）在载入窗内 20 连启动 0 崩：
`ime_gate_probe2.ps1 -Count 20 -Tag fix_verify`（窗口当前已开启，见 §0；验收完成、主控复审通过后运行 `.tmp\wo013_master\ime_restore.ps1` 关闭窗口）。窗内必须实际载入 `jpTSF.ime`，窗外样本单列不进结论。

### R4-6｜第四轮报告

含：P4 三判据逐条对照、证据绝对路径 + 时间戳、工作树自证（无注入残留、字节还原一致）、
未掩盖的失败。达成三条判据方可提请 CLOSE。

## 2. 继承注意事项（前几轮实证）

- **.ps1 必须 UTF-8 BOM**：主控本轮自写脚本再次踩实此坑（无 BOM 静默失败）；
- **F2039**：崩溃进程被 WerFault 挂起仍映射 exe，须同时杀 `DeepSync` 与 `WerFault`；
- **判据**：WER 事件按 PID 匹配；`Process.HasExited`/计时器不可作判据；
- **崩溃率数字无「载入窗内 N 次」标注一律不受理**。

---

## §H 人工门操作步骤（已被主控代执行，此节仅存档）

原定人工步骤（2026-10-31 00:12–01:05 由主控以系统 API 完成，未动 UI）：
`Set-WinUserLanguageList` 加入 TIP → 预检发现 v1 探针假绿 → 修正判据后 `ime_gate_probe2.ps1 -Count 20 -Tag ime_on`
→ **20/20 崩，故障模块全部 jpTSF.ime**。脚本存档于 `.tmp\wo013_master\`（加列表、清覆盖、恢复三件套）。

---
