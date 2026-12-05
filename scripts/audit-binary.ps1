<#
.SYNOPSIS
    对 Release 二进制做诊断标记审计与 PE .debug 节核验。

.DESCRIPTION
    两件事，分开报，不合并成一个含糊的"通过"：

      1. PE .debug 节是否存在。Release 链接器不产出该节，Debug 会产出。
         这是区分 Release/Debug 最硬的判据，比文件大小可靠。

      2. 二进制里是否残留调试/诊断字符串。Release 包一旦带上这些，
         轻则体积膨胀、泄漏内部路径，重则让排查者误以为是内部构建。
         检索的是"只该出现在 Debug 或临时脚手架里"的标记。

    注意：Delphi Release 仍会保留 RTTI 与单元名（如 uTaskManager.pas），
    那是运行时类型信息，不是诊断脚手架，不列入告警。
#>
[CmdletBinding()]
param(
    [string[]]$Targets = @('bin\DeepSync.exe', 'bin\DeepSync.Agent.exe'),
    [string]$OutLog = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ScriptDir = $PSScriptRoot
$RepoRoot  = (Resolve-Path (Join-Path $ScriptDir '..')).Path

function Test-PeHasDebugSection([string]$Path) {
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        if ($br.ReadUInt16() -ne 0x5A4D) { return $null }                # 'MZ'
        $fs.Seek(0x3C, [System.IO.SeekOrigin]::Begin) | Out-Null
        $peOffset = $br.ReadUInt32()
        $fs.Seek($peOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
        if ($br.ReadUInt32() -ne 0x00004550) { return $null }            # 'PE\0\0'
        $br.ReadUInt16() | Out-Null                                      # Machine
        $numberOfSections = $br.ReadUInt16()
        $br.ReadUInt32() | Out-Null                                      # TimeDateStamp
        $br.ReadUInt32() | Out-Null                                      # PointerToSymbolTable
        $br.ReadUInt32() | Out-Null                                      # NumberOfSymbols
        $sizeOfOptionalHeader = $br.ReadUInt16()
        $br.ReadUInt16() | Out-Null                                      # Characteristics
        $fs.Seek($sizeOfOptionalHeader, [System.IO.SeekOrigin]::Current) | Out-Null
        for ($i = 0; $i -lt $numberOfSections; $i++) {
            $name = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(8)).TrimEnd([char]0)
            if ($name -eq '.debug') { return $true }
            $fs.Seek(32, [System.IO.SeekOrigin]::Current) | Out-Null
        }
        return $false
    } finally {
        $fs.Dispose()
    }
}

$lines = New-Object System.Collections.Generic.List[string]
function Emit([string]$s) { $script:lines.Add($s); Write-Host $s }

$problems = 0

Emit "DeepSync 二进制品审计"
Emit ("仓库根: {0}" -f $RepoRoot)
Emit ("时间: {0:yyyy-MM-dd HH:mm:ss}" -f (Get-Date))
Emit ''

foreach ($rel in $Targets) {
    $p = Join-Path $RepoRoot $rel
    Emit ("================================================================")
    Emit ("目标: {0}" -f $rel)
    if (-not (Test-Path -LiteralPath $p)) {
        Emit ("  [FAIL] 文件不存在")
        $problems++
        continue
    }
    $fi = Get-Item -LiteralPath $p
    $vi = $fi.VersionInfo
    $fv = '{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart
    Emit ("  大小        : {0:N0} 字节 ({1:N1} MB)" -f $fi.Length, ($fi.Length / 1MB))
    Emit ("  修改时间    : {0:yyyy-MM-dd HH:mm:ss}" -f $fi.LastWriteTime)
    Emit ("  文件版本    : {0}" -f $fv)
    Emit ("  产品版本    : {0}" -f $vi.ProductVersion)
    Emit ("  产品名      : {0}" -f $vi.ProductName)

    if ($fv -ne '2.0.0.0') {
        Emit ("  [FAIL] 文件版本不是 2.0.0.0")
        $problems++
    } else {
        Emit ("  [ OK ] 文件版本 = 2.0.0.0")
    }

    $hasDebug = Test-PeHasDebugSection $p
    if ($null -eq $hasDebug) {
        Emit ("  [FAIL] 不是有效的 PE 文件，无法判定构建配置")
        $problems++
    } elseif ($hasDebug) {
        Emit ("  [FAIL] 存在 PE .debug 节 —— 这是 Debug 构建，不能作为发布产物")
        $problems++
    } else {
        Emit ("  [ OK ] 无 PE .debug 节（Release 构建）")
    }

    # ---- 诊断标记检索
    # 逐条说明为什么这条要查，避免以后有人觉得多余就删掉。
    $markers = @(
        @{ Pat = 'GDiagnosticTrace'; Why = '自定义诊断追踪开关，不应进发布版' },
        @{ Pat = 'DEBUG_BUILD_BANNER'; Why = '构建横幅常量，只应在 Debug 出现' },
        @{ Pat = 'OutputDebugString'; Why = 'Delphi RTL 内部会带，命中属正常，仅记录不判失败' },
        @{ Pat = 'D:\_Progs\'; Why = '开发者本机绝对路径泄漏，会暴露构建机目录结构' },
        @{ Pat = 'probe_'; Why = '临时探针脚手架命名前缀' },
        @{ Pat = 'TO-DO-DIAG'; Why = '临时诊断标记' }
    )
    Emit ("  诊断标记检索（{0} 条）:" -f $markers.Count)
    $bytes = [System.IO.File]::ReadAllBytes($p)
    $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
    $utf16 = [System.Text.Encoding]::Unicode.GetString($bytes)
    foreach ($m in $markers) {
        $inA = $ascii.IndexOf($m.Pat, [System.StringComparison]::Ordinal) -ge 0
        $inU = (-not $inA) -and ($utf16.IndexOf($m.Pat, [System.StringComparison]::Ordinal) -ge 0)
        $found = $inA -or $inU
        $where = if ($inA) { 'ASCII' } elseif ($inU) { 'UTF-16' } else { '' }
        if (-not $found) {
            Emit ("    [ OK ] {0,-24} 未出现  ({1})" -f $m.Pat, $m.Why)
        } elseif ($m.Pat -eq 'OutputDebugString') {
            Emit ("    [NOTE] {0,-24} 出现于 {1}  ({2})" -f $m.Pat, $where, $m.Why)
        } elseif ($m.Pat -eq 'D:\_Progs\') {
            Emit ("    [WARN] {0,-24} 出现于 {1}  ({2})" -f $m.Pat, $where, $m.Why)
        } else {
            Emit ("    [FAIL] {0,-24} 出现于 {1}  ({2})" -f $m.Pat, $where, $m.Why)
            $problems++
        }
    }
    Emit ''
}

Emit ("================================================================")
if ($problems -gt 0) {
    Emit ("审计结论: 不通过（{0} 项问题）" -f $problems)
} else {
    Emit "审计结论: 通过（无 PE .debug 节，无诊断脚手架残留，版本号一致）"
}

if ($OutLog) {
    $lines -join [Environment]::NewLine | Set-Content -LiteralPath $OutLog -Encoding UTF8
}

if ($problems -gt 0) { exit 1 } else { exit 0 }
