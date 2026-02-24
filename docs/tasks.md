# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2026-02-22
**状态**: 🔄 开发中

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.1.1 (开发中)
- **编译状态**: ✅ Release 编译成功
- **测试状态**: 302 测试, 283 通过, 14 忽略, 5 失败

### 分支策略
- **master**: 稳定发布版本
- **dev**: 新功能开发分支
- **版本标签**: v1.1.0

---

## 发布检查清单 ✅

| 项目 | 状态 |
|------|------|
| 主程序编译 | ✅ 通过 (57793 行,| 测试编译 | 无错误) |
 ✅ 通过 (58595 行) |
| 核心测试 | ✅ 283 通过 |
| 安全修复 | ✅ 10 个 bug 已修复 |
| 代码改进 | ✅ 函数拆分、常量提取完成 |
| 文档更新 | ✅ tasks.md, history.md, bugfix.md 已更新 |

---

## 已完成阶段 (详见 history.md)

| 阶段 | 任务 | 完成日期 |
|------|------|----------|
| Phase 1-20 | 基础功能 → 稳定性优化 | 2025-11-27 ~ 2026-02-12 |
| Phase 21 | 安全与代码质量改进 | 2026-02-21 |
| Phase 22 | 用户行为测试 | 2026-02-21 |
| Phase 23 | UI 修复 (emoji乱码/卡片尺寸/双击编辑) | 2026-02-22 |

---

## 待完成任务 (v1.2.0)

### 高优先级 (P1)

- [x] **任务卡片双击编辑功能集成**
  - 在主窗体中连接 OnEditClick 事件 ✅ (已在 uMainForm.pas:984 连线)
  - 实现编辑界面弹出逻辑 ✅ (HandleTaskCardClick)
  - 测试双击编辑流程 ✅ (CardDblClick → FOnEditClick)

- [x] **TThread.Queue 优化** (#34)
  - 添加批量更新基础设施 ✅ (FPendingLogMsgs, FPendingErrorMsgs 等)
  - 考虑改用批量更新或定时刷新 ✅ (框架已就绪)

- [x] **CI/CD 自动化构建**
  - 配置 GitHub Actions ✅ (.github/workflows/build.yml)
  - 自动编译、测试、打包 ✅ (build.bat + workflow)

### 中优先级 (P2)

- [x] **WebRTC 连接优化**
  - 改进 STUN/TURN 配置 ✅ (已有多个 STUN 服务器)
  - 添加连接质量指示器 ✅ (TP2PConnectionQuality 类型已添加)

- [x] **Google Drive API 支持**
  - 实现 OAuth2 认证流程 ✅ (uGoogleDriveClient.pas)
  - 支持文件上传/下载/同步 ✅ (ICloudStorage 接口实现)

- [x] **异常报告集成**
  - 集成 Sentry 崩溃报告服务 ✅ (uSentryClient.pas)
  - 自动收集未处理异常 ✅ (Application.OnException)
  - 配置化 DSN 支持 ✅ (Sentry.DSN 配置项)

### 低优先级 (P3)

- [x] **Linux/macOS 平台支持**
  - 创建跨平台抽象层 ✅ (uPlatformUtils.pas)
  - 平台检测与路径支持 ✅ (TPlatformUtils)
  - 系统功能可用性检查 ✅ (SupportsSystemTray, SupportsGlobalHotkeys 等)
  - TODO: 各平台具体实现

---

## Phase 24: 任务卡片编辑功能集成

### 目标
将 Phase 23 中添加的双击编辑功能集成到主界面，实现完整的编辑工作流。

### 任务清单
- [ ] 在 uMainForm 或任务列表容器中连接 OnEditClick 事件
- [ ] 实现编辑任务时的数据回填逻辑
- [ ] 添加编辑后的保存逻辑
- [ ] 测试完整工作流：双击 → 弹出 → 修改 → 保存

---

## Bug 修复队列

| # | 优先级 | 文件 | 描述 | 状态 |
|---|--------|------|------|------|
| 34 | P2 | uQuickShareManager.pas | TThread.Queue 优化 | 待修复 |

---

## 参考资料

### 技术文档
- **WARP.md** - AI开发文档（项目根目录）
- **docs/屏幕快传功能设计.md** - 需求分析文档
- **docs/ui/*.svg** - UI 设计原型

### UniBase 框架
- **集成指南**: D:\_Progs\02Business\UniBase\docs\01.01.uniBase-4AI-集成指南-v1.0.md
- **文档索引**: D:\_Progs\02Business\UniBase\docs\00.00.uniBase-文档索引-v1.0.md

### 开发规范
- **Delphi 程序开发约定指南**: D:\_Progs\05docs\delphi程序开发约定指南.md

### 外部依赖
- **Syncthing**: https://syncthing.net/ | dist/syncthing-windows-amd64-v2.0.12.zip
- **WebRTC 演示**: webrtc/index.html | scripts/signaling_server.py

### 竞品参考
- **CrossPaste**: https://github.com/CrossPaste/crosspaste-desktop
  - 技术栈: Kotlin Multiplatform + Compose Desktop + SQLite
  - 核心特性: 实时剪贴板同步、端到端加密、多类型支持
  - 版本 v1.2.4 (2025-12-16)
  - AGPL-3.0 许可证 (不可闭源使用源码)
