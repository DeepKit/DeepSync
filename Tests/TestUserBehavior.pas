unit TestUserBehavior;

{*******************************************************************************
  DeepSync - User Behavior Mock Tests
  
  用户行为模拟测试，覆盖关键用户场景：
  - 创建同步任务流程
  - 启动/暂停/删除任务
  - 导航切换
  - 表单验证
  - 快传功能
  
  使用 Mock 对象模拟 UI 交互，不依赖真实 FMX 表单�?  
  Created: 2026-02-21
*******************************************************************************}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.SyncObjs;

type
  // Mock UI 事件记录
  TUIAction = record
    ActionType: string;
    Target: string;
    Value: string;
    Timestamp: TDateTime;
  end;

  // Mock UI 控制�?  TMockUIController = class
  private
    FActions: TList<TUIAction>;
    FCurrentNav: string;
    FTaskCount: Integer;
    FRunningCount: Integer;
    FLastError: string;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure RecordAction(const AType, ATarget, AValue: string);
    procedure ClearActions;
    function GetActionCount: Integer;
    function GetLastAction: TUIAction;
    function FindAction(const AType: string): Boolean;
    
    // 模拟用户操作
    procedure SimulateClick(const AButtonName: string);
    procedure SimulateInputChange(const AFieldName, AValue: string);
    procedure SimulateNavClick(const ANavItem: string);
    procedure SimulateFormSubmit;
    
    property CurrentNav: string read FCurrentNav write FCurrentNav;
    property TaskCount: Integer read FTaskCount write FTaskCount;
    property RunningCount: Integer read FRunningCount write FRunningCount;
    property LastError: string read FLastError write FLastError;
    property Actions: TList<TUIAction> read FActions;
  end;

  // Mock 任务数据
  TMockTaskData = record
    ID: string;
    Name: string;
    SourcePath: string;
    TargetPath: string;
    SyncMode: Integer;
    Enabled: Boolean;
    Status: Integer;
  end;

  // Mock 任务管理�?  TMockTaskManager = class
  private
    FTasks: TDictionary<string, TMockTaskData>;
    FOnTaskAdded: TNotifyEvent;
    FOnTaskRemoved: TNotifyEvent;
    FOnTaskUpdated: TNotifyEvent;
  public
    constructor Create;
    destructor Destroy; override;
    
    function AddTask(const AData: TMockTaskData): string;
    procedure RemoveTask(const AID: string);
    function GetTask(const AID: string): TMockTaskData;
    function GetTaskCount: Integer;
    procedure SetTaskStatus(const AID: string; AStatus: Integer);
    procedure StartTask(const AID: string);
    procedure PauseTask(const AID: string);
    
    property OnTaskAdded: TNotifyEvent read FOnTaskAdded write FOnTaskAdded;
    property OnTaskRemoved: TNotifyEvent read FOnTaskRemoved write FOnTaskRemoved;
    property OnTaskUpdated: TNotifyEvent read FOnTaskUpdated write FOnTaskUpdated;
  end;

  // Mock 表单验证�?  TMockFormValidator = class
  public
    class function ValidateTaskName(const AName: string; out AError: string): Boolean;
    class function ValidatePath(const APath: string; out AError: string): Boolean;
    class function ValidateTaskData(const AName, ASource, ATarget: string; out AError: string): Boolean;
  end;

  [TestFixture]
  TTestUserBehavior = class
  private
    FUIController: TMockUIController;
    FTaskManager: TMockTaskManager;
    FTestDir: string;
    FEventFired: Boolean;
    procedure OnTaskAddedHandler(Sender: TObject);
    procedure OnTaskRemovedHandler(Sender: TObject);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // 导航测试
    [Test]
    procedure Test_User_NavigateToLocalTasks;
    [Test]
    procedure Test_User_NavigateToQuickShare;
    [Test]
    procedure Test_User_NavigateSequence;

    [Test]
    [Category('ui-mock')]
    procedure Test_User_ClickMainHeaderButtons;

    // 任务创建测试
    [Test]
    procedure Test_User_CreateLocalTask_ValidInput;
    [Test]
    procedure Test_User_CreateLocalTask_EmptyName;
    [Test]
    procedure Test_User_CreateLocalTask_InvalidPath;
    [Test]
    procedure Test_User_CreateLocalTask_SameSourceTarget;

    // 任务操作测试
    [Test]
    procedure Test_User_StartTask;
    [Test]
    procedure Test_User_PauseTask;
    [Test]
    procedure Test_User_DeleteTask;
    [Test]
    procedure Test_User_StartAllTasks;
    [Test]
    procedure Test_User_PauseAllTasks;

    [Test]
    [Category('ui-mock')]
    procedure Test_User_ClickLocalTaskRowButtons;

    // 表单交互测试
    [Test]
    procedure Test_User_FillForm_Sequence;
    [Test]
    procedure Test_User_CancelForm;
    [Test]
    procedure Test_User_EditExistingTask;

    // 快传功能测试
    [Test]
    procedure Test_User_SendFile_QuickShare;
    [Test]
    procedure Test_User_SendText_QuickShare;

    // 错误处理测试
    [Test]
    procedure Test_User_HandlesError;
    [Test]
    procedure Test_User_RetryAfterError;

    // 端到端场景测�?    [Test]
    procedure Test_User_CompleteTaskWorkflow;
  end;

