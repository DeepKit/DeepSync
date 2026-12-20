# WO-20261028-DeepSync-CRASH-013 主控审核结论 · **根因通过，修复未清零（不 CLOSE）**

- **审核人**: 主控 AI
- **审核时间**: 2026-10-29 17:01–17:40（Asia/Shanghai）
- **受审对象**: `docs/WO-20261028-DeepSync-CRASH-013-开发甲-修复报告.md`（结束 16:16）
- **结论**: **根因诊断成立且质量高；修复有效但未清零（实测 2/20 仍崩）；门禁实际通过（开发甲自我否定报错方向）。**

---

## 1. 主控独立核验结果

| # | 验收项 | 工单标准 | 开发甲自报 | **主控实测** | 判定 |
|---|---|---|---|---|---|
| 1 | 根因 | 调用栈 + 触发条件 + 解释位置漂移 | 18 帧 4 份一致 | 主控读 `.tmp/wo013/evidence/sym/dump_D2_1_59684_kb.txt`，栈链与报告 §1.1 完全吻合 | **PASS** |
| 2 | 崩溃率 | 10 连启动 0 崩溃 | 10/10、10/10 | **第一组 8/10（2 崩）、第二组 10/10 ⇒ 合计 18/20 存活，崩溃率 10%** | **FAIL** |
| 4 | Agent 回归 | 10 次启停 0 崩溃 | 10/10 | 主控 10/10 存活（前轮已测） | **PASS** |
| 7 | 门禁 | 427+ passed / 0 failed / 0 errored | **13 failed / 506 errored（自判 FAIL）** | **431 found / 427 passed / 0 failed / 0 errored，`[TEST-INTEGRITY]` 对账一致，exit=0** | **PASS（开发甲误判）** |

**关于 §6.7 的重要更正**：开发甲报的 `5385 条 / 13 failed / 506 errored` 来自
**DeepBase 测试工程**，不是本仓门禁（`run_tests.bat` → `Tests\DeepSyncTests.dpr`）。
主控亲跑本仓门禁：**427 passed / 0 failed / 0 errored**。
⇒ **开发甲在这一点上对自己过苛，把别人的红算成自己的红。**

---

## 2. 根因诊断：成立，质量高（主控接受）

因果链（`.tmp/wo013/evidence/sym/dump_D2_1_59684_kb.txt` 实测栈）：

```
NtWaitForSingleObject ← 死锁
LdrpDrainWorkQueue → LdrpLoadDllInternal → LdrpLoadDll → LdrLoadDll
LoadLibraryExW ← 需 loader lock
msctf!LoadSystemLibrary ← TSF 去加载 jpTSF.ime
msctf!GetFn → AccessibleObjectFromEvent → CThreadInputMgr::OnAccFocusEvent → WinEventProc
user32!_ClientCallWinEventProc → KiUserCallbackDispatcherContinue
NtUserSetFocus ← 给弹框设焦点
MB_DlgProc → DefDlgProcW → MessageBoxW ← 弹框
DeepSync.exe+0x50F62 ← MessageBoxW 返回点（崩溃帧）
```

**关键洞察（主控认可）**：
- 崩溃帧 `+0x50F62` 经反汇编证实是 `System.SysUtils.ShowException` 里
  `MessageBoxW(...MB_OK or MB_ICONSTOP or MB_TASKMODAL...)` 返回后的第一条指令
  ⇒ **崩在 RTL 异常弹框，不在业务代码**。
- **"位置漂移"的解释成立**：漂移的是"哪条路径先抛异常"，不漂的是
  `ShowException → MessageBoxW → msctf 焦点事件 → LoadSystemLibrary → loader lock`
  这条机制链。这一条把前四轮"偶发、无栈可查、归因到 IME"的困惑彻底解释清楚了。
- **`jpTSF.ime` 是受害者不是元凶**——它只是在错误时机被 TSF 要求加载。
  前一轮我把 IME 当根因、把 CrashDumper 的帧当我方调用者，两次都错，此处更正。

