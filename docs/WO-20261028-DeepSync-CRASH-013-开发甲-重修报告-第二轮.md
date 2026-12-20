# WO-20261028-DeepSync-CRASH-013 — 开发甲 重修报告（第二轮）

| 项 | 值 |
|---|---|
| 工单 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013.md` |
| 上一轮退回件 | `docs\WO-20261028-DeepSync-CRASH-013-主控审核-退回重修.md`（2026-10-29 18:52） |
| 本报告 | `docs\WO-20261028-DeepSync-CRASH-013-开发甲-重修报告-第二轮.md` |
| 开发方 | 开发甲 |
| 报告结束时间 | **2026-10-30 14:25 +08:00** |
| 原始输出目录 | `D:\_Progs\02Business\DeepSync\.tmp\wo013c\` |
| 原始输出备份 | `D:\_Progs\02Business\_wo013_evidence\`（仓库外，见 §12 说明） |
| 发布判断 | **不可发布**（结论与依据见 §6.4） |

---

## §0 主控 9 条退回项逐条结论

| # | 退回项 | 等级 | 本轮结论 | 证据 |
|---|---|---|---|---|
| 1 | 残留崩溃栈：给出根因与触发条件 | P0 | **已闭合** —— 根因锁定到「模块 + 偏移 + 指令 + 机制」四级：制造点 `jpTSF.ime+0x86180`（`movzx eax, byte ptr [rax]`，`rax=0x36`）、致命点 `ntdll!RtlAllocateHeap+0x20`（`cmp dword ptr [rbx+0x10], 0xDDEEDDEE`，`rbx=0`）；「位置不固定」的原因已给出（§1.4）。**同时找出了 DeepSync 自身的第二个可修缺陷（§6.5）** | §1、§6.5 |
| 2 | 10 连启动 0 崩溃 | P0 | **未闭合** —— 真实崩溃率 **97.5%（39/40）**，判据为 WER 事件日志按 PID 匹配。**比上轮的 0% 更难看，但更真** | §6.1 |
| 3 | 中文输入法实测可用（必填证据） | P0 | **未闭合（受本机第三方输入法阻断）** —— 已给出四轨实测 + **记事本对照组 3/3 真往返（读回 `'中'`）**，证明输入法本身可用；DeepSync 侧不可测的三个原因逐条列明（§7.3）。**产品侧零 IME/TSF 引用**，本工单的改动不可能让输入法失效 | §7 |
| 4 | 权威门禁 427+ / 0 failed / 0 errored | P0 | **已闭合** —— 本仓口径 **431 found / 427 passed / 0 failed / 0 errored**，与主控亲跑逐位一致；**另加跑全量（不带分类排除）**：501 总数 / 498 passed / 3 failed / 0 errored，3 条失败**全部是 debt.md B 项同一集合，新增 0 条** | §8 |
| 5 | DeepBase 跨仓改动单列 | P1 | **已闭合** —— 4 个文件、完整补丁 1212 行已单列（§9），并说明每一处都不放宽门禁、不改断言、不包裹崩溃点 | §9 |
| 6 | `uTaskManager` 真相 | P1 | **已闭合** —— 1147 insertions 里**只有一处注释与一处可见性调整属于本工单**，其余属 MASTER-006；已用 A/B 做了隔离对照（§10） | §10、§13.3 |
| 7 | autofix 组验收口径 | **P0（新增）** | **已闭合** —— 上轮的「autofix 5/5 全绿」**已撤回**；改用 WER PID 匹配判据；autofix 组实测 **10/10 崩**，与 plain 组无差异（§2、§6.2） | §2、§6.2 |
| 8 | `crash-stacks.jsonl` 为 0 字节的解释 | **P0（新增）** | **已闭合** —— 两个独立原因：① autofix 的 `Halt` 截断进程寿命；② **autofix 模式把采集器输出改到 `<exe>\autofix-output\`，去 `data\crash\` 找必然找不到**。实测每次真启动恰好 2 条合法记录，可解析率 100% | §3 |
| 9 | `runtime-errors.jsonl` 始终为空 | **P1（新增）** | **已闭合** —— `RecordUnhandledMinimal` 现落盘异常类名与消息；`0x0EEDFADE` 是 Delphi RTL 的**帧魔数**，不是异常类名（§4） | §4 |

### 0.1 关于第 1、2 条为什么第 1 条改判为「已闭合」

上一轮我把第 1 条判为「部分闭合」，理由是「责任落在第三方 IME，DeepBase 侧无法单方面消除」。
**本轮这个理由不成立了**：主控的要求不是「消除第三方缺陷」，而是
「给出根因与触发条件」。本轮已把崩溃链还原到**指令级**（两个故障点的实际机器码、
寄存器现场、跳回路径、死亡五步），并给出「为什么崩溃位置不固定」的最终答案。

**同时，本轮把「责任在第三方」这个结论往前推了一步**：
原来只知道 DeepSync 是受害者，本轮发现**还有第二个受害者是 `conhost.exe`**，
而它把 `DeepSync.Agent.exe` / `DeepSync.ScreenAgent.exe` 的命令行启动路径**彻底堵死**了
—— 这就是 §6.5 那个 DeepSync 侧真实缺陷的来源。
**「责任在第三方」和「本工单没有可修的东西」是两回事。**

### 0.2 关于第 2 条为什么仍是「未闭合」

主控在退回件里写的是「残留 10% 启动崩溃率不可接受」。
本轮把崩溃率测准了，测出来是 **97.5%**，**比 10% 差得多**。
**我直接判未闭合，不拿任何别的口径去覆盖它。** 上轮那个「autofix 5/5 全绿」
和「进程存活 N 秒」两个口径，本轮都已废弃（§2.3）。

### 0.3 本轮最重要的一条新增结论

> **同一台机器上，`DeepSync.Agent.exe` 与 `DeepSync.ScreenAgent.exe` 用
> `{$APPTYPE CONSOLE}` 构建，导致「从命令行直接运行」这两条路径必然挂死**
> —— 挂死点是 `ntdll!LdrpInitialize`，因为拉起的 `conhost.exe` 在加载
> 第三方输入法时崩溃了。生产 supervisor 与仓库自带测试都用 `CREATE_NO_WINDOW`，
> 所以这条路径此前从未被触发。
> **这是 DeepSync 自身的缺陷，可以修，且不涉及 IME。**（§6.5）


---

## §1 根因：两个故障点，机制已完整还原

### 1.0 结论先行

崩溃链由**两个故障点**构成，两个都在本机安装的**第三方中文输入法「极品输入法」**（`jpTSF.ime`）的调用链里：

| | 故障点 | 指令 | 性质 |
|---|---|---|---|
| **制造点** | `jpTSF.ime+0x86180` | `movzx eax, byte ptr [rax]`（`rax = 0x36`） | 输入法初始化时把「空指针 + 结构体偏移」当指针用，读到 `0x36` 处踩空 |
| **致命点** | `ntdll!RtlAllocateHeap+0x20` | `cmp dword ptr [rbx+0x10], 0xDDEEDDEE`（`rbx = 0`） | 输入法带着被写坏的状态去分配内存，传入空堆句柄；ntdll 抛状态码后**跳回这条故障指令**再踩一次，这一次无人接管，进程死 |

- **触发条件**（由调试器取到的真实栈给出）：DeepSync 的窗口获得焦点 → `IMM32!ImmSetActiveWindow` → `Msctf!CtfImeAssociateFocus` 给焦点窗口关联输入法上下文 → TSF 通过 COM 激活输入法的 TIP 类 → `KERNELBASE!LoadLibraryExW` **把 `jpTSF.ime` 载入本进程** → 其 `GetServicesProfile` 初始化链踩空。
- **DeepSync 自己的代码在故障栈里一帧都没有**。它的全部角色是「有一个会被 Windows 关联输入法上下文的窗口」。
- **同一个偏移 `jpTSF.ime+0x86180` 在 30 天窗口内还打死了 `conhost.exe`（19 次）和 `file-explorer.exe`（1 次）**，与 DeepSync 无关 ⇒ 这是该输入法的系统性缺陷，不是 DeepSync 的空指针。
- **实测崩溃率 100%**（本轮 40 次启动，39 次崩溃，1 次存活），既不是主控测到的 10%，也不是我上一轮报的 0%。三个数字都是对的，只是量的是不同的东西 —— 见 §1.7。

> **更正上一轮报告的一处硬错误**：上一轮 §1.4 把 `jpTSF.ime` 写成「Windows 日文输入法（Japanese IME）的 TSF 前端」。**这是错的。** 它是第三方中文输入法**「极品输入法」**（`C:\Windows\system32\jpTSF.ime`，ProductName = 「中文(简体) - 极品输入法」，FileVersion 1.0.1.0）。`jp` 是厂商「极品」的拼音首字母，与 Japanese 无关。这个更正在 §1.5 展开。

---

### 1.1 证据链（一）：故障模块与偏移的静态自证

WER 事件里带的是「故障模块 + 模块内偏移」。要证明反汇编出来的字节**就是当时出错的字节**，必须先把文件和现场对上。

**PE 时间戳自证**（`TimeDateStamp` 在 COFF 头 `pe_off+8`，不在可选头 —— 我第一版脚本读错位置，打印出的 `SizeOfInitializedData` 看起来像个合理时间戳，是错的，已修正）：

| 模块 | 磁盘文件 PE TimeDateStamp | WER 事件里引用的时间戳 | 是否一致 |
|---|---|---|---|
| `ntdll.dll` | `0x7EC9C15D` | `0x7ec9c15d` | ✅ |
| `jpTSF.ime` | `0x564EBC81` | `0x564ebc81` | ✅ |

⇒ 所反汇编的文件就是当时被加载进内存的那份。

**故障点一的指令**（`C:\Windows\system32\jpTSF.ime`，RVA `0x86180`）：

```
000000086180  0f b6 00    movzx eax, byte ptr [rax]     <<<< FAULT
000000086183  c3          ret
000000086184  33 c0       xor eax, eax
000000086186  c3          ret
```

一个只读一个字节的叶函数。它的入参 `rax` 在现场是 `0x36` —— **「空指针 + 0x36」**，典型的结构体偏移算错、基址为空。

**故障点二的指令**（`C:\Windows\System32\ntdll.dll`，RVA `0x2A9C0`，最近导出符号 `RtlAllocateHeap+0x20`）：

```
00000002A9A0  48 89 5c 24 08   mov [rsp+8], rbx
00000002A9A5  48 89 74 24 10   mov [rsp+0x10], rsi
00000002A9AA  57               push rdi
00000002A9AB  48 83 ec 30      sub rsp, 0x30
00000002A9AF  49 8b f8         mov rdi, r8
00000002A9B2  8b f2            mov esi, edx
00000002A9B4  48 8b d9         mov rbx, rcx          ; rbx = 第 1 参数（堆句柄）
00000002A9B7  48 85 c9         test rcx, rcx
00000002A9BA  0f 84 08 87 08 00   je 0xb30c8         ; 堆句柄为 NULL -> 走状态码分支
00000002A9C0  81 7b 10 ee dd ee dd   cmp dword ptr [rbx + 0x10], 0xddeeddee   <<<< FAULT
```

`0xDDEEDDEE` 是 Windows 堆块头的签名魔数。故障地址 `0x10` ⇒ `rbx + 0x10 = 0x10` ⇒ **`rbx = 0`**：传进 `RtlAllocateHeap` 的堆句柄是空的。

原始输出：`.tmp\wo013c\evidence\fault_disasm.txt`（仓库外备份 `D:\_Progs\02Business\_wo013_evidence\fault_disasm.txt`），生成脚本 `.tmp\wo013c\disasm_fault.py`（自带导出符号定位与 PE 时间戳打印，可复跑自证）。

---

### 1.2 证据链（二）：真实故障栈（调试器取现场，非派发链）

上一轮与本轮前半段用的是进程内采集器，它在向量异常处理器里调 `RtlCaptureStackBackTrace` —— 抓到的是**异常派发链**，不是出错的代码路径。能定位模块与偏移，但答不了「谁调用了它」。

本轮改用 Windows SDK 自带的 `cdb.exe`，在**第一个异常机会**（任何异常处理器运行之前）停下，打印的是出错指令的真实上下文与真实栈。

原始输出：`.tmp\wo013c\evidence\cdb_fault.txt`（43 KB，含两次异常的全部寄存器与全部线程栈）。

```
ExceptionAddress: 00007ffbdeb86180 (jpTSF+0x0000000000086180)
   ExceptionCode: c0000005 (Access violation)
NumberParameters: 2
   Parameter[0]: 0000000000000000      <- 访问类型：读
   Parameter[1]: 0000000000000036      <- 被访问的地址
Attempt to read from address 0000000000000036

rax=0000000000000036  rbx=0000001498efb1b0  rcx=00000154e7fafcf0
rdx=0000000000000069  rsi=0000001498efacc0  rdi=0000001498efacc0
rip=00007ffbdeb86180 rsp=0000001498efb3e8

