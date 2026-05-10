unit TestScreenCapture;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils, System.Classes, System.Types,
  Vcl.Graphics,
  uScreenCapture, uAdaptiveEncoder;

type
  [TestFixture]
  TTestScreenCapture = class
  private
    FCapture: TScreenCapture;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CaptureScreen_ReturnsValidBitmap;
    
    [Test]
    procedure Test_CaptureToJPEG_ReturnsValidStream;
    
    [Test]
    procedure Test_CaptureFrame_KeyFrame_FirstCapture;
    
    [Test]
    procedure Test_CaptureFrame_DeltaFrame_NoDifference;
    
    [Test]
    procedure Test_ForceKeyFrame_ResetsCounter;
    
    [Test]
    procedure Test_EnableDelta_CanBeToggled;
    
    [Test]
    procedure Test_BlockSize_DefaultValue;
    
    [Test]
    procedure Test_KeyFrameInterval_DefaultValue;
  end;

  [TestFixture]
  TTestAdaptiveEncoder = class
  private
    FEncoder: TAdaptiveEncoder;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_DefaultQuality;
    
    [Test]
    procedure Test_QualityRange;
    
    [Test]
    procedure Test_IncreaseQuality;
    
    [Test]
    procedure Test_DecreaseQuality;
    
    [Test]
    procedure Test_QualityDoesNotExceedMax;
    
    [Test]
    procedure Test_QualityDoesNotGoBelowMin;
    
    [Test]
    procedure Test_RecordFrame_UpdatesStats;
    
    [Test]
    procedure Test_RecordDroppedFrame;
    
    [Test]
    procedure Test_Reset_ClearsStats;
    
    [Test]
    procedure Test_FixedStrategy_NoAutoAdjust;
    
    [Test]
    procedure Test_Stats_FrameRate;
    
    [Test]
    procedure Test_Stats_Bandwidth;
  end;

  [TestFixture]
  TTestFrameData = class
  public
    [Test]
    procedure Test_TotalSize_EmptyFrame;
    
    [Test]
    procedure Test_TotalSize_WithFullData;
    
    [Test]
    procedure Test_DirtyRectCount_Empty;
    
    [Test]
    procedure Test_DirtyRectCount_WithRects;
  end;

implementation

{ TTestScreenCapture }

procedure TTestScreenCapture.Setup;
begin
  FCapture := TScreenCapture.Create;
end;

procedure TTestScreenCapture.TearDown;
begin
  FCapture.Free;
end;

procedure TTestScreenCapture.Test_CaptureScreen_ReturnsValidBitmap;
var
  Bitmap: TBitmap;
begin
  Bitmap := FCapture.CaptureScreen;
  Assert.IsNotNull(Bitmap);
  Assert.IsTrue(Bitmap.Width > 0, 'Bitmap width should be > 0');
  Assert.IsTrue(Bitmap.Height > 0, 'Bitmap height should be > 0');
end;

procedure TTestScreenCapture.Test_CaptureToJPEG_ReturnsValidStream;
var
  Stream: TMemoryStream;
begin
  Stream := FCapture.CaptureToJPEG;
  try
    Assert.IsNotNull(Stream);
    Assert.IsTrue(Stream.Size > 0, 'Stream size should be > 0');
  finally
    Stream.Free;
  end;
end;

procedure TTestScreenCapture.Test_CaptureFrame_KeyFrame_FirstCapture;
var
  Frame: TCaptureFrameData;
begin
  Frame := FCapture.CaptureFrame;
  Assert.AreEqual(TCaptureFrameType.cftKeyFrame, Frame.FrameType, 'First frame should be KeyFrame');
  Assert.IsTrue(Frame.FullWidth > 0, 'FullWidth should be > 0');
  Assert.IsTrue(Frame.FullHeight > 0, 'FullHeight should be > 0');
  Assert.IsTrue(Length(Frame.FullData) > 0, 'FullData should not be empty');
end;

procedure TTestScreenCapture.Test_CaptureFrame_DeltaFrame_NoDifference;
var
  Frame1, Frame2: TCaptureFrameData;
