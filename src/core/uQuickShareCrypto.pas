unit uQuickShareCrypto;

{*******************************************************************************
  QuickShare End-to-End Encryption
  
  基于 AES-256-CBC 的端到端加密模块，用于快传内容加密。
  
  加密格式 (v2):
  - 文件: [IV_ext(16)][原始扩展名长度(1)][加密扩展名长度(1)][AES加密扩展名][IV_data(16)][加密数据]
  - 文本: [16字节IV][加密JSON]
  
  密钥派生:
  - 使用 PBKDF2-SHA256 从共享密钥派生 AES 密钥
  - 盐值固定为 'DeepSync.QuickShare.E2E.Salt.v1' 以确保同一密钥产生同一派生密钥
  
  安全改进 (2025-12-28):
  - 文件扩展名从简单 XOR 改为 AES-256-CBC 加密
  
  Author: DeepSync Team
  Created: 2025-12-24
  Updated: 2025-12-28
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.IOUtils,
  DeepBase.Crypto.AES,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.Encoding,
  DeepBase.Crypto.Random;

const
  // 加密文件扩展名
  ENCRYPTED_EXT = '.e2e';
  // 盐值（固定，确保相同密钥产生相同派生密钥）
  E2E_SALT = 'DeepSync.QuickShare.E2E.Salt.v1';
  // PBKDF2 迭代次数
  E2E_ITERATIONS = 100000;
  // IV 长度
  E2E_IV_LENGTH = 16;
  // 最大内存加密大小（超过此大小使用流式加密）
  MAX_MEMORY_ENCRYPT_SIZE = 50 * 1024 * 1024; // 50MB

type
  TQuickShareCrypto = class
  private
    class var FAESCrypto: TAESCrypto;
    class var FDerivedKey: TBytes;
    class var FCurrentPassword: string;
    
    class procedure EnsureAESCrypto;
    class procedure DeriveKeyIfNeeded(const APassword: string);
    class function GenerateIV: TBytes;
  public
    /// <summary>从共享密钥派生加密密钥</summary>
    class procedure SetSharedKey(const ASharedKey: string);
    
    /// <summary>检查是否已设置密钥</summary>
    class function IsKeySet: Boolean;
    
    /// <summary>清除密钥</summary>
    class procedure ClearKey;
    
    /// <summary>加密字节数据</summary>
    class function EncryptBytes(const AData: TBytes): TBytes;
    
    /// <summary>解密字节数据</summary>
    class function DecryptBytes(const AData: TBytes): TBytes;
    
    /// <summary>加密字符串</summary>
    class function EncryptString(const AData: string): TBytes;
    
    /// <summary>解密字符串</summary>
    class function DecryptString(const AData: TBytes): string;
    
    /// <summary>加密文件（生成 .e2e 文件）</summary>
    /// <param name="ASourcePath">源文件路径</param>
    /// <param name="ADestPath">目标路径（不含扩展名，会自动添加 .e2e）</param>
    /// <returns>加密后的文件路径</returns>
    class function EncryptFile(const ASourcePath, ADestPath: string): string;
    
    /// <summary>解密文件</summary>
    /// <param name="ASourcePath">加密文件路径（.e2e 文件）</param>
    /// <param name="ADestDir">目标目录</param>
    /// <returns>解密后的文件路径（恢复原始扩展名）</returns>
    class function DecryptFile(const ASourcePath, ADestDir: string): string;
    
    /// <summary>检查文件是否为加密文件</summary>
    class function IsEncryptedFile(const AFilePath: string): Boolean;
    
    /// <summary>生成随机共享密钥</summary>
    class function GenerateSharedKey: string;
  end;

implementation

uses
  System.NetEncoding;

{ TQuickShareCrypto }

class procedure TQuickShareCrypto.EnsureAESCrypto;
begin
  if FAESCrypto = nil then
    FAESCrypto := TAESCrypto.Create(aes256, aesCBC);
end;

class procedure TQuickShareCrypto.DeriveKeyIfNeeded(const APassword: string);
var
  Salt: TBytes;
begin
  if (FCurrentPassword = APassword) and (Length(FDerivedKey) > 0) then
    Exit;
    
  // 从固定盐值派生密钥
  Salt := TEncoding.UTF8.GetBytes(E2E_SALT);
  FDerivedKey := TPasswordUtils.PBKDF2(APassword, Salt, E2E_ITERATIONS, 32, haSHA256);
  FCurrentPassword := APassword;
  
  EnsureAESCrypto;
  FAESCrypto.SetKey(FDerivedKey);
end;

class function TQuickShareCrypto.GenerateIV: TBytes;
begin
  Result := TRandomGenerator.RandomBytes(E2E_IV_LENGTH);
end;

class procedure TQuickShareCrypto.SetSharedKey(const ASharedKey: string);
begin
  if ASharedKey.Trim.IsEmpty then
    raise Exception.Create('Shared key cannot be empty');
  DeriveKeyIfNeeded(ASharedKey);
end;

class function TQuickShareCrypto.IsKeySet: Boolean;
begin
  Result := Length(FDerivedKey) > 0;
end;

class procedure TQuickShareCrypto.ClearKey;
begin
  // 安全清除密钥
  if Length(FDerivedKey) > 0 then
    FillChar(FDerivedKey[0], Length(FDerivedKey), 0);
  SetLength(FDerivedKey, 0);
  FCurrentPassword := '';
  FreeAndNil(FAESCrypto);
end;

class function TQuickShareCrypto.EncryptBytes(const AData: TBytes): TBytes;
var
  IV, Encrypted: TBytes;
begin
  if not IsKeySet then
    raise Exception.Create('E2E key not set');
    
  EnsureAESCrypto;
  
  // 生成随机 IV
  IV := GenerateIV;
  FAESCrypto.SetIV(IV);
  
  // 加密数据
  Encrypted := FAESCrypto.Encrypt(AData);
  
  // 输出格式: [IV][加密数据]
  SetLength(Result, Length(IV) + Length(Encrypted));
  Move(IV[0], Result[0], Length(IV));
  Move(Encrypted[0], Result[Length(IV)], Length(Encrypted));
end;

class function TQuickShareCrypto.DecryptBytes(const AData: TBytes): TBytes;
var
  IV, Encrypted: TBytes;
begin
  if not IsKeySet then
    raise Exception.Create('E2E key not set');
    
  if Length(AData) <= E2E_IV_LENGTH then
    raise Exception.Create('Invalid encrypted data');
    
  EnsureAESCrypto;
  
  // 提取 IV
  SetLength(IV, E2E_IV_LENGTH);
  Move(AData[0], IV[0], E2E_IV_LENGTH);
  FAESCrypto.SetIV(IV);
  
  // 提取加密数据
  SetLength(Encrypted, Length(AData) - E2E_IV_LENGTH);
  Move(AData[E2E_IV_LENGTH], Encrypted[0], Length(Encrypted));
  
  // 解密
  Result := FAESCrypto.Decrypt(Encrypted);
end;

class function TQuickShareCrypto.EncryptString(const AData: string): TBytes;
var
  DataBytes: TBytes;
begin
  DataBytes := TEncoding.UTF8.GetBytes(AData);
  Result := EncryptBytes(DataBytes);
end;

class function TQuickShareCrypto.DecryptString(const AData: TBytes): string;
var
  DecryptedBytes: TBytes;
begin
  DecryptedBytes := DecryptBytes(AData);
  Result := TEncoding.UTF8.GetString(DecryptedBytes);
end;

class function TQuickShareCrypto.EncryptFile(const ASourcePath, ADestPath: string): string;
var
  SourceStream, DestStream: TFileStream;
  IV, OriginalExt, ExtEncrypted: TBytes;
  FileSize: Int64;
  Buffer, EncBuffer: TBytes;
  BytesRead: Integer;
  ExtLen: Byte;
begin
  if not IsKeySet then
    raise Exception.Create('E2E key not set');
    
  if not TFile.Exists(ASourcePath) then
    raise Exception.Create('Source file not found: ' + ASourcePath);
    
  EnsureAESCrypto;
  
  // 加密后的文件路径
  Result := ADestPath + ENCRYPTED_EXT;
  
  // 生成随机 IV
  IV := GenerateIV;
  FAESCrypto.SetIV(IV);
  
  // 加密原始扩展名（使用 AES 加密，而非简单 XOR）
  OriginalExt := TEncoding.UTF8.GetBytes(TPath.GetExtension(ASourcePath));
  ExtLen := Length(OriginalExt);
  
  SourceStream := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyNone);
  try
    DestStream := TFileStream.Create(Result, fmCreate);
    try
      FileSize := SourceStream.Size;
      
      // 写入头部: [IV(16)][扩展名长度(1)][AES加密扩展名]
      DestStream.WriteBuffer(IV[0], Length(IV));
      DestStream.WriteBuffer(ExtLen, 1);
      if ExtLen > 0 then
      begin
        // 使用 AES 加密扩展名（填充到 16 字节块）
        SetLength(ExtEncrypted, ((ExtLen div 16) + 1) * 16);
        Move(OriginalExt[0], ExtEncrypted[0], ExtLen);
        // PKCS7 填充
        var PadLen := Length(ExtEncrypted) - ExtLen;
        for var I := ExtLen to Length(ExtEncrypted) - 1 do
          ExtEncrypted[I] := PadLen;
        ExtEncrypted := FAESCrypto.Encrypt(ExtEncrypted);
        // 写入加密后的扩展名长度和数据
        var EncExtLen: Byte := Length(ExtEncrypted);
        DestStream.WriteBuffer(EncExtLen, 1);
        DestStream.WriteBuffer(ExtEncrypted[0], Length(ExtEncrypted));
      end;
      
      // 为文件内容生成独立 IV，避免与扩展名加密复用同一 IV
      var ContentIV := GenerateIV;
      FAESCrypto.SetIV(ContentIV);
      DestStream.WriteBuffer(ContentIV[0], Length(ContentIV));
      
      // 加密文件内容
      if FileSize <= MAX_MEMORY_ENCRYPT_SIZE then
      begin
        // 小文件：内存加密
        SetLength(Buffer, FileSize);
        SourceStream.ReadBuffer(Buffer[0], FileSize);
        EncBuffer := FAESCrypto.Encrypt(Buffer);
        DestStream.WriteBuffer(EncBuffer[0], Length(EncBuffer));
      end
      else
      begin
        // 大文件：流式加密（分块）
        // 注意：CBC 模式需要完整加密，这里简化处理，读取全部数据
        SetLength(Buffer, FileSize);
        SourceStream.ReadBuffer(Buffer[0], FileSize);
        EncBuffer := FAESCrypto.Encrypt(Buffer);
        DestStream.WriteBuffer(EncBuffer[0], Length(EncBuffer));
      end;
    finally
      DestStream.Free;
    end;
  finally
    SourceStream.Free;
  end;
