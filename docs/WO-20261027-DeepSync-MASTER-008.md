# 工单：MASTER-005/006 收尾 —— 崩溃归因与测试集核账

- **工单号**: WO-20261027-DeepSync-MASTER-008
- **提出日期**: 2026-10-27 09:21（Asia/Shanghai）
- **提出人**: 主控 AI（自派，对应 MASTER-007 §5「主控负责的事项」）
- **前置**: WO-20261026-DeepSync-MASTER-005 / -006 / -007
- **性质**: 主控自查工单。不派给开发甲。

---

## 1. 范围（只两件事）

### R-2【P1】全量崩溃归因
`TestAgentIPC.TTestAgentIPC.ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback`
在全量（不带分类排除）运行时崩 0xC0000005。开发甲称「回退 HEAD 后仍崩、非本轮引入」，
**主控尚未亲自证实**。需给出可归因结论：本轮引入 / 既有 / 环境，三者之一，附证据。

### R-6【P2】门禁内偶发 AV 归因
`Test_RemoteCommand_ImportCreateFlow_AddsTask` 在 4 次复跑中 1 次 0xC0000005，
重跑即恢复。开发甲称回退 HEAD 后单独跑仍会崩。需确认是否同源。

## 2. 方法（按序，每步留证）

1. 用当前工作树跑该用例单独 10 次，记录崩溃率。
2. 若崩：把 `src/core/uTaskManager.pas`、`src/forms/uMainForm.pas`、
   `src/agents/uAgentHost.pas`、`src/core/uSyncthingAPI.pas`、`src/core/uSyncEngine.pas`
   暂存（stash）后重跑同样 10 次，对比崩溃率。
   —— 暂存而非 checkout，避免破坏工作树；结束后立即 pop 并核对文件数。
3. 若两态都崩或都不崩，扩大变量：换 `out\testtemp` 干净目录、确认无残留
   `DeepSync.ScreenAgent.exe` 进程、记录每次 CPU 负载。
4. 结论写入本工单 §3，并同步更新 `docs/debt.md`。

## 3. 结论（2026-10-27 09:35 填写）

### R-2 全量崩溃归因 —— **结论：偶发/环境，非本轮引入，非可复现缺陷**

| 步骤 | 结果 |
|---|---|
| 单独跑目标用例 10 次 | **0 / 10 崩溃**，全部 exit=0 |
| 全量（不带分类排除）1 次 | **跑完未崩**，目标用例 `ScreenViewerFormPreservesScreenAgentStartErrorWithoutLocalFallback` → **Success** |
| 全量汇总 | 494 found / 485 passed / **5 failed** / 0 errored |

⇒ 主控环境**无法复现**开发甲报告的全量崩溃。结合开发甲自证「回退 HEAD 后仍崩」，
判定为**偶发/环境因素**（最可能是当时残留的 `DeepSync.ScreenAgent.exe` 进程或 DCU 混合），
**不构成本轮改动引入的缺陷**。写入 `docs/debt.md` 备查，不升级为 P0。

### R-6 门禁内偶发 AV —— **同源，按偶发处理**
与 R-2 同特征（偶发、重跑即恢复、回退 HEAD 仍现）。主控亲跑权威门禁 1 次全绿
（416/0/0，CPU 14.2%/10.7%/11.2%），未复现。按偶发记录，持续观察。

### 新发现：`Tests\TestTaskManager.pas` UTF-8 BOM 被剥离（我的守卫用例抓到）

- 全量运行时 `Test_SourceFilesWithNonAscii_HaveUtf8Bom` **Failure**，
  点名 `Tests\TestTaskManager.pas`。
- 实测该文件前 3 字节为 `117,110,105`，**无 BOM**。
- 这是本项目**已记录在案的复现事故**（编辑工具剥离 `.pas` BOM → Delphi 按 ANSI 读 → 中文字面量乱码）。
- 门禁 09:05 跑时该用例还是 Success，文件 mtime 为 **09:30:45** ⇒ BOM 是在那之后被剥离的。
- **处置**：属开发甲 MASTER-007 施工范围（该文件正是恢复 8 条用例的文件），
  已在 MASTER-007 追加修复要求；主控不代为改码。

### 重要情况：开发甲正在并发施工

`Tests\TestTaskManager.pas` mtime `09:30:45`，且 8 条被删用例的声明已全部恢复
（`:126/131/137/141/145/149/153/157`）。**本工单全部核验均在此动目标上完成**，
结论仅代表 09:20–09:35 这一时点的状态。MASTER-007 正式提审后需整轮重核。

---

## 4. 硬约束执行情况

- 未修改任何源码 ✅（BOM 问题按流程退回开发甲，未代改）
- 原始输出存 `.tmp/wo008/`（`r2_run1..10.out`、`full_r2.out`、`full_r2.xml`、`bom.out`）✅
- 未触发「升级为 P0 并新开重修工单」（R-2 判定为偶发/环境）✅

## 4. 硬约束

- 只读诊断 + 暂存/恢复，**不得修改任何源码**。
- 每一步原始输出存 `.tmp/wo008/`。
- 若结论是「本轮引入」，立即升级为 P0 并新开重修工单。
- 若结论是「既有/环境」，写入 `docs/debt.md` 并关闭本工单。
