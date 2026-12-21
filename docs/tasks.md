# DeepSync 当前待办

**版本**: `v1.1.3-dev`
**更新日期**: `2026-09-26`
**说明**: 已完成工作归档见 `docs/history.md`（含 Phase 113-115：scan CLI 全链、远程同步封版审计修复、DeepBase i18n 深度集成）；已修缺陷见 `docs/bugfix.md`（#178 起）。

## 当前状态

- ✅ 远程同步封版审计：4 项缺陷（2 致命 + 2 重要）已修复并构建验证（`dcb9da0`）
- ✅ 远程同步列表一致性（旧 #6）：`TTaskManager.RefreshRemoteTasksFromSyncthing` 每次取列表都以 Syncthing folder 为真相源对齐 — folder 被外部暂停→`otsPaused`、folder 已不存在→`otsError` 诚实可见（不删条目）、外部新建 folder 自动入列
- ✅ 删除远程任务二次确认（旧 #7）：`uMainForm.pas` `HandleRemoteTaskDeleteClick` 删除前 `TSimpleConfirmDialog` 说明会从 Syncthing 移除共享文件夹
- ✅ 任务数据契约下沉（WO-20260922-0276）：`TLocalTaskData`/`TRemoteTaskData`/`TCloudTaskData` 唯一定义于 `src/core/uTaskContracts.pas`，3 个 form 单元零重复定义
- ✅ file_states 死数据两段式清理：`PreviewExcludedFileStates`（只读）+ `DeleteExcludedFileStates`（`(task_id, file_path)` 双键幂等）
- ✅ 构建链自包含 + CI 修复（WO-20260922-0276 收尾）：`scripts/env/delphi-13.1.bat` 收进入库，`build.bat`/`run_tests.bat` 位置无关 + fail-fast，CI 重写（见 `docs/bugfix.md` #196-#200）
- ✅ 测试套件（2026-09-26 复跑，**此前 #206-#210 期间的门禁结果是无效的**）：gated 分类 **411 passed / 0 failed / 0 errored / 4 ignored**；`TestAgentIPC` Subprocess **13/13**（Debug 重建后单独复跑）
  - 注：gated 分类用 `-e:Subprocess,CrossProcess,SlowIntegration` 排除三类；`-e:` 在 DUnitX 里是 **exclude**（`-i:` 才是 include）。三个分类需单独跑，见下方"测试分类说明"
  - 注：`DeepSyncTests.exe` 在**有 ignored 用例时退出码恒 1**（0 ignored 时退出 0，已实测三种组合验证相关性），`run_tests.bat` 的完整性校验以 `av_crash_log` 的 `TESTING ENDS` 为真相源，不依赖退出码，故门禁最终返回 0
- ✅ v1.1.3 封版准备（2026-09-25，`e0b0ee2`）：三件产物 `FileVersion=1.1.3.0`；新增 `scripts/package.ps1`（白名单打包 + 进程锁 + 版本校验 + HEAD 新鲜度 + 禁止产物扫描）；重写 `scripts/create_release.ps1`（去明文 PAT / tag+repo 派生 / 默认 draft / `-DryRun`，已从 .gitignore 放行）；GUI 补落盘日志通道（`data\gui-runtime.log`）；解压实机冒烟做过一轮（见 `docs/WO-20260925-DeepSync-封版优化工单.md` §6）
- 🔶 **待办**：修复 bugfix.md #206/#207/#208、双端 smoke（需第二台机）、发版验证、HB 换脸计划（见下）
- 🔴 **2026-09-26 发布前架构核查**：发现并修复两个 P0（`docs/bugfix.md` #209/#210）
  - **#209 ScreenAgent 在 1.1.3 发货包里启动即死**（P0，已修）— `DeepSync.ScreenAgent.dpr` 的 uses 链够不到 FireDAC SQLite 驱动单元，链接器把驱动裁掉，`UB.Initialize` 按驱动 GUID 找不到 object factory 即退出（exit 1），命令管道从未创建。**发货包里的 exe 与 `bin\Win64\Release\` 逐字节相同，屏幕共享在 1.1.3 包里完全不可用。** GUI/Agent 是靠业务单元（`uMainForm` / `uAgentSnapshotStore`）偶然拿到驱动的，只有 ScreenAgent 的 uses 链上没有一个碰数据库的单元。修后 `TestAgentIPC` Subprocess **13/13 通过**（修前 8/13）。
  - **#210 `run_tests.bat` 门禁自身假绿**（P0，已修）— `bb1515f`（专门为"堵住假绿灯"而写的 DS-006 硬校验提交）在中文 REM 注释里夹带 ASCII 双引号，cmd.exe 引号解析错位，批处理在调用 `DeepSyncTests.exe` 之前就中止：退出码 0、零测试输出、无 `TESTING ENDS`。**那之后所有"全量 406/0/0"的结论都不成立。**
  - 两者的共同根：门禁 `-e:Subprocess,…` 排除了唯一能在本机抓到 #209 的测试分类（DUnitX `-e:` = exclude）。**门禁绿着，功能死着** — 分类修正与哨兵化见 WO §7.3（未实施）。

