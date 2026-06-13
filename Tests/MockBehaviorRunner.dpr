program MockBehaviorRunner;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  FireDAC.ConsoleUI.Wait,
  DeepBase.AIErrorHandler.Bootstrap,
  TestAgentIPC in 'TestAgentIPC.pas',
  TestSyncthingManagement in 'TestSyncthingManagement.pas',
  TestUIForms in 'TestUIForms.pas',
  TestUserBehavior in 'TestUserBehavior.pas',
  TestTaskManager in 'TestTaskManager.pas';

type
  TTestProc = reference to procedure;

procedure RunTest(const AName: string; const AProc: TTestProc; var AFailures: Integer);
begin
  try
    AProc();
    Writeln('[PASS] ' + AName);
  except
    on E: Exception do
    begin
      Inc(AFailures);
      Writeln('[FAIL] ' + AName + ' :: ' + E.ClassName + ' :: ' + E.Message);
    end;
  end;
end;

var
  Failures: Integer;
  UIFormsFixture: TTestUIForms;
  UserBehaviorFixture: TTestUserBehavior;
  TaskManagerFixture: TTestTaskManager;
  SyncthingFixture: TTestSyncthingManagement;
  AgentIPCFixture: TTestAgentIPC;
begin
  ReportMemoryLeaksOnShutdown := False;
  InstallAIErrorHandlerForTests;
  Failures := 0;

  UIFormsFixture := TTestUIForms.Create;
  try
    RunTest('TTestUIForms.Test_MainForm_LocalTaskListItem_BuildsFiveButtons',
      procedure
      begin
        UIFormsFixture.Test_MainForm_LocalTaskListItem_BuildsFiveButtons;
      end,
      Failures);

    RunTest('TTestUIForms.Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption',
      procedure
      begin
        UIFormsFixture.Test_MainForm_LocalTaskListItem_RunningTask_UsesPauseCaption;
      end,
      Failures);
  finally
    UIFormsFixture.Free;
  end;

  UserBehaviorFixture := TTestUserBehavior.Create;
  try
    RunTest('TTestUserBehavior.Test_User_ClickMainHeaderButtons',
      procedure
      begin
        UserBehaviorFixture.Setup;
        try
          UserBehaviorFixture.Test_User_ClickMainHeaderButtons;
        finally
          UserBehaviorFixture.TearDown;
        end;
      end,
      Failures);

    RunTest('TTestUserBehavior.Test_User_ClickLocalTaskRowButtons',
      procedure
      begin
        UserBehaviorFixture.Setup;
        try
          UserBehaviorFixture.Test_User_ClickLocalTaskRowButtons;
        finally
          UserBehaviorFixture.TearDown;
        end;
      end,
      Failures);
  finally
    UserBehaviorFixture.Free;
  end;

  TaskManagerFixture := TTestTaskManager.Create;
  try
    RunTest('TTestTaskManager.Test_DeleteLocalTask',
      procedure
      begin
        TaskManagerFixture.Setup;
        try
          TaskManagerFixture.Test_DeleteLocalTask;
        finally
          TaskManagerFixture.TearDown;
        end;
      end,
      Failures);

    RunTest('TTestTaskManager.Test_DeleteRemoteTask',
      procedure
      begin
        TaskManagerFixture.Setup;
        try
          TaskManagerFixture.Test_DeleteRemoteTask;
        finally
          TaskManagerFixture.TearDown;
        end;
      end,
      Failures);

    RunTest('TTestTaskManager.Test_LocalTaskResumeState_PersistsAcrossRestart',
      procedure
      begin
        TaskManagerFixture.Setup;
        try
          TaskManagerFixture.Test_LocalTaskResumeState_PersistsAcrossRestart;
        finally
          TaskManagerFixture.TearDown;
        end;
      end,
      Failures);
  finally
    TaskManagerFixture.Free;
  end;

  SyncthingFixture := TTestSyncthingManagement.Create;
  try
    RunTest('TTestSyncthingManagement.Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath',
      procedure
      begin
        SyncthingFixture.Test_SyncthingProcess_FindSyncthing_AcceptsDirectoryPath;
      end,
      Failures);
  finally
    SyncthingFixture.Free;
  end;

  AgentIPCFixture := TTestAgentIPC.Create;
  try
    RunTest('TTestAgentIPC.AgentSupportsLocalTaskWriteCommands',
      procedure
      begin
        AgentIPCFixture.AgentSupportsLocalTaskWriteCommands;
      end,
      Failures);

    RunTest('TTestAgentIPC.AgentRealtimeLocalTaskLeavesPreparingState',
      procedure
      begin
        AgentIPCFixture.AgentRealtimeLocalTaskLeavesPreparingState;
      end,
      Failures);
  finally
    AgentIPCFixture.Free;
  end;

  if Failures > 0 then
  begin
    Writeln(Format('Mock behavior regression failed: %d test(s)', [Failures]));
    ExitCode := 1;
    Exit;
  end;

  Writeln('Mock behavior regression passed: 10 test(s).');
end.
