unit uConflictManager;

{*******************************************************************************
  DeepSync - Conflict Manager
  
  管理同步冲突的检测、记录和解决。
  提供冲突列表视图和批量处理功能。
  
  Created: 2025-12-28
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.IOUtils,
  System.SyncObjs, System.DateUtils;

type
  // 冲突类型
  TConflictType = (
    ctModified,      // 双方都修改
    ctDeletedSource, // 源删除，目标修改
    ctDeletedTarget, // 源修改，目标删除
    ctTypeChange     // 文件/目录类型变化
  );
  
  // 冲突解决方式
  TConflictResolution = (
    crPending,       // 待处理
    crKeepSource,    // 保留源
    crKeepTarget,    // 保留目标
    crKeepBoth,      // 保留两者
    crSkip,          // 跳过
    crMerge          // 合并（文本文件）
  );
  
  // 冲突项
  TConflictItem = class
  private
    FID: string;
    FTaskID: Integer;
    FRelativePath: string;
    FSourcePath: string;
    FTargetPath: string;
    FConflictType: TConflictType;
    FResolution: TConflictResolution;
    FSourceSize: Int64;
    FTargetSize: Int64;
    FSourceTime: TDateTime;
    FTargetTime: TDateTime;
    FDetectedAt: TDateTime;
    FResolvedAt: TDateTime;
    FSourceHash: string;
    FTargetHash: string;
  public
    constructor Create;
    property ID: string read FID write FID;
    property TaskID: Integer read FTaskID write FTaskID;
    property RelativePath: string read FRelativePath write FRelativePath;
    property SourcePath: string read FSourcePath write FSourcePath;
    property TargetPath: string read FTargetPath write FTargetPath;
    property ConflictType: TConflictType read FConflictType write FConflictType;
    property Resolution: TConflictResolution read FResolution write FResolution;
    property SourceSize: Int64 read FSourceSize write FSourceSize;
    property TargetSize: Int64 read FTargetSize write FTargetSize;
    property SourceTime: TDateTime read FSourceTime write FSourceTime;
    property TargetTime: TDateTime read FTargetTime write FTargetTime;
    property DetectedAt: TDateTime read FDetectedAt write FDetectedAt;
    property ResolvedAt: TDateTime read FResolvedAt write FResolvedAt;
    property SourceHash: string read FSourceHash write FSourceHash;
    property TargetHash: string read FTargetHash write FTargetHash;
    
    function GetConflictTypeText: string;
    function GetResolutionText: string;
    function GetSizeDiffText: string;
    function GetTimeDiffText: string;
  end;
  
  // 冲突事件
  TConflictEvent = procedure(Sender: TObject; Item: TConflictItem) of object;
  TConflictResolvedEvent = procedure(Sender: TObject; Item: TConflictItem; 
    Resolution: TConflictResolution) of object;
  
  // 冲突管理器
  TConflictManager = class
  private
    FConflicts: TObjectList<TConflictItem>;
    FLock: TCriticalSection;
    FOnConflictDetected: TConflictEvent;
    FOnConflictResolved: TConflictResolvedEvent;
    
    function GenerateID: string;
  public
    constructor Create;
    destructor Destroy; override;
    
    // 添加冲突
    function AddConflict(ATaskID: Integer; const ARelativePath, ASourcePath, ATargetPath: string;
      AType: TConflictType): TConflictItem;
    
    // 解决冲突
    procedure ResolveConflict(const AID: string; AResolution: TConflictResolution);
    procedure ResolveAll(AResolution: TConflictResolution);
    procedure ResolveByTask(ATaskID: Integer; AResolution: TConflictResolution);
    
    // 查询
    function GetConflict(const AID: string): TConflictItem;
    function GetConflictsByTask(ATaskID: Integer): TArray<TConflictItem>;
    function GetPendingConflicts: TArray<TConflictItem>;
    function GetAllConflicts: TArray<TConflictItem>;
    function GetPendingCount: Integer;
    function GetTotalCount: Integer;
    
    // 清理
    procedure ClearResolved;
    procedure ClearByTask(ATaskID: Integer);
    procedure ClearAll;
    
    // 事件
    property OnConflictDetected: TConflictEvent read FOnConflictDetected write FOnConflictDetected;
    property OnConflictResolved: TConflictResolvedEvent read FOnConflictResolved write FOnConflictResolved;
  end;
  
  // 全局冲突管理器
  function ConflictManager: TConflictManager;

implementation

uses
  DeepBase.i18n;

var
  _ConflictManager: TConflictManager;
  _ConflictManagerLock: TCriticalSection;

function ConflictManager: TConflictManager;
begin
  if not Assigned(_ConflictManager) then
  begin
    _ConflictManagerLock.Enter;
    try
      if not Assigned(_ConflictManager) then
        _ConflictManager := TConflictManager.Create;
    finally
      _ConflictManagerLock.Leave;
    end;
  end;
  Result := _ConflictManager;
end;

{ TConflictItem }

constructor TConflictItem.Create;
begin
  inherited Create;
  FResolution := crPending;
  FDetectedAt := Now;
end;

function TConflictItem.GetConflictTypeText: string;
begin
  case FConflictType of
    ctModified: Result := T('Conflict.Type.Modified');
    ctDeletedSource: Result := T('Conflict.Type.DeletedSource');
    ctDeletedTarget: Result := T('Conflict.Type.DeletedTarget');
    ctTypeChange: Result := T('Conflict.Type.TypeChange');
  else
    Result := T('Conflict.Type.Unknown');
  end;
end;

function TConflictItem.GetResolutionText: string;
begin
  case FResolution of
    crPending: Result := T('Conflict.Resolution.Pending');
    crKeepSource: Result := T('Conflict.Resolution.KeepSource');
    crKeepTarget: Result := T('Conflict.Resolution.KeepTarget');
    crKeepBoth: Result := T('Conflict.Resolution.KeepBoth');
    crSkip: Result := T('Conflict.Resolution.Skip');
    crMerge: Result := T('Conflict.Resolution.Merge');
  else
    Result := T('Conflict.Resolution.Unknown');
  end;
end;

function TConflictItem.GetSizeDiffText: string;
var
  Diff: Int64;
begin
  Diff := FSourceSize - FTargetSize;
  if Diff = 0 then
    Result := T('Conflict.SizeSame')
  else if Diff > 0 then
    Result := TFmt('Conflict.SourceLarger', [Diff])
  else
    Result := TFmt('Conflict.TargetLarger', [-Diff]);
end;

function TConflictItem.GetTimeDiffText: string;
begin
  if FSourceTime > FTargetTime then
    Result := T('Conflict.SourceNewer')
  else if FSourceTime < FTargetTime then
    Result := T('Conflict.TargetNewer')
  else
    Result := T('Conflict.TimeSame');
end;

{ TConflictManager }

constructor TConflictManager.Create;
begin
  inherited Create;
  FConflicts := TObjectList<TConflictItem>.Create(True);
  FLock := TCriticalSection.Create;
end;

destructor TConflictManager.Destroy;
begin
  FreeAndNil(FConflicts);
  FreeAndNil(FLock);
  inherited;
end;

function TConflictManager.GenerateID: string;
begin
  Result := TGUID.NewGuid.ToString;
end;

function TConflictManager.AddConflict(ATaskID: Integer; 
  const ARelativePath, ASourcePath, ATargetPath: string;
  AType: TConflictType): TConflictItem;
begin
  Result := TConflictItem.Create;
  Result.ID := GenerateID;
  Result.TaskID := ATaskID;
  Result.RelativePath := ARelativePath;
  Result.SourcePath := ASourcePath;
  Result.TargetPath := ATargetPath;
  Result.ConflictType := AType;
  
  // 获取文件信息
  if TFile.Exists(ASourcePath) then
  begin
    Result.SourceSize := TFile.GetSize(ASourcePath);
    Result.SourceTime := TFile.GetLastWriteTime(ASourcePath);
  end;
  
  if TFile.Exists(ATargetPath) then
  begin
    Result.TargetSize := TFile.GetSize(ATargetPath);
    Result.TargetTime := TFile.GetLastWriteTime(ATargetPath);
  end;
  
  FLock.Enter;
  try
    FConflicts.Add(Result);
  finally
    FLock.Leave;
  end;
  
  if Assigned(FOnConflictDetected) then
    FOnConflictDetected(Self, Result);
end;

procedure TConflictManager.ResolveConflict(const AID: string; 
  AResolution: TConflictResolution);
var
  Item: TConflictItem;
begin
  FLock.Enter;
  try
    for Item in FConflicts do
    begin
      if Item.ID = AID then
      begin
        Item.Resolution := AResolution;
        Item.FResolvedAt := Now;
        if Assigned(FOnConflictResolved) then
          FOnConflictResolved(Self, Item, AResolution);
        Break;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConflictManager.ResolveAll(AResolution: TConflictResolution);
var
  Item: TConflictItem;
begin
  FLock.Enter;
  try
    for Item in FConflicts do
    begin
      if Item.Resolution = crPending then
      begin
        Item.Resolution := AResolution;
        Item.FResolvedAt := Now;
        if Assigned(FOnConflictResolved) then
          FOnConflictResolved(Self, Item, AResolution);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConflictManager.ResolveByTask(ATaskID: Integer; 
  AResolution: TConflictResolution);
var
  Item: TConflictItem;
begin
  FLock.Enter;
  try
    for Item in FConflicts do
    begin
      if (Item.TaskID = ATaskID) and (Item.Resolution = crPending) then
      begin
        Item.Resolution := AResolution;
        Item.FResolvedAt := Now;
        if Assigned(FOnConflictResolved) then
          FOnConflictResolved(Self, Item, AResolution);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TConflictManager.GetConflict(const AID: string): TConflictItem;
var
  Item: TConflictItem;
begin
  Result := nil;
  FLock.Enter;
  try
    for Item in FConflicts do
      if Item.ID = AID then
        Exit(Item);
  finally
    FLock.Leave;
  end;
end;

function TConflictManager.GetConflictsByTask(ATaskID: Integer): TArray<TConflictItem>;
var
  List: TList<TConflictItem>;
  Item: TConflictItem;
begin
  List := TList<TConflictItem>.Create;
  try
    FLock.Enter;
    try
      for Item in FConflicts do
        if Item.TaskID = ATaskID then
          List.Add(Item);
    finally
      FLock.Leave;
    end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TConflictManager.GetPendingConflicts: TArray<TConflictItem>;
var
  List: TList<TConflictItem>;
  Item: TConflictItem;
begin
  List := TList<TConflictItem>.Create;
  try
    FLock.Enter;
    try
      for Item in FConflicts do
        if Item.Resolution = crPending then
          List.Add(Item);
    finally
      FLock.Leave;
    end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TConflictManager.GetAllConflicts: TArray<TConflictItem>;
begin
  FLock.Enter;
  try
    Result := FConflicts.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TConflictManager.GetPendingCount: Integer;
var
  Item: TConflictItem;
begin
  Result := 0;
  FLock.Enter;
  try
    for Item in FConflicts do
      if Item.Resolution = crPending then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TConflictManager.GetTotalCount: Integer;
begin
  FLock.Enter;
  try
    Result := FConflicts.Count;
  finally
    FLock.Leave;
  end;
end;

procedure TConflictManager.ClearResolved;
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := FConflicts.Count - 1 downto 0 do
      if FConflicts[I].Resolution <> crPending then
        FConflicts.Delete(I);
  finally
    FLock.Leave;
  end;
end;

procedure TConflictManager.ClearByTask(ATaskID: Integer);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := FConflicts.Count - 1 downto 0 do
      if FConflicts[I].TaskID = ATaskID then
        FConflicts.Delete(I);
  finally
    FLock.Leave;
  end;
end;

procedure TConflictManager.ClearAll;
begin
  FLock.Enter;
  try
    FConflicts.Clear;
  finally
    FLock.Leave;
  end;
end;

initialization
  _ConflictManagerLock := TCriticalSection.Create;

finalization
  FreeAndNil(_ConflictManager);
  FreeAndNil(_ConflictManagerLock);

end.
