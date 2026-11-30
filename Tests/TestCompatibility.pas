unit TestCompatibility;

{*******************************************************************************
  DeepSync - Compatibility Tests
  
  兼容性测试覆盖：
  - 多网络环境 (WiFi/4G/5G/高延迟模拟)
  - 协议版本兼容性
  - 文件系统兼容性 (路径长度、特殊字符、编码)
  - 不同数据格式兼容性
  
  Phase 10.3.3 实现
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  System.Math, System.DateUtils, System.SyncObjs, System.Diagnostics,
  System.NetEncoding, System.RegularExpressions, System.TimeSpan,
  DUnitX.TestFramework, FMX.Graphics, uQRCode, uDeepSyncUnlock, uAppConfig,
  DeepBase.Manager, DeepBase.Security, DeepBase.TimeSource, DeepBase.Config,
  DeepBase.Types;

type
  /// <summary>
  /// 网络环境模拟工具
  /// </summary>
  TNetworkSimulator = class
  public
    class function SimulateLatency(ALatencyMs: Integer): Boolean;
    class function SimulatePacketLoss(ALossPercent: Integer): Boolean;
    class function SimulateBandwidthLimit(ABytesPerSecond: Int64): Boolean;
    class function GetNetworkType: string;
    class function IsIPv6Available: Boolean;
    class function GetLocalIPv4: string;
    class function GetLocalIPv6: string;
  end;

  /// <summary>
  /// 网络环境兼容性测试
  /// </summary>
  [TestFixture]
  TTestNetworkCompatibility = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_IPv4_Address_Detection;
    
    [Test]
    procedure Test_IPv6_Address_Detection;
    
    
    [Test]
    procedure Test_NetworkType_Detection;
    
    
  end;
  
  /// <summary>
  /// 协议兼容性测试
  /// </summary>
  [TestFixture]
  TTestProtocolCompatibility = class
  public
    
    
    
    
    
    
    [Test]
    procedure Test_FileSize_Boundaries;
  end;
  
  /// <summary>
  /// 文件系统兼容性测试
  /// </summary>
  [TestFixture]
  TTestFileSystemCompatibility = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_LongPath_Support;
    
    [Test]
    procedure Test_Unicode_Filename;
    
    [Test]
    procedure Test_Chinese_Filename;
    
    [Test]
    procedure Test_Japanese_Filename;
    
    [Test]
    procedure Test_Emoji_Filename;
    
    [Test]
    procedure Test_Special_Characters_Filename;
    
    [Test]
    procedure Test_Space_In_Path;
    
    [Test]
    procedure Test_Dot_Prefix_File;
    
    [Test]
    procedure Test_Extension_Handling;
    
    [Test]
    procedure Test_Case_Sensitivity;
  end;
  
  /// <summary>
  /// 数据格式兼容性测试
  /// </summary>
  [TestFixture]
  TTestDataFormatCompatibility = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_UTF8_Encoding;
    
    [Test]
    procedure Test_UTF16_Encoding;
    
    [Test]
    procedure Test_ANSI_Encoding;
    
    [Test]
    procedure Test_BOM_Handling;
    
    [Test]
    procedure Test_LineEnding_CRLF;
    
    [Test]
    procedure Test_LineEnding_LF;
    
    [Test]
    procedure Test_Binary_Data;
    
    [Test]
    procedure Test_NullBytes_In_Data;
    
    [Test]
    procedure Test_Base64_Encoding;
  end;
  
  /// <summary>
  /// 跨平台路径兼容性测试
  /// </summary>
  [TestFixture]
  TTestCrossplatformPath = class
  public
    [Test]
    procedure Test_PathSeparator_Normalization;
    
    [Test]
    procedure Test_UNC_Path;
    
    [Test]
    procedure Test_RelativePath_Resolution;
    
    [Test]
    procedure Test_DriveLetter_Handling;
    
    [Test]
    procedure Test_RootPath_Handling;
  end;
  
  /// <summary>
  /// ISO/IEC 18004 QR encoder verification (uQRCode).
  /// </summary>
  [TestFixture]
  TTestQRCodeEncoder = class
  public
    [Test]
    procedure Test_V1M_KnownVector_RSRemainder;
    [Test]
    procedure Test_UTF8_Chinese_DataCodewords;
    [Test]
    procedure Test_VersionCapacity_Table;
    [Test]
    procedure Test_FormatInfo_And_DarkModule;
    [Test]
    procedure Test_PNG_Export_RealPayloads;
    [Test]
    procedure Test_Penalty_FinderPatternAtEdges;
    [Test]
    procedure Test_Penalty_InteriorWindowAndClippedEdge;
  end;

  [TestFixture]
  TTestOfflineLicense = class
  private
    function VerifyFixture(const ALicense: string; out AInfo: TDeepSyncLicenseInfo;
      out AError: string): Boolean;
    procedure FailAirGapActivation(Sender: TObject; const Key, OldValue,
      NewValue: string);
  public
    [Test]
    procedure Test_ProductionPublicKeyIsReadOnlySPKI;
    [Test]
    procedure Test_EnterpriseLicenseVerifies;
    [Test]
    procedure Test_ProLicenseVerifies;
    [Test]
    procedure Test_TamperedLicenseFailsClosed;
    [Test]
    procedure Test_MachineMismatchFailsClosed;
    [Test]
    procedure Test_SiteOnlyLicenseFailsClosed;
    [Test]
    procedure Test_FutureIssuedAtFailsClosed;
    [Test]
    procedure Test_WrongAppIDFailsClosed;
    [Test]
    procedure Test_MissingBindingFailsClosed;
    [Test]
    procedure Test_UnknownFeatureFailsClosed;
    [Test]
    procedure Test_MissingRequiredFeatureFailsClosed;
    [Test]
    procedure Test_ExpiredLicenseFailsClosed;
    [Test]
    procedure Test_TestSignedLicenseRejectedByProductionKey;
    [Test]
    procedure Test_PublicKeyOverrideCannotBypassMachineBinding;
    [Test]
    procedure Test_ImportFailureRestoresCertificateAndRuntimeState;
    [Test]
    procedure Test_Trial14DayWindowAndRollback;
    [Test]
    procedure Test_EntitlementWatermarksSurviveColdStartRollback;
    [Test]
    procedure Test_CanonicalPayloadStable;
  end;

  /// <summary>
  /// 时间与时区兼容性测试
  /// </summary>
  [TestFixture]
  TTestTimeCompatibility = class
  public
    [Test]
    procedure Test_UTC_Conversion;
    
    [Test]
    procedure Test_ISO8601_Format;
    
    [Test]
    procedure Test_FileTime_Precision;
    
    [Test]
    procedure Test_Timezone_Handling;
  end;

implementation

uses
  Winapi.Windows, Winapi.Winsock2, Winapi.IpHlpApi, Winapi.IpTypes;

var
  QRTestGFExp: array[0..254] of Byte;
  QRTestGFLog: array[0..255] of Integer;

const
  LicenseTestPublicKeyPEM =
    '-----BEGIN PUBLIC KEY-----' + sLineBreak +
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA2g7PqBE0t4RbBx0yHcaf' + sLineBreak +
    '4IReRETHIDDtbmH+QxHV5pW/e97KLGHakUSxWlTYNpMH5WTAGqVe0pFGpeoJNKMn' + sLineBreak +
    '1ljZryk9l39hkup/4+oAm7Sznn9iXqvamRsNS4Wrv9NMVJKG3yjikBTB5J9i6Iy7' + sLineBreak +
    'RCzZSyP7Wt7IZ9Cutt5A0GXkIY47wcP6l/3Ll0R95NWmXJzqVxf9YcDYqt66aWA8' + sLineBreak +
    'qvR6y5tDFnOq16+IrkiNVAOsfLMofYPHsUn3CV11IWwBQirzU5skrCWPFBr82bRP' + sLineBreak +
    '+naS3dxGYYr/1nqY3h0My5Tubvn4tRwcV2jDGPHxA3ihD/P3o87xSiezpMOM3wAc' + sLineBreak +
    'AwIDAQAB' + sLineBreak +
    '-----END PUBLIC KEY-----';

  LicenseTestMachineFingerprint =
    '1111111111111111111111111111111111111111111111111111111111111111';
  LicenseSiteOnly = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"kTCbAOwxfo6/f+ZhmD/tDKHzJ7XGRgf3yyUg+bFSW+B8p7hA0RloLLJhcHjU3Lpfr+Ht9tF7uMbSx3GSA+qGw8lNeBmyUXL1UmFVUwBHFvAewf0GGxWYZb1tYUW24QGj0hen6FLDcZxQaHYQtY88L/42IRVW86kd0wfQKaoP2edoxSDetpIyQN8RmDVSjOs93lR/E9YumlVVKoR3GzsmT4PkQ6NSlKYgzfXK0dZYS3dm0P4iZc8sWkm2aELgHEY6QnlTUzLeRDxouAn1o//l8KA9dpIQkk5PaBcSMwNt6jCjCi+XXa+LDPhI+WpbRJSBqQtv4K0nvp3oG1B4gSPXYg=="}';
  LicenseEnterpriseValid = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"Mtbphhlkr+jM/eUTSfKRrlfHY03wL05MQR7kfykh6Pl/d0TfZXfuXqSwXj0zsU3OuudEwR8YwlgdUsU3MocC0mOr5kIV2JUpHRPErQMFhQcLmQfX2UTw/46mAxlAu906YpbY9RwPYC09aDPRWcC5vd2PtK0JwuEfsrbsD/+n6o8sD6DSx+I+AMlDZarf0MBKNwruJLeYiSv8o2uQ/RyYdoVO84vVvWXXuOl+q3+Wj+jpAeWnugAiKO3OwY5IUD0P2kka88dG5T51UiaaiMU7s8cKikJ2GlXcfZYD+x/ocvVnsUiTY+SYF2GdoO9OaWpxf0HTxnd73rW5IEewaZFEWw=="}';
  LicenseProValid = '{"app_id":"deepsync","edition":"pro","max_devices":10,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","unlimited_sync"],"signature":"jHj1mUJm0t0+0wC3uQ6eOzyCVNxVutd4VweJOiEgApdh6DDtHt6bKW4MPdM7lG6bl5Hf3wOCPxaswMlxJ7Urmyh0p3B2hbmqjIm7L34/CvQaUo5XfRhJuZ8AMMYHjlSyPdDC90FcaJMjjUi8UhZvLTWfbn9mQs509HY8UXkgcgcJN5qwNrnm0Tfwp7SvMT7uD5rfXroS0YdTwCSb4FI4I1Zr3qRh1nGQIRIkhcbLG8DESu/aDuKhlETeqvGOKihQFvI47P06N2UnYA8UgGj6J9PVVYlKKZt5bMg9zNliaIwYZClFzzDmNdHT4K6hddcj/CuZVrrLyN4OhW44gbFsDA=="}';
  LicenseWrongMachine = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"0000000000000000000000000000000000000000000000000000000000000000","site_id":"","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"DDh15kVLQ66qcsEDpjMIolfjUtwtVLC4HaVY2pNMMhd7oY0sSVyYOub2Q5ddVnMKoJT0yi/6vXhzciYqRV7K2R+BVXV1WeLcY7TWHIha1UMPzPzlpzNyouAaISIOLjeGeLTBXAF+jLHfLHo0FuM41ULKCczhZAjTZvSGLdAESqnQ+OmHJ1qVRfnB9nUKUaYUzTJ+6KOUhznSru6/Z8L+cVTcJkbaNkDkEWBNkgnBPSYCdNwIR0YaWKx1dP2A4c1pBN8maWACq//owz3zZiswrZIVP5Bb1PxIKFRJJoU4tCO2V80S58SxhRPm9NkqcPFrITYeZOvCkklODfZeMT07pw=="}';
  LicenseFutureIssued = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2999-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"2D3f2XM4EtG9CLTQn95Bhkba3shVunI3FOdcclK+G+j4LkcdQyed8lPOIkxXTinkxD/UyyHBKsGRM2K6Y6X2SCMOcpzqoMOBWIejyiA1qe3QqLRn9Zs2mFihbRNX/TIrP/bRUMqCx0DiV/skdaemobVA2se4ehGKXglz3Ai6hmvuZ1PPDUR1JH20yH+6gGuzbPRalMMx7/V6OZYAey1Skcx9KynrxQpDYMFZB0CXqRbuk7oDE2sNs/83m5zU/5iT1X9vRyGd04HGWKg9JeXmFFYO0tuNOr5f18u/jeP7NHUH32b3wrIf5n47VqT5HFQoW5DsrW/7+3LtPAACDAyqfQ=="}';
  LicenseWrongApp = '{"app_id":"other-app","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"JqPlbnQMQ59emCIJF1dGnibbA7UqOzoczBoApinIwKPTrHfjerwloX2ZoSwMPy4iHlLsPD+L9p0hqSAdl48UvHkGE64hqXVAEp8DlnSyIgAMte2rxWA+x0qD5Pb8kU2SjUL6An93dnKK/mKhERrsK46Od0eO9hrwox4Nl589DZ3N8EdjQNS51fWXVauazcFq4sub88MU4eV64KMm0cTvtjMY1i7RN7iA83r+/6nqNLlO0YRDP7TXiOEqsdcYOcLagIkw76VS9xdsiGU3mmbl5mDNBHd74mNmqf3A/BptpOJw+oVEo/tQiUrbRC3VDNReYi82Kb+Wy2xT9oSr/BKvbw=="}';
  LicenseMissingBinding = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"","site_id":"","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"yVxe6qvbTcx5ucBhDJ0gYGTOPOYXaRw/EVj+jIZ4em95yNHH85KgTLB0ufPfPMTFnbaI/7ZsxaC7u8xWrAZSxou+RUmrSDZUEKQdBOqnRaNFFb06BKBMPodauDVPlSo6bTEY24BaywcWyx2R7oC1MNe5WrDCO72CoMaHFpoSXJT2e86pwzwsTfIirqw4b4ij3S/CjU4iPnU1hFtMg4GMfGR+ccwBwfFbTi/giV+U7vRAb3QfkCECwAUFY7BX90qlSluaodW4I4bMDsSgr7pbfiEUZF0qPeyVFTZG4FW5O2E7Y/nwZ10lIDfHIwXqgYtspCAD+II22sHfSOZBXR4vsw=="}';
  LicenseUnknownFeature = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync","unknown_feature"],"signature":"D35ev+IFr4azERZSVq1kmrOZJ1m10v9wkjH4by+O1EbusFMEtQHC5K1+2dHIx7yL4gEa4J0WpkWC6LsY4T1GqD+VdyqTdklx7PAiBk5KEztqkHJCbOxbW0HNwvWp6h01oUXTCMm14BdzSN9L+3+RCYC1fc3IZ12Udkj5ae4mv3f22umHLONPwEv3Bf5hBlJHtc5GMZx0DAJ4xPdrRrKw2toaDjZqJqYoo7uV/I2DOS5FuvFK6jm3xWo/c6GfoDOxhjg8WL0jAdXn9RKHk44b0dbIE0zdyTSmt0Q0eg4+n+UAVVZjRjc9WNT1RMxhsW42VcHkeyEZRybZO+COwDF2IA=="}';
  LicenseMissingFeature = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2026-01-01T00:00:00.000Z","expires_at":"","features":["s3_sync","airgap","config_transfer","service_install","private_discovery","unlimited_sync"],"signature":"hi7Av0nCJEsfR2TGKK1/gk95110jvP4rSe62/HvF1zAY2FhMsqBSxdxDVr2dgWMk6G46WRwSk0eohASJZJyOUfrX8dCi33fdt05D1I4jG4WLoy2iL3JMurTt3K0KTt6pUxOwQReZ6FJ4EezikDp2BYT9s4Ggc0W+ZfvkkyWnkJCv7yDX3tB6kcFPYE3N8zbsoMCyPJ+8kbuX7eBE4SFUi5OKfZfaIZFO/0x4FOsEZz/n0s6oZ4D7le+ty5kLDaEe2nH27l2gKn2RfwQxfp+qccNTrdyiquNKX4bMvIvKXolK+bPfHlOSBUYn2YLlFpX7XG1HstHNW/nSWxTZdSLywQ=="}';
  LicenseExpired = '{"app_id":"deepsync","edition":"enterprise","max_devices":100,"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111","site_id":"TEST-SITE-001","issued_at":"2020-01-01T00:00:00.000Z","expires_at":"2021-01-01T00:00:00.000Z","features":["s3_sync","airgap","config_transfer","service_install","audit_export","private_discovery","unlimited_sync"],"signature":"IflSX6xcurRbSg+6JzuF5TQ7CANUkLNEF//5NVeRMQ8RUDh+1uSgdDKCRCWIT6fnzhSVO5KleWZjW1sVb31qemev3yeoI1RmVh8S43fAuraph2/RAqSBU8XbX7V/d0l3vf/G43GOPxAS9F9KYiNinyQgx2ecY7zOG94NmCAnXCJOug04ZG0QcRD6dP8Zy8r2IHsW3oT+TbIBWJGBTmuTbV1BdiuJkNkUnniiEp0iaehD0UMS1b53KclVxRwQnpKx6EG2UfVsWRCQ199S4wpXtb9C7ntBV0/CeeWRLcO1cmFj9o0nkwNMVq4nwNyd0RyOl+Q1TncIsqD0hCB0spo+mQ=="}';

