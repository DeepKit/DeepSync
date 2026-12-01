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
  视为不可归属）、并且提供了一份窗口内的真实文件同步证明（证明里的两端
  文件在分析时重新计算 SHA-256 复核，时间戳落在窗口内）。任一条件不满足
  即判 INSUFFICIENT_EVIDENCE，不允许把空抓包、畸形行、归属歧义或「只有一次
  私网发包」当作零外联或同步证据。

  -FormatProbe 用真实 ETL 做双向不变式校验：同一 (协议, 四元组) 必须同时出现
  Tx 与 Rx，且方向与本地地址表自洽（Tx 源地址、Rx 目的地址均为本机地址，
  端口互换）。方向解析反了或目的地址错位时不变式不成立，判
  INSUFFICIENT_EVIDENCE。pktmon 在本机抓不到回环与本机自连流量，探针不能
  依赖回环连接。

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
  protocol,local_port,process,path,remote；path 与 remote 可空；4 列旧格式
  protocol,local_port,process,remote 仍可读）。不提供时所有出向事件
  按不可归属处理，判定 INSUFFICIENT_EVIDENCE。

.PARAMETER SyncEvidence
  窗口内真实文件同步的证明 JSON，字段：source_path、target_path、
  source_sha256、target_sha256、size_bytes、started_at、completed_at（ISO 8601）。
  分析时会按两个路径重新计算 SHA-256 并与记录值比对；两端哈希一致、文件存在
  且传输完成时间落在抓包窗口内，才作为同步正证据。

.PARAMETER WindowStart
  抓包窗口起点（ISO 8601）。AnalyzeOnly 模式校验证明时间窗口时使用；
  capture 模式使用实际抓包时间，忽略该参数。

.PARAMETER WindowEnd
  抓包窗口终点（ISO 8601），语义同 WindowStart。

.PARAMETER FormatProbe
  启用解析不变式探针：要求证据中存在方向自洽的双向四元组（Tx 源地址与 Rx
  目的地址均为本机地址、端口互换）。capture 与 AnalyzeOnly 模式通用。

.PARAMETER CaptureComponents
  传给 pktmon --comp 的选择器，默认 nics。pktmon 只接受 all | nics | 数字组件
  列表。本机实测 --comp all 抓不到回环与本机自连流量，同机双实例同步不会
  出现在抓包里，同步正证据因此以两端文件哈希复核为准。

.PARAMETER SyncProcessNames
  内网同步进程名（不含 .exe，大小写不敏感），默认 syncthing 与 DeepSync.Agent。

.PARAMETER ScopeRoot
  被测产品运行根目录。给出后判定只覆盖「可执行文件路径位于该根目录下」的进程
  所发出的流量，用于在仍连接到公网的开发机上验证隔离运行环境；其余流量不是丢弃，
  而是按归属分别记入 out_of_scope_outbound / scope_undetermined_outbound，并写入
  egress-out-of-scope.txt。归属到多个进程的端口若其中任一候选位于根目录下，按
  Ambiguous 计入不可归属，判定不放行。窗口内一个根目录进程都没采样到记
  scope_processes_missing，判 INSUFFICIENT_EVIDENCE。不给出时按整机流量判定（旧行为）。

.NOTES
  退出码：0 证据充分且无公网目的地址；1 参数/工具错误；
  2 发现公网目的地址；3 证据不足（空抓包/解析失败/存在无法归属或归属歧义的
  出向流量/同步证明缺失或复核失败/格式探针未命中/未观测到被测进程）。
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

  [string]$CaptureComponents = 'nics',

  [string[]]$SyncProcessNames = @('syncthing', 'DeepSync.Agent'),

  [string]$ScopeRoot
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
    # 组播与有限广播按协议不出局域网，不算公网外联。
    if ($b[0] -ge 224 -and $b[0] -le 239) { return $true }
    if ($b[0] -eq 255 -and $b[1] -eq 255 -and $b[2] -eq 255 -and $b[3] -eq 255) { return $true }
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
    if ($b[0] -eq 0xFF) { return $true }
    return $false
  }

  return $false
}

