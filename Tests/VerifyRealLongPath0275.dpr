program VerifyRealLongPath0275;

{\ CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  uFileCopyUtils in '..\src\core\uFileCopyUtils.pas',
  uLogger in '..\src\core\uLogger.pas';

const
  SrcPath = 'D:\_Progs\02Business\WiseCore\.claude\worktrees\wo-0027-inventory-semantic-correction-20260816\WiseGateway\09_工程脚本\ai_workbench\flash-staging\FLASH-REVIEW-B2-STREAMING-kiro_converters_anthropic\flash-staging\FLASH-REVIEW-B2-STREAMING\converters_anthropic.json';
  DstPath = 'F:\Backup\_Progs\02Business\WiseCore\.claude\worktrees\wo-0027-inventory-semantic-correction-20260816\WiseGateway\09_工程脚本\ai_workbench\flash-staging\FLASH-REVIEW-B2-STREAMING-kiro_converters_anthropic\flash-staging\FLASH-REVIEW-B2-STREAMING\converters_anthropic.json';

var
  Copier: TFileCopier;
  Res: TFileCopyResult;
begin
  WriteLn('=== WO-20260921-0275 Real Long Path Verification ===');
  WriteLn('Source length: ', Length(SrcPath), ' chars');
  WriteLn('Target length: ', Length(DstPath), ' chars');

  if not TFile.Exists(ToLongPath(SrcPath)) then
  begin
    WriteLn('ERROR: Source file does not exist: ', SrcPath);
    Halt(1);
  end;

  Copier := TFileCopier.Create;
  try
    Res := Copier.CopyFile(SrcPath, DstPath);
    WriteLn('Copy Result: Success=', Res.Success, ', IsPermanentFailure=', Res.IsPermanentFailure);
    if not Res.Success then
    begin
      WriteLn('ERROR: Copy failed: ', Res.ErrorMessage);
      Halt(2);
    end;

    if not TFile.Exists(ToLongPath(DstPath)) then
    begin
      WriteLn('ERROR: Destination file not found on disk after copy!');
      Halt(3);
    end;

    WriteLn('SUCCESS: Real 268-char long path file copied successfully to F: without EFCreateError!');
  finally
    Copier.Free;
  end;
end.
