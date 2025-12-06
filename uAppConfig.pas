unit uAppConfig;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.SyncObjs, Winapi.Windows;

type
  /// <summary>
  /// 文件复制配置
  /// </summary>
  TFileCopyConfig = record
    BufferSize: Integer;       // 缓冲区大小（字节）
    MaxParallel: Integer;      // 最大并行数
    RetryCount: Integer;       // 重试次数
    RetryDelayMs: Integer;     // 重试延迟（毫秒）
    LargeFileThreshold: Int64; // 大文件阈值（字节）
    class function Default: TFileCopyConfig; static;
  end;

  /// <summary>
  /// 网络恢复配置
  /// </summary>
  TNetworkRecoveryConfig = record
    CheckIntervalSec: Integer; // 检查间隔（秒）
    MaxRetries: Integer;       // 最大重试次数
    RetryDelays: TArray<Integer>; // 重试延迟数组（秒）
    class function Default: TNetworkRecoveryConfig; static;
  end;

  /// <summary>
  /// 同步任务默认配置
  /// </summary>
  TSyncTaskDefaults = record
    UseParallelCopy: Boolean;
    ParallelCopyThreads: Integer;
    RealtimeIntervalMs: Cardinal;
    DebounceIntervalMs: Cardinal;
    UseHashComparison: Boolean;
    UseAsyncCopy: Boolean;
    CallbackOnMainThread: Boolean;
    class function Default: TSyncTaskDefaults; static;
  end;

  /// <summary>
  /// 日志配置
  /// </summary>
  TLogConfig = record
    MaxFileSizeMB: Integer;    // 最大日志文件大小（MB）
    MaxFileCount: Integer;     // 最大日志文件数量
    EnableDebugOutput: Boolean;
    EnableFileLogging: Boolean;
    class function Default: TLogConfig; static;
  end;

  /// <summary>
  /// 回收站配置
  /// </summary>
  TRecycleBinConfig = record
    DefaultRetentionDays: Integer; // 默认保留天数
    CleanupIntervalHours: Integer; // 清理间隔（小时）
    class function Default: TRecycleBinConfig; static;
  end;

  /// <summary>
  /// 文件扫描配置
  /// </summary>
  TFileScanConfig = record
    BatchSize: Integer;        // 批处理大小
    ProgressIntervalMs: Integer; // 进度更新间隔
    class function Default: TFileScanConfig; static;
  end;

  /// <summary>
  /// 应用程序配置管理器 (单例)
  /// </summary>
  TAppConfig = class
  private
    class var FInstance: TAppConfig;
    class var FLock: TCriticalSection;
  private
    FConfigPath: string;
    FFileCopy: TFileCopyConfig;
    FNetworkRecovery: TNetworkRecoveryConfig;
    FSyncTaskDefaults: TSyncTaskDefaults;
    FLog: TLogConfig;
    FRecycleBin: TRecycleBinConfig;
    FFileScan: TFileScanConfig;
    FDirty: Boolean;
    
    constructor Create;
    function GetDefaultConfigPath: string;
    procedure LoadDefaults;
  public
    destructor Destroy; override;
    
    class function Instance: TAppConfig;
    class procedure ReleaseInstance;
    
    /// <summary>
    /// 从 JSON 文件加载配置
    /// </summary>
    function LoadFromFile(const APath: string = ''): Boolean;
    
    /// <summary>
    /// 保存配置到 JSON 文件
    /// </summary>
    function SaveToFile(const APath: string = ''): Boolean;
    
    /// <summary>
    /// 重置为默认值
    /// </summary>
    procedure ResetToDefaults;
    
    /// <summary>
    /// 获取配置值（通用方法）
    /// </summary>
    function GetValue(const Section, Key: string; DefaultValue: Variant): Variant;
    
    /// <summary>
    /// 设置配置值（通用方法）
    /// </summary>
    procedure SetValue(const Section, Key: string; Value: Variant);
    
    // 各模块配置
    property FileCopy: TFileCopyConfig read FFileCopy write FFileCopy;
    property NetworkRecovery: TNetworkRecoveryConfig read FNetworkRecovery write FNetworkRecovery;
    property SyncTaskDefaults: TSyncTaskDefaults read FSyncTaskDefaults write FSyncTaskDefaults;
    property Log: TLogConfig read FLog write FLog;
    property RecycleBin: TRecycleBinConfig read FRecycleBin write FRecycleBin;
    property FileScan: TFileScanConfig read FFileScan write FFileScan;
    property ConfigPath: string read FConfigPath;
    property IsDirty: Boolean read FDirty;
  end;

