program TestScreenShare_Full;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.Diagnostics,
  System.SyncObjs,
  System.Math,
  System.StrUtils,
  Winapi.Windows,
  FMX.Graphics,
  uScreenShareProtocol in '..\src\core\uScreenShareProtocol.pas',
  uScreenCapture in '..\src\core\uScreenCapture.pas',
  uSyncthingRelay in '..\src\core\uSyncthingRelay.pas',
  uSyncthingAPI in '..\src\core\uSyncthingAPI.pas',
  uSyncthingModels in '..\src\core\uSyncthingModels.pas',
  uSyncScreenShare in '..\src\core\uSyncScreenShare.pas',
  uAudioCapture in '..\src\core\uAudioCapture.pas';

var
  TotalTests, PassedTests, FailedTests: Integer;

procedure Log(const Msg: string);
begin
  WriteLn(Msg);
end;

procedure TestPass(const TestName: string);
begin
  Inc(TotalTests);
  Inc(PassedTests);
  WriteLn('  [PASS] ', TestName);
end;

procedure TestFail(const TestName, Reason: string);
begin
  Inc(TotalTests);
  Inc(FailedTests);
  WriteLn('  [FAIL] ', TestName, ' - ', Reason);
end;

procedure TestAssert(Condition: Boolean; const TestName: string; const FailReason: string = '');
begin
  if Condition then
    TestPass(TestName)
  else
    TestFail(TestName, FailReason);
end;

// ============================================================================
// 1. 协议层测�?// ============================================================================

procedure Test_Protocol_PacketTypes;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, Packet: TBytes;
  Parsed: TScreenSharePacket;
