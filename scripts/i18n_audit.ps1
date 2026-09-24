<#
.SYNOPSIS
  DeepSync i18n audit helper.

.DESCRIPTION
  - Extracts i18n keys referenced via T('Section.Key') / TFmt('Section.Key', ...)
    from Pascal sources.
  - Validates every langs/*.ini pack:
    * is valid UTF-8 and carries a BOM (the Delphi 13.1 migration once rewrote
      the packs through the ANSI code page, replacing every non-ASCII byte with
      '?' -- the file still parsed, so nothing failed until users complained)
    * covers every key referenced by the source
    * has no empty values
  - Reports missing/unused keys for zh-CN.ini and en-US.ini.
  - Optionally lists files containing Chinese characters to help find hardcoded strings.

  Exits 1 when any pack fails validation, so the script can gate CI.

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

function Test-Utf8WithBom([string]$Path) {
  # Delphi's TStrings.LoadFromFile(..., TEncoding.UTF8) silently accepts a
  # byte-damaged file, so the only way to catch an ANSI-code-page rewrite is to
  # check the bytes ourselves before anything imports them.
  $bytes = [System.IO.File]::ReadAllBytes($Path)
  if ($bytes.Length -lt 3 -or
      $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
    return 'no UTF-8 BOM'
  }

  $decoder = New-Object System.Text.UTF8Encoding($true, $true)
  try {
    [void]$decoder.GetString($bytes, 3, $bytes.Length - 3)
    return $null
  } catch {
    return 'not valid UTF-8: ' + $_.Exception.Message
  }
}

function Get-EmptyValues([string]$Path) {
  $empty = New-Object 'System.Collections.Generic.List[string]'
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
    $value = $trim.Substring($idx + 1).Trim()
    if ($section -and $key -and $value.Length -eq 0) {
      [void]$empty.Add("$section.$key")
    }
  }

  return $empty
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

# Comment lines are skipped first: prose that mentions T('X.Y') is documentation,
# not a call site, and counting it would make every pack look permanently broken.
$commentStart = '^\s*(//|\{|\(\*)'
foreach ($f in $pasFiles) {
  foreach ($line in Get-Content -LiteralPath $f.FullName) {
    if ($line -match $commentStart) { continue }
    foreach ($x in [regex]::Matches($line, $pattern)) {
      $key = if ($x.Groups[1].Success) { $x.Groups[1].Value } else { $x.Groups[2].Value }
      if ($key -and $key.Length -gt 0) {
        [void]$usedKeys.Add($key)
      }
    }
  }
}

Write-Host "RepoRoot: $RepoRoot"
Write-Host "Pascal files scanned: $($pasFiles.Count)"
Write-Host "i18n keys referenced: $($usedKeys.Count)"
Write-Host ""

# Every pack must be valid UTF-8 (BOM + decodable) and cover every live key.
# This is the gate that was missing when the Delphi 13.1 migration rewrote the
# packs through the ANSI code page.
$packFiles = Get-ChildItem -Path (Join-Path $RepoRoot 'langs') -Filter '*.ini' -File | Sort-Object Name
$defects = New-Object 'System.Collections.Generic.List[string]'

Write-Host "== Pack validation ($($packFiles.Count) packs) =="
foreach ($pack in $packFiles) {
  $name = $pack.Name
  $encProblem = Test-Utf8WithBom $pack.FullName
  if ($encProblem) {
    [void]$defects.Add("$name : $encProblem")
    Write-Host ("  {0,-12} ENCODING  {1}" -f $name, $encProblem)
    continue
  }

  $keys = Parse-IniKeys $pack.FullName
  $missing = @($usedKeys | Where-Object { -not $keys.Contains($_) } | Sort-Object)
  $empty = @(Get-EmptyValues $pack.FullName)

  if ($missing.Count -gt 0) { [void]$defects.Add("$name : $($missing.Count) missing keys") }
  if ($empty.Count -gt 0) { [void]$defects.Add("$name : $($empty.Count) empty values") }

  $status = if ($missing.Count -eq 0 -and $empty.Count -eq 0) { 'OK' } else { 'GAP' }
  Write-Host ("  {0,-12} {1,-8} keys={2,-5} missing={3,-4} empty={4}" -f `
      $name, $status, $keys.Count, $missing.Count, $empty.Count)

  if ($missing.Count -gt 0) {
    $missing | Select-Object -First 15 | ForEach-Object { Write-Host "      missing: $_" }
    if ($missing.Count -gt 15) { Write-Host "      ... and $($missing.Count - 15) more" }
  }
  if ($empty.Count -gt 0) {
    $empty | Select-Object -First 15 | ForEach-Object { Write-Host "      empty: $_" }
  }
}
Write-Host ""

if ($defects.Count -gt 0) {
  Write-Host "== PACK DEFECTS ($($defects.Count)) ==" -ForegroundColor Red
  $defects | ForEach-Object { Write-Host "  $_" }
  Write-Host ""
}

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

# Non-zero exit when any pack fails validation so CI can gate on this script.
if ($defects.Count -gt 0) { exit 1 }
exit 0
