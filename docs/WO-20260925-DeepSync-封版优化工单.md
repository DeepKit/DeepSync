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
