<#
.SYNOPSIS
Installs a locally numbered build of Adventurers Diary.

.DESCRIPTION
Installs AdventurersDiary and its load-on-demand archive companion as siblings
using the .pkgmeta exclusions. Their installed TOCs use a version such as
4.2.4-local.1. The local counter is tracked per upstream version in the
installation's backup directory. Each successful deployment saves a ZIP of
both installed addon folders in AddonBackups/AdventurersDiary/<version>/,
beside AddOns, as adventurers-diary-<version>.zip. Extract it into AddOns to
reinstall that build.

Private Cartography artwork in Art/Cartography is included in the local
add-on folder and its ZIP. Upgrades can carry forward installed pages or
import the pages from the earlier Cartography artwork add-on.

.PARAMETER Target
The AdventurersDiary directory in WoW's AddOns. The default is the existing
sibling installation when the checkout itself is in AddOns.

.PARAMETER WithDev
Keep development tooling and the TOC block that loads it.

.EXAMPLE
.\Dev\Deploy.ps1 -Target 'D:\Games\World of Warcraft\_forever_\Interface\AddOns\AdventurersDiary'
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Target,
    [switch]$WithDev
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$tocName = 'AdventurersDiary.toc'
$archiveName = 'AdventurersDiary_Archive'
$archiveToc = "$archiveName.toc"
$title = 'Adventurers Diary'
$legacyTitles = @("Adventurer$([char]0x2019)s Diary", 'Social Diary')
$versionLine = '^## Version:\s*(\S+)\s*$'

function Get-Version($Lines) {
    $versions = @($Lines | ForEach-Object {
        if ($_ -match $versionLine) { $Matches[1] }
    })
    if ($versions.Count -ne 1) { throw "Expected one version in the $title TOC." }
    return $versions[0]
}

function Get-LoadList($Lines) {
    $Lines | Where-Object { $_ -match '^\s*[^#\s]' } | ForEach-Object { $_.Trim() }
}

function Get-InstalledToc($Directory, $Toc, $Title, $LegacyTitles) {
    if (-not (Test-Path -LiteralPath $Directory)) { return }

    $file = Join-Path $Directory $Toc
    if ((Get-Item -LiteralPath $Directory -Force).LinkType -or
        (Test-Path -LiteralPath (Join-Path $Directory '.git')) -or
        -not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Target must be an installed $Title addon: $Directory"
    }
    $lines = [IO.File]::ReadAllLines($file)
    $titles = @($lines | ForEach-Object {
        if ($_ -match '^## Title:\s*(\S.*?)\s*$') { $Matches[1] }
    })
    if ($titles.Count -ne 1 -or $titles[0] -notin (@($Title) + $LegacyTitles)) {
        throw "The installed TOC does not identify $Title at $Directory"
    }
    $lines
}

function Copy-CartographyArtwork($Source, $Destination, $Manifest) {
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    foreach ($file in $Manifest.Pages.Keys) {
        $page = Join-Path $Source $file
        $copy = Join-Path $Destination $file
        if (-not (Test-Path -LiteralPath $page -PathType Leaf)) {
            throw "Missing Cartography artwork page: $page"
        }
        Copy-Item -LiteralPath $page -Destination $copy
        if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $Manifest.Pages[$file]) {
            throw "Cartography artwork page does not match the prepared reference: $page"
        }
    }
}

