<#
.SYNOPSIS
    Copies a published Stash release to the OneDrive deploy folder as one set:
    the setup MSI, SHA256SUMS.txt, the changelog and the readme.

.DESCRIPTION
    The four files always go out together, and they all come from the same
    version:
      * Stash-<v>-setup.msi and SHA256SUMS.txt are downloaded from the published
        GitHub release v<v>, so the hash matches what was published byte for
        byte. They are not rebuilt locally.
      * README.md, CHANGELOG.md and the screenshots the readme shows (docs\*.png)
        are taken from the v<v> tag, not the working tree, so they describe the
        version being deployed. If the tag predates CHANGELOG.md, the working
        tree's copy is used, and it still has to contain a section for <v>.

    Everything is first gathered and checked in a temporary folder. The deploy
    folder is only touched once the whole set is present and the MSI matches
    its checksum. Older Stash-*.msi files are then removed from the deploy
    folder, so the SHA256SUMS.txt there never sits next to an installer it does
    not describe.

    Requires the GitHub CLI (gh), signed in, and a release that already exists.
    To publish one, see "Releasing" in README.md.

.NOTES
    Run:  powershell -ExecutionPolicy Bypass -File deploy.ps1
          powershell -ExecutionPolicy Bypass -File deploy.ps1 -Version 1.7.0
#>
[CmdletBinding()]
param(
    # Defaults to <Version> in src\Stash\Stash.csproj.
    [string] $Version,

    # Defaults to "Mission Control\Stash" in your work OneDrive.
    [string] $Destination
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot

# --- Version and destination --------------------------------------------------
if (-not $Version) {
    $csproj = [xml](Get-Content (Join-Path $root 'src\Stash\Stash.csproj'))
    $Version = ($csproj.Project.PropertyGroup.Version | Where-Object { $_ }) -as [string]
    if (-not $Version) { throw "No <Version> in Stash.csproj." }
}
$tag = "v$Version"

if (-not $Destination) {
    $oneDrive = if ($env:OneDriveCommercial) { $env:OneDriveCommercial } else { $env:OneDrive }
    if (-not $oneDrive) { throw "OneDrive is not set up on this account. Pass -Destination." }
    $Destination = Join-Path $oneDrive 'Mission Control\Stash'
}

Write-Host "Deploying Stash $Version to $Destination" -ForegroundColor Cyan

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw "The GitHub CLI (gh) is required to download the release."
}

function Test-GitObject([string] $spec) {
    # Windows PowerShell turns a native command's stderr into a terminating
    # error under 'Stop', even with 2>$null, so relax it for the probe.
    $ErrorActionPreference = 'Continue'
    & git cat-file -e $spec 2>$null
    return ($LASTEXITCODE -eq 0)
}

$msiName = "Stash-$Version-setup.msi"
$sumsName = 'SHA256SUMS.txt'

# A fresh, empty staging folder that nothing else writes to.
$stage = Join-Path ([IO.Path]::GetTempPath()) ("stash-deploy-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $stage | Out-Null

Push-Location $root
try {
    # --- Release assets -----------------------------------------------------
    Write-Host "Downloading $msiName and $sumsName from release $tag..." -ForegroundColor Cyan
    & gh release download $tag --pattern $msiName --pattern $sumsName --dir $stage
    if ($LASTEXITCODE -ne 0) {
        throw "Could not download release $tag. Is it published? Tag v$Version and let the Release workflow finish first."
    }

    foreach ($name in $msiName, $sumsName) {
        if (-not (Test-Path (Join-Path $stage $name))) { throw "Release $tag has no $name." }
    }

    # --- Readme, changelog and screenshots from the tag -----------------------
    if (-not (Test-GitObject "${tag}^{commit}")) {
        throw "Tag $tag is not in this clone. Run: git fetch --tags"
    }

    $fromTag = @('README.md')
    $changelogInTag = Test-GitObject "${tag}:CHANGELOG.md"
    if ($changelogInTag) { $fromTag += 'CHANGELOG.md' }
    if (Test-GitObject "${tag}:docs") { $fromTag += 'docs' }

    # git archive keeps binary files intact. Piping git show through
    # PowerShell would re-encode the PNGs and corrupt them.
    $zip = Join-Path $stage 'docs-from-tag.zip'
    & git archive --format=zip -o $zip $tag @fromTag
    if ($LASTEXITCODE -ne 0) { throw "git archive of $tag failed." }
    Expand-Archive -Path $zip -DestinationPath $stage
    Remove-Item $zip

    if (-not $changelogInTag) {
        Write-Warning "$tag predates CHANGELOG.md, so the working-tree copy is used."
        Copy-Item (Join-Path $root 'CHANGELOG.md') $stage
    }

    # The readme refers to docs\*.png. Anything else in docs\ is not shipped.
    $docs = Join-Path $stage 'docs'
    if (Test-Path $docs) {
        Get-ChildItem $docs -Recurse -File | Where-Object { $_.Extension -ne '.png' } | Remove-Item
    }
} finally {
    Pop-Location
}

# --- Check the set before touching the destination ----------------------------
$required = $msiName, $sumsName, 'README.md', 'CHANGELOG.md'
$missing = $required | Where-Object { -not (Test-Path (Join-Path $stage $_)) }
if ($missing) { throw "Not deploying: missing $($missing -join ', ')." }

$changelog = Get-Content (Join-Path $stage 'CHANGELOG.md')
$heading = '^##\s+\[?' + [regex]::Escape($Version) + '\]?(\s|$)'
if (-not ($changelog -match $heading)) {
    throw "Not deploying: CHANGELOG.md has no '## [$Version]' section."
}

function Get-ExpectedHash([string] $sumsPath, [string] $fileName) {
    foreach ($line in Get-Content $sumsPath) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -eq $fileName) {
            return $Matches[1].ToLowerInvariant()
        }
    }
    throw "$sumsPath has no entry for $fileName."
}

$expected = Get-ExpectedHash (Join-Path $stage $sumsName) $msiName
$actual = (Get-FileHash (Join-Path $stage $msiName) -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -ne $expected) {
    throw "Not deploying: $msiName hashes to $actual but $sumsName says $expected."
}
Write-Host "Checksum matches." -ForegroundColor DarkGray

# --- Deploy -------------------------------------------------------------------
if (-not (Test-Path $Destination)) {
    New-Item -ItemType Directory $Destination -Force | Out-Null
}

# Older installers would sit next to a SHA256SUMS.txt that does not list them.
Get-ChildItem $Destination -Filter 'Stash-*.msi' -File |
    Where-Object { $_.Name -ne $msiName } |
    ForEach-Object {
        Write-Host "Removing older $($_.Name)" -ForegroundColor DarkGray
        Remove-Item $_.FullName -Force
    }

Copy-Item (Join-Path $stage '*') $Destination -Recurse -Force

# Check the copy that OneDrive will sync, not the staging copy.
$deployed = (Get-FileHash (Join-Path $Destination $msiName) -Algorithm SHA256).Hash.ToLowerInvariant()
if ($deployed -ne $expected) {
    throw "The copy in $Destination does not match its checksum. Re-run the deploy."
}

Remove-Item $stage -Recurse -Force

Write-Host ""
Write-Host "Deployed Stash $Version to $Destination" -ForegroundColor Green
Get-ChildItem $Destination | Format-Table Name, Length, LastWriteTime -AutoSize
