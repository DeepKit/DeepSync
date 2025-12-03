unit uExceptionHandlerTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils, uExceptionHandler;

type
  [TestFixture]
  TExceptionHandlerTests = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestESyncLocalExceptionCreate;
    
    [Test]
    procedure TestESyncLocalExceptionGetFullMessage;
    
    [Test]
    procedure TestSpecificExceptionTypes;
    
    [Test]
    procedure TestExceptionHandlerSafeExecute;
    
    [Test]
    procedure TestExceptionHandlerClassify;
    
    [Test]
    procedure TestIsRetryable;
    
    [Test]
    procedure TestGetRetryDelay;
    
    [Test]
    procedure TestExceptionWrap;
  end;

implementation

{ TExceptionHandlerTests }

procedure TExceptionHandlerTests.Setup;
begin
  // 重置异常处理器状态
  ExceptionHandler.LogExceptions := False; // 测试时不记录日志
end;

procedure TExceptionHandlerTests.TearDown;
begin
  ExceptionHandler.LogExceptions := True;
end;

procedure TExceptionHandlerTests.TestESyncLocalExceptionCreate;
var
  E: ESyncLocalException;
begin
  E := ESyncLocalException.Create('Test message', ecIO, esError, 123);
  try
    Assert.AreEqual('Test message', E.Message);
    Assert.AreEqual(ecIO, E.Category);
    Assert.AreEqual(esError, E.Severity);
    Assert.AreEqual(123, E.ErrorCode);
    Assert.IsTrue(E.Timestamp > 0);
  finally
    E.Free;
  end;
end;

procedure TExceptionHandlerTests.TestESyncLocalExceptionGetFullMessage;
var
  E: ESyncLocalException;
  FullMsg: string;
begin
  E := ESyncLocalException.Create('Test error', 'TestContext', ecNetwork, esWarning, 500);
  try
    FullMsg := E.GetFullMessage;
    Assert.Contains(FullMsg, '[Warning]');
    Assert.Contains(FullMsg, '[Network]');
    Assert.Contains(FullMsg, 'Test error');
    Assert.Contains(FullMsg, 'TestContext');
    Assert.Contains(FullMsg, '500');
  finally
    E.Free;
  end;
end;

procedure TExceptionHandlerTests.TestSpecificExceptionTypes;
var
  E: ESyncLocalException;
begin
  // Test EIOException
  E := EIOException.Create('IO error', 5);
  try
    Assert.AreEqual(ecIO, E.Category);
    Assert.AreEqual(esError, E.Severity);
    Assert.AreEqual(5, E.ErrorCode);
  finally
    E.Free;
  end;
  
  // Test EDatabaseException
  E := EDatabaseException.Create('DB error');
  try
    Assert.AreEqual(ecDatabase, E.Category);
  finally
    E.Free;
  end;
  
  // Test ENetworkException
  E := ENetworkException.Create('Network error');
  try
    Assert.AreEqual(ecNetwork, E.Category);
  finally
    E.Free;
  end;
  
  // Test ESecurityException
  E := ESecurityException.Create('Security error');
  try
    Assert.AreEqual(ecSecurity, E.Category);
    Assert.AreEqual(esCritical, E.Severity);
  finally
    E.Free;
  end;
  
  // Test EValidationException
  E := EValidationException.Create('Validation error');
  try
    Assert.AreEqual(ecValidation, E.Category);
    Assert.AreEqual(esWarning, E.Severity);
  finally
    E.Free;
  end;
  
  // Test ECancelledException
  E := ECancelledException.Create;
  try
    Assert.AreEqual(ecCancelled, E.Category);
    Assert.AreEqual(esInfo, E.Severity);
  finally
    E.Free;
  end;
end;

procedure TExceptionHandlerTests.TestExceptionHandlerSafeExecute;
var
  Executed: Boolean;
  Result: Integer;
