unit TestScreenShare;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.SyncObjs, System.Math,
  FMX.Graphics;

type
  [TestFixture]
  TTestScreenShareProtocol = class
  public
    [Test]
    procedure Test_PacketBuilder_BuildKeyFrame;
    
    [Test]
    procedure Test_PacketBuilder_BuildAudioPacket;

    [Test]
    procedure Test_PacketBuilder_BuildCursorPacket;
    
    [Test]
    procedure Test_PacketBuilder_BuildControlPacket;
    
    [Test]
    procedure Test_PacketBuilder_BuildHeartbeat;
    
    [Test]
    procedure Test_PacketParser_ParseKeyFrame;
    
    [Test]
    procedure Test_PacketParser_ParseMultiplePackets;
    
    [Test]
    procedure Test_PacketParser_HandleIncompleteData;
    
    [Test]
    procedure Test_PacketParser_ParseGarbage;
    
    [Test]
    procedure Test_PacketParser_ParseInvalidVersion;
    
    [Test]
    procedure Test_PacketParser_ParsePacketTooLarge;
    
    [Test]
    procedure Test_Packet_SerializeDeserialize;
  end;

  [TestFixture]
  TTestScreenCapture = class
  public
    [Test]
    procedure Test_CaptureFullScreen;
    
    [Test]
    procedure Test_GetMonitors;
    
    [Test]
    procedure Test_GetWindows;
    
    [Test]
    procedure Test_CaptureToJPEG;
    
    [Test]
    procedure Test_JPEGQuality;
  end;

  [TestFixture]
  TTestSyncthingRelay = class
  public
    [Test]
    procedure Test_ExtractIPPort_TCP;
    
    [Test]
    procedure Test_ExtractIPPort_IPv6;
    
    [Test]
    procedure Test_ExtractIPPort_Relay;
    
    [Test]
    procedure Test_DirectConnection_Create;
  end;

  [TestFixture]
  TTestSyncScreenShare = class
  private
    FLogMessages: TStringList;
    FStateChanges: TList;
    FFrameCount: Integer;
    procedure HandleLog(Sender: TObject; const Msg: string);
    procedure HandleState(Sender: TObject; Connected: Boolean);
    procedure HandleFrame(Sender: TObject; ABitmap: TBitmap);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CreateBroadcaster;
    
    [Test]
    procedure Test_CreateViewer;
    
    [Test]
    procedure Test_BroadcasterProperties;
    
    [Test]
    procedure Test_ViewerProperties;
  end;

  // Note: TTestScreenShareServer tests depend on uScreenShareServer which has
  // FMX/VCL compatibility issues with TThread.Queue in console test apps.
  // These tests are moved to separate GUI test project.
  
  [TestFixture]
  TTestViewerPermissions = class
  public
    [Test]
    procedure Test_DefaultPermissions;
    
    [Test]
    procedure Test_ClientCreate_HasDefaultPermissions;
    
    [Test]
    procedure Test_ClientHasPermission;
    
    [Test]
    procedure Test_ClientGrantPermission;
    
    [Test]
    procedure Test_ClientRevokePermission;
    
    [Test]
    procedure Test_PermissionConstants;
  end;

implementation

uses
  uScreenShareProtocol, uSyncthingRelay, uSyncScreenShare, uScreenShareServer, uScreenCapture;

{ TTestScreenShareProtocol }

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildKeyFrame;
var
  Builder: TPacketBuilder;
  JpegData, Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    SetLength(JpegData, 100);
    FillChar(JpegData[0], 100, $FF);
    
    Packet := Builder.BuildKeyFrame(JpegData);
    
    Assert.IsTrue(Length(Packet) > 100, 'Packet should include header + data');
    // Magic check (Big Endian)
    Assert.AreEqual(Byte($4F), Packet[0], 'Magic[0] should be 0x4F (O)');
    Assert.AreEqual(Byte($53), Packet[1], 'Magic[1] should be 0x53 (S)');
    Assert.AreEqual(Byte(Ord(ftKeyFrame)), Packet[3], 'FrameType should be KeyFrame');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildAudioPacket;
