unit uDelayedDelete;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils,
  System.Generics.Collections, Winapi.Windows, System.Win.Registry,
  FireDAC.Comp.Client;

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
    class function MarkAsPurged(RecycleItemID: Integer; AConnection: TFDConnection): Boolean;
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
    
    /// <summary>计算文件哈希值（用于元数据）</summary>
    class function ComputeFileHash(const FilePath: string): string;
  end;

procedure CleanupEmptyDirs(const RootPath: string); forward;

implementation

{ TDelayedDeleteManager }

class function TDelayedDeleteManager.GetRecyclePath(const BasePath: string): string;
begin
  Result := TPath.Combine(BasePath, RECYCLE_DIR_NAME);
end;

class function TDelayedDeleteManager.GetRetentionDays: Integer;
const
  RegPath = 'Software\MoveC\syncLocal';
var
  Registry: TRegistry;
begin
  Result := DEFAULT_RETENTION_DAYS;
  Registry := TRegistry.Create(KEY_READ);
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if Registry.OpenKeyReadOnly(RegPath) then
    begin
      if Registry.ValueExists('RecycleRetentionDays') then
        Result := Registry.ReadInteger('RecycleRetentionDays');
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
  
  // 确保至少保留1天
  if Result < 1 then
    Result := 1;
end;

class function TDelayedDeleteManager.GetRecycleDir(const BasePath: string): string;
begin
  Result := GetRecyclePath(BasePath);
end;

class function TDelayedDeleteManager.MoveToRecycle(const FilePath, BasePath: string; TaskID: Integer = 0; AConnection: TFDConnection = nil): Boolean;
var
  RecyclePath, RelPath, DestPath, DestDir: string;
  TimeStamp: string;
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
      if (Length(RelPath) > 0) and ((RelPath[1] = '\\') or (RelPath[1] = '/')) then
        RelPath := RelPath.Substring(1);
    end;
    
    // 获取文件大小
    try
      FileSize := TFile.GetSize(FilePath);
    except
      FileSize := 0;
    end;
    
    // 添加时间戳避免同名冲突
    TimeStamp := FormatDateTime('yyyymmdd_hhnnss', Now);
    DestPath := TPath.Combine(RecyclePath, TimeStamp + '_' + RelPath);
    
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
      OutputDebugString(PChar('MoveToRecycle failed: ' + E.Message));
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
  Query: TFDQuery;
begin
  Result := 0;
  RecyclePath := GetRecyclePath(BasePath);
  
  if not TDirectory.Exists(RecyclePath) then
    Exit;
    
  RetentionDays := GetRetentionDays;
  ExpireDate := Now - RetentionDays;
  
  try
    Files := TDirectory.GetFiles(RecyclePath, '*', TSearchOption.soAllDirectories);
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
            Query := TFDQuery.Create(nil);
            try
              Query.Connection := AConnection;
              Query.SQL.Text := 'UPDATE recycle_items SET is_purged = 1 WHERE recycle_path = :path';
              Query.ParamByName('path').AsString := F;
              Query.ExecSQL;
            finally
              Query.Free;
            end;
          end;
        end;
      except
        // 忽略单个文件删除失败
      end;
    end;
    
    // 清理空目录
    CleanupEmptyDirs(RecyclePath);
  except
    on E: Exception do
      OutputDebugString(PChar('CleanupExpired failed: ' + E.Message));
  end;
end;

procedure CleanupEmptyDirs(const RootPath: string);
var
  Dirs: TArray<string>;
  D: string;
begin
  try
    Dirs := TDirectory.GetDirectories(RootPath, '*', TSearchOption.soAllDirectories);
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
      OutputDebugString(PChar('RestoreFromRecycle failed: ' + E.Message));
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
    Files := TDirectory.GetFiles(RecyclePath, '*', TSearchOption.soAllDirectories);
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
      OutputDebugString(PChar('EmptyRecycleBin failed: ' + E.Message));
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
    Result := TDirectory.GetFiles(RecyclePath, '*', TSearchOption.soAllDirectories);
  except
    SetLength(Result, 0);
  end;
end;

