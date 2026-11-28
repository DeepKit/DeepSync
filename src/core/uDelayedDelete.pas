unit uDelayedDelete;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils,
  System.Generics.Collections, System.JSON, Winapi.Windows,
  FireDAC.Comp.Client, DeepBase.DB.DoQry, uFastFileEnumerator, uExceptionHandler;

const
  RECYCLE_DIR_NAME = '.syncLocal_recycle';
  DEFAULT_RETENTION_DAYS = 7;

type
  TRecycleItem = record
    ID: Integer;
    TaskID: Integer;
    OriginalPath: string;
    RecyclePath: string;
    DeletedAt: TDateTime;
    ScheduledPurge: TDateTime;
    FileHash: string;
    FileSize: Int64;
    IsPurged: Boolean;
  end;

  TDelayedDeleteManager = class
  private
    class function GetRecyclePath(const BasePath: string): string;
    class function GetRetentionDays: Integer;
    class function RecordToDatabase(const Item: TRecycleItem; AConnection: TFDConnection): Boolean;
  public
    /// <summary>将文件移动到回收站（延迟删除）</summary>
    /// <param name="FilePath">要删除的文件完整路径</param>
    /// <param name="BasePath">同步根目录（用于确定回收站位置）</param>
    /// <param name="TaskID">同步任务ID（可选，用于数据库记录）</param>
    /// <param name="AConnection">数据库连接（可选）</param>
    /// <returns>成功返回True</returns>
    class function MoveToRecycle(const FilePath, BasePath: string; TaskID: Integer = 0; AConnection: TFDConnection = nil): Boolean;
    
    /// <summary>清理过期的回收站文件</summary>
    /// <param name="BasePath">同步根目录</param>
    /// <param name="AConnection">数据库连接（可选，用于更新purge状态）</param>
    /// <returns>清理的文件数量</returns>
    class function CleanupExpired(const BasePath: string; AConnection: TFDConnection = nil): Integer;
    
    /// <summary>从回收站恢复文件</summary>
    /// <param name="RecycledPath">回收站中的文件路径</param>
    /// <param name="OriginalPath">恢复到的原始路径</param>
    class function RestoreFromRecycle(const RecycledPath, OriginalPath: string): Boolean;
    
    /// <summary>检查文件是否在回收站中</summary>
    class function IsInRecycleBin(const FilePath: string): Boolean;
    
    /// <summary>获取回收站目录路径</summary>
    class function GetRecycleDir(const BasePath: string): string;
    
    /// <summary>清空整个回收站</summary>
    class function EmptyRecycleBin(const BasePath: string): Integer;
    
    /// <summary>获取回收站中的文件列表</summary>
    class function GetRecycledFiles(const BasePath: string): TArray<string>;
    
    /// <summary>从数据库获取未清理的回收项</summary>
    class function GetPendingRecycleItems(TaskID: Integer; AConnection: TFDConnection): TArray<TRecycleItem>;
    
    /// <summary>物理清理已标记为软删除且超过保留期的数据库记录</summary>
    class function PurgeExpiredRecords(AConnection: TFDConnection; RetentionDays: Integer = 30): Integer;
    
    /// <summary>计算文件哈希值（用于元数据）</summary>
    class function ComputeFileHash(const FilePath: string): string;
  end;

procedure CleanupEmptyDirs(const RootPath: string); forward;

implementation

uses
  DeepBase.Config;

{ TDelayedDeleteManager }

class function TDelayedDeleteManager.GetRecyclePath(const BasePath: string): string;
begin
  Result := TPath.Combine(BasePath, RECYCLE_DIR_NAME);
end;

class function TDelayedDeleteManager.GetRetentionDays: Integer;
var
  LDays: Integer;
begin
  LDays := DEFAULT_RETENTION_DAYS;
  try
    LDays := GetConfigInt('Recycle.RetentionDays', DEFAULT_RETENTION_DAYS);
  except
    LDays := DEFAULT_RETENTION_DAYS;
  end;

  if LDays < 1 then
    LDays := 1;

  Result := LDays;
end;

class function TDelayedDeleteManager.GetRecycleDir(const BasePath: string): string;
begin
  Result := GetRecyclePath(BasePath);
end;

