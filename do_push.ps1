$env:GIT_TERMINAL_PROMPT = "0"
$env:GCM_INTERACTIVE = "never"
$env:GIT_PAGER = "cat"

Set-Location "D:\_Progs\02Business\OmniSync"

Write-Host "Pushing dev branch..."
$p1 = Start-Process -FilePath "git" -ArgumentList "push origin dev" -Wait -PassThru -NoNewWindow -RedirectStandardOutput "push_dev.log" -RedirectStandardError "push_dev_err.log"
Get-Content "push_dev.log" -ErrorAction SilentlyContinue
Get-Content "push_dev_err.log" -ErrorAction SilentlyContinue
Write-Host "dev push exit: $($p1.ExitCode)"

Write-Host "Pushing tag v1.1.1..."
$p2 = Start-Process -FilePath "git" -ArgumentList "push origin v1.1.1" -Wait -PassThru -NoNewWindow -RedirectStandardOutput "push_tag.log" -RedirectStandardError "push_tag_err.log"
Get-Content "push_tag.log" -ErrorAction SilentlyContinue
Get-Content "push_tag_err.log" -ErrorAction SilentlyContinue
Write-Host "tag push exit: $($p2.ExitCode)"
