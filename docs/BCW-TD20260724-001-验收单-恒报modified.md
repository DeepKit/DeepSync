# BCW-TD20260724-001 验收单 — 修复已验证通过，2 项收口待 commit + Release

> 缺陷：`scan-snapshot --mode mtime` 对未变更文件恒报 `action=modified`（建基线后不碰文件仍全报 modified）。
> 缺陷单：`08_元管理/BCW/registry/issue-registry.yml` id=BCW-TD20260724-001（status=open, repair_status=reported, severity=low **建议升 high**，assignee 空）。
> 验收人：Amy（资产树下游消费方）  日期：2026-07-24（SPW 复验 2026-07-23 会话内）
> spec：`docs/deepsync-scan-cli-spec.md` §4.1（mtime/hash 精度与边界，已补"精度与边界"小节）

---

## 1. 结论先行

- ✅ **修复已落地工作区**：`src/core/uSyncEngine.pas` `TSyncTask.ScanOnly` 的 mtime 比对从严格 `<>` 改为 `DateTimeToUnix(Cached.ModifiedTime) <> DateTimeToUnix(CurTime)`，带 BCW-TD20260724-001 注释。同时补了命中率 log、help/spec 点明边界、回归反事实。
- ✅ **验收通过**：用含修复的 `bin/Win64/Debug/DeepSync.Scan.exe` 复跑沙盘，未碰文件 modified=0、真改文件正确报 modified（§3）。SPW 门禁 H1-H4+H6 全 PASS、`release_ready=true`（§4）。
- ❌ **2 项收口未做**（见 §5），这是本单要罗辑/Amy 收口的：
  1. 修复代码 + 配套改动**在工作区未 commit**（Debug exe 已含、源码未入库 — 危险态）
  2. 没重建 **Release** exe（当前只有 Debug 含修复，下游激活需 Release）

---

## 2. 修复定位（已读源码确认，Amy 已在工作区写好）

### 2.1 核心修复 — `src/core/uSyncEngine.pas`，`TSyncTask.ScanOnly` mtime 比对段

```pascal
// mtime 比对按基线存储精度(秒)进行: file_states.modified_time 以
// FormatDateTime('yyyy-mm-dd hh:nn:ss') 截断到秒存入 (见 uSyncDatabase),
// 读回为秒级 TDateTime; 而 CurTime 来自 TFile.GetLastWriteTime 带 NTFS
// 亚秒(100ns)精度。严格 <> 会因亚秒差异恒报 modified (BCW-TD20260724-001)。
// 用 DateTimeToUnix 把两侧都规约到 Unix 秒后比较, 消除亚秒假阳性;
// size 仍严格不等判定 (size 变 → 必 modified)。
if (Cached.FileSize <> CurSize) or
   (DateTimeToUnix(Cached.ModifiedTime) <> DateTimeToUnix(CurTime)) then
begin ... ACallback('modified', ...); end;
```

**真实根因**（比 Amy 最初推断的"基线 key 错位"更精确）：`file_states.modified_time` 存储截断到秒（`uSyncDatabase.pas:360` `FormatDateTime('yyyy-mm-dd hh:nn:ss')`），读回秒级 TDateTime；`TFile.GetLastWriteTime` 带 NTFS 亚秒（100ns）精度。严格 `<>` 比较亚秒差异 → 每个文件恒报 modified。修法：两侧 `DateTimeToUnix` 规约到 Unix 秒。**不是** key 错位、**不是**基线未提交、**不是**预加载上限。已用读端 L856 + 写端 L2052 均 `ToLower` 排除 key 错位。

### 2.2 配套改动（同一 SPW 批次，均在工作区）

| 文件 | 改动 |
|---|---|
| `src/core/uSyncEngine.pas` | 核心修复 + ScanOnly 末尾命中率汇总 log（`baseline/scanned/cacheHit/cacheMiss/modified/added`），未来同类 bug 一眼判"基线读空"(全 miss) vs "比对字段问题"(hit 高 modified 高) |
| `Tests/DeepSync.Scan.dpr` | `--help` 文本补 mode 边界提示：`note: mtime mode may miss same-second same-size content changes; use hash for content-level truth` |
| `docs/deepsync-scan-cli-spec.md` | §4.1 补"精度与边界"小节：mtime 能检出/会漏报的清单 + 下游消费建议（mtime 初筛→hash 复核，`--exit-code on-changes` 串脚本） |
| `Tests/spw_gates/h3_counterfactual.py` | 加回归反事实 `cf_no_modified_on_unchanged`：静态锁住"不能退回严格 `<>`"，防回归 |
| `Tests/DeepSyncTests.dpr` / `build_tests.bat` | 测试 EXE 配套（DUnitX 12/12） |

## 3. 验收实测（SPW 复验沙盘，含修复的 Debug exe）

- exe：`bin/Win64/Debug/DeepSync.Scan.exe`（修复后重建，含 `DateTimeToUnix` 比对，grep 命中确认）
- 沙盘：`D:/Temp/scantest_fix_2233/`（x.txt / y.txt，mtime 带亚秒 `.027`，正触发点）
- task-id `fixverify`；`full-snapshot` 建基线后 `scan-snapshot` 增量（**必须同 task-id**：一个建基线一个读基线，不同 task-id 会 `UNIQUE constraint failed: idx_sync_tasks_unique_local`，这是 spec §5 的 task-id 隔离设计，asset_tree 调用时已按 source_id 作 task-id 规避）

