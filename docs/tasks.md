# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-24
**状态**: ✅ 所有必要任务已完成，仅剩 P3 可选优化项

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
|| Phase 16 | UniBase 集成增强 (i18n/日志/配置) | 2025-12-24 |
|| Phase 14.2.2 | 设备预览 | 2025-12-24 |
|| Phase 17.5 | 弹性容错 (重试策略+断路器) | 2025-12-24 |
|| Phase 17.6 | 健康检查 | 2025-12-24 |
|| Phase 15.1 | 文档完善 (README/CHANGELOG/CONTRIBUTING) | 2025-12-24 |
|| Phase 17.7.3 | 同步任务历史 MRU | 2025-12-24 |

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

## Phase 17: UniBase 深度集成 (待开发)

> 优先级: P2/P3
> 目标: 进一步集成 UniBase 剩余能力

### 17.1 全局快捷键 (P2) - ✅ 已完成 2025-12-24
- ✅ **17.1.1 使用 UniBase.Hotkeys**
  - uGlobalHotkeys.pas - Windows API 快捷键注册
  - 集成 UniBase.Hotkeys 配置存储
  - 默认快捷键: Ctrl+Shift+V / Ctrl+Shift+O

### 17.2 浮动窗口状态保存 (P2) - ✅ 已完成 2025-12-24
- ✅ **17.2.1 ScreenViewerForm FormState**
  - 使用 UniBase.FormState 保存窗口位置
  - 关闭时保存，启动时恢复

### 17.3 快传历史持久化 (P2) - ✅ 已完成 2025-12-24
- ✅ **17.3.1 使用 UniBase.MRU**
  - TQuickShareManager 集成 MRU 持久化
  - MRU Category: QuickShare.Received / QuickShare.Sent
  - JSON 序列化历史项存储到 DisplayName
  - 启动时加载、发送/接收时保存、删除/清空时同步
  - 无效文件自动清理

### 17.4 主题系统 (P3) - ✅ 已完成 2025-12-24
- ✅ **17.4.1 深色/浅色主题切换**
  - 重构 uAppTheme.pas 为动态主题系统
  - TThemeMode 枚举: tmLight, tmDark, tmSystem
  - 类变量支持运行时切换颜色
  - DetectSystemTheme 读取 Windows 注册表 AppsUseLightTheme
  - OnThemeChanged 事件通知
  - UniBase.Config 持久化主题设置
- ✅ **17.4.2 设置页面主题选项**
  - uSettingsForm 添加主题选择 ComboBox
  - 支持跟随系统/浅色/深色三种模式
  - i18n 支持 (ThemeSection/ThemeMode/ThemeSystem/ThemeLight/ThemeDark)

### 17.5 弹性容错 (P3) - ✅ 已完成 2025-12-24 - 详见 history.md

### 17.6 健康检查 (P3) - ✅ 已完成 2025-12-24 - 详见 history.md

### 17.7 其他延后任务 (P3)
- ✅ **17.7.3 同步任务历史** - 已完成 2025-12-24
  - TaskManager.RecordTaskMRU 记录完成的任务
  - MRU Category: SyncTask.Local/Remote/Cloud
- ✅ **17.7.1 移除 .ini 语言包依赖** - 已完成 2025-12-24
  - uLanguageImporter.pas 导入 langs/*.ini 到 UniBase I18nTexts 表
  - 启动时自动检测版本并导入
- [ ] **17.7.2 异常报告集成** (P3 可选)
  - OmniSync 已有完整的 uExceptionHandler.pas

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
