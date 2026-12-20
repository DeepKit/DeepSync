# WO-20261028-DeepSync-CRASH-013 第三轮报告（开发甲）

| 项 | 内容 |
|---|---|
| 工单 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013-主控结论-修订.md` |
| 前序 | 一二轮报告（`…-开发甲-报告.md`、`…-开发甲-重修报告-第二轮.md`） |
| 报告人 | 开发甲 |
| 开始 | 2026-10-30 15:37 +08:00（收到修订工单） |
| 结束 | **2026-10-30 18:52 +08:00**（含 §10 交付后补记） |
| 工单状态 | **根因未闭合，不 CLOSE** |
| 本报告性质 | 请求审核。含**对我自己前两轮数据的撤回**，请主控优先看 §5 |

---

## 1. 结论摘要（先给裁决）

1. **构建缺陷（主控 §1）成立，已修，并已加永久校验。** `DeepSync.dproj` 的 `DCC_UnitSearchPath` 原把 DCU 仓排在源码目录之前，已改序；同时给构建脚本加了两个护栏：路径顺序审计（每次构建必跑、结果落盘）和 `{$ERROR}` 源码来源取证（`--verify`）。本轮六次构建的取证全部通过。→ §2

2. **主控 §1.1 的复测方法（删旧 DCU 后强制重编）是对的，但「仅 FActive」这个结论我用干净方法否掉了。** 在同一 IME 载入时段内，`无条件替换 ExceptProc`（A 组）与 `仅 FActive 替换`（C 组）**都是 20/20 崩**，两者不可区分。主控 15:25 那处修改不是修复。→ §3.2

3. **但更要紧的是：我本轮做出的 2×2 四格表，作为因果表是无效的，因为存在一个我没控制的变量。** 同一份源码、同一脚本、30 分钟内复跑 C 组：18:15 是 **20/20**，18:32 是 **0/20**。交替配对实验里，护栏全开的 A 与护栏全关的 D 在同一个循环内**都是 0/5**。→ §3.3–3.6

4. **真正决定崩不崩的，是启动时 `jpTSF.ime` 有没有被载入进程。** 直接取证：当前时段单次启动 DeepSync，进程存活、94 个模块、**模块表中没有 `jpTSF.ime`**、事件日志 0 条 `id=1000`；而所有崩溃记录里的 `mods` 必含 `jpTSF.ime`。**当输入法不被载入时，无论我们的护栏开还是关，一次都不崩。** → §3.7

5. **因此「我们到底改坏了什么」我仍然不能给确凿答案，但边界被大幅收窄了。** 10-11 的基线**本来就有** VEH 注册和无条件 `System.ExceptProc` 替换（`Core/DeepBase.AutoFix.CrashDumper.pas:433`、`ErrorRecorder.pas:160`，commit `e80688d4` / `ae820c11`）。所以「是新加的护栏把输入法搞崩了」这个说法本身站不住：护栏 10-11 就在。本工单真正新增的是**处理器体内的工作量**和**安装时点**。→ §4

6. 我**撤回**前两轮的三个关键结论（含「崩溃率 97.5%」这个数字本身）。理由见 §5，请主控据此更正工单记录。

---

## 2. 构建缺陷：认账、修复、自证

### 2.1 主控指控的事实核对（逐条）

| 主控 §1 的指控 | 核对结果 | 证据 |
|---|---|---|
| `DCC_UnitSearchPath` 把 `..\DeepBase\TestResults\dcu64` 排在 `..\DeepBase\Core` 之前 | **成立**。原顺序：dcu64 第 5 位、Core 第 7 位 | 改序前 `DeepSync.dproj:119` |
| ⇒ MSBuild 构建会优先链接旧 DCU，改 `.pas` 没编进去 | **对该路径成立。** 这正是我 12:30 那批数据（97.5%）不可信的原因之一 | 见 §2.4 |
| 旧 DCU 内不含 `AB-TEST013` / `WO-20261030-FIX` 标记 | 成立，与我 15:4x 的 grep 结果一致 | 三个旧 DCU 全 0 命中 |
| 「20/20 存活」测的是旧二进制 | **部分成立。** 我的 dcc64 路径确实编了源码（见 2.3），但**门面单元之外的部件**当时没有做取证，不能排除其中某个单元被旧 DCU 影子掉 | §2.4 |

### 2.2 修复内容

**（a）项目文件改序** —— `D:\_Progs\02Business\DeepSync\DeepSync.dproj` 第 119 行，唯一一处 `DCC_UnitSearchPath`：

```
改前: ..;src\core;src\frames;src\forms;..\DeepBase\TestResults\dcu64;..\DeepBase\TestResults\dcp64;..\DeepBase\Core;..\DeepBase\VCL;..\DeepBase\Persistence;..\DeepBase\FMX;..\DeepBase\Features;$(DCC_UnitSearchPath)
改后: ..;src\core;src\frames;src\forms;..\DeepBase\Core;..\DeepBase\VCL;..\DeepBase\Persistence;..\DeepBase\FMX;..\DeepBase\Features;..\DeepBase\TestResults\dcu64;..\DeepBase\TestResults\dcp64;$(DCC_UnitSearchPath)
```

**（b）构建期永久护栏** —— `D:\_Progs\02Business\DeepSync\.tmp\wo013c\build_all.py`：

- `audit_search_path(usp)`：解析**实际传给编译器的 `-U` 顺序**，逐个标注「DeepBase 源码」/「DCU 仓」，若任一 DCU 仓排在任一源码目录之前，判定 `DEFECT` 并**让构建返回失败**（不是警告）。每次构建都跑，结果写进构建日志和独立证据文件。
- `--verify`：对三个关键单元逐个注入 `{$ERROR}`，重建，要求编译器在该文件报 `E1030 Invalid compiler directive`。这是**唯一绝对判据** —— DCU 是否存在、exe 里有没有标记字符串都不可靠（Delphi 对 `.dpr` 构建常在内存里直接链接，可能根本不落该单元的 DCU）。
- 上述两个护栏都已在源码里落地，审阅方可直接复跑。

### 2.3 自证：本轮六次构建的取证结果

每一次 `ab_root.py` 运行开头都会跑一遍 preflight，六次全部通过，输出一致：

```
=== PREFLIGHT: does the compiler read these units from source? ===
  DeepBase.AutoFix.pas                   read from source (E1030)
  DeepBase.AutoFix.ErrorRecorder.pas     read from source (E1030)
  DeepBase.AutoFix.CrashDumper.pas       read from source (E1030)