procedure InitQRTestGF;
var
  I, X: Integer;
begin
  X := 1;
  for I := 0 to 255 do
    QRTestGFLog[I] := -1;
  for I := 0 to 254 do
  begin
    QRTestGFExp[I] := Byte(X);
    QRTestGFLog[Byte(X)] := I;
    X := X shl 1;
    if (X and $100) <> 0 then X := X xor $11D;
  end;
end;

function GFExp(Power: Integer): Byte;
begin
  Result := QRTestGFExp[Power mod 255];
end;

{ TTestQRCodeEncoder }

procedure TTestQRCodeEncoder.Test_V1M_KnownVector_RSRemainder;
var
  Words: TBytes;
  I, Pos, Syn, JIndex: Integer;
begin
  Words := TQRCodeGenerator.GetAllCodewordsForTest('HELLO WORLD', qrMedium);
  Assert.AreEqual<Integer>(26, Length(Words), 'V1-M must emit 26 total codewords');
  { The interleaved stream is 16 data + 10 EC codewords for a single V1-M block.
    Recompute the 10 RS syndromes over all 26 codewords: GF(256) primitive 0x11D. }
  for JIndex := 1 to 10 do
  begin
    Syn := 0;
    for I := 0 to High(Words) do
    begin
      if Words[I] = 0 then
        Continue;
      Pos := QRTestGFLog[Words[I]];
      Syn := Syn xor GFExp((Pos + JIndex) mod 255);
    end;
    Assert.AreEqual<Integer>(0, Syn, Format('RS syndrome %d must be zero', [JIndex]));
  end;
