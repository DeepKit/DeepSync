unit uCredentialManager;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes;

const
  // Windows Credential Manager 常量
  CRED_TYPE_GENERIC = 1;
  CRED_PERSIST_LOCAL_MACHINE = 2;
  CRED_PERSIST_ENTERPRISE = 3;
  CRED_MAX_STRING_LENGTH = 256;
  CRED_MAX_CREDENTIAL_BLOB_SIZE = 512;

type
  // Windows Credential 结构
  PCREDENTIAL = ^CREDENTIAL;
  CREDENTIAL = record
    Flags: DWORD;
    Type_: DWORD;
    TargetName: PWideChar;
    Comment: PWideChar;
    LastWritten: TFileTime;
    CredentialBlobSize: DWORD;
    CredentialBlob: PByte;
    Persist: DWORD;
    AttributeCount: DWORD;
    Attributes: Pointer;
    TargetAlias: PWideChar;
    UserName: PWideChar;
  end;

  TNetworkCredential = record
    TargetName: string;   // 凭据标识（如 \\server\share）
    UserName: string;     // 用户名
    Password: string;     // 密码
    Domain: string;       // 域（可选）
    Comment: string;      // 备注
    function GetFullUserName: string;
  end;

  TCredentialManager = class
  private
    class function BuildTargetName(const APath: string): string;
  public
    /// <summary>保存网络凭据到 Windows 凭据管理器</summary>
    class function SaveCredential(const ACredential: TNetworkCredential): Boolean;
    
    /// <summary>从 Windows 凭据管理器读取凭据</summary>
    class function LoadCredential(const ATargetName: string; out ACredential: TNetworkCredential): Boolean;
    
    /// <summary>删除凭据</summary>
    class function DeleteCredential(const ATargetName: string): Boolean;
    
    /// <summary>检查凭据是否存在</summary>
    class function CredentialExists(const ATargetName: string): Boolean;
    
    /// <summary>为网络路径保存凭据</summary>
    class function SaveNetworkCredential(const ANetworkPath, AUserName, APassword: string; const ADomain: string = ''): Boolean;
    
    /// <summary>获取网络路径的凭据</summary>
    class function GetNetworkCredential(const ANetworkPath: string; out AUserName, APassword: string): Boolean;
    
    /// <summary>删除网络路径的凭据</summary>
    class function DeleteNetworkCredential(const ANetworkPath: string): Boolean;
    
    /// <summary>使用凭据连接网络路径</summary>
    class function ConnectWithCredential(const ANetworkPath: string): Boolean;
    
    /// <summary>断开网络路径连接</summary>
    class function DisconnectNetworkPath(const ANetworkPath: string): Boolean;
  end;

// Windows API 函数声明
function CredWriteW(Credential: PCREDENTIAL; Flags: DWORD): BOOL; stdcall; external 'advapi32.dll';
function CredReadW(TargetName: PWideChar; Type_: DWORD; Flags: DWORD; var Credential: PCREDENTIAL): BOOL; stdcall; external 'advapi32.dll';
function CredDeleteW(TargetName: PWideChar; Type_: DWORD; Flags: DWORD): BOOL; stdcall; external 'advapi32.dll';
procedure CredFree(Buffer: Pointer); stdcall; external 'advapi32.dll';

// WNet API
function WNetAddConnection2W(lpNetResource: Pointer; lpPassword, lpUserName: PWideChar; dwFlags: DWORD): DWORD; stdcall; external 'mpr.dll';
function WNetCancelConnection2W(lpName: PWideChar; dwFlags: DWORD; fForce: BOOL): DWORD; stdcall; external 'mpr.dll';

const
  RESOURCETYPE_DISK = 1;
  CONNECT_UPDATE_PROFILE = 1;
  CONNECT_TEMPORARY = 4;

type
  NETRESOURCEW = record
    dwScope: DWORD;
    dwType: DWORD;
    dwDisplayType: DWORD;
    dwUsage: DWORD;
    lpLocalName: PWideChar;
    lpRemoteName: PWideChar;
    lpComment: PWideChar;
    lpProvider: PWideChar;
  end;
  PNETRESOURCEW = ^NETRESOURCEW;

implementation

uses
  uLogger;

{ TNetworkCredential }

function TNetworkCredential.GetFullUserName: string;
begin
  if Domain <> '' then
    Result := Domain + '\' + UserName
  else
    Result := UserName;
end;

{ TCredentialManager }

