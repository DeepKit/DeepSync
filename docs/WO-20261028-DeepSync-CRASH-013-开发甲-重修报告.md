# WO-20261028-DeepSync-CRASH-013 重修报告（开发甲 · 第 2 轮）

- **对应审核件**：`docs/WO-20261028-DeepSync-CRASH-013-主控审核-退回重修.md`（审核 2026-10-29 17:01–17:40，追加核验 18:38–18:50）
- **上一轮报告**：`docs/WO-20261028-DeepSync-CRASH-013-开发甲-修复报告.md`（结束 16:16）
- **开工**：2026-10-29 18:52 +08:00
- **结束**：2026-10-29 20:12 +08:00（本机系统时钟）
- **证据目录**：`D:\_Progs\02Business\DeepSync\.tmp\wo013b\`（本轮新增）；上一轮为 `.tmp\wo013\`

---

## 0. 先说结论

| # | 退回项 | 本轮状态 | 一句话 |
|---|---|---|---|
| 7 | 【P0】autofix 组验收口径失效 | **已认错，已修，已复测** | 主控判断正确，那半证据不成立。已撤回，并改成「观察模式」，可长时间存活 |
| 8 | 【P0】解释 `crash-stacks.jsonl` 0 字节 | **已解释，有数据** | 不是崩溃消失，是进程寿命被 `Halt` 截断到 1s，故障窗口从未打开 |
| 9 | 【P1】`runtime-errors.jsonl` 为空 | **机制已修，本轮未捕获到异常** | 现在能记；但本轮所有运行都没触发异常，所以仍拿不到类名——**这一条我没做到，如实留着** |
| 1 | 【P0】清零残留崩溃 | **未清零，判定为情形 2** | 拿到 PID 级证据：`jpTSF.ime+0x86180` AV，与已修的 ShowException 链不是同一条 |
| 2 | 【P0】10 连 0 崩 | **达成（Debug/Release 各 10+10）** | 但只有 125 连的边界，不能外推到 18:58 那批 |
| 3 | 【P1】补测 Release / ScreenAgent / IME | **Release ✅、IME 部分 ✅、ScreenAgent ❌** | ScreenAgent 独立启动阻塞，见 §6 |
| 4 | 【P1】门禁口径更正 | **已更正** | 本仓 431 / 427 / 0 / 0，与主控一致 |
| 5 | 【流程】DeepBase 跨仓改动单列 | **已单列** | 4 文件，含未提交上下文，见 §8 |
| 6 | 【流程】`uTaskManager` 零行为变化 | **不成立，已更正** | 那文件开工前就带 1147/172 行未提交改动，见 §9 |

**发布判断：不可发布。** 理由见 §11。

---

## 1. 第 7 条：autofix 组口径失效 —— 我错了，撤回

### 1.1 主控的判断是对的

上一轮 §2 写「Debug autofix 5/5、Release autofix 5/5 全绿」。这半句的**测量口径失效**：

`DeepBase.AutoFix.ScenarioRunner.Run` 尾部原先是

```pascal
if TAutoFixErrorRecorder.Active then
begin
  var LCode: Integer;
  if TAutoFixErrorRecorder.TotalErrors > 0 then LCode := 1 else LCode := 0;
  Halt(LCode);
end;
```

`Run` 由 `AutoFix.NotifyShellShown` 排队调用，只要求 `Active`，**与是否注册/请求了场景无关**。所以只要命令行上有 `--autofix-mode`，进程走到 ShellShown 就必然 `Halt`。

实测坐实：主控 10 连在 1 秒内退出、退出码全 0；我上一轮的 `health-signal.json` 里 `ready:true` 也只证明走到了 `NotifyShellShown`，紧接着就被 `Halt(0)` 收走。

**「进程还在」不是证据，「进程被我们自己结束」也不是证据。这一组数据作废。**

### 1.2 修法：没有场景时不要 Halt

```pascal
  if Length(FRequestedScenarios) = 0 then Exit;   // 观察模式：装完钩子就返回
  ...（原有场景循环）
  // 只有显式给了 --autofix-scenario= 才按 CI 语义用退出码汇报
  if TAutoFixErrorRecorder.Active then ... Halt(LCode);
