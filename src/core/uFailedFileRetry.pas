unit uFailedFileRetry;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  FireDAC.Comp.Client, FireDAC.Stan.Param, uLogger;

type
  TFailedFileOperation = (ffoSync, ffoCopy, ffoDelete);
  
  TFailedFileRecord = record
    ID: Integer;
    TaskID: Integer;
    SourcePath: string;
    TargetPath: string;
    Operation: TFailedFileOperation;
    FailureReason: string;
    RetryCount: Integer;
    MaxRetries: Integer;
    FirstFailedAt: TDateTime;
    LastRetryAt: TDateTime;
    NextRetryAt: TDateTime;
    IsResolved: Boolean;
  end;
  
  TFailedFileRetryManager = class
  private
    FConnection: TFDConnection;
    
    procedure EnsureTableExists;
    function GetOperationString(Op: TFailedFileOperation): string;
    function GetOperationFromString(const S: string): TFailedFileOperation;
    function CalculateNextRetryTime(RetryCount: Integer): TDateTime;
  public
    constructor Create(AConnection: TFDConnection);
    
    procedure RecordFailure(TaskID: Integer; const SourcePath, TargetPath: string;
      Operation: TFailedFileOperation; const FailureReason: string; MaxRetries: Integer = 5);
    
    function GetPendingRetries(TaskID: Integer): TArray<TFailedFileRecord>;
    function GetAllPendingRetries: TArray<TFailedFileRecord>;
    
    procedure MarkAsResolved(FailureID: Integer);
    procedure IncrementRetryCount(FailureID: Integer);
    
    procedure CleanupResolved(DaysOld: Integer = 7);
    procedure CleanupExceededRetries;
    
    function GetFailureCount(TaskID: Integer): Integer;
    function GetRecentFailures(TaskID: Integer; Hours: Integer = 24): TArray<TFailedFileRecord>;
  end;

implementation

uses
  System.DateUtils;

{ TFailedFileRetryManager }

constructor TFailedFileRetryManager.Create(AConnection: TFDConnection);
begin
  inherited Create;
  FConnection := AConnection;
  EnsureTableExists;
end;

procedure TFailedFileRetryManager.EnsureTableExists;
var
  Query: TFDQuery;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    
    // 创建失败文件重试表
    Query.SQL.Text := 
      'CREATE TABLE IF NOT EXISTS failed_file_retries (' +
      '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  task_id INTEGER NOT NULL,' +
      '  source_path TEXT NOT NULL,' +
      '  target_path TEXT,' +
      '  operation TEXT NOT NULL,' + // 'sync', 'copy', 'delete'
      '  failure_reason TEXT,' +
      '  retry_count INTEGER DEFAULT 0,' +
      '  max_retries INTEGER DEFAULT 5,' +
      '  first_failed_at DATETIME NOT NULL,' +
      '  last_retry_at DATETIME,' +
      '  next_retry_at DATETIME,' +
      '  is_resolved BOOLEAN DEFAULT 0,' +
      '  resolved_at DATETIME,' +
      '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP' +
      ')';
    Query.ExecSQL;
    
    // 创建索引
    Query.SQL.Text := 
      'CREATE INDEX IF NOT EXISTS idx_failed_retries_task ' +
      'ON failed_file_retries(task_id, is_resolved)';
    Query.ExecSQL;
    
    Query.SQL.Text := 
      'CREATE INDEX IF NOT EXISTS idx_failed_retries_next ' +
      'ON failed_file_retries(next_retry_at, is_resolved)';
    Query.ExecSQL;
    
    Logger.LogInfo('FailedFileRetry', 'Failed file retry table initialized');
  finally
    Query.Free;
  end;
end;

function TFailedFileRetryManager.GetOperationString(Op: TFailedFileOperation): string;
begin
  case Op of
    ffoSync: Result := 'sync';
    ffoCopy: Result := 'copy';
    ffoDelete: Result := 'delete';
  else
    Result := 'unknown';
  end;
end;