## P0 HB 换脸计划（FMX 路线）

> 本产品是 HB-FMX 孪生库的头号验证场。支付后端 deepkit.top 在线、4 SKU 已注册、微信 QR 流程已通——换脸是变现前最后一块拼图。（原根目录 `tasks.md`，2026-08-24 归档于此）

- [ ] 前置：确认 DeepBase.FMX.HB.* 就绪（FMX.Skia 内置单元路线）
- [ ] 主题：沧海蓝·亮（暗色继承）；密度：舒适为主 / 笔记本紧凑可选
- [ ] Free/PRO 升级对话框 → THbDualButton（PRO ¥99 终身/¥29 年付，A005 价表零冲突）
- [ ] 同步进行态 → THbSkeleton + THbProgressRing；配对成功/冲突提示 → THbToast
- [ ] 设备/任务看板 → THbCard + THbListRow；屏幕协作入口 → THbChip
- [ ] ⚠️ 禁区：RSA 本地验签 Licensing、支付回调处理逻辑不动，只换呈现层
- [ ] 验收：五态回归 + DPI 三档 + dcc64(37.0) 零 Error 零 Warning；v1.1.3 发布包带新 UI

## 已知未闭合项（跨线，需老板/运维处理）

- ~~**DeepBase 私有依赖未 vendored 亦无 submodule**~~ — **2026-09-24 裁定**：保持单一下载 + 契约显式化，不 vendored 不 submodule（30+ 兄弟项目共享，见 `docs/bugfix.md` #201-#205）。
- ⚠️ **DeepBase/DeepSync `.git/config` 的 origin URL 曾内嵌明文 GitHub PAT** — 已于 2026-09-24 剥离，凭据改由系统 GCM 托管。**该 PAT 仍应轮换**（曾以明文存在，可能已进备份/同步盘）。
- 📤 **DeepBase 自身缺陷已单独立单**（2026-09-24）— `docs/WO-20260924-DeepBase-优化工单.md`，7 项（P0×3/P1×1/P2×3）+ 2 条失实陈述更正。核心：共享库工作树带 7 个安全/授权单元未提交改动、无有效发布版本（540 commits 无版本）、`upgrade/delphi-13` 是 403 提交死分支却被写进过 DeepSync CI。转交老板 → DeepBase 侧 AI 处置，DeepSync 侧不代改。
- 📤 **DeepBase FormStateHelper 缺陷**（2026-09-25）— `DeepBase.FMX.FormStateHelper.SetParent` 的 `Value.Root` 对顶层窗体恒为 nil，运行时钩子永不安装（静默失效）。已由 DeepSync 侧 `uFormStateBinder` 绕过，详见 `docs/WO-20260925-DeepBase-集成评估.md` §5 DBX-001。DeepBase 为 30+ 项目共享框架，**不代改**。
- 📤 **Ruizi 工作流缺陷**（2026-09-25）— `docs/RUIZI-优化工单-20260925.md`，8 项新缺陷（P0×2/P1×3/P2×3）+ 9-23 四项复测未修。**P0：`contracts.py` 缺 `model_identity_matches` 致会议后端整体不可用（自 9-20 起红 5 天，Ruizi 自身 9 个测试文件连收集都过不了）**。属跨线治理资产，**不代改**。
- 📤 **Ruizi 治理链缺陷（2026-09-26，新增 WO-20260926-RUIZI-OPT-003）** — `docs/RUIZI-优化工单-20260926.md`，5 项新缺陷（P0×1/P1×3/P2×1）。**P0 RUZ-030：门禁可以自己成为假绿来源，且全链没有"门禁真的执行过"的哨兵**（实证：DS-006 那个专为堵假绿灯而写的提交，自己制造了退出码 0 / 零输出 / 零执行的假绿，此后所有"全量 406/0/0"结论作废）。另：编码门禁的修复指引指向不存在的 `D:/_Progs/DeepFlow`（RUZ-028）；`[一-鿿]\?` 误伤合法中英混排文档且 hook 跨仓生效而规则不在各仓可见（RUZ-029）；`.bat` 必须纯 ASCII 无 BOM、与 `.ps1`/`.pas` 必须带 BOM 相反，存量 3 个 `.bat` 仍带中文 REM、含门禁关键路径上的 `scripts/env/delphi-13.1.bat`（RUZ-031）。属跨线治理资产，**不代改**。
- ✅ **快路径边界已裁定**（老板 2026-09-26："可以走快路径"）— 原 RUZ-026"待老板裁定"项关闭。边界：可逆 + 有门禁/冒烟实证的发布准备类工程可走快路径，不必走 Pipeline/SPW 发证；不可逆动作、发布、凭据、跨主线仍按三条件上报。
- ⚠️ **GUI 无落盘日志**（2026-09-25 发现）— `uLogger` 默认 `Targets=[ltDebugOutput]`，GUI 145 处调用点全进内存环，Release 下零落盘。此前"文件子系统是死代码"的说法**是错的**（Agent 与 Scan CLI 都在用）。修复方案见 `docs/WO-20260925-DeepBase-集成评估.md` §3.1.3（I-1）。
- 🔴 **Agent syncthing 预热失败即硬故障陪葬**（2026-09-25 冒烟发现，bugfix.md #206，P0）— 被 GUI 托管时以 10 秒周期 `exit code 216`（Delphi RTL GPF）退出并被重新拉起，无限重启循环。全程无异常 / 无 WER / 无 unhandled 日志。根因是 syncthing 起不来时 agent 跟着死。**该缺陷被开发环境掩盖**：dev syncthing 自 2026-09-18 起常驻占用 8384，预热逻辑按端口识别已有实例而"假装成功"。详见 `docs/WO-20260925-DeepSync-封版优化工单.md`。
- 🟠 **Agent TRACE 全量丢失**（bugfix.md #207，P1）— `AppendAgentRuntimeTrace` 绕过 uLogger 直写同一日志、异常被裸吞，4 条 TRACE 一行不落。这是 #206 无法从日志定位故障点的直接原因（缺陷掩盖缺陷）。
- 🟠 **日志按 CP936 落盘且无 BOM**（bugfix.md #208，P1）— 非中文语言现场日志不可读；与 i18n 写库 ANSI 同病根，建议同批处理。
- ❓ **睿智工作流使用边界待裁定**（2026-09-25）— 本轮封版准备工作由主模型按"快路径"直做，未走 Pipeline/SPW 发证。是否满足老板"使用睿智工作流完成开发"的指示，需老板裁定哪类发版工程可走快路径。见 `docs/WO-20260925-DeepSync-封版优化工单.md` §5 RUIZI-NEW-2。