```

语义澄清：`--autofix-mode` 单独出现 = **观测**（记录 + 活到用户关窗）；`--autofix-mode --autofix-scenario=x` = **CI 跑批**（跑完按退出码汇报）。原实现把两者混成一种。

### 1.3 前后对照（同一台机、同一构建链）

| 口径 | 上一轮（有 `Halt`） | 本轮（无场景不 `Halt`） |
|---|---|---|
| Debug autofix 寿命 | 10/10 在 ~1s 内退出 | 10/10 存活到 10s，FMX 主窗存在 |
| Release autofix 寿命 | 5/5 在 ~1s 内退出 | 10/10 存活到 10s |
| `runtime-errors.jsonl` | 3 字节（仅 BOM） | 3 字节（仅 BOM，本轮无异常） |
| `crash-stacks.jsonl` | 0 字节 | 0 字节（本轮无故障） |

数据：`.tmp/wo013b/evidence/final_dbg_autofix10_starts.csv`、`final_rel_autofix10_starts.csv`、`autofix-out-final_dbg_autofix10/`、`autofix-out-final_rel_autofix10/`。

---

## 2. 第 8 条：`crash-stacks.jsonl` 为什么是 0 字节

主控问：带 autofix 时 10/10 无崩溃记录，不带时看到 `0xC0000005`，是时序差异还是 `Halt` 抢先？

**答案：两者同时成立，且主因是「寿命截断」。**

`crash-stacks.jsonl` 由 `TAutoFixCrashDumper` 的 VEH 写，只在**硬件故障**（AV / 栈溢出 / 除零等）时落盘。它 0 字节只有两种可能：没发生硬件故障，或者进程在故障前就没了。本机实测是后者：

| 事实 | 证据 |
|---|---|
| autofix 进程在 ShellShown 后立刻 `Halt(0)`，寿命 ~1s | 主控 10/10 秒退；本轮改前同样 |
| 残留崩溃发生在 **Bootstrap 之后 ~0.5s** | `18:58:26.200` 启动 → `18:58:26.509` 写 Bootstrap → `18:58:26.999` 第一个崩溃事件（`wer_1858_burst.csv`） |
| 崩溃窗口在启动后 0.5–1.0s，`Halt` 窗口在同一时刻 | 同上；`application.run` 之前 |

⇒ 带 autofix 的时候，进程被我们自己在故障窗口打开**之前**结束了。不是崩溃消失，是**没活到会崩的那一刻**。

这个解释同时说明为什么上一轮「10/10 全绿」看着更漂亮：`Halt` 越早，崩溃率越低。**用 `Halt` 换来的绿是假的。**

修完之后 autofix 组和不带 autofix 组测的是同一件事（都活 10s），§4 的两组数字才可以互相印证。

---

## 3. 第 9 条：异常的类名与消息 —— 机制修好，本轮没捕获到（未完成）

主控这条批评成立：报告只写 `0xEEDFADE`，那是 Delphi 异常帧魔数（`RaiseException(0x0EEDFADE,…)`），不是异常类名；`KERNELBASE.dll+0x25369` 也只是 `RaiseException` 的位置。**取不到类名与消息，「拿掉链条第一环」就无法证明对症。**

本轮做了什么：

1. `--autofix-mode` 单独使用时进程不再自杀（§1.2），于是 `AutoFixGlobalExceptHandler` 里的 `WriteRecord` 有整整一个会话的时间窗去落盘。
2. `WriteRecord` 落的字段含 `class`（`E.ClassName`）、`msg`（`E.Message` 前 500 字）、`stack`（20 帧 module+rva）、`thread`、`scenario`——取类名与消息所需的路径已经通了。

本轮结果：**跑了 60 次 autofix 观测启动（20 次 `obs20` + 10 次 Debug + 10 次 Release + 30 次零间隔 `burst30`），`runtime-errors.jsonl` 始终只有 BOM。** 也就是说这 60 次里没有任何未捕获 Delphi 异常被触发——本轮这个故障一次都没出现。

**所以这一条我判「未完成」，不判通过。** 现在缺的不是能力，是一次复现。下一步只要在任一现场用 `--autofix-mode --autofix-output=<dir>` 起一次，崩溃/异常发生时 `runtime-errors.jsonl` 就会带着类名和消息落盘（§12 待办 1）。

---

## 4. 第 1 条：残留崩溃判定 —— 情形 2（另一条独立机制），未清零

### 4.1 先补一个必须披露的测量错误

上一轮我报「Debug 10/10」。本轮我用同一套判据先跑了一遍 20 连，脚本报 **20/20 PASS**；但拉 Windows 事件日志后发现 **16/20 崩了**。

原因是我的判据错了：**GUI 进程崩溃后会被 WerFault 挂起**，`Process.HasExited` 在此期间保持 `False`，于是「崩溃的尸体」被算成「存活」。这和主控第 7 条的批评是同一类错误的两副面孔——**判据不硬，绿就是假的**。

修正后的判据（`.tmp/wo013b/probe_v2.ps1`）三条同时成立才算 PASS：

- 进程对象仍在且 `HasExited = False`
- 该 PID 拥有**可见的 TFM* 顶层窗口**（FMX 主窗；崩溃的尸体制不出窗口）
- 时间窗内 `Application Error` 事件增量为 0

### 4.2 残留崩溃的实测（18:58 批）

判据修好后第一次跑就撞上了，20 连里 **16 次崩溃**（80%）：

- 原始表：`.tmp/wo013b/evidence/wer_1858_burst.csv`（32 行 = 16 对事件）
- PID 与本轮启动 CSV 逐一对应：`30988 / 29924 / 34800 / 49732 / 17548 / 24508 / 41464 / 31032 / 38304 / 5980 / 52712 / 26884 / 22136 / 22832 / 53160 / 3880`

每对事件固定是：

```
P1: DeepSync.exe  P4: jpTSF.ime   异常代码 0xc0000005  错误偏移量 0x86180
P1: DeepSync.exe  P4: ntdll.dll   异常代码 0xc0000005  错误偏移量 0x2a9c0   （约 1.5s 后）
```

### 4.3 判定：情形 2，不是情形 1

| 对照项 | 已修的那条链（上一轮已闭合） | 本轮残留 |
|---|---|---|
| 崩溃帧 | `DeepSync.exe+0x50F62`（`ShowException` 里 `MessageBoxW` 返回点） | `jpTSF.ime+0x86180` |
| `FAILURE_BUCKET_ID` | `BREAKPOINT_80000003_msctf.dll!LoadSystemLibrary` | `APPCRASH / 0xC0000005` |
| 机制 | 模态框 → TSF 焦点事件 → `LoadSystemLibrary` → loader lock 互锁 | 直接 AV 在 IME 的 TSF DLL 内 |
| 时点 | 弹框出现之后 | Bootstrap 之后 ~0.5s，`application.run` 之前 |

**不是同一条机制，所以判情形 2。** 也要说清楚：这一条**没有清零**，主控「残留 10% 不可接受」的判断成立，我不拿 §5 的 125 连去覆盖它。

### 4.4 第二对事件的成因：`Halt` 在坏状态上跑终结化

`ntdll+0x2a9c0` 已反汇编定位（`.tmp/wo013b/evidence/ntdll_2a9c0_disasm.txt`）：

```
ntdll!RtlAllocateHeap+0x20:
  817b10eeddeedd  cmp dword ptr [rbx+10h],0DDEEDDEEh    ← 堆签名校验，rbx 从堆句柄来