function Copy-OutingArtwork($Source, $Destination, $Manifest) {
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    $files = @(Get-ChildItem -LiteralPath $Source -File | Sort-Object Name)
    if ($files.Count -ne $Manifest.FileCount -or ($files.Name -notmatch '^\d+_(draft|ivory[1-3]|finish[1-3]|blocks[1-3])\.tga$')) {
        throw 'The local outing artwork does not match its file list.'
    }
    $entries = foreach ($file in $files) {
        $copy = Join-Path $Destination $file.Name
        Copy-Item -LiteralPath $file.FullName -Destination $copy
        $hash = (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash.ToLowerInvariant()
        "$($file.Name)=$hash"
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($entries -join "`n"))
        $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
    if ($hash -ne $Manifest.Sha256) { throw 'The local outing artwork failed its checksum.' }
}

if (-not $Target) {
    $checkoutParent = Split-Path $repo -Parent
    $Target = Join-Path $checkoutParent 'AdventurersDiary'
    if ((Split-Path $checkoutParent -Leaf) -ne 'AddOns' -or
        -not (Test-Path -LiteralPath (Join-Path $Target $tocName) -PathType Leaf)) {
        throw 'Pass -Target with the path to your WoW AddOns\AdventurersDiary directory.'
    }
}
$Target = [IO.Path]::GetFullPath($Target).TrimEnd('\', '/')
if ((Split-Path $Target -Leaf) -ne 'AdventurersDiary' -or $Target -ieq $repo) {
    throw "Target must be an addon directory named AdventurersDiary: $Target"
}
$parent = (Resolve-Path -LiteralPath (Split-Path $Target -Parent)).Path
$Target = Join-Path $parent 'AdventurersDiary'
$archiveTarget = Join-Path $parent $archiveName
$backupRoot = Join-Path (Split-Path $parent -Parent) 'AddonBackups'
$backups = Join-Path $backupRoot 'AdventurersDiary'
$oldBackups = @(
    (Join-Path $parent '.adventurers-diary-install-backups')
    (Join-Path $parent '.social-diary-install-backups')
)
foreach ($legacyAddon in 'social_diary', 'social_diary_archive') {
    if (Test-Path -LiteralPath (Join-Path $parent $legacyAddon)) {
        throw 'Follow the upgrade instructions in README.md to copy your saves and move the old addon folders out of AddOns before installing.'
    }
}
if (-not $PSCmdlet.ShouldProcess($parent, "Install and archive the next locally numbered $title build")) {
    return
}

foreach ($directory in $backupRoot, $backups) {
    if ((Test-Path -LiteralPath $directory) -and (Get-Item -LiteralPath $directory -Force).LinkType) {
        throw "Backup directory is a link: $directory"
    }
}
[IO.Directory]::CreateDirectory($backups) | Out-Null
$lockPath = Join-Path $backups '.deploy.lock'
if ((Test-Path -LiteralPath $lockPath) -and (Get-Item -LiteralPath $lockPath -Force).LinkType) {
    throw "Deployment lock is a link: $lockPath"
}
try {
    $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
}
catch [IO.IOException] {
    throw "Could not lock the $title installation at $lockPath. $($_.Exception.Message)"
}

try {
    $oldLines = @(Get-InstalledToc $Target $tocName $title $legacyTitles)
    $legacyArchiveTitles = @($legacyTitles | ForEach-Object { "$_ Archive" })
    $oldArchiveLines = @(Get-InstalledToc $archiveTarget $archiveToc "$title Archive" $legacyArchiveTitles)

    $sourceLines = [IO.File]::ReadAllLines((Join-Path $repo $tocName))
    $upstream = Get-Version $sourceLines
    if ($upstream -notmatch '^v?[0-9][0-9A-Za-z.+_-]*$' -or $upstream -match '-local\.[0-9]+$') {
        throw "Expected the upstream version in the source TOC: $upstream"
    }
    $localPattern = '^' + [regex]::Escape($upstream) + '-local\.([0-9]+)$'
    $last = 0L
    $knownBuilds = @(Get-ChildItem -LiteralPath $backups -Directory | Select-Object -ExpandProperty Name)
    foreach ($directory in $oldBackups) {
        if (Test-Path -LiteralPath $directory -PathType Container) {
            $knownBuilds += @(Get-ChildItem -LiteralPath $directory -Directory | Select-Object -ExpandProperty Name)
        }
    }
    if ($oldLines.Count) { $knownBuilds += Get-Version $oldLines }
    if ($oldArchiveLines.Count) { $knownBuilds += Get-Version $oldArchiveLines }
    foreach ($known in $knownBuilds) {
        if ($known -match $localPattern) { $last = [Math]::Max($last, [long]$Matches[1]) }
    }
    $version = "$upstream-local.$($last + 1)"
    $completed = Join-Path $backups $version

    # .pkgmeta's * patterns match within a directory.
    $ignore = @()
    $inIgnore = $false
    foreach ($line in Get-Content -LiteralPath (Join-Path $repo '.pkgmeta')) {
        if ($line -match '^\S') { $inIgnore = $line -match '^ignore:'; continue }
        if ($inIgnore -and $line -match '^\s*-\s*(.+?)\s*$') {
            $pattern = $Matches[1].Trim('"', "'")
            if ($WithDev -and ($pattern -eq 'Dev' -or $pattern -like 'Features/*Dev.lua')) { continue }
            $ignore += '^' + [regex]::Escape($pattern).Replace('\*', '[^/]*') + '(/|$)'
        }
    }

    $files = git -C $repo -c core.quotepath=false ls-files --cached --others --exclude-standard
    if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
    $files = @($files | Where-Object {
        $relative = $_
        $relative -notmatch '(^|/)\.' -and
            -not ($ignore | Where-Object { $relative -match $_ }) -and
            (Test-Path -LiteralPath (Join-Path $repo $relative) -PathType Leaf)
    })
    $commit = git -C $repo rev-parse --short HEAD
    if ($LASTEXITCODE -ne 0) { throw 'git rev-parse failed' }
    $changes = git -C $repo status --porcelain
    if ($LASTEXITCODE -ne 0) { throw 'git status failed' }
    $dirty = if ($changes) { ' + uncommitted changes' }

    $transaction = Join-Path $backups ('.pending-' + [guid]::NewGuid())
    $stage = Join-Path $transaction 'staged'
    $previous = Join-Path $transaction 'previous'
    $archiveStage = Join-Path $transaction 'staged-archive'
    $archivePrevious = Join-Path $transaction 'previous-archive'
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    [IO.Directory]::CreateDirectory($archiveStage) | Out-Null

    $artworkPath = 'Art/Cartography'
    $artworkSource = @(
        (Join-Path $repo $artworkPath)
        (Join-Path $Target $artworkPath)
        (Join-Path $parent 'SocialDiaryCartographyArt/Art')
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Container } | Select-Object -First 1
    $artwork = $null
    if ($artworkSource) {
        $artwork = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'CartographyArtwork.psd1')
        Copy-CartographyArtwork $artworkSource (Join-Path $stage $artworkPath) $artwork
    }
    $outingPath = 'Art/Cartography/Outing'
    $outingSource = @((Join-Path $repo $outingPath), (Join-Path $Target $outingPath)) |
        Where-Object { Test-Path -LiteralPath $_ -PathType Container } | Select-Object -First 1
    $outing = $null
    if ($outingSource) {
        $outing = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'OutingArtwork.psd1')
        Copy-OutingArtwork $outingSource (Join-Path $stage $outingPath) $outing
    }

    foreach ($relative in $files) {
        $destination = if ($relative.StartsWith("$archiveName/", [StringComparison]::Ordinal)) {
            Join-Path $archiveStage $relative.Substring($archiveName.Length + 1)
        } else {
            Join-Path $stage $relative
        }
        [IO.Directory]::CreateDirectory((Split-Path $destination -Parent)) | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo $relative) -Destination $destination
    }

    $skip = $false
    $lines = foreach ($line in $sourceLines) {
        if (-not $WithDev -and $line -eq '#@do-not-package@') { $skip = $true; continue }
        if (-not $WithDev -and $line -eq '#@end-do-not-package@') { $skip = $false; continue }
        if ($skip) { continue }
        if ($line -match $versionLine) {
            "## Version: $version"
            if ($artwork) { "## X-Cartography-Revision: $($artwork.Revision)" }
            if ($outing) { "## X-Outing-Art-Revision: $($outing.Revision)" }
        } else {
            $line
        }
    }
    if ($skip) { throw 'Unterminated development block in the TOC.' }
    $archiveLines = @([IO.File]::ReadAllLines((Join-Path $archiveStage $archiveToc)) | ForEach-Object {
        if ($_ -match $versionLine) { "## Version: $version" } else { $_ }
    })
    if ((Get-Version $archiveLines) -ne $version) { throw "Archive TOC version differs from $title." }

    $addons = @(
        @{
            Toc = $tocName; Stage = $stage; Target = $Target; Previous = $previous
            OldLines = $oldLines; Lines = $lines; MovedStage = $false; MovedPrevious = $false
        }
        @{
            Toc = $archiveToc; Stage = $archiveStage; Target = $archiveTarget; Previous = $archivePrevious
            OldLines = $oldArchiveLines; Lines = $archiveLines; MovedStage = $false; MovedPrevious = $false
        }
    )
    $restart = $false
    foreach ($addon in $addons) {
        [IO.File]::WriteAllLines((Join-Path $addon.Stage $addon.Toc), [string[]]$addon.Lines)
        $loadList = @(Get-LoadList $addon.Lines)
        foreach ($file in $loadList) {
            if (-not (Test-Path -LiteralPath (Join-Path $addon.Stage $file) -PathType Leaf)) {
                throw "TOC lists a file missing from staging: $file"
            }
        }
        $restart = $restart -or -not $addon.OldLines.Count -or
            ((Get-LoadList $addon.OldLines) -join [char]10) -cne ($loadList -join [char]10)
    }
    [IO.File]::WriteAllText((Join-Path $transaction 'source.txt'), "$commit$dirty")

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zipName = "adventurers-diary-$version.zip"
    $release = [IO.Compression.ZipFile]::Open((Join-Path $transaction $zipName), 'Create')
    try {
        foreach ($addon in $addons) {
            $folder = Split-Path $addon.Target -Leaf
            foreach ($file in Get-ChildItem -LiteralPath $addon.Stage -Recurse -Force -File) {
                $relative = $file.FullName.Substring($addon.Stage.Length + 1).Replace('\', '/')
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($release, $file.FullName, "$folder/$relative") | Out-Null
            }
        }
    } finally {
        $release.Dispose()
    }

    # Player portraits belong in the local install only, outside the release ZIP.
    $portraits = Join-Path $Target 'Portraits'
    if (Test-Path -LiteralPath $portraits -PathType Container) {
        Copy-Item -LiteralPath $portraits -Destination (Join-Path $stage 'Portraits') -Recurse
    }

    try {
        foreach ($addon in $addons) {
            if ($addon.OldLines.Count) {
                [IO.Directory]::Move($addon.Target, $addon.Previous)
                $addon.MovedPrevious = $true
            }
        }
        foreach ($addon in $addons) {
            [IO.Directory]::Move($addon.Stage, $addon.Target)
            $addon.MovedStage = $true
            $installed = [IO.File]::ReadAllLines((Join-Path $addon.Target $addon.Toc))
            if (($installed -join [char]10) -cne ($addon.Lines -join [char]10)) {
                throw "The installed TOC differs from the staged TOC at $($addon.Target)."
            }
        }
        [IO.Directory]::Move($transaction, $completed)
    }
    catch {
        for ($i = $addons.Count - 1; $i -ge 0; $i--) {
            $addon = $addons[$i]
            if ($addon.MovedStage) { [IO.Directory]::Move($addon.Target, $addon.Stage) }
            if ($addon.MovedPrevious) { [IO.Directory]::Move($addon.Previous, $addon.Target) }
        }
        throw
    }

    Write-Host "Installed $title $version ($commit$dirty) with its archive companion in $parent"
    Write-Host "Release ZIP: $(Join-Path $completed $zipName)"
    if ($oldLines.Count) { Write-Host "Previous installation: $(Join-Path $completed 'previous')" }
    if ($oldArchiveLines.Count) { Write-Host "Previous archive companion: $(Join-Path $completed 'previous-archive')" }
    if ($restart) {
        Write-Host 'Restart WoW if it is open so it reads both addon lists.'
    } else {
        Write-Host 'Run /reload if WoW is open.'
    }
}
finally {
    $lock.Dispose()
}
