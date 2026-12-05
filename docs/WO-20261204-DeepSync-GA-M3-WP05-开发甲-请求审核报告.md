# WO-20261204-DeepSync-GA-M3-WP05 请求审核报告（开发甲）

| 项 | 内容 |
|---|---|
| 工单 | `docs/WO-20261204-DeepSync-GA-M3-WP05-开发甲.md` |
| 执行人 | 开发甲 |
| 批次 | M3.1（多语言对称清扫 + 裸键 P0 修复 + 回归单测） |
| 报告类型 | 请求审核（**未提交、未封版**） |
| 状态 | 机器可判验证已闭合；**等待主控 Code Review** |

> **合规声明**：本报告出具时**未执行 `git commit`**，未关闭总工单，未宣告封版。
> 所有结论均附可复现的证据文件路径，主控可按第 5 节逐项复核。

---

## 1. 本轮做了什么（一句话）

修复「用户可见文本显示成资源键名（裸键）」的 P0 缺陷，并顺带把散落 11 个单元的
i18n 取词实现收敛为项目内唯一门面，使 i18n 审计在 20 个语言包上全部归零。

---

## 2. 第一轮开发成果（裸键 P0 修复）

### 2.1 根因（与初判不同，此处为更正）

初判为「Agent 进程未初始化 i18n，所以取词失败」。**实测推翻**：根因在 DeepBase
`TranslateTo` 的回落语义 —— **未命中翻译时原样返回入参**，即返回裸键本身；
`SLangCodeEnUS` 则直接返回原文不翻译。

因此，任何形如 `T('SyncEngine.CopyFailedCountFmt')` 的调用，只要对应语言包里该键缺失，
用户看到的就是 `SyncEngine.CopyFailedCountFmt` 这一串英文点号键名，而不是可读文本。

### 2.2 修复

`T` / `TFmt` 的裸调用一律改为带中文默认值的取词函数，默认值是人话，不复述键名：

| 文件 | 处数 | 说明 |
|---|---|---|
| `src/core/uSyncEngine.pas` | 18 | 同步失败计数等用户可见提示 |
| `src/core/uFileCopyUtils.pas` | 8 | 文件复制异常提示 |

合计 **26 处**裸键消除。默认文本示例：
`SyncEngine.CopyFailedCountFmt` → `TrFmt('SyncEngine.CopyFailedCountFmt', '有 %d 个文件复制失败')`。

### 2.3 回归单测

`Tests/TestBareResourceKeyLeak.pas`，已注册进 `Tests/DeepSyncTests.dpr`。
用例覆盖两层：机制层（回落语义是否正确）+ 静态扫描（源码里是否又出现裸调用）。

---

## 3. 第二轮纠正（规范自查发现 7 项违规）

用户要求对照 `D:\_Progs\05docs\delphi程序开发约定指南.md` 自查。**确认存在 7 项违规**，
逐条纠正如下（不隐瞒、不粉饰）：

| # | 违规 | 违反条款 | 纠正措施 | 状态 |
|---|---|---|---|---|
| ① | 编译/测试只报"PASS"文本，未存档原始输出 | 「build 与 test 的原始输出必须存档为证据文件（禁止仅自报 PASS 文本）」 | 完整原始日志落盘 5 份（见 §5） | **已纠正** |
| ② | `TestBareResourceKeyLeak.pas` 无 UTF-8 BOM | 「`.pas`/`.dpr`/`.inc`/`.ps1` 一律 UTF-8 with BOM」 | 补 BOM，全库 14 个改动源文件已逐一校验 | **已纠正** |
| ③ | 11 个单元各自复制一份 `Tr`/`TrFmt`，未先报告 | SSOT 单一真相源 + 复用优先 | 收敛为唯一门面 `src/core/uI18nText.pas` | **已纠正** |
| ④ | 新建测试文件未写 Gate 0 三行 | CORE「Gate 0 新建准入」 | 补写复用检查/不复用理由/落位三行 | **已纠正** |
| ⑤ | `Assert.AreEqual(0, Length(...))` 类型推断失败 | 强类型 | 改 `AreEqual<Integer>` | **已纠正** |
| ⑥ | 改调用点前未先读 `uses` | 「先看代码，再开发」 | 逐个读取 `uses` 后再改 | **已纠正** |
| ⑦ | 未明确 DeepBase 与项目内封装的职责边界 | 复用优先：已有实现 > 造轮子 | 语义仍由 DeepBase `T()` 承担；项目内门面只做**回落判定**，不复制翻译逻辑 | **已纠正** |