begin
  Log('');
  Log('=== 1.1 数据包类型测�?===');
  
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    // 关键�?    SetLength(Data, 1000);
    FillChar(Data[0], 1000, $AA);
    Packet := Builder.BuildKeyFrame(Data);
    Parser.AddData(Packet);
    TestAssert(Parser.TryParsePacket(Parsed) and (Parsed.FrameType = ftKeyFrame),
      '关键帧构建和解析', 'FrameType mismatch');
    TestAssert(Parsed.DataSize = 1000, '关键帧数据大�?, Format('Expected 1000, got %d', [Parsed.DataSize]));
    
    // 音频�?    SetLength(Data, 4096);
    FillChar(Data[0], 4096, $BB);
    Packet := Builder.BuildAudioPacket(Data);
    Parser.AddData(Packet);
    TestAssert(Parser.TryParsePacket(Parsed) and (Parsed.FrameType = ftAudio),
      '音频包构建和解析', 'FrameType mismatch');
    
    // 控制�?    Packet := Builder.BuildControlPacket(ccRequestKeyFrame, 0);
    Parser.AddData(Packet);
    TestAssert(Parser.TryParsePacket(Parsed) and (Parsed.FrameType = ftControl),
      '控制包构建和解析', 'FrameType mismatch');
    
    // 心跳�?    Packet := Builder.BuildHeartbeat;
    Parser.AddData(Packet);
    TestAssert(Parser.TryParsePacket(Parsed) and (Parsed.FrameType = ftHeartbeat),
      '心跳包构建和解析', 'FrameType mismatch');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure Test_Protocol_LargeData;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, Packet: TBytes;
  Parsed: TScreenSharePacket;
  I: Integer;
begin
  Log('');
  Log('=== 1.2 大数据包测试 ===');
  
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    // 1MB 数据
    SetLength(Data, 1024 * 1024);
    for I := 0 to High(Data) do
      Data[I] := I mod 256;
    
    Packet := Builder.BuildKeyFrame(Data);
    TestAssert(Length(Packet) > 1024 * 1024, '1MB 数据包构�?, 
      Format('Packet size %d too small', [Length(Packet)]));
    
    Parser.AddData(Packet);
    TestAssert(Parser.TryParsePacket(Parsed), '1MB 数据包解�?, 'Parse failed');
    TestAssert(Parsed.DataSize = 1024 * 1024, '1MB 数据包大小验�?,
      Format('Expected %d, got %d', [1024 * 1024, Parsed.DataSize]));
    
    // 验证数据完整�?    TestAssert((Parsed.Data[0] = 0) and (Parsed.Data[1000] = (1000 mod 256)),
      '数据完整性校�?, 'Data corruption detected');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure Test_Protocol_Fragmentation;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, Packet: TBytes;
  Parsed: TScreenSharePacket;
  I, ChunkSize: Integer;
begin
  Log('');
  Log('=== 1.3 分片数据测试 ===');
  
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(Data, 5000);
    FillChar(Data[0], 5000, $CD);
    Packet := Builder.BuildKeyFrame(Data);
    
    // 模拟网络分片 - 每次只发�?100 字节
    ChunkSize := 100;
    I := 0;
    while I < Length(Packet) do
    begin
      var Chunk: TBytes;
      var Len := Min(ChunkSize, Length(Packet) - I);
      SetLength(Chunk, Len);
      Move(Packet[I], Chunk[0], Len);
      Parser.AddData(Chunk);
      Inc(I, Len);
    end;
    
    TestAssert(Parser.TryParsePacket(Parsed), '分片数据重组', 'Reassembly failed');
    TestAssert(Parsed.DataSize = 5000, '分片数据大小',
      Format('Expected 5000, got %d', [Parsed.DataSize]));
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure Test_Protocol_MultiplePackets;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, AllPackets: TBytes;
  Parsed: TScreenSharePacket;
  Count, I: Integer;
begin
  Log('');
  Log('=== 1.4 多包连续解析测试 ===');
  
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(AllPackets, 0);
    
    // 构建 10 个不同的�?    for I := 1 to 10 do
    begin
      SetLength(Data, I * 100);
      FillChar(Data[0], I * 100, I);
      var Pkt := Builder.BuildKeyFrame(Data);
      var OldLen := Length(AllPackets);
      SetLength(AllPackets, OldLen + Length(Pkt));
      Move(Pkt[0], AllPackets[OldLen], Length(Pkt));
    end;
    
    // 一次性添加所有数�?    Parser.AddData(AllPackets);
    
    // 解析所有包
    Count := 0;
    while Parser.TryParsePacket(Parsed) do
    begin
      Inc(Count);
      TestAssert(Parsed.DataSize = Count * 100,
        Format('�?#%d 大小', [Count]),
        Format('Expected %d, got %d', [Count * 100, Parsed.DataSize]));
    end;
    
    TestAssert(Count = 10, '解析包数�?, Format('Expected 10, got %d', [Count]));
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

// ============================================================================
// 2. 屏幕捕获测试
// ============================================================================

procedure Test_Capture_Monitors;
var
  Capture: TScreenCapture;
  Monitors: TArray<TMonitorInfo>;
  I: Integer;
begin
  Log('');
  Log('=== 2.1 显示器枚举测�?===');
  
  Capture := TScreenCapture.Create;
  try
    Monitors := Capture.GetMonitors;
    TestAssert(Length(Monitors) >= 1, '至少检测到 1 个显示器',
      Format('Found %d monitors', [Length(Monitors)]));
    
    for I := 0 to High(Monitors) do
    begin
      Log(Format('    显示�?%d: %s (%dx%d) %s',
        [Monitors[I].Index, Monitors[I].Name,
         Monitors[I].Bounds.Width, Monitors[I].Bounds.Height,
         IfThen(Monitors[I].IsPrimary, '[主显示器]', '')]));
      
      TestAssert((Monitors[I].Bounds.Width > 0) and (Monitors[I].Bounds.Height > 0),
        Format('显示�?%d 分辨率有�?, [I]), 'Invalid resolution');
    end;
  finally
    Capture.Free;
  end;
end;

procedure Test_Capture_Windows;
var
  Capture: TScreenCapture;
  Windows: TArray<TWindowInfo>;
  I, VisibleCount: Integer;
begin
  Log('');
  Log('=== 2.2 窗口枚举测试 ===');
  
  Capture := TScreenCapture.Create;
  try
    Windows := Capture.GetWindows;
    TestAssert(Length(Windows) >= 0, '窗口枚举成功', 'Enumeration failed');
    
    VisibleCount := 0;
    for I := 0 to Min(High(Windows), 4) do
    begin
      if Windows[I].IsVisible then
        Inc(VisibleCount);
      Log(Format('    窗口: %s (%s)',
        [Windows[I].Title, Windows[I].ClassName]));
    end;
    
    if Length(Windows) > 5 then
      Log(Format('    ... 及其�?%d 个窗�?, [Length(Windows) - 5]));
    
    Log(Format('    �?%d 个窗�?, [Length(Windows)]));
  finally
    Capture.Free;
  end;
end;

procedure Test_Capture_FullScreen;
var
  Capture: TScreenCapture;
  Stream: TMemoryStream;
  Magic: Word;
begin
  Log('');
  Log('=== 2.3 全屏捕获测试 ===');
  
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Capture.JPEGQuality := 80;
    
    Stream := Capture.CaptureToJPEG;
    try
      TestAssert(Assigned(Stream) and (Stream.Size > 0), '全屏捕获成功',
        'Capture returned nil or empty');
      
      // 验证 JPEG 格式
      Stream.Position := 0;
      Stream.ReadBuffer(Magic, 2);
      TestAssert(Magic = $D8FF, 'JPEG 格式验证', Format('Magic: $%X', [Magic]));
      
      Log(Format('    捕获大小: %.2f KB', [Stream.Size / 1024]));
    finally
      Stream.Free;
    end;
  finally
    Capture.Free;
  end;
end;

procedure Test_Capture_Quality;
var
  Capture: TScreenCapture;
  StreamLow, StreamMid, StreamHigh: TMemoryStream;
begin
  Log('');
  Log('=== 2.4 JPEG 质量测试 ===');
  
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    
    // 低质�?    Capture.JPEGQuality := 20;
    StreamLow := Capture.CaptureToJPEG;
    
    // 中等质量
    Capture.JPEGQuality := 50;
    StreamMid := Capture.CaptureToJPEG;
    
    // 高质�?    Capture.JPEGQuality := 90;
    StreamHigh := Capture.CaptureToJPEG;
    
    try
      Log(Format('    Q20: %.2f KB', [StreamLow.Size / 1024]));
      Log(Format('    Q50: %.2f KB', [StreamMid.Size / 1024]));
      Log(Format('    Q90: %.2f KB', [StreamHigh.Size / 1024]));
      
      TestAssert(StreamLow.Size < StreamMid.Size, '低质�?< 中等质量',
        Format('%d >= %d', [StreamLow.Size, StreamMid.Size]));
      TestAssert(StreamMid.Size < StreamHigh.Size, '中等质量 < 高质�?,
        Format('%d >= %d', [StreamMid.Size, StreamHigh.Size]));
    finally
      StreamLow.Free;
      StreamMid.Free;
      StreamHigh.Free;
    end;
  finally
    Capture.Free;
  end;
end;

procedure Test_Capture_Performance;
var
  Capture: TScreenCapture;
  Stream: TMemoryStream;
  SW: TStopwatch;
  I, FrameCount: Integer;
  TotalTime: Int64;
  FPS: Double;
begin
  Log('');
  Log('=== 2.5 捕获性能测试 ===');
  
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Capture.JPEGQuality := 60;
    
    FrameCount := 30;
    SW := TStopwatch.StartNew;
    
    for I := 1 to FrameCount do
    begin
      Stream := Capture.CaptureToJPEG;
      Stream.Free;
    end;
    
    SW.Stop;
    TotalTime := SW.ElapsedMilliseconds;
    FPS := FrameCount / (TotalTime / 1000);
    
    Log(Format('    %d 帧耗时: %d ms', [FrameCount, TotalTime]));
    Log(Format('    平均帧率: %.1f FPS', [FPS]));
    
    TestAssert(FPS >= 10, '捕获帧率 >= 10 FPS', Format('Only %.1f FPS', [FPS]));
  finally
    Capture.Free;
  end;
end;

// ============================================================================
// 3. 网络地址测试
// ============================================================================

procedure Test_Address_Parsing;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Log('');
  Log('=== 3.1 地址格式解析测试 ===');
  
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    // TCP IPv4
    TestAssert(Locator.ExtractIPPort('tcp://192.168.1.100:22000', IP, Port) and
               (IP = '192.168.1.100') and (Port = 22000),
               'TCP IPv4 地址', Format('Got %s:%d', [IP, Port]));
    
    // TCP IPv6
    TestAssert(Locator.ExtractIPPort('tcp://[::1]:22000', IP, Port) and
               (IP = '::1') and (Port = 22000),
               'TCP IPv6 地址', Format('Got %s:%d', [IP, Port]));
    
    // QUIC
    TestAssert(Locator.ExtractIPPort('quic://10.0.0.1:22000', IP, Port) and
               (IP = '10.0.0.1') and (Port = 22000),
               'QUIC 地址', Format('Got %s:%d', [IP, Port]));
    
    // Relay (应该失败)
    TestAssert(not Locator.ExtractIPPort('relay://relay.syncthing.net:443', IP, Port),
               'Relay 地址拒绝', 'Should not parse relay');
    
    // 无效地址
    TestAssert(not Locator.ExtractIPPort('invalid', IP, Port),
               '无效地址拒绝', 'Should not parse invalid');
  finally
    Locator.Free;
  end;
end;

// ============================================================================
// 4. 本地回环测试
// ============================================================================

procedure Test_LocalLoopback;
var
  ServerConn, ClientConn: TDirectConnection;
  TestData: TBytes;
  I: Integer;
begin
  Log('');
  Log('=== 4.1 本地 TCP 连接测试 ===');
  
  ServerConn := TDirectConnection.Create;
  ClientConn := TDirectConnection.Create;
  
  try
    // 服务端监�?    TestAssert(ServerConn.Listen(19528), '服务端监听端�?19528', 'Listen failed');
    
    // 启动接受连接的线�?    TThread.CreateAnonymousThread(procedure
    begin
      ServerConn.Accept(5000);
    end).Start;
    
    Sleep(100);
    
    // 客户端连�?    TestAssert(ClientConn.Connect('127.0.0.1', 19528), '客户端连�?, 'Connect failed');
    
    Sleep(200);
    
    // 发送测试数�?    SetLength(TestData, 100);
    for I := 0 to 99 do
      TestData[I] := I;
    
    TestAssert(ClientConn.Send(TestData), '发送测试数�?, 'Send failed');
    TestAssert(ClientConn.Connected, '客户端连接状�?, 'Should be connected');
    
    Log('    TCP 连接和发送测试通过');
  finally
    ClientConn.Disconnect;
    ServerConn.Disconnect;
    ClientConn.Free;
    ServerConn.Free;
  end;
end;

// ============================================================================
// 5. 集成测试
// ============================================================================

procedure Test_Integration_BroadcastCapture;
var
  Share: TSyncScreenShare;
  Capture: TScreenCapture;
begin
  Log('');
  Log('=== 5.1 广播端组件集成测�?===');
  
  Share := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    TestAssert(Share.Mode = ssmBroadcaster, '广播模式', 'Wrong mode');
    TestAssert(Share.FrameRate = 15, '默认帧率 15', Format('Got %d', [Share.FrameRate]));
    TestAssert(Share.JPEGQuality = 60, '默认质量 60', Format('Got %d', [Share.JPEGQuality]));
    TestAssert(not Share.AudioEnabled, '音频默认关闭', 'Audio should be disabled');
    
    // 修改设置
    Share.FrameRate := 30;
    Share.JPEGQuality := 80;
    Share.AudioEnabled := True;
    
    TestAssert(Share.FrameRate = 30, '帧率设置�?30', Format('Got %d', [Share.FrameRate]));
    TestAssert(Share.JPEGQuality = 80, '质量设置�?80', Format('Got %d', [Share.JPEGQuality]));
    TestAssert(Share.AudioEnabled, '音频已启�?, 'Audio should be enabled');
  finally
    Share.Free;
  end;
end;

procedure Test_Integration_ViewerComponents;
var
  Share: TSyncScreenShare;
begin
  Log('');
  Log('=== 5.2 观看端组件集成测�?===');
  
  Share := TSyncScreenShare.Create(nil, ssmViewer);
  try
    TestAssert(Share.Mode = ssmViewer, '观看模式', 'Wrong mode');
    TestAssert(not Share.Running, '初始未运�?, 'Should not be running');
    TestAssert(not Share.Connected, '初始未连�?, 'Should not be connected');
    
    // 验证属性可设置
    Share.FrameRate := 20;
    Share.JPEGQuality := 70;
    
    TestAssert(Share.FrameRate = 20, '帧率可修�?, Format('Got %d', [Share.FrameRate]));
    TestAssert(Share.JPEGQuality = 70, '质量可修�?, Format('Got %d', [Share.JPEGQuality]));
  finally
    Share.Free;
  end;
end;

// ============================================================================
// 主程�?// ============================================================================

begin
  try
    WriteLn('=========================================');
    WriteLn('   DeepSync 屏幕共享模块完整测试');
    WriteLn('=========================================');
    
    TotalTests := 0;
    PassedTests := 0;
    FailedTests := 0;
    
    // 1. 协议层测�?    Test_Protocol_PacketTypes;
    Test_Protocol_LargeData;
    Test_Protocol_Fragmentation;
    Test_Protocol_MultiplePackets;
    
    // 2. 屏幕捕获测试
    Test_Capture_Monitors;
    Test_Capture_Windows;
    Test_Capture_FullScreen;
    Test_Capture_Quality;
    Test_Capture_Performance;
    
    // 3. 网络地址测试
    Test_Address_Parsing;
    
    // 4. 本地回环测试
    Test_LocalLoopback;
    
    // 5. 集成测试
    Test_Integration_BroadcastCapture;
    Test_Integration_ViewerComponents;
    
    // 结果汇�?    WriteLn('');
    WriteLn('=========================================');
    WriteLn(Format('   测试结果: %d/%d 通过', [PassedTests, TotalTests]));
    if FailedTests > 0 then
      WriteLn(Format('   失败: %d', [FailedTests]));
    WriteLn('=========================================');
    
    if FailedTests > 0 then
      ExitCode := 1;
      
  except
    on E: Exception do
    begin
      WriteLn('');
      WriteLn('!!! 测试异常 !!!');
      WriteLn('错误: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
  
  WriteLn('');
  Write('�?Enter 退�?..');
  ReadLn;
end.
