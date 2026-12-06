# Adventurers Diary replay

Run the actual addon against a recording and read the same text its **Copy this outing** action produces. The runner loads the target checkout's TOC, sends recorded native events through its capture handlers, runs the Lua timers, then opens the dated diary. It starts with a fresh in-memory diary.

## Analyse ad hoc world PvP

Read a Forever v22 combat log from the game's `Logs` folder with Node.js. Use
the character's full name as written in the log, or their player GUID.

```sh
node Dev/Replay/world-pvp.mjs "path/to/WoWCombatLog.txt" --player "Rowan-Oak-Normal-EU"
```

The command prints local JSON with the first recorded hit in either direction,
the opponent, zone and any confirmed outcomes. Advanced logging supplies the
character's health after an opening incoming hit and lets the tool reconstruct
health immediately before it when the damage and health fields agree. Source
line numbers let you check the reported opening and outcome against the log.
Forever restricts the addon combat-log events, so the file is the source for
these observations. [Forever API documentation][forever-combat-log]

Encounters are tracked by exact opponent GUID in zones labelled with difficulty
zero. A zone change, death, or more than 30 seconds between observations ends
the pairing. Reciprocal kills recorded together keep both outcomes. An attack
alone leaves the result unknown. The first landed hit establishes the first
observed contact. The tool covers direct hostile player damage and personal
killing blows. It reads the combat log and writes its report to stdout for
offline inspection. Keep reports containing real player data out of Git.

[forever-combat-log]: https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb240afb82bb2ecefbb78ef935333f59/Interface/AddOns/Blizzard_APIDocumentationGenerated/CombatLogDocumentation.lua

## Generate a fictional outing

Run from the repository root with Node.js, Git, and LuaJIT or TeX Live's
texluajit on PATH. The tool uses
the files in your checkout and runs offline. It needs no game client, saved
diary, recorder export or external service.

```sh
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities questing,dungeon
```

The command prints the resolved settings, seed and output paths. By default
it writes a new bundle in ignored Dev/Replay/Local/. Pass --out with a path to
an empty directory to choose its location, or --lua with a LuaJIT executable
path if LuaJIT is outside PATH. LUAJIT is also accepted as an environment
variable.

| File | Contents |
| --- | --- |
| trace.sdr | Fictional API observations and events with timestamps. The fixed UTC offset is embedded. |
| settings.json | Seed, resolved character, build, locale, duration, plans and trace hash. |
| diary.txt | Copy paragraphs in date order, with a single dateline per diary date and extra space between recorded sittings. |
| details.txt | Expanded Copy from each dated selection, including its diary text and the start time when Details are present. |
| outing-NN-diary.txt and outing-NN-details.txt | Unmodified clipboard text for each dated selection. Empty files preserve absent Copy text. |
| evidence.json | Intended actions, observations offered to capture, retained records, renderer claims and a decision trace for each dated selection. |
| revision.json | Addon and adapter Git revisions, dirty paths, hashes of tracked diffs and untracked source inputs, and the trace hash. |

The default seed is 71139. Another seed changes the eligible default quest,
walk and fight timing, stops, quest outcome, party composition, or loot and
pulls, depending on the activities. The seed includes no clock or network
input. Duration is in minutes. The CLI chooses it from the activities and
adds quiet time. An explicit short duration gives the minimum needed for
that seed. By default the character is solo outdoors, takes a party or raid
into an instance, and uses enUS with a fixed UTC offset of zero. --group
sets the outdoor party size including the character. --utc-offset takes
minutes, such as 60 for UTC+01:00, with no DST transitions in the simulation.

