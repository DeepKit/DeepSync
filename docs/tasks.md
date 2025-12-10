# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-10
**状态**: Phase 9 编译通过，UniBase基础集成完成，功能完善中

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
| Phase 4 | 可用性与稳定性 | 2025-12-06 |
| Phase 5 | 同步体验提升 | 2025-12-06 |
| Phase 6 | 质量与构建 | 2025-12-06 |
|| Phase 7 | 功能扩展 (P0/P1/P2) + 深度审查修复 | 2025-12-07 |
|| Phase 8 | 待修复问题 + 优化改进 + 未来功能 | 2025-12-07 |
|| Phase 9 | 快传与屏幕共享核心代码 | 2025-12-10 |

---

## Phase 9: 快传与屏幕共享（进行中）

### 9.0 UniBase 框架集成（P0 - 基础设施）
- ☑ 9.0.1 UniBase 初始化
  - ☑ 在 OmniSync.dpr 中初始化 UniBase
  - ☑ 配置 ConfigDB 和 DataDB 分离
  - ☑ 创建 root.txt 和数据库文件
  - ☑ 修复 Delphi 单元名冲突问题 (UniBase.xxx vs 单元引用)
- ☑ 9.0.2 配置与任务迁移
  - ☑ 全局配置迁移到 UniBase.Config（uAppConfig.LoadFromUniBase/SaveToUniBase）
  - ☑ OmniSync 局域网任务从 `local_tasks.json` 迁移到 DataDB `sync_tasks` 表（TTaskManager + TSyncDatabase）
  - ☑ 主窗体窗口位置使用 UniBase.FormState 存储与恢复
  - ☑ 日志统一通过 UniBase.Logger 持久化（UI + TaskManager 转发）
- ▢ 9.0.3 国际化集成
  - 所有硬编码文本改为 T() / TFmt()
  - 创建 langs/zh-CN.ini 和 langs/en-US.ini
  - 在 I18nTexts 表中导入翻译

### 9.1 Syncthing 自动初始化完善（P0）
- ▢ 9.1.1 Syncthing 自动启动优化
  - 检测 syncthing/ 目录是否存在
  - 首次启动自动解压并初始化
  - 完全静默，后台运行
- ▢ 9.1.2 设备昵称管理
  - 从 UniBase.Config 读取设备昵称
  - 设备列表界面支持编辑昵称
  - 同步到 Syncthing config.xml

### 9.2 快传 UI 功能完善（P0 - 核心卖点）
- ▢ 9.2.1 快传窗口集成到主界面
  - 主窗体添加快传按钮
  - 实现 Dock 模式（顶部收起）
  - 实现浮动模式（独立窗口）
- ▢ 9.2.2 文字快传实现
  - 粘贴/输入文字发送
  - 接收方显示 + 一键复制
  - 集成 TQuickShareManager
- ▢ 9.2.3 图片快传实现
  - 拖拽图片文件/粘贴剪贴板图片
  - 显示缩略图预览
  - [保存] [打开] 功能
- ▢ 9.2.4 文件快传实现
  - 拖拽文件到快传区
  - TCP 直传 (<10MB)
  - Syncthing 传输 (10-100MB)
  - 进度条显示
- ▢ 9.2.5 历史记录 UI
  - [查看历史] 按钮
  - 历史列表窗口
  - 删除/复制/重新发送功能
- ▢ 9.2.6 文件大小限制提示
  - 100MB 限制检测
  - 升级提示对话框

### 9.3 屏幕共享 UI 功能完善（P1）
- ▢ 9.3.1 屏幕共享集成到主界面
  - 主窗体添加屏幕共享按钮
  - 启动共享/观看屏幕功能
  - 集成 TScreenShareServer/Client
- ▢ 9.3.2 多光标系统实现
  - 光标数据包发送/接收
  - 光标渲染（颜色 + 昵称）
  - 2秒静止 + 0.5秒淡出动画
- ▢ 9.3.3 悬浮工具栏 UI
  - 创建半透明浮动窗口
  - 状态显示 + 控制按钮
  - 设备列表 + 光标切换
- ▢ 9.3.4 观看端优化
  - 帧率/延迟统计显示
  - 全屏/画中画模式
  - 连接状态指示

### 9.4 解锁功能边界（P2）
- ▢ 9.4.1 快传解锁检测
  - 集成 UniBase.Unlock 模块
  - 历史记录数量限制（10/1000）
  - 文件大小限制（100MB/无限）
- ▢ 9.4.2 多光标解锁检测
  - 远程光标数量限制（1/3）
  - 工具栏显示解锁状态

---

## 参考资源

### Phase 9 技术文档
- **WARP.md** - AI开发文档（项目根目录）
- **docs/屏幕快传功能设计.md** - 需求分析文档
- **技术设计计划** - Phase 9 技术架构和实现方案
- **docs/ui/*.svg** - UI 设计原型

### UniBase 框架
- **UniBase 集成指南**: D:\_Progs\02Business\UniBase\docs\01.01.uniBase-4AI-集成指南-v1.0.md
- **UniBase 文档索引**: D:\_Progs\02Business\UniBase\docs\00.00.uniBase-文档索引-v1.0.md
- **发布更新指南**: D:\_Progs\02Business\UniBase\docs\10.01.uniBase-4AI-发布更新解锁集成指南-v1.0.md
- **私域流量指南**: D:\_Progs\02Business\UniBase\docs\10.03.uniBase-4H-私域流量运营指南-v1.0.md

### Delphi 开发规范
- **Delphi 程序开发约定指南**: D:\_Progs\05docs\delphi程序开发约定指南.md

### Syncthing
- **Syncthing 官网**: https://syncthing.net/
- **Syncthing REST API 文档**: https://docs.syncthing.net/dev/rest.html
- **Syncthing 下载**: https://github.com/syncthing/syncthing/releases
- **本地打包**: dist/syncthing-windows-amd64-v2.0.12.zip

### WebRTC
- **WebRTC 演示**: webrtc/index.html
- **信令服务器**: scripts/signaling_server.py
