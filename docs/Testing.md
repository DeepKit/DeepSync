# DeepSync 测试文档

**版本**: v1.1.1
**更新时间**: 2026-03-11

---

## 概述

DeepSync 使用 DUnitX 测试框架进行单元测试、集成测试和用户行为模拟测试??
外部朋友测试请同时参??[测试包外测清??md](测试包外测清??md)。该清单面向非开发测试者，聚焦启动、机器列表、同步、分享屏幕、链式代理与问题反馈格式??
---

## 测试统计

| 指标 | 数??|
|------|---------|
| 总测试数 | 322 |
| 通过 | 319 |
| 忽略 | 3 |
| 失败 | 0 |
| 通过??| 99.1% |
| 测试文件 | 18 |

> 基线来源??026-03-11 运行 `bin\Win64\Debug\DeepSyncTests.exe` 全量测试（控制台显示 `322 found / 319 passed / 3 ignored`）??
---

## 测试文件清单

| 文件 | 描述 | 测试??|
|------|------|--------|
| `DeepSyncTests.dpr` | 主测试项??| - |
| `TestStoragePaths.pas` | DeepBase RootPath / data 路径规范化测??| 3 |
| `TestTaskManager.pas` | 任务管理器测??| 17 |
| `TestTaskManagerSmoke.pas` | 任务管理器冒烟测??| 3 |
| `TestAtomicWrite.pas` | 原子写入测试 | 8 |
| `TestAsyncLogger.pas` | 异步日志测试 | 6 |
| `TestTCPTransfer.pas` | TCP 传输测试 | 27 |
| `TestParallelTransfer.pas` | 并行传输测试 | 24 |
| `TestThumbnailGenerator.pas` | 缩略图生成测??| 18 |
| `TestScreenShare.pas` | 屏幕共享测试 | 24 |
| `TestScreenCapture.pas` | 屏幕捕获测试 | 24 |
| `TestQuickShareManager.pas` | 快传管理器测??| 3 |
| `TestSyncthingManagement.pas` | Syncthing 管理回归测试 | 4 |
| `TestCloudStorage.pas` | 云存储测??| 14 |
| `TestStress.pas` | 压力测试 | 30+ |
| `TestCompatibility.pas` | 兼容性测??| 40+ |
| `TestUIForms.pas` | UI 窗体测试 | 9 |
| `TestSyncIntegration.pas` | 同步集成测试 | 13 |
| `TestUserBehavior.pas` | **用户行为测试** | **20+** |

---

## 运行测试

### 命令行运??
```batch
bin\Win64\Debug\DeepSyncTests.exe --exitbehavior:Continue --xmlfile:tests\dunitx-results.xml
```

### 结果文件约定

- `tests\dunitx-results.xml`: 本地手工运行时的标准 XML 输出
- `tests\dunitx-results-ci.xml`: CI 运行产出的标??XML 输出，也是流水线归档文件
- `tests\_*.log`、`tests\*.out.log`、`tests\*.err.log`: 临时诊断日志，不作为基线引用依据
- 文档中引用测试基线时，以最近一次完整运行的控制台汇总和对应 XML 输出为准

### IDE 运行

1. 打开 `tests/DeepSyncTests.dpr`
2. 编译项目 (Ctrl+F9)
3. 运行 (F9)

### 单独运行屏幕共享测试

```batch
cd tests
dcc64 TestScreenShare_Standalone.dpr
TestScreenShare_Standalone.exe
```

---

## 测试分类

### 单元测试

| 模块 | 测试套件 | 覆盖内容 |
|------|----------|----------|
| 传输协议 | TTestTransferProtocol | 包头、包类型、CRC32 |
| TCP 传输 | TTestTCPTransfer | 分块传输、断点续??|

### 用户行为测试 (TestUserBehavior.pas)

| 测试类别 | 测试场景 |
|----------|----------|
| 导航测试 | 切换到本地任??快传/设置等页??|
| 任务创建 | 有效输入、空名称、无效路径、相同源目标 |
| 任务操作 | 启动、暂停、删除、批量启??暂停 |
| 表单交互 | 填写顺序、取消、编辑现有任??|
| 快传功能 | 发送文件、发送文??|
| 错误处理 | 错误显示、重试机??|
| 端到??| 完整任务工作流（创建→启动→暂停→删除） |

#### Mock 组件

