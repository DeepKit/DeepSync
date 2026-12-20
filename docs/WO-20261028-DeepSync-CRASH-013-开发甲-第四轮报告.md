# WO-20261028-DeepSync-CRASH-013 第四轮报告（开发甲）

| 项 | 内容 |
|---|---|
| 工单 | `docs/WO-20261028-DeepSync-CRASH-013-主控结论-第四轮-开发甲.md` |
| 前序 | 主控审核第三轮（有条件通过）· H-013-1 已由主控代执行（20/20 崩达标） |
| 报告人 | 开发甲 |
| 开始 | 2026-10-31 05:35 +08:00（首项动作：载入窗预检） |
| 结束 | **2026-10-31 07:10 +08:00** |
| 工单状态 | **根因结论重大更正：工单前提（致命=我方处理器）被实验否定。不 CLOSE，未动产品代码，处置方案交主控裁定** |
| 配套文件 | 修复设计 `docs/WO-20261028-DeepSync-CRASH-013-开发甲-修复设计.md`（§A 补正为机制终版） |

---

## 1. 结论摘要（先给裁决）

1. **P4 判据 2（因果侧）实测失败：A（护栏全开）与 D（护栏全关）在载入窗内零差异——各 20/20 崩，4/4 循环一致。** 护栏不是致命判别变量。第三轮 §10.5 口径的前半句（触发 = TIP 在用户列表 ⇒ jpTSF.ime 载入）继续成立；后半句（致命 = 我方处理器）被否定。

2. **minidump 给出完整死亡链：首轮 AV 发生在 jpTSF.ime 自己的 DllMain 里、loader lock 持有中**，调用方是窗口焦点关联（`imm32!ImmSetActiveContext → msctf!CtfImeAssociateFocus → CThreadInputMgr::AssociateFocus → _CreateTip → CoCreateInstance → LoadLibraryExW → LdrpCallInitRoutine → jpTSF!GetServicesProfile+0xdfb2 → … → jpTSF+0x86180，NULL_CLASS_PTR_READ [0x36]`）。我方任何处理器（VEH / ExceptProc / UEF）都不在该栈上。1.4 秒后的第二次 AV 是 jpTSF 自身 SEH 展开代码在分派过程中调堆函数的二次崩溃——死亡链在 jpTSF + ntdll 内闭合，进程必死。

3. **本工单的 815 行 diff 完全无辜**：N0（四文件整退 HEAD，10-11/09-25 版）窗内 20/20 崩；N1（只退 .dpr 安装时点）窗内 20/20 崩。体与安装时点两个维度均被排除。

4. **Delphi 进程普适，不是 DeepSync 特有**：零 AutoFix、零 DeepSync 代码的极简 VCL 宿主（仅一个获得焦点的窗口）同样崩（6/6，双 WER 事件、jpTSF 签名）；而 notepad 在同机同用户载入 jpTSF.ime 不崩（主控 10-30 证据）。崩溃在 jpTSF.ime 的 DllMain，**只要 Delphi 编译的 GUI 进程在焦点关联时激活该 TIP 即死**；预载规避（dpr 首语句 LoadLibrary）也死于同一 DllMain——在 Delphi 进程内任何时点加载都炸。

5. **因此：不存在「我方处理器加固」形式的修复。** R4-4 实现按设计 §6 决策表第 3 行停止。P4 判据 3（修复后窗内 20 连 0 崩）在「修我方处理器」路径下不可达。修复必须在进程外（环境/注册表/第三方）层面解决，选项见 §11。

6. 顺手钉死两条历史悬案：(a) 新增的 UEF 链对本崩溃类是死代码（嵌套异常走 ntdll 直接终止路径，进程 UEF 永不被调用，A 组 10 次 first_chance、0 次 unhandled 为证）；(b) 第三轮 2×2 的全部数字（A 20/20、B 12/20、C 20/20、C 复跑 0/20、D 0/20）由「逐次启动的载入率漂移」一个变量即可解释，护栏维度无边际效应。

## 2. 实验矩阵（全部载入窗内判定，P1 门按逐次模块表/WER 模块字段）

