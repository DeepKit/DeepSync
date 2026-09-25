# DeepSync 当前待办

**版本**: `v1.1.3-dev`
**更新日期**: `2026-09-24`
**说明**: 已完成工作归档见 `docs/history.md`（含 Phase 113-115：scan CLI 全链、远程同步封版审计修复、DeepBase i18n 深度集成）；已修缺陷见 `docs/bugfix.md`（#178 起）。

## 当前状态

- ✅ 远程同步封版审计：4 项缺陷（2 致命 + 2 重要）已修复并构建验证（`dcb9da0`）
- ✅ 远程同步列表一致性（旧 #6）：`TTaskManager.RefreshRemoteTasksFromSyncthing` 每次取列表都以 Syncthing folder 为真相源对齐 — folder 被外部暂停→`otsPaused`、folder 已不存在→`otsError` 诚实可见（不删条目）、外部新建 folder 自动入列
- ✅ 删除远程任务二次确认（旧 #7）：`uMainForm.pas` `HandleRemoteTaskDeleteClick` 删除前 `TSimpleConfirmDialog` 说明会从 Syncthing 移除共享文件夹
- ✅ 任务数据契约下沉（WO-20260922-0276）：`TLocalTaskData`/`TRemoteTaskData`/`TCloudTaskData` 唯一定义于 `src/core/uTaskContracts.pas`，3 个 form 单元零重复定义
- ✅ file_states 死数据两段式清理：`PreviewExcludedFileStates`（只读）+ `DeleteExcludedFileStates`（`(task_id, file_path)` 双键幂等）
- ✅ 构建链自包含 + CI 修复（WO-20260922-0276 收尾）：`scripts/env/delphi-13.1.bat` 收进入库，`build.bat`/`run_tests.bat` 位置无关 + fail-fast，CI 重写（见 `docs/bugfix.md` #196-#200）
- ✅ 测试套件：全量 **406 passed / 0 failed / 0 errored / 4 ignored**
- 🔶 **待办**：GUI/双端 smoke、发版验证、HB 换脸计划（见下）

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
- ⚠️ **GUI 无落盘日志**（2026-09-25 发现）— `uLogger` 默认 `Targets=[ltDebugOutput]`，GUI 145 处调用点全进内存环，Release 下零落盘。此前"文件子系统是死代码"的说法**是错的**（Agent 与 Scan CLI 都在用）。修复方案见 `docs/WO-20260925-DeepBase-集成评估.md` §3.1.3（I-1）。

## P1 验证与发版

- [ ] 完整 GUI smoke：设置页面、Syncthing 进程管理、启动/关闭等进程；确认 watcher 异常时能自动恢复
- [ ] Syncthing 双端 smoke：启动外部进程获取设备 ID、刷新设备列表、创建 / 删除共享文件夹；验证远程启动删除 / 暂停状态在第二次进入时的变更行为
- [ ] 打包最新的测试压缩包，确认"只需 `root.txt` + DeepBase ConfigDB"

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
