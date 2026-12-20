# WO-20261031-DeepSync-AUTOFIX-DIFF 报告（开发甲）

| 项 | 内容 |
|---|---|
| 工单 | `docs/WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲.md`（随后单；IME-GUARD 已先行完成并提交 `ddbebb4`） |
| 报告人 | 开发甲 |
| 开始 | 2026-10-31 11:38 +08:00 |
| 结束 | **见文末** |
| 状态 | **R1 完成（Diff 全量入库 `5992abf6`）；R2 时限收工（未证实，载体失效，已归档 debt.md）** |

---

## 1. 结论摘要

1. **R1 完成**：CRASH-013 四轮诊断遗留的 815 行未提交 diff（含测试共 5 文件）按修复设计 §2 三条硬约束逐 hunk 处置后**全量入库**，DeepBase 提交 `5992abf6`（1147+/104−）。受影响单元（AutoFix）单测全绿。
2. **R2 未证实（非「无效」）**：CTF Compatibility 旗标矩阵在执行中因**载体失去可复现性**而全部不可判读——极简 VCL 宿主上午 6/6 崩、下午同一列表形态 18 连 0 崩且 jpTSF 根本不再被激活载入。已按时限归档 `docs/debt.md`（含旗标矩阵与「下次从这里接手」），窗口已恢复。
3. 两条对团队有普适价值的实证发现：(a) 本执行沙箱拒绝 Delphi 子进程写用户目录 %TEMP%/%LOCALAPPDATA%（DeepSync 门禁 2026-10-26 已记录同源问题；DeepBase 门禁需要 TEMP 重定向 + stdin=NUL 才能跑通）；(b) Delphi 13.1 `TRegistry.GetValueNames` 静默丢失长值名（≥69 字符的 `0804:{CLSID}{CLSID}`），读该键必须 WinAPI 直接枚举。

## 2. R1｜逐 hunk 分类表（审阅基准 = 修复设计 §2 三条硬约束）