| 组件 | 描述 |
|------|------|
| `TMockUIController` | 模拟 UI 控制器，记录用户操作 |
| `TMockTaskManager` | 模拟任务管理器，测试任务 CRUD |
| `TMockFormValidator` | 表单验证器，测试输入校验 |
| 并行传输 | TTestParallelTransfer | 分片、位图、内存映??|
| 缩略??| TTestThumbnailGenerator | 图片缩略图、文件图??|
| 屏幕捕获 | TTestScreenCapture | 增量编码、脏矩形 |
| 自适应编码 | TTestAdaptiveEncoder | 质量策略、带宽自适应 |

### 压力测试 (TestStress.pas)

| 测试套件 | 测试内容 |
|----------|----------|
| TTestMassFileSync | 100/500/1000 小文件同??|
| TTestLargeFileTransfer | 10MB/50MB/100MB/500MB 大文??|
| TTestConcurrentConnections | 100 设备并发连接 |
| TTestMemoryPressure | 内存压力测试 |
| TTestQuickShareStress | 快传压力测试 |
| TTestFileOperationStress | 文件操作压力测试 |

### 兼容性测??(TestCompatibility.pas)

| 测试套件 | 测试内容 |
|----------|----------|
| TTestNetworkCompatibility | IPv4/IPv6、私??IP |
| TTestProtocolCompatibility | 包头、CRC32、边界??|
| TTestFileSystemCompatibility | 长路径、Unicode 文件??|
| TTestDataFormatCompatibility | UTF-8/UTF-16、BOM、行??|
| TTestCrossplatformPath | 路径分隔符、UNC |
| TTestTimeCompatibility | UTC、ISO8601、时??|

---

## 忽略的测??
以下 3 个测试为长耗时压力场景，默认忽略：

| 测试 | 原因 |
|------|------|
| `TTestLargeFileTransfer.Test_Transfer500MB` | Long running test - run manually |
| `TTestConcurrentConnections.Test_100ConcurrentConnections` | Long running test - run manually |
| `TTestMemoryPressure.Test_MemoryLeakCheck` | Very long running test - run manually |

---

## 测试配置

### 环境变量

```ini
# 云存储测试凭??(可??
S3_ACCESS_KEY=your_access_key
S3_SECRET_KEY=your_secret_key
S3_BUCKET=your_bucket
S3_REGION=us-east-1

# WebDAV 测试 (可??
WEBDAV_URL=https://your.webdav.server/
WEBDAV_USER=username
WEBDAV_PASS=password
```

### 测试数据目录

```
tests/
├── data/           # 测试数据文件
├── temp/           # 临时测试文件 (自动清理)
└── output/         # 测试输出
```

---

## 编写新测??
### 测试模板

```pascal
unit TestMyModule;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestMyModule = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure TestBasicFunction;
    
    [Test]
    [TestCase('Case1', '1,2,3')]
    [TestCase('Case2', '4,5,9')]
    procedure TestWithParams(A, B, Expected: Integer);
  end;

implementation

procedure TTestMyModule.Setup;
begin
  // 初始??end;

procedure TTestMyModule.TearDown;
begin
  // 清理
end;

procedure TTestMyModule.TestBasicFunction;
begin
  Assert.IsTrue(True);
end;

procedure TTestMyModule.TestWithParams(A, B, Expected: Integer);
begin
  Assert.AreEqual(Expected, A + B);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestMyModule);

end.
```

### 添加到测试项??
1. ??`DeepSyncTests.dpr` 中添??uses 引用
2. 编译并运??
---

## CI/CD 集成

### GitHub Actions (示例)

```yaml
- name: Build Tests
  run: |
    call "%BDS%\bin\rsvars.bat"
    set "UNIT_PATHS=%CD%;%CD%\src\core;%CD%\src\frames;%CD%\src\forms;%CD%\..\DeepBase\Core;%CD%\..\DeepBase\FMX"
    dcc64.exe -Q -B -CC -NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;DUnitX;DUnitX.Loggers -U"%UNIT_PATHS%" -E"%CD%\bin\Win64\Debug" -N0"%CD%\bin\Win64\Debug" -DDEBUG tests\DeepSyncTests.dpr

- name: Run Tests
  run: |
    .\bin\Win64\Debug\DeepSyncTests.exe --exitbehavior:Continue --xmlfile:tests\dunitx-results-ci.xml
```

---

## 故障排除

### 常见问题

| 问题 | 解决方案 |
|------|----------|
| 测试超时 | 增加 `[Timeout(60000)]` 属??|
| 文件锁定 | 确保 TearDown 释放所有资??|
| 内存泄漏 | 使用 ReportMemoryLeaksOnShutdown |
| 随机失败 | 检查线程安全和资源竞争 |

### 调试测试

```pascal
// 在测试中添加日志
TDUnitX.CurrentRunner.Log(TLogLevel.Information, 'Debug info');
```
