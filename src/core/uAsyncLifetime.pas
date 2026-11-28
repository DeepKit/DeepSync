unit uAsyncLifetime;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs;

type
  TAsyncLifetimePredicate = reference to function: Boolean;
  TAsyncOwnerProc = reference to procedure(AOwner: TObject);
  TAsyncProc = reference to procedure;
  TAsyncPayloadProc = reference to procedure(AOwner: TObject;
    APayload: TObject);
  TAsyncPayloadCleanup = reference to procedure(AOwner: TObject;
    APayload: TObject);

  IAsyncLifetime = interface
    ['{4D6750C1-DB73-46F2-A3D2-5F9B86AC781B}']
    procedure Detach;
    function TryAcquire(out AOwner: TObject): Boolean;
    procedure Release;
  end;

  { 单飞（in-flight）闸门：与 IAsyncLifetime 配对使用。宿主窗体销毁后，异步回调
    再也拿不到 owner，但闸门必须仍然能被释放——否则一次被丢弃的调度会把后续
    刷新永久挡在门外。把它做成引用计数的独立对象，由在途载荷（payload）持有并
    在析构时 Finish，释放动作就与 owner 是否存在完全无关。
    每个实例只允许被一个在途操作持有：重复 Finish 会把别人的闸门一起清零，
    所以持有方必须"TryBegin 成功 → 立刻交给载荷 → 载荷析构 Finish"。 }
  IAsyncInFlight = interface
    ['{B8F3A6E2-4C1D-4A75-9E6B-2D0C7A54F831}']
    function TryBegin: Boolean;
    procedure Finish;
    function Active: Boolean;
  end;

  TAsyncInFlight = class(TInterfacedObject, IAsyncInFlight)
  private
    FValue: Integer;
  public
    function TryBegin: Boolean;
    procedure Finish;
    function Active: Boolean;
  end;

  TAsyncLifetime = class(TInterfacedObject, IAsyncLifetime)
  private
    FOwner: TObject;
    FIsAlive: TAsyncLifetimePredicate;
    FDetached: Boolean;
    FActiveCount: Integer;
  public
    constructor Create(AOwner: TObject;
      const AIsAlive: TAsyncLifetimePredicate = nil);
    procedure Detach;
    function TryAcquire(out AOwner: TObject): Boolean;
    procedure Release;
    class procedure Queue(const ALifetime: IAsyncLifetime;
      const AAction: TAsyncOwnerProc);
    { 回调体不引用 owner（闭包已捕获宿主自身）时的闸门版本：仍然走 ForceQueue，
      仍然要求 TryAcquire 成功，只是不把 owner 传进回调。 }
    class procedure QueueGuarded(const ALifetime: IAsyncLifetime;
      const AProc: TAsyncProc);
    class procedure QueuePayload(const ALifetime: IAsyncLifetime;
      APayload: TObject; const AAction: TAsyncPayloadProc;
      const ACleanup: TAsyncPayloadCleanup);
    class procedure QueueDelayed(ADelayMs: Cardinal;
      const ALifetime: IAsyncLifetime; const AAction: TAsyncOwnerProc);
    class procedure QueuePayloadDelayed(ADelayMs: Cardinal;
      const ALifetime: IAsyncLifetime; APayload: TObject;
      const AAction: TAsyncPayloadProc;
      const ACleanup: TAsyncPayloadCleanup);
  end;

implementation

function TAsyncInFlight.TryBegin: Boolean;
begin
  Result := TInterlocked.CompareExchange(FValue, 1, 0) = 0;
end;

procedure TAsyncInFlight.Finish;
begin
  TInterlocked.Exchange(FValue, 0);
end;

function TAsyncInFlight.Active: Boolean;
begin
  Result := TInterlocked.CompareExchange(FValue, 0, 0) <> 0;
end;

constructor TAsyncLifetime.Create(AOwner: TObject;
  const AIsAlive: TAsyncLifetimePredicate);
begin
  inherited Create;
  FOwner := AOwner;
  FIsAlive := AIsAlive;
end;

