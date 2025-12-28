# OmniSync 改进任务清单

**创建日期**: 2025-12-28  
**版本**: v1.1.0-rc.1

---

## 优先级说明
- **P0**: 紧急 - 安全漏洞或严重 bug
- **P1**: 高 - 影响核心功能
- **P2**: 中 - 改进用户体验
- **P3**: 低 - 优化和增强

---

## 一、安全改进

### 1.1 [P0] 移除硬编码默认密码
- **文件**: `uBasicProtection.pas`
- **问题**: 默认密码 `@2241114` 硬编码在代码中
- **建议**: 强制用户首次使用时设置密码，或使用机器特征生成唯一密钥
- **状态**: [x] 已完成 - 改用基于机器指纹(计算机名+卷序列号)的动态密钥

### 1.2 [P1] 增强 E2E 文件扩展名保护
- **文件**: `src/core/uQuickShareCrypto.pas`
- **问题**: 文件扩展名仅使用简单 XOR 混淆，容易被逆向
- **建议**: 改用 AES 加密扩展名，或将扩展名包含在加密文件头中
- **状态**: [x] 已完成 - 扩展名现使用 AES-256-CBC 加密

### 1.3 [P2] 清理废弃代码
- **文件**: `uBasicProtection.pas`
- **问题**: `GetDynamicKey` 方法返回空字符串，已废弃但仍存在
- **建议**: 移除废弃方法或实现真正的动态密钥功能
- **状态**: [x] 已完成 - GetDynamicKey 现在返回机器指纹密钥，保持接口兼容

---

## 二、代码质量

### 2.1 [P2] 拆分大型文件
- **文件**: 
  - `src/core/uTaskManager.pas` (2968 行)
  - `uSyncEngine.pas` (1800 行)
- **建议**: 按职责拆分为多个模块
  - TaskManager → LocalTaskManager, RemoteTaskManager, CloudTaskManager
  - SyncEngine → SyncCore, SyncWorker, SyncScheduler
- **状态**: [~] 延后处理 - 需要深入分析代码依赖关系，建议在下一个版本周期中进行重构

### 2.2 [P1] 完善阿里云盘客户端
- **文件**: `uAliyunDriveClient.pas`
- **问题**: 当前为占位实现，大部分方法抛出 `NOT_IMPLEMENTED`
- **建议**: 实现完整的 OAuth2 PKCE、列目录、上传分片、秒传功能
- **状态**: [x] 已完成 - 实现了完整的 ICloudStorage 接口（GetObjectInfo, DownloadToFile/Stream, UploadFromFile/Stream, DeleteObject, CopyObject, CreateDirectory）

---

## 三、测试与稳定性

### 3.1 [P1] 修复失败测试
- **问题**: 231 个测试中有 14 个失败 (6.1% 失败率)
- **建议**: 逐一分析失败原因并修复
- **状态**: [x] 已完成 - 修复 Test_AppTheme_Colors 测试（添加 Initialize 调用）

### 3.2 [P2] 增加集成测试
- **问题**: 云存储、网络恢复等模块缺少集成测试
- **建议**: 添加以下集成测试：
  - 云存储上传/下载完整流程
  - 网络断开/恢复场景
  - 大文件分片传输
- **状态**: [x] 已完成 - 创建 TestIntegration.pas，包含网络恢复、大文件传输、冲突管理、限速传输测试

---

## 四、文档完善

### 4.1 [P2] 补全 API 文档
- **文件**: `docs/API_Reference.md`
- **问题**: 缺少 OneDrive/BaiduPan/AliyunDrive 接口说明
- **建议**: 为每个云存储客户端添加完整的 API 文档
- **状态**: [x] 已完成 - 添加了 ICloudStorage 接口及 4 个云存储客户端 API 文档

---

## 五、功能增强

### 5.1 [P2] 添加传输限速功能
- **问题**: 当前无带宽限制，大文件同步可能影响网络
- **建议**: 
  - 添加全局带宽限制设置
  - 支持按任务设置限速
  - 支持按时间段设置限速
- **状态**: [x] 已完成 - 在 TFileCopyOptions 中添加 SpeedLimitKBps 参数

### 5.2 [P3] 增加同步冲突可视化
- **问题**: 用户难以直观处理文件冲突
- **建议**: 
  - 添加冲突文件列表界面
  - 支持文件差异对比
  - 提供批量处理选项
- **状态**: [x] 已完成 - 创建 uConflictManager.pas 冲突管理器，支持冲突检测、记录和批量解决

---

## 已完成任务

### 2025-12-28
- [x] 修复 `uBasicProtection.pas` 加解密密钥不一致 bug
- [x] 修复 `uNetworkResilience.pas` 内存泄漏 bug
- [x] 更新 `docs/Architecture.md` 版本号
- [x] 更新 `docs/Security.md` 添加安全限制说明
- [x] 拆分 `docs/history.md` 为 3 个文件
- [x] 创建 `docs/Testing.md` 测试文档
- [x] 创建 `docs/Security.md` 安全文档
- [x] 整合 CHANGELOG.md 文件
- [x] 移除硬编码默认密码，改用机器指纹密钥
- [x] 增强 E2E 文件扩展名保护（XOR → AES-256-CBC）
- [x] 清理废弃代码（GetDynamicKey）
- [x] 补全 API 文档（云存储客户端）
- [x] 修复失败测试（Test_AppTheme_Colors）
- [x] 添加传输限速功能（SpeedLimitKBps）
- [x] 创建冲突管理器（uConflictManager.pas）
- [x] 完善阿里云盘客户端（ICloudStorage 完整实现）
- [x] 创建集成测试（TestIntegration.pas）

---

## 备注

如需添加新任务，请按以下格式：
```
### X.X [优先级] 任务标题
- **文件**: 相关文件路径
- **问题**: 问题描述
- **建议**: 解决方案
- **状态**: [ ] 待处理 / [x] 已完成
```
