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
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  uSingleInstance in 'src\core\uSingleInstance.pas',
  uAutoStart in 'src\core\uAutoStart.pas',
  uTrayIcon in 'src\core\uTrayIcon.pas',
  uDialogUtils in 'src\core\uDialogUtils.pas',
  uAtomicWrite in 'src\core\uAtomicWrite.pas',
  uStoragePaths in 'src\core\uStoragePaths.pas',
  {$ENDIF}
  uMainForm in 'src\forms\uMainForm.pas' {MainForm},
  uAppTheme in 'src\core\uAppTheme.pas',
  uFrameDeviceCard in 'src\frames\uFrameDeviceCard.pas' {FrameDeviceCard: TFrame},
  uFrameOverlayBase in 'src\frames\uFrameOverlayBase.pas' {FrameOverlayBase: TFrame},
  uFrameQuickTransmit in 'src\frames\uFrameQuickTransmit.pas' {FrameQuickTransmit: TFrame},
  uStatusPanelFrame in 'src\frames\uStatusPanelFrame.pas' {StatusPanelFrame: TFrame},
  // Syncthing ģ��
  uSyncthingModels in 'src\core\uSyncthingModels.pas',
  uSyncthingAPI in 'src\core\uSyncthingAPI.pas',
  uSyncthingProcess in 'src\core\uSyncthingProcess.pas',
  // �������
  uTaskManager in 'src\core\uTaskManager.pas',
  uNewLocalTaskForm in 'src\forms\uNewLocalTaskForm.pas' {NewLocalTaskForm},
  uNewRemoteTaskForm in 'src\forms\uNewRemoteTaskForm.pas' {NewRemoteTaskForm},
  uDeviceManagerForm in 'src\forms\uDeviceManagerForm.pas' {DeviceManagerForm},
  uSettingsForm in 'src\forms\uSettingsForm.pas' {SettingsForm},
  uConflictResolveForm in 'src\forms\uConflictResolveForm.pas',
  uSyncHistoryForm in 'src\forms\uSyncHistoryForm.pas',
  uFilterRulesForm in 'src\forms\uFilterRulesForm.pas',
  // ����ģ��
  uDeepSyncUnlock in 'src\core\uDeepSyncUnlock.pas',
  // �촫ģ��
  uQuickShareManager in 'src\core\uQuickShareManager.pas',
  uQuickShareForm in 'src\forms\uQuickShareForm.pas' {QuickShareForm},
  // ��Ļ����ģ��
  uScreenCapture in 'src\core\uScreenCapture.pas',
  uScreenShareServer in 'src\core\uScreenShareServer.pas',
  uScreenShareClient in 'src\core\uScreenShareClient.pas',
  uAudioCapture in 'src\core\uAudioCapture.pas',
  uScreenShareForm in 'src\forms\uScreenShareForm.pas' {ScreenShareForm},
  uScreenViewerForm in 'src\forms\uScreenViewerForm.pas' {ScreenViewerForm},
  // Syncthing ��Ļ����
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
var
  LangID: Winapi.Windows.LANGID;
  Primary: Word;
begin
  GlobalUseSkia := True;
  // ʹ�� Windows �û�����������ΪĬ�Ͻ�������
  LangID := Winapi.Windows.GetUserDefaultUILanguage;
  Primary := LangID and $3FF;
  case Primary of
    Winapi.Windows.LANG_CHINESE:
      Result := 'zh-CN';
    Winapi.Windows.LANG_ENGLISH:
      Result := 'en-US';
  else
    // ����������ʱ���˵�Ӣ�ģ��ɰ�����չ���������Դ���??
    Result := 'en-US';
  end;
end;
{$ELSE}
begin
  // ??Windows ƽ̨��ʱͳһʹ��Ӣ��
  Result := 'en-US';
end;
{$ENDIF}

/// <summary>
/// ������ʼ���ԣ������û����ã����ϵͳ����
/// ����??
///   UI.LanguageMode = 'auto' | 'fixed'
///   UI.Language = 'zh-CN' | 'en-US' | ...
/// </summary>
function ResolveInitialLanguage: string;
var
  Mode: string;
  Lang: string;
begin
  // 1. ��ȡ����ģʽ��Ĭ??auto������ϵͳ��
  Mode := GetConfig('UI.LanguageMode', 'auto');

  // 2. ��ȡ�̶�����??
  Lang := GetConfig('UI.Language', '');

  if SameText(Mode, 'fixed') and (Lang <> '') then
  begin
    // �û��Ѿ���ʽѡ��ĳ������
    Result := Lang;
  end
  else
  begin
    // 3. �����������ϵͳ�����Զ�����
    Result := DetectSystemLanguage;

    // 4. ��һ������ʱ�����Զ�ѡ������һ�ݣ���ΪĬ��??
    if Lang = '' then
    begin
      SetConfig('UI.Language', Result);
      // ���� auto ģʽ�������û������������л�??fixed
      SetConfig('UI.LanguageMode', 'auto');
    end;
  end;

  // 5. ͬ������ App.Language (DeepBase ʹ�ô˼�)
  SetConfig('App.Language', Result);
end;

begin
  {$IFDEF MSWINDOWS}
  // ��ʵ����??
  if not TSingleInstance.TryLock then
  begin
    // ����ʵ�������У�֪ͨ����ʾ��??
    TSingleInstance.BroadcastShowMessage;
    Exit;
  end;
  try
  {$ENDIF}
    Application.Initialize;
    FDManager.SilentMode := True;
    FDManager.WaitCursor := gcrNone;

    // DeepBase ���� root.txt �� ConfigDB �ĳ�ʼ����Ӧ�ò಻���Թ� root.txt��
    UB := DeepBase.Manager.DeepBase;
    if not UB.Initialize then
    begin
      ShowMessage('DeepBase init failed: ' + UB.LastError);
      Exit;
    end;
    EnsureDataDirectory(UB.RootPath);

    // ʹ�� DeepBase ??i18n�������ʱ������??����ϵͳ����ѡ���������
    // ���ȼ����û����� (fixed) > ϵͳ���� (auto)
    UB.I18n.CurrentLanguage := ResolveInitialLanguage;

    Application.CreateForm(TMainForm, MainForm);

    // ���� DeepBase �ӳٳ�ʼ����??
    UB.FireReadyCallbacks;

    // ��ʼ??Sentry �������� (�������� DSN)
    InitSentry(GetConfig('Sentry.DSN', ''), 'production');
    HookGlobalExceptionHandlers;

    Application.Run;

    // Ӧ���˳�ǰ�ͷ� DeepBase

    // �ر� Sentry
    CloseSentry;
    FreeAndNil(GSentryExceptionBridge);
    UB.Finalize;
  {$IFDEF MSWINDOWS}
  finally
    TSingleInstance.Unlock;
  end;
  {$ENDIF}
end.
