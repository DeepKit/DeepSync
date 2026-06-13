# GitHub Release 创建脚本 - DeepSync v1.1.1
# 使用前请填入你的 GitHub Personal Access Token

$TOKEN = "YOUR_GITHUB_TOKEN_HERE"  # <-- 替换这里

$REPO = "fuyi4it/syncLocal"
$TAG = "v1.1.1"
$ZIP_PATH = "D:\_Progs\02Business\DeepSync\dist\DeepSync-1.1.1-win64.zip"

$headers = @{
    "Authorization" = "token $TOKEN"
    "Accept"        = "application/vnd.github+json"
    "X-GitHub-Api-Version" = "2022-11-28"
}

# Step 1: 创建 Release
Write-Host "Creating GitHub Release $TAG..."

$body = @{
    tag_name   = $TAG
    name       = "DeepSync $TAG"
    body       = @"
## DeepSync v1.1.1

### 新增
- 集成 Sentry 崩溃报告，自动上报异常信�?
### 修复
- 移除 FMX 界面中的 Unicode emoji，修复编译问�?- 修复若干编译错误

### 下载
- **DeepSync-1.1.1-win64.zip** - Windows 64位安装包
"@
    draft     = $false
    prerelease = $false
} | ConvertTo-Json -Depth 5

try {
    $release = Invoke-RestMethod `
        -Uri "https://api.github.com/repos/$REPO/releases" `
        -Method POST `
        -Headers $headers `
        -Body $body `
        -ContentType "application/json" `
        -Proxy "socks5://127.0.0.1:10808"

    Write-Host "Release created: $($release.html_url)"
    $uploadUrl = $release.upload_url -replace '\{\?name,label\}', ''

    # Step 2: 上传 zip
    Write-Host "Uploading zip..."
    $zipBytes = [System.IO.File]::ReadAllBytes($ZIP_PATH)
    $uploadHeaders = $headers.Clone()
    $uploadHeaders["Content-Type"] = "application/zip"

    $asset = Invoke-RestMethod `
        -Uri "${uploadUrl}?name=DeepSync-1.1.1-win64.zip" `
        -Method POST `
        -Headers $uploadHeaders `
        -Body $zipBytes `
        -Proxy "socks5://127.0.0.1:10808"

    Write-Host "Done! Asset uploaded: $($asset.browser_download_url)"
}
catch {
    Write-Host "Error: $_"
    Write-Host $_.Exception.Response
}
