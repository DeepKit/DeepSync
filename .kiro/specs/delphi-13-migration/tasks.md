# DeepSync — Delphi 13.1 迁移任务包

> 所属分组：Group C（IDE 类 & 编辑器）— 组内优先级 4
> 项目定位：同步工具,小型项目,依赖相对独立
> 升级收益：跟随 DeepBase 自然迁移,低风险
> 前置条件：DeepBase 阶段 1 已完成（已解除，commit 68356aa）
> 总纲参考：`02Business/docs/delphi-13-migration/README.md`

---

## 阶段 0：准备

- [x] 0.1 确认 DeepBase 已完成 13.1 迁移（upgrade/delphi-13 @ 68356aa）
- [x] 0.2 打 git tag `pre-d13-deepsync`
- [x] 0.3 确认 12.3 下可编译,记录 Warning 基线
- [x] 0.4 创建分支 `upgrade/delphi-13`

## 阶段 1：环境切换

- [x] 1.1 更新编译脚本
- [x] 1.2 用 13.1 IDE 打开,升级 dproj（3 个：DeepSync / Agent / ScreenAgent）
- [x] 1.3 确认 DeepBase BPL 引用正确（相对路径，FastReport BPL 更新为 370）
- [x] 1.4 检查 Search Path（移除 Studio\23.0 硬编码）

## 阶段 2：编译修复

- [x] 2.1 Clean + Build（Win64 Release 成功，90,535 行 / 5.33s，产出 `bin\Win64\Release\DeepSync.exe` 26MB）
- [x] 2.2 修复编译错误（无错误）
- [x] 2.3 处理 Warning（评估结论：保持基线，不阻塞迁移）

## 阶段 3：语法现代化

- [x] 3.1 选 1 个核心文件做三元 + inline var 重构（uStoragePaths.pas）

## 阶段 4：DeepBase 13.1 集成收尾

- [x] 4.1 `DeepSync.dproj` Search Path 新增 `..\DeepBase\TestResults\dcu64/dcp64` 和 `..\DeepBase\Features`
- [x] 4.2 验证无 DeepBase API / Package 断链
- [ ] 4.3 提交 d13 迁移 commit（前缀 `[d13]`，DeepSync 有独立 git 仓库）
- [ ] 4.4 冒烟测试：启动 `DeepSync.exe` 验证同步功能
- [-] 4.5 Agent / ScreenAgent 两个子项目编译验证（Agent 失败：dproj Search Path 缺少 DeepBase.Persistence + 本地 src 路径，需在 IDE 中更新）
- [ ] 4.6 Win32 平台编译验证

## 阶段 5：收尾

- [x] 5.1 更新 CHANGELOG
- [ ] 5.2 合并分支,打 tag `d13-deepsync-done`

---

## DoD

- [x] Clean + Build 成功（Win64 主项目）
- [ ] Agent / ScreenAgent 子项目 Build 通过
- [ ] 冒烟测试通过
- [x] Warning ≤ 基线
