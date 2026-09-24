# DeepBase 优化工单（面向 DeepBase 自身的 AI）

- **工单号**: WO-20260924-DeepBase-OPT-001
- **提出日期**: 2026-09-24
- **提出方**: DeepSync 侧（会话 `4d842a05-a48b-4e9d-b8fb-c20043da6f43`），经老板转交
- **证据基线**: `D:/_Progs/02Business/DeepBase`，分支 `master`，HEAD `a3e3f38`（2026-09-24 08:07:43 +0800）
- **证据可复现性**: 本文所有数字均由上面那个工作树实测得出，命令随各项附注；换工作树即失效，请以 DeepBase 自身当前状态复核
- **性质**: 本工单**只提缺陷、证据与方案，不代改 DeepBase 代码**。是否采纳、如何排期由 DeepBase 侧裁定。

---

## 0. 结论摘要

DeepBase 的**工程质量本身不差**：CI 有静态门禁（编码基线 / 构建归属 / EOL 一致性 / 托管拷贝 / 证据编码，各带负样本测试）、有包构建门禁、有架构检查、有单元测试与集成测试，`Tests/` 下 231 个 `Test.*.pas`。这个工单**不是**"去补 CI"。

问题全部集中在**交付与治理层**：一个被 30+ 个项目共享的平台库，**没有可引用的发布版本、工作树带着未提交的安全单元改动、还有一条死分支被外部当成支持路径**。三者叠加的后果是：

> **30+ 个消费者各自编译着一份与 `git describe` 不一致的 DeepBase，且没有任何一方能在出问题时定位到自己吃的是哪一版。**

这不是理论风险。DeepSync 的 CI 曾经把 `DEEPBASE_BRANCH` 写成 `upgrade/delphi-13`——而那条分支**落后 master 403 个提交、独有提交 0 个、最后活动 2026-05-23**。照着它 checkout 的 DeepBase 是四个月前的快照。这个坑已经由 DeepSync 侧改为 `master` 并加了契约校验兜住，但**根因在 DeepBase 侧**。

共 **7 项缺陷**（P0 ×3 / P1 ×1 / P2 ×3）+ 2 条对既有失实陈述的更正。§4 列出明确禁区。

---

## 1. 缺陷清单总览

| ID | 缺陷 | 严重度 | 定位 | 核心验收 |
|---|---|---|---|---|
| DB-001 | 共享库工作树带未提交改动，含 6 个安全单元 | **P0** | worktree | `git status --porcelain` 对已跟踪文件为空；有意改动落为提交 |
| DB-002 | 无有效发布版本，CHANGELOG 停滞 4 个月 | **P0** | 交付 | 发布 `v1.1.0`（或明确版本策略）并让 CHANGELOG 追上 HEAD |
| DB-003 | `upgrade/delphi-13` 是死分支，却被外部当支持路径 | **P0** | 分支治理 | 删除或前移；README 列明支持分支 |
| DB-004 | 消费者契约靠外部反向工程 | **P1** | 契约 | DeepBase 发布自己的稳定单元清单 |
| DB-005 | 13 个本地分支 + 14 个 worktree + 3.8 GB `.tmp/` | **P2** | 仓库卫生 | 清理 prunable worktree；`.tmp/` 出库或删除 |
| DB-006 | 44 条编译期 hint/warning 泄露给所有消费者 | **P2** | 编译噪音 | DeepBase 自身建立零告警基线 |
| DB-007 | 无文档化构建入口 | **P2** | 可用性 | 提供一个位置无关的 `build.bat` |

---

## 2. 逐项详述

### DB-001 — 共享库工作树带未提交改动，含 6 个安全单元（**P0**）

**事实取证**（2026-09-24，`git status --porcelain`）：

```
modified: 13    deleted: 3    untracked: 60
```

已修改的**安全/授权相关单元**（这是最刺眼的部分）：

```
 M Core/DeepBase.License.pas
 M Core/DeepBase.SecureMemory.pas
 M Core/DeepBase.Security.DPAPI.pas
 M Core/DeepBase.Security.MachineIdentity.pas
 M Core/DeepBase.Security.UBS2.pas
 M Core/DeepBase.Security.UBS2.Migration.pas
 M Persistence/DeepBase.Persistence.Security.FireDAC.pas
```

