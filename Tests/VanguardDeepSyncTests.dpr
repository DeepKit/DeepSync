program VanguardDeepSyncTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  uDeepKitPaletteTokens in '..\src\core\uDeepKitPaletteTokens.pas',
  uSyncEnginePackBootstrap in '..\src\core\uSyncEnginePackBootstrap.pas',
  uSyncConflictDualKeep in '..\src\core\uSyncConflictDualKeep.pas',
  TestVanguardDeepSync in 'TestVanguardDeepSync.pas';

var
  GPass, GFail: Integer;
begin
  GPass := 0; GFail := 0;
  try
    RunDeepSyncVanguardTests(GPass, GFail);
  except
    on E: Exception do
    begin
      Writeln('FATAL: ' + E.ClassName + ': ' + E.Message);
      Inc(GFail);
    end;
  end;
  Writeln(Format('SUMMARY pass=%d fail=%d', [GPass, GFail]));
  if GFail > 0 then Halt(1);
end.