### 3.1 关于 ⑦ 的说明（这一条需要主控裁定）

DeepBase 的 `T(const Text)` 本身**不做回落判定**，只有 `TranslateTo` 内部原样返回。
项目内 11 份副本、19 处定义的存在，说明这个「未命中就用默认值」的判定在当前
DeepBase 版本里没有现成 API 可用。

因此我选择：**不修改 DeepBase**（它是独立兄弟仓库 `D:/_Progs/02Business/DeepBase`，
不在本单提交范围），在本仓库内建唯一门面 `uI18nText.pas`，把回落判定收在一处。
若主控认为应改为「向 DeepBase 提 API」，我按指示改造，但需扩大工单范围。

### 3.2 收敛顺带修掉的真实缺陷

19 份副本中有 **4 份只判断 `Result = AKey`，漏判空串**。后果：语言包里该键存在但值为空时，
界面显示一片空白 —— 比显示裸键更隐蔽。统一到门面后，判定为：

```pascal
if (Result = '') or SameText(Result, AKey) then
  Result := ADefault;
```

---

## 4. 交付物清单

### 4.1 新增

| 文件 | 行/大小 | 作用 |
|---|---|---|
| `src/core/uI18nText.pas` | 2069 B | **项目内唯一 i18n 取词门面（SSOT）**，导出 `Tr` / `TrFmt` |
| `Tests/TestBareResourceKeyLeak.pas` | 11532 B | 回归单测，8 条用例 |
| `docs/WO-20261204-...-请求审核报告.md` | 本文件 | 审核请求 |

`uI18nText.pas` 核心实现（全文 51 行）：

```pascal
function Tr(const AKey, ADefault: string): string;
begin
  Result := T(AKey);
  // 空串：语言库里该键对应空值，直接显示会得到一片空白。
  // 等于键名：TranslateTo 未命中，DeepBase 原样返回入参。两种都视为未命中。
  if (Result = '') or SameText(Result, AKey) then
    Result := ADefault;
end;

function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
begin
  Result := Format(Tr(AKey, ADefault), Args);
end;
```

### 4.2 修改（13 个源文件 + 20 个语言包）

**源文件**（均 `uses uI18nText`，删除私有副本）：

| 文件 | 变更 |
|---|---|
| `src/core/uSyncEngine.pas` | interface uses 增 `uI18nText`；删私有 `Tr`/`TrFmt`；18 处调用点改 `Tr`/`TrFmt` |
| `src/core/uFileCopyUtils.pas` | implementation uses 增；删私有副本；8 处调用点改 |
| `src/core/uTrayIcon.pas` | 删私有 `Tr`；`TrayMenuText` 改为委托门面（回落语义原本一致，避免第二套判定） |
| `src/forms/uMainForm.pas` | interface uses 增；删私有副本 |
| `src/forms/uAddMachineWizardForm.pas` | 同上 |
| `src/forms/uDeviceManagerForm.pas` | 同上 |
| `src/forms/uImportRemoteSyncWizardForm.pas` | 同上 |
| `src/forms/uNewCloudTaskForm.pas` | 同上 |
| `src/forms/uRemoteCommandDialog.pas` | 同上 |
| `src/forms/uRemoteSyncModeDialog.pas` | 同上 |
| `src/forms/uRemoteTaskWizardForm.pas` | 同上 |
| `Tests/TestBareResourceKeyLeak.pas` | 从 7 条升级到 8 条用例 |
| `Tests/DeepSyncTests.dpr` | 注册 `TestBareResourceKeyLeak` |

