# DeepSync — Delphi 13.1 迁移记录

> 项目：DeepSync（同步工具, FMX + Skia, Win32/Win64）
> 分组：Group C — IDE 类 & 编辑器（优先级 4）
> 开始日期：2026-05-09

---

## 阻塞项

- [ ] 0.1 确认 DeepBase 已完成 13.1 迁移 — `[BLOCKED: DeepBase]`
- [ ] 全项目 Clean + Build（等 DeepBase BPL 就绪后重试）
- [ ] 冒烟测试（等 exe 可生成后执行）
- 阻塞原因：uses DeepBase.Manager / Config / Persistence.Manager.FireDAC
- 预计解除：DeepBase 迁移完成后

## 已完成项

- [x] 0.2 打 git tag `pre-d13-deepsync`
- [x] 0.4 创建分支 `upgrade/delphi-13`
- [x] 1.1 更新 build.bat 调用 `delphi-13.1.bat`
- [x] 1.2 升级 dproj（DeepSync + Agent + ScreenAgent，ProjectVersion 20.4）
- [x] 1.3 DeepBase BPL 引用（相对路径，无硬编码版本号）
- [x] 1.4 Search Path 清理（移除 Studio\23.0 硬编码路径，FastReport BPL 更新为 370 版本号）
- [x] 3.1 语法现代化（uStoragePaths.pas：inline var + ternary）

## 迁移要点

- 项目包含 3 个 dproj：DeepSync（主 UI）、DeepSync.Agent（后台服务）、DeepSync.ScreenAgent（屏幕共享）
- 主项目有 `SKIA` define，依赖 Skia4Delphi（通过 DeepBase.FMX 间接）
- 发现并修复：Excluded_Packages 中有 5 个 FastReport BPL 硬编码 Studio\23.0 路径 → 改为 `$(BDSCOMMONDIR)\Bpl\*370.bpl`
- Warning 基线：无历史 build log，需 DeepBase 就绪后首次编译时记录

## 注意事项

- DeepSync 有独立 git 仓库，分支和 tag 已正确创建
- compile_check.bat / compile_test.bat 等脚本未更新（非主要编译入口，保留原样）


---

## DeepBase 13.1 集成记录（2026-05-10）

### 集成状态

- **DeepBase 分支**：`upgrade/delphi-13`
- **DeepBase commit**：`68356aa` (HEAD)
- **Delphi 版本**：13.1 Florence / BDS 37.0
- **编译结果**：✅ 成功
- **输出 exe**：`bin\Win64\Release\DeepSync.exe` (26MB)
- **编译行数**：90,535 行
- **编译耗时**：5.33 秒

### 修改过的文件

- `DeepSync/DeepSync.dproj` — Search Path 新增 `..\DeepBase\TestResults\dcu64` 和 `dcp64` 优先查找；新增 `..\DeepBase\Features` 目录

### 无 DeepBase 断链

所有 `uses DeepBase.*` 正确解析。

### 仍需人工确认

- [ ] 冒烟测试：启动 DeepSync.exe 验证同步功能
- [ ] Agent / ScreenAgent 两个子项目编译
- [ ] Win32 平台编译
