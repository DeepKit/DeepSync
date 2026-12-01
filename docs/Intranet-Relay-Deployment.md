# 内网私有发现/中继部署指引

| 项 | 内容 |
|---|---|
| 适用版本 | DeepSync V2 GA（内网企业版 / 离线试用） |
| 关联工单 | `WO-20261128-DeepSync-V2-GA-MASTER` M2.4 |
| 前置条件 | 内网已有一台可长期运行的 Windows/Linux 主机，供私有发现与中继服务使用 |

---

## 1. 空网（Air-Gapped）设计口径

Air-Gapped 模式下，Syncthing 不得访问任何公网：全局公告、公共中继池、NAT 穿透、遥测与自动升级全部关闭，仅放行管理员**显式配置**的内网发现/中继地址。

启动前与运行中强制写入 Syncthing `<options>`（实现见 `src/core/uSyncthingProcess.pas`、`src/core/uSyncthingAPI.pas`）：

| 选项 | 强制值 | 含义 |
|---|---|---|
| `globalAnnounceEnabled` | 未填私有发现服务器时 `false`；填写合法私网发现服务器时 `true` | 只向显式配置的私网发现服务器公告，无公共 fallback |
| `relaysEnabled` | 未填私有中继时 `false`；显式填写私有中继时 `true` | Syncthing 的 relay listener/dialer 总开关；关闭时 `relay://` 也无法工作 |
| `natEnabled` | `false` | 关闭 NAT 穿透/PMP |
| `urAccepted` | `-1` | 拒绝遥测上报 |
| `autoUpgradeIntervalH` | `0` | 关闭自动升级回拨 |
| `localAnnounceEnabled` | `false` | 关闭局域网 UDP 广播；设备连接依赖私网发现服务器或显式私网设备地址（见 §1.1） |

同时，客户端硬拦截所有发往 deepkit.top、Sentry 与在线校时的出站 HTTP（口径见 `docs/WO-20261128-DeepSync-V2-GA-MASTER.md` §M2.1）。

> 发现/中继只允许指向内网地址；任何公网地址均视为配置错误，不得放行。

### 1.1 关闭局域网广播后如何连接

`localAnnounceEnabled=false` 意味着客户端不再通过 UDP 广播自动发现同网段设备，只剩两条可用路径：

1. **私有发现服务器（推荐）**：在每台客户端填写同一个 `Network.DiscoveryServer`，由该服务完成设备地址解析；设备地址保持 `dynamic` 即可。
2. **显式私网设备地址（无私有发现时）**：在设备管理窗体「Add Device」的 Addresses 字段（`src/forms/uDeviceManagerForm.pas` 的 `EditAddresses`）为每个对端手工填写 `tcp://<私网IP>:22000` 或 `quic://<私网IP>:22000`。无任何公告时 `dynamic` 不会解析到对端，不能单独依赖。

运行期添加设备与配置清洗共用同一地址策略（`TSyncthingAPI.IsAllowedDeviceAddress`）：只保留 `dynamic` 与私网 `tcp`/`quic` 字面量，公网地址、主机名与设备级 `relay://` 锚点都不会写入运行中配置。

## 2. 部署私有发现/中继服务（stdiscosrv / strelaysrv）

服务端二进制直接取 Syncthing 官方开源项目发布的 `stdiscosrv`（发现服务器）与 `strelaysrv`（中继服务器），**零自研服务端维护**，无需在 DeepSync 仓库内构建。从官方 GitHub Releases 下载对应平台发布包，只保留这两个可执行文件及其证书文件。

### 2.1 准备设备证书与发现 ID

发现服务器以设备证书识别。客户端当前严格 URL 契约不携带 query，因此不要把 Device ID 拼接到发现服务器 URL；设备证书与私钥仍仅存于服务端主机。

```
# 发现服务器设备证书由 Syncthing 自身生成，路径因平台而异；以下为示意
syncthing --generate=<config_dir>
```

### 2.2 启动发现服务器（stdiscosrv）

```
stdiscosrv -listen=":8443" -cert=<path>/device-cert.pem -key=<path>/device-key.pem
```

- `-listen`：内网监听地址与端口（如 `0.0.0.0:8443`）。
- `-cert` / `-key`：上一步生成的设备证书与私钥；私钥仅存于服务端主机，不入仓、不扩散。