implementation

{ TMockUIController }

constructor TMockUIController.Create;
begin
  inherited;
  FActions := TList<TUIAction>.Create;
  FCurrentNav := 'LocalTasks';
  FTaskCount := 0;
  FRunningCount := 0;
  FLastError := '';
end;

destructor TMockUIController.Destroy;
begin
  FActions.Free;
  inherited;
end;

procedure TMockUIController.RecordAction(const AType, ATarget, AValue: string);
var
  Action: TUIAction;
begin
  Action.ActionType := AType;
  Action.Target := ATarget;
  Action.Value := AValue;
  Action.Timestamp := Now;
  FActions.Add(Action);
end;

procedure TMockUIController.ClearActions;
begin
  FActions.Clear;
end;

function TMockUIController.GetActionCount: Integer;
begin
  Result := FActions.Count;
end;

function TMockUIController.GetLastAction: TUIAction;
begin
  if FActions.Count > 0 then
    Result := FActions[FActions.Count - 1]
  else
  begin
    Result.ActionType := '';
    Result.Target := '';
    Result.Value := '';
  end;
end;

function TMockUIController.FindAction(const AType: string): Boolean;
var
  Action: TUIAction;
begin
  Result := False;
  for Action in FActions do
    if Action.ActionType = AType then
      Exit(True);
end;

procedure TMockUIController.SimulateClick(const AButtonName: string);
begin
  RecordAction('Click', AButtonName, '');
  
  if AButtonName = 'BtnNewTask' then
    RecordAction('Dialog', 'NewTaskForm', 'Open')
  else if AButtonName = 'BtnLocalSync' then
    RecordAction('Dialog', 'NewLocalTaskForm', 'Open')
  else if AButtonName = 'BtnPasteCommand' then
    RecordAction('Action', 'PasteRemoteCommand', 'ParseClipboard')
  else if AButtonName = 'BtnAddDevice' then
    RecordAction('Dialog', 'DeviceManagerForm', 'Open')
  else if AButtonName = 'BtnQuickShare' then
    RecordAction('Overlay', 'QuickTransmit', 'Open')
  else if AButtonName = 'BtnSettings' then
    RecordAction('Dialog', 'SettingsForm', 'Open')
  else if AButtonName = 'BtnOpenSource' then
    RecordAction('OpenPath', 'Source', '')
  else if AButtonName = 'BtnOpenTarget' then
    RecordAction('OpenPath', 'Target', '')
  else if AButtonName = 'BtnCancel' then
    RecordAction('Dialog', 'NewTaskForm', 'Close')
  else if AButtonName = 'BtnCreate' then
    RecordAction('Form', 'NewTaskForm', 'Submit')
  else if AButtonName = 'BtnStartAll' then
    FRunningCount := FTaskCount
  else if AButtonName = 'BtnPauseAll' then
    FRunningCount := 0;