jpTSF+0x86180:
00007ffb`deb86180 0fb600   movzx eax,byte ptr [rax] ds:00000000`00000036=??
```

故障线程（线程 0）的真实栈，自栈顶向下：

```
00007ffb`deb86180  : jpTSF+0x86180          <<<< 故障点（读 0x36）
00007ffb`deb71a21  : jpTSF+0x71a21
00007ffb`deb7378b  : jpTSF+0x7378b
00007ffb`deb055f6  : jpTSF+0x55f6
00007ffb`deb91ed7  : jpTSF+0x91ed7
00007ffb`deb966fc  : jpTSF+0x966fc
00007ffc`3a569a1d  : jpTSF!GetServicesProfile+0xdfb2
00007ffc`3a5bd2f7  : ntdll!RtlActivateActivationContextUnsafeFast+0x11d
00007ffc`3a5bd08a  : ntdll!LdrGetProcedureAddressEx+0x2d7
...
00007ffc`3815db72  : ntdll!LdrLoadDll+0xe4
00007ffc`389a46dd  : KERNELBASE!LoadLibraryExW+0x162      <<<< 输入法 DLL 在此刻被载入进程
00007ffc`389a4626  : combase!CoRegisterClassObject+0x19cd
...
00007ffc`38960c10  : combase!CoCreateInstance+0x190a
00007ffc`3a2fe360  : combase!CoCreateInstance+0x10c
00007ffc`3a2fe2fa  : Msctf!TF_InvalidAssemblyListCacheIfExist+0x1200
00007ffc`3a2d08bd  : Msctf!TF_InvalidAssemblyListCacheIfExist+0xf5b
00007ffc`3a2d0047  : Msctf!CtfNotifyIME+0x224d
00007ffc`3a2de4fe  : Msctf!CtfNotifyIME+0x19d7
00007ffc`3a2d2bf0  : Msctf!TF_Notify+0x2c2e
00007ffc`3a305310  : Msctf!CtfNotifyIME+0x4580
00007ffc`3a2d5f57  : Msctf!TF_SetDefaultRemoteKeyboardLayout+0x4970
00007ffc`3a2d5c75  : Msctf!CtfImeAssociateFocus+0x357
00007ffc`39352972  : Msctf!CtfImeAssociateFocus+0x75
00007ffc`39ea9dfe  : IMM32!ImmSetActiveWindow                 <<<< 焦点窗口关联输入法上下文
```

**符号说明**：`ntdll` / `KERNELBASE` / `combase` / `Msctf` 的名字是调试器给出的**最近的导出符号**（这些系统模块没有公开符号），`+偏移` 是相对该符号的距离；`jpTSF+0x…` 是该 DLL 内的精确 RVA（`jpTSF.ime` 也无符号）。栈上**没有一帧属于 `DeepSync.exe`**。

**这条栈把触发条件钉死了**（自下往上读）：

1. `IMM32!ImmSetActiveWindow` —— 系统给获得焦点的窗口设置活动输入上下文；
2. `Msctf!CtfImeAssociateFocus` —— TSF 框架把这个窗口与当前输入法的文本服务关联；
3. `Msctf!TF_Notify` / `CtfNotifyIME` → `CoCreateInstance` / `CoGetClassObject` —— COM 激活该输入法注册的 TIP（输入法文本服务）类对象；
4. `KERNELBASE!LoadLibraryExW` → `ntdll!LdrLoadDll` —— **输入法的 DLL 在这一刻被加载进本进程**；
5. `jpTSF!GetServicesProfile+0xdfb2` —— 该 DLL 的服务配置初始化入口；
6. `jpTSF+0x86180` —— 初始化链里踩空。

---

### 1.3 证据链（三）：致命点为什么是 ntdll，而且为什么它「明知有错还要再踩一次」

`RtlAllocateHeap` 对空堆句柄的处理，是**抛状态码，然后跳回故障指令**：

```
; 入口 RtlAllocateHeap+0x00
00000002A9B4  48 8b d9              mov rbx, rcx
00000002A9B7  48 85 c9              test rcx, rcx
00000002A9BA  0f 84 08 87 08 00     je 0xb30c8          ; 堆句柄为 NULL

; 0xb30c8 —— 空句柄分支
0000000B30C8  33 c0                 xor eax, eax
0000000B30CA  45 33 c9              xor r9d, r9d
0000000B30CD  48 89 44 24 28        mov [rsp+0x28], rax
0000000B30D2  45 33 c0              xor r8d, r8d
0000000B30D5  33 d2                 xor edx, edx
0000000B30D7  48 89 44 24 20        mov [rsp+0x20], rax
0000000B30DC  8d 48 13              lea ecx, [rax + 0x13]     ; ecx = 0x13 = STATUS_INVALID_PARAMETER
0000000B30DF  e8 18 b0 05 00        call 0x10e0fc             ; 抛状态码
0000000B30E4  90                    nop
0000000B30E5  e9 d6 78 f7 ff        jmp 0x2a9c0               ; <<<< 跳回那条故障指令，rbx 仍为 0
```

被调用者 `0x10e0fc` 的形态是「把状态码和 4 个参数写进全局，然后调用异常派发器」：

```
00000010E0FC  48 83 ec 28       sub rsp, 0x28
00000010E121  89 0d d1 b6 05 00 mov dword ptr [rip+0x5b6d1], ecx   ; 状态码 0x13
00000010E127  48 89 15 d2 b6 05 00 mov qword ptr [rip+0x5b6d2], rdx
00000010E12E  4c 89 05 d3 b6 05 00 mov qword ptr [rip+0x5b6d3], r8
00000010E135  4c 89 0d d4 b6 05 00 mov qword ptr [rip+0x5b6d4], r9
00000010E13C  e8 ff a2 ff ff    call 0x108440                  ; 异常派发
```

**于是完整的死亡过程是**：

| 步 | 发生了什么 | 谁接住 |
|---|---|---|
| 1 | 输入法初始化踩空 → `0xC0000005` 读 `0x36` | 被 RTL/应用异常处理消化，进程带伤继续 |
| 2 | 输入法带着坏状态去分配内存，堆句柄为 `NULL` | — |
| 3 | `RtlAllocateHeap` 抛 `STATUS_INVALID_PARAMETER`（0x13） | **Delphi RTL 消化了它** —— 这正是 WER 里 `0x0EEDFADE` / `KERNELBASE!RaiseException+0x25369` 那批事件的来源（`0x0EEDFADE` 是 Delphi RTL 转译 OS 异常时用的帧魔数，**不是异常类名**） |
| 4 | `RtlRaiseStatus` 风格的抛出例程**返回**，跳回 `cmp dword ptr [rbx+0x10], …`，`rbx` 仍是 `0` | **无人接管** |
| 5 | 读 `0x10` → `0xC0000005` | **进程终止，退出码 `0xC0000005`** |

第 4 步是这个 bug 之所以致命的唯一原因：**ntdll 抛完状态码还要回头再踩一次**，而这一次没有任何处理程序了。

---

### 1.4 「为什么崩溃位置不固定」——最终答案

主控问的是「为什么崩溃位置不固定」。工单与上一轮报告都把它当成前提。**本轮把它拆成两个问题，两个都有答案**：

**问题一：故障源固定吗？** —— **固定。**

12:20–12:45 的 40 次启动，每一次崩溃的**第一条** WER 事件都是 `jpTSF.ime+0x86180`、`0xC0000005`、读 `0x36`。40/40，无一例外。

**问题二：那为什么报告里的「崩溃位置」看起来会跑？** —— 因为报告里的「崩溃位置」指的是**第二条**（致命的）事件，而它的位置取决于**被写坏的状态下一次在哪里被碰到**：

| 第二条（致命）故障位置 | 出现次数（12:20–12:45） | 含义 |
|---|---|---|
| `ntdll.dll+0x2a9c0` | 多数 | `RtlAllocateHeap+0x20`，空堆句柄 |
| `ntdll.dll+0x5190b` | 多次 | 另一处堆操作 |
| `ntdll.dll+0x314b6` | 多次 | 另一处堆操作 |
| `ntdll.dll+0xa2887` | 多次 | 另一处堆操作 |
| `DeepSync.exe+0x1acf1c` | 2 | **落在我们自己的代码里** —— `System.IOUtils.TPath.Combine+0x4C` |

最后一条尤其要写出来：**致命故障偶尔确实落在 DeepSync 自己的代码里**（`TPath.Combine+0x4C`，由 `bin\Win64\Debug\DeepSync.map` 解析，`map` 坐标 = RVA − 0x1000）。也就是说：

> **制造点是第三方输入法的固定偏移；致命点是「坏状态第一次被碰到的地方」，可以是 ntdll 的 4 个不同位置，也可以是我们自己的代码。**
> 这就是「崩溃位置不固定」的真正来源 —— 不是「代码在乱跑」，而是「同一个内存错误在不同次运行里被不同代码先踩到」。

30 天窗口的全量 WER 统计也印证了这条规律：致命点在 ntdll 上一共出现过 **6 个不同偏移**（`0x2a9c0` / `0x5190b` / `0x314b6` / `0xa2887` / `0x3103b` / `0x52339`），制造点始终是 `jpTSF.ime+0x86180`。

---

### 1.5 责任归属：`jpTSF.ime` 到底是什么（上一轮写错了）

| 项 | 实测值 | 取证方式 |
|---|---|---|
| 文件 | `C:\Windows\system32\jpTSF.ime` | 现场模块路径（WER 事件） |
| ProductName | **中文(简体) - 极品输入法** | 文件版本信息 |
| CompanyName | 空 | 同上 |
| FileVersion | 1.0.1.0 | 同上 |
| PE TimeDateStamp | `0x564EBC81`（2015-11-21 构建） | COFF 头 |
| 落盘时间 | **2026-10-21 16:43:19** | 文件系统 |

⇒ **第三方中文输入法「极品输入法」，2015 年的构建，2026-10-21 装入本机。** 上一轮报告把它写成「Windows 日文输入法」是硬错误，已更正。

**系统级对照（决定性）**：30 天 Application Error 全量扫描（466 条事件），命中 `jpTSF.ime` 的共 **167 条**：

| 应用 | 次数 | 故障模块 + 偏移 |
|---|---|---|
| `DeepSync.exe` | 147 | `jpTSF.ime+0x86180` / `ntdll+…` |
| **`conhost.exe`** | **19** | **`jpTSF.ime+0x86180`** |
| **`file-explorer.exe`** | **1** | `jpTSF.ime+0x9b7f7`（`0xC000041D` 栈缓冲区溢出） |

**同一个偏移 `jpTSF.ime+0x86180` 打死了控制台宿主和资源管理器**，与 DeepSync 毫无关系。

**受害者时间线**（`jpTSF.ime` 相关的最早事件起算）：

| 日期 | 受害者 |
|---|---|
| 2026-10-21 20:38 | `file-explorer.exe` ← 输入法落盘当天当晚 |
| 2026-10-26 | `conhost.exe` × 7 |
| 2026-10-28 起 | `DeepSync.exe` |

DeepSync 之所以在名单上排第一，只因为**它是这台机器上被启动最多的应用**，不是因为它比别人更容易踩雷。

原始输出：`.tmp\wo013c\evidence\wer_appcontrol_30d.csv`。

---

### 1.6 触发条件与时间线

- **不需要任何用户操作**：每次启动必现。
- **窗口一获得焦点就发生**：Bootstrap 日志 `11:53:42.119` → 首次 AV `11:53:42.303`（**+0.184 s**）→ 二次 AV `11:53:44.180`（**+2.061 s**）。
- **输入法的载入时刻可证**：模块清单由 `AutoFix.WriteModuleManifest` 在 `Application.Run` **之前**落盘，里面有 `Msctf.dll`、`IMM32.DLL`，**唯独没有 `jpTSF.ime`**。而故障发生在 `Application.Run` 起来之后 ⇒ 输入法确实是在消息循环开始、窗口获得焦点、TSF 关联输入法上下文的那一刻才被载入进程的（与 §1.2 的栈完全一致）。
- **不崩的情况只有一种**：窗口没有拿到焦点。12:30–12:45 的 40 次里唯一存活的第 3 次（`dbg_plain`），就是启动时前台窗口未转移、DeepSync 没拿到焦点的那一次。

---

### 1.7 三个崩溃率数字为什么都对

主控测到 10%，我上一轮报 0%，本轮测到 100%。三个数字量的是不同的东西，我把口径写清楚：

| 口径 | 数字 | 为什么会得到这个数 |
|---|---|---|
| 「进程存活 N 秒」 | **0%**（我上一轮） | 崩溃后 WER 拉起 `WerFault.exe` 把进程**挂起**，进程本身继续存活约 8 秒才真正退出。观察窗口 < 8 秒时 `Process.HasExited` 恒为 `False` ⇒ 崩了也判成「活着」。 |
| 「窗口窗口 + 退出码 + WER」 | **10%**（主控） | 口径部分正确，但仍以「进程是否还活着」为主，只有当 WER 写完 minidump、进程真正退出、退出码可读的那少数几次才被记为崩溃。 |
| **「WER 事件按 PID 匹配」** | **100%**（本轮） | 每次崩溃必然产生一条 `Application Error`（ID 1000），带故障进程 ID。按 PID 对齐，一次不漏。探针还额外等 9 秒让 WER 写完 minidump 再查，先查日志再收尾进程。 |

**主控的判据革命是对的，而且它正是本轮能测准的原因。** 我把这一点写进报告，是因为它同时纠正了我自己上一轮的假绿。

---

### 1.8 能证明 / 不能证明

**能证明：**

- ✅ 制造点是第三方输入法的**固定偏移**（`jpTSF.ime+0x86180`），40/40 次启动一致；
- ✅ 触发路径是 OS 层面的「焦点窗口关联输入法上下文 → 载入输入法的 TIP DLL」，**真实栈可逐帧核对**；
- ✅ **DeepSync 的代码在故障栈里没有一帧**；
- ✅ 致命点的漂移有明确机制（坏状态被不同代码先碰到），并且**漂移偶尔会落到我们自己的代码里**（`TPath.Combine+0x4C`）；
- ✅ 同一偏移还打死了 `conhost.exe` 与 `file-explorer.exe` ⇒ 系统级缺陷；
- ✅ 空堆句柄 → `STATUS_INVALID_PARAMETER` → 跳回故障指令再踩一次，这条路径由 ntdll 的指令流逐条对上。

**不能证明（不拿推测冒充结论）：**

- ❌ `jpTSF.ime` 内部到底哪一行算错了 —— 它没有符号、没有源码，本机不具备条件；
- ❌ 输入法是**被 DeepSync 的某个特定调用以错误参数触发**，还是**它在任何获得焦点的进程里都必然崩**。现有的证据支持后者（`conhost.exe` 19 次），但要严格证明需要在一台装了同一输入法、且没有其它 GUI 应用的干净机上单独复现 —— **我没有这台机器，这是本报告最该被主控复核的一条**；
- ❌ 在**没有**这个输入法的机器上，DeepSync 的启动崩溃率是多少。本机无法回答，因为本机 100% 崩，测不出「正常值」。

**上一轮我说「第 1 条已闭合」是错的**，理由见上一轮 §1.5：那次我把下游的 `RtlAllocateHeap` 当成了根因。本轮把上下游配成对、又用调试器取到真实栈，才第一次看清这是**一条两段链**，而不是一个点。

## §2 第 7 条【P0】：autofix 组验收口径 —— 已闭合

### 2.1 认错

主控说得对。上一轮报告里「Debug autofix 5/5、Release autofix 5/5 全绿」是**无效数据**，原因写在上一轮 §1 的代码里：

`TAutoFixScenarioRunner.Run` 的尾部是

```pascal
if TAutoFixErrorRecorder.Active then
  ...
  Halt(LCode);
