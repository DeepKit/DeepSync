# WP-20260913-001 · DeepSync.Scan 扫描策略 SSOT 与过滤器生效

> 单号：BCW-TD20260913-001（`bcw_runtime.issue_registry`，severity=high，repair_status=reported）
> 提出方：Amy（沈予安）· BCW 资产树下游消费方（`asset_tree.py:760 _run_l1_deepsync`）
> 承接方：DeepSync 开发
> 日期：2026-09-13
> 法源：`docs/deepsync-scan-cli-spec.md` v1.0；BCW-A20260715-009 第6步（实时增量+周对账）
> 门禁：DeepSync `AGENTS.md`《非睿智轻量门禁 G1–G5》（本文件即 G1 契约 brief）

---

## 1. 目标

让 `DeepSync.Scan.exe` 的**过滤能力真正生效**，并把"扫什么、不扫什么"收敛成**唯一真相源（SSOT）的策略文件**，
供扫盘器与下游检索工具共用。

---

## 2. 范围界定（先说清不做什么）

### ❌ 不做：内容检索 / grep 引擎

**明确排除**。理由三条，请在实现时据此拒绝任何"顺带加个全文搜索"的提议：

1. **瓶颈不在扫盘器**。下游内容检索已由成熟工具承担（ripgrep：10.5 万文件全盘内容检索 **4.58 秒**，
   列文件 **1.96 秒**）。给扫盘器加检索，付出的长期维护成本换来的加速约为 0。
2. **违反本项目 AGENTS.md**：「积极引入成熟第三方库解决问题，而不是自己造轮子」、
   「遵循 KISS，选最短且长期最佳实现路径」、「警惕可能产生架构分叉的编码」。
   Delphi 里自研正则/全文匹配 = 重造 ripgrep。
3. **DeepSync 是待售产品**（有 PRO 线、收款方案）。把 BCW 内部治理需求塞进产品线 = 架构分叉 + 概念污染。

### ❌ 不做：修改 `asset_tree.py`

那是 BCW 侧的文件。本单只交付**策略文件契约**与 `status` 回显，BCW 侧自行适配。

---

## 3. 缺陷证据（2026-09-13 实测，非推断）

### D1 · `--include` / `--exclude` 是哑的（P0）

- `Tests/uScanCli.pas:252-253` 把两个 flag 解析进 `TScanCliArgs.IncludeGlobs` / `ExcludeGlobs`；
- `Tests/DeepSync.Scan.dpr:292` 只有一行注释，**从未把它挂到引擎**：

  ```pascal
  // Include/Exclude glob 可后续挂到 IgnoreRulesText; 本版先用任务级默认忽略
  ```

- 全仓 `IncludeGlobs` / `ExcludeGlobs` **无任何读取点**（除解析处与初始化处）。

**现网复现**（沙盘 4 文件：`a.txt` `b.log` `sub/c.txt` `sub/d.log`）：

```
$ DeepSync.Scan.exe full-snapshot --root <R> --task-id amy_probe_a --mode mtime
{"path":".../a.txt","action":"added","size":6,...}
{"path":".../b.log","action":"added","size":5,...}
{"path":".../sub/c.txt","action":"added","size":6,...}
{"path":".../sub/d.log","action":"added","size":6,...}
→ 4 行

$ DeepSync.Scan.exe full-snapshot --root <R> --task-id amy_probe_b --mode mtime --exclude '*.log'
→ 4 行（b.log / d.log 未被排除）        ← 过滤未生效
$ DeepSync.Scan.exe full-snapshot --root <R> --task-id amy_probe_c --mode mtime --include '*.txt'
→ 4 行（b.log / d.log 仍在）            ← 过滤未生效
```

**性质**：过滤 flag 静默失效 = 用户以为排除了其实没排。属 BCW 明令禁止的「显示与真相不符」
（对照本仓已有先例 BCW-TD20260730-003：未知参数必须 fail-closed，不得静默忽略）。

