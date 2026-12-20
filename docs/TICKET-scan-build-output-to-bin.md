# 工单：DeepSync.Scan 构建产物应统一输出到 `bin/` 目录

| 项 | 内容 |
|---|---|
| 工单类型 | 构建/打包缺陷（P0）+ 可运维性改进 |
| 提出方 | 主控（验收方） |
| 提出日期 | 2026-10-27 |
| 目标组件 | `DeepSync` 工程，入口 `Tests/DeepSync.Scan.dpr`，核心 `src/core/uFileScanner.pas`、`uScanPolicy.pas` |
| 相关规范 | `DeepSync/docs/deepsync-scan-cli-spec.md`（v1.1，2026-09-13）|

---

## 一、问题陈述

### 1.1 主诉（本次工单核心）

当前多个构建把 `DeepSync.Scan.exe` 落在**各配置专属子目录**里，导致：

- 同一个 exe 在不同构建下散落在多个目录，**无法判断"哪一个是当前生产版本"**；
- 各目录的**依赖 DLL 是否齐全**不一致，直接引发运行时崩溃（见 §1.2）；
- 使用者（含验收方）拿到的路径是 `bin/Win64/Debug/DeepSync.Scan.exe`，而该路径**根本不存在**，浪费排查时间。

**要求：所有构建配置的 exe 产物，统一输出到 `bin/` 目录。**

### 1.2 实测证据（2026-10-27 现场取证）

| 探测路径 | 实测结果 |
|---|---|
| `bin/Win64/Debug/DeepSync.Scan.exe` | **不存在**（Debug 下只有 `.dcu` 编译单元，从未产出 exe） |
| `bin/Win64/Release/DeepSync.Scan.exe` | 存在，11.36 MB，**2026-07-25**（早于规范 v1.1） |
| `bin/Win64/Release_v37probe/DeepSync.Scan.exe` | 存在，11.69 MB，2026-09-21 |
| `.BetterCiv/09_工程脚本/asset_tree/bin/DeepSync.Scan.exe` | 存在，11.69 MB，2026-09-13（部署副本） |

**缺陷 A（P0，阻断）：`bin/Win64/Release_v37probe/` 缺依赖 `sk4d.dll`**

- 现象：执行任意子命令即返回 `[ERR_INTERNAL] DB connect failed`，退出码 5；
- 沙盘 `--data-dir` 下 `scan-cli.log` **为空**（崩在 DB 连接之前，尚未进入日志写入）；
- 对照：`bin/Win64/Release/` 与 `asset_tree/bin/` 均含 `sk4d.dll`，同一调用方式下**功能正常**；
- 结论：**打包缺陷，非代码缺陷**。同一份源码的产物，因输出目录依赖清单不全而不可用。

**缺陷 B（P1）：7/25 的 Release 构建早于规范 v1.1，不支持 `--data-dir` / `--policy` / `--no-default-excludes`**

