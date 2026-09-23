# DeepSync 当前待办

**版本**: `v1.1.3-dev`
**更新日期**: `2026-08-13`
**说明**: 已完成工作归档见 `docs/history.md`（含 Phase 113-115：scan CLI 全链、远程同步封版审计修复、DeepBase i18n 深度集成）；已修缺陷见 `docs/bugfix.md`（#178 起）。

## 当前状态

- ✅ 远程同步封版审计：4 项缺陷（2 致命 + 2 重要）已修复并构建验证
- ✅ DeepBase i18n 深度集成：消除 lang.ini 残留 / 托盘硬编码，切语言即时刷新
- ✅ DeepSync.Scan.exe 增量扫描 CLI 全链（缺陷 A-F 全部签发）
- 🔶 **待办**：远程同步列表一致性、删除确认弹窗、GUI/双端 smoke、发版验证（见下）

## P0 HB 换脸计划（FMX 路线）

> 本产品是 HB-FMX 孪生库的头号验证场。支付后端 deepkit.top 在线、4 SKU 已注册、微信 QR 流程已通——换脸是变现前最后一块拼图。（原根目录 `tasks.md`，2026-08-24 归档于此）

- [ ] 前置：确认 DeepBase.FMX.HB.* 就绪（FMX.Skia 内置单元路线）
- [ ] 主题：沧海蓝·亮（暗色继承）；密度：舒适为主 / 笔记本紧凑可选
- [ ] Free/PRO 升级对话框 → THbDualButton（PRO ¥99 终身/¥29 年付，A005 价表零冲突）
- [ ] 同步进行态 → THbSkeleton + THbProgressRing；配对成功/冲突提示 → THbToast
- [ ] 设备/任务看板 → THbCard + THbListRow；屏幕协作入口 → THbChip
- [ ] ⚠️ 禁区：RSA 本地验签 Licensing、支付回调处理逻辑不动，只换呈现层
- [ ] 验收：五态回归 + DPI 三档 + dcc64(37.0) 零 Error 零 Warning；v1.1.3 发布包带新 UI

## P0 远程同步封版收尾（审计遗留）

- [ ] **#6 远程同步列表显示与实际不一致** — 列表显示的同步状态/内容与实际 Syncthing 状态不一致（如任务显示正常但 Syncthing 实际未托管 `to-server`）。需定位 UI 列表数据源与真实状态源的差异
- [ ] **#7 删除远程同步任务加弹窗确认** — 删除前必须弹窗确认，防止误删 folder 配置（路D实证 00:03 删 folder 事件）。`uTaskManager.pas:3150` 删除流程加确认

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

- `DeepBase.DB.DoQry.pas` 在 `DeepBase\Core\` 与 `DeepBase\Persistence\` 各一份，Core 版本仅做类型传递，数据操作在 Persistence 版本中
- `DeepBase.Unlock.pas` 在 `DeepBase\Core\` 与 `DeepBase\Features\` 中有重复，需统一
- 改 truth-source（`DeepSyncConfig.db` / `config.xml`）前必先停 DeepSync.exe / Agent；运行中 Syncthing 会覆盖 config.xml，必须走 REST API
