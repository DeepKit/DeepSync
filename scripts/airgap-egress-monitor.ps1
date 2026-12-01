<#
.SYNOPSIS
  Air-Gap 零外联验收：事件级 TCP/UDP 出向目的地址抓包、进程归属与证据充分性判定。

.DESCRIPTION
  使用 Windows 内置 pktmon 捕获指定时长（默认 180 秒）的 TCP/UDP 事件，
  通过 pktmon etl2txt 转文本后解析，按方向（Tx=出向）析出外联事件，按私网/公网
  分类，并在抓包窗口内周期采样 Get-NetTCPConnection/Get-NetUDPEndpoint，
  把本地端口归属到进程。

  证据充分性的判定不再只看「没有公网地址」，只有以下条件全部成立才判
  NO_PUBLIC_EGRESS：抓包非空、无解析失败行、出向事件全部可归属（归属歧义
  视为不可归属）、窗口内存在可识别的内网同步流量、并且提供了一份窗口内的
  真实文件同步证明（两端 SHA-256 一致）。任一条件不满足即判
  INSUFFICIENT_EVIDENCE，不允许把空抓包、畸形行、归属歧义或「只有一次私网
  发包」当作零外联或同步证据。

  -FormatProbe 在抓包窗口内自建一条 127.0.0.1 TCP 连接，事后要求证据里出现
  指向该端口的 Tx 事件；用真实 Windows 上产生的 ETL/文本反向验证解析器能
  正确解析方向与目的地址。探针不在证据中出现即判 INSUFFICIENT_EVIDENCE。

  脚本只做抓包与审计，不修改任何网络配置；capture 模式需要管理员权限。

.PARAMETER OutputDir
  证据输出目录（必填）。写入 pktmon ETL、转换文本、目的地址清单、进程归属表、
  同步证明校验结果与判定摘要。

.PARAMETER DurationSeconds
  抓包时长，默认 180 秒（验收下限）。

.PARAMETER AnalyzeOnly
  只分析已有的 pktmon 文本证据，不启动抓包。

.PARAMETER InputText
  AnalyzeOnly 模式下的 pktmon etl2txt 输出路径。

.PARAMETER AttributionCsv
  进程归属表（capture 模式写出的 egress-attribution.csv，列为
  protocol,local_port,process,remote；remote 可空）。不提供时所有出向事件
  按不可归属处理，判定 INSUFFICIENT_EVIDENCE。

.PARAMETER SyncEvidence
  窗口内真实文件同步的证明 JSON，字段：source_path、target_path、
  source_sha256、target_sha256、size_bytes、started_at、completed_at（ISO 8601）。
  两端哈希必须一致且传输完成时间落在抓包窗口内，否则判 INSUFFICIENT_EVIDENCE。

.PARAMETER WindowStart
  抓包窗口起点（ISO 8601）。AnalyzeOnly 模式校验证明时间窗口时使用；
  capture 模式使用实际抓包时间，忽略该参数。

.PARAMETER WindowEnd
  抓包窗口终点（ISO 8601），语义同 WindowStart。

.PARAMETER FormatProbe
  启用解析格式探针。capture 模式在抓包窗口内自建 127.0.0.1 TCP 连接；
  AnalyzeOnly 模式只校验已有证据里是否出现指向 -ProbePort 的 Tx 事件。

.PARAMETER ProbePort
  探针端口。AnalyzeOnly + FormatProbe 时必填；capture 模式留空则随机取端口。

.PARAMETER CaptureComponents
  传给 pktmon --comp 的组件列表，默认 nics。需要抓本机回环流量（例如同一台
  机器上的双实例同步）时传 nics,loopback。

.PARAMETER SyncProcessNames
  内网同步进程名（不含 .exe，大小写不敏感），默认 syncthing 与 DeepSync.Agent。

.NOTES
  退出码：0 证据充分且无公网目的地址；1 参数/工具错误；
  2 发现公网目的地址；3 证据不足（空抓包/解析失败/存在无法归属或归属歧义的
  出向流量/窗口内无可识别的内网同步流量/无窗口内同步证明/格式探针未命中）。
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

  [string]$SyncEvidence,

  [string]$WindowStart,

  [string]$WindowEnd,

  [switch]$FormatProbe,

  [int]$ProbePort = 0,

  [string]$CaptureComponents = 'nics',

  [string[]]$SyncProcessNames = @('syncthing', 'DeepSync.Agent')
)

