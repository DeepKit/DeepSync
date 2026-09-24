# WO-20260924-DeepSync-OPT-001 — 本机同步停摆 / 进程生命周期 缺陷处置与遗留项

> 提出：2026-09-24 · 关联提交：`d1251eb`、`1afd404` · 状态：DS-001 / DS-002 / DS-006 已修并验证，
> DS-003 ~ DS-005 待执行

本工单覆盖 DeepSync **自身代码**的缺陷。姊妹工单：
`WO-20260924-DeepBase-优化工单.md`（依赖库）、`WO-20260924-i18n-优化工单.md`（语言包）、
`RUIZI-优化工单-20260923.md`（睿智工作流与会议系统）。

---

## DS-001 · P0 · 已修 `d1251eb` · 存量库加列不递增 schema 版本 → 本机同步任务整批静默停摆

**机制**：`TSyncDatabase.EnsureSchemaReady` 用 `PRAGMA user_version < OMNISYNC_DB_SCHEMA_VERSION`
决定是否重跑 `CreateTables`，而 `CreateTables` 里**所有** `ALTER TABLE ... ADD COLUMN`
都挂在这个闸门后面。`f97f0f3` 给 `sync_tasks` 加了 `use_default_excludes` 却没递增常量
（两边都是 1）→ 存量库的 ALTER 从未执行。

**危害不是"少一列"而是全停**：`GetSyncTask` / `GetAllSyncTasks` / `GetEnabledSyncTasks`
三条 SELECT 都显式引用该列，缺列即抛 `no such column`；`GetAllSyncTasks` 的异常被
`TTaskManager.LoadLocalTasks` 的 `except` 吞掉，`FLocalTasks` 留空 —— 本机同步任务一个都不跑，
只在日志留一行 WARN。`RestorePersistedLocalTasks` 是既有本地任务唯一的自动启动路径。

**修复**：常量 1 → 2，并在常量定义处写清"加列必须同步递增"。

**验证**（活库 `data/DeepSync.db`，修复后实测）：

| 检查项 | 结果 |
|--------|------|
| `PRAGMA user_version` | 2 |
| `PRAGMA table_info(sync_tasks)` | 含 `use_default_excludes BOOLEAN` |
| 三个任务 68/172/196 | `is_enabled=1`、`auto_resume=1`、`use_default_excludes=1` |
| `sync_history` 最新 | 172 于 2026-09-24 11:01:18 扫描 54788 文件 success；196 于 11:07:07 扫描 9031 success |

回归测试 `Tests/TestSyncSchemaUpgrade.pas`：伪造缺列 + `user_version=1` 的存量库，
重连后断言回填为 1、版本 ≥2，且 `GetAllSyncTasks`/`GetEnabledSyncTasks`/`GetSyncTask` 不再抛。

### 遗留规则（需进 CI / 检查单）
改 `CreateTables` 里任何既有表结构 → 必须同步递增 `OMNISYNC_DB_SCHEMA_VERSION`。
建议加一条脚本校验：扫描 `CreateTables` 的 `ALTER TABLE` 数量与常量注释中的说明是否一致，
或至少在 `docs/Testing.md` 的清单里固化这一项。

---

## DS-002 · P0 · 已修 `1afd404` · syncthing `Stop` 只杀父进程 → 孤儿子进程占死端口与 home

**进程模型（探针实证，勿再从代码推断）**：`syncthing.exe` 启动后会 **re-exec 一个同命令行的
子进程**，父子都加载同一 exe、都持有 `--home`，**真正 listen GUI 端口的是子进程**，
`CreateProcess` 返回给我们的是父进程。

**证据**（隔离 home + GUI `127.0.0.1:45999`）：

| 步骤 | 结果 |
|------|------|
| 启动 | 父 `61692` / 子 `31096` |
| 只杀父进程 61692 | `127.0.0.1:45999` 仍 `Listen, OwningProcess=31096` |

**后果是自锁的**：下一次 `FindSyncthingProcess` 把孤儿认成"已有实例"挂上去，
`FOwnsProcess=False`，`Stop` 直接空操作返回 True —— 用户再也停不掉 syncthing，
`Restart` 也不会真重启，只是重新附加上去。

**修复**：`Stop` 的强制分支在杀父之后调用新增的 `TerminateProcessTree(ProcessID)`
—— 先用 TlHelp32 快照收子孙（父一退出就无法再推导父子关系），再逐个
`PROCESS_TERMINATE` + `WaitForSingleObject`。优雅分支走 REST `/rest/system/shutdown`，
实测本身就会同时收掉父子两个，不重复处理。

**验证**：`forced` / `graceful` 两条路径各跑一轮隔离探针，
同 exe 路径的 syncthing 进程数均为 0、端口释放；生产实例（`home=data\syncthing-config`，
端口 8384，pid 45164/46664）全程未受影响。
门禁：`run_tests.bat` 412 found / 408 passed / 0 failed / 0 errored，
`av_crash_log.txt` 有 `=== TESTING ENDS ===` 且 0 条 HANG，无临时目录漏水。

**运维注意**：杀 syncthing 孤儿前必须区分生产实例。生产那对 home 是
`data\syncthing-config`、端口 8384，GUI 会 legitimately 复用它。
判断"停干净了没有"只能看端口（`Get-NetTCPConnection -LocalPort <port>`），
**进程列表会骗人**——父进程没了不代表端口释放了。

---

## DS-003 · P1 · 部分修 · 测试套件会挂死，且被杀时静默漏水

