# 证据报告 · 局域网同步任务三缺陷修复（2026-10-25）

> 类型：缺陷修复 WP（非睿智轻量门禁执行记录）
> 范围：`src/core/uSyncEngine.pas` `src/core/uTaskManager.pas` `src/core/uAgentSupervisor.pas` `src/forms/uMainForm.pas` `Tests/TestTaskManager.pas`
> 关联：根目录 `bugfix.md`（2026-10-25 条目）、`docs/CHANGELOG.md` 1.1.3 Fixed（2026-10-25）
> 状态：**未 commit**，待 Code Review 与实机冒烟

---

## 1. WP 契约 brief

| 项 | 内容 |
|---|---|
| 目标 | 修复：①删除实时任务卡死 ②新建任务界面冻结/失败 ③修改后任务无法启动 |
| 范围 | 同步引擎停止/取消路径、TaskManager 更新与释放路径、UI 新建/编辑/快照回退、Agent IPC 超时；不改管道服务器架构、不改单实例互斥量 |
| 验收 | AC1 删除运行中任务有界返回；AC2 新建/编辑不冻结主线程；AC3 修改运行中任务后旧引擎停止、可按新配置重启；AC4 全量测试通过、编译通过 |
| 债务 | 无新增。既有 H2077 Hint 与本次改动无关（`ParseSizeToBytes`/`CanOpenReadShared` 等为存量） |

## 2. 构建证据

环境：Delphi 13.1 Florence（BDS 37.0），DeepBase 契约检查通过。

| 步骤 | 命令 | 结果 | 原始输出 |
|---|---|---|---|
| 主工程 | `msbuild DeepSync.dproj /p:Config=Release /p:Platform=Win64` | `MAIN_EXIT=0`（输出重定向 `.tmp\build` 规避运行中的 exe 占用） | `.tmp/build_verify_20261025.out` |
| Agent | `msbuild DeepSync.Agent.dproj /p:Config=Release /p:Platform=Win64` | `AGENT_EXIT=0` | 同上 |
| 测试工程 | `Tests\build_tests.bat`（dcc64） | `TEST BUILD SUCCESSFUL`，14.72s / 133,990 行 | `.tmp/test_build2_20261025.out` |
| 常规门禁 | `compile_check.bat` 主工程链接失败 | 原因：`DeepSync.exe` 正在运行（PID 26648）占用 `bin\DeepSync.exe`，F2039 属预期；编译阶段无错误 | `.tmp/compile_check_20261025.out` |

> 首次构建曾在 `uSyncEngine.pas(2078)` 产生新 Hint（`ThreadRef` 死赋值，系旧代码被改动后暴露），已随手清除并重建确认。

## 3. 测试证据

### 3.1 新增回归测试（Tests/TestTaskManager.pas）

| 测试 | 断言要点 | 耗时 |
|---|---|---|
| `Test_UpdateRunningLocalTask_StopsEngine` | 修改运行中任务后 `IsTaskRunning=False`、状态转 paused、新路径落库（重启后仍生效） | 2.078s |
| `Test_DeleteRunningRealtimeTask_IsBoundedAndRemovesTask` | 删除运行中实时任务 < 15s、内存与 DB 均移除 | 3.222s |
| `Test_StoppedRealtimeTask_NoFurtherCopies` | 停止后 4.5s 内目标目录文件集合不变（增量循环响应取消） | 6.651s |

### 3.2 TaskManager fixture

```
Tests Found   : 28      Tests Passed  : 28
Tests Ignored : 0       Tests Failed  : 0
Tests Leaked  : 0       Tests Errored : 0
```
原始输出：`.tmp/test_tm_20261025.out`；XML：`.tmp/test_tm_20261025.xml`
（三个新用例 `result="Success"`，见 XML 第 35–37 行）

### 3.3 全量套件（`run_tests.bat`，含 DS-006 完整性门禁）

```
Tests Found   : 418     Tests Passed  : 414
Tests Ignored : 4       Tests Failed  : 0
Tests Leaked  : 0       Tests Errored : 0

[TEST-INTEGRITY] av_crash_log ENDS: 414 passed, 0 failed, 0 errored
[TEST-INTEGRITY] 控制台与日志对账一致 (414 passed / 0 failed)
```
- Ignored 4 条 = 按门禁排除的 `Subprocess/CrossProcess/SlowIntegration` 分类（脚本既定行为）
- `[TEST] WARN: exited with 1` 为脚本已知的 DUnitX 退出码不可信提示，完整性门禁以 crash log 对账为准（PASSED）
- 原始输出：`.tmp/full_suite_20261025.out`；XML：`.tmp/full_suite_20261025.xml`

## 4. 复核要点（供 Code Review）

1. `uSyncEngine.WaitForDebounceExit` 为新公有方法：释放引擎前必须等它返回 True，两处调用（worker 完成路径、`StopLocalTask`）在等不到时选择**泄漏并留痕**——这是有意的取舍，注释已写明（优于 use-after-free）。
2. `TSyncTask.Destroy` 极端路径不调用字段释放而直接 `inherited Destroy`+`Exit`：整个对象泄漏，防抖线程在其自有的有效内存上自然退出。
3. `uMainForm.ShowLocalSyncDialog/ShowEditLocalTaskDialog` 闭包捕获的是拷贝出的 `TLocalTaskData` 记录与局部变量，不引用即将释放的对话框对象（首版曾犯此错，已修）。
4. `TryLoadLocalTasksFromDatabaseSnapshot` 现在的顺序：心跳新鲜 → `agent_snapshot.db`（真实状态）；异常/无心跳 → `deepsync.db`（此时 idle 为真）。
5. IPC 超时 8000ms 的依据：停止等待上界 5s + 引擎兜底等待 5s 的重叠窗口（详见 `uAgentSupervisor.pas` 常量注释）。

## 5. 遗留事项

- 实机 GUI 冒烟（新建→启动→改→启动→删除）需人工执行，步骤见 `bugfix.md` 2026-10-25 条目末尾
- `langs/` 未新增键：本次仅使用既有键 + 两条英文日志文本（`Main.UI.ActionBusySkipped` 走 `Tr` 缺省回退，可在下次语言包生成时补译）
