unit uBasicProtection;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Hash, System.NetEncoding, System.IOUtils,
  System.AnsiStrings, System.DateUtils, System.Math, DeepBase.i18n;

const
  // Windows Crypto API 常量
  PROV_RSA_FULL = 1;
  PROV_RSA_AES = 24;
  CRYPT_VERIFYCONTEXT = $F0000000;
  CRYPT_EXPORTABLE = $00000001;
  CALG_SHA_256 = $0000800c;
  CALG_AES_256 = $00006610;
  KP_MODE = 4;
  KP_IV = 1;
  CRYPT_MODE_CBC = 1;
  HP_HASHVAL = 2;
  MS_ENH_RSA_AES_PROV = 'Microsoft Enhanced RSA and AES Cryptographic Provider';

type
  HCRYPTPROV = THandle;
  HCRYPTKEY = THandle;
  HCRYPTHASH = THandle;

// Windows Crypto API 函数声明
function CryptAcquireContext(var phProv: HCRYPTPROV; pszContainer: PAnsiChar;
  pszProvider: PAnsiChar; dwProvType: DWORD; dwFlags: DWORD): BOOL; stdcall; external 'advapi32.dll' name 'CryptAcquireContextA';

function CryptReleaseContext(hProv: HCRYPTPROV; dwFlags: DWORD): BOOL; stdcall; external 'advapi32.dll';

function CryptGenRandom(hProv: HCRYPTPROV; dwLen: DWORD; pbBuffer: PByte): BOOL; stdcall; external 'advapi32.dll';

function CryptCreateHash(hProv: HCRYPTPROV; Algid: DWORD; hKey: HCRYPTKEY;
  dwFlags: DWORD; var phHash: HCRYPTHASH): BOOL; stdcall; external 'advapi32.dll';

function CryptHashData(hHash: HCRYPTHASH; pbData: PByte; dwDataLen: DWORD;
  dwFlags: DWORD): BOOL; stdcall; external 'advapi32.dll';

function CryptDeriveKey(hProv: HCRYPTPROV; Algid: DWORD; hBaseData: HCRYPTHASH;
  dwFlags: DWORD; var phKey: HCRYPTKEY): BOOL; stdcall; external 'advapi32.dll';

function CryptSetKeyParam(hKey: HCRYPTKEY; dwParam: DWORD; pbData: PByte;
  dwFlags: DWORD): BOOL; stdcall; external 'advapi32.dll';

function CryptEncrypt(hKey: HCRYPTKEY; hHash: HCRYPTHASH; Final: BOOL;
  dwFlags: DWORD; pbData: PByte; var pdwDataLen: DWORD; dwBufLen: DWORD): BOOL; stdcall; external 'advapi32.dll';

function CryptDecrypt(hKey: HCRYPTKEY; hHash: HCRYPTHASH; Final: BOOL;
  dwFlags: DWORD; pbData: PByte; var pdwDataLen: DWORD): BOOL; stdcall; external 'advapi32.dll';

function CryptDestroyKey(hKey: HCRYPTKEY): BOOL; stdcall; external 'advapi32.dll';

function CryptDestroyHash(hHash: HCRYPTHASH): BOOL; stdcall; external 'advapi32.dll';

function CryptGetHashParam(hHash: HCRYPTHASH; dwParam: DWORD; pbData: PByte;
  var pdwDataLen: DWORD; dwFlags: DWORD): BOOL; stdcall; external 'advapi32.dll';

type
  TBasicProtection = class
  private
    class var FMachineKey: string;
    class function GenerateRandomIV: TBytes;
    class function BytesToHex(const ABytes: TBytes): string;
    class function HexToBytes(const AHex: string): TBytes;
    class function PadData(const AData: TBytes; ABlockSize: Integer): TBytes;
    class function UnpadData(const AData: TBytes): TBytes;
    class function CalculateHMACBinary(const AData: TBytes; const AKey: TBytes): TBytes;
    class function GetHashBytes(hHash: HCRYPTHASH): TBytes;
    class function GetMachineFingerprint: string;
  public
    // 密钥生成
    class function GetDynamicKey: string;
    class function GetDefaultKey: string;
    // 加密解密
    class function EncryptSensitiveData(const AData: string; const APassword: string = ''): string;
    class function DecryptSensitiveData(const AEncryptedData: string; const APassword: string = ''): string;
    class function EncryptBinaryData(const AData: TBytes; const APassword: string = ''): TBytes;
    class function DecryptBinaryData(const AEncryptedData: TBytes; const APassword: string = ''): TBytes;
    // 完整性校验
    class function CalculateHMAC(const AData: string; const APassword: string = ''): string;
    class function VerifyDataIntegrity(const AData, AHMAC: string; const APassword: string = ''): Boolean;
    class function CalculateFileHash(const AFileName: string): string;
    class function CalculateDataHash(const AData: TBytes): string;
  end;