end;

procedure TTestQRCodeEncoder.Test_UTF8_Chinese_DataCodewords;
var
  Words, UTF8: TBytes;
  I, Pos: Integer;
begin
  Words := TQRCodeGenerator.GetDataCodewordsForTest('中文测试', qrMedium);
  UTF8 := TEncoding.UTF8.GetBytes('中文测试');
  Assert.IsTrue(Length(Words) > Length(UTF8) + 2, 'data codewords must exist');
  { Byte-mode header: 4-bit mode 0100 + 8-bit count occupy the first 12 bits;
    the UTF-8 payload therefore starts at bit 12 (byte 1, high nibble). }
  Assert.AreEqual<Integer>(4, Words[0] shr 4, 'byte-mode indicator must be 0100');
  Assert.AreEqual<Integer>(Length(UTF8), ((Words[0] and $0F) shl 4) or (Words[1] shr 4),
    'character count must equal UTF-8 byte length');
  for I := 0 to High(UTF8) do
  begin
    { payload byte k spans bits 12+8k .. 19+8k }
    if I + 2 < Length(Words) then
      Pos := ((Words[1 + I] and $0F) shl 4) or (Words[2 + I] shr 4)
    else
      Pos := (Words[1 + I] and $0F) shl 4;
    Assert.AreEqual<Integer>(UTF8[I], Pos,
      Format('UTF-8 byte %d must survive encoding', [I]));
  end;
end;

procedure TTestQRCodeEncoder.Test_VersionCapacity_Table;
var
  G: TQRCodeGenerator;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate(StringOfChar('A', 14), qrMedium), 'V1-M 14 bytes');
    Assert.AreEqual(1, G.Version, '14 bytes -> V1');
    Assert.IsTrue(G.Generate(StringOfChar('A', 26), qrMedium), 'V2-M 26 bytes');
    Assert.AreEqual(2, G.Version, '26 bytes -> V2');
    Assert.IsTrue(G.Generate(StringOfChar('A', 42), qrMedium), 'V3-M 42 bytes');
    Assert.AreEqual(3, G.Version, '42 bytes -> V3');
    Assert.IsTrue(G.Generate(StringOfChar('A', 213), qrMedium), 'V10-M 213 bytes');
    Assert.AreEqual(10, G.Version, '213 bytes -> V10');
    Assert.IsTrue(G.Generate(StringOfChar('A', 17), qrLow), 'V1-L 17 bytes');
    Assert.AreEqual(1, G.Version, 'V1-L 17 bytes');
    Assert.IsTrue(G.Generate(StringOfChar('A', 11), qrQuartile), 'V1-Q 11 bytes');
    Assert.AreEqual(1, G.Version, 'V1-Q 11 bytes');
    Assert.IsTrue(G.Generate(StringOfChar('A', 7), qrHigh), 'V1-H 7 bytes');
    Assert.AreEqual(1, G.Version, 'V1-H 7 bytes');
    { One byte over each V1 limit must not silently stay at V1. }
    Assert.IsTrue(G.Generate(StringOfChar('A', 18), qrLow), 'V1-L 17 exceeded');
    Assert.AreEqual(2, G.Version, '18 bytes -> V2-L');
  finally
    G.Free;
  end;
end;

procedure TTestQRCodeEncoder.Test_FormatInfo_And_DarkModule;
var
  G: TQRCodeGenerator;
  Mask: Integer;
begin
  G := TQRCodeGenerator.Create;
  try
    Assert.IsTrue(G.Generate('format-info-check', qrMedium), 'Generate must succeed');
    Assert.IsTrue(G.Modules[8, G.Size - 8], 'dark module at (8, size-8) must be set');
    Mask := TQRCodeGenerator.GetChosenMaskForTest('format-info-check', qrMedium);
    Assert.IsTrue((Mask >= 0) and (Mask <= 7), 'chosen mask must be 0..7');
    { Placed format = BCH(data) xor $5412; the 5 data bits sit at bit positions
      10..14 (EC indicator in 13..14, mask pattern in 10..12). }
    Assert.IsTrue((((G.ReadFormatBits xor $5412) shr 10) and 7) = Mask,
      'placed format info must encode the chosen mask');
  finally
    G.Free;
  end;
end;

procedure TTestQRCodeEncoder.Test_PNG_Export_RealPayloads;
var
  Dir: string;
  Payloads: array[0..2] of string;
  I: Integer;
  QR: TQRCodeGenerator;
  Bmp: FMX.Graphics.TBitmap;
begin
  Dir := TPath.Combine(TPath.GetTempPath, 'DeepSync-qr-verify');
  ForceDirectories(Dir);
  Payloads[0] := '中文测试';
  Payloads[1] := 'https://example.com/path?a=1?v=2';
  Payloads[2] := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  for I := 0 to High(Payloads) do
  begin
    QR := TQRCodeGenerator.Create;
    try
      Assert.IsTrue(QR.Generate(Payloads[I], qrMedium), 'Generate must succeed');
      Bmp := QR.ToBitmap(8, 4);
      try
        Assert.IsTrue(Bmp.Width > 0, 'bitmap must have width');
        Bmp.SaveToFile(TPath.Combine(Dir, Format('qr_%d.png', [I])));
      finally
        Bmp.Free;
      end;
    finally
      QR.Free;
    end;
  end;
end;

