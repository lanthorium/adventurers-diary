# Adventurers Diary replay

Run the actual addon against a recording and read the same text its **Copy this outing** action produces. The runner loads the target checkout's TOC, sends recorded native events through its capture handlers, runs the Lua timers, then opens the dated diary. It starts with a fresh in-memory diary.

## Run the example or compare versions

From the Adventurers Diary development checkout with LuaJIT available:

```text
luajit Dev/Replay/run.lua
luajit Dev/Replay/run.lua --details
luajit Dev/Replay/run.lua --facts
luajit tests/run.lua replay replay_recorder replay_groups
```

The default example is fictional. It covers a quest accepted at the Crossroads, progress at Thorn Hill, completion during a fight, death, and a turn-in after the quest removal event. The tests remove the turn-in, then verify that the actual addon no longer writes it. Compare the main account and the details before deciding whether the writer selected the right moments.

The default output is the collapsed diary in Markdown. `--details` uses the book's expanded copy. `--facts` emits retained quest transitions as TSV. `--groups` emits retained group joins and leaves as TSV with the trace-local member number, time, map, and any recorded join context. Capture status, including the trace format and end reason when available, goes to stderr. Use `--diagnostics` for the event registrations, retained quest event counts, and individual probe attempts. This mode reads the recording without running the diary. Pass the same trace to different checkouts to compare their behavior.

```text
luajit Dev/Replay/run.lua Dev/Replay/Local/outing.lua --addon path/to/baseline > Dev/Replay/Local/baseline.md
luajit Dev/Replay/run.lua Dev/Replay/Local/outing.lua --addon path/to/candidate > Dev/Replay/Local/candidate.md
git diff --no-index Dev/Replay/Local/baseline.md Dev/Replay/Local/candidate.md
```

Run comparisons in the same timezone. The runner uses trace time, and the copied diary dates follow the host timezone. The review should examine factual differences first, then read the complete passages for context, selection, flow and memorable detail. Add a focused assertion when a fix needs a permanent guard. Keep ordinary style comparisons in the generated reading rather than asserting every word.

## Record gameplay in Forever

1. Copy the `Collector/AdventurersDiaryRecorder` folder into Forever's `Interface/AddOns` if needed. Enable **Adventurers Diary Recorder** in the AddOns list. It runs independently of Adventurers Diary.
2. Play normally. When you enter the world after login or `/reload`, recording starts automatically. The recorder samples travel, rest, quests and objective counts, level changes, combat boundaries, deaths, party or raid rosters, structured crafting and trade events, and readable loot receipts. It samples player state each second and around relevant events.
3. Use `/reload` or log out normally to save. Each login or reload starts a new recording and keeps the earlier ones. `/sdrecord status` shows whether the recorder is active. Use `/sdrecord stop` to pause recording until the next login or reload, or `/sdrecord start` to resume sooner. Disable the recorder in the AddOns list to turn off automatic recording.
4. Copy `AdventurersDiaryRecorder.lua` from `WTF/Account/<account>/<realm>/<character>/SavedVariables/` to the ignored `Dev/Replay/Local/` folder. The runner opens the newest recording by default. Use `--session N` to open an earlier one, starting at 1. Keep real recordings and reports local. Commit fictional fixtures only.

The recorder keeps up to 90,000 rows or 24 MiB of recordings per character, with a limit of 30,000 rows, 12 MiB, or 24 hours per capture. At capacity it keeps whole accepted batches and records why it stopped. Once you've copied the recording file, `/sdrecord stop` followed by `/sdrecord clear all` makes room. Use `/sdrecord start` or reload to record again. The chat status shows the active capture number and unconfirmed registrations.

```text
luajit Dev/Replay/run.lua Dev/Replay/Local/deadmines.lua
luajit Dev/Replay/run.lua Dev/Replay/Local/deadmines.lua --groups
luajit Dev/Replay/run.lua Dev/Replay/Local/deadmines.lua --session 1 --details
```

## Diagnose quest events and data readiness