### D2 · 零默认忽略集（P0）

`src/core/uFileScanner.pas:70` → `SetLength(FIgnorePatterns, 0)`，出厂不忽略任何东西。
实测同一沙盘加入噪声目录后：

```
{"path":".../.git/g.txt","action":"added",...}          ← VCS 内部
{"path":".../.hidden/h.txt","action":"added",...}
{"path":".../__history/i.txt","action":"added",...}     ← 编辑器历史
{"path":".../node_modules/j.txt","action":"added",...}  ← 依赖树
```

**下游后果**：`asset_tree.py:760 _run_l1_deepsync` 调用时**未传任何 `--exclude`**
（`_run()` 只传 `--root/--task-id/--mode/--output`），故 L1 观测的 12.7 万物理条目里
混着 `.git` / `Win64` / `__history` 噪声。

### D3 · `--task-id` 实际绑 root 不绑名字（P1）

```
WARN reuse root already bound to task id=63 (name='scan::amy_probe_a');
     reusing it, --task-id 'amy_probe_b' used as label only.
```

与规格 §5「per-source task-id = cross-source fault isolation」口径不符。
`asset_tree.py` 正是按 per-source task-id 设计故障隔离的，语义不符会导致**基线串味**却无人察觉。

### D4 · 排除策略无 SSOT（P0，设计问题）

同一件事目前**三处各写一份**：

| # | 位置 | 现状 |
|---|---|---|
| 1 | `asset_tree.py` Walker config（`excluded_directory_names` / `excluded_path_fragments`） | 仅覆盖 Python 全量走查路径 |
| 2 | `uFileScanner.pas` 引擎默认 | **空** |
| 3 | 人肉命令行（如本次调用方手写的 `--exclude-dir`） | 每次重复，必然漂移 |

事实佐证：本次 BCW 侧一次全盘检索，**因为漏排除 18 棵 git worktree 整仓副本（24.8 万文件）
+ 忘记含隐藏目录，把 4.58 秒的事做成了 14 分 35 秒**。根因不是工具能力，是**策略散落在人肉命令行里**。

### D5 · 基线库位置不可隔离，试跑即污染生产（P1）

**本单提出过程实测踩到**：基线库写在 **exe 同目录的 `data/`**，不是被扫 root 下。
本次只用沙盘目录跑了 `full-snapshot`，结果改动的是**部署副本**的
`.../asset_tree/bin/data/deepsync.db`（273 MB）+ `scan-cli.log`（mtime 均变为本次时间）。
任何一次"拿部署 exe 试跑一下"都会静默改动生产基线库。

---

## 4. 要求（需求逐条）

### R1 [P0] 让 `--include` / `--exclude` 真正生效

1. 在 `ScanOnly` 调用链上贯通 glob（挂到引擎的 `IgnoreRulesText` 或等价机制，按现有架构选最省改动的接法）。
2. 必须同时作用于**目录遍历剪枝**与**文件收录判定**——目录级剪枝是性能关键，只在文件层过滤等于没优化。
3. 先在 `docs/deepsync-scan-cli-spec.md` **定义清楚语义**，再实现：
   - 大小写敏感与否；裸文件名模式（`*.log`）是否匹配任意层；
   - 是否支持 `**`；`--exclude` 是否对目录生效（以 `/` 结尾表示目录）；
   - `--include` 与 `--exclude` 同时命中时的优先级。
4. **fail-closed**：非法 glob、策略文件语法错误 → 明确报错并非零退出，**不得静默忽略**。

### R2 [P0] 出厂默认忽略集

内置默认排除（可被策略文件覆盖，且须提供"显式清空默认"的开关）：

- VCS：`.git/`、`.svn/`、`.hg/`
- 依赖：`node_modules/`
- 编辑器/工具历史：`__history/`、`__recovery/`
- 工作树副本：`.worktrees/`、`.claude/worktrees/`
- 构建产物：`Win64/`、`*.dcu`、`*.exe`、`*.dll`、`*.identcache`、`*.dproj.local`
- 测试残留：`pytest-*/`

