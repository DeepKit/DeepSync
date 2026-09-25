# DeepSync × DeepBase 深度集成评估与剩余集成工单

- **工单号**: WO-20260925-DeepBase-INT-001
- **提出日期**: 2026-09-25
- **提出方**: DeepSync 侧（会话 `4d842a05-a48b-4e9d-b8fb-c20043da6f43`）
- **评估对象**: `D:/_Progs/02Business/DeepBase`（`master`，HEAD `407bed42`，2026-09-25）+ `D:/_Progs/02Business/DeepSync`（HEAD `2167167`）
- **法源**: `DeepBase/docs/00.quickstart.AI集成总览-ai-one-file.md` §2.5「唯一配置文件」铁律、§3 强约束表、§6 依赖决策树
- **性质**: 本工单记录**已完成**的集成、**经评估决定不做**的集成（附禁区理由）、以及**剩余待做**的集成项与验收。DeepBase 自身缺陷单独提给 DeepBase 侧，不在本文改动。

---

## 0. 结论摘要

一句话：**DeepBase 的"骨"已经接上了，"肉"还没长。**

- **骨（已接通，可用）**：Manager 引导、DB1 连接工厂（`DeepBase.Persistence.Manager.FireDAC` 已在 `DeepSync.dpr` uses 中）、Config（DB1 KV）、i18n、FormState、Hotkeys、MRU、Crypto、Security、DB.DoQry、Licensing/Unlock、Commerce.Types、AutoFix、AIErrorHandler。共 **23 个 DeepBase 单元**被 DeepSync 引用。
- **肉（未接通）**：DeepBase 有 **526 个库单元**（Core 172 / Features 132 / VCL 72 / Governance 43 / FMX 43 / Persistence 33 / DeepFlow 12 / doQry 11 / DeepBaseRun 5 / DeepAxis 2 / Libs 1）。DeepSync 的引用覆盖率是 **23 / 526 = 4.4%**。

但这 4.4% **不是**"集成度不及格"的判据——FMX 客户端不该接 VCL（72 个）、不该接 Governance（43 个）、不该接 LLM 网关（16 个）。剔除这三类后，**客户端真正该考虑的是 395 个单元，DeepSync 已接 23 个，有效覆盖率 5.8%**。差距集中在三处：

| 缺口 | 规模 | 性质 |
|---|---|---|
| **日志** | DeepSync 自建 `uLogger.pas` 687 行，DeepBase.Logger/Logging 0 引用 | **并行实现**，见 §3.1，含一处必须纠正的失实陈述 |
| **FMX 控件库** | 43 个 `DeepBase.FMX.*` 只接了 1 个（FormStateHelper） | **可选项**，DeepSync 已有自建 HB 视觉控件，见 §3.2 |
| **设置窗体基建** | `DeepBase.FMX.ConfigControls` / `ConfigEdit` 0 引用 | **真缺口**，见 §3.3 |

**「只有一个配置文件」铁律：PASS。** 全文就一个外部配置文件 `bin/root.txt`，其余配置与状态全部落 DB1。取证与三个例外说明见 §2。

本次同时**修正了一条此前被误传的事实**（`SetLogFile` "从未被调用"），见 §3.1.1——那条错误结论会把优化方向引向"删死代码"，而真相是"GUI 根本没落盘日志"，方向完全相反。

---

## 1. 「只有一个配置文件」铁律 — 核验结论 PASS

### 1.1 取证

```
bin/root.txt            → "D:\_Progs\02Business\DeepSync\" （带 UTF-8 BOM，唯一真实外部配置文件）
DeepSyncConfig.db        → 5.1 MB，DB1 配置/状态/Schema 落地处（根目录，非 data/）
SyncLocal.db             → 74 MB，DB2 本地业务库
bin/data/                → agent_snapshot.db + deepsync.db（DB2/运行期快照，非配置）
config/                  → 仅 scan-policy.example.yaml（模板，无实例）
langs/                   → 20 个 .ini（i18n 源资产，非运行期配置）
appdata/DeepSync/        → 空目录（APPDATA 回落路径未被占用）
```

