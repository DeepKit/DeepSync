# OmniSync 全能同步

跨平台文件同步工具，基于 Delphi FMX 框架开发。

## 特性

- 🖥️ 多平台支持 (Windows/macOS/Android)
- 📁 本地文件同步
- 📱 多设备同步 (基于 Syncthing)
- 🎨 现代化界面设计

## 项目结构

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

## 依赖

- Delphi FMX 框架
- Syncthing (可选，用于多设备同步)

## 相关项目

- `syncLocal` - VCL 版本 (本地同步)

## 设计参考

- 界面设计稿: `../docs/ui/design-light-fresh.svg`
- 任务规划: `../docs/tasks.md`