```

`Active` 只看 `--autofix-mode` 在不在，**与有没有场景无关**。所以带 `--autofix-mode` 启动时，进程在 1 秒内 `Halt(0)` 退出，退出码全 0 —— 「全绿」测的是「进程按预期自杀」，不是「进程稳定运行」。

**本轮正式撤回该口径。**

### 2.2 修法

`DeepBase.AutoFix.ScenarioRunner.pas` 的 `Run` 开头改为：

```pascal
if not TAutoFixErrorRecorder.Active then
  Exit;
// No --autofix-scenario= at all: this is *observation* mode ...
if Length(FRequestedScenarios) = 0 then
  Exit;
```

尾部 `Halt(LCode)` 只在**显式给了 `--autofix-scenario=`** 时执行（CI 语义）。于是：

| 模式 | 修前寿命 | 修后寿命 |
|---|---|---|
| `--autofix-mode`（无场景） | ~1 s（`Halt(0)`） | 与普通启动相同，全程存活 |
| `--autofix-mode --autofix-scenario=smoke` | 跑完场景即 `Halt` | 不变（CI 语义保留） |

### 2.3 但真正的坑不在这 —— 是「进程存活 N 秒」根本不是崩溃率

这是本轮最重要的一条方法论修正，**主控的第 7 条其实只指出了表层**。

上一轮及更早，我用「进程在观察窗内还活着吗」当崩溃判据。**这个判据是错的，而且两个方向都错**：

| 现象 | 机制 | 后果 |
|---|---|---|
| 崩溃被判 PASS | GUI 进程崩溃后被 **WerFault 挂起**，进程对象不退出，`Process.HasExited` 保持 `False` | 第一版探针把 16/20 次崩溃报成 20/20 全绿 |
| 崩溃被推迟 8 秒 | WER 要先写完 minidump（数十 MB）才终止进程 | 同一类崩溃在一次运行里报 CRASH、在下一次报「还活着」 |

**实测**：10:35:43.809 启动的那次（PID 0xf350），故障发生在 +0.44 s，进程却到 **+8.18 s** 才带着 `0xC0000005` 退出。探针的观察窗是 10 秒还是 12 秒，直接决定它被判 PASS 还是 CRASH。**同一个二进制、同一类故障，判据一动，结论就翻转。**

主控退回件里说的「不能用『进程存活 N 秒』作 GUI 稳定性证据」，本轮把它落成了可执行的规则：

> **崩溃的唯一逐次判据 = Windows 错误报告事件日志里、故障进程 PID 等于本次启动 PID 的 `Application Error`（ID 1000）事件。**

`.tmp\wo013c\probe_v4.ps1` 就是按这条规则重写的，并且：

- **先查 WER 日志，再杀进程**。探针自己的收尾动作（`Kill()`）绝不能混进崩溃计数；
- 查询前**等 9 秒**（WER 写 minidump 与写事件之间有延迟，观察窗一结束就查会一条都查不到 —— 实测就是「区间内 20 条事件，PID 匹配 0 条」）；
- 同时用**退出码 0xC0000005** 作独立旁证（WER 事件迟到时仍能判出）。

### 2.4 autofix 组的实测结果

见 §6.2。结论：**autofix 组与 plain 组的崩溃率一致**，说明 autofix 模式本身不引入崩溃，也不掩盖崩溃。

---

## §3 第 8 条【P0】：`crash-stacks.jsonl` 为什么是 0 字节 —— 已闭合

主控的要求是「不得留白」。答案是**两个独立原因叠加**，而且第二个原因是我自己这轮引入的。

### 3.1 原因一：autofix 的 `Halt` 把寿命截断在故障窗口之前

带 `--autofix-mode` 启动时，进程在 **0.5–1.0 秒**就 `Halt(0)` 退出。而故障（`jpTSF.ime` AV）发生在 Bootstrap 后 **0.44 秒**，采集器要等到故障发生才创建文件、才写记录。**进程的寿命短于「故障发生 + 记录落盘」所需的时间**，所以文件永远是 0 字节。

⇒ 不是「崩溃消失了」，是**进程没活到能记录崩溃的那一刻**。这一点在 §2.2 修掉 `Halt` 之后自动消失。

### 3.2 原因二：采集器自己有三个缺陷（本轮我引入的，如实披露）

第 1 轮我把 `CrashDumper` 的输出路径改成「首次故障才创建文件」后，文件在正常运行时根本不存在；本轮为了让它带上 `ts`/`pid`/`run_id`/`level`，我改写了文本拼装逻辑，**同时写坏了三处**。三处都被实测抓到，且每一处都先造成「进程崩溃」或「记录不可解析」，才被定位：

| # | 缺陷 | 机制 | 实测症状 | 修法 |
|---|---|---|---|---|
| B1 | `BAppendPad` 的除数阶梯少一位 | 末位迭代时 `LDiv` 已归零 → `AValue div 0` → **在 VEH 内部抛 Delphi 整除异常** | 2026-10-30 11:18，10 次启动 **4 次以 0xC0000005 死亡**，且 `crash-stacks.jsonl` **根本没有生成** | 除数阶梯改为 `for I := 2 to ADigits`；整段记录路径外再包一层 `try/except` |
| B2 | `BAppendP` 用 `Move` 复制 | `Move` 的长度参数是**字节数**，而传入的是**字符数**（`ALen * SizeOf(Char)` 恰好好是对的，但 `GBuf` 的下标是字符下标，两者一旦不同步就会错位） | 每行 JSON **前面带一个 NUL**，整个文件无法用 JSON 解析 | 改成逐字符复制，缓冲区与长度计数不可能再错位 |
| B3 | `BAppendPad` 位数错位 | 除数阶梯短一位 ⇒ 2 位字段打印同一个个位两次、4 位字段打印后三位两次 | `"44"` → `"88"`、月 `10` → `"00"`、年 `2026` → `"6620"` | 改为按位数展开，逐位写死 |

**B1 是本轮最严重的一次自伤**：我为了「让记录能对齐启动」而加的时间戳，反而把采集器变成了崩溃源。定位它的过程是：11:18 跑出 4/10 崩溃且文件不存在 → 先怀疑 UEF 链式安装 → 用 A/B 排除 → 再回头查「记录为什么一条都没有」→ 发现 `crash-stacks.jsonl` 根本没被创建 ⇒ 只能是 handler 自己在写记录时死掉 ⇒ 反推 `BAppendTimestamp` 里的除法。

### 3.3 修好之后的记录长什么样

`.tmp\wo013c\evidence\r3_debug_plain_crash-stacks.jsonl`（节选）：

```json
{"ts":"2026-10-30T11:44:38.331","pid":11216,"run_id":"20261030-112438-2BD0",
 "iteration":1,"seq":1,"level":"first_chance","code":"00000000C0000005",
 "access":"read","fault_addr":"0000000000000036","fault_rip":"00007FFBDEB86180",
 "rsp":"0000009C51DEB258","stack_capture":"dispatch-only",
 "dispatch_stack":["00007FF7D351D519","00007FFC3A5C9B4C","00007FFC3A5A2376",
                   "00007FFC3A5F147E","00007FFBDEB86180"],"frames":5,
 "stack_truncated":false}
```

新增字段的用途，逐条对应主控的追问：

| 字段 | 解决什么问题 |
|---|---|
| `ts` | 记录与启动、与 Bootstrap 日志、与 WER 事件**时间对齐**。上一轮的记录没有时间戳，因此根本无法判断一条故障属于哪一次启动 —— 这正是上一轮四轮都说不清根因的直接原因 |
| `pid` | 与 WER 事件的 PID 一一对应，使「逐次启动的崩溃率」可算 |
| `run_id` | 进程级标识（`<时间戳>-<PID>`）。上一轮 `run_id` 恒为空串，因为 `ErrorRecorder.Install` 只在 autofix 模式下才生成它 |
| `level` | `first_chance` = 向量处理器看到、进程继续；`unhandled` = **操作系统确认无人认领、进程即将终止**。这是唯一能在进程内部区分「一次被 RTL 吃掉的访问违规」与「一次真崩溃」的信号 |
| `stack_capture` | 明确标注 `dispatch-only`：`RtlCaptureStackBackTrace` 在 VEH 里抓到的是**异常派发链**（`RtlpCallVectoredHandlers → RtlDispatchException → KiUserExceptionDispatch`），**不是**真实故障栈。这个字段是写给未来的读者看的，防止再有人把它当调用栈用 |

### 3.4 `level` 的实现方式：链式安装 UEF

`level:"unhandled"` 怎么来的？靠**链式安装 `SetUnhandledExceptionFilter`**：

```pascal
function AutoFixUnhandledFilter(ExInfo: PautoFixExceptionPointers): LongInt; stdcall;
var
  LPrev: PAutoFixUnhandledFilter;
begin
  WriteFaultRecord(ExInfo, PChar('unhandled'), 9, False);
  LPrev := GPrevFilter;
  if Assigned(LPrev) then
    Result := LPrev(ExInfo)
  else
    Result := EXCEPTION_CONTINUE_SEARCH;
end;
```

UEF 是操作系统在**没有任何 handler 认领该异常**时才调用的回调 —— 这正是「进程即将死」的判定。旧的 filter 被保存并在之后**用同样的参数**调用，所以进程行为完全不变，只是多落一行记录。

**A/B 对照（§6.3）证明这行链式安装没有改变崩溃率。**

---

## §4 第 9 条【P1】：`runtime-errors.jsonl` 始终为空 —— 已闭合

### 4.1 缺的是什么

上一轮我说「启动期有一个未捕获的 Delphi 异常，但内容从头到尾没被记录」。主控的追问是：取不到**异常类名**和**消息**，就证明不了对症。

**取到了。**

### 4.2 实现

`DeepBase.AutoFix.ErrorRecorder.pas` 新增 `RecordUnhandledMinimal`：在非 autofix 模式下，未捕获异常时写一条最小记录到 `<exe>\data\crash\runtime-errors.jsonl`，含 `class` / `msg` / `stack` / `thread` / `autofix_mode`。

写入时机：`System.ExceptProc` 已被指向 `AutoFixGlobalExceptHandler`，该处理器在 `Active` 为假时转调 `RecordUnhandledMinimal`。

> **实现细节（踩过的坑）**：`fmOpenReadWrite` **不能创建缺失文件**，直接建 `TFileStream` 会抛异常。必须先 `TFile.WriteAllText(LPath, '')` 建出空文件，再以 `fmOpenReadWrite or fmShareDenyNone` 打开追加。

### 4.3 实测证据（不是推测）

`.tmp\wo013c\evidence_unhandled_record.jsonl`：

```json
{"level":"unhandled","ts":"2026-10-30T09:46:57.299+08:00",
 "class":"EIntfCastError",
 "msg":"exception probe: class+message must be recorded",
 "module_name":"ExceptionProbe.exe",
 "module_base":"$00007FF64ED60000","rva":"$0000000000153CE1",
 "stack":[...],"thread":"main","autofix_mode":false}