**现象**：TestSyncthingManagement 的 `Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig`
会真起 syncthing（隔离 home + 随机 GUI 端口），历史上 22+ 次卡死。每次现场都一致：
`stage.txt` 停在 `before-manager-free`、`av_crash_log.txt` 有 `>>> BEGIN` 无结果、
临时 syncthing 子进程存活。E:\temp 曾积 23 个 `DeepSync_RemoteTask_*` 目录。

**已做**：
1. `Tests/DeepSyncTests.dpr` 加**全局无进展看门狗**：5 分钟无 `OnBeginTest`/`OnEndTest`
   进展就写 `<<< HANG: <用例全名>` + `Logger.GetMemoryLog` 尾部，然后
   `TerminateProcess(GetCurrentProcess, 99)`。实测最慢正常用例 53 s，阈值有 6 倍余量。
2. 该用例 teardown 改为删除带重试 + **断言临时目录真的消失**，漏水从静默变红灯。
3. 已清理 23 个泄漏目录与对应孤儿进程；当前残留 0。

**未根因**：挂死在 `TTaskManager.Destroy` 内某处。加看门狗线程后两种配置都不再复现，
属时序敏感竞态。**下一步**：把 `ReleaseSyncthingWarmupThread`（`uTaskManager.pas:1022`）
与 `ReleaseLocalWorkerThread`（`uTaskManager.pas:1573`）的无超时 `WaitFor` 改成有超时，
并给 `Destroy` 的每个阶段补 `DestroyStage` 留痕（字段已在，30 处调用点可参考）。

**验收**：连续 5 次 `run_tests.bat` 全绿且 0 条 HANG；期间 E:\temp 不新增
`DeepSync_RemoteTask_*` 目录。

---

## DS-004 · P1 · 未修 · 强制终止路径没有回归测试

DS-002 目前只靠**手工隔离探针**验证，仓库里没有自动化用例。优雅路径被既有用例的
"临时目录必须消失"断言间接覆盖（surviving child 会锁住 exe 镜像导致删不掉目录），
**强制路径完全没有覆盖**。

**建议**：在 `Tests/TestSyncthingManagement.pas` 加一条用例，用与探针相同的手法让
`TryGracefulShutdown` 失败（把 `GUIAddress` 指向没有监听的口岸），再断言 `Stop` 之后
同 `--home` 的 syncthing 进程数为 0。注意该 fixture 有 DS-003 的挂死风险，必须在
看门狗已落地之后再加。

---

## DS-005 · P2 · 未修 · `auto_resume` 会被 latch 成 0 且界面无开关

`SetLocalTaskResumeState(TaskID, False)` 在恢复失败 / 改禁用 / 删除 / 取消 /
实时模式未激活时都会置 0，而界面上没有 AutoResume 开关 —— 一旦被 latch，任务永久 idle，
只能改库或重启后手动点开始（`代码同步` id 68 就是这样停的）。

**建议**：二选一 —— ①在任务卡片/设置里暴露 AutoResume 开关；②把 latch 收敛为
"仅用户显式操作才置 0"，其余路径保留 1 并在日志说明为何没自动恢复。
优先级低于 DS-003/DS-004，但它是"任务莫名停了"类投诉的第二来源。

---

## DS-006 · P2 · **已修** · 门禁绿灯判据依赖人工，控制台摘要会说谎

DUnitX 控制台摘要与 `run_tests.bat` 的退出码**不能**证明"跑完了"：挂死时 runner 被外部
杀掉，退出码同样可能是 0 或超时，而没有任何一条用例标记失败。
唯一可靠依据是 `bin/Win64/Debug/av_crash_log.txt` 里出现 `=== TESTING ENDS: ... ===`。

2026-09-24 我曾把一次其实挂在 TestSyncthingManagement 的运行报成"503 passed"。

**修复**：新增 `scripts/check_test_integrity.py`，`run_tests.bat` 开跑前把
`av_crash_log.txt` 复制成 `av_crash_log.prev.txt` 当区间边界（日志是追加写的，
不做边界就会拿上一轮的 ENDS 行给本轮挂死放行），跑完后只校验本次新增尾部，三项全过才算绿：

1. 新增区间内出现 `=== TESTING ENDS:` —— 证明这一轮真的跑到了汇总
2. 新增区间内不出现 `HANG:` —— 证明没被无进展看门狗掐掉
3. ENDS 行的 passed 数与控制台 `Tests Passed` 一致 —— 证明看到的数字是同一次运行

`run_tests.bat` 现在把测试输出重定向到 `_test_console.log` 再回显，并**显式 `exit /b 1`**
（否则前面的 `echo` 会把 errorlevel 清成 0，CI 拿到假绿灯）。
顺带修掉一个既有洞：以前 `run_tests.bat` 即使有用例失败也返回 0。

**验证**：脚本 7 组用例（正常 / 挂死无 ENDS / 看门狗 HANG / 零新增 / 用例失败 /
数字不一致 / 无参数）逐条验证退出码；随后整跑门禁一次，
`412 found / 408 passed / 0 failed / 0 errored` + `TEST-INTEGRITY 对账一致` + `EXIT=0`。

**与 DS-003 的关系**：DS-003 让挂死从"无限挂起 + 静默漏水"变成"5 分钟红灯 + 现场日志"，
DS-006 让这个红灯一定传导到退出码。两者互为兜底，缺一个都还能被骗过去。

---

## 建议执行顺序

1. ~~DS-006~~（已完成：`scripts/check_test_integrity.py` + `run_tests.bat` 显式退出码）
2. DS-003 收尾（有超时的 `WaitFor`，根因定位）
3. DS-004（强制路径回归测试）
4. DS-005（AutoResume 可见性）
5. DS-001 的规则固化（检查单 / CI）
