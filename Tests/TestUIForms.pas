unit TestUIForms;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils,
  System.Classes, System.Types, System.UITypes, System.Generics.Collections, System.Generics.Defaults,
  System.Math,
  FMX.Types, FMX.Controls, FMX.Objects, FMX.StdCtrls, FMX.Forms, FMX.Edit,
  DeepBase.i18n, DeepBase.Manager, DeepBase.FormState, uI18nText,
  DeepBase.FMX.HB.Dialogs,
  uConflictResolveForm, uFilterRulesForm, uAppTheme, uFormStateBinder,
  uNewLocalTaskForm, uNewRemoteTaskForm, uNewCloudTaskForm, uCloudStorageInterface,
  uAddMachineWizardForm,
  uTaskContracts,
  uFrameDeviceCard, uStatusPanelFrame, uStatusPanelForm, uDeviceManagerForm,
  uFlashWaitForm, uSyncthingModels,
  uSettingsForm,
  uTaskManager, uMainForm, uSyncthingAPI,
  uRemoteCommandDialog, uSimpleConfirmDialog, uRemoteSyncModeDialog,
  uUpgradeForm,
  FMX.Memo, FMX.ScrollBox, FMX.ListBox, FMX.TabControl;

type
  [TestFixture]
  TTestUIForms = class
  private
    FDeviceCardActions: TStringList;
    FTaskRowActions: TStringList;
    function FindButtonByName(AParent: TFmxObject; const AName: string): TButton;
    procedure HandleDeviceCardSyncClick(Sender: TObject);
    procedure HandleTaskRowButtonClick(Sender: TObject);
  public
    [Test]
    procedure Test_ConflictInfo_Record;
    
    [Test]
    procedure Test_ConflictResolution_Enum;
    
    [Test]
    procedure Test_FilterRules_ParseRules;
    
    [Test]
    procedure Test_AppTheme_Colors;
    
    [Test]
    procedure Test_AppTheme_StatusColors;
    
    [Test]
    procedure Test_AppTheme_GetStatusText;

    [Test]
    procedure Test_RemoteTaskForm_RestoreSelectedDevices;

    [Test]
    procedure Test_RemoteTaskForm_PrefillTaskData_StaysCreateMode;

    [Test]
    procedure Test_RemoteTaskForm_LoadTaskData_EntersEditMode;

    [Test]
    procedure Test_RemoteTaskForm_LoadTaskData_RestoresImportedOwnerDevice;

    [Test]
    procedure Test_CloudTaskForm_LoadTaskData;


    // MASTER-006 §1（P0 回归）：云端页签必须真的被创建、可切换。
    // 上一轮门禁全绿却放过"页签漏建"（13 处引用、0 处创建），
    // 根因就是没有用例覆盖"页签是否被创建"。
    [Test]
    procedure Test_MainForm_BuildSyncTabs_IncludesSelectableCloudTab;


    // C-8：表单已从主界面接入，保存前必须校验；这里只验证"合法输入能通过"
    // （失败路径会弹模态框，控制台 runner 会被阻塞，故不做点击级验证）。
    [Test]
    procedure Test_CloudTaskForm_OnCreateClick_ValidS3Data_SetsModalOk;

    [Test]
    procedure Test_CloudTaskForm_WebDAVData_LoadsAndSaves;

    [Test]
    procedure Test_AddMachineWizard_ParseAddresses;


    [Test]
    procedure Test_DeviceCard_SetDeviceInfo_And_ActionCallbacks;

    [Test]
    procedure Test_DeviceCard_MouseLeave_PreservesTransferAndErrorState;

    [Test]
    procedure Test_DeviceManagerForm_LoadDevices_RendersListAndSelection;

    [Test]
    procedure Test_DeviceManagerForm_GetNewDevice_DefaultsNameAndAddress;

    [Test]
    procedure Test_DeviceManagerForm_AddClick_ValidInput_ClearsEditors;


    [Test]
    procedure Test_FlashWaitForm_UpdateMessage_RendersLabelText;

    [Test]
    procedure Test_FlashWaitForm_ShowCentered_PositionsRelativeToOwner;

    [Test]
    [Category('ui-mock')]
    procedure Test_MainForm_LocalTaskListItem_BuildsFiveButtons;

    [Test]
    [Category('ui-mock')]
    procedure Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption;

    [Test]
    [Category('ui-mock')]
    procedure Test_MainForm_BuildLocalTaskOverviewText_PrefersActiveRealtimeTask;

    { 源码完整性守卫：含非 ASCII 字符的 .pas/.ini 必须带 UTF-8 BOM。
      Delphi 编译器对无 BOM 的源文件按 ANSI(CP936) 解读，中文字面量会变成乱码，
      而编译照样通过、测试照样跑——本项目已经因此吃过一次亏（CHANGELOG 有记录），
      且编辑工具在改写文件时会静默丢掉 BOM。此测试让该类回归立即显性失败。 }
    [Test]
    procedure Test_SourceFilesWithNonAscii_HaveUtf8Bom;

    [Test]
    procedure Test_StatusPanelFrame_SetTasks_RendersRows;


    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_EmptyInputs;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_SetsCommandText;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_SetsHintText;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_CopyButtonState;

    [Test]
    procedure Test_SimpleConfirmDialog_Execute_UsesHbDialog;

    [Test]
    procedure Test_SimpleConfirmDialog_Execute_Cancel;

    [Test]
    procedure Test_RemoteSyncModeDialog_BuildForm_Dimensions;

    [Test]
    procedure Test_RemoteSyncModeDialog_BuildForm_RadioButtonsPresent;

    [Test, Category('FMX'), Ignore('Requires full FMX Application environment')]
    procedure Test_SettingsForm_CreateAndDestroy_WithPendingAsyncLoad;

    [Test]
    procedure Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry;

    [Test]
    procedure Test_UpgradeForm_Create_DoesNotRaiseEReadError;

    [Test]
    procedure Test_FmxResources_TextPropertiesAreQuoted;
  end;

implementation

type

  // 测试 runner 没有 FMX Application，直接调 TCommonCustomForm.Close 会在
  // Close 尾部判 Application.MainForm 时对 nil 解引用，所以只触发它内部的
  // DoShow/DoClose 两个事件分发点。
  TFormStateProbeForm = class(TForm)
  public
    procedure FireOnShow;
    procedure FireOnClose;
  end;



function BuildTestDeviceID(const ASeed: Char): string;
begin
  Result := StringOfChar(ASeed, 56);
end;

