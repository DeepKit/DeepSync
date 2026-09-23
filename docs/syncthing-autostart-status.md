> **已归档** 2026-09-23 移入 docs/：状态报告,所述问题已解决。

# DeepSync 自动化启动 Syncthing - 问题诊断与解决方案

## 问题概述

DeepSync 应用启动后无法自动拉起 Syncthing，需要手动启动。

## 根本原因

1. **代码已修改但未编译**：在 `uMainForm.pas` 中添加了 `EnsureSyncthingRunningDirect` 方法，但由于构建系统环境问题，修改后的代码尚未编译到可执行文件中。

2. **构建系统问题**：当前 bash 环境无法正确调用 Delphi 13.1 的 MSBuild 编译器来重新编译项目。

3. **现有可执行文件过时**：`bin/Win64/Release/DeepSync.exe` 最后修改时间为 2026-05-11，不包含自动启动逻辑。

## 已实现的代码修改

### 文件：`src/forms/uMainForm.pas`

添加了 `EnsureSyncthingRunningDirect` 方法（第 2749-2840 行），该方法：

1. 定位 `bin/syncthing/syncthing.exe`
2. 检查 Syncthing 是否已在运行
3. 准备配置路径 `data/syncthing-config`
4. 使用 `CreateProcess` 启动 Syncthing，参数：
   - `serve --no-browser --no-restart --no-upgrade`
   - `--gui-address=http://127.0.0.1:8384`
   - `--home="<config_path>"`
5. 等待 5 秒让 Syncthing 初始化
6. 尝试连接 API 验证启动成功

添加了详细的日志输出，便于调试：
- `Main.UI.DirectSyncthingCheck`
- `Main.UI.DirectSyncthingPath`
- `Main.UI.SyncthingFound`
- `Main.UI.DirectSyncthingConfig`
- `Main.UI.DirectSyncthingCmd`
- `Main.UI.DirectSyncthingWaiting`
- `Main.UI.SyncthingAPIReady` / `Main.UI.SyncthingAPINotReady`

修改了 `QueueStartupAutoInitialization` 方法（第 2842 行），在启动时调用 `EnsureSyncthingRunningDirect`。

## 临时解决方案（已验证可用）

### 方案 1：使用启动脚本

创建了 `start-with-syncthing.bat` 启动脚本，自动按顺序启动 Syncthing 和 DeepSync。

**使用方法**：
```batch
D:\_Progs\02Business\DeepSync\start-with-syncthing.bat
```

**验证结果**：
- ✅ Syncthing 成功启动（2 个进程）
- ✅ DeepSync 成功启动
- ✅ Syncthing Web UI 可访问：http://127.0.0.1:8384（HTTP 200）

### 方案 2：手动启动（已测试）

```bash
# 1. 启动 Syncthing
cd "D:/_Progs/02Business/DeepSync/bin/syncthing"
syncthing.exe serve --no-browser --no-restart --no-upgrade \
  --gui-address=http://127.0.0.1:8384 \
  --home="D:/_Progs/02Business/DeepSync/data/syncthing-config"

# 2. 启动 DeepSync
cd "D:/_Progs/02Business/DeepSync/bin/Win64/Release"
DeepSync.exe
```

## 需要完成的步骤

### 1. 重新编译 DeepSync

需要在 RAD Studio 环境中或通过正确的构建命令重新编译项目：

**方法 A：使用 RAD Studio IDE**
1. 打开 `DeepSync.dproj`
2. 选择 Release | Win64 配置
3. 构建项目（Ctrl+Shift+B）

**方法 B：使用 RAD Studio 命令行**
```batch
call "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
cd /d D:\_Progs\02Business\DeepSync
msbuild DeepSync.dproj /p:Configuration=Release /p:Platform=Win64 /t:Build
```

### 2. 验证自动启动

编译完成后：
1. 关闭所有 DeepSync 和 Syncthing 进程
2. 启动 DeepSync.exe
3. 等待 10 秒
4. 检查任务管理器，确认 Syncthing 已自动启动
5. 访问 http://127.0.0.1:8384 验证 Web UI 可访问

### 3. 检查日志

查看应用日志确认启动过程：
```bash
tail -f "D:/_Progs/02Business/DeepSync/data/deepsync.log"
```

应能看到以下日志：
- `[INFO] Checking if Syncthing needs to be started...`
- `[INFO] Looking for Syncthing at: ...`
- `[INFO] Syncthing executable found`
- `[INFO] Starting Syncthing...`
- `[INFO] Syncthing started successfully`
- `[INFO] Syncthing API is ready`

## 技术细节

### Syncthing 版本
- **已安装版本**：v2.1.1 "Hafnium Hornet"
- **位置**：`bin/syncthing/syncthing.exe`
- **配置版本**：51（需要 v2.x 支持）

### 进程架构
```
DeepSync.exe (主应用)
  ↓ (应该自动启动)
syncthing.exe (P2P 同步服务)
  ↓
Web UI: http://127.0.0.1:8384
```

### 关键路径
- **可执行文件**：`bin/Win64/Release/DeepSync.exe`
- **Syncthing**：`bin/syncthing/syncthing.exe`
- **配置目录**：`data/syncthing-config/`
- **日志文件**：`data/deepsync.log`

## 故障排除

### 如果自动启动仍然失败

1. **检查 Syncthing 路径**：
   ```bash
   ls -l "D:/_Progs/02Business/DeepSync/bin/syncthing/syncthing.exe"
   ```

2. **手动测试 Syncthing 启动**：
   ```bash
   cd "D:/_Progs/02Business/DeepSync/bin/syncthing"
   ./syncthing.exe serve --no-browser --home="D:/_Progs/02Business/DeepSync/data/syncthing-config"
   ```

3. **检查端口占用**：
   ```bash
   netstat -ano | findstr :8384
   ```

4. **查看 Syncthing 日志**：
   ```bash
   tail -f "D:/_Progs/02Business/DeepSync/data/syncthing-config/syncthing.log"
   ```

5. **检查防火墙**：确保 127.0.0.1:8384 未被阻止

### 常见错误

**错误 1：config file version (51) is newer than supported version (37)**
- 原因：Syncthing v1.x 无法读取 v2.x 配置
- 解决：使用 Syncthing v2.1.1（已安装）

**错误 2：Access denied**
- 原因：已有实例在运行
- 解决：`taskkill /f /im syncthing.exe`

**错误 3：API not ready**
- 原因：Syncthing 启动需要时间
- 解决：等待 5-10 秒后重试

## 总结

✅ **代码已修改**：添加了自动启动 Syncthing 的逻辑  
✅ **临时方案可用**：`start-with-syncthing.bat` 可正常工作  
⚠️ **需要重新编译**：在 RAD Studio 中编译项目以启用自动启动功能  
✅ **Syncthing 已就绪**：v2.1.1 已安装并可正常运行  

**下一步**：在 RAD Studio 中重新编译 DeepSync，然后测试自动启动功能。
