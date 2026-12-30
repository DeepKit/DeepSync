unit TestWanBidirectionalAndScheduler;

{*******************************************************************************
  TestWanBidirectionalAndScheduler - Integration Tests for Pure-RTL WAN v3.1
  Bidirectional Pull/Push Sync Engine & Persistent LAN/WAN Track Scheduler.
  Zero Ignore, IF-directive, or Skip test suppression.

  Gate 0:
  1. 复用检查：现有最近邻是 Tests/TestWanSyncTrack.pas。
  2. 不复用理由：TestWanSyncTrack.pas 已达 919 行且覆盖配对/DBV3/中转/UI 对话框；本文件专注双向 pull/push（含重命名/删除/冲突收敛/断点续传）、热文件自动重试与持久化 DPAPI 调度器，独立测试单元便于无头 CLI 回归与 Coordinator 并行登记。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 Tests（Tests/TestWanBidirectionalAndScheduler.pas）。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWanBidirectionalAndSchedulerTests = class
  private
    FWorkDir: string;
    function CaseDir(const AName: string): string;
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;

    [Test]
    procedure TestBidirectionalWanRoundTripRenameDeleteConflictAndResume;
    [Test]
    procedure TestHotFileCoolOffDeferralAndAutoConvergence;
    [Test]
    procedure TestSchedulerPersistenceDpapiDualTrackGuardAndShutdown;
    [Test]
    procedure TestH5FixesDialogRefreshCloudSecretsAndHotLocal;
    [Test]
    procedure TestPullRejectsTraversalShaAndOverflowChunkHeader;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.DateUtils,
  Winapi.Windows,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes,
  DeepBase.Sync.WanCodec,
  DeepBase.Sync.WanManifest,
  DeepBase.Sync.WanTransport,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Net.DualStackTcp,
  uNativeLanSyncTrack,
  uWanIdentityVault,
  uWanSyncCoordinator,
  uWanBidirectionalSync,
  uNativeTrackScheduler,
  System.JSON,
  uCloudStorageInterface,
  uTaskContracts,
  uAgentHostCodecs,
  uNativeSyncTasksDialog;

type
  TBidirBasicFileInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;

function BidirGetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';
function BidirSetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'SetFileInformationByHandle';

procedure AgeFileBackSeconds(const APath: string; ASeconds: Integer);
var
  LH: THandle;
  LInfo: TBidirBasicFileInfo;
  LDelta: Int64;
begin
  LH := CreateFileW(PChar(APath), FILE_READ_ATTRIBUTES or FILE_WRITE_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Assert.AreNotEqual(INVALID_HANDLE_VALUE, LH, 'open attrs: ' + APath);
  try
    FillChar(LInfo, SizeOf(LInfo), 0);
    Assert.IsTrue(BidirGetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'get basic info');
    LDelta := Int64(ASeconds) * 10000000;
    Dec(LInfo.CreationTime, LDelta);
    Dec(LInfo.LastWriteTime, LDelta);
    Dec(LInfo.ChangeTime, LDelta);
    Assert.IsTrue(BidirSetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'set basic info');
  finally
    CloseHandle(LH);
  end;
end;

procedure AgeAllFilesInDir(const ADir: string; ASeconds: Integer);
var
  LFile: string;
begin
  for LFile in TDirectory.GetFiles(ADir, '*', TSearchOption.soAllDirectories) do
    if not LowerCase(TPath.GetFileName(LFile)).StartsWith('.dbsync.') then
      AgeFileBackSeconds(LFile, ASeconds);
end;

procedure PairTwoCoordinators(AHostCoord, AJoinCoord: TDsWanCoordinator;
  const AJoinFolder: string; out AHostPeerId, AJoinPeerId: string);
var
  LUri, LErr, LMsg: string;
begin
  Assert.IsTrue(AHostCoord.StartHostedDswan3Offer(nil,
    function(ASas: string): Boolean begin Result := True; end,
    LUri, LErr), LErr);
  Assert.IsTrue(AJoinCoord.PairWithDswan3Uri(AJoinFolder, LUri,
    function(ASas: string): Boolean begin Result := True; end,
    AHostPeerId, LMsg), LMsg);
  Assert.IsTrue(AHostCoord.WaitHostedPairingDone(5000), 'host pair done');
  AJoinPeerId := AHostCoord.LastHostedPeerIdHex;
  Assert.IsNotEmpty(AHostPeerId);
  Assert.IsNotEmpty(AJoinPeerId);
end;

function RunBidirRound(AHostCoord, AJoinCoord: TDsWanCoordinator;
  const AHostFolder, AJoinFolder, AHostPeerId, AJoinPeerId: string;
  out AReport: TDsWanBidirSyncReport; out AJoinMsg: string;
  const AOnAfterPullChunk: TProc<string, Integer> = nil): Boolean;
var
  LPort: Word;
  LErr: string;
  LCands: TArray<TDbWanCandidate>;
  LJoinThread: TThread;
  LJoinOk: Boolean;
  LMsg: string;
  LRep: TDsWanBidirSyncReport;
  LExcMsg: string;
begin
  Assert.IsTrue(AHostCoord.StartHostedBidirectionalSyncOnce(
    AHostFolder, AJoinPeerId, LPort, LErr), LErr);
  SetLength(LCands, 1);
  LCands[0] := Default(TDbWanCandidate);
  LCands[0].Host := '127.0.0.1';
  LCands[0].Port := LPort;
  LJoinOk := False;
  LMsg := '';
  LExcMsg := '';
  LRep := Default(TDsWanBidirSyncReport);
  LJoinThread := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        LJoinOk := AJoinCoord.SyncFolderBidirectionalWithPinnedPeer(
          AJoinFolder, AHostPeerId, LCands, LRep, LMsg, 0,
          DB_WAN_HOT_FILE_COOLOFF_MS, AOnAfterPullChunk);
      except
        on E: Exception do
          LExcMsg := E.ClassName + ': ' + E.Message;
      end;
    end);
  LJoinThread.FreeOnTerminate := False;
  LJoinThread.Start;
  LJoinThread.WaitFor;
  FreeAndNil(LJoinThread);
  Assert.IsTrue(AHostCoord.WaitHostedPairingDone(8000), 'host bidir done');
  AReport := LRep;
  AJoinMsg := LMsg;
  if LExcMsg <> '' then
    raise Exception.Create(LExcMsg);
  Result := LJoinOk;
end;

function FindConflictCopyFiles(const ADir, AStemPrefix: string): TArray<string>;
var
  LFile, LName: string;
  LOut: TArray<string>;
begin
  SetLength(LOut, 0);
  for LFile in TDirectory.GetFiles(ADir, '*', TSearchOption.soTopDirectoryOnly) do
  begin
    LName := LowerCase(TPath.GetFileName(LFile));
    if LName.StartsWith(LowerCase(AStemPrefix) + '.conflict-') then
    begin
      SetLength(LOut, Length(LOut) + 1);
      LOut[High(LOut)] := LFile;
    end;
  end;
  Result := LOut;
end;

{ TWanBidirectionalAndSchedulerTests }

procedure TWanBidirectionalAndSchedulerTests.SetupFixture;
begin
  FWorkDir := TPath.Combine(ExtractFileDir(ParamStr(0)), 'work\wan-bidir-sched-tests');
  if TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
  TDirectory.CreateDirectory(FWorkDir);
end;

procedure TWanBidirectionalAndSchedulerTests.TearDownFixture;
begin
  if (FWorkDir <> '') and TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
end;

function TWanBidirectionalAndSchedulerTests.CaseDir(const AName: string): string;
begin
  Result := TPath.Combine(FWorkDir, AName);
  if TDirectory.Exists(Result) then
    TDirectory.Delete(Result, True);
  TDirectory.CreateDirectory(Result);
end;

procedure TWanBidirectionalAndSchedulerTests.TestBidirectionalWanRoundTripRenameDeleteConflictAndResume;
var
  LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId, LMsg: string;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LBigData, LGotBig: TBytes;
  LRep: TDsWanBidirSyncReport;
  LSimDropped, LDroppedOnce: Boolean;
  LHostConflicts, LJoinConflicts: TArray<string>;
  LTexts: string;
  I: Integer;
begin
  LHostFolder := CaseDir('bidir_host');
  LJoinFolder := CaseDir('bidir_join');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('bidir_hv'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('bidir_jv'));
  try
    PairTwoCoordinators(LHostCoord, LJoinCoord, LJoinFolder, LHostPeerId, LJoinPeerId);

    // Seed initial bidirectional files including a 2.5 MiB multi-chunk file for resume test.
    SetLength(LBigData, 2621440);
    for I := 0 to High(LBigData) do
      LBigData[I] := Byte((I * 31 + 17) and $FF);

    TFile.WriteAllText(TPath.Combine(LHostFolder, 'from_host.txt'), 'hello-from-host', TEncoding.UTF8);
    TFile.WriteAllBytes(TPath.Combine(LHostFolder, 'big_resume.bin'), LBigData);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'from_join.txt'), 'hello-from-join', TEncoding.UTF8);

    TFile.WriteAllText(TPath.Combine(LHostFolder, 'shared.txt'), 'shared-v0', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'shared.txt'), 'shared-v0', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'del_by_host.txt'), 'delete-me-host', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'del_by_host.txt'), 'delete-me-host', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'del_by_join.txt'), 'delete-me-join', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'del_by_join.txt'), 'delete-me-join', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'ren_by_host.txt'), 'rename-host-payload-12345', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'ren_by_host.txt'), 'rename-host-payload-12345', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'ren_by_join.txt'), 'rename-join-payload-67890', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'ren_by_join.txt'), 'rename-join-payload-67890', TEncoding.UTF8);

    AgeAllFilesInDir(LHostFolder, 20);
    AgeAllFilesInDir(LJoinFolder, 20);

    // Round 1a: simulate abrupt disconnect immediately after chunk 0 of big_resume.bin is checkpointed.
    LDroppedOnce := False;
    LSimDropped := False;
    try
      RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId,
        LRep, LMsg,
        procedure(ARelPath: string; AChunkIndex: Integer)
        begin
          if (not LDroppedOnce) and SameText(ARelPath, 'big_resume.bin') and (AChunkIndex = 0) then
          begin
            LDroppedOnce := True;
            raise Exception.Create('SIMULATED_MID_FILE_DROP');
          end;
        end);
    except
      on E: Exception do
        LSimDropped := Pos('SIMULATED_MID_FILE_DROP', E.Message) > 0;
    end;
    Assert.IsTrue(LSimDropped, 'Simulated disconnect must trigger after chunk 0');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LJoinFolder, DB_WAN_CKPT_V3_FILENAME)),
      'Checkpoint v3 file must exist after mid-file drop');

    // Round 1b: reconnect and verify chunk resume skips chunk 0 without re-transferring it.
    Assert.IsTrue(RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder,
      LHostPeerId, LJoinPeerId, LRep, LMsg), LMsg);
    Assert.IsTrue(LRep.ChunksResumed >= 1, 'Expected at least 1 resumed chunk, got ' + IntToStr(LRep.ChunksResumed));
    Assert.IsTrue(TFile.Exists(TPath.Combine(LJoinFolder, 'from_host.txt')), 'from_host pulled');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'from_join.txt')), 'from_join pushed');
    LGotBig := TFile.ReadAllBytes(TPath.Combine(LJoinFolder, 'big_resume.bin'));
    Assert.AreEqual(Integer(Length(LBigData)), Integer(Length(LGotBig)), 'big_resume size');
    Assert.IsTrue(ConstantTimeEqualPtr(@LBigData[0], @LGotBig[0], Length(LBigData)), 'big_resume bytes');

    // Round 2: simultaneous remote update, delete, rename, local delete, local rename, and dual conflict.
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'from_join.txt'), 'updated-on-host', TEncoding.UTF8);
    TFile.Delete(TPath.Combine(LHostFolder, 'del_by_host.txt'));
    TFile.Move(TPath.Combine(LHostFolder, 'ren_by_host.txt'), TPath.Combine(LHostFolder, 'host_renamed.txt'));
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'shared.txt'), 'shared-edited-by-host', TEncoding.UTF8);

    TFile.Delete(TPath.Combine(LJoinFolder, 'del_by_join.txt'));
    TFile.Move(TPath.Combine(LJoinFolder, 'ren_by_join.txt'), TPath.Combine(LJoinFolder, 'join_renamed.txt'));
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'shared.txt'), 'shared-edited-by-join', TEncoding.UTF8);

    AgeAllFilesInDir(LHostFolder, 20);
    AgeAllFilesInDir(LJoinFolder, 20);

    Assert.IsTrue(RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder,
      LHostPeerId, LJoinPeerId, LRep, LMsg), LMsg);
    Assert.AreEqual('updated-on-host', TFile.ReadAllText(TPath.Combine(LJoinFolder, 'from_join.txt'), TEncoding.UTF8));
    Assert.IsFalse(TFile.Exists(TPath.Combine(LJoinFolder, 'del_by_host.txt')), 'remote delete applied locally');
    Assert.IsFalse(TFile.Exists(TPath.Combine(LHostFolder, 'del_by_join.txt')), 'local delete propagated remotely');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LJoinFolder, 'host_renamed.txt')), 'remote rename applied locally');
    Assert.IsFalse(TFile.Exists(TPath.Combine(LJoinFolder, 'ren_by_host.txt')), 'old remote name removed locally');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'join_renamed.txt')), 'local rename propagated remotely');
    Assert.IsFalse(TFile.Exists(TPath.Combine(LHostFolder, 'ren_by_join.txt')), 'old local name removed remotely');
    Assert.IsTrue(LRep.FilesDeletedLocal >= 1, 'FilesDeletedLocal');
    Assert.IsTrue(LRep.FilesDeletedRemote >= 1, 'FilesDeletedRemote');
    Assert.IsTrue(LRep.FilesRenamedLocal >= 1, 'FilesRenamedLocal');
    Assert.IsTrue(LRep.FilesRenamedRemote >= 1, 'FilesRenamedRemote');
    Assert.IsTrue(LRep.ConflictsKeptBoth >= 1, 'ConflictsKeptBoth');

    LJoinConflicts := FindConflictCopyFiles(LJoinFolder, 'shared');
    LHostConflicts := FindConflictCopyFiles(LHostFolder, 'shared');
    Assert.AreEqual(1, Integer(Length(LJoinConflicts)), 'Joiner must keep exactly 1 conflict copy');
    Assert.AreEqual(1, Integer(Length(LHostConflicts)), 'Host must receive exactly 1 conflict copy');
    Assert.AreEqual(
      TFile.ReadAllText(TPath.Combine(LHostFolder, 'shared.txt'), TEncoding.UTF8),
      TFile.ReadAllText(TPath.Combine(LJoinFolder, 'shared.txt'), TEncoding.UTF8),
      'Primary conflict winner must match on both peers');
    LTexts := TFile.ReadAllText(TPath.Combine(LJoinFolder, 'shared.txt'), TEncoding.UTF8) + '|' +
              TFile.ReadAllText(LJoinConflicts[0], TEncoding.UTF8);
    Assert.IsTrue((Pos('shared-edited-by-host', LTexts) > 0) and
                  (Pos('shared-edited-by-join', LTexts) > 0),
      'Both edits must be preserved across primary + conflict copy');

    // Round 3: idempotency — zero transfers, zero new conflicts!
    Assert.IsTrue(RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder,
      LHostPeerId, LJoinPeerId, LRep, LMsg), LMsg);
    Assert.AreEqual(0, LRep.FilesPulled, 'r3 idempotent FilesPulled');
    Assert.AreEqual(0, LRep.FilesPushed, 'r3 idempotent FilesPushed');
    Assert.AreEqual(0, LRep.FilesDeletedLocal, 'r3 idempotent FilesDeletedLocal');
    Assert.AreEqual(0, LRep.FilesDeletedRemote, 'r3 idempotent FilesDeletedRemote');
    Assert.AreEqual(0, LRep.FilesRenamedLocal, 'r3 idempotent FilesRenamedLocal');
    Assert.AreEqual(0, LRep.FilesRenamedRemote, 'r3 idempotent FilesRenamedRemote');
    Assert.AreEqual(0, LRep.ConflictsKeptBoth, 'r3 idempotent ConflictsKeptBoth');
  finally
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

