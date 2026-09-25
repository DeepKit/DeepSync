program DeepSync;

uses
  System.SysUtils,
  System.IOUtils,
  System.StartUpCopy,
  FMX.Forms,
  FMX.Skia,
  FMX.Dialogs,
  FireDAC.Stan.Intf,
  FireDAC.UI.Intf,
  FireDAC.Comp.UI,
  FireDAC.Comp.Client,
  FireDAC.FMXUI.Wait,
  DeepBase.Manager,
  DeepBase.Config,
  DeepBase.Persistence.Manager.FireDAC,
  DeepBase.AutoFix,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  uSingleInstance in 'src\core\uSingleInstance.pas',
  uAutoStart in 'src\core\uAutoStart.pas',
  uTrayIcon in 'src\core\uTrayIcon.pas',
  uDialogUtils in 'src\core\uDialogUtils.pas',
  uAtomicWrite in 'src\core\uAtomicWrite.pas',
  uStoragePaths in 'src\core\uStoragePaths.pas',
  uLogger in 'src\core\uLogger.pas',
  {$ENDIF}
  uMainForm in 'src\forms\uMainForm.pas' {MainForm},
  uFormStateBinder in 'src\forms\uFormStateBinder.pas',
  uAppTheme in 'src\core\uAppTheme.pas',
  uFrameDeviceCard in 'src\frames\uFrameDeviceCard.pas' {FrameDeviceCard: TFrame},
  uFrameOverlayBase in 'src\frames\uFrameOverlayBase.pas' {FrameOverlayBase: TFrame},
  uFrameQuickTransmit in 'src\frames\uFrameQuickTransmit.pas' {FrameQuickTransmit: TFrame},
  uStatusPanelFrame in 'src\frames\uStatusPanelFrame.pas' {StatusPanelFrame: TFrame},
  // Syncthing 模块
  uSyncthingModels in 'src\core\uSyncthingModels.pas',
  uSyncthingAPI in 'src\core\uSyncthingAPI.pas',
  uSyncthingProcess in 'src\core\uSyncthingProcess.pas',
  // 任务管理
  uTaskManager in 'src\core\uTaskManager.pas',
  uNewLocalTaskForm in 'src\forms\uNewLocalTaskForm.pas' {NewLocalTaskForm},
  uNewRemoteTaskForm in 'src\forms\uNewRemoteTaskForm.pas' {NewRemoteTaskForm},
  uDeviceManagerForm in 'src\forms\uDeviceManagerForm.pas' {DeviceManagerForm},
  uSettingsForm in 'src\forms\uSettingsForm.pas' {SettingsForm},
  uUpgradeForm in 'src\forms\uUpgradeForm.pas' {UpgradeForm},
  uConflictResolveForm in 'src\forms\uConflictResolveForm.pas',
  uSyncHistoryForm in 'src\forms\uSyncHistoryForm.pas',
  uFilterRulesForm in 'src\forms\uFilterRulesForm.pas',
  // 解锁模块
  uDeepSyncUnlock in 'src\core\uDeepSyncUnlock.pas',
  // 快传模块
  uQuickShareManager in 'src\core\uQuickShareManager.pas',
  uQuickShareForm in 'src\forms\uQuickShareForm.pas' {QuickShareForm},
  // 屏幕共享模块
  uScreenCapture in 'src\core\uScreenCapture.pas',
  uScreenShareServer in 'src\core\uScreenShareServer.pas',
  uScreenShareClient in 'src\core\uScreenShareClient.pas',
  uAudioCapture in 'src\core\uAudioCapture.pas',
  uScreenShareForm in 'src\forms\uScreenShareForm.pas' {ScreenShareForm},
  uScreenViewerForm in 'src\forms\uScreenViewerForm.pas' {ScreenViewerForm},
  // Syncthing 屏幕共享
  uSyncthingRelay in 'src\core\uSyncthingRelay.pas',
  uScreenShareProtocol in 'src\core\uScreenShareProtocol.pas',
  uSyncScreenShare in 'src\core\uSyncScreenShare.pas',
  uOneDriveClient in 'src\core\uOneDriveClient.pas',
  uBaiduPanClient in 'src\core\uBaiduPanClient.pas',
  uSentryClient in 'src\core\uSentryClient.pas',
  uExceptionHandler in 'src\core\uExceptionHandler.pas',
  uLanguageImporter in 'src\core\uLanguageImporter.pas';

{$R *.res}

var
  UB: TDeepBaseManager;
  GSentryExceptionBridge: TObject;

type
  TSentryExceptionBridge = class
  public
    procedure HandleApplicationException(Sender: TObject; E: Exception);
  end;

procedure TSentryExceptionBridge.HandleApplicationException(Sender: TObject; E: Exception);
begin
  if SentryClient <> nil then
    SentryClient.CaptureException(E, 'Application.OnException');
end;

