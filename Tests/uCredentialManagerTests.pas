unit uCredentialManagerTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils, uCredentialManager;

type
  [TestFixture]
  TCredentialManagerTests = class
  private
    const TEST_TARGET = 'syncLocal_test_credential';
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestSaveAndLoadCredential;
    
    [Test]
    procedure TestCredentialExists;
    
    [Test]
    procedure TestDeleteCredential;
    
    [Test]
    procedure TestNetworkCredentialHelpers;
    
    [Test]
    procedure TestGetFullUserName;
    
    [Test]
    procedure TestEmptyCredential;
  end;

implementation

{ TCredentialManagerTests }

procedure TCredentialManagerTests.Setup;
begin
  // 清理测试凭据
  TCredentialManager.DeleteCredential(TEST_TARGET);
end;

procedure TCredentialManagerTests.TearDown;
begin
  // 清理测试凭据
  TCredentialManager.DeleteCredential(TEST_TARGET);
end;

procedure TCredentialManagerTests.TestSaveAndLoadCredential;
var
  SaveCred, LoadCred: TNetworkCredential;
  Saved, Loaded: Boolean;
begin
  // 准备测试凭据
  SaveCred.TargetName := TEST_TARGET;
  SaveCred.UserName := 'testuser';
  SaveCred.Password := 'testpassword123';
  SaveCred.Domain := 'TESTDOMAIN';
  SaveCred.Comment := 'Test credential';
  
  // 保存
  Saved := TCredentialManager.SaveCredential(SaveCred);
  Assert.IsTrue(Saved, 'Failed to save credential');
  
  // 加载
  Loaded := TCredentialManager.LoadCredential(TEST_TARGET, LoadCred);
  Assert.IsTrue(Loaded, 'Failed to load credential');
  
  // 验证
  Assert.AreEqual('testuser', LoadCred.UserName, 'Username mismatch');
  Assert.AreEqual('testpassword123', LoadCred.Password, 'Password mismatch');
  Assert.AreEqual('TESTDOMAIN', LoadCred.Domain, 'Domain mismatch');
end;

procedure TCredentialManagerTests.TestCredentialExists;
var
  Cred: TNetworkCredential;
begin
  // 初始状态不存在
  Assert.IsFalse(TCredentialManager.CredentialExists(TEST_TARGET), 
    'Credential should not exist initially');
  
  // 保存后应该存在
  Cred.TargetName := TEST_TARGET;
  Cred.UserName := 'testuser';
  Cred.Password := 'testpass';
  Cred.Domain := '';
  Cred.Comment := '';
  
  TCredentialManager.SaveCredential(Cred);
  
  Assert.IsTrue(TCredentialManager.CredentialExists(TEST_TARGET),
    'Credential should exist after save');
end;

procedure TCredentialManagerTests.TestDeleteCredential;
var
  Cred: TNetworkCredential;
begin
  // 先保存
  Cred.TargetName := TEST_TARGET;
  Cred.UserName := 'testuser';
  Cred.Password := 'testpass';
  Cred.Domain := '';
  Cred.Comment := '';
  
  TCredentialManager.SaveCredential(Cred);
  Assert.IsTrue(TCredentialManager.CredentialExists(TEST_TARGET));
  
  // 删除
  Assert.IsTrue(TCredentialManager.DeleteCredential(TEST_TARGET),
    'Failed to delete credential');
  
  // 验证已删除
  Assert.IsFalse(TCredentialManager.CredentialExists(TEST_TARGET),
    'Credential should not exist after delete');
end;

procedure TCredentialManagerTests.TestNetworkCredentialHelpers;
var
  UserName, Password: string;
const
  TestPath = '\\testserver\testshare';
begin
  // 保存网络凭据
  Assert.IsTrue(
    TCredentialManager.SaveNetworkCredential(TestPath, 'netuser', 'netpass', 'NETDOMAIN'),
    'Failed to save network credential');
  
  try
    // 获取网络凭据
    Assert.IsTrue(
      TCredentialManager.GetNetworkCredential(TestPath, UserName, Password),
      'Failed to get network credential');
    
    Assert.AreEqual('NETDOMAIN\netuser', UserName, 'Username mismatch');
    Assert.AreEqual('netpass', Password, 'Password mismatch');
  finally
    // 清理
    TCredentialManager.DeleteNetworkCredential(TestPath);
  end;
end;

procedure TCredentialManagerTests.TestGetFullUserName;
var
  Cred: TNetworkCredential;
begin
  // 无域名
  Cred.UserName := 'user1';
  Cred.Domain := '';
  Assert.AreEqual('user1', Cred.GetFullUserName);
  
  // 有域名
  Cred.UserName := 'user2';
  Cred.Domain := 'DOMAIN';
  Assert.AreEqual('DOMAIN\user2', Cred.GetFullUserName);
end;

procedure TCredentialManagerTests.TestEmptyCredential;
var
  Cred: TNetworkCredential;
  LoadCred: TNetworkCredential;
begin
  // 空目标名应该失败
  Cred.TargetName := '';
  Cred.UserName := 'user';
  Cred.Password := 'pass';
  Assert.IsFalse(TCredentialManager.SaveCredential(Cred),
    'Should fail with empty target');
  
  // 空用户名应该失败
  Cred.TargetName := TEST_TARGET;
  Cred.UserName := '';
  Assert.IsFalse(TCredentialManager.SaveCredential(Cred),
    'Should fail with empty username');
    
  // 加载不存在的凭据应该失败
  Assert.IsFalse(TCredentialManager.LoadCredential('nonexistent_target', LoadCred),
    'Should fail loading nonexistent credential');
end;

initialization
  TDUnitX.RegisterTestFixture(TCredentialManagerTests);

end.