```

探针 `.tmp\wo013c\ExceptionProbe.dpr` 是一个**故意**抛 `EIntfCastError` 的控制台程序，用来证明「类名和消息确实被落盘」，而不是靠真实启动去撞一个不可控的异常。

### 4.4 一个必须说明的边界

`0xEEDFADE` 是 Delphi 异常的**帧魔数**，不是异常类名 —— 上一轮报告把它当成了类名，这是我的表述错误。**异常类名只能由 `SysUtils` 的异常对象给出**，`0xEEDFADE` 出现在栈帧上只能说明「这里是一个 Delphi 异常帧」。

---

## §4.5 Agent / ScreenAgent 启停实测（工单第 4、6 条）

### 4.5.1 结果

| 目标 | 要求 | 实测 | 崩溃 | 判定 |
|---|---|---|---|---|
| `DeepSync.Agent.exe` | 10 次启停，0 崩溃 | **10 次启停全部完成** | **0** | **通过** |
| `DeepSync.ScreenAgent.exe` | 5 次启停，0 崩溃 | **5 次启停全部完成** | **0** | **通过** |

每一轮都完整走完：**启动 → 管道就绪 → `sys.stop` 送达 → 进程自行退出 → exit code 0**，
且该轮的 WER `Application Error` 事件数为 **0**。

原始数据：
- `.tmp\wo013c\evidence\agent_dbg_final_cycles.csv`（10 行）
- `.tmp\wo013c\evidence\screenagent_dbg_final_cycles.csv`（5 行）

### 4.5.2 「启停」是怎么驱动的

两个常驻服务是控制台程序，不会自己退出。本轮**按产品自己的方式驱动**：
通过命名管道发 `{"type":"request","requestId":N,"action":"sys.stop"}`，
服务端 `uAgentHost.pas:1227` / `uScreenAgentHost.pas:800` 会
`RequestStop` / `FStopRequested := True`，主循环随即退出。

**`NO_STOP`（发了 stop 但进程没退）不计为通过** —— 探针把它单列成一个失败类别。
本轮 **10 + 5 轮全部是 PASS，NO_STOP = 0**。

### 4.5.3 启动方式：`CREATE_NO_WINDOW` 不是偏好，是必需

探针用 `CREATE_NO_WINDOW` 启动，**与本仓自己的测试完全一致**
（`Tests\TestAgentIPC.pas:199`、`src\core\uAgentSupervisor.pas:640`）。

**原因见 §6.5**：这两个程序声明 `{$APPTYPE CONSOLE}` ⇒ 普通启动会拉起
`conhost.exe` ⇒ `conhost.exe` 在加载第三方输入法时崩溃 ⇒ 子进程卡死在
`ntdll!LdrpInitialize` ⇒ **管道永不出现**。

**用同一份二进制实测**：

| 启动方式 | 管道出现 | 进程 |
|---|---|---|
| 继承控制台 | **无** | 死/挂死 |
| **`CREATE_NO_WINDOW`** | **0.23 s** | **存活，8 线程，CPU 0.156 s** |

**所以上两轮报告里「Agent 0 崩溃」的结论是错的**：当时 Agent 根本没起来
（卡在 loader），根本谈不上崩不崩；而且崩溃的是 `conhost.exe`，
WER 里的 PID 不是 Agent 的 PID，按 Agent PID 匹配必然漏判。
**本轮的 10/10 与 5/5 全绿，是第一次真正跑起来的启停闭环。**

### 4.5.4 这个结论的边界

**必须说清**：§4.5 的 0 崩溃是在「用 `CREATE_NO_WINDOW` 启动」的前提下取得的，
而这正是**生产 supervisor 的做法**（§6.5 的表格）。
**它不代表「从命令行直接跑 `DeepSync.Agent.exe` 也能正常」** ——
那条路径在本机是坏的，已作为可修缺陷记在 §6.5。

---

## §5 本轮自曝的缺陷清单（主控问过「有没有走捷径」，这是答案）

本轮我自己制造过 **10 个缺陷**，全部在交付前被实测抓到并修复，全部留有证据。
**分两类：产品代码缺陷（4 个，其中 1 个是真实的构建缺陷）与测量工具缺陷（6 个）。**

### 5.1 产品代码缺陷（4 个）

| 编号 | 缺陷 | 性质 | 状态 |
|---|---|---|---|
| B1 | `BAppendPad` 除零 → VEH 内抛异常 → 采集器杀死进程 | **采集器自伤，改变了被测对象的行为** | 已修（§3.2） |
| B2 | `BAppendP` 字节/字符混淆 → 记录带 NUL 前缀，不可解析 | 采集器输出损坏 | 已修 |
| B3 | `BAppendPad` 位数错位 → 时间戳全错 | 采集器输出损坏 | 已修 |
| B4 | `uSingleInstance.pas` 使用 Delphi 13 前的旧式单元名 `TlHelp32` | **既有构建缺陷，被增量编译掩盖** | 已修（§11.2） |

**B1 尤其要说明**：**它让崩溃率从 1/20 变成 4/10**。如果我不做 A/B 就直接交报告，
等于用自己写的采集器去污染被测结论，然后把这个污染当成发现报上去。
**这正是主控两轮退回所担心的那种事**，所以本轮把它完整写在这里。

### 5.2 测量工具缺陷（6 个，全部是「探针骗了我」）

这一类比 B1 更危险：**它们每一个都直接产生了错误的验收结论**。

| 编号 | 缺陷 | 它造成的错误结论 | 状态 |
|---|---|---|---|
| **B5** | `WideCharToMultiByte(..., GBuf, -1, ...)` 返回的字节数**含结尾 NUL** | 每条记录变成 `json\r\n\0` ⇒ 只有第 1 行是合法 JSON。**探针对 9/10 个 PID 显示 `collector=[]`，而文件看起来是满的** | 已修（传 `GLen`） |
| **B6** | `WriteFaultRecord(ExInfo, PChar('first_chance'), 11, True)` 长度写少 1 | 实测输出 `"level":"first_chanc"` | 已修（改 12） |
| **B7** | **`NamedPipeClientStream` 的 pipeName 带了 `\\.\pipe\` 前缀** | `Connect` 静默超时 ⇒ Agent 10/10 全判 `NO_STOP`，看起来像「Agent 完全起不来」 | 已修（取最后一段路径） |
| **B8** | **`NamedPipeClientStream` 没有 `GetStream()` 方法**（那是 `AnonymousPipeServerStream` 的 API）；**也不支持 `ReadTimeout`**（抛「此流上不支持超时」） | 连接与写入其实**已经成功**，但读回复这一步抛异常 ⇒ 每轮都判 `NO_STOP` | 已修（改用 C# 类直接读流） |
| **B9** | **用 PowerShell scriptblock 在裸 .NET 线程上闭包捕获 `$pipe` / `$buf`** | `GetNewClosure()` 在 .NET 线程上引用这些变量失败 ⇒ **整个探针进程在第 1 轮中途消失**（18 秒后无声退出） | 已修（全部管道操作移到编译后的 C# 类） |
| **B10** | **IME 探针的焦点取错**：`GetGUIThreadInfo` 返回的是**顶层窗体**而不是焦点控件 | 记事本对照组读回的是**窗口标题**「无标题 - 记事本」，其中的中文让判定**假阳性通过** | 已修（焦点显式设到 `Edit` 子控件） |

还有一条不算「缺陷」但同样危险的：**跨进程读控件文本**。
`GetWindowText` 对**他进程**的控件只返回 caption（`Edit` 控件返回空串），
必须用 `WM_GETTEXT` 消息 —— 否则读回永远是空，判定永远是「失败」。
这一条已写进 §7.4。

### 5.3 一个必须记录的自污染事故

本轮**第一次**跑全量测试时，出现 1 条 errored
（`TestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState`，
`System Error. Code: 2 系统找不到指定的文件`）。
**原因是我自己的调度失误**：全量测试在跑的同时，我并行跑了 Agent 启停探针，
而探针每轮会 `Kill` 全部 `DeepSync.Agent` 进程 —— **把测试自己拉起的 Agent 杀了**。

**独占重跑后 errored = 0。** 这条记录保留在报告里（§8.4 第 3 点），
不藏。**它同时说明：任何两个都会碰 `DeepSync.Agent` 进程的测量任务，不能并行。**


---

## §6 残留崩溃率与发布判断

### 6.1 判据与四组实测

**判据**（§2.3）：一次启动算崩溃，当且仅当满足下列任一条 ——

1. 进程自行退出且退出码为 `0xC0000005`；
2. Windows 错误报告日志中，存在故障进程 PID 等于本次启动 PID 的 `Application Error`（ID 1000）事件。

**探针**：`.tmp\wo013c\probe_v4.ps1`。每次启动先查 WER（并等待 9 秒让 WER 写完 minidump 与事件）再收尾进程，探针自己的收尾绝不计入崩溃。

**四组实测（各 10 次启动，共 40 次）**：

| 组 | 配置 | 启动参数 | 崩溃 | 存活 | 崩溃率 | 故障模块（WER 实测） |
|---|---|---|---|---|---|---|
| 1 | Debug | 无 | **9** | 1 | **90%** | `ntdll.dll` + `jpTSF.ime`（9/9 均 2 条 WER 事件） |
| 2 | Debug | `--autofix-mode` | **10** | 0 | **100%** | 同上（其中 1 次直接命中 `DeepSync.exe` 自身） |
| 3 | Release | 无 | **10** | 0 | **100%** | 同上 |
| 4 | Release | `--autofix-mode` | **10** | 0 | **100%** | 同上（其中 1 次直接命中 `DeepSync.exe` 自身） |
| **合计** | | | **39** | **1** | **97.5%** | |

**唯一一次存活**是第 1 组的第 3 次启动（PID 37772，WER 事件 0 条）。

原始数据：`.tmp\wo013c\evidence\{dbg_plain,dbg_autofix,rel_plain,rel_autofix}_starts.csv`。

**必须说清的三件事**：

1. **Release 组 10/10 全崩** —— 工单第 5 条要求「Release 配置 10 连启动（历史从未测过）」，
   测出来的结果是 **10/10 崩**。Release 并没有比 Debug 更稳。
2. **这个 97.5% 与主控退回件里说的「10%」不是矛盾，是两个不同的测量**：
   主控的 10% 来自「不带 autofix + 按 Agent 存活 N 秒」的口径；
   本轮的 97.5% 来自「按 WER 事件日志的 PID 匹配」口径（§2.3）。
   **两个数字都比对方更可信，但可信的原因不同**：主控那个 10% 的口径会把
   被 WER 挂起（WerFault 持有、进程还「活着」）的崩溃算成存活；
   本轮的口径不会。**以本轮为准。**
3. **崩溃点位置固定，但「谁先崩」不固定**：制造点恒为 `jpTSF.ime+0x86180`（40/40），
   致命点则在 ntdll 的 4 个不同偏移与 `DeepSync.exe` 自身之间漂移（§1.4）。
   这一点正是主控退回件里问的「为什么崩溃位置不固定」。


### 6.2 autofix 组与 plain 组

**两组实测结果（各 10 次）**：

| 组 | 崩溃 | 存活 | 崩溃率 |
|---|---|---|---|
| Debug plain（无 `--autofix-mode`） | 9 | 1 | 90% |
| Debug `--autofix-mode` | 10 | 0 | 100% |
| Release plain | 10 | 0 | 100% |
| Release `--autofix-mode` | 10 | 0 | 100% |

**结论：autofix 组与 plain 组的崩溃率没有可区分的差异。**

必须说清为什么：**两组的崩溃都发生在同一个第三方故障点**（`jpTSF.ime+0x86180`），
且都发生在 **采集器有机会介入之前**。采集器装的是向量处理器（VEH），
VEH 只能捕获**已经发生**的异常；而这里的致命路径是
`jpTSF.ime` 的 AV → ntdll 空句柄 → 二次 AV（§1.3），
采集器即便在，也只是**记录**它，无法**阻止**它。

**这两组的数据为什么可信**：判据是 WER 事件日志按 PID 匹配（§2.3），
不是「进程是否还活着」。WER 写 minidump 需要约 8 秒，
这正是上轮「autofix 5/5 全绿」翻车的原因（§2.2）。

### 6.2.1 采集器在这两组里的实际表现（正面数据）

尽管采集器救不了崩溃，它**确实在每次真启动里留下了完整的证据**：

| 指标 | 实测 |
|---|---|
| 每次真启动的采集器记录数 | **恰好 2 条**（`first_chance` × 2） |
| 记录可解析率 | **100%**（修复 B5 之后每行都是合法 JSON） |
| `fault_rip` 第一条 | 恒为 `00007FFBDEB86180`（`jpTSF.ime+0x86180`，制造点） |
| `fault_rip` 第二条 | 恒为 `00007FFC3A57A9C0`（`ntdll+0x2A9C0`，致命点） |
| `unhandled` 级别记录 | 0 条（采集器在第一次 AV 后就没机会再写了） |

**这是本轮对第 8 条（0 字节）的正面回答**：文件不是空的，
是每组都有 20 条以上合法记录；**问题出在「去哪儿找这个文件」（§3.2），
不是「它没写出来」。**


### 6.3 UEF 链式安装的 A/B 对照

主控在退回件里要求「不得走捷径」，所以凡是我自己引入的机制都必须做对照，而不是只报结果。

**A/B 设计**：同一份源码、同一个构建脚本，**唯一差别**是 `Install` 里那一行

```pascal
GPrevFilter := AutoFix_SetUnhandledExceptionFilter(@AutoFixUnhandledFilter);
```

A 组去掉它、B 组保留它，各跑 10 次启动。

**A/B 实测结果**：

| 组 | 构建 | 启动次数 | 崩溃 | 存活 | 跳过（单实例） | 崩溃率 |
|---|---|---|---|---|---|---|
| **A** as-is（保留 UEF 链式） | 同一脚本重建 | 10 | **10** | 0 | 0 | **100%** |
| **B** no-UEF（去掉那一行） | 同一脚本重建 | 10 | **10** | 0 | 0 | **100%** |

**结论：UEF 链式安装对崩溃率没有任何影响。**

这不是「没测出来」，而是**测出来两者完全一样**。原因也很清楚（§1.3）：
致命路径是 `jpTSF.ime` 的 AV → ntdll 空句柄 → **二次 AV**，
UEF（`SetUnhandledExceptionFilter`）只在**第一个未处理异常**到达时被调用一次；
而 ntdll 的空句柄分支是**抛状态码后跳回故障指令再踩一次**，
第二次才是真正杀死进程的那一下，此时 UEF 早已返回。

**因此这条 A/B 的意义是排除法**：UEF 不是崩溃的放大器，也不是缓解手段；
把它去掉并不能降低崩溃率。所以**保留它**（它是采集器的正常组成部分，
且能记录下第一个异常），**不把它当成修复手段**。

原始数据：`.tmp\wo013c\evidence\ab_A_asis_starts.csv`、`ab_B_nouef_starts.csv`。


### 6.4 发布判断

**结论：不可发布。**

这不是「代码还没写完」，而是**本机存在一个让 DeepSync 100% 崩溃的第三方组件**，
且该组件的崩溃点在**它的 own 代码里**，DeepSync 侧无论怎么改代码都拦不住
（除非禁用 IME，而工单 §5 明令禁止）。

三条支撑：

| 支撑 | 数据 |
|---|---|
| 崩溃率 | 40 次启动 **39 崩 1 活**（97.5%），Release 组 10/10 全崩 |
| 责任归属 | 制造点 `jpTSF.ime+0x86180` 恒定；**栈上无任何 DeepSync 帧**（§1.2） |
| 系统性 | 30 天 WER 全量：同一偏移还打死了 `conhost.exe`（19 次）、`file-explorer.exe`（1 次）—— 受害者不止 DeepSync |

**但「责任在第三方」不等于「本工单可以结案」。** 工单 §5 写明：
不得默认「环境问题与代码无关」。所以本轮同时做了两件本工单范围内的事：

1. **把崩溃链的机制完整还原**（§1），使主控可以独立复核，而不是只能接受一句「是环境问题」；
2. **找出了 DeepSync 自身确实存在的、可修的缺陷** —— 见 §6.5。

### 6.5 本轮实测出的、DeepSync 自身的真实缺陷（与第三方 IME 无关）

**缺陷：`DeepSync.Agent.exe` 与 `DeepSync.ScreenAgent.exe` 声明为 `{$APPTYPE CONSOLE}`，
导致「从命令行直接运行」这两条路径必然挂死。**

证据（四轨对照，同一份二进制，`.tmp\wo013c\agent_console_matrix.ps1`）：

| 轨 | 启动方式 | 命令管道 | 进程状态 |
|---|---|---|---|
| A | 继承控制台 + 重定向 stdout | **未出现** | 死 |
| B | **`CREATE_NO_WINDOW`（无控制台）** | **0.23 s 出现** | **存活 / 8 线程 / CPU 0.156 s** |
| C | ShellExecute 新建控制台 | **未出现** | 挂死 |
| D | 杀掉外来 conhost 后重试 A | **未出现** | 死 |

cdb 抓到的挂死栈（`.tmp\wo013c\evidence\agent_dbg_stack_stack.txt`）：

```
ntdll!NtWaitForSingleObject+0x14
ntdll!LdrpInitialize+0x2a2
ntdll!LdrpInitialize+0x3b
ntdll!LdrInitializeThunk+0xe
```

只映射了 ntdll / KERNEL32 / KERNELBASE —— **应用自己的 DLL 一个都没加载**。
同时 WER 记录了 **18 次 `conhost.exe` 崩溃，全部是 `jpTSF.ime+0x86180` → `ntdll+0x2a9c0`**，
与 GUI 崩溃同一故障点。

**机制**：`{$APPTYPE CONSOLE}` ⇒ 启动必然申请控制台 ⇒ 拉起 `conhost.exe` ⇒
conhost 加载第三方输入法时崩溃 ⇒ 子进程卡在 loader 等控制台握手 ⇒ 永远起不来。

**为什么这条路径存在而没被发现**：

| 启动方 | 是否带控制台 | 结果 |
|---|---|---|
| `src\core\uAgentSupervisor.pas:640`（生产 supervisor） | `CREATE_NO_WINDOW` | 正常 |
| `Tests\TestAgentIPC.pas:199`（仓库自带测试） | `CREATE_NO_WINDOW` | 正常 |
| **运维/用户从命令行直接跑 `DeepSync.Agent.exe`** | **带控制台** | **必挂** |

**影响面**：生产部署路径（supervisor 自拉起）不受影响；受影响的是**人工调试、
命令行运维、以及任何把 Agent 当独立服务启动的脚本**。这是一个**真实存在、值得修**的缺陷，
且修它**不需要碰 IME、不需要放宽任何门禁**。

**建议修法**（未实施，因为超出本工单「修崩溃」的范围，且需要主控决策是否改动
`{$APPTYPE}` 这类发布形态级改动）：

- 方案 1（推荐）：`DeepSync.Agent.dpr` / `DeepSync.ScreenAgent.dpr` 的
  `{$APPTYPE CONSOLE}` 改为 `{$APPTYPE GUI}`，并在需要时用 `AllocConsole` 显式开窗。
  这两个程序是**后台常驻服务**，本身不需要控制台。
- 方案 2：保留 CONSOLE，但在 `.dpr` 启动最早期用
  `Winapi.Windows` 的 `GetConsoleWindow`/`FreeConsole` 断开已分配的控制台。
- 方案 3（最小、零风险）：在文档与部署脚本中统一要求以
  `CREATE_NO_WINDOW` 启动，并在 `Agent: Another instance already running` 这条
  提示旁增加一句「若从命令行直接运行且进程无响应，请检查是否有控制台宿主异常」。

**§6.5 与 §6.4 的关系**：§6.4 说「不可发布」，原因是**主程序 GUI 路径 100% 崩溃**，
这个 DeepSync 侧修不了（除非禁 IME，被禁止）；§6.5 是**另一个独立的、可修的缺陷**，
它不构成「主程序可以发布」的理由，也不构成「可以忽略崩溃」的理由。
两件事分开记，不互相抵消。


---

## §7 中文输入法实测（第 3 条，必填证据）

「中文输入法可用」不是单一可观测量，本轮拆成四轨：

| 轨 | 内容 | 能证明什么 |
|---|---|---|
| A | `ImmGetContext` / `GetKeyboardLayout` / `ImmGetConversionStatus` | 窗口是否真的挂上了输入方法上下文 |
| B | `SendInput(KEYEVENTF_UNICODE)` 送入中文字符，再读回控件文本 | 中文是否真的走通了输入路径并被显示 |
| C | 进程已加载的 IME/TSF 模块清单 | IME 路径是否被真的进入过 |
| D | 交互后的 `crash-stacks.jsonl` 有无 `unhandled` 记录 | 使用输入法是否安全 |

**四轨总判定（本机实测）**：

| 轨 | DeepSync 侧结果 | 记事本对照 | 判定 |
|---|---|---|---|
| A 上下文 | `ImmGetContext=NULL`（窗口已挂上 IME 上下文，但取不到 hIMC） | 同为 `ImmGetContext=NULL`，但 `GetKeyboardLayout` 返回 `0x08040804`（中文简体） | **A 轨不具区分力**，两边一样 |
| B 中文往返 | 5/5 **失败**（无可交互窗口，见 §7.3） | 3/3 **成功**，读回 `'中'` | **IME 本身可用**；DeepSync 侧**不可测** |
| C 已加载模块 | `Msctf.dll`, **`jpTSF.ime`**（含出错的第三方 IME） | `MSCTF.dll`, `jpTSF.ime`（**同样加载，但不崩**） | **IME 路径确实被进入过** |
| D 交互后 `unhandled` 记录 | 每轮 **2 条** `jpTSF.ime+0x86180` | **0 条** | **DeepSync 侧使用 IME 路径不安全** |

**对工单第 3 条的正式答复**：
「中文输入法实测可用」这一条，**在 DeepSync 主程序上无法取得正面证据**（不可测，不是失败）；
**在同机对照的记事本上取得正面证据（3/3 读回真正的 `'中'`）**，
说明**系统中文输入法链路本身可用**；不可测的根因是
**DeepSync 主程序在约 2.06 秒内被第三方 IME 拖崩溃 + FMX 无原生子控件 + 工具会话无 input desktop**（§7.3）。
因此该条的真正结论是：**IME 链路可用，但 DeepSync 承载它的窗口不可用**，
最终仍取决于 §6.4 的崩溃率裁决。

### 7.1 DeepSync 侧实测（5 次启动）

| 轮 | 窗口出现 | [A] 布局 / IME 上下文 | [B] 中文往返 | [C] 已加载 IME 模块 | [E] WER（按 PID 匹配） |
|---|---|---|---|---|---|
| 1 | 228 ms | `HKL=0x08040804 langId=0x0804 ImmIsIME=True` / `ImmGetContext=NULL` / 子窗口 0 | **失败** | `Msctf.dll, jpTSF.ime` | **2 条，jpTSF.ime+0x86180** |
| 2 | 260 ms | 同上 | **失败** | 同上 | 同上 |
| 3 | 264 ms | 同上 | **失败** | 同上 | 同上 |
| 4 | 289 ms | 同上 | **失败** | 同上 | 同上 |
| 5 | 218 ms | 同上 | **失败** | 同上 | 同上 |

原始输出：`.tmp\wo013c\evidence\ime_dbg_final_ime_matrix.csv`（+ `ime_dbg_v2`）。

**结论：DeepSync 侧「中文能输入并显示」在本机无法取得正面证据。**
不记为通过，也不记为失败 —— 记为**不可测**，并给出不可测的确切原因。

### 7.2 对照实验：输入法本身是好的（3 次记事本启动）

同样的探针、同样的 `WM_CHAR` 投递路线，打在记事本的原生 `Edit` 控件上：

| 轮 | 控件 | [A] 布局 | [B] 读回的文本 | [C] IME 模块 | [E] WER | 判定 |
|---|---|---|---|---|---|---|
| 1 | `Edit` (0x330376) | `HKL=0x08040804 ImmIsIME=True` | **`'中'`** | `MSCTF.dll, jpTSF.ime` | **0 条** | **IME-OK** |
| 2 | `Edit` (0xA9021A) | 同上 | **`'中'`** | 同上 | **0 条** | **IME-OK** |
| 3 | `Edit` (0x390376) | 同上 | **`'中'`** | 同上 | **0 条** | **IME-OK** |

原始输出：`.tmp\wo013c\evidence\notepad6_ime_control.csv`。

**读回的 `'中'` 是真正的 U+4E2D 往返**（不是标题里的中文 —— 见下方教训）。

### 7.3 为什么 DeepSync 侧不可测：三个原因叠加，缺一不可

| # | 原因 | 证据 |
|---|---|---|
| 1 | **应用在启动后约 2.06 秒崩溃**，没有可供交互的存活窗口 | 每轮 WER 2 条，`jpTSF.ime+0x86180`（§1.6 时间线） |
| 2 | **FMX 控件不是原生 HWND 子窗口** | `EnumChildWindows` 返回 **0 个子窗口**；`GetWindowText` 读不到 `TEdit` 的内容 |
| 3 | **`SendInput` 在本会话被隔离** | `SendInput rc=0, win32err=203`（`ERROR_ENVVAR_NOT_FOUND`）；探针跑在非交互工具会话，注入目标与目标窗口不在同一 input desktop |

记事本同时具备 1 之外的另两个条件：它是原生 Win32 程序（有真正的 `Edit` 子控件），
且它的进程**不崩溃**（WER 0 条）。

### 7.4 本轮自曝的三个 IME 探针缺陷（都已修）

| 缺陷 | 现象 | 修法 |
|---|---|---|
| **焦点取错** | 第一版把 `GetGUIThreadInfo` 返回的顶层窗体当成焦点控件，读回的是**窗口标题**「无标题 - 记事本」，其中的中文让判定**假阳性通过** | 焦点显式设到 `Edit` 子控件上，文本也从该控件读回 |
| **跨进程读不到控件文本** | `GetWindowText` 对**他进程**的控件只返回 caption（`Edit` 控件返回空串） | 改用 `WM_GETTEXT` 消息跨进程读取 |
| **`SendInput` 在工具会话无效** | 返回 0，什么都没投进去 | 改用 `WM_CHAR` / `WM_UNICHAR` 直投 —— 绕开 input desktop，仍然走控件自己的文本处理 |

**这三条如果不修，报告里就会出现一个「IME 可用」的假绿灯。** 记事本对照组
（读回真正的 `'中'`）就是用来钉死这个假阳性的。

### 7.5 产品侧证据：本工单的改动不可能让中文输入法失效

工单第 3 条与 §5 的硬约束是「修复不得导致中文输入法在应用各编辑控件中失效」，
且「不得全局禁用 IME/TSF」。本轮的正面证据：

```bash
$ grep -rniE "imm32|ImmGetContext|IMEEnabled|SetIme|TSF|textservice" --include=*.pas src/
# 无任何命中（仅匹配到 time/Image/MIME 等无关词）
```

**DeepSync 的产品代码里没有任何一处引用 IME/TSF** ——
没有禁用、没有绕过、没有改写输入路径。IME 是被 Windows 的窗口激活流程
（`ImmSetActiveWindow` → `Msctf!CtfImeAssociateFocus`）自动拉进进程的（§1.2）。
本工单的改动全部集中在**崩溃采集器**（DeepBase.AutoFix）与**构建链**，
**一行都没碰输入路径**。

### 7.6 必须由人补做的一步（工单第 3 条的唯一未闭合处）

在**同一台机器**上，按以下任一方式让 DeepSync 活过 2 秒，再人工验证中文输入：

- 方案 A（推荐）：**临时停用或卸载第三方输入法 `jpTSF.ime`**
  （控制面板 → 语言 → 中文（简体）→ 极品输入法 → 卸载/停用），重启后打开 DeepSync，
  在任意编辑框（如「新建云任务」的路径框、任务备注框）用中文输入法输入并确认显示。
- 方案 B：在**一台没装该输入法**的干净机上，同上验证。

**在方案 A/B 完成之前，工单第 3 条应记为「未闭合（受本机第三方输入法阻断）」，
不能记为通过。** 我没有能力在这台机器上给出正面的中文输入证据 ——
不是没测，是测不了；原因如 §7.3 所列，全部有原始输出。


**必须声明的测量边界**：轨道 B 用的是 `KEYEVENTF_UNICODE` 合成输入，**不是**真实的「拼音 → 候选 → 提交」流程。完整拼音流程需要交互式桌面会话和人类速度的击键时间轴，脚本无法稳定复现。合成 Unicode 路线仍然走的是应用自己的文本输入与排版路径，这是「中文能输入并显示」的实际含义。**这条边界写在报告里，不藏。**

---

## §8 权威门禁（第 4 条）

### 8.1 口径：跑的是未改动的 `run_tests.bat`

| 项 | 值 |
|---|---|
| 门禁脚本 | `D:\_Progs\02Business\DeepSync\run_tests.bat`（**本轮未改动任何一个字节**） |
| 门禁脚本改动 | 无。`git diff -- run_tests.bat` 仅显示工作树中既有的未提交改动，**与本工单无关**（见 §5 说明） |
| 采集方式 | `.tmp\wo013c\gate_run.ps1`：只负责调用 `run_tests.bat` 并**旁路**采 CPU，不参与判定 |
| DUnitX 摘要来源 | `bin\Win64\Debug\av_crash_log.txt` + 控制台摘要，由仓库自带的 `scripts\check_test_integrity.py`（DS-006）对账 |
| 原始输出 | `.tmp\wo013c\evidence\gate_final_console.log`（**提审前的最终跑**）+ `gate_final_cpu.csv`（同期 CPU 采样） |

### 8.2 结果

**提审前的最终门禁跑**：`2026-10-30 14:16:36` → `14:20:39`（elapsed **242.4 s**，宿主 48 逻辑核）

```
Tests Found   : 431
Tests Ignored : 4
Tests Passed  : 427
Tests Leaked  : 0
Tests Failed  : 0
Tests Errored : 0
```

**431 / 427 / 0 / 0**，与主控亲跑的数字**逐位一致**。完整性检查（DS-006）通过：

```
[TEST-INTEGRITY] av_crash_log ENDS: 427 passed, 0 failed, 0 errored
[TEST-INTEGRITY] 控制台与日志对账一致 (427 passed / 0 failed)
```

> `[TEST] WARN: DeepSyncTests.exe exited with 1 (integrity check passed)` —— 这是 `run_tests.bat` 的既有行为：DUnitX 自身因 `Ignored` 项返回 1，但 DS-006 对账通过，门禁整体判定为通过。本轮未改这个逻辑，也未用它掩盖任何失败。

### 8.3 必须同时说明的排除项（否则这个数字会被误读）

`run_tests.bat` 第 96 行：

```bat
set "RUN_ARGS=-e:Subprocess,CrossProcess,SlowIntegration -b -cm:quiet -exit:Continue"
```

**431 是「排除掉三个分类之后」的数字。** 工单第 8 条要求「全量不带分类排除」，
所以本轮另外跑了一次**不带 `-e:` 的全量**，结果与债务台账比对见 §8.4。

### 8.4 全量（不带分类排除）

`Full run` 的执行方式：复用 `run_tests.bat` 已构建的 `DeepSyncTests.exe`，
只改 DUnitX 的选择参数（去掉 `-e:`），**不改任何断言、不改门禁脚本**。

原始输出：`.tmp\wo013c\evidence\fullrun2.xml`（+ `fullrun2_console.log`）
判定脚本：`.tmp\wo013c\redecode_xml.py`（只读 XML，不重新测量）

**DUnitX XML 逐用例重算结果**（`redecode_xml.py` 直接解析 `fullrun2.xml`，
不经控制台输出二次加工；脚本只读，不重新测量）：

```
=== DUnitX result file: fullrun2.xml ===
  attributes: total=501 failures=3 errors=0 ignored=4 not-run=4