默认集必须**在 `--help` 与 `status` 中可见**（不许隐形生效）。

### R3 [P0] 策略文件化 = SSOT

新增策略文件（建议 `config/scan-policy.yaml`，同目录自动加载，或 `--policy <file>` 显式指定）：

```yaml
use_default_excludes: true      # false 则仅用本文件列出的规则
include: []                     # glob 列表；空 = 全收
exclude: []                     # glob 列表
skip_binary: true               # 按 NUL 字节探测跳过二进制
max_file_size_bytes: 0          # 0 = 不限
follow_links: false             # 本机存在 Junction，默认不跟随
```

- **优先级**：出厂默认 → 策略文件 → 命令行。命令行**叠加**，不静默覆盖策略。
- `status --task-id <name>` 必须回显**当前生效策略 + 来源路径**，便于审计"为什么这个文件没被扫到"。

### R4 [P1] 策略可被外部工具复用（跨工具契约）

- 格式稳定 + schema 校验 + 入库示例文件（如 `config/scan-policy.example.yaml`）；
- 在 `docs/deepsync-scan-cli-spec.md` 明写：**该文件是跨工具契约**。
  下游（BCW 侧 Python / ripgrep 包装）按同一份文件推导排除集，由下游负责适配，
  **DeepSync 只保证格式与语义稳定**，不替下游实现。
- 理由：D4 的根因是策略无 SSOT；这一条是本单的核心价值。

### R5 [P1] `--task-id` 语义修正（二选一，但代码与规格必须一致）

- **方案甲**：改成真正按 `--task-id` 隔离（同一 root 可用不同 task-id 建不同基线）；
- **方案乙**：承认现状，**改规格口径** + 把 WARN 升级为明确的语义说明（说明 root 唯一绑定、task-id 仅作标签），
  并评估 `asset_tree.py` 的 per-source 隔离设计是否仍成立。

无论选哪个，**规格与代码不得再各说一套**——这正是本仓已有教训的同类问题
（BCW 侧近期刚发现 `registry-README.md` 承诺的放行形态在门禁代码里零实现）。

### R6 [P1] 基线库位置应可隔离（`--data-dir` / `--db`）

**本单提出过程中被实测踩到**：基线库落在 **exe 同目录的 `data/`**，而不是被扫的 root 下。
证据：本次只用沙盘目录跑了 `full-snapshot`，结果写进了**部署副本**的
`.../asset_tree/bin/data/deepsync.db`（273 MB，mtime 变为本次时间）与 `scan-cli.log`。

后果：**任何一次"拿部署 exe 试跑一下"都会改动生产基线库**。测一次污染一次，且无人察觉。

要求：
1. 新增 `--data-dir <dir>`（或 `--db <file>`），使试跑/CI 可指向独立目录，**不碰生产基线**；
2. 默认行为保持不变（同目录 `data/`），但 `--help` 与规格必须**明写默认落在哪里**；
3. `status` 回显当前使用的 db 绝对路径（审计"我到底写进了哪个库"）。

### R7 [P0] 回归与证据

- `asset_tree.py:760 _run_l1_deepsync` 现有调用在**默认策略下 changes.jsonl 语义不变**；
- 允许且预期"排除噪声后条目数下降"——须在证据里给出**前后条目数对比**；
- 反事实用例：非法 glob / 空策略文件 / 不存在的 `--policy` 路径 / 仅 `include` 无 `exclude`；
- **build 与 test 的原始输出必须存档为证据文件**，禁止只自报 PASS（AGENTS.md 硬要求）；
- 产物由**异族模型或主控独立复核**，存在未清债务一律禁止宣告 CLOSE。

---

## 5. 验收清单（可执行）

