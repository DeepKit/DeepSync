# WO-20261028-DeepSync-CRASH-013 主控审核（第四轮）· **通过并结案：根因 = jpTSF.ime 自身 DllMain 缺陷，我方零责任**

- **审核人**: 主控 AI
- **审核时间**: 2026-10-31 07:20–07:50（Asia/Shanghai）
- **受审对象**: `docs/WO-20261028-DeepSync-CRASH-013-开发甲-第四轮报告.md`（结束 07:10）
- **结论**: 报告通过。第三轮 §10.5 口径的后半句（致命 = 我方处理器）被实验否定，
  终版根因：**`jpTSF.ime` v1.0.1.0（2015 年第三方「极品输入法」）自身 DllMain 在 loader lock 持有下空指针，
  任何 Delphi GUI 进程在焦点关联时激活该 TIP 即 100% 死亡**。工单以「根因闭合（第三方缺陷）、我方零责任」结案。
- **本文件为此工单终版口径**，取代第三轮审核文件中与本文冲突的表述。

---

## 1. 主控独立核验（07:20–07:45 亲测）

| # | 项 | 结果 |
|---|---|---|
| 1 | 证据文件在档 | P2 run2、pair_c1–c4×A/D、N0/N1、P4a/P4b、双 dump 分析、重建+sanity、dproj 双 diff 全部在档 ✅ |
| 2 | P2 因果侧 | run2 四循环 SUMMARY：A 组 5/5×4，D 组 5/5×4 —— **护栏全开与全关零差异** ✅ |
| 3 | P3 | N0（AutoFix 整退 HEAD）20/20 崩；N1（只退 dpr 时点）20/20 崩 —— 体与时点双排除 ✅ |
| 4 | minidump 机制 | `dump_57628_analyze.txt` 逐帧核对：`imm32!ImmSetActiveContext → msctf!CtfImeAssociateFocus → LoadLibraryExW → ntdll!LdrpCallInitRoutine（loader lock）→ jpTSF!GetServicesProfile+0xdfb2 → jpTSF+0x86180`，`FAILURE_BUCKET_ID: NULL_CLASS_PTR_READ_c0000005_jpTSF.ime` —— **我方代码不在栈上** ✅ |
| 5 | 工作树自证 | DeepBase 五文件 diff 恰为既有 878 行（含测试），无新增改动；`DeepSync.dproj` 暂存区仅 1 hunk（搜索路径改序行）✅ |
| 6 | 重建后 sanity | `--verify` 三单元 E1030 + 路径审计 OK；2/2 窗内崩与全链一致 ✅ |

## 2. 裁决

1. **根因结论（终版）**：崩溃制造者 = `jpTSF.ime` DllMain 空指针（loader lock 下，焦点关联路径）；
   嵌套二次 AV 使 SEH/VEH/UEF 均不可兜（进程 UEF 永不被调用，本轮实证）。
   **不存在「我方处理器加固」形式的修复**——五类实验（P2 A/D、N0、N1、P4a 预载、P4b 极简 VCL 宿主）交叉排除我方一切嫌疑。
2. **第三轮 2×2 全部数字**（A 20/20、B 12/20、C 20/20、C 复跑 0/20、D 0/20）由「逐次启动载入率漂移」单变量解释——采纳，护栏维度无边际效应，旧数据全部作废。
3. **「为何 10-28 才开始崩」悬案闭案**：与环境时点重合（极品输入法进入用户输入法列表之时），与任何代码变更无关。
4. **P4 判据**：判据 2 实测失败（方向与预期相反）⇒ 判据 3 不适用。工单完成形态修正为「根因闭合」，以此结案；
   修复动作转入下列两个新工单，不再属于本工单交付物。
5. **修复设计（`…-开发甲-修复设计.md` §2 三条硬约束）**：作为独立正确的工程要求保留为 **backlog 候选**，
   不派单、不与本工单关联——它不修任何当前存在的故障。
6. **dproj 搜索路径改序**：独立缺陷、已修、已暂存，但 commit 被治理门禁阻断（sync-agents.ps1 损坏 +
   顶层目录 `09_工程脚本` 不在 Layout 白名单需老板签字）——均非本工单产物，记入 `docs/debt.md` 待解阻后一步落盘。

## 3. §9 处置选项裁定

| 选项 | 裁定 | 去向 |
|---|---|---|
| 1 止损（移除输入法） | **已执行**：主控 07:33 运行 `ime_restore.ps1`，注册表复验通过，post_restore sanity 2/2 存活（`post_restore_sanity_gate.csv`） | 机器已回安全态 |
| 2 第三方层（查新版/反馈作者） | **不追**：v1.0.1.0（2015）无维护方可循；记录归档 | 本文件 §2.1 |
| 3 按进程禁用 TIP（CTF Compatibility） | **授权时限 spike**（一会话，不恋战）：验收线 = TIP 在列表 + MiniVCL 存活 + 微软拼音在该进程仍可输入；达标才议产品化 | `WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲.md` R2 |
| 4 ImmDisableIME | **否决**：杀进程内 CJK 输入，产品不可接受 | — |
| 5 检测 + 明确指引 | **采纳为产品缓解**：检测 + 哨兵退出码 + Supervisor 提示，杜绝「无提示崩溃循环」 | `WO-20261031-DeepSync-IME-GUARD-开发甲.md` |

## 4. 后续工单（2026-10-31 修正：本项目仅一名开发 AI，两单均派开发甲）

- `docs/WO-20261031-DeepSync-IME-GUARD-开发甲.md` —— 产品缓解（检测 + 指引），**先行**
- `docs/WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲.md` —— DeepBase 815 行 diff 处置 + CTF Compatibility spike，**随后**

**工单 WO-20261028-DeepSync-CRASH-013：CLOSE（根因闭合，第三方缺陷，我方零责任）。**
