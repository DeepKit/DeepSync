unit uSecureStringTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils, uSecureString;

type
  [TestFixture]
  TSecureStringTests = class
  public
    [Test]
    procedure Test_TSecureString_CreateEmpty;
    
    [Test]
    procedure Test_TSecureString_SetGetValue;
    
    [Test]
    procedure Test_TSecureString_Clear;
    
    [Test]
    procedure Test_TSecureString_UnicodeSupport;
    
    [Test]
    procedure Test_TSecureString_LongString;
    
    [Test]
    procedure Test_TSecureStringValue_Basic;
    
    [Test]
    procedure Test_TSecureStringValue_ImplicitConversion;
    
    [Test]
    procedure Test_TSecureStringValue_Clear;
    
    [Test]
    procedure Test_SecureZeroString;
    
    [Test]
    procedure Test_SecureZeroBytes;
  end;

implementation

{ TSecureStringTests }

procedure TSecureStringTests.Test_TSecureString_CreateEmpty;
var
  SecStr: TSecureString;
begin
  SecStr := TSecureString.Create;
  try
    Assert.IsTrue(SecStr.IsEmpty, 'New TSecureString should be empty');
    Assert.AreEqual(0, SecStr.Length, 'Length should be 0');
    Assert.AreEqual('', SecStr.GetValue, 'GetValue should return empty string');
  finally
    SecStr.Free;
  end;
end;

procedure TSecureStringTests.Test_TSecureString_SetGetValue;
var
  SecStr: TSecureString;
  TestValue: string;
begin
  TestValue := 'MySecretPassword123!@#';
  
  SecStr := TSecureString.Create;
  try
    SecStr.SetValue(TestValue);
    
    Assert.IsFalse(SecStr.IsEmpty, 'Should not be empty after SetValue');
    Assert.AreEqual(TestValue, SecStr.GetValue, 'GetValue should return original value');
    
    // Multiple gets should return same value
    Assert.AreEqual(TestValue, SecStr.GetValue, 'Second GetValue should return same value');
  finally
    SecStr.Free;
  end;
end;

procedure TSecureStringTests.Test_TSecureString_Clear;
var
  SecStr: TSecureString;
begin
  SecStr := TSecureString.Create('TestPassword');
  try
    Assert.IsFalse(SecStr.IsEmpty, 'Should not be empty initially');
    
    SecStr.Clear;
    
    Assert.IsTrue(SecStr.IsEmpty, 'Should be empty after Clear');
    Assert.AreEqual('', SecStr.GetValue, 'GetValue should return empty after Clear');
  finally
    SecStr.Free;
  end;
end;

procedure TSecureStringTests.Test_TSecureString_UnicodeSupport;
var
  SecStr: TSecureString;
  TestValue: string;
begin
  // Test with Unicode characters (Chinese, emoji, etc.)
  TestValue := '密码Password123你好🔐';
  
  SecStr := TSecureString.Create(TestValue);
  try
    Assert.AreEqual(TestValue, SecStr.GetValue, 'Should handle Unicode correctly');
  finally
    SecStr.Free;
  end;
end;

procedure TSecureStringTests.Test_TSecureString_LongString;
var
  SecStr: TSecureString;
  TestValue: string;
  I: Integer;
begin
  // Create a long string (1000 characters)
  TestValue := '';
  for I := 1 to 100 do
    TestValue := TestValue + 'LongPassword123!';
  
  SecStr := TSecureString.Create(TestValue);
  try
    Assert.AreEqual(TestValue, SecStr.GetValue, 'Should handle long strings correctly');
    Assert.AreEqual(1600, System.Length(TestValue), 'Test value should be 1600 chars');
  finally
    SecStr.Free;
  end;
end;

procedure TSecureStringTests.Test_TSecureStringValue_Basic;
var
  SecVal: TSecureStringValue;
  TestValue: string;
begin
  TestValue := 'RecordBasedPassword';
  
  SecVal := TSecureStringValue.Create(TestValue);
  try
    Assert.IsFalse(SecVal.IsEmpty, 'Should not be empty');
    Assert.AreEqual(TestValue, SecVal.GetValue, 'Should return original value');
  finally
    SecVal.Clear;
  end;
end;

procedure TSecureStringTests.Test_TSecureStringValue_ImplicitConversion;
var
  SecVal: TSecureStringValue;
  PlainStr: string;
  TestValue: string;
begin
  TestValue := 'ImplicitTest123';
  
  // Implicit from string
  SecVal := TestValue;
  Assert.AreEqual(TestValue, SecVal.GetValue, 'Implicit from string should work');
  
  // Implicit to string
  PlainStr := SecVal;
  Assert.AreEqual(TestValue, PlainStr, 'Implicit to string should work');
  
  SecVal.Clear;
end;

procedure TSecureStringTests.Test_TSecureStringValue_Clear;
var
  SecVal: TSecureStringValue;
begin
  SecVal := TSecureStringValue.Create('ClearTest');
  
  Assert.IsFalse(SecVal.IsEmpty, 'Should not be empty initially');
  
  SecVal.Clear;
  
  Assert.IsTrue(SecVal.IsEmpty, 'Should be empty after Clear');
  Assert.AreEqual('', SecVal.GetValue, 'GetValue should return empty after Clear');
end;

procedure TSecureStringTests.Test_SecureZeroString;
var
  TestStr: string;
begin
  // 创建唯一字符串副本（避免字符串常量优化问题）
  TestStr := 'SensitiveData';
  TestStr := TestStr + IntToStr(123);
  UniqueString(TestStr);
  
  SecureZeroString(TestStr);
  
  Assert.AreEqual('', TestStr, 'String should be empty after SecureZeroString');
end;

procedure TSecureStringTests.Test_SecureZeroBytes;
var
  TestBytes: TBytes;
  I: Integer;
begin
  SetLength(TestBytes, 10);
  for I := 0 to 9 do
    TestBytes[I] := Byte(I + 65); // A, B, C, ...
  
  SecureZeroBytes(TestBytes);
  
  Assert.AreEqual(Integer(0), Integer(System.Length(TestBytes)), 'Bytes should be empty after SecureZeroBytes');
end;

initialization
  TDUnitX.RegisterTestFixture(TSecureStringTests);

end.
