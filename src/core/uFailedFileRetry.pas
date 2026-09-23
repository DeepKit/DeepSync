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
    IsPermanent: Boolean;
    IsArchived: Boolean;
    ArchivedAt: TDateTime;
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
      Operation: TFailedFileOperation; const FailureReason: string; MaxRetries: Integer = 5;
      IsPermanent: Boolean = False);

    function GetPendingRetries(TaskID: Integer): TArray<TFailedFileRecord>;
    function GetAllPendingRetries: TArray<TFailedFileRecord>;

    procedure MarkAsResolved(FailureID: Integer);
    procedure IncrementRetryCount(FailureID: Integer);

    procedure CleanupResolved(DaysOld: Integer = 7);
    procedure CleanupExceededRetries;

    procedure ArchiveExpiredRetries(MaxAgeHours: Integer = 24);
    function GetArchivedFailures(TaskID: Integer): TArray<TFailedFileRecord>;
    function GetCooldownSourcePaths(TaskID: Integer): TArray<string>;

    function GetFailureCount(TaskID: Integer): Integer;
    function GetRecentFailures(TaskID: Integer; Hours: Integer = 24): TArray<TFailedFileRecord>;
    /// <summary>Check if a file has an active (unresolved, not yet ready for retry)
    /// failure record. Used by incremental sync to skip files still in cooldown.</summary>
    function IsFileInCooldown(TaskID: Integer; const ASourcePath: string): Boolean;
    /// <summary>Record failure or increment retry count if a record already exists
    /// for this file+task. Avoids creating duplicate rows for the same file.</summary>
    procedure RecordOrRetryFailure(TaskID: Integer; const SourcePath, TargetPath: string;
      Operation: TFailedFileOperation; const FailureReason: string; MaxRetries: Integer = 5;
      IsPermanent: Boolean = False);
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

  if Data.FindField('is_permanent') <> nil then
    Rec.IsPermanent := Data.FieldByName('is_permanent').AsBoolean
  else
    Rec.IsPermanent := False;

  if Data.FindField('is_archived') <> nil then
    Rec.IsArchived := Data.FieldByName('is_archived').AsBoolean
  else
    Rec.IsArchived := False;

  if (Data.FindField('archived_at') <> nil) and (not Data.FieldByName('archived_at').IsNull) then
    Rec.ArchivedAt := Data.FieldByName('archived_at').AsDateTime
  else
    Rec.ArchivedAt := 0;
end;

constructor TFailedFileRetryManager.Create(AConnection: TFDConnection);
begin
  inherited Create;
  UniDbSetDirectSQLAllowed(True);
  FConnection := AConnection;
  EnsureTableExists;
end;

procedure TFailedFileRetryManager.EnsureTableExists;
begin
  if not Assigned(FConnection) then
    Exit;

  FConnection.ExecSQL(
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
    '  is_permanent BOOLEAN DEFAULT 0,' +
    '  is_archived BOOLEAN DEFAULT 0,' +
    '  archived_at DATETIME,' +
    '  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,' +
    '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP' +
    ')');

  // Upgrade schema if table already exists without new columns
  try
    FConnection.ExecSQL('ALTER TABLE failed_file_retries ADD COLUMN is_permanent BOOLEAN DEFAULT 0');
  except
  end;
  try
    FConnection.ExecSQL('ALTER TABLE failed_file_retries ADD COLUMN is_archived BOOLEAN DEFAULT 0');
  except
  end;
  try
    FConnection.ExecSQL('ALTER TABLE failed_file_retries ADD COLUMN archived_at DATETIME');
  except
  end;

  try
    FConnection.ExecSQL(
      'CREATE INDEX IF NOT EXISTS idx_failed_retries_task ' +
      'ON failed_file_retries(task_id, is_resolved)');
  except
  end;

  try
    FConnection.ExecSQL(
      'CREATE INDEX IF NOT EXISTS idx_failed_retries_next ' +
      'ON failed_file_retries(next_retry_at, is_resolved)');
  except
  end;

  try
    FConnection.ExecSQL(
      'CREATE INDEX IF NOT EXISTS idx_failed_retries_status ' +
      'ON failed_file_retries(task_id, is_resolved, is_archived, is_permanent)');
  except
  end;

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
  // Exponential backoff: 5m, 15m, 30m, 1h, 2h, 4h, 8h, 12h, 24h
  RetryDelays: array[0..8] of Integer = (5, 15, 30, 60, 120, 240, 480, 720, 1440);