/// <summary>
/// 全局配置访问快捷方式
/// </summary>
function AppConfig: TAppConfig;

implementation

uses
  System.Variants;

function AppConfig: TAppConfig;
begin
  Result := TAppConfig.Instance;
end;

{ TFileCopyConfig }

class function TFileCopyConfig.Default: TFileCopyConfig;
begin
  Result.BufferSize := 1024 * 1024;        // 1MB
  Result.MaxParallel := 4;
  Result.RetryCount := 3;
  Result.RetryDelayMs := 1000;
  Result.LargeFileThreshold := 100 * 1024 * 1024; // 100MB
end;

{ TNetworkRecoveryConfig }

class function TNetworkRecoveryConfig.Default: TNetworkRecoveryConfig;
begin
  Result.CheckIntervalSec := 30;
  Result.MaxRetries := 5;
  Result.RetryDelays := [5, 10, 20, 30, 60];
end;

{ TSyncTaskDefaults }

class function TSyncTaskDefaults.Default: TSyncTaskDefaults;
begin
  Result.UseParallelCopy := True;
  Result.ParallelCopyThreads := 4;
  Result.RealtimeIntervalMs := 500;
  Result.DebounceIntervalMs := 2000;
  Result.UseHashComparison := False;
  Result.UseAsyncCopy := False;
  Result.CallbackOnMainThread := True;
end;

{ TLogConfig }

class function TLogConfig.Default: TLogConfig;
begin
  Result.MaxFileSizeMB := 10;
  Result.MaxFileCount := 5;
  Result.EnableDebugOutput := True;
  Result.EnableFileLogging := True;
end;

{ TRecycleBinConfig }

class function TRecycleBinConfig.Default: TRecycleBinConfig;
begin
  Result.DefaultRetentionDays := 30;
  Result.CleanupIntervalHours := 24;
end;

{ TFileScanConfig }

class function TFileScanConfig.Default: TFileScanConfig;
begin
  Result.BatchSize := 500;
  Result.ProgressIntervalMs := 100;
end;

{ TAppConfig }

constructor TAppConfig.Create;
begin
  inherited Create;
  FConfigPath := GetDefaultConfigPath;
  LoadDefaults;
  FDirty := False;
end;

destructor TAppConfig.Destroy;
begin
  inherited;
end;

class function TAppConfig.Instance: TAppConfig;
begin
  if not Assigned(FLock) then
    FLock := TCriticalSection.Create;
    
  FLock.Enter;
  try
    if not Assigned(FInstance) then
      FInstance := TAppConfig.Create;
    Result := FInstance;
  finally
    FLock.Leave;
  end;
end;

class procedure TAppConfig.ReleaseInstance;
begin
  if Assigned(FLock) then
  begin
    FLock.Enter;
    try
      FreeAndNil(FInstance);
    finally
      FLock.Leave;
    end;
    FreeAndNil(FLock);
  end;
end;

function TAppConfig.GetDefaultConfigPath: string;
var
  AppDir: string;
begin
  AppDir := TPath.GetDirectoryName(ParamStr(0));
  Result := TPath.Combine(AppDir, 'config.json');
end;

procedure TAppConfig.LoadDefaults;
begin
  FFileCopy := TFileCopyConfig.Default;
  FNetworkRecovery := TNetworkRecoveryConfig.Default;
  FSyncTaskDefaults := TSyncTaskDefaults.Default;
  FLog := TLogConfig.Default;
  FRecycleBin := TRecycleBinConfig.Default;
  FFileScan := TFileScanConfig.Default;
end;

procedure TAppConfig.ResetToDefaults;
begin
  LoadDefaults;
  FDirty := True;
end;

