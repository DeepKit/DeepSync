unit TestQuickShareManager;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.IOUtils, System.Classes,
  uQuickShareManager;

type
  [TestFixture]
  TTestQuickShareManager = class
  private
    FBaseDir: string;
    FManager: TQuickShareManager;
    FLogCount: Integer;
    FProgressCount: Integer;
    FErrorCount: Integer;
    function CreateTempTextFile(const AFileName, AContent: string): string;
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleProgress(Sender: TObject; const FileName: string; Progress: Integer);
    procedure HandleError(Sender: TObject; const ErrorMsg: string);
    procedure PumpCallbacks;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_SendFile_CopiesToQuickShare;

    [Test]
    procedure Test_SendText_CreatesQuickTextFile;

    [Test]
    procedure Test_QueuePriorityOrdering;

    [Test]
    procedure Test_Callbacks_Dispatched;

    [Test]
    procedure Test_SendFile_WithoutSyncthing_IsRefused;
  end;

implementation

function TTestQuickShareManager.CreateTempTextFile(const AFileName, AContent: string): string;
begin
  Result := TPath.Combine(FBaseDir, AFileName);
  TFile.WriteAllText(Result, AContent, TEncoding.UTF8);
end;

procedure TTestQuickShareManager.Setup;
begin
  FBaseDir := TPath.Combine(TPath.GetTempPath, 'QuickShareTest_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FBaseDir);

  // 测试中关闭后台扫描队列线程，避免并发与泄漏干扰
  FManager := TQuickShareManager.Create(FBaseDir, False);
  // 夹具不注入 TSyncthingAPI，qtmSyncthing 模式会被"未注册 folder 不允许发送"
  // 的防假成功守卫拦掉（见 EnsureQuickShareFolder）。这里切到 direct 模式验证
  // 本地拷贝链路；守卫本身由 Test_SendFile_WithoutSyncthing_IsRefused 覆盖。
  FManager.TransferMode := qtmDirect;
  FLogCount := 0;
  FProgressCount := 0;
  FErrorCount := 0;
end;

procedure TTestQuickShareManager.TearDown;
begin
  FreeAndNil(FManager);
  if TDirectory.Exists(FBaseDir) then
    TDirectory.Delete(FBaseDir, True);
end;

procedure TTestQuickShareManager.HandleLog(Sender: TObject; const Msg: string);
begin
  Inc(FLogCount);
end;

procedure TTestQuickShareManager.HandleProgress(Sender: TObject; const FileName: string; Progress: Integer);
begin
  Inc(FProgressCount);
end;

procedure TTestQuickShareManager.HandleError(Sender: TObject; const ErrorMsg: string);
begin
  Inc(FErrorCount);
end;

procedure TTestQuickShareManager.PumpCallbacks;
var
  I: Integer;
begin
  for I := 1 to 20 do
  begin
    CheckSynchronize(10);
    Sleep(1);
  end;
end;

procedure TTestQuickShareManager.Test_SendFile_CopiesToQuickShare;
var
  SrcFile: string;
  Sent: TArray<TQuickShareItem>;
  SentPath: string;
begin
  SrcFile := CreateTempTextFile('src.txt', 'hello');

  Assert.IsTrue(FManager.SendFile(SrcFile), 'SendFile should return True');

  Sent := FManager.GetSentItems;
  Assert.AreEqual(1, Integer(Length(Sent)), 'Should have 1 sent item');

  SentPath := Sent[0].FilePath;
  Assert.IsTrue(TFile.Exists(SentPath), 'Destination file should exist');
  Assert.IsTrue(SentPath.ToLower.Contains('quickshare'), 'Destination should be inside QuickShare folder');
  Assert.AreEqual('hello', TFile.ReadAllText(SentPath, TEncoding.UTF8));
end;

procedure TTestQuickShareManager.Test_SendText_CreatesQuickTextFile;
var
  Sent: TArray<TQuickShareItem>;
  Content: string;
begin
  Assert.IsTrue(FManager.SendText('test text'), 'SendText should return True');

  Sent := FManager.GetSentItems;
  Assert.AreEqual(1, Integer(Length(Sent)), 'Should have 1 sent item');
  Assert.IsTrue(TFile.Exists(Sent[0].FilePath), 'QuickText file should exist');
  Assert.AreEqual('.quicktext', LowerCase(ExtractFileExt(Sent[0].FilePath)));

  Content := TFile.ReadAllText(Sent[0].FilePath, TEncoding.UTF8);
  Assert.IsTrue(Content.Contains('test text'), 'QuickText JSON should contain the text content');
end;

procedure TTestQuickShareManager.Test_QueuePriorityOrdering;
var
  Items: TArray<TQuickShareItem>;
begin
  // 非紧急任务会进入优先级队列（本测试关闭队列线程，仅验证入队排序）
  Assert.IsTrue(FManager.SendFile('a.txt', qspNormal));
  Assert.IsTrue(FManager.SendFile('b.txt', qspHigh));

  Items := FManager.GetQueuedItems;
  Assert.AreEqual(2, Integer(Length(Items)), 'Queue should have 2 items');
  Assert.AreEqual('b.txt', Items[0].FileName, 'High priority item should be first');
  Assert.AreEqual('a.txt', Items[1].FileName, 'Normal priority item should be second');
  Assert.AreEqual(0, Items[0].QueuePosition);
  Assert.AreEqual(1, Items[1].QueuePosition);
end;

procedure TTestQuickShareManager.Test_Callbacks_Dispatched;
var
  SrcFile: string;
begin
  FManager.OnLog := HandleLog;
  FManager.OnProgress := HandleProgress;
  FManager.OnError := HandleError;

  SrcFile := CreateTempTextFile('callback_src.txt', 'callback');
  Assert.IsTrue(FManager.SendFile(SrcFile), 'SendFile should succeed');
  Assert.IsTrue(FManager.SendText('callback text'), 'SendText should succeed');

  PumpCallbacks;

  Assert.IsTrue(FLogCount >= 2, 'Expected at least 2 log callbacks');
  Assert.IsTrue(FProgressCount >= 2, 'Expected at least 2 progress callbacks');
  Assert.AreEqual(0, FErrorCount, 'No error callbacks expected');
end;

procedure TTestQuickShareManager.Test_SendFile_WithoutSyncthing_IsRefused;
var
  SrcFile: string;
begin
  // Syncthing 传输模式下，QuickShare folder 未注册时发送必须失败：
  // 文件落在本机但对端永远收不到，那才是"假成功"。
  // 复用夹具的 FManager 而不是另建一个 —— Setup 每个用例都重建实例，
  // GetSentItems 本就为空，另建只会多一条生命周期要管。
  FManager.TransferMode := qtmSyncthing;
  SrcFile := CreateTempTextFile('no_syncthing_src.txt', 'x');
  Assert.IsFalse(FManager.SendFile(SrcFile),
    'SendFile should be refused when QuickShare folder is not registered in Syncthing');
  Assert.AreEqual(0, Integer(Length(FManager.GetSentItems)),
    'Refused send should not record a sent item');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestQuickShareManager);

end.
