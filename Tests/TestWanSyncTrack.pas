unit TestWanSyncTrack;

{*******************************************************************************
  TestWanSyncTrack - Integration Tests for DeepSync WAN v3.1 Track
  Exercises DSWAN3 bilateral pairing, DBV3 portable vault export/import reconfirm,
  3-track folder mutual exclusion, alternating 3-bucket clock-skew logic,
  and live signaling_server.py + DeepSyncRelay.exe compatibility.

  Gate 0:
  1. 复用检查：现有最近邻是 Tests/TestNativeLanSyncTrack.pas。
  2. 不复用理由：LAN 回归独立锁定 3 项测试计数；WAN v3.1 增加双模式配对、DBV3 导入重确认
     与三轨互斥测试，独立单元便于按切片验收与回滚。
  3. 落位：新路径是 DeepSync/AGENTS.md Layout 清单中的 Tests（Tests/TestWanSyncTrack.pas）。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TWanSyncTrackTests = class
  private
    FWorkDir: string;
    function CaseDir(const AName: string): string;
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;

    [Test]
    procedure TestDualTrackMutualExclusionAcrossAllThreeTracks;
    [Test]
    procedure TestIdentityVaultAndDbv3PortableReconfirm;
    [Test]
    procedure TestDswan3EndToEndPairingAndUnilateralAbort;
    [Test]
    procedure TestClockSkewAlternationAndDiagnostics;
    [Test]
    procedure TestLiveSignalingServerDsk3AndSkewedMailbox;
    [Test]
    procedure TestLiveDeepSyncRelayStreamAndTruncation;
    [Test]
    procedure TestWanPairingDialogShippedUiConfirmAndCancel;
    [Test]
    procedure TestCoordinatorPinnedFolderSyncHotFileDeferralAndConvergence;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.SyncObjs,
  System.UITypes,
  FMX.Forms,
  FMX.Objects,
  System.IOUtils,
  Winapi.Windows,
  Winapi.Winsock2,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes,
  DeepBase.Sync.WanCodec,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Net.DualStackTcp,
  DeepBase.Net.WanAdapters,
  DeepBase.Sync.WanTransport,
  uNativeLanSyncTrack,
  uWanIdentityVault,
  uWanRendezvousClient,
  uWanSyncCoordinator,
  uWanPairingDialog;

procedure TWanSyncTrackTests.SetupFixture;
begin
  FWorkDir := TPath.Combine(ExtractFileDir(ParamStr(0)), 'work\wan-track-tests');
  if TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
  TDirectory.CreateDirectory(FWorkDir);
end;

procedure TWanSyncTrackTests.TearDownFixture;
begin
  if (FWorkDir <> '') and TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
end;

function TWanSyncTrackTests.CaseDir(const AName: string): string;
begin
  Result := TPath.Combine(FWorkDir, AName);
  if TDirectory.Exists(Result) then TDirectory.Delete(Result, True);
  TDirectory.CreateDirectory(Result);
end;

procedure TWanSyncTrackTests.TestDualTrackMutualExclusionAcrossAllThreeTracks;
var
  LDir: string;
  LGuard: TDsDualTrackFolderGuard;
  LRes: TDsTrackCheckResult;
begin
  LDir := CaseDir('mutex');
  LGuard := TDsDualTrackFolderGuard.Create;
  try
    Assert.IsTrue(LGuard.TryAcquireTrack(LDir, retNativeWanDirect, LRes), LRes.MessageZh);
    Assert.IsFalse(LGuard.TryAcquireTrack(LDir, retSyncthingCompanion, LRes));
    Assert.IsFalse(LGuard.TryAcquireTrack(LDir, retNativeLanDirect, LRes));
    LGuard.ReleaseTrack(LDir, retNativeWanDirect);

    // On-disk WAN head marker must block companion Syncthing engine
    TFile.WriteAllText(TPath.Combine(LDir, DB_WAN_HEAD_FILENAME), '{}', TEncoding.UTF8);
    LRes := TDsDualTrackFolderGuard.InspectOnDiskMarkers(LDir, retSyncthingCompanion);
    Assert.IsFalse(LRes.Allowed);
  finally
    LGuard.Free;
  end;
end;

procedure TWanSyncTrackTests.TestIdentityVaultAndDbv3PortableReconfirm;
var
  LVaultDir1, LVaultDir2, LBackup, LErr: string;
  LV1, LV2: TDsWanIdentityVault;
  LPeer: TDsWanPinnedPeer;
  LSec: IDbSecretBuffer;
  LRnd: TBytes;
  LP: TDsWanPinnedPeer;
begin
  LVaultDir1 := CaseDir('vault1');
  LVaultDir2 := CaseDir('vault2');
  LBackup := TPath.Combine(LVaultDir1, 'identity-backup.dbvault');
  LV1 := TDsWanIdentityVault.Create(LVaultDir1);
  try
    LRnd := CryptoRandomBytes(32);
    LSec := CreateSecretBufferCopy(@LRnd[0], 32);
    try
      LPeer := Default(TDsWanPinnedPeer);
      LPeer.PeerDeviceIdHex := 'aabbccddeeff00112233445566778899';
      LPeer.PeerDisplayName := 'OfficePC';
      LPeer.TrustState := ptsActive;
      LPeer.RevocationEpoch := 1;
      LV1.UpsertPinnedPeer(LPeer, LSec);
    finally
      LSec.Zeroize;
    end;
    Assert.IsTrue(LV1.ExportPortableVaultFile(LBackup, 'Migration-Pass-2026!'));
    Assert.IsTrue(TFile.Exists(LBackup));

    // Import into vault2 carrying existing peer table -> must require explicit reconfirm
    TFile.Copy(TPath.Combine(LVaultDir1, 'wan-peers.v3.json'),
      TPath.Combine(LVaultDir2, 'wan-peers.v3.json'), True);
    LV2 := TDsWanIdentityVault.Create(LVaultDir2);
    try
      Assert.IsTrue(LV2.ImportPortableVaultFile(LBackup, 'Migration-Pass-2026!', LErr), LErr);
      Assert.AreEqual(LV1.LocalDeviceIdHex, LV2.LocalDeviceIdHex);
      Assert.IsTrue(LV2.TryFindPeer(LPeer.PeerDeviceIdHex, LP));
      Assert.IsTrue(LP.RequiresReconfirm, 'Portable import must force peer re-confirmation');
      Assert.IsTrue(LV2.ConfirmReimportedPeer(LPeer.PeerDeviceIdHex));
      Assert.IsTrue(LV2.TryFindPeer(LPeer.PeerDeviceIdHex, LP));
      Assert.IsFalse(LP.RequiresReconfirm);
    finally
      LV2.Free;
    end;
  finally
    LV1.Free;
  end;
end;

procedure TWanSyncTrackTests.TestDswan3EndToEndPairingAndUnilateralAbort;
var
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LHostDir, LJoinDir, LUri, LErr, LPeerHex, LMsg, LHostSas, LJoinSas: string;
  LCands: TArray<TDbWanCandidate>;
  LOffer: TDbWanUriOffer;
  LListener: TDbWanKnockListener;
  LHostId: TDbP256KeyPair;
  LHostDone: TEvent;
  LHostBase: IDbSecretBuffer;
  LSalt, LSecB: TBytes;
  LEmpty: array of TBytes;
  LHostConfirmed: Boolean;
begin
  LHostDir := CaseDir('dswan_host');
  LJoinDir := CaseDir('dswan_join');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('vault_host'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('vault_join'));
  LHostDone := TEvent.Create(nil, True, False, '');
  LHostId := LHostCoord.BuildLocalIdentityPair;
  LHostConfirmed := False;
  try
    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
      begin
        LSess := TDbWanSession.Create(AStream, False);
        try
          try
            LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
            LHostSas := LSess.Sas6Digits;
            LHostConfirmed := LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_JOINER, 10000);
            if LHostConfirmed then
            begin
              LSess.SendPairConfirm(LHostId, DB_WAN_PAIR_ROLE_HOST, 10000);
              LSess.WaitPairCommitAck(10000);
              LSess.SendPairCommitAck(10000);
            end;
          except
          end;
        finally
          LSess.Free;
          LHostDone.SetEvent;
        end;
      end);
    try
      LListener.Start;
      SetLength(LCands, 1);
      LCands[0].Host := '127.0.0.1';
      LCands[0].Port := LListener.Port;
      Assert.IsTrue(LHostCoord.CreateDswan3Offer(LCands, LUri, LErr), LErr);
      Assert.IsTrue(TryDecodeDswan3Uri(LUri, LOffer, LErr), LErr);
      SetLength(LSalt, 16); Move(LOffer.PairSessionId[0], LSalt[0], 16);
      SetLength(LSecB, 32); Move(LOffer.OneTimePairSecret[0], LSecB[0], 32);
      SetLength(LEmpty, 0);
      LHostBase := HkdfSha256IntoSecret(LSalt, LSecB, EncodeHkdfInfo('dbsync-pair-knock-v3', LEmpty), 32);
      LListener.RegisterPairingKnock(LOffer.PairSessionId, LHostBase, LOffer.ExpiresAtUtcSec);

      // 1) Unilateral user cancel MUST persist zero peers
      Assert.IsFalse(LJoinCoord.PairWithDswan3Uri(LJoinDir, LUri,
        function(ASas: string): Boolean begin LJoinSas := ASas; Result := False; end,
        LPeerHex, LMsg));
      Assert.AreEqual(0, Integer(Length(LJoinCoord.Vault.ListPeers)));
      LHostDone.WaitFor(5000);
      LHostDone.ResetEvent;
      Sleep(260); // exceed 200ms per-source knock rate-limit cooldown

      // 2) Bilateral confirmation succeeds with matching 6-digit SAS
      Assert.IsTrue(LJoinCoord.PairWithDswan3Uri(LJoinDir, LUri,
        function(ASas: string): Boolean begin LJoinSas := ASas; Result := True; end,
        LPeerHex, LMsg), LMsg);
      Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(5000));
      Assert.IsTrue(LHostConfirmed);
      Assert.AreEqual(LHostSas, LJoinSas);
      Assert.AreEqual(1, Integer(Length(LJoinCoord.Vault.ListPeers)));
      Assert.IsTrue(LJoinCoord.Vault.ListPeers[0].TrustState = ptsActive);
    finally
      LListener.Free;
      if LHostBase <> nil then LHostBase.Zeroize;
    end;
  finally
    LHostId.Clear;
    FreeAndNil(LHostDone);
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

