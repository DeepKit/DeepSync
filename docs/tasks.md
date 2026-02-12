# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2026-02-11
**状态**: Phase 20 优化进行中（已完成全功能树深度审计）

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.0.0 (master) / v1.1.0-rc.2 (dev)
- **测试状态**: 266 个测试, 252 通过, 14 忽略, 0 失败

### 分支策略
- **master**: 稳定发布版本，仅合并已验证的功能
- **dev**: 新功能开发分支（当前）
- **版本标签**: v1.0.0 (master), v1.1.0-rc.2 (dev)

---

## 已完成阶段 (详见 history.md)

| 阶段 | 任务 | 完成日期 |
|------|------|----------|
| Phase 1-6 | 基础功能 (UI/Syncthing/质量) | 2025-12-06 |
| Phase 7-8 | 功能扩展 + 优化改进 | 2025-12-07 |
| Phase 9 | 快传与屏幕共享核心代码 | 2025-12-10 |
| Phase 10.0 | i18n 完整性补全 | 2025-12-12 |
| Phase 10.1 | TCP 优化/缩略图/权限控制 | 2025-12-13 |
| Phase 10.2.1 | 屏幕共享编码优化 | 2025-12-13 |
| Phase 10.2.2 | 大文件同步加速 | 2025-12-13 |
| Phase 10.3 | 质量保证 (测试) | 2025-12-13 |
| Phase 10.4 | 文档完善 | 2025-12-13 |
| Phase 11.1 | S3 兼容云存储 | 2025-12-14 |
| Phase 11.4.1-2 | 云存储抽象接口 | 2025-12-14 |
| Phase 11.4.3 | 云同步任务 UI | 2025-12-15 |
| Phase 11.5.1 | S3 同步执行 | 2025-12-16 |
| Phase 11.5.2 | S3 增量同步 | 2025-12-16 |
| Phase 11.5.3 | S3 冲突处理 | 2025-12-16 |
| Phase 11.3.1 | OneDrive API | 2025-12-16 |
| i18n 扩展 | 20 个语言包 | 2025-12-15 |
| Phase 12 | 性能优化与稳定性增强 | 2025-12-16 |
| Phase 13 | 安全增强 (凭据加密) | 2025-12-16 |
| Phase 16 | UniBase 集成增强 (i18n/日志/配置) | 2025-12-24 |
| Phase 14.2.2 | 设备预览 | 2025-12-24 |
| Phase 17.5 | 弹性容错 (重试策略+断路器) | 2025-12-24 |
| Phase 17.6 | 健康检查 | 2025-12-24 |
| Phase 15.1 | 文档完善 (README/CHANGELOG/CONTRIBUTING) | 2025-12-24 |
| Phase 17.7.3 | 同步任务历史 MRU | 2025-12-24 |
| Phase 18 | 文档审计 + 代码审查 + 12 Bug 修复 | 2026-02-11 |
| Phase 19 | 功能补全 (Unlock/剪贴板/屏幕共享/同步切换) | 2026-02-11 |
| Phase 20.1/3 | 功能树审计 & 核心同步引擎优化 | 2026-02-11 |

---

## Phase 20: 稳定性与性能优化 (当前)

### 20.2 稳定性与性能优化
- ✅ 传输协议 payload size 上限防护（`MAX_TRANSFER_PAYLOAD`）
- ✅ 传输协议端序显式化（统一网络字节序 BE）
- ✅ 屏幕共享协议统一/去重（TCP 直连与 P2P 统一使用 uScreenShareProtocol）
- ✅ 传输层异常包/超时测试用例补齐（TestScreenShare 增加 Garbage/InvalidVersion/Oversized 测试）

### 19.5 可选优化 (P3)
- [ ] **WebRTC 连接** — uConnectionManager.pas:379
- [ ] **Relay 协议支持** — uSyncthingRelay.pas:792
- [ ] **Google Drive API** — Phase 11.3.2
- [ ] **CI/CD 优化** — Phase 15.2
- [ ] **异常报告集成** — Phase 17.7.2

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
