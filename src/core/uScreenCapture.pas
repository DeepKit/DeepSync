unit uScreenCapture;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  System.Math,
  {$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.GDIPAPI, Winapi.GDIPOBJ, Winapi.Messages,
  Winapi.DwmApi, Winapi.MultiMon,
  Vcl.Graphics, Vcl.Imaging.jpeg
  {$ELSE}
  FMX.Graphics
  {$ENDIF};

type
  {$IFDEF MSWINDOWS}
  TCaptureWindowHandle = type HWND;
  {$ELSE}
  TCaptureWindowHandle = type NativeUInt;
  {$ENDIF}

  // 显示器信息
  TMonitorInfo = record
    Index: Integer;
    Name: string;
    Bounds: TRect;
    IsPrimary: Boolean;
  end;
  
  // 窗口信息
  TWindowInfo = record
    Handle: TCaptureWindowHandle;
    Title: string;
    ClassName: string;
    Bounds: TRect;
    IsVisible: Boolean;
  end;
  
  // 捕获源类型
  TCaptureSourceType = (cstFullScreen, cstMonitor, cstWindow, cstRegion);
  
  // 捕获帧类型（避免与 uScreenShareProtocol.TFrameType 冲突）
  TCaptureFrameType = (cftKeyFrame, cftDeltaFrame);
  
  // 脏矩形
  TDirtyRect = record
    Rect: TRect;
    Data: TBytes;  // 该区域的 JPEG 数据
  end;
  TDirtyRects = TArray<TDirtyRect>;
  
  // 帧数据
  TCaptureFrameData = record
    FrameType: TCaptureFrameType;
    Timestamp: Int64;           // 毫秒时间戳
    FullWidth: Integer;         // 完整画面宽度
    FullHeight: Integer;        // 完整画面高度
    Quality: Integer;           // JPEG 质量
    DirtyRects: TDirtyRects;    // 脏矩形列表（增量帧）
    FullData: TBytes;           // 完整帧数据（关键帧）
    function TotalSize: Integer;
    function DirtyRectCount: Integer;
  end;
  
  TScreenCapture = class
  private
    FLastBitmap: TBitmap;
    FPreviousBitmap: TBitmap;   // 上一帧用于差异比较
    FJPEGQuality: Integer;
    FCaptureRect: TRect;
    FSourceType: TCaptureSourceType;
    FMonitorIndex: Integer;
    FWindowHandle: TCaptureWindowHandle;
    FMonitors: TList<TMonitorInfo>;
    FWindows: TList<TWindowInfo>;
    FKeyFrameInterval: Integer; // 关键帧间隔（帧数）
    FFrameCounter: Integer;     // 帧计数器
    FBlockSize: Integer;        // 脏矩形检测块大小
    FDeltaThreshold: Integer;   // 像素差异阈值
    FEnableDelta: Boolean;      // 是否启用增量编码
    procedure RefreshMonitorList;
    procedure RefreshWindowList;
    function CaptureMonitor(MonitorIndex: Integer): TBitmap;
    function CaptureWindow(WndHandle: TCaptureWindowHandle): TBitmap;
    function CompareBitmapBlock(const ACurrent, APrevious: TBitmap; 
      BlockX, BlockY: Integer): Boolean;
    function DetectDirtyBlocks(const ACurrent, APrevious: TBitmap): TArray<TRect>;
    function MergeDirtyBlocks(const ABlocks: TArray<TRect>): TArray<TRect>;
    function EncodeBitmapRegion(const ABitmap: TBitmap; const ARect: TRect; 
      AQuality: Integer): TBytes;
  public
    constructor Create;
    destructor Destroy; override;
    
    function CaptureScreen: TBitmap;
    function CaptureToJPEG: TMemoryStream;
    function CaptureToStream(AStream: TStream): Boolean;
    
    // 增量编码捕获
    function CaptureFrame: TCaptureFrameData;
    function CaptureFrameToStream(AStream: TStream; out AFrameType: TCaptureFrameType): Boolean;
    procedure ForceKeyFrame;
    
    // 设置捕获源
    procedure SetCaptureFullScreen;
    procedure SetCaptureMonitor(MonitorIndex: Integer);
    procedure SetCaptureWindow(WndHandle: TCaptureWindowHandle);
    procedure SetCaptureRegion(const ARect: TRect);
    
    // 获取可用源列表
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<TWindowInfo>;
    
    class function GetScreenWidth: Integer;
    class function GetScreenHeight: Integer;
    class function GetScreenRect: TRect;
    class function GetVirtualScreenRect: TRect;
    class function IsSupported: Boolean; static;
    
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property CaptureRect: TRect read FCaptureRect;
    property SourceType: TCaptureSourceType read FSourceType;
    property MonitorIndex: Integer read FMonitorIndex;
    property WindowHandle: TCaptureWindowHandle read FWindowHandle;
    property KeyFrameInterval: Integer read FKeyFrameInterval write FKeyFrameInterval;
    property BlockSize: Integer read FBlockSize write FBlockSize;
    property DeltaThreshold: Integer read FDeltaThreshold write FDeltaThreshold;
    property EnableDelta: Boolean read FEnableDelta write FEnableDelta;
  end;

implementation

uses
  DeepBase.i18n;

const
  PW_RENDERFULLCONTENT = $00000002;
  DEFAULT_BLOCK_SIZE = 32;        // 32x32 像素块
  DEFAULT_KEY_FRAME_INTERVAL = 30; // 每30帧强制关键帧
  DEFAULT_DELTA_THRESHOLD = 10;   // 像素差异阈值

function GetScreenCaptureTickCount: UInt64;
begin
  {$IFDEF MSWINDOWS}
  Result := Winapi.Windows.GetTickCount64;
  {$ELSE}
  Result := TThread.GetTickCount;
  {$ENDIF}
end;

{ TCaptureFrameData }

function TCaptureFrameData.TotalSize: Integer;
var
  I: Integer;
begin
  Result := Length(FullData);
  for I := 0 to High(DirtyRects) do
    Result := Result + Length(DirtyRects[I].Data);
end;

function TCaptureFrameData.DirtyRectCount: Integer;
begin
  Result := Length(DirtyRects);
end;

{$IFDEF MSWINDOWS}
function PrintWindow(hwnd: HWND; hdcBlt: HDC; nFlags: UINT): BOOL; stdcall; external user32;

var
  GEnumMonitorList: TList<TMonitorInfo>;
  GEnumWindowList: TList<TWindowInfo>;

function MonitorEnumProc(hm: HMONITOR; dc: HDC; r: PRect; l: LPARAM): BOOL; stdcall;
var
  Info: TMonitorInfo;
  MonInfo: TMonitorInfoEx;
begin
  Result := True;
  FillChar(MonInfo, SizeOf(MonInfo), 0);
  MonInfo.cbSize := SizeOf(MonInfo);
  if GetMonitorInfo(hm, @MonInfo) then
  begin
    Info.Index := GEnumMonitorList.Count;
    Info.Name := TFmt('ScreenShare.MonitorNameFmt', [Info.Index + 1]);
    if MonInfo.szDevice[0] <> #0 then
      Info.Name := Info.Name + ' (' + string(MonInfo.szDevice) + ')';
    Info.Bounds := MonInfo.rcMonitor;
    Info.IsPrimary := (MonInfo.dwFlags and MONITORINFOF_PRIMARY) <> 0;
    if Info.IsPrimary then
      Info.Name := Info.Name + T('ScreenShare.PrimaryMonitorSuffix');
    GEnumMonitorList.Add(Info);
  end;
end;

function WindowEnumProc(Wnd: HWND; lParam: LPARAM): BOOL; stdcall;
var
  Info: TWindowInfo;
  TitleBuf: array[0..255] of Char;
  ClassBuf: array[0..255] of Char;
  WndRect: TRect;
  Style, ExStyle: LONG_PTR;
begin
  Result := True;
  
  // 跳过不可见窗口
  if not IsWindowVisible(Wnd) then Exit;
  
  // 跳过最小化窗口
  if IsIconic(Wnd) then Exit;
  
  // 获取窗口样式
  Style := GetWindowLongPtr(Wnd, GWL_STYLE);
  ExStyle := GetWindowLongPtr(Wnd, GWL_EXSTYLE);
  
  // 跳过工具窗口和子窗口
  if ((ExStyle and WS_EX_TOOLWINDOW) <> 0) or ((Style and WS_CHILD) <> 0) then Exit;
  
  // 获取标题
  GetWindowText(Wnd, TitleBuf, Length(TitleBuf));
  if TitleBuf[0] = #0 then Exit;  // 跳过无标题窗口
  
  GetClassName(Wnd, ClassBuf, Length(ClassBuf));
  GetWindowRect(Wnd, WndRect);
  
  // 跳过太小的窗口
  if (WndRect.Width < 100) or (WndRect.Height < 100) then Exit;
  
  Info.Handle := Wnd;
  Info.Title := string(TitleBuf);
  Info.ClassName := string(ClassBuf);
  Info.Bounds := WndRect;
  Info.IsVisible := True;
  
  GEnumWindowList.Add(Info);
end;

constructor TScreenCapture.Create;
begin
  inherited Create;
  FLastBitmap := TBitmap.Create;
  FPreviousBitmap := TBitmap.Create;
  FJPEGQuality := 60;
  FSourceType := cstFullScreen;
  FMonitorIndex := 0;
  FWindowHandle := 0;
  FCaptureRect := GetVirtualScreenRect;
  FMonitors := TList<TMonitorInfo>.Create;
  FWindows := TList<TWindowInfo>.Create;
  FKeyFrameInterval := DEFAULT_KEY_FRAME_INTERVAL;
  FFrameCounter := 0;
  FBlockSize := DEFAULT_BLOCK_SIZE;
  FDeltaThreshold := DEFAULT_DELTA_THRESHOLD;
  FEnableDelta := True;
  RefreshMonitorList;
end;

destructor TScreenCapture.Destroy;
begin
  FreeAndNil(FWindows);
  FreeAndNil(FMonitors);
  FreeAndNil(FPreviousBitmap);
  FreeAndNil(FLastBitmap);
  inherited;
end;

procedure TScreenCapture.RefreshMonitorList;
begin
  FMonitors.Clear;
  GEnumMonitorList := FMonitors;
  EnumDisplayMonitors(0, nil, @MonitorEnumProc, 0);
end;

procedure TScreenCapture.RefreshWindowList;
begin
  FWindows.Clear;
  GEnumWindowList := FWindows;
  EnumWindows(@WindowEnumProc, 0);
end;

function TScreenCapture.GetMonitors: TArray<TMonitorInfo>;
begin
  RefreshMonitorList;
  Result := FMonitors.ToArray;
end;

function TScreenCapture.GetWindows: TArray<TWindowInfo>;
begin
  RefreshWindowList;
  Result := FWindows.ToArray;
end;

class function TScreenCapture.GetScreenWidth: Integer;
begin
  Result := GetSystemMetrics(SM_CXSCREEN);
end;

class function TScreenCapture.GetScreenHeight: Integer;
begin
  Result := GetSystemMetrics(SM_CYSCREEN);
end;

class function TScreenCapture.GetScreenRect: TRect;
begin
  Result := Rect(0, 0, GetScreenWidth, GetScreenHeight);
end;

class function TScreenCapture.GetVirtualScreenRect: TRect;
begin
  Result.Left := GetSystemMetrics(SM_XVIRTUALSCREEN);
  Result.Top := GetSystemMetrics(SM_YVIRTUALSCREEN);
  Result.Right := Result.Left + GetSystemMetrics(SM_CXVIRTUALSCREEN);
  Result.Bottom := Result.Top + GetSystemMetrics(SM_CYVIRTUALSCREEN);
end;

procedure TScreenCapture.SetCaptureFullScreen;
begin
  FSourceType := cstFullScreen;
  FCaptureRect := GetVirtualScreenRect;
end;

procedure TScreenCapture.SetCaptureMonitor(MonitorIndex: Integer);
begin
  RefreshMonitorList;
  if (MonitorIndex >= 0) and (MonitorIndex < FMonitors.Count) then
  begin
    FSourceType := cstMonitor;
    FMonitorIndex := MonitorIndex;
    FCaptureRect := FMonitors[MonitorIndex].Bounds;
  end;
end;

procedure TScreenCapture.SetCaptureWindow(WndHandle: TCaptureWindowHandle);
var
  WndRect: TRect;
begin
  if IsWindow(WndHandle) then
  begin
    FSourceType := cstWindow;
    FWindowHandle := WndHandle;
    GetWindowRect(WndHandle, WndRect);
    FCaptureRect := WndRect;
  end;
end;

procedure TScreenCapture.SetCaptureRegion(const ARect: TRect);
begin
  FSourceType := cstRegion;
  FCaptureRect := ARect;
end;

function TScreenCapture.CaptureMonitor(MonitorIndex: Integer): TBitmap;
begin
  RefreshMonitorList;
  if (MonitorIndex >= 0) and (MonitorIndex < FMonitors.Count) then
    FCaptureRect := FMonitors[MonitorIndex].Bounds;
  Result := CaptureScreen;
end;

function TScreenCapture.CaptureWindow(WndHandle: TCaptureWindowHandle): TBitmap;
var
  WndRect: TRect;
  DesktopDC, MemDC: HDC;
  BitmapHandle, OldBitmap: HBITMAP;
  Width, Height: Integer;
begin
  Result := FLastBitmap;
  
  if not IsWindow(WndHandle) then Exit;
  
  // 尝试使用 DWM 捕获（支持 Aero）
  GetWindowRect(WndHandle, WndRect);
  Width := WndRect.Width;
  Height := WndRect.Height;
  
  if (Width <= 0) or (Height <= 0) then Exit;
  
  DesktopDC := GetDC(0);
  try
    MemDC := CreateCompatibleDC(DesktopDC);
    try
      BitmapHandle := CreateCompatibleBitmap(DesktopDC, Width, Height);
      try
        OldBitmap := SelectObject(MemDC, BitmapHandle);
        try
          // 使用 PrintWindow 捕获窗口（包括被遮挡的部分）
          if not PrintWindow(WndHandle, MemDC, PW_RENDERFULLCONTENT) then
            // 回退到 BitBlt
            BitBlt(MemDC, 0, 0, Width, Height, DesktopDC, WndRect.Left, WndRect.Top, SRCCOPY);
          
          FLastBitmap.SetSize(Width, Height);
          FLastBitmap.PixelFormat := pf24bit;
          FLastBitmap.Handle := BitmapHandle;
          BitmapHandle := 0;
        finally
          SelectObject(MemDC, OldBitmap);
        end;
      finally
        if BitmapHandle <> 0 then
          DeleteObject(BitmapHandle);
      end;
    finally
      DeleteDC(MemDC);
    end;
  finally
    ReleaseDC(0, DesktopDC);
  end;
end;

function TScreenCapture.CaptureScreen: TBitmap;
var
  DesktopDC, MemDC: HDC;
  BitmapHandle, OldBitmap: HBITMAP;
  Width, Height: Integer;
  WndRect: TRect;
begin
  // 如果是窗口捕获模式，使用专用函数
  if (FSourceType = cstWindow) and (FWindowHandle <> 0) then
  begin
    Result := CaptureWindow(FWindowHandle);
    Exit;
  end;
  
  // 更新窗口位置（窗口可能移动了）
  if (FSourceType = cstWindow) and IsWindow(FWindowHandle) then
  begin
    GetWindowRect(FWindowHandle, WndRect);
    FCaptureRect := WndRect;
  end;
  
  Width := FCaptureRect.Width;
  Height := FCaptureRect.Height;
  
  if (Width <= 0) or (Height <= 0) then
  begin
    Result := FLastBitmap;
    Exit;
  end;
  
  DesktopDC := GetDC(0);
  try
    MemDC := CreateCompatibleDC(DesktopDC);
    try
      BitmapHandle := CreateCompatibleBitmap(DesktopDC, Width, Height);
      try
        OldBitmap := SelectObject(MemDC, BitmapHandle);
        try
          BitBlt(MemDC, 0, 0, Width, Height, 
                 DesktopDC, FCaptureRect.Left, FCaptureRect.Top, SRCCOPY);
          
          FLastBitmap.SetSize(Width, Height);
          FLastBitmap.PixelFormat := pf24bit;
          FLastBitmap.Handle := BitmapHandle;
          BitmapHandle := 0;
        finally
          SelectObject(MemDC, OldBitmap);
        end;
      finally
        if BitmapHandle <> 0 then
          DeleteObject(BitmapHandle);
      end;
    finally
      DeleteDC(MemDC);
    end;
  finally
    ReleaseDC(0, DesktopDC);
  end;
  
  Result := FLastBitmap;
end;

function TScreenCapture.CaptureToJPEG: TMemoryStream;
begin
  Result := TMemoryStream.Create;
  try
    if not CaptureToStream(Result) then
    begin
      FreeAndNil(Result);
      Exit;
    end;
    Result.Position := 0;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

function TScreenCapture.CaptureToStream(AStream: TStream): Boolean;
var
  JPEG: TJPEGImage;
  Bitmap: TBitmap;
begin
  Result := False;
  
  Bitmap := CaptureScreen;
  if (Bitmap = nil) or (Bitmap.Width = 0) or (Bitmap.Height = 0) then
    Exit;
  
  JPEG := TJPEGImage.Create;
  try
    JPEG.CompressionQuality := FJPEGQuality;
    JPEG.Assign(Bitmap);
    JPEG.SaveToStream(AStream);
    Result := True;
  finally
    JPEG.Free;
  end;
end;

{ 增量编码相关方法 }

function TScreenCapture.CompareBitmapBlock(const ACurrent, APrevious: TBitmap;
  BlockX, BlockY: Integer): Boolean;
var
  X, Y, StartX, StartY, EndX, EndY: Integer;
  CurLine, PrevLine: PByteArray;
  BytesPerPixel, Diff: Integer;
  DiffCount: Integer;
begin
  // 返回 True 表示块有变化
  Result := True;
  
  if (APrevious = nil) or (APrevious.Width = 0) then Exit;
  if (ACurrent.Width <> APrevious.Width) or (ACurrent.Height <> APrevious.Height) then Exit;
  if (ACurrent.PixelFormat <> pf24bit) or (APrevious.PixelFormat <> pf24bit) then Exit;
  
  BytesPerPixel := 3;
  StartX := BlockX * FBlockSize;
  StartY := BlockY * FBlockSize;
  EndX := Min(StartX + FBlockSize, ACurrent.Width);
  EndY := Min(StartY + FBlockSize, ACurrent.Height);
  
  DiffCount := 0;
  
  for Y := StartY to EndY - 1 do
  begin
    CurLine := ACurrent.ScanLine[Y];
    PrevLine := APrevious.ScanLine[Y];
    
    for X := StartX to EndX - 1 do
    begin
      // 比较 RGB 值
      Diff := Abs(CurLine[X * BytesPerPixel] - PrevLine[X * BytesPerPixel]) +
              Abs(CurLine[X * BytesPerPixel + 1] - PrevLine[X * BytesPerPixel + 1]) +
              Abs(CurLine[X * BytesPerPixel + 2] - PrevLine[X * BytesPerPixel + 2]);
      
      if Diff > FDeltaThreshold then
      begin
        Inc(DiffCount);
        // 如果差异像素超过阈值，认为块有变化
        if DiffCount > (FBlockSize * FBlockSize div 10) then
          Exit(True);
      end;
    end;
  end;
  
  Result := False;
end;

function TScreenCapture.DetectDirtyBlocks(const ACurrent, APrevious: TBitmap): TArray<TRect>;
var
  BlocksX, BlocksY, X, Y: Integer;
  DirtyList: TList<TRect>;
  R: TRect;
begin
  Result := nil;
  DirtyList := TList<TRect>.Create;
  try
    BlocksX := (ACurrent.Width + FBlockSize - 1) div FBlockSize;
    BlocksY := (ACurrent.Height + FBlockSize - 1) div FBlockSize;
    
    for Y := 0 to BlocksY - 1 do
    begin
      for X := 0 to BlocksX - 1 do
      begin
        if CompareBitmapBlock(ACurrent, APrevious, X, Y) then
        begin
          R.Left := X * FBlockSize;
          R.Top := Y * FBlockSize;
          R.Right := Min(R.Left + FBlockSize, ACurrent.Width);
          R.Bottom := Min(R.Top + FBlockSize, ACurrent.Height);
          DirtyList.Add(R);
        end;
      end;
    end;
    
    Result := DirtyList.ToArray;
  finally
    DirtyList.Free;
  end;
end;

function TScreenCapture.MergeDirtyBlocks(const ABlocks: TArray<TRect>): TArray<TRect>;
var
  I, J: Integer;
  MergedList: TList<TRect>;
  R, Merged: TRect;
  CanMerge: Boolean;
begin
  // 简单合并：将相邻的脏块合并成更大的矩形
  // 这里使用简化策略：如果脏块数量超过阈值，直接返回全屏
  if Length(ABlocks) = 0 then
    Exit(nil);
  
  // 如果脏块太多（>50%），直接全帧
  if Length(ABlocks) > (FLastBitmap.Width div FBlockSize) * (FLastBitmap.Height div FBlockSize) div 2 then
    Exit(nil);
  
  MergedList := TList<TRect>.Create;
  try
    // 添加所有块
    for I := 0 to High(ABlocks) do
      MergedList.Add(ABlocks[I]);
    
    // 尝试合并相邻块（简化实现：水平合并）
    I := 0;
    while I < MergedList.Count - 1 do
    begin
      R := MergedList[I];
      CanMerge := False;
      
      for J := I + 1 to MergedList.Count - 1 do
      begin
        Merged := MergedList[J];
        // 水平相邻且高度相同
        if (R.Right = Merged.Left) and (R.Top = Merged.Top) and (R.Bottom = Merged.Bottom) then
        begin
          R.Right := Merged.Right;
          MergedList[I] := R;
          MergedList.Delete(J);
          CanMerge := True;
          Break;
        end;
        // 垂直相邻且宽度相同
        if (R.Bottom = Merged.Top) and (R.Left = Merged.Left) and (R.Right = Merged.Right) then
        begin
          R.Bottom := Merged.Bottom;
          MergedList[I] := R;
          MergedList.Delete(J);
          CanMerge := True;
          Break;
        end;
      end;
      
      if not CanMerge then
        Inc(I);
    end;
    
    Result := MergedList.ToArray;
  finally
    MergedList.Free;
  end;
end;

function TScreenCapture.EncodeBitmapRegion(const ABitmap: TBitmap; const ARect: TRect;
  AQuality: Integer): TBytes;
var
  RegionBmp: TBitmap;
  JPEG: TJPEGImage;
  Stream: TMemoryStream;
begin
  Result := nil;
  RegionBmp := TBitmap.Create;
  try
    RegionBmp.PixelFormat := pf24bit;
    RegionBmp.SetSize(ARect.Width, ARect.Height);
    RegionBmp.Canvas.CopyRect(
      Rect(0, 0, ARect.Width, ARect.Height),
      ABitmap.Canvas,
      ARect
    );
    
    JPEG := TJPEGImage.Create;
    try
      JPEG.CompressionQuality := AQuality;
      JPEG.Assign(RegionBmp);
      
      Stream := TMemoryStream.Create;
      try
        JPEG.SaveToStream(Stream);
        SetLength(Result, Stream.Size);
        Stream.Position := 0;
        Stream.ReadBuffer(Result[0], Stream.Size);
      finally
        Stream.Free;
      end;
    finally
      JPEG.Free;
    end;
  finally
    RegionBmp.Free;
  end;
end;

function TScreenCapture.CaptureFrame: TCaptureFrameData;
var
  CurrentBitmap: TBitmap;
  DirtyBlocks, MergedBlocks: TArray<TRect>;
  I: Integer;
  JPEG: TJPEGImage;
  Stream: TMemoryStream;
  NeedKeyFrame: Boolean;
begin
  // 初始化结果
  Result.Timestamp := GetScreenCaptureTickCount;
  Result.Quality := FJPEGQuality;
  Result.DirtyRects := nil;
  Result.FullData := nil;
  
  // 捕获当前帧
  CurrentBitmap := CaptureScreen;
  if (CurrentBitmap = nil) or (CurrentBitmap.Width = 0) then
  begin
    Result.FrameType := cftKeyFrame;
    Exit;
  end;
  
  Result.FullWidth := CurrentBitmap.Width;
  Result.FullHeight := CurrentBitmap.Height;
  
  Inc(FFrameCounter);
  
  // 判断是否需要关键帧
  NeedKeyFrame := (not FEnableDelta) or
                  (FFrameCounter >= FKeyFrameInterval) or
                  (FPreviousBitmap.Width <> CurrentBitmap.Width) or
                  (FPreviousBitmap.Height <> CurrentBitmap.Height);
  
  if NeedKeyFrame then
  begin
    // 关键帧：编码完整图像
    Result.FrameType := cftKeyFrame;
    FFrameCounter := 0;
    
    JPEG := TJPEGImage.Create;
    try
      JPEG.CompressionQuality := FJPEGQuality;
      JPEG.Assign(CurrentBitmap);
      
      Stream := TMemoryStream.Create;
      try
        JPEG.SaveToStream(Stream);
        SetLength(Result.FullData, Stream.Size);
        Stream.Position := 0;
        Stream.ReadBuffer(Result.FullData[0], Stream.Size);
      finally
        Stream.Free;
      end;
    finally
      JPEG.Free;
    end;
  end
  else
  begin
    // 增量帧：检测变化区域
    DirtyBlocks := DetectDirtyBlocks(CurrentBitmap, FPreviousBitmap);
    
    if Length(DirtyBlocks) = 0 then
    begin
      // 无变化，发送空增量帧
      Result.FrameType := cftDeltaFrame;
      Exit;
    end;
    
    MergedBlocks := MergeDirtyBlocks(DirtyBlocks);
    
    if Length(MergedBlocks) = 0 then
    begin
      // 变化太多，回退到关键帧
      Result.FrameType := cftKeyFrame;
      FFrameCounter := 0;
      
      JPEG := TJPEGImage.Create;
      try
        JPEG.CompressionQuality := FJPEGQuality;
        JPEG.Assign(CurrentBitmap);
        
        Stream := TMemoryStream.Create;
        try
          JPEG.SaveToStream(Stream);
          SetLength(Result.FullData, Stream.Size);
          Stream.Position := 0;
          Stream.ReadBuffer(Result.FullData[0], Stream.Size);
        finally
          Stream.Free;
        end;
      finally
        JPEG.Free;
      end;
    end
    else
    begin
      // 增量帧：只编码变化区域
      Result.FrameType := cftDeltaFrame;
      SetLength(Result.DirtyRects, Length(MergedBlocks));
      
      for I := 0 to High(MergedBlocks) do
      begin
        Result.DirtyRects[I].Rect := MergedBlocks[I];
        Result.DirtyRects[I].Data := EncodeBitmapRegion(CurrentBitmap, MergedBlocks[I], FJPEGQuality);
      end;
    end;
  end;
  
  // 保存当前帧为上一帧
  FPreviousBitmap.Assign(CurrentBitmap);
end;

function TScreenCapture.CaptureFrameToStream(AStream: TStream; out AFrameType: TCaptureFrameType): Boolean;
var
  Frame: TCaptureFrameData;
  I: Integer;
  RectCount: Word;
  R: TRect;
  DataLen: Cardinal;
begin
  Result := False;
  Frame := CaptureFrame;
  AFrameType := Frame.FrameType;
  
  if (Frame.FullWidth = 0) then Exit;
  
  // 写入帧头
  AStream.WriteBuffer(Frame.FrameType, SizeOf(TCaptureFrameType));
  AStream.WriteBuffer(Frame.Timestamp, SizeOf(Int64));
  AStream.WriteBuffer(Frame.FullWidth, SizeOf(Integer));
  AStream.WriteBuffer(Frame.FullHeight, SizeOf(Integer));
  AStream.WriteBuffer(Frame.Quality, SizeOf(Integer));
  
  if Frame.FrameType = cftKeyFrame then
  begin
    // 关键帧：写入完整数据
    DataLen := Length(Frame.FullData);
    AStream.WriteBuffer(DataLen, SizeOf(Cardinal));
    if DataLen > 0 then
      AStream.WriteBuffer(Frame.FullData[0], DataLen);
  end
  else
  begin
    // 增量帧：写入脏矩形列表
    RectCount := Length(Frame.DirtyRects);
    AStream.WriteBuffer(RectCount, SizeOf(Word));
    
    for I := 0 to RectCount - 1 do
    begin
      R := Frame.DirtyRects[I].Rect;
      AStream.WriteBuffer(R, SizeOf(TRect));
      DataLen := Length(Frame.DirtyRects[I].Data);
      AStream.WriteBuffer(DataLen, SizeOf(Cardinal));
      if DataLen > 0 then
        AStream.WriteBuffer(Frame.DirtyRects[I].Data[0], DataLen);
    end;
  end;
  
  Result := True;
end;

procedure TScreenCapture.ForceKeyFrame;
begin
  FFrameCounter := FKeyFrameInterval;
end;

class function TScreenCapture.IsSupported: Boolean;
begin
  Result := True;
end;

{$ELSE}

constructor TScreenCapture.Create;
begin
  inherited Create;
  FLastBitmap := TBitmap.Create;
  FPreviousBitmap := TBitmap.Create;
  FJPEGQuality := 60;
  FSourceType := cstFullScreen;
  FMonitorIndex := 0;
  FWindowHandle := 0;
  FCaptureRect := Rect(0, 0, 0, 0);
  FMonitors := TList<TMonitorInfo>.Create;
  FWindows := TList<TWindowInfo>.Create;
  FKeyFrameInterval := DEFAULT_KEY_FRAME_INTERVAL;
  FFrameCounter := 0;
  FBlockSize := DEFAULT_BLOCK_SIZE;
  FDeltaThreshold := DEFAULT_DELTA_THRESHOLD;
  FEnableDelta := True;
end;

destructor TScreenCapture.Destroy;
begin
  FreeAndNil(FWindows);
  FreeAndNil(FMonitors);
  FreeAndNil(FPreviousBitmap);
  FreeAndNil(FLastBitmap);
  inherited;
end;

procedure TScreenCapture.RefreshMonitorList;
begin
  FMonitors.Clear;
end;

procedure TScreenCapture.RefreshWindowList;
begin
  FWindows.Clear;
end;

function TScreenCapture.GetMonitors: TArray<TMonitorInfo>;
begin
  RefreshMonitorList;
  Result := FMonitors.ToArray;
end;

function TScreenCapture.GetWindows: TArray<TWindowInfo>;
begin
  RefreshWindowList;
  Result := FWindows.ToArray;
end;

class function TScreenCapture.GetScreenWidth: Integer;
begin
  Result := 0;
end;

class function TScreenCapture.GetScreenHeight: Integer;
begin
  Result := 0;
end;

class function TScreenCapture.GetScreenRect: TRect;
begin
  Result := Rect(0, 0, 0, 0);
end;

class function TScreenCapture.GetVirtualScreenRect: TRect;
begin
  Result := Rect(0, 0, 0, 0);
end;

class function TScreenCapture.IsSupported: Boolean;
begin
  Result := False;
end;

procedure TScreenCapture.SetCaptureFullScreen;
begin
  FSourceType := cstFullScreen;
  FCaptureRect := GetVirtualScreenRect;
end;

procedure TScreenCapture.SetCaptureMonitor(MonitorIndex: Integer);
begin
  FSourceType := cstMonitor;
  FMonitorIndex := MonitorIndex;
  FCaptureRect := Rect(0, 0, 0, 0);
end;

procedure TScreenCapture.SetCaptureWindow(WndHandle: TCaptureWindowHandle);
begin
  FSourceType := cstWindow;
  FWindowHandle := WndHandle;
  FCaptureRect := Rect(0, 0, 0, 0);
end;

procedure TScreenCapture.SetCaptureRegion(const ARect: TRect);
begin
  FSourceType := cstRegion;
  FCaptureRect := ARect;
end;

function TScreenCapture.CaptureMonitor(MonitorIndex: Integer): TBitmap;
begin
  Result := TBitmap.Create;
end;

function TScreenCapture.CaptureWindow(WndHandle: TCaptureWindowHandle): TBitmap;
begin
  Result := TBitmap.Create;
end;

function TScreenCapture.CaptureScreen: TBitmap;
begin
  Result := TBitmap.Create;
end;

function TScreenCapture.CaptureToJPEG: TMemoryStream;
begin
  Result := TMemoryStream.Create;
end;

function TScreenCapture.CaptureToStream(AStream: TStream): Boolean;
begin
  Result := False;
end;

function TScreenCapture.CompareBitmapBlock(const ACurrent, APrevious: TBitmap;
  BlockX, BlockY: Integer): Boolean;
begin
  Result := False;
end;

function TScreenCapture.DetectDirtyBlocks(const ACurrent,
  APrevious: TBitmap): TArray<TRect>;
begin
  SetLength(Result, 0);
end;

function TScreenCapture.MergeDirtyBlocks(const ABlocks: TArray<TRect>): TArray<TRect>;
begin
  Result := Copy(ABlocks);
end;

function TScreenCapture.EncodeBitmapRegion(const ABitmap: TBitmap; const ARect: TRect;
  AQuality: Integer): TBytes;
begin
  SetLength(Result, 0);
end;

function TScreenCapture.CaptureFrame: TCaptureFrameData;
begin
  Result.FrameType := cftKeyFrame;
  Result.Timestamp := GetScreenCaptureTickCount;
  Result.FullWidth := 0;
  Result.FullHeight := 0;
  Result.Quality := FJPEGQuality;
  SetLength(Result.DirtyRects, 0);
  SetLength(Result.FullData, 0);
end;

function TScreenCapture.CaptureFrameToStream(AStream: TStream;
  out AFrameType: TCaptureFrameType): Boolean;
begin
  AFrameType := cftKeyFrame;
  Result := False;
end;

procedure TScreenCapture.ForceKeyFrame;
begin
  FFrameCounter := FKeyFrameInterval;
end;

{$ENDIF}

end.