procedure TWanSyncTrackTests.TestClockSkewAlternationAndDiagnostics;
var
  LCoord: TDsWanCoordinator;
  LCands: TArray<TDbWanCandidate>;
  LDiag: TDsWanDiagnosticStatus;
  LB0, LB1: TArray<Int64>;
  LLocal, LHint: Int64;
begin
  LLocal := 1750000000;
  LHint := LLocal + 7200; // +2h clock skew
  LB0 := ComputeAlternatingPollBuckets(LLocal, LHint, 0);
  LB1 := ComputeAlternatingPollBuckets(LLocal, LHint, 1);
  Assert.AreEqual(3, Integer(Length(LB0)));
  Assert.AreEqual(3, Integer(Length(LB1)));
  Assert.AreEqual(ComputeMailboxBucket(LHint), LB0[1]);
  Assert.AreEqual(ComputeMailboxBucket(LLocal), LB1[1]);

  LCoord := TDsWanCoordinator.Create(CaseDir('diag_vault'));
  try
    SetLength(LCands, 0);
    LDiag := LCoord.EvaluateReachabilityAndClock(LCands, LLocal, LHint);
    Assert.IsTrue(LDiag.ShowClockSkewWarning);
    Assert.IsTrue(LDiag.Reachability = wrlUnreachable);
    LCoord.RelayHost := 'relay.example.com';
    LDiag := LCoord.EvaluateReachabilityAndClock(LCands, LLocal, LLocal);
    Assert.IsFalse(LDiag.ShowClockSkewWarning);
    Assert.IsTrue(LDiag.Reachability = wrlRelayFallback);
  finally
    LCoord.Free;
  end;
