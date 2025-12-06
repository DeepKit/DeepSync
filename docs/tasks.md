# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-06
**状态**: Phase 1-3 全部完成

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`

### 已确认决策
- ✅ **UI 框架**: FMX（支持 Windows/macOS/Android 多端）
- ✅ **Syncthing 分发**: ZIP 包内嵌
- ✅ **执行顺序**: 先界面优化，再 Syncthing 集成
- ✅ **Syncthing 高级功能**: 暂不支持
- ✅ **VCL 版本 (syncLocal)**: 保留维护

---

## 任务一：界面优化 ✅ 已完成

### 目标
根据 `docs/ui/design-light-fresh.svg` 设计稿，将传统 VCL 界面升级为现代卡片式风格。

### 已完成项 (2025-12-06)
- ✅ **FMX 项目** `OmniSync.dproj` - 跨平台项目已创建
- ✅ **主题样式** `uAppTheme.pas` - 颜色/字体/圆角常量
- ✅ **卡片帧** `uTaskCardFrame.pas` - 状态指示/进度条/操作按钮
- ✅ **侧边栏帧** `uSidePanelFrame.pas` - 导航菜单/状态概览/存储空间
- ✅ **主窗体** `uMainForm.pas` - 左右分栏/卡片区/日志区
- ✅ **业务集成** - TaskManager 集成 uSyncEngine
- ✅ **单元测试** - 10/10 通过

---

## 任务二：Syncthing 集成 (进行中)

### 目标
为 Syncthing 创建一个 FMX 原生桌面界面，统一管理本地同步和多设备同步。

### 已完成基础模块
- ✅ **数据模型** `uSyncthingModels.pas` - TSTDevice/TSTFolder/TSTEvent
- ✅ **REST API 封装** `uSyncthingAPI.pas` - HTTP 客户端/JSON 解析
- ✅ **进程管理** `uSyncthingProcess.pas` - 启动/停止/监控
- ✅ **远程任务对话框** `uNewRemoteTaskForm.pas` - UI 占位

### 待完成项
- ✅ **Syncthing 进程实际集成** - 启动 syncthing.exe 并读取 API Key
- ✅ **设备列表加载** - GetSyncthingDevices 返回真实数据
- ✅ **文件夹同步** - StartRemoteTask/StopRemoteTask 调用 Syncthing API
- ✅ **事件流监听** - 实时更新同步状态 (FolderCompletion/DeviceConnected/等)
- ✅ **设备管理界面** - 添加/删除设备 (uDeviceManagerForm)

### Syncthing REST API
| API 端点 | 功能 | 状态 |
|----------|------|------|
| GET /rest/system/status | 系统状态 | 待集成 |
| GET /rest/config/devices | 设备列表 | 待集成 |
| GET /rest/config/folders | 文件夹列表 | 待集成 |
| POST /rest/config/folders | 添加文件夹 | 待集成 |
| GET /rest/events | 事件流 | 待集成 |

---

## 任务三：待完善功能

### 3.1 异步同步执行 ✅ 已完成
- ✅ 将 StartLocalTask 改为异步执行 (TThread.CreateAnonymousThread)
- ✅ 同步过程中 UI 不阻塞
- ✅ 运行中任务跟踪 (FRunningTaskIDs)
- ✅ 线程安全的 UI 更新 (TThread.Synchronize)

### 3.2 任务编辑对话框 ✅ 已完成
- ✅ 点击卡片打开编辑界面 (局域网任务)
- ✅ 复用 NewLocalTaskForm 支持编辑模式
- ✅ 修改任务名称/路径/同步模式

### 3.3 其他页面实现 ✅ 已完成
- ✅ 统计信息页面 - 同步统计数据
- ✅ 同步日志页面 - 历史日志查看
- ✅ 设置页面 - 应用配置信息展示
- ✅ 设备管理页面 - Syncthing 设备列表

---

## 总体时间线

| 阶段 | 任务 | 状态 |
|------|------|------|
| Phase 1 | 界面优化 | ✅ 已完成 |
| Phase 2 | Syncthing 集成 | ✅ 已完成 |
| Phase 3 | 功能完善 | ✅ 已完成 |

---

## 参考资源

- Syncthing 官网: https://syncthing.net/
- Syncthing REST API 文档: https://docs.syncthing.net/dev/rest.html
- Syncthing 下载: https://github.com/syncthing/syncthing/releases