| 组 | 配置 | 结果（窗内） | 证据 |
|---|---|---|---|
| 预检 | 现状二进制 2 连 | 1 未载入存活 + 1 载入崩（载入率非 100%，P1 门必要性的现场一课） | `precheck_r4_gate.csv` |
| P2-A | 现状护栏全开 ×4 循环×5 | **20/20 崩**（逐循环 5/5×4） | `p2_interleave_console_run2.log` + `pair_c*_A_*_starts.csv` |
| P2-D | VEH+ExceptProc 双关（UEF 链仍在）×4 循环×5 | **20/20 崩**（逐循环 5/5×4） | 同上 `pair_c*_D_*` |
| P3-N0 | 四 AutoFix 文件整退 HEAD + 现 dpr | **20/20 崩**（20/20 载入） | `p3_n0_console.log` + `N0_baseline_starts.csv` |
| P3-N1 | 现 AutoFix + HEAD dpr 安装时点 | **20/20 崩** | `p3_n1_console.log` + `N1_baseline_dpr_starts.csv` |
| P4a | dpr 首语句预载 jpTSF.ime | **20/20 崩**，cdb 证实死于预载自身的 LoadLibrary→DllMain | `p4a_preload_console.log` + `dump_3080_p4a_stack.txt` |
| P4b | 极简 VCL 宿主（无 AutoFix/DeepSync） | **6/6 崩**，全部 jpTSF 签名 | `p4b_minivcl_console.log` + `p4b_minivcl_starts.csv` |
| P4b-null | 极简 FMX 宿主（从未显示窗口） | 不崩不载入（0 窗口 → 无焦点 → TIP 不激活）——反向佐证「焦点关联」是触发点 | `p4b_minifmx*_console.log` |

P2 run1（第一循环 A 5/5、D 5/5）因 F2039 锁风暴中断，已留档（`run1_pair_*`、`p2_interleave_console.log`），run2 全 4 循环有效。

## 3. minidump 机制（终版口径）

cdb 分析存档：`dump_57628_analyze.txt`（H-013-1 时段转储）与 `dump_3080_p4a_stack.txt`（预载实验转储）。

- 故障分类：`NULL_CLASS_PTR_READ c0000005 jpTSF.ime`，读 `[0x36]`（首轮）/ `[0x10]`（次轮，ntdll 堆代码内）。
- 首轮 AV 的调用方：**窗口焦点关联**（imm32 → msctf → CThreadInputMgr::_SetFocus → OnActiveProfileChange → ActivateInputProfile → _CreateTip → combase CoCreateInstance → LoadLibraryExW → **LdrpCallInitRoutine（loader lock 持有）→ jpTSF DllMain**）。
- 次轮 AV 的调用链（dispatch_stack 19 帧）：jpTSF 自身 5 个帧在首轮分派/展开中执行并调用堆函数 → ntdll 堆内二次 AV → 嵌套分派无 UEF → WER 直接管。**嵌套异常（分派中二次 AV）不经过进程 UEF**——这就是第三轮以来「UEF 装了却从不写盘」的原因。
- 推论：loader lock 下的 DllMain 空指针 AV 无任何进程内手段可兜（SEH/VEH/UEF 均不可恢复嵌套致命）；`jpTSF.ime v1.0.1.0`（时间戳 0x564ebc81，2015 年产物）自身缺陷。

## 4. P4 三判据对照（工单 R4-6 要求逐条）

| 判据 | 状态 | 说明 |
|---|---|---|
| 1 构建侧（审计 OK + --verify 三单元 E1030） | **达成**（第三轮已闭合，本轮重建后复核通过） | `rebuild_after_p4.txt` |
| 2 因果侧（窗内 A vs D 稳定差） | **失败**：A 20/20 = D 20/20，方向相反于预期 | §2 |
| 3 修复侧（修复后窗内 20 连 0 崩、非靠不装护栏） | **不适用/不可达**：判据 2 证明护栏与死亡无关；「修处理器」不构成修复 | §1.5 |

**不 CLOSE。** 按第三轮 §4 判断，维持不可发布结论不变（目标机现实包含「用户选中极品输入法」，当前产品在该状态下 100% 无法启动——且此结论与我们的代码无关，责任链在第三方 TIP）。

## 5. 工作树自证

