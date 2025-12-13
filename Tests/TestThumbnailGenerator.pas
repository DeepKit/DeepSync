unit TestThumbnailGenerator;

{*******************************************************************************
  OmniSync - Thumbnail Generator Unit Tests
*******************************************************************************}

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.IOUtils,
  FMX.Graphics,
  uThumbnailGenerator;

type
  [TestFixture]
  TTestThumbnailGenerator = class
  private
    FGenerator: TThumbnailGenerator;
    FTestDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    
    [Test]
    procedure Test_CreateGenerator;
    
    [Test]
    procedure Test_GetFileCategory_Image;
    
    [Test]
    procedure Test_GetFileCategory_Video;
    
    [Test]
    procedure Test_GetFileCategory_Audio;
    
    [Test]
    procedure Test_GetFileCategory_Document;
    
    [Test]
    procedure Test_GetFileCategory_Archive;
    
    [Test]
    procedure Test_GetFileCategory_Code;
    
    [Test]
    procedure Test_GetFileCategory_Executable;
    
    [Test]
    procedure Test_GetFileCategory_Unknown;
    
    [Test]
    procedure Test_CanGenerateThumbnail_Image;
    
    [Test]
    procedure Test_CanGenerateThumbnail_NonImage;
    
    [Test]
    procedure Test_GetFileExtIcon;
    
    [Test]
    procedure Test_DefaultSize;
    
    [Test]
    procedure Test_CacheDir;
  end;

  [TestFixture]
  TTestFileCategory = class
  public
    [Test]
    procedure Test_ImageExtensions;
    
    [Test]
    procedure Test_VideoExtensions;
    
    [Test]
    procedure Test_CodeExtensions;
    
    [Test]
    procedure Test_ArchiveExtensions;
  end;

implementation

{ TTestThumbnailGenerator }

procedure TTestThumbnailGenerator.Setup;
begin
  FTestDir := TPath.Combine(TPath.GetTempPath, 'OmniSyncThumbTest_' + 
    FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FTestDir);
  FGenerator := TThumbnailGenerator.Create(FTestDir);
end;

procedure TTestThumbnailGenerator.TearDown;
begin
  FreeAndNil(FGenerator);
  // 给工作线程时间完全退出
  Sleep(50);
  if TDirectory.Exists(FTestDir) then
  try
    TDirectory.Delete(FTestDir, True);
  except
    // 忽略清理错误
  end;
end;

procedure TTestThumbnailGenerator.Test_CreateGenerator;
begin
  Assert.IsNotNull(FGenerator, 'Generator should be created');
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Image;
begin
  Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('test.jpg')));
  Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('test.jpeg')));
  Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('test.png')));
  Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('test.gif')));
  Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('test.bmp')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Video;
