unit uI18N;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  System.SysUtils, System.Classes, System.IniFiles, System.IOUtils,
  System.Generics.Collections, System.Types, Winapi.Windows;

type
  /// <summary>语言信息记录</summary>
  TLanguageInfo = record
    Code: string;       // 语言代码 (如 zh-CN, en-US)
    Name: string;       // 显示名称 (如 简体中文, English)
    NativeName: string; // 本地名称
    FilePath: string;   // 语言文件路径
  end;

  /// <summary>
  /// 国际化管理器单例类
  /// 支持 INI 格式语言文件、自动检测系统语言、动态切换语言
  /// </summary>
  TI18N = class
  private
    class var FInstance: TI18N;
    class var FLangsPath: string;
  private
    FStrings: TDictionary<string, string>;
    FCurrentLang: string;
    FDefaultLang: string;
    FAvailableLangs: TList<TLanguageInfo>;
    FOnLanguageChanged: TNotifyEvent;
    
    procedure LoadLanguageFile(const AFilePath: string);
    function GetSystemLanguage: string;
    class function GetLangsPath: string; static;
  public
    constructor Create;
    destructor Destroy; override;
    
    /// <summary>初始化国际化系统</summary>
    /// <param name="ADefaultLang">默认语言代码，为空则自动检测</param>
    procedure Initialize(const ADefaultLang: string = '');
    
    /// <summary>扫描可用语言文件</summary>
    procedure ScanLanguages;
    
    /// <summary>切换语言</summary>
    /// <param name="ALangCode">语言代码</param>
    /// <returns>是否成功</returns>
    function SetLanguage(const ALangCode: string): Boolean;
    
    /// <summary>获取翻译字符串</summary>
    /// <param name="AKey">字符串键</param>
    /// <param name="ADefault">默认值（如果未找到）</param>
    /// <returns>翻译后的字符串</returns>
    function Get(const AKey: string; const ADefault: string = ''): string;
    
    /// <summary>获取带格式化参数的翻译字符串</summary>
    function GetFmt(const AKey: string; const Args: array of const): string;
    
    /// <summary>检查键是否存在</summary>
    function HasKey(const AKey: string): Boolean;
    
    /// <summary>当前语言代码</summary>
    property CurrentLanguage: string read FCurrentLang;
    
    /// <summary>默认语言代码</summary>
    property DefaultLanguage: string read FDefaultLang;
    
    /// <summary>可用语言列表</summary>
    property AvailableLanguages: TList<TLanguageInfo> read FAvailableLangs;
    
    /// <summary>语言切换事件</summary>
    property OnLanguageChanged: TNotifyEvent read FOnLanguageChanged write FOnLanguageChanged;
    
    /// <summary>获取单例实例</summary>
    class function Instance: TI18N;
    
    /// <summary>释放单例</summary>
    class procedure ReleaseInstance;
    
    /// <summary>语言文件目录</summary>
    class property LangsPath: string read GetLangsPath write FLangsPath;
  end;

/// <summary>快捷获取翻译字符串</summary>
function S(const AKey: string): string; overload;
function S(const AKey: string; const ADefault: string): string; overload;
function S(const AKey: string; const Args: array of const): string; overload;

/// <summary>获取 TI18N 单例</summary>
function I18N: TI18N;

implementation

uses
  uLogger;

{ Global functions }

function S(const AKey: string): string;
begin
  Result := TI18N.Instance.Get(AKey, AKey);
end;

function S(const AKey: string; const ADefault: string): string;
begin
  Result := TI18N.Instance.Get(AKey, ADefault);
end;

function S(const AKey: string; const Args: array of const): string;
begin
  Result := TI18N.Instance.GetFmt(AKey, Args);
end;

function I18N: TI18N;
begin
  Result := TI18N.Instance;
end;

{ TI18N }

class function TI18N.Instance: TI18N;
begin
  if FInstance = nil then
    FInstance := TI18N.Create;
  Result := FInstance;
end;

class procedure TI18N.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

class function TI18N.GetLangsPath: string;
begin
  if FLangsPath = '' then
    FLangsPath := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'langs');
  Result := FLangsPath;
end;

constructor TI18N.Create;
begin
  inherited Create;
  FStrings := TDictionary<string, string>.Create;
  FAvailableLangs := TList<TLanguageInfo>.Create;
  FDefaultLang := 'zh-CN';
  FCurrentLang := '';
end;

destructor TI18N.Destroy;
begin
  FreeAndNil(FStrings);
  FreeAndNil(FAvailableLangs);
  inherited;
end;

function TI18N.GetSystemLanguage: string;
var
  LangID: Word;  // LANGID is a Word
  PrimaryLang, SubLang: Word;
begin
  // 获取系统语言 ID
  LangID := GetUserDefaultUILanguage;
  PrimaryLang := LangID and $3FF;
  SubLang := (LangID shr 10) and $3F;
  
  // 映射到语言代码
  case PrimaryLang of
    $04: // LANG_CHINESE
      if SubLang = $02 then // SUBLANG_CHINESE_SIMPLIFIED
        Result := 'zh-CN'
      else if SubLang = $01 then // SUBLANG_CHINESE_TRADITIONAL
        Result := 'zh-TW'
      else
        Result := 'zh-CN';
    $09: // LANG_ENGLISH
      if SubLang = $02 then // SUBLANG_ENGLISH_UK
        Result := 'en-GB'
      else
        Result := 'en-US';
    $11: // LANG_JAPANESE
      Result := 'ja-JP';
    $12: // LANG_KOREAN
      Result := 'ko-KR';
    $0C: // LANG_FRENCH
      Result := 'fr-FR';
    $07: // LANG_GERMAN
      Result := 'de-DE';
    $0A: // LANG_SPANISH
      Result := 'es-ES';
    $19: // LANG_RUSSIAN
      Result := 'ru-RU';
  else
    Result := 'en-US';  // 默认英语
  end;
  
  Logger.LogDebug('I18N', 'System language detected: ' + Result);