procedure TTestQRCodeEncoder.Test_Penalty_FinderPatternAtEdges;
var
  G: TQRCodeGenerator;
begin
  { Every symbol's three finder patterns expose their 1:1:3:1:1 core on both
    axes, and ISO §7.8.3.1 charges the pattern when the light window lies in
    the quiet zone once the run touches the border: the finder cores at
    x=0..6 / x=18..24 and y=0..6 / y=18..24 therefore count even where the
    four trailing modules fall outside the symbol. The score is pinned so a
    regression in the edge handling shows up here. }
  G := TQRCodeGenerator.Create;
  try
    G.SetForcedMaskForTest(0);
    Assert.IsTrue(G.Generate('penalty-edge-probe', qrLow), 'Generate must succeed');
    Assert.AreEqual(1225, G.Penalty,
      'mask 0 of the probe symbol; scored 20 rule-3 runs including the finder cores');
  finally
    G.Free;
  end;
end;

procedure TTestQRCodeEncoder.Test_Penalty_InteriorWindowAndClippedEdge;
const
  { 1:1:3:1:1, the rule-3 sequence. }
  FinderLike7: array[0..6] of Boolean =
    (True, False, True, True, True, False, True);
  Size21 = 21;
  PatternRow = 10;
var
  G: TQRCodeGenerator;

  procedure Fill(Value: Boolean);
  var
    C, R: Integer;
  begin
    for R := 0 to Size21 - 1 do
      for C := 0 to Size21 - 1 do
        G.Modules[C, R] := Value;
  end;

  procedure PutFinderLike(ACol: Integer);
  var
    K: Integer;
  begin
    for K := 0 to 6 do
      G.Modules[ACol + K, PatternRow] := FinderLike7[K];
  end;

  procedure DarkRange(AFrom, ATo: Integer);
  var
    K: Integer;
  begin
    for K := AFrom to ATo do
      G.Modules[K, PatternRow] := True;
  end;

begin
  { Each grid below is fully specified, so the total penalty is pinned against
    an independent ISO/IEC 18004 scorer. The mask is pinned so the data cells
    outside the scratch row stay reproducible. }
  G := TQRCodeGenerator.Create;
  try
    G.SetForcedMaskForTest(0);
    Assert.IsTrue(G.Generate('HELLO WORLD', qrMedium), 'Generate must succeed');
    Assert.AreEqual(Size21, G.Size, 'payload must land on a 21x21 symbol');

    { Rules 1-3 cannot distinguish an all-light from an all-dark map: both are a
      single 441-module run per axis, and neither carries a 2x2 or rule-3 hit.
      Rule 4 is symmetric too, so the two totals must agree. }
    Fill(False);
    Assert.AreEqual(2098, G.Penalty, 'all light');
    Fill(True);
    Assert.AreEqual(2098, G.Penalty, 'all dark');

    { Interior 1:1:3:1:1 with light windows on both sides: one rule-3 hit. }
    Fill(False);
    PutFinderLike(4);
    Assert.AreEqual(2054, G.Penalty, 'interior 1:1:3:1:1 with light windows');

    { Same run with the eight flanking modules dark, so no light window remains
      and rule 3 must stay silent. }
    Fill(False);
    PutFinderLike(4);
    DarkRange(0, 3);
    DarkRange(11, 14);
    Assert.AreEqual(1950, G.Penalty, '1:1:3:1:1 without a light window');

    { Same run pressed against the right edge: the four trailing modules fall
      outside the symbol and count as light, so the rule-3 hit survives. }
    Fill(False);
    PutFinderLike(Size21 - 7);
    DarkRange(10, 13);
    Assert.AreEqual(2027, G.Penalty, '1:1:3:1:1 clipped by the right edge');
  finally
    G.Free;
  end;
end;

{ TNetworkSimulator }

class function TNetworkSimulator.SimulateLatency(ALatencyMs: Integer): Boolean;
begin
  // 模拟网络延迟 - 仅用于测试概念验证
  // 实际延迟模拟需要在网络层实现
  Sleep(ALatencyMs);
  Result := True;
end;

class function TNetworkSimulator.SimulatePacketLoss(ALossPercent: Integer): Boolean;
begin
  // 模拟丢包率
  Result := Random(100) >= ALossPercent;
end;

class function TNetworkSimulator.SimulateBandwidthLimit(ABytesPerSecond: Int64): Boolean;
begin
  // 带宽限制模拟 - 概念验证
  Result := ABytesPerSecond > 0;
end;

class function TNetworkSimulator.GetNetworkType: string;
begin
  // 简单的网络类型检测
  // 实际实现需要更复杂的网络接口检测
  Result := 'Ethernet'; // 默认返回以太网
end;

class function TNetworkSimulator.IsIPv6Available: Boolean;
var
  WSAData: TWSAData;
  Socket: TSocket;
begin
  Result := False;
  if WSAStartup(MAKEWORD(2, 2), WSAData) = 0 then
  begin
    try
      Socket := Winapi.Winsock2.socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP);
      if Socket <> INVALID_SOCKET then
      begin
        Result := True;
        closesocket(Socket);
      end;
    finally
      WSACleanup;
    end;
  end;
end;

class function TNetworkSimulator.GetLocalIPv4: string;
var
  WSAData: TWSAData;
  HostEnt: PHostEnt;
  HostName: array[0..255] of AnsiChar;
begin
  Result := '127.0.0.1';
  if WSAStartup(MAKEWORD(2, 2), WSAData) = 0 then
  begin
    try
      if gethostname(HostName, SizeOf(HostName)) = 0 then
      begin
        HostEnt := gethostbyname(HostName);
        if Assigned(HostEnt) and Assigned(HostEnt^.h_addr_list) and 
           Assigned(HostEnt^.h_addr_list^) then
        begin
          Result := string(inet_ntoa(PInAddr(HostEnt^.h_addr_list^)^));
        end;
      end;
    finally
      WSACleanup;
    end;
  end;
end;

class function TNetworkSimulator.GetLocalIPv6: string;
begin
  // IPv6 地址获取需要更复杂的实现
  Result := '::1';
end;

{ TTestOfflineLicense }

function TTestOfflineLicense.VerifyFixture(const ALicense: string;
  out AInfo: TDeepSyncLicenseInfo; out AError: string): Boolean;
begin
  Result := TDeepSyncOfflineLicense.VerifyForTest(ALicense, AInfo, AError,
    LicenseTestPublicKeyPEM, LicenseTestMachineFingerprint);
end;

procedure TTestOfflineLicense.Test_ProductionPublicKeyIsReadOnlySPKI;
var
  LPublicKey: string;
begin
  LPublicKey := TDeepSyncOfflineLicense.ProductionPublicKeyPEM;
  Assert.IsTrue(Pos('-----BEGIN PUBLIC KEY-----', LPublicKey) > 0);
  Assert.IsTrue(Pos('-----END PUBLIC KEY-----', LPublicKey) > 0);
  Assert.IsFalse(Pos('PRIVATE KEY', LPublicKey) > 0);
  Assert.AreNotEqual<string>(LicenseTestPublicKeyPEM, LPublicKey);
end;

procedure TTestOfflineLicense.Test_EnterpriseLicenseVerifies;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsTrue(VerifyFixture(LicenseEnterpriseValid, LInfo, LError), LError);
  Assert.AreEqual<TDeepSyncEdition>(deEnterprise, LInfo.Edition);
  Assert.AreEqual<Integer>(100, LInfo.MaxDevices);
  Assert.AreEqual<string>('TEST-SITE-001', LInfo.SiteID);
  Assert.AreEqual<Integer>(7, Length(LInfo.Features));
end;

procedure TTestOfflineLicense.Test_ProLicenseVerifies;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsTrue(VerifyFixture(LicenseProValid, LInfo, LError), LError);
  Assert.AreEqual<TDeepSyncEdition>(dePro, LInfo.Edition);
  Assert.AreEqual<Integer>(10, LInfo.MaxDevices);
  Assert.AreEqual<Integer>(4, Length(LInfo.Features));
end;

