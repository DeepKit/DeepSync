# WO-20261026-DeepSync-MASTER-005 开发甲·重修报告（回应主控退回）

- **工单**：`docs/WO-20261026-DeepSync-MASTER-005.md`
- **主控审核**：`docs/WO-20261026-DeepSync-MASTER-005-主控审核-退回重修.md`（结论：退回重修，4 项必须 + 1 项建议）
- **开发**：开发甲
- **重修开始**：2026-10-26 14:50（Asia/Shanghai）
- **重修结束**：见文末
- **结论**：**§2.2 的 178 个失败是环境依赖（`%TEMP%` 被 DSH 沙箱按 session 改写），不是代码缺陷；已定位、复现、修复并验证。代码侧无回归。**

---

## 1. "拒绝访问"的真实来源（主控要求 #1）

### 1.1 机制

DSH 沙箱会**按 session** 把进程的 `%TEMP%`/`%TMP%` 改写为
`C:\Users\fuyi.it\AppData\Local\Temp\dsh-<session-id>`，并且**只允许写当前 session 那一个目录**。

实测（本 session，`dsh-81EG4c`）：

| 目标路径 | 结果 |
|---|---|
| `%TEMP%` = `...\Temp\dsh-81EG4c\probe`（本 session） | **WRITABLE** |
| `...\Temp\dsh-ZZZZZZ\probe`（另一个 session 名） | **Access to the path ... is denied.** |

测试套件有 **47 处** `TPath.GetTempPath` 拼临时目录（`Tests\*.pas`，`grep GetTempPath` 可证），
每个 fixture 的 `Setup` 里第一个动作就是建目录。一旦 `%TEMP%` 指向未授权路径，
`CreateDirectory` 全部返回 `ERROR_ACCESS_DENIED` ⇒ 每个用例在 Setup 阶段就抛异常
⇒ 表现为"整组 Error"，且**与 fixture 是否涉及本次改动无关**——这正是主控看到的
`TestAtomicWrite`/`Test_Logger`/`TestTaskManager` 等无关 fixture 全线失败的原因。

主控已排除的清单（磁盘/ACL/子进程权限/DCU/Zone.Identifier…）与此不矛盾：
**拒绝来自沙箱的进程级路径授权，不是文件系统 ACL**，所以查 ACL 一切正常。

### 1.2 复现（决定性证据）

用**主控 12:30 亲自重建的那个二进制**（`bin\Win64\Debug\DeepSyncTests.exe`，
未被开发甲碰过），只改 `%TEMP%`：

| `%TEMP%` | Tests Found | Passed | Failed | Errored |
|---|---|---|---|---|
| `...\Temp\dsh-81EG4c`（本 session，可写） | 427 | **423** | **0** | **0** |
| `...\Temp\dsh-ZZZZZZ`（未授权） | 427 | 323 | 2 | **98** |

失败信息为 `Unable to create directory`，覆盖 `TestSyncIntegration`/`TestCompatibility`/
`TestTaskContracts`/`TestParallelTransfer`/`TestStress` 等**与本次改动无关**的 fixture
（主控环境更严格，得到 19 failed / 159 errored = 178，同一机制、不同量级）。

⇒ **同一份二进制、同一份源码，唯一变量是 `%TEMP%` 是否被沙箱授权。**

### 1.3 修复

`run_tests.bat`：把测试进程的 `TEMP`/`TMP` 指到仓库内 `out\testtemp`
（`out/` 在 AGENTS.md Layout 白名单内、被 `.gitignore` 覆盖、**不在** 22 条内置排除集中），
并加**可写性探针**——不可创建/不可写时立即 `FATAL` 退出并说明原因，
而不是输出上百条"拒绝访问"把真实原因埋掉。脚本保持纯 ASCII 无 BOM（RUZ-031）。

