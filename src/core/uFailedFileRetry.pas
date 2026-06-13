unit uFailedFileRetry;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.JSON, System.Variants, FireDAC.Comp.Client, DeepBase.DB.DoQry, uLogger;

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
  strict private
    FConnection: TFDConnection;

    procedure EnsureTableExists;
    function GetOperationString(Op: TFailedFileOperation): string;
    function CalculateNextRetryTime(RetryCount: Integer): TDateTime;
    function IncrementRetryCountByTask(TaskID: Integer; const ASourcePath: string): Integer;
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
    /// <summary>Check if a file has an active (unresolved, not yet ready for retry)
    /// failure record. Used by incremental sync to skip files still in cooldown.</summary>
    function IsFileInCooldown(TaskID: Integer; const ASourcePath: string): Boolean;
    /// <summary>Record failure or increment retry count if a record already exists
    /// for this file+task. Avoids creating duplicate rows for the same file.</summary>
    procedure RecordOrRetryFailure(TaskID: Integer; const SourcePath, TargetPath: string;
      Operation: TFailedFileOperation; const FailureReason: string; MaxRetries: Integer = 5);
  end;

implementation

uses
  System.DateUtils;

{ TFailedFileRetryManager }

function MakeCtx(AConnection: TFDConnection): TUniQueryContext;
begin
  Result := UniDbMakeContext(AConnection, udbSQLite, 30, UniDbNewCorrelationId);
end;

function ParseOperation(const S: string): TFailedFileOperation;
begin
  if S = 'sync' then Result := ffoSync
  else if S = 'copy' then Result := ffoCopy
  else if S = 'delete' then Result := ffoDelete
  else Result := ffoSync;
end;

procedure LoadRecordFromDataSet(Data: TFDMemTable; out Rec: TFailedFileRecord);
begin
  Rec.ID := Data.FieldByName('id').AsInteger;
  Rec.TaskID := Data.FieldByName('task_id').AsInteger;
  Rec.SourcePath := Data.FieldByName('source_path').AsString;
  Rec.TargetPath := Data.FieldByName('target_path').AsString;
  Rec.Operation := ParseOperation(Data.FieldByName('operation').AsString);
  Rec.FailureReason := Data.FieldByName('failure_reason').AsString;
  Rec.RetryCount := Data.FieldByName('retry_count').AsInteger;
  Rec.MaxRetries := Data.FieldByName('max_retries').AsInteger;
  Rec.FirstFailedAt := Data.FieldByName('first_failed_at').AsDateTime;

  if not Data.FieldByName('last_retry_at').IsNull then
    Rec.LastRetryAt := Data.FieldByName('last_retry_at').AsDateTime
  else
    Rec.LastRetryAt := 0;

  if not Data.FieldByName('next_retry_at').IsNull then
    Rec.NextRetryAt := Data.FieldByName('next_retry_at').AsDateTime
  else
    Rec.NextRetryAt := 0;

  Rec.IsResolved := Data.FieldByName('is_resolved').AsBoolean;
end;

constructor TFailedFileRetryManager.Create(AConnection: TFDConnection);
begin
  inherited Create;
  FConnection := AConnection;
  EnsureTableExists;
end;

procedure TFailedFileRetryManager.EnsureTableExists;
var
  Ctx: TUniQueryContext;
begin
  Ctx := MakeCtx(FConnection);
  UniDbExec(
    'CREATE TABLE IF NOT EXISTS failed_file_retries (' +
    '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
    '  task_id INTEGER NOT NULL,' +
    '  source_path TEXT NOT NULL,' +
    '  target_path TEXT,' +
    '  operation TEXT NOT NULL,' +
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
    ')', '{}', Ctx);

  UniDbExec(
    'CREATE INDEX IF NOT EXISTS idx_failed_retries_task ' +
    'ON failed_file_retries(task_id, is_resolved)', '{}', Ctx);

  UniDbExec(
    'CREATE INDEX IF NOT EXISTS idx_failed_retries_next ' +
    'ON failed_file_retries(next_retry_at, is_resolved)', '{}', Ctx);

  Logger.LogInfo('FailedFileRetry', 'Failed file retry table initialized');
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