var
  Builder: TPacketBuilder;
  AudioData, Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    SetLength(AudioData, 1024);
    FillChar(AudioData[0], 1024, $AA);
    
    Packet := Builder.BuildAudioPacket(AudioData);
    
    Assert.IsTrue(Length(Packet) > 1024, 'Packet should include header + data');
    Assert.AreEqual(Byte(Ord(ftAudio)), Packet[3], 'FrameType should be Audio');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildCursorPacket;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  XNorm, YNorm: Single;
  Offset: Integer;
  DevLen, NickLen: Integer;
  DevID, Nick: string;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    Packet := Builder.BuildCursorPacket('dev-1', 'Alice', 0.25, 0.75);
    Parser.AddData(Packet);

    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse cursor packet');
    Assert.AreEqual(ftCursor, ParsedPacket.FrameType, 'FrameType should be Cursor');
    Assert.IsTrue(Length(ParsedPacket.Data) >= 6, 'Cursor packet data should have minimal length');

    // Parse payload (same format as uSyncScreenShare.ProcessPacket)
    var RawX: Word := NetworkToHost(PWord(@ParsedPacket.Data[0])^);
    XNorm := RawX / 65535.0;
    var RawY: Word := NetworkToHost(PWord(@ParsedPacket.Data[2])^);
    YNorm := RawY / 65535.0;

    Assert.AreEqual(0.25, XNorm, 0.01, 'XNorm should be close to 0.25');
    Assert.AreEqual(0.75, YNorm, 0.01, 'YNorm should be close to 0.75');

    Offset := 4;
    DevLen := ParsedPacket.Data[Offset];
    Inc(Offset);
    DevID := TEncoding.UTF8.GetString(Copy(ParsedPacket.Data, Offset, DevLen));
    Inc(Offset, DevLen);

    NickLen := ParsedPacket.Data[Offset];
    Inc(Offset);
    Nick := TEncoding.UTF8.GetString(Copy(ParsedPacket.Data, Offset, NickLen));

    Assert.AreEqual('dev-1', DevID, 'DeviceID should match');
    Assert.AreEqual('Alice', Nick, 'Nickname should match');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildControlPacket;
var
  Builder: TPacketBuilder;
  Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildControlPacket(ccRequestKeyFrame, 0);
    
    Assert.IsTrue(Length(Packet) > 0, 'Packet should not be empty');
    Assert.AreEqual(Byte(Ord(ftControl)), Packet[3], 'FrameType should be Control');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketBuilder_BuildHeartbeat;
var
  Builder: TPacketBuilder;
  Packet: TBytes;
begin
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildHeartbeat;
    
    Assert.IsTrue(Length(Packet) >= 20, 'Heartbeat should have minimal header');
    Assert.AreEqual(Byte(Ord(ftHeartbeat)), Packet[3], 'FrameType should be Heartbeat');
  finally
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseKeyFrame;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  JpegData, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(JpegData, 50);
    FillChar(JpegData[0], 50, $AB);
    
    Packet := Builder.BuildKeyFrame(JpegData);
    Parser.AddData(Packet);
    
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse packet');
    Assert.AreEqual(ftKeyFrame, ParsedPacket.FrameType, 'FrameType should be KeyFrame');
    Assert.AreEqual(50, Integer(ParsedPacket.DataSize), 'DataSize should be 50');
    Assert.AreEqual(Byte($AB), ParsedPacket.Data[0], 'Data content should match');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseMultiplePackets;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data1, Data2, Packet1, Packet2: TBytes;
  ParsedPacket: TScreenSharePacket;
  Count: Integer;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(Data1, 30);
    SetLength(Data2, 40);
    FillChar(Data1[0], 30, $11);
    FillChar(Data2[0], 40, $22);
    
    Packet1 := Builder.BuildKeyFrame(Data1);
    Packet2 := Builder.BuildAudioPacket(Data2);
    
    // 一次性添加两个包的数据
    Parser.AddData(Packet1);
    Parser.AddData(Packet2);
    
    Count := 0;
    while Parser.TryParsePacket(ParsedPacket) do
      Inc(Count);
    
    Assert.AreEqual(2, Count, 'Should parse 2 packets');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseGarbage;
var
  Parser: TPacketParser;
  Garbage, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Builder: TPacketBuilder;
begin
  Parser := TPacketParser.Create;
  Builder := TPacketBuilder.Create;
  try
    SetLength(Garbage, 10);
    FillChar(Garbage[0], 10, $FF); // Invalid magic
    
    Parser.AddData(Garbage);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse garbage');
    
    // Add valid packet after garbage
    SetLength(Packet, 10);
    Packet := Builder.BuildHeartbeat;
    Parser.AddData(Packet);
    
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should recover and parse valid packet');
    Assert.AreEqual(ftHeartbeat, ParsedPacket.FrameType, 'Should match valid packet');
  finally
    Builder.Free;
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParseInvalidVersion;
var
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Builder: TPacketBuilder;
begin
  Parser := TPacketParser.Create;
  Builder := TPacketBuilder.Create;
  try
    Packet := Builder.BuildHeartbeat;
    Packet[2] := 99; // Invalid version
    
    Parser.AddData(Packet);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse invalid version');
  finally
    Builder.Free;
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_ParsePacketTooLarge;
var
  Parser: TPacketParser;
  Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
  Header: array[0..19] of Byte;