1. While the standalone recorder is running in the world, use `/sdrecord probes start quest` just before accepting the quest. The probe selects the first readable quest ID from acceptance, removal or turn-in. To select a quest already seen in the recording, use `/sdrecord probes start quest <questID>`. For an item seen in a loot receipt, craft result or trade slot in this capture, use `/sdrecord probes start item <itemID>`.
2. Continue the activity normally. Quest probes sample the chosen quest around matching quest events and quest log updates. Both probes watch the chosen ID's data load result if registration succeeds. Use `/sdrecord probes sample` to take another paired observation and `/sdrecord probes status` to see the selected ID, attempt count and registration status.
3. Use `/sdrecord probes stop` to stop the probe. Stop gameplay capture when the test ends and log out or reload normally to save. Keep the per-character SavedVariables file under the ignored `Dev/Replay/Local/` folder. Choose the capture using the archive position, capture number and start epoch in the diagnostics report.

```text
luajit Dev/Replay/run.lua Dev/Replay/Local/recording.lua --session 2 --diagnostics
luajit Dev/Replay/run.lua Dev/Replay/Local/recording.lua --session 2 --diagnostics --quest 90100
luajit Dev/Replay/run.lua Dev/Replay/Local/recording.lua --session 2 --details
```

A probe window lasts up to two minutes and holds up to 24 attempts. A recording accepts four windows, one at a time. Each attempt records an immediate observation and schedules a second one after half a second. The report shows the trigger and observation times separately, and distinguishes missing follow-ups from recorded nil or false results. Reload, logout, a world transition, or stopping the recording cancels pending work. Captures without an explicit end report an unknown end. See the [Forever capability reference](Capabilities.md) for what each observation can establish.

For a player-assisted qualification run, capture an actual hand-in and a removal whose outcome is separately known to the player. Keep a short local note of the actions and context. Compare the diagnostics and the normal copied diary for those cases. A retained removal alone leaves the hand-in unresolved. For readiness, repeat a manual observation before and after the game reaches the relevant state. Record any load result or missing follow-up alongside the client build and locale. Use the reviewed export below before sharing. The retained order, timings and public IDs still describe the outing.

## Capture an announcement for diagnosis

1. Use `/sdrecord announcements start` shortly before watching a nearby NPC or waiting for a system announcement. This opens a separate capture for up to 15 minutes or 120 events, subject to a 24 KiB report limit.
2. Use `/sdrecord announcements stop` when the test is done. Run `/sdrecord announcements copy`, review the selected text, and copy the relevant lines. The latest capture is selected by default. Use `copy 2` to review the previous capture.
3. If the copy box is unavailable, log out or reload normally to save. The last four captures are kept in `WTF/Account/<account>/SavedVariables/AdventurersDiaryRecorder.lua` under `AdventurersDiaryRecorderAnnouncements`. `/sdrecord announcements clear` clears these captures while the diagnostic is idle.

The report includes the client build and locale, the event type, elapsed time, your zone, and whether the sender's GUID could be matched to a visible NPC. It records readable system, NPC, and boss-emote text even when the diary does not recognise the wording. A restricted field is identified as restricted. The sender GUID is represented by its type and any readable NPC ID. A player sender name is represented by its availability. Review the exact system text before sharing it, since it can contain incidental player names.

Announcement captures live separately from the per-character gameplay replay trace. Keep reports private and use fictional fixtures for Git.

## Build a private manual review corpus

Keep the recording, the label inventory, the derived traces and all generated reports under the ignored Local folder. Recorder member identifiers already refer to session-local aliases. The review export writes one session, replaces its calendar clock with an artificial date, removes guild relationships and omits text unless an exact, typed label was approved. It retains the relative timing, positions, public game IDs, quest counts and links between observations. Those patterns can still identify an outing to someone who witnessed it. Keep the corpus private and use fictional traces for Git.

Create an inventory for a saved session, then copy only recognized public game labels into an approved-labels file. Read the percent-encoded strings as decoded text when checking them. Keep useful public titles, locations, classes, instance types and objective labels. The inventory itself can contain private text. These examples use PowerShell, with ASCII output for the line-oriented files.

