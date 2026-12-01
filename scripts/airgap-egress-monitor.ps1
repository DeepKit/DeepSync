<#
.SYNOPSIS
  Air-Gap 零外联验收：事件级 TCP/UDP 出向目的地址抓包、进程归属与证据充分性判定。

.DESCRIPTION
  使用 Windows 内置 pktmon 捕获指定时长（默认 180 秒）的 TCP/UDP 事件，
  转换为文本后按方向（Tx=出向）析出外联事件，按私网/公网分类，并用
  Get-NetTCPConnection/Get-NetUDPEndpoint 采样把本地端口归属到进程。
  只有同时满足「抓包非空」「无解析失败」「出向事件全部可归属」
  「窗口内存在可识别的内网同步流量」时，才判定 NO_PUBLIC_EGRESS；
  任一条件不满足即判定 INSUFFICIENT_EVIDENCE（证据不足），不允许把
  空抓包或无法归属的流量当作零外联证据。
  脚本只做抓包与审计，不修改任何网络配置；运行需管理员权限。

.PARAMETER OutputDir
  证据输出目录（必填）。写入 pktmon ETL、转换文本、目的地址清单、
  进程归属表与判定摘要。

.PARAMETER DurationSeconds
  抓包时长，默认 180 秒（验收下限）。

.PARAMETER AnalyzeOnly
  只分析已有的 pktmon 文本证据，不启动抓包。

.PARAMETER InputText
  AnalyzeOnly 模式下的 pktmon etl2txt 输出路径。

.PARAMETER AttributionCsv
  AnalyzeOnly 模式下的进程归属表（capture 模式写出的 egress-attribution.csv）。
  不提供时所有出向事件按不可归属处理，判定 INSUFFICIENT_EVIDENCE。

.PARAMETER SyncProcessNames
  内网同步进程名（不含 .exe，大小写不敏感），默认 syncthing 与 DeepSync.Agent。

.NOTES
  退出码：0 证据充分且无公网目的地址；1 参数/工具错误；
  2 发现公网目的地址；3 证据不足（空抓包/解析失败/存在无法归属的出向流量/
  窗口内无可识别的内网同步流量）。
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $false)]
  [string]$OutputDir,

  [ValidateRange(1, 86400)]
  [int]$DurationSeconds = 180,

  [switch]$AnalyzeOnly,

  [string]$InputText,

  [string]$AttributionCsv,

  [string[]]$SyncProcessNames = @('syncthing', 'DeepSync.Agent')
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

  # pktmon etl2txt 行格式：<index>\tTx|Rx\tIPv4|IPv6\tTCP|UDP\t<src> > <dst>
  # 只接受该格式的行；含 TCP/UDP 但结构不符的行计入解析失败，不得静默丢弃。
  $pattern = '^\s*(?<idx>\d+)\s+(?<dir>Tx|Rx)\s+(?<fam>IPv4|IPv6)\s+(?<proto>TCP|UDP)\s+(?<a>\S+)\s*>\s*(?<b>\S+)\s*$'
  $events = New-Object System.Collections.Generic.List[object]
  $unparsed = 0
  $protocolLines = 0
  foreach ($line in [System.IO.File]::ReadLines($TextPath)) {
    if ($line -notmatch '\b(TCP|UDP)\b') { continue }
    $protocolLines++
    $m = [regex]::Match($line, $pattern)
    if (-not $m.Success) { $unparsed++; continue }

    $src = Split-Endpoint $m.Groups['a'].Value
    $dst = Split-Endpoint $m.Groups['b'].Value
    if ($null -eq $dst -or $null -eq $src) { $unparsed++; continue }

    $events.Add([pscustomobject]@{
      Protocol   = $m.Groups['proto'].Value.ToUpperInvariant()
      Direction  = $m.Groups['dir'].Value
      Source     = $src.Host + ':' + $src.Port
      SourcePort = $src.Port
      Dest       = $dst.Host + ':' + $dst.Port
      DestHost   = $dst.Host
      DestPort   = $dst.Port
      Private    = (Test-PrivateHost $dst.Host)
      Process    = ''
    })
  }

  return @{ Events = $events; Unparsed = $unparsed; ProtocolLines = $protocolLines }
}

