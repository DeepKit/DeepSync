<#
.SYNOPSIS
    构建 DeepSync 安装包，或在没有 ISCC.exe 时执行静态核验。

.DESCRIPTION
    WHY this exists: DeepSync-v2.iss 是一个"声明式"文件，它的正确性完全依赖于
    几件事同时成立 —— 版本号与 .dproj 一致、StageDir 里的文件与 package.ps1 的
    白名单一致、语言文件存在、服务名与 install-agent-service.ps1 一致。这些
    约束 Inno Setup 自己不检查，编译通过也不代表产物是对的。

    本脚本因此分两条路径：

      A. 找到 ISCC.exe  -> 真实编译，落编译日志，算 SHA-256，再做产物核验。
      B. 找不到 ISCC.exe -> **如实报未编译**，只做静态核验。

    路径 B 绝不写"编译通过"之类的话。没有编译器就是没有编译器，静态核验只能
    证明脚本自洽，不能替代一次真实编译。

    用法：
        powershell -File scripts\installer\build-installer.ps1
        powershell -File scripts\installer\build-installer.ps1 -IsccPath 'D:\Tools\Inno Setup 6\ISCC.exe'
        powershell -File scripts\installer\build-installer.ps1 -StaticOnly

.NOTES
    需要先跑过 scripts\package.ps1 才有便携包可以解包成 StageDir。
