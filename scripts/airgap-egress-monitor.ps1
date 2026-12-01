<#
.SYNOPSIS
  Air-Gap 零外联验收：事件级 TCP/UDP 目的地址抓包与审计。

.DESCRIPTION
  使用 Windows 内置 pktmon 捕获指定时长（默认 180 秒）的 TCP/UDP 事件，
  转换为文本后提取目的地址，按私网/公网分类并输出证据文件。
  脚本只做抓包与审计，不修改任何网络配置；运行需管理员权限。

.PARAMETER OutputDir
  证据输出目录（必填）。写入 pktmon ETL、转换文本、目的地址清单与判定摘要。

.PARAMETER DurationSeconds
  抓包时长，默认 180 秒（验收下限）。

.PARAMETER AnalyzeOnly
  只分析已有的 pktmon 文本证据，不启动抓包。

.PARAMETER InputText
  AnalyzeOnly 模式下的 pktmon etl2txt 输出路径。

.PARAMETER FailOnPublicEgress
  发现公网目的地址时以退出码 2 结束，供验收流水线直接判失败。

.NOTES
  退出码：0 无公网目的地址；1 参数/工具错误；2 发现公网目的地址。
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $false)]
  [string]$OutputDir,

  [ValidateRange(1, 86400)]
  [int]$DurationSeconds = 180,

  [switch]$AnalyzeOnly,

  [string]$InputText,

  [switch]$FailOnPublicEgress
)

$ErrorActionPreference = 'Stop'

function Split-Endpoint {
  param([string]$Token)
  if ($Token -match '^\[(?<h>[0-9A-Fa-f:]+)\]:(?<p>\d+)$') {
    return @{ Host = $matches['h']; Port = [int]$matches['p'] }
  }
  if ($Token -match '^(?<h>\d{1,3}(?:\.\d{1,3}){3}):(?<p>\d+)$') {
    return @{ Host = $matches['h']; Port = [int]$matches['p'] }
  }
  if ($Token -match '^(?<h>[0-9A-Fa-f:]+):(?<p>\d+)$') {
    return @{ Host = $matches['h']; Port = [int]$matches['p'] }
  }
  return $null
}

function Test-PrivateHost {
  param([string]$HostText)
  if ([string]::IsNullOrWhiteSpace($HostText)) { return $false }
  if ($HostText -eq 'localhost') { return $true }

  $address = $null
  if (-not [System.Net.IPAddress]::TryParse($HostText, [ref]$address)) {
    return $false
  }

  if ($address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
    $b = $address.GetAddressBytes()
    if ($b[0] -eq 10) { return $true }
    if ($b[0] -eq 127) { return $true }
    if ($b[0] -eq 169 -and $b[1] -eq 254) { return $true }
    if ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) { return $true }
    if ($b[0] -eq 192 -and $b[1] -eq 168) { return $true }
    return $false
  }

  if ($address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
    $b = $address.GetAddressBytes()
    $isLoopback = $true
    for ($i = 0; $i -lt 15; $i++) {
      if ($b[$i] -ne 0) { $isLoopback = $false; break }
    }
    if ($isLoopback -and $b[15] -eq 1) { return $true }
    if (($b[0] -band 0xFE) -eq 0xFC) { return $true }
    if ($b[0] -eq 0xFE -and ($b[1] -band 0xC0) -eq 0x80) { return $true }
    return $false
  }

  return $false
}

function Get-EgressEvents {
  param([string]$TextPath)

  $events = New-Object System.Collections.Generic.List[object]
  $unparsed = 0
  foreach ($line in [System.IO.File]::ReadLines($TextPath)) {
    if ($line -notmatch '\b(TCP|UDP)\b') { continue }
    $proto = $matches[1].ToUpperInvariant()

    $pair = [regex]::Match($line, '(?<a>\S+)\s*>\s*(?<b>\S+)')
    if (-not $pair.Success) { $unparsed++; continue }

    $dst = Split-Endpoint $pair.Groups['b'].Value
    $src = Split-Endpoint $pair.Groups['a'].Value
    if ($null -eq $dst -or $null -eq $src) { $unparsed++; continue }

    $events.Add([pscustomobject]@{
      Protocol = $proto
      Source   = $src.Host + ':' + $src.Port
      Dest     = $dst.Host + ':' + $dst.Port
      DestHost = $dst.Host
      DestPort = $dst.Port
      Private  = (Test-PrivateHost $dst.Host)
    })
  }

  return @{ Events = $events; Unparsed = $unparsed }
}

