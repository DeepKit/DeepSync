unit uScreenCursorOverlay;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.UITypes,
  System.Types,
  FMX.Types, FMX.Controls, FMX.Objects, FMX.Graphics, FMX.Layouts, FMX.StdCtrls,
  uAppTheme, uSyncScreenShare, uDeepSyncUnlock;

const
  // 光标空闲时长与淡出时间（秒）
  CURSOR_IDLE_SECONDS = 2.0;
  CURSOR_FADE_SECONDS = 0.5;

  // 光标视觉尺寸
  CURSOR_RADIUS = 8;

  // 最多保留的历史光标（防御性上限，解锁真正限制由 DeepSyncUnlock 控制）
  CURSOR_HARD_LIMIT = 16;

type
  TCursorVisual = class
  public
    DeviceID: string;
    Nickname: string;
    XNorm: Single;
    YNorm: Single;
    LastUpdate: TDateTime;
    BaseColor: TAlphaColor;
    Opacity: Single;
    Circle: TCircle;
    LabelCtrl: TLabel;
  end;

  /// <summary>
  /// 屏幕观看端多光标覆盖层管理器
  /// - 监听 TSyncScreenShare.OnCursor 事件
  /// - 在指定 Parent 控件上绘制彩色圆点 + 昵称
  /// - 2 秒静止后开始 0.5 秒淡出，淡出完毕后移除
  /// - 使用 DeepSyncUnlock 限制远程光标数量（1/3）
  /// </summary>
  TScreenCursorOverlay = class
  private
    FParent: TControl;
    FLayer: TLayout;
    FCursors: TObjectDictionary<string, TCursorVisual>;
    FMaxCursorsOverride: Integer; // 0 = 无覆盖，走 licensing；>0 = 手动覆盖值
    function GetNow: TDateTime;
    function GetCursorCount: Integer;
    function GetMaxCursors: Integer;
    procedure SetMaxCursors(const Value: Integer);
    procedure EnsureLayer;
    function GetOrCreateCursor(const Info: TScreenShareCursorInfo): TCursorVisual;
    function ComputeColorForDevice(const DeviceID: string): TAlphaColor;
    procedure UpdateCursorVisualPosition(ACursor: TCursorVisual);
    procedure FreeCursorVisualControls(ACursor: TCursorVisual);
  public
    constructor Create(AParent: TControl);
    destructor Destroy; override;

    /// <summary>更新/新增光标位置（供 OnCursor 回调使用）</summary>
    procedure UpdateCursor(const Info: TScreenShareCursorInfo);

    /// <summary>每帧/定时调用，用于处理淡出和清理</summary>
    procedure Tick;

    /// <summary>清空所有光标</summary>
    procedure Clear;

    /// <summary>
    /// 最大光标数量，实时查询 DeepSyncUnlock.GetCursorLimit。
    /// setter 仅用于测试/mock 覆盖；正常流程始终从 licensing 获取最新值。
    /// </summary>
    property MaxCursors: Integer read GetMaxCursors write SetMaxCursors;
    property CursorCount: Integer read GetCursorCount;
  end;

implementation

uses
  System.Math;

{ TScreenCursorOverlay }

constructor TScreenCursorOverlay.Create(AParent: TControl);
begin
  inherited Create;
  FParent := AParent;
  FCursors := TObjectDictionary<string, TCursorVisual>.Create([doOwnsValues]);
  FMaxCursorsOverride := 0; // 无覆盖，实时走 licensing
  EnsureLayer;
end;

destructor TScreenCursorOverlay.Destroy;
begin
  Clear;
  FCursors.Free;
  inherited;
end;

function TScreenCursorOverlay.GetMaxCursors: Integer;
begin
  // 若手动覆盖值 >0 则用覆盖值（测试/mock 场景）；否则实时查询 licensing
  if FMaxCursorsOverride > 0 then
    Result := FMaxCursorsOverride
  else
    Result := DeepSyncUnlock.GetCursorLimit;
end;

procedure TScreenCursorOverlay.SetMaxCursors(const Value: Integer);
begin
  FMaxCursorsOverride := Value;
end;

