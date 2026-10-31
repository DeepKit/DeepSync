# WO-20261028-DeepSync-CRASH-013 · 开发甲 · R4-1 处理器加固设计

| 项 | 内容 |
|---|---|
| 工单 | `docs/WO-20261028-DeepSync-CRASH-013-主控结论-第四轮-开发甲.md` §1 R4-1 |
| 前序口径 | 第三轮报告 §10.5（主控采纳）：触发 = TIP 在用户列表 ⇒ `jpTSF.ime` 载入；致命 = 我方处理器异常上下文中分配/写盘且不回落 |
| 设计人 | 开发甲 |
| 状态 | 随 R4-6 报告一并提请主控评审（见 §8 连续执行纪律说明） |
| 落点 | DeepBase 仓库 `Core/DeepBase.AutoFix{,.ErrorRecorder,.CrashDumper}.pas`（现有 815 行未提交 diff 之上迭代，不整体重写） |

---

## 0. 机制事实与死亡链（设计依据）

### 0.1 H-013-1 正向实验的逐帧证据（`ime_on_crash_stacks_tail.jsonl`）

每次崩溃 = **同 PID 两连 first-chance AV**：

| # | 间隔 | fault | RIP 归属 | dispatch_stack 关键帧 |
|---|---|---|---|---|
| seq1 | — | read `[0x36]` | `jpTSF.ime+0x86180` | 我方 VEH 3 帧（DeepSync）→ ntdll 分派 3 帧 → jpTSF 故障帧 |
| seq2 | ~1.4–1.5 s | read `[0x10]` | ntdll 堆代码（`0x7FFC3A57A9C0`） | 我方 VEH → ntdll 分派 → **ntdll 堆函数 ← jpTSF 自己的 5 个帧 ← ntdll 分派 ← seq1 故障帧** |

seq2 的调用链含义：**seq1 的分派/展开尚未结束**，jpTSF.ime 自身的 SEH 过滤器/`__finally` 在展开过程中执行，调用了堆函数，在 ntdll 堆代码里二次 AV。

### 0.2 我方处理器在异常上下文里实际做的事（现状）

| 路径 | 现状动作 | 违反 |
|---|---|---|
| VEH `AutoFixCrashHandler`（无条件注册） | `EnsureOutputOpen`→`CreateFileW` + `WriteFile`：**在异常上下文内做 IO**。`CreateFileW` 内部走进程堆（RtlAllocateHeap） | 约束 3 |
| ExceptProc 处理器（autofix-mode 时替换） | `RecordUnhandledMinimal`：`FormatDateTime`/`EscapeJson`/`TPath.Combine`/`TFile.WriteAllText`/`TFileStream.Create`/`TEncoding.UTF8.GetBytes`/`CaptureStack`（`TArray<TStackFrame>` 分配）；`HandleFatal`（字符串拼装 + 写 exit-reason.json） | 约束 1 |
| ExceptProc 处理器收尾 | `ChainedExceptProc` 为空时 **`TerminateAtFault(1)`，永不回落** | 约束 2 |

### 0.3 死亡链模型（可证伪）

> jpTSF.ime 的首轮 AV 本身在基线世界可存活（老板事实：极品输入法长期装机正常）。现版 VEH 在异常上下文内 `CreateFileW`（走堆）+ 写盘，把「分派窗口」从纯寄存器/栈操作变成带堆副作用的临界区：seq1 分派期间堆被再次进入 ⇒ seq2 堆内 AV ⇒ 进程致命。ExceptProc 侧的重分配处理器则把 autofix-mode 启动变成了同一模式的第二入口。

预测（P2/P3 将实证）：A（护栏全开）窗内全崩；D（护栏全关）窗内 0 崩；N0（整退 HEAD）窗内 0 崩——若 N0 也崩则本模型被证伪，走 §6 备案分支。

## 1. 目标与非目标

**目标**：`jpTSF.ime` 载入窗内、护栏全开（VEH + ExceptProc + 记录）的启动 20 连 0 崩；现场采集能力不回退（致命与首异常两类记录仍可落盘）。

