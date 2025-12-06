# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-06
**状态**: Phase 6 进行中

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.7.0

---

## 已完成阶段 (详见 history.md)

| 阶段 | 任务 | 完成日期 |
|------|------|----------|
| Phase 1 | 界面优化 (FMX 跨平台 UI) | 2025-12-06 |
| Phase 2 | Syncthing 集成 | 2025-12-06 |
| Phase 3 | 功能完善 (异步/编辑/页面) | 2025-12-06 |

---

## 已完成: Phase 4 可用性与稳定性

- ✅ 4.1 设备管理对话框接线
- ✅ 4.2 日志导出功能
- ✅ 4.3 设置页落地
- ✅ 4.4 错误处理增强 (API 重试/状态反馈)

## 已完成: Phase 5 同步体验提升

- ✅ 5.1 远程任务进度显示 (FolderCompletion/StateChanged/ItemFinished)
- ✅ 5.2 远程任务编辑 (复用 NewRemoteTaskForm)
- ✅ 5.3 统计页数据源 (任务状态/设备/进度/磁盘空间)

---

## Phase 6: 质量与构建 (进行中)

### 6.1 编译警告清理
- ❌ 清理 W1057 Implicit string cast 警告
- ❌ 替换废弃的 MessageDlg 为 FMX.DialogService

### 6.2 单元测试补充
- ❌ 为 TaskManager Syncthing 分支添加测试
- ❌ 事件处理测试

### 6.3 打包与发布
- ❌ 创建打包脚本
- ❌ 内嵌 syncthing.exe
- ❌ 默认配置模板

---

## 参考资源

- Syncthing 官网: https://syncthing.net/
- Syncthing REST API 文档: https://docs.syncthing.net/dev/rest.html
- Syncthing 下载: https://github.com/syncthing/syncthing/releases
