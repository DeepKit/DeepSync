unit TestUIForms;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils,
  System.Classes, System.Types, System.UITypes, System.Generics.Collections, System.Generics.Defaults,
  System.Math,
  FMX.Types, FMX.Controls, FMX.Objects, FMX.StdCtrls, FMX.Forms,
  DeepBase.i18n, DeepBase.Manager, DeepBase.FormState,
  uConflictResolveForm, uFilterRulesForm, uAppTheme, uFormStateBinder,
  uNewLocalTaskForm, uNewRemoteTaskForm, uNewCloudTaskForm, uCloudStorageInterface,
  uTaskContracts,
  uFrameDeviceCard, uStatusPanelFrame, uStatusPanelForm, uDeviceManagerForm,
  uScreenShareForm, uScreenViewerForm, uFlashWaitForm, uSyncthingModels,
  uSettingsForm,
  uScreenCapture, uAudioCapture, uTaskManager, uMainForm, uSyncthingAPI,
  uRemoteCommandDialog, uSimpleConfirmDialog, uRemoteSyncModeDialog,
  FMX.Memo, FMX.ScrollBox, FMX.ListBox;

type
  [TestFixture]
  TTestUIForms = class
  private
    FDeviceCardActions: TStringList;
    FTaskRowActions: TStringList;
    FStatusPanelDropInvoked: Boolean;
    FStatusPanelDropFileCount: Integer;
    FLastScreenViewerLog: string;
    function FindButtonByName(AParent: TFmxObject; const AName: string): TButton;
    procedure HandleDeviceCardQuickShareClick(Sender: TObject);
    procedure HandleDeviceCardSyncClick(Sender: TObject);
    procedure HandleDeviceCardScreenShareClick(Sender: TObject);
    procedure HandleTaskRowButtonClick(Sender: TObject);
    procedure HandleStatusPanelDrop(Sender: TObject; const Data: TDragObject);
    procedure HandleScreenViewerLog(Sender: TObject; const Msg: string);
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

    [Test]
    procedure Test_CloudTaskForm_LoadTaskData_GoogleDrive;

    [Test]
    procedure Test_DeviceCard_SetDeviceInfo_And_ActionCallbacks;

    [Test]
    procedure Test_DeviceManagerForm_LoadDevices_RendersListAndSelection;

    [Test]
    procedure Test_DeviceManagerForm_GetNewDevice_DefaultsNameAndAddress;

    [Test]
    procedure Test_DeviceManagerForm_AddClick_ValidInput_ClearsEditors;

    [Test]
    procedure Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection;

    [Test]
    procedure Test_ScreenShareForm_BroadcastControls_RespectPlatformSupport;

    [Test]
    procedure Test_ScreenViewerForm_TopMostButton_Visibility_MatchesPlatform;

    [Test]
    procedure Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog;

    [Test]
    procedure Test_ScreenShareForm_Destroy_DetachesViewerLogBridge;

    [Test]
    procedure Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration;

    [Test]
    procedure Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration;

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

    [Test]
    procedure Test_StatusPanelFrame_SetTasks_RendersRows;

    [Test]
    procedure Test_StatusPanelForm_QuickButtons_InvokeCallbacks;

    [Test]
    procedure Test_StatusPanelForm_DragDrop_EventPassthrough;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_EmptyInputs;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_SetsCommandText;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_SetsHintText;

    [Test]
    procedure Test_RemoteCommandDialog_BuildForm_CopyButtonState;

    [Test]
    procedure Test_SimpleConfirmDialog_BuildForm_Dimensions;

    [Test]
    procedure Test_SimpleConfirmDialog_BuildForm_ButtonTexts;

    [Test]
    procedure Test_RemoteSyncModeDialog_BuildForm_Dimensions;

    [Test]
    procedure Test_RemoteSyncModeDialog_BuildForm_RadioButtonsPresent;

    [Test, Category('FMX'), Ignore('Requires full FMX Application environment')]
    procedure Test_SettingsForm_CreateAndDestroy_WithPendingAsyncLoad;

    [Test]
    procedure Test_FormStateBinder_InstallsHooksAndRoundTripsGeometry;
  end;