procedure HookGlobalExceptionHandlers;
begin
  if GSentryExceptionBridge = nil then
    GSentryExceptionBridge := TSentryExceptionBridge.Create;

  Application.OnException := TSentryExceptionBridge(GSentryExceptionBridge).HandleApplicationException;
  TExceptionHandler.OnException :=
    procedure(E: Exception; var Action: TExceptionAction)
    begin
      if SentryClient <> nil then
        SentryClient.CaptureException(E, 'ExceptionHandler');
    end;
end;

function DetectSystemLanguage: string;
{$IFDEF MSWINDOWS}
const
  // Winapi.Windows 未导出 LANG_HINDI (0x39)，此处补齐
  LANG_HINDI = $39;
var
  LangID: Winapi.Windows.LANGID;
  Primary: Word;
begin
  // 使用 Windows 用户界面语言作为默认界面语言
  LangID := Winapi.Windows.GetUserDefaultUILanguage;
  // 优先精确匹配完整 LANGID（主语言+子语言），覆盖全部 20 个语言包
  case LangID of
    $0401: Result := 'ar-SA';  // Arabic (Saudi Arabia)
    $0407: Result := 'de-DE';  // German (Germany)
    $0409: Result := 'en-US';  // English (United States)
    $040A: Result := 'es-ES';  // Spanish (Spain)
    $040C: Result := 'fr-FR';  // French (France)
    $0410: Result := 'it-IT';  // Italian (Italy)
    $0411: Result := 'ja-JP';  // Japanese (Japan)
    $0412: Result := 'ko-KR';  // Korean (Korea)
    $0413: Result := 'nl-NL';  // Dutch (Netherlands)
    $0415: Result := 'pl-PL';  // Polish (Poland)
    $0416: Result := 'pt-BR';  // Portuguese (Brazil)
    $0419: Result := 'ru-RU';  // Russian (Russia)
    $041D: Result := 'sv-SE';  // Swedish (Sweden)
    $041E: Result := 'th-TH';  // Thai (Thailand)
    $041F: Result := 'tr-TR';  // Turkish (Turkey)
    $0421: Result := 'id-ID';  // Indonesian (Indonesia)
    $042A: Result := 'vi-VN';  // Vietnamese (Vietnam)
    $0439: Result := 'hi-IN';  // Hindi (India)
    $0404: Result := 'zh-TW';  // Chinese (Taiwan)
    $0804: Result := 'zh-CN';  // Chinese (PR China)
    $0C04: Result := 'zh-TW';  // Chinese (Hong Kong SAR) → 繁体
    $1004: Result := 'zh-CN';  // Chinese (Singapore) → 简体
  else
    // 子语言级未命中时按主语言兜底
    Primary := LangID and $3FF;
    case Primary of
      Winapi.Windows.LANG_CHINESE:    Result := 'zh-CN';
      Winapi.Windows.LANG_ARABIC:     Result := 'ar-SA';
      Winapi.Windows.LANG_GERMAN:     Result := 'de-DE';
      Winapi.Windows.LANG_ENGLISH:    Result := 'en-US';
      Winapi.Windows.LANG_SPANISH:    Result := 'es-ES';
      Winapi.Windows.LANG_FRENCH:     Result := 'fr-FR';
      Winapi.Windows.LANG_ITALIAN:    Result := 'it-IT';
      Winapi.Windows.LANG_JAPANESE:   Result := 'ja-JP';
      Winapi.Windows.LANG_KOREAN:     Result := 'ko-KR';
      Winapi.Windows.LANG_DUTCH:      Result := 'nl-NL';
      Winapi.Windows.LANG_POLISH:     Result := 'pl-PL';
      Winapi.Windows.LANG_PORTUGUESE: Result := 'pt-BR';
      Winapi.Windows.LANG_RUSSIAN:    Result := 'ru-RU';
      Winapi.Windows.LANG_SWEDISH:    Result := 'sv-SE';
      Winapi.Windows.LANG_THAI:       Result := 'th-TH';
      Winapi.Windows.LANG_TURKISH:    Result := 'tr-TR';
      Winapi.Windows.LANG_VIETNAMESE: Result := 'vi-VN';
      Winapi.Windows.LANG_INDONESIAN: Result := 'id-ID';
      LANG_HINDI:                     Result := 'hi-IN';
    else
      // 其他语言暂时回退到英文（可按需扩展到更多语言代码）
      Result := 'en-US';
    end;
  end;
end;
{$ELSE}
begin
  // 非 Windows 平台暂时统一使用英文
  Result := 'en-US';
end;
{$ENDIF}

/// <summary>
/// 命令行开关检测：接受 -switch / --switch /switch 三种写法。
/// </summary>
function HasSwitch(const AName: string): Boolean;
var
  I: Integer;
  Arg: string;
