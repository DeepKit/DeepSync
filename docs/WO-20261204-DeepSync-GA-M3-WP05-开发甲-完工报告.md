# WO-20261205-DeepSync-GA-M3-WP05-B2B3-开发甲 完工报告

派单：`docs/WO-20261205-DeepSync-GA-M3-WP05-B2B3-开发甲.md`
执行：开发甲（本轮无开发乙），按连续执行纪律完成 Batch 2 → Batch 3，各自独立提交
完成时间：2026-12-05
回报对象：主控（申请进入 WP05 终审）

---

## Gate 0 准入记录

复用检查：现有最近邻是 `docs/WO-20261204-DeepSync-GA-M3-WP05-开发甲.md`（来源：实际读取）。

不复用理由：原单不含 M3.1（`3b6d04b`）过审签核锚点及本轮检出的 3 项非阻断 P2 尾账清零清单；新立 B2/B3 连续执行单可直接授权不停等推进并保持原派单历史不变。

落位：`docs/`（AGENTS.md Layout 顶层白名单条目 docs）。

---

## 前置条件核对

| 项 | 要求 | 实测 |
|---|---|---|
| M3.1 独立复审 | APPROVED | 已通过，4 项 P0 全部清零 |
| M3.1 Commit | `3b6d04b` | 一致 |
| P2 尾账 | 3 项并入 Batch 2 | 已并入并清零（实际按实测扩到 4 项，见下） |

---

## 提交清单

| 批次 | Commit | 摘要 | 文件数 |
|---|---|---|---|
| Batch 2 | `7cc75ad` | `fix(m3.2): 治理 syncthing 测试无界等待并清零 3 项 P2 尾账` | 9 |
| Batch 3 | `a944ef4` | `feat(m3.3): 版本升至 2.0.0.0 并交付便携包与 Inno 静默安装脚本` | 16 |

两个提交均独立，均核对过 `git diff --cached --name-only`，均未混入禁列文件。

M3.3 完整 hash：`a944ef42cd6c618665688b66e26b6f8e24baf578`

---

## Batch 2（M3.2）

### 2-A 测试等待治理

**根因**：`TSyncthingProcess.StopMonitorThread` 对监控线程做**无界 `WaitFor`**。监控线程每轮 `Sleep(2000)`，且 Stop 分支会再次进入 `Start`（含 `CreateProcess`），任一环节卡住即把 Stop/Destroy 连同上层任务管理器一起拖死。这是全量门禁偶发整轮挂死的真实原因。

**处置**：改为轮询 `Finished`，窗口 `MONITOR_STOP_TIMEOUT_MS = 8000`（正常退出最多一个周期多一点，留两轮余量）；超时则放开 `FreeOnTerminate` 让线程自行释放，Stop 立刻返回，不再二次无界等待。Delphi 的 `TThread.WaitFor` 不接受超时参数（传参报 `E2034`），有界等待只能轮询。

**隔离实验（6 轮对照）**：

| 变体 | 结果 |
|---|---|
| `git stash` 全回退 | 3/3 全绿 |
| 仅补 `RemoteSyncPreparingFmt` 参数 | 2/2 全绿 |
| 两处齐备 | 2/2 失败（60.071s 打满 30s+45s 窗口） |
| 仅保留轮询 | 2/2 全绿 |

**`IsGuiAddressServed` 结论**：探针证明对 `127.0.0.1:<关闭端口>` 阻塞 `connect` 立即收到 RST（毫秒级），**回环地址根本不存在 SYN 重试**。因此非阻塞 connect 改造既无必要又有副作用（稳定破坏发现测试 3/3），已撤销并**恢复原版单行实现**。

**纪律遵守**：探针文件 `probe_discovery_backoff.py` 会创建第二个 syncthing 实例，违反「只使用一个 syncthing 实例」纪律，自查后**删除、未执行**。

**零孤儿进程**：测试后 `tasklist` 见 2 个 `syncthing.exe`（PID 22928 / 23244）。`Get-Process | Select StartTime, Path` 确认二者路径均为 `D:\Programs\Syncthing\syncthing-windows-amd64-v2.1.0\syncthing.exe`、启动时间 **2026/12/4 9:14**、父子关系成立 —— 属用户自建实例，**非本仓测试残留**。测试目录下无本仓 syncthing 进程。