begin
  // Test successful execution
  Executed := False;
  Assert.IsTrue(ExceptionHandler.SafeExecute(
    procedure
    begin
      Executed := True;
    end));
  Assert.IsTrue(Executed);
  
  // Test failed execution
  Assert.IsFalse(ExceptionHandler.SafeExecute(
    procedure
    begin
      raise Exception.Create('Test exception');
    end));
    
  // Test SafeExecute with return value (using class method)
  Result := ExceptionHandler.SafeExecute<Integer>(
    function: Integer
    begin
      Result := 42;
    end, -1);
  Assert.AreEqual(42, Result);
  
  // Test SafeExecute with exception returns default
  Result := ExceptionHandler.SafeExecute<Integer>(
    function: Integer
    begin
      raise Exception.Create('Test');
    end, -1);
  Assert.AreEqual(-1, Result);
end;

procedure TExceptionHandlerTests.TestExceptionHandlerClassify;
var
  Action: TExceptionAction;
begin
  // Network exception
  try
    raise ENetworkException.Create('Network error');
  except
    on E: Exception do
    begin
      Action := ExceptionHandler.Handle(E, 'Test');
      Assert.AreEqual(eaRetry, Action); // Network is retryable
    end;
  end;
  
  // Cancelled exception
  try
    raise ECancelledException.Create;
  except
    on E: Exception do
    begin
      Action := ExceptionHandler.Handle(E, 'Test');
      Assert.AreEqual(eaAbort, Action);
    end;
  end;
  
  // Validation exception
  try
    raise EValidationException.Create('Invalid');
  except
    on E: Exception do
    begin
      Action := ExceptionHandler.Handle(E, 'Test');
      Assert.AreEqual(eaSkip, Action);
    end;
  end;
end;

procedure TExceptionHandlerTests.TestIsRetryable;
begin
  // Network exception is retryable
  try
    raise ENetworkException.Create('Network error');
  except
    on E: Exception do
      Assert.IsTrue(ExceptionHandler.IsRetryable(E));
  end;
  
  // IO exception is retryable
  try
    raise EIOException.Create('IO error');
  except
    on E: Exception do
      Assert.IsTrue(ExceptionHandler.IsRetryable(E));
  end;
  
  // Timeout exception is retryable
  try
    raise ETimeoutException.Create('Timeout', 5000);
  except
    on E: Exception do
      Assert.IsTrue(ExceptionHandler.IsRetryable(E));
  end;
  
  // Validation exception is not retryable
  try
    raise EValidationException.Create('Invalid');
  except
    on E: Exception do
      Assert.IsFalse(ExceptionHandler.IsRetryable(E));
  end;
  
  // Permission exception is not retryable
  try
    raise EPermissionException.Create('Denied');
  except
    on E: Exception do
      Assert.IsFalse(ExceptionHandler.IsRetryable(E));
  end;
end;

procedure TExceptionHandlerTests.TestGetRetryDelay;
var
  Delay1, Delay2, Delay3: Integer;
begin
  try
    raise ENetworkException.Create('Network error');
  except
    on E: Exception do
    begin
      Delay1 := ExceptionHandler.GetRetryDelay(E, 1);
      Delay2 := ExceptionHandler.GetRetryDelay(E, 2);
      Delay3 := ExceptionHandler.GetRetryDelay(E, 3);
      
      // Exponential backoff
      Assert.IsTrue(Delay2 > Delay1, 'Delay should increase');
      Assert.IsTrue(Delay3 > Delay2, 'Delay should increase');
      Assert.IsTrue(Delay3 <= 60000, 'Max delay is 60 seconds');
    end;
  end;
end;

procedure TExceptionHandlerTests.TestExceptionWrap;
var
  Original: Exception;
  Wrapped: ESyncLocalException;
begin
  Original := Exception.Create('Original error');
  try
    Wrapped := ExceptionHandler.Wrap(Original, ecIO, 'Test context');
    try
      Assert.AreEqual(ecIO, Wrapped.Category);
      Assert.AreEqual('Original error', Wrapped.Message);
      Assert.AreSame(Original, Wrapped.InnerException);
    finally
      Wrapped.Free;
    end;
  finally
    // Original is now owned by Wrapped, don't free
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TExceptionHandlerTests);

end.
