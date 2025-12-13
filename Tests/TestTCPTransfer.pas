unit TestTCPTransfer;

{*******************************************************************************
  OmniSync - TCP Transfer Unit Tests
  
  测试 TCP 分块传输协议：
  - 协议定义 (uTransferProtocol)
  - 分块传输 (uTCPTransfer)
  - 连接管理 (uConnectionManager)
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  uTransferProtocol, uTCPTransfer, uConnectionManager;

type
  [TestFixture]
  TTestTransferProtocol = class
  public
    [Test]
    procedure Test_CRC32_EmptyData;
    
    [Test]
    procedure Test_CRC32_SimpleData;
    
    [Test]
    procedure Test_CRC32_Consistency;
    
    [Test]
    procedure Test_GenerateTransferID;
    
    [Test]
    procedure Test_TransferIDConversion;
    
    [Test]
    procedure Test_IsCompressibleFile_Text;
    
    [Test]
    procedure Test_IsCompressibleFile_Image;
    
    [Test]
    procedure Test_IsCompressibleFile_Archive;
    
    [Test]
    procedure Test_TransferStateToString;
    
    [Test]
    procedure Test_PacketTypeToString;
  end;

  [TestFixture]
  TTestTransferTask = class
  public
    [Test]
    procedure Test_CreateTask;
    
    [Test]
    procedure Test_TaskDefaults;
    
    [Test]
    procedure Test_TaskProperties;
  end;

  [TestFixture]
  TTestConnectionManager = class
  private
    FManager: TConnectionManager;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CreateManager;
    
    [Test]
    procedure Test_RegisterDevice;
    
    [Test]
    procedure Test_GetDevice_NotFound;
    
    [Test]
    procedure Test_UpdateDeviceAddress;
    
    [Test]
    procedure Test_RemoveDevice;
    
    [Test]
    procedure Test_GetAllDevices;
    
    [Test]
    procedure Test_ConnectionTypeToString;
    
    [Test]
    procedure Test_IsPrivateIP;
  end;

  [TestFixture]
  TTestChunking = class
  public
    [Test]
    procedure Test_ChunkSize_Default;
    
    [Test]
    procedure Test_ChunkCount_SmallFile;
    
    [Test]
    procedure Test_ChunkCount_ExactChunk;
    
    [Test]
    procedure Test_ChunkCount_LargeFile;
    
    [Test]
    procedure Test_PacketHeader_Size;
    
    [Test]
    procedure Test_FileChunkHeader_Size;
  end;

implementation

{ TTestTransferProtocol }

procedure TTestTransferProtocol.Test_CRC32_EmptyData;
var
  Data: TBytes;
begin
  SetLength(Data, 0);
  Assert.AreEqual(UInt32(0), CalcCRC32(Data), 'Empty data CRC should be 0');
end;

procedure TTestTransferProtocol.Test_CRC32_SimpleData;
var
  Data: TBytes;
  CRC: UInt32;
begin
  Data := TEncoding.UTF8.GetBytes('Hello, World!');
  CRC := CalcCRC32(Data);
  Assert.IsTrue(CRC <> 0, 'CRC should not be 0 for non-empty data');
end;

procedure TTestTransferProtocol.Test_CRC32_Consistency;
var
  Data: TBytes;
  CRC1, CRC2: UInt32;
begin
  Data := TEncoding.UTF8.GetBytes('Test data for CRC consistency');
  CRC1 := CalcCRC32(Data);
  CRC2 := CalcCRC32(Data);
  Assert.AreEqual(CRC1, CRC2, 'Same data should produce same CRC');
end;

procedure TTestTransferProtocol.Test_GenerateTransferID;
var
  ID1, ID2: TGUID;
begin
  ID1 := GenerateTransferID;
  ID2 := GenerateTransferID;
  Assert.AreNotEqual(GUIDToString(ID1), GUIDToString(ID2), 
    'Generated IDs should be unique');
end;

procedure TTestTransferProtocol.Test_TransferIDConversion;
var
  Original: TGUID;
  Bytes: TBytes;
  Converted: TGUID;
begin
  Original := GenerateTransferID;
  Bytes := GUIDToTransferID(Original);
  Assert.AreEqual(Integer(16), Integer(Length(Bytes)), 'Transfer ID should be 16 bytes');
  
  Converted := TransferIDToGUID(Bytes);
  Assert.AreEqual(GUIDToString(Original), GUIDToString(Converted), 
    'Conversion should be reversible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Text;
begin
  Assert.IsTrue(IsCompressibleFile('test.txt'), '.txt should be compressible');
  Assert.IsTrue(IsCompressibleFile('log.log'), '.log should be compressible');
  Assert.IsTrue(IsCompressibleFile('data.json'), '.json should be compressible');
  Assert.IsTrue(IsCompressibleFile('code.pas'), '.pas should be compressible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Image;
begin
  Assert.IsFalse(IsCompressibleFile('photo.jpg'), '.jpg should not be compressible');
  Assert.IsFalse(IsCompressibleFile('image.png'), '.png should not be compressible');
  Assert.IsFalse(IsCompressibleFile('picture.gif'), '.gif should not be compressible');
end;

procedure TTestTransferProtocol.Test_IsCompressibleFile_Archive;
begin
  Assert.IsFalse(IsCompressibleFile('archive.zip'), '.zip should not be compressible');
  Assert.IsFalse(IsCompressibleFile('backup.rar'), '.rar should not be compressible');
  Assert.IsFalse(IsCompressibleFile('package.7z'), '.7z should not be compressible');
end;

procedure TTestTransferProtocol.Test_TransferStateToString;
begin
  Assert.AreEqual('Idle', TransferStateToString(tsIdle));
  Assert.AreEqual('Connecting', TransferStateToString(tsConnecting));
  Assert.AreEqual('Transferring', TransferStateToString(tsTransferring));
  Assert.AreEqual('Completed', TransferStateToString(tsCompleted));
  Assert.AreEqual('Error', TransferStateToString(tsError));
end;

procedure TTestTransferProtocol.Test_PacketTypeToString;
begin
  Assert.AreEqual('Handshake', PacketTypeToString(tptHandshake));
  Assert.AreEqual('FileHeader', PacketTypeToString(tptFileHeader));
  Assert.AreEqual('FileChunk', PacketTypeToString(tptFileChunk));
  Assert.AreEqual('FileComplete', PacketTypeToString(tptFileComplete));
  Assert.AreEqual('Error', PacketTypeToString(tptError));
end;

{ TTestTransferTask }

procedure TTestTransferTask.Test_CreateTask;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Assert.IsNotNull(Task, 'Task should be created');
    Assert.IsNotNull(Task.Lock, 'Task lock should be created');
  finally
    Task.Free;
  end;
end;

procedure TTestTransferTask.Test_TaskDefaults;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Assert.AreEqual(UInt32(DEFAULT_CHUNK_SIZE), Task.ChunkSize, 
      'Default chunk size should be 64KB');
    Assert.AreEqual(Ord(tsIdle), Ord(Task.State), 
      'Default state should be Idle');
    Assert.AreEqual(Int64(0), Task.BytesTransferred, 
      'Initial bytes transferred should be 0');
  finally
    Task.Free;
  end;
end;

procedure TTestTransferTask.Test_TaskProperties;
var
  Task: TTransferTask;
begin
  Task := TTransferTask.Create;
  try
    Task.FileName := 'test.txt';
    Task.FileSize := 1024000;
    Task.UseCompression := True;
    
    Assert.AreEqual('test.txt', Task.FileName);
    Assert.AreEqual(Int64(1024000), Task.FileSize);
    Assert.IsTrue(Task.UseCompression);
  finally
    Task.Free;
  end;
end;

{ TTestConnectionManager }

procedure TTestConnectionManager.Setup;
begin
  FManager := TConnectionManager.Create;
end;

procedure TTestConnectionManager.TearDown;
begin
  FreeAndNil(FManager);
end;

procedure TTestConnectionManager.Test_CreateManager;
begin
  Assert.IsNotNull(FManager, 'Manager should be created');
  Assert.AreEqual(CONNECT_TIMEOUT_MS, FManager.TCPTimeout, 
    'Default TCP timeout should match');
end;

procedure TTestConnectionManager.Test_RegisterDevice;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'test-device-001';
  Device.DeviceName := 'Test Device';
  Device.IPAddress := '192.168.1.100';
  Device.TCPPort := 8080;
  Device.LastSeen := Now;
  
  FManager.RegisterDevice(Device);
  
  Retrieved := FManager.GetDevice('test-device-001');
  Assert.AreEqual('test-device-001', Retrieved.DeviceID);
  Assert.AreEqual('Test Device', Retrieved.DeviceName);
  Assert.AreEqual('192.168.1.100', Retrieved.IPAddress);
  Assert.AreEqual(Word(8080), Retrieved.TCPPort);
end;

procedure TTestConnectionManager.Test_GetDevice_NotFound;
var
  Device: TDeviceInfo;
begin
  Device := FManager.GetDevice('non-existent-device');
  Assert.AreEqual('', Device.DeviceID, 'Non-existent device should return empty');
end;

procedure TTestConnectionManager.Test_UpdateDeviceAddress;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'update-test';
  Device.DeviceName := 'Update Test';
  Device.IPAddress := '10.0.0.1';
  Device.TCPPort := 9000;
  FManager.RegisterDevice(Device);
  
  FManager.UpdateDeviceAddress('update-test', '10.0.0.2', 9001);
  
  Retrieved := FManager.GetDevice('update-test');
  Assert.AreEqual('10.0.0.2', Retrieved.IPAddress, 'IP should be updated');
  Assert.AreEqual(Word(9001), Retrieved.TCPPort, 'Port should be updated');
end;

procedure TTestConnectionManager.Test_RemoveDevice;
var
  Device: TDeviceInfo;
  Retrieved: TDeviceInfo;
begin
  Device.DeviceID := 'remove-test';
  Device.DeviceName := 'Remove Test';
  FManager.RegisterDevice(Device);
  
  FManager.RemoveDevice('remove-test');
  
  Retrieved := FManager.GetDevice('remove-test');
  Assert.AreEqual('', Retrieved.DeviceID, 'Removed device should not be found');
end;

procedure TTestConnectionManager.Test_GetAllDevices;
var
  Device1, Device2: TDeviceInfo;
  AllDevices: TArray<TDeviceInfo>;
begin
  Device1.DeviceID := 'device-1';
  Device1.DeviceName := 'Device One';
  Device2.DeviceID := 'device-2';
  Device2.DeviceName := 'Device Two';
  
  FManager.RegisterDevice(Device1);
  FManager.RegisterDevice(Device2);
  
  AllDevices := FManager.GetAllDevices;
  Assert.AreEqual(Integer(2), Integer(Length(AllDevices)), 'Should have 2 devices');
end;

procedure TTestConnectionManager.Test_ConnectionTypeToString;
begin
  Assert.AreEqual('None', uConnectionManager.ConnectionTypeToString(ctNone));
  Assert.AreEqual('TCP Direct', uConnectionManager.ConnectionTypeToString(ctTCPDirect));
  Assert.AreEqual('WebRTC', uConnectionManager.ConnectionTypeToString(ctWebRTC));
  Assert.AreEqual('Syncthing', uConnectionManager.ConnectionTypeToString(ctSyncthing));
end;

procedure TTestConnectionManager.Test_IsPrivateIP;
begin
  Assert.IsTrue(IsPrivateIP('10.0.0.1'), '10.x.x.x is private');
  Assert.IsTrue(IsPrivateIP('10.255.255.255'), '10.x.x.x is private');
  Assert.IsTrue(IsPrivateIP('172.16.0.1'), '172.16.x.x is private');
  Assert.IsTrue(IsPrivateIP('172.31.255.255'), '172.31.x.x is private');
  Assert.IsTrue(IsPrivateIP('192.168.0.1'), '192.168.x.x is private');
  Assert.IsTrue(IsPrivateIP('192.168.255.255'), '192.168.x.x is private');
  Assert.IsTrue(IsPrivateIP('127.0.0.1'), 'Localhost is private');
  
  Assert.IsFalse(IsPrivateIP('8.8.8.8'), 'Google DNS is not private');
  Assert.IsFalse(IsPrivateIP('172.32.0.1'), '172.32.x.x is not private');
end;

{ TTestChunking }

procedure TTestChunking.Test_ChunkSize_Default;
begin
  Assert.AreEqual(64 * 1024, DEFAULT_CHUNK_SIZE, 'Default chunk size should be 64KB');
end;

procedure TTestChunking.Test_ChunkCount_SmallFile;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := 1000;  // 1KB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1), ChunkCount, 'Small file should need 1 chunk');
end;

procedure TTestChunking.Test_ChunkCount_ExactChunk;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := DEFAULT_CHUNK_SIZE;  // Exactly 64KB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1), ChunkCount, 'Exact chunk size should need 1 chunk');
end;

procedure TTestChunking.Test_ChunkCount_LargeFile;
var
  FileSize: Int64;
  ChunkCount: UInt32;
begin
  FileSize := 100 * 1024 * 1024;  // 100MB
  ChunkCount := (FileSize + DEFAULT_CHUNK_SIZE - 1) div DEFAULT_CHUNK_SIZE;
  Assert.AreEqual(UInt32(1600), ChunkCount, '100MB should need 1600 chunks');
end;

procedure TTestChunking.Test_PacketHeader_Size;
begin
  Assert.AreEqual(16, SizeOf(TTransferPacketHeader), 
    'Packet header should be 16 bytes');
end;

procedure TTestChunking.Test_FileChunkHeader_Size;
begin
  Assert.AreEqual(40, SizeOf(TFileChunkHeader), 
    'File chunk header should be 40 bytes');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestTransferProtocol);
  TDUnitX.RegisterTestFixture(TTestTransferTask);
  TDUnitX.RegisterTestFixture(TTestConnectionManager);
  TDUnitX.RegisterTestFixture(TTestChunking);

end.