$ErrorActionPreference = 'Stop'

function Split-PacketEndpoint {
  param([string]$Token)
  if ($Token -match '^\[(?<h>[0-9A-Fa-f:.]+)\][.:](?<p>\d+)$') {
    return @{ Host = $matches['h']; Port = [int]$matches['p'] }
  }
  if ($Token -match '^(?<h>\d{1,3}(?:\.\d{1,3}){3})[.:](?<p>\d+)$') {
    return @{ Host = $matches['h']; Port = [int]$matches['p'] }
  }
  # tcpdump 风格 IPv6：fe80::1.22000，端口由最后一个 '.' 分隔
  $idx = $Token.LastIndexOf('.')
  if ($idx -gt 0) {
    $hostPart = $Token.Substring(0, $idx)
    $portPart = $Token.Substring($idx + 1)
    if ($hostPart.Contains(':') -and $portPart -match '^\d+$') {
      return @{ Host = $hostPart; Port = [int]$portPart }
    }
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

# pktmon etl2txt 输出为 TCPDump 风格：每个快照先写一行元数据（PktGroupId /
# PktNumber / Appearance / Component，方向 Tx|Rx 也在元数据行里），随后一行或
# 多行报文描述（IP/IP6 src > dst: ...）。方向只认元数据行，报文行里没有方向；
# 拿不到方向或报文无法解析的协议行一律计入解析失败，绝不静默丢弃。
function Get-HeaderDirection {
  param([string]$Line)
  if ($Line -match '\bDirection\s*[:=]?\s*(?<d>Tx|Rx)\b') { return $matches['d'] }
  if ($Line -match '\b(?<d>Tx|Rx)\b') { return $matches['d'] }
  return ''
}

function Test-HeaderLine {
  param([string]$Line)
  if ($Line -match 'PktGroupId|PktNumber|Appearance') { return $true }
  if ($Line -match '^\s*\S+\s+\d+\s+\d+\s+\d+\s+(Tx|Rx)\b') { return $true }
  return $false
}

function Split-PacketLine {
  param([string]$Line)
  $family = [regex]::Match($Line, '(?<![A-Za-z0-9])(?<fam>IP6|IP|IPv4|IPv6)\s+(?<rest>\S.*)$')
  if (-not $family.Success) { return $null }
  $rest = $family.Groups['rest'].Value.Trim()
  $fam = $family.Groups['fam'].Value
  if ($fam -eq 'IPv6') { $fam = 'IP6' }

  $structured = [regex]::Match($rest, '^(?<proto>TCP|UDP)\s+(?<a>\S+)\s*>\s*(?<b>\S+)$')
  if ($structured.Success) {
    $srcText = $structured.Groups['a'].Value
    $dstText = $structured.Groups['b'].Value
    $proto = $structured.Groups['proto'].Value
  } else {
    $dumped = [regex]::Match($rest, '^(?<a>\S+)\s*>\s*(?<b>[^:\s]+):\s?(?<payload>.*)$')
    if (-not $dumped.Success) { return $null }
    $srcText = $dumped.Groups['a'].Value
    $dstText = $dumped.Groups['b'].Value
    $payload = $dumped.Groups['payload'].Value
    if ($payload -match '\bUDP\b') {
      $proto = 'UDP'
    } elseif ($payload -match '\bTCP\b|Flags \[|seq \d') {
      $proto = 'TCP'
    } elseif ($payload -match '\bICMP|\bIGMP|\bARP|\bSTP|\bLLDP\b') {
      $proto = 'OTHER'
    } else {
      return $null
    }
  }

  $src = Split-PacketEndpoint $srcText
  $dst = Split-PacketEndpoint $dstText
  if ($null -eq $src -or $null -eq $dst) { return $null }

  return [pscustomobject]@{
    Family    = $fam
    Protocol  = $proto
    Source    = $src.Host + ':' + $src.Port
    SourcePort = $src.Port
    Dest      = $dst.Host + ':' + $dst.Port
    DestHost  = $dst.Host
    DestPort  = $dst.Port
    Private   = (Test-PrivateHost $dst.Host)
  }
}

function Get-EgressEvents {
  param([string]$TextPath)

  $events = New-Object System.Collections.Generic.List[object]
  $seen = @{}
  $unparsed = 0
  $packetLines = 0
  $otherProtocol = 0
  $headerDirection = ''
  $headerKey = ''
  $lineIndex = 0

  foreach ($line in [System.IO.File]::ReadLines($TextPath)) {
    $lineIndex++
    if ([string]::IsNullOrWhiteSpace($line)) { continue }

    $isPacketStart = $line -match '(?<![A-Za-z0-9])(IP6|IP|IPv4|IPv6)\s+\S'
    if ($isPacketStart) {
      $packetLines++
      $parsed = Split-PacketLine $line
      if ($null -eq $parsed) { $unparsed++; continue }
      if ($parsed.Protocol -eq 'OTHER') { $otherProtocol++; continue }
      if ($headerDirection -eq '') { $unparsed++; continue }

      $dedupeKey = $headerKey + '|' + $headerDirection + '|' + $parsed.Protocol + '|' + $parsed.Source + '|' + $parsed.Dest
      if ($headerKey -ne '' -and $seen.ContainsKey($dedupeKey)) { continue }
      if ($headerKey -ne '') { $seen[$dedupeKey] = $true }

      $events.Add([pscustomobject]@{
        Protocol   = $parsed.Protocol
        Direction  = $headerDirection
        Source     = $parsed.Source
        SourcePort = $parsed.SourcePort
        Dest       = $parsed.Dest
        DestHost   = $parsed.DestHost
        DestPort   = $parsed.DestPort
        Private    = $parsed.Private
        Process    = ''
      })
      continue
    }

    if (Test-HeaderLine $line) {
      $headerDirection = Get-HeaderDirection $line
      $groupMatch = [regex]::Match($line, 'PktGroupId\s*[:=]?\s*(?<g>\d+)')
      $numberMatch = [regex]::Match($line, 'PktNumber\s*[:=]?\s*(?<n>\d+)')
      $appearanceMatch = [regex]::Match($line, 'Appearance\s*[:=]?\s*(?<a>\d+)')
      $headerKey = (@($groupMatch.Groups['g'].Value, $numberMatch.Groups['n'].Value,
        $appearanceMatch.Groups['a'].Value) -join ':')
      continue
    }

    # 命中协议关键字却不属于报文行/元数据行：格式不认识，按解析失败处理。
    if ($line -match '\b(TCP|UDP)\b') { $unparsed++ }
  }

  return [pscustomobject]@{
    Events            = $events
    Unparsed          = $unparsed
    PacketLines       = $packetLines
    OtherProtocol     = $otherProtocol
    LineCount         = $lineIndex
  }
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

# 采样结构：键 PROTO:LocalPort -> 进程名 -> 远端地址集合。
# 保留每个端口上出现过的全部进程名和远端，分析时先按远端匹配消歧；
# 仍无法唯一确定则标记 (ambiguous) 并计入不可归属，绝不按「先到者」冒充归属。
function Add-SampleEntry {
  param(
    [hashtable]$Samples,
    [string]$Protocol,
    [int]$LocalPort,
    [string]$ProcessName,
    [string]$Remote
  )
  if ($ProcessName -eq '' -or $LocalPort -le 0) { return }
  $key = $Protocol + ':' + $LocalPort
  if (-not $Samples.ContainsKey($key)) { $Samples[$key] = @{} }
  $byName = $Samples[$key]
  if (-not $byName.ContainsKey($ProcessName)) {
    $byName[$ProcessName] = New-Object 'System.Collections.Generic.HashSet[string]'
  }
  if ($Remote -ne '') { [void]$byName[$ProcessName].Add($Remote) }
}

function Add-SocketSnapshot {
  param([hashtable]$Samples)

  foreach ($conn in @(Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
    $remote = ''
    if ($null -ne $conn.RemoteAddress -and $null -ne $conn.RemotePort) {
      $remote = [string]$conn.RemoteAddress + ':' + [string]$conn.RemotePort
    }
    Add-SampleEntry -Samples $Samples -Protocol 'TCP' -LocalPort ([int]$conn.LocalPort) `
      -ProcessName (Get-SocketOwnerName ([int]$conn.OwningProcess)) -Remote $remote
  }
  foreach ($ep in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) {
    Add-SampleEntry -Samples $Samples -Protocol 'UDP' -LocalPort ([int]$ep.LocalPort) `
      -ProcessName (Get-SocketOwnerName ([int]$ep.OwningProcess)) -Remote ''
  }
}

function Resolve-ProcessName {
  param([hashtable]$Samples, [string]$Protocol, [int]$LocalPort, [string]$Dest)
  $key = $Protocol + ':' + $LocalPort
  if (-not $Samples.ContainsKey($key)) { return '' }
  $byName = $Samples[$key]
  $names = @($byName.Keys)
  if ($names.Count -eq 1) { return $names[0] }
  $remoteMatches = @()
  foreach ($name in $names) {
    if ($byName[$name].Contains($Dest)) { $remoteMatches += $name }
  }
  if ($remoteMatches.Count -eq 1) { return $remoteMatches[0] }
  return '(ambiguous)'
}

function Read-AttributionMap {
  param([string]$Path)
  $samples = @{}
  if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
    return $samples
  }
  $lines = [System.IO.File]::ReadAllLines($Path)
  for ($i = 1; $i -lt $lines.Length; $i++) {
    $cells = $lines[$i].Split(',')
    if ($cells.Length -lt 3) { continue }
    $remote = ''
    if ($cells.Length -ge 4) { $remote = $cells[3] }
    $port = 0
    if (-not [int]::TryParse($cells[1], [ref]$port)) { continue }
    Add-SampleEntry -Samples $samples -Protocol $cells[0] -LocalPort $port `
      -ProcessName $cells[2] -Remote $remote
  }
  return $samples
}

function Write-AttributionMap {
  param([string]$OutDir, [hashtable]$Samples)
  $lines = @()
  $lines += 'protocol,local_port,process,remote'
  foreach ($key in ($Samples.Keys | Sort-Object)) {
    $parts = $key.Split(':')
    $byName = $Samples[$key]
    foreach ($name in ($byName.Keys | Sort-Object)) {
      $remotes = @($byName[$name])
      if ($remotes.Count -eq 0) {
        $lines += ('{0},{1},{2},' -f $parts[0], $parts[1], $name)
      } else {
        foreach ($remote in ($remotes | Sort-Object)) {
          $lines += ('{0},{1},{2},{3}' -f $parts[0], $parts[1], $name, $remote)
        }
      }
    }
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-attribution.csv'), $lines, [System.Text.Encoding]::UTF8)
}

function Add-Attribution {
  param([object]$Analysis, [hashtable]$Samples)
  foreach ($evt in $Analysis.Events) {
    $evt.Process = Resolve-ProcessName -Samples $Samples -Protocol $evt.Protocol `
      -LocalPort $evt.SourcePort -Dest $evt.Dest
  }
}

function ConvertTo-ComparableTime {
  param([object]$Value)
  if ($null -eq $Value) { return $null }
  if ($Value -is [datetime]) { return ([datetime]$Value).ToUniversalTime() }
  $text = [string]$Value
  if ([string]::IsNullOrWhiteSpace($text)) { return $null }
  try {
    $parsed = [datetime]::Parse($text, [System.Globalization.CultureInfo]::InvariantCulture,
      [System.Globalization.DateTimeStyles]::RoundtripKind)
    return $parsed.ToUniversalTime()
  } catch {
    return $null
  }
}

function Test-SyncProof {
  param(
    [string]$Path,
    [object]$WindowStartUtc,
    [object]$WindowEndUtc
  )

  $result = [pscustomobject]@{
    Ok             = $false
    Reason         = ''
    SourcePath     = ''
    TargetPath     = ''
    SourceHash     = ''
    TargetHash     = ''
    SizeBytes      = 0
    StartedAt      = ''
    CompletedAt    = ''
    WindowChecked  = ($null -ne $WindowStartUtc -and $null -ne $WindowEndUtc)
  }

  if ([string]::IsNullOrWhiteSpace($Path)) { $result.Reason = 'missing_sync_evidence'; return $result }
  if (-not (Test-Path -LiteralPath $Path)) { $result.Reason = 'sync_evidence_file_not_found'; return $result }
  try {
    $proof = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    $result.Reason = 'sync_evidence_unreadable_json'
    return $result
  }
  foreach ($name in @('source_path', 'target_path', 'source_sha256', 'target_sha256',
    'size_bytes', 'started_at', 'completed_at')) {
    if ($proof.PSObject.Properties.Name -notcontains $name) {
      $result.Reason = 'sync_evidence_missing_field:' + $name
      return $result
    }
  }

  $result.SourcePath = [string]$proof.source_path
  $result.TargetPath = [string]$proof.target_path
  $result.SourceHash = ([string]$proof.source_sha256).ToLowerInvariant()
  $result.TargetHash = ([string]$proof.target_sha256).ToLowerInvariant()
  $result.StartedAt = [string]$proof.started_at
  $result.CompletedAt = [string]$proof.completed_at

  $size = 0
  if (-not [int64]::TryParse([string]$proof.size_bytes, [ref]$size)) {
    $result.Reason = 'sync_evidence_bad_size'
    return $result
  }
  $result.SizeBytes = $size

  if ($result.SourceHash -notmatch '^[0-9a-f]{64}$' -or $result.TargetHash -notmatch '^[0-9a-f]{64}$') {
    $result.Reason = 'sync_evidence_bad_hash_format'
    return $result
  }
  if ($result.SourceHash -ne $result.TargetHash) {
    $result.Reason = 'sync_evidence_hash_mismatch'
    return $result
  }
  if ($size -le 0) {
    $result.Reason = 'sync_evidence_empty_file'
    return $result
  }

  $startedUtc = ConvertTo-ComparableTime $proof.started_at
  $completedUtc = ConvertTo-ComparableTime $proof.completed_at
  if ($null -eq $startedUtc -or $null -eq $completedUtc) {
    $result.Reason = 'sync_evidence_bad_timestamp'
    return $result
  }
  if ($startedUtc -gt $completedUtc) {
    $result.Reason = 'sync_evidence_time_order'
    return $result
  }
  if ($result.WindowChecked) {
    if ($startedUtc -lt $WindowStartUtc) {
      $result.Reason = 'sync_evidence_started_before_window'
      return $result
    }
    if ($completedUtc -gt $WindowEndUtc) {
      $result.Reason = 'sync_evidence_completed_after_window'
      return $result
    }
  }

  $result.Ok = $true
  return $result
}

function Test-FormatProbe {
  param([object]$Analysis, [int]$Port)
  if ($Port -le 0) { return $false }
  foreach ($evt in $Analysis.Events) {
    if ($evt.Direction -ne 'Tx') { continue }
    if ($evt.DestPort -ne $Port) { continue }
    if ($evt.DestHost -eq '127.0.0.1' -or $evt.DestHost -eq '::1') { return $true }
  }
  return $false
}

function Write-Evidence {
  param(
    [string]$OutDir,
    [object]$Analysis,
    [string[]]$SyncNames,
    [string]$CaptureMode,
    [object]$SyncProof,
    [object]$ProbeResult,
    [object]$WindowInfo
  )

  $outbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Tx' })
  $inbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Rx' })
  $unattributable = @($outbound | Where-Object { $_.Process -eq '' -or $_.Process -eq '(ambiguous)' })
  $ambiguous = @($outbound | Where-Object { $_.Process -eq '(ambiguous)' })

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
    $unattributableLines += 'protocol,local,dest,process'
    $unattributableLines += ($unattributable | Sort-Object Protocol, Source, Dest -Unique |
      ForEach-Object { '{0},{1},{2},{3}' -f $_.Protocol, $_.Source, $_.Dest, $_.Process })
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-unattributable.txt'), $unattributableLines, [System.Text.Encoding]::UTF8)

  $syncIntranet = @($outbound | Where-Object {
    $_.Private -and (Test-SyncProcessName -Name $_.Process -Names $SyncNames)
  })

  $reasons = New-Object System.Collections.Generic.List[string]
  if ($Analysis.PacketLines -eq 0 -and $Analysis.Unparsed -eq 0 -and $Analysis.OtherProtocol -eq 0) {
    $reasons.Add('empty_capture')
  }
  if ($Analysis.Unparsed -gt 0) { $reasons.Add('parse_failures') }
  if ($outbound.Count -eq 0) { $reasons.Add('no_outbound_events') }
  if ($unattributable.Count -gt 0) { $reasons.Add('unattributable_outbound_traffic') }
  if ($syncIntranet.Count -eq 0) { $reasons.Add('no_identifiable_intranet_sync_traffic') }
  if ($null -eq $SyncProof -or -not $SyncProof.Ok) { $reasons.Add('no_sync_transfer_evidence') }
  if ($null -ne $ProbeResult -and -not $ProbeResult.Hit) { $reasons.Add('format_probe_failed') }

  if ($publicDests.Count -gt 0) {
    $verdict = 'PUBLIC_EGRESS_FOUND'
  } elseif ($reasons.Count -gt 0) {
    $verdict = 'INSUFFICIENT_EVIDENCE'
  } else {
    $verdict = 'NO_PUBLIC_EGRESS'
  }

  $verdictLines = @(
    ('captured_at=' + (Get-Date).ToString('o')),
    ('capture_mode=' + $CaptureMode)
  )
  if ($null -ne $WindowInfo) {
    $verdictLines += ('window_start=' + $WindowInfo.Start)
    $verdictLines += ('window_end=' + $WindowInfo.End)
    $verdictLines += ('capture_components=' + $WindowInfo.Components)
  }
  $verdictLines += @(
    ('events_total=' + $Analysis.Events.Count),
    ('packet_lines=' + $Analysis.PacketLines),
    ('other_protocol_lines=' + $Analysis.OtherProtocol),
    ('outbound_events=' + $outbound.Count),
    ('inbound_events=' + $inbound.Count),
    ('unparsed_lines=' + $Analysis.Unparsed),
    ('unattributable_outbound=' + $unattributable.Count),
    ('ambiguous_outbound=' + $ambiguous.Count),
    ('sync_intranet_events=' + $syncIntranet.Count),
    ('public_destinations=' + $publicDests.Count)
  )

  if ($null -ne $ProbeResult) {
    $verdictLines += ('format_probe_port=' + $ProbeResult.Port)
    $verdictLines += ('format_probe_hit=' + $ProbeResult.Hit)
  }

  if ($null -ne $SyncProof) {
    $verdictLines += ('sync_transfer_verified=' + $(if ($SyncProof.Ok) { 1 } else { 0 }))
    $verdictLines += ('sync_proof_reason=' + $SyncProof.Reason)
    $verdictLines += ('sync_window_checked=' + $(if ($SyncProof.WindowChecked) { 1 } else { 0 }))
    $verdictLines += ('sync_source_sha256=' + $SyncProof.SourceHash)
    $verdictLines += ('sync_target_sha256=' + $SyncProof.TargetHash)
    $verdictLines += ('sync_size_bytes=' + $SyncProof.SizeBytes)
    $verdictLines += ('sync_started_at=' + $SyncProof.StartedAt)
    $verdictLines += ('sync_completed_at=' + $SyncProof.CompletedAt)
  }

  $verdictLines += @(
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

function Invoke-LoopbackProbe {
  param([int]$Port)
  if ($Port -le 0) {
    $Port = Get-Random -Minimum 41000 -Maximum 60000
  }
  $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
  $listener.Start()
  $client = [System.Net.Sockets.TcpClient]::new()
  $server = $null
  try {
    $client.Connect('127.0.0.1', $Port)
    $server = $listener.AcceptTcpClient()
    $probeBytes = [byte[]](0x44, 0x53)
    $stream = $client.GetStream()
    $stream.Write($probeBytes, 0, $probeBytes.Length)
    $stream.Flush()
    Start-Sleep -Milliseconds 1500
  } finally {
    if ($null -ne $server) { $server.Close() }
    $client.Close()
    $listener.Stop()
  }
  return $Port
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
  if ($FormatProbe -and $ProbePort -le 0) {
    Write-Error 'AnalyzeOnly with -FormatProbe requires -ProbePort.'
    exit 1
  }

  New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
  $analysis = Get-EgressEvents -TextPath $InputText
  Add-Attribution -Analysis $analysis -Samples (Read-AttributionMap -Path $AttributionCsv)

  $windowStartUtc = ConvertTo-ComparableTime $WindowStart
  $windowEndUtc = ConvertTo-ComparableTime $WindowEnd
  $syncProof = Test-SyncProof -Path $SyncEvidence -WindowStartUtc $windowStartUtc -WindowEndUtc $windowEndUtc

  $probeResult = $null
  if ($FormatProbe) {
    $probeResult = [pscustomobject]@{ Port = $ProbePort; Hit = (Test-FormatProbe -Analysis $analysis -Port $ProbePort) }
  }

  $windowInfo = $null
  if (-not [string]::IsNullOrWhiteSpace($WindowStart) -or -not [string]::IsNullOrWhiteSpace($WindowEnd)) {
    $windowInfo = [pscustomobject]@{ Start = $WindowStart; End = $WindowEnd; Components = 'n/a' }
  }

  $result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames `
    -CaptureMode 'analyze' -SyncProof $syncProof -ProbeResult $probeResult -WindowInfo $windowInfo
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
& pktmon.exe start --capture --comp $CaptureComponents --pkt-size 128 --file $etlPath | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon start failed; capture window not established.'
  exit 1
}

$windowStart = Get-Date
Write-Host ("Capturing TCP/UDP events for {0} seconds; components: {1}; syncthing processes: {2}" -f
  $DurationSeconds, $CaptureComponents, $syncthingAtStart)

$probePort = $ProbePort
if ($FormatProbe) {
  $probePort = Invoke-LoopbackProbe -Port $ProbePort
  Write-Host ("Loopback format probe issued on 127.0.0.1:{0}" -f $probePort)
}

# 抓包窗口内持续采样本地端口归属；同步连接是长连接，采样周期即可覆盖。
$attribution = @{}
$captureDeadline = $windowStart.AddSeconds($DurationSeconds)
while ((Get-Date) -lt $captureDeadline) {
  Add-SocketSnapshot -Samples $attribution
  Start-Sleep -Seconds 5
}

& pktmon.exe stop | Out-Null
$windowEnd = Get-Date
$syncthingAtEnd = @(Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue).Count

& pktmon.exe etl2txt $etlPath | Out-File -FilePath $textPath -Encoding utf8
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon etl2txt failed; raw ETL retained but no text evidence.'
  exit 1
}

Write-AttributionMap -OutDir $OutputDir -Samples $attribution

$analysis = Get-EgressEvents -TextPath $textPath
Add-Attribution -Analysis $analysis -Samples $attribution

$syncProof = Test-SyncProof -Path $SyncEvidence `
  -WindowStartUtc $windowStart.ToUniversalTime() -WindowEndUtc $windowEnd.ToUniversalTime()

$probeResult = $null
if ($FormatProbe) {
  $probeResult = [pscustomobject]@{ Port = $probePort; Hit = (Test-FormatProbe -Analysis $analysis -Port $probePort) }
}

$windowInfo = [pscustomobject]@{
  Start = $windowStart.ToString('o')
  End = $windowEnd.ToString('o')
  Components = $CaptureComponents
}

$result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames `
  -CaptureMode 'capture' -SyncProof $syncProof -ProbeResult $probeResult -WindowInfo $windowInfo

Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_start=' + $syncthingAtStart)
Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_end=' + $syncthingAtEnd)

Write-Host ("Events: {0}; public destinations: {1}; verdict: {2}; evidence: {3}" -f
  $analysis.Events.Count, $result.PublicDests.Count, $result.Verdict, $OutputDir)
exit (Get-VerdictExitCode $result.Verdict)
