unit uAppConfig;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes,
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
  /// 纯离线内网模式配置（DB1 唯一真相源：Network.*）
  /// </summary>
  TAirGapConfig = record
    AirGappedMode: Boolean;
    DiscoveryServer: string;
    RelayServer: string;
    class function Default: TAirGapConfig; static;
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
    LogIntervalFiles: Integer;     // 每X个文件记录一次详细日志（默认20）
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

  /// <summary>
  /// 应用程序配置管理器 (单例)
  /// </summary>
  TAppConfig = class
  private
    class var FInstance: TAppConfig;
    class var FLock: TCriticalSection;
  private
    FFileCopy: TFileCopyConfig;
    FNetworkRecovery: TNetworkRecoveryConfig;
    FAirGap: TAirGapConfig;
    FSyncTaskDefaults: TSyncTaskDefaults;
    FLog: TLogConfig;
    FRecycleBin: TRecycleBinConfig;
    FFileScan: TFileScanConfig;
    FDirty: Boolean;
    
    constructor Create;
    procedure LoadDefaults;
    procedure LoadFromDeepBase;
    function SaveToDeepBase: Boolean;
  public
    destructor Destroy; override;
    
    class function Instance: TAppConfig;
    class procedure ReleaseInstance;
    
    /// <summary>
    /// 重置为默认值
    /// </summary>
    procedure ResetToDefaults;

    /// <summary>
    /// 保存到 DeepBase.Config / Security
    /// </summary>
    function Save: Boolean;
    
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
    property AirGap: TAirGapConfig read FAirGap write FAirGap;
    property SyncTaskDefaults: TSyncTaskDefaults read FSyncTaskDefaults write FSyncTaskDefaults;
    property Log: TLogConfig read FLog write FLog;
    property RecycleBin: TRecycleBinConfig read FRecycleBin write FRecycleBin;
    property FileScan: TFileScanConfig read FFileScan write FFileScan;
    property IsDirty: Boolean read FDirty;
  end;

/// <summary>
/// 全局配置访问快捷方式
/// </summary>
function AppConfig: TAppConfig;

implementation

uses
  System.Variants,
  DeepBase.Manager,
  DeepBase.Config,
  DeepBase.Security;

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

{ TAirGapConfig }

class function TAirGapConfig.Default: TAirGapConfig;
begin
  Result.AirGappedMode := False;
  Result.DiscoveryServer := '';
  Result.RelayServer := '';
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
  Result.LogIntervalFiles := 20;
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
  // 先加载内置默认值
  LoadDefaults;
  // 再从 DeepBase.Config 覆盖（如有配置）
  try
    LoadFromDeepBase;
  except
    // 如果 DeepBase 尚未完全初始化或表结构未就绪，保持默认值即可
  end;
  FDirty := False;
end;

destructor TAppConfig.Destroy;
begin
  inherited;
end;

class function TAppConfig.Instance: TAppConfig;
var
  NewLock: TCriticalSection;
begin
  // 使用双重检查锁定和原子操作确保线程安全
  if not Assigned(FLock) then
  begin
    NewLock := TCriticalSection.Create;
    if TInterlocked.CompareExchange(Pointer(FLock), Pointer(NewLock), nil) <> nil then
      NewLock.Free;  // 另一个线程已创建锁，释放我们创建的
  end;
    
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

procedure TAppConfig.LoadDefaults;
begin
  FFileCopy := TFileCopyConfig.Default;
  FNetworkRecovery := TNetworkRecoveryConfig.Default;
  FAirGap := TAirGapConfig.Default;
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

function TAppConfig.Save: Boolean;
begin
  Result := SaveToDeepBase;
end;

procedure TAppConfig.LoadFromDeepBase;
var
  S: string;
  Parts: TArray<string>;
  I: Integer;
