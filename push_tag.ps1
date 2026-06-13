$env:GIT_TERMINAL_PROMPT = "0"
$env:GCM_INTERACTIVE = "never"
$env:GIT_PAGER = "cat"
$env:ALL_PROXY = "socks5://127.0.0.1:10808"
$env:HTTPS_PROXY = "socks5://127.0.0.1:10808"
$env:HTTP_PROXY = "socks5://127.0.0.1:10808"

Set-Location "D:\_Progs\02Business\DeepSync"

Write-Host "Pushing tag v1.1.1..."
$result = git -c http.proxy="socks5h://127.0.0.1:10808" -c https.proxy="socks5h://127.0.0.1:10808" push origin v1.1.1 2>&1
Write-Host $result
Write-Host "Exit: $LASTEXITCODE"
