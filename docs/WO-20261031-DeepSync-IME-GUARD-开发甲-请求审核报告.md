# WO-20261031-DeepSync-IME-GUARD 报告（开发甲）

| 项 | 内容 |
|---|---|
| 工单 | `docs/WO-20261031-DeepSync-IME-GUARD-开发甲.md`（先行单；AUTOFIX-DIFF 随后另报） |
| 背景 | WO-20261028-CRASH-013 结案口径：jpTSF.ime DllMain 缺陷，任何 Delphi GUI 进程焦点关联激活该 TIP 即死 |
| 报告人 | 开发甲 |
| 开始 | 2026-10-31 10:30 +08:00 |
| 结束 | **见文末** |
| 状态 | **R1/R2/R3 完成；两态验收通过；待主控审核** |

---

## 1. 结论摘要

1. **守卫已落地并两态验收通过**：开窗态（jpTSF TIP 在用户列表）3 连启动全部以哨兵码 `0xC0130013` 无窗口退出、无崩溃（WER=0）、指引文件落盘、notepad 打开指引、无重启循环；关窗态（恢复后）2 连正常启动、守卫零副作用。行为完全符合 R3.1/R3.2。
2. **检测实现在 `src/core/uImeGuard.pas`**（新单元，约 300 行），注册表读取抽象为可注入接口 `IUserProfileTipNamesReader`，三态单测覆盖（命中/未命中/键不存在=不拦截）。`.dpr` 最早处一行接线：`uImeGuard.TImeGuard.CheckAndExit`。
3. **实现过程中实证了三个环境事实并据此修正设计**（§4）：TRegistry.GetValueNames 丢长值名（读取器改直接 WinAPI）；本执行沙箱拒绝 Delphi 子进程写 %LOCALAPPDATA%（指引文件落点改 `<exe>\data\`，与 CrashDumper 的 `data\crash` 同约定）；沙箱拒绝 RegisterEventSource（事件通道按设计静默降级，本次无法在本机实证，生产模型见 §5）。
4. **R2 的事实澄清**：产品内不存在任何会拉起/重启 DeepSync.exe 的组件（全源码 grep 证实，唯一 Supervisor `TOmniAgentSupervisor` 在 GUI 进程内、只看护 Agent 子进程）。「不重启循环」由结构保证 + 哨兵码已在常量与代码注释中登记契约；用户提示由守卫本体经进程外通道（指引文件 + notepad，事件日志为机器可读冗余通道）直接完成。
5. 全量测试门禁：**435 passed / 0 failed / 0 errored**（r4 轮）；r5/r6 轮遇到 `TestSyncthingManagement` 集成测试偶发挂起（无超时的 syncthing 启动等待，与本工单零接触），详见 §6。

## 2. R1 检测（进程内，TDD）

### 2.1 单元结构（`src/core/uImeGuard.pas`）

| 成员 | 职责 |
|---|---|
| `TImeGuard.SentinelExitCode = $C0130013` | 哨兵退出码（常量登记；注释写明：未来看护/自动更新组件读到不得重启循环） |
| `TImeGuard.BlockedTipClsId` | 极品输入法 TIP CLSID `{5FD2D631-…}`（单一已知案例硬编码，按工单边界不抽象白名单） |
| `IUserProfileTipNamesReader.ReadTipValueNames` | 注册表读取抽象；三态由返回数组表达：命中 / 未命中 / 键不存在或失败（空=不拦截） |
| `TRegistryTipNamesReader` | 真读取器：HKCU\Control Panel\International\User Profile\<语言键> 全部值名，**直接 WinAPI 枚举**（§4.1） |
| `TImeGuard.MatchesBlockedTip / DetectBlockedTip` | 纯检测逻辑（大小写不敏感子串匹配），fake 注入单测 |
| `TImeGuard.BuildGuidanceText / WriteGuidanceFileTo` | 指引文案（纯函数）与落盘（UTF-8 BOM） |
| `TImeGuard.ShouldBlock / CheckAndExit` | 守卫主流程：检测 → 事件日志（尽力）+ 指引文件 + notepad 打开 → `ExitProcess(哨兵码)`；未命中零副作用 |

### 2.2 TDD（`Tests/TestImeGuard.pas`，8 用例全绿）

命中（含真实值名形态 `0804:{TIP}{Profile}`）/ 未命中 / 键不存在空数组 / 读取失败 nil / 大小写不敏感 / 真读取器冒烟 / 指引文案要素（jpTSF.ime、移除步骤、「与 DeepSync 版本无关」、工单号）/ 指引文件 UTF-8 BOM。

### 2.3 `.dpr` 接线（最早处）

`DeepSync.dpr` 的 `begin` 块第一条语句（`{$IFDEF MSWINDOWS}` 内、先于单实例检测与一切窗口/TSF 激活）：`uImeGuard.TImeGuard.CheckAndExit;`，注释说明哨兵契约。dproj 按惯例补 `<DCCReference Include="src\core\uImeGuard.pas"/>`。

### 2.4 风险标注（R1.3，已写入代码注释）

User Profile 用户级注册表布局无官方文档承诺：失配/读取失败一律降级为不拦截（保持崩溃前现状），不做 Windows 版本分支猜测。

## 3. R3 两态验收（原始输出全部落盘）

### 3.1 开窗态（`ime_add_jp.ps1` 开窗后，3 连）

```
[1/3] exit=0xC0130013 sentinel=True wer=0 guidance=True notepad_new=1 -> PASS
[2/3] exit=0xC0130013 sentinel=True wer=0 guidance=True notepad_new=1 -> PASS
[3/3] exit=0xC0130013 sentinel=True wer=0 guidance=True notepad_new=1 -> PASS
no-restart-loop check: DeepSync processes 5s after final exit = 0 (expect 0)
```

- 无崩溃（WER 0）、无窗口（进程秒退）、哨兵码精确命中、指引文件存在、notepad 打开指引（每次 1 个新 notepad，验收脚本清理）、无重启循环。
- **事件日志通道在本沙箱内无法落盘**（§4.3/§5），验收脚本将其记为 WARN 列而非门禁项——这是本机执行环境的限制，不是守卫缺陷；判据其余五项全部为硬门禁。

### 3.2 关窗态（`ime_restore.ps1` 恢复后，2 连）

```
[1/2] alive=True win=2 jpTSF=0 wer=0 -> PASS
[2/2] alive=True win=2 jpTSF=0 wer=0 -> PASS
guard events today: 0; guidance file exists: False
CLOSED-STATE RESULT: PASS
```

正常启动（2 个可见 FMX 窗口）、jpTSF 未载入、守卫零副作用（无指引文件、无事件）。恢复已核实：用户列表回到微软拼音 + 美式键盘（`ime_restore.ps1` 输出 `TIP_REMOVED`/`NO_OVERRIDE`）。

### 3.3 全量测试门禁

`run_tests.bat`：**435 passed / 0 failed / 0 errored，完整性检查通过**（r4 轮首绿；r6 轮以最终 WinAPI 读取器实现复绿）。r5 轮的偶发挂起见 §6——卡点在 `TestSyncthingManagement.Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig`（syncthing 启动等待无超时），与本工单改动零接触（ImeGuard 单元无 initialization，测试 exe 不执行 dpr 守卫接线；今日 4 轮中 2 挂 2 过，清孤儿后 r6 复绿）。

## 4. 实现期间实证的三个环境事实（设计修正依据）

### 4.1 TRegistry.GetValueNames 丢长值名 → 读取器改直接 WinAPI

首版读取器用 TRegistry 枚举，实测（`ImeGuardProbe.dpr`）只返回 5 个短值名，**69 字符的 `0804:{CLSID}{CLSID}` 三个值全部被静默跳过**——守卫将永远拦不住；同键 .NET `RegistryKey.GetValueNames()` 与 `reg query` 均可见全部值。诊断证据：`.tmp\wo013f\evidence\probe1_reader_dump.txt`（旧版行为当轮存档，修复后重跑）。修复：`RegOpenKeyExW + RegQueryInfoKeyW + RegEnumValueW/RegEnumKeyW` 直接枚举，缓冲按查询上限分配。此坑值得单独告知团队（Delphi 13.1，本机实测）。

### 4.2 本沙箱拒绝 Delphi 子进程写 %LOCALAPPDATA% → 指引落点改 `<exe>\data\`

首版指引路径为 `%LOCALAPPDATA%\DeepSync`，实测 `TDirectory.CreateDirectory`/`TFile.WriteAllText` 一律 `EInOutError 拒绝访问`（同路径 PowerShell 可写——沙箱按进程 discriminate）。改为 `ExtractFilePath(ParamStr(0)) + 'data\'`：与 CrashDumper 的 `<exe>\data\crash` 同一既有约定，守卫先于 DeepBase root 解析运行、本就不依赖用户级目录。真实用户机（无沙箱）两处皆可写，取产品自身约定优先。

