<#
.SYNOPSIS
    Installs (or reconciles) DeepSync.Agent.exe as an auto-start Windows service.

.DESCRIPTION
    Idempotent wrapper around sc.exe. Existing services are reconciled in place
    for binary path, automatic startup and display name. A running old binary
    is stopped before a path change and restarted only when it was running or
    -StartAfterInstall is requested. Requires elevation.

    DeepSync.Agent.exe hosts the SCM entry point itself (src\core\uWindowsServiceHost.pas):
    SCM 启动时接管服务生命周期，控制台启动时退化回控制台模式，因此直接注册该
    可执行文件本身就是受支持的服务宿主，不需要额外的 service wrapper。

    Usage:
        powershell -File scripts\install-agent-service.ps1
        powershell -File scripts\install-agent-service.ps1 -StartAfterInstall -TimeoutSec 45
        powershell -File scripts\install-agent-service.ps1 -AgentPath 'C:\deploy\DeepSync.Agent.exe' -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ServiceName = 'DeepSyncAgent',

    # Empty by default: resolved from $PSScriptRoot after binding (see below).
    [string]$AgentPath = '',

    [string]$DisplayName = 'DeepSync Agent',

    [switch]$StartAfterInstall,

    [int]$TimeoutSec = 30
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# WHY: Windows PowerShell 5.1 evaluates parameter defaults before $PSScriptRoot
# is bound, so the repo-relative default cannot be expressed in the param block.
$ScriptDir = $PSScriptRoot
$RepoRoot  = (Resolve-Path (Join-Path $ScriptDir '..')).Path
if (-not $AgentPath) { $AgentPath = Join-Path $RepoRoot 'bin\DeepSync.Agent.exe' }
$AgentPath = [System.IO.Path]::GetFullPath($AgentPath)

function Info([string]$m) { Write-Host "[INFO] $m" -ForegroundColor Cyan }
function Ok([string]$m)   { Write-Host "[ OK ] $m" -ForegroundColor Green }

# WHY: a single choke point for the $LASTEXITCODE check; sc.exe reports failures
# via exit code even though it writes diagnostics to stdout, not the error stream.
function Invoke-Sc([string[]]$ScArgs, [string]$Action) {
    $result   = & sc.exe @ScArgs
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw ("sc.exe {0} failed (exit code {1}): {2}" -f $Action, $exitCode, ($result -join ' | '))
    }
    return $result
}

function Get-NormalizedPath([string]$p) {
    if ($null -eq $p) { return '' }
    $t = $p.Trim()
    if ($t.Length -ge 2 -and $t.StartsWith('"') -and $t.EndsWith('"')) {
        $t = $t.Substring(1, $t.Length - 2)
    }
    return $t.ToLowerInvariant()
}

function Wait-ServiceStatus([string]$Name, [string]$Status, [int]$Timeout) {
    $deadline = (Get-Date).AddSeconds($Timeout)
    do {
        $current = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -ne $current -and $current.Status -eq $Status) { return $current }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    return $current
}

function Assert-RunningServiceBinary([string]$Name, [string]$ExpectedPath) {
    $current = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $current -or $current.Status -ne 'Running') {
        throw "Service '$Name' is not RUNNING."
    }
    $svc = Get-CimInstance Win32_Service -Filter "Name='$($Name -replace "'", "''")'" -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.ProcessId -le 0) {
        throw "Service '$Name' has no running process to verify."
    }
    $process = Get-Process -Id $svc.ProcessId -ErrorAction SilentlyContinue
    $processInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$($svc.ProcessId)" -ErrorAction SilentlyContinue
    $actualPath = if ($null -ne $processInfo) { $processInfo.ExecutablePath } else { '' }
    if (-not $actualPath -and $null -ne $process) { $actualPath = $process.Path }
    if ((Get-NormalizedPath $actualPath) -ne (Get-NormalizedPath $ExpectedPath)) {
        throw "Service '$Name' is running '$actualPath', expected '$ExpectedPath'."
    }
}

