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
  System.DateUtils, System.JSON, System.Variants, System.Hash, DeepBase.DB.DoQry,
  DeepBase.FS.IndexContract, uSyncDatabase, uSyncHighPerfEngine, uFileScanner,
  uFileHasher, uLogger;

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
    HighPerfProvider: ISyncFastIndexProvider;
    DisableHighPerf: Boolean;
  end;

  TBaselineReconcileResult = record
    Status: TScanCompletionStatus;
    SafeForReconcile, BaselineMissing: Boolean;
    ScannedCount, AddedCount, ModifiedCount, DeletedCount, StagingFlushedBatches: Integer;
    UsedHighPerfTier1, UsedIncrementalChanges, TriggeredResync: Boolean;
    ReconciledScopeCount: Integer;
    ErrorMessage: string;
  end;

  TSyncBaselineReconciler = class
  public
    class procedure EnsureStagingTable(ADatabase: TSyncDatabase); static;
    class procedure EnsureCursorTable(ADatabase: TSyncDatabase); static;
    class function LoadIndexCursor(ADatabase: TSyncDatabase; ATaskID: Integer;
      out ARootPath: string; out ACursor: TDbFsCursor;
      out ALocalRuleDigest: string): Boolean; static;
    class procedure SaveIndexCursor(ADatabase: TSyncDatabase; ATaskID: Integer;
      const ARootPath: string; const ACursor: TDbFsCursor;
      const ALocalRuleDigest: string); static;
    class procedure ClearIndexCursor(ADatabase: TSyncDatabase; ATaskID: Integer); static;
    class procedure ClearStaging(ADatabase: TSyncDatabase; ATaskID: Integer); static;
    class function GetStagingCount(ADatabase: TSyncDatabase; ATaskID: Integer): Integer; static;
    class function Execute(const ARequest: TBaselineReconcileRequest): TBaselineReconcileResult; static;
  end;

implementation

uses
  DeepBase.FS.FastScanner;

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

class procedure TSyncBaselineReconciler.EnsureCursorTable(ADatabase: TSyncDatabase);
begin
  if not Assigned(ADatabase) then
    raise EArgumentNilException.Create('ADatabase is required for EnsureCursorTable');

  TMonitor.Enter(ADatabase.Connection);
  try
    ADatabase.Connection.ExecSQL(
      'CREATE TABLE IF NOT EXISTS sync_index_cursors (' +
      '  task_id INTEGER PRIMARY KEY,' +
      '  root_path TEXT NOT NULL,' +
      '  volume_guid TEXT NOT NULL,' +
      '  root_file_id TEXT NOT NULL,' +
      '  epoch_guid TEXT NOT NULL,' +
      '  seq TEXT NOT NULL,' +
      '  vis_ctx_id TEXT NOT NULL,' +
      '  policy_digest TEXT NOT NULL,' +
      '  local_rule_digest TEXT NOT NULL,' +
      '  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP' +
      ')');
  finally
    TMonitor.Exit(ADatabase.Connection);
  end;
end;

class function TSyncBaselineReconciler.LoadIndexCursor(ADatabase: TSyncDatabase;
  ATaskID: Integer; out ARootPath: string; out ACursor: TDbFsCursor;
  out ALocalRuleDigest: string): Boolean;
var
  Ctx: TUniQueryContext;
  V: Variant;
  JsonText, RootHex, SeqStr: string;
  Parsed: TJSONValue;
  Obj: TJSONObject;
begin
  Result := False;
  ARootPath := '';
  ACursor := Default(TDbFsCursor);
  ALocalRuleDigest := '';
  if not Assigned(ADatabase) or (ATaskID <= 0) then
    Exit;

  EnsureCursorTable(ADatabase);
  Ctx := MakeCtx(ADatabase);
  V := UniDbScalar(
    'SELECT json_object(' +
    '  ''root_path'', root_path, ''volume_guid'', volume_guid,' +
    '  ''root_file_id'', root_file_id, ''epoch_guid'', epoch_guid,' +
    '  ''seq'', seq, ''vis_ctx_id'', vis_ctx_id,' +
    '  ''policy_digest'', policy_digest, ''local_rule_digest'', local_rule_digest) ' +
    'FROM sync_index_cursors WHERE task_id = :task_id',
    BuildTaskIdParams(ATaskID), Ctx);
  if VarIsNull(V) or VarIsEmpty(V) then
    Exit;
  JsonText := Trim(VarToStr(V));
  if JsonText = '' then
    Exit;

  Parsed := TJSONObject.ParseJSONValue(JsonText);
  try
    if not (Parsed is TJSONObject) then
      Exit;
    Obj := TJSONObject(Parsed);
    Obj.TryGetValue<string>('root_path', ARootPath);
    Obj.TryGetValue<string>('volume_guid', ACursor.VolumeGuid);
    Obj.TryGetValue<string>('root_file_id', RootHex);
    Obj.TryGetValue<string>('epoch_guid', ACursor.ChangeLogEpochGuid);
    Obj.TryGetValue<string>('seq', SeqStr);
    Obj.TryGetValue<string>('vis_ctx_id', ACursor.CallerVisibilityContextId);
    Obj.TryGetValue<string>('policy_digest', ACursor.PolicyDigest);
    Obj.TryGetValue<string>('local_rule_digest', ALocalRuleDigest);
    if (RootHex <> '') and (not TDbFileId128.TryParseHex(RootHex, ACursor.RootFileId)) then
      Exit;
    if (SeqStr <> '') and (not TryParseUInt64Str(SeqStr, ACursor.Seq)) then
      Exit;
    Result := not ACursor.IsEmpty;
  finally
    Parsed.Free;
  end;
