program OmniSync;

uses
  System.StartUpCopy,
  FMX.Forms,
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
  uSettingsForm in 'src\forms\uSettingsForm.pas' {SettingsForm};

{$R *.res}

begin
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
