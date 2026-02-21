unit uOAuthPKCE;

interface

uses
  System.SysUtils, System.NetEncoding, System.Hash, System.Classes;

function GenerateCodeVerifier(ALength: Integer = 64): string;
function CodeChallengeFromVerifier(const AVerifier: string): string;
function Base64UrlEncode(const Bytes: TBytes): string;

implementation

const
  ADVAPI32 = 'advapi32.dll';
  PROV_RSA_FULL = 1;
  CRYPT_VERIFYCONTEXT = $F0000000;
  
  PKCE_CHARS: array[0..65] of Char = 
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

function CryptAcquireContextA(var phProv: THandle; pszContainer: PAnsiChar;
  pszProvider: PAnsiChar; dwProvType: Cardinal; dwFlags: Cardinal): LongBool; stdcall;
  external ADVAPI32 name 'CryptAcquireContextA';
function CryptGenRandom(hProv: THandle; dwLen: Cardinal; pbBuffer: PByte): LongBool; stdcall;
  external ADVAPI32 name 'CryptGenRandom';
function CryptReleaseContext(hProv: THandle; dwFlags: Cardinal): LongBool; stdcall;
  external ADVAPI32 name 'CryptReleaseContext';

function CryptoRandomBytes(var Buffer; Count: Integer): Boolean;
var
  HProv: THandle;
begin
  Result := False;
  HProv := 0;
  
  if CryptAcquireContextA(HProv, nil, nil, PROV_RSA_FULL, CRYPT_VERIFYCONTEXT) then
  try
    Result := CryptGenRandom(HProv, Count, @Buffer);
  finally
    CryptReleaseContext(HProv, 0);
  end;
end;

function GenerateCodeVerifier(ALength: Integer): string;
var
  RandomBytes: TBytes;
  I: Integer;
  ByteVal: Byte;
begin
  if (ALength < 43) or (ALength > 128) then
    ALength := 64;
    
  SetLength(Result, ALength);
  SetLength(RandomBytes, ALength);
  
  if not CryptoRandomBytes(RandomBytes[0], ALength) then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  
  for I := 0 to ALength - 1 do
  begin
    ByteVal := RandomBytes[I] mod 66;
    Result[I + 1] := PKCE_CHARS[ByteVal];
  end;
end;

function Base64UrlEncode(const Bytes: TBytes): string;
begin
  Result := TNetEncoding.Base64.EncodeBytesToString(Bytes);
  Result := Result.Replace('+', '-').Replace('/', '_').Replace('=', '');
end;

function CodeChallengeFromVerifier(const AVerifier: string): string;
var
  HashBytes: TBytes;
begin
  HashBytes := THashSHA2.GetHashBytes(AVerifier, THashSHA2.TSHA2Version.SHA256);
  Result := Base64UrlEncode(HashBytes);
end;

end.
