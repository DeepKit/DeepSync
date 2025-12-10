# OmniSync Bug修复记录

**创建日期**: 2025-12-07
**更新日期**: 2025-12-10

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