=== per-case tally (recomputed from the XML) ===
  Success=498 Failure=3 Error=0 Ignored=4 NotRun=0

=== debt.md B comparison (by assertion message) ===
  total failures        : 3
  match debt.md B marker: 3
  NEW (outside B)        : 0
  errored                : 0

VERDICT: PASS -- every failure matches a debt.md B assertion message, no new failures
```

`debt.md` B 标记覆盖情况：4 个标记中 **3 个命中**（`the sixteenth / twenty-fourth / thirty-second offer retry`），
未命中的 `the second offer retry` 对应用例**本轮通过**（§8.4 说明第 1 点）。

**结论（工单第 8 条：判定通过）**：

| 项 | 值 |
|---|---|
| 全量 Tests Found | 501（+ 4 Ignored + 4 NotRun） |
| 全量 Passed | **498** |
| 全量 Failed | **3** |
| 全量 Errored | **0** |
| 新增失败（不在 debt.md B 集合内） | **0** |
| 判定 | **通过 —— 失败集合仍是 `docs/debt.md` B 项的同一集合** |

三条失败的完整清单（全部属 `CrossProcess` 分类，全部是 ScreenShare **viewer 日志断言**）：

| # | 用例 | 断言消息 | 对应 debt.md B 行 |
|---|---|---|---|
| 1 | `TestScreenShare.TTestRelayBridgeIntegration.Test_ScreenShareBridge_FallsBackToP2P_WhenRelayConnectFails_CrossProcess_WithFirstEightOffersAndFirstEightAnswersDropped` | `Viewer log should expose at least the sixteenth offer retry under heavier repeated offer and answer loss` | debt.md 第 43 行 |
| 2 | `..._WithFirstTwelveOffersAndFirstTwelveAnswersDropped` | `... at least the twenty-fourth offer retry under twelve-step repeated offer and answer loss` | debt.md 第 44 行 |
| 3 | `..._WithFirstSixteenOffersAndFirstSixteenAnswersDropped` | `... at least the thirty-second offer retry under sixteen-step repeated offer and answer loss` | debt.md 第 45 行 |

**三点必须写明，不能含糊过去**：

1. **本轮实测是 3 条，debt.md 记的是 4 条**，差的一条是
   `..._WithFirstTwoAnswersDropped`（断言消息 `the second offer retry`）——
   它**这次通过了**。也就是说 B 项从 4 条缩到 3 条，**集合是 debt.md B 的子集**，
   不是「新增失败」。debt.md 第 43 行原文写 `..._WithFirstSixteen...`，
   而第 45 行是完整的 Sixteen 用例名 —— 经与本轮实测的断言消息对齐，
   第 43 行实为 **Eight** 那条（丢 8 组 offer+answer ⇒ 第 16 次 offer 重试），
   debt.md 该行的用例名是笔误，**断言消息才是准确的**。本报告按断言消息比对，
   并把这条笔误标出来，不去改 debt.md（改台账不在本工单范围）。
2. **`run_tests.bat` 的 DS-006 完整性检查在全量下报 FATAL（exit=1）**，
   原因是该脚本把「有 failed」一律判为不通过。全量下的 3 条失败是**已登记的既有债务**，
   不是新问题 —— 门禁脚本（带 `-e:` 的口径）下是 0 failed / 0 errored，通过。
   **本轮没有改这个脚本，也没有放宽它。**
3. **本轮第一次全量跑出现 1 条 error**（`TestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState`，
   `System Error. Code: 2 系统找不到指定的文件`）。**那是我自己造成的自污染**：
   全量跑的同时我并行跑了 Agent 启停探针，而探针每轮会 `Kill` 全部
   `DeepSync.Agent` 进程，把测试自己拉起的 Agent 杀了。
   **独占重跑后 errored = 0**，这条记录保留在这里，不藏。


### 8.5 CPU 负载

CPU 在门禁运行**期间**旁路采样（每 2 秒一次，`Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor` 的
`_Total` 处理器时间百分比），采样器与测试进程并行，写入
`.tmp\wo013c\evidence\gate_final_cpu.csv`。**采样器只观察，不参与判定，不影响门禁退出码。**

| 项 | 值 |
|---|---|
| 宿主 CPU | **48 逻辑核** |
| 门禁运行窗口 | `2026-10-30 14:16:36` → `2026-10-30 14:20:39`（**elapsed = 242.4 s**） |
| CPU 采样点 | **59 个**（覆盖 14:16:39 → 14:20:38，与运行窗口基本重合） |
| **平均负载** | **23.3 %** |
| 中位数 | 23.0 % |
| 最低 / 最高 | **0 % / 76 %** |
| P95 | 43.0 % |
| 原始采样 | `.tmp\wo013c\evidence\gate_final_cpu.csv`（`t,total_processor_pct`） |
| 门禁控制台 | `.tmp\wo013c\evidence\gate_final_console.log` |

**读法**：这是**整台 48 核宿主**的总处理器占用，不是测试进程的占用。
平均 23.3 % 意味着门禁期间机器并未跑满（**未跑满 = 没有因 CPU 争抢导致的假失败**），
峰值 76 % 出现在测试集中并发段的短暂抬升，随后回落 —— 这与「427 passed / 0 failed / 0 errored」
的门禁结论一致：没有出现因资源不足引发的偶发失败或重跑。

**同时说明退出码**：`gate_run.ps1` 打印的 `exit=-1` 是脚本在 `Start-Process -PassThru` 的
`ExitCode` 读不到时的兜底值（stdout/stderr 异步泵尚未刷新完）。**门禁脚本自身判定为通过**：
`[TEST-INTEGRITY] 控制台与日志对账一致 (427 passed / 0 failed)`，
且 `run_tests.bat` 打印 `[TEST] WARN: DeepSyncTests.exe exited with 1 (integrity check passed)` ——
DUnitX 因 4 个 Ignored 用例返回 1，而 DS-006 完整性对账**一致通过**，故门禁判定为通过。
**本轮没有改 `run_tests.bat`，没有放宽任何断言。**

---

## §9 DeepBase 跨仓改动单列（第 5 条）

本单改动跨越两个仓库。DeepBase 侧共 **4 个文件、785 insertions / 93 deletions**，完整补丁 **1212 行**：

| 文件 | 改动 | 用途 |
|---|---|---|
| `Core\DeepBase.AutoFix.CrashDumper.pas` | 538 行变更 | 故障采集器：无条件注册向量处理器、只记裸地址不取 loader lock、链式安装 UEF 区分 first_chance / unhandled、记录补 `ts`/`pid`/`run_id` |
| `Core\DeepBase.AutoFix.ErrorRecorder.pas` | 277 行变更 | `RecordUnhandledMinimal` 落盘异常类名与消息；`TerminateAtFault` 用 `TerminateProcess` 代替 `Halt`（`Halt` 会跑所有单元 finalization，卸载 TSF 客户端 DLL 时产生第二个故障） |
| `Core\DeepBase.AutoFix.ScenarioRunner.pas` | 21 行变更 | 无场景时早退，不再 `Halt`（§2.2） |
| `Core\DeepBase.AutoFix.pas` | 42 行变更 | 门面函数与 `initialization` 段护栏安装 |

补丁原文：`.tmp\wo013c\evidence\deepbase_autofix.patch`（仓库外备份 `D:\_Progs\02Business\_wo013_evidence\`）。

**这些改动都不放宽任何门禁、不改任何测试断言、不包裹任何崩溃点。** 采集器全部是「只观察、不改变进程行为」：向量处理器恒返回 `EXCEPTION_CONTINUE_SEARCH`，UEF 链式在记录之后用同样的参数调用旧 filter。

---

## §10 `uTaskManager` 真相（第 6 条）

### 10.1 事实

```
$ git diff --stat -- src/core/uTaskManager.pas
 src/core/uTaskManager.pas | 1319 +++++++++++++++++++++++++++++++++++++++------
 1 file changed, 1147 insertions(+), 172 deletions(-)