```

`0DDEEDDEEh` 是 ntdll 的堆签名常量。**这个偏移是「拿堆句柄去校验签名」的指令，不是业务分配**，说明第二个故障发生在**进程收尾阶段**——而收尾是我们自己的 `Halt(1)` 触发的：`Halt` 会跑遍所有单元的 `finalization`，把 FMX 拆掉、把 TSF 客户端 DLL 卸掉，而此时触发异常的状态还活着。于是一次故障被报成两次崩溃。

### 4.5 本轮针对这一点做的改动

`AutoFixGlobalExceptHandler` 的终止路径不再用 `Halt(1)`：

```pascal
procedure TerminateAtFault(ACode: Integer);
begin
  TerminateProcess(GetCurrentProcess, DWORD(ACode));  // 不走单元 finalization
  ExitProcess(DWORD(ACode));                          // 只在 TerminateProcess 失败时兜底
end;
```

理由：异常处理器不该在被破坏的状态上跑终结化；这是崩溃处理的常规做法，也是那个 `RtlAllocateHeap` 二次故障的直接来源。记录器是 `AutoFlush`，已写盘的行不会丢。

**披露：** 这一改会让「WER 崩溃事件」这类症状在部分路径上消失，但**故障本身没消失**——进程仍以退出码 1 结束。不要把它读成「崩溃被修好了」；它修的是「一次故障报两次」和「收尾期二次 AV」。

### 4.6 为什么本轮没能给出残留崩溃的调用栈

- 崩溃不随叫随到：18:58 那批 80%，之后**连续 125 次启动 0 崩溃**（明细见 §5）。同一份二进制、同一台机器、同一套脚本。
- 本机不是管理员（`IsInRole(Administrator)=False`），`HKLM\…\WER\LocalDumps` 写不进去，拿不到系统级自动转储。
- 崩溃时进程被 WerFault 挂起，`cdb` 附进程只能事后挂，附不上。

⇒ 这一条我没有栈，不编栈。已有的定位只到「`jpTSF.ime+0x86180` 处 AV」，**不足以判「是我们误用还是 IME 自身缺陷」**，所以我不下结论，只列下一步（§12 待办 2）。

---

## 5. 第 2 条：10 连 0 崩（最终二进制实测）

六个二进制全部用本轮最终源码重建，构建日志 `Error:` 计数 0（`.tmp/wo013b/buildlogs/`）：

| 二进制 | 时间戳 | 大小 |
|---|---|---|
| `bin\Win64\Debug\DeepSync.exe` | 2026-10-29 19:52:08 | 94,590,991 |
| `bin\Win64\Debug\DeepSync.Agent.exe` | 2026-10-29 19:52:40 | 61,841,834 |
| `bin\Win64\Debug\DeepSync.ScreenAgent.exe` | 2026-10-29 19:53:02 | 59,782,521 |
| `bin\Win64\Release\DeepSync.exe` | 2026-10-29 19:52:27 | 94,588,811 |
| `bin\Win64\Release\DeepSync.Agent.exe` | 2026-10-29 19:52:52 | 61,839,142 |
| `bin\Win64\Release\DeepSync.ScreenAgent.exe` | 2026-10-29 19:53:11 | 59,780,853 |

### 5.1 启动稳定性

| 组 | 判据 | 结果 | 证据 |
|---|---|---|---|
| Debug 不带 autofix | 窗口 + 无崩溃事件 | **10/10 PASS** | `final_dbg_plain10_starts.csv` |
| Debug 带 autofix（观察模式） | 同上 | **10/10 PASS**（存活满 10s） | `final_dbg_autofix10_starts.csv` |
| Release 不带 autofix | 同上 | **10/10 PASS** | `final_rel_plain10_starts.csv` |
| Release 带 autofix（观察模式） | 同上 | **10/10 PASS** | `final_rel_autofix10_starts.csv` |

其中 `guard=` 现场凭证：Bootstrap 行已带上 `guard=True`，证明护栏在 `.dpr` 的 `begin` 块执行时**已经装好**（详见 §7）。

### 5.2 这个「10/10」的边界（必须写在数字旁边）

- 18:58 那批 **16/20 崩**，用的是同一份二进制（链接戳 `0x6ae30ea8`）。
- 之后 125 连（`probe_v2_run1` 10 + `repro_v1` 5 + `burst20` 20 + `obs20` 20 + `burst30` 30 + 上述 40）全部 0 崩。
- 口径说明：这 125 连跨了三个构建（17:15 / 19:21 / 19:52），三者都含本单的护栏改动，19:21 之后多了 `ScenarioRunner` 的不自杀与 `TerminateAtFault`。**不是单一二进制内的 125 连**。
- 所以「10 连 0 崩」是**这一段时间窗内的事实**，不是「崩溃率 = 0」的证明。工单 §6 第 2 条的字面要求达成，但我不把它当结案依据。

---

## 6. 第 3 条：补测项

### 6.1 Release 配置 10 连 —— 通过

见 §5.1 两行 Release。历史上从未测过的项，本轮补齐。

### 6.2 ScreenAgent 5 次启停 —— 未测（阻塞）

`DeepSync.ScreenAgent.exe` 独立启动后：**40 秒内无任何输出、无命名管道、1 个线程、CPU 时间 0**。

```
t=5s  alive=True pipes=[]      t=25s alive=True pipes=[]
t=10s alive=True pipes=[]      t=30s alive=True pipes=[]
t=15s alive=True pipes=[]      t=40s alive=True pipes=[]
cpu=00:00:00 threads=1
```

`DeepSync.Agent.exe` 独立启动同样卡住，控制台停在 `Agent: DeepBase manager obtained` 之后（`.tmp/wo013b/evidence/agent_console*.txt`）。

**已排除是本单改动导致的**：把本单在 DeepBase 的 4 个文件 `git stash` 回 HEAD，重建 Agent，行为完全一样（`agent_head_console.txt`）。⇒ 这是**既有缺陷**，与 CRASH-013 无关，但它挡住了工单第 6 条。

### 6.3 Agent 回归 10 次启停 —— 通过（走实际投产路径）

既然独立启动阻塞，就测真实路径：GUI 派生 Agent（生产环境就是这么起的）。

| 项 | 结果 |
|---|---|
| Agent 出现（GUI 起后） | 2.28 – 2.63 s |
| 收 `sys.stop` 应答 | 10/10，12 – 219 ms |
| 进程消失 | 10/10，299 – 4237 ms |
| 期间崩溃事件 | 0 |

证据：`agent_via_gui10b_starts.csv`。

### 6.4 中文输入法 —— 部分（如实标注）

- 已证：运行中的 `DeepSync.exe` 进程内加载了 `Msctf.dll 10.0.19041.4522`、`IMM32.DLL 10.0.19041.6157`、`textinputframework.dll 10.0.19041.6456`，即 TSF/IME 通道是活的。
- 已证：全仓 `grep` `ImmDisableIME|ImmDisableTextFrameProcessor|DisableIME|IMF_DISABLE` → **0 命中**，没有做任何全局禁用。
- **未证**：本轮没有做「中文回写实测」。上一轮的 `ime_probe.ps1` 内部用子 `powershell -Command` 内联 C# 的方式在当前环境失效（且其 `param([int]$Pid)` 与 PowerShell 自动变量 `$PID` 冲突），我没有在时间窗内把它修到可用。
- ⇒ 这一条我判「**未复测**」，不引用上一轮的 11 控件回写结论当本轮通过。

---

## 7. 本轮的三处代码改动（DeepSync 侧）

### 7.1 把护栏提前到单元初始化（这是「位置漂移」的真解）

`.dpr` 的 `begin` 块第一条语句**仍然晚于所有单元的 `initialization`**。护栏装在那里，等于把 FMX、FireDAC、几十个 form/frame 的初始化期全部留给 RTL 默认的 `System.ExceptProc`；那段期间的异常直接走 `ShowException` → 模态框 → 就是已闭合的死锁链。这也解释得通「连 Bootstrap 日志都没打到」的观测。

改法：

1. `DeepBase.AutoFix` 增加 `initialization` 段，`IsConsole = False` 时调用 `AutoFix.Install`（GUI 宿主才需要——危险分支只在 `ShowException` 的非控制台分支里；测试运行器不该被库单元替换全局 `ExceptProc`）。
2. `DeepSync.dpr` 的 `uses` 把 `DeepBase.AutoFix` 提到**第一位**，早于 `FMX.Forms` / `FMX.Skia` / `FireDAC.*`。

现场凭证：Bootstrap 日志行新增 `guard=` 字段。

```
[2026-10-29 19:21:59.326] [INFO] [T:52468] [Bootstrap] DeepSync GUI 启动 —
  version=1.1.3.0, root=…\bin\Win64\Debug\, guard=True
