# WO-20261125-DeepSync-V2-001｜v2.0 大瘦身：非核心模块裁剪、死代码清零与仓库卫生

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261125-DeepSync-V2-001` |
| **提出日期** | 2026-11-25（Asia/Shanghai） |
| **派单对象** | 开发甲（其他 AI 执行开发） |
| **主控 / 审核人** | 主控审阅 AI（完成后提交主控逐项核验，未经审核通过不得启动下一单） |
| **前置依赖** | 无（本单为 v2.0 转型第一单） |
| **目标** | 聚焦 Windows 混合文件同步（本地/SMB + Syncthing + S3/MinIO），彻底裁剪屏享/远控/快传/4 个消费云盘与全部孤立死代码，构建目标由 3 EXE 收敛为 2 EXE（`DeepSync.exe` + `DeepSync.Agent.exe`），并清零仓库 1.5GB 脏产物 |
| **遵循规范** | 1) `AGENTS.md`（连续执行纪律、Gate 0、Layout 白名单、`.tmp/` 纪律、非睿智轻量门禁 G1–G5）<br>2) `D:\_Progs\05docs\delphi程序开发约定指南.md`（v3.2）<br>3) `D:\_Progs\02Business\DeepBase\docs\00.quickstart.AI集成总览-ai-one-file.md`（2026-11-25） |

---

## 0. 范围全景与红线边界

### 0.1 明确禁止误删清单（红线，违反即打回）
- `src\core\uQRCode.pas` — 被 `uUpgradeForm.pas:131,592`（支付码）与 `uSettingsForm.pas:1088`（Syncthing 设备码）调用，**必须保留**（缺陷留待 WO-004 修复）。
- `src\core\uNetworkResilience.pas` — 被 `uSyncthingAPI.pas:156,1344,1362` 调用，**必须保留**。
- `src\core\uS3Client.pas`、`src\core\uS3SyncProvider.pas` — S3/MinIO 同步核心，**必须保留**。
- `src\forms\uSyncHistoryForm.pas` — 暂保留待 WO-004 接入内网审计日志界面（若当前编译无阻断，勿删）。
- `webrtc\` 目录 — 属独立静态资源，**本单不删**（先确认是否与外部脚本共用，记录到交付报告即可）。

### 0.2 彻底删除清单（均已核实对本地/SMB/Syncthing/S3 核心同步零依赖）

1. **屏幕共享 + ScreenAgent 整栈**
   - 工程文件：`DeepSync.ScreenAgent.dpr`、`DeepSync.ScreenAgent.dproj`（及对应 `.res` 如有）
   - Agent：`src\agents\uScreenAgentHost.pas`
   - Core：`src\core\uAdaptiveEncoder.pas`、`uAudioCapture.pas`、`uScreenCapture.pas`、`uScreenCursorOverlay.pas`、`uScreenShareClient.pas`、`uScreenShareProtocol.pas`、`uScreenShareServer.pas`、`uScreenViewerRuntime.pas`、`uSyncScreenShare.pas`、`uSyncthingRelay.pas`、`uSyncthingRelayProtocol.pas`
   - Forms：`src\forms\uScreenShareForm.pas/.fmx`、`uScreenShareToolbarForm.pas`、`uScreenViewerForm.pas/.fmx`
2. **P2P 打洞与远程代理隧道**
   - Core：`src\core\uP2PConnection.pas`、`uP2PSignalingRuntime.pas`、`uSTUNClient.pas`、`uRemoteProxyTunnel.pas`、`uP2PScreenShare.pas`
3. **快传（QuickShare）整栈**
   - Core：`src\core\uQuickShareManager.pas`、`uQuickShareCrypto.pas`、`uSoundNotification.pas`、`uThumbnailGenerator.pas`
   - Forms/Frames：`src\forms\uQuickShareForm.pas/.fmx`、`src\frames\uFrameQuickTransmit.pas/.fmx`
4. **4 个消费级网盘与 OAuth 占位栈**
   - Core：`src\core\uAliyunDriveClient.pas`、`uBaiduPanClient.pas`、`uOneDriveClient.pas`、`uGoogleDriveClient.pas`、`uOAuthPKCE.pas`
   - Forms：`src\forms\uCloudPathBrowserForm.pas`
5. **孤立死单元与假加密/VCL 污染单元**
   - Core：`src\core\uConflictManager.pas`、`uConnectionManager.pas`、`uGlobalHotkeys.pas`、`uHealthCheck.pas`、`uParallelTransfer.pas`、`uTCPTransfer.pas`、`uTransferProtocol.pas`、`uWebDAVClient.pas`、`uBasicProtection.pas`、`uAntiTamperPackage.pas`
   - Frames：`src\frames\uFrameOverlayBase.pas/.fmx`

---

## 1. 实施任务清单（顺序执行，每步验证编译）

### R1｜工程与构建脚本收敛（3 EXE → 2 EXE）
- `DeepSync.dpr`（L41–42, L61–62, L64–69, L71–75）与 `DeepSync.dproj`：移除上述全部已删单元；同时清除 `DeepSync.dproj` `DCC_UnitSearchPath` 中误挂的 `..\DeepBase\VCL`（遵守 `00.quickstart` §3 FMX 工程禁挂 VCL 路径约束）。
- `build_all.bat`（L45, L60–63）：`PROJECTS` 移除 `DeepSync.ScreenAgent.dproj`，仅构建 `DeepSync.dproj` 与 `DeepSync.Agent.dproj`。
- `scripts\package.ps1`（L63, 85, 141, 192, 214）与 `package_friend_test.ps1`：移除 `DeepSync.ScreenAgent.dproj` / `.exe` 打包项。
- `run_tests.bat`（L71）：移除 `UNIT_PATHS` 中的 `%DEEPBASE_ROOT%\VCL`。

### R2｜留存源码精确解耦（删死分支与失效符号）
按模块清理留存单元对被删模块的引用（严禁破坏本地同步 / Syncthing 远程同步 / S3-MinIO 同步）：
1. **屏享与 ScreenAgent 解耦**：
   - `src\core\uAgentSupervisor.pas`（移除 `ScreenAgent` 启动、轮询与命令转发分支）；
   - `src\core\uOmniIPC.pas`（L16–17 及屏享命令/事件常量）；
   - `src\core\uDeepSyncUnlock.pas`（移除 `SCREENSHARE_*`、`GetCursorLimit`、`IsCursorLimitExceeded` 及 `QUICKSHARE_*`、`GetHistoryLimit`、`GetFileSizeLimit`、`IsFileSizeExceeded`）；
   - `src\forms\uMainForm.pas`、`src\frames\uFrameDeviceCard.pas/.fmx`（移除屏享、快传、Overlay 按钮/事件/日志页签与 RemoteProxy 状态栏逻辑）；
   - `src\forms\uStatusPanelForm.pas` / `src\frames\uStatusPanelFrame.pas`（移除快传三按钮与拖拽快传，仅保留同步状态或精简）；
   - `src\forms\uSettingsForm.pas`（移除 QuickShare、RemoteProxy 设置区块与 `uQuickShareCrypto`/`uRemoteProxyTunnel` 引用）；
   - `src\core\uAppConfig.pas`（移除 `TQuickShareConfig`）。
2. **4 个消费云盘解耦（仅留 S3/MinIO）**：
   - `src\core\uCloudStorageInterface.pas`、`uCloudStorageFactory.pas`、`uTaskContracts.pas`、`uTaskManager.pas`（L303–306, 2905–2914, 3011–3028, 4578–5733）、`src\agents\uAgentHost.pas`（L716–723, 842–848, 1114–1120）、`src\core\uAgentSnapshotStore.pas`（L693–699）、`src\forms\uNewCloudTaskForm.pas`（L17–18, 674–1129）、`src\forms\uMainForm.pas`（L5239–5263）。
3. **死符号与 VCL 污染清理**：
   - `src\core\uSyncDatabase.pas:16`：从 `uses` 移除 `uBasicProtection, uAntiTamperPackage`；
   - `src\core\uTaskManager.pas:272,3998`：删除无生产调用的死方法 `CancelTask`（同步删 `Tests\TestTaskManager.pas:1207` 死用例）；
   - `src\core\uSyncEngine.pas:52`：删除无引用的 `TFileSyncContext`；
   - `src\core\uDatabaseConfig.pas:25,50-56`：删除无引用的 `IsSyncLocalProgram`。

### R3｜测试集同步裁剪（严禁弱化留存功能断言）
- 删除纯测被裁模块的独立 `.dpr`：`Tests\TestScreenShare_Full.dpr`、`Tests\TestScreenShare_Standalone.dpr`。
- 从 `Tests\DeepSyncTests.dpr` 移除并删除 11 个纯测被裁模块的单元：`TestScreenShare.pas`、`TestScreenShareBridgeProcessHelper.pas`、`TestScreenViewerRuntime.pas`、`TestScreenCapture.pas`、`TestQuickShareManager.pas`、`TestThumbnailGenerator.pas`、`TestRemoteProxyTunnel.pas`、`TestP2PProcessHelper.pas`、`TestRelayAcceptanceHelper.pas`、`TestTCPTransfer.pas`、`TestParallelTransfer.pas`。
- 精准裁剪 7 个混合测试单元（只删被裁模块分支，**100% 保留** Agent、Local/Remote Sync、S3/MinIO、MainForm、NetworkResilience 等有效断言）：
  - `Tests\TestAgentIPC.pas`（移除 9 个 ScreenAgent/ScreenViewer 用例，保留全部 Agent IPC 用例）；
  - `Tests\TestAgentIPC_Smoke.dpr`（移除 ScreenAgent smoke 段，保留 Agent smoke）；
  - `Tests\TestUIForms.pas`、`TestCloudStorage.pas`、`TestIntegration.pas`、`TestCompatibility.pas`、`TestStress.pas`、`TestUserBehavior.pas`。

### R4｜仓库卫生清理（落实 `AGENTS.md` 2026-10-30 纪律）
- 清理仓库根目录未跟踪的历史临时构建日志（`_baseline_build.log`、`_build_*.log`、`_test_*.log`、`_gate.log`、`build*.log`、`_boa.txt`、`_build_temp.*`）、0 字节异常文件（`37.0(Delphi`、`NOT`、`Release`、`c -l` → 78` 等）、45.7MB 历史包 `DeepSync_v1.1.1-dev_20260505.zip` 及 27 个 `.db.backup.*` 文件；
- 清理 `data\agent-runtime-old-pre0275.log`（1.29GB）与 `Tests\DeepSyncTests.rsm`（124.7MB）及 `src\` 内残留的 98 个散落 `.dcu`；
- 核对 `.gitignore` 覆盖 `.tmp/`、`*.log`、`*.rsm`、`*.dcu`、`*.db.backup.*`、`bin/`、`Win64/`、`__history/`、`__recovery/`，并确保目录无残留 `git worktree` 悬空登记。

---

## 2. 硬约束

1. **编码铁律**：所有修改的 `.pas` / `.dpr` / `.ps1` 保持 UTF-8 with BOM；`.bat` 保持**纯 ASCII 无 BOM**（中文 `REM` 不含 ASCII `"`）。
2. **耦合提交铁律**：修改 `.pas` 与对应 `.fmx` 必须成对提交，保证每个 Commit 均可独立编译运行。
3. **禁止假绿与越界**：不得通过注释/放松留存功能断言来凑测试通过；范围外问题写入 `docs/debt.md`，不在本单夹带重构。
4. **证据留痕（G1–G5）**：所有构建、测试、grep 检查的原始输出必须保存至 `.tmp/wo-v2-001/` 并在报告中给出文件索引（本单验收通过并合并后，再按 `.tmp/` 纪律清理）。

---

## 3. 验收标准（主控审核逐项核验）

- [ ] `build_all.bat Release Win64` 仅编译 2 个目标（`DeepSync.exe`、`DeepSync.Agent.exe`），0 Error、0 新增 Warning、0 `W1057`/`W1058`；原始日志存档 `.tmp/wo-v2-001/build_release.log`。
- [ ] `run_tests.bat` 通过，`av_crash_log.txt` 含 `=== TESTING ENDS: X passed, 0 failed, 0 errored ===` 且 `check_test_integrity.py` 通过；原始日志存档 `.tmp/wo-v2-001/test_run.log`。
- [ ] 静态校验存档 `.tmp/wo-v2-001/static_audit.log`：
  - 全仓 `src/` 对已删单元引用 = 0；
  - 全仓 `src/` 对 `Vcl.` 引用 = 0；
  - `uQRCode.pas`、`uNetworkResilience.pas`、`uS3Client.pas`、`uS3SyncProvider.pas` 完整留存且可编译；
  - `git status --short` 干净无脏日志/临时产物。
- [ ] 报告内含 **测试集变化四要素**（基线数 / 删减明细与理由 / 最终数 / 无留存功能断言被弱化证明）。

---

## 4. 交付物

- 完工报告：`docs/WO-20261125-DeepSync-V2-001-开发甲-完工报告.md`
- 证据目录：`.tmp/wo-v2-001/`（含 `build_release.log`、`test_run.log`、`static_audit.log`、`git_diff_stat.txt`）
