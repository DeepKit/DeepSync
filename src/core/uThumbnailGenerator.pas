unit uThumbnailGenerator;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

{*******************************************************************************
  DeepSync - Thumbnail Generator
  
  为快传文件列表生成缩略图预览：
  - 图片文件 (BMP/JPG/PNG/GIF/WebP)
  - 视频文件 (提取首帧)
  - 文档文件 (图标预览)
  - 其他文件 (类型图标)
  
  支持异步生成和磁盘缓存
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Hash, System.Threading,
  System.Generics.Collections, System.SyncObjs, System.Types, System.UITypes,
  FMX.Graphics, FMX.Types, FMX.Objects, FMX.Surfaces;

const
  DEFAULT_THUMBNAIL_SIZE = 64;
  MAX_THUMBNAIL_SIZE = 256;
  THUMBNAIL_QUALITY = 80;

type
  // 文件类型分类
  TFileCategory = (
    fcUnknown,
    fcImage,      // 图片文件
    fcVideo,      // 视频文件
    fcAudio,      // 音频文件
    fcDocument,   // 文档文件
    fcArchive,    // 压缩包
    fcCode,       // 代码文件
    fcExecutable  // 可执行文件
  );
  
  // 缩略图请求
  TThumbnailRequest = record
    FilePath: string;
    Width: Integer;
    Height: Integer;
    Tag: NativeInt;      // 用户自定义标签
  end;
  
  // 缩略图结果
  TThumbnailResult = record
    FilePath: string;
    Bitmap: TBitmap;
    Success: Boolean;
    ErrorMessage: string;
    Tag: NativeInt;
    FromCache: Boolean;
  end;
  
  // 缩略图完成回调
  TThumbnailCallback = reference to procedure(const Result: TThumbnailResult);
  
  // 缩略图生成器
  TThumbnailGenerator = class
  private
    FCacheDir: string;
    FDefaultSize: Integer;
    FPendingRequests: TThreadedQueue<TThumbnailRequest>;
    FWorkerThread: TThread;
    FShutdown: Boolean;
    FOnThumbnailReady: TThumbnailCallback;
    FCacheLock: TCriticalSection;
    FMemoryCache: TObjectDictionary<string, TBitmap>;
    FMaxMemoryCacheItems: Integer;
    
    function GetCacheKey(const AFilePath: string; AWidth, AHeight: Integer): string;
    function GetCachePath(const ACacheKey: string): string;
    function LoadFromCache(const ACacheKey: string): TBitmap;
    procedure SaveToCache(const ACacheKey: string; ABitmap: TBitmap);
    function GenerateThumbnail(const AFilePath: string; AWidth, AHeight: Integer): TBitmap;
    function GenerateImageThumbnail(const AFilePath: string; AWidth, AHeight: Integer): TBitmap;
    function GenerateIconThumbnail(ACategory: TFileCategory; AWidth, AHeight: Integer): TBitmap;
    procedure WorkerThreadProc;
    procedure NotifyResult(const AResult: TThumbnailResult);
  public
    constructor Create(const ACacheDir: string = '');
    destructor Destroy; override;
    
    // 同步生成缩略图
    function GetThumbnail(const AFilePath: string; AWidth: Integer = 0; AHeight: Integer = 0): TBitmap;
    
    // 异步生成缩略图
    procedure RequestThumbnail(const AFilePath: string; ATag: NativeInt = 0;
      AWidth: Integer = 0; AHeight: Integer = 0);
    
    // 批量请求
    procedure RequestThumbnails(const AFilePaths: TArray<string>; AWidth: Integer = 0; AHeight: Integer = 0);
    
    // 缓存管理
    procedure ClearMemoryCache;
    procedure ClearDiskCache;
    function GetCacheSize: Int64;
    
    // 工具方法
    class function GetFileCategory(const AFilePath: string): TFileCategory;
    class function GetFileExtIcon(const AExt: string): string;
    class function CanGenerateThumbnail(const AFilePath: string): Boolean;
    
    property DefaultSize: Integer read FDefaultSize write FDefaultSize;
    property CacheDir: string read FCacheDir;
    property MaxMemoryCacheItems: Integer read FMaxMemoryCacheItems write FMaxMemoryCacheItems;
    property OnThumbnailReady: TThumbnailCallback read FOnThumbnailReady write FOnThumbnailReady;
  end;

// 全局实例
function ThumbnailGen: TThumbnailGenerator;

implementation

uses
  System.Math, FMX.Utils;

var
  GThumbnailGen: TThumbnailGenerator = nil;
  GThumbnailGenLock: TCriticalSection = nil;

function ThumbnailGen: TThumbnailGenerator;
begin
  if GThumbnailGen = nil then
  begin
    GThumbnailGenLock.Enter;
    try
      if GThumbnailGen = nil then
        GThumbnailGen := TThumbnailGenerator.Create;
    finally
      GThumbnailGenLock.Leave;
    end;
  end;
  Result := GThumbnailGen;
end;

{ TThumbnailGenerator }

constructor TThumbnailGenerator.Create(const ACacheDir: string);
begin
  inherited Create;
  
  if ACacheDir <> '' then
    FCacheDir := ACacheDir
  else
    FCacheDir := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetCachePath, 'DeepSync' + PathDelim + 'thumbnails');
  
  if not TDirectory.Exists(FCacheDir) then
    TDirectory.CreateDirectory(FCacheDir);
  
  FDefaultSize := DEFAULT_THUMBNAIL_SIZE;
  FMaxMemoryCacheItems := 100;
  FShutdown := False;
  
  FCacheLock := TCriticalSection.Create;
  FMemoryCache := TObjectDictionary<string, TBitmap>.Create([doOwnsValues]);
  // 使用超时参数：队列大小100，推送超时1秒，弹出超时500毫秒
  FPendingRequests := TThreadedQueue<TThumbnailRequest>.Create(100, 1000, 500);
  
  // 启动工作线程
  FWorkerThread := TThread.CreateAnonymousThread(WorkerThreadProc);
  FWorkerThread.FreeOnTerminate := False;
  FWorkerThread.Start;
