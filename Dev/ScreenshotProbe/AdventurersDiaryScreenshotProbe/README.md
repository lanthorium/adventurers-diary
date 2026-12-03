# Adventurers Diary screenshot test

This standalone diagnostic uses Forever's texture API to compare a fresh original screenshot against a new converted TGA. It writes its own SavedVariables file.

1. Extract `AdventurersDiaryScreenshotProbe` into the actual Forever client's `Interface\AddOns` and start WoW. Enable **Adventurers Diary Screenshot Probe** if needed. Start the test after logging in.
2. Enter `/sdshot take`. WoW saves a screenshot in its `Screenshots` folder. If the screenshot API is unavailable, use WoW's screenshot key. This test accepts WoW's JPG and PNG screenshots.
3. Keep WoW running. Open PowerShell in the installed `AdventurersDiaryScreenshotProbe` folder and run `powershell.exe -NoProfile -STA -File .\Prepare-Screenshot.ps1`. Choose the new screenshot from the running client's `Screenshots` folder. The script makes a new TGA in `Imported` and copies the matching `/sdshot` command to your clipboard. It also prints the command.
4. Paste that command into WoW **before reloading**. Give the previews a few seconds to load, then note whether each shows the scene you just captured. The small book icon should be visible as a control. The texture status reports what the API returned. A blank or fallback image counts as a failed preview even if the API says it loaded.
5. Run `/reload`, then `/sdshot`. Compare both images again. If the converted image is still missing, a full restart followed by `/sdshot` can check whether it requires restarting the game.

Record whether the **Original** and **Converted** photos were visible before and after `/reload`, along with the two chat status lines. The probe remembers the last pair across reloads. `Escape` closes the preview.