begin
  Assert.AreEqual(Ord(fcVideo), Ord(TThumbnailGenerator.GetFileCategory('test.mp4')));
  Assert.AreEqual(Ord(fcVideo), Ord(TThumbnailGenerator.GetFileCategory('test.avi')));
  Assert.AreEqual(Ord(fcVideo), Ord(TThumbnailGenerator.GetFileCategory('test.mkv')));
  Assert.AreEqual(Ord(fcVideo), Ord(TThumbnailGenerator.GetFileCategory('test.mov')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Audio;
begin
  Assert.AreEqual(Ord(fcAudio), Ord(TThumbnailGenerator.GetFileCategory('test.mp3')));
  Assert.AreEqual(Ord(fcAudio), Ord(TThumbnailGenerator.GetFileCategory('test.wav')));
  Assert.AreEqual(Ord(fcAudio), Ord(TThumbnailGenerator.GetFileCategory('test.flac')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Document;
begin
  Assert.AreEqual(Ord(fcDocument), Ord(TThumbnailGenerator.GetFileCategory('test.doc')));
  Assert.AreEqual(Ord(fcDocument), Ord(TThumbnailGenerator.GetFileCategory('test.docx')));
  Assert.AreEqual(Ord(fcDocument), Ord(TThumbnailGenerator.GetFileCategory('test.pdf')));
  Assert.AreEqual(Ord(fcDocument), Ord(TThumbnailGenerator.GetFileCategory('test.txt')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Archive;
begin
  Assert.AreEqual(Ord(fcArchive), Ord(TThumbnailGenerator.GetFileCategory('test.zip')));
  Assert.AreEqual(Ord(fcArchive), Ord(TThumbnailGenerator.GetFileCategory('test.rar')));
  Assert.AreEqual(Ord(fcArchive), Ord(TThumbnailGenerator.GetFileCategory('test.7z')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Code;
begin
  Assert.AreEqual(Ord(fcCode), Ord(TThumbnailGenerator.GetFileCategory('test.pas')));
  Assert.AreEqual(Ord(fcCode), Ord(TThumbnailGenerator.GetFileCategory('test.py')));
  Assert.AreEqual(Ord(fcCode), Ord(TThumbnailGenerator.GetFileCategory('test.js')));
  Assert.AreEqual(Ord(fcCode), Ord(TThumbnailGenerator.GetFileCategory('test.cpp')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Executable;
begin
  Assert.AreEqual(Ord(fcExecutable), Ord(TThumbnailGenerator.GetFileCategory('test.exe')));
  Assert.AreEqual(Ord(fcExecutable), Ord(TThumbnailGenerator.GetFileCategory('test.dll')));
  Assert.AreEqual(Ord(fcExecutable), Ord(TThumbnailGenerator.GetFileCategory('test.bat')));
end;

procedure TTestThumbnailGenerator.Test_GetFileCategory_Unknown;
begin
  Assert.AreEqual(Ord(fcUnknown), Ord(TThumbnailGenerator.GetFileCategory('test.xyz')));
  Assert.AreEqual(Ord(fcUnknown), Ord(TThumbnailGenerator.GetFileCategory('test')));
end;

procedure TTestThumbnailGenerator.Test_CanGenerateThumbnail_Image;
begin
  Assert.IsTrue(TThumbnailGenerator.CanGenerateThumbnail('test.jpg'));
  Assert.IsTrue(TThumbnailGenerator.CanGenerateThumbnail('test.png'));
  Assert.IsTrue(TThumbnailGenerator.CanGenerateThumbnail('test.bmp'));
end;

procedure TTestThumbnailGenerator.Test_CanGenerateThumbnail_NonImage;
begin
  Assert.IsFalse(TThumbnailGenerator.CanGenerateThumbnail('test.mp4'));
  Assert.IsFalse(TThumbnailGenerator.CanGenerateThumbnail('test.pdf'));
  Assert.IsFalse(TThumbnailGenerator.CanGenerateThumbnail('test.zip'));
end;

procedure TTestThumbnailGenerator.Test_GetFileExtIcon;
begin
  Assert.AreNotEqual('', TThumbnailGenerator.GetFileExtIcon('.jpg'));
  Assert.AreNotEqual('', TThumbnailGenerator.GetFileExtIcon('.mp4'));
  Assert.AreNotEqual('', TThumbnailGenerator.GetFileExtIcon('.pdf'));
  Assert.AreNotEqual('', TThumbnailGenerator.GetFileExtIcon('.xyz'));
end;

procedure TTestThumbnailGenerator.Test_DefaultSize;
begin
  Assert.AreEqual(DEFAULT_THUMBNAIL_SIZE, FGenerator.DefaultSize);
  
  FGenerator.DefaultSize := 128;
  Assert.AreEqual(128, FGenerator.DefaultSize);
end;

procedure TTestThumbnailGenerator.Test_CacheDir;
begin
  Assert.AreEqual(FTestDir, FGenerator.CacheDir);
end;

{ TTestFileCategory }

procedure TTestFileCategory.Test_ImageExtensions;
const
  ImageExts: array[0..8] of string = (
    '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.ico', '.tiff', '.svg'
  );
var
  Ext: string;
begin
  for Ext in ImageExts do
    Assert.AreEqual(Ord(fcImage), Ord(TThumbnailGenerator.GetFileCategory('file' + Ext)),
      'Extension ' + Ext + ' should be fcImage');
end;

procedure TTestFileCategory.Test_VideoExtensions;
const
  VideoExts: array[0..7] of string = (
    '.mp4', '.avi', '.mkv', '.mov', '.wmv', '.flv', '.webm', '.m4v'
  );
var
  Ext: string;
begin
  for Ext in VideoExts do
    Assert.AreEqual(Ord(fcVideo), Ord(TThumbnailGenerator.GetFileCategory('file' + Ext)),
      'Extension ' + Ext + ' should be fcVideo');
end;

procedure TTestFileCategory.Test_CodeExtensions;
const
  CodeExts: array[0..11] of string = (
    '.pas', '.dpr', '.c', '.cpp', '.h', '.py', '.js', '.ts', '.java', '.cs', '.go', '.rs'
  );
var
  Ext: string;
begin
  for Ext in CodeExts do
    Assert.AreEqual(Ord(fcCode), Ord(TThumbnailGenerator.GetFileCategory('file' + Ext)),
      'Extension ' + Ext + ' should be fcCode');
end;

procedure TTestFileCategory.Test_ArchiveExtensions;
const
  ArchiveExts: array[0..5] of string = (
    '.zip', '.rar', '.7z', '.tar', '.gz', '.bz2'
  );
var
  Ext: string;
begin
  for Ext in ArchiveExts do
    Assert.AreEqual(Ord(fcArchive), Ord(TThumbnailGenerator.GetFileCategory('file' + Ext)),
      'Extension ' + Ext + ' should be fcArchive');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestThumbnailGenerator);
  TDUnitX.RegisterTestFixture(TTestFileCategory);

end.
