# DeepSync — Delphi 13.1 迁移任务包

> 所属分组：Group C（IDE 类 & 编辑器）— 组内优先级 4
> 项目定位：同步工具,小型项目,依赖相对独立
> 升级收益：跟随 DeepBase 自然迁移,低风险
> 前置条件：DeepBase 阶段 1 已完成
> 总纲参考：`02Business/docs/delphi-13-migration/README.md`

---

## 阶段 0：准备

- [ ] 0.1 确认 DeepBase 已完成 13.1 迁移
- [x] 0.2 打 git tag `pre-d13-deepsync`
- [x] 0.3 确认 12.3 下可编译,记录 Warning 基线
- [ ] 0.4 创建分支 `upgrade/delphi-13`

## 阶段 1：环境切换

- [x] 1.1 更新编译脚本
- [x] 1.2 用 13.1 IDE 打开,升级 dproj
- [x] 1.3 确认 DeepBase BPL 引用正确
- [x] 1.4 检查 Search Path

## 阶段 2：编译修复

- [ ] 2.1 Clean + Build
- [ ] 2.2 修复编译错误
- [ ] 2.3 处理 Warning

## 阶段 3：语法现代化

- [x] 3.1 选 1 个核心文件做三元 + inline var 重构

## 阶段 4：测试与收尾

- [ ] 4.1 冒烟测试（同步操作）
- [ ] 4.2 更新 CHANGELOG
- [ ] 4.3 合并分支,打 tag `d13-deepsync-done`

---

## DoD

- [ ] Clean + Build 成功
- [ ] 冒烟测试通过
- [ ] Warning ≤ 基线
