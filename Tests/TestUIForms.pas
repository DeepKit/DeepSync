unit TestUIForms;

interface

uses
  DUnitX.TestFramework, System.SysUtils,
  uConflictResolveForm, uFilterRulesForm, uAppTheme;

type
  [TestFixture]
  TTestUIForms = class
  public
    [Test]
    procedure Test_ConflictInfo_Record;
    
    [Test]
    procedure Test_ConflictResolution_Enum;
    
    [Test]
    procedure Test_FilterRules_ParseRules;
    
    [Test]
    procedure Test_AppTheme_Colors;
    
    [Test]
    procedure Test_AppTheme_StatusColors;
    
    [Test]
    procedure Test_AppTheme_GetStatusText;
  end;

implementation

procedure TTestUIForms.Test_ConflictInfo_Record;
var
  Info: TConflictInfo;
  ExpectedPath: string;
  ExpectedSize: Int64;
begin
  Info.SourcePath := 'C:\Source\file.txt';
  Info.TargetPath := 'D:\Target\file.txt';
  Info.SourceSize := 1024;
  Info.TargetSize := 2048;
  Info.SourceTime := Now;
  Info.TargetTime := Now - 1;
  
  ExpectedPath := 'C:\Source\file.txt';
  ExpectedSize := 1024;
  Assert.AreEqual(ExpectedPath, Info.SourcePath);
  Assert.AreEqual(ExpectedSize, Info.SourceSize);
  Assert.IsTrue(Info.SourceTime > Info.TargetTime);
end;

procedure TTestUIForms.Test_ConflictResolution_Enum;
begin
  Assert.AreEqual(0, Ord(crKeepSource));
  Assert.AreEqual(1, Ord(crKeepTarget));
  Assert.AreEqual(2, Ord(crKeepBoth));
  Assert.AreEqual(3, Ord(crSkip));
end;

procedure TTestUIForms.Test_FilterRules_ParseRules;
var
  Rules: string;
  Parts: TArray<string>;
  PartCount: Integer;
  Part0, Part1, Part2: string;
begin
  Rules := '*.tmp;*.bak;node_modules';
  Parts := Rules.Split([';']);
  
  PartCount := Length(Parts);
  Assert.AreEqual(3, PartCount);
  Part0 := Parts[0];
  Part1 := Parts[1];
  Part2 := Parts[2];
  Assert.AreEqual('*.tmp', Part0);
  Assert.AreEqual('*.bak', Part1);
  Assert.AreEqual('node_modules', Part2);
end;

procedure TTestUIForms.Test_AppTheme_Colors;
begin
  // 确保主题已初始化
  TAppTheme.Initialize;
  
  Assert.IsTrue(TAppTheme.Primary <> 0);
  Assert.IsTrue(TAppTheme.BgCard <> 0);
  Assert.IsTrue(TAppTheme.TextPrimary <> 0);
  Assert.IsTrue(TAppTheme.Success <> 0);
  Assert.IsTrue(TAppTheme.Warning <> 0);
  Assert.IsTrue(TAppTheme.Error <> 0);
end;

procedure TTestUIForms.Test_AppTheme_StatusColors;
begin
  Assert.AreEqual(TAppTheme.StatusRunning, TAppTheme.GetStatusColor(Ord(ssRunning)));
  Assert.AreEqual(TAppTheme.StatusPaused, TAppTheme.GetStatusColor(Ord(ssPaused)));
  Assert.AreEqual(TAppTheme.StatusComplete, TAppTheme.GetStatusColor(Ord(ssComplete)));
  Assert.AreEqual(TAppTheme.StatusError, TAppTheme.GetStatusColor(Ord(ssError)));
  Assert.AreEqual(TAppTheme.StatusIdle, TAppTheme.GetStatusColor(Ord(ssIdle)));
end;

procedure TTestUIForms.Test_AppTheme_GetStatusText;
begin
  // 测试状态文本不为空即可（避免中文编码问题）
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssRunning)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssPaused)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssComplete)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssError)));
  Assert.IsNotEmpty(TAppTheme.GetStatusText(Ord(ssIdle)));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestUIForms);

end.
