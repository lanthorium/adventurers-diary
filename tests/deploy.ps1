$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$fixture = Join-Path ([IO.Path]::GetTempPath()) ('adventurers-diary-deploy-test-' + [guid]::NewGuid())
$source = Join-Path $fixture 'source'
$interface = Join-Path $fixture 'Interface'
$addons = Join-Path $interface 'AddOns'
$target = Join-Path $addons 'AdventurersDiary'
$backups = Join-Path $interface 'AddonBackups/AdventurersDiary'
$oldBackups = Join-Path $addons '.adventurers-diary-install-backups'
$legacyBackups = Join-Path $addons '.social-diary-install-backups'
$deploy = Join-Path $source 'Dev/Deploy.ps1'

function Write-FixtureFile($Path, $Content) {
    $file = Join-Path $source $Path
    [IO.Directory]::CreateDirectory((Split-Path $file -Parent)) | Out-Null
    [IO.File]::WriteAllText($file, $Content)
}

function Assert-ReleaseZip($Version) {
    $zipPath = Join-Path $backups "$Version/adventurers-diary-$Version.zip"
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        throw "Missing release ZIP: $zipPath"
    }

    $titles = @{
        AdventurersDiary = 'Adventurers Diary'
        AdventurersDiary_Archive = 'Adventurers Diary Archive'
        social_diary = 'Social Diary Migration'
        social_diary_archive = 'Social Diary Archive Migration'
    }
    $expected = foreach ($name in $titles.Keys) {
        $installed = Join-Path $addons $name
        $tocLines = [IO.File]::ReadAllLines((Join-Path $installed "$name.toc"))
        if ($tocLines -cnotcontains "## Version: $Version") {
            throw "Unexpected installed version for $name"
        }
        if ($tocLines -cnotcontains "## Title: $($titles[$name])") {
            throw "Unexpected installed title for $name"
        }
        if ($name -like 'social_diary*') {
            $bridgeFiles = @("$name.toc", 'SavedVariables.lua')
            if ($name -eq 'social_diary') {
                $accountVariables = 'SocialDiaryDB, SocialDiaryCartographyDB'
                $characterVariables = 'SocialDiaryCharDB'
                $bridgeFiles += 'Bindings.xml'
                if ([xml](Get-Content -LiteralPath (Join-Path $installed 'Bindings.xml') -Raw) | Select-Xml '/Bindings/Binding') {
                    throw 'The migration addon registers a binding action'
                }
            } else {
                $accountVariables = 'SocialDiaryArchiveDB'
                $characterVariables = 'SocialDiaryArchiveCharDB'
            }
            if ($tocLines -cnotcontains '## X-AdventurersDiary-Migration: 1' -or $tocLines -cnotcontains '## LoadOnDemand: 1' -or
                $tocLines -cnotcontains "## SavedVariables: $accountVariables" -or
                $tocLines -cnotcontains "## SavedVariablesPerCharacter: $characterVariables" -or
                (Compare-Object $bridgeFiles @(Get-ChildItem -LiteralPath $installed -Recurse -File -Name))) {
                throw "Unexpected migration addon metadata or file list for $name"
            }
        }
        Get-ChildItem -LiteralPath $installed -Recurse -Force -File | ForEach-Object {
            $path = $_.FullName.Substring($addons.Length + 1).Replace('\', '/')
            if ($path -notlike 'AdventurersDiary/Portraits/*') { $path }
        }
    }

    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        if (Compare-Object $expected @($zip.Entries.FullName) -CaseSensitive) {
            throw "ZIP and installation have different file lists: $zipPath"
        }
    } finally {
        $zip.Dispose()
    }

    $extracted = Join-Path $fixture $Version
    [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $extracted)
    foreach ($file in $expected) {
        $deployedHash = (Get-FileHash -LiteralPath (Join-Path $addons $file)).Hash
        $extractedHash = (Get-FileHash -LiteralPath (Join-Path $extracted $file)).Hash
        if ($deployedHash -ne $extractedHash) { throw "ZIP contents differ for $file" }
    }
}

function Set-InstalledBrand($Brand) {
    foreach ($name in 'AdventurersDiary', 'AdventurersDiary_Archive') {
        $toc = Join-Path $addons "$name/$name.toc"
        [IO.File]::WriteAllText($toc, [IO.File]::ReadAllText($toc).Replace('Adventurers Diary', $Brand))
    }
}