implementation

// 获取机器指纹（基于硬件特征生成唯一标识）
class function TBasicProtection.GetMachineFingerprint: string;
var
  ComputerName: array[0..MAX_COMPUTERNAME_LENGTH] of Char;
  Size: DWORD;
  VolumeSerial: DWORD;
  MaxCompLen, FSFlags: DWORD;
  Combined: string;
begin
  // 获取计算机名
  Size := MAX_COMPUTERNAME_LENGTH + 1;
  GetComputerName(ComputerName, Size);
  
  // 获取系统盘卷序列号
  VolumeSerial := 0;
  GetVolumeInformation('C:\', nil, 0, @VolumeSerial, MaxCompLen, FSFlags, nil, 0);
  
  // 组合生成指纹
  Combined := string(ComputerName) + IntToStr(VolumeSerial) + 'DeepSync_Salt_2024';
  Result := THashSHA2.GetHashString(Combined, THashSHA2.TSHA2Version.SHA256);
end;

// 获取默认密钥（基于机器指纹，每台机器唯一）
class function TBasicProtection.GetDefaultKey: string;
begin
  if FMachineKey = '' then
    FMachineKey := GetMachineFingerprint;
  Result := FMachineKey;
end;

// 动态密钥生成（已废弃，保留接口兼容性，返回机器指纹密钥）
class function TBasicProtection.GetDynamicKey: string;
begin
  Result := GetDefaultKey;
end;

// 生成随机IV (使用Windows CryptoAPI)
class function TBasicProtection.GenerateRandomIV: TBytes;
var
  hProv: HCRYPTPROV;
begin
  SetLength(Result, 16); // AES块大小为16字节
  
  if CryptAcquireContext(hProv, nil, nil, PROV_RSA_FULL, CRYPT_VERIFYCONTEXT) then
  try
    if not CryptGenRandom(hProv, 16, @Result[0]) then
      raise Exception.Create(T('Security.RandomIVGenerateFailed'));
  finally
    CryptReleaseContext(hProv, 0);
  end
  else
    raise Exception.Create(T('Security.CryptoContextAcquireFailed'));
end;

// 数据填充（PKCS7）
class function TBasicProtection.PadData(const AData: TBytes; ABlockSize: Integer): TBytes;
var
  PadLength: Integer;
  I: Integer;
begin
  PadLength := ABlockSize - (Length(AData) mod ABlockSize);
  if PadLength = 0 then
    PadLength := ABlockSize;
    
  SetLength(Result, Length(AData) + PadLength);
  Move(AData[0], Result[0], Length(AData));
  
  for I := Length(AData) to High(Result) do
    Result[I] := PadLength;
end;

// 移除填充
class function TBasicProtection.UnpadData(const AData: TBytes): TBytes;
var
  PadLength: Integer;
  I: Integer;
begin
  if Length(AData) = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  
  PadLength := AData[High(AData)];
  
  // 验证填充的正确性
  for I := Length(AData) - PadLength to High(AData) do
  begin
    if AData[I] <> PadLength then
      raise Exception.Create(T('Security.InvalidPadding'));
  end;
  
  SetLength(Result, Length(AData) - PadLength);
  if Length(Result) > 0 then
    Move(AData[0], Result[0], Length(Result));
end;

// AES-256-CBC加密 (使用Windows CryptoAPI)
class function TBasicProtection.EncryptSensitiveData(const AData: string; const APassword: string = ''): string;
var
  hProv: HCRYPTPROV;
  hKey: HCRYPTKEY;
  hHash: HCRYPTHASH;
  DataBytes, EncryptedData, IV, PaddedData: TBytes;
  DataLen: DWORD;
  KeyBytes: TBytes;
  ActualPassword: string;
begin
  if AData = '' then
  begin
    Result := '';
    Exit;
  end;

  // 如果密码为空，使用基于机器指纹的默认密钥
  if APassword = '' then
    ActualPassword := GetDefaultKey
  else
    ActualPassword := APassword;

  KeyBytes := TEncoding.UTF8.GetBytes(ActualPassword);
  DataBytes := TEncoding.UTF8.GetBytes(AData);
  IV := GenerateRandomIV;
  
  // 获取AES加密上下文
  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise Exception.Create(T('Security.AesEncryptContextAcquireFailed'));
  
  try
    // 创建哈希对象用于密钥派生
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise Exception.Create(T('Security.HashObjectCreateFailed'));
    
    try
      // 添加密钥数据到哈希
      if not CryptHashData(hHash, @KeyBytes[0], Length(KeyBytes), 0) then
        raise Exception.Create(T('Security.HashKeyDataFailed'));
      
      // 从哈希派生AES-256密钥
      if not CryptDeriveKey(hProv, CALG_AES_256, hHash, CRYPT_EXPORTABLE, hKey) then
        raise Exception.Create(T('Security.AesKeyDeriveFailed'));
      
      try
        // 设置CBC模式
        var Mode: DWORD := CRYPT_MODE_CBC;
        if not CryptSetKeyParam(hKey, KP_MODE, @Mode, 0) then
          raise Exception.Create(T('Security.CbcModeSetFailed'));
        
        // 设置IV
        if not CryptSetKeyParam(hKey, KP_IV, @IV[0], 0) then
          raise Exception.Create(T('Security.IvSetFailed'));
        
        // 手动填充数据
        PaddedData := PadData(DataBytes, 16);
        DataLen := Length(PaddedData);
        
        // 为加密预留足够空间
        SetLength(EncryptedData, DataLen + 16);
        Move(PaddedData[0], EncryptedData[0], DataLen);
        
        // 执行AES-256-CBC加密
        if not CryptEncrypt(hKey, 0, True, 0, @EncryptedData[0], DataLen, Length(EncryptedData)) then
          raise Exception.Create(T('Security.AesEncryptFailed'));
        
        // 调整加密数据长度
        SetLength(EncryptedData, DataLen);
        
        // 返回 IV + 加密数据 的十六进制表示
        Result := BytesToHex(IV) + '|' + BytesToHex(EncryptedData);
        
      finally
        CryptDestroyKey(hKey);
      end;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

// AES-256-CBC解密
class function TBasicProtection.DecryptSensitiveData(const AEncryptedData: string; const APassword: string = ''): string;
var
  hProv: HCRYPTPROV;
  hKey: HCRYPTKEY;
  hHash: HCRYPTHASH;
  Parts: TArray<string>;
  IV, EncryptedBytes, DecryptedData: TBytes;
  DataLen: DWORD;
  KeyBytes: TBytes;
  ActualPassword: string;
begin
  Result := '';
  
  if AEncryptedData = '' then
    Exit;
  
  // 分离IV和加密数据
  Parts := AEncryptedData.Split(['|']);
  if Length(Parts) <> 2 then
    raise Exception.Create(T('Security.EncryptedDataFormatInvalid'));
  
  IV := HexToBytes(Parts[0]);
  EncryptedBytes := HexToBytes(Parts[1]);
  
  // 如果密码为空，使用基于机器指纹的默认密钥
  if APassword = '' then
    ActualPassword := GetDefaultKey
  else
    ActualPassword := APassword;

  KeyBytes := TEncoding.UTF8.GetBytes(ActualPassword);
  
  // 获取AES解密上下文
  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise Exception.Create(T('Security.AesDecryptContextAcquireFailed'));
  
  try
    // 创建哈希对象用于密钥派生
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise Exception.Create(T('Security.HashObjectCreateFailed'));
    
    try
      // 添加密钥数据到哈希
      if not CryptHashData(hHash, @KeyBytes[0], Length(KeyBytes), 0) then
        raise Exception.Create(T('Security.HashKeyDataFailed'));
      
      // 从哈希派生AES-256密钥
      if not CryptDeriveKey(hProv, CALG_AES_256, hHash, CRYPT_EXPORTABLE, hKey) then
        raise Exception.Create(T('Security.AesKeyDeriveFailed'));
      
      try
        // 设置CBC模式
        var Mode: DWORD := CRYPT_MODE_CBC;
        if not CryptSetKeyParam(hKey, KP_MODE, @Mode, 0) then
          raise Exception.Create(T('Security.CbcModeSetFailed'));
        
        // 设置IV
        if not CryptSetKeyParam(hKey, KP_IV, @IV[0], 0) then
          raise Exception.Create(T('Security.IvSetFailed'));
        
        // 准备解密数据
        DecryptedData := Copy(EncryptedBytes);
        DataLen := Length(DecryptedData);
        
        // 执行AES-256-CBC解密
        if not CryptDecrypt(hKey, 0, True, 0, @DecryptedData[0], DataLen) then
          raise Exception.Create(T('Security.AesDecryptFailed'));
        
        // 调整解密数据长度并移除填充
        SetLength(DecryptedData, DataLen);
        DecryptedData := UnpadData(DecryptedData);
        Result := TEncoding.UTF8.GetString(DecryptedData);
        
      finally
        CryptDestroyKey(hKey);
      end;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

// 二进制数据加密
class function TBasicProtection.EncryptBinaryData(const AData: TBytes; const APassword: string = ''): TBytes;
var
  hProv: HCRYPTPROV;
  hKey: HCRYPTKEY;
  hHash: HCRYPTHASH;
  EncryptedData, IV, PaddedData: TBytes;
  DataLen: DWORD;
  KeyBytes: TBytes;
  ActualPassword: string;
begin
  if Length(AData) = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  // 如果密码为空，使用基于机器指纹的默认密钥
  if APassword = '' then
    ActualPassword := GetDefaultKey
  else
    ActualPassword := APassword;

  KeyBytes := TEncoding.UTF8.GetBytes(ActualPassword);
  IV := GenerateRandomIV;
  
  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise Exception.Create(T('Security.AesEncryptContextAcquireFailed'));
  
  try
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise Exception.Create(T('Security.HashObjectCreateFailed'));
    
    try
      if not CryptHashData(hHash, @KeyBytes[0], Length(KeyBytes), 0) then
        raise Exception.Create(T('Security.HashKeyDataFailed'));
      
      if not CryptDeriveKey(hProv, CALG_AES_256, hHash, CRYPT_EXPORTABLE, hKey) then
        raise Exception.Create(T('Security.AesKeyDeriveFailed'));
      
      try
        var Mode: DWORD := CRYPT_MODE_CBC;
        if not CryptSetKeyParam(hKey, KP_MODE, @Mode, 0) then
          raise Exception.Create(T('Security.CbcModeSetFailed'));
        
        if not CryptSetKeyParam(hKey, KP_IV, @IV[0], 0) then
          raise Exception.Create(T('Security.IvSetFailed'));
        
        // 手动填充数据
        PaddedData := PadData(AData, 16);
        DataLen := Length(PaddedData);
        
        // 为加密预留足够空间（可能需要额外的块）
        SetLength(EncryptedData, DataLen + 16);
        Move(PaddedData[0], EncryptedData[0], DataLen);
        
        if not CryptEncrypt(hKey, 0, True, 0, @EncryptedData[0], DataLen, Length(EncryptedData)) then
          raise Exception.Create(T('Security.AesEncryptFailed'));
        
        SetLength(EncryptedData, DataLen);
        
        // 返回 IV + 加密数据
        SetLength(Result, Length(IV) + Length(EncryptedData));
        Move(IV[0], Result[0], Length(IV));
        Move(EncryptedData[0], Result[Length(IV)], Length(EncryptedData));
        
      finally
        CryptDestroyKey(hKey);
      end;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

// 二进制数据解密
class function TBasicProtection.DecryptBinaryData(const AEncryptedData: TBytes; const APassword: string = ''): TBytes;
var
  hProv: HCRYPTPROV;
  hKey: HCRYPTKEY;
  hHash: HCRYPTHASH;
  IV, EncryptedBytes, DecryptedData: TBytes;
  DataLen: DWORD;
  KeyBytes: TBytes;
  Mode: DWORD;
  ActualPassword: string;
begin
  SetLength(Result, 0);
  if Length(AEncryptedData) < 16 then Exit;

  // 分离IV和加密数据
  SetLength(IV, 16);
  Move(AEncryptedData[0], IV[0], 16);
  SetLength(EncryptedBytes, Length(AEncryptedData) - 16);
  Move(AEncryptedData[16], EncryptedBytes[0], Length(EncryptedBytes));

  // 如果密码为空，使用基于机器指纹的默认密钥
  if APassword = '' then
    ActualPassword := GetDefaultKey
  else
    ActualPassword := APassword;

  KeyBytes := TEncoding.UTF8.GetBytes(ActualPassword);
  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise Exception.Create(T('Security.AesDecryptContextAcquireFailed'));

  try
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise Exception.Create(T('Security.HashObjectCreateFailed'));
    try
      if not CryptHashData(hHash, @KeyBytes[0], Length(KeyBytes), 0) then
        raise Exception.Create(T('Security.HashKeyDataFailed'));
      if not CryptDeriveKey(hProv, CALG_AES_256, hHash, CRYPT_EXPORTABLE, hKey) then
        raise Exception.Create(T('Security.AesKeyDeriveFailed'));
      try
        Mode := CRYPT_MODE_CBC;
        if not CryptSetKeyParam(hKey, KP_MODE, @Mode, 0) then
          raise Exception.Create(T('Security.CbcModeSetFailed'));
        if not CryptSetKeyParam(hKey, KP_IV, @IV[0], 0) then
          raise Exception.Create(T('Security.IvSetFailed'));

        DecryptedData := Copy(EncryptedBytes);
        DataLen := Length(DecryptedData);
        if not CryptDecrypt(hKey, 0, True, 0, @DecryptedData[0], DataLen) then
          raise Exception.Create(T('Security.AesDecryptFailed'));

        SetLength(DecryptedData, DataLen);
        Result := UnpadData(DecryptedData);
      finally
        CryptDestroyKey(hKey);
      end;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

// 使用SHA256计算HMAC
class function TBasicProtection.CalculateHMACBinary(const AData: TBytes; const AKey: TBytes): TBytes;
var
  hProv: HCRYPTPROV;
  hHash: HCRYPTHASH;
  HashBytes: TBytes;
begin
  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise Exception.Create(T('Security.Sha256ContextAcquireFailed'));
  try
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise Exception.Create(T('Security.Sha256HashObjectCreateFailed'));
    try
      if not CryptHashData(hHash, @AKey[0], Length(AKey), 0) then
        raise Exception.Create(T('Security.HashKeyDataFailed'));
      if not CryptHashData(hHash, @AData[0], Length(AData), 0) then
        raise Exception.Create(T('Security.HashDataFailed'));
      HashBytes := GetHashBytes(hHash);
      Result := HashBytes;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

// 数据完整性验证
class function TBasicProtection.VerifyDataIntegrity(const AData, AHMAC: string; const APassword: string = ''): Boolean;
begin
  Result := SameText(CalculateHMAC(AData, APassword), AHMAC);
end;

// 文件哈希计算
class function TBasicProtection.CalculateFileHash(const AFileName: string): string;
var
  FileStream: TFileStream;
begin
  if not TFile.Exists(AFileName) then
    raise Exception.Create(TFmt('Security.FileNotFoundFmt', [AFileName]));

  FileStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := THashSHA2.GetHashString(FileStream);
  finally
    FileStream.Free;
  end;
end;

// 数据哈希计算
class function TBasicProtection.CalculateDataHash(const AData: TBytes): string;
var
  DataString: string;
begin
  DataString := TEncoding.UTF8.GetString(AData);
  Result := THashSHA2.GetHashString(DataString);
end;

// 字节数组转十六进制字符串
class function TBasicProtection.BytesToHex(const ABytes: TBytes): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Length(ABytes) - 1 do
    Result := Result + IntToHex(ABytes[I], 2);
end;

// 十六进制字符串转字节数组
class function TBasicProtection.HexToBytes(const AHex: string): TBytes;
var
  I: Integer;
begin
  SetLength(Result, Length(AHex) div 2);
  for I := 0 to Length(Result) - 1 do
    Result[I] := StrToInt('$' + Copy(AHex, I * 2 + 1, 2));
end;

// 获取哈希字节数组（辅助函数）
class function TBasicProtection.GetHashBytes(hHash: HCRYPTHASH): TBytes;
var
  HashLen, Len: DWORD;
begin
  HashLen := 32; // SHA256
  Len := HashLen;
  SetLength(Result, HashLen);
  if not CryptGetHashParam(hHash, HP_HASHVAL, @Result[0], Len, 0) then
    raise Exception.Create(T('Security.HashValueGetFailed'));
end;

// 计算HMAC字符串
class function TBasicProtection.CalculateHMAC(const AData: string; const APassword: string = ''): string;
var
  DataBytes, KeyBytes, HMACBytes: TBytes;
  ActualPassword: string;
begin
  // 如果密码为空，使用基于机器指纹的默认密钥
  if APassword = '' then
    ActualPassword := GetDefaultKey
  else
    ActualPassword := APassword;

  DataBytes := TEncoding.UTF8.GetBytes(AData);
  KeyBytes := TEncoding.UTF8.GetBytes(ActualPassword);
  HMACBytes := CalculateHMACBinary(DataBytes, KeyBytes);
  Result := BytesToHex(HMACBytes);
end;

end.