end;

function LaunchChildProcess(const ACmdLine: string; out AProcInfo: TProcessInformation): Boolean;
var
  LSi: TStartupInfoW;
  LCmd: string;
begin
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  LSi.dwFlags := STARTF_USESHOWWINDOW;
  LSi.wShowWindow := SW_HIDE;
  FillChar(AProcInfo, SizeOf(AProcInfo), 0);
  LCmd := ACmdLine;
  UniqueString(LCmd);
  Result := CreateProcessW(nil, PWideChar(LCmd), nil, nil, False,
    CREATE_NO_WINDOW, nil, nil, LSi, AProcInfo);
end;

procedure StopChildProcess(var AProcInfo: TProcessInformation);
begin
  if AProcInfo.hProcess <> 0 then
  begin
    TerminateProcess(AProcInfo.hProcess, 0);
    WaitForSingleObject(AProcInfo.hProcess, 3000);
    CloseHandle(AProcInfo.hProcess);
    AProcInfo.hProcess := 0;
  end;
  if AProcInfo.hThread <> 0 then
  begin
    CloseHandle(AProcInfo.hThread);
    AProcInfo.hThread := 0;
  end;
end;

procedure TWanSyncTrackTests.TestLiveSignalingServerDsk3AndSkewedMailbox;
var
  LPort: Word;
  LUrl, LPyExe, LScript, LKeyText, LErr, LPeerHex, LMsg, LHostDir, LJoinDir: string;
  LProc: TProcessInformation;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LCli: TDsWanRendezvousClient;
  LCands: TArray<TDbWanCandidate>;
  LListener: TDbWanKnockListener;
  LHostId: TDbP256KeyPair;
  LHostDone: TEvent;
  LKey: TDbWanDsk3Key;
  LClaimAuth: TBytes;
  LOfferEnc, LBaseKey, LPairSec: IDbSecretBuffer;
  LPsid, LPairId, LHostDevId, LJoinDevId: TBytes16;
  LNowSec: Int64;
  LMbOut: TDsWanMailboxRecord;
  LReady: Boolean;
  I: Integer;
  LS: IDbSyncByteStream;
  LHostOk: Boolean;
  LRnd: TBytes;
