# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-06
**状态**: Phase 7 进行中 (P0/P1/P2 完成)

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.0.0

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

## 已完成: Phase 6 质量与构建

- ✅ 6.1 编译警告清理 (W1057/W1000 已清除)
- ✅ 6.2 单元测试补充 (15 个 TaskManager 测试)
- ✅ 6.3 打包与发布 (scripts/build.ps1, dist/)

---

## Phase 7: 功能扩展 (进行中)

### 已完成: P0 PC必需功能
- ✅ 7.1 系统托盘图标 (uTrayIcon.pas)
  - 最小化到托盘
  - 右键菜单: 显示主窗口/启动全部/暂停全部/退出
  - 气泡通知
- ✅ 7.2 开机自启动 (uAutoStart.pas)
  - 注册表 Run 项
  - --minimized 启动参数
  - 设置页开关
- ✅ 7.3 单实例运行 (uSingleInstance.pas)
  - 互斥锁检测
  - 重复启动时激活已有窗口
- ✅ 7.4 任务取消功能
  - FCancelTokens 取消令牌管理
  - 同步引擎支持取消检查

### 已完成: P1 易用性提升
- ✅ 7.5 托盘动态状态提示
  - 根据任务状态更新 Tooltip
- ✅ 7.6 安全退出确认
  - 有运行中任务时弹出确认
- ✅ 7.7 Syncthing 引导
  - 检测安装状态
  - 未安装时显示引导提示

### 已完成: P2 进阶功能
- ✅ 7.8 窗口位置记忆
  - 保存到 Documents/OmniSync/window.ini
  - 启动时恢复位置和大小
- ✅ 7.9 任务完成通知
  - 托盘气泡通知
  - 完成/出错状态通知

### 待完成: P3 未来功能
- ❌ 冲突解决 UI
- ❌ 同步历史记录
- ❌ 文件过滤规则 UI

---

## 参考资源

- Syncthing 官网: https://syncthing.net/
- Syncthing REST API 文档: https://docs.syncthing.net/dev/rest.html
- Syncthing 下载: https://github.com/syncthing/syncthing/releases