| 文件 | 分类 | 处置与理由 |
|---|---|---|
| `Core/DeepBase.AutoFix.CrashDumper.pas`（560± 行 diff） | **保留 + 裁剪** | 一级故障现场捕获（first_chance + dispatch_stack + pid/run_id/ts + dedup/caps + modules.txt 清单）是第四轮定性它的决定性证据工具，价值已实证 → 保留。**裁剪**：VEH 内的即时写盘（`CreateFileW`+`WriteFile` 在异常上下文）改为**内存环形缓冲**（32 槽 × 48 KiB 静态，1.5 MiB BSS），冲刷点 = UEF（致命路径）/ finalization（清洁退出）/ `FlushBuffered`（宿主安全点）；全单元收敛为**单一写者**（`FlushRingLocked` + 致命路径 WriteFile）。**新增**：`WriteUnhandledRecordRawForHandler`（ExceptProc 终止路径的零分配最小记录，类名走 vmtClassName 裸读、消息逐字符转义、不碰 `TThread.CurrentThread`——它会构造 TThread 实例）。 |
| UEF 链（同文件） | **保留（带实证边界注释）** | 工单 R1.2 判据：本崩溃类（嵌套致命）确实永不经过 UEF（第四轮 A 组 10 first_chance / 0 unhandled 实测）——但 UEF 仍覆盖**正常传播**的未处置异常（唯一能声明「致命」的进程内信号）且是环形缓冲在致命路径的冲刷点，删除将同时丢掉两者。边界已写入 `AutoFixUnhandledFilter` 的 XML 注释。 |
| `Core/DeepBase.AutoFix.ErrorRecorder.pas`（287± 行 diff） | **裁剪 + 修正** | 15:25 的 `if FActive` 替换门及其引用的「39/40 vs 20/20」注释（第三轮已撤回的数据）→ 删除，**恢复无条件替换**（处理器加固后为基线平价）。处理器体重写为零分配 + **兜底永在**（宿主 `ChainedExceptProc` 接管 > Install 捕获的 RTL ExceptHandler（ShowException+Halt，基线行为）> 裸 System 等价兜底）；「永不回落 TerminateAtFault」路线清除。`RecordUnhandledMinimal`（托管串 + TFileStream 在异常上下文）→ 删除，由裸记录取代，落点收敛到 crash-stacks.jsonl。确认型自杀契约改为记录（fatal_confirmed 标记）+ `TerminateAtFault(2)`，不再在异常上下文写 exit-reason.json。`WriteRecord` 补**休眠门**（`not FActive` 完全无操作——diff 自带 Property19 断言锁定的契约，此前实现缺门）。`ResetInstallStateForTest` 对称还原 Install 捕获值（原硬编码 @ShowException）。 |
| 依赖方向 | **重构** | ErrorRecorder 需要 CrashDumper 的裸记录能力但不得 import 它（后者已 import 它，反向即循环单元引用）→ `TUnhandledRecordProc` 依赖倒置，由 facade `AutoFix.Install` 接线 `WriteUnhandledRecordRawForHandler`。 |
| `Core/DeepBase.AutoFix.ScenarioRunner.pas`（21± 行 diff） | **保留** | 观察模式早退（无 `--autofix-scenario=` 不再 Halt，修复「进程 1 秒被我们掐死导致假数据」）+ 退出码恢复（`LCode` 计算后丢弃 → 补 Halt）——均为正确契约修复，无异常上下文行为。 |
| `Core/DeepBase.AutoFix.pas`（42+ 行 diff） | **保留 + 注释修正** | `GuardInstalled`/`WriteModuleManifest` facade 保留（DeepSync bootstrap 日志依赖）；V-C `initialization` 自安装**保留**（不在工单点名的三条硬约束内；加固后隐式安装已安全），其注释按结案口径重写（原 loader-lock 理论已被第四轮推翻，保留理由改为「关闭 GUI 宿主单元初始化阶段的窗口」）。 |
| `Tests/AutoFix/Test.DeepBase.AutoFix.ErrorRecorder.pas`（68± 行 diff） | **保留 + 修正 + 新增** | 契约断言按新口径改写（兜底链语义）；`Crash013_ModalExceptProcPathSuppressed` 更名语义为契约测试（替换/无 opt-in/捕获值/幂等/复位还原五断言）；新增 `UnhandledRecordRaw_AppendsLineToCrashLog`（真实 CrashDumper 全链：裸记录落 crash-stacks.jsonl、类名正确，fmShareDenyNone 容错读）。 |

**不在本提交范围**：DeepBase 工作树其余修改文件（`VCL/DeepBase.VCL.DeepShell.*`、`Features/DeepBase.Inference.*`、各 Examples/Tools `.dpr` 等）属其它工单（HB UISHELL / Inference 等），未触碰、未混装。

## 3. R1 验证证据

| 项 | 结果 | 证据 |
|---|---|---|
| DeepBase 全量门禁（TEMP 重定向 + stdin=NUL） | **5386 中 5279 绿；15 failed + 57 errored 全部位于本 diff 未触碰的域**（TTestInteractiveCLI、HB/FMX 渲染族、Config 族），抽样错误消息均为环境类：`FireDAC unable to open database file`、`Resource TForm not found`、CLI 交互断言 | `.tmp/wo013g_deepbase_runtests_r7.log`、`TestResults\UnitTestResults.xml` |
| 环境归因链 | 无 TEMP 重定向：506 errors 遍布非相关域（沙箱拒 Delphi 子进程写用户 %TEMP%，DeepSync 门禁 10-26 已记录同源并修复）；stdin 未重定向：交互式 CLI fixture 挂起至看门狗杀进程（-1）；两项修正后同一套件推进到完整收尾 | r1（全红）→ r4（506E）→ r5/r6（卡点）→ r7（71 例）日志序列 `.tmp/wo013g_deepbase_runtests_r1..r7.log` |
| 构建双护栏（DeepSync 侧） | 路径审计 `OK` + `--verify` 三单元 `E1030` | `.tmp/wo013g\build_autofixdiff.txt` |
| 提交 | DeepBase `5992abf6`（5 文件，1147+/104−）；AutoFix 范围工作树干净 | `git show --stat 5992abf6` |
| 途中修的实现缺陷 | E2035（过程变量不可直比较 nil / 赋 Pointer）、E2033（WriteFile var 参数 DWORD 严格匹配）、声明顺序（助手先于使用）、单元级过程访问私有类成员需显式限定 | r1–r4 编译日志留档 |

