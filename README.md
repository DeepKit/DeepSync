# OmniSync 全能同步

跨平台多功能同步与协作工具，基于 Delphi FMX 框架开发。

## 🎯 产品定位

OmniSync 是一款集 **文件同步 + 快传 + 屏幕协作** 于一体的跨平台工具，让多设备之间的数据流转和协作变得简单高效。

## ✨ 核心亮点

### 1. 多层级同步能力
- 📁 **本地同步**：同一设备内不同目录间的文件同步
- 🏠 **局域网同步**：家庭/办公室内多设备快速同步，无需互联网
- 🌐 **WebDAV 同步**：支持标准 WebDAV 协议，对接各类云存储/NAS
- 🔄 **远程同步**：集成 Syncthing，实现跨网络的端到端加密同步

### 2. 快传功能
- 📝 **文字快传**：一键发送文本/剪贴板内容到其他设备
- 🖼️ **图片快传**：快速传输截图、照片等图片文件
- 📦 **大文件快传**：高效传输大文件，支持断点续传

### 3. 屏幕协作（特色功能）
- 🖱️ **多鼠标共享屏幕**：多台设备的鼠标可同时操作同一屏幕
- 适用场景：远程协助、教学演示、多人协作

## 🖥️ 支持平台

- Windows (主力平台)
- macOS
- Android

## 🏗️ 项目结构

```
OmniSync/
├── OmniSync.dproj          # 主项目文件
├── OmniSync.dpr            # 项目源文件
├── src/
│   ├── core/               # 核心业务逻辑
│   │   └── uAppTheme.pas   # 主题/颜色定义
│   ├── frames/             # 可复用界面帧
│   │   ├── uTaskCardFrame.pas
│   │   └── uSidePanelFrame.pas
│   └── forms/              # 窗体
│       └── uMainForm.pas
├── resources/              # 资源文件 (图标/图片)
└── bin/                    # 编译输出
```

## 🔧 技术依赖

- Delphi FMX 框架
- Syncthing（集成，用于远程同步）
- WebDAV 协议支持

## 📚 相关项目

- `syncLocal` - VCL 版本 (本地同步)

## 🎨 设计参考

- 界面设计稿: `../docs/ui/design-light-fresh.svg`
- 任务规划: `../docs/tasks.md`