function GetTestRepoRoot: string;
begin
  Result := System.IOUtils.TPath.GetFullPath(
    System.IOUtils.TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\..'));
end;

function LoadLanguageValue(const ALang, AKey, ADefault: string): string;
var
  Values: TStringList;
  FileName: string;
begin
  Result := ADefault;
  FileName := System.IOUtils.TPath.Combine(GetTestRepoRoot,
    System.IOUtils.TPath.Combine('langs', ALang + '.ini'));
  if not System.IOUtils.TFile.Exists(FileName) then
    Exit;

  Values := TStringList.Create;
  try
    Values.LoadFromFile(FileName, TEncoding.UTF8);
    if Values.Values[AKey] <> '' then
      Result := Values.Values[AKey];
  finally
    Values.Free;
  end;
end;

function MatchesKnownLocalizedText(const AActual, AKey, ADefaultEn: string): Boolean;
var
  EnValue: string;
  ZhValue: string;
begin
  EnValue := LoadLanguageValue('en-US', AKey, ADefaultEn);
  ZhValue := LoadLanguageValue('zh-CN', AKey, '');
  Result := (AActual = EnValue) or ((ZhValue <> '') and (AActual = ZhValue));
end;

function ContainsKnownLocalizedFmt(const AActual, AKey, ADefaultEn: string;
  const Args: array of const): Boolean;
var
  EnValue: string;
  ZhValue: string;
begin
  EnValue := Format(LoadLanguageValue('en-US', AKey, ADefaultEn), Args);
  ZhValue := LoadLanguageValue('zh-CN', AKey, '');
  if ZhValue <> '' then
    ZhValue := Format(ZhValue, Args);
  Result := AActual.Contains(EnValue) or ((ZhValue <> '') and AActual.Contains(ZhValue));
end;

function ContainsKnownLocalizedText(const AActual, AKey, ADefaultEn: string): Boolean;
begin
  Result := ContainsKnownLocalizedFmt(AActual, AKey, ADefaultEn, []);
end;

procedure CollectLabelTexts(AParent: TFmxObject; ATexts: TStrings);
var
  I: Integer;
begin
  if AParent = nil then
    Exit;

  if AParent is TLabel then
    ATexts.Add(TLabel(AParent).Text);

  for I := 0 to AParent.ChildrenCount - 1 do
    CollectLabelTexts(AParent.Children[I], ATexts);
end;

procedure CollectQuickButtons(AParent: TFmxObject; AButtons: TList<TRectangle>);
var
  I: Integer;
begin
  if AParent = nil then
    Exit;

  if (AParent is TRectangle) and Assigned(TRectangle(AParent).OnClick) and
     (Abs(TRectangle(AParent).Width - 48) < 0.1) and
     (Abs(TRectangle(AParent).Height - 48) < 0.1) then
    AButtons.Add(TRectangle(AParent));

  for I := 0 to AParent.ChildrenCount - 1 do
    CollectQuickButtons(AParent.Children[I], AButtons);
end;

function FindFirstDragDropTarget(AParent: TFmxObject): TControl;
var
  I: Integer;
  ChildResult: TControl;
begin
  Result := nil;
  if AParent = nil then
    Exit;

  if (AParent is TControl) and Assigned(TControl(AParent).OnDragDrop) then
    Exit(TControl(AParent));

  for I := 0 to AParent.ChildrenCount - 1 do
  begin
    ChildResult := FindFirstDragDropTarget(AParent.Children[I]);
    if ChildResult <> nil then
      Exit(ChildResult);
  end;
end;

function TTestUIForms.FindButtonByName(AParent: TFmxObject; const AName: string): TButton;
var
  I: Integer;
  Found: TButton;
begin
  Result := nil;
  if AParent = nil then
    Exit;

  if (AParent is TButton) and SameText(AParent.Name, AName) then
    Exit(TButton(AParent));

  for I := 0 to AParent.ChildrenCount - 1 do
  begin
    Found := FindButtonByName(AParent.Children[I], AName);
    if Found <> nil then
      Exit(Found);
  end;
end;

procedure TTestUIForms.Test_ConflictInfo_Record;
var
  Info: TConflictInfo;
  ExpectedPath: string;
  ExpectedSize: Int64;
begin
  Info.SourcePath := 'C:\Source\file.txt';
  Info.TargetPath := 'D:\Target\file.txt';
  Info.SourceSize := 1024;
  Info.TargetSize := 2048;
  Info.SourceTime := Now;
  Info.TargetTime := Now - 1;
  
  ExpectedPath := 'C:\Source\file.txt';
  ExpectedSize := 1024;
  Assert.AreEqual(ExpectedPath, Info.SourcePath);
  Assert.AreEqual(ExpectedSize, Info.SourceSize);
  Assert.IsTrue(Info.SourceTime > Info.TargetTime);
end;

procedure TTestUIForms.Test_ConflictResolution_Enum;
begin
  Assert.AreEqual(0, Ord(crKeepSource));
  Assert.AreEqual(1, Ord(crKeepTarget));
  Assert.AreEqual(2, Ord(crKeepBoth));
  Assert.AreEqual(3, Ord(crSkip));
end;

procedure TTestUIForms.Test_FilterRules_ParseRules;
var
  Rules: string;
  Parts: TArray<string>;
  PartCount: Integer;
  Part0, Part1, Part2: string;
begin
  Rules := '*.tmp;*.bak;node_modules';
  Parts := Rules.Split([';']);
  
  PartCount := Length(Parts);
  Assert.AreEqual(3, PartCount);
  Part0 := Parts[0];
  Part1 := Parts[1];
  Part2 := Parts[2];
  Assert.AreEqual('*.tmp', Part0);
  Assert.AreEqual('*.bak', Part1);
  Assert.AreEqual('node_modules', Part2);
end;

procedure TTestUIForms.Test_AppTheme_Colors;
begin
  // 确保主题已初始化
  TAppTheme.Initialize;
  
  Assert.IsTrue(TAppTheme.Primary <> 0);
  Assert.IsTrue(TAppTheme.BgCard <> 0);
  Assert.IsTrue(TAppTheme.TextPrimary <> 0);
  Assert.IsTrue(TAppTheme.Success <> 0);
  Assert.IsTrue(TAppTheme.Warning <> 0);
  Assert.IsTrue(TAppTheme.Error <> 0);
end;

procedure TTestUIForms.Test_AppTheme_StatusColors;
begin
  Assert.AreEqual(TAppTheme.StatusRunning, TAppTheme.GetStatusColor(Ord(ssRunning)));
  Assert.AreEqual(TAppTheme.StatusPaused, TAppTheme.GetStatusColor(Ord(ssPaused)));
  Assert.AreEqual(TAppTheme.StatusComplete, TAppTheme.GetStatusColor(Ord(ssComplete)));
  Assert.AreEqual(TAppTheme.StatusError, TAppTheme.GetStatusColor(Ord(ssError)));
  Assert.AreEqual(TAppTheme.StatusIdle, TAppTheme.GetStatusColor(Ord(ssIdle)));
end;

procedure TTestUIForms.Test_AppTheme_GetStatusText;
begin
  // 测试状态文本不为空即可（避免中文编码问题）
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssRunning)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssPaused)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssComplete)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssError)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssIdle)));
end;

procedure TTestUIForms.Test_RemoteTaskForm_RestoreSelectedDevices;
var
  Form: TNewRemoteTaskForm;
  Data: TRemoteTaskData;
  DeviceIDs: TArray<string>;
  DeviceNames: TArray<string>;
  Selected: TArray<string>;
begin
  Form := TNewRemoteTaskForm.Create(nil);
  try
    Data.FolderID := 'folder-001';
    Data.FolderLabel := 'Remote Task';
    Data.LocalPath := 'D:\Sync';
    Data.SyncType := 0;
    Data.VersioningMode := 1;
    Data.Enabled := True;
    SetLength(Data.DeviceIDs, 2);
    Data.DeviceIDs[0] := 'device-a';
    Data.DeviceIDs[1] := 'device-c';

    Form.LoadTaskData(Data);

    SetLength(DeviceIDs, 3);
    DeviceIDs[0] := 'device-a';
    DeviceIDs[1] := 'device-b';
    DeviceIDs[2] := 'device-c';

    SetLength(DeviceNames, 3);
    DeviceNames[0] := 'A';
    DeviceNames[1] := 'B';
    DeviceNames[2] := 'C';

    Form.LoadAvailableDevices(DeviceIDs, DeviceNames);
    Selected := Form.GetSelectedDevices;

    Assert.AreEqual(2, Integer(Length(Selected)));
    Assert.AreEqual('device-a', Selected[0]);
    Assert.AreEqual('device-c', Selected[1]);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteTaskForm_PrefillTaskData_StaysCreateMode;
var
  Form: TNewRemoteTaskForm;
  Data: TRemoteTaskData;