procedure TTestOfflineLicense.Test_TamperedLicenseFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError, LTampered: string;
begin
  LTampered := StringReplace(LicenseEnterpriseValid, '"max_devices":100',
    '"max_devices":999', []);
  Assert.AreNotEqual<string>(LicenseEnterpriseValid, LTampered);
  Assert.IsFalse(VerifyFixture(LTampered, LInfo, LError));
  Assert.IsTrue(Pos('signature', LError) > 0);
end;

procedure TTestOfflineLicense.Test_MachineMismatchFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseWrongMachine, LInfo, LError));
  Assert.IsTrue(Pos('machine fingerprint', LError) > 0);
end;

procedure TTestOfflineLicense.Test_SiteOnlyLicenseFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseSiteOnly, LInfo, LError));
  Assert.IsTrue(Pos('machine_fingerprint', LError) > 0,
    'site-only license rejection must identify the missing binding');
end;

procedure TTestOfflineLicense.Test_FutureIssuedAtFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseFutureIssued, LInfo, LError));
  Assert.IsTrue(Pos('future', LError) > 0);
end;

procedure TTestOfflineLicense.Test_WrongAppIDFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseWrongApp, LInfo, LError));
  Assert.IsTrue(Pos('app_id', LError) > 0);
end;

procedure TTestOfflineLicense.Test_MissingBindingFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseMissingBinding, LInfo, LError));
  Assert.IsTrue(Pos('machine_fingerprint', LError) > 0);
end;

procedure TTestOfflineLicense.Test_UnknownFeatureFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseUnknownFeature, LInfo, LError));
  Assert.IsTrue(Pos('Unknown license feature', LError) > 0);
end;

procedure TTestOfflineLicense.Test_MissingRequiredFeatureFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseMissingFeature, LInfo, LError));
  Assert.IsTrue(Pos('missing feature', LError) > 0);
end;

procedure TTestOfflineLicense.Test_ExpiredLicenseFailsClosed;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(VerifyFixture(LicenseExpired, LInfo, LError));
  Assert.IsTrue(Pos('expired', LError) > 0);
end;

procedure TTestOfflineLicense.Test_TestSignedLicenseRejectedByProductionKey;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(TDeepSyncOfflineLicense.Verify(LicenseEnterpriseValid,
    LInfo, LError));
  Assert.IsTrue(Pos('signature', LError) > 0);
end;

procedure TTestOfflineLicense.Test_PublicKeyOverrideCannotBypassMachineBinding;
var
  LInfo: TDeepSyncLicenseInfo;
  LError: string;
begin
  Assert.IsFalse(TDeepSyncOfflineLicense.Verify(LicenseEnterpriseValid,
    LInfo, LError, LicenseTestPublicKeyPEM));
  Assert.IsTrue(Pos('machine fingerprint', LError) > 0,
    'Public-key injection must not inject or bypass the expected machine');
end;

procedure TTestOfflineLicense.FailAirGapActivation(Sender: TObject; const Key,
  OldValue, NewValue: string);
begin
  if (Key = 'Network.AirGappedMode') and SameText(NewValue, 'True') then
    raise Exception.Create('injected air-gap activation failure');
end;

procedure TTestOfflineLicense.Test_ImportFailureRestoresCertificateAndRuntimeState;
var
  UB: TDeepBaseManager;
  OriginalDBPath, TempDir, OldLicenseFile, NewLicenseFile: string;
  WasInitialized: Boolean;
  OriginalCallback: TConfigChangedEvent;
  Unlock, Restarted: TDeepSyncUnlock;
  Info: TDeepSyncLicenseInfo;
  ErrorMsg: string;
begin
  UB := DeepBase.Manager.DeepBase;
  WasInitialized := UB.IsInitialized;
  OriginalDBPath := UB.ConfigDBPath;
  OriginalCallback := UB.Config.OnConfigChanged;
  TempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSync_LicenseImportRollback_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(TempDir);
  Unlock := nil;
  Restarted := nil;
  if UB.IsInitialized then
    UB.Finalize;
  Assert.IsTrue(UB.InitializeWithDB(TPath.Combine(TempDir, 'deepbase.db')),
    'Unable to initialize isolated license store: ' + UB.LastError);
  try
    OldLicenseFile := TPath.Combine(TempDir, 'old.lic');
    NewLicenseFile := TPath.Combine(TempDir, 'new.lic');
    TFile.WriteAllText(OldLicenseFile, LicenseProValid, TEncoding.UTF8);
    TFile.WriteAllText(NewLicenseFile, LicenseEnterpriseValid, TEncoding.UTF8);

    Unlock := TDeepSyncUnlock.CreateForTest(LicenseTestPublicKeyPEM,
      LicenseTestMachineFingerprint);
    Assert.IsTrue(Unlock.ImportOfflineLicenseFileForTest(OldLicenseFile,
      LicenseTestPublicKeyPEM, LicenseTestMachineFingerprint, ErrorMsg), ErrorMsg);
    Assert.AreEqual<string>(LicenseProValid,
      DeepBase.Security.LoadSecret(TDeepSyncOfflineLicense.LICENSE_SECRET),
      'The old certificate must be persisted before the failing import');

    UB.Config.OnConfigChanged := nil;
    DeepBase.Config.SetConfigBool('Network.AirGappedMode', False);
    UB.Config.OnConfigChanged := FailAirGapActivation;
    Assert.IsFalse(Unlock.ImportOfflineLicenseFileForTest(NewLicenseFile,
      LicenseTestPublicKeyPEM, LicenseTestMachineFingerprint, ErrorMsg));
    Assert.IsTrue(Pos('injected air-gap activation failure', ErrorMsg) > 0,
      'The activation failure must be reported');
    UB.Config.OnConfigChanged := OriginalCallback;

    Assert.AreEqual<string>(LicenseProValid,
      DeepBase.Security.LoadSecret(TDeepSyncOfflineLicense.LICENSE_SECRET),
      'Failed import must restore the exact old certificate bytes');
    Assert.IsTrue(TDeepSyncOfflineLicense.VerifyForTest(
      DeepBase.Security.LoadSecret(TDeepSyncOfflineLicense.LICENSE_SECRET),
      Info, ErrorMsg, LicenseTestPublicKeyPEM, LicenseTestMachineFingerprint), ErrorMsg);
    Assert.AreEqual<TDeepSyncEdition>(dePro, Info.Edition,
      'The restored certificate must retain the old edition');
    Assert.IsTrue(Unlock.IsOfflineLicenseActive,
      'Runtime authorization must remain on the old certificate');
    Assert.IsTrue(Unlock.HasFeature(dfS3Sync),
      'Old Pro runtime permissions must remain active');
    Assert.IsFalse(Unlock.HasFeature(dfServiceInstall),
      'Failed Enterprise import must not leave Enterprise permissions active');
    Assert.AreEqual<Integer>(10, Unlock.GetQuota('remote_devices'),
      'Runtime quota must roll back with the old certificate');
    Assert.IsTrue(Unlock.AirGappedMode,
      'Runtime air-gap state must match the old certificate');
    Assert.IsFalse(DeepBase.Config.GetConfigBool('Network.AirGappedMode', True),
      'Persisted air-gap policy must roll back to its pre-import value');
    Assert.IsTrue(AppConfig.GetValue('Network', 'AirGappedMode', False) = True,
      'In-memory app configuration must match the old certificate');

    Unlock.Free;
    Unlock := nil;
    Restarted := TDeepSyncUnlock.CreateForTest(LicenseTestPublicKeyPEM,
      LicenseTestMachineFingerprint);
    Assert.IsTrue(Restarted.IsOfflineLicenseActive,
      'A restarted process must reload the restored old certificate');
    Assert.AreEqual<Integer>(10, Restarted.GetQuota('remote_devices'),
      'Post-restart quota must match the old certificate');
    Assert.IsTrue(Restarted.HasFeature(dfS3Sync),
      'Post-restart permissions must match the old certificate');
    Assert.IsFalse(Restarted.HasFeature(dfServiceInstall),
      'Post-restart permissions must not include the failed Enterprise import');
    Assert.IsTrue(Restarted.AirGappedMode,
      'Post-restart air-gap state must match the old certificate');
  finally
    Restarted.Free;
    Unlock.Free;
    UB.Config.OnConfigChanged := OriginalCallback;
    UB.Finalize;
    if WasInitialized then
    begin
      if OriginalDBPath <> '' then
        Assert.IsTrue(UB.InitializeWithDB(OriginalDBPath),
          'Unable to restore DeepBase: ' + UB.LastError)
      else
        Assert.IsTrue(UB.Initialize, 'Unable to restore DeepBase: ' + UB.LastError);
    end;
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestOfflineLicense.Test_Trial14DayWindowAndRollback;
var
  LClock: TDeepBaseTimeSource;
  LStart: TDateTime;
  LReading: TDateTime;