另有 3 个 `docs/规范历史版本与对比库/` 下的文档被删除未提交，以及 60 个未跟踪文件（含 `.ai/`、`.superpowers/`、`.workbuddy/memory/2026-08-29.md` 等 AI 工具痕迹，和 `CodeReview/20260919-AUDIT-*/` 下的 `build-*.log`）。

**为什么是 P0**

1. **不可复现**：DeepSync（及 30+ 兄弟项目）按路径编译这份工作树。任何一次 `git describe` / `git log` 说的版本号，都与实际编译进去的代码**不是同一份**。消费者侧出 bug 时无法二分、无法回归定位。
2. **安全面不可验证**：`Licensing` / `SecureMemory` / `Security.*` 是验签与内存保护的关键路径。带着未提交改动共享，意味着**没有任何一次审计能确认自己审的是哪个版本**。这与"授权验签逻辑不动"的红线直接冲突。
3. **"删除未提交"比"修改未提交"更危险**：`docs/` 下 3 个规范文档处于已删未提交状态，规范与实现的对账基准正在漂移。

**解决方案（建议）**

1. 立即分拣这 13 项修改：**能合的提交、该丢的丢弃、在做的进分支**。不要一次性 `checkout .` 了事——`Security.*` 的改动可能是 paid 工作中的半成品，强行丢弃等于丢工作。先 `git stash list` / `git diff > patch` 留底再处置。
2. 把 `.ai/`、`.superpowers/`、`.workbuddy/`、`CodeReview/**/*.log` 补进 `.gitignore`，避免下次被误提交。
3. **长期**：给 DeepBase 加一条"发布即打 tag、tag 必须对应干净工作树"的约束（可与 DB-002 合为一个工单）。

**验收标准**

- `git status --porcelain` 对**已跟踪文件**输出为空（未跟踪的日志类可有，但须在 `.gitignore` 内）。
- 上述 7 个安全/授权单元的每一项改动，都能在 `git log` 中找到对应提交，或确认已丢弃。

---

### DB-002 — 无有效发布版本，CHANGELOG 停滞 4 个月（**P0**）

**事实取证**：

```
CHANGELOG.md 首条: ## [Unreleased] - 2026-05-15
最后一个语义版本:   v1.0.0  (2025-12-08)
v1.0.0..HEAD 提交数: 540
现有 tag:            v1.0.0, v6.2.0-stageb-rc1, pre-d13-deepbase, audit/ehai-downstream-001-closed
HEAD 提交时间:       2026-09-24 08:07:43
```

**两层问题**

1. **CHANGELOG 与代码脱节**：`[Unreleased]` 段的日期停在 2026-05-15，而 HEAD 是今天。也就是说**最近 4 个月的 540 个提交没有任何一处向消费者说明改了什么、坏在哪里**。CHANGELOG 的存在价值已经归零。
2. **版本号自相矛盾**：tag 叫 `v6.2.0-stageb-rc1`，CHANGELOG 最新正式版是 `1.0.0`。消费者无法判断"我该认为这是 1.x 还是 6.x"。`v6.2.0-stageb-rc1` 这个命名本身也说明它是一个内部里程碑，不是给人依赖的发布件。

**下游代价（DeepSync 侧实测）**

DeepSync 只能把依赖策略设成 `pin_mode: warn`——即"HEAD 偏离基线提交只告警、不阻断"。这不是设计选择，是**被迫降级**：因为 DeepBase 没有可 pin 的发布版，硬阻断会让每次 DeepBase 提交都打断 DeepSync 构建。结果是 30+ 个消费者全都在无意识地吃 `master` HEAD。

**解决方案（建议）**

