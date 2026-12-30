{ ============================================================================
  uSyncEnginePackBootstrap - DeepSync 全能同步伴生引擎信任清单与防穿越解包器

  Gate 0:
  1. 复用检查：现有最近邻是 src/core/uSyncthingProcess.pas（1638 行，旧注释含 v2.0.12）。
  2. 不复用理由：避免改动 1600+ 行进程管理老文件，独立固化本机实测 syncthing v2.1.7
     精确字节数与完整 SHA-256 信任清单、Zip Slip 防护、.tmp 清理与受控 --home。
  3. 落位：src/core/uSyncEnginePackBootstrap.pas（纯 RTL，零 FMX/VCL/FireDAC）。
  ============================================================================ }

unit uSyncEnginePackBootstrap;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.Zip;

const
  // 严格锁定仓库磁盘实测真身（淘汰旧注释中的 v2.0.12 / 27,237,344）
  TRUSTED_SYNCTHING_VERSION = 'v2.1.7';
  TRUSTED_SYNCTHING_CODENAME = 'Hafnium Hornet';
  TRUSTED_SYNCTHING_FILENAME = 'syncthing.exe';
  TRUSTED_SYNCTHING_BYTES = Int64(34802944);
  TRUSTED_SYNCTHING_SHA256 = 'CD9AEA20AFDA2B9BDBA5AFF2E6AC964ED5C2E741ED4CEB48AD9E1BE096CA7891';
  TRUSTED_AGENT_FILENAME = 'DeepSync.Agent.exe';
  TRUSTED_AGENT_BYTES = Int64(13008896);
  TRUSTED_AGENT_SHA256 = '943F5D3C18185D3B9738A598CD932B52FA614D49E93F01244013327F75C3F259';
  COMPANION_ENGINE_ZIP_NAME = 'DeepSync-SyncthingEngine-win64.zip';
  DEEPSYNC_MAIN_ZIP_MAX_BYTES = Int64(28000000);

type
  TEngineInstallStatus = (eisReady, eisMissing, eisHashMismatch, eisSizeMismatch, eisZipSlipBlocked, eisIoError);

  TEngineVerifyResult = record
    Status: TEngineInstallStatus;
    VerifiedPath: string;
    ActualBytes: Int64;
    ActualSha256: string;
    MessageZh: string;
  end;

  TSyncEnginePackBootstrap = class
  public
    class function IsSafeZipEntryPath(const AEntryName: string): Boolean; static;
    class function VerifyEngineBinary(const AExePath: string): TEngineVerifyResult; static;
    class function InstallFromCompanionZip(const AZipPath, ATargetEngineDir: string): TEngineVerifyResult; static;
    class function BuildControlledArgs(const AHomeDir: string): string; static;
    class function GuideTwoStepZh: string; static;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows;
  {$ENDIF}

function Sha256FileHexUpper(const AFilePath: string): string;
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
  try
    Result := UpperCase(THashSHA2.GetHashString(FS, THashSHA2.TSHA2Version.SHA256));
  finally
    FS.Free;
  end;
end;

class function TSyncEnginePackBootstrap.IsSafeZipEntryPath(const AEntryName: string): Boolean;
var
  Norm: string;
