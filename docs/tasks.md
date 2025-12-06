# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-06
**状态**: Phase 4 进行中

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

## Phase 4: 可用性与稳定性 (进行中)

### 4.1 设备管理对话框接线 ✅
- ✅ navDevices 点击打开 TDeviceManagerForm
- ✅ 对话框调用 AddSyncthingDevice/RemoveSyncthingDevice
- ✅ 操作后刷新设备列表

### 4.2 日志导出功能 ✅
- ✅ BtnExportLogClick 使用 TSaveDialog
- ✅ 导出为 UTF-8 txt 文件

### 4.3 设置页落地 ✅
- ✅ 创建 TSettingsForm 设置对话框
- ✅ 集成 uAppConfig 配置管理器
- ✅ 保存/重置默认/取消按钮

### 4.4 错误处理增强 ✅
- ✅ API 请求指数退避重试 (最多3次,1s-10s)
- ✅ StartRemoteTask 详细状态反馈和错误提示

---

## Phase 5: 同步体验提升 (待开始)

### 5.1 远程任务进度显示
- ❌ 任务卡片实时显示远程同步进度
- ❌ HandleSyncthingEvent 更新 Card.Progress

### 5.2 远程任务编辑
- ❌ 复用 NewRemoteTaskForm 支持编辑模式
- ❌ 更改设备/版本管理

### 5.3 统计页数据源
- ❌ 统计页接入真实数据源
- ❌ 同步历史记录统计

---

## Phase 6: 质量与构建 (待开始)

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