### 2.3 启动中继服务器（strelaysrv）

```
strelaysrv -listen=":22067" -status-srv=":22070" -pools="" -global-rate=0
```

- `-listen`：中继数据端口。
- `-status-srv`：状态端口（可选）。
- `-pools=""`：不加入公共中继池，确保纯内网。

两台服务建议由系统服务管理器（如 `nssm` / systemd）托管开机自启，并仅对内网网卡开放端口。

## 3. 在 DeepSync 设置中填写内网地址

在设置窗体「远程同步」页的私有发现/中继区（`src/forms/uSettingsForm.pas`，`CreateRemoteControls` / `LoadSettings` / `SaveSettings`）填写。**没有 `relayServer` XML 字段，也没有「内部中继服务器列表」选项**：私有中继地址作为显式的 Syncthing `listenAddress` 写入。Syncthing 只有在 `relaysEnabled=true` 时才创建 relay listener/dialer，因此未填中继时保持 `false`，填写合法私有中继时才置为 `true`；同时删除全部旧 `listenAddress`，仅保留普通 TCP 监听与这一条显式私有 relay 监听，不写入公共中继池地址。

| 设置窗体字段 | DB1 配置键 | 对应 Syncthing `<options>` | 填写内容 |
|---|---|---|---|
| 私有发现服务器 | `Network.DiscoveryServer` | `globalAnnounceServer` | `https://192.168.x.x:8443`；只允许 scheme/host/port 与可选的根路径 `/`，不得带路径参数、query 或 fragment；留空 = 无公网发现 |
| 私有中继地址 | `Network.RelayServer` | `listenAddress`（另加默认 TCP 监听） | `relay://192.168.x.x:22067/?id=<RELAY_DEVICE_ID>`；留空 = 不启用 relay 支持 |
| Air-Gapped 模式 | `Network.AirGappedMode` | 触发 `EnsureAirGappedOptions` | `true` = 强制写入 §1 六项选项，仅放行上面两个显式地址 |

- 三个键均为 `DeepSyncConfig.db`（DB1）中的 `Network.*` 键，读写见 `src/core/uAppConfig.pas`（`TAirGapConfig`）与 `src/core/uDatabaseConfig.pas`；实际写入 `<options>` 见 `src/core/uSyncthingAPI.pas` 的 `EnsureAirGappedOptions`。
- `localAnnounceEnabled=false` 始终强制；`globalAnnounceEnabled` 与 `relaysEnabled` 按上表条件设置。发现/中继只允许指向内网地址，任何公网地址均视为配置错误。
- `<RELAY_DEVICE_ID>` 是 strelaysrv 服务证书对应的 56 位 Syncthing Device ID（可带分组连字符），不是客户端 Device ID，也不是 TCP 同步端口。错误或缺失 `id` 时配置 fail-closed。
- 为杜绝校验阶段自身触发 DNS 外联，端点只接受 RFC1918、`127.0.0.1`/`::1` 回环、链路本地、IPv6 ULA 与 IPv4-mapped IPv6 的私网/回环字面量，以及 `localhost`；任意主机名/FQDN、公网 IP、畸形 IP 与带 zone ID 的 IPv6 均拒绝。设置窗体保存前与 Syncthing 启动写盘前双重 fail-closed。
- 私有发现 URL 仅允许 `http`/`https` 的 scheme、私网 host 与端口；路径只能是空或 `/`，query 与 fragment 必须为空。私有中继沿用独立的 `relay://host:port/?id=<56 位 Device ID>` 契约。
- **修改后必须重启 Syncthing 才会生效**：设置落盘仅更新配置，Syncthing 在启动时读取 `<options>`。

## 4. 安装/卸载 Agent Windows 服务

脚本位于 `scripts/install-agent-service.ps1` 与 `scripts/uninstall-agent-service.ps1`，封装 `DeepSync.Agent.exe` 的开机无桌面自启与干净卸载，含权限/路径/状态校验。

> 服务注册需要管理员权限：请以**提升的 PowerShell**（Run as Administrator）执行。

