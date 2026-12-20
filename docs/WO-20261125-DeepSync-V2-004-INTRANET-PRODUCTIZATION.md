# WO-20261125-DeepSync-V2-004｜公用免费版 + 纯离线内网/专业版商品化闭环

| 字段 | 内容 |
|---|---|
| **工单号** | `WO-20261125-DeepSync-V2-004` |
| **提出日期** | 2026-11-25（Asia/Shanghai） |
| **派单对象** | 开发甲（其他 AI 执行开发） |
| **主控 / 审核人** | 主控审阅 AI |
| **前置依赖** | **`WO-20261125-DeepSync-V2-003` 经主控审核通过** |
| **目标** | 基于同一代码库、同一安装包实现「公用免费版引流 + 专业版/纯离线内网版买断」完整闭环：纯离线零外联锁死模式、离线 RSA `.lic` 授权与 14 天试用、修复 QR 码不可扫与商业化漂移、交付内网运维四件套及静默/绿色发布包 |
| **遵循规范** | `AGENTS.md`（Gate 0、G1–G5）、`delphi程序开发约定指南.md`（v3.2 §4/§5/§7/§14/§16.8）、`DeepBase\docs\00.quickstart.AI集成总览-ai-one-file.md` |

---

## 1. 产品版本矩阵（单一二进制 + 离线 `.lic` 开关，零代码分叉）

| 能力项 | 公用免费版（个人非商用） | 专业版（买断） | 内网企业版（买断） |
|---|---|---|---|
| 本地/SMB/USB 实时&定时同步 + 延迟删除防误删 | ✅ 开放 | ✅ 开放 | ✅ 开放 |
| Syncthing 局域网 / P2P 同步（含单向只读） | ✅ 开放（基础任务额度） | ✅ 无限制 | ✅ 无限制 |
| S3 / MinIO 兼容对象存储同步 | 🔒 引导升级 | ✅ 开放 | ✅ 开放 |
| **纯离线零外联模式（Air-Gapped）** | 🔒 可一键试用 14 天 | ✅ 开放 | ✅ **默认锁死开启** |
| Windows 服务无人值守 / 静默安装 | 🔒 | 🔒 | ✅ 开放 |
| 配置加密导出 / 一键批量导入 | 🔒 | ✅ 开放 | ✅ 开放 |
| 同步审计日志导出（UTF-8 CSV） | 🔒 | 🔒 | ✅ 开放 |
| 内网自建发现/中继配置模板（`stdiscosrv`/`strelaysrv`） | 🔒 | 🔒 | ✅ 开放 |

---

## 2. 实施任务清单

### R1｜纯离线零外联锁死模式（Air-Gapped Mode，可过内网抓包验收）
- 在 DB1 配置与授权状态中增加 `Network.AirGappedMode`（内网企业版授权激活或开启 14 天内网试用时生效）：
  1. 启动或配置 Syncthing 时，强制将其配置设为：`globalAnnounceEnabled = false`、`relaysEnabled` 仅在显式配置合法私网中继时为 `true`（否则 `false`）、`natEnabled = false`、`urAccepted = -1`、`autoUpgradeIntervalH = 0`，仅保留 `localAnnounceEnabled = true`（及用户手工配置的内网私有发现/中继地址）；
  2. 客户端层硬拦截所有外网 HTTP 请求（禁止请求 `deepkit.top`、版本检查、在线激活、在线公告），且不依赖公网校时。
- **验收测试**：单测 + 真实抓包/连接监控验证——开启 Air-Gapped 模式运行 3 分钟（含启停与同步），发往非回环/非局域网地址的 TCP/UDP 外联数 = **0**。

### R2｜纯离线 RSA `.lic` 授权 + 14 天离线试用 + 商业化收口
1. **离线 `.lic` 授权机制（严禁自制弱加密）**：
   - 基于既有 `DeepBase.Licensing`、`DeepBase.Crypto.RSA`、`DeepBase.TimeGuard`（防系统时钟回拨）实现离线 `.lic` 文件导入、公钥验签（签发内容含：`edition`、`max_devices`、强制绑定本机的 `machine_fingerprint`、`issued_at`、`features`；`site_id` 仅为签名元数据）；
   - 公钥内嵌只读常量，私钥**严禁**进入客户端仓库；
   - 提供“一键开启 14 天内网模式离线试用”按钮（试用起点写入 `DeepBase.Security` + `TimeGuard` 防改时间重刷）。