begin
  Parser := TPacketParser.Create;
  try
    // Manually construct header with huge size
    Header[0] := $4F; Header[1] := $53; // Magic
    Header[2] := 1; // Version
    Header[3] := Ord(ftKeyFrame);
    // DataSize = MAX_PACKET_SIZE + 1 (Big Endian)
    // MAX_PACKET_SIZE = 1MB (1048576) = 0x100000
    // 0x100001 = 00 10 00 01
    Header[16] := $00;
    Header[17] := $10;
    Header[18] := $00;
    Header[19] := $01;
    
    SetLength(Packet, 20);
    Move(Header[0], Packet[0], 20);
    
    Parser.AddData(Packet);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should reject oversized packet');
  finally
    Parser.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_PacketParser_HandleIncompleteData;
var
  Builder: TPacketBuilder;
  Parser: TPacketParser;
  Data, Packet: TBytes;
  ParsedPacket: TScreenSharePacket;
begin
  Builder := TPacketBuilder.Create;
  Parser := TPacketParser.Create;
  try
    SetLength(Data, 100);
    Packet := Builder.BuildKeyFrame(Data);
    
    // 只添加一半数据
    var HalfPacket: TBytes;
    SetLength(HalfPacket, Length(Packet) div 2);
    Move(Packet[0], HalfPacket[0], Length(HalfPacket));
    
    Parser.AddData(HalfPacket);
    Assert.IsFalse(Parser.TryParsePacket(ParsedPacket), 'Should not parse incomplete data');
    
    // 添加剩余数据
    var RestPacket: TBytes;
    SetLength(RestPacket, Length(Packet) - Length(HalfPacket));
    Move(Packet[Length(HalfPacket)], RestPacket[0], Length(RestPacket));
    
    Parser.AddData(RestPacket);
    Assert.IsTrue(Parser.TryParsePacket(ParsedPacket), 'Should parse after complete data');
  finally
    Parser.Free;
    Builder.Free;
  end;
end;

procedure TTestScreenShareProtocol.Test_Packet_SerializeDeserialize;
var
  Original, Parsed: TScreenSharePacket;
  Serialized: TBytes;
begin
  Original.FrameType := ftKeyFrame;
  Original.Timestamp := 12345678;
  Original.SequenceNum := 99;
  SetLength(Original.Data, 64);
  FillChar(Original.Data[0], 64, $CD);
  Original.DataSize := 64;
  
  Serialized := Original.Serialize;
  
  Assert.IsTrue(TScreenSharePacket.Deserialize(Serialized, Parsed), 'Should deserialize');
  Assert.AreEqual(Original.FrameType, Parsed.FrameType, 'FrameType should match');
  Assert.AreEqual(Original.Timestamp, Parsed.Timestamp, 'Timestamp should match');
  Assert.AreEqual(Original.SequenceNum, Parsed.SequenceNum, 'SequenceNum should match');
  Assert.AreEqual(Original.DataSize, Parsed.DataSize, 'DataSize should match');
end;

{ TTestScreenCapture }

procedure TTestScreenCapture.Test_CaptureFullScreen;
var
  Capture: TScreenCapture;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Assert.AreEqual(cstFullScreen, Capture.SourceType, 'SourceType should be FullScreen');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_GetMonitors;
var
  Capture: TScreenCapture;
  Monitors: TArray<TMonitorInfo>;
begin
  Capture := TScreenCapture.Create;
  try
    Monitors := Capture.GetMonitors;
    Assert.IsTrue(Length(Monitors) >= 1, 'Should have at least 1 monitor');
    Assert.IsTrue(Monitors[0].Bounds.Width > 0, 'Monitor width should be > 0');
    Assert.IsTrue(Monitors[0].Bounds.Height > 0, 'Monitor height should be > 0');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_GetWindows;
var
  Capture: TScreenCapture;
  Windows: TArray<TWindowInfo>;