**非目标**：不修 jpTSF.ime 本身；不改动 L1（`Application.OnException`）与 L3（`SafeRun`）路径——它们运行在普通上下文，不受本设计约束；不引入新依赖。

## 2. 硬约束逐条落实

### 约束 1｜异常上下文安全（处理器体白名单）

两条处理器体（VEH、ExceptProc 处理器）内**只允许**：

- 预分配静态缓冲的字符级写入（沿用 CrashDumper 的 `BAppend*` 家族，零分配已实证）；
- `GetLocalTime` / `GetCurrentProcessId` / `RtlCaptureStackBackTrace`（只读栈、不进堆）；
- `InterlockedCompareExchange/Exchange`（无锁忙标志，沿用 GBusy 设计及其注释中的实证理由）；
- 类名裸读：`PShortString`（vmtClassName）逐字符拷贝；`E.Message` 只读已存在托管串的字符、不构造新串；
- 落盘仅经 §约束 3 的单一写者（`CreateFileW` + `WriteFile` 预构建字节缓冲）。

**禁止**：任何托管串构造（含 `ClassName`/`FormatDateTime`/`Format`/拼接）、`TStreamWriter`/`TFileStream`/`TFile`、`TCriticalSection`（用 GBusy）、`GetModuleHandleEx`/`GetModuleFileNameW`（loader lock，沿用现状 raw-address 口径）、栈内存读取（沿用 dispatch-only 口径及其两次自伤记录）、`EStackOverflow` 时做栈采集（短路为仅记录 code）。

### 约束 2｜兜底永在（ExceptProc 收尾规则）

```
LChain := ChainedExceptProc;                     // 宿主显式接管（SetFallbackExceptProc，Install 前设置）
if not Assigned(LChain) then LChain := FOldExceptProc;   // Install 时捕获的 RTL ExceptHandler（ShowException + Halt）
if Assigned(LChain) then
  LChain(ExceptObject, ExceptAddr)               // noreturn，恢复第三轮报告 §4.2 基线行为
else begin
  // 裸 System 宿主（理论分支）：等价 RTL 兜底
  if ExceptObject is Exception then ShowException(Exception(ExceptObject), ExceptAddr);
  TerminateAtFault(1);
end;
```

- `FOldExceptProc` 恢复为 Install 时捕获、永不判空丢弃——这是本约束的核心修正（现版「为空则 TerminateAtFault」被删除）。
- 三处 fallback 的顺序与语义即基线 HEAD 的 `OldExceptProc(...)` 收尾，只是前面多了 minimal 记录。
- 处理器重入（`GInHandler` 已置位）时维持 fail-fast `TerminateAtFault(1)`：重入说明记录路径自身已坏，链条重试无意义——此为约束 1 白名单的例外出口，保留并注释。

### 约束 3｜VEH 最小化 + 写盘职责收敛

**单一写盘路径** = CrashDumper 内唯一写者 `FlushFaultLog`（`EnsureOutputOpen` + `WriteFile`，输入为预构建 UTF-8 字节缓冲）。全单元（含 ErrorRecorder 借道调用）只此一处落盘代码。

| 路径 | 现状 | 改后 |
|---|---|---|
| VEH first-chance | 构行 + **即时写盘** | 构行 → **仅入内存环形缓冲**（静态 32 槽 × 48 KiB，沿用 `MAX_RECORDS`/dedup/caps），返回 CONTINUE_SEARCH |
| UEF `AutoFixUnhandledFilter` | 构行 + 写盘 | flush 环形缓冲全部行 → 追加 `unhandled` 行 → 一次落盘 → 链旧过滤器（行为不变） |
| ExceptProc 终止路径 | `RecordUnhandledMinimal` 托管串 + `TFileStream` | `RecordUnhandledMinimalRaw`：预分配缓冲构行（level=unhandled）→ 经 `FlushFaultLog` 落 `runtime-errors.jsonl`（落点与消费者契约不变，写者收敛）→ 走约束 2 兜底 |

