# WO-20261204-DeepSync-GA-WP03A-REWORK｜WP03-a 命名管道大消息修复退回重修与候选重冻结（开发甲）

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261204-DeepSync-GA-WP03A-REWORK` |
| **签发日期** | 2026-12-04（Asia/Shanghai） |
| **派单对象** | **开发甲**（本轮无开发乙） |
| **签发人** | 主控 AI |
| **关联台账** | [`WO-20261202-DeepSync-GA-CLOSEOUT.md`](WO-20261202-DeepSync-GA-CLOSEOUT.md)、[`WO-20261128-DeepSync-V2-GA-MASTER.md`](WO-20261128-DeepSync-V2-GA-MASTER.md) |
| **前置审核结论** | **退回重修（REJECTED）**；`E3049855…` / `A9CCBE4B…` 批次作废，**暂不安排**管理员离屏实测窗口 |

---

## 1. 主控审核检出缺陷（必须全部清零）

### P0-1：`ReadPipeMessage` 修复语义写反，>4096B 消息必抛 `EOSError(234)`
- **位置**：`src/core/uNamedPipeJsonTransport.pas` L289–318。
- **本机内核实测证据**（`PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE`，7500B 消息 / 4096B 缓冲区）：
  - 第 1 次 `ReadFile`：`ok = 0 (FALSE)`，`BytesRead = 4096`，`GetLastError = 234 (ERROR_MORE_DATA)`
  - 第 2 次 `ReadFile`：`ok = 1 (TRUE)`，`BytesRead = 3404`，`GetLastError = 234`（**成功时 Win32 不清零 `LastError`**）
- **原代码真实错因**：原实现仅在 `ReadFile` 返回 `TRUE` 分支拼接，导致第 1 次返回 `FALSE + ERROR_MORE_DATA` 时**直接丢弃前 4096 字节**，只拼入末尾 3397 字节（与坏响应缺头尾全完全吻合）。
- **本次修改引入双重致命 Bug**：
  1. L306–307 `if not ReadFile(...) then RaiseLastOSError;` —— 任意 >4096B 消息在第 1 块即因 `ERROR_MORE_DATA` 抛出 `EOSError(234)`，直接彻底失败；
  2. L310 `MoreData := GetLastError = ERROR_MORE_DATA;` —— 即使不抛错，第 2 块返回 `TRUE` 时 `GetLastError` 仍残留 `234`，导致 `MoreData` 恒真并多读一次阻塞/报错。
- **附加告警**：L312 `OldLen + BytesRead` 新增编译警告 `W1024 Combining signed and unsigned types - widened both operands`（见 `.tmp/wo-v2-ga/m2/closeout-tests-r2.log:49`），违反 0 新增警告门禁。

### P0-2：未补单元测试（违反 TDD），且未用 Delphi 侧实测大响应
- `Tests/TestNamedPipeJsonTransport.pas` 仅测短消息，未覆盖 `>4096B` 分块读取路径，致使完全不可用的修复在全量测试中蒙混过关。

### P0-3：Release 候选 `bin\DeepSync.exe` 编入了 193 行未清理的诊断脚手架
- **实测证据**：工作区 `DeepSync.dpr` 存在未提交的 193 行诊断改动（`DbgMark` / `dbg-markers.log` / `dump-form-tree` / `before-resolve-lang`），已直接编译进 2026-12-04 11:28 重建的 `bin\DeepSync.exe`（UTF-16 字符串命中 `dbg-markers.log=True`、`dump-form-tree=True`、`before-resolve-lang=True`），与汇报声称"所有诊断日志、自动触发开关已从产品代码移除"不符。

### P1-1：构建证据缺失且交接提示词哈希失步
- `.tmp/wo-v2-ga/m2/closeout-release.log` 时间戳仍为 `2026-12-02 18:21:38`，未留存 2026-12-04 重建原始日志（违反门禁 G2）。
- `docs/GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md` 边界 2 仍为旧哈希（`DCB6D516…` / `E460F888…`），未与 `closeout-hashes.log` 同步。

---

## 2. 执行要求（开发甲严格按序实施）

### 步骤 1：先补失败单测，再修 `ReadPipeMessage`（TDD）
1. 在 `Tests/TestNamedPipeJsonTransport.pas` 新增覆盖以下场景的单元测试（须落入 `Fast` 门禁）：
   - `= 4096` 字节精确边界消息往返；
   - `> 8192` 字节多块响应（≥3 块，含跨 4096 字节边界的 UTF-8 中文 JSON，模拟 `agent.history.list` 27+ 条记录），断言 `TNamedPipeJsonClient.Call` 完整还原且字节/内容逐一匹配；
   - `> 4096` 字节大请求 + 大响应双向往返；
   - 确认先跑能复现当前实现的 `EOSError(234)` 失败，再应用修复转绿。
2. 修复 `src/core/uNamedPipeJsonTransport.pas::ReadPipeMessage`：
   - `ReadOk := ReadFile(APipe, Chunk[0], Length(Chunk), BytesRead, nil);`
   - 若 `ReadOk`：`MoreData := False;`（绝不读取残留 `GetLastError`）；
   - 若 `not ReadOk`：
     - `LastErr := GetLastError;`
     - `LastErr = ERROR_MORE_DATA`：`MoreData := True;`（必须保留本次 `BytesRead` 并追加到 `Buffer`）；
     - `LastErr = ERROR_BROKEN_PIPE` 且 `Length(Buffer) = 0` 且 `BytesRead = 0`：干净退出返回 `''`；若已读入部分数据（`Length(Buffer) > 0`）则 `RaiseLastOSError(LastErr)`（fail-closed，禁返回半截消息）；
     - 其他错误码：`RaiseLastOSError(LastErr)`；
   - `SetLength(Buffer, OldLen + Integer(BytesRead));` 消除 `W1024`；保留文件 UTF-8 with BOM。

### 步骤 2：隔离 `DeepSync.dpr` 诊断脚手架并重建干净 Release 候选
1. 备份当前工作区 `DeepSync.dpr` 未提交 diff 至 `.tmp/wo-v2-ga/m2/preexisting-DeepSync.dpr.patch`，随后恢复 `DeepSync.dpr` 至 `HEAD`（确认 `git diff DeepSync.dpr` 为空）。
2. 执行 `build_all.bat Release Win64`，将完整原始构建输出存档为 `.tmp/wo-v2-ga/m2/closeout-release-r3.log`，确认退出码 0、0 Error、`uNamedPipeJsonTransport.pas` 0 新增 `W*` 警告。
3. 对新产出的 `bin\DeepSync.exe` 做二进制字符串审计（检查 `dbg-markers.log`、`dump-form-tree`、`before-resolve-lang` 必须全部为 `False`），结果存档为 `.tmp/wo-v2-ga/m2/closeout-bin-audit-r3.log`。

### 步骤 3：全量双阶段门禁 + 重冻结 + 同步文档
1. 执行 `run_tests.bat`（Fast + AgentIPC 双阶段），原始输出存档 `.tmp/wo-v2-ga/m2/closeout-tests-r3.log`，确认新增单测计入总数、0 Failed / 0 Errored、两阶段 `av_crash_log` 完整性对账一致。
2. 备份 `.tmp/wo-v2-ga/m2/closeout-hashes.log` 为 `closeout-hashes.log.pre-refreeze-20261204-r3`，计算并写入新四产物 SHA-256 至 `.tmp/wo-v2-ga/m2/closeout-hashes.log`（复核与盘上一致）。
3. 同步更新以下文件中的根因说明（按真实 Win32 语义纠偏）与 r3 新哈希/日志指针：
   - `docs/WO-20261202-DeepSync-GA-CLOSEOUT.md`
   - `docs/GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md`（边界 2 四产物 SHA-256）
   - `.tmp/wo-v2-ga/m2/WP03a-DEFECT-ROOTCAUSE.md`
   - `.tmp/wo-v2-ga/m2/live/history-ui/run-wp03a-r2.ps1`

### 步骤 4：独立精确提交并回交主控复审
1. 全部门禁与自检绿灯后，**仅**暂存本次受控文件做一次独立原子提交：
   - `src/core/uNamedPipeJsonTransport.pas`
   - `Tests/TestNamedPipeJsonTransport.pas`
   - `docs/WO-20261202-DeepSync-GA-CLOSEOUT.md`
   - `docs/GA-CLOSEOUT-M2-LIVE-TEST-PROMPT.md`
2. 提交前核对 `git diff --cached --name-only`，**严禁混入**工作区历史遗留脏文件（`Tests/DeepSync.Scan.dpr`、`Tests/uScanCli.pas`、`Tests/TestScanCli.pas`、`Tests/spw_gates/*`、`bugfix.md`、`docs/CHANGELOG.md` 等）。
3. **停止并回报主控**：提交 commit hash、新四产物 SHA-256、新增单测名与双阶段计数、`closeout-release-r3.log` / `closeout-tests-r3.log` / `closeout-bin-audit-r3.log` 路径。

---

## 3. 硬性禁令

- 本工单**不授权**桌面点击、抓包或服务安装/卸载；待主控复审通过 r3 候选与提交后，再由机主批复 10 分钟离屏管理员窗口重跑 WP02 / WP03-a / WP03-b。
- 不得关闭 M2，不得启动 M3，不得修改无关历史脏文件。
