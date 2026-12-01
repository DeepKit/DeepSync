unit uWindowsServiceHost;

{*******************************************************************************
  Windows SCM 服务宿主。

  只负责服务生命周期（StartServiceCtrlDispatcher / 状态上报 / 停止与关机控制），
  具体工作体由调用方以 TWindowsServiceWork 注入——服务与控制台两种启动方式共用
  同一份 Agent 启动/收尾逻辑，避免出现"服务里跑的是另一套代码"。
*******************************************************************************}

interface

uses
  System.SysUtils,
  Winapi.Windows,
  Winapi.TlHelp32;

type
  /// <summary>
  /// 服务工作体。AStopEvent 由 SCM 的停止/关机控制置位（控制台模式下恒为 0）；
  /// AOnReady 在初始化成功后调用一次，用于把服务状态切到 RUNNING（控制台模式下为 nil）。
  /// 工作体返回即视为服务已停止，收尾必须由工作体自己在返回前完成。
  /// </summary>
  TWindowsServiceWork = reference to procedure(const AStopEvent: THandle;
    const AOnReady: TProc);

  TWinServiceTableEntry = record
    lpServiceName: PWideChar;
    lpServiceProc: Pointer;
  end;

  // SERVICE_TABLE_ENTRYW 数组以全零表项结尾（自进程服务只需要一项）。
  TServiceDispatchTable = array[0..1] of TWinServiceTableEntry;

/// <summary>
/// 构造自进程服务分发表。lpServiceName 是空串而非 NULL：SCM 对自进程服务允许
/// 空服务名（注册名经 argv[0] 交给 ServiceMain），但 NULL 会被判为无效表项。
/// </summary>
function BuildServiceDispatchTable: TServiceDispatchTable;

/// <summary>
/// 进程由 SCM 启动时接管服务生命周期、执行 AWork 并返回 True；
/// 控制台启动时返回 False（StartServiceCtrlDispatcher 在本机实测报 87/1056，
/// 不等于 SCM 文档的 1063，因此以父进程判定是否服务启动），由调用方走控制台路径。
/// 父进程是 services.exe 却 dispatcher 失败时直接抛出，避免静默跑成"假服务"。
/// </summary>
function TryRunAsWindowsService(const AWork: TWindowsServiceWork): Boolean;

/// <summary>是否处于 SCM 服务上下文；服务进程没有控制台，调用方据此抑制 WriteLn。</summary>
function IsServiceContext: Boolean;

implementation

