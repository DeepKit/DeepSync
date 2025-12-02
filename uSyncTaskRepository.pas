unit uSyncTaskRepository;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, Winapi.Windows,
  uSyncDatabase, uSyncTaskModel;

type
  /// <summary>
  /// 同步任务持久化仓库 - 负责数据库读写
  /// </summary>
  TSyncTaskRepository = class
  private
    FDatabase: TSyncDatabase;
  public
    constructor Create(ADatabase: TSyncDatabase);
    
    /// <summary>
    /// 保存任务到数据库
    /// </summary>
    /// <param name="AModel">任务模型</param>
    /// <returns>保存后的 TaskID（新建时返回新ID）</returns>
    function SaveTask(AModel: TSyncTaskModel): Integer;
    
    /// <summary>
    /// 从数据库加载任务
    /// </summary>
    /// <param name="ATaskID">任务ID</param>
    /// <param name="AModel">填充目标模型</param>
    /// <returns>是否成功</returns>
    function LoadTask(ATaskID: Integer; AModel: TSyncTaskModel): Boolean;
    
    /// <summary>
    /// 删除任务
    /// </summary>
    function DeleteTask(ATaskID: Integer): Boolean;
    
    /// <summary>
    /// 获取所有任务
    /// </summary>
    function GetAllTasks: TArray<TSyncTaskModel>;
    
    property Database: TSyncDatabase read FDatabase write FDatabase;
  end;

implementation

{ TSyncTaskRepository }

constructor TSyncTaskRepository.Create(ADatabase: TSyncDatabase);
begin
  inherited Create;
  FDatabase := ADatabase;
end;

function TSyncTaskRepository.SaveTask(AModel: TSyncTaskModel): Integer;
var
  DBTask: uSyncDatabase.TSyncTask;
  NewID: Integer;
begin
  Result := AModel.TaskID;
  
  if not Assigned(FDatabase) then
  begin
    OutputDebugString('TSyncTaskRepository.SaveTask: Database not assigned');
    Exit;
  end;
  
  try
    OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Preparing task data: ' + AModel.Name));
    
    DBTask := AModel.ToDBTask;
    
    OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Task data prepared, TaskID: ' + IntToStr(AModel.TaskID)));
    
    if AModel.TaskID > 0 then
    begin
      OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Updating task ' + IntToStr(AModel.TaskID)));
      if not FDatabase.UpdateSyncTask(DBTask) then
      begin
        OutputDebugString('TSyncTaskRepository.SaveTask: Update failed');
        Exit;
      end;
      OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Task updated successfully'));
    end
    else
    begin
      OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Creating new task: ' + AModel.Name));
      NewID := FDatabase.CreateSyncTask(DBTask);
      OutputDebugString(PChar('TSyncTaskRepository.SaveTask: CreateSyncTask returned: ' + IntToStr(NewID)));
      
      if NewID > 0 then
      begin
        AModel.TaskID := NewID;
        Result := NewID;
        OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Task created with ID ' + IntToStr(NewID)));
      end
      else
      begin
        OutputDebugString('TSyncTaskRepository.SaveTask: Failed to create task - returned -1');
      end;
    end;
  except
    on E: Exception do
    begin
      OutputDebugString(PChar('TSyncTaskRepository.SaveTask: Exception: ' + E.Message));
    end;
  end;
end;

function TSyncTaskRepository.LoadTask(ATaskID: Integer; AModel: TSyncTaskModel): Boolean;
var
  DBTask: uSyncDatabase.TSyncTask;
begin
  Result := False;
  
  if not Assigned(FDatabase) or (ATaskID <= 0) then
    Exit;
  
  DBTask := FDatabase.GetSyncTask(ATaskID);
  if DBTask.TaskID > 0 then
  begin
    AModel.FromDBTask(DBTask);
    Result := True;
  end;
end;

function TSyncTaskRepository.DeleteTask(ATaskID: Integer): Boolean;
begin
  Result := False;
  if not Assigned(FDatabase) or (ATaskID <= 0) then
    Exit;
  
  Result := FDatabase.DeleteSyncTask(ATaskID);
end;

function TSyncTaskRepository.GetAllTasks: TArray<TSyncTaskModel>;
var
  DBTasks: TArray<uSyncDatabase.TSyncTask>;
  I: Integer;
begin
  SetLength(Result, 0);
  
  if not Assigned(FDatabase) then
    Exit;
  
  DBTasks := FDatabase.GetAllSyncTasks;
  SetLength(Result, Length(DBTasks));
  
  for I := 0 to High(DBTasks) do
  begin
    Result[I] := TSyncTaskModel.Create;
    Result[I].FromDBTask(DBTasks[I]);
  end;
end;

end.
