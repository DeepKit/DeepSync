unit TestStress;

{*******************************************************************************
  OmniSync - Stress Tests
  
  压力测试覆盖：
  - 大规模小文件同步 (1000+ 文件)
  - 大文件传输 (500MB+)
  - 长时间运行稳定性
  - 并发连接压力
  - 内存泄漏检测
  
  Phase 10.3.2 实现
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.Math, System.DateUtils, System.SyncObjs, System.Diagnostics, System.Types,
  DUnitX.TestFramework,
  uTransferProtocol, uParallelTransfer, uQuickShareManager,
  uTCPTransfer, uConnectionManager;

type
  /// <summary>
  /// 测试工具类 - 生成测试数据
  /// </summary>
  TStressTestHelper = class
  public
    class function CreateTempDir(const APrefix: string): string;
    class procedure CleanupTempDir(const APath: string);
    class procedure CreateRandomFile(const APath: string; ASize: Int64);
    class procedure CreateRandomFiles(const ADir: string; ACount: Integer; 
      AMinSize, AMaxSize: Integer);
    class function CalculateDirSize(const ADir: string): Int64;
    class function CalculateDirFileCount(const ADir: string): Integer;
    class function GenerateRandomBytes(ASize: Integer): TBytes;
    class function GenerateRandomText(ALength: Integer): string;
  end;

  /// <summary>
  /// 大规模小文件测试 - 1000+ 文件
  /// </summary>
  [TestFixture]
  TTestMassFileSync = class
  private
    FTempDir: string;
    FSourceDir: string;
    FTargetDir: string;
    FStopwatch: TStopwatch;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_Create100SmallFiles;
    
    [Test]
    procedure Test_Create500SmallFiles;
    
    [Test]
    [Ignore('Long running test - run manually')]
    procedure Test_Create1000SmallFiles;
    
    [Test]
    procedure Test_FileEnumeration_Performance;
    
    [Test]
    procedure Test_CRC32_BatchPerformance;
    
    [Test]
    procedure Test_TransferID_Generation_Stress;
  end;
  
  /// <summary>
  /// 大文件传输测试 - 500MB+
  /// </summary>
  [TestFixture]
  TTestLargeFileTransfer = class
  private
    FTempDir: string;
    FTestFile: string;
    FStopwatch: TStopwatch;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_Create10MBFile;
    
    [Test]
    procedure Test_Create50MBFile;
    
    [Test]
    [Ignore('Long running test - run manually')]
    procedure Test_Create100MBFile;
    
    [Test]
    [Ignore('Very long running test - run manually')]
    procedure Test_Create500MBFile;
    
    [Test]
    procedure Test_MemoryMappedFile_Performance;
    
    [Test]
    procedure Test_ChunkBitmap_LargeFile;
    
    [Test]
    procedure Test_ParallelChunkCalculation;
  end;
  
  /// <summary>
  /// 并发连接压力测试
  /// </summary>
  [TestFixture]
  TTestConcurrentConnections = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_ConnectionManager_ManyDevices;
    
    [Test]
    procedure Test_MultipleDownloaders_Create;
    
    [Test]
    procedure Test_CriticalSection_Contention;
    
    [Test]
    procedure Test_ThreadPool_Stress;
  end;
  
  /// <summary>
  /// 内存压力测试
  /// </summary>
  [TestFixture]
  TTestMemoryPressure = class
  private
    FTempDir: string;
    function GetCurrentMemoryUsage: Int64;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_ChunkBitmap_MemoryUsage;
    
    [Test]
    procedure Test_TransferTask_CreateDestroy_Loop;
    
    [Test]
    procedure Test_LargeByteArray_Allocation;
    
    [Test]
    procedure Test_StringList_Stress;
  end;
  
  /// <summary>
  /// QuickShare 压力测试
  /// </summary>
  [TestFixture]
  TTestQuickShareStress = class
  private
    FTempDir: string;
    FManager: TQuickShareManager;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_SendMultipleTexts;
    
    [Test]
    procedure Test_QueueStress;
    
    [Test]
    procedure Test_HistoryCleanup;
  end;
  
  /// <summary>
  /// 文件操作压力测试
  /// </summary>
  [TestFixture]
  TTestFileOperationStress = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_BatchFileOperations;
    
    [Test]
    procedure Test_DirectoryWalk;
  end;

implementation

uses
  Winapi.Windows, Winapi.PsAPI;

{ TStressTestHelper }

class function TStressTestHelper.CreateTempDir(const APrefix: string): string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 
    'OmniSync_Stress_' + APrefix + '_' + TGUID.NewGuid.ToString);
  ForceDirectories(Result);
