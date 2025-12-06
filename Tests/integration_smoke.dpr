program integration_smoke;
{$APPTYPE CONSOLE}
uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  uSyncEngine in '..\uSyncEngine.pas',
  uSyncDatabase in '..\uSyncDatabase.pas',
  uFileHasher in '..\uFileHasher.pas';

procedure WriteFileWithSize(const Path: string; const Bytes: Int64);
var
  FS: TFileStream;
  Buf: TBytes;
  Remaining: Int64;
  Chunk: Integer;
begin
  FS := TFileStream.Create(Path, fmCreate);
  try
    SetLength(Buf, 64 * 1024);
    FillChar(Buf[0], Length(Buf), 0);
    Remaining := Bytes;
    while Remaining > 0 do
    begin
      if Remaining < Length(Buf) then
        Chunk := Remaining
      else
        Chunk := Length(Buf);
      FS.WriteBuffer(Buf[0], Chunk);
      Dec(Remaining, Chunk);
    end;
  finally
    FS.Free;
  end;
end;

procedure RunOrFail(const Cond: Boolean; const Msg: string);
begin
  if not Cond then
  begin
    Writeln('FAIL: ' + Msg);
    Halt(1);
  end;
end;

procedure TestMasksAndRegex(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  KeepFile, IgnMask, IgnRegex: string;
begin
  Writeln('Running: TestMasksAndRegex');
  KeepFile := TPath.Combine(Src, 'keep.txt');
  TFile.WriteAllText(KeepFile, 'hello');
  IgnMask := TPath.Combine(Src, 'temp.log');
  TFile.WriteAllText(IgnMask, 'log');
  IgnRegex := TPath.Combine(Src, '~$draft.doc');
  TFile.WriteAllText(IgnRegex, 'tmp');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_masks_regex';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.IgnoreRulesText := '*.log; re:^~\$.*';
    Task.Execute;
    RunOrFail(TFile.Exists(TPath.Combine(Dst, 'keep.txt')), 'keep.txt should be copied');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'temp.log')), '*.log should be ignored');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, '~$draft.doc')), 'regex re:^~$.* should ignore temp files');
  finally
    Task.Free;
  end;
  Writeln('OK: TestMasksAndRegex');
end;

procedure TestSizeAndMTime(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  SmallFile, BigNew, BigOld: string;
begin
  Writeln('Running: TestSizeAndMTime');
  SmallFile := TPath.Combine(Src, 'small.bin');
  WriteFileWithSize(SmallFile, 10 * 1024); // 10KB
  BigNew := TPath.Combine(Src, 'big_new.bin');
  WriteFileWithSize(BigNew, 2 * 1024 * 1024); // 2MB
  TFile.SetLastWriteTime(BigNew, Now);
  BigOld := TPath.Combine(Src, 'big_old.bin');
  WriteFileWithSize(BigOld, 2 * 1024 * 1024); // 2MB
  TFile.SetLastWriteTime(BigOld, EncodeDate(2019, 1, 1));

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_size_mtime';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.IgnoreRulesText := 'size>1MB; mtime>2020-01-01';
    Task.Execute;
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'small.bin')), 'size>1MB should ignore small files');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'big_old.bin')), 'mtime>2020-01-01 should ignore older files');
    RunOrFail(TFile.Exists(TPath.Combine(Dst, 'big_new.bin')), 'new big file should be copied');
  finally
    Task.Free;
  end;
  Writeln('OK: TestSizeAndMTime');
end;

