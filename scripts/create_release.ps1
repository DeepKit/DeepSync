<#
.SYNOPSIS
    Publishes a packaged DeepSync release zip as a GitHub release.

.DESCRIPTION
    Rewrite of the old create_release.ps1. What was wrong with the old one:

      1. A live GitHub PAT (gho_...) was hardcoded on line 1. The file was
         gitignored, so it never entered history, but it sat in plaintext on disk
         and in every backup/sync of this repo. It also expires silently, and the
         failure looks like an auth bug rather than a stale token.
      2. $TAG was pinned to v1.1.1 and $ZIP_PATH to the matching 1.1.1 filename,
         so releasing any other version needed an edit rather than a flag.
      3. Release notes were three hardcoded bullets about Sentry support and
         compiler fixes - both long since delivered. Every release re-announced
         the same stale list.
      4. draft=$false: the script published the moment it was invoked. One run
         against the wrong tag and a real release existed on the public repo.
      5. It only POSTed a release and uploaded a pre-existing zip; it never built
         or packaged, so its output was only as good as whatever was sitting in
         dist\ already.

    This version authenticates through the `gh` CLI (system credential manager, no
    token in any file), takes the version as a parameter, extracts the release notes
    for that version out of docs/CHANGELOG.md, and defaults to a DRAFT. Publishing
    is an explicit, separate -Publish switch.

    Publishing a release is an owner-authorized action. This script does not decide
    that; it only makes the action safe to run once authorized.

    Usage:
        powershell -File scripts\create_release.ps1 -Version 2.0.0.0
        powershell -File scripts\create_release.ps1 -Version 2.0.0.0 -Publish
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    # Left empty, this is derived from `git remote get-url origin`. The old script
    # hardcoded 'fuyi4it/syncLocal', which now redirects to DeepKit/syncLocal - a
    # private repo last pushed 2025-12-05. The source actually lives in
    # DeepKit/DeepSync (public). Hardcoding it meant a release could land on a repo
    # nobody was watching, and nothing in the output would look wrong.
    [string]$Repo = '',

    [string]$ZipPath,

    [string]$ChangelogPath,

    # Draft until explicitly overridden. See .DESCRIPTION item 4.
    [switch]$Publish,

    # Print the exact gh invocation without touching GitHub. Use this to verify
    # the notes extraction and the command shape.
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
Set-StrictMode -Version Latest

# NOTE: deliberately not $ErrorActionPreference='Stop'. gh writes genuine
# diagnostics ("github.com', version output, tag-not-found) to stderr; with Stop,
# PowerShell converts each merged ErrorRecord into a terminating error and aborts
# before our own Fail() message, which would make "tag already exists" look like a
# script crash. Every gh invocation below is followed by an explicit
# $LASTEXITCODE check instead.

# $PSScriptRoot is empty during parameter-default evaluation when [CmdletBinding()]
# is present on Windows PowerShell 5.1, so resolve it here, after binding.
$ScriptDir  = $PSScriptRoot
$RepoRoot   = (Resolve-Path (Join-Path $ScriptDir '..')).Path
if (-not $ZipPath)       { $ZipPath       = Join-Path $RepoRoot ("dist\DeepSync-$Version-win64-portable.zip") }
if (-not $ChangelogPath) { $ChangelogPath = Join-Path $RepoRoot 'docs\CHANGELOG.md' }

function Info([string]$m) { Write-Host "[INFO] $m" -ForegroundColor Cyan }
function Ok([string]$m)   { Write-Host "[ OK ] $m" -ForegroundColor Green }
function Fail([string]$m) { Write-Host "[FAIL] $m" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------- 0. preconditions
# Resolve gh.exe explicitly. On this machine the Git-bash shim at
# C:\Program Files\Git\usr\bin\gh shadows the native Windows CLI, and invoking it
# from PowerShell fails with "CantActivateDocumentInPipeline" - an error that says
# nothing about the real cause. The known Windows install paths are checked first.
function Resolve-GhCli {
    foreach ($candidate in @(
        'C:\Program Files\GitHub CLI\gh.exe',
        'C:\Program Files (x86)\GitHub CLI\gh.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\GitHub CLI\gh.exe')
    )) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    $onPath = Get-Command gh.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { return $onPath.Source }
    return $null
}

$gh = Resolve-GhCli
if (-not $gh) {
    Fail 'gh CLI not found. Install https://cli.github.com/ and run "gh auth login" first.'
}
Info "Using gh: $gh"

# Auth check: use --active, not the bare `gh auth status`. This machine has a
# second keyring account (ODDFounder) whose token is invalid; `gh auth status`
# reports the keyring as a whole and exits 1 even though the ACTIVE account is
# perfectly fine. The precheck would then reject a machine that can publish.
$authOut = & $gh auth status --active 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host ($authOut -join "`n")
    Fail 'gh is not authenticated for the active account. Run "gh auth login" first.'
}
Ok ("gh authenticated: " + (($authOut | Where-Object { $_ -match 'Logged in' }) -join '; '))

# Repo slug: derive from origin when not given explicitly.
if (-not $Repo) {
    Push-Location $RepoRoot
    try { $originUrl = (git remote get-url origin 2>$null) } finally { Pop-Location }
    if ($originUrl -match 'github\.com[:/](.+?)(?:\.git)?/?$') {
        $Repo = $Matches[1]
    } else {
        Fail ("Could not derive a GitHub repo from origin remote ('$originUrl'). Pass -Repo owner/name explicitly.")
    }
}
Info "Target repo: $Repo"

$Version = $Version.TrimStart('v')

