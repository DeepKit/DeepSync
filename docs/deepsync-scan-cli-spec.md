# DeepSync.Scan.exe — 增量资产扫描 CLI 规格

> 版本：v1.1 | 状态：WP-20260913-001 扫描策略 SSOT 与过滤器生效定稿
> 需求方：BetterCiv 第二大脑（`D:/_Progs/.BetterCiv`）资产树管线
> 提交方：Amy（沈予安）| 实现方：DeepSync 同事
> 法源：BCW-A20260715-009 第6步（实时增量+周对账）；WP-20260913-001 (BCW-TD20260913-001)

---

## 1. 背景与目的

### 1.1 问题
BetterCiv 工作台 `09_工程脚本/asset_tree/asset_tree.py` 现做物理资产扫描是**纯全量
`os.walk`**，跨 9 个 source 目录扫 127163 个物理条目，每次重建卡片集，慢且无增量
基线。第6步"实时增量+周对账"需要增量能力，但现有 scan 无缓存、无 mtime 跳过、
无 fingerprint 比对（`asset_tree.py` L162-224）。

### 1.2 机会
DeepSync 内部已有一套完整的"快照+diff+增量"引擎（见 §2），为文件**同步传输**
服务，但没暴露成可被外部脚本调用的 CLI。`DeepSync.Agent.exe` 已是
`{$APPTYPE CONSOLE}`（`DeepSync.Agent.dpr:3`），说明本项目已有 console exe 范式。

### 1.3 目标
新开一个**独立 console exe `DeepSync.Scan.exe`**，复用 DeepSync 现有变更跟踪引擎，
对外暴露增量扫描 CLI，供 `asset_tree.py` 以子进程方式调用，把"扫 12.7 万文件每次
全量重建"变成"只比对上次快照出变更清单"。**不触发任何文件复制/传输**，与
DeepSync 的同步功能解耦。

---

## 2. 复用现有引擎（不重写）

CLI 实现优先复用 DeepSync 已有引擎，不要重写 watch/snapshot/diff 逻辑：

| 内部能力 | 位置 | 字段/作用 |
|---|---|---|
| `TFileStateCache` | `src/core/uSyncDatabase.pas:115` | 轻量增量缓存：`{FileSize, ModifiedTime, IsSynced}`；FilePath 作为字典 key |
| `file_states` SQLite 表 | `uSyncDatabase.pas` | 持久化上次每文件快照（增量基线） |
| `sync_tasks` SQLite 表 | `uSyncDatabase.pas` | 任务隔离：`{SourcePath, TargetPath, use_hash_comparison, hash_option, ...}` |
| `LoadFileStateMap` | `src/core/uSyncEngine.pas:149` | 加载上次快照做 diff |
| `DetermineNeedCopy` | `uSyncEngine.pas:150` | size+mtime 判定是否变（可选 hash） |
| `DetectAndPropagateDeletes` | `uSyncEngine.pas:141` | 检测删除 |
| `ExecuteIncremental` | `uSyncEngine.pas:134` | 增量执行入口 |
| `TNativeFileWatcher` | `src/core/uNativeFileWatcher.pas` | `ReadDirectoryChangesW` 实时 watch（CLI 可选） |
| `use_hash_comparison` / `hash_option` | sync_tasks 表 | 任务级 hash 比对开关 |

**判定逻辑基线**：`DetermineNeedCopy` 默认用 **size + mtime**（快、跨平台、零误判
非内容变化），任务级开 `use_hash_comparison` 后改用 hash（准、抗 mtime 假变化）。
CLI 命令须透传这个开关（见 §4 `--mode`）。

---

## 3. CLI 输出粒度（expert-review 会议定稿 → 方案 A 变化清单）

### 3.1 选定方案：**A 变化清单**

`DeepSync.Scan.exe` 只输出 `changes.jsonl`，每行一个文件变更。DeepSync 做它本就
在做的文件系统 diff（`DetermineNeedCopy` + `DetectAndPropagateDeletes`），
**classify 和 BetterCiv schema 主权留在 asset_tree 下**，asset_tree 拿到变更清单
后只对变更文件跑 classify，增量合并进 `current/assets.jsonl`。

### 3.2 为什么不选 B / C

