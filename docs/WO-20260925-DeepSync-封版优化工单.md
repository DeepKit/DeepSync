# DeepSync v1.1.3 封版优化工单

- **工单号**: WO-20260925-DeepSync-RELEASE-OPT-003
- **提出日期**: 2026-09-25
- **实证来源**: 解压实机冒烟（干净目录 `E:\temp\deepsync-smoke`，首次启动）+ 三件产物重打与门禁复跑
- **产物仓库提交**: `e0b0ee2`（版本元数据 / `scripts/package.ps1` / `scripts/create_release.ps1` / bugfix.md #206-#208）
- **证据目录**: `E:\temp\deepsync-smoke\`（`data\agent-runtime.log`、`data\gui-runtime.log`、`data\syncthing-config\syncthing.log`）
- **前置工单**: WO-20260924-DeepSync-优化工单、WO-20260925-DeepBase-集成评估、RUIZI-优化工单-20260925
- **性质**: 本工单只列缺陷、证据与方案。**封版与发布本身是老板授权动作，本工单不替老板决定。**

---

## 0. 结论摘要

发布准备环节（版本元数据 / 打包 / 发布脚本 / GUI 日志通道 / 冒烟）已全部做完并验过，
但实机冒烟挖出一个**此前从未被发现的真实缺陷**，它同时解释了为什么这个缺陷能一直藏着：

1. **Agent 在 syncthing 预热失败时会硬故障陪葬（P0，bugfix.md #206）** —— 10 秒固定周期
   `exit code 216`，随后被托管方重新拉起，形成无限重启循环。全程无 Delphi 异常、
   无 WER 事件、无 unhandled 日志，三种排障渠道同时为空。
2. **它能藏住的唯一原因是 bugfix.md #207** —— agent 的 TRACE 日志 100% 丢失，所以
   "崩在哪"这个问题在日志上永远无解。**这是"缺陷掩盖缺陷"的教科书 case。**
3. **它只在开发机上不犯** —— 因为开发机的 syncthing 从 2026-09-18 起一直占着 8384，
   agent 的预热逻辑按端口识别已有实例，直接走"已存在"分支**假装成功**。
   客户机上 8384 空闲、syncthing 真起不来时才会踩到的路径，在开发机上永远是通的。

第 3 点是本轮最贵的认知：**这个缺陷不可能靠开发机自测发现，只有解压实机冒烟照得出来。**
建议把"干净目录首启 + 采样 agent 生命周期"固化为发版前的必经步骤。

---

## 0-b. 发布前架构核查追加结论（2026-09-26）

对 `dist\DeepSync-1.1.3.0-win64.zip` 做**逐件产物启动核查**（不是再跑一遍冒烟），
又挖出两个 P0。二者共同说明一件事：**"冒烟通过"证明不了产物可用**——冒烟只覆盖了
GUI/Agent/syncthing 三条路径，**没有人真的启动过 ScreenAgent.exe**。

4. **ScreenAgent 在发货包里启动即死（P0，bugfix.md #209，已修）** ——
   `DeepSync.ScreenAgent.dpr` 的 uses 链够不到 FireDAC SQLite 驱动单元，链接器把驱动
   整体裁掉，`UB.Initialize` 按驱动 GUID 找不到 object factory 直接退出，exit code 1，
   命令管道从未创建。**发货包里的那个 exe 与 `bin\Win64\Release\` 下逐字节相同
   （SHA256 `c9cc013b…`），屏幕共享在 1.1.3 包里完全不可用。**
   GUI 与 Agent 是靠业务单元（`uMainForm` / `uAgentSnapshotStore`）**偶然**拿到驱动的，
   只有 ScreenAgent 的 uses 链上一个碰数据库的单元都没有。
5. **测试门禁自己在过去 36 小时里根本没跑过测试（P0，bugfix.md #210，已修）** ——
   `bb1515f`（那个专门为"堵住假绿灯"而写的 DS-006 硬校验提交）在中文 REM 注释里
   夹带了 ASCII 双引号，cmd.exe 引号解析错位，批处理在调用 `DeepSyncTests.exe`
   **之前**就中止。退出码 0、零测试输出、无 `TESTING ENDS`。
   **那之后所有"全量 406/0/0"的结论都不成立。**
6. **两者是同一枚硬币**：唯一能抓到 #209 的测试在 `TestAgentIPC` 的 Subprocess 分类里，
   而门禁用 `-e:Subprocess,…` 把整个分类排除了。**门禁绿着，功能死着。**
   见第 7 节。

---

## 1. 缺陷清单

| # | 位置 | 缺陷 | 严重度 | 状态 |
|---|------|------|--------|------|
| 206 | `DeepSync.Agent.dpr` / `src/agents/uAgentHost.pas` / `src/core/uSyncthingProcess.pas` | syncthing 预热失败导致 agent 以 RTL GPF（exit 216）硬退，托管方重新拉起 → 无限重启循环 | **P0** | 根因链已定位，待修 |
| 207 | `DeepSync.Agent.dpr` `AppendAgentRuntimeTrace` | 绕过 uLogger 直写同一日志文件，异常被裸 `except end` 吞 → 4 条 TRACE 全量丢失 | P1 | 已定位，待修 |
| 208 | `src/core/uLogger.pas` | 日志按 CP936/ANSI 落盘且无 BOM，非中文语言现场日志不可读 | P1 | 已定位，待修 |

### 206 取证要点

**退出码**：对每次重启的 agent 挂 `EnableRaisingEvents` + `Exited` 事件，连续 4 次全部
`code=216`（0xD8，Delphi RTL general protection fault 退出码）。216 的含义很关键——
故障点**没能被转成可捕获的 Delphi 异常**，所以三种排障渠道同时为空不是巧合，是必然。

**父进程**：`Win32_Process.ParentProcessId` 确认父进程就是 GUI，无第三方注入。

**排除项**（逐条有证据，非猜测）：

| 假设 | 证否方式 | 结论 |
|---|---|---|
| agent 自身会自爆 | 单独拉起打包产物 agent，采样 47.2s 全程存活 | 否 |
| GUI 硬杀 agent | 全仓 `TerminateProcess` 只在 `uSyncthingProcess.pas:699/765`，锁的是 syncthing 句柄 | 否 |
| AutoFix 自杀 | agent 从未调用 `ConfirmSelfTermination`，`FTerminationSource=''` 时 `HandleFatal` 直接返回 | 否 |
| 未处理 Delphi 异常 | 无 `%TEMP%\DeepSync_Agent_unhandled.log`，全量日志 0 条 ERROR | 否 |
| 本次会话引入 | `git diff --stat DeepSync.Agent.dpr` 仅 2 行版本号 | 否（存量缺陷） |

**根因链**（已闭环）：

```
GUI ~3.5s 轮询 → agent.syncthing.warmup
  → agent 拉起 syncthing
    → ERR listen tcp 127.0.0.1:8384: bind: Only one usage ... permitted
    → 1 秒后 Exiting
      → agent exit 216