function TAppConfig.LoadFromFile(const APath: string): Boolean;
var
  FilePath: string;
  JsonStr: string;
  JsonObj, Section: TJSONObject;
  JsonArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  
  if APath <> '' then
    FilePath := APath
  else
    FilePath := FConfigPath;
  
  if not TFile.Exists(FilePath) then
  begin
    // 配置文件不存在，使用默认值并创建配置文件
    LoadDefaults;
    SaveToFile(FilePath);
    Exit(True);
  end;
  
  try
    JsonStr := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    JsonObj := TJSONObject.ParseJSONValue(JsonStr) as TJSONObject;
    if not Assigned(JsonObj) then Exit;
    
    try
      // FileCopy
      Section := JsonObj.GetValue('FileCopy') as TJSONObject;
      if Assigned(Section) then
      begin
        FFileCopy.BufferSize := Section.GetValue<Integer>('BufferSize', FFileCopy.BufferSize);
        FFileCopy.MaxParallel := Section.GetValue<Integer>('MaxParallel', FFileCopy.MaxParallel);
        FFileCopy.RetryCount := Section.GetValue<Integer>('RetryCount', FFileCopy.RetryCount);
        FFileCopy.RetryDelayMs := Section.GetValue<Integer>('RetryDelayMs', FFileCopy.RetryDelayMs);
        FFileCopy.LargeFileThreshold := Section.GetValue<Int64>('LargeFileThreshold', FFileCopy.LargeFileThreshold);
      end;
      
      // NetworkRecovery
      Section := JsonObj.GetValue('NetworkRecovery') as TJSONObject;
      if Assigned(Section) then
      begin
        FNetworkRecovery.CheckIntervalSec := Section.GetValue<Integer>('CheckIntervalSec', FNetworkRecovery.CheckIntervalSec);
        FNetworkRecovery.MaxRetries := Section.GetValue<Integer>('MaxRetries', FNetworkRecovery.MaxRetries);
        JsonArr := Section.GetValue('RetryDelays') as TJSONArray;
        if Assigned(JsonArr) and (JsonArr.Count > 0) then
        begin
          SetLength(FNetworkRecovery.RetryDelays, JsonArr.Count);
          for I := 0 to JsonArr.Count - 1 do
            FNetworkRecovery.RetryDelays[I] := JsonArr.Items[I].GetValue<Integer>;
        end;
      end;
      
      // SyncTaskDefaults
      Section := JsonObj.GetValue('SyncTaskDefaults') as TJSONObject;
      if Assigned(Section) then
      begin
        FSyncTaskDefaults.UseParallelCopy := Section.GetValue<Boolean>('UseParallelCopy', FSyncTaskDefaults.UseParallelCopy);
        FSyncTaskDefaults.ParallelCopyThreads := Section.GetValue<Integer>('ParallelCopyThreads', FSyncTaskDefaults.ParallelCopyThreads);
        FSyncTaskDefaults.RealtimeIntervalMs := Section.GetValue<Integer>('RealtimeIntervalMs', FSyncTaskDefaults.RealtimeIntervalMs);
        FSyncTaskDefaults.DebounceIntervalMs := Section.GetValue<Integer>('DebounceIntervalMs', FSyncTaskDefaults.DebounceIntervalMs);
        FSyncTaskDefaults.UseHashComparison := Section.GetValue<Boolean>('UseHashComparison', FSyncTaskDefaults.UseHashComparison);
        FSyncTaskDefaults.UseAsyncCopy := Section.GetValue<Boolean>('UseAsyncCopy', FSyncTaskDefaults.UseAsyncCopy);
        FSyncTaskDefaults.CallbackOnMainThread := Section.GetValue<Boolean>('CallbackOnMainThread', FSyncTaskDefaults.CallbackOnMainThread);
      end;
      
      // Log
      Section := JsonObj.GetValue('Log') as TJSONObject;
      if Assigned(Section) then
      begin
        FLog.MaxFileSizeMB := Section.GetValue<Integer>('MaxFileSizeMB', FLog.MaxFileSizeMB);
        FLog.MaxFileCount := Section.GetValue<Integer>('MaxFileCount', FLog.MaxFileCount);
        FLog.EnableDebugOutput := Section.GetValue<Boolean>('EnableDebugOutput', FLog.EnableDebugOutput);
        FLog.EnableFileLogging := Section.GetValue<Boolean>('EnableFileLogging', FLog.EnableFileLogging);
      end;
      
      // RecycleBin
      Section := JsonObj.GetValue('RecycleBin') as TJSONObject;
      if Assigned(Section) then
      begin
        FRecycleBin.DefaultRetentionDays := Section.GetValue<Integer>('DefaultRetentionDays', FRecycleBin.DefaultRetentionDays);
        FRecycleBin.CleanupIntervalHours := Section.GetValue<Integer>('CleanupIntervalHours', FRecycleBin.CleanupIntervalHours);
      end;
      
      // FileScan
      Section := JsonObj.GetValue('FileScan') as TJSONObject;
      if Assigned(Section) then
      begin
        FFileScan.BatchSize := Section.GetValue<Integer>('BatchSize', FFileScan.BatchSize);
        FFileScan.ProgressIntervalMs := Section.GetValue<Integer>('ProgressIntervalMs', FFileScan.ProgressIntervalMs);
      end;
      
      FConfigPath := FilePath;
      FDirty := False;
      Result := True;
    finally
      JsonObj.Free;
    end;
  except
    on E: Exception do
    begin
      OutputDebugString(PChar('TAppConfig.LoadFromFile failed: ' + E.Message));
      // 加载失败，使用默认值
      LoadDefaults;
    end;
  end;