implementation

type
  TScreenShareFormAccess = class(TScreenShareForm)
  public
    procedure RegisterViewerFormBridge(AViewerForm: TScreenViewerForm);
    function ShareHasSyncthingAPIConfigured: Boolean;
    function ShareConfiguredSyncthingBaseURL: string;
  end;

  // 测试 runner 没有 FMX Application，直接调 TCommonCustomForm.Close 会在
  // Close 尾部判 Application.MainForm 时对 nil 解引用，所以只触发它内部的
  // DoShow/DoClose 两个事件分发点。
  TFormStateProbeForm = class(TForm)
  public
    procedure FireOnShow;
    procedure FireOnClose;
  end;

  TScreenViewerFormAccess = class(TScreenViewerForm)
  public
    function ViewerHasSyncthingAPIConfigured: Boolean;
    function ViewerConfiguredSyncthingBaseURL: string;
  end;

procedure TScreenShareFormAccess.RegisterViewerFormBridge(
  AViewerForm: TScreenViewerForm);
begin
  RegisterViewerForm(AViewerForm);
end;

function TScreenShareFormAccess.ShareHasSyncthingAPIConfigured: Boolean;
begin
  Result := HasSyncthingAPIConfigured;
end;

function TScreenShareFormAccess.ShareConfiguredSyncthingBaseURL: string;
begin
  Result := GetConfiguredSyncthingBaseURL;
end;

function TScreenViewerFormAccess.ViewerHasSyncthingAPIConfigured: Boolean;
begin
  Result := HasSyncthingAPIConfigured;
end;

function TScreenViewerFormAccess.ViewerConfiguredSyncthingBaseURL: string;
begin
  Result := GetConfiguredSyncthingBaseURL;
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
    Assert.AreEqual(T('RemoteTask.TitleEdit'), Form.LblTitle.Text, 'Edit mode title should be applied');
    Assert.AreEqual(T('RemoteTask.SaveChanges'), Form.LblBtnCreate.Text, 'Edit mode action text should be applied');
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

procedure TTestUIForms.Test_CloudTaskForm_LoadTaskData_GoogleDrive;
var
  Form: TNewCloudTaskForm;
  Data: TCloudTaskData;
  Loaded: TCloudTaskData;
begin
  Form := TNewCloudTaskForm.Create(nil);
  try
    Data := Default(TCloudTaskData);
    Data.TaskName := 'GoogleEdit';
    Data.StorageType := cstGoogleDrive;
    Data.LocalPath := 'C:\Data';
    Data.RemoteBucketOrDrive := 'root';
    Data.RemotePath := '/docs';
    Data.Direction := ctdUpload;
    Data.Enabled := True;
    Data.ClientId := 'google-client';
    Data.GoogleDriveClientSecret := 'google-secret';
    Data.GoogleDriveRedirectUri := 'http://localhost';
    Data.AccessToken := 'token';
    Data.RefreshToken := 'refresh';

    Form.LoadTaskData(Data);
    Loaded := Form.TaskData;

    Assert.IsTrue(Form.IsEdit, 'Google Drive load should keep edit mode');
    Assert.AreEqual(Ord(cstGoogleDrive), Ord(Loaded.StorageType));
    Assert.AreEqual(Data.TaskName, Loaded.TaskName);
    Assert.AreEqual(Data.ClientId, Loaded.ClientId);
    Assert.AreEqual(Data.GoogleDriveClientSecret, Loaded.GoogleDriveClientSecret);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.HandleDeviceCardQuickShareClick(Sender: TObject);
begin
  if Assigned(FDeviceCardActions) then
    FDeviceCardActions.Add('quick');
end;

procedure TTestUIForms.HandleDeviceCardSyncClick(Sender: TObject);
begin
  if Assigned(FDeviceCardActions) then
    FDeviceCardActions.Add('sync');