**不选 B（全量 asset 清单外包给 DeepSync）的硬证据**：asset_tree 的 classify
（`asset_tree.py` L111-129）依赖 5 个 BetterCiv 专有输入，DeepSync 一个都拿不到：

1. `primary_type` — 来自 `asset-source-registry.json`（L7-19），不是文件系统属性。
   DeepSync 不知"该目录属于哪个 source"就无法生成 primary，L126/L129 回退失效。
2. 硬编码中文路径启发式 `{小说, literary, fiction, content} & parts`（L124）—
   Delphi 复刻有 string-encoding 风险。
3. `SKILL.md` 存在性探测（L115, L203）— BetterCiv 约定，非通用 FS 信息。
4. 三个 shell 化 git 子进程发 `metadata.git_head/git_branch/git_remote`
   （L167-173, L194-202）。
5. `stable_id = sha256(source_id|asset_type|uri)`（L49-58）— asset_id 含
   `asset_type`，classify 演变会改 asset_id。外包 classify 会让 DeepSync 的分类
   错误**静默重写既有 ENT- ID 并破坏 formal_asset_ledger 引用**。

选 B 等于让 Delphi 进程维护 BetterCiv schema 副本 + 仍有 20% classify 做不了
（authority_system / formal_asset_candidate / codex-skills 语义全在 registry）。
B 只在"把两条系统合并成一条"的终局迁移里有意义，**不是当下协作接口**。

**不选 C（标准格式+适配层）**：C 的适配 map 在当前规模 < 30 行，写进 asset_tree 即可，
不值得单独建插件目录。C 仅在"DeepSync 服务多消费方 / 输出格式预期演进 / DeepSync
长期做成 BCW FS 事实层"任一成立时才划算，**当前都不成立**。

### 3.3 输出文件格式样例（`changes.jsonl`）

每行一条 JSON：

```jsonl
{"path":"D:/_Progs/.BetterCiv/09_工程脚本/asset_tree/asset_tree.py","action":"modified","size":12834,"mtime":"2026-07-22T14:30:00Z","hash":null}
{"path":"D:/_Progs/.BetterCiv/www/todo.md","action":"added","size":120,"mtime":"2026-07-22T15:00:00Z","hash":null}
{"path":"D:/_Progs/.BetterCiv/www/old.md","action":"deleted"}
{"path":"D:/_Progs/.BetterCiv/www/draft.md","action":"renamed","from":"D:/_Progs/.BetterCiv/www/wip.md","size":500,"mtime":"2026-07-22T15:10:00Z","hash":null}
```

字段约定：
- `path` — 绝对 Windows 路径，规范化（正斜杠，`..` resolve）。
- `action` — `added` / `modified` / `deleted` / `renamed`。
- `size` / `mtime` — 变更后状态（deleted 无；mtime 用 ISO-8601 UTC，Z 结尾）。
- `hash` — 仅当 `--mode hash`（任务级开 `use_hash_comparison`）时非 null；mtime
  模式默认 null，asset_tree 不依赖它做增量判据。
- `from` — 仅 `renamed` 有。

**renamed 处理**：DeepSync 尽力发出 `action:"renamed"`+`from`；若 `TNativeFileWatcher`
未捕捉到重命名对，**回退为 deleted(oldpath) + added(newpath)**——asset_tree 两侧都能独立
存活，`reconcile()` 已有的源 URI 循环会自然重链父树。**不要卡 CLI 发布等 rename-first**。

### 3.4 DeepSync ↔ asset_tree 职责切分

| 职责 | 归属 |
|---|---|
| 文件系统 walk | DeepSync CLI |
| size+mtime / hash diff（`DetermineNeedCopy`） | DeepSync CLI |
| 删除检测（`DetectAndPropagateDeletes`） | DeepSync CLI |
| 快照持久化（`file_states`，增量基线） | DeepSync CLI |
| classify（primary_type / SKILL.md / 中文启发式 / git 探测） | **asset_tree** |
| `stable_id` 公式 / Asset schema / formal_kind | **asset_tree** |
| 9 源 task-id 路由（按 path 前缀归 source） | **asset_tree** |
| 增量合并进 `current/assets.jsonl` | **asset_tree** |
| 每周全量 scan 兜底校验 | **asset_tree**（见 §5 约束#7） |