const
  cServiceWin32OwnProcess = $00000010;
  cServiceStopped = $00000001;
  cServiceStartPending = $00000002;
  cServiceStopPending = $00000003;
  cServiceRunning = $00000004;
  cServiceAcceptStop = $00000001;
  cServiceAcceptShutdown = $00000004;
  cServiceControlStop = $00000001;
  cServiceControlInterrogate = $00000004;
  cServiceControlShutdown = $00000005;
  cErrorServiceSpecificError = 1066;
  // 初始化（DeepBase/Syncthing 前置）可能较慢；wait hint 只是给 SCM 的提示，不是超时。
  cPendingWaitHintMs = 120000;

  // 分发表的服务名指针必须非 NULL 且指向空串（见 BuildServiceDispatchTable）。
  cEmptyServiceName: array[0..0] of WideChar = (#0);

type
  TWinServiceStatus = record
    dwServiceType: DWORD;
    dwCurrentState: DWORD;
    dwControlsAccepted: DWORD;
    dwWin32ExitCode: DWORD;
    dwServiceSpecificExitCode: DWORD;
    dwCheckPoint: DWORD;
    dwWaitHint: DWORD;
  end;

  // SCM 传来的 argv 是指向 PWideChar 数组的指针；argv[0] 为服务注册名。
  TServiceArgVector = array[0..0] of PWideChar;
  PServiceArgVector = ^TServiceArgVector;

function StartServiceCtrlDispatcherW(lpServiceStartTable: Pointer): BOOL; stdcall;
  external 'advapi32.dll' name 'StartServiceCtrlDispatcherW';
function RegisterServiceCtrlHandlerExW(lpServiceName: LPCWSTR; lpHandlerProc,
  lpContext: Pointer): THandle; stdcall;
  external 'advapi32.dll' name 'RegisterServiceCtrlHandlerExW';
function SetServiceStatus(hServiceStatus: THandle;
  var lpServiceStatus: TWinServiceStatus): BOOL; stdcall;
  external 'advapi32.dll' name 'SetServiceStatus';

/// <summary>
/// 通过父进程是否为 services.exe 判断本进程是否由 SCM 拉起。
/// 必要性：StartServiceCtrlDispatcher 在控制台进程里在本机实测返回 87/1056 而非
/// 文档所述的 1063，错误码不能用来区分"控制台启动"与"服务启动失败"。
/// </summary>
function ParentProcessIsServiceController: Boolean;
var
  Snapshot: THandle;
  Entry: TProcessEntry32;
  SelfPid, ParentPid: DWORD;
  ParentName: string;
  Found: Boolean;
begin
  Result := False;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    SelfPid := GetCurrentProcessId;
    ParentPid := 0;
    Entry.dwSize := SizeOf(Entry);
    if Process32FirstW(Snapshot, Entry) then
      repeat
        if Entry.th32ProcessID = SelfPid then
        begin
          ParentPid := Entry.th32ParentProcessID;
          Break;
        end;
      until not Process32NextW(Snapshot, Entry);
    if ParentPid = 0 then
      Exit;

    Found := False;
    ParentName := '';
    Entry.dwSize := SizeOf(Entry);
    if Process32FirstW(Snapshot, Entry) then
      repeat
        if Entry.th32ProcessID = ParentPid then
        begin
          ParentName := string(Entry.szExeFile);
          Found := True;
          Break;
        end;
      until not Process32NextW(Snapshot, Entry);
    Result := Found and SameText(ParentName, 'services.exe');
  finally
    CloseHandle(Snapshot);
  end;
end;

var
  GServiceContext: Boolean = False;
  GServiceWork: TWindowsServiceWork;
  GStatusHandle: THandle = 0;
  GStatus: TWinServiceStatus;
  GStopEvent: THandle = 0;

procedure ReportStatus(const AState: DWORD; const AExitCode: DWORD = 0;
  const ASpecificExitCode: DWORD = 0);
begin
  if GStatusHandle = 0 then
    Exit;

  GStatus.dwServiceType := cServiceWin32OwnProcess;
  GStatus.dwCurrentState := AState;
  GStatus.dwWin32ExitCode := AExitCode;
  GStatus.dwServiceSpecificExitCode := ASpecificExitCode;
  GStatus.dwWaitHint := 0;
  if (AState = cServiceStartPending) or (AState = cServiceStopPending) then
  begin
    // pending 态不接受控制请求，且 check point 必须递增以向 SCM 证明进程还活着。
    GStatus.dwControlsAccepted := 0;
    Inc(GStatus.dwCheckPoint);
    GStatus.dwWaitHint := cPendingWaitHintMs;
  end
  else
  begin
    GStatus.dwControlsAccepted := cServiceAcceptStop or cServiceAcceptShutdown;
    GStatus.dwCheckPoint := 0;
  end;
  SetServiceStatus(GStatusHandle, GStatus);
end;

function ServiceControlHandler(const AControl, AEventType: DWORD;
  const AEventData, AContext: Pointer): DWORD; stdcall;
begin
  case AControl of
    cServiceControlStop, cServiceControlShutdown:
      begin
        ReportStatus(cServiceStopPending);
        if GStopEvent <> 0 then
          SetEvent(GStopEvent);
        Result := ERROR_SUCCESS;
      end;
    cServiceControlInterrogate:
      Result := ERROR_SUCCESS;
  else
    Result := ERROR_CALL_NOT_IMPLEMENTED;
  end;
end;

procedure ServiceMain(const AArgCount: DWORD;
  const AServiceArgVectors: PServiceArgVector); stdcall;
var
  ServiceName: string;
begin
  ServiceName := '';
  if (AArgCount > 0) and Assigned(AServiceArgVectors) and
     Assigned(AServiceArgVectors[0]) then
    ServiceName := AServiceArgVectors[0];

  GStatusHandle := RegisterServiceCtrlHandlerExW(PWideChar(ServiceName),
    @ServiceControlHandler, nil);
  if GStatusHandle = 0 then
    Exit;

  ReportStatus(cServiceStartPending);
  GStopEvent := CreateEvent(nil, True, False, nil);
  if GStopEvent = 0 then
  begin
    ReportStatus(cServiceStopped, GetLastError);
    Exit;
  end;

  try
    try
      if Assigned(GServiceWork) then
        GServiceWork(GStopEvent,
          procedure
          begin
            ReportStatus(cServiceRunning);
          end);
      ReportStatus(cServiceStopped);
    except
      on E: Exception do
        // SCM 只认退出码，异常细节由工作体自己的日志落盘。
        ReportStatus(cServiceStopped, cErrorServiceSpecificError, 1);
    end;
  finally
    CloseHandle(GStopEvent);
    GStopEvent := 0;
    GStatusHandle := 0;
    GServiceWork := nil;
  end;
end;

function BuildServiceDispatchTable: TServiceDispatchTable;
begin
  ZeroMemory(@Result, SizeOf(Result));
  Result[0].lpServiceName := @cEmptyServiceName[0];
  Result[0].lpServiceProc := @ServiceMain;
end;

function TryRunAsWindowsService(const AWork: TWindowsServiceWork): Boolean;
var
  Table: TServiceDispatchTable;
  DispatchError: DWORD;
begin
  Result := False;
  if not Assigned(AWork) then
    Exit;

  GServiceWork := AWork;
  GServiceContext := True;
  Table := BuildServiceDispatchTable;
  if StartServiceCtrlDispatcherW(@Table) then
    Exit(True);

  DispatchError := GetLastError;
  GServiceContext := False;
  GServiceWork := nil;
  // 父进程是 services.exe 说明本次启动就是服务启动，dispatcher 失败必须让 SCM 看见；
  // 否则按控制台路径继续，不因为错误码差异（本机实测 87/1056）把正常控制台启动打死。
  if ParentProcessIsServiceController then
    raise Exception.CreateFmt('StartServiceCtrlDispatcher failed (%d): %s',
      [DispatchError, SysErrorMessage(DispatchError)]);
end;

function IsServiceContext: Boolean;
begin
  Result := GServiceContext;
end;

end.