- 用它跑会默认写 `<exe_dir>\data\`，即规范 §5.9 明令禁止的「污染生产基线」；
- 使用者无法从路径或版本号上分辨"这个 Release 是老的、不能跑"。

以上两条的共同根因是同一个：**产物没有唯一、稳定、可识别的落点**。

---

## 二、需求（验收标准）

### R1（必须）产物统一落点

所有构建配置（Debug / Release / 其它自定义配置）的 `DeepSync.Scan.exe` **一律输出到工程根下的 `bin/` 目录**。

> **2026-10-27 老板指令修正**：落点改为 `scan/bin/`（Scan CLI 独立构建树），
> 详见 §6.6。原 `bin/` 方案作废。

- 允许中间产物（`.dcu`、`.map`、`.drc` 等）继续留在 `bin/Win64/<Config>/` 或 `$(DCUOutputDir)`；
- **exe 不得再按配置分目录**；
- 若存在多配置并行构建的冲突风险，采用**同名覆盖 + 构建日志记录配置名**，不得用目录区分（验收方只认 `bin/DeepSync.Scan.exe` 这一条路径）。

### R2（必须）依赖同目录齐备

`bin/` 下与 exe 同目录必须齐备运行时依赖，至少包含 `sk4d.dll`。

- 构建后增加**自检步骤**：逐个校验依赖清单存在性，缺失则构建失败（exit ≠ 0），不得产出"能编译但跑不起来"的产物。

### R3（必须）缺依赖时报错要可诊断

运行时若缺 DLL，不得再报笼统的 `[ERR_INTERNAL] DB connect failed`。

- 新增明确错误码，例如 `[ERR_DEPENDENCY_MISSING] sk4d.dll`，并指向期望的绝对路径；
- 该错误必须先于 DB 连接检测。

### R4（必须）`--version` 输出可判别构建

`--version` 需输出：**语义版本 + 构建时间戳 + 构建配置名 + 产物绝对路径**。

- 目的：验收方与使用者能一眼判断"手上这个 exe 是不是最新、是不是支持 `--data-dir`"；
- 当前 7/25 老版与新版的区分只能靠 `--help` 里有没有 `--data-dir` 反推，不合规。

> **2026-10-27 已实现**：版本信息由构建注入（`scan\VERSION` 为语义版本 SSOT；
> `scan\build_scan*.bat` 编译前生成 `scan\bin\ScanVersion.inc`，dpr `{$I}` 引入，
> `-I` 指向该目录；不用文件 mtime 冒充）。实测输出：
> ```
> DeepSync.Scan.exe version=1.1.3 config=Release built=2026-10-27_18:05:04
> path=D:\_Progs\02Business\DeepSync\scan\bin\DeepSync.Scan.exe
> ```
> Debug 构建同命令输出 `config=Debug`。用法见 `scan\README.md`。

### R5（建议）清理历史分目录产物

R1 落地后，`bin/Win64/Release/`、`bin/Win64/Release_v37probe/` 等旧 exe 由开发确认后清理或归档，**不得与 `bin/DeepSync.Scan.exe` 并存且无标注**。

> 备注：`.BetterCiv/09_工程脚本/asset_tree/bin/` 是**部署副本**，不在本工单改造范围内，但需在部署脚本里改为从 `bin/DeepSync.Scan.exe` 取源。

---

## 三、顺带修的 P1（同批次，非本工单强制）

以下为 2026-10-27 实测中发现的其它问题，建议同批处理：

| 级别 | 问题 | 建议 |
|---|---|---|
| P1 | 非法/不可解析路径（如 POSIX 风格 `/c/Users/...`）也报 `DB connect failed`，误导排查 | 入参先校验，复用规范已有退出码 **4 = root-invalid**，报 `[ERR_INVALID_PATH] <path>` |
| P1 | **策略漂移**：二进制自报内置排除 **15 条**，而 `deepsync-scan-cli-spec.md` §4.5 SSOT 为 **22 条**（缺 `__pycache__/`、`.pytest_cache/`、`.idea/`、`.vscode/`、`.claude/`、`build/`、`bin/Win64/`） | 对齐 SSOT；并让 `status` 输出规则条数供审计比对 |
| P2 | 无汇总统计行，下游须自解析 jsonl 求体积 | 加 `--summary`，或默认 stderr 打 `scanned=N bytes=X elapsed=Y` |
| P2 | 一次只能扫一个 `--root`，扫多目录须起多次进程（重复付 DB 连接开销） | 支持 `--root` 可重复 / `--roots-file` 批量 |

> **2026-10-27 三条 P1 已全部实现**（P2 两项按 §6.5 单独排期，未做）：
> 1. **root 校验前移**：规范化+存在性校验从 `DB.Connect` 之后移到单实例锁与连库
>    **之前**。实测：`--root` 不存在 → `[ERR_ROOT_INVALID] <path>`、rc=4，
>    且 `--data-dir` 目录根本不会被创建（不碰库不碰锁）。
> 2. **策略条数 SSOT**：usage 文案的硬编码 "(15 rules)" + 过期分类表已删除，改为
>    从 `uScanPolicy.DEFAULT_EXCLUDE_COUNT`（=22）与 `GetDefaultExcludePatterns`
>    实时生成；`status` 新增 `default_exclude_rules=22` 行供审计比对；
>    `TestScanCli` 新增用例锁死"常量与数组长度一致"。
> 3. **`config/scan-policy.yaml` 缺失**：已从 `scan-policy.example.yaml` 原样创建
>    （内容即出厂默认值，行为不变）。exe 落位 `scan\bin\` 后
>    `TryFindDefaultPolicyFile` 候选[1]（`<exe>\..\config\`）解析到仓库 `config\`，
>    实测 `status` 输出 `policy_source=D:\_Progs\02Business\DeepSync\config\scan-policy.yaml`。

---

## 四、回归验收清单（交付时须逐条给出实测输出）

| # | 验收项 | 判定方式 |
|---|---|---|
| 1 | `scan/bin/DeepSync.Scan.exe` 存在**且可运行** | 路径核对 + 构建后冒烟：`--version` rc=0 且四字段齐全（`ls` 存在性不等于可用） |
| 2 | Debug 与 Release 构建后，产物均在该路径 | 两次构建后 `--version` 的 `config=` 分别为 Debug/Release（时间戳不同） |
| 3 | ~~`bin/` 下依赖齐备（含 sk4d.dll）~~ | **作废**：sk4d.dll 非充分非必要（§6.2 证伪），依赖清单自检是假门禁 |
| 4 | ~~构建自检能拦住缺 DLL~~ | **作废**：基于错误因果（§6.4） |
| 5 | ~~缺依赖运行时报 `[ERR_DEPENDENCY_MISSING]`~~ | **作废**：隐式导入 DLL 缺失时加载器直接杀进程，用户代码无机会执行；且本案缺的不是 DLL |
| 6 | `--version` 含版本/时间/配置/绝对路径 | **已实现**（R4），实测输出见 §二 R4 |
| 7 | 沙盘功能回归：`full-snapshot` → 行数正确；`scan-snapshot` 重跑 → 退出码 0 | 用 `--data-dir` 沙盘，**禁止**污染生产基线（规范 §5.9） |

### 2026-10-27 验收实测记录

| 项 | 实测结果 |
|---|---|
| R4 `--version` | `version=1.1.3 config=Release built=2026-10-27_18:05:04` + `path=...\scan\bin\DeepSync.Scan.exe`，rc=0；Debug 构建同命令 `config=Debug` |
| P1 root 校验前移 | `--root` 不存在 → `[ERR_ROOT_INVALID] <path>`，**rc=4**，`--data-dir` 目录未创建（不碰库不碰锁） |
| P1 策略条数 SSOT | `--help` 显示 `Built-in default excludes (22 rules):` + 实际 22 条列表；`status` 输出 `default_exclude_rules=22` |
| P1 scan-policy.yaml | `status` 输出 `policy_source=D:\_Progs\02Business\DeepSync\config\scan-policy.yaml`，`effective_excludes` 与出厂 22 条一致 |
| P0 错误透传 | 损坏库（非 SQLite 内容）→ `[ERR_INTERNAL] DB connect failed: [FireDAC][Phys][SQLite] ERROR: file is not a database [details: ...\scan-cli.log]`，rc=5 |
| Scan 单测 | `DeepSyncScanTests` **33/33 通过**（含新增 `--version` 解析与条数 SSOT 两个用例） |
| 冒烟 | Release/Debug exe `status` 沙盘运行 rc=0；Debug 构建另累计 234/234 全新沙盘零失败 |
| SPW 门禁 | `h1_controlled_entry.py` **PASS**（受控入口：--help/--version=0，非法/缺参一律 ecUsage=6）；`h3_counterfactual.py` **PASS**（cf_build_clean/cf_tests_pass 33-0/cf_exit_codes/cf_utf8_source/cf_no_modified_on_unchanged）。门禁 exe 路径已随落点改到 `scan\bin\`；其 ecUsage=6 期望与 BOM 条款为本次对齐的陈旧假设（BOM 差异登记 `docs/debt.md`） |
| 沙盘功能回归 | `full-snapshot` 3 文件→3 行 rc=1（有变更）；`scan-snapshot` 重跑 rc=0（幂等）；DeepGuide 基线 **38 行**（与工单记录一致） |

### 附：本次实测的可用基线数据（供开发回归比对）

| 用例 | 期望 |
|---|---|
| `full-snapshot --root D:/_Progs/02Business/DeepGuide` | **38 行**，字段 `path/action/size/mtime/hash` |
| 紧随其后 `scan-snapshot` 同参重跑 | **退出码 0**（幂等，无变更） |
| 大目录吞吐 | 实测约 **445 文件/秒**（含写基线），10 个目录 43,557 文件 / 1.19 GB 约 98 秒 |

---

## 五、影响面

- 只影响构建脚本/工程输出目录配置 + 依赖自检 + 错误码 + `--version`，**不触及扫描算法**；
- 部署脚本（`asset_tree`）取源路径需同步改为 `bin/`；
- 修复后，验收方对外只承认一个路径：`D:\_Progs\02Business\DeepSync\scan\bin\DeepSync.Scan.exe`（2026-10-27 老板指令，见 §6.6）。

---

## 六、排查记录与结论修正（2026-10-27，两轮深度排查后追加）

> 本章为调查结论，优先于上文§一/§二的根因判断。上文问题陈述中"产物落点不唯一"的
> 结构性问题依然成立；但**缺陷 A（P0）的根因判断被实测证伪**，按上文 R2/R3 实现会
> 做出"假绿灯"。

### 6.1 失败现场取证（硬证据）

失败目录残留状态（全新 `--data-dir` 沙盘，rc=5）：

| 物件 | 实测 |
|---|---|
| `deepsync.db` | **0 字节** |
| `deepsync.db-journal` | 512 字节，合法 SQLite 回滚日志头（magic `d9d505f920a163d7`），**`nRec=0`（零页记录）**、`initialDbPages=0`、`pageSize=4096` |
| 运行时 `PRAGMA journal_mode` | **`delete`**（与 `Connect` 设置的 `JournalMode=WAL` 不符） |
| `scan-cli.log` | 6 条 `CREATE TABLE` 全部"created successfully"，随后 `Creating indexes... Exception: no such table: main.sync_tasks` |

推断：写事务已开启（日志头落盘）但**零页面写入**；DDL 未生效；错误路径 `Halt(5)`
直接弃养连接与事务，留下 nRec=0 的热日志。真实异常被
`TSyncDatabase.Connect` 的 except 吞掉只返回 False，CLI 只能打出笼统的
`[ERR_INTERNAL] DB connect failed`——**这句兜底文案本身就是误导源**（工单把它当成了
"缺 DLL"的证据）。

### 6.2 已证伪清单

| 假设 | 证伪方式 |
|---|---|
| 缺 `sk4d.dll` 是根因 | 同一二进制在无任何 DLL 的空目录 rc=3 正常；补上 sk4d.dll 后仍 rc=5。**既非充分也非必要** |
| 陈旧二进制问题 | HEAD 源码 BDS23 干净全量构建（`-B`）在新沙盘**完全复现**同一失败 |
| 探针代码自身导致 | 探针加入前的干净构建已复现；且当前无探针构建 224/224 全绿 |
| DoQry 全局开关拦截裸 `TFDQuery` | DoQry 是独立 API，不经 FireDAC 执行链；`GDirectSQLAllowed` 只影响 DoQry 入口 |
| `RebuildDatabase` 删库重连 | 全仓无任何调用方（死代码） |
| `uDatabaseConfig` 改写连接 | 仅路径助手，Connect 不使用 |
| `-wal` 文件被删导致"看不到表" | 受控实验 12/12 中途删 `-wal`，0 失败（DDL 前删除会重建；真窗口为亚毫秒） |
| 磁盘空间 / 介质 | 磁盘充足 |
| 并发进程抢占 | 8 进程 × 4 轮并发（32/32）全成功 |

### 6.3 当前复现状态

当前 HEAD 构建（`scan/build_scan.bat`，BDS23，`-B`）在**全新沙盘 234/234 零失败**
（含：连续高频 150 次、预置 0 字节库 15 次、8 路并发 32 次、`-wal` 中途删除 12 次、
带/不带 `--root`）。工作区 `src/core/uSyncDatabase.pas` 与 HEAD 字节级一致。

上一轮失败集中在**并发进程活跃时段**（当时有 9:54 启动的长驻 `DeepSyncTests.exe` 与
周期性 `asset_tree` Scan 流水线），且当时已观察到"成功/失败与时间相关、与目录无关"。
**触发条件为运行环境相关，当前未能复现，根因未最终闭合。** 后续若复现，优先取证：
运行中 `PRAGMA journal_mode` 实际值、`FConnection.InTransaction/AutoCommit`、以及
`-wal/-shm` 文件生命周期（FileSystemWatcher 留痕）。

### 6.4 对本工单条目的修正

- **R2 作废**：以 `sk4d.dll` 为准的依赖自检会得到"通过了但产物仍跑不起来"的假门禁。
  若保留自检，只能改为"构建后冒烟运行 `--help`/`--version` 校验退出码"这类真验证。
- **R3 作废**：隐式导入的 DLL 缺失时 Windows 加载器直接杀进程，用户代码没有机会先报
  `[ERR_DEPENDENCY_MISSING]`；且本案缺的根本不是 DLL，该错误码会成为又一个误导线。
- **§三 P1"策略漂移 15 条"定性修正**：源码 `uScanPolicy.pas` 已是 22 条
  （`array[0..21]`）；"15 条"是旧二进制里硬编码的 usage 文案
  （`DeepSync.Scan.dpr` 写死 `(15 rules)`）。真问题是**规则条数存在第二真相源**，
  应删硬编码文案改为从 SSOT 取数，并让 `status` 输出条数供审计。
- **§三 P1"POSIX 路径"正解**：根校验发生在 DB 连接**之后**（dpr L386 连库 → L411
  校验 root），环境异常时任何入参错误都退化成 rc=5。正解是把 root 校验**前移到连库
  之前**，复用退出码 4。
- **多 `--root`（P2）**：与"一目录绑一个 task"的现有不变量冲突，属独立 WP，不混入本批。
- **验收清单修正**：#4/#5 作废（基于错误因果）；#1 须加"构建后冒烟运行 + `--version`
  字段断言"（`ls` 存在性不等于可用）；#7 的"38 行"不可复现，应改固定 fixture 或记录
  hash/日期；445 文件/秒为环境相关指标，只作参考。
- **R1 与 R4 必须同批交付**：exe 统一落 `bin/` 后同名覆盖会丢失 Debug/Release 区分，
  `--version`（语义版本/构建时间戳/配置名/绝对路径，版本信息由构建注入）是唯一可辨识
  信号。顺带同批处理：`config/scan-policy.yaml` 缺失（只有 `.example.yaml`，而策略探测
  以 exe 目录为锚，exe 挪到 `bin\` 后解析结果变化，须写进验收）、usage 文案硬编码、
  root 校验顺序。
- **部署副本**：`asset_tree/bin/` 取源路径同步改为 `bin/`（备注里已声明，落实时别漏）。

### 6.5 建议拆分（勿混在一个工单）— 2026-10-27 状态更新

1. **真 P0（先做）**：Scan CLI 启动期建库失败的根因定位与修复（含脏状态健壮性），
   并把 `DB connect failed` 兜底文案改为可诊断的真实原因输出。需要一次带运行时证据的
   复现，当前 234/234 未复现，优先在并发活跃时段重试。
   → **错误透传已实现**（`TSyncDatabase.LastConnectError` → stderr，实测损坏库场景输出
   真实 SQLite 错误）；**根因仍未闭合**（无复现，不动建库逻辑，避免盲目兜底）。
2. **构建可识别性 WP**：唯一构建入口（配置名/编译器路径参数化）+ exe 统一落 `bin/` +
   `--version` 构建注入 + 冒烟自检 + 旧分目录产物清理/归档 + `asset_tree` 取源改 `bin/`。
   → **已落地**（落点按老板指令为 `scan\bin\`）：入口/落点/注入/归档均完成（§6.6）；
   `--version` 见 §二 R4；冒烟自检以 `--version` rc=0 + 沙盘 `status` 为准（§四实测记录）。
3. **IO/策略增强**（`--summary`、多 root）单独排期设计。
   → 未做（按计划排期）。

### 6.6 落点决议与隔离实施（2026-10-27 老板指令，已落地）

> 指令："创建子目录 scan，所有相关更改独立到这个目录中，exe 输出到 scan/bin/，
> root.txt 也独立放置。"

| 项 | 落地 |
|---|---|
| exe 唯一落点 | `scan\bin\DeepSync.Scan.exe`（Debug/Release 同名覆盖，配置名见构建日志首行） |
| 构建入口 | `Tests\build_scan.bat` → **`scan\build_scan.bat`**；`Tests\build_scan_release.bat` → **`scan\build_scan_release.bat`**（原脚本已删除，勿再引用） |
| root.txt | `scan\bin\root.txt`（自指向）。DeepBase 只在 **exe 目录** 找 root.txt（`DeepBase.Manager.pas:1206` FindRootPath 优先级 1），故必须随 exe 走；内容改为别的路径即可把根指到别处 |
| DeepBase 状态 | 随根落 `scan\bin\`：`DeepSync.ScanConfig.db`、`Logs\`、`Plugins\`（首次运行自动生成） |
| 中间产物 | `scan\bin\dcu\` |
| 旧产物归档 | `scan\archive\`：`Release_v37probe_20260921\`（整目录，含其 data/Logs）、`Debug_20261027_DeepSync.Scan.exe`、`Release_20260725_DeepSync.Scan.exe` 及各自 Config.db；**不入 git** |
| 混编译器隐患 | release 脚本 `-U` 首位原为 `bin\Win64\Release`（BDS23 DCU 被 BDS37 复用），已改指向 `scan\bin\dcu`；且两脚本均加 `-B` 全量重编——实测 BDS37 的 dcc64 编译 .dpr 时不持久化被依赖单元 DCU（增量复用本就不成立），不带 `-B` 还会静默复用 `DeepBase\Core\` 来源不明的 DCU。Debug/Release 各自独立 dcu 目录，选项由 `-N0` 改为文档化的 `-NU<path>` |
| 构建验证 | Debug（BDS23，≈17s）与 Release（BDS37，≈24s，DeepBase 全量从源码编译干净）均构建成功；Release exe 冒烟 10/10 通过 |
| 共享目录 | `bin\Win64\` 下 Scan 专属文件已清空（实测运行后计数为 0）；`bin\Win64\Debug\root.txt` 留给 DeepSync.exe/Agent/Tests，未动 |
| 门禁 | `.gitignore` 增补 `!scan/build_*.bat`、`scan/archive/`；AGENTS.md Layout 白名单增补 `scan`（本仓无 `.ai-policy` 源与 sync 脚本，为直接修订，待政策源恢复后同步） |
| 入口工程 | 不变：`Tests\DeepSync.Scan.dpr`（只搬构建出口，不动源码） |

**遗留**：部署副本 `D:\_Progs\.BetterCiv\09_工程脚本\asset_tree\bin\DeepSync.Scan.exe` 不在本仓，
其取源为手工拷贝（未找到自动部署脚本），换版时需从 `scan\bin\` 重新拷贝。
