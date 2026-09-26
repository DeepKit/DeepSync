# DeepSync 1.1.3 双机 smoke — 外机执行提示词

> 用法：把下方「提示词正文」整段复制，交给第二台机器上的 AI 助手。外机只需执行与汇报，
> **不得修改源码、不得提交、不得发布**。产出的证据放 `C:\DeepSyncSmokeEvidence\`，打包回传。

---

## 前置（老板侧）

1. 压缩包：`dist\DeepSync-1.1.3.0-win64.zip`（63.0 MB，SHA256 见文末）
2. 解压到 **不含中文与空格** 的干净目录，例如 `C:\DeepSyncSmoke\`
3. 确认该机 **8384 端口空闲**（`netstat -ano | findstr 8384` 无输出）。
   若被占，先关掉占用进程再开始，并在报告里注明——这直接决定一个已知缺陷是否触发。
4. 两台机器**同一局域网**、彼此 `ping` 通，防火墙放行 **TCP 22000**。
   不通则第 7 节（双端配对）做不了，只能拿到本机半边结论。
5. **你已经启动过 DeepSync.exe 的话**，告诉外机 AI 启动过几次、大概时间——
   "首次启动自动创建 root.txt / ConfigDB" 的证据已经被消耗掉了，如实记录当前状态即可，
   不要去删库重造（那会伪造证据）。

---

## 提示词正文（整段复制）

````
你是 DeepSync 1.1.3 的外机冒烟执行者。你的任务只有两件：**执行**与**如实汇报**。
严禁修改源码、严禁 git 操作、严禁发布。遇到阻塞就停下来汇报，不要猜、不要糊、不要假绿。

## 背景

DeepSync 是一个 Delphi/FMX 写的本地文件同步工具，包里已含三件 exe（GUI / Agent /
ScreenAgent）、sk4d.dll、syncthing.exe 和 20 个语言包。它首次启动会自动创建
root.txt、配置库和 data\ 目录。已知一个**未修复**缺陷与此相关，你的观察能直接决定
它是否触发——所以下面的第 4 步是全套测试里最重要的一步。

## 工作目录

C:\DeepSyncSmoke\         （解压后的安装目录）
C:\DeepSyncSmokeEvidence\ （你产出的一切证据都放这里，最后打包回传）

## 执行步骤

### 1. 解压与静态检查

- 解压 zip 到 C:\DeepSyncSmoke\，确认目录树里有：
  DeepSync.exe / DeepSync.Agent.exe / DeepSync.ScreenAgent.exe /
  sk4d.dll / syncthing\syncthing.exe / langs\*.ini
- **断言不应存在**：root.txt、任何 *.db、*.dcu、*.log、*.rsm。
  若存在，原样记录并继续（不要删，这是证据）。
- 记下三件 exe 的 FileVersion（PowerShell：
  `(Get-Item .\DeepSync.exe).VersionInfo.FileVersion`），期望三件全部是 `1.1.3.0`。

#### 1b. 三件 exe 各单独起一次（必做，30 秒）

上版发货包里 `DeepSync.ScreenAgent.exe` **启动即死**（exit 1，从没创建管道），
而当时的冒烟只跑 GUI 和 Agent，没人真正启动过它。这个洞必须靠"每件都亲手起一次"堵住。

PowerShell 逐件启动，各等 8 秒，看是否仍然存活，**不要**去点它的界面：

```powershell
$dir='C:\DeepSyncSmoke'
foreach ($n in 'DeepSync.exe','DeepSync.Agent.exe','DeepSync.ScreenAgent.exe') {
  $p = Start-Process -FilePath "$dir\$n" -WorkingDirectory $dir -PassThru -WindowStyle Hidden
  Start-Sleep -Seconds 8
  if ($p.HasExited) { "{0}: EXITED code={1}  <-- 启动即死，立刻停下汇报" -f $n, $p.ExitCode }
  else              { "{0}: alive" -f $n; Stop-Process -Id $p.Id -Force }
}
```

断言：三件全部 `alive`。任何一件 `EXITED` 就是**致命缺陷**，把它的 stderr 原文
记下来（`…DeepBase init failed…` 这类）并停下汇报。

### 2. 首次启动

- 记录启动前：C:\DeepSyncSmoke\ 下**没有** root.txt、没有 *.db。
- 双击 DeepSync.exe 启动，**不要**以管理员身份运行。
- 等 30 秒。
- 记录启动后新增了什么：
  - root.txt 是否出现？内容指向的路径 = ____（**必须指向 C:\DeepSyncSmoke\**，
    若是开发者机器路径则视为致命缺陷）
  - 是否出现 DeepSyncConfig.db / DeepSync.AgentConfig.db？
  - data\ 下出现了什么？（期望含 syncthing-config\，且里面有自动生成的证书）
  - Logs\ 、Plugins\ 是否创建？
- 打开 C:\DeepSyncSmoke\data\gui-runtime.log，**用记事本以 GBK/ANSI 编码打开**
  （注意：这个日志是按 ANSI 写的，用 UTF-8 打开会是乱码——这本身是已知缺陷 #208，
  不要误判为产品问题）。记录：启动横幅的 version 与 root 两行，是否成功写入。
- 若启动失败：立刻抓 %TEMP%\DeepSync_Agent_unhandled.log（若存在）和
  data\gui-runtime.log，停下汇报。

### 3. 语言包

- 进设置界面确认界面文字正常显示（不是 `T('xxx.yyy')` 这种原始 key）。
- 切换一次语言（比如切英文），确认界面跟着变，且重启后仍保持。
- 切回中文。

### 4. 【最关键】Agent 生命周期采样

这是唯一能判定一个未修复 P0 缺陷是否会触发客户机的测试，**必须做满 3 分钟**。

PowerShell 连跑 3 分钟，每秒采样一次 DeepSync.Agent 进程：

```powershell
$dir='C:\DeepSyncSmoke'
$seen=@{}; $sw=[Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt 180) {
  $p = Get-Process -Name DeepSync.Agent -ErrorAction SilentlyContinue
  if ($p) { if (-not $seen.ContainsKey($p.Id)) {
      $seen[$p.Id]=$true
      "{0,7:N1}s  PID={1}  ALIVE" -f $sw.Elapsed.TotalSeconds, $p.Id | Tee-Object -FilePath C:\DeepSyncSmokeEvidence\agent-lifecycle.txt -Append | Out-Host } }
  else { "{0,7:N1}s  (none)" -f $sw.Elapsed.TotalSeconds | Tee-Object -FilePath C:\DeepSyncSmokeEvidence\agent-lifecycle.txt -Append | Out-Host }
  Start-Sleep -Seconds 1
}
"共出现 $($seen.Count) 个不同 Agent 进程" | Tee-Object -FilePath C:\DeepSyncSmokeEvidence\agent-lifecycle.txt -Append
```

**判读标准**：
- 只出现 **1 个** PID 且全程 ALIVE → **正常**，缺陷未触发（外机 8384 空闲，符合预期）。
- 出现 **多个** PID、或周期性出现 `(none)` → **缺陷触发**，这是重大发现，务必记下
  周期长短、每个进程的存活秒数，并把 data\agent-runtime.log 与
  data\syncthing-config\syncthing.log 一并回传。

另外抓一次退出码（若有多进程，最后一条即可）：

```powershell
Get-CimInstance Win32_Process -Filter "Name='DeepSync.Agent.exe'" |
  Select-Object ProcessId,ParentProcessId,CreationDate,CommandLine |
  Export-Csv C:\DeepSyncSmokeEvidence\agent-procs.csv -NoTypeInformation