function Write-Evidence {
  param(
    [string]$OutDir,
    [object]$Analysis
  )

  $events = $Analysis.Events
  $summary = @()
  $summary += 'protocol,dest,count,private'
  $publicDests = New-Object System.Collections.Generic.List[string]

  foreach ($group in ($events | Group-Object -Property Protocol, Dest | Sort-Object Name)) {
    $first = $group.Group[0]
    $summary += ('{0},{1},{2},{3}' -f $first.Protocol, $first.Dest, $group.Count, $first.Private)
    if (-not $first.Private -and -not $publicDests.Contains($first.Dest)) {
      $publicDests.Add($first.Dest)
    }
  }

  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-destinations.csv'), $summary, [System.Text.Encoding]::UTF8)

  $publicLines = @()
  if ($publicDests.Count -gt 0) {
    $publicLines += $publicDests | Sort-Object
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-public.txt'), $publicLines, [System.Text.Encoding]::UTF8)

  $verdict = @(
    ('captured_at=' + (Get-Date).ToString('o')),
    ('events=' + $events.Count),
    ('unparsed_lines=' + $Analysis.Unparsed),
    ('public_destinations=' + $publicDests.Count),
    ('verdict=' + $(if ($publicDests.Count -eq 0) { 'NO_PUBLIC_EGRESS' } else { 'PUBLIC_EGRESS_FOUND' }))
  )
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-verdict.txt'), $verdict, [System.Text.Encoding]::UTF8)

  return $publicDests
}

if ($AnalyzeOnly) {
  if ([string]::IsNullOrWhiteSpace($InputText) -or -not (Test-Path -LiteralPath $InputText)) {
    Write-Error 'AnalyzeOnly requires -InputText pointing at an existing pktmon text file.'
    exit 1
  }
  if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    Write-Error 'AnalyzeOnly requires -OutputDir.'
    exit 1
  }
  New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
  $analysis = Get-EgressEvents -TextPath $InputText
  $public = Write-Evidence -OutDir $OutputDir -Analysis $analysis
  Write-Host ("Events: {0}; public destinations: {1}" -f $analysis.Events.Count, $public.Count)
  if ($public.Count -gt 0 -and $FailOnPublicEgress) { exit 2 }
  exit 0
}

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  Write-Error 'pktmon requires an elevated shell. Re-run from an Administrator prompt.'
  exit 1
}
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
  Write-Error '-OutputDir is required for capture mode.'
  exit 1
}
if (-not (Get-Command pktmon.exe -ErrorAction SilentlyContinue)) {
  Write-Error 'pktmon.exe not found. Windows 10 1809+ is required.'
  exit 1
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$etlPath = Join-Path $OutputDir 'egress-capture.etl'
$textPath = Join-Path $OutputDir 'egress-capture.txt'

& pktmon.exe stop | Out-Null
& pktmon.exe filter remove | Out-Null

$syncthingAtStart = @(Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue).Count
& pktmon.exe start --capture --comp nics --pkt-size 128 --file $etlPath | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon start failed; capture window not established.'
  exit 1
}

Write-Host ("Capturing TCP/UDP events for {0} seconds; syncthing processes: {1}" -f $DurationSeconds, $syncthingAtStart)
Start-Sleep -Seconds $DurationSeconds

& pktmon.exe stop | Out-Null
$syncthingAtEnd = @(Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue).Count

& pktmon.exe etl2txt $etlPath | Out-File -FilePath $textPath -Encoding utf8
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon etl2txt failed; raw ETL retained but no text evidence.'
  exit 1
}

$analysis = Get-EgressEvents -TextPath $textPath
$public = Write-Evidence -OutDir $OutputDir -Analysis $analysis

Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_start=' + $syncthingAtStart)
Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_end=' + $syncthingAtEnd)

Write-Host ("Events: {0}; public destinations: {1}; evidence: {2}" -f $analysis.Events.Count, $public.Count, $OutputDir)
if ($public.Count -gt 0 -and $FailOnPublicEgress) { exit 2 }
exit 0
