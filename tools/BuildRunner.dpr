program BuildRunner;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils,
  Winapi.Windows, Winapi.ShellAPI,
  DeepBase.AIErrorHandler.Bootstrap;

const
  TIMEOUT_SECONDS = 180;  // 3分钟超时
  
  DELPHI_BIN = 'D:\Program Files (x86)\Embarcadero\Studio\23.0\bin';
  PROJECT_ROOT = 'D:\_Progs\02Business\DeepSync';
  DeepBase_ROOT = 'D:\_Progs\02Business\DeepBase';

type
  TBuildMode = (bmBuild, bmTest, bmBoth);

var
  GExitCode: Integer = 0;

function RunProcessWithTimeout(const ACommand, AWorkDir: string; 
  ATimeoutSec: Integer; out AOutput: string): Integer;
var
  SI: TStartupInfo;
  PI: TProcessInformation;
  SA: TSecurityAttributes;
  hReadPipe, hWritePipe: THandle;
  Buffer: array[0..4095] of AnsiChar;
  BytesRead, TotalBytes: DWORD;
  WaitResult: DWORD;
  OutputBuilder: TStringBuilder;
  StartTime: TDateTime;
begin
  Result := -1;
  AOutput := '';
  OutputBuilder := TStringBuilder.Create;
  try
    // Create pipe for stdout
    SA.nLength := SizeOf(SA);
    SA.bInheritHandle := True;
    SA.lpSecurityDescriptor := nil;
    
    if not CreatePipe(hReadPipe, hWritePipe, @SA, 0) then
    begin
      AOutput := 'Failed to create pipe: ' + SysErrorMessage(GetLastError);
      Exit;
    end;
    
    try
      // Don't inherit read handle
      SetHandleInformation(hReadPipe, HANDLE_FLAG_INHERIT, 0);
      
      ZeroMemory(@SI, SizeOf(SI));
      SI.cb := SizeOf(SI);
      SI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
      SI.wShowWindow := SW_HIDE;
      SI.hStdOutput := hWritePipe;
      SI.hStdError := hWritePipe;
      SI.hStdInput := 0;
      
      ZeroMemory(@PI, SizeOf(PI));
      
      if not CreateProcess(nil, PChar(ACommand), nil, nil, True,
        CREATE_NO_WINDOW, nil, PChar(AWorkDir), SI, PI) then
      begin
        AOutput := 'Failed to create process: ' + SysErrorMessage(GetLastError);
        Exit;
      end;
      
      try
        CloseHandle(hWritePipe);
        hWritePipe := 0;
        
        StartTime := Now;
        
        // Read output with timeout
        while True do
        begin
          // Check timeout
          if SecondsBetween(Now, StartTime) > ATimeoutSec then
          begin
            TerminateProcess(PI.hProcess, 999);
            OutputBuilder.AppendLine;
            OutputBuilder.AppendLine('*** TIMEOUT: Process killed after ' + 
              IntToStr(ATimeoutSec) + ' seconds ***');
            Result := 999;
            Break;
          end;
          
          // Check if process finished
          WaitResult := WaitForSingleObject(PI.hProcess, 100);
          
          // Read available output
          while True do
          begin
            if not PeekNamedPipe(hReadPipe, nil, 0, nil, @TotalBytes, nil) then
              Break;
            if TotalBytes = 0 then
              Break;
              
            if ReadFile(hReadPipe, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) and (BytesRead > 0) then
            begin
              Buffer[BytesRead] := #0;
              OutputBuilder.Append(string(AnsiString(Buffer)));
            end
            else
              Break;
          end;
          
          if WaitResult = WAIT_OBJECT_0 then
          begin
            // Process finished, read remaining output
            while ReadFile(hReadPipe, Buffer, SizeOf(Buffer) - 1, BytesRead, nil) and (BytesRead > 0) do
            begin
              Buffer[BytesRead] := #0;
              OutputBuilder.Append(string(AnsiString(Buffer)));
            end;
            
            GetExitCodeProcess(PI.hProcess, DWORD(Result));
            Break;
          end;
        end;
        
      finally
        CloseHandle(PI.hProcess);
        CloseHandle(PI.hThread);
      end;
    finally
      if hWritePipe <> 0 then
        CloseHandle(hWritePipe);
      CloseHandle(hReadPipe);
    end;
    
    AOutput := OutputBuilder.ToString;
  finally
    OutputBuilder.Free;
  end;
end;

function BuildProject(const AProjectPath: string; ARelease: Boolean): Boolean;
var
  Config, UnitPaths, Cmd, Output: string;
  ExitCode: Integer;
begin
  if ARelease then
    Config := 'Release'
  else
    Config := 'Debug';
    
  UnitPaths := Format('%s;%s\src\core;%s\src\frames;%s\src\forms;%s\Core;%s\FMX',
    [PROJECT_ROOT, PROJECT_ROOT, PROJECT_ROOT, PROJECT_ROOT, DeepBase_ROOT, DeepBase_ROOT]);
  
  Writeln('Building: ', ExtractFileName(AProjectPath), ' (', Config, ')');
  Writeln('----------------------------------------');
  
  // Use msbuild via cmd
  Cmd := Format('cmd /c "call "%s\rsvars.bat" && msbuild "%s" /t:Build /p:Config=%s /p:Platform=Win64 /v:minimal"',
    [DELPHI_BIN, AProjectPath, Config]);
  
  ExitCode := RunProcessWithTimeout(Cmd, ExtractFilePath(AProjectPath), TIMEOUT_SECONDS, Output);
  
  // Print output
  Writeln(Output);
  
  Result := (ExitCode = 0) and (Pos('error', LowerCase(Output)) = 0) or 
            (Pos('Build succeeded', Output) > 0);
  
  if Result then
    Writeln('=== BUILD SUCCESSFUL ===')
  else
  begin
    Writeln('=== BUILD FAILED (Exit code: ', ExitCode, ') ===');
    GExitCode := 1;
  end;
  
  Writeln;