end;

procedure TI18N.ScanLanguages;
var
  Files: TStringDynArray;
  FilePath: string;
  Ini: TIniFile;
  Info: TLanguageInfo;
begin
  FAvailableLangs.Clear;
  
  if not TDirectory.Exists(LangsPath) then
  begin
    Logger.LogWarning('I18N', 'Languages directory not found: ' + LangsPath);
    Exit;
  end;
  
  Files := TDirectory.GetFiles(LangsPath, '*.ini');
  for FilePath in Files do
  begin
    Ini := TIniFile.Create(FilePath);
    try
      Info.FilePath := FilePath;
      Info.Code := Ini.ReadString('Language', 'Code', TPath.GetFileNameWithoutExtension(FilePath));
      Info.Name := Ini.ReadString('Language', 'Name', Info.Code);
      Info.NativeName := Ini.ReadString('Language', 'NativeName', Info.Name);
      FAvailableLangs.Add(Info);
      Logger.LogDebug('I18N', 'Found language: ' + Info.Code + ' (' + Info.Name + ')');
    finally
      Ini.Free;
    end;
  end;
  
  Logger.LogInfo('I18N', Format('Scanned %d language(s)', [FAvailableLangs.Count]));
end;

procedure TI18N.Initialize(const ADefaultLang: string);
var
  LangToLoad: string;
begin
  // 扫描可用语言
  ScanLanguages;
  
  // 确定要加载的语言
  if ADefaultLang <> '' then
    LangToLoad := ADefaultLang
  else
    LangToLoad := GetSystemLanguage;
  
  // 尝试加载语言
  if not SetLanguage(LangToLoad) then
  begin
    // 如果失败，尝试默认语言
    if LangToLoad <> FDefaultLang then
      SetLanguage(FDefaultLang);
  end;
  
  Logger.LogInfo('I18N', 'Initialized with language: ' + FCurrentLang);
end;

function TI18N.SetLanguage(const ALangCode: string): Boolean;
var
  Info: TLanguageInfo;
  Found: Boolean;
begin
  Result := False;
  Found := False;
  
  // 查找语言文件
  for Info in FAvailableLangs do
  begin
    if SameText(Info.Code, ALangCode) then
    begin
      Found := True;
      LoadLanguageFile(Info.FilePath);
      FCurrentLang := ALangCode;
      Result := True;
      
      // 触发语言更改事件
      if Assigned(FOnLanguageChanged) then
        FOnLanguageChanged(Self);
        
      Logger.LogInfo('I18N', 'Language changed to: ' + ALangCode);
      Break;
    end;
  end;
  
  if not Found then
    Logger.LogWarning('I18N', 'Language not found: ' + ALangCode);
end;

procedure TI18N.LoadLanguageFile(const AFilePath: string);
var
  Ini: TIniFile;
  Sections: TStringList;
  Keys: TStringList;
  Section, Key, FullKey, Value: string;
begin
  FStrings.Clear;
  
  if not TFile.Exists(AFilePath) then
  begin
    Logger.LogError('I18N', 'Language file not found: ' + AFilePath);
    Exit;
  end;
  
  Ini := TIniFile.Create(AFilePath);
  Sections := TStringList.Create;
  Keys := TStringList.Create;
  try
    Ini.ReadSections(Sections);
    for Section in Sections do
    begin
      if SameText(Section, 'Language') then
        Continue;  // 跳过元数据节
        
      Keys.Clear;
      Ini.ReadSection(Section, Keys);
      for Key in Keys do
      begin
        FullKey := Section + '.' + Key;
        Value := Ini.ReadString(Section, Key, '');
        // 处理转义字符
        Value := StringReplace(Value, '\n', sLineBreak, [rfReplaceAll]);
        Value := StringReplace(Value, '\t', #9, [rfReplaceAll]);
        FStrings.AddOrSetValue(FullKey, Value);
      end;
    end;
    
    Logger.LogDebug('I18N', Format('Loaded %d strings from: %s', [FStrings.Count, AFilePath]));
  finally
    Keys.Free;
    Sections.Free;
    Ini.Free;
  end;
end;

function TI18N.Get(const AKey: string; const ADefault: string): string;
begin
  if not FStrings.TryGetValue(AKey, Result) then
  begin
    if ADefault <> '' then
      Result := ADefault
    else
      Result := AKey;  // 返回键本身作为后备
  end;
end;

function TI18N.GetFmt(const AKey: string; const Args: array of const): string;
var
  Template: string;
begin
  Template := Get(AKey);
  try
    Result := Format(Template, Args);
  except
    Result := Template;  // 格式化失败则返回原字符串
  end;
end;

function TI18N.HasKey(const AKey: string): Boolean;
begin
  Result := FStrings.ContainsKey(AKey);
end;

initialization

finalization
  TI18N.ReleaseInstance;

end.
