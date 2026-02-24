# OmniSync 开发历史

**版本**: v1.1.0-rc.3  
**更新时间**: 2026-02-21

---

本文档已拆分为多个文件以便于维护：

| 文件 | 阶段 | 时间范围 |
|------|------|----------|
| [history-phase-1-6.md](history-phase-1-6.md) | Phase 1-6 | 2025-11-27 ~ 2025-12-02 |
| [history-phase-7-9.md](history-phase-7-9.md) | Phase 7-9 | 2025-12-03 ~ 2025-12-12 |
| [history-phase-10-17.md](history-phase-10-17.md) | Phase 10-17 | 2025-12-12 ~ 2025-12-24 |
| [bugfix.md](bugfix.md) | 代码审查 & Bug 修复 | 2026-02-11 ~ 2026-02-21 |
| 本文件 (下方) | Phase 18-21 | 2026-02-11 |

---

## 版本摘要

| 版本 | 日期 | 主要功能 |
|------|------|----------|
| v1.0.0 | 2025-12-14 | 初始发布：同步引擎、快传、屏幕共享 |
| v1.1.0-beta.1 | 2025-12-15 | S3 云存储、20 语言支持 |
| v1.1.0-beta.2 | 2025-12-16 | UniBase 集成、百度网盘、OneDrive |
| v1.1.0-rc.1 | 2025-12-24 | 设备预览、弹性容错、健康检查、主题系统 |
| v1.1.0-rc.2 | 2026-02-12 | 文档审计、代码审查、24 个 bug 修复、功能补全、同步引擎优化 |
| v1.1.0-rc.3 | 2026-02-21 | 安全审计、代码质量改进（进行中） |

---

## 统计信息

- **代码统计**: 200+ 个源文件, 65000+ 行代码
- **测试文件**: 16 个测试单元，新增用户行为测试
- **测试状态**: 282 个测试, 268 通过, 14 忽略, 0 失败
- **功能完成度**: Phase 21 完成，Phase 22 进行中
- **Bug 修复**: 38 个 (7×P0 + 12×P1 + 19×P2)，详见 [bugfix.md](bugfix.md)

---

## Phase 18: 文档审计与代码审查 — 2026-02-11
- 交叉验证 docs/ 与源码，修复 7 项失配，更新 10 个文档，删除 9 个冗余文件
- 全量审查 55 个 .pas 文件，发现并修复 12 个 bug (4×P0 + 4×P1 + 4×P2)

## Phase 19: 功能补全 — 2026-02-11
- Unlock 模块默认全功能解锁 (uOmniSyncUnlock.pas)
- 剪贴板快捷键 haQuickSendClipboard — WinAPI 读取剪贴板自动发送
- 屏幕共享增量编码 — CaptureFrame 自动判断关键帧/增量帧，脏矩形广播
- 同步切换快捷键 haToggleSync — 一键暂停/启动所有任务
- 局域网自动同步审查，修复 5 个 bug (1×P0 + 2×P1 + 2×P2)

## Phase 20: 功能树深度审计与同步引擎优化 — 2026-02-11~12
### 20.1 全功能树深度审计
- 覆盖 10 个分支（文件操作/数据库/云存储/快传/屏幕共享/连接/任务/安全/基础设施/UI）
- 修复 3 个问题 (1×P0 + 1×P1 + 1×P2)

### 20.2 稳定性与性能优化
- 传输协议 payload size 上限防护（`MAX_TRANSFER_PAYLOAD`）
- 传输协议端序显式化（统一网络字节序 BE）
- 屏幕共享协议统一/去重（TCP 直连与 P2P 统一使用 uScreenShareProtocol）
- 传输层异常包/超时测试用例补齐

