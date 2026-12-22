unit TestHighPerfIndexE2E;

{*******************************************************************************
  DS-WP1B Live End-to-End Hyper-V VM Gate for DeepIndexSvc (Tier-1 NTFS USN)

  Executed inside HyperVTester VM via deepsync.gui.gate.v1.
  Covers:
    1. Zero-UAC cold start on Tier-0 (service absent)
    2. Enable High-Perf service via scripts\enable-highperf-uac.cmd --no-pause
    3. Wait for C:\ volume vsReady / vsDegradedPartial + hello handshake
    4. 10,000 real NTFS files initial ScanTree baseline into SQLite staging
    5. Live USN add / modify / delete + sub-second Changes/ReconcileScopes sync
    6. Zero-change incremental fast path
    7. Uninstall via scripts\disable-highperf-uac.cmd --no-pause --purge-data
       and seamless Tier-0 fallback preserving 100% baseline accuracy
*******************************************************************************}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.IndexClient,
  uSyncDatabase,
  uSyncBaselineReconciler,
  uSyncHighPerfEngine;

type
  [TestFixture]
  TTestHighPerfIndexE2E = class
  public
    [Test]
    procedure Test_DeepIndexSvc_RealNtfs_10k_Usn_And_UninstallFallback;
  end;

implementation

function FormatCompletenessReasons(const AReasons: TDbFsCompletenessReasons): string;
var
  R: TDbFsCompletenessReason;
begin
  Result := '';
  for R := Low(TDbFsCompletenessReason) to High(TDbFsCompletenessReason) do
    if R in AReasons then
    begin
      if Result <> '' then
        Result := Result + ',';
      Result := Result + FsCompletenessReasonToStr(R);
    end;
end;

function RunProcessCapture(const AExePath, AArgs, AWorkDir: string;
  ATimeoutMs: DWORD; out AOutputText: string; out AExitCode: DWORD): Boolean;
var
  SA: TSecurityAttributes;
  ReadPipe, WritePipe: THandle;
  SI: TStartupInfoW;
  PI: TProcessInformation;
  Cmd: string;
  Buf: array[0..4095] of AnsiChar;
  Got: DWORD;
  SB: TStringBuilder;
  WaitRes: DWORD;
begin
  Result := False;
  AOutputText := '';
  AExitCode := 999;
  SA := System.Default(TSecurityAttributes);
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  if CreatePipe(ReadPipe, WritePipe, @SA, 0) then
  begin
    SetHandleInformation(ReadPipe, HANDLE_FLAG_INHERIT, 0);
    SI := System.Default(TStartupInfoW);
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESTDHANDLES;
    SI.hStdOutput := WritePipe;
    SI.hStdError := WritePipe;
    PI := System.Default(TProcessInformation);
    Cmd := '"' + AExePath + '" ' + AArgs;
    UniqueString(Cmd);
    if CreateProcessW(nil, PWideChar(Cmd), nil, nil, True, CREATE_NO_WINDOW,
       nil, PWideChar(AWorkDir), SI, PI) then
    begin
      CloseHandle(WritePipe);
      SB := TStringBuilder.Create;
      try
        while ReadFile(ReadPipe, Buf[0], SizeOf(Buf) - 1, Got, nil) and (Got > 0) do
        begin
          Buf[Got] := #0;
          SB.Append(string(UTF8String(AnsiString(PAnsiChar(@Buf[0])))));
        end;
        WaitRes := WaitForSingleObject(PI.hProcess, ATimeoutMs);
        if WaitRes = WAIT_OBJECT_0 then
        begin
          GetExitCodeProcess(PI.hProcess, AExitCode);
          Result := True;
        end
        else
          AExitCode := WAIT_TIMEOUT;
        AOutputText := SB.ToString;
      finally
        SB.Free;
        CloseHandle(PI.hThread);
        CloseHandle(PI.hProcess);
        CloseHandle(ReadPipe);
      end;
    end
    else
    begin
      CloseHandle(WritePipe);
      CloseHandle(ReadPipe);
    end;
  end;
end;

function LocateVmAsset(const ARelCandidates: TArray<string>): string;
var
  ExeDir, Rel, Candidate: string;