function TFailedFileRetryManager.GetOperationFromString(const S: string): TFailedFileOperation;
begin
  if S = 'sync' then Result := ffoSync
  else if S = 'copy' then Result := ffoCopy
  else if S = 'delete' then Result := ffoDelete
  else Result := ffoSync;
end;

function TFailedFileRetryManager.CalculateNextRetryTime(RetryCount: Integer): TDateTime;
const
  // 重试延迟（分钟）：5, 15, 30, 60, 120
  RetryDelays: array[0..4] of Integer = (5, 15, 30, 60, 120);
var
  DelayMinutes: Integer;
begin
  if RetryCount < Length(RetryDelays) then
    DelayMinutes := RetryDelays[RetryCount]
  else
    DelayMinutes := RetryDelays[High(RetryDelays)];
  
  Result := IncMinute(Now, DelayMinutes);
end;

procedure TFailedFileRetryManager.RecordFailure(TaskID: Integer;
  const SourcePath, TargetPath: string; Operation: TFailedFileOperation;
  const FailureReason: string; MaxRetries: Integer = 5);
var
  Query: TFDQuery;
  NextRetry: TDateTime;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    
    NextRetry := CalculateNextRetryTime(0);
    
    Query.SQL.Text := 
      'INSERT INTO failed_file_retries ' +
      '(task_id, source_path, target_path, operation, failure_reason, ' +
      ' retry_count, max_retries, first_failed_at, next_retry_at) ' +
      'VALUES (:task_id, :source_path, :target_path, :operation, :failure_reason, ' +
      '        0, :max_retries, :first_failed_at, :next_retry_at)';
    
    Query.ParamByName('task_id').AsInteger := TaskID;
    Query.ParamByName('source_path').AsString := SourcePath;
    Query.ParamByName('target_path').AsString := TargetPath;
    Query.ParamByName('operation').AsString := GetOperationString(Operation);
    Query.ParamByName('failure_reason').AsString := FailureReason;
    Query.ParamByName('max_retries').AsInteger := MaxRetries;
    Query.ParamByName('first_failed_at').AsDateTime := Now;
    Query.ParamByName('next_retry_at').AsDateTime := NextRetry;
    
    Query.ExecSQL;
    
    Logger.LogInfo('FailedFileRetry', Format('Recorded failure for [%s]: %s', 
      [SourcePath, FailureReason]));
  finally
    Query.Free;
  end;
end;

function TFailedFileRetryManager.GetPendingRetries(TaskID: Integer): TArray<TFailedFileRecord>;
var
  Query: TFDQuery;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
begin
  List := TList<TFailedFileRecord>.Create;
  try
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 
        'SELECT * FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND is_resolved = 0 ' +
        '  AND retry_count < max_retries ' +
        '  AND (next_retry_at IS NULL OR next_retry_at <= :now) ' +
        'ORDER BY first_failed_at';
      
      Query.ParamByName('task_id').AsInteger := TaskID;
      Query.ParamByName('now').AsDateTime := Now;
      Query.Open;
      
      while not Query.Eof do
      begin
        Rec.ID := Query.FieldByName('id').AsInteger;
        Rec.TaskID := Query.FieldByName('task_id').AsInteger;
        Rec.SourcePath := Query.FieldByName('source_path').AsString;
        Rec.TargetPath := Query.FieldByName('target_path').AsString;
        Rec.Operation := GetOperationFromString(Query.FieldByName('operation').AsString);
        Rec.FailureReason := Query.FieldByName('failure_reason').AsString;
        Rec.RetryCount := Query.FieldByName('retry_count').AsInteger;
        Rec.MaxRetries := Query.FieldByName('max_retries').AsInteger;
        Rec.FirstFailedAt := Query.FieldByName('first_failed_at').AsDateTime;
        
        if not Query.FieldByName('last_retry_at').IsNull then
          Rec.LastRetryAt := Query.FieldByName('last_retry_at').AsDateTime
        else
          Rec.LastRetryAt := 0;
        
        if not Query.FieldByName('next_retry_at').IsNull then
          Rec.NextRetryAt := Query.FieldByName('next_retry_at').AsDateTime
        else
          Rec.NextRetryAt := 0;
        
        Rec.IsResolved := Query.FieldByName('is_resolved').AsBoolean;
        
        List.Add(Rec);
        Query.Next;
      end;
      
      Result := List.ToArray;
    finally
      Query.Free;
    end;
  finally
    List.Free;
  end;