`root.txt` 首行即项目根，由 `TDeepBaseManager.DoFindRootPath` → `FindRootPath` 读取；缺失时 `CreateRootTxt` 自建。`DoLocateConfigDB` 从 `ParamStr(0)` 推导 `{AppName}Config.db` 并自动创建。**没有第二处外部配置读取点。**

### 1.2 三个必须说明的例外（都不违反铁律）

| 路径 | 为什么不是"第二个配置文件" |
|---|---|
| `langs/*.ini` | i18n **源资产**。由 `uLanguageImporter` 以 SHA256(name+size+mtime) 指纹判鲜后导入 DB1 的 `I18nTexts` 表；运行期从 DB1 读，不读 ini。删 ini 不影响已导入语言。 |
| `config/scan-policy.yaml` | **跨语言 SSOT**，被 WP-20260913-001 §4.5 冻结，只由 `DeepSync.Scan.exe`（Python/Delphi 双端契约）读取；GUI 侧只用烘焙进代码的 `uScanPolicy.GetDefaultExcludePatterns`。**严禁删除**，删除即破坏 Scan CLI 契约。当前仅存 `.example.yaml` 模板，无实例文件。 |
| `bin/lang.ini` | **死文件，无任何读取方**。建议删除（已列入 §4 待办）。 |

`.bgor/`、`.sisyphus/`、`.claude/`、`.vscode/`、`docs/UniUpdater_*.json` 是工具链/文档产物，不是本应用的运行期配置。

### 1.3 一条新增的合规风险（须防范）

`DeepBase.Logging.pas:306`：

```pascal
FLogFileDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Logs');
```

