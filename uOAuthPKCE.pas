unit uOAuthPKCE;

interface

uses
  System.SysUtils, System.NetEncoding, System.Hash, System.Classes;

function GenerateCodeVerifier(ALength: Integer = 64): string;
function CodeChallengeFromVerifier(const AVerifier: string): string;
function Base64UrlEncode(const Bytes: TBytes): string;

implementation

uses System.Math;

function RandomURLChar: Char;
const
  CHARS: PAnsiChar = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
begin
  Result := Char(CHARS[Random(Length(string(CHARS)))]);
end;

function GenerateCodeVerifier(ALength: Integer): string;
var
  I: Integer;
begin
  if (ALength < 43) or (ALength > 128) then
    ALength := 64;
  SetLength(Result, ALength);
  Randomize;
  for I := 1 to ALength do
    Result[I] := RandomURLChar;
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
