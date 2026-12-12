# Adventurers Diary player guide

Open the journal with `/sd` or `/adventurersdiary`. This guide follows
the development version. Check the [changelog](CHANGELOG.md) for what your release includes.
[Install or upgrade from Social Diary](README.md#install).

## Read your diary

| Open | What you will find |
| --- | --- |
| **Your Diary → Date** | A calendar of recorded days, including older readings. Select a date to open its chapters and continue where you left off. An outing can cross midnight, with each date showing its part of the story. |
| **Your Diary → Chapter / Level** | Read one outing at a time or browse by level. A reconstructed level may be shown as an estimate or range when the exact level is unknown. |
| **Your Diary → Map** | Follow the recorded road and review an outing’s stops and moments in order. Select a recorded moment to return to its passage. |
| **People** and **Recently nearby** | Use Recently nearby to find people you crossed paths with. Open a kept companion in People for recorded trades, gestures, reunions and your story together. |
| **Creatures** | Find recorded creature and NPC encounters, personal notes and noteworthy memories. Switch between encounters and statistics where available. Quest tallies distinguish your own progress from recorded party credit. Loot rates use the solo corpses the diary fully observed. |

Stories are written in your character’s voice, in the order things happened.
**Show details** opens supporting records such as exact counts, times, rewards
and who did what. Linked people, quests and items can show a tooltip or open a
related history. What the diary can tell depends on what the game exposed,
your recording settings and what the diary still has on record.

The diary names the items you still needed and gives later results their own
place in the story.
It can remember a short quest party when a companion is seen on the same
quest as you make progress, or when their kill advances one of your
objectives. An observed departure and return can connect two quest
meetings with the same person.

### What gets a story

An equipment change can recall who supplied that exact item in a trade.
When you hover over a regular trading partner, their tooltip can name
an item from your trades that you later equipped.
Details keep the receipt date and distinguish an exchange from an unpaid handover.

| Part of your journey | What the diary can remember |
| --- | --- |
| **Quests** | Accepting a quest or a share, named objectives and partial collections, readiness, setbacks, retries, hand-ins and rewards. The story can follow one attempt across travel and interruptions and return to it when you next make progress. Hand-ins at the same stop can share a sentence while keeping each recipient clear. |
| **The road** | Named discoveries, landmarks, routes, flights, ferries, new Hearthstone homes, riding and outdoor weather. An arrival can lead into the errand or discovery recorded there. Company is shown for the parts of the road where it was observed. |
| **Camps** | Sleeping-bag rests, campfire stops and who was observed resting beside you. A regroup with the same companion within ten minutes can continue the story when no memorable event came in between. Details give the recorded regroup time. |
| **Fights and runs** | Hunts, rare finds, shared outdoor fights, escapes, deaths, resurrections, dungeon and raid outcomes, battlegrounds and open-world PvP. The diary remembers when you use the shaman’s Reincarnation to return to life. A confirmed retry can carry the story from a setback to a later victory. Details can show your recorded contributions. A recovery can keep its specifically recorded earlier setback in the main reading when both belong to the same date. |
| **Work and belongings** | Gathering, fishing, recipes, batches, trades, auction receipts and equipment you wore. The diary can connect a confirmed craft to the later handoff of that item copy. Profession histories can show recorded auction income and spending. |
| **People and places** | Favours, greetings, returned gestures, explicit thanks or quest help, and reunions that recall a shared deed. A kept companion or creature may have a short recollection in its tooltip. |
| **Milestones and events** | Levels, Riding ranks, first mounts and pets, first finds, profession and class milestones, festivals, Legacy challenges and PvP ranks. The Stranglethorn Fishing Extravaganza can keep catch counts, payouts and a winning place the diary can confirm. |

The diary remembers the first mount or pet it sees added to an empty collection.
It also remembers when you learn a Riding rank or a profession, and your first
recorded ride, including a ride on a mount already in the collection.

Ordinary trips and work can still turn up in search or their related histories.
If you follow someone after a hand-in or discovery, the outing can end
on that achievement. **Show details** keeps the times you followed them.
Related moments can share a sentence even on a busy day. Smaller receipts stay
in Details. Your own notes keep the words you wrote.

Check **Creatures** for ordinary kills. A tooltip may recall a death or a
first win after a setback at a higher recorded level.
When an NPC gives you another errand, their tooltip and **Creatures**
caption can still recall what they taught you or a quest you turned in.
If the quest dialogue confirmed what you delivered, you may see the item
instead of the quest title. **Statistics** keeps the milestones and timing.
The diary can describe nearby fights with the same quarry and companions once.
**Show details** keeps the deeds from each fight in order.

## Find and keep a memory

Open **Date** from **Chapter** view to get the **Diary tools** button.

- Open **Diary tools → Milestones** to browse the character's recorded
  achievements or filter them by category. Select a dated link to read the
  outing. The index includes older evidence the diary still has and new
  Legacy challenges the game confirms for this character.
- Use the **Date** calendar’s search to find a place, person, item, note or date.
  Select **Diary tools** from the Date calendar to open **Histories** or
  **Memoir**. Histories follows a subject across outings. Memoir gathers
  selected moments over time. When you make several things at one stop,
  Memoir can follow one of them from a first craft to a larger batch on
  another day. A linked crafted-item handoff opens its dated
  passage. **Histories → My kit then** shows recorded equipment snapshots.
- Use `/sd mark` to mark the current moment, or `/sd mark photo` to mark it and
  request a local screenshot. Add your words later. Choose **Diary tools →
  Write about today**, or open a recorded moment to attach a note to it.
  Open a quest history and expand **Quest details** to add a quest note.
- In **Date → Documents and conversations**, find documents and dialogue the
  diary has recorded. Use `/sd dialogue` to save a readable open conversation.
- Use `/sd add` with a player targeted, or `/sd remember` to pick someone you
  met recently. A **Remember this** keybind can add or note a targeted player
  or open a note for the targeted creature. You can also add notes from a
  **Creatures** profile.
- Use **Date → Diary tools → Manage this page** for the selected reading.
  Keep an outing to revisit it under **Saved memories** in the Date calendar.
  When available, publish a chapter to save its wording for rereading. Review a proposed rewrite
  before keeping it, and use **Undo the last rewrite** when offered.

**Settings → Interface → Keybinds & Shortcuts** has keys for the journal,
**Remember this**, and marking moments, plus macros to drag onto a keyboard or
controller action bar. Type `/sd help` for the full command list.

## Copy or share an outing

Open the dated outing and choose **Date → Diary tools → Manage this page**.
Use **Copy this outing** for text or **Draft a letter from this outing** for
a letter. For sharing, choose **Export this outing** and preview the text with the fields
you want to include. Player names, notes, exact times and precise locations
are optional. Included notes are copied verbatim and may contain their own
identifying details. To pair the copied text with a screenshot locally, open
[the outing export tool](Tools/OutingExport.html) from the addon folder.

## Recording, retention and sharing

The diary is saved on your computer. **Settings → Recording** controls
route recording, nearby sightings and whether to keep readable whisper,
`/say` and party text. **Settings → Memory** controls how long people outside
your diary are kept. They are pencilled in for 30 days by default. People
you ink in stay in the diary until removed. Use **Memory** to review shared
versus per-character diary storage and to delete sightings, a character’s road
or diary data. You can remove a People entry and keep its past encounters.
Use `/sd forget <name>` to erase the diary’s records of a person.
[Back up and restore your diary on Windows](Tools/Diary-Backup.md).

Under **Settings → Recording → Sharing**, both players must allow the exchange.
These audience switches apply to every character.

| Audience | What can be exchanged |
| --- | --- |
| **Party and raid members** | Quest progress in parties and item stories in completed trades with group members. |
| **Friends** | The same exchanges with WoW character friends and people marked as friends in the diary. This switch applies to friends even when grouped. |
| **Other trade partners** | Item stories in completed trades outside those groups. |

Friends start enabled on new accounts. The other audiences start off.
Upgrades preserve the audience choices you already saved. When converting
from the older sharing switches, Party and Friends start off, and previously
enabled item sharing carries over to Other trade partners.

Quest hand-ins can be exchanged while grouped with route recording off.
If you’ve handed in quests while grouped and have received no reports from
that companion, **Together** on their People page shows whether sharing is
enabled for them on your side.
Objective completion reports also require route recording, the open world
and a nearby party member. Reports include the quest ID and completion time,
and can include the map for a nearby companion when recording outdoors.
**Settings → Memory** can delete party quest reports already received by
the current character.

A completed trade can carry the recorded history of a non-stackable item.
Received stories appear in the trade’s Details and item history. **Let later
owners pass on my part of an item’s story** starts off. If you grant it when
sharing, later owners can pass on your part if the receipt is linked to the
exact item copy. Permissions already granted stay with those stories.
The exchange carries item milestones and their authors. Private notes and
written diary entries stay on your computer. Turn off all three audiences
to stop sending and receiving quest progress and item stories.

## Maps, integrations and headshots

- **Settings → Interface → Cartography** controls the sighting heat layer in
  **Where you saw them**. Choose **Ivory Reserves**, **Painted Blocks** or
  **Finished Map**. **Automatic** uses Painted Blocks where reviewed precincts
  exist and Ivory Reserves elsewhere. Painted Blocks uses recorded map cells
  where precincts are unavailable. The choice applies to every character.
- In **Settings → Integrations**, compatible Questie data supplies creature
  names and drop-rate context. **Read ForeverChronicle history** can use a
  character’s available quests and places for earlier dated readings. The
  diary can record new outings on its own.

### Keep People headshots after logout on Windows

On Forever build 71139, take headshots with the other player in view. Target
them nearby if a headshot is unavailable. On builds that support capturing
headshots during play, up to 128 recent headshots are kept until logout.

1. Before leaving WoW, type `/sd portraits`. Choose **Take screenshot** and
   check the new image in the **Screenshots** folder. Choose **Next sheet**
   or **Done** to make its portraits available for import.
2. Exit WoW. In the installed addon’s `Tools` folder, run
   `pwsh -NoProfile -File .\Import-Portraits.ps1`. From a development
   checkout, also pass `-GameRoot` with the folder that contains
   `Interface` and `Screenshots`.
3. Start WoW again. The saved headshot can appear even when the person is
   away. The importer keeps the original JPG and PNG screenshots and writes
   the cropped portraits to `AdventurersDiary/Portraits`.

Back up `Portraits` if you want to keep those headshots. Removing a People
entry clears its portrait reference. To erase the images from disk, remove
the matching local portrait and source screenshot files too.