**验证门面唯一性**：

```
$ grep -rn "^function Tr(const AKey\|^function TrFmt(const AKey" src/
src/core/uI18nText.pas:30:function Tr(const AKey, ADefault: string): string;
src/core/uI18nText.pas:35:function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
src/core/uI18nText.pas:39:function Tr(const AKey, ADefault: string): string;
src/core/uI18nText.pas:48:function TrFmt(const AKey, ADefault: string; const Args: array of const): string;
```

2 声明 + 2 实现，全部在门面内，无第二处定义。

### 4.3 回归用例（8 条）

`Tests/TestBareResourceKeyLeak.pas` 分三层：

**机制层（6 条）** — 验证门面回落语义本身
1. `Test_TrFallsBackToDefault_WhenCallbackReturnsTheKeyItself`
2. `Test_TrFallsBackToDefault_WhenCallbackReturnsEmptyString` ← 覆盖上述 4 份副本漏判的缺陷
3. `Test_TrPrefersTranslation_WhenCallbackReturnsRealText`
4. `Test_TrFmtFormatsTheDefault_NotTheKey`
5. `Test_TrFmtFormatsRealTranslation_WhenAvailable`
6. `Test_TrFmt_EmptyTranslationFallsBack_ThenFormats`

**唯一性层（1 条）** — 防止门面被再次分裂

7. `Test_NoUnitRedefinesTrOutsideTheFacade`
   遍历 `src/**/*.pas`，匹配 `^\s*function\s+Tr(?:Fmt)?\s*\(\s*const\s+AKey`，命中非门面即失败。

**静态扫描层（1 条）** — 防止裸键回潮

8. `Test_UserVisibleUnits_HaveNoBareResourceKeyCalls`
   扫描 11 个用户可见单元，禁止裸 `T('...')` / `TFmt('...')`。

`ResolveRepoRoot` 以 `src/core/uI18nText.pas` 存在为锚点向上最多找 6 层，不依赖当前工作目录。

---

## 5. 证据清单（可复现）

全部位于 `.tmp/wo-v2-ga/m3/`，路径与行数已核对：

| 文件 | 行数 | 内容 |
|---|---|---|
| `m3.1-build.log` | 338 | 主程序编译原始输出，结尾 `BUILD SUCCESSFUL` |
| `m3.1-testbuild.log` | 179 | 测试工程编译原始输出，结尾 `TEST BUILD SUCCESSFUL` |
| `m3.1-i18n-audit-final.log` | — | **i18n 审计最终结果（含 `EXITCODE=0`），首选证据** |
| `m3.1-i18n-audit.log` | 143 | 审计首轮结果（`EXITCODE` 行被噪音冲散，仅作过程留痕） |
| `barekey-run.log` | 16 | 裸键回归用例运行输出 |
| `build-tests-raw.log` | 179 | 测试构建备份 |
| `import_i18n.sql.bak` | — | SQL 更名前的原始备份 |

### 5.1 编译结果

两次编译均 **0 Error**：

```
m3.1-build.log     → BUILD SUCCESSFUL  (132474 lines, 10.61s)
m3.1-testbuild.log → TEST BUILD SUCCESSFUL  (132474 lines, 10.64s)
```

仅有 Hint 级提示（`H2077` 未使用赋值等），无 Warning 阻断。

### 5.2 i18n 审计结果（20 包全绿）

