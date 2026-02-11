# Translate INI files using LibreTranslate (free, no API key required)
# Usage: .\translate_with_libre.ps1

param(
    [string]$SourceIni = "D:\_Progs\02Business\OmniSync\langs\zh-CN.ini",
    [string]$SourceLang = "zh",
    [string[]]$Targets = @('ar','de','es','fr','hi','id','it','ja','ko','nl','pl','pt','ru','sv','th','tr','vi'),
    [string]$LibreUrl = "https://libretranslate.com/translate"
)

$ErrorActionPreference = 'Continue'

# Language code mapping (INI code -> LibreTranslate code)
$langMap = @{
    'ar-SA' = 'ar'; 'de-DE' = 'de'; 'es-ES' = 'es'; 'fr-FR' = 'fr';
    'hi-IN' = 'hi'; 'id-ID' = 'id'; 'it-IT' = 'it'; 'ja-JP' = 'ja';
    'ko-KR' = 'ko'; 'nl-NL' = 'nl'; 'pl-PL' = 'pl'; 'pt-BR' = 'pt';
    'ru-RU' = 'ru'; 'sv-SE' = 'sv'; 'th-TH' = 'th'; 'tr-TR' = 'tr';
    'vi-VN' = 'vi'; 'zh-TW' = 'zt'
}

$reverseLangMap = @{}
foreach ($k in $langMap.Keys) { $reverseLangMap[$langMap[$k]] = $k }

function Translate-Text {
    param([string]$text, [string]$sourceLang, [string]$targetLang)
    
    if ([string]::IsNullOrWhiteSpace($text)) { return $text }
    
    # Skip if contains only placeholders or special chars
    if ($text -match '^[\s%\d\.\{\}sdif]+$') { return $text }
    
    try {
        $body = @{
            q = $text
            source = $sourceLang
            target = $targetLang
            format = "text"
        }
        
        $response = Invoke-RestMethod -Uri $LibreUrl -Method Post -Body $body -TimeoutSec 30
        return $response.translatedText
    }
    catch {
        Write-Warning "Translation failed for: $text -> $($_.Exception.Message)"
        return $text
    }
}

function Convert-IniFile {
    param([string]$iniPath, [string]$sourceLang, [string]$targetLang, [string]$targetCode)
    
    $lines = Get-Content $iniPath -Encoding UTF8
    $result = @()
    $date = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    
    # Header
    $result += "; OmniSync $targetCode Language File (Machine Translated)"
    $result += "; Source: $sourceLang -> $targetLang"
    $result += "; Generated: $date"
    $result += "; NOTE: Machine-translated, may need review"
    $result += ""
    
    $totalLines = ($lines | Where-Object { $_ -match '=' -and $_ -notmatch '^\s*;' }).Count
    $current = 0
    
    foreach ($line in $lines) {
        # Skip original header comments
        if ($line -match '^;\s*(OmniSync|Language:|Encoding:|Generated:|NOTE:)') { continue }
        
        # Keep section headers and comments
        if ($line -match '^\s*;' -or $line -match '^\s*\[' -or $line -eq '') {
            $result += $line
            continue
        }
        
        # Translate key=value lines
        if ($line -match '^([^=]+)=(.*)$') {
            $key = $Matches[1]
            $value = $Matches[2]
            
            $current++
            Write-Progress -Activity "Translating to $targetCode" -Status "$current / $totalLines" -PercentComplete (($current / $totalLines) * 100)
            
            # Translate the value
            $translated = Translate-Text -text $value -sourceLang $sourceLang -targetLang $targetLang
            $result += "$key=$translated"
            
            # Rate limiting
            Start-Sleep -Milliseconds 100
        }
        else {
            $result += $line
        }
    }
    
    Write-Progress -Activity "Translating to $targetCode" -Completed
    return $result
}

# Main
Write-Host "=== OmniSync Translation Tool ===" -ForegroundColor Cyan
Write-Host "Source: $SourceIni"
Write-Host "Targets: $($Targets -join ', ')"
Write-Host ""

$langsDir = Split-Path $SourceIni -Parent

foreach ($target in $Targets) {
    $targetCode = $reverseLangMap[$target]
    if (-not $targetCode) { $targetCode = "$target-XX" }
    
    $outFile = Join-Path $langsDir "$targetCode.ini"
    
    Write-Host "Translating to $targetCode ($target)..." -ForegroundColor Yellow
    
    $translated = Convert-IniFile -iniPath $SourceIni -sourceLang $SourceLang -targetLang $target -targetCode $targetCode
    
    [System.IO.File]::WriteAllLines($outFile, $translated, [System.Text.UTF8Encoding]::new($false))
    
    Write-Host "  -> $outFile" -ForegroundColor Green
}

Write-Host ""
Write-Host "Translation complete!" -ForegroundColor Cyan