class function TDelayedDeleteManager.MoveToRecycle(const FilePath, BasePath: string; TaskID: Integer = 0; AConnection: TFDConnection = nil): Boolean;
var
  RecyclePath, RelPath, DestPath, DestDir: string;
  TimeStamp: string;
  Suffix: Integer;
  Item: TRecycleItem;
  FileSize: Int64;
begin
  Result := False;
  
  if not TFile.Exists(FilePath) then
    Exit;
    
  try
    RecyclePath := GetRecyclePath(BasePath);
    
    // 确保回收站目录存在
    if not TDirectory.Exists(RecyclePath) then
      TDirectory.CreateDirectory(RecyclePath);
    
    // 计算相对路径
    RelPath := FilePath;
    if RelPath.StartsWith(BasePath, True) then
    begin
      RelPath := RelPath.Substring(Length(BasePath));
      if (Length(RelPath) > 0) and ((RelPath[1] = '\') or (RelPath[1] = '/')) then
        RelPath := RelPath.Substring(1);
    end;
    
    // 获取文件大小
    try
      FileSize := TFile.GetSize(FilePath);
    except
      FileSize := 0;
    end;
    
    // 毫秒级时间戳 + 碰撞后缀：同一秒内同名文件二次删除不能互相覆盖
    TimeStamp := FormatDateTime('yyyymmdd_hhnnss_zzz', Now);
    DestPath := TPath.Combine(RecyclePath, TimeStamp + '_' + RelPath);
    Suffix := 1;
    while TFile.Exists(DestPath) or TDirectory.Exists(DestPath) do
    begin
      DestPath := TPath.Combine(RecyclePath,
        Format('%s_%d_%s', [TimeStamp, Suffix, RelPath]));
      Inc(Suffix);
    end;

    // 确保目标目录存在
    DestDir := TPath.GetDirectoryName(DestPath);
    if (DestDir <> '') and (not TDirectory.Exists(DestDir)) then
      TDirectory.CreateDirectory(DestDir);
    
    // 移动文件
    TFile.Move(FilePath, DestPath);
    Result := True;
    
    // 记录到数据库（如果提供了连接和TaskID）
    if (TaskID > 0) and Assigned(AConnection) then
    begin
      Item.TaskID := TaskID;
      Item.OriginalPath := FilePath;
      Item.RecyclePath := DestPath;
      Item.DeletedAt := Now;
      Item.ScheduledPurge := IncDay(Now, GetRetentionDays);
      Item.FileHash := '';
      Item.FileSize := FileSize;
      Item.IsPurged := False;
      RecordToDatabase(Item, AConnection);
    end;
  except
    on E: Exception do
    begin
      ExceptionHandler.Handle(E, 'DelayedDelete.MoveToRecycle:' + FilePath);
      Result := False;
    end;
  end;
end;

class function TDelayedDeleteManager.CleanupExpired(const BasePath: string; AConnection: TFDConnection = nil): Integer;
var
  RecyclePath: string;
  Files: TArray<string>;
  F: string;
  RetentionDays: Integer;
  ExpireDate: TDateTime;
  FileTime: TDateTime;
  Context: TUniQueryContext;
  ParamsJSON: string;
  Root: TJSONObject;
begin
  Result := 0;
  RecyclePath := GetRecyclePath(BasePath);
  
  if not TDirectory.Exists(RecyclePath) then
    Exit;
    
  RetentionDays := GetRetentionDays;
  ExpireDate := Now - RetentionDays;
  
  try
    Files := TFastFileEnumerator.GetFiles(RecyclePath, True);
    for F in Files do
    begin
      try
        FileTime := TFile.GetLastWriteTime(F);
        if FileTime < ExpireDate then
        begin
          TFile.Delete(F);
          Inc(Result);
          
          // 更新数据库中的purge状态（如果提供了连接）
          if Assigned(AConnection) then
          begin
            try
              Context := UniDbMakeContext(AConnection, udbSQLite, 30, UniDbNewCorrelationId);
              Root := TJSONObject.Create;
              try
                Root.AddPair('path', F);
                ParamsJSON := Root.ToJSON;
              finally
                Root.Free;
              end;
              UniDbExec('UPDATE recycle_items SET is_purged = 1 WHERE recycle_path = :path',
                ParamsJSON, Context);
            except
            end;
          end;
        end;
      except
        // 忽略单个文件删除失败
      end;
    end;
    
    // 清理空目录
    CleanupEmptyDirs(RecyclePath);

    // 物理清理已软删除且超过保留期的数据库记录 (Defect D5)
    if Assigned(AConnection) then
      PurgeExpiredRecords(AConnection, RetentionDays);
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'DelayedDelete.CleanupExpired:' + BasePath);
  end;
end;

class function TDelayedDeleteManager.PurgeExpiredRecords(AConnection: TFDConnection; RetentionDays: Integer = 30): Integer;
var
  CutoffDate: TDateTime;
  CutoffStr: string;
begin
  Result := 0;
  if not Assigned(AConnection) then Exit;
  try
    CutoffDate := IncDay(Now, -RetentionDays);
    CutoffStr := FormatDateTime('yyyy-mm-dd hh:nn:ss', CutoffDate);
    Result := AConnection.ExecSQL(
      'DELETE FROM recycle_items WHERE is_purged = 1 AND scheduled_purge < :cutoff',
      [CutoffStr]);
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'DelayedDelete.PurgeExpiredRecords');
  end;