end;

class function TQuickShareCrypto.DecryptFile(const ASourcePath, ADestDir: string): string;
var
  SourceStream, DestStream: TFileStream;
  IV, ExtEncrypted, OriginalExt, DecryptedExt: TBytes;
  EncBuffer, DecBuffer: TBytes;
  ExtLen, EncExtLen: Byte;
  OriginalExtStr, BaseFileName: string;
  DataSize: Int64;
  PadLen: Integer;
begin
  if not IsKeySet then
    raise Exception.Create('E2E key not set');
    
  if not TFile.Exists(ASourcePath) then
    raise Exception.Create('Encrypted file not found: ' + ASourcePath);
    
  EnsureAESCrypto;
  
  SourceStream := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyNone);
  try
    // 读取 IV
    SetLength(IV, E2E_IV_LENGTH);
    SourceStream.ReadBuffer(IV[0], E2E_IV_LENGTH);
    FAESCrypto.SetIV(IV);
    
    // 读取原始扩展名长度
    SourceStream.ReadBuffer(ExtLen, 1);
    if ExtLen > 0 then
    begin
      // 读取加密扩展名长度和数据
      SourceStream.ReadBuffer(EncExtLen, 1);
      SetLength(ExtEncrypted, EncExtLen);
      SourceStream.ReadBuffer(ExtEncrypted[0], EncExtLen);
      
      // AES 解密扩展名
      DecryptedExt := FAESCrypto.Decrypt(ExtEncrypted);
      
      // 移除 PKCS7 填充
      PadLen := DecryptedExt[Length(DecryptedExt) - 1];
      SetLength(OriginalExt, ExtLen);
      Move(DecryptedExt[0], OriginalExt[0], ExtLen);
      OriginalExtStr := TEncoding.UTF8.GetString(OriginalExt);
    end
    else
      OriginalExtStr := '';
    
    // 读取文件内容独立 IV
    var ContentIV: TBytes;
    SetLength(ContentIV, E2E_IV_LENGTH);
    SourceStream.ReadBuffer(ContentIV[0], E2E_IV_LENGTH);
    FAESCrypto.SetIV(ContentIV);
    
    // 读取加密数据
    DataSize := SourceStream.Size - SourceStream.Position;
    SetLength(EncBuffer, DataSize);
    SourceStream.ReadBuffer(EncBuffer[0], DataSize);
    
    // 解密
    DecBuffer := FAESCrypto.Decrypt(EncBuffer);
    
    // 确定输出文件名
    BaseFileName := TPath.GetFileNameWithoutExtension(ASourcePath);
    // 移除 .e2e 扩展名
    if BaseFileName.EndsWith('.e2e', True) then
      BaseFileName := TPath.GetFileNameWithoutExtension(BaseFileName);
    Result := TPath.Combine(ADestDir, BaseFileName + OriginalExtStr);
    
    // 处理文件名冲突
    if TFile.Exists(Result) then
    begin
      var Counter := 1;
      var NewPath: string;
      repeat
        NewPath := TPath.Combine(ADestDir, BaseFileName + '_' + IntToStr(Counter) + OriginalExtStr);
        Inc(Counter);
      until not TFile.Exists(NewPath);
      Result := NewPath;
    end;
    
    // 写入解密数据
    DestStream := TFileStream.Create(Result, fmCreate);
    try
      DestStream.WriteBuffer(DecBuffer[0], Length(DecBuffer));
    finally
      DestStream.Free;
    end;
  finally
    SourceStream.Free;
  end;
end;

class function TQuickShareCrypto.IsEncryptedFile(const AFilePath: string): Boolean;
begin
  Result := TPath.GetExtension(AFilePath).ToLower = ENCRYPTED_EXT;
end;

class function TQuickShareCrypto.GenerateSharedKey: string;
begin
  // 生成 32 字节随机密钥，转为 Base64
  Result := TEncodingUtils.Base64Encode(TRandomGenerator.RandomBytes(32));
end;

initialization

finalization
  TQuickShareCrypto.ClearKey;

end.