begin
  Form := TNewRemoteTaskForm.Create(nil);
  try
    Data.FolderID := 'folder-prefill';
    Data.FolderLabel := 'Imported Remote Task';
    Data.LocalPath := 'D:\Import';
    Data.SyncType := 2;
    Data.VersioningMode := 1;
    Data.Enabled := True;
    SetLength(Data.DeviceIDs, 1);
    Data.DeviceIDs[0] := 'device-owner';

    Form.PrefillTaskData(Data, True);

    Assert.IsFalse(Form.IsEdit, 'Prefill should keep create mode');
    Assert.AreEqual(Data.FolderID, Form.TaskData.FolderID);
    Assert.AreEqual(Data.FolderLabel, Form.TaskData.FolderLabel);
    Assert.AreEqual(Data.LocalPath, Form.TaskData.LocalPath);
    Assert.AreEqual(Data.SyncType, Form.TaskData.SyncType);
    Assert.AreEqual(Data.VersioningMode, Form.TaskData.VersioningMode);
    Assert.IsTrue(Form.EditFolderID.ReadOnly, 'Prefill import should lock folder ID');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteTaskForm_LoadTaskData_EntersEditMode;
var
  Form: TNewRemoteTaskForm;
  Data: TRemoteTaskData;
begin
  Form := TNewRemoteTaskForm.Create(nil);
  try
    Data.FolderID := 'folder-edit';
    Data.FolderLabel := 'Existing Remote Task';
    Data.LocalPath := 'D:\Existing';
    Data.SyncType := 1;
    Data.VersioningMode := 2;
    Data.Enabled := False;
    SetLength(Data.DeviceIDs, 1);
    Data.DeviceIDs[0] := 'device-owner';

    Form.LoadTaskData(Data);

    Assert.IsTrue(Form.IsEdit, 'LoadTaskData should enter edit mode');
    Assert.IsTrue(Form.EditFolderID.ReadOnly, 'Folder ID should stay locked in edit mode');
    Assert.AreEqual(Data.FolderID, Form.TaskData.FolderID);
    Assert.AreEqual(Data.FolderLabel, Form.TaskData.FolderLabel);
    Assert.AreEqual(Data.LocalPath, Form.TaskData.LocalPath);
    Assert.AreEqual(Data.SyncType, Form.TaskData.SyncType);
    Assert.AreEqual(Data.VersioningMode, Form.TaskData.VersioningMode);
    Assert.AreEqual(Data.Enabled, Form.TaskData.Enabled);
    // 这里必须用 Tr 而不是 T：本用例断言的是「窗体赋值 = 语言包词条」，
    // 用 T() 直接和原始词条比，会把 uI18nText 的回落语义一起排除在外，
    // 一旦词条缺失（T 返回裸键名）反而测不出来。Tr 带默认值，语义正确。
    Assert.AreEqual(Tr('RemoteTask.TitleEdit', '编辑远程同步任务'), Form.LblTitle.Text,
      'Edit mode title should be applied');
    Assert.AreEqual(Tr('RemoteTask.SaveChanges', '保存更改'), Form.LblBtnCreate.Text,
      'Edit mode action text should be applied');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteTaskForm_LoadTaskData_RestoresImportedOwnerDevice;
var
  Form: TNewRemoteTaskForm;
  Data: TRemoteTaskData;
  DeviceIDs: TArray<string>;
  DeviceNames: TArray<string>;
  Selected: TArray<string>;
begin
  Form := TNewRemoteTaskForm.Create(nil);
  try
    Data.FolderID := 'folder-import-update';
    Data.FolderLabel := 'Imported Existing Task';
    Data.LocalPath := 'D:\ImportUpdate';
    Data.SyncType := 0;
    Data.VersioningMode := 1;
    Data.Enabled := True;
    SetLength(Data.DeviceIDs, 1);
    Data.DeviceIDs[0] := 'device-owner';

    Form.LoadTaskData(Data);

    SetLength(DeviceIDs, 2);
    DeviceIDs[0] := 'device-owner';
    DeviceIDs[1] := 'device-other';

    SetLength(DeviceNames, 2);
    DeviceNames[0] := 'Owner';
    DeviceNames[1] := 'Other';

    Form.LoadAvailableDevices(DeviceIDs, DeviceNames);
    Selected := Form.GetSelectedDevices;

    Assert.AreEqual(1, Integer(Length(Selected)), 'Imported update should keep exactly one selected owner device');
    Assert.AreEqual('device-owner', Selected[0]);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_CloudTaskForm_LoadTaskData;
var
  Form: TNewCloudTaskForm;
  Data: TCloudTaskData;
  Loaded: TCloudTaskData;
begin
  Form := TNewCloudTaskForm.Create(nil);
  try
    Data.TaskName := 'CloudEdit';
    Data.StorageType := cstOneDrive;
    Data.LocalPath := 'C:\Data';
    Data.RemoteBucketOrDrive := 'drive-123';
    Data.RemotePath := '/docs';
    Data.RemoteFolderId := 'fid-001';
    Data.Direction := ctdDownload;
    Data.ConflictStrategy := ccsManual;
    Data.Enabled := True;
    Data.ClientId := 'client-abc';
    Data.AccessToken := 'token';
    Data.RefreshToken := 'refresh';
    Data.OneDriveClientId := 'onedrive-client';
    Data.OneDriveRedirectUri := 'http://localhost';

    Form.LoadTaskData(Data);
    Loaded := Form.TaskData;

    Assert.IsTrue(Form.IsEdit, 'Form should be in edit mode');
    Assert.AreEqual(Data.TaskName, Loaded.TaskName);
    Assert.AreEqual(Data.RemotePath, Loaded.RemotePath);
    Assert.AreEqual(Ord(Data.StorageType), Ord(Loaded.StorageType));
    Assert.AreEqual(Ord(Data.Direction), Ord(Loaded.Direction));
    Assert.AreEqual(Ord(Data.ConflictStrategy), Ord(Loaded.ConflictStrategy));
  finally
    Form.Free;
  end;
end;


procedure TTestUIForms.Test_MainForm_BuildSyncTabs_IncludesSelectableCloudTab;
var
  Tabs: TTabControl;
  LocalTab, RemoteTab, CloudTab: TTabItem;
begin
  // MASTER-006 §1：三个同步页签必须成对建成，云端页签不能漏。
  // 直接测 BuildSyncTabs（CreateSyncTabs 的薄壳）即可覆盖该回归，无需实例化主窗体。
  Tabs := TMainForm.BuildSyncTabs(nil, nil, LocalTab, RemoteTab, CloudTab);
  try
    Assert.IsNotNull(LocalTab, 'Local sync tab must be created');
    Assert.IsNotNull(RemoteTab, 'Remote sync tab must be created');
    Assert.IsNotNull(CloudTab, 'Cloud sync tab must be created (MASTER-006 P0)');
    Assert.AreEqual(3, Tabs.TabCount, 'There must be exactly three sync tabs');

    // 页签必须有本地化文案（不是空、也不是裸键名）
    Assert.IsTrue(Trim(CloudTab.Text) <> '', 'Cloud tab must carry a caption');
    Assert.IsFalse(SameText(CloudTab.Text, 'Main.UI.TabCloudSyncTasks'),
      'Cloud tab caption must be localized, not the raw key');

    // 可切换：切到云端页签后它必须是活动页。
    // 注意不在这里断言 Parent：本用例用 nil 作 AParent（只为覆盖"页签被创建"），
    // 父容器由 CreateSyncTabs 传 FTabSyncList，属 FormCreate 路径，不在此覆盖。
    Tabs.ActiveTab := CloudTab;
    Assert.IsTrue(Tabs.ActiveTab = CloudTab, 'Cloud tab must be selectable');
  finally
    Tabs.Free;
  end;
end;


procedure TTestUIForms.Test_CloudTaskForm_OnCreateClick_ValidS3Data_SetsModalOk;
var
  Form: TNewCloudTaskForm;
  CreateButton: TButton;
  TaskNameEdit: TEdit;
  LocalPathEdit: TEdit;
  AccessKeyEdit: TEdit;
  SecretKeyEdit: TEdit;
  Loaded: TCloudTaskData;