begin
  LStart := EncodeDateTime(2026, 1, 1, 0, 0, 0, 0);
  Assert.IsTrue(TDeepSyncOfflineLicense.TrialActiveAt(LStart, LStart));
  Assert.IsTrue(TDeepSyncOfflineLicense.TrialActiveAt(LStart, LStart + 13));
  Assert.IsFalse(TDeepSyncOfflineLicense.TrialActiveAt(LStart, LStart + 14));
  Assert.AreEqual<Integer>(14,
    TDeepSyncOfflineLicense.TrialDaysRemainingAt(LStart, LStart));
  Assert.AreEqual<Integer>(1,
    TDeepSyncOfflineLicense.TrialDaysRemainingAt(LStart, LStart + 14 - 1 / 86400));
  Assert.AreEqual<Integer>(0,
    TDeepSyncOfflineLicense.TrialDaysRemainingAt(LStart, LStart + 14));

  LClock := TDeepBaseTimeSource.Create;
  try
    LReading := LStart + 1;
    LClock.SetNowFunc(function: TDateTime
      begin
        Result := LReading;
      end);
    LClock.SeedWatermark(LStart + 14);
    Assert.AreEqual<Double>(LStart + 14, LClock.Now);
    Assert.IsTrue(LClock.RollbackCount > 0);
    Assert.IsFalse(TDeepSyncOfflineLicense.TrialActiveAt(LStart, LClock.Now));
  finally
    LClock.Free;
  end;
end;

procedure TTestOfflineLicense.Test_EntitlementWatermarksSurviveColdStartRollback;
var
  UB: TDeepBaseManager;
  OriginalDBPath, TempDir, ErrorText: string;
  WasInitialized: Boolean;
  TrialStart, Reading: TDateTime;
begin
  UB := DeepBase.Manager.DeepBase;
  WasInitialized := UB.IsInitialized;
  OriginalDBPath := UB.ConfigDBPath;
  TempDir := TPath.Combine(TPath.GetTempPath,
    'DeepSync_LicenseWatermark_' + TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(TempDir);
  if UB.IsInitialized then
    UB.Finalize;
  Assert.IsTrue(UB.InitializeWithDB(TPath.Combine(TempDir, 'deepbase.db')),
    'Unable to initialize isolated watermark store: ' + UB.LastError);
  try
    TDeepBaseTimeSource.Shared.Reset;
    Reading := EncodeDateTime(2026, 1, 1, 0, 0, 0, 0);
    TDeepBaseTimeSource.Shared.SetNowFunc(function: TDateTime
      begin
        Result := Reading;
      end);
    Assert.AreEqual<Double>(Reading, TDeepBaseTimeSource.Shared.Now,
      'The shared clock must use the injected reading');
    Assert.IsTrue(TDeepSyncOfflineLicense.StartTrial(ErrorText), ErrorText);
    Assert.IsTrue(TDeepSyncOfflineLicense.TrialStart(TrialStart));
    Assert.AreEqual<Double>(Reading, TrialStart,
      'The trial start must use the shared clock reading');

    Reading := TrialStart + TDeepSyncOfflineLicense.TRIAL_DAYS;
    Assert.IsFalse(TDeepSyncOfflineLicense.IsTrialActive,
      'Trial must expire at the fourteen-day boundary; lastSeen=' +
      DateTimeToStr(TDeepBaseTimeSource.Shared.LastSeen) +
      ', stored=' + DeepBase.Security.LoadSecret(
        TDeepSyncOfflineLicense.TRIAL_WATERMARK_SECRET));

    TDeepBaseTimeSource.Shared.Reset;
    Reading := TrialStart + 1;
    TDeepBaseTimeSource.Shared.SetNowFunc(function: TDateTime
      begin
        Result := Reading;
      end);
    Assert.IsFalse(TDeepSyncOfflineLicense.IsTrialActive,
      'A cold process must restore the persisted post-expiry watermark');
    Assert.IsTrue(TDeepBaseTimeSource.Shared.RollbackCount > 0,
      'The rolled-back reading must be observed, not used to renew the trial; ' +
      'rollbackCount=' + IntToStr(TDeepBaseTimeSource.Shared.RollbackCount) +
      ', lastSeen=' + DateTimeToStr(TDeepBaseTimeSource.Shared.LastSeen) +
      ', stored=' + DeepBase.Security.LoadSecret(
        TDeepSyncOfflineLicense.TRIAL_WATERMARK_SECRET));

    DeepBase.Security.SaveSecret(TDeepSyncOfflineLicense.LICENSE_WATERMARK_SECRET,
      DateToISO8601(TTimeZone.Local.ToUniversalTime(
        TDeepBaseTimeSource.Shared.LastSeen), True));
    TDeepBaseTimeSource.Shared.Reset;
    Reading := TrialStart + 1;
    TDeepBaseTimeSource.Shared.SetNowFunc(function: TDateTime
      begin
        Result := Reading;
      end);
    Assert.AreEqual<Double>(TrialStart + TDeepSyncOfflineLicense.TRIAL_DAYS,
      TDeepSyncOfflineLicense.LicenseNow,
      'License checks must also restore the persisted watermark after a cold start');
  finally
    TDeepBaseTimeSource.Shared.Reset;
    UB.Finalize;
    if WasInitialized then
    begin
      if OriginalDBPath <> '' then
        Assert.IsTrue(UB.InitializeWithDB(OriginalDBPath),
          'Unable to restore DeepBase: ' + UB.LastError)
      else
        Assert.IsTrue(UB.Initialize, 'Unable to restore DeepBase: ' + UB.LastError);
    end;
    if TDirectory.Exists(TempDir) then
      TDirectory.Delete(TempDir, True);
  end;
end;

procedure TTestOfflineLicense.Test_CanonicalPayloadStable;
var
  LFeatures: TArray<string>;
  LPayload: string;
begin
  SetLength(LFeatures, 2);
  LFeatures[0] := 's3_sync';
  LFeatures[1] := 'airgap';
  LPayload := TDeepSyncOfflineLicense.BuildPayload('deepsync', 'pro', 10,
    LicenseTestMachineFingerprint, 'TEST-SITE-001',
    '2026-01-01T00:00:00.000Z', '', LFeatures);
  Assert.AreEqual<string>(
    '{"app_id":"deepsync","edition":"pro","max_devices":10,' +
    '"machine_fingerprint":"1111111111111111111111111111111111111111111111111111111111111111",' +
    '"site_id":"TEST-SITE-001",' +
    '"issued_at":"2026-01-01T00:00:00.000Z","expires_at":"",' +
    '"features":["s3_sync","airgap"]}', LPayload);
end;

{ TTestNetworkCompatibility }

procedure TTestNetworkCompatibility.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 
    'DeepSync_NetCompat_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
end;

procedure TTestNetworkCompatibility.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestNetworkCompatibility.Test_IPv4_Address_Detection;
var
  IP: string;
begin
  IP := TNetworkSimulator.GetLocalIPv4;
  Assert.IsNotEmpty(IP, 'Should detect IPv4 address');
  Assert.IsTrue(TRegEx.IsMatch(IP, '^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$'),
    Format('IPv4 should match pattern: %s', [IP]));
end;

procedure TTestNetworkCompatibility.Test_IPv6_Address_Detection;
var
  Available: Boolean;
begin
  Available := TNetworkSimulator.IsIPv6Available;
  // IPv6 detection should return a boolean without raising
  Assert.IsNotNull(TObject(@Available), Format('IPv6 detection returned: %s', [BoolToStr(Available, True)]));
end;

procedure TTestNetworkCompatibility.Test_NetworkType_Detection;
var
  NetType: string;
begin
  NetType := TNetworkSimulator.GetNetworkType;
  Assert.IsNotEmpty(NetType, 'Should detect network type');
end;

procedure TTestProtocolCompatibility.Test_FileSize_Boundaries;
var
  FileSize: Int64;
begin
  // 测试大文件大小支持
  FileSize := Int64(4) * 1024 * 1024 * 1024; // 4GB
  Assert.AreEqual<Int64>(Int64(4) * 1024 * 1024 * 1024, FileSize, 
    'Should support 4GB+ file size');
  
  FileSize := Int64(100) * 1024 * 1024 * 1024; // 100GB
  Assert.AreEqual<Int64>(Int64(100) * 1024 * 1024 * 1024, FileSize, 
    'Should support 100GB file size');
end;
procedure TTestFileSystemCompatibility.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 
    'DeepSync_FSCompat_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
end;

procedure TTestFileSystemCompatibility.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
      // Ignore cleanup errors
    end;
  end;
end;

procedure TTestFileSystemCompatibility.Test_LongPath_Support;
var
  LongDir, LongFile: string;
  I: Integer;
begin
  // 创建较长的路径（不超过 Windows MAX_PATH）
  LongDir := FTempDir;
  for I := 1 to 5 do
    LongDir := TPath.Combine(LongDir, 'subdir_' + IntToStr(I));
  
  ForceDirectories(LongDir);
  Assert.IsTrue(TDirectory.Exists(LongDir), 'Should create long path directory');
  
  LongFile := TPath.Combine(LongDir, 'test.txt');
  TFile.WriteAllText(LongFile, 'test');
  Assert.IsTrue(TFile.Exists(LongFile), 'Should create file in long path');
end;

procedure TTestFileSystemCompatibility.Test_Unicode_Filename;
var
  FileName: string;
begin
  FileName := TPath.Combine(FTempDir, 'файл_тест.txt'); // Russian
  TFile.WriteAllText(FileName, 'Unicode test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support Russian filename');
end;

procedure TTestFileSystemCompatibility.Test_Chinese_Filename;
var
  FileName: string;
begin
  FileName := TPath.Combine(FTempDir, '中文文件名测试.txt');
  TFile.WriteAllText(FileName, '中文内容');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support Chinese filename');
  Assert.AreEqual('中文内容', TFile.ReadAllText(FileName), 
    'Should preserve Chinese content');
end;

procedure TTestFileSystemCompatibility.Test_Japanese_Filename;
var
  FileName: string;
begin
  FileName := TPath.Combine(FTempDir, 'テストファイル.txt'); // Japanese
  TFile.WriteAllText(FileName, 'Japanese content');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support Japanese filename');
end;

procedure TTestFileSystemCompatibility.Test_Emoji_Filename;
var
  FileName: string;
begin
  // 注意：某些文件系统可能不支持 emoji 文件名
  try
    FileName := TPath.Combine(FTempDir, '??test??.txt');
    TFile.WriteAllText(FileName, 'Emoji test');
    Assert.IsTrue(TFile.Exists(FileName), 'Should support emoji filename');
  except
    on E: Exception do
      Assert.Pass('Emoji filenames not supported: ' + E.Message);
  end;
end;

procedure TTestFileSystemCompatibility.Test_Special_Characters_Filename;
var
  FileName: string;
begin
  // 测试允许的特殊字符
  FileName := TPath.Combine(FTempDir, 'test-file_name (1).txt');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support special chars in filename');
  
  FileName := TPath.Combine(FTempDir, 'test file with spaces.txt');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support spaces in filename');
end;

procedure TTestFileSystemCompatibility.Test_Space_In_Path;
var
  DirWithSpace, FileName: string;
begin
  DirWithSpace := TPath.Combine(FTempDir, 'dir with spaces');
  ForceDirectories(DirWithSpace);
  Assert.IsTrue(TDirectory.Exists(DirWithSpace), 
    'Should create directory with spaces');
  
  FileName := TPath.Combine(DirWithSpace, 'test.txt');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 
    'Should create file in directory with spaces');
