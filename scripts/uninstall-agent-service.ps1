<#
.SYNOPSIS
    Removes the DeepSync.Agent.exe Windows service.

.DESCRIPTION
    Refuses to delete a service in any active or transitional state unless
    -Force is given. With -Force it waits for a confirmed stopped state before
    deleting via sc.exe and confirms removal. Requires elevation.

    Usage:
        powershell -File scripts\uninstall-agent-service.ps1
        powershell -File scripts\uninstall-agent-service.ps1 -Force
        powershell -File scripts\uninstall-agent-service.ps1 -Force -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ServiceName = 'DeepSyncAgent',

    [switch]$Force,

    [int]$TimeoutSec = 30
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Info([string]$m) { Write-Host "[INFO] $m" -ForegroundColor Cyan }
function Ok([string]$m)   { Write-Host "[ OK ] $m" -ForegroundColor Green }

# WHY: sc.exe reports failure through $LASTEXITCODE, not the error stream.
function Invoke-Sc([string[]]$ScArgs, [string]$Action) {
    $result   = & sc.exe @ScArgs
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw ("sc.exe {0} failed (exit code {1}): {2}" -f $Action, $exitCode, ($result -join ' | '))
    }
    return $result
}

# ---------------------------------------------------------------- 1. existence check
$existing = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($null -eq $existing) {
    Info "Service '$ServiceName' is not installed; nothing to do."
    exit 0
}
Info "Service '$ServiceName' found (status: $($existing.Status))."

# ---------------------------------------------------------------- 2. stop if needed
if ($existing.Status -ne 'Stopped') {
    if (-not $Force) {
        throw "Service '$ServiceName' is $($existing.Status). Re-run with -Force to stop and delete it."
    }
    if ($PSCmdlet.ShouldProcess($ServiceName, 'Stop active service')) {
        if ($existing.Status -ne 'StopPending') {
            Invoke-Sc @('stop', $ServiceName) 'stop'
        }
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        do {
            $current = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
            if ($null -eq $current -or $current.Status -eq 'Stopped') {
                Ok "Service '$ServiceName' stopped."
                break
            }
            Start-Sleep -Milliseconds 500
        } while ((Get-Date) -lt $deadline)

        if ($null -eq $current) {
            Info "Service '$ServiceName' disappeared while stopping; nothing left to delete."
            exit 0
        }
        if ($current.Status -ne 'Stopped') {
            throw "Timed out after ${TimeoutSec}s waiting for service '$ServiceName' to stop."
        }
    }
}

# ---------------------------------------------------------------- 3. delete + confirm
if ($PSCmdlet.ShouldProcess($ServiceName, 'Delete service')) {
    Invoke-Sc @('delete', $ServiceName) 'delete'
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $current = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($null -eq $current) {
            Ok "Service '$ServiceName' deleted and confirmed gone."
            break
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)

    if ($null -ne $current) {
        throw "Service '$ServiceName' still present after ${TimeoutSec}s following delete."
    }
}

Info ("Summary: service='{0}', force={1}" -f $ServiceName, $Force.IsPresent)