var
  DelayMinutes: Integer;
begin
  if RetryCount < 0 then
    DelayMinutes := RetryDelays[0]
  else if RetryCount < Length(RetryDelays) then
    DelayMinutes := RetryDelays[RetryCount]
  else
    DelayMinutes := RetryDelays[High(RetryDelays)];

  Result := IncMinute(Now, DelayMinutes);
end;

procedure TFailedFileRetryManager.RecordFailure(TaskID: Integer;
  const SourcePath, TargetPath: string; Operation: TFailedFileOperation;
  const FailureReason: string; MaxRetries: Integer = 5;
  IsPermanent: Boolean = False);
var
  Root: TJSONObject;
  NextRetry: TDateTime;
  NextRetryStr: string;
  ArchivedAtStr: string;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(TaskID));
    Root.AddPair('source_path', SourcePath);
    Root.AddPair('target_path', TargetPath);
    Root.AddPair('operation', GetOperationString(Operation));
    Root.AddPair('failure_reason', FailureReason);
    Root.AddPair('max_retries', TJSONNumber.Create(MaxRetries));
    Root.AddPair('first_failed_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

    if IsPermanent then
    begin
      // Permanent failure: circuit-breaker fires immediately, mark max retries & archived
      ArchivedAtStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
      Root.AddPair('retry_count', TJSONNumber.Create(MaxRetries));
      Root.AddPair('is_permanent', TJSONBool.Create(True));
      Root.AddPair('is_archived', TJSONBool.Create(True));
      Root.AddPair('archived_at', ArchivedAtStr);

      UniDbExec(
        'INSERT INTO failed_file_retries ' +
        '(task_id, source_path, target_path, operation, failure_reason, ' +
        ' retry_count, max_retries, first_failed_at, is_permanent, is_archived, archived_at) ' +
        'VALUES (:task_id, :source_path, :target_path, :operation, :failure_reason, ' +
        '        :retry_count, :max_retries, :first_failed_at, :is_permanent, :is_archived, :archived_at)',
        Root.ToJSON, MakeCtx(FConnection));

      Logger.LogWarning('FailedFileRetry', Format('Recorded PERMANENT failure for [%s]: %s (circuit-breaker tripped)',
        [SourcePath, FailureReason]));
    end
    else
    begin
      NextRetry := CalculateNextRetryTime(0);
      NextRetryStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', NextRetry);
      Root.AddPair('next_retry_at', NextRetryStr);
      Root.AddPair('is_permanent', TJSONBool.Create(False));
      Root.AddPair('is_archived', TJSONBool.Create(False));

      UniDbExec(
        'INSERT INTO failed_file_retries ' +
        '(task_id, source_path, target_path, operation, failure_reason, ' +
        ' retry_count, max_retries, first_failed_at, next_retry_at, is_permanent, is_archived) ' +
        'VALUES (:task_id, :source_path, :target_path, :operation, :failure_reason, ' +
        '        0, :max_retries, :first_failed_at, :next_retry_at, :is_permanent, :is_archived)',
        Root.ToJSON, MakeCtx(FConnection));

      Logger.LogInfo('FailedFileRetry', Format('Recorded transient failure for [%s]: %s (next retry in %s)',
        [SourcePath, FailureReason, NextRetryStr]));
    end;
  finally
    Root.Free;
  end;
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
        '  AND is_archived = 0 ' +
        '  AND is_permanent = 0 ' +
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
        '  AND is_archived = 0 ' +
        '  AND is_permanent = 0 ' +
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
      '  AND (retry_count >= max_retries OR is_permanent = 1 OR is_archived = 1) ' +
      '  AND first_failed_at < :cutoff_date',
      Root.ToJSON, Ctx);
  finally
    Root.Free;
  end;
end;

procedure TFailedFileRetryManager.ArchiveExpiredRetries(MaxAgeHours: Integer = 24);
var
  Ctx: TUniQueryContext;
  Root: TJSONObject;