#>
[CmdletBinding()]
param(
    [string]$IsccPath = '',
    [string]$Version  = '2.0.0.0',
    [switch]$StaticOnly,
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ScriptDir = $PSScriptRoot
$RepoRoot  = (Resolve-Path (Join-Path $ScriptDir '..\..')).Path
$IssPath   = Join-Path $ScriptDir 'DeepSync-v2.iss'
$DistDir   = Join-Path $RepoRoot 'dist'
$StageRoot = Join-Path $DistDir 'installer-stage'
$StageDir  = Join-Path $StageRoot 'DeepSync'
$ZipPath   = Join-Path $DistDir ("DeepSync-$Version-win64-portable.zip")
$SetupName = "DeepSync-$Version-win64-setup.exe"
$SetupPath = Join-Path $DistDir $SetupName

$problems = New-Object System.Collections.Generic.List[string]
$notes    = New-Object System.Collections.Generic.List[string]

function Fail([string]$m) { $script:problems.Add($m); Write-Host "[FAIL] $m" -ForegroundColor Red }
function Ok([string]$m)   { Write-Host "[ OK ] $m" -ForegroundColor Green }
function Info([string]$m) { Write-Host "[INFO] $m" -ForegroundColor Cyan }
function Warn([string]$m) { Write-Host "[WARN] $m" -ForegroundColor Yellow }

Write-Host ''
Info "DeepSync 安装包构建  Version=$Version"
Write-Host '--------------------------------------------------------------------'

# ============================================================ 1. 前置：脚本自身
if (-not (Test-Path -LiteralPath $IssPath)) {
    Fail "安装脚本不存在: $IssPath"
    Write-Host ''
    Write-Host '构建中止：脚本缺失，后续检查无意义。' -ForegroundColor Red
    exit 1
}
Ok "安装脚本存在: scripts\installer\DeepSync-v2.iss ($((Get-Item -LiteralPath $IssPath).Length) 字节)"

# ============================================================ 2. 版本一致性
# 版本号三处必须一致，否则 Sentry 上报的版本会与安装包名对不上。
Info '核验版本号一致性（.iss / DeepSync.dproj / DeepSync.Agent.dproj）...'
$issText = Get-Content -LiteralPath $IssPath -Raw
if ($issText -notmatch [regex]::Escape("#define AppVersion `"$Version`"")) {
    Fail ".iss 中的 #define AppVersion 不是 '$Version'"
} else {
    Ok ".iss AppVersion = $Version"
}

$dprojChecks = @(
    @{ File = 'DeepSync.dproj';       Label = 'DeepSync.exe' },
    @{ File = 'DeepSync.Agent.dproj'; Label = 'DeepSync.Agent.exe' }
)
foreach ($d in $dprojChecks) {
    $p = Join-Path $RepoRoot $d.File
    if (-not (Test-Path -LiteralPath $p)) { Fail "缺少 $($d.File)"; continue }
    $t = Get-Content -LiteralPath $p -Raw
    $fvHits = ([regex]::Matches($t, [regex]::Escape("FileVersion=$Version"))).Count
    $pvHits = ([regex]::Matches($t, [regex]::Escape("ProductVersion=$Version"))).Count
    if ($fvHits -eq 0) { Fail "$($d.File) 没有 FileVersion=$Version" }
    elseif ($pvHits -eq 0) { Fail "$($d.File) 没有 ProductVersion=$Version" }
    else { Ok ("{0,-24} FileVersion/ProductVersion 命中 {1}/{2} 处，均为 $Version" -f $d.Label, $fvHits, $pvHits) }
}

# package.ps1 的默认版本也必须跟上，否则便携包和安装包版本会分叉。
$pkgPath = Join-Path $RepoRoot 'scripts\package.ps1'
if (Test-Path -LiteralPath $pkgPath) {
    $pkgText = Get-Content -LiteralPath $pkgPath -Raw
    if ($pkgText -match "\[string\]\`$Version\s*=\s*'([^']+)'") {
        if ($Matches[1] -ne $Version) {
            Fail "scripts\package.ps1 默认版本是 '$($Matches[1])'，与本脚本的 '$Version' 不一致"
        } else {
            Ok "scripts\package.ps1 默认版本 = $Version"
        }
    } else {
        Warn 'scripts\package.ps1 中未匹配到 $Version 默认值，跳过该项（不影响安装脚本本身）。'
    }
}

# 服务名必须与运维脚本一致，否则安装出来的服务和手工装的会是两个。
$svcScript = Join-Path $RepoRoot 'scripts\install-agent-service.ps1'
$svcNameIss = if ($issText -match '#define ServiceName\s+"([^"]+)"') { $Matches[1] } else { '' }
if (-not $svcNameIss) {
    Fail '.iss 中未找到 #define ServiceName'
} elseif (Test-Path -LiteralPath $svcScript) {
    $svcText = Get-Content -LiteralPath $svcScript -Raw
    if ($svcText -match "\[string\]\`$ServiceName\s*=\s*'([^']+)'") {
        if ($Matches[1] -ne $svcNameIss) {
            Fail "服务名不一致：.iss='$svcNameIss' vs install-agent-service.ps1='$($Matches[1])'"
        } else {
            Ok "服务名一致: $svcNameIss"
        }
    } else {
        Warn 'install-agent-service.ps1 中未匹配到 $ServiceName 默认值，跳过该项。'
    }
}

# ============================================================ 3. 便携包与暂存目录
Info '准备暂存目录（从便携包解包）...'
if (Test-Path -LiteralPath $ZipPath) {
    if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
    New-Item -ItemType Directory -Path $StageDir -Force | Out-Null
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $StageDir -Force
    Ok "已从 $([System.IO.Path]::GetFileName($ZipPath)) 解包到 dist\installer-stage\DeepSync"
} else {
    Warn "便携包不存在: dist\$([System.IO.Path]::GetFileName($ZipPath))"
    Warn '跳过解包。若已手工准备 StageDir，可继续进行静态核验。'
    $notes.Add("便携包缺失，未执行解包：$ZipPath")
}

# ============================================================ 4. 白名单对齐
# package.ps1 的白名单是"哪些文件该进包"的唯一真源。这里反向核对：
# .iss 声明的每个 [Files] Source 都必须能在 StageDir 找到（除非允许缺失）。
Info '核验 [Files] 段与 StageDir 的实际内容...'
$requiredRel = @(
    'DeepSync.exe',
    'DeepSync.Agent.exe',
    'sk4d.dll',
    'syncthing\syncthing.exe',
    'README-portable.txt',
    'scripts\install-agent-service.ps1',
    'scripts\uninstall-agent-service.ps1'
)
if (Test-Path -LiteralPath $StageDir) {
    foreach ($rel in $requiredRel) {
        $p = Join-Path $StageDir $rel
        if (-not (Test-Path -LiteralPath $p)) {
            Fail "StageDir 缺少必需文件: $rel"
        } else {
            Ok ("{0,-38} {1,12:N0} bytes" -f $rel, (Get-Item -LiteralPath $p).Length)
        }
    }
    $langDir = Join-Path $StageDir 'langs'
    $iniCount = if (Test-Path -LiteralPath $langDir) {
        (Get-ChildItem -LiteralPath $langDir -Filter '*.ini' -File).Count
    } else { 0 }
    if ($iniCount -eq 0) {
        Fail 'StageDir 缺少 langs\*.ini —— 首启动会渲染裸键名'
    } else {
        Ok "langs\*.ini 共 $iniCount 个语言包"
    }

    # 反向断言：不该在安装源里的东西确实不在。
    $forbidden = Get-ChildItem -LiteralPath $StageDir -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -in @('root.txt') -or $_.Extension -in @('.dcu', '.rsm', '.map', '.db', '.bak', '.log') }
    if ($forbidden) {
        foreach ($f in $forbidden) { Fail "StageDir 出现禁止夹带的文件: $($f.FullName)" }
    } else {
        Ok 'StageDir 无 root.txt / *.db / *.dcu / *.rsm / *.log / *.bak'
    }
} else {
    Warn "StageDir 不存在，跳过文件级核验：$StageDir"
    $notes.Add('StageDir 不存在，未执行 [Files] 文件存在性核验。')
}

# ============================================================ 5. [Files] 声明与白名单的静态比对
# 即使 StageDir 缺失，也能核验 .iss 声明的源是否只落在白名单里。
Info '静态比对 .iss [Files] 段与 package.ps1 白名单...'
$sourceMatches = [regex]::Matches($issText, 'Source:\s*"\{#StageDir\}\\([^"]+)"')
if ($sourceMatches.Count -eq 0) {
    Fail '.iss 的 [Files] 段没有解析到任何 Source 条目'
} else {
    Info ("解析到 {0} 个 [Files] Source 条目" -f $sourceMatches.Count)
    # 允许的源：白名单里的四类 + 两个运维脚本。
    $allowedPrefixes = @('DeepSync.exe', 'DeepSync.Agent.exe', 'sk4d.dll',
                         'syncthing\', 'langs\', 'README-portable.txt',
                         'scripts\install-agent-service.ps1',
                         'scripts\uninstall-agent-service.ps1')
    $bad = 0
    foreach ($m in $sourceMatches) {
        $rel = $m.Groups[1].Value
        $hit = $false
        foreach ($a in $allowedPrefixes) {
            if ($rel -eq $a -or ($a.EndsWith('\') -and $rel.StartsWith($a))) { $hit = $true; break }
        }
        if (-not $hit) { Fail "[Files] 声明了白名单外的源: $rel"; $bad++ }
    }
    if ($bad -eq 0) { Ok '所有 [Files] Source 均落在白名单内' }
}

# ============================================================ 6. 编译或静态核验
Write-Host ''
Write-Host '--------------------------------------------------------------------'

$isccResolved = ''
if (-not $StaticOnly) {
    if ($IsccPath) {
        if (Test-Path -LiteralPath $IsccPath) { $isccResolved = (Resolve-Path $IsccPath).Path }
        else { Warn "-IsccPath 指向的文件不存在: $IsccPath" }
    }
    if (-not $isccResolved) {
        $cmd = Get-Command 'ISCC.exe' -ErrorAction SilentlyContinue
        if ($cmd) { $isccResolved = $cmd.Source }
    }
    if (-not $isccResolved) {
        $candidates = @(
            'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
            'C:\Program Files\Inno Setup 6\ISCC.exe',
            'C:\Program Files (x86)\Inno Setup 5\ISCC.exe'
        )
        foreach ($c in $candidates) {
            if (Test-Path -LiteralPath $c) { $isccResolved = $c; break }
        }
    }
}

if ($StaticOnly) {
    Warn '按 -StaticOnly 要求跳过编译。以下仅为静态核验结论，不代表编译通过。'
} elseif (-not $isccResolved) {
    Warn '未找到 ISCC.exe（Inno Setup 编译器）。本次**未编译**，安装包未生成。'
    Warn '已尝试：-IsccPath、PATH、以及 Inno Setup 6 的两个标准安装目录。'
    $notes.Add('ISCC.exe 不存在，未执行真实编译。安装包未生成。')
} else {
    Info "使用编译器: $isccResolved"
    $isccVer = (Get-Item -LiteralPath $isccResolved).VersionInfo.FileVersion
    Info "编译器版本: $isccVer"

    if (-not (Test-Path -LiteralPath $StageDir)) {
        Fail 'StageDir 不存在，无法编译。请先跑 scripts\package.ps1 生成便携包。'
    } else {
        if (Test-Path -LiteralPath $SetupPath) { Remove-Item -LiteralPath $SetupPath -Force }
        $logPath = Join-Path $DistDir ("installer-build-$Version.log")
        Info "编译中（日志: $logPath）..."
        $isccArgs = @(
            "/DStageDir=$StageDir",
            "/DAppVersion=$Version",
            "/Qp",
            "/O$DistDir",
            "/F$("DeepSync-$Version-win64-setup")",
            $IssPath
        )
        & $isccResolved @isccArgs *>&1 | Tee-Object -FilePath $logPath
        $isccExit = $LASTEXITCODE
        if ($isccExit -ne 0) {
            Fail "ISCC 编译失败，退出码 $isccExit（日志: $logPath）"
        } elseif (-not (Test-Path -LiteralPath $SetupPath)) {
            Fail "ISCC 退出码为 0 但产物不存在: $SetupPath"
        } else {
            $hash = (Get-FileHash -LiteralPath $SetupPath -Algorithm SHA256).Hash
            $sizeMB = [math]::Round(((Get-Item -LiteralPath $SetupPath).Length / 1MB), 1)
            Ok "编译通过: dist\$SetupName ($sizeMB MB)"
            Ok "SHA-256: $hash"
            $notes.Add("安装包: dist\$SetupName ($sizeMB MB) SHA-256=$hash")
            $notes.Add("编译日志: dist\installer-build-$Version.log (ISCC $isccVer)")

            # 产物核验：签名状态如实记录，不断言已签名。
            $sig = Get-AuthenticodeSignature -LiteralPath $SetupPath
            Info "数字签名状态: $($sig.Status)（发布流水线负责签名，本脚本不断言）"
            $notes.Add("安装包签名状态: $($sig.Status)")
        }
    }
}

# ============================================================ 7. 结论
Write-Host ''
Write-Host '===================================================================='
if ($problems.Count -gt 0) {
    Write-Host ('静态核验/编译发现 {0} 个问题：' -f $problems.Count) -ForegroundColor Red
    foreach ($p in $problems) { Write-Host "  - $p" -ForegroundColor Red }
    Write-Host ''
    Write-Host '结论：不通过。' -ForegroundColor Red
    exit 1
}

Write-Host '全部检查通过。' -ForegroundColor Green
if ($notes.Count -gt 0) {
    Write-Host ''
    Write-Host '记录：' -ForegroundColor Yellow
    foreach ($n in $notes) { Write-Host "  - $n" -ForegroundColor Yellow }
}
Write-Host '===================================================================='
exit 0