end;

procedure CleanupEmptyDirs(const RootPath: string);
var
  Dirs: TArray<string>;
  D: string;
begin
  try
    Dirs := TFastFileEnumerator.GetDirectories(RootPath, True);
    // 从深到浅删除空目录
    for var I := High(Dirs) downto 0 do
    begin
      D := Dirs[I];
      if TDirectory.IsEmpty(D) then
        TDirectory.Delete(D);
    end;
  except
    // 忽略错误
  end;
end;

class function TDelayedDeleteManager.RestoreFromRecycle(const RecycledPath, OriginalPath: string): Boolean;
var
  DestDir: string;
begin
  Result := False;
  
  if not TFile.Exists(RecycledPath) then
    Exit;
    
  try
    DestDir := TPath.GetDirectoryName(OriginalPath);
    if (DestDir <> '') and (not TDirectory.Exists(DestDir)) then
      TDirectory.CreateDirectory(DestDir);
      
    TFile.Move(RecycledPath, OriginalPath);
    Result := True;
  except
    on E: Exception do
    begin
      ExceptionHandler.Handle(E, 'DelayedDelete.RestoreFromRecycle:' + RecycledPath);
      Result := False;
    end;
  end;
end;

class function TDelayedDeleteManager.IsInRecycleBin(const FilePath: string): Boolean;
begin
  Result := FilePath.Contains(RECYCLE_DIR_NAME);
end;

class function TDelayedDeleteManager.EmptyRecycleBin(const BasePath: string): Integer;
var
  RecyclePath: string;
  Files: TArray<string>;
  F: string;
begin
  Result := 0;
  RecyclePath := GetRecyclePath(BasePath);
  
  if not TDirectory.Exists(RecyclePath) then
    Exit;
    
  try
    Files := TFastFileEnumerator.GetFiles(RecyclePath, True);
    for F in Files do
    begin
      try
        TFile.Delete(F);
        Inc(Result);
      except
        // 忽略单个文件删除失败
      end;
    end;
    
    // 删除回收站目录
    try
      TDirectory.Delete(RecyclePath, True);
    except
      // 忽略
    end;
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'DelayedDelete.EmptyRecycleBin:' + BasePath);
  end;
end;

class function TDelayedDeleteManager.GetRecycledFiles(const BasePath: string): TArray<string>;
var
  RecyclePath: string;
begin
  SetLength(Result, 0);
  RecyclePath := GetRecyclePath(BasePath);
  
  if not TDirectory.Exists(RecyclePath) then
    Exit;
    
  try
    Result := TFastFileEnumerator.GetFiles(RecyclePath, True);
  except
    SetLength(Result, 0);
  end;
end;

class function TDelayedDeleteManager.RecordToDatabase(const Item: TRecycleItem; AConnection: TFDConnection): Boolean;
var
  Context: TUniQueryContext;
  Root: TJSONObject;