- 环形缓冲溢出：覆盖最旧（first-chance 本来就 cap 32 条，语义不变）。
- 存活进程的 first-chance 记录留存于内存，落盘触发点：UEF（致命）、单元 finalization（清洁退出）、`TAutoFixCrashDumper.FlushBuffered`（宿主可选安全点；DeepSync 本轮不强制接线）。**旁证口径更新**：致命样本在 `crash-stacks.jsonl` 中应见 `first_chance`+`unhandled` 成对（比现状更完整）；存活样本不再即时落盘（属预期，不是丢失判据）。

### 约束 4｜安装时点显式化

| 路径 | 决定 | 理由 |
|---|---|---|
| V-B（`.dpr` uses 首位 + `Install` 先于 `Application.Initialize`） | **保留** | 显式、可见、单测可达；保证护栏先于 FMX 窗口创建（= TSF 激活触发点）就位；不与约束 1/2 冲突 |
| V-C（单元 `initialization` 自安装 `if not IsConsole`） | **主案拆除** | 库单元隐式改写进程级 `ExceptProc` 是隐藏全局副作用（架构分叉）；其存在依据是第二轮「ShowException 装载锁死锁」理论，该理论已被第三轮 §10.5 口径取代；兜底恢复后，单元初始化阶段回到 RTL 默认 = 基线行为（N1 实证） |
| `Install` 内 `if FActive then` 替换门（15:25 引入，引用数据已撤回） | **主案恢复无条件替换** | 兜底永在后，替换的成本≈纯内存记录；基线 HEAD 即无条件替换，N0 将窗内实证其安全性；非 autofix 启动因此保留「未捕获异常至少留一条记录」的能力（第三轮 RecordUnhandledMinimal 的初衷，保留该能力但零分配） |

**备案（预授权分支，见 §6）**：N1 窗内崩 → 恢复 V-C；N0 窗内崩 → 上游模型证伪，ExceptProc 替换退回 `if FActive` 门并停止，向主控提交分支数据。

## 3. 实现清单（文件级）

| 文件 | 改动 |
|---|---|
| `Core/DeepBase.AutoFix.CrashDumper.pas` | 拆 `WriteFaultRecordInner` → `BuildFaultLine`（仅缓冲）+ `FlushFaultLog`（唯一写者）；新增静态环形缓冲 + `FlushBuffered`；UEF 改为 flush+构行+一次落盘；VEH 去写盘；新增 `WriteBufferedFaultLine`（供 ErrorRecorder 借道，`runtime-errors.jsonl` 落点参数化） |
| `Core/DeepBase.AutoFix.ErrorRecorder.pas` | 重写 `AutoFixGlobalExceptHandler`（白名单体 + 兜底链）；`RecordUnhandledMinimal` → `RecordUnhandledMinimalRaw`（零分配，经单一写者）；`HandleFatal` 调用移出处理器体（`IsFatal && Confirmed` 时记录 level=fatal 后 `TerminateAtFault(2)`，exit-reason.json 职责并入该记录，消费者为 ScenarioRunner 内部，实现时以 grep 复核）；单元头注释按 §10.5 口径重写（删除已撤回的 39/40、20/20 引用） |
| `Core/DeepBase.AutoFix.pas` | 拆除 V-C `initialization` 自安装；`GuardInstalled` 语义改为「dpr 显式 Install 已执行」（bootstrap 日志行不变） |
| `Core/DeepBase.AutoFix.ScenarioRunner.pas` | 仅当 `MarkCurrentFatal` 在处理器体内有托管副作用时做最小剥离（预期仅字段赋值，可不动） |
| `DeepSync.dpr` | 不动（V-B 保留） |

注释纪律：只留 why；全部引用已撤回数据的旧注释一并清理（`WO-20261030-FIX` 块）。

## 4. 单测计划（触到下一层依赖，更深才 mock）

落点 DeepBase `Tests/AutoFix/`，沿用 `ActivateForTest`/`ResetForTest`/`ResetInstallStateForTest` 脚手架：