# Two version spellings on purpose: the exe carries a four-part FILE version
# (1.1.3.0, what Sentry reports) while tags/titles use the three-part marketing
# version (1.1.3, what the CHANGELOG keys sections by). Keep both.
$FileVersion     = $Version
$DisplayVersion  = if ($Version -match '^(\d+\.\d+\.\d+)\.\d+$') { $Matches[1] } else { $Version }
$Tag = "v$DisplayVersion"

if (-not (Test-Path -LiteralPath $ZipPath)) {
    Fail ("Release zip not found: {0}`nRun: powershell -File scripts\package.ps1 -Version {1}" -f $ZipPath, $FileVersion)
}
$zipSizeMB = [math]::Round(((Get-Item -LiteralPath $ZipPath).Length / 1MB), 1)
Ok "Asset: $ZipPath ($zipSizeMB MB)"

# ---------------------------------------------------------------- 1. notes from CHANGELOG
# Extract the section for this version. If the CHANGELOG has no such section the
# release is not ready and the script must say so, not silently ship empty notes.
Info "Extracting release notes for $DisplayVersion from docs/CHANGELOG.md..."
if (-not (Test-Path -LiteralPath $ChangelogPath)) { Fail "Changelog not found: $ChangelogPath" }

# The CHANGELOG keys sections by marketing version ('## [1.1.3]') while the exe
# carries a four-part file version (1.1.3.0). Compare against both spellings, with
# and without the leading 'v', so neither form is a false "no notes found".
$versionAliases = @($FileVersion, $DisplayVersion)
$versionAliases = $versionAliases | Select-Object -Unique

$notes  = New-Object System.Collections.Generic.List[string]
$inSection = $false
foreach ($line in (Get-Content -LiteralPath $ChangelogPath)) {
    if ($line -match '^##\s+\[?([0-9][^\]\s]*)\]?') {
        if ($inSection) { break }
        $inSection = ($versionAliases -contains $Matches[1])
        continue
    }
    if ($inSection) { $notes.Add($line) | Out-Null }
}

# Internal development commentary is a blockquote inside the leading blank+quote
# run of the section. It is provenance for us, not for customers - the 1.1.3 note
# literally reads "1.1.3 尚未发版", which contradicts being 1.1.3's release notes.
while ($notes.Count -gt 0 -and (
        $notes[0].TrimStart().StartsWith('>') -or
        [string]::IsNullOrWhiteSpace($notes[0]))) {
    $notes.RemoveAt(0)
}
while ($notes.Count -gt 0 -and [string]::IsNullOrWhiteSpace($notes[$notes.Count - 1])) { $notes.RemoveAt($notes.Count - 1) }

if ($notes.Count -eq 0) {
    Fail ("No '## [$DisplayVersion]' section found in CHANGELOG.md. Add one before releasing - empty notes are not publishable.")
}
Ok "Found $($notes.Count) lines of release notes (section '$DisplayVersion')."

# ---------------------------------------------------------------- 2. tag hygiene
if ($DryRun) {
    Ok 'Dry run: skipping the remote tag check.'
} else {
    Info "Checking tag $Tag on $Repo..."
    $existing = & $gh release view $Tag --repo $Repo --json tagName,isDraft 2>&1
    if ($LASTEXITCODE -eq 0) {
        $state = $existing | ConvertFrom-Json
        if ($state.isDraft) {
            Write-Host ''
            Write-Host "A DRAFT release for $Tag already exists." -ForegroundColor Yellow
            Write-Host "To replace it:" -ForegroundColor Yellow
            Write-Host "    gh release delete $Tag --repo $Repo --yes" -ForegroundColor Yellow
            Fail 'Refusing to create a second release object for the same tag.'
        } else {
            Fail "Release $Tag is already PUBLISHED on $Repo. Move the tag instead of reusing it."
        }
    }
    Ok "Tag $Tag is free."
}

# ---------------------------------------------------------------- 3. create
$mode = if ($Publish) { 'PUBLISHED' } else { 'DRAFT' }
Info "Creating $mode release $Tag on $Repo..."

$notesFile = Join-Path $env:TEMP "deepsync-notes-$DisplayVersion.md"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($notesFile, ($notes -join "`n"), $utf8NoBom)

$ghArgs = @(
    'release', 'create', $Tag,
    '--repo', $Repo,
    '--title', "DeepSync $DisplayVersion",
    '--notes-file', $notesFile
)

if (-not $Publish) {
    $ghArgs += '--draft'
    Ok 'Draft mode. Nothing is public until re-run with -Publish.'
}
$ghArgs += $ZipPath

Info 'Would run:'
Write-Host ("    {0} {1}" -f (Split-Path $gh -Leaf), ($ghArgs -join ' '))

if ($DryRun) {
    Write-Host ''
    Ok "DRY RUN complete. Nothing was sent to GitHub."
    Write-Host ''
    Write-Host 'Release notes that would be used:' -ForegroundColor Yellow
    Write-Host ($notes -join "`n")
    Remove-Item -LiteralPath $notesFile -Force -ErrorAction SilentlyContinue
    exit 0
}

& $gh @ghArgs
if ($LASTEXITCODE -ne 0) { Fail "gh release create failed (exit $LASTEXITCODE)." }

Remove-Item -LiteralPath $notesFile -Force -ErrorAction SilentlyContinue

Write-Host ''
Ok "Release $Tag created ($mode)."
if (-not $Publish) {
    Write-Host ''
    Write-Host 'To publish after review:' -ForegroundColor Yellow
    Write-Host "    gh release edit $Tag --repo $Repo --draft=false" -ForegroundColor Yellow
}
exit 0
