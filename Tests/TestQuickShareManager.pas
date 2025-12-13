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
    function CreateTempTextFile(const AFileName, AContent: string): string;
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

  // 测试中关闭后台扫描/队列线程，避免并发与泄漏干扰
  FManager := TQuickShareManager.Create(FBaseDir, False);
end;

procedure TTestQuickShareManager.TearDown;
begin
  FreeAndNil(FManager);
  if TDirectory.Exists(FBaseDir) then
    TDirectory.Delete(FBaseDir, True);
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

end.