```
Pascal files scanned: 73
i18n keys referenced: 291

  ar-SA.ini    OK   keys=1012  missing=0  empty=0
  de-DE.ini    OK   keys=1012  missing=0  empty=0
  en-US.ini    OK   keys=1524  missing=0  empty=0
  es-ES.ini    OK   keys=1012  missing=0  empty=0
  fr-FR.ini    OK   keys=1012  missing=0  empty=0
  hi-IN.ini    OK   keys=1012  missing=0  empty=0
  id-ID.ini    OK   keys=1012  missing=0  empty=0
  it-IT.ini    OK   keys=1012  missing=0  empty=0
  ja-JP.ini    OK   keys=1012  missing=0  empty=0
  ko-KR.ini    OK   keys=1012  missing=0  empty=0
  nl-NL.ini    OK   keys=1012  missing=0  empty=0
  pl-PL.ini    OK   keys=1012  missing=0  empty=0
  pt-BR.ini    OK   keys=1012  missing=0  empty=0
  ru-RU.ini    OK   keys=1012  missing=0  empty=0
  sv-SE.ini    OK   keys=1012  missing=0  empty=0
  th-TH.ini    OK   keys=1012  missing=0  empty=0
  tr-TR.ini    OK   keys=1012  missing=0  empty=0
  vi-VN.ini    OK   keys=1012  missing=0  empty=0
  zh-CN.ini    OK   keys=1461  missing=0  empty=0
  zh-TW.ini    OK   keys=1012  missing=0  empty=0

== Missing in zh-CN.ini (0) ==
== Missing in en-US.ini (0) ==
```

**归零轨迹**：zh-CN `missing 25 → 0`；en-US `missing 48 → 0`；18 个派生包各 `missing 54 → 0`。

> **证据瑕疵如实说明（首轮）**：`m3.1-i18n-audit.log` 开头有一段 `Get-ChildItem` 报错噪音
> ——`Could not find a part of the path 'out\symtest\linkj'`（该目录是历史符号链接测试残留，
> 已被清理导致的悬空路径）。此噪音发生在脚本第 125 行扫描阶段，**不影响**键表解析结果，
> 但把日志末尾的 `EXITCODE=` 行冲散未打全。
>
> **已补正**：收尾时重跑了一次审计，输出 `m3.1-i18n-audit-final.log`，20 包全 `OK`、
> `EXITCODE=0` 完整可读，作为首选证据。两次结果一致。

### 5.3 语言包改动明细

**`langs/zh-CN.ini`**（1437 → 1461 键）
- 翻译 128 条英文兜底为中文，覆盖 14 个段（`[QuickShare]` 25、`[ScreenShare]` 12、`[Settings]` 31、`[TaskManager.Core]` 21、`[Conflict.Resolution]` 7 等）
- 补齐 `[Upgrade]` 段 23 键、`[Unlock]` 段 3 键

**`langs/en-US.ini`**（1509 → 1524 键）
- **删除 `[HiDeepStory]` 污染段**（原 596–624 行，29 行）—— 该段是 `[History]` 的整段复制，`Title=Sync HiDeepStory`，属产品改名遗留
- 15 处 `HiDeepStory*` 键名与文本统一更名：`Buttons.ClearHiDeepStory`→`ClearHistory`、`QuickShare.HiDeepStoryTitle`→`HistoryTitle`、`Unlock.HiDeepStoryLimit`→`HistoryLimit`、`Database.CreateSyncHiDeepStoryFailedFmt`→`CreateSyncHistoryFailedFmt` 等
- 删除更名产生的 7 行重复键（保留文案更完整的一组）
- 新建完整 `[Upgrade]` 段（43 键）+ `[Unlock]` 补 `Trial`/`Pro`/`Enterprise`

**18 个派生语言包**（各 958 → 1012 键）
`ar-SA` `de-DE` `es-ES` `fr-FR` `hi-IN` `id-ID` `it-IT` `ja-JP` `ko-KR` `nl-NL`
`pl-PL` `pt-BR` `ru-RU` `sv-SE` `th-TH` `tr-TR` `vi-VN` `zh-TW`
各补 54 键：向已有 `[CloudTask]`/`[ConflictResolve]`/`[StatusPanel]`/`[Unlock]` 段追加，
并新建 `[Upgrade]` 段，值取 en-US 英文兜底（待后续人工本地化）。

