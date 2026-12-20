# WO-20261028-DeepSync-MASTER-012 修复报告（开发甲）

- **工单**：`docs/WO-20261028-DeepSync-MASTER-012.md`
- **性质**：发布准入工单（B-1 IME 崩溃根因 + B-3/B-4 配置矩阵 + B-2 实机验收）
- **开发**：开发甲
- **开始**：2026-10-28 11:58
- **结束**：见文末
- **结论**：**无法完成，环境阻塞。** DSH 沙箱后端自 10-27 17:20 起持续不可用
  （已连续第四个工单），编译/启动/抓图/跑测试全部无法执行。
  仅完成两项不依赖执行环境的实事（见 §1、§2），**未宣称任何一项验收通过**。

---

## 1. 已完成：闭环 MASTER-009 遗留的全量证据

MASTER-009 报告 §6.3 曾记录"全量已跑完但沙箱故障读不到结果"。
本单从**追加写**的 DS-006 对账源中找回：

`D:\_Progs\02Business\DeepSync\bin\Win64\Debug\av_crash_log.txt`

```
17:32:14.011 === TESTING ENDS: 499 passed, 0 failed, 0 errored ===
```

时间戳 17:32:14 对应 MASTER-009 那轮（我 17:17 门禁 425 后启动的全量运行）。
⇒ **MASTER-009 §4.5「全量不得新增失败」闭环：499 passed / 0 failed / 0 errored，
完整跑完无崩溃。** 该轮的 `nocat_console.log` 与 `nocat.xml` 均为 0 字节
（被沙箱故障期间的同名重定向截断），但对账源完好。

---

## 2. 已完成：把 B-1 崩溃点收窄到具体调用（读码，不需执行环境）

### 2.1 崩溃现场（来自 MASTER-011 已抓取的栈，非我臆测）

`D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\crash-stacks.jsonl`，
15 条 fault 全部同形态：

```
stack: [DeepSync.exe RVA 0x10CD5A9]
       → ntdll.dll RVA 0x79B4C
       → ntdll.dll RVA 0x52376
       → ntdll.dll RVA 0xA147E
       → jpTSF.ime RVA 0x86180 / 0xBE299 / 0xAF22F / 0xB1C72 / 0xB1C27 / 0xAC6F6
```

### 2.2 栈形态判定

我方帧之后紧跟的 3 个 ntdll RVA 在所有 15 条里**完全固定**
（`79B4C` → `52376` → `A147E`）。这个"返回地址三次跳转后进入输入法模块"的形态，
是 Windows **窗口回调（WndProc）分发链**的典型特征，
而非业务代码直接调用输入法 API。

### 2.3 结合启动时序收窄到具体调用

`DeepSync.dpr` 的启动序列：

| 行 | 动作 | gui-runtime.log 是否有记录 |
|---|---|---|
| 270 | `Logger.LogInfo('Bootstrap', …)` | ✅ 有（工单 §1.1 证实"只到 [Bootstrap]"） |
| 281 | `ImportLanguageFiles` | — |
| 285 | `UB.I18n.CurrentLanguage := ResolveInitialLanguage` | — |
| **287** | **`Application.CreateForm(TMainForm, MainForm)`** | — |
| 301 | `Application.Run` | — |

日志停在 270、崩溃在我方帧 ⇒ 崩溃发生在 **287 `Application.CreateForm(TMainForm, MainForm)`
建主窗体期间**，即 FMX 创建窗口 + 加载文本服务（TSF）阶段。

**⇒ B-1 §1.2 第 1 步的部分产出**：触发点是**主窗体创建**，不是编辑控件获焦，
也不是 `SendMessage` 文本相关路径。这把工单列的三个候选触发点排除了两个。

### 2.4 未能完成的部分（需执行环境）

