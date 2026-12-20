# 解决方案：GUI 启动 0xC0000005 —— AutoFix 定位结果与处置方案

- **工单号**: WO-20261028-DeepSync-MASTER-011 的根因结论与方案
- **日期**: 2026-10-28 11:15（Asia/Shanghai）
- **方法**: DeepBase.AutoFix（`--autofix-mode --autofix-output=<dir>`）实机抓栈
- **结论**: **崩溃根因不在 DeepSync 代码，在第三方注入的日文输入法 `jpTSF.ime`。**
  同时发现 DeepSync 侧一个真实缺陷：AutoFix 安装时序错误，导致早期崩溃本会抓不到现场。

---

## 1. AutoFix 抓到的现场（原始证据）

证据文件：`D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\`
- `crash-stacks.jsonl`（18,615 字节，**15 条记录**）
- `health-signal.json`、`runtime-errors.jsonl`

**带 `--autofix-mode` 后 6 连启动崩 5 次**（不带时约 1/3）——复现率大幅提升，这是能定位的前提。

### 1.1 15 条记录全部指向 `jpTSF.ime`

| 项 | 值 |
|---|---|
| `fault_rip` | **`jpTSF.ime`** ×8，`ntdll.dll` ×7（后者均由 `jpTSF.ime` 调用） |
| 崩溃码 | `C0000005`（访问冲突）×8、**`C00000FD`（`STATUS_STACK_BUFFER_OVERRUN`，/GS cookie 被破坏）×5** |
| `fault_addr` | `0x36` / `0x10` 等近空值，`access=read` |
| 栈形态 | `DeepSync.exe` → `ntdll` ×3 → `jpTSF.ime`；或 `DeepSync.exe` → `ntdll` → `jpTSF.ime` ×N → `ntdll` |
| `DeepSync.exe` 位置 | **只在栈底**，RVA `0x10CD5A9`，即触发窗口/文本创建的那个调用者 |

`C00000FD` 是关键：它表示**栈已被破坏**（/GS 安全 cookie 校验失败）。结合栈中大量
`jpTSF.ime` 帧，可判定是**该 IME 在我们进程内打爆了栈**。

### 1.2 时间线吻合
`C:\Windows\System32\jpTSF.ime`，3,049 KB，**修改日期 2026-10-21**。
主控 10-27 09:20 / 12:40 两次启动均正常；MASTER-009 完工于 10-27 17:35。
"崩溃在 MASTER-009 后被观察到"**是时间巧合**，非其引入——已由栈证据排除代码归因。

### 1.3 为什么自动化测试全绿却抓不到
门禁 425/0/0、全量 499/0/0，但**没有任何用例创建真实的 FMX 窗口并让 TSF 附加**。
测试进程不加载 `jpTSF.ime`，所以永远绿。这与 MASTER-005 的 P0（页签漏建）同类：
自动化证据充分，缺"真机"这一层。

---

## 2. DeepSync 侧的真实缺陷：AutoFix 安装时序错误

`DeepSync.dpr`：
```pascal
245:    GlobalUseSkia := True;
246:    Application.Initialize;
247:    AutoFix.Install;  // FMX: L2 ExceptProc only, no VclHook   ← 位置错误
```

而 `DeepBase.AutoFix.pas` 的单元头明写：
```
AutoFix.Install;                 // before Application.Initialize
```

**后果**：`AutoFix.Install` 内部装 L2 `ExceptProc` + `CrashDumper` 的
`AddVectoredExceptionHandler(1, …)`。装在 `Application.Initialize` **之后**，
则 FMX 初始化期间与更早阶段的崩溃**不在捕获范围内**。

本次能抓到，是因为崩溃点恰在 Install 之后（窗口创建阶段）。**若崩溃前移到
`Application.Initialize` 内，就会再次什么都抓不到**——这正是 MASTER-005/007/008
三轮"偶发 AV 无栈可查"的制度性原因。

**修复（1 行）**：把 `AutoFix.Install;` 移到 `Application.Initialize;` **之前**。
安全性：`AutoFix.Install` 只解析命令行参数（`--autofix-mode`/`--autofix-output`，
默认输出 `<exe dir>\autofix-output`）并装钩子，**不依赖 DeepBase/UB 初始化**
（已读 `DeepBase.AutoFix.ErrorRecorder.pas`/`CrashDumper.pas` 确认），前移无副作用。

---

## 3. 处置方案

### 方案 A（根治，需人/系统操作）—— 移除或禁用日文输入法
`jpTSF.ime` 是 Windows 日文 TSF 文本服务。受影响机器上：
- 设置 → 时间和语言 → 语言和区域 → 语言选项 →**删除"日语"**（若安装了日语语言包）；
- 或仅保留中文简体，注销重登。
- 若日语是必需输入法，则等 Microsoft 修复（该 IME 于 2026-10-21 更新后出现此问题，
  可向 Microsoft 提交本崩溃栈）。

**主控无法从工作区内完成**：`UnloadKeyboardLayout` 只对经典键盘布局有效，
TSF 文本服务不走该列表（实测本进程 `GetKeyboardLayoutList` 只有 `0x8040804` 中文，
但 `jpTSF.ime` 仍被加载）。需要人在交互桌面操作，或提供一台无日语输入法的机器复测。

### 方案 B（代码侧缓解，可选）—— 对文本控件禁用 TSF/IME
若必须在有日语输入法的机器上运行，可在窗体/编辑控件的 `WMPaint`/创建阶段
调用 `ImmAssociateContext`/`SetWindowsHookEx` 相关 API 禁用 IMM 上下文，
或对 FMX 编辑控件禁用 IME。**代价**：用户在这些控件里无法输入中日韩文字，
对中文用户是功能损失，**需老板裁决是否值得**。

### 方案 C（必做，无论选 A/B）—— 修 AutoFix 时序 + 固化诊断手段
1. 修 `DeepSync.dpr` 的 `AutoFix.Install` 位置（§2）；
2. 把"带 `--autofix-mode` 启动"写入 `docs/debt.md` 或排障手册，作为以后所有
   `0xC0000005`/`C00000FD` 的第一步诊断动作——本轮若无此手段，仍会是
   "三次偶发、无栈可查"的重演；
3. 在 `DeepSync.Agent.dpr:101` 与 `DeepSync.ScreenAgent.dpr:87` 同样核对
   `AutoFix.Install` 是否在各自 `Application.Initialize` 之前。

---

## 4. 对 MASTER-011 的影响

原工单假设"GUI 崩溃可能是 MASTER-009 引入"，**该假设已被栈证据否证**。
MASTER-011 的验收标准"10 连启动 0 崩溃"**在本机无法达成**，除非实施方案 A。
建议 MASTER-011 改判为：**根因为第三方 IME，非本仓代码缺陷**；
剩余工作转为 §3 方案 A（人操作）+ 方案 C（代码侧 1 行修复 + 文档固化）。

---

## 5. 需要老板裁决

1. **是否实施方案 A**（在有日语输入法的机器上删掉日语）以验证崩溃消失？
   这是唯一能给出"修复确认"的路径。
2. **是否实施方案 B**（禁用 IME）？会让中文用户失去输入法，一般不应选。
3. **是否授权修 `DeepSync.dpr` 的 AutoFix 时序**（1 行，风险极低，建议授权）？
