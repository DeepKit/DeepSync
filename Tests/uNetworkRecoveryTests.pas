unit uNetworkRecoveryTests;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  uNetworkRecovery;

type
  [TestFixture]
  TNetworkRecoveryTests = class
  public
    [Test]
    procedure Test_IsNetworkPath_UNC;
    [Test]
    procedure Test_IsNetworkPath_Local;
    [Test]
    procedure Test_IsNetworkPath_MappedDrive;
    [Test]
    procedure Test_CheckPathAvailable_Local;
    [Test]
    procedure Test_CheckPathAvailable_Invalid;
    [Test]
    procedure Test_SingletonInstance;
    [Test]
    procedure Test_RecoveryCreation;
  end;

implementation

procedure TNetworkRecoveryTests.Test_IsNetworkPath_UNC;
var
  Mgr: TNetworkRecoveryManager;
begin
  Mgr := TNetworkRecoveryManager.Instance;
  
  Assert.IsTrue(Mgr.IsNetworkPath('\\server\share'), 'UNC path should be detected as network');
  Assert.IsTrue(Mgr.IsNetworkPath('\\192.168.1.100\folder'), 'UNC IP path should be detected as network');
end;

procedure TNetworkRecoveryTests.Test_IsNetworkPath_Local;
var
  Mgr: TNetworkRecoveryManager;
begin
  Mgr := TNetworkRecoveryManager.Instance;
  
  Assert.IsFalse(Mgr.IsNetworkPath('C:\Windows'), 'Local drive should not be detected as network');
  Assert.IsFalse(Mgr.IsNetworkPath('D:\Data'), 'Local drive should not be detected as network');
end;

procedure TNetworkRecoveryTests.Test_IsNetworkPath_MappedDrive;
var
  Mgr: TNetworkRecoveryManager;
begin
  Mgr := TNetworkRecoveryManager.Instance;
  
  // 注意：这个测试依赖于系统是否有映射的网络驱动器
  // Z: 通常用于测试映射驱动器
  // 如果系统有映射驱动器，应该被检测到
  
  // 这里我们只能测试方法不会崩溃
  var IsNetwork := Mgr.IsNetworkPath('Z:\Test');
  Assert.Pass('IsNetworkPath should handle mapped drive check without crashing');
end;

procedure TNetworkRecoveryTests.Test_CheckPathAvailable_Local;
var
  Recovery: TNetworkRecovery;
  TempDir: string;
begin
  TempDir := TPath.GetTempPath;
  Recovery := TNetworkRecovery.Create(TempDir);
  try
    Assert.IsTrue(Recovery.CheckPathAvailable, 'Local temp path should be available');
    Assert.AreEqual(0, Recovery.RetryCount, 'Retry count should be 0 for successful check');
  finally
    Recovery.Free;
  end;
end;

procedure TNetworkRecoveryTests.Test_CheckPathAvailable_Invalid;
var
  Recovery: TNetworkRecovery;
  InvalidPath: string;
begin
  InvalidPath := 'Z:\NonExistent\Path\That\Does\Not\Exist';
  Recovery := TNetworkRecovery.Create(InvalidPath);
  try
    Assert.IsFalse(Recovery.CheckPathAvailable, 'Invalid path should not be available');
  finally
    Recovery.Free;
  end;
end;

procedure TNetworkRecoveryTests.Test_SingletonInstance;
var
  Mgr1, Mgr2: TNetworkRecoveryManager;
begin
  Mgr1 := TNetworkRecoveryManager.Instance;
  Mgr2 := TNetworkRecoveryManager.Instance;
  
  Assert.IsNotNull(Mgr1, 'First instance should not be nil');
  Assert.IsNotNull(Mgr2, 'Second instance should not be nil');
  Assert.AreSame(Mgr1, Mgr2, 'Both instances should be the same (singleton)');
end;

procedure TNetworkRecoveryTests.Test_RecoveryCreation;
var
  Mgr: TNetworkRecoveryManager;
  Recovery1, Recovery2: TNetworkRecovery;
  TestPath: string;
begin
  Mgr := TNetworkRecoveryManager.Instance;
  TestPath := '\\test-server\share';
  
  Recovery1 := Mgr.GetOrCreateRecovery(TestPath);
  Assert.IsNotNull(Recovery1, 'First recovery should be created');
  
  Recovery2 := Mgr.GetOrCreateRecovery(TestPath);
  Assert.IsNotNull(Recovery2, 'Second recovery should be returned');
  Assert.AreSame(Recovery1, Recovery2, 'Should return same recovery for same path');
  
  // 不同路径应该创建不同的 Recovery
  var Recovery3 := Mgr.GetOrCreateRecovery('\\other-server\share');
  Assert.IsNotNull(Recovery3, 'Recovery for different path should be created');
  Assert.AreNotSame(Recovery1, Recovery3, 'Different paths should have different recoveries');
end;

initialization
  TDUnitX.RegisterTestFixture(TNetworkRecoveryTests);

end.