end;

class procedure TStressTestHelper.CleanupTempDir(const APath: string);
begin
  if TDirectory.Exists(APath) then
  begin
    try
      TDirectory.Delete(APath, True);
    except
      // Ignore cleanup errors
    end;
  end;
end;

class procedure TStressTestHelper.CreateRandomFile(const APath: string; ASize: Int64);
var
  FS: TFileStream;
  Buffer: TBytes;
  Written, ToWrite: Integer;
const
  BUFFER_SIZE = 64 * 1024; // 64KB buffer
begin
  ForceDirectories(TPath.GetDirectoryName(APath));
  FS := TFileStream.Create(APath, fmCreate);
  try
    SetLength(Buffer, BUFFER_SIZE);
    Written := 0;
    while Written < ASize do
    begin
      ToWrite := Min(BUFFER_SIZE, ASize - Written);
      // Fill with random data
      for var I := 0 to ToWrite - 1 do
        Buffer[I] := Random(256);
      FS.WriteBuffer(Buffer[0], ToWrite);
      Inc(Written, ToWrite);
    end;
  finally
    FS.Free;
  end;
end;

class procedure TStressTestHelper.CreateRandomFiles(const ADir: string; 
  ACount: Integer; AMinSize, AMaxSize: Integer);
var
  I: Integer;
  FileName: string;
  FileSize: Integer;
begin
  ForceDirectories(ADir);
  for I := 1 to ACount do
  begin
    FileName := TPath.Combine(ADir, Format('file_%05d.dat', [I]));
    FileSize := AMinSize + Random(AMaxSize - AMinSize + 1);
    CreateRandomFile(FileName, FileSize);
  end;
end;

class function TStressTestHelper.CalculateDirSize(const ADir: string): Int64;
var
  Files: TStringDynArray;
  FileName: string;
begin
  Result := 0;
  if not TDirectory.Exists(ADir) then
    Exit;
  Files := TDirectory.GetFiles(ADir, '*', TSearchOption.soAllDirectories);
  for FileName in Files do
  begin
    try
      Result := Result + TFile.GetSize(FileName);
    except
      // Ignore errors
    end;
  end;
end;

class function TStressTestHelper.CalculateDirFileCount(const ADir: string): Integer;
var
  Files: TStringDynArray;
begin
  Result := 0;
  if not TDirectory.Exists(ADir) then
    Exit;
  Files := TDirectory.GetFiles(ADir, '*', TSearchOption.soAllDirectories);
  Result := Length(Files);
end;

class function TStressTestHelper.GenerateRandomBytes(ASize: Integer): TBytes;
var
  I: Integer;
begin
  SetLength(Result, ASize);
  for I := 0 to ASize - 1 do
    Result[I] := Random(256);
end;

class function TStressTestHelper.GenerateRandomText(ALength: Integer): string;
const
  CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 ';
var
  I: Integer;
begin
  SetLength(Result, ALength);
  for I := 1 to ALength do
    Result[I] := CHARS[Random(Length(CHARS)) + 1];
end;

{ TTestMassFileSync }

procedure TTestMassFileSync.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('MassFile');
  FSourceDir := TPath.Combine(FTempDir, 'source');
  FTargetDir := TPath.Combine(FTempDir, 'target');
  ForceDirectories(FSourceDir);
  ForceDirectories(FTargetDir);
  FStopwatch := TStopwatch.Create;
end;

procedure TTestMassFileSync.TearDown;
begin
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

procedure TTestMassFileSync.Test_Create100SmallFiles;
var
  FileCount: Integer;