end;

destructor TThumbnailGenerator.Destroy;
var
  EmptyReq: TThumbnailRequest;
begin
  FShutdown := True;
  
  // 清除回调防止在关闭过程中调用
  FOnThumbnailReady := nil;
  
  // 添加空请求以唤醒工作线程
  if Assigned(FPendingRequests) then
  begin
    EmptyReq.FilePath := '';
    EmptyReq.Width := 0;
    EmptyReq.Height := 0;
    EmptyReq.Tag := 0;
    FPendingRequests.PushItem(EmptyReq);
  end;
  
  if Assigned(FWorkerThread) then
  begin
    FWorkerThread.WaitFor;
    FreeAndNil(FWorkerThread);
  end;
  
  FreeAndNil(FPendingRequests);
  FreeAndNil(FMemoryCache);
  FreeAndNil(FCacheLock);
  
  inherited;
end;

function TThumbnailGenerator.GetCacheKey(const AFilePath: string; AWidth, AHeight: Integer): string;
var
  FileTime: TDateTime;
  FileSize: Int64;
  HashInput: string;
begin
  try
    FileTime := TFile.GetLastWriteTime(AFilePath);
    FileSize := TFile.GetSize(AFilePath);
  except
    FileTime := 0;
    FileSize := 0;
  end;
  
  HashInput := Format('%s|%d|%d|%.6f|%d', [
    LowerCase(AFilePath), AWidth, AHeight, FileTime, FileSize
  ]);
  
  Result := THashMD5.GetHashString(HashInput);
end;

function TThumbnailGenerator.GetCachePath(const ACacheKey: string): string;
begin
  Result := System.IOUtils.TPath.Combine(FCacheDir, ACacheKey + '.thumb');
end;

function TThumbnailGenerator.LoadFromCache(const ACacheKey: string): TBitmap;
var
  CachePath: string;
  Stream: TFileStream;
begin
  Result := nil;
  
  // 先检查内存缓存
  FCacheLock.Enter;
  try
    if FMemoryCache.TryGetValue(ACacheKey, Result) then
    begin
      // 返回副本
      var Copy := TBitmap.Create;
      Copy.Assign(Result);
      Exit(Copy);
    end;
  finally
    FCacheLock.Leave;
  end;
  
  // 检查磁盘缓存
  CachePath := GetCachePath(ACacheKey);
  if TFile.Exists(CachePath) then
  begin
    try
      Stream := TFileStream.Create(CachePath, fmOpenRead or fmShareDenyNone);
      try
        Result := TBitmap.Create;
        Result.LoadFromStream(Stream);
      finally
        Stream.Free;
      end;
    except
      FreeAndNil(Result);
    end;
  end;
end;

procedure TThumbnailGenerator.SaveToCache(const ACacheKey: string; ABitmap: TBitmap);
var
  CachePath: string;
  Stream: TFileStream;
  CacheCopy: TBitmap;
