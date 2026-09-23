unit TestTaskManagerSmoke;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.IOUtils,
  uTaskManager, uNewLocalTaskForm, uTaskContracts, uLogger;

type
  [TestFixture]
  TTestTaskManagerSmoke = class
  public
    [Test]
    procedure Test_CreateAndDestroy;

    [Test]
    procedure Test_AutoStartEnabledTask_DestroyImmediately_NoAV;

    [Test]
    procedure Test_AutoStartEnabledTask_StopThenDestroy_NoAV;

    [Test]
    procedure Test_MultipleAutoStartTasks_DestroyImmediately_NoAV;

    [Test]
    procedure Test_RealtimeTask_StopDuringInitialScan_Destroy_NoAV;
  end;

implementation

procedure ConfigureQuietLogger;
var
  L: TLogger;
begin
  L := Logger;
  L.CloseLogFile;
  L.Targets := [ltNone];
  L.AsyncEnabled := False;
  L.ClearMemoryLog;
end;

procedure TTestTaskManagerSmoke.Test_CreateAndDestroy;
var
  DataPath: string;
  Manager: TTaskManager;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerSmoke_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);
  Manager := nil;
  Stage := 'create';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      Assert.IsNotNull(Manager);
      Stage := 'destroy';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_AutoStartEnabledTask_DestroyImmediately_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStart1_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'a.txt'), 'test');

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'AutoStartDestroyNow';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 0;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-enabled-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Enabled task should be created');

      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_AutoStartEnabledTask_StopThenDestroy_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStart2_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);
  TFile.WriteAllText(TPath.Combine(SrcDir, 'b.txt'), StringOfChar('x', 1024 * 128));

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);
      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'AutoStartStopDestroy';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 0;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-enabled-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Enabled task should be created');

      Sleep(120);
      Stage := 'stop-local-task';
      Manager.StopLocalTask(Task.ID);

      Sleep(80);
      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_MultipleAutoStartTasks_DestroyImmediately_NoAV;
var
  DataPath: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  I: Integer;
  SrcDir, DstDir: string;
  Task: TOmniTask;
  TaskIDs: array[1..3] of string;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerAutoStartMulti_' +
    TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(DataPath);

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);

      for I := 1 to 3 do
      begin
        SrcDir := TPath.Combine(DataPath, 'src' + IntToStr(I));
        DstDir := TPath.Combine(DataPath, 'dst' + IntToStr(I));
        TDirectory.CreateDirectory(SrcDir);
        TDirectory.CreateDirectory(DstDir);
        TFile.WriteAllText(TPath.Combine(SrcDir, 'file' + IntToStr(I) + '.txt'),
          StringOfChar(Char(Ord('a') + I - 1), 4096));

        FillChar(Data, SizeOf(Data), 0);
        Data.TaskName := 'AutoStartMulti' + IntToStr(I);
        Data.SourcePath := SrcDir;
        Data.TargetPath := DstDir;
        Data.SyncMode := 0;
        Data.SyncDirection := 0;
        Data.FileCategory := 0;
        Data.Enabled := False;

        Stage := 'add-task-' + IntToStr(I);
        Task := Manager.AddLocalTask(Data);
        Assert.IsNotNull(Task, 'Task ' + IntToStr(I) + ' should be created');
        TaskIDs[I] := Task.ID;
      end;

      for I := 1 to 3 do
      begin
        Stage := 'start-task-' + IntToStr(I);
        Manager.StartLocalTask(TaskIDs[I]);
      end;

      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

procedure TTestTaskManagerSmoke.Test_RealtimeTask_StopDuringInitialScan_Destroy_NoAV;
var
  DataPath, SrcDir, DstDir: string;
  Manager: TTaskManager;
  Data: TLocalTaskData;
  Task: TOmniTask;
  I: Integer;
  Stage: string;
begin
  ConfigureQuietLogger;
  DataPath := TPath.Combine(TPath.GetTempPath, 'TaskManagerRealtimeStop_' +
    TGUID.NewGuid.ToString);
  SrcDir := TPath.Combine(DataPath, 'src');
  DstDir := TPath.Combine(DataPath, 'dst');
  TDirectory.CreateDirectory(SrcDir);
  TDirectory.CreateDirectory(DstDir);

  for I := 1 to 2000 do
    TFile.WriteAllText(TPath.Combine(SrcDir, Format('f%.4d.txt', [I])), 'realtime');

  Manager := nil;
  Stage := 'create-manager';
  try
    try
      Manager := TTaskManager.Create(DataPath);

      FillChar(Data, SizeOf(Data), 0);
      Data.TaskName := 'RealtimeStopDestroy';
      Data.SourcePath := SrcDir;
      Data.TargetPath := DstDir;
      Data.SyncMode := 1;
      Data.SyncDirection := 0;
      Data.FileCategory := 0;
      Data.Enabled := True;

      Stage := 'add-realtime-task';
      Task := Manager.AddLocalTask(Data);
      Assert.IsNotNull(Task, 'Realtime task should be created');

      Sleep(80);
      Stage := 'stop-realtime-task';
      Manager.StopLocalTask(Task.ID);

      Sleep(120);
      Stage := 'destroy-manager';
      FreeAndNil(Manager);
      Stage := 'cleanup';
    except
      on E: Exception do
        Assert.Fail(Format('Stage=%s failed: %s: %s', [Stage, E.ClassName, E.Message]));
    end;
  finally
    FreeAndNil(Manager);
    ConfigureQuietLogger;
    if TDirectory.Exists(DataPath) then
      TDirectory.Delete(DataPath, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTaskManagerSmoke);

end.
