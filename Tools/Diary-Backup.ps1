#requires -Version 5.1
<#
.SYNOPSIS
Creates, verifies, previews and restores private Adventurers Diary file backups on Windows.
.DESCRIPTION
Run from PowerShell. See Diary-Backup.md in this directory for examples and interruption recovery.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position=0)]
    [ValidateSet('Backup','Verify','Preview','Restore')][string]$Action,
    [string]$GameRoot,
    [string]$BackupRoot,
    [string]$Generation,
    [string[]]$Asset = @(),
    [string]$ConfirmPreview
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
$mediaPrefix = 'Interface/AddOns/AdventurersDiary/'
$diaryNames = 'AdventurersDiary.lua','AdventurersDiary.lua.bak','AdventurersDiary_Archive.lua','AdventurersDiary_Archive.lua.bak'
$utf8 = [Text.UTF8Encoding]::new($false)
$utc = [DateTimeKind]::Utc

function Assert-Component([string]$Name) {
    # Also refuse device names, short-name aliases, and Windows' trailing-dot/space aliases.
    if (!$Name -or $Name -match '[\p{Cc}<>:"/\\|?*]|[. ]$|~[0-9]|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9\u00b9\u00b2\u00b3]) *(?:\.|$)') {
        throw "Unsupported file or folder name '$Name'."
    }
}

function Get-Attributes($Path) {
    try { return [IO.File]::GetAttributes($Path) }
    catch [IO.FileNotFoundException] { return $null }
    catch [IO.DirectoryNotFoundException] { return $null }
}