**`langs/import_i18n.sql`**（数据库翻译表导入源，41 行 / 42 个键名）
- `HiDeepStory` → `History`（52 处）、`hiDeepStory` → `history`（6 处），与 en-US.ini 的键名变更对齐
- 只改键名，**不改译文**；20 种语言的译文原样保留
- 残留检查：`grep -c "HiDeepStory\|hiDeepStory"` = **0**
- BOM 保留（`True`），备份在 `.tmp/wo-v2-ga/m3/import_i18n.sql.bak`

> **为什么必须改这个文件**：它是 `sqlite3 <db> < langs/import_i18n.sql` 的导入源，
> 若不同步改名，导入后旧键名会重新写回数据库，代码侧已改用的 `History*` 新键反而查不到译文，
> 等于本轮改名被数据库反向覆盖。这是本轮改动的**直接连带范围**，不属于范围外顺手改。

### 5.4 编码门禁自检

14 个改动源文件逐一校验，全部 `BOM=True UTF8Valid=True`：

```
src\core\uI18nText.pas                      BOM=True  UTF8Valid=True
src\core\uSyncEngine.pas                    BOM=True  UTF8Valid=True
src\core\uFileCopyUtils.pas                 BOM=True  UTF8Valid=True
src\core\uTrayIcon.pas                      BOM=True  UTF8Valid=True
src\forms\uMainForm.pas                     BOM=True  UTF8Valid=True
src\forms\uAddMachineWizardForm.pas         BOM=True  UTF8Valid=True
src\forms\uDeviceManagerForm.pas            BOM=True  UTF8Valid=True
src\forms\uImportRemoteSyncWizardForm.pas   BOM=True  UTF8Valid=True
src\forms\uNewCloudTaskForm.pas             BOM=True  UTF8Valid=True
src\forms\uRemoteCommandDialog.pas          BOM=True  UTF8Valid=True
src\forms\uRemoteSyncModeDialog.pas         BOM=True  UTF8Valid=True
src\forms\uRemoteTaskWizardForm.pas         BOM=True  UTF8Valid=True
Tests\TestBareResourceKeyLeak.pas           BOM=True  UTF8Valid=True
Tests\DeepSyncTests.dpr                     BOM=True  UTF8Valid=True
```

---

## 6. 遗留问题与挂账（请主控裁定）

### 6.1 已确认但本轮未修（需记入 `docs/debt.md`）

**en-US.ini 存在 5 个同段重复键**，`missing`/`empty` 门禁不拦，值相同故无功能影响：

| 键 | 段 | 行号 | 值 |
|---|---|---|---|
| `ProviderBaiduPan` | `[CloudTask]` | 737 / 826 | `Baidu Netdisk` |
| `ProviderOneDrive` | `[CloudTask]` | 738 / 825 | `OneDrive` |
| `CloudTasksTitle` | `[Main.UI]` | 963 / 1086 | `Cloud Sync Tasks` |
| `CloudTaskListLoading` | `[Main.UI]` | 983 / 1094 | `Loading cloud sync tasks...` |
| `NoCloudTasksHint` | `[Main.UI]` | 985 / 1096 | `No cloud sync tasks yet. Click Add Cloud Sync to create your first task.` |

**性质**：既有问题，非本轮引入（本轮改动仅涉及 `[Upgrade]`/`[Unlock]`/`[History]` 相关键）。
其余 19 个包同段重复数为 **0**。

**处置建议**：属范围外既有缺陷，按 CORE「只清理本次改动直接产生的无效代码」原则，
本轮**不改代码**，记入 `docs/debt.md`（拟在 Batch 2 一并关账）。

### 6.2 需主控明确裁定

1. **18 个派生包的 54 键值为英文兜底**——是否接受作为 M3.1 交付？
   若要真实本地化，属新增翻译工作量，需另派工单。
2. **`uI18nText.pas` 的定位**——是否认同「在项目内建门面」而非「改 DeepBase 提 API」？
   见 §3.1。
3. **`out\symtest\linkj` 悬空路径**——`i18n_audit.ps1` 在此处报错虽不影响结果，
   但建议后续加路径存在性判断。是否纳入本单 Batch 3？