end;

function TAppConfig.SaveToFile(const APath: string): Boolean;
var
  FilePath: string;
  JsonObj, Section: TJSONObject;
  JsonArr: TJSONArray;
  I: Integer;
  JsonStr: string;
  Dir: string;
begin
  Result := False;
  
  if APath <> '' then
    FilePath := APath
  else
    FilePath := FConfigPath;
  
  try
    // 确保目录存在
    Dir := TPath.GetDirectoryName(FilePath);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    
    JsonObj := TJSONObject.Create;
    try
      // FileCopy
      Section := TJSONObject.Create;
      Section.AddPair('BufferSize', TJSONNumber.Create(FFileCopy.BufferSize));
      Section.AddPair('MaxParallel', TJSONNumber.Create(FFileCopy.MaxParallel));
      Section.AddPair('RetryCount', TJSONNumber.Create(FFileCopy.RetryCount));
      Section.AddPair('RetryDelayMs', TJSONNumber.Create(FFileCopy.RetryDelayMs));
      Section.AddPair('LargeFileThreshold', TJSONNumber.Create(FFileCopy.LargeFileThreshold));
      JsonObj.AddPair('FileCopy', Section);
      
      // NetworkRecovery
      Section := TJSONObject.Create;
      Section.AddPair('CheckIntervalSec', TJSONNumber.Create(FNetworkRecovery.CheckIntervalSec));
      Section.AddPair('MaxRetries', TJSONNumber.Create(FNetworkRecovery.MaxRetries));
      JsonArr := TJSONArray.Create;
      for I := 0 to High(FNetworkRecovery.RetryDelays) do
        JsonArr.Add(FNetworkRecovery.RetryDelays[I]);
      Section.AddPair('RetryDelays', JsonArr);
      JsonObj.AddPair('NetworkRecovery', Section);
      
      // SyncTaskDefaults
      Section := TJSONObject.Create;
      Section.AddPair('UseParallelCopy', TJSONBool.Create(FSyncTaskDefaults.UseParallelCopy));
      Section.AddPair('ParallelCopyThreads', TJSONNumber.Create(FSyncTaskDefaults.ParallelCopyThreads));
      Section.AddPair('RealtimeIntervalMs', TJSONNumber.Create(FSyncTaskDefaults.RealtimeIntervalMs));
      Section.AddPair('DebounceIntervalMs', TJSONNumber.Create(FSyncTaskDefaults.DebounceIntervalMs));
      Section.AddPair('UseHashComparison', TJSONBool.Create(FSyncTaskDefaults.UseHashComparison));
      Section.AddPair('UseAsyncCopy', TJSONBool.Create(FSyncTaskDefaults.UseAsyncCopy));
      Section.AddPair('CallbackOnMainThread', TJSONBool.Create(FSyncTaskDefaults.CallbackOnMainThread));
      JsonObj.AddPair('SyncTaskDefaults', Section);
      
      // Log
      Section := TJSONObject.Create;
      Section.AddPair('MaxFileSizeMB', TJSONNumber.Create(FLog.MaxFileSizeMB));
      Section.AddPair('MaxFileCount', TJSONNumber.Create(FLog.MaxFileCount));
      Section.AddPair('EnableDebugOutput', TJSONBool.Create(FLog.EnableDebugOutput));
      Section.AddPair('EnableFileLogging', TJSONBool.Create(FLog.EnableFileLogging));
      JsonObj.AddPair('Log', Section);
      
      // RecycleBin
      Section := TJSONObject.Create;
      Section.AddPair('DefaultRetentionDays', TJSONNumber.Create(FRecycleBin.DefaultRetentionDays));
      Section.AddPair('CleanupIntervalHours', TJSONNumber.Create(FRecycleBin.CleanupIntervalHours));
      JsonObj.AddPair('RecycleBin', Section);
      
      // FileScan
      Section := TJSONObject.Create;
      Section.AddPair('BatchSize', TJSONNumber.Create(FFileScan.BatchSize));
      Section.AddPair('ProgressIntervalMs', TJSONNumber.Create(FFileScan.ProgressIntervalMs));
      JsonObj.AddPair('FileScan', Section);
      
      // 格式化输出
      JsonStr := JsonObj.Format(2);
      TFile.WriteAllText(FilePath, JsonStr, TEncoding.UTF8);
      
      FConfigPath := FilePath;
      FDirty := False;
      Result := True;
    finally
      JsonObj.Free;
    end;
  except
    on E: Exception do
    begin
      OutputDebugString(PChar('TAppConfig.SaveToFile failed: ' + E.Message));
    end;
  end;
