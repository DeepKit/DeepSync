# OmniSync 全能同步 - 当前任务

**创建日期**: 2025-12-05
**更新日期**: 2026-03-25
**状态**: ⏳ 主窗体瞬态 UI 收口与等待提示接线已完成，当前聚焦人工验收与剩余交互确认

## 当前事实

- **当前版本**: `v1.1.1-dev`
- **编译状态**: ✅ 主程序与测试程序可编译
- **测试状态**: ✅ 最新可信全量 DUnitX 基线为 `322 found / 319 passed / 3 ignored / 0 failed / 0 errored`（2026-03-11）；最近两次定向回归分别为 `43 found / 43 passed / 0 failed`（`TestUIForms + TestTaskManager`，2026-03-24）与 `18 found / 18 passed / 0 failed`（`TestUIForms`，2026-03-25，等待提示 / 瞬态 UI 收口后复跑通过）
- **文档状态**: ✅ `tasks.md` / `history.md` / `bugfix.md` 已按 2026-03-25 代码现状重新对齐
- **历史归档**: ✅ 已完成阶段与里程碑已归档到 [history.md](history.md)
- **缺陷归档**: ✅ 已修复问题统一记录到 [bugfix.md](bugfix.md)

## 待验证事项

- [ ] 主窗体瞬态 UI 人工验收：状态面板、Quick Transmit Overlay、等待提示、主窗体隐藏/恢复后不残留
- [ ] 设备管理人工验收：设备列表读取、设备新增/删除、远程任务暂停/恢复
- [ ] 局域网同步卡死（#51）人工回归验证，确认运行/停止切换后不再出现界面无响应
- [x] `TRemoteCommandDialog.BuildForm` 已提取为独立静态方法，新增 3 个边界单元测试（空输入/命令文本/提示文本）
- [ ] 远程命令人工验收：复制到剪贴板与 `TRemoteCommandDialog.Execute` 模态展示

## 下一阶段开发

### P1：人工验收后的残余收口
- [ ] 根据人工验收结果，补主窗体瞬态 UI / 设备管理 / 远程命令剩余边角

## 暂缓事项

- [ ] Google Drive 主流程接入
- [ ] WebRTC 直连路径与 Relay 协议实现
- [ ] Linux/macOS 平台具体实现