begin
  Norm := StringReplace(Trim(AEntryName), '\', '/', [rfReplaceAll]);
  Result := (Norm <> '') and (Pos('..', Norm) = 0) and (Pos(':', Norm) = 0) and
            (Copy(Norm, 1, 1) <> '/') and (Pos(#0, Norm) = 0);
end;

class function TSyncEnginePackBootstrap.VerifyEngineBinary(const AExePath: string): TEngineVerifyResult;
begin
  Result := Default(TEngineVerifyResult);
  if (Trim(AExePath) = '') or (not TFile.Exists(AExePath)) then
  begin
    Result.Status := eisMissing;
    Result.MessageZh := '尚未导入伴生同步引擎（syncthing v2.1.7），请按两步引导完成导入。';
    Exit;
  end;
  try
    Result.ActualBytes := TFile.GetSize(AExePath);
    if Result.ActualBytes <> TRUSTED_SYNCTHING_BYTES then
    begin
      Result.Status := eisSizeMismatch;
      Result.MessageZh := Format('引擎文件大小不符（实测 %d，期望 %d），已拒绝启动。',
        [Result.ActualBytes, TRUSTED_SYNCTHING_BYTES]);
      Exit;
    end;
    Result.ActualSha256 := Sha256FileHexUpper(AExePath);
    if Result.ActualSha256 <> TRUSTED_SYNCTHING_SHA256 then
    begin
      Result.Status := eisHashMismatch;
      Result.MessageZh := '引擎文件完整性校验未通过，已拒绝启动（请重新导入官方伴生包）。';
      Exit;
    end;
    Result.Status := eisReady;
    Result.VerifiedPath := AExePath;
    Result.MessageZh := '伴生同步引擎已校验就绪（v2.1.7）。';
  except
    on E: Exception do
    begin
      Result.Status := eisIoError;
      Result.MessageZh := '无法读取引擎文件：' + E.Message;
    end;
  end;
end;

class function TSyncEnginePackBootstrap.InstallFromCompanionZip(
  const AZipPath, ATargetEngineDir: string): TEngineVerifyResult;
var
  Zip: TZipFile;
  I, ExeIdx, AgentIdx: Integer;
  EntryName, BaseName, TmpPath, DestPath, SynBakPath, AgentDir, AgentTmp, AgentDest: string;
  InStream: TStream;
  OutStream: TFileStream;
  Hdr: TZipHeader;
  Buf: TBytes;
  Got: Integer;
  Written: Int64;
  AgentOk, HadSyn: Boolean;
begin
  Result := Default(TEngineVerifyResult);
  if (Trim(AZipPath) = '') or (not TFile.Exists(AZipPath)) then
  begin
    Result.Status := eisMissing;
    Result.MessageZh := '未找到伴生引擎压缩包：' + AZipPath;
    Exit;
  end;
  ForceDirectories(ATargetEngineDir);
  DestPath := TPath.Combine(ATargetEngineDir, TRUSTED_SYNCTHING_FILENAME);
  TmpPath := DestPath + '.tmp.' + IntToStr(TThread.GetTickCount64);
  SynBakPath := DestPath + '.bak.' + IntToStr(TThread.GetTickCount64);
  AgentDir := ExtractFileDir(ExcludeTrailingPathDelimiter(ATargetEngineDir));
  if AgentDir = '' then AgentDir := ATargetEngineDir;
  AgentDest := TPath.Combine(AgentDir, TRUSTED_AGENT_FILENAME);
  AgentTmp := AgentDest + '.tmp.' + IntToStr(TThread.GetTickCount64);
  HadSyn := False;
  Zip := TZipFile.Create;
  try
    try
      Zip.Open(AZipPath, zmRead);
      ExeIdx := -1;
      AgentIdx := -1;
      // 严禁读取 zip 内部任何自带清单，只按主程序内置受信任常量校验目标文件
      for I := 0 to Zip.FileCount - 1 do
      begin
        EntryName := Zip.FileNames[I];
        if not IsSafeZipEntryPath(EntryName) then
        begin
          Result.Status := eisZipSlipBlocked;
          Result.MessageZh := '压缩包包含非法路径，已拦截并中止导入。';
          Exit;
        end;
        BaseName := ExtractFileName(StringReplace(EntryName, '\', '/', [rfReplaceAll]));
        if SameText(BaseName, TRUSTED_SYNCTHING_FILENAME) then
          ExeIdx := I
        else if SameText(BaseName, TRUSTED_AGENT_FILENAME) then
          AgentIdx := I;
      end;
      if ExeIdx < 0 then
      begin
        Result.Status := eisMissing;
        Result.MessageZh := '伴生压缩包内未找到 syncthing.exe。';
        Exit;
      end;
      Zip.Read(ExeIdx, InStream, Hdr);
      try
        OutStream := TFileStream.Create(TmpPath, fmCreate or fmShareExclusive);
        try
          SetLength(Buf, 65536);
          Written := 0;
          repeat
            Got := InStream.Read(Buf[0], Length(Buf));
            if Got > 0 then
            begin
              Inc(Written, Got);
              if Written > TRUSTED_SYNCTHING_BYTES then
              begin
                FreeAndNil(OutStream);
                Result.Status := eisSizeMismatch;
                Result.MessageZh := '引擎解压体积超出受信任上限，已拦截防炸弹攻击。';
                Exit;
              end;
              OutStream.WriteBuffer(Buf[0], Got);
            end;
          until Got = 0;
          {$IFDEF MSWINDOWS}
          if not FlushFileBuffers(OutStream.Handle) then
          begin
            FreeAndNil(OutStream);
            Result.Status := eisIoError;
            Result.MessageZh := '引擎临时文件刷盘失败，已清理残留。';
            Exit;
          end;
          {$ENDIF}
        finally
          if OutStream <> nil then OutStream.Free;
        end;
      finally
        InStream.Free;
      end;
      Result := VerifyEngineBinary(TmpPath);
      if Result.Status <> eisReady then
      begin
        Result.VerifiedPath := '';
        Exit;
      end;
      if AgentIdx >= 0 then
      begin
        ForceDirectories(AgentDir);
        Zip.Read(AgentIdx, InStream, Hdr);
        try
          OutStream := TFileStream.Create(AgentTmp, fmCreate or fmShareExclusive);
          try
            SetLength(Buf, 65536);
            Written := 0;
            repeat
              Got := InStream.Read(Buf[0], Length(Buf));
              if Got > 0 then
              begin
                Inc(Written, Got);
                if Written > TRUSTED_AGENT_BYTES then
                begin
                  FreeAndNil(OutStream);
                  Result.Status := eisSizeMismatch;
                  Result.VerifiedPath := '';
                  Result.MessageZh := '后台代理解压体积超出受信任上限，已拦截防炸弹攻击。';
                  Exit;
                end;
                OutStream.WriteBuffer(Buf[0], Got);
              end;
            until Got = 0;
            {$IFDEF MSWINDOWS}
            if not FlushFileBuffers(OutStream.Handle) then
            begin
              FreeAndNil(OutStream);
              Result.Status := eisIoError;
              Result.VerifiedPath := '';
              Result.MessageZh := '后台代理临时文件刷盘失败，已清理残留。';
              Exit;
            end;
            {$ENDIF}
          finally
            if OutStream <> nil then OutStream.Free;
          end;
        finally
          InStream.Free;
        end;
        AgentOk := (TFile.GetSize(AgentTmp) = TRUSTED_AGENT_BYTES) and
                   (Sha256FileHexUpper(AgentTmp) = TRUSTED_AGENT_SHA256);
        if not AgentOk then
        begin
          Result.Status := eisHashMismatch;
          Result.VerifiedPath := '';
          Result.MessageZh := '伴生后台代理校验未通过，已中止导入并清理临时文件。';
          Exit;
        end;
      end;
      if TFile.Exists(DestPath) then
      begin
        TFile.Copy(DestPath, SynBakPath, True);
        HadSyn := True;
      end;
      {$IFDEF MSWINDOWS}
      if not MoveFileExW(PChar(TmpPath), PChar(DestPath), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      begin
        Result.Status := eisIoError;
        Result.VerifiedPath := '';
        Result.MessageZh := '引擎文件原子替换失败，已保留原状态不变。';
        Exit;
      end;
      if (AgentIdx >= 0) and
         (not MoveFileExW(PChar(AgentTmp), PChar(AgentDest), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH)) then
      begin
        if HadSyn and TFile.Exists(SynBakPath) then
          MoveFileExW(PChar(SynBakPath), PChar(DestPath), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH)
        else if TFile.Exists(DestPath) then
          try TFile.Delete(DestPath); except end;
        Result.Status := eisIoError;
        Result.VerifiedPath := '';
        Result.MessageZh := '后台代理文件原子替换失败，已回滚引擎文件并清理临时文件。';
        Exit;
      end;
      {$ELSE}
      if TFile.Exists(DestPath) then TFile.Delete(DestPath);
      TFile.Move(TmpPath, DestPath);
      if AgentIdx >= 0 then
      begin
        if TFile.Exists(AgentDest) then TFile.Delete(AgentDest);
        TFile.Move(AgentTmp, AgentDest);
      end;
      {$ENDIF}
      Result.VerifiedPath := DestPath;
    except
      on E: Exception do
      begin
        Result.Status := eisIoError;
        Result.VerifiedPath := '';
        Result.MessageZh := '导入伴生引擎失败：' + E.Message;
      end;
    end;
  finally
    Zip.Free;
    if TFile.Exists(TmpPath) then try TFile.Delete(TmpPath); except end;
    if TFile.Exists(AgentTmp) then try TFile.Delete(AgentTmp); except end;
    if TFile.Exists(SynBakPath) then try TFile.Delete(SynBakPath); except end;
  end;
end;

class function TSyncEnginePackBootstrap.BuildControlledArgs(const AHomeDir: string): string;
begin
  Result := Format('--no-browser --no-upgrade --home="%s"', [ExcludeTrailingPathDelimiter(Trim(AHomeDir))]);
end;

class function TSyncEnginePackBootstrap.GuideTwoStepZh: string;
begin
  Result := '1. 将配套伴生包 DeepSync-SyncthingEngine-win64.zip（含同步引擎 v2.1.7 与后台代理组件，主包因此轻巧小于 28 MB）放到本机任意文件夹；' + sLineBreak +
            '2. 点击「选择伴生引擎包导入」，全部校验通过后即可开始局域网同步（无需管理员权限）。';
end;

end.
