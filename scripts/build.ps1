# DeepSync Build Script (Delphi 13.1 / Studio 37.0)
# Usage: .\scripts\build.ps1 [-Release] [-Package] [-Clean]

param(
    [switch]$Release,
    [switch]$Package,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ProjectFile = Join-Path $ProjectRoot "DeepSync.dpr"
$BinDir = Join-Path $ProjectRoot "bin"
$DcuDir = Join-Path $ProjectRoot ".tmp\dcu"
$DistDir = Join-Path $ProjectRoot "dist"
$SyncLocalRoot = Split-Path -Parent $ProjectRoot

$DelphiPath = "D:\Program Files (x86)\Embarcadero\Studio\37.0"
$DCC64 = Join-Path $DelphiPath "bin\dcc64.exe"
$BDSLib = Join-Path $DelphiPath "lib\Win64\release"

$DeepBaseRoot = if ($env:DEEPBASE_ROOT) {
    $env:DEEPBASE_ROOT
} elseif (Test-Path (Join-Path $SyncLocalRoot "DeepBase\Core\DeepBase.Sync.Types.pas")) {
    Join-Path $SyncLocalRoot "DeepBase"
} elseif (Test-Path "D:\BCW\runs\line2-vanguard-20261229\ro-deepbase-v120\Core") {
    "D:\BCW\runs\line2-vanguard-20261229\ro-deepbase-v120"
} else {
    Join-Path $SyncLocalRoot "DeepBase"
}

$Version = "2.0.0.0"
$BuildDate = Get-Date -Format "yyyy-MM-dd"

Write-Host "======================================" -ForegroundColor Cyan
Write-Host "  DeepSync Build Script v$Version (Studio 37.0)" -ForegroundColor Cyan
Write-Host "  Build Date: $BuildDate" -ForegroundColor Cyan
Write-Host "  DeepBase:   $DeepBaseRoot" -ForegroundColor Cyan
Write-Host "======================================" -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $DCC64)) {
    Write-Host "Error: Delphi compiler not found: $DCC64" -ForegroundColor Red
    exit 1
}

if ($Clean) {
    Write-Host "[1/4] Cleaning .tmp\dcu and dist..." -ForegroundColor Yellow
    if (Test-Path $DcuDir) { Remove-Item $DcuDir -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path $DistDir) { Remove-Item $DistDir -Recurse -Force -ErrorAction SilentlyContinue }
} else {
    Write-Host "[1/4] Skip clean" -ForegroundColor Gray
}

New-Item -ItemType Directory -Force -Path $BinDir, $DcuDir | Out-Null

Write-Host "[2/4] Compiling..." -ForegroundColor Yellow
$BuildConfig = if ($Release) { "Release" } else { "Debug" }
Write-Host "  Config: $BuildConfig"

$NS = "System;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;FMX"
$U = "$BDSLib;$BDSLib\EN;$ProjectRoot;$ProjectRoot\src\core;$ProjectRoot\src\frames;$ProjectRoot\src\forms;$DeepBaseRoot\Core;$DeepBaseRoot\Persistence;$DeepBaseRoot\Features;$DeepBaseRoot\FMX;$DeepBaseRoot\Libs"

$CompilerArgs = @(
    "-Q",
    "-B",
    "-E$BinDir",
    "-NU$DcuDir",
    "-NS$NS",
    "-U$U",
    "-I$ProjectRoot\src\core;$ProjectRoot\src\forms"
)

if ($Release) {
    $CompilerArgs += "-DRELEASE;SKIA"
    $CompilerArgs += '-$O+'
    $CompilerArgs += '-$D-'
    $CompilerArgs += '-$L-'
    $CompilerArgs += '-$Y-'
    $CompilerArgs += '-$C-'
} else {
    $CompilerArgs += "-DDEBUG;SKIA"
}

$CompilerArgs += $ProjectFile

Push-Location $ProjectRoot
try {
    & $DCC64 @CompilerArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [FAIL] Compile failed (exit code: $LASTEXITCODE)" -ForegroundColor Red
        exit 1
    }
} finally {
    Pop-Location
}
Write-Host "  [OK] Compile success" -ForegroundColor Green

$ExePath = Join-Path $BinDir "DeepSync.exe"
if (-not (Test-Path -LiteralPath $ExePath)) {
    Write-Host "  [FAIL] Output not found: $ExePath" -ForegroundColor Red
    exit 1
}