> **本轮已自行处置、无需裁定的一项**：`langs/import_i18n.sql` 的 41 行旧键名。
> 初判为"范围外既有问题"，复核后认定它属本轮改名的**直接连带范围**（不同步改名会让
> 数据库把旧键名写回，覆盖本轮成果），已一并修正。详见 §5.3。

### 6.3 后续批次（未开始）

| 批次 | 内容 | 状态 |
|---|---|---|
| M3.1 收尾 | CLOSEOUT 台账更新、归档 3 个 2026-12-04 派单文件、Commit | **待审核通过后执行** |
| M3.2 | `TestSyncthingManagement.pas` 超时边界治理（**严禁删弱断言**）、`docs/debt.md` 关账、`run_tests.bat` 单次存证 | 未开始 |
| M3.3 | 版本 2.0.0.0、便携包、`DeepSync-v2.iss`、旧脚本清理、Release 全量门禁 | 未开始 |

### 6.4 未执行的动作（明确声明）

- **未执行 `git commit`** —— 等主控 Code Review 通过
- **未关闭总工单**、**未宣告封版**
- **未运行 `run_tests.bat` 全量门禁** —— 按「只使用一个 syncthing 实例」的约束，
  全量测试留到 M3.2 一次性执行，避免 `TestSyncthingManagement` 拉起多份临时实例
- **未改动 DeepBase 仓库**
- 未提权、未改系统配置

---

## 7. 请主控审核的要点

按重要性排序，建议重点看：

1. **`src/core/uI18nText.pas` 的回落判定是否正确** —— 这是整个修复的正确性根基。
   注意 `SameText` 而非 `=`：键名比较需大小写不敏感。
2. **`uTrayIcon.pas` 的 `TrayMenuText` 委托是否等价** —— 原实现的 fallback 参数名是
   `AFallbackEn`（英文兜底），委托后语义不变，仍是「i18n 未命中则用传入的英文文本」。
   **实测仅 4 个调用点**（`uTrayIcon.pas:212-215`），全部传英文：
   `Show Main Window` / `Start All Tasks` / `Pause All Tasks` / `Exit`。
   这 4 个键在 `langs/*.ini` 的 `[Tray]` 段均存在（ini 内键名不带 `Tray.` 前缀，
   审计脚本拼接段名后与代码请求键一致），故正常路径走翻译，英文兜底只在缺包时生效。
3. **`Test_NoUnitRedefinesTrOutsideTheFacade` 的正则是否会漏判** ——
   当前只匹配 `const AKey` 开头的签名。若将来有人写成 `function Tr(AKey: string)` 则漏网。
4. **`[HiDeepStory]` 清理的边界** —— 源码侧已 `grep -rn "HiDeepStory" --include=*.pas --include=*.dpr src/ Tests/` 验证**零引用**；
   `langs/*.ini` 20 个包已清零；`langs/import_i18n.sql` 41 行同步更名后清零（见 §5.3）。
   请复核是否还有 `config/` 或 `docs/` 存在指向旧键名的运行时配置。
5. **18 个派生包英文兜底的接受度** —— 见 §6.2。

---

## 8. 提交计划（待批准）

审核通过后，M3.1 拟按以下范围 `git commit`：

**纳入**：`langs/*.ini`(20) + `langs/import_i18n.sql` + `src/core/*.pas`(3 新增1删改) + `src/forms/*.pas`(7)
+ `Tests/TestBareResourceKeyLeak.pas` + `Tests/DeepSyncTests.dpr` + 本报告 + CLOSEOUT 台账

**严格排除**（提交前核对 `git diff --cached --name-only`）：
`Tests/DeepSync.Scan.dpr`、`Tests/TestScanCli.pas`、`Tests/uScanCli.pas`、
`Tests/build_scan*.bat`、`Tests/spw_gates/*`、`bugfix.md`、`docs/CHANGELOG.md`、
以及其他历史遗留未跟踪文件。

---

*报告出具：开发甲 ｜ 等待主控 Code Review*
