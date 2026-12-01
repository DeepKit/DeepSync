unit TestWindowsServiceHost;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestWindowsServiceHost = class
  public
    [Test]
    procedure ConsoleProcess_IsNotDispatchedAsWindowsService;

    [Test]
    procedure NilWork_IsRejectedWithoutDispatch;
  end;

implementation

uses
  System.SysUtils,
  Winapi.Windows,
  uWindowsServiceHost;

procedure TTestWindowsServiceHost.ConsoleProcess_IsNotDispatchedAsWindowsService;
var
  WorkExecuted: Boolean;
begin
  WorkExecuted := False;
  Assert.IsFalse(IsServiceContext,
    'A console process must not report a service context before dispatch');

  Assert.IsFalse(
    TryRunAsWindowsService(
      procedure(const AStopEvent: THandle; const AOnReady: TProc)
      begin
        WorkExecuted := True;
      end),
    'A console process must degrade to the console path (SCM dispatcher unavailable)');

  Assert.IsFalse(WorkExecuted,
    'Service work must not run when the SCM dispatcher is unavailable');
  Assert.IsFalse(IsServiceContext,
    'Service context must be cleared after the dispatcher declines the process');
end;

procedure TTestWindowsServiceHost.NilWork_IsRejectedWithoutDispatch;
begin
  Assert.IsFalse(TryRunAsWindowsService(nil),
    'A nil work body must be rejected instead of registering an empty service');
  Assert.IsFalse(IsServiceContext,
    'Rejecting nil work must not leave a service context behind');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestWindowsServiceHost);

end.