1. **先定版本策略再谈打 tag**。平台库建议：语义化版本 + 每 N 周或每批特性一个 release；`master` 永远可构建（CI 已保证）；发布必须来自干净工作树（接 DB-001）。
2. **版本号统一**。`v6.2.0` 与 `1.0.0` 选一个口径并写进 README；其余的 tag（`pre-d13-deepbase`、`audit/*`）改名为 `internal/*` 前缀或直接删，别让人误以为是发布件。
3. **CHANGELOG 追上 HEAD**。不必逐条补 540 个提交，按 Added/Changed/Fixed/Deprecated/Removed 归类到 `[Unreleased]` 即可，重点是让"从 v1.0.0 到现在坏了什么"可读。
4. 若短期做不到定期发版，**至少发一个 `v1.1.0`**，把 `1.0.0..HEAD` 的破坏性变更写清楚——这是 30+ 消费者目前最需要的单一产物。

**验收标准**

- CHANGELOG 存在一条日期 ≤ HEAD 提交日期的 `[Unreleased]` 或正式版本段，且覆盖 `v1.0.0..HEAD` 的破坏性变更。
- 现存 tag 命名口径一致，不含会误导依赖方的"看起来像发布版"的内部 tag。
- （理想）`git describe --tags` 在 HEAD 上能给出一个消费者敢 pin 的版本号。

---

### DB-003 — `upgrade/delphi-13` 是死分支，却被外部当支持路径（**P0**）

**事实取证**：

```
$ git rev-list --left-right --count master...upgrade/delphi-13
403	0
$ git log -1 --format="%ci" upgrade/delphi-13
2026-05-23 13:26:45 +0800
```

**403 落后、0 独有、四个月没动。** 这不是一条"待合并的特性分支"，而是一份 2026-05-23 的冻结晶快照。

**伤害已经发生**：DeepSync 的 GitHub Actions 曾配置 `DEEPBASE_BRANCH: upgrade/delphi-13`。CI 会照这条分支 checkout——拿到一份比 master 少 403 个提交的 DeepBase，然后报一堆看起来像 DeepSync 自己代码错的 `E2003 Undeclared identifier` / `F2613`。**这类故障的排查成本极高**，因为症状在消费者侧，病因在被依赖方的一条死分支上。（DeepSync 侧已改为 `master` 并在构建前加契约校验兜住，但根因在这里。）

另注：本地分支共 13 个，其中 **12 个在远端不存在**（远端只有 `origin/main` 与 `origin/master`）：

```
feat/a007-route-due-register      feat/auto-update-rsa-verify      feat/cdp-devtools-listener
feat/db-autoupdate-ed25519-verify feat/db-autoupdate-rsa-verify    feat/db-plugin-consumer-abi11
feat/deepbase-v120-speech         feat/p6-stageb-ed25519-clean     feat/wyjx-colormatch-canary
fix/review5-r3-bug438-448-compile-health                            perception-p2
worktree-data-platform-v0.7       upgrade/delphi-13
```

**解决方案（建议）**

1. **二选一，不要悬着**：
   - (a) `upgrade/delphi-13` 若已无价值 → 删除（本地 + 确认无人 fetch 过）；
   - (b) 若 Delphi 13 适配**尚未**进 master → 立即 `git merge master` 前移，让它变成一条活的、领先的分支，并纳入 CI 触发分支列表。
   - 从"403/0"的形态看，(a) 可能性大：适配工作应该已经在 master 上了。**请先确认再删**，这是本工单里唯一建议动手前必须验证的一项。
2. 其余 12 个本地分支逐一判定：已合入 master 的删除；有价值的先 push 到远端再删本地。
3. **README / CONTRIBUTING 明确写出支持分支**（如"消费者请用 `master`，发布用 tag，其余分支不受支持"）。DeepBase 现在没有任何一处告诉外部"你该依赖哪条分支"——这是死分支能被写进别人 CI 的根本原因。

**验收标准**

- `upgrade/delphi-13` 不存在，或 `git rev-list --count master..upgrade/delphi-13` > 0 且出现在 CI 触发分支中。
- README/CONTRIBUTING 有"消费者应使用的分支/tag"一节。
- 本地分支中属于"已合入 master 的历史残留"的已清理。

---

### DB-004 — 消费者契约靠外部反向工程（**P1**）

**事实取证**：DeepBase 没有发布任何"哪些单元是稳定 API、哪些是内部实现"的清单。DeepSync 为了在构建前 fail-fast，只能**从外部反推**：扫全仓 30+ 兄弟项目对 `DeepBase.*` 的引用，数出 18 个必需单元、每个单元的消费者数、以及为什么它关键。摘录：