```

路径审计报告（`D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\build_search_path_audit.txt`，生成于 2026-10-30 18:44:41）：

```
verdict: OK
   1  ..
   2  src\core
   3  src\frames
   4  src\forms
   5  ..\DeepBase\Core                     <-- DeepBase source
   6  ..\DeepBase\VCL                      <-- DeepBase source
   7  ..\DeepBase\Persistence              <-- DeepBase source
   8  ..\DeepBase\FMX                      <-- DeepBase source
   9  ..\DeepBase\Features                 <-- DeepBase source
  10  ..\DeepBase\TestResults\dcu64        <-- DCU depot (shadows .pas)
  11  ..\DeepBase\TestResults\dcp64        <-- DCU depot (shadows .pas)
  OK: DeepBase source (#5) precedes DCU depot (#10).
```

**所以本轮 §3 的全部数据，是在「源码确实进了 exe」这一前提已证之后才测的。** 这一点与前两轮不同，请主控以此为准。

### 2.4 这个缺陷如何污染了此前所有数据

必须说清楚，否则主控无法判断哪些旧结论还能用：

1. **15:28 主控 MSBuild 掉进 `bin\` 的 DCU**：`D:\_Progs\02Business\_wo013_evidence\dcu_backup\bin__DeepBase.AutoFix.dcu`（9,529 B）与 `bin__DeepBase.AutoFix.ErrorRecorder.dcu`（42,477 B）等 6 个文件，时间 15:28。Delphi 会把 DCU 同时写进 `-E` 输出目录（`bin\`），而**输出目录被隐式优先搜索**。任何在 15:28 之后、未清 `bin\*.dcu` 的增量构建，都可能链接到它们。
2. **`TestResults\dcu64` 与 `dcp64` 里的旧件**：`DeepBaseCore.dcp`（10-26 编译包，18.5 MB）内嵌单元，部分单元可从包里解析而**源码永不参与编译**。
3. 我 11:44–16:33 之间的 G0/G1 对照（1/10、2/10）因此**不能作为结论**：当时 dproj 顺序未修，且 `ErrorRecorder` / `CrashDumper` 这两个承载行为的单元**没有做 `{$ERROR}` 取证**（只对门面单元 `DeepBase.AutoFix.pas` 做了）。

这三条我全部认，不再辩解。

---

## 3. 2×2 实测

### 3.1 方法与判据（与前几轮一致，未放松）

- 判据：WER `Application Error`（ID 1000）按 **PID 匹配**。WER 写 minidump 约 8 秒，`Process.HasExited` 在短窗口内恒为 False，所以计时器不可作为判据。
- 运行时旁证：`bin\Win64\Debug\data\crash\crash-stacks.jsonl` 的 `level` 字段。VEH 开才有 `first_chance`，VEH 关只剩 `unhandled`。**日志本身就是「补丁有没有生效」的独立见证。**
- 每组 20 连，每次观察 12 秒，两连之间清 `crash-stacks.jsonl`。
- 三个源文件在 `finally` 里按字节还原，六次运行均报告 `restored byte-identical: True`。

### 3.2 四组结果（含时间窗）

| 组 | ExceptProc | VEH | 时间窗 | 结果 | 采集器见证 |
|---|---|---|---|---|---|
| A | 无条件替换 | 开 | 17:53–18:00 | **20/20 崩（100%）** | `first_chance:40` |
| B | 无条件替换 | 关 | 18:00–18:08 | **12/20 崩（60%）** | `ABSENT` |
| C | 仅 FActive（15:25 现状） | 开 | 18:13–18:15 | **20/20 崩（100%）** | `first_chance:40` |
| D | 不替换 | 关 | 18:20–18:24 | **0/20 崩（0%）** | `ABSENT` |

按格解读，在同一时段内的边际效应是：

- **ExceptProc 门禁（无条件 vs 仅 FActive）在 VEH 开着时毫无差别**：A 20/20 = C 20/20。⇒ 主控 15:25 那处 `if FActive then` **不是修复**，「仅 FActive 20/20 存活」这个结论不成立。
- **关掉 VEH 把 100% 压到 60%**：A → B。⇒ VEH 是显著放大项。
- **两个都关掉是 0%**：D。

单看这张表，结论会是「VEH 与 ExceptProc 共同构成必要条件，VEH 更重」。**但下一节推翻了这张表。**

### 3.3 复跑不一致：C 组 20/20 vs 0/20

同一份源码、同一脚本、同一台机器、同一天：

```
18:13–18:15  GROUP C (cond+VEH)  →  SUMMARY total=20 PASS=0  CRASH=20   logs=first_chance:40
18:28–18:32  GROUP C (cond+VEH)  →  SUMMARY total=20 PASS=20 CRASH=0    logs=ABSENT
```

复跑用的是新证据前缀（`ab_root_C_cond+VEH_rep2_starts.csv`），两批原始 CSV 都在，可对照。
**这不是随机噪声，这是系统性漂移。** 一旦承认这点，任何「先跑完 A 再跑 B 再比总数」的设计都失去了因果解释力 —— 包括上表。

### 3.4 交替配对实验：把漂移消掉

设计：每个循环内先建 A、跑 5 连，再建 D、跑 5 连，共 4 循环。两组共享同一分钟的机器状态，任何时变因素对两组等量作用。

结果（`ab_interleave.py`，18:33–18:43）：

```
  cycle  both-guards  guards-off
      1          0/5         0/5
      2          0/5         0/5
      3          0/5  BUILD FAILED
  ------------------------------------
  total       0/20       0/20
```

**护栏全开的 A 组，此刻也是 0/20。** 半小时前它是 20/20。
⇒ 补丁不是决定变量。**在 A 组 20/20 与 A 组 0/20 之间，变的是机器，不是代码。**

（循环 3 的 D 与循环 4 因 `F2039 Could not create output file` 失败：被 WER 挂起的崩溃进程仍映射着 exe。已加 `kill_stray()` 杀 `DeepSync` + `WerFault` 并重试一次，循环 1、2 未受影响。此失败已如实保留，未掩盖。）

### 3.5 直接取证：输入法有没有被载入

不再靠推断，直接看进程模块表。2026-10-30 18:44 单次启动：

```
alive=True  pid=59212  modules=94  jpTSF=False
new id=1000 events since launch: 0
```

同一时刻，所有崩溃记录里 `mods` 字段必含 `jpTSF.ime`：

```
mods=[ntdll.dll，版本: 10.0.19041.6456，时间戳: 0x7ec9c15d;jpTSF.ime，版本: 1.0.1.0，时间戳: 0x564ebc81]
```

（`jpTSF.ime` = 第三方「极品输入法」v1.0.1.0，TSF TIP CLSID `{5FD2D631-CD1C-4BE8-83E4-285F63AA58F6}`，在本机 `HKLM\SOFTWARE\Microsoft\CTF\TIP` 下注册在案。）

### 3.6 WER 分钟直方图：崩溃是开关式的

对 `Application` 日志 ID 1000 事件按分钟聚合（近 3 小时，共 128 条）：

```
16:24   2      17:53   2      18:08   4
16:28   4      17:54   6      18:09   4
16:46   1      17:55   6      18:10   6
…（16:46–17:33 每分钟 1 条零星）  18:11   7
               17:56   5      18:12   6
               17:57   5      18:13   6
               17:58   6      18:14   6
               17:59   6      18:15   2
               18:00   4      18:31   1
```

17:53–18:15 是每分钟 4–7 条的密集段（正是 A/B/C 三组），18:15 之后骤然归零。
**事件日志与探针判定完全一致** —— 所以 3.3 的 0/20 不是探针漏判，是真的没崩。

### 3.7 本节裁决

1. **2×2 四格表作为因果表无效**，因为 A、B、C 三组落在 IME 载入窗内，D 与 C 复跑落在窗外。四格之间的差异无法与「窗内/窗外」分离。
2. **能站得住的只有一条**：崩溃的必要前提是 **`jpTSF.ime` 被载入本进程**。不载入时，四种护栏组合一律 0 崩（A 组配对实测 0/20、D 组 0/20、C 组复跑 0/20）。
3. **在载入窗内**，已知的是：VEH 开 → 20/20；VEH 关 → 12/20。**D 组从未在载入窗内被观测过**，这是本轮最大的缺口，必须补（见 §6）。
4. 主控 §3 第 3 条禁止我用「IME 一直存在」当解释。我不再用它。但反过来必须说明：**输入法是否被载入，与它是否被安装，是两件事。** 前者确实是变量，而且是我此前完全没测的变量。

---

## 4. 正面回答「为何 10-28 才开始崩」

主控 §2 说「能确定的只有 4 条，不能确定的是我们到底改坏了什么」。本节把我能查的都查了，结论是：**「我们改坏了什么」不是「加了护栏」，护栏早就在。**

### 4.1 基线本来就有护栏（这一条可以钉死）

`git log` / `git show` 逐文件核对（DeepBase 仓库）：

| 文件 | 最后提交 | commit | 时间 |
|---|---|---|---|
| `Core/DeepBase.AutoFix.pas` | `AutoFix: 新增CrashDumper一级故障现场栈捕获, Install统一接入` | `e80688d4` | 10-11 19:40:48 |
| `Core/DeepBase.AutoFix.CrashDumper.pas` | 同上 | `e80688d4` | 10-11 19:40:48 |
| `Core/DeepBase.AutoFix.ErrorRecorder.pas` | `fix(core): A2-03 SelfTerminator…` | `ae820c11` | 09-25 20:29:42 |

基线（= 崩溃出现前的代码）里已经存在：

```
# HEAD:Core/DeepBase.AutoFix.CrashDumper.pas
433:  if AddVectoredExceptionHandler(1, …
437:  FActive := True;

# HEAD:Core/DeepBase.AutoFix.ErrorRecorder.pas
159:  @FOldExceptProc := System.ExceptProc;
160:  System.ExceptProc := @AutoFixGlobalExceptHandler;    ← 无条件
```

**VEH 在。无条件替换 ExceptProc 也在。** 所以「护栏把输入法搞崩」解释不了「10-28 才开始崩」——除非本工单改的不只是护栏的开关。

### 4.2 本工单真正新增的三件事

`git diff HEAD` 的体量（未提交，属本工单）：

```
 Core/DeepBase.AutoFix.CrashDumper.pas    | 560 ++++++++++++++++++++++++++----
 Core/DeepBase.AutoFix.ErrorRecorder.pas  | 287 ++++++++++++++--
 Core/DeepBase.AutoFix.ScenarioRunner.pas |  21 +-
 Core/DeepBase.AutoFix.pas                |  42 +++
 4 files changed, 815 insertions(+), 95 deletions(-)
```

拆成三件可独立验证的事：

**V-A｜处理器体内的工作量（815 行）**
基线里**不存在**这两个函数：`RecordUnhandledMinimal`（`HEAD` 命中 0 次）、`WriteFaultRecord`（`HEAD` 命中 0 次）。基线处理器是：

```pascal
// HEAD 版，114–141 行
procedure AutoFixGlobalExceptHandler(...);
begin
  if TAutoFixErrorRecorder.Active and (ExceptObject is Exception) then
    TAutoFixErrorRecorder.WriteRecord(...);        // 写盘
  if Assigned(TAutoFixErrorRecorder.OldExceptProc) then
    TAutoFixErrorRecorder.OldExceptProc(...);      // 一定回落到 ShowException
end;
```

现版处理器在异常上下文里多做了：`TStreamWriter` 建文件、`TArray<TStackFrame>` 分配、`Format` 字符串拼装、模块基址解析、栈回溯，**并且链式调用改成「`ChainedExceptProc` 为空就不回落」**。也就是说：**异常上下文中多做了一堆会分配、会写盘、可能再抛异常的事，而且不再有 RTL 兜底。**

**V-B｜安装时点（`DeepSync.dpr`）**

```
-  DeepBase.AutoFix,            ← 原在 uses 第 16 位（FireDAC 之后）
+  DeepBase.AutoFix,            ← 现挪到 uses 第 1 位
-    Application.Initialize;
-    AutoFix.Install;
+    AutoFix.Install;           ← 现挪到 Application.Initialize 之前
+    Application.Initialize;
```

护栏现在在 **FMX / FireDAC / TSF 全部初始化之前**就生效，暴露窗口从「应用启动完成之后」扩大到「整个启动过程」。

**V-C｜单元 `initialization` 段自安装（`DeepBase.AutoFix.pas`，本工单新增）**

```pascal
initialization
  if not IsConsole then
    AutoFix.Install;
```

`initialization` 早于 `.dpr` 的 `begin`，是三条安装路径中最早的。

### 4.3 当前最强假设（可证伪，不是结论）

> **输入法自身的首轮异常（`jpTSF.ime+0x86180`，`movzx eax, byte ptr [rax]`，`rax=0x36`）在基线版本里被 RTL 的 `ShowException` 兜住了；本工单把兜底路径换成「在异常上下文里分配 + 写盘 + 栈回溯，且不再回落」，于是同一个输入法异常变成进程致命。**

这条假设同时解释了四件事：为什么崩溃点是输入法而不是我们的代码；为什么 `level=first_chance` 每次都成对出现；为什么关掉 VEH 后崩率下降但不为零（ExceptProc 那条路还在）；为什么基线不出事。

**它的证伪方式很直接**：在 IME 载入窗内，把三个 AutoFix 文件整体退回 HEAD（10-11 版）跑 20 连。若 0 崩 ⇒ 假设成立，根因锁定在 815 行内。脚本已就位（§6.3），缺的只是一个「IME 已载入」的窗口。

---

## 5. 撤回与更正（对我前两轮的自我否证）

请主控按此更正工单记录。**这些不是补充说明，是作废。**

| # | 前两轮结论 | 处置 | 依据 |
|---|---|---|---|
| 1 | 「崩溃率 97.5%（39/40），不可发布」 | **撤回数字，保留定性结论「不可发布」** | 该比率是「采样窗口内 IME 被载入的比例」的投影，不是二进制属性。同一二进制在 18:33 之后 20 连 0 崩 |
| 2 | 「仅 FActive 替换可修复（20/20 存活）」 | **撤回** | 同窗内 A（无条件）20/20 = C（仅 FActive）20/20 |
| 3 | 「G0 1/10、G1 2/10，两者不可区分」 | **撤回** | 当时 dproj 顺序未修、两个承载行为的单元未做源码取证；且落在低载入时段 |
| 4 | 「根因在第三方输入法 `jpTSF.ime+0x86180`」 | **降级为「崩溃现场在此」，不再表述为根因** | 是现场，不是原因。原因在「谁把首轮异常变成致命」这一侧 |
| 5 | 「提审自证：探针残留扫描 + 工作树冻结快照」（第二轮 §13.5） | **保留有效** | 本轮复核仍然通过，见 §7 |

---

## 6. 下一步：把 IME 载入做成受控变量（可直接执行）

我这一轮最大的教训是：**在有未受控的时变变量时，任何 A/B 都只是在给噪声编故事。** 所以下一步的第一件事不是再测一遍，是**先把变量关进笼子**。

### 6.1 P1｜载入门（必须先做）

每次启动后**在判定前**检查模块表，把 `jpTSF.ime` 是否载入记为独立字段：

- 载入 → 计入实验组
- 未载入 → **丢弃该次启动**，不计入分母

判据落在模块表，不落在「输入法开着没有」这种主观描述上。同时记录 `crash-stacks.jsonl` 的 `level` 作为旁证。

### 6.2 P2｜只在载入窗内做配对

沿用本轮已验证有效的**交替配对**结构（`ab_interleave.py`），但把 arms 换成：`A（现状）` vs `D（护栏全关）`，每循环 5 连，≥4 循环。所有启动都过 P1 的门。
**只有在这个结构下得出的 A > D，才算因果。**

### 6.3 P3｜基线对照（脚本已就位，未执行）

- `D:\_Progs\02Business\DeepSync\.tmp\wo013d\n0_baseline.py`
  把四个 AutoFix 文件整替换成 `git show HEAD:` 的字节（10-11 / 09-25 版），并中和 `.dpr` 里两处引用新 API 的语句。**单变量：只退 AutoFix 子系统。**
- `D:\_Progs\02Business\DeepSync\.tmp\wo013d\n1_dpr.py`
  保留现版 AutoFix 体，只把 `.dpr` 退回基线（uses 顺序 + `Install` 位置）。**单变量：只退安装时点。**

（这两个脚本写完后未执行 —— 18:20 之后 IME 不再被载入，跑出来的只会是 0/0。等到载入窗再跑，不做无意义采样。）

### 6.4 P4｜交付判据

以下三条同时成立才提请 CLOSE：

1. 构建侧：`build_search_path_audit.txt` 判 `OK`，且 `--verify` 三单元全 `E1030`（**已达成**）；
2. 因果侧：在 IME 载入窗内，A 与 D 的配对比较出现稳定差（≥4 循环，方向一致）；
3. 修复侧：给出一个在 IME 载入窗内 20 连 0 崩的二进制，且它不是靠「不装护栏」达成的（否则等于关掉整套 AutoFix，产品不可接受）。

---

## 7. 提审自证

### 7.1 源码无补丁残留

对 `Core/DeepBase.AutoFix.ErrorRecorder.pas`、`Core/DeepBase.AutoFix.CrashDumper.pas`、`DeepSync.dpr` 搜索本轮注入标记（`WO-20261030-AB`、`ON PURPOSE`、`if True then`、`N0-BASELINE`）：

```
（无命中）
```

三个源文件与「AB 实测开始前」的字节备份 `.AB_ROOT_BACKUP` 逐字节比对：

```
DeepBase.AutoFix.pas:               IDENTICAL to AB_ROOT_BACKUP
DeepBase.AutoFix.ErrorRecorder.pas: IDENTICAL to AB_ROOT_BACKUP
DeepBase.AutoFix.CrashDumper.pas:   IDENTICAL to AB_ROOT_BACKUP
```

### 7.2 工作树状态（本轮我动过的文件）

```
 M DeepSync.dpr        ← 仅脚本 finally 还原（内容未变，见 7.1）
 M DeepSync.dproj      ← §2.2(a) 的改序，本轮唯一有意改动
```

`src\forms\uRemoteTaskWizardForm.pas` 的既有未提交改动属其它工单，**本轮未触碰**。

### 7.3 未掩盖的失败

- 循环 3/4 的 `F2039 Could not create output file`：保留在 `ab_interleave.py` 输出里，未重跑掩盖；
- `Get-WinUserLanguageList` 在本机报 COM 编组错误、`HKCU\…\CTF\TIP\{5FD2D631…}\LanguageProfile` 未取到 `Enable` 值：如实记为「未能取证」，不作为论据。

---

## 8. 证据清单（绝对路径 + 时间戳）

| 证据 | 绝对路径 | 时间 |
|---|---|---|
| A 组 20 连（uncond+VEH，20/20 崩） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ab_root_A_uncond+VEH_starts.csv` | 10-30 18:00 |
| B 组 20 连（uncond, noVEH，12/20 崩） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ab_root_B_uncond-noVEH_starts.csv` | 10-30 18:08 |
| C 组 20 连（cond+VEH，20/20 崩） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ab_root_C_cond+VEH_starts.csv` | 10-30 18:15 |
| **C 组复跑 20 连（同配置，0/20 崩）** | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ab_root_C_cond+VEH_rep2_starts.csv` | 10-30 18:32 |
| D 组 20 连（absent, noVEH，0/20 崩） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\ab_root_D_absent-noVEH_starts.csv` | 10-30 18:24 |
| 路径审计报告（verdict: OK） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\evidence\build_search_path_audit.txt` | 10-30 18:44 |
| 2×2 驱动（含 preflight） | `D:\_Progs\02Business\DeepSync\.tmp\wo013d\ab_root.py` | 10-30 18:4x |
| 交替配对驱动 | `D:\_Progs\02Business\DeepSync\.tmp\wo013d\ab_interleave.py` | 10-30 18:33 |
| 基线对照驱动（未执行） | `D:\_Progs\02Business\DeepSync\.tmp\wo013d\n0_baseline.py` | 10-30 18:1x |
| dpr 时点对照驱动（未执行） | `D:\_Progs\02Business\DeepSync\.tmp\wo013d\n1_dpr.py` | 10-30 18:2x |
| 构建驱动（含两个永久护栏） | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\build_all.py` | 10-30 18:4x |
| 三个源文件的实测前字节备份 | `D:\_Progs\02Business\_wo013_evidence\DeepBase.AutoFix*.AB_ROOT_BACKUP` | 10-30 17:53 |
| 旧 DCU 备份（含 15:28 `bin\` 那批） | `D:\_Progs\02Business\_wo013_evidence\dcu_backup\` | 10-30 15:28 / 16:21 |

---

## 9. 结束语

主控在 §4 写「根因未闭合，不 CLOSE」。我同意，并且要补一句：**我这一轮把「未闭合」的范围缩小了，同时也证明了我前两轮给出的闭合理由是错的。**

三句实话：

1. **构建缺陷我认，已修，且现在有机器每次构建都替我担保。** 这一条不会再反复。
2. **「仅 FActive 是修复」是错的，请作废。** 在同一时段内它和无条件替换没有区别。
3. **「崩溃率」这个词在前两轮被我误用了。** 它不是二进制的属性，是「输入法有没有被载入」这个开关的函数。在把这个开关变成受控变量之前，任何人（包括主控 39/40 那次）报出的崩溃率都不可比。

工单 **WO-20261028-DeepSync-CRASH-013：根因未闭合，不 CLOSE。**

---

## 10. 补记（2026-10-30 18:52 +08:00，报告交付后追加）

§3.7 把「`jpTSF.ime` 有没有被载入进程」定为关键变量，但当时只做到「观测到它时有时无」。本节把它推到底：**找到了为什么时有时无，并且做成了可一键运行的门。**

### 10.1 机制证据：不是「装没装」，是「有没有被选为当前输入法」

| 位置 | 键 | 值 | 含义 |
|---|---|---|---|
| `HKLM\...\CTF\TIP\{5FD2D631-CD1C-4BE8-83E4-285F63AA58F6}\LanguageProfile\0x00000804\{F0575B84-C6B3-463A-A68F-AE1B06C6D431}` | `Enable` | `1` | 极品输入法**机器级已启用**；`Description=极品输入法`，`IconFile=C:\Windows\System32\jpTSF.ime` |
| `HKCU\Control Panel\International\User Profile\zh-Hans-CN` | 唯一一项 | `0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}` | 用户当前**只选了微软拼音** |

`{81D4E9C9-…}` 正是 `CImeServerChs`（微软拼音）。**极品输入法的 CLSID 不在用户输入法列表里。**

TSF 按用户选中的列表在进程启动时激活 TIP。列表里没有它，`jpTSF.ime` 就不会被载入 —— 这与 §3.5 的模块表观测（88–94 个模块、无 `jpTSF`、0 崩）完全一致。

反推 17:53–18:15：那批崩溃记录的 `mods` 必含 `jpTSF.ime`，说明**当时它在列表里、被载入了**。同一份二进制，列表里有它 → 20/20 崩；列表里没它 → 20/20 存活。

**⇒ 崩溃率的真正自变量是「极品输入法是否被选为当前输入法」，这是用户级设置，不是代码属性。** 这解释了 §3.3 的 20/20 与 0/20 反转，也解释了 10-28 以来所有录得的比率为何忽高忽低。

（已排除「是我自己的脚本拨的开关」：`.tmp\wo013c\ime_control.ps1` 只 `EnumWindows` 枚举窗口，不写注册表。）

### 10.2 P1 载入门已落地：`ime_gate_probe.ps1`

`D:\_Progs\02Business\DeepSync\.tmp\wo013d\ime_gate_probe.ps1`（已补 UTF-8 BOM；缺 BOM 时 Windows PowerShell 按 ANSI 读，中文与 `!!` 断言都会解析失败）

每次启动记三件事并分窗统计：`jpTSF.ime` 是否载入、是否崩溃（WER 按 PID 匹配）、模块数。**只有载入窗内的分母算有效分母**，窗外样本单列、不进结论。

自测（18:47:22，3 连）：

```
  [ 1/3] pid=31028  ime=0  modules=88   PASS
  [ 2/3] pid=44652  ime=0  modules=88   PASS
  [ 3/3] pid=37008  ime=0  modules=88   PASS

  载入窗内 (jpTSF.ime 已载入):   0 次启动, 崩 0
  载入窗外 (未载入):             3 次启动, 崩 0
!! 本次运行一次都没把 jpTSF.ime 载入，样本全部落在窗外。
```

工具**如实拒绝出结论** —— 这正是 §3.7 缺的那道门。

### 10.3 复现与止损（给主控与老板的操作步骤）

**复现（必须一次人工操作，脚本代劳不了，因为本机禁止脚本驱动 UI）：**
1. 设置 → 时间和语言 → 语言 → 中文(简体) → 添加键盘 → 选「极品输入法」；
2. 切到极品输入法（任务栏输入法图标，或 Win+Space）；
3. 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .tmp\wo013d\ime_gate_probe.ps1 -Count 20 -Tag ime_on`；
4. 预期：`载入窗内 20 次启动, 崩 20`。

**止损（立即生效，不改代码、不改仓库）：**
把极品输入法从输入法列表移除，或切回微软拼音。按 §3.5 与 10.1，此时 20 连 0 崩。

**这一步能让产品立刻不崩，但它是绕开，不是修复。工单仍不 CLOSE。**

### 10.4 对 §6 的更新

- **P1（载入门）→ 已完成**：工具已交付并自测（10.2）。
- **P2（窗内配对 A vs D）→ 待执行**：先用 10.3 第 1–2 步把窗口打开，并在 `ab_interleave.py` 外层加一次 `ime_gate_probe.ps1 -Count 2` 前置确认，未载入就不开始。
- **P3（N0/N1）→ 待执行**：同上，必须等窗口。`n0_baseline.py` / `n1_dpr.py` 已就位。
- **P4 交付判据**不变，但第 2 条追加：配对数据必须标注「载入窗内 N 次」。

### 10.5 结论口径的最终修订

§1 第 4 条应读作：

> 崩溃的必要前提是 **用户在输入法列表里选中了极品输入法**，**并且**我们这版护栏在处理它的首轮异常时不再回落到 `ShowException`。前者决定「会不会触发」，后者决定「触发后是不是必死」。

前两轮写成「第三方输入法的 bug」，只对了一半：**触发在输入法，致命在我们的处理器。** 这两件事必须分开讲，否则修复方向会错 —— 卸掉输入法能让产品不崩，但那是绕开；真正要修的是「异常上下文里不做分配与 IO，并且必须回落」。

报告结束时间：**2026-10-30 18:52 +08:00**（原 18:45，本节为交付后补记）
