# WO-20260924-DeepSync-OPT-001 — 本机同步停摆 / 进程生命周期 / 界面与 i18n 缺陷处置与遗留项

> 提出：2026-09-24 · 关联提交：`d1251eb`、`1afd404`、`dd07ce4`、`5a3933c`、`32b6c2e`
> 状态：DS-001 / DS-002 / DS-006 / DS-007 / DS-008 / DS-008-a 已修并验证，
> DS-003 / DS-004 / DS-005 / DS-009 待执行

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

## DS-007 · P1 · **已修** `dd07ce4` · 主窗体不能拖边界缩放，且部分控件不随窗口重排

**现象**：老板 2026-09-24 提问"主窗体我为什么不能拖动边界修正它的大小"。
查证结果是窗口**根本没有可拖的边框**：`uMainForm.pas` 的 `FormCreate` 里写死了
`BorderStyle := TFmxFormBorderStyle.Single`。FMX 的 `TFmxFormBorderStyle`
取值是 `(None, Single, ToolWindow, Sizeable)`，其中 `Single` 就是"固定大小、无
`WS_THICKFRAME`"，`Sizeable` 才是可缩放。四个边框都被拖不动是**设计写死**，不是 DWM 坏了。

**证据**（探针改前 / 改后各抓一次 `GetWindowLong(GWL_STYLE)`）：

| | style | WS_THICKFRAME | WS_MAXIMIZEBOX |
|---|---|---|---|
| 改前 | — | False | False |
| 改后 | `0x16CF0000` | True | True |

`MoveWindow` 到 1360x900 / 1000x700 / 1280x820 / 780x600 全部精确生效；
请求 300x200 被 `Constraints.MinWidth/MinHeight` 夹到**正好 720x540**（下限）。

**但单纯改 BorderStyle 会露出第二个问题**：一批控件是绝对定位 + 写死宽度的，
`Align` 帮不上忙 —— 窗口一变宽它们就停在原地留出空白，一变窄就越界或被下一个控件盖住。
所以同时做了两件事：

1. `RelayoutAdaptiveControls`：`OnResize` 时按当前宽度重算顶栏状态标签宽度、
   任务面板三个按钮/摘要、机器状态摘要、日志面板按钮排布，
   以及功能引导页的整套卡片（卡片是 `CreateFeatureIntroPage` 建时按当时页宽生成的，
   窗口变了必须连卡片里的标题/正文一起拉宽）。
2. 在 `EnsureMachinePageCreated` / `EnsureRemoteSyncPageCreated` / `EnsureLogPageCreated` /
   `EnsureFeatureIntroPageCreated` / `ApplyDeviceViewMode` 之后各补一次调用 ——
   这些页面是**懒加载**的，建页时的窗口宽度才是当时生效的宽度。

**顺带修掉一个隐藏 bug**：`OverlayRegion`（快速传送浮层）常驻 `LayoutRoot` 且
不可见期间 **FMX 不做 align 计算**，尺寸还停在设计期值；窗口被拉大后
`FQuickTransmitFrame.Position.Y := OverlayRegion.Height` 用的就是旧值，
浮层会偏出可视区。修复是在置 `Visible := True` 时把 `Align` 在 `None`/`Client`
之间切一次强制重算。

**FMX 语义备忘（探针实证，勿再从代码推断）**：`FMX.Types.pas` 的 `AnchorAlign`
数组把 `alTop` 映射为 `[akLeft, akTop, akRight]`，所以 `Align=Top/Bottom` 的控件
**确实**会跟着窗口拉宽 —— 但**仅在可见时**。不可见的控件会被 align 阶段整个跳过。
本次探针枚举 `LayoutRoot` 全部子控件，可见的（RectBackground / FMainTabs / StatusBar /
LayoutTopBar）宽度全部正确跟随，不可见的（ScrollBoxDeviceFlow / LayoutLog /
OverlayRegion / 一个无名矩形）全都是设计期旧值。

---

## DS-008 · P1 · **已修** `5a3933c` · i18n 导入通道按 ANSI 代码页写库，把 emoji/阿拉伯/泰文全写成 `??`

