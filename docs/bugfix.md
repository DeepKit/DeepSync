# OmniSync Bug修复记录

**创建日期**: 2025-12-07
**更新日期**: 2025-12-15

---

## 2025-12-14 Phase 11.1 S3 云存储 Bug 修复

### S3 客户端修复

| Bug | 文件 | 描述 | 修复方案 |
|-----|------|------|----------|
| FOwnsConfig 所有权 | `uS3Client.pas` | 配置对象所有权管理不清 | 明确 FOwnsConfig 标志，仅在拥有时释放 |
| AbortMultipartUpload | `uS3SyncProvider.pas` | 分片上传异常时未中止 | 在 except 块中调用 AbortMultipartUpload |
| XML Doc.Active | `uS3Client.pas` | XML 文档解析时 Active 状态未检查 | 添加 Doc.Active 检查 |
| Stream Position | `uS3SyncProvider.pas` | 流位置未重置导致重试失败 | 上传前重置 Stream.Position := 0 |

### 修改的文件

- `src/core/uS3Client.pas` - FOwnsConfig 和 XML 修复
- `src/core/uS3SyncProvider.pas` - AbortMultipart 和 Stream Position 修复

---

## 2025-12-12 Phase 10.0.1 i18n 国际化完成 - 编译器错误修复

### 编译器错误修复

| Bug | 文件 | 描述 | 修复方案 |
|-----|------|------|----------|
| Missing implementation keyword | `uQuickShareManager.pas` (line 130) | 缺少 implementation 关键字导致编译失败 | 添加 implementation 关键字在类实现前 |
| Unused unit import | `uSyncDatabase.pas` | 冗余的 uWebDAVClient 单元引用 | 移除导入，使用简单的 URL 前缀检查替代 |
| Missing FMX units | `uScreenShareToolbarForm.pas` | 缺少 System.Types, System.UITypes, FMX.Graphics | 添加必需的单元导入 |
| Missing FMX units | `uQuickShareForm.pas` | 缺少 System.Rtti, System.StrUtils | 添加必需的单元导入 |
| Missing unit import | `uMainForm.pas` | 缺少 FMX.TabControl | 添加 FMX.TabControl 单元导入 |
| Unit import conflict | `uScreenShareToolbarForm.pas` | Winapi.ShellAPI 与 FMX 冲突 | 将 Winapi.ShellAPI 移到 implementation section，添加 Windows ifdef |
| Deprecated method | `uScreenCursorOverlay.pas` (3处) | 使用过时的 DisposeOf 方法 | 替换为 Free 方法 |
| Invalid static keyword | `uAppTheme.pas` | 类方法声明中使用了无效的 static 关键字 | 移除 static 关键字 |
| String method incompatibility | Multiple files | IsEmpty/IsType 等方法不兼容 | 使用备选语法 (Length() = 0, 类型检查等) |
| MessageDialog incompatibility | `uQuickShareForm.pas` | MessageDialog 回调签名不兼容 | 简化实现，移除不兼容的回调 |
| TForm Align property | `uMainForm.pas` (4处) | FMX 中 Align 属性不支持 | 注释掉 4 处 Align 属性设置 |

### 改进

- i18n 审计完成：372 个语言键完全引用
- 零缺失键覆盖：zh-CN.ini 和 en-US.ini 完全同步
- 代码扫描：57 个 Pascal 文件，0 个硬编码中文字符串
- 编译输出：Win64 Release 23.91 MB
- 测试通过：40/40 DUnitX 测试

### 修改的文件

- `uQuickShareManager.pas` - 添加 implementation 关键字
- `uSyncDatabase.pas` - 移除冗余的 uWebDAVClient 导入
- `uScreenShareToolbarForm.pas` - 添加 FMX 单元，移动 ShellAPI 到 implementation
- `uQuickShareForm.pas` - 添加缺失的单元，简化 MessageDialog
- `uMainForm.pas` - 添加 TabControl，注释掉 Align 属性
- `uScreenCursorOverlay.pas` - 用 Free 替换 DisposeOf
- `uAppTheme.pas` - 移除 static 关键字
- 多个文件 - 修复字符串方法兼容性
- `.gitignore` - 添加构建产物排除列表

---

## 2025-12-13 Phase 10.2.2 大文件同步加速 - 编译修复

### 语法错误修复

| Bug | 文件 | 描述 | 修复方案 |
|-----|------|------|----------|
| 属性语法错误 | `uParallelTransfer.pas:117` | `property IsOpen: Boolean read FMappingHandle <> 0` 不合法 | 改为 `function IsOpen: Boolean` 并添加实现 |
| 泛型类型推断 | `TestParallelTransfer.pas:396` | `Assert.AreEqual(100, Length(ReadData))` 类型不匹配 | 添加显式类型 `Assert.AreEqual<Integer>(...)` |

### 修改的文件

- `src/core/uParallelTransfer.pas` - IsOpen 属性改为函数
- `Tests/TestParallelTransfer.pas` - 添加泛型类型声明

---

## 2025-12-13 Phase 10.2.1 屏幕共享编码优化 - 编译修复

### 类型冲突修复

| Bug | 文件 | 描述 | 修复方案 |
|-----|------|------|----------|
| TFrameType 类型冲突 | `uScreenCapture.pas` | TFrameType 与 uScreenShareProtocol.TFrameType 名称冲突 | 重命名为 TCaptureFrameType (cftKeyFrame/cftDeltaFrame) |
| TFrameData 类型冲突 | `uScreenCapture.pas` | TFrameData 与其他模块名称冲突 | 重命名为 TCaptureFrameData |