`WriteToDB` 在 `FStorage` 未注册或 DB 写失败时**回落 `WriteToFile`**，落点就是 EXE 同级 `Logs\` 目录。也就是说：**一旦在 DeepSync 里启用 `DeepBase.Logging` 而没先 `SetStorageFactory`，就会凭空多出一个 `bin/Logs\` 目录**——这是对铁律的隐性破坏。启用时必须先注册 storage，并把 `Logs` 加进 `.gitignore`。

---

## 2. 已完成集成（本轮新增 + 原有）

### 2.1 本轮新增：FormState 跨启动几何持久化

| 项 | 内容 |
|---|---|
| 新单元 | `src/forms/uFormStateBinder.pas`（`BindFormState(AForm, AStateName)`） |
| 接入点 | `uMainForm.pas:890`（`BindFormState(Self, 'MainForm')`）、`uSettingsForm.pas:349`（`BindFormState(Self, 'SettingsForm')`） |
| 构建 | `DeepSync.dpr:29`、`DeepSync.dproj` DCCReference + DCC_UnitSearchPath |
| 测试 | `Tests/TestUIForms.pas` 新增 `Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry` |
| 门禁 | 415 found / 4 ignored / **411 passed / 0 failed / 0 errored**，`av_crash_log.txt` 有 `=== TESTING ENDS ===` |
| 构建 | `build.bat` → `BUILD SUCCESSFUL` |

**为什么必须自建 binder 而不是直接用框架钩子**：DeepBase 的运行时自动挂钩路径是断的（缺陷 DBX-001，见 §5）。`uFormStateBinder` 只用 `TDeepBaseFormState` 的公开 API 自己接 `OnShow`/`OnClose`，链式保存前一个处理器，`DeepBase.Manager.DeepBase.IsInitialized` 为假时直接退出；**不设 `Helper.Parent`**（正是缺陷触发点）。

### 2.2 原有集成盘点（23 个单元）

| 领域 | DeepBase 单元 | DeepSync 侧落点 |
|---|---|---|
| 引导/门面 | `Manager`、`Types`、`Constants` | `DeepSync.dpr` uses；`uAppConfig` 等取 `RootPath` |
| DB1 连接工厂 | `Persistence.Manager.FireDAC` | `DeepSync.dpr`（**必须在 uses 中，否则 DB1 连接工厂永不注册**） |
| 配置 | `Config`、`Settings` | `uAppTheme`（`Theme.Mode`）、`uAppConfig` |
| 国际化 | `i18n` | 13 个单元，`Tr()` 全链路 |
| 窗体状态 | `FormState`、`FMX.FormStateHelper` | `uFormStateBinder`（本轮新增） |
| 热键 | `Hotkeys` | `uGlobalHotkeys` 经 `UB.Hotkeys.RegisterDefaultHotkeys/GetHotkey/SetHotkey` 门面调用（**注**： grep 字面量 `DeepBase.Hotkeys` 是假阴性，实际已集成） |
| 最近列表 | `MRU` | `uQuickShareManager` 4 处、`uTaskManager` |
| 密码学 | `Crypto`、`Crypto.AES`、`Crypto.Encoding`、`Crypto.Hash`、`Crypto.Random` | 传输/凭据/指纹 |
| 安全 | `Security` | `uAppConfig`、`uS3Client`、`uTaskManager` |
| 查询 | `DB.DoQry`、`DoQry` | 4 个 core 单元 |
| 授权 | `Licensing`、`Unlock`、`Commerce.Types` | `uDeepSyncUnlock`、`uUpgradeForm` |
| 自愈 | `AutoFix`、`AutoFix.ScenarioRunner`、`AIErrorHandler.Bootstrap` | 5 + 8 个文件 |

---

## 3. 未集成项逐项评估（含"为什么不做"）

### 3.1 日志：`DeepBase.Logger` / `DeepBase.Logging` vs 自建 `uLogger.pas`

#### 3.1.1 先纠正一条失实陈述

此前流传的结论是：

> ❌ "`SetLogFile` 从未被任何代码调用，文件/异步/轮转子系统在生产环境是死代码。"

**这条是错的。** 实测 `SetLogFile` 有 4 个调用方：

```
DeepSync.Agent.dpr:143      Logger.SetLogFile(<root>\bin\data\agent-runtime.log)   ← 生产（Agent）
Tests/DeepSync.Scan.dpr:378 Logger.SetLogFile(<dataDir>\scan-cli.log)             ← 生产（Scan CLI）
Tests/TestAsyncLogger.pas:82                                                                  ← 测试
Tests/TestDefect0274.pas:251                                                                  ← 测试
```

并且 `DeepSync.Agent.dpr:141-142` 显式声明：

```pascal
Logger.Targets := [ltFile];
Logger.AsyncEnabled := False;   // Headless agent 在 IPC 处理期间避免 UBLogger/主线程交互
```

所以 `uLogger` 的**文件/轮转子系统在 Agent 与 Scan CLI 里是活的**，"删死代码"这个方向是错的。

#### 3.1.2 真实缺陷：GUI 根本不打日志

`TLogger.Create`（`uLogger.pas:167`）默认 `FTargets := [ltDebugOutput]`，`DeepSync.dpr` 全程未改。结论：

| 可执行体 | Targets | 落盘 |
|---|---|---|
| `DeepSync.exe`（GUI） | `[ltDebugOutput]`（+ 内存环） | **无**。Release 下连 DebugOutput 都没有 |
| `DeepSync.Agent.exe` | `[ltFile]`，同步写 | `bin/data/agent-runtime.log`（实测 mtime 2026-08-11，已停写） |
| `DeepSync.Scan.exe` | `[ltFile]` | `<dataDir>/scan-cli.log` |

**GUI 侧 145 处生产调用点全部只进内存环形缓冲**，进程一退全丢。用户报"任务卡住"时，唯一可得的现场是 Agent 那个 8 月 11 日就停写的 log。这是**可观测性缺陷**，不是代码冗余缺陷。

#### 3.1.3 方案对比与推荐

| 方案 | 改动风险 | 可回滚性 | 与铁律一致性 | 对 411 项门禁的影响 | 结论 |
|---|---|---|---|---|---|
| **A** 整体迁移 `DeepBase.Logger`，删 `uLogger` | **高**。`uLogger.LogInfo(Category, Message)` 与 `DeepBase.Logging.Info(Msg, Source)` **参数顺序相反**，145 处调用点机械替换会静默把消息和类别写反；且 `TDeepBaseLogger` 无内存环/`GetMemoryLog` | 差 | 好 | `TestAsyncLogger` 11 项中 6 项依赖文件目标，需重写 | **否决**（本轮） |
| ~~B~~ 保留 `uLogger`，删"死"文件/轮转子系统 | — | — | — | — | **前提即错误**（§3.1.1），否决 |
| **C-改** 保留 `uLogger` 作为三端统一日志器；**GUI 增开 DB1 日志通道** | 低。GUI init 处 `Logger.SetLogFile` 指向 DB1 或改走 `DeepBase.Logging` + `SetStorageFactory` | 好（一处 init 可逆） | **必须同步处理 §1.3 的 `Logs\` 回落** | 不影响 | **推荐** |
| D 保持现状，只补文档 | 无 | — | — | 不影响 | 拒绝：掩盖了 GUI 无日志的真问题 |

**推荐 C-改**，具体形态二选一（建议先做 C1）：

- **C1（最小）**：GUI 启动时 `Logger.Targets := [ltDebugOutput, ltMemory, ltFile]` + `SetLogFile(<root>\bin\data\gui-runtime.log)`。复用已验证的 `uLogger`，不动 145 个调用点，Agent/Scan CLI 零影响。
- **C2（真深度集成）**：GUI 侧注册 `TDeepBaseLogger.SetStorageFactory` 指向 DB1 的 log 存储，`StorageMode := lsmDatabase`。代价是要先确认 DB1 里 log 表的 schema/容量/清理策略（`ClearOldLogs`）。

**主要风险（无论 C1/C2）**：日志量。`uLogger` 的连续重复合并（`SuppressConsecutiveDuplicates`）在 GUI 是开的，能压一批噪音；但 145 个调用点里若有 per-file / per-chunk 级日志，落盘后会涨得很快。C2 还必须一并处理 §1.3 的 `Logs\` 回落目录。

### 3.2 FMX 控件库（43 个 `DeepBase.FMX.*`）

DeepSync 已有自建 HB 视觉控件体系（`src/frames/` + `uAppTheme` 314 行配色），且 `uAppTheme` 已按 DeepBase.Config 持久化 `Theme.Mode`。迁移到 `DeepBase.FMX.HB.*` / `DeepBase.FMX.Theme` 属于**视觉返工**，收益是消除一套并行主题实现，风险是全 UI 回归。

**裁决：本轮不做。** 记入后续工单，触发条件写成可判定的：当 HB 视觉规范再次变更、或 `uAppTheme` 需要支持深/浅色双主题时，优先改为适配 `DeepBase.FMX.Theme`，而不是继续长自建控件。

**明确禁区**：`DeepBase.FMX.LLMChatFrame` / `LLMConfigPanel` / `HB.AI` / `HB.Terminal` **不接入**——DeepSync 是本地同步工具，不含 LLM 交互面，接入即引入 LLM 网关依赖与凭据面。

### 3.3 设置窗体基建：`DeepBase.FMX.ConfigControls` / `ConfigEdit`

**真缺口。** `uSettingsForm` 目前手写 TButton/TEdit/TComboBox 并按 `ConfigureWindowLayout` 绝对坐标摆放。DeepBase 提供的 ConfigControls/ConfigEdit 是"按 DB1 KV 声明式生成设置控件"的一套。接入后新增一个设置项只需注册 KV，不必手写控件 + 手写坐标 + 手写 i18n 键。

**裁决：列入待办（§4），但不与本轮 FormState 改动混做**——两者都动 `uSettingsForm` 的布局代码，混在一起出问题无法二分。

### 3.4 明确不接入（附理由，防后人重复评估）

| 类别 | 规模 | 理由 |
|---|---|---|
| `DeepBase.VCL.*` | 72 | FMX 项目，无 VCL 依赖。**注意**：`run_tests.bat` 的 `UNIT_PATHS` 必须保留该路径（测试间接编译到），已修，见 §5 DBX-003 |
| `DeepBase.Governance.*` | 43 | BCW 治理链路资产，属工具链侧。DeepSync 是消费者，不接 |
| `DeepBase.LLM.*` | 16 | 同 §3.2 禁区 |
| `DeepBase.Browser.*` | 20 | 浏览器自动化，与同步工具定位无关 |
| `DeepBase.FMX.AutoUpdater` / `UpdateDialog` | 2 | 已有 `uUpgradeForm` + Licensing/Unlock 自建升级链；替换属独立工单 |
| `DeepBase.FMX.HB.Tray` | 1 | `uMainForm` 已有托盘实现（无设置项，见 §3.5） |

### 3.5 顺带发现的 GUI 缺陷（不属 DeepBase 集成，但同源）

托盘菜单**没有"设置"项**。`BtnSettings`（`uMainForm.pas:60`）在窗体头部，但窗体最小化后用户唯一入口消失。`BtnSettings.OnClick := HandleHeaderSettingsClick`（:903）、`BtnSettings.Text := Tr('Nav.Settings', '设置')`（:2491）、通用 `TagString='settings'` 分发（:6433-6434）。**建议补托盘设置项**，与 §3.3 同一批做。

---

## 4. 剩余集成清单（可执行工单）

| # | 项 | 优先级 | 预估 | 验收标准 |
|---|---|---|---|---|
| I-1 | GUI 打开日志通道（§3.1.3 C1） | **P1** | 0.5h | Release 下 GUI 在 `bin/data/` 产持久日志；`Assert`/门禁不回归 |
| I-2 | 删死文件 `bin/lang.ini`（§1.2） | P3 | 5min | 文件删除且无 grep 命中 |
| I-3 | 两个 Sizeable 向导窗补文件头注释（§5.2 决策 Y） | P3 | 15min | `uAddMachineWizardForm.pas` / `uImportRemoteSyncWizardForm.pas` 头注释写明"Sizeable 但无自适应布局，不得绑 FormState" |
| I-4 | 托盘补"设置"项（§3.5） | P2 | 1h | 最小化后可从托盘打开设置窗 |
| I-5 | GUI 日志落 DB1（§3.1.3 C2） | P2 | 1d | `DeepBase.Logging` 注册 storage 后 `StorageMode=lsmDatabase`；确认无 `bin/Logs\` 回落；DB1 log 表有清理策略 |
| I-6 | 设置窗接 `DeepBase.FMX.ConfigControls` | P2 | 2d | 新增设置项仅需注册 KV；414 项门禁不回归 |
| I-7 | 主题适配 `DeepBase.FMX.Theme` | P3 | 3d | 双主题可切；HB 视觉走查通过 |

---

## 5. DeepBase 侧缺陷（本文不改 DeepBase 代码，仅呈报）

### DBX-001 — `DeepBase.FMX.FormStateHelper.SetParent` 的窗体判定恒假，运行时钩子永不安装（**P0**）

**定位**：`DeepBase/FMX/DeepBase.FMX.FormStateHelper.pas:157-173`

```pascal
procedure TDeepBaseFormStateHelper.SetParent(const Value: TFMXObject);
begin
  if (Value <> nil) and (Value.Root is TCommonCustomForm) then   // ← 顶层窗体 Root 恒为 nil
  begin
    ...
    HookFormEvents;                                              // ← 永不执行
  end;
