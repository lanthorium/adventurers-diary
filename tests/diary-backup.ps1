#requires -Version 5.1
# Disposable Forever profiles only. Run with pwsh -NoProfile -File tests/diary-backup.ps1.
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot '../Tools/Diary-Backup.ps1'
$scratch = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('diary-fixture-' + [guid]::NewGuid()))).FullName
$game = Join-Path $scratch 'source'
$target = Join-Path $scratch 'destination'
$vault = Join-Path $scratch 'private backup'
$main = 'WTF/Account/Test One/SavedVariables/AdventurersDiary.lua'
$archive = 'WTF/Account/Test One/SavedVariables/AdventurersDiary_Archive.lua'
$character = 'WTF/Account/Test One/Amber Vale/Moss/SavedVariables/AdventurersDiary.lua'
$charArchive = $character.Replace('Diary.lua', 'Diary_Archive.lua')
$second = 'WTF/Account/Test Two/Still Lake/Fern/SavedVariables/AdventurersDiary.lua.bak'
$asset = 'Portraits/face.tga'
$media = "Interface/AddOns/AdventurersDiary/$asset"
function Put($root, $relative, $value) {
    $file = Join-Path $root $relative
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file, $value)
}
function Read($root, $relative) { [IO.File]::ReadAllText((Join-Path $root $relative)) }
function Assert($condition, $why) { if (!$condition) { throw $why } }
function Fails([scriptblock]$run, $pattern) {
    try { & $run } catch {
        if ($_.Exception.Message -notmatch $pattern) { throw }
        return
    }
    throw "Expected error matching $pattern"
}
try {
    Put $game $main 'AdventurersDiaryDB = { oldSchema = 1 }'
    Put $game $archive 'account archive'
    Put $game $character 'error("do not run saved files")'
    Put $game $charArchive 'character archive'
    Put $game $second 'older client copy'
    Put $game $media 'fixture portrait'
    Put $game 'WTF/Account/Test One/SavedVariables/Other.lua' 'unrelated'
    Put $game 'Interface/AddOns/AdventurersDiary/Portraits/private.tga' 'unselected'
    $backup = & $tool Backup -GameRoot $game -BackupRoot $vault -Asset $asset -WarningVariable backupWarnings
    Assert ("$backupWarnings" -match [regex]::Escape($second)) 'Missing backup-only character warning.'
    $gen = $backup.Generation
    $acl = Get-Acl -LiteralPath $gen
    Assert $acl.AreAccessRulesProtected 'The generation still inherits access from its parent.'
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        Assert ($rule.IdentityReference -eq $user) 'The generation grants another identity access.'
    }
    $verified = & $tool Verify -Generation $gen
    Assert ($verified.CountFiles -eq 6) 'Expected exactly five saves and one named portrait.'
    Put $target $main 'displaced'
    Put $target 'WTF/Account/Test Two/SavedVariables/AdventurersDiary.lua' 'extra diary'
    $preview = & $tool Preview -GameRoot $target -Generation $gen
    Assert ((Read $target $main) -eq 'displaced') 'Preview wrote a file.'
    $restored = & $tool Restore -GameRoot $target -Generation $gen -ConfirmPreview $preview.Token
    Assert ((Read $restored.Recovery "originals/$main") -eq 'displaced') 'Missing displaced original.'
    foreach ($rel in $main,$archive,$character,$charArchive,$second) {
        Assert ((Read $target $rel) -ceq (Read $game $rel)) "Wrong restored contents for $rel"
    }
    Assert (!(Test-Path -LiteralPath (Join-Path $target $media))) 'Restored an unselected portrait.'
    Assert ((Read $target 'WTF/Account/Test Two/SavedVariables/AdventurersDiary.lua') -eq 'extra diary') 'Removed extra diary.'
    $preview = & $tool Preview -GameRoot $target -Generation $gen -Asset $asset
    $null = & $tool Restore -GameRoot $target -Generation $gen -Asset $asset -ConfirmPreview $preview.Token
    Assert ((Read $target $media) -eq 'fixture portrait') 'Missing explicitly restored portrait.'
    $noop = & $tool Preview -GameRoot $target -Generation $gen
    Assert (@($noop.Files | Where-Object action -ne 'Keep').Count -eq 0) 'Matching files should be kept.'
    Put $target $main 'changed after preview'
    Fails { & $tool Restore -GameRoot $target -Generation $gen -ConfirmPreview $noop.Token } 'preview is missing or out of date'
    Assert ((Read $target $main) -eq 'changed after preview') 'Stale preview wrote a file.'
    Fails { & $tool Restore -GameRoot $target -Generation $gen } 'preview is missing or out of date'
    Fails { & $tool Backup -GameRoot $game -BackupRoot (Join-Path $game 'WTF/Backup') } 'outside'

    $shared = Join-Path $scratch 'shared Interface'
    $sharedGame = Join-Path $scratch 'game with shared Interface'
    Put $sharedGame $main 'save in a shared Interface setup'
    [void][IO.Directory]::CreateDirectory((Join-Path $shared 'AddOns'))
    $interfaceLink = New-Item -ItemType Junction -Path (Join-Path $sharedGame 'Interface') -Target $shared
    try {
        $inside = Join-Path $shared 'AddOns/Private backup'
        Fails { & $tool Backup -GameRoot $sharedGame -BackupRoot $inside } 'outside'
        Assert (!(Test-Path -LiteralPath $inside)) 'Backup wrote into the shared AddOns folder.'
        $null = & $tool Backup -GameRoot $sharedGame -BackupRoot $vault
    } finally { [IO.Directory]::Delete($interfaceLink.FullName) }

    [void][IO.Directory]::CreateDirectory((Join-Path $sharedGame 'Interface'))
    $sharedAddons = Join-Path $shared 'AddOns'
    $addonsLink = New-Item -ItemType Junction -Path (Join-Path $sharedGame 'Interface/AddOns') -Target $sharedAddons
    try {
        Fails { & $tool Backup -GameRoot $sharedGame -BackupRoot $inside } 'outside'
        Assert (!(Test-Path -LiteralPath $inside)) 'Backup wrote into the linked AddOns folder.'
    } finally { [IO.Directory]::Delete($addonsLink.FullName) }

    Fails { & $tool Backup -GameRoot $game -BackupRoot $vault -Asset 'Portraits/absent.tga' } 'asset is missing'
    Fails { & $tool Preview -GameRoot $target -Generation $gen -Asset 'Portraits/absent.tga' } 'absent from'
    Fails { & $tool Backup -GameRoot $game -BackupRoot $vault -Asset 'Art/Cartography/../bad.tga' } 'Unsupported'

    $solo = Join-Path $scratch 'solo'
    Put $solo $main 'only one save'
    $single = & $tool Backup -GameRoot $solo -BackupRoot $vault -WarningVariable missingArchive
    Assert ($single.CountFiles -eq 1 -and "$missingArchive" -match 'Archive') 'Missing Archive should be visible.'
    $previous = @([IO.Directory]::GetDirectories($vault,'Diary-*'))
    # Mutate after staging and before the final source pass, through a debugger breakpoint in this test only.
    $flip = { [IO.File]::WriteAllText([IO.Path]::Combine($solo,$main), 'changed during backup') }.GetNewClosure()
    $bp = Set-PSBreakpoint -Script $tool -Command Read-Verified -Action $flip
    try { Fails { & $tool Backup -GameRoot $solo -BackupRoot $vault } 'Source changed during capture' }
    finally { Remove-PSBreakpoint -Breakpoint $bp }
    Assert ((Read $solo $main) -eq 'changed during backup') 'Source-change fixture did not run.'
    Assert (!(Compare-Object $previous @([IO.Directory]::GetDirectories($vault,'Diary-*')))) 'Failed capture published a generation.'
    $partial = @([IO.Directory]::GetDirectories($vault,'.incomplete-*'))
    Assert ($partial.Count -eq 1) 'Expected a separate incomplete capture.'
    Fails { & $tool Verify -Generation $partial[0] } 'completed Diary generation'
    $null = & $tool Verify -Generation $single.Generation

    $broken = $single.Generation
    $manifestPath = Join-Path $broken 'manifest.json'
    $manifestText = [IO.File]::ReadAllText($manifestPath)
    function Seal($text) {
        [IO.File]::WriteAllText($manifestPath,$text)
        $digest = (Get-FileHash -LiteralPath $manifestPath).Hash.ToLowerInvariant()
        [IO.File]::WriteAllText((Join-Path $broken 'manifest.sha256'),$digest)
    }
    Put $broken 'manifest.json' '{}'
    Fails { & $tool Verify -Generation $broken } 'Manifest checksum mismatch'
    Seal '{invalid-json'
    Fails { & $tool Verify -Generation $broken } 'JSON|Invalid object'
    foreach ($rel in '../outside.lua','WTF/Account/Test One/SavedVariables/Other.lua',
        'WTF/Account/../SavedVariables/AdventurersDiary.lua','WTF/Account/CON/SavedVariables/AdventurersDiary.lua',
        'WTF/Account/A:B/SavedVariables/AdventurersDiary.lua','Interface/AddOns/AdventurersDiary/Tools/file.tga') {
        Seal ($manifestText.Replace($main,$rel))
        Fails { & $tool Preview -GameRoot $target -Generation $broken } 'Unsupported|Unexpected|Select a'
    }
    $duplicate = ConvertFrom-Json $manifestText
    $duplicate.files = @($duplicate.files[0],$duplicate.files[0])
    Seal (ConvertTo-Json $duplicate -Depth 4)
    Fails { & $tool Verify -Generation $broken } 'Duplicate manifest path'
    $unsupported = ConvertFrom-Json $manifestText
    $unsupported.version = 2
    Seal (ConvertTo-Json $unsupported -Depth 4)
    Fails { & $tool Verify -Generation $broken } 'Unsupported'
    $unsupported.version = 1
    $unsupported.files[0].bytes = $null
    Seal (ConvertTo-Json $unsupported -Depth 4)
    Fails { & $tool Verify -Generation $broken } 'Invalid manifest entry'
    Seal $manifestText
    Put $broken "files/$main" 'only one fake'
    Fails { & $tool Restore -GameRoot $target -Generation $broken -ConfirmPreview $noop.Token } 'Damaged backup file'
    [IO.File]::Delete((Join-Path $broken "files/$main"))
    Fails { & $tool Verify -Generation $broken } 'Missing backup file'

    $boundary = Join-Path $scratch 'link target'
    $linkedGame = Join-Path $scratch 'linked game'
    $null = [IO.Directory]::CreateDirectory($boundary)
    $parent = [IO.Directory]::CreateDirectory((Join-Path $linkedGame 'WTF/Account')).FullName
    $junction = New-Item -ItemType Junction -Path (Join-Path $parent 'Test One') -Target $boundary
    try { Fails { & $tool Preview -GameRoot $linkedGame -Generation $gen } 'links or junctions' }
    finally { [IO.Directory]::Delete($junction.FullName) }
    Assert (@([IO.Directory]::GetFileSystemEntries($boundary)).Count -eq 0) 'Linked directory was modified.'

    # Lock the last replacement against rename. Earlier creates and replacements must be undone.
    $rollback = Join-Path $scratch 'rollback'
    Put $rollback $main 'original before failure'
    Put $rollback $second 'locked original'
    $before = & $tool Preview -GameRoot $rollback -Generation $gen
    $lock = [IO.File]::Open((Join-Path $rollback $second),'Open','Read','Read')
    try { Fails { & $tool Restore -GameRoot $rollback -Generation $gen -ConfirmPreview $before.Token } 'were rolled back' }
    finally { $lock.Dispose() }
    Assert ((Read $rollback $main) -ceq 'original before failure') 'Rollback lost displaced contents.'
    Assert ((Read $rollback $second) -ceq 'locked original') 'Rollback damaged locked destination.'
    Assert (!(Test-Path -LiteralPath (Join-Path $rollback $character))) 'Rollback left a new character file.'
    Assert (!(Test-Path -LiteralPath (Join-Path $rollback 'WTF/Diary-restore-in-progress.txt'))) 'Successful rollback left restore blocked.'
    $null = & $tool Restore -GameRoot $rollback -Generation $gen -ConfirmPreview $before.Token
    Put $rollback 'WTF/Diary-restore-in-progress.txt' 'interruption fixture'
    Fails { & $tool Restore -GameRoot $rollback -Generation $gen -ConfirmPreview $before.Token } 'unfinished restore'
    Fails { & $tool Backup -GameRoot $rollback -BackupRoot $vault } 'unfinished restore'

    # Terminate a separate fixture process between file replacements. Its durable recovery
    # record must identify the displaced data even though its finally blocks never ran.
    $crash = Join-Path $scratch 'interrupted'
    Put $crash $main 'interrupted original'
    $plan = & $tool Preview -GameRoot $crash -Generation $gen
    $runner = Join-Path $scratch 'interrupt.ps1'
    [IO.File]::WriteAllText($runner, @'
param($Tool,$Game,$Gen,$Token)
$ErrorActionPreference = 'Stop'
$global:installs = 0
$null = Set-PSBreakpoint -Script $Tool -Command Install-File -Action {
    $global:installs++
    if ($global:installs -eq 2) { [Environment]::Exit(89) }
}
& $Tool Restore -GameRoot $Game -Generation $Gen -ConfirmPreview $Token
'@)
    $shell = (Get-Process -Id $PID).Path
    & $shell -NoLogo -NoProfile -File $runner $tool $crash $gen $plan.Token
    Assert ($LASTEXITCODE -eq 89) 'The child did not interrupt a real restore.'
    $marker = Read $crash 'WTF/Diary-restore-in-progress.txt'
    $recovery = [regex]::Match($marker,'Recovery folder: (.+)$').Groups[1].Value
    $journal = ConvertFrom-Json (Read $recovery 'plan.json')
    Assert ($journal.destination -eq $crash -and $journal.generation -eq $gen) 'Recovery journal points at the wrong files.'
    Assert ((Read $recovery "originals/$main") -ceq 'interrupted original') 'Displaced original missing after termination.'
    Assert ((Read $crash $journal.files[0].path) -ceq (Read $game $journal.files[0].path)) 'No initial write occurred.'
    Assert (!(Test-Path -LiteralPath (Join-Path $recovery 'completed.json'))) 'Incomplete restore reported completion.'
    Fails { & $tool Restore -GameRoot $crash -Generation $gen -ConfirmPreview $plan.Token } 'unfinished restore'

    # A second process may not restore a game while Backup is verifying its staged bytes.
    $parallel = Join-Path $scratch 'parallel'
    Put $parallel $main 'source must stay unchanged'
    $parallelPlan = & $tool Preview -GameRoot $parallel -Generation $gen
    $token = $parallelPlan.Token
    $busyLog = Join-Path $scratch 'busy.txt'
    [IO.File]::WriteAllText($runner, @'
param($Tool,$Game,$Gen,$Token,$Log)
try { & $Tool Restore -GameRoot $Game -Generation $Gen -ConfirmPreview $Token }
catch { [IO.File]::WriteAllText($Log,$_.Exception.Message) }
'@)
    $attempt = {
        & $shell -NoLogo -NoProfile -File $runner $tool $parallel $gen $token $busyLog
    }.GetNewClosure()
    $bp = Set-PSBreakpoint -Script $tool -Command Read-Verified -Action $attempt
    try { $null = & $tool Backup -GameRoot $parallel -BackupRoot $vault }
    finally { Remove-PSBreakpoint -Breakpoint $bp }
    Assert ([IO.File]::ReadAllText($busyLog) -match 'Another diary file operation') 'Concurrent restore was not refused.'
    Assert ((Read $parallel $main) -ceq 'source must stay unchanged') 'Concurrent restore wrote a file.'
    Write-Host 'Diary backup, confinement, preview and recovery fixtures passed.'
} finally {
    [IO.Directory]::Delete($scratch, $true)
}
