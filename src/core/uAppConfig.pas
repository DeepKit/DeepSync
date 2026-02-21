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
  /// 快传配置
  /// </summary>
  TQuickShareConfig = record
    EnableSoundNotification: Boolean; // 启用声音提示
    EnableE2EEncryption: Boolean;     // 启用端到端加密
    E2ESharedKey: string;             // 共享密钥（加密存储）
    class function Default: TQuickShareConfig; static;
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
    FQuickShare: TQuickShareConfig;
    FDirty: Boolean;
    
    constructor Create;
    function GetDefaultConfigPath: string;
    procedure LoadDefaults;
    procedure LoadFromUniBase;
    function SaveToUniBase: Boolean;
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
    property QuickShare: TQuickShareConfig read FQuickShare write FQuickShare;
    property ConfigPath: string read FConfigPath;
    property IsDirty: Boolean read FDirty;
  end;

/// <summary>
/// 全局配置访问快捷方式
/// </summary>
function AppConfig: TAppConfig;

implementation

uses
  System.Variants,
  UniBase.Manager,
  UniBase.Config,
  UniBase.Security;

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

{ TQuickShareConfig }

class function TQuickShareConfig.Default: TQuickShareConfig;
begin
  Result.EnableSoundNotification := True; // 默认启用声音提示
  Result.EnableE2EEncryption := False;    // 默认关闭 E2E 加密
  Result.E2ESharedKey := '';              // 默认无密钥
end;

{ TAppConfig }

constructor TAppConfig.Create;
begin
  inherited Create;
  FConfigPath := GetDefaultConfigPath;
  // 先加载内置默认值
  LoadDefaults;
  // 再从 UniBase.Config 覆盖（如有配置）
  try
    LoadFromUniBase;
  except
    // 如果 UniBase 尚未完全初始化或表结构未就绪，保持默认值即可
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
  FQuickShare := TQuickShareConfig.Default;
end;

procedure TAppConfig.ResetToDefaults;
begin
  LoadDefaults;
  FDirty := True;
end;

procedure TAppConfig.LoadFromUniBase;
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

  // QuickShare
  FQuickShare.EnableSoundNotification := GetConfigBool('QuickShare.EnableSoundNotification', FQuickShare.EnableSoundNotification);
  FQuickShare.EnableE2EEncryption := GetConfigBool('QuickShare.EnableE2EEncryption', FQuickShare.EnableE2EEncryption);
  // E2E 共享密钥使用 UniBase.Security 安全存储
  try
    FQuickShare.E2ESharedKey := LoadSecret('QuickShare.E2ESharedKey');
  except
    FQuickShare.E2ESharedKey := '';
  end;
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
        FSyncTaskDefaults.LogIntervalFiles := Section.GetValue<Integer>('LogIntervalFiles', FSyncTaskDefaults.LogIntervalFiles);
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
      try
        UBLogger.Error('TAppConfig.LoadFromFile failed: ' + E.Message, 'OmniSync.AppConfig');
      except
        // Never raise from logging
      end;
      // 加载失败，使用默认值
      LoadDefaults;
    end;
  end;
end;

function TAppConfig.SaveToFile(const APath: string): Boolean;
begin
  // 9.0.2 之后配置改由 UniBase.Config 持久化，不再写入 config.json
  Result := SaveToUniBase;
end;

function TAppConfig.SaveToUniBase: Boolean;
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

    // QuickShare
    SetConfigBool('QuickShare.EnableSoundNotification', FQuickShare.EnableSoundNotification);
    SetConfigBool('QuickShare.EnableE2EEncryption', FQuickShare.EnableE2EEncryption);
    // E2E 共享密钥使用 UniBase.Security 安全存储
    if FQuickShare.E2ESharedKey <> '' then
      SaveSecret('QuickShare.E2ESharedKey', FQuickShare.E2ESharedKey, 'QuickShare E2E Shared Key')
    else if SecretExists('QuickShare.E2ESharedKey') then
      ; // 保留已有密钥，不删除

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
  end;
end;

initialization
  TAppConfig.FInstance := nil;
  TAppConfig.FLock := nil;

finalization
  TAppConfig.ReleaseInstance;

end.
