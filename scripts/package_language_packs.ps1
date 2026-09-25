param(
    [string]$LangsDir = "D:\\_Progs\\02Business\\DeepSync\\langs",
    [string]$OutRoot = "D:\\_Progs\\02Business\\DeepSync\\dist\\langs-packs"
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $LangsDir)) { throw "Langs dir not found: $LangsDir" }
New-Item -ItemType Directory -Force -Path $OutRoot | Out-Null

# 内置语言，不打包为外部语言包
$builtin = @('en-US.ini','zh-CN.ini')

# 汇总校验文件
$sumAll = Join-Path $OutRoot 'SHA256SUMS.txt'
if (Test-Path $sumAll) { Remove-Item $sumAll -Force }
New-Item -ItemType File -Path $sumAll -Force | Out-Null

# 逐一打包
Get-ChildItem -Path $LangsDir -Filter '*.ini' | Where-Object { $builtin -notcontains $_.Name } | ForEach-Object {
    $code = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
    $langOut = Join-Path $OutRoot $code
    New-Item -ItemType Directory -Force -Path $langOut | Out-Null

    $readme = @"
DeepSync 语言包 - $code
====================================

文件：$($_.Name)
安装：
1) 关闭 DeepSync
2) 将 $($_.Name) 复制到 DeepSync 安装目录下的 langs/ 目录（若不存在请新建）
3) 启动 DeepSync，在 设置 → Language 中选择对应语言（或下次启动自动识别）

说明：
- 缺失的键会回退到英文(en-US)
- 该语言包为初稿，可能包含未校对的翻译条目（请在 Git/工单中反馈）

"@

    $readmePath = Join-Path $langOut 'README.txt'
    Set-Content -Path $readmePath -Value $readme -Encoding UTF8

    # 准备打包目录
    $tempDir = Join-Path $langOut 'pack'
    if (Test-Path $tempDir) { Remove-Item $tempDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

    Copy-Item -Path $_.FullName -Destination (Join-Path $tempDir $_.Name)
    Copy-Item -Path $readmePath -Destination (Join-Path $tempDir 'README.txt')

    # 压缩
    $zipPath = Join-Path $langOut ("DeepSync-$code.zip")
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    Compress-Archive -Path (Join-Path $tempDir '*') -DestinationPath $zipPath -Force

    # 生成SHA256
    $hash = (Get-FileHash -Algorithm SHA256 -Path $zipPath).Hash
    $line = "$hash  ./$code/$(Split-Path -Leaf $zipPath)"
    Add-Content -Path $sumAll -Value $line

    # 清理临时目录
    Remove-Item $tempDir -Recurse -Force

    Write-Host "打包完成: $code -> $zipPath"
}

Write-Host "\n所有语言包已打包到: $OutRoot"