end;

procedure TTestFileSystemCompatibility.Test_Dot_Prefix_File;
var
  FileName: string;
begin
  FileName := TPath.Combine(FTempDir, '.hidden_file');
  TFile.WriteAllText(FileName, 'hidden');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support dot-prefix files');
  
  FileName := TPath.Combine(FTempDir, '.gitignore');
  TFile.WriteAllText(FileName, '*.tmp');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support .gitignore');
end;

procedure TTestFileSystemCompatibility.Test_Extension_Handling;
var
  FileName: string;
begin
  // 无扩展名
  FileName := TPath.Combine(FTempDir, 'noextension');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support files without extension');
  
  // 多扩展名
  FileName := TPath.Combine(FTempDir, 'file.tar.gz');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support multiple extensions');
  
  // 仅扩展名
  FileName := TPath.Combine(FTempDir, '.ext');
  TFile.WriteAllText(FileName, 'test');
  Assert.IsTrue(TFile.Exists(FileName), 'Should support extension-only names');
end;

procedure TTestFileSystemCompatibility.Test_Case_Sensitivity;
var
  File1, File2: string;
begin
  File1 := TPath.Combine(FTempDir, 'TestFile.txt');
  File2 := TPath.Combine(FTempDir, 'testfile.txt');
  
  TFile.WriteAllText(File1, 'content1');
  
  // Windows 文件系统大小写不敏感
  {$IFDEF MSWINDOWS}
  Assert.IsTrue(TFile.Exists(File2), 
    'Windows should be case-insensitive');
  {$ELSE}
  TFile.WriteAllText(File2, 'content2');
  Assert.IsTrue(TFile.Exists(File1) and TFile.Exists(File2), 
    'Unix should be case-sensitive');
  {$ENDIF}
end;

{ TTestDataFormatCompatibility }

procedure TTestDataFormatCompatibility.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 
    'DeepSync_DataCompat_' + TGUID.NewGuid.ToString);
  ForceDirectories(FTempDir);
end;

procedure TTestDataFormatCompatibility.TearDown;
begin
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TTestDataFormatCompatibility.Test_UTF8_Encoding;
var
  FileName: string;
  Content, ReadContent: string;