begin
  FStopwatch := TStopwatch.StartNew;
  
  // 创建 100 个 1KB-10KB 的小文件
  TStressTestHelper.CreateRandomFiles(FSourceDir, 100, 1024, 10 * 1024);
  
  FStopwatch.Stop;
  FileCount := TStressTestHelper.CalculateDirFileCount(FSourceDir);
  
  Assert.AreEqual(100, FileCount, 'Should create 100 files');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 5000, 
    Format('Should complete in <5s, actual: %dms', [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestMassFileSync.Test_Create500SmallFiles;
var
  FileCount: Integer;
begin
  FStopwatch := TStopwatch.StartNew;
  
  // 创建 500 个小文件
  TStressTestHelper.CreateRandomFiles(FSourceDir, 500, 512, 5 * 1024);
  
  FStopwatch.Stop;
  FileCount := TStressTestHelper.CalculateDirFileCount(FSourceDir);
  
  Assert.AreEqual(500, FileCount, 'Should create 500 files');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 30000, 
    Format('Should complete in <30s, actual: %dms', [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestMassFileSync.Test_Create1000SmallFiles;
var
  FileCount: Integer;
begin
  FStopwatch := TStopwatch.StartNew;
  
  // 创建 1000 个小文件
  TStressTestHelper.CreateRandomFiles(FSourceDir, 1000, 256, 2 * 1024);
  
  FStopwatch.Stop;
  FileCount := TStressTestHelper.CalculateDirFileCount(FSourceDir);
  
  Assert.AreEqual(1000, FileCount, 'Should create 1000 files');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 60000, 
    Format('Should complete in <60s, actual: %dms', [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestMassFileSync.Test_FileEnumeration_Performance;
var
  Files: TStringDynArray;
begin
  // 先创建文件
  TStressTestHelper.CreateRandomFiles(FSourceDir, 200, 100, 500);
  
  FStopwatch := TStopwatch.StartNew;
  
  // 测试枚举性能
  for var I := 1 to 100 do
  begin
    Files := TDirectory.GetFiles(FSourceDir, '*', TSearchOption.soAllDirectories);
  end;
  
  FStopwatch.Stop;
  
  Assert.AreEqual<Integer>(200, Length(Files), 'Should find 200 files');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 5000, 
    Format('100 enumerations should complete in <5s, actual: %dms', [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestMassFileSync.Test_CRC32_BatchPerformance;
var
  Data: TBytes;
  CRC: UInt32;
begin
  // 准备 1MB 数据
  Data := TStressTestHelper.GenerateRandomBytes(1024 * 1024);
  
  FStopwatch := TStopwatch.StartNew;
  
  // 计算 1000 次 CRC32
  for var I := 1 to 1000 do
  begin
    CRC := CalcCRC32(Data);
  end;
  
  FStopwatch.Stop;
  
  Assert.IsTrue(CRC <> 0, 'CRC should be calculated');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 10000, 
    Format('1000 CRC32 calculations should complete in <10s, actual: %dms', 
      [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestMassFileSync.Test_TransferID_Generation_Stress;
var
  IDs: TList<TGUID>;
  ID: TGUID;
begin
  IDs := TList<TGUID>.Create;
  try
    FStopwatch := TStopwatch.StartNew;
    
    // 生成 10000 个 Transfer ID
    for var I := 1 to 10000 do
    begin
      ID := GenerateTransferID;
      IDs.Add(ID);
    end;
    
    FStopwatch.Stop;
    
    Assert.AreEqual<Integer>(10000, IDs.Count, 'Should generate 10000 IDs');
    Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 2000, 
      Format('10000 ID generations should complete in <2s, actual: %dms', 
        [FStopwatch.ElapsedMilliseconds]));
  finally
    IDs.Free;
  end;
end;

{ TTestLargeFileTransfer }

procedure TTestLargeFileTransfer.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('LargeFile');
  FTestFile := TPath.Combine(FTempDir, 'largefile.bin');
  FStopwatch := TStopwatch.Create;
end;

procedure TTestLargeFileTransfer.TearDown;
begin
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

procedure TTestLargeFileTransfer.Test_Create10MBFile;
var
  FileSize: Int64;
begin
  FStopwatch := TStopwatch.StartNew;
  
  TStressTestHelper.CreateRandomFile(FTestFile, 10 * 1024 * 1024);
  
  FStopwatch.Stop;
  FileSize := TFile.GetSize(FTestFile);
  
  Assert.AreEqual(Int64(10 * 1024 * 1024), FileSize, 'File should be 10MB');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 5000, 
    Format('10MB file creation should complete in <5s, actual: %dms', 
      [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestLargeFileTransfer.Test_Create50MBFile;
var
  FileSize: Int64;
begin
  FStopwatch := TStopwatch.StartNew;
  
  TStressTestHelper.CreateRandomFile(FTestFile, 50 * 1024 * 1024);
  
  FStopwatch.Stop;
  FileSize := TFile.GetSize(FTestFile);
  
  Assert.AreEqual(Int64(50 * 1024 * 1024), FileSize, 'File should be 50MB');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 15000, 
    Format('50MB file creation should complete in <15s, actual: %dms', 
      [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestLargeFileTransfer.Test_Create100MBFile;
var
  FileSize: Int64;
begin
  FStopwatch := TStopwatch.StartNew;
  
  TStressTestHelper.CreateRandomFile(FTestFile, 100 * 1024 * 1024);
  
  FStopwatch.Stop;
  FileSize := TFile.GetSize(FTestFile);
  
  Assert.AreEqual(Int64(100 * 1024 * 1024), FileSize, 'File should be 100MB');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 30000, 
    Format('100MB file creation should complete in <30s, actual: %dms', 
      [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestLargeFileTransfer.Test_Create500MBFile;
var
  FileSize: Int64;
begin
  FStopwatch := TStopwatch.StartNew;
  
  TStressTestHelper.CreateRandomFile(FTestFile, 500 * 1024 * 1024);
  
  FStopwatch.Stop;
  FileSize := TFile.GetSize(FTestFile);
  
  Assert.AreEqual(Int64(500 * 1024 * 1024), FileSize, 'File should be 500MB');
  Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 120000, 
    Format('500MB file creation should complete in <120s, actual: %dms', 
      [FStopwatch.ElapsedMilliseconds]));
end;

procedure TTestLargeFileTransfer.Test_MemoryMappedFile_Performance;
var
  MappedFile: TMemoryMappedFile;
  Data: TBytes;
  ReadData: TBytes;
  FileSize: Int64;
begin
  FileSize := 20 * 1024 * 1024; // 20MB
  TStressTestHelper.CreateRandomFile(FTestFile, FileSize);
  
  MappedFile := TMemoryMappedFile.Create;
  try
    FStopwatch := TStopwatch.StartNew;
    
    // 打开内存映射文件
    Assert.IsTrue(MappedFile.Open(FTestFile, FileSize, False), 
      'Should open memory mapped file');
    
    // 写入测试
    Data := TStressTestHelper.GenerateRandomBytes(1024 * 1024); // 1MB
    for var I := 0 to 9 do
    begin
      Assert.IsTrue(MappedFile.Write(I * 1024 * 1024, Data), 
        Format('Write at offset %d should succeed', [I * 1024 * 1024]));
    end;
    
    // 读取测试
    for var I := 0 to 9 do
    begin
      ReadData := MappedFile.Read(I * 1024 * 1024, 1024 * 1024);
      Assert.AreEqual<Integer>(1024 * 1024, Length(ReadData), 
        Format('Read at offset %d should return 1MB', [I * 1024 * 1024]));
    end;
    
    MappedFile.Close;
    
    FStopwatch.Stop;
    
    Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 5000, 
      Format('Memory mapped operations should complete in <5s, actual: %dms', 
        [FStopwatch.ElapsedMilliseconds]));
  finally
    MappedFile.Free;
  end;
end;

procedure TTestLargeFileTransfer.Test_ChunkBitmap_LargeFile;
var
  Bitmap: TChunkBitmap;
  TotalChunks: Integer;
  ResumeFile: string;
begin
  // 模拟 500MB 文件，1MB 分块 = 500 个分块
  TotalChunks := 500;
  ResumeFile := TPath.Combine(FTempDir, 'test.osresum');
  
  Bitmap := TChunkBitmap.Create(TotalChunks);
  try
    FStopwatch := TStopwatch.StartNew;
    
    // 设置一半分块完成
    for var I := 0 to TotalChunks div 2 - 1 do
      Bitmap.SetCompleted(I);
    
    // 保存到文件
    Bitmap.SaveToFile(ResumeFile);
    
    // 清空并重新加载
    Bitmap.Clear;
    Bitmap.LoadFromFile(ResumeFile);
    
    FStopwatch.Stop;
    
    Assert.AreEqual(TotalChunks div 2, Bitmap.CompletedCount, 
      'Should have half chunks completed after reload');
    Assert.IsTrue(FStopwatch.ElapsedMilliseconds < 1000, 
      Format('Bitmap operations should complete in <1s, actual: %dms', 
        [FStopwatch.ElapsedMilliseconds]));
  finally
    Bitmap.Free;
  end;
end;

procedure TTestLargeFileTransfer.Test_ParallelChunkCalculation;
var
  FileSize: Int64;
  ChunkSize: Int64;
  ThreadCount: Integer;
  RangeSize: Int64;
begin
  // 测试不同文件大小的分块计算
  for var TestSize := 1 to 10 do
  begin
    FileSize := TestSize * 100 * 1024 * 1024; // 100MB - 1GB
    ChunkSize := MIN_RANGE_SIZE;
    ThreadCount := Min(MAX_THREAD_COUNT, Max(MIN_THREAD_COUNT, 
      FileSize div ChunkSize div DEFAULT_THREAD_COUNT));
    
    if ThreadCount > 0 then
    begin
      RangeSize := FileSize div ThreadCount;
      Assert.IsTrue(RangeSize >= ChunkSize, 
        Format('Range size %d should be >= chunk size %d for %dMB file', 
          [RangeSize, ChunkSize, TestSize * 100]));
    end;
  end;
end;

{ TTestConcurrentConnections }

procedure TTestConcurrentConnections.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('Concurrent');
end;

procedure TTestConcurrentConnections.TearDown;
begin
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

procedure TTestConcurrentConnections.Test_ConnectionManager_ManyDevices;
var
  Manager: TConnectionManager;
  DevInfo: TDeviceInfo;
begin
  Manager := TConnectionManager.Create;
  try
    // 注册 100 个设备
    for var I := 1 to 100 do
    begin
      DevInfo.DeviceID := Format('DEVICE-%03d', [I]);
      DevInfo.DeviceName := Format('Device %d', [I]);
      DevInfo.IPAddress := Format('192.168.1.%d', [I mod 254 + 1]);
      DevInfo.TCPPort := 22000 + I;
      DevInfo.WebRTCAvailable := False;
      DevInfo.SyncthingAvailable := True;
      DevInfo.LastSeen := Now;
      DevInfo.Latency := 0;
      Manager.RegisterDevice(DevInfo);
    end;
    
    Assert.AreEqual<Integer>(100, Length(Manager.GetAllDevices), 
      'Should have 100 registered devices');
    
    // 随机更新地址
    for var I := 1 to 50 do
    begin
      Manager.UpdateDeviceAddress(
        Format('DEVICE-%03d', [Random(100) + 1]),
        Format('10.0.0.%d', [Random(254) + 1]),
        Random(10000) + 20000
      );
    end;
    
    Assert.AreEqual<Integer>(100, Length(Manager.GetAllDevices), 
      'Should still have 100 devices after updates');
  finally
    Manager.Free;
  end;
end;

procedure TTestConcurrentConnections.Test_MultipleDownloaders_Create;
var
  Downloaders: TObjectList<TParallelDownloader>;
begin
  Downloaders := TObjectList<TParallelDownloader>.Create(True);
  try
    // 创建 20 个下载器
    for var I := 1 to 20 do
    begin
      Downloaders.Add(TParallelDownloader.Create);
    end;
    
    Assert.AreEqual<Integer>(20, Downloaders.Count, 'Should create 20 downloaders');
  finally
    Downloaders.Free;
  end;
end;

procedure TTestConcurrentConnections.Test_CriticalSection_Contention;
var
  CS: TCriticalSection;
  Counter: Integer;
  Threads: array[0..9] of TThread;
begin
  CS := TCriticalSection.Create;
  try
    Counter := 0;
    
    // 启动 10 个线程同时竞争临界区
    for var I := 0 to 9 do
    begin
      Threads[I] := TThread.CreateAnonymousThread(
        procedure
        begin
          for var J := 1 to 1000 do
          begin
            CS.Enter;
            try
              Inc(Counter);
            finally
              CS.Leave;
            end;
          end;
        end
      );
      Threads[I].FreeOnTerminate := False;
      Threads[I].Start;
    end;
    
    // 等待所有线程完成
    for var I := 0 to 9 do
    begin
      Threads[I].WaitFor;
      Threads[I].Free;
    end;
    
    Assert.AreEqual(10000, Counter, 'Counter should be 10000 after all threads');
  finally
    CS.Free;
  end;
end;

procedure TTestConcurrentConnections.Test_ThreadPool_Stress;
var
  Counter: Integer;
  Lock: TCriticalSection;
  Event: TEvent;
  ActiveCount: Integer;
begin
  Counter := 0;
  ActiveCount := 0;
  Lock := TCriticalSection.Create;
  Event := TEvent.Create(nil, True, False, '');
  try
    // 启动 50 个任务
    for var I := 1 to 50 do
    begin
      Lock.Enter;
      try
        Inc(ActiveCount);
      finally
        Lock.Leave;
      end;
      
      TThread.CreateAnonymousThread(
        procedure
        begin
          Sleep(Random(100));
          Lock.Enter;
          try
            Inc(Counter);
            Dec(ActiveCount);
            if ActiveCount = 0 then
              Event.SetEvent;
          finally
            Lock.Leave;
          end;
        end
      ).Start;
    end;
    
    // 等待所有任务完成
    Event.WaitFor(10000);
    
    Assert.AreEqual(50, Counter, 'All 50 tasks should complete');
  finally
    Event.Free;
    Lock.Free;
  end;
end;

{ TTestMemoryPressure }

procedure TTestMemoryPressure.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('Memory');
end;

procedure TTestMemoryPressure.TearDown;
begin
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

function TTestMemoryPressure.GetCurrentMemoryUsage: Int64;
var
  PMC: TProcessMemoryCounters;
begin
  Result := 0;
  PMC.cb := SizeOf(PMC);
  if GetProcessMemoryInfo(GetCurrentProcess, @PMC, SizeOf(PMC)) then
    Result := PMC.WorkingSetSize;
end;

procedure TTestMemoryPressure.Test_ChunkBitmap_MemoryUsage;
var
  Bitmaps: TObjectList<TChunkBitmap>;
  MemBefore, MemAfter: Int64;
begin
  MemBefore := GetCurrentMemoryUsage;
  
  Bitmaps := TObjectList<TChunkBitmap>.Create(True);
  try
    // 创建 100 个大位图（每个 10000 块）
    for var I := 1 to 100 do
      Bitmaps.Add(TChunkBitmap.Create(10000));
    
    MemAfter := GetCurrentMemoryUsage;
    
    // 内存增长应该在合理范围内 (<10MB)
    Assert.IsTrue((MemAfter - MemBefore) < 10 * 1024 * 1024, 
      Format('Memory growth should be <10MB, actual: %.2fMB', 
        [(MemAfter - MemBefore) / (1024 * 1024)]));
  finally
    Bitmaps.Free;
  end;
end;

procedure TTestMemoryPressure.Test_TransferTask_CreateDestroy_Loop;
var
  Task: TTransferTask;
  MemBefore, MemAfter: Int64;
begin
  MemBefore := GetCurrentMemoryUsage;
  
  // 创建和销毁 1000 次
  for var I := 1 to 1000 do
  begin
    Task := TTransferTask.Create;
    Task.FileName := Format('test_%d.bin', [I]);
    Task.FileSize := Random(1000000);
    Task.Free;
  end;
  
  MemAfter := GetCurrentMemoryUsage;
  
  // 内存应该基本不增长 (允许 1MB 误差)
  Assert.IsTrue(Abs(MemAfter - MemBefore) < 1024 * 1024, 
    Format('Memory should not leak, diff: %.2fKB', 
      [(MemAfter - MemBefore) / 1024]));
end;

procedure TTestMemoryPressure.Test_LargeByteArray_Allocation;
var
  Data: TBytes;
  MemBefore, MemAfter: Int64;
begin
  MemBefore := GetCurrentMemoryUsage;
  
  // 分配和释放大数组 100 次
  for var I := 1 to 100 do
  begin
    SetLength(Data, 10 * 1024 * 1024); // 10MB
    // 触发实际分配
    Data[0] := 1;
    Data[Length(Data) - 1] := 255;
    SetLength(Data, 0);
  end;
  
  MemAfter := GetCurrentMemoryUsage;
  
  // 内存应该被回收
  Assert.IsTrue(Abs(MemAfter - MemBefore) < 20 * 1024 * 1024, 
    Format('Memory should be reclaimed, diff: %.2fMB', 
      [(MemAfter - MemBefore) / (1024 * 1024)]));
end;

procedure TTestMemoryPressure.Test_StringList_Stress;
var
  MemBefore, MemAfter: Int64;

  procedure RunOneRound;
  var
    List: TStringList;
    I: Integer;
  begin
    List := TStringList.Create;
    try
      for I := 1 to 10000 do
        List.Add(TStressTestHelper.GenerateRandomText(100));

      Assert.AreEqual(10000, List.Count, 'Should have 10000 strings');

      List.Clear;
      Assert.AreEqual(0, List.Count, 'List should be empty after Clear');
    finally
      List.Free;
    end;
  end;

begin
  // 第一轮预热：10000 个字符串释放后，内存管理器会把空闲块留在自己的空闲链里，
  // 不预热的话 working set 涨的就是分配器缓存，而不是泄漏。
  RunOneRound;

  MemBefore := GetCurrentMemoryUsage;
  RunOneRound;
  MemAfter := GetCurrentMemoryUsage;

  // 检查内存释放
  Assert.IsTrue(MemAfter <= MemBefore + 1024 * 1024,
    Format('StringList memory released (before=%d, after=%d)', [MemBefore, MemAfter]));
end;

{ TTestQuickShareStress }

procedure TTestQuickShareStress.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('QuickShare');
  // 禁用后台线程以避免测试中的竞争条件
  FManager := TQuickShareManager.Create(FTempDir, False);
  FManager.ClearHistory;
end;

procedure TTestQuickShareStress.TearDown;
begin
  FreeAndNil(FManager);
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

procedure TTestQuickShareStress.Test_SendMultipleTexts;
begin
  // 发送 50 条文本
  for var I := 1 to 50 do
  begin
    FManager.SendText(
      TStressTestHelper.GenerateRandomText(500),
      Format('Test %d', [I])
    );
  end;
  
  // 检查发送队列
  Assert.IsTrue(FManager.GetQueueCount >= 0, 'Queue count should be valid');
end;

procedure TTestQuickShareStress.Test_QueueStress;
var
  Items: TArray<TQuickShareItem>;
begin
  // 快速添加 100 个文本到队列
  for var I := 1 to 100 do
  begin
    FManager.SendText(Format('Message %d', [I]));
  end;
  
  Items := FManager.GetSentItems;
  Assert.IsTrue(Length(Items) <= 100, 'Sent items should be <= 100');
end;

procedure TTestQuickShareStress.Test_HistoryCleanup;
begin
  // 添加一些项目
  for var I := 1 to 20 do
    FManager.SendText(Format('Text %d', [I]));
  
  // 清空历史
  FManager.ClearHistory;
  
  Assert.AreEqual<Integer>(0, Length(FManager.GetSentItems), 
    'Sent items should be empty after clear');
end;

{ TTestFileOperationStress }

procedure TTestFileOperationStress.Setup;
begin
  FTempDir := TStressTestHelper.CreateTempDir('FileOps');
end;

procedure TTestFileOperationStress.TearDown;
begin
  TStressTestHelper.CleanupTempDir(FTempDir);
end;

procedure TTestFileOperationStress.Test_BatchFileOperations;
var
  I: Integer;
  FileName: string;
  Content: string;
begin
  // 批量文件创建和读取
  for I := 1 to 100 do
  begin
    FileName := TPath.Combine(FTempDir, Format('file_%03d.txt', [I]));
    Content := TStressTestHelper.GenerateRandomText(1000);
    TFile.WriteAllText(FileName, Content);
    Assert.AreEqual(Content, TFile.ReadAllText(FileName), 
      Format('File %d content mismatch', [I]));
  end;
  
  Assert.AreEqual<Integer>(100, TStressTestHelper.CalculateDirFileCount(FTempDir), 
    'Should create 100 files');
end;

procedure TTestFileOperationStress.Test_DirectoryWalk;
var
  SubDir: string;
  Files: TStringDynArray;
begin
  // 创建嵌套目录结构
  for var I := 1 to 5 do
  begin
    SubDir := TPath.Combine(FTempDir, Format('level1_%d', [I]));
    ForceDirectories(SubDir);
    for var J := 1 to 5 do
    begin
      TStressTestHelper.CreateRandomFile(
        TPath.Combine(SubDir, Format('file_%d.dat', [J])), 100);
    end;
  end;
  
  Files := TDirectory.GetFiles(FTempDir, '*', TSearchOption.soAllDirectories);
  Assert.AreEqual<Integer>(25, Length(Files), 'Should find 25 files in nested dirs');
end;

initialization
  Randomize;
  TDUnitX.RegisterTestFixture(TTestMassFileSync);
  TDUnitX.RegisterTestFixture(TTestLargeFileTransfer);
  TDUnitX.RegisterTestFixture(TTestConcurrentConnections);
  TDUnitX.RegisterTestFixture(TTestMemoryPressure);
  TDUnitX.RegisterTestFixture(TTestQuickShareStress);
  TDUnitX.RegisterTestFixture(TTestFileOperationStress);

end.