**断言未删弱**：本轮未删除、未放宽任何既有断言。`docs/debt.md` 对应条目置为**已关闭**并附关闭结论。

### 2-B 3 项 P2 尾账（实测扩为 4 项）

**① en-US 重复键**：删除 `[CloudTask]` 的 `ProviderOneDrive`/`ProviderBaiduPan` 与 `[Main.UI]` 的 `CloudTasksTitle`/`CloudTaskListLoading`/`NoCloudTasksHint` 共 5 处同段重复键（保留语义位置正确的前一份）。两侧 `dups=0`，100% 键对称。

**② `langs/import_i18n.sql`**：按 `scripts/import_i18n_to_db.ps1` 同一解析口径重新生成（`段名.键名` 拼接、跳注释与空值），20 包 27980 条。旧文件生成于 2026-09-24，仍含 M3.1 已裁的 `QuickShare`/`ScreenShare`/`AntiTamper`/`HiDeepStory` 等段共 462 个键，与现行 1210 键语言包严重脱节。重生成后 **ini → SQL 无缺键（0）**；SQL 侧另有 177 个自身残留行（仅存在于旧 SQL，源码与语言包两端均已零引用），属 SQL 文件历史残留、不进入任何发布产物，记录备查未擅自改写。已纳入本次提交。

**③ zh-CN 英文值**：工单口径 100 处，**实测 339 处**，按实测执行。逐条判定后补译 315 处；24 处按专名/技术标识符保留英文（`Syncthing`/`S3`/`MinIO`/`OneDrive`/`WebDAV`/`AccessKey ID`/`SecretAccessKey`/`Bucket`/`ClientId`/`DriveId`/`Client ID`/`Client Secret`/`App Key`/`Secret Key`、`WebRTC Signaling URL`、`dynamic, tcp://192.168.1.x:22000`、`OmniSync - %s`、`%s | %s`、`%.0f%%`、`ID：%s`、状态灯 emoji、日志分隔线）。顺带清掉 12 处已失效的 `; TODO(zh-CN): 以下为英文兜底文本，待人工翻译` 注释。

**③ 附带修正（占位符与实参不一致）**：`Main.StatusBarFmt` 中文值只有 3 个 `%d`，而 `uMainForm.pas` 三处调用统一传 5 个实参（总任务/运行/暂停/在线设备/服务），补齐为 5 个占位符；`Main.UI.OverlayDropFilesFmt` 中文值多一个 `%s` 而英文只有 `%d`，两侧统一为 `%d`。修正后两侧 1210 键、`dups=0`、差集 0、**占位符集合逐键一致**。

**④ CLOSEOUT 台账**：WP01–WP04 更新为已通过（r3 批次）；M3.1 条目 5 处日志相对路径由裸文件名修正为 `../.tmp/wo-v2-ga/m3/...`。

### 2-C 门禁

| 项 | 结果 |
|---|---|
| Fast 阶段 | 410 发现 / **406 通过** / 4 忽略 / **0 失败 / 0 错误** |
| AgentIPC 阶段 | 9 / **9 通过** / **0 失败 / 0 错误** |
| `av_crash_log` 完整性对账 | 两阶段均「控制台与日志对账一致」 |
| 阶段总判 | `[TEST] Both gate phases passed.` |
| i18n 审计 | 20 包全 `OK`，73 个 Pascal 文件、871 键、`missing=0` `empty=0`；两侧各 1210 键，`Unused` 均 339 条（一致） |

原始日志：
- `.tmp/wo-v2-ga/m3/m3.2-tests.log`（EXIT=0）
- `.tmp/wo-v2-ga/m3/m3.2-i18n-audit.log`（EXIT=0）
- `.tmp/wo-v2-ga/m3/m3.2-i18n-sql-regen.log`
- `.tmp/wo-v2-ga/m3/m3.2-i18n-sql-diff.log`

### 2-D 过程记录：门禁三次转红的真实原因（供主控复核）