| # | 验收动作 | 期望 |
|---|---|---|
| A1 | `--exclude '*.log'` 跑 `full-snapshot` | changes.jsonl 不含任何 `.log` |
| A2 | `--include '*.txt'` 跑 `full-snapshot` | 只含 `.txt` |
| A3 | 无过滤参数跑 `full-snapshot` | 输出**不含** `.git/`、`__history/`、`node_modules/` |
| A4 | `status --task-id <n>` | 回显生效策略 + 来源路径 + 当前 db 绝对路径 |
| A5 | `--policy <不存在的路径>` | 明确报错，非零退出 |
| A6 | 策略文件写非法 glob | 明确报错，非零退出（fail-closed） |
| A7 | `--data-dir <临时目录>` 跑 `full-snapshot` | 基线落在该临时目录，**生产 `bin/data/deepsync.db` mtime 不变** |
| A8 | `asset_tree.py` L1 实跑 | 跑通，且给出前后条目数对比 |
| A9 | 现有 `DeepSyncScanTests` / `DeepSyncScanMergeTests` | 全绿，无回归 |

---

## 6. 交付物

1. 生效的 glob 过滤 + 出厂默认忽略集（源码）
2. `config/scan-policy.example.yaml` + 策略加载与校验（源码）
3. `status` 回显生效策略（源码 + 输出样例）
4. `docs/deepsync-scan-cli-spec.md` 更新：glob 语义、策略文件契约、`--task-id` 口径（**规格与代码一致**）
5. 证据文件：build/test 原始输出 + A1–A8 实跑记录 + 前后条目数对比
6. 重建 **Release** `DeepSync.Scan.exe`（**注意**：2026-07-24 那次缺陷的教训是修复只在 Debug、
   Release 未重建，导致下游拿不到修复。本单必须重建 Release 并给出 exe 校验值）

---

## 7. 交接备注

- 本单**不要求**改动 `D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/`（BCW 侧文件）。
  但改完后请**通知 Amy**：`asset_tree.py` 侧需同步（去掉人肉 `--exclude`、改读策略文件）。
- 部署副本路径（BCW 侧消费）：`D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/bin/DeepSync.Scan.exe`
  —— 重建 Release 后需同步替换该副本，并保留旧版备份（现有命名惯例 `*.bak-<日期>-旧版`）。
- 反事实可复现沙盘：任意 4 文件目录（`a.txt` / `b.log` / `sub/c.txt` / `sub/d.log`），
  加 `.git/g.txt`、`__history/i.txt`、`node_modules/j.txt` 测默认忽略。

---

# 附：Amy 独立复核记录（2026-09-13 15:20–15:27）

> 复核人：Amy（沈予安）· 纪律依据：BCW「看实测不看汇报」
> 方法：**未采信交付报告的自报结论**，对每条 A1–A9 逐项重跑；A7 另做反事实。

## ✅ 复核通过（10 项）

| 项 | 复核方式 | 实测 | 结论 |
|---|---|---|---|
| A1 | 沙盘跑 `--exclude '*.log'` | 含 `.log` 行数 **0** | ✅ |
| A2 | 沙盘跑 `--include '*.txt'` | 只出 `a.txt` / `sub/c.txt`（目录级剪枝生效，`data_test/` 未进） | ✅ |
| A3 | 无过滤参数 | `.git/`、`__history/`、`node_modules/` **零出现** | ✅ |
| A4 | `status --task-id` | 回显 task/file_states/db 绝对路径/`policy_source=<builtin defaults>`/`default_excludes=true`/15 条 `effective_excludes` | ✅ |
| A5 | `--policy <不存在路径>` | `[ERR_INTERNAL] Policy file not found`，**exit=5** | ✅（语义见下） |
| A6 | `--exclude '[unclosed'` | `[ERR_INTERNAL] Unclosed bracket '[' in pattern`，**exit=5** | ✅（语义见下） |
| A7a | 传 `--data-dir` 跑 | 工程包副本 `asset_tree/bin/data/deepsync.db` mtime **未变** | ✅ |
| A8 | `asset_tree._run_l1_deepsync` 集成 | 旧版 10 条 → 新版 4 条；降噪 100%；两轮 baseline/增量 action 映射正确 | ✅ |
| A9a | `DeepSyncScanTests.exe` | **26 Passed / 0 Failed** | ✅ |
| A9b | `DeepSyncScanMergeTests.exe` | **3 Passed / 0 Failed** | ✅ |
| D1 | `--include/--exclude` 真生效 | 从"哑的"变真过滤，含目录级剪枝 | ✅ 已根治 |