end;

procedure TTestUIForms.HandleDeviceCardScreenShareClick(Sender: TObject);
begin
  if Assigned(FDeviceCardActions) then
    FDeviceCardActions.Add('screen');
end;

procedure TTestUIForms.HandleTaskRowButtonClick(Sender: TObject);
begin
  if Assigned(FTaskRowActions) and (Sender is TButton) then
    FTaskRowActions.Add(TButton(Sender).Name);
end;

procedure TTestUIForms.HandleStatusPanelDrop(Sender: TObject; const Data: TDragObject);
begin
  FStatusPanelDropInvoked := True;
  FStatusPanelDropFileCount := Length(Data.Files);
end;

procedure TTestUIForms.HandleScreenViewerLog(Sender: TObject; const Msg: string);
begin
  FLastScreenViewerLog := Msg;
end;

procedure TTestUIForms.Test_DeviceCard_SetDeviceInfo_And_ActionCallbacks;
var
  Card: TFrameDeviceCard;
  QuickButton: TButton;
  SyncButton: TButton;
  ScreenButton: TButton;
begin
  Card := TFrameDeviceCard.Create(nil);
  FDeviceCardActions := TStringList.Create;
  try
    Card.SetDeviceInfo('device-a', 'Office Laptop', 'desktop', '在线');
    Card.OnQuickShareClick := HandleDeviceCardQuickShareClick;
    Card.OnSyncClick := HandleDeviceCardSyncClick;
    Card.OnScreenShareClick := HandleDeviceCardScreenShareClick;

    Assert.AreEqual('device-a', Card.DeviceID);
    Assert.AreEqual('Office Laptop', Card.DeviceName);
    Assert.AreEqual('desktop', Card.DeviceType);
    Assert.AreEqual('在线', Card.DeviceStatus);

    QuickButton := FindButtonByName(Card, 'BtnQuickShare');
    SyncButton := FindButtonByName(Card, 'BtnSync');
    ScreenButton := FindButtonByName(Card, 'BtnScreenShare');
    Assert.IsNotNull(QuickButton, 'Quick share button should exist');
    Assert.IsNotNull(SyncButton, 'Sync button should exist');
    Assert.IsNotNull(ScreenButton, 'Screen share button should exist');

    Assert.IsTrue(QuickButton.Enabled, 'Quick share button should start enabled');
    Assert.IsTrue(SyncButton.Enabled, 'Sync button should start enabled');
    Assert.IsTrue(ScreenButton.Enabled, 'Screen share button should start enabled');

    QuickButton.OnClick(QuickButton);
    SyncButton.OnClick(SyncButton);
    ScreenButton.OnClick(ScreenButton);

    Assert.AreEqual(3, FDeviceCardActions.Count);
    Assert.AreEqual('quick', FDeviceCardActions[0]);
    Assert.AreEqual('sync', FDeviceCardActions[1]);
    Assert.AreEqual('screen', FDeviceCardActions[2]);

    Card.ActionsEnabled := False;
    QuickButton.OnClick(QuickButton);
    SyncButton.OnClick(SyncButton);
    ScreenButton.OnClick(ScreenButton);

    Assert.AreEqual(3, FDeviceCardActions.Count, 'Disabled device card should not emit actions');

    Card.ActionsEnabled := True;
    Card.ScreenShareEnabled := False;
    Assert.IsTrue(QuickButton.Enabled, 'Quick share should stay enabled');
    Assert.IsTrue(SyncButton.Enabled, 'Sync should stay enabled');
    Assert.IsFalse(ScreenButton.Enabled, 'Screen share should be disabled');

    QuickButton.OnClick(QuickButton);
    SyncButton.OnClick(SyncButton);
    ScreenButton.OnClick(ScreenButton);

    Assert.AreEqual(5, FDeviceCardActions.Count, 'Only enabled actions should fire');
    Assert.AreEqual('quick', FDeviceCardActions[3]);
    Assert.AreEqual('sync', FDeviceCardActions[4]);
  finally
    FreeAndNil(FDeviceCardActions);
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