```

### 5. Syncthing 起没起来

- 跑完第 4 步后，`Get-Process syncthing` 应能看到进程，且 CommandLine 的 `--home`
  指向 `C:\DeepSyncSmoke\data\syncthing-config`。
- 记录 syncthing 是否真的在跑。**没跑就是问题**，把
  `data\syncthing-config\syncthing.log` 回传。
- 浏览器开 `http://127.0.0.1:8384`，确认 GUI 可达（不需要登录）。

### 6. 单机功能冒烟

- 建一个本地同步任务：源目录随便建一个（放几个不同大小的文件，含一个中文名文件、
  一个带空格的文件），目标目录另建一个，跑一次同步。
- 断言：目标目录出现同样文件，中文名与空格名都没变形，内容一致（可用 fc 或哈希比对）。
- 改一个源文件，再同步，确认增量生效。
- 删一个源文件，再同步，确认目标侧同步删除。
- 暂停任务，确认状态显示为暂停；恢复，确认能继续。

### 7. 【第二台机器的真正用途】双端配对与远程同步

> 这一节是整套测试里**唯一必须有第二台机器才能做**的部分。前面 1-6 节本机也能跑。
> 若本节因网络或权限做不了，如实写"失败 + 原因"，不要模拟、不要假设它能通。

**7.1 网络前提（先确认，不通就别往下走）**

