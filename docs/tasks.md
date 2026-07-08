# DeepSync 当前待办

**版本**: `v1.1.1-dev`
**更新日期**: `2026-06-16`
**说明**: 当前将初始配置称为"DeepBase 守护进程"。`root.txt` 与 `DeepBase.Manager` 统一管理：运行阶段与 exe 同目录；配置阶段人工写入目标路径，用于定位数据库文件与 assets 目录；路径与数据库统一归 DeepBase。

## 当前状态

- 完成 DeepBase 收费、Licensing 迁移、root.txt 配置管理（详见 `docs/history.md` Phase 112）
- 已完成：5 位专家测试（模拟 16 个真实场景）+ Licensing 模块（8 项优化）
- **阻塞**：GUI smoke + 双端 Syncthing smoke + 发版验证

## P0 当前阻塞

### 1. Syncthing 双端验证

- [ ] 启动外部进程 Syncthing 做一次双端 smoke：获取设备 ID、刷新设备列表、创建 / 删除共享文件夹
- [ ] 验证远程启动删除 / 暂停状态在第二次进入时的变更行为

## P1 验证与发版

- [ ] 做一次完整 GUI smoke：设置页面、Syncthing 进程管理、启动/关闭等进程。确认 watcher 异常时能自动恢复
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
