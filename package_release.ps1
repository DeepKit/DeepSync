$version = "1.1.1"
$releaseDir = "D:\_Progs\02Business\OmniSync\bin\Win64\Release"
$distDir = "D:\_Progs\02Business\OmniSync\dist"
$packageName = "OmniSync-$version-win64"
$packageDir = "$distDir\$packageName"
$zipPath = "$distDir\$packageName.zip"
$syncthingZipName = "syncthing-windows-amd64-v2.0.12.zip"
$syncthingZipPath = Join-Path $distDir $syncthingZipName
$i18nSqlPath = "D:\_Progs\02Business\OmniSync\langs\import_i18n.sql"
$skiaCandidates = @(
    (Join-Path $releaseDir "sk4d.dll"),
    "D:\Program Files (x86)\Embarcadero\Studio\23.0\bin64\sk4d.dll",
    "D:\_Progs\02Business\OmniSync\bin\Win64\Debug\sk4d.dll"
)

function Resolve-RequiredFile {
    param(
        [string[]]$Candidates,
        [string]$Description
    )

    foreach ($candidate in $Candidates) {
        if ($candidate -and (Test-Path $candidate)) {
            return $candidate
        }
    }

    throw "Missing required file: $Description"
}

# Clean previous package
if (Test-Path $packageDir) { Remove-Item $packageDir -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

New-Item -ItemType Directory -Path $packageDir | Out-Null
New-Item -ItemType Directory -Path "$packageDir\syncthing" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\Plugins" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\data" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\data\QuickShare" | Out-Null
Set-Content -Path "$packageDir\data\.keep" -Value "OmniSync data directory placeholder" -Encoding UTF8
Set-Content -Path "$packageDir\data\QuickShare\.keep" -Value "OmniSync QuickShare data placeholder" -Encoding UTF8

$sk4dPath = Resolve-RequiredFile -Candidates $skiaCandidates -Description "sk4d.dll"
$syncthingExePath = Resolve-RequiredFile -Candidates @("$releaseDir\syncthing\syncthing.exe") -Description "syncthing.exe"
$mainExePath = Resolve-RequiredFile -Candidates @("$releaseDir\OmniSync.exe") -Description "OmniSync.exe"

# Copy main exe
Copy-Item $mainExePath "$packageDir\OmniSync.exe"
Copy-Item $sk4dPath "$packageDir\sk4d.dll"

# Copy syncthing
Copy-Item $syncthingExePath "$packageDir\syncthing\syncthing.exe"
if (Test-Path $syncthingZipPath) {
    Copy-Item $syncthingZipPath "$packageDir\$syncthingZipName"
}

# Copy i18n SQL seed (release does not ship langs/*.ini)
if (Test-Path $i18nSqlPath) {
    Copy-Item $i18nSqlPath "$packageDir\import_i18n.sql"
}

# Create zip
Compress-Archive -Path "$packageDir\*" -DestinationPath $zipPath -CompressionLevel Optimal

$size = (Get-Item $zipPath).Length / 1MB
Write-Host "Done: $zipPath ($([math]::Round($size, 1)) MB)"
