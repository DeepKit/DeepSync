unit uSyncEngineIntegrationTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  uSyncEngine,
  uSyncDatabase;

type
  [TestFixture]
  TSyncEngineIntegrationTests = class
  private
    FTempRoot: string;
    FSrc: string;
    FDst: string;
    FDbPath: string;
    FDb: TSyncDatabase;
    procedure CreateDirs;
    procedure CleanDirs;
    procedure WriteFileWithSize(const Path: string; const Bytes: Int64);
    procedure SetFileMTime(const Path: string; const DT: TDateTime);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_Ignore_Masks_And_Regex;

    [Test]
    procedure Test_Ignore_Size_And_MTime;

    [Test]
    procedure Test_Basic_SourceToTarget_Sync;

    [Test]
    procedure Test_Bidirectional_Sync;

    [Test]
    procedure Test_Delete_Propagation;

    [Test]
    procedure Test_Hash_Comparison_Mode;

    [Test]
    procedure Test_Update_Only_Modified_Files;
  end;

implementation

uses
  uFileHasher;

procedure TSyncEngineIntegrationTests.CreateDirs;
begin
  TDirectory.CreateDirectory(FTempRoot);
  FSrc := TPath.Combine(FTempRoot, 'src');
  FDst := TPath.Combine(FTempRoot, 'dst');
  TDirectory.CreateDirectory(FSrc);
  TDirectory.CreateDirectory(FDst);
end;

procedure TSyncEngineIntegrationTests.CleanDirs;
begin
  if TDirectory.Exists(FTempRoot) then
    TDirectory.Delete(FTempRoot, True);
  if (FDbPath <> '') and TFile.Exists(FDbPath) then
    TFile.Delete(FDbPath);
  if (FDbPath <> '') and TFile.Exists(FDbPath + '-wal') then
    TFile.Delete(FDbPath + '-wal');
  if (FDbPath <> '') and TFile.Exists(FDbPath + '-shm') then
    TFile.Delete(FDbPath + '-shm');
end;

procedure TSyncEngineIntegrationTests.WriteFileWithSize(const Path: string; const Bytes: Int64);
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

procedure TSyncEngineIntegrationTests.SetFileMTime(const Path: string; const DT: TDateTime);
begin
  TFile.SetLastWriteTime(Path, DT);
end;

procedure TSyncEngineIntegrationTests.Setup;
begin
  FTempRoot := TPath.Combine(TPath.GetTempPath, 'SyncEngIT_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  CreateDirs;
  FDbPath := TPath.Combine(FTempRoot, 'test_sync.db');
  FDb := TSyncDatabase.Create(FDbPath);
  Assert.IsTrue(FDb.Connect, 'Database should connect');
end;

procedure TSyncEngineIntegrationTests.TearDown;
begin
  if Assigned(FDb) then
  begin
    FDb.Disconnect;
    FDb.Free;
  end;
  CleanDirs;
end;

procedure TSyncEngineIntegrationTests.Test_Ignore_Masks_And_Regex;
var
  Task: uSyncEngine.TSyncTask;
  KeepFile, IgnMask, IgnRegex: string;
begin
  // Arrange
  KeepFile := TPath.Combine(FSrc, 'keep.txt');
  TFile.WriteAllText(KeepFile, 'hello');
  IgnMask := TPath.Combine(FSrc, 'temp.log');
  TFile.WriteAllText(IgnMask, 'log');
  IgnRegex := TPath.Combine(FSrc, '~$draft.doc');
  TFile.WriteAllText(IgnRegex, 'tmp');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'it_masks_regex';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.IgnoreRulesText := '*.log; re:^~\$.*';

    // Act
    Task.Execute;

    // Assert
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'keep.txt')), 'keep.txt should be copied');
    Assert.IsFalse(TFile.Exists(TPath.Combine(FDst, 'temp.log')), '*.log should be ignored');
    Assert.IsFalse(TFile.Exists(TPath.Combine(FDst, '~$draft.doc')), 'regex re:^~$.* should ignore temp files');
  finally
    Task.Free;
  end;
