# DeepSync 当前任务

**版本**: `v1.1.1-dev`
**更新日期**: `2026-06-16`
**说明**: 当前所有初始化均汇聚为"DeepBase 标准化入口"。`root.txt` 由 `DeepBase.Manager` 统一管理（发行阶段与 exe 同目录；开发阶段人工填写项目根路径），用于定位数据库文件和 assets 目录；其余路径、数据库访问统一走 DeepBase。

## 当前状态

- 本轮 DeepBase 收口、Licensing 迁移、root.txt 描述清理已完成，详见 `docs/history.md` Phase 112
- 已完成：5 位专家代码审阅（16 个高优先级问题）+ Licensing 审阅（8 项优化）
- **待做**：GUI smoke + 双机 Syncthing smoke + 外测包发布

## P0 当前迭代

### 1. DB2 / 数据访问标准化（收尾）

- [ ] uAntiTamperPackage 暂不迁移（BLOB / TFDTable / UI 绑定复杂度高，待评估迁移成本）
- [ ] uSyncDatabase 内部 PRAGMA / GetLastInsertedRowID 保留原生（SQLite 连接内省，不走 DeepBase.DB.DoQry）

### 2. i18n 工具链

- [ ] 对开发 / 维护用语言导入工具（uLanguageImporter）补单独说明文档与 smoke 验证

### 3. Syncthing 集成验证

- [ ] 对外部已运行 Syncthing 做一次双击 smoke：启动、读取机器 ID、刷新机器列表、创建 / 删除局域网任务
- [ ] 验证远程任务删除 / 启停状态在第二次进入后的保持行为

## P1 验证与发布

- [ ] 做一次本地 GUI smoke：启动、设置页、Syncthing、局域网任务、关闭到托盘、确认 watcher 异常时可自动回退
- [ ] 生成新的外测压缩包，说明中明确"配置只认 `root.txt` + DeepBase ConfigDB"

## 测试分类说明

测试已按 Category 分类，常量 `run_tests.bat` 只跑核心 fixture：
- **Subprocess** — TestAgentIPC 全部 13 个测试（需要启动 DeepSync.Agent/ScreenAgent 子进程）
- **CrossProcess** — TTestRelayBridgeIntegration 的 17 个跨进程屏幕共享桥接测试
- **RelayIntegration** — TTestRelayBridgeIntegration 的 11 个进程内 Relay 集成测试
- **FMX** — TTestSyncScreenShare 的 4 个 FMX 依赖测试（控制台模式下可能卡住）
- **SlowIntegration** — TestScreenShare 其余 fixture 的屏幕共享相关测试

单独运行分类测试：
```bat
DeepSyncTests.exe -i:Subprocess -b -cm:quiet -exit:Continue
DeepSyncTests.exe -i:CrossProcess -b -cm:quiet -exit:Continue
```

## 构建注意事项

- `DeepBase.DB.DoQry.pas` 在 `DeepBase\Core\` 和 `DeepBase\Persistence\` 各有一份；Core 版本有类型不兼容错误，需用 Persistence 版本覆盖
- `DeepBase.Unlock.pas` 在 `DeepBase\Core\` 和 `DeepBase\Features\` 均有，两份一致
