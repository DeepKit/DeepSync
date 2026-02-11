# Fast batch translate using Google Translate
# Translates multiple texts at once for efficiency

param(
    [string]$SourceIni = "D:\_Progs\02Business\OmniSync\langs\zh-CN.ini",
    [string]$OutputDir = "D:\_Progs\02Business\OmniSync\langs",
    [string[]]$TargetLangs = @('ja-JP','ko-KR','zh-TW','fr-FR','de-DE','es-ES','it-IT','pt-BR','ru-RU','ar-SA','hi-IN','th-TH','vi-VN','id-ID','nl-NL','pl-PL','sv-SE','tr-TR')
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

function Translate-Batch {
    param([string[]]$texts, [string]$to)
    
    $results = @()
    foreach ($text in $texts) {
        if ([string]::IsNullOrWhiteSpace($text) -or $text.Length -lt 2) {
            $results += $text
            continue
        }
        
        # Protect placeholders
        $protected = $text
        $placeholders = @{}
        $i = 0
        $protected = [regex]::Replace($protected, '%{1,2}|%\d*(?:\.\d+)?[sdif]|\{[^}]+\}|\\n|\\r', {
            param($m); $key = "[[P$i]]"; $placeholders[$key] = $m.Value; $script:i++; $key
        })
        
        try {
            $encoded = [System.Web.HttpUtility]::UrlEncode($protected)
            $url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=zh-CN&tl=$to&dt=t&q=$encoded"
            $resp = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 15
            
            $result = ""
            if ($resp -and $resp[0]) {
                foreach ($p in $resp[0]) { if ($p -and $p[0]) { $result += $p[0] } }
            }
            
            foreach ($k in $placeholders.Keys) { $result = $result.Replace($k, $placeholders[$k]) }
            $results += $result
        }
        catch {
            $results += $text
        }
        Start-Sleep -Milliseconds 30
    }
    return $results
}

# Parse INI
$lines = Get-Content $SourceIni -Encoding UTF8
$entries = @()
$structure = @()

foreach ($line in $lines) {
    if ($line -match '^;\s*(OmniSync|Language:|Encoding:|Generated:|NOTE:)') { continue }
    if ($line -match '^\s*;' -or $line -match '^\s*\[' -or [string]::IsNullOrWhiteSpace($line)) {
        $structure += @{ type='raw'; value=$line }
    }
    elseif ($line -match '^([^=]+)=(.*)$') {
        $structure += @{ type='kv'; key=$Matches[1]; index=$entries.Count }
        $entries += $Matches[2]
    }
    else { $structure += @{ type='raw'; value=$line } }
}

Write-Host "=== Fast Batch Translation ===" -ForegroundColor Cyan
Write-Host "Source entries: $($entries.Count)"
Write-Host "Target languages: $($TargetLangs.Count)"
Write-Host ""

foreach ($langCode in $TargetLangs) {
    $gLang = $langMap[$langCode]
    $langName = $langNames[$langCode]
    $outFile = Join-Path $OutputDir "$langCode.ini"
    
    Write-Host "[$langCode] $langName..." -NoNewline
    
    # Translate all entries
    $translated = Translate-Batch -texts $entries -to $gLang
    
    # Build output
    $output = @()
    $output += "; OmniSync $langName Language File"
    $output += "; Language: $langName"
    $output += "; Encoding: UTF-8"
    $output += "; Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') (MT)"
    $output += ""
    
    foreach ($item in $structure) {
        if ($item.type -eq 'raw') { $output += $item.value }
        else { $output += "$($item.key)=$($translated[$item.index])" }
    }
    
    [System.IO.File]::WriteAllLines($outFile, $output, [System.Text.UTF8Encoding]::new($false))
    Write-Host " Done ($($translated.Count) entries)" -ForegroundColor Green
}

Write-Host "`nAll translations complete!" -ForegroundColor Cyan
