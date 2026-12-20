# 工单：GUI IME 崩溃根因定位与发布阻塞项清零（P0 · 发布准入）

- **工单号**: WO-20261028-DeepSync-MASTER-012
- **提出日期**: 2026-10-28 11:58（Asia/Shanghai）
- **提出人**: 主控 AI
- **前置**: MASTER-010（实机验收未完成）、MASTER-011（IME 崩溃已定位到 `jpTSF.ime`）
- **性质**: **发布准入工单**。本单不清零，软件不得发布。
- **老板指示**: 尽快让程序可以发布使用。

---

## 0. 发布阻塞项全景（主控核验）

| # | 阻塞项 | 状态 | 本单是否处理 |
|---|---|---|---|
| B-1 | GUI 间歇 0xC0000005，根因 `jpTSF.ime`（日文 TSF 输入法）打爆栈 | **已定位，未解决** | ✅ 本单主攻 |
| B-2 | MASTER-010 实机验收（网盘页签 / 启动编排 / 向导）未完成 | **未做**（GUI 不稳） | ✅ B-1 解决后执行 |
| B-3 | Release 配置是否同样崩溃 | **未测** | ✅ 本单必测 |
| B-4 | Agent/ScreenAgent（无头，无 IME）是否受影响 | **未测** | ✅ 本单必测 |
| B-5 | 测试集新增 2 条未披露用例（`DefaultExcludeCount_MatchesArrayLength`、`Version_ParsedFromArray_NoLock`） | **来源不明** | 记录备查，不阻塞 |

**已确认不阻塞**：权威门禁 427 passed / 0 failed；AutoFix 时序缺陷已修（`DeepSync.dpr`）。

---

## 1.【B-1 主攻】定位我们触发了 IME 的哪个调用，并消除触发点

### 1.1 已知现场（AutoFix 抓取，18/18 条含 `jpTSF.ime`）
```
fault_rip = jpTSF.ime（×8）或 ntdll.dll（×7，均由 jpTSF.ime 调用）
崩溃码   = C0000005（AV）×8 + C00000FD（STATUS_STACK_BUFFER_OVERRUN，/GS cookie 被破坏）×5
栈底     = DeepSync.exe RVA 0x10CD5A9  ← 唯一的我方帧
栈形态   = DeepSync.exe → ntdll ×3 → jpTSF.ime
崩溃时机 = 极早（gui-runtime.log 只到 [Bootstrap]，无业务日志）⇒ 窗口/文本创建阶段
```

### 1.2 必做步骤（按序）
1. **解析 RVA `0x10CD5A9` 到符号**。可用手段（择一，说明用了哪种）：
   - 构建时开 `Detailed map file`（`.dproj` → `DCC_MapFile = Detailed` / `-GD`），
     从 `.map` 反查最近符号；
   - 或用 `DeepBase.AutoFix.StackWalker` 若支持符号；
   - 或用 `tds2dbg`/RadStudio 调试器附到复现进程直接看调用栈。
   **产出**：栈底那个函数名 + 它调用的 Win32 API。
2. **判定该调用是否可避免**。常见触发点与对应缓解：
   - `CreateWindowEx` 建窗口 → 试 `SetWindowLong` 加 `WS_EX_NOACTIVATE`，
     或在窗口创建前 `ImmAssociateContext(hwnd, NULL)`；
   - FMX 编辑控件首次获得焦点 → 推迟控件创建/焦点设置；
   - `SendMessage`/`DefWindowProc` 文本相关 → 查是否有更中性替代。
   **注意**：缓解**不得**导致中文用户失去输入法（见 §3 约束 2）。
3. **若确认无法从应用侧规避**（例如是 Windows 建窗即加载全部 TSF 服务），
   则给出结论并转 §4 的处置。

### 1.3 验收
- 10 连启动 **0 崩溃**（主控复核，带 `--autofix-mode` 与不带各 5 次）；
- 中文输入法在本应用各编辑控件中**仍可正常输入中文**（必测，防"禁用 IME"式误修）。

---

## 2.【B-3 / B-4】配置矩阵复测

| 目标 | 配置 | 次数 | 通过标准 |
|---|---|---|---|
| B-3 | `DeepSync.exe` **Release** | 10 连启动 | 0 崩溃；若崩，记录崩溃率并说明与 Debug 的差异 |
| B-4 | `DeepSync.Agent.exe`（Debug+Release） | 各 5 次启停 + IPC 冒烟 | 0 崩溃；确认无头进程不加载 `jpTSF.ime` |
| B-4 | `DeepSync.ScreenAgent.exe` | 5 次 | 同上 |

**说明**：Agent/ScreenAgent 是无头控制台程序，理论上不加载 TSF。若它们 0 崩溃，
则"同步引擎本身没问题、问题只在 GUI 呈现层"，这对发布结论很重要——必须测出来。

---

## 3. 硬约束

1. **不得**通过改测试断言、放宽门禁、或 `try/except` 包裹崩溃点来"让证据变绿"。
   `C00000FD` 是栈已被破坏，`except` 救不回来，包了只会更危险。
2. **不得**全局禁用 IME/TSF 导致中文用户无法输入。若某缓解有此副作用，
   必须做成"仅对非输入控件生效"或放弃该缓解。
3. A/B 回退只允许 `git stash` **单个文件**，恢复后必须 `git status --short` 校验
   （MASTER-007 事报故即因整树回退 + 恢复失败）。
