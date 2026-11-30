unit TestSyncthingManagement;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.IOUtils, System.Generics.Collections, System.Variants, System.Classes,
  Xml.XMLIntf, Xml.XMLDoc,
  uSyncthingModels, uSyncthingAPI, uSyncthingProcess, uTaskManager,
  uNewRemoteTaskForm, uTaskContracts, uLogger
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.Winsock2
  {$ENDIF};

function FindBundledSyncthingExe: string;
function AcquireFreeTcpPort: Word;
procedure DeleteTreeWithRetry(const APath: string; AAttempts: Integer = 5);

type
  [TestFixture, Category('SyncthingIntegration')]
  TTestSyncthingManagement = class
  private
    procedure ConfigureQuietLogger;
  public
    [Test]
    procedure Test_LoadApiKey_FromConfiguredConfigPath;

    [Test]
    procedure Test_LoadApiKey_FromConfigXmlFilePath;

    [Test]
    procedure Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;

    [Test]
    procedure Test_GetDevices_FallsBack_WhenConfigPathPointsToConfigXmlFile;

    [Test]
    procedure Test_SyncthingProcess_DoesNotOwnProcessByDefault;

    [Test]
    procedure Test_SyncthingProcess_IsSupported_MatchesPlatform;

    [Test]
    procedure Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath;

    [Test]
    procedure Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig;
  end;

implementation

function FindBundledSyncthingExe: string;
var
  StartDir: string;
  I: Integer;
  Candidate: string;
begin
  // Mirror TSyncthingProcess.FindSyncthing: <dir>\syncthing\syncthing.exe then
  // <dir>\syncthing.exe, walking up the exe directory. The Debug build lands in
  // bin\Win64\Debug while the bundled payload stays at bin\syncthing.
  StartDir := TPath.GetDirectoryName(ParamStr(0));
  for I := 0 to 5 do
  begin
    Candidate := TPath.Combine(TPath.Combine(StartDir, 'syncthing'), 'syncthing.exe');
    if TFile.Exists(Candidate) then
      Exit(Candidate);
    Candidate := TPath.Combine(StartDir, 'syncthing.exe');
    if TFile.Exists(Candidate) then
      Exit(Candidate);
    if StartDir = '' then
      Break;
    StartDir := ExtractFileDir(StartDir);
  end;

  Candidate := TPath.Combine(TDirectory.GetCurrentDirectory, 'syncthing\syncthing.exe');
  if TFile.Exists(Candidate) then
    Exit(Candidate);
  Candidate := TPath.Combine(TDirectory.GetCurrentDirectory, 'bin\Win64\Release\syncthing\syncthing.exe');
  if TFile.Exists(Candidate) then
    Exit(Candidate);

  Result := '';
end;

function CreateIsolatedSyncthingExe(const ASourceExe, ADataPath: string): string;
var
  BinDir: string;
begin
  BinDir := TPath.Combine(ADataPath, 'syncthing-bin');
  TDirectory.CreateDirectory(BinDir);
  Result := TPath.Combine(BinDir, 'syncthing.exe');
  TFile.Copy(ASourceExe, Result, True);
end;

function AcquireFreeTcpPort: Word;
{$IFDEF MSWINDOWS}
var
  WSAData: TWSAData;
  Sock: TSocket;
  Addr: TSockAddrIn;
  AddrLen: Integer;
begin
  Result := 0;
  if WSAStartup(MAKEWORD(2, 2), WSAData) <> 0 then
    raise Exception.Create('WSAStartup failed while reserving a test port');
  try
    Sock := Winapi.Winsock2.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if Sock = INVALID_SOCKET then
      raise Exception.Create('socket creation failed while reserving a test port');
    try
      FillChar(Addr, SizeOf(Addr), 0);
      Addr.sin_family := AF_INET;
      Addr.sin_addr.S_addr := inet_addr('127.0.0.1');
      Addr.sin_port := 0;
      if bind(Sock, TSockAddr(Addr), SizeOf(Addr)) <> 0 then
        raise Exception.Create('bind failed while reserving a test port');
      AddrLen := SizeOf(Addr);
      if getsockname(Sock, TSockAddr(Addr), AddrLen) <> 0 then
        raise Exception.Create('getsockname failed while reserving a test port');
      Result := ntohs(Addr.sin_port);
    finally
      closesocket(Sock);
    end;
  finally
    WSACleanup;
  end;
end;
{$ELSE}
begin
  Result := 8384;
end;
{$ENDIF}

