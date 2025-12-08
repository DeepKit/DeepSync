# OmniSync 全能同步 - 任务规划

**创建日期**: 2025-12-05
**更新日期**: 2025-12-07
**状态**: Phase 8 全部完成 + UI说明优化

### 项目信息
- **英文名**: OmniSync
- **中文名**: 全能同步
- **项目目录**: `OmniSync/`
- **当前版本**: v1.0.0

---

## 已完成阶段 (详见 history.md)

| 阶段 | 任务 | 完成日期 |
|------|------|----------|
| Phase 1 | 界面优化 (FMX 跨平台 UI) | 2025-12-06 |
| Phase 2 | Syncthing 集成 | 2025-12-06 |
| Phase 3 | 功能完善 (异步/编辑/页面) | 2025-12-06 |
| Phase 4 | 可用性与稳定性 | 2025-12-06 |
| Phase 5 | 同步体验提升 | 2025-12-06 |
| Phase 6 | 质量与构建 | 2025-12-06 |
| Phase 7 | 功能扩展 (P0/P1/P2) + 深度审查修复 | 2025-12-07 |

---

## Phase 8: 待开发任务

### P1 待修复问题
- ✅ 8.1 残留 .tmp 文件清理机制 (uAtomicWrite.pas)
  - 原子文件写入（先写 .tmp 再 MoveFileEx）
  - 启动时自动清理残留 .tmp 文件
- ✅ 8.2 空目录删除同步支持 (uSyncEngine.pas)
  - DetectAndPropagateDeletes 增加空目录检测
  - 按路径长度降序排序确保子目录先删除
  - 跳过回收站目录和忽略规则匹配的目录

### P2 优化改进
- ✅ 8.3 大规模同步日志性能优化 (uLogger.pas)
  - 异步日志写入（后台线程批量处理）
  - 批量写入减少 I/O 操作
  - 可配置刷新间隔和批量大小
- ✅ 8.4 新用户空状态引导 (uMainForm)
  - 空任务列表时显示友好引导界面
  - 根据当前页面类型显示不同引导文本
  - 一键创建新任务按钮

### P3 未来功能
- ✅ 8.5 冲突解决 UI (uConflictResolveForm.pas)
  - 显示源/目标文件对比信息
  - 支持 保留源/保留目标/保留两个/跳过 四种选择
  - 可选"应用到所有冲突"
- ✅ 8.6 同步历史记录 (uSyncHistoryForm.pas)
  - 显示同步历史列表
  - 支持按时间过滤（全部/7天/30天）
  - 详情面板显示文件统计
  - 支持清空历史
- ✅ 8.7 文件过滤规则 UI (uFilterRulesForm.pas)
  - 常用预设列表（临时文件/编译产物/版本控制等）
  - 多行编辑器支持
  - 语法说明（通配符/正则/大小/时间）

---

## 参考资源

- Syncthing 官网: https://syncthing.net/
- Syncthing REST API 文档: https://docs.syncthing.net/dev/rest.html
- Syncthing 下载: https://github.com/syncthing/syncthing/releases
