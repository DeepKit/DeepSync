# 工单：DeepSync.exe GUI 启动间歇崩溃 —— 根因定位与修复

- **工单号**: WO-20261028-DeepSync-CRASH-013
- **提出日期**: 2026-10-28 14:50（Asia/Shanghai）
- **委托人**: 老板（本工单交由其他 AI 执行）
- **前置**: WO-20261028-DeepSync-MASTER-011 / -012（已定位到现象层，未定位根因）
- **性质**: 缺陷修复。**本单不清零，软件不得发布。**

---

## 1. 目标

1. **定位 `DeepSync.exe` 启动间歇崩溃的根因**，给出可复现的最小触发条件与调用栈。
2. **修复**，使 **10 连启动 0 崩溃**（主控复核）。
3. 修复**不得**导致中文输入法在应用各编辑控件中失效。
4. 权威门禁与全量测试保持通过；**不得通过改测试断言或放宽门禁让证据变绿**。
5. 报告只给事实与证据，结论需有证据支撑。

---

## 2. 现象（全部为主控实测，非推测）

### 2.1 崩溃本体
| 项 | 实测值 |
|---|---|
| 进程 | `D:\_Progs\02Business\DeepSync\bin\Win64\Debug\DeepSync.exe` |
| 崩溃码 | `0xC0000005`（访问冲突）；亦出现 `0xC00000FD`（`STATUS_STACK_BUFFER_OVERRUN`，/GS cookie 校验失败） |
| 崩溃率 | **不稳定**：不同时段实测 1/3、4/5、5/5、6/6 |
| 崩溃位置 | **不固定**。同一构建、同一台机器：有一次 trace 显示已执行过 `Application.CreateForm(TMainForm, MainForm)` 与 Sentry 初始化；另一些次连 `[Bootstrap]` 日志行都没打到 |
| 对照进程 | `DeepSync.Agent.exe`（无头）**10 次启停 0 崩溃** |
| 自动化测试 | 权威门禁 **427 passed / 0 failed / 0 errored**；全量（不带分类排除）**499 passed / 0 failed / 0 errored** |

### 2.2 AutoFix 抓到的栈（18/18 条含 `jpTSF.ime`）
证据文件：
- `D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\crash-stacks.jsonl`（15 条）
- `D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix2\crash-stacks.jsonl`（18 条）
- `D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\health-signal.json`

抓取方式（**带 `--autofix-mode` 会显著提高崩溃率**，便于调试）：
```
cd /d D:\_Progs\02Business\DeepSync\bin\Win64\Debug
DeepSync.exe --autofix-mode --autofix-output=<证据目录>
```

实测内容：
- `fault_rip` = `jpTSF.ime` ×8，`ntdll.dll` ×7（后者均由 `jpTSF.ime` 调用）
- 崩溃码分布：`C0000005` ×8、`C00000FD` ×5
- `fault_addr` 为 `0x36`/`0x10` 等近空值，`access=read`
- 栈形态示例：`DeepSync.exe` → `ntdll.dll` ×3 → `jpTSF.ime`
- 所有记录 `frames = 5`

### 2.3 关于 `jpTSF.ime` 的已知事实（**不作结论**）
- 它是 Windows 日文 TSF 文本服务，文件在 `C:\Windows\System32\jpTSF.ime`（3,049 KB，修改日期 2026-10-21）。
- **委托人明确：该输入法在本机一直存在，并非近期新增。**
- 本进程 `GetKeyboardLayoutList` 只返回中文 `0x8040804`，但 `jpTSF.ime` 仍被加载
  （TSF 文本服务不走经典键盘布局列表）。
- **RVA 解析结果**：栈中 `DeepSync.exe` 帧 RVA 恒为 `0x10CD5A9`。用
  `bin\Win64\Debug\DeepSync.map` 解析（段基址需减 `0x1000`），该地址落在
  **`DeepBase.AutoFix.CrashDumper`**，即 **AutoFix 崩溃处理器自身的栈遍历帧，不是应用代码**。
- ⇒ AutoFix 的栈遍历只抓到 5 帧且全在处理器侧，**应用侧真实调用链未被捕获**。
  "是我方某个调用招来 IME"这一说法**目前没有证据**。

### 2.4 一条值得注意的观测（事实，非结论）
同一构建、同一台机器，**崩溃位置在不同运行之间会移动**（从 `Bootstrap` 之前到
`CreateForm` 之后）。崩溃位置不固定通常是竞态条件或内存损坏的特征，
但也可能是 IME 加载时机差异。**此条仅作为观测记录，不构成根因判断。**

---

## 3. 复现与构建方法

