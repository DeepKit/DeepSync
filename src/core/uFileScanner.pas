unit uFileScanner;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections;

type
  TFileEnumeratorCallback = reference to procedure(const FilePath: string; var Continue: Boolean);
  
  TFileScanner = class
  private
    FRootPath: string;
    FBatchSize: Integer;
    FIgnorePatterns: TArray<string>;
    // 缓存全部文件列表以支持跨批次遍历
    FAllFilesCache: TArray<string>;
    FCacheIndex: Integer;
    FCacheInitialized: Boolean;
    
    function ShouldIgnore(const FilePath: string): Boolean;
    function EnumerateDirectoryBatch(const DirPath: string; Callback: TFileEnumeratorCallback; var TotalProcessed: Integer): Boolean;
  public
    class function IsReservedDevicePath(const APath: string): Boolean; static;
    class function PathMatchesIgnorePatterns(const APath: string;
      const APatterns: TArray<string>): Boolean; static;
    constructor Create(const ARootPath: string; ABatchSize: Integer = 1000);
    
    procedure EnumerateFiles(Callback: TFileEnumeratorCallback);
    procedure GetFilesBatch(var Files: TArray<string>; var HasMore: Boolean; MaxFiles: Integer = 1000);
    
    property RootPath: string read FRootPath write FRootPath;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    property IgnorePatterns: TArray<string> read FIgnorePatterns write FIgnorePatterns;
  end;

  TFileIterator = class
  private
    FScanner: TFileScanner;
    FCurrentBatch: TArray<string>;
    FCurrentIndex: Integer;
    FHasMore: Boolean;
    FBatchSize: Integer;
    
    procedure LoadNextBatch;
  public
    constructor Create(const ARootPath: string; ABatchSize: Integer = 1000);
    destructor Destroy; override;
    
    function MoveNext: Boolean;
    function GetCurrent: string;
    procedure Reset;
    
    property Current: string read GetCurrent;
    property HasMore: Boolean read FHasMore;
  end;

implementation

uses
  System.Masks, uLogger, uExceptionHandler;

{ TFileScanner }

constructor TFileScanner.Create(const ARootPath: string; ABatchSize: Integer = 1000);
begin
  inherited Create;
  FRootPath := ARootPath;
  FBatchSize := ABatchSize;
  SetLength(FIgnorePatterns, 0);
  SetLength(FAllFilesCache, 0);
  FCacheIndex := 0;
  FCacheInitialized := False;
end;

function TFileScanner.ShouldIgnore(const FilePath: string): Boolean;
begin
  Result := PathMatchesIgnorePatterns(FilePath, FIgnorePatterns);
end;

class function TFileScanner.IsReservedDevicePath(const APath: string): Boolean;
var
  NameOnly: string;
  BaseName: string;
  NumberValue: Integer;