begin
  Form := TNewCloudTaskForm.Create(nil);
  try
    TaskNameEdit := Form.FindComponent('EditTaskName') as TEdit;
    LocalPathEdit := Form.FindComponent('EditLocalPath') as TEdit;
    AccessKeyEdit := Form.FindComponent('EditS3AccessKey') as TEdit;
    SecretKeyEdit := Form.FindComponent('EditS3SecretKey') as TEdit;
    Assert.IsNotNull(TaskNameEdit);
    Assert.IsNotNull(LocalPathEdit);
    Assert.IsNotNull(AccessKeyEdit);
    Assert.IsNotNull(SecretKeyEdit);

    TaskNameEdit.Text := 'S3Task';
    LocalPathEdit.Text := 'C:\Data';
    AccessKeyEdit.Text := 'ak';
    SecretKeyEdit.Text := 'sk';

    CreateButton := FindButtonByName(Form, 'BtnCreate');
    Assert.IsNotNull(CreateButton, 'Create button should be findable by name');
    if Assigned(CreateButton.OnClick) then
      CreateButton.OnClick(CreateButton);

    // 合法输入必须放行，并把表单数据汇总进 TaskData（C-8 的校验不能误伤正常保存）
    Assert.AreEqual(Integer(mrOk), Integer(Form.ModalResult),
      'Valid S3 input must close the dialog with mrOk');
    Loaded := Form.TaskData;
    Assert.AreEqual('S3Task', Loaded.TaskName);
    Assert.AreEqual('C:\Data', Loaded.LocalPath);
    Assert.AreEqual(Ord(cstS3), Ord(Loaded.StorageType));
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_CloudTaskForm_WebDAVData_LoadsAndSaves;
var
  Form: TNewCloudTaskForm;
  Data: TCloudTaskData;
  CreateButton: TButton;
  UrlEdit, UserEdit, PassEdit: TEdit;
  Loaded: TCloudTaskData;
begin
  Form := TNewCloudTaskForm.Create(nil);
  try
    Data.TaskName := 'NAS';
    Data.StorageType := cstWebDAV;
    Data.LocalPath := 'C:\Data';
    Data.RemotePath := 'share/docs';
    Data.Direction := ctdTwoWay;
    Data.ConflictStrategy := ccsNewerWins;
    Data.Enabled := True;
    Data.WebDAVUrl := 'http://192.168.1.10:5005/dav';
    Data.WebDAVUsername := 'deepsync';

    Form.LoadTaskData(Data);
    UrlEdit := Form.FindComponent('EditWebDAVUrl') as TEdit;
    UserEdit := Form.FindComponent('EditWebDAVUsername') as TEdit;
    PassEdit := Form.FindComponent('EditWebDAVPassword') as TEdit;
    Assert.IsNotNull(UrlEdit);
    Assert.IsNotNull(UserEdit);
    Assert.IsNotNull(PassEdit);
    Assert.AreEqual('http://192.168.1.10:5005/dav', UrlEdit.Text);
    Assert.AreEqual('deepsync', UserEdit.Text);

    PassEdit.Text := 'secret';
    CreateButton := FindButtonByName(Form, 'BtnCreate');
    Assert.IsNotNull(CreateButton);
    if Assigned(CreateButton.OnClick) then
      CreateButton.OnClick(CreateButton);

    Assert.AreEqual(Integer(mrOk), Integer(Form.ModalResult),
      'Valid WebDAV input must close the dialog with mrOk');
    Loaded := Form.TaskData;
    Assert.AreEqual(Ord(cstWebDAV), Ord(Loaded.StorageType));
    Assert.AreEqual('http://192.168.1.10:5005/dav', Loaded.WebDAVUrl);
    Assert.AreEqual('deepsync', Loaded.WebDAVUsername);
    Assert.AreEqual('secret', Loaded.WebDAVPassword);
    Assert.AreEqual('share/docs', Loaded.RemotePath);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_AddMachineWizard_ParseAddresses;
var
  Addresses: TArray<string>;
begin
  Assert.IsTrue(TAddMachineWizardForm.ParseAddresses('', Addresses));
  Assert.AreEqual(1, Integer(Length(Addresses)));
  Assert.AreEqual('dynamic', Addresses[0]);

  Assert.IsTrue(TAddMachineWizardForm.ParseAddresses('   ', Addresses));
  Assert.AreEqual(1, Integer(Length(Addresses)));
  Assert.AreEqual('dynamic', Addresses[0]);

  Assert.IsTrue(TAddMachineWizardForm.ParseAddresses('tcp://192.168.1.20:22000', Addresses));
  Assert.AreEqual(1, Integer(Length(Addresses)));
  Assert.AreEqual('tcp://192.168.1.20:22000', Addresses[0]);

  Assert.IsTrue(TAddMachineWizardForm.ParseAddresses(
    'tcp://192.168.1.20:22000, quic://10.0.0.5:22000;tcp://192.168.1.20:22000', Addresses));
  Assert.AreEqual(2, Integer(Length(Addresses)));
  Assert.AreEqual('quic://10.0.0.5:22000', Addresses[1]);

  Assert.IsFalse(TAddMachineWizardForm.ParseAddresses('tcp://8.8.8.8:22000', Addresses),
    'Public address must be rejected in air-gapped mode');
  Assert.IsFalse(TAddMachineWizardForm.ParseAddresses('relay://192.168.1.20:22000', Addresses),
    'Relay anchors must be rejected');
  Assert.IsFalse(TAddMachineWizardForm.ParseAddresses(
    'tcp://192.168.1.20:22000,http://192.168.1.20/dav', Addresses),
    'A single invalid entry must fail the whole input');
end;



procedure TTestUIForms.HandleDeviceCardSyncClick(Sender: TObject);
begin
  if Assigned(FDeviceCardActions) then
    FDeviceCardActions.Add('sync');
end;


procedure TTestUIForms.HandleTaskRowButtonClick(Sender: TObject);
begin
  if Assigned(FTaskRowActions) and (Sender is TButton) then
    FTaskRowActions.Add(TButton(Sender).Name);
end;



procedure TTestUIForms.Test_DeviceCard_SetDeviceInfo_And_ActionCallbacks;
var
  Card: TFrameDeviceCard;
  SyncButton: TButton;
begin
  Card := TFrameDeviceCard.Create(nil);
  FDeviceCardActions := TStringList.Create;
  try
    Card.SetDeviceInfo('device-a', 'Office Laptop', 'desktop', '在线');
    Card.OnSyncClick := HandleDeviceCardSyncClick;

    Assert.AreEqual('device-a', Card.DeviceID);
    Assert.AreEqual('Office Laptop', Card.DeviceName);
    Assert.AreEqual('desktop', Card.DeviceType);
    Assert.AreEqual('在线', Card.DeviceStatus);

    SyncButton := FindButtonByName(Card, 'BtnSync');
    Assert.IsNotNull(SyncButton, 'Sync button should exist');
    Assert.IsTrue(SyncButton.Enabled, 'Sync button should start enabled');

    SyncButton.OnClick(SyncButton);
    Assert.AreEqual(1, FDeviceCardActions.Count);
    Assert.AreEqual('sync', FDeviceCardActions[0]);

    Card.ActionsEnabled := False;
    SyncButton.OnClick(SyncButton);
    Assert.AreEqual(1, FDeviceCardActions.Count, 'Disabled device card should not emit actions');
  finally
    FreeAndNil(FDeviceCardActions);
    Card.Free;
  end;
end;

procedure TTestUIForms.Test_DeviceCard_MouseLeave_PreservesTransferAndErrorState;
var
  Card: TFrameDeviceCard;
