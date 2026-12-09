# Production diary replay

Replay fictional outings through the addon's normal reader and Copy action. Each run loads a single addon revision. Use the same input from the current fixture tools with a separate export of a pinned revision to compare complete readings.

## Read the drafts

Run from the repository root.

~~~text
luajit tests/fixtures/WriterReadings.lua
luajit tests/fixtures/WriterReadings.lua /path/to/pinned-export
~~~

The report includes the documented Thorn Hill outing, four Wetlands variants, and two reads of partial quest progress at the edge of a fight. It contains both main and expanded Copy. Compare the full outings before reading individual sentences or checking claims.

## Preview a quest passage across two outings

~~~text
luajit tests/fixtures/WriterReadings.lua --quest-passage
luajit tests/fixtures/WriterReadings.lua --quest-passage /path/to/pinned-export
luajit tests/run.lua writer_replay
~~~

The focused report replays a fictional character accepting **The Jasperlode Mine** and completing its objectives on the first date. On the second date the fixture delivers a hand-in, once with Marshal Dughan identified in the reward dialog and once with the recipient unreadable. Each replay prints main and expanded Copy at the end of each outing, so you can see how the first date reads on its own and how the chapter reads after the hand-in. The same fixture drives the regression tests against the shipped quest catalog.

Change the timeline or reward-dialog input in `QuestPassageOutings` in `tests/fixtures/WriterReadings.lua` to try another case. For editable event recordings that cover other activities, use the [gameplay replay runner](../Replay/README.md). Run baseline and candidate reports in the same timezone so their date headings are comparable.

## Read a quest delivery

~~~text
luajit tests/fixtures/WriterReadings.lua --quest-delivery
luajit tests/fixtures/WriterReadings.lua --quest-delivery /path/to/pinned-export
luajit tests/run.lua writer_replay
~~~

The fictional Ironforge outing groups two routine hand-ins and brings a tablet to a warden seen in the same room. The Loch Modan outing delivers a stack of lanterns. Compare both readings with the brief-only, cancelled, mismatched and unconfirmed dialogs. The report includes complete Copy, expanded Details, what the dialog capture retained, and the settled Ironforge reading before and after a factual correction to the item.

The pickup variants compare a matching single item, a different objective item and a player note between pickup and delivery. The confirmed hand-in and reward share one timed Details line. The report regenerates a settled scene and shows how it repairs when either the pickup or delivery evidence is removed.

## Read witnessed hand-ins and quest endings

~~~text
luajit tests/fixtures/WriterReadings.lua --quest-endings
luajit tests/fixtures/WriterReadings.lua --quest-endings /path/to/pinned-export
luajit tests/run.lua writer_replay
~~~

The report compares passive witnesses with independently confirmed joint hand-ins. It also contrasts a busy outing with three verified pickups and named hand-ins against an outing with a separate quest attempt. The same-title cases use recorded prerequisite evidence, corroborated adjacent index stages, or the title alone. The settled prerequisite case shows the fallback after the earlier hand-in is removed.

## Read the complete Westfall chain

~~~text
luajit tests/fixtures/WriterReadings.lua --westfall-chain
luajit tests/fixtures/WriterReadings.lua --westfall-chain /path/to/pinned-export
~~~

The simulated Chronicle archive supplies all ten dated hand-ins in **Poison in the Soil**, from **Testing the Wells** through **Destruction in Deadmines**. The first outing ends with **The State of the Mines**, and the second opens with **Moonbrook Espionage**. The dates are four days apart so the diary keeps two chapters. The report places main and expanded Copy side by side and lists all ten hand-ins read by the archive bridge. It also shows where the diary’s forward and back actions actually open. Its estimated levels are fixture inputs. `writer_replay` removes the mine hand-in to check that Moonbrook falls back to the ordinary hand-in and the links across the missing step disappear.

## Settle and repair published wording

~~~text
luajit Dev/WriterProof/Published.lua
luajit Dev/WriterProof/Published.lua /path/to/pinned-export
luajit tests/run.lua writer_proof writer_replay published_book subject_histories outing_copy
~~~

The proof uses the addon's own settlement, journal, and Copy. It verifies the settlement boundary, exact authored note, stable outing reference, unchanged ordinary reread, and a factual correction to one deed. It checks that the correction changes only the supported label and keeps independent published blocks.

On Windows, TeX Live provides `texluajit --luaonly`. These reports exercise the mocked journal. The native client is a separate verification step.

Run `luajit tests/fixtures/CampfireCopy.lua` for full main and expanded Copy from fictional outings recorded through the aura and roster listeners. Pass an addon checkout path as the first argument to replay the same inputs against another revision. The cases include a shared fire with a sleeping bag, a regroup at ten minutes followed by recorded travel, an interruption, a late regroup, a distant player and a bag-only stop. The first case also exercises settlement, regeneration and repair after correcting the regroup time.

### Repair across an encounter boundary

```text
luajit Dev/WriterProof/RepairSlices.lua
luajit Dev/WriterProof/RepairSlices.lua /path/to/pinned-export
```

This replay splits a Warsong Gulch match and a Deadmines visit into earlier
and later parts. It prints the results of factual repair through the dated
Copy action, plus ordinary receipt Details and a match with a sealed prefix
and a live continuation. The published-book tests check the original event
times and make sure no earlier action repeats in the later slice.

## Fictional evidence corpus

~~~text
luajit Dev/WriterProof/run.lua main
luajit Dev/WriterProof/run.lua thin /path/to/pinned-export
~~~

The command prints the evidence and delivery timeline for the 30-date fictional corpus, including the additional owner. The `thin`, `no-notes`, and `low-novelty` shapes vary how much evidence a reading can use. The QuestOuting and Wetlands captures supply their retained records through the addon loaded for that run. Other deliveries are stipulated fictional cases for building focused fixtures.

Keep any real player records and reports in the private replay directory.