# ---------------------------------------------------------------- 1. preconditions
if (-not (Test-Path -LiteralPath $AgentPath -PathType Leaf)) {
    throw "Agent executable not found: '$AgentPath'. Build DeepSync.Agent.exe or pass -AgentPath with an existing path."
}
Info "Agent executable: $AgentPath"

# ---------------------------------------------------------------- 2. reconcile service
$existing = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
$changed  = $false
$pathChanged = $false
$wasRunning = $false

if ($null -ne $existing) {
    $wasRunning = $existing.Status -eq 'Running'
    $wqlName = $ServiceName -replace "'", "''"
    $svc = Get-CimInstance Win32_Service -Filter "Name='$wqlName'" -ErrorAction SilentlyContinue
    $currentPath = if ($null -ne $svc) { $svc.PathName } else { '' }
    $currentStart = if ($null -ne $svc) { $svc.StartMode } else { '' }
    $currentDisplay = if ($null -ne $svc) { $svc.DisplayName } else { '' }
    $pathChanged = (Get-NormalizedPath $currentPath) -ne (Get-NormalizedPath $AgentPath)

    if ($pathChanged -and $existing.Status -ne 'Stopped') {
        if ($PSCmdlet.ShouldProcess($ServiceName, 'Stop old service process before changing binary path')) {
            if ($existing.Status -ne 'StopPending') {
                Invoke-Sc @('stop', $ServiceName) 'stop'
            }
            $stopped = Wait-ServiceStatus $ServiceName 'Stopped' $TimeoutSec
            if ($null -eq $stopped -or $stopped.Status -ne 'Stopped') {
                throw "Timed out after ${TimeoutSec}s waiting for service '$ServiceName' to stop before path update."
            }
            Ok "Service '$ServiceName' stopped before binary path update."
        }
    }

    if ($pathChanged -or $currentStart -ne 'Auto' -or $currentDisplay -ne $DisplayName) {
        if ($PSCmdlet.ShouldProcess($ServiceName, 'Reconcile binary path, automatic startup and display name')) {
            $configArgs = @('config', $ServiceName)
            if ($pathChanged) { $configArgs += @('binPath=', "`"$AgentPath`"") }
            if ($currentStart -ne 'Auto') { $configArgs += @('start=', 'auto') }
            if ($currentDisplay -ne $DisplayName) { $configArgs += @('displayName=', "`"$DisplayName`"") }
            Invoke-Sc $configArgs 'config'
            Ok "Reconciled configuration of '$ServiceName'."
            $changed = $true
        }
    } else {
        Info "Service '$ServiceName' already has the expected binary, startup mode and display name."
    }
} else {
    if ($PSCmdlet.ShouldProcess($ServiceName, "Create auto-start service with binary '$AgentPath'")) {
        Invoke-Sc @('create', $ServiceName, 'binPath=', "`"$AgentPath`"", 'start=', 'auto', 'displayName=', "`"$DisplayName`"") 'create'
        Ok "Created service '$ServiceName'."
        $changed = $true
    }
}

# ---------------------------------------------------------------- 3. start policy
$shouldStart = $StartAfterInstall -or ($null -ne $existing -and $pathChanged -and $wasRunning)
if ($shouldStart) {
    if ($PSCmdlet.ShouldProcess($ServiceName, 'Start service and wait for RUNNING')) {
        $current = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($null -eq $current -or $current.Status -ne 'Running') {
            Invoke-Sc @('start', $ServiceName) 'start'
            $current = Wait-ServiceStatus $ServiceName 'Running' $TimeoutSec
        }
        if ($null -eq $current -or $current.Status -ne 'Running') {
            throw "Timed out after ${TimeoutSec}s waiting for service '$ServiceName' to reach RUNNING."
        }
        Assert-RunningServiceBinary $ServiceName $AgentPath
        Ok "Service '$ServiceName' is RUNNING from '$AgentPath'."
    }
}

# ---------------------------------------------------------------- 4. summary
Info ("Summary: service='{0}', binary='{1}', displayName='{2}', reconfigured={3}, startRequested={4}" -f `
      $ServiceName, $AgentPath, $DisplayName, $changed, $StartAfterInstall.IsPresent)
