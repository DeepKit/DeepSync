unit TestSyncthingManagement;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.IOUtils, System.Generics.Collections, System.Variants,
  Xml.XMLIntf, Xml.XMLDoc,
  uSyncthingModels, uSyncthingAPI, uSyncthingProcess, uTaskManager,
  uNewRemoteTaskForm, uLogger
  {$IFDEF MSWINDOWS}
  , Winapi.Windows, Winapi.Winsock2
  {$ENDIF};

type
  [TestFixture]
  TTestSyncthingManagement = class
  private
    procedure ConfigureQuietLogger;
  public
    [Test]
    procedure Test_LoadApiKey_FromConfiguredConfigPath;

    [Test]
    procedure Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;

    [Test]
    procedure Test_SyncthingProcess_DoesNotOwnProcessByDefault;

    [Test]
    procedure Test_TaskManager_StartAndPauseRemoteTask_UsesDedicatedConfig;
  end;

implementation

function FindBundledSyncthingExe: string;
var
  Candidates: TArray<string>;
  Candidate: string;
begin
  Candidates := [
    TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'syncthing\syncthing.exe'),
    TPath.GetFullPath(TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), '..\..\..\syncthing\syncthing.exe')),
    TPath.Combine(TDirectory.GetCurrentDirectory, 'syncthing\syncthing.exe'),
    TPath.Combine(TDirectory.GetCurrentDirectory, 'bin\Win64\Release\syncthing\syncthing.exe')
  ];

  for Candidate in Candidates do
  begin
    if TFile.Exists(Candidate) then
      Exit(Candidate);
  end;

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

function TryReadFolderFromConfig(const AConfigPath, AFolderID: string;
  out APaused: Boolean; out AFolderPath: string): Boolean;
var
  Doc: IXMLDocument;
  Root, Node: IXMLNode;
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
      APaused := SameText(VarToStr(Node.Attributes['paused']), 'true');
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
  TempDir := TPath.Combine(TPath.GetTempPath, 'OmniSync_SyncthingApi_' +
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

procedure TTestSyncthingManagement.Test_LoadApiKey_ReturnsFalse_WhenConfigMissing;
var
  TempDir: string;
  ConfigFile: string;
  Api: TSyncthingAPI;
begin
  TempDir := TPath.Combine(TPath.GetTempPath, 'OmniSync_SyncthingMissing_' +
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
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'OmniSync_RemoteTask_' +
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
    SetLength(RemoteData.DeviceIDs, 0);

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

    Assert.IsTrue(Found, 'Remote folder should be written to Syncthing config.xml');
    Assert.IsFalse(Paused, 'Folder should be active after StartRemoteTask');
    Assert.AreEqual(SyncPath, FolderPath, 'Folder path should match remote task local path');

    MarkStage('stop-remote-task');
    Manager.StopRemoteTask(Task.ID);
    MarkStage('stopped-remote-task');
    Assert.AreEqual(Ord(otsPaused), Ord(Task.Status), 'Remote task should enter paused state after stop');

    Assert.IsTrue(TryReadFolderFromConfig(ConfigPath, RemoteData.FolderID, Paused, FolderPath),
      'Remote folder should remain present after pause');
    Assert.IsTrue(Paused, 'Folder should be paused after StopRemoteTask');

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
    if TDirectory.Exists(DataPath) then
    begin
      MarkStage('before-data-delete');
      TDirectory.Delete(DataPath, True);
    end;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSyncthingManagement);

end.