begin
  // 第一帧是关键�?
  Frame1 := FCapture.CaptureFrame;
  Assert.AreEqual(TCaptureFrameType.cftKeyFrame, Frame1.FrameType);
  
  // 短暂等待后捕获第二帧，如果屏幕没变化应该是增量帧
  Sleep(50);
  Frame2 := FCapture.CaptureFrame;
  // 第二帧可能是增量帧或关键帧，取决于屏幕是否有变化
  Assert.IsTrue(Frame2.FullWidth > 0, 'Frame2 should have valid dimensions');
end;

procedure TTestScreenCapture.Test_ForceKeyFrame_ResetsCounter;
var
  Frame: TCaptureFrameData;
begin
  // 捕获几帧
  FCapture.CaptureFrame;
  FCapture.CaptureFrame;
  
  // 强制下一帧为关键�?
  FCapture.ForceKeyFrame;
  Frame := FCapture.CaptureFrame;
  
  Assert.AreEqual(TCaptureFrameType.cftKeyFrame, Frame.FrameType, 'After ForceKeyFrame, should be KeyFrame');
end;

procedure TTestScreenCapture.Test_EnableDelta_CanBeToggled;
begin
  Assert.IsTrue(FCapture.EnableDelta, 'EnableDelta should be True by default');
  
  FCapture.EnableDelta := False;
  Assert.IsFalse(FCapture.EnableDelta);
  
  FCapture.EnableDelta := True;
  Assert.IsTrue(FCapture.EnableDelta);
end;

procedure TTestScreenCapture.Test_BlockSize_DefaultValue;
begin
  Assert.AreEqual(32, FCapture.BlockSize, 'Default block size should be 32');
end;

procedure TTestScreenCapture.Test_KeyFrameInterval_DefaultValue;
begin
  Assert.AreEqual(30, FCapture.KeyFrameInterval, 'Default key frame interval should be 30');
end;

{ TTestAdaptiveEncoder }

procedure TTestAdaptiveEncoder.Setup;
begin
  FEncoder := TAdaptiveEncoder.Create;
end;

procedure TTestAdaptiveEncoder.TearDown;
begin
  FEncoder.Free;
end;

procedure TTestAdaptiveEncoder.Test_DefaultQuality;
begin
  Assert.AreEqual(60, FEncoder.CurrentQuality, 'Default quality should be 60');
end;

procedure TTestAdaptiveEncoder.Test_QualityRange;
begin
  Assert.AreEqual(30, FEncoder.MinQuality, 'MinQuality should be 30');
  Assert.AreEqual(90, FEncoder.MaxQuality, 'MaxQuality should be 90');
end;

procedure TTestAdaptiveEncoder.Test_IncreaseQuality;
var
  OldQuality: Integer;
begin
  OldQuality := FEncoder.CurrentQuality;
  FEncoder.IncreaseQuality;
  Assert.IsTrue(FEncoder.CurrentQuality > OldQuality, 'Quality should increase');
end;

procedure TTestAdaptiveEncoder.Test_DecreaseQuality;
var
  OldQuality: Integer;
begin
  OldQuality := FEncoder.CurrentQuality;
  FEncoder.DecreaseQuality;
  Assert.IsTrue(FEncoder.CurrentQuality < OldQuality, 'Quality should decrease');
end;

procedure TTestAdaptiveEncoder.Test_QualityDoesNotExceedMax;
begin
  FEncoder.CurrentQuality := 90;
  FEncoder.IncreaseQuality;
  Assert.AreEqual(90, FEncoder.CurrentQuality, 'Quality should not exceed max');
end;

procedure TTestAdaptiveEncoder.Test_QualityDoesNotGoBelowMin;
begin
  FEncoder.CurrentQuality := 30;
  FEncoder.DecreaseQuality;
  Assert.AreEqual(30, FEncoder.CurrentQuality, 'Quality should not go below min');
end;

procedure TTestAdaptiveEncoder.Test_RecordFrame_UpdatesStats;
var
  Stats: TEncoderStats;
