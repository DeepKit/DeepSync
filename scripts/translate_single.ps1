# Translate one language at a time
param(
    [string]$SourceIni = "D:\_Progs\02Business\OmniSync\langs\zh-CN.ini",
    [string]$OutputDir = "D:\_Progs\02Business\OmniSync\langs",
    [string]$TargetLang = "ko-KR"
)

Add-Type -AssemblyName System.Web
$ErrorActionPreference = 'Continue'

$langMap = @{
    'ja-JP'='ja'; 'ko-KR'='ko'; 'zh-TW'='zh-TW'; 'fr-FR'='fr'; 'de-DE'='de';
    'es-ES'='es'; 'it-IT'='it'; 'pt-BR'='pt'; 'ru-RU'='ru'; 'ar-SA'='ar';
    'hi-IN'='hi'; 'th-TH'='th'; 'vi-VN'='vi'; 'id-ID'='id'; 'nl-NL'='nl';
    'pl-PL'='pl'; 'sv-SE'='sv'; 'tr-TR'='tr'
}

$langNames = @{
    'ja-JP'='Japanese'; 'ko-KR'='Korean'; 'zh-TW'='Traditional Chinese';
    'fr-FR'='French'; 'de-DE'='German'; 'es-ES'='Spanish'; 'it-IT'='Italian';
    'pt-BR'='Portuguese'; 'ru-RU'='Russian'; 'ar-SA'='Arabic'; 'hi-IN'='Hindi';
    'th-TH'='Thai'; 'vi-VN'='Vietnamese'; 'id-ID'='Indonesian'; 'nl-NL'='Dutch';
    'pl-PL'='Polish'; 'sv-SE'='Swedish'; 'tr-TR'='Turkish'
}

function Translate-Single {
    param([string]$text, [string]$to)
    if ([string]::IsNullOrWhiteSpace($text) -or $text.Length -lt 2) { return $text }
    
    $protected = $text
    $placeholders = @{}
    $i = 0
    $protected = [regex]::Replace($protected, '%{1,2}|%\d*(?:\.\d+)?[sdif]|\{[^}]+\}|\\n|\\r', {
        param($m); $key = "[[P$($script:i)]]"; $script:placeholders[$key] = $m.Value; $script:i++; $key
    })
    
    try {
        $encoded = [System.Web.HttpUtility]::UrlEncode($protected)
        $url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=zh-CN&tl=$to&dt=t&q=$encoded"
        $resp = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 15
        $result = ""
        if ($resp -and $resp[0]) { foreach ($p in $resp[0]) { if ($p -and $p[0]) { $result += $p[0] } } }
        foreach ($k in $placeholders.Keys) { $result = $result.Replace($k, $placeholders[$k]) }
        return $result
    } catch { return $text }
}

$lines = Get-Content $SourceIni -Encoding UTF8
$gLang = $langMap[$TargetLang]
$langName = $langNames[$TargetLang]
$outFile = Join-Path $OutputDir "$TargetLang.ini"

Write-Host "Translating to $TargetLang ($langName)..."

$output = @()
$output += "; OmniSync $langName Language File"
$output += "; Language: $langName"
$output += "; Encoding: UTF-8"
$output += "; Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') (MT)"
$output += ""

$count = 0
foreach ($line in $lines) {
    if ($line -match '^;\s*(OmniSync|Language:|Encoding:|Generated:|NOTE:)') { continue }
    if ($line -match '^\s*;' -or $line -match '^\s*\[' -or [string]::IsNullOrWhiteSpace($line)) {
        $output += $line; continue
    }
    if ($line -match '^([^=]+)=(.*)$') {
        $key = $Matches[1]; $value = $Matches[2]
        $translated = Translate-Single -text $value -to $gLang
        $output += "$key=$translated"
        $count++
        if ($count % 100 -eq 0) { Write-Host "  $count entries..." }
        Start-Sleep -Milliseconds 20
    } else { $output += $line }
}

[System.IO.File]::WriteAllLines($outFile, $output, [System.Text.UTF8Encoding]::new($false))
Write-Host "Done: $outFile ($count entries)"
