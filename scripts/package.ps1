<#
.SYNOPSIS
    Packages the shippable DeepSync binaries into a clean release zip.

.DESCRIPTION
    WHY this exists: the repo has no working packager. build_all.bat emits to
    three different directories (bin\, bin\, bin\Win64\Release\), and those same
    directories also hold 167 .dcu files, 100 MB+ .rsm files, a git-tracked
    SyncLocal.db, a live DeepSyncConfig.db, and stale orphan binaries from June.
    Anything that "just zip the bin dir" ships that junk plus, worse, bin\root.txt
    which pins DeepBase to the developer's D:\ path and makes every customer
    install die with ecInvalidPath on startup.

    So: explicit whitelist, clean staging dir, positive assertions on missing
    artifacts, negative assertions on forbidden artifacts, freshness measured
    against HEAD. Deliberately NOT shipped:
      - root.txt        DeepBase CreateRootTxt writes the EXE dir on first run;
                        shipping the developer's path is a guaranteed first-run crash.
      - *Config.db      DoLocateConfigDB auto-creates + CreateSchema(IF NOT EXISTS).
                        Shipping it would clone Licensing.DeviceId onto every
                        customer on deepkit.top and leak dev residue (LLM keys, MRU).
      - *.dcu/*.rsm/*.map/*.log/*.bak   build debris.
      - DeepSync.Scan.exe   dev/CLI tool, not a shipped product (same call as build_all.bat).

    Usage:  powershell -File scripts\package.ps1 [-Version 2.0.0.0]
#>
[CmdletBinding()]
param(
    [string]$Version = '2.0.0.0',
    [string]$OutDir  = 'dist',
    [string]$Staging = 'deepsync-stage',
    [string]$DeepBaseRoot = '',
    [switch]$SkipFreshness
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# NOTE: $PSScriptRoot is NOT usable in this param block. With [CmdletBinding()]
# present, Windows PowerShell 5.1 evaluates parameter defaults before binding
# $PSScriptRoot, so it arrives empty and Join-Path fails with "empty string".
# Resolve everything from it here instead.
$ScriptDir = $PSScriptRoot
$RepoRoot  = (Resolve-Path (Join-Path $ScriptDir '..')).Path
if (-not $DeepBaseRoot) {
    if ($env:DEEPBASE_ROOT) { $DeepBaseRoot = $env:DEEPBASE_ROOT }
    else { $DeepBaseRoot = Join-Path $RepoRoot '..\DeepBase' }
}
$DeepBaseRoot = [System.IO.Path]::GetFullPath($DeepBaseRoot)

$StagingPath = if ([System.IO.Path]::IsPathRooted($Staging)) { $Staging } else { Join-Path $env:TEMP $Staging }
$OutPath     = if ([System.IO.Path]::IsPathRooted($OutDir))  { $OutDir }  else { Join-Path $RepoRoot $OutDir }
$OutPath     = [System.IO.Path]::GetFullPath($OutPath)
$StagingPath = [System.IO.Path]::GetFullPath($StagingPath)

$failures = New-Object System.Collections.Generic.List[string]

function Fail([string]$msg) {
    $script:failures.Add($msg)
    Write-Host "[FAIL] $msg" -ForegroundColor Red
}
function Ok([string]$msg)   { Write-Host "[ OK ] $msg" -ForegroundColor Green }
function Info([string]$msg) { Write-Host "[INFO] $msg" -ForegroundColor Cyan }

# ---------------------------------------------------------------- 0. process lock
# F2039 ("Could not create output file") is what a locked exe looks like from the
# compiler's side and is useless to whoever hits it. Check it up front instead.
# Scope lock detection to executables running under $RepoRoot; fail closed when
# a matching process's executable path cannot be queried.
Info 'Checking for running repo-local DeepSync processes...'
$lockedNames = 'DeepSync', 'DeepSync.Agent', 'DeepSync.Scan'
$running = @(Get-Process -Name $lockedNames -ErrorAction SilentlyContinue)
$repoPrefix = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\') + '\'
$repoLocks = 0
foreach ($p in $running) {
    $procPath = $null
    try { $procPath = $p.Path } catch { $procPath = $null }
    if (-not $procPath) {
        try {
            $cim = Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $p.Id) -ErrorAction SilentlyContinue
            if ($cim) { $procPath = $cim.ExecutablePath }
        } catch { $procPath = $null }
    }
    if (-not $procPath) {
        $repoLocks++
        Fail "Process $($p.ProcessName) (PID $($p.Id)) is running with unreadable executable path; stop it before packaging."
    } else {
        $fullProcPath = [System.IO.Path]::GetFullPath($procPath)
        if ($fullProcPath.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            $repoLocks++
            Fail "Process $($p.ProcessName) (PID $($p.Id)) is running from repo ($fullProcPath) and locks binaries. Stop it before packaging."
        } else {
            Info "Ignoring external $($p.ProcessName) (PID $($p.Id)) running outside repo: $fullProcPath"
        }
    }
}
if ($repoLocks -eq 0) {
    Ok 'No repo-local DeepSync processes running.'
}

# Stage into a clean directory every run. A leftover file from a previous run would
# otherwise pass the forbidden-artifact scan as if it had been freshly collected.
if (Test-Path -LiteralPath $StagingPath) {
    Remove-Item -LiteralPath $StagingPath -Recurse -Force
}
New-Item -ItemType Directory -Path $StagingPath -Force | Out-Null

# ---------------------------------------------------------------- 1. whitelist
# [source-relative-to-repo] = [destination-in-package]
$whitelist = [ordered]@{
    'bin\DeepSync.exe'                           = 'DeepSync.exe'
    'bin\DeepSync.Agent.exe'                     = 'DeepSync.Agent.exe'
    'bin\sk4d.dll'                               = 'sk4d.dll'
    'bin\syncthing\syncthing.exe'                = 'syncthing\syncthing.exe'
    # 便携说明与两个服务脚本：用户拿到 zip 后没有任何其他渠道知道怎么注册服务、
    # 怎么清干净、防火墙要放行什么。缺了它们，便携包就只是四个文件加一堆语言包。
    'docs\README-portable.txt'                   = 'README-portable.txt'
    'scripts\install-agent-service.ps1'          = 'scripts\install-agent-service.ps1'
    'scripts\uninstall-agent-service.ps1'        = 'scripts\uninstall-agent-service.ps1'
    'scripts\enable-highperf-uac.cmd'            = 'scripts\enable-highperf-uac.cmd'
    'scripts\disable-highperf-uac.cmd'           = 'scripts\disable-highperf-uac.cmd'
}

Info 'Collecting whitelisted artifacts...'
foreach ($rel in $whitelist.Keys) {
    $src = Join-Path $RepoRoot $rel
    if (-not (Test-Path -LiteralPath $src)) {
        Fail "Missing required artifact: $rel (run build_all.bat Release Win64)"
        continue
    }
    $dst = Join-Path $StagingPath $whitelist[$rel]
    $dstDir = Split-Path $dst -Parent
    if (-not (Test-Path -LiteralPath $dstDir)) {
        New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Ok ('{0,-48} -> {1}' -f $rel, $whitelist[$rel])
}

# External Gate-H5 prebuilt NTFS USN index service (DeepBase BuildOutput).
$IndexSvcSrc = Join-Path $DeepBaseRoot 'BuildOutput\index-service\DeepIndexSvc.exe'
if (-not (Test-Path -LiteralPath $IndexSvcSrc -PathType Leaf)) {
    Fail "Missing Gate-H5 artifact: $IndexSvcSrc (build DeepBase Tools\IndexService\DeepIndexSvc.dpr or pass -DeepBaseRoot)"
} else {
    $IndexSvcDst = Join-Path $StagingPath 'DeepIndexSvc.exe'
    Copy-Item -LiteralPath $IndexSvcSrc -Destination $IndexSvcDst -Force
    Ok ('{0,-48} -> {1}' -f 'DeepBase\BuildOutput\index-service\DeepIndexSvc.exe', 'DeepIndexSvc.exe')
}

# langs\*.ini: imported fingerprint-gated on every startup (DeepSync.dpr
# ImportLanguageFiles). Ship the packs, not the DB they were already imported into.
$langSrc = Join-Path $RepoRoot 'langs'
$inis = Get-ChildItem -LiteralPath $langSrc -Filter '*.ini' -File -ErrorAction SilentlyContinue
if (-not $inis -or $inis.Count -eq 0) {
    Fail 'No langs\*.ini found - the GUI would render raw T(''X.Y'') keys on first run.'
} else {
    $langDst = Join-Path $StagingPath 'langs'
    New-Item -ItemType Directory -Path $langDst -Force | Out-Null
    foreach ($ini in $inis) { Copy-Item -LiteralPath $ini.FullName -Destination $langDst -Force }
    Ok ('langs\*.ini ({0} packs)                              -> langs\' -f $inis.Count)
}

# Syncthing self-extraction fallback (bugfix.md #45) was removed on 2026-12-05.
# The old path pointed at dist\DeepSync-friend-test-20260409-fix02-win64\... --
# a friend-test build from an unrelated release train. Copying an archive out of
# a stale throwaway build tree meant the shipped fallback could silently drift
# from the pinned syncthing that is actually staged and exercised. If a
# self-extraction fallback is reintroduced, it must be sourced from a repo-tracked,
# version-pinned location (e.g. vendor\syncthing\), and the pin recorded here.
Info 'Syncthing self-extraction fallback: DISABLED (no fallback archive is packaged).'

if ($failures.Count -gt 0) {
    Write-Host ''
    Write-Host ("Packaging aborted: {0} problem(s)." -f $failures.Count) -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------- 2. version resources
# A wrong version resource mis-attributes every Sentry crash report, because
# GetExecutableVersion (uSentryClient) reads it straight off the exe.
Info 'Verifying version resources...'
foreach ($exe in 'DeepSync.exe', 'DeepSync.Agent.exe') {
    $path = Join-Path $StagingPath $exe
    if (-not (Test-Path -LiteralPath $path)) { continue }
    $vi = (Get-Item -LiteralPath $path).VersionInfo
    $fv = '{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart
    if ($fv -ne $Version) {
        Fail "$exe reports FileVersion=$fv, expected $Version."
    } else {
        Ok ("{0,-28} FileVersion={1}  Product={2}" -f $exe, $fv, $vi.ProductName)
    }
}

# ---------------------------------------------------------------- 2b. build configuration
# The two checks above both pass for a Debug build: the version resource is correct and
# the mtime is fresh. Build config was the one invariant nobody asserted, and
# `build_all.bat` with no args (or Debug) writes its output straight into bin\ -- the
# exact paths the whitelist consumes. Measured 2026-09-26: bin\DeepSync.exe had been
# overwritten by an 88 MB Debug build (Release is 42 MB) after packaging, and a re-run
# here would still have reported every check green.
#
# Discriminator: the Release linker emits no .debug PE section, the Debug linker does.
# Read it out of the COFF section table rather than trusting file size.
function Test-PeHasDebugSection([string]$Path) {
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        if ($br.ReadUInt16() -ne 0x5A4D) { return $false }              # 'MZ'
        $fs.Seek(0x3C, [System.IO.SeekOrigin]::Begin) | Out-Null
        $peOffset = $br.ReadUInt32()
        $fs.Seek($peOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
        if ($br.ReadUInt32() -ne 0x00004550) { return $false }          # 'PE\0\0'
        $br.ReadUInt16() | Out-Null                                      # Machine
        $numberOfSections = $br.ReadUInt16()
        $br.ReadUInt32() | Out-Null                                      # TimeDateStamp
        $br.ReadUInt32() | Out-Null                                      # PointerToSymbolTable
        $br.ReadUInt32() | Out-Null                                      # NumberOfSymbols
        $sizeOfOptionalHeader = $br.ReadUInt16()
        $br.ReadUInt16() | Out-Null                                      # Characteristics
        $fs.Seek($sizeOfOptionalHeader, [System.IO.SeekOrigin]::Current) | Out-Null
        for ($i = 0; $i -lt $numberOfSections; $i++) {
            $name = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(8)).TrimEnd([char]0)
            if ($name -eq '.debug') { return $true }
            $fs.Seek(32, [System.IO.SeekOrigin]::Current) | Out-Null    # rest of IMAGE_SECTION_HEADER
        }
        return $false
    } finally {
        $fs.Dispose()
    }
}

Info 'Verifying build configuration (Release, not Debug)...'
foreach ($exe in 'DeepSync.exe', 'DeepSync.Agent.exe', 'DeepIndexSvc.exe') {
    $path = Join-Path $StagingPath $exe
    if (-not (Test-Path -LiteralPath $path)) { continue }
    if (Test-PeHasDebugSection $path) {
        Fail ('{0} carries a .debug PE section - that is a Debug build. Run build_all.bat Release Win64 and repackage.' -f $exe)
    } else {
        $mb = [math]::Round(((Get-Item -LiteralPath $path).Length / 1MB), 1)
        Ok ("{0,-28} Release build ({1} MB)" -f $exe, $mb)
    }
}

# ---------------------------------------------------------------- 3. freshness vs HEAD
if (-not $SkipFreshness) {
    Info 'Checking binary freshness against HEAD...'
    Push-Location $RepoRoot
    try { $headRaw = (git log -1 --format=%cI 2>$null) } finally { Pop-Location }
    if (-not $headRaw) {
        Fail 'Could not read HEAD commit time; refusing to assert freshness (re-run with -SkipFreshness only if manually verified).'
    } else {
        # StrictMode: use the full type name, [datetimeoffset] accelerator is not bound.
        $headTime = [System.DateTimeOffset]::Parse($headRaw, [System.Globalization.CultureInfo]::InvariantCulture).LocalDateTime
        Info ('HEAD committed {0:yyyy-MM-dd HH:mm:ss}' -f $headTime)
        foreach ($exe in 'DeepSync.exe', 'DeepSync.Agent.exe') {
            $path = Join-Path $StagingPath $exe
            if (-not (Test-Path -LiteralPath $path)) { continue }
            $mtime = (Get-Item -LiteralPath $path).LastWriteTime
            if ($mtime -lt $headTime) {
                Fail ('{0} built {1:yyyy-MM-dd HH:mm:ss}, BEFORE HEAD - the binary predates committed source.' -f $exe, $mtime)
            } else {
                Ok ('{0,-28} built {1:yyyy-MM-dd HH:mm:ss}' -f $exe, $mtime)
            }
        }
        # Vendored/external pinned binaries (DeepBase Gate-H5 service + third-party).
        foreach ($pin in 'DeepIndexSvc.exe', 'sk4d.dll', 'syncthing\syncthing.exe') {
            $path = Join-Path $StagingPath $pin
            if (Test-Path -LiteralPath $path) {
                $sha = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
                Ok ('{0,-28} pinned binary (sha256={1}...)' -f $pin, $sha.Substring(0, 16))
            }
        }
    }
}

# ---------------------------------------------------------------- 4. forbidden artifacts
# The whitelist already excludes these; assert anyway so a future catch-all copy
# cannot silently reintroduce them.
Info 'Asserting no forbidden artifacts in staging...'
$forbiddenPatterns = 'root.txt', '*.dcu', '*.rsm', '*.map', '*.db', '*.db-wal', '*.db-shm',
                     '*.bak', '*.log', '*.~*', '*.drc', '*.identcache', '*.local', '*.exe.bak'
$forbiddenHits = 0
foreach ($pat in $forbiddenPatterns) {
    $hits = Get-ChildItem -LiteralPath $StagingPath -Recurse -File -Filter $pat -ErrorAction SilentlyContinue
    foreach ($h in $hits) { Fail "Forbidden artifact staged: $($h.FullName)"; $forbiddenHits++ }
}
if ($forbiddenHits -eq 0) { Ok 'Staging is clean of root.txt / db / dcu / rsm / log / bak.' }

# ---------------------------------------------------------------- 5. zip
if ($failures.Count -gt 0) {
    Write-Host ''
    Write-Host ("Packaging aborted: {0} problem(s)." -f $failures.Count) -ForegroundColor Red
    exit 1
}

if (-not (Test-Path -LiteralPath $OutPath)) {
    New-Item -ItemType Directory -Path $OutPath -Force | Out-Null
}
# 产物名必须带 -portable：这个 zip 是免安装的便携包，和安装版
# （DeepSync-<ver>-win64-setup.exe，见 scripts\installer\DeepSync-v2.iss）是
# 两个不同交付物。名字里不标 portable 时用户分不清该下哪个。
# scripts\installer\build-installer.ps1 按同一规则定位便携包，改名时必须同步。
$zipPath = Join-Path $OutPath ("DeepSync-$Version-win64-portable.zip")
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }

# Collect first, then compress: -Path with a wildcard silently no-ops if the
# staging directory is empty, which would produce a valid-looking empty zip.
$stagedItems = Get-ChildItem -LiteralPath $StagingPath -Force
if (-not $stagedItems -or $stagedItems.Count -eq 0) { Fail 'Staging is empty - refusing to write an empty zip.'; exit 1 }
Compress-Archive -Path ($stagedItems | ForEach-Object { $_.FullName }) -DestinationPath $zipPath -CompressionLevel Optimal

$sizeMB = [math]::Round(((Get-Item -LiteralPath $zipPath).Length / 1MB), 1)
Write-Host ''
Ok "PACKAGED: $zipPath ($sizeMB MB)"
Write-Host ''
Write-Host 'Package contents:' -ForegroundColor Yellow
Get-ChildItem -LiteralPath $StagingPath -Recurse -Force | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($StagingPath.Length).TrimStart('\')
    if ($_.PSIsContainer) { Write-Host ("  {0}\" -f $rel) }
    else { Write-Host ('  {0,-46} {1,12:N0} bytes' -f $rel, $_.Length) }
}
Write-Host ''
Write-Host 'NOT shipped (by design): root.txt, *Config.db, *.dcu, *.rsm, *.log, DeepSync.Scan.exe' -ForegroundColor DarkGray
Write-Host '  root.txt    -> DeepBase CreateRootTxt writes the EXE dir on first run' -ForegroundColor DarkGray
Write-Host '  *Config.db  -> DoLocateConfigDB auto-creates + CreateSchema(IF NOT EXISTS);' -ForegroundColor DarkGray
Write-Host '                  shipping it would clone Licensing.DeviceId onto every customer' -ForegroundColor DarkGray
exit 0