end;

function TAppConfig.GetValue(const Section, Key: string; DefaultValue: Variant): Variant;
begin
  // 通用配置获取方法（简化实现，后续可扩展）
  Result := DefaultValue;
  
  if SameText(Section, 'FileCopy') then
  begin
    if SameText(Key, 'BufferSize') then Result := FFileCopy.BufferSize
    else if SameText(Key, 'MaxParallel') then Result := FFileCopy.MaxParallel
    else if SameText(Key, 'RetryCount') then Result := FFileCopy.RetryCount
    else if SameText(Key, 'RetryDelayMs') then Result := FFileCopy.RetryDelayMs;
  end
  else if SameText(Section, 'SyncTaskDefaults') then
  begin
    if SameText(Key, 'UseParallelCopy') then Result := FSyncTaskDefaults.UseParallelCopy
    else if SameText(Key, 'ParallelCopyThreads') then Result := FSyncTaskDefaults.ParallelCopyThreads
    else if SameText(Key, 'RealtimeIntervalMs') then Result := Integer(FSyncTaskDefaults.RealtimeIntervalMs)
    else if SameText(Key, 'DebounceIntervalMs') then Result := Integer(FSyncTaskDefaults.DebounceIntervalMs)
    else if SameText(Key, 'UseAsyncCopy') then Result := FSyncTaskDefaults.UseAsyncCopy
    else if SameText(Key, 'CallbackOnMainThread') then Result := FSyncTaskDefaults.CallbackOnMainThread;
  end
  else if SameText(Section, 'RecycleBin') then
  begin
    if SameText(Key, 'DefaultRetentionDays') then Result := FRecycleBin.DefaultRetentionDays
    else if SameText(Key, 'CleanupIntervalHours') then Result := FRecycleBin.CleanupIntervalHours;
  end;
end;

procedure TAppConfig.SetValue(const Section, Key: string; Value: Variant);
begin
  FDirty := True;
  
  if SameText(Section, 'FileCopy') then
  begin
    if SameText(Key, 'BufferSize') then FFileCopy.BufferSize := Value
    else if SameText(Key, 'MaxParallel') then FFileCopy.MaxParallel := Value
    else if SameText(Key, 'RetryCount') then FFileCopy.RetryCount := Value
    else if SameText(Key, 'RetryDelayMs') then FFileCopy.RetryDelayMs := Value;
  end
  else if SameText(Section, 'SyncTaskDefaults') then
  begin
    if SameText(Key, 'UseParallelCopy') then FSyncTaskDefaults.UseParallelCopy := Value
    else if SameText(Key, 'ParallelCopyThreads') then FSyncTaskDefaults.ParallelCopyThreads := Value
    else if SameText(Key, 'RealtimeIntervalMs') then FSyncTaskDefaults.RealtimeIntervalMs := Value
    else if SameText(Key, 'DebounceIntervalMs') then FSyncTaskDefaults.DebounceIntervalMs := Value
    else if SameText(Key, 'UseAsyncCopy') then FSyncTaskDefaults.UseAsyncCopy := Value
    else if SameText(Key, 'CallbackOnMainThread') then FSyncTaskDefaults.CallbackOnMainThread := Value;
  end
  else if SameText(Section, 'RecycleBin') then
  begin
    if SameText(Key, 'DefaultRetentionDays') then FRecycleBin.DefaultRetentionDays := Value
    else if SameText(Key, 'CleanupIntervalHours') then FRecycleBin.CleanupIntervalHours := Value;
  end;
end;

initialization
  TAppConfig.FInstance := nil;
  TAppConfig.FLock := nil;

finalization
  TAppConfig.ReleaseInstance;

end.