procedure TWanBidirectionalAndSchedulerTests.TestHotFileCoolOffDeferralAndAutoConvergence;
var
  LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId, LErr: string;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LSched: TDsNativeTrackScheduler;
  LHostPeerRec: TDsWanPinnedPeer;
  LPeerDevId, LPairSid: TBytes16;
  LPinnedPub65: TBytes65;
  LDevB, LPubB, LPidB: TBytes;
  LPairSec, LStoreMac: IDbSecretBuffer;
  LListener: TDbWanKnockListener;
  LPeerArr: TArray<TDbWanKnockPeerEntry>;
  LHostId: TDbP256KeyPair;
  LTask, LSnapshot: TDsNativeSyncTaskDef;
  LTick1Done: TEvent;
  LDeadline: UInt64;
  LSessionsServed: Integer;
begin
  LHostFolder := CaseDir('hot_host');
  LJoinFolder := CaseDir('hot_join');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('hot_hv'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('hot_jv'));
  LTick1Done := TEvent.Create(nil, True, False, '');
  LHostId := LHostCoord.BuildLocalIdentityPair;
  LSessionsServed := 0;
  try
    PairTwoCoordinators(LHostCoord, LJoinCoord, LJoinFolder, LHostPeerId, LJoinPeerId);
    Assert.IsTrue(LHostCoord.Vault.TryFindPeer(LJoinPeerId, LHostPeerRec));
    Assert.IsTrue(TryHexToBytes(LHostPeerRec.PeerDeviceIdHex, LDevB) and (Length(LDevB) = 16));
    Assert.IsTrue(TryHexToBytes(LHostPeerRec.PeerStaticPub65Hex, LPubB) and (Length(LPubB) = 65));
    Move(LDevB[0], LPeerDevId[0], 16);
    Move(LPubB[0], LPinnedPub65[0], 65);
    LPairSid := Default(TBytes16);
    if TryHexToBytes(LHostPeerRec.PairIdHex, LPidB) and (Length(LPidB) = 16) then
      Move(LPidB[0], LPairSid[0], 16);

    // Seed one cooled file + two fresh hot files (one local, one remote).
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'cold_local.txt'), 'cold-content', TEncoding.UTF8);
    AgeFileBackSeconds(TPath.Combine(LJoinFolder, 'cold_local.txt'), 20);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'hot_local.txt'), 'hot-local-content', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'hot_remote.txt'), 'hot-remote-content', TEncoding.UTF8);

    // Multi-session listener on a fixed loopback port so scheduler's automatic hot-retry reconnects itself.
    LStoreMac := LHostCoord.Vault.OpenStoreMacKeyBuffer;
    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
        LStore: TDbWanManifestStore;
      begin
        LSess := TDbWanSession.Create(AStream, False);
        LStore := TDbWanManifestStore.Create(LHostFolder, LStoreMac);
        try
          LSess.PerformHandshake(LHostId, LPairSid, False, True, LPinnedPub65, 15000);
          ServeBidirectionalWanFrames(LSess, LStore, 0, DB_WAN_HOT_FILE_COOLOFF_MS, 30000);
          if TInterlocked.Increment(LSessionsServed) = 1 then
            LTick1Done.SetEvent;
        finally
          LStore.Free;
          LSess.Free;
        end;
      end);
    try
      LPairSec := LHostCoord.Vault.OpenPeerPairSecret(LHostPeerRec);
      try
        SetLength(LPeerArr, 1);
        LPeerArr[0].PeerDeviceId := LPeerDevId;
        LPeerArr[0].PairSecret := LPairSec;
        LListener.RefreshPairedPeerRoutes(LHostCoord.Vault.LocalDeviceId16, LPeerArr,
          DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True), 0);
      finally
        LPairSec.Zeroize;
      end;
      LListener.Start;

      LSched := TDsNativeTrackScheduler.Create(CaseDir('hot_sched'), nil, LJoinCoord, nil);
      try
        LSched.HotRetryDelayMs := 300;
        LSched.WanCoolOffMs := DB_WAN_HOT_FILE_COOLOFF_MS;
        LTask := Default(TDsNativeSyncTaskDef);
        LTask.TaskId := 'wan-hot-task';
        LTask.Name := 'Hot Cooloff Auto Retry';
        LTask.Track := retNativeWanDirect;
        LTask.LocalFolder := LJoinFolder;
        LTask.PeerDeviceIdHex := LHostPeerId;
        SetLength(LTask.Candidates, 1);
        LTask.Candidates[0].Host := '127.0.0.1';
        LTask.Candidates[0].Port := LListener.Port;
        LTask.IntervalSec := 60;
        LTask.Enabled := True;
        Assert.IsTrue(LSched.AddOrUpdateTask(LTask, LErr), LErr);

        LSched.StartScheduler;
        Assert.AreEqual(TWaitResult.wrSignaled, LTick1Done.WaitFor(6000), 'tick 1 served');
        LDeadline := GetTickCount64 + 3000;
        while GetTickCount64 < LDeadline do
        begin
          if LSched.GetTaskById('wan-hot-task', LSnapshot) and (LSnapshot.LastSyncIso <> '') then
            Break;
          Sleep(25);
        end;
        Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'cold_local.txt')), 'cold_local synced tick 1');
        Assert.IsFalse(TFile.Exists(TPath.Combine(LHostFolder, 'hot_local.txt')), 'hot_local deferred tick 1');
        Assert.IsFalse(TFile.Exists(TPath.Combine(LJoinFolder, 'hot_remote.txt')), 'hot_remote deferred tick 1');
        Assert.IsTrue(LSnapshot.LastDeferredHotCount >= 2, 'deferred count >= 2, got ' + IntToStr(LSnapshot.LastDeferredHotCount));

        // Age both hot files past 10s cool-off and wait for scheduler's automatic hot-retry tick.
        AgeFileBackSeconds(TPath.Combine(LJoinFolder, 'hot_local.txt'), 20);
        AgeFileBackSeconds(TPath.Combine(LHostFolder, 'hot_remote.txt'), 20);
        LDeadline := GetTickCount64 + 6000;
        while GetTickCount64 < LDeadline do
        begin
          if LSched.GetTaskById('wan-hot-task', LSnapshot) and
             (LSnapshot.LastDeferredHotCount = 0) and
             TFile.Exists(TPath.Combine(LHostFolder, 'hot_local.txt')) and
             TFile.Exists(TPath.Combine(LJoinFolder, 'hot_remote.txt')) then
            Break;
          Sleep(50);
        end;
        Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'hot_local.txt')), 'hot_local converged on retry tick');
        Assert.IsTrue(TFile.Exists(TPath.Combine(LJoinFolder, 'hot_remote.txt')), 'hot_remote converged on retry tick');
        Assert.AreEqual(0, LSnapshot.LastDeferredHotCount,
          Format('zero hot files left deferred (sessions=%d summary=%s)', [LSessionsServed, LSnapshot.LastSummaryZh]));
        LSched.StopScheduler;
      finally
        LSched.Free;
      end;
    finally
      LListener.Stop;
      LListener.Free;
      LStoreMac.Zeroize;
    end;
  finally
    LHostId.Clear;
    FreeAndNil(LTick1Done);
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

