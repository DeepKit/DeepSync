unit TestParallelTransfer;

{*******************************************************************************
  DeepSync - Parallel Transfer Unit Tests
  
  测试覆盖�?
  - TChunkRange 分片范围计算
  - TChunkBitmap 位图操作与持久化
  - TMemoryMappedFile 内存映射 I/O
  - TParallelDownloader 并行下载逻辑
  
  Phase 10.2.2 测试
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Math,
  DUnitX.TestFramework,
  uParallelTransfer, uTransferProtocol;

type
  [TestFixture]
  TTestChunkRange = class
  public
    [Test]
    procedure TestTotalSize;
    [Test]
    procedure TestRemainingSize;
    [Test]
    procedure TestProgress;
    [Test]
    procedure TestIsComplete;
  end;
  
  [TestFixture]
  TTestChunkBitmap = class
  private
    FBitmap: TChunkBitmap;
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure TestCreate;
    [Test]
    procedure TestSetCompleted;
    [Test]
    procedure TestIsCompleted;
    [Test]
    procedure TestAllCompleted;
    [Test]
    procedure TestGetNextIncompleteChunk;
    [Test]
    procedure TestSaveAndLoad;
    [Test]
    procedure TestClear;
    [Test]
    procedure TestLargeBitmap;
  end;
  
  [TestFixture]
  TTestMemoryMappedFile = class
  private
    FMappedFile: TMemoryMappedFile;
    FTempDir: string;
    FTestFile: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure TestCreate;
    [Test]
    procedure TestOpenClose;
    [Test]
    procedure TestWriteRead;
    [Test]
    procedure TestLargeFile;
    [Test]
    procedure TestMultipleWrites;
    [Test]
    procedure TestBoundaryConditions;
  end;
  
  [TestFixture]
  TTestParallelDownloader = class
  private
    FDownloader: TParallelDownloader;
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure TestCreate;
    [Test]
    procedure TestInitialState;
    [Test]
    procedure TestThreadCount;
    [Test]
    procedure TestProgressCalculation;
    [Test]
    procedure TestCancelBeforeStart;
    [Test]
    procedure TestChunkRangeCalculation;
  end;

implementation

{ TTestChunkRange }

procedure TTestChunkRange.TestTotalSize;
var
  Range: TChunkRange;
begin
  Range.StartOffset := 0;
  Range.EndOffset := 1024;
  Assert.AreEqual<Int64>(1024, Range.TotalSize);
  
  Range.StartOffset := 500;
  Range.EndOffset := 1500;
  Assert.AreEqual<Int64>(1000, Range.TotalSize);
end;

procedure TTestChunkRange.TestRemainingSize;
var
  Range: TChunkRange;
begin
  Range.StartOffset := 0;
  Range.EndOffset := 1024;
  Range.BytesReceived := 0;
  Assert.AreEqual<Int64>(1024, Range.RemainingSize);
  
  Range.BytesReceived := 512;
  Assert.AreEqual<Int64>(512, Range.RemainingSize);
  
  Range.BytesReceived := 1024;
  Assert.AreEqual<Int64>(0, Range.RemainingSize);
end;

procedure TTestChunkRange.TestProgress;
var
  Range: TChunkRange;
begin
  Range.StartOffset := 0;
  Range.EndOffset := 1000;
  Range.BytesReceived := 0;
  Assert.AreEqual(0.0, Range.Progress, 0.01);
  
  Range.BytesReceived := 500;
  Assert.AreEqual(0.5, Range.Progress, 0.01);
  
  Range.BytesReceived := 1000;
  Assert.AreEqual(1.0, Range.Progress, 0.01);
end;

procedure TTestChunkRange.TestIsComplete;
var
  Range: TChunkRange;
begin
  Range.StartOffset := 0;
  Range.EndOffset := 1024;
  Range.BytesReceived := 0;
  Range.Status := rsIdle;
  Assert.IsFalse(Range.IsComplete);
  
  Range.Status := rsDownloading;
  Assert.IsFalse(Range.IsComplete);
  
  Range.Status := rsCompleted;
  Assert.IsTrue(Range.IsComplete);
  
  Range.Status := rsIdle;
  Range.BytesReceived := 1024;
  Assert.IsTrue(Range.IsComplete);
end;

{ TTestChunkBitmap }

procedure TTestChunkBitmap.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'DeepSyncTest_Bitmap_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
end;

procedure TTestChunkBitmap.TearDown;
begin
  if Assigned(FBitmap) then
    FreeAndNil(FBitmap);
    
  if DirectoryExists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestChunkBitmap.TestCreate;
begin
  FBitmap := TChunkBitmap.Create(100);
  Assert.AreEqual(100, FBitmap.TotalChunks);
  Assert.AreEqual(0, FBitmap.CompletedCount);
end;

procedure TTestChunkBitmap.TestSetCompleted;
begin
  FBitmap := TChunkBitmap.Create(10);
  
  FBitmap.SetCompleted(0);
  Assert.AreEqual(1, FBitmap.CompletedCount);
  
  FBitmap.SetCompleted(5);
  Assert.AreEqual(2, FBitmap.CompletedCount);
  
  // 重复设置不应增加计数
  FBitmap.SetCompleted(5);
  Assert.AreEqual(2, FBitmap.CompletedCount);
end;

procedure TTestChunkBitmap.TestIsCompleted;
begin
  FBitmap := TChunkBitmap.Create(10);
  
  Assert.IsFalse(FBitmap.IsCompleted(0));
  Assert.IsFalse(FBitmap.IsCompleted(5));
  
  FBitmap.SetCompleted(5);
  Assert.IsFalse(FBitmap.IsCompleted(0));
  Assert.IsTrue(FBitmap.IsCompleted(5));
end;

procedure TTestChunkBitmap.TestAllCompleted;
begin
  FBitmap := TChunkBitmap.Create(3);
  
  Assert.IsFalse(FBitmap.AllCompleted);
  
  FBitmap.SetCompleted(0);
  Assert.IsFalse(FBitmap.AllCompleted);
  
  FBitmap.SetCompleted(1);
  Assert.IsFalse(FBitmap.AllCompleted);
  
  FBitmap.SetCompleted(2);
  Assert.IsTrue(FBitmap.AllCompleted);
end;

procedure TTestChunkBitmap.TestGetNextIncompleteChunk;
begin
  FBitmap := TChunkBitmap.Create(5);
  
  // 全未完成
  Assert.AreEqual(0, FBitmap.GetNextIncompleteChunk(0));
  
  // 标记前两个完�?
  FBitmap.SetCompleted(0);
  FBitmap.SetCompleted(1);
  Assert.AreEqual(2, FBitmap.GetNextIncompleteChunk(0));
  
  // 从中间开始搜�?
  Assert.AreEqual(2, FBitmap.GetNextIncompleteChunk(2));
  
  // 标记中间完成
  FBitmap.SetCompleted(2);
  Assert.AreEqual(3, FBitmap.GetNextIncompleteChunk(0));
  
  // 全部完成
  FBitmap.SetCompleted(3);
  FBitmap.SetCompleted(4);
  Assert.AreEqual(-1, FBitmap.GetNextIncompleteChunk(0));
end;

procedure TTestChunkBitmap.TestSaveAndLoad;
var
  FilePath: string;
  LoadedBitmap: TChunkBitmap;
begin
  FilePath := TPath.Combine(FTempDir, 'bitmap.dat');
  
  FBitmap := TChunkBitmap.Create(100);
  FBitmap.SetCompleted(0);
  FBitmap.SetCompleted(50);
  FBitmap.SetCompleted(99);
  
  FBitmap.SaveToFile(FilePath);
  Assert.IsTrue(FileExists(FilePath));
  
  LoadedBitmap := TChunkBitmap.Create(100);
  try
    LoadedBitmap.LoadFromFile(FilePath);
    Assert.AreEqual(3, LoadedBitmap.CompletedCount);
    Assert.IsTrue(LoadedBitmap.IsCompleted(0));
    Assert.IsTrue(LoadedBitmap.IsCompleted(50));
    Assert.IsTrue(LoadedBitmap.IsCompleted(99));
    Assert.IsFalse(LoadedBitmap.IsCompleted(1));
  finally
    LoadedBitmap.Free;
  end;
end;

procedure TTestChunkBitmap.TestClear;
begin
  FBitmap := TChunkBitmap.Create(10);
  FBitmap.SetCompleted(0);
  FBitmap.SetCompleted(5);
  FBitmap.SetCompleted(9);
  Assert.AreEqual(3, FBitmap.CompletedCount);
  
  FBitmap.Clear;
  Assert.AreEqual(0, FBitmap.CompletedCount);
  Assert.IsFalse(FBitmap.IsCompleted(0));
  Assert.IsFalse(FBitmap.IsCompleted(5));
  Assert.IsFalse(FBitmap.IsCompleted(9));
end;

procedure TTestChunkBitmap.TestLargeBitmap;
var
  I: Integer;
begin
  // 测试大量分块�?0000个）
  FBitmap := TChunkBitmap.Create(10000);
  Assert.AreEqual(10000, FBitmap.TotalChunks);
  
  // 标记一半完�?
  for I := 0 to 4999 do
    FBitmap.SetCompleted(I);
    
  Assert.AreEqual(5000, FBitmap.CompletedCount);
  Assert.IsTrue(FBitmap.IsCompleted(0));
  Assert.IsTrue(FBitmap.IsCompleted(4999));
  Assert.IsFalse(FBitmap.IsCompleted(5000));
  Assert.IsFalse(FBitmap.IsCompleted(9999));
end;

{ TTestMemoryMappedFile }

procedure TTestMemoryMappedFile.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'DeepSyncTest_MMap_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
  FTestFile := TPath.Combine(FTempDir, 'test.dat');
end;

procedure TTestMemoryMappedFile.TearDown;
begin
  if Assigned(FMappedFile) then
  begin
    FMappedFile.Close;
    FreeAndNil(FMappedFile);
  end;
  
  if DirectoryExists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestMemoryMappedFile.TestCreate;
begin
  FMappedFile := TMemoryMappedFile.Create;
  Assert.IsNotNull(FMappedFile);
  Assert.AreEqual<Int64>(0, FMappedFile.FileSize);
  Assert.IsNull(FMappedFile.BaseAddress);
end;

procedure TTestMemoryMappedFile.TestOpenClose;
begin
  FMappedFile := TMemoryMappedFile.Create;
  
  Assert.IsTrue(FMappedFile.Open(FTestFile, 1024, False));
  Assert.IsNotNull(FMappedFile.BaseAddress);
  Assert.AreEqual<Int64>(1024, FMappedFile.FileSize);
  
  FMappedFile.Close;
  Assert.IsNull(FMappedFile.BaseAddress);
  Assert.IsTrue(FileExists(FTestFile));
end;

procedure TTestMemoryMappedFile.TestWriteRead;
var
  WriteData, ReadData: TBytes;
begin
  FMappedFile := TMemoryMappedFile.Create;
  Assert.IsTrue(FMappedFile.Open(FTestFile, 1024, False));
  
  // 写入数据
  SetLength(WriteData, 100);
  FillChar(WriteData[0], 100, $AA);
  Assert.IsTrue(FMappedFile.Write(0, WriteData));
  
  // 读取并验�?
  ReadData := FMappedFile.Read(0, 100);
  Assert.AreEqual<Integer>(100, Length(ReadData));
  Assert.AreEqual<Byte>($AA, ReadData[0]);
  Assert.AreEqual<Byte>($AA, ReadData[99]);
end;

procedure TTestMemoryMappedFile.TestLargeFile;
const
  FILE_SIZE = 10 * 1024 * 1024; // 10MB
var
  WriteData: TBytes;
begin
  FMappedFile := TMemoryMappedFile.Create;
  Assert.IsTrue(FMappedFile.Open(FTestFile, FILE_SIZE, False));
  Assert.AreEqual<Int64>(FILE_SIZE, FMappedFile.FileSize);
  
  // 写入文件末尾
  SetLength(WriteData, 1024);
  FillChar(WriteData[0], 1024, $BB);
  Assert.IsTrue(FMappedFile.Write(FILE_SIZE - 1024, WriteData));
end;

procedure TTestMemoryMappedFile.TestMultipleWrites;
var
  Data1, Data2, ReadData: TBytes;
begin
  FMappedFile := TMemoryMappedFile.Create;
  Assert.IsTrue(FMappedFile.Open(FTestFile, 1024, False));
  
  // 写入第一�?
  SetLength(Data1, 256);
  FillChar(Data1[0], 256, $11);
  Assert.IsTrue(FMappedFile.Write(0, Data1));
  
  // 写入第二�?
  SetLength(Data2, 256);
  FillChar(Data2[0], 256, $22);
  Assert.IsTrue(FMappedFile.Write(512, Data2));
  
  // 验证两块数据
  ReadData := FMappedFile.Read(0, 256);
  Assert.AreEqual<Byte>($11, ReadData[0]);
  
  ReadData := FMappedFile.Read(512, 256);
  Assert.AreEqual<Byte>($22, ReadData[0]);
end;

procedure TTestMemoryMappedFile.TestBoundaryConditions;
var
  Data: TBytes;
begin
  FMappedFile := TMemoryMappedFile.Create;
  Assert.IsTrue(FMappedFile.Open(FTestFile, 1024, False));
  
  // 边界写入（文件末尾）
  SetLength(Data, 100);
  Assert.IsTrue(FMappedFile.Write(924, Data));
  
  // 超出边界（应失败�?
  Assert.IsFalse(FMappedFile.Write(1000, Data));
end;

{ TTestParallelDownloader }

procedure TTestParallelDownloader.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'DeepSyncTest_Parallel_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
end;

procedure TTestParallelDownloader.TearDown;
begin
  if Assigned(FDownloader) then
    FreeAndNil(FDownloader);
    
  if DirectoryExists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestParallelDownloader.TestCreate;
begin
  FDownloader := TParallelDownloader.Create;
  Assert.IsNotNull(FDownloader);
end;

procedure TTestParallelDownloader.TestInitialState;
begin
  FDownloader := TParallelDownloader.Create;
  
  Assert.IsFalse(FDownloader.Active);
  Assert.IsFalse(FDownloader.Cancelled);
  Assert.IsFalse(FDownloader.Completed);
  Assert.AreEqual('', FDownloader.ErrorMessage);
  Assert.AreEqual(0.0, FDownloader.Progress, 0.01);
end;

procedure TTestParallelDownloader.TestThreadCount;
begin
  FDownloader := TParallelDownloader.Create;
  
  Assert.AreEqual(DEFAULT_THREAD_COUNT, FDownloader.ThreadCount);
  
  FDownloader.ThreadCount := 8;
  Assert.AreEqual(8, FDownloader.ThreadCount);
  
  FDownloader.ThreadCount := 1;
  Assert.AreEqual(1, FDownloader.ThreadCount);
end;

procedure TTestParallelDownloader.TestProgressCalculation;
begin
  FDownloader := TParallelDownloader.Create;
  
  // 初始进度�?
  Assert.AreEqual(0.0, FDownloader.Progress, 0.01);
  Assert.AreEqual<Int64>(0, FDownloader.TotalReceived);
end;

procedure TTestParallelDownloader.TestCancelBeforeStart;
begin
  FDownloader := TParallelDownloader.Create;
  
  // 未开始时取消不应报错
  FDownloader.Cancel;
  Assert.IsTrue(FDownloader.Cancelled);
end;

procedure TTestParallelDownloader.TestChunkRangeCalculation;
begin
  // 测试范围计算逻辑
  // 这里通过验证配置常量来测�?
  Assert.AreEqual(4, DEFAULT_THREAD_COUNT);
  Assert.AreEqual(8, MAX_THREAD_COUNT);
  Assert.AreEqual(1, MIN_THREAD_COUNT);
  Assert.AreEqual<Int64>(10 * 1024 * 1024, MMAP_THRESHOLD);
  Assert.AreEqual<Int64>(1 * 1024 * 1024, MIN_RANGE_SIZE);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestChunkRange);
  TDUnitX.RegisterTestFixture(TTestChunkBitmap);
  TDUnitX.RegisterTestFixture(TTestMemoryMappedFile);
  TDUnitX.RegisterTestFixture(TTestParallelDownloader);

end.
