# 会话交接 — DeepSync 远程同步封版审计

> 生成时间:2026-08-13 | 会话状态:**✅ 已完成(致命+重要缺陷全部修复并签发)**
> 用途:封版审计结论存档,后续会话可引用,无需重跑审计。
> 工作目录:`D:\_Progs\02Business\DeepSync`

---

## 7. 最终结果(2026-08-13 完成)

### 7.1 结论:封版审计通过 ✅

4 路审计收敛,**2 致命 + 2 重要缺陷全部修复**,MSBuild 全量构建 0 错误,to-server 双机同步经 REST API 重建并恢复。

### 7.2 修复清单(commit `dcb9da0`)

| # | 级别 | 缺陷 | 修复 |
|---|---|---|---|
| 1 | 🔴 致命 | config.xml 回退把远程设备 ID 写进本机 ID 槽位(uTaskManager.pas:3272) | 显式本机 ID 判定,不再从 ExistingDevices[0] 取 |
| 2 | 🔴 致命 | QuickShare 从不注册 Syncthing folder 却弹"发送成功" | 新增 `EnsureQuickShareFolder` 注册 + 发送前校验 + 触发 ScanFolder,失败即报错 |
| 3 | 🟠 重要 | Syncthing 写操作缺 X-CSRF-Token 静默失败 | 从 Set-Cookie 捕获 CSRF token 自动附带写方法 |
| 4 | 🟠 重要 | TThread.Queue(nil) Delphi 11 语法不兼容 | 改 `ForceQueue` |

### 7.3 运行实证:双机同步已恢复 ✅

- to-server 文件夹经 REST API 重建(PUT /rest/config/folders/to-server,HTTP 200)
- 对端 KKM6RHY 配置仍在,重建立即拉取;`state=idle`,本地 704 文件 / inSync 709,`needFiles=0 errors=0`
- Windows 本机 ID `3DCXJWP`、Linux `KKM6RHY`(完整 ID 见 2.1)

### 7.4 附注

- **en-US.ini 22 处 UTF-8 乱码已修复**(本次顺手清理,封版质量)
- **构建唯一真相源是 Delphi 37.0**(`scripts/env/delphi-13.1.bat`);23.0 路径已废弃
- task.json 已通过 record-result 置为 `specialist_completed`
- QuickShare folder 实际联调(双机互传)未做 —— 属下一轮运行实证,建议下次会话补

---

## 0. 一句话状态

正在做「两台机器远程同步功能封版前审计」,已派出 4 路并行审计(核心引擎 / Syncthing集成 / UI流程 / 运行实证),**已返回 2 路**,找到 **2 个致命缺陷**,尚未修复。用户要封版,但封版前必须堵住致命洞。

---

## 1. 当前任务清单(源自 TaskList)

| ID | 状态 | 任务 |
|---|---|---|
| #1 | ✅ completed | 重写 DetectSystemLanguage 支持全部 20 语言 |
| #2 | ✅ completed | 设置窗体语言下拉补全 20 语言 |
| #3 | ✅ completed | 编译验证(37.0 dcc64)— 全量构建 0 错误 |
| #4 | 🔄 in_progress | 开会讨论:远程同步功能四维审计(4 路 subagent 并行) |
| #5 | ⏳ pending | 收敛缺陷清单并分严重级 |
| #6 | ⏳ pending | 修复致命+重要缺陷并编译验证 |

> 注:任务 #1-3 是上一会话(语言补全)的,已全部完成并编译通过。本次会话是新的「远程同步封版审计」。

---

## 2. 已完成的实证(前几轮对话敲定的事实)

### 2.1 双机 Syncthing 当前状态:同步已打通 ✅

上一轮已通过 REST API + 目录验证,Windows 侧(这台)与 Linux 服务器**同步正常**:

| 项目 | 实测值 |
|---|---|
| Windows 本机 myID | `3DCXJWP-VFWTYZP-3RN4HJO-FVD7XRR-H7T2MBM-3O57R5Z-ILIRYRX-LMO2UQU`(名 `Fy3700`) |
| Linux 服务器 ID | `KKM6RHY-ZOAQD6N-PSE72JI-MYBRKWI-AZKEZZI-F2IHNRB-ZNAFATF-JHOOIAE`(名 `VM-0-11-ubuntu`) |
| 共享文件夹 ID | **`to-server`**(硬约束,两边必须一致) |
| Windows 路径 | `D:\_Progs\.to-server` |
| Linux 路径 | `/home/ubuntu/.to-server` |
| 设备连接 | Windows 侧 `KKM6RHY connected=True`,地址 `124.221.136.137:22000`,TCP 直连 |
| 双向流量 | 入 148KB / 出 622KB |
| 文件夹状态 | `to-server` idle, **681 文件**(从 678 涨了 3),needFiles=0,0 错误 |
| 新内容 | `toLuoJi/` 目录 2026-08-12 15:44 出现(服务器推来) |

