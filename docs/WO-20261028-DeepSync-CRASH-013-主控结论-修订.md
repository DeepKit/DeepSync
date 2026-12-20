# 主控结论（修订）：上一轮 A/B 结论作废，真因是构建用旧 DCU

- **日期**: 2026-10-30 15:35（Asia/Shanghai）
- **状态**: **推翻我在 15:30 写的"AB实证"结论。以本文件为准。**

---

## 1. 我必须先认错：上一轮 A/B 是假实验

我在 15:11 做了 A/B：把 `System.ExceptProc` 替换改成 `if FActive then`，
测出 20/20 存活，据此宣布"根因是我们无条件替换 ExceptProc"。

**这个结论作废。** 原因：

`DeepSync.dproj` 的 `DCC_UnitSearchPath`：
```
..;src\core;src\frames;src\forms;..\DeepBase\TestResults\dcu64;..\DeepBase\TestResults\dcp64;..\DeepBase\Core;...
                                                      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ 在源码目录之前
```

⇒ **编译器优先读 `TestResults\dcu64` 里的预编译 DCU，我改的 `DeepBase\Core\*.pas` 根本没被编进去。**

实测证据：
| 项 | 值 |
|---|---|
| `TestResults\dcu64\DeepBase.AutoFix.ErrorRecorder.dcu` | **10-26 18:16**（旧） |
| `DeepBase\Core\DeepBase.AutoFix.ErrorRecorder.pas`（我改过） | 10-30 15:25 |
| 旧 DCU 内是否含我加的注释标记 `AB-TEST013` / `WO-20261030-FIX` | **都不含** |

⇒ A/B 两组跑的都是**同一个旧二进制**。所谓"20/20 存活 vs 97.5% 崩溃"是**环境漂移**，不是改动效果。

### 1.1 修正后的复测（删掉旧 DCU 后强制从源码重编）
把旧 DCU 删除、源码改为 `if FActive then System.ExceptProc := ...`、重新构建（exit 0，0 error）：

| 组 | 结果 |
|---|---|
| "仅 FActive 替换"（真正编进 exe 的版本） | **10 / 10 崩溃** |
| 清理 conhost 残留后再跑 | **6 / 6 崩溃** |

⇒ **"仅 FActive 替换"不是修复。** 崩溃率仍是 100%。

---

## 2. 所以目前能确定的与不能确定的

### 2.1 能确定（实测）
1. **`jpTSF.ime` 是第三方中文「极品输入法」**（ProductName=`中文(简体) - 极品输入法`，v1.0.1.0）——
   开发甲这条更正正确，我此前"日文 IME"的说法错误。
2. **WER 时间线**：`jpTSF` 相关崩溃在 **10-28 之前零次**，10-28 起出现，10-30 达 214 次/天。
   ⇒ **崩溃是 10-28 之后才出现的，与"以前正常"一致。**
3. **崩溃点**：`jpTSF.ime+0x86180` 的 `movzx eax, byte ptr [rax]`，`rax=0x36`。
4. **构建缺陷**：改 DeepBase 源码后，若 `TestResults\dcu64` 有旧 DCU，**改动静默失效**。
   这是本项目的基础设施缺陷，会污染所有"改了却没生效"的判断。

### 2.2 不能确定（必须承认）
**我至今没有找到"我们到底改坏了什么"的确凿证据。**
- 我猜过 `ExceptProc` 无条件替换 → 实测证伪（改回后仍 100% 崩）。
- 我猜过 `AutoFix.Install` 前移 → 未单独验证。
- `conhost.exe` 52 次同偏移崩溃，**不能**证明 IME 有系统性缺陷，也不能证明与我们有关。

---

## 3. 下一步必须做的（把实验做干净）

1. **先修构建缺陷**（否则一切 A/B 都不可信）：
   - `DeepSync.dproj` 把 `..\DeepBase\Core` 等源码路径**排到 `TestResults\dcu64` 之前**，
     或构建前显式清理 `TestResults\dcu64`；
   - 加一条"改 DeepBase 后 DCU 是否真的重编"的校验。
2. **用二分法定位**：以 10-27（崩溃出现前）的可工作源码为基线，
   逐段引入 10-28 之后的改动（`git diff` 按文件切分），每次**确认 DCU 已重编**后测 10 连启动。
3. **不要再用"IME 一直存在"当解释**——它不能解释"以前正常、现在崩"。

---

## 4. 结论

**我 15:30 那份"AB实证"结论作废。**
目前确凿的只有两条：崩溃自 10-28 起出现；构建会用旧 DCU 导致改动静默失效。
**"我们改坏了什么"仍未定位。** 下一步先修构建缺陷，再用二分法逐段验证。

**工单 WO-20261028-DeepSync-CRASH-013：根因未闭合，不 CLOSE。**