**现象**：界面上成片出现 `??` 之类的文字。

**根因不在语言包**：19 个 ini 包本身完好（UTF-8 BOM、非 ASCII 全在）。
问题在 `uLanguageImporter.pas` 的**写库通道**：FireDAC 对未声明类型的命名参数会推断
`DataType = ftString`（**ANSI**），`TFDParam.SetAsString` 会拿 Delphi 的 Unicode 串
走一遍本机代码页转换（本机 CP936），**每一个无法映射的 UTF-16 码元都被换成 `?`**。

| 文本 | CP936 下结果 |
|------|------|
| 中文 | 活着（CP936 覆盖 GBK） |
| emoji（每对代理项 → 2 个 `?`） | `??` |
| 阿拉伯 / 泰文 | `??????` |
| 越南语声调（`Đồng`） | `??ng` |
| 葡萄牙语 `ç`（`Sincronização`） | `Sincroniza??o` |

**危害面**：20 个语言包里只有 en-US 恰好全 ASCII 逃过；zh-CN 中文能活，
所以国内环境几乎看不出问题，**但所有非中文用户的界面是残废的**。

**修复**：入库前显式 `Query.ParamByName('TranslatedText').DataType := ftWideString;`
并改用 `AsWideString` 赋值。

**第二个问题：指纹闸门会挡住自愈**。`ImportLanguageFiles` 会比对 `i18n.LangsHash`
指纹，指纹不变就跳过导入 —— 也就是库已经被写坏了，重装/重启也修不回来。
因此新增 `--force-i18n-import` 开关（`DeepSync.dpr`，走 `HasSwitch` 辅助函数），
强制走导入通道。

**验证**：活库 `DeepSyncConfig.db`（仓库根，经 `bin/root.txt` 解析）跑
`bin\DeepSync.exe --force-i18n-import`：

| 检查项 | 修复前 | 修复后 |
|--------|--------|--------|
| I18nTexts 总行数 | — | 20265 |
| 含 `?` 的行数 | 7835 | **108** |
| 含 `??`（成对，即损坏特征） | 大量 | 0 |
| 💡 emoji（20 包抽样） | 无 | 20/20 在 |
| `i18n.LangsHash` | `8cb5c0e4…` | `8cb5c0e4…`（未变，符合 force 路径预期） |

残留 108 行逐条核对**全部是合法的疑问句**（如 "确定要删除吗？"），不是损坏。

**还剩一处小翻译缺口**（非本次损坏）：zh-CN 有 2 行译文本身就是英文原文
（`DeviceManager.ConfirmRemove`、`RemoteCommand.AddDeviceMessageFmt`），
是漏翻不是被 `?` 吃掉，已记录待补。

回归测试 `Tests/TestLanguageImportEncoding.pas`：①
`Test_NonAsciiText_SurvivesImport_CharacterForCharacter` —— 用
`'🏠 局域网同步 ⚠️ 🖥 ทดสอบ مزامنة Sincronização Đồng bộ'` 走一遍导入再逐字符读回；
②`Test_Reimport_RepairsRowsPreviouslyWrittenAsQuestionMarks` —— 先把串写成
`'?? 局域网同步 ??️ ?? ?????? Sincroniza??o ??ng b?'` 模拟损坏态，再跑 force 导入断言修回。

### **DS-008-a · 契约测试自己差点变成假绿（commit `32b6c2e`）**

写完回归测试后编译报了两条 `W1057 Implicit string cast from 'AnsiString' to 'string'`，
指向 `PROBE_VALUE` / `DAMAGED_VALUE` 两个常量。根因：**`Tests/TestLanguageImportEncoding.pas`
没有 UTF-8 BOM**，dcc 按本机代码页（CP936）解析字符串字面量。

**这是本工单要防的那类损坏的镜像，而且更阴**：
emoji 代理对在字面量阶段就被 CP936 拆成别的字符 → `Ini.SaveToFile(UTF8)`
把这个坏串写进 ini → 导入读回来还是那个坏串 → 两边相等 → **断言"通过"**。
一条本该守护 Unicode 保真的契约测试，实际在守护 garbage-in garbage-out。