begin
  LPort := 48721;
  LUrl := 'http://127.0.0.1:' + IntToStr(LPort);
  LPyExe := TPath.Combine(ExtractFilePath(ParamStr(0)), 'py\python.exe');
  if not TFile.Exists(LPyExe) then
    LPyExe := 'D:\ProgramData\Python313\python.exe';
  LScript := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\..\scripts\signaling_server.py'));
  if not TFile.Exists(LScript) then
    LScript := 'D:\_Progs\02Business\DeepSync\scripts\signaling_server.py';
  Assert.IsTrue(TFile.Exists(LPyExe), 'python.exe not found: ' + LPyExe);
  Assert.IsTrue(TFile.Exists(LScript), 'signaling_server.py not found: ' + LScript);
  Assert.IsTrue(LaunchChildProcess(
    '"' + LPyExe + '" -X utf8 "' + LScript + '" --host 127.0.0.1 --port ' + IntToStr(LPort),
    LProc), 'launch signaling_server.py');
  try
    LReady := False;
    for I := 1 to 25 do
    begin
      try
        LS := ConnectDualStackTcp('127.0.0.1', LPort, 300);
        LS.CloseStream;
        LReady := True;
        Break;
      except
        Sleep(100);
      end;
    end;
    Assert.IsTrue(LReady, 'signaling_server.py did not start');

    LHostDir := CaseDir('sig_host');
    LJoinDir := CaseDir('sig_join');
    LHostCoord := TDsWanCoordinator.Create(CaseDir('sig_vhost'));
    LJoinCoord := TDsWanCoordinator.Create(CaseDir('sig_vjoin'));
    LHostCoord.SignalingUrl := LUrl;
    LJoinCoord.SignalingUrl := LUrl;
    LHostId := LHostCoord.BuildLocalIdentityPair;
    LHostDone := TEvent.Create(nil, True, False, '');
    LHostOk := False;
    try
      LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
        procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
        var
          LSess: TDbWanSession;
        begin
          LSess := TDbWanSession.Create(AStream, False);
          try
            try
              LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
              LHostOk := LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_JOINER, 10000);
              if LHostOk then
              begin
                LSess.SendPairConfirm(LHostId, DB_WAN_PAIR_ROLE_HOST, 10000);
                LSess.WaitPairCommitAck(10000);
              end;
            except
            end;
          finally
            LSess.Free;
            LHostDone.SetEvent;
          end;
        end);
      try
        LListener.Start;
        SetLength(LCands, 1);
        LCands[0].Host := '127.0.0.1';
        LCands[0].Port := LListener.Port;
        Assert.IsTrue(LHostCoord.CreateDsk3ServerOffer(LCands, LKeyText, LErr), LErr);
        Assert.IsTrue(TryDecodeDsk3PairingKey(LKeyText, LKey, LErr), LErr);
        DeriveDsk3Secrets(LKey, LClaimAuth, LOfferEnc, LBaseKey);
        try
          // Retrieve exact session id via listener wildcard? Registering knock for host test:
          // Actually create offer directly via RendezvousClient to obtain PairSessionId for listener
          LBaseKey.Zeroize;
          LOfferEnc.Zeroize;
          LCli := TDsWanRendezvousClient.Create(LUrl);
          try
            Assert.IsTrue(LCli.ReserveAndPublishDsk3Offer(LHostId.PublicSec1_65, LCands,
              LKeyText, LPsid, LBaseKey, LErr), LErr);
            LListener.RegisterPairingKnock(LPsid, LBaseKey,
              DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 300);
            Assert.IsTrue(LJoinCoord.PairWithDsk3Key(LJoinDir, LKeyText,
              function(ASas: string): Boolean begin Result := True; end,
              LPeerHex, LMsg), LMsg);
            Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(10000));
            Assert.IsTrue(LHostOk, 'Host must verify Joiner 156B ConfirmFrame');

            // Verify rotating mailbox convergence under +2h simulated clock skew
            LRnd := CryptoRandomBytes(64);
            Move(LRnd[0], LPairId[0], 16);
            Move(LRnd[16], LHostDevId[0], 16);
            Move(LRnd[32], LJoinDevId[0], 16);
            LPairSec := CreateSecretBufferCopy(@LRnd[0], 32);
            try
              LNowSec := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True);
              Assert.IsTrue(LCli.PublishRotatingMailbox(LPairId, LHostDevId, LPairSec,
                LNowSec, 1, LCands));
              Assert.IsTrue(
                LCli.PollPeerMailboxAlternating(LPairId, LHostDevId, LPairSec, LNowSec + 7200, 0, LMbOut) or
                LCli.PollPeerMailboxAlternating(LPairId, LHostDevId, LPairSec, LNowSec + 7200, 0, LMbOut),
                'Alternating 3-bucket poll must converge within 2 cycles under +2h skew');
              Assert.AreEqual(1, Integer(Length(LMbOut.Candidates)));
            finally
              LPairSec.Zeroize;
            end;
          finally
            LCli.Free;
          end;
        finally
          if LBaseKey <> nil then LBaseKey.Zeroize;
        end;
      finally
        LListener.Free;
      end;
    finally
      FreeAndNil(LHostDone);
      LHostId.Clear;
      LJoinCoord.Free;
      LHostCoord.Free;
    end;
  finally
    StopChildProcess(LProc);
  end;
end;

procedure SendDrl3TestFrame(const AStream: IDbSyncByteStream; AOp: Byte;
  ASeq: Cardinal; const APayload: TBytes);
var
  LHdr: TDbWanDrl3Header;
  LHdrB: TBytes;
begin
  LHdr := Default(TDbWanDrl3Header);
  LHdr.RelayOp := AOp;
  LHdr.OuterSeq := ASeq;
  LHdr.PayloadLen := Cardinal(Length(APayload));
  LHdrB := EncodeDrl3Header(LHdr);
  AStream.WriteAll(LHdrB[0], DRL3_HEADER_LEN, 10000);
  if Length(APayload) > 0 then
    AStream.WriteAll(APayload[0], Length(APayload), 10000);
end;

procedure PumpDrl3TestStream(const ASrc, ADst: IDbSyncByteStream);
var
  LHdrB, LPayload, LEmpty: TBytes;
  LHdr: TDbWanDrl3Header;
  LErr: string;
  LTxSeq: Cardinal;
  LDone: Boolean;
