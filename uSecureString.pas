unit uSecureString;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

uses
  Winapi.Windows, System.SysUtils;

type
  /// <summary>安全字符串类 - 内存中加密存储敏感数据</summary>
  /// <remarks>
  /// 使用 Windows DPAPI (CryptProtectMemory/CryptUnprotectMemory) 保护内存数据。
  /// 析构时自动清零内存，防止内存转储攻击。
  /// </remarks>
  TSecureString = class
  private
    FEncryptedData: TBytes;
    FDataLength: Integer;
    FIsProtected: Boolean;
    
    procedure ProtectData;
    procedure UnprotectData;
    procedure ClearData;
    function GetPaddedLength(ALength: Integer): Integer;
  public
    constructor Create; overload;
    constructor Create(const AValue: string); overload;
    destructor Destroy; override;
    
    /// <summary>设置值（加密存储）</summary>
    procedure SetValue(const AValue: string);
    
    /// <summary>获取值（临时解密）</summary>
    function GetValue: string;
    
    /// <summary>清除数据</summary>
    procedure Clear;
    
    /// <summary>检查是否为空</summary>
    function IsEmpty: Boolean;
    
    /// <summary>获取原始数据长度</summary>
    property Length: Integer read FDataLength;
  end;

  /// <summary>安全字符串记录类型 - 值类型封装</summary>
  /// <remarks>
  /// 轻量级值类型封装，适用于函数参数和局部变量。
  /// 使用后应显式调用 Clear 清除数据。
  /// </remarks>
  TSecureStringValue = record
  private
    FData: TBytes;
    FLength: Integer;
  public
    /// <summary>从字符串创建</summary>
    class function Create(const AValue: string): TSecureStringValue; static;
    
    /// <summary>设置值</summary>
    procedure SetValue(const AValue: string);
    
    /// <summary>获取值</summary>
    function GetValue: string;
    
    /// <summary>清除数据（填零）</summary>
    procedure Clear;
    
    /// <summary>是否为空</summary>
    function IsEmpty: Boolean;
    
    /// <summary>隐式转换为字符串</summary>
    class operator Implicit(const ASecure: TSecureStringValue): string;
    
    /// <summary>隐式从字符串转换</summary>
    class operator Implicit(const AValue: string): TSecureStringValue;
  end;

/// <summary>安全清零内存</summary>
procedure SecureZeroMemory(var Buffer; Size: NativeUInt);

/// <summary>安全清零字符串</summary>
procedure SecureZeroString(var S: string);

/// <summary>安全清零字节数组</summary>
procedure SecureZeroBytes(var Bytes: TBytes);

implementation

// Windows DPAPI 函数
const
  CRYPTPROTECTMEMORY_SAME_PROCESS = $00;
  CRYPTPROTECTMEMORY_BLOCK_SIZE = 16;  // DPAPI 要求 16 字节对齐

function CryptProtectMemory(pDataIn: Pointer; cbDataIn: DWORD; dwFlags: DWORD): BOOL; stdcall; external 'crypt32.dll';
function CryptUnprotectMemory(pDataIn: Pointer; cbDataIn: DWORD; dwFlags: DWORD): BOOL; stdcall; external 'crypt32.dll';

{ Helper procedures }

procedure SecureZeroMemory(var Buffer; Size: NativeUInt);
var
  P: PByte;
  I: NativeUInt;
begin
  // 使用 volatile 写入确保编译器不会优化掉
  P := @Buffer;
  for I := 0 to Size - 1 do
  begin
    P^ := 0;
    Inc(P);
  end;
  // 内存屏障 - 确保写入完成
  MemoryBarrier;
end;

procedure SecureZeroString(var S: string);
var
  P: PChar;
  Len: Integer;
begin
  if S <> '' then
  begin
    Len := System.Length(S);
    P := Pointer(S);
    if P <> nil then
      SecureZeroMemory(P^, Len * SizeOf(Char));
    S := '';
  end;
end;

procedure SecureZeroBytes(var Bytes: TBytes);
begin
  if System.Length(Bytes) > 0 then
  begin
    SecureZeroMemory(Bytes[0], System.Length(Bytes));
    SetLength(Bytes, 0);
  end;
end;

{ TSecureString }

constructor TSecureString.Create;
begin
  inherited Create;
  FDataLength := 0;
  FIsProtected := False;
end;

constructor TSecureString.Create(const AValue: string);
begin
  Create;
  SetValue(AValue);
end;

destructor TSecureString.Destroy;
begin
  ClearData;
  inherited;
end;

function TSecureString.GetPaddedLength(ALength: Integer): Integer;
begin
  // DPAPI 要求数据长度为 CRYPTPROTECTMEMORY_BLOCK_SIZE 的倍数
  if ALength = 0 then
    Result := 0
  else
    Result := ((ALength + CRYPTPROTECTMEMORY_BLOCK_SIZE - 1) div CRYPTPROTECTMEMORY_BLOCK_SIZE) 
              * CRYPTPROTECTMEMORY_BLOCK_SIZE;