function GetRecentLogText: string;
var
  Entries: TArray<TLogEntry>;
  Entry: TLogEntry;
  Parts: TStringBuilder;
begin
  Entries := Logger.GetMemoryLog;
  Parts := TStringBuilder.Create;
  try
    for Entry in Entries do
    begin
      if Parts.Length > 0 then
        Parts.Append(' | ');
      Parts.Append(Entry.Message);
    end;
    Result := Parts.ToString;
  finally
    Parts.Free;
  end;
end;

// syncthing 的父进程之外还会 re-exec 一个同命令行的子进程，两个都加载着
// DataPath\syncthing-bin\syncthing.exe。Manager.Free 走的是 REST /rest/system/shutdown
// 优雅关闭，实测会把这父子两个一起收掉；但只要有任何一个活着，下面的目录删除必然
// 失败。所以删除带重试，并且最后断言目录真的没了 —— 孤儿进程从"静默漏水"变成红灯。
procedure DeleteTreeWithRetry(const APath: string; AAttempts: Integer);
var
  I: Integer;
begin
  for I := 1 to AAttempts do
  begin
    if not TDirectory.Exists(APath) then
      Exit;
    try
      TDirectory.Delete(APath, True);
      if not TDirectory.Exists(APath) then
        Exit;
    except
      // syncthing 退出是异步的，句柄释放需要一点时间
    end;
    Sleep(300);
  end;
end;

function TryReadFolderFromConfig(const AConfigPath, AFolderID: string;
  out APaused: Boolean; out AFolderPath: string): Boolean;
var
  Doc: IXMLDocument;
  Root, Node, PausedNode: IXMLNode;
  PausedValue: string;
  I: Integer;
begin
  Result := False;
  APaused := False;
  AFolderPath := '';

  if not TFile.Exists(TPath.Combine(AConfigPath, 'config.xml')) then
    Exit(False);

  Doc := TXMLDocument.Create(nil);
  Doc.Active := True;
  Doc.LoadFromFile(TPath.Combine(AConfigPath, 'config.xml'));
  Root := Doc.DocumentElement;
  if not Assigned(Root) then
    Exit(False);

  for I := 0 to Root.ChildNodes.Count - 1 do
  begin
    Node := Root.ChildNodes[I];
    if SameText(Node.NodeName, 'folder') and SameText(VarToStr(Node.Attributes['id']), AFolderID) then
    begin
      AFolderPath := VarToStr(Node.Attributes['path']);
      PausedValue := VarToStr(Node.Attributes['paused']);
      if PausedValue = '' then
      begin
        PausedNode := Node.ChildNodes.FindNode('paused');
        if Assigned(PausedNode) then
          PausedValue := Trim(PausedNode.Text);
      end;
      APaused := SameText(PausedValue, 'true');
      Exit(True);
    end;
  end;
end;

procedure TTestSyncthingManagement.ConfigureQuietLogger;
var
  L: TLogger;