begin
  // FileCopy
  FFileCopy.BufferSize := GetConfigInt('FileCopy.BufferSize', FFileCopy.BufferSize);
  FFileCopy.MaxParallel := GetConfigInt('FileCopy.MaxParallel', FFileCopy.MaxParallel);
  FFileCopy.RetryCount := GetConfigInt('FileCopy.RetryCount', FFileCopy.RetryCount);
  FFileCopy.RetryDelayMs := GetConfigInt('FileCopy.RetryDelayMs', FFileCopy.RetryDelayMs);
  S := GetConfig('FileCopy.LargeFileThreshold', '');
  if S <> '' then
    FFileCopy.LargeFileThreshold := StrToInt64Def(S, FFileCopy.LargeFileThreshold);

  // NetworkRecovery
  FNetworkRecovery.CheckIntervalSec := GetConfigInt('NetworkRecovery.CheckIntervalSec', FNetworkRecovery.CheckIntervalSec);
  FNetworkRecovery.MaxRetries := GetConfigInt('NetworkRecovery.MaxRetries', FNetworkRecovery.MaxRetries);
  S := GetConfig('NetworkRecovery.RetryDelays', '');
  if S <> '' then
  begin
    Parts := S.Split([',']);
    SetLength(FNetworkRecovery.RetryDelays, Length(Parts));
    for I := 0 to High(Parts) do
      FNetworkRecovery.RetryDelays[I] := StrToIntDef(Trim(Parts[I]), FNetworkRecovery.RetryDelays[I]);
  end;

  // Network
  FAirGap.AirGappedMode := GetConfigBool('Network.AirGappedMode', FAirGap.AirGappedMode);
  FAirGap.DiscoveryServer := GetConfig('Network.DiscoveryServer', FAirGap.DiscoveryServer);
  FAirGap.RelayServer := GetConfig('Network.RelayServer', FAirGap.RelayServer);

  // SyncTaskDefaults
  FSyncTaskDefaults.UseParallelCopy := GetConfigBool('SyncTaskDefaults.UseParallelCopy', FSyncTaskDefaults.UseParallelCopy);
  FSyncTaskDefaults.ParallelCopyThreads := GetConfigInt('SyncTaskDefaults.ParallelCopyThreads', FSyncTaskDefaults.ParallelCopyThreads);
  FSyncTaskDefaults.RealtimeIntervalMs := GetConfigInt('SyncTaskDefaults.RealtimeIntervalMs', Integer(FSyncTaskDefaults.RealtimeIntervalMs));
  FSyncTaskDefaults.DebounceIntervalMs := GetConfigInt('SyncTaskDefaults.DebounceIntervalMs', Integer(FSyncTaskDefaults.DebounceIntervalMs));
  FSyncTaskDefaults.UseHashComparison := GetConfigBool('SyncTaskDefaults.UseHashComparison', FSyncTaskDefaults.UseHashComparison);
  FSyncTaskDefaults.UseAsyncCopy := GetConfigBool('SyncTaskDefaults.UseAsyncCopy', FSyncTaskDefaults.UseAsyncCopy);
  FSyncTaskDefaults.CallbackOnMainThread := GetConfigBool('SyncTaskDefaults.CallbackOnMainThread', FSyncTaskDefaults.CallbackOnMainThread);
  FSyncTaskDefaults.LogIntervalFiles := GetConfigInt('SyncTaskDefaults.LogIntervalFiles', FSyncTaskDefaults.LogIntervalFiles);
  if FSyncTaskDefaults.LogIntervalFiles < 1 then
    FSyncTaskDefaults.LogIntervalFiles := 1;

  // Log
  FLog.MaxFileSizeMB := GetConfigInt('Log.MaxFileSizeMB', FLog.MaxFileSizeMB);
  FLog.MaxFileCount := GetConfigInt('Log.MaxFileCount', FLog.MaxFileCount);
  FLog.EnableDebugOutput := GetConfigBool('Log.EnableDebugOutput', FLog.EnableDebugOutput);
  FLog.EnableFileLogging := GetConfigBool('Log.EnableFileLogging', FLog.EnableFileLogging);

  // RecycleBin
  FRecycleBin.DefaultRetentionDays := GetConfigInt('RecycleBin.DefaultRetentionDays', FRecycleBin.DefaultRetentionDays);
  FRecycleBin.CleanupIntervalHours := GetConfigInt('RecycleBin.CleanupIntervalHours', FRecycleBin.CleanupIntervalHours);

  // FileScan
  FFileScan.BatchSize := GetConfigInt('FileScan.BatchSize', FFileScan.BatchSize);
  FFileScan.ProgressIntervalMs := GetConfigInt('FileScan.ProgressIntervalMs', FFileScan.ProgressIntervalMs);

end;

function TAppConfig.SaveToDeepBase: Boolean;
var
  I: Integer;
  DelaysStr: string;