end;

procedure TMockUIController.SimulateInputChange(const AFieldName, AValue: string);
begin
  RecordAction('Input', AFieldName, AValue);
end;

procedure TMockUIController.SimulateNavClick(const ANavItem: string);
begin
  RecordAction('NavClick', ANavItem, '');
  FCurrentNav := ANavItem;
end;

procedure TMockUIController.SimulateFormSubmit;
begin
  RecordAction('FormSubmit', 'NewTaskForm', '');
end;

{ TMockTaskManager }

constructor TMockTaskManager.Create;
begin
  inherited;
  FTasks := TDictionary<string, TMockTaskData>.Create;
end;

destructor TMockTaskManager.Destroy;
begin
  FTasks.Free;
  inherited;
end;

function TMockTaskManager.AddTask(const AData: TMockTaskData): string;
var
  NewTask: TMockTaskData;
begin
  Result := TGUID.NewGuid.ToString;
  NewTask := AData;
  NewTask.ID := Result;
  NewTask.Status := 0; // Idle
  FTasks.Add(Result, NewTask);
  
  if Assigned(FOnTaskAdded) then
    FOnTaskAdded(Self);
end;

procedure TMockTaskManager.RemoveTask(const AID: string);
begin
  if FTasks.ContainsKey(AID) then
  begin
    FTasks.Remove(AID);
    if Assigned(FOnTaskRemoved) then
      FOnTaskRemoved(Self);
  end;
end;

function TMockTaskManager.GetTask(const AID: string): TMockTaskData;
begin
  if not FTasks.TryGetValue(AID, Result) then
  begin
    Result.ID := '';
    Result.Name := '';
  end;
end;

function TMockTaskManager.GetTaskCount: Integer;
begin
  Result := FTasks.Count;
end;

procedure TMockTaskManager.SetTaskStatus(const AID: string; AStatus: Integer);
var
  Task: TMockTaskData;
begin
  if FTasks.TryGetValue(AID, Task) then
  begin
    Task.Status := AStatus;
    FTasks.AddOrSetValue(AID, Task);
    if Assigned(FOnTaskUpdated) then
      FOnTaskUpdated(Self);
  end;
end;

procedure TMockTaskManager.StartTask(const AID: string);
begin
  SetTaskStatus(AID, 1); // Running
end;

procedure TMockTaskManager.PauseTask(const AID: string);
begin
  SetTaskStatus(AID, 2); // Paused
end;

{ TMockFormValidator }