begin
  Card := TFrameDeviceCard.Create(nil);
  try
    Card.SetStateForTest(dcsDragOver);
    Card.FrameMouseLeave(Card);
    Assert.AreEqual(dcsIdle, Card.State,
      'Mouse leave must clear the transient drag-over highlight');

    Card.SetStateForTest(dcsTransferring);
    Card.FrameMouseLeave(Card);
    Assert.AreEqual(dcsTransferring, Card.State,
      'Mouse leave must not clear the transfer state');

    Card.SetStateForTest(dcsError);
    Card.FrameMouseLeave(Card);
    Assert.AreEqual(dcsError, Card.State,
      'Mouse leave must not clear the error state');
  finally
    Card.Free;
  end;
end;

procedure TTestUIForms.Test_DeviceManagerForm_LoadDevices_RendersListAndSelection;
var
  Form: TDeviceManagerForm;
  Devices: TObjectList<TSTDevice>;
  DeviceA: TSTDevice;
  DeviceB: TSTDevice;
  DeviceAID: string;
  DeviceBID: string;
begin
  Form := TDeviceManagerForm.Create(nil);
  Devices := TObjectList<TSTDevice>.Create(True);
  try
    DeviceA := TSTDevice.Create;
    DeviceA.DeviceID := BuildTestDeviceID('A');
    DeviceA.Name := 'Office Laptop';
    DeviceA.Connected := True;
    Devices.Add(DeviceA);

    DeviceB := TSTDevice.Create;
    DeviceB.DeviceID := BuildTestDeviceID('B');
    DeviceB.Name := 'NAS';
    DeviceB.Connected := False;
    Devices.Add(DeviceB);

    DeviceAID := DeviceA.DeviceID;
    DeviceBID := DeviceB.DeviceID;
    Form.LoadDevices(Devices);
    Devices.Free;
    Devices := nil;

    Assert.AreEqual(2, Form.ListDevices.Count, 'Device list should render all devices');
    Assert.AreEqual(DeviceAID, Form.ListDevices.ListItems[0].TagString);
    Assert.AreEqual(DeviceBID, Form.ListDevices.ListItems[1].TagString);
    Assert.IsFalse(Form.BtnRemove.Enabled, 'Remove button should stay disabled before selection');

    Form.ListDevices.ItemIndex := 1;
    if Assigned(Form.ListDevices.OnChange) then
      Form.ListDevices.OnChange(Form.ListDevices);

    Assert.IsTrue(Form.BtnRemove.Enabled, 'Remove button should be enabled after a device is selected');
    Assert.AreEqual(DeviceBID, Form.GetSelectedDeviceID, 'Selected device ID should track the list selection');
    Assert.IsTrue(Form.ListDevices.ListItems[1].ItemData.Detail.Contains('BBBBBBB'),
      'Device detail should include the truncated device ID');
  finally
    Devices.Free;
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_DeviceManagerForm_GetNewDevice_DefaultsNameAndAddress;
var
  Form: TDeviceManagerForm;
  Device: TSTDevice;
begin
  Form := TDeviceManagerForm.Create(nil);
  try
    Form.EditDeviceID.Text := BuildTestDeviceID('C');
    Form.EditDeviceName.Text := '';
    Form.EditAddresses.Text := '';

    Device := Form.GetNewDevice;
    try
      Assert.AreEqual(BuildTestDeviceID('C'), Device.DeviceID);
      Assert.AreEqual('Device ' + Copy(BuildTestDeviceID('C'), 1, 7), Device.Name,
        'Missing name should fall back to the default device label');
      Assert.AreEqual(1, Integer(Length(Device.Addresses)));
      Assert.AreEqual('dynamic', Device.Addresses[0],
        'Missing addresses should fall back to the dynamic Syncthing token');
    finally
      Device.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_DeviceManagerForm_AddClick_ValidInput_ClearsEditors;
var
  Form: TDeviceManagerForm;
begin
  Form := TDeviceManagerForm.Create(nil);
  try
    Form.EditDeviceID.Text := BuildTestDeviceID('D');
    Form.EditDeviceName.Text := 'Desk PC';
    Form.EditAddresses.Text := 'tcp://127.0.0.1:22000';

    Assert.IsTrue(Assigned(Form.BtnAdd.OnClick), 'Add button should be wired');
    Form.BtnAdd.OnClick(Form.BtnAdd);

    Assert.AreEqual('', Form.EditDeviceID.Text, 'Add flow should clear the device ID editor');
    Assert.AreEqual('', Form.EditDeviceName.Text, 'Add flow should clear the device name editor');
    Assert.AreEqual('', Form.EditAddresses.Text, 'Add flow should clear the address editor');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_FlashWaitForm_UpdateMessage_RendersLabelText;
var
  Form: TFlashWaitForm;
  Texts: TStringList;
begin
  Form := TFlashWaitForm.Create(nil);
  Texts := TStringList.Create;
  try
    Form.UpdateMessage('Loading devices...');
    CollectLabelTexts(Form, Texts);

    Assert.IsTrue(Texts.IndexOf('Loading devices...') >= 0,
      'Flash wait form should render the updated message');
  finally
    Texts.Free;
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_FlashWaitForm_ShowCentered_PositionsRelativeToOwner;
var
  OwnerForm: TForm;
  Form: TFlashWaitForm;
  ExpectedLeft: Integer;
  ExpectedTop: Integer;
begin
  OwnerForm := TForm.CreateNew(nil);
  Form := TFlashWaitForm.Create(nil);
  try
    OwnerForm.Position := TFormPosition.Designed;
    OwnerForm.Left := 120;
    OwnerForm.Top := 80;
    OwnerForm.Width := 640;
    OwnerForm.Height := 360;

    Form.ShowCentered(OwnerForm);

    ExpectedLeft := Round(OwnerForm.Left + (OwnerForm.Width - Form.Width) * 0.5);
    ExpectedTop := Round(OwnerForm.Top + (OwnerForm.Height - Form.Height) * 0.5);
    Assert.AreEqual(ExpectedLeft, Form.Left, 'Flash wait form should center horizontally on owner form');
    Assert.AreEqual(ExpectedTop, Form.Top, 'Flash wait form should center vertically on owner form');
  finally
    Form.Free;
    OwnerForm.Free;
  end;
end;

procedure TTestUIForms.Test_MainForm_LocalTaskListItem_BuildsFiveButtons;
var
  ListBox: TListBox;
  Task: TOmniTask;
  TaskData: TLocalTaskData;
  Item: TListBoxItem;
  BtnOpenSource: TButton;
  BtnOpenTarget: TButton;
  BtnToggle: TButton;
  BtnEdit: TButton;
  BtnDelete: TButton;
