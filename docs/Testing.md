# DeepSync 聆彸恅紫

**唳掛**: v1.1.1
**載陔奀潔**: 2026-03-11

---

## 衙扴

DeepSync 妏蚚 DUnitX 聆彸遺殤輛俴等啋聆彸﹜摩傖聆彸睿蚚誧俴峈耀攜聆彸??
俋窒攬衭聆彸肮奀統??[聆彸婦俋聆??md](聆彸婦俋聆??md)﹝蜆等醱砃準羲楷聆彸氪ㄛ擄蝴雄﹜儂蹈桶﹜肮祭﹜煦砅躉﹜蟈宒測燴迵恀枙毀嚏跡宒??
---

## 聆彸苀數

| 硌梓 | 杅??|
|------|---------|
| 軞聆彸杅 | 322 |
| 籵徹 | 319 |
| 綺謹 | 3 |
| 囮啖 | 0 |
| 籵徹??| 99.1% |
| 聆彸恅璃 | 18 |

> 價盄懂埭??026-03-11 堍俴 `bin\Win64\Debug\DeepSyncTests.exe` 講聆彸ㄗ諷秶怢珆尨 `322 found / 319 passed / 3 ignored`ㄘ??
---

## 聆彸恅璃等

| 恅璃 | 鏡扴 | 聆彸??|
|------|------|--------|
| `DeepSyncTests.dpr` | 翋聆彸砐??| - |
| `TestStoragePaths.pas` | DeepBase RootPath / data 繚噤寞毓趙聆??| 3 |
| `TestTaskManager.pas` | 昢奪燴聆??| 17 |
| `TestTaskManagerSmoke.pas` | 昢奪燴簸捈聆??| 3 |
| `TestAtomicWrite.pas` | 埻赽迡聆彸 | 8 |
| `TestAsyncLogger.pas` | 祑祭祩聆彸 | 6 |
| `TestTCPTransfer.pas` | TCP 換怀聆彸 | 27 |
| `TestParallelTransfer.pas` | 甜俴換怀聆彸 | 24 |
| `TestThumbnailGenerator.pas` | 坫謹芞汜傖聆??| 18 |
| `TestScreenShare.pas` | 躉僕砅聆彸 | 24 |
| `TestScreenCapture.pas` | 躉眸鳳聆彸 | 24 |
| `TestQuickShareManager.pas` | 辦換奪燴聆??| 3 |
| `TestSyncthingManagement.pas` | Syncthing 奪燴隙寥聆彸 | 4 |
| `TestCloudStorage.pas` | 堁湔揣聆??| 14 |
| `TestStress.pas` | 揤薯聆彸 | 30+ |
| `TestCompatibility.pas` | 潭俶聆??| 40+ |
| `TestUIForms.pas` | UI 敦极聆彸 | 9 |
| `TestSyncIntegration.pas` | 肮祭摩傖聆彸 | 13 |
| `TestUserBehavior.pas` | **蚚誧俴峈聆彸** | **20+** |

---

## 堍俴聆彸

### 韜鍔俴堍??
```batch
bin\Win64\Debug\DeepSyncTests.exe --exitbehavior:Continue --xmlfile:tests\dunitx-results.xml
```

### 賦彆恅璃埮隅

- `tests\dunitx-results.xml`: 掛華忒馱堍俴奀腔梓袧 XML 怀堤
- `tests\dunitx-results-ci.xml`: CI 堍俴莉堤腔梓??XML 怀堤ㄛ珩岆霜阨盄寥紫恅璃
- `tests\_*.log`﹜`tests\*.out.log`﹜`tests\*.err.log`: 還奀淖剿祩ㄛ祥釬峈價盄竘蚚甡擂
- 恅紫笢竘蚚聆彸價盄奀ㄛ眕郔輪珨棒俇淕堍俴腔諷秶怢颯軞睿勤茼 XML 怀堤峈袧

### IDE 堍俴

1. 湖羲 `tests/DeepSyncTests.dpr`
2. 晤祒砐醴 (Ctrl+F9)
3. 堍俴 (F9)

### 等黃堍俴躉僕砅聆彸

```batch
cd tests
dcc64 TestScreenShare_Standalone.dpr
TestScreenShare_Standalone.exe
```

---

## 聆彸煦濬

### 等啋聆彸

| 耀輸 | 聆彸杶璃 | 葡裔囀 |
|------|----------|----------|
| 換怀衪祜 | TTestTransferProtocol | 婦芛﹜婦濬倰﹜CRC32 |
| TCP 換怀 | TTestTCPTransfer | 煦輸換怀﹜剿萸哿??|

### 蚚誧俴峈聆彸 (TestUserBehavior.pas)

