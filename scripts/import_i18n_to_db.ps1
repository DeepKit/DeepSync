# Import i18n translations from INI files to SQLite database
# This script reads all language INI files and imports them into the I18nTexts table

param(
    [string]$DbPath = "D:\_Progs\02Business\DeepSync\data\DeepSyncConfig.db",
    [string]$LangsDir = "D:\_Progs\02Business\DeepSync\langs",
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Import-IniFile {
    param(
        [string]$IniPath,
        [string]$LangCode
    )
    
    $entries = @()
    $currentSection = ""
    
    Get-Content $IniPath -Encoding UTF8 | ForEach-Object {
        $line = $_.Trim()
        
        # Skip comments and empty lines
        if ($line -match '^\s*;' -or $line -eq '') { return }
        
        # Section header
        if ($line -match '^\[(.+)\]$') {
            $currentSection = $Matches[1]
            return
        }
        
        # Key=Value
        if ($line -match '^([^=]+)=(.*)$') {
            $key = $Matches[1].Trim()
            $value = $Matches[2]
            
            if ($currentSection -ne '' -and $value -ne '') {
                $sourceText = "$currentSection.$key"
                $entries += @{
                    SourceText = $sourceText
                    LangCode = $LangCode
                    TranslatedText = $value
                }
            }
        }
    }
    
    return $entries
}

function Export-ToSql {
    param(
        [array]$Entries,
        [string]$OutputPath
    )
    
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("-- I18n translations import script")
    [void]$sb.AppendLine("-- Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("BEGIN TRANSACTION;")
    [void]$sb.AppendLine("")
    
    $nowStr = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'
    
    foreach ($entry in $Entries) {
        $src = $entry.SourceText -replace "'", "''"
        $lang = $entry.LangCode -replace "'", "''"
        $trans = $entry.TranslatedText -replace "'", "''"
        
        [void]$sb.AppendLine("INSERT OR REPLACE INTO I18nTexts (SourceText, LangCode, TranslatedText, LastUsedAt) VALUES ('$src', '$lang', '$trans', '$nowStr');")
    }
    
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("COMMIT;")
    
    [System.IO.File]::WriteAllText($OutputPath, $sb.ToString(), [System.Text.Encoding]::UTF8)
}

# Main execution
Write-Host "=== I18n Database Import Tool ===" -ForegroundColor Cyan
Write-Host "Database: $DbPath"
Write-Host "Languages directory: $LangsDir"
Write-Host ""

# Check if database exists
if (-not (Test-Path $DbPath)) {
    Write-Error "Database not found: $DbPath"
    exit 1
}

# Check if langs directory exists
if (-not (Test-Path $LangsDir)) {
    Write-Error "Languages directory not found: $LangsDir"
    exit 1
}

# Get all INI files
$iniFiles = Get-ChildItem -Path $LangsDir -Filter "*.ini"
Write-Host "Found $($iniFiles.Count) language files" -ForegroundColor Green

# Collect all entries
$allEntries = @()

foreach ($iniFile in $iniFiles) {
    $langCode = [System.IO.Path]::GetFileNameWithoutExtension($iniFile.Name)
    Write-Host "  Processing: $langCode..." -NoNewline
    
    $entries = Import-IniFile -IniPath $iniFile.FullName -LangCode $langCode
    $allEntries += $entries
    
    Write-Host " $($entries.Count) entries" -ForegroundColor Gray
}

Write-Host ""
Write-Host "Total entries to import: $($allEntries.Count)" -ForegroundColor Yellow

# Generate SQL file
$sqlPath = Join-Path $LangsDir "import_i18n.sql"
Export-ToSql -Entries $allEntries -OutputPath $sqlPath
Write-Host "SQL script generated: $sqlPath" -ForegroundColor Green

# Try to execute with sqlite3
$sqlite3 = "sqlite3"
try {
    $null = & $sqlite3 --version 2>&1
    Write-Host ""
    Write-Host "Executing SQL import..." -ForegroundColor Cyan
    & $sqlite3 $DbPath ".read `"$sqlPath`""
    Write-Host "Import completed successfully!" -ForegroundColor Green
} catch {
    Write-Host ""
    Write-Host "sqlite3 not found in PATH. Please run manually:" -ForegroundColor Yellow
    Write-Host "  sqlite3 `"$DbPath`" `".read $sqlPath`"" -ForegroundColor White
}

Write-Host ""
Write-Host "Done!" -ForegroundColor Cyan