begin
  if ABitmap = nil then Exit;
  
  // 保存到内存缓存
  FCacheLock.Enter;
  try
    // 限制内存缓存大小
    if FMemoryCache.Count >= FMaxMemoryCacheItems then
    begin
      // 简单策略：清空一半
      var Keys := FMemoryCache.Keys.ToArray;
      for var I := 0 to Length(Keys) div 2 do
        FMemoryCache.Remove(Keys[I]);
    end;
    
    CacheCopy := TBitmap.Create;
    CacheCopy.Assign(ABitmap);
    FMemoryCache.AddOrSetValue(ACacheKey, CacheCopy);
  finally
    FCacheLock.Leave;
  end;
  
  // 保存到磁盘缓存
  CachePath := GetCachePath(ACacheKey);
  try
    Stream := TFileStream.Create(CachePath, fmCreate);
    try
      ABitmap.SaveToStream(Stream);
    finally
      Stream.Free;
    end;
  except
    // 忽略缓存保存错误
  end;
end;

function TThumbnailGenerator.GenerateThumbnail(const AFilePath: string; 
  AWidth, AHeight: Integer): TBitmap;
var
  Category: TFileCategory;
begin
  Result := nil;
  
  if not TFile.Exists(AFilePath) then Exit;
  
  if AWidth <= 0 then AWidth := FDefaultSize;
  if AHeight <= 0 then AHeight := FDefaultSize;
  
  Category := GetFileCategory(AFilePath);
  
  case Category of
    fcImage:
      Result := GenerateImageThumbnail(AFilePath, AWidth, AHeight);
    fcVideo:
      // 视频缩略图需要 FFmpeg 或 DirectShow，暂用图标
      Result := GenerateIconThumbnail(fcVideo, AWidth, AHeight);
    else
      Result := GenerateIconThumbnail(Category, AWidth, AHeight);
  end;
end;

function TThumbnailGenerator.GenerateImageThumbnail(const AFilePath: string; 
  AWidth, AHeight: Integer): TBitmap;
var
  OrigBitmap: TBitmap;
  Scale: Single;
  NewWidth, NewHeight: Integer;
  SrcRect, DstRect: TRectF;
begin
  Result := nil;
  OrigBitmap := TBitmap.Create;
  try
    try
      OrigBitmap.LoadFromFile(AFilePath);
    except
      Exit;
    end;
    
    if (OrigBitmap.Width = 0) or (OrigBitmap.Height = 0) then Exit;
    
    // 计算缩放比例，保持宽高比
    Scale := Min(AWidth / OrigBitmap.Width, AHeight / OrigBitmap.Height);
    NewWidth := Round(OrigBitmap.Width * Scale);
    NewHeight := Round(OrigBitmap.Height * Scale);
    
    if NewWidth < 1 then NewWidth := 1;
    if NewHeight < 1 then NewHeight := 1;
    
    Result := TBitmap.Create(NewWidth, NewHeight);
    Result.Clear(TAlphaColorRec.White);
    
    SrcRect := RectF(0, 0, OrigBitmap.Width, OrigBitmap.Height);
    DstRect := RectF(0, 0, NewWidth, NewHeight);
    
    if Result.Canvas.BeginScene then
    try
      Result.Canvas.DrawBitmap(OrigBitmap, SrcRect, DstRect, 1.0);
    finally
      Result.Canvas.EndScene;
    end;
  finally
    OrigBitmap.Free;
  end;
end;

function TThumbnailGenerator.GenerateIconThumbnail(ACategory: TFileCategory; 
  AWidth, AHeight: Integer): TBitmap;
var
  IconChar: string;
  TextRect: TRectF;
begin
  Result := TBitmap.Create(AWidth, AHeight);
  
  // 根据类别选择图标字符和颜色
  case ACategory of
    fcImage:     IconChar := '🖼';
    fcVideo:     IconChar := '🎬';
    fcAudio:     IconChar := '🎵';
    fcDocument:  IconChar := '📄';
    fcArchive:   IconChar := '📦';
    fcCode:      IconChar := '📝';
    fcExecutable:IconChar := '⚙';
  else
    IconChar := '📁';
  end;
  
  // 绘制简单背景和图标
  if Result.Canvas.BeginScene then
  try
    Result.Canvas.Clear(TAlphaColorRec.White);
    
    // 绘制边框
    Result.Canvas.Stroke.Color := TAlphaColorRec.Silver;
    Result.Canvas.Stroke.Thickness := 1;
    Result.Canvas.DrawRect(RectF(0, 0, AWidth, AHeight), 4, 4, AllCorners, 1.0);
    
    // 绘制图标文字 (简化实现)
    Result.Canvas.Fill.Color := TAlphaColorRec.Gray;
    TextRect := RectF(0, 0, AWidth, AHeight);
    Result.Canvas.FillText(TextRect, IconChar, False, 1.0, [], TTextAlign.Center, TTextAlign.Center);
  finally
    Result.Canvas.EndScene;
  end;
