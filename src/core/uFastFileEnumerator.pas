unit uFastFileEnumerator;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections;

type
  TFastFileEnumerator = class
  public
    /// <summary>获取目录下所有文件（递归）</summary>
    class function GetFiles(const APath: string; ARecursive: Boolean = True): TArray<string>;
    
    /// <summary>获取目录下所有子目录（递归）</summary>
    class function GetDirectories(const APath: string; ARecursive: Boolean = True): TArray<string>;
    
    /// <summary>获取目录下所有文件和目录</summary>
    class procedure EnumerateAll(const APath: string; ARecursive: Boolean;
      out Files, Dirs: TArray<string>);
      
    /// <summary>迭代枚举文件（支持回调，可中断）</summary>
    class procedure EnumerateFiles(const APath: string; ARecursive: Boolean;
      const ACallback: TProc<string, Boolean{var Continue}>); overload;
      
    /// <summary>迭代枚举文件（支持函数回调）</summary>
    class procedure EnumerateFiles(const APath: string; ARecursive: Boolean;
      const ACallback: TFunc<string, Boolean>); overload;
  end;

implementation

{ TFastFileEnumerator }

class function TFastFileEnumerator.GetFiles(const APath: string; ARecursive: Boolean): TArray<string>;
var
  Files, Dirs: TArray<string>;
begin
  EnumerateAll(APath, ARecursive, Files, Dirs);
  Result := Files;
end;

class function TFastFileEnumerator.GetDirectories(const APath: string; ARecursive: Boolean): TArray<string>;
var
  Files, Dirs: TArray<string>;
begin
  EnumerateAll(APath, ARecursive, Files, Dirs);
  Result := Dirs;
end;

class procedure TFastFileEnumerator.EnumerateAll(const APath: string; ARecursive: Boolean;
  out Files, Dirs: TArray<string>);
var
  FileList: TList<string>;
  DirList: TList<string>;
  PendingDirs: TList<string>;
  SearchRec: TSearchRec;
  CurrentDir: string;
  FullPath: string;
  SearchPath: string;
begin
  FileList := TList<string>.Create;
  DirList := TList<string>.Create;
  PendingDirs := TList<string>.Create;
  try
    // 使用非递归方式处理以避免栈溢出
    PendingDirs.Add(APath);
    
    while PendingDirs.Count > 0 do
    begin
      CurrentDir := PendingDirs[0];
      PendingDirs.Delete(0);
      
      // 确保路径以反斜杠结尾
      if (CurrentDir <> '') and not CurrentDir.EndsWith('\') then
        SearchPath := CurrentDir + '\*'
      else
        SearchPath := CurrentDir + '*';
      
      if FindFirst(SearchPath, faAnyFile, SearchRec) = 0 then
      begin
        try
          repeat
            if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
            begin
              if CurrentDir.EndsWith('\') then
                FullPath := CurrentDir + SearchRec.Name
              else
                FullPath := CurrentDir + '\' + SearchRec.Name;
              
              if (SearchRec.Attr and faDirectory) <> 0 then
              begin
                // 是目录
                DirList.Add(FullPath);
                if ARecursive then
                  PendingDirs.Add(FullPath);
              end
              else
              begin
                // 是文件
                FileList.Add(FullPath);
              end;
            end;
          until FindNext(SearchRec) <> 0;
        finally
          System.SysUtils.FindClose(SearchRec);
        end;
      end;
    end;
    
    Files := FileList.ToArray;
    Dirs := DirList.ToArray;
  finally
    FileList.Free;
    DirList.Free;
    PendingDirs.Free;
  end;
end;

class procedure TFastFileEnumerator.EnumerateFiles(const APath: string; ARecursive: Boolean;
  const ACallback: TProc<string, Boolean>);
var
  PendingDirs: TList<string>;
  SearchRec: TSearchRec;
  CurrentDir: string;
  FullPath: string;
  SearchPath: string;
  Continue: Boolean;
begin
  PendingDirs := TList<string>.Create;
  try
    Continue := True;
    PendingDirs.Add(APath);
    
    while (PendingDirs.Count > 0) and Continue do
    begin
      CurrentDir := PendingDirs[0];
      PendingDirs.Delete(0);
      
      if (CurrentDir <> '') and not CurrentDir.EndsWith('\') then
        SearchPath := CurrentDir + '\*'
      else
        SearchPath := CurrentDir + '*';
      
      if FindFirst(SearchPath, faAnyFile, SearchRec) = 0 then
      begin
        try
          repeat
            if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
            begin
              if CurrentDir.EndsWith('\') then
                FullPath := CurrentDir + SearchRec.Name
              else
                FullPath := CurrentDir + '\' + SearchRec.Name;
              
              if (SearchRec.Attr and faDirectory) <> 0 then
              begin
                if ARecursive then
                  PendingDirs.Add(FullPath);
              end
              else
              begin
                ACallback(FullPath, Continue);
                if not Continue then Break;
              end;
            end;
          until FindNext(SearchRec) <> 0;
        finally
          System.SysUtils.FindClose(SearchRec);
        end;
      end;
    end;
  finally
    PendingDirs.Free;
  end;
end;

class procedure TFastFileEnumerator.EnumerateFiles(const APath: string; ARecursive: Boolean;
  const ACallback: TFunc<string, Boolean>);
var
  PendingDirs: TList<string>;
  SearchRec: TSearchRec;
  CurrentDir: string;
  FullPath: string;
  SearchPath: string;
  Continue: Boolean;
begin
  PendingDirs := TList<string>.Create;
  try
    Continue := True;
    PendingDirs.Add(APath);
    
    while (PendingDirs.Count > 0) and Continue do
    begin
      CurrentDir := PendingDirs[0];
      PendingDirs.Delete(0);
      
      if (CurrentDir <> '') and not CurrentDir.EndsWith('\') then
        SearchPath := CurrentDir + '\*'
      else
        SearchPath := CurrentDir + '*';
      
      if FindFirst(SearchPath, faAnyFile, SearchRec) = 0 then
      begin
        try
          repeat
            if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
            begin
              if CurrentDir.EndsWith('\') then
                FullPath := CurrentDir + SearchRec.Name
              else
                FullPath := CurrentDir + '\' + SearchRec.Name;
              
              if (SearchRec.Attr and faDirectory) <> 0 then
              begin
                if ARecursive then
                  PendingDirs.Add(FullPath);
              end
              else
              begin
                Continue := ACallback(FullPath);
                if not Continue then Break;
              end;
            end;
          until FindNext(SearchRec) <> 0;
        finally
          System.SysUtils.FindClose(SearchRec);
        end;
      end;
    end;
  finally
    PendingDirs.Free;
  end;
end;

end.
