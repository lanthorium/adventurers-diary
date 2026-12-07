# Adventurers Diary

A World of Warcraft addon that remembers the people you meet in the open world.

You group with a stranger for an hour in the Barrens, trade a few potions with
someone in Redridge, get killed twice by the same rogue in Hillsbrad. A week
later you meet one of them again and can't place the name. Adventurers Diary writes
these meetings down for you: who you grouped with, traded with, whispered,
fought beside or against, who killed you, who you saw along the road, and when
you met again.

It keeps your own journey too: levels, firsts, the zones you
passed through, close calls, lucky drops, the end of long quest chains and
profession caps. All of it is written into a paper journal automatically.

<!-- screenshot: journal spread -->

Made for **WoW Forever** (currently in beta): classic-era content on the
retail addon API.

## Install

Download the latest [release](https://github.com/lanthorium/adventurers-diary/releases) and put both `AdventurersDiary` and `AdventurersDiary_Archive` in your game's `Interface/AddOns` folder.
Keep these folder names so WoW can load your existing diary and archive data.
The archive loads when older history is requested. On Windows, you can back up both addons, verify a generation, and preview exactly which files a restore will replace. [Back up and restore your diary](Tools/Diary-Backup.md).

### Bring over a Social Diary save

1. Exit WoW and make a backup of your `WTF` folder, which contains your saves. Move the old `social_diary` and `social_diary_archive` addon folders out of `Interface/AddOns` for safekeeping.
2. Extract all four folders from the new release into `Interface/AddOns`. Enable **Adventurers Diary**, **Adventurers Diary Archive**, **Social Diary Migration**, and **Social Diary Archive Migration** in WoW's AddOns list.
3. Log in to each character whose diary you want to bring over. The addons copy the account, character, map and archive saves in game. Log out or reload after opening the diary so WoW writes the new files. Keep the migration addons enabled while upgrading your characters so any older history can still load as needed.

Adventurers Diary keeps any populated save it already has. If you used both versions independently, keep both sets of files. Each history stays in the save that recorded it.

WoW loads the active saved data on this installation. If you have custom headshot or map texture files, copy `Portraits` or `Art/Cartography` from the old addon folder into `AdventurersDiary` separately.

## Getting started

Opening it the first time, an Onboarding Message will appear. Type `/adventurersdiary` or `/sd` to open the journal.

Ideally, bind a key in the Settings to open the journal quickly.

### How the Diary works

People you only cross paths with are _pencilled in_ by themselves. If they
never turn out to matter, they are rubbed out after 30 days (you can change
this in _Settings_). Anyone you add is _inked in_ and stays for good.

_Settings_ → _Interface_ → _Keybinds & Shortcuts_ has keys for the journal and
for _Remember this_, and macros you can drag onto an action bar.

### Keep headshots after logout (Windows)

On Forever build 71139, take headshots while people in your diary are in view.
If someone's portrait isn't ready, target them nearby and try again. On builds
that support storing headshots during play, the diary keeps up to 128 recent
headshots until you log out.

1. Before leaving WoW, type `/sd portraits` to open the ready headshots.
   Choose **Take screenshot** and check the new image in your **Screenshots**
   folder. You can try again on the same sheet. Choose **Next sheet** or
   **Done** to make its portraits available for import.
2. Exit WoW. Run the importer from your installed addon's `Tools` folder in
   PowerShell with `pwsh -NoProfile -File .\Import-Portraits.ps1`.
   From a development checkout, pass `-GameRoot` with the WoW Forever folder
   that contains `Interface` and `Screenshots`.
3. Start WoW again. A headshot appears after its matching imported file
   loads, even when the person is away.

The importer reads JPG and PNG screenshots on your computer. It keeps your
original screenshots and writes only the cropped portraits to `AdventurersDiary/Portraits`.
Include that folder when backing up the diary. Removing a People entry clears
its portrait reference. Remove the local image files and source screenshots
separately if you want to erase them from disk as well.

### Sighting maps

The People journal's _Where you saw them_ sheet offers Ivory Reserves,
Painted Blocks and Finished Map in _Settings_ → _Interface_ → _Cartography_.
The style choice applies to every character. Automatic uses Painted Blocks
with approved precinct artwork and Ivory Reserves elsewhere. Painted Blocks
uses the diary's recorded map cells on maps without approved precincts.

## Questie (optional)

Adventurers Diary works on its own. If [Questie](https://github.com/Questie) and
QuestieDB are installed, the diary reads their data as well:

- creatures are written down by their real names;
- quest drops are measured against their real drop rates, so a lucky or
  unlucky one gets its own card;
- _Settings_ gains an _Integrations_ page that shows whether Questie was found.

## Privacy

Your diary is stored on your computer. In **Settings → Recording → Sharing**,
choose who you exchange diary history with. The audience choices apply to
every character, and both players have to allow the exchange.

- **Share with party and raid members** covers quest progress in parties
  and item stories when trading with someone in your group.
- **Share with friends** covers WoW character friends and people marked as
  friends in the diary. This switch applies to them even when you are grouped.
- **Share with other trade partners** covers item stories in a completed trade
  with someone outside your group and friends.

For new accounts, sharing with friends starts on. Party and other trade-partner
sharing start off. Upgrades keep saved audience choices. When upgrading from
the older feature switches, Party and Friends start off to respect earlier
opt-outs. Previously enabled item sharing carries over to Other trade partners.

Quest hand-ins can be exchanged while grouped even with route recording off.
Objective completion reports also require route recording, the open world and
a nearby party member. Reports include the quest ID and completion time, and
can include the map for a nearby companion when recording your route outdoors.

A completed trade can carry the giver's recorded history of a non-stackable
item, such as a piece of equipment, along with chapters earlier owners allowed
to pass on. The received story appears in the trade's Details and item history.
Your diary writes the trade from your point of view and credits each player
for their part of the story.

**Let later owners pass on my part of an item’s story** is a separate permission
and starts off. When you share a story with it enabled, your permission stays
with your part, so later owners can pass it on while you are offline. Turning
it off applies to future shares. Permissions you already gave stay with those
stories. A story received before this option was available stays in the
recipient's diary. Passing a story on requires linking the receipt to the exact
copy of the item. The exchange carries item milestones and their authors.
Private notes and written diary entries stay on your computer.

Turn off all three audiences to stop sending and receiving quest progress and
item stories. **Settings → Memory** can delete party quest reports already
received by the current character.

## Contributing

Report a bug or suggest an idea in [Issues](https://github.com/lanthorium/adventurers-diary/issues).
To contribute code, start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Adventurers Diary builds on [Social Diary](https://github.com/social-diary/social_diary).

- **Neuton Italic** font: Copyright 2010 The Neuton Project Authors, licensed
  under the SIL Open Font License 1.1. It ships unmodified in `Fonts/`, with
  the licence in `Fonts/OFL.txt`.
- **Alegreya** Medium and Medium Italic by Juan Pablo del Peral for Huerta
  Tipográfica ship unmodified from version 2.008. [Upstream release](https://github.com/huertatipografica/Alegreya/releases/tag/v2.008) · [SIL Open Font License 1.1](Fonts/Alegreya-OFL.txt)
- **Goodmountain** font by Hermann S Designs
  ([github.com/Hermann-S-Designs/Goodmountain](https://github.com/Hermann-S-Designs/Goodmountain)):
  all rights retained by Hermann S Designs, shared under their end-user
  licence. It ships unmodified and unrenamed in `Fonts/`, with the licence in
  `Fonts/Goodmountain-LICENSE.txt`.
- **Questie and QuestieDB** ([github.com/Questie](https://github.com/Questie)):
  the optional integration reads their data while the game runs.
- **Dungeon Crawler Forever** by Per
  ([github.com/perweum/dungeon-crawler-forever](https://github.com/perweum/dungeon-crawler-forever),
  GPL-3.0-or-later): the dungeon maps, floors, bosses and where they stand,
  wings and routes in `Vendor/DungeonCrawlerForever/` come from it, copied
  with one changed line per file. Its drawn maps credit their artists (the
  WoW Forever dungeons: Santiago Reyes, Atlas de Azeroth: Forever).
- **Map overlay layout** in `UI/Map/OverlayData.lua` is generated by
  `Dev/map_overlays.py` from the game client's DB2 tables, read via
  [wago.tools](https://wago.tools).
- Releases are packaged with the
  [BigWigs packager](https://github.com/BigWigsMods/packager).

World of Warcraft and Blizzard are trademarks of Blizzard Entertainment.
Adventurers Diary is an unofficial fan project.

## Licence

Adventurers Diary is released under the
[GNU General Public License v3.0 or later](LICENSE), since it includes code
and data from Dungeon Crawler Forever. Releases up to 1.7.0 were under the
MIT License and stay so. [Neuton](Fonts/OFL.txt) and
[Alegreya](Fonts/Alegreya-OFL.txt) are under the SIL Open Font
License 1.1. The Goodmountain font is not
covered by the GPL: it stays under its
[own licence](Fonts/Goodmountain-LICENSE.txt), which allows sharing it
unmodified with that licence but not changing, renaming or selling it.
