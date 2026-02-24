$version = "1.1.0"
$releaseDir = "D:\_Progs\02Business\OmniSync\bin\Win64\Release"
$distDir = "D:\_Progs\02Business\OmniSync\dist"
$packageName = "OmniSync-$version-win64"
$packageDir = "$distDir\$packageName"
$zipPath = "$distDir\$packageName.zip"

# Clean previous package
if (Test-Path $packageDir) { Remove-Item $packageDir -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

New-Item -ItemType Directory -Path $packageDir | Out-Null
New-Item -ItemType Directory -Path "$packageDir\syncthing" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\Plugins" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\data" | Out-Null
New-Item -ItemType Directory -Path "$packageDir\data\QuickShare" | Out-Null

# Copy main exe
Copy-Item "$releaseDir\OmniSync.exe" "$packageDir\OmniSync.exe"

# Copy syncthing
Copy-Item "$releaseDir\syncthing\syncthing.exe" "$packageDir\syncthing\syncthing.exe"

# Create zip
Compress-Archive -Path "$packageDir\*" -DestinationPath $zipPath -CompressionLevel Optimal

$size = (Get-Item $zipPath).Length / 1MB
Write-Host "Done: $zipPath ($([math]::Round($size, 1)) MB)"
