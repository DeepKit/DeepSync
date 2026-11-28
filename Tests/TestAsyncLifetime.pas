unit TestAsyncLifetime;

interface

uses
  System.Classes, System.SyncObjs, System.SysUtils,
  DUnitX.TestFramework, uAsyncLifetime;

type
  [TestFixture]
  TTestAsyncLifetime = class
  public
    [Test]
    procedure Test_TryAcquire_RejectsAfterDetach;
    [Test]
    procedure Test_Queue_RunsOnMainThreadOnlyAfterPump;
    [Test]
    procedure Test_Queue_SkipsCallbackAfterDetach;
    [Test]
    procedure Test_QueueDelayed_SkipsCallbackAfterDetach;
    [Test]
    procedure Test_Queue_RejectedCallbackStillReleasesPayload;
    [Test]
    procedure Test_ConcurrentReleaseAllowsDetach;
  end;

implementation

procedure TTestAsyncLifetime.Test_TryAcquire_RejectsAfterDetach;
var
  Owner, Acquired: TObject;
  Lifetime: IAsyncLifetime;
begin
  Owner := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  try
    Assert.IsTrue(Lifetime.TryAcquire(Acquired));
    Assert.AreSame(Owner, Acquired);
    Lifetime.Release;
    Lifetime.Detach;
    Assert.IsFalse(Lifetime.TryAcquire(Acquired));
    Assert.IsNull(Acquired);
  finally
    Lifetime := nil;
    Owner.Free;
  end;
end;

procedure TTestAsyncLifetime.Test_Queue_RunsOnMainThreadOnlyAfterPump;
var
  Owner: TObject;
  Lifetime: IAsyncLifetime;
  MainThreadID: TThreadID;
  CallbackThreadID: TThreadID;
  Called: Boolean;
begin
  Owner := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  MainThreadID := TThread.CurrentThread.ThreadID;
  CallbackThreadID := 0;
  Called := False;
  try
    TAsyncLifetime.Queue(Lifetime,
      procedure(AOwner: TObject)
      begin
        Called := True;
        CallbackThreadID := TThread.CurrentThread.ThreadID;
      end);
    Assert.IsFalse(Called);
    CheckSynchronize(1000);
    Assert.IsTrue(Called);
    Assert.AreEqual(MainThreadID, CallbackThreadID);
  finally
    Lifetime := nil;
    Owner.Free;
  end;
end;

procedure TTestAsyncLifetime.Test_Queue_SkipsCallbackAfterDetach;
var
  Owner: TObject;
  Lifetime: IAsyncLifetime;
  Called: Boolean;
begin
  Owner := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  Called := False;
  try
    TAsyncLifetime.Queue(Lifetime,
      procedure(AOwner: TObject)
      begin
        Called := True;
      end);
    Lifetime.Detach;
    CheckSynchronize(1000);
    Assert.IsFalse(Called);
  finally
    Lifetime := nil;
    Owner.Free;
  end;
end;

procedure TTestAsyncLifetime.Test_QueueDelayed_SkipsCallbackAfterDetach;
var
  Owner: TObject;
  Lifetime: IAsyncLifetime;
  Called: Boolean;
  Done: TEvent;
begin
  Owner := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  Called := False;
  Done := TEvent.Create;
  try
    TAsyncLifetime.QueueDelayed(20, Lifetime,
      procedure(AOwner: TObject)
      begin
        Called := True;
        Done.SetEvent;
      end);
    Lifetime.Detach;
    Done.WaitFor(500);
    CheckSynchronize(1000);
    Assert.IsFalse(Called);
  finally
    Done.Free;
    Lifetime := nil;
    Owner.Free;
  end;
end;

procedure TTestAsyncLifetime.Test_Queue_RejectedCallbackStillReleasesPayload;
var
  Owner, Payload: TObject;
  Lifetime: IAsyncLifetime;
begin
  Owner := TObject.Create;
  Payload := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  try
    TAsyncLifetime.Queue(Lifetime,
      procedure(AOwner: TObject)
      begin
        Payload.Free;
      end);
    Lifetime.Detach;
    CheckSynchronize(1000);
  finally
    Payload.Free;
    Lifetime := nil;
    Owner.Free;
  end;
end;

procedure TTestAsyncLifetime.Test_ConcurrentReleaseAllowsDetach;
var
  Owner: TObject;
  Lifetime: IAsyncLifetime;
  Acquired: TEvent;
  Finish: TEvent;
  Worker: TThread;
begin
  Owner := TObject.Create;
  Lifetime := TAsyncLifetime.Create(Owner);
  Acquired := TEvent.Create;
  Finish := TEvent.Create;
  Worker := TThread.CreateAnonymousThread(
    procedure
    var
      LeaseOwner: TObject;
    begin
      if Lifetime.TryAcquire(LeaseOwner) then
      begin
        Acquired.SetEvent;
        Finish.WaitFor(1000);
        Lifetime.Release;
      end;
    end);
  Worker.FreeOnTerminate := False;
  try
    Worker.Start;
    Assert.AreEqual(wrSignaled, Acquired.WaitFor(1000));
    Worker.WaitFor;
    FreeAndNil(Worker);
    Finish.SetEvent;
    Worker := TThread.CreateAnonymousThread(
      procedure
      begin
        Lifetime.Detach;
      end);
    Worker.FreeOnTerminate := False;
    Worker.Start;
    Worker.WaitFor;
  finally
    Finish.SetEvent;
    if Assigned(Worker) then
    begin
      Worker.WaitFor;
      Worker.Free;
      Worker := nil;
    end;
    Finish.Free;
    Acquired.Free;
    Lifetime := nil;
    Owner.Free;
  end;
end;

end.