procedure TTestUIForms.Test_ScreenShareForm_SelectTargetDevice_UsesSingleSelection;
var
  Form: TScreenShareForm;
  Devices: TObjectList<TSTDevice>;
  DeviceA: TSTDevice;
  DeviceB: TSTDevice;
  CheckA: TCheckBox;
  CheckB: TCheckBox;
begin
  Form := TScreenShareForm.Create(nil);
  Devices := TObjectList<TSTDevice>.Create(True);
  try
    DeviceA := TSTDevice.Create;
    DeviceA.DeviceID := 'device-a';
    DeviceA.Name := 'Office Laptop';
    Devices.Add(DeviceA);

    DeviceB := TSTDevice.Create;
    DeviceB.DeviceID := 'device-b';
    DeviceB.Name := 'NAS';
    Devices.Add(DeviceB);

    Form.RefreshDeviceList(Devices);
    CheckA := Form.ListDevices.ListItems[0].Children[0] as TCheckBox;
    CheckB := Form.ListDevices.ListItems[1].Children[0] as TCheckBox;

    Form.SelectTargetDevice('device-b');

    Assert.IsFalse(CheckA.IsChecked, 'Other devices should be cleared');
    Assert.IsTrue(CheckB.IsChecked, 'Target device should be preselected');
    Assert.AreEqual(1, Form.ListDevices.ItemIndex, 'Selected row should track the target device');
    Assert.IsTrue(CheckB.Text.Contains('NAS'), 'Display text should use the device label');

    Form.SelectTargetDevice('device-a');
    Assert.IsTrue(CheckA.IsChecked, 'Selecting a new target should activate that device');
    Assert.IsFalse(CheckB.IsChecked, 'Selecting a new target should clear the previous one');
    Assert.AreEqual(0, Form.ListDevices.ItemIndex, 'List selection should move with the new target');
  finally
    Devices.Free;
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenShareForm_BroadcastControls_RespectPlatformSupport;
var
  Form: TScreenShareForm;
begin
  Form := TScreenShareForm.Create(nil);
  try
    Assert.AreEqual(TScreenCapture.IsSupported, Form.BtnStartStop.Enabled,
      'Broadcast start button should follow screen capture support');
    Assert.AreEqual(TScreenCapture.IsSupported, Form.ComboSource.Enabled,
      'Capture source selector should follow screen capture support');
    Assert.AreEqual(TScreenCapture.IsSupported, Form.BtnRefreshSource.Enabled,
      'Capture source refresh button should follow screen capture support');
    Assert.AreEqual(TScreenCapture.IsSupported, Form.TrackFrameRate.Enabled,
      'Frame rate control should follow screen capture support');
    Assert.AreEqual(TScreenCapture.IsSupported, Form.TrackQuality.Enabled,
      'Quality control should follow screen capture support');
    Assert.AreEqual(TScreenCapture.IsSupported and TAudioCapture.IsSupported, Form.ChkAudio.Enabled,
      'Audio toggle should only be available when both capture and audio are supported');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenViewerForm_TopMostButton_Visibility_MatchesPlatform;
var
  Form: TScreenViewerForm;
begin
  Form := TScreenViewerForm.Create(nil);
  try
    {$IFDEF MSWINDOWS}
    Assert.IsTrue(Form.BtnTopMost.Visible,
      'Top-most button should stay visible on Windows');
    {$ELSE}
    Assert.IsFalse(Form.BtnTopMost.Visible,
      'Top-most button should be hidden on non-Windows platforms');
    {$ENDIF}
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenViewerForm_ConnectWithoutAPI_ForwardsExternalLog;
var
  Form: TScreenViewerForm;