begin
  Result := False;
  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    while (Arg <> '') and (Arg[1] in ['-', '/']) do
      Arg := Copy(Arg, 2, MaxInt);
    if SameText(Arg, AName) then
      Exit(True);
  end;
end;

/// <summary>
/// 解析初始语言：优先用户配置，其次系统语言
/// 配置键：
///   UI.LanguageMode = 'auto' | 'fixed'
///   UI.Language = 'zh-CN' | 'en-US' | ...
/// </summary>
function ResolveInitialLanguage: string;
var
  Mode: string;
  Lang: string;
begin
  // 1. 读取语言模式，默认 auto（跟随系统）
  Mode := GetConfig('UI.LanguageMode', 'auto');

  // 2. 读取固定语言配置
  Lang := GetConfig('UI.Language', '');

  if SameText(Mode, 'fixed') and (Lang <> '') then
  begin
    // 用户已经显式选过某个语言
    Result := Lang;
  end
  else
  begin
    // 3. 其余情况都按系统语言自动决定
    Result := DetectSystemLanguage;

    // 4. 第一次运行时，把自动选择结果存一份，作为默认值
    if Lang = '' then
    begin
      SetConfig('UI.Language', Result);
      // 保持 auto 模式，后续用户可在设置中切换为 fixed
      SetConfig('UI.LanguageMode', 'auto');
    end;
  end;

  // 5. 同步更新 App.Language (DeepBase 使用此键)
  SetConfig('App.Language', Result);
end;

begin
  {$IFDEF MSWINDOWS}
  // 单实例检测
  if not TSingleInstance.TryLock then
  begin
    // 已有实例在运行，通知它显示窗口
    TSingleInstance.BroadcastShowMessage;
    Exit;
  end;
  try
  {$ENDIF}
    GlobalUseSkia := True;
    Application.Initialize;
    AutoFix.Install;  // FMX: L2 ExceptProc only, no VclHook
    FDManager.SilentMode := True;
    FDManager.WaitCursor := gcrNone;

    // DeepBase 负责 root.txt 与 ConfigDB 的初始化；应用侧不再自管 root.txt。
    UB := DeepBase.Manager.DeepBase;
    if not UB.Initialize then
    begin
      ShowMessage('DeepBase init failed: ' + UB.LastError);
      Exit;
    end;
    EnsureDataDirectory(UB.RootPath);

    // GUI 落盘日志：uLogger 默认 Targets=[ltDebugOutput]，145 处调用点在 Release 下
    // 只进内存环形缓冲，进程一退全丢——用户报"任务卡住"时无任何现场。这里补文件通道
    // （位置与 Agent 的 agent-runtime.log 一致，都在 data\ 下，不新增配置文件）。
    // 刻意不用 DeepBase.Logging：其 FLogFileDir 固定 EXE 同级 Logs\，且写库失败会回落写文件。
    Logger.SetLogFile(TPath.Combine(EnsureDataDirectory(UB.RootPath), 'gui-runtime.log'));
    Logger.Targets := [ltDebugOutput, ltFile];
    Logger.LogInfo('Bootstrap', Format('DeepSync GUI 启动 — version=%s, root=%s',
      [GetExecutableVersion, UB.RootPath]));

    // 语言包导入必须在选定语言之前：I18nTexts 缺键时界面会直接显示 T('X.Y') 原文。
    // 以 langs\ 内容指纹幂等，语言包没变时只扫一次元数据、不写库。
    // --force-i18n-import：忽略指纹强行重导。导入通道曾经把 emoji/阿拉伯/泰文按 ANSI
    // 代码页写成 '?'，指纹又按"语言包没变"跳过导入，结果库里几千条烂数据永远不会自愈，
    // 只能靠这个开关修。修完删掉开关即可，之后仍按指纹幂等。
    if HasSwitch('force-i18n-import') then
      ForceImportLanguageFiles
    else
      ImportLanguageFiles;

    // 使用 DeepBase 的 i18n，在启动时根据配置和操作系统语言选择界面语言
    // 优先级：用户配置 (fixed) > 系统语言 (auto)
    UB.I18n.CurrentLanguage := ResolveInitialLanguage;

    Application.CreateForm(TMainForm, MainForm);

    // 触发 DeepBase 延迟初始化回调
    UB.FireReadyCallbacks;

    // 初始化 Sentry 崩溃报告 (如已配置 DSN)
    InitSentry(GetConfig('Sentry.DSN', ''), 'production');
    HookGlobalExceptionHandlers;

    AutoFix.RegisterScenario('smoke',
      procedure
      begin
        // smoke: verify AutoFix infrastructure is alive
      end);
    Application.Run;

    // 应用退出前释放 DeepBase

    // 关闭 Sentry
    CloseSentry;
    FreeAndNil(GSentryExceptionBridge);
    UB.Finalize;
  {$IFDEF MSWINDOWS}
  finally
    TSingleInstance.Unlock;
  end;
  {$ENDIF}
end.
