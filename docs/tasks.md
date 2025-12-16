# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-16
**状态**: Phase 13 安全增强完成，准备发布 v1.1.0

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.0.0 (master) / v1.1.0-rc.1 (dev)

### 分支策略
- **master**: 稳定发布版本，仅合并已验证的功能
- **dev**: 新功能开发分支（当前）
- **版本标签**: v1.0.0 (master), v1.1.0-rc.1 (dev)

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

---

## Phase 11: 云存储集成

### 11.1 S3 兼容存储支持 (P1) - 已完成 2025-12-14 - 详见 history.md

### 11.2 国内云盘支持 (P2)
- ✅ **11.2.2 阿里云盘 API** - 已完成 2025-12-15
  - uAliyunDriveClient.pas - OAuth2 PKCE + REST API
  - 文件上传/下载/列表、Token 自动刷新
- ✅ **11.2.1 百度网盘 API** - 已完成 2025-12-16
  - uBaiduPanClient.pas - OAuth2 + REST API
  - 文件上传/下载/列表、分片上传 (4MB chunks)
  - UI 集成 (uNewCloudTaskForm)
  - TaskManager 同步执行

### 11.3 国际云盘支持 (P3)
- ✅ **11.3.1 OneDrive API** - 已完成 2025-12-16
  - uOneDriveClient.pas - Microsoft Graph API
  - OAuth2 + PKCE 授权
  - 文件操作（列表/上传/下载/删除）
  - 分片上传支持（>4MB 文件）
  - Token 自动刷新
  - UI 集成（uNewCloudTaskForm）
  - TaskManager 同步执行
- ⬜ **11.3.2 Google Drive API** (可选)
  - 需考虑网络访问性

### 11.4 统一云存储抽象层
- ✅ **11.4.1-2 云存储接口和工厂** - 已完成 2025-12-14 - 详见 history.md
- ✅ **11.4.3 云同步任务 UI** - 已完成 2025-12-15
  - uNewCloudTaskForm.pas - 新建云同步任务表单
  - uCloudPathBrowserForm.pas - 云端路径浏览器
  - 云存储类型选择/桶选择/路径配置
  - OAuth2 PKCE 授权流程
  - MainForm 集成 (Shift+click 新建任务)
  - TaskManager 云任务 CRUD 和执行

### 11.5 同步执行与优化
- ✅ **11.5.1 S3 同步执行** - 已完成 2025-12-16
  - StartCloudTask 中实现 S3 上传/下载逻辑
  - S3 任务表单添加 AccessKey/SecretKey/Endpoint/Region 输入
  - 支持递归目录上传/下载
  - 进度回调和取消支持
- ✅ **11.5.2 S3 增量同步** - 已完成 2025-12-16
  - 基于 ETag/MD5 哈希比对
  - 下载时：比对 S3 ETag 与本地文件 MD5，跳过未变化文件
  - 上传时：获取远程文件列表，比对本地 MD5 与远程 ETag
  - 自动跳过已同步文件，仅传输变更内容
- ✅ **11.5.3 冲突处理** - 已完成 2025-12-16
  - 双向同步冲突检测（两端同时修改）
  - 冲突解决策略（本地优先/远程优先/较新优先/跳过/手动选择）
  - 手动选择时弹出对话框让用户决定
  - 支持"保留两个"选项（远程文件重命名保存）
  - "应用到所有冲突"功能

### 已支持的 NAS 连接方式
- ✅ **WebDAV** - 已在 v1.0.0 实现
  - 支持: 群晖/威联通 NAS、坚果云、NextCloud、ownCloud
  - 断点续传、分块上传
- ✅ **SMB/CIFS** - 已在 v1.0.0 实现
  - 网络共享文件夹同步
  - 凭据管理器集成
- ✅ **Syncthing P2P** - 已在 v1.0.0 实现
  - 设备间直连同步
  - NAT 穿透/中继

---

## Phase 12: 性能优化与稳定性增强 - 已完成 2025-12-16

### 12.1 代码清理与警告修复
- 删除未使用的方法/变量
- 替换弃用 API
- 添加警告抑制指令

### 12.2 云存储递归目录同步
- 阿里云盘: BFS 遍历 + 文件夹创建
- OneDrive: 递归下载/上传
- 百度网盘: 基于路径的递归同步

### 12.3 云存储增量同步
- 文件大小/时间比对
- 跳过未变化文件
- 记录跳过数量

### 12.4 并行传输断点续传
- 带宽自适应监控
- .osresum 状态保存
- Resume 恢复下载

### 12.5 测试与内存泄漏修复
- 266 个测试全部通过
- 修复 TS3ConfigBuilder 内存泄漏
- 修复 TLogger/TNetworkRecoveryManager 类锁泄漏

---

## Phase 13: 安全增强 - 已完成 2025-12-16

### 13.1 云存储凭据 DPAPI 加密
- AccessToken/RefreshToken 加密存储
- S3 SecretKey 加密存储
- 向后兼容旧版明文格式
- 使用 credentialsEncrypted 标志识别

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