program DeepSync_ScreenAgent;

{$APPTYPE CONSOLE}

{$R DeepSync.ScreenAgent.res}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  // DS-209: FireDAC resolves the SQLite driver by an object-factory GUID at runtime.
  // Without the driver units in the uses chain the linker strips them and
  // DeepBase init fails with "Object factory for class {3E9B315B-...} is missing",
  // so the exe dies before it ever creates its command pipe. GUI/Agent reach these
  // units transitively (uMainForm/uAgentSnapshotStore); this dpr does not.
  FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs, FireDAC.Phys.SQLiteWrapper.Stat,
  DeepBase.Manager,
  DeepBase.Persistence.Manager.FireDAC,
  DeepBase.Config,
  DeepBase.AIErrorHandler.Bootstrap,
  DeepBase.AutoFix,
  uScreenAgentHost in 'src\agents\uScreenAgentHost.pas',
  uOmniIPC in 'src\core\uOmniIPC.pas',
  uNamedPipeJsonTransport in 'src\core\uNamedPipeJsonTransport.pas',
  uStoragePaths in 'src\core\uStoragePaths.pas';

var
  Host: TScreenAgentHost;
  StopRequested: Boolean = False;
  UB: TDeepBaseManager;
  InstanceMutex: THandle = 0;

function TryAcquireSingleInstance: Boolean;
begin
  InstanceMutex := CreateMutex(nil, True, 'DeepSync_ScreenAgent_SingleInstance_Mutex');
  Result := (InstanceMutex <> 0) and (GetLastError <> ERROR_ALREADY_EXISTS);
  if not Result and (InstanceMutex <> 0) then
  begin
    CloseHandle(InstanceMutex);
    InstanceMutex := 0;
  end;
end;

procedure ReleaseSingleInstance;
begin
  if InstanceMutex <> 0 then
  begin
    ReleaseMutex(InstanceMutex);
    CloseHandle(InstanceMutex);
    InstanceMutex := 0;
  end;
end;

function ConsoleHandler(CtrlType: DWORD): BOOL; stdcall;
begin
  StopRequested := True;
  Result := True;
end;

function ResolveInitialLanguage: string;
var
  LangMode: string;
  Lang: string;
begin
  LangMode := Trim(GetConfig('UI.LanguageMode', 'auto'));
  Lang := '';
  if Assigned(UB) then
    Lang := Trim(UB.I18n.CurrentLanguage);
  if Lang = '' then
    Lang := Trim(GetConfig('App.Language', ''));
  if Lang = '' then
    Lang := Trim(GetConfig('UI.Language', ''));
  if (Lang = '') and SameText(LangMode, 'auto') then
    Lang := 'zh-CN';
  if Lang = '' then
    Lang := 'zh-CN';

  SetConfig('UI.Language', Lang);
  SetConfig('App.Language', Lang);
  Result := Lang;
end;

begin
  InstallAIErrorHandler;
  AutoFix.Install;
  if not TryAcquireSingleInstance then
    Exit;

  SetConsoleCtrlHandler(@ConsoleHandler, True);
  try
    UB := DeepBase.Manager.DeepBase;
    if not Assigned(UB) then
      raise Exception.Create('DeepBase manager is unavailable');
    if not UB.Initialize then
      raise Exception.Create('DeepBase init failed: ' + UB.LastError);
    EnsureDataDirectory(UB.RootPath);
    UB.I18n.CurrentLanguage := ResolveInitialLanguage;
    Host := TScreenAgentHost.Create;
    AutoFix.RegisterScenario('smoke',
      procedure
      begin
        // smoke: verify AutoFix infrastructure is alive
      end);
    try
      Host.Start;
      while not StopRequested and not Host.StopRequested do
      begin
        CheckSynchronize(25);
        Sleep(25);
      end;
    finally
      Host.Free;
    end;
    finally
      UB.Finalize;
      ReleaseSingleInstance;
    end;
end.
