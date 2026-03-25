$env:GIT_TERMINAL_PROMPT = "0"
$env:GCM_INTERACTIVE = "never"
$env:GIT_PAGER = "cat"

Set-Location "D:\_Progs\02Business\OmniSync"

Write-Host "Pushing tag v1.1.1..."
$p = Start-Process -FilePath "git" `
    -ArgumentList "-c", "http.proxy=socks5h://127.0.0.1:10808", "-c", "https.proxy=socks5h://127.0.0.1:10808", "push", "origin", "v1.1.1" `
    -Wait -PassThru -NoNewWindow `
    -RedirectStandardOutput "push_tag.log" `
    -RedirectStandardError "push_tag_err.log"

Start-Sleep -Seconds 1
$out = Get-Content "push_tag.log" -ErrorAction SilentlyContinue
$err = Get-Content "push_tag_err.log" -ErrorAction SilentlyContinue
Write-Host "STDOUT: $out"
Write-Host "STDERR: $err"
Write-Host "ExitCode: $($p.ExitCode)"