2. **修复商业化漂移与国际化**：
   - 校准 `src\core\uDeepSyncUnlock.pas` 功能门控与上表版本矩阵一致，移除已删模块的旧配额常量，使在线版严格以服务端 `FeatureDefs`（或离线 `.lic` 签名声明）为唯一真相源；
   - 将 `src\forms\uUpgradeForm.pas` 全部硬编码中文替换为 `DeepBase.i18n.T(...)`（支持中/英双语出海）；
   - 修复支付/升级轮询与错误提示的稳定性。
3. **彻底修复 `src\core\uQRCode.pas`（支付码与设备码可真实扫描）**：
   - 替换当前无 Reed-Solomon 纠错、UTF-16 截断、对齐图形被覆盖的缺陷实现，改为标准 ISO/IEC 18004 QR Code（UTF-8 Byte 模式 + 完整 RS 纠错码 + 正确保留区 + 8 掩码惩罚评分，可引入经审查的轻量 MIT/BSD Delphi QR 算法或完整实现并写明 Gate 0）；
   - **验收**：对中文/URL/Syncthing DeviceID 生成的二维码执行解码单测（验证 RS 纠错码字与格式信息正确）+ 实机手机扫码 100% 识别。

### R3｜内网运维高客单四件套（零后续服务端维护）
1. **Windows 服务无人值守脚本**：提供 `scripts\install-agent-service.ps1` / `uninstall-agent-service.ps1`（或标准服务宿主参数），支持 `DeepSync.Agent.exe` 开机无桌面自动运行；
2. **配置加密导出与一键批量导入**：导出任务定义与基础策略（S3 密钥采用导出时用户设定的口令经 `DeepBase.Protection` AES-256-GCM 加密，**绝不明文导出**；导入后自动落盘至目标机 `DeepBase.Security`）；
3. **同步审计日志导出（UTF-8 CSV）**：基于 `uSyncDatabase` 同步记录，提供按时间/任务筛选并导出带 UTF-8 BOM CSV（兼容 Excel 直接打开不乱码），并评估接入已留存的 `uSyncHistoryForm.pas`；
4. **内网自建发现/中继配置页与部署模板**：在高级网络设置提供内网 `stdiscosrv` / `strelaysrv` 地址配置项，并在 `docs\` 附一页极简部署指引（直接引用 Syncthing 官方开源二进制，零自研中继代码）。

### R4｜发布打包门禁与多形态分发包
- 完善 `scripts\package.ps1`：
  - 仅打包 `DeepSync.exe` + `DeepSync.Agent.exe` + `syncthing.exe` + `sk4d.dll` + 必需资源；
  - 保留并强制执行 Release PE `.debug` 节缺失校验（防 Debug 包混发，参见指南 v3.2 §2.2）；
  - 同时产出：① 标准安装程序（支持 `/VERYSILENT` 企业静默安装）、② 绿色免安装 ZIP（含便携 `root.txt` 初始化说明）。

---

## 3. 硬约束

1. **客户端绝不存签发私钥**，离线 `.lic` 验签使用非对称公钥，所有篡改样本（改字段/改日期/换机器码）必须 fail-closed 拒绝。
2. **严禁引入公网中继绑定买断**：软件授权与任何未来中继流量彻底解耦，文案中不得承诺“终身包公网中继”。
3. **零遗留脏文件**：验收归档证据放 `.tmp/wo-v2-004/`，交付前保证源码树与 `git status` 干净。

---

## 4. 验收标准（主控逐条审核）

- [ ] `build_all.bat Release Win64` 0 Error / 0 新增 Warning / 0 W1057-W1058；`package.ps1` 通过 PE `.debug` 校验并产出安装版 + 绿色便携版。
- [ ] `run_tests.bat`（Fast + AgentIPC + 新增离线授权/Air-Gapped/QR/配置导入导出/CSV 审计单测）100% 绿灯。
- [ ] Air-Gapped 模式外网连接抓包/实测报告存档 `.tmp/wo-v2-004/airgap_verify.log`（外联数 = 0）。
- [ ] 离线 `.lic` 正向/篡改/回拨时钟测试用例全绿；`uQRCode` 实机扫码验证截图/解码结果存档 `.tmp/wo-v2-004/`。
- [ ] 商业化文档与代码权限矩阵 100% 一致，`uUpgradeForm` 硬编码中文 = 0。

---

## 5. 交付物

- 完工报告：`docs/WO-20261125-DeepSync-V2-004-开发甲-完工报告.md`
- 证据目录：`.tmp/wo-v2-004/`
- 配套静默/便携发布产物清单与测试报告
