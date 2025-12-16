program OmniSync;

uses
  System.SysUtils,
  System.IOUtils,
  System.StartUpCopy,
  FMX.Forms,
  FMX.Dialogs,
  UniBase.Manager,
  {$IFDEF MSWINDOWS}
  uSingleInstance in 'src\core\uSingleInstance.pas',
  uAutoStart in 'src\core\uAutoStart.pas',
  uTrayIcon in 'src\core\uTrayIcon.pas',
  uDialogUtils in 'src\core\uDialogUtils.pas',
  uAtomicWrite in 'src\core\uAtomicWrite.pas',
  {$ENDIF}
  uMainForm in 'src\forms\uMainForm.pas' {MainForm},
  uAppTheme in 'src\core\uAppTheme.pas',
  uTaskCardFrame in 'src\frames\uTaskCardFrame.pas' {TaskCardFrame: TFrame},
  uSidePanelFrame in 'src\frames\uSidePanelFrame.pas' {SidePanelFrame: TFrame},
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
  uConflictResolveForm in 'src\forms\uConflictResolveForm.pas',
  uSyncHistoryForm in 'src\forms\uSyncHistoryForm.pas',
  uFilterRulesForm in 'src\forms\uFilterRulesForm.pas',
  // 解锁模块
  uOmniSyncUnlock in 'src\core\uOmniSyncUnlock.pas',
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
  uOneDriveClient in 'src\\core\\uOneDriveClient.pas',
  uBaiduPanClient in 'src\\core\\uBaiduPanClient.pas';

{$R *.res}

var
  RootPathDir: string;
  RootPathFile: string;
  UB: TUniBaseManager;

begin
  {$IFDEF MSWINDOWS}
  // 单实例检查
  if not TSingleInstance.TryLock then
  begin
    // 已有实例在运行，通知它显示窗口
    TSingleInstance.BroadcastShowMessage;
    Exit;
  end;
  try
  {$ENDIF}
    Application.Initialize;

    // 确保 root.txt 存在（默认指向 EXE 目录）
    RootPathDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
    RootPathFile := TPath.Combine(RootPathDir, 'root.txt');
    if not FileExists(RootPathFile) then
      TFile.WriteAllText(RootPathFile, RootPathDir, TEncoding.UTF8);

    // 初始化 UniBase（必须在 CreateForm 之前）
    UB := UniBase.Manager.UniBase;
    if not UB.Initialize then
    begin
      ShowMessage('UniBase init failed: ' + UB.LastError);
      Exit;
    end;

    // 设置初始语言为英文，避免在翻译前出现乱码
    UB.I18n.CurrentLanguage := 'en-US';

    Application.CreateForm(TMainForm, MainForm);

    // 触发 UniBase 延迟初始化回调
    UB.FireReadyCallbacks;

    Application.Run;

    // 应用退出前释放 UniBase
    UB.Finalize;
  {$IFDEF MSWINDOWS}
  finally
    TSingleInstance.Unlock;
  end;
  {$ENDIF}
end.