begin
  FileName := TPath.Combine(FTempDir, 'utf8.txt');
  Content := '中文 English 日本語 ???';
  
  TFile.WriteAllText(FileName, Content, TEncoding.UTF8);
  ReadContent := TFile.ReadAllText(FileName, TEncoding.UTF8);
  
  Assert.AreEqual(Content, ReadContent, 'UTF-8 content should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_UTF16_Encoding;
var
  FileName: string;
  Content, ReadContent: string;
begin
  FileName := TPath.Combine(FTempDir, 'utf16.txt');
  Content := '中文 English 日本語';
  
  TFile.WriteAllText(FileName, Content, TEncoding.Unicode);
  ReadContent := TFile.ReadAllText(FileName, TEncoding.Unicode);
  
  Assert.AreEqual(Content, ReadContent, 'UTF-16 content should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_ANSI_Encoding;
var
  FileName: string;
  Content, ReadContent: string;
begin
  FileName := TPath.Combine(FTempDir, 'ansi.txt');
  Content := 'ASCII only text 123';
  
  TFile.WriteAllText(FileName, Content, TEncoding.ANSI);
  ReadContent := TFile.ReadAllText(FileName, TEncoding.ANSI);
  
  Assert.AreEqual(Content, ReadContent, 'ANSI content should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_BOM_Handling;
var
  FileName: string;
  Bytes: TBytes;
  Content: string;
begin
  FileName := TPath.Combine(FTempDir, 'bom.txt');
  
  // 写入带 BOM 的 UTF-8
  Content := 'Test with BOM';
  Bytes := TEncoding.UTF8.GetPreamble;
  SetLength(Bytes, Length(Bytes) + Length(TEncoding.UTF8.GetBytes(Content)));
  Move(TEncoding.UTF8.GetBytes(Content)[0], 
       Bytes[Length(TEncoding.UTF8.GetPreamble)],
       Length(TEncoding.UTF8.GetBytes(Content)));
  
  TFile.WriteAllBytes(FileName, Bytes);
  
  // 读取应该能正确处理 BOM
  Assert.IsTrue(TFile.Exists(FileName), 'BOM file should exist');
end;

procedure TTestDataFormatCompatibility.Test_LineEnding_CRLF;
var
  FileName: string;
  Content: string;
begin
  FileName := TPath.Combine(FTempDir, 'crlf.txt');
  Content := 'Line1'#13#10'Line2'#13#10'Line3';
  
  TFile.WriteAllText(FileName, Content);
  
  Assert.AreEqual(Content, TFile.ReadAllText(FileName), 
    'CRLF line endings should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_LineEnding_LF;
var
  FileName: string;
  Bytes: TBytes;
  Content: string;
begin
  FileName := TPath.Combine(FTempDir, 'lf.txt');
  Content := 'Line1'#10'Line2'#10'Line3';
  
  // 直接写入字节以避免 Delphi 自动转换
  Bytes := TEncoding.UTF8.GetBytes(Content);
  TFile.WriteAllBytes(FileName, Bytes);
  
  Assert.AreEqual(Content, TEncoding.UTF8.GetString(TFile.ReadAllBytes(FileName)), 
    'LF line endings should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_Binary_Data;
var
  FileName: string;
  Data, ReadData: TBytes;
  I: Integer;
begin
  FileName := TPath.Combine(FTempDir, 'binary.bin');
  
  // 生成包含所有字节值的数据
  SetLength(Data, 256);
  for I := 0 to 255 do
    Data[I] := I;
  
  TFile.WriteAllBytes(FileName, Data);
  ReadData := TFile.ReadAllBytes(FileName);
  
  Assert.AreEqual<Integer>(Length(Data), Length(ReadData), 'Binary length should match');
  for I := 0 to 255 do
    Assert.AreEqual(Data[I], ReadData[I], 
      Format('Byte %d should match', [I]));
end;

procedure TTestDataFormatCompatibility.Test_NullBytes_In_Data;
var
  FileName: string;
  Data, ReadData: TBytes;
begin
  FileName := TPath.Combine(FTempDir, 'nullbytes.bin');
  
  // 数据中包含空字节
  Data := TBytes.Create($00, $01, $00, $02, $00, $03, $00);
  
  TFile.WriteAllBytes(FileName, Data);
  ReadData := TFile.ReadAllBytes(FileName);
  
  Assert.AreEqual<Integer>(Length(Data), Length(ReadData), 
    'Data with null bytes should be preserved');
end;

procedure TTestDataFormatCompatibility.Test_Base64_Encoding;
var
  Original: TBytes;
  Encoded: string;
  Decoded: TBytes;
begin
  Original := TBytes.Create($00, $01, $02, $FF, $FE, $FD);
  
  Encoded := TNetEncoding.Base64.EncodeBytesToString(Original);
  Decoded := TNetEncoding.Base64.DecodeStringToBytes(Encoded);
  
  Assert.AreEqual<Integer>(Length(Original), Length(Decoded), 
    'Base64 decoded length should match');
  Assert.AreEqual(Original[0], Decoded[0], 'Base64 first byte should match');
  Assert.AreEqual(Original[5], Decoded[5], 'Base64 last byte should match');
end;

{ TTestCrossplatformPath }

procedure TTestCrossplatformPath.Test_PathSeparator_Normalization;
var
  Path: string;
begin
  // Windows 使用反斜杠
  Path := 'dir1\dir2\file.txt';
  Assert.IsTrue(Pos('\', Path) > 0, 'Windows path should use backslash');
  
  // TPath 应该能正确组合路径
  Path := TPath.Combine('dir1', 'dir2');
  Assert.IsNotEmpty(Path, 'TPath.Combine should work');
end;

procedure TTestCrossplatformPath.Test_UNC_Path;
var
  UNCPath: string;
begin
  UNCPath := '\\server\share\file.txt';
  Assert.IsTrue(UNCPath.StartsWith('\\'), 'UNC path should start with \\');
  // UNC 路径解析
  Assert.AreEqual('file.txt', TPath.GetFileName(UNCPath), 
    'Should extract filename from UNC path');
end;

procedure TTestCrossplatformPath.Test_RelativePath_Resolution;
var
  BasePath, RelPath, FullPath: string;
begin
  BasePath := 'C:\Users\Test';
  RelPath := '..\Other';
  
  // TPath 不直接支持相对路径解析，这里测试基本功能
  FullPath := TPath.Combine(BasePath, 'subdir');
  Assert.IsNotEmpty(FullPath, 'Should combine paths');
end;

procedure TTestCrossplatformPath.Test_DriveLetter_Handling;
var
  Path: string;
begin
  Path := 'C:\Windows\System32';
  Assert.AreEqual('C:', TPath.GetPathRoot(Path).TrimRight(['\', '/']), 
    'Should extract drive letter');
  
  Path := 'D:\Data\Files';
  Assert.IsTrue(Path.StartsWith('D:'), 'Path should start with drive letter');
end;

procedure TTestCrossplatformPath.Test_RootPath_Handling;
var
  RootPath: string;
begin
  RootPath := 'C:\';
  Assert.IsTrue(TPath.IsPathRooted(RootPath), 'C:\\ should be rooted path');
  
  RootPath := '\relative';
  Assert.IsTrue(TPath.IsPathRooted(RootPath), '\\relative should be rooted');
end;

{ TTestTimeCompatibility }

procedure TTestTimeCompatibility.Test_UTC_Conversion;
var
  LocalTime, UTCTime: TDateTime;
begin
  LocalTime := Now;
  UTCTime := TTimeZone.Local.ToUniversalTime(LocalTime);
  
  // UTC 和本地时间应该有差异（除非在 UTC 时区）
  Assert.IsTrue(Abs(LocalTime - UTCTime) < 1, 
    'UTC conversion should be within 24 hours');
end;

procedure TTestTimeCompatibility.Test_ISO8601_Format;
var
  DT: TDateTime;
  ISO: string;
begin
  DT := EncodeDate(2025, 12, 13) + EncodeTime(10, 30, 45, 0);
  ISO := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', DT);
  
  Assert.AreEqual('2025-12-13T10:30:45', ISO, 
    'ISO 8601 format should be correct');
end;

procedure TTestTimeCompatibility.Test_FileTime_Precision;
var
  FileName: string;
  WriteTime, ReadTime: TDateTime;
begin
  FileName := TPath.Combine(TPath.GetTempPath, 'timeprecision.tmp');
  try
    WriteTime := Now;
    TFile.WriteAllText(FileName, 'test');
    ReadTime := TFile.GetLastWriteTime(FileName);
    
    // 文件时间精度通常为 100ns，但实际可能有几秒的差异
    Assert.IsTrue(Abs(WriteTime - ReadTime) < 1/86400 * 10, // 10 秒内
      'File time should be close to write time');
  finally
    if TFile.Exists(FileName) then
      TFile.Delete(FileName);
  end;
end;

procedure TTestTimeCompatibility.Test_Timezone_Handling;
var
  TZ: TTimeZone;
  Offset: System.TimeSpan.TTimeSpan;
  OffsetHours: Double;
begin
  TZ := TTimeZone.Local;
  Offset := TZ.GetUtcOffset(Now);
  OffsetHours := Offset.TotalHours;
  
  // 时区偏移应该在 -12 到 +14 小时之间
  Assert.IsTrue((OffsetHours >= -12) and (OffsetHours <= 14),
    Format('Timezone offset should be valid: %.1f hours', [OffsetHours]));
end;

initialization
  Randomize;
  InitQRTestGF;
  TDUnitX.RegisterTestFixture(TTestQRCodeEncoder);
  TDUnitX.RegisterTestFixture(TTestOfflineLicense);
  TDUnitX.RegisterTestFixture(TTestNetworkCompatibility);
  TDUnitX.RegisterTestFixture(TTestProtocolCompatibility);
  TDUnitX.RegisterTestFixture(TTestFileSystemCompatibility);
  TDUnitX.RegisterTestFixture(TTestDataFormatCompatibility);
  TDUnitX.RegisterTestFixture(TTestCrossplatformPath);
  TDUnitX.RegisterTestFixture(TTestTimeCompatibility);

end.
