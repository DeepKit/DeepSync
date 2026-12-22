DeepSync 2.0.0.0 便携版使用说明
================================================================

一、这是什么

  这是一个免安装的绿色版。解压到任意可写目录，双击 DeepSync.exe 即可运行，
  不需要管理员权限，也不会写入注册表（服务模式除外，见第四节）。

  目录结构：

    DeepSync.exe            主程序（图形界面，默认免 UAC 解压即用）
    DeepSync.Agent.exe      后台代理，供局域网设备发现与服务模式使用
    DeepIndexSvc.exe        可选的高性能 NTFS USN 索引服务（仅按需 UAC 安装）
    sk4d.dll                渲染/界面依赖库，必须与主程序同目录
    syncthing\              内置同步引擎，首次运行会自动生成配置
    syncthing\syncthing.exe
    scripts\                可选服务启停/卸载脚本（enable/disable-highperf-uac.cmd）
    langs\                  语言包（20 个语种），缺了会显示原始键名
    langs\*.ini
    本说明：README-portable.txt


二、第一次运行

  1. 把整个文件夹解压到一个**可写**的位置。
     建议：D:\Apps\DeepSync 或 %LOCALAPPDATA%\DeepSync
     不建议：C:\Program Files（普通权限下不可写，程序无法创建配置与同步数据）

  2. 双击 DeepSync.exe。

  3. 首次启动会在程序目录旁生成配置库。位置由 DeepBase 自动定位，
     如果程序目录不可写会退化到用户配置目录。

  4. 界面语言默认跟随系统。要改语言：设置 → 语言，或在 langs\ 里增删 ini。

  5. 新建任务时需要选择"本地文件夹"。请使用本机磁盘上的真实路径，
     不要指向网络映射盘符（Z: 之类），否则断连后任务会持续报错。


三、防火墙与端口

  - 局域网同步依赖设备发现，需要在 Windows 防火墙放行 DeepSync.exe 与
    DeepSync.Agent.exe 的专用网络访问。首次运行系统会弹窗询问，请选"允许"。
  - 内置 syncthing 使用动态端口（默认从 22000 起）。若公司网络限制出站，
    请在"设置 → 同步引擎"里固定端口后再放行。
  - 纯本机同步不需要任何网络权限。


四、高性能极速模式（可选 UAC）与 Windows 服务常驻

  默认冷启动为**零 UAC 标准便携态（Tier-0）**：解压即用，不弹管理员权限提示，
  所有大目录快照均通过原子 staging 事务安全对账。

  如果你需要亚秒级 NTFS USN 增量同步与大目录极速扫描（Tier-1）：

    双击运行 scripts\enable-highperf-uac.cmd

  该脚本会弹一次 UAC 管理员确认框，将随包的 DeepIndexSvc.exe 安装到受保护目录
  %ProgramFiles%\DeepBase\IndexSvc\ 并启动系统服务 DeepBaseFsIndexSvc（同时按需安装
  DeepSyncAgent 服务）。如果你在 UAC 提示框点"否"，DeepSync 会平滑保持 Tier-0 标准模式，
  不会报错或死循环弹窗。

  随时一键停用并退回零残留绿色便携态：

    scripts\disable-highperf-uac.cmd                （停用并卸载服务，保留索引快照）
    scripts\disable-highperf-uac.cmd --purge-data   （彻底卸载并清除 %ProgramData%\DeepBase\IndexSvc\）

  仅注册/卸载后台同步代理服务（不含 NTFS 索引服务）：

  方式一（推荐，向导式）：用 DeepSync-2.0.0.0-win64-setup.exe 安装，
                          在安装向导里勾选"安装 Windows 后台服务"。

  方式二（便携版手工注册，需要管理员权限）：

      sc create DeepSyncAgent binPath= "<解压目录>\DeepSync.Agent.exe" start= auto displayName= "DeepSync Agent"
      sc description DeepSyncAgent "DeepSync 后台同步服务"
      sc start DeepSyncAgent

  也可以用随包的脚本（同样需要管理员权限）：

      powershell -ExecutionPolicy Bypass -File scripts\install-agent-service.ps1
      powershell -ExecutionPolicy Bypass -File scripts\uninstall-agent-service.ps1

  注意：服务以 LocalSystem 身份运行，它的同步目录与以你自己的账户运行图形界面时
  是**不同**的。若两者混用，请确认任务数据目录的访问权限足够。


五、卸载与清理

  便携版没有安装程序，删除文件夹即可。但请注意：

  1. 若启用过高性能模式或注册过服务，先运行：

        scripts\disable-highperf-uac.cmd --purge-data

     或手工停止删除：

        sc stop DeepBaseFsIndexSvc
        sc delete DeepBaseFsIndexSvc
        sc stop DeepSyncAgent
        sc delete DeepSyncAgent

  2. syncthing\config 与 syncthing\logs 是运行时生成的，随目录一起删除。
     但**同步任务的数据在你自己选的同步目录里**，删程序目录不会删它们，
     需要你自行清理。

  3. 配置库里含设备 ID 与你填过的密钥。如果这台机器要转手，请把配置库一起删掉。


六、常见问题

  Q: 双击没反应 / 一闪而过
  A: 多半是 sk4d.dll 不在 exe 同目录，或者被杀毒软件隔离了。检查目录完整性。

  Q: 界面全是 Main.UI.XXX 这样的原始键名
  A: langs\ 目录缺失或为空。重新解压完整的 langs\*.ini。

  Q: 提示"路径包含无效或无法解码的字符"
  A: 目标路径里有程序无法处理的字符（常见于从网络盘复制的畸形路径）。
     换成本地常规路径重试。

  Q: 局域网搜不到对端设备
  A: 依次检查：两台机器是否在同一子网；防火墙是否放行；
     路由器是否开启了 AP 隔离（很多商用路由器默认开启）。

  Q: 任务卡在"正在准备远端同步"
  A: 检查 syncthing\ 目录是否可写、22000 端口是否被占用。
     日志在配置库同级的 logs 目录。


七、版本与校验

  版本号：2.0.0.0
  发布包 SHA-256 见同目录或发布页的校验清单。

  版本号必须与 exe 属性里的"文件版本"一致，否则异常上报会归错版本。
  核对方法：右键 DeepSync.exe → 属性 → 详细信息 → 文件版本。
