$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$fixture = Join-Path ([IO.Path]::GetTempPath()) ('social-diary-deploy-test-' + [guid]::NewGuid())
$source = Join-Path $fixture 'source'
$addons = Join-Path $fixture 'AddOns'
$target = Join-Path $addons 'social_diary'
$backups = Join-Path $addons '.social-diary-install-backups'
$deploy = Join-Path $source 'Dev/Deploy.ps1'

function Write-FixtureFile($Path, $Content) {
    $file = Join-Path $source $Path
    [IO.Directory]::CreateDirectory((Split-Path $file -Parent)) | Out-Null
    [IO.File]::WriteAllText($file, $Content)
}

function Assert-ReleaseZip($Version) {
    $zipPath = Join-Path $backups "$Version/social_diary-$Version.zip"
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        throw "Missing release ZIP: $zipPath"
    }

    $expected = foreach ($name in 'social_diary', 'social_diary_archive') {
        $installed = Join-Path $addons $name
        if ([IO.File]::ReadAllLines((Join-Path $installed "$name.toc")) -cnotcontains "## Version: $Version") {
            throw "Unexpected installed version for $name"
        }
        Get-ChildItem -LiteralPath $installed -Recurse -Force -File | ForEach-Object {
            $_.FullName.Substring($addons.Length + 1).Replace('\', '/')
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

try {
    Write-FixtureFile '.pkgmeta' "ignore:`n  - tests`n  - Dev`n"
    Write-FixtureFile 'social_diary.toc' ("## Title: Social Diary`n## Version: 1.2.3`nCore/Addon.lua`n" +
        "#@do-not-package@`nDev/Debug.lua`n#@end-do-not-package@`n")
    Write-FixtureFile 'Core/Addon.lua' '-- first revision'
    Write-FixtureFile 'Dev/Debug.lua' '-- development helper'
    Write-FixtureFile 'tests/Ignore.lua' '-- excluded test'
    Write-FixtureFile 'social_diary_archive/social_diary_archive.toc' "## Title: Social Diary Archive`n## Version: 1.2.3`nArchive.lua`n"
    Write-FixtureFile 'social_diary_archive/Archive.lua' '-- archive companion'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../Dev/Deploy.ps1') -Destination $deploy

    git -C $source init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the fixture repository' }
    git -C $source add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the fixture files' }
    git -C $source -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit --quiet -m 'Fixture'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the fixture files' }

    [IO.Directory]::CreateDirectory($addons) | Out-Null
    & $deploy -Target $target -WhatIf
    if (Test-Path -LiteralPath $backups) { throw 'WhatIf wrote deployment files' }

    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.1'
    if (Test-Path -LiteralPath (Join-Path $target 'Dev')) { throw 'Release contains development files' }

    $firstZip = Join-Path $backups '1.2.3-local.1/social_diary-1.2.3-local.1.zip'
    $firstHash = (Get-FileHash -LiteralPath $firstZip).Hash
    $newTitle = "Adventurer$([char]0x2019)s Diary"
    foreach ($toc in 'social_diary.toc', 'social_diary_archive/social_diary_archive.toc') {
        Write-FixtureFile $toc ([IO.File]::ReadAllText((Join-Path $source $toc)).Replace('Social Diary', $newTitle))
    }
    Write-FixtureFile 'Core/Addon.lua' '-- second revision'
    & $deploy -Target $target -WithDev
    Assert-ReleaseZip '1.2.3-local.2'
    if (-not (Test-Path -LiteralPath (Join-Path $target 'Dev/Debug.lua'))) { throw 'Development files are missing' }
    if ((Get-FileHash -LiteralPath $firstZip).Hash -ne $firstHash) { throw 'The first ZIP changed' }
    $previous = Join-Path $backups '1.2.3-local.2/previous/Core/Addon.lua'
    if ([IO.File]::ReadAllText($previous) -cne '-- first revision') { throw 'The previous install was not backed up' }

    & $deploy -Target $target
    Assert-ReleaseZip '1.2.3-local.3'

    Write-Host 'Deployment ZIP checks passed.'
} finally {
    if (Test-Path -LiteralPath $fixture) {
        $resolved = (Resolve-Path -LiteralPath $fixture).ProviderPath
        if ($resolved -eq $fixture) { Remove-Item -LiteralPath $resolved -Recurse -Force }
    }
}