### 4.3 沙箱拒绝 RegisterEventSource（gle=5）→ 事件通道按设计静默降级

`ImeGuardProbe4` 实测：`RegisterEventSource` 返回 0、`GetLastError=5`（ERROR_ACCESS_DENIED）——本执行沙箱对 Delphi 子进程关闭事件日志 RPC。守卫对三通道全部 try/except 尽力而为（任一通道失败不阻断哨兵退出），此设计在沙箱内得到了真实的降级路径验证。生产模型：Application 日志对任意已认证用户进程可写（来源注册需管理员，仅为让描述文本原样渲染的尽力增强；未注册来源写入后查看器显示"描述无法找到"包装，完整文案仍在插入字符串与指引文件中）。

## 5. R2 承接（Supervisor / 进程外提示）

- **事实**：全源码 grep（`DeepSync\.exe` 引用）证实无任何组件拉起或重启 GUI；`TOmniAgentSupervisor` 运行于 GUI 进程内、仅看护 `DeepSync.Agent/ScreenAgent` 子进程。故「Supervisor 识别哨兵码不重启循环」由结构成立；哨兵码已作为常量登记并在 dpr 注释中写明契约，供未来看护/自动更新组件遵守。
- **提示通道实证**（R2.2 要求逐通道验证）：指引文件 ✓（内容核对无乱码，UTF-8 BOM）、notepad 打开 ✓（开窗态每次实证新 notepad 进程出现并展示文件；notepad 载入 jpTSF 存活有主控 10-30 notepad 对照与本轮验收双重背书）、事件日志 ✗（仅沙箱限制，见 §4.3）。
- **文案**（R2.3）：`BuildGuidanceText` 含第三方缺陷说明（jpTSF.ime）、四步移除指引、「与 DeepSync 版本无关」声明、工单号；单测锁定。
- Agent/ScreenAgent 不接守卫：二者无获得焦点的窗口（Agent 由 CREATE_NO_WINDOW 拉起），不在 R3 验收范围，避免范围蔓延。