- 两台机器要在**同一局域网**，或彼此 IP 可达。`ping <另一台机器IP>` 必须通。
- 防火墙必须放行 **TCP 22000 入站与出站**（这是 syncthing 的同步监听端口；
  8384 只绑 127.0.0.1，不需要对外开放）。不通则先解决网络，再回来。

**7.2 取出本机设备 ID 与 API key（只读，先做这个）**

DeepSync 的 syncthing GUI API 绑在 `127.0.0.1:8384`，API key 明文存在
`C:\DeepSyncSmoke\data\syncthing-config\config.xml` 的 `<apikey>` 里。

```powershell
$dir='C:\DeepSyncSmoke'
$key = ([xml](Get-Content "$dir\data\syncthing-config\config.xml")).configuration.gui.apikey
$st  = Invoke-RestMethod -Uri 'http://127.0.0.1:8384/rest/system/status' -Headers @{'X-API-Key'=$key}
"MY_DEVICE_ID = $($st.myID)"
```

- 把 `MY_DEVICE_ID` **原样抄进报告**。它形如 `XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX`。
- 同时**立即再取一次** `myID`，确认两次完全一致——历史上有个缺陷：读取远程设备 ID
  的代码会把远程 ID 写进本机槽位，把本机 ID 覆盖掉。若两次不同，**这是缺陷，停下汇报**。

**7.3 决定共享文件夹 ID（两端必须一致）**

syncthing 的 folder ID 在两端**必须完全相同**，否则永远不同步（这是已知的历史坑）。
所以由你**先定一个**，让老板在另一台机器上用同一个：

```powershell
$folderId = ('smoke-' + ([guid]::NewGuid().ToString('N').Substring(0,8)))   # 例: smoke-3f9a1c72
"FOLDER_ID = $folderId"
```

- 把 `FOLDER_ID` 抄进报告。**在老板给你另一台机器的 DEVICE_ID 之前，不要往下走**。

**7.4 添加远程设备**（界面上"添加远程设备"，或让老板代填）

需要三项：对方 DEVICE ID、对方 IP（**填 IP 或 `tcp://IP:22000`，不要只填 `dynamic`**——
动态发现经常不通）、FOLDER_ID 对应的 folder。

- 记录操作后 `data\syncthing-config\config.xml` 里是否真的出现了对方 device
  （`<device id="对方ID">`）。REST 写操作即时生效、不需要重启 syncthing；
  若你是直接改 config.xml 的，才需要重启 syncthing 进程。
- **若添加后 config.xml 里没有对方 device，这是缺陷，停下汇报**（历史缺陷：写操作
  缺 CSRF 会静默失败，界面却报成功）。

**7.5 建远程同步任务并双向传文件**

- 本机建一个 `C:\DeepSyncSmoke\remote-src` 目录，放 3 个文件：一个普通文本、
  一个中文名、一个带空格名；每个内容写清楚是"从外机发出"。
- 建远程同步任务，folder ID 用 7.3 定的那个，路径指向 `C:\DeepSyncSmoke\remote-src`。
- 等最多 120 秒，查 syncthing 是否连上对端：
  ```powershell
  $c = Invoke-RestMethod -Uri 'http://127.0.0.1:8384/rest/system/connections' -Headers @{'X-API-Key'=$key}
  $c.connections.PSObject.Properties | ForEach-Object { "{0}  connected={1}" -f $_.Name, $_.Value.connected }
  ```
  **判读**：应有且只有一条 `connected=True`（对端设备）。`False` 或空 = 未连上，
  把 `data\syncthing-config\syncthing.log` 最后 50 行回传。
- 双向验证（必须两个方向都做）：
  1. 外机 → 本机（主控机）：文件出现在主控机目录，**中文名与空格名不变形**、内容一致。
  2. 主控机 → 外机：在主控机建/改一个文件，确认它出现在外机目录。
- 改一个文件、删一个文件，各自确认对端同步。

**7.6 远程任务的暂停 / 删除状态（第二次进入）**

- 在主控机把该远程任务**暂停**，等 10 秒，在外机上确认状态显示为暂停。
- 在主控机**恢复**，确认外机状态跟着变。
- 在主控机**删除**该远程任务，确认外机上对应条目状态变诚实可见（历史上缺陷：
  folder 被外部删除后条目不更新、或显示"运行中 0%"这种假状态）。
- 每条都记录主控机显示什么、外机显示什么。**两边不一致就是缺陷。**

**7.7 QuickShare（若界面上能找到该功能）**