```
DeepBase.i18n                    Core          54 个消费者  全仓 i18n 单一入口
DeepBase.Config                  Core          17           配置单一入口
DeepBase.Manager                 Core          13           生命周期管理
DeepBase.DB.DoQry                Persistence    4           DB 查询唯一入口
DeepBase.Persistence.Manager.FireDAC  Persistence 1
DeepBase.Licensing               Features       2           授权验签（换脸禁区）
...
```

并通过一份 JSON 契约 + Python 校验器接入构建。

**问题**：这件事**本该由 DeepBase 自己做**。现在的结果是：

- 30+ 个消费者各自维护一份"我认为必需"的清单，彼此不一致；
- DeepBase 内部重构一个单元，**没有任何机制会 warn 到 54 个消费者**；
- 单元名是点分命名（`DeepBase.Config`），外部抓引用的正则极易漏匹配——DeepSync 侧第一次扫描就得过 0 结果，因为正则只匹配 `[A-Za-z_]\w*`。

**解决方案（建议）**

1. DeepBase 仓内发布契约工件，例如 `contract/consumer-contract.json` + `contract/check.py`，字段至少含：`unit` / `subdir` / `stability`（`stable` | `internal` | `deprecated`）/ `consumers` / `breaking_change_policy`。
2. 提供**破坏性变更检测**：CI 中对比上一次发布，若 `stability=stable` 的单元公开签名发生变化 → 门禁失败或强制在 CHANGELOG 记录。这是唯一能让 30+ 消费者在重构时被及时警告的机制。
3. README 明确"单元名含点号，消费者抓引用时正则须支持 `A.B.C` 形式"，免下一个踩坑者。

**验收标准**

- 仓内存在契约工件，且至少标注 18 个高消费单元的稳定性等级。
- CI 有一步"stable 单元签名变更检测"，可在不更新契约时失败。
- README 有点分命名提示。

---

### DB-005 — 13 个本地分支、14 个 worktree、3.8 GB `.tmp/`（**P2**）

**事实取证**：

```
$ du -sh .        → 13G
$ du -sh .git     → 35M
$ du -sh .tmp     → 3.8G   （64 个快照目录）
$ git worktree list → 14 条（主工作树 + 13 个）
```

14 个已注册 worktree 中，**11 个位于仓库内部**：

```
D:/_Progs/02Business/DeepBase/.claude/worktrees/perception-p2
D:/_Progs/02Business/DeepBase/.claude/worktrees/wyjx-colormatch-canary
D:/_Progs/02Business/DeepBase/.tmp/b1-before
D:/_Progs/02Business/DeepBase/.tmp/head-blocker
D:/_Progs/02Business/DeepBase/.tmp/wt_a1_8be7def
D:/_Progs/02Business/DeepBase/.tmp/wt_a1_head
D:/_Progs/02Business/DeepBase/.tmp/wt_a2_head
D:/_Progs/02Business/DeepBase/.tmp/wt_d6_before
D:/_Progs/02Business/DeepBase/.tmp/wt_d6_final
D:/_Progs/02Business/DeepBase/.tmp/wt_d6_head
D:/_Progs/02Business/DeepBase/.tmp/wt_d6_ship
```

**准确界定影响面**（避免夸大）：

- `.tmp/` 与 `__history/` **已被 `.gitignore` 且未被跟踪**（`git ls-files .tmp` = 0），所以 `git clone` / `git archive` / `actions/checkout` 的消费者**不受影响**；
- 但 **13 GB 工作树会影响一切按目录复制/sync 的路径**——整盘备份、Syncthing 同步、以及把仓库当文件夹拷给别人的场景。DeepBase 被 30+ 项目共享，这类路径并不罕见；
- `.claude/worktrees/` 与 `.tmp/*` 位于仓库内部，属"藏在库里的工作树"，`git status` 看不见它们，只有 `git worktree list` 能发现；
- 根目录散落 `antitamper_debug.log`、`compile_data005.bat`（后者是**唯一**的疑似构建脚本，见 DB-007）。

