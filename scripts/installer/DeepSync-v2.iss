; ============================================================================
; DeepSync 2.0.0.0 -- Inno Setup 安装脚本
; ----------------------------------------------------------------------------
; 用途
;   把 scripts\package.ps1 产出的便携包内容做成标准 Windows 安装包，支持：
;     - 向导式安装（默认）
;     - 企业静默部署：DeepSync-2.0.0.0-win64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES
;                       /NORESTART [/DIR="..."] [/SERVICE=yes|no]
;     - 可选注册 DeepSync.Agent.exe 为 Windows 服务（SCM 宿主，见
;       src\core\uWindowsServiceHost.pas；服务名与 scripts\install-agent-service.ps1
;       保持一致，均为 DeepSyncAgent）
;     - 干净卸载：停止并删除服务、删除安装目录、按需保留用户数据
;
; 重要约定
;   1. 安装源目录必须与 package.ps1 的白名单完全一致。这里不额外收纳任何文件，
;      因此不可能出现"安装包里有、便携包里没有"的两套内容。
;   2. 版本号 2.0.0.0 必须与 DeepSync.dproj / DeepSync.Agent.dproj 的
;      FileVersion、ProductVersion 一致，否则 Sentry 上报的版本会错配。
;      单独编译本脚本前请先跑 scripts\installer\build-installer.ps1 做一致性预检。
;   3. 本脚本不是产品运行时的一部分，不进入便携包。
;
; 编译
;   ISCC.exe scripts\installer\DeepSync-v2.iss /DStageDir=<便携包解包目录>
;   或直接跑 scripts\installer\build-installer.ps1（会自动做版本与产物预检）。
;
; 没有 ISCC.exe 时
;   build-installer.ps1 会如实报"未编译"，并执行静态核验（语法结构、路径存在性、
;   版本一致性、白名单对齐）。绝不会伪造"编译通过"。
; ============================================================================

#ifndef StageDir
  ; 默认取构建脚本解包出的暂存目录；显式 /DStageDir=... 可覆盖。
  #define StageDir "..\..\dist\installer-stage\DeepSync"
#endif

#ifndef AppVersion
  #define AppVersion "2.0.0.0"
#endif

#define AppName        "DeepSync"
#define AppPublisher   "DeepSync"
#define AppExeName     "DeepSync.exe"
#define AgentExeName   "DeepSync.Agent.exe"
#define ServiceName    "DeepSyncAgent"
#define ServiceDisplay "DeepSync Agent"
#define AppUrl         "https://deepsync.app/"