- 用 QuickShare 选一个文件，生成分享。
- 在主控机上确认能否收到，且 folder 真的注册进了 syncthing（历史上缺陷：QuickShare
  从不注册 folder 却向用户报成功）。

### 8. 收尾

- 正常关闭程序（点关闭，确认是回托盘而不是退出；从托盘选退出）。
- 再次启动一次，确认第二次启动不重复导入语言（gui-runtime.log 里不应再出现
  "I18n imported" 那一行）。

## 汇报格式（原样回填，不要修饰）

```
## 外机 smoke 结果 — <机器名/系统版本>

- FileVersion 三件: GUI=____ Agent=____ ScreenAgent=____
- 解压静态检查: root.txt / db / dcu / log 是否存在 = ____
- root.txt 自动创建指向: ____
- data\ 内容: ____
- 语言包: 首次导入条目数 = ____  二次启动是否重复导入 = ____
- Agent 生命周期: 3 分钟内出现 N 个进程 / 是否全程存活 / 重启周期 = ____
- 已知 P0 缺陷是否触发: 是 / 否
- syncthing: 是否运行 / --home 指向 / 8384 是否空闲
- 单机同步: 中文名空格名是否变形 / 增量 / 删除同步 / 暂停恢复 = ____
- **双端配对: 本机 DEVICE_ID = ____ / 两次读取是否一致 = ____ / FOLDER_ID = ____**
- **双端连接: 对端 connected = ____ / 外机→主控机文件是否到达 = ____ / 中文名空格名是否变形 = ____**
- **主控机→外机反向同步 = ____ / 修改与删除是否同步 = ____**
- **远程任务暂停/恢复/删除后两端状态是否一致 = ____**
- **QuickShare: 是否注册 folder / 能否互传 = ____**
- **网络: ping 是否通 / TCP 22000 是否放行 = ____**
- 关闭与重启: 是否回托盘 / 二次启动是否正常 = ____
- 遇到的任何异常: ____
- 证据清单: <C:\DeepSyncSmokeEvidence\ 下的文件名列表>
```

**纪律**：只报实测到的。没做的写"未执行"，失败的写"失败 + 错误信息原文"。
不要把预期当成结果，不要为了让报告好看而省略异常。你的诚实比一份漂亮的报告有价值。
````

---

## 给老板的提示

- 外机跑完后，把 `C:\DeepSyncSmokeEvidence\` 整个打包发回即可，我据此出签署结论。
- 外机报告里最关键的两项：
  1. **第 4 步 Agent 生命周期**——决定缺陷 #206 在真实客户机上会不会暴走。外机 8384
     空闲是"正常"路径；若外机也占了 8384，那正是缺陷触发条件，反而更有价值，保留现场。
  2. **第 7 步双端配对**——这才是第二台机器的真正用途。前 6 步本机就能跑。
     2026-09-24 的远程同步封版审计（commit `dcb9da0`）修了 4 项，其中"QuickShare 能否
     跨机互传"与"添加设备/文件夹是否真落盘"**明确记为未联调**，就是等这一轮。
- **需要你在两台机器之间传三个值**：对方的 DEVICE_ID、一个两端一致的 FOLDER_ID、
  对方 IP。第 7.3 节由外机定 FOLDER_ID 并报给你，你在主控机上用同一个 ID 建任务。
- 已知未修复项：`docs/WO-20260925-DeepSync-封版优化工单.md`（#206/#207/#208）。

## 压缩包校验

```
SHA256(dist\DeepSync-1.1.3.0-win64.zip) = e5630e2b69c0e55c32385beff649d59eb3a2278a12fc9cde3b83cd6e15368ded
大小 = 66,118,136 字节 (63.0 MB)
打包时间 = 2026-09-26 01:14
```

> ⚠️ **上一版哈希已作废**：本包是 2026-09-26 01:14 重新打的，因为旧包里
> `DeepSync.ScreenAgent.exe` 启动即死（见 `docs/bugfix.md` #209）。如果手里是
> 2026-09-25 21:10 那版（`d7a09a72…`，65,112,729 字节），**不要拿它做 smoke**，
> 直接找我要新包。

外机拿到压缩包后**第一件事**先验哈希，不一致就停下汇报，不要往下跑：

```powershell
(Get-FileHash C:\路径\DeepSync-1.1.3.0-win64.zip -Algorithm SHA256).Hash.ToLower()
# 期望 e5630e2b69c0e55c32385beff649d59eb3a2278a12fc9cde3b83cd6e15368ded
```