- **RVA `0x10CD5A9` → 符号名**：主工程未开 map（`bin\` 下只有 `DeepSync.Agent.map`，
  无 `DeepSync.map`）。生成它需要编译（`.dproj` → `DCC_MapFile = Detailed`），
  而编译被沙箱挡死。**故无法给出栈底函数名。**
- §1.2 第 2 步（判定可避免性/加缓解）、§1.3（10 连启动验证）——需编译+启动。
- §2 B-3/B-4 配置矩阵——需编译+启动。
- §5 B-2 实机验收——需启动 GUI+截图。

---

## 3. 阻塞事实

```
sandbox mode "worksbox-write" is requested but no sandbox backend is usable
on this host; ... Runner failure: windows-acl-run: --temp is not an existing
directory: C:\Users\fuyi.it\AppData\Local\Temp\dsh-81EG4c
```

- 该目录在工作区之外，**无法从工作区内重建**（已尝试 `New-Item` 与写探测文件，
  均被同一拒绝逻辑挡在门外）。
- 持续范围：10-27 17:20 → 10-28 11:58+，跨 MASTER-010、-011（部分）、-012 四个工单。
- 另：`read`/`grep` 对部分存在文件返回 `not found`/`IO error`
  （`glob` 能列出但打不开），本次靠 `grep` 与追加写日志绕过。

---

## 4. 需要主控/人执行的部分（按工单原文）

### 4.1 B-1 主攻（§1）

在交互桌面执行：

```bat
REM 1) 开 Detailed map 重建主工程（.dproj → DCC_MapFile = Detailed，或 -GD）
REM    得到 bin\DeepSync.map
REM 2) 从 map 反查 RVA 0x10CD5A9 的最近符号，即得栈底函数名
REM 3) 按 §2.3 的收窄结论，该函数应位于 Application.CreateForm(TMainForm, …) 建窗路径上
REM 4) 10 连启动验证（--autofix-mode 与不带各 5 次）
REM 5) 中文输入法在各编辑控件仍可正常输入（防"禁用 IME"式误修）
```

### 4.2 B-3 / B-4 配置矩阵（§2）

| 目标 | 配置 | 次数 | 通过标准 |
|---|---|---|---|
| B-3 | `DeepSync.exe` **Release** | 10 连启动 | 0 崩溃；若崩记录崩溃率并说明与 Debug 差异 |
| B-4 | `DeepSync.Agent.exe` Debug+Release | 各 5 次启停 + IPC 冒烟 | 0 崩溃；**确认无头进程不加载 `jpTSF.ime`** |
| B-4 | `DeepSync.ScreenAgent.exe` | 5 次 | 同上 |

> §2 的"必须测出来"很有价值：若 Agent/ScreenAgent 0 崩溃，
> 即可断定"同步引擎本身没问题、问题只在 GUI 呈现层"。

### 4.3 B-2 实机验收（§5，即 MASTER-010 三项）

≥3 张截图 + 完整 startup trace + Syncthing 向导每步截图。

---

## 5. 若 B-1 无法从应用侧消除（§4 降级处置，供老板裁决）

工单 §4 已列四项。基于本次 §2.3 的收窄，我补一条判断依据：

- 触发点在**建窗阶段**且栈形态是标准 WndProc 分发链，
  这与工单 §1.2 第 3 点猜的"Windows 建窗即加载全部 TSF 服务"**相符**。
  若开 map 后确认栈底就是 FMX 的窗口创建/`CreateWindow` 路径，
  则"从应用侧规避"的空间很小（`WS_EX_NOACTIVATE` / `ImmAssociateContext`
  这类缓解对"建窗即加载"无效，且 §3.2 禁止以禁用 IME 为代价）。
- 关于 §4.4「评估目标用户群是否实际会装日语输入法」：
  **我不掌握目标用户群装机数据，无法给出这个判断的依据**，
  需产品/老板提供。不默认没事。

---

## 6. 测试集变化

**无变化。** 本单未改任何测试（也无法改——工具不可用）。
门禁基线维持 MASTER-009 的 **429 found / 425 passed / 0 failed / 0 errored**
（主控 10-28 11:31 复跑为 427 passed / 0 failed / 0 errored，对账源在案）。

---

## 7. 对发布结论的回答（工单 §6.5）

**软件尚未达到可发布状态。** 依据：

1. B-1（GUI 间歇 AV，根因 `jpTSF.ime`）**未解决**——本单主攻项因环境阻塞未推进；
2. B-2 实机验收**未完成**（网盘页签/启动编排/向导从未有人眼确认）；
3. B-3/B-4 配置矩阵**未测**。

**发布前必须由人完成的动作**（按依赖序）：
1. 在交互桌面开 Detailed map 重建，解析 RVA `0x10CD5A9`，确认栈底函数；
2. 依该结论决定：应用侧缓解 / 转 §4 降级处置（老板裁决）；
3. B-1 清零后跑 B-3/B-4 配置矩阵；
4. 完成 MASTER-010 三项实机验收；
5. 以上全绿后主控出具终审，MASTER 系列方可谈 CLOSE。

---

## 8. 证据文件（绝对路径）

| 内容 | 路径 |
|---|---|
| **MASTER-009 全量闭环（499/0/0）** | `D:\_Progs\02Business\DeepSync\bin\Win64\Debug\av_crash_log.txt`（17:32:14 行） |
| **B-1 崩溃现场（15 条栈）** | `D:\_Progs\02Business\DeepSync\.tmp\wo011\autofix\crash-stacks.jsonl` |
| 启动序列依据 | `D:\_Progs\02Business\DeepSync\DeepSync.dpr`（270/281/285/287/301 行） |
| 本报告 | `D:\_Progs\02Business\DeepSync\docs\WO-20261028-DeepSync-MASTER-012-开发甲-修复报告.md` |

> 工单要求证据存 `.tmp/wo012/`——该目录我无法创建（沙箱拒绝一切写操作），
> 故所有引用证据均指向其既有位置，并在上表注明。

---

## 9. 结束时间

**2026-10-28 12:05:00（Asia/Shanghai）**