**解决方案（建议）**

1. `git worktree prune`（对 8 个 `.tmp/*` 大概率直接有效）；`.claude/worktrees/` 下两个确认分支已合入后 `git worktree remove`。
2. **把 worktree 清出仓库目录**：约定一律放 `D:/ProgData/DeepBase-*-wt`（仓外已有两个这么放的，是对的），根因是"临时 worktree 建在了库里"。
3. `.tmp/` 若无保留价值直接删除（3.8 GB）；要留就把 `.tmp/` 加进 `.gitignore`（若尚未在）并在 README 说明它是本地暂存区、不可 sync。
4. `antitamper_debug.log`、`compile_data005.bat` 清理或归档。

**验收标准**

- `git worktree list` 条数 ≈ 1-3，且无一条位于仓库目录内部。
- `du -sh .` 显著下降（清除 `.tmp/` 后预期 < 1 GB 量级）。
- 根目录无散落 `.log` / 一次性 `.bat`。

---

### DB-006 — 44 条编译期 hint/warning 泄露给所有消费者（**P2**）

**事实取证**：以 Delphi 13.1 Florence（BDS 37.0）Release Win64 构建 DeepSync 时，从 DeepBase 单元冒出 **44 条** hint/warning（去重后），涉及 **12 个文件**：

| 单元 | 条数 | 代码 |
|---|---|---|
| `Persistence/DeepBase.SQLLogger.pas` | 10 | H2443 |
| `Persistence/DeepBase.Persistence.Config.FireDAC.pas` | 9 | H2443 |
| `Persistence/DeepBase.Persistence.Manager.FireDAC.pas` | 9 | H2443 |
| `Features/DeepBase.Commerce.SafeClient.pas` | 4 | H2443 |
| `Features/DeepBase.Commerce.Backend.Http.pas` | 3 | H2443 |
| `Features/DeepBase.Net.Transport.pas` | 2 | H2443 |
| `Persistence/DeepBase.DB.DoQry.pas` | 2 | H2077 |
| `Core/DeepBase.Crypto.Hash.pas` | 1 | H2077 |
| `Core/DeepBase.FormState.pas` | 1 | H2443 |
| `Core/DeepBase.Manager.pas` | 1 | H2077 |
| `Core/DeepBase.Manager.Operational.pas` | 1 | H2077 |
| `Core/DeepBase.PluginManager.pas` | 1 | H2077 |

**准确分级**（避免把噪音当 bug 报）：

- **38 条 H2443「inline 未展开」**——`TFDParam.SetAsString/SetAsDateTime`（28）、`THTTPClient.SetContentType`（3）、`TJSONArray.GetValue`（6）、`TRttiType.GetHandle`（1）。成因是内联函数所在单元未纳入编译单元集（如 FireDAC 单元未在使用路径内），属**构建配置/性能提示，非功能缺陷**。真实影响是这些调用走的是非内联慢路径。
- **6 条 H2077「赋值后未使用」**——`DeepBase.Crypto.Hash.pas(599)` `TPasswordUtils.CheckStrength`、`DeepBase.Manager.pas(566)` `TDeepBaseManager.DoLocateConfigDB`、`DeepBase.Manager.Operational.pas(56)` `TDeepBaseManagerOperational.GetRetentionDays`、`DeepBase.PluginManager.pas(1095)` `TDeepBasePluginManager.IsValidPluginPath`、`DeepBase.DB.DoQry.pas(1889,1896)` `SkippedInUse`。**已逐条读源码核实：全部是函数入口的 `Result := False/0;` 防御性初始化，随后被无条件覆盖，属死存储，不是"校验被静默跳过"的功能缺陷。** 但价值在于：**它们会淹没同一编译批次里真正的死存储告警**。

**为什么值得修**：DeepSync 自己的验收标准含"dcc64(37.0) 零 Error 零 Warning"。44 条来自被依赖方的 hint 使这条门禁在任何消费者侧都无法满足——**消费者被迫在"放宽门禁"和"改不到的被依赖方代码"之间选**。这是平台库对消费者的隐性税。