procedure TScreenCursorOverlay.EnsureLayer;
begin
  if FLayer <> nil then
    Exit;

  FLayer := TLayout.Create(FParent);
  FLayer.Parent := FParent;
  FLayer.Align := TAlignLayout.Contents;
  FLayer.HitTest := False; // 不拦截鼠标事件
  FLayer.Stored := False;  // 避免序列化到 .fmx
end;

function TScreenCursorOverlay.GetNow: TDateTime;
begin
  Result := Now;
end;

function TScreenCursorOverlay.ComputeColorForDevice(const DeviceID: string): TAlphaColor;
var
  Hash: Integer;
  I: Integer;
  Colors: array[0..5] of TAlphaColor;
begin
  // 一组预设颜色，避免与主题冲突
  Colors[0] := TAppTheme.Primary;
  Colors[1] := TAppTheme.Success;
  Colors[2] := TAppTheme.Warning;
  Colors[3] := TAppTheme.Error;
  Colors[4] := $FFEC4899; // 粉色
  Colors[5] := $FFA855F7; // 紫色

  Hash := 0;
  for I := 1 to Length(DeviceID) do
    Hash := (Hash * 31 + Ord(DeviceID[I])) and $7FFFFFFF;

  Result := Colors[Hash mod Length(Colors)];
end;

function TScreenCursorOverlay.GetCursorCount: Integer;
begin
  Result := FCursors.Count;
end;

function TScreenCursorOverlay.GetOrCreateCursor(const Info: TScreenShareCursorInfo): TCursorVisual;
var
  Existing: TCursorVisual;
  Circle: TCircle;
  LabelCtrl: TLabel;
  Key: string;
  NowTime: TDateTime;
begin
  Key := Info.DeviceID;
  NowTime := GetNow;

  if FCursors.TryGetValue(Key, Existing) then
  begin
    Existing.Nickname := Info.Nickname;
    Existing.XNorm := Info.XNorm;
    Existing.YNorm := Info.YNorm;
    Existing.LastUpdate := NowTime;
    Existing.Opacity := 1.0;
    UpdateCursorVisualPosition(Existing);
    Result := Existing;
    Exit;
  end;

  // 新光标：检查解锁上限（实时查询，PRO 升级后立即生效）
  if GetCursorCount >= GetMaxCursors then
  begin
    // 超出限制，忽略新光标
    Exit(nil);
  end;

  Circle := TCircle.Create(FLayer);
  Circle.Parent := FLayer;
  Circle.Width := CURSOR_RADIUS * 2;
  Circle.Height := CURSOR_RADIUS * 2;
  Circle.Stroke.Color := TAlphaColorRec.White;
  Circle.Stroke.Thickness := 1.5;
  Circle.Fill.Color := ComputeColorForDevice(Info.DeviceID);
  Circle.Opacity := 1.0;
  Circle.HitTest := False;

  LabelCtrl := TLabel.Create(FLayer);
  LabelCtrl.Parent := FLayer;
  LabelCtrl.StyledSettings := [];
  LabelCtrl.TextSettings.Font.Size := TAppTheme.FontSizeSmall;
  LabelCtrl.TextSettings.FontColor := TAppTheme.TextPrimary;
  LabelCtrl.HitTest := False;
  LabelCtrl.Text := Info.Nickname;

  Result := TCursorVisual.Create;
  Result.DeviceID := Info.DeviceID;
  Result.Nickname := Info.Nickname;
  Result.XNorm := Info.XNorm;
  Result.YNorm := Info.YNorm;
  Result.LastUpdate := NowTime;
  Result.BaseColor := Circle.Fill.Color;
  Result.Opacity := 1.0;
  Result.Circle := Circle;
  Result.LabelCtrl := LabelCtrl;

  FCursors.Add(Key, Result);
  UpdateCursorVisualPosition(Result);
end;

procedure TScreenCursorOverlay.UpdateCursorVisualPosition(ACursor: TCursorVisual);
var
  W, H: Single;
  X, Y: Single;
