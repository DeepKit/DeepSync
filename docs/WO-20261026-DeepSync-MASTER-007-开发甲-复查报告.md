# WO-20261026-DeepSync-MASTER-007 复查报告（开发甲）

- **报告时间**：2026-10-27 11:15（Asia/Shanghai）
- **触发**：用户指定工单 `docs/WO-20261026-DeepSync-MASTER-007-主控审核-退回重修.md`
  ——**该文件当前不存在**（`docs/` 下只有 `WO-20261026-DeepSync-MASTER-007.md`
  与 `WO-20261026-DeepSync-MASTER-007-开发甲-修复报告.md`）。
- **实际依据**：主控自查工单 `docs/WO-20261027-DeepSync-MASTER-008.md`（09:35 填结论），
  其中唯一指向开发甲的处置项是 BOM 问题。
- **结论**：我的 MASTER-007 交付物**完好无损**；期间发现并修复 3 个由并发施工造成的
  环境性问题，其中 1 个是**阻断全团构建的编译错误**。

---

## 1. 我的职责范围核验（全部通过）

| 项 | 状态 | 证据 |
|---|---|---|
| 8 条恢复用例在位 | ✅ **8/8** | `Tests\TestTaskManager.pas` 含全部 8 个用例名 |
| 我改动的 9 个文件 UTF-8 BOM | ✅ 全部正确 | 全仓扫描 0 缺失 |
| MASTER-006/007 关键符号 | ✅ 均在位 | `FOrchestrationOutlivedShutdown`、`BuildSyncTabs`、`NoteWarmupRequested` 均命中 |
| 我的干净门禁基线 | ✅ **428 found / 424 passed / 0 failed / 0 errored** | 10:45 运行，`.tmp\wo007\gate_console.log` |

---

## 2. 发现的并发施工副作用（已修）

主控在 10:44–10:57 期间对同一工作树施工（`git stash`/`pop` + 插入诊断代码），
产生 3 个问题：

### 2.1【阻断】主控诊断代码编译不过，全团构建卡死

`src\core\uSyncDatabase.pas:914` 主控插入的 TEMP-DIAG 探针写了
`FQuery.InTransaction` —— **`TFDQuery` 没有 `InTransaction` 属性**（只有
`TFDConnection` 有），报 `E2003 Undeclared identifier`，
连带 `uSyncEngine.pas` F2063，`TEST BUILD FAILED`。

**处置**：做最小修正，只去掉不存在的属性，保留诊断意图
（连接级事务状态 + AutoCommit 才是有效信息），并加注释说明原因。
修正后 `TEST BUILD SUCCESSFUL`。

> 这不是我的代码，但不修则所有人（含主控自己的诊断）都无法构建，属阻断性 blocker。

### 2.2 BOM 被 stash/pop 剥掉（2 个文件）

| 文件 | mtime | 归属 |
|---|---|---|
| `src\core\uSyncDatabase.pas` | 10-27 10:57:26 | 主控并发改动 |
| `Tests\DeepSync.Scan.dpr` | 10-27 10:44:01 | 主控并发改动（对应 `docs/TICKET-scan-build-output-to-bin.md`） |

两者均含非 ASCII 且无 BOM，会触发守卫用例
`TestUIForms.Test_SourceFilesWithNonAscii_HaveUtf8Bom`（主控在 MASTER-008 里
亲自抓到过同型问题）。已各补 3 字节 BOM 前缀，**内容字节零改动**
（已验证主控的 TEMP-DIAG 块字节未动）。

复跑守卫用例：**1 passed / 0 failed，exit=0**。

### 2.3 主控的 TEMP-DIAG 探针仍在树内 —— 提交前必须移除

`src\core\uSyncDatabase.pas` 中仍有：

- `TEMP-DIAG (root-cause probe, to be removed)` 标记
- `t_probe_direct` 表的 `CREATE TABLE`
- 6 行 `DIAG:` 日志输出（`sqlite_master` 表清单、`journal_mode`、`database_list`、
  连接 Database/Driver 等）

**影响**：当前门禁 **428 found / 422 passed / 2 failed**，
2 条失败是 `TestSyncSchemaUpgrade.Test_LegacyDatabase_MissingColumn_IsBackfilledOnReconnect`
与 `Test_TaskQueries_DoNotThrow_AfterUpgrade`（均报 "legacy database should reconnect"）。
这两条在我 10:45 的干净门禁里是通过的（424/0/0）——探针在建表流程中途插入额外 DDL 与
`PRAGMA journal_mode=WAL`，正是这两个用例走的 legacy  schema 升级路径。

**结论**：这 2 条失败**不是我的回归**，是主控探针的临时影响；主控完成 DB connect
归因后移除探针即可恢复。我不代为移除（那是主控正在使用的诊断手段）。

---

## 3. 需要主控决策的事项

1. **`WO-20261026-DeepSync-MASTER-007-主控审核-退回重修.md` 未生成**——
   若确有退回结论，请补写该文件或告知实际路径，我按正式结论继续。
2. **TEMP-DIAG 探针的移除时机**：归因完成后请移除；移除时注意勿再剥 BOM
   （本会话已两次因编辑工具剥离 `.pas` 的 BOM）。
3. **`docs/TICKET-scan-build-output-to-bin.md`**（Scan 构建产物统一到 `bin/`）
   看起来是新工单，但**未指派给开发甲**，我未动其范围。

---

## 4. 证据文件（绝对路径）

| 内容 | 路径 |
|---|---|
| BOM 守卫用例（通过） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\bom_guard.log` |
| 构建验证（含主控探针编译修正） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\verify_build.log` |
| 当前门禁（含探针影响） | `D:\_Progs\02Business\DeepSync\.tmp\wo007\gate_v2.log` |
| 我的干净门禁基线 424/0/0 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\gate_console.log` |
| 全仓 BOM 审计脚本 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\bom_audit.ps1` |
| 最终状态核验脚本 | `D:\_Progs\02Business\DeepSync\.tmp\wo007\final_state.ps1` |

---

## 5. 结束时间

**2026-10-27 11:15:00（Asia/Shanghai）**