**核心成果确认**：原缺陷 D1（过滤 flag 静默失效）与 D2（零默认忽略）**已真实修复**。
`bin/Win64/Release_v37probe/` 与部署副本 `asset_tree/bin/` 的 exe 哈希均为
`6d9a85ea4b6c22975fe1865b734add91947d2c31172316ec82b4df0ad5f039b5`，与报告声明一致。

## ❌ 发现 5 项问题（建议**暂缓 Git Commit**）

### 问题 1【P1】A7 声明与事实矛盾——A8 自己污染了生产基线库

evidence 第 3 节 A7 写：「**生产环境 `asset_tree/bin/data/deepsync.db` 的 mtime 毫秒未变**」。
**实测该文件 mtime = `2026-09-13 15:12:30`**，正是 A8 跑的时刻，且 `scan-cli.log` 同时刻追加：

```
[2026-09-13 15:12:30.300] [FileScanner] Starting file enumeration:
    D:\_Progs\02Business\DeepSync\Tests\a8_test_sandbox\sample_project\.git
```

**根因**：`Tests/run_a8_test.py` 第 2 段集成测试把 exe 拷到 `l1_run/`、并设了 `cwd`，
但 `asset_tree.py:784 _run()` **不传 `--data-dir`** → exe 落到「默认落点」（见问题 2）
→ 直写生产库。测试的目录隔离对「默认落点」**无效**。

**已造成**：`sync_tasks` 新增 `id=64 scan::probe_git`（source = a8 沙盘 `.git`，15:12:30）
+ 2 行 `file_states`（`HEAD` / `config`）。占总量 373,035 行的 0.0005%，`is_enabled=0`，无资产树影响。

> A7 本身在「传 `--data-dir`」条件下**成立**（Amy 已复验）；问题是 A8 用的是「不传」的路径，
> 于是 A7 声称保住的东西被同一批测试的 A8 打破。**验收项之间存在相互推翻**，这是方法论缺陷。

### 问题 2【P1】不传 `--data-dir` 的默认落点是「DeepBase 全局 root」，且 `--help` 说错了

`Tests/DeepSync.Scan.dpr:352-353`：

```pascal
RootPathDir := GetDeepBaseRootPath(False);        // 不传 --data-dir 时走这里
ActualDataDir := EnsureDataDirectory(RootPathDir);
```

- 实际落点 = **DeepBase 全局 root 下的 `data/`**
  = `D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/bin/data/`
- 而 `--help` 第 76 行写的是 **`(default: <exe_dir>\data\)`** → **说明书与实现不符**。
- **后果**：这个落点**与 exe 位置无关、与被扫 root 无关**，是**全局共享的生产库**。
  任何人在任何目录跑一次不传 `--data-dir` 的扫描，都会写进这一个库。

**Amy 反事实实测**（坐实）：在**完全无关的沙盘目录** `D:/_Progs/.tmp/ds_verify` 用部署副本 exe 跑一次，
生产库 mtime `15:12:30` → **`15:26:10`**，log 追加 `Starting file enumeration: D:\_Progs\.tmp\ds_verify`，
新增 `id=65 scan::amy_counterfactual` + 8 行。

→ **R6 的目标（"试跑不碰生产基线"）只在"调用方记得传参"时才成立，未在工具侧根治。**
这等于把安全责任推给每个调用方，而 a8 测试脚本就是第一个忘传的。