### 3.1 构建 UI（Debug）
```powershell
$env:DEEPBASE_ROOT='D:\_Progs\02Business\DeepBase'
$env:BDS='D:\Program Files (x86)\Embarcadero\Studio\37.0'
$env:BDSBIN='D:\Program Files (x86)\Embarcadero\Studio\37.0\bin'
Start-Process 'C:\Windows\Microsoft.NET\Framework\v4.0.30319\msbuild.exe' `
  -ArgumentList 'DeepSync.dproj','/p:Configuration=Debug','/p:Platform=Win64','/t:Build','/v:minimal',
                '/p:DCC_ExeOutput=D:\_Progs\02Business\DeepSync\bin\Win64\Debug' `
  -RedirectStandardOutput <log> -PassThru -Wait -NoNewWindow `
  -WorkingDirectory 'D:\_Progs\02Business\DeepSync'
```

### 3.2 生成 Detailed map（用于 RVA 解析）
`/p:DCC_MapFile=Detailed` **不可用**（会被当成文件名，报 `F1026: File not found: 'Detailed.dpr'`）。
可用做法：先 `msbuild /v:detailed` 抓出 dcc64 完整命令行，在同样的参数后追加 `-GD` 直接调 dcc64：
```
dcc64.exe <msbuild 抓到的全部参数> -GD DeepSync.dpr
```
产物：`bin\Win64\Debug\DeepSync.map`（约 68 MB）。**段基址需减 `0x1000` 再查。**

### 3.3 崩溃率测量
不带 `--autofix-mode` 连续启动 N 次，记录退出码；带 `--autofix-mode` 再测一组。
`gui-runtime.log` 位于 `bin\Win64\Debug\data\gui-runtime.log`。

---

## 4. 建议的调查方向（**仅供参考，可自行判断**）

1. **调试器附进程读完整调用栈** —— 这是目前唯一能拿到应用侧帧的手段
   （AutoFix 的栈遍历深度不足）。
2. **Application Verifier / 页面堆（Page Heap）** 运行 GUI —— 对越界写最敏感，
   不需要改代码；`C00000FD` 出现 5 次，值得优先排查。
3. 检查 `src/core/uTaskManager.pas` 中 `TThread.Queue(QueueThread, …)` 一类的
   **队列目标线程与执行线程不一致**问题（MASTER-009 改过 3 处 `QueueThread → nil`，
   但同类模式可能还有残留；另 MASTER-007 §8.1 记录过 worker→自身 方向的死代码）。
4. `docs/debt.md` C 项：`FRealtimeEngines`/`FCancelTokens`/`FRunningTaskIDs`/
   helper 字典的并发写保护（MASTER-009 只扩了 `FRunningStateLock` 的覆盖面）。
5. 启动路径上所有匿名线程的生命周期与 `Destroy` 竞态
   （MASTER-006 处理过 `ReleaseStartAllTasksThread` 20s 超时泄漏分支）。

---

## 5. 硬约束（违反即退回）

1. **不得**用 `try/except` 包裹疑似崩溃点让证据变绿。
   `C00000FD` 表示栈已被破坏，`except` 救不回来，包了只会更危险。
2. **不得**全局禁用 IME/TSF。若某缓解会让中文用户无法输入，必须做成
   "仅对非输入控件生效"或放弃该缓解。验收时**必须实测中文输入法可用**。
3. **不得**修改测试断言、放宽门禁、或删除用例。
4. A/B 回退只允许 `git stash` **单个文件**，恢复后必须 `git status --short` 校验
   （本项目已发生过"整树回退 + 恢复失败导致 8 条用例丢失"事故）。
5. 施工期间的临时诊断代码**必须清除**，提审前 `grep` 自证无残留。
6. 提审前冻结工作树并附 `git status --short` 快照；报告必须含「测试集变化」一节
   （新增/删除/净变化/门禁 passed 变化原因，四要素齐全）。
7. 所有原始输出存 `.tmp/wo013/`，报告内给绝对路径。
8. **不得**为了解释崩溃而默认"环境问题、与代码无关"——必须有证据。

---

## 6. 验收标准

| # | 项 | 标准 |
|---|---|---|
| 1 | 根因 | 给出调用栈或越界点，说明触发条件；能回答"为什么崩溃位置不固定" |
| 2 | 崩溃率 | **10 连启动 0 崩溃**（主控复核；带与不带 `--autofix-mode` 各 5 次） |
| 3 | 中文输入法 | 应用内各编辑控件可正常输入中文（实测，必填证据） |
| 4 | Agent 回归 | `DeepSync.Agent.exe` 10 次启停 0 崩溃 |
| 5 | Release 配置 | `DeepSync.exe` **Release** 10 连启动，记录结果（此项历史上从未测过） |
| 6 | ScreenAgent | `DeepSync.ScreenAgent.exe` 5 次启停，记录结果 |
| 7 | 门禁 | 权威门禁仍 427+ passed / 0 failed / 0 errored，附 CPU 负载 |
| 8 | 全量 | 不带分类排除不得新增失败；既有失败须仍为 `docs/debt.md` B 项同一集合 |
| 9 | 发布判断 | 报告明确回答"软件是否达到可发布状态"，并列出发布前必须由人完成的动作 |

---

## 7. 交付物

- 修复报告：`docs/WO-20261028-DeepSync-CRASH-013-修复报告.md`
- 证据目录：`D:\_Progs\02Business\DeepSync\.tmp\wo013\`