begin
  L := Logger;
  L.CloseLogFile;
  L.Targets := [ltMemory];
  L.AsyncEnabled := False;
  L.ClearMemoryLog;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_FromConfiguredConfigPath;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'DeepSync_SyncthingApi_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui><ApiKey> test-key-123 </ApiKey></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := TempDir;
      Api.ApiKey := '';

      Assert.IsTrue(Api.LoadApiKey, 'LoadApiKey should succeed when config.xml exists');
      Assert.AreEqual('test-key-123', Api.ApiKey, 'ApiKey should be trimmed and loaded from config.xml');
    finally
      Api.Free;
    end;
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_FromConfigXmlFilePath;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'DeepSync_SyncthingApiFile_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui><ApiKey> file-key-456 </ApiKey></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := ConfigFile;
      Api.ApiKey := '';

      Assert.IsTrue(Api.LoadApiKey,
        'LoadApiKey should succeed when ConfigPath points directly to config.xml');
      Assert.AreEqual('file-key-456', Api.ApiKey,
        'ApiKey should be trimmed and loaded from the config.xml file path');
    finally
      Api.Free;
    end;
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestSyncthingManagement.Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'DeepSync_SyncthingMissing_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<configuration><gui></gui></configuration>',
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create;
    try
      Api.ConfigPath := TempDir;
      Api.ApiKey := '';

      Assert.IsFalse(Api.LoadApiKey, 'LoadApiKey should fail when config.xml has no api key');
      Assert.AreEqual('', Api.ApiKey, 'ApiKey should remain empty when api key is missing');
    finally
      Api.Free;
    end;
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestSyncthingManagement.Test_GetDevices_FallsBack_WhenConfigPathPointsToConfigXmlFile;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
  Devices: TObjectList<TSTDevice>;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'DeepSync_SyncthingDevicesFile_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    ConfigFile := TPath.Combine(TempDir, 'config.xml');
    TFile.WriteAllText(ConfigFile,
      '<?xml version="1.0" encoding="utf-8"?>' + sLineBreak +
      '<configuration>' + sLineBreak +
      '  <device id="device-file" name="Config Device">' + sLineBreak +
      '    <address>relay://127.0.0.1:23067/?insecure=1</address>' + sLineBreak +
      '  </device>' + sLineBreak +
      '</configuration>' + sLineBreak,
      TEncoding.UTF8);

    Api := TSyncthingAPI.Create('http://127.0.0.1:1', 'test-key');
    try
      Api.ConfigPath := ConfigFile;
      Devices := Api.GetDevices;

      Assert.AreEqual<Integer>(1, Devices.Count,
        'GetDevices should fall back to config.xml when ConfigPath points to the file itself');
      Assert.AreEqual('device-file', Devices[0].DeviceID,
        'Device id should come from config.xml file fallback');
      Assert.AreEqual('Config Device', Devices[0].Name,
        'Device name should come from config.xml file fallback');
      Assert.AreEqual('relay://127.0.0.1:23067/?insecure=1', Devices[0].Addresses[0],
        'Device address should come from config.xml file fallback');
    finally
      Api.Free;
    end;
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_DoesNotOwnProcessByDefault;
var
  Proc: TSyncthingProcess;
begin
  Proc := TSyncthingProcess.Create;
  try
    Assert.IsFalse(Proc.OwnsProcess, 'Fresh process manager should not claim ownership before Start');
  finally
    Proc.Free;
  end;
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_IsSupported_MatchesPlatform;
begin
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TSyncthingProcess.IsSupported, 'Windows build should expose Syncthing process management');
  {$ELSE}
  Assert.IsFalse(TSyncthingProcess.IsSupported,
    'Non-Windows build should expose explicit degraded Syncthing process management');
  {$ENDIF}
end;

procedure TTestSyncthingManagement.Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath;
var
  TempDir: string;
  SyncthingExe: string;
  IsolatedSyncthingExe: string;
  Proc: TSyncthingProcess;