end;

function TFailedFileRetryManager.GetAllPendingRetries: TArray<TFailedFileRecord>;
var
  Query: TFDQuery;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
begin
  List := TList<TFailedFileRecord>.Create;
  try
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 
        'SELECT * FROM failed_file_retries ' +
        'WHERE is_resolved = 0 ' +
        '  AND retry_count < max_retries ' +
        '  AND (next_retry_at IS NULL OR next_retry_at <= :now) ' +
        'ORDER BY task_id, first_failed_at';
      
      Query.ParamByName('now').AsDateTime := Now;
      Query.Open;
      
      while not Query.Eof do
      begin
        Rec.ID := Query.FieldByName('id').AsInteger;
        Rec.TaskID := Query.FieldByName('task_id').AsInteger;
        Rec.SourcePath := Query.FieldByName('source_path').AsString;
        Rec.TargetPath := Query.FieldByName('target_path').AsString;
        Rec.Operation := GetOperationFromString(Query.FieldByName('operation').AsString);
        Rec.FailureReason := Query.FieldByName('failure_reason').AsString;
        Rec.RetryCount := Query.FieldByName('retry_count').AsInteger;
        Rec.MaxRetries := Query.FieldByName('max_retries').AsInteger;
        Rec.FirstFailedAt := Query.FieldByName('first_failed_at').AsDateTime;
        
        if not Query.FieldByName('last_retry_at').IsNull then
          Rec.LastRetryAt := Query.FieldByName('last_retry_at').AsDateTime
        else
          Rec.LastRetryAt := 0;
        
        if not Query.FieldByName('next_retry_at').IsNull then
          Rec.NextRetryAt := Query.FieldByName('next_retry_at').AsDateTime
        else
          Rec.NextRetryAt := 0;
        
        Rec.IsResolved := Query.FieldByName('is_resolved').AsBoolean;
        
        List.Add(Rec);
        Query.Next;
      end;
      
      Result := List.ToArray;
    finally
      Query.Free;
    end;
  finally
    List.Free;
  end;
end;

procedure TFailedFileRetryManager.MarkAsResolved(FailureID: Integer);
var
  Query: TFDQuery;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 
      'UPDATE failed_file_retries ' +
      'SET is_resolved = 1, resolved_at = :resolved_at, updated_at = :updated_at ' +
      'WHERE id = :id';
    
    Query.ParamByName('id').AsInteger := FailureID;
    Query.ParamByName('resolved_at').AsDateTime := Now;
    Query.ParamByName('updated_at').AsDateTime := Now;
    Query.ExecSQL;
    
    Logger.LogInfo('FailedFileRetry', Format('Marked failure #%d as resolved', [FailureID]));
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryManager.IncrementRetryCount(FailureID: Integer);
var
  Query: TFDQuery;
  RetryCount: Integer;
  NextRetry: TDateTime;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    
    // 获取当前重试次数
    Query.SQL.Text := 'SELECT retry_count FROM failed_file_retries WHERE id = :id';
    Query.ParamByName('id').AsInteger := FailureID;
    Query.Open;
    
    if not Query.Eof then
    begin
      RetryCount := Query.FieldByName('retry_count').AsInteger + 1;
      NextRetry := CalculateNextRetryTime(RetryCount);
      
      Query.Close;
      Query.SQL.Text := 
        'UPDATE failed_file_retries ' +
        'SET retry_count = :retry_count, ' +
        '    last_retry_at = :last_retry_at, ' +
        '    next_retry_at = :next_retry_at, ' +
        '    updated_at = :updated_at ' +
        'WHERE id = :id';
      
      Query.ParamByName('id').AsInteger := FailureID;
      Query.ParamByName('retry_count').AsInteger := RetryCount;
      Query.ParamByName('last_retry_at').AsDateTime := Now;
      Query.ParamByName('next_retry_at').AsDateTime := NextRetry;
      Query.ParamByName('updated_at').AsDateTime := Now;
      Query.ExecSQL;
      
      Logger.LogInfo('FailedFileRetry', Format('Incremented retry count for failure #%d to %d', 
        [FailureID, RetryCount]));
    end;
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryManager.CleanupResolved(DaysOld: Integer = 7);
var
  Query: TFDQuery;
  DeletedCount: Integer;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 
      'DELETE FROM failed_file_retries ' +
      'WHERE is_resolved = 1 ' +
      '  AND resolved_at < :cutoff_date';
    
    Query.ParamByName('cutoff_date').AsDateTime := IncDay(Now, -DaysOld);
    Query.ExecSQL;
    
    DeletedCount := Query.RowsAffected;
    if DeletedCount > 0 then
      Logger.LogInfo('FailedFileRetry', Format('Cleaned up %d resolved failure records', [DeletedCount]));
  finally
    Query.Free;
  end;