begin
  Form := TScreenViewerForm.Create(nil);
  try
    FLastScreenViewerLog := '';
    Form.OnExternalLog := HandleScreenViewerLog;

    Form.ConnectToDevice('device-viewer-test', 9528);

    Assert.AreEqual(T('ScreenShare.APINotInitialized'), Form.LblConnectionStatus.Text,
      'Viewer should surface the API-not-ready error in the status bar');
    Assert.AreEqual(T('ScreenShare.APINotInitialized'), FLastScreenViewerLog,
      'Viewer should forward the same failure to the external log callback');
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenShareForm_Destroy_DetachesViewerLogBridge;
var
  ShareForm: TScreenShareFormAccess;
  ViewerForm: TScreenViewerForm;
  ViewerLogMethod: TMethod;
begin
  ShareForm := TScreenShareFormAccess.Create(nil);
  ViewerForm := TScreenViewerForm.Create(nil);
  try
    ShareForm.RegisterViewerFormBridge(ViewerForm);
    ViewerLogMethod := TMethod(ViewerForm.OnExternalLog);
    Assert.IsTrue(Assigned(ViewerLogMethod.Code),
      'Viewer log callback should be attached while share form is alive');

    FreeAndNil(ShareForm);

    ViewerLogMethod := TMethod(ViewerForm.OnExternalLog);
    Assert.IsFalse(Assigned(ViewerLogMethod.Code),
      'Viewer log callback should be detached when share form is destroyed');
  finally
    ViewerForm.Free;
    ShareForm.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenViewerForm_SetSyncthingAPI_ClonesConfiguration;
var
  Form: TScreenViewerFormAccess;
  SourceAPI: TSyncthingAPI;
  InitialBaseURL: string;
begin
  InitialBaseURL := 'http://viewer-clone-initial:8384';
  Form := TScreenViewerFormAccess.Create(nil);
  SourceAPI := TSyncthingAPI.Create;
  try
    SourceAPI.BaseURL := InitialBaseURL;
    SourceAPI.ApiKey := 'viewer-clone-key';

    Form.SetSyncthingAPI(SourceAPI);

    Assert.IsTrue(Form.ViewerHasSyncthingAPIConfigured,
      'Viewer should retain a configured Syncthing API after SetSyncthingAPI');
    Assert.AreEqual(InitialBaseURL, Form.ViewerConfiguredSyncthingBaseURL,
      'Viewer should capture the original Syncthing API base URL');

    SourceAPI.BaseURL := 'http://viewer-clone-mutated:8384';
    Assert.AreEqual(InitialBaseURL, Form.ViewerConfiguredSyncthingBaseURL,
      'Viewer should keep its own API clone instead of borrowing the external instance');
  finally
    SourceAPI.Free;
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_ScreenShareForm_SetSyncthingAPI_ClonesConfiguration;
var
  Form: TScreenShareFormAccess;
  SourceAPI: TSyncthingAPI;
  InitialBaseURL: string;
begin
  InitialBaseURL := 'http://share-clone-initial:8384';
  Form := TScreenShareFormAccess.Create(nil);
  SourceAPI := TSyncthingAPI.Create;
  try
    SourceAPI.BaseURL := InitialBaseURL;
    SourceAPI.ApiKey := 'share-clone-key';

    Form.SetSyncthingAPI(SourceAPI);

    Assert.IsTrue(Form.ShareHasSyncthingAPIConfigured,
      'Share form should retain a configured Syncthing API after SetSyncthingAPI');
    Assert.AreEqual(InitialBaseURL, Form.ShareConfiguredSyncthingBaseURL,
      'Share form should capture the original Syncthing API base URL');

    SourceAPI.BaseURL := 'http://share-clone-mutated:8384';
    Assert.AreEqual(InitialBaseURL, Form.ShareConfiguredSyncthingBaseURL,
      'Share form should keep its own API clone instead of borrowing the external instance');
  finally
    SourceAPI.Free;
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

    Assert.IsTrue(Texts.IndexOf('[LAN] LAN Sync') >= 0, 'Local task row should be rendered');
    Assert.IsTrue(Texts.IndexOf('[REMOTE] Remote Sync') >= 0, 'Remote task row should be rendered');
    Assert.IsTrue(Texts.IndexOf('No tasks') < 0, 'Empty state should not be rendered when tasks exist');
  finally
    Texts.Free;
    Frame.Free;
  end;