- **DeepBase 未被我触碰**：`Core/DeepBase.AutoFix{,.ErrorRecorder,.CrashDumper,.ScenarioRunner}.pas` + `Tests/AutoFix/Test.DeepBase.AutoFix.ErrorRecorder.pas` 与会话开始时逐字节一致（815 行未提交 diff 原样；`AutoFix.pas` 与第三轮 `AB_ROOT_BACKUP` SHA256 比对一致）。N0/N1 的源码替换均在各自 finally 块字节还原（控制台日志有 `restored byte-identical: True`）。
- **DeepSync.dpr 未改**：P4a 注入的预载语句已字节还原（`dpr restored byte-identical: True`）；git 状态与会话开始一致（M，属本工单既有 V-B 改动）。
- **DeepSync.dproj**：第三轮授权的搜索路径改序 hunk 已按「单独提交」要求**部分暂存**（`git diff --cached` 仅含改序行；uRemoteTaskWizardForm 引用行留在工作树，属其它工单）。**commit 被仓库治理 pre-commit 门禁阻断**——两个先于本工单的问题：AGENTS.md 与 .ai-policy 漂移（门禁规定修复命令 `sync-agents.ps1` 本身损坏：乱码解析错误 + 引用已删除路径 `_mc-x06-r9-20261021-095916-axis`），顶层目录 `09_工程脚本` 不在 Layout 白名单（需人工签字）。均非本工单产物，未越权代修；门禁解阻后 `git commit` 一步可落。
- **bin\Win64\Debug**：探针产物 MiniFMX.exe/MiniVCL.exe 已删除；DeepSync.exe 已用 `build_all.py Debug DeepSync --verify` 正规重建（审计 OK + E1030×3），重建后 sanity 探针 2/2 窗内崩，与全链一致（`post_p4_sanity_gate.csv`）。
- **无注入残留**：本会话对产品源码的零改动；全部实验性修改（.dpr/DeepBase 四文件）走脚本 finally 字节还原，逐次留档。
- **本会话新增文件**：`docs/…-修复设计.md`（工单交付物）、本报告、`.tmp/wo013e/`（探针与判别驱动）、`.tmp/wo013c/evidence/`（证据）。`.tmp/` 内无 git worktree、无构建堆积。

## 6. 实验窗口态（需主控决策的一项）

全部实验已完成，窗口保持**开启**（极品输入法 TIP 仍在用户列表、默认输入法为微软拼音）：DeepSync 当前启动即崩，此为实验态非故障。本报告随附选项需主控裁定；若主控复验完毕，运行 `D:\_Progs\02Business\DeepSync\.tmp\wo013_master\ime_restore.ps1` 一键恢复（备援：同目录 `user_profile_backup.reg`、`ctf_sortorder_backup.reg` + 注销）。

## 7. 证据清单（绝对路径 + 修改时间 2026-10-31 +08:00）

