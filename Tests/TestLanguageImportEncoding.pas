unit TestLanguageImportEncoding;

{*******************************************************************************
  DeepSync - 语言包导入的 Unicode 保真契约测试

  背景（2026-09-24 线上缺陷）：
    界面上一片 "??"：导航项显示成 "?? 局域网同步"，切到阿拉伯语/泰语时
    整段文案全是 '?'。

    根因不在语言包，在导入的写库通道。TStringList.LoadFromFile(..., UTF8)
    读出来是对的（probe 实测 hex D83C DFE0 就是 🏠 的代理对），但
    FireDAC 对未声明类型的命名参数推断成 ftString（ANSI），
    TFDParam.SetAsString 会走一遍本机代码页转换：
      中文  在 CP936 里有字形      -> 活着
      emoji 不在 CP936             -> 每个 UTF-16 码元变一个 '?'
      阿拉伯/泰文/越南语声调/ç     -> 全变 '?'

    更麻烦的是指纹门禁：导入成功后 i18n.LangsHash 记下"语言包没变"，
    于是这几千条烂数据永远不重导，只能靠 DeepSync.exe --force-i18n-import 修。

  这两个测试锁死两件事：
    1. 从 ini 到 I18nTexts 必须逐字符原样往返
    2. 已经被写成 '?' 的存量行，重导必须能修回来（这就是 --force-i18n-import 的意义）
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  Data.DB,
  FireDAC.Comp.Client, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.Param,
  uLanguageImporter;

type
  [TestFixture]
  TTestLanguageImportEncoding = class
  private
    FTempDir: string;
    FIniPath: string;
    FDBPath: string;
    FConn: TFDConnection;
    function ReadText(const ASource, ALang: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_NonAsciiText_SurvivesImport_CharacterForCharacter;

    [Test]
    procedure Test_Reimport_RepairsRowsPreviouslyWrittenAsQuestionMarks;
  end;

implementation

const
  // 覆盖四类字符：emoji(代理对)、BMP 符号、CP936 之外的东南亚/阿拉伯文字、
  // 以及 CP936 里确实存在的汉字（必须仍然活着，防止"一刀切退回 ASCII"）。
  PROBE_VALUE: string =
    '🏠 局域网同步 ⚠️ 🖥 ทดสอบ مزامنة Sincronização Đồng bộ';
  // 旧导入通道写进库里的形态：emoji 代理对被换成两个 '?'。
  DAMAGED_VALUE: string =
    '?? 局域网同步 ??️ ?? ?????? Sincroniza??o ??ng b?';

procedure TTestLanguageImportEncoding.Setup;
var
  GuidText: string;
  Ini: TStringList;
begin
  GuidText := StringReplace(TGUID.NewGuid.ToString, '{', '', [rfReplaceAll]);
  GuidText := StringReplace(GuidText, '}', '', [rfReplaceAll]);
  FTempDir := TPath.Combine(TPath.GetTempPath, 'DeepSyncI18n_' + GuidText);
  ForceDirectories(FTempDir);

  FIniPath := TPath.Combine(FTempDir, 'zh-CN.ini');
  Ini := TStringList.Create;
  try
    Ini.Add('[Probe]');
    Ini.Add('Value=' + PROBE_VALUE);
    Ini.Add('Cjk=确定取消');  // CP936 内的汉字，回归对照
    // 带 BOM：生产语言包就是 BOM + UTF-8，无 BOM 的读法不在这条契约内。
    Ini.SaveToFile(FIniPath, TEncoding.UTF8);
  finally
    Ini.Free;
  end;

  FDBPath := TPath.Combine(FTempDir, 'i18n.db');
  FConn := TFDConnection.Create(nil);
  FConn.Params.Add('DriverID=SQLite');
  FConn.Params.Add('Database=' + FDBPath);
  FConn.Connected := True;
  FConn.ExecSQL(
    'CREATE TABLE I18nTexts (' +
    '  Id INTEGER PRIMARY KEY,' +
    '  SourceText TEXT NOT NULL,' +
    '  LangCode TEXT NOT NULL,' +
    '  TranslatedText TEXT,' +
    '  Context TEXT,' +
    '  Module TEXT,' +
    '  IsAutoTranslated INTEGER DEFAULT 0,' +
    '  IsVerified INTEGER DEFAULT 0,' +
    '  LastUsedAt TEXT,' +
    '  Extra TEXT,' +
    '  Remarks TEXT,' +
    '  UNIQUE(SourceText, LangCode))');
end;

procedure TTestLanguageImportEncoding.TearDown;
begin
  if Assigned(FConn) then
  begin
    try
      FConn.Connected := False;
    except
      // 连接本就没打开时忽略
    end;
    FConn.Free;
  end;
  if TDirectory.Exists(FTempDir) then
  begin
    try
      TDirectory.Delete(FTempDir, True);
    except
      // 临时目录删不掉不影响结论
    end;
  end;
end;

function TTestLanguageImportEncoding.ReadText(const ASource, ALang: string): string;
var
  Q: TFDQuery;
begin
  Result := '';
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConn;
    Q.SQL.Text := 'SELECT TranslatedText FROM I18nTexts ' +
      'WHERE SourceText = :s AND LangCode = :l';
    Q.ParamByName('s').AsString := ASource;
    Q.ParamByName('l').AsString := ALang;
    Q.Open;
    if not Q.IsEmpty then
      Result := Q.FieldByName('TranslatedText').AsString;
  finally
    Q.Free;
  end;
end;

procedure TTestLanguageImportEncoding.Test_NonAsciiText_SurvivesImport_CharacterForCharacter;
begin
  Assert.AreEqual(2, ImportLanguageFile(FConn, FIniPath, 'zh-CN'),
    'two probe entries should be imported');

  Assert.AreEqual(PROBE_VALUE, ReadText('Probe.Value', 'zh-CN'),
    'emoji / Thai / Arabic / Portuguese / Vietnamese must survive byte-for-byte');
  Assert.AreEqual('确定取消', ReadText('Probe.Cjk', 'zh-CN'),
    'CP936-representable Chinese must still round-trip');
end;

procedure TTestLanguageImportEncoding.Test_Reimport_RepairsRowsPreviouslyWrittenAsQuestionMarks;
var
  Q: TFDQuery;
begin
  // 复刻线上库的形态：这一行已经被旧通道写成了 '??'。
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConn;
    Q.SQL.Text := 'INSERT INTO I18nTexts (SourceText, LangCode, TranslatedText) ' +
      'VALUES (:s, :l, :v)';
    Q.ParamByName('s').AsString := 'Probe.Value';
    Q.ParamByName('l').AsString := 'zh-CN';
    Q.ParamByName('v').AsWideString := DAMAGED_VALUE;
    Q.ExecSQL;
  finally
    Q.Free;
  end;

  Assert.AreEqual(DAMAGED_VALUE, ReadText('Probe.Value', 'zh-CN'),
    'precondition: the row must really start out damaged');

  // INSERT OR REPLACE 必须能把烂行覆盖掉，否则 --force-i18n-import 修不了任何东西。
  Assert.AreEqual(2, ImportLanguageFile(FConn, FIniPath, 'zh-CN'),
    're-import of the same file should still report every entry');
  Assert.AreEqual(PROBE_VALUE, ReadText('Probe.Value', 'zh-CN'),
    'a previously mangled row must be repaired by re-import');
end;

end.
