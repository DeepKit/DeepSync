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

---

## Phase 18: 文档审计与代码审查 - ✅ 已完成 2026-02-11

### 18.1 文档审计
- ✅ 交叉验证 docs/ 与源码，修复 7 项失配
- ✅ 更新 10 个文档文件
- ✅ 删除 9 个冗余文件，移动 3 个脚本到 scripts/

### 18.2 代码审查
- ✅ 全量审查 55 个 .pas 文件
- ✅ 发现并修复 12 个 bug (4×P0 + 4×P1 + 4×P2)
- ✅ 详见 [bugfix.md](bugfix.md)

---

## Phase 19: 功能补全 - ✅ 已完成 2026-02-11
- ✅ 解锁模块
- ✅ 剪贴板快捷键
- ✅ 屏幕共享增量编码
- ✅ 同步开关快捷键

---

## Phase 20: 功能树深度审计与优化 - 🔄 进行中 (启动 2026-02-11)

### 20.1 全功能树深度审计
- ✅ 覆盖 10 个分支（文件操作/数据库/云存储/快传/屏幕共享/连接/任务/安全/基础设施/UI）
- ✅ 修复 3 个问题（详见 [bugfix.md](bugfix.md)）

### 20.2 稳定性与性能优化
- ✅ 传输协议 payload size 上限防护（`MAX_TRANSFER_PAYLOAD`）
- ⬜ 传输协议端序显式化（统一网络字节序）
- ⬜ 屏幕共享协议统一/去重
- ⬜ 传输层异常包/超时测试用例补齐

### 20.3 核心同步引擎优化
- ✅ 目录创建缓存（避免重复 CreateDirectory 调用）
- ✅ TFileCopier/TFailedFileRetryManager 复用（减少对象创建开销）
- ✅ DB增量跳过优化（file_states 表记录已同步文件状态，下次扫描跳过未变化文件）
- ✅ 源文件信息预读（减少每个文件 2-4 次磁盘 I/O）
- ✅ 修复 file_states UNIQUE 约束（INSERT OR REPLACE 现在正确更新而非重复插入）
- ✅ BatchUpdateFileStates 事务批量更新（减少 DB 开销）
- ✅ 同步历史记录（Execute 现在调用 CreateSyncHistory 记录每次同步的时间/状态/统计）
- ✅ ExecuteIncremental ToLower 缓存（双向同步循环内避免重复字符串转换）
- ✅ SafeCopyWithRetry 等待时间优化（10s/120s → 2s/30s，防抖已在调用方处理）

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

## Phase 14: 功能增强计划 (借鉴 CrossPaste)