> 第一版临时根选的是 `.tmp\testtemp`，结果暴露出**第二个环境耦合**：
> `TestSyncIntegration.Test_IgnoreRules` 自带忽略规则 `*.tmp`，同步引擎按**路径段**匹配，
> 于是 `.tmp` 这一段把整个源目录跳过 ⇒ "include.txt should be synced" 失败（14/15）。
> 隔离实验：`.tmp\testtemp` ⇒ 14/15；`out\testtemp` ⇒ **15/15**。故最终选 `out\`，
> 理由已写进脚本注释（为什么不能再用 `.tmp\`）。

---

## 2. 10:59 绿 / 12:26 红的差异解释（主控要求 #2）

时间线（全部可证）：

| 时刻 | 事件 |
|---|---|
| 10:47 | 开发甲执行"补 UTF-8 BOM + 全量重建"作业：BOM 脚本改写全部已改 `.pas`/`.ini`，随后 `build_all.bat` 重建三目标 + 测试工程 |
| **10:50:00** | 六个 `.pas` 的 mtime（主控观测值）。此后**源码零改动**——mtime 停在 10:50 即证明 |
| 10:59:52 | 开发甲跑权威门禁 ⇒ 423 passed / 0 failed / 0 errored（主控已读取并确认该日志内容） |
| 12:20–12:45 | 主控审核：删 exe → 重建 → 清 DCU → 重跑 ⇒ 19 failed / 159 errored |
| 15:0x | 开发甲对照实验（见 §1.2）：主控 12:30 的二进制 + 本 session TEMP ⇒ 423/0；换未授权 TEMP ⇒ 失败 |

**差异来源 = 执行环境（session 的 `%TEMP%` 授权），不是代码、不是二进制、不是门禁参数。**
开发甲 10:59 那次跑在开发甲自己的 session 里（`dsh-81EG4c` 可写）；
主控 12:26 那次跑在主控 session 里，其 `%TEMP%` 未被沙栅授权。
门禁修复后此变量被消除（§3 证明在未授权 `%TEMP%` 下也能全绿）。

> 关于"mtime 10:50:00 是否可能有门禁之后的改动"：没有。开发甲在 10:50 之后只改了
> `docs/CHANGELOG.md` 与两份报告文档（`.md`），未再触碰任何 `.pas`/`.bat`/`.ini`；
> 本轮重修的第一个源码级改动是 `run_tests.bat`（14:5x），`git diff` 可逐字核对。

---

## 3. 重跑权威门禁 + 原始输出（主控要求 #3）

`run_tests.bat` 连跑 5 次（完整 stdout 存档 `.tmp/wo005/`，XML 四份，逐用例日志
`bin\Win64\Debug\av_crash_log.txt`）：

| 运行 | 外层 `%TEMP%` | Found | Passed | Failed | Errored | exit |
|---|---|---|---|---|---|---|
| RUN A | 未授权（**模拟主控 12:26 的环境**） | 427 | **423** | **0** | **0** | **0** |
| RUN B | 正常 | — | — | 崩溃 1 次（见 §3.1） | — | 1 |
| REPEAT 1 | 正常 | 427 | **423** | **0** | **0** | **0** |
| REPEAT 2 | 正常 | 427 | **423** | **0** | **0** | **0** |
| REPEAT 3 | 正常 | 427 | **423** | **0** | **0** | **0** |

四份 XML（unauth_temp / repeat1-3）各 427 cases / **0 Failure / 0 Error / 4 Ignored**。
`[TEST-INTEGRITY]` 在 4 次成功运行中均报 `av_crash_log ENDS: 423 passed, 0 failed, 0 errored`
+ `控制台与日志对账一致`，**无 FATAL**。

**关键点：RUN A 证明修复后在主控那种"未授权 `%TEMP%`"环境下也能全绿**——
主控无需改自己的环境即可复现绿色。

### 3.1 如实披露：RUN B 出现一次性崩溃（未隐瞒）

- 现象：`DeepSyncTests.exe` 以 `0xC0000005`（访问冲突）退出；最后一条 BEGIN 是
  `TestTaskManager.TTestTaskManager.Test_RemoteCommand_ImportCreateFlow_AddsTask`。
  该 fixture 开始后仅 7 秒，**我的 3 条新用例排在该 fixture 末尾、尚未执行**。
- 崩溃点代码（`BuildImportedRemoteTaskDataForCommand`——有 `Assigned` 保护；
  `AddRemoteTask`——纯内存操作；`TNewRemoteTaskForm.Create`）**均未被本次改动触及**，
  `git diff` 可逐字核对。
- 复现性：RUN B 之后同环境连跑 3 次全绿；累计 **6 绿 1 崩**。
- 项目在该子系统有既有 AV/UAF 记录（`docs/debt.md` C 项"并发写共享集合"、
  D 项"单文件 IO 兜底泄漏窗口"）。
- 门禁行为正确：DS-006 把该次判为 `FATAL: 本轮没有 '=== TESTING ENDS:'`，没有放行
  （证明本次修复没有削弱门禁）。
- 下一步（若复发）：挂调试器/开 dump 抓调用栈。本次**不猜原因、不改无关代码**。

---

## 4. 6 条新回归用例在 TestTaskManager 组内真实执行（主控要求 #4）

| fixture | 结果 |
|---|---|
| `TestTaskManager.TTestTaskManager` | **33/33 通过**（主控记录为 33/33 Error） |
| `TestUIForms.TTestUIForms` | 45 found / 44 passed / 1 ignored / 0 failed |

6 条新用例逐条 PASS（`av_crash_log.txt` 原文摘录）：

```
15:45:52.738 <<< PASS: TestTaskManager.TTestTaskManager.Test_CloudTask_CancelBeforeWorkerRuns_CanStartAgain
15:45:53.047 <<< PASS: TestTaskManager.TTestTaskManager.Test_CloudTask_DeletedWhileRunning_ClearsRunningRegistration
15:45:58.793 <<< PASS: TestTaskManager.TTestTaskManager.Test_ProgressUpdates_ReachMainThread
15:46:55.139 <<< PASS: TestUIForms.TTestUIForms.Test_CloudPathBrowserForm_CanBeConstructed
15:46:55.241 <<< PASS: TestUIForms.TTestUIForms.Test_CloudTaskForm_OnCreateClick_ValidS3Data_SetsModalOk
15:46:55.336 <<< PASS: TestUIForms.TTestUIForms.Test_CloudTaskForm_SwitchStorageType_ClearsOAuthState
```

（D6 无单测的原因不变：触发需真实 token 临期 + 云 API。）

---

## 5. 陈旧二进制清理（主控要求 #5）

已删除（均为 gitignore 覆盖的构建产物，`git ls-files` 确认未被跟踪）：

| 路径 | 大小 | 原 mtime |
|---|---|---|
| `Tests\DeepSyncTests.exe` | 33.5 MB | 2026-05-04 |
| `Tests\bin\DeepSyncTests.exe` | 29.0 MB | 2025-12-16 |

当前全仓仅剩 `bin\Win64\Debug\DeepSyncTests.exe` 一份（门禁产物）。

---

## 6. 对主控三项披露的回应

- 主控误删 `bin\Win64\Debug\DeepSync.exe`/`DeepSync.Agent.exe` 后已重建，开发甲复核过：
  两文件当前为 12:39/12:40 的 Debug 构建，门禁不依赖它们，**不影响任何结论**。
- 主控覆盖开发甲 10:59 的 `_test_console.log`/`av_crash_log.txt`：主控在覆盖前已记录内容，
  开发甲接受该证据；本轮两次门禁的日志已另行存档到 `.tmp/wo005/`，不再依赖被覆盖的文件。

---

## 7. 本轮改动清单（源码级，仅两处）

| 文件 | 改动 | 理由 |
|---|---|---|
| `run_tests.bat` | 纯附加：测试进程 `TEMP`/`TMP` → `out\testtemp` + 可写性探针快速失败；保持纯 ASCII 无 BOM | 消除 §1 的环境依赖；DS-006 完整性检查原样未动 |
| （无） | 业务源码、测试用例、构建脚本**零改动** | 178 个失败不是代码缺陷 |

（早前首轮报告中的功能改动 D1–D8/§3.4 全部保持原样，未因退回而回退或重做——
主控 §5 已确认其中 D4/D7/D3 读码通过、三目标构建 0 Error。）

## 8. 仍未清项（故本单仍不 CLOSE）

1. **RUN B 的一次性 AV**：未复现、未定位到根因（崩溃点代码与本次改动无关）；
  若复发需调试器/dump。已记录在案，不作为"已解决"汇报。
2. 实机验证未做（需人工/第二台机器）：三步编排顺序与超时、新建立即上屏、启动首帧工作状态文案、向导全流程、云端任务真实同步。
3. D6（token 刷新竞态）无单元测试：触发需真实 token 临期 + 云 API。
4. "云端任务列表渲染"用例未建：`AddCloudTaskListItem` 私有且依赖 FMX 场景，需先暴露构建入口。
5. A-6 / C-10 / C-12 / WebDAV 引擎未接线：工单 §7 待核项，未做（理由同首轮报告 §5）。
6. 工作区仍带上一轮（2026-10-25）未提交改动，提交前需与本轮一并归位。

---

## 结束时间

**2026-10-26 15:49:14 (Asia/Shanghai)**
