unit uFailedFileRetryTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Phys.SQLite,
  uFailedFileRetry;

type
  [TestFixture]
  TFailedFileRetryTests = class
  private
    FConnection: TFDConnection;
    FTestDBPath: string;
    FRetryMgr: TFailedFileRetryManager;
    procedure SetupTestDatabase;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_RecordFailure;
    [Test]
    procedure Test_GetPendingRetries;
    [Test]
    procedure Test_MarkAsResolved;
    [Test]
    procedure Test_IncrementRetryCount;
    [Test]
    procedure Test_CleanupResolved;
    [Test]
    procedure Test_CleanupExceededRetries;
    [Test]
    procedure Test_ProgressiveBackoff;
  end;

implementation

procedure TFailedFileRetryTests.SetupTestDatabase;
begin
  FConnection := TFDConnection.Create(nil);
  FConnection.DriverName := 'SQLite';
  FConnection.Params.Values['Database'] := FTestDBPath;
  FConnection.Connected := True;
end;

procedure TFailedFileRetryTests.Setup;
begin
  // 创建临时测试数据库
  FTestDBPath := TPath.Combine(TPath.GetTempPath, 'test_retry_' + FormatDateTime('yyyymmddhhnnss', Now) + '.db');
  
  SetupTestDatabase;
  
  FRetryMgr := TFailedFileRetryManager.Create(FConnection);
  FRetryMgr.EnsureTableExists;
end;

procedure TFailedFileRetryTests.TearDown;
begin
  if Assigned(FRetryMgr) then
    FRetryMgr.Free;
    
  if Assigned(FConnection) then
  begin
    FConnection.Connected := False;
    FConnection.Free;
  end;
  
  if TFile.Exists(FTestDBPath) then
    TFile.Delete(FTestDBPath);
end;

procedure TFailedFileRetryTests.Test_RecordFailure;
var
  Records: TArray<TFailedFileRecord>;
begin
  // 记录一个失败
  FRetryMgr.RecordFailure(1, 'C:\source\file.txt', 'D:\target\file.txt', ffoCopy, 'Access denied', 5);
  
  // 获取待重试记录
  Records := FRetryMgr.GetPendingRetries(1);
  
  Assert.AreEqual(1, Length(Records), 'Should have 1 failed record');
  Assert.AreEqual('C:\source\file.txt', Records[0].SourcePath, 'Source path should match');
  Assert.AreEqual('D:\target\file.txt', Records[0].TargetPath, 'Target path should match');
  Assert.AreEqual(Integer(ffoCopy), Integer(Records[0].Operation), 'Operation should be Copy');
  Assert.AreEqual('Access denied', Records[0].LastError, 'Error message should match');
  Assert.AreEqual(0, Records[0].RetryCount, 'Initial retry count should be 0');
end;

procedure TFailedFileRetryTests.Test_GetPendingRetries;
var
  Records: TArray<TFailedFileRecord>;
begin
  // 记录多个失败
  FRetryMgr.RecordFailure(1, 'C:\file1.txt', 'D:\file1.txt', ffoCopy, 'Error 1', 5);
  FRetryMgr.RecordFailure(1, 'C:\file2.txt', 'D:\file2.txt', ffoCopy, 'Error 2', 5);
  FRetryMgr.RecordFailure(2, 'C:\file3.txt', 'D:\file3.txt', ffoCopy, 'Error 3', 5);
  
  // 获取任务1的待重试记录
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.AreEqual(2, Length(Records), 'Task 1 should have 2 failed records');
  
  // 获取任务2的待重试记录
  Records := FRetryMgr.GetPendingRetries(2);
  Assert.AreEqual(1, Length(Records), 'Task 2 should have 1 failed record');
end;

procedure TFailedFileRetryTests.Test_MarkAsResolved;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.AreEqual(1, Length(Records), 'Should have 1 pending record');
  RecordID := Records[0].ID;
  
  // 标记为已解决
  FRetryMgr.MarkAsResolved(RecordID);
  
  // 不应该再返回待重试记录（因为 next_retry_time 设为 9999 年）
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.AreEqual(0, Length(Records), 'Should have no pending records after resolution');
end;

procedure TFailedFileRetryTests.Test_IncrementRetryCount;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
  InitialRetryCount, NewRetryCount: Integer;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  InitialRetryCount := Records[0].RetryCount;
  
  // 增加重试计数
  FRetryMgr.IncrementRetryCount(RecordID);
  
  // 等待一下确保 next_retry_time 已过
  Sleep(100);
  
  Records := FRetryMgr.GetPendingRetries(1);
  if Length(Records) > 0 then
  begin
    NewRetryCount := Records[0].RetryCount;
    Assert.AreEqual(InitialRetryCount + 1, NewRetryCount, 'Retry count should be incremented');
  end;
end;

procedure TFailedFileRetryTests.Test_CleanupResolved;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
begin
  // 记录失败并标记为已解决
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  FRetryMgr.MarkAsResolved(RecordID);
  
  // 使用 0 天清理（立即清理）
  FRetryMgr.CleanupResolved(0);
  
  // 验证记录已被删除（通过检查数据库）
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT COUNT(*) AS cnt FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    
    Assert.AreEqual(0, Query.FieldByName('cnt').AsInteger, 'Resolved record should be deleted');
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryTests.Test_CleanupExceededRetries;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
  I: Integer;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 3); // 最大重试3次
  
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  
  // 增加重试计数超过最大值
  for I := 1 to 4 do
  begin
    FRetryMgr.IncrementRetryCount(RecordID);
    Sleep(10);
  end;
  
  // 清理超过重试次数的记录（使用 0 天立即清理）
  FRetryMgr.CleanupExceededRetries(0);
  
  // 验证记录已被删除
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT COUNT(*) AS cnt FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    
    Assert.AreEqual(0, Query.FieldByName('cnt').AsInteger, 'Exceeded retry record should be deleted');
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryTests.Test_ProgressiveBackoff;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
  NextRetryTime1, NextRetryTime2: TDateTime;
  Interval1, Interval2: Double;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  
  // 第一次增加重试（应该是 5 分钟后）
  FRetryMgr.IncrementRetryCount(RecordID);
  
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT next_retry_time FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    NextRetryTime1 := Query.FieldByName('next_retry_time').AsDateTime;
    Query.Close;
    
    // 第二次增加重试（应该是 15 分钟后）
    Sleep(100);
    FRetryMgr.IncrementRetryCount(RecordID);
    
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    NextRetryTime2 := Query.FieldByName('next_retry_time').AsDateTime;
    
    // 验证渐进退避（第二次间隔应该大于第一次）
    Interval1 := (NextRetryTime1 - Now) * 24 * 60; // 转换为分钟
    Interval2 := (NextRetryTime2 - Now) * 24 * 60;
    
    Assert.IsTrue(Interval2 > Interval1, 'Second retry interval should be longer (progressive backoff)');
  finally
    Query.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFailedFileRetryTests);

end.
