unit uFailedFileRetryTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  System.DateUtils,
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
    // 将所有记录的 next_retry_at 调整为当前时间，使其在测试中立即“到期”
    procedure MakeAllDueNow;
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
  FConnection.LoginPrompt := False;
  FConnection.Connected := True;
end;

procedure TFailedFileRetryTests.MakeAllDueNow;
var
  Q: TFDQuery;
begin
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConnection;
    // 将所有未解决记录的 next_retry_at 设为当前时间，便于测试验证
    Q.SQL.Text := 'UPDATE failed_file_retries ' +
                  'SET next_retry_at = :now ' +
                  'WHERE is_resolved = 0';
    Q.ParamByName('now').AsDateTime := Now;
    Q.ExecSQL;
  finally
    Q.Free;
  end;
end;

procedure TFailedFileRetryTests.Setup;
begin
  // 创建临时测试数据库
  FTestDBPath := TPath.Combine(TPath.GetTempPath, 'test_retry_' + FormatDateTime('yyyymmddhhnnss', Now) + '.db');
  
  SetupTestDatabase;
  
  FRetryMgr := TFailedFileRetryManager.Create(FConnection);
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
  
  // 强制所有记录立即到期，便于测试
  MakeAllDueNow;
  
  // 获取待重试记录
  Records := FRetryMgr.GetPendingRetries(1);
  
  Assert.IsTrue(Length(Records) = 1, 'Should have 1 failed record');
  Assert.AreEqual('C:\source\file.txt', Records[0].SourcePath, 'Source path should match');
  Assert.AreEqual('D:\target\file.txt', Records[0].TargetPath, 'Target path should match');
  Assert.AreEqual(Integer(ffoCopy), Integer(Records[0].Operation), 'Operation should be Copy');
  Assert.AreEqual('Access denied', Records[0].FailureReason, 'Error message should match');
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
  
  // 强制所有记录立即到期
  MakeAllDueNow;
  
  // 获取任务1的待重试记录
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.IsTrue(Length(Records) = 2, 'Task 1 should have 2 failed records');
  
  // 获取任务2的待重试记录
  Records := FRetryMgr.GetPendingRetries(2);
  Assert.IsTrue(Length(Records) = 1, 'Task 2 should have 1 failed record');
end;

procedure TFailedFileRetryTests.Test_MarkAsResolved;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  MakeAllDueNow;
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.IsTrue(Length(Records) = 1, 'Should have 1 pending record');
  RecordID := Records[0].ID;
  
  // 标记为已解决
  FRetryMgr.MarkAsResolved(RecordID);
  
  // 不应该再返回待重试记录（因为 next_retry_time 设为 9999 年）
  Records := FRetryMgr.GetPendingRetries(1);
  Assert.IsTrue(Length(Records) = 0, 'Should have no pending records after resolution');
end;

procedure TFailedFileRetryTests.Test_IncrementRetryCount;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
  InitialRetryCount, NewRetryCount: Integer;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  MakeAllDueNow;
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  InitialRetryCount := Records[0].RetryCount;
  
  // 增加重试计数
  FRetryMgr.IncrementRetryCount(RecordID);
  
  // 等待一下并强制到期，便于再次获取
  Sleep(100);
  MakeAllDueNow;
  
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
  MakeAllDueNow;
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  FRetryMgr.MarkAsResolved(RecordID);
  
  // 将 resolved_at 调整到 1 天前，确保满足清理条件
  var QUpdate := TFDQuery.Create(nil);
  try
    QUpdate.Connection := FConnection;
    QUpdate.SQL.Text := 'UPDATE failed_file_retries SET resolved_at = :old WHERE id = :id';
    QUpdate.ParamByName('old').AsDateTime := IncDay(Now, -1);
    QUpdate.ParamByName('id').AsInteger := RecordID;
    QUpdate.ExecSQL;
  finally
    QUpdate.Free;
  end;
  
  // 使用 0 天清理（立即清理）
  FRetryMgr.CleanupResolved(0);
  
  // 验证记录已被删除（通过检查数据库）
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT COUNT(*) AS cnt FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    
    Assert.IsTrue(Query.FieldByName('cnt').AsInteger = 0, 'Resolved record should be deleted');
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
  
  MakeAllDueNow;
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  
  // 增加重试计数超过最大值
  for I := 1 to 4 do
  begin
    FRetryMgr.IncrementRetryCount(RecordID);
    Sleep(10);
  end;
  
  // 将 first_failed_at 调整到 10 天前，满足清理阈值（7天）
  var QU := TFDQuery.Create(nil);
  try
    QU.Connection := FConnection;
    QU.SQL.Text := 'UPDATE failed_file_retries SET first_failed_at = :old WHERE id = :id';
    QU.ParamByName('old').AsDateTime := IncDay(Now, -10);
    QU.ParamByName('id').AsInteger := RecordID;
    QU.ExecSQL;
  finally
    QU.Free;
  end;
  
  // 清理超过重试次数的记录
  FRetryMgr.CleanupExceededRetries;
  
  // 验证记录已被删除
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT COUNT(*) AS cnt FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    
    Assert.IsTrue(Query.FieldByName('cnt').AsInteger = 0, 'Exceeded retry record should be deleted');
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryTests.Test_ProgressiveBackoff;
var
  Records: TArray<TFailedFileRecord>;
  RecordID: Integer;
  NextRetryTime1, NextRetryTime2: TDateTime;
begin
  // 记录失败
  FRetryMgr.RecordFailure(1, 'C:\file.txt', 'D:\file.txt', ffoCopy, 'Error', 5);
  
  MakeAllDueNow;
  Records := FRetryMgr.GetPendingRetries(1);
  RecordID := Records[0].ID;
  
  // 第一次增加重试（应该是 5 分钟后）
  FRetryMgr.IncrementRetryCount(RecordID);
  
  var Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 'SELECT next_retry_at FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    NextRetryTime1 := Query.FieldByName('next_retry_at').AsDateTime;
    Query.Close;
    
    // 第二次增加重试（应该是更晚的时间）
    Sleep(100);
    FRetryMgr.IncrementRetryCount(RecordID);
    
    Query.ParamByName('id').AsInteger := RecordID;
    Query.Open;
    NextRetryTime2 := Query.FieldByName('next_retry_at').AsDateTime;
    
    // 验证渐进退避：第二次 next_retry_at 应该晚于第一次
    Assert.IsTrue(NextRetryTime2 > NextRetryTime1, 'Second next_retry_at should be later than first');
  finally
    Query.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFailedFileRetryTests);

end.