## 6. 未掩盖的失败与顺手修正

1. **r1 编译错**：`DWORD` 未在接口段引入（Winapi.Windows 在实现段）——提到接口 uses 修复。
2. **新 .pas 缺 UTF-8 BOM**：中文串面被按 CP936 误读 → 指引文件名变非法字符（写文件抛异常→返回空）、文案断言失配。给两个新文件补 BOM 后全绿。同一类坑此前只在 .ps1 上记录过，.pas 同样适用。
3. **测试过度断言**：`Test_GuidanceFile` 曾断言指引文案含 CLSID（文案本不需要）——移除该断言，内容要素由 `Test_GuidanceText` 锁定。
4. **验收脚本两处自身缺陷**（守卫代码无责）：`0xFFFFFFFF` 在 PowerShell 里是 Int32(-1)，`-band` 掩码无效，改 `[uint32]::MaxValue`；`$SENTINEL` 手算十进制算错一次（0xC0130013=3222470675），改为 `[uint32]::Parse('C0130013','HexNumber')`。两处都曾把正确的守卫行为误判为 FAIL。
5. **`TestSyncthingManagement` 集成测试偶发挂起**（r2/r5 挂，r3/r4 过）：该测试拉起真实 syncthing 等 REST API，等待无超时兜底；卡死时看门狗按设计终止 runner（无 TESTING ENDS → 完整性检查正确拒绝放行）。与本工单零接触；建议后续工单为其补超时（范围外，未动）。
6. **archive_probes.bat 首版含中文文件名**，cmd 按 ANSI 误读致批处理解析错乱——改纯 ASCII + 通配符。坑与 .ps1/.pas 同族，第三次验证。
7. 清理了测试残骸孤儿 syncthing ×4（本会话 2 个 + 10-28 历史 2 个；当时无 GUI 运行，均为测试残留）。