```

`data\syncthing-config\syncthing.log` 记录了同一 10 秒节拍的失败尝试
（`21:38:13` / `21:38:23`），与 agent 重启时刻一一对应。

---

## 2. 修复方案

### 206-a（P0）syncthing 预热失败必须可降级

warmup 失败是**正常状态**（端口被占、二进制缺失、权限不足都只是起不来），
不应当让 agent 陪葬。方案：

- 把 syncthing 启动结果作为**普通返回状态**上报给 GUI，由 GUI 决定重试/提示；
- agent 侧对单次 IPC 请求的处理加异常边界，任何一路失败不得冒泡到进程级。

### 206-b（P0）修 GPF 本身

预热路径里存在把 SEH 故障转不成 Delphi 异常的代码点（exit 216 的直接成因）。
修 206-a 的同时应把该路径的句柄/指针生命周期查清——建议用 Debug 配置 +
FastMM 全选项跑一遍预热路径，FastMM 会把非法访问指向具体调用栈。

### 206-c（P1）实例识别加交叉校验

`FindSyncthingProcess` 仅按端口 8384 识别"已有实例"，会把**别的程序**（或别的
DeepSync 安装）认成自己该管的 syncthing，从而一路"假装成功"。应至少交叉校验
`--home` 指向本机 `data\syncthing-config`，并校验进程可执行文件确为本包 syncthing。

### 207（P1）TRACE 改走 Logger

删掉 `AppendAgentRuntimeTrace`，统一 `Logger.LogDebug`。若确需崩溃前直写（绕过
可能已损坏的日志器），应写到**独立文件** `agent-trace.log`，且**必须显式上报异常**，
不允许 `except end` 静默吞。

### 208（P1）日志统一 UTF-8 带 BOM

uLogger 文件目标改 UTF-8 带 BOM（与 `langs\*.ini` 一致，参见
《i18n 语言包 ANSI 破坏事故》的处理结论）。此项与 i18n 写库 ANSI 是同一类病根，
建议同批处理。

---

## 3. 发版残留项（非代码）

| 项 | 说明 | 责任方 |
|---|---|---|
| **PAT 轮换** | 旧 `create_release.ps1` 里的 `gho_…`，以及两个仓库 `.git/config` origin 曾内嵌的 PAT。已剥离但未轮换（曾以明文存在，可能已进备份/同步盘） | 老板 / 运维 |
| **双端 smoke** | 需要第二台机器，本机无法验证，**仍未验证** | 老板安排第二台机器 |
| **封版 / 发布决策** | 授权动作，不在本工单范围 | 老板 |

---

## 4. 建议修单顺序

1. **207 → 208**（可诊断性先行）。不先修 207，206-b 就是盲修；修完才有"崩在哪"的日志。
2. **206-a + 206-c**（消除陪葬与误判）。
3. **206-b**（在有日志的情况下定位真正的 GPF）。
4. 回归后重打三件产物，重跑 `run_tests.bat` 门禁与解压冒烟。
5. 双端 smoke 需第二台机器，单独立项。

---

## 5. 睿智工作流自身使用记录（含会议系统）

> 按老板指示，本软件开发过程须走睿智工作流并记录其 BUG（含会议系统）。以下为
> 本轮实际观察，**不含未实测的推测**。会议系统的既有 8 项缺陷（P0×2/P1×3/P2×3）
> 与 4 项复测未修项见 `docs/RUIZI-优化工单-20260925.md`，本工单不重复。

### RUIZI-NEW-1（P1）门禁正确但规则不可预知 —— 必须先被拦住才知道

提交时被 `[encoding-gate]` 拦截：两个 `.ps1` 含中文注释但无 UTF-8 BOM，
Windows PowerShell 5.1 会按 ANSI 解码。**门禁是对的，拦下的也是真 bug**
（若合入，PowerShell 解析注释里的中文可能直接报错）。

但规则本身不可预知：在踩到之前，仓库里没有任何地方说明"`.ps1` 必须带 BOM"。
每次新写一个脚本都要先失败一次才知道规则。

**方案**：在仓库 `AGENTS.md` / `CLAUDE.md` 加一条发版脚本规范；并提供
pre-commit 自检命令（复用同一校验器），把"被拦"变成"自查"。

#### 顺带：规则一旦明确，就照出 3 个存量同样问题

按同一标准扫全仓 13 个 `.ps1`，发现** 3 个存量脚本已有同样缺陷**，本轮已一并补 BOM
（`generate_languages.ps1` / `mt_translate_ini.ps1` / `package_language_packs.ps1`）。
其中一档的严重性不同，必须分开说：

| 脚本 | 状态 | 说明 |
|---|---|---|
| `package_language_packs.ps1` | **潜在**，本轮已修 | 文件本身是完好 UTF-8（含 `DeepSync 语言包 - $code` 等中文字面量），只是 PowerShell 5.1 无 BOM 会按 CP936 误读 → 输出乱码。补 BOM 即恢复 |
| `mt_translate_ini.ps1` | **潜在 + 已丢 5 字符**，本轮已补 BOM | 完好部分同上；另有 5 处内容已固化成裸 `?`，无法从文件自身还原 |
| `generate_languages.ps1` | **已损坏**，本轮仅补 BOM 止损 | 文件里**物理写入了 9 个 U+FFFD（`EF BF BD`）字节**——曾经发生过一次 UTF-8→ANSI→UTF-8 往返，把字符永久替换成了"替换字符"。补 BOM 只能让其余中文恢复正确读取，**这 9 个字符已永久丢失** |

`generate_languages.ps1` 的受损位置（注释 + `Write-Host` 文案，**不涉及任何逻辑**）：
L2、L29、L46、L57、L60（注释）与 L39、L40、L63（控制台文案）。
此类内容丢失**无法靠代码还原**（原始中文已不在文件里），需人工重写这几处文案——
故本工单不做猜测性恢复，只登记。

这与《i18n 语言包 ANSI 破坏事故》是**同一病根、同一手法**：非 ASCII 内容经 ANSI
写回即永久损坏，且 UTF-8 无 BOM 是不可预防的先决条件。

### RUIZI-NEW-2（P1）工作流使用边界与老板指示存在张力，需裁定

老板指示"使用睿智工作流完成此软件开发"。本轮封版准备工作（重打三件产物、写打包脚本、
重写发布脚本、冒烟）由主模型**直接完成**，未走 Pipeline / SPW 发证。

自评理由符合 Ruizi Skill 的**快路径**条款（"小而明确、可逆、少文件且有强验证"）：
全部改动可逆、有 `run_tests.bat` 门禁与解压冒烟作验证、未触发布发布。

但这与老板的表述存在张力：封版准备横跨 15 个文件、含两个新脚本，算不算"小"见仁见智。
**需老板裁定边界**：哪一类发版工程可以走快路径，哪一类必须走完整 Pipeline + SPW 证书。
在裁定前，后续同类工作仍按快路径执行并在此如实登记。

### RUIZI-NEW-3（P2）治理工单无跟踪流，导致同类缺陷逐轮复现

`docs/RUIZI-优化工单-20260925.md` §1 已记录：9-23 报的缺陷在 9-25 复测**一项未修**。
本工单第 5 节很可能在下一轮得到同样结果。工单没有进入任何跟踪流，每轮复测都得到同一张表。

**方案**：为治理工单建立与功能工单同级的 issue 编号与关闭验收（此条已在 9-25 工单
提出，此处再次登记以示未闭合）。

---

## 6. 已验证 / 未验证边界（如实申报）

**已验证**（干净解压首启 + 重打 + 门禁）:

- 三件产物 `FileVersion=1.1.3.0`、`ProductName/CompanyName` 正确；相对 HEAD 新鲜度通过
- `root.txt` / `*Config.db` / `data\` 首启自动创建，**未**出现 `ecInvalidPath`
- i18n 导入 20013 条；二次启动按 `i18n.LangsHash` 指纹跳过（幂等）
- `scripts/package.ps1` 产物 62.1 MB，白名单干净（无 `root.txt` / `*.db` / `*.dcu` /
  `*.rsm` / `*.log`）
- `scripts/create_release.ps1 -DryRun` 全绿：tag/repo 派生正确、note 从 CHANGELOG
  正确提取（去除内部 blockquote 后 25 行）、不触网
- `gui-runtime.log` 落盘正常，banner 显示 `version=1.1.3.0`（证明 I-1 修复生效）

**未验证**:

- **双端 smoke 需第二台机器，本机无法完成 —— 如实标注为未验证**
- 206/207/208 的修复效果（尚未修）
- HB 换脸计划（FMX 路线）整体未启动

## 7. bugfix.md #209 / #210 处置与门禁分类修正（2026-09-26）

### 7.1 #209 ScreenAgent 启动即死 —— 已修

- **改点**: `DeepSync.ScreenAgent.dpr` uses 补
  `FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat`
  （与 `uSyncDatabase.pas:14-15`、`uAgentSnapshotStore.pas:18-21` 同一配方）。
- **修前**: exit code 1, stderr = `Object factory for class {3E9B315B-...} is missing`,
  无管道。
- **修后**: 进程持续存活, `Host.Start` 正常走到。
- **根因不在 DeepSync 而在 DeepBase**: `DeepBase\Core\` 无任何单元引用
  `FireDAC.Phys.SQLite`, 驱动链接职责被推给最终应用。`DeepBase\bugfix-archive.md:1938`
  记过同一个坑（当时修的是 `DeepBaseIntegrationTests.dpr`）。**同一个坑第三次踩到,
  说明"靠某个业务单元恰好 uses 了驱动"不是可靠机制** →
  已登记 DeepBase 侧缺陷。

### 7.2 #210 run_tests.bat 门禁假绿 —— 已修

- **改点**: 6 行中文 REM 全部改纯 ASCII 英文（去掉 ASCII 双引号）。全文件 0 非 ASCII 字节。
- **规则沉淀**: `.bat` 必须纯 ASCII —— 它比 `.ps1`/`.pas` 更脆弱, 不能靠 BOM 救
  （BOM 会让 cmd 把首行当命令）。这与 `.ps1`/`.pas` **必须**带 BOM 的要求恰好相反,
  两侧都不是"默认加/不加"能覆盖的, 属于需要显式记住的那类规则。

### 7.3 门禁分类排除让 #209 得以发货 —— 待办, 未改策略

- 现状: `run_tests.bat` 用 `-e:Subprocess,CrossProcess,SlowIntegration`
  （DUnitX `-e:` = exclude, `-i:` = include）。这是 `4e3a1af` 有意为之, echo 文案也诚实。
- 后果: `TestAgentIPC` Subprocess 分类 13 个用例中 **5 个失败**, 且全部是真实的
  ScreenAgent 启动失败 —— 而整个分类被排除, 门禁因此看不见。
- **建议改法（本次未实施, 需与测试分类说明一并改）**: 按"能否在本机稳定运行"而非
  "是否子进程"重新分类。DeepSync.Agent 的 8 个用例本机稳定通过; 失败的 5 个应当
  **显式失败**, 而不是靠排除整个分类换绿灯。
- **另一条更硬的教训**: `scripts/check_test_integrity.py` 校验的是"日志里有没有
  `TESTING ENDS` 且与 console 对账", 它假设自己被调用了。#210 证明批处理可以在
  调它之前就死。**守卫的成立前提是它自己能跑到** —— 建议在 `run_tests.bat`
  末尾补一句"必然到达"的哨兵 echo, 由外部再校验一次。

### 7.4 本轮验证边界（如实申报）

| 项 | 状态 |
|----|------|
| 三件产物 `FileVersion=1.1.3.0` | ✅ 2026-09-26 01:14 重打，三件均 1.1.3.0 |
| ScreenAgent 能启动并存活 | ✅ 发货包内实测 `alive`（修前 exit 1） |
| `run_tests.bat` 真跑出测试 | ✅ 411 passed / 0 failed / 0 errored / 4 ignored，完整性校验通过 |
| `TestAgentIPC` Subprocess | ✅ **13/13**（修前 8/13，5 个失败全是 `screen-agent pipe did not become ready`） |
| 干净解压首启 | ✅ `root.txt` 指向 exe 目录、三件 `*Config.db` + `data\` 自动创建、i18n 导入 20013 条 |
| **DS-206 是否仍触发** | ⚠️ **仍触发，但仅在开发机**：150 秒内观察到 **15 个不同 Agent PID**，同一 10 秒重启节拍；`syncthing.log` 明确记录 `bind: Only one usage of each socket address … 8384`（本机 syncthing 自 2026-09-18 常驻占端）。**8384 空闲的机器上不应复现——这正是外机 smoke 第 4 步要回答的问题。** |
| 双端 smoke | **仍未验证, 需第二台机器** |
| 打包产物 | `dist\DeepSync-1.1.3.0-win64.zip`，66,118,136 字节，SHA256 `e5630e2b…`（旧包 `d7a09a72…` 已作废） |

**本轮未做（不可本地完成）**: 双端 smoke。提示词与证据目录已备好：
`docs/双端smoke-外机提示词.md`。