end;

class procedure TSyncBaselineReconciler.SaveIndexCursor(ADatabase: TSyncDatabase;
  ATaskID: Integer; const ARootPath: string; const ACursor: TDbFsCursor;
  const ALocalRuleDigest: string);
var
  Ctx: TUniQueryContext;
  Root: TJSONObject;
begin
  if not Assigned(ADatabase) or (ATaskID <= 0) or ACursor.IsEmpty then
    Exit;
  EnsureCursorTable(ADatabase);
  Ctx := MakeCtx(ADatabase);
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    Root.AddPair('root_path', ARootPath);
    // Prefix opaque strings with 'raw:' so DoQry.BindJsonParams never coerces
    // 36-char UUIDs (epoch_guid) to uppercase-braced ftGuid.
    Root.AddPair('volume_guid', 'raw:' + ACursor.VolumeGuid);
    Root.AddPair('root_file_id', 'raw:' + ACursor.RootFileId.ToHex);
    Root.AddPair('epoch_guid', 'raw:' + ACursor.ChangeLogEpochGuid);
    Root.AddPair('seq', UIntToStr(ACursor.Seq));
    Root.AddPair('vis_ctx_id', 'raw:' + ACursor.CallerVisibilityContextId);
    Root.AddPair('policy_digest', 'raw:' + ACursor.PolicyDigest);
    Root.AddPair('local_rule_digest', 'raw:' + ALocalRuleDigest);
    UniDbExec(
      'INSERT OR REPLACE INTO sync_index_cursors ' +
      '(task_id, root_path, volume_guid, root_file_id, epoch_guid, seq, ' +
      ' vis_ctx_id, policy_digest, local_rule_digest, updated_at) ' +
      'VALUES (:task_id, :root_path, substr(:volume_guid, 5), substr(:root_file_id, 5), ' +
      ' substr(:epoch_guid, 5), :seq, substr(:vis_ctx_id, 5), substr(:policy_digest, 5), ' +
      ' substr(:local_rule_digest, 5), CURRENT_TIMESTAMP)',
      Root.ToJSON, Ctx);
  finally
    Root.Free;
  end;
end;

class procedure TSyncBaselineReconciler.ClearIndexCursor(ADatabase: TSyncDatabase;
  ATaskID: Integer);
var
  Ctx: TUniQueryContext;
begin
  if not Assigned(ADatabase) or (ATaskID <= 0) then
    Exit;
  EnsureCursorTable(ADatabase);
  Ctx := MakeCtx(ADatabase);
  UniDbExec('DELETE FROM sync_index_cursors WHERE task_id = :task_id',
    BuildTaskIdParams(ATaskID), Ctx);
end;

function ComputeLocalRuleDigest(const ARequest: TBaselineReconcileRequest): string;
var
  Ign, IncP: TList<string>;
  SB: TStringBuilder;
  S: string;