begin
  Result := False;
  if not Assigned(AConnection) then Exit;

  try
    Context := UniDbMakeContext(AConnection, udbSQLite, 30, UniDbNewCorrelationId);
    Root := TJSONObject.Create;
    try
      Root.AddPair('task_id', TJSONNumber.Create(Item.TaskID));
      Root.AddPair('original_path', Item.OriginalPath);
      Root.AddPair('recycle_path', Item.RecyclePath);
      Root.AddPair('deleted_at', FormatDateTime('yyyy-mm-dd hh:nn:ss', Item.DeletedAt));
      Root.AddPair('scheduled_purge', FormatDateTime('yyyy-mm-dd hh:nn:ss', Item.ScheduledPurge));
      Root.AddPair('file_hash', Item.FileHash);
      Root.AddPair('file_size', TJSONNumber.Create(Item.FileSize));
      Root.AddPair('is_purged', TJSONBool.Create(Item.IsPurged));
      UniDbExec(
        'INSERT INTO recycle_items (task_id, original_path, recycle_path, deleted_at, ' +
        'scheduled_purge, file_hash, file_size, is_purged) ' +
        'VALUES (:task_id, :original_path, :recycle_path, :deleted_at, ' +
        ':scheduled_purge, :file_hash, :file_size, :is_purged)',
        Root.ToJSON, Context);
    finally
      Root.Free;
    end;
    Result := True;
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'DelayedDelete.RecordToDatabase');
  end;
end;

class function TDelayedDeleteManager.GetPendingRecycleItems(TaskID: Integer; AConnection: TFDConnection): TArray<TRecycleItem>;
var
  Context: TUniQueryContext;
  Data: TFDMemTable;
  List: TList<TRecycleItem>;
  Item: TRecycleItem;
  Root: TJSONObject;
begin
  SetLength(Result, 0);
  if not Assigned(AConnection) then Exit;

  List := TList<TRecycleItem>.Create;
  Data := nil;
  try
    try
      Context := UniDbMakeContext(AConnection, udbSQLite, 30, UniDbNewCorrelationId);
      Root := TJSONObject.Create;
      try
        Root.AddPair('task_id', TJSONNumber.Create(TaskID));
        UniDbSelect(
          'SELECT id, task_id, original_path, recycle_path, deleted_at, ' +
          'scheduled_purge, file_hash, file_size, is_purged ' +
          'FROM recycle_items WHERE task_id = :task_id AND is_purged = 0 ' +
          'ORDER BY deleted_at',
          Root.ToJSON, Data, Context);
      finally
        Root.Free;
      end;

      if Assigned(Data) then
      begin
        Data.First;
        while not Data.Eof do
        begin
          Item.ID := Data.FieldByName('id').AsInteger;
          Item.TaskID := Data.FieldByName('task_id').AsInteger;
          Item.OriginalPath := Data.FieldByName('original_path').AsString;
          Item.RecyclePath := Data.FieldByName('recycle_path').AsString;
          Item.DeletedAt := Data.FieldByName('deleted_at').AsDateTime;
          Item.ScheduledPurge := Data.FieldByName('scheduled_purge').AsDateTime;
          Item.FileHash := Data.FieldByName('file_hash').AsString;
          Item.FileSize := Data.FieldByName('file_size').AsLargeInt;
          Item.IsPurged := Data.FieldByName('is_purged').AsBoolean;
          List.Add(Item);
          Data.Next;
        end;
      end;

      Result := List.ToArray;
    except
      on E: Exception do
        ExceptionHandler.Handle(E, 'DelayedDelete.GetPendingRecycleItems');
    end;
  finally
    Data.Free;
    List.Free;
  end;
end;

class function TDelayedDeleteManager.ComputeFileHash(const FilePath: string): string;
var
  Stream: TFileStream;
begin
  Result := '';
  if not TFile.Exists(FilePath) then Exit;
  
  try
    Stream := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
    try
      // 简单的文件大小和修改时间组合作为哈希
      // 完整实现可使用SHA256等加密哈希
      Result := Format('%d_%s', [
        Stream.Size,
        FormatDateTime('yyyymmddhhnnss', TFile.GetLastWriteTime(FilePath))
      ]);
    finally
      Stream.Free;
    end;
  except
    Result := '';
  end;
end;

end.