procedure TestDeletePropagation(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  OrphanInDst, RecycleDir: string;
begin
  Writeln('Running: TestDeletePropagation');
  // Create a file only in destination
  OrphanInDst := TPath.Combine(Dst, 'orphan.txt');
  TFile.WriteAllText(OrphanInDst, 'to be recycled');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_delete_propagation';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.IgnoreRulesText := '';
    Task.Execute;
    // After execution, orphan should be moved into recycle directory under Dst
    RunOrFail(not TFile.Exists(OrphanInDst), 'orphan should be moved out of original location');
    RecycleDir := TPath.Combine(Dst, '.syncLocal_recycle');
    RunOrFail(TDirectory.Exists(RecycleDir), 'recycle directory should exist');
  finally
    Task.Free;
  end;
  Writeln('OK: TestDeletePropagation');
end;

procedure TestHashComparison(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  SrcFile, DstFile: string;
  FS: TFileStream;
  B: Byte;
begin
  Writeln('Running: TestHashComparison');
  SrcFile := TPath.Combine(Src, 'same.bin');
  DstFile := TPath.Combine(Dst, 'same.bin');
  // Source: 1MB of zeros
  WriteFileWithSize(SrcFile, 1024 * 1024);
  TFile.SetLastWriteTime(SrcFile, Now);
  // Destination: 1MB of ones
  FS := TFileStream.Create(DstFile, fmCreate);
  try
    B := $FF;
    for var I := 1 to 1024 * 1024 do
      FS.WriteBuffer(B, 1);
  finally
    FS.Free;
  end;
  TFile.SetLastWriteTime(DstFile, Now - 1);

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_hash_compare';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.UseHashComparison := True;
    Task.HashOption := uFileHasher.hoSampleHash;
    Task.Execute;
    // Verify destination content changed (first byte should now be 0)
    FS := TFileStream.Create(DstFile, fmOpenRead or fmShareDenyWrite);
    try
      FS.ReadBuffer(B, 1);
    finally
      FS.Free;
    end;
    RunOrFail(B = $00, 'dst file should be overwritten to zeros by hash-compare logic');
  finally
    Task.Free;
  end;
  Writeln('OK: TestHashComparison');
end;

procedure TestDatabaseCRUD(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  R: uSyncDatabase.TSyncTask;
  ID: Integer;
  Got: uSyncDatabase.TSyncTask;
  AllTasks: TArray<uSyncDatabase.TSyncTask>;
begin
  R.TaskID := 0;
  R.Name := 'db_crud';
  R.SourcePath := Src;
  R.TargetPath := Dst;
  R.SyncMode := smManual;
  R.SyncDirection := sdSourceToTarget;
  R.ConflictStrategy := csSourcePriority;
  R.IsEnabled := True;
  R.FilterRules := '';
  R.PresetID := 0;
  R.FileType := fcCustom;
  R.UseHashComparison := True;
  R.HashOption := 2;
  ID := Db.CreateSyncTask(R);
  RunOrFail(ID > 0, 'CreateSyncTask failed');
  Got := Db.GetSyncTask(ID);
  RunOrFail(Got.TaskID = ID, 'GetSyncTask failed');
  RunOrFail(Got.UseHashComparison = True, 'UseHashComparison mismatch');
  RunOrFail(Got.HashOption = 2, 'HashOption mismatch');
  Got.Name := 'db_crud_updated';
  RunOrFail(Db.UpdateSyncTask(Got), 'UpdateSyncTask failed');
  Got := Db.GetSyncTask(ID);
  RunOrFail(Got.Name = 'db_crud_updated', 'Updated name mismatch');
  AllTasks := Db.GetAllSyncTasks;
  RunOrFail(Length(AllTasks) >= 1, 'GetAllSyncTasks empty');
  RunOrFail(Db.DeleteSyncTask(ID), 'DeleteSyncTask failed');
  Got := Db.GetSyncTask(ID);
  RunOrFail(Got.TaskID = -1, 'Task not deleted');
  Writeln('OK: TestDatabaseCRUD');
end;

procedure TestBidirectional(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  SrcOnly, DstOnly: string;
begin
  Writeln('Running: TestBidirectional');
  SrcOnly := TPath.Combine(Src, 'src_only.txt');
  TFile.WriteAllText(SrcOnly, 's');
  DstOnly := TPath.Combine(Dst, 'dst_only.txt');
  TFile.WriteAllText(DstOnly, 'd');
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_bidir';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdBidirectional;
    Task.Enabled := True;
    Task.IgnoreRulesText := '';
    Task.Execute;
    RunOrFail(TFile.Exists(TPath.Combine(Dst, 'src_only.txt')), 'src_only should sync to dst');
    RunOrFail(TFile.Exists(TPath.Combine(Src, 'dst_only.txt')), 'dst_only should sync to src');
  finally
    Task.Free;
  end;
  Writeln('OK: TestBidirectional');
end;

procedure TestTargetToSource(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  OnlyInDst, OnlyInSrc: string;
begin
  Writeln('Running: TestTargetToSource');
  // Arrange: 一个只在目标的文件，一个只在源的文件
  OnlyInDst := TPath.Combine(Dst, 't2s_dst_only.txt');
  if TFile.Exists(OnlyInDst) then TFile.Delete(OnlyInDst);
  TFile.WriteAllText(OnlyInDst, 'from dst');
  OnlyInSrc := TPath.Combine(Src, 't2s_src_only.txt');
  if TFile.Exists(OnlyInSrc) then TFile.Delete(OnlyInSrc);
  TFile.WriteAllText(OnlyInSrc, 'from src');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_target_to_source';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdTargetToSource;
    Task.Enabled := True;
    Task.Execute;
    // 断言：目标的文件应同步到源；源独有文件不应被拷到目标
    RunOrFail(TFile.Exists(TPath.Combine(Src, 't2s_dst_only.txt')), 't2s_dst_only should sync to src');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 't2s_src_only.txt')), 't2s_src_only should NOT sync to dst in target->source');
  finally
    Task.Free;
  end;
  Writeln('OK: TestTargetToSource');
end;

procedure TestIgnoreComplex(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  SmallFile, OldFile, KeepFile: string;
begin
  Writeln('Running: TestIgnoreComplex');
  // *.tmp 掩码
  TFile.WriteAllText(TPath.Combine(Src, 'a2.tmp'), 'tmp');
  // 正则忽略 .bak 结尾
  TFile.WriteAllText(TPath.Combine(Src, 'b2.bak'), 'bak');
  // 体积小于 5KB
  SmallFile := TPath.Combine(Src, 'small2.bin');
  WriteFileWithSize(SmallFile, 1024);
  // 修改时间早于 2010-01-01
  OldFile := TPath.Combine(Src, 'old2.txt');
  TFile.WriteAllText(OldFile, 'old');
  TFile.SetLastWriteTime(OldFile, EncodeDate(2009, 12, 31));
  // 应该被复制的文件
  KeepFile := TPath.Combine(Src, 'keep2.dat');
  WriteFileWithSize(KeepFile, 64 * 1024);

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_ignore_complex';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    // 多分隔符混合：换行、逗号、分号；包含正则与高级过滤
    Task.IgnoreRulesText := 're:\.bak$' + sLineBreak + '*.tmp, size>5KB; mtime>2010-01-01';
    Task.Execute;
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'a2.tmp')), '*.tmp should be ignored');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'b2.bak')), 'regex \.bak$ should be ignored');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'small2.bin')), 'size<5KB should be ignored');
    RunOrFail(not TFile.Exists(TPath.Combine(Dst, 'old2.txt')), 'mtime<2010-01-01 should be ignored');
    RunOrFail(TFile.Exists(TPath.Combine(Dst, 'keep2.dat')), 'keep.dat should be copied');
  finally
    Task.Free;
  end;
  Writeln('OK: TestIgnoreComplex');
