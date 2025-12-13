unit uAdaptiveEncoder;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Diagnostics,
  System.Generics.Collections,
  Winapi.Windows;

type
  // 编码器统计信息
  TEncoderStats = record
    CurrentQuality: Integer;      // 当前质量 (30-90)
    AvgFrameSize: Int64;          // 平均帧大小 (字节)
    AvgEncodeTime: Double;        // 平均编码时间 (毫秒)
    FrameRate: Double;            // 实际帧率
    QueueDepth: Integer;          // 发送队列深度
    KeyFrameRatio: Double;        // 关键帧比例
    BandwidthKBps: Double;        // 带宽 (KB/s)
    DroppedFrames: Integer;       // 丢弃帧数
    TotalFrames: Integer;         // 总帧数
    procedure Reset;
  end;
  
  // 质量调整策略
  TQualityStrategy = (
    qsFixed,        // 固定质量
    qsAdaptive,     // 自适应（根据编码时间）
    qsBandwidth,    // 带宽优先（根据帧大小）
    qsLatency       // 延迟优先（根据队列深度）
  );

  // 自适应编码器
  TAdaptiveEncoder = class
  private
    FLock: TCriticalSection;
    FMinQuality: Integer;
    FMaxQuality: Integer;
    FCurrentQuality: Integer;
    FTargetFrameRate: Integer;
    FTargetBandwidthKBps: Integer;  // 目标带宽 KB/s
    FMaxQueueDepth: Integer;
    FStrategy: TQualityStrategy;
    
    // 统计数据
    FFrameSizes: TList<Int64>;
    FEncodeTimes: TList<Double>;
    FFrameTimestamps: TList<Int64>;
    FKeyFrameCount: Integer;
    FDeltaFrameCount: Integer;
    FDroppedFrames: Integer;
    FTotalBytesSent: Int64;
    FStatsStartTime: Int64;
    FLastAdjustTime: Int64;
    
    // 平滑参数
    FQualityAdjustInterval: Integer;  // 质量调整间隔 (毫秒)
    FQualityStep: Integer;            // 每次调整步长
    
    function GetStats: TEncoderStats;
    procedure TrimHistory;
  public
    constructor Create;
    destructor Destroy; override;
    
    // 记录帧信息
    procedure RecordFrame(FrameSize: Int64; EncodeTimeMs: Double; IsKeyFrame: Boolean);
    procedure RecordDroppedFrame;
    procedure RecordQueueDepth(Depth: Integer);
    
    // 获取推荐质量
    function GetRecommendedQuality: Integer;
    
    // 手动调整
    procedure IncreaseQuality;
    procedure DecreaseQuality;
    procedure Reset;
    
    // 属性
    property MinQuality: Integer read FMinQuality write FMinQuality;
    property MaxQuality: Integer read FMaxQuality write FMaxQuality;
    property CurrentQuality: Integer read FCurrentQuality write FCurrentQuality;
    property TargetFrameRate: Integer read FTargetFrameRate write FTargetFrameRate;
    property TargetBandwidthKBps: Integer read FTargetBandwidthKBps write FTargetBandwidthKBps;
    property MaxQueueDepth: Integer read FMaxQueueDepth write FMaxQueueDepth;
    property Strategy: TQualityStrategy read FStrategy write FStrategy;
    property QualityAdjustInterval: Integer read FQualityAdjustInterval write FQualityAdjustInterval;
    property QualityStep: Integer read FQualityStep write FQualityStep;
    property Stats: TEncoderStats read GetStats;
  end;

implementation

const
  DEFAULT_MIN_QUALITY = 30;
  DEFAULT_MAX_QUALITY = 90;
  DEFAULT_QUALITY = 60;
  DEFAULT_TARGET_FPS = 15;
  DEFAULT_TARGET_BANDWIDTH = 1024;  // 1 MB/s
  DEFAULT_MAX_QUEUE = 5;
  DEFAULT_ADJUST_INTERVAL = 1000;   // 1 秒
  DEFAULT_QUALITY_STEP = 5;
  HISTORY_SIZE = 60;                // 保留最近 60 帧数据

{ TEncoderStats }

procedure TEncoderStats.Reset;
begin
  CurrentQuality := DEFAULT_QUALITY;
  AvgFrameSize := 0;
  AvgEncodeTime := 0;
  FrameRate := 0;
  QueueDepth := 0;
  KeyFrameRatio := 0;
  BandwidthKBps := 0;
  DroppedFrames := 0;
  TotalFrames := 0;
end;

{ TAdaptiveEncoder }

