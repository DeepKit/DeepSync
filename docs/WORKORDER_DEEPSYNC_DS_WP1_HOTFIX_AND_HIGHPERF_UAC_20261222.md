# 工单：`#04 DeepSync` `DS-WP1` — `P0-07/P0-08` 止血热修、`uSyncEngine` 瘦身与高性能 UAC 极速版

> **状态**：`ISSUED`（签发给 **Line-2 二线**；**`DS-WP1A` 零 `Gate-H5` 依赖，立即开工**；`DS-WP1B` 待 `DeepBase L1-WP8` 签发 `Gate-H5` 后立即合龙） · **日期**：`2026-12-22`
> **目标仓**：`D:\_Progs\02Business\DeepSync`（`main @ 6e0c200`；严禁改动 `DeepBase`、`WiseCore :8000` 或三线仓）
> **治理模式**：`DueRun` 事后跟踪（`strict_permit=false` 默认，免人工签 `odd-permit`）；严格遵守 `.odd-baseline.json` `DEBT_LOCKED` 碰必瘦身铁律。
> **SPW H5 纪律**：严禁自主调用 `gpt-6.3-astra` / `*@hanbao-*`；常规 H5 盲审一律使用免费/套餐异族只读模型（`deepseek-v4.1-flash@code-free`、`qwen3.8-flash-next@code-free` 等）。
> **GUI 隔离铁律**：宿主机仅跑 `build_all.bat Release Win64` 与纯 `{$APPTYPE CONSOLE}` 单元测试（`DeepSyncScanMergeTests.exe`）；GUI 与服务实测一律走 `D:\_Progs\02Business\docs\bin\hvrun.cmd -Profile deepsync.gui.gate.v1 -Owner line2-deepsync`。
> **老板明确拍板**：**允许提供 `DeepSync` 高性能极速版，允许在用户显式点击启用时弹出 UAC 安装/启动 `DeepIndexSvc` 共享索引服务（冷启动默认保持免 UAC 标准便携态，且配套一键干净卸载）。**

---

## §0 Gate 0 新建文件三行声明（全部位于 `DeepSync/AGENTS.md` Layout 白名单内）

1. **`docs/WORKORDER_DEEPSYNC_DS_WP1_HOTFIX_AND_HIGHPERF_UAC_20261222.md`（本工单）**
   - 复用检查：现有最近邻为 `D:\_Progs\02Business\DeepSync\docs\README-portable.txt` 与 `D:\_Progs\02Business\DeepBase\docs\WORKORDER_DEEPBASE_L1_WP8_FS_INDEX_SERVICE_20261222.md`（已实读）。
   - 不复用理由：本文件为 `#04 DeepSync` 独立的止血热修与高性能 UAC 极速版工单，生命周期与底座工单及用户便携说明正交。
   - 落位：`docs`（`DeepSync/AGENTS.md` Layout 白名单目录）。
