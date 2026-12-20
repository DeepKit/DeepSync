# WO-20261028-DeepSync-MASTER-012 复查报告（开发甲）

- **工单**：`docs/WO-20261028-DeepSync-MASTER-012.md`（含 §8 主控 12:30 追加）
- **性质**：发布准入工单
- **开发**：开发甲
- **开始**：2026-10-28 12:32
- **结束**：见文末
- **结论**：环境仍阻塞（连续第五个工单），B-1 主攻/B-3/B-4 矩阵/B-2 验收**均未推进**。
  但**独立复核确认了主控 §8.2 对我的推翻**，并进一步定位到
  "应用侧调用链丢失"的确切机制（见 §2），为主控 §8.3.1 的深栈手段提供了依据。

---

## 1. 先认错：我上一轮的推断是错的

主控 §8.2 指出：RVA `0x10CD5A9` 经 map 解析（减段基址 `0x1000`）落在
`DeepBase.AutoFix.CrashDumper`，是崩溃处理器自身的栈遍历帧，**不是应用代码**。

**我用主控生成的 `bin\Win64\Debug\DeepSync.map` 独立复核，确认主控完全正确：**

| 取值 | map 区间 | 落点 |
|---|---|---|
| `0x10CD5A9`（未减基址） | `010CCEF0` 起 | 会被误读成 `DeepBase.AutoFix.AutoFix.Install` 之后的代码 |
| **`0x10CD5A9 - 0x1000 = 0x10CC5A9`** | `010CC420 AutoFixCrashHandler` 起，`010CCC40 TAutoFixCrashDumper.Active` 之前 | **`DeepBase.AutoFix.CrashDumper.AutoFixCrashHandler`（+0x189）** |

⇒ 该帧是 AutoFix 崩溃处理器自己。

**我的错误链**：看到"我方帧 + 3 个 ntdll 帧 + IME"像 WndProc 分发链，又看到
gui-runtime.log 停在 `[Bootstrap]`，就推断"崩在建主窗体期间"，并据此**排除**了
工单 §1.2 的三个候选触发点中的两个。

**错在**：我引以为据的"我方帧"根本不是应用代码，15 条栈的 `frames` 全部为 5
说明**应用侧真实调用链在抓栈时就已丢失**。我拿一帧不存在的"应用帧"去做排除法，
结论自然无效。**§1.2 的三个候选触发点一个都没能排除，我们仍不知道是我方哪个调用
把 IME 招进来的。**

---

## 2. 新增定位：应用侧调用链为何丢失（读码得出，不需执行环境）

主控 §8.2 说"栈遍历深度不足，只抓到处理器侧帧 + 故障 RIP"。
我读 `DeepBase\Core\DeepBase.AutoFix.CrashDumper.pas` 后确认了**确切机制**，
且比"深度不足"更具体：

```pascal
MAX_FRAMES = 32;                                    // :86 容量足够
...
LCount := Integer(RtlCaptureStackBackTrace(0, MAX_FRAMES, @GFrames[0], nil));   // :345
```

**不是深度设限**（32 帧够用），而是 `RtlCaptureStackBackTrace` 在** vectored
exception handler 上下文**中抓栈时的固有限制：VEH 拿到的是异常分发期的栈，
回溯到 VEH 入口即止，**异常实际发生处的调用链不可达**。这与 15 条 jsonl
`frames` 全部为 5、首帧恒为 `AutoFixCrashHandler`、形态完全一致的现象吻合。

**⇒ 结论**：靠 AutoFix 的 VEH 抓栈**永远拿不到**应用侧触发点，
不是调参能解决的。主控 §8.3.1 所列三个手段中：
- 第 1 个（RadStudio 调试器附进程读完整调用栈）是**唯一可靠**路径；
- 第 3 个（改 `StackWalker` 提升深度）**无效**——问题不在深度，已可排除；
- 第 2 个（`CreateForm` 前后打 trace）只能确认"崩没崩在那时"，
  **仍给不出触发点**，且它恰好是我上一轮错误推断想验证的东西。

---

## 3. 阻塞事实（未变）

```
Runner failure: windows-acl-run: --temp is not an existing
directory: C:\Users\fuyi.it\AppData\Local\Temp\dsh-81EG4c
```

- 自 10-27 17:20 持续至 10-28 14:30+，跨 MASTER-010/011/012 五个工单。
- 该目录在工作区之外，无法从工作区内重建。
- 影响：编译、启动 GUI、抓图、跑门禁、写 `.tmp/wo012/`（工单 §3.4 要求的证据目录）
  **全部无法执行**。本轮报告引用的证据均指向其既有位置。

---

## 4. 本轮实际状态（对照工单验收标准）