### 3.5 性能特性

方案 A 把 127163 条目的扫描从 **O(N) 全量重建** 变 **O(D) 差异处理**（D=本次变更数）。
DeepSync 的 `file_states` SQLite 即 diff baseline，asset_tree 无需关心 baseline 策略——
可在不触碰 formal_asset_ledger 的前提下换 mtime/hash 策略（现有 `sync_tasks` 开关）。

---

## 4. 命令规格

> 以下为不管 §3 选哪个方案都成立的部分。

### 4.1 `scan-snapshot`（增量扫描，核心命令）

```
DeepSync.Scan.exe scan-snapshot \
  --root "<目录绝对路径>" \
  --task-id <已注册的 scan source_id> \
  [--mode mtime|hash]          # mtime=size+mtime(默认,快), hash=内容hash(准)
  [--output "changes.jsonl"]   # 不给则出 stdout
  [--include "<glob>"]         # 可选 glob 包含过滤 (可多次叠加)
  [--exclude "<glob>"]         # 可选 glob 排除过滤 (可多次叠加)
  [--policy "<file>"]          # 策略配置文件 (SSOT 契约; 默认自动探测)
  [--data-dir "<dir>"]         # 基线 DB 与日志存放目录 (默认: <exe_dir>\data\)
  [--no-default-excludes]      # 显式关闭出厂内置的 22 条默认排除规则
  [--exit-code on-changes]     # 有变化退 1, 无变化退 0 (给脚本判断用)
  [--no-sync]                  # 必须默认开: 扫描只出清单不触发任何复制
```

**过滤规则语法与语义**：
- **大小写敏感性**：Windows 平台下 glob 匹配采用**大小写不敏感**（Case-Insensitive）。
- **裸文件名模式**（如 `*.log`, `*.dcu`, `node_modules`）：不含路径分隔符，匹配任意目录层级下的文件名或路径分段。
- **带路径模式**（如 `sub/*.txt`, `src/utils/*`）：匹配对应路径结构；支持 `**` 通配任意深度的子目录。
- **目录级剪枝**：以 `/` 或 `\` 结尾的排除模式（如 `node_modules/`, `.git/`）直接在目录遍历阶段**剪枝跳过**（不进入子目录遍历），确保大仓扫描性能。
- **过滤优先级**：
  1. 出厂内置默认排除（22 条）
  2. 策略文件（`scan-policy.yaml`）
  3. 命令行参数（`--include` / `--exclude` 追加叠加）
- **判定仲裁**：**排除优先（Deny beats Allow）**。若文件命中任意排除规则，则坚决丢弃；若指定了至少一条包含模式，则文件必须同时命中至少一条包含模式方可收录；若未指定包含模式，则除排除项外全量收录。
- **fail-closed 准则**：遇到非法 glob 模式（未闭合中括号、非法冒号等）或无法读取/解析的策略文件，CLI 立即终止并以退出码 5 报错，**禁止静默忽略**。

**行为**：
1. 按 `--task-id` 从 `file_states` 加载上次快照（`LoadFileStateMap`）。
2. walk 一次 `--root`（应用目录剪枝与文件过滤）。
3. 逐文件用 `DetermineNeedCopy` 比对（`--mode` 透传 hash 开关）。
4. 变了的写输出（stdout 或 `--output` 文件），每行一条。
5. **原子写回新 `file_states` 快照**（写临时文件 → rename），供下次增量基线。
6. 删除走 `DetectAndPropagateDeletes`。
7. `--no-sync` 默认开：不调用任何 sync/复制路径。

**`--mode` 精度与边界（下游须据此消费）**：

- **mtime 模式（默认）**：判定 = `size 变` **或** `mtime（秒级）变`。mtime 按
  **基线存储精度（秒）**比对（`DateTimeToUnix` 规约两侧到 Unix 秒），消除 NTFS
  亚秒(100ns) 与 DB 秒级存储往返后的假阳性（修前恒报 modified，
  BCW-TD20260724-001）。
  - ✅ **能可靠检出**：size 变化、mtime 跨秒变化（正常编辑/覆盖写都满足）。
  - ❌ **会漏报**：内容改了但 **size 不变** 且改动落在**同一秒**内（mttime 未跨秒）。
    罕见但存在（原地短改、某些编辑器原地写）。**下游不要把 mtime 模式的"无变化"
    当绝对证据**；要内容级可靠，用 hash 模式。
- **hash 模式（`--mode hash`，需任务级 `use_hash_comparison`）**：内容 hash 比对，
  内容变即报，不受 mtime 抖动/同秒改动影响。**代价**：每文件读全文算 hash，大目录慢。
  对 mtime 易抖动的源（git 工作树、registry、robocopy 重置 mtime 的克隆）**应默认
  hash**。
- **下游消费建议**：把 mtime 模式视作"快速初筛"——扫出 `modified` 进二次确认队列；
  把 hash 模式视作"定论"。两者可用 `--exit-code on-changes` 串脚本：先 mtime 快扫，
  命中再 hash 复核，兼顾速度与可靠。

### 4.2 `full-snapshot`（首次/重置基线，可选）

```
DeepSync.Scan.exe full-snapshot \
  --root "<目录>" \
  --task-id <source_id> \
  [--policy "<file>"] \
  [--data-dir "<dir>"] \
  [--output "all.jsonl"]
