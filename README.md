# DeepSync 全能同步

<p align="center">
  <img src="resources/icon.png" alt="DeepSync Logo" width="128" height="128">
</p>

<p align="center">
  跨平台多功能同步与协作工具，集文件同�?+ 快传 + 屏幕协作于一�?
</p>

<p align="center">
  <a href="#-快速开�?>快速开�?/a> �?
  <a href="#-核心功能">核心功能</a> �?
  <a href="#-路线�?>路线�?/a> �?
  <a href="#-faq">常见问题</a> �?
  <a href="docs/User_Manual_EN.md">English</a>
</p>

---

## 🚀 快速开�?

1. **下载安装**: �?[Releases](../../releases) 页面下载最新版�?
2. **运行程序**: 双击 `DeepSync.exe` 启动
3. **创建任务**: 点击�? 新建任务”按钮，选择同步源和目标目录
4. **开始同�?*: 点击同步按钮，享受无缝的文件同步体验

## �?核心功能

| 功能 | 说明 |
|------|------|
| 📁 **多层级同�?* | 本地 / 局域网 / WebDAV / Syncthing P2P |
| ☁️ **云存�?* | S3 / OneDrive / 百度网盘 / 阿里云盘 |
| �?**快传** | 文字/图片/文件一键发送，支持 E2E 加密 |
| 🖥�?**屏幕共享** | 多鼠标共享屏幕，远程协助/教学演示 |
| 🌐 **多语言** | 支持 20+ 种语言，自动跟随系统语言 |
| 🎨 **主题** | 浅色 / 深色 / 跟随系统 |

> 📖 详细功能说明请查�?[docs/User_Manual_EN.md](docs/User_Manual_EN.md)

## 🖥�?支持平台

- �?Windows 10/11 (x64)
- 🚧 macOS (Planned)
- 🚧 Android (Planned)

## 📌 路线�?

### �?已完�?
- [x] Phase 1-13: 核心同步引擎、Syncthing 集成、云存储、快传、屏幕共�?
- [x] Phase 14: 设备预览、E2E 加密、QR 码配对、全局快捷�?
- [x] Phase 15.1: 文档完善 (README/CHANGELOG/CONTRIBUTING)
- [x] Phase 16-17: DeepBase 集成、主题系统、弹性容错、健康检查、同步任务历�?MRU
- [x] CI/CD 工作流接入（GitHub Actions�?
- [x] 异常报告模块接入（Sentry + DSN 配置�?

### 💡 规划�?
- [ ] Google Drive 主流程接入（已实现客户端单元，待接入任务�?工厂/UI�?
- [ ] Linux/macOS 平台落地（已完成抽象层，待平台特定实现）

> 📝 完整任务详情请查�?[docs/tasks.md](docs/tasks.md)

## �?FAQ

<details>
<summary><b>问：如何添加新设备进行同步？</b></summary>

1. 在两台设备上都安�?DeepSync
2. 打开“设备”页面，点击“显�?QR 码�?
3. 另一台设备扫码或手动输入设备 ID
4. 两台设备互相确认，即可开始同�?
</details>

<details>
<summary><b>问：快传功能如何使用�?/b></summary>

1. 确保两台设备在同一局域网且已连接 Syncthing
2. 在“快传”页面选择目标设备
3. 拖放文件或输入文字，点击“发送�?
4. 接收方自动收到并播放提示�?
</details>

<details>
<summary><b>问：支持哪些云存储？</b></summary>

- **S3 兼容**: AWS S3、阿里云 OSS、腾�?COS、MinIO、华�?OBS
- **国内云盘**: 百度网盘、阿里云�?
- **国际云盘**: OneDrive (Google Drive 规划�?
</details>

<details>
<summary><b>问：如何切换语言�?/b></summary>

1. 打开“设置”页�?
2. 在“语言”分组中选择目标语言
3. 或开启“跟随系统”自动匹配系统语言
</details>

> 💬 更多问题请查�?[docs/User_Manual_EN.md#troubleshooting](docs/User_Manual_EN.md#troubleshooting) 或提�?[Issue](../../issues)

## 🛠�?开�?

### 技术栈
- **框架**: Delphi FMX (RAD Studio 12 Athens)
- **同步**: Syncthing P2P + WebDAV
- **数据�?*: SQLite + DeepBase
- **加密**: AES-256 / DPAPI

### 测试基线
- 最新全�?DUnitX 基线已于 `2026-03-11` 验证：`322 found / 319 passed / 3 ignored / 0 failed / 0 errored`
- 详细测试说明与结果文件约定见 [docs/Testing.md](docs/Testing.md)

### 构建
```bash
# 使用 RAD Studio 打开 DeepSync.dproj
# 或使用命令行编译
msbuild DeepSync.dproj /p:Configuration=Release /p:Platform=Win64
```

### 目录结构
```
DeepSync/
├── data/          # 运行时数据库、云任务 JSON、QuickShare 数据目录
├── src/
�?  ├── core/      # 核心业务逻辑
�?  ├── forms/     # 窗体
�?  └── frames/    # 可复用组�?
├── langs/         # 多语言文件
├── docs/          # 文档
└── resources/     # 资源文件
```

> `root.txt` 由 `DeepBase.Manager` 统一管理，用于定位数据库文件和 assets 目录。发行阶段与 exe 同目录；开发阶段由人工填写（仅一行：项目根目录路径）。所有运行时数据统一落到 `<RootPath>\data\`。

> 📚 架构详情请查�?[docs/Architecture.md](docs/Architecture.md)

## 🤝 贡献

欢迎贡献代码、文档或翻译！请查看 [CONTRIBUTING.md](CONTRIBUTING.md) 了解贡献流程�?

## 📄 许可�?

本项目采�?MIT 许可证�?

---

<p align="center">
  Made with ❤️ by DeepSync Team
</p>
