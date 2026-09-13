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
    FIncludePatterns: TArray<string>;
    // 缓存全部文件列表以支持跨批次遍历
    FAllFilesCache: TArray<string>;
    FCacheIndex: Integer;
    FCacheInitialized: Boolean;
    
    function ShouldIgnore(const FilePath: string): Boolean;
    function ShouldInclude(const FilePath: string): Boolean;
    function EnumerateDirectoryBatch(const DirPath: string; Callback: TFileEnumeratorCallback; var TotalProcessed: Integer): Boolean;
  public
    class function IsReservedDevicePath(const APath: string): Boolean; static;
    class function PathMatchesIgnorePatterns(const APath: string;
      const APatterns: TArray<string>): Boolean; static;
    class function PathMatchesIncludePatterns(const APath: string;
      const APatterns: TArray<string>): Boolean; static;
    class function MatchesPattern(const APath, APattern: string): Boolean; static;
    constructor Create(const ARootPath: string; ABatchSize: Integer = 1000);
    
    procedure EnumerateFiles(Callback: TFileEnumeratorCallback);
    procedure GetFilesBatch(var Files: TArray<string>; var HasMore: Boolean; MaxFiles: Integer = 1000);
    
    property RootPath: string read FRootPath write FRootPath;
    property BatchSize: Integer read FBatchSize write FBatchSize;
    property IgnorePatterns: TArray<string> read FIgnorePatterns write FIgnorePatterns;
    property IncludePatterns: TArray<string> read FIncludePatterns write FIncludePatterns;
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
  System.Masks, System.Generics.Defaults, uLogger, uExceptionHandler;

{ TFileScanner }

constructor TFileScanner.Create(const ARootPath: string; ABatchSize: Integer = 1000);
begin
  inherited Create;
  FRootPath := ARootPath;
  FBatchSize := ABatchSize;
  SetLength(FIgnorePatterns, 0);
  SetLength(FIncludePatterns, 0);
  SetLength(FAllFilesCache, 0);
  FCacheIndex := 0;
  FCacheInitialized := False;
end;

function TFileScanner.ShouldIgnore(const FilePath: string): Boolean;
begin
  Result := PathMatchesIgnorePatterns(FilePath, FIgnorePatterns);
end;

function TFileScanner.ShouldInclude(const FilePath: string): Boolean;
begin
  Result := PathMatchesIncludePatterns(FilePath, FIncludePatterns);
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

class function TFileScanner.MatchesPattern(const APath, APattern: string): Boolean;
var
  NormalizedPath: string;
  LowerBoundedPath: string;
  FileName: string;
  Segments: TArray<string>;
  Segment: string;
  CleanPattern: string;
  Prefix: string;
