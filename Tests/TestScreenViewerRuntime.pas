unit TestScreenViewerRuntime;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestScreenViewerRuntime = class
  public
    [Test]
    procedure RuntimeConnectWithoutAPIReportsError;

    [Test]
    procedure RuntimeSetSyncthingAPIClonesConfiguration;
  end;

implementation

uses
  uScreenViewerRuntime,
  uSyncthingAPI,
  DeepBase.i18n;

procedure TTestScreenViewerRuntime.RuntimeConnectWithoutAPIReportsError;
var
  Runtime: TScreenViewerRuntime;
  ErrorMessage: string;
begin
  Runtime := TScreenViewerRuntime.Create;
  try
    ErrorMessage := '';
    Assert.IsFalse(Runtime.ConnectToDevice('runtime-device-test', 9528, ErrorMessage),
      'Viewer runtime should fail to connect when no Syncthing API is configured');
    Assert.AreEqual(T('ScreenShare.APINotInitialized'), ErrorMessage,
      'Viewer runtime should surface the same API-not-ready error used by the form layer');
  finally
    Runtime.Free;
  end;
end;

procedure TTestScreenViewerRuntime.RuntimeSetSyncthingAPIClonesConfiguration;
var
  Runtime: TScreenViewerRuntime;
  SourceAPI: TSyncthingAPI;
  InitialBaseURL: string;
begin
  Runtime := TScreenViewerRuntime.Create;
  SourceAPI := TSyncthingAPI.Create;
  InitialBaseURL := 'http://viewer-runtime-clone-initial:8384';
  try
    SourceAPI.BaseURL := InitialBaseURL;
    SourceAPI.ApiKey := 'viewer-runtime-clone-key';
    SourceAPI.ConfigPath := 'viewer-runtime-config.xml';
    SourceAPI.MaxRetries := 7;
    SourceAPI.RetryDelayMs := 321;

    Runtime.SetSyncthingAPI(SourceAPI);

    Assert.IsTrue(Runtime.HasSyncthingAPIConfigured,
      'Viewer runtime should keep a configured Syncthing API after SetSyncthingAPI');
    Assert.AreEqual(InitialBaseURL, Runtime.GetConfiguredSyncthingBaseURL,
      'Viewer runtime should preserve the original Syncthing API base URL');

    SourceAPI.BaseURL := 'http://viewer-runtime-clone-mutated:8384';
    Assert.AreEqual(InitialBaseURL, Runtime.GetConfiguredSyncthingBaseURL,
      'Viewer runtime should keep its own cloned API configuration');
  finally
    SourceAPI.Free;
    Runtime.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestScreenViewerRuntime);

end.
