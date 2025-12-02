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