begin
  {$IFNDEF MSWINDOWS}
  Assert.IsFalse(TSyncthingProcess.IsSupported,
    'Non-Windows build keeps Syncthing path resolution compile-safe via explicit degraded behavior');
  Exit;
  {$ENDIF}

  SyncthingExe := FindBundledSyncthingExe;
  Assert.IsTrue(TFile.Exists(SyncthingExe),
    'bundled syncthing.exe should be discoverable for directory-path resolution test');

  TempDir := TPath.Combine(TPath.GetTempPath, 'DeepSync_SyncthingDirPath_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(TempDir);
  try
    IsolatedSyncthingExe := CreateIsolatedSyncthingExe(SyncthingExe, TempDir);

    Proc := TSyncthingProcess.Create;
    try
      Proc.SyncthingPath := TPath.GetDirectoryName(IsolatedSyncthingExe);
      Assert.IsTrue(Proc.FindSyncthing,
        'FindSyncthing should accept a directory path and resolve syncthing.exe inside it');
      Assert.AreEqual(IsolatedSyncthingExe, Proc.SyncthingPath,
        'Resolved SyncthingPath should point at syncthing.exe inside the configured directory');
    finally
      Proc.Free;
    end;
  finally
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestSyncthingManagement.Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig;
var
  DataPath: string;
  SyncPath: string;
  SyncthingExe: string;
  IsolatedSyncthingExe: string;
  ConfigPath: string;
  BaseURL: string;
  GuiPort: Word;
  StageFile: string;
  Manager: TTaskManager;
  RemoteData: TRemoteTaskData;
  Task: TOmniTask;
  Deadline: UInt64;
  Found: Boolean;
  Paused: Boolean;
  FolderPath: string;
  procedure MarkStage(const AStage: string);
  begin
    if StageFile <> '' then
      TFile.WriteAllText(StageFile, AStage, TEncoding.UTF8);
  end;
begin
  if not TSyncthingProcess.IsSupported then
  begin
    Assert.IsFalse(TSyncthingProcess.IsSupported,
      'Non-Windows build keeps Syncthing integration test compile-safe via explicit degraded behavior');
    Exit;
  end;

  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'DeepSync_RemoteTask_' +
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  SyncPath := TPath.Combine(DataPath, 'sync-root');
  ConfigPath := TPath.Combine(DataPath, 'syncthing-config');
  StageFile := TPath.Combine(DataPath, 'stage.txt');
  SyncthingExe := FindBundledSyncthingExe;

  Assert.IsTrue(TFile.Exists(SyncthingExe), 'bundled syncthing.exe should be discoverable for integration test');

  TDirectory.CreateDirectory(SyncPath);
  TDirectory.CreateDirectory(ConfigPath);
  IsolatedSyncthingExe := CreateIsolatedSyncthingExe(SyncthingExe, DataPath);
  GuiPort := AcquireFreeTcpPort;
  BaseURL := Format('http://127.0.0.1:%d', [GuiPort]);

  Manager := nil;
  try
    MarkStage('manager-create');
    Manager := TTaskManager.Create(DataPath);
    Manager.ConfigureSyncthingPaths(IsolatedSyncthingExe, ConfigPath, BaseURL);

    FillChar(RemoteData, SizeOf(RemoteData), 0);
    RemoteData.FolderID := 'remote-test-' + FormatDateTime('hhnnsszzz', Now);
    RemoteData.FolderLabel := 'Remote Smoke Test';
    RemoteData.LocalPath := SyncPath;
    RemoteData.Enabled := True;
    SetLength(RemoteData.DeviceIDs, 1);
    RemoteData.DeviceIDs[0] := 'DUMMY-DEVICE-ID-FOR-TEST';

    Task := Manager.AddRemoteTask(RemoteData);
    Assert.IsNotNull(Task, 'Remote task should be created');

    MarkStage('start-remote-task');
    Manager.StartRemoteTask(Task.ID);
    MarkStage('started-remote-task');
    Assert.AreEqual(Ord(otsRunning), Ord(Task.Status),
      'Remote task should enter running state after start. BaseURL=' + BaseURL +
      ' ConfigPath=' + ConfigPath +
      ' ApiError=' + Manager.SyncthingAPI.LastError +
      ' Logs: ' + GetRecentLogText);

    Deadline := GetTickCount64 + 15000;
    Found := False;
    while GetTickCount64 < Deadline do
    begin
      if TryReadFolderFromConfig(ConfigPath, RemoteData.FolderID, Paused, FolderPath) then
      begin
        Found := True;
        Break;
      end;
      Sleep(250);
    end;

    Assert.IsTrue(Found, 'Remote folder should be written to Syncthing config.xml' +
      ' | BaseURL=' + BaseURL +
      ' | api.BaseURL=' + Manager.SyncthingAPI.BaseURL +
      ' | api.ConfigPath=' + Manager.SyncthingAPI.ConfigPath +
      ' | ApiError=' + Manager.SyncthingAPI.LastError +
      ' | Logs: ' + GetRecentLogText);
    Assert.IsFalse(Paused, 'Folder should be active after StartRemoteTask');
    Assert.AreEqual(SyncPath, FolderPath, 'Folder path should match remote task local path');

    MarkStage('stop-remote-task');
    Manager.StopRemoteTask(Task.ID);
    MarkStage('stopped-remote-task');
    Assert.AreEqual(Ord(otsPaused), Ord(Task.Status), 'Remote task should enter paused state after stop');

    Assert.IsTrue(TryReadFolderFromConfig(ConfigPath, RemoteData.FolderID, Paused, FolderPath),
      'Remote folder should remain present after pause');
    Assert.IsTrue(Paused, 'Folder should be paused after StopRemoteTask' +
      ' | ApiError=' + Manager.SyncthingAPI.LastError +
      ' | Logs: ' + GetRecentLogText);

    MarkStage('disconnect-api');
    Manager.SyncthingAPI.OnEvent := nil;
    Manager.SyncthingAPI.OnError := nil;
    Manager.SyncthingAPI.Disconnect;
    MarkStage('disconnected-api');
  finally
    MarkStage('before-manager-free');
    Manager.Free;
    MarkStage('after-manager-free');
    ConfigureQuietLogger;
    MarkStage('before-data-delete');
    DeleteTreeWithRetry(DataPath);
    Assert.IsFalse(TDirectory.Exists(DataPath),
      'temp dir must be removed - a surviving syncthing process keeps it locked. ' +
      'Stage=' + StageFile);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncthingManagement);

end.
