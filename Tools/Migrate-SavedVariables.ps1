<#
.SYNOPSIS
Copies legacy diary saves to the renamed addon. Close WoW before running.
.PARAMETER GameRoot
The directory that contains WTF and Interface for your WoW installation.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$GameRoot
)

$ErrorActionPreference = 'Stop'
$accounts = Join-Path (Resolve-Path -LiteralPath $GameRoot).ProviderPath 'WTF/Account'
if (!(Test-Path -LiteralPath $accounts -PathType Container)) {
    throw 'Choose the WoW directory that contains WTF/Account.'
}

$renames = @{
    social_diary = 'AdventurersDiary'
    social_diary_archive = 'AdventurersDiary_Archive'
    SocialDiaryRecorder = 'AdventurersDiaryRecorder'
    SocialDiaryScreenshotProbe = 'AdventurersDiaryScreenshotProbe'
}
# The client writes bare global assignments at the start of the line.
# Skip quoted strings and comments so multiline notes stay byte-for-byte intact.
$bytesAsText = [Text.Encoding]::GetEncoding(28591)
$saveToken = '(?m)--[^\r\n]*|"(?:[^"\\]|\\[\s\S])*"|^(?<bom>\xEF\xBB\xBF)?(?<legacy>SocialDiary)(?=(?:DB|CharDB|CartographyDB|ArchiveDB|ArchiveCharDB|RecorderTrace|RecorderAnnouncements|ScreenshotProbeDB)[ \t]*=)'

function Read-MigratedSave($Source) {
    $text = $bytesAsText.GetString([IO.File]::ReadAllBytes($Source))
    return [regex]::Replace($text, $saveToken, [Text.RegularExpressions.MatchEvaluator]{
        param($match)
        if ($match.Groups['legacy'].Success) { return $match.Groups['bom'].Value + 'AdventurersDiary' }
        return $match.Value
    })
}

$directories = foreach ($account in Get-ChildItem -LiteralPath $accounts -Directory) {
    Join-Path $account.FullName 'SavedVariables'
    foreach ($realm in Get-ChildItem -LiteralPath $account.FullName -Directory) {
        if ($realm.Name -eq 'SavedVariables') { continue }
        foreach ($character in Get-ChildItem -LiteralPath $realm.FullName -Directory) {
            Join-Path $character.FullName 'SavedVariables'
        }
    }
}

$plan = foreach ($directory in $directories) {
    foreach ($name in $renames.Keys) {
        foreach ($suffix in '.lua', '.lua.bak') {
            $source = Join-Path $directory "$name$suffix"
            if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
            $destination = Join-Path $directory "$($renames[$name])$suffix"
            if (Test-Path -LiteralPath $destination) {
                $existing = $bytesAsText.GetString([IO.File]::ReadAllBytes($destination))
                if (![string]::Equals((Read-MigratedSave $source), $existing, [StringComparison]::Ordinal)) {
                    throw "A different save already exists at $destination. Keep both versions and choose which save to use before retrying."
                }
                continue
            }
            [pscustomobject]@{ Destination = $destination; Source = $source }
        }
    }
}

foreach ($save in $plan) {
    if (!$PSCmdlet.ShouldProcess($save.Destination, 'Copy diary save')) { continue }
    $temporary = "$($save.Destination).$([guid]::NewGuid()).tmp"
    try {
        $converted = Read-MigratedSave $save.Source
        [IO.File]::WriteAllBytes($temporary, $bytesAsText.GetBytes($converted))
        # Move fails if a destination appeared since the preflight.
        [IO.File]::Move($temporary, $save.Destination)
        Write-Host "Copied $($save.Destination)"
    } finally {
        [IO.File]::Delete($temporary)
    }
}
if (!$plan) { Write-Host 'No diary saves needed copying.' }