begin
  Capture := TScreenCapture.Create;
  try
    Windows := Capture.GetWindows;
    // 可能没有可捕获的窗口，但调用不应崩溃
    Assert.Pass('GetWindows completed without error');
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_CaptureToJPEG;
var
  Capture: TScreenCapture;
  Stream: TMemoryStream;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    Capture.JPEGQuality := 50;
    
    Stream := Capture.CaptureToJPEG;
    try
      Assert.IsNotNull(Stream, 'Stream should not be nil');
      Assert.IsTrue(Stream.Size > 0, 'Stream should have data');
      
      // 检查 JPEG 魔数
      Stream.Position := 0;
      var Magic: Word;
      Stream.ReadBuffer(Magic, 2);
      Assert.AreEqual(Word($D8FF), Magic, 'Should be valid JPEG (FFD8)');
    finally
      Stream.Free;
    end;
  finally
    Capture.Free;
  end;
end;

procedure TTestScreenCapture.Test_JPEGQuality;
var
  Capture: TScreenCapture;
  StreamLow, StreamHigh: TMemoryStream;
begin
  Capture := TScreenCapture.Create;
  try
    Capture.SetCaptureFullScreen;
    
    // 低质量
    Capture.JPEGQuality := 20;
    StreamLow := Capture.CaptureToJPEG;
    
    // 高质量
    Capture.JPEGQuality := 90;
    StreamHigh := Capture.CaptureToJPEG;
    
    try
      Assert.IsTrue(StreamHigh.Size > StreamLow.Size, 
        'High quality should produce larger file');
    finally
      StreamLow.Free;
      StreamHigh.Free;
    end;
  finally
    Capture.Free;
  end;
end;

{ TTestSyncthingRelay }

procedure TTestSyncthingRelay.Test_ExtractIPPort_TCP;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsTrue(Locator.ExtractIPPort('tcp://192.168.1.100:22000', IP, Port),
      'Should extract TCP address');
    Assert.AreEqual('192.168.1.100', IP, 'IP should match');
    Assert.AreEqual(Word(22000), Port, 'Port should match');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ExtractIPPort_IPv6;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsTrue(Locator.ExtractIPPort('tcp://[::1]:22000', IP, Port),
      'Should extract IPv6 address');
    Assert.AreEqual('::1', IP, 'IP should match');
    Assert.AreEqual(Word(22000), Port, 'Port should match');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_ExtractIPPort_Relay;
var
  Locator: TSyncthingDeviceLocator;
  IP: string;
  Port: Word;
begin
  Locator := TSyncthingDeviceLocator.Create(nil);
  try
    Assert.IsFalse(Locator.ExtractIPPort('relay://relay.syncthing.net:443', IP, Port),
      'Should not extract Relay address (not supported for direct connection)');
  finally
    Locator.Free;
  end;
end;

procedure TTestSyncthingRelay.Test_DirectConnection_Create;
var
  Conn: TDirectConnection;
begin
  Conn := TDirectConnection.Create;
  try
    Assert.IsFalse(Conn.Connected, 'Should not be connected initially');
    Assert.AreEqual('', Conn.RemoteIP, 'RemoteIP should be empty');
    Assert.AreEqual(Word(0), Conn.RemotePort, 'RemotePort should be 0');
  finally
    Conn.Free;
  end;
end;

{ TTestSyncScreenShare }

procedure TTestSyncScreenShare.Setup;
begin
  FLogMessages := TStringList.Create;
  FStateChanges := TList.Create;
  FFrameCount := 0;
end;

procedure TTestSyncScreenShare.TearDown;
begin
  FreeAndNil(FStateChanges);
  FreeAndNil(FLogMessages);
end;

procedure TTestSyncScreenShare.HandleLog(Sender: TObject; const Msg: string);
begin
  FLogMessages.Add(Msg);
end;

procedure TTestSyncScreenShare.HandleState(Sender: TObject; Connected: Boolean);
begin
  FStateChanges.Add(Pointer(NativeInt(Ord(Connected))));
end;

procedure TTestSyncScreenShare.HandleFrame(Sender: TObject; ABitmap: TBitmap);
begin
  Inc(FFrameCount);
end;

procedure TTestSyncScreenShare.Test_CreateBroadcaster;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    Assert.AreEqual(ssmBroadcaster, Share.Mode, 'Mode should be Broadcaster');
    Assert.IsFalse(Share.Running, 'Should not be running initially');
    Assert.IsFalse(Share.Connected, 'Should not be connected initially');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_CreateViewer;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmViewer);
  try
    Assert.AreEqual(ssmViewer, Share.Mode, 'Mode should be Viewer');
    Assert.IsFalse(Share.Running, 'Should not be running initially');
    Assert.IsFalse(Share.Connected, 'Should not be connected initially');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_BroadcasterProperties;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmBroadcaster);
  try
    // 测试默认值
    Assert.AreEqual(15, Share.FrameRate, 'Default FrameRate should be 15');
    Assert.AreEqual(60, Share.JPEGQuality, 'Default JPEGQuality should be 60');
    Assert.IsFalse(Share.AudioEnabled, 'AudioEnabled should be false by default');
    
    // 测试设置
    Share.FrameRate := 30;
    Share.JPEGQuality := 80;
    Share.AudioEnabled := True;
    
    Assert.AreEqual(30, Share.FrameRate, 'FrameRate should be 30');
    Assert.AreEqual(80, Share.JPEGQuality, 'JPEGQuality should be 80');
    Assert.IsTrue(Share.AudioEnabled, 'AudioEnabled should be true');
  finally
    Share.Free;
  end;