constructor TAdaptiveEncoder.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FFrameSizes := TList<Int64>.Create;
  FEncodeTimes := TList<Double>.Create;
  FFrameTimestamps := TList<Int64>.Create;
  
  FMinQuality := DEFAULT_MIN_QUALITY;
  FMaxQuality := DEFAULT_MAX_QUALITY;
  FCurrentQuality := DEFAULT_QUALITY;
  FTargetFrameRate := DEFAULT_TARGET_FPS;
  FTargetBandwidthKBps := DEFAULT_TARGET_BANDWIDTH;
  FMaxQueueDepth := DEFAULT_MAX_QUEUE;
  FStrategy := qsAdaptive;
  FQualityAdjustInterval := DEFAULT_ADJUST_INTERVAL;
  FQualityStep := DEFAULT_QUALITY_STEP;
  
  Reset;
end;

destructor TAdaptiveEncoder.Destroy;
begin
  FreeAndNil(FFrameTimestamps);
  FreeAndNil(FEncodeTimes);
  FreeAndNil(FFrameSizes);
  FreeAndNil(FLock);
  inherited;
end;

procedure TAdaptiveEncoder.Reset;
begin
  FLock.Enter;
  try
    FFrameSizes.Clear;
    FEncodeTimes.Clear;
    FFrameTimestamps.Clear;
    FKeyFrameCount := 0;
    FDeltaFrameCount := 0;
    FDroppedFrames := 0;
    FTotalBytesSent := 0;
    FStatsStartTime := GetTickCount64;
    FLastAdjustTime := FStatsStartTime;
    FCurrentQuality := DEFAULT_QUALITY;
  finally
    FLock.Leave;
  end;
end;

procedure TAdaptiveEncoder.TrimHistory;
begin
  while FFrameSizes.Count > HISTORY_SIZE do
    FFrameSizes.Delete(0);
  while FEncodeTimes.Count > HISTORY_SIZE do
    FEncodeTimes.Delete(0);
  while FFrameTimestamps.Count > HISTORY_SIZE do
    FFrameTimestamps.Delete(0);
end;

procedure TAdaptiveEncoder.RecordFrame(FrameSize: Int64; EncodeTimeMs: Double; IsKeyFrame: Boolean);
begin
  FLock.Enter;
  try
    FFrameSizes.Add(FrameSize);
    FEncodeTimes.Add(EncodeTimeMs);
    FFrameTimestamps.Add(GetTickCount64);
    FTotalBytesSent := FTotalBytesSent + FrameSize;
    
    if IsKeyFrame then
      Inc(FKeyFrameCount)
    else
      Inc(FDeltaFrameCount);
    
    TrimHistory;
  finally
    FLock.Leave;
  end;
end;

procedure TAdaptiveEncoder.RecordDroppedFrame;
begin
  FLock.Enter;
  try
    Inc(FDroppedFrames);
  finally
    FLock.Leave;
  end;
end;

procedure TAdaptiveEncoder.RecordQueueDepth(Depth: Integer);
begin
  // 用于延迟优先策略
  FLock.Enter;
  try
    // 如果队列太深，立即降低质量
    if (FStrategy = qsLatency) and (Depth > FMaxQueueDepth) then
    begin
      FCurrentQuality := FCurrentQuality - FQualityStep * 2;
      if FCurrentQuality < FMinQuality then
        FCurrentQuality := FMinQuality;
    end;
  finally
    FLock.Leave;
  end;
end;

function TAdaptiveEncoder.GetRecommendedQuality: Integer;
var
  Now: Int64;
  AvgSize: Int64;
  AvgTime: Double;
  ActualFPS: Double;
  ActualBandwidth: Double;
  I: Integer;
  ShouldDecrease, ShouldIncrease: Boolean;
  TotalSize: Int64;
  TotalTime: Double;
  ElapsedMs: Int64;