```sh
# An explicit quest with finished objectives still in the log
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities questing --quest 12 --quest-outcome complete

# Yesterday's unfinished quest, today's hand-in and a Deadmines wipe
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities questing,dungeon --quest 12 --prior-outings 1 --hand-in --wipe --seed 71

# A complete Deadmines visit with the wipe, loot and the later level-up
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities questing,dungeon,loot,leveling --quest 12 --prior-outings 1 --hand-in --wipe --full-run --seed 71

# Walking, a zone crossing, mining, blacksmithing and a level-up
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities travel,zone-changes,gathering,crafting --level-up --group 2

# Generate inputs only, then replay on the current checkout or compare two checkouts
node Dev/Replay/scenario.mjs generate --level 18 --zone Westfall --activities questing,dungeon --seed 71 --input-only --out Dev/Replay/Local/revision-case
node Dev/Replay/scenario.mjs replay Dev/Replay/Local/revision-case/trace.sdr
node Dev/Replay/scenario.mjs compare Dev/Replay/Local/revision-case/trace.sdr --before "path/to/baseline" --after "path/to/candidate"
```

The compare command runs both Git checkouts with the same trace, mock and
fixed calendar. It leaves the checkouts in place and writes before/ and after/
bundles and comparison.json. Use git diff --no-index on the two diary.txt
files or the two details.txt files for the exact text diff. Keep the matching
settings.json beside the trace to carry the resolved settings into a replay.
The runner also accepts just the trace. If a target checkout changes during
replay, revision.json records both snapshots and the command exits with an
error. The hashes identify local modifications. To recreate a dirty revision
later, retain its checkout or preserve the changes separately.

### Supported evidence

The build-71139 quest catalog contains routes in Westfall, Elwynn Forest,
Durotar and The Barrens. Named quests can use an ID or title. A quest whose
prerequisite this catalog cannot establish gives a diagnostic. Hand-in,
objectives complete, unfinished, removal without hand-in, and an unreadable
final quest snapshot are separate choices. The fictional abandonment emits
a removal. Capture can retain an unknown removal, since that event alone
does not establish why the quest left the log. The prior outing is twelve
hours earlier and feeds the same production diary. The logout gap can
break the addon's quest continuity. Reading across dates can cause native
Copy to include passages from both dates.

Dungeon routes cover the Deadmines, Wailing Caverns and Ragefire Chasm.
By default they cover one or two encounters. `--full-run` supplies a
complete Deadmines run. Zul'Gurub
at level 60 in Stranglethorn Vale requires --allow-unreleased. That run
exercises the catalogued boss mechanics with fictional availability for
this build snapshot. --wipe supplies the observed group-down state, a
failed pull and a later attempt. Its death recap leaves the attacker
unreadable. Loot used with an instance requests loot in the visit.
A standalone loot activity uses an outdoor corpse and receipt where
that zone has a verified creature and drops.

Gathering supports a curated set of basic mining routes and Durotar
herbalism. Use `--gathering-stops` (1–8) to generate distinct fictional
nodes near the first stop on the existing route. Separate taps can still
share a node.

Crafting uses learned Blacksmithing and stock already in bags.
Use `--crafting-pair` with crafting to make sharpening stones and weightstones
at the same stop. With `--prior-outings 1` and no questing, the earlier outing
makes weightstones so the second outing includes a repeat batch.
World PvP uses a flagged visitor from the opposing faction. Warsong Gulch
captures entry, some fighting and a match result with an unreadable
scoreboard. Its flags, detailed scoreboard, matchmaking and queue
availability are outside the generator. Routes use sampled map coordinates
and approximate within-zone world distances. There is one supported prior
outing on the same trace. English labels and data are pinned to 71139,
with enUS or enGB settings.

### Read the evidence alongside Copy

SDR6 adds a small typed observation boundary to the recorder trace layout.
The original quest log, roster, position, crafting and receipt rows drive their
existing production handlers. SDR6 adds a reward panel, encounter events,
gathering casts and loot windows, outdoor kills and match events. A fictional
quest reward fixture can also use `X|timeMs|quest-loot|questID|itemID|itemName|quantity|arrived|kind`.
The frame supplies a native quest loot notification and, when `arrived` is
`1`, a matching copy in the replay bag. Use `gear` or `stack` for the
inventory path and `0` to test a notification with no confirmed arrival.
`X|timeMs|craft-receipt|itemID|itemName|quantity` supplies a fictional
self-created item chat receipt independently of the native `C` result row.
The [crafting receipts case](ReviewCases/crafting-receipts/case.json) uses this
to compare delayed and split echoes with a separate chat-only attempt.
The runner uses the current offline mock, normal production capture handlers
and the dated diary's Copy this outing action. The standalone recorder continues to write
its own format.