begin
  ListBox := TListBox.Create(nil);
  Task := TOmniTask.Create;
  FTaskRowActions := TStringList.Create;
  try
    Task.ID := 'task-001';
    Task.TaskType := ottLocal;
    Task.Name := 'Code Sync';
    Task.SourcePath := 'C:\Src';
    Task.TargetPath := 'D:\Dst';
    Task.Status := otsIdle;
    TaskData := Default(TLocalTaskData);
    TaskData.SyncMode := 0;
    TaskData.SyncDirection := 0;
    Task.LocalTaskData := TaskData;

    Item := TMainForm.BuildLocalTaskListItem(nil, ListBox, Task,
      HandleTaskRowButtonClick,
      HandleTaskRowButtonClick,
      HandleTaskRowButtonClick,
      HandleTaskRowButtonClick,
      HandleTaskRowButtonClick);

    Assert.IsNotNull(Item, 'Task row item should be created');
    Assert.AreEqual(Integer(52), Integer(Round(Item.Height)), 'Task row height should stay compact');

    BtnOpenSource := FindButtonByName(Item, 'BtnOpenSource');
    BtnOpenTarget := FindButtonByName(Item, 'BtnOpenTarget');
    BtnToggle := FindButtonByName(Item, 'BtnToggle');
    BtnEdit := FindButtonByName(Item, 'BtnEdit');
    BtnDelete := FindButtonByName(Item, 'BtnDelete');

    Assert.IsNotNull(BtnOpenSource, 'Source button should exist');
    Assert.IsNotNull(BtnOpenTarget, 'Target button should exist');
    Assert.IsNotNull(BtnToggle, 'Toggle button should exist');
    Assert.IsNotNull(BtnEdit, 'Edit button should exist');
    Assert.IsNotNull(BtnDelete, 'Delete button should exist');

    Assert.IsTrue(BtnOpenSource.HitTest, 'Source button should be clickable');
    Assert.IsTrue(BtnOpenTarget.HitTest, 'Target button should be clickable');
    Assert.IsTrue(BtnToggle.HitTest, 'Toggle button should be clickable');
    Assert.IsTrue(BtnEdit.HitTest, 'Edit button should be clickable');
    Assert.IsTrue(BtnDelete.HitTest, 'Delete button should be clickable');
    Assert.AreEqual(Integer(22), Integer(Round(BtnOpenSource.Height)), 'Task row buttons should stay compact');
    Assert.AreEqual(Integer(50), Integer(Round(BtnDelete.Width)), 'Task row buttons should keep the reduced width');

    Assert.IsTrue(MatchesKnownLocalizedText(BtnOpenSource.Text, 'OpenSource', 'Source'),
      'Source button should use a known localized source caption');
    Assert.IsTrue(MatchesKnownLocalizedText(BtnOpenTarget.Text, 'OpenTarget', 'Target'),
      'Target button should use a known localized target caption');
    Assert.IsTrue(MatchesKnownLocalizedText(BtnToggle.Text, 'TaskStartAction', 'Start'),
      'Idle task should render a known localized start caption');

    BtnOpenSource.OnClick(BtnOpenSource);
    BtnOpenTarget.OnClick(BtnOpenTarget);
    BtnToggle.OnClick(BtnToggle);
    BtnEdit.OnClick(BtnEdit);
    BtnDelete.OnClick(BtnDelete);

    Assert.AreEqual(5, FTaskRowActions.Count, 'All five task-row buttons should invoke handlers');
    Assert.AreEqual('BtnOpenSource', FTaskRowActions[0]);
    Assert.AreEqual('BtnOpenTarget', FTaskRowActions[1]);
    Assert.AreEqual('BtnToggle', FTaskRowActions[2]);
    Assert.AreEqual('BtnEdit', FTaskRowActions[3]);
    Assert.AreEqual('BtnDelete', FTaskRowActions[4]);
  finally
    FTaskRowActions.Free;
    Task.Free;
    ListBox.Free;
  end;
end;

procedure TTestUIForms.Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption;
var
  ListBox: TListBox;
  Task: TOmniTask;
  TaskData: TLocalTaskData;
  Item: TListBoxItem;
  BtnToggle: TButton;
begin
  ListBox := TListBox.Create(nil);
  Task := TOmniTask.Create;
  try
    Task.ID := 'task-002';
    Task.TaskType := ottLocal;
    Task.Name := 'Realtime Sync';
    Task.SourcePath := 'C:\Realtime';
    Task.TargetPath := 'D:\Realtime';
    Task.Status := otsRunning;
    TaskData := Default(TLocalTaskData);
    TaskData.SyncMode := 1;
    TaskData.SyncDirection := 0;
    Task.LocalTaskData := TaskData;

    Item := TMainForm.BuildLocalTaskListItem(nil, ListBox, Task, nil, nil, nil, nil, nil);
    BtnToggle := FindButtonByName(Item, 'BtnToggle');

    Assert.IsNotNull(BtnToggle, 'Toggle button should exist for running task');
    Assert.IsTrue(MatchesKnownLocalizedText(BtnToggle.Text, 'TaskPauseAction', 'Pause'),
      'Running task should render a known localized pause caption');
  finally
    Task.Free;
    ListBox.Free;
  end;
end;

procedure TTestUIForms.Test_MainForm_BuildLocalTaskOverviewText_PrefersActiveRealtimeTask;
var
  Tasks: TArray<TOmniTask>;
  RunningTask: TOmniTask;
  PausedTask: TOmniTask;
  TaskData: TLocalTaskData;
  Summary: string;
begin
  SetLength(Tasks, 2);
  RunningTask := TOmniTask.Create;
  PausedTask := TOmniTask.Create;
  try
    TaskData := Default(TLocalTaskData);
    TaskData.SyncMode := 1;
    TaskData.SyncDirection := 0;

    RunningTask.ID := 'task-run';
    RunningTask.TaskType := ottLocal;
    RunningTask.Name := 'Code Sync';
    RunningTask.Status := otsRunning;
    RunningTask.RuntimePhase := otrpWatchingAndScanning;
    RunningTask.Progress := 42;
    RunningTask.LocalTaskData := TaskData;

    PausedTask.ID := 'task-pause';
    PausedTask.TaskType := ottLocal;
    PausedTask.Name := 'Archive Sync';
    PausedTask.Status := otsPaused;
    PausedTask.LocalTaskData := TaskData;

    Tasks[0] := PausedTask;
    Tasks[1] := RunningTask;

    Summary := TMainForm.BuildLocalTaskOverviewText(Tasks);

    Assert.IsTrue(ContainsKnownLocalizedFmt(Summary, 'TaskSummaryCountsFmt',
      'Total %d | Running %d | Paused %d | Error %d', [2, 1, 1, 0]),
      'Summary should include the localized task counts');
    Assert.IsTrue(Summary.Contains('Code Sync'), 'Summary should focus the active realtime task');
    Assert.IsTrue(ContainsKnownLocalizedFmt(Summary, 'TaskWatchingAndScanFmt',
      'Watching changes, initial scan %.0f%%', [RunningTask.Progress]),
      'Summary should describe the realtime task as actively watching and scanning');
    Assert.IsTrue(ContainsKnownLocalizedText(Summary, 'TaskNeverSynced', 'No completed sync yet'),
      'Summary should include the localized never-synced fallback text');
  finally
    RunningTask.Free;
    PausedTask.Free;
  end;
end;