end;

procedure TThumbnailGenerator.WorkerThreadProc;
var
  Request: TThumbnailRequest;
  LResult: TThumbnailResult;
  CacheKey: string;
  Thumbnail: TBitmap;
  WaitRes: TWaitResult;
begin
  while not FShutdown do
  begin
    // 使用超时弹出，让线程有机会检查 FShutdown
    WaitRes := FPendingRequests.PopItem(Request);
    
    // 检查关闭标志
    if FShutdown then
      Break;
      
    // 超时时继续循环
    if WaitRes = TWaitResult.wrTimeout then
      Continue;
      
    if WaitRes <> TWaitResult.wrSignaled then
      Continue;
      
    // 空请求表示唤醒信号
    if Request.FilePath = '' then
      Continue;
    
    // 再次检查关闭标志
    if FShutdown then
      Break;
    
    LResult.FilePath := Request.FilePath;
    LResult.Tag := Request.Tag;
    LResult.Bitmap := nil;
    LResult.Success := False;
    LResult.ErrorMessage := '';
    LResult.FromCache := False;
    
    try
      CacheKey := GetCacheKey(Request.FilePath, Request.Width, Request.Height);
      
      if FShutdown then Break;
      
      // 尝试从缓存加载
      Thumbnail := LoadFromCache(CacheKey);
      if Thumbnail <> nil then
      begin
        LResult.Bitmap := Thumbnail;
        LResult.Success := True;
        LResult.FromCache := True;
      end
      else
      begin
        if FShutdown then Break;
        
        // 生成新缩略图
        Thumbnail := GenerateThumbnail(Request.FilePath, Request.Width, Request.Height);
        if Thumbnail <> nil then
        begin
          if not FShutdown then
            SaveToCache(CacheKey, Thumbnail);
          LResult.Bitmap := Thumbnail;
          LResult.Success := True;
          LResult.FromCache := False;
        end
        else
        begin
          LResult.Success := False;
          LResult.ErrorMessage := 'Failed to generate thumbnail';
        end;
      end;
    except
      on E: Exception do
      begin
        LResult.Success := False;
        LResult.ErrorMessage := E.Message;
      end;
    end;
    
    if not FShutdown then
      NotifyResult(LResult)
    else if LResult.Bitmap <> nil then
      LResult.Bitmap.Free;
  end;
end;

procedure TThumbnailGenerator.NotifyResult(const AResult: TThumbnailResult);
var
  LResult: TThumbnailResult;
  LCallback: TThumbnailCallback;
  LProc: TThreadProcedure;
begin
  if Assigned(FOnThumbnailReady) then
  begin
    LResult := AResult;
    LCallback := FOnThumbnailReady;
    LProc := procedure
      begin
        if Assigned(LCallback) then
          LCallback(LResult);
      end;
    TThread.Queue(nil, LProc);
  end
  else
  begin
    // 如果没有回调，释放位图
    if AResult.Bitmap <> nil then
      AResult.Bitmap.Free;
  end;
end;

function TThumbnailGenerator.GetThumbnail(const AFilePath: string; 
  AWidth, AHeight: Integer): TBitmap;
var
  CacheKey: string;
begin
  if AWidth <= 0 then AWidth := FDefaultSize;
  if AHeight <= 0 then AHeight := FDefaultSize;
  
  CacheKey := GetCacheKey(AFilePath, AWidth, AHeight);
  
  // 尝试从缓存加载
  Result := LoadFromCache(CacheKey);
  if Result <> nil then Exit;
  
  // 生成新缩略图
  Result := GenerateThumbnail(AFilePath, AWidth, AHeight);
  if Result <> nil then
    SaveToCache(CacheKey, Result);
end;

procedure TThumbnailGenerator.RequestThumbnail(const AFilePath: string; ATag: NativeInt;
  AWidth, AHeight: Integer);
var
  Request: TThumbnailRequest;
begin
  Request.FilePath := AFilePath;
  Request.Width := IfThen(AWidth > 0, AWidth, FDefaultSize);
  Request.Height := IfThen(AHeight > 0, AHeight, FDefaultSize);
  Request.Tag := ATag;
  
  FPendingRequests.PushItem(Request);