## 7. 证据清单（绝对路径 + 2026-10-31 +08:00 修改时间）

| 证据 | 路径 |
|---|---|
| 实现单元 / 测试 / 接线 | `D:\_Progs\02Business\DeepSync\src\core\uImeGuard.pas`、`Tests\TestImeGuard.pas`、`DeepSync.dpr`、`DeepSync.dproj`、`Tests\DeepSyncTests.dpr` |
| 全量门禁日志（r1–r6） | `D:\_Progs\02Business\DeepSync\.tmp\wo013f_runtests_r1.log` … `_r6.log`（r4=435/0/0 绿） |
| 构建护栏 | `.tmp\wo013f\build_guard_build.txt`、`_build2.txt`、`_build3.txt`（路径审计 OK + --verify 三单元 E1030） |
| 开窗态验收 | `.tmp\wo013f\evidence\ime_guard_open_state.csv`（最终 3×PASS）+ 驱动 `.tmp\wo013f\ime_guard_acceptance.ps1` |
| 关窗态验收 | `.tmp\wo013f\evidence\ime_guard_closed_state.csv`（2×PASS ×2 轮）+ 驱动 `.tmp\wo013f\closed_state.ps1` |
| 通道探针存档 | `.tmp\wo013f\evidence\probe1_reader_dump.txt`（TRegistry 缺陷 + 关窗态 detect=FALSE）、`probe3_file_channel.txt`、`probe4_event_channel.txt`（gle=5）+ 源码 `ImeGuardProbe*.dpr` |
| 窗口开关操作 | `.tmp\wo013_master\ime_add_jp.ps1`（开，ADDED）/ `ime_restore.ps1`（关，TIP_REMOVED+NO_OVERRIDE）；**当前窗口已恢复关闭** |

## 8. 工作树自证

- 本工单改动：新增 `src/core/uImeGuard.pas`、`Tests/TestImeGuard.pas`；修改 `DeepSync.dpr`（uses + 1 语句）、`Tests/DeepSyncTests.dpr`（+1 行）、`DeepSync.dproj`（+1 行登记）。无其它触碰。
- DeepSync.dproj 工作树现含三笔独立变更：第三轮授权的搜索路径改序（**保持暂存**，commit 仍被治理门禁阻断：AGENTS.md 漂移 + `09_工程脚本` 白名单 + sync-agents.ps1 损坏，先于本工单）、其它工单的 uRemoteTaskWizardForm 引用、本单的 uImeGuard 登记。
- DeepBase 仓库：本工单未触碰。
- 实验窗口已恢复关闭（用毕必恢复已执行）。

报告结束时间：**2026-10-31 11:35 +08:00**

（补记：全量门禁 r6 复绿 435/0/0；治理门禁已恢复（主控提交 e5a4671/3f623c8），本工单改动以干净提交落地 `ddbebb4`——首提 c448352 曾误携 uRemoteTaskWizardForm 引用行与 dproj BOM 丢失，已软重置按 hunk 剥离重提，wizard 引用留在工作树归还原工单。）
