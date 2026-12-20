# WO-20261125-DeepSync-V2-002｜真 P0 安全与崩溃止血 + 门禁解盲

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261125-DeepSync-V2-002` |
| **提出日期** | 2026-11-25（Asia/Shanghai） |
| **派单对象** | 开发甲（其他 AI 执行开发） |
| **主控 / 审核人** | 主控审阅 AI（逐项复核安全单测与原始证据） |
| **前置依赖** | **`WO-20261125-DeepSync-V2-001` 经主控审核通过** |
| **目标** | 彻底根治留存主干中的 6 项真 P0 安全/崩溃/死锁/假绿问题：Named Pipe NULL DACL、IPC 与快照 DB 明文凭据、假 DPAPI 与密钥同库、`uAgentHost.Destroy` 析构 UAF、Headless Agent 弹模态窗死锁、全局 Mutex 假阴性与 IPC 门禁失明 |
| **遵循规范** | `AGENTS.md`（Gate 0、G1–G5）、`delphi程序开发约定指南.md`（v3.2 §3.1/§5/§13/§16.7/§18）、`DeepBase\docs\00.quickstart.AI集成总览-ai-one-file.md` |

---

## 1. 实施任务清单（严格遵守 TDD：先写复现/断言测试，再修实现）

### R1｜封堵 Named Pipe NULL DACL 提权/窃密漏洞（P0）
- **问题位置**：`src\core\uNamedPipeJsonTransport.pas:206-222` 使用 `SetSecurityDescriptorDacl(@SecurityDescriptor, True, nil, False)`（NULL DACL = `Everyone` 完全控制）。
- **修复要求**：
  - 构造显式 ACL（`EXPLICIT_ACCESS` / `SetEntriesInAcl` 或 SDDL `ConvertStringSecurityDescriptorToSecurityDescriptorW`）：**仅授权当前进程用户 SID**（必要时加 `SY` / `BA` 以兼容未来 Windows 服务模式）拥有管道读写权限，拒绝其他本机低权用户；
  - 彻底移除 NULL DACL 写法；安全描述符构造失败必须 fail-closed 抛异常并记录错误日志，严禁静默退回 `nil` 或 NULL DACL。
- **验收测试**：单测验证 `CreateNamedPipe` 所附安全描述符 `DaclPresent=True` 且 `pDacl <> nil`（非 NULL DACL），且当前用户客户端正常通信；记录验证输出。

### R2｜IPC 与 `agent_snapshot.db` 凭据零明文 + 统一迁至 `DeepBase.Security`（P0）
- **问题位置**：
  - `src\agents\uAgentHost.pas:833-847, 969, 1271-1280`：`BuildTaskItem` 明文回传并向 `agent_snapshot.db` 写入 `s3SecretKey` 等凭据；
  - `src\core\uTaskManager.pas:513-525, 2916`：`EncryptCredential` 异常时静默回落明文且仍置 `credentialsEncrypted := True`；
  - `src\core\uS3Client.pas:345-355`：将 AES 密钥 `S3.EncryptionKey` 与密文存入同一配置 DB；
  - `src\core\uCloudStorageFactory.pas:40`：`CreateMinIO` 默认 `AUseSSL = False`。
- **修复要求**：
  1. `uAgentHost.BuildTaskItem` 剥离全部敏感密钥字段（`s3SecretKey` 等），对 IPC 列表与 `agent_snapshot.db` 快照只输出脱敏标记（如 `hasSecretKey: Boolean`），前端编辑仅在用户重新输入时覆盖提交；
  2. 废弃自定义 `EncryptCredential` / `S3.EncryptionKey` 明文回落逻辑，统一复用 **`DeepBase.Security.SaveSecret` / `LoadSecret`**（Windows DPAPI，严格遵守指南 §5 SEC001 与 `00.quickstart` §2.2）；DPAPI 失败必须 fail-closed 报错并中止保存，严禁静默落盘明文或伪造 `credentialsEncrypted := True`；
  3. 对历史存量旧配置做一次性兼容迁移（读取旧密文后迁移至 `DeepBase.Security` 并清除旧库密钥项）；
  4. `CreateMinIO` 默认 `AUseSSL := True`（如内网显式选 HTTP 须由用户勾选确认）。
- **验收测试**：创建含 S3 凭据的任务并触发快照写入后，用 SQLite 查询 `agent_snapshot.db` 与 IPC `agent.task.list-cloud` 返回 JSON，**断言明文 `SecretKey` 出现次数 = 0**；模拟加密失败断言拒绝保存而非写明文。

### R3｜根治 `TAgentHost.Destroy` 关闭期 UAF（原 S4，P0）
- **问题位置**：`src\agents\uAgentHost.pas:162-199, 313-348`（`Waited=False` 时释放 `FSnapshotWakeEvent` 并执行 `inherited; Exit`，直接释放 `Self` 而超时未退出的 `WarmupWorker` 仍在访问 `Self` 字段与 `FTaskManager`；而 `uSyncthingAPI.pas:483` HTTP 超时为 30s > 10s 等待窗）。
- **修复要求**：
  - 优先复用 **`DeepBase.ManagedWorker.TManagedWorker`**（Gate 0 复用优先）管理 warmup 异步任务与协作取消；
  - 在 `TAgentHost.Destroy` 中，先触发取消信号并安全中止进行中的 Syncthing HTTP 暖机（或缩短暖机阶段超时 + 共享引用计数状态块），**绝不允许在仍捕获 `Self` 的后台线程存活时执行 `inherited Destroy`**，且不得跳过锁/列表清理造成泄漏。
- **验收测试**：新增专项测试模拟暖机阻塞与立即关闭，连续构造/销毁 `TAgentHost` 50 次（含阻塞超时场景），零 AV/UAF、零未捕获异常。

### R4｜解除 Headless Agent 弹模态窗死锁（P0）
- **问题位置**：`src\core\uTaskManager.pas:310, 4905, 4928-4932`——Core 层反向 `uses uConflictResolveForm`，在控制台无窗口进程 `DeepSync.Agent.exe` 中遇 `ccsManual` 冲突调用 `TThread.Synchronize(ShowConflictResolveDialog)` 致整个 Agent 永久挂死。
- **修复要求**：
  - 彻底移除 `uTaskManager.pas` 对 `uConflictResolveForm`（及任何 `FMX.*` 窗体）的 `uses` 依赖（遵守指南 §18 分层铁律）；
  - Agent 遇 `ccsManual` 冲突时，将冲突记录写入待处理冲突队列/状态快照并上报事件，跳过或暂停当前冲突项，交由 UI 进程异步展示 `uConflictResolveForm` 并将用户决策经 IPC 回传执行。
- **验收测试**：单测在无 GUI 环境下触发 `ccsManual` 冲突，断言不会阻塞/死锁且正确产出待决冲突事件；静态检查 `src\core\` 与 `src\agents\` 对 `src\forms\` 零引用。

### R5｜扩展既有 `uPathSecurity.pas` 补齐写入边界（遵守 Gate 0，不新建 `TSafePath`）
- **复用落位**：直接在既有 `src\core\uPathSecurity.pas`（206 行）扩展 `class function ResolveFileName(const ARootDir, AExternalName: string; out ASafePath: string): Boolean;`。
- **校验要求（fail-closed）**：
  1. `ARootDir` 为空或规范化失败 → 返回 `False`；
  2. 仅取 `ExtractFileName(AExternalName)` 并拒绝路径分隔符、`..`、控制字符、NTFS ADS `:`、`*`、`?` 及 Windows 保留设备名（`CON`/`PRN`/`AUX`/`NUL`/`COM1..9`/`LPT1..9`，含带扩展名变体如 `NUL.txt`）；
  3. 拼接后强制经 `IsPathWithinRoot` 校验，且逐级检查父目录是否存在符号链接/重解析点。
- **验收测试**：补齐 `Tests\TestPathSecurity.pas`（或在既有核心测试中补足，按 Gate 0 说明落位），覆盖 `..\evil.dll`、`a.txt:ads`、`CON.log`、空 Root、正常中文文件名全部用例。

### R6｜全局 Mutex 按数据目录隔离 + 控制台驱动固化 + IPC 门禁解盲（P0）
- **Mutex 隔离**：修复 `DeepSync.Agent.dpr:30` 硬编码全局 `DeepSync_Agent_SingleInstance_Mutex`（`docs/debt.md` A 项 4 条 IPC 失败根因），改为基于标准化数据根目录路径 SHA-256 前 16 位派生名称 `DeepSync_Agent_Mutex_<Hash>`（同步检查 `uAgentSupervisor.pas` 与 `Tests\TestAgentIPC.pas:257` 补充子进程提前退出检测）。
- **`.dpr` 启动顺序合规**：核对 `DeepSync.Agent.dpr` 将 `DeepBase.AutoFix` 置 `uses` 首位，并显式列出 `FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef, FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat` 5 单元防链接器剥离（遵守指南 §3.1）。
- **门禁解盲**：更新 `run_tests.bat`（保持纯 ASCII 无 BOM），拆为 `Fast` + `AgentIPC` 两段执行，**恢复 `TestAgentIPC` 全量用例为必跑门禁**（移除盲目跳过 `Subprocess` 导致 IPC 假绿的问题）；按指南 §2.2 核验 DUnitX XML + 完成哨兵。

---

## 2. 硬约束

1. **禁止自制密码学**：严禁新增手写 XOR/自定义 AES 封装，凭据一律 `DeepBase.Security.SaveSecret/LoadSecret`。
2. **Gate 0 准入**：如新增任何 `.pas` 文件（如独立测试单元），必须在完工报告开头写明 Gate 0 三行准入。
3. **编码与类型安全**：遵循指南 v3.2 §12（TYPE001–TYPE007）、§14（`.pas/.dpr/.ps1` UTF-8 BOM；`.bat` 纯 ASCII 无 BOM）。
4. **原始证据归档**：所有 build、Fast 测试、AgentIPC 测试与安全验证的完整原始输出存档于 `.tmp/wo-v2-002/`。

---

## 3. 验收标准（主控逐条审核）

- [ ] `build_all.bat Release Win64` 0 Error / 0 新增 Warning / 0 W1057-W1058（存档 `.tmp/wo-v2-002/build_release.log`）。
- [ ] `run_tests.bat`（含 Fast 与 `TestAgentIPC` 全量）0 Failed / 0 Errored（存档 `.tmp/wo-v2-002/test_fast.log` 与 `test_ipc.log`）。
- [ ] 安全专项验证通过并存证：Named Pipe 非 NULL DACL、`agent_snapshot.db` 与 IPC 零明文密钥、`DeepBase.Security` 失败 fail-closed、`uPathSecurity.ResolveFileName` 边界测试全绿。
- [ ] `TAgentHost` 50 次关闭压测零 AV/UAF；`src\core\` 与 `src\agents\` 对 `src\forms\` 零反向引用。
- [ ] 同步更新 `docs/debt.md`，关闭已解决的 A 项（Agent IPC 全局 Mutex 失败）。

---

## 4. 交付物

- 完工报告：`docs/WO-20261125-DeepSync-V2-002-开发甲-完工报告.md`
- 证据目录：`.tmp/wo-v2-002/`