end;

procedure TThumbnailGenerator.RequestThumbnails(const AFilePaths: TArray<string>; 
  AWidth, AHeight: Integer);
var
  FilePath: string;
begin
  for FilePath in AFilePaths do
    RequestThumbnail(FilePath, 0, AWidth, AHeight);
end;

procedure TThumbnailGenerator.ClearMemoryCache;
begin
  FCacheLock.Enter;
  try
    FMemoryCache.Clear;
  finally
    FCacheLock.Leave;
  end;
end;

procedure TThumbnailGenerator.ClearDiskCache;
var
  Files: TArray<string>;
  FilePath: string;
begin
  try
    Files := TDirectory.GetFiles(FCacheDir, '*.thumb');
    for FilePath in Files do
      TFile.Delete(FilePath);
  except
    // 忽略清理错误
  end;
end;

function TThumbnailGenerator.GetCacheSize: Int64;
var
  Files: TArray<string>;
  FilePath: string;
begin
  Result := 0;
  try
    Files := TDirectory.GetFiles(FCacheDir, '*.thumb');
    for FilePath in Files do
      Result := Result + TFile.GetSize(FilePath);
  except
    Result := 0;
  end;
end;

class function TThumbnailGenerator.GetFileCategory(const AFilePath: string): TFileCategory;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(AFilePath));
  
  // 图片
  if Ext.IsEmpty then
    Exit(fcUnknown);
    
  if (Ext = '.jpg') or (Ext = '.jpeg') or (Ext = '.png') or 
     (Ext = '.gif') or (Ext = '.bmp') or (Ext = '.webp') or
     (Ext = '.ico') or (Ext = '.tiff') or (Ext = '.svg') then
    Exit(fcImage);
  
  // 视频
  if (Ext = '.mp4') or (Ext = '.avi') or (Ext = '.mkv') or 
     (Ext = '.mov') or (Ext = '.wmv') or (Ext = '.flv') or
     (Ext = '.webm') or (Ext = '.m4v') then
    Exit(fcVideo);
  
  // 音频
  if (Ext = '.mp3') or (Ext = '.wav') or (Ext = '.flac') or 
     (Ext = '.aac') or (Ext = '.ogg') or (Ext = '.wma') or
     (Ext = '.m4a') then
    Exit(fcAudio);
  
  // 文档
  if (Ext = '.doc') or (Ext = '.docx') or (Ext = '.xls') or 
     (Ext = '.xlsx') or (Ext = '.ppt') or (Ext = '.pptx') or
     (Ext = '.pdf') or (Ext = '.txt') or (Ext = '.rtf') then
    Exit(fcDocument);
  
  // 压缩包
  if (Ext = '.zip') or (Ext = '.rar') or (Ext = '.7z') or 
     (Ext = '.tar') or (Ext = '.gz') or (Ext = '.bz2') then
    Exit(fcArchive);
  
  // 代码
  if (Ext = '.pas') or (Ext = '.dpr') or (Ext = '.c') or 
     (Ext = '.cpp') or (Ext = '.h') or (Ext = '.py') or
     (Ext = '.js') or (Ext = '.ts') or (Ext = '.java') or
     (Ext = '.cs') or (Ext = '.go') or (Ext = '.rs') then
    Exit(fcCode);
  
  // 可执行文件
  if (Ext = '.exe') or (Ext = '.dll') or (Ext = '.bat') or 
     (Ext = '.cmd') or (Ext = '.ps1') or (Ext = '.sh') then
    Exit(fcExecutable);
  
  Result := fcUnknown;
end;

class function TThumbnailGenerator.GetFileExtIcon(const AExt: string): string;
var
  Category: TFileCategory;
begin
  Category := GetFileCategory('test' + AExt);
  case Category of
    fcImage:     Result := '🖼';
    fcVideo:     Result := '🎬';
    fcAudio:     Result := '🎵';
    fcDocument:  Result := '📄';
    fcArchive:   Result := '📦';
    fcCode:      Result := '📝';
    fcExecutable:Result := '⚙';
  else
    Result := '📁';
  end;
end;

class function TThumbnailGenerator.CanGenerateThumbnail(const AFilePath: string): Boolean;
begin
  Result := GetFileCategory(AFilePath) = fcImage;
end;

initialization
  GThumbnailGenLock := TCriticalSection.Create;

finalization
  FreeAndNil(GThumbnailGen);
  FreeAndNil(GThumbnailGenLock);

end.