```
# 安装（默认取仓库 bin\DeepSync.Agent.exe，自动启动类型 auto）
powershell -ExecutionPolicy Bypass -File scripts\install-agent-service.ps1 -StartAfterInstall

# 指定路径 / 自定义服务名
powershell -ExecutionPolicy Bypass -File scripts\install-agent-service.ps1 -AgentPath 'C:\deploy\DeepSync.Agent.exe' -ServiceName 'DeepSyncAgent'

# 预览将执行的命令而不实际变更
powershell -ExecutionPolicy Bypass -File scripts\install-agent-service.ps1 -WhatIf

# 卸载（运行中服务需 -Force 才会先停后删）
powershell -ExecutionPolicy Bypass -File scripts\uninstall-agent-service.ps1
powershell -ExecutionPolicy Bypass -File scripts\uninstall-agent-service.ps1 -Force
```

安装脚本幂等：服务已存在且二进制路径一致则跳过；路径不同则就地更正，不删除重建。卸载脚本先检查存在性，未安装直接返回；删除后确认服务已消失。具体流程与参数见脚本头部注释。

## 5. 验证清单

| # | 验证项 | 判定 |
|---|---|---|
| 1 | Agent 服务开机自启、状态 RUNNING | `Get-Service DeepSyncAgent` 为 Running、启动类型 Automatic |
| 2 | 六项 Syncthing 选项强制值生效 | 检查 Syncthing 运行时 `<options>`，与 §1 表格一致 |
| 3 | 发现/中继仅指向内网地址 | `Network.DiscoveryServer`（→ `globalAnnounceServer`）与 `Network.RelayServer`（→ `listenAddress`）无公网地址 |
| 4 | **解析格式预检**（管理员权限，先于正式验收） | 用主机真实流量做短时抓包：`-FormatProbe -DurationSeconds 30`。证据里必须出现 `format_probe_hit=True`：同一 (协议, 本地:远端) 四元组同时出现 Tx 与 Rx，且方向与 `Get-NetIPAddress` 的本地地址表自洽，证明真实 `pktmon etl2txt` 输出的方向和目的地址被正确解析；未命中即判 `INSUFFICIENT_EVIDENCE`，不得进入正式验收。`pktmon` 取不到回环与本机自连流量，探针不依赖回环连接 |
| 5 | **3 分钟窗口内零外联 + 真实同步** | 用 `.tmp` 之外的证据目录跑满 180 秒正式抓包，并同时传 `-SyncEvidence <proof.json>`：公网目的地址数 = **0**，且证明来自窗口内一次真实文件传输（两端 SHA-256 一致、传输时间落在窗口内）。单凭 `NO_PUBLIC_EGRESS` 字样不放行 |
| 6 | 证据充分性 | 判定必须为 `NO_PUBLIC_EGRESS`；空抓包、解析失败行、存在无法归属（含端口复用歧义的 `(ambiguous)` 归属）的出向流量，或同步证明缺失、两端文件缺失、大小不一致、SHA-256 不一致、传输时间不在抓包窗口内，均为 `INSUFFICIENT_EVIDENCE` |
| 7 | 卸载干净 | 卸载后 `Get-Service DeepSyncAgent` 返回不存在、无残留进程 |
| 8 | 被测范围判定（验收机仍有其它软件联网时必用） | 抓包加 `-ScopeRoot <产品运行根目录>`：判定只覆盖可执行文件位于该根目录下的进程所发出的流量，根目录之外与无法归属的流量逐条写入 `egress-out-of-scope.txt`（`scope=Out/Undetermined`），不影响被测判定但必须交代；窗口内一个根目录进程都没采样到记 `scope_processes_missing`，判 `INSUFFICIENT_EVIDENCE`。属主按「进程名 + 可执行文件路径」登记，同名不同路径的进程（产品自带 syncthing 与系统安装的 syncthing）不合并候选；先按远端地址消歧，仅当端口候选无法唯一确定、且其中有可执行路径位于根目录下或路径未知时，按 `Ambiguous` 计入不可归属，不放行。不传 `-ScopeRoot` 时按整机流量判定 |

> §5 第 4–6、8 项为硬门禁：公网外联非 0、格式预检未命中、范围判定为 `Ambiguous`/`scope_processes_missing`、或判定为 `INSUFFICIENT_EVIDENCE`，均不得宣告本项完工。参数语义、证明 JSON 字段与退出码见 `scripts/airgap-egress-monitor.ps1` 头部注释，此处不复述。