4. 所有原始输出存 `.tmp/wo012/`。
5. 提审前冻结工作树并附快照；报告含「测试集变化」四要素。

---

## 4. 若 B-1 无法从应用侧消除（降级处置）

按优先级给出结论与建议，**由老板裁决**：

1. **向 Microsoft 提交缺陷**：附 `jpTSF.ime` 版本（`C:\Windows\System32\jpTSF.ime`，
   本例修改日期 2026-10-21，3,049 KB）与本崩溃栈。
2. **受影响的机器移除日语输入法**（方案 A，主控已告知老板，需其操作）。
3. **发布说明中标注环境要求**：不含日语 TSF 输入法。仅在所有方案都不可行时采用。
4. **评估目标用户群是否实际会装日语输入法**——若产品面向中文用户且不预装日语，
   风险敞口可能本来就低，但**必须给出这个判断的依据**，不得默认没事。

---

## 5.【B-2】MASTER-010 实机验收（B-1 清零后执行）

按 MASTER-010 §1.1/§1.2/§1.3 逐项完成，必交：
- ≥3 张截图（网盘页签、云任务表单类型切换、任务列表）
- 完整 startup trace（证明三步编排顺序与超时上界）
- Syncthing 向导每步截图（已确认 `uRemoteTaskWizardForm` 5 步页且入口接线完整，只补走通）

---

## 6. 验收标准（本单）

1. §1.3：10 连启动 0 崩溃（autofix 与非 autofix 各 5 次），且中文输入法可用。
2. §2 配置矩阵全部测完并有结论；Agent/ScreenAgent 是否加载 `jpTSF.ime` 有实测证据。
3. §5 MASTER-010 三项实机验收完成，证据齐全。
4. 权威门禁仍 427+ passed / 0 failed / 0 errored；全量不得新增失败。
5. 报告明确回答：**软件是否达到可发布状态**，并列出发布前必须由人完成的动作。

---

## 8. 主控实测追加（2026-10-28 12:30）

### 8.1 已由主控完成
| 项 | 结果 |
|---|---|
| MASTER-009 §4.5 闭环证据 | ✅ `av_crash_log.txt` 末条 `=== TESTING ENDS: 499 passed, 0 failed, 0 errored ===`（17:56:59） |
| 生成 Detailed map | ✅ 用 msbuild `/v:detailed` 抓出 dcc64 完整命令行后直接调 `dcc64 -GD` 复刻构建，成功产出 `bin\Win64\Debug\DeepSync.map`（67,959,017 字节）。**`/p:DCC_MapFile=Detailed` 不可用**（会被当成文件名报 F1026），正确做法是 `-GD` |

### 8.2 RVA 解析结论 —— **推翻"栈底是我方调用者"的解读

AutoFix 15 条栈中 `DeepSync.exe` 帧 RVA 恒为 `0x10CD5A9`。用 map 解析
（注意 map 段基址需减 `0x1000`）：

| 取值 | 落在 |
|---|---|
| `0x10CD5A9` | `Winapi.TlHelp32`（未校正基址，误导） |
| `0x10CD5A9 - 0x1000 = 0x10CC5A9` | **`DeepBase.AutoFix.CrashDumper`** |

⇒ **该帧是 AutoFix 崩溃处理器自己的栈遍历帧，不是我们的应用代码。**
15 条栈的 `frames` 全部为 5，且形态完全一致（DeepSync.exe → ntdll ×3 → fault_rip），
说明**栈遍历深度不足，只抓到处理器侧帧 + 故障 RIP，应用侧真实调用链完全丢失**。

**结论修正**：
- `fault_rip = jpTSF.ime`、18/18 条含 `jpTSF.ime`、崩溃码 `C0000005`+`C00000FD`
  ⇒ **"根因是日文 TSF 输入法"这一条成立，不变**。
- 但**"栈底 DeepSync.exe 0x10CD5A9 是触发调用者"这一条不成立**，
  §1.2 的三个候选触发点**一个都没能排除**（开发甲的排除论证建立在错误读解上）。
- **我们仍然不知道是我方哪个调用把 IME 招进来的。**

### 8.3 因此新增的必做项
1. **换用能抓深栈的手段**（择一）：
   - RadStudio 调试器附到复现进程，直接读完整调用栈（首选，最可靠）；
   - 或在 `Application.CreateForm(TMainForm, MainForm)` 前后打 trace，
     至少确认崩溃是否真在建主窗体期间（开发甲的推断目前无证据支撑）；
   - 或提升 AutoFix 栈遍历深度（改 `DeepBase.AutoFix.StackWalker` 属 DeepBase 侧，需另立工单）。
2. §2 的 B-3/B-4 配置矩阵**仍未测**（主控尚未执行）。
3. §5 的 MASTER-010 实机验收**仍未做**。

### 8.4 发布结论（主控）
**软件尚未达到可发布状态。** 已知：GUI 在有 `jpTSF.ime` 的机器上高频崩溃，
根因锁定为该第三方 IME，但我方触发点未定位；Release 与无头进程的表现未测。

- 修复/测试报告：`docs/WO-20261028-DeepSync-MASTER-012-开发甲-修复报告.md`
- 证据目录：`D:\_Progs\02Business\DeepSync\.tmp\wo012\`
