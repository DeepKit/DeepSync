unit uSyncTaskModel;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, uSyncDatabase, uFileHasher, uFileSystemWatcher,
  uAppConfig;

type
  /// <summary>
  /// 同步任务数据模型 - 只包含属性，不包含业务逻辑
  /// </summary>
  TSyncTaskModel = class(TPersistent)
  private
    // 基本信息
    FTaskID: Integer;
    FName: string;
    FSourcePath: string;
    FTargetPath: string;
    // 同步模式
    FMode: TSyncMode;
    FStatus: TSyncStatus;
    FCategory: TSyncCategory;
    FEnabled: Boolean;
    // 冲突和方向
    FConflictStrategy: TConflictStrategy;
    FSyncDirection: TSyncDirection;
    // 过滤规则
    FFilterRules: string;
    FPresetID: Integer;
    // 哈希比较
    FUseHashComparison: Boolean;
    FHashOption: THashOption;
    // 并行复制
    FUseParallelCopy: Boolean;
    FParallelCopyThreads: Integer;
    // 异步复制
    FUseAsyncCopy: Boolean;
    FCallbackOnMainThread: Boolean;
    // 实时监控参数
    FRealtimeIntervalMs: Cardinal;
    FRealtimeRecursive: Boolean;
    FWatchMode: TWatchMode;
    FDebounceIntervalMs: Cardinal;
  public
    constructor Create; virtual;
    procedure Assign(Source: TPersistent); override;
    procedure Clear;
    function Clone: TSyncTaskModel;
    
    // 将模型转换为数据库记录
    function ToDBTask: uSyncDatabase.TSyncTask;
    // 从数据库记录加载
    procedure FromDBTask(const ADBTask: uSyncDatabase.TSyncTask);
    
    // 基本信息
    property TaskID: Integer read FTaskID write FTaskID;
    property Name: string read FName write FName;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    // 同步模式
    property Mode: TSyncMode read FMode write FMode;
    property Status: TSyncStatus read FStatus write FStatus;
    property Category: TSyncCategory read FCategory write FCategory;
    property Enabled: Boolean read FEnabled write FEnabled;
    // 冲突和方向
    property ConflictStrategy: TConflictStrategy read FConflictStrategy write FConflictStrategy;
    property SyncDirection: TSyncDirection read FSyncDirection write FSyncDirection;
    // 过滤规则
    property FilterRules: string read FFilterRules write FFilterRules;
    property PresetID: Integer read FPresetID write FPresetID;
    // 哈希比较
    property UseHashComparison: Boolean read FUseHashComparison write FUseHashComparison;
    property HashOption: THashOption read FHashOption write FHashOption;
    // 并行复制
    property UseParallelCopy: Boolean read FUseParallelCopy write FUseParallelCopy;
    property ParallelCopyThreads: Integer read FParallelCopyThreads write FParallelCopyThreads;
    // 异步复制
    property UseAsyncCopy: Boolean read FUseAsyncCopy write FUseAsyncCopy;
    property CallbackOnMainThread: Boolean read FCallbackOnMainThread write FCallbackOnMainThread;
    // 实时监控参数
    property RealtimeIntervalMs: Cardinal read FRealtimeIntervalMs write FRealtimeIntervalMs;
    property RealtimeRecursive: Boolean read FRealtimeRecursive write FRealtimeRecursive;
    property WatchMode: TWatchMode read FWatchMode write FWatchMode;
    property DebounceIntervalMs: Cardinal read FDebounceIntervalMs write FDebounceIntervalMs;
  end;

implementation

{ TSyncTaskModel }

constructor TSyncTaskModel.Create;
begin
  inherited Create;
  Clear;
end;

procedure TSyncTaskModel.Clear;
var
  Defaults: TSyncTaskDefaults;