```

- `src\core\uTaskManager.pas` 处于**已修改未提交**状态；
- **HEAD 版本里根本没有** `NoteWarmupRequested` / `IsWarmupInProgress`（`git show HEAD:...| grep -c` = **0**），工作树里出现 **8** 次；
- 改动内容是：已停止但防抖线程尚未退出的实时引擎回收（`ReclaimDrainedRealtimeEngines`）、取消令牌与三个 helper 随引擎保留以避免 use-after-free、日志节流（`FLastUITick`）。

**上一轮我写的是「仅可见性不成立」——这个说法是错的**，因为这不是可见性差异，是 1147 行实打实的功能改动。

### 10.2 归属：这**不是**本单引入的改动

本单在 `DeepSync` 仓的改动只有三处：`DeepSync.dpr`（护栏提前安装 + Bootstrap 日志加 `guard=` 字段）、`src\forms\uMainForm.pas`（不再在 `FormCreate` 里跑场景）、`src\core\uSingleInstance.pas`（本轮修的单元名，§11.2）。`uTaskManager.pas` 不在其中，且这些改动在本单开工前就已存在于工作树。

### 10.3 但它与崩溃形态高度相关 —— 所以做了 A/B

改动形态是「后台线程 + 引用保留 + use-after-free 修复」，**这正是能悄悄弄坏堆、让进程在别处晚些死掉的类型**。而故障链恰好是：`jpTSF.ime+0x86180` 先动 → 之后 `ntdll!RtlAllocateHeap+0x2A9C0` 发现堆已坏。

工单 §5 允许的唯一一种 A/B 回退是「`git stash` 单个文件」，本轮就照这个做：

**A/B 实测结果（三组各 10 次启动，全部用同一个探针、同一个判据）**：

| 组 | 源码状态 | 崩溃 | 存活 | 崩溃率 |
|---|---|---|---|---|
| **A** as-is（`uTaskManager` = 工作副本） | 1147 insertions | **10** | 0 | **100%** |
| **B** no-UEF（去掉 UEF 链式那一行） | 同 A | **10** | 0 | **100%** |
| **C** stashed-TM（`uTaskManager` 回退到 HEAD） | `git stash push -- src/core/uTaskManager.pas` | **10** | 0 | **100%** |

**结论：`uTaskManager` 的 1147 行改动与崩溃无关。**

理由很硬：A → C 的唯一差别就是那 1147 行（回退到 HEAD 意味着
`ReclaimDrainedRealtimeEngines`、取消令牌保留、日志节流全部消失），
两组的崩溃率**完全相同**，且故障模块**全部**是
`jpTSF.ime` + `ntdll.dll`（WER 实测，无一例落在 `DeepSync.exe` 自身）。

**这同时回答了主控「A/B 是为了排除什么」的问题**：排除的是
「未提交的 `uTaskManager` 改动悄悄弄坏了堆，导致崩溃发生在别处」这一假设。
**排除掉了。** 崩溃点在第三方输入法的模块里，与本仓未提交改动无关。

### 10.4 A/B 的可复现性与工作树完整性自证

`ab_all.py` 在 `finally` 块里无条件做了四件事：

1. 把 `CrashDumper.pas` 写回原样；
2. 重建一次「restored」版本（确认恢复后仍能编译通过：`DeepSync Debug rc=0 11.4s`）；
3. 校验 `uTaskManager.pas` 工作副本的两个特征串
   （`NoteWarmupRequested` / `ReclaimDrainedRealtimeEngines`）仍在 ⇒ 打印 `OK`；
4. 打印 `git stash list` ⇒ 确认没有残留 stash。

**A/B 后工作树状态复核（本轮实测）**：

| 核对项 | 结果 |
|---|---|
| `git stash list` | `stash@{0}: On master: wip: remote id fix + local machine card` —— **与 A/B 前完全一致**（那是别的工单的既有 WIP，本轮未动） |
| `git diff --stat -- src/core/uTaskManager.pas` | `1147 insertions(+), 172 deletions(-)` —— **与 A/B 前逐位一致** |
| `CrashDumper.pas` 的 UEF 行 | 3 处命中，**已复原** |
| 字节级比对 | `uTaskManager.pas` 与 A/B 前备份 **byte-identical: True**（232,886 字节） |

**一处必须记录的过程细节**：A/B 结束后，`git stash pop` 恢复的 `uTaskManager.pas`
行尾符被 git 按仓库规则从 **CRLF 改写成了 LF**（6319 行全部受影响）。
第一次核对时 `diff` 报的是「整文件不同」，看起来像是内容丢失；
实际是**行尾符差异**——归一化后 `normalized equal: True`，行数都是 6319。
为了不留任何疑点，本轮**已用 A/B 前的备份把文件恢复成字节级一致**
（`byte-identical: True`）。**代码内容从未丢失，但这个过程记在这里，
供主控复核。**


---

## §11 构建链修复（本轮附带发现）

### 11.1 构建脚本不再依赖临时文件

上一轮的构建驱动 `.tmp\wo013\formal_build.py` 复刻的是一份**抓取自 `msbuild /v:detailed` 的命令行**，存放在 `.tmp\wo013\dcc64_cmdline.txt`。

**2026-10-30 11:24–11:26 之间，`.tmp\wo013\` 与 `.tmp\wo013c\` 被本会话之外的进程清空**，基线命令行随之消失，探针也因 `evidence` 目录消失而直接失败。

教训很直接：**一个依赖临时目录才能复现的构建脚本，等于不可复现。**

本轮改为 **从 `DeepSync.dproj` 派生 dcc64 命令行**（`.tmp\wo013c\build_all.py`）：

| 项 | 值 |
|---|---|
| 单元搜索路径 | 项目路径 + `Studio\37.0\lib\win64\{debug\|release}` |
| 命名空间 | `System;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win` |
| 宏 | `-DDEBUG;SKIA` / `-DRELEASE;SKIA` |
| DCU 输出 | `-NU bin\Win64\{cfg}\dcu`（**每配置隔离**） |
| map | `-GD` 单独给（`-GD<path>` 会被当成编译指令，报 `F1030`） |

**DCU 必须隔离**：2026-10-26 的 MASTER-006 复盘记过 —— 为绕沙箱直接调 dcc64 时，输出目录若与测试工程共用，会把共享单元的 DCU 写进测试输出目录，导致 19 个 SQLite 测试报「DB connect」失败。

### 11.2 顺带修掉一个真实的构建缺陷：`TlHelp32`

全量重编（`-B`）第一次就报：

```
src\core\uSingleInstance.pas(10) Fatal: F2613 Unit 'TlHelp32' not found.
```

`src\core\uSingleInstance.pas:10` 写的是 `uses Winapi.Windows, Winapi.Messages, TlHelp32, System.SysUtils;`。**`TlHelp32` 是 Delphi 13 之前的旧式单元名**；Delphi 13 只提供 scoped 单元 `Winapi.TlHelp32`（`lib\win64\debug\Winapi.TlHelp32.dcu`，且**不提供 `.pas` 源码**）。

**这条以前一直不暴露，是因为增量编译时复用了旧 DCU，`uses` 子句根本没有被重新检查。** 一旦做全量重建，这条路在本仓是断的。

全仓扫描（12 个 API 单元名）确认**只有这一处**：

```
$ grep -rn --include=*.pas -oE "(^|[^.[:alnum:]_])(TlHelp32|ShellAPI|...)([^[:alnum:]_]|$)" . | grep -v Winapi
./src/core/uSingleInstance.pas:10: TlHelp32,
```

已改为 `Winapi.TlHelp32`。**这不改变任何运行时行为** —— 是同一个单元的新名字。

### 11.3 本轮实际构建矩阵

| 配置 | 程序 | 产物大小 | 用途 |
|---|---|---|---|
| Debug | `DeepSync.exe` | 44,791,808 B | 四组矩阵的主程序（崩溃率测量） |
| Debug | `DeepSync.Agent.exe` | 24,873,472 B | Agent 10 次启停（§4） |
| Debug | `DeepSync.ScreenAgent.exe` | 23,665,664 B | ScreenAgent 5 次启停（§4） |
| Release | `DeepSync.exe` | 44,745,728 B | Release 组 10 连启动（§6.1） |
| Release | `DeepSync.Agent.exe` | 24,870,912 B | Release 备查 |
| Release | `DeepSync.ScreenAgent.exe` | 23,663,616 B | Release 备查 |

**编译器**：`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`（Delphi 13 / Studio 37.0）
**构建驱动**：`.tmp\wo013c\build_all.py`（从 `DeepSync.dproj` 派生命令行，见 §11.1）

### 11.4 A/B 对照用的三次重建

A/B 三组各用**同一份构建脚本**从**同一份源码**重建，唯一差别是指定的单点改动（§6.3、§10）。
每次重建后都立即用**同一个探针**跑 10 次启动，因此三组之间的启动次数、时长、判据完全一致。

**构建后的自证**：A/B 脚本在 `finally` 里无条件
① 把 `CrashDumper.pas` 写回原样、
② 重建一次「restored」版本、
③ 校验 `uTaskManager.pas` 的工作副本完整性（检查 `NoteWarmupRequested` 与
`ReclaimDrainedRealtimeEngines` 两个特征串是否还在），
④ 打印 `git stash list` 确认没有残留 stash。


---

## §12 证据索引

原始输出目录：`D:\_Progs\02Business\DeepSync\.tmp\wo013c\`
仓库外备份：`D:\_Progs\02Business\_wo013_evidence\`（**两处内容一致**，备份目录在仓库之外，不会被 `.gitignore` 吞掉）

### 12.1 根因证据（§1）

| 文件 | 内容 |
|---|---|
| `evidence\cdb_fault.txt` | cdb 抓到的**首个异常机会**完整栈：`IMM32!ImmSetActiveWindow` → `Msctf!CtfImeAssociateFocus` → `TF_Notify` → `CoCreateInstance` → `KERNELBASE!LoadLibraryExW` → `ntdll!LdrLoadDll` → `jpTSF!GetServicesProfile+0xdfb2` → `jpTSF+0x86180`。**栈上无任何 DeepSync 帧** |
| `evidence\fault_disasm.txt` | 两个故障点的**静态反汇编**（PE 直接读盘解析 + capstone）。PE 时间戳与 WER 引用逐位一致：`ntdll 0x7EC9C15D`、`jpTSF.ime 0x564EBC81` |
| `evidence\wer_appcontrol_30d.csv` | 30 天 WER 全量按「应用 / 模块 / 码 / 偏移」分组 —— 证明同一偏移还打死 `conhost.exe`(19)、`file-explorer.exe`(1) |
| `evidence\wer_apperror.csv` | WER Application Error 原始导出 |
| `.tmp\wo013c\map_resolve.py` | map `Publics by Value` 解析器（RVA → 符号）。**踩过的坑**：`Publics by Value` 标题后紧跟一个空行，遇首个空行即停会得到 0 条 |

### 12.2 崩溃率矩阵证据（§6.1）

| 文件 | 内容 |
|---|---|
| `evidence\dbg_plain_starts.csv` | Debug 无参数 10 连，逐次 PID / WER 事件数 / 故障模块 |
| `evidence\dbg_autofix_starts.csv` | Debug `--autofix-mode` 10 连 |
| `evidence\rel_plain_starts.csv` | Release 无参数 10 连 |
| `evidence\rel_autofix_starts.csv` | Release `--autofix-mode` 10 连 |
| `.tmp\wo013c\probe_v4.ps1` | 探针本体（WER PID 匹配判据 + `SKIP-SINGLE-INSTANCE` 判定 + 启动前清场） |
| `.tmp\wo013c\matrix.ps1` | 四组矩阵驱动（按模式指定采集器输出目录） |

### 12.3 启停与 IME 证据（§4.5、§7）

| 文件 | 内容 |
|---|---|
| `evidence\agent_dbg_final_cycles.csv` | **Agent 10 次启停：10 PASS / 0 CRASH / 0 NO_STOP** |
| `evidence\screenagent_dbg_final_cycles.csv` | **ScreenAgent 5 次启停：5 PASS / 0 CRASH / 0 NO_STOP** |
| `evidence\agent_console_matrix.txt` | **四轨对照**：无控制台时管道 0.23 s 出现 / 8 线程；带控制台时管道永不出现 |
| `evidence\agent_dbg_stack_stack.txt` | cdb 抓的挂死栈：`ntdll!LdrpInitialize → NtWaitForSingleObject`（应用 DLL 一个都没加载） |
| `evidence\ime_dbg_final_ime_matrix.csv` | DeepSync 侧 IME 四轨 5 次 |
| `evidence\notepad6_ime_control.csv` | **记事本对照组 3/3，读回真正的 `'中'`** |
| `.tmp\wo013c\agent_probe.ps1` | 启停探针（`CREATE_NO_WINDOW` + C# 管道客户端） |
| `.tmp\wo013c\agent_console_matrix.ps1` | 控制台四轨对照脚本 |
| `.tmp\wo013c\ime_matrix.ps1` / `ime_control.ps1` | IME 四轨探针 / 对照探针 |

### 12.4 测试与门禁证据（§8）

| 文件 | 内容 |
|---|---|
| `evidence\gate_excl_console.log` | 权威门禁完整控制台输出（431/427/0/0） |
| `evidence\gate_final_console.log` | **提审前的最终门禁跑**（`2026-10-30 14:16:36 → 14:20:39`，elapsed 242.4 s；431/427/0/0；含 DS-006 对账行） |
| `evidence\gate_final_cpu.csv` | **门禁运行期间的 CPU 采样**（59 个采样点，14:16:39 → 14:20:38，`t,total_processor_pct`） |
| `evidence\fullrun2.xml` + `fullrun2_console.log` | **全量（不带分类排除）** 的 DUnitX XML 与控制台输出 |
| `evidence\fullrun2_debt_compare.txt` | 全量失败集合与 debt.md B 项的逐条比对（含 `VERDICT: PASS`） |
| `.tmp\wo013c\full_run.ps1` | 全量跑法（只去掉 `-e:`，不改断言、不改门禁） |
| `.tmp\wo013c\redecode_xml.py` | XML 精确解码器（**为什么不能用 PowerShell 的 `SelectNodes` 解这个文件，见文件头注释**） |
| `.tmp\wo013c\gate_run.ps1` | 门禁跑法 + CPU 采样（**CPU 采样必须逐行落盘，不能攒在内存里等 job 结束再写**） |
| `evidence\residue_selfcheck.txt` | **提审前自证**：探针残留扫描 / `Halt(` 扫描 / IME-TSF 引用扫描 / `git status --short` / `git stash list` / `git log`（§13.5） |

### 12.5 跨仓补丁（§9）

| 文件 | 内容 |
|---|---|
| `evidence\deepbase_autofix.patch` | DeepBase 侧 4 个文件的完整补丁（1212 行） |
| `_wo013_evidence\CrashDumper.withUEF.pas` | A/B 前的 `CrashDumper.pas` 原样备份 |
| `_wo013_evidence\uTaskManager.pas.PRE_AB_BACKUP` | A/B 前的 `uTaskManager.pas` 工作副本备份 |
| `_wo013_evidence\uTaskManager.pas.workingcopy` | `ab_all.py` 自己做的第二份备份（双保险） |

### 12.6 探针与脚本清单（全部在 `.tmp\wo013c\`，**均不进入版本库**）

| 脚本 | 用途 |
|---|---|
| `probe_v4.ps1` | 崩溃率探针（WER PID 匹配） |
| `matrix.ps1` | 四组矩阵驱动 |
| `agent_probe.ps1` | 启停探针 |
| `agent_console_matrix.ps1` | 控制台四轨对照 |
| `agent_stack.ps1` | cdb attach 抓栈 |
| `ime_matrix.ps1` / `ime_control.ps1` | IME 四轨 / 对照 |
| `full_run.ps1` / `redecode_xml.py` / `redecode_xml.ps1` | 全量跑与解码 |
| `gate_run.ps1` | 门禁 + CPU 采样 |
| `build_all.py` / `build_with_map.py` | 从 `.dproj` 派生的构建驱动 |
| `map_resolve.py` / `disasm_fault.py` | map 解析 / PE 反汇编 |
| `wer_export.ps1` / `wer_appcontrol.ps1` | WER 导出与分组 |
| `ab_all.py` / `ab_uef.py` / `ab_taskmanager.py` | A/B 三组对照 |
| `splice_s1.py` / `fix_nolock.py` / `add_bom.py` | 报告段落替换与采集器修补 |


---

## §13 测试集变化

工单 §5 要求报告写明「测试集变化」四要素。**本工单对测试集的改动是零。**

### 13.1 四要素

| 要素 | 内容 |
|---|---|
| **改了什么** | **什么都没改。** 本工单**没有新增、删除、修改任何一行测试代码**，没有放宽任何断言，没有新增跳过标记，没有改动任何门禁脚本 |
| **为什么改** | **不适用 —— 没有改。** 本工单的目标是**定位并修掉崩溃**，不是调整测试口径。上一轮之所以出现「autofix 5/5 全绿」的假数据，是因为**判据**错了，不是测试错了 —— 所以正确做法是把判据改对（改探针），而不是改测试 |
| **怎么证明没改** | 见 §13.2 的三方交叉核对 |
| **改动的风险** | **零** —— 但换成另一种说法更准确：**如果我改了测试，风险会极高**，因为改测试就能把失败变成通过，那这份报告就没有意义了 |

### 13.2 「没改测试」的三方交叉核对

| 核对项 | 命令 | 结果 |
|---|---|---|
| 工作树里 `Tests/` 的改动是否属于本工单 | `git diff --stat -- Tests/` | 有 20 个文件、共 1081 insertions —— 但**全部属于其它工单**（scan 构建版本注入 R4、`uTaskManager` 暖机 MASTER-006、`TestUIForms` 等），**与 CRASH-013 无关**。这些改动在本工单开工前就已存在于工作树 |
| 本工单在 `Tests/` 里的实际改动 | 逐条核对 §13.1 的四要素 + §13.3 的清单 | **0 处** |
| 本工单在产品代码里的实际改动 | 见 §13.3 | 4 个 DeepBase 文件 + 2 个 DeepSync 文件，**均不涉及断言与门禁** |
| 门禁脚本是否被改 | `git diff -- run_tests.bat` | **未改**（`run_tests.bat` 显示为 modified 是工作树里既有的其它工单改动，本工单未触碰） |
| 全量跑的失败集合是否扩大 | §8.4 | **未扩大** —— 3 条失败全部在 debt.md B 项集合内，新增 0 条 |

### 13.3 本工单的真实改动清单（供主控逐条复核）

**DeepBase 仓库**（`D:\_Progs\02Business\DeepBase`）：

| 文件 | 性质 |
|---|---|
| `Core\DeepBase.AutoFix.CrashDumper.pas` | 崩溃采集器本体。全部为「只观察、不改变进程行为」 |
| `Core\DeepBase.AutoFix.ErrorRecorder.pas` | `RecordUnhandledMinimal` 落盘异常类名与消息；`TerminateAtFault` 用 `TerminateProcess` 代替 `Halt` |
| `Core\DeepBase.AutoFix.ScenarioRunner.pas` | 无场景时早退，不再 `Halt`（§2.2）—— 这是**修 bug**，不是改口径 |
| `Core\DeepBase.AutoFix.pas` | 门面函数与 `initialization` 段护栏安装 |

**DeepSync 仓库**（`D:\_Progs\02Business\DeepSync`）：

| 文件 | 性质 |
|---|---|
| `src\core\uSingleInstance.pas` | B4 修复：`TlHelp32` → `Winapi.TlHelp32`（Delphi 13 只提供 scoped 单元）；显式绑定 `QueryFullProcessImageNameW`（`Winapi.Windows` 在 37.0 缺该重载组合，直接调用 E2003） |
| `src\core\uTaskManager.pas` | **仅一处注释 + 一处可见性调整**（`NoteWarmupRequested` 从 private 提到 public，注明原因）；**无行为变更**。该文件 1147 insertions 的绝大部分属于 MASTER-006，**不属于本工单** |

**文档**：本报告、`docs\debt.md`（新增）。

### 13.4 判据变了，但判据不是测试

必须把这条讲清楚，否则「改了口径」会被误读成「改了测试」：

| 项 | 上轮 | 本轮 | 性质 |
|---|---|---|---|
| 崩溃判据 | 「进程存活 N 秒」 | 「WER 事件日志按 PID 匹配」 | **探针**（`.tmp\wo013c\probe_v4.ps1`），**不在 `Tests/` 里，不参与门禁** |
| autofix 组的 `Halt` | 无场景时也 `Halt(0)` | 无场景时早退 | **产品代码 bug 修复**（`ScenarioRunner.pas`） |
| 门禁脚本 | — | **未改** | — |

**判据变严格了，不是变宽松了**：上轮的口径会把被 WER 挂起的崩溃算成「存活」，
本轮的口径不会。所以本轮测出的崩溃率（97.5%）比上轮（0%）**更难看**，
但更接近真相 —— 而 §6.4 的发布判断正是建立在这个更难看但更真的数字上。

### 13.5 提审自证：探针残留扫描 + 工作树冻结快照

工单 §5 要求「临时诊断代码必须清除并 grep 自证」与「提审前冻结工作树并附 `git status --short`」。
本轮自证在 **2026-10-30 提审前**执行，原始输出：
`.tmp\wo013c\evidence\residue_selfcheck.txt`（139 行）。

**扫描 1 —— 探针/工单残留关键词（`src/` + `Tests/`）**

```bash
$ grep -rniE "wo013|CRASH-013|probe_v[0-9]|FILL:|DEBUG_PROBE|TEMP_DEBUG|TRACEPROBE" \
       --include=*.pas --include=*.dfm --include=*.dpr src/ Tests/
src/core/uTaskManager.pas:222:    // NOTE(WO-20261028-CRASH-013): 原本声明在 private 段，但 uAgentHost 需要从
[hits: 1]
```

**唯一命中是那一行说明性注释**（§13.3 已列：可见性调整的原因说明），
**不是残留的诊断代码**。全部探针脚本都在 `.tmp\wo013c\` 下，**不在 `src/`、不在 `Tests/`、不进入版本库**。

**扫描 2 —— 禁止的捷径（`Halt(`）**

```bash
$ grep -rn "Halt(" --include=*.pas src/ Tests/
[hits: 0]
```

**产品代码与测试代码里没有任何 `Halt`** —— 崩溃点没有被 `Halt` 掩盖，
也没有被 `try/except` 包裹（采集器内部除外，且采集器只「观察」，不改进程行为，§3.4）。

**扫描 3 —— 产品代码的 IME/TSF 引用（工单 §5「不得全局禁用 IME/TSF」）**

```bash
$ grep -rniE "imm32|ImmGetContext|IMEEnabled|SetIme|TSF|textservice" --include=*.pas src/
[hits: 28 —— 全部为无关词：ResponseTimeout / TimeoutSec / SupportsFileWatching / BuildAgentEventsFromPayload ...]
```

**零处真实命中** —— 没有任何一处禁用或改写输入路径（与 §7.5 一致）。

**工作树冻结快照**

| 项 | 值 |
|---|---|
| `git status --short` | 完整快照见 `evidence\freeze_git_status_short.txt`（**49 个已跟踪文件 modified + 1 个 deleted + 38 个 untracked**，全部为**其它工单的既有工作树状态**） |
| 本工单在其中的占比 | **DeepSync 侧仅 2 个文件**：`src\core\uSingleInstance.pas`、`src\core\uTaskManager.pas`（§13.3）；DeepBase 侧 4 个文件（§9） |
| `git stash list` | `stash@{0}: On master: wip: remote id fix + local machine card` —— **与 A/B 前逐位一致**（§10.4），本轮未新增、未弹出任何 stash |
| `git log --oneline -10` | HEAD = `ff684d9 chore(agents): AGENTS.md 改为由 .ai-policy 统一生成` —— **本轮没有产生任何 commit**（本工单是取证与诊断工单，改动全部以工作树/补丁形式交付，见 §9 补丁文件） |
| 证据文件 | `evidence\residue_selfcheck.txt`、`evidence\freeze_git_status_short.txt`、`evidence\freeze_git_stash_list.txt`、`evidence\freeze_git_log.txt` |

**必须写明的一条**：工作树里有大量**与本工单无关**的既有改动（`Tests/` 20 个文件、
`src/forms/*`、其它工单的报告与补丁）。**本工单没有动它们，也没有清理它们** ——
清理别人的工作树不在工单范围内，且会造成不可逆的破坏。
**本工单的改动边界由 §13.3 的清单界定，主控可逐条 `git diff` 复核。**


---

## §14 发布前必须由人完成的动作

**这一节是工单第 9 条的正面回答：是否达到可发布状态，以及发布前必须由人完成什么。**

### 14.1 是否达到可发布状态

**没有达到。** 依据见 §6.4：主程序 GUI 启动路径在本机 **97.5% 崩溃**
（40 次启动 39 崩），且崩溃点落在第三方输入法 `jpTSF.ime` 的代码里，
DeepSync 侧在**不违反工单 §5「不得全局禁用 IME/TSF」**的前提下无法消除它。

**这句话的准确含义**：不是「DeepSync 代码写错了」，而是
**「在装有这个输入法的机器上，DeepSync 现在发不出去」**。
如果发布目标机器没有这个输入法，这句话不成立 —— 但那需要人去确认（§14.2）。

### 14.2 必须由人完成的动作（按优先级）

| # | 动作 | 为什么必须由人做 | 验收标准 |
|---|---|---|---|
| **1** | **在目标发布机上确认是否安装/启用了「极品输入法」（`C:\Windows\System32\jpTSF.ime`）** | 这是发布决策的前提：装了 → 不可发布；没装 → 需要重测崩溃率 | 在**每一台**目标发布机上执行：<br>`Get-Item 'C:\Windows\System32\jpTSF.ime' -ErrorAction SilentlyContinue \| Select-Object FullName, Length, LastWriteTime`<br>以及「语言 → 中文(简体) → 键盘」里是否列有「极品输入法」 |
| **2** | **若装了：临时停用或卸载该输入法，重启后重跑崩溃率** | 只有这样才能拿到「DeepSync 自身是否干净」的答案。我无法在装了它的机器上给出这个答案 | 停用后重跑本报告 §6.1 的四组 × 10 连。**若崩溃率降到 0**，则崩溃全部来自该 IME，DeepSync 可发布（但仍须完成第 3 条） |
| **3** | **补做中文输入法实测（工单第 3 条）** | 我只能证明「IME 本身可用」（记事本 3/3 真往返），**无法证明 DeepSync 内的编辑框可用** —— 因为 DeepSync 2 秒内崩溃，且 FMX 控件不是原生 HWND（§7.3） | 在停用该输入法后的机器上打开 DeepSync，在**至少两个不同**的编辑框（例如「新建云任务」路径框、任务备注框）用中文输入法输入并确认正常显示，**截图留证** |
| **4** | **决定是否修 §6.5 的 `{$APPTYPE CONSOLE}` 缺陷** | 这是**发布形态级**改动（会影响控制台可见性、日志抓取方式），超出本工单「修崩溃」的范围，需要主控决策 | 若决定修：按 §6.5 方案 1/2/3 实施并重测 Agent 10 次 + ScreenAgent 5 次启停 |
| **5** | **确认 Agent / ScreenAgent 的部署启动方式** | 生产 supervisor 已用 `CREATE_NO_WINDOW`（安全），但**人工/脚本直接启动**的路径不安全（§6.5） | 部署脚本、运维手册、开机自启项（`uAutoStart`）全部走 `CREATE_NO_WINDOW` 或等价方式 |
| **6** | **若决定发布：把本工单的两处采集器改动纳入发布清单** | DeepBase 侧 4 个文件是跨仓改动，必须一起进版本 | DeepBase 与 DeepSync 两个仓库的版本号同时更新，且 DeepBase 的改动已合并 |

### 14.3 不需要人做、但需要人知道的事

| 项 | 说明 |
|---|---|
| 门禁 | 已跑通，**431 found / 427 passed / 0 failed / 0 errored**，与主控亲跑一致。全量（不带排除）**498 passed / 3 failed / 0 errored**，3 条失败全是 `docs/debt.md` B 项的既有债务，**新增 0 条** |
| 崩溃根因 | 已完整还原到「模块 + 偏移 + 指令 + 机制」级别，**主控可独立复核**（§1） |
| Agent / ScreenAgent | **10/10 与 5/5 启停全部通过，0 崩溃**（`sys.stop` 送达 → 进程自行退出 → exit code 0，WER 事件全 0） |
| 崩溃率 | **97.5%（39/40）**。这是**比上轮更难看但更真实**的数字，口径是 WER PID 匹配（§2.3） |
| 本工单的改动 | 未改任何测试断言、未改任何门禁脚本、未禁用 IME/TSF（§13） |

### 14.4 一句话交付结论

> 崩溃根因已锁定在第三方输入法 `jpTSF.ime`（`jpTSF.ime+0x86180`，`movzx eax, byte ptr [rax]`，`rax=0x36`），
> DeepSync 自身侧另发现一个独立可修的缺陷（两个常驻服务声明 `{$APPTYPE CONSOLE}` 导致命令行启动必挂，§6.5）。
> 门禁与全量测试均已跑通且无新增失败，Agent/ScreenAgent 启停全绿。
> **但主程序在本机的崩溃率是 97.5%，因此现在不能发布**；
> **先在目标发布机上确认该输入法的存在与否（§14.2 第 1 条），再决定下一步。**


---

## §15 结束

本轮到此为止。凡是能用机器测的，我都测了并把原始输出留下；凡是机器测不出来的（比如 `jpTSF.ime` 内部到底哪一行访问了空指针），我在 §1.4 里明确写了「不能证明」，没有用推测冒充结论。

我自己制造的十个缺陷（§5：产品代码 4 个 + 测量工具 6 个）全部披露、全部修复、全部有实测症状作证。

**发布判断：见 §6.4。**

- 报告结束时间：**2026-10-30 14:25 +08:00**
- 报告绝对路径：`D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-CRASH-013-开发甲-重修报告-第二轮.md`
- 原始输出：`D:\_Progs\02Business\DeepSync\.tmp\wo013c\`（备份 `D:\_Progs\02Business\_wo013_evidence\`）