begin
  Result := False;
  var RawPattern := Trim(APattern);
  if RawPattern = '' then Exit(False);

  CleanPattern := StringReplace(RawPattern, '/', '\', [rfReplaceAll]);
  CleanPattern := ExcludeTrailingPathDelimiter(CleanPattern);
  if CleanPattern = '' then Exit(False);

  NormalizedPath := StringReplace(Trim(APath), '/', '\', [rfReplaceAll]);
  FileName := ExtractFileName(NormalizedPath);
  Segments := NormalizedPath.Split(['\']);
  LowerBoundedPath := '\' + LowerCase(NormalizedPath) + '\';

  // 处理 ** 前缀: **\*.txt 等价于 *.txt
  if CleanPattern.StartsWith('**\') then
    CleanPattern := Copy(CleanPattern, 4, MaxInt)
  else if CleanPattern = '**' then
    Exit(True);

  // 1. 单组件模式 (不含路径分隔符 \): 如 *.log, *.dcu, node_modules, pytest-*
  if Pos('\', CleanPattern) = 0 then
  begin
    // 匹配文件名 (或目录名)
    if MatchesMask(FileName, CleanPattern) then
      Exit(True);

    // 匹配路径中的任一分段 (例如 node_modules, __history, 或匹配 pytest-* 的子目录)
    for Segment in Segments do
    begin
      if (Segment <> '') and MatchesMask(Segment, CleanPattern) then
        Exit(True);
    end;
  end
  else
  begin
    // 2. 多组件模式 (含路径分隔符 \): 如 .claude\worktrees, docs\*.md, dir\**
    // 2.1 尾部 ** 处理: 如 dir\** -> 匹配 \dir\ 及其下所有内容
    if CleanPattern.EndsWith('\**') then
    begin
      Prefix := Copy(CleanPattern, 1, Length(CleanPattern) - 3);
      if Pos('\' + LowerCase(Prefix) + '\', LowerBoundedPath) > 0 then
        Exit(True);
    end;

    // 2.2 直接整路径或尾部路径 MatchesMask
    if MatchesMask(NormalizedPath, CleanPattern) or
       MatchesMask(NormalizedPath, '*\' + CleanPattern) then
      Exit(True);

    // 2.3 无通配符时的路径段包含匹配: 如 \.claude\worktrees\
    if (Pos('*', CleanPattern) = 0) and (Pos('?', CleanPattern) = 0) then
    begin
      if Pos('\' + LowerCase(CleanPattern) + '\', LowerBoundedPath) > 0 then
        Exit(True);
      if LowerBoundedPath.EndsWith('\' + LowerCase(CleanPattern) + '\') then
        Exit(True);
    end;
  end;
end;

class function TFileScanner.PathMatchesIgnorePatterns(const APath: string;
  const APatterns: TArray<string>): Boolean;
var
  Pattern: string;
begin
  if IsReservedDevicePath(APath) then
    Exit(True);

  if Length(APatterns) = 0 then
    Exit(False);

  for Pattern in APatterns do
  begin
    if MatchesPattern(APath, Pattern) then
      Exit(True);
  end;

  Result := False;
end;

class function TFileScanner.PathMatchesIncludePatterns(const APath: string;
  const APatterns: TArray<string>): Boolean;
var
  Pattern: string;
begin
  if Length(APatterns) = 0 then
    Exit(True);

  for Pattern in APatterns do
  begin
    if MatchesPattern(APath, Pattern) then
      Exit(True);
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

    // 全局字典序遍历 (缺陷F 流式归并比对前提):
    // ScanOnly 双游标归并要求磁盘扫描产出的相对路径序 == 基线
    // GetFileStatePathsPaged 的 `ORDER BY file_path` 序 (SQLite BINARY/字节序)。
    // 绝对路径与相对路径共享同前缀, 字典序一致; 故对每个目录的条目名按
    // 二进制序 (CompareStr, 非 AnsiCompareStr 的区域不敏感序) 排序, 并把文件
    // 与子目录合并进同一有序列表后顺序处理——文件直接回调、子目录就地递归——
    // 即可在 DFS 中自然产出全局扁平字典序, 与基线 keyset 序对齐。
    // (例: 目录含 b.txt / 子目录 a / c.txt => 序 a\* , b.txt, c.txt; 而非
    //   "先文件后子目录"导致的 b.txt,c.txt,a\* 错序。)
    // 内存: 每目录一瞬持该目录条目列表 (有界), 不全量缓存。
    if FindFirst(TPath.Combine(DirPath, '*'), faAnyFile, SearchRec) = 0 then
    begin
      try
        repeat
          if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
          begin
            FullPath := TPath.Combine(DirPath, SearchRec.Name);

            if (SearchRec.Attr and faDirectory) = 0 then
            begin
              // 文件: 收集 (排除检查 + 包含检查)
              if (not ShouldIgnore(FullPath)) and ShouldInclude(FullPath) then
                SubDirs.Add(#0 + FullPath)  // #0 前缀标记=文件
            end
            else
            begin
              // 目录: 收集 (仅排除检查剪枝)
              if not ShouldIgnore(FullPath) then
                SubDirs.Add(#1 + FullPath)  // #1 前缀标记=目录
            end;
          end;
        until FindNext(SearchRec) <> 0;
      finally
        FindClose(SearchRec);
      end;
    end;

    // 按条目名二进制序排序。#0 < #1, 故同名时文件先于目录回调, 与 SQLite
    // BINARY 下 'name.txt'<'name\...' 一致 ('.'(0x2E) < '\'(0x5C))。
    SubDirs.Sort(TComparer<string>.Construct(
      function(const L, R: string): Integer
      var
        LN, RN: string;
      begin
        LN := Copy(L, 2, MaxInt);   // 去标记前缀, 取条目全路径名
        RN := Copy(R, 2, MaxInt);
        Result := CompareStr(LN, RN);  // 二进制序, 对齐 SQLite BINARY
        if Result = 0 then            // 名相同时: 文件 (#0) 先于目录 (#1)
          Result := Ord(L[1]) - Ord(R[1]);
      end));

    // 顺序处理: 文件直接回调, 目录就地递归 (产出该子树的全局字典序段)
    for SubDir in SubDirs do
    begin
      if SubDir[1] = #0 then
      begin
        FullPath := Copy(SubDir, 2, MaxInt);
        Inc(TotalProcessed);
        Callback(FullPath, Continue);
        if not Continue then
        begin
          Result := False;
          Exit;
        end;
      end
      else
      begin
        if not EnumerateDirectoryBatch(Copy(SubDir, 2, MaxInt), Callback, TotalProcessed) then
        begin
          Result := False;
          Exit;
        end;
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