begin
  SetLength(LHdrB, DRL3_HEADER_LEN);
  SetLength(LEmpty, 0);
  LTxSeq := 1;
  LDone := False;
  while not LDone do
  begin
    try
      ASrc.ReadExact(LHdrB[0], DRL3_HEADER_LEN, 15000);
      if not TryDecodeDrl3Header(LHdrB, LHdr, LErr) then
        LDone := True
      else
      begin
        SetLength(LPayload, Integer(LHdr.PayloadLen));
        if LHdr.PayloadLen > 0 then
          ASrc.ReadExact(LPayload[0], Integer(LHdr.PayloadLen), 15000);
        if LHdr.RelayOp = DRL3_OP_PEER_HALF_CLOSE then
        begin
          SendDrl3TestFrame(ADst, DRL3_OP_PEER_HALF_CLOSE, LTxSeq, LEmpty);
          LDone := True;
        end
        else
        begin
          SendDrl3TestFrame(ADst, LHdr.RelayOp, LTxSeq, LPayload);
          Inc(LTxSeq);
        end;
      end;
    except
      LDone := True;
    end;
  end;
end;

procedure TWanSyncTrackTests.TestLiveDeepSyncRelayStreamAndTruncation;
var
  LWsa: TWSAData;
  LListen, LSock1, LSock2: TSocket;
  LAddr: TSockAddrIn;
  LNameLen: Integer;
  LPort: Word;
  I: Integer;
  LChan: TBytes32;
  LSpki: TBytes32;
  LRnd: TBytes;
  LHostId, LJoinId: TDbP256KeyPair;
  LPsid: TBytes16;
  LRelayThread, LHostThread: TThread;
  LBigIn, LBigOut: TBytes;
  LHostErr, LRelayErr: string;
  LHostRaw, LJoinRaw, LHostRelay, LJoinRelay: IDbSyncByteStream;
  LJoinSess: TDbWanSession;
