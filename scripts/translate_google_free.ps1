# Batch translate INI files using Google Translate (free, no API key)
# This script translates zh-CN.ini to all target languages

param(
    [string]$SourceIni = "D:\_Progs\02Business\OmniSync\langs\zh-CN.ini",
    [string]$OutputDir = "D:\_Progs\02Business\OmniSync\langs"
)

$ErrorActionPreference = 'Continue'

# Target languages with their codes
$languages = @{
    'ja-JP' = @{ google = 'ja'; name = 'Japanese' }
    'ko-KR' = @{ google = 'ko'; name = 'Korean' }
    'zh-TW' = @{ google = 'zh-TW'; name = 'Traditional Chinese' }
    'en-US' = @{ google = 'en'; name = 'English' }
    'fr-FR' = @{ google = 'fr'; name = 'French' }
    'de-DE' = @{ google = 'de'; name = 'German' }
    'es-ES' = @{ google = 'es'; name = 'Spanish' }
    'it-IT' = @{ google = 'it'; name = 'Italian' }
    'pt-BR' = @{ google = 'pt'; name = 'Portuguese' }
    'ru-RU' = @{ google = 'ru'; name = 'Russian' }
    'ar-SA' = @{ google = 'ar'; name = 'Arabic' }
    'hi-IN' = @{ google = 'hi'; name = 'Hindi' }
    'th-TH' = @{ google = 'th'; name = 'Thai' }
    'vi-VN' = @{ google = 'vi'; name = 'Vietnamese' }
    'id-ID' = @{ google = 'id'; name = 'Indonesian' }
    'nl-NL' = @{ google = 'nl'; name = 'Dutch' }
    'pl-PL' = @{ google = 'pl'; name = 'Polish' }
    'sv-SE' = @{ google = 'sv'; name = 'Swedish' }
    'tr-TR' = @{ google = 'tr'; name = 'Turkish' }
}

function Translate-GoogleFree {
    param([string]$text, [string]$from, [string]$to)
    
    if ([string]::IsNullOrWhiteSpace($text)) { return $text }
    if ($text.Length -lt 2) { return $text }
    
    # Protect placeholders
    $placeholders = @{}
    $i = 0
    $protected = $text
    
    # Protect %s, %d, %.1f, %%, {name}, etc.
    $pattern = '%{1,2}|%\d*(?:\.\d+)?[sdif]|\{[^}]+\}|\\n|\\r'
    $protected = [regex]::Replace($protected, $pattern, {
        param($m)
        $key = "[[PH$i]]"
        $placeholders[$key] = $m.Value
        $i++
        return $key
    })
    
    try {
        $encoded = [System.Web.HttpUtility]::UrlEncode($protected)
        $url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=$from&tl=$to&dt=t&q=$encoded"
        
        $response = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 10
        
        # Parse response - it's a nested array
        $result = ""
        if ($response -and $response[0]) {
            foreach ($part in $response[0]) {
                if ($part -and $part[0]) {
                    $result += $part[0]
                }
            }
        }
        
        # Restore placeholders
        foreach ($key in $placeholders.Keys) {
            $result = $result.Replace($key, $placeholders[$key])
        }
        
        return $result
    }
    catch {
        Write-Warning "  Translation failed: $($_.Exception.Message)"
        return $text
    }
}

function Convert-IniFile {
    param([string]$iniPath, [string]$targetLang, [string]$targetCode, [string]$langName)
    
    $lines = Get-Content $iniPath -Encoding UTF8
    $result = [System.Collections.ArrayList]@()
    $date = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    
    # Header
    [void]$result.Add("; OmniSync $langName Language File")
    [void]$result.Add("; Language: $langName")
    [void]$result.Add("; Encoding: UTF-8")
    [void]$result.Add("; Generated: $date (Machine Translated)")
    [void]$result.Add("")
    
    $kvLines = @($lines | Where-Object { $_ -match '^[^;=]+=.+$' })
    $total = $kvLines.Count
    $current = 0
    
    foreach ($line in $lines) {
        # Skip original header
        if ($line -match '^;\s*(OmniSync|Language:|Encoding:|Generated:|NOTE:)') { continue }
        
        # Keep comments, sections, empty lines
        if ($line -match '^\s*;' -or $line -match '^\s*\[' -or [string]::IsNullOrWhiteSpace($line)) {
            [void]$result.Add($line)
            continue
        }
        
        # Translate key=value
        if ($line -match '^([^=]+)=(.*)$') {
            $key = $Matches[1]
            $value = $Matches[2]
            $current++
            
            if ($current % 50 -eq 0) {
                Write-Host "    Progress: $current / $total" -ForegroundColor Gray
            }
            
            $translated = Translate-GoogleFree -text $value -from 'zh-CN' -to $targetLang
            [void]$result.Add("$key=$translated")
            
            # Rate limit to avoid blocking
            Start-Sleep -Milliseconds 50
        }
        else {
            [void]$result.Add($line)
        }
    }
    
    return $result
}

# Main
Add-Type -AssemblyName System.Web

Write-Host "=== OmniSync Multi-Language Translation ===" -ForegroundColor Cyan
Write-Host "Source: $SourceIni (zh-CN)"
Write-Host "Output: $OutputDir"
Write-Host "Languages: $($languages.Count)"
Write-Host ""

foreach ($langCode in $languages.Keys) {
    $lang = $languages[$langCode]
    $outFile = Join-Path $OutputDir "$langCode.ini"
    
    Write-Host "[$langCode] Translating to $($lang.name)..." -ForegroundColor Yellow
    
    $translated = Convert-IniFile -iniPath $SourceIni -targetLang $lang.google -targetCode $langCode -langName $lang.name
    
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllLines($outFile, $translated.ToArray(), $utf8NoBom)
    
    Write-Host "  -> Saved: $outFile ($($translated.Count) lines)" -ForegroundColor Green
}

Write-Host ""
Write-Host "All translations complete!" -ForegroundColor Cyan
Write-Host "Run import_i18n_to_db.ps1 to import to database." -ForegroundColor White