begin
  Ctx := MakeCtx(FConnection);
  Root := TJSONObject.Create;
  try
    Root.AddPair('cutoff_date', FormatDateTime('yyyy-mm-dd hh:nn:ss', IncHour(Now, -MaxAgeHours)));
    Root.AddPair('now', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    UniDbExec(
      'UPDATE failed_file_retries ' +
      'SET is_archived = 1, archived_at = :now, updated_at = :now ' +
      'WHERE is_resolved = 0 AND is_archived = 0 ' +
      '  AND (first_failed_at <= :cutoff_date OR retry_count >= max_retries OR is_permanent = 1)',
      Root.ToJSON, Ctx);
  finally
    Root.Free;
  end;
end;

function TFailedFileRetryManager.GetArchivedFailures(TaskID: Integer): TArray<TFailedFileRecord>;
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
      UniDbSelect(
        'SELECT * FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND (is_archived = 1 OR is_permanent = 1 OR retry_count >= max_retries) ' +
        'ORDER BY updated_at DESC',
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

function TFailedFileRetryManager.GetCooldownSourcePaths(TaskID: Integer): TArray<string>;
var
  Data: TFDMemTable;
  List: TList<string>;
  Root: TJSONObject;
begin
  List := TList<string>.Create;
  Data := nil;
  try
    Root := TJSONObject.Create;
    try
      Root.AddPair('task_id', TJSONNumber.Create(TaskID));
      Root.AddPair('now', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      UniDbSelect(
        'SELECT DISTINCT source_path FROM failed_file_retries ' +
        'WHERE task_id = :task_id ' +
        '  AND is_resolved = 0 ' +
        '  AND (is_permanent = 1 OR is_archived = 1 OR retry_count >= max_retries OR next_retry_at > :now)',
        Root.ToJSON, Data, MakeCtx(FConnection));
    finally
      Root.Free;
    end;

    if Assigned(Data) then
    begin
      Data.First;
      while not Data.Eof do
      begin
        List.Add(Data.FieldByName('source_path').AsString);
        Data.Next;
      end;
    end;

    Result := List.ToArray;
  finally
    Data.Free;
    List.Free;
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
      '  AND (is_permanent = 1 OR is_archived = 1 OR retry_count >= max_retries OR next_retry_at > :now)',
      Root.ToJSON, MakeCtx(FConnection));
  finally
    Root.Free;
  end;

  Result := (not VarIsNull(Val)) and (Val > 0);
end;

procedure TFailedFileRetryManager.RecordOrRetryFailure(TaskID: Integer;
  const SourcePath, TargetPath: string; Operation: TFailedFileOperation;
  const FailureReason: string; MaxRetries: Integer = 5;
  IsPermanent: Boolean = False);
var
  ExistingCount: Variant;
  Root: TJSONObject;
  NowStr: string;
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
    if IsPermanent then
    begin
      NowStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
      Root := TJSONObject.Create;
      try
        Root.AddPair('task_id', TJSONNumber.Create(TaskID));
        Root.AddPair('source_path', SourcePath);
        Root.AddPair('failure_reason', FailureReason);
        Root.AddPair('max_retries', TJSONNumber.Create(MaxRetries));
        Root.AddPair('now', NowStr);

        UniDbExec(
          'UPDATE failed_file_retries ' +
          'SET is_permanent = 1, is_archived = 1, archived_at = :now, retry_count = :max_retries, ' +
          '    failure_reason = :failure_reason, updated_at = :now ' +
          'WHERE task_id = :task_id AND source_path = :source_path AND is_resolved = 0',
          Root.ToJSON, MakeCtx(FConnection));
      finally
        Root.Free;
      end;
      Logger.LogWarning('FailedFileRetry',
        Format('Upgraded existing failure to PERMANENT [Task=%d, Path=%s]',
          [TaskID, SourcePath]));
    end
    else
    begin
      IncrementRetryCountByTask(TaskID, SourcePath);
      Logger.LogInfo('FailedFileRetry',
        Format('Incremented retry for existing failure [Task=%d, Path=%s]',
          [TaskID, SourcePath]));
    end;
  end
  else
  begin
    RecordFailure(TaskID, SourcePath, TargetPath, Operation, FailureReason, MaxRetries, IsPermanent);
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