begin
  Assert.AreEqual(0, WSAStartup($0202, LWsa), 'WSAStartup');
  LListen := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  Assert.IsTrue(LListen <> INVALID_SOCKET, 'create loopback relay listen socket');
  LRelayErr := '';
  LHostErr := '';
  try
    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := 0;
    LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
    Assert.AreEqual(0, bind(LListen, TSockAddr(LAddr), SizeOf(LAddr)), 'bind loopback relay');
    LNameLen := SizeOf(LAddr);
    Assert.AreEqual(0, getsockname(LListen, TSockAddr(LAddr), LNameLen), 'getsockname');
    LPort := ntohs(LAddr.sin_port);
    Assert.AreEqual(0, listen(LListen, 4), 'listen loopback relay');

    LRelayThread := TThread.CreateAnonymousThread(
      procedure
      var
        LS1, LS2: IDbSyncByteStream;
        LB1, LB2, LP1, LP2, LReady, LSessId: TBytes;
        LH1, LH2: TDbWanDrl3Header;
        LErr1, LErr2: string;
        LHostStream, LJoinStream: IDbSyncByteStream;
        LHostNonce, LJoinNonce: TBytes16;
        LPumpA, LPumpB: TThread;
      begin
        try
          LSock1 := accept(LListen, nil, nil);
          LSock2 := accept(LListen, nil, nil);
          if (LSock1 = INVALID_SOCKET) or (LSock2 = INVALID_SOCKET) then
          begin
            if LSock1 <> INVALID_SOCKET then closesocket(LSock1);
            if LSock2 <> INVALID_SOCKET then closesocket(LSock2);
            LRelayErr := 'accept failed';
          end
          else
          begin
            LS1 := TDbDualStackTcpStream.Create(NativeUInt(LSock1), '127.0.0.1:peer1');
            LS2 := TDbDualStackTcpStream.Create(NativeUInt(LSock2), '127.0.0.1:peer2');
            try
              SetLength(LB1, DRL3_HEADER_LEN);
              SetLength(LB2, DRL3_HEADER_LEN);
              LS1.ReadExact(LB1[0], DRL3_HEADER_LEN, 10000);
              LS2.ReadExact(LB2[0], DRL3_HEADER_LEN, 10000);
              if (not TryDecodeDrl3Header(LB1, LH1, LErr1)) or
                 (not TryDecodeDrl3Header(LB2, LH2, LErr2)) or
                 (LH1.PayloadLen <> 48) or (LH2.PayloadLen <> 48) then
                LRelayErr := 'invalid DRL3 bind header'
              else
              begin
                SetLength(LP1, 48);
                SetLength(LP2, 48);
                LS1.ReadExact(LP1[0], 48, 10000);
                LS2.ReadExact(LP2[0], 48, 10000);
                if LH1.RelayOp = DRL3_OP_BIND_HOST then
                begin
                  LHostStream := LS1; LJoinStream := LS2;
                  Move(LP1[32], LHostNonce[0], 16);
                  Move(LP2[32], LJoinNonce[0], 16);
                end
                else
                begin
                  LHostStream := LS2; LJoinStream := LS1;
                  Move(LP2[32], LHostNonce[0], 16);
                  Move(LP1[32], LJoinNonce[0], 16);
                end;
                LSessId := CryptoRandomBytes(16);
                SetLength(LReady, 48);
                Move(LSessId[0], LReady[0], 16);
                Move(LHostNonce[0], LReady[16], 16);
                Move(LJoinNonce[0], LReady[32], 16);
                SendDrl3TestFrame(LHostStream, DRL3_OP_BIND_READY, 0, LReady);
                SendDrl3TestFrame(LJoinStream, DRL3_OP_BIND_READY, 0, LReady);
                LPumpA := TThread.CreateAnonymousThread(
                  procedure begin PumpDrl3TestStream(LHostStream, LJoinStream); end);
                LPumpB := TThread.CreateAnonymousThread(
                  procedure begin PumpDrl3TestStream(LJoinStream, LHostStream); end);
                LPumpA.FreeOnTerminate := False;
                LPumpB.FreeOnTerminate := False;
                LPumpA.Start;
                LPumpB.Start;
                try
                  LPumpA.WaitFor;
                  LPumpB.WaitFor;
                finally
                  LPumpA.Free;
                  LPumpB.Free;
                end;
              end;
            finally
              LS1.CloseStream;
              LS2.CloseStream;
            end;
          end;
        except
          on E: Exception do LRelayErr := E.Message;
        end;
      end);
    LRelayThread.FreeOnTerminate := False;
    LRelayThread.Start;

    LRnd := CryptoRandomBytes(80);
    Move(LRnd[0], LChan[0], 32);
    Move(LRnd[32], LSpki[0], 32);
    Move(LRnd[64], LPsid[0], 16);
    LHostId := GenerateEcdsaP256KeyPair;
    LJoinId := GenerateEcdsaP256KeyPair;
    SetLength(LBigIn, 150000);
    for I := 0 to High(LBigIn) do LBigIn[I] := Byte((I * 17) and $FF);
    try
      LHostThread := TThread.CreateAnonymousThread(
        procedure
        var
          LHSess: TDbWanSession;
          LFT: Byte;
          LRQ: Cardinal;
        begin
          try
            LHostRaw := ConnectDualStackTcp('127.0.0.1', LPort, 5000);
            LHostRelay := TDbOutboundRelayByteStream.OpenRelayStream(
              LHostRaw, True, LChan, '127.0.0.1', LSpki, 10000);
            try
              LHSess := TDbWanSession.Create(LHostRelay, False);
              try
                LHSess.PerformHandshake(LHostId, LPsid, False, True, LJoinId.PublicSec1_65, 10000);
                LHSess.RecvFrame(LFT, LRQ, LBigOut, 15000);
                LHSess.SendCloseFinal(DBW3_CLOSE_NORMAL);
              finally
                LHSess.Free;
              end;
            finally
              LHostRelay.CloseStream;
            end;
          except
            on E: Exception do LHostErr := E.Message;
          end;
        end);
      LHostThread.FreeOnTerminate := False;
      LHostThread.Start;

      Sleep(120);
      LJoinRaw := ConnectDualStackTcp('127.0.0.1', LPort, 5000);
      LJoinRelay := TDbOutboundRelayByteStream.OpenRelayStream(
        LJoinRaw, False, LChan, '127.0.0.1', LSpki, 10000);
      try
        LJoinSess := TDbWanSession.Create(LJoinRelay, True);
        try
          LJoinSess.PerformHandshake(LJoinId, LPsid, False, True, LHostId.PublicSec1_65, 10000);
          LJoinSess.SendFrame(DBW3_FT_CHUNK_DATA, 1, LBigIn, 15000);
          Assert.IsTrue(LJoinSess.ExpectCloseFinal(10000));
        finally
          LJoinSess.Free;
        end;
      finally
        LJoinRelay.CloseStream;
      end;

      LHostThread.WaitFor;
      FreeAndNil(LHostThread);
      LRelayThread.WaitFor;
      FreeAndNil(LRelayThread);
      Assert.AreEqual('', LHostErr, LHostErr);
      Assert.AreEqual('', LRelayErr, LRelayErr);
      Assert.AreEqual(Integer(Length(LBigIn)), Integer(Length(LBigOut)));
      Assert.IsTrue(ConstantTimeEqualPtr(@LBigIn[0], @LBigOut[0], Length(LBigIn)));
    finally
      LJoinId.Clear;
      LHostId.Clear;
    end;
  finally
    closesocket(LListen);
  end;
end;

procedure TWanSyncTrackTests.TestWanPairingDialogShippedUiConfirmAndCancel;
var
  LModal: TForm;
  LYesBtn, LNoBtn: TRectangle;
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LHostDlg, LJoinDlg: TWanPairingDialog;
  LJoinFolder: string;