### 20.3 核心同步引擎优化
- DB 增量跳过（file_states 表记录已同步文件状态，下次扫描跳过未变化文件）
- 源文件信息预读（减少每个文件 2-4 次磁盘 I/O）
- BatchUpdateFileStates 事务批量更新
- 同步历史记录（Execute 调用 CreateSyncHistory 记录时间/状态/统计）
- ExecuteIncremental ToLower 缓存
- SafeCopyWithRetry 等待时间优化 (10s/120s → 2s/30s)
- 修复 file_states UNIQUE 约束 (bug #21)

### 20.4 同步日志与 Bug 修复
- 新增可配置文件传输日志间隔 `LogIntervalFiles`（默认 20，扫描+复制阶段均支持）
- 修复注册表路径双反斜杠 bug：uDelayedDelete.pas + uSyncEngine.pas (#22 P1, #23 P1)
- 修复 SyncOneDirection / MoveToRecycle 路径拼接 bug (#24 P0)
- 修复 FireDAC VCL 弹窗导致控制台测试卡死
- 新增 16 个同步集成测试（TestSyncIntegration），全部通过

## Phase 21: 安全审计与代码质量改进 — 2026-02-21 ✅ 已完成
### 21.0 全面代码审查
- 覆盖核心模块：uSyncEngine、uSyncDatabase、uS3Client、uQuickShareManager、uLogger、uPathSecurity、uOAuthPKCE
- 发现 7 个新问题 (3×P0 + 4×P1)

### 21.1 安全修复 (P0) ✅ 已完成
- **#24 OAuth PKCE 随机数安全**: 改用 CryptoAPI `CryptGenRandom` 生成加密安全随机数
- **#25 TerminateThread 危险**: 改用 `TThread.WaitFor` 优雅等待线程退出，超时记录警告
- **#26 DPAPI 不可移植**: 新增 `UsePortableEncryption` 属性，支持 AES-256-CBC 便携式加密

### 21.2 代码质量修复 (P1) ✅ 已完成
- **#27 路径遍历检测**: 新增 URL 编码检测，添加 `SanitizePath` 方法
- **#28 SQL 事务异常**: 回滚后重新抛出 `EDatabaseException`
- **#29 XML 解析 DoS**: 新增 `SafeParseXML`，限制大小(10MB)/深度(20)/节点数(10000)
- **#30 异常吞噬**: 为关键空 except 块添加日志记录

### 21.3 代码风格改进 (P2) ✅ 已完成
- **#31 超长函数拆分**: `SyncOneDirection` 拆分为 5 个辅助方法（`LoadFileStateMap`、`DetermineNeedCopy`、`ExecuteParallelCopy`、`ExecuteSequentialCopy`、`BatchSaveFileStates`）
- **#32 魔法数字**: 提取为命名常量（`SYNC_SCAN_BATCH_SIZE`、`SYNC_RETRY_COUNT` 等）
- **#33 未使用变量**: 移除 `TotalFiles` 变量
- 待办：统一命名风格、TThread.Queue 优化（低优先级）

## Phase 22: 用户行为测试 — 2026-02-21 ✅ 已完成
### 22.1 测试框架创建
- 新增 `TestUserBehavior.pas` 用户行为 Mock 测试文件
- 实现 `TMockUIController` 模拟 UI 控制器（记录点击、输入、导航等操作）
- 实现 `TMockTaskManager` 模拟任务管理器（任务 CRUD、状态变更）
- 实现 `TMockFormValidator` 表单验证器（名称、路径校验）

### 22.2 测试场景覆盖
- 导航测试：切换到本地任务/快传/设置等页面
- 任务创建：有效输入、空名称、无效路径、相同源目标
- 任务操作：启动、暂停、删除、批量操作
- 表单交互：填写顺序、取消、编辑现有任务
- 快传功能：发送文件、发送文本
- 错误处理：错误显示、重试机制
- 端到端：完整任务工作流（创建→启动→暂停→删除）

## Phase 23: UI 修复 — 2026-02-22 ✅ 已完成
### 23.1 Emoji 乱码修复
- 移除 FMX .fmx 文件中的 Unicode emoji 字符（🏠🌐⚡🖥️等）
- 修复窗体：uNewLocalTaskForm, uNewRemoteTaskForm, uSettingsForm, uQuickShareForm, uDeviceManagerForm, uSidePanelFrame

### 23.2 任务卡片优化
- 尺寸调整：310x155 → 250x110 (高-30%, 宽-20%)
- 添加双击编辑功能：OnDblClick 事件处理器

### 23.3 编译问题修复
- 修复 uScreenCursorOverlay.pas 编码问题
- 编译验证通过：57793 行代码，0 错误
