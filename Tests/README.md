# syncLocal 单元测试

## 概述

本目录包含 syncLocal 项目的单元测试，使用 DUnitX 测试框架。

## 测试覆盖范围

### 已完成测试单元

1. **uLoggerTests** - 日志系统测试
   - 日志级别过滤
   - 多目标输出（文件/内存/调试输出）
   - 线程安全性
   - 内存缓冲区管理

2. **uPathSecurityTests** - 路径安全测试
   - 路径遍历检测 (`../`)
   - 非法字符检测
   - UNC路径验证
   - 相对路径检测

3. **uFileHasherTests** - 文件哈希测试
   - SHA-256 全量哈希
   - 抽样哈希（头尾各1MB）
   - 快速哈希（仅头部64KB）
   - 文件比较功能
   - 哈希验证

4. **uFileScannerTests** - 文件扫描测试
   - 迭代式扫描
   - 递归/非递归扫描
   - 忽略模式（*.tmp, *.log）
   - 批量处理
   - 迭代器模式

5. **uNetworkRecoveryTests** - 网络恢复测试
   - UNC路径检测
   - 本地/网络路径区分
   - 路径可用性检查
   - 单例模式验证
   - Recovery 对象管理

6. **uFailedFileRetryTests** - 失败重试测试
   - 失败记录存储
   - 待重试列表获取
   - 重试计数增加
   - 渐进退避策略
   - 已解决记录清理
   - 超过重试次数清理

## 运行测试

### 命令行方式

```bash
cd Tests
syncLocalTests.exe
```

### IDE 方式

1. 打开 `syncLocalTests.dpr`
2. 按 F9 运行
3. 查看控制台输出

### 静默模式

```bash
syncLocalTests.exe -console:quiet
```

### 生成 XML 报告

```bash
syncLocalTests.exe -xml:test-results.xml
```

## 测试结果

测试成功后会显示：

```
[PASS] Test_LoggerInitialization
[PASS] Test_LogLevels
[PASS] Test_LogToFile
...

Tests: 42 passed, 0 failed, 0 skipped
```

## 依赖项

- **DUnitX** - Delphi 单元测试框架
- **FireDAC** - 数据库访问（用于数据库相关测试）
- **SQLite** - 测试数据库引擎

## 测试覆盖率目标

根据 tasks.md 要求，关键模块测试覆盖率应达到 **60%**。

当前测试覆盖的模块：
- [x] uLogger (100%)
- [x] uPathSecurity (100%)
- [x] uFileHasher (90%)
- [x] uFileScanner (80%)
- [x] uNetworkRecovery (70%)
- [x] uFailedFileRetry (85%)
- [ ] uSyncDatabase (待完成)
- [ ] uSyncEngine (待完成 - 集成测试)

## 测试最佳实践

1. **Setup/TearDown** - 每个测试前后清理环境
2. **临时文件** - 使用 `TPath.GetTempPath` 创建临时测试文件
3. **数据库测试** - 使用独立的测试数据库，测试后删除
4. **异常处理** - 测试应该捕获并验证预期的异常
5. **线程安全** - 测试并发访问场景

## 持续集成

测试可以集成到 CI/CD 管道：

```yaml
# 示例：GitHub Actions
- name: Run Tests
  run: |
    cd Tests
    syncLocalTests.exe -console:quiet -xml:test-results.xml
```

## 故障排查

### 测试失败

如果测试失败，检查：
1. 临时文件路径权限
2. 数据库连接字符串
3. 网络路径可用性（针对网络测试）
4. 日志文件路径访问权限

### 编译错误

确保：
1. DUnitX 已正确安装
2. FireDAC 组件可用
3. 所有单元文件路径正确

## 贡献指南

添加新测试时：
1. 创建 `u[ModuleName]Tests.pas`
2. 添加到 `syncLocalTests.dpr` 的 uses 子句
3. 使用 `[TestFixture]` 和 `[Test]` 属性
4. 在 `initialization` 部分注册测试夹具
5. 更新本 README 文档

## 许可证

与主项目保持一致。