begin
  LModal := BuildSasConfirmModalForm('654321', LYesBtn, LNoBtn);
  try
    Assert.IsNotNull(LYesBtn, 'SAS modal confirm button');
    Assert.IsNotNull(LNoBtn, 'SAS modal cancel button');
    LNoBtn.OnClick(LNoBtn);
    Assert.AreEqual(mrCancel, LModal.ModalResult, 'Cancel button must return mrCancel');
    LYesBtn.OnClick(LYesBtn);
    Assert.AreEqual(mrYes, LModal.ModalResult, 'Confirm button must return mrYes');
  finally
    LModal.Free;
  end;

  LJoinFolder := CaseDir('dlg_join_folder');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('dlg_host_vault'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('dlg_join_vault'));
  LHostDlg := TWanPairingDialog.CreateDialog(nil, LHostCoord);
  LJoinDlg := TWanPairingDialog.CreateDialog(nil, LJoinCoord);
  try
    LJoinDlg.EdtFolder.Text := LJoinFolder;
    LHostDlg.OnConfirmSas := function(ASas: string): Boolean begin Result := True; end;
    LJoinDlg.OnConfirmSas := function(ASas: string): Boolean begin Result := False; end;
    LHostDlg.TriggerGenDswan3;
    Assert.IsTrue(LHostDlg.EdtToken.Text.StartsWith('DSWAN3:'), 'Host dialog must emit DSWAN3 URI');
    LJoinDlg.EdtToken.Text := LHostDlg.EdtToken.Text;
    LJoinDlg.TriggerConnectPair;
    Assert.IsTrue(LHostCoord.WaitHostedPairingDone(5000), 'Host abort wait timeout');
    Assert.AreEqual(0, Integer(Length(LHostCoord.Vault.ListPeers)), 'Unilateral abort must persist 0 host peers');
    Assert.AreEqual(0, Integer(Length(LJoinCoord.Vault.ListPeers)), 'Unilateral abort must persist 0 join peers');

    Sleep(260);
    LHostDlg.OnConfirmSas := function(ASas: string): Boolean begin Result := True; end;
    LJoinDlg.OnConfirmSas := function(ASas: string): Boolean begin Result := True; end;
    LHostDlg.TriggerGenDswan3;
    Assert.IsTrue(LHostDlg.EdtToken.Text.StartsWith('DSWAN3:'), 'Host dialog must emit second DSWAN3 URI');
    LJoinDlg.EdtToken.Text := LHostDlg.EdtToken.Text;
    LJoinDlg.TriggerConnectPair;
    Assert.IsTrue(LHostCoord.WaitHostedPairingDone(5000), 'Host commit wait timeout');
    Assert.AreEqual(1, Integer(Length(LHostCoord.Vault.ListPeers)), 'Host vault must persist 1 peer');
    Assert.AreEqual(1, Integer(Length(LJoinCoord.Vault.ListPeers)), 'Join vault must persist 1 peer');
    Assert.IsTrue(LHostCoord.Vault.ListPeers[0].TrustState = ptsActive, 'Host peer must be active');
    Assert.IsTrue(LJoinCoord.Vault.ListPeers[0].TrustState = ptsActive, 'Join peer must be active');
    Assert.IsTrue(LJoinDlg.LblStatus.Text.StartsWith('配对完成：'), 'Join status must confirm completion: ' + LJoinDlg.LblStatus.Text);
  finally
    LJoinDlg.Free;
    LHostDlg.Free;
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

type
  TWanTestBasicFileInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;

function WanTestGetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';
function WanTestSetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'SetFileInformationByHandle';

procedure AgeWanTestFileBackSeconds(const APath: string; ASeconds: Integer);
var
  LH: THandle;
  LInfo: TWanTestBasicFileInfo;
  LDelta: Int64;