Use the input counts and notes in evidence.json to see what the simulation
actually offered. Its coverage notes name reads the mock leaves unknown.
If a signal is present and the corresponding retained summary is empty,
inspect capture before attributing the result to the writer. Compare the
retained rows with the main and expanded Copy and their recorded renderer
claims to see where the writer used the evidence. Some prose and Details
rows have no structured claim, so their wording remains the definitive
output. Version comparison is offline evidence. Native delivery, addon
registration behavior, scoreboard readiness and live rendering still need
a player-operated WoW session.

Each `outings[].decisionTrace` reports the story candidates and other indexed
records for that dated reading. `moments` are chronological. Each has a
`destination` of `main`, `details` or `omitted`, plus a `reason`. A `selection`
code shows the planner's decision when available, even when composition or a
settled passage placed the moment differently. For example, `stronger-subject`
explains why routine activity yielded to the day's main subject.

The one-based `lines` indexes identify directly attributed rows in
`decisionTrace.lines`. `sourceLines` identify additional rows that use the
moment's record as evidence. Each row says whether it was included in Copy and
whether its text was settled. A moment directly shown in both places is listed
as `main`, with its Details links retained. An omission reason containing
`without-attributed-line` or `no-attributed-line` records a gap in attribution
for that date. Some wording has no structured attribution, and observations that never
became records or candidates are covered by the input summary instead. Older
addon revisions may have no `decisionTrace`.

### Calibrate privately

The generator and its shareable fixtures use fictional identities and
independent seeded routes. If you choose to calibrate pacing later, record
one outing with a quiet road segment, several ordinary fights, a party
join or leave, and an objective completion or hand-in. Use the existing
recorder workflow below and provide the per-character AdventurersDiaryRecorder.lua
export in Dev/Replay/Local/. Keep the original untouched and use the label
inventory and review workflow on a copy. Approve only public game labels.
Keep the original, reviewed trace and derived reports under Local/, off Git
and external services. Even a reviewed trace can identify an outing by its
timing and sequence.

Run the scenario CLI regression with node Dev/Replay/scenario.test.mjs.

## Verify a diary correction

Save a reusable case under `Dev/Replay/ReviewCases/<case-name>/`. Use
fictional SDR6 inputs only. When the original is private, replay it locally
and reproduce its evidence pattern with a fictional trace for Git. Keep the
trace bytes so later runs use the same observations even if the generator changes.

- `original.sdr` reproduces the reported problem.
- `comparable.sdr` uses different evidence for the same shared rule.
- `contrast.sdr` leaves out or varies the evidence that makes the rule apply.
- `case.json` states the shared `rule` and an `expect` note for each role
  (`original`, `comparable`, `contrast`). Use `minimumOutings` when the
  case must span multiple dated selections. For a stable observable
  regression, use `required` or `forbidden` maps from Copy filenames to
  literal fragments. Use the smallest checks that establish the behaviour.
  See [same-stop crafting](ReviewCases/same-stop-crafting/case.json).

Capture the baseline before changing the writer. After changing it, replay
the case and send `review.md` and its bundle to the player reviewer. If a
baseline Git checkout already exists, pass `--before <checkout>` to generate
both readings on the same trace and mock in one bundle. Otherwise keep the
baseline bundle and match the trace hashes in `review.json`.

```sh
node Dev/Replay/scenario.mjs review same-stop-crafting
node Dev/Replay/scenario.mjs review same-stop-crafting --main
node Dev/Replay/scenario.mjs review --main
```

Run the second command after integrating the correction and case on local
`main`. The last command replays all tracked cases. `--main` checks the
local branch tip, committed case files, and stable, clean addon and replay
inputs. Generated reports go under ignored `Dev/Replay/Local/` by default.
The bundle indexes the full main and expanded Copy and links to the evidence
for each role. `review.json` records the producing revision, trace hashes,
selection counts, and failed Copy checks. The command exits unsuccessfully
when a tracked assertion fails. CI runs the same tracked checks on its checkout.

