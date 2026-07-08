unit uOAuthPKCE;

interface

uses
  System.SysUtils, System.NetEncoding, System.Hash, System.Classes,
  DeepBase.Crypto.Random;

function GenerateCodeVerifier(ALength: Integer = 64): string;
function CodeChallengeFromVerifier(const AVerifier: string): string;
function Base64UrlEncode(const Bytes: TBytes): string;

implementation

const
  PKCE_CHARS: array[0..65] of Char =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

function GenerateCodeVerifier(ALength: Integer): string;
var
  RandomBytes: TBytes;
  I: Integer;
  ByteVal: Byte;
begin
  if (ALength < 43) or (ALength > 128) then
    ALength := 64;
    
  SetLength(Result, ALength);
  RandomBytes := TRandomGenerator.RandomBytes(ALength);

  if Length(RandomBytes) <> ALength then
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
