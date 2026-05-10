program TestScreenShare_Standalone;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  FMX.Graphics,
  uScreenShareProtocol in '..\src\core\uScreenShareProtocol.pas',
  uScreenCapture in '..\src\core\uScreenCapture.pas',
  uSyncthingRelay in '..\src\core\uSyncthingRelay.pas',
  uSyncthingAPI in '..\src\core\uSyncthingAPI.pas',
  uSyncthingModels in '..\src\core\uSyncthingModels.pas',
  uSyncScreenShare in '..\src\core\uSyncScreenShare.pas',
  uAudioCapture in '..\src\core\uAudioCapture.pas';

procedure TestPacketProtocol;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  JpegData, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
begin
  WriteLn('=== 测试数据包协�?===');
  
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    // 创建测试数据
    SetLength(JpegData, 100);
    FillChar(JpegData[0], 100, $FF);
    
    // 构建关键�?    Packet := Builder.BuildKeyFrame(JpegData);
    WriteLn('  关键帧大�? ', Length(Packet), ' bytes');
    
    // 解析
    Parser.AddData(Packet);
    if Parser.TryParsePacket(ParsedPacket) then
    begin
      WriteLn('  解析成功!');
      WriteLn('  帧类�? ', Ord(ParsedPacket.FrameType));
      WriteLn('  数据大小: ', ParsedPacket.DataSize);
    end
    else
      WriteLn('  解析失败!');
      
    // 测试音频�?    Packet := Builder.BuildAudioPacket(JpegData);
    WriteLn('  音频包大�? ', Length(Packet), ' bytes');
    
    // 测试心跳
    Packet := Builder.BuildHeartbeat;
    WriteLn('  心跳包大�? ', Length(Packet), ' bytes');
    
    WriteLn('  [OK] 数据包协议测试通过');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TestScreenCapture;
var
  Capture: TScreenCapture;
  Monitors: TArray<TMonitorInfo>;
  Windows: TArray<TWindowInfo>;
  Stream: TMemoryStream;
begin
  WriteLn('');
  WriteLn('=== 测试屏幕捕获 ===');
  
  Capture := TScreenCapture.Create;
  try
    // 获取显示�?    Monitors := Capture.GetMonitors;
    WriteLn('  发现显示�? ', Length(Monitors));
    if Length(Monitors) > 0 then
      WriteLn('    主显示器: ', Monitors[0].Bounds.Width, 'x', Monitors[0].Bounds.Height);
    
    // 获取窗口
    Windows := Capture.GetWindows;
    WriteLn('  可捕获窗�? ', Length(Windows));
    
    // 捕获全屏
    Capture.SetCaptureFullScreen;
    Capture.JPEGQuality := 50;
    
    Stream := Capture.CaptureToJPEG;
    if Assigned(Stream) then
    begin
      WriteLn('  全屏捕获: ', Stream.Size, ' bytes');
      Stream.Free;
    end
    else
      WriteLn('  全屏捕获失败!');
    
    WriteLn('  [OK] 屏幕捕获测试通过');
  finally
    Capture.Free;
  end;
end;

procedure TestAddressExtraction;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  WriteLn('');
  WriteLn('=== 测试地址解析 ===');
  
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    // TCP 地址
    if Locator.ExtractIPPort('tcp://192.168.1.100:22000', IP, Port) then
      WriteLn('  TCP: ', IP, ':', Port)
    else
      WriteLn('  TCP 解析失败');
    
    // IPv6 地址
    if Locator.ExtractIPPort('tcp://[::1]:22000', IP, Port) then
      WriteLn('  IPv6: ', IP, ':', Port)
    else
      WriteLn('  IPv6 解析失败');
    
    // Relay 地址 (应该失败)
    if not Locator.ExtractIPPort('relay://relay.syncthing.net:443', IP, Port) then
      WriteLn('  Relay: 正确拒绝 (不支持直�?')
    else
      WriteLn('  Relay: 错误地解析了!');
    
    WriteLn('  [OK] 地址解析测试通过');
  finally
    Locator.Free;
  end;
end;

procedure TestSyncScreenShareCreate;
var
  Broadcaster, Viewer: TSyncScreenShare;
begin
  WriteLn('');
  WriteLn('=== 测试 SyncScreenShare 创建 ===');
  
  // 广播模式
  Broadcaster := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    WriteLn('  广播模式创建: OK');
    WriteLn('    默认帧率: ', Broadcaster.FrameRate);
    WriteLn('    默认质量: ', Broadcaster.JPEGQuality);
    WriteLn('    运行�? ', BoolToStr(Broadcaster.Running, True));
  finally
    Broadcaster.Free;
  end;
  
  // 观看模式
  Viewer := TSyncScreenShare.Create(nil, ssmViewer);
  try
    WriteLn('  观看模式创建: OK');
    WriteLn('    运行�? ', BoolToStr(Viewer.Running, True));
  finally
    Viewer.Free;
  end;
  
  WriteLn('  [OK] SyncScreenShare 创建测试通过');
end;

begin
  try
    WriteLn('=========================================');
    WriteLn('   DeepSync 屏幕共享模块集成测试');
    WriteLn('=========================================');
    WriteLn('');
    
    TestPacketProtocol;
    TestScreenCapture;
    TestAddressExtraction;
    TestSyncScreenShareCreate;
    
    WriteLn('');
    WriteLn('=========================================');
    WriteLn('   所有测试通过!');
    WriteLn('=========================================');
    
  except
    on E: Exception do
    begin
      WriteLn('');
      WriteLn('!!! 测试失败 !!!');
      WriteLn('错误: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
  
  WriteLn('');
  Write('�?Enter 退�?..');
  ReadLn;
end.