begin
  if (FParent = nil) or (ACursor = nil) then
    Exit;

  W := FParent.Width;
  H := FParent.Height;
  if (W <= 0) or (H <= 0) then
    Exit;

  X := ACursor.XNorm * W;
  Y := ACursor.YNorm * H;

  // 把圆心放在 (X, Y)
  if Assigned(ACursor.Circle) then
  begin
    ACursor.Circle.Position.X := X - ACursor.Circle.Width / 2;
    ACursor.Circle.Position.Y := Y - ACursor.Circle.Height / 2;
  end;

  // 昵称标签放在圆点右上方
  if Assigned(ACursor.LabelCtrl) then
  begin
    ACursor.LabelCtrl.Position.X := X + CURSOR_RADIUS + 4;
    ACursor.LabelCtrl.Position.Y := Y - ACursor.LabelCtrl.Height / 2;
  end;
end;

procedure TScreenCursorOverlay.FreeCursorVisualControls(ACursor: TCursorVisual);
begin
  if ACursor = nil then
    Exit;

  if Assigned(ACursor.Circle) then
  begin
    ACursor.Circle.Parent := nil;
    ACursor.Circle.Free;
    ACursor.Circle := nil;
  end;

  if Assigned(ACursor.LabelCtrl) then
  begin
    ACursor.LabelCtrl.Parent := nil;
    ACursor.LabelCtrl.Free;
    ACursor.LabelCtrl := nil;
  end;
end;

procedure TScreenCursorOverlay.UpdateCursor(const Info: TScreenShareCursorInfo);
var
  C: TCursorVisual;
begin
  if FParent = nil then
    Exit;

  EnsureLayer;

  C := GetOrCreateCursor(Info);
  if C = nil then
    Exit;

  // 更新位置与可见性
  C.XNorm := Info.XNorm;
  C.YNorm := Info.YNorm;
  C.LastUpdate := GetNow;
  C.Opacity := 1.0;
  C.LabelCtrl.Text := Info.Nickname;

  C.Circle.Fill.Color := C.BaseColor;
  C.Circle.Opacity := 1.0;
  C.LabelCtrl.Opacity := 1.0;

  UpdateCursorVisualPosition(C);
end;

procedure TScreenCursorOverlay.Tick;
var
  NowTime: TDateTime;
  Pair: TPair<string, TCursorVisual>;
  IdleSec: Double;
  FadeT: Double;
  ToRemove: TList<string>;
  NewOpacity: Single;
begin
  if FParent = nil then
    Exit;

  NowTime := GetNow;
  ToRemove := TList<string>.Create;
  try
    for Pair in FCursors do
    begin
      IdleSec := (NowTime - Pair.Value.LastUpdate) * SecsPerDay;

      if IdleSec <= CURSOR_IDLE_SECONDS then
      begin
        // 活跃期，保持完全不透明
        Pair.Value.Opacity := 1.0;
      end
      else if IdleSec <= CURSOR_IDLE_SECONDS + CURSOR_FADE_SECONDS then
      begin
        // 淡出阶段
        FadeT := (IdleSec - CURSOR_IDLE_SECONDS) / CURSOR_FADE_SECONDS; // 0..1
        FadeT := EnsureRange(FadeT, 0.0, 1.0);
        NewOpacity := 1.0 - FadeT;
        Pair.Value.Opacity := NewOpacity;
      end
      else
      begin
        // 完全过期，准备删除
        ToRemove.Add(Pair.Key);
        Continue;
      end;

      Pair.Value.Circle.Opacity := Pair.Value.Opacity;
      Pair.Value.LabelCtrl.Opacity := Pair.Value.Opacity;
    end;

    // 移除过期光标
    var Key: string;
    var Cursor: TCursorVisual;
    for Key in ToRemove do
    begin
      if FCursors.TryGetValue(Key, Cursor) then
        FreeCursorVisualControls(Cursor);
      FCursors.Remove(Key);
    end;
  finally
    ToRemove.Free;
  end;
end;

procedure TScreenCursorOverlay.Clear;
var
  Pair: TPair<string, TCursorVisual>;
begin
  if FCursors <> nil then
  begin
    for Pair in FCursors do
      FreeCursorVisualControls(Pair.Value);
    FCursors.Clear;
  end;

  if FLayer <> nil then
  begin
    FLayer.Free;
    FLayer := nil;
  end;
end;

end.
