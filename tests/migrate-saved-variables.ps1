$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('adventurers-diary-migration-' + [guid]::NewGuid())
$migrate = Join-Path $PSScriptRoot '../Tools/Migrate-SavedVariables.ps1'

function Write-Fixture($RelativePath, $Text) {
    $path = Join-Path $root $RelativePath
    [IO.Directory]::CreateDirectory((Split-Path $path -Parent)) | Out-Null
    [IO.File]::WriteAllText($path, $Text)
    return $path
}

try {
    $account = 'WTF/Account/TEST/SavedVariables'
    $character = 'WTF/Account/TEST/Realm/Character/SavedVariables'
    $note = "n$([char]0xE9)cessaire\`r`nSocialDiaryDB = text from a diary note"
    $oldMain = "SocialDiaryDB = { note = `"$note`" }`r`nSocialDiaryCartographyDB = {}`r`n"
    $newMain = "AdventurersDiaryDB = { note = `"$note`" }`r`nAdventurersDiaryCartographyDB = {}`r`n"
    $oldPath = Write-Fixture "$account/social_diary.lua" $oldMain
    $null = Write-Fixture "$character/social_diary.lua" 'SocialDiaryCharDB = { schema = 2 }'
    $null = Write-Fixture "$account/social_diary_archive.lua" 'SocialDiaryArchiveDB = { book = {} }'
    $null = Write-Fixture "$character/social_diary_archive.lua.bak" 'SocialDiaryArchiveCharDB = { book = {} }'
    $null = Write-Fixture "$character/SocialDiaryRecorder.lua" 'SocialDiaryRecorderTrace = {}'
    $null = Write-Fixture "$account/SocialDiaryScreenshotProbe.lua" 'SocialDiaryScreenshotProbeDB = {}'
    $null = Write-Fixture "$account/OtherAddon.lua" 'SocialDiaryDB = { unrelated = true }'
    $blocked = Write-Fixture "$account/AdventurersDiary.lua" 'AdventurersDiaryDB = { newer = true }'
    $other = Join-Path $root "$character/AdventurersDiary.lua"

    $caught = $false
    try { & $migrate -GameRoot $root } catch {
        if ($_.Exception.Message -notmatch 'different') { throw }
        $caught = $true
    }
    if (!$caught -or (Test-Path -LiteralPath $other)) { throw 'Conflict did not stop the migration before copying' }
    if ([IO.File]::ReadAllText($blocked) -cne 'AdventurersDiaryDB = { newer = true }') { throw 'Existing save changed' }
    [IO.File]::Delete($blocked)

    & $migrate -GameRoot $root -WhatIf
    if (Test-Path -LiteralPath $blocked) { throw 'WhatIf copied data' }
    & $migrate -GameRoot $root
    & $migrate -GameRoot $root
    if ([IO.File]::ReadAllText($oldPath) -cne $oldMain) { throw 'Original save changed' }
    $expected = @{
        "$account/AdventurersDiary.lua" = $newMain
        "$character/AdventurersDiary.lua" = 'AdventurersDiaryCharDB = { schema = 2 }'
        "$account/AdventurersDiary_Archive.lua" = 'AdventurersDiaryArchiveDB = { book = {} }'
        "$character/AdventurersDiary_Archive.lua.bak" = 'AdventurersDiaryArchiveCharDB = { book = {} }'
        "$character/AdventurersDiaryRecorder.lua" = 'AdventurersDiaryRecorderTrace = {}'
        "$account/AdventurersDiaryScreenshotProbe.lua" = 'AdventurersDiaryScreenshotProbeDB = {}'
        "$account/OtherAddon.lua" = 'SocialDiaryDB = { unrelated = true }'
    }
    foreach ($path in $expected.Keys) {
        if ([IO.File]::ReadAllText((Join-Path $root $path)) -cne $expected[$path]) { throw "Unexpected contents at $path" }
    }
    Write-Host 'SavedVariables migration passed.'
} finally {
    if (Test-Path -LiteralPath $root) {
        $resolved = (Resolve-Path -LiteralPath $root).ProviderPath
        if ($resolved -eq $root) { Remove-Item -LiteralPath $resolved -Recurse -Force }
    }
}
