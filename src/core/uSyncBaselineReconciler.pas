unit uSyncBaselineReconciler;

{*******************************************************************************
  Atomic SQLite Staging Baseline Reconciler (P0-08 / P0-07)

  Replaces the legacy 5,000-row flush-then-wipe full snapshot and DFS-vs-BINARY
  two-cursor streaming merge with:
    1. Per-run writes into file_states_staging (PK: task_id, file_path)
    2. Fail-closed rollback/discard on any I/O, DB, cancel, or partial-scan error
    3. SQLite BINARY indexed set diffs (LEFT JOIN / INNER JOIN) for incremental mode
    4. Single BEGIN IMMEDIATE ... COMMIT atomic swap / merge into file_states

  FCIS constraint: zero FireDAC.* / Data.DB / VCL.* / FMX.* imports in src/core/.
  Database operations route solely through DeepBase.DB.DoQry + TSyncDatabase.
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.DateUtils, System.JSON, System.Variants, DeepBase.DB.DoQry,
  uSyncDatabase, uFileScanner, uFileHasher, uLogger;

type
  TScanCompletionStatus = (scComplete, scPartial, scFailed, scCancelled);

  TBaselineScanCallback = reference to procedure(const AAction, AAbsPath: string;
    ASize: Int64; AMtime: TDateTime; const AHash, AFromPath: string);

  TBaselineExcludePredicate = reference to function(const AAbsPath: string): Boolean;
  TBaselineCancelCheck = reference to function: Boolean;
  TBaselineFlushHook = reference to procedure(const ABatchIndex, ABatchCount: Integer);

  TBaselineReconcileRequest = record
    Database: TSyncDatabase;
    TaskID: Integer;
    SourcePath: string;
    FullSnapshot: Boolean;
    IgnorePatterns: TArray<string>;
    IncludePatterns: TArray<string>;
    UseHashComparison: Boolean;
    HashOption: THashOption;
    FlushBatchSize: Integer;
    DiffPageSize: Integer;
    ShouldExclude: TBaselineExcludePredicate;
    IsCancelled: TBaselineCancelCheck;
    Callback: TBaselineScanCallback;
    OnBeforeStagingFlush: TBaselineFlushHook;
    OnBeforeAtomicCommit: TProc;
    ForceUnsafeForReconcile: Boolean;
  end;

  TBaselineReconcileResult = record
    Status: TScanCompletionStatus;
    SafeForReconcile, BaselineMissing: Boolean;
    ScannedCount, AddedCount, ModifiedCount, DeletedCount, StagingFlushedBatches: Integer;
    ErrorMessage: string;
  end;

  TSyncBaselineReconciler = class
  public
    class procedure EnsureStagingTable(ADatabase: TSyncDatabase); static;
    class procedure ClearStaging(ADatabase: TSyncDatabase; ATaskID: Integer); static;
    class function GetStagingCount(ADatabase: TSyncDatabase; ATaskID: Integer): Integer; static;
    class function Execute(const ARequest: TBaselineReconcileRequest): TBaselineReconcileResult; static;
  end;

implementation

const
  DEFAULT_FLUSH_BATCH_SIZE = 5000;
  DEFAULT_DIFF_PAGE_SIZE = 200;
  STAGING_MULTI_ROW_CHUNK = 40;
  DATETIME_SQL_FMT = 'yyyy-mm-dd hh:nn:ss';

type
  TStagingFileRow = record
    FilePath, FileHash, ModifiedTimeStr, LastSyncTimeStr: string;
    FileSize, ModifiedUnix: Int64;
    ModifiedTime: TDateTime;
  end;

function MakeCtx(ADatabase: TSyncDatabase): TUniQueryContext;
begin
  Result := UniDbMakeContext(ADatabase.Connection, udbSQLite, 30, UniDbNewCorrelationId);
end;

function BuildTaskIdParams(ATaskID: Integer): string;
var Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    Result := Root.ToJSON;
  finally Root.Free; end;
end;

function BuildPageParams(ATaskID: Integer; const ALastPath: string; ALimit: Integer;
  AIncludeHash: Boolean = False; AUseHash: Boolean = False): string;
var Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    Root.AddPair('last_path', ALastPath);
    Root.AddPair('limit', TJSONNumber.Create(ALimit));
    if AIncludeHash then Root.AddPair('use_hash', TJSONNumber.Create(Ord(AUseHash)));
    Result := Root.ToJSON;
  finally Root.Free; end;
end;

procedure RunImmediateTx(ADatabase: TSyncDatabase; const ACtx: TUniQueryContext;
  const AProc: TProc);
var
  UseSavepoint: Boolean;
begin
  TMonitor.Enter(ADatabase.Connection);
  try
    UseSavepoint := ADatabase.InTransaction;
    if UseSavepoint then
      ADatabase.Connection.ExecSQL('SAVEPOINT sp_reconcile')
    else
      ADatabase.Connection.ExecSQL('BEGIN IMMEDIATE');
    try
      AProc();
      if UseSavepoint then
        ADatabase.Connection.ExecSQL('RELEASE SAVEPOINT sp_reconcile')
      else
        ADatabase.Connection.ExecSQL('COMMIT');
    except
      try
        if UseSavepoint then
        begin
          ADatabase.Connection.ExecSQL('ROLLBACK TO SAVEPOINT sp_reconcile');
          ADatabase.Connection.ExecSQL('RELEASE SAVEPOINT sp_reconcile');
        end
        else
          ADatabase.Connection.ExecSQL('ROLLBACK');
      except
      end;
      raise;
    end;
  finally
    TMonitor.Exit(ADatabase.Connection);
  end;
end;

function BuildMultiInsertSQL(ARowCount: Integer): string;
var
  SB: TStringBuilder;
  I: Integer;
begin
  SB := TStringBuilder.Create;
  try
    SB.Append('INSERT OR REPLACE INTO file_states_staging (task_id, file_path, file_hash, ' +
      'file_size, modified_time, modified_unix, mtime_double, last_sync_time, sync_status, ' +
      'exists_in_source, exists_in_target) VALUES ');
    for I := 0 to ARowCount - 1 do
    begin
      if I > 0 then SB.Append(',');
      SB.AppendFormat('(:task_id,:p%d,:h%d,:s%d,:m%d,:u%d,:d%d,:ls%d,''synced'',1,1)',
        [I, I, I, I, I, I, I]);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function IsPathExcluded(const ARequest: TBaselineReconcileRequest;
  const AAbsPath: string): Boolean;
begin
  if Assigned(ARequest.ShouldExclude) then
    Exit(ARequest.ShouldExclude(AAbsPath));
  if TFileScanner.PathMatchesIgnorePatterns(AAbsPath, ARequest.IgnorePatterns) then
    Exit(True);
  if (Length(ARequest.IncludePatterns) > 0) and
     (not TFileScanner.PathMatchesIncludePatterns(AAbsPath, ARequest.IncludePatterns)) then
    Exit(True);
  Result := False;
end;

function NormalizeLocalBase(const ASourcePath: string): string;
begin
  try
    Result := ExpandFileName(StringReplace(ASourcePath, '/', '\', [rfReplaceAll]));
  except
    Result := StringReplace(ASourcePath, '/', '\', [rfReplaceAll]);
  end;
end;

function TryParseSqlDateTime(const AText: string; out AValue: TDateTime): Boolean;
var
  FS: TFormatSettings;
begin
  FS := TFormatSettings.Create;
  FS.DateSeparator := '-';
  FS.TimeSeparator := ':';
  FS.ShortDateFormat := 'yyyy-mm-dd';
  FS.LongTimeFormat := 'hh:nn:ss';
  Result := TryStrToDateTime(AText, AValue, FS);
  if not Result then
    AValue := 0;
end;

procedure FlushStagingBatch(ADatabase: TSyncDatabase; const ACtx: TUniQueryContext;
  ATaskID: Integer; ABatch: TList<TStagingFileRow>; ABatchIndex: Integer;
  const AHook: TBaselineFlushHook);
var
  ChunkSQL, SingleSQL: string;
  Offset, TakeCount: Integer;
  Root: TJSONObject;
  Row: TStagingFileRow;
begin
  if ABatch.Count = 0 then
    Exit;

  ChunkSQL := BuildMultiInsertSQL(STAGING_MULTI_ROW_CHUNK);
  SingleSQL := BuildMultiInsertSQL(1);

  RunImmediateTx(ADatabase, ACtx,
    procedure
    var
      J: Integer;
    begin
      if Assigned(AHook) then
        AHook(ABatchIndex, ABatch.Count);

      Offset := 0;
      while Offset < ABatch.Count do
      begin
        if (ABatch.Count - Offset) >= STAGING_MULTI_ROW_CHUNK then
          TakeCount := STAGING_MULTI_ROW_CHUNK
        else
          TakeCount := 1;

        Root := TJSONObject.Create;
        try
          Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
          for J := 0 to TakeCount - 1 do
          begin
            Row := ABatch[Offset + J];
            Root.AddPair('p' + IntToStr(J), Row.FilePath);
            Root.AddPair('h' + IntToStr(J), Row.FileHash);
            Root.AddPair('s' + IntToStr(J), TJSONNumber.Create(Row.FileSize));
            Root.AddPair('m' + IntToStr(J), Row.ModifiedTimeStr);
            Root.AddPair('u' + IntToStr(J), TJSONNumber.Create(Row.ModifiedUnix));
            Root.AddPair('d' + IntToStr(J), TJSONNumber.Create(Double(Row.ModifiedTime)));
            Root.AddPair('ls' + IntToStr(J), Row.LastSyncTimeStr);
          end;

          if TakeCount = STAGING_MULTI_ROW_CHUNK then
            UniDbExec(ChunkSQL, Root.ToJSON, ACtx)
          else
            UniDbExec(SingleSQL, Root.ToJSON, ACtx);
        finally
          Root.Free;
        end;
        Inc(Offset, TakeCount);
      end;
    end);
end;

function FetchDiffPageArray(const ACtx: TUniQueryContext; const ASQL: string;
  ATaskID: Integer; const ALastPath: string; ALimit: Integer;
  AIncludeHash, AUseHash: Boolean): TJSONArray;
var V: Variant; JsonText: string; Parsed: TJSONValue;
begin
  V := UniDbScalar(ASQL, BuildPageParams(ATaskID, ALastPath, ALimit, AIncludeHash, AUseHash), ACtx);
  if VarIsNull(V) or VarIsEmpty(V) then JsonText := '[]' else JsonText := VarToStr(V);
  if Trim(JsonText) = '' then JsonText := '[]';
  Parsed := TJSONObject.ParseJSONValue(JsonText);
  if Parsed is TJSONArray then Exit(TJSONArray(Parsed));
  Parsed.Free;
  raise Exception.Create('Reconcile diff query did not return JSON array');
end;

procedure ReadDiffRow(AObj: TJSONObject; out ARelPath, AHash: string;
  out ASize: Int64; out AMtime: TDateTime);
var
  MtimeStr: string;
  MtimeDbl: Double;
begin
  ARelPath := '';
  AHash := '';
  ASize := 0;
  AMtime := 0;
  AObj.TryGetValue<string>('p', ARelPath);
  AObj.TryGetValue<string>('h', AHash);
  AObj.TryGetValue<Int64>('s', ASize);
  if AObj.TryGetValue<Double>('d', MtimeDbl) and (MtimeDbl > 0) then
    AMtime := TDateTime(MtimeDbl)
  else if AObj.TryGetValue<string>('m', MtimeStr) and (MtimeStr <> '') then
    TryParseSqlDateTime(MtimeStr, AMtime);
end;

function EmitPagedEvents(const ACtx: TUniQueryContext; const ASQL, AAction, ALocalBase: string;
  const ARequest: TBaselineReconcileRequest; AIncludeHash: Boolean;
  AFilterExcluded: Boolean): Integer;
var
  LastPath: string;
  Arr: TJSONArray;
  I: Integer;
  Obj: TJSONObject;
  RelPath, HashVal, AbsPath: string;
  CurSize: Int64;
  CurTime: TDateTime;
  PageLen: Integer;
  PageSize: Integer;
begin
  Result := 0;
  PageSize := ARequest.DiffPageSize;
  if PageSize <= 0 then PageSize := DEFAULT_DIFF_PAGE_SIZE;
  LastPath := '';

  while True do
  begin
    // FireDAC SQLite caps untyped JSON scalar columns at 32767 bytes (DatS-32);
    // adaptively halve page size when long paths overflow a single JSON page.
    Arr := nil;
    while Arr = nil do
    begin
      try
        Arr := FetchDiffPageArray(ACtx, ASQL, ARequest.TaskID, LastPath, PageSize,
          AIncludeHash, ARequest.UseHashComparison);
      except
        on E: Exception do
          if (PageSize > 1) and ((Pos('DatS', E.Message) > 0) or (Pos('overflow', LowerCase(E.Message)) > 0)) then
            PageSize := PageSize div 2
          else
            raise;
      end;
    end;
    try
      PageLen := Arr.Count;
      if PageLen = 0 then Break;

      for I := 0 to PageLen - 1 do
      begin
        Obj := Arr.Items[I] as TJSONObject;
        ReadDiffRow(Obj, RelPath, HashVal, CurSize, CurTime);
        LastPath := RelPath;
        AbsPath := TPath.Combine(ALocalBase, RelPath);

        if AFilterExcluded and IsPathExcluded(ARequest, AbsPath) then
          Continue;

        Inc(Result);
        if Assigned(ARequest.Callback) then
        begin
          if AAction = 'deleted' then
            ARequest.Callback('deleted', AbsPath, 0, 0, '', '')
          else
            ARequest.Callback(AAction, AbsPath, CurSize, CurTime, HashVal, '');
        end;
      end;

      if PageLen < PageSize then
        Break;
    finally
      Arr.Free;
    end;
  end;
end;

procedure SafeClearStaging(ADatabase: TSyncDatabase; ATaskID: Integer);
begin
  try
    TSyncBaselineReconciler.ClearStaging(ADatabase, ATaskID);
  except
  end;
end;

{ TSyncBaselineReconciler }

class procedure TSyncBaselineReconciler.EnsureStagingTable(ADatabase: TSyncDatabase);
begin
  if not Assigned(ADatabase) then
    raise EArgumentNilException.Create('ADatabase is required for EnsureStagingTable');

  TMonitor.Enter(ADatabase.Connection);
  try
    ADatabase.Connection.ExecSQL(
      'CREATE TABLE IF NOT EXISTS file_states_staging (' +
      '  task_id INTEGER NOT NULL,' +
      '  file_path TEXT NOT NULL,' +
      '  file_hash TEXT,' +
      '  file_size INTEGER DEFAULT 0,' +
      '  modified_time DATETIME,' +
      '  modified_unix INTEGER DEFAULT 0,' +
      '  mtime_double REAL DEFAULT 0,' +
      '  last_sync_time DATETIME,' +
      '  sync_status TEXT NOT NULL DEFAULT ''synced'',' +
      '  exists_in_source BOOLEAN NOT NULL DEFAULT 1,' +
      '  exists_in_target BOOLEAN NOT NULL DEFAULT 1,' +
      '  PRIMARY KEY (task_id, file_path)' +
      ')');
  finally
    TMonitor.Exit(ADatabase.Connection);
  end;
end;

class procedure TSyncBaselineReconciler.ClearStaging(ADatabase: TSyncDatabase;
  ATaskID: Integer);
var
  Ctx: TUniQueryContext;
begin
  if not Assigned(ADatabase) or (ATaskID <= 0) then
    Exit;
  Ctx := MakeCtx(ADatabase);
  UniDbExec('DELETE FROM file_states_staging WHERE task_id = :task_id',
    BuildTaskIdParams(ATaskID), Ctx);
end;

class function TSyncBaselineReconciler.GetStagingCount(ADatabase: TSyncDatabase;
  ATaskID: Integer): Integer;
var
  Ctx: TUniQueryContext;
  V: Variant;
begin
  Result := 0;
  if not Assigned(ADatabase) or (ATaskID <= 0) then
    Exit;
  Ctx := MakeCtx(ADatabase);
  V := UniDbScalar('SELECT COUNT(*) FROM file_states_staging WHERE task_id = :task_id',
    BuildTaskIdParams(ATaskID), Ctx);
  if not VarIsNull(V) and not VarIsEmpty(V) then
    Result := V;
end;

class function TSyncBaselineReconciler.Execute(
  const ARequest: TBaselineReconcileRequest): TBaselineReconcileResult;
const
  SQL_FULL_ALL =
    'SELECT COALESCE(json_group_array(json_object(''p'', p, ''h'', h, ''s'', s, ''m'', m, ''d'', d)), ''[]'') ' +
    'FROM (SELECT file_path AS p, COALESCE(file_hash, '''') AS h, file_size AS s, ' +
    'COALESCE(modified_time, '''') AS m, COALESCE(mtime_double, 0) AS d ' +
    'FROM file_states_staging WHERE task_id = :task_id AND file_path > :last_path ' +
    'ORDER BY file_path LIMIT :limit)';
  SQL_INC_ADDED =
    'SELECT COALESCE(json_group_array(json_object(''p'', p, ''h'', h, ''s'', s, ''m'', m, ''d'', d)), ''[]'') ' +
    'FROM (SELECT s.file_path AS p, COALESCE(s.file_hash, '''') AS h, s.file_size AS s, ' +
    'COALESCE(s.modified_time, '''') AS m, COALESCE(s.mtime_double, 0) AS d ' +
    'FROM file_states_staging s ' +
    'LEFT JOIN file_states f ON f.task_id = s.task_id AND f.file_path = s.file_path ' +
    'WHERE s.task_id = :task_id AND f.file_path IS NULL AND s.file_path > :last_path ' +
    'ORDER BY s.file_path LIMIT :limit)';
  SQL_INC_MODIFIED =
    'SELECT COALESCE(json_group_array(json_object(''p'', p, ''h'', h, ''s'', s, ''m'', m, ''d'', d)), ''[]'') ' +
    'FROM (SELECT s.file_path AS p, COALESCE(s.file_hash, '''') AS h, s.file_size AS s, ' +
    'COALESCE(s.modified_time, '''') AS m, COALESCE(s.mtime_double, 0) AS d ' +
    'FROM file_states_staging s ' +
    'INNER JOIN file_states f ON f.task_id = s.task_id AND f.file_path = s.file_path ' +
    'WHERE s.task_id = :task_id AND s.file_path > :last_path AND (' +
    '  f.file_size <> s.file_size OR ' +
    '  COALESCE(strftime(''%s'', f.modified_time), COALESCE(f.modified_time, '''')) <> ' +
    '  COALESCE(strftime(''%s'', s.modified_time), COALESCE(s.modified_time, '''')) OR ' +
    '  (:use_hash = 1 AND COALESCE(s.file_hash, '''') <> '''' AND COALESCE(f.file_hash, '''') <> '''' AND f.file_hash <> s.file_hash)' +
    ') ORDER BY s.file_path LIMIT :limit)';
  SQL_INC_DELETED =
    'SELECT COALESCE(json_group_array(json_object(''p'', p, ''h'', '''', ''s'', 0, ''m'', '''', ''d'', 0)), ''[]'') ' +
    'FROM (SELECT f.file_path AS p FROM file_states f ' +
    'LEFT JOIN file_states_staging s ON s.task_id = f.task_id AND s.file_path = f.file_path ' +
    'WHERE f.task_id = :task_id AND s.file_path IS NULL AND f.file_path > :last_path ' +
    'ORDER BY f.file_path LIMIT :limit)';
var
  Ctx: TUniQueryContext;
  LocalBase: string;
  FlushSize: Integer;
  Batch: TList<TStagingFileRow>;
  Scanner: TFileScanner;
  Cancelled: Boolean;
  BatchIdx: Integer;
  TotalScanned: Integer;
  TaskParams: string;
  NowStr: string;
begin
  Result := Default(TBaselineReconcileResult);
  Result.Status := scFailed;
  Result.SafeForReconcile := False;

  if (not Assigned(ARequest.Database)) or (ARequest.TaskID <= 0) or
     (Trim(ARequest.SourcePath) = '') then
  begin
    Result.ErrorMessage := 'Invalid baseline reconcile request';
    Exit;
  end;

  LocalBase := NormalizeLocalBase(ARequest.SourcePath);
  if not TDirectory.Exists(LocalBase) then
  begin
    Result.ErrorMessage := 'Source directory does not exist: ' + LocalBase;
    Logger.LogError('BaselineReconciler', Result.ErrorMessage);
    raise EDirectoryNotFoundException.Create(Result.ErrorMessage);
  end;

  if (not ARequest.FullSnapshot) and
     (ARequest.Database.GetFileStateCount(ARequest.TaskID) = 0) then
  begin
    Result.BaselineMissing := True;
    Result.Status := scComplete;
    Result.SafeForReconcile := True;
    Exit;
  end;

  FlushSize := ARequest.FlushBatchSize;
  if FlushSize <= 0 then
    FlushSize := DEFAULT_FLUSH_BATCH_SIZE;

  Ctx := MakeCtx(ARequest.Database);
  TaskParams := BuildTaskIdParams(ARequest.TaskID);
  EnsureStagingTable(ARequest.Database);
  ClearStaging(ARequest.Database, ARequest.TaskID);

  Batch := TList<TStagingFileRow>.Create;
  Scanner := TFileScanner.Create(LocalBase, 1000);
  Cancelled := False;
  BatchIdx := 0;
  TotalScanned := 0;
  NowStr := FormatDateTime(DATETIME_SQL_FMT, Now);
  try
    try
      Scanner.IgnorePatterns := ARequest.IgnorePatterns;
      Scanner.IncludePatterns := ARequest.IncludePatterns;

      Scanner.EnumerateFiles(
        procedure(const FilePath: string; var Continue: Boolean)
        var
          RelPath, HashVal: string;
          CurSize: Int64;
          CurTime: TDateTime;
          Row: TStagingFileRow;
        begin
          if Assigned(ARequest.IsCancelled) and ARequest.IsCancelled() then
          begin
            Cancelled := True;
            Continue := False;
            Exit;
          end;

          if IsPathExcluded(ARequest, FilePath) then
            Exit;

          try
            if not TFile.Exists(FilePath) then
              Exit;
            CurSize := TFile.GetSize(FilePath);
            CurTime := TFile.GetLastWriteTime(FilePath);
          except
            Exit;
          end;

          RelPath := ExtractRelativePath(IncludeTrailingPathDelimiter(LocalBase), FilePath);
          HashVal := '';
          if ARequest.UseHashComparison then
          begin
            try
              HashVal := TFileHasher.ComputeSHA256(FilePath, ARequest.HashOption);
            except
              HashVal := '';
            end;
          end;

          Row.FilePath := RelPath;
          Row.FileHash := HashVal;
          Row.FileSize := CurSize;
          Row.ModifiedTime := CurTime;
          Row.ModifiedTimeStr := FormatDateTime(DATETIME_SQL_FMT, CurTime);
          Row.ModifiedUnix := DateTimeToUnix(CurTime, False);
          Row.LastSyncTimeStr := NowStr;
          Batch.Add(Row);
          Inc(TotalScanned);

          if Batch.Count >= FlushSize then
          begin
            Inc(BatchIdx);
            FlushStagingBatch(ARequest.Database, Ctx, ARequest.TaskID, Batch,
              BatchIdx, ARequest.OnBeforeStagingFlush);
            Batch.Clear;
          end;
        end);

      if Cancelled then
      begin
        SafeClearStaging(ARequest.Database, ARequest.TaskID);
        Result.Status := scCancelled;
        Result.SafeForReconcile := False;
        Result.ScannedCount := TotalScanned;
        Result.StagingFlushedBatches := BatchIdx;
        Exit;
      end;

      if ARequest.ForceUnsafeForReconcile then
      begin
        SafeClearStaging(ARequest.Database, ARequest.TaskID);
        Result.Status := scPartial;
        Result.SafeForReconcile := False;
        Result.ScannedCount := TotalScanned;
        Result.StagingFlushedBatches := BatchIdx;
        Exit;
      end;

      if Batch.Count > 0 then
      begin
        Inc(BatchIdx);
        FlushStagingBatch(ARequest.Database, Ctx, ARequest.TaskID, Batch,
          BatchIdx, ARequest.OnBeforeStagingFlush);
        Batch.Clear;
      end;

      Result.Status := scComplete;
      Result.SafeForReconcile := True;
      Result.ScannedCount := TotalScanned;
      Result.StagingFlushedBatches := BatchIdx;

      if ARequest.FullSnapshot then
      begin
        if Assigned(ARequest.Callback) then
          Result.AddedCount := EmitPagedEvents(Ctx, SQL_FULL_ALL, 'added', LocalBase,
            ARequest, False, False)
        else
          Result.AddedCount := TotalScanned;

        RunImmediateTx(ARequest.Database, Ctx,
          procedure
          begin
            if Assigned(ARequest.OnBeforeAtomicCommit) then
              ARequest.OnBeforeAtomicCommit();
            UniDbExec('DELETE FROM file_states WHERE task_id = :task_id', TaskParams, Ctx);
            UniDbExec(
              'INSERT INTO file_states (task_id, file_path, file_hash, file_size, ' +
              'modified_time, last_sync_time, sync_status, exists_in_source, exists_in_target, updated_at) ' +
              'SELECT task_id, file_path, file_hash, file_size, modified_time, last_sync_time, ' +
              'sync_status, exists_in_source, exists_in_target, CURRENT_TIMESTAMP ' +
              'FROM file_states_staging WHERE task_id = :task_id',
              TaskParams, Ctx);
            UniDbExec('DELETE FROM file_states_staging WHERE task_id = :task_id', TaskParams, Ctx);
          end);
      end
      else
      begin
        Result.AddedCount := EmitPagedEvents(Ctx, SQL_INC_ADDED, 'added', LocalBase,
          ARequest, False, False);
        Result.ModifiedCount := EmitPagedEvents(Ctx, SQL_INC_MODIFIED, 'modified', LocalBase,
          ARequest, True, False);
        if Result.SafeForReconcile and (Result.Status = scComplete) then
          Result.DeletedCount := EmitPagedEvents(Ctx, SQL_INC_DELETED, 'deleted', LocalBase,
            ARequest, False, True);

        RunImmediateTx(ARequest.Database, Ctx,
          procedure
          begin
            if Assigned(ARequest.OnBeforeAtomicCommit) then
              ARequest.OnBeforeAtomicCommit();
            UniDbExec(
              'DELETE FROM file_states WHERE task_id = :task_id AND NOT EXISTS (' +
              'SELECT 1 FROM file_states_staging s ' +
              'WHERE s.task_id = file_states.task_id AND s.file_path = file_states.file_path)',
              TaskParams, Ctx);
            UniDbExec(
              'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, file_size, ' +
              'modified_time, last_sync_time, sync_status, exists_in_source, exists_in_target, updated_at) ' +
              'SELECT task_id, file_path, file_hash, file_size, modified_time, last_sync_time, ' +
              'sync_status, exists_in_source, exists_in_target, CURRENT_TIMESTAMP ' +
              'FROM file_states_staging WHERE task_id = :task_id',
              TaskParams, Ctx);
            UniDbExec('DELETE FROM file_states_staging WHERE task_id = :task_id', TaskParams, Ctx);
          end);
      end;
    except
      on E: Exception do
      begin
        SafeClearStaging(ARequest.Database, ARequest.TaskID);
        Result.Status := scFailed;
        Result.SafeForReconcile := False;
        Result.ErrorMessage := E.Message;
        Logger.LogError('BaselineReconciler', 'Reconcile failed (fail-closed): ' + E.Message);
        raise;
      end;
    end;
  finally
    Scanner.Free;
    Batch.Free;
  end;
end;

end.