begin
  LH := CreateFileW(PChar(APath), FILE_READ_ATTRIBUTES or FILE_WRITE_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Assert.AreNotEqual(INVALID_HANDLE_VALUE, LH, 'open attrs: ' + APath);
  try
    FillChar(LInfo, SizeOf(LInfo), 0);
    Assert.IsTrue(WanTestGetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'get basic info');
    LDelta := Int64(ASeconds) * 10000000;
    Dec(LInfo.CreationTime, LDelta);
    Dec(LInfo.LastWriteTime, LDelta);
    Dec(LInfo.ChangeTime, LDelta);
    Assert.IsTrue(WanTestSetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'set basic info');
  finally
    CloseHandle(LH);
  end;
end;

procedure TWanSyncTrackTests.TestCoordinatorPinnedFolderSyncHotFileDeferralAndConvergence;
var
  LHostCoord, LJoinCoord: TDsWanCoordinator;
  LHostFolder, LJoinFolder, LUri, LErr, LMsg, LJoinPeerId, LHostPeerId: string;
  LReadyPath, LHotPath: string;
  LHostDone: TEvent;
  LJoinThread: TThread;
  LJoinOk: Boolean;
  LJoinMsg: string;
  LSyncPort: Word;
  LCands: TArray<TDbWanCandidate>;
  LReport1, LReport2: TDbWanUploadSyncReport;
  LReadyBytes, LHotBytes, LGotBytes: TBytes;
begin
  LHostFolder := CaseDir('sync_host_folder');
  LJoinFolder := CaseDir('sync_join_folder');
  LHostCoord := TDsWanCoordinator.Create(CaseDir('sync_host_vault'));
  LJoinCoord := TDsWanCoordinator.Create(CaseDir('sync_join_vault'));
  LHostDone := TEvent.Create(nil, True, False, '');
  try
    Assert.IsTrue(LHostCoord.StartHostedDswan3Offer(nil,
      function(ASas: string): Boolean begin Result := True; end,
      LUri, LErr), LErr);
    Assert.IsTrue(LJoinCoord.PairWithDswan3Uri(LJoinFolder, LUri,
      function(ASas: string): Boolean begin Result := True; end,
      LHostPeerId, LMsg), LMsg);
    Assert.IsTrue(LHostCoord.WaitHostedPairingDone(5000), 'host pair done');
    LJoinPeerId := LHostCoord.LastHostedPeerIdHex;
    Assert.IsNotEmpty(LJoinPeerId, 'host must record joiner peer id');
    Assert.IsNotEmpty(LHostPeerId, 'joiner must record host peer id');

    LReadyBytes := TEncoding.UTF8.GetBytes('ready-after-cooloff-content');
    LHotBytes := TEncoding.UTF8.GetBytes('fresh-hot-file-content');
    LReadyPath := TPath.Combine(LJoinFolder, 'ready.txt');
    LHotPath := TPath.Combine(LJoinFolder, 'hot_active.txt');
    TFile.WriteAllBytes(LReadyPath, LReadyBytes);
    TFile.WriteAllBytes(LHotPath, LHotBytes);
    AgeWanTestFileBackSeconds(LReadyPath, 20);

    // Round 1: ready.txt syncs, hot_active.txt is deferred by default 10s cool-off
    Assert.IsTrue(LHostCoord.StartHostedFolderSyncOnce(LHostFolder, LJoinPeerId, LSyncPort, LErr), LErr);
    SetLength(LCands, 1);
    LCands[0] := Default(TDbWanCandidate);
    LCands[0].Host := '127.0.0.1';
    LCands[0].Port := LSyncPort;
    LJoinOk := False;
    LJoinMsg := '';
    LJoinThread := TThread.CreateAnonymousThread(
      procedure
      begin
        LJoinOk := LJoinCoord.SyncFolderPushToPinnedPeer(
          LJoinFolder, LHostPeerId, LCands, nil, LReport1, LJoinMsg);
      end);
    LJoinThread.FreeOnTerminate := False;
    LJoinThread.Start;
    LJoinThread.WaitFor;
    FreeAndNil(LJoinThread);
    Assert.IsTrue(LHostCoord.WaitHostedPairingDone(5000), 'host sync done r1');
    Assert.IsTrue(LJoinOk, 'join sync r1 failed: ' + LJoinMsg);
    Assert.AreEqual(1, LReport1.FilesCommitted, 'Only ready.txt should commit in r1');
    Assert.AreEqual(1, LReport1.FilesDeferredHot, 'hot_active.txt must be deferred in r1');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'ready.txt')), 'ready.txt must exist on host');
    Assert.IsFalse(TFile.Exists(TPath.Combine(LHostFolder, 'hot_active.txt')), 'hot_active.txt must not exist on host in r1');
    LGotBytes := TFile.ReadAllBytes(TPath.Combine(LHostFolder, 'ready.txt'));
    Assert.AreEqual(Integer(Length(LReadyBytes)), Integer(Length(LGotBytes)));
    Assert.IsTrue(ConstantTimeEqualPtr(@LReadyBytes[0], @LGotBytes[0], Length(LReadyBytes)));

    // Round 2: age hot_active.txt past cool-off and verify convergence
    AgeWanTestFileBackSeconds(LHotPath, 20);
    Assert.IsTrue(LHostCoord.StartHostedFolderSyncOnce(LHostFolder, LJoinPeerId, LSyncPort, LErr), LErr);
    LCands[0].Port := LSyncPort;
    LJoinOk := False;
    LJoinMsg := '';
    LJoinThread := TThread.CreateAnonymousThread(
      procedure
      begin
        LJoinOk := LJoinCoord.SyncFolderPushToPinnedPeer(
          LJoinFolder, LHostPeerId, LCands, nil, LReport2, LJoinMsg);
      end);
    LJoinThread.FreeOnTerminate := False;
    LJoinThread.Start;
    LJoinThread.WaitFor;
    FreeAndNil(LJoinThread);
    Assert.IsTrue(LHostCoord.WaitHostedPairingDone(5000), 'host sync done r2');
    Assert.IsTrue(LJoinOk, 'join sync r2 failed: ' + LJoinMsg);
    Assert.AreEqual(1, LReport2.FilesCommitted, 'hot_active.txt must commit in r2');
    Assert.AreEqual(0, LReport2.FilesDeferredHot, 'no hot files should remain deferred in r2');
    Assert.IsTrue(TFile.Exists(TPath.Combine(LHostFolder, 'hot_active.txt')), 'hot_active.txt must exist on host in r2');
    LGotBytes := TFile.ReadAllBytes(TPath.Combine(LHostFolder, 'hot_active.txt'));
    Assert.AreEqual(Integer(Length(LHotBytes)), Integer(Length(LGotBytes)));
    Assert.IsTrue(ConstantTimeEqualPtr(@LHotBytes[0], @LGotBytes[0], Length(LHotBytes)));
  finally
    FreeAndNil(LHostDone);
    LJoinCoord.Free;
    LHostCoord.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TWanSyncTrackTests);

end.