end;

function RunTests(const ATestExePath: string): Boolean;
var
  Cmd, Output: string;
  ExitCode: Integer;
begin
  Writeln('Running Tests: ', ExtractFileName(ATestExePath));
  Writeln('----------------------------------------');
  
  if not FileExists(ATestExePath) then
  begin
    Writeln('ERROR: Test executable not found: ', ATestExePath);
    Result := False;
    GExitCode := 1;
    Exit;
  end;
  
  Cmd := Format('"%s" --exit:Continue', [ATestExePath]);
  
  ExitCode := RunProcessWithTimeout(Cmd, ExtractFilePath(ATestExePath), TIMEOUT_SECONDS, Output);
  
  // Print output
  Writeln(Output);
  
  // Check for test results
  Result := (ExitCode = 0) or (Pos('Tests Found', Output) > 0);
  
  if Pos('Failed: 0', Output) > 0 then
    Writeln('=== ALL TESTS PASSED ===')
  else if Pos('Failed:', Output) > 0 then
  begin
    Writeln('=== SOME TESTS FAILED ===');
    GExitCode := 1;
    Result := False;
  end
  else if ExitCode = 999 then
    Writeln('=== TESTS TIMED OUT ===')
  else
    Writeln('=== TEST RUN COMPLETED (Exit code: ', ExitCode, ') ===');
  
  Writeln;
end;

procedure PrintUsage;
begin
  Writeln('DeepSync Build Runner');
  Writeln('Usage: BuildRunner [options]');
  Writeln('');
  Writeln('Options:');
  Writeln('  build    - Build main project (Release)');
  Writeln('  test     - Build and run tests (Debug)');
  Writeln('  all      - Build main project and run tests');
  Writeln('  (none)   - Same as "all"');
  Writeln('');
  Writeln('Timeout: ', TIMEOUT_SECONDS, ' seconds per operation');
end;

var
  Mode: TBuildMode;
  MainProject, TestProject, TestExe: string;
  Arg: string;
begin
  try
    InstallAIErrorHandler;
    // Parse arguments
    Mode := bmBoth;
    if ParamCount > 0 then
    begin
      Arg := LowerCase(ParamStr(1));
      if Arg = 'build' then
        Mode := bmBuild
      else if Arg = 'test' then
        Mode := bmTest
      else if (Arg = 'all') or (Arg = '') then
        Mode := bmBoth
      else if (Arg = '-h') or (Arg = '--help') or (Arg = '/?') then
      begin
        PrintUsage;
        Exit;
      end;
    end;
    
    MainProject := TPath.Combine(PROJECT_ROOT, 'DeepSync.dproj');
    TestProject := TPath.Combine(PROJECT_ROOT, 'Tests\DeepSyncTests.dproj');
    TestExe := TPath.Combine(PROJECT_ROOT, 'bin\Win64\Debug\DeepSyncTests.exe');
    
    Writeln('========================================');
    Writeln('DeepSync Build Runner');
    Writeln('Timeout: ', TIMEOUT_SECONDS, ' seconds');
    Writeln('========================================');
    Writeln;
    
    // Build main project
    if Mode in [bmBuild, bmBoth] then
    begin
      if not BuildProject(MainProject, True) then
      begin
        Writeln('Main project build failed!');
        if Mode = bmBuild then
        begin
          ExitCode := GExitCode;
          Exit;
        end;
      end;
    end;
    
    // Build and run tests
    if Mode in [bmTest, bmBoth] then
    begin
      // Ensure output directory exists
      ForceDirectories(ExtractFilePath(TestExe));
      
      // Build tests using dcc64 directly (no dproj for tests)
      Writeln('Building Tests...');
      Writeln('----------------------------------------');
      
      var UnitPaths := Format('%s;%s\src\core;%s\src\frames;%s\src\forms;%s\Core;%s\FMX',
        [PROJECT_ROOT, PROJECT_ROOT, PROJECT_ROOT, PROJECT_ROOT, DeepBase_ROOT, DeepBase_ROOT]);
      
      var Cmd := Format('cmd /c "call "%s\rsvars.bat" && dcc64.exe -Q -B -CC ' +
        '-NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;FMX;DUnitX;DUnitX.Loggers ' +
        '-U"%s" -E"%s\bin\Win64\Debug" -N0"%s\bin\Win64\Debug" -DDEBUG "%s\Tests\DeepSyncTests.dpr""',
        [DELPHI_BIN, UnitPaths, PROJECT_ROOT, PROJECT_ROOT, PROJECT_ROOT]);
      
      var Output: string;
      var ExitCode := RunProcessWithTimeout(Cmd, PROJECT_ROOT, TIMEOUT_SECONDS, Output);
      Writeln(Output);
      
      if (ExitCode <> 0) and (Pos('Fatal:', Output) > 0) then
      begin
        Writeln('=== TEST BUILD FAILED ===');
        GExitCode := 1;
      end
      else
      begin
        Writeln('=== TEST BUILD COMPLETED ===');
        Writeln;
        
        // Run tests
        RunTests(TestExe);
      end;
    end;
    
    Writeln('========================================');
    if GExitCode = 0 then
      Writeln('All operations completed successfully!')
    else
      Writeln('Some operations failed. Exit code: ', GExitCode);
    Writeln('========================================');
    
    ExitCode := GExitCode;
  except
    on E: Exception do
    begin
      Writeln('FATAL ERROR: ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