end;
```

`TFmxObject.Root` 对**顶层窗体返回 nil**（它沿 Parent 链向上找根，窗体自身没有 Parent）。所以任何 `Helper.Parent := SomeTopLevelForm` 的运行时赋值，守卫都是假，`OnShow`/`OnClose` 永不安装。

`Loaded`（同文件 175-187）用 `Self.Root` 且无条件挂钩，逻辑是对的——但 `Loaded` 只在**流式加载**时触发，运行时 `Create`+`SetParent` 走不到。

**影响**：所有 30+ 个消费者中，任何"运行时创建 helper 并挂到顶层窗体"的代码，FormState 自动持久化都是静默失效的——不报错，只是窗体重启后不记得位置。DeepSync 本轮已用自建 `uFormStateBinder` 绕过。

**建议修法**：把判定从"Value 是不是窗体"改为"Value 是不是可承载窗体状态的对象"：

```pascal
var
  LForm: TCommonCustomForm;
begin
  LForm := nil;
  if Value is TCommonCustomForm then
    LForm := TCommonCustomForm(Value)
  else if Value is TFMXObject then
    LForm := Value.Root as TCommonCustomForm;   // Root 为 nil 时 as 返回 nil，安全
  if LForm <> nil then
  begin
    FForm := LForm;
    HookFormEvents;
  end;