begin
  Result := False;
  try
    // FileCopy
    SetConfigInt('FileCopy.BufferSize', FFileCopy.BufferSize);
    SetConfigInt('FileCopy.MaxParallel', FFileCopy.MaxParallel);
    SetConfigInt('FileCopy.RetryCount', FFileCopy.RetryCount);
    SetConfigInt('FileCopy.RetryDelayMs', FFileCopy.RetryDelayMs);
    SetConfig('FileCopy.LargeFileThreshold', FFileCopy.LargeFileThreshold.ToString);

    // NetworkRecovery
    SetConfigInt('NetworkRecovery.CheckIntervalSec', FNetworkRecovery.CheckIntervalSec);
    SetConfigInt('NetworkRecovery.MaxRetries', FNetworkRecovery.MaxRetries);
    DelaysStr := '';
    for I := 0 to High(FNetworkRecovery.RetryDelays) do
    begin
      if DelaysStr <> '' then
        DelaysStr := DelaysStr + ',';
      DelaysStr := DelaysStr + FNetworkRecovery.RetryDelays[I].ToString;
    end;
    SetConfig('NetworkRecovery.RetryDelays', DelaysStr);

    // Network
    SetConfigBool('Network.AirGappedMode', FAirGap.AirGappedMode);
    SetConfig('Network.DiscoveryServer', FAirGap.DiscoveryServer);
    SetConfig('Network.RelayServer', FAirGap.RelayServer);

    // SyncTaskDefaults
    SetConfigBool('SyncTaskDefaults.UseParallelCopy', FSyncTaskDefaults.UseParallelCopy);
    SetConfigInt('SyncTaskDefaults.ParallelCopyThreads', FSyncTaskDefaults.ParallelCopyThreads);
    SetConfigInt('SyncTaskDefaults.RealtimeIntervalMs', Integer(FSyncTaskDefaults.RealtimeIntervalMs));
    SetConfigInt('SyncTaskDefaults.DebounceIntervalMs', Integer(FSyncTaskDefaults.DebounceIntervalMs));
    SetConfigBool('SyncTaskDefaults.UseHashComparison', FSyncTaskDefaults.UseHashComparison);
    SetConfigBool('SyncTaskDefaults.UseAsyncCopy', FSyncTaskDefaults.UseAsyncCopy);
    SetConfigBool('SyncTaskDefaults.CallbackOnMainThread', FSyncTaskDefaults.CallbackOnMainThread);
    SetConfigInt('SyncTaskDefaults.LogIntervalFiles', FSyncTaskDefaults.LogIntervalFiles);

    // Log
    SetConfigInt('Log.MaxFileSizeMB', FLog.MaxFileSizeMB);
    SetConfigInt('Log.MaxFileCount', FLog.MaxFileCount);
    SetConfigBool('Log.EnableDebugOutput', FLog.EnableDebugOutput);
    SetConfigBool('Log.EnableFileLogging', FLog.EnableFileLogging);

    // RecycleBin
    SetConfigInt('RecycleBin.DefaultRetentionDays', FRecycleBin.DefaultRetentionDays);
    SetConfigInt('RecycleBin.CleanupIntervalHours', FRecycleBin.CleanupIntervalHours);

    // FileScan
    SetConfigInt('FileScan.BatchSize', FFileScan.BatchSize);
    SetConfigInt('FileScan.ProgressIntervalMs', FFileScan.ProgressIntervalMs);


    FDirty := False;
    Result := True;
  except
    // 配置写入失败时不抛出，让调用方继续运行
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
    else if SameText(Key, 'CallbackOnMainThread') then Result := FSyncTaskDefaults.CallbackOnMainThread
    else if SameText(Key, 'LogIntervalFiles') then Result := FSyncTaskDefaults.LogIntervalFiles;
  end
  else if SameText(Section, 'RecycleBin') then
  begin
    if SameText(Key, 'DefaultRetentionDays') then Result := FRecycleBin.DefaultRetentionDays
    else if SameText(Key, 'CleanupIntervalHours') then Result := FRecycleBin.CleanupIntervalHours;
  end
  else if SameText(Section, 'Network') then
  begin
    if SameText(Key, 'AirGappedMode') then Result := FAirGap.AirGappedMode
    else if SameText(Key, 'DiscoveryServer') then Result := FAirGap.DiscoveryServer
    else if SameText(Key, 'RelayServer') then Result := FAirGap.RelayServer;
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
    else if SameText(Key, 'CallbackOnMainThread') then FSyncTaskDefaults.CallbackOnMainThread := Value
    else if SameText(Key, 'LogIntervalFiles') then FSyncTaskDefaults.LogIntervalFiles := Value;
  end
  else if SameText(Section, 'RecycleBin') then
  begin
    if SameText(Key, 'DefaultRetentionDays') then FRecycleBin.DefaultRetentionDays := Value
    else if SameText(Key, 'CleanupIntervalHours') then FRecycleBin.CleanupIntervalHours := Value;
  end
  else if SameText(Section, 'Network') then
  begin
    if SameText(Key, 'AirGappedMode') then FAirGap.AirGappedMode := Value
    else if SameText(Key, 'DiscoveryServer') then FAirGap.DiscoveryServer := Value
    else if SameText(Key, 'RelayServer') then FAirGap.RelayServer := Value;
  end;
end;

initialization
  TAppConfig.FInstance := nil;
  TAppConfig.FLock := nil;

finalization
  TAppConfig.ReleaseInstance;

end.