1. **兜底链顺序**：注入 sentinel `ChainedExceptProc` → raise 逃逸异常 → 断言 sentinel 被调、且调用前 `runtime-errors.jsonl`（或内存缓冲）已含 level=unhandled 行；清除 sentinel → 断言链回 `FOldExceptProc`（用可捕获替身而非真 ShowException）。
2. **零分配断言**：安装计数内存管理器（DeepBase 既有测试设施；无则新增 30 行测试内 nmInstall/nmFree 计数）跑 3 处理器路径，断言处理器体区间计数为零增量。
3. **VEH 内存化**：合成 `TExceptionPointers` 喂 `BuildFaultLine`，断言缓冲行 JSON 合法、dedup 生效、32 条封顶覆盖最旧；`FlushBuffered` 落盘字节与缓冲逐行一致（真实文件句柄，不 mock）。
4. **裸读**：`RecordUnhandledMinimalRaw` 对 EAccessViolation/EStackOverflow 两类产出合法 JSON，后者无栈字段。
5. **回归**：既有 `Test.DeepBase.AutoFix.ErrorRecorder` 全绿（`ResetInstallStateForTest` 语义更新后同步修正其断言）。

## 5. 验收方案（约束 5）

1. **构建双护栏**：`build_all.py` 路径审计 `OK` + `--verify` 三单元 `E1030`（随实现常跑）。
2. **测试门禁**：DeepBase AutoFix 单测全绿 + DeepSync `run_tests.bat` 全量通过（原始输出存档）。
3. **R4-5 窗内验收**：`ime_gate_probe2.ps1 -Count 20 -Tag fix_verify`，护栏全开、非 autofix 普通启动：**载入窗内 20 连 0 崩**；窗外样本单列不进结论。
4. **能力回归**：同一二进制 `--autofix-mode` 下人工触发一个未捕获异常（单测或受控探针），断言记录落盘 + 进程退出码非 0——证明加固没有把 AutoFix 修成哑巴。
5. 全部实验结束后由本方运行 `.tmp\wo013_master\ime_restore.ps1` 关闭实验窗（除非主控另有安排）。

## 6. 决策规则表（实现前预声明，P2/P3 数据驱动）

| P2（A vs D 窗内） | P3-N0（HEAD 体） | P3-N1（HEAD dpr） | 动作 |
|---|---|---|---|
| A≫D（预期） | 0/20（预期） | ≈A 或介于 | 按 §2/§3 主案实现 |
| A≫D | **崩** | 任意 | 模型证伪：处理体不是唯一变量。停止实现，向主控交数据请求裁定 |
| A≈D | 0/20 | 0/20 | 护栏不是窗内致命项：停止实现，重审 §0.3 |
| A≫D | 0/20 | 0/20 且 A 仅在 V-C 时点崩 | 启用备案：恢复 V-C，其余主案不变 |

## 7. 风险与回滚

- ShowException 兜底回到模态弹窗路径：第二轮的理论风险。对策：N0 直接实证该路径窗内行为；若 N0 窗内 0/20，理论不成立，主案安全；实现保留 `ChainedExceptProc` 宿主接管口子，DeepSync 可随时以显式处理器替代模态兜底（独立后续工单，不在本单扩权）。
- 环形缓冲 1.5 MB 静态占用：仅 BSS 惰性提交，且仅护栏进程装载；可接受。
- `runtime-errors.jsonl` 消费者契约：落点不变，仅写者更换；单测 1 锁定行格式。

## 8. 流程说明（连续执行纪律）

主控 2026-10-31 指令为「认领工单并完成开发」，故本设计未停等评审先行落地，评审随 R4-6 报告一并执行；若主控否决任一决策，按 §6 表回退对应分支（改动收敛于 3 个源文件 + 测试，可精确回滚）。P2/P3 严格先于修复代码落地执行（顺序红线）。

---

## §A 补正（2026-10-31 06:35，P2 完成 + minidump 解析后追加；§6 决策表实测命中第 3 行）

### A.1 P2 实测结果推翻 §0.3 的「护栏=致命」半边

`ab_interleave.py` 4 循环 × 每臂 5 连（run1 cycle1 + run2 全 4 循环，控制台原始输出均已存档）：

| | A（护栏全开） | D（护栏全关） |
|---|---|---|
| 载入窗内 | **20/20 崩** | **20/20 崩** |
| 逐循环 | 5/5, 5/5, 5/5, 5/5 | 5/5, 5/5, 5/5, 5/5 |
| 采集器 | first_chance:10/循环 | ABSENT（UEF 亦未写，见 A.3） |