## P1 验证与发版

- [x] 打包：`scripts/package.ps1` 已交付并验证（白名单 / 进程锁 / 版本校验 / HEAD 新鲜度 / 禁止产物扫描），产物 `dist\DeepSync-1.1.3.0-win64.zip` 62.1 MB
- [x] 解压实机冒烟（单机半边）：干净目录首启，`root.txt` / `*Config.db` / `data\` 自动创建，i18n 导入 20013 条且二次启动按指纹跳过，`gui-runtime.log` 落盘正常
- [x] **2026-09-26 三件产物逐件启动核查**（#209 修复后）：GUI / Agent / **ScreenAgent** 均能启动，三件 `FileVersion=1.1.3.0`。此前只核查了前两件，ScreenAgent 从未被真正启动过
- [ ] 重新打包 + 重跑解压实机冒烟（#209/#210 修完后的那一轮，尚未做）
  - 🔴 **打包前必读（2026-09-26 新增）**：`bin\DeepSync.exe` / `bin\DeepSync.Agent.exe` 当前是 **Debug 构建**（88 MB / 57 MB，05:36 被 `build_all.bat` Debug 覆盖），而打包器白名单消费的正是这两个路径 → **必须先 `build_all.bat Release Win64` 重建，否则会静默发货体积翻倍的 Debug exe**（见 `docs/bugfix.md` #212）。`scripts/package.ps1` 已加 PE `.debug` 节检测，Debug 产物会被拦下报错。
- [ ] **Syncthing 双端 smoke：需第二台机器，本机无法完成 —— 如实标注为未验证。** 启动外部进程获取设备 ID、刷新设备列表、创建 / 删除共享文件夹；验证远程启动删除 / 暂停状态在第二次进入时的变更行为
- [ ] 完整 GUI smoke：设置页面、Syncthing 进程管理、启动/关闭等进程；确认 watcher 异常时能自动恢复
- [ ] 修复 bugfix.md #206/#207/#208 后重打三件产物 + 重跑 `run_tests.bat` 门禁 + 重跑解压冒烟
- [ ] **PAT 轮换**（旧 `create_release.ps1` 明文 PAT + 两仓 origin 曾内嵌 PAT）— 运维动作，等老板安排

## 测试分类说明

测试按 Category 分组，参考 `run_tests.bat` 只能跑部分 fixture：
- **Subprocess** — TestAgentIPC 全部 13 个单元测试（需要启动 DeepSync.Agent/ScreenAgent 子进程）
- **CrossProcess** — TTestRelayBridgeIntegration 的 17 个测试（需要两台机器或硬件）
- **RelayIntegration** — TTestRelayBridgeIntegration 的 11 个测试（Relay 可部署测试）
- **FMX** — TTestSyncScreenShare 的 4 个 FMX 视图测试（控制台模式下可能卡住）
- **SlowIntegration** — TestScreenShare 需要 fixture（需要两台机器或硬件）

本地可运行测试：
```bat
DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
```

## 重要注意事项

- ~~`DeepBase.DB.DoQry.pas` 在 `DeepBase\Core\` 与 `DeepBase\Persistence\` 各一份~~ — **2026-09-24 实测已不成立**：`Core\` 下无此单元，仅 `Persistence\DeepBase.DB.DoQry.pas` 一份（历史上可能重复，现已收敛）
- ~~`DeepBase.Unlock.pas` 在 `DeepBase\Core\` 与 `DeepBase\Features\` 中有重复~~ — **2026-09-24 实测已不成立**：`Core\` 下无此单元，仅 `Features\DeepBase.Unlock.pas` 一份
- 改 truth-source（`DeepSyncConfig.db` / `config.xml`）前必先停 DeepSync.exe / Agent；运行中 Syncthing 会覆盖 config.xml，必须走 REST API

## DeepBase v2 更新及安全集成指南（master @ 2758b183 · 2026-12-21）

- **唯一真源**：`D:\_Progs\02Business\DeepBase`（`master @ 2758b183`；6 个历史外置 worktree 已卸载，39 个旧 `IntentClarification*` 僵尸文件已物理清除）。
- **五大已封版白名单能力包**（均过 `13/13` 包 `0 warning`、Hyper-V 四机池实测及异族 H5 盲审）：
  1. **会意懂我 ICS 套件 + W3.5 窄契约**（`DeepBaseCore.dpk` / `DeepBaseVCL.dpk`）：`Core/DeepBase.ICS.{Contracts,Baton,Dependency,EventRecord,OutputFrame,Protection,Provenance,Kit}.pas`、`Core/DeepBase.HB.Reconcile.pas` 与 VCL 四件套。
  2. **W6 共用浏览器与受控 CDP 内核**（`DeepBaseBrowser.dpk`）：`Features/DeepBase.Browser.{ProfileLock,WebView2Loader,CdpTransport,ControlledAction}.pas`、`Features/DeepBase.Desktop.Actor.Bridge.Cdp.pas`、`VCL/DeepBase.VCL.HB.WebViewHost.pas`。
  3. **W4B 桌面受控执行内核**（`DeepBasePlatform.dpk` / `DeepBaseDesktopActor.dpk`）：`Features/DeepBase.Platform.Win32.{Focus,Ime,Input}.pas`、`Features/DeepBase.ClipboardGuard.pas`、`Features/DeepBase.Desktop.Actor.{Types,InputWin32,Locators,Engine}.pas`。
  4. **L1-WP6.1 文件系统与 Everything 5-DWORD `LIST2` IPC 原语**（`DeepBaseCore.dpk` / `DeepBasePlatform.dpk`）：`Core/DeepBase.FS.Glob.pas`、`Features/DeepBase.FS.FastScanner.pas`、`Features/DeepBase.Everything.Ipc.pas`。
  5. **传输 / 持久化 / LLM 客户端**：`Core/DeepBase.Net.Transport.pas`、`Persistence/DeepBase.DB.DoQry.pas`、`Features/DeepBase.LLM.*.pas`。
- **四条集成硬护栏**：
  1. 只按 `DeepBase/Scripts/v2/package-dag.json` 的 `public_globs` 白名单引用；禁止拖入 `DeepBase` 仓内未瘦身的 `>2000` 行旧历史单元，禁止在本应用会话反向修改 `DeepBase`。
  2. `Core/` 纯核零 `Vcl.*` / `FMX.*` / `FireDAC.*` 依赖；禁止私拷 `Winapi.WebView2.pas` 等共享单元。
  3. Apache-2.0 开源边界（如 `cli/`、`protocol/`）继续走 `vendor/` SHA-256 镜像校验，禁混引商业 `DeepBase`。
  4. 升级或接入后必跑去 `.dcu` 洁净重编 + `D:\_Progs\02Business\docs\bin\hvrun.cmd` 四机池实测。
- **新项目与日常卫生规范**：`D:\_Progs\05docs\19-创建新项目注意事项与日常卫生要求.md`。