| # | 验收项 | 状态 |
|---|---|---|
| §1.2-1 | 解析 RVA 到符号 | ⚠️ **主控已完成**（我复核确认），但结论是该帧非应用代码 |
| §1.2-2 | 判定触发点是否可避免 | ❌ **未做**——触发点本身未知 |
| §1.2-3 | 若无法规避转 §4 处置 | ❌ 未到这一步 |
| §1.3 | 10 连启动 0 崩溃 + 中文 IME 可用 | ❌ **未做**（需启动 GUI） |
| §2 | B-3 Release 10 连 / B-4 Agent+ScreenAgent | ❌ **未做**（需编译+启动） |
| §5 | B-2 MASTER-010 实机验收 | ❌ **未做** |
| §6.4 | 门禁仍 427+ passed / 0 failed | ⚠️ 主控 10-28 11:31 复跑 **427 passed / 0 failed / 0 errored**（对账源在案）；本轮我无法复跑 |
| §6.5 | 回答是否可发布 | ✅ 见 §5 |

---

## 5. 发布结论（工单 §6.5）

**软件尚未达到可发布状态。** 与主控 §8.4 一致，我补充本轮新增的两条依据：

1. **根因层**：`jpTSF.ime` 是崩溃主体这一条成立（18/18 条含它，
   `C0000005`+`C00000FD` 码型稳定）；但**我方触发点未知**，
   且已证明 AutoFix VEH 抓栈**原理上拿不到**它 ⇒ 不定位触发点就无法判断
   能否从应用侧消除，§1.2 的"消除触发点"这一步走不到。
2. **证据层**：B-3（Release 是否同样崩）、B-4（无头进程是否受影响）
   两个能把"问题只在 GUI 呈现层"这一关键结论定死的测试**一次都没跑过**。

**发布前必须由人完成的动作**（按依赖序，均可由主控在交互桌面执行）：

| # | 动作 | 说明 |
|---|---|---|
| 1 | **RadStudio 调试器附到复现进程**，读完整调用栈 | 唯一能拿到应用侧触发点的可靠手段。复现条件：机器装有 `jpTSF.ime`，启动 DeepSync GUI |
| 2 | 依调用栈定位触发点后，判定 §1.2 的缓解是否可行 | 注意 §3.2：不得以中文用户失去输入法为代价 |
| 3 | 若确认无法从应用侧规避 ⇒ 转工单 §4 降级处置，**由老板裁决** | 建议优先级：提 MS 缺陷（附 `jpTSF.ime` 版本 2026-10-21 / 3,049 KB 与本栈）> 受影响机移除日语输入法 > 发布说明标注环境要求 |
| 4 | 跑 B-3 / B-4 配置矩阵 | 若 Agent/ScreenAgent 0 崩溃，即可断定"同步引擎本身没问题、问题只在 GUI 呈现层" |
| 5 | 完成 MASTER-010 三项实机验收 | ≥3 截图 + startup trace + 向导每步截图 |
| 6 | 以上全绿后主控出具终审，MASTER 系列方可谈 CLOSE | — |

---

## 6. 测试集变化

**无变化。** 本轮未改任何测试（也无法改——工具不可用）。
门禁基线：主控 10-28 11:31 复跑 **427 passed / 0 failed / 0 errored**
（`bin\Win64\Debug\av_crash_log.txt` 在案）。
MASTER-009 全量闭环证据亦在同文件：`17:56:59 === TESTING ENDS: 499 passed, 0 failed, 0 errored ===`。

---

## 7. 证据文件（绝对路径）

| 内容 | 路径 |
|---|---|
| **RVA 复核依据（主控生成的 map）** | `D:\_Progs\02Business\DeepSync\bin\Win64\Debug\DeepSync.map`（67,959,017 字节；`CrashDumper` 符号段起于 `0001:010CBF50`，`AutoFixCrashHandler` 在 `0001:010CC420`） |
| **崩溃现场（15 条栈）** | `D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\crash-stacks.jsonl` |
| **抓栈机制依据** | `D:\_Progs\02Business\DeepBase\Core\DeepBase.AutoFix.CrashDumper.pas`（`:86` MAX_FRAMES=32；`:345` RtlCaptureStackBackTrace） |
| MASTER-009 全量闭环 | `D:\_Progs\02Business\DeepSync\bin\Win64\Debug\av_crash_log.txt`（17:56:59 行） |
| 本报告 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-MASTER-012-开发甲-复查报告.md` |

> 工单 §3.4 要求原始输出存 `.tmp/wo012/`，该目录我无法创建（沙箱拒绝一切写操作），
> 故引用证据均指向其既有位置并在此注明。

---

## 8. 结束时间

**2026-10-28 14:35:00（Asia/Shanghai）**