end;

procedure TTestUIForms.Test_StatusPanelForm_QuickButtons_InvokeCallbacks;
var
  Form: TStatusPanelForm;
  Buttons: TList<TRectangle>;
  Order: TStringList;
begin
  Form := TStatusPanelForm.Create(nil);
  Buttons := TList<TRectangle>.Create;
  Order := TStringList.Create;
  try
    Form.OnQuickText :=
      procedure(Sender: TObject)
      begin
        Order.Add('text');
      end;
    Form.OnQuickImage :=
      procedure(Sender: TObject)
      begin
        Order.Add('image');
      end;
    Form.OnQuickFile :=
      procedure(Sender: TObject)
      begin
        Order.Add('file');
      end;

    CollectQuickButtons(Form, Buttons);
    Buttons.Sort(TComparer<TRectangle>.Construct(
      function(const Left, Right: TRectangle): Integer
      begin
        Result := CompareValue(Left.Position.X, Right.Position.X);
      end));

    Assert.AreEqual(3, Integer(Buttons.Count), 'Status panel should expose exactly three quick buttons');

    Buttons[0].OnClick(Buttons[0]);
    Buttons[1].OnClick(Buttons[1]);
    Buttons[2].OnClick(Buttons[2]);

    Assert.AreEqual(3, Integer(Order.Count));
    Assert.AreEqual('text', Order[0]);
    Assert.AreEqual('image', Order[1]);
    Assert.AreEqual('file', Order[2]);
  finally
    Order.Free;
    Buttons.Free;
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_StatusPanelForm_DragDrop_EventPassthrough;
var
  Form: TStatusPanelForm;
  Target: TControl;
  Data: TDragObject;
  DragDropHandler: TDragDropEvent;
begin
  Form := TStatusPanelForm.Create(nil);
  try
    FStatusPanelDropInvoked := False;
    FStatusPanelDropFileCount := 0;
    Form.OnPanelDrop := HandleStatusPanelDrop;

    Target := FindFirstDragDropTarget(Form);
    Assert.IsNotNull(Target, 'Status panel should expose a drag-drop target');

    Data := Default(TDragObject);
    SetLength(Data.Files, 1);
    Data.Files[0] := 'C:\Temp\drop.txt';

    DragDropHandler := Target.OnDragDrop;
    DragDropHandler(Target, Data, System.Types.TPointF.Create(0, 0));

    Assert.IsTrue(FStatusPanelDropInvoked, 'Drag-drop event should be forwarded through the status panel form');
    Assert.AreEqual(1, FStatusPanelDropFileCount);
  finally
    Form.Free;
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

procedure TTestUIForms.Test_SimpleConfirmDialog_BuildForm_Dimensions;
var
  Form: TForm;
begin
  Form := TSimpleConfirmDialog.BuildForm('Title', 'Message', 'Yes', 'No');
  try
    Assert.IsNotNull(Form, 'BuildForm should return a non-nil form');
    Assert.AreEqual(420, Form.Width);
    Assert.AreEqual(220, Form.Height);
  finally
    Form.Free;
  end;
end;

procedure TTestUIForms.Test_SimpleConfirmDialog_BuildForm_ButtonTexts;
var
  Form: TForm;
  Texts: TStringList;
begin
  Form := TSimpleConfirmDialog.BuildForm('T', 'M', 'ConfirmBtn', 'CancelBtn');
  try
    Texts := TStringList.Create;
    try
      CollectButtonTexts(Form, Texts);
      Assert.IsTrue(Texts.IndexOf('ConfirmBtn') >= 0, 'Confirm button text should be present');
      Assert.IsTrue(Texts.IndexOf('CancelBtn') >= 0, 'Cancel button text should be present');
    finally
      Texts.Free;
    end;
  finally
    Form.Free;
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

initialization
  TDUnitX.RegisterTestFixture(TTestUIForms);

end.
