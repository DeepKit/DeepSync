# DeepSync Build Script
# Usage: .\scripts\build.ps1 [-Release] [-Package] [-Clean]

param(
    [switch]$Release,
    [switch]$Package,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

# Configuration
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ProjectFile = Join-Path $ProjectRoot "DeepSync.dpr"
$BinDir = Join-Path $ProjectRoot "bin"
$DistDir = Join-Path $ProjectRoot "dist"
$SyncLocalRoot = Split-Path -Parent $ProjectRoot

# Delphi compiler path
$DelphiPath = "d:\Program Files (x86)\Embarcadero\Studio\23.0"
$DCC64 = Join-Path $DelphiPath "bin\dcc64.exe"

# Version info
$Version = "1.1.0"
$BuildDate = Get-Date -Format "yyyy-MM-dd"

Write-Host "======================================" -ForegroundColor Cyan
Write-Host "  DeepSync Build Script v$Version" -ForegroundColor Cyan
Write-Host "  Build Date: $BuildDate" -ForegroundColor Cyan
Write-Host "======================================" -ForegroundColor Cyan

# Check Delphi compiler
if (-not (Test-Path $DCC64)) {
    Write-Host "Error: Delphi compiler not found: $DCC64" -ForegroundColor Red
    exit 1
}

# Clean
if ($Clean) {
    Write-Host ""
    Write-Host "[1/4] Cleaning..." -ForegroundColor Yellow
    if (Test-Path $BinDir) {
        Remove-Item "$BinDir\*" -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $DistDir) {
        Remove-Item $DistDir -Recurse -Force
    }
    Write-Host "  [OK] Clean complete" -ForegroundColor Green
} else {
    Write-Host ""
    Write-Host "[1/4] Skip clean" -ForegroundColor Gray
}

# Compile
Write-Host ""
Write-Host "[2/4] Compiling..." -ForegroundColor Yellow
$BuildConfig = if ($Release) { "Release" } else { "Debug" }
Write-Host "  Config: $BuildConfig"

$CompilerArgs = @(
    "-Q",
    "-B",
    "-NSSystem;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;FMX",
    "-U$SyncLocalRoot",
    "-U$SyncLocalRoot\DeepSync\src\core",
    "-U$SyncLocalRoot\DeepSync\src\frames",
    "-U$SyncLocalRoot\DeepSync\src\forms",
    "-U$SyncLocalRoot\DeepBase\Core",
    "-U$SyncLocalRoot\DeepBase\FMX",
    $ProjectFile
)

if ($Release) {
    $CompilerArgs += '-$O+'
    $CompilerArgs += '-$D-'
}

$process = Start-Process -FilePath $DCC64 -ArgumentList $CompilerArgs -Wait -PassThru -NoNewWindow
if ($process.ExitCode -ne 0) {
    Write-Host "  [FAIL] Compile failed (exit code: $($process.ExitCode))" -ForegroundColor Red
    exit 1
}
Write-Host "  [OK] Compile success" -ForegroundColor Green

# Check output
$ExePath = Join-Path $BinDir "DeepSync.exe"
if (-not (Test-Path $ExePath)) {
    $ExePath = Join-Path $ProjectRoot "DeepSync.exe"
}

if (-not (Test-Path $ExePath)) {
    Write-Host "  [FAIL] Output not found" -ForegroundColor Red
    exit 1
}

$ExeSize = [math]::Round((Get-Item $ExePath).Length / 1MB, 2)
Write-Host "  Output: $ExePath ($ExeSize MB)" -ForegroundColor Gray

# Package
if ($Package) {
    Write-Host ""
    Write-Host "[3/4] Packaging..." -ForegroundColor Yellow
    
    # Create dist directory
    $PackageName = "DeepSync-$Version-win64"
    $PackageDir = Join-Path $DistDir $PackageName
    New-Item -ItemType Directory -Path $PackageDir -Force | Out-Null
    
    # Copy files
    Copy-Item $ExePath $PackageDir
    Copy-Item (Join-Path $ProjectRoot "README.md") $PackageDir -ErrorAction SilentlyContinue
    
    # Copy Syncthing if exists
    $SyncthingExe = Join-Path $SyncLocalRoot "syncthing\syncthing.exe"
    if (Test-Path $SyncthingExe) {
        $SyncthingDir = Join-Path $PackageDir "syncthing"
        New-Item -ItemType Directory -Path $SyncthingDir -Force | Out-Null
        Copy-Item $SyncthingExe $SyncthingDir
        Write-Host "  [OK] Syncthing included" -ForegroundColor Green
    } else {
        Write-Host "  [WARN] Syncthing not found (optional)" -ForegroundColor Yellow
    }
    
    # Create default config
    $ConfigDir = Join-Path $PackageDir "config"
    New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null
    
    $DefaultConfig = @{
        version = $Version
        syncthing = @{
            host = "127.0.0.1"
            port = 8384
            autoStart = $true
        }
        sync = @{
            parallelCopy = $true
            parallelThreads = 4
            hashComparison = $false
        }
        fileCopy = @{
            bufferSize = 4194304
            retryCount = 3
        }
    }
    $DefaultConfig | ConvertTo-Json -Depth 3 | Out-File -FilePath (Join-Path $ConfigDir "default.json") -Encoding utf8
    
    # Create ZIP
    $ZipPath = Join-Path $DistDir "$PackageName.zip"
    if (Test-Path $ZipPath) {
        Remove-Item $ZipPath -Force
    }
    Compress-Archive -Path "$PackageDir\*" -DestinationPath $ZipPath
    
    $ZipSize = [math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
    Write-Host "  [OK] Package: $ZipPath ($ZipSize MB)" -ForegroundColor Green
} else {
    Write-Host ""
    Write-Host "[3/4] Skip packaging (use -Package)" -ForegroundColor Gray
}

# Done
Write-Host ""
Write-Host "[4/4] Build complete!" -ForegroundColor Green
Write-Host "======================================" -ForegroundColor Cyan

if ($Package) {
    Write-Host "Release: $ZipPath" -ForegroundColor White
}
Write-Host ""