class function TDelayedDeleteManager.RecordToDatabase(const Item: TRecycleItem; AConnection: TFDConnection): Boolean;
var
  Query: TFDQuery;
begin
  Result := False;
  if not Assigned(AConnection) then Exit;
  
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := AConnection;
    Query.SQL.Text := 
      'INSERT INTO recycle_items (task_id, original_path, recycle_path, deleted_at, ' +
      'scheduled_purge, file_hash, file_size, is_purged) ' +
      'VALUES (:task_id, :original_path, :recycle_path, :deleted_at, ' +
      ':scheduled_purge, :file_hash, :file_size, :is_purged)';
    Query.ParamByName('task_id').AsInteger := Item.TaskID;
    Query.ParamByName('original_path').AsString := Item.OriginalPath;
    Query.ParamByName('recycle_path').AsString := Item.RecyclePath;
    Query.ParamByName('deleted_at').AsDateTime := Item.DeletedAt;
    Query.ParamByName('scheduled_purge').AsDateTime := Item.ScheduledPurge;
    Query.ParamByName('file_hash').AsString := Item.FileHash;
    Query.ParamByName('file_size').AsLargeInt := Item.FileSize;
    Query.ParamByName('is_purged').AsBoolean := Item.IsPurged;
    Query.ExecSQL;
    Result := True;
  except
    on E: Exception do
      OutputDebugString(PChar('RecordToDatabase failed: ' + E.Message));
  end;
  Query.Free;
end;

class function TDelayedDeleteManager.MarkAsPurged(RecycleItemID: Integer; AConnection: TFDConnection): Boolean;
var
  Query: TFDQuery;
begin
  Result := False;
  if not Assigned(AConnection) then Exit;
  
  Query := TFDQuery.Create(nil);
  try
    Query.Connection := AConnection;
    Query.SQL.Text := 'UPDATE recycle_items SET is_purged = 1 WHERE id = :id';
    Query.ParamByName('id').AsInteger := RecycleItemID;
    Query.ExecSQL;
    Result := True;
  except
    on E: Exception do
      OutputDebugString(PChar('MarkAsPurged failed: ' + E.Message));
  end;
  Query.Free;
end;

class function TDelayedDeleteManager.GetPendingRecycleItems(TaskID: Integer; AConnection: TFDConnection): TArray<TRecycleItem>;
var
  Query: TFDQuery;
  List: TList<TRecycleItem>;
  Item: TRecycleItem;
begin
  SetLength(Result, 0);
  if not Assigned(AConnection) then Exit;
  
  List := TList<TRecycleItem>.Create;
  try
    Query := TFDQuery.Create(nil);
    try
      Query.Connection := AConnection;
      Query.SQL.Text := 
        'SELECT id, task_id, original_path, recycle_path, deleted_at, ' +
        'scheduled_purge, file_hash, file_size, is_purged ' +
        'FROM recycle_items WHERE task_id = :task_id AND is_purged = 0 ' +
        'ORDER BY deleted_at';
      Query.ParamByName('task_id').AsInteger := TaskID;
      Query.Open;
      
      while not Query.Eof do
      begin
        Item.ID := Query.FieldByName('id').AsInteger;
        Item.TaskID := Query.FieldByName('task_id').AsInteger;
        Item.OriginalPath := Query.FieldByName('original_path').AsString;
        Item.RecyclePath := Query.FieldByName('recycle_path').AsString;
        Item.DeletedAt := Query.FieldByName('deleted_at').AsDateTime;
        Item.ScheduledPurge := Query.FieldByName('scheduled_purge').AsDateTime;
        Item.FileHash := Query.FieldByName('file_hash').AsString;
        Item.FileSize := Query.FieldByName('file_size').AsLargeInt;
        Item.IsPurged := Query.FieldByName('is_purged').AsBoolean;
        List.Add(Item);
        Query.Next;
      end;
      
      Result := List.ToArray;
    finally
      Query.Free;
    end;
  finally
    List.Free;
  end;
end;

class function TDelayedDeleteManager.ComputeFileHash(const FilePath: string): string;
var
  Stream: TFileStream;
  Hash: TBytes;
  I: Integer;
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
