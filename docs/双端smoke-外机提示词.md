# DeepSync 1.1.3 双机 smoke — 外机执行提示词

> 用法：把下方「提示词正文」整段复制，交给第二台机器上的 AI 助手。外机只需执行与汇报，
> **不得修改源码、不得提交、不得发布**。产出的证据放 `C:\DeepSyncSmokeEvidence\`，打包回传。

---

## 前置（老板侧）

1. 压缩包：`dist\DeepSync-1.1.3.0-win64.zip`（63.0 MB，SHA256 见文末）
2. 解压到 **不含中文与空格** 的干净目录，例如 `C:\DeepSyncSmoke\`
3. 确认该机 **8384 端口空闲**（`netstat -ano | findstr 8384` 无输出）。
   若被占，先关掉占用进程再开始，并在报告里注明——这直接决定一个已知缺陷是否触发。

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

### 7. 收尾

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
- 外机报告里最关键的一项：**第 4 步 Agent 生命周期**。它决定缺陷 #206 在真实客户机上
  会不会暴走。外机 8384 空闲是"正常"路径，若外机也装了 syncthing 或别的程序占了 8384，
  那正是缺陷触发条件——那种情况反而更有价值，务必让外机保留现场。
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