procedure TWanBidirectionalAndSchedulerTests.TestSchedulerPersistenceDpapiDualTrackGuardAndShutdown;
const
  LAN_SECRET = 'SuperSecretLanKey-2026!';
var
  LSchedDir, LLanHostDir, LLanJoinDir, LErr, LMsg, LJsonText: string;
  LLanHost: TDsNativeLanSyncSession;
  LLanPort: Word;
  LSched1, LSched2: TDsNativeTrackScheduler;
  LLanTask, LWanOverlap, LLoaded: TDsNativeSyncTaskDef;
  LT0, LElapsedMs: UInt64;
begin
  LSchedDir := CaseDir('sched_data');
  LLanHostDir := CaseDir('sched_lan_host');
  LLanJoinDir := CaseDir('sched_lan_join');
  TFile.WriteAllText(TPath.Combine(LLanHostDir, 'lan_seed.txt'), 'lan-payload-ok', TEncoding.UTF8);

  LLanHost := TDsNativeLanSyncSession.Create;
  try
    Assert.IsTrue(LLanHost.StartHost('127.0.0.1', 0, LAN_SECRET, LLanHostDir, LLanPort, LErr), LErr);

    LSched1 := TDsNativeTrackScheduler.Create(LSchedDir);
    try
      LLanTask := Default(TDsNativeSyncTaskDef);
      LLanTask.TaskId := 'lan-1';
      LLanTask.Name := 'LAN Backup';
      LLanTask.Track := retNativeLanDirect;
      LLanTask.LocalFolder := LLanJoinDir;
      LLanTask.LanHost := '127.0.0.1';
      LLanTask.LanPort := LLanPort;
      LLanTask.IntervalSec := 60;
      LLanTask.Enabled := True;
      Assert.IsTrue(LSched1.AddOrUpdateTask(LLanTask, LErr, LAN_SECRET), LErr);

      // Overlapping folder (same and child) on a different track must be rejected!
      LWanOverlap := Default(TDsNativeSyncTaskDef);
      LWanOverlap.TaskId := 'wan-overlap';
      LWanOverlap.Name := 'Overlap Attempt';
      LWanOverlap.Track := retNativeWanDirect;
      LWanOverlap.LocalFolder := LLanJoinDir;
      LWanOverlap.IntervalSec := 60;
      LWanOverlap.Enabled := True;
      Assert.IsFalse(LSched1.AddOrUpdateTask(LWanOverlap, LErr), 'Same-folder cross-track must be rejected');

      LWanOverlap.LocalFolder := TPath.Combine(LLanJoinDir, 'sub');
      Assert.IsFalse(LSched1.AddOrUpdateTask(LWanOverlap, LErr), 'Sub-folder cross-track must be rejected');

      // Disk JSON must never contain plaintext secret!
      LJsonText := TFile.ReadAllText(TPath.Combine(LSchedDir, DS_NATIVE_TASKS_FILENAME), TEncoding.UTF8);
      Assert.AreEqual(0, Pos(LAN_SECRET, LJsonText), 'Plaintext LAN secret must never appear on disk');

      // Verify clean idle StopScheduler completes strictly < 500ms.
      Assert.IsTrue(LSched1.SetTaskEnabled('lan-1', False, LErr), LErr);
      LSched1.StartScheduler;
      Sleep(50);
      LT0 := GetTickCount64;
      LSched1.StopScheduler;
      LElapsedMs := GetTickCount64 - LT0;
      Assert.IsTrue(LElapsedMs < 500, Format('StopScheduler must finish < 500ms, took %d ms', [LElapsedMs]));
      Assert.IsTrue(LSched1.SetTaskEnabled('lan-1', True, LErr), LErr);
    finally
      LSched1.Free;
    end;

    // Reload scheduler from disk & execute persisted LAN task using DPAPI-protected secret.
    LSched2 := TDsNativeTrackScheduler.Create(LSchedDir);
    try
      Assert.IsTrue(LSched2.GetTaskById('lan-1', LLoaded), 'Persisted task must reload');
      Assert.IsNotEmpty(LLoaded.ProtectedSecretB64, 'Protected secret must persist');
      Assert.IsTrue(LSched2.RunTaskNow('lan-1', LMsg), LMsg);
      Assert.IsTrue(TFile.Exists(TPath.Combine(LLanJoinDir, 'lan_seed.txt')), 'lan_seed synced via persisted task');
      Assert.AreEqual('lan-payload-ok', TFile.ReadAllText(TPath.Combine(LLanJoinDir, 'lan_seed.txt'), TEncoding.UTF8));
    finally
      LSched2.Free;
    end;
  finally
    LLanHost.StopHost;
    LLanHost.Free;
  end;
