unit TestNativeLanSyncTrack;

{*******************************************************************************
  TestNativeLanSyncTrack - 双轨自研局域网直连同步单元 DUnitX 测试

  Gate 0:
  1. 复用检查：现有最近邻是 Tests/TestVanguardDeepSync.pas（被 VM 验收固定断言 pass=20）。
  2. 不复用理由：不破坏既定 pass=20 验收基线，独立验证双轨互斥目录守卫、配对票据安全边界与真实回环加密双向同步冲突收敛。
  3. 落位：新路径是 DeepSync\AGENTS.md Layout 清单中的 Tests（Tests/TestNativeLanSyncTrack.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  DeepBase.Sync.Types,
  uNativeLanSyncTrack;

type
  [TestFixture]
  TTestNativeLanSyncTrack = class
  private
    FRootTmp: string;
    procedure SafeCleanDir(const ADir: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_DualTrackGuard_BlocksMarkersAndOverlappingFolders;
    [Test]
    procedure Test_PairingTicket_Codec_RejectsPublicIpAndWeakSecret_AndSanitizedExport;
    [Test]
    procedure Test_NativeLanSession_EncryptedTwoWaySync_AndConflictDualKeep;
  end;

implementation

procedure TTestNativeLanSyncTrack.SafeCleanDir(const ADir: string);
begin
  if (ADir <> '') and TDirectory.Exists(ADir) then
  try
    TDirectory.Delete(ADir, True);
  except
  end;
end;

procedure TTestNativeLanSyncTrack.Setup;
begin
  FRootTmp := TPath.Combine(TPath.Combine(ExtractFileDir(ParamStr(0)), 'work'),
    'ds_native_track_' + FormatDateTime('yyyymmddhhnnsszzz', Now) + '_' + IntToStr(Random(999999)));
  TDirectory.CreateDirectory(FRootTmp);
end;

procedure TTestNativeLanSyncTrack.TearDown;
begin
  SafeCleanDir(FRootTmp);
end;

procedure TTestNativeLanSyncTrack.Test_DualTrackGuard_BlocksMarkersAndOverlappingFolders;
var
  LGuard: TDsDualTrackFolderGuard;
  LDirSyn, LDirNat, LParent, LChild: string;
  LCheck: TDsTrackCheckResult;
begin
  LDirSyn := TPath.Combine(FRootTmp, 'syn_dir');
  LDirNat := TPath.Combine(FRootTmp, 'nat_dir');
  LParent := TPath.Combine(FRootTmp, 'parent');
  LChild := TPath.Combine(LParent, 'sub\child');
  TDirectory.CreateDirectory(TPath.Combine(LDirSyn, '.stfolder'));
  TDirectory.CreateDirectory(LDirNat);
  TFile.WriteAllText(TPath.Combine(LDirNat, DB_SYNC_STATE_FILENAME), '{}', TEncoding.UTF8);
  TDirectory.CreateDirectory(LChild);

  LGuard := TDsDualTrackFolderGuard.Create;
  try
    Assert.IsFalse(LGuard.TryAcquireTrack(LDirSyn, retNativeLanDirect, LCheck));
    Assert.AreEqual('syncthing_marker_present', LCheck.ReasonCode);
    Assert.AreEqual(retSyncthingCompanion, LCheck.BlockingTrack);

    Assert.IsFalse(LGuard.TryAcquireTrack(LDirNat, retSyncthingCompanion, LCheck));
    Assert.AreEqual('native_marker_present', LCheck.ReasonCode);
    Assert.AreEqual(retNativeLanDirect, LCheck.BlockingTrack);

    Assert.IsTrue(LGuard.TryAcquireTrack(LParent, retNativeLanDirect, LCheck));
    // 同轨允许重复检查
    Assert.IsTrue(LGuard.InspectDirectory(LParent, retNativeLanDirect).Allowed);
    // 异轨父子重叠必须拦截
    Assert.IsFalse(LGuard.TryAcquireTrack(LChild, retSyncthingCompanion, LCheck));
    Assert.AreEqual('dual_track_overlap', LCheck.ReasonCode);

    LGuard.ReleaseTrack(LParent, retNativeLanDirect);
    Assert.IsTrue(LGuard.TryAcquireTrack(LChild, retSyncthingCompanion, LCheck));
    LGuard.ReleaseTrack(LChild, retSyncthingCompanion);
  finally
    LGuard.Free;
  end;
end;

procedure TTestNativeLanSyncTrack.Test_PairingTicket_Codec_RejectsPublicIpAndWeakSecret_AndSanitizedExport;
const
  SECRET_VAL = 'LanPair#2026Strong';
var
  LTicket, LDecoded: TDsNativePairingTicket;
  LEncoded, LErr, LJson: string;
  LSession: TDsNativeLanSyncSession;
  LHostDir: string;
  LPort: Word;
begin
  LTicket.Host := '192.168.1.20';
  LTicket.Port := 29450;
  LTicket.PairingSecret := SECRET_VAL;
  LTicket.Mode := smTwoWayControlled;
  LEncoded := LTicket.EncodeTicket;

  Assert.IsTrue(TDsNativePairingTicket.TryDecodeTicket(LEncoded, LDecoded, LErr), LErr);
  Assert.AreEqual('192.168.1.20', LDecoded.Host);
  Assert.AreEqual(Word(29450), LDecoded.Port);
  Assert.AreEqual(SECRET_VAL, LDecoded.PairingSecret);
  Assert.AreEqual(smTwoWayControlled, LDecoded.Mode);

  Assert.IsTrue(TDsNativePairingTicket.TryDecodeTicket('100.64.10.2:29451#TailscaleSecret99', LDecoded, LErr), LErr);
  Assert.AreEqual('100.64.10.2', LDecoded.Host);
  Assert.AreEqual(Word(29451), LDecoded.Port);

  Assert.IsFalse(TDsNativePairingTicket.TryDecodeTicket('8.8.8.8:29450#StrongSecret99', LDecoded, LErr));
  Assert.IsFalse(TDsNativePairingTicket.TryDecodeTicket('192.168.1.8:29450#short', LDecoded, LErr));

  LHostDir := TPath.Combine(FRootTmp, 'host_export');
  TDirectory.CreateDirectory(LHostDir);
  LSession := TDsNativeLanSyncSession.Create;
  try
    Assert.IsTrue(LSession.StartHost('127.0.0.1', 0, SECRET_VAL, LHostDir, LPort, LErr), LErr);
    Assert.IsTrue(LPort > 0);
    LJson := LSession.ExportSanitizedBindingsJson;
    Assert.IsTrue(Pos(SECRET_VAL, LJson) = 0, 'ExportSanitizedBindingsJson must not expose PairingSecret');
    Assert.IsTrue(Pos('"hostActive":true', LJson) > 0);
    LSession.StopHost;
  finally
    LSession.Free;
  end;
end;

procedure TTestNativeLanSyncTrack.Test_NativeLanSession_EncryptedTwoWaySync_AndConflictDualKeep;
const
  SECRET_VAL = 'LanPair#2026Strong';
var
  LLocalDir, LPeerDir, LErr, LMsg: string;
  LSession: TDsNativeLanSyncSession;
  LPort: Word;
  LTicket: TDsNativePairingTicket;
  LStats: TDbSyncStats;
  LLocalConflicts, LPeerConflicts: TArray<string>;
  LSetLocalA, LSetLocalB, LSetPeerA, LSetPeerB: string;
begin
  LLocalDir := TPath.Combine(FRootTmp, 'local');
  LPeerDir := TPath.Combine(FRootTmp, 'peer');
  TDirectory.CreateDirectory(LLocalDir);
  TDirectory.CreateDirectory(LPeerDir);
  TFile.WriteAllText(TPath.Combine(LLocalDir, 'notes.txt'), 'INIT-FROM-LOCAL', TEncoding.UTF8);
  TFile.WriteAllText(TPath.Combine(LPeerDir, 'peer.txt'), 'INIT-FROM-PEER', TEncoding.UTF8);

  LSession := TDsNativeLanSyncSession.Create;
  try
    Assert.IsTrue(LSession.StartHost('127.0.0.1', 0, SECRET_VAL, LPeerDir, LPort, LErr), LErr);
    LTicket.Host := '127.0.0.1';
    LTicket.Port := LPort;
    LTicket.PairingSecret := SECRET_VAL;
    LTicket.Mode := smTwoWayControlled;

    // 第一轮：双向各自同步到对方
    Assert.IsTrue(LSession.SyncOnceWithPeer(LLocalDir, LTicket, LStats, LMsg), LMsg);
    Assert.AreEqual('INIT-FROM-LOCAL', TFile.ReadAllText(TPath.Combine(LPeerDir, 'notes.txt'), TEncoding.UTF8));
    Assert.AreEqual('INIT-FROM-PEER', TFile.ReadAllText(TPath.Combine(LLocalDir, 'peer.txt'), TEncoding.UTF8));

    // 第二轮：双端同时改同一文件 -> 触发冲突双留
    TFile.WriteAllText(TPath.Combine(LLocalDir, 'notes.txt'), 'LOCAL-EDIT-VERSION-A', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LPeerDir, 'notes.txt'), 'PEER-EDIT-VERSION-BBB', TEncoding.UTF8);
    Assert.IsTrue(LSession.SyncOnceWithPeer(LLocalDir, LTicket, LStats, LMsg), LMsg);
    Assert.IsTrue(LStats.ConflictsCreated >= 1, 'Expected conflict copy creation');

    LLocalConflicts := TDirectory.GetFiles(LLocalDir, 'notes.conflict-*.txt');
    LPeerConflicts := TDirectory.GetFiles(LPeerDir, 'notes.conflict-*.txt');
    Assert.AreEqual(1, Integer(Length(LLocalConflicts)), 'Local must keep exactly 1 conflict copy');
    Assert.AreEqual(1, Integer(Length(LPeerConflicts)), 'Peer must keep exactly 1 conflict copy');

    LSetLocalA := TFile.ReadAllText(TPath.Combine(LLocalDir, 'notes.txt'), TEncoding.UTF8);
    LSetLocalB := TFile.ReadAllText(LLocalConflicts[0], TEncoding.UTF8);
    LSetPeerA := TFile.ReadAllText(TPath.Combine(LPeerDir, 'notes.txt'), TEncoding.UTF8);
    LSetPeerB := TFile.ReadAllText(LPeerConflicts[0], TEncoding.UTF8);
    Assert.AreEqual(LSetLocalA, LSetPeerA);
    Assert.AreEqual(LSetLocalB, LSetPeerB);
    Assert.IsTrue((LSetLocalA = 'LOCAL-EDIT-VERSION-A') and (LSetLocalB = 'PEER-EDIT-VERSION-BBB'));

    // 第三轮：幂等无变化
    Assert.IsTrue(LSession.SyncOnceWithPeer(LLocalDir, LTicket, LStats, LMsg), LMsg);
    Assert.AreEqual(0, LStats.FilesUploaded);
    Assert.AreEqual(0, LStats.FilesDownloaded);
    Assert.AreEqual(0, LStats.ConflictsCreated);

    LSession.StopHost;
    Assert.IsFalse(LSession.HostActive);
  finally
    LSession.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestNativeLanSyncTrack);

end.