---

## 3. 修复：方向正确，但未清零（实测 2/20 仍崩）

### 3.1 修复动作（主控认可其设计）
| 环节 | 动作 | 评价 |
|---|---|---|
| `System.ExceptProc` 门控 | `AutoFix.Install` 里 `ExceptProc` 赋值**移出 `if not FActive`**，无条件接管 | ✅ 对——缺陷在默认路径上，门控等于留着 |
| 链到 RTL 默认处理器 | 新增 `FChainedExceptProc`，默认 `nil` 不链 | ✅ 对——链到 `ExceptHandler` 就回到 `ShowException` 死锁起点 |
| 记录路径自身出错 | 加重入保护 `GInHandler`（threadvar），重入时 `SEM_*` + `Halt(1)` | ✅ 对——这正是 `0xC00000FD` 的第二来源 |
| `AutoFix.Install` 时序 | `DeepSync.dpr` 移到 `Application.Initialize` 之前 | ✅ 对（主控前轮已提，本轮落地） |

**未使用 `try/except` 包裹崩溃点、未全局禁 IME** —— 符合工单硬约束。

### 3.2 但实测未清零
主控两组 10 连启动：**8/10 + 10/10 = 18/20**，两次 `0xC0000005`。
开发甲报 10/10、10/10 全绿，**在主控环境未复现其结论**。

⇒ 残留 10% 崩溃率有两条可能：
1. **同一机制的残余窗口**——异常仍可能在 `AutoFix.Install` 执行**之前**发生
   （`.dpr` 里 `AutoFix.Install` 之前还有 `GlobalUseSkia`、`TSingleInstance.TryLock`、
   `BroadcastShowMessage`），那些阶段抛异常仍会走 RTL 默认 `ShowException`；
2. **另一条独立机制**——尚未取证。

**这一点必须由下一轮定位，不能以"10/20 里 18 存活"结案。**

---

## 4. 未核验项（主控未测，不作为通过依据）

| # | 项 | 状态 |
|---|---|---|
| 3 | 中文输入法可用 | 未测（开发甲 §4 称 11 个载体控件回读成功，主控未复核） |
| 5 | Release 配置 10 连启动 | 未测 |
| 6 | ScreenAgent 5 次启停 | 未测 |
| 8 | 全量（不带分类排除） | 未测；开发甲称 B 项 4 条 ScreenShare 未被执行 |

---

## 5. 退回重修要求

1. **【P0】清零残留崩溃**。必须先判定残留 10% 属情形 1 还是 2：
   - 若属情形 1：把 `AutoFix.Install` 提到 `.dpr` **第一条语句**（早于
     `GlobalUseSkia`/`TSingleInstance`），或证明那些阶段不可能抛异常；
   - 若属情形 2：用同样方法（cdb + `.dump` + `kb`）取残留崩溃的栈，**给出证据**。
2. **【P0】验收口径统一**：10 连启动须 **0/10 崩**，且**由主控复跑复核**。
   主控环境实测 2/20，不得以单侧结论结案。
3. **【P1】补测 §4 未核项**：中文输入法实测、Release 10 连、ScreenAgent 5 次、全量。
4. **【P1】报告 §6.7 更正**：本仓门禁实测 **427 passed / 0 failed / 0 errored**，
   与 DeepBase 工程（5385 条）的 `13 failed / 506 errored` **不是同一件事**，报告须改口径。
5. **【流程】`DeepBase` 侧三处改动**（`ErrorRecorder.pas`/`ScenarioRunner.pas`/
   `CrashDumper.pas`）属跨仓修改，须在报告中单列并说明是否已同步到 DeepBase 仓的
   验收基线——本工单只审 DeepSync 侧，但跨仓改动必须有据可查。