end;

procedure WritePattern(const Path: string; const Val: Byte; const Bytes: Int64);
var
  FS: TFileStream;
  Buf: TBytes;
  Remaining: Int64;
  Chunk: Integer;
begin
  FS := TFileStream.Create(Path, fmCreate);
  try
    SetLength(Buf, 64 * 1024);
    FillChar(Buf[0], Length(Buf), Val);
    Remaining := Bytes;
    while Remaining > 0 do
    begin
      if Remaining < Length(Buf) then
        Chunk := Remaining
      else
        Chunk := Length(Buf);
      FS.WriteBuffer(Buf[0], Chunk);
      Dec(Remaining, Chunk);
    end;
  finally
    FS.Free;
  end;
end;

procedure TestConflict_SourcePriority(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  P: string;
  B: Byte;
  FS: TFileStream;
begin
  Writeln('Running: TestConflict_SourcePriority');
  P := 'conflict_sp.bin';
  WritePattern(TPath.Combine(Src, P), $00, 256 * 1024);
  WritePattern(TPath.Combine(Dst, P), $FF, 256 * 1024);
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_conflict_sp';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdBidirectional;
    Task.Enabled := True;
    Task.UseHashComparison := True;
    Task.ConflictStrategy := csSourcePriority;
    Task.Execute;
    FS := TFileStream.Create(TPath.Combine(Dst, P), fmOpenRead or fmShareDenyWrite);
    try
      FS.ReadBuffer(B, 1);
    finally
      FS.Free;
    end;
    RunOrFail(B = $00, 'dst should follow source under csSourcePriority');
  finally
    Task.Free;
  end;
  Writeln('OK: TestConflict_SourcePriority');
end;

procedure TestConflict_TargetPriority(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  P: string;
  B: Byte;
  FS: TFileStream;
begin
  Writeln('Running: TestConflict_TargetPriority');
  P := 'conflict_tp.bin';
  WritePattern(TPath.Combine(Src, P), $00, 256 * 1024);
  WritePattern(TPath.Combine(Dst, P), $FF, 256 * 1024);
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_conflict_tp';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdBidirectional;
    Task.Enabled := True;
    Task.UseHashComparison := True;
    Task.ConflictStrategy := csTargetPriority;
    Task.Execute;
    FS := TFileStream.Create(TPath.Combine(Src, P), fmOpenRead or fmShareDenyWrite);
    try
      FS.ReadBuffer(B, 1);
    finally
      FS.Free;
    end;
    RunOrFail(B = $FF, 'src should follow target under csTargetPriority');
  finally
    Task.Free;
  end;
  Writeln('OK: TestConflict_TargetPriority');
end;

procedure TestConflict_NewerPriority(const Src, Dst: string; Db: uSyncDatabase.TSyncDatabase);
var
  Task: uSyncEngine.TSyncTask;
  P: string;
  B: Byte;
  FS: TFileStream;
begin
  Writeln('Running: TestConflict_NewerPriority');
  P := 'conflict_np.bin';
  WritePattern(TPath.Combine(Src, P), $00, 128 * 1024);
  WritePattern(TPath.Combine(Dst, P), $FF, 128 * 1024);
  TFile.SetLastWriteTime(TPath.Combine(Src, P), Now - 1);
  TFile.SetLastWriteTime(TPath.Combine(Dst, P), Now);
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(Db);
  try
    Task.Name := 'it_conflict_np';
    Task.SourcePath := Src;
    Task.TargetPath := Dst;
    Task.Mode := smManual;
    Task.SyncDirection := sdBidirectional;
    Task.Enabled := True;
    Task.UseHashComparison := True;
    Task.ConflictStrategy := csNewerPriority;
    Task.Execute;
    FS := TFileStream.Create(TPath.Combine(Src, P), fmOpenRead or fmShareDenyWrite);
    try
      FS.ReadBuffer(B, 1);
    finally
      FS.Free;
    end;
    RunOrFail(B = $FF, 'src should follow newer (target) under csNewerPriority');
    WritePattern(TPath.Combine(Src, P), $00, 128 * 1024);
    TFile.SetLastWriteTime(TPath.Combine(Src, P), Now);
    TFile.SetLastWriteTime(TPath.Combine(Dst, P), Now - 1);
    Task.Execute;
    FS := TFileStream.Create(TPath.Combine(Dst, P), fmOpenRead or fmShareDenyWrite);
    try
      FS.ReadBuffer(B, 1);
    finally
      FS.Free;
    end;
    RunOrFail(B = $00, 'dst should follow newer (source) under csNewerPriority');
  finally
    Task.Free;
  end;
  Writeln('OK: TestConflict_NewerPriority');
end;

var
  TempRoot, Src, Dst, DbPath: string;
  Db: uSyncDatabase.TSyncDatabase;
begin
  try
    TempRoot := TPath.Combine(TPath.GetTempPath, 'SyncEngSmoke_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
    TDirectory.CreateDirectory(TempRoot);
    Src := TPath.Combine(TempRoot, 'src');
    Dst := TPath.Combine(TempRoot, 'dst');
    TDirectory.CreateDirectory(Src);
    TDirectory.CreateDirectory(Dst);
    DbPath := TPath.Combine(TempRoot, 'test_sync.db');
    Db := uSyncDatabase.TSyncDatabase.Create(DbPath);
    try
      RunOrFail(Db.Connect, 'Database should connect');
      TestMasksAndRegex(Src, Dst, Db);
      TestSizeAndMTime(Src, Dst, Db);
      TestDeletePropagation(Src, Dst, Db);
      TestHashComparison(Src, Dst, Db);
      TestDatabaseCRUD(Src, Dst, Db);
      TestBidirectional(Src, Dst, Db);
      TestTargetToSource(Src, Dst, Db);
      TestIgnoreComplex(Src, Dst, Db);
      TestConflict_SourcePriority(Src, Dst, Db);
      TestConflict_TargetPriority(Src, Dst, Db);
      TestConflict_NewerPriority(Src, Dst, Db);
      Writeln('ALL OK');
    finally
      Db.Disconnect;
      Db.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln('Unhandled exception: ' + E.ClassName + ': ' + E.Message);
      Halt(2);
    end;
  end;
end.