function TFailedFileRetryManager.CalculateNextRetryTime(RetryCount: Integer): TDateTime;
const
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
  Root: TJSONObject;
  NextRetry: TDateTime;
begin
  NextRetry := CalculateNextRetryTime(0);

  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(TaskID));
    Root.AddPair('source_path', SourcePath);
    Root.AddPair('target_path', TargetPath);
    Root.AddPair('operation', GetOperationString(Operation));
    Root.AddPair('failure_reason', FailureReason);
    Root.AddPair('max_retries', TJSONNumber.Create(MaxRetries));
    Root.AddPair('first_failed_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    Root.AddPair('next_retry_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', NextRetry));

    UniDbExec(
      'INSERT INTO failed_file_retries ' +
      '(task_id, source_path, target_path, operation, failure_reason, ' +
      ' retry_count, max_retries, first_failed_at, next_retry_at) ' +
      'VALUES (:task_id, :source_path, :target_path, :operation, :failure_reason, ' +
      '        0, :max_retries, :first_failed_at, :next_retry_at)',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  Logger.LogInfo('FailedFileRetry', Format('Recorded failure for [%s]: %s',
    [SourcePath, FailureReason]));
end;

function TFailedFileRetryManager.GetPendingRetries(TaskID: Integer): TArray<TFailedFileRecord>;
var
  Data: TFDMemTable;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
  Root: TJSONObject;
begin
  List := TList<TFailedFileRecord>.Create;
  Data := nil;
  try
    Root := TJSONObject.Create;
    try
      Root.AddPair('task_id', TJSONNumber.Create(TaskID));
      Root.AddPair('now', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      UniDbSelect(
        'SELECT * FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND is_resolved = 0 ' +
        '  AND retry_count < max_retries ' +
        '  AND (next_retry_at IS NULL OR next_retry_at <= :now) ' +
        'ORDER BY first_failed_at',
        Root.ToJSON, Data, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    if Assigned(Data) then
    begin
      Data.First;
      while not Data.Eof do
      begin
        LoadRecordFromDataSet(Data, Rec);
        List.Add(Rec);
        Data.Next;
      end;
    end;

    Result := List.ToArray;
  finally
    Data.Free;
    List.Free;
  end;
end;

function TFailedFileRetryManager.GetAllPendingRetries: TArray<TFailedFileRecord>;
var
  Data: TFDMemTable;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
  Root: TJSONObject;
begin
  List := TList<TFailedFileRecord>.Create;
  Data := nil;
  try
    Root := TJSONObject.Create;
    try
      Root.AddPair('now', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      UniDbSelect(
        'SELECT * FROM failed_file_retries ' +
        'WHERE is_resolved = 0 ' +
        '  AND retry_count < max_retries ' +
        '  AND (next_retry_at IS NULL OR next_retry_at <= :now) ' +
        'ORDER BY task_id, first_failed_at',
        Root.ToJSON, Data, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    if Assigned(Data) then
    begin
      Data.First;
      while not Data.Eof do
      begin
        LoadRecordFromDataSet(Data, Rec);
        List.Add(Rec);
        Data.Next;
      end;
    end;

    Result := List.ToArray;
  finally
    Data.Free;
    List.Free;
  end;
end;

procedure TFailedFileRetryManager.MarkAsResolved(FailureID: Integer);
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('id', TJSONNumber.Create(FailureID));
    Root.AddPair('resolved_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    Root.AddPair('updated_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

    UniDbExec(
      'UPDATE failed_file_retries ' +
      'SET is_resolved = 1, resolved_at = :resolved_at, updated_at = :updated_at ' +
      'WHERE id = :id',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  Logger.LogInfo('FailedFileRetry', Format('Marked failure #%d as resolved', [FailureID]));
end;

procedure TFailedFileRetryManager.IncrementRetryCount(FailureID: Integer);
var
  Val: Variant;
  RetryCount: Integer;
  NextRetry: TDateTime;
  Root: TJSONObject;
begin
  Val := UniDbScalar(
    'SELECT retry_count FROM failed_file_retries WHERE id = :id',
    '{"id":' + IntToStr(FailureID) + '}', MakeCtx(FConnection));

  if not VarIsNull(Val) then
  begin
    RetryCount := Val + 1;
    NextRetry := CalculateNextRetryTime(RetryCount);

    Root := TJSONObject.Create;
    try
      Root.AddPair('id', TJSONNumber.Create(FailureID));
      Root.AddPair('retry_count', TJSONNumber.Create(RetryCount));
      Root.AddPair('last_retry_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      Root.AddPair('next_retry_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', NextRetry));
      Root.AddPair('updated_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

      UniDbExec(
        'UPDATE failed_file_retries ' +
        'SET retry_count = :retry_count, ' +
        '    last_retry_at = :last_retry_at, ' +
        '    next_retry_at = :next_retry_at, ' +
        '    updated_at = :updated_at ' +
        'WHERE id = :id',
        Root.ToJSON, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    Logger.LogInfo('FailedFileRetry', Format('Incremented retry count for failure #%d to %d',
      [FailureID, RetryCount]));
  end;
end;

procedure TFailedFileRetryManager.CleanupResolved(DaysOld: Integer = 7);
var
  Ctx: TUniQueryContext;
  Root: TJSONObject;
begin
  Ctx := MakeCtx(FConnection);
  Root := TJSONObject.Create;
  try
    Root.AddPair('cutoff_date', FormatDateTime('yyyy-mm-dd hh:nn:ss', IncDay(Now, -DaysOld)));
    UniDbExec(
      'DELETE FROM failed_file_retries ' +
      'WHERE is_resolved = 1 ' +
      '  AND resolved_at < :cutoff_date',
      Root.ToJSON, Ctx);
  finally
    Root.Free;
  end;
end;

procedure TFailedFileRetryManager.CleanupExceededRetries;
var
  Ctx: TUniQueryContext;
  Root: TJSONObject;
begin
  Ctx := MakeCtx(FConnection);
  Root := TJSONObject.Create;
  try
    Root.AddPair('cutoff_date', FormatDateTime('yyyy-mm-dd hh:nn:ss', IncDay(Now, -7)));
    UniDbExec(
      'DELETE FROM failed_file_retries ' +
      'WHERE is_resolved = 0 ' +
      '  AND retry_count >= max_retries ' +
      '  AND first_failed_at < :cutoff_date',
      Root.ToJSON, Ctx);
  finally
    Root.Free;
  end;
end;

function TFailedFileRetryManager.GetFailureCount(TaskID: Integer): Integer;
var
  Val: Variant;
begin
  Result := 0;
  Val := UniDbScalar(
    'SELECT COUNT(*) as cnt FROM failed_file_retries ' +
    'WHERE task_id = :task_id AND is_resolved = 0',
    '{"task_id":' + IntToStr(TaskID) + '}', MakeCtx(FConnection));
  if not VarIsNull(Val) then
    Result := Val;
end;

function TFailedFileRetryManager.GetRecentFailures(TaskID: Integer; Hours: Integer = 24): TArray<TFailedFileRecord>;
var
  Data: TFDMemTable;
  List: TList<TFailedFileRecord>;
  Rec: TFailedFileRecord;
  Root: TJSONObject;
begin
  List := TList<TFailedFileRecord>.Create;
  Data := nil;
  try
    Root := TJSONObject.Create;
    try
      Root.AddPair('task_id', TJSONNumber.Create(TaskID));
      Root.AddPair('cutoff_time', FormatDateTime('yyyy-mm-dd hh:nn:ss', IncHour(Now, -Hours)));
      UniDbSelect(
        'SELECT * FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND first_failed_at >= :cutoff_time ' +
        'ORDER BY first_failed_at DESC',
        Root.ToJSON, Data, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    if Assigned(Data) then
    begin
      Data.First;
      while not Data.Eof do
      begin
        LoadRecordFromDataSet(Data, Rec);
        List.Add(Rec);
        Data.Next;
      end;
    end;

    Result := List.ToArray;
  finally
    Data.Free;
    List.Free;
  end;
end;

function TFailedFileRetryManager.IsFileInCooldown(TaskID: Integer; const ASourcePath: string): Boolean;
var
  Val: Variant;
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(TaskID));
    Root.AddPair('source_path', ASourcePath);
    Root.AddPair('now', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

    Val := UniDbScalar(
      'SELECT COUNT(*) FROM failed_file_retries ' +
      'WHERE task_id = :task_id ' +
      '  AND source_path = :source_path ' +
      '  AND is_resolved = 0 ' +
      '  AND retry_count < max_retries ' +
      '  AND (next_retry_at > :now OR next_retry_at IS NULL)',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  Result := (not VarIsNull(Val)) and (Val > 0);
end;

procedure TFailedFileRetryManager.RecordOrRetryFailure(TaskID: Integer;
  const SourcePath, TargetPath: string; Operation: TFailedFileOperation;
  const FailureReason: string; MaxRetries: Integer = 5);
var
  ExistingCount: Variant;
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(TaskID));
    Root.AddPair('source_path', SourcePath);

    ExistingCount := UniDbScalar(
      'SELECT COUNT(*) FROM failed_file_retries ' +
      'WHERE task_id = :task_id ' +
      '  AND source_path = :source_path ' +
      '  AND is_resolved = 0',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  if (not VarIsNull(ExistingCount)) and (ExistingCount > 0) then
  begin
    // An unresolved record already exists for this file — increment retry count
    // so the caller can inspect the updated next_retry_at via a fresh query.
    IncrementRetryCountByTask(TaskID, SourcePath);
    Logger.LogInfo('FailedFileRetry',
      Format('Incremented retry for existing failure [Task=%d, Path=%s]',
        [TaskID, SourcePath]));
  end
  else
  begin
    RecordFailure(TaskID, SourcePath, TargetPath, Operation, FailureReason, MaxRetries);
  end;
end;

function TFailedFileRetryManager.IncrementRetryCountByTask(TaskID: Integer;
  const ASourcePath: string): Integer;
var
  Val: Variant;
  RetryCount: Integer;
  NextRetry: TDateTime;
  Root: TJSONObject;
begin
  Result := 0;
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(TaskID));
    Root.AddPair('source_path', ASourcePath);

    Val := UniDbScalar(
      'SELECT retry_count FROM failed_file_retries ' +
      'WHERE task_id = :task_id AND source_path = :source_path AND is_resolved = 0',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  if not VarIsNull(Val) then
  begin
    RetryCount := Val + 1;
    NextRetry := CalculateNextRetryTime(RetryCount);

    Root := TJSONObject.Create;
    try
      Root.AddPair('task_id', TJSONNumber.Create(TaskID));
      Root.AddPair('source_path', ASourcePath);
      Root.AddPair('retry_count', TJSONNumber.Create(RetryCount));
      Root.AddPair('last_retry_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      Root.AddPair('next_retry_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', NextRetry));
      Root.AddPair('updated_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

      UniDbExec(
        'UPDATE failed_file_retries ' +
        'SET retry_count = :retry_count, ' +
        '    last_retry_at = :last_retry_at, ' +
        '    next_retry_at = :next_retry_at, ' +
        '    updated_at = :updated_at ' +
        'WHERE task_id = :task_id AND source_path = :source_path AND is_resolved = 0',
        Root.ToJSON, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    Logger.LogInfo('FailedFileRetry',
      Format('Incremented retry count for Task=%d Path=%s to %d',
        [TaskID, ASourcePath, RetryCount]));
    Result := RetryCount;
  end;
end;

end.