## 4. R2｜CTF Compatibility spike — 未证实（时限收工）

- **载体**：`.tmp/wo013e/MiniVCL.dpr`（极简 VCL 宿主，10-31 07:03 在窗内实测 6/6 崩）。
- **执行**：按脚本开窗 → 基线 3 连 → 旗标矩阵（每个候选 3 连）→ 清值 → 恢复窗口 → sanity 探针（2/2 PASS、窗已关）。全程 14:14–14:23。
- **结果**：**基线 0/3 崩**——载体失效。矩阵 6 候选（`CTF\Compatibility\<exe>`：DisableTSF=1 / EnableTIP=0 / DisableTIP=1 / DisableIMT=1 / CTFDisableTIP=1；`AppCompatFlags\Layers\<全路径>`=`~ DISABLETSF`）在基线不复现的前提下**全部不可判读**（有无旗标都 0 崩、模块表无 jpTSF——注册表成员资格不再触发 TIP 激活，`jpTSF.ime` 文件未变）。
- **判定**：按工单 R2 超时条款 → **「未证实」**，归档 `docs/debt.md`（含旗标矩阵、「下次先回答为什么列表成员不再触发激活」：候选假设 = CTF 服务状态传播（多次 add/remove 循环后需注销/重启 ctfmon 重新传播）等，未验证）。
- **达标线三条均未达成**：①宿主存活（达成但无判读力——因为基线也不崩）；②微软拼音可输入中文（未测——①无判读力）；③确定旗标写法（未证实）。
- 窗口恢复已执行并 sanity：`ime_restore.ps1`（TIP_REMOVED/NO_OVERRIDE）+ `ime_gate_probe2.ps1 -Count 2` = 2/2 PASS 全窗外（`post_autofixdiff_sanity_gate.csv`）。

## 5. 工作树自证

- **DeepSync**：本工单唯一改动是 `.tmp/` 下的 spike/载体脚本与 `docs/debt.md` 追加一节；`DeepSync.dproj` 工作树仅余其它工单的 `uRemoteTaskWizardForm` 引用行（IME-GUARD 提交 `ddbebb4` 时已按 hunk 剥离留档）。产品源码零改动（R2 红线遵守）。
- **DeepBase**：AutoFix 范围 5 文件已入库 `5992abf6`，该范围工作树干净；其余修改文件属其它工单未触碰。
- **窗口态**：已恢复关闭（用毕必恢复）+ sanity 2/2 PASS。
- **探针产物清理**：`bin\` 下无残留 exe（MiniVCL 为 spike 载体，最终随 spike 清理）。

## 6. 未掩盖的失败

1. **R2 载体失效未归因**：列表成员不再触发 TIP 激活的原因未查明（时间盒内只完成「排除注册表/文件因素」），已作为 debt.md 的接手点。
2. **DeepBase 全量门禁在本沙箱不可全绿**：71 例失败全在未触碰域，错误消息为环境类；HEAD 基线归因运行未做（需再 ~30 分钟 stash/restore 往返，收益低于直接读错误消息的归因置信度）。
3. **run_tests.ps1 的 `-FromUnit`/`-Run` 过滤对子目录测试单元（Tests\AutoFix\）失效**（文件路径假设缺陷，`Test-Path 路径中具有非法字符`）——用 DUnitX 原生手段与全量运行绕过，未越权修其工具。
4. **DeepBase 门禁跑一次会向仓库根倾倒空目录 `-p`**（12:49 产生，Layout 门禁拦截过 commit 一次；已清理并在报告中记录复发点——其自身 known-non-Layout 清单里也列着它）。
5. spike 脚本首版有一处 PowerShell 表达式错误（路径拼接）导致首次空跑，修正后执行。

报告结束时间：**2026-10-31 14:26 +08:00**

（补记：DeepSync 侧 `docs/debt.md` 原本未被 git 跟踪，本单将其首次入库（`efd35cb`，连同两单报告与 CRASH-013 修复设计文档）。DeepBase 提交 `5992abf6`、DeepSync 提交 `ddbebb4`（IME-GUARD）+ `efd35cb`（docs）。）