begin
  Ign := TList<string>.Create;
  IncP := TList<string>.Create;
  SB := TStringBuilder.Create;
  try
    for S in ARequest.IgnorePatterns do
      if Trim(S) <> '' then
        Ign.Add(LowerCase(Trim(S)));
    for S in ARequest.IncludePatterns do
      if Trim(S) <> '' then
        IncP.Add(LowerCase(Trim(S)));
    Ign.Sort;
    IncP.Sort;
    SB.Append('h=').Append(Ord(ARequest.UseHashComparison)).Append(#10);
    SB.Append('ign=');
    for S in Ign do
      SB.Append(S).Append(#0);
    SB.Append(#10).Append('inc=');
    for S in IncP do
      SB.Append(S).Append(#0);
    Result := LowerCase(THashSHA2.GetHashString(SB.ToString, THashSHA2.TSHA2Version.SHA256));
  finally
    SB.Free;
    IncP.Free;
    Ign.Free;
  end;
end;

function BuildScopeRangeParams(ATaskID: Integer; const ALastPath: string;
  ALimit: Integer; const AScopeLo, AScopeHi: string;
  AIncludePaging: Boolean = True; AIncludeHash: Boolean = False; AUseHash: Boolean = False): string;
var
  Root: TJSONObject;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    if AIncludePaging then
    begin
      Root.AddPair('last_path', ALastPath);
      Root.AddPair('limit', TJSONNumber.Create(ALimit));
    end;
    Root.AddPair('scope_lo', AScopeLo);
    Root.AddPair('scope_hi', AScopeHi);
    if AIncludeHash then
      Root.AddPair('use_hash', TJSONNumber.Create(Ord(AUseHash)));
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function NormalizeAndPruneScopes(const ALocalBase: string;
  const ARawScopes: TArray<string>): TArray<string>;
var
  BaseNorm, BaseDelim, S, Parent: string;
  List, Pruned: TList<string>;
  I, J: Integer;
  IsChild, Exists: Boolean;
begin
  BaseNorm := ExcludeTrailingPathDelimiter(NormalizeLocalBase(ALocalBase));
  BaseDelim := IncludeTrailingPathDelimiter(BaseNorm);
  List := TList<string>.Create;
  Pruned := TList<string>.Create;
  try
    for S in ARawScopes do
    begin
      if Trim(S) = '' then
        Continue;
      Parent := ExcludeTrailingPathDelimiter(NormalizeLocalBase(S));
      while (not SameText(Parent, BaseNorm)) and
            Parent.StartsWith(BaseDelim, True) and
            (not TDirectory.Exists(Parent)) do
      begin
        Parent := ExcludeTrailingPathDelimiter(ExtractFileDir(Parent));
      end;
      if (not SameText(Parent, BaseNorm)) and (not Parent.StartsWith(BaseDelim, True)) then
        Parent := BaseNorm;
      Exists := False;
      for I := 0 to List.Count - 1 do
        if SameText(List[I], Parent) then
        begin
          Exists := True;
          Break;
        end;
      if not Exists then
        List.Add(Parent);
    end;

    // If root itself is dirty, collapse all child scopes to root.
    for I := 0 to List.Count - 1 do
      if SameText(List[I], BaseNorm) then
        Exit(TArray<string>.Create(BaseNorm));

    for I := 0 to List.Count - 1 do
    begin
      IsChild := False;
      for J := 0 to List.Count - 1 do
      begin
        if (I <> J) and List[I].StartsWith(IncludeTrailingPathDelimiter(List[J]), True) then
        begin
          IsChild := True;
          Break;
        end;
      end;
      if not IsChild then
        Pruned.Add(List[I]);
    end;
    Result := Pruned.ToArray;
  finally
    Pruned.Free;
    List.Free;
  end;
end;

function DeriveScopesFromEvents(const ALocalBase: string;
  const AEvents: TArray<TDbFsChangeEvent>): TArray<string>;
var
  List: TList<string>;
  Ev: TDbFsChangeEvent;
  P: string;
begin
  List := TList<string>.Create;
  try
    for Ev in AEvents do
    begin
      if Ev.VisibleOld and (Ev.OldPath <> '') then
      begin
        P := ExtractFileDir(StringReplace(Ev.OldPath, '/', '\', [rfReplaceAll]));
        if P <> '' then
          List.Add(P);
      end;
      if Ev.VisibleNew and (Ev.NewPath <> '') then
      begin
        P := ExtractFileDir(StringReplace(Ev.NewPath, '/', '\', [rfReplaceAll]));
        if P <> '' then
          List.Add(P);
      end;
    end;
    Result := NormalizeAndPruneScopes(ALocalBase, List.ToArray);
  finally
    List.Free;
  end;
end;

function EmitScopedDeletedEvents(const ACtx: TUniQueryContext;
  const ALocalBase, AScopeDir: string;
  const ARequest: TBaselineReconcileRequest): Integer;
const
  SQL_SCOPE_DELETED =
    'SELECT COALESCE(json_group_array(json_object(''p'', p, ''h'', '''', ''s'', 0, ''m'', '''', ''d'', 0)), ''[]'') ' +
    'FROM (SELECT f.file_path AS p FROM file_states f ' +
    'LEFT JOIN file_states_staging s ON s.task_id = f.task_id AND s.file_path = f.file_path ' +
    'WHERE f.task_id = :task_id AND s.file_path IS NULL ' +
    '  AND LOWER(f.file_path) >= LOWER(:scope_lo) AND LOWER(f.file_path) < LOWER(:scope_hi) ' +
    '  AND f.file_path > :last_path ' +
    'ORDER BY f.file_path LIMIT :limit)';
var
  RelPrefix, ScopeLo, ScopeHi, LastPath, JsonText, RelPath, HashVal, AbsPath: string;
  PageSize, PageLen, I: Integer;
  V: Variant;
  Parsed: TJSONValue;
  Arr: TJSONArray;
  Obj: TJSONObject;
  CurSize: Int64;
  CurTime: TDateTime;
begin
  Result := 0;
  RelPrefix := ExtractRelativePath(IncludeTrailingPathDelimiter(ALocalBase),
    ExcludeTrailingPathDelimiter(AScopeDir));
  RelPrefix := IncludeTrailingPathDelimiter(StringReplace(RelPrefix, '/', '\', [rfReplaceAll]));
  ScopeLo := RelPrefix;
  ScopeHi := Copy(RelPrefix, 1, Length(RelPrefix) - 1) + ']';
  PageSize := ARequest.DiffPageSize;
  if PageSize <= 0 then
    PageSize := DEFAULT_DIFF_PAGE_SIZE;
  LastPath := '';

  while True do
  begin
    Arr := nil;
    while Arr = nil do
    begin
      try
        V := UniDbScalar(SQL_SCOPE_DELETED,
          BuildScopeRangeParams(ARequest.TaskID, LastPath, PageSize, ScopeLo, ScopeHi), ACtx);
        if VarIsNull(V) or VarIsEmpty(V) then
          JsonText := '[]'
        else
          JsonText := VarToStr(V);
        if Trim(JsonText) = '' then
          JsonText := '[]';
        Parsed := TJSONObject.ParseJSONValue(JsonText);
        if Parsed is TJSONArray then
          Arr := TJSONArray(Parsed)
        else
        begin
          Parsed.Free;
          raise Exception.Create('Scoped deleted diff query did not return JSON array');
        end;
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
      if PageLen = 0 then
        Break;
      for I := 0 to PageLen - 1 do
      begin
        Obj := Arr.Items[I] as TJSONObject;
        ReadDiffRow(Obj, RelPath, HashVal, CurSize, CurTime);
        LastPath := RelPath;
        AbsPath := TPath.Combine(ALocalBase, RelPath);
        if IsPathExcluded(ARequest, AbsPath) then
          Continue;
        Inc(Result);
        if Assigned(ARequest.Callback) then
          ARequest.Callback('deleted', AbsPath, 0, 0, '', '');
      end;
      if PageLen < PageSize then
        Break;
    finally
      Arr.Free;
    end;
  end;
end;

function StageSubtreeWithFastScanner(const ARequest: TBaselineReconcileRequest;
  const ACtx: TUniQueryContext; const ALocalBase, AScopeDir, ANowStr: string;
  AFlushSize: Integer; ABatch: TList<TStagingFileRow>;
  var ABatchIdx, ATotalScanned: Integer;
  out ACancelled: Boolean): Boolean;
var
  Opts: TDbScanOptions;
  Sum: TDbScanSummary;
  LocalCancelled: Boolean;
  BaseDelim: string;
  LocalBatchIdx, LocalTotal: Integer;
begin
  Result := True;
  ACancelled := False;
  if not TDirectory.Exists(AScopeDir) then
    Exit(True);

  BaseDelim := IncludeTrailingPathDelimiter(ALocalBase);
  LocalCancelled := False;
  LocalBatchIdx := ABatchIdx;
  LocalTotal := ATotalScanned;

  Opts := TDbScanOptions.Default;
  Opts.IncludeFiles := True;
  Opts.IncludeDirectories := False;
  Opts.Recurse := True;
  Opts.FollowReparsePoints := False;

  Sum := ScanDirectoryEx(AScopeDir, Opts,
    function(const Entry: TDbScanEntry): Boolean
    var
      RelPath, HashVal: string;
      CurSize: Int64;
      CurTime: TDateTime;
      Row: TStagingFileRow;
    begin
      if Assigned(ARequest.IsCancelled) and ARequest.IsCancelled() then
      begin
        LocalCancelled := True;
        Exit(False);
      end;
      if Entry.IsDirectory or IsPathExcluded(ARequest, Entry.Path) then
        Exit(True);
      if not TryStatLocalFile(Entry.Path, CurSize, CurTime) then
        Exit(True);

      RelPath := ExtractRelativePath(BaseDelim, Entry.Path);
      HashVal := '';
      if ARequest.UseHashComparison then
      begin
        try
          HashVal := TFileHasher.ComputeSHA256(Entry.Path, ARequest.HashOption);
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
      Row.LastSyncTimeStr := ANowStr;
      ABatch.Add(Row);
      Inc(LocalTotal);

      if ABatch.Count >= AFlushSize then
      begin
        Inc(LocalBatchIdx);
        FlushStagingBatch(ARequest.Database, ACtx, ARequest.TaskID, ABatch,
          LocalBatchIdx, ARequest.OnBeforeStagingFlush);
        ABatch.Clear;
      end;
      Result := True;
    end,
    function(const DirPath: string; ErrorCode: Cardinal): TDbScanErrorAction
    begin
      Result := seaSkipSubtree;
    end,
    function(const DirPath: string): Boolean
    begin
      Result := not IsPathExcluded(ARequest, DirPath);
    end);

  ABatchIdx := LocalBatchIdx;
  ATotalScanned := LocalTotal;

  if LocalCancelled or (Sum.Completion = DeepBase.FS.FastScanner.scCancelled) then
  begin
    ACancelled := True;
    Result := False;
  end
  else
    Result := (Sum.Completion = DeepBase.FS.FastScanner.scComplete);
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

function ExecuteTier0StagingScan(const ARequest: TBaselineReconcileRequest;
  const ACtx: TUniQueryContext; const ALocalBase, ATaskParams, ANowStr: string;
  AFlushSize: Integer; ABatch: TList<TStagingFileRow>;
  out AScanned, ABatches: Integer; out ACancelled: Boolean): Boolean;
var
  Scanner: TFileScanner;
  LocalCancelled: Boolean;
  LocalBatchIdx, LocalTotal: Integer;
  BaseDelim: string;
begin
  BaseDelim := IncludeTrailingPathDelimiter(ALocalBase);
  LocalCancelled := False;
  LocalBatchIdx := 0;
  LocalTotal := 0;
  Scanner := TFileScanner.Create(ALocalBase, 1000);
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
          LocalCancelled := True;
          Continue := False;
          Exit;
        end;
        if IsPathExcluded(ARequest, FilePath) then
          Exit;
        if not TryStatLocalFile(FilePath, CurSize, CurTime) then
          Exit;

        RelPath := ExtractRelativePath(BaseDelim, FilePath);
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
        Row.LastSyncTimeStr := ANowStr;
        ABatch.Add(Row);
        Inc(LocalTotal);

        if ABatch.Count >= AFlushSize then
        begin
          Inc(LocalBatchIdx);
          FlushStagingBatch(ARequest.Database, ACtx, ARequest.TaskID, ABatch,
            LocalBatchIdx, ARequest.OnBeforeStagingFlush);
          ABatch.Clear;
        end;
      end);
  finally
    Scanner.Free;
  end;
  AScanned := LocalTotal;
  ABatches := LocalBatchIdx;
  ACancelled := LocalCancelled;
  Result := not LocalCancelled;
end;

procedure SaveCursorInsideTx(ADatabase: TSyncDatabase; const ACtx: TUniQueryContext;
  ATaskID: Integer; const ARootPath: string; const ACursor: TDbFsCursor;
  const ARuleDigest: string);
var
  Root: TJSONObject;
begin
  if ACursor.IsEmpty then
    Exit;
  Root := TJSONObject.Create;
  try
    Root.AddPair('task_id', TJSONNumber.Create(ATaskID));
    Root.AddPair('root_path', ARootPath);
    // Prefix opaque strings with 'raw:' so DoQry.BindJsonParams never coerces
    // 36-char UUIDs (epoch_guid) to uppercase-braced ftGuid.
    Root.AddPair('volume_guid', 'raw:' + ACursor.VolumeGuid);
    Root.AddPair('root_file_id', 'raw:' + ACursor.RootFileId.ToHex);
    Root.AddPair('epoch_guid', 'raw:' + ACursor.ChangeLogEpochGuid);
    Root.AddPair('seq', UIntToStr(ACursor.Seq));
    Root.AddPair('vis_ctx_id', 'raw:' + ACursor.CallerVisibilityContextId);
    Root.AddPair('policy_digest', 'raw:' + ACursor.PolicyDigest);
    Root.AddPair('local_rule_digest', 'raw:' + ARuleDigest);
    UniDbExec(
      'INSERT OR REPLACE INTO sync_index_cursors ' +
      '(task_id, root_path, volume_guid, root_file_id, epoch_guid, seq, ' +
      ' vis_ctx_id, policy_digest, local_rule_digest, updated_at) ' +
      'VALUES (:task_id, :root_path, substr(:volume_guid, 5), substr(:root_file_id, 5), ' +
      ' substr(:epoch_guid, 5), :seq, substr(:vis_ctx_id, 5), substr(:policy_digest, 5), ' +
      ' substr(:local_rule_digest, 5), CURRENT_TIMESTAMP)',
      Root.ToJSON, ACtx);
  finally
    Root.Free;
  end;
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
  LocalBase, TaskParams, NowStr, RuleDigest, SavedRoot, SavedDigest: string;
  FlushSize, BatchIdx, TotalScanned, I: Integer;
  Batch: TList<TStagingFileRow>;
  Provider: ISyncFastIndexProvider;
  TranslatedGlobs, Scopes: TArray<string>;
  SavedCursor, CursorToSave: TDbFsCursor;
  HasSavedCursor, Cancelled, UseTier1Baseline, AllScopesSafe, RootScopeIncluded: Boolean;
  UsedTier1Flag: Boolean;
  ChRes: TSyncFastChangesResult;
  ScanRes: TSyncFastScanResult;
  CatchUpSafe: Boolean;
  ScopeDir: string;
begin
  Result := Default(TBaselineReconcileResult);
  Result.Status := TScanCompletionStatus.scFailed;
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
    Result.Status := TScanCompletionStatus.scComplete;
    Result.SafeForReconcile := True;
    Exit;
  end;

  FlushSize := ARequest.FlushBatchSize;
  if FlushSize <= 0 then
    FlushSize := DEFAULT_FLUSH_BATCH_SIZE;

  Ctx := MakeCtx(ARequest.Database);
  TaskParams := BuildTaskIdParams(ARequest.TaskID);
  EnsureStagingTable(ARequest.Database);
  EnsureCursorTable(ARequest.Database);
  ClearStaging(ARequest.Database, ARequest.TaskID);

  if not ARequest.DisableHighPerf then
  begin
    if Assigned(ARequest.HighPerfProvider) then
      Provider := ARequest.HighPerfProvider
    else
      Provider := CreateDefaultHighPerfProvider;
  end;

  RuleDigest := ComputeLocalRuleDigest(ARequest);
  TranslatedGlobs := TranslateLegacyIgnoreToGlobs(ARequest.IgnorePatterns);
  Batch := TList<TStagingFileRow>.Create;
  Cancelled := False;
  BatchIdx := 0;
  TotalScanned := 0;
  CursorToSave := Default(TDbFsCursor);
  UseTier1Baseline := False;
  UsedTier1Flag := False;
  NowStr := FormatDateTime(DATETIME_SQL_FMT, Now);
  try
    try
      // ---- Branch A: Tier-1 incremental Changes() when cursor & rule digest match ----
      if (not ARequest.FullSnapshot) and Assigned(Provider) then
      begin
        HasSavedCursor := LoadIndexCursor(ARequest.Database, ARequest.TaskID,
          SavedRoot, SavedCursor, SavedDigest);
        if HasSavedCursor and SameText(SavedRoot, LocalBase) and (SavedDigest = RuleDigest) then
        begin
          ChRes := Provider.QueryChanges(LocalBase, SavedCursor, 1024, RuleDigest);
          if ChRes.FailClosed then
            raise Exception.CreateFmt('High-perf index fail-closed [%s]: %s',
              [FsErrorReasonToStr(ChRes.ErrorReason), ChRes.ErrorMessage]);

          if ChRes.FallbackToTier0 then
          begin
            ClearIndexCursor(ARequest.Database, ARequest.TaskID);
            Provider := nil;
          end
          else if ChRes.ResyncRequired or ChRes.RootIdentityChanged or
                  (ChRes.ErrorReason = erResyncRequired) then
          begin
            ClearIndexCursor(ARequest.Database, ARequest.TaskID);
            Result.TriggeredResync := True;
            UseTier1Baseline := True;
          end
          else if ChRes.Ok then
          begin
            Result.UsedHighPerfTier1 := True;
            Result.UsedIncrementalChanges := True;
            if Length(ChRes.ReconcileScopes) > 0 then
              Scopes := NormalizeAndPruneScopes(LocalBase, ChRes.ReconcileScopes)
            else if Length(ChRes.Events) > 0 then
              Scopes := DeriveScopesFromEvents(LocalBase, ChRes.Events)
            else
              Scopes := nil;

            Result.ReconciledScopeCount := Length(Scopes);
            if Length(Scopes) = 0 then
            begin
              if ChRes.SafeForReconcile and (not ARequest.ForceUnsafeForReconcile) then
              begin
                SaveIndexCursor(ARequest.Database, ARequest.TaskID, LocalBase,
                  ChRes.Cursor, RuleDigest);
                Result.Status := TScanCompletionStatus.scComplete;
                Result.SafeForReconcile := True;
              end
              else
              begin
                Result.Status := TScanCompletionStatus.scPartial;
                Result.SafeForReconcile := False;
              end;
              Exit;
            end;

            AllScopesSafe := True;
            RootScopeIncluded := False;
            for ScopeDir in Scopes do
            begin
              if SameText(ExcludeTrailingPathDelimiter(ScopeDir), ExcludeTrailingPathDelimiter(LocalBase)) then
                RootScopeIncluded := True;
              if not StageSubtreeWithFastScanner(ARequest, Ctx, LocalBase, ScopeDir,
                   NowStr, FlushSize, Batch, BatchIdx, TotalScanned, Cancelled) then
                AllScopesSafe := False;
              if Cancelled then
                Break;
            end;

            if Cancelled then
            begin
              SafeClearStaging(ARequest.Database, ARequest.TaskID);
              Result.Status := TScanCompletionStatus.scCancelled;
              Result.SafeForReconcile := False;
              Result.ScannedCount := TotalScanned;
              Result.StagingFlushedBatches := BatchIdx;
              Exit;
            end;

            if (not ChRes.SafeForReconcile) or (not AllScopesSafe) or
               ARequest.ForceUnsafeForReconcile then
            begin
              SafeClearStaging(ARequest.Database, ARequest.TaskID);
              Result.Status := TScanCompletionStatus.scPartial;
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

            Result.ScannedCount := TotalScanned;
            Result.StagingFlushedBatches := BatchIdx;
            Result.AddedCount := EmitPagedEvents(Ctx, SQL_INC_ADDED, 'added', LocalBase,
              ARequest, False, False);
            Result.ModifiedCount := EmitPagedEvents(Ctx, SQL_INC_MODIFIED, 'modified', LocalBase,
              ARequest, True, False);

            if RootScopeIncluded then
              Result.DeletedCount := EmitPagedEvents(Ctx, SQL_INC_DELETED, 'deleted', LocalBase,
                ARequest, False, True)
            else
            begin
              Result.DeletedCount := 0;
              for ScopeDir in Scopes do
                Inc(Result.DeletedCount, EmitScopedDeletedEvents(Ctx, LocalBase, ScopeDir, ARequest));
            end;

            RunImmediateTx(ARequest.Database, Ctx,
              procedure
              var
                SDir, RP, SLo, SHi: string;
              begin
                if Assigned(ARequest.OnBeforeAtomicCommit) then
                  ARequest.OnBeforeAtomicCommit();
                if RootScopeIncluded then
                  UniDbExec(
                    'DELETE FROM file_states WHERE task_id = :task_id AND NOT EXISTS (' +
                    'SELECT 1 FROM file_states_staging s ' +
                    'WHERE s.task_id = file_states.task_id AND s.file_path = file_states.file_path)',
                    TaskParams, Ctx)
                else
                  for SDir in Scopes do
                  begin
                    RP := ExtractRelativePath(IncludeTrailingPathDelimiter(LocalBase),
                      ExcludeTrailingPathDelimiter(SDir));
                    RP := IncludeTrailingPathDelimiter(StringReplace(RP, '/', '\', [rfReplaceAll]));
                    SLo := RP;
                    SHi := Copy(RP, 1, Length(RP) - 1) + ']';
                    UniDbExec(
                      'DELETE FROM file_states WHERE task_id = :task_id ' +
                      '  AND LOWER(file_path) >= LOWER(:scope_lo) AND LOWER(file_path) < LOWER(:scope_hi) ' +
                      '  AND NOT EXISTS (SELECT 1 FROM file_states_staging s ' +
                      '    WHERE s.task_id = file_states.task_id AND s.file_path = file_states.file_path)',
                      BuildScopeRangeParams(ARequest.TaskID, '', 0, SLo, SHi, False), Ctx);
                  end;
                UniDbExec(
                  'INSERT OR REPLACE INTO file_states (task_id, file_path, file_hash, file_size, ' +
                  'modified_time, last_sync_time, sync_status, exists_in_source, exists_in_target, updated_at) ' +
                  'SELECT task_id, file_path, file_hash, file_size, modified_time, last_sync_time, ' +
                  'sync_status, exists_in_source, exists_in_target, CURRENT_TIMESTAMP ' +
                  'FROM file_states_staging WHERE task_id = :task_id',
                  TaskParams, Ctx);
                UniDbExec('DELETE FROM file_states_staging WHERE task_id = :task_id', TaskParams, Ctx);
                SaveCursorInsideTx(ARequest.Database, Ctx, ARequest.TaskID, LocalBase,
                  ChRes.Cursor, RuleDigest);
              end);

            Result.Status := TScanCompletionStatus.scComplete;
            Result.SafeForReconcile := True;
            Exit;
          end;
        end
        else
          UseTier1Baseline := True;
      end;

      // ---- Branch B: Tier-1 StreamScanTree (full snapshot / missing cursor / rule change / resync) ----
      if Assigned(Provider) and (ARequest.FullSnapshot or UseTier1Baseline) then
      begin
        ScanRes := Provider.StreamScanTree(LocalBase, TranslatedGlobs,
          function(const AItems: TArray<TSyncFastScanItem>): Boolean
          var
            Item: TSyncFastScanItem;
            Row: TStagingFileRow;
            HashVal: string;
          begin
            for Item in AItems do
            begin
              if Assigned(ARequest.IsCancelled) and ARequest.IsCancelled() then
              begin
                Cancelled := True;
                Exit(False);
              end;
              if Item.IsDir or IsPathExcluded(ARequest, Item.AbsPath) then
                Continue;

              HashVal := '';
              if ARequest.UseHashComparison then
              begin
                try
                  HashVal := TFileHasher.ComputeSHA256(Item.AbsPath, ARequest.HashOption);
                except
                  HashVal := '';
                end;
              end;

              Row.FilePath := Item.RelativePath;
              Row.FileHash := HashVal;
              Row.FileSize := Item.FileSize;
              Row.ModifiedTime := Item.ModifiedTime;
              Row.ModifiedTimeStr := FormatDateTime(DATETIME_SQL_FMT, Item.ModifiedTime);
              Row.ModifiedUnix := DateTimeToUnix(Item.ModifiedTime, False);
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
            end;
            Result := True;
          end, RuleDigest);

        if Cancelled then
        begin
          SafeClearStaging(ARequest.Database, ARequest.TaskID);
          Result.Status := TScanCompletionStatus.scCancelled;
          Result.SafeForReconcile := False;
          Result.ScannedCount := TotalScanned;
          Result.StagingFlushedBatches := BatchIdx;
          Exit;
        end;

        if ScanRes.FailClosed then
          raise Exception.CreateFmt('High-perf index fail-closed [%s]: %s',
            [FsErrorReasonToStr(ScanRes.ErrorReason), ScanRes.ErrorMessage]);

        if ScanRes.FallbackToTier0 then
        begin
          SafeClearStaging(ARequest.Database, ARequest.TaskID);
          ClearIndexCursor(ARequest.Database, ARequest.TaskID);
          Batch.Clear;
          BatchIdx := 0;
          TotalScanned := 0;
          Provider := nil;
        end
        else
        begin
          Result.UsedHighPerfTier1 := True;
          UsedTier1Flag := True;
          CatchUpSafe := True;
          if ScanRes.SafeForReconcile and (not ScanRes.ResyncRequired) and
             (Length(ScanRes.CatchUpScopes) > 0) then
          begin
            Scopes := NormalizeAndPruneScopes(LocalBase, ScanRes.CatchUpScopes);
            Result.ReconciledScopeCount := Length(Scopes);
            for I := 0 to High(Scopes) do
            begin
              if not StageSubtreeWithFastScanner(ARequest, Ctx, LocalBase, Scopes[I],
                   NowStr, FlushSize, Batch, BatchIdx, TotalScanned, Cancelled) then
                CatchUpSafe := False;
              if Cancelled then
                Break;
            end;
            if Cancelled then
            begin
              SafeClearStaging(ARequest.Database, ARequest.TaskID);
              Result.Status := TScanCompletionStatus.scCancelled;
              Result.SafeForReconcile := False;
              Exit;
            end;
          end;

          if (not ScanRes.Ok) or (not ScanRes.SafeForReconcile) or
             ScanRes.ResyncRequired or (not CatchUpSafe) or
             ARequest.ForceUnsafeForReconcile then
          begin
            SafeClearStaging(ARequest.Database, ARequest.TaskID);
            Result.Status := TScanCompletionStatus.scPartial;
            Result.SafeForReconcile := False;
            Result.TriggeredResync := Result.TriggeredResync or ScanRes.ResyncRequired;
            Result.ScannedCount := TotalScanned;
            Result.StagingFlushedBatches := BatchIdx;
            Logger.LogWarning('BaselineReconciler',
              'Tier-1 scan incomplete/unsafe (fail-closed deletion guard); baseline preserved');
            Exit;
          end;

          CursorToSave := ScanRes.Cursor;
        end;
      end;

      // ---- Branch C: Tier-0 hardened TFileScanner staging fallback ----
      if not Result.UsedHighPerfTier1 then
      begin
        ExecuteTier0StagingScan(ARequest, Ctx, LocalBase, TaskParams, NowStr,
          FlushSize, Batch, TotalScanned, BatchIdx, Cancelled);

        if Cancelled then
        begin
          SafeClearStaging(ARequest.Database, ARequest.TaskID);
          Result.Status := TScanCompletionStatus.scCancelled;
          Result.SafeForReconcile := False;
          Result.ScannedCount := TotalScanned;
          Result.StagingFlushedBatches := BatchIdx;
          Exit;
        end;

        if ARequest.ForceUnsafeForReconcile then
        begin
          SafeClearStaging(ARequest.Database, ARequest.TaskID);
          Result.Status := TScanCompletionStatus.scPartial;
          Result.SafeForReconcile := False;
          Result.ScannedCount := TotalScanned;
          Result.StagingFlushedBatches := BatchIdx;
          Exit;
        end;
      end;

      if Batch.Count > 0 then
      begin
        Inc(BatchIdx);
        FlushStagingBatch(ARequest.Database, Ctx, ARequest.TaskID, Batch,
          BatchIdx, ARequest.OnBeforeStagingFlush);
        Batch.Clear;
      end;

      Result.Status := TScanCompletionStatus.scComplete;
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
            if UsedTier1Flag then
              SaveCursorInsideTx(ARequest.Database, Ctx, ARequest.TaskID, LocalBase,
                CursorToSave, RuleDigest);
          end);
      end
      else
      begin
        Result.AddedCount := EmitPagedEvents(Ctx, SQL_INC_ADDED, 'added', LocalBase,
          ARequest, False, False);
        Result.ModifiedCount := EmitPagedEvents(Ctx, SQL_INC_MODIFIED, 'modified', LocalBase,
          ARequest, True, False);
        if Result.SafeForReconcile and (Result.Status = TScanCompletionStatus.scComplete) then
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
            if UsedTier1Flag then
              SaveCursorInsideTx(ARequest.Database, Ctx, ARequest.TaskID, LocalBase,
                CursorToSave, RuleDigest);
          end);
      end;
    except
      on E: Exception do
      begin
        SafeClearStaging(ARequest.Database, ARequest.TaskID);
        Result.Status := TScanCompletionStatus.scFailed;
        Result.SafeForReconcile := False;
        Result.ErrorMessage := E.Message;
        Logger.LogError('BaselineReconciler', 'Reconcile failed (fail-closed): ' + E.Message);
        raise;
      end;
    end;
  finally
    Batch.Free;
  end;
end;

end.