```

首次跑或基线丢了时用，全量写一次 `file_states` 快照 + 输出全量清单。等价现有
asset_tree 的全量 scan，但顺带建好增量基线。此命令建立基线后，后续全走
`scan-snapshot` 出增量。

### 4.3 `status`（查基线健康与策略审计）

```
DeepSync.Scan.exe status --task-id <id> [--data-dir "<dir>"] [--policy "<file>"]
```

回显该 task 的基线条目数、生效策略契约与数据库绝对路径。输出格式：
```
task=<name> id=<num> file_states=<count>
db=<deepsync.db绝对路径>
policy_source=<策略文件路径或<builtin defaults>>
default_excludes=true|false
effective_excludes=[...]
effective_includes=[...]
```
供下游与审计脚本确认"当前生效的排除集为何、是否使用了隔离库"。

### 4.4 退出码约定

```
0  无变化（--exit-code on-changes 模式）或任务成功
1  发现有变化（仅 --exit-code on-changes 模式）
2  基线缺失 → 提示先跑 full-snapshot
3  task-id 未注册/无效
4  --root 不存在或不可读
5  内部错误（含策略语法错误、非法 glob 模式等 fail-closed 退出）
```

### 4.5 扫描策略 SSOT 契约（`scan-policy.yaml`）

为彻底消除"扫盘器与下游检索器人肉各写一套排除规则"导致的策略漂移与全盘检索失控，
引入 `config/scan-policy.yaml` 作为跨工具的**唯一真相源（SSOT）契约**。
扫盘器与下游（Python 资产管线、ripgrep 包装等）共用同一份策略推导排除集。

**出厂内置 22 条默认排除规则**（SSOT：`src/core/uScanPolicy.pas` 的 `DEFAULT_EXCLUDES`）：
- VCS：`.git/`, `.svn/`, `.hg/`
- 依赖树：`node_modules/`
- Python 缓存：`__pycache__/`, `.pytest_cache/`, `pytest-*/`
- 编辑器与备份：`__history/`, `__recovery/`, `.idea/`, `.vscode/`, `.claude/`
- 工作树副本：`.worktrees/`, `.claude/worktrees/`
- 构建产物与中间文件：`build/`, `bin/Win64/`, `Win64/`, `*.dcu`, `*.exe`, `*.dll`, `*.identcache`, `*.dproj.local`

**策略文件 YAML 规范**：
```yaml
use_default_excludes: true      # false 则仅用本文件列出的规则
include: []                     # glob 列表；空 = 全收
exclude: []                     # glob 列表
skip_binary: true               # 按 NUL 字节探测跳过二进制
max_file_size_bytes: 0          # 0 = 不限
follow_links: false             # 本机存在 Junction，默认不跟随
```

**自动加载发现顺位**：
1. `<exe_dir>\config\scan-policy.yaml`
2. `<exe_dir>\..\config\scan-policy.yaml`
3. `<current_work_dir>\config\scan-policy.yaml`
4. `<exe_dir>\scan-policy.yaml`
5. 若均不存在，退回使用出厂内置默认集（`<builtin defaults>`）。命令行 `--policy <file>` 显式指定时拥有最高优先权。

---

## 5. 硬约束（给同事的硬要求，影响验收）

1. **console app 无 GUI 依赖**：`DeepSync.Scan.exe` 须是 `{$APPTYPE CONSOLE}`，
   启动不能弹窗、不开托盘、不拉起 syncthing、不连网。跑完即退。
   范式参考 `DeepSync.Agent.dpr:3`（已有 console exe 先例）。

2. **stdout 必须能被外部进程捕获**：`python subprocess.run(capture_output=True)`
   要能拿到完整输出。每条输出后须 `Flush`。若 DeepSync 现有 GUI app 有吞 stdout
   的习惯（参考 BetterCiv flag#8 根因），CLI 子命令严禁继承——这是给脚本用的，
   stdout 是契约。`--output` 文件模式作为 stdout 的可靠后备。

3. **单实例 mutex 名要跟 Agent 区分**：Agent 用 `DeepSync_Agent_SingleInstance_Mutex`
   （`DeepSync.Agent.dpr:28`）。Scan.exe 若也要单实例，mutex 名必须不同
   （建议 `DeepSync_Scan_SingleInstance_Mutex`），避免与常驻 Agent 互锁。

4. **幂等可重入**：`scan-snapshot` 第二次跑只出上次之后的增量，不能重复全量。
   基线写回要原子（临时文件 → rename），免得中途崩了基线半残。

5. **task-id 与 root 绑定口径（方案乙对齐）**：
   底层 SQLite `sync_tasks` 表按 `source_path` 维护唯一约束（`idx_sync_tasks_unique_local`），即一个物理 root 目录在库中唯一绑定一行底层任务。
   - `--task-id` 在新建任务时作为逻辑标签（`name='scan::<task-id>'`）；
   - 若传入的 `--root` 已绑定任务，引擎将复用该底层任务并向 stderr 输出 `WARN reuse root already bound to task id=...`；
   - 下游消费方（如 BetterCiv 资产树的 9 个 source）按 per-source 分配不同的 root 目录，天然实现物理与基线故障隔离；但切勿对同一 root 传入不同 `--task-id` 期待建立互相独立的基线（会触发复用警告）。
   - 特别注意 `codex-skills` 源（`D:/_ProgData/Codex/skills`，authority_system="Codex skill registry"）**不在 git 下**，mtime 抖动概率高，建议该源默认 `--mode hash`。

6. **不动同步逻辑**：CLI 只做"扫描 + 出清单 + 更新快照"，不触发任何文件
   复制/传输/删除。`--no-sync` 是默认且不可关的扫描安全阀。

7. **mtime 抖动对齐（会议风险点#2）**：DeepSync 默认 mode `mtime`（size+mtime），
   asset_tree 现有 `version_or_fingerprint = fs:{size}:{mtime_ns}` 也是 mtime 基——两边
   判据一致。但 12.7 万文件分散多备份/克隆，`robocopy` 重置 mtime、`git checkout` 把
   mtime 重置为 checkout-time、`xcopy /y` 可能不改——会造成"asset_tree 显示过期、
   DeepSync 显示无变更"的静默漂移。**缓解**：PG 正式候选桶、formal_asset_candidate
   路径、晋升证据桶等关键资产优先开任务级 `--mode hash`（复用
   `sync_tasks.use_hash_comparison`）；mtime 按文件默认、hash 按任务级圈选。底层 baseline
   策略切换，资产树侧零改动。

8. **每周全量兜底（会议风险点#1）**：增量能随时回退全量，逻辑可逆，但增量错误会静默
   累积进 `current/assets.jsonl`。故 asset_tree 现有周全量 PS1 **改造为"每周全量
   + 日常增量"**而非删除全量——全量做交叉校验兜底，增量做性能。全量是 baseline，diff
   是加速器，diff 可随时重生。此约束属 asset_tree 侧（AMY 实施），但 CLI 须支持全量
   `full-snapshot` 命令以供兜底调用。

9. **基线存储隔离（`--data-dir`）**：
   - 默认 SQLite 数据库位于 `<exe_dir>\data\deepsync.db`，日志位于 `<exe_dir>\data\scan-cli.log`；
   - 生产环境中部署副本常驻运行，为防止单测、CI、沙盘验证或临时试跑修改生产基线（BCW-TD20260913-001 D5 教训），支持 `--data-dir <dir>` 参数；
   - 任何非生产调用须显式指定 `--data-dir` 将基线定向至临时沙盘目录，绝对禁止直接拿部署 exe 试跑污染生产基线。

---

## 6. 错误处理

- 基线缺失（`file_states` 无该 task 记录）→ 退出码 2 + stderr 提示先跑
  `full-snapshot`，**不静默退 0**（否则脚本会误判无变化）。
- 任务级错误（task-id 未注册、root 不存在）→ 对应退出码 3/4 + stderr 单行
  人类可读原因（机器可解析前缀如 `[ERR_TASK_NOT_FOUND]`）。
- 内部异常 → 退出码 5 + stderr 栈/消息，**禁止弹 GUI 异常框**。
- walk 中途某文件不可读 → 该行跳过 + stderr `WARN skip <path>: <reason>`，
  不整盘失败（arg tree 扫 12.7 万文件，部分不可读是常态）。

---

## 7. 验收标准

CLI 就绪后，BetterCiv 侧验收（AMY 执行）：

1. `DeepSync.Scan.exe full-snapshot --root D:/_Progs/.BetterCiv --task-id betterciv --output all.jsonl`
   → 输出行数 ≈ asset_tree 现有 current/assets.jsonl 的 betterciv source 条目数
   （4064 ± 边界）。
2. 紧接 `DeepSync.Scan.exe scan-snapshot --task-id betterciv --exit-code on-changes`
   → 退出码 0（无变化）。
3. 在该 root 下 `touch` 一个新文件再跑 scan-snapshot → 退出码 1 + 输出含该
   文件一条 added。
4. 删一个文件再跑 → 输出含该文件一条 deleted。
5. `python subprocess.run([..., "scan-snapshot", "--output", "..."], capture_output=True).stdout`
   非空且完整（验证约束#2）。
6. 跑两次 full-snapshot → 结果一致（幂等）。
7. 9 个 source 各跑 full-snapshot → 9 个 task 各自独立基线，互不影响（约束#5）。

全部通过后，asset_tree.py 加 DeepSync 分支对接（见 §8）。

---

## 8. BetterCiv 侧对接（CLI 就绪后 AMY 实施，不依赖同事）

`asset_tree.py scan` 命令加分支：
```python
if shutil.which("DeepSync.Scan.exe"):
    # 调 DeepSync scan-snapshot 拿 changes.jsonl
    # 只对变更文件跑现有 classify
    # 增量合并进 current/assets.jsonl