2. **`src/core/uSyncBaselineReconciler.pas`（`DS-WP1A` 新建，`<= 700` 行，纯数据对账核）**
   - 复用检查：现有最近邻为 [uSyncEngine.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L960-L1300) 与 [uSyncDatabase.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncDatabase.pas#L1945-L2660)（已实读）。
   - 不复用理由：`uSyncEngine.pas`（`3,078` 行）与 `uSyncDatabase.pas`（`2,886` 行）均已锁定在 `.odd-baseline.json` `DEBT_LOCKED` 中（超 2,000 行红线）；将原子 `file_states_staging` 批刷与集合差分对账拆入独立单元，可让 `uSyncEngine.pas` 实现真实非注释净减（`< 2,850` 行）并让 `DeepSyncScanMergeTests` 精准单测。
   - 落位：`src/core`（`DeepSync/AGENTS.md` Layout 白名单 `src` 目录）。
3. **`src/core/uSyncHighPerfEngine.pas`（`DS-WP1A` 建壳 / `DS-WP1B` 接入，`<= 800` 行）**
   - 复用检查：现有最近邻为 [uWindowsServiceHost.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uWindowsServiceHost.pas) 与 [scripts/install-agent-service.ps1](file:///D:/_Progs/02Business/DeepSync/scripts/install-agent-service.ps1)（已实读）。
   - 不复用理由：将 `ISyncFastIndexProvider` 能力探测、规则转换（`uFileScanner` → `DeepBase.FS.Glob`）、以及显式触发的 `ShellExecuteExW('runas', ...)` 高性能 UAC 启停控制集中封装，避免把提权与服务生命周期塞进 `uMainForm.pas`（`9,608` 行 `DEBT_LOCKED`）或 `uSyncEngine.pas`。
   - 落位：`src/core`（`DeepSync/AGENTS.md` Layout 白名单 `src` 目录）。
4. **`scripts/enable-highperf-uac.cmd` 与 `scripts/disable-highperf-uac.cmd`（`DS-WP1A` 建壳 / `DS-WP1B` 实装）**
   - 复用检查：现有最近邻为 [scripts/install-agent-service.ps1](file:///D:/_Progs/02Business/DeepSync/scripts/install-agent-service.ps1) 与 `scripts/uninstall-agent-service.ps1`（已实读）。
   - 不复用理由：面向普通用户的双击一键 UAC 启用/卸载入口，须与开发/静默部署用的 `install-agent-service.ps1` 参数接口解耦，并随便携包 `scripts\` 目录分发。
   - 落位：`scripts`（`DeepSync/AGENTS.md` Layout 白名单目录）。

---

## §1 已实证根因（不可掩盖，先止血再提速）

1. **`P0-08` 全量扫描超过 `5,000` 条即丢失前批基线（数据丢失级）**：
   - [uSyncEngine.pas:1196-1200](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1196-L1200)：每满 `FLUSH_BATCH = 5,000` 条即调 `BatchSaveFileStates(NewStates); NewStates.Clear;` 落盘并清空内存列表；
   - [uSyncEngine.pas:1245-1251](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1245-L1251)：扫描结束后执行 `if AFullSnapshot then FDatabase.DeleteFileStates(FTaskID);`，随后只把清空后的尾批 `NewStates` 写回——**凡 `>= 5,000` 文件任务，前 `5,000 * k` 条已落盘基线被当场全删**；
   - [uSyncEngine.pas:1521-1528](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1521-L1528)：`BatchSaveFileStates` 捕获异常仅 `LogWarning`，数据库写入失败仍继续执行清空/删基线。
2. **`P0-07` 增量扫描 DFS 序与 SQLite `BINARY` 序错配误删**：
   - [uSyncEngine.pas:1074-1243](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1074-L1243)：假定 `TFileScanner.EnumerateFiles` 遍历输出顺序严格等于 SQLite `ORDER BY file_path`（`BINARY`）；遇到子目录名含 `-` / `_` / 大小写 / 兄弟文件时两指针失步，导致把**仍在磁盘上的正常文件误报为 `deleted` 并删掉基线**。
3. **`P1-05` `Glob` 规则断层**：
   - `uFileScanner` 的单段忽略模式（如 `bin` / `node_modules`）匹配路径任意分段，而 `DeepBase.FS.Glob` 单段仅匹配 basename；在切换至 `DeepBase.FS.IndexClient` 前必须建立确定性规则转换器并过差分测试。

---

## §2 阶段一：`DS-WP1A` — 立即止血热修 + 瘦身 + 高性能 UAC 壳（零 `Gate-H5` 等待）

### 2.1 `src/core/uSyncBaselineReconciler.pas`（核心修复）
1. **原子 Staging 全量快照（根治 `P0-08`）**：
   - 建临时/任务级表 `file_states_staging`（主键 `(task_id, file_path)`），扫描期间每满 `5,000` 条批写入 staging 并清空 Delphi 内存缓冲（堆内存恒定 `O(1)`）；
   - **Fail-Closed**：任一批 SQLite 写入抛错、磁盘枚举中断/返回 `scPartial | scFailed | scCancelled` 或 `safe_for_reconcile = False`，立刻回滚/丢弃该 `task_id` 的 staging，**原 `file_states` 100% 完好不动**，并向上显式返回错误（严禁吞错仅 `LogWarning`）；
   - 仅当完整扫描结束且无错时，在单事务 `BEGIN IMMEDIATE ... COMMIT` 内原子清理旧 `file_states` 并从 `file_states_staging` 切换写入新 `file_states` 后清空 staging。
2. **SQLite 索引集合差分增量对账（根治 `P0-07`）**：
   - 彻底废除 `uSyncEngine.pas` 内易失步的双指针归并；增量模式同样流式写入 `file_states_staging`，随后全部由 SQLite `BINARY` 索引完成集合差分：
     - `added`：`staging LEFT JOIN file_states` 为空；
     - `modified`：匹配且 `file_size` 不同或 Unix 秒 `modified_time` 不同或（启用 hash 时）`file_hash` 不同；
     - `deleted`：`file_states LEFT JOIN file_states_staging` 为空，且**强制受 `safe_for_reconcile = True` 门控**（忽略/包含过滤规则命中的历史基线仅静默清理，不报 `deleted`）；
   - 完成回调后在单事务内把增量变更原子合入 `file_states` 并清空 staging（保持 `uSyncDatabase.pas` 零净增甚至零改动，直接使用既有连接对象执行参数化 SQL 或最小公开接口）。
3. **`uSyncEngine.pas` `DEBT_LOCKED` 瘦身**：
   - 将 `ScanOnly` 主体逻辑迁入 `uSyncBaselineReconciler.pas`，确保 `src/core/uSyncEngine.pas` 行数从 `3,078` 压至 **`< 2,850` 行**（真实非注释 `delta < 0`，删注释不凑数）。
   - 若因必要改动触及 `uSyncDatabase.pas`（`2,886`）或 `uMainForm.pas`（`9,608`），**每一份触碰的 `DEBT_LOCKED` 文件都必须净减真实非注释行（`delta < 0`）**。
4. **`Glob` 规则转换器 + 差分测试（闭合 `P1-05`）**：
   - 在 `uSyncHighPerfEngine.pas`（或 `uSyncBaselineReconciler.pas`）提供 `TranslateLegacyIgnoreToGlobs(const APatterns: TArray<string>): TArray<string>`，将 `uFileScanner` 单段模式（如 `node_modules`、`bin`、`.git`）无损等价翻译为 `DeepBase.FS.Glob` 规范模式（如 `**/node_modules`、`**/node_modules/**`、`**/bin/**`），并用固定用例集核验两侧匹配集合 100% 一致。

### 2.2 高性能 UAC 极速版壳（`Tier-0` 免 UAC 默认 + `Tier-1` 显式 UAC 启停）
- **`DeepSync.exe` 默认冷启动绝不弹 UAC**，在无服务/非 NTFS/WebDAV/S3/用户拒绝 UAC 时零报错自动运行 `Tier-0`（加固后的 `uSyncBaselineReconciler` 原子对账）。
- **显式 UAC 极速模式入口**：
  - `uSyncHighPerfEngine.pas` 定义 `ISyncFastIndexProvider`（`IsAvailable`、`ProbeVolumeCapabilities`、`StreamSeedAndDiff`）与状态枚举 `TSyncEngineMode = (semStandardTier0, semHighPerfNtfsTier1, semHighPerfUnavailable)`；
  - 实现 `RequestEnableHighPerfModeUac`：显式调用 `ShellExecuteExW`（`lpVerb = 'runas'`）启动 `scripts\enable-highperf-uac.cmd`（在 `DS-WP1A` 中可注册现有 `DeepSyncAgent` 服务并在 `DeepIndexSvc.exe` 尚未随包分发前诚实提示「已启用后台 Agent；NTFS USN 极速索引服务将于 `Gate-H5` 合龙包自动激活」）；
  - 实现 `RequestDisableHighPerfModeUac`：显式调用 `runas` 运行 `scripts\disable-highperf-uac.cmd` 干净停用并卸载后台服务，零残留。
  - 在不破坏 `DEBT_LOCKED` 规则的前提下，在 UI 状态/菜单提供清晰的模式指示（`标准扫描引擎` / `⚡ 极速 NTFS 引擎`）与一键启停按钮（如 `uMainForm.pas` 超过 9,600 行，务必同时提取极小死代码保持 `delta < 0`，或优先挂入独立窄表单/frame）。

### 2.3 `DS-WP1A` 强制验收清单
1. **`build_all.bat Release Win64`**：`0 error`，`bin\DeepSync.exe` 与 `bin\DeepSync.Agent.exe` 均编译通过。
2. **纯控制台 CLI `DeepSyncScanMergeTests.exe`（须新增以下 5 组真实 SQLite 回归）**：
   - **全量边界**：`AFullSnapshot=True` 分别建 **`4,999` / `5,000` / `5,001` / `12,005`** 个真实临时文件，断言 `GetFileStateCount(TaskID)` 严格等于 **`N`**；
   - **中途失败保护**：预置 `5,001` 条基线，注入写入错误或 `safe_for_reconcile = False`，断言旧基线 **`5,001` 条 100% 保留、零误删**；
   - **对抗路径序**：建含 `a.txt`、`a-dir\z.txt`、`a\b.txt`、`a_file.txt`、`A_Upper\x.txt`、`z-1\m.txt` 的真实目录树，增量复扫断言 **`0` 误删 / `0` 误增**，增删改混合时精确一致；
   - **规则翻译差分**：`TranslateLegacyIgnoreToGlobs` 与 `uFileScanner` 在 `node_modules`、`.git`、`*.tmp`、`sub/dir`、`bin` 样本上匹配集合 100% 一致；
   - **UAC 壳与降级路径**：无服务/拒提权时自动落回 `semStandardTier0`，不崩溃、不弹窗阻塞、不触发 `deleted`。
3. **隔离 VM 门禁**：`D:\_Progs\02Business\docs\bin\hvrun.cmd -Profile deepsync.gui.gate.v1 -Owner line2-deepsync` 全绿 `passed=True`（严禁在宿主机桌面跑 GUI `DeepSyncTests.exe`）。
4. **反屎山与异族盲审**：`odd-gate check-arch` `0` 新增告警（`uSyncEngine.pas < 2,850`），免费/套餐异族模型（`deepseek-v4.1-flash@code-free` 或 `qwen3.8-flash-next@code-free`）SPW H5 只读盲审 **`PASS`**。
5. **精确提交与镜像**：提交至 `D:\_Progs\02Business\DeepSync`（写清 `DS-WP1A` 与 Gate 0 三行声明），若存在 `E:\Backup\git-mirrors\DeepSync.git` 则同步推送，并携四件套报主控签收。

---

## §3 阶段二：`DS-WP1B` — 接通 `Gate-H5` `DeepIndexSvc` 极速 NTFS USN 服务并封版

> **触发条件**：主控完成 `DeepBase L1-WP8` 合入并签发 **`Gate-H5`** 通知后立即执行。

1. 在 `uSyncHighPerfEngine.pas` 实现基于 `DeepBase.FS.IndexClient`（`TDbFsIndexClient`）的真实 `ISyncFastIndexProvider`：
   - 首次全量走 `scan_tree` + 追赶 `changes(cursor=StartSeq)` 写入 `file_states_staging`（严格校验 `safe_for_reconcile = True`）；
   - 日常增量走 `changes(root, cursor)`，仅对返回的最小有效父目录 `reconcile_scopes[]` 局部重扫；
   - 若返回 `resync_required = True` / `root_identity_changed` / `non_utf8_unsupported`，严禁删基线，安全回退完整 `scan_tree` 或标准 staging 扫描；
   - 若返回 `ERROR_ACCESS_DENIED` / `erUntrustedServer` / `erServiceTransitioning`，**失败关闭报错，严禁静默绕过权限检查**；
   - 若返回 `erServiceNotInstalled` / `erServiceStopped`，自动以 `semStandardTier0` 无损运行并在界面提示「点击启用极速模式」。
2. 更新 `scripts/package.ps1` 白名单，随 `DeepSync-*-portable.zip` 打包 `DeepIndexSvc.exe`、`scripts\enable-highperf-uac.cmd`、`scripts\disable-highperf-uac.cmd` 与更新后的 `docs\README-portable.txt`（明确写清：默认解压即用免 UAC，需要极速亚秒级全盘同步时双击 `enable-highperf-uac.cmd` 或点软件内按钮过 UAC 即可开启，随时可卸载）。
3. 在 `deepsync.gui.gate.v1` VM 内完成实盘端到端验收：免 UAC 冷启 → 显式 UAC 安装启动 `DeepIndexSvc` → 10,000 文件初始 seed + 亚秒级增删改同步 → 停服/卸载后无缝回退标准引擎 → 异族 `@code-free` SPW H5 `PASS` → 携四件套报主控终审并同步更新 `deepkit.top/products/deepsync.html` 发行包与 SHA-256。