# pktmon etl2txt 输出为 TCPDump 风格：每个快照先写一行元数据（PktGroupId /
# PktNumber / 出现，方向 Tx|Rx 也在元数据行里），随后一行报文描述。
# 报文体前缀是以太网头（`ethertype IPv4 (0x0800), length N: `），隧道流量则是
# `ip: `；方向只在元数据行里，拿不到方向的报文计入解析失败，绝不静默丢弃。
# 丢弃事件（带 DropReason / DropLocation）标注为 Drop：报文未离开本机，不可能是外联。
function Get-HeaderDirection {
  param([string]$Line)
  if ($Line -match 'DropReason|DropLocation') { return 'Drop' }
  if ($Line -match '(?:\bDirection|\u65B9\u5411)\s*[:=]?\s*(?<d>Tx|Rx)\b') { return $matches['d'] }
  if ($Line -match '\b(?<d>Tx|Rx)\b') { return $matches['d'] }
  return ''
}

function Test-HeaderLine {
  param([string]$Line)
  if ($Line -match 'PktGroupId' -and $Line -match 'PktNumber') { return $true }
  return $false
}

# 返回 Kind：EVENT（TCP/UDP 事件）、OTHER（非 TCP/UDP 或无端口对）、MALFORMED
# （像报文行却解析不出地址对）。不是报文行时返回 $null。
function Split-PacketLine {
  param([string]$Line)

  $body = $Line.Trim()
  if ($body -eq '') { return $null }

  $payload = $null
  if ($body -match '^ip:\s*(?<rest>\S.*)$') {
    $payload = $matches['rest']
  } else {
    # 以太网前缀可能嵌套 VLAN 头，贪婪前缀保证取最后一个 ethertype。
    $ethertype = [regex]::Match($body,
      '.*ethertype\s+(?<et>[A-Za-z0-9.]+)\s+\(0x(?<hx>[0-9A-Fa-f]+)\)(?:,\s*length\s+\d+)?:\s*(?<rest>.+)$')
    if (-not $ethertype.Success) { return $null }
    if ($ethertype.Groups['hx'].Value -notin @('0800', '86dd')) {
      return [pscustomobject]@{ Kind = 'OTHER'; Protocol = 'OTHER'; Source = ''; SourcePort = 0
        Dest = ''; DestHost = ''; DestPort = 0; Private = $false }
    }
    $payload = $ethertype.Groups['rest'].Value
  }

  # 目的地址用非贪婪匹配：TCP 载荷里可能出现 ": "，贪婪会把载荷吞进目的地址。
  $pair = [regex]::Match($payload, '^(?<a>\S+) > (?<b>\S+?): (?<rest>.*)$')
  if (-not $pair.Success) {
    # LSO/TSO 卸载帧在 NDIS 层没有填好 IP 头，etl2txt 只能打印 bad-len 0；
    # 它们属于同一连接的其他报文（握手/ACK 从不卸载），单独计数不静默丢弃。
    if ($payload -match '^bad-len\s+\d+') {
      return [pscustomobject]@{ Kind = 'OFFLOAD'; Protocol = ''; Source = ''; SourcePort = 0
        Dest = ''; DestHost = ''; DestPort = 0; Private = $false }
    }
    return [pscustomobject]@{ Kind = 'MALFORMED'; Protocol = ''; Source = ''; SourcePort = 0
      Dest = ''; DestHost = ''; DestPort = 0; Private = $false }
  }

  $srcText = $pair.Groups['a'].Value
  $dstText = $pair.Groups['b'].Value
  $rest = $pair.Groups['rest'].Value

  $proto = ''
  if ($rest -match 'Flags \[|^seq \d') {
    # seq 必须行首锚定：ICMP 回显行里也有 `seq N`，否则会被误判成 TCP 后解析失败。
    $proto = 'TCP'
  } elseif ($rest -match '\bUDP\b') {
    $proto = 'UDP'
  } elseif ($rest -match '^\d{1,5}[+*]?\s') {
    # DNS 查询/响应行没有 UDP 字样，只有事务 ID 前缀（如 `6351+ A? ...`）。
    $proto = 'UDP'
  }

  $src = Split-PacketEndpoint $srcText
  $dst = Split-PacketEndpoint $dstText

  if ($proto -eq '') {
    $destHost = ''
    if ($null -ne $dst) { $destHost = $dst.Host }
    if ($destHost -eq '') {
      $probe = $null
      if ([System.Net.IPAddress]::TryParse($dstText, [ref]$probe)) { $destHost = $dstText }
    }
    return [pscustomobject]@{ Kind = 'OTHER'; Protocol = 'OTHER'; Source = ''; SourcePort = 0
      Dest = ''; DestHost = $destHost; DestPort = 0; Private = (Test-PrivateHost $destHost) }
  }

  if ($null -eq $src -or $null -eq $dst) {
    return [pscustomobject]@{ Kind = 'MALFORMED'; Protocol = $proto; Source = ''; SourcePort = 0
      Dest = ''; DestHost = ''; DestPort = 0; Private = $false }
  }

  return [pscustomobject]@{
    Kind       = 'EVENT'
    Protocol   = $proto
    Source     = $src.Host + ':' + $src.Port
    SourcePort = $src.Port
    Dest       = $dst.Host + ':' + $dst.Port
    DestHost   = $dst.Host
    DestPort   = $dst.Port
    Private    = (Test-PrivateHost $dst.Host)
  }
}