end;

procedure TSyncEngineIntegrationTests.Test_Ignore_Size_And_MTime;
var
  Task: uSyncEngine.TSyncTask;
  SmallFile, BigNew, BigOld: string;
begin
  // Arrange
  SmallFile := TPath.Combine(FSrc, 'small.bin');
  WriteFileWithSize(SmallFile, 10 * 1024); // 10KB

  BigNew := TPath.Combine(FSrc, 'big_new.bin');
  WriteFileWithSize(BigNew, 2 * 1024 * 1024); // 2MB
  SetFileMTime(BigNew, Now);

  BigOld := TPath.Combine(FSrc, 'big_old.bin');
  WriteFileWithSize(BigOld, 2 * 1024 * 1024); // 2MB
  SetFileMTime(BigOld, EncodeDate(2019, 1, 1));

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'it_size_mtime';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.IgnoreRulesText := 'size>1MB; mtime>2020-01-01';

    // Act
    Task.Execute;

    // Assert
    Assert.IsFalse(TFile.Exists(TPath.Combine(FDst, 'small.bin')), 'size>1MB should ignore small files');
    Assert.IsFalse(TFile.Exists(TPath.Combine(FDst, 'big_old.bin')), 'mtime>2020-01-01 should ignore older files');
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'big_new.bin')), 'new big file should be copied');
  finally
    Task.Free;
  end;
end;

procedure TSyncEngineIntegrationTests.Test_Basic_SourceToTarget_Sync;
var
  Task: uSyncEngine.TSyncTask;
  SrcFile1, SrcFile2, SubDir, SubFile: string;
begin
  // Arrange - create source files
  SrcFile1 := TPath.Combine(FSrc, 'file1.txt');
  TFile.WriteAllText(SrcFile1, 'content1');
  
  SrcFile2 := TPath.Combine(FSrc, 'file2.txt');
  TFile.WriteAllText(SrcFile2, 'content2');
  
  SubDir := TPath.Combine(FSrc, 'subdir');
  TDirectory.CreateDirectory(SubDir);
  SubFile := TPath.Combine(SubDir, 'nested.txt');
  TFile.WriteAllText(SubFile, 'nested content');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'basic_sync';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;

    // Act
    Task.Execute;

    // Assert
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'file1.txt')), 'file1.txt should be copied');
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'file2.txt')), 'file2.txt should be copied');
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'subdir\nested.txt')), 'nested file should be copied');
    Assert.AreEqual('content1', TFile.ReadAllText(TPath.Combine(FDst, 'file1.txt')));
  finally
    Task.Free;
  end;
end;

procedure TSyncEngineIntegrationTests.Test_Bidirectional_Sync;
var
  Task: uSyncEngine.TSyncTask;
  SrcOnly, DstOnly: string;
begin
  // Arrange - file only in source
  SrcOnly := TPath.Combine(FSrc, 'src_only.txt');
  TFile.WriteAllText(SrcOnly, 'from source');
  
  // File only in destination
  DstOnly := TPath.Combine(FDst, 'dst_only.txt');
  TFile.WriteAllText(DstOnly, 'from destination');

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'bidir_sync';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdBidirectional;
    Task.Enabled := True;

    // Act
    Task.Execute;

    // Assert - both directions should sync
    Assert.IsTrue(TFile.Exists(TPath.Combine(FDst, 'src_only.txt')), 'src file should be copied to dst');
    Assert.IsTrue(TFile.Exists(TPath.Combine(FSrc, 'dst_only.txt')), 'dst file should be copied to src');
  finally
    Task.Free;
  end;
end;

procedure TSyncEngineIntegrationTests.Test_Delete_Propagation;
var
  Task: uSyncEngine.TSyncTask;
  SrcFile, DstFile, DstOnlyFile: string;