else:
    # 回退现有全量 os.walk（保兼容，DeepSync 不在也能跑）
```
DeepSync 不在时回退全量，保兼容、不强依赖。

---

## 9. 待决项

- [x] ~~§3 输出粒度方案~~ → expert-review 会议定稿：方案 A 变化清单（见 §3）
- [x] ~~§4.3 `status` 命令是否必要~~ → 必要，已升级为基线健康与生效策略契约审计命令
- [ ] sync_tasks 加 `task_kind` 字段是否影响 DeepSync 现有同步逻辑（同事确认）
- [ ] asset_tree 侧增量合并实现（CLI 就绪后 AMY 实施，见 §8）
- [ ] asset_tree 周全量 PS1 改造为"每周全量+日常增量"（§5 约束#8）

---

## 变更记录

| 日期 | 版本 | 改动 | 人 |
|---|---|---|---|
| 2026-07-22 | v0.1 | draft 骨架，§3 待 expert-review | Amy |
| 2026-07-22 | v1.0 | expert-review 会议定 §3 方案A；据会议风险点加 §5 约束#7/#8；renamed 回退写明；codex-skills 源特例 | Amy |
| 2026-09-13 | v1.1 | WP-20260913-001 (BCW-TD20260913-001): 解决 D1-D5 缺陷；贯通 --include/--exclude glob 过滤与目录剪枝；内置出厂默认排除规则（当次 15 条，后扩充至 22 条）；引入 scan-policy.yaml 跨工具 SSOT 契约；新增 --data-dir 存储隔离；对齐 --task-id root 唯一绑定口径；升级 status 策略回显。 | 罗辑 |