begin
  // Get defaults from config
  Defaults := AppConfig.SyncTaskDefaults;
  
  FTaskID := -1;
  FName := '';
  FSourcePath := '';
  FTargetPath := '';
  FMode := smManual;
  FStatus := ssIdle;
  FCategory := scCustom;
  FEnabled := True;
  FConflictStrategy := csAskUser;
  FSyncDirection := sdSourceToTarget;
  FFilterRules := '';
  FPresetID := -1;
  FUseHashComparison := Defaults.UseHashComparison;
  FHashOption := hoSampleHash;
  FUseParallelCopy := Defaults.UseParallelCopy;
  FParallelCopyThreads := Defaults.ParallelCopyThreads;
  FUseAsyncCopy := Defaults.UseAsyncCopy;
  FCallbackOnMainThread := Defaults.CallbackOnMainThread;
  FRealtimeIntervalMs := Defaults.RealtimeIntervalMs;
  FRealtimeRecursive := True;
  FWatchMode := wmNative;
  FDebounceIntervalMs := Defaults.DebounceIntervalMs;
end;

procedure TSyncTaskModel.Assign(Source: TPersistent);
var
  Src: TSyncTaskModel;
begin
  if Source is TSyncTaskModel then
  begin
    Src := TSyncTaskModel(Source);
    FTaskID := Src.FTaskID;
    FName := Src.FName;
    FSourcePath := Src.FSourcePath;
    FTargetPath := Src.FTargetPath;
    FMode := Src.FMode;
    FStatus := Src.FStatus;
    FCategory := Src.FCategory;
    FEnabled := Src.FEnabled;
    FConflictStrategy := Src.FConflictStrategy;
    FSyncDirection := Src.FSyncDirection;
    FFilterRules := Src.FFilterRules;
    FPresetID := Src.FPresetID;
    FUseHashComparison := Src.FUseHashComparison;
    FHashOption := Src.FHashOption;
    FUseParallelCopy := Src.FUseParallelCopy;
    FParallelCopyThreads := Src.FParallelCopyThreads;
    FUseAsyncCopy := Src.FUseAsyncCopy;
    FCallbackOnMainThread := Src.FCallbackOnMainThread;
    FRealtimeIntervalMs := Src.FRealtimeIntervalMs;
    FRealtimeRecursive := Src.FRealtimeRecursive;
    FWatchMode := Src.FWatchMode;
    FDebounceIntervalMs := Src.FDebounceIntervalMs;
  end
  else
    inherited Assign(Source);
end;

function TSyncTaskModel.Clone: TSyncTaskModel;
begin
  Result := TSyncTaskModel.Create;
  Result.Assign(Self);
end;

function TSyncTaskModel.ToDBTask: uSyncDatabase.TSyncTask;
begin
  Result.TaskID := FTaskID;
  Result.Name := FName;
  Result.SourcePath := FSourcePath;
  Result.TargetPath := FTargetPath;
  Result.SyncMode := FMode;
  Result.ConflictStrategy := FConflictStrategy;
  Result.SyncDirection := FSyncDirection;
  Result.IsEnabled := FEnabled;
  Result.FilterRules := FFilterRules;
  Result.PresetID := FPresetID;
  Result.UseHashComparison := FUseHashComparison;
  Result.HashOption := Integer(FHashOption);
end;

procedure TSyncTaskModel.FromDBTask(const ADBTask: uSyncDatabase.TSyncTask);
begin
  FTaskID := ADBTask.TaskID;
  FName := ADBTask.Name;
  FSourcePath := ADBTask.SourcePath;
  FTargetPath := ADBTask.TargetPath;
  FMode := ADBTask.SyncMode;
  FConflictStrategy := ADBTask.ConflictStrategy;
  FSyncDirection := ADBTask.SyncDirection;
  FEnabled := ADBTask.IsEnabled;
  FFilterRules := ADBTask.FilterRules;
  FPresetID := ADBTask.PresetID;
  FUseHashComparison := ADBTask.UseHashComparison;
  FHashOption := THashOption(ADBTask.HashOption);
end;

end.