~~~powershell
luajit Dev/Replay/anonymize.lua Dev/Replay/Local/recording.lua 2 --inventory |
    Set-Content -Encoding ascii Dev/Replay/Local/candidate-labels.txt
luajit Dev/Replay/anonymize.lua Dev/Replay/Local/recording.lua 2 Dev/Replay/Local/approved-labels.txt |
    Set-Content -Encoding ascii Dev/Replay/Local/party-quests.sdr
luajit Dev/Replay/run.lua Dev/Replay/Local/party-quests.sdr
luajit Dev/Replay/run.lua Dev/Replay/Local/party-quests.sdr --details
luajit Dev/Replay/run.lua Dev/Replay/Local/party-quests.sdr --diagnostics
~~~

Replay the source and the review export locally once to check that redaction preserved the behavior under review. Compare quest and group evidence on the relative clock, then compare the complete diary passages. An omitted label or guild relationship can affect a passage or the evidence available to it. Mark differences caused by redaction before using the trace to judge the writer.

Choose sessions that exercise different decisions, including quiet play, quest progress without a hand-in, party churn, an instance boundary and a long outing with separate activities. Write down what the trace proves and what it leaves unknown. Read the collapsed version first for the main story and pacing, then use details and evidence to check claims, ordering, missing outcomes and repeated material. Use the same exported trace and timezone for both versions of a comparison. The replay evaluates diary behavior and prose through the normal capture and Copy logic in a mock client.

## What this can establish

The trace supplies selected event payloads and snapshots of player-facing APIs. The replay uses a synthetic character, the initial recorded state, and a simulated clock. SDR3 records whether capture started at world entry, so replay runs the addon’s startup delays during automatic recordings. Manual and older recordings start in an already settled world. Virtual client timers pause across explicit loading gaps. A visit or group already in progress can first appear at the trace boundary. The recorded clock starts at the server's whole-second timestamp. Equal timestamps keep their event order. Actual timing inside a sampling interval can differ in-client.

SDR2 keeps the expected group count and readable member slots separately. Member numbers stay stable within a recording even if a unit changes slots, leaves and returns, or moves between party and raid. The SavedVariable contains those numbers, class, level, visibility, guild membership, and dead or ghost state. Replay generates the names. The original group names and GUIDs stay out of the file. The synthetic group test drives the recorder and the production addon through a dungeon load, an unreadable teammate, raid conversion, and a confirmed leave and return. Older SDR1 recordings still replay with quest and route coverage.

SDR4 adds typed craft results, recipe snapshots, trade offers and outcomes, readable loot receipts, and the diary owner's death recap. These inputs go through the normal addon event handlers. A craft or outgoing trade copy uses a recording-local token only when the client identifies it. The exact trade requires an observed stock-button cursor item, the corresponding slot change, and a confirmed trade. Loot with an unreadable other-player identity stays unavailable. A player in the death recap uses a recording-local actor token plus a bit for whether the client supplied a name. The original name stays out of the trace. Replay also checks that displayed evidence opens the exact stored fact revision.

SDR5 adds validated build and locale fields, a capture number local to the character's archive, explicit `REG` outcomes, and an `END` reason and timing integrity marker. The reviewed export keeps these typed fields and relative diagnostic times. It substitutes an artificial epoch. Earlier formats and the old SavedVariables name remain readable. `PROBE`, `OBS` and `PROBEEND` rows are available to offline diagnostics. The normal replay runs the retained gameplay events and snapshots. For a limited or incomplete capture it stops at the last retained gameplay row.

The recorder still needs native-client validation for these newer paths. The gameplay replay trace omits raw chat, party death recaps, combat-meter credit, persistent pet identity across summons and loads, and instance difficulty. Route replay treats recorded map IDs as zones and has limited map geometry. Mocked book Copy exercises production logic. Native UI layout requires an in-client check.

The recorder stores a flat string array under its own `AdventurersDiaryRecorderTrace` SavedVariable. Each new trace starts with its version header. The importer parses the literal array or its line-oriented `.sdr` equivalent as data. See `Trace.lua` for the row contract. The recorder and runner are development tools outside the Adventurers Diary release.