**A ≈ D，4/4 循环零差异** —— §6 决策表第 3 行命中：护栏不是窗内致命项，**R4-4 按 §2/§3 的处理器加固实现停止**。第三轮 §10.5 口径的「致命 = 我方处理器」半边被实验否定（「触发 = TIP 在用户列表」半边继续成立）。

### A.2 minidump 机制解析（`%LOCALAPPDATA%\CrashDumps\DeepSync.exe.57628.dmp`，cdb 分析存档 `dump_57628_analyze.txt`）

故障线程完整栈（自底向上），故障分类 `NULL_CLASS_PTR_READ c0000005`：

```
imm32!ImmSetActiveContext                     ← 主窗口焦点关联
msctf!CtfImeAssociateFocus → CicBridge::AssociateFocus/SetAssociate
msctf!CThreadInputMgr::AssociateFocus → _SetFocus → OnActiveProfileChange
msctf!CThreadInputMgr::ActivateInputProfile → _CreateTip
msctf!TipCreateInstance → combase!CoCreateInstance → CClassCache::CDllPathEntry::LoadDll
KERNELBASE!LoadLibraryExW → ntdll!LdrLoadDll → LdrpLoadDll
ntdll!LdrpPrepareModuleForExecution → LdrpInitializeGraphRecurse → LdrpInitializeNode
ntdll!LdrpCallInitRoutine                     ← loader lock 持有中
jpTSF!GetServicesProfile+0xdfb2               ← jpTSF.ime 的 DllMain
jpTSF+0x966fc → 0x91ed7 → 0x55f6 → 0x7378b → 0x71a21
jpTSF+0x86180                                 ← movzx 读 [0x36]，空类指针
```

结论：**首轮 AV 发生在 jpTSF.ime 自己的 DllMain 内、loader lock 之下、由窗口焦点关联触发**。我方任何处理器（VEH/ExceptProc/UEF）都不在该栈上。1.4 秒后的 AV#2（ntdll 堆内）是 jpTSF 自身 SEH 展开代码在 loader lock 下调用堆函数的二次崩溃——死亡链在 jpTSF+ntdll 内闭合，进程必死，与我方代码无关。这与 A.1 的 A≈D 互为印证。

notepad 对照（主控 10-30 证据 `notepad*_ime_control.csv`）：jpTSF.ime 在 notepad 模块表内、0 WER 事件 —— **同一 DLL 在 notepad 的载入时机/状态下 DllMain 不崩**。故 DllMain 故障是状态/顺序相关的，不是无条件的。

### A.3 顺带修正的两条观察

1. 新增的 UEF 链对本崩溃类是死代码：嵌套异常（分派中的二次 AV）走 ntdll 的直接终止路径，**进程 UEF 根本不被调用**（A 组 10 次 first_chance、0 次 unhandled；D 组完全无输出）。
2. 第三轮 2×2（A 20/20、B 12/20、C 20/20、D 0/20）在「载入率」解释下自洽：A/C 落在载入率 100% 时段、B 的 12/20 = 当时全部载入样本、D 与 C 复跑落在载入率 0% 时段。护栏维度的边际差（B 的 60%）是载入率漂移，不是护栏效应。

### A.4 对原 §2–§5 处置的影响

- §2 的三条硬约束（异常上下文安全/兜底永在/VEH 最小化）作为**独立正确的工程要求**仍然成立，但它们**不是本崩溃的修复**——崩溃发生时我方处理器不在栈上。是否仍按原 §3 实施加固，属工单范围变更，交主控裁定。
- §6 决策表实测命中第 3 行（A≈D）→ 本设计第 4 行「停止实现，重审 §0.3」生效。
- 修复方向转交两条诊断判别实验（`.tmp/wo013e/`，证据性质）：P4a 预载规避（先于 TSF 以 notepad 式早期状态 LoadLibrary jpTSF.ime，令 TSF 的 CoCreateInstance 命中已加载模块、跳过 DllMain）、P4b 极简 FMX 宿主（判「FMX 进程普适 vs DeepSync 特有」）。结果与建议在 R4-6 报告给出。