Review the main text as a continuous reading, then inspect Details and the
evidence. Include the same company or activity across consecutive outings
when judging repetition. Compare the integrated reading and evidence with
the reviewed candidate, and return meaningful differences to the reviewer.
When the correction concerns a settled edition, use the
[published diary replay](../WriterProof/README.md) with the same
original, comparable and contrast checks. In the handoff, cite the tracked
case or fixture, verified commit and review result. Record any remaining
client-build, installation, or saved-edition gap explicitly.

## Run the example or compare versions

From the Adventurers Diary development checkout with LuaJIT available:

```text
luajit Dev/Replay/run.lua
luajit Dev/Replay/run.lua --details
luajit Dev/Replay/run.lua --decisions
luajit Dev/Replay/run.lua --facts
luajit tests/run.lua replay replay_recorder replay_groups
```

The default example is fictional. It covers a quest accepted at the Crossroads, progress at Thorn Hill, completion during a fight, death, and a turn-in after the quest removal event. The tests remove the turn-in, then verify that the actual addon no longer writes it. Compare the main account and the details before deciding whether the writer selected the right moments.

The default output is the collapsed diary in Markdown. `--details` uses the book's expanded copy. `--decisions` prints the dated decision trace as Markdown for a scenario or recorder replay. `--facts` emits retained quest transitions as TSV. `--groups` emits retained group joins and leaves as TSV with the trace-local member number, time, map, and any recorded join context. Capture status, including the trace format and end reason when available, goes to stderr. Use `--diagnostics` for the event registrations, retained quest event counts, and individual probe attempts. This mode reads the recording without running the diary. Pass the same trace to different checkouts to compare their behavior.

```text
luajit Dev/Replay/run.lua Dev/Replay/Local/outing.lua --addon path/to/baseline > Dev/Replay/Local/baseline.md
luajit Dev/Replay/run.lua Dev/Replay/Local/outing.lua --addon path/to/candidate > Dev/Replay/Local/candidate.md
git diff --no-index Dev/Replay/Local/baseline.md Dev/Replay/Local/candidate.md
```

Run comparisons in the same timezone. The runner uses trace time, and the copied diary dates follow the host timezone. The review should examine factual differences first, then read the complete passages for context, selection, flow and memorable detail. Add a focused assertion when a fix needs a permanent guard. Keep ordinary style comparisons in the generated reading rather than asserting every word.

## Record gameplay in Forever

1. Copy the `Collector/AdventurersDiaryRecorder` folder into Forever's `Interface/AddOns` if needed. Enable **Adventurers Diary Recorder** in the AddOns list. It runs independently of Adventurers Diary.
2. Play normally. When you enter the world after login or `/reload`, recording starts automatically. The recorder samples travel, rest, quests and objective counts, level changes, combat boundaries, deaths, party or raid rosters, structured crafting and trade events, and readable loot receipts. It samples player state each second and around relevant events.
3. Use `/reload` or log out normally to save. Each login or reload starts a new recording. `/sdrecord status` shows whether the recorder is active. Use `/sdrecord stop` to pause recording until the next login or reload, or `/sdrecord start` to resume sooner. Disable the recorder in the AddOns list to turn off automatic recording.
4. Copy `AdventurersDiaryRecorder.lua` from `WTF/Account/<account>/<realm>/<character>/SavedVariables/` to the ignored `Dev/Replay/Local/` folder. The runner opens the newest recording by default. Use `--session N` to open an earlier one, starting at 1. Keep real recordings and reports local. Commit fictional fixtures only.

The recorder keeps up to 90,000 rows or 24 MiB of recordings per character. When it needs space, it drops the oldest whole recordings as needed and keeps recording. Copy the SavedVariables file to keep recordings beyond that window. The runner's `--session N` positions count from the oldest retained recording, so those positions shift when old recordings rotate out. A single capture still ends at its own limit of 30,000 rows, 12 MiB, or 24 hours and records why it stopped. The chat status shows the active capture number and unconfirmed registrations.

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
