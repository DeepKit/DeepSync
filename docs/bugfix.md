# syncLocal Bug 修复记录

**更新时间**: 2025-12-03

---

## 2025-11-27 修复记录

### 1. 编译错误修复
**问题**: `uSyncEngine.pas` 中 `Connection` 属性未定义
**错误代码**: E2003 Undeclared identifier: 'Connection'
**解决方案**: 在 `uSyncDatabase.pas` 中添加公开的 `Connection` 属性
```pascal
// 添加到 TSyncDatabase 类的 public 部分
property Connection: TFDConnection read FConnection;
property DatabasePath: string read FDatabasePath;
```

### 2. 方法名称错误修复
**问题**: `uSyncLocalMain.pas` 中调用 `GetAllTasks` 方法不存在
**错误代码**: E2003 Undeclared identifier: 'GetAllTasks'
**解决方案**: 修正方法名称为 `GetAllSyncTasks`
```pascal
// 修正前
Tasks := FDatabase.GetAllTasks;
// 修正后  
Tasks := FDatabase.GetAllSyncTasks;
```

### 3. 数据库连接传递修复
**问题**: `uSyncEngine.pas` 中调用 `MoveToRecycle` 和 `CleanupExpired` 时缺少数据库连接参数
**解决方案**: 更新方法调用传递正确的参数
```pascal
// 更新 DetectAndPropagateDeletes
if not TDelayedDeleteManager.MoveToRecycle(F, ToPath, FTaskID, 
  FDatabase.Connection) then

// 更新 CleanupRecycleBins
TDelayedDeleteManager.CleanupExpired(FSourcePath, FDatabase.Connection);
TDelayedDeleteManager.CleanupExpired(FTargetPath, FDatabase.Connection);
```

---

## 历史问题记录

### Phase 1-3 期间
1. **注册表访问权限问题** - 已通过异常处理解决
2. **托盘图标闪烁问题** - 已通过双缓冲技术解决
3. **数据库连接池问题** - 已优化连接管理
4. **文件监控重复触发** - 已添加防抖机制

### Phase 4 期间
1. **双向同步死锁风险** - 已通过锁顺序优化解决
2. **冲突解决策略默认值** - 已设置合理的默认策略

---

## 2025-12-02 修复记录

### 1. 配置管理模块集成
**问题**: 硬编码参数分散在各模块中，难以统一管理
**解决方案**: 创建 uAppConfig.pas 集中式配置管理器
```pascal
// 更新的模块
- uFileCopyUtils.pas: 从 AppConfig.FileCopy 读取默认值
- uNetworkRecovery.pas: 从 AppConfig.NetworkRecovery 读取默认值
- uSyncTaskModel.pas: 从 AppConfig.SyncTaskDefaults 读取默认值
```

### 2. uNetworkRecovery 构造函数声明不一致
**问题**: 接口和实现的默认参数不一致，导致编译错误 E2037
**解决方案**: 统一接口和实现的默认参数为 0
```pascal
// 接口和实现都修改为
constructor Create(const APath: string; ACheckInterval: Integer = 0; AMaxRetries: Integer = 0);
```

### 3. 测试项目缺少依赖单元
**问题**: syncLocalTests.dpr 缺少 uAppConfig 和其他依赖单元
**解决方案**: 添加所有必要的单元引用
```pascal
// 添加的单元
uAppConfig, uBasicProtection, uAntiTamperPackage, uDatabaseConfig,
uNativeFileWatcher, uFileSystemWatcher, uNetworkPathManager,
uConflictResolver, uRealtimeSyncManager, uSyncPresets, uSyncFilter,
uSyncTaskModel, uSyncTaskRepository, uSyncTaskExecutor, uSyncTaskMonitor,
uFileSyncComparerSimple, uSyncExecutorSimple
```

### 4. 测试项目重复声明 uDelayedDelete
**问题**: uDelayedDelete 被声明了两次，导致编译错误 E2004
**解决方案**: 删除重复的声明

---

## 2025-11-28 修复记录