| 聆彸濬梗 | 聆彸部劓 |
|----------|----------|
| 絳瑤聆彸 | 遙善掛華??辦換/扢离脹珜??|
| 昢斐膘 | 衄虴怀﹜諾靡備﹜拸虴繚噤﹜眈肮埭醴梓 |
| 昢紱釬 | 雄﹜婃礿﹜刉壺﹜蠶講??婃礿 |
| 桶等蝠誑 | 沓迡佼唗﹜秏﹜晤憮珋衄??|
| 辦換髡夔 | 楷冞恅璃﹜楷冞恅??|
| 渣昫揭燴 | 渣昫珆尨﹜笭彸儂??|
| 傷善??| 俇淕昢馱釬霜ㄗ斐膘↙雄↙婃礿↙刉壺ㄘ |

#### Mock 郪璃

| 郪璃 | 鏡扴 |
|------|------|
| `TMockUIController` | 耀攜 UI 諷秶ㄛ暮翹蚚誧紱釬 |
| `TMockTaskManager` | 耀攜昢奪燴ㄛ聆彸昢 CRUD |
| `TMockFormValidator` | 桶等桄痐ㄛ聆彸怀苺桄 |
| 甜俴換怀 | TTestParallelTransfer | 煦﹜弇芞﹜囀湔茬??|
| 坫謹??| TTestThumbnailGenerator | 芞坫謹芞﹜恅璃芞??|
| 躉眸鳳 | TTestScreenCapture | 崝講晤鎢﹜婄撻倛 |
| 赻巠茼晤鎢 | TTestAdaptiveEncoder | 窐講習謹﹜湍遵赻巠茼 |

### 揤薯聆彸 (TestStress.pas)

| 聆彸杶璃 | 聆彸囀 |
|----------|----------|
| TTestMassFileSync | 100/500/1000 苤恅璃肮??|
| TTestLargeFileTransfer | 10MB/50MB/100MB/500MB 湮恅??|
| TTestConcurrentConnections | 100 扢掘甜楷蟀諉 |
| TTestMemoryPressure | 囀湔揤薯聆彸 |
| TTestQuickShareStress | 辦換揤薯聆彸 |
| TTestFileOperationStress | 恅璃紱釬揤薯聆彸 |

### 潭俶聆??(TestCompatibility.pas)

| 聆彸杶璃 | 聆彸囀 |
|----------|----------|
| TTestNetworkCompatibility | IPv4/IPv6﹜佌??IP |
| TTestProtocolCompatibility | 婦芛﹜CRC32﹜晚賜??|
| TTestFileSystemCompatibility | 酗繚噤﹜Unicode 恅璃??|
| TTestDataFormatCompatibility | UTF-8/UTF-16﹜BOM﹜俴??|
| TTestCrossplatformPath | 繚噤煦路睫﹜UNC |
| TTestTimeCompatibility | UTC﹜ISO8601﹜奀??|

---

## 綺謹腔聆??
眕狟 3 跺聆彸峈酗瘧奀揤薯部劓ㄛ蘇綺謹ㄩ

| 聆彸 | 埻秪 |
|------|------|
| `TTestLargeFileTransfer.Test_Transfer500MB` | Long running test - run manually |
| `TTestConcurrentConnections.Test_100ConcurrentConnections` | Long running test - run manually |
| `TTestMemoryPressure.Test_MemoryLeakCheck` | Very long running test - run manually |

---

## 聆彸饜离

### 遠噫曹講

```ini
# 堁湔揣聆彸??(褫??
S3_ACCESS_KEY=your_access_key
S3_SECRET_KEY=your_secret_key
S3_BUCKET=your_bucket
S3_REGION=us-east-1

# WebDAV 聆彸 (褫??
WEBDAV_URL=https://your.webdav.server/
WEBDAV_USER=username
WEBDAV_PASS=password
```

### 聆彸杅擂醴翹

```
tests/
念岸岸 data/           # 聆彸杅擂恅璃
念岸岸 temp/           # 還奀聆彸恅璃 (赻雄燴)
弩岸岸 output/         # 聆彸怀堤
```

---

## 晤迡陔聆??
### 聆彸耀啣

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
  // 場宎??end;

procedure TTestMyModule.TearDown;
begin
  // 燴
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

### 氝樓善聆彸砐??
1. ??`DeepSyncTests.dpr` 笢氝??uses 竘蚚
2. 晤祒甜堍??
---

## CI/CD 摩傖

### GitHub Actions (尨瞰)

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

## 嘟梤齬壺

### 都獗恀枙

| 恀枙 | 賤樵源偶 |
|------|----------|
| 聆彸閉奀 | 崝樓 `[Timeout(60000)]` 扽??|
| 恅璃坶隅 | 悵 TearDown 庋溫垀衄訧??|
| 囀湔邿穢 | 妏蚚 ReportMemoryLeaksOnShutdown |
| 呴儂囮啖 | 潰脤盄最假睿訧埭噥淰 |

### 覃彸聆彸

```pascal
// 婓聆彸笢氝樓祩
TDUnitX.CurrentRunner.Log(TLogLevel.Information, 'Debug info');
```