| 实验 | 动作 | 期望 | 实测 action 分布 | 判定 |
|---|---|---|---|---|
| 未碰归零 | 建基线 → sleep 3s（跨秒）→ scan 不碰 | modified=0 | 空（0 行） | ✅ 不再恒报 |
| 真改不漏 | x.txt 追加内容（size 14→61），y.txt 不碰 → scan | 只 x.txt modified，y.txt 不出现 | `{'modified':1}` 仅 x.txt | ✅ 不漏报未矫枉 |

**对比铁证**：修复前同沙盘两文件恒报 modified（亚秒 `.518` 触发）；修复后未碰=空、真改=只报改动文件。修复在**两个相反方向都对**。

边缘：c.txt 类"同 size 内容改"场景本验未单独测；spec §4.1 已补 mtime 漏报边界（仅"同秒同 size 内容改动"漏检）——mtime 模式固有局限，要内容级可靠用 `--mode hash`。

## 4. SPW 门禁（release_ready=true）

`Tests/spw_scan_evidence_online.json`：

| 门 | 判定 |
|---|---|
| H1.controlled-entry | PASS |
| H2.scan-constraints | PASS |
| H3.counterfactual-tests | PASS（含新 `cf_no_modified_on_unchanged` 回归锁） |
| H4.bypass-patterns | PASS |
| H4.threat-model-coverage | PASS |
| H6.bypass-debt-coverage | PASS |
| **release_ready** | **true** |

DUnitX：12/12 通过，0 失败。

## 5. ⚠️ 待收口（2 项）

### 5.1 提交在工作区的未 commit 修复（危险态）

```
git status:
  M src/core/uSyncEngine.pas              (核心修复 + 命中率 log)
  M Tests/DeepSync.Scan.dpr               (help 边界提示)
  M docs/deepsync-scan-cli-spec.md        (§4.1 精度与边界)
  M Tests/spw_gates/h3_counterfactual.py  (回归反事实)
  M Tests/DeepSyncTests.dpr / build_tests.bat / spw_scan_evidence_online.json
```

- 最新 commit `36054b1 feat(scan): 增量扫描 CLI`（增量 CLI 初版，未含本修复）；本次修复 7 个文件全在工作区裸奔，Debug exe 已含、源码未入库。
- **风险**：换机器/误删工作区/`git stash` 丢 → 修复消失，恒报 modified 复发。**请尽快 commit**（建议消息：`fix(scan): mtime 比对规约 Unix 秒消亚秒假阳性 (BCW-TD20260724-001)`，含 spec/help/反事实配套）。
- commit 属版本提交，COVERED 自决范畴——可直接提，但建议连同 Release 重建（§5.2）一并收口。

### 5.2 重建 Release exe

- 当前仅 `bin/Win64/Debug/DeepSync.Scan.exe`（含修复，grep 确认）；`bin/Win64/Release/` 下**无** DeepSync.Scan.exe。
- 下游 asset_tree 激活部署需 **Release** exe（稳定可分发性），Debug 版不能入正式流水线。
- 重建 Release 后**把绝对路径回告 Amy**，Amy 侧一键把 `registry://asset-source-registry.json` 的 `deepsync_scan_exe` 从 `null` 填 Release 路径即激活增量（registry 在 decisional 区，由 Amy 走正式 reflow 改，不罗辑改）。

## 6. severity 建议升 high

台账当前 `low`（基于"不脏数据"判）。但全量扫 `asset_tree.Scanner.scan()` 实测 **632 秒 / 10.5 分钟（70.7 万条，全 `D:/_Progs`）**，而增量预期秒级 — 修复前增量退化成"准全量重 classify"= 白调 exe、零加速。故此 bug 不是"低优先可慢慢排"，它卡死 A20260715-009"实时更新"诉求的落地。建议升 `high`（台账 severity 字段改需正式 reflow，留给罗辑/Amy 走流程）。

## 7. 勿误判

- ❌ 不要把本 bug（mtime 恒报 = 全报未改文件，**假阳性**）与 spec §4.1 的 mtime 漏报边界（同秒同 size 内容改动漏检，**假阴性**）混为一谈 — **方向相反、并存不替代**。spec §4.1 不解决本 bug，本 bug 的修法（`DateTimeToUnix` 规约）也不消除漏报边界。
- ❌ 不要从头重写 `DeepSync.Scan.dpr` / `uScanCli.pas` — 增量 CLI 已实现且 spec 定稿，本次只修 mtime 比对一行加 `DateTimeToUnix` 规约 + 配套 log/help/反事实。
- 接口未变：asset_tree 侧 `--incremental` 对接代码已完成并过 16 测（branch `feature/asset-tree-incremental`），等 §5.2 Release exe 到位即可激活，无需 asset_tree 改动。
- 修复者注：本次修复由 Amy 受控会话（session `46cddd62`）亲手完成，非罗辑；§5 收口（commit + Release 重建）可由罗辑接手或 Amy 继续。