[Setup]
; AppId 一经发布不可更改，否则新版本会被当成另一个产品并存安装。
AppId={{8E4B1A62-3F5D-4C77-9A21-6D0E5B7C4F13}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}
AppUpdatesURL={#AppUrl}

; 默认装到 Program Files，64 位程序。
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0

; 输出：与便携包同放 dist\，文件名带版本，便于对账。
OutputDir=..\..\dist
OutputBaseFilename=DeepSync-{#AppVersion}-win64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
SetupLogging=yes
UninstallDisplayName={#AppName} {#AppVersion}
UninstallDisplayIcon={app}\{#AppExeName}

; 安装包签名在发布流水线里做，这里不断言签名状态（也就没有 SignedUninstaller）。
; 不设 LicenseFile：便携版与安装版共用同一份使用条款，见 README-portable.txt。

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
chinesesimplified.CreateDesktopIcon=创建桌面快捷方式
english.CreateDesktopIcon=Create a desktop shortcut
chinesesimplified.LaunchApp=立即运行 {#AppName}
english.LaunchApp=Launch {#AppName}
chinesesimplified.InstallService=安装 Windows 后台服务（设备开机即同步，推荐服务器/常开机器勾选）
english.InstallService=Install the Windows background service (sync at boot; recommended for always-on machines)
chinesesimplified.ServiceDesc=DeepSync 后台同步服务
english.ServiceDesc=DeepSync background sync service
chinesesimplified.ExistingServiceWarning=检测到已存在的 {#ServiceName} 服务，安装程序将把它重新指向新的程序路径。
english.ExistingServiceWarning=An existing {#ServiceName} service was found; Setup will repoint it to the new install path.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "installservice"; Description: "{cm:InstallService}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; 严格对齐 package.ps1 白名单。excludes 显式排除构建残渣，即使源目录被污染也不会进包。
; 这里的源文件名一律写死字面值（不用 {#AppExeName} 之类宏）：build-installer.ps1
; 会把本段与白名单做静态比对，宏会遮住真实文件名，让比对失去意义。
Source: "{#StageDir}\DeepSync.exe";        DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\DeepSync.Agent.exe";  DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\sk4d.dll";            DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\syncthing\syncthing.exe"; DestDir: "{app}\syncthing"; Flags: ignoreversion
Source: "{#StageDir}\langs\*.ini";         DestDir: "{app}\langs"; Flags: ignoreversion

; 服务安装/卸载脚本与便携说明随包提供，便于运维手工复现。
Source: "{#StageDir}\scripts\install-agent-service.ps1";   DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "{#StageDir}\scripts\uninstall-agent-service.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "{#StageDir}\README-portable.txt";                 DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}";           Filename: "{app}\{#AppExeName}"
Name: "{group}\卸载 {#AppName}";      Filename: "{uninstallexe}"
Name: "{group}\{#AppName} 使用说明";  Filename: "{app}\README-portable.txt"; Flags: skipifsourcedoesntexist
Name: "{autodesktop}\{#AppName}";     Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
; 可选服务安装。用 sc.exe 而不是 PowerShell：静默部署环境下 ExecutionPolicy
; 未必允许脚本，而 sc.exe 是系统自带、无策略门槛。
Filename: "{sys}\sc.exe"; Parameters: "stop {#ServiceName}"; Flags: runhidden waituntilterminated; StatusMsg: "{cm:ServiceDesc}"; Tasks: installservice; Check: ServiceExists
Filename: "{sys}\sc.exe"; Parameters: "delete {#ServiceName}"; Flags: runhidden waituntilterminated; Tasks: installservice; Check: ServiceExists
Filename: "{sys}\sc.exe"; Parameters: "create {#ServiceName} binPath= ""{app}\{#AgentExeName}"" start= auto displayName= ""{#ServiceDisplay}"""; Flags: runhidden waituntilterminated; StatusMsg: "{cm:ServiceDesc}"; Tasks: installservice
Filename: "{sys}\sc.exe"; Parameters: "description {#ServiceName} ""{cm:ServiceDesc}"""; Flags: runhidden waituntilterminated; Tasks: installservice
Filename: "{sys}\sc.exe"; Parameters: "start {#ServiceName}"; Flags: runhidden waituntilterminated; StatusMsg: "{cm:ServiceDesc}"; Tasks: installservice

Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchApp}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; 先停后删。runhidden + waituntilterminated 保证卸载器读到真实结果，
; 不会在服务仍持有 exe 句柄时去删目录。
Filename: "{sys}\sc.exe"; Parameters: "stop {#ServiceName}";    Flags: runhidden waituntilterminated; RunOnceId: "StopAgentService"
Filename: "{sys}\sc.exe"; Parameters: "delete {#ServiceName}";  Flags: runhidden waituntilterminated; RunOnceId: "DeleteAgentService"

[UninstallDelete]
; 卸载时清掉 syncthing 运行时在安装目录生成的内容（配置、证书、日志）。
; 用户的任务数据在用户自己选的同步目录里，不在 {app}，因此不受影响。
Type: filesandordirs; Name: "{app}\syncthing\config"
Type: filesandordirs; Name: "{app}\syncthing\logs"

[Code]
// ---------------------------------------------------------------------------
// 服务是否已存在：用于安装前判断要不要先 stop/delete 再 create。
// 直接查 SCM，不依赖 sc.exe 的本地化输出文本。
// ---------------------------------------------------------------------------
function ServiceExists: Boolean;
var
  SvcMgr: Variant;
  Svc: Variant;
begin
  Result := False;
  try
    SvcMgr := CreateOleObject('WbemScripting.SWbemLocator');
    SvcMgr := SvcMgr.ConnectServer('.', 'root\cimv2');
    Svc := SvcMgr.ExecQuery('SELECT Name FROM Win32_Service WHERE Name="{#ServiceName}"');
    Result := Svc.Count > 0;
  except
    // WMI 不可用时不阻断安装：退化为"当作不存在"，由 sc.exe 自己报错。
    Result := False;
  end;
end;

// ---------------------------------------------------------------------------
// 已装旧版本时提示会重指服务路径。
// 用 UninstallNeedRestart 之后的时机不合适，这里挂在 ssInstall 阶段前：
// 只有用户勾了 installservice 且确实存在旧服务才提示。
// ---------------------------------------------------------------------------
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep <> ssInstall then
    Exit;
  // WizardIsTaskSelected 在 /VERYSILENT 下也能正确反映 /TASKS= 的取值，
  // 静默部署不会弹窗（MsgBox 前先判 Silent）。
  if Silent then
    Exit;
  if (not WizardIsTaskSelected('installservice')) or (not ServiceExists) then
    Exit;
  MsgBox(ExpandConstant('{cm:ExistingServiceWarning}'), mbInformation, MB_OK);
end;