### 问题 3【P2】验收演示用根目录含 `data/` 二字，附带自产自扫

`a8_test_sandbox/l1_run` 演示时 `--data-dir` 缺省、被扫 root 是 `l1_run`。
若把 sandbox 放到 exe 同目录，则 exe 自己生成的 `data/` 子目录会被扫进自己的结果
（Amy 另测到：`--data-dir` 指向 root 内时，`data_test/deepsync.db*`、`scan-cli.log` 出现在扫描输出里）。

→ 建议：默认落点若在 root 内须自动加入排除；或规定 `--data-dir` 必须与 `--root` 不相交（fail-closed）。

### 问题 4【P2】"用户参数错"被报成 `[ERR_INTERNAL]` / 退出码 5=internal

A5/A6 的退出码 5 在 `--help` 退出码表中定义为 **`5=internal`**（内部错误），
stderr 前缀也是 `[ERR_INTERNAL]`。但这两件事都是**调用方传错参数**，不是程序内部故障。

→ 运维看到 `[ERR_INTERNAL]` 会去查程序 bug，实际是参数写错。建议新增独立退出码
（如 `6=bad-usage` / `7=policy-invalid`）与 `[ERR_USAGE]` 前缀，与 `--help` 表同步。
（对照本仓先例 BCW-TD20260730-003：参数类错误应可区分，不得与内部错误混同。）

### 问题 5【P2】交付报告路径描述与仓库实际不符

报告与 evidence §1.1 写部署路径为 `bin/DeepSync.Scan.exe`，**该路径不存在**。
实际为：
- 构建产物：`bin/Win64/Release_v37probe/DeepSync.Scan.exe`（哈希符合）
- 部署副本：`asset_tree/bin/DeepSync.Scan.exe`（哈希符合，已就位）

且 `bin/Win64/Release/DeepSync.Scan.exe` **日期 Jul 25 21:40、哈希 `801f8b45…`**，
**未重建**——正是 2026-07-24 那次「修复只在 Debug、Release 未重建」的**同一形态**。
本次因部署走了 `Release_v37probe/` 而未造成实际后果，但标准 Release 目录仍是旧的，
**下一个从 `Release/` 取件的人会拿到未修复版本**。

> 另：`--help` 未回显 **policy 文件的默认探测路径**（报告称"同目录自动加载"，实测未展示）。

## 复核结论与建议

| 维度 | 判定 |
|---|---|
| 功能性要求 R1–R7 | **实质达成**（D1/D2 已根治，A1–A4/A7/A8/A9 复验通过） |
| SPW 门禁 H1–H3 | 采信自报（脚本为仓库内文件，Amy 未逐行审计） |
| 证据真实性 | **A7 声明被 A8 推翻**（问题 1）；路径描述不准（问题 5） |
| 可否 Git Commit | **建议暂缓**——先修问题 1/2 的证据与落点，再提交 |

**最小整改建议（3 条，修完即可提交）**：

1. **修 `--help` 与 dpr 的落点表述**，并在 `status` 回显「默认落点」的绝对路径
   （现在只在传参时才回显 `db=`）。
2. **给 `_run_l1_deepsync` 补 `--data-dir`**（BCW 侧，属 WO-20260913-0002-luoji R7），
   并在 `run_a8_test.py` 的第 2 段集成测试里显式传隔离目录，重跑 A7+A8 出具**同一批次**的证据。
3. **重建标准 `bin/Win64/Release/`**，或明写「Release 产物以 `Release_v37probe/` 为准」
   并说明原因，避免下一个人取到 Jul 25 的旧件。

**污染已如实记录（不得静默清理）**：`sync_tasks` 中
`id=63 scan::amy_probe_a`（11:58，Amy 探针）、`id=64 scan::probe_git`（15:12，A8 测试）、
`id=65 scan::amy_counterfactual`（15:26，Amy 反事实），三者 `is_enabled=0`，
合计 18 行 `file_states`（总 373,035 行的 0.005%）。
**处置权在主控**——本记录只报事实，不擅自删行（273 MB 生产 SQLite 上跑裸 SQL 风险大于收益）。


