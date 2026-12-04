# Back up and restore your diary on Windows

Exit WoW and wait for it to finish closing. The tool copies the bytes the client last wrote to disk. An outing still in memory can only be saved by the client. Keep WoW closed throughout a restore.

Open Windows PowerShell or PowerShell 7 in the addon's `Tools` folder. Choose the Forever folder containing `WTF\Account` and a private backup folder on a local drive outside the game's `WTF` and `Interface` folders. Use a drive that supports Windows file permissions, such as NTFS. The examples below use invented paths.

```powershell
$game = 'D:\Games\World of Warcraft\_forever_'
$backups = 'E:\Private\Diary backups'
$new = .\Diary-Backup.ps1 Backup -GameRoot $game -BackupRoot $backups
$generation = $new.Generation
.\Diary-Backup.ps1 Verify -Generation $generation
```

Each successful run adds a dated `Diary-…` folder. Keep the whole folder, including its name, `manifest.json`, `manifest.sha256`, and `files`. To verify or restore later, set `$generation` to that folder's full path. Verify checks every listed file's size and SHA-256 hash. The list shows each file's source modification time and the capture time in UTC. These times describe files on disk. A matching checksum confirms the copy's integrity. It cannot tell whether the original Lua data was already damaged.

The list covers all accounts and characters in the selected installation. It includes the existing `AdventurersDiary.lua` and `AdventurersDiary_Archive.lua` files and their `.lua.bak` copies. The Archive loads on demand and a character may have no Archive file yet. Check the listed account, realm and character paths. The tool flags empty files and identifies paths where only a previous client copy exists. That file keeps its `.bak` name on restore. For older `social_diary` filenames, follow the README's upgrade instructions first.

### Include specific private images

Pass individual filenames relative to the installed `AdventurersDiary` folder. Use forward slashes and the exact names. For example, to include two images in a new generation:

```powershell
$images = @('Portraits/face.tga', 'Art/Cartography/MyMap.blp')
$new = .\Diary-Backup.ps1 Backup -GameRoot $game -BackupRoot $backups -Asset $images
$generation = $new.Generation
```

Only the selected `.tga` or `.blp` files are included. A missing selection stops the backup. Screenshots stay in the game folder. Backups and recovery folders contain private, unencrypted player data. The tool restricts the folders it creates to the current Windows user. Keep copies in a private location when moving them between drives.

### Preview and restore

Choose the destination installation and the generation first. With WoW closed, run:

```powershell
$preview = .\Diary-Backup.ps1 Preview -GameRoot $game -Generation $generation
```

Check the destination, each account and character, and the actions **Create**, **Replace**, and **Keep**. Restore uses the exact paths in the generation. Replacing a file restores its entire saved history. Extra files already in the installation stay in place. Images are skipped unless you add `-Asset $images` to **both** commands, selecting only the images you want back.

```powershell
.\Diary-Backup.ps1 Restore -GameRoot $game -Generation $generation -ConfirmPreview $preview.Token
```

If the files, generation, destination, or image selection changed, run Preview again and check the new list. A completed restore reports the restore time and, when files changed, a `Recovery-…` folder next to the generation. Its `originals` subfolder holds verified copies of every displaced file at its original relative path. `plan.json` records which files were created or replaced. `completed.json` records the successful restore time.

### If a run stops

- **Backup failure.** Previous generations are kept. A folder starting with `.incomplete-` is unfinished. Close WoW, check free space and permissions, and make a fresh backup. You can delete unfinished folders after checking their names. The tool never prunes them or older generations.
- **Restore reports a rollback.** Files changed by that run were returned to their previous contents. Its recovery folder contains `rolled-back.json`. Close anything holding a destination file open, then preview and retry.
- **Interrupted restore or manual recovery needed.** Keep WoW closed. Open `WTF\Diary-restore-in-progress.txt` in the destination. It names the recovery folder. If the marker is empty, check the recovery folders next to the generation. Match the destination and generation in `plan.json`. A readable `completed.json` or `rolled-back.json` with the same recovery ID and a completion or stop time records the outcome. If the plan or status is missing or damaged, keep the marker and all available files while you check the destination against the generation and any verified originals.
- To undo a completed restore or resolve a partial one, read `plan.json` and compare each destination with its `before` and `after` SHA-256 values using `Get-FileHash -LiteralPath 'full path'`. A file matching `before` needs no action. For a **Replace** matching `after`, verify the corresponding file in `originals` matches `before`, then copy it back to the same relative path under the game folder. For a **Create** matching `after`, move the new file to a separate private folder to undo its creation. If a replacement is missing, recover it from its verified original. If neither hash matches, keep a separate copy before deciding which version to use. Check all affected files before removing the interruption marker or starting WoW. An interrupted write can also leave a `.diary-<recovery ID>.tmp` beside a listed file.