begin
  NameOnly := Trim(ExtractFileName(ExcludeTrailingPathDelimiter(
    StringReplace(Trim(APath), '/', '\', [rfReplaceAll]))));
  if NameOnly = '' then
    Exit(False);

  BaseName := UpperCase(ChangeFileExt(NameOnly, ''));
  if (BaseName = 'CON') or
     (BaseName = 'PRN') or
     (BaseName = 'AUX') or
     (BaseName = 'NUL') or
     (BaseName = 'CLOCK$') then
    Exit(True);

  if (Length(BaseName) = 4) and
     TryStrToInt(Copy(BaseName, 4, 1), NumberValue) and
     (NumberValue >= 1) and (NumberValue <= 9) and
     ((Copy(BaseName, 1, 3) = 'COM') or (Copy(BaseName, 1, 3) = 'LPT')) then
    Exit(True);

  Result := False;
end;

class function TFileScanner.PathMatchesIgnorePatterns(const APath: string;
  const APatterns: TArray<string>): Boolean;
var
  Pattern: string;
  NormalizedPattern: string;
  NormalizedPath: string;
  LowerBoundedPath: string;
  FileName: string;
  Segments: TArray<string>;
  Segment: string;
begin
  if IsReservedDevicePath(APath) then
    Exit(True);

  if Length(APatterns) = 0 then
    Exit(False);

  NormalizedPath := StringReplace(Trim(APath), '/', '\', [rfReplaceAll]);
  FileName := ExtractFileName(NormalizedPath);
  Segments := NormalizedPath.Split(['\']);
  LowerBoundedPath := '\' + LowerCase(NormalizedPath) + '\';

  for Pattern in APatterns do
  begin
    NormalizedPattern := StringReplace(Trim(Pattern), '/', '\', [rfReplaceAll]);
    NormalizedPattern := ExcludeTrailingPathDelimiter(NormalizedPattern);
    if NormalizedPattern = '' then
      Continue;

    if MatchesMask(FileName, NormalizedPattern) or
       MatchesMask(NormalizedPath, NormalizedPattern) then
      Exit(True);

    if (Pos('*', NormalizedPattern) = 0) and
       (Pos('?', NormalizedPattern) = 0) then
    begin
      if SameText(FileName, NormalizedPattern) then
        Exit(True);

      for Segment in Segments do
        if SameText(Segment, NormalizedPattern) then
          Exit(True);

      if (Pos('\', NormalizedPattern) > 0) and
         (Pos('\' + LowerCase(NormalizedPattern) + '\', LowerBoundedPath) > 0) then
        Exit(True);
    end;
  end;

  Result := False;
end;

function TFileScanner.EnumerateDirectoryBatch(const DirPath: string; 
  Callback: TFileEnumeratorCallback; var TotalProcessed: Integer): Boolean;
var
  SearchRec: TSearchRec;
  FullPath: string;
  Continue: Boolean;
  SubDirs: TList<string>;
  SubDir: string;
begin
  Result := True;  // True = 继续扫描
  if not TDirectory.Exists(DirPath) then Exit;
  
  SubDirs := TList<string>.Create;
  try
    Continue := True;
    
    // 先处理当前目录的文件
    if FindFirst(TPath.Combine(DirPath, '*'), faAnyFile, SearchRec) = 0 then
    begin
      try
        repeat
          if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
          begin
            FullPath := TPath.Combine(DirPath, SearchRec.Name);
            
            if (SearchRec.Attr and faDirectory) = 0 then
            begin
              // 这是文件
              if not ShouldIgnore(FullPath) then
              begin
                Inc(TotalProcessed);
                Callback(FullPath, Continue);
                if not Continue then
                begin
                  Result := False;
                  Exit;
                end;
              end;
            end
            else
            begin
              // 这是目录，记录下来稍后递归
              if not ShouldIgnore(FullPath) then
                SubDirs.Add(FullPath);
            end;
          end;
        until FindNext(SearchRec) <> 0;
      finally
        FindClose(SearchRec);
      end;
    end;
    
    // 递归处理子目录
    for SubDir in SubDirs do
    begin
      if not EnumerateDirectoryBatch(SubDir, Callback, TotalProcessed) then
      begin
        Result := False;
        Exit;
      end;
    end;
  finally
    SubDirs.Free;
  end;
end;

procedure TFileScanner.EnumerateFiles(Callback: TFileEnumeratorCallback);
var
  TotalProcessed: Integer;
begin
  if not TDirectory.Exists(FRootPath) then
  begin
    Logger.LogWarning('FileScanner', 'Root path does not exist: ' + FRootPath);
    Exit;
  end;
  
  TotalProcessed := 0;
  Logger.LogInfo('FileScanner', 'Starting file enumeration: ' + FRootPath);
  
  try
    EnumerateDirectoryBatch(FRootPath, Callback, TotalProcessed);
    Logger.LogInfo('FileScanner', Format('File enumeration completed: %d files processed', [TotalProcessed]));
  except
    on E: Exception do
      ExceptionHandler.Handle(E, 'FileScanner.EnumerateFiles:' + FRootPath);
  end;
end;

procedure TFileScanner.GetFilesBatch(var Files: TArray<string>; var HasMore: Boolean; MaxFiles: Integer = 1000);
var
  FileList: TList<string>;
  TotalProcessed: Integer;
  CountToTake, I: Integer;
begin
  Files := nil;
  HasMore := False;
  
  if not TDirectory.Exists(FRootPath) then
    Exit;
  
  // 首次调用时缓存所有文件列表
  if not FCacheInitialized then
  begin
    FileList := TList<string>.Create;
    try
      TotalProcessed := 0;
      EnumerateDirectoryBatch(FRootPath,
        procedure(const FilePath: string; var Cont: Boolean)
        begin
          FileList.Add(FilePath);
          Cont := True; // 始终枚举完整列表
        end, TotalProcessed);
      FAllFilesCache := FileList.ToArray;
      FCacheIndex := 0;
      FCacheInitialized := True;
    finally
      FileList.Free;
    end;
  end;
  
  // 如果没有更多文件
  if FCacheIndex >= Length(FAllFilesCache) then
  begin
    Files := nil;
    HasMore := False;
    Exit;
  end;
  
  // 计算本批次要返回的数量
  CountToTake := MaxFiles;
  if FCacheIndex + CountToTake > Length(FAllFilesCache) then
    CountToTake := Length(FAllFilesCache) - FCacheIndex;
  
  SetLength(Files, CountToTake);
  for I := 0 to CountToTake - 1 do
    Files[I] := FAllFilesCache[FCacheIndex + I];
  
  Inc(FCacheIndex, CountToTake);
  HasMore := FCacheIndex < Length(FAllFilesCache);
end;

{ TFileIterator }

constructor TFileIterator.Create(const ARootPath: string; ABatchSize: Integer = 1000);
begin
  inherited Create;
  FScanner := TFileScanner.Create(ARootPath, ABatchSize);
  FBatchSize := ABatchSize;
  FCurrentIndex := -1;
  SetLength(FCurrentBatch, 0);
  FHasMore := True;
  LoadNextBatch;
end;

destructor TFileIterator.Destroy;
begin
  FScanner.Free;
  inherited Destroy;
end;

procedure TFileIterator.LoadNextBatch;
begin
  FScanner.GetFilesBatch(FCurrentBatch, FHasMore, FBatchSize);
  FCurrentIndex := -1;
  
  if Length(FCurrentBatch) = 0 then
    FHasMore := False;
end;

function TFileIterator.MoveNext: Boolean;
begin
  Inc(FCurrentIndex);
  
  if FCurrentIndex >= Length(FCurrentBatch) then
  begin
    if FHasMore then
    begin
      LoadNextBatch;
      Inc(FCurrentIndex);
    end;
  end;
  
  Result := (FCurrentIndex >= 0) and (FCurrentIndex < Length(FCurrentBatch));
end;

function TFileIterator.GetCurrent: string;
begin
  if (FCurrentIndex >= 0) and (FCurrentIndex < Length(FCurrentBatch)) then
    Result := FCurrentBatch[FCurrentIndex]
  else
    Result := '';
end;

procedure TFileIterator.Reset;
begin
  FCurrentIndex := -1;
  SetLength(FCurrentBatch, 0);
  FHasMore := True;
  // 重置扫描器缓存状态
  FScanner.FCacheIndex := 0;
  FScanner.FCacheInitialized := False;
  SetLength(FScanner.FAllFilesCache, 0);
  LoadNextBatch;
end;

end.