try {
    Write-FixtureFile '.pkgmeta' "ignore:`n  - tests`n  - Dev`n"
    Write-FixtureFile 'AdventurersDiary.toc' ("## Title: Adventurers Diary`n## Version: 1.2.3`nCore/Addon.lua`n" +
        "#@do-not-package@`nDev/Debug.lua`n#@end-do-not-package@`n")
    Write-FixtureFile 'Core/Addon.lua' '-- first revision'
    Write-FixtureFile 'Dev/Debug.lua' '-- development helper'
    Write-FixtureFile 'tests/Ignore.lua' '-- excluded test'
    Write-FixtureFile 'AdventurersDiary_Archive/AdventurersDiary_Archive.toc' "## Title: Adventurers Diary Archive`n## Version: 1.2.3`nArchive.lua`n"
    Write-FixtureFile 'AdventurersDiary_Archive/Archive.lua' '-- archive companion'
    foreach ($name in 'social_diary', 'social_diary_archive') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "../$name") -Destination $source -Recurse
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../Dev/Deploy.ps1') -Destination $deploy

    git -C $source init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the fixture repository' }
    git -C $source add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the fixture files' }
    git -C $source -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit --quiet -m 'Fixture'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the fixture files' }

    foreach ($name in 'social_diary', 'social_diary_archive') {
        $legacy = Join-Path $addons $name
        [IO.Directory]::CreateDirectory($legacy) | Out-Null
        $title = if ($name -eq 'social_diary') { 'Social Diary' } else { 'Social Diary Archive' }
        [IO.File]::WriteAllText((Join-Path $legacy "$name.toc"), "## Title: $title`n## Version: 4.3.0`nOld.lua`n")
        [IO.File]::WriteAllText((Join-Path $legacy 'Old.lua'), 'old recorder')
    }
    & $deploy -Target $target -WhatIf
    if (Test-Path -LiteralPath (Split-Path $backups -Parent)) { throw 'WhatIf wrote deployment files' }

    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.1'
    foreach ($name in 'social_diary', 'social_diary_archive') {
        $previousLegacy = Join-Path $backups "1.2.3-local.1/previous-$name/Old.lua"
        if ([IO.File]::ReadAllText($previousLegacy) -cne 'old recorder') { throw "The old $name was not backed up" }
    }
    if (Test-Path -LiteralPath $oldBackups) { throw 'Deployment created a backup directory in AddOns' }
    if (Test-Path -LiteralPath (Join-Path $target 'Dev')) { throw 'Release contains development files' }

    $firstZip = Join-Path $backups '1.2.3-local.1/adventurers-diary-1.2.3-local.1.zip'
    $firstHash = (Get-FileHash -LiteralPath $firstZip).Hash
    $portraits = Join-Path $target 'Portraits'
    [IO.Directory]::CreateDirectory($portraits) | Out-Null
    [IO.File]::WriteAllText((Join-Path $portraits 'fixture.tga'), 'private portrait')
    Set-InstalledBrand 'Social Diary'
    Write-FixtureFile 'Core/Addon.lua' '-- second revision'
    & $deploy -Target $target -WithDev
    Assert-ReleaseZip '1.2.3-local.2'
    if (-not (Test-Path -LiteralPath (Join-Path $target 'Dev/Debug.lua'))) { throw 'Development files are missing' }
    if ([IO.File]::ReadAllText((Join-Path $portraits 'fixture.tga')) -cne 'private portrait') { throw 'Portraits were lost on upgrade' }
    if ((Get-FileHash -LiteralPath $firstZip).Hash -ne $firstHash) { throw 'The first ZIP changed' }
    $previous = Join-Path $backups '1.2.3-local.2/previous/Core/Addon.lua'
    if ([IO.File]::ReadAllText($previous) -cne '-- first revision') { throw 'The previous install was not backed up' }

    Set-InstalledBrand "Adventurer$([char]0x2019)s Diary"
    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.3'

    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.4'

    # Older installs can have backup builds newer than the installed version.
    [IO.Directory]::CreateDirectory((Join-Path $oldBackups '1.2.3-local.6')) | Out-Null
    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.7'
    if (@(Get-ChildItem -LiteralPath $oldBackups -Force).Name -cne '1.2.3-local.6') {
        throw 'Deployment changed the old Adventurers Diary backup directory'
    }

    [IO.Directory]::CreateDirectory((Join-Path $legacyBackups '1.2.3-local.9')) | Out-Null
    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.10'

    Write-Host 'Deployment backup location and ZIP checks passed.'
} finally {
    if (Test-Path -LiteralPath $fixture) {
        $resolved = (Resolve-Path -LiteralPath $fixture).ProviderPath
        if ($resolved -eq $fixture) { Remove-Item -LiteralPath $resolved -Recurse -Force }
    }
}
