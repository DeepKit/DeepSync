unit uWebDAVResumeTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.IOUtils, System.Classes,
  uWebDAVClient;

type
  [TestFixture]
  TWebDAVResumeTests = class
  private
    FConfig: TWebDAVConfig;
    FTestDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_ConfigDefaults_EnableResumeTrue;

    [Test]
    procedure Test_ConfigDefaults_ChunkSize4MB;

    [Test]
    procedure Test_ConfigDefaults_MaxResumeAge24Hours;

    [Test]
    procedure Test_TransferState_SaveAndLoad;

    [Test]
    procedure Test_TransferState_Clear;

    [Test]
    procedure Test_TransferState_CleanupExpired;

    [Test]
    procedure Test_TransferStateFile_PathHashing;
  end;

implementation

uses
  System.Hash, System.DateUtils;

{ TWebDAVResumeTests }

procedure TWebDAVResumeTests.Setup;
begin
  FConfig := TWebDAVConfig.Default;
  FConfig.BaseURL := 'http://localhost:8080';
  FTestDir := TPath.Combine(TPath.GetTempPath, 'syncLocal_webdav_resume_test');
  if not DirectoryExists(FTestDir) then
    ForceDirectories(FTestDir);
end;

procedure TWebDAVResumeTests.TearDown;
begin
  if DirectoryExists(FTestDir) then
    TDirectory.Delete(FTestDir, True);
end;

procedure TWebDAVResumeTests.Test_ConfigDefaults_EnableResumeTrue;
var
  Config: TWebDAVConfig;
begin
  Config := TWebDAVConfig.Default;
  Assert.IsTrue(Config.EnableResume, 'EnableResume should be True by default');
end;

procedure TWebDAVResumeTests.Test_ConfigDefaults_ChunkSize4MB;
var
  Config: TWebDAVConfig;
begin
  Config := TWebDAVConfig.Default;
  Assert.AreEqual(Int64(4 * 1024 * 1024), Config.ChunkSize, 'ChunkSize should be 4MB by default');
end;

procedure TWebDAVResumeTests.Test_ConfigDefaults_MaxResumeAge24Hours;
var
  Config: TWebDAVConfig;
begin
  Config := TWebDAVConfig.Default;
  Assert.AreEqual(24 * 60 * 60, Config.MaxResumeAge, 'MaxResumeAge should be 24 hours by default');
end;

procedure TWebDAVResumeTests.Test_TransferState_SaveAndLoad;
var
  Client: TWebDAVClient;
  SaveState, LoadState: TWebDAVTransferState;
  LocalPath, RemotePath: string;
begin
  Client := TWebDAVClient.Create(FConfig);
  try
    LocalPath := TPath.Combine(FTestDir, 'test_file.dat');
    RemotePath := '/remote/test_file.dat';

    // 创建并保存状态
    SaveState.LocalPath := LocalPath;
    SaveState.RemotePath := RemotePath;
    SaveState.BytesTransferred := 1024 * 1024; // 1MB
    SaveState.TotalSize := 10 * 1024 * 1024;   // 10MB
    SaveState.ETag := '"abc123"';
    SaveState.LastModified := Now;
    SaveState.IsUpload := False;

    Client.SaveTransferState(SaveState);

    // 加载状态
    LoadState := Client.GetTransferState(LocalPath, RemotePath, False);

    Assert.AreEqual(SaveState.BytesTransferred, LoadState.BytesTransferred, 'BytesTransferred mismatch');
    Assert.AreEqual(SaveState.TotalSize, LoadState.TotalSize, 'TotalSize mismatch');
    Assert.AreEqual(SaveState.ETag, LoadState.ETag, 'ETag mismatch');

    // 清理
    Client.ClearTransferState(LocalPath, RemotePath, False);
  finally
    Client.Free;
  end;
end;

procedure TWebDAVResumeTests.Test_TransferState_Clear;
var
  Client: TWebDAVClient;
  State, LoadState: TWebDAVTransferState;
  LocalPath, RemotePath: string;
begin
  Client := TWebDAVClient.Create(FConfig);
  try
    LocalPath := TPath.Combine(FTestDir, 'clear_test.dat');
    RemotePath := '/remote/clear_test.dat';

    // 保存状态
    State.LocalPath := LocalPath;
    State.RemotePath := RemotePath;
    State.BytesTransferred := 500;
    State.IsUpload := True;

    Client.SaveTransferState(State);

    // 验证已保存
    LoadState := Client.GetTransferState(LocalPath, RemotePath, True);
    Assert.AreEqual(Int64(500), LoadState.BytesTransferred, 'State should be saved');

    // 清理
    Client.ClearTransferState(LocalPath, RemotePath, True);

    // 验证已清理
    LoadState := Client.GetTransferState(LocalPath, RemotePath, True);
    Assert.AreEqual(Int64(0), LoadState.BytesTransferred, 'State should be cleared');
  finally
    Client.Free;
  end;
end;

procedure TWebDAVResumeTests.Test_TransferState_CleanupExpired;
var
  Client: TWebDAVClient;
  Config: TWebDAVConfig;
  State: TWebDAVTransferState;
  LocalPath, RemotePath: string;
begin
  // 设置较短的过期时间（1秒）用于测试
  Config := TWebDAVConfig.Default;
  Config.BaseURL := 'http://localhost:8080';
  Config.MaxResumeAge := 1; // 1 秒

  Client := TWebDAVClient.Create(Config);
  try
    LocalPath := TPath.Combine(FTestDir, 'expired_test.dat');
    RemotePath := '/remote/expired_test.dat';

    // 保存状态
    State.LocalPath := LocalPath;
    State.RemotePath := RemotePath;
    State.BytesTransferred := 100;
    State.IsUpload := False;

    Client.SaveTransferState(State);

    // 等待状态过期
    Sleep(1500); // 等待 1.5 秒

    // 清理过期状态
    Client.CleanupExpiredStates;

    // 验证已被清理
    var LoadState := Client.GetTransferState(LocalPath, RemotePath, False);
    Assert.AreEqual(Int64(0), LoadState.BytesTransferred, 'Expired state should be cleaned up');
  finally
    Client.Free;
  end;
end;

procedure TWebDAVResumeTests.Test_TransferStateFile_PathHashing;
var
  Hash1, Hash2: string;
  Key1, Key2: string;
begin
  // 测试相同路径生成相同的哈希
  Key1 := 'C:\test\file.dat|/remote/file.dat|True';
  Key2 := 'C:\test\file.dat|/remote/file.dat|True';
  Hash1 := THashMD5.GetHashString(Key1);
  Hash2 := THashMD5.GetHashString(Key2);
  Assert.AreEqual(Hash1, Hash2, 'Same paths should generate same hash');

  // 测试不同路径生成不同的哈希
  Key2 := 'C:\test\other.dat|/remote/other.dat|True';
  Hash2 := THashMD5.GetHashString(Key2);
  Assert.AreNotEqual(Hash1, Hash2, 'Different paths should generate different hash');

  // 测试上传/下载区分
  Key1 := 'C:\test\file.dat|/remote/file.dat|True';  // Upload
  Key2 := 'C:\test\file.dat|/remote/file.dat|False'; // Download
  Hash1 := THashMD5.GetHashString(Key1);
  Hash2 := THashMD5.GetHashString(Key2);
  Assert.AreNotEqual(Hash1, Hash2, 'Upload and download should have different hash');
end;

initialization
  TDUnitX.RegisterTestFixture(TWebDAVResumeTests);

end.
