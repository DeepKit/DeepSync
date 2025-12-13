<#
.SYNOPSIS
  OmniSync i18n audit helper.

.DESCRIPTION
  - Extracts i18n keys referenced via T('Section.Key') / TFmt('Section.Key', ...)
    from Pascal sources.
  - Parses langs/zh-CN.ini and langs/en-US.ini and reports:
    * missing keys per language
    * keys present in lang files but not referenced (sample)
  - Optionally lists files containing Chinese characters to help find hardcoded strings.

.PARAMETER RepoRoot
  Repo root path. Defaults to parent of this script's directory.

.PARAMETER IncludeTests
  Include tests/ in the scan.

.PARAMETER FindChinese
  Additionally list source files containing Chinese characters (outside langs/ and dist/).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\i18n_audit.ps1

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\i18n_audit.ps1 -IncludeTests -FindChinese
#>

param(
  [string]$RepoRoot,
  [switch]$IncludeTests,
  [switch]$FindChinese
)

if (-not $RepoRoot -or $RepoRoot.Trim() -eq '') {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
} else {
  $RepoRoot = (Resolve-Path $RepoRoot).Path
}

function Parse-IniKeys([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) {
    throw "Language file not found: $Path"
  }

  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  $section = ''

  foreach ($line in Get-Content -LiteralPath $Path -Encoding UTF8) {
    $trim = $line.Trim()
    if ($trim.Length -eq 0) { continue }
    if ($trim.StartsWith(';') -or $trim.StartsWith('#')) { continue }

    if ($trim.StartsWith('[') -and $trim.EndsWith(']')) {
      $section = $trim.Substring(1, $trim.Length - 2).Trim()
      continue
    }

    $idx = $trim.IndexOf('=')
    if ($idx -lt 1) { continue }

    $key = $trim.Substring(0, $idx).Trim()
    if ($section -and $key) {
      [void]$set.Add("$section.$key")
    }
  }

  return $set
}

function Get-SourceFiles([string]$Root, [string[]]$Extensions) {
  $include = $Extensions | ForEach-Object { "*$_" }
  $files = Get-ChildItem -Path $Root -Recurse -File -Include $include

  $files = $files | Where-Object {
    $p = $_.FullName
    if ($p -match '\\langs\\') { return $false }
    if ($p -match '\\dist\\') { return $false }
    if ($p -match '\\bin\\') { return $false }
    if ($p -match '\\.git\\') { return $false }
    if (-not $IncludeTests -and $p -match '\\tests\\') { return $false }
    return $true
  }

  return $files
}

$zhPath = Join-Path $RepoRoot 'langs\zh-CN.ini'
$enPath = Join-Path $RepoRoot 'langs\en-US.ini'

$zhKeys = Parse-IniKeys $zhPath
$enKeys = Parse-IniKeys $enPath

$pasFiles = Get-SourceFiles $RepoRoot @('.pas', '.dpr')

# Match i18n calls only when T/TFmt is not part of a larger identifier (avoid false positives like DoGet(...))
$pattern = "(?<![A-Za-z0-9_])TFmt\('([^']+)'\)|(?<![A-Za-z0-9_])T\('([^']+)'\)"
$usedKeys = New-Object 'System.Collections.Generic.HashSet[string]'

$matches = Select-String -Path $pasFiles.FullName -Pattern $pattern -AllMatches
foreach ($m in $matches) {
  foreach ($x in $m.Matches) {
    $key = if ($x.Groups[1].Success) { $x.Groups[1].Value } else { $x.Groups[2].Value }
    if ($key -and $key.Length -gt 0) {
      [void]$usedKeys.Add($key)
    }
  }
}

Write-Host "RepoRoot: $RepoRoot"
Write-Host "Pascal files scanned: $($pasFiles.Count)"
Write-Host "i18n keys referenced: $($usedKeys.Count)"
Write-Host ""

$missingZh = $usedKeys | Where-Object { -not $zhKeys.Contains($_) } | Sort-Object
$missingEn = $usedKeys | Where-Object { -not $enKeys.Contains($_) } | Sort-Object
$unusedZh = $zhKeys | Where-Object { -not $usedKeys.Contains($_) } | Sort-Object
$unusedEn = $enKeys | Where-Object { -not $usedKeys.Contains($_) } | Sort-Object

function Print-List([string]$Title, $Items) {
  Write-Host "== $Title ($($Items.Count)) =="
  if ($Items.Count -gt 0) {
    $Items | ForEach-Object { Write-Host "  $_" }
  }
  Write-Host ""
}

Print-List "Missing in zh-CN.ini" $missingZh
Print-List "Missing in en-US.ini" $missingEn

Write-Host "== Unused in zh-CN.ini ($($unusedZh.Count)) =="
if ($unusedZh.Count -gt 0) {
  $unusedZh | Select-Object -First 50 | ForEach-Object { Write-Host "  $_" }
  if ($unusedZh.Count -gt 50) { Write-Host "  ... (showing first 50)" }
}
Write-Host ""

Write-Host "== Unused in en-US.ini ($($unusedEn.Count)) =="
if ($unusedEn.Count -gt 0) {
  $unusedEn | Select-Object -First 50 | ForEach-Object { Write-Host "  $_" }
  if ($unusedEn.Count -gt 50) { Write-Host "  ... (showing first 50)" }
}
Write-Host ""

if ($FindChinese) {
  Write-Host "== Files containing Chinese characters (sample) =="
  $srcFiles = Get-SourceFiles $RepoRoot @('.pas', '.dpr', '.js', '.html', '.css')
  $hits = Select-String -Path $srcFiles.FullName -Pattern '[\u4e00-\u9fff]' -List
  $hits | Select-Object -First 200 | ForEach-Object { Write-Host "  $($_.Path)" }
  if ($hits.Count -gt 200) { Write-Host "  ... (showing first 200)" }
}