**判定线索就是那两条 W1057**：只要字符串字面量被推断成 `AnsiString`，
这个文件里的非 ASCII 就已经不可信了。补 BOM 后字面量变成真 Unicode，
**测试仍然全绿**——这才证明往返是真的被验证过，而不是两边一起烂。

**BOM 规矩（此前只对 `.ps1` 有 pre-commit 门禁）**：

| 文件类型 | 要求 | 现状 |
|----------|------|------|
| `langs/*.ini` | 必须 UTF-8 + BOM | 已有 `scripts/i18n_audit.ps1` 逐包门禁 |
| `*.ps1` | 必须 UTF-8 + BOM | 已有 pre-commit 门禁 |
| **`*.pas`（含非 ASCII）** | **必须 UTF-8 + BOM** | **无门禁，本次踩中** |

**建议**：把 `.pas` 也纳入 pre-commit 编码门禁（扫"能 UTF-8 解码且含非 ASCII 但无 BOM"），
或在 `compile_check.bat` 里对 W1057 设为零容忍。全仓现存 **2 处同类存量债**：
`src/core/uTaskContracts.pas`、`Tests/TestSyncSchemaUpgrade.pas`。

**注意**：活配置库是**仓库根**的 `DeepSyncConfig.db`（`bin/root.txt` 指向
`D:\_Progs\02Business\DeepSync\`），**不是** `data/DeepSyncConfig.db`（那是 2026-05-04 的陈旧件）。

---

## DS-009 · P2 · 未修 · runner 退出码恒为 1（`Warning` 结果类型无计数分支）

**现象**：测试全过（0 failed / 0 errored），`run_tests.bat` 仍返回退出码 1。

**这是既有缺陷，不是本次改动引入的**：把新测试从 `.dpr` 里摘掉重跑，
仍是 `412 found / 408 passed / 0 failed / 0 errored` + 退出码 1。

**根因**：DUnitX 的 `TTestResultType = (Pass, Failure, Error, Ignored, MemoryLeak, Warning)`，
`TDUnitXRunResults.RecordResult` 里 `FAllPassed := False` 的判据是
"结果不在 `[Pass, Ignored]` 内"，而**计数器的 `case` 没有 `Warning` 分支** ——
于是 Warning 既让 `AllPassed=False`（最终 `System.ExitCode := EXIT_ERRORS`），
又在控制台摘要里完全不显示，形成了"看不见任何失败却非零退出"。

**影响**：CI 上无法用退出码判绿只能靠解析数字；本地反复确认"是不是我改坏了"。

**建议**：在 `run_tests.bat` 或 `check_test_integrity.py` 里把判据显式改为
"控制台 `Tests Failed` + `Tests Errored` 均为 0 **且** 有 `=== TESTING ENDS:` ===`"，
不再看进程退出码；或在计数器 `case` 里补 `Warning` 分支让它显形。

---

## 建议执行顺序

1. ~~DS-006~~（已完成：`scripts/check_test_integrity.py` + `run_tests.bat` 显式退出码）
2. ~~DS-007~~（已完成 `dd07ce4`）
3. ~~DS-008~~（已完成 `5a3933c` + 活库已修复）
4. ~~DS-008-a~~（已完成 `32b6c2e`；BOM 门禁推广见下）
5. **DS-008-a 的门禁推广**：把 `.pas`（含非 ASCII）纳入 pre-commit 编码门禁，
   或 `compile_check.bat` 对 `W1057` 零容忍。顺带修 `src/core/uTaskContracts.pas`
   与 `Tests/TestSyncSchemaUpgrade.pas` 两处无 BOM 存量债。
6. DS-009（退出码判据，小改，建议与 DS-003 一起）
7. DS-003 收尾（有超时的 `WaitFor`，根因定位）
8. DS-004（强制路径回归测试）
9. DS-005（AutoResume 可见性）
10. DS-001 的规则固化（检查单 / CI）
