# Contributing to DeepSync

感谢您对 DeepSync 项目的关注！我们欢迎各种形式的贡献�?

Thank you for your interest in contributing to DeepSync! We welcome all kinds of contributions.

---

## 📋 目录 / Table of Contents

- [行为准则 / Code of Conduct](#行为准则--code-of-conduct)
- [如何贡献 / How to Contribute](#如何贡献--how-to-contribute)
- [翻译贡献 / Translation Contributions](#翻译贡献--translation-contributions)
- [提交规范 / Commit Guidelines](#提交规范--commit-guidelines)
- [开发环�?/ Development Setup](#开发环�?-development-setup)
- [代码规范 / Code Style](#代码规范--code-style)

---

## 行为准则 / Code of Conduct

请保持友善和尊重。我们致力于为每个人提供一个欢迎的环境�?

Please be kind and respectful. We are committed to providing a welcoming environment for everyone.

---

## 如何贡献 / How to Contribute

### 报告 Bug / Report Bugs

1. 检�?[Issues](../../issues) 确认问题未被报告
2. 创建�?Issue，使�?Bug Report 模板
3. 提供详细的复现步骤、系统环境、日志等信息

### 功能建议 / Feature Requests

1. �?[Issues](../../issues) 搜索相似建议
2. 创建�?Issue，使�?Feature Request 模板
3. 描述您希望的功能和使用场�?

### 代码贡献 / Code Contributions

1. Fork 本仓�?
2. 创建功能分支: `git checkout -b feature/your-feature`
3. 提交更改 (遵循[提交规范](#提交规范--commit-guidelines))
4. 推送到您的 Fork: `git push origin feature/your-feature`
5. 创建 Pull Request

---

## 翻译贡献 / Translation Contributions

DeepSync 支持多语言，我们非常欢迎翻译贡献！

### 翻译文件位置

```
langs/
├── zh-CN.ini      # 简体中�?(参考文�?
├── en-US.ini      # English (参考文�?
├── de-DE.ini      # Deutsch
├── fr-FR.ini      # Français
├── ja-JP.ini      # 日本�?
├── ko-KR.ini      # 한국�?
└── ...            # 更多语言
```

### 改进现有翻译

1. 找到对应语言�?`.ini` 文件
2. 对照 `zh-CN.ini` �?`en-US.ini` 检查翻�?
3. 修正不准确或不自然的翻译
4. 提交 PR，标题格�? `i18n(xx-XX): improve translation`

### 添加新语言

1. 复制 `en-US.ini` 作为模板
2. 重命名为目标语言代码，例�?`pt-BR.ini`
3. 翻译所有文�?
4. �?`Languages` 表中注册新语言 (可�?
5. 提交 PR，标题格�? `i18n: add Portuguese (Brazil)`

### 翻译注意事项

- **保持键名不变**: 只翻�?`=` 后面的�?
- **保留占位�?*: `%s`, `%d`, `%.2f` 等必须保�?
- **保留表情符号**: �?`🔍`, `📝` 等保持原�?
- **长度适中**: 翻译后文字不应过长影�?UI 布局
- **语境理解**: 参考代码理解文本使用场�?

### 翻译示例

```ini
; 正确 �?
FileQueued=文件已加入队�?(位置: %d): %s
FileQueued=File queued (position: %d): %s

; 错误 �?- 丢失占位�?
FileQueued=文件已加入队�?
```

---

## 提交规范 / Commit Guidelines

我们使用 [Conventional Commits](https://www.conventionalcommits.org/) 规范�?

### 格式

```
<type>(<scope>): <description>

[optional body]

[optional footer]
Co-Authored-By: Your Name <your@email.com>
```

### Type 类型

| Type | 说明 |
|------|------|
| `feat` | 新功�?|
| `fix` | Bug 修复 |
| `docs` | 文档更新 |
| `style` | 代码格式 (不影响功�? |
| `refactor` | 重构 (无新功能或修�? |
| `perf` | 性能优化 |
| `test` | 测试相关 |
| `chore` | 构建/工具/依赖 |
| `i18n` | 国际�?翻译 |

### Scope 范围 (可�?

- `core` - 核心模块
- `ui` - 界面相关
- `sync` - 同步功能
- `quickshare` - 快传功能
- `screen` - 屏幕共享
- `cloud` - 云存�?
- `i18n` - 国际�?

### 示例

```bash
# 新功�?
feat(quickshare): add drag-and-drop file sending

# Bug 修复
fix(sync): prevent infinite loop on symlink

# 文档
docs: update README with FAQ section

# 翻译
i18n(ja-JP): improve screen share translations

# 重构
refactor(core): extract retry logic to TNetworkResilience
```

### 中文提交

中文提交也是可以�?

```bash
feat(设备): 添加设备预览功能
fix(同步): 修复符号链接递归问题
docs: 更新 README 添加 FAQ
```

---

## 开发环�?/ Development Setup

### 系统要求

- **IDE**: RAD Studio 12 Athens (Delphi 12)
- **OS**: Windows 10/11 x64
- **依赖**: DeepBase 框架

### 构建步骤

1. 克隆仓库
   ```bash
   git clone https://github.com/user/DeepSync.git
   cd DeepSync
   ```

2. 打开 `DeepSync.dproj`

3. 配置 DeepBase 路径
   - Project Options �?Delphi Compiler �?Search Path
   - 添加 `D:\_Progs\02Business\DeepBase\Core` �?`\FMX`

4. 编译运行 (F9)

### 目录结构

```
DeepSync/
├── src/
�?  ├── core/          # 核心业务逻辑
�?  ├── forms/         # 窗体 (UI)
�?  └── frames/        # 可复用组�?
├── langs/             # 语言文件
├── docs/              # 文档
├── tests/             # 单元测试
└── resources/         # 图标/图片资源
```

---

## 代码规范 / Code Style

### Delphi 代码规范

1. **命名约定**
   - 类型前缀 `T`: `TMainForm`, `TQuickShareManager`
   - 接口前缀 `I`: `ICloudStorage`
   - 字段前缀 `F`: `FConnection`, `FConfig`
   - 方法使用 PascalCase: `SendFile`, `LoadSettings`

2. **文件组织**
   - 一个单元一个类 (大型�?
   - 单元名与主类名对�? `uMainForm.pas` �?`TMainForm`

3. **注释**
   - 公共方法添加 XML 文档注释
   - 复杂逻辑添加行内注释
   - 使用英文或中文，保持一�?

4. **国际�?*
   - **禁止硬编码中�?英文**: 使用 `T()` 函数
   - 所有用户可见文本必须走 i18n

### 示例

```pascal
/// <summary>
/// 发送文件到指定设备
/// </summary>
/// <param name="AFilePath">文件路径</param>
/// <param name="ADeviceId">目标设备 ID</param>
/// <returns>发送是否成�?/returns>
function TQuickShareManager.SendFile(const AFilePath, ADeviceId: string): Boolean;
begin
  // 检查文件是否存�?
  if not FileExists(AFilePath) then
  begin
    LogWarn(T('QuickShare.FileNotExist'), [AFilePath]);
    Exit(False);
  end;
  
  // 执行发�?
  Result := DoSendFile(AFilePath, ADeviceId);
end;
```

---

## 🙏 致谢 / Acknowledgments

感谢所有贡献者的付出�?

Thanks to all contributors for their efforts!

---

如有问题，请�?[Issues](../../issues) 中提出或联系维护者�?

If you have any questions, please open an [Issue](../../issues) or contact the maintainers.