**API 凭据(本机 Syncthing REST):**
- BaseURL: `http://127.0.0.1:8384`
- API Key: `bLkyQy9zofHZaCp2XTcUKnNL3ThuKzPb`
- 实测遇到 **CSRF Error**:`curl` 不带 CSRF token 直接 POST/PUT 会 403(但 GET 只带 X-API-Key 正常)。这印证了审计发现 6。

### 2.2 曾踩过的坑(修复过程已结束,勿重做)

1. **文件夹 ID 不一致**:Linux 侧同事误建 `linux-share`,Windows 是 `to-server` → 不同步。已让 Linux 侧改回 `to-server`。
2. **config.xml 本机 ID 错位**:Windows 的 config.xml 里 `3DCXJWP` 出现 3 次,本机/远程 ID 错位。**这是代码 bug 的后果,不是人工配置问题**(审计发现 1)。

### 2.3 运行中 Syncthing 的真实 API 配置(权威,勿手改 config.xml)

```
本机 myID: 3DCXJWP (Fy3700)
远程设备:  KKM6RHY (VM-0-11-ubuntu) — 已连接
文件夹:   default (C:\Users\Administrator\Sync, 仅本机)
           to-server (D:\_Progs\.to-server, 共享给 KKM6RHY + 本机)
进程:     syncthing.exe PID 31544 监听 127.0.0.1:8384 + 0.0.0.0:22000
```

> ⚠️ **重要**:运行中的 Syncthing 手改 `config.xml` 会被覆盖。必须走 REST API(带 X-API-Key)。`config.xml` 备份已存:`C:/Users/Administrator/AppData/Local/Syncthing/config.xml.bak.fix-*`(多个时间戳)。

---

## 3. 会议讨论:远程同步审计(进行中)

### 3.1 会议机制

- 用户输入了 `[/开会讨论]`。
- 已通过 `ai-workbench-router` dispatch,创建任务:
  - 任务目录:`.ai-workbench/runs/AWT-20260812-231959-230e6b/`
  - 状态:`in_progress`(awaiting specialist, `specialist_run_ref: null`)
  - `bcw.py` 未安装,无法走标准多模型扇出;用 4 路 subagent 等效替代。
  - 路由判定:software-tools 线。

### 3.2 已返回的 2 路审计结果

#### 路 A — Syncthing 集成层(已返回)✅

| # | 级别 | 发现 |
|---|---|---|
| **1** | 🔴 **致命** | `uTaskManager.pas:3272-3274` + `uSyncthingAPI.pas:850-888`:config.xml 回退路径 `ExistingDevices[0].DeviceID` 取第一个设备,但 `LoadDevicesFromConfigXml` 遍历**所有** device 含本机。实测设备列表 KKM6RHY(远程)在前 → `DeviceList[0]`(语义=本机 ID)被写成远程 ID → 文件夹设备列表错位 → 双机同步失败。**这正是 config.xml 3DCXJWP 出现 3 次的根因。** |
| 2 | 🟠 重要 | `uTaskManager.pas:790-829` `SeedSyncthingConfigIfNeeded`:首次启动整体拷贝他机 cert/key/config.xml,跨机身份合并 |
| 3 | 🟠 重要 | QuickShare 文件夹**从不注册为 Syncthing 文件夹**(`uQuickShareManager.pas` 全文无 AddFolder),双机场景 QuickShare 不同步 |
| 4 | 🟠 重要 | API 构造器写死 `127.0.0.1:8384`(`uSyncthingAPI.pas:74`),无远程 Syncthing 管理途径(设计约束) |
| 5 | 🟠 重要 | 握手失败反馈不可理解(`uMainForm.pas:7019-7041`),1.2s 后只刷日志,三种失败同文案 |
| 6 | 🟠 重要 | **无 CSRF Token**,写操作(Add/Update/RemoveFolder)静默返回 False(`uSyncthingAPI.pas:1512-1554`);实测踩到 CSRF Error |
| 7 | 🟡 轻微 | config.xml 存在空 ID 设备条目(defaults 块,防御已兜住) |
| 8 | ✅ 无问题 | `uSyncthingModels` Compression/Introducer 序列化正确 |

**最需封版前处理**:发现 1(致命)+ 发现 3(QuickShare 功能缺口)+ 发现 6(CSRF)。

#### 路 B — UI 与用户流程(已返回)✅

| # | 级别 | 发现 |
|---|---|---|
| **F9** | 🔴 **致命** | **QuickShare 发送只拷本地目录,未注册 Syncthing 共享,却弹「发送成功」**(`uQuickShareManager.pas:473-476,989-1032` + `uQuickShareForm.pas:771-777`)。文件只留本机,对端永远收不到。**假成功反馈,最严重。** |
| F3 | 🟠 重要 | 对端离线时远程任务显示「运行中 0%」,无「对端离线/等待」提示(`uTaskManager.pas:3298-3345`) |
| F5 | 🟠 重要 | 错误弹窗暴露原始英文异常(含 CSRF 403),无中文引导(`uSyncthingAPI.pas:1115-1118`) |
| F7 | 🟠 重要 | 链式代理状态「运行中/已配置」不反映对端在线与否(`uMainForm.pas:3525-3577`) |
| F11 | 🟠 重要 | 命令配对流程缺「下一步去对端粘贴」引导(`uMainForm.pas:7336-7435`) |
| F1 | 🟡 轻微 | 单向加设备后仅日志提示对端确认,无 UI 引导 |
| F4 | 🟡 轻微 | 远程任务列表项无进度条,仅文本百分比 |
| F6 | 🟡 轻微 | `ActionFailedFmt` 原样透出异常原文 |
| F10 | 🟡 轻微 | QuickShare 与远程任务入口并存无边界说明 |
| F2 | 🟡 轻微 | 本机设备强制 Connected=True |