end;

procedure TTestSyncScreenShare.Test_ViewerProperties;
var
  Share: TSyncScreenShare;
begin
  Share := TSyncScreenShare.Create(nil, ssmViewer);
  try
    Share.OnLog := HandleLog;
    Share.OnState := HandleState;
    Share.OnFrame := HandleFrame;
    
    // 验证事件可以设置
    Assert.Pass('Events can be assigned');
  finally
    Share.Free;
  end;
end;

{ TTestViewerPermissions }

procedure TTestViewerPermissions.Test_DefaultPermissions;
begin
  // DEFAULT_VIEWER_PERMISSIONS should include View, CursorVisible, Audio
  Assert.IsTrue(vpView in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpView');
  Assert.IsTrue(vpCursorVisible in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpCursorVisible');
  Assert.IsTrue(vpAudio in DEFAULT_VIEWER_PERMISSIONS, 'Default should include vpAudio');
  Assert.IsFalse(vpRemoteControl in DEFAULT_VIEWER_PERMISSIONS, 'Default should NOT include vpRemoteControl');
end;

procedure TTestViewerPermissions.Test_ClientCreate_HasDefaultPermissions;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.AreEqual(DEFAULT_VIEWER_PERMISSIONS, Client.Permissions, 'New client should have default permissions');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientHasPermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsTrue(Client.HasPermission(vpView), 'Client should have vpView');
    Assert.IsTrue(Client.HasPermission(vpCursorVisible), 'Client should have vpCursorVisible');
    Assert.IsTrue(Client.HasPermission(vpAudio), 'Client should have vpAudio');
    Assert.IsFalse(Client.HasPermission(vpRemoteControl), 'Client should NOT have vpRemoteControl');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientGrantPermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsFalse(Client.HasPermission(vpRemoteControl), 'Initially should NOT have vpRemoteControl');
    
    Client.GrantPermission(vpRemoteControl);
    
    Assert.IsTrue(Client.HasPermission(vpRemoteControl), 'After grant should have vpRemoteControl');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_ClientRevokePermission;
var
  Client: TScreenShareClient;
begin
  Client := TScreenShareClient.Create;
  try
    Assert.IsTrue(Client.HasPermission(vpAudio), 'Initially should have vpAudio');
    
    Client.RevokePermission(vpAudio);
    
    Assert.IsFalse(Client.HasPermission(vpAudio), 'After revoke should NOT have vpAudio');
  finally
    Client.Free;
  end;
end;

procedure TTestViewerPermissions.Test_PermissionConstants;
begin
  // Test FULL_VIEWER_PERMISSIONS
  Assert.IsTrue(vpView in FULL_VIEWER_PERMISSIONS, 'Full should include vpView');
  Assert.IsTrue(vpCursorVisible in FULL_VIEWER_PERMISSIONS, 'Full should include vpCursorVisible');
  Assert.IsTrue(vpRemoteControl in FULL_VIEWER_PERMISSIONS, 'Full should include vpRemoteControl');
  Assert.IsTrue(vpAudio in FULL_VIEWER_PERMISSIONS, 'Full should include vpAudio');
  
  // Test MINIMAL_VIEWER_PERMISSIONS
  Assert.IsTrue(vpView in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should include vpView');
  Assert.IsFalse(vpCursorVisible in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpCursorVisible');
  Assert.IsFalse(vpRemoteControl in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpRemoteControl');
  Assert.IsFalse(vpAudio in MINIMAL_VIEWER_PERMISSIONS, 'Minimal should NOT include vpAudio');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScreenShareProtocol);
  TDUnitX.RegisterTestFixture(TTestScreenCapture);
  TDUnitX.RegisterTestFixture(TTestSyncthingRelay);
  TDUnitX.RegisterTestFixture(TTestSyncScreenShare);
  TDUnitX.RegisterTestFixture(TTestViewerPermissions);

end.