function Assert-PlainPath($Path) {
    # Check ancestors too, including a dangling link at a destination that appears absent.
    $parent = [IO.Path]::GetDirectoryName($Path)
    if ($parent) { Assert-PlainPath $parent }
    $attr = Get-Attributes $Path
    if ($null -ne $attr -and ($attr -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Choose a local path without links or junctions. Found a link at $Path"
    }
}

function Get-LocalPath([string]$Value, $Option) {
    if ($Value -notmatch '^[A-Za-z]:[\\/]') { throw "Supply an absolute local drive path for -$Option." }
    foreach ($part in $Value.Substring(3).TrimEnd('\','/').Split([char[]]'\/')) { Assert-Component $part }
    $path = [IO.Path]::GetFullPath($Value).TrimEnd('\','/')
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))
    if ($drive.DriveType -notin 'Fixed','Removable','Ram') { throw "Choose a local drive for -$Option." }
    Assert-PlainPath $path
    return $path
}

function Assert-OutsideGame($Path) {
    $protected = foreach ($sub in 'WTF','Interface','Interface\AddOns') {
        $reserved = [IO.Path]::Combine($GameRoot,$sub)
        $reserved
        $attributes = Get-Attributes $reserved
        if ($null -eq $attributes -or !($attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $item = Get-Item -LiteralPath $reserved -Force
        foreach ($target in $item.Target) {
            if ($target) {
                [IO.Path]::GetFullPath([IO.Path]::Combine($item.Parent.FullName,$target)).TrimEnd('\')
            }
        }
    }
    foreach ($reserved in $protected) {
        if ($Path -ieq $reserved -or $Path.StartsWith($reserved + '\',[StringComparison]::OrdinalIgnoreCase)) {
            throw "Choose a backup directory outside the game's WTF and Interface folders."
        }
    }
}

function Get-GamePath {
    $root = Get-LocalPath $GameRoot 'GameRoot'
    $accounts = [IO.Path]::Combine($root,'WTF','Account')
    Assert-PlainPath $accounts
    if (![IO.Directory]::Exists($accounts)) { throw 'Choose the WoW directory containing WTF/Account.' }
    return $root
}

function Assert-Asset([string]$Relative) {
    foreach ($part in $Relative.Split('/')) { Assert-Component $part }
    if ($Relative -cnotmatch '^(Portraits/[^/]+|Art/Cartography/(?:[^/]+/)*[^/]+)\.(?i:tga|blp)$') {
        throw "Select a .tga or .blp by its exact path under Portraits/ or Art/Cartography/: $Relative"
    }
}

function Get-FileKind([string]$Relative) {
    foreach ($part in $Relative.Split('/')) { Assert-Component $part }
    if ($Relative.StartsWith($mediaPrefix,[StringComparison]::Ordinal)) {
        Assert-Asset $Relative.Substring($mediaPrefix.Length)
        return 'Asset'
    }
    $parts = $Relative.Split('/')
    if ($parts.Length -notin 5,7 -or $parts[0] -cne 'WTF' -or $parts[1] -cne 'Account' -or
        $parts[-2] -cne 'SavedVariables' -or $parts[-1] -cnotin $diaryNames -or
        ($parts.Length -eq 7 -and $parts[3] -ieq 'SavedVariables')) {
        throw "Unexpected diary file path: $Relative"
    }
    return 'Save'
}

function Resolve-File($Root, $Relative) {
    $path = [IO.Path]::Combine($Root,$Relative.Replace('/','\'))
    Assert-PlainPath $path
    return $path
}

function Get-Hash($File) {
    $stream = [IO.File]::OpenRead($File)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose(); $stream.Dispose() }
}

function Get-TextHash($Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($Text))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-Directories($Path) {
    Assert-PlainPath $Path
    foreach ($dir in [IO.Directory]::EnumerateDirectories($Path)) {
        Assert-PlainPath $dir
        [IO.Path]::GetFileName($dir)
    }
}

function Get-Saves($Folder) {
    foreach ($name in $diaryNames) {
        $rel = "$Folder/$name"
        $path = Resolve-File $GameRoot $rel
        $attr = Get-Attributes $path
        if ($null -eq $attr) { continue }
        if ($attr -band [IO.FileAttributes]::Directory) { throw "Expected a file at $path" }
        $rel
    }
}

function Get-Inventory {
    $accounts = Resolve-File $GameRoot 'WTF/Account'
    foreach ($account in Get-Directories $accounts) {
        Assert-Component $account
        $base = "WTF/Account/$account"
        Get-Saves "$base/SavedVariables"
        foreach ($realm in Get-Directories (Resolve-File $GameRoot $base)) {
            if ($realm -ieq 'SavedVariables') { continue }
            Assert-Component $realm
            foreach ($character in Get-Directories (Resolve-File $GameRoot "$base/$realm")) {
                Assert-Component $character
                Get-Saves "$base/$realm/$character/SavedVariables"
            }
        }
    }
    foreach ($item in $Asset) {
        $rel = $mediaPrefix + $item
        if (![IO.File]::Exists((Resolve-File $GameRoot $rel))) { throw "Selected asset is missing: $item" }
        $rel
    }
}

function Get-Record($Root, $Relative) {
    $path = Resolve-File $Root $Relative
    $info = [IO.FileInfo]::new($path)
    $size = $info.Length
    $ticks = $info.LastWriteTimeUtc.Ticks
    $hash = Get-Hash $path
    $info.Refresh()
    if ($info.Length -ne $size -or $info.LastWriteTimeUtc.Ticks -ne $ticks) { throw "File changed during capture: $Relative" }
    [pscustomobject][ordered]@{ path=$Relative; bytes=$size; sha256=$hash; sourceWriteUtcTicks=$ticks }
}

function New-PrivateFolder($Path) {
    if ($null -ne (Get-Attributes $Path)) { throw "Output folder already exists: $Path" }
    $null = [IO.Directory]::CreateDirectory($Path)
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true,$false)
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl.SetOwner($user)
    $rule = [Security.AccessControl.FileSystemAccessRule]::new($user,'FullControl','ContainerInherit, ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Copy-Checked($From, $To, $Hash) {
    Assert-PlainPath $From
    Assert-PlainPath $To
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    $inputFile = [IO.File]::OpenRead($From)
    try {
        $output = [IO.File]::Open($To,'CreateNew','Write','None')
        try {
            try { $inputFile.CopyTo($output); $output.Flush($true) }
            finally { $output.Dispose() }
            if ((Get-Hash $To) -cne $Hash) { throw "Copy failed checksum verification: $To" }
        } catch { [IO.File]::Delete($To); throw }
    } finally { $inputFile.Dispose() }
}

function Write-RecordFile($Path, $Text) {
    $temp = $Path + '.writing'
    $bytes = $utf8.GetBytes($Text)
    $file = [IO.File]::Open($temp,'CreateNew','Write','None')
    try { $file.Write($bytes,0,$bytes.Length); $file.Flush($true) }
    finally { $file.Dispose() }
    [IO.File]::Move($temp,$Path)
}

function Write-JsonFile($Path, $Data) {
    Write-RecordFile $Path (ConvertTo-Json -InputObject $Data -Depth 6)
}

function Test-Integer($Value) { return ($Value -is [int] -or $Value -is [long]) }

function Read-Verified($Folder) {
    $manifestPath = Resolve-File $Folder 'manifest.json'
    $sealPath = Resolve-File $Folder 'manifest.sha256'
    if (![IO.File]::Exists($manifestPath) -or ![IO.File]::Exists($sealPath)) { throw 'Incomplete generation: manifest or checksum missing.' }
    $seal = [IO.File]::ReadAllText($sealPath).Trim()
    if ($seal -cne (Get-Hash $manifestPath)) { throw 'Manifest checksum mismatch.' }
    $manifest = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($manifestPath))
    if ($manifest.format -isnot [string] -or $manifest.format -cne 'AdventurersDiaryBackup' -or
        !(Test-Integer $manifest.version) -or $manifest.version -ne 1 -or !(Test-Integer $manifest.capturedUtcTicks) -or
        $manifest.files -isnot [array] -or !$manifest.files.Count) { throw 'Unsupported or empty backup manifest.' }
    $null = [datetime]::new($manifest.capturedUtcTicks,$utc)
    $paths = @{}
    $saveCount = 0
    foreach ($f in $manifest.files) {
        if ($f.path -isnot [string]) { throw 'Invalid manifest path.' }
        $kind = Get-FileKind $f.path
        if ($paths.ContainsKey($f.path)) { throw "Duplicate manifest path: $($f.path)" }
        $paths[$f.path] = $true
        if ($kind -eq 'Save') { $saveCount++ }
        if (!(Test-Integer $f.bytes) -or $f.bytes -lt 0 -or !(Test-Integer $f.sourceWriteUtcTicks) -or
            $f.sha256 -isnot [string] -or $f.sha256 -cnotmatch '^[a-f0-9]{64}$') {
            throw "Invalid manifest entry: $($f.path)"
        }
        $null = [datetime]::new($f.sourceWriteUtcTicks,$utc)
        $path = Resolve-File $Folder "files/$($f.path)"
        if (![IO.File]::Exists($path)) { throw "Missing backup file: $($f.path)" }
        if ([IO.FileInfo]::new($path).Length -ne $f.bytes -or (Get-Hash $path) -cne $f.sha256) { throw "Damaged backup file: $($f.path)" }
    }
    if (!$saveCount) { throw 'No Diary or Archive saves in this generation.' }
    return [pscustomobject]@{ Manifest=$manifest; Seal=$seal }
}

function Show-Inventory($Manifest, [bool]$ListFiles = $true) {
    Write-Host ('Backup time (UTC): {0:u}' -f [datetime]::new($Manifest.capturedUtcTicks,$utc))
    $included = @{}
    foreach ($f in $Manifest.files) { $included[$f.path] = $true }
    foreach ($f in $Manifest.files) {
        if ($ListFiles) {
            Write-Host ('{0}  ({1} bytes, source modified {2:u})' -f $f.path,$f.bytes,[datetime]::new($f.sourceWriteUtcTicks,$utc))
        }
        if ($f.bytes -eq 0) { Write-Warning "Empty source file: $($f.path)" }
        if ($f.path.EndsWith('.lua.bak') -and !$included.ContainsKey($f.path.Substring(0,$f.path.Length-4))) {
            Write-Warning "Only the previous client copy is present here. Restore keeps its .bak name: $($f.path)"
        }
    }
    foreach ($name in 'AdventurersDiary','AdventurersDiary_Archive') {
        if (!($Manifest.files.path -match "/$name\.lua$")) { Write-Warning "No current $name.lua save was present." }
    }
}

function New-Backup {
    $id = [guid]::NewGuid().ToString('N')
    $label = 'Diary-' + [datetime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + $id
    $stage = [IO.Path]::Combine($BackupRoot,".incomplete-$id")
    $final = [IO.Path]::Combine($BackupRoot,$label)
    $inventory = @(Get-Inventory | Sort-Object)
    if (!($inventory -like 'WTF/*')) { throw 'No Diary or Archive saves found. No backup was created.' }
    $records = @(foreach ($rel in $inventory) { Get-Record $GameRoot $rel })
    $null = [IO.Directory]::CreateDirectory($BackupRoot)
    New-PrivateFolder $stage
    try {
        foreach ($f in $records) {
            Copy-Checked (Resolve-File $GameRoot $f.path) (Resolve-File $stage "files/$($f.path)") $f.sha256
        }
        $manifest = [ordered]@{
            format='AdventurersDiaryBackup'; version=1; capturedUtcTicks=[datetime]::UtcNow.Ticks; files=$records
        }
        $manifestPath = Resolve-File $stage 'manifest.json'
        Write-JsonFile $manifestPath $manifest
        Write-RecordFile (Resolve-File $stage 'manifest.sha256') (Get-Hash $manifestPath)
        $checked = Read-Verified $stage
        foreach ($f in $records) {
            $current = Get-Record $GameRoot $f.path
            if ($current.sha256 -cne $f.sha256 -or $current.sourceWriteUtcTicks -ne $f.sourceWriteUtcTicks) {
                throw "Source changed during capture: $($f.path)"
            }
        }
        if (Compare-Object $inventory @(Get-Inventory | Sort-Object) -CaseSensitive) { throw 'Source file list changed during capture.' }
        [IO.Directory]::Move($stage,$final)
    } catch { throw "Backup incomplete at $stage. $($_.Exception.Message)" }
    Show-Inventory $checked.Manifest
    Write-Host "Verified backup: $final"
    [pscustomobject]@{ Generation=$final; CountFiles=$records.Count }
}

function Get-CurrentHash($Path) {
    $attr = Get-Attributes $Path
    if ($null -eq $attr) { return $null }
    if ($attr -band [IO.FileAttributes]::Directory) { throw "Expected a file at $Path" }
    return Get-Hash $Path
}

function Get-Plan($Checked) {
    $selected = @{}
    foreach ($item in $Asset) { $selected[$mediaPrefix + $item] = $false }
    $plan = @(foreach ($f in $Checked.Manifest.files) {
        if ((Get-FileKind $f.path) -eq 'Asset') {
            if (!$selected.ContainsKey($f.path)) { Write-Host "Skip unselected image  $($f.path)"; continue }
            $selected[$f.path] = $true
        }
        $path = Resolve-File $GameRoot $f.path
        $old = Get-CurrentHash $path
        $change = if ($null -eq $old) { 'Create' } elseif ($old -ceq $f.sha256) { 'Keep' } else { 'Replace' }
        Write-Host ('{0}  {1}  ({2} bytes, source modified {3:u})' -f $change,$f.path,$f.bytes,[datetime]::new($f.sourceWriteUtcTicks,$utc))
        [pscustomobject][ordered]@{ path=$f.path; action=$change; before=$old; after=$f.sha256 }
    })
    foreach ($key in $selected.Keys) { if (!$selected[$key]) { throw "Selected asset is absent from this generation: $key" } }
    $binding = [ordered]@{ game=$GameRoot; generation=$Generation; seal=$Checked.Seal; files=$plan }
    $token = Get-TextHash (ConvertTo-Json -InputObject $binding -Compress -Depth 5)
    [pscustomobject]@{ Files=$plan; Token=$token }
}

function Install-File($Source, $Target, $Temp, $Before, $After) {
    # Two files in the destination directory are on the same volume, including removable drives.
    Copy-Checked $Source $Temp $After
    try {
        Assert-PlainPath $Target
        if ((Get-CurrentHash $Target) -cne $Before) { throw "Destination changed since preview: $Target" }
        if ($null -eq $Before) { [IO.File]::Move($Temp,$Target) }
        else { [IO.File]::Replace($Temp,$Target,[System.Management.Automation.Language.NullString]::Value) }
    } finally { [IO.File]::Delete($Temp) }
}

function Invoke-Restore($Plan) {
    if ($ConfirmPreview -cne $Plan.Token) { throw 'The preview is missing or out of date. Run Preview for these files and this destination.' }
    $changes = @($Plan.Files | Where-Object action -ne 'Keep')
    if (!$changes.Count) { Write-Host 'All selected files already match.'; return }
    $id = [guid]::NewGuid().ToString('N')
    $recovery = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Generation),"Recovery-$id")
    $marker = Resolve-File $GameRoot 'WTF/Diary-restore-in-progress.txt'
    New-PrivateFolder $recovery
    $applied = [Collections.Generic.List[object]]::new()
    $pending = $null
    $release = $false
    $guard = [IO.File]::Open($marker,'CreateNew','Write','Read')
    try {
        $message = $utf8.GetBytes("Interrupted restore? Keep WoW closed. See Diary-Backup.md. Recovery folder: $recovery")
        $guard.Write($message,0,$message.Length)
        $guard.Flush($true)
        Write-Host "Recovery folder: $recovery"
        $record = [ordered]@{ recoveryId=$id; startedUtc=[datetime]::UtcNow.ToString('o'); destination=$GameRoot; generation=$Generation; files=$changes }
        Write-JsonFile (Resolve-File $recovery 'plan.json') $record
        foreach ($f in $changes) {
            $target = Resolve-File $GameRoot $f.path
            if ($f.action -eq 'Replace') { Copy-Checked $target (Resolve-File $recovery "originals/$($f.path)") $f.before }
        }
        foreach ($f in $changes) {
            $target = Resolve-File $GameRoot $f.path
            $temp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($target),".diary-$id.tmp")
            $pending = $f
            Install-File (Resolve-File $Generation "files/$($f.path)") $target $temp $f.before $f.after
            $applied.Add($f)
            $pending = $null
        }
        foreach ($f in $Plan.Files) {
            if ((Get-CurrentHash (Resolve-File $GameRoot $f.path)) -cne $f.after) { throw "Restored file changed: $($f.path)" }
        }
        $completed = [datetime]::UtcNow.ToString('o')
        Write-JsonFile (Resolve-File $recovery 'completed.json') ([ordered]@{ recoveryId=$id; restoredUtc=$completed })
        $release = $true
    } catch {
        $failure = $_.Exception.Message
        $problems = @()
        if ($null -ne $pending) {
            try {
                if ((Get-CurrentHash (Resolve-File $GameRoot $pending.path)) -cne $pending.before) {
                    throw 'Check against the recovery plan before retrying.'
                }
            } catch { $problems += "$($pending.path): $($_.Exception.Message)" }
        }
        for ($i=$applied.Count-1; $i -ge 0; $i--) {
            $f = $applied[$i]
            try {
                $target = Resolve-File $GameRoot $f.path
                if ((Get-CurrentHash $target) -cne $f.after) { throw 'File changed after restore.' }
                if ($f.action -eq 'Create') { [IO.File]::Delete($target) }
                else {
                    $temp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($target),".diary-$id.tmp")
                    Install-File (Resolve-File $recovery "originals/$($f.path)") $target $temp $f.after $f.before
                }
            } catch { $problems += "$($f.path): $($_.Exception.Message)" }
        }
        if ($problems.Count) {
            throw "Restore interrupted. Keep WoW closed and follow Diary-Backup.md using $recovery. $failure $($problems -join ' | ')"
        }
        Write-JsonFile (Resolve-File $recovery 'rolled-back.json') ([ordered]@{ recoveryId=$id; stoppedUtc=[datetime]::UtcNow.ToString('o'); reason=$failure })
        $release = $true
        throw "Restore stopped; all changes made by this run were rolled back. Recovery: $recovery. $failure"
    } finally {
        $guard.Dispose()
        if ($release) { [IO.File]::Delete($marker) }
    }
    Write-Host "Restore completed at $completed. Displaced files: $recovery\originals"
    [pscustomobject]@{ Recovery=$recovery; RestoredUtc=$completed; Changed=$changes.Count }
}

if ([Environment]::OSVersion.Platform -ne 'Win32NT') { throw 'Run this tool on Windows.' }
$seenAssets = @{}
foreach ($item in $Asset) {
    Assert-Asset $item
    if ($seenAssets.ContainsKey($item)) { throw "Duplicate selected asset: $item" }
    $seenAssets[$item] = $true
}
function Invoke-DiaryCommand {
    if ($Action -ne 'Verify') {
        $marker = Resolve-File $GameRoot 'WTF/Diary-restore-in-progress.txt'
        if ($null -ne (Get-Attributes $marker)) { throw "An unfinished restore needs attention. Keep WoW closed. See $marker and Diary-Backup.md." }
    }
    if ($Action -eq 'Backup') {
        if ($Generation -or $ConfirmPreview) { throw 'Use -GameRoot and -BackupRoot for Backup.' }
        $BackupRoot = Get-LocalPath $BackupRoot 'BackupRoot'
        Assert-OutsideGame $BackupRoot
        New-Backup
        return
    }
    if ($BackupRoot -or ($Action -ne 'Restore' -and $ConfirmPreview)) { throw 'Unexpected option for this action.' }
    $Generation = Get-LocalPath $Generation 'Generation'
    if ([IO.Path]::GetFileName($Generation) -cnotmatch '^Diary-\d{8}T\d{6}Z-[a-f0-9]{32}$') { throw 'Choose a completed Diary generation folder.' }
    if ($Action -eq 'Verify' -and ($GameRoot -or $Asset.Count)) { throw 'Verify takes only -Generation.' }
    if ($Action -ne 'Verify') { Assert-OutsideGame $Generation }
    $checked = Read-Verified $Generation
    Show-Inventory $checked.Manifest ($Action -eq 'Verify')
    if ($Action -eq 'Verify') {
        Write-Host "Verified $($checked.Manifest.files.Count) files."
        return [pscustomobject]@{ Generation=$Generation; CountFiles=$checked.Manifest.files.Count }
    }
    Write-Host "Restore destination: $GameRoot"
    $plan = Get-Plan $checked
    if ($Action -eq 'Preview') {
        Write-Host "Preview token: $($plan.Token)"
        return [pscustomobject]@{ Token=$plan.Token; Files=$plan.Files }
    }
    Invoke-Restore $plan
}

if ($Action -eq 'Verify') { Invoke-DiaryCommand; return }
$GameRoot = Get-GamePath
# Serialize this tool's operations without writing to a read-only backup source.
$key = Get-TextHash $GameRoot.ToUpperInvariant()
$mutex = [Threading.Mutex]::new($false,"Global\AdventurersDiary-Files-$key")
$acquired = $false
try {
    try { $acquired = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $acquired = $true }
    if (!$acquired) { throw "Another diary file operation is using $GameRoot. Wait for it to finish." }
    Invoke-DiaryCommand
} finally {
    if ($acquired) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