**解决方案（建议）**

1. DeepBase 自身建立**零告警基线**：在自有 CI 的包构建门禁里输出 hint/warning 计数并对增量做门禁（不必一次清零，先"不增加"）。
2. H2443：把 FireDAC / `System.Net.HttpClient` / `System.Generics.Collections` / `System.TypInfo` 等内联所在单元纳入 DeepBase 包的 `contains`/搜索路径，让内联真正展开（兼得性能）。
3. H2077：删掉 6 处入口死存储（Delphi 对非托管 `Result` 不保证初始化，故需确认无"未赋值即返回"路径后删除；这 6 处从源码看均安全）。

**验收标准**

- DeepBase 自有 CI 构建 DeepBase 时 hint/warning 计数可见，且相对基线不增长。
- 上述 44 条在"消费者构建 DeepBase"场景下的复现数为 0 或有明确豁免清单。

---

### DB-007 — 无文档化构建入口（**P2**）

**事实取证**：仓库根目录**没有任何构建或测试脚本**，只有一个来路不明的 `compile_data005.bat`。CI 里的构建逻辑存在于 `.github/workflows/delphi-ci.yml`，但不落在开发机工作树上。

**后果**：DeepSync 为了能构建，自己 vendor 了一份 `scripts/env/delphi-13.1.bat` 并写了位置无关的 `build.bat`。**同样的工作 30+ 消费者各做了一遍。** 更糟的是这造成一个已发生的缺陷：DeepSync 早期用的 env 脚本在仓库外（`D:/_Progs/02Business/scripts/env/`），全新克隆**无法构建**。

**解决方案（建议）**

1. 提供一个根目录 `build.bat`：`cd /d "%~dp0"` 开头做到位置无关；先解析并校验 `BDS`/`dcc64` 再交给 msbuild；末尾打印**真实**产物路径。
2. 提供 `run_tests.bat`：调 `Tests/DeepBaseTests.dpr`，按 Category 分组（可用 `-e:`/`-i:` 排除需要 DB 环境或硬件的集成用例），并**不要**用手维护的 fixture 名白名单——用分类门禁，否则新 fixture 会被静默跳过。
3. README 顶部加"如何从零构建"三行。

**验收标准**

- 全新克隆 + 装好 Delphi 13.1 后，仅凭仓内脚本可完成构建与核心测试。
- `build.bat` 打印的产物路径与 dproj 的 `DCC_ExeOutput` 一致。

---

## 3. 对两条既有失实陈述的更正（避免下游重复排查）

DeepSync 的 `docs/tasks.md` 里长期写着两条 DeepBase 缺陷。2026-09-24 实测在 DeepBase 当前工作树上**均不成立**：

1. ~~`DeepBase.DB.DoQry.pas` 在 `Core/` 与 `Persistence/` 各一份~~ — 实测 `Core/` 下**不存在**该单元，仅 `Persistence/DeepBase.DB.DoQry.pas` 一份。（旧陈述可能源于历史上的重复，现已收敛。）
2. ~~`DeepBase.Unlock.pas` 在 `Core/` 与 `Features/` 中有重复~~ — 实测 `Core/` 下**不存在**该单元，仅 `Features/DeepBase.Unlock.pas` 一份。

DeepSync 侧的 `tasks.md` 已同步更正。**列在此处是请 DeepBase 侧确认"确实已收敛"而非"我漏看了"**——若其实是 `Core/` 下有等价功能的不同命名单元，那仍属重复实现，只是名字变了，值得单开一项。

---

## 4. 禁区（本工单明确不建议动的部分）

1. **RSA 本地验签 Licensing 逻辑**：DB-001 要求把 `DeepBase.License.pas` 的未提交改动落成提交或丢弃，但**明确不建议**在此过程中顺手重构验签算法。落盘即止。
2. **`Security.UBS2` / `SecureMemory` / `Security.DPAPI` / `MachineIdentity`**：同上——提交现状或丢弃，不做"顺手加固"。安全单元的顺手改动正是让 DB-001 变成 P0 的原因。
3. **支付回调处理逻辑**（`Commerce.*`）：本工单只涉及 H2443 提示，不要借机改回调语义。
4. **不要为了 DB-002 而批量改写历史**。发新版本、写 CHANGELOG 即可；`git filter-branch` / 改已发布 tag 会直接打断所有依赖 `origin/master` 的消费者。
5. **不要新增 vendored/submodule 方案**。DeepBase 被 30+ 兄弟项目共享，是平台库而非 DeepSync 私有依赖；把库复制进每个消费者只会立刻分叉。正确方向是 DB-004 的"契约显式化"。