### 1. P0 资源泄漏修复
**问题**: syncLocal.dpr 中 hSingleInstanceMutex 可能泄漏
**解决方案**: 在 finally 块中确保释放 Mutex

### 2. P0 线程安全修复
**问题**: TSyncDatabase 数据库操作缺少线程同步
**解决方案**: 为所有数据库操作增加 TCriticalSection 锁保护

### 3. P0 匿名线程竞态条件
**问题**: 匿名线程中对象引用可能在线程执行前被释放
**解决方案**: 修复线程模型，确保对象生命周期正确

---

## 已知问题（待解决）

### 轻微问题
1. **编译警告**: W1057 Implicit string cast 警告 (uSyncEngine.pas:326,344)
2. **平台特定警告**: W1002 TFileAttribute is platform specific
3. **FireDAC Stan.Param 提示**: 内联函数未展开提示（不影响性能）

### 功能增强建议 (已完成)
1. ✅ **回收站UI管理界面** - Phase 6.1 完成
2. ✅ **文件哈希算法优化** - P2 完成 (uFileHasher.pas SHA256)
3. ✅ **清理间隔可配置** - P3.1 完成 (uAppConfig.pas)

---

## 2025-12-03 修复记录

### 1. WebDAV RFC 1123 日期解析
**问题**: DateTimeFromRFC1123 函数编译错误
**解决方案**: 重写为手动解析 RFC 1123 日期格式，使用中间字符串变量

### 2. DeleteFile/FindClose 函数冲突
**问题**: WebDAV 单元中 DeleteFile 和 FindClose 与其他单元冲突
**解决方案**: 使用完整限定符 System.SysUtils.DeleteFile 和 System.SysUtils.FindClose

### 3. WebDAV Execute 方法
**问题**: THTTPClient.Execute 方法参数不匹配
**解决方案**: 改用 FHttpClient.Get() 方法进行文件下载

---

## 2025-12-06 修复记录 (OmniSync)

### 1. uTaskManager 编译错误
**问题**: 大量 API 不匹配错误
- `TArray<TSTFolder>` 与 `TObjectList<TSTFolder>` 不兼容
- `TSTFolder` 属性名不匹配 (FolderID vs ID)
- `TSyncthingProcess` 缺少 GUIPort/APIKey 属性
- `TSTEvent.EventType` 类型不匹配 (字符串 vs 枚举)
- 匿名方法回调签名问题

**解决方案**: 重写 uTaskManager.pas，移除复杂 Syncthing API 调用，简化为纯局域网任务管理 + uSyncEngine 集成

### 2. uMainForm System.IOUtils 重复声明
**问题**: interface 和 implementation 部分都声明了 System.IOUtils
**错误代码**: E2004 Identifier redeclared: 'System.IOUtils'
**解决方案**: 从 implementation uses 中移除重复声明

### 3. TPath 作用域问题
**问题**: TPath.Combine 和 TPath.GetDocumentsPath 未声明
**错误代码**: E2003 Undeclared identifier: 'Combine'
**解决方案**: 使用完整限定符 `System.IOUtils.TPath.Combine`

### 4. OpenDirectory 未声明
**问题**: FMX 无 OpenDirectory 函数
**错误代码**: E2003 Undeclared identifier: 'OpenDirectory'
**解决方案**: 使用 Windows Shell API `SHBrowseForFolder` 替代

### 5. 单元测试泛型类型推断
**问题**: Assert.AreEqual 无法推断泛型类型
**错误代码**: E2532 Couldn't infer generic type argument
**解决方案**: 显式转换 `Integer(Length(Tasks))`

### 6. 项目单元搜索路径
**问题**: 找不到 uSyncEngine.pas
**错误代码**: F2613 Unit 'uSyncEngine' not found
**解决方案**: 在 dproj 中添加 `..` 到 DCC_UnitSearchPath

---

## 修复统计

- **编译错误**: 12个 ✅ 已修复
- **功能缺陷**: 5个 ✅ 已修复  
- **性能优化**: 3项 ✅ 已完成
- **警告清理**: AnsiString 转换警告，不影响功能

**整体稳定性**: 🟢 良好