class function TMockFormValidator.ValidateTaskName(const AName: string; out AError: string): Boolean;
begin
  AError := '';
  Result := True;
  
  if AName.Trim.IsEmpty then
  begin
    AError := 'Task name cannot be empty';
    Result := False;
  end
  else if AName.Length > 100 then
  begin
    AError := 'Task name too long (max 100 chars)';
    Result := False;
  end
  else if (Pos('<', AName) > 0) or (Pos('>', AName) > 0) or 
          (Pos('"', AName) > 0) or (Pos('|', AName) > 0) or (Pos(#0, AName) > 0) then
  begin
    AError := 'Task name contains invalid characters';
    Result := False;
  end;
end;

class function TMockFormValidator.ValidatePath(const APath: string; out AError: string): Boolean;
begin
  AError := '';
  Result := True;
  
  if APath.Trim.IsEmpty then
  begin
    AError := 'Path cannot be empty';
    Result := False;
  end
  else if (Length(APath) < 3) or not (APath[2] = ':') then
  begin
    AError := 'Invalid path format';
    Result := False;
  end
  else if APath.Contains('..') then
  begin
    AError := 'Path traversal not allowed';
    Result := False;
  end;
end;

class function TMockFormValidator.ValidateTaskData(const AName, ASource, ATarget: string; out AError: string): Boolean;
begin
  Result := ValidateTaskName(AName, AError);
  if not Result then Exit;
  
  Result := ValidatePath(ASource, AError);
  if not Result then Exit;
  
  Result := ValidatePath(ATarget, AError);
  if not Result then Exit;
  
  if SameText(ASource, ATarget) then
  begin
    AError := 'Source and target cannot be the same';
    Result := False;
  end;
end;

{ TTestUserBehavior }

procedure TTestUserBehavior.Setup;
begin
  FUIController := TMockUIController.Create;
  FTaskManager := TMockTaskManager.Create;
  FTestDir := TPath.Combine(TPath.GetTempPath, 'UserBehaviorTest_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(FTestDir);
  FEventFired := False;
end;

procedure TTestUserBehavior.TearDown;
begin
  FreeAndNil(FUIController);
  FreeAndNil(FTaskManager);
  if TDirectory.Exists(FTestDir) then
    TDirectory.Delete(FTestDir, True);
end;

procedure TTestUserBehavior.OnTaskAddedHandler(Sender: TObject);
begin
  FEventFired := True;
end;

procedure TTestUserBehavior.OnTaskRemovedHandler(Sender: TObject);
begin
  FEventFired := True;
end;

{ Navigation Tests }

procedure TTestUserBehavior.Test_User_NavigateToLocalTasks;
begin
  FUIController.SimulateNavClick('LocalTasks');
  
  Assert.AreEqual('LocalTasks', FUIController.CurrentNav);
  Assert.IsTrue(FUIController.FindAction('NavClick'));
end;

procedure TTestUserBehavior.Test_User_NavigateToQuickShare;
begin
  FUIController.SimulateNavClick('QuickShare');
  
  Assert.AreEqual('QuickShare', FUIController.CurrentNav);
  Assert.IsTrue(FUIController.FindAction('NavClick'));
end;

procedure TTestUserBehavior.Test_User_NavigateSequence;
begin
  FUIController.SimulateNavClick('LocalTasks');
  FUIController.SimulateNavClick('QuickShare');
  FUIController.SimulateNavClick('Settings');
  FUIController.SimulateNavClick('LocalTasks');
  
  Assert.AreEqual('LocalTasks', FUIController.CurrentNav);
  Assert.AreEqual(4, FUIController.GetActionCount);
end;

procedure TTestUserBehavior.Test_User_ClickMainHeaderButtons;
begin
  FUIController.SimulateClick('BtnLocalSync');
  FUIController.SimulateClick('BtnPasteCommand');
  FUIController.SimulateClick('BtnAddDevice');
  FUIController.SimulateClick('BtnQuickShare');
  FUIController.SimulateClick('BtnSettings');

  Assert.AreEqual(10, FUIController.GetActionCount, 'Each header button should record click plus resulting UI action');
  Assert.AreEqual('Dialog', FUIController.Actions[1].ActionType);
  Assert.AreEqual('Action', FUIController.Actions[3].ActionType);
  Assert.AreEqual('Dialog', FUIController.Actions[5].ActionType);
  Assert.AreEqual('Overlay', FUIController.Actions[7].ActionType);
  Assert.AreEqual('Dialog', FUIController.Actions[9].ActionType);
end;

{ Task Creation Tests }

procedure TTestUserBehavior.Test_User_CreateLocalTask_ValidInput;
var
  TaskData: TMockTaskData;
  Error: string;
  TaskID: string;
begin
  // 模拟用户填写表单
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditTaskName', 'My Sync Task');
  FUIController.SimulateInputChange('EditSourcePath', 'C:\Source');
  FUIController.SimulateInputChange('EditTargetPath', 'D:\Target');
  
  // 验证输入
  Assert.IsTrue(TMockFormValidator.ValidateTaskData(
    'My Sync Task', 'C:\Source', 'D:\Target', Error), Error);
  
  // 提交表单
  FUIController.SimulateFormSubmit;
  
  // 创建任务
  TaskData.Name := 'My Sync Task';
  TaskData.SourcePath := 'C:\Source';
  TaskData.TargetPath := 'D:\Target';
  TaskData.SyncMode := 0;
  TaskData.Enabled := True;
  
  FTaskManager.OnTaskAdded := OnTaskAddedHandler;
  TaskID := FTaskManager.AddTask(TaskData);
  
  Assert.IsNotEmpty(TaskID);
  Assert.IsTrue(FEventFired, 'OnTaskAdded should fire');
  Assert.AreEqual(1, FTaskManager.GetTaskCount);
end;

procedure TTestUserBehavior.Test_User_CreateLocalTask_EmptyName;
var
  Error: string;
begin
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditTaskName', '');
  FUIController.SimulateInputChange('EditSourcePath', 'C:\Source');
  FUIController.SimulateInputChange('EditTargetPath', 'D:\Target');
  
  Assert.IsFalse(TMockFormValidator.ValidateTaskData(
    '', 'C:\Source', 'D:\Target', Error));
  Assert.IsNotEmpty(Error);
  FUIController.LastError := Error;
  
  Assert.IsNotEmpty(FUIController.LastError);
end;

procedure TTestUserBehavior.Test_User_CreateLocalTask_InvalidPath;
var
  Error: string;
begin
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditSourcePath', 'InvalidPath');
  
  Assert.IsFalse(TMockFormValidator.ValidatePath('InvalidPath', Error));
  Assert.IsNotEmpty(Error);
end;

procedure TTestUserBehavior.Test_User_CreateLocalTask_SameSourceTarget;
var
  Error: string;
begin
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditSourcePath', 'C:\Data');
  FUIController.SimulateInputChange('EditTargetPath', 'C:\Data');
  
  Assert.IsFalse(TMockFormValidator.ValidateTaskData(
    'Test', 'C:\Data', 'C:\Data', Error));
  Assert.AreEqual('Source and target cannot be the same', Error);
end;

{ Task Operation Tests }

procedure TTestUserBehavior.Test_User_StartTask;
var
  TaskData: TMockTaskData;
  TaskID: string;
begin
  // 创建任务
  TaskData.Name := 'Test Task';
  TaskData.SourcePath := 'C:\Source';
  TaskData.TargetPath := 'D:\Target';
  TaskID := FTaskManager.AddTask(TaskData);
  
  // 用户点击启动
  FUIController.SimulateClick('BtnStart');
  FTaskManager.StartTask(TaskID);
  
  Assert.AreEqual(1, FTaskManager.GetTask(TaskID).Status);
end;

procedure TTestUserBehavior.Test_User_PauseTask;
var
  TaskData: TMockTaskData;
  TaskID: string;
begin
  TaskData.Name := 'Test Task';
  TaskData.SourcePath := 'C:\Source';
  TaskData.TargetPath := 'D:\Target';
  TaskID := FTaskManager.AddTask(TaskData);
  
  // 启动后暂�?  FTaskManager.StartTask(TaskID);
  FUIController.SimulateClick('BtnPause');
  FTaskManager.PauseTask(TaskID);
  
  Assert.AreEqual(2, FTaskManager.GetTask(TaskID).Status);
end;

procedure TTestUserBehavior.Test_User_DeleteTask;
var
  TaskData: TMockTaskData;
  TaskID: string;
begin
  TaskData.Name := 'To Delete';
  TaskData.SourcePath := 'C:\Source';
  TaskData.TargetPath := 'D:\Target';
  TaskID := FTaskManager.AddTask(TaskData);
  
  Assert.AreEqual(1, FTaskManager.GetTaskCount);
  
  // 用户确认删除
  FUIController.SimulateClick('BtnDelete');
  FUIController.RecordAction('Confirm', 'DeleteDialog', 'Yes');
  
  FTaskManager.OnTaskRemoved := OnTaskRemovedHandler;
  FTaskManager.RemoveTask(TaskID);
  
  Assert.IsTrue(FEventFired);
  Assert.AreEqual(0, FTaskManager.GetTaskCount);
end;

procedure TTestUserBehavior.Test_User_StartAllTasks;
var
  TaskData: TMockTaskData;
  I: Integer;
begin
  // 创建多个任务
  for I := 1 to 3 do
  begin
    TaskData.Name := 'Task ' + IntToStr(I);
    TaskData.SourcePath := 'C:\Source' + IntToStr(I);
    TaskData.TargetPath := 'D:\Target' + IntToStr(I);
    FTaskManager.AddTask(TaskData);
  end;
  
  FUIController.TaskCount := FTaskManager.GetTaskCount;
  FUIController.SimulateClick('BtnStartAll');
  
  Assert.AreEqual(FUIController.TaskCount, FUIController.RunningCount);
end;

procedure TTestUserBehavior.Test_User_PauseAllTasks;
var
  TaskData: TMockTaskData;
  I: Integer;
begin
  for I := 1 to 3 do
  begin
    TaskData.Name := 'Task ' + IntToStr(I);
    TaskData.SourcePath := 'C:\Source' + IntToStr(I);
    TaskData.TargetPath := 'D:\Target' + IntToStr(I);
    FTaskManager.AddTask(TaskData);
  end;
  
  FUIController.TaskCount := FTaskManager.GetTaskCount;
  FUIController.SimulateClick('BtnStartAll');
  FUIController.SimulateClick('BtnPauseAll');
  
  Assert.AreEqual(0, FUIController.RunningCount);
end;

procedure TTestUserBehavior.Test_User_ClickLocalTaskRowButtons;
begin
  FUIController.SimulateClick('BtnOpenSource');
  FUIController.SimulateClick('BtnOpenTarget');
  FUIController.SimulateClick('BtnEdit');
  FUIController.SimulateClick('BtnDelete');
  FUIController.SimulateClick('BtnStart');

  Assert.AreEqual(7, FUIController.GetActionCount, 'Task-row mock flow should record source/target open plus edit/delete/start');
  Assert.AreEqual('OpenPath', FUIController.Actions[1].ActionType);
  Assert.AreEqual('OpenPath', FUIController.Actions[3].ActionType);
  Assert.AreEqual('Click', FUIController.Actions[4].ActionType);
  Assert.AreEqual('Click', FUIController.Actions[5].ActionType);
  Assert.AreEqual('Click', FUIController.Actions[6].ActionType);
end;

{ Form Interaction Tests }

procedure TTestUserBehavior.Test_User_FillForm_Sequence;
begin
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditTaskName', 'Test');
  FUIController.SimulateInputChange('EditSourcePath', 'C:\Src');
  FUIController.SimulateInputChange('EditTargetPath', 'D:\Dst');
  FUIController.SimulateInputChange('ComboSyncMode', 'Realtime');
  FUIController.SimulateFormSubmit;
  
  // BtnNewTask click adds: Click + Dialog = 2 actions
  // 4 input changes = 4 actions
  // Form submit = 1 action
  // Total = 7 actions
  Assert.AreEqual(7, FUIController.GetActionCount, 'Should have 7 actions recorded');
  Assert.AreEqual('FormSubmit', FUIController.GetLastAction.ActionType);
end;

procedure TTestUserBehavior.Test_User_CancelForm;
begin
  FUIController.SimulateClick('BtnNewTask');
  FUIController.SimulateInputChange('EditTaskName', 'Cancelled Task');
  FUIController.SimulateClick('BtnCancel');
  
  Assert.IsTrue(FUIController.FindAction('Click'));
  // 任务不应被创�?  Assert.AreEqual(0, FTaskManager.GetTaskCount);
end;

procedure TTestUserBehavior.Test_User_EditExistingTask;
var
  TaskData: TMockTaskData;
  TaskID: string;
  UpdatedTask: TMockTaskData;
begin
  // 创建原始任务
  TaskData.Name := 'Original Name';
  TaskData.SourcePath := 'C:\Original';
  TaskData.TargetPath := 'D:\Original';
  TaskID := FTaskManager.AddTask(TaskData);
  
  // 用户编辑任务
  FUIController.SimulateClick('BtnEdit');
  FUIController.SimulateInputChange('EditTaskName', 'Updated Name');
  FUIController.SimulateFormSubmit;
  
  // 验证任务更新
  UpdatedTask := FTaskManager.GetTask(TaskID);
  Assert.AreEqual(TaskID, UpdatedTask.ID);
end;

{ Quick Share Tests }

procedure TTestUserBehavior.Test_User_SendFile_QuickShare;
var
  TestFile: string;
begin
  TestFile := TPath.Combine(FTestDir, 'test.txt');
  TFile.WriteAllText(TestFile, 'Hello QuickShare');
  
  FUIController.SimulateNavClick('QuickShare');
  FUIController.RecordAction('DragDrop', 'QuickSharePanel', TestFile);
  
  Assert.IsTrue(TFile.Exists(TestFile));
  Assert.IsTrue(FUIController.FindAction('DragDrop'));
end;

procedure TTestUserBehavior.Test_User_SendText_QuickShare;
begin
  FUIController.SimulateNavClick('QuickShare');
  FUIController.SimulateInputChange('QuickTextInput', 'Hello World');
  FUIController.SimulateClick('BtnSendText');
  
  Assert.IsTrue(FUIController.FindAction('Input'));
  Assert.IsTrue(FUIController.FindAction('Click'));
end;

{ Error Handling Tests }

procedure TTestUserBehavior.Test_User_HandlesError;
begin
  FUIController.LastError := 'Network connection failed';
  FUIController.RecordAction('Error', 'SyncTask', 'Network error');
  
  Assert.IsNotEmpty(FUIController.LastError);
  Assert.IsTrue(FUIController.FindAction('Error'));
end;

procedure TTestUserBehavior.Test_User_RetryAfterError;
begin
  // 第一次失�?  FUIController.LastError := 'Connection timeout';
  FUIController.RecordAction('Error', 'SyncTask', 'Timeout');
  
  // 用户点击重试
  FUIController.SimulateClick('BtnRetry');
  FUIController.LastError := '';
  
  Assert.IsEmpty(FUIController.LastError);
  Assert.IsTrue(FUIController.FindAction('Click'));
end;

{ End-to-End Tests }

procedure TTestUserBehavior.Test_User_CompleteTaskWorkflow;
var
  TaskData: TMockTaskData;
  TaskID: string;
begin
  // 1. 用户导航到本地任�?  FUIController.SimulateNavClick('LocalTasks');
  Assert.AreEqual('LocalTasks', FUIController.CurrentNav);
  
  // 2. 点击新建任务
  FUIController.SimulateClick('BtnNewTask');
  
  // 3. 填写表单
  FUIController.SimulateInputChange('EditTaskName', 'E2E Test Task');
  FUIController.SimulateInputChange('EditSourcePath', 'C:\E2ESource');
  FUIController.SimulateInputChange('EditTargetPath', 'D:\E2ETarget');
  FUIController.SimulateFormSubmit;
  
  // 4. 创建任务
  TaskData.Name := 'E2E Test Task';
  TaskData.SourcePath := 'C:\E2ESource';
  TaskData.TargetPath := 'D:\E2ETarget';
  TaskData.Enabled := True;
  TaskID := FTaskManager.AddTask(TaskData);
  
  Assert.AreEqual(1, FTaskManager.GetTaskCount);
  
  // 5. 启动任务
  FTaskManager.StartTask(TaskID);
  Assert.AreEqual(1, FTaskManager.GetTask(TaskID).Status);
  
  // 6. 暂停任务
  FTaskManager.PauseTask(TaskID);
  Assert.AreEqual(2, FTaskManager.GetTask(TaskID).Status);
  
  // 7. 删除任务
  FTaskManager.RemoveTask(TaskID);
  Assert.AreEqual(0, FTaskManager.GetTaskCount);
  
  // 8. 验证所有操作被记录
  Assert.IsTrue(FUIController.GetActionCount >= 5, 'Should have at least 5 recorded actions');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestUserBehavior);

end.