end;

procedure TWanBidirectionalAndSchedulerTests.TestH5FixesDialogRefreshCloudSecretsAndHotLocal;
var
  LSchedDir, LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId, LMsg, LErr: string;
  LSched: TDsNativeTrackScheduler;
  LDlgEmpty, LDlgOne: TNativeSyncTasksDialog;
  LTask: TDsNativeSyncTaskDef;
  LCloud: TCloudTaskData;
  LPayload: TJSONObject;
  LSavedExp: TDateTime;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LRep: TDsWanBidirSyncReport;
begin
  // 1. TNativeSyncTasksDialog.CreateDialog + RefreshList must not raise inside BeginReplaceItems.
  LSchedDir := CaseDir('h5_dlg_sched');
  LSched := TDsNativeTrackScheduler.Create(LSchedDir);
  try
    LDlgEmpty := TNativeSyncTasksDialog.CreateDialog(nil, LSched);
    try
      Assert.AreEqual(0, Integer(LDlgEmpty.TaskList.Items.Count));
    finally
      LDlgEmpty.Free;
    end;

    LTask := Default(TDsNativeSyncTaskDef);
    LTask.TaskId := 'h5-task-1';
    LTask.Name := 'H5 Dialog Task';
    LTask.Track := retNativeWanDirect;
    LTask.LocalFolder := CaseDir('h5_dlg_folder');
    LTask.PeerDeviceIdHex := StringOfChar('a', 32);
    LTask.IntervalSec := 60;
    LTask.Enabled := True;
    Assert.IsTrue(LSched.AddOrUpdateTask(LTask, LErr), LErr);

    LDlgOne := TNativeSyncTasksDialog.CreateDialog(nil, LSched);
    try
      Assert.AreEqual(1, Integer(LDlgOne.TaskList.Items.Count));
    finally
      LDlgOne.Free;
    end;
  finally
    LSched.Free;
  end;

  // 2. ParseCloudTaskData must preserve pre-populated credentials on redacted update payloads.
  LSavedExp := EncodeDateTime(2027, 6, 15, 12, 0, 0, 0);
  LCloud := Default(TCloudTaskData);
  LCloud.TaskName := 'Orig';
  LCloud.AccessToken := 'tok-acc';
  LCloud.RefreshToken := 'tok-ref';
  LCloud.TokenExpiresAt := LSavedExp;
  LCloud.S3AccessKey := 's3-ak';
  LCloud.S3SecretKey := 's3-sk';
  LCloud.WebDAVPassword := 'wd-pw';
  LCloud.GoogleDriveClientSecret := 'gd-sec';
  LCloud.BaiduPanSecretKey := 'bp-sec';
  LPayload := TJSONObject.ParseJSONValue('{"taskName":"Edited","storageType":"s3","enabled":true}') as TJSONObject;
  try
    Assert.IsTrue(ParseCloudTaskData(LPayload, LCloud));
    Assert.AreEqual('Edited', LCloud.TaskName);
    Assert.AreEqual('tok-acc', LCloud.AccessToken);
    Assert.AreEqual('tok-ref', LCloud.RefreshToken);
    Assert.AreEqual(LSavedExp, LCloud.TokenExpiresAt);
    Assert.AreEqual('s3-ak', LCloud.S3AccessKey);
    Assert.AreEqual('s3-sk', LCloud.S3SecretKey);
    Assert.AreEqual('wd-pw', LCloud.WebDAVPassword);
    Assert.AreEqual('gd-sec', LCloud.GoogleDriveClientSecret);
    Assert.AreEqual('bp-sec', LCloud.BaiduPanSecretKey);
  finally
    LPayload.Free;
  end;

  // 3. Hot local file during remote update must be deferred without overwriting mid-write.
  LHostFolder := CaseDir('h5_hot_host');
  LJoinFolder := CaseDir('h5_hot_join');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('h5_hot_host_state'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('h5_hot_join_state'));
  try
    PairTwoCoordinators(LHostCoord, LJoinCoord, LJoinFolder, LHostPeerId, LJoinPeerId);
    TFile.WriteAllText(TPath.Combine(LHostFolder, 'hot_local.txt'), 'v1', TEncoding.UTF8);
    AgeAllFilesInDir(LHostFolder, 60);
    Assert.IsTrue(RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId, LRep, LMsg), LMsg);
    AgeAllFilesInDir(LHostFolder, 60);
    AgeAllFilesInDir(LJoinFolder, 60);

    TFile.WriteAllText(TPath.Combine(LHostFolder, 'hot_local.txt'), 'v2-remote', TEncoding.UTF8);
    AgeAllFilesInDir(LHostFolder, 60);
    TFile.WriteAllText(TPath.Combine(LJoinFolder, 'hot_local.txt'), 'v2-local-hot', TEncoding.UTF8);
    Assert.IsTrue(RunBidirRound(LHostCoord, LJoinCoord, LHostFolder, LJoinFolder, LHostPeerId, LJoinPeerId, LRep, LMsg), LMsg);
    Assert.IsTrue(LRep.FilesDeferredHot >= 1, 'Hot local file must be recorded in FilesDeferredHot');
    Assert.AreEqual('v2-local-hot', TFile.ReadAllText(TPath.Combine(LJoinFolder, 'hot_local.txt'), TEncoding.UTF8));
  finally
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

