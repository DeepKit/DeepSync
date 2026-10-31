unit TestImeGuard;

{ WO-20261031-IME-GUARD R1：检测三态（命中 / 未命中 / 键不存在）+ 指引文案 + 指引文件。
  注册表读取经 IUserProfileTipNamesReader 注入，测试不打真注册表（真实读取器仅做不抛异常的冒烟）。 }

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  uImeGuard;

type
  TFakeTipNamesReader = class(TInterfacedObject, IUserProfileTipNamesReader)
  private
    FNames: TArray<string>;
  public
    constructor Create(const ANames: TArray<string>);
    function ReadTipValueNames: TArray<string>;
  end;

  [TestFixture]
  TTestImeGuard = class
  public
    [Test]
    procedure Test_Detect_Hit_WhenValueNameContainsClsid;
    [Test]
    procedure Test_Detect_NoHit_WhenOnlyOtherImes;
    [Test]
    procedure Test_Detect_NoBlock_WhenKeyMissing;
    [Test]
    procedure Test_Detect_NoBlock_WhenReaderFails;
    [Test]
    procedure Test_Detect_IsCaseInsensitive;
    [Test]
    procedure Test_RealReader_Smoke_NoException;
    [Test]
    procedure Test_GuidanceText_ContainsRemovalStepsAndWorkOrderId;
    [Test]
    procedure Test_GuidanceFile_WrittenUtf8WithBom;
  end;

implementation

{ TFakeTipNamesReader }

constructor TFakeTipNamesReader.Create(const ANames: TArray<string>);
begin
  inherited Create;
  FNames := ANames;
end;

function TFakeTipNamesReader.ReadTipValueNames: TArray<string>;
begin
  Result := FNames;
end;

{ TTestImeGuard }

procedure TTestImeGuard.Test_Detect_Hit_WhenValueNameContainsClsid;
var
  LReader: IUserProfileTipNamesReader;
begin
  // 值名形如 0804:{5FD2D631-...}{F0575B84-...}（主控 H-013-1 实测的列表成员形态）
  LReader := TFakeTipNamesReader.Create([
    '0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}',
    '0804:{5FD2D631-CD1C-4BE8-83E4-285F63AA58F6}{F0575B84-C6B3-463A-A68F-AE1B06C6D431}']);
  Assert.IsTrue(TImeGuard.DetectBlockedTip(LReader), 'CLSID in value names must be detected');
end;

procedure TTestImeGuard.Test_Detect_NoHit_WhenOnlyOtherImes;
var
  LReader: IUserProfileTipNamesReader;
begin
  LReader := TFakeTipNamesReader.Create([
    '0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}']);
  Assert.IsFalse(TImeGuard.DetectBlockedTip(LReader), 'other IMEs must not trigger the guard');
end;

procedure TTestImeGuard.Test_Detect_NoBlock_WhenKeyMissing;
var
  LReader: IUserProfileTipNamesReader;
begin
  // 键不存在 → 读取器返回空数组 → 不拦截（工单 R1.1：查不到键 = 不拦截）
  LReader := TFakeTipNamesReader.Create([]);
  Assert.IsFalse(TImeGuard.DetectBlockedTip(LReader), 'missing key must degrade to no interception');
end;

procedure TTestImeGuard.Test_Detect_NoBlock_WhenReaderFails;
var
  LReader: IUserProfileTipNamesReader;
begin
  // 读取失败同键不存在：空数组 = 不拦截（禁止过度兜底）
  LReader := TFakeTipNamesReader.Create(nil);
  Assert.IsFalse(TImeGuard.DetectBlockedTip(LReader), 'failed read must degrade to no interception');
end;

procedure TTestImeGuard.Test_Detect_IsCaseInsensitive;
var
  LReader: IUserProfileTipNamesReader;
begin
  // 注册表值名的 CLSID 大小写在理论上是稳定的，但匹配不依赖它
  LReader := TFakeTipNamesReader.Create([
    '0804:{5fd2d631-cd1c-4be8-83e4-285f63aa58f6}{f0575b84-c6b3-463a-a68f-ae1b06c6d431}']);
  Assert.IsTrue(TImeGuard.DetectBlockedTip(LReader), 'match must be case-insensitive');
end;

procedure TTestImeGuard.Test_RealReader_Smoke_NoException;
begin
  // 真注册表读取器：不抛异常即过（内容随机器态变化，不作断言）
  Assert.WillNotRaise(
    procedure
    begin
      TImeGuard.DetectBlockedTip(TImeGuard.CreateDefaultReader);
    end);
end;

procedure TTestImeGuard.Test_GuidanceText_ContainsRemovalStepsAndWorkOrderId;
var
  LText: string;
begin
  LText := TImeGuard.BuildGuidanceText;
  // 工单 R2.3 文案要求：第三方缺陷 + 移除步骤 + 与版本无关声明 + 工单号
  Assert.Contains(LText, 'jpTSF.ime', 'must name the faulting module');
  Assert.Contains(LText, '极品输入法', 'must name the third-party IME');
  Assert.Contains(LText, '移除', 'must give the removal step');
  Assert.Contains(LText, '与 DeepSync 版本无关', 'must disclaim version relation');
  Assert.Contains(LText, 'WO-20261031-DeepSync-IME-GUARD', 'must carry the work order id');
end;

procedure TTestImeGuard.Test_GuidanceFile_WrittenUtf8WithBom;
var
  LDir, LPath: string;
begin
  LDir := TPath.Combine(TPath.GetTempPath, 'ImeGuard_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(LDir);
  try
    LPath := TImeGuard.WriteGuidanceFileTo(LDir);
    Assert.IsNotEmpty(LPath, 'guidance file must be written');
    Assert.IsTrue(TFile.Exists(LPath), 'guidance file must exist');
    var LBytes := TFile.ReadAllBytes(LPath);
    Assert.IsTrue(Length(LBytes) > 3, 'guidance file must not be empty');
    // UTF-8 BOM（EF BB BF），保证记事本按 UTF-8 渲染中文指引
    Assert.IsTrue((LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF),
      'guidance file must be UTF-8 with BOM');
    // 文案要素由 Test_GuidanceText 锁定（CLSID 是机器可读标识，不进用户文案）
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestImeGuard);

end.