| 证据 | 路径 | 时间 |
|---|---|---|
| P2 run2 控制台（4 循环全量） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\p2_interleave_console_run2.log` | 06:03 |
| P2 逐循环 CSV（8 份） | 同目录 `pair_c1..c4_{A_both-guards,D_guards-off}_starts.csv` | 05:4x–06:0x |
| P2 run1 留档 | 同目录 `p2_interleave_console.log`、`run1_pair_c1_*.csv` | 05:43 |
| P3-N0（20/20） | 同目录 `p3_n0_console.log` + `N0_baseline_starts.csv` | 06:14 |
| P3-N1（20/20） | 同目录 `p3_n1_console.log` + `N1_baseline_dpr_starts.csv` | 06:25 |
| 机制 minidump 分析（H-013-1 转储） | 同目录 `dump_57628_analyze.txt`；dump 原件 `%LOCALAPPDATA%\CrashDumps\DeepSync.exe.57628.dmp` | 05:51 |
| P4a 预载（20/20 + 栈） | 同目录 `p4a_preload_console.log`、`p4a_preload_starts.csv`、`dump_3080_p4a_stack.txt` | 06:37–06:42 |
| P4b VCL（6/6） | 同目录 `p4b_minivcl_console.log`、`p4b_minivcl_starts.csv` | 07:03 |
| P4b FMX null 对照（1–4 跑） | 同目录 `p4b_minifmx*_console.log`、`p4b_minifmx_starts.csv` | 06:48–06:58 |
| 重建 + sanity | 同目录 `rebuild_after_p4.txt`、`post_p4_sanity_gate.csv` | 07:06–07:07 |
| dproj 暂存取证 | 同目录 `dproj_full.diff`、`dproj_reorder_only.diff` | 07:05 |
| 预检（载入率非 100% 佐证） | 同目录 `precheck_r4_gate.csv` | 05:36 |
| 驱动脚本 | `.tmp\wo013d\ab_interleave.py`（新增窗内标注）、`n0_baseline.py`/`n1_dpr.py`（补 build_all 路径 + kill_stray + N0 dpr 补丁修正）、`ab_root.py`（kill_stray 轮询加固）、`.tmp\wo013c\probe_v4.ps1`（纯增量 ime 列 + WINDOWED 行；原版备份 `.tmp\wo013d\probe_v4.ps1.r3-original.bak`）、`.tmp\wo013e\*`（P4 驱动） | — |

## 8. 未掩盖的失败（本会话如实记录）

1. **P2 run1 在 cycle 1 后中断**：F2039 锁风暴（exe 映射存活超 8 次构建重试），起因未查明（疑 WerFault/AV 残留持映射）。已修为轮询等可写（ab_root.kill_stray），run1 数据留档未纳入结论。
2. **probe_v4 的 ime 列初版有匹配 bug**：模块名取到 `jpTSF.ime，版本…` 全串，`-contains 'jpTSF.ime'` 恒 False → run1 的窗内标注 0/0 失真。已改 `-like 'jpTSF.ime*'`；run1 的归属用 CSV 的 wer_modules 列事后重验（A/D 各 5/5 崩全带 jpTSF 签名），结论未受影响。
3. **N0/N1 驱动从未真正跑过**（第三轮「已就位未执行」）：缺 `build_all` 模块路径、kill_stray 缺失、N0 的 dpr 补丁把行内注释插进 Format 参数表导致三行编译错。本轮逐一修复后才跑出数据。
4. **P4a 的 `P4A_COUNT=10` 未生效**（探针走 ab_root 的 AB_COUNT，实际 20 连）——样本反而更大，结果方向不受影响，如实记录。
5. **MiniFMX 五次才跑通**：`{$R *.res}` 缺资源 → `-CC` 控制台子系统 → `CreateForm(TForm)` 弹 #32770 错误框（三次 null 试验）→ `CreateNew` 仍 AV（FMX 裸宿主过脆）→ 最终弃 FMX 改 VCL 一次跑通。FMX 版的 null 结果（无窗口不崩不载入）保留为反向佐证。
6. **VCL 宿主在 probe_v4 下 win=0**（VisibleFmx 只认 TFM* 窗口类）：CRASH 判据不受影响（WER/E1020 硬判据），但 PASS 行会误报 FAIL-NOWIN——本轮全部样本均为 CRASH，无歧义。
7. **`HKCU\Software\Microsoft\CTF\Compatibility` 本机为空表**，无 Windows 自写实例可考证旗标值名；公开检索未找到微软官方文档化值名。该机制列为待验证线索（§9）。

## 9. 处置选项（交主控/老板裁定；均超出本工单授权，未实施）

| # | 选项 | 说明 | 代价/风险 |
|---|---|---|---|
| 1 | **止损（已验证有效）**：用户输入法列表移除极品输入法（`ime_restore.ps1`） | 触发开关在用户级设置；移除后 20 连 0 崩（第三轮 §10.2 与本轮窗外样本） | 不是修复；用户失去该输入法 |
| 2 | **第三方层**：极品输入法 v1.0.1.0（2015）查新版/替代/作者反馈 | 崩溃在它自己的 DllMain 空指针，任何正确修复都在那一侧 | 不受我方控制 |
| 3 | **按进程禁用 TIP（线索，需一次验证会话）**：`HKCU\Software\Microsoft\CTF\Compatibility\<exe>` 旗标（半文档化机制；本机空表无实例可抄值名）；或 AppCompat shim 层 | 若有效则产品可带病机器存活 | 牺牲该进程内 CJK 输入；机制非官方文档 |
| 4 | **ImmDisableIME(idThread)（文档化 API）** | 线程级禁 IME | 杀 CJK 输入，产品不可接受；仅列完整性 |
| 5 | **维持现状 + 发布须知** | 明示「安装极品输入法的机器上 DeepSync 无法启动」，auto-update/Supervisor 层检测循环崩溃并给出提示文案（进程外检测，不预载不受影响） | 产品体验差，但行为可预期 |

我方处理器加固设计（`…-修复设计.md` §2 三条硬约束）作为**独立正确的工程要求**仍然成立，可另行立工单实施，但它与本崩溃无关，不应作为本工单 CLOSE 依据。

## 10. 流程说明（连续执行纪律）

- R4-1 设计按主控「认领工单并完成开发」指令先行落地（未停等评审），评审随本报告一并执行；
- P2/P3 严格先于实现（顺序红线遵守）；
- R4-4 停止实现的依据 = 设计 §6 决策表实测命中第 3 行（A≈D）+ N0/N1 双排除 + minidump 机制（§1），属「阻断性 blocker：修复前提被否定」的停等情形；
- 治理门禁阻断 dproj commit（§5），未越权绕过。