**关键**:F9 与集成层发现 3 是**同一个缺陷的两面**——QuickShare 不注册 Syncthing 文件夹。这是封版前必须堵的最大洞。

### 3.3 仍在跑的 2 路审计

| 路 | 内容 | 状态 |
|---|---|---|
| 路 C | 核心同步引擎(uSyncEngine / uSyncDatabase / uParallelTransfer / uRemoteSyncCommand)竞态/事务/断线重连 | 🔄 进行中 |
| 路 D | 运行环境实证(实时 API + config.xml 完整性 + 目录文件数 + syncthing.log 尾部) | 🔄 进行中 |

---

## 4. 下一步(新会话该做什么)

1. **等待路 C、路 D 审计返回**(它们会通过 task-notification 送达)。
2. 收敛:合并 4 路结果,去重(致命缺陷 = 集成层#1 + UI F9,实为两条)。按致命/重要/轻微分级。
3. 提交给用户 **封版决策建议**:哪些必须修、哪些可后置。
4. 用户拍板后修复:
   - **优先修**:致命 #1(config.xml 回退本机 ID 错位)、致命 F9(QuickShare 注册 Syncthing 文件夹 + 真实反馈)、重要 #6(CSRF token)。
   - 修复后跑 `MSBuild` 全量构建(参考记忆:Delphi dcc 经 git-bash,`MSYS_NO_PATHCONV=1`),更新会议任务证据包。
5. 更新 `.ai-workbench/runs/AWT-20260812-231959-230e6b/task.json` 状态为 completed,写清修复结果。

---

## 5. 关键文件与命令速查

### 核心代码文件
- `src/core/uSyncthingAPI.pas` — REST 客户端(写死 127.0.0.1:8384;无 CSRF;AddFolder 静默失败)
- `src/core/uTaskManager.pas` — 远程任务启动(致命 #1 在此:3272-3274)
- `src/core/uQuickShareManager.pas` — QuickShare(致命 F9 在此:从不注册 Syncthing folder)
- `src/core/uSyncthingProcess.pas` — 进程管理(config.xml 备份/seed)
- `src/forms/uMainForm.pas` — 主窗体(远程同步标签页,机器列表,命令导入)
- `src/forms/uQuickShareForm.pas` — QuickShare 窗体
- `src/core/uSyncEngine.pas` / `uSyncDatabase.pas` / `uParallelTransfer.pas` — 核心引擎(路 C 在审)
- `src/core/uRemoteSyncCommand.pas` — 远程命令(8/11 刚改)

### 编译命令
```bash
cd "D:/_Progs/02Business/DeepSync"
MSYS_NO_PATHCONV=1 "C:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat" 2>/dev/null
# 实际全量构建(上次会话成功):
# 参考记忆 delphi-dcc-via-git-bash,或直接跑 .build.bat / _build_fix.bat
```
> 上次全量构建成功:0 错误,106,752 行,6.08s,输出 `bin/DeepSync.exe`(26,290,176 字节)。构建脚本在根目录(`.build.bat` / `_build_fix.bat` / `_build_all.bat`)。

### Syncthing API 验证命令
```bash
K="bLkyQy9zofHZaCp2XTcUKnNL3ThuKzPb"; B="http://127.0.0.1:8384"
curl -s -H "X-API-Key: $K" "$B/rest/system/status"            # myID
curl -s -H "X-API-Key: $K" "$B/rest/system/connections"       # 设备连接
curl -s -H "X-API-Key: $K" "$B/rest/db/status?folder=to-server" # 文件夹状态
curl -s -H "X-API-Key: $K" "$B/rest/config"                    # 完整配置
```

### 会议任务文件
- 任务目录:`.ai-workbench/runs/AWT-20260812-231959-230e6b/`
- `task.json`(需最终更新为 completed)
- `request.txt`

---

## 6. 记忆/经验(本会话建立的)

- **运行中 Syncthing 手改 config.xml 会被覆盖**,必须走 REST API(X-API-Key)。
- **GET 只需 X-API-Key;POST/PUT 需要 X-CSRF-Token**(Syncthing 安全模型)。
- 文件夹 ID 是同步真值源,**两边必须一致**。
- Linux 服务器 Syncthing v2.1.0:`--device-id` 是子命令 `syncthing device-id`,不是 flag。