procedure TAsyncLifetime.Detach;
begin
  TMonitor.Enter(Self);
  try
    if FDetached then
      Exit;
    FDetached := True;
    FIsAlive := nil;
    while FActiveCount > 0 do
      TMonitor.Wait(Self, INFINITE);
    FOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

function TAsyncLifetime.TryAcquire(out AOwner: TObject): Boolean;
begin
  TMonitor.Enter(Self);
  try
    Result := not FDetached and Assigned(FOwner);
    if Result and Assigned(FIsAlive) then
      Result := FIsAlive;
    if Result then
    begin
      AOwner := FOwner;
      Inc(FActiveCount);
    end
    else
      AOwner := nil;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TAsyncLifetime.Release;
begin
  TMonitor.Enter(Self);
  try
    Dec(FActiveCount);
    if FActiveCount = 0 then
      TMonitor.PulseAll(Self);
  finally
    TMonitor.Exit(Self);
  end;
end;

class procedure TAsyncLifetime.Queue(const ALifetime: IAsyncLifetime;
  const AAction: TAsyncOwnerProc);
begin
  if not Assigned(ALifetime) or not Assigned(AAction) then
    Exit;

  TThread.ForceQueue(nil,
    procedure
    var
      Owner: TObject;
    begin
      if not ALifetime.TryAcquire(Owner) then
        Exit;
      try
        AAction(Owner);
      finally
        ALifetime.Release;
      end;
    end);
end;

class procedure TAsyncLifetime.QueueGuarded(const ALifetime: IAsyncLifetime;
  const AProc: TAsyncProc);
begin
  if not Assigned(ALifetime) or not Assigned(AProc) then
    Exit;

  TThread.ForceQueue(nil,
    procedure
    var
      Owner: TObject;
    begin
      if not ALifetime.TryAcquire(Owner) then
        Exit;
      try
        AProc;
      finally
        ALifetime.Release;
      end;
    end);
end;

class procedure TAsyncLifetime.QueuePayload(const ALifetime: IAsyncLifetime;
  APayload: TObject; const AAction: TAsyncPayloadProc;
  const ACleanup: TAsyncPayloadCleanup);
begin
  if not Assigned(ALifetime) then
  begin
    if Assigned(APayload) and Assigned(ACleanup) then
      ACleanup(nil, APayload);
    Exit;
  end;
  if not Assigned(AAction) then
  begin
    if Assigned(APayload) and Assigned(ACleanup) then
      ACleanup(nil, APayload);
    Exit;
  end;

  TThread.ForceQueue(nil,
    procedure
    var
      Owner: TObject;
    begin
      if not ALifetime.TryAcquire(Owner) then
      begin
        if Assigned(APayload) and Assigned(ACleanup) then
          ACleanup(nil, APayload);
        Exit;
      end;
      try
        AAction(Owner, APayload);
      finally
        ALifetime.Release;
        if Assigned(APayload) and Assigned(ACleanup) then
          ACleanup(Owner, APayload);
      end;
    end);
end;

class procedure TAsyncLifetime.QueueDelayed(ADelayMs: Cardinal;
  const ALifetime: IAsyncLifetime; const AAction: TAsyncOwnerProc);
begin
  if not Assigned(ALifetime) or not Assigned(AAction) then
    Exit;

  TThread.CreateAnonymousThread(
    procedure
    begin
      if ADelayMs > 0 then
        Sleep(ADelayMs);
      Queue(ALifetime, AAction);
    end).Start;
end;

class procedure TAsyncLifetime.QueuePayloadDelayed(ADelayMs: Cardinal;
  const ALifetime: IAsyncLifetime; APayload: TObject;
  const AAction: TAsyncPayloadProc; const ACleanup: TAsyncPayloadCleanup);
begin
  if not Assigned(ALifetime) then
  begin
    if Assigned(APayload) and Assigned(ACleanup) then
      ACleanup(nil, APayload);
    Exit;
  end;

  TThread.CreateAnonymousThread(
    procedure
    begin
      if ADelayMs > 0 then
        Sleep(ADelayMs);
      QueuePayload(ALifetime, APayload, AAction, ACleanup);
    end).Start;
end;

end.