**第 3 次门禁 2 Failed**：`Expected [RemoteTask.SaveChanges] but got [保存更改]`、`[Local task row should be rendered]`。
根因：测试进程**没有导入语言包**——`Tests/DeepSyncTests.dpr` 主程序块只做 `TDUnitX.CheckCommandLine` + `CreateRunner`，不装 `GTranslateCallback`，故 `T('X')` 返回裸键名 `X`，只有 `Tr('X', 默认值)` 能拿到回落默认值。修复：断言全部改用 `Tr`。

**第 4 次门禁 1 Failed**：仍 `[Local task row should be rendered]`。
根因：`langs/zh-CN.ini` 的 `TaskPrefixLocal=[局域网] `（带尾随空格）经 `Tr` 取回长度为 8（含空格），但 `NameLabel.Text := Prefix + ATask.Name` 赋值后读回 `TLabel.Text` 得到 `[局域网]LAN Sync` —— **FMX 的 `TText` 在渲染时丢弃行尾空白**。写探针程序实测确认（`.tmp/wo-v2-ga/m3/probe/`，输出 `TLabel "[局域网]LAN Sync"`），不是断言写松。修复：断言改为 `Trim(Tr(键, 默认值)) + Name`。

两次修复均**只改断言取值方式，未降低断言强度**。

---

## Batch 3（M3.3）

### 3-A 版本与打包

**版本统一 `2.0.0.0`**：`DeepSync.dproj` 4 处（1 处主 `VerInfo_Keys` + 3 处配置覆盖）、`DeepSync.Agent.dproj` 1 处，全部由 `1.1.3.0` 升为 `2.0.0.0`；`scripts/package.ps1` 默认 `$Version`、`scripts/create_release.ps1` 示例同改。校验：`grep -c "1\.1\.3\.0"` = 0，`grep -c "2\.0\.0\.0"` = 4。二进制实测 `File=2.0.0.0 Product=2.0.0.0`。

**白名单扩为 7 项**（工单要求「服务安装/卸载脚本与便携说明」）：