begin
  Result := '';
  ExeDir := ExtractFilePath(ParamStr(0));
  for Rel in ARelCandidates do
  begin
    Candidate := TPath.GetFullPath(TPath.Combine(ExeDir, Rel));
    if (TFile.Exists(Candidate) or TDirectory.Exists(Candidate)) and (Result = '') then
      Result := Candidate;
  end;
end;

function BucketRel(AIdx: Integer): string;
begin
  Result := Format('b_%3.3d\f_%5.5d.txt', [AIdx div 500, AIdx]);
end;

procedure WriteTinyFiles(const ARoot: string; AStartIdx, AEndIdx: Integer);
var
  I: Integer;
  Full, Dir: string;
  Fs: TFileStream;
  B: Byte;
begin
  B := Ord('d');
  for I := AStartIdx to AEndIdx do
  begin
    Full := TPath.Combine(ARoot, BucketRel(I));
    Dir := TPath.GetDirectoryName(Full);
    if not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    Fs := TFileStream.Create(Full, fmCreate);
    try
      Fs.Write(B, 1);
    finally
      Fs.Free;
    end;
  end;
end;

procedure TTestHighPerfIndexE2E.Test_DeepIndexSvc_RealNtfs_10k_Usn_And_UninstallFallback;
const
  TOTAL_FILES = 10000;
var
  SvcExe, ScriptsDir, EnableCmd, DisableCmd, ComSpec: string;
  TempDir, SrcRoot, DBPath, PfDir, DataDir, OutTxt, StatusTxt: string;
  SavedRoot, SavedDigest: string;
  DB: TSyncDatabase;
  TaskRec: uSyncDatabase.TSyncTask;
  TaskID, I: Integer;
  Provider: ISyncFastIndexProvider;
  Client: IDbFsIndexClient;
  HRes: TDbFsHelloResponse;
  Caps: TSyncFastIndexCapabilities;
  Req: TBaselineReconcileRequest;
  Res: TBaselineReconcileResult;
  SavedCursor: TDbFsCursor;
  PollRes: TSyncFastChangesResult;
  Events: TStringList;
  Ec: DWORD;
  Deadline, T0, ElapsedMs: UInt64;
  VolReady, SawChanges: Boolean;