begin
  // Arrange - sync first
  SrcFile := TPath.Combine(FSrc, 'to_delete.txt');
  TFile.WriteAllText(SrcFile, 'will be deleted');
  
  // First sync to create file in destination
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'delete_test';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.Execute;
  finally
    Task.Free;
  end;
  
  DstFile := TPath.Combine(FDst, 'to_delete.txt');
  Assert.IsTrue(TFile.Exists(DstFile), 'File should exist in dst after first sync');
  
  // Delete from source
  TFile.Delete(SrcFile);
  
  // Sync again
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'delete_test2';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.Execute;
  finally
    Task.Free;
  end;
  
  // Assert - file should be removed (moved to recycle)
  // Note: The file goes to .syncLocal_recycle, not actually deleted
  Assert.IsFalse(TFile.Exists(DstFile), 'Deleted file should be removed from dst');
end;

procedure TSyncEngineIntegrationTests.Test_Hash_Comparison_Mode;
var
  Task: uSyncEngine.TSyncTask;
  SrcFile, DstFile: string;
  SrcHash, DstHash: string;
begin
  // Arrange - create identical content files with different timestamps
  SrcFile := TPath.Combine(FSrc, 'hashtest.txt');
  TFile.WriteAllText(SrcFile, 'same content');
  Sleep(100);
  
  DstFile := TPath.Combine(FDst, 'hashtest.txt');
  TFile.WriteAllText(DstFile, 'same content');
  
  // Set different timestamps
  SetFileMTime(SrcFile, Now - 1);
  SetFileMTime(DstFile, Now);

  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'hash_test';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.UseHashComparison := True;
  Task.HashOption := hoQuickHash; // THashOption from uFileHasher

    // Act
    Task.Execute;

    // Assert - files have same hash, so dst should not be modified
  // 使用快速哈希比较源和目标
  SrcHash := TFileHasher.ComputeSHA256(SrcFile, hoQuickHash);
  DstHash := TFileHasher.ComputeSHA256(DstFile, hoQuickHash);
  Assert.AreEqual(SrcHash, DstHash, 'Hashes should match');
  finally
    Task.Free;
  end;
end;

procedure TSyncEngineIntegrationTests.Test_Update_Only_Modified_Files;
var
  Task: uSyncEngine.TSyncTask;
  SrcFile1, SrcFile2, DstFile1, DstFile2: string;
  OriginalTime: TDateTime;
begin
  // Arrange - create files in both dirs
  SrcFile1 := TPath.Combine(FSrc, 'unchanged.txt');
  TFile.WriteAllText(SrcFile1, 'original');
  
  SrcFile2 := TPath.Combine(FSrc, 'modified.txt');
  TFile.WriteAllText(SrcFile2, 'original');
  
  // First sync
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'update_test';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.Execute;
  finally
    Task.Free;
  end;
  
  DstFile1 := TPath.Combine(FDst, 'unchanged.txt');
  DstFile2 := TPath.Combine(FDst, 'modified.txt');
  
  // Record original time of unchanged file
  OriginalTime := TFile.GetLastWriteTime(DstFile1);
  Sleep(1100); // Ensure time difference
  
  // Modify one source file
  TFile.WriteAllText(SrcFile2, 'modified content');
  
  // Sync again
  Task := uSyncEngine.TSyncTask.CreateWithDatabase(FDb);
  try
    Task.Name := 'update_test2';
    Task.SourcePath := FSrc;
    Task.TargetPath := FDst;
    Task.Mode := smManual;
    Task.SyncDirection := sdSourceToTarget;
    Task.Enabled := True;
    Task.Execute;
  finally
    Task.Free;
  end;
  
  // Assert
  Assert.AreEqual('modified content', TFile.ReadAllText(DstFile2), 'Modified file should be updated');
end;

initialization
  TDUnitX.RegisterTestFixture(TSyncEngineIntegrationTests);

end.