$ExeSize = [math]::Round((Get-Item $ExePath).Length / 1MB, 2)
Write-Host "  Output: $ExePath ($ExeSize MB)" -ForegroundColor Gray

if ($Package) {
    Write-Host "[3/4] Packaging split main + companion archives..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $MainZip = Join-Path $DistDir "DeepSync-$Version-win64-portable.zip"
    $CompanionZip = Join-Path $DistDir "DeepSync-SyncthingEngine-win64.zip"
    $Py = "D:\ProgramData\Python313\python.exe"
    $env:DS_ROOT = $ProjectRoot
    $env:DS_MAIN_ZIP = $MainZip
    $env:DS_COMP_ZIP = $CompanionZip
    @'
import os, pathlib, zipfile, hashlib
root = pathlib.Path(os.environ["DS_ROOT"])
main_zip = pathlib.Path(os.environ["DS_MAIN_ZIP"])
comp_zip = pathlib.Path(os.environ["DS_COMP_ZIP"])
guide = (
    "DeepSync 全能同步 — 伴生同步引擎与后台代理包导入说明\r\n"
    "====================================================\r\n\r\n"
    "1. 为把主绿色便携包严控在 28 MB 以内，本主包不含 syncthing.exe 与后台代理 DeepSync.Agent.exe。\r\n"
    "2. 请另行下载配套伴生包 DeepSync-SyncthingEngine-win64.zip（含同步引擎 v2.1.7 与后台代理组件）。\r\n"
    "3. 打开软件后点击顶部「引擎导入」，选择该伴生包完成固定摘要校验后即可开始局域网同步（无需管理员权限）。\r\n"
    "4. 局域网离线排障：确认两台电脑连同一路由器（关访客隔离），并在系统防火墙弹窗手动允许专用网络访问。\r\n"
)
if main_zip.exists(): main_zip.unlink()
with zipfile.ZipFile(main_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for rel, arc in [
        ("bin/DeepSync.exe", "DeepSync.exe"),
        ("bin/sk4d.dll", "sk4d.dll"),
        ("data/catalog_quote.json", "data/catalog_quote.json"),
        ("docs/README-portable.txt", "README-portable.txt"),
        ("scripts/enable-highperf-uac.cmd", "scripts/enable-highperf-uac.cmd"),
        ("scripts/disable-highperf-uac.cmd", "scripts/disable-highperf-uac.cmd"),
    ]:
        p = root / rel
        if p.exists():
            z.write(p, arc)
    z.writestr("portable.flag", "portable=1\r\n")
    z.writestr("COMPANION-ENGINE-GUIDE.txt", guide.encode("utf-8"))
    langs = root / "langs"
    if langs.is_dir():
        for ini in sorted(langs.glob("*.ini")):
            z.write(ini, f"langs/{ini.name}")
print(f"MAIN_ZIP_BYTES={main_zip.stat().st_size}")
assert main_zip.stat().st_size < 28000000, f"Main zip exceeds 28 MB: {main_zip.stat().st_size}"
syn = root / "bin/syncthing/syncthing.exe"
if syn.exists():
    agent = root / ".tmp/l2v-bin/DeepSync.Agent.exe"
    if not agent.exists():
        agent = root / "bin/DeepSync.Agent.exe"
    if comp_zip.exists(): comp_zip.unlink()
    with zipfile.ZipFile(comp_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        z.write(syn, "syncthing.exe")
        if agent.exists():
            sha_a = hashlib.sha256(agent.read_bytes()).hexdigest().upper()
            assert agent.stat().st_size == 14958080 and sha_a == "CDABFE6711FB322FE6C265E2B59115765743D8CD02BC6CDB8EB93621A4D6DEAE", f"Stale agent: {agent} {agent.stat().st_size} {sha_a}"
            z.write(agent, "DeepSync.Agent.exe")
        for srel in ["scripts/install-agent-service.ps1", "scripts/uninstall-agent-service.ps1"]:
            sp = root / srel
            if sp.exists(): z.write(sp, srel)
    print(f"COMPANION_ZIP_BYTES={comp_zip.stat().st_size}")
'@ | & $Py -X utf8 -
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} else {
    Write-Host "[3/4] Skip packaging (use -Package)" -ForegroundColor Gray
}

Write-Host "[4/4] Build complete!" -ForegroundColor Green