> 参考项目: [CrossPaste](https://github.com/CrossPaste/crosspaste-desktop) - 跨平台通用剪贴板工具
> 设计差异: OmniSync 快传是「定向发送」模式，不侵入用户剪贴板，避免本机剪贴板冲突

### 14.1 安全与隐私 (P2)

**CrossPaste 安全特性:**
- End-to-End Encryption (Signal protocol -> 后改为自定义加密)
- LAN-only Serverless
- Local storage

**OmniSync 现有:**
- DPAPI 凭据加密 (Phase 13)
- Syncthing TLS 传输加密

**增强计划:**
- ✅ **14.1.1 快传内容端到端加密** - 已完成 2025-12-24
  - uQuickShareCrypto.pas - AES-256-CBC 加密模块
  - PBKDF2-SHA256 密钥派生，随机 IV
  - 文件加密 (.e2e 扩展名) 和文本加密 (.quicktext.e2e)
  - 设置页面 E2E 开关和共享密钥配置
  - 密钥使用 UniBase.Security DPAPI 安全存储
  - 发送时自动加密，接收时自动解密

### 14.2 设备发现与连接 (P2)

**CrossPaste 方案:**
- DNS-SD (mDNS) 服务发现
- QR Code 快速配对
- Auto-fill verification token

**OmniSync 现有:**
- Syncthing 设备发现
- 设备 ID 手动添加

**增强计划:**
- ✅ **14.2.1 QR 码快速配对** - 已完成 2025-12-24
  - uQRCode.pas - 纯 Delphi QR 码生成器
  - 设置页面添加 QR 码按钮，显示设备 ID 二维码

- ✅ **14.2.2 设备预览** - 已完成 2025-12-24
  - uDeviceManagerForm 添加预览按钮和预览面板
  - 显示设备 ID（脱敏）、名称、地址
  - 检测设备是否已添加，显示连接状态
  - i18n 支持 (DeviceManager.Preview* 文本)

### 14.3 用户体验优化 (P2)

**CrossPaste UX 亮点:**
- Keyboard shortcuts for top 9 clipboard items (v1.2.4)
- Drag and drop clipboard items (v1.2.1)
- Double-click to paste (v1.0.11)
- Native system tray (v1.2.4)
- Acrylic window background - macOS (v1.2.4)

**增强计划:**
- ✅ **14.3.1 快捷键支持** - 已完成 2025-12-24
  - uGlobalHotkeys.pas - Windows API 全局快捷键管理器
  - Ctrl+Shift+V 快速打开快传窗口
  - Ctrl+Shift+O 显示/隐藏主窗口
  - 集成 UniBase.Hotkeys 配置存储

- ✅ **14.3.2 拖拽增强** - 已完成 2025-12-24
  - 拖放文件到快传窗口自动发送
  - 发送失败回退到待发列表

- ✅ **14.3.3 右键菜单增强** - 已完成 2025-12-24
  - TPopupMenu 快传历史项右键菜单
  - 复制/打开、打开文件夹、重新发送、删除
  - i18n 支持 (MenuCopyOrOpen/MenuOpenFolder/MenuResend/MenuDelete)

- ✅ **14.3.4 声音提示** - 已完成 2025-12-21
  - uSoundNotification.pas - Windows PlaySound API 异步播放
  - uQuickShareManager.DoReceived 集成声音通知
  - uSettingsForm 添加快传设置分组和声音开关
  - uAppConfig.TQuickShareConfig.EnableSoundNotification
  - i18n 支持 (en-US/zh-CN)

---

## Phase 15: 文档与运营优化

### 15.1 文档改进 - ✅ 已完成 2025-12-24
- ✅ **README 精简版** - 简化 README，添加 Roadmap 和 FAQ 小节
- ✅ **CHANGELOG 规范化** - 使用 Keep a Changelog + emoji 前缀
- ✅ **贡献指南** - CONTRIBUTING.md，多语言翻译流程，提交规范

### 15.2 发布流程
- [ ] **CI/CD 优化** (P3 可选)
  - 自动化 changelog 生成
  - Release checksum 计算
  - 多平台构建 (参考 CrossPaste conveyor 配置)

---

## Phase 16: UniBase 集成增强 - ✅ 已完成 2025-12-24

> 详见 history.md Phase 16 记录
>
> **已完成**: 16.1-16.3 (i18n/日志/配置) + 16.4-16.9 评估
>
> **延后任务** (移至 Phase 17):
> - 16.1.4 移除 .ini 语言包依赖
> - 16.2.2 异常报告集成
> - 16.3.2 敏感配置加密
> - 16.5.2 同步任务历史
> - 16.8.2 断路器模式

---

## Phase 17: UniBase 深度集成 - ✅ 已完成 2025-12-24 - 详见 history.md

---

## Phase 19: 功能补全与优化 (当前)

### 19.1 Unlock 模块解锁 (P1) - ✅ 已完成 2026-02-11
- ✅ **默认全功能解锁** — uOmniSyncUnlock.pas
  - 所有边界检查直接返回解锁版值，接口保留

### 19.2 剪贴板快捷键 (P1) - ✅ 已完成 2026-02-11
- ✅ **实现 haQuickSendClipboard** — uMainForm.pas
  - WinAPI 读取剪贴板 (CF_HDROP/CF_UNICODETEXT)
  - 自动调用 SendFiles/SendText 发送
  - i18n 支持 (zh-CN/en-US)

### 19.3 屏幕共享差分编码 (P2) - ✅ 已完成 2026-02-11
- ✅ **CaptureLoop 使用 CaptureFrame** — uSyncScreenShare.pas
  - 广播端：使用 TScreenCapture.CaptureFrame 自动判断关键帧/增量帧
  - 增量帧通过 BuildDeltaFrame 发送脏矩形区域
  - 观看端：ProcessPacket 分离处理 ftKeyFrame/ftDeltaFrame，增量帧绘制到对应区域

### 19.4 同步切换快捷键 (P3) - ✅ 已完成 2026-02-11
- ✅ **实现 haToggleSync** — uMainForm.pas
  - 有运行任务则全部暂停，否则全部启动
  - 复用已有的 HandleTrayStartAllClick / HandleTrayPauseAllClick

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
