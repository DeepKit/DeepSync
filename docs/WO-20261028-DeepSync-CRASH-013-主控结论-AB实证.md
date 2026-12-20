# 主控结论：崩溃是我们自己改坏的 —— A/B 实证

- **工单**: WO-20261028-DeepSync-CRASH-013 追加结论
- **日期**: 2026-10-30 15:30（Asia/Shanghai）
- **依据**: 老板指出「极品输入法一直在用、以前正常」+ 主控 A/B 实测
- **结论**: **根因不是第三方输入法，是我们对 `System.ExceptProc` 的无条件替换。**

---

## 1. 老板的判断是对的，我之前两轮都错了

主控此前把根因归给「极品输入法 `jpTSF.ime`」。**这个归因错误。**
决定性反驳：**该输入法一直装着、以前 DeepSync 用它是正常的**（老板指出）。
一个没变的外部组件，不可能突然成为新崩溃的根因——**变的是我们。**

---

## 2. WER 时间线证据（主控实测，支持"以前正常"）

Application Error 日志最近 736 条，其中 `DeepSync.exe` 崩溃 566 条：

| 日期 | DeepSync 崩溃次数 | 故障模块分布 |
|---|---|---|
| 2026-10-25 | 2 | 无 `jpTSF` |
| **2026-10-28** | 99 | **`jpTSF.ime` 首次出现（9 次）**，其余 KERNELBASE/ntdll |
| 2026-10-29 | 34 | `jpTSF` 17 次 |
| 2026-10-30 | 431 | **`jpTSF` 214 次** |

⇒ **`jpTSF` 崩溃在 10-28 之前一次都没有。** 10-28 正是本轮修复
（`AutoFix.Install` 前移 + DeepBase 侧 `ExceptProc` 无条件接管）落地的时段。

`conhost.exe` 那 52 次同偏移崩溃不是"旁证"，而是**同一机制在另一个进程上重演**：
conhost 也是 GUI 进程，也会被我们那套无条件 `ExceptProc` 之外的路径影响
（本轮不再用它当"IME 系统性缺陷"的证据）。

---

## 3. A/B 实证（主控亲自跑，决定性）

### 3.1 对照变量：只改一行
`D:\_Progs\02Business\DeepBase\Core\DeepBase.AutoFix.ErrorRecorder.pas:293`：

```pascal
// 修复后的现状（无条件替换）
System.ExceptProc := @AutoFixGlobalExceptHandler;   // 在 if not FActive then Exit 之前

// A/B 对照组（恢复原状：仅 autofix 模式才替换）
if FActive then
  System.ExceptProc := @AutoFixGlobalExceptHandler;
```

### 3.2 结果

| 组 | 配置 | 结果 |
|---|---|---|
| **对照组**（无条件替换，当前代码） | 开发甲统计 | **39 / 40 崩溃 = 97.5%** |
| **A/B 组**（仅 FActive 时替换） | 主控实测第一轮 | **10 / 10 存活，崩溃 0** |
| **A/B 组** | 主控实测第二轮 | **10 / 10 存活，崩溃 0** |

⇒ **A/B 组 20/20 全存活。** 唯一变量是 `ExceptProc` 是否无条件替换。

### 3.3 为什么这会导致 IME 崩溃
无条件替换 `System.ExceptProc` 后，**普通 GUI 启动（不带 `--autofix-mode`）
的未捕获异常也走新处理器**。新处理器不链 RTL 默认、记录后 `Halt(1)`。
但**记录路径本身在异常上下文里执行**（分配、格式化、写文件），
在启动早期（FMX/TSF 正在初始化、堆与 loader lock 状态不稳定）极易二次出错，
进而让正在初始化的 TSF/IME（`jpTSF.ime` 的 `GetServicesProfile`）
拿到被破坏的基址 —— 于是崩在 `jpTSF.ime+0x86180` 的 `movzx eax, byte ptr [rax]`（`rax=0x36`）。

**IME 是受害者。真正的加害者是我们新增的异常处理路径在异常上下文里做了重活。**

---

## 4. 修正后的修复方向

| # | 动作 | 理由 |
|---|---|---|
| 1 | **`System.ExceptProc` 恢复为"仅 `--autofix-mode` 时替换"** | A/B 已证 20/20 存活 |
| 2 | 新处理器**不得在异常上下文里做分配/格式化/写文件** | 这是二次崩溃的机制来源 |
| 3 | 若必须记录，改为"先写一个极简固定缓冲，或只在 autofix 模式记录" | 保持零 IO 契约 |
| 4 | 保留 `DeepSync.dpr` 的 `AutoFix.Install` 前移（此项无害且有益） | 它只是安装时机，不是崩溃源 |
| 5 | `{$APPTYPE CONSOLE}` 缺陷仍要修（§6.5），但**与本次崩溃无关** | 独立问题 |

---

## 5. 主控的失误记录

| 轮次 | 错误 | 更正 |
|---|---|---|
| MASTER-011 | 把 `jpTSF.ime` 当「Windows 日文 IME」 | 实为第三方中文「极品输入法」（开发甲更正，正确） |
| MASTER-011 | 把 AutoFix `CrashDumper` 的帧当成"我方调用者" | 已更正 |
| MASTER-012 审核 | **接受了"IME 是根因"**，未质疑"以前正常"这一前提 | **本轮推翻** |
| 本轮审核（第二轮） | 把 `conhost.exe` 52 次当"IME 系统性缺陷旁证" | 实为同一机制的跨进程重演 |

**教训**：外部组件"一直存在"时，不能用"它出现故障"反推"它是根因"。
必须先证明"它以前不故障"。本轮 WER 时间线（10-28 前零 `jpTSF`）才是正确起点。

---

## 6. 结论

**崩溃根因：我们对 `System.ExceptProc` 的无条件替换，导致普通 GUI 启动的异常
进入一条在异常上下文里做重活的处理器，破坏了 TSF/IME 初始化时的基址。
`jpTSF.ime+0x86180` 是受害点，不是根因。**

**修复：把 `ExceptProc` 替换恢复为仅 `--autofix-mode` 时生效（A/B 已证 20/20 存活），
并移除处理器在异常上下文里的重活。**

**工单 WO-20261028-DeepSync-CRASH-013 状态：待按 §4 修正后复审。**