| # | 源 | 包内路径 |
|---|---|---|
| 1 | `bin\DeepSync.exe` | `DeepSync.exe` |
| 2 | `bin\DeepSync.Agent.exe` | `DeepSync.Agent.exe` |
| 3 | `bin\sk4d.dll` | `sk4d.dll` |
| 4 | `bin\syncthing\syncthing.exe` | `syncthing\syncthing.exe` |
| 5 | `docs\README-portable.txt` | `README-portable.txt` |
| 6 | `scripts\install-agent-service.ps1` | `scripts\install-agent-service.ps1` |
| 7 | `scripts\uninstall-agent-service.ps1` | `scripts\uninstall-agent-service.ps1` |
| — | `langs\*.ini`（20 包） | `langs\` |

新增 5–7 的理由：原白名单只有 4 个运行文件，用户拿到 zip 后没有任何渠道知道服务怎么注册、怎么清干净、防火墙要放行什么。缺这三项，便携包不成立。

**`friend-test-20260409` 回退路径已移除**：原路径指向 `dist\DeepSync-friend-test-20260409-fix02-win64\...`，是一个与本发布列车无关的临时构建树。把陈旧归档当受控回退，会让 shipped fallback 静默偏离实际 staged 且被测试的 syncthing 版本。已在代码注释中写明：若日后重引入，必须来自仓库内、版本已钉死的 `vendor\syncthing\` 并在此登记。

**产物名修正为 `-portable.zip`**：`package.ps1` 与 `create_release.ps1` 同步改为 `DeepSync-$Version-win64-portable.zip`。免安装包与安装版（`DeepSync-<ver>-win64-setup.exe`）是两个不同交付物，名字里不标 portable 会让用户下错。`scripts\installer\build-installer.ps1` 按同一规则定位便携包，**改名必须三处同步**。

**强制校验全部保留**：
- PE `.debug` 节缺失校验（`Test-PeHasDebugSection` 读 COFF 节表）
- 敏感文件禁夹带扫描：`root.txt` / `*Config.db` / `.lic` / `*.dcu` / `*.rsm` / `*.log` / `*.bak`
- 版本资源核验、Release 配置核验、二进制新鲜度对账（对照 HEAD 提交时间）

### 3-B Inno Setup 安装脚本

**`scripts\installer\DeepSync-v2.iss`**（183 行，UTF-8 BOM + CRLF）：
- `[Setup]`：`AppId={{8E4B1A62-...}`、`DefaultDirName={autopf}\DeepSync`、`PrivilegesRequired=admin`、`ArchitecturesAllowed=x64compatible`、`MinVersion=10.0`、`OutputBaseFilename=DeepSync-{#AppVersion}-win64-setup`、`Compression=lzma2/max`、`SetupLogging=yes`
- `[Languages]`：`chinesesimplified` + `english`
- `[Files]`：8 条，源文件名**写死字面值不用宏** —— 构建脚本会解析本段与白名单做静态比对，宏会遮住真实文件名
- `[Run]`：用 `sc.exe`（不用 PowerShell，避开 ExecutionPolicy）执行 stop → delete → create → description → start
- `[UninstallRun]`：stop / delete，`RunOnceId` 分别为 `StopAgentService` / `DeleteAgentService`
- `[UninstallDelete]`：清理 `{app}\syncthing\config` 与 `{app}\syncthing\logs`
- `[Code]`：`ServiceExists` 经 WMI `Win32_Service` 查询；`CurStepChanged` 在 `ssInstall` 且非 `Silent` 且勾选 `installservice` 且服务已存在时弹 `{cm:ExistingServiceWarning}`（静默模式直接 `Exit`，不弹窗）

编码说明：`.iss` 含中文，必须 UTF-8 with BOM + CRLF，否则 Inno Setup 按 ANSI 代码页解析会乱码。

**`scripts\installer\build-installer.ps1`**（301 行，UTF-8 BOM + CRLF），7 段核验：
1. 安装脚本存在性
2. 版本一致性（`.iss` 的 `AppVersion`、两个 `.dproj` 的 `FileVersion=`/`ProductVersion=` 命中数、`package.ps1` 默认 `$Version`）
3. 服务名一致性（`.iss` 的 `ServiceName` vs `install-agent-service.ps1` 的 `$ServiceName`）
4. 从便携包解包到 `dist\installer-stage\DeepSync`
5. 7 项必需文件存在性 + `langs\*.ini` 数量 + 禁夹带反向断言
6. `[Files]` 段 `Source:` 提取与白名单前缀比对
7. 编译或静态核验分支

**ISCC.exe 检测结果：不存在。** 已尝试 `-IsccPath` 参数、PATH 环境变量、`C:\Program Files (x86)\Inno Setup 6\`、`C:\Program Files\Inno Setup 6\`、`D:\Programs\Inno Setup 6\`、注册表 `Inno Setup 6_is1`、磁盘递归扫描，全部无结果。

因此**本次未编译，安装包未生成**。脚本如实输出：

```
[WARN] 未找到 ISCC.exe（Inno Setup 编译器）。本次**未编译**，安装包未生成。
记录：
  - ISCC.exe 不存在，未执行真实编译。安装包未生成。
```

**未编造编译通过。** 只做静态核验，结果见 `m3.3-installer.log`（`INSTALLER_EXIT=0`，全部检查通过）：

```
[ OK ] 安装脚本存在: scripts\installer\DeepSync-v2.iss (9875 字节)
[ OK ] .iss AppVersion = 2.0.0.0
[ OK ] DeepSync.exe       FileVersion/ProductVersion 命中 4/4 处，均为 2.0.0.0
[ OK ] DeepSync.Agent.exe FileVersion/ProductVersion 命中 1/1 处，均为 2.0.0.0
[ OK ] scripts\package.ps1 默认版本 = 2.0.0.0
[ OK ] 服务名一致: DeepSyncAgent
[ OK ] 已从 DeepSync-2.0.0.0-win64-portable.zip 解包到 dist\installer-stage\DeepSync
[ OK ] 7 项必需文件 + langs\*.ini 共 20 个语言包
[ OK ] StageDir 无 root.txt / *.db / *.dcu / *.rsm / *.log / *.bak
[ OK ] 解析到 8 个 [Files] Source 条目
[ OK ] 所有 [Files] Source 均落在白名单内
```

**待主控/机主处置**：安装包的真实编译与 `/VERYSILENT` 静默部署实测，需在装有 Inno Setup 6 的机器上执行，或在 WP06 GA 终验中安排。本机当前不具备条件。

### 3-C 清理与全量存证

**旧打包脚本清理**（全仓检索确认零引用）：

| 文件 | 处置 | 理由 |
|---|---|---|
| `create_release.ps1`（根目录） | `git rm` | HEAD 2026-05-10，硬编码 v1.1.1 与 GitHub PAT 占位 |
| `package_release.ps1` | `git rm` | HEAD 2026-05-10，硬编码 1.1.1 与绝对路径 |
| `package_friend_test.ps1` | 删除（未跟踪） | 引用 `docs\friend-test-invite.md` 等已不存在文档 |

`scripts/create_release.ps1` 已确认为替代实现：`package_release.ps1`/`package_friend_test.ps1` 在其内零引用，`create_release.ps1` 仅在注释中出现。

**`html\assets\` 处置：判定留待官网单独立项，不删除。**

共 13 个文件（`app.js`、`style.css`、9 个屏享/快传 SVG、`logo.svg`、`hero.svg`）。全仓检索 `assets/` 引用数为 **0**，`html/` 下只有 `robots.txt` 与 `sitemap.xml` —— 引用这些资源的 HTML 落地页不在本仓库。删除无法从仓库内验证影响，按工单「或明确留待官网单独立项」执行后者。

**`DeepSync.dpr` 与 HEAD 一致**：`git diff --stat HEAD -- DeepSync.dpr` 空输出；`WriteLn`/`OutputDebugString`/`GDiagnostic`/`Diagnostic` 零命中，确认 0 诊断脚手架。

**全量存证结果**：

| 项 | 结果 | 日志 |
|---|---|---|
| `build_all.bat Release Win64` | 退出 0，`BUILD ALL SUCCESSFUL`，0 Error | `m3.3-build.log` |
| `bin\DeepSync.exe` | 42,161,152 字节，12:27:45 | — |
| `bin\DeepSync.Agent.exe` | 14,331,392 字节，12:27:53 | — |
| `run_tests.bat` 双阶段 | Fast 410/406/0/0，AgentIPC 9/9/0/0，完整性对账一致 | `m3.3-tests.log`（EXIT=0） |
| `i18n_audit.ps1` | 20 包全 `OK`，`missing=0` `empty=0` | `m3.3-i18n-audit.log`（EXIT=0） |
| `package.ps1` | `PKG_EXIT=0`，产物 44.5 MB | `m3.3-package.log` |
| 二进制无诊断标记审计 | 审计结论：通过 | `m3.3-binary-audit.log` / `-console.log`（EXIT=0） |
| SHA-256 | 见下 | `m3.3-package-sha256.log` |

**i18n 审计细节**（`m3.3-i18n-audit.log`）：`Pascal files scanned: 73`、`i18n keys referenced: 871`，20 包全部 `OK`，`missing=0` / `empty=0`。`en-US` 与 `zh-CN` 各 1210 键；两包 `Unused` 均 339 条且内容一致（属 M3.1 已裁减功能的历史词条，非缺损）。

**二进制审计细节**（`m3.3-binary-audit.log`）：两个 exe 均 `文件版本 = 2.0.0.0`、`无 PE .debug 节（Release 构建）`；5 项诊断标记 `GDiagnosticTrace` / `DEBUG_BUILD_BANNER` / `D:\_Progs\` / `probe_` / `TO-DO-DIAG` 全部 `[ OK ] 未出现`；`OutputDebugString` 为 `[NOTE]`（Delphi RTL 自带，非我方脚手架）。结论行：`审计结论: 通过（无 PE .debug 节，无诊断脚手架残留，版本号一致）`。

---

## 产物与哈希

**便携包**

```
路径     : dist\DeepSync-2.0.0.0-win64-portable.zip
大小     : 46,648,324 字节
SHA-256  : 232D1628494F29A40D4DCEE7077CF57D38DB2C3CFCAADA868615D91543746491
生成时间 : 2026-12-05 12:33:40
```

**包内清单**（28 项，无白名单外文件）：

```
DeepSync.exe                        42,161,152
DeepSync.Agent.exe                  14,331,392
sk4d.dll                            21,805,600
syncthing\syncthing.exe             34,802,944
README-portable.txt                      4,971
scripts\install-agent-service.ps1        8,029
scripts\uninstall-agent-service.ps1      3,477
langs\*.ini × 20                    (54,849 – 109,067)
```

**明确不发货**（设计如此）：`root.txt`（DeepBase `CreateRootTxt` 首运行写入 EXE 目录）、`*Config.db`（`DoLocateConfigDB` 自动创建 + `CreateSchema(IF NOT EXISTS)`；发货会把 `Licensing.DeviceId` 克隆给每个客户）、`*.dcu`、`*.rsm`、`*.log`、`DeepSync.Scan.exe`。

**安装包**：**未生成**（本机无 `ISCC.exe`）。脚本已就绪，静态核验全通过。预期产物名为 `dist\DeepSync-2.0.0.0-win64-setup.exe`。

---

## 硬性禁令遵守情况

| 禁令 | 结果 |
|---|---|
| 不混入 `Tests/DeepSync.Scan.dpr` | ✅ 未暂存，仍为工作区未提交修改 |
| 不混入 `Tests/uScanCli.pas` | ✅ 同上 |
| 不混入 `Tests/TestScanCli.pas` | ✅ 同上 |
| 不混入 `Tests/build_scan*.bat` | ✅ 未暂存（删除状态保留在工作区） |
| 不混入 `Tests/spw_gates/*` | ✅ 同上 |
| 不混入 `bugfix.md` | ✅ 同上 |
| 不混入 `docs/CHANGELOG.md` | ✅ 同上 |
| `.pas`/`.dpr`/`.inc`/`.ps1`/`langs/*.ini` 为 UTF-8 with BOM | ✅ 逐文件校验通过 |
| `.bat` 纯 ASCII 无 BOM | ✅ 本轮未新增/修改 `.bat` |
| `.iss` UTF-8 BOM + CRLF | ✅ 183 行全 CRLF |
| 不清理 `.tmp/wo-v2-ga/` | ✅ 全部日志原位保留 |
| 不关闭总工单 | ✅ CLOSEOUT 仍为 OPEN |
| 不宣告封版 | ✅ 未宣告 |
| 不自动对外发布 | ✅ 未发布，未 push |

---

## 遗留与风险

1. **安装包未真实编译**（风险等级：中）。本机无 `ISCC.exe`。静态核验只能证明 `.iss` 结构、版本、服务名、文件清单与白名单一致，**不能证明 Inno 编译通过，也不能证明 `/VERYSILENT` 静默部署行为正确**。建议在装有 Inno Setup 6 的环境补一次真实编译 + 静默安装/卸载实测，或在 WP06 GA 终验中安排。

2. **`import_i18n.sql` 有 177 条历史残留行**（风险等级：低）。仅存在于 SQL 文件，源码与语言包两端均已零引用，不进入任何发布产物。已记录备查，未擅自改写。

3. **`html\assets\` 未清理**（风险等级：低）。引用方不在本仓库，需官网项目单独处置。

4. **两处文档改动未纳入本次提交**（非本轮范围）：`docs/CHANGELOG.md` 与 `docs/WO-20261031-DeepSync-AUTOFIX-DIFF-开发甲-请求审核报告.md` 在工作区有修改，属其他工作的在途变更，按禁令未暂存。

5. **`DeepSync.res` / `DeepSync.Agent.res` 随版本号更新**（说明，非风险）。`.res` 是编译产物但被仓库跟踪，`VerInfo_Keys` 变更后随之更新，属预期行为。

---

## 环境事实备查

- 编译器：Delphi 13.1（BDS 37.0），`scripts/env/delphi-13.1.bat`
- 构建：`build_all.bat [Release|Debug] [Win64|Win32]`
- 测试门禁：`run_tests.bat`，Fast 阶段实参 `-e:Subprocess,CrossProcess,SlowIntegration`，AgentIPC 阶段 `-i:Subprocess`
- **纠正（2026-12-05 主控追问后复核）**：早前本报告写「不含 `SyncthingIntegration`」并暗示该类别未执行，**这是错误表述**。代码注释 `Tests/TestSyncthingManagement.pas:23-25` 明确写着该类别当前不在 Fast 排除列表里、因此**随 Fast 阶段执行**。DUnitX 结果 `bin/Win64/Debug/dunitx-Fast.xml` 实证：`Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync` `executed="True" result="Success" time="17.954"`。详见报告末尾「单例纪律复核」节。
- syncthing：用户自建实例位于 `D:\Programs\Syncthing\syncthing-windows-amd64-v2.1.0\`，2026-12-04 09:14 启动，与本仓测试无关
- **FMX `TText` 渲染丢弃行尾空白** —— 任何断言 UI `Text` 的用例，前缀类文案必须 `Trim` 后再比对

---

## 单例纪律复核（2026-12-05 主控追问后补）

主控追问「不要单独拉 syncthing，就使用一个单例」。经静态核查，须纠正前述表述并如实披露：

**事实**

1. `Test_PrivateDiscovery_TwoClientsDiscoverConnectAndSync`（`Tests/TestSyncthingManagement.pas:823`）在 922–943 行与 1005–1006 行**并发启动 ProcA / ProcB 两个 syncthing 实例**——私有发现需要两个对端，单实例在语义上无法验证「对端被发现」。
2. 两实例各自经 `CreateIsolatedSyncthingExe`（第 98–106 行）`TFile.Copy` 一份 syncthing.exe 到 `DataPath\a\syncthing-bin\` 与 `DataPath\b\syncthing-bin\`，独立 config、独立端口；本轮 M3.2 与 M3.3 的两次 Fast 门禁**都执行了它**，DUnitX XML 实证 `executed="True" result="Success" time="17.954"`。
3. 这两个实例在用例内 `ProcA.Stop` / `ProcB.Stop` 优雅关闭，随后 `DeleteTreeWithRetry` 断言临时目录确实被删除；测试后未观察到本仓遗留的 syncthing 进程。用户 09:14 自建的那两个进程与本仓测试无关。

**我本轮的行为**

- 排障探针 `probe_discovery_backoff.py` 会拉起额外实例，**自查后删除、未执行**。
- 没有手工启动任何 syncthing，没有动过用户自建实例，没有额外拷贝 syncthing.exe。
- 但门禁本身按既有设计跑了双实例用例，我此前把它描述为「不含 `SyncthingIntegration`」是错误表述，特此纠正。

**主控裁决与落地（2026-12-05）**

机主未选 A/B/C，另给明确指令：**不放临时目录，改在开发目录下两个不同目录打开，不要删除，然后继续测试**。已按指令落地：

- `Tests/TestSyncthingManagement.pas` 8 处 `TPath.GetTempPath` 全部改为固定路径 `out\syncthing-live\<用例>\`；双实例分别在 `private-discovery\a` 与 `private-discovery\b`。
- 测试结束**不再删目录**：config.xml、cert.pem/key.pem、exe 副本全部保留，现场可直接打开复核；`out/` 已被 .gitignore 覆盖，不污染仓库。
- 每轮开始只清三类信号文件（就绪标记 / append 日志 / 同步样本），否则固定目录复用会让上一轮残留造成假绿。这是保留现场与保持测试真实性之间的必要边界。
- 连续 2 轮完整门禁全绿（406 + 9，0 失败 0 错误）：[r2](../.tmp/wo-v2-ga/m3/m3.4-tests-fixedpath-r2.log)、[r3 复跑](../.tmp/wo-v2-ga/m3/m3.4-tests-fixedpath-r3-repeat.log)。首轮 r1 因漏改跨单元引用 `DeleteTreeWithRetry` 编译失败，已修复并保留失败记录 [r1](../.tmp/wo-v2-ga/m3/m3.4-tests-fixedpath-r1.log)。
- 现场核实：`out/syncthing-live/` 下 a/b 与 config/证书/exe 全部在；进程核对仅见机主 12-04 09:14 自建的两个 syncthing 实例，本仓目录零残留。

---

## 回报

Batch 2 与 Batch 3 均已独立提交，机器可判验证全部完成并留证：

- Batch 2：`7cc75ad`，双阶段门禁 406 + 9 全绿，i18n 20 包全 OK，3 项（实测 4 项）P2 尾账清零
- Batch 3：`a944ef4`，Release 重建 0 Error，双阶段门禁复跑全绿，二进制审计通过，便携包 `232D1628…` 已产出

**申请主控进入 WP05 终审。** 安装包真实编译因本机无 Inno Setup 未执行，已在报告中如实标注，未编造编译结论。请主控裁决是否要求补编译环境，或并入 WP06 GA 终验。
