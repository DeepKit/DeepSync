$raw = [System.IO.File]::ReadAllBytes('D:\_Progs\02Business\OmniSync\build.log')
$text = [System.Text.Encoding]::Unicode.GetString($raw)
$lines = $text.Split("`n")
$errors = $lines | Where-Object { $_ -match ' Error:| Fatal:' }
$last = $lines | Select-Object -Last 8
Write-Host "=== ERRORS ==="
$errors | ForEach-Object { Write-Host $_ }
Write-Host "=== LAST LINES ==="
$last | ForEach-Object { Write-Host $_ }
