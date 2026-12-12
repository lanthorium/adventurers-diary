# Narrative quality acceptance

The diary should help a player remember what happened, who mattered and what
changed. Run factual contracts, then use the [editorial rubric](Rubric.md) on
the complete readings. A clean deterministic run is one input to acceptance.
The [coverage audit](Audit.md) maps existing checks and the [failure register](Findings.md)
records what the pinned baseline actually does.

## Run offline

Run these commands from the addon checkout. Use LuaJIT, or substitute
`texluajit --luaonly` for `luajit`. Node is needed only for writing snapshots
and blind packets.

```sh
luajit Dev/NarrativeQuality/run.lua check
luajit Dev/NarrativeQuality/run.lua strict
luajit Dev/NarrativeQuality/run.lua report . main
luajit Dev/NarrativeQuality/run.lua report . held-out
luajit Dev/NarrativeQuality/run.lua report . archive
```

`check` runs every contract and prints `PASS`, `FAIL`, `KNOWN`, or `XPASS`
per ID. CI uses this mode. Its exit code detects unexpected failures,
unexpected passes, fixture errors and stale registry IDs. `KNOWN` means the
contract **failed** and remains open, regardless of the exit code. `strict`
also exits nonzero for every known failure. Use it for acceptance.

Register only reproduced failures with a stable assertion ID, the precise
contrast, user impact and a link to unedited output. Preserve the actual
failure until the correct behavior is demonstrated. An `XPASS` requests review
of the complete reading. After confirming the expected meaning and checking
the contrast, remove the tracking entry and retain the assertion. A newly
passing heuristic alone cannot resolve a prose concern or establish factual
support for other claims.

## Compare controlled histories

| Case | Offered evidence and comparison |
| --- | --- |
| `main` | Seven outings across 33 dates in Stormwind and the Wetlands. A reciprocal exchange, individually credited hunts, a roster-only member, a late quest hand-in to the same merchant, purchases, gathering, a learned recipe and its first recorded use, an aid/death/resurrection sequence and later renewed combat, a level gain, a long absence and return to a companion, a discovery and two authored notes. Reads the quest while open, captures settled Copy and a Memoir, then erases the exact hand-in. |
| `reverse`, `offer-only` | Change just the healer/recipient or remove acceptance of the resurrection. The return to life still occurs in the latter history, so credit stays uncertain. |
| `duplicate`, `routine`, `reordered`, `extended` | Repeat merchant signals, outdoor kill delivery and the hand-in callback. Separately, add 32 qualifying trades, swap delivery order of independent receipts at fixed times, or extend the relationship with an exchange and a campfire. |
| `renamed`, `other-owner` | Change the same person's display name, or use a distinct owner with overlapping merchant, trade and roster observations and different combat, recovery and profession evidence. The second fixture boots its own book. Cross-owner loading and isolation are covered by the existing archive and storage tests. |
| `count-only` | The objective advances between readable samples. Keep the recipe purchase and omit learning and crafting, so no event establishes acquisition of the lantern. |
| `recipient-conflict` | The reward dialog and the unit at hand-in identify different NPCs with the same name. The hand-in still occurred. Neither NPC has attributable credit. |
| `held-out` | Fixed seed 991. Two adventuring dates with travel, gathering, changing groups, an unreadable later quest snapshot, a recorded same-boss failure and successful retry, loot and a level-up. Qualify against the retained encounter outcomes and review every Copy. Keep this input fixed and use a separate case for tuning a rule. |
| `archive` | Existing simulated Chronicle hand-ins across two dated outings. Compare with the predecessor's source absent, and follow the actual chapter links. See `history_archive` and `legacy_diary` for SavedVariables migration and unavailable archives. |

The cases share production entry points where applicable. A dated outing and
an NPC or player tooltip answer different questions. Judge whether shared
claims agree in actor, role, time and evidence, while allowing each surface
its own selection. Where the output is silent, consult the retained evidence
before assigning a capture, selection or prose finding.

## Reproduce the baseline and prepare a review

The [tracked outputs](Baseline/) were produced by the **clean**
`23df77347e27e0fe8ee68b7cc40bd964eb13d5b1` production reader. The commands
below use the current scenario drivers and a separate export of that
revision. Use absolute paths or run from the root as shown. Keep reviewer
packets and real recordings outside Git. The tracked baseline uses fictional
inputs only.

```sh
git archive --format=zip --output=Dev/Replay/Local/narrative-23df7734.zip 23df7734
# Extract the zip to Dev/Replay/Local/narrative-23df7734.
node Dev/NarrativeQuality/review.mjs snapshot Dev/Replay/Local/narrative-23df7734 Dev/Replay/Local/reproduced
node Dev/NarrativeQuality/review.mjs blind Dev/Replay/Local/narrative-23df7734 . Dev/Replay/Local/comparison
```

Create `Dev/Replay/Local` if needed. The output directories must be new.
The default packet covers main, count-only, offer-only, recipient-conflict,
held-out and archive.
Pass case names after the output directory to select others. Give the
reviewer only `packet/` and the rubric. Keep `unblind.json` with the facilitator.
The key records the seed, A/B assignments and SHA-256 digests. Set
`REVIEW_SEED` to the recorded seed for an identical assignment. Pin both
addon inputs (or record their full revisions and preserve dirty diffs) before
review. The driver fixes the calendar for the ford and held-out traces. Use
the same host timezone for the older archive fixture on both sides.

## Report what remains

The WoW mock runs the TOC, retained history, publication and render logic
with simulated client observations. Route stop bounds and some craft,
gathering, trade and combat-meter facts in the ford scenario are stipulated
at the retained-record boundary. The held-out SDR6 trace models native
event delivery and timers. Dated Copy uses the addon's action, tooltips run
its post-call and preparation, and the Memoir exercises production
publication and text export. These checks cover recorded inputs, reader
decisions and emitted text. See [replay capabilities](../Replay/Capabilities.md)
for client restrictions and recorder gaps.

Native validation remains outstanding for event availability and order,
restricted fields, tooltip timing and wrapping, diary and Memoir layout,
navigation and Copy at native settings, and reload on a disposable migrated
book. Record build, locale, addon revision, surface and reproduction. Only
the player operates WoW Forever. Record human or simulated editorial verdicts
separately from automated checks and native evidence.