end;

procedure TFailedFileRetryManager.CleanupExceededRetries;
var
  Query: TFDQuery;
  DeletedCount: Integer;
begin
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 
      'DELETE FROM failed_file_retries ' +
      'WHERE is_resolved = 0 ' +
      '  AND retry_count >= max_retries ' +
      '  AND first_failed_at < :cutoff_date';
    
    // 删除超过重试次数且超过7天的记录
    Query.ParamByName('cutoff_date').AsDateTime := IncDay(Now, -7);
    Query.ExecSQL;
    
    DeletedCount := Query.RowsAffected;
    if DeletedCount > 0 then
      Logger.LogInfo('FailedFileRetry', Format('Cleaned up %d exceeded retry records', [DeletedCount]));
  finally
    Query.Free;
  end;
end;

function TFailedFileRetryManager.GetFailureCount(TaskID: Integer): Integer;
var
  Query: TFDQuery;
begin
  Result := 0;
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := FConnection;
    Query.SQL.Text := 
      'SELECT COUNT(*) as cnt FROM failed_file_retries ' +
      'WHERE task_id = :task_id AND is_resolved = 0';
    
    Query.ParamByName('task_id').AsInteger := TaskID;
    Query.Open;
    
    if not Query.Eof then
      Result := Query.FieldByName('cnt').AsInteger;
  finally
    Query.Free;
  end;
end;

function TFailedFileRetryManager.GetRecentFailures(TaskID: Integer; Hours: Integer = 24): TArray<TFailedFileRecord>;
var
  Query: TFDQuery;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
begin
  List := TList<TFailedFileRecord>.Create;
  try
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := FConnection;
      Query.SQL.Text := 
        'SELECT * FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND first_failed_at >= :cutoff_time ' +
        'ORDER BY first_failed_at DESC';
      
      Query.ParamByName('task_id').AsInteger := TaskID;
      Query.ParamByName('cutoff_time').AsDateTime := IncHour(Now, -Hours);
      Query.Open;
      
      while not Query.Eof do
      begin
        Rec.ID := Query.FieldByName('id').AsInteger;
        Rec.TaskID := Query.FieldByName('task_id').AsInteger;
        Rec.SourcePath := Query.FieldByName('source_path').AsString;
        Rec.TargetPath := Query.FieldByName('target_path').AsString;
        Rec.Operation := GetOperationFromString(Query.FieldByName('operation').AsString);
        Rec.FailureReason := Query.FieldByName('failure_reason').AsString;
        Rec.RetryCount := Query.FieldByName('retry_count').AsInteger;
        Rec.MaxRetries := Query.FieldByName('max_retries').AsInteger;
        Rec.FirstFailedAt := Query.FieldByName('first_failed_at').AsDateTime;
        // 最近失败列表中不关心下次重试时间，统一置 0，避免未初始化
        Rec.LastRetryAt := 0;
        Rec.NextRetryAt := 0;
        Rec.IsResolved := Query.FieldByName('is_resolved').AsBoolean;
        
        List.Add(Rec);
        Query.Next;
      end;
      
      Result := List.ToArray;
    finally
      Query.Free;
    end;
  finally
    List.Free;
  end;
end;

end.