# pktmon 文本是 UTF-16LE（带 BOM）；用户可能提供 UTF-8 版本，按 BOM 自动识别。
function Read-CaptureText {
  param([string]$Path)
  $encoding = [System.Text.Encoding]::UTF8
  $stream = [System.IO.File]::OpenRead($Path)
  try {
    $b0 = $stream.ReadByte()
    $b1 = $stream.ReadByte()
    if ($b0 -eq 0xFF -and $b1 -eq 0xFE) { $encoding = [System.Text.Encoding]::Unicode }
    elseif ($b0 -eq 0xFE -and $b1 -eq 0xFF) { $encoding = [System.Text.Encoding]::BigEndianUnicode }
  } finally {
    $stream.Dispose()
  }
  $reader = [System.IO.StreamReader]::new($Path, $encoding, $true)
  try {
    while ($null -ne ($line = $reader.ReadLine())) { $line }
  } finally {
    $reader.Dispose()
  }
}

function Get-EgressEvents {
  param([string]$TextPath)

  $events = New-Object System.Collections.Generic.List[object]
  $otherPublic = New-Object System.Collections.Generic.List[string]
  $seen = @{}
  $unparsed = 0
  $packetLines = 0
  $otherProtocol = 0
  $offloaded = 0
  $dropped = 0
  $headerDirection = ''
  $headerKey = ''
  $lineIndex = 0

  foreach ($line in (Read-CaptureText $TextPath)) {
    $lineIndex++
    if ([string]::IsNullOrWhiteSpace($line)) { continue }

    if (Test-HeaderLine $line) {
      $headerDirection = Get-HeaderDirection $line
      $groupMatch = [regex]::Match($line, 'PktGroupId\s*[:=]?\s*(?<g>\d+)')
      $numberMatch = [regex]::Match($line, 'PktNumber\s*[:=]?\s*(?<n>\d+)')
      $headerKey = (@($groupMatch.Groups['g'].Value, $numberMatch.Groups['n'].Value) -join ':')
      continue
    }

    $parsed = Split-PacketLine $line
    if ($null -eq $parsed) { continue }
    $packetLines++

    if ($headerDirection -eq 'Drop') { $dropped++; continue }
    if ($parsed.Kind -eq 'MALFORMED') { $unparsed++; continue }
    if ($parsed.Kind -eq 'OFFLOAD') {
      if ($headerDirection -eq 'Tx') { $offloaded++ }
      continue
    }
    if ($parsed.Kind -eq 'OTHER') {
      $otherProtocol++
      if ($headerDirection -eq 'Tx' -and $parsed.DestHost -ne '' -and
        -not (Test-PrivateHost $parsed.DestHost) -and -not $otherPublic.Contains($parsed.DestHost)) {
        $otherPublic.Add($parsed.DestHost)
      }
      continue
    }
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
      ProcessPaths = ''
      Scope      = 'In'
    })
  }

  return [pscustomobject]@{
    Events            = $events
    OtherPublic       = $otherPublic
    Unparsed          = $unparsed
    PacketLines       = $packetLines
    OtherProtocol     = $otherProtocol
    OffloadedTx       = $offloaded
    DroppedLines      = $dropped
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

function Get-SocketOwnerPath {
  param([int]$OwnerPid)
  if ($OwnerPid -le 0) { return '' }
  if ($script:ProcessPathCache.ContainsKey($OwnerPid)) {
    return $script:ProcessPathCache[$OwnerPid]
  }
  $path = ''
  try { $path = [string](Get-Process -Id $OwnerPid -ErrorAction Stop).Path } catch { $path = '' }
  if ($null -eq $path) { $path = '' }
  $script:ProcessPathCache[$OwnerPid] = $path
  return $path
}

# 采样结构：键 PROTO:LocalPort -> 进程名 -> { 远端地址集合, 可执行文件路径集合 }。
# 保留每个端口上出现过的全部进程名、远端与路径，分析时先按远端匹配消歧；
# 仍无法唯一确定则标记 (ambiguous) 并计入不可归属，绝不按「先到者」冒充归属。
function Add-SampleEntry {
  param(
    [hashtable]$Samples,
    [string]$Protocol,
    [int]$LocalPort,
    [string]$ProcessName,
    [string]$ProcessPath,
    [string]$Remote
  )
  if ($ProcessName -eq '' -or $LocalPort -le 0) { return }
  $key = $Protocol + ':' + $LocalPort
  if (-not $Samples.ContainsKey($key)) { $Samples[$key] = @{} }
  $byName = $Samples[$key]
  if (-not $byName.ContainsKey($ProcessName)) {
    $byName[$ProcessName] = @{
      Remotes = New-Object 'System.Collections.Generic.HashSet[string]'
      Paths   = New-Object 'System.Collections.Generic.HashSet[string]'
    }
  }
  if (-not [string]::IsNullOrWhiteSpace($ProcessPath)) {
    [void]$byName[$ProcessName].Paths.Add($ProcessPath)
  }
  if ($Remote -ne '') { [void]$byName[$ProcessName].Remotes.Add($Remote) }
}

function Test-PathUnderRoot {
  param([string]$Path, [string]$Root)
  if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Root)) { return $false }
  return $Path.StartsWith($Root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Add-SocketSnapshot {
  param([hashtable]$Samples, [string]$ScopeRoot)

  $scopeMode = -not [string]::IsNullOrWhiteSpace($ScopeRoot)
  foreach ($conn in @(Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
    $remote = ''
    if ($null -ne $conn.RemoteAddress -and $null -ne $conn.RemotePort) {
      $remote = [string]$conn.RemoteAddress + ':' + [string]$conn.RemotePort
    }
    $ownerPid = [int]$conn.OwningProcess
    $ownerPath = Get-SocketOwnerPath $ownerPid
    Add-SampleEntry -Samples $Samples -Protocol 'TCP' -LocalPort ([int]$conn.LocalPort) `
      -ProcessName (Get-SocketOwnerName $ownerPid) -ProcessPath $ownerPath -Remote $remote
    if ($scopeMode -and (Test-PathUnderRoot $ownerPath $ScopeRoot)) { [void]$script:ScopePids.Add($ownerPid) }
  }
  foreach ($ep in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) {
    $ownerPid = [int]$ep.OwningProcess
    $ownerPath = Get-SocketOwnerPath $ownerPid
    Add-SampleEntry -Samples $Samples -Protocol 'UDP' -LocalPort ([int]$ep.LocalPort) `
      -ProcessName (Get-SocketOwnerName $ownerPid) -ProcessPath $ownerPath -Remote ''
    if ($scopeMode -and (Test-PathUnderRoot $ownerPath $ScopeRoot)) { [void]$script:ScopePids.Add($ownerPid) }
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
    if ($byName[$name].Remotes.Contains($Dest)) { $remoteMatches += $name }
  }
  if ($remoteMatches.Count -eq 1) { return $remoteMatches[0] }
  return '(ambiguous)'
}

function Get-SamplePaths {
  param([hashtable]$Samples, [string]$Protocol, [int]$LocalPort, [string]$ProcessName)
  $key = $Protocol + ':' + $LocalPort
  if (-not $Samples.ContainsKey($key)) { return @() }
  $byName = $Samples[$key]
  if (-not $byName.ContainsKey($ProcessName)) { return @() }
  return @($byName[$ProcessName].Paths | Sort-Object)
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
    $processPath = ''
    $remote = ''
    if ($cells.Length -ge 5) {
      $processPath = $cells[3]
      $remote = $cells[4]
    } elseif ($cells.Length -eq 4) {
      $remote = $cells[3]
    }
    $port = 0
    if (-not [int]::TryParse($cells[1], [ref]$port)) { continue }
    Add-SampleEntry -Samples $samples -Protocol $cells[0] -LocalPort $port `
      -ProcessName $cells[2] -ProcessPath $processPath -Remote $remote
  }
  return $samples
}

function Write-AttributionMap {
  param([string]$OutDir, [hashtable]$Samples)
  $lines = @()
  $lines += 'protocol,local_port,process,path,remote'
  foreach ($key in ($Samples.Keys | Sort-Object)) {
    $parts = $key.Split(':')
    $byName = $Samples[$key]
    foreach ($name in ($byName.Keys | Sort-Object)) {
      $paths = @($byName[$name].Paths | Sort-Object)
      if ($paths.Count -eq 0) { $paths = @('') }
      $remotes = @($byName[$name].Remotes | Sort-Object)
      if ($remotes.Count -eq 0) { $remotes = @('') }
      foreach ($processPath in $paths) {
        foreach ($remote in $remotes) {
          $lines += ('{0},{1},{2},{3},{4}' -f $parts[0], $parts[1], $name, $processPath, $remote)
        }
      }
    }
  }
  [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-attribution.csv'), $lines, [System.Text.Encoding]::UTF8)
}

# Scope 取值：In=可执行路径位于被测根目录；Out=归属确定且在被测根目录之外；
# Undetermined=端口从未被采样到属主；Ambiguous=同一端口多个候选且其中有被测候选。
function Add-Attribution {
  param([object]$Analysis, [hashtable]$Samples, [string]$ScopeRoot)
  $scopeMode = -not [string]::IsNullOrWhiteSpace($ScopeRoot)
  foreach ($evt in $Analysis.Events) {
    $name = Resolve-ProcessName -Samples $Samples -Protocol $evt.Protocol `
      -LocalPort $evt.SourcePort -Dest $evt.Dest
    $evt.Process = $name
    $evt.ProcessPaths = ''
    $evt.Scope = 'In'
    if (-not $scopeMode) { continue }

    if ($name -eq '(ambiguous)') {
      $candidatePaths = @()
      $key = $evt.Protocol + ':' + $evt.SourcePort
      if ($Samples.ContainsKey($key)) {
        foreach ($candidate in $Samples[$key].Keys) {
          $candidatePaths += @($Samples[$key][$candidate].Paths)
        }
      }
      $candidatePaths = @($candidatePaths | Sort-Object -Unique)
      $evt.ProcessPaths = ($candidatePaths -join ';')
      $couldBeScoped = $false
      foreach ($candidatePath in $candidatePaths) {
        if ([string]::IsNullOrWhiteSpace($candidatePath) -or
          (Test-PathUnderRoot $candidatePath $ScopeRoot)) { $couldBeScoped = $true }
      }
      $evt.Scope = $(if ($couldBeScoped) { 'Ambiguous' } else { 'Out' })
      continue
    }
    if ($name -eq '') {
      $evt.Scope = $(if ($evt.Direction -eq 'Tx') { 'Undetermined' } else { 'Out' })
      continue
    }

    $paths = @(Get-SamplePaths -Samples $Samples -Protocol $evt.Protocol `
      -LocalPort $evt.SourcePort -ProcessName $name)
    $evt.ProcessPaths = ($paths -join ';')
    $inRoot = $false
    foreach ($processPath in $paths) {
      if (Test-PathUnderRoot $processPath $ScopeRoot) { $inRoot = $true }
    }
    if ($paths.Count -eq 0) {
      $evt.Scope = $(if ($evt.Direction -eq 'Tx') { 'Undetermined' } else { 'Out' })
    } elseif ($inRoot) {
      $evt.Scope = 'In'
    } else {
      $evt.Scope = 'Out'
    }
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

  # 证明只在声明时被抄写没有意义：分析时按两端文件重新计算哈希与大小。
  if (-not (Test-Path -LiteralPath $result.SourcePath -PathType Leaf)) {
    $result.Reason = 'sync_proof_source_not_present'
    return $result
  }
  if (-not (Test-Path -LiteralPath $result.TargetPath -PathType Leaf)) {
    $result.Reason = 'sync_proof_target_not_present'
    return $result
  }
  $sourceInfo = Get-Item -LiteralPath $result.SourcePath
  $targetInfo = Get-Item -LiteralPath $result.TargetPath
  if ($sourceInfo.Length -ne $size -or $targetInfo.Length -ne $size) {
    $result.Reason = 'sync_proof_size_mismatch'
    return $result
  }
  $sourceActual = (Get-FileHash -LiteralPath $result.SourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
  $targetActual = (Get-FileHash -LiteralPath $result.TargetPath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($sourceActual -ne $result.SourceHash -or $targetActual -ne $result.TargetHash) {
    $result.Reason = 'sync_proof_rehash_mismatch'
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

function Get-LocalAddressSet {
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($addr in @(Get-NetIPAddress -ErrorAction SilentlyContinue)) {
    if (-not [string]::IsNullOrWhiteSpace($addr.IPAddress)) { [void]$set.Add([string]$addr.IPAddress) }
  }
  return $set
}

# 双向不变式：同一 (协议, 四元组) 必须同时以 Tx 与 Rx 出现，且 Rx 的目的地址
# 是本机地址、端口与 Tx 互换。方向解析反了或目的地址错位时此式不成立。
function Test-FormatProbe {
  param([object]$Analysis, $LocalAddresses)
  $tx = @{}
  foreach ($evt in $Analysis.Events) {
    if ($evt.Direction -ne 'Tx') { continue }
    $tx[$evt.Protocol + '|' + $evt.Source + '>' + $evt.Dest] = $true
  }
  foreach ($evt in $Analysis.Events) {
    if ($evt.Direction -ne 'Rx') { continue }
    if (-not $LocalAddresses.Contains($evt.DestHost)) { continue }
    $mirror = $evt.Protocol + '|' + $evt.Dest + '>' + $evt.Source
    if ($tx.ContainsKey($mirror)) {
      return [pscustomobject]@{ Hit = $true; Detail = $mirror }
    }
  }
  return [pscustomobject]@{ Hit = $false; Detail = 'no_bidirectional_tuple' }
}

function Write-Evidence {
  param(
    [string]$OutDir,
    [object]$Analysis,
    [string[]]$SyncNames,
    [string]$CaptureMode,
    [object]$SyncProof,
    [object]$ProbeResult,
    [object]$WindowInfo,
    [string]$ScopeRoot,
    [int]$ScopeProcessCount = -1
  )

  $scopeMode = -not [string]::IsNullOrWhiteSpace($ScopeRoot)
  $publicDests = New-Object System.Collections.Generic.List[string]
  $outOfScopePublic = New-Object System.Collections.Generic.List[string]
  $allOutbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Tx' })
  $inbound = @($Analysis.Events | Where-Object { $_.Direction -eq 'Rx' })
  if ($scopeMode) {
    $outbound = @($allOutbound | Where-Object { $_.Scope -eq 'In' })
    $outOfScope = @($allOutbound | Where-Object { $_.Scope -eq 'Out' })
    $undetermined = @($allOutbound | Where-Object { $_.Scope -eq 'Undetermined' })
    $ambiguous = @($allOutbound | Where-Object { $_.Scope -eq 'Ambiguous' })
    $unattributable = @($ambiguous)
    $scopedEvents = @($Analysis.Events | Where-Object { $_.Scope -eq 'In' })
  } else {
    $outbound = $allOutbound
    $outOfScope = @()
    $undetermined = @()
    $ambiguous = @($allOutbound | Where-Object { $_.Process -eq '(ambiguous)' })
    $unattributable = @($allOutbound | Where-Object { $_.Process -eq '' -or $_.Process -eq '(ambiguous)' })
    $scopedEvents = [object[]]$Analysis.Events
  }
  if ($scopeMode) {
    foreach ($outsideEvt in ($outOfScope + $undetermined)) {
      if (-not $outsideEvt.Private -and -not $outOfScopePublic.Contains($outsideEvt.Dest)) {
        [void]$outOfScopePublic.Add($outsideEvt.Dest)
      }
    }
  }

  $summary = @()
  $summary += 'protocol,direction,dest,process,count,private'

  foreach ($group in ($scopedEvents | Group-Object -Property Protocol, Direction, Dest, Process | Sort-Object Name)) {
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
  # 非 TCP/UDP 报文没有端口可言，但仍可能发往公网；只要目的主机可解析就计入。
  foreach ($host_ in $Analysis.OtherPublic) {
    if ($scopeMode) {
      if (-not $outOfScopePublic.Contains($host_)) { $outOfScopePublic.Add($host_) }
    } elseif (-not $publicDests.Contains($host_)) {
      $publicDests.Add($host_)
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

  if ($scopeMode) {
    $outScopeLines = @('protocol,local,dest,process,path,scope')
    $outScopeLines += (@($outOfScope) + @($undetermined) | Sort-Object Protocol, Source, Dest -Unique |
      ForEach-Object { '{0},{1},{2},{3},{4},{5}' -f $_.Protocol, $_.Source, $_.Dest, $_.Process, $_.ProcessPaths, $_.Scope })
    $outScopeLines += @($outOfScopePublic | Sort-Object | ForEach-Object { 'OTHER,,{0},,,Out' -f $_ })
    [System.IO.File]::WriteAllLines((Join-Path $OutDir 'egress-out-of-scope.txt'), $outScopeLines, [System.Text.Encoding]::UTF8)
  }

  $syncIntranet = @($outbound | Where-Object {
    $_.Private -and (Test-SyncProcessName -Name $_.Process -Names $SyncNames)
  })

  $reasons = New-Object System.Collections.Generic.List[string]
  if ($Analysis.PacketLines -eq 0 -and $Analysis.Unparsed -eq 0 -and $Analysis.OtherProtocol -eq 0) {
    $reasons.Add('empty_capture')
  }
  if ($Analysis.Unparsed -gt 0) { $reasons.Add('parse_failures') }
  if ($allOutbound.Count -eq 0) { $reasons.Add('no_outbound_events') }
  if ($unattributable.Count -gt 0) { $reasons.Add('unattributable_outbound_traffic') }
  if ($scopeMode -and $ScopeProcessCount -eq 0) { $reasons.Add('scope_processes_missing') }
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
    ('offloaded_tx_lines=' + $Analysis.OffloadedTx),
    ('dropped_lines=' + $Analysis.DroppedLines),
    ('outbound_events=' + $outbound.Count),
    ('inbound_events=' + $inbound.Count),
    ('unparsed_lines=' + $Analysis.Unparsed),
    ('unattributable_outbound=' + $unattributable.Count),
    ('ambiguous_outbound=' + $ambiguous.Count),
    ('sync_intranet_events=' + $syncIntranet.Count),
    ('public_destinations=' + $publicDests.Count)
  )

  if ($scopeMode) {
    $verdictLines += @(
      ('scope_root=' + $ScopeRoot),
      ('scope_processes_seen=' + $ScopeProcessCount),
      ('all_outbound_events=' + $allOutbound.Count),
      ('out_of_scope_outbound=' + $outOfScope.Count),
      ('scope_undetermined_outbound=' + $undetermined.Count),
      ('out_of_scope_public_destinations=' + $outOfScopePublic.Count)
    )
  }

  if ($null -ne $ProbeResult) {
    $verdictLines += ('format_probe_hit=' + $ProbeResult.Hit)
    $verdictLines += ('format_probe_detail=' + $ProbeResult.Detail)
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
$script:ProcessPathCache = @{}
$script:ScopePids = New-Object 'System.Collections.Generic.HashSet[int]'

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
  Add-Attribution -Analysis $analysis -Samples (Read-AttributionMap -Path $AttributionCsv) `
    -ScopeRoot $ScopeRoot

  $windowStartUtc = ConvertTo-ComparableTime $WindowStart
  $windowEndUtc = ConvertTo-ComparableTime $WindowEnd
  $syncProof = Test-SyncProof -Path $SyncEvidence -WindowStartUtc $windowStartUtc -WindowEndUtc $windowEndUtc

  $probeResult = $null
  if ($FormatProbe) {
    $probeResult = Test-FormatProbe -Analysis $analysis -LocalAddresses (Get-LocalAddressSet)
  }

  $windowInfo = $null
  if (-not [string]::IsNullOrWhiteSpace($WindowStart) -or -not [string]::IsNullOrWhiteSpace($WindowEnd)) {
    $windowInfo = [pscustomobject]@{ Start = $WindowStart; End = $WindowEnd; Components = 'n/a' }
  }

  $result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames `
    -CaptureMode 'analyze' -SyncProof $syncProof -ProbeResult $probeResult -WindowInfo $windowInfo `
    -ScopeRoot $ScopeRoot -ScopeProcessCount -1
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
& pktmon.exe start --capture --type flow --comp $CaptureComponents --pkt-size 128 --file $etlPath | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Error 'pktmon start failed; capture window not established.'
  exit 1
}

$captureStart = Get-Date
Write-Host ("Capturing TCP/UDP events for {0} seconds; components: {1}; syncthing processes: {2}" -f
  $DurationSeconds, $CaptureComponents, $syncthingAtStart)

# 抓包窗口内持续采样本地端口归属；同步连接是长连接，采样周期即可覆盖。
$attribution = @{}
$captureDeadline = $captureStart.AddSeconds($DurationSeconds)
while ((Get-Date) -lt $captureDeadline) {
  Add-SocketSnapshot -Samples $attribution -ScopeRoot $ScopeRoot
  Start-Sleep -Seconds 1
}

& pktmon.exe stop | Out-Null
$captureEnd = Get-Date
$syncthingAtEnd = @(Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue).Count

& pktmon.exe etl2txt $etlPath --out $textPath | Out-Null
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $textPath) -or (Get-Item -LiteralPath $textPath).Length -eq 0) {
  Write-Error 'pktmon etl2txt failed; raw ETL retained but no text evidence.'
  exit 1
}

Write-AttributionMap -OutDir $OutputDir -Samples $attribution

$analysis = Get-EgressEvents -TextPath $textPath
Add-Attribution -Analysis $analysis -Samples $attribution -ScopeRoot $ScopeRoot

$syncProof = Test-SyncProof -Path $SyncEvidence `
  -WindowStartUtc $captureStart.ToUniversalTime() -WindowEndUtc $captureEnd.ToUniversalTime()

$probeResult = $null
if ($FormatProbe) {
  $probeResult = Test-FormatProbe -Analysis $analysis -LocalAddresses (Get-LocalAddressSet)
}

$windowInfo = [pscustomobject]@{
  Start = $captureStart.ToString('o')
  End = $captureEnd.ToString('o')
  Components = $CaptureComponents
}

$result = Write-Evidence -OutDir $OutputDir -Analysis $analysis -SyncNames $SyncProcessNames `
  -CaptureMode 'capture' -SyncProof $syncProof -ProbeResult $probeResult -WindowInfo $windowInfo `
  -ScopeRoot $ScopeRoot -ScopeProcessCount $script:ScopePids.Count

Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_start=' + $syncthingAtStart)
Add-Content -LiteralPath (Join-Path $OutputDir 'egress-verdict.txt') -Value ('syncthing_processes_end=' + $syncthingAtEnd)

Write-Host ("Events: {0}; public destinations: {1}; verdict: {2}; evidence: {3}" -f
  $analysis.Events.Count, $result.PublicDests.Count, $result.Verdict, $OutputDir)
exit (Get-VerdictExitCode $result.Verdict)