### 缺失单元修复

| Bug | 文件 | 描述 | 修复方案 |
|-----|------|------|----------|
| GetTickCount64 未定义 | `uAdaptiveEncoder.pas` | 缺少 Winapi.Windows 单元导入 | 添加 Winapi.Windows 到 uses 子句 |
| Vcl.Graphics 缺失 | `TestScreenCapture.pas` | 测试代码缺少 Vcl.Graphics 单元 | 添加 Vcl.Graphics 到 uses 子句 |

### 已知问题

| 问题 | 描述 | 状态 |
|------|------|--------|
| TCriticalSection 内存警告 | 测试运行时显示 "TCriticalSection x 2" 泄漏警告 | 已知 TThreadedQueue 问题，不影响生产环境 |

### 修改的文件

- `src/core/uScreenCapture.pas` - TCaptureFrameType/TCaptureFrameData 重命名
- `src/core/uAdaptiveEncoder.pas` - 添加 Winapi.Windows 导入
- `Tests/TestScreenCapture.pas` - 添加 Vcl.Graphics 导入

---

## 2025-12-12 快传队列泄漏修复与可测试性改进

### Bug 修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| Queue item leak | 退出时优先级队列中残留项未释放，可能导致内存泄漏 | `ClearQueue` 中手动释放队列项，并在 `Destroy` 中确保调用 `ClearQueue` |

### 改进

| 改进 | 描述 |
|------|------|
| 可测试性 | `TQuickShareManager.Create` 增加可选参数，允许在测试中关闭后台扫描/队列线程 |

### 修改的文件

- `src/core/uQuickShareManager.pas`
- `tests/TestQuickShareManager.pas`
- `tests/OmniSyncTests.dpr`

---

## 2025-12-10 UniBase 集成编译错误修复

### 编译器错误修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| Unit Not Found | UniBase.Manager unit not found | 添加 UniBase 路径到 dproj 的 DCC_UnitSearchPath |
| Unit Name Conflict | Delphi 将 `UniBase.xxx` 解析为单元引用而非对象方法 | 使用局部变量 `UB := UniBase.Manager.UniBase` 和快捷函数 `UBConfig`/`UBI18n` |
| Type Not Found | LANGID type undeclared | 添加 `Winapi.Windows.` 前缀 |
| MessageDialog Overload | 错误的参数签名 | 使用正确的 TDialogService.MessageDialog 签名 (5参数 + callback) |
| Thread Synchronize | TThread.Synchronize 在异步上下文中不能使用 nil | 改用 TThread.Queue(nil, ...) |
| Property vs Method | UBI18n.SetLanguage 不存在 | 使用属性赋值 `UB.I18n.CurrentLanguage := 'en-US'` |

### 修改的文件

- `OmniSync.dproj` - 添加 UniBase 单元搜索路径
- `OmniSync.dpr` - 修复 UniBase 初始化调用语法
- `uAppConfig.pas` - 修复 GetConfig/SetConfig 调用
- `uTaskManager.pas` - 修复 GetConfig 调用和 RootPath 访问
- `uMainForm.pas` - 修复 LANGID、MessageDialog、TThread.Synchronize、GetDataRootPath

---

## 2025-12-07 深度代码审查第二轮修复

### P1 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| 事件线程阻塞 | StopEventListener 可能阻塞60秒 | 增加超时处理机制 |
| 路径验证不足 | 路径输入缺少存在性/嵌套检查 | 增强验证逻辑（存在性/可创建性/嵌套检查） |
| 内存泄漏 | TSTFolderStatus 错误时未释放 | 添加释放逻辑+注释说明 |
| 误删风险 | 任务删除无确认 | 添加删除确认对话框 |

### P2 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| 广播消息风险 | 单实例使用 HWND_BROADCAST 不安全 | 改用 FindWindow 定向发送 |
| 子类化错误 | 托盘图标窗口子类化缺少错误处理 | 增加错误处理 |
| 空指针风险 | 存储条初始化时机不当 | 添加初始化时机保护 |
| 空列表 | 设备列表为空时无提示 | 添加空设备列表提示 |
| 过滤无效 | FileCategory 未传递到同步引擎 | 修复 FileCategory 传递 |

### P3 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| 代码重复 | 多处重复的 BrowseForFolder 代码 | 提取公共函数到 uDialogUtils.pas |

---

## 2025-12-06 深度代码审查第一轮修复

### P0 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| 递归同步 | 源/目标目录嵌套导致无限循环 | 检测嵌套并阻止创建无效配置 |

### P1 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| 窗口丢失 | 多屏切换时窗口可能在屏幕外 | 支持多屏到单屏时位置自动重置 |

### P2 级别修复

| Bug | 描述 | 修复方案 |
|-----|------|----------|
| Double Free | CancelTokens 可能被多次释放 | 统一在同步线程中释放资源 |
| 文件损坏 | 崩溃时配置文件可能被截断 | 原子文件写入 (先写 .tmp 再 MoveFileEx) |
| 内存占用 | UI 日志无限增长 | 限制 UI 日志行数 (Max 2000行) |
| 目录不完整 | 空文件夹不同步 | 支持空文件夹同步和自动创建目录 |
| 死循环 | 符号链接导致递归扫描 | 跳过 Symlink/Junction 递归 |

---

## 历史修复记录

详见 history.md 中各阶段的技术债务清理记录。