begin
  FLock.Enter;
  try
    Result := FCurrentQuality;
    
    if FStrategy = qsFixed then
      Exit;
    
    Now := GetTickCount64;
    
    // 检查是否到了调整时间
    if Now - FLastAdjustTime < FQualityAdjustInterval then
      Exit;
    
    FLastAdjustTime := Now;
    
    // 计算统计数据
    if FFrameSizes.Count < 5 then
      Exit;
    
    TotalSize := 0;
    for I := 0 to FFrameSizes.Count - 1 do
      TotalSize := TotalSize + FFrameSizes[I];
    AvgSize := TotalSize div FFrameSizes.Count;
    
    TotalTime := 0;
    for I := 0 to FEncodeTimes.Count - 1 do
      TotalTime := TotalTime + FEncodeTimes[I];
    AvgTime := TotalTime / FEncodeTimes.Count;
    
    // 计算实际帧率
    if FFrameTimestamps.Count >= 2 then
    begin
      ElapsedMs := FFrameTimestamps[FFrameTimestamps.Count - 1] - FFrameTimestamps[0];
      if ElapsedMs > 0 then
        ActualFPS := (FFrameTimestamps.Count - 1) * 1000 / ElapsedMs
      else
        ActualFPS := 0;
    end
    else
      ActualFPS := 0;
    
    // 计算实际带宽
    ActualBandwidth := AvgSize * ActualFPS / 1024;  // KB/s
    
    ShouldDecrease := False;
    ShouldIncrease := False;
    
    case FStrategy of
      qsAdaptive:
        begin
          // 根据编码时间调整：如果编码时间超过帧间隔，降低质量
          if AvgTime > (1000 / FTargetFrameRate) then
            ShouldDecrease := True
          else if AvgTime < (1000 / FTargetFrameRate) * 0.5 then
            ShouldIncrease := True;
        end;
      
      qsBandwidth:
        begin
          // 根据带宽调整
          if ActualBandwidth > FTargetBandwidthKBps then
            ShouldDecrease := True
          else if ActualBandwidth < FTargetBandwidthKBps * 0.7 then
            ShouldIncrease := True;
        end;
      
      qsLatency:
        begin
          // 根据丢帧率调整
          if FDroppedFrames > (FKeyFrameCount + FDeltaFrameCount) div 10 then
            ShouldDecrease := True
          else if FDroppedFrames = 0 then
            ShouldIncrease := True;
        end;
    end;
    
    // 应用调整
    if ShouldDecrease then
    begin
      FCurrentQuality := FCurrentQuality - FQualityStep;
      if FCurrentQuality < FMinQuality then
        FCurrentQuality := FMinQuality;
    end
    else if ShouldIncrease then
    begin
      FCurrentQuality := FCurrentQuality + FQualityStep;
      if FCurrentQuality > FMaxQuality then
        FCurrentQuality := FMaxQuality;
    end;
    
    Result := FCurrentQuality;
  finally
    FLock.Leave;
  end;
end;

procedure TAdaptiveEncoder.IncreaseQuality;
begin
  FLock.Enter;
  try
    FCurrentQuality := FCurrentQuality + FQualityStep;
    if FCurrentQuality > FMaxQuality then
      FCurrentQuality := FMaxQuality;
  finally
    FLock.Leave;
  end;
end;

procedure TAdaptiveEncoder.DecreaseQuality;
begin
  FLock.Enter;
  try
    FCurrentQuality := FCurrentQuality - FQualityStep;
    if FCurrentQuality < FMinQuality then
      FCurrentQuality := FMinQuality;
  finally
    FLock.Leave;
  end;
end;

function TAdaptiveEncoder.GetStats: TEncoderStats;
var
  I: Integer;
  TotalSize: Int64;
  TotalTime: Double;
  ElapsedMs: Int64;
begin
  FLock.Enter;
  try
    Result.CurrentQuality := FCurrentQuality;
    Result.DroppedFrames := FDroppedFrames;
    Result.TotalFrames := FKeyFrameCount + FDeltaFrameCount;
    Result.QueueDepth := 0;
    
    // 平均帧大小
    if FFrameSizes.Count > 0 then
    begin
      TotalSize := 0;
      for I := 0 to FFrameSizes.Count - 1 do
        TotalSize := TotalSize + FFrameSizes[I];
      Result.AvgFrameSize := TotalSize div FFrameSizes.Count;
    end
    else
      Result.AvgFrameSize := 0;
    
    // 平均编码时间
    if FEncodeTimes.Count > 0 then
    begin
      TotalTime := 0;
      for I := 0 to FEncodeTimes.Count - 1 do
        TotalTime := TotalTime + FEncodeTimes[I];
      Result.AvgEncodeTime := TotalTime / FEncodeTimes.Count;
    end
    else
      Result.AvgEncodeTime := 0;
    
    // 实际帧率
    if FFrameTimestamps.Count >= 2 then
    begin
      ElapsedMs := FFrameTimestamps[FFrameTimestamps.Count - 1] - FFrameTimestamps[0];
      if ElapsedMs > 0 then
        Result.FrameRate := (FFrameTimestamps.Count - 1) * 1000 / ElapsedMs
      else
        Result.FrameRate := 0;
    end
    else
      Result.FrameRate := 0;
    
    // 关键帧比例
    if Result.TotalFrames > 0 then
      Result.KeyFrameRatio := FKeyFrameCount / Result.TotalFrames
    else
      Result.KeyFrameRatio := 0;
    
    // 带宽
    ElapsedMs := GetTickCount64 - FStatsStartTime;
    if ElapsedMs > 0 then
      Result.BandwidthKBps := FTotalBytesSent / ElapsedMs * 1000 / 1024
    else
      Result.BandwidthKBps := 0;
  finally
    FLock.Leave;
  end;
end;

end.