class function TCredentialManager.BuildTargetName(const APath: string): string;
begin
  // 为网络路径生成凭据标识
  // 格式: syncLocal:server\share
  Result := 'syncLocal:' + APath.Replace('\\', '').Replace('\', '_');
end;

class function TCredentialManager.SaveCredential(const ACredential: TNetworkCredential): Boolean;
var
  Cred: CREDENTIAL;
  PasswordBytes: TBytes;
  TargetNameW, CommentW, UserNameW: WideString;
begin
  Result := False;
  
  if (ACredential.TargetName = '') or (ACredential.UserName = '') then
  begin
    Logger.LogWarning('CredentialManager', 'Invalid credential: empty target or username');
    Exit;
  end;
  
  try
    // 转换为 WideString
    TargetNameW := ACredential.TargetName;
    CommentW := ACredential.Comment;
    UserNameW := ACredential.GetFullUserName;
    
    // 密码转换为字节
    PasswordBytes := TEncoding.Unicode.GetBytes(ACredential.Password);
    
    // 初始化凭据结构
    FillChar(Cred, SizeOf(Cred), 0);
    Cred.Type_ := CRED_TYPE_GENERIC;
    Cred.TargetName := PWideChar(TargetNameW);
    Cred.Comment := PWideChar(CommentW);
    Cred.CredentialBlobSize := Length(PasswordBytes);
    if Length(PasswordBytes) > 0 then
      Cred.CredentialBlob := @PasswordBytes[0]
    else
      Cred.CredentialBlob := nil;
    Cred.Persist := CRED_PERSIST_LOCAL_MACHINE;
    Cred.UserName := PWideChar(UserNameW);
    
    // 写入凭据
    Result := CredWriteW(@Cred, 0);
    
    if Result then
      Logger.LogInfo('CredentialManager', 'Credential saved: ' + ACredential.TargetName)
    else
      Logger.LogError('CredentialManager', 'Failed to save credential: ' + SysErrorMessage(GetLastError));
      
    // 清除密码字节
    FillChar(PasswordBytes[0], Length(PasswordBytes), 0);
  except
    on E: Exception do
    begin
      Logger.LogError('CredentialManager', 'SaveCredential exception: ' + E.Message);
      Result := False;
    end;
  end;
end;

class function TCredentialManager.LoadCredential(const ATargetName: string; out ACredential: TNetworkCredential): Boolean;
var
  PCred: PCREDENTIAL;
  TargetNameW: WideString;
  PasswordBytes: TBytes;
begin
  Result := False;
  FillChar(ACredential, SizeOf(ACredential), 0);
  
  if ATargetName = '' then Exit;
  
  try
    TargetNameW := ATargetName;
    PCred := nil;
    
    if CredReadW(PWideChar(TargetNameW), CRED_TYPE_GENERIC, 0, PCred) then
    begin
      try
        ACredential.TargetName := ATargetName;
        
        if PCred^.UserName <> nil then
          ACredential.UserName := string(PCred^.UserName);
        
        if PCred^.Comment <> nil then
          ACredential.Comment := string(PCred^.Comment);
        
        // 读取密码
        if (PCred^.CredentialBlobSize > 0) and (PCred^.CredentialBlob <> nil) then
        begin
          SetLength(PasswordBytes, PCred^.CredentialBlobSize);
          Move(PCred^.CredentialBlob^, PasswordBytes[0], PCred^.CredentialBlobSize);
          ACredential.Password := TEncoding.Unicode.GetString(PasswordBytes);
          // 清除密码字节
          FillChar(PasswordBytes[0], Length(PasswordBytes), 0);
        end;
        
        // 解析域名
        var SlashPos := Pos('\', ACredential.UserName);
        if SlashPos > 0 then
        begin
          ACredential.Domain := Copy(ACredential.UserName, 1, SlashPos - 1);
          ACredential.UserName := Copy(ACredential.UserName, SlashPos + 1, MaxInt);
        end;
        
        Result := True;
        Logger.LogInfo('CredentialManager', 'Credential loaded: ' + ATargetName);
      finally
        CredFree(PCred);
      end;
    end
    else
      Logger.LogWarning('CredentialManager', 'Credential not found: ' + ATargetName);
  except
    on E: Exception do
    begin
      Logger.LogError('CredentialManager', 'LoadCredential exception: ' + E.Message);
      Result := False;
    end;
  end;
end;

class function TCredentialManager.DeleteCredential(const ATargetName: string): Boolean;
var
  TargetNameW: WideString;
begin
  Result := False;
  
  if ATargetName = '' then Exit;
  
  try
    TargetNameW := ATargetName;
    Result := CredDeleteW(PWideChar(TargetNameW), CRED_TYPE_GENERIC, 0);
    
    if Result then
      Logger.LogInfo('CredentialManager', 'Credential deleted: ' + ATargetName)
    else
      Logger.LogWarning('CredentialManager', 'Failed to delete credential: ' + ATargetName);
  except
    on E: Exception do
    begin
      Logger.LogError('CredentialManager', 'DeleteCredential exception: ' + E.Message);
      Result := False;
    end;
  end;
end;

class function TCredentialManager.CredentialExists(const ATargetName: string): Boolean;
var
  PCred: PCREDENTIAL;
  TargetNameW: WideString;
begin
  Result := False;
  
  if ATargetName = '' then Exit;
  
  try
    TargetNameW := ATargetName;
    PCred := nil;
    
    Result := CredReadW(PWideChar(TargetNameW), CRED_TYPE_GENERIC, 0, PCred);
    if Result and (PCred <> nil) then
      CredFree(PCred);
  except
    Result := False;
  end;
end;

class function TCredentialManager.SaveNetworkCredential(const ANetworkPath, AUserName, APassword: string; const ADomain: string): Boolean;
var
  Cred: TNetworkCredential;
begin
  Cred.TargetName := BuildTargetName(ANetworkPath);
  Cred.UserName := AUserName;
  Cred.Password := APassword;
  Cred.Domain := ADomain;
  Cred.Comment := 'syncLocal: ' + ANetworkPath;
  
  Result := SaveCredential(Cred);
end;

class function TCredentialManager.GetNetworkCredential(const ANetworkPath: string; out AUserName, APassword: string): Boolean;
var
  Cred: TNetworkCredential;
begin
  AUserName := '';
  APassword := '';
  
  Result := LoadCredential(BuildTargetName(ANetworkPath), Cred);
  if Result then
  begin
    AUserName := Cred.GetFullUserName;
    APassword := Cred.Password;
  end;
end;

class function TCredentialManager.DeleteNetworkCredential(const ANetworkPath: string): Boolean;
begin
  Result := DeleteCredential(BuildTargetName(ANetworkPath));
end;

class function TCredentialManager.ConnectWithCredential(const ANetworkPath: string): Boolean;
var
  NetResource: NETRESOURCEW;
  UserName, Password: string;
  UserNameW, PasswordW, RemoteNameW: WideString;
  Ret: DWORD;
begin
  Result := False;
  
  // 检查是否是网络路径
  if not ANetworkPath.StartsWith('\\') then
  begin
    Result := True; // 本地路径无需连接
    Exit;
  end;
  
  // 提取 \\server\share 部分
  var Parts := ANetworkPath.Split(['\'], TStringSplitOptions.ExcludeEmpty);
  if Length(Parts) < 2 then Exit;
  
  var SharePath := '\\' + Parts[0] + '\' + Parts[1];
  
  // 尝试获取保存的凭据
  if not GetNetworkCredential(SharePath, UserName, Password) then
  begin
    Logger.LogWarning('CredentialManager', 'No credential found for: ' + SharePath);
    Exit;
  end;
  
  try
    RemoteNameW := SharePath;
    UserNameW := UserName;
    PasswordW := Password;
    
    // 初始化网络资源结构
    FillChar(NetResource, SizeOf(NetResource), 0);
    NetResource.dwType := RESOURCETYPE_DISK;
    NetResource.lpRemoteName := PWideChar(RemoteNameW);
    NetResource.lpLocalName := nil; // 不映射驱动器号
    
    // 连接
    Ret := WNetAddConnection2W(@NetResource, PWideChar(PasswordW), PWideChar(UserNameW), CONNECT_TEMPORARY);
    
    case Ret of
      NO_ERROR:
        begin
          Result := True;
          Logger.LogInfo('CredentialManager', 'Connected to: ' + SharePath);
        end;
      ERROR_ALREADY_ASSIGNED, 1219: // 已连接
        begin
          Result := True;
          Logger.LogInfo('CredentialManager', 'Already connected to: ' + SharePath);
        end;
      else
        Logger.LogError('CredentialManager', 'Failed to connect to ' + SharePath + ': ' + SysErrorMessage(Ret));
    end;
    
    // 清除密码
    FillChar(PasswordW[1], Length(PasswordW) * SizeOf(WideChar), 0);
  except
    on E: Exception do
    begin
      Logger.LogError('CredentialManager', 'ConnectWithCredential exception: ' + E.Message);
      Result := False;
    end;
  end;
end;

class function TCredentialManager.DisconnectNetworkPath(const ANetworkPath: string): Boolean;
var
  RemoteNameW: WideString;
  Ret: DWORD;
begin
  Result := False;
  
  if not ANetworkPath.StartsWith('\\') then
  begin
    Result := True;
    Exit;
  end;
  
  // 提取 \\server\share 部分
  var Parts := ANetworkPath.Split(['\'], TStringSplitOptions.ExcludeEmpty);
  if Length(Parts) < 2 then Exit;
  
  var SharePath := '\\' + Parts[0] + '\' + Parts[1];
  
  try
    RemoteNameW := SharePath;
    Ret := WNetCancelConnection2W(PWideChar(RemoteNameW), 0, False);
    
    if Ret = NO_ERROR then
    begin
      Result := True;
      Logger.LogInfo('CredentialManager', 'Disconnected from: ' + SharePath);
    end
    else if (Ret = ERROR_NOT_CONNECTED) or (Ret = 2250) then
    begin
      Result := True; // 未连接，视为成功
    end
    else
      Logger.LogWarning('CredentialManager', 'Failed to disconnect from ' + SharePath + ': ' + SysErrorMessage(Ret));
  except
    on E: Exception do
    begin
      Logger.LogError('CredentialManager', 'DisconnectNetworkPath exception: ' + E.Message);
      Result := False;
    end;
  end;
end;

end.