procedure TWanBidirectionalAndSchedulerTests.TestPullRejectsTraversalShaAndOverflowChunkHeader;
const
  TEST_SHA = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
var
  LJoinFolder, LHostPeerId, LJoinPeerId, LMsg: string;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LHostPeerRec: TDsWanPinnedPeer;
  LPeerDevId, LPairSid: TBytes16;
  LPinnedPub65: TBytes65;
  LDevB, LPubB, LPidB: TBytes;
  LPairSec: IDbSecretBuffer;
  LListener: TDbWanKnockListener;
  LPeerArr: TArray<TDbWanKnockPeerEntry>;
  LHostId: TDbP256KeyPair;
  LCands: TArray<TDbWanCandidate>;
  LRep: TDsWanBidirSyncReport;
  LMode: Integer;
  LCaught1, LCaught2: Boolean;
  LErr1, LErr2: string;
  LFiles: TArray<string>;
  LFile: string;
begin
  LJoinFolder := CaseDir('h5_sec_join');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('h5_sec_hv'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('h5_sec_jv'));
  LHostId := LHostCoord.BuildLocalIdentityPair;
  LMode := 1;
  try
    PairTwoCoordinators(LHostCoord, LJoinCoord, LJoinFolder, LHostPeerId, LJoinPeerId);
    Assert.IsTrue(LHostCoord.Vault.TryFindPeer(LJoinPeerId, LHostPeerRec));
    Assert.IsTrue(TryHexToBytes(LHostPeerRec.PeerDeviceIdHex, LDevB) and (Length(LDevB) = 16));
    Assert.IsTrue(TryHexToBytes(LHostPeerRec.PeerStaticPub65Hex, LPubB) and (Length(LPubB) = 65));
    Move(LDevB[0], LPeerDevId[0], 16);
    Move(LPubB[0], LPinnedPub65[0], 65);
    LPairSid := Default(TBytes16);
    if TryHexToBytes(LHostPeerRec.PairIdHex, LPidB) and (Length(LPidB) = 16) then
      Move(LPidB[0], LPairSid[0], 16);

    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
        LType: Byte;
        LReqId: Cardinal;
        LPayload, LRsp: TBytes;
        LCurMode: Integer;
      begin
        LCurMode := TInterlocked.CompareExchange(LMode, 0, 0);
        LSess := TDbWanSession.Create(AStream, False);
        try
          try
            LSess.PerformHandshake(LHostId, LPairSid, False, True, LPinnedPub65, 10000);
            while LSess.RecvFrame(LType, LReqId, LPayload, 10000) do
            begin
              case LType of
                DBW3_FT_GET_MANIFEST_HEAD:
                  begin
                    if LCurMode = 1 then
                      LRsp := TEncoding.UTF8.GetBytes('{"gen":"1","minGen":"0","count":1,"totalBytes":0,"chunkSize":65536,"manifestHash":"aa"}')
                    else
                      LRsp := TEncoding.UTF8.GetBytes('{"gen":"2","minGen":"0","count":1,"totalBytes":4,"chunkSize":65536,"manifestHash":"bb"}');
                    LSess.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, LRsp, 10000);
                  end;
                DBW3_FT_GET_MANIFEST_DELTA:
                  LSess.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId,
                    TEncoding.UTF8.GetBytes('{"expired":true,"deltas":[]}'), 10000);
                DBW3_FT_GET_MANIFEST_PAGE:
                  begin
                    if LCurMode = 1 then
                      LRsp := TEncoding.UTF8.GetBytes(
                        '{"offset":0,"nextOffset":1,"total":1,"hasMore":false,"items":[' +
                        '{"relPath":"evil.txt","size":0,"sha256":"..\\..\\escaped_outside","chunks":[]}]}')
                    else
                      LRsp := TEncoding.UTF8.GetBytes(
                        '{"offset":0,"nextOffset":1,"total":1,"hasMore":false,"items":[' +
                        '{"relPath":"boom.bin","size":4,"sha256":"' + TEST_SHA + '","chunks":[' +
                        '{"index":0,"offset":0,"size":4,"sha256":"' + TEST_SHA + '"}]}]}');
                    LSess.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, LRsp, 10000);
                  end;
                DBW3_FT_QUERY_CHUNKS_PRESENCE:
                  // MetaLen = $FFFFFFFE: unsigned overflow into signed -2 previously bypassed 5 + LMetaLen > Length.
                  LSess.SendFrame(DBW3_FT_RPC_RESPONSE, LReqId,
                    TBytes.Create(1, $FF, $FF, $FF, $FE, 65, 66, 67, 68), 10000);
                DBW3_FT_CLOSE_FINAL:
                  begin
                    LSess.SendCloseFinal(DBW3_CLOSE_NORMAL);
                    Break;
                  end;
              else
                Break;
              end;
            end;
          except
          end;
        finally
          LSess.Free;
        end;
      end);
    try
      LPairSec := LHostCoord.Vault.OpenPeerPairSecret(LHostPeerRec);
      try
        SetLength(LPeerArr, 1);
        LPeerArr[0].PeerDeviceId := LPeerDevId;
        LPeerArr[0].PairSecret := LPairSec;
        LListener.RefreshPairedPeerRoutes(LHostCoord.Vault.LocalDeviceId16, LPeerArr,
          DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True), 0);
      finally
        LPairSec.Zeroize;
      end;
      LListener.Start;

      SetLength(LCands, 1);
      LCands[0] := Default(TDbWanCandidate);
      LCands[0].Host := '127.0.0.1';
      LCands[0].Port := LListener.Port;

      // Session 1: traversal WholeSha256 must fail closed with zero escaped files.
      LCaught1 := False;
      LErr1 := '';
      try
        LJoinCoord.SyncFolderBidirectionalWithPinnedPeer(
          LJoinFolder, LHostPeerId, LCands, LRep, LMsg, 0, DB_WAN_HOT_FILE_COOLOFF_MS);
      except
        on E: EDbWanProtocolException do
        begin
          LCaught1 := True;
          LErr1 := E.Message;
        end;
      end;
      Assert.IsTrue(LCaught1, 'Traversal WholeSha256 must raise EDbWanProtocolException');
      Assert.IsTrue(Pos('Invalid remote WholeSha256', LErr1) > 0, 'S1 unexpected error: ' + LErr1);
      LFiles := TDirectory.GetFiles(FWorkDir, '*escaped_outside*', TSearchOption.soAllDirectories);
      for LFile in LFiles do
        Assert.Fail('Escaped file created outside root: ' + LFile);

      // Session 2: wait past TDbWanKnockListener.CheckSourceRate 200ms per-source cooldown.
      Sleep(350);
      TInterlocked.Exchange(LMode, 2);
      LCaught2 := False;
      LErr2 := '';
      try
        LJoinCoord.SyncFolderBidirectionalWithPinnedPeer(
          LJoinFolder, LHostPeerId, LCands, LRep, LMsg, 0, DB_WAN_HOT_FILE_COOLOFF_MS);
      except
        on E: EDbWanProtocolException do
        begin
          LCaught2 := True;
          LErr2 := E.Message;
        end;
      end;
      Assert.IsTrue(LCaught2, 'Overflow MetaLen must raise EDbWanProtocolException');
      Assert.IsTrue(Pos('Truncated chunk meta', LErr2) > 0, 'S2 unexpected error: ' + LErr2);
    finally
      LListener.Stop;
      LListener.Free;
    end;
  finally
    LHostId.Clear;
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TWanBidirectionalAndSchedulerTests);

end.