function Test-SyncProcessName {
  param([string]$Name, [string[]]$Names)
  if ($Name -eq '') { return $false }
  foreach ($candidate in $Names) {
    if ($Name -ieq $candidate) { return $true }
  }
  return $false
}

function Get-SocketOwnerName {
  param([int]$OwnerPid)
  if ($OwnerPid -le 0) { return '' }
  if ($script:ProcessNameCache.ContainsKey($OwnerPid)) {
    return $script:ProcessNameCache[$OwnerPid]
  }
  $name = ''
  try { $name = (Get-Process -Id $OwnerPid -ErrorAction Stop).ProcessName } catch { $name = '' }
  $script:ProcessNameCache[$OwnerPid] = $name
  return $name
}

# 本地端口 -> 进程名。TCP 客户端临时端口与 UDP 端点都能命中；同一端口在不同
# 地址间复用极少，取先到者即可，冲突不影响「是否公网」判定，只影响归属展示。
function Add-SocketSnapshot {
  param([hashtable]$Map)

  foreach ($conn in @(Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
    $key = 'TCP:' + $conn.LocalPort
    if ($Map.ContainsKey($key)) { continue }
    $name = Get-SocketOwnerName ([int]$conn.OwningProcess)
    if ($name -ne '') { $Map[$key] = $name }
  }
  foreach ($ep in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) {
    $key = 'UDP:' + $ep.LocalPort
    if ($Map.ContainsKey($key)) { continue }
    $name = Get-SocketOwnerName ([int]$ep.OwningProcess)
    if ($name -ne '') { $Map[$key] = $name }
  }
}

function Read-AttributionMap {
  param([string]$Path)
  $map = @{}
  if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
    return $map
  }
  $lines = [System.IO.File]::ReadAllLines($Path)
  for ($i = 1; $i -lt $lines.Length; $i++) {
    $cells = $lines[$i].Split(',')
    if ($cells.Length -lt 3) { continue }
    $map[$cells[0] + ':' + $cells[1]] = $cells[2]
  }
  return $map
}

