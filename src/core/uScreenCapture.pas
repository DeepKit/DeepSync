unit uScreenCapture;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  Winapi.Windows, Winapi.GDIPAPI, Winapi.GDIPOBJ, Winapi.Messages,
  Winapi.DwmApi, Winapi.MultiMon,
  Vcl.Graphics, Vcl.Imaging.jpeg;

type
  // 显示器信息
  TMonitorInfo = record
    Index: Integer;
    Name: string;
    Bounds: TRect;
    IsPrimary: Boolean;
  end;
  
  // 窗口信息
  TWindowInfo = record
    Handle: HWND;
    Title: string;
    ClassName: string;
    Bounds: TRect;
    IsVisible: Boolean;
  end;
  
  // 捕获源类型
  TCaptureSourceType = (cstFullScreen, cstMonitor, cstWindow, cstRegion);
  
  TScreenCapture = class
  private
    FLastBitmap: TBitmap;
    FJPEGQuality: Integer;
    FCaptureRect: TRect;
    FSourceType: TCaptureSourceType;
    FMonitorIndex: Integer;
    FWindowHandle: HWND;
    FMonitors: TList<TMonitorInfo>;
    FWindows: TList<TWindowInfo>;
    procedure RefreshMonitorList;
    procedure RefreshWindowList;
    function CaptureMonitor(MonitorIndex: Integer): TBitmap;
    function CaptureWindow(WndHandle: HWND): TBitmap;
  public
    constructor Create;
    destructor Destroy; override;
    
    function CaptureScreen: TBitmap;
    function CaptureToJPEG: TMemoryStream;
    function CaptureToStream(AStream: TStream): Boolean;
    
    // 设置捕获源
    procedure SetCaptureFullScreen;
    procedure SetCaptureMonitor(MonitorIndex: Integer);
    procedure SetCaptureWindow(WndHandle: HWND);
    procedure SetCaptureRegion(const ARect: TRect);
    
    // 获取可用源列表
    function GetMonitors: TArray<TMonitorInfo>;
    function GetWindows: TArray<TWindowInfo>;
    
    class function GetScreenWidth: Integer;
    class function GetScreenHeight: Integer;
    class function GetScreenRect: TRect;
    class function GetVirtualScreenRect: TRect;
    
    property JPEGQuality: Integer read FJPEGQuality write FJPEGQuality;
    property CaptureRect: TRect read FCaptureRect;
    property SourceType: TCaptureSourceType read FSourceType;
    property MonitorIndex: Integer read FMonitorIndex;
    property WindowHandle: HWND read FWindowHandle;
  end;

implementation

const
  PW_RENDERFULLCONTENT = $00000002;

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
    Info.Name := Format('显示器 %d', [Info.Index + 1]);
    if MonInfo.szDevice[0] <> #0 then
      Info.Name := Info.Name + ' (' + string(MonInfo.szDevice) + ')';
    Info.Bounds := MonInfo.rcMonitor;
    Info.IsPrimary := (MonInfo.dwFlags and MONITORINFOF_PRIMARY) <> 0;
    if Info.IsPrimary then
      Info.Name := Info.Name + ' [主屏]';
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
  FJPEGQuality := 60;
  FSourceType := cstFullScreen;
  FMonitorIndex := 0;
  FWindowHandle := 0;
  FCaptureRect := GetVirtualScreenRect;
  FMonitors := TList<TMonitorInfo>.Create;
  FWindows := TList<TWindowInfo>.Create;
  RefreshMonitorList;
end;

destructor TScreenCapture.Destroy;
begin
  FreeAndNil(FWindows);
  FreeAndNil(FMonitors);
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

procedure TScreenCapture.SetCaptureWindow(WndHandle: HWND);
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

function TScreenCapture.CaptureWindow(WndHandle: HWND): TBitmap;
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

end.