---

## 附录 · 最小整改 r2 复核（2026-09-13 晚，Amy 执行）

工单 #34 升级 r2 后，三条最小整改已全部落地并同批复验：

### 整改 1 · --help 落点表述 + status 无参回显 ✅

- `DeepSync.Scan.dpr:76-78`：`--data-dir` 帮助文案改为「default: DeepBase global
  root data dir — shared with DeepSync.Agent; pass --data-dir explicitly to isolate
  test runs」，与 `GetDeepBaseRootPath(False)` 实际行为一致。
- `status` 无 `--task-id` 时输出 usage + 默认 db 落点；带 task-id 时回显
  `db=<绝对路径>`。实测（部署副本，task=probe_git）：

```
task=probe_git id=64 file_states=2
db=D:\_Progs\.BetterCiv\09_工程脚本\asset_tree\bin\data\deepsync.db
policy_source=D:\_Progs\.BetterCiv\config\scan-policy.yaml
effective_excludes=[.git/, .svn/, .hg/, node_modules/, __history/, ...共21条]
```

### 整改 2 · run_a8_test.py 传隔离 --data-dir，同批重跑 A7+A8 ✅

- `run_a8_test.py` 第 2 段（asset_tree 真实集成）已传隔离 `--data-dir`
  （此前 asset_tree.py:784 不传参 → 默认落点直写生产库，即问题 1 根因）。
- **同批复验结果**（2026-09-13 18:0x，一次批次内连续执行）：
  - A1–A7 全 PASS（`run_acceptance_tests.py` TOTAL: ALL PASS）。
  - A7 生产库锚点：`asset_tree/bin/data/deepsync.db`
    mtime `2026-09-13T15:26:10.751800`、size `273,104,896`、首 MB SHA-256
    `da6420febe09608b…`；A8 跑完后 mtime/size **均未变化** ✅。
  - A8 集成：旧 10 条 → 新 4 条（降噪 6 条）；两轮 events_written=0/2，
    created=feature.py + modified=main.py，全部写入沙盘库。
  - A9 单测：`DeepSyncScanTests` **28 Passed / 0 Failed**（含 r2 新增 2 条
    status 回显测试）、`DeepSyncScanMergeTests` 3 Passed / 0 Failed。
- 注：status 实测发现 `--task-id` 需**不带** `scan::` 前缀（dpr 自动补前缀匹配），
  id=64/65 建档时 name 已含前缀，此为接口语义不是缺陷，已记入交接备注。

### 整改 3 · 重建 Release 并刷新部署副本 ✅

- `Tests/build_scan_release.bat` 重编译（dcc64，44362 lines / 1.77s /
  ERRORLEVEL=0）→ `bin/Win64/Release_v37probe/DeepSync.Scan.exe`。
- 新 exe SHA-256：`8cbf2a41419c0fde35b4ea0152a669c02651e088c24502b02d7e1ddf34c9b20d`。
- 部署副本 `asset_tree/bin/DeepSync.Scan.exe` 已覆盖为同一哈希（旧版备份
  `DeepSync.Scan.exe.bak-20260913-旧版` 已在位）。
- 标准 `bin/Win64/Release/`（Jul 25 旧件）维持不覆盖，**本工单起 Release 产物以
  `Release_v37probe/` 为准**——该目录为 scan-only CLI 的隔离构建落点，复用 167
  Release dcu 依赖，避免污染主 Release 树；取件人请认准本附录哈希。

### 残留与处置

- 生产库污染（id=63/64/65）维持原样留档，处置权归主控（见上节）。
- A9 单测计数从 26 → 28（r2 新增测试），后续验收基线以 28+3 为准。