function Write-AttributionMap {
  param([string]$OutDir, [hashtable]$Map)
  $lines = @()
  $lines += 'protocol,local_port,process'
  foreach ($key in ($Map.Keys | Sort-Object)) {
    $parts = $key.Split(':')
    $lines += ('{0},{1},{2}' -f $parts[0], $parts[1], $Map[$key])
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-attribution.csv'), $lines, [System.Text.Encoding]::UTF8)
}

function Add-Attribution {
  param([object]$Analysis, [hashtable]$Map)
  foreach ($evt in $Analysis.Events) {
    $key = $evt.Protocol + ':' + $evt.SourcePort
    if ($Map.ContainsKey($key)) { $evt.Process = $Map[$key] }
  }
}

function Write-Evidence {
  param(
    [string]$OutDir,
    [object]$Analysis,
    [string[]]$SyncNames,
    [string]$CaptureMode
  )

  $outbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Tx' })
  $inbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Rx' })
  $unattributable = @($outbound | Where-Object { $_.Process -eq '' })

  $summary = @()
  $summary += 'protocol,direction,dest,process,count,private'
  $publicDests = New-Object System.Collections.Generic.List[string]

  foreach ($group in ($Analysis.Events | Group-Object -Property Protocol, Direction, Dest, Process | Sort-Object Name)) {
    $first = $group.Group[0]
    $processText = $first.Process
    if ($processText -eq '') {
      if ($first.Direction -eq 'Rx') { $processText = '(inbound)' } else { $processText = '(unattributable)' }
    }
    $summary += ('{0},{1},{2},{3},{4},{5}' -f $first.Protocol, $first.Direction, $first.Dest,
      $processText, $group.Count, $first.Private)
    if ($first.Direction -eq 'Tx' -and -not $first.Private -and -not $publicDests.Contains($first.Dest)) {
      $publicDests.Add($first.Dest)
    }
  }

  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-destinations.csv'), $summary, [System.Text.Encoding]::UTF8)

  $publicLines = @()
  if ($publicDests.Count -gt 0) {
    $publicLines += $publicDests | Sort-Object
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-public.txt'), $publicLines, [System.Text.Encoding]::UTF8)

  $unattributableLines = @()
  if ($unattributable.Count -gt 0) {
    $unattributableLines += 'protocol,local,dest'
    $unattributableLines += ($unattributable | Sort-Object Protocol, Source, Dest -Unique |
      ForEach-Object { '{0},{1},{2}' -f $_.Protocol, $_.Source, $_.Dest })
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-unattributable.txt'), $unattributableLines, [System.Text.Encoding]::UTF8)

  $syncIntranet = @($outbound | Where-Object {
    $_.Private -and (Test-SyncProcessName -Name $_.Process -Names $SyncNames)
  })

  $reasons = New-Object System.Collections.Generic.List[string]
  if ($Analysis.ProtocolLines -eq 0) { $reasons.Add('empty_capture') }
  if ($Analysis.Unparsed -gt 0) { $reasons.Add('parse_failures') }
  if ($outbound.Count -eq 0) { $reasons.Add('no_outbound_events') }
  if ($unattributable.Count -gt 0) { $reasons.Add('unattributable_outbound_traffic') }
  if ($syncIntranet.Count -eq 0) { $reasons.Add('no_identifiable_intranet_sync_traffic') }

  if ($publicDests.Count -gt 0) {
    $verdict = 'PUBLIC_EGRESS_FOUND'
  } elseif ($reasons.Count -gt 0) {
    $verdict = 'INSUFFICIENT_EVIDENCE'
  } else {
    $verdict = 'NO_PUBLIC_EGRESS'
  }

  $verdictLines = @(
    ('captured_at=' + (Get-Date).ToString('o')),
    ('capture_mode=' + $CaptureMode),
    ('events_total=' + $Analysis.Events.Count),
    ('outbound_events=' + $outbound.Count),
    ('inbound_events=' + $inbound.Count),
    ('unparsed_lines=' + $Analysis.Unparsed),
    ('unattributable_outbound=' + $unattributable.Count),
    ('sync_intranet_events=' + $syncIntranet.Count),
    ('public_destinations=' + $publicDests.Count),
    ('verdict=' + $verdict),
    ('reasons=' + (($reasons | Sort-Object) -join ';'))
  )
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-verdict.txt'), $verdictLines, [System.Text.Encoding]::UTF8)

  return @{ PublicDests = $publicDests; Verdict = $verdict }
}

$script:ProcessNameCache = @{}

function Get-VerdictExitCode {
  param([string]$Verdict)
  if ($Verdict -eq 'PUBLIC_EGRESS_FOUND') { return 2 }
  if ($Verdict -eq 'INSUFFICIENT_EVIDENCE') { return 3 }
  return 0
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
  Add-Attribution -Analysis $analysis -Map (Read-AttributionMap -Path $AttributionCsv)
  $result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames -CaptureMode 'analyze'
  Write-Host ("Events: {0}; outbound: {1}; public destinations: {2}; verdict: {3}" -f
    $analysis.Events.Count, @($analysis.Events | Where-Object { $_.Direction -eq 'Tx' }).Count,
    $result.PublicDests.Count, $result.Verdict)
  exit (Get-VerdictExitCode $result.Verdict)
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

# 抓包窗口内持续采样本地端口归属；同步连接是长连接，采样周期即可覆盖。
$attribution = @{}
$captureDeadline = (Get-Date).AddSeconds($DurationSeconds)
while ((Get-Date) -lt $captureDeadline) {
  Add-SocketSnapshot -Map $attribution
  Start-Sleep -Seconds 5
}

& pktmon.exe stop | Out-Null
$syncthingAtEnd = @(Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue).Count

& pktmon.exe etl2txt $etlPath | Out-File -FilePath $textPath -Encoding utf8
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon etl2txt failed; raw ETL retained but no text evidence.'
  exit 1
}

Write-AttributionMap -OutDir $OutputDir -Map $attribution

$analysis = Get-EgressEvents -TextPath $textPath
foreach ($evt in $analysis.Events) {
  $key = $evt.Protocol + ':' + $evt.SourcePort
  if ($attribution.ContainsKey($key)) { $evt.Process = $attribution[$key] }
}
$result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames -CaptureMode 'capture'

Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_start=' + $syncthingAtStart)
Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_end=' + $syncthingAtEnd)

Write-Host ("Events: {0}; public destinations: {1}; verdict: {2}; evidence: {3}" -f
  $analysis.Events.Count, $result.PublicDests.Count, $result.Verdict, $OutputDir)
exit (Get-VerdictExitCode $result.Verdict)