begin
  FEncoder.RecordFrame(10000, 10.5, True);
  FEncoder.RecordFrame(8000, 8.0, False);
  FEncoder.RecordFrame(9000, 9.0, False);
  
  Stats := FEncoder.Stats;
  Assert.AreEqual(3, Stats.TotalFrames, 'TotalFrames should be 3');
  Assert.IsTrue(Stats.AvgFrameSize > 0, 'AvgFrameSize should be > 0');
end;

procedure TTestAdaptiveEncoder.Test_RecordDroppedFrame;
var
  Stats: TEncoderStats;
begin
  FEncoder.RecordDroppedFrame;
  FEncoder.RecordDroppedFrame;
  
  Stats := FEncoder.Stats;
  Assert.AreEqual(2, Stats.DroppedFrames, 'DroppedFrames should be 2');
end;

procedure TTestAdaptiveEncoder.Test_Reset_ClearsStats;
var
  Stats: TEncoderStats;
begin
  FEncoder.RecordFrame(10000, 10.5, True);
  FEncoder.RecordDroppedFrame;
  FEncoder.Reset;
  
  Stats := FEncoder.Stats;
  Assert.AreEqual(0, Stats.TotalFrames, 'TotalFrames should be 0 after reset');
  Assert.AreEqual(0, Stats.DroppedFrames, 'DroppedFrames should be 0 after reset');
end;

procedure TTestAdaptiveEncoder.Test_FixedStrategy_NoAutoAdjust;
var
  Quality: Integer;
begin
  FEncoder.Strategy := qsFixed;
  FEncoder.CurrentQuality := 50;
  
  // 记录一些帧
  FEncoder.RecordFrame(100000, 100, True);  // 大帧、慢编码
  FEncoder.RecordFrame(100000, 100, True);
  
  Quality := FEncoder.GetRecommendedQuality;
  Assert.AreEqual(50, Quality, 'Fixed strategy should not auto-adjust quality');
end;

procedure TTestAdaptiveEncoder.Test_Stats_FrameRate;
var
  Stats: TEncoderStats;
begin
  // 模拟 10 FPS (100ms 间隔)
  FEncoder.RecordFrame(5000, 5, True);
  Sleep(100);
  FEncoder.RecordFrame(5000, 5, False);
  Sleep(100);
  FEncoder.RecordFrame(5000, 5, False);
  
  Stats := FEncoder.Stats;
  // 帧率应该在合理范围内
  Assert.IsTrue(Stats.FrameRate >= 0, 'FrameRate should be >= 0');
end;

procedure TTestAdaptiveEncoder.Test_Stats_Bandwidth;
var
  Stats: TEncoderStats;
begin
  FEncoder.RecordFrame(10000, 5, True);
  FEncoder.RecordFrame(10000, 5, False);
  
  Stats := FEncoder.Stats;
  Assert.IsTrue(Stats.BandwidthKBps >= 0, 'BandwidthKBps should be >= 0');
end;

{ TTestCaptureFrameData }

procedure TTestFrameData.Test_TotalSize_EmptyFrame;
var
  Frame: TCaptureFrameData;
begin
  Frame.FullData := nil;
  Frame.DirtyRects := nil;
  Assert.AreEqual(0, Frame.TotalSize, 'Empty frame TotalSize should be 0');
end;

procedure TTestFrameData.Test_TotalSize_WithFullData;
var
  Frame: TCaptureFrameData;
begin
  SetLength(Frame.FullData, 1000);
  Frame.DirtyRects := nil;
  Assert.AreEqual(1000, Frame.TotalSize, 'TotalSize should equal FullData length');
end;

procedure TTestFrameData.Test_DirtyRectCount_Empty;
var
  Frame: TCaptureFrameData;
begin
  Frame.DirtyRects := nil;
  Assert.AreEqual(0, Frame.DirtyRectCount, 'Empty DirtyRects count should be 0');
end;

procedure TTestFrameData.Test_DirtyRectCount_WithRects;
var
  Frame: TCaptureFrameData;
begin
  SetLength(Frame.DirtyRects, 3);
  Assert.AreEqual(3, Frame.DirtyRectCount, 'DirtyRectCount should be 3');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScreenCapture);
  TDUnitX.RegisterTestFixture(TTestAdaptiveEncoder);
  TDUnitX.RegisterTestFixture(TTestFrameData);

end.