begin
  SvcExe := LocateVmAsset(TArray<string>.Create(
    '..\DeepIndexSvc.exe',
    '..\..\DeepIndexSvc.exe',
    'DeepIndexSvc.exe',
    '..\..\..\DeepBase\BuildOutput\index-service\DeepIndexSvc.exe'));
  ScriptsDir := LocateVmAsset(TArray<string>.Create(
    '..\..\..\scripts',
    '..\..\scripts',
    'scripts'));
  Assert.IsTrue((SvcExe <> '') and TFile.Exists(SvcExe),
    'DeepIndexSvc.exe must be staged in VM artifacts');
  Assert.IsTrue((ScriptsDir <> '') and TDirectory.Exists(ScriptsDir),
    'scripts dir must be staged in VM artifacts');

  EnableCmd := TPath.Combine(ScriptsDir, 'enable-highperf-uac.cmd');
  DisableCmd := TPath.Combine(ScriptsDir, 'disable-highperf-uac.cmd');
  Assert.IsTrue(TFile.Exists(EnableCmd), 'enable-highperf-uac.cmd missing');
  Assert.IsTrue(TFile.Exists(DisableCmd), 'disable-highperf-uac.cmd missing');

  ComSpec := GetEnvironmentVariable('ComSpec');
  if ComSpec = '' then
    ComSpec := 'C:\Windows\System32\cmd.exe';

  TempDir := TPath.Combine(TPath.GetTempPath, 'dshpe2e_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  SrcRoot := TPath.Combine(TempDir, 'src10k');
  DBPath := TPath.Combine(TempDir, 'e2e.sqlite');
  ForceDirectories(SrcRoot);

  // Clean starting state before cold-start test
  RunProcessCapture(ComSpec, '/c ""' + DisableCmd + '" --no-pause --purge-data"', ScriptsDir, 60000, OutTxt, Ec);

  DB := TSyncDatabase.Create(DBPath);
  Events := TStringList.Create;
  try
    Assert.IsTrue(DB.Connect, 'E2E SQLite connect failed');
    TaskRec := Default(uSyncDatabase.TSyncTask);
    TaskRec.Name := 'e2e_10k_tier1';
    TaskRec.SourcePath := SrcRoot;
    TaskRec.TargetPath := SrcRoot;
    TaskRec.IsEnabled := False;
    TaskRec.UseHashComparison := False;
    TaskID := DB.CreateSyncTask(TaskRec);
    Assert.IsTrue(TaskID > 0, 'CreateSyncTask failed');

    Provider := CreateDefaultHighPerfProvider(ScriptsDir);

    // 1. Zero-UAC cold start on Tier-0 (service absent)
    Caps := Provider.ProbeCapabilities(SrcRoot);
    Assert.IsTrue(Caps.EffectiveMode = semStandardTier0,
      'Cold start without service must stay semStandardTier0');
    WriteTinyFiles(SrcRoot, 0, 99);
    Req := Default(TBaselineReconcileRequest);
    Req.Database := DB;
    Req.TaskID := TaskID;
    Req.SourcePath := SrcRoot;
    Req.FullSnapshot := True;
    Req.HighPerfProvider := Provider;
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsFalse(Res.UsedHighPerfTier1, 'Cold start must run on Tier-0');
    Assert.AreEqual<Integer>(100, DB.GetFileStateCount(TaskID), 'Tier-0 cold start must index 100 files');

    // 2. Materialize 10,000 real NTFS files before enabling service
    WriteTinyFiles(SrcRoot, 100, TOTAL_FILES - 1);

    // 3. Install & start DeepBaseFsIndexSvc via enable-highperf-uac.cmd
    Assert.IsTrue(RunProcessCapture(ComSpec, '/c ""' + EnableCmd + '" --no-pause"', ScriptsDir, 90000, OutTxt, Ec)
      and (Ec = 0),
      Format('enable-highperf-uac.cmd failed (ec=%d): %s', [Ec, Trim(OutTxt)]));
    Assert.IsTrue(RunProcessCapture(SvcExe, '--status', ExtractFileDir(SvcExe), 15000, StatusTxt, Ec)
      and SameText(Trim(StatusTxt), 'running'),
      'DeepBaseFsIndexSvc status must be running, got: ' + Trim(StatusTxt));
    PfDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramFiles')) + 'DeepBase\IndexSvc';
    Assert.IsTrue(TFile.Exists(TPath.Combine(PfDir, 'DeepIndexSvc.exe')),
      'Protected DeepIndexSvc.exe must exist in Program Files');

    // 4. Wait for live C:\ volume index readiness
    Client := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
    VolReady := False;
    Deadline := GetTickCount64 + 210000;
    while (GetTickCount64 < Deadline) and (not VolReady) do
    begin
      HRes := Client.Hello(TDbFsHelloRequest.Default('DeepSyncE2E'));
      if HRes.Ok then
      begin
        for I := 0 to High(HRes.Volumes) do
          if SameText(IncludeTrailingPathDelimiter(HRes.Volumes[I].DriveRoot),
             IncludeTrailingPathDelimiter(ExtractFileDrive(SrcRoot))) and
             (HRes.Volumes[I].State in [vsReady, vsDegradedPartial]) then
            VolReady := True;
      end;
      if not VolReady then
        Sleep(500);
    end;
    Client := nil;
    Assert.IsTrue(VolReady, 'Live NTFS volume did not reach vsReady/vsDegradedPartial within 210s');

    Caps := Provider.ProbeCapabilities(SrcRoot);
    Assert.IsTrue(Caps.EffectiveMode = semHighPerfNtfsTier1,
      'Effective mode must become semHighPerfNtfsTier1 once service is ready: ' + Caps.DiagnosticNote);

    // 5. Initial 10,000-file Tier-1 ScanTree seed into SQLite staging
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsTrue(Res.UsedHighPerfTier1, '10k seed must use Tier-1 ScanTree');
    Assert.IsTrue(Res.Status = TScanCompletionStatus.scComplete, '10k seed must complete');
    Assert.IsTrue(Res.SafeForReconcile, '10k seed must be SafeForReconcile');
    Assert.AreEqual<Integer>(TOTAL_FILES, DB.GetFileStateCount(TaskID),
      '10k Tier-1 seed must persist exactly 10000 rows');
    Assert.AreEqual<Integer>(0, TSyncBaselineReconciler.GetStagingCount(DB, TaskID),
      'Staging table must be empty after 10k commit');
    Assert.IsTrue(TSyncBaselineReconciler.LoadIndexCursor(DB, TaskID, SavedRoot, SavedCursor, SavedDigest),
      'Index cursor must be persisted after 10k seed');
    Assert.IsTrue((SavedDigest <> '') and (SavedCursor.PolicyDigest = SavedDigest),
      Format('PolicyDigest must round-trip non-empty (expected=%s, got=%s)',
        [SavedDigest, SavedCursor.PolicyDigest]));

    // 6. Live NTFS USN mutations (add, modify, delete) in b_005
    TFile.WriteAllText(TPath.Combine(SrcRoot, 'b_005\e2e_added.txt'), 'hello usn', TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(SrcRoot, 'b_005\f_02500.txt'), 'modified payload 123456', TEncoding.UTF8);
    TFile.SetLastWriteTime(TPath.Combine(SrcRoot, 'b_005\f_02500.txt'), IncSecond(Now, 5));
    TFile.Delete(TPath.Combine(SrcRoot, 'b_005\f_02501.txt'));

    // Wait briefly for USN tail thread to ingest mutations before timing reconciler
    SawChanges := False;
    Deadline := GetTickCount64 + 10000;
    while (GetTickCount64 < Deadline) and (not SawChanges) do
    begin
      PollRes := Provider.QueryChanges(SrcRoot, SavedCursor, 1024, SavedDigest);
      if PollRes.ResyncRequired then
      begin
        Client := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(False));
        HRes := Client.Hello(TDbFsHelloRequest.Default('DeepSyncE2EDiag'));
        Client := nil;
        Assert.Fail(Format(
          'ResyncRequired=True: Ok=%d Err=%s ErrMsg=%s RootChg=%d Safe=%d Reasons=[%s] Ev=%d Scopes=%d | ' +
          'Saved(vol=%s epoch=%s seq=%u ctx=%s pd=%s digest=%s) | ' +
          'Out(epoch=%s seq=%u ctx=%s pd=%s) | Hello(ok=%d epoch=%s ctx=%s)',
          [Ord(PollRes.Ok), FsErrorReasonToStr(PollRes.ErrorReason), PollRes.ErrorMessage,
           Ord(PollRes.RootIdentityChanged), Ord(PollRes.SafeForReconcile),
           FormatCompletenessReasons(PollRes.CompletenessReasons),
           Length(PollRes.Events), Length(PollRes.ReconcileScopes),
           SavedCursor.VolumeGuid, SavedCursor.ChangeLogEpochGuid, SavedCursor.Seq,
           SavedCursor.CallerVisibilityContextId, SavedCursor.PolicyDigest, SavedDigest,
           PollRes.Cursor.ChangeLogEpochGuid, PollRes.Cursor.Seq,
           PollRes.Cursor.CallerVisibilityContextId, PollRes.Cursor.PolicyDigest,
           Ord(HRes.Ok), HRes.ChangeLogEpochGuid, HRes.CallerVisibilityContextId]));
      end;
      if PollRes.Ok and (Length(PollRes.Events) >= 3) and (Length(PollRes.ReconcileScopes) > 0) then
        SawChanges := True
      else
        Sleep(250);
    end;
    Assert.IsTrue(SawChanges, 'USN tail did not surface add/modify/delete events within 10s');

    Req.FullSnapshot := False;
    Req.Callback :=
      procedure(const AAction, AAbsPath: string; ASize: Int64;
        AMtime: TDateTime; const AHash, AFromPath: string)
      begin
        Events.Add(AAction + '|' + LowerCase(ExtractRelativePath(IncludeTrailingPathDelimiter(SrcRoot), AAbsPath)));
      end;
    T0 := GetTickCount64;
    Res := TSyncBaselineReconciler.Execute(Req);
    ElapsedMs := GetTickCount64 - T0;
    Assert.IsTrue(Res.UsedHighPerfTier1, 'Incremental sync must use Tier-1');
    Assert.IsTrue(Res.UsedIncrementalChanges, 'Incremental sync must use USN Changes()');
    Assert.IsTrue(Res.Status = TScanCompletionStatus.scComplete, 'Incremental sync must complete');
    Assert.IsTrue(Res.SafeForReconcile, 'Incremental sync must be SafeForReconcile');
    Assert.AreEqual<Integer>(1, Res.AddedCount, 'Expected exactly 1 added event');
    Assert.AreEqual<Integer>(1, Res.ModifiedCount, 'Expected exactly 1 modified event');
    Assert.AreEqual<Integer>(1, Res.DeletedCount, 'Expected exactly 1 deleted event');
    Assert.IsTrue(Events.IndexOf('added|b_005\e2e_added.txt') >= 0, 'Missing added event');
    Assert.IsTrue(Events.IndexOf('modified|b_005\f_02500.txt') >= 0, 'Missing modified event');
    Assert.IsTrue(Events.IndexOf('deleted|b_005\f_02501.txt') >= 0, 'Missing deleted event');
    Assert.AreEqual<Integer>(TOTAL_FILES, DB.GetFileStateCount(TaskID), '10k count stays exact after +1/-1');
    Assert.IsTrue(ElapsedMs < 5000, Format('Incremental USN reconcile too slow: %d ms', [ElapsedMs]));
    System.Writeln(Format('[DS-WP1B E2E] 10k USN incremental reconcile elapsed: %d ms (scopes=%d)',
      [ElapsedMs, Res.ReconciledScopeCount]));

    // 7. Zero-change fast path
    Events.Clear;
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsTrue(Res.UsedHighPerfTier1 and Res.UsedIncrementalChanges, 'No-op must use Tier-1 Changes()');
    Assert.AreEqual<Integer>(0, Events.Count, 'No-op incremental must emit 0 events');

    // 8. Clean uninstall + seamless fallback to Tier-0
    Assert.IsTrue(RunProcessCapture(ComSpec, '/c ""' + DisableCmd + '" --no-pause --purge-data"', ScriptsDir, 60000, OutTxt, Ec)
      and (Ec = 0),
      Format('disable-highperf-uac.cmd failed (ec=%d): %s', [Ec, Trim(OutTxt)]));
    RunProcessCapture(SvcExe, '--status', ExtractFileDir(SvcExe), 15000, StatusTxt, Ec);
    Assert.IsTrue(SameText(Trim(StatusTxt), 'not_installed'),
      'Service must be not_installed after uninstall, got: ' + Trim(StatusTxt));
    DataDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramData')) + 'DeepBase\IndexSvc';
    Assert.IsFalse(TDirectory.Exists(PfDir), 'ProgramFiles DeepBase\IndexSvc must be deleted');
    Assert.IsFalse(TDirectory.Exists(DataDir), 'ProgramData DeepBase\IndexSvc must be deleted with --purge-data');

    TFile.WriteAllText(TPath.Combine(SrcRoot, 'b_000\after_uninstall.txt'), 'tier0 fallback', TEncoding.UTF8);
    Events.Clear;
    Res := TSyncBaselineReconciler.Execute(Req);
    Assert.IsFalse(Res.UsedHighPerfTier1, 'Post-uninstall must seamlessly fall back to Tier-0');
    Assert.IsTrue(Res.Status = TScanCompletionStatus.scComplete, 'Tier-0 post-uninstall scan must complete');
    Assert.AreEqual<Integer>(1, Res.AddedCount, 'Tier-0 fallback must detect after_uninstall.txt');
    Assert.AreEqual<Integer>(TOTAL_FILES + 1, DB.GetFileStateCount(TaskID), 'Post-uninstall count must be 10001');
  finally
    RunProcessCapture(ComSpec, '/c ""' + DisableCmd + '" --no-pause --purge-data"', ScriptsDir, 60000, OutTxt, Ec);
    Events.Free;
    DB.Free;
    try
      if TDirectory.Exists(TempDir) then
        TDirectory.Delete(TempDir, True);
    except
    end;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHighPerfIndexE2E);

end.