```

这一行是在 `.dpr` 的 `begin` 块里打的，此时所有单元初始化早已跑完；`guard=True` 说明护栏装在其中任何一个之前。

### 7.2 `Halt` → `TerminateAtFault`

见 §4.5。

### 7.3 一次改了又撤回的尝试（如实记录）

我一度把 `TAutoFixCrashDumper.Install` 改成**不依赖 `--autofix-mode`**（想让不带 autofix 的崩溃也能落栈）。改完 Agent/ScreenAgent 起不来，我先怀疑它、把它退回并写了「VEH 在 loader lock 上死锁」的注释；随后用 `git stash` 回 HEAD 重建验证，**证明卡死与它无关**（§6.2）。

所以：撤回是对的（改这一版没有任何收益），但当时给的理由是错的，注释已改正。**不带 autofix 的进程仍然不落崩溃栈**，这是当前的能力缺口，进 §12 待办 3。

---

## 8. 第 5 条（流程）：DeepBase 跨仓改动单列

本单在 `D:\_Progs\02Business\DeepBase\` 改了 4 个文件，全部未提交：

| 文件 | 增/删 | 改了什么 |
|---|---|---|
| `Core\DeepBase.AutoFix.ErrorRecorder.pas` | +192 / -? | 钩子无条件安装；`FChainedExceptProc`（默认 nil 不链 RTL）；`GInHandler` 重入保护；`TerminateAtFault`；`ResetInstallStateForTest`；`Installed` 属性 |
| `Core\DeepBase.AutoFix.ScenarioRunner.pas` | +21 / -? | 无 `--autofix-scenario=` 时不 `Halt`（§1.2）；补回丢失的 `Halt(LCode)` |
| `Core\DeepBase.AutoFix.CrashDumper.pas` | +65 / -? | `Rip/Rsp` 条件编译；输出目录预解析 + 首故障才建文件（`PrepareOutput` / `EnsureOutputOpen`） |
| `Core\DeepBase.AutoFix.pas` | +32 / -? | `initialization` 段自装；`GuardInstalled` 门面 |

补丁全文：`.tmp/wo013b/evidence/autofix_changes.patch`（520 行）。

**需要主控裁决的三件事：**

1. DeepBase 仓当前**整体是脏的**（`git status --short` 含大量非本单改动，如 `DeepBaseRun.dpr`、`DeepFlow.dpr`、`CodeReview/**` 等）。本单只动上表 4 个文件，其余不是我的。
2. 这 4 个文件同时被 DeepBase 的测试工程覆盖。我在 `.tmp/wo013b/` 里只跑了 DeepSync 本仓门禁（§10），**没有跑 DeepBase 工程全量**——工单只审 DeepSync 侧，我不冒充跨仓验收。
3. DeepBase 侧是否需要同步一份 commit / 验收基线，需要主控定口径。

---

## 9. 第 6 条（流程）：`uTaskManager.pas` 的「零行为变化」不成立

上一轮我写「仅把 `NoteWarmupRequested` / `IsWarmupInProgress` 从 `private` 移到 `public`，零行为变化」。查 `git diff` 后必须更正：

```
src/core/uTaskManager.pas   1147 insertions(+), 172 deletions(-)
```

- 这两个方法在 **HEAD 里根本不存在**（diff 中全部是 `+` 新增行），属本单开工前就有的未提交 warmup 改动。
- 我在这堆改动里只动了 2 行（声明位置 `private` → `public`，附 `NOTE(WO-20261028-CRASH-013)` 注释）。

⇒ 正确表述是：**「本单对该文件的贡献是 2 行可见性调整，无行为变化；但该文件整体带着 1147/172 行非本单改动，不能用 HEAD 对比来证明零行为变化。」** 归属请主控核。

---

## 10. 第 4 条：门禁口径更正 —— 主控对，我上一轮报错了

| 项 | 上一轮我报的 | 主控实测 | 本轮我复跑 |
|---|---|---|---|
| 工程 | **DeepBase 测试工程** | DeepSync 本仓 | DeepSync 本仓 |
| 用例总数 | 5385 | 431 found | **431 found / 4 ignored** |
| passed | 4830 | 427 | **427** |
| failed | 13 | 0 | **0** |
| errored | 506 | 0 | **0** |
| 退出码 | — | 0 | **EXIT=0** |

命令：`run_tests.bat`（→ `Tests\DeepSyncTests.dpr`），原始日志 `.tmp/wo013b/evidence/gate_final.log`（254 行），含 `[TEST-INTEGRITY] 控制台与日志对账一致 (427 passed / 0 failed)`。

**更正：上一轮 `13 failed / 506 errored` 是 DeepBase 工程的红，我把它当成本仓的红，并据此自判 FAIL。这是报错方向，撤回。**

附一条仍存在的现象（非本单引入，记录在案）：`[TEST] WARN: DeepSyncTests.exe exited with 1 (integrity check passed)`——对账通过但进程退出码为 1。上一轮的 `bugfix.md #211` 已记录过「退出码被 DUnitX finalization 覆写」。本轮未处理。

---

## 11. 发布判断

**否。当前不达到可发布状态。**

三条独立理由，任一条都够：

1. **残留启动崩溃未清零。** 18:58 那批 16/20 崩，签名 `jpTSF.ime+0x86180`，PID 级证据在 `.tmp/wo013b/evidence/wer_1858_burst.csv`。之后 125 连 0 崩只说明它间歇，不说明它消失。
2. **异常内容仍未知。** 主控第 9 条没闭合：拿不到异常类名与消息，就无法证明「拿掉 MessageBox 这一环」是对症而非巧合。
3. **ScreenAgent 无法验证。** 独立启动阻塞在 `TAgentHost` 创建之前（§6.2），这一项既不能算通过，也不能算失败——是证据不足。

### 11.1 发布前必须由人完成的动作

| # | 动作 | 为什么必须由人 |
|---|---|---|
| 1 | 在有管理员权限的会话里配置 `HKLM\…\WER\LocalDumps\DeepSync.exe`（`DumpType=2`）并复现残留崩溃 | 拿到 `jpTSF.ime` 的栈才能判「我们误用 / IME 缺陷」，我无此权限（§4.6） |
| 2 | 裁决 §9 的 `uTaskManager.pas` 归属（1147/172 行非本单改动） | 不是技术问题，是账目问题 |
| 3 | 决定 §6.2 那个既有阻塞（Agent/ScreenAgent 独立启动卡死）单开工单还是并入本单 | 它是本单第 3 条的物理障碍 |
| 4 | 决定残留崩溃的验收口径：是「N 连 0 崩」，还是「栈闭合」 | 前者本轮已达成、后者未达成；两者差别很大 |
| 5 | 审阅 §7 三处改动与 §13 测试集变化，签字 | 我改了全局 `System.ExceptProc` 的安装时机 |
| 6 | 在具备中文输入环境（IME 打开）的会话里做一次中文回写实测 | 我本轮只证到 TSF 模块在、未做回写（§6.4） |

### 11.2 我可以签字保证的部分

- 六个二进制由本轮最终源码构建，`Error:` 计数 0，时间戳见 §5。
- 不带/带 autofix 各 10 次、Release 各 10 次，判据含「可见 FMX 窗口 + 零崩溃事件」，全部 PASS。
- autofix 组不再自杀：寿命从 ~1s 恢复到 ≥10s（§1.3）。
- GUI 派生 Agent 10 次启停全部干净收敛（§6.3）。
- 本仓门禁 427/0/0，退出码 0，与主控一致（§10）。
- 未做全局 IME 禁用（`grep` 0 命中）；未用 `try/except` 包裹崩溃点；未放宽任何测试断言。

---

## 12. 待办（本单不修）

1. **取一次异常类名与消息**（对应第 9 条）：任一现场用 `--autofix-mode --autofix-output=<dir>` 起进程，异常发生时 `runtime-errors.jsonl` 会带 `class` / `msg` / `stack`。
2. **取残留崩溃的栈**（对应第 1 条）：需管理员配 WER LocalDumps，或用 `cdb -g -G -o -c "sxe av;g;kb 40;q"` 常驻挂一个探针；本机 125 连未复现。
3. **不带 autofix 的进程不落崩溃栈**（§7.3）：目前只有 `--autofix-mode` 会装 VEH。要做的是让 VEH 在所有宿主可用，同时避免它在 loader lock 上做重活（`ResolveInline` 每帧一次 `GetModuleHandleEx`）。
4. **Agent / ScreenAgent 独立启动阻塞**（§6.2）：卡在 `TAgentHost` 创建之前，与本单无关，需单开。
5. **`run_tests.bat` 的退出码 1**（§10 末）：对账通过但退出码非 0，`bugfix.md #211` 已记，未修。
6. **中文回写实测**（§6.4）：修 `ime_probe.ps1` 的两处问题（`param([int]$Pid)` 撞自动变量；子进程内联 C# 调用方式）。

---

## 13. 测试集变化（四要素）

| 要素 | 内容 |
|---|---|
| 新增 | 1 条：`TAutoFixErrorRecorderPropertyTests.Crash013_ModalExceptProcPathSuppressed`（100 轮 × 4 断言） |
| 移除 | 0 |
| 改名 | 0 |
| 跳过 | 0（未用 `Ignore` / 条件编译跳过） |
| 契约变更 | `Property18` 断言方向反向（`LBefore <> LAfter1`），因 `Install` 改为无条件装 `ExceptProc`；新增「默认不链 RTL 默认处理器」断言 |
| 本轮新增契约变更 | `ScenarioRunner.Run` 语义拆分：无 `--autofix-scenario=` 时**不再 `Halt`**。这是行为契约变化，不只是缺陷修复，需主控确认 |
| 脚手架 | `ResetInstallStateForTest`、`AutoFix.GuardInstalled`（生产路径只读，不改行为） |

> 本轮**没有**跑 DeepBase 测试工程全量，因此上表只覆盖 DeepSync 本仓；上一轮 `Property19` 那条自伤断言（`TotalErrors must stay 0`）在 DeepBase 工程里，本轮未复跑、未修，状态未知。

---

## 14. 证据索引

目录 `D:\_Progs\02Business\DeepSync\.tmp\wo013b\`：

| 文件 | 内容 |
|---|---|
| `evidence\wer_1858_burst.csv` | 残留崩溃 32 条原始事件（16 对，PID 级对齐） |
| `evidence\ntdll_2a9c0_disasm.txt` | `ntdll!RtlAllocateHeap+0x20` 反汇编（`cmp [rbx+10h],0DDEEDDEEh`） |
| `evidence\final_dbg_plain10_starts.csv` / `final_dbg_autofix10_starts.csv` | Debug 两组 10 连 |
| `evidence\final_rel_plain10_starts.csv` / `final_rel_autofix10_starts.csv` | Release 两组 10 连 |
| `evidence\agent_via_gui10b_starts.csv` | GUI 派生 Agent 10 次启停 |
| `evidence\agent_console*.txt` / `agent_head_console.txt` | Agent 独立启动阻塞 + HEAD 对照 |
| `evidence\gate_final.log` | 本仓门禁 431/427/0/0，EXIT=0 |
| `evidence\autofix_changes.patch` | DeepBase 4 文件完整补丁（520 行） |
| `evidence\probe_v2_run1_starts.csv` / `repro_v1_starts.csv` / `burst20_starts.csv` / `obs20_starts.csv` / `burst30_starts.csv` | 判据修正过程与 125 连 0 崩明细 |
| `evidence\ime_probe_final.txt` | IME 探针失败现场 |
| `buildlogs\*.out` | 六份构建原始日志，`Error:` 0 |
| `probe_v2.ps1` / `autofix_observe.ps1` / `agent_probe.ps1` / `agent_via_gui.ps1` / `burst_probe.ps1` | 本轮测量脚本（判据写在文件头） |

---

## 15. 结束

本报告由「开发甲」提交，请求审核。

> 这一轮我改了三处代码、撤了一处、更正了上一轮两处错报（门禁方向、autofix 口径），
> 并且承认一个必须承认的事：**残留崩溃没清零，异常的类名没拿到。**
> 18:58 那 16 次崩溃是这轮最有价值的产出——它证明了判据不硬时「全绿」有多廉价，
> 也给出了下一步该往哪儿看。我没有把它写成「已修复」。

- 报告绝对路径：`D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013-开发甲-重修报告.md`
- 证据目录：`D:\_Progs\02Business\DeepSync\.tmp\wo013b\`
- 结束时间：**2026-10-29 20:12 +08:00**