end;
```

**验收**：`TForm.CreateNew(nil)` → `Helper.Parent := Form` → `Assigned(Form.OnShow)` 与 `Assigned(Form.OnClose)` 均为真。DeepSync 的 `Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry` 已把这个断言写进回归。

### DBX-002 — FMX/VCL 示例与文档不对称，消费者无从判定"运行时挂载"是否为受支持路径（P2）

`DeepBase.FMX.FormStateHelper` 的示例走运行时 `SetParent`，而这条路径正是 DBX-001 断掉的那条。文档未声明"仅设计时/流式加载受支持"。**建议**：在 `docs/00.quickstart` 的 FormState 节明确写出受支持的两种挂载方式与各自的限制。

### DBX-003 — 测试构建路径与 dproj 路径不对称（已在 DeepSync 侧修复）

DeepSync 的 `run_tests.bat` `UNIT_PATHS` 曾漏掉 `%DEEPBASE_ROOT%\FMX`（及 `VCL`、`TestResults\dcu64|dcp64`），导致**任何触及 `DeepBase.FMX.*` 的测试单元都以 F2613 失败**——而应用构建一直是通的。已改为与 `DeepSync.dproj` 的 `DCC_UnitSearchPath` 逐项对齐。DeepBase 侧若要防复发，可在自己的 CI 里加一条"消费者构建路径覆盖全部公开目录"的契约检查。

---

## 6. 本轮决策记录（自主裁决）

| 决策 | 内容 | 理由 |
|---|---|---|
| D-1 | 向导窗**不**绑 FormState，补文件头注释说明边界（原方案 Y） | `uAddMachineWizardForm`（620×360，MinWidth 520/MinHeight 320）与 `uImportRemoteSyncWizardForm`（700×460，MinWidth 620/MinHeight 400）虽为 `Sizeable`，但子控件全绝对坐标、无 `OnResize`/`Relayout`/`Anchors`。绑 FormState 会恢复一个内部布局破裂的尺寸。`uScreenViewerForm` 已有手写 `UBFormState`（含全屏/最小化守卫 + `ClampToWorkArea`），当初就刻意未迁移，保持一致。 |
| D-2 | `uLogger` **不删不迁**，改为给 GUI 开日志通道（原方案 C-改，非 A/B/C 任一） | §3.1.1 证明 B 的前提是错的；§3.1.3 证明 A 有参数顺序静默反转风险。真缺陷是 GUI 无日志，不是日志器冗余。 |
| D-3 | 不接 Governance / LLM / VCL / Browser | §3.4 禁区表 |

---

## 7. 验收基线

```
build.bat        → BUILD SUCCESSFUL
run_tests.bat    → 415 found / 4 ignored / 411 passed / 0 failed / 0 errored
av_crash_log.txt → === TESTING ENDS: 411 passed, 0 failed, 0 errored ===
新增回归         → Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry（411 项中）
```

门禁从 414→411 passed 的 **found 由 414 增至 415**（新增 1 项回归，ignored 的 4 项不变）。DS-009 使测试 runner 退出码恒为 1，判绿必须看 console 的 `Failed+Errored=0` 与 `av_crash_log.txt` 的 `TESTING ENDS`，不能看 exit code。