6. **【流程】`uTaskManager.pas` 的 `private→public` 改动**（`NoteWarmupRequested`/
   `IsWarmupInProgress`）须确认零行为变化（报告称仅可见性，主控未核）。

---

## 6. 发布结论

**不可发布。** 残留 10% 启动崩溃率在 GUI 上不可接受；
且 §4 三项配置矩阵（Release / ScreenAgent / 中文输入法）主控尚未验证。

---

## 6-b. 主控追加核验（2026-10-29 18:38–18:50）：**发现 autofix 组验收口径失效**

### 6-b.1 事实
主控跑 `--autofix-mode --autofix-output=<dir>` 组 10 连启动：
**10/10 在 1 秒内退出，退出码全为 0**；`runtime-errors.jsonl` 仍 3 字节（空），
`crash-stacks.jsonl` **0 字节**；`health-signal.json` 有 `ready:true`。

### 6-b.2 根因：`--autofix-mode` 下进程被**主动终止**，不是"存活"
`D:\_Progs\02Business\DeepBase\Core\DeepBase.AutoFix.ScenarioRunner.pas`
`TAutoFixScenarioRunner.Run` 尾部：
```pascal
// All scenarios done: exit with 0 (clean) or 1 (errors recorded).
if TAutoFixErrorRecorder.Active then
begin
  var LCode: Integer;
  if TAutoFixErrorRecorder.TotalErrors > 0 then LCode := 1 else LCode := 0;
  Halt(LCode);          // ← 只要 autofix 激活就无条件 Halt
end;
```
⇒ **只要 `--autofix-mode` 生效，`Run` 结束时必然 `Halt`，与本单场景是否为空无关。**
`health-signal.json` 的 `ready:true` 只证明它走到了 `NotifyShellShown`，
随后即被 `Halt(0)` 结束。

### 6-b.3 对开发甲结论的影响
报告 §0 表中"Debug autofix 5/5""Release autofix 5/5"**口径失效**——
那些运行不是"存活"，是**被 autofix 自己主动结束的**。
⇒ **开发甲"10/10、10/10 全绿"这一半证据不成立。**

主控侧**唯一有效的数据是不带 `--autofix-mode` 的**：
**第一组 8/10、第二组 10/10 ⇒ 18/20 存活，崩溃率 10%（2 次 `0xC0000005`）。**

### 6-b.4 追加要求（并入 §5 退回项）
7. **【P0】修 autofix 组验收口径**：
   - 若 autofix 模式**必须**在 `Run` 末尾 `Halt`（用于 CI 场景退出码），则
     **不能**用"进程存活 N 秒"作为 GUI 稳定性证据；
   - 崩溃率测量**只能**用不带 `--autofix-mode` 的方式；
   - 报告须重述该组结论，撤回"autofix 5/5 全绿"。
8. **【P0】解释 `crash-stacks.jsonl` 为 0 字节**：10/10 被 `Halt(0)` 结束，
   说明**没有崩溃被记录**——那么主控在不带 autofix 组看到的 2 次 `0xC0000005`
   在带 autofix 时为何消失？是时序差异、还是 autofix 的 `Halt` 抢在崩溃之前？
   **必须给出解释，不得留白。**
9. **【P1】`runtime-errors.jsonl` 为空**：启动期那个"未捕获 Delphi 异常"
   **内容始终未被记录**。报告只说是 `0xEEDFADE`（这是 Delphi 异常帧魔数，不是异常类名）。
   **必须取到异常的类名与消息**，否则"拿掉链条第一环"的修复无法证明是对症而非巧合。

---

## 7. 结论

**根因诊断：通过，质量高，解释力强。**
**修复：方向正确、未清零，退回重修。**
**门禁：实际通过（427/0/0），开发甲自我否定报错方向。**
**新增：autofix 组验收口径失效，开发甲"全绿"的一半证据不成立。**

**工单 WO-20261028-DeepSync-CRASH-013 状态：退回重修（不 CLOSE）。**