---

## 5. 建议工单拆分与执行顺序

| 顺序 | 工单 | 对应项 | 前置 |
|---|---|---|---|
| 1 | **清理共享工作树**：安全单元改动落盘/丢弃 + 补 `.gitignore` | DB-001 | 无（最高优先，其余项都建立在"HEAD 可信"之上） |
| 2 | **分支治理**：确认并处置 `upgrade/delphi-13` + 清理本地分支 + README 写支持分支 | DB-003 | 无（独立，可与 1 并行） |
| 3 | **仓库卫生**：worktree  prune/移出 + 清 `.tmp/` + 根目录散落文件 | DB-005 | 无 |
| 4 | **发布治理**：定版本策略、统一版本号口径、CHANGELOG 追上 HEAD、发 `v1.1.0` | DB-002 | 工单 1（发布须来自干净工作树） |
| 5 | **消费者契约**：契约工件 + stable 签名变更门禁 | DB-004 | 工单 4（契约要对着某个发布版定义） |
| 6 | **编译噪音**：零告警基线 + H2443/H2077 处置 | DB-006 | 无（可随时） |
| 7 | **构建入口**：`build.bat` / `run_tests.bat` / README 三行 | DB-007 | 无（可随时） |

工单 1、2、3 属"低成本高确定性"，建议先做；4、5 是平台库长治久安的关键，但需要 DeepBase 侧先定策略。

---

## 6. 消费者侧已做的缓解（供参考，也用于反向推动本工单）

为免"只提问题不给背景"，说明 DeepSync 侧已经为这些问题打了哪些补丁——它们是本工单的现实动因，**不构成对 DeepBase 侧修复的替代**：

- `scripts/deepbase-contract.json` + `scripts/check-deepbase.py`：18 个必需单元 + 3 个必需目录的 fail-fast 校验，接入 `build.bat` / `run_tests.bat` 与两个 CI job。缺单元即硬失败并按消费者数排序输出，HEAD 偏离基线只告警。
- CI 的 `DEEPBASE_BRANCH` 已由 `upgrade/delphi-13` 改为 `master`，并补上了原本缺失的 DeepBase checkout 与契约校验。
- DeepSync `.git/config` 与 DeepBase `.git/config` 中内嵌明文 GitHub PAT 的 origin URL 均已剥离，改由系统 Git Credential Manager 托管。**该 PAT 曾以明文存在，仍建议轮换**（可能已进备份/Syncthing 同步盘）——这一项**DeepBase 侧也需独立确认并处置**，本工单未能覆盖 DeepBase 侧的同步盘与备份副本。

---

## 7. 验收总标准

本工单整体完成的最低定义：

1. `git status --porcelain` 对已跟踪文件为空，且所有安全/授权单元改动可在 `git log` 追溯。（DB-001）
2. 存在一个消费者敢 `pin` 的版本号，CHANGELOG 覆盖 `v1.0.0..HEAD` 的破坏性变更。（DB-002）
3. `upgrade/delphi-13` 已删除或已前移为活分支；README 写明消费者该用哪个分支。（DB-003）
4. 仓内有消费者契约工件，且 CI 能对 stable 单元签名变更告警。（DB-004）
5. `git worktree list` 无仓内工作树，仓库目录体积回到 GB 级以下。（DB-005）
6. 44 条编译期提示在消费者构建场景下清零或有豁免清单。（DB-006）
7. 全新克隆可凭仓内脚本完成构建与核心测试。（DB-007）

若只能做一件事：**做 DB-001**。其余六项影响的都是"将来会不会出问题"，只有 DB-001 影响"现在编译进 30+ 个产品的 DeepBase 到底是哪一版"。