end;

procedure TSecureString.ProtectData;
begin
  if (System.Length(FEncryptedData) > 0) and not FIsProtected then
  begin
    if CryptProtectMemory(@FEncryptedData[0], System.Length(FEncryptedData), CRYPTPROTECTMEMORY_SAME_PROCESS) then
      FIsProtected := True;
  end;
end;

procedure TSecureString.UnprotectData;
begin
  if (System.Length(FEncryptedData) > 0) and FIsProtected then
  begin
    if CryptUnprotectMemory(@FEncryptedData[0], System.Length(FEncryptedData), CRYPTPROTECTMEMORY_SAME_PROCESS) then
      FIsProtected := False;
  end;
end;

procedure TSecureString.ClearData;
begin
  if System.Length(FEncryptedData) > 0 then
  begin
    // 先解密再清零，确保内存被正确清除
    if FIsProtected then
      UnprotectData;
    SecureZeroBytes(FEncryptedData);
  end;
  FDataLength := 0;
  FIsProtected := False;
end;

procedure TSecureString.SetValue(const AValue: string);
var
  DataBytes: TBytes;
  PaddedLen: Integer;
begin
  // 清除旧数据
  ClearData;
  
  if AValue = '' then
    Exit;
  
  // 转换为 UTF-8 字节
  DataBytes := TEncoding.UTF8.GetBytes(AValue);
  try
    FDataLength := System.Length(DataBytes);
    PaddedLen := GetPaddedLength(FDataLength);
    
    // 分配对齐的缓冲区
    SetLength(FEncryptedData, PaddedLen);
    FillChar(FEncryptedData[0], PaddedLen, 0);
    
    // 复制数据
    Move(DataBytes[0], FEncryptedData[0], FDataLength);
    
    // 加密保护
    ProtectData;
  finally
    // 清除临时数据
    SecureZeroBytes(DataBytes);
  end;
end;

function TSecureString.GetValue: string;
var
  DataBytes: TBytes;
begin
  Result := '';
  
  if (FDataLength = 0) or (System.Length(FEncryptedData) = 0) then
    Exit;
  
  // 临时解密
  UnprotectData;
  try
    // 复制有效数据
    SetLength(DataBytes, FDataLength);
    Move(FEncryptedData[0], DataBytes[0], FDataLength);
    
    // 转换为字符串
    Result := TEncoding.UTF8.GetString(DataBytes);
  finally
    // 清除临时数据
    SecureZeroBytes(DataBytes);
    // 重新加密
    ProtectData;
  end;
end;

procedure TSecureString.Clear;
begin
  ClearData;
end;

function TSecureString.IsEmpty: Boolean;
begin
  Result := FDataLength = 0;
end;

{ TSecureStringValue }

class function TSecureStringValue.Create(const AValue: string): TSecureStringValue;
begin
  Result.SetValue(AValue);
end;

procedure TSecureStringValue.SetValue(const AValue: string);
begin
  Clear;
  
  if AValue = '' then
    Exit;
  
  // 使用 XOR 简单混淆（值类型不适合使用 DPAPI，因为可能被复制）
  FData := TEncoding.UTF8.GetBytes(AValue);
  FLength := System.Length(FData);
  
  // 简单 XOR 混淆（防止明文直接出现在内存中）
  if FLength > 0 then
  begin
    var Key: Byte := $A5;
    for var I := 0 to FLength - 1 do
    begin
      FData[I] := FData[I] xor Key;
      Key := (Key + 37) mod 256;
    end;
  end;
end;

function TSecureStringValue.GetValue: string;
var
  TempData: TBytes;
begin
  Result := '';
  
  if FLength = 0 then
    Exit;
  
  // 复制并解混淆
  SetLength(TempData, FLength);
  Move(FData[0], TempData[0], FLength);
  
  var Key: Byte := $A5;
  for var I := 0 to FLength - 1 do
  begin
    TempData[I] := TempData[I] xor Key;
    Key := (Key + 37) mod 256;
  end;
  
  Result := TEncoding.UTF8.GetString(TempData);
  SecureZeroBytes(TempData);
end;

procedure TSecureStringValue.Clear;
begin
  if System.Length(FData) > 0 then
    SecureZeroBytes(FData);
  FLength := 0;
end;

function TSecureStringValue.IsEmpty: Boolean;
begin
  Result := FLength = 0;
end;

class operator TSecureStringValue.Implicit(const ASecure: TSecureStringValue): string;
begin
  Result := ASecure.GetValue;
end;

class operator TSecureStringValue.Implicit(const AValue: string): TSecureStringValue;
begin
  Result.SetValue(AValue);
end;

end.