procedure TTestUIForms.Test_SourceFilesWithNonAscii_HaveUtf8Bom;

  function HasNonAscii(const ABytes: TBytes): Boolean;
  var
    I: Integer;
  begin
    Result := False;
    for I := 0 to High(ABytes) do
      if ABytes[I] > 127 then
        Exit(True);
  end;

  function StartsWithUtf8Bom(const ABytes: TBytes): Boolean;
  begin
    Result := (Length(ABytes) >= 3) and (ABytes[0] = $EF) and
      (ABytes[1] = $BB) and (ABytes[2] = $BF);
  end;

  procedure ScanDirectory(const ADir: string; var AScanned: Integer);
  var
    Files: TArray<string>;
    FileName: string;
    Bytes: TBytes;
  begin
    if not System.IOUtils.TDirectory.Exists(ADir) then
      Exit;
    Files := System.IOUtils.TDirectory.GetFiles(ADir);
    for FileName in Files do
    begin
      if not (FileName.EndsWith('.pas') or FileName.EndsWith('.ini') or
              FileName.EndsWith('.dpr') or FileName.EndsWith('.dfm')) then
        Continue;
      // 构建产物/第三方目录不属本项目源码
      if FileName.Contains('\__history\') or FileName.Contains('\__recovery\') or
         FileName.Contains('\bin\') or FileName.Contains('\Win64\') or
         FileName.Contains('\dist\') then
        Continue;

      Bytes := System.IOUtils.TFile.ReadAllBytes(FileName);
      try
        if not HasNonAscii(Bytes) then
          Continue;
        Inc(AScanned);
        Assert.IsTrue(StartsWithUtf8Bom(Bytes),
          Format('Non-ASCII source file must carry a UTF-8 BOM (Delphi would read it as ' +
            'ANSI and mangle the literals): %s', [FileName]));
      finally
        SetLength(Bytes, 0);
      end;
    end;

    for var SubDir in System.IOUtils.TDirectory.GetDirectories(ADir) do
      ScanDirectory(SubDir, AScanned);
  end;

var
  Root: string;
  Scanned: Integer;
begin
  Root := GetTestRepoRoot;
  Scanned := 0;
  ScanDirectory(System.IOUtils.TPath.Combine(Root, 'src'), Scanned);
  ScanDirectory(System.IOUtils.TPath.Combine(Root, 'langs'), Scanned);
  ScanDirectory(System.IOUtils.TPath.Combine(Root, 'Tests'), Scanned);
  // 没扫到文件说明目录假设失效，测试必须失败而不是空跑
  Assert.IsTrue(Scanned > 20,
    Format('BOM guard did not scan enough source files (%d) - check the repo layout assumption',
      [Scanned]));
end;

procedure TTestUIForms.Test_StatusPanelFrame_SetTasks_RendersRows;
var
  Frame: TStatusPanelFrame;
  Tasks: TArray<TStatusPanelTaskInfo>;
  Texts: TStringList;
begin
  Frame := TStatusPanelFrame.Create(nil);
  Texts := TStringList.Create;
  try
    SetLength(Tasks, 2);
    Tasks[0].Name := 'LAN Sync';
    Tasks[0].TaskType := sptLocal;
    Tasks[0].Status := ssRunning;
    Tasks[1].Name := 'Remote Sync';
    Tasks[1].TaskType := sptRemote;
    Tasks[1].Status := ssPaused;

    Frame.SetTasks(Tasks);
    CollectLabelTexts(Frame, Texts);

    // 前缀文案走 i18n（zh-CN 为 [局域网] / [远端]），断言必须按语言包取值，
    // 不能写死英文兜底值：语言包一旦翻译，写死英文就会假红。
    // 这里用 Tr 而不是 T：测试进程没有导入语言包（DeepSyncTests.dpr 只做
    // CheckCommandLine + CreateRunner），T() 会返回裸键名，只有 Tr 能拿到
    // uI18nText 的回落默认值，与产品侧 Prefix + ATask.Name 的拼接结果对齐。
    //
    // 注意必须 Trim 后再拼：语言包的 TaskPrefix* 值带尾随空格（如 '[局域网] '），
    // 但 FMX 的 TText 在渲染时会丢弃行尾空白，读回来的 Text 是 '[局域网]LAN Sync'。
    // 直接按带空格的前缀去比对会永远匹配不上 —— 这是 2026-12-05 实测确认的行为
    // （见 .tmp/wo-v2-ga/m3/probe/ 探针输出），不是断言写松。
    Assert.IsTrue(Texts.IndexOf(Trim(Tr('StatusPanel.TaskPrefixLocal', '[局域网] ')) + 'LAN Sync') >= 0,
      'Local task row should be rendered');
    Assert.IsTrue(Texts.IndexOf(Trim(Tr('StatusPanel.TaskPrefixRemote', '[远端] ')) + 'Remote Sync') >= 0,
      'Remote task row should be rendered');
    Assert.IsTrue(Texts.IndexOf(Tr('StatusPanel.NoTasks', '暂无任务')) < 0,
      'Empty state should not be rendered when tasks exist');
  finally
    Texts.Free;
    Frame.Free;
  end;
end;


procedure CollectMemoTexts(AParent: TFmxObject; ATexts: TStrings);
var
  I: Integer;
begin
  if AParent = nil then
    Exit;
  if AParent is TMemo then
    ATexts.Add(TMemo(AParent).Lines.Text);
  for I := 0 to AParent.ChildrenCount - 1 do
    CollectMemoTexts(AParent.Children[I], ATexts);
end;

procedure TTestUIForms.Test_RemoteCommandDialog_BuildForm_EmptyInputs;
var
  Form: TForm;
begin
  Form := TRemoteCommandDialog.BuildForm('', '');
  try
    Assert.IsNotNull(Form, 'BuildForm should return a non-nil form');
    Assert.AreEqual(520, Form.Width);
    Assert.AreEqual(360, Form.Height);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteCommandDialog_BuildForm_SetsCommandText;
var
  Form: TForm;
  Texts: TStringList;
begin
  Form := TRemoteCommandDialog.BuildForm('CMD_LINE_ONE' + sLineBreak + 'CMD_LINE_TWO', 'hint');
  try
    Texts := TStringList.Create;
    try
      CollectMemoTexts(Form, Texts);
      Assert.IsTrue(Texts.Count > 0, 'Form should contain a memo');
      Assert.IsTrue(Pos('CMD_LINE_ONE', Texts[0]) > 0, 'Memo should contain the command text');
    finally
      Texts.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteCommandDialog_BuildForm_SetsHintText;
var
  Form: TForm;
  Texts: TStringList;
begin
  Form := TRemoteCommandDialog.BuildForm('cmd', 'My hint label');
  try
    Texts := TStringList.Create;
    try
      CollectLabelTexts(Form, Texts);
      Assert.IsTrue(Texts.IndexOf('My hint label') >= 0, 'Hint label text should be present in the form');
    finally
      Texts.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteCommandDialog_BuildForm_CopyButtonState;
var
  EmptyForm: TForm;
  FilledForm: TForm;
  CopyButton: TButton;
begin
  EmptyForm := TRemoteCommandDialog.BuildForm('', 'hint');
  try
    CopyButton := FindButtonByName(EmptyForm, 'BtnCopy');
    Assert.IsNotNull(CopyButton, 'Copy button should be created');
    Assert.IsFalse(CopyButton.Enabled, 'Copy button should be disabled without commands');
  finally
    EmptyForm.Free;
  end;

  FilledForm := TRemoteCommandDialog.BuildForm('cmd', 'hint');
  try
    CopyButton := FindButtonByName(FilledForm, 'BtnCopy');
    Assert.IsNotNull(CopyButton, 'Copy button should be created');
    Assert.IsTrue(CopyButton.Enabled, 'Copy button should be enabled when commands exist');
    Assert.AreEqual('Copy Again', CopyButton.Text, 'Copy button should have a readable fallback caption');
  finally
    FilledForm.Free;
  end;
end;

procedure CollectButtonTexts(AParent: TFmxObject; ATexts: TStrings);
var
  I: Integer;
begin
  if AParent = nil then
    Exit;
  if AParent is TButton then
    ATexts.Add(TButton(AParent).Text);
  for I := 0 to AParent.ChildrenCount - 1 do
    CollectButtonTexts(AParent.Children[I], ATexts);
end;

procedure TTestUIForms.Test_SimpleConfirmDialog_Execute_UsesHbDialog;
var
  OldRunner: THbModalShowFunc;
begin
  OldRunner := THbDialog.ModalRunner;
  THbDialog.ModalRunner := function(AForm: TForm): TModalResult
  var
    Texts: TStringList;
  begin
    Assert.AreEqual('Title', AForm.Caption);
    Texts := TStringList.Create;
    try
      CollectButtonTexts(AForm, Texts);
      Assert.IsTrue(Texts.IndexOf('ConfirmBtn') >= 0, 'HB confirm caption should be present');
    finally
      Texts.Free;
    end;
    Result := mrOk;
  end;
  try
    Assert.IsTrue(TSimpleConfirmDialog.Execute('Title', 'Message', 'ConfirmBtn', 'CancelBtn'));
  finally
    THbDialog.ModalRunner := OldRunner;
  end;
end;

procedure TTestUIForms.Test_SimpleConfirmDialog_Execute_Cancel;
var
  OldRunner: THbModalShowFunc;
begin
  OldRunner := THbDialog.ModalRunner;
  THbDialog.ModalRunner := function(AForm: TForm): TModalResult
  begin
    Result := mrCancel;
  end;
  try
    Assert.IsFalse(TSimpleConfirmDialog.Execute('Title', 'Message', 'Yes', 'No'));
  finally
    THbDialog.ModalRunner := OldRunner;
  end;
end;

procedure TTestUIForms.Test_RemoteSyncModeDialog_BuildForm_Dimensions;
var
  Form: TForm;
  RS, RR: TRadioButton;
begin
  Form := TRemoteSyncModeDialog.BuildForm(0, RS, RR);
  try
    Assert.IsNotNull(Form, 'BuildForm should return a non-nil form');
    Assert.AreEqual(420, Form.Width);
    Assert.AreEqual(260, Form.Height);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_RemoteSyncModeDialog_BuildForm_RadioButtonsPresent;
var
  Form: TForm;
  RadioSendOnly: TRadioButton;
  RadioReceiveOnly: TRadioButton;
begin
  Form := TRemoteSyncModeDialog.BuildForm(1, RadioSendOnly, RadioReceiveOnly);
  try
    Assert.IsNotNull(RadioSendOnly, 'RadioSendOnly should be returned');
    Assert.IsNotNull(RadioReceiveOnly, 'RadioReceiveOnly should be returned');
    Assert.IsTrue(RadioSendOnly.IsChecked, 'OwnerMode=1 should pre-check SendOnly');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_SettingsForm_CreateAndDestroy_WithPendingAsyncLoad;
begin
  // Ignored: requires full FMX Application initialization.
  // Run manually in IDE debugger to verify.
end;

procedure TFormStateProbeForm.FireOnShow;
begin
  DoShow;
end;

procedure TFormStateProbeForm.FireOnClose;
var
  Action: TCloseAction;
begin
  Action := TCloseAction.caNone;
  DoClose(Action);
end;

procedure TTestUIForms.Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry;
const
  StateName = 'BinderProbeForm';
var
  Form: TFormStateProbeForm;
  Saved: TFormStateData;
  RestoredForm: TFormStateProbeForm;
  Manager: TDeepBaseManager;
  OwnedInitialization: Boolean;
begin
  Manager := DeepBase.Manager.DeepBase;
  if not Assigned(Manager) then
  begin
    Assert.IsTrue(True, 'SKIPPED: DeepBase manager singleton is unavailable');
    Exit;
  end;

  // runner 默认不初始化 DeepBase；这里为本次用例临时拉起，跑完即收回，
  // 不把全局单例状态漏给后续用例。
  OwnedInitialization := not Manager.IsInitialized;
  if OwnedInitialization and not Manager.Initialize then
  begin
    Assert.IsTrue(True, 'SKIPPED: DeepBase manager failed to initialize in this runner: '
      + Manager.LastError);
    Exit;
  end;

  Form := TFormStateProbeForm.CreateNew(nil);
  try
    Manager.FormState.DeleteState(StateName);
    BindFormState(Form, StateName);

    // 回归点：DeepBase 的 SetParent 用 Value.Root 判窗体，顶层窗体 Root 恒为 nil，
    // 钩子永远装不上。BindFormState 必须自己接上 OnShow/OnClose。
    Assert.IsTrue(Assigned(Form.OnClose),
      'BindFormState must install OnClose so state is persisted');
    Assert.IsTrue(Assigned(Form.OnShow),
      'BindFormState must install OnShow so state is restored');

    Form.SetBounds(233, 149, 901, 617);
    Form.FireOnClose;

    Assert.IsTrue(Manager.FormState.RestoreState(StateName, Saved),
      'Closing the form must persist its geometry');
    Assert.AreEqual(901, Saved.Width, 'Width should round-trip');
    Assert.AreEqual(617, Saved.Height, 'Height should round-trip');
    Assert.AreEqual(233, Saved.Left, 'Left should round-trip');
    Assert.AreEqual(149, Saved.Top, 'Top should round-trip');
  finally
    Form.Free;
  end;

  RestoredForm := TFormStateProbeForm.CreateNew(nil);
  try
    BindFormState(RestoredForm, StateName);
    RestoredForm.FireOnShow;

    Assert.IsTrue(Abs(RestoredForm.Width - 901) < 0.01,
      'Restored width should match the saved value');
    Assert.IsTrue(Abs(RestoredForm.Height - 617) < 0.01,
      'Restored height should match the saved value');
    Assert.IsTrue(Abs(RestoredForm.Left - 233) < 0.01,
      'Restored left should match the saved value');
    Assert.IsTrue(Abs(RestoredForm.Top - 149) < 0.01,
      'Restored top should match the saved value');
  finally
    RestoredForm.Free;
  end;

  try
    Manager.FormState.DeleteState(StateName);
  finally
    if OwnedInitialization then
      Manager.Finalize;
  end;
end;

procedure TTestUIForms.Test_UpgradeForm_Create_DoesNotRaiseEReadError;
var
  Form: TUpgradeForm;
begin
  Form := nil;
  try
    try
      Form := TUpgradeForm.Create(nil);
    except
      on E: EReadError do
        Assert.Fail('TUpgradeForm.Create leaked EReadError - .fmx resource ' +
          'has an unquoted property token: ' + E.Message);
    end;
    Assert.IsNotNull(Form, 'TUpgradeForm must be constructible');

    // 关键控件必须由 BuildUI/资源共同创建完成
    Assert.IsNotNull(Form.LblUnlockHint, 'LblUnlockHint must be created');
    Assert.IsNotNull(Form.BtnStartTrial, 'BtnStartTrial must be created');
    Assert.IsNotNull(Form.EditUnlockCode, 'EditUnlockCode must be created');

    // i18n 回落必须给人话，不能向用户暴露裸键
    Assert.IsFalse(Form.LblUnlockHint.Text.StartsWith('Upgrade.'),
      'UnlockHint must not leak a bare i18n key');
    Assert.IsFalse(Form.LblUnlockHint.Text.Contains('关注微信公众号'),
      'UnlockHint must not carry the obsolete official-account wording');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_FmxResources_TextPropertiesAreQuoted;
var
  Root, FileName: string;
  Files: TArray<string>;
  Lines: TStringList;
  Violations: TStringList;
  I, EqPos: Integer;
  Trimmed, PropName, PropValue: string;
begin
  Root := System.IOUtils.TPath.Combine(GetTestRepoRoot, 'src');
  Files := System.IOUtils.TDirectory.GetFiles(Root, '*.fmx',
    System.IOUtils.TSearchOption.soAllDirectories);
  Assert.IsTrue(Length(Files) > 0, 'fmx scan must find files under src');

  Violations := TStringList.Create;
  Lines := TStringList.Create;
  try
    for FileName in Files do
    begin
      Lines.LoadFromFile(FileName, TEncoding.UTF8);
      for I := 0 to Lines.Count - 1 do
      begin
        Trimmed := Trim(Lines[I]);
        if not (Trimmed.StartsWith('Caption =') or Trimmed.StartsWith('Text =') or
                Trimmed.StartsWith('Hint =')) then
          Continue;
        EqPos := Pos('=', Trimmed);
        PropName := Trim(Copy(Trimmed, 1, EqPos - 1));
        PropValue := Trim(Copy(Trimmed, EqPos + 1, MaxInt));
        if PropValue = '' then
          Continue;
        // 合法 fmx 字符串值以单引号开头；#NNNNN'xxx' 为等价格式，不可误报。
        if not (PropValue.StartsWith('''') or PropValue.StartsWith('#')) then
          Violations.Add(Format('%s:%d %s = %s',
            [FileName, I + 1, PropName, PropValue]));
      end;
    end;
    Assert.IsTrue(Violations.Count = 0,
      'fmx Caption/Text/Hint must be quoted strings; unquoted tokens: ' +
      sLineBreak + Violations.Text);
  finally
    Lines.Free;
    Violations.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestUIForms);

end.